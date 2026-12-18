"""Compare the F9 original/alternative warning with the actual checked batch."""
import unittest

import test_new_rebuild_option


class RebuildReviewTests(unittest.TestCase):
    def setUp(self):
        test_new_rebuild_option.NewRebuildOption.setUp(self)
        self.vm.execute("""
            W=require('workshop_ui')
            P=require('mouse_panel')
            locale=require('synth_locale')
            cache={}
            function warning(s,rows)
                return assert(W.batchConfirmation(s,rows,true)).bridgeWarning
            end
        """)

    def test_f9_names_the_individual_and_requires_separate_confirmation(self):
        self.vm.execute("""
            for _,case in ipairs({{370,8,true},{170,7,true},{500,8,false},{500,7,false}}) do
                strong.baseStats[6]=case[1]
                if case[2]==7 and not case[3] then weak.baseStats=body.baseStats end
                local r,s,rows=report()
                local job=assert(B.prepare(rows,raw,'room',s.policy))
                local checked=job.rows[1]
                assert(checked.intermediate==case[3])
                assert((checked.reworkParent==body.id)==(case[2]==7))
                assert((checked.reworkFresh==body.id)==(case[2]==8))
                local scope=assert(require('selection_scope').new(s,rows))
                for _,code in ipairs({'en','zh-Hans','zh-Hant','ja','ko','fr','it','es','de'}) do
                    locale.set(code)
                    local expected=require('build_strategy').actions()[case[2]]:format(body.id)
                    local model=W.preview({search=s,scope=scope,rows=rows,actionable=true})
                    local review
                    for _,a in ipairs(model.actions) do if a.id=='all' then review=a end end
                    assert(review and review.reviewRows==rows)
                    local sent=0
                    local ui=P.bind(nil,model,function(id,_,_,selected)
                        assert(id=='all' and selected==rows)
                        sent=sent+1
                    end)
                    P.action(ui,review)
                    local a=ui.confirm.action
                    assert(a.reviewSummary.bridgeWarning==expected and a.bridgeWarning==expected,code)
                    assert(a.confirmText:find(expected,1,true)==1 and expected:find(body.id,1,true))
                    P.confirm(ui,false)
                    assert(not ui.confirm and sent==0 and body.completionToken==original)
                    P.action(ui,review)
                    P.confirm(ui,true)
                    assert(sent==1)
                end
            end
        """)

    def test_automatic_replacement_needs_the_exact_live_offer_even_after_cache_hit(self):
        self.vm.execute("""
            for pass=1,2 do
                local r,s,rows=report()
                assert((pass==2)==hit and r.autoFresh)
                local expected=require('build_strategy').actions()[8]:format(body.id)
                assert(warning(s,rows)==expected)
                local pin=s.policy.autoFresh[1]
                for _,key in ipairs({'a','b','token','original','anchor','first','second',
                    'session','before','after'}) do
                    local v=pin[key]
                    pin[key]='changed'
                    assert(not warning(s,rows),key)
                    pin[key]=v
                end
                assert(warning(s,rows)==expected)
            end
        """)

    def test_deselection_and_wrong_original_never_claim_consumption(self):
        self.vm.execute("""
            strong.baseStats[6]=170
            local _,s,rows=report()
            assert(#rows==2 and rows[1].buildSlot and not rows[2].buildSlot)
            local expected=require('build_strategy').actions()[7]:format(body.id)
            assert(warning(s,rows)==expected)
            assert(not warning(s,{rows[2]}))
            assert(warning(s,{rows[1]})==expected)
            local m=s.byId[body.id]
            m.completionToken='different'
            assert(not warning(s,rows))
        """)
