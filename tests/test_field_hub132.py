"""Run both field clients and the actual Hub registry in separate Lua states."""
from pathlib import Path
import os
import sys
import tempfile
import unittest

from mod_paths import MODS

sys.path.insert(0, str(MODS.parent / "tools"))
from check_hub_languages import ENGINE
from check_synthesis_hub import copy_scripts, runtime

HUB = os.environ.get("DQM4_HUB_SCRIPTS")


@unittest.skipUnless(HUB, "Requires Mod Hub scripts")
class HubFieldClients(unittest.TestCase):
    def setUp(self):
        source = Path(HUB).resolve()
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.addCleanup(os.chdir, Path.cwd())
        os.chdir(tmp.name)
        copy_scripts(source, Path("Mods/ModHub/Scripts"))
        Path("Mods/ModHub/settings").mkdir()
        shared, self.logs = {}, []
        self.hub = runtime(shared, self.logs)
        self.hub.execute("""
            r=require('mh.registry')
            r.dir='Mods/ModHub/'
            function change(id, key, value)
                local e=assert(r.entries[id])
                assert(e.model:set(key,value))
                r.changed(e,false)
            end
        """)
        self.clients = {}
        for name in ("GamePace", "MinimapExplorer"):
            d = Path("Mods") / name / "Scripts"
            copy_scripts(MODS / name / "Scripts", d)
            vm = self.clients[name] = runtime(shared, self.logs)
            vm.execute(ENGINE + """
                rates={}
                for _,key in ipairs({'runspeed','scout_speed','tempo.battle','tempo.doors',
                                     'tempo.encounter','scout_movement'}) do
                    package.loaded[key].tick=function(v)
                        if inject and key=='runspeed' then error('test retry') end
                        rates[key]=(v==nil and 'off' or v)
                    end
                end
            """)
            vm.globals().dofile((d / "main.lua").as_posix())
            vm.execute("client=require('modhub.client')")
        self.pace, self.mini = self.clients.values()
        self.tick(5)
        self.hub.execute("""
            p=r.entries.GamePace
            m=r.entries.MinimapExplorer
            assert(p.model and m.model)
        """)

    def tick(self, n=1):
        for _ in range(n):
            for vm in self.clients.values():
                vm.globals().frame()
            self.hub.globals().r.tick()
        self.assertFalse([s for s in self.logs if 'applying the settings failed' in s], self.logs)

    def test_linked_options_preserve_independent_choices(self):
        self.hub.execute("""
            local pace,mini=p.model,m.model
            local multi=mini.byId.mapIconSize.disabledWhen~=nil
            assert(not pace:isDisabled('rulaEnabled'))
            pace:set('runEnabled',false)
            assert(pace:isDisabled('rulaEnabled'))
            pace:set('runEnabled',true)
            pace:set('movement.runSpeed',1)
            assert(pace:isDisabled('rulaEnabled')==multi)
            assert(pace:get('rulaEnabled'))
            if not multi then return end
            local keys={'medals','mapMedals','containers','mapContainers','mapWood','mapChests','mapGather'}
            for mask=0,127 do
                for i,k in ipairs(keys) do mini:set(k,mask & (1<<(i-1))~=0) end
                assert(mini:isDisabled('medalDisplay')==(mask & 3==0))
                assert(mini:isDisabled('mapLootPotsOnly')==(mask & 15==0))
                assert(mini:isDisabled('mapIconSize')==(mask & 122==0))
                assert(mini:get('mapLootPotsOnly') and mini:get('mapIconSize')==3)
            end
        """)

    def test_guard_during_language_change_and_restore(self):
        if not self.hub.eval("r.setOnline"):
            self.assertFalse(self.pace.eval("client.online"))
            return
        self.hub.execute("""
            change('GamePace','movement.runSpeed',2.2)
            change('MinimapExplorer','zoom',1.8)
        """)
        self.tick()
        self.pace.execute("assert(rates.runspeed==2.2)")
        self.hub.execute("""
            change('GamePace','language','ja')
            change('MinimapExplorer','language','fr')
        """)
        self.tick()
        self.hub.execute("r.setOnline('W_NetworkMenu_C')")
        self.tick()
        for vm in self.clients.values():
            vm.execute("assert(client.online() and not client.isActive())")
        self.pace.execute("""
            assert(rates.runspeed==1 and rates.scout_speed==1 and rates.scout_movement==false)
            for _,key in ipairs({'tempo.battle','tempo.doors','tempo.encounter'}) do
                assert(rates[key]=='off',key)
            end
        """)
        self.hub.execute("""
            assert(r.loadData('GamePace').active and r.loadData('MinimapExplorer').active)
            if r.setPauseAll then r.setPauseAll(false) end
        """)
        self.tick()
        if self.hub.eval("r.setPauseAll"):
            self.mini.execute("assert(client.isActive() and client.online())")
            self.pace.execute("assert(not client.isActive())")
        self.hub.execute("r.setOnline(nil)")
        self.tick()
        self.pace.execute("assert(client.isActive() and rates.runspeed==2.2 and client.get('language')=='ja')")
        self.mini.execute("assert(client.isActive() and client.get('zoom')==1.8 and client.get('language')=='fr')")
        self.hub.execute("p.model:setActive(false); r.changed(p,false); r.setOnline('W_NetworkMenu_C')")
        self.tick()
        self.hub.execute("r.setOnline(nil)")
        self.tick()
        self.pace.execute("assert(not client.isActive() and rates.runspeed==1)")

    def test_pace_stays_off_if_a_second_failed_tick_partially_applies_settings(self):
        self.pace.execute("""
            real_tick=client.tick
            client.tick=function() error('read failed') end
        """)
        self.tick()
        self.pace.execute("""
            assert(rates.runspeed==1)
            client.tick=function() real_tick(); error('publish failed') end
        """)
        self.hub.execute("change('GamePace','movement.runSpeed',2.2)")
        self.tick()
        self.pace.execute("assert(rates.runspeed==1); client.tick=real_tick")
        self.tick()
        self.pace.execute("assert(rates.runspeed==2.2)")

    def test_pace_warning_clears_after_retry(self):
        self.pace.execute("inject=true")
        self.tick(3)
        self.hub.execute("assert(p.status.level=='warn' and p.status.text:find('UE4SS.log',1,true))")
        self.pace.execute("inject=false")
        self.tick(65)
        self.hub.execute("assert(p.status.text=='')")
