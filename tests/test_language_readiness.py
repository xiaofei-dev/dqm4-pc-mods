"""Exercise the transition from a fixed language to Auto after leaving the title."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import MAP_SCRIPTS, PACE_SCRIPTS


class LanguageReadinessTests(unittest.TestCase):
    def check_follow(self, saved, test):
        for scripts in (PACE_SCRIPTS, MAP_SCRIPTS):
            with self.subTest(mod=scripts.parent.name):
                vm = LuaRuntime()
                vm.globals().path = scripts.as_posix()
                vm.globals().saved = saved
                vm.execute("""
                    package.path=path..'/?.lua'
                    local now,ready,game=0,false,'en'
                    local probes,reads,ticks=0,0,0
                    os.time=function() ticks=ticks+1;return now end
                    package.loaded.game_language={
                        ready=function() probes=probes+1;return ready end,
                        current=function() reads=reads+1;return game end,
                    }
                    local current
                    local locale={
                        current=function() return current end,
                        set=function(code)
                            local changed=current~=code
                            current=code
                            return changed
                        end,
                    }
                    local f=require('language_follow').new('fixture',locale,{'en','de','fr'},
                        {en='English',de='Deutsch',fr='Français'},saved)
                """ + test)

    def test_manual_load_remembers_title_without_reading_language(self):
        self.check_follow('de', """
            for i=1,60 do assert(not f.poll()) end
            assert(current=='de' and probes==1 and reads==0,'throttle splash probes')
            now,ready=1,true
            assert(not f.poll() and probes==2 and reads==0,'seen title')
            local lastTick=ticks
            ready,game=false,'fr'
            for i=2,100 do now=i;assert(not f.poll()) end
            assert(ticks==lastTick and probes==2 and reads==0,'manual polling after startup')
            assert(f.apply('auto') and current=='fr' and f.token()=='auto' and reads==1)
            assert(not f.apply('auto') and reads==1 and probes==2)
            assert(f.apply('en') and current=='en')
            assert(f.apply('auto') and current=='fr' and reads==2 and probes==2)
        """)

    def test_auto_ignores_splash_and_retries_unavailable_language_after_title(self):
        self.check_follow('fr/fr', """
            assert(not f.poll() and current=='fr' and probes==1 and reads==0)
            now,ready,game=1,true,nil
            assert(not f.poll() and current=='fr' and probes==2 and reads==1)
            now,ready,game=2,false,'de'
            assert(f.poll() and current=='de' and probes==2 and reads==2)
            now,game=3,'invalid'
            assert(not f.poll() and current=='de' and f.token()=='auto')
        """)
