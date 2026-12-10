"""Exercise the backup gate and merge receipts without touching a live save."""
import unittest

from lupa.lua54 import LuaRuntime


from mod_paths import SYNTH_SCRIPTS as SCRIPTS


class BackupTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SCRIPTS.as_posix()
        self.vm.execute(r"""
            package.path=scripts..'/?.lua;'..package.path
            Backup=require('batch_backup')
            require('synth_locale').set('en')
            writes={}
            events={}
            raw={monsters={{id='a',kind='slime',nickname='=x\ty',level=20,plus=0,unspent=10,
                            skills={{id='hp',points=4}}},
                           {id='b',kind='egg',nickname='é',skills={}}}}
            job={rows={{a='a',b='b',species='dragon',cost=6,skills={'hp'},skillPoints={10},
                        allocation={a={unspent=10,skills={{id='hp',points=4,add=6}}}}}}}
            db={species={slime={name='Slime'},egg={name='Egg'},dragon={name='龍'}},skills={hp={name='HP II'}}}
            journal={begin=function() writes[#writes+1]='begin'; return not rejectJournal,'journal rejected' end,
                     event=function(_,i,phase) events[#events+1]=phase; return not failJournal,'event rejected' end}
            function native(input)
                writes[#writes+1]=input
                if input:find('stage\n',1,true)==1 then
                    if failStage then return nil,'busy' end
                    return 'batchid'
                elseif input:find('history\n',1,true)==1 then
                    if failOpenHistory then return nil,'storage' end
                    return 'historyid'
                end
                if input=='publish\nbatchid' and failPublish then return nil,'storage' end
                if input:find('event\n',1,true)==1 and failHistory then return nil,'receipt' end
                return 'ok'
            end
            function open() return Backup.journal(journal,db,native) end
        """)

    def test_confirmed_snapshot_then_publish_and_record_real_birth(self):
        self.vm.execute(r"""
            local p=open()
            assert(p:begin(job,raw,{}))
            local plan=writes[1]
            assert(plan:find('pair\t1\ta\tb\tdragon\t龍\t6',1,true))
            assert(plan:find('parent_talent\t1\ta\thp\tHP II\t4',1,true))
            assert(plan:find('invest\t1\ta\thp\tHP II\t6',1,true))
            assert(plan:find("Slime\t'=x%09y",1,true))
            assert(writes[2]=='begin' and writes[3]=='publish\nbatchid')
            assert(p:event(1,'submitting') and p:event(1,'born','child',{kind='dragon'}))
            assert(writes[5]=='event\nbatchid\nevent\t1\tborn\tchild\tdragon\t龍')
            assert(p:finish('done'))
            assert(writes[6]=='finish\nbatchid\nend\tdone\t')
            assert(p:finish('interrupted') and #writes==6)
        """)

    def test_failed_snapshot_cannot_touch_journal_or_start_batch(self):
        self.vm.execute(r"""
            failStage=true
            local p=open()
            local ok,reason=p:begin(job,raw,{})
            assert(not ok and reason:find('Wait',1,true) and #writes==1)
            assert(p:finish('stopped') and #writes==1)
        """)

    def test_only_explicit_false_skips_staging_and_retains_the_full_history_protocol(self):
        self.vm.execute(r"""
            local p=open()
            assert(p:begin(job,raw))
            local stage=writes[1]
            assert(stage:match('^stage\n') and p:finish('done'))
            for _,value in ipairs({true,0,'false',false}) do
                writes={}
                local q=open()
                assert(q:begin(job,raw,{autoBackup=value}))
                local skip=value==false
                local id=skip and 'historyid' or 'batchid'
                assert(writes[1]==(skip and 'history\n' or 'stage\n')..stage:sub(7))
                assert(writes[2]=='begin' and writes[3]=='publish\n'..id)
                assert(q:event(1,'submitting') and q:event(1,'born','child',{kind='dragon'}))
                assert(writes[4]:find('event\n'..id..'\nevent\t1\tsubmitting',1,true)==1)
                assert(writes[5]=='event\n'..id..'\nevent\t1\tborn\tchild\tdragon\t龍')
                assert(q:finish('done') and q:finish('interrupted'))
                assert(#writes==6 and writes[6]=='finish\n'..id..'\nend\tdone\t')
            end
        """)

    def test_backup_off_history_errors_fail_closed_without_falling_back_to_a_snapshot(self):
        self.vm.execute(r"""
            local p=open()
            local options={autoBackup=false}
            failOpenHistory=true
            local ok,why=p:begin(job,raw,options)
            assert(not ok and why:find('history',1,true),why)
            assert(p:finish('stopped') and #writes==1 and writes[1]:match('^history\n'))
            failOpenHistory=false
            assert(p:begin(job,raw,options) and writes[4]=='publish\nhistoryid')
            failHistory=true
            ok,why=p:event(1,'submitting')
            assert(not ok and why:find('history',1,true) and events[1]=='submitting')
            assert(p:finish('stopped',why) and writes[6]:match('^finish\nhistoryid\n'))
            for _,req in ipairs(writes) do assert(not req:match('^stage\n')) end
        """)

    def test_rejected_journal_or_publish_aborts_staging(self):
        self.vm.execute(r"""
            rejectJournal=true
            local p=open()
            local ok,why=p:begin(job,raw,{})
            assert(not ok and why=='journal rejected' and writes[3]=='abort\nbatchid')
            writes={};rejectJournal=false;failPublish=true
            ok,why=p:begin(job,raw,{})
            assert(not ok and why:find('backup',1,true) and writes[4]=='abort\nbatchid')
        """)

    def test_unwritable_receipt_stops_submissions_and_born_is_reported(self):
        self.vm.execute(r"""
            local p=open()
            assert(p:begin(job,raw,{}))
            failHistory=true
            local ok,why=p:event(1,'submitting')
            assert(not ok and why:find('history',1,true))
            failHistory=false;failJournal=true
            local before=#writes
            ok,why=p:event(1,'spent')
            assert(not ok and why=='event rejected' and #writes==before)
            ok,why=p:event(1,'born','child',{kind='dragon'})
            assert(not ok and writes[#writes]:find('born\tchild',1,true))
            assert(p:finish('interrupted','storage\tfull'))
            assert(writes[#writes]:find('storage%09full',1,true))
        """)
