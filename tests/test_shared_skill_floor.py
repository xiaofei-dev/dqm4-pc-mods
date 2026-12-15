"""Linear upgrades share reserve copies. Native skill IDs stay distinct."""
from pathlib import Path
import tempfile
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class SharedSkillFloorTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.vm = LuaRuntime()
        self.vm.globals().root = Path(directory.name).as_posix()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            S,Q,B=require('synthesis_settings'),require('parent_policy'),require('batch')
            Search,J=require('pair_search'),require('resume_journal')
            store=S.open(root..'/settings')
            db={species={P={name='P',rank='F',innate='plain'},C={name='C',rank='S',innate='plain'}},
                skills={},maxPoints={},evolutions={m1='m2',m2='m3',m3='m4'},recipeGroups={}}
            function tree(id,name,cap)
                db.skills[id]={name=name,catalogId=name}
                db.maxPoints[id]=cap or 200
                return id
            end
            for i=1,4 do tree('m'..i,'MPアップ'..i,i==1 and 100 or 200) end
            for _,id in ipairs({'plain','extra','other'}) do tree(id,id) end
            tree('rare','覚醒術士')
            function rules(floor)
                local index=assert(require('upgrade_plan').new(db))
                return S.policy({minLevel=30,maxPlus=10,overrides={m4=floor,plain=0}},db,index),index
            end
            function mon(id,...)
                local m={id=id,kind='P',level=30,plus=0,protected=false,unspent=0,skills={}}
                for i,sk in ipairs({...}) do m.skills[i]={id=sk,points=0} end
                return m
            end
            function snapshot(...)
                return {monsters={...},registered={P=true},saveKey='fixture'}
            end
            function row(a,b,...)
                local r={a=a.id,b=b.id,species='C',skills={...},skillPoints={}}
                for i=1,#r.skills do r.skillPoints[i]=0 end
                return r
            end
        """)

    def test_all_linear_chains_and_rare_combinations_with_native_ids(self):
        self.vm.execute("""
            -- Catalogue names identify recommended floors. Different keys are
            -- intentional: the actual recipe graph uses the game's raw IDs.
            local function chain(key,...)
                local previous
                for i,name in ipairs({...}) do
                    local id=tree(key..i,name)
                    if previous then db.evolutions[previous]=id end
                    previous=id
                end
            end
            for i,stat in ipairs({'HP','攻撃力','守備力','すばやさ','かしこさ'}) do
                local k=stat..'アップ'
                chain('stat'..i,k..1,k..2,k..3,k..4)
            end
            for _,key in ipairs({'闇','氷結','光','火','風','電撃','爆発','地','水'}) do
                chain(key,key..'の心',key..'の極意')
            end
            chain('fire','火炎','獄炎')
            chain('ice','吹雪','氷獄')
            chain('breath','息吹','ブレスマスター')
            local choices={'fire2','ice2','breath2'}
            db.recipeGroups[tree('combo','グランドブレスSP')]={choices,choices}
            db.skills.rare,db.maxPoints.rare=nil,nil
            for i,name in ipairs({'スーパーガードＳＰ','ウルトラガードＳＰ','ミラクルガードＳＰ',
                'かけだし術士','ダークファイター','竜の片鱗','風の舞',
                '混沌術士','黒騎士','のぼり竜','光の踊り子','覚醒術士','剣聖','覇竜','天舞'}) do
                tree('r'..i,name)
            end
            for i,pair in ipairs({{4,5},{5,6},{6,7},{4,7},{8,9},{9,11},{8,10},{10,11}}) do
                db.recipeGroups['r'..(i+7)]={{'r'..pair[1]},{'r'..pair[2]}}
            end
            local p=rules()
            local families,skills=0,0
            for key,members in pairs(p.families) do
                families,skills=families+1,skills+#members
                assert(members[#members]==key and p.thresholds[key],key)
                for i,id in ipairs(members) do
                    assert(p.family[id]==key and (id==key or not p.thresholds[id]),id)
                    assert(db.evolutions[id]==members[i+1],id)
                end
            end
            assert(families==18 and skills==48)
            assert(p.thresholds.m4==8 and p.thresholds['水2']==4 and p.thresholds['地2']==4)
            assert(not p.family.combo)
            for i=1,15 do
                local id='r'..i
                assert(not p.family[id] and p.coopRare[id] and p.thresholds[id]==50,id)
            end
        """)

    def test_outdated_reserve_editor_cannot_replace_a_newer_setting(self):
        self.vm.execute("""
            local _,index=rules()
            local draft=assert(store:read())
            local line=S.policy(draft,db,index).families.m4
            assert(store:quota('m2',5))
            assert(not store:quota('m4',9,line,draft.generation))
            assert(not store:pauseQuotas(true,draft.generation))
            local latest=assert(store:read())
            assert(not latest.quotasPaused and latest.overrides.m2==5 and not latest.overrides.m4)
            assert(store:quota('m4',9,line,latest.generation))
            assert(S.policy(assert(store:read()),db,index).thresholds.m4==9)
        """)

    def test_legacy_overrides_group_edit_pause_and_reset_survive_reopening(self):
        self.vm.execute("""
            local _,index=rules()
            local function current()
                return S.policy(assert(S.open(root..'/settings'):read()),db,index)
            end
            assert(store:quota('rare',17))
            assert(store:quota('m1',0))
            assert(not current().thresholds.m4)
            assert(store:quota('m2',3))
            assert(store:quota('m3',6))
            local p=current()
            assert(p.thresholds.m4==6 and not p.thresholds.m2 and not p.thresholds.m3)
            assert(store:quota('m4',2,p.families.m4))
            assert(current().thresholds.m4==2)
            assert(store:pauseQuotas(true))
            p=current()
            assert(not next(p.thresholds) and p.configuredThresholds.m4==2)
            assert(store:pauseQuotas(false))
            assert(store:quota('m4',0,p.families.m4))
            assert(not current().thresholds.m4)
            assert(store:quota('m4',nil,p.families.m4))
            p=current()
            assert(p.thresholds.m4==8 and p.thresholds.rare==17)
            local saved=assert(store:read())
            for i=1,4 do assert(saved.overrides['m'..i]==nil) end
            assert(not store:quota('m4',100,p.families.m4))
            assert(not store:quota('m4',1,{'@settings.onlyTwoSkills','m4'}))
            assert(not store:quota('m2',1,p.families.m4))
            assert(store:read().generation==saved.generation)
        """)

    def test_forks_cycles_alternative_sources_and_ingredients_stay_independent(self):
        self.vm.execute("""
            for _,id in ipairs({'a','b','c','d','e','f','g','h','i','j'}) do tree(id,id) end
            db.evolutions={a='b',d='e',e='d',h='i'}
            db.recipeGroups={c={{'a'}},g={{'b','f'}},j={{'h'},{'f'}}}
            local p=rules()
            assert(not next(p.family))
        """)

    def test_real_slots_and_shared_surplus_are_debited_only_once(self):
        self.vm.execute("""
            local a,b=mon('a','m1','m2'),mon('b','m2','m3')
            local c,d=mon('c','m1'),mon('d','extra')
            local raw=snapshot(a,b,c,d)
            local p=rules(4)
            local stock=Q.stock(raw.monsters)
            assert(stock.m1==2 and stock.m2==2 and stock.m3==1 and not stock.m4)
            assert(Q.poolCount(stock,p,'m1')==5 and Q.poolCount(stock,p,'m4')==5)
            local quota=Q.budget(stock,p)
            assert(quota.m4==1 and not quota.m1 and not quota.m2)
            assert(not Q.replayBand(a,p,quota))
            local r=row(a,b,'m1','m2','m3')
            assert(Q.pair(a,b,p,quota) and Q.pair(a,b,p,quota,true,r.skills))
            assert(quota.m4==0)
            assert(not Q.pair(c,d,p,quota,false,{'extra'}))
            assert(not B.prepare({row(a,b,'m2','m3','plain')},raw,'room',p))
            assert(not B.prepare({r,row(c,d,'extra')},raw,'room',p))
            local strict=rules(5)
            assert(not B.prepare({r},raw,'room',strict))
            local job=assert(B.prepare({r,row(c,d,'m2','extra')},raw,'room',p))
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
        """)

    def test_first_x_can_spend_an_ordinary_pool_but_must_carry_rare_talents(self):
        self.vm.execute("""
            local p,index=rules(50)
            p.wantedSpecies,p.xGoals={'C'},{C=true}
            local a,b=mon('a','m1','m2'),mon('b','m3','rare')
            local raw=snapshot(a,b)
            local ordinary=row(a,b,'m2','m3','rare')
            assert(not B.prepare({ordinary},raw,'room',p))
            local failed=row(a,b,'m1','m2','m3')
            failed.wantedTarget,failed.wantedFinal='C',true
            assert(not B.prepare({failed},raw,'room',p))
            ordinary.wantedTarget,ordinary.wantedFinal='C',true
            local job=assert(B.prepare({ordinary},raw,'room',p))
            local spent=0
            for id,n in pairs(job.rows[1].xReserveLoss) do
                assert(p.family[id]=='m4',id)
                spent=spent+n
            end
            assert(spent==1 and B.confirm(job,raw,'room') and B.recheck(job,raw))
            -- The family is managed under m4, which was never in the roster.
            -- The review has to identify m1 as the actual lost talent.
            local search={db=db,index=index,raw=raw,byId={a=a,b=b},input={parentContext={policy=p}}}
            local review=assert(require('workshop_ui').batchConfirmation(search,job.rows))
            local loss=review.skillChanges.decreases[1]
            assert(loss.id=='m1' and loss.xReserveLoss and loss.stockAfter==0)
            assert(review.xReserveWarning:find(db.skills.m1.name,1,true))
            assert(not review.xReserveWarning:find(db.skills.m4.name,1,true))
            raw.registered.C=true
            assert(not B.recheck(job,raw) and not B.prepare({ordinary},raw,'room',p))
        """)

    def test_rare_floor_allows_only_surplus_even_on_a_first_x_route(self):
        self.vm.execute("""
            local p=rules(1)
            p.wantedSpecies,p.xGoals={'C'},{C=true}
            local a,b=mon('a','rare','m1'),mon('b','rare','m2')
            local raw=snapshot(a,b)
            local one,none=row(a,b,'rare','m2'),row(a,b,'m2')
            for _,r in ipairs({one,none}) do r.wantedTarget,r.wantedFinal='C',true end
            for i=3,52 do
                raw.monsters[i]=mon('spare'..i,'rare')
                if i>=49 then
                    assert((B.prepare({one},raw,'room',p)~=nil)==(i>=51))
                    assert((B.prepare({none},raw,'room',p)~=nil)==(i>=52))
                end
            end
        """)

    def test_repeat_scans_recheck_floor_and_protected_siblings_in_the_roster(self):
        self.vm.execute("""
            local raw=snapshot(mon('a','m1','rare'),mon('b','m2','extra'))
            local _,index=rules()
            local cache={}
            local function children() return {'C'} end
            local function native()
                return {slots=3,skills={{id='m1',points=0},{id='m2',points=0},
                    {id='rare',points=0},{id='extra',points=0},{id='plain',points=0}}}
            end
            local function run(n,hit,count)
                local p=rules(n)
                p.thresholds.extra=1
                local filter=assert(Search.prepare(raw,p))
                local s=assert(Search.begin(raw,db,index,children,native,nil,filter))
                s.preparePreview=require('selection_scope').new
                assert(Search.reuse(s,cache,'room')==hit)
                local done,rows
                repeat done,rows=Search.step(s,100,1); assert(done~=nil,rows) until done
                assert(#rows==count)
                if count>0 then
                    local ids={}
                    for _,id in ipairs(rows[1].skills) do ids[id]=true end
                    assert(ids.rare and ids.extra and ids.m2 and not ids.m1)
                end
            end
            run(1,false,1)
            run(1,true,1)
            run(2,false,0)
            local spare=mon('spare','m3')
            spare.favorite,spare.protected=true,true
            raw.monsters[3]=spare
            run(2,false,1)
            run(2,true,1)
            raw.monsters[3]=nil
            run(2,false,0)
        """)

    def test_f5_rechecks_current_minimum_without_counting_a_previous_birth(self):
        self.vm.execute("""
            local a,b=mon('a','m1'),mon('b','plain')
            local c,d=mon('c','m3'),mon('d','extra')
            local raw=snapshot(a,b,c,d)
            local remaining=row(c,d,'extra')
            local p=rules(1)
            local job=assert(B.prepare({row(a,b,'m2'),remaining},raw,'room',p))
            local j=J.open(root..'/journal')
            assert(j:begin(job,raw))
            local born=mon('born','m2')
            born.kind,born.level='C',1
            assert(j:event(1,'born',born.id,born))
            raw.monsters={c,d,born}
            local report=assert(J.open(root..'/journal'):inspect(raw,p))
            assert(report.completed==1 and #report.pairs==1)
            local cap=report.remainingOriginalStock
            assert(cap.m3==1 and not cap.m2 and Q.poolCount(cap,p,'m4')==1)
            assert(B.prepare({remaining},raw,'room',p))
            assert(not B.prepare({remaining},raw,'room',p,cap))
            assert(B.prepare({row(c,d,'m3','extra')},raw,'room',p,cap))
            assert(B.prepare({remaining},raw,'room',rules(0),cap))
        """)

    def test_two_equal_copies_require_a_real_upgrade_to_supply_two_distinct_slots(self):
        self.vm.execute("""
            local p,index=rules(2)
            local raw
            local function run(funded,offered)
                raw=snapshot(mon('a','m1','rare'),mon('b','m1','plain'))
                raw.monsters[1].skills[1].points=funded and 100 or 0
                local function native()
                    local skills={{id='m1',points=funded and 50 or 0},{id='rare',points=0},{id='plain',points=0}}
                    if offered then skills[#skills+1]={id='m2',points=0} end
                    return {slots=3,skills=skills}
                end
                local filter=assert(Search.prepare(raw,p))
                local s=assert(Search.begin(raw,db,index,function() return {'C'} end,native,nil,filter))
                local done,rows
                repeat done,rows=Search.step(s,100,1) until done~=false
                if done then return rows end
                return nil,rows
            end
            assert(#assert(run(false,false))==0)
            local rows,why=run(true,false)
            assert((not rows and why) or (rows and #rows==0))
            rows=assert(run(true,true))
            assert(#rows==1)
            local ids={}
            for _,id in ipairs(rows[1].skills) do ids[id]=true end
            assert(ids.rare and ids.m1 and ids.m2)
            assert(B.prepare(rows,raw,'room',p))
        """)

    def test_f6_f9_upgrade_preserves_pool_but_changes_individual_skill_counts(self):
        self.vm.execute("""
            local p,index=rules(1)
            local a,b=mon('a','m3','extra'),mon('b','rare')
            a.skills[1].points=200
            local raw=snapshot(a,b)
            local function children() return {'C'} end
            local function native()
                return {slots=3,skills={{id='m3',points=100},{id='m4',points=0},
                    {id='extra',points=0},{id='rare',points=0},{id='plain',points=0}}}
            end
            p.thresholds.extra=1
            for _,goal in ipairs({false,{target='m4',copies=1}}) do
                local filter=assert(Search.prepare(raw,p))
                local scan=assert(Search.begin(raw,db,index,children,native,nil,filter,goal))
                if goal then assert(scan.goal.before==0) end
                local done,rows
                repeat done,rows=Search.step(scan,100,1); assert(done~=nil,rows) until done
                assert(#rows==1)
                local subset=assert(Search.subset(scan,rows))
                assert(#subset==1)
                for _,result in ipairs({rows,subset}) do
                    local r=result[1]
                    local ids={}
                    for _,id in ipairs(r.skills) do ids[id]=true end
                    assert(ids.rare and ids.extra and ids.m4 and not ids.m3,table.concat(r.skills,','))
                    local changes=assert(require('workshop_ui').batchConfirmation(scan,result)).skillChanges
                    local drop,gain=changes.decreases[1],changes.increases[1]
                    assert(drop.id=='m3' and drop.stockBefore==1 and drop.stockAfter==0)
                    assert(gain.id=='m4' and gain.stockBefore==0 and gain.stockAfter==1)
                    local job=assert(B.prepare(result,raw,'room',filter.policy))
                    assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
                end
            end
        """)
