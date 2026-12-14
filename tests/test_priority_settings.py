import itertools
import unittest

import test_batch_review_entry
import test_entry


class PrioritySettingsTests(unittest.TestCase):
    def test_fresh_filters_reach_every_language_and_actual_parent_and_pair_checks(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute(r"""
            local prefs=require('synthesis_settings')
            local store=prefs.open()
            local rules=assert(store:read())
            assert(rules.generation==0)
            local locale,workshop=require('synth_locale'),require('workshop_ui')
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local fields={}
                for _,field in ipairs(workshop.settings(rules).fields) do
                    fields[field.id]=field.value
                    if field.checkboxAtMax then fields[field.checkboxAtMax.id]=field.checkboxAtMax.value end
                end
                assert(fields.minLevel==30 and fields.maxPlus==50 and fields.maxPointGap==100,code)
                assert(fields.onlyTwoSkills==false and fields.protectFavorite and fields.protectTeam and fields.allowMaxPlus==false,code)
            end
            local function mon(id,level,plus,points,unspent)
                return {id=id,kind='s',level=level,plus=plus,skills={{id='x',points=points}},
                    unspent=unspent,protected=false}
            end
            local a,b,c,d=mon('a',30,50,0,10),mon('b',60,5,80,30),mon('c',29,0,0,0),mon('d',99,51,0,0)
            local raw={monsters={a,b,c,d},registered={}}
            local policy=prefs.policy(rules,{skills={},species={}},{})
            local safety,search=require('parent_policy'),require('pair_search')
            for _,p in ipairs({rules,policy}) do
                local filtered=assert(search.prepare(raw,p))
                assert(#filtered.eligible==2 and filtered.eligible[1]==a and filtered.eligible[2]==b)
                assert(safety.pair(a,b,filtered.policy,filtered.quota))
                b.unspent=31
                local ok,why=safety.pair(a,b,filtered.policy,filtered.quota)
                assert(not ok and why=='gap')
                b.unspent=30
            end
            -- The first write may be a quota edit without ever opening the rules.
            assert(store:quota('x',2))
            local persisted=assert(store:read())
            assert(persisted.minLevel==30 and persisted.maxPlus==50 and persisted.maxPointGap==100)
            assert(persisted.overrides.x==2 and persisted.generation==1)
        """)

    def test_previous_fresh_filters_remain_explicit_after_reopen_and_quota_edit(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute(r"""
            local prefs=require('synthesis_settings')
            local store=prefs.open()
            local body='DQMSET1 1 20 100 1 1\n40\t@settings.levelAbove10\n'
            local n=2166136261
            for i=1,#body do n=((n~body:byte(i))*16777619)&0xffffffff end
            local file=assert(io.open(store.path..'.1','wb'))
            assert(file:write(body..('%08x\n'):format(n))); file:close()
            local function check(generation)
                local s=assert(prefs.open():read())
                assert(s.generation==generation and s.minLevel==50 and s.maxPlus==20 and s.maxPointGap==100)
                assert(s.protectTeam and s.protectFavorite and s.protectMaxPlus and not s.onlyTwoSkills)
            end
            check(1)
            assert(store:quota('other',2))
            check(2)
        """)

    def test_level_ten_omission_survives_upgrade_unlimited_gap_and_unrelated_edits(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute(r"""
            local prefs=require('synthesis_settings')
            local store=prefs.open()
            -- An existing v1 file with no levelAbove10 field means 10, not a fresh install.
            local body='DQMSET1 7 0 * 0 0\n1\t@settings.onlyTwoSkills\n1\t@settings.allowMaxPlus\n3\tmine\n'
            local n=2166136261
            for i=1,#body do n=((n~body:byte(i))*16777619)&0xffffffff end
            local file=assert(io.open(store.path..'.1','wb'))
            assert(file:write(body..('%08x\n'):format(n))); file:close()
            local function check()
                local s=assert(store:read())
                assert(s.minLevel==10 and s.maxPlus==0 and s.maxPointGap==nil)
                assert(s.onlyTwoSkills and not s.protectTeam and not s.protectFavorite and s.protectMaxPlus)
                assert(s.overrides.mine==3)
                local p=prefs.policy(s,{skills={},species={}},{})
                assert(p.minLevel==10 and p.maxPlus==0 and p.maxPointGap==nil)
                return s
            end
            assert(check().generation==7)
            assert(store:quota('other',2))
            local draft=check()
            assert(draft.generation==8 and draft.overrides.other==2)
            draft.minLevel=50
            assert(store:filters(draft) and store:read().minLevel==50)
            draft=assert(store:read())
            draft.minLevel=10
            assert(store:filters(draft))
            assert(check().generation==10)
        """)

    def test_legacy_preferences_keep_filters_and_malformed_orders_fail_closed(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute(r"""
            local store=require('synthesis_settings').open()
            local function fixture(extra)
                local body='DQMSET1 1 12 90 1 1\n3\tlegacy-tree\n'..extra
                local n=2166136261
                for i=1,#body do n=((n~body:byte(i))*16777619)&0xffffffff end
                local f=assert(io.open(store.path..'.1','wb'))
                assert(f:write(body..('%08x\n'):format(n))); f:close()
            end
            fixture('')
            local old=assert(store:read())
            assert(old.minLevel==10 and old.maxPlus==12 and old.maxPointGap==90 and old.overrides['legacy-tree']==3)
            assert(table.concat(old.priorities,',')=='discovery,enhancement,diversity,talents,rank')
            fixture('1\t@settings.priority.rank\n2\t@settings.priority.talents\n3\t@settings.priority.discovery\n4\t@settings.priority.diversity\n')
            local migrated=assert(store:read())
            assert(table.concat(migrated.priorities,',')=='rank,enhancement,talents,discovery,diversity')
            assert(migrated.maxPlus==12 and migrated.overrides['legacy-tree']==3)
            -- A rollback can save a reset four-item order as implicit defaults.
            fixture('5\t@settings.enhancementPosition\n')
            local restored=assert(store:read())
            assert(table.concat(restored.priorities,',')=='discovery,diversity,talents,rank,enhancement')
            assert(restored.overrides['@settings.enhancementPosition']==nil)
            fixture('0\t@settings.enhancementPosition\n')
            assert(not store:read())
            fixture('6\t@settings.enhancementPosition\n')
            assert(not store:read())
            fixture('2\t@settings.enhancementPosition\n1\t@settings.priority.discovery\n')
            assert(not store:read())
            fixture('1\t@settings.priority.rank\n')
            assert(not store:read())
            fixture('1\t@settings.priority.rank\n1\t@settings.priority.talents\n')
            assert(not store:read())
            fixture('0\t@settings.priority.rank\n')
            assert(not store:read())
        """)

    def test_every_order_survives_reload_and_quota_edits(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute("""
            prefs=require('synthesis_settings')
            store=prefs.open()
            defaults=store:read().priorities
            assert(table.concat(defaults,',')=='discovery,enhancement,diversity,talents,rank')
            function roundtrip(order)
                local draft=assert(store:read())
                draft.priorities=order
                assert(store:filters(draft))
                assert(store:quota('test talent',2))
                local loaded=assert(prefs.open():read())
                local policy=prefs.policy(loaded,{skills={['test talent']={}}},{})
                assert(table.concat(policy.priorities,',')==table.concat(order,','))
                assert(policy.protectTeam and policy.protectFavorite and policy.thresholds['test talent']==2)
                loaded.priorities[1]='changed'
                assert(policy.priorities[1]==order[1] and store:read().priorities[1]==order[1])
            end
        """)
        for order in itertools.permutations(("discovery", "enhancement", "diversity", "talents", "rank")):
            vm.globals().roundtrip(vm.table_from(order))
        vm.execute("""
            local old=assert(store:read())
            local generation=old.generation
            for _,invalid in ipairs({{}, {'rank','diversity','talents','rank'}, {'rank','diversity','talents','unknown'},
                    {'rank','diversity','talents','discovery',extra=true}, {'rank','diversity','talents','discovery','rank'},
                    {'rank','diversity','talents','discovery','unknown'}, {rank=1}}) do
                old.priorities=invalid
                assert(not store:filters(old) and store:read().generation==generation)
            end
            old.priorities=nil
            assert(store:filters(old)) -- Existing API clients do not send an order.
            assert(not store:filters(old)) -- Stale settings draft.
            assert(not store:quota('@settings.priority.rank',2))
            assert(not store:quota('@settings.enhancementPosition',2))
        """)

    def test_all_four_rule_orders_migrate_and_remain_readable_by_older_builds(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute(r"""
            local store=require('synthesis_settings').open()
            local prefs=require('synthesis_priorities')
            function upgrade(order,expected)
                assert(prefs.legacy(order) and not prefs.valid(order))
                local draft=assert(store:read())
                draft.priorities=order
                local saved=assert(store:filters(draft))
                assert(table.concat(store:read().priorities,',')==expected)
                local f=assert(io.open(store.path..'.'..(saved.generation%2),'rb'))
                local data=f:read('*a'); f:close()
                local old={'discovery','diversity','talents','rank'}
                for pos,id in data:gmatch('(%d+)\t@settings%.priority%.([^\n]+)') do
                    assert(tonumber(pos)<=4 and id~='enhancement')
                    old[tonumber(pos)]=id
                end
                assert(table.concat(old,',')==table.concat(order,','))
            end
        """)
        for order in itertools.permutations(("discovery", "diversity", "talents", "rank")):
            expected = list(order)
            expected.insert(min(order.index("diversity"), order.index("talents")), "enhancement")
            vm.globals().upgrade(vm.table_from(order), ",".join(expected))

    def test_keyboard_edits_autosave_and_review_still_needs_confirmation(self):
        vm = test_batch_review_entry.BatchReviewEntryTests.fixture(self)
        vm.execute("""
            local store=require('synthesis_settings').open()
            local before=store:read().generation
            keys[3](); assert(text:find('1. 新图鉴',1,true),text)
            keys[34](); keys[45](); assert(text:find('> 1. 强化等级',1,true),text)
            keys[36](); assert(text:find('> 1. 新图鉴',1,true),text)
            local restored=store:read()
            assert(restored.minLevel==30 and restored.maxPlus==50 and restored.maxPointGap==100)
            keys[35](); keys[8](); retrieve(); assert(store:read().generation==before+3 and started==0)
            keys[3](); assert(text:find('1. 强化等级',1,true),text)
            keys[6](); retrieve()
            assert(store:read().priorities[1]=='enhancement' and started==0)
            assert(text:find('强化等级 → 新图鉴',1,true),text)
            keys[9](); keys[3](); keys[6](); keys[35](); assert(started==0 and store:read().generation==before+3)
            keys[13](); assert(started==1)
        """)

    def test_saved_plus_100_filter_keeps_99_available_and_identifies_protected_parents(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute("""
            local store=require('synthesis_settings').open()
            local draft=assert(store:read())
            draft.maxPlus=100
            assert(store:filters(draft))
            local settings=assert(store:read())
            assert(settings.maxPlus==99)
            local panel=require('workshop_ui')
            local locale=require('synth_locale')
            local view=require('priority_view')
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local fields=panel.settings(settings).fields
                local field=fields[2]
                assert(field.id=='maxPlus' and field.value==99 and field.max==99 and field.min==0,code)
                assert(field.caption==locale.t('范围 +0 至 +99','+0 to +99') and field.help==view.plusHelp(),code)
                assert(fields[5].id=='protectFavorite' and fields[6].id=='protectTeam',code)
                local toggle=field.checkboxAtMax
                assert(#fields==6 and toggle.id=='allowMaxPlus' and toggle.value==false,code)
                assert(toggle.help==view.plusCheckboxHelp() and toggle.label:find('+100',1,true),code)
                assert(require('workshop_guide').model('settings').rows[2].sections[1].text:find(toggle.help,1,true),code)
                local pages=require('preview_pages').make({raw={registered={}},eligible={},policy=settings},{})
                assert(pages[1]:find('99',1,true) and not pages[1]:find('100',1,true),code)
                local unlocked={maxPlus=100,protectMaxPlus=false}
                local allowed=panel.settings(unlocked).fields[2]
                assert(allowed.value==99 and allowed.checkboxAtMax.value,code)
                local pagesOff=require('preview_pages').make({raw={registered={}},eligible={},policy=unlocked},{})
                assert(pagesOff[1]:find('100',1,true),code)
            end
        """)

    def test_parent_protection_switches_have_distinct_labels_and_matching_help_in_all_languages(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute("""
            local panel,locale=require('workshop_ui'),require('synth_locale')
            local tips=require('hover_actions')
            local names={'protectFavorite','protectTeam'}
            local chinese={'保护喜欢的怪物','保护出战和替补'}
            local english={}
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local fields=panel.settings({maxPlus=100,protectX=true}).fields
                assert(#fields==6,code)
                local seen={}
                for i,id in ipairs(names) do
                    local f=fields[i+4]
                    assert(f.id==id and f.type=='toggle' and f.value==true,code)
                    assert(f.help==tips.action(id,'settings') and f.section==fields[5].section,code)
                    assert(locale.readableName(f.label) and not seen[f.label],code)
                    seen[f.label]=true
                    if code=='zh-Hans' then assert(f.label==chinese[i],f.label) end
                    if code=='en' then english[i]=f.label else assert(english[i]~=f.label,code) end
                end
                local guide=require('workshop_guide').model('settings').rows[2].sections[2].text
                assert(not guide:find('Protect rank X monsters',1,true) and not guide:find('保护 X 级怪物',1,true),code)
            end
        """)

    def test_reloading_settings_cannot_validate_an_old_confirmation(self):
        vm = test_batch_review_entry.BatchReviewEntryTests.fixture(self, mouse=True)
        vm.execute("""
            local store=require('synthesis_settings').open()
            local values=assert(store:read())
            values.priorities={'rank','diversity','discovery','talents'}
            assert(store:filters(values))
            keys[3](); assert(ui.model.screen=='settings' and ui.priorityOrder[1]=='rank')
            ui.dispatch('back'); assert(ui.model.screen=='preview')
            keys[9](); P.confirm(ui,true)
            assert(started==0)
        """)

    def test_recalculating_resumed_batch_honors_the_original_pairs(self):
        vm = test_batch_review_entry.BatchReviewEntryTests.fixture(self)
        vm.execute("""
            recoveryEnabled=true
            keys[5](); keys[6](); retrieve()
            keys[3](); keys[35](); keys[6](); retrieve()
            keys[9](); keys[13]()
            assert(started==1 and resumed and #consumed==1 and consumed[1].a=='c' and consumed[1].b=='d')
        """)
