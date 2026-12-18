"""Recommended lineages are read-only and use the joint goals in every locale."""
import unittest

import test_build_peak_editor


class TeamLineageGuideTests(unittest.TestCase):
    def setUp(self):
        test_build_peak_editor.PeakEditorTests.setUp(self)

    def test_team_guide_respects_the_live_rebuild_phase(self):
        self.vm.execute("""
            local b=teams.apply('team-scout',db)[1]
            local original='abcde12345678901'
            local m={id="ab",kind=b.species,plus=70,level=1,skills=b.skills,completed=true,
                completionToken=original,baseStats={174,678,517,1300,1067,1362},size='L',personality='普通',
                parents={'スライム','ピッキー'},grandparents={'スライム','ピッキー','おどるほうせき','ダークドレアム'}}
            local function member()
                local model={rows={}}
                teams.append(model,db,false,{}, {b},nil,{m})
                for _,row in ipairs(model.rows) do
                    if row.id=='team-scout' then return row.sections[2],row.teamReady[1] end
                end
            end
            local peak=require("build_peak")
            local part,ready=member()
            assert(ready and part.matchText:find(peak.book(b.focus),1,true))
            b.rework,b.redo=original,{[original]=true}
            local active,blocked=member()
            assert(not blocked and not active.matchText:find(peak.book(b.focus),1,true))
            assert(active.matchText:find(require('build_rework').label(),1,true))
            assert(not active.card.growth.growth.target)
        """)

    def test_team_cards_portraits_and_member_details_share_the_same_targets(self):
        self.vm.execute("""
            local labels=require("build_secondary")
            local browser=require("build_browser")
            local portraits=require("team_members")
            assert(not labels.guide({focus=2,goalScore=7}))
            local tested=0
            for _,code in ipairs(locale.option("").values) do
                locale.set(code)
                local names=require("build_peak_text")()[1]
                local count=0
                for _,team in ipairs(model().rows) do
                    if team.team then
                        for slot,spec in ipairs(teams.apply(team.id,db)) do
                            local card=team.sections[slot+1].card
                            local guide=assert(labels.guide(card))
                            local first=labels.primary().." "..names[spec.focus].." "..card.goalScore
                            local second=labels.words()[1].." "..names[spec.secondary].." "..card.secondaryGoal
                            assert(guide:find(first,1,true)==1 and guide:find(second,#first+1,true))
                            local tip=portraits.request(team,slot).text
                            local _,last=tip:find(guide,1,true)
                            assert(last and not tip:find(guide,last+1,true))
                            local preview=browser.member(team,slot,db)
                            assert(labels.guide(preview.card)==guide and not next(builds))
                            if code=="zh-Hans" and team.id=="team-daily" and slot==3 then
                                assert(guide:find("主血统 MP 7",1,true) and guide:find("副血统 敏捷 9",1,true),guide)
                            end
                            card.uid,card.score,card.secondaryScore="known",4,2
                            local progress=labels.guide(card,true)
                            assert(progress:find("4/"..card.goalScore,1,true))
                            assert(progress:find("2/"..card.secondaryGoal,1,true))
                            assert(labels.guide(card)==guide)
                            count=count+1
                        end
                    end
                end
                assert(count==87,code)
                tested=tested+1
            end
            assert(tested>=9)
        """)
