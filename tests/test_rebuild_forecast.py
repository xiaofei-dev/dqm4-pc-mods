"""Use whole, conditional growth profiles when refining an archived monster."""
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class RebuildForecast(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime(unpack_returned_tuples=True)
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            G,I,C=require('build_growth'),require('build_inheritance'),require('build_condition')
            P=require('build_peak')
            b={species='メタルスライム',skills={'a'},focus=2,size='S',rework='0123456789abcdef'}
            b.redo={[b.rework]=true}
            p={buildMaxPlus=true,buildSeedMode='strict',buildTrain=true,builds={b},
                buildCaps={{rank=3,cap=10,key=b.species}},reworkItems={{nature=true,size=true}}}
            function member(id,nature,parents,g)
                return {kind=b.species,id=id,completed=true,completionToken=b.rework,parents=parents,
                    grandparents=g,skills={{id='a'}},level=100,plus=10,personality=nature,
                    pairIdentity=id,buildIdentity='cfg',size='S',baseStats={9999,9999,9999,9999,9999,9999}}
            end
            -- Use the observed traits but synthetic capped stats. The journal
            -- contains neither the parents' nor the newborn's six values.
            body=member('01','負けず嫌い',{'りゅうおう',b.species},
                {'りゅうおう','モヒカント','ほうらい大王',b.species})
            donor=member('02','高飛車',{'バルバロッサ','ケンタラウス'},
                {'バルバロッサ','ワルぼう','ケンタラウス','ランディオル大帝＿変身後'})
            donor.kind,donor.plus,donor.completed='ジャミ',50,nil
            child=member('03','普通',{'アンドレアル',b.species},
                {'ギガデーモン','アンドレアル','ジャミ',b.species})
            child.level,child.baseStats=1,{180,321,500,500,500,500}
            function projected() return I.project(b,body,donor,p,1) end
        """)

    def test_book_cannot_make_an_intermediate_profitable(self):
        self.vm.execute("""
            assert(not C.progress(p,1,body,donor))
            assert(C.assess(p,1,body,donor).condition.blocked)
            for _,proof in ipairs({{},{{size=true,nature=false}},{{size=true}}}) do
                p.reworkItems=proof
                local blocked=C.assess(p,1,body,donor)
                assert(blocked.condition.blocked and not next(blocked.training))
                assert(blocked.condition.adjustmentPending and not C.progress(p,1,body,donor))
                assert(blocked.detail:find(C.adjustmentNote(),1,true))
                local r=projected()
                assert(r.seedTotal==134 and r.seedTotal==I.cost(b,donor,body,p))
                assert(r.profiles and #r.profiles==3)
                local other=0
                for _,row in ipairs(r.profiles[3]) do other=other+row.seeds end
                assert(other==124)
            end
            p.reworkItems={{nature=true,size=true}}
            p.buildAutoNature=false
            assert(C.assess(p,1,body,donor).condition.blocked)
            p.buildAutoNature=true
            assert(not C.progress(p,1,body,donor))
            b.reworkBest=71
            assert(C.assess(p,1,body,donor).condition.blocked)
            assert(b.rework==body.completionToken and body.completed)
        """)

    def test_book_before_training_or_after_level_cap(self):
        self.vm.execute("""
            local raw={monsters={child},pairSession='live'}
            G.observe(raw)
            b.rework,b.redo=nil,nil  -- final birth under review
            local t=G.reworkTarget(child,p,1)
            assert(t.seedTotal==27 and t.rows[2].cap==909 and not t.adjustmentPending)
            b.rework,b.redo=child.completionToken,{[child.completionToken]=true}
            p.reworkItems={{nature=false,size=true}}
            local late,estimated,best=G.reworkTarget(child,p,1)
            assert(late.adjustmentPending and late.seedTotal==67 and not estimated)
            assert(late.immediateSeedTotal==27 and best==67 and late.rows[2].predicted==709)
            child.level,child.baseStats=52,{200,521,540,771,723,687}
            G.observe(raw)
            local partial,uncertain,prior=G.reworkTarget(child,p,1)
            assert(uncertain and partial.adjustmentPending and partial.rows[2].predicted<=709)
            assert(prior==67 and partial.rows[2].seeds>=67)
            child.level,child.baseStats=100,{240,709,637,1209,1123,787}
            G.observe(raw)
            local final,est,remembered=G.reworkTarget(child,p,1)
            assert(final.seedTotal==67 and not est and remembered==67)
            p.reworkItems[1].nature=true
            assert(G.reworkTarget(child,p,1).seedTotal==67)
        """)

    def test_inventory_scope_for_replacement_normal_build_and_matching_profiles(self):
        self.vm.execute("""
            p.reworkItems={}
            local missing=projected().seedTotal
            b.rework,b.redo,b.fresh=nil,nil,'0123456789abcdef'
            assert(projected().seedTotal==missing)
            b.fresh=nil
            assert(projected().seedTotal==71 and not projected().adjustmentPending)
            b.rework=body.completionToken
            body.personality,donor.personality='情熱家','情熱家'
            local same=projected()
            assert(not same.profiles and same.adjustmentPending)
            p.reworkItems={{nature=true,size=true}}
            assert(same.seedTotal==projected().seedTotal)
            b.size='L'
            local ready=projected()
            p.reworkItems[1].size=false
            local limited=projected()
            assert(limited.profiles and limited.seedTotal>=ready.seedTotal)
            p.reworkItems[1].size=true
            assert(not projected().profiles and projected().seedTotal==ready.seedTotal)
        """)

    def test_observed_mismatch_is_not_corrected_by_possessing_a_book(self):
        self.vm.execute("""
            local before=G.current(child,p,1)
            assert(before.rows[2].cap==709 and before.rows[2].predicted==709)
            p.reworkItems[1].observed=true
            local observed=G.reworkTarget(child,p,1)
            assert(observed.seedTotal==67 and observed.immediateSeedTotal==27)
            assert(projected().seedTotal==71)
            child.personality='情熱家'
            local changed=G.reworkTarget(child,p,1)
            assert(changed.seedTotal==27 and not changed.adjustmentPending)
            child.personality,child.level='普通',35
            p.reworkItems[1].observed=nil
            local partial,uncertain=G.reworkTarget(child,p,1)
            assert(partial.adjustmentPending and uncertain)
        """)

    def test_training_cannot_erase_deferred_cap_or_hide_a_warning(self):
        self.vm.execute("""
            p.reworkItems={{nature=false,size=true}}
            donor.level=55
            local blocked=assert(C.assess(p,1,body,donor))
            assert(blocked.condition.blocked and blocked.condition.minimum>=101)
            assert(not next(blocked.training))
            local db={species={[body.kind]={name='A'},[donor.kind]={name='B'}}}
            local locale=require('synth_locale')
            for _,lang in ipairs(locale.option('').values) do
                locale.set(lang)
                local _,card=require('build_seed_tip')(p,1,b.species,body,donor,db)
                assert(card.caption:find(C.adjustmentNote(),1,true))
                local text=require('build_strategy').step({before=180,after=134,adjustmentPending=true})
                assert(text:find(C.adjustmentNote(),1,true))
            end
        """)
