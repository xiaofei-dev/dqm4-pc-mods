"""Per-slot stat goals must survive applying teams, editing and hiding builds."""
import unittest

import test_entry
import test_batch_review_entry


class PeakEditorTests(unittest.TestCase):
    def setUp(self):
        self.vm = test_entry.EntryTest.entry_vm(self)
        self.vm.execute("""
            locale=require('synth_locale')
            locale.set('zh-Hans')
            editor=require('build_view')
            teams=require('build_teams')
            peak=require('build_peak')
            store=require('synthesis_settings').open()
            db={species={},skills={}}
            local names=require('local_names')
            for id,name in pairs(names.species) do
                db.species['M_'..id]={name=name,catalogId=id,rank='A'}
            end
            for id,name in pairs(names.skills) do db.skills['T_'..id]={name=name,catalogId=id} end
            function from(id) return assert(teams.apply('team-'..id,db)) end
            function press(a,id)
                local result,items=editor.action(state,a,id,{},builds,db,{})
                if result=='save' then builds=assert(items) end
                return result
            end
            function model()
                return editor.model(state,{monsters={}},db,{},builds)
            end
            state,builds={},{}
        """)

    def test_every_preset_has_a_role_and_inference_uses_all_native_keys(self):
        self.vm.execute("""
            local members=0
            local first={}
            for _,row in ipairs(model().rows) do
                if row.team then
                    for n,b in ipairs(teams.apply(row.id,db)) do
                        members=members+1
                        local preview=row.sections[n+1]
                        assert(b.focus>=1 and b.focus<=6 and b.size==preview.size)
                        assert(preview.buildSources[1].text==peak.detail(b,db))
                        assert(preview.card.focus==b.focus and #preview.card.stats==6)
                        assert(#preview.card.traits==(b.size=='L' and 6 or 3))
                        local keys={table.unpack(b.skills)}
                        table.sort(keys)
                        local tag=b.species..table.concat(keys,'/')
                        first[tag]=first[tag] or b
                        b.skills[1],b.skills[3]=b.skills[3],b.skills[1]
                        local f,s=teams.infer({species=b.species,skills=b.skills},db)
                        assert(f==first[tag].focus and s==first[tag].size)
                    end
                end
            end
            assert(members==87)
            local scout,burst,cover=from('scout')[1],from('daily')[4],from('duo')[4]
            assert(scout.species==burst.species and scout.species==cover.species)
            assert(scout.focus==6 and scout.size=='S' and burst.focus==2 and cover.focus==1)
            assert(peak.title(scout,db):find('1362'))
            scout.skills[3]=nil
            assert(not teams.infer(scout,db))
            assert(press('buildApplyMember',{team='team-kandar',member=1,slot=4})=='save')
            assert(builds[4].size=='L' and builds[4].focus==3)
        """)

    def test_pick_cancel_duplicate_and_swap_keep_separate_goals_in_all_languages(self):
        self.vm.execute("""
            builds[1]=from('scout')[1]
            assert(press('buildEdit',1) and press('buildPeak'))
            assert(not press('buildSave') and not press('buildSetPeak',13))
            assert(not press('buildSetPeak',1.5) and not press('buildSetPeak','6'))
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local m=model()
                assert(m.key=='buildPeak' and m.selectedId==6 and #m.rows==12)
                assert(m.rows[6].label:sub(1,1)=='S' and m.rows[12].label:sub(1,1)=='L')
                assert(m.rows[6].sections[1].text:find('1362') and m.rows[12].sections[1].text:find('1095'))
            end
            assert(press('buildBack') and model().buildSkills and press('buildPeak'))
            assert(press('buildSetPeak',9) and state.draft.focus==3 and state.draft.size=='L')
            assert(press('buildBack') and builds[1].focus==6 and builds[1].size=='S')
            assert(press('buildEdit',1) and press('buildPeak') and press('buildSetPeak',9))
            assert(press('buildSave')=='save' and press('buildCopy',1)=='save')
            assert(press('buildEdit',2) and press('buildPeak') and model().selectedId==9)
            assert(press('buildSetPeak',1) and press('buildSave') and press('buildSwap',{from=1,slot=2}))
            assert(builds[1].focus==1 and builds[1].size=='S' and builds[2].focus==3 and builds[2].size=='L')
        """)

    def test_pause_restore_and_legacy_goal_without_auto_enhancement(self):
        self.vm.execute("""
            local b=from('scout')[1]
            -- Legacy slots predate both lineage selectors.
            b.focus,b.size,b.secondary=nil,nil,nil
            local saved=assert(store:setBuilds({[2]=b,[4]=from('break')[1]},0,db))
            assert(not store:quota('@settings.peak.4',5))
            saved=assert(store:setMonsterConsent(false,saved.generation))
            saved=assert(store:setBuildMaxPlus(false,saved.generation))
            saved=assert(store:read())
            assert(not next(saved.builds) and saved.pausedBuilds[4].size=='L')
            saved=assert(store:setMonsterConsent(true,saved.generation))
            saved=assert(store:read())
            assert(not saved.builds[1] and saved.builds[4].size=='L' and saved.builds[4].focus==3)
            assert(not saved.overrides['@settings.peak.4'])
            local p=require('synthesis_settings').policy(saved,db,{})
            assert(not p.buildMaxPlus and p.builds[2].focus==6 and p.builds[2].size=='S')
            assert(p.builds[4].size=='L' and p.builds[4].focus==3)
            for code=1,12 do
                b.focus,b.size=(code-1)%6+1,code>6 and 'L' or 'S'
                assert(store:setBuilds({[4]=b},saved.generation,db))
                saved=assert(store:read())
                assert(not saved.builds[2] and saved.builds[4].focus==b.focus and saved.builds[4].size==b.size)
            end
            for _,pair in ipairs({{1},{0,'S'},{7,'S'},{1,'XL'},{nil,'L'},{'5','L'}}) do
                b.focus,b.size=pair[1],pair[2]
                assert(not store:setBuilds({b},saved.generation,db))
            end
        """)

    def test_direct_lineage_button_is_a_draft_and_species_only_uses_same_preset(self):
        self.vm.execute("""
            builds=from('scout')
            assert(press('buildLineage',2)=='refresh')
            local picker=model()
            assert(picker.key=='buildPeak' and picker.selectedId==6)
            -- Gem Slime can complete MP via three contributing families
            -- and its own fourth family. It no longer warns about 10/10.
            assert(picker.rows[2].card.goalScore==7 and not picker.rows[2].card.warning)
            assert(picker.rows[6].card.goalScore==10 and not picker.rows[6].card.warning)
            assert(press('buildSetPeak',11) and state.draft.focus==5)
            assert(builds[2].focus==6 and builds[2].size=='S')
            assert(press('buildSave')=='save')
            assert(builds[2].focus==5 and builds[2].size=='L' and builds[3].focus==6)
            local live={species=db.species,skills={}}
            local b={species=builds[1].species,skills={'かしこさアップ４','かしこさアップ３','かしこさアップ２'}}
            assert(teams.infer(b,live)==6)
            local f,size=peak.default(b,live)
            assert(f==6 and size=='S')
        """)

    def test_real_menu_routes_peak_actions_without_committing_early(self):
        vm = test_batch_review_entry.BatchReviewEntryTests.fixture(self, mouse=True)
        vm.execute("""
            local store=require('synthesis_settings').open()
            ui.dispatch('builds')
            P.confirm(ui,true)
            ui.dispatch('buildEdit',4)
            ui.dispatch('buildPick','done')
            ui.dispatch('buildAdd','hp1')
            P.action(ui,action('buildPeak'))
            assert(ui.model.key=='buildPeak')
            keys[8]()
            assert(ui.model.buildSkills and not store:read().builds[4])
            P.action(ui,action('buildPeak'))
            P.action(ui,ui.model.rows[12].actions[1],12)
            assert(ui.model.buildSkills and not store:read().builds[4])
            P.action(ui,action('buildSave'))
            local b=assert(store:read().builds[4])
            assert(b.size=='L' and b.focus==6 and b.skills[1]=='hp1')
            assert(started==0 and backupGates==0)
        """)

    def test_preference_validation_and_stale_number_from_older_reader(self):
        self.vm.execute(r"""
            local function restore(code,slot)
                local body='DQMSET1 1 50 150 1 1\n'..code..'\t@settings.peak.'..slot..'\n'..
                    '1\t@settings.build.2.1.skill\n1\t@settings.build.2.0.monster\n'
                local hash=2166136261
                for i=1,#body do hash=((hash~body:byte(i))*16777619)&0xffffffff end
                local file=assert(io.open(store.path..'.1','wb'))
                assert(file:write(body..('%08x\n'):format(hash)))
                file:close()
                return store:read()
            end
            for _,bad in ipairs({{1,0},{1,5},{1,'03'},{0,2},{13,2}}) do
                assert(not restore(bad[1],bad[2]))
            end
            local actual=assert(restore(12,2))
            assert(actual.builds[2].focus==6 and actual.builds[2].size=='L')
            local old=assert(restore(12,3))
            assert(not old.builds[3] and not old.builds[2].focus and not next(old.overrides))
        """)
