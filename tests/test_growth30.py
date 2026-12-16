"""Training an already bred monster must never be confused with another synthesis."""

import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class GraduationTrainingTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute(r"""
            package.path=scripts..'/?.lua;'..package.path
            local wire
            package.loadlib=function(_,symbol)
                assert(symbol=="roster_snapshot")
                return function() return wire end
            end
            local roster=require("roster")
            function read(personality,level,wisdom,size)
                wire="ROSTER2\nM\t9\t67\t0\t70\t0\t1\t0\t0\t\t"..level.."\t78:10\t79:5\t7a:0\n"
                    .."V\t9\t9999\t9999\t9999\t9999\t9999\t"..wisdom.."\nS\t1\nI\t9\t2\n"
                    .."B\t9\t"..(size or 'S').."\t"..personality.."\t6\t67\t6d\t67\t62\t6d\t73\n"
                return assert(roster.snapshot()).monsters[1]
            end
            locale=require('synth_locale')
            locale.set('zh-Hans')
            G=require('build_growth')
            db={species={g={rank='A',catalogId='ゴールデンスライム'},
                m={catalogId='おどるほうせき'},b={catalogId='ピッキー'},
                s={catalogId='ダークドレアム'}}}
            b={species='g',skills={'z','y','x'},focus=6,size='S'}
            function report(m) return G.project(m,db,b) end
        """)

    def test_maxed_at_old_personality_does_not_claim_new_personality_is_complete(self):
        self.vm.execute(r"""
            local m=read(11,100,9999)
            local s=require("build_card").make(b,db,m).growth
            local g,t=s.growth,s.growth.target
            assert(g.full and g.seedTotal==0 and g.capped==6)
            assert(not t.full and t.capped==5 and t.needsBook and not t.needsSize)
            assert(t.rows[6].now==1062 and t.rows[6].cap==1362 and t.rows[6].gap==300)
            assert(t.seedTotal==100 and s.role=="hint" and s.label:find("6/6") and s.label:find("5/6"))
            assert(s.caption:find("使用冷静之书") and s.caption:find("智力 ×100"))
            assert(m.personality=="気まぐれ" and m.baseStats[6]==9999 and m.favorite)
            local newer=report(read(6,100,1062)).target
            assert(not newer.needsBook and newer.seedTotal==100 and newer.capped==5)
            assert(report(read(6,100,1362)).target.full)
            assert(G.section(read(6,100,1362),db,b).role=="ok")
            assert(G.section(read(6,1,1362),db,b).role=="hint")
        """)

    def test_size_and_personality_are_applied_in_the_order_shown(self):
        self.vm.execute(r"""
            local m=read(0,100,9999,"L")
            local s=G.section(m,db,b)
            local target=s.growth.target
            assert(target.needsBook and target.needsSize)
            assert(s.caption:find("使用冷静之书")<s.caption:find("调整体型"))
            local w=target.rows[6]
            assert(w.now==895 and w.cap==1362 and w.seeds==156)
            local total=0
            for _,r in ipairs(target.rows) do total=total+math.ceil(r.gap/3) end
            assert(target.seedTotal==total)
            assert(m.size=='L' and m.personality=='普通')
        """)

    def test_adjustment_at_birth_and_intermediate_level_projections(self):
        self.vm.execute(r"""
            local m=read(0,1,400)
            local t=report(m).target
            assert(t.needsBook and t.rows[6].predicted==1326 and t.rows[6].seeds==12)
            assert(t.seedTotal==12)
            m.level=50
            t=report(m).target
            assert(not t.partial and t.interim and t.full==nil and t.seedTotal==nil)
            assert(t.rows[6].gap==962 and not t.rows[6].seeds)
            m.level=100
            m.baseStats[3]=nil
            t=report(m).target
            assert(t.partial and t.full==nil and t.seedTotal==nil)
        """)

    def test_no_final_training_advice_for_temporary_material(self):
        self.vm.execute(r"""
            local m=read(0,100,1162)
            assert(report(m).target.seedTotal==67)
            m.skills[1]=nil
            assert(not report(m).target)
            assert(G.section(m,db,b).role=="hint")
            m=read(0,100,1162)
            m.plus=69
            assert(not report(m).target)
            m.plus=70
            m.grandparents[4]='g'
            assert(not report(m).target)
            m.grandparents=nil
            assert(not report(m).target)
            assert(not G.project(read(0,100,1162),db).target)
        """)

    def test_adjusted_caps_and_item_counts_in_all_supported_languages(self):
        self.vm.execute(r"""
            local m=read(0,100,1162)
            locale.setKeys('F5','F6')
            local seen={}
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local s=G.section(m,db,b)
                assert(s.caption:find("1162 → 1362") and s.caption:find("×67") and s.caption:find("F5"))
                assert(not seen[s.caption] and s.label:find('5/6'))
                seen[s.caption]=true
                assert(m.personality=='普通' and m.baseStats[6]==1162 and m.level==100)
            end
        """)

    def test_non_boosting_metal_line_reaches_verified_mp_ceiling(self):
        self.vm.execute(r"""
            local db2={species={metal={rank="E",catalogId="メタルスライム"}}}
            local target={species="metal",focus=2,size="S",skills={"x","y","z"}}
            local m=read(0,100,9999)
            m.kind,m.plus="metal",10
            m.parents={"metal","ドラキー"}
            m.grandparents={"metal","ゴースト","ももんじゃ","ドラキー"}
            local g=G.project(m,db2,target)
            assert(g.rows[2].score==7 and g.rows[2].cap==709)
            assert(g.target and g.target.needsBook and g.target.rows[2].cap==909)
            assert(g.rows[2].goal==7 and g.target.rows[2].goal==7)
            assert(G.section(m,db2,target).text:find("MP · 7/7",1,true))
            assert(g.target.rows[2].seeds==67)
            m.grandparents[4]="ゴースト"
            assert(not G.project(m,db2,target).target)
        """)

    def test_zero_lineage_or_plus_is_real_but_missing_stats_are_not_zeroes(self):
        self.vm.execute(r"""
            local m=read(0,100,400)
            m.plus,m.parents,m.grandparents=0,{},{}
            local g=report(m)
            assert(not g.target and not g.partial)
            assert(g.rows[6].score==0 and g.rows[6].cap==1020 and g.rows[6].seeds==207)
            m.baseStats=nil
            g=report(m)
            assert(g.partial and not g.rows[6].now and not g.rows[6].seeds and not g.seedTotal)
        """)
