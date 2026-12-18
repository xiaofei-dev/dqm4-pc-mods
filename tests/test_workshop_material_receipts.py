"""A workshop preview can replace field work, without recording a birth."""

import unittest

import test_seed_band_flow
import test_seed_carrier


class MaterialReceipts(unittest.TestCase):
    def setUp(self):
        test_seed_band_flow.SeedBandFlowTests.setUp(self)
        self.vm.execute("""
            _,search,rows=rescan(a,d)
            raw.pairSession='live'
            scout=require('scout_builds')
            evidence=require('build_receipts')
            route={field=true,buildPolicy=search.policy}
            original={[a.id]=metal,[d.id]=donor}
            function collect(selected,reports,source,claims)
                local sections={}
                claims=claims or {}
                scout.append(raw,db,search.policy,source or {},selected,claims,sections,false,reports,index)
                return sections[1] and sections[1].members or {},claims
            end
            function finish(list)
                for _,x in ipairs(list) do if x.seedFinish then return x end end
            end
        """)

    def test_checked_shortcut_survives_field_refresh_without_parent_items(self):
        self.vm.execute("""
            local note={brief='stale',detail='stale'}
            local list,claims=collect(rows,search.buildReport,nil,{savedAdvice={[a.id]=note,[d.id]=note}})
            local direct=assert(finish(list))
            assert(#list==1 and direct.action:find('Ready this batch') and direct.reason=='Metal × Donor')
            assert(direct.nextPair and not direct.adjustment and not claims.itemAdvice and not claims.parentAdvice)
            assert(not direct.seedSize and not direct.seedNature and direct.uid==a.id and direct.mateUid==d.id)
            assert(not next(search.policy.buildLocks or {}) and not a.completed and not d.completed)
            local r=claims.checkedBuilds[1]
            assert(#r.materials==2 and r.finish.a==a.id and r.finish.b==d.id and not r.finish.required)
            -- No selected rows, no parent action and no inventory in the cached field view.
            local checked=evidence.checkedBuilds(search,route,original)
            assert(checked[1].finish and finish(collect({},checked,route)))
            assert(not finish(collect({},search.buildReport))) -- user deselected the pair
            assert(not finish(collect({{buildSlot=1,a=d.id,b='other',species=metal}},search.buildReport)))
            assert(not finish(collect({},checked,{})))
        """)

    def test_shopping_reprices_the_checked_finish_without_reviving_a_spare(self):
        self.vm.execute("""
            local tracker=require("scout_tracker")
            local tasks=require("scout_tasks")
            local read,carry=tasks.read
            tasks.read=function(...) carry=select(11,...) end
            tracker.command("refresh",true,nil,nil,nil,db,false,function() end)
            tasks.read=read
            assert(type(carry)=="function")
            local list,claims=collect(rows,search.buildReport)
            local p=search.policy
            local old=setmetatable({reworkItems={materialItems={L=1}}},{__index=p})
            local before={policy=old,raw=raw,db=db,prefsGeneration=42,
                wantedRoute={field=true,goals={},buildPolicy=old}}
            tracker.remember({search=before,rows={}},
                {scoutClaims=claims,routeNotice={scouting=true,sections={{members=list}}}},false)
            local function after(locks)
                local fresh={field=true,generation=42,blocked={}}
                carry({raw=raw,wantedRoute=fresh,policy=p},locks or {})
                return finish(collect({},fresh.checkedBuilds or {},fresh))
            end
            assert(after(), "restocking lost the eligible pair")
            assert(not after({[d.id]=true}), "held parent leaked into the finish")
            d.completed=true
            assert(not after(), "completed parent leaked into the finish")
            d.completed=nil
            assert(after(), "eligible pair was not restored")
            a.baseStats[2]=832
            assert(not after(), "stale stat proof survived")
        """)

    def test_talents_alone_do_not_prove_a_shortcut(self):
        self.vm.execute("""
            local checked=evidence.checkedBuilds(search,route,original)
            assert(finish(collect({},checked,route)))
            -- One additional seed crosses the verified ceiling of 16.
            a.baseStats[2]=832
            assert(not finish(collect({},checked,route)))
            assert(not finish(collect(rows,search.buildReport)))
            a.baseStats[2]=837
            d.completed=true
            assert(not finish(collect({},checked,route)))
            d.completed=nil
            search.buildReport[1].progress={before=40,after=24}
            assert(not finish(collect(rows,search.buildReport)))
            local mismatch={field=true,buildPolicy={builds={goal(metal,'a','b','c')},
                buildMaxPlus=true,buildCaps=p.buildCaps,buildSeedMode='best'}}
            local changed=mismatch.buildPolicy.builds[1]
            changed.size,changed.focus,changed.secondary,changed.fresh='S',2,5,'other request'
            assert(not evidence.checkedBuilds(search,mismatch,original))
        """)


class ParallelTraining(unittest.TestCase):
    def setUp(self):
        test_seed_carrier.SeedCarrier.setUp(self)
        self.vm.execute("""
            young=trained('005',mate,'S','普通','other','extra')
            young.level=40
            live=snapshot(young,spare,weak).policy
            task,held=steps.task(live,1,db,raw,false,{body,young})
            assert(task.uid==young.id and task.threshold==100 and task.seedSlot==1)
            row={buildSlot=1,a=spare.id,b=weak.id,species=target}
            report={seedTask=task,held=held,pair={a=row.a,b=row.b,species=row.species,final=false}}
            function collect()
                local sections,claims={},{savedAdvice={[young.id]={brief='stale',detail='stale'}}}
                require('scout_builds').append(raw,db,live,{},{row},claims,sections,false,{report},index)
                return sections[1] and sections[1].members or {},claims
            end
        """)

    def test_other_material_step_does_not_hide_or_mutate_checked_training(self):
        self.vm.execute("""
            local before=task.text
            local list,claims=collect()
            assert(#list==1 and list[1].uid==young.id and list[1].adjustment)
            assert(not list[1].action:find('stale') and not list[1].action:find('100'))
            assert(claims.parentAdvice[young.id] and not claims.itemAdvice)
            local saved=claims.checkedBuilds[1].seedTask
            assert(saved~=task and saved.mode=='training' and saved.threshold==100)
            assert(saved.seedSize=='L' and saved.seedNature=='積極的' and saved.seedSlot==1)
            assert(task.mode=='training' and task.text==before and not task.adjustment)
        """)

    def test_completed_busy_and_unverified_uids_never_get_parent_instructions(self):
        self.vm.execute("""
            for _,flag in ipairs({'completed','completionUnverified','protected'}) do
                young[flag]=true
                local _,claims=collect()
                assert(not claims.parentAdvice and not claims.checkedBuilds)
                young[flag]=false
            end
            row.a=young.id
            local _,claims=collect()
            assert(not claims.parentAdvice and not claims.checkedBuilds)
            row.a=spare.id
            live.buildLocks={[body.id]=1}
            _,claims=collect()
            assert(not claims.parentAdvice and not claims.checkedBuilds)
        """)
