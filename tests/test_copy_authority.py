"""New-copy intent, completed records and exact automatic training recipients."""
import unittest

import test_completed_points


class CopyAuthority(unittest.TestCase):
    def setUp(self):
        test_completed_points.CompletedPointsTests.setUp(self)
        self.vm.execute(r"""
            editor=require('build_view')
            prefs=require('synthesis_settings').open(path)
            book=P.targetNature(goalD.focus)
            function duplicate(m)
                local t={}
                for k,v in pairs(m) do t[k]=type(v)=='table' and duplicate(v) or v end
                return t
            end
            local original=duplicate(body)
            function twins(reverse,manual)
                body=duplicate(original)
                body.favorite,body.unspent=true,1
                twin=duplicate(body)
                twin.id,twin.pairIdentity='02','13'
                raw.monsters=reverse and {twin,body} or {body,twin}
                assert(ledger:bind(raw) and ledger:add(body,goalD))
                if manual then assert(ledger:add(twin)) else assert(ledger:add(twin,goalD)) end
                assert(body.completionToken~=twin.completionToken)
            end
            function request(selected,report)
                local status,b=editor.optimize({},'freshBuild',1,{goalD},raw,report,selected,db)
                assert(status=='save')
                assert(not R.match(b,raw.monsters)[1] and not b[1].rework)
                for _,m in ipairs(raw.monsters) do
                    assert(b[1].redo[m.completionToken] and m.completed and not S.flags(m,p))
                end
                return b
            end
            function reload(goals)
                local previous=assert(prefs:read())
                local saved=assert(prefs:setBuilds(goals,previous.generation,db))
                restart()
                local loaded=assert(prefs:read())
                assert(loaded.generation==previous.generation+1 and loaded.generation==saved.generation)
                return loaded
            end
            function train(options,stock)
                local calls={}
                local bag={S=stock,[book]=stock}
                function bridge.invoke(op,wire)
                    assert(op=='roster_completed_points')
                    calls[#calls+1]=assert(wire:match('\n(%x+),'))..'/sp'
                    return true
                end
                function bridge.items(now,m)
                    assert(now==raw and ledger:verified(m))
                    return duplicate(bag)
                end
                function bridge.useItem(now,m,key)
                    assert(now==raw and ledger:verified(m) and bag[key]>0)
                    calls[#calls+1]=m.id..(key==book and '/book' or '/size')
                    bag[key]=bag[key]-1
                    raw=duplicate(now)
                    for _,after in ipairs(raw.monsters) do
                        if after.id==m.id then
                            if key==book then after.personality=key else after.size=key end
                            after.pairIdentity=m.pairIdentity..'1'
                        end
                    end
                    if onRead then onRead() end
                    return true,'ok'
                end
                local live,why=require('training_items').train(raw,ledger,db,options,log,nil,function() return raw end)
                return table.concat(calls,','),live,why
            end
            function checkTrain(options,stock,expected)
                local calls,live,why=train(options,stock)
                assert(live==raw,tostring(why))
                assert(calls==expected,calls..' instead of '..expected)
            end
        """)

    def test_anonymous_restart_cannot_pick_a_twin_to_protect(self):
        for reverse in (False, True):
            for report in ("nil", "{{body='missing'}}", "{{body='02'}}"):
                with self.subTest(reverse=reverse, report=report):
                    self.vm.globals().reverse = reverse
                    self.vm.execute("""
                        twins(reverse)
                        local b=request(nil,""" + report + """)
                        b[2]=duplicate(goalD)
                        local s=reload(b)
                        local bound={builds=s.builds,buildMaxPlus=true,maxPlus=99,minLevel=10}
                        R.setCaps(bound,db)
                        S.bindBuilds(bound,raw.monsters,raw)
                        assert(bound.buildLocks['01']==2)
                        checkTrain(s,1,'01/sp,02/sp,01/size,01/book')
                        checkTrain(s,1,'02/size,02/book')
                        checkTrain(s,1,'')
                    """)

    def test_explicit_selection_survives_swap_reload_and_repeated_click(self):
        for reverse in (False, True):
            with self.subTest(reverse=reverse):
                self.vm.globals().reverse = reverse
                self.vm.execute("""
                    twins(reverse)
                    local b=request({bodyId='02',reworkToken=twin.completionToken},{{body='01'}})
                    b[2]=duplicate(goalD)
                    local _,swapped=editor.action({},'buildSwap',{from=1,slot=4},nil,b,db)
                    local s=reload(swapped)
                    local _,again=editor.optimize({},'freshBuild',4,s.builds,raw,nil,nil,db)
                    s=reload(again)
                    assert(s.builds[4].fresh==twin.completionToken)
                    checkTrain(s,2,'01/sp,01/size,01/book')
                    checkTrain(s,2,'')
                """)

    def test_exclusion_alone_manual_lock_and_stale_identity_cannot_spend(self):
        self.vm.execute("""
            twins(false,true)
            local b=request()
            checkTrain(reload(b),2,'')
            b[2]=duplicate(goalD)
            local s=reload(b)
            body.completionUnverified=true
            checkTrain(s,2,'')
            restart()
            body.completionToken=twin.completionToken
            checkTrain(s,2,'')
            restart()
            body.pairIdentity=nil
            checkTrain(s,2,'')
            body.pairIdentity='14'
            body.reserve=true
            s.buildAutoPoints=false
            checkTrain(s,2,'01/book')
            body=ledger.live['01']
            body.reserve=false
            s.buildAutoPoints,s.buildAutoSize=true,false
            checkTrain(s,2,'01/sp')
        """)

    def test_real_uid_order_and_replaced_individual_after_first_item(self):
        self.vm.execute("""
            twins(false)
            body.id,twin.id='10','f'
            assert(ledger:bind(raw) and ledger:add(body,goalD) and ledger:add(twin,goalD))
            local b=request()
            b[2]=duplicate(goalD)
            local s=reload(b)
            function onRead()
                local replaced=raw.monsters[2]
                replaced.grandparents[1]='Q'
                replaced.pairIdentity='fc'
            end
            local calls,live,why=train(s,2)
            assert(calls=='f/sp,10/sp,f/size',calls)
            assert(not live and why=='uncertain')
        """)

    def test_archive_links_and_saved_progress_do_not_promote_a_set_representative(self):
        self.vm.execute("""
            twins(true)
            local b=request()
            local key=b[1].fresh
            b[1].copySource,b[1].copyCost='0123456789abcdef',45
            local s=reload(b)
            local target=require('completed_view').anotherTarget
            for _,m in ipairs(raw.monsters) do
                assert(target(raw,ledger.records,db,s.builds,p,m)==2)
            end
            assert(s.builds[1].exclusionsOnly and s.builds[1].copyCost==45)
            local _,again=editor.optimize({},'freshBuild',1,s.builds,raw,nil,nil,db)
            s=reload(again)
            assert(s.builds[1].fresh==key and s.builds[1].exclusionsOnly and not s.builds[1].copyCost)
            local bad=duplicate(s.builds)
            bad[1].fresh=body.completionToken==key and twin.completionToken or body.completionToken
            assert(not prefs:setBuilds(bad,s.generation,db))
            assert(not prefs:quota('@settings.exclusionsOnly.1.'..key,1,nil,s.generation))
            assert(not editor.optimize({},'freshBuild',1,s.builds,raw,nil,
                {bodyId=body.id,reworkToken=twin.completionToken},db))
            local _,selected=editor.another({},1,s.builds,s.builds[1],body,raw,db)
            s=reload(selected)
            assert(not s.builds[1].exclusionsOnly and target(raw,ledger.records,db,s.builds,p,body)==1)
            assert(target(raw,ledger.records,db,s.builds,p,twin)==2)
        """)

    def test_empty_restart_is_a_new_generation_of_the_same_ordinary_goal(self):
        self.vm.execute("""
            local first=reload({goalD})
            local empty={monsters={}}
            local status,goals=editor.optimize({},'freshBuild',1,first.builds,empty,nil,nil,db)
            assert(status=='save' and not goals[1].redo and not goals[1].fresh)
            local again=reload(goals)
            assert(again.generation==first.generation+1)
            local function outcome(settings)
                local p=require('synthesis_settings').policy(settings,db,index,{})
                local rows,s=scan({a,b},p.builds,p)
                local row=assert(rows[1])
                return table.concat({row.a,row.b,row.species,s.buildReport[1].status},'/')
            end
            assert(outcome(first)==outcome(again))
        """)
