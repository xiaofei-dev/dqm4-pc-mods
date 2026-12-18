"""A sealed intermediate uses its own training profile and no extra permissions."""
import unittest

import test_material_training


class SeedStepTraining(unittest.TestCase):
    def setUp(self):
        test_material_training.MaterialTraining.setUp(self)
        self.vm.execute("""
            -- Use localized runtime IDs rather than comparing text labels.
            db=setmetatable({species=db.species},{__index=db})
            db.species.D.catalogId,db.species.D.rank='メタルスライム','E'
            db.species.P.catalogId='ドラキー'
            db.species.Q.catalogId='メルトア'
            db.species.Z.catalogId='ワンワンダック'
            p={builds={{species='D',skills={'a','b','c'},focus=2,secondary=5,size='S'}},
               maxPlus=99,minLevel=10,buildMaxPlus=true,buildSeedMode='best',reworkItems={{observed=true}}}
            R.setCaps(p,db)
            settings={builds=R.copy(p.builds),buildAutoSize=true,buildAutoNature=true,buildAutoPoints=true,
                monsterConsent=true,buildMaxPlus=true,buildsEnabled=true,generation=4,buildSeedMode='best'}
            prefs={read=function() return settings end}
            reserve={inspect=function()return {held={}} end}
            tracker={invalidate=function() end}
            function snapshot(monsters)
                raw={nativeRoster=true,pairSession='11',saveKey='save',monsters=monsters,
                    registered={P=true,Q=true,D=true,Z=true}}
                assert(ledger:bind(raw))
            end
            function prepare(step,left,right,kind)
                x,y=known(mon('11',left,'a','extra')),known(mon('12',right,'b','other'))
                x.pairIdentity,y.pairIdentity='g1','g2'
                x.level,y.level=100,100
                snapshot({x,y})
                r={a=x.id,b=y.id,species=kind,skills={'a','b'},skillPoints={0,0},buildRequired={a=true,b=true},
                   buildSlot=1,buildTarget='D',buildFinal=false,seedStep=step}
                job=assert(B.prepare({r},raw,'room',p))
                run={job=job}
            end
            function place(size,reverse)
                assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
                assert(B.advance(job,raw,'room',0,function()return true,nil,'01' end))
                local parents=reverse and {y.kind,x.kind} or {x.kind,y.kind}
                body=known(mon('01',r.species,table.unpack(r.skills)),parents,{})
                local rank=require("build_limits").rank(r.species,p.buildFamilies)
                local _,_,plus=require("synthesis_priorities").enhancement(x,y,rank)
                body.level,body.plus,body.size,body.personality=1,plus,size,'普通'
                body.pairIdentity,body.buildIdentity='birth','birth traits'
                snapshot({body})
                assert(B.advance(job,raw,'room',1,nil,false,'ranch'))
                assert(F.newborn(raw,job,db,log,ledger))
                assert(not body.completed and not body.favorite)
            end
            bag={S=2,L=2,['積極的']=2,['情熱家']=2,seed2=8}
            function roster.useItem(now,m,key)
                assert(now==raw and m==body and bag[key]>0)
                assert(key=='S' or key=='L' or key=='積極的')
                calls[#calls+1]=key
                bag[key]=bag[key]-1
                local copy={}
                for k,v in pairs(body) do copy[k]=v end
                if key=='積極的' then copy.personality=key else copy.size=key end
                copy.pairIdentity,copy.buildIdentity='new'..#calls,'new traits'..#calls
                body=copy
                snapshot({body})
                return true,'ok'
            end
        """)

    def test_native_search_preserves_step_across_selection_and_placement(self):
        self.vm.execute("""
            prepare(1,'D','D','D')
            x.skills=mon('11','D','a','b','c').skills
            for _,m in ipairs({x,y}) do
                m.size,m.personality='L','積極的'
                m.baseStats={135,500,300,920,1130,590}
            end
            local filter=assert(Search.prepare(raw,p))
            lookup=filter.byId
            local s=assert(Search.begin(raw,db,index,offer,native,nil,filter))
            s.policy=filter.policy
            s.preparePreview=require('selection_scope').new
            local done,rows
            repeat done,rows=Search.step(s,20000,.02); assert(done~=nil,rows) until done
            assert(s.buildReport[1].seedRoute and #rows==1 and rows[1].seedStep==1)
            local selected=assert(Search.subset(s,rows))
            r=assert(selected[1])
            assert(r.seedStep==1 and r.buildRequired.a and r.buildRequired.b and r.buildRequired.c)
            job=assert(B.prepare(selected,raw,'room',filter.policy))
            run.job=job
            place('S')
            assert(apply()==raw and #calls==2 and body.size=='L' and body.personality=='積極的')
        """)

    def test_reversed_ancestry_and_explicit_book_for_intermediate_only(self):
        self.vm.execute("""
            prepare(8,'D','P','D')
            place('S',true)
            local goal,slot,step=B.materialGoal(job,raw,body)
            assert(slot==1 and goal.focus==2 and step.size=='L' and step.nature=='積極的')
            assert(job.rows[1].intermediate and not job.rows[1].buildFinal)
            assert(apply()==raw and #calls==2 and calls[1]=='L' and calls[2]=='積極的')
            assert(body.size=='L' and body.personality=='積極的' and not body.completed)
            assert(not ledger.records[body.id] and not body.favorite and #requests==0)
            assert(bag['情熱家']==2 and bag.seed2==8 and apply()==raw and #calls==2)
        """)

    def test_donor_uses_own_size_and_advice_when_proactive_book_missing(self):
        self.vm.execute("""
            prepare(12,'Z','Q','Q')
            bag['積極的']=0
            place('L')
            assert(apply()==raw and #calls==1 and calls[1]=='S')
            assert(body.size=='S' and body.personality=='普通' and bag['情熱家']==2)
            local brief,detail=T.advice(raw,body,p)
            assert(brief and detail and detail:find('Proactive',1,true))
            assert(body.trainingNotice and body.trainingNotice:find('Proactive',1,true))
            p.buildSeedMode='strict'
            assert(not T.advice(raw,body,p))
        """)

    def test_reject_wrong_step_species_parent_and_changed_authorization(self):
        self.vm.execute("""
            prepare(8,'D','P','D')
            local function denied() assert(not B.prepare({r},raw,'room',p)) end
            for _,bad in ipairs({0,'8',1.1,1,13,14,false}) do r.seedStep=bad; denied() end
            r.seedStep,r.species=8,'P'
            denied()
            r.species,r.buildFinal='D',true
            denied()
            r.buildFinal,y.kind=false,'Z'
            denied()
            y.kind,p.buildSeedMode='P','strict'
            denied()
            p.buildSeedMode,x.completed='best',true
            denied()
            x.completed=nil
            job.rows[1].seedStep='8'
            assert(not B.confirm(job,raw,'room'))
            prepare(8,'D','P','D')
            assert(B.confirm(job,raw,'room'))
            job.rows[1].seedStep=nil
            assert(not B.recheck(job,raw))
            prepare(8,'D','P','D')
            place('S')
            job.rows[1].seedStep=nil
            assert(not B.materialGoal(job,raw,body) and apply()==raw and #calls==0)
            job.rows[1].seedStep=8
            body.parents[2]='Z'
            assert(not B.materialGoal(job,raw,body) and apply()==raw and #calls==0)
            body.parents[2]='P'
            settings.buildSeedMode='strict'
            assert(apply()==raw and #calls==0)
            settings.buildSeedMode='best'
            settings.monsterConsent=false
            assert(apply()==raw and #calls==0)
        """)

    def test_own_slot_anchor_must_pass_all_talents_and_stay_unarchived(self):
        self.vm.execute("""
            prepare(8,'D','P','D')
            x.skills[2].id,x.skills[3]='b',{id='c',points=0}
            r.skills[3],r.skillPoints[3],r.buildRequired.c='c',0,true
            S.bindBuilds(p,{x,y},raw)
            assert(p.buildAnchors[x.id]==1 and S.validBuildGain(p,r,x,y))
            assert(B.prepare({r},raw,'room',p))
            r.buildRequired.c=nil
            assert(not B.prepare({r},raw,'room',p))
            r.buildRequired.c=true
            p.buildAnchors[x.id]=2
            assert(not S.validBuildGain(p,r,x,y))
            p.buildAnchors[x.id],x.completed=1,true
            assert(not S.validBuildGain(p,r,x,y))
        """)

    def test_f5_and_f9_preserve_the_reviewed_step_and_reject_a_stripped_pin(self):
        self.vm.execute("""
            prepare(8,'P','D','D')
            assert(B.confirm(job,raw,'room'))
            local journal=require('resume_journal').open(path..'.resume')
            assert(journal:begin(job,raw))
            resume=assert(journal:inspect(raw,p)).pairs
            assert(#resume==1 and resume[1].seedStep==8)
            local initial=raw
            local rows,s=scan({x,y},p.builds,p)
            assert(#rows==1 and rows[1].seedStep==8 and rows[1].buildSlot==1)
            local selected=assert(Search.subset(s,rows))
            assert(#selected==1 and selected[1].seedStep==8)
            job=assert(B.prepare(selected,initial,'room',p))
            assert(journal:begin(job,initial,{resuming=true}))
            rows[1].seedStep=nil
            assert(#assert(Search.subset(s,rows))==0)
            selected[1].seedStep=nil
            local stripped=assert(B.prepare(selected,initial,'room',p))
            assert(not journal:begin(stripped,initial,{resuming=true}))
            p.buildSeedMode='strict'
            assert(#assert(journal:inspect(initial,p)).pairs==0)
        """)


if __name__ == "__main__":
    unittest.main()
