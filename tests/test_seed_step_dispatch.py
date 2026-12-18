"""Seed route carriers must survive F9 and native request serialization."""
import unittest

import test_seed_carrier


class SeedStepDispatch(unittest.TestCase):
    def setUp(self):
        test_seed_carrier.SeedCarrier.setUp(self)
        self.vm.execute(r"""
            driver=require('batch_driver')
            root={GetFullName=function() return 'Room' end}
            screen='parents_and_child'
            package.loaded.room_view={stageForRoot=function() return screen end}
            package.loaded.mating_controller=nil
            sent={}
            -- Exercise the real wire encoders. Only the final DLL calls
            -- and the game's readback are simulated.
            package.loadlib=function(_,symbol)
                local action=assert(symbol:match('^mating_(.+)$'))
                return function(wire)
                    sent[#sent+1]=action
                    if action=='allocate' then
                        assert(wire:find('\n'..body.id..',896,61,100,100,62,0,0,63,0,0',1,true))
                        request=assert(wire:match('\n([^\n]+)\n'))
                        if loseReceipt then return nil end
                        body.skills[1].points,body.unspent=200,796
                        return 'allocated'
                    end
                    local plan=assert(wire:match('\n([^\n]+)$'))
                    if action=='parents' and not request then request=plan end
                    assert(request==plan)
                    return assert(({parents='child_submitted',skills='skills_selected',
                        confirm='submitted',post_birth='birth_finished'})[action])
                end
            end
            ctrl=require('mating_controller')
            ctrl.current=function() return {screen=screen,ready=true} end
            ctrl.finalReady=function() return true end
            ctrl.snapshot=function() return raw end
            ctrl.previewSkills=function()
                return {slots=3,skills={{id='a',points=100},{id='b',points=0},{id='c',points=0}}}
            end

            function setup(kind,donor,rank,cap,focus,secondary,size,limit)
                target,mate=kind,donor
                db.species[target]={name=kind,rank=rank==9 and 'X' or rank==6 and 'B' or 'C',innate='c'}
                db.species[mate]={name=mate,rank='F',innate='plain'}
                db.maxPoints.a=200
                body=trained('e002',kind,size,'普通','a','b','c')
                strong=trained('e001',donor,'L','積極的','other','extra')
                body.plus,body.unspent,body.skills[1].points=cap,896,100
                strong.unspent=200
                local build=goal(kind,'a','b','c')
                build.focus,build.secondary,build.size=focus,secondary,size
                p.maxPlus,p.builds,p.buildCaps=limit or 99,{build},{{key=kind,rank=rank,cap=cap}}
                sent,request,screen={},nil,'parents_and_child'
            end
            function prepare(output,step,reverse,spend)
                local ctx=snapshot(strong)
                local x,y=strong,body
                if reverse then x,y=y,x end
                local preview={a=x.id,b=y.id,species=output,seedStep=step,skills={'a','b','c'},
                    skillPoints={spend and 100 or 50,0,0},buildTarget=target,buildSlot=1,
                    buildFinal=false,buildRequired={a=true,b=true,c=true}}
                if spend then
                    preview.spend,preview.allocation=100,{}
                    for _,m in ipairs(raw.monsters) do
                        local entry={unspent=m.unspent,skills={}}
                        for i,t in ipairs(m.skills) do
                            entry.skills[i]={id=t.id,points=t.points,add=t.id=='a' and 100 or 0}
                        end
                        preview.allocation[m.id]=entry
                    end
                end
                return B.prepare({preview},raw,'room',ctx.policy,ctx.stock)
            end
            function start(job)
                local d=assert(driver.start(job,raw,'room',0))
                local row=job.rows[1]
                assert(B.recheck(job,raw) and row.policy.buildAnchor==body.id)
                assert(row.seedStep and row.intermediate and row.buildFinal==false)
                return d,row
            end
            function tick(d,stage,want)
                screen=stage
                local status,msg=driver.tick(d,ctrl,root,'room',stage,1)
                assert(status==want,tostring(status)..' '..tostring(msg))
            end
            -- Replay the 100-point first step with the carrier on either side.
            function timeMaster(reverse)
                setup('タイムマスター','アイアンタートル',5,35,2,5,'S')
                return start(assert(prepare(target,1,reverse,true)))
            end
        """)

    def test_both_parent_orders_allocate_before_selection_and_keep_the_same_request(self):
        self.vm.execute("""
            for _,reverse in ipairs({false,true}) do
                local d,row=timeMaster(reverse)
                tick(d,'parents_and_child','points_allocated')
                assert(body.unspent==796 and body.skills[1].points==200 and B.recheck(d.job,raw))
                tick(d,'parents_and_child','child_submitted')
                assert(request:find('/'..row.a..','..row.b..',',1,true) and not request:find('!'))
                tick(d,'skills','skills_selected')
                tick(d,'final_confirm','submitted')
                assert(ctrl.postBirth(nil,row,'ff',false)=='birth_finished')
                assert(table.concat(sent,',')=='allocate,parents,skills,confirm,post_birth')
            end
        """)

    def test_same_species_above_limit_only_authorizes_the_build_body(self):
        self.vm.execute("""
            setup('しんりゅう','スライムつむり',9,100,1,5,'S')
            local d,row=start(assert(prepare(target,4,true,false)))
            tick(d,'parents_and_child','child_submitted')
            assert(request:match('^@99:%d+/!1:e002:100/e002,e001,'),request)
            assert(#sent==1)
        """)

    def test_species_transfer_requires_an_ordinary_limit_and_the_right_step(self):
        self.vm.execute("""
            setup('スカルドン','ミステリドール',6,50,3,1,'L',50)
            local d,row=start(assert(prepare(mate,1,false,false)))
            tick(d,'parents_and_child','child_submitted')
            assert(request:match('^@50:%d+/e001,e002,') and not request:find('!'),request)
            row.seedStep=2
            assert(not ctrl.parents(root,row) and #sent==1)
            setup('スカルドン','ミステリドール',6,50,3,1,'L',49)
            assert(not prepare(mate,1,false,false))
            assert(#sent==0)
        """)

    def test_unverified_mate_wrong_slot_and_missing_talent_never_reach_the_game(self):
        self.vm.execute("""
            for _,damage in ipairs({
                function(r) r.policy.seedMate=nil end,
                function(r) r.policy.seedMate=body end,
                function(r) r.buildSlot=2 end,
                function(r) r.seedStep=0 end,
                function(r) r.seedStats='0' end,
                function(r) r.intermediate=false end,
                function(r) r.buildRequired.a=nil end,
                function(r) r.skills[1]='other' end,
            }) do
                local d,row=timeMaster(false)
                damage(row)
                local ok,_,status=ctrl.allocate(root,row)
                assert(not ok and status=='not_sent' and not ctrl.parents(root,row))
                assert(#sent==0 and body.unspent==896)
            end
        """)

    def test_measured_stats_are_rechecked_after_allocation(self):
        self.vm.execute("""
            local d,row=timeMaster(true)
            tick(d,'parents_and_child','points_allocated')
            assert(d.allocationIndex==1 and d.allocationStatus=='verified')
            strong.baseStats[1]=strong.baseStats[1]+1
            tick(d,'parents_and_child','stopped')
            assert(#sent==1 and sent[1]=='allocate' and d.spendIndex==1)
        """)

    def test_only_local_rejections_can_return_to_pending(self):
        self.vm.execute("""
            for _,uncertain in ipairs({false,true}) do
                local d,row=timeMaster(false)
                local checkpoints={}
                d.journal={event=function(_,i,phase)
                    assert(i==1)
                    checkpoints[#checkpoints+1]=phase
                    return true
                end}
                loseReceipt=uncertain
                if not uncertain then row.policy.seedMate=nil end
                tick(d,'parents_and_child','stopped')
                assert(d.allocationIndex==1)
                if uncertain then
                    assert(d.allocationStatus=='unverified')
                    assert(#sent==1 and d.spendIndex==1 and table.concat(checkpoints,',')=='allocating')
                else
                    assert(d.allocationStatus=='not_sent')
                    assert(#sent==0 and not d.spendIndex and table.concat(checkpoints,',')=='allocating,pending')
                end
            end
        """)
