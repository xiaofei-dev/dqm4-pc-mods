"""Competing F6 goals, independent trainees and stale F9 selections."""
from itertools import permutations
import unittest

import test_build_fallback


class BuildCompetition(unittest.TestCase):
    def setUp(self):
        test_build_fallback.BuildFallbackTests.setUp(self)
        self.vm.execute("""
            time,turtle,horse='タイムマスター','アイアンタートル','黒竜丸'
            db.species[time]={name='Time',rank='C',innate='c'}
            db.species[horse]={name='Horse',rank='S',innate='other'}
            db.species[turtle]={name='Turtle',rank='F',innate='plain'}
            local function add(id,kind,level,parents,stats,...)
                local m=mon(id,kind,...)
                m.level,m.plus,m.size,m.personality=level,level==100 and 35 or 0,'S','普通'
                m.parents,m.grandparents=parents or {},{}
                m.baseStats=stats or {1000,1000,900,1000,800,1200}
                m.pairIdentity='g'..id
                party[#party+1]=m
            end
            -- Slot D can take Gold's best partner. The remaining adult
            -- improves the cost but cannot release the waiting Mimic.
            local weak={400,400,400,400,400,400}
            party[5].skills[2].id='plain'
            party[6].kind,party[6].parents=adult,party[2].parents
            party[6].level,party[6].plus,party[6].baseStats=100,66,weak
            -- Independent training branch. A grown turtle becomes an
            -- actual material parent, but still cannot enter cleanup.
            add('a',time,100,{time,'ドラゴン'},{632,392,258,225,297,487},'a','b','c')
            add('b',horse,100,{horse,'しにがみきぞく'},nil,'other','extra')
            add('c',turtle,60,nil,nil,'other','extra')
            local lookupTurtle=party[#party]
            add('d','P',60,nil,nil,'b','plain')
            add('e','Q',60,nil,nil,'b','plain')
            add('x','P',60,nil,nil,'b','plain')
            add('y','Q',60,nil,nil,'other','extra')
            t=goal(time,'a','b','c')
            t.size,t.focus,t.secondary='S',2,5
            d=goal('D','other','plain','c')
            z=goal('Z','other','b','plain')
            local offers={['12']=gold,['16']=gold,['13']=gold,['34']='P',['25']='D',
                          ab=time,ac=time,cd='P',be='Z',xy='P'}
            function offer(a,c)
                local k=a<c and a..c or c..a
                return {offers[k]}
            end
            function room(builds)
                p.builds=builds
                p.reworkItems={}
                for i,goal in pairs(builds) do
                    if goal.focus then p.reworkItems[i]={nature=true,size=true,observed=true} end
                end
                require('build_roster').setCaps(p,db)
                return scan(party,builds,p)
            end
            require('roster').items=function()
                local nature=require('build_peak').targetNature
                return {S=4,L=4,[nature(6)]=4,[nature(2)]=4}
            end

            local original=party
            local function find(rows,id)
                for i,row in ipairs(rows) do
                    if row.a==id or row.b==id then return row,i end
                end
            end
            local function confirm(s,rows)
                assert(ui.batchConfirmation(s,rows,true))
                local job=assert(B.prepare(rows,raw,'room',s.policy))
                assert(B.confirm(job,raw,'room'))
                assert(job.state=='ready')
            end
            local function refused(s,row)
                assert(not Search.firstOnly(s,row))
                assert(#assert(Search.subset(s,{row}))==0)
                review(s,{row},false)
            end
            function exercise(order,adultTurtle,seed)
                local names={G=b,T=t,D=d,Z=z}
                local builds,slots={},{}
                for i=1,#order do
                    local key=order:sub(i,i)
                    builds[i],slots[key]=names[key],i
                end
                local m=lookupTurtle
                m.level=adultTurtle and 100 or 60
                m.size,m.personality='L','頑張り屋'
                math.randomseed(seed)
                party={table.unpack(original)}
                for i=#party,2,-1 do
                    local j=math.random(i)
                    party[i],party[j]=party[j],party[i]
                end
                cache={}
                local old,plain=room({})
                local mimic=assert(find(old,'3'))
                local shell=assert(find(old,'c'))
                confirm(plain,{mimic,shell})
                local rows,s=room(builds)
                local sc=s.preparedScope
                local goldRow,goldIdx=find(rows,'1')
                assert(goldRow.buildSlot==slots.G)
                if slots.D then
                    assert(find(rows,'2').buildSlot==slots.D and s.buildReport[slots.G].progress)
                    assert(not find(rows,'3'))
                else
                    assert(find(rows,'2')==goldRow and not find(rows,'3').buildSlot)
                    review(s,{mimic,goldRow},false)
                end
                if slots.Z then assert(find(rows,'b').buildSlot==slots.Z) end
                if adultTurtle then
                    assert(find(rows,'c').buildSlot==slots.T and find(rows,'c').seedStep==1)
                else
                    assert(not find(rows,'c') and s.buildReport[slots.T].seedTask.uid=='c')
                end
                confirm(s,rows)
                refused(s,mimic)
                refused(s,shell)
                local unrelated=assert(find(rows,'x'))
                assert(Search.firstOnly(s,unrelated))
                -- Drop the progress/finish pair first, then all remaining builds.
                -- Previously authorized ordinary rows stay unavailable even after
                -- unrelated slots are dropped and filters are switched.
                sc.cursor=goldIdx
                assert(scope.change(sc,'toggle'))
                assert(not find(sc.rows,'3') and find(sc.rows,'x'))
                assert((find(sc.rows,'c')~=nil)==adultTurtle)
                confirm(s,sc.rows)
                for i,r in ipairs(sc.base) do
                    if r.buildSlot and r.buildSlot~=slots.G then
                        sc.cursor=i
                        assert(scope.change(sc,'toggle'))
                    end
                end
                assert(not find(sc.rows,'3') and not find(sc.rows,'c') and not find(sc.rows,'1'))
                confirm(s,sc.rows)
                assert(find(sc.rows,'x') and count(sc.rows)==0)
                review(s,{find(sc.rows,'x'),mimic},false)
                review(s,{find(sc.rows,'x'),shell},false)
                for _,action in ipairs({'builds','upgrades','graduates'}) do
                    assert(scope.change(sc,action))
                    assert(not find(sc.rows,'3') and not find(sc.rows,'c') and count(sc.rows)==0)
                end
                assert(scope.change(sc,'all') and #sc.rows==#rows)
                confirm(s,sc.rows)
                local cached,reused=room(builds)
                assert(hit and #cached==#rows)
                refused(reused,mimic)
                refused(reused,shell)
                confirm(reused,cached)
                local restored,cancelled=room({})
                assert(not cancelled.policy.buildFallback)
                local again,other=find(restored,'3'),find(restored,'c')
                confirm(cancelled,{again,other})
            end
        """)

    def test_competition_and_independent_material_branches(self):
        exercise = self.vm.globals().exercise
        for goals in ("GT", "GTD", "GTZ", "GTDZ"):
            for seed, slots in enumerate(permutations(goals), 1):
                order = "".join(slots)
                for adult in (False, True):
                    with self.subTest(order=order, adult=adult):
                        exercise(order, adult, 14800 + seed)
