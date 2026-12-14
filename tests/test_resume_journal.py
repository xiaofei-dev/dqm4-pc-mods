"""Exercise write-ahead boundaries and reopening a journal in a new Lua state."""
from pathlib import Path
import tempfile
import unittest

from mod_paths import SYNTH_SCRIPTS
from lupa.lua54 import LuaRuntime


class ResumeJournalTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name) / "resume"
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.globals().file = self.base.as_posix()
        self.vm.execute("""
        package.path=scripts..'/?.lua;'..package.path
        B,D,J=require('batch'),require('batch_driver'),require('resume_journal')
        j=J.open(file)
        function mon(id,k)
            return {id=id,kind=k,level=14,plus=0,unspent=10,protected=false,
                skills={{id='x',points=20},{id='y',points=40}}}
        end
        a,b,c,d,e=mon('1','a'),mon('2','b'),mon('3','c'),mon('4','d'),mon('5','anchor')
        raw={monsters={a,b,c,d,e},registered={alpha=true},saveKey='slot1'}
        function row(x,y)
            return {a=x.id,b=y.id,species='birth',skills={'x','y'},skillPoints={20,40}}
        end
        function start(rows,opts)
            local job=assert(B.prepare(rows,raw,'room'))
            return D.start(job,raw,'room',0,J.open(file),opts)
        end
        local function opts()
            return {slots=3,skills={{id='x',points=22},{id='y',points=40}}}
        end
        api={snapshot=function() return raw end,current=function() return {screen='parents_and_child',ready=true} end,
            parents=function() return 'child_submitted' end,skills=function() return 'skills_selected' end,
            previewSkills=opts,allocate=function(_,r)
                for _,x in ipairs({a,b}) do x.unspent=x.unspent-2; x.skills[1].points=22 end
                return true
            end,confirm=function() return true,nil,'9' end}
        function spend()
            local r=row(a,b); r.skillPoints[1]=22; r.allocation={}
            for _,x in ipairs({a,b}) do
                r.allocation[x.id]={unspent=x.unspent,skills={{id='x',points=x.skills[1].points,add=2},
                                                            {id='y',points=40,add=0}}}
            end
            return r
        end
        function see() return assert(J.open(file):inspect(raw)) end
        """)

    def test_only_confirmed_rare_pair_can_use_overrides_across_recheck_and_restart(self):
        self.vm.execute("""
            a.plus,b.unspent=100,500
            local policy={wantedSpecies={'goal'},wantedIgnoreLimits=true,maxPlus=20,
                maxPointGap=100,protectMaxPlus=true}
            local rare,normal=row(a,b),row(c,d)
            assert(not B.prepare({rare},raw,'room',policy))
            rare.wantedTarget='other'
            assert(not B.prepare({rare},raw,'room',policy))
            rare.wantedTarget='goal'
            a.favorite=true
            assert(not B.prepare({rare},raw,'room',policy))
            a.favorite=false
            local job=assert(B.prepare({rare,normal},raw,'room',policy))
            assert(job.rows[1].policy.maxPlus==100 and job.rows[2].policy.maxPlus==20)
            assert(B.recheck(job,raw))
            assert(D.start(job,raw,'room',0,j,{}))
            local report=assert(J.open(file):inspect(raw,policy))
            assert(#report.pairs==2 and report.pairs[1].wantedTarget=='goal' and report.pairs[1].species=='birth')
            policy.wantedIgnoreLimits=false
            report=assert(J.open(file):inspect(raw,policy))
            assert(#report.pairs==1 and report.pairs[1].a==c.id)
        """)

    def test_publish_failure_in_each_backup_mode_preserves_previous_recovery_and_allows_retry(self):
        self.vm.execute(r"""
            local old=assert(start({row(a,b)}))
            local original=assert(j:load())
            local backup=require('batch_backup')
            local published,aborted,request=false,false,'stage\n'
            local proxy=backup.journal(j,{skills={},species={}},function(req)
                if req:find(request,1,true)==1 then return 'fixture' end
                if req=='publish\nfixture' and not published then return nil,'storage' end
                if req=='abort\nfixture' then aborted=true end
                return true
            end)
            local function launch(opts)
                local job=assert(B.prepare({row(a,c)},raw,'room'))
                return D.start(job,raw,'room',0,proxy,opts)
            end
            for _,on in ipairs({true,false}) do
                request=on and 'stage\n' or 'history\n'
                aborted=false
                local run,why=launch({autoBackup=on})
                assert(not run and aborted)
                if not on then assert(why:find('history',1,true),why) end
                local again=assert(J.open(file):load())
                assert(again.gen==original.gen and again.rows[1].b=='2')
            end
            published=true
            assert(launch({autoBackup=false}))
            assert(proxy:event(1,'submitting'))
            assert(not j:withdrawUnstarted())
            assert(J.open(file):load().rows[1].phase=='submitting')
        """)

    def test_partial_write_stays_outside_active_recovery_slots(self):
        self.vm.execute(r"""
            assert(start({row(a,b)}))
            local open=io.open
            io.open=function(path,mode)
                if mode=='wb' then
                    local f=assert(open(path,mode))
                    return {write=function(_,bytes)
                        f:write(bytes:sub(1,32))
                        return nil,'disk full'
                    end,close=function() return f:close() end}
                end
                return open(path,mode)
            end
            assert(not start({row(a,c)}))
            io.open=open
            local previous=assert(J.open(file):load())
            assert(previous.gen==1 and previous.rows[1].b=='2')
            assert(start({row(a,c)}))
            assert(J.open(file):load().rows[1].b=='3')
        """)

    def test_reordered_preferences_cannot_confirm_stale_roster_or_resume_a_new_favourite(self):
        self.vm.execute("""
            local before={priorities={'discovery','diversity','talents','rank'}}
            local after={priorities={'rank','talents','diversity','discovery'}}
            local prepared=assert(B.prepare({row(a,b),row(c,d)},raw,'room',before))
            assert(j:begin(prepared,raw))
            a.favorite,a.protected=true,true
            assert(not B.confirm(prepared,raw,'room') and prepared.state=='stopped')
            local remaining=assert(J.open(file):inspect(raw,after))
            assert(#remaining.pairs==1 and remaining.pairs[1].a==c.id and remaining.pairs[1].b==d.id)
            assert(not B.prepare({row(a,b)},raw,'room',after))
            local resumed=assert(B.prepare({row(c,d)},raw,'room',after,remaining.remainingOriginalStock))
            assert(J.open(file):begin(resumed,raw,{resuming=true}))
            raw.saveKey='another slot'
            assert(J.open(file):inspect(raw,after).foreign)
        """)

    def test_next_pair_waits_for_two_ready_polls_of_the_same_rebuilt_room(self):
        self.vm.execute("""
        local run=assert(start({row(a,b),row(c,d)}))
        run.nextScreen='final_confirm'
        assert(D.tick(run,api,1,'room','final_confirm',1)=='submitted')
        local child=mon('9','birth'); child.plus=1
        raw.monsters={c,d,e,child}
        assert(D.tick(run,api,nil,nil,'outside',2)=='born')
        assert(D.tick(run,api,2,'first','parents_and_child',3)=='waiting')
        assert(D.tick(run,api,3,'second','parents_and_child',4)=='waiting')
        assert(run.afterBirth and run.job.room=='room')
        assert(D.tick(run,api,3,'second','parents_and_child',5)=='child_submitted')
        assert(not run.afterBirth and run.job.room=='second' and run.job.index==2)
        """)

    def test_resume_stock_counts_only_surviving_original_carriers(self):
        self.vm.execute("""
        local run=assert(start({row(a,b),row(c,d)}))
        run.nextScreen='final_confirm'
        assert(D.tick(run,api,1,'room','final_confirm',1)=='submitted')
        local child=mon('9','birth');child.plus=1
        raw.monsters={c,d,e,child}
        assert(D.tick(run,api,1,'room','outside',2)=='born')
        local cur=J.open(file)
        local p={thresholds={x=3}} -- two parents return one x, net cost one
        local r=assert(cur:inspect(raw,p))
        assert(r.completed==1 and r.remainingOriginalStock.x==3 and #r.pairs==0)
        local remaining=row(c,d)
        assert(B.prepare({remaining},raw,'room',p)) -- a separately authorized fresh batch
        assert(not B.prepare({remaining},raw,'room',p,r.remainingOriginalStock))
        local synthetic=assert(B.prepare({remaining},raw,'room',p))
        assert(not D.start(synthetic,raw,'room',3,J.open(file),{resuming=true}))
        p.thresholds.x=1
        local rawPlan=assert(B.prepare({remaining},raw,'room',p))
        assert(D.start(rawPlan,raw,'room',4,J.open(file),{resuming=true}))
        local back=J.open(file):inspect(raw,p)
        assert(back.remainingOriginalStock.x==3 and #back.pairs==1)
        """)

    def test_spent_exact_parents_not_mixed_and_partial_confirmation_keeps_other_rows(self):
        self.vm.execute("""
        assert(not see().enabled)
        local run=assert(start({spend(),row(c,d)},{mode='target',target='t',copies=2}))
        assert(D.tick(run,api,1,'room','parents_and_child',1)=='points_allocated')
        local status=see()
        assert(status.spent==1 and status.pending==1 and #status.pairs==2)
        assert(status.spentIds['1'] and status.spentIds['2'] and status.mode=='target' and status.target=='t')
        assert(not start({spend()},{resuming=true}))
        assert(not start({row(a,c)},{resuming=true}))
        local second=assert(start({row(c,d)},{resuming=true,mode='target',target='t',copies=2}))
        local after=see()
        assert(#after.pairs==2 and after.spent==1 and after.pending==1 and not after.mixed)
        local first=row(a,b);first.skillPoints[1]=22
        local third=assert(start({first},{resuming=true,mode='target',target='t',copies=2}))
        local before=see()
        assert(before.spent==1 and a.skills[1].points==22 and a.unspent==8)
        api.confirm=function() return false,'waiting',nil,'wait' end
        third.nextScreen='final_confirm'
        assert(D.tick(third,api,1,'room','final_confirm',1)=='wait_final')
        assert(see().spent==1)
        """)

    def test_interrupted_automatic_placement_is_counted_only_for_exact_receipt(self):
        self.vm.execute("""
        local run=assert(start({row(a,b),row(c,d)}))
        run.nextScreen='final_confirm'
        assert(D.tick(run,api,1,'room','final_confirm',1)=='submitted')
        local child=mon('9','birth')
        child.plus,child.party,child.protected=1,true,true
        raw.monsters={c,d,e,child}
        local status=see()
        assert(status.completed==1 and status.uncertain==0 and #status.pairs==1)
        assert(status.pairs[1].a==c.id and status.pairs[1].b==d.id)
        child.reserve=true
        assert(see().uncertain==1)
        child.party=false
        assert(see().completed==1)
        child.id='10'
        assert(see().uncertain==1)
        child.id='9'; child.skills[1].points=21
        assert(see().uncertain==1)
        """)

    def test_unknown_commit_not_repeated_and_verified_receipt_only(self):
        self.vm.execute("""
        local run=assert(start({row(a,b),row(c,d)}))
        run.nextScreen='final_confirm'
        api.confirm=function() error('interrupted after dispatch') end
        assert(D.tick(run,api,1,'room','final_confirm',1)=='stopped')
        local status=see()
        assert(status.uncertain==1 and #status.pairs==1 and status.pairs[1].a=='3')
        assert(status.held['1'] and not start({row(a,b)}))
        local nextRun=assert(start({row(c,d)},{resuming=true}))
        nextRun.nextScreen='final_confirm'
        api.confirm=function() return true,nil,'9' end
        assert(D.tick(nextRun,api,1,'room','final_confirm',2)=='submitted')
        local child=mon('9','birth'); child.plus=1;raw.monsters={a,b,e,child}
        local s=see()
        assert(s.completed==1 and s.uncertain==1 and #s.pairs==0)
        child.skills[1].points=21
        assert(see().completed==0 and see().uncertain==2)
        child.skills[1].points=20
        assert(D.tick(nextRun,api,1,'room','outside',3)=='done')
        child.skills[1].points=21
        assert(see().completed==1 and see().uncertain==1)
        """)

    def test_completed_child_can_be_a_parent_in_a_later_confirmed_batch(self):
        self.vm.execute("""
        local run=assert(start({row(a,b),row(c,d)}))
        run.nextScreen='final_confirm'
        assert(D.tick(run,api,1,'room','final_confirm',1)=='submitted')
        local first=mon('9','birth'); first.plus=1
        raw.monsters={c,d,e,first}
        assert(D.tick(run,api,1,'room','outside',2)=='born')
        local job=assert(B.prepare({row(first,e)},raw,'room',{maxPlus=1}))
        local nextRun=assert(D.start(job,raw,'room',3,J.open(file)))
        nextRun.nextScreen='final_confirm'
        api.confirm=function() return true,nil,'10' end
        assert(D.tick(nextRun,api,1,'room','final_confirm',4)=='submitted')
        local second=mon('10','birth'); second.plus=2
        raw.monsters={c,d}
        assert(see().foreign) -- disappearance alone is insufficient
        raw.monsters={c,d,second}
        local s=see()
        assert(not s.foreign and s.completed==2 and #s.pairs==1 and s.pairs[1].a==c.id)
        assert(D.tick(nextRun,api,1,'room','outside',5)=='done')
        s=see()
        assert(not s.foreign and s.completed==2 and #s.pairs==1)
        assert(start({row(c,d)},{resuming=true}))
        """)

    def test_foreign_slot_reused_parent_ids_and_save_rollback_do_not_resume(self):
        self.vm.execute("""
        local run=assert(start({row(a,b),row(c,d)}))
        raw.saveKey='slot2'; assert(see().foreign and #see().pairs==0); raw.saveKey='slot1'
        e.kind='unrelated'; assert(see().foreign and #see().pairs==0); e.kind='anchor'
        e.level=18; a.level=19; raw.monsters[6]=mon('new','recruit')
        local s=see(); assert(not s.foreign and #s.pairs==2 and s.changed==1)
        raw.registered.alpha=nil; assert(see().foreign)
        raw.registered.alpha=true; a.level=14; raw.monsters[6]=nil
        local nextRun=assert(start({row(a,b)},{resuming=true})); nextRun.nextScreen='final_confirm'
        assert(D.tick(nextRun,api,1,'room','final_confirm',1)=='submitted')
        local child=mon('9','birth'); child.plus=1; raw.monsters={c,d,e,child}
        assert(D.tick(nextRun,api,1,'room','outside',2)=='done' and see().completed==1)
        raw.monsters={a,b,c,d,e}
        assert(see().foreign and #see().pairs==0)
        """)

    def test_checkpoint_errors_stop_before_spending_and_before_submit(self):
        self.vm.execute("""
        local log={}
        local broken={begin=function() return true end,event=function(_,i,phase)
            log[#log+1]=phase; return false,'disk full'
        end}
        local job=assert(B.prepare({spend()},raw,'room'))
        local run=assert(D.start(job,raw,'room',0,broken))
        local steps=0;api.allocate=function() steps=steps+1 end;api.confirm=api.allocate
        assert(D.tick(run,api,1,'room','parents_and_child',1)=='stopped' and steps==0)
        local job2=assert(B.prepare({row(a,b)},raw,'room'))
        local run2=assert(D.start(job2,raw,'room',0,broken));run2.nextScreen='final_confirm'
        assert(D.tick(run2,api,1,'room','final_confirm',1)=='stopped' and steps==0)
        assert(log[1]=='allocating' and log[2]=='submitting')
        """)

    def test_mixed_objectives_preserve_other_pairs_and_report_mode(self):
        self.vm.execute("""
        local m=mon('6','f');raw.monsters[6]=m
        assert(start({row(a,b),row(c,d)},{mode='target',target='t',copies=2}))
        assert(start({row(a,m)},{mode='cleanup'}))
        local s=see()
        assert(s.mixed and s.mode=='cleanup' and s.target=='' and #s.pairs==2)
        assert(s.pairs[2].a=='3' and s.pairs[2].b=='4')
        """)

    def test_torn_event_does_not_unlock_uncertain_pair(self):
        self.vm.execute("assert(start({row(a,b),row(c,d)}))")
        slot=Path(str(self.base)+".2")
        with slot.open("ab") as file:
            file.write(b"T\t1\t1\tsubmit")
        self.vm.execute("""
        local s=see(); assert(s.damaged and s.held['1'] and #s.pairs==0)
        assert(not start({row(a,b)}))
        assert(start({row(c,d)}))
        assert(see().held['1'] and #see().pairs==1)
        """)

    def test_explicit_discard_recovers_unreadable_records_and_disables_stale_writer(self):
        self.vm.execute("""
        run=assert(start({row(a,b),row(c,d)}))
        assert(j:discard())
        assert(not see().enabled and a.unspent==10)
        assert(not run.journal:event(1,'submitting'))
        """)
        Path(str(self.base)+".1").write_bytes(b"broken")
        Path(str(self.base)+".2").write_bytes(b"other-broken")
        self.vm.execute("""
        assert(not J.open(file):inspect(raw))
        assert(j:discard() and not see().enabled)
        assert(start({row(a,b)}) and #see().pairs==1)
        """)

    def test_changed_save_and_special_characters_round_trip_in_new_vm(self):
        self.vm.execute("""
        a.kind='space\tand%escape'; a.nickname='nickname with tab\t'
        assert(start({row(a,b)}))
        """.replace("space\t","space\\t").replace("tab\t","tab\\t"))
        fresh=LuaRuntime()
        fresh.globals().scripts=SYNTH_SCRIPTS.as_posix()
        fresh.globals().file=self.base.as_posix()
        fresh.execute("""
        package.path=scripts..'/?.lua;'..package.path
        local j=require('resume_journal').open(file)
        local state=assert(j:load())
        assert(#state.rows==1 and state.rows[1].beforeA:find('space',1,true))
        """)

if __name__=="__main__":
    unittest.main()
