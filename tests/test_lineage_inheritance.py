"""Exercise same-route inheritance through actual searches and subset replanning."""
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class LineageInheritanceTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            Search=require('pair_search')
            db={species={flower={name='魔皇花',rank='S',innate='Breath'},
                         frog={name='雷电蛙',rank='F',innate='Blizzard'}},
                skills={}, recipeGroups={},
                evolutions={I1='I2', I2='I3', I3='I4', Blizzard='Ice',
                            A0='AFinal', B0='BFinal'},
                maxPoints={I1=85,I2=200,I3=200,I4=200,Blizzard=100,Ice=200,
                           A0=100,B0=100,AFinal=200,BFinal=200,
                           Breath=100,Smile=100,Support=100}}
            for id in pairs(db.maxPoints) do db.skills[id]={name=id} end
            index=assert(require('upgrade_plan').new(db))
            function monster(id,species,plus,unspent,trees)
                local skills={}
                for i,tree in ipairs(trees) do skills[i]={id=tree,points=0} end
                return {id=id,kind=species,plus=plus,level=30,nickname='',protected=false,
                    unspent=unspent,skills=skills}
            end
            flower=monster('22327','flower',4,85,{'I1','Breath','Smile'})
            frog=monster('25cb2','frog',5,100,{'I3','Support','Blizzard'})
            spare=monster('spare','frog',0,0,{'I3'})
            spare.favorite,spare.protected=true,true
            function run(roster,goal,floors,children)
                local raw={monsters=roster,registered={flower=true,frog=true}}
                local settings={maxPlus=10,thresholds=floors}
                local eligible=assert(Search.prepare(raw,settings))
                local function native(a,b,child,allocation)
                    local points={}
                    for _,id in ipairs({a,b}) do
                        for slot,tree in ipairs(eligible.byId[id].skills) do
                            local add=allocation and allocation[id].skills[slot].add or 0
                            points[tree.id]=(points[tree.id] or 0)+tree.points+add
                        end
                    end
                    local options={[db.species[child].innate]=0}
                    for id,total in pairs(points) do
                        options[id]=total//2
                        local nextId=db.evolutions[id]
                        if nextId and total>=db.maxPoints[id] then options[nextId]=options[nextId] or 0 end
                    end
                    local skills={}
                    for id,value in pairs(options) do skills[#skills+1]={id=id,points=value} end
                    return {slots=math.min(3,#skills),skills=skills}
                end
                children=children or function() return {'flower'} end
                local scan=assert(Search.begin(raw,db,index,children,native,nil,eligible,goal))
                local done,rows
                repeat done,rows=Search.step(scan,100,1); assert(done~=nil,rows) until done
                return scan,rows
            end
            function points(row,id)
                for i,skill in ipairs(row.skills) do if skill==id then return row.skillPoints[i] end end
            end
            function checkReportedPair(row)
                local actual=table.concat(row.skills,',')
                assert(#row.skills==3 and points(row,'I3')==0,actual)
                assert(points(row,'I2')==0 and points(row,'Ice')==0,actual)
                assert(not points(row,'I1') and not points(row,'I4'),actual)
                assert(row.spend==185 and #row.upgrades==2)
                assert(row.allocation[flower.id].skills[1].add==85 and
                       row.allocation[frog.id].skills[3].add==100)
            end
        """)

    def test_target_reaches_tier_four_across_three_separately_confirmed_generations(self):
        self.vm.execute("""
            local goal={target='I4',copies=1}
            local current=monster('found','flower',0,85,{'I1'})
            for tier=1,3 do
                local mate=monster('mate'..tier,'frog',0,0,{'Breath'})
                local scan,rows=run({current,mate},goal,{I4=1})
                local nextTree='I'..(tier+1)
                assert(#rows==1 and points(rows[1],nextTree)==0)
                assert((points(rows[1],'I4')~=nil)==(tier==3))
                local job=assert(require('batch').prepare(rows,scan.raw,'room',scan.input.parentContext.policy))
                assert(require('batch').confirm(job,scan.raw,'room'))
                current=monster('born'..tier,'flower',tier,0,rows[1].skills)
                for i,sk in ipairs(current.skills) do sk.points=rows[1].skillPoints[i] end
                -- Model raising the new child before the next workshop visit.
                current.unspent=db.maxPoints[nextTree]
            end
            local scan,rows=run({current,monster('spare','frog',0,0,{'Breath'})},goal,{I4=1})
            assert(#rows==0 and scan.goal.before==1)
        """)

    def test_flower_and_frog_keep_intelligence_three_on_every_search_entry(self):
        self.vm.execute("""
            for _,roster in ipairs({{flower,frog},{spare,frog,flower}}) do
                local scan,rows=run(roster)
                assert(#rows==1)
                checkReportedPair(rows[1])
                checkReportedPair(assert(Search.firstOnly(scan,rows[1])))
                local subset=assert(Search.subset(scan,rows))
                assert(#subset==1); checkReportedPair(subset[1])
                assert(flower.unspent==85 and frog.unspent==100)
            end
        """)

    def test_last_free_slot_keeps_advanced_stage_unless_lower_stage_is_the_goal(self):
        self.vm.execute("""
            flower.skills[2].id='AFinal'
            frog.skills[2].id='BFinal'
            frog.skills[3].id='Support'
            local _,cleanup=run({flower,frog,spare})
            assert(#cleanup==1)
            local row=cleanup[1]
            assert(points(row,'AFinal') and points(row,'BFinal'))
            assert(points(row,'I3') and not points(row,'I2'),table.concat(row.skills,','))

            local _,targeted=run({flower,frog,spare},{target='I2',copies=1})
            assert(#targeted==1 and targeted[1].goalSkill=='I2')
            assert(points(targeted[1],'I2') and points(targeted[1],'AFinal') and points(targeted[1],'BFinal'))
        """)

    def test_second_child_already_carries_high_stage_does_not_force_first_to_save_low(self):
        self.vm.execute("""
            local secondParent=monster('second-a','frog',0,0,{'I3'})
            local partner=monster('second-b','flower',0,0,{'Support'})
            local mates={[flower.id]=frog.id,[frog.id]=flower.id,
                         [secondParent.id]=partner.id,[partner.id]=secondParent.id}
            local function children(a,b) return mates[a]==b and {'flower'} or {} end
            local scan,rows=run({partner,flower,secondParent,frog},nil,nil,children)
            assert(#rows==2)
            local first,second
            for _,row in ipairs(rows) do
                if row.a==frog.id or row.b==frog.id then first=row else second=row end
            end
            assert(points(second,'I3')==0)
            checkReportedPair(first)
            local subset=assert(Search.subset(scan,{first}))
            checkReportedPair(subset[1])
            local batch=require('batch')
            local job=assert(batch.prepare(rows,scan.raw,'room',scan.input.parentContext.policy))
            assert(batch.confirm(job,scan.raw,'room') and batch.recheck(job,scan.raw))
        """)

    def test_four_requires_a_funded_third_stage_and_lower_floor_is_enforced(self):
        self.vm.execute("""
            local scan,short=run({flower,frog},{target='I4',copies=1})
            assert(#short==0 and scan.goal.reserved[frog.id])
            local ready=monster(frog.id,'frog',5,200,{'I3','Support','Blizzard'})
            local _,funded=run({flower,ready},{target='I4',copies=1})
            assert(#funded==1 and points(funded[1],'I4')==0)
            assert(funded[1].allocation[frog.id].skills[1].add==200)
            local _,protected=run({flower,ready},{target='I4',copies=1},{I1=1})
            assert(#protected==1 and points(protected[1],'I1') and points(protected[1],'I4'))
        """)

    def test_target_reuses_protected_third_tiers_before_making_more(self):
        self.vm.execute("""
            local batch=require('batch')
            for _,ready in ipairs({false,true}) do
                local roster={}
                for i=1,5 do
                    roster[#roster+1]=monster('a'..i,'flower',0,ready and i==1 and 200 or 0,{'I3'})
                end
                for i=1,3 do
                    roster[#roster+1]=monster('b'..i,'flower',0,200,{'I2'})
                    roster[#roster+1]=monster('c'..i,'flower',0,0,{'Smile'})
                end
                local scan,rows=run(roster,{target='I4',copies=4},{I3=4,I4=4})
                assert(#rows==(ready and 1 or 0))
                local spent,finished,raised=0,0,0
                for _,row in ipairs(rows) do
                    for _,id in ipairs({row.a,row.b}) do
                        if id:sub(1,1)=='a' then spent=spent+1 end
                    end
                    if row.goalSkill=='I4' then finished=finished+1 end
                    if row.goalSkill=='I3' then raised=raised+1 end
                end
                assert(finished==#rows and raised==0)
                local held=0
                for id in pairs(scan.goal.reserved) do if id:sub(1,1)=='a' then held=held+1 end end
                assert(held+finished==4)
                if ready then
                    assert(5-spent+(points(rows[1],'I3') and 1 or 0)>=4)
                    local job=assert(batch.prepare(rows,scan.raw,'room',scan.input.parentContext.policy))
                    assert(batch.confirm(job,scan.raw,'room'))
                end
                local report=require('goal_planner').report(scan,rows)
                assert(report.after==finished)
                if ready then
                    -- The final tree on pair 1 must not be sacrificed for its other tier.
                    assert(not table.concat(report.lines,'/'):find('Offspring of pair 1:',1,true))
                end
            end
        """)

    def test_material_report_counts_holders_that_can_pass_on_their_tree(self):
        self.vm.execute("""
            local roster={}
            for i=1,5 do roster[#roster+1]=monster('a'..i,'flower',0,0,{'I3'}) end
            roster[#roster+1]=monster('b','flower',0,200,{'I2'})
            roster[#roster+1]=monster('c','flower',0,0,{'Smile'})
            local scan,rows=run(roster,{target='I4',copies=4},{I3=4,I4=4})
            assert(#rows==0,'four existing donors can carry I3 into the next generation')
            local report=require('goal_planner').report(scan,{})
            local n=0
            for id in pairs(report.reserved) do
                assert(id:sub(1,1)=='a')
                n=n+1
            end
            assert(n==4 and report.after==0)
            assert(scan.input.parentContext.quota.I3==1)
            assert(#assert(Search.subset(scan,rows))==0)
        """)

    def test_fusion_ingredients_respect_a_shared_floor_on_another_tree(self):
        self.vm.execute("""
            db.maxPoints.Mix=200
            db.skills.Mix={name='Mix'}
            db.recipeGroups.Mix={{'I3'},{'Support'}}
            index=assert(require('upgrade_plan').new(db))
            local roster={}
            for i=1,3 do
                roster[#roster+1]=monster('a'..i,'flower',0,0,{'I3','Smile'})
                roster[#roster+1]=monster('b'..i,'flower',0,200,{'I2'})
                roster[#roster+1]=monster('c'..i,'flower',0,0,{'Breath'})
            end
            local scan,rows=run(roster,{target='Mix',copies=3},{Smile=2})
            assert(#rows==0,'three donors already exist and can inherit Smile')
            local report=require('goal_planner').report(scan,{})
            local n=0
            for id in pairs(report.reserved) do
                assert(id:sub(1,1)=='a')
                n=n+1
            end
            assert(n==3 and scan.input.parentContext.quota.Smile==1)
        """)
