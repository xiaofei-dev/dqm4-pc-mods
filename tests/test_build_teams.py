"""Exercise the real nine-language catalog, not localized fixture labels."""
import unittest
from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class BuildTeamTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            locale=require('synth_locale')
            teams=require('build_teams')
            editor=require('build_view')
            db={species={},skills={},maxPoints={}}
            aliases={['MPアップ3']='ＭＰアップ３',['凶座長グルゴーマ']='グルゴーマ２',
                ['キラーマシン2']='キラーマシン２',['ケイローン']='chiron-native'}
            function loadNames(code)
                locale.set(code)
                local names=require('local_names_world')[code] or (code=='en'
                    and require('local_names_en') or require('local_names'))
                for id,n in pairs(names.species) do
                    db.species[aliases[id] or id]={catalogId=id,name=n,rank='A'}
                end
                for id,n in pairs(names.skills) do
                    db.skills[aliases[id] or id]={catalogId=id,name=n}
                    db.maxPoints[aliases[id] or id]=200
                end
            end
            loadNames('zh-Hans')
        """)

    def test_profile_tracks_real_species_and_selected_talents_in_every_language(self):
        self.vm.execute("""
            for _,code in ipairs(locale.option('').values) do
                loadNames(code)
                local data=require('talent_unlocks')
                db.maxPoints['インテリ']=150
                local roles=require('team_roles')
                local function view(builds)
                    return editor.model({},{monsters={}},db,{},builds).rows[3].sections
                end
                local b=teams.apply('team-daily',db)
                local fields=view(b)
                assert(fields[3].text==roles.reason('team-daily',3))
                assert(fields[4].stats[2].value==700 and #fields[4].stats==6)
                assert(fields[4].stats[4].value==1200 and fields[4].stats[5].value==1110)
                local stats=fields[4].stats
                assert(stats[2].rank==1 and stats[5].rank==2 and stats[1].rank==580 and stats[2].total==580)
                assert(fields[5].text:find('Lv.40',1,true) and fields[6].text:find('Lv.60',1,true))
                assert(fields[7].text:find('3 SP  '..data.labels[code].a79[1],1,true))
                assert(fields[8].text:find('+192',1,true))
                local t=b[3].skills
                t[1],t[3]=t[3],t[1]
                assert(view(b)[3].text==roles.reason('team-daily',3))
                table.remove(t,3)
                assert(view(b)[3].stats and #view(b)==7)
                db.maxPoints['インテリ']=200
                assert(#view(teams.apply('team-daily',db))==8)
                local select=editor.model({slot=3,pickSpecies=true,draft=b[3]},{monsters={}},db,{},b)
                local fields=select.speciesSections({id='メタルスライム',sections={}})
                assert(#fields==3 and fields[1].stats[1].value==710)
            end
        """)

    def test_gear_is_role_specific_and_never_required_or_saved(self):
        self.vm.execute("""
            local builds=teams.apply('team-scout',db)
            local b=builds[1]
            local raw={monsters={
                {id=10,kind=b.species,plus=1,skills=b.skills,accessory='wrong'},
                {id=20,kind=b.species,plus=70,skills={b.skills[2],b.skills[1],b.skills[3]}},
                {id=30,kind=b.species,plus=70,skills={b.skills[1],b.skills[2]},accessory='crown-of-wisdom'},
            }}
            local function lookup(max)
                local rows={}
                for _,r in ipairs(editor.model({buildMaxPlus=max},raw,db,{},builds).rows) do
                    rows[r.id]=r
                end
                return rows
            end
            local rows=lookup(true)
            local r=rows['team-scout']
            assert(r.teamOwned[1]==20 and r.teamOwned[2]==10 and not r.teamOwned[3])
            assert(r.teamReady[1]==20 and not r.teamReady[2] and r.sections[3].label:find('待强化'))
            local scout=r.sections[2].accessory
            assert(scout.title:find('智力王冠++',1,true) and scout.bonus=='智力 +100')
            assert(scout.traits:find('驯服提升') and r.keywords:find('金属杀手'))
            local daily=rows['team-daily'].sections[5].accessory
            assert(daily.title:find('魔力王冠++',1,true) and daily.traits:find('魔力之风'))
            assert(rows['team-arena'].sections[4].accessory.title:find('生命王冠'))
            assert(rows['team-daily'].sections[2].accessory.note and not scout.note)
            raw.monsters[1].accessory=nil
            raw.monsters[2].accessory='something-else'
            local again=lookup(true)['team-scout']
            assert(again.teamOwned[1]==20 and again.teamOwned[2]==10 and again.teamReady[1]==20)
            local off=lookup(false)['team-scout']
            assert(off.teamReady[1] and off.teamReady[2] and not off.teamReady[3])
            assert(not off.teamOwned[3] and not off.teamOwned[4])
            local action,nextBuilds=teams.member({},{team='team-scout',member=2,slot=4},{},db)
            assert(action=='save' and nextBuilds[4].species==b.species and not nextBuilds[4].accessory)
        """)

    def test_portrait_checks_use_distinct_completed_monsters_not_active_slots(self):
        self.vm.execute("""
            local b=teams.apply('team-scout',db)[1]
            local s=b.skills
            local raw={monsters={
                {id=1,kind=b.species,plus=70,skills={{id=s[3]},{id=s[2]},{id=s[1]}},favorite=true},
                {id=2,kind=b.species,plus=69,skills=s},
                {id=3,kind=b.species,plus=70,skills={s[1],s[2],'wrong'}},
                {id=4,kind='other',plus=100,skills=s}}}
            local function ready(maxPlus)
                for _,r in ipairs(editor.model({buildMaxPlus=maxPlus},raw,db,{},{}).rows) do
                    if r.id=='team-scout' then return r.teamReady,r.sections end
                end
            end
            local ids,sections=ready(true)
            assert(ids[1]==1 and not ids[2] and not ids[3] and not ids[4])
            assert(sections[2].label:find('已完成') and not sections[3].label:find('已完成'))
            ids=ready(false)
            assert(ids[1]==1 and ids[2]==2 and not ids[3] and not ids[4])
            db.species[b.species].rank='X'
            assert(not next((ready(true))))
            raw.monsters[2].plus=100
            ids=ready(true)
            assert(ids[1]==2 and not ids[2])
        """)

    def test_member_placement_preserves_other_slots_rejects_bad_ids_and_needs_confirmation(self):
        self.vm.execute("""
            local panel=require('mouse_panel')
            local picker=require('team_members')
            local state,builds={},teams.apply('team-daily',db)
            local m=editor.model(state,{monsters={}},db,{},builds)
            local calls=0
            local ui=panel.bind(nil,m,function(action,id,values)
                calls=calls+1
                local op,b=editor.action(state,action,id,values,builds,db,{})
                assert(op=='save' and state.slot==3 and b[3].species=='聖鳥エルロ')
                assert(builds[3].species=='メタルスライム')
                for _,i in ipairs({1,2,4}) do
                    assert(builds[i].species==b[i].species and builds[i]~=b[i])
                end
            end)
            for _,r in ipairs(m.rows) do
                if r.id=='team-kandar' then
                    local source=picker.request(r,2)
                    panel.action(ui,picker.choose(m,source,3))
                    assert(ui.confirm and calls==0)
                    panel.confirm(ui,false)
                    assert(not ui.confirm and calls==0)
                    panel.action(ui,picker.choose(m,source,3))
                    panel.confirm(ui,true)
                end
            end
            assert(calls==1)
            for _,bad in ipairs({
                {team='team-kandar',member=3,slot=1},{team='team-kandar',member=1,slot=0},
                {team='team-kandar',member=1,slot=4.5},{team='unknown',member=1,slot=1}
            }) do
                assert(not editor.action(state,'buildApplyMember',bad,nil,builds,db,{}))
            end
            editor.action(state,'buildEdit',2,nil,builds,db,{})
            assert(not editor.action(state,'buildApplyMember',{team='team-kandar',member=2,slot=1},nil,builds,db,{}))
        """)

    def test_catalog_tiers_legal_sizes_and_editable_copies(self):
        self.vm.execute("""
            for _,code in ipairs(locale.option('').values) do
                loadNames(code)
                local m=editor.model({},{monsters={}},db,{}, {})
                local groups,seen,tips,members=0,{},{},0
                for _,row in ipairs(m.rows) do
                    if row.team then
                        assert(not seen[row.id]); seen[row.id]=true
                        if row.groupTitle then groups=groups+1 end
                        local b=assert(teams.apply(row.id,db))
                        local applied=editor.model({},{monsters={}},db,{},b)
                        assert(#b==#row.team and #b+2==#row.sections)
                        local tip=row.sections[1]
                        assert(tip.label:find(locale.t("队伍用法","How to play"),1,true)==1 and tip.mark=="target")
                        assert(#tip.text>0 and not tips[tip.text] and not tip.text:find("%s",1,true))
                        tips[tip.text]=true
                        assert(row.sections[#b+2].mark=="book")
                        local size=0
                        for i,r in ipairs(b) do
                            local display=row.sections[i+1]
                            assert(display.reason and #display.reason>0 and not display.reason:find('%s',1,true))
                            local role=applied.rows[i].sections[3]
                            assert(role.text==display.reason and role.label:find(row.label,1,true),code..' '..row.id)
                            members=members+1
                            local gear=assert(display.accessory,code..' '..row.id)
                            assert(not r.accessory and role.accessory.title==gear.title and role.accessory.traits==gear.traits)
                            assert(gear.title:find('++',1,true) and gear.bonus:find('+',1,true))
                            local first,second=gear.traits:match('^(.+)  /  (.+)$')
                            assert(first and second and first~=second and row.keywords:find(gear.traits,1,true))
                            local info=require('monster_traits').get(db.species[r.species].catalogId)
                            for _,group in ipairs({info.S,display.size=='L' and info.L or {}}) do
                                for _,t in ipairs(group) do
                                    assert(first~=t.name and second~=t.name,code..' '..row.id..' '..t.name)
                                end
                            end
                            assert(#display.teamTalents==3)
                            for j,link in ipairs(display.teamTalents) do
                                assert(link.skill==r.skills[j] and link.name==db.skills[link.skill].name)
                            end
                            size=size+(display.label:sub(1,1)=='L' and 2 or 1)
                            assert(#r.skills==3 and display.portraitKind==r.species)
                            assert(display.label:find(db.species[r.species].name,1,true))
                            for _,id in ipairs(r.skills) do assert(display.text:find(db.skills[id].name,1,true)) end
                        end
                        assert(size==4 and not row.detailActions[1].destructive)
                    end
                end
                assert(#m.rows==22 and groups==3 and not m.teamWarning,code..' '..#m.rows)
                assert(members==54)
            end
            assert(teams.apply('team-fast',db)[3].species=='キラーマシン２')
            assert(teams.apply('team-fast',db)[1].skills[1]=='グルゴーマ２')
            assert(teams.apply('team-debuff',db)[1].species=='chiron-native')
            local state={}
            local function act(builds,action,id)
                return editor.action(state,action,id,nil,builds,db,{})
            end
            local saved,b=act({},'buildApplyTeam','team-scout')
            assert(saved=='save' and b[1].species==b[4].species)
            assert(act(b,'buildEdit',1)=='refresh')
            assert(not act(b,'buildApplyTeam','team-break'))
            act(b,'buildRemove',b[1].skills[2])
            saved,b=act(b,'buildSave')
            assert(#b[1].skills==2 and #b[2].skills==3 and #teams.apply('team-scout',db)[1].skills==3)
            saved,b=act(b,'buildApplyTeam','team-break')
            assert(#b==2 and not b[3] and not b[4])
        """)

    def test_coop_tactics_use_local_names_and_the_equipped_talent_thresholds(self):
        self.vm.execute("""
            local data=require('talent_unlocks')
            local attacks={['team-daily']='a216',['team-sustain']='a216',
                ['team-kandar']='a56',['team-rider']='a3'}
            for _,code in ipairs(locale.option('').values) do
                loadNames(code)
                local model=editor.model({},{monsters={}},db,{}, {})
                local count=0
                for _,row in ipairs(model.rows) do
                    local attack=attacks[row.id]
                    if attack then
                        count=count+1
                        local function check(value)
                            assert(row.sections[1].text:find(value,1,true),code..' '..row.id..' '..value)
                        end
                        local b=teams.apply(row.id,db)
                        check(db.species[b[1].species].name)
                        check(db.species[b[2].species].name)
                        check(data.labels[code][attack][1])
                        if attack=='a216' then check(data.labels[code].a47[1]) else check(row.label) end
                        if row.id~='team-sustain' then
                            local source=db.skills[b[1].skills[1]]
                            check(source.name)
                            local cost
                            for _,entry in ipairs(data.trees[source.catalogId]) do
                                if entry[2]==attack then cost=entry[1] end
                            end
                            check(assert(cost)..' SP')
                        end
                        if row.id=='team-rider' then check('60') end
                    end
                end
                assert(count==4,code)
            end
        """)

    def test_team_browser_stays_on_one_scrollable_page_across_resize_and_filters(self):
        self.vm.execute("""
            local panel=require('mouse_panel')
            local m=require('workshop_ui').workspace(editor.model({}, {monsters={}},db,{},{}))
            assert(m.teamBrowser and m.subtabs and not m.queryable and not m.fitPairs)
            local s=panel.bind(nil,m,function() end)
            local sizes={{760,440},{920,560},{1200,700},{920,560}}
            local function check(facet,q,count)
                panel.facet(s,facet)
                panel.filter(s,q)
                for i,size in ipairs(sizes) do
                    panel.fitRows(s,size[2],size[1])
                    local rows,pages,total=panel.page(s)
                    assert(s.page==1 and pages==1 and #rows==count and total==count,facet..' '..size[1])
                    if count>0 then
                        if i==1 then panel.select(s,rows[count]) end
                        assert(s.selected==rows[count].id)
                    end
                end
            end
            check('all','',#m.rows)
            check('pvp','',6)
            check('magic','索玛',2)
            check('stars','',0)
            check('all','',#m.rows)
        """)

    def test_browse_by_mode_member_talent_and_tactic_without_changing_slots(self):
        self.vm.execute("""
            local panel=require('mouse_panel')
            local existing=teams.apply('team-scout',db)
            local state={favorites={['team-arena']=true,['team-daily']=true}}
            local m=editor.model(state,{monsters={}},db,{},existing)
            local s=panel.bind(nil,m,function() error('Browsing dispatched an edit') end)
            local function browse(facet,q,n)
                panel.facet(s,facet)
                panel.filter(s,q)
                local rows,pages,count=panel.page(s)
                assert(#rows==n and count==n and pages==1,facet..' '..q..' '..count)
                assert(s.selected==(rows[1] and rows[1].id))
                return rows
            end
            browse('all','',22)
            browse('coop','',5)
            browse('pve','',7)
            browse('pvp','',6)
            browse('magic','',5)
            browse('stars','',2)
            assert(browse('all','暗之精髓',1)[1].id=='team-arena')
            assert(browse('pve','回声',1)[1].id=='team-echo')
            browse('magic','索玛',2)
            assert(browse('pvp','索玛',1)[1].id=='team-reflect')
            browse('coop','索玛',0)
            assert(not panel.selected(s))
            local row=browse('stars','索玛',1)[1]
            assert(row.detailActions[1].destructive)
            local result,nextBuilds=editor.action(state,'buildApplyTeam',row.id,nil,existing,db,{})
            assert(result=='save' and nextBuilds[1].species=='ゾーマ')
            local nextModel=editor.model(state,{monsters={}},db,{},nextBuilds)
            local nextState=panel.bind(s,nextModel,function() end)
            assert(#panel.page(nextState)==22 and nextState.selected==1 and nextState.facet=='all' and nextState.query=='')
            assert(existing[1].species=='ゴールデンスライム')
        """)

    def test_first_acquisition_is_distinct_from_an_empty_paddock_and_never_blocks_apply(self):
        self.vm.execute("""
            for _,code in ipairs(locale.option('').values) do
                loadNames(code)
                local tr=locale.t
                local team=teams.apply('team-daily',db)
                local id=team[3].species
                local raw={monsters={},registered={[team[4].species]=true}}
                local existing={[1]=team[1]}
                local model=editor.model({},raw,db,{},existing)
                local uncollected,empty=tr('未获得','Uncollected'),tr('未持有','Missing')
                local row=model.rows[5]
                assert(row.id=='team-daily' and row.sections[4].label:find(uncollected,1,true))
                assert(row.sections[5].label:find(empty,1,true))
                local op,b=editor.action({},'buildApplyTeam',row.id,nil,existing,db,{})
                assert(op=='save' and b[3].species==id and #b==4)
                local slots=editor.model({},raw,db,{},b).rows
                assert(slots[3].cells[1].text==uncollected and slots[4].cells[1].text==empty)
                local picker=editor.model({slot=3,pickSpecies=true,draft=b[3]},raw,db,{},b)
                local s=picker.speciesSections({id=id,sections={{label='Owned'}}})
                assert(s[2].label==uncollected and s[2].text==slots[3].sections[2].text)
                local plan={[3]={status='Ready',detail='Next pair'}}
                local ready=editor.model({},raw,db,{},b,plan).rows[3]
                assert(ready.cells[1].text=='Ready' and ready.sections[2].text=='Next pair')
                assert(ready.heading:find(uncollected,1,true))
                raw.monsters={{kind=id,level=1,protected=true}}
                local held=editor.model({},raw,db,{},b).rows[3]
                assert(held.cells[1].text==tr('待扫描','Scan needed'))
                assert(not raw.registered[id] and existing[2]==nil)
            end
        """)

    def test_no_wrong_size_after_editing_other_builds_or_copying_a_shared_member(self):
        self.vm.execute("""
            local rush=teams.apply('team-rush',db)
            local big=teams.apply('team-break',db)
            local function details(b,n)
                return editor.model({},{monsters={}},db,{},b).rows[n].sections[3]
            end
            assert(details(rush,1).label:find('四小速攻 · S',1,true))
            assert(details(big,1).label:find('双大破掩护 · L',1,true))
            assert(details({rush[1]},1).stats and details({[4]=big[2]},4).stats)
        """)

    def test_guide_urls_are_static_and_unavailable_browser_leaves_builds_editable(self):
        self.vm.execute("""
            local state,saved={},teams.apply('team-daily',db)
            local guide=require('team_guide')
            local calls={}
            guide.open=function(url) calls[#calls+1]=url; return false end
            local function view() return editor.model(state,{monsters={}},db,{},saved) end
            local m=view()
            assert(#calls==0)
            for _,row in ipairs(m.rows) do
                if row.team then
                    assert(row.detailActions[3].id=='buildTeamGuide')
                    assert(editor.action(state,'buildTeamGuide',row.id,{url='file:///fake'},saved,db,{})=='refresh')
                    local link=calls[#calls]
                    local footer=row.sections[#row.sections]
                    assert(guide.valid(link) and footer.guideUrl==link)
                    assert(not footer.text:find(link,1,true))
                end
            end
            assert(#calls==18)
            assert(not editor.action(state,'buildTeamGuide','team-missing',nil,saved,db,{}))
            assert(editor.action(state,'buildTeamGuide','team-arena',nil,saved,db,{})=='refresh')
            local refreshed=view()
            assert(refreshed.selectedId=='team-arena' and #calls==19)
            for _,row in ipairs(refreshed.rows) do
                if row.team then
                    local failed=row.sections[1].text:find('无法打开浏览器',1,true)
                    assert((failed~=nil)==(row.id=='team-arena'))
                    if failed then assert(row.sections[1].text:find('https://gamewith.jp/monsters4/592142',1,true)) end
                end
            end
            assert(editor.action(state,'buildEdit',1,nil,saved,db,{})=='refresh')
            assert(not editor.action(state,'buildTeamGuide','team-arena',nil,saved,db,{}))
            assert(#calls==19 and state.draft.species=='ロックちょう' and #saved==4)
        """)

    def test_partial_or_ambiguous_catalog_cannot_replace_user_plans(self):
        self.vm.execute("""
            db.species['ボス_ロックちょう']={rank='S',catalogId='ロックちょう'}
            local team=teams.apply('team-daily',db)
            assert(team[1].species=='ロックちょう' and team[1].skills[2]=='ＭＰアップ３')
            db.skills.duplicate={catalogId='MPアップ3'}; db.maxPoints.duplicate=100
            assert(not teams.apply('team-daily',db))
            db.maxPoints.duplicate=0
            db.species['ロックちょう']=nil
            assert(not teams.apply('team-daily',db))
            assert(not editor.action({},'buildApplyTeam','team-other',nil,team,db,{}))
            assert(#team==4)
        """)

    def test_team_ids_survive_catalog_loading_and_use_actual_rank_caps(self):
        self.vm.execute("""
            local caps={}
            package.loaded.roster={skillCaps=function() return caps,nil,{},{} end}
            StaticFindObject=function() end
            LoadAsset=function(path)
                local kind=path:find('DT_MonsterKind.',1,true)
                if not kind and not path:find('DT_MonsterSkill.',1,true) then return end
                return {IsValid=function() return true end,ForEachRow=function(_,visit)
                    if kind then
                        for _,sp in pairs(require('species_recipes').species) do
                            local id=aliases[sp[1]] or sp[1]
                            visit(id,{id=id,name_for_display=sp[1],rank=sp[3]})
                        end
                    else
                        for key in pairs(require('local_names').skills) do
                            local id=aliases[key] or key
                            caps[id]=200
                            visit(id,{id=id,name_for_display=key})
                        end
                    end
                end}
            end
            local live=require('catalog').load()
            local model=editor.model({},{monsters={}},live,{}, {})
            assert(#model.rows==22 and not model.teamWarning)
            local p={builds=teams.apply('team-break',live),buildMaxPlus=true}
            require('build_roster').setCaps(p,live)
            assert(p.buildCaps[1].cap==100 and p.buildCaps[2].cap==85)
            assert(teams.apply('team-daily',live)[1].skills[2]=='ＭＰアップ３')
            assert(teams.apply('team-fast',live)[3].species=='キラーマシン２')
        """)

    def test_donor_locations_follow_live_unlocks_and_dlc(self):
        self.vm.execute("""
            local donors=require('build_donors')
            local d={species={
                x={name='X',catalogId='竜王',rank='S',innate='T'},
                ['ボス_x']={name='X',rank='S',innate='T'},
                y={name='Y',catalogId='コロコロゴン',rank='G',innate='T'}}}
            local raw={registered={x=true,y=true},monsters={}}
            assert(#donors.sources(d,'T',raw,false)==0)
            local t=donors.sources(d,'T',raw,true)
            assert(#t==1 and t[1]=='x')
            raw.registered.x=nil
            assert(#donors.sources(d,'T',raw,true)==0)
            assert(#donors.sources(d,'覚醒術士',raw,true)==0)
        """)
