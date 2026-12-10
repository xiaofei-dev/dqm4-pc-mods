"""Legacy species lists must not restrict execution. Live protections still apply."""
import unittest

import test_resume_journal


class SpeciesKeepExecutionTests(unittest.TestCase):
    setUp = test_resume_journal.ResumeJournalTests.setUp

    def test_legacy_species_lists_allow_new_offspring_in_first_pair_and_batch(self):
        self.vm.execute("""
            local policy={keptSpecies={a=true,c=true}}
            local function pair(x,y,kind)
                local r=row(x,y); r.species=kind; return r
            end
            for _,r in ipairs({pair(a,b,'other'),pair(b,a,'b'),pair(a,c,'a'),pair(c,a,'c')}) do
                assert(B.prepare({r},raw,'room',policy))
                assert(B.prepare({row(d,e),r},raw,'room',policy))
            end
            local r=pair(a,c,'other')
            local good=assert(B.prepare({r},raw,'room',policy))
            assert(B.confirm(good,raw,'room'))
            assert(B.advance(good,raw,'room',1,function(entry)
                assert(entry.species=='other'); return true,nil,'new'
            end))
            raw.monsters={b,d,e,mon('new','other')}
            assert(B.advance(good,raw,'room',2) and good.state=='done')
            raw.monsters={a,b,c,d,e}; a.favorite=true; a.protected=true
            assert(not B.prepare({r},raw,'room',policy))
            a.favorite=false; a.party=true
            assert(not B.prepare({r},raw,'room',policy))
            a.party=false; a.protected=false
            policy.thresholds={x=5}
            assert(not B.prepare({r},raw,'room',policy))
        """)

    def test_full_confirmation_precedes_backup_and_first_pair(self):
        self.vm.execute("""
            local r=row(c,d); r.species='c'
            local job=assert(B.prepare({row(a,b),r},raw,'room',{keptSpecies={c=true}}))
            c.favorite,c.protected=true,true
            local starts=0
            local sink={begin=function() starts=starts+1; return true end}
            assert(not D.start(job,raw,'room',0,sink))
            assert(starts==0 and job.state=='stopped')
        """)

    def test_recheck_before_spending_and_again_before_native_submit(self):
        self.vm.execute("""
            local function confirmed()
                local r=spend(); r.species='a'
                local job=assert(B.prepare({r},raw,'room',{keptSpecies={a=true}}))
                return assert(D.start(job,raw,'room',0))
            end
            local dvr=confirmed()
            a.favorite,a.protected=true,true
            assert(D.tick(dvr,api,1,'room','parents_and_child',1)=='stopped')
            assert(a.unspent==10 and b.unspent==10)
            a.favorite,a.protected=nil,false
            dvr=confirmed()
            assert(D.tick(dvr,api,1,'room','parents_and_child',1)=='points_allocated')
            assert(a.unspent==8 and b.unspent==8)
            assert(D.tick(dvr,api,1,'room','parents_and_child',2)=='child_submitted')
            assert(D.tick(dvr,api,1,'room','skills',3)=='skills_selected')
            local submissions=0
            api.confirm=function() submissions=submissions+1; return true end
            b.favorite,b.protected=true,true
            assert(D.tick(dvr,api,1,'room','final_confirm',4)=='stopped' and submissions==0)
        """)

    def test_old_journal_repreviews_permitted_parents_under_current_rules(self):
        self.vm.execute("""
            assert(start({row(a,b),row(c,d)}))
            local policy={keptSpecies={a=true,c=true,d=true}}
            local recovery=J.open(file)
            local report=assert(recovery:inspect(raw,policy))
            assert(#report.pairs==2 and report.pairs[1].a==a.id and report.pairs[2].a==c.id)
            local legal=assert(B.prepare({row(a,b),row(c,d)},raw,'room',policy,report.remainingOriginalStock))
            assert(D.start(legal,raw,'room',1,recovery,{resuming=true}))
            local reopened=assert(J.open(file):inspect(raw,policy))
            assert(#reopened.pairs==2 and reopened.pairs[1].a==a.id and reopened.pairs[2].a==c.id)
        """)
