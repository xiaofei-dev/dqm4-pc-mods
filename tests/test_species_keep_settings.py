import unittest

import test_entry


class SpeciesKeepSettingsTests(unittest.TestCase):
    def test_paused_route_names_the_pair_limits_shortages_and_training(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute("""
            require('synth_locale').set('en')
            local db={skills={},species={goal={name='Target',rank='X',catalogId='ケイローン'},
                A={name='First parent'},B={name='Second parent'},C={name='Young parent'}},
                wantedGraph={rules={goal={{'A','B'}}},carriers={}}}
            local plan={manual=true,blockers={gap=true,maxPlus=true,missing=true},
                blockedStep={a='A',b='B',out='goal'},missing=2,needs={B=2},
                unavailable={B=1},reasons={B={protected=true}},minLevel=30,training={C=1}}
            local settings={wantedEnabled=true,wantedSpecies={'goal'},maxPlus=50,maxPointGap=100}
            local view=require('wanted_view').model({registered={},monsters={}},db,settings,{goals={goal=plan}})
            local parts={}
            for _,section in ipairs(view.rows[1].sections) do parts[#parts+1]=section.label..' '..section.text end
            local detail=table.concat(parts,' ')
            for _,entry in ipairs({'Max SP difference (100)','Max plus value (50)',
                'First parent / Second parent','This route needs Second parent × 1','Eligible monsters missing: 2',
                'Second parent  ×2','Owned but unavailable Second parent  (Protected monsters)',
                'Train to level 30 Young parent'}) do
                assert(detail:find(entry,1,true),entry..' / '..detail)
            end
        """)

    def test_family_recipe_and_reserve_quantities_are_readable_in_the_goal_view(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute(r"""
            local view=require('wanted_view')
            local locale=require('synth_locale')
            local slot='\0fdragon:<3'
            local db={species={goal={name='Target',rank='X',catalogId='ケイローン'},
                A={name='A',rank='G'}},wantedGraph={rules={goal={{'A',slot}}},carriers={}}}
            local raw={monsters={},registered={}}
            local plan={missing=1,needs={A=1},ready=0,branches={{a='A',b=slot,out='goal'}},
                familyReserves={{family='dragon',rank='<3',required=1,eligible=3,held=1}}}
            local settings={wantedEnabled=true,wantedSpecies={'goal'}}
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local tr=locale.t
                local row=view.model(raw,db,settings,{goals={goal=plan}}).rows[1]
                local text={}
                for _,section in ipairs(row.sections) do
                    assert(not section.text:find('%z'))
                    text[section.label]=section.text
                end
                local name=tr('龙系','Dragon family')..' (< E)'
                assert(text[tr('按系别预留的亲本','Parent reserves by family')]==
                    tr('%s　需要 %d 只，符合 %d 只，已预留 %d 只','%s   Needed %d · Eligible %d · Reserved %d'):format(name,1,3,1))
                assert(text[tr('直接所需的亲本','Direct parents')]:find(name,1,true))
                assert(text[tr('后续合成计划','Planned later steps')]=='1. A × '..name..' → Target')
            end
        """)

    def test_route_details_separate_selected_pairs_from_future_generations(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute(r"""
            local view=require('wanted_view')
            local locale=require('synth_locale')
            local graph=require('species_route_graph')
            local carrier=graph.carrier('C','D')
            local db={species={goal={name='Target',rank='X',catalogId='ケイローン'}},
                wantedGraph={rules={},carriers={[carrier]={'C','D'}}}}
            for _,id in ipairs({'A','B','C','D','E','F','G'}) do
                db.species[id]={name='Unit '..id,rank='G'}
            end
            local raw={monsters={{id='a',kind='A'},{id='b',kind='B'}},registered={}}
            local settings={wantedEnabled=true,wantedSpecies={'goal'}}
            local plan={missing=1,needs={D=1},training={F=1},minLevel=40,ready=1,remaining=4,
                recipe={'E','G'},branches={{a='C',b='D',out=carrier},{a=carrier,b='F',out='G'},
                    {a='E',b='G',out='goal'}}}
            local route={goals={goal=plan},rows={{a='a',b='b',species='E',wantedTarget='goal'}}}
            local function render(rows)
                local row=view.model(raw,db,settings,route,rows).rows[1]
                local parts={}
                for _,part in ipairs(row.sections) do
                    assert(not part.text:find('%z') and not part.text:find('nil',1,true))
                    parts[part.label]=part.text
                end
                return parts
            end
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local tr=locale.t
                local current=tr('本批先合成','Breed this batch')
                local planned=tr('后续合成计划','Planned later steps')
                local child=tr('子代','Offspring')..' 1'
                local parts=render()
                assert(parts[current]=='Unit A × Unit B → Unit E',code)
                assert(parts[planned]=='1. Unit C × Unit D → '..child..'\n2. '..child..
                    ' × Unit F → Unit G\n3. Unit E × Unit G → Target',code)
                assert(parts[tr('直接所需的亲本','Direct parents')]:find('Unit E',1,true))
                assert(parts[tr('需练到 %d 级','Train to level %d'):format(40)]=='Unit F')
                local edited=render({})
                assert(not edited[current] and edited[planned]==parts[planned])
                local final=render({{a='a',b='b',species='goal'}})
                assert(final[current]=='Unit A × Unit B → Target' and not final[planned])
            end
            locale.set('en')
            plan.rejected=true
            local rejected=render({})
            assert(not rejected['Breed this batch'] and rejected['Pairing rules']:find('final check'))
            plan.branches={{a='C',b='D',out=carrier},{a='C',b='D',out=carrier},
                {a=carrier,b=carrier,out='goal'}}
            assert(render({})['Planned later steps']:find('Offspring 1 × Offspring 2 → Target',1,true))
        """)

    def test_unavailable_goals_free_slots_without_requiring_a_keep_list(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute("""
            local prefs=require('synthesis_settings')
            local store=prefs.open()
            local view=require('wanted_view')
            local raw={registered={gift=true},monsters={}}
            local db={skills={},species={gift={name='Special gift',rank='X'},
                old={rank='X',name='Unsupported form',catalogId='スライム'}}}
            local data=require('species_recipes').species
            local s=assert(store:enableWanted(true,store:read().generation))
            s=assert(store:setWanted('gift','add',s.generation))
            s=assert(store:setWanted('old','add',s.generation))
            for i,n in ipairs({35,36,37,38,39,120,380,576}) do
                local row=data[n]
                db.species[row[1]]={name=row[1],rank=row[3]}
                if i<=2 then s=assert(store:setWanted(row[1],'add',s.generation)) end
            end
            db.species.duplicate={rank='X',name='Other form',catalogId=data[576][1]}
            local model=view.model(raw,db,s)
            local function countSelected(model)
                local n=0
                for _,r in ipairs(model.rows) do if r.facets.selected then n=n+1 end end
                return n
            end
            assert(countSelected(model)==2 and #model.rows==8 and #store:read().wantedSpecies==4)
            for _,r in ipairs(model.rows) do assert(r.id~='gift') end
            local policy=prefs.policy(s,db,{})
            assert(#policy.wantedSpecies==2 and policy.keptSpecies==nil)
            assert(not store:setWanted('old','add',s.generation,db))
            assert(not store:setWanted('duplicate','add',s.generation,db))
            assert(store:read().generation==s.generation)
            for _,n in ipairs({380,576}) do
                s=assert(store:setWanted(data[n][1],'add',s.generation,db))
            end
            s=assert(store:read())
            assert(#s.wantedSpecies==4 and countSelected(view.model(raw,db,s))==4 and s.keptSpecies==nil)
            db.species[data[380][1]].rank='A'
            assert(countSelected(view.model(raw,db,s))==3 and #prefs.policy(s,db,{}).wantedSpecies==3)
        """)

    def test_story_encounters_never_replace_playable_entries_or_recipes(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute("""
            local view=require('wanted_view')
            local graph=require('species_route_graph')
            local catalog=require('catalog')
            local data=require('species_recipes').species
            local locale=require('synth_locale')
            local native={
                ['オルゴ・デミーラ']='オルゴデミーラ',['キャット・リベリオ']='キャットリベリオ',
                ['ドン・モグーラ']='ドンモグーラ',['ニセたいこう']='にせたいこう',
                ['ランディオル大帝']='ランディオル大帝＿変身後',['凶座長グルゴーマ']='グルゴーマ_変身後'}
            local forms={
                ['ボス_愁嘆の魔巣_邪黒鳥テペル']=572,['ボス_愁嘆の魔巣_真邪黒鳥テペル']=575,
                ['キャラクターライブラリ_聖鳥テペル']=573,['キャラクターライブラリ_聖鳥エルロ']=574,
                ['共闘ボス_ブオーン']=314,['ボス_タイジュ_グルゴーマ2']=604,
                ['闘技場_共闘_S']=572}
            local expected=0
            for _ in pairs(data) do expected=expected+1 end
            assert(expected==580)
            local source=require('local_names_en').species
            StaticFindObject=function() end
            LoadAsset=function(path)
                if path:find('Localization',1,true) then return nil end
                return {IsValid=function() return true end,ForEachRow=function(_,visit)
                    if path:find('DT_MonsterSkill',1,true) then
                        visit('test',{id='test',name_for_display='test'})
                        return
                    end
                    for _,s in pairs(data) do
                        local id=native[s[1]] or s[1]
                        visit(id,{id=id,name_for_display='',rank=s[3],skill='test'})
                    end
                    for id,n in pairs(forms) do
                        visit(id,{id=id,name_for_display=source[data[n][1]],rank=data[n][3],skill='test'})
                    end
                end}
            end
            package.loaded.roster={skillCaps=function() return {test=10},nil,{},{} end}
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local names=require('local_names_world')[code] or
                    require(code=='en' and 'local_names_en' or 'local_names')
                local db=catalog.load()
                local g=graph.build(db)
                for _,s in pairs(data) do
                    local id=native[s[1]] or s[1]
                    assert(g.rank[id] and db.species[id].name==names.species[s[1]],code..' '..id)
                end
                assert(g.rules[data[572][1]] and g.rules[data[575][1]])
                local raw={registered={}}
                local prefs={wantedEnabled=true,wantedSpecies={data[575][1]}}
                for id in pairs(forms) do
                    assert(not g.rank[id] and not g.rules[id] and not view.allowed(raw,db,id))
                    raw.registered[id]=true
                    assert(not view.allowed(raw,db,id))
                end
                local rows=view.model(raw,db,prefs).rows
                assert(#rows==expected,code)
                for _,r in ipairs(rows) do
                    assert(not forms[r.id] and r.rank==r.cells[1].text)
                    raw.registered[r.id]=true
                end
                local completed=view.model(raw,db,prefs)
                assert(completed.defaultFacet=='collected' and #completed.rows==expected)
                for _,r in ipairs(completed.rows) do assert(r.facets.collected and #r.actions==0) end
                -- Equal localized text alone must never hide two playable IDs.
                for _,n in ipairs({380,384}) do
                    local id=data[n][1]
                    db.species[id].name='same'
                    raw.registered[id]=nil
                end
                local pending=0
                for _,r in ipairs(view.model(raw,db,prefs).rows) do
                    if r.facets.unselected then pending=pending+1 end
                end
                assert(pending==2)
            end
        """)

    def test_old_encounter_selections_coalesce_without_rewriting_on_read(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute(r"""
            local store=require('synthesis_settings').open()
            local boss='ボス_愁嘆の魔巣_'
            local s,x='邪黒鳥テペル','真邪黒鳥テペル'
            local body='DQMSET1 13 17 50 1 1\n1\t@settings.enableWanted\n'..
                '1\t@settings.wanted.'..boss..x..'\n1\t@settings.wanted.'..x..'\n'..
                '1\t@settings.wanted.'..boss..s..'\n1\t@settings.wanted.old\n'..
                '1\t@settings.keepSpecies.'..boss..s..'\n2\ttalent\n'
            local h=2166136261
            for i=1,#body do h=((h~body:byte(i))*16777619)&0xffffffff end
            local data=body..('%08x\n'):format(h)
            local f=assert(io.open(store.path..'.1','wb'))
            assert(f:write(data)); assert(f:close())
            local settings=assert(store:read())
            f=assert(io.open(store.path..'.1','rb')); assert(f:read('*a')==data); f:close()
            assert(settings.generation==13 and not settings.wantedEnabled and #settings.wantedSpecies==0)
            assert(settings.overrides.talent==2 and not settings.overrides['@settings.keepSpecies.'..boss..s])
            local db={species={[s]={rank='S',name='S name'},[x]={rank='X',name='X name'}},skills={}}
            local registered={[s]=true}
            assert(not store:setWanted(x,'add',13,db,registered))
            settings=assert(store:enableWanted(true,13))
            assert(#settings.wantedSpecies==3 and settings.keptSpecies==nil)
            local active=require('synthesis_settings').policy(settings,db,{},registered).wantedSpecies
            assert(#active==1 and active[1]==x)
            assert(not store:setWanted(s,'remove',14,db,registered))
            assert(not store:setWanted(s,'add',14,db,registered))
            assert(store:setWanted(boss..x,'add',14,db,registered).generation==14)
            settings=assert(store:setWanted('old','remove',14))
            settings=assert(store:setWanted(s,'remove',15))
            assert(#settings.wantedSpecies==1 and settings.wantedSpecies[1]==x)
            settings=assert(store:enableWanted(false,16))
            assert(not settings.wantedEnabled and #store:read().wantedSpecies==0)
            local restored=assert(store:enableWanted(true,17))
            assert(#restored.wantedSpecies==1 and restored.wantedSpecies[1]==x)
        """)

    def test_collected_entries_stay_out_of_planning_in_every_language(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute("""
            local view=require('wanted_view')
            local data=require('species_recipes').species
            local locale=require('synth_locale')
            local catalogs=require('local_names_world')
            local settings={wantedEnabled=true,wantedSpecies={}}
            local raw={registered={},monsters={}}
            for _,entry in pairs(data) do raw.registered[entry[1]]=true end
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local names=code=='en' and require('local_names_en') or
                    code=='zh-Hans' and require('local_names') or catalogs[code]
                local db={species={}}
                for _,entry in pairs(data) do
                    local id=entry[1]
                    db.species[id]={rank=entry[3],name=assert(names.species[id],id)}
                end
                local page=view.model(raw,db,settings)
                assert(#page.rows==580 and page.defaultFacet=='collected' and #page.actions==0,code)
                for _,r in ipairs(page.rows) do assert(r.facets.collected and #r.actions==0,code) end
                local unseen=view.model({registered={},monsters={}},db,settings)
                assert(#unseen.rows==580,code)
                local advisory=0
                for _,r in ipairs(unseen.rows) do
                    assert(r.label==names.species[r.id] and r.facets.unselected,code)
                    if require('species_route_graph').canPlan(db,r.id) then
                        assert(r.actions[1].id=='addWanted',code)
                    else
                        advisory=advisory+1
                        assert(not r.actions[1] or r.actions[1].disabled,code)
                    end
                end
                assert(advisory==9)
            end
        """)

    def test_old_species_lists_retire_without_rewriting_preferences_on_read(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute(r"""
            local prefs=require('synthesis_settings')
            local store=prefs.open()
            local body='DQMSET1 15 29 50 1 1\n1\t@settings.enableWanted\n1\t@settings.wanted.target\n'..
                '1\t@settings.protectX\n3\ttalent\n'
            for i=1,40 do body=body..'1\t@settings.keepSpecies.species'..i..'\n' end
            local h=2166136261
            for i=1,#body do h=((h~body:byte(i))*16777619)&0xffffffff end
            local data=body..('%08x\n'):format(h)
            local f=assert(io.open(store.path..'.1','wb'))
            assert(f:write(data)); assert(f:close())
            local s=assert(store:read())
            f=assert(io.open(store.path..'.1','rb')); assert(f:read('*a')==data); f:close()
            assert(s.generation==15 and s.maxPlus==29 and s.protectTeam and s.protectFavorite)
            assert(not s.wantedEnabled and #s.wantedSpecies==0 and s.overrides.talent==3)
            assert(s.keptSpecies==nil and s.protectX==nil and store.setKept==nil)
            for id in pairs(s.overrides) do assert(id=='talent',id) end
            local db={species={target={rank='X',catalogId='ケイローン'}},skills={talent={}}}
            local p=prefs.policy(s,db,{})
            assert(p.keptSpecies==nil and p.thresholds.talent==3 and #p.wantedSpecies==0)
            assert(not store:quota('@settings.keepSpecies.species1',1))
            assert(not store:quota('@settings.rareEntryConsent',1))
            s=assert(store:pauseQuotas(true))
            assert(s.generation==16 and not next(prefs.policy(s,db,{}).thresholds))
            f=assert(io.open(store.path..'.0','rb')); local saved=f:read('*a'); f:close()
            assert(not saved:find('@settings.keepSpecies.',1,true) and not saved:find('@settings.protectX',1,true))
            local again=assert(prefs.open():read())
            assert(again.quotasPaused and not again.wantedEnabled and #again.wantedSpecies==0)
            again=assert(store:enableWanted(true,again.generation))
            assert(again.wantedEnabled and again.wantedSpecies[1]=='target')
            assert(again.overrides.talent==3 and again.maxPlus==29 and again.maxPointGap==50)
        """)

    def test_disabled_legacy_list_never_returns_after_opt_in(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute(r"""
            local prefs=require('synthesis_settings')
            local store=prefs.open()
            local body='DQMSET1 15 17 50 1 1\n1\t@settings.wanted.target\n2\tskill\n'
            local h=2166136261
            for i=1,#body do h=((h~body:byte(i))*16777619)&0xffffffff end
            local f=assert(io.open(store.path..'.1','wb'))
            assert(f:write(body..('%08x\n'):format(h))); assert(f:close())
            local s=assert(store:read())
            assert(s.keptSpecies==nil and s.generation==15 and s.maxPlus==17)
            s=assert(store:enableWanted(true,s.generation))
            assert(#s.wantedSpecies==0 and s.overrides.skill==2 and s.wantedEnabled)
        """)

    def test_eight_target_preferences_migrate_and_conflicting_modes_stay_closed(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute(r"""
            local prefs=require('synthesis_settings')
            local store=prefs.open()
            local function write(two)
                local body='DQMSET1 15 29 50 1 1\n1\t@settings.enableWanted\n1\t@settings.rareEntryConsent\n3\tskill\n'
                if two then body=body..'1\t@settings.onlyTwoSkills\n' end
                for i=8,1,-1 do body=body..'1\t@settings.wanted.goal'..i..'\n' end
                local h=2166136261
                for i=1,#body do h=((h~body:byte(i))*16777619)&0xffffffff end
                local f=assert(io.open(store.path..'.1','wb'))
                assert(f:write(body..('%08x\n'):format(h))); assert(f:close())
            end
            write(false)
            local s=assert(store:read())
            assert(s.wantedEnabled and not s.wantedIgnoreLimits and s.overrides.skill==3)
            assert(table.concat(s.wantedSpecies,',')=='goal1,goal2,goal3,goal4')
            write(true)
            s=assert(store:read())
            assert(not s.wantedEnabled and #s.wantedSpecies==0 and not s.legacyWanted)
            assert(s.onlyTwoSkills and not store:enableWanted(true,s.generation))
            local ui=require('wanted_view').controls(s)
            assert(not ui.rows and ui.fields[1].disabled and ui.fields[1].onToggle.disabled)
        """)

    def test_exception_is_opt_in_and_independent_from_normal_filters(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute(r"""
            local prefs=require('synthesis_settings')
            local store=prefs.open()
            local db={species={T={rank='S',name='Goal',catalogId='竜王'}},skills={}}
            local raw={registered={},monsters={}}
            local s=assert(store:enableWanted(true,0))
            local field=require('wanted_view').controls(s).fields[2]
            assert(field.id=='wantedIgnoreLimits' and not field.value and field.onToggle.id=='toggleWantedLimits')
            assert(not store:setWantedIgnoreLimits(true,0))
            s=assert(store:setWantedIgnoreLimits(true,s.generation))
            assert(store:read().wantedIgnoreLimits)
            assert(not store:quota('@settings.wantedIgnoreLimits',0))
            local p=prefs.policy(s,db,{},raw.registered)
            assert(not p.wantedIgnoreLimits and p.maxPlus==50 and p.maxPointGap==100 and p.protectMaxPlus)
            s=assert(store:setWanted('T','add',s.generation,db,raw.registered))
            assert(prefs.policy(s,db,{},raw.registered).wantedIgnoreLimits)
            local rules=require('workshop_ui').settings(s)
            for _,f in ipairs(rules.fields) do if f.id=='onlyTwoSkills' then assert(f.disabled and f.caption) end end
            local filters={minLevel=30,maxPlus=50,maxPointGap=100,protectTeam=true,protectFavorite=true,onlyTwoSkills=true}
            assert(not store:filters(filters)); assert(not store:read().onlyTwoSkills)
            s=assert(store:enableWanted(false,s.generation))
            assert(not prefs.policy(s,db,{},raw.registered).wantedIgnoreLimits)
            assert(not store:setWantedIgnoreLimits(false,s.generation))
            s=assert(store:filters(filters))
            assert(s.onlyTwoSkills and not store:enableWanted(true,s.generation))
            filters.onlyTwoSkills=false
            s=assert(store:filters(filters)); s=assert(store:enableWanted(true,s.generation))
            assert(s.wantedIgnoreLimits)
            s=assert(store:setWantedIgnoreLimits(false,s.generation))
            assert(not prefs.policy(store:read(),db,{},raw.registered).wantedIgnoreLimits)
        """)

    def test_native_block_on_one_pair_cannot_hide_the_next_action(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute("""
            local status=require("rare_route_status")
            local db={species={A={name='Alpha'},B={name='Beta'}}}
            local plan={manual=true,minLevel=10,blockers={native=true,training=true},
                blockedStep={a='A',b='B'},needs={A=1},training={B=1}}
            require('synth_locale').set('en')
            local text=status.message(db,plan,{},true)
            assert(text:find('Train to level 10',1,true))
            assert(not text:find('failed') and not text:find('Try different parents'))
            plan.blockers={native=true}
            plan.training,plan.needs={},{}
            assert(status.message(db,plan,{},true,true)=='')
            assert(status.message(db,plan,{},true,false):find('in-game check',1,true))
            plan.blockers.reserve=true
            assert(not status.message(db,plan,{},true,false):find('in-game check',1,true))
        """)

    def test_tree_lock_requires_current_goal_and_generation_and_clears_with_it(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute("""
            local prefs=require('synthesis_settings')
            local store=prefs.open()
            local db={species={T={rank='X',name='Goal',catalogId='ケイローン'},A={},B={}},
                wantedGraph={rules={T={{'A','B'}}},carriers={}},skills={}}
            local s=assert(store:enableWanted(true,0))
            assert(not store:setTreeLock('T',true,s.generation,db,{}))
            s=assert(store:setWanted('T','add',s.generation,db,{}))
            assert(not store:setTreeLock('T',true,s.generation-1,db,{}))
            s=assert(store:setTreeLock('T',true,s.generation,db,{}))
            local read=assert(prefs.open():read())
            assert(read.treeLocks.T and not next(read.overrides))
            assert(require('parent_policy').copy(prefs.policy(read,db,{},{})).treeLocks.T)
            assert(not prefs.policy(read,db,{},{T=true}).treeLocks.T)
            assert(not store:setTreeLock('T',false,s.generation,db,{T=true}))
            assert(not store:quota('@settings.treeLock.T',1))
            s=assert(store:setWanted('T','remove',s.generation,db,{}))
            s=assert(store:setWanted('T','add',s.generation,db,{}))
            assert(not s.treeLocks.T)
            s=assert(store:setTreeLock('T',true,s.generation,db,{}))
            s=assert(store:enableWanted(false,s.generation))
            assert(not next(store:read().treeLocks))
            assert(store:enableWanted(true,s.generation).treeLocks.T)
        """)

    def test_live_x_exceptions_end_on_registration_without_changing_s_or_saved_preferences(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute("""
            local prefs=require('synthesis_settings')
            local store=prefs.open()
            local db={skills={},species={x={rank='X',name='Chiron',catalogId='ケイローン'},
                s={rank='S',name='Dragonlord',catalogId='竜王'}}}
            local raw={registered={},monsters={}}
            local s=assert(store:enableWanted(true,0))
            s=assert(store:setWanted('s','add',s.generation,db,raw.registered))
            s=assert(store:setTreeLock('s',true,s.generation,db,raw.registered))
            s=assert(store:setWanted('x','add',s.generation,db,raw.registered))
            s=assert(store:setWantedIgnoreLimits(true,s.generation))
            local function inspect()
                local p=prefs.policy(s,db,{},raw.registered)
                local picker={items={{}},cursor=1,copies=1}
                local model=require('goal_view').build(picker,raw,db,{},nil,nil,nil,s.wantedSpecies)
                local detail=model.goalSections(model.rows[1])
                local locks=require('workshop_ui').materials(raw,db,{targets={}},s.wantedSpecies)
                assert(locks.sections[2].text==detail[2].text)
                return p,detail[1].text,detail[2].text
            end
            require('synth_locale').set('en')
            local both,goals,skills=inspect()
            assert(both.treeLocks.x and both.treeLocks.s and both.xGoals.x and both.wantedIgnoreLimits)
            assert(goals:find('X goals go first',1,true) and skills:find('selected X goal',1,true))
            raw.registered.x=true
            local one,left,tip=inspect()
            assert(one.wantedIgnoreLimits and not next(one.xGoals) and one.treeLocks.s and not one.treeLocks.x)
            assert(#one.wantedSpecies==1 and one.wantedSpecies[1]=='s')
            assert(left:find('Dragonlord',1,true) and not tip:find('selected X goal',1,true))
            raw.registered.s=true
            local none,empty,restored=inspect()
            assert(not none.wantedIgnoreLimits and not next(none.treeLocks) and #none.wantedSpecies==0)
            assert(empty:find('No selected goals',1,true) and restored==tip)
            local unchanged=store:read()
            assert(unchanged.generation==s.generation and unchanged.wantedIgnoreLimits)
            assert(unchanged.treeLocks.s and #unchanged.wantedSpecies==2)
        """)

    def test_bestiary_history_frees_a_slot_even_after_the_monster_was_consumed(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute("""
            local prefs=require('synthesis_settings')
            local graph=require('species_route_graph')
            local store=prefs.open()
            local db={species={},skills={}}
            for _,row in pairs(require('species_recipes').species) do
                db.species[row[1]]={name=row[1],rank=row[3]}
            end
            local candidates={}
            for id in pairs(db.species) do if graph.canPlan(db,id) then candidates[#candidates+1]=id end end
            table.sort(candidates)
            local registry={}
            local s=assert(store:enableWanted(true,0))
            for i=1,graph.maxGoals do
                s=assert(store:setWanted(candidates[i],'add',s.generation,db,registry))
            end
            local another=candidates[graph.maxGoals+1]
            assert(not store:setWanted(another,'add',s.generation,db,registry))
            registry[candidates[1]]=true
            assert(#prefs.policy(s,db,{},registry).wantedSpecies==graph.maxGoals-1)
            assert(not store:setWanted(candidates[1],'remove',s.generation,db,registry))
            assert(not store:setWanted(candidates[1],'add',s.generation,db,registry))
            s=assert(store:setWanted(another,'add',s.generation,db,registry))
            assert(#s.wantedSpecies==graph.maxGoals)
            for _,id in ipairs(store:read().wantedSpecies) do assert(id~=candidates[1]) end
            local before=s.generation
            s=assert(store:enableWanted(false,before))
            assert(not store:setWanted(another,'add',before,db,registry))
            assert(not store:setWanted(another,'add',s.generation,db,registry))
            s=assert(store:enableWanted(true,s.generation))
            assert(#s.wantedSpecies==graph.maxGoals and #prefs.policy(s,db,{},registry).wantedSpecies==graph.maxGoals)
        """)
