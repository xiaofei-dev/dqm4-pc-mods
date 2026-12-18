"""Full F6, selection, confirmation and field task checks for a species detour."""
import unittest
import test_progressive_rework


class BridgeFlow(unittest.TestCase):
    def setUp(self):
        test_progressive_rework.Progressive.setUp(self)
        self.vm.execute("""
            db.species.D.rank,db.species.D.catalogId="E","メタルスライム"
            db.species.P.catalogId="アンドレアル"
            db.species.Q.catalogId="ゴースト"
            db.species.Z.catalogId,db.species.Z.rank="ブオーン","S"
            goal=p.builds[1]
            goal.focus,goal.secondary,goal.size=2,5,'S'
            p.minLevel,p.maxPlus=60,99
            p.reworkItems={{nature=true,size=true,observed=true}}
            body.kind,body.id,body.level,body.plus,body.personality='D','3337f',100,10,'勇敢'
            body.parents={'P','D'}
            body.grandparents={'ギガデーモン','P','ジャミ','D'}
            body.baseStats={580,640,530,980,1000,730}
            local function make(id,k,parents,plus)
                local m=known(mon(id,k,'other','extra'),parents,{'スライム','ドラゴン','ゴースト','ジャミ'})
                m.plus,m.level,m.personality,m.baseStats=plus,100,'情熱家',stats(1800)
                return m
            end
            high=make('aa','Z',{'ジャミ','ゴースト'},85)
            high.skills={{id='a',points=0},{id='b',points=0}}
            spare=make('bb','D',{'P','Q'},10)
            db=setmetatable({},{__index=db})
            R.setCaps(p,db)
            goal=p.builds[1]
            C=require('build_bridge')
            roster={body,high,spare}
            function defaultChoices(x,y)
                if x==body.id or y==body.id then return {'Z','D'} end
                return {}
            end
            function checkScan(list,offered)
                for _,m in ipairs(list or roster) do m.pairIdentity=m.pairIdentity or 'key-'..m.id end
                raw={monsters=list or roster,registered={P=true,Q=true,D=true,Z=true},saveKey='replay',
                    pedigree={},nativeRoster=true,pairSession='live'}
                local filter=assert(Search.prepare(raw,p))
                lookup=filter.byId
                local choices=defaultChoices
                if offered then choices=function() return offered end end
                local s=assert(Search.begin(raw,db,index,choices,native,nil,filter))
                s.policy=filter.policy
                s.preparePreview=require('selection_scope').new
                if cache then hit=Search.reuse(s,cache,'room') end
                local done,rows
                repeat done,rows=Search.step(s,20000,.02);assert(done~=nil,rows) until done
                return s.buildReport[1],rows,s
            end
        """)

    def test_every_playable_grade_uses_its_own_cap_and_native_confirmation(self):
        self.vm.execute("""
            local limits=require('synthesis_priorities')
            for rank,name in ipairs({'G','F','E','D','C','B','A','S','X'}) do
                db.species.Z.rank=name
                high.plus=math.min(40,limits.cap(rank))
                local r,rows,s=checkScan()
                assert(r.cross and rows[1].bridge and rows[1].species==high.kind,name)
                assert(r.cross.plus==select(3,limits.enhancement(body,high,rank)),name)
                local job=assert(B.prepare(assert(Search.subset(s,rows)),raw,'room',s.policy))
                assert(job.rows[1].bridge.rank==rank)
                assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
                job.rows[1].bridge.rank=rank%9+1
                assert(not B.recheck(job,raw))
            end
        """)

    def test_equal_return_spares_the_stronger_carrier_even_if_it_sorts_first(self):
        self.vm.execute("""
            local donor={}
            for k,v in pairs(high) do donor[k]=v end
            donor.id='fff'
            local values=require("build_inheritance").base(high,p.buildFamilies)
            donor.baseStats={table.unpack(values)}
            local prior=assert(C.evaluate(p,1,body,high,spare,db))
            -- Same newborn, same training, different unneeded remainder.
            for i=1,6 do
                donor.baseStats[i]=values[i]-1
                local alt=C.evaluate(p,1,body,donor,spare,db)
                if alt and alt.after==prior.after and alt.fit==prior.fit and alt.level==prior.level then break end
                donor.baseStats[i]=values[i]
            end
            local fit=assert(C.evaluate(p,1,body,donor,spare,db))
            assert(fit.inputStats<prior.inputStats and fit.fit==prior.fit)
            for _,list in ipairs({{body,high,spare,donor},{donor,spare,high,body}}) do
                local r,rows,s=checkScan(list)
                assert(r.cross and r.cross.donor==donor.id and r.cross.after==prior.after)
                local job=assert(B.prepare(assert(Search.subset(s,rows)),raw,'room',s.policy))
                assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            end
        """)

    def test_rank_g_can_beat_rank_s_but_never_bypass_holds_or_the_native_offer(self):
        self.vm.execute("""
            db.species.V={name='V',rank='G',innate='plain',catalogId='ビッグハット'}
            db=setmetatable({},{__index=db})
            R.setCaps(p,db)
            local low={}
            for k,v in pairs(high) do low[k]=v end
            low.id,low.kind,low.plus='fff','V',3
            local a=assert(C.evaluate(p,1,body,low,spare,db))
            local b=assert(C.evaluate(p,1,body,high,spare,db))
            assert(a.after<b.after and a.plus==3 and b.plus==85)
            for _,list in ipairs({{body,high,spare,low},{spare,low,high,body}}) do
                local r,rows,s=checkScan(list,{'D','Z','V'})
                assert(r.cross.kind==low.kind and r.cross.after==a.after)
                local job=assert(B.prepare(assert(Search.subset(s,rows)),raw,'room',s.policy))
                assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
                local alt=checkScan(list,{'D','Z'})
                assert(alt.cross.kind==high.kind)
                p.blockedParents={[low.id]=true}
                alt=checkScan(list,{'D','Z','V'})
                assert(alt.cross.kind==high.kind)
                p.blockedParents=nil
            end
            -- A long stack of higher-ranked bodies must not hide a better
            -- result after the former 256th donor. Only query real offers.
            local list={body,spare}
            for i=1,257 do
                local copy={}
                for k,v in pairs(high) do copy[k]=v end
                copy.id,copy.pairIdentity=string.format('ccd%03x',i),nil
                list[#list+1]=copy
            end
            list[#list+1]=low
            function defaultChoices(x,y)
                if x==body.id or y==body.id then return {'D','Z','V'} end
                return {}
            end
            local r,rows,s=checkScan(list)
            assert(r.cross and r.cross.donor==low.id and r.cross.after==a.after)
            assert(B.prepare(assert(Search.subset(s,rows)),raw,'room',s.policy))
        """)

    def test_scan_forecasts_match_independent_f9_assessments_for_mixed_returns(self):
        self.vm.execute("""
            local function copy(m,id,n)
                local c={}
                for k,v in pairs(m) do c[k]=v end
                c.id,c.level,c.baseStats=id,n,stats(n*12)
                return c
            end
            db.species.Q.rank='G'
            local via=known(mon('cc','Q','a','extra'),{'ゴースト','D'},{'スライム','ドラゴン','ゴースト','ジャミ'})
            via.plus,via.level,via.personality,via.baseStats=3,85,'情熱家',stats(900)
            local alternative=copy(spare,'aba',56)
            alternative.parents={'P','D'}
            local function same(a,b)
                if type(a)~='table' then return a==b end
                if type(b)~='table' then return false end
                for k,v in pairs(a) do if not same(v,b[k]) then return false end end
                for k in pairs(b) do if a[k]==nil then return false end end
                return true
            end
            for rank,name in ipairs({'G','F','E','D','C','B','A','S','X'}) do
                db.species.Z.rank=name
                high.plus=math.min(30,require('synthesis_priorities').cap(rank))
                local scan=C.search(p,1,body,db)
                for _,m in ipairs({high,copy(high,'ddd',48),high}) do
                    for _,back in ipairs({spare,alternative,spare}) do
                        local extra=back==alternative and via or nil
                        local fresh={C.evaluate(p,1,body,m,back,db,extra)}
                        assert(same(fresh,{scan(m,back,extra)}),name)
                    end
                end
            end
        """)

    def test_native_outbound(self):
        self.vm.execute("""
            local sample=assert(C.evaluate(p,1,body,high,spare,db))
            assert(sample.ready and sample.after<sample.before)
            local r,rows,s=checkScan()
            assert(r.cross and r.held[spare.id],r.detail)
            assert(#rows==1 and rows[1].bridge and rows[1].species=='Z' and not rows[1].buildFinal)
            local selected=assert(Search.subset(s,rows))
            assert(#selected==1)
            local job=assert(B.prepare(selected,raw,'room',s.policy))
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
        """)

    def test_cached_choice_and_preview_warning(self):
        self.vm.execute("""
            cache={}
            local w=require('workshop_ui')
            for n=1,2 do
                local r,rows,s=checkScan()
                assert(hit==(n==2) and r.cross)
                local review=assert(w.batchConfirmation(s,rows,true))
                assert(review.bridgeWarning:find(body.id) and review.reviewSummary.bridgeWarning)
                assert(review.confirmText:find(review.bridgeWarning,1,true))
                assert(review.bridgeWarning:find(spare.id,1,true) and review.bridgeWarning:find(tostring(r.cross.after),1,true))
                local selected=assert(Search.subset(s,rows))
                assert(#selected==1)
                assert(B.prepare(selected,raw,'room',s.policy))
                rows[1].bridge.key="tampered"
                assert(#assert(Search.subset(s,rows))==0)
            end
            spare.protected,spare.favorite=true,true
            local r,rows,s=checkScan()
            assert(not hit and not r.cross)
        """)

    def test_no_identity_no_offers_or_no_spare_no_detour(self):
        self.vm.execute("""
            local function no(r,rows)
                for _,row in ipairs(rows) do assert(not row.bridge) end
                assert(not r.cross)
            end
            no(checkScan(nil,{'D'}))
            no(checkScan({body,high}))
            p.protectTeam=true
            spare.protected,spare.reserve=true,true
            no(checkScan())
            spare.protected,spare.reserve=false,false
            omit='c'
            no(checkScan())
            omit=nil
            p.blockedParents={[spare.id]=true}
            no(checkScan())
            p.blockedParents=nil
            goal.reworkChild=true
            goal.bridgeTried=assert(C.evaluate(p,1,body,high,spare,db)).key
            no(checkScan())
        """)

    def test_training_and_tasks_recheck(self):
        self.vm.execute("""
            high.level=15
            high.baseStats=stats(400)
            local r,rows,s=checkScan()
            assert(r.cross and not r.cross.ready and r.training[high.id] and #rows==0,r.detail)
            local claims,sections={},{}
            require('scout_builds').append(raw,db,s.policy,{},rows,claims,sections,false,s.buildReport,index)
            local task=assert(sections[1].members[1])
            assert(task.mode=='training' and task.uid==high.id and task.threshold==r.training[high.id])
            assert(claims.owners[spare.id] and claims.stalled[1]==body.id)
            high.level=100
            high.baseStats=stats(1800)
            r,rows,s=checkScan()
            assert(r.cross.ready and #rows==1)
        """)

    def test_return_after_reload_and_changed_spare(self):
        self.vm.execute("""
            local plan=assert(C.evaluate(p,1,body,high,spare,db))
            goal.bridgeKind,goal.bridgeKey,goal.bridgeReturn='Z',plan.key,spare.id
            goal.reworkBest,goal.reworkChild=plan.before,true
            goal.rework='f0f0f0f0f0f0f0f0'
            goal.redo={[goal.rework]=true}
            body=known(mon('bf','Z','a','b','c'),{'D','Z'},{'P','D','ジャミ','ゴースト'})
            body.level,body.plus,body.baseStats,body.personality=100,85,stats(1800),'情熱家'
            body.completed,body.protected,body.favorite=true,true,true
            body.completionToken=goal.rework
            roster={body,spare}
            local ret=assert(C.returnPlan(p,1,body,spare,db))
            assert(ret.ready and ret.after<plan.before)
            local r,rows,s=checkScan()
            assert(r.cross and r.pair and r.cross.uid==spare.id and #rows==1,r.detail)
            assert(rows[1].buildFinal and rows[1].species=='D' and rows[1].bridgeReturn)
            local job=assert(B.prepare(assert(Search.subset(s,rows)),raw,'room',s.policy))
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            local blocked,none=checkScan(nil,{'Z'})
            assert(blocked.cross.paused and #none==0)
            local missing,no=checkScan({body})
            assert(missing.cross.paused and #no==0)
            local copy={}
            for k,v in pairs(spare) do copy[k]=v end
            copy.id,copy.pairIdentity='bc','key-bc'
            spare.protected,spare.favorite=true,true
            local alternate,changed=checkScan({copy,body,spare})
            assert(alternate.cross.uid==copy.id and #changed==1,alternate.detail)
        """)

    def test_retain_high_once_for_grandparents(self):
        self.vm.execute("""
            body.baseStats=stats(600)
            spare.parents={'P','D'}
            db.species.Q.rank='G'
            via=known(mon('cc','Q','a','extra'),{'ゴースト','D'},{'スライム','ドラゴン','ゴースト','ジャミ'})
            via.plus,via.level,via.personality,via.baseStats=3,100,'情熱家',stats(1800)
            roster={body,high,spare,via}
            assert(not C.viable(p,1,body,high,spare))
            local plan=assert(C.evaluate(p,1,body,high,spare,db,via))
            local r,rows,s=checkScan(nil,{'Z'})
            assert(r.cross and r.cross.via==via.id and r.held[via.id] and r.held[spare.id],r.detail)
            assert(require('bridge_view').tree(db,goal,r).remaining==3)
            local job=assert(B.prepare(assert(Search.subset(s,rows)),raw,'room',s.policy))
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            via.pairIdentity="changed"
            assert(not B.recheck(job,raw))
            via.pairIdentity="key-cc"
            goal.bridgeKind,goal.bridgeKey,goal.bridgeReturn='Z',plan.key,spare.id
            goal.bridgeVia,goal.bridgeViaKind=via.id,via.kind
            goal.reworkBest,goal.reworkChild=plan.before,true
            function reload(uid,parents,gp)
                goal.rework='f0f0f0f0f0f0f0'..uid
                goal.redo={[goal.rework]=true}
                body=known(mon(uid,'Z','a','b','c'),parents,gp)
                body.level,body.plus,body.baseStats,body.personality=100,85,stats(1800),'情熱家'
                body.completed,body.protected,body.favorite=true,true,true
                body.completionToken=goal.rework
            end
            reload('bf',{'D','Z'},{'P','D','ジャミ','ゴースト'})
            roster={body,via,spare}
            local mid=assert(C.viaPlan(p,1,body,via,spare,db))
            r,rows,s=checkScan()
            assert(r.cross and r.cross.mateKind==via.kind and #rows==1,r.detail)
            assert(not rows[1].buildFinal and rows[1].bridge and rows[1].species=='Z')
            local review=assert(require('workshop_ui').batchConfirmation(s,rows,true))
            assert(review.bridgeWarning:find(via.id))
            job=assert(B.prepare(assert(Search.subset(s,rows)),raw,'room',s.policy))
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            goal.bridgeTried,goal.bridgeKey,goal.bridgeVia,goal.bridgeViaKind=plan.key,mid.key,nil,nil
            reload('bd',{'Z','Q'},{'D','Z','ゴースト','D'})
            roster={body,spare}
            r,rows,s=checkScan()
            assert(r.cross and #rows==1 and rows[1].buildFinal and rows[1].bridgeReturn,r.detail)
            job=assert(B.prepare(assert(Search.subset(s,rows)),raw,'room',s.policy))
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
        """)

    def test_cold_field_return_training_and_missing_partner(self):
        self.vm.execute("""
            local plan=assert(C.evaluate(p,1,body,high,spare,db))
            goal.bridgeKind,goal.bridgeKey,goal.bridgeReturn='Z',plan.key,spare.id
            goal.reworkBest,goal.reworkChild=plan.before,true
            goal.rework='f0f0f0f0f0f0f0f0'
            goal.redo={[goal.rework]=true}
            body=known(mon('bf','Z','a','b','c'),{'D','Z'},{'P','D','ジャミ','ゴースト'})
            body.level,body.plus,body.baseStats,body.personality=1,85,stats(700),'情熱家'
            body.completed,body.protected,body.favorite=true,true,true
            body.completionToken=goal.rework
            function field(list)
                local claims,sections={},{}
                local r,rows,s=checkScan(list)
                require('scout_builds').append(raw,db,s.policy,{},rows,claims,sections,false,nil,index)
                local task=assert(sections[1].members[1])
                return claims,task
            end
            local claims,task=field({body,spare})
            assert(claims.owners[spare.id] and task.mode=='training' and task.uid==body.id and task.threshold>=60)
            claims,task=field({body})
            assert(task.mode=='build' and task.text:find(spare.id,1,true))
        """)
