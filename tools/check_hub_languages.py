"""Exercise both mods' language controls with mock UE and Mod Hub callbacks."""
import argparse
from pathlib import Path
import re
import unicodedata

from lupa.lua54 import LuaRuntime


LANGUAGES = {
    "en": "English", "fr": "Français", "it": "Italiano", "de": "Deutsch",
    "es": "Español", "zh-Hans": "简体中文", "zh-Hant": "繁體中文", "ja": "日本語", "ko": "한국어",
}
LABELS = dict(zip(LANGUAGES, ("Language", "Langue", "Lingua", "Sprache", "Idioma", "语言", "語言", "言語", "언어")))
TRANSLATION = re.compile(r'\bt\(\s*"([^"\n]*)"\s*,\s*"([^"\n]*)"\s*\)')
FORMAT = re.compile(r"%(?:\d+\$)?[-+ #0]*\d*(?:\.\d+)?[cdEefgiouXxqs%]")


def boot(directory):
    lua = LuaRuntime()
    lua.globals().scripts = (directory / "Scripts").as_posix()
    lua.execute("""
        package.path = scripts .. "/?.lua;" .. package.path
        function noop() end
        function StaticFindObject(path)
            if path:find("Internationalization", 1, true) then
                error("The mod queried the game language")
            end
        end
        function RegisterLoadMapPreHook() end
        function LoopInGameThreadWithDelay() end
        function LoopInGameThreadAfterFrames() end
        EngineTickAvailable = true
        registrations = 0
        package.loaded["modhub.client"] = {
            register=function(s) schema=s; registrations=registrations+1 end,
            onApply=function(fn) apply=fn end, status=noop, tick=noop,
            connected=function() return false end,
        }
        package.loaded["mh.store"] = {readFile=noop, loadFile=noop}
        for _, id in ipairs({"runspeed", "scout_movement", "scout_speed", "tempo.battle", "tempo.doors",
                "minimap_view", "mapitems", "fullmap_view", "fullmap_chests", "mimic_visibility"}) do
            package.loaded[id] = {resetScout=noop}
        end
        package.loaded["tempo.encounter"] = {onStart=noop}
        package.loaded.map_pins = {new=function() return {} end}
        print = noop
        dofile(scripts .. "/main.lua")
        values = {}
        for _, opt in ipairs(schema.options) do values[opt.id]=opt.default end
        function selectLanguage(code)
            values.language = code
            apply(values, true)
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
    general = ["language", "medalDisplay"] if directory.name == "MinimapExplorer" else ["language"]
    groups = {"General": general, **feature_tabs}
    assert baseline_ids == [key for keys in groups.values() for key in keys]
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
        assert opt.kind == "list" and opt.default == "en" and opt.label == LABELS[code]
        assert opt["global"] is True, "Resetting gameplay options must preserve the language"
        assert list(opt["values"].values()) == list(LANGUAGES)
        assert dict(opt.names.items()) == LANGUAGES and opt.names[code] == name
        tabs = list(schema.tabs.values())
        assert len(set(tabs)) == len(tabs)
        assert tabs == [expected(tab) for tab in groups]
        assert schema.noPresets is True and not schema.presets
        assert "LB/RB" in opt.help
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
            for attr in ("kind", "default", "min", "max", "step", "disabledBy", "disabledIf"):
                assert current[attr] == base[attr], (code, current.id, attr)
            for attr in ("label", "help", "disabledText", "onText", "offText"):
                if base[attr] is not None:
                    assert current[attr] == expected(base[attr]), (code, current.id, attr)
        before = g.registrations
        g.selectLanguage(code)
        assert g.registrations == before, "Identical settings must keep the current page"
    for bad in ("auto", "not-a-language", None):
        g.selectLanguage(bad)
        assert g.schema.description == baseline.description
    print(f"PASS {directory.name}: nine manual menu languages and {len(source)} translated messages.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("game_pace", type=Path)
    parser.add_argument("minimap_explorer", type=Path)
    args = parser.parse_args()
    for mod in (args.game_pace, args.minimap_explorer):
        check(mod.resolve())
