"""Exercise the real controller hints without a controller or game process."""
import unicodedata
from unittest import TestCase

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class PadCopyTests(TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            L=require('synth_locale')
            P=require('pad_copy')
        """)

    def test_every_mode_has_a_short_localized_line(self):
        expected = {
            "normal": ("LB/RB", "LT/RT", "A", "B", "View"),
            "preview": ("X", "Y", "Menu", "View"),
            "review": ("A", "B", "Y"),
            "edit": ("Steam+X", "B"),
            "guide": ("B",),
            "number": ("-1/+1", "A", "B"),
        }
        languages = list(self.vm.eval("L.option('').values").values())
        self.assertEqual(len(languages), 9)
        locale, pad = self.vm.globals().L, self.vm.globals().P
        seen = {mode: {} for mode in (*expected, "setting", "description")}
        for code in languages:
            locale.set(code)
            lines = {mode: pad.legend(mode) for mode in expected}
            self.assertEqual(len(set(lines.values())), len(expected))
            lines.update(setting=pad.setting(), description=pad.description())
            for mode, text in lines.items():
                with self.subTest(code=code, mode=mode):
                    self.assertTrue(locale.readableName(text))
                    # This number hint uses characters common to both scripts.
                    other = seen[mode].get(text)
                    if other is not None:
                        self.assertEqual(mode, "number")
                        self.assertEqual({other, code}, {"zh-Hans", "zh-Hant"})
                    seen[mode][text] = code
                    if mode == "description":
                        self.assertIn("L3", text)
                        self.assertNotIn("R3", text)
                    elif mode in expected:
                        # Treat wide CJK glyphs as two columns. Engine clipping
                        # and actual font metrics still need an in-game check.
                        width = sum(2 if unicodedata.east_asian_width(ch) in "WF" else 1 for ch in text)
                        self.assertLessEqual(width, 65)
                        for token in expected[mode]:
                            self.assertIn(token, text)

    def test_mode_and_language_fallbacks_do_not_leak_other_fields(self):
        self.vm.execute("""
            assert(L.current()=='en')
            local initial=P.legend('normal')
            assert(P.legend()==initial and P.legend('unknown')==initial)
            assert(P.legend('setting')==initial and P.legend('description')==initial)
            assert(P.description():find('both slots empty',1,true))
            assert(P.legend('preview'):find('Review',1,true))
            L.set('zh-Hans')
            assert(P.legend('preview'):find('核对',1,true))
            assert(P.legend('normal')~=initial and P.legend()==P.legend('normal'))
            L.set('invalid')
            assert(P.legend('normal')==initial)
        """)
