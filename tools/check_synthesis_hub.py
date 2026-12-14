"""Smoke-test Synthesis Assist's settings with an installed Mod Hub and Lupa."""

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
    def __init__(self, legacy=False, game=None, old_language=None, ready=True):
        shared, self.logs = {}, []
        self.hub = runtime(shared, self.logs)
        self.mod = runtime(shared, self.logs)
        self.hub.execute("""
            registry = require('mh.registry')
            registry.dir = 'Mods/ModHub/'
            function entry() return assert(registry.entries.SynthesisAssist) end
        """)
        if legacy or old_language is not None:
            self.hub.eval("""function(language)
                assert(require('mh.store').saveFile(registry.dir .. 'settings/SynthesisAssist.lua',
                    '', {active=false, values={search=false, language=language}}))
            end""")(old_language)
        self.mod.globals().gameLanguage = game
        self.mod.globals().gameReady = ready
        self.mod.execute("""
            local now = os.time()
            simFrames = 0
            os.time = function(date)
                assert(date == nil)
                return now + math.floor(simFrames / 60)
            end
            package.preload.game_language = function()
                return {current=function() return gameLanguage end, ready=function() return gameReady end}
            end
            package.preload.UEHelpers = function() return {} end
            Key = {F1=112,F5=116,F6=117,F8=119,NUM_ZERO=96,NUM_FOUR=100,NUM_NINE=105}
            binds = {}
            RegisterKeyBind = function(k,f) assert(not binds[k]) binds[k]=f end
            RegisterLoadMapPreHook = function(f) mapTransition = f end
            LoopInGameThreadWithDelay = function(_, f) assert(not frame) frame = f end
            dofile('Mods/SynthesisAssist/Scripts/main.lua')
            client = require('modhub.client')
        """)
        self.boot_languages = set()
        self.capture_boot = not ready
        self.tick()

    def tick(self, frames=8):
        for _ in range(frames):
            self.mod.globals().simFrames += 1
            self.mod.globals().frame()
            self.hub.globals().registry.tick()
            if self.capture_boot:
                mod_code = self.mod.eval("require('synth_locale').current()")
                hub_name = self.hub.eval("""(function()
                    local e=registry.entries.SynthesisAssist
                    if not e or not e.model then return nil end
                    local d=e.model.byId.language
                    return d.names[e.model:get('language')]
                end)()""")
                self.boot_languages.add((mod_code, hub_name or LANGUAGES[mod_code][0]))
        errors = [msg for msg in self.logs if "applying the settings failed" in msg]
        if errors:
            raise AssertionError(errors)

    def select(self, code):
        changed = self.hub.eval("""function(name)
            local e = entry()
            local d = e.model.byId.language
            for _,value in ipairs(d.values) do
                if d.names[value] == name and e.model:set('language', value) then
                    registry.changed(e, false)
                    return true
                end
            end
        end""")(LANGUAGES[code][0])
        if not changed:
            raise AssertionError(f"Hub declined language change to {code}")
        self.tick()

    def verify(self, code, active):
        name, label, tab = LANGUAGES[code]
        self.hub.eval("""function(code, name, label, tab, active)
            local e = entry()
            assert(e.model and not e.error, e.error)
            local d = e.model.byId.language
            assert(#e.schema.tabs == 3 and e.schema.options[1].id == 'language')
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
            local batch,guide=e.schema.tabs[2],e.schema.tabs[3]
            assert(#batch>0 and #guide>0 and tab~=batch and batch~=guide and tab~=guide)
            assert(e.model.byId.scoutPosition.tab==guide)
            if code=='zh-Hans' then assert(batch=='批量合成' and guide=='抓怪指引') end
            local backup=e.model.byId.autoBackup
            assert(backup.kind=='bool' and backup.default==true and backup.tab==batch)
            assert(#backup.label>0 and #backup.help>0 and e.model:get('autoBackup')==false)
            for id,default in pairs({moleDlc=true,scoutOverlay=false,fastBatch=true,batchFiveX=true}) do
                local option=e.model.byId[id]
                assert(option.kind=='bool' and option.default==default and option.tab==((id=="moleDlc" or id=="scoutOverlay") and guide or batch))
                assert(#option.label>0 and #option.help>0 and e.model:get(id)==(not default))
                if code=='zh-Hans' then
                    local labels={moleDlc='有鼹鼠迷宫 DLC',scoutOverlay='常驻抓怪指引',fastBatch='加速批量合成'}
                    labels.batchFiveX='批量合成全程 5 倍速'
                    assert(option.label==labels[id])
                end
            end
            assert(e.model.state.active == active)
            local saved = assert(registry.loadData(e.id))
            assert(saved.values.language == code and saved.values.search == nil and saved.values.hoverHints==false)
            assert(saved.values.searchKey=='F5' and saved.values.historyKey=='Num 4')
            assert(saved.values.gamepad==false)
            assert(saved.values.autoBackup==false and saved.values.moleDlc==false and saved.values.scoutOverlay==true)
            assert(saved.values.fastBatch==false and saved.values.batchFiveX==false)
            assert(saved.values.scoutPosition=='left' and e.model:get('scoutPosition')=='left')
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
            assert(client.get('moleDlc')==false and client.get('scoutOverlay')==true)
            assert(client.get('fastBatch')==false and client.get('batchFiveX')==false)
            assert(client.get('scoutPosition')=='left')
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
        assert(e.model:get('moleDlc')==true and e.model:set('moleDlc',false))
        assert(e.model:get('scoutOverlay')==false and e.model:set('scoutOverlay',true))
        assert(e.model:get('fastBatch')==true and e.model:set('fastBatch',false))
        assert(e.model:get('batchFiveX')==true and e.model:set('batchFiveX',false))
        assert(e.model:get('scoutPosition')=='right' and e.model:set('scoutPosition','left'))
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
            assert(model:get('moleDlc')==true and model:set('moleDlc',false))
            assert(model:get('scoutOverlay')==false and model:set('scoutOverlay',true))
            assert(model:get('fastBatch')==true and model:set('fastBatch',false))
            assert(model:get('batchFiveX')==true and model:set('batchFiveX',false))
            assert(model:get('scoutPosition')=='right' and model:set('scoutPosition','left'))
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
          "backup, Mole DLC and scouting overlay defaults and overrides, shortcuts, master enable, filters, reserves and priorities preserved.")


def check_follow():
    def expect(session, code):
        session.tick(180)  # Polling is game-thread paced; three seconds elapse without a wall-clock sleep.
        name, label, tab = LANGUAGES[code]
        session.hub.eval("""function(name, label, tab)
            local e = entry()
            local d = e.model.byId.language
            local displayed = e.model:get('language')
            assert(d.names[displayed] == name, 'Hub shows '..tostring(d.names[displayed])..' instead of '..name)
            assert(d.label == label and d.tab == tab, 'Hub schema still uses the previous language')
            assert(#d.values == 9, 'Wrong number of selectable languages')
            assert(registry.loadData(e.id).values.language == displayed, 'Hub did not save its displayed choice')
        end""")(name, label, tab)
        assert session.mod.eval("require('synth_locale').current()") == code, f"Mod should show {code}"

    # Use fresh per-mod settings for the first launch, retaining only on-disk files between Sessions.
    session = Session(game="zh-Hans")
    expect(session, "zh-Hans")
    session.hub.execute("""
        local e=entry()
        assert(e.model:set('autoBackup', false) and e.model:set('hoverHints', false))
        registry.changed(e, false)
    """)
    session.select("fr")
    expect(session, "fr")
    session.hub.execute("unchangedModel = entry().model")
    saved = PERSISTED.read_bytes()
    session.mod.globals().gameLanguage = None
    session.mod.globals().mapTransition()
    expect(session, "fr")
    session.mod.globals().gameLanguage = "zh-Hans"
    expect(session, "fr")
    session.hub.execute("assert(entry().model == unchangedModel, 'Map change rebuilt an unchanged language menu')")
    assert PERSISTED.read_bytes() == saved, "A stable game language rewrote the player's settings"

    buffered = Session(game="en", ready=False)
    expect(buffered, "fr")  # The engine has a legal default before the saved game language is applied.
    buffered.mod.globals().gameLanguage = "zh-Hans"
    buffered.mod.globals().gameReady = True
    expect(buffered, "fr")
    assert buffered.boot_languages == {("fr", "Français")}, "A startup language replaced the manual override"
    buffered = Session(game="en", ready=False)
    expect(buffered, "fr")
    assert buffered.boot_languages == {("fr", "Français")}
    buffered.mod.globals().gameReady = True
    expect(buffered, "en")
    buffered.mod.globals().gameLanguage = "zh-Hans"
    expect(buffered, "zh-Hans")
    buffered.select("fr")
    expect(buffered, "fr")

    session = Session()  # Both Lua states restart before the game reports its first culture.
    expect(session, "fr")
    session.mod.globals().gameLanguage = "zh-Hans"
    expect(session, "fr")
    session.mod.globals().gameLanguage = "ja"
    expect(session, "ja")
    session.select("ko")
    expect(session, "ko")
    # A game language switch made between two sessions also clears the prior override.
    session = Session(game="de")
    expect(session, "de")
    session.mod.globals().gameLanguage = "zh-Hans"
    expect(session, "zh-Hans")  # Returning to an old game language cannot revive its French override.
    session.hub.execute("""
        local e=entry()
        assert(e.model:get('autoBackup') == false and e.model:get('hoverHints') == false)
        assert(e.model.state.active and registry.loadData(e.id).active)
    """)
    for old_language, first_choice in (("es", "es"), ("en", "zh-Hant")):
        session = Session(old_language=old_language, game="zh-Hant")
        expect(session, first_choice)
        session.mod.globals().gameLanguage = "it"
        expect(session, "it")
        session.hub.execute("assert(not entry().model.state.active and not registry.loadData(entry().id).active)")
    # While the title screen is still initializing, an explicit choice of English
    # is distinguishable from the old installation's untouched English default.
    session = Session(old_language="fr")
    session.select("en")
    session.mod.globals().gameLanguage = "ja"
    expect(session, "en")
    for game in LANGUAGES:
        session.mod.globals().gameLanguage = game
        expect(session, game)
    print("PASS: game language on first launch, manual override across map changes and cold starts, "
          "temporary unavailable culture, in-game and between-session language changes, legacy choice migration.")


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
            PERSISTED.unlink()
            check_follow()
        finally:
            os.chdir(previous)


if __name__ == "__main__":
    main()
