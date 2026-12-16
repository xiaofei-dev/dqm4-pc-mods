"""Exercise game and manual languages with mocked UE and an optional real Mod Hub."""
import argparse
import os
from pathlib import Path
import re
import tempfile
import unicodedata

from lupa.lua54 import LuaRuntime


LANGUAGES = {
    "en": "English", "fr": "Français", "it": "Italiano", "de": "Deutsch",
    "es": "Español", "zh-Hans": "简体中文", "zh-Hant": "繁體中文", "ja": "日本語", "ko": "한국어",
}
AUTO = dict(zip(LANGUAGES, ("Auto (game)", "Auto (jeu)", "Auto (gioco)", "Auto (Spiel)", "Auto (juego)", "自动（跟随游戏）", "自動（跟隨遊戲）", "自動（ゲーム）", "자동 (게임)")))
LABELS = dict(zip(LANGUAGES, ("Language", "Langue", "Lingua", "Sprache", "Idioma", "语言", "語言", "言語", "언어")))
TRANSLATION = re.compile(r'\b(?:t|tab)\(\s*"([^"\n]*)"\s*,\s*"([^"\n]*)"\s*\)')
FORMAT = re.compile(r"%(?:\d+\$)?[-+ #0]*\d*(?:\.\d+)?[cdEefgiouXxqs%]")


ENGINE = """
        function noop() end
        local valid=function() return true end
        local title={IsValid=valid}
        local widget={IsValid=valid,IsVisible=valid,IsInViewport=valid,HasAnyFlags=noop,
            GetRenderOpacity=function() return 1 end}
        package.loaded.UEHelpers={GetGameViewportClient=function() return title end}
        function StaticFindObject(path)
            if path=="/Script/Engine.Default__KismetInternationalizationLibrary" then
                return {IsValid=valid,GetCurrentLanguage=function() return gameLanguage end}
            elseif path=="/Script/Blossom.UITitleScreenWidget" then return title
            elseif path=="/Script/UMG.Default__WidgetBlueprintLibrary" then
                return {IsValid=valid,GetAllWidgetsOfClass=function(_,_,out,cls)
                    if cls==title and gameReady then out[1]=widget end
                end}
            end
        end
        function RegisterLoadMapPreHook(fn) travel=fn end
        function LoopInGameThreadWithDelay() end
        function LoopInGameThreadAfterFrames(_,fn) frame=fn end
        EngineTickAvailable = true
        seconds=os.time()
        os.time=function() return seconds end
        for _, id in ipairs({"runspeed", "scout_movement", "scout_speed", "tempo.battle", "tempo.doors",
                "minimap_view", "mapitems", "fullmap_view", "fullmap_chests", "mimic_visibility"}) do
            package.loaded[id] = {resetScout=noop, reset=noop, tick=noop}
        end
        package.loaded["tempo.encounter"] = {onStart=noop, tick=noop}
        package.loaded.map_pins = {new=function() return {} end}
"""


def boot(directory):
    lua = LuaRuntime()
    lua.globals().scripts = (directory / "Scripts").as_posix()
    lua.execute(ENGINE + """
        package.path = scripts .. "/?.lua;" .. package.path
        registrations = 0
        package.loaded["modhub.client"] = {
            register=function(s) schema=s; registrations=registrations+1 end,
            onApply=function(fn) apply=fn end, status=noop, tick=noop,
            connected=function() return true end,
        }
        package.loaded["mh.store"] = {readFile=noop, loadFile=noop}
        print = noop
        dofile(scripts .. "/main.lua")
        values = {}
        for _, opt in ipairs(schema.options) do values[opt.id]=opt.default end
        function selectLanguage(code)
            local changed=values.language~=code and {"language"} or {}
            values.language = code
            apply(values, true, changed, false)
        end
        function game(tag)
            gameLanguage,gameReady=tag,true
            seconds=seconds+3
            for i=1,60 do frame() end
        end
    """)
    return lua


def check(directory):
    scripts = directory / "Scripts"
    source = {}
    for file in scripts.rglob("*.lua"):
        for zh, en in TRANSLATION.findall(file.read_text(encoding="utf-8-sig")):
            assert en not in source or zh == source[en], (en, zh, source.get(en))
            source[en] = zh

    lua = boot(directory)
    g = lua.globals()
    baseline = g.schema
    assert lua.eval("require('ui_locale').current()") == "en"
    assert baseline.options[1].label == "Language"
    catalogs = lua.eval("package.loaded.ui_strings")
    assert set(catalogs.keys()) == set(LANGUAGES) - {"en", "zh-Hans"}
    baseline_ids = [o.id for o in baseline.options.values()]
    assert len(set(baseline_ids)) == len(baseline_ids)
    assert baseline_ids[0] == "language"
    # IDs remain stable across both the original tabbed and the single-page
    # menus. Each mod now has a dedicated General tab for Language.
    feature_tabs = (
        {"Minimap": ["zoom", "medals", "chests", "wood", "gather", "containers"],
         "Area map": ["mapIconSize", "mapMedals", "mapChests", "mapWood", "mapGather", "mapContainers"]}
        if directory.name == "MinimapExplorer" else
        {"Running": ["runEnabled", "movement.runSpeed", "rulaEnabled"],
         "Tempo": ["tempoEnabled", "encounter", "doors", "battle"],
         "Scouting": ["scoutEnabled", "speed", "moveWhileScouting"]}
    )
    general = ["language", "medalDisplay", "mapLootPotsOnly"] if directory.name == "MinimapExplorer" else ["language"]
    groups = {"General": general, **feature_tabs}
    assert baseline_ids == [key for keys in groups.values() for key in keys]
    help_texts = set()
    for code, name in LANGUAGES.items():
        translations = source if code == "zh-Hans" else catalogs[code]
        if code != "en":
            assert set(translations.keys()) == set(source), (directory.name, code, set(source) - set(translations.keys()))
            for english in source:
                translated = translations[english]
                assert translated.strip() and FORMAT.findall(english) == FORMAT.findall(translated), (code, english, translated)
        def expected(text):
            if code == "en":
                return text
            # Area-map help appends one shared shortcut hint to the same
            # category explanation that appears on the circular map.
            hint = "With the area map open, press F7 to cycle through enabled categories."
            if directory.name == "MinimapExplorer" and text.endswith(" " + hint):
                return translations[text.removesuffix(" " + hint)] + " " + translations[hint]
            return translations[text]
        g.selectLanguage(code)
        assert lua.eval("require('ui_locale').current()") == code
        schema = g.schema
        assert [o.id for o in schema.options.values()] == baseline_ids
        opt = schema.options[1]
        assert opt.kind == "list" and opt.default == "auto" and opt.label == LABELS[code]
        assert opt["global"] is True, "Resetting gameplay options must preserve the language"
        assert list(opt["values"].values()) == ["auto", *LANGUAGES]
        assert dict(opt.names.items()) == {**LANGUAGES, "auto": AUTO[code]} and opt.names[code] == name
        tabs = list(schema.tabs.values())
        assert len(set(tabs)) == len(tabs)
        assert tabs == [expected(tab) for tab in groups]
        for english, title in zip(groups, tabs):
            for translated in [english, source[english], *(lang[english] for lang in catalogs.values())]:
                assert schema.tabAliases[translated] == title, (directory.name, code, translated, title)
        assert schema.noPresets is True and not schema.presets
        assert "LB/RB" in opt.help
        assert opt.help == lua.eval("require('ui_locale').help()") and opt.help not in help_texts
        help_texts.add(opt.help)
        for tab, keys in groups.items():
            assert [o.id for o in schema.options.values() if o.tab == expected(tab)] == keys
        assert [o.id for o in schema.options.values() if o["global"]] == ["language"]
        for tab in tabs:
            # Each tab occupies a fixed 110-unit Mod Hub button.
            units = sum(2 if unicodedata.east_asian_width(ch) in ("F", "W") else 1 for ch in tab)
            assert units <= 10, (code, tab)
        assert len({(o.tab, o.label) for o in schema.options.values()}) == len(schema.options)
        assert tabs == [expected(t) for t in baseline.tabs.values()]
        assert opt.tab == tabs[0] and schema.description == expected(baseline.description)
        if directory.name == "MinimapExplorer":
            options = {o.id: o for o in schema.options.values()}
            pots = options["mapLootPotsOnly"]
            assert pots.tab == tabs[0] and pots.kind == "bool" and pots.default is True
            assert tabs[0] in options["containers"].help
            display = options["medalDisplay"]
            assert display.kind == "list" and display.default == "always"
            assert list(display["values"].values()) == ["manual", "always", "focus"]
            for val in display["values"].values():
                assert display.names[val] == expected(baseline.options[2].names[val])
            for key in ("medals", "chests", "wood", "gather", "containers"):
                mini, area = options[key], options["map" + key.capitalize()]
                assert mini.kind == area.kind == "bool" and mini.default and area.default
                assert mini.tab == tabs[1] and area.tab == tabs[2]
                assert mini.label == area.label and area.help.startswith(mini.help)
                assert "F7" in area.help and "F7" not in mini.help
            assert "F7" in schema.description
        for idx, current in schema.options.items():
            base = baseline.options[idx]
            assert current.tab == expected(base.tab)
            for attr in ("kind", "default", "min", "max", "step", "disabledIf"):
                assert current[attr] == base[attr], (code, current.id, attr)
            # 1.3 conditions contain a localized reason and one or more predicates.
            if isinstance(base.disabledBy, (str, type(None))):
                assert current.disabledBy == base.disabledBy, (code, current.id)
            else:
                assert len(current.disabledBy) == len(base.disabledBy)
                for key, rule in base.disabledBy.items():
                    actual = current.disabledBy[key]
                    assert actual.text == expected(rule.text), (code, current.id, rule.text)
                    def terms(r):
                        return [(p.by, p["is"]) for p in (r.all.values() if r.all else [r])]
                    assert terms(actual) == terms(rule), (code, current.id, key)
            for attr in ("label", "help", "disabledText", "onText", "offText"):
                if current.id == "language" and attr == "help":
                    continue  # The game-language policy has its own nine-language table.
                if base[attr] is not None:
                    assert current[attr] == expected(base[attr]), (code, current.id, attr)
        before = g.registrations
        g.selectLanguage(code)
        assert g.registrations == before, "Identical settings must keep the current page"
    lua = boot(directory)
    g = lua.globals()
    for code in LANGUAGES:
        g.game(code)
        opt = g.schema.options[1]
        assert opt.default == "auto" and opt.label == LABELS[code]
        assert dict(opt.names.items()) == {**LANGUAGES, "auto": AUTO[code]}
        # An explicit choice equal to the current game language must pin it.
        g.selectLanguage(code)
        before = g.registrations
        for tag in (None, "pt-BR", "zh", code, *LANGUAGES):
            g.game(tag)
        for stale in ("not-a-language", None, f"it/{code}"):
            g.selectLanguage(stale)
        assert lua.eval("require('ui_locale').current()") == code
        assert lua.eval("require('ui_locale').token()") == code
        assert g.registrations == before, "Game changes interfered with the manual setting"
        g.selectLanguage("auto")
        assert lua.eval("require('ui_locale').current()") == "ko"
        assert lua.eval("require('ui_locale').token()") == "auto"
        before = g.registrations
        for tag in (None, "pt-BR", "zh", "ko-KR"):
            g.game(tag)
        assert g.registrations == before
    for chosen in LANGUAGES:
        legacy = boot(directory)
        legacy.globals()["values"].language = chosen
        legacy.execute("apply(values, true, {'language'}, true)")
        legacy.globals().game("zh-TW")
        legacy.globals().game("it")
        assert legacy.eval("require('ui_locale').token()") == chosen
        assert legacy.eval("require('ui_locale').current()") == chosen
    print(f"PASS {directory.name}: nine game and manual languages and {len(source)} translated messages.")


def check_registry(hub, directories):
    """Run independent mod clients against a common, disk-backed Hub registry."""
    from check_synthesis_hub import HUB, copy_scripts, runtime

    mods = {d.name: Path("Mods") / d.name / "Scripts" for d in directories}
    overrides = {"GamePace": "fr", "MinimapExplorer": "ko"}
    custom = {"GamePace": {"moveWhileScouting": False, "movement.runSpeed": 2.2},
              "MinimapExplorer": {"mapLootPotsOnly": False, "zoom": 1.8}}

    def start(dual=False):
        shared, logs = {}, []
        registry = runtime(shared, logs)
        registry.execute("""
            R=require("mh.registry")
            R.dir="Mods/ModHub/"
            function choose(id,code,custom)
                local e=assert(R.entries[id])
                assert(e.model:set("language",code))
                for key,value in pairs(custom) do assert(e.model:set(key,value),key) end
                if e.model.state.active then assert(e.model:setActive(false)) end
                R.changed(e,false)
            end
            function verify(id,token,name,label,active,custom)
                local e=assert(R.entries[id],id)
                assert(e.model and not e.error,e.error)
                local lang=e.model.byId.language
                local saved=assert(R.loadData(id))
                assert(e.model:get("language")==token,id.." displays "..tostring(e.model:get("language")).." not "..token)
                assert(lang.names[token]==name and lang.label==label and #lang.values==10 and lang.default=="auto",id)
                assert(saved.values.language==token and saved.active==active and e.model.state.active==active,id)
                for key,value in pairs(custom) do
                    assert(e.model:get(key)==value and saved.values[key]==value,id.." lost "..key)
                end
            end
        """)
        if dual:
            registry.globals().R.dir = "ue4ss/Mods/ModHub/"
        clients = {}
        for name, scripts in mods.items():
            vm = clients[name] = runtime(shared, logs)
            vm.execute(ENGINE)
            if dual:
                vm.execute("package.searchpath = nil")
            vm.globals().dofile((scripts / "main.lua").as_posix())
            vm.execute("client=require('modhub.client'); locale=require('ui_locale')")

        def expect(tag, scope, manual=False, ready=True):
            for vm in clients.values():
                vm.globals().gameLanguage = tag
                vm.globals().gameReady = ready
            for i in range(150):
                for vm in clients.values():
                    if i % 60 == 0:
                        vm.globals().seconds += 1
                    vm.globals().frame()
                registry.globals().R.tick()
            assert not any("failed" in line for line in logs), logs
            for name, vm in clients.items():
                explicit = overrides if manual is True else manual or {}
                token = explicit.get(name, "auto")
                code = explicit.get(name, scope)
                label = AUTO[code] if token == "auto" else LANGUAGES[code]
                registry.globals().verify(name, token, label, LABELS[code], not configured,
                                          registry.table_from(custom[name] if configured else {}))
                assert vm.eval("client.get('language')") == vm.eval("locale.token()") == token, name
                assert vm.eval("locale.current()") == code, name
                assert vm.eval("client.isActive()") is not configured

        return registry, expect

    original = Path.cwd()
    with tempfile.TemporaryDirectory(prefix="field-hub-") as tmp:
        try:
            os.chdir(tmp)
            copy_scripts(hub, HUB / "Scripts")
            for directory in directories:
                copy_scripts(directory / "Scripts", mods[directory.name])
            (HUB / "settings").mkdir(parents=True)
            configured = False
            registry, expect = start()
            expect("zh-CN", "zh-Hans")
            for name in mods:
                registry.globals().choose(name, overrides[name], registry.table_from(custom[name]))
            configured = True
            expect("zh-Hans", "zh-Hans", manual=True)
            # Discard all Lua state. The boot culture must not overwrite an override.
            registry, expect = start()
            expect("en", "zh-Hans", manual=True, ready=False)
            expect(None, "zh-Hans", manual=True)
            expect("zh-SG", "zh-Hans", manual=True)
            expect("ja-JP", "ja", manual=True)
            expect("zh-CN", "zh-Hans", manual=True)
            registry, expect = start()
            expect("zh_TW", "zh-Hant", manual=True)
            for game in LANGUAGES:
                expect(game, game, manual=True)
            registry.globals().choose("MinimapExplorer", "auto", registry.table_from({}))
            expect("ja-JP", "ja", manual={"GamePace": "fr"})
            registry, expect = start()
            expect("zh-SG", "zh-Hans", manual={"GamePace": "fr"})
            registry.globals().choose("GamePace", "auto", registry.table_from({}))
            expect("zh-SG", "zh-Hans")
            registry, expect = start()
            expect("it", "it")
            # Replay field settings from the old game/choice format on disk.
            for name in mods:
                path = HUB / "settings" / (name + ".lua")
                data = path.read_text("utf8")
                value = "zh-Hans/en" if name == "GamePace" else "zh-Hans/zh-Hans"
                assert 'language = "auto"' in data
                path.write_bytes(data.replace('language = "auto"', f'language = "{value}"').encode())
            registry, expect = start()
            expect("de", "zh-Hans", manual={"GamePace":"en"}, ready=False)
            expect("de", "de", manual={"GamePace":"en"})
            registry, expect = start()
            expect("ja", "ja", manual={"GamePace":"en"})

            # UE4SS can find Lua modules in a second copy of the Hub. Settings
            # must follow the active main.lua even without package.searchpath.
            shadow = {path: path.read_bytes() for path in (HUB / "settings").glob("*.lua")}
            active = Path("ue4ss") / HUB
            (active / "Scripts").mkdir(parents=True)
            (active / "Scripts/main.lua").touch()
            (active / "settings").mkdir()
            for name in mods:
                path = HUB / "settings" / (name + ".lua")
                key = "en" if name == "GamePace" else "auto"
                value = f'zh-Hans/{overrides[name]}'
                (Path("ue4ss") / path).write_bytes(shadow[path].replace(
                    f'language = "{key}"'.encode(), f'language = "{value}"'.encode()))
            for game in ("ja", "es"):
                registry, expect = start(dual=True)
                expect(game, game, manual=True)
                assert all(path.read_bytes() == data for path, data in shadow.items())
        finally:
            os.chdir(original)
    print("PASS: real Mod Hub cold starts, independent overrides, game switches and retained settings.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("game_pace", type=Path)
    parser.add_argument("minimap_explorer", type=Path)
    parser.add_argument("--hub-scripts", type=Path)
    args = parser.parse_args()
    mods = (args.game_pace.resolve(), args.minimap_explorer.resolve())
    for mod in mods:
        check(mod)
    if args.hub_scripts:
        check_registry(args.hub_scripts.resolve(), mods)
