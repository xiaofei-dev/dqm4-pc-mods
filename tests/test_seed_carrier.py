"""A failed trial of the skill carrier alone must not cause repeated scouting."""
import unittest

import test_monster_builds


class SeedCarrier(unittest.TestCase):
    def setUp(self):
        test_monster_builds.MonsterBuildTests.setUp(self)
        self.vm.execute("""
            replay=require('build_seed_replay')
            steps=require('build_seed_steps')
            target,mate='タイムマスター','アイアンタートル'
            db.species[target]={name='Time',rank='C',innate='c'}
            db.species[mate]={name='Turtle',rank='F',innate='plain'}
            function trained(id,kind,size,nature,...)
                local m=mon(id,kind,...)
                m.pairIdentity='pair'..id
                m.level,m.plus,m.size,m.personality=100,0,size,nature
                m.parents,m.grandparents={},{}
                local x=assert(replay.founder(kind,size,nature))
                m.baseStats={}
                for j=1,6 do m.baseStats[j]=math.min(x.caps[j],x.low[j]+30) end
                return m
            end
            body=trained('001',target,'S','普通','a','b','c')
            assert(table.concat(body.baseStats,',')=='632,392,258,225,297,487')
            spare=trained('002',target,'L','積極的','a','extra')
            weak=trained('003',mate,'L','積極的','other','extra')
            strong=trained('004',mate,'L','頑張り屋','other','extra')
            b=goal(target,'a','b','c')
            b.focus,b.secondary,b.size=2,5,'S'
            p={buildMaxPlus=true,buildSeedMode='best',builds={b},minLevel=60,maxPlus=99,
               buildCaps={{key=target,rank=5,cap=35}},reworkItems={{observed=true,nature=true,size=true}}}
            function snapshot(...)
                raw={nativeRoster=true,pairSession='live',saveKey='replay',registered={},monsters={body,...}}
                local ctx=assert(Search.prepare(raw,p))
                assert(ctx.policy.buildBodies[1]==body)
                return ctx
            end
            function ask(...)
                local ctx=snapshot(...)
                return steps.task(ctx.policy,1,db,raw,false,raw.monsters)
            end
        """)

    def test_missing_partner_not_another_copy_of_the_pinned_carrier(self):
        self.vm.execute("""
            local task,held=ask()
            assert(task.seedInput==mate and held[body.id])
            task,held=ask(spare)
            assert(task.seedInput==mate and held[body.id] and not held[spare.id])
            local young=trained('005',mate,'L','積極的','other','extra')
            young.level=20
            task=ask(spare,young)
            assert(task.uid==young.id and task.threshold==100 and not task.seedInput)
            task=ask(spare,weak)
            assert(task.seedInput~=target)
        """)

    def test_plus_100_exception_reprices_only_the_owning_anchor(self):
        self.vm.execute("""
            target,mate='しんりゅう','スライムつむり'
            db.species[target]={name='Shen',rank='X',innate='c'}
            db.species[mate]={name='Snail',rank='F',innate='plain'}
            db.species['しにがみきぞく']={name='Rider'}
            body=trained('001',target,'S','普通','a','b','c')
            local donor=trained('002',mate,'L','積極的','other','extra')
            local other=trained('003',target,'L','積極的','a','extra')
            body.plus,donor.plus,other.plus=100,100,100
            b=goal(target,'a','b','c')
            b.focus,b.secondary,b.size=1,5,'S'
            p.builds,p.buildCaps={b},{{key=target,rank=9,cap=100}}
            local policy=snapshot(other,donor).policy
            local guard=require('parent_policy')
            assert(guard.effectiveMax(policy)==99 and guard.anchorEligible(body,policy))
            assert(not guard.anchorEligible(other,policy) and not guard.anchorEligible(donor,policy))
            -- A measured X carrier can start at step four. Excluding it
            -- here used to request another copy of its locked species.
            local route=require('build_seed_route').plan(policy,1,db,raw.monsters,nil,body)
            assert(#route.candidates==1 and route.candidates[1].id==body.id and route.first==4)
            local task,held=steps.task(policy,1,db,raw,false,raw.monsters)
            assert(task.seedInput==mate and held[body.id] and not held[donor.id] and not held[other.id])
            donor.plus=0
            task,held=ask(other,donor)
            assert(task.nextPair and not task.seedInput and held[body.id] and held[donor.id] and not held[other.id])
        """)

    def test_joint_replay_selects_the_actual_compatible_partner_in_preview(self):
        self.vm.execute("""
            local ctx=snapshot(weak,strong)
            local profile,key=require('build_seed_band').reference(ctx.policy,1)
            local route=require('build_seed_route').plan(ctx.policy,1,db,raw.monsters,nil,body)
            local x,y,z=table.unpack(route.candidates)
            assert(route.first==1 and x.id==body.id and y.id==weak.id and z.id==strong.id)
            local trial={['1L']=x}
            local function price(donor)
                trial['1R']=donor
                return select(2,replay.range(key,profile,trial,route.cache))
            end
            assert(price(nil)==2 and price(y)==1 and price(z)==0 and price(y)==1)
            -- The weaker donor can prepare a stronger founder. That
            -- extra generation is unnecessary with the stronger donor.
            local prepared=assert(replay.cross(x,y,profile.steps[1],false))
            assert(select(2,replay.range(key,profile,{['1L']=prepared},route.cache))==0)
            local task,held=steps.task(ctx.policy,1,db,raw,false,raw.monsters)
            assert(task.nextPair and not task.seedInput and held[body.id] and held[strong.id] and not held[weak.id])
            lookup=ctx.byId
            local s=assert(Search.begin(raw,db,index,function() return {target} end,native,nil,ctx))
            s.policy,s.preparePreview=ctx.policy,require('selection_scope').new
            local done,rows
            repeat done,rows=Search.step(s,20000,.02); assert(done~=nil,rows) until done
            local selected=assert(Search.subset(s,rows))
            assert(count(selected)==1)
            for _,r in ipairs(selected) do
                if r.buildSlot then
                    assert(r.seedStep==1 and r.buildRequired.a and r.buildRequired.b and r.buildRequired.c)
                    assert(r.a==body.id and r.b==strong.id or r.b==body.id and r.a==strong.id)
                end
            end
        """)
