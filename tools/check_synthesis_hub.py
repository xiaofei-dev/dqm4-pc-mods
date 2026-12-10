"""Smoke-test Synthesis Assist's language settings with an installed Mod Hub and Lupa."""

import argparse
import os
import shutil
import tempfile
from pathlib import Path

from lupa.lua54 import LuaRuntime


ROOT = Path(__file__).resolve().parents[1]
HUB = Path("Mods/ModHub")
SYNTH = Path("Mods/SynthesisAssist/Scripts")
PERSISTED = HUB / "settings/SynthesisAssist.lua"
# Independent expectations for the schema the Hub actually renders.
LANGUAGES = {
    "en": ("English", "Language", "Settings"),
    "fr": ("Français", "Langue", "Réglages"),
    "it": ("Italiano", "Lingua", "Opzioni"),
    "de": ("Deutsch", "Sprache", "Optionen"),
    "es": ("Español", "Idioma", "Ajustes"),
    "zh-Hans": ("简体中文", "语言", "设置"),
    "zh-Hant": ("繁體中文", "語言", "設定"),
    "ja": ("日本語", "言語", "設定"),
    "ko": ("한국어", "언어", "설정"),
}


def copy_scripts(source, destination):
    for src in source.rglob("*.lua"):
        target = destination / src.relative_to(source)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(src, target)


def runtime(shared, logs):
    vm = LuaRuntime(unpack_returned_tuples=True)
    vm.globals().shared_read = shared.get
    vm.globals().shared_write = shared.__setitem__
    vm.globals().print = logs.append
    vm.execute("""
        package.path = 'Mods/ModHub/Scripts/?.lua'
        ModRef = {
            GetSharedVariable = function(_, k) return shared_read(k) end,
            SetSharedVariable = function(_, k, v) shared_write(k, v) end,
        }
    """)
    return vm


class Session:
    def __init__(self, legacy=False):
        shared, self.logs = {}, []
        self.hub = runtime(shared, self.logs)
        self.mod = runtime(shared, self.logs)
        self.hub.execute("""
            registry = require('mh.registry')
            registry.dir = 'Mods/ModHub/'
            function entry() return assert(registry.entries.SynthesisAssist) end
        """)
        if legacy:
            # A real pre-language store must acquire the new language default during migration.
            self.hub.execute("""
                assert(require('mh.store').saveFile(registry.dir .. 'settings/SynthesisAssist.lua',
                    '', {active=false, values={search=false}}))
            """)
        self.mod.execute("""
            package.preload.UEHelpers = function() return {} end
            Key = {F1=112,F5=116,F6=117,F8=119,NUM_ZERO=96,NUM_FOUR=100,NUM_NINE=105}
            binds = {}
            RegisterKeyBind = function(k,f) assert(not binds[k]) binds[k]=f end
            RegisterLoadMapPreHook = function() end
            LoopInGameThreadWithDelay = function(_, f) assert(not frame) frame = f end
            dofile('Mods/SynthesisAssist/Scripts/main.lua')
            client = require('modhub.client')
        """)
        self.tick()

    def tick(self):
        for _ in range(8):
            self.mod.globals().frame()
            self.hub.globals().registry.tick()
        errors = [msg for msg in self.logs if "applying the settings failed" in msg]
        if errors:
            raise AssertionError(errors)

    def select(self, code):
        changed = self.hub.eval("""function(code)
            local e = entry()
            if not e.model:set('language', code) then return false end
            registry.changed(e, false)
            return true
        end""")(code)
        if not changed:
            raise AssertionError(f"Hub declined language change to {code}")
        self.tick()

    def verify(self, code, active):
        name, label, tab = LANGUAGES[code]
        self.hub.eval("""function(code, name, label, tab, active)
            local e = entry()
            assert(e.model and not e.error, e.error)
            local d = e.model.byId.language
            assert(#e.schema.tabs == 1 and e.schema.options[1].id == 'language')
            assert(d.kind == 'list' and #d.values == 9 and d.default == 'en')
            assert(e.model:get('language') == code and d.names[code] == name)
            assert(d.label == label and d.tab == tab and e.schema.tabs[1] == tab)
            assert(not e.model.byId.search)
            for _,id in ipairs({'searchKey','historyKey'}) do
                local entry=e.model.byId[id]
                assert(entry.tab==tab and entry.kind=='list' and #entry.help>0 and #entry.label>0)
                local other=e.model:get(id=='historyKey' and 'searchKey' or 'historyKey')
                for _,key in ipairs(entry.values) do assert(key~=other) end
            end
            assert(e.model:get('searchKey')=='F5' and e.model:get('historyKey')=='Num 4')
            assert(e.schema.description:find('F5',1,true) and e.schema.description:find('Num 4',1,true))
            assert(not e.schema.description:find('F6',1,true))
            local h=e.model.byId.hoverHints
            assert(h.kind=='bool' and h.default==true and h.tab==tab and #h.help>0)
            assert(e.model:get('hoverHints')==false)
            local pad=e.model.byId.gamepad
            assert(pad.kind=='bool' and pad.default==true and pad.tab==tab and #pad.help>0)
            assert(e.model:get('gamepad')==false)
            local backup=e.model.byId.autoBackup
            assert(backup.kind=='bool' and backup.default==true and backup.tab==tab)
            assert(#backup.label>0 and #backup.help>0 and e.model:get('autoBackup')==false)
            assert(e.model.state.active == active)
            local saved = assert(registry.loadData(e.id))
            assert(saved.values.language == code and saved.values.search == nil and saved.values.hoverHints==false)
            assert(saved.values.searchKey=='F5' and saved.values.historyKey=='Num 4')
            assert(saved.values.gamepad==false)
            assert(saved.values.autoBackup==false)
            assert(saved.active == active)
        end""")(code, name, label, tab, active)
        self.mod.eval("""function(code, active)
            assert(client.connected() and client.isActive() == active)
            assert(client.get('language') == code and client.get('search') == nil)
            assert(client.get('searchKey')=='F5' and client.get('historyKey')=='Num 4')
            assert(require('synth_locale').keys('F5 / F6')=='Num 4 / F5')
            assert(require('synth_locale').current() == code)
            assert(client.get('hoverHints')==false)
            assert(client.get('gamepad')==false)
            assert(client.get('autoBackup')==false)
        end""")(code, active)


def check():
    session = Session(legacy=True)
    session.mod.execute("""
        local p = require('synthesis_settings').open()
        local s = assert(p:read())
        s.minLevel, s.maxPlus, s.maxPointGap = 37, 11, 150
        s.priorities = {'rank','talents','diversity','discovery'}
        assert(p:filters(s))
        assert(p:quota('smokeTalent', 3))
    """)

    def preferences():
        return {p.name: p.read_bytes() for p in Path(".").glob("SynthesisAssist-settings.[01]")}

    before = preferences()
    if len(before) != 2:
        raise AssertionError("Expected the two on-disk synthesis preference slots")
    # Return to English last so switching to the default is exercised as well.
    session.hub.execute("""
        local e=entry()
        assert(e.model:get('historyKey')=='F5' and e.model:get('searchKey')=='F6')
        assert(not e.model:set('historyKey','F6') and not e.model:set('searchKey','F5'))
        assert(e.model:set('historyKey','Num 4'))
        assert(e.model:get('hoverHints')==true)
        assert(e.model:set('hoverHints',false))
        assert(e.model:get('gamepad')==true and e.model:set('gamepad',false))
        assert(e.model:get('autoBackup')==true and e.model:set('autoBackup',false))
        registry.changed(e,false)
    """)
    session.tick()
    session.hub.execute("""
        local e=entry()
        assert(e.model:set('searchKey','F5'))
        registry.changed(e,false)
    """)
    session.tick()
    session.verify("en", False)
    active = False
    for code in [*list(LANGUAGES)[1:], "en"]:
        if code == "zh-Hans":
            active = True
            session.hub.execute("local e=entry() assert(e.model:setActive(true)) registry.changed(e, false)")
            session.tick()
        session.select(code)
        session.verify(code, active)
        if not PERSISTED.is_file():
            raise AssertionError("Hub did not save the settings under its normal per-mod path")
        # Discard both Lua states and the shared-variable channel, retaining only the store.
        session = Session()
        session.verify(code, active)
        session.hub.eval("""function(expected)
            local model = entry().model
            model:resetToGame()
            assert(model:get('language') == expected)
            assert(model:get('searchKey')=='F5' and model:get('historyKey')=='Num 4')
            assert(model:get('hoverHints') == true)
            assert(model:set('hoverHints', false))
            assert(model:get('gamepad')==true and model:set('gamepad',false))
            assert(model:get('autoBackup')==true and model:set('autoBackup',false))
        end""")(code)
        if preferences() != before:
            raise AssertionError(f"{code} changed saved filters, talent reserves or priority order")
    if session.hub.eval("type(registry.setOnline) == 'function'"):
        for reason, expected in (("OnlineScreenFixture", False), (None, True)):
            session.hub.globals().registry.setOnline(reason)
            session.tick()
            assert session.mod.eval("client.isActive()") == expected
            session.hub.execute("""
                local e = entry()
                assert(e.model.state.active and registry.loadData(e.id).active)
            """)
        print("PASS: Hub online pause and resume preserved the saved active setting.")
    print("PASS: 9 language switches and 9 cold restarts with the real Mod Hub registry; "
          "backup defaults on and persists when disabled, shortcuts, master enable, filters, reserves and priorities preserved.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--hub-scripts", required=True, type=Path,
                        help="Installed ModHub/Scripts directory containing mh/registry.lua")
    parser.add_argument("--synth-scripts", type=Path, default=ROOT / "mods/SynthesisAssist/Scripts")
    args = parser.parse_args()
    hub, synth = args.hub_scripts.resolve(), args.synth_scripts.resolve()
    for folder, files in ((hub, ("mh/registry.lua", "mh/store.lua", "modhub/client.lua")),
                          (synth, ("main.lua", "synth_locale.lua"))):
        for filename in files:
            if not (folder / filename).is_file():
                parser.error(f"Missing {folder / filename}")
    previous = Path.cwd()
    with tempfile.TemporaryDirectory(prefix="synthesis-hub-") as tmp:
        try:
            os.chdir(tmp)
            copy_scripts(hub, HUB / "Scripts")
            copy_scripts(synth, SYNTH)
            PERSISTED.parent.mkdir(parents=True)
            check()
        finally:
            os.chdir(previous)


if __name__ == "__main__":
    main()
