"""Offline tests for the explicit, engine-mediated guide action."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class TeamGuideTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            lookups,checks,opened=0,0,{}
            system={
                IsValid=function() return true end,
                CanLaunchURL=function(self,url)
                    assert(self==system)
                    checks=checks+1
                    checked=url
                    return true
                end,
                LaunchURL=function(self,url)
                    assert(self==system and checked==url)
                    opened[#opened+1]=url
                end
            }
            function StaticFindObject(path)
                lookups=lookups+1
                assert(path=='/Script/Engine.Default__KismetSystemLibrary')
                return system
            end
            guide=require('team_guide')
        """)

    def test_only_click_dispatches_once_to_default_browser(self):
        self.vm.execute("""
            local a='https://gamewith.jp/monsters4/594675'
            local b='https://game8.jp/dqm4/851704'
            assert(guide.valid(a)==true and guide.valid(b)==true)
            assert(lookups==0 and checks==0 and #opened==0)
            assert(guide.open(a)==true and #opened==1 and opened[1]==a)
            assert(guide.open(b)==true and #opened==2 and opened[2]==b)
            assert(checks==2 and lookups==2)
        """)

    def test_rejects_everything_except_exact_article_urls_before_engine_lookup(self):
        self.vm.execute(r"""
            local base='https://gamewith.jp/monsters4/'
            assert(guide.valid(nil)==false and guide.open(nil)==false)
            for _,url in ipairs({
                {},42,false,'',base,'http://gamewith.jp/monsters4/1','file:///1',
                'https://gamewithXjp/monsters4/1','https://game8.jp.example.org/dqm4/1',
                'https://game8.jp@other.example/dqm4/1','https://game8.jp/monsters4/1',
                'https://ggene.site/dqm4/anything/', 'https://ggene.site/dqm4/dqm4-online-renshou/?x',
                'https://gamewith.jp/dqm4/1','https://game8.jp/dqm4/1?x=1',
                base..'../1',base..'1/',base..'1#section',base..'%31',base..'１',
                base..'1\n',base..'2\0foo',base..'1;2'
            }) do
                assert(guide.valid(url)==false and guide.open(url)==false)
            end
            assert(lookups==0 and checks==0 and #opened==0)
        """)

    def test_unavailable_engine_or_refused_url_is_a_recoverable_failure(self):
        self.vm.execute("""
            local url='https://game8.jp/dqm4/851704'
            local sys=system
            system=nil
            assert(guide.open(url)==false)
            system=sys
            system.IsValid=function() return false end
            assert(guide.open(url)==false and checks==0)
            system.IsValid=function() return true end
            system.CanLaunchURL=function() return false end
            assert(guide.open(url)==false and #opened==0)
            system.CanLaunchURL=nil
            assert(guide.open(url)==false and #opened==0)
            system.CanLaunchURL=function() return true end
            system.LaunchURL=nil
            assert(guide.open(url)==false)
            local attempts=0
            system.LaunchURL=function() attempts=attempts+1; error('bridge error') end
            assert(guide.open(url)==false and attempts==1)
            StaticFindObject=nil
            assert(guide.open(url)==false)
        """)
