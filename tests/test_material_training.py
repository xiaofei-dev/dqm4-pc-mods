"""Check a confirmed build birth through the production training callback."""
import unittest

from mod_paths import SYNTH_SCRIPTS
import test_completed_points


class MaterialTraining(unittest.TestCase):
    def setUp(self):
        test_completed_points.CompletedPointsTests.setUp(self)
        main = (SYNTH_SCRIPTS / "main.lua").read_text(encoding="utf-8")
        callback = main[main.index("function completed.train("):main.index("local function search(")]
        self.vm.execute("completed={store=ledger}\n" + callback)
        self.vm.execute("""
            batch=B
            T=require('training_items')
            roster=bridge
            local function copy(t)
                local result={}
                for k,v in pairs(t) do result[k]=type(v)=='table' and copy(v) or v end
                return result
            end
            local function identify(m,tag)
                m.pairIdentity=tag..m.id
                m.buildIdentity=table.concat({m.size,'0',m.personality=='普通' and '0' or '6',
                    m.kind=='D' and '44' or '50','51','44','50','51','5a'},string.char(9))
            end
            local function update(child)
                body=child
                raw={nativeRoster=true,pairSession='11',saveKey='save',monsters={body,c,d},registered={P=true,Q=true,D=true,Z=true}}
            end
            function birth(mode,placement,protectTeam)
                placement=placement or 'ranch'
                if protectTeam~=nil then p.protectTeam=protectTeam end
                local a,b=mon("11","P","a","c"),mon("12","Q","b","other")
                c,d=mon("13","P","a","extra"),mon("14","Q","b","other")
                raw={nativeRoster=true,pairSession='11',saveKey='save',monsters={a,b,c,d},
                    registered={P=true,Q=true,Z=true,D=true}}
                for i,m in ipairs(raw.monsters) do m.pairIdentity='parent-'..i end
                assert(ledger:bind(raw))
                settings={builds=R.copy(p.builds),buildAutoSize=true,buildAutoNature=true,buildAutoPoints=true,
                    monsterConsent=true,buildMaxPlus=true,buildsEnabled=true,generation=4,protectTeam=p.protectTeam~=false}
                prefs={read=function() return copy(settings) end}
                reserve={inspect=function()return {held={}} end}
                tracker={invalidate=function() end}
                local final=mode=='final'
                local first={a=a.id,b=b.id,species=final and 'D' or mode=='mixed' and 'Q' or 'Z',skills={'a','b'},skillPoints={0,0}}
                if mode~='ordinary' then
                    first.buildSlot,first.buildTarget,first.buildFinal=1,'D',final
                    first.buildRequired={a=true,b=true}
                end
                if final then first.skills[3],first.skillPoints[3]='c',0 end
                local second={a=c.id,b=d.id,species='P',skills={'a','b'},skillPoints={0,0}}
                if mode=='held' then
                    p.builds[2]=copy(p.builds[1])
                    settings.builds[2]=copy(p.builds[2])
                    R.setCaps(p,db)
                    p.reworkItems={[2]={nature=true,size=false}}
                    second.species,second.buildTarget,second.buildSlot,second.buildFinal='D','D',2,true
                    second.skills[3],second.skillPoints[3]='c',0
                    second.buildRequired={a=true,b=true,c=true}
                end
                job=assert(B.prepare({first,second},raw,'room',p))
                run={job=job}
                assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
                assert(B.advance(job,raw,'room',0,function() return true,nil,'01' end))
                local child=known(mon('01',first.species,table.unpack(first.skills)),{'P','Q'},{'D','P','Q','Z'})
                if final then child.parents={'D','Q'} end
                child.level,child.plus,child.personality,child.size=1,final and 70 or 1,'普通',final and 'L' or 'S'
                child.unspent,child.experience,child.nickname=130,0,'Gold'
                -- The roster aggregates party flags even with team protection off.
                child.party,child.reserve=placement=='party',placement=='reserve'
                child.protected=child.favorite or child.party or child.reserve
                identify(child,'birth-')
                update(child)
                assert(ledger:bind(raw))
                assert(B.advance(job,raw,'room',1,nil,false,placement))
                assert(job.lastBornDestination==placement)
                assert(job.lastBornId==body.id and job.index==2 and job.state=='ready')
                assert(F.newborn(raw,job,db,log,ledger))
                assert((not not body.completed)==final)
                assert(B.recheck(job,raw))
            end
            calls,bag={}, {S=3,L=3,['冷静']=3,seed2=9,skill=13,postgame=false}
            function roster.items(now,m)
                assert(now==raw and m==raw.monsters[1])
                return copy(bag)
            end
            function roster.useItem(now,m,key)
                assert(now==raw and m==body and bag[key]>0)
                assert(key=='S' or key=='L' or key=='冷静')
                calls[#calls+1]=key
                bag[key]=bag[key]-1
                local fresh=copy(body)
                if key=='冷静' then fresh.personality=key else fresh.size=key end
                identify(fresh,'trained-'..#calls..'-')
                update(fresh)
                return true,'ok'
            end
            function roster.snapshot() return raw end
            function apply()
                return B.trainNewborn(job,raw,ledger,completed.train)
            end
            function reminder()
                local claims,sections={},{}
                require('scout_builds').append(raw,db,job.policy,{}, {},claims,sections,false,nil,index)
                for _,group in ipairs(sections) do
                    for _,row in ipairs(group.members) do
                        if row.uid==body.id and row.adjustment then
                            assert(row.mode=='build' and claims.itemAdvice[body.id].brief==row.action)
                            return row.action,row.text
                        end
                    end
                end
                error('Missing material item reminder')
            end
        """)

    def test_material_readback_allows_next_pair_without_sp_or_archive(self):
        self.vm.execute("""
            birth('material')
            local start=body.pairIdentity
            assert(job.rows[1].buildTarget=='D' and job.rows[1].species=='Z')
            assert(not job.rows[1].buildFinal and settings.builds[1].size=='S')
            for pass=1,2 do
                assert(apply()==raw)
                assert(#calls==2 and calls[1]=='L' and calls[2]=='冷静')
                assert(body.size=='L' and body.personality=='冷静')
                assert(bag.L==2 and bag.S==3 and bag['冷静']==2 and bag.seed2==9 and bag.skill==13)
                assert(#requests==0 and body.unspent==130 and body.skills[1].points==0)
                assert(not body.completed and not body.favorite and not ledger.records[body.id])
                assert(job.identities[body.id]==body.pairIdentity and body.pairIdentity~=start)
                assert(job.expected[body.id]==B.fingerprint(body) and B.recheck(job,raw))
            end
            local sent=0
            assert(B.advance(job,raw,'room',2,function(row)
                assert(row.a==c.id and row.b==d.id)
                sent=sent+1
                return true,nil,'02'
            end))
            assert(sent==1)
        """)

    def test_tradeoff_keeps_size_and_uses_only_the_requested_book(self):
        self.vm.execute("""
            birth('mixed')
            assert(apply()==raw and #calls==1 and calls[1]=='冷静')
            assert(body.size=='S' and body.personality=='冷静' and #requests==0)
            assert(B.recheck(job,raw))
        """)

    def test_selected_team_material_uses_one_book_and_keeps_the_next_pair_valid(self):
        self.vm.execute("""
            for _,place in ipairs({'party','reserve'}) do
                calls,bag['冷静']={},3
                birth('mixed',place,false)
                local initial=body.pairIdentity
                assert(body.protected and not job.policy.protectTeam)
                assert(apply()==raw and apply()==raw)
                assert(#calls==1 and calls[1]=='冷静' and bag['冷静']==2,place)
                assert(body.personality=='冷静' and body.size=='S' and body[place])
                assert(not body.completed and not body.favorite and #requests==0)
                assert(job.identities[body.id]~=initial and job.identities[body.id]==body.pairIdentity)
                assert(job.expected[body.id]==B.fingerprint(body) and B.recheck(job,raw))
                assert(not T.advice(raw,body,job.policy))
            end
        """)

    def test_team_material_size_change_requires_paddock_in_compact_task(self):
        self.vm.execute("""
            local words=require('training_text').words()
            for _,place in ipairs({'party','reserve'}) do
                calls,bag['冷静']={},3
                birth('material',place,false)
                assert(apply()==raw and body[place] and body.size=='S')
                assert(#calls==1 and calls[1]=='冷静' and bag.L==3 and bag.S==3,place)
                local brief,detail=reminder()
                assert(brief:find(words.unsafe,1,true) and detail:find(words.unsafe,1,true),brief)
                assert(brief:find('L',1,true) and not brief:find(words.restock,1,true))
                assert(B.recheck(job,raw))
            end
        """)

    def test_team_material_missing_seed_and_book_refresh_from_live_stock(self):
        self.vm.execute("""
            local words=require('training_text').words()
            birth('material','reserve',false)
            bag.L,bag['冷静']=0,0
            assert(apply()==raw and #calls==0)
            local brief,detail=reminder()
            local book=words.book:format(require('completed_compare').nature('冷静'))
            assert(brief:find(words.restock,1,true) and brief:find('L',1,true) and brief:find(book,1,true))
            assert(detail:find(words.buy,1,true))
            bag['冷静']=1
            brief,detail=reminder()
            assert(brief:find(words.restock,1,true) and not brief:find(book,1,true),brief)
            bag.L=1
            brief,detail=reminder()
            assert(brief:find(words.unsafe,1,true) and not brief:find(words.restock,1,true),brief)
            assert(#calls==0 and bag.L==1 and bag['冷静']==1 and B.recheck(job,raw))
        """)

    def test_team_material_waits_when_size_must_change_before_the_book(self):
        self.vm.execute("""
            birth('material','party',false)
            require('build_growth').itemOrder=function() return 'L' end
            assert(apply()==raw and #calls==0 and bag['冷静']==3 and bag.L==3)
            local brief=reminder()
            assert(brief:find(require('training_text').words().unsafe,1,true),brief)
            assert(B.recheck(job,raw))
        """)

    def test_placed_anchor_is_only_authorized_for_its_own_active_slot(self):
        self.vm.execute("""
            for _,place in ipairs({'party','reserve'}) do
                birth('material',place,false)
                local policy,id=job.policy,body.id
                policy.buildAnchors={[id]=2}
                assert(not B.materialGoal(job,raw,body))
                policy.buildAnchors[id]=1
                policy.buildPending={[1]=id}
                assert(not B.materialGoal(job,raw,body))
                policy.buildPending=nil
                policy.buildLocks={[id]=1}
                assert(not B.materialGoal(job,raw,body))
                policy.buildLocks={}
                assert(B.materialGoal(job,raw,body)==policy.builds[1])
                calls={}
                assert(apply()==raw and #calls==1 and calls[1]=='冷静')
                assert(policy.buildAnchor==nil and policy.buildAnchors[id]==1)
                assert(B.recheck(job,raw))
            end
        """)

    def test_team_protection_and_ordinary_rows_never_grant_material_access(self):
        self.vm.execute("""
            for _,place in ipairs({'party','reserve'}) do
                birth('material',place,true)
                assert(job.policy.protectTeam and not B.materialGoal(job,raw,body))
                assert(apply()==raw and B.recheck(job,raw))
                birth('ordinary',place,false)
                assert(not B.materialGoal(job,raw,body) and apply()==raw)
                assert(#calls==0 and #requests==0 and bag.L==3 and bag['冷静']==3)
            end
        """)

    def test_team_exception_rejects_dual_flags_favorites_and_archived_individuals(self):
        self.vm.execute("""
            for key,value in pairs({reserve=true,favorite=true,completed=true,
                    completionUnverified=true,completionToken='1234567890abcdef'}) do
                birth('material','party',false)
                body[key]=value
                assert(not B.materialGoal(job,raw,body),key)
                apply()
                assert(#calls==0 and #requests==0,key)
            end
            birth('mixed','reserve',false)
            job.lastBornDestination='party'
            assert(not B.materialGoal(job,raw,body) and apply()==raw)
            job.lastBornDestination='reserve'
            job.policy.blockedParents={[body.id]=true}
            assert(not B.materialGoal(job,raw,body) and apply()==raw)
            assert(#calls==0 and #requests==0)
        """)

    def test_only_surplus_books_are_available_before_a_reviewed_final_birth(self):
        self.vm.execute("""
            for stock=1,2 do
                calls,bag['冷静']={},stock
                birth('held')
                assert(require('rework_inventory').pending(job)['冷静']==1)
                assert(apply()==raw and #calls==stock and calls[1]=='L')
                assert((body.personality=='冷静')==(stock==2))
                assert(bag['冷静']==1 and #requests==0 and B.recheck(job,raw))
                bag['冷静']=0
                assert(not B.recheck(job,raw))
            end
        """)

    def test_finished_birth_uses_the_configured_size_and_can_spend_points(self):
        self.vm.execute("""
            birth('final')
            assert(apply()==raw)
            assert(#calls==2 and calls[1]=='S' and calls[2]=='冷静')
            assert(body.size=='S' and body.completed and body.favorite and ledger:verified(body))
            assert(body.unspent==0 and #requests==1 and B.recheck(job,raw))
        """)

    def test_ordinary_row_and_passive_rescan_do_not_use_items(self):
        self.vm.execute("""
            birth('ordinary')
            assert(not B.materialGoal(job,raw,body) and apply()==raw)
            birth('material')
            run=nil
            assert(completed.train(raw)==raw and completed.train(raw,body.id)==raw)
            assert(#requests==0 and #calls==0)
        """)

    def test_invalid_receipt_or_revoked_permission_prevents_every_write(self):
        self.vm.execute("""
            for why,change in pairs({
                noGoal=function() settings.builds[1]=nil end,
                mismatch=function() settings.builds[1].focus=2 end,
                disabled=function() settings.buildsEnabled=false end,
                consent=function() settings.monsterConsent=false end,
                twoTrees=function() settings.onlyTwoSkills=true end,
                noGeneration=function() body.pairIdentity=nil end,
                replaced=function() body.pairIdentity='other' end,
                noTraits=function() body.buildIdentity=nil end,
                staleSettings=function() prefs.read=function()
                    return {builds=settings.builds,monsterConsent=true,generation=5} end end,
                staleSession=function() raw.pairSession='other' end,
                wrongSave=function() raw.saveKey='other' end,
                wrongToken=function() body.completionToken='1234567890abcdef' end,
                staleTransfer=function() job.rows[1].reworkToken='1234567890abcdef' end,
                protected=function() body.protected=true end,
                favorite=function() body.favorite=true end,
                reserved=function() reserve.inspect=function() return {held={[body.id]=true}} end end,
                stopped=function() run.stopAfter=true end,
                wrongLevel=function() body.level=2 end,
                wrongUid=function() job.lastBornId=c.id end,
                changedSlot=function() job.rows[1].buildSlot=2 end,
                changedTarget=function() job.rows[1].buildTarget='P' end,
                changedSeal=function() job.planSeals[1]='changed' end
            }) do
                birth('material')
                change()
                apply()
                assert(#calls==0 and #requests==0,why)
            end
        """)

    def test_missing_and_disabled_items_remain_actionable_until_adjusted(self):
        self.vm.execute("""
            birth('material')
            local words=require('training_text').words()
            bag.L=0
            settings.buildAutoNature=false
            assert(apply()==raw and #calls==0)
            assert(body.trainingNotice:find(words.disabled,1,true))
            local summary,detail=T.advice(raw,body,p)
            assert(summary:find(words.restock,1,true) and detail:find(words.sold,1,true) and detail:find(words.buy,1,true))
            bag.L=1
            assert(apply()==raw and #calls==1 and calls[1]=='L')
            summary,detail=T.advice(raw,body,p)
            assert(summary and not detail:find(words.sold,1,true))
            settings.buildAutoNature=true
            assert(apply()==raw and #calls==2 and calls[2]=='冷静')
            assert(not T.advice(raw,body,p) and not body.trainingNotice)
            assert(#requests==0 and B.recheck(job,raw))
        """)

    def test_recheck_identity_stock_and_permission_before_second_item(self):
        self.vm.execute("""
            for why,change in pairs({
                held=function() reserve.inspect=function() return {held={[body.id]=true}} end end,
                wrongDebit=function() bag.L=bag.L+1 end,
                wrongSave=function() raw.saveKey='changed' end,
                traitsLost=function() body.buildIdentity=nil end,
                talentChanged=function() body.skills[1].id='rare' end,
                pedigreeChanged=function() body.grandparents[1]='Q' end,
                enhancementChanged=function() body.plus=55 end
            }) do
                birth('material')
                calls,bag.L,bag['冷静']={},3,3
                local prior=job.identities[body.id]
                roster.snapshot=function() change();return raw end
                assert(not apply(),why)
                assert(#calls==1 and calls[1]=='L' and bag['冷静']==3 and #requests==0,why)
                assert(job.identities[body.id]==prior and not B.recheck(job,raw),why)
            end
        """)
