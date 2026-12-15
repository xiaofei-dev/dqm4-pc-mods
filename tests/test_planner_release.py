"""Release regressions for ordered objectives, hard protections and goal quantities."""
import unittest
from tempfile import TemporaryDirectory

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS

def monster(i, skills=None, **kwargs):
    return dict(id=i, species=f"parent-{i}", name="Same nickname", level=10,plus=0,
                skills=skills if skills is not None else ["walk", "heal"],
                protected=False) | kwargs


def child(species, rank=4, slots=1, skills=None):
    options = skills if skills is not None else [("walk", False)]
    return dict(species=species, name=f"Child {species}", rank=rank, slots=slots,
                skills=[dict(id=key, upgradeable=upgrade) for key, upgrade in options])


def pair(a, b, *children):
    return dict(a=a, b=b, children=list(children or [child("child")]))


def snapshot(roster, pairs, owned=()):
    return dict(roster=roster, pairs=pairs, ownedSpecies={i: True for i in owned})


class PlannerReleaseTests(unittest.TestCase):
    def setUp(self):
        self.vm=LuaRuntime(unpack_returned_tuples=True)
        self.vm.globals().scripts=SYNTH_SCRIPTS.as_posix()
        self.vm.execute("package.path=scripts..'/?.lua;'..package.path")
        self.planner=self.vm.eval("(require('planner'))")

    def plan(self,data):
        rows=self.planner.plan(self.vm.table_from(data,recursive=True))
        return [rows[i] for i in range(1,len(rows)+1)]

    def test_variety_first_can_use_fewer_parents_to_produce_distinct_registered_species(self):
        order=["diversity","rank","discovery","talents"]
        for n in (6,10,32):
            ranch=[monster(i) for i in range(1,n+1)]
            # The only perfect matching uses all odd-numbered edges and repeats A.
            edges=[pair(i,i+1,child("A",1)) for i in range(1,n,2)]
            edges+= [pair(2,3,child("B",8)),pair(4,5,child("C",8))]
            edges+= [pair(i,i+1,child("A",1)) for i in range(6,n,2)]
            data=snapshot(ranch,edges,["A","B","C"]) | {"priorities":order}
            rows=self.plan(data)
            self.assertTrue({"B","C"}.issubset({r["species"] for r in rows}))
            self.assertEqual(len(rows),n//2-1)
            # A concrete skill target can require every available copy.
            target=self.plan(data | {"prioritizeCopies":True})
            self.assertEqual(len(target),n//2)
            self.assertEqual({r["species"] for r in target},{"A"})

    def test_rank_first_compares_highest_rank_before_number_of_low_ranks(self):
        for n in (4,12,30):
            ranch=[monster(i) for i in range(1,n+1)]
            edges=[pair(i,i+1,child("low",1)) for i in range(1,n)]
            edges[1]=pair(2,3,child("high",9))
            data=snapshot(ranch,edges,["high","low"]) | {"priorities":["rank","talents","diversity","discovery"]}
            rows=self.plan(data)
            self.assertEqual(sum(r["species"]=="high" for r in rows),1)
            self.assertEqual(len(rows),n//2-1)

    def test_two_copy_goal_does_not_inherit_the_uncapped_perfect_matchings_rank_tradeoff(self):
        for n in (10,32):
            ranch=[monster(i) for i in range(1,n+1)]
            edges=[pair(i,i+1,child("low",1)) for i in range(1,n)]
            edges[1]=pair(2,3,child("high",9))
            data=snapshot(ranch,edges,["high","low"]) | {
                "priorities":["rank","diversity","talents","discovery"],"prioritizeCopies":True}
            two=self.plan(data | {"maxPairs":2})
            self.assertEqual(len(two),2)
            self.assertEqual({r["species"] for r in two},{"high","low"})
            all_rows=self.plan(data | {"maxPairs":n//2})
            self.assertEqual(len(all_rows),n//2)
            self.assertEqual({r["species"] for r in all_rows},{"low"})

    def test_last_copy_protection_is_independent_of_all_24_priority_orders(self):
        from itertools import permutations
        ranch=[monster(1,["Master"]),monster(2,["common"])]
        edges=[pair(1,2,child("discovery",9,skills=[("common",False)]))]
        data=snapshot(ranch,edges) | {"terminal":{"Master":True}}
        for order in permutations(["discovery","diversity","talents","rank"]):
            self.assertEqual(self.plan(data | {"priorities":list(order)}),[])
            spare=data | {"roster":ranch+[monster(3,["Master"],protected=True)],"priorities":list(order)}
            self.assertEqual([r["species"] for r in self.plan(spare)],["discovery"])

    def test_distinct_teams_and_tier_overrides_share_one_editor_in_each_locale(self):
        self.vm.execute("""
            local settings=require('synthesis_settings')
            local view=require('reserve_view')
            local locale=require('synth_locale')
            local all={en=require('local_names_en'),['zh-Hans']=require('local_names')}
            for lang,entry in pairs(require('local_names_world')) do all[lang]=entry end
            for lang,entry in pairs(all) do
                locale.set(lang)
                local items,db,index={},{skills={}},{recipes={nextSkills={},special={}},evolved={}}
                for i=1,4 do
                    local id='MPアップ'..i
                    local name=entry.skills[id]
                    db.skills[id]={name=name}
                    items[i]={id=id,name=name}
                    if i>1 then index.evolved[id]=true end
                    if i<4 then index.recipes.nextSkills[id]={'MPアップ'..(i+1)} end
                end
                local p=settings.policy({overrides={}},db,index)
                assert(not p.thresholds['MPアップ1'] and not p.thresholds['MPアップ2'])
                assert(not p.thresholds['MPアップ3'] and p.thresholds['MPアップ4']==8)
                local config={overrides={['MPアップ3']=0,['MPアップ4']=7}}
                p=settings.policy(config,db,index)
                assert(not p.thresholds['MPアップ3'] and p.thresholds['MPアップ4']==7)
                local model=view.list(items,{monsters={{skills={'MPアップ1','MPアップ3'}},{skills={'MPアップ2'}}}},p,index)
                local row=model.rows[1]
                assert(#model.rows==1 and row.id=='MPアップ4' and row.quota==7)
                assert(#row.detailActions==1 and row.detailActions[1].id=='editQuota')
                assert(row.held==3 and row.stageHeld==0 and not row.facets.missing and row.cells[1].text=='3')
                assert(#row.memberIds==4 and row.sections[2].text:find(items[1].name,1,true))
                assert(row.sections[#row.sections].text:find(locale.t('共斗','Co-op')..' ×4',1,true))
                config.quotasPaused=true
                p=settings.policy(config,db,index)
                assert(next(p.thresholds)==nil and p.configuredThresholds['MPアップ4']==7)
                assert(p.suggested['MPアップ3']==8 and p.suggested['MPアップ4']==8)
            end
        """)

    def test_advanced_and_unique_talent_defaults_preserve_native_ids(self):
        self.vm.execute("""
            local settings=require('synthesis_settings')
            local db={skills={},species={},maxPoints={},recipeGroups={fusion={{'a'},{'b'}}},
                evolutions={base='advanced',advanced='top',fusion='fusion2'}}
            for _,id in ipairs({'a','b','base','advanced','top','fusion','fusion2','unique','duplicate',
                'encounter','呪文','MPアップ１','かしこさアップ２','かしこさアップ３','かしこさアップ４'}) do
                db.skills[id]={name=id}
                db.maxPoints[id]=200
            end
            db.species={a={innate='unique'},b={innate='duplicate'},c={innate='duplicate'},
                alt={innate='unique',catalogId='a'},['共闘ボス_X']={innate='encounter'},
                ['ボス_Y']={innate='unique'},low={innate='MPアップ１'},low2={innate='かしこさアップ２'}}
            local index=assert(require('upgrade_plan').new(db))
            local p=settings.policy({overrides={}},db,index)
            local limits=p.thresholds
            assert(limits.unique==2 and not limits.encounter and limits.duplicate==1)
            assert(not limits.advanced and limits.top==2 and not limits.fusion and limits.fusion2==2)
            assert(p.family.advanced=='top' and p.family.fusion=='fusion2')
            assert(not limits.base and limits.a==1 and limits.b==1 and not limits['呪文'])
            assert(not limits['MPアップ１'] and not limits['かしこさアップ２'])
            assert(limits['かしこさアップ３']==8 and limits['かしこさアップ４']==14)
            local edited=settings.policy({overrides={advanced=0,unique=5}},db,index)
            assert(not edited.thresholds.advanced and not edited.thresholds.top and edited.thresholds.unique==5)
        """)

    def test_endgame_team_totals_cover_main_bench_ranked_and_both_coop_teams(self):
        self.vm.execute("""
            local db={skills={}}
            for id,name in pairs(require('local_names').skills) do db.skills[id]={name=name} end
            local p=require('synthesis_settings').policy({overrides={}},db,{})
            local need=p.thresholds
            local totals={pve=0,pvp=0,coop=0}
            for id,detail in pairs(p.reserveDetails) do
                local players=0
                for mode,n in pairs(detail.team or {}) do
                    totals[mode]=totals[mode]+n
                    players=players+n
                end
                if detail.coopRare then assert(need[id]==50,id)
                elseif players>0 then assert(need[id]==math.max(4,players*2),id) end
            end
            -- Variant slots count once per talent at their peak, even when
            -- the same supports swap talents between fast and long battles.
            assert(totals.pve==51 and totals.pvp==33 and totals.coop==33)
            local info=p.reserveDetails
            assert(info['インテリ'].team.pve==4 and info['インテリ'].team.coop==2)
            assert(info['ソーサラー'].team.coop==2 and info['わたぼう'].team.coop==3)
            assert(info['聖鳥テペル'].team.pvp==3 and info['凶座長グルゴーマ'].team.pvp==3)
            for _,id in ipairs({'MPアップ3','MPアップ4'}) do
                assert(info[id].team.coop==4 and need[id]==8)
            end
            assert(need['攻撃力アップ4']==20 and need['攻撃力アップ3']==20)
            assert(need['超回復SP']==10 and need['デスタムーア']==4 and need['すばやさアップ4']==10)
            assert(need['覚醒術士']==50 and need['禁術']==4 and need['インテリ']==12)
            assert(need['聖鳥エルロ']==4 and need['キラーマジンガ']==4 and need['戦鬼']==10)
            assert(need['ジェネラル']==4 and need['てんのめぐみ']==4 and need['守護神']==6)
            assert(need['かしこさアップ3']==8 and need['かしこさアップ4']==14)
            assert(need['爆風ガードSP']==4 and need['けんごうSP']==4 and need['わたぼう']==6)
            assert(need['封じガード']==4 and need['MP吸収ガード']==4 and need['マッドキラー']==4)
            assert(not p.reserveDetails['爆風ガードSP'].coopRare)
            assert(need['おじゃま虫']==2 and need['すばやさアップ3']==4)
            assert(need['守備力アップ3']==4 and need['守備力アップ4']==4)
            for _,stat in ipairs({'HP','MP','攻撃力','守備力','かしこさ','すばやさ'}) do
                assert(not need[stat..'アップ1'] and not need[stat..'アップ2'])
                assert(need[stat..'アップ3']>=2 and need[stat..'アップ4']>=2)
            end
        """)

    def test_coop_egg_talents_and_every_evolution_keep_native_overrides_across_languages(self):
        temp=TemporaryDirectory(); self.addCleanup(temp.cleanup)
        self.vm.globals().path=temp.name+"/settings"
        self.vm.execute("""
            local settings=require('synthesis_settings')
            local store=settings.open(path)
            -- Catalog 302-316: three rare wards, four egg talents and two fusion tiers.
            local ids={
                'スーパーガードSP','ウルトラガードSP','ミラクルガードSP',
                'かけだし術士','ダークファイター','竜の片鱗','風の舞',
                '混沌術士','黒騎士','のぼり竜','光の踊り子','覚醒術士','剣聖','覇竜','天舞',
            }
            local all={en=require('local_names_en'),['zh-Hans']=require('local_names')}
            for lang,entry in pairs(require('local_names_world')) do all[lang]=entry end
            local function native(i) return 'native-'..(301+i) end
            for i in ipairs(ids) do assert(store:quota(native(i),0)) end
            assert(store:pauseQuotas(true))
            local count=0
            for lang,entry in pairs(all) do
                count=count+1
                require('synth_locale').set(lang)
                local db={skills={}}
                for i,id in ipairs(ids) do db.skills[native(i)]={name=assert(entry.skills[id])} end
                -- No recipe graph or unique owner should be needed to recognize these.
                local baseline=settings.policy({overrides={}},db,{})
                local saved=assert(settings.open(path):read())
                assert(saved.quotasPaused)
                local paused=settings.policy(saved,db,{})
                assert(not next(paused.thresholds))
                saved.quotasPaused=false
                local active=settings.policy(saved,db,{})
                for i,id in ipairs(ids) do
                    local key=native(i)
                    local expected=baseline.thresholds[key]
                    assert(expected==50,lang..' '..id)
                    assert(baseline.reserveDetails[key].coopRare,lang..' '..id)
                    assert(baseline.coopRare[key] and not baseline.coopRare[id])
                    assert(paused.coopRare[key] and active.coopRare[key])
                    assert(not baseline.thresholds[id] and saved.overrides[key]==0)
                    assert(paused.suggested[key]==expected and not paused.configuredThresholds[key])
                    assert(not active.thresholds[key] and active.suggested[key]==expected)
                end
            end
            assert(count==9)
            assert(store:quota(native(4),nil))
            assert(store:quota(native(15),1))
            local db={skills={[native(4)]={catalogId=ids[4]},[native(15)]={catalogId=ids[15]}}}
            local paused=settings.policy(assert(settings.open(path):read()),db,{})
            assert(not next(paused.thresholds))
            assert(paused.configuredThresholds[native(4)]==50 and paused.configuredThresholds[native(15)]==1)
            assert(store:pauseQuotas(false))
            local resumed=settings.policy(assert(settings.open(path):read()),db,{})
            assert(resumed.thresholds[native(4)]==50 and resumed.thresholds[native(15)]==1)
        """)

    def test_rare_reserve_classification_is_independent_of_saved_amount(self):
        temp=TemporaryDirectory(); self.addCleanup(temp.cleanup)
        self.vm.globals().path=temp.name+"/settings"
        self.vm.execute("""
            local settings=require('synthesis_settings')
            local db={skills={rare={catalogId='ウルトラガードＳＰ'},normal={catalogId='爆風ガードSP'}}}
            local store=settings.open(path)
            local function read()
                return settings.policy(assert(settings.open(path):read()),db,{})
            end
            local p=read()
            assert(p.thresholds.rare==50 and p.thresholds.normal==4)
            assert(store:quota('rare',6) and store:quota('normal',99))
            assert(not store:quota('rare',100))
            p=read()
            assert(p.thresholds.rare==6 and p.suggested.rare==50 and p.thresholds.normal==99)
            assert(p.coopRare.rare==true and not p.coopRare.normal)
            assert(store:pauseQuotas(true))
            p=read()
            assert(not next(p.thresholds) and p.configuredThresholds.rare==6 and p.configuredThresholds.normal==99)
            assert(p.coopRare.rare==true and not p.coopRare.normal)
            assert(store:quota('rare',nil) and store:pauseQuotas(false))
            p=read()
            assert(p.thresholds.rare==50 and p.thresholds.normal==99)
            assert(p.coopRare.rare==true and not p.coopRare.normal)
        """)

    def test_default_reserves_and_override_ids_match_for_all_318_talents_in_nine_languages(self):
        vm=self.vm
        temp=TemporaryDirectory(); self.addCleanup(temp.cleanup)
        vm.globals().path=temp.name+"/settings"
        vm.execute("""
            local profiles=require('synthesis_settings')
            local guide=require('endgame_skills')
            local all={en=require('local_names_en'),['zh-Hans']=require('local_names')}
            for lang,entry in pairs(require('local_names_world')) do all[lang]=entry end
            local base=all['zh-Hans'].skills
            local source='MPアップ4'
            local languages=0
            for lang,entry in pairs(all) do
                languages=languages+1
                require('synth_locale').set(lang)
                local copy=assert(profiles.open(path):read())
                copy.overrides[source]=0
                local order={'rank','discovery','enhancement','talents','diversity'}
                copy.priorities=order
                local db={skills={}}
                local policySkills,aliasSkills=0,0
                for id,label in pairs(entry.skills) do
                    db.skills[id]={name=label}
                    aliasSkills=aliasSkills+1
                    local normal=guide.recommended(id,base[id])
                    -- Native localization sometimes leaves only an opaque
                    -- internal ID alongside the verified display name.
                    assert(guide.recommended('internal-talent',label)==normal,lang..' '..id)
                    if normal then policySkills=policySkills+1 end
                end
                assert(aliasSkills==318 and policySkills==68 and guide.recommended(source,base[source])==8)
                -- A native translation with a custom label can retain its
                -- already-verified catalog identity without renaming the ID.
                db.skills.opaque={name="Uncatalogued custom label",catalogId=source}
                assert(guide.recommended('opaque','none',source)==8)
                local chosen=profiles.policy(copy,db,{})
                local rareCount=0
                for id,flag in pairs(chosen.coopRare) do
                    assert(flag==true and chosen.reserveDetails[id].coopRare and chosen.thresholds[id]==50)
                    rareCount=rareCount+1
                end
                assert(rareCount==15,lang)
                local basic={}
                for _,stat in ipairs({'HP','MP','攻撃力','守備力','すばやさ','かしこさ'}) do
                    for t=1,2 do basic[stat..'アップ'..t]=true end
                end
                local count,defaults=0,0
                for id in pairs(base) do
                    local expected=guide.recommended(id,base[id]) or (not basic[id] and 1 or nil)
                    assert(chosen.suggested[id]==expected,lang..' '..id)
                    if expected then defaults=defaults+1 end
                    if id==source then expected=nil end
                    assert(chosen.thresholds[id]==expected,lang..' '..id)
                    if chosen.thresholds[id] then count=count+1 end
                end
                assert(chosen.thresholds.opaque==8 and defaults==306 and count==305 and table.concat(chosen.priorities,'/')==table.concat(order,'/'))
            end
            assert(languages==9)
        """)

    def test_last_copy_is_a_reserve_not_an_endgame_target_and_manual_zero_wins(self):
        self.vm.execute("""
            local db={species={},skills={},maxPoints={},evolutions={},recipeGroups={}}
            local settings=require('synthesis_settings')
            local ids={'暴君','武芸百般','alias','localized'}
            for _,id in ipairs(ids) do
                db.skills[id]={name=id}
                db.maxPoints[id]=200
            end
            db.skills.alias.catalogId='暴君'
            db.skills.localized.name='精通武艺'
            for i=1,4 do db.species[i]={innate=ids[1+i%2]} end
            local index=assert(require('upgrade_plan').new(db))
            local p=settings.policy({overrides={}},db,index)
            for _,id in ipairs(ids) do
                assert(p.thresholds[id]==1 and p.reserveDetails[id].fallback)
                assert(not index.battleReady[id] and not index.terminal[id])
            end
            p=settings.policy({overrides={['暴君']=0,['武芸百般']=5}},db,index)
            assert(not p.thresholds['暴君'] and p.thresholds['武芸百般']==5)
            assert(p.suggested['暴君']==1 and p.suggested['武芸百般']==1)
            local paused=settings.policy({overrides={},quotasPaused=true},db,index)
            assert(not next(paused.thresholds) and paused.configuredThresholds['暴君']==1)
        """)

    def test_last_copy_cannot_be_lost_across_pairs_or_on_resume(self):
        self.vm.execute("""
            local db={skills={['暴君']={},['武芸百般']={}}}
            local p=require('synthesis_settings').policy({overrides={}},db,{})
            local batch=require('batch')
            local function carrier(id,tree)
                return {id=id,kind='parent',level=55,plus=0,unspent=0,protected=false,
                    skills={{id=tree,points=0}}}
            end
            local raw={registered={},monsters={
                carrier('a','武芸百般'),carrier('b','HPアップ１'),
                carrier('c','武芸百般'),carrier('d','MPアップ１'),
                carrier('e','暴君'),carrier('f','電撃ガード')}}
            local function result(a,b,...)
                local skills,pts={...},{}
                for i in ipairs(skills) do pts[i]=0 end
                return {a=a,b=b,species='child',skills=skills,skillPoints=pts}
            end
            local first=result('a','b','HPアップ１')
            local second=result('c','d','MPアップ１')
            local last=result('e','f','電撃ガード')
            assert(batch.prepare({first},raw,'r',p) and batch.prepare({second},raw,'r',p))
            assert(not batch.prepare({first,second},raw,'r',p))
            assert(not batch.prepare({second,first},raw,'r',p))
            assert(not batch.prepare({last},raw,'r',p))
            assert(not batch.prepare({second},raw,'r',p,{['武芸百般']=1}))
            local both=result('c','e','武芸百般','暴君')
            assert(batch.prepare({first,both},raw,'r',p))
        """)
