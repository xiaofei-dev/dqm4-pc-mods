"""Reopen the workshop with a checked skill step and an external task."""
import unittest

import test_build_skill_gate


class TalentReentryTests(unittest.TestCase):
    def setUp(self):
        test_build_skill_gate.BuildSkillGateTests.setUp(self)
        self.vm.execute("""
            db.skills.rare.catalogId='かけだし術士'
            local replay=Search.reuse
            function Search.reuse(s,store)
                s.raw.nativeRoster,s.raw.pairSession=true,'session'
                for _,m in ipairs(s.raw.monsters) do m.pairIdentity='individual-'..m.id end
                return replay(s,store,room,'instance:1:session')
            end
            build=goal('D','a','high','rare')
            function preview(s)
                local scope=s.preparedScope
                return require('workshop_ui').preview({search=s,rows=scope.rows,scope=scope,actionable=true})
            end
            function verify(s)
                local view=preview(s)
                local note=assert(view.routeNotice)
                assert(note.scouting and note.details and view.scoutClaims.trackTalents)
                local entry=note.details.sections[1]
                assert(entry.role=='warn' and entry.label:find(s.buildReport[1].status,1,true),entry.label)
                assert(entry.text:find('rare',1,true),entry.text)
                assert(view.scoutClaims.checkedBuilds[1].missingSkills[1]=='rare')
                local tree=require('build_tree').project(s.raw,s.db,s.index,build,1,s.buildReport[1],s.policy)
                assert(tree.waiting and tree.rows[1].sections[1].countSummary)
                assert(tree.rows[1].sections[2].label==s.buildReport[1].status)
            end
        """)

    def test_status_survives_selection_and_travel_until_skill_is_acquired(self):
        for locale in ('zh-Hans', 'zh-Hant', 'en', 'fr', 'de', 'it', 'es', 'ko', 'ja'):
            with self.subTest(locale=locale):
                self.vm.globals().language=locale
                self.vm.execute("""
                    require('synth_locale').set(language)
                    room,cache='A',{}
                    local rows,s=scan({body,b,l},{build})
                    assert(not hit and #rows==1 and rows[1].buildRequired.high)
                    verify(s)
                    assert(require('selection_scope').change(s.preparedScope,'toggle'))
                    assert(#s.preparedScope.rows==0)
                    verify(s)
                    cache=require('scan_reuse').afterTravel(cache)
                    room='B'
                    local again,reused=scan({body,b,l},{build})
                    assert(hit and reused.reuseReason=='travel-hit' and #again==1)
                    verify(reused)
                    local _,updated=scan({body,b,l,mon('new','P','rare')},{build})
                    assert(not hit and not updated.buildReport[1].missingSkills)
                    local m=preview(updated)
                    assert(not m.scoutClaims or not m.scoutClaims.trackTalents)
                """)
