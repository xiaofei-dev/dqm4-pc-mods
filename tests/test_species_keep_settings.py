import unittest

import test_entry


class SpeciesKeepSettingsTests(unittest.TestCase):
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
                if i<=6 then s=assert(store:setWanted(row[1],'add',s.generation)) end
            end
            db.species.duplicate={rank='X',name='Other form',catalogId=data[576][1]}
            local model=view.model(raw,db,s)
            assert(#model.pool==6 and #model.rows==8 and #store:read().wantedSpecies==8)
            assert(#view.achieved(raw,s,db)==0 and #view.completedModel({'gift'},db).rows==0)
            local policy=prefs.policy(s,db,{})
            assert(#policy.wantedSpecies==6 and policy.keptSpecies==nil)
            assert(not store:setWanted('old','add',s.generation,db))
            assert(not store:setWanted('duplicate','add',s.generation,db))
            assert(store:read().generation==s.generation)
            for _,n in ipairs({380,576}) do
                s=assert(store:setWanted(data[n][1],'add',s.generation,db))
            end
            s=assert(store:read())
            assert(#s.wantedSpecies==8 and #view.model(raw,db,s).pool==8 and s.keptSpecies==nil)
            db.species[data[380][1]].rank='A'
            assert(#view.model(raw,db,s).pool==7 and #prefs.policy(s,db,{}).wantedSpecies==7)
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
            for _,s in pairs(data) do if s[3]=='S' or s[3]=='X' then expected=expected+1 end end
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
                assert(#view.achieved(raw,prefs)==0)
                local rows=view.model(raw,db,prefs).rows
                assert(#rows==expected,code)
                for _,r in ipairs(rows) do
                    assert(not forms[r.id] and r.rank==r.cells[1].text)
                    raw.registered[r.id]=true
                end
                assert(#view.model(raw,db,prefs).rows==0)
                -- Equal localized text alone must never hide two playable IDs.
                for _,n in ipairs({380,384}) do
                    local id=data[n][1]
                    db.species[id].name='same'
                    raw.registered[id]=nil
                end
                assert(#view.model(raw,db,prefs).rows==2)
            end
        """)

    def test_old_encounter_selections_coalesce_without_rewriting_on_read(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute(r"""
            local store=require('synthesis_settings').open()
            local view=require('wanted_view')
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
            assert(settings.generation==13 and #settings.wantedSpecies==3 and settings.keptSpecies==nil)
            assert(settings.overrides.talent==2 and not settings.overrides['@settings.keepSpecies.'..boss..s])
            local db={species={[s]={rank='S',name='S name'},[x]={rank='X',name='X name'}}}
            local raw={registered={[s]=true}}
            local model=view.model(raw,db,settings)
            assert(#model.rows==1 and model.rows[1].facets.selected and #model.pool==2)
            assert(#view.achieved(raw,settings)==1)
            for i,item in ipairs(model.pool) do
                assert((item.id==s or item.id==x) and item.done==(item.id==s))
                assert(item.rank==(item.id==x and 'X' or item.id==s and 'S' or ''))
            end
            assert(store:setWanted(boss..x,'add',13).generation==13)
            settings=assert(store:setWanted('old','remove',13))
            assert(#settings.wantedSpecies==2 and settings.keptSpecies==nil)
            settings=assert(store:setWanted(s,'remove',14))
            assert(#settings.wantedSpecies==1 and settings.wantedSpecies[1]==x)
            settings=assert(store:enableWanted(false,15))
            assert(view.model(raw,db,settings).pool==nil and store:read().wantedSpecies[1]==x)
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
                assert(#page.rows==0 and #page.pool==0,code)
                local unseen=view.model({registered={},monsters={}},db,settings)
                assert(#unseen.rows>8,code)
                for _,r in ipairs(unseen.rows) do
                    assert(r.label==names.species[r.id] and r.actions[1].id=='addWanted',code)
                end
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
            assert(s.wantedEnabled and s.wantedSpecies[1]=='target' and s.overrides.talent==3)
            assert(s.keptSpecies==nil and s.protectX==nil and store.setKept==nil)
            for id in pairs(s.overrides) do assert(id=='talent',id) end
            local db={species={target={rank='X',catalogId='ケイローン'}},skills={talent={}}}
            local p=prefs.policy(s,db,{})
            assert(p.keptSpecies==nil and p.thresholds.talent==3 and p.wantedSpecies[1]=='target')
            assert(not store:quota('@settings.keepSpecies.species1',1))
            s=assert(store:pauseQuotas(true))
            assert(s.generation==16 and not next(prefs.policy(s,db,{}).thresholds))
            f=assert(io.open(store.path..'.0','rb')); local saved=f:read('*a'); f:close()
            assert(not saved:find('@settings.keepSpecies.',1,true) and not saved:find('@settings.protectX',1,true))
            local again=assert(prefs.open():read())
            assert(again.quotasPaused and again.wantedEnabled and again.wantedSpecies[1]=='target')
            assert(again.overrides.talent==3 and again.maxPlus==29 and again.maxPointGap==50)
        """)

    def test_legacy_settings_without_species_lists_preserve_targets_and_skill_limits(self):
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
            assert(s.wantedSpecies[1]=='target' and s.overrides.skill==2 and s.wantedEnabled)
        """)
