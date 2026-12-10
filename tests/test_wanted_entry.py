"""Exercise spoiler opt-in, Monsterpedia filtering and completion through the room controller."""
import unittest

import test_entry


class WantedEntryTests(unittest.TestCase):
    entry_vm = test_entry.EntryTest.entry_vm

    def setUp(self):
        self.vm = self.entry_vm()
        self.vm.execute("""
            Key={F3=3,F6=6,F7=7,F8=8,F9=9,F10=10,INS=45,PAGE_UP=33,PAGE_DOWN=34}
            keys={}
            RegisterKeyBind=function(k,f) keys[k]=f end
            ExecuteInGameThread=function(f) f() end
            RegisterLoadMapPreHook=function(f) leaveRoom=f end
            LoopInGameThreadWithDelay=function() end
            local messages={}
            print=function(s) messages[#messages+1]=s end
            package.loaded['modhub.client']={register=function() end,
                onApply=function(f) f({search=true,language='en'},true) end,tick=function() end}
            local pc={IsValid=function() return true end}
            package.loaded.UEHelpers={GetPlayerController=function() return pc end}
            package.loaded.room_view=readOnlyRoom()
            local db={species={known={name='Already collected',rank='S'},a={name='A monster',rank='A'}},
                skills={},maxPoints={},counts={kinds=12,skills=0,skillPoints=0}}
            local targets={35,380,36,384,37,395,38,432,39,486}
            for i,n in ipairs(targets) do
                db.species['t'..i]={rank=i%2==0 and 'X' or 'Ｓ',name='Target '..i,
                    catalogId=require('species_recipes').species[n][1]}
            end
            raw={registered={known=true},monsters={}}
            package.loaded.catalog={load=function() return db end}
            package.loaded.upgrade_plan={new=function() return {upgradeable={},terminal={},caps={}} end}
            package.loaded.roster={matingOptions=function() return '11' end,snapshot=function() return raw end}
            P=require('mouse_panel')
            -- The engine supplies the room and the roster. All actions and settings go
            -- through the shipped planner UI, controller, and on-disk preferences.
            package.loaded.search_view={
                close=function() ui=nil end, show=function(_,p) error(p[1]) end,
                panel=function(_,model,dispatch) ui=P.bind(ui,model,dispatch); return true end,
                selectedId=function() return ui.selected end,
                typing=function() return typing==true end,
                navigate=function(direction)
                    local r=P.navigate(ui,direction); if r then P.select(ui,r) end; return true
                end,
            }
            store=require('synthesis_settings').open()
            function modelAction(id)
                for _,a in ipairs(ui.model.actions or {}) do if a.id==id then return a end end
                error('Missing action '..id..' on '..ui.model.screen)
            end
            function tab(id)
                for _,a in ipairs(ui.model.tabs) do if a.id==id then return a end end
                error('Missing tab '..id)
            end
            function planning(screen)
                assert(ui.model.screen==screen and tab('monsters').active)
                assert(#(ui.model.subtabs or {})==0,'unexpected secondary monster tab')
            end
            function row(id)
                for _,r in ipairs(ui.model.rows or {}) do if r.id==id then return r end end
            end
            function openWanted()
                keys[6](); keys[3](); assert(ui and ui.model.screen=='settings',table.concat(messages))
                for _,a in ipairs(ui.model.actions) do assert(a.id~='wanted' and a.id~='kept') end
                for _,a in ipairs(ui.model.tabs) do assert(a.id~='wanted' and a.id~='kept') end
                P.action(ui,tab('monsters')); planning('wanted')
                assert(not row('known') and not row('t1') and not store:read().wantedEnabled)
            end
            function toggle(on)
                assert(ui.model.fields[1].value~=on)
                P.action(ui,ui.model.fields[1].onToggle)
                if on then assert(ui.confirm); P.confirm(ui,true) end
                assert(ui.model.fields[1].value==on)
            end
            function clickGoal(id) local r=assert(row(id),id); P.action(ui,r.actions[1],id) end
            dofile(scripts..'/main.lua')
            openWanted()
        """)

    def test_monsters_opens_planning_directly_and_cannot_restore_removed_keep_actions(self):
        self.vm.execute("""
            planning('wanted')
            local before=store:read().generation
            ui.dispatch('keepSpecies','known'); ui.dispatch('unkeepSpecies','known')
            assert(store:read().generation==before and not store:read().wantedEnabled)
            toggle(true)
            P.filter(ui,'Target 9'); assert(#P.page(ui)==1 and ui.selected=='t9')
            clickGoal('t9')
            local selected=store:read()
            assert(selected.wantedSpecies[1]=='t9' and selected.keptSpecies==nil)
            leaveRoom(); keys[6](); P.action(ui,tab('monsters')); planning('wanted')
            assert(row('t9').actions[1].id=='removeWanted' and not row('known'))
            P.facet(ui,'selected'); local _,_,count=P.page(ui)
            assert(count==1 and ui.selected=='t9')
            keys[8](); assert(ui and ui.model.screen=='status')
        """)

    def test_opt_in_and_catalog_are_enforced_for_clicks_and_stale_rows(self):
        self.vm.execute("""
            assert(not store:read().wantedEnabled and ui.model.rows==nil and not ui.model.queryable)
            local consent=ui.model.fields[1].onToggle
            P.action(ui,consent); assert(ui.confirm and ui.model.rows==nil)
            P.action(ui,tab('skills')); assert(ui.model.screen=='wanted' and ui.confirm)
            P.confirm(ui,false)
            assert(not store:read().wantedEnabled and not ui.confirm and ui.model.rows==nil)
            toggle(true)
            assert(store:read().wantedEnabled and #ui.model.rows==10 and not row('known') and not row('a'))
            local seenS=false
            for _,r in ipairs(ui.model.rows) do
                if r.cells[1].text=='S' then seenS=true else assert(not seenS and r.cells[1].text=='X') end
            end
            local first=P.page(ui)[1].id
            keys[34](); assert(ui.selected~=first)
            local before=store:read().generation
            ui.dispatch('addWanted','known'); ui.dispatch('addWanted','a')
            raw.registered.t10=true
            clickGoal('t10') -- The target was discovered since the list was rendered.
            assert(not row('t10') and store:read().generation==before)
            for i=1,8 do clickGoal('t'..i) end
            assert(#store:read().wantedSpecies==8 and row('t9').actions[1].disabled)
            clickGoal('t9'); assert(#store:read().wantedSpecies==8)
            P.facet(ui,'selected'); local _,_,count=P.page(ui); assert(count==8)
            clickGoal('t8'); clickGoal('t9'); assert(#store:read().wantedSpecies==8)
            toggle(false); assert(not ui.model.queryable and not ui.model.rows and not store:read().wantedEnabled)
            toggle(true); assert(#store:read().wantedSpecies==8 and row('t9').actions[1].id=='removeWanted')
        """)

    def test_next_visit_prompts_for_manual_discovery_and_can_keep_or_remove(self):
        self.vm.execute("""
            toggle(true); clickGoal('t1'); clickGoal('t2')
            leaveRoom(); raw.registered.t1=true; keys[6]()
            assert(ui.model.screen=='wantedDone' and row('t1') and not row('t2')); planning('wantedDone')
            keys[8]()
            assert(#store:read().wantedSpecies==2 and ui.model.screen~='wantedDone')
            leaveRoom(); keys[6](); assert(ui.model.screen~='wantedDone')
            P.action(ui,tab('monsters')); planning('wanted')
            assert(not row('t1') and row('t2').actions[1].id=='removeWanted')
            P.action(ui,modelAction('wantedDone')); assert(row('t1')); planning('wantedDone')
            assert(not tab('monsters').disabled)
            P.action(ui,tab('monsters')); planning('wanted')
            assert(row('t2') and not row('t1'))
            P.action(ui,modelAction('wantedDone')); planning('wantedDone')
            P.action(ui,row('t1').actions[1],'t1')
            local saved=store:read()
            assert(#saved.wantedSpecies==1 and saved.wantedSpecies[1]=='t2')
            leaveRoom(); keys[6](); assert(ui.model.screen~='wantedDone')
        """)
