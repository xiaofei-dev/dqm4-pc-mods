"""A second copy of the goal species is material, not a reason to start over."""
import unittest

import test_monster_builds


class SeedCarrierReturn(unittest.TestCase):
    def test_returning_to_the_target_does_not_replace_the_other_branches_right_parent(self):
        test_monster_builds.MonsterBuildTests.setUp(self)
        self.vm.execute("""
            local kind,dragon='イエティ','竜神王'
            local b=goal(kind,'a')
            b.focus,b.size,b.secondary=3,'L',1
            local p={builds={b},buildMaxPlus=true,buildSeedMode='best',minLevel=60,maxPlus=99,
                reworkItems={{observed=true,nature=true,size=true}}}
            db.species[kind]={rank='F',name=kind,innate='a'}
            require('build_roster').setCaps(p,db)
            local band=require('build_seed_band')
            local raw={monsters={},registered={},nativeRoster=true,pairSession='qa',pedigree={}}
            assert(band.prepare({input={parentContext={policy=p}},raw=raw},math.huge))
            local ref=assert(band.reference(p,1))
            assert(ref.low==0 and ref.high==2)
            for _,s in ipairs(ref.steps) do
                db.species[s.kind]=db.species[s.kind] or {name=s.kind,rank='X',innate='plain'}
            end
            local route=require('build_seed_route')
            local body=mon('4002d',kind,'a','extra','other')
            body.level,body.plus,body.size,body.personality=100,5,'L','命知らず'
            body.parents={'モーモン','スノーム'}
            body.grandparents={'モーモン','ダークドレアム','スノーム','ダークドレアム'}
            body.baseStats={1404,349,610,403,559,271}
            local function donor(id)
                local m=mon(id,dragon,'plain','extra')
                m.level,m.size,m.personality=100,'L','積極的'
                m.parents,m.grandparents={},{}
                m.baseStats={987,350,359,439,396,296}
                return m
            end
            local x,y=donor('4002e'),donor('4002f')
            assert(route.progress(p,1,body)==14)
            for _,pool in ipairs({{body,x,y},{y,body,x}}) do
                raw.monsters=pool
                require('parent_policy').bindBuilds(p,pool,raw)
                local r=route.plan(p,1,db,pool,nil,body)
                assert(r.first==20 and r.picked[14].id==body.id)
                assert(r.picked[17].id~=r.picked[19].id and r.used[x.id] and r.used[y.id])
                assert(not r.transfer and not r.allows(body,'R'))
            end
            -- An untrained founder still needs the original handoff.
            body.parents,body.grandparents={},{}
            assert(route.plan(p,1,db,{body},nil,body).transfer)
        """)


class SeedBranchOwnership(unittest.TestCase):
    def setUp(self):
        test_monster_builds.MonsterBuildTests.setUp(self)
        self.vm.execute("""
            policy=require("parent_policy")
            seeds=require("build_seed_steps")
            route=require("build_seed_route")
            stage=require("build_seed_step")
            band=require("build_seed_band")
            shell,snow,mud,king,dragon,angel="スライムつむり","ゆきのじょおう","ムドー",
                "ナイトキング","竜神王","堕天使エルギオス"
            for _,k in ipairs({shell,snow,mud,king,dragon,angel}) do
                db.species[k]={name=k,rank="G",innate="a"}
            end
            -- Reproduce the failing 31-step tree independently of which
            -- tree the current solver would generate for this profile.
            local tree={rank=1,primary=10,cap=3,low=10,high=11,steps={}}
            local function add(kind,l,r)
                local n=#tree.steps+1
                tree.steps[n]={kind=kind,left=l,right=r,leftSize="L",rightSize="L",
                    size=n==31 and "S" or "L",nature=(n==15 or n==30) and "負けず嫌い" or "頑張り屋"}
                return n
            end
            local function branch(x,y)
                local function base(k) return add(k,add(k,k,snow),add(snow,snow,snow)) end
                return add(x,base(x),base(y))
            end
            local left=add(shell,branch(shell,mud),branch(king,dragon))
            local right=add(angel,branch(angel,king),branch(dragon,shell))
            add(shell,left,right)
            key=shell.."/S/1/0"
            local lo,hi=require("build_seed_replay").range(key,tree)
            assert(lo==10 and hi==11)
            band.reference=function(p,i)
                if p.buildSeedMode=="best" and p.builds[i] then return tree,key end
            end
            b=goal(shell,"a")
            b.focus,b.size=1,"S"
            p={builds={b},buildMaxPlus=true,buildSeedMode="best",minLevel=60,maxPlus=99,
                buildCaps={{key=shell,rank=1,cap=3}},reworkItems={{observed=true,nature=true,size=true}}}
            -- The trained left child already satisfies the pedigree but
            -- still needs its last cross. The right child shares its innate.
            body=mon("ff",shell,"a","b","c")
            body.level,body.plus,body.size,body.personality=100,3,"L","負けず嫌い"
            body.parents,body.grandparents={king,shell},{king,dragon,mud,shell}
            body.baseStats={1763,595,296,837,288,416}
            spare=mon("01",shell,"a","extra")
            spare.level,spare.size,spare.personality=100,"L","積極的"
            spare.parents,spare.grandparents={},{}
            spare.baseStats={742,411,158,425,208,267}
            raw={registered={},pedigree={}}
            function bind(...)
                raw.monsters={...}
                policy.bindBuilds(p,raw.monsters,raw)
                return seeds.task(p,1,db,raw,false,raw.monsters)
            end
        """)

    def test_rescan_and_reordering_keep_the_complete_spine(self):
        self.vm.execute("""
            assert(require("build_peak").check(p,1,body).met)
            assert(route.progress(p,1,body)==15)
            for _,pair in ipairs({{body,spare},{spare,body},{body,spare}}) do
                local task,held=bind(table.unpack(pair))
                assert(held[body.id] and p.seedCarriers[body.id]==1 and not p.buildLocks[body.id])
                local plan=route.plan(p,1,db,raw.monsters,nil,body)
                assert(plan.picked[15].id==body.id and plan.first>15)
                assert(not plan.picked[28] or plan.picked[28].id==spare.id)
                assert(task and task.seedInput~=shell)
            end
            bind(spare)
            assert(not p.seedCarriers and p.buildAnchors[spare.id]==1)
        """)

    def test_donor_only_and_other_slot_cannot_spend_the_carrier(self):
        self.vm.execute("""
            bind(spare,body)
            local mate=mon("02",dragon,"other","extra")
            local row={a=body.id,b=mate.id,buildSlot=1,buildTarget=shell,
                species=dragon,seedStep=29,buildRequired={},buildFinal=false}
            assert(not stage.validate(p,row,body,mate))
            row.a=spare.id
            assert(stage.validate(p,row,spare,mate))
            p.builds[2],p.buildCaps[2]=b,p.buildCaps[1]
            local plan=route.plan(p,2,db,{body,spare},nil,spare)
            assert(not plan.used[body.id])
            for _,v in ipairs(plan.candidates) do assert(v.id~=body.id) end
            row.a,row.buildSlot=body.id,2
            assert(not stage.validate(p,row,body,mate))
        """)

    def test_young_carrier_keeps_its_training_task_and_ordinary_level_limit(self):
        self.vm.execute("""
            body.baseStats={998,260,231,341,131,197}
            for _,level in ipairs({1,10,99}) do
                body.level=level
                local task,held=bind(spare,body)
                assert(task.seedTrainingStep==15 and task.mode=="training" and task.uid==body.id)
                assert(task.threshold==100 and task.seedSize=="L" and held[body.id])
                assert(task.seedNature==body.personality and task.reason=="ID "..body.id)
                assert(task.action==("Now Lv.%d → Goal Lv.100"):format(level))
                assert(not task.seedInput and p.minLevel==60)
                if level<p.minLevel then assert(not policy.eligible(body,p)) end
            end
        """)

    def test_cold_solver_rebuilds_the_parent_pool_before_the_first_query(self):
        self.vm.execute("""
            -- Cold startup binds the spare before a custom route exists.
            -- The first F6 must match the warm F6, including the F9 pair.
            local warm,recipe,ready=band.reference,band.reference(p,1),false
            require("seed_route_data")[key]=nil
            require("seed_band_data")[key]=nil
            band.reference=function(...) if ready then return warm(...) end end
            require("build_seed_custom").solve=function()
                ready=true
                return recipe
            end
            local x,y=mon("1f",angel,"plain","other"),mon("22",dragon,"b","other")
            x.level,x.plus,x.size,x.personality=100,85,"L","頑張り屋"
            x.parents,x.grandparents={angel,king},{angel,angel,king,snow}
            x.baseStats={1824,360,654,510,258,675}
            y.level,y.plus,y.size,y.personality=100,85,"L","頑張り屋"
            y.parents,y.grandparents={dragon,snow},{dragon,snow,snow,snow}
            y.baseStats={1883,265,599,599,322,399}
            db.species[dragon].rank,db.species[angel].rank="X","S"
            local blocked,team=mon("03",dragon,"other","plain"),mon("04",snow,"other","plain")
            team.party,team.level,blocked.level=true,100,100
            p.blockedParents,p.thresholds={["03"]=true},{a=1}
            raw={monsters={spare,body,x,y,blocked,team},nativeRoster=true,pairSession="cold",
                saveKey="s",registered={},pedigree={}}
            for _,m in ipairs(raw.monsters) do m.pairIdentity=m.id.."-1" end
            local function query(a,b)
                assert(ready and a~="03" and b~="03" and a~="04" and b~="04")
                return {lookup[a].kind,lookup[b].kind}
            end
            for pass=1,2 do
                local f=assert(Search.prepare(raw,p))
                f.blocked,lookup=p.blockedParents,f.byId
                local s=assert(Search.begin(raw,db,index,query,native,nil,f))
                s.policy,s.preparePreview=f.policy,require("selection_scope").new
                s.filterCounts=policy.explain(raw.monsters,s.policy,f.blocked)
                assert(not Search.reuse(s,{},"room"))
                if pass==1 then
                    assert(not ready and #f.eligible==3 and f.policy.buildAnchors[spare.id]==1)
                end
                local done,rows
                repeat done,rows=Search.step(s,20000,.02);assert(done~=nil,rows) until done
                assert(#f.eligible==4 and s.policy==f.policy and s.eligible==f.eligible)
                assert(f.policy.seedCarriers[body.id]==1 and f.stock.a==2 and f.quota.a==1)
                assert(f.policy.materialClaims==s.claims and not s.edgeWork and not s.savePreview)
                local selected=assert(Search.subset(s,rows))
                assert(#selected==1 and selected[1].seedStep==30)
                assert(selected[1].a==x.id and selected[1].b==y.id)
                local job=assert(B.prepare(selected,raw,"room",f.policy,f.stock))
                assert(B.confirm(job,raw,"room") and B.recheck(job,raw))
            end
        """)

    def test_ineligible_or_missing_evidence_never_creates_a_hold(self):
        self.vm.execute("""
            for _,key in ipairs({"completed","completionUnverified","favorite","party","reserve"}) do
                body[key]=true
                bind(body,spare)
                assert(not p.seedCarriers)
                body[key]=nil
            end
            body.baseStats=nil
            bind(body,spare)
            assert(not p.seedCarriers)
        """)
