"""Only confirmed, eligible favourite parents may take the prompt-specific path."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class FavoriteConsentTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute(r"""
            package.path=scripts..'/?.lua;'..package.path
            locale=require('synth_locale')
            locale.set('zh-Hans')
            B=require('batch')
            function parent(id,kind)
                return {id=id,kind=kind,nickname='',level=100,plus=0,unspent=0,protected=false,
                        skills={{id='T',points=0}},pairIdentity=id}
            end
            a,b,c=parent('a','P'),parent('b','Q'),parent('c','R')
            raw={monsters={a,b,c},registered={P=true,Q=true},saveKey='slot1'}
            row={a='a',b='b',species='q',rank=9,skills={'T'},skillPoints={0}}
            search={db={species={P={name='Left'},Q={name='Right'}},skills={T={name='Talent'}}},
                eligible=raw.monsters,byId={a=a,b=b,c=c},raw=raw}
            allow={maxPlus=50,protectFavorite=false}
            function prepare() return assert(B.prepare({row},raw,'room',allow)) end
            stage='parents_and_child'
            package.loaded.room_view={stageForRoot=function() return stage end}
            root={GetFullName=function() return 'Fixture' end}
            wire={}
            package.loadlib=function(_,symbol)
                return function(value)
                    wire[symbol]=value:match('\n(.*)$')
                    return 'submitted'
                end
            end
            C=require('mating_controller')
        """)

    def test_only_reviewed_favorites_and_same_receipt(self):
        self.vm.execute("""
            for _,flags in ipairs({'00','10','01','11'}) do
                a.favorite,b.favorite=flags:sub(1,1)=='1',flags:sub(2)=='1'
                a.protected,b.protected=a.favorite,b.favorite
                row.approvedFavoriteA='c'
                local job=prepare()
                local r=job.rows[1]
                assert(not r.approvedFavoriteA and not r.approvedFavoriteB)
                assert(B.recheck(job,raw) and B.confirm(job,raw,'room') and B.recheck(job,raw))
                stage='parents_and_child'
                assert(C.parents(root,r))
                local expected='@50:100'..(flags=='00' and '' or flags)..'/'
                assert(wire.mating_parents:sub(1,#expected)==expected,wire.mating_parents)
                stage='skills'
                assert(C.skills(root,r))
                stage='final_confirm'
                assert(C.confirm(root,r) and C.postBirth(nil,r,'c',true))
                for _,v in pairs(wire) do assert(v==wire.mating_parents) end
            end
        """)

    def test_protection_identity_and_policy_fail_closed(self):
        self.vm.execute("""
            a.favorite,a.protected=true,true
            for _,p in ipairs({{}, {protectFavorite=true}}) do
                assert(not B.prepare({row},raw,'room',p))
            end
            local job=prepare()
            a.favorite=false
            assert(not B.confirm(job,raw,'room'))
            a.favorite=true
            job=prepare()
            job.rows[1].b='c'
            assert(not B.confirm(job,raw,'room'))
            job=prepare()
            assert(B.confirm(job,raw,'room'))
            local r=job.rows[1]
            r.a='c'
            assert(not B.recheck(job,raw) and not C.parents(root,r))
            r.a='a'
            r.policy.protectFavorite=true
            assert(not B.recheck(job,raw) and not C.parents(root,r))
            assert(not next(wire))
            a.party=true
            assert(not B.prepare({row},raw,'room',allow))
        """)

    def test_review_identifies_only_selected_favorites_in_both_layouts(self):
        self.vm.execute("""
            local ui=require('workshop_ui')
            a.favorite,c.favorite=true,true
            local seen={}
            for _,code in ipairs({'zh-Hans','zh-Hant','en','ja','ko','fr','de','es','it'}) do
                locale.set(code)
                local review=assert(ui.batchConfirmation(search,{row}))
                local w=review.reviewSummary.favoriteWarning
                assert(w and review.confirmText:find(w,1,true) and w:find('#1A Left',1,true),code)
                assert(not w:find('Right') and not seen[w],code)
                seen[w]=true
            end
            a.favorite=false
            assert(not ui.batchConfirmation(search,{row}).reviewSummary.favoriteWarning)
        """)
