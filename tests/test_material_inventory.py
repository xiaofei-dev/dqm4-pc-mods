"""Material adjustments use live surplus, independently of the final goal."""
import unittest

import test_material_training
import test_rework_inventory


class MaterialInventory(unittest.TestCase):
    def setUp(self):
        test_rework_inventory.LiveInventory.setUp(self)
        self.vm.execute("""
            local settings=require("synthesis_settings")
            b=p.builds[1]
            b.rework,b.redo,b.fresh=nil,nil,nil
            config={monsterConsent=true,buildMaxPlus=true,builds=p.builds,overrides={}}
            sample={nativeRoster=true,monsters=list,pairSession="live"}
            p=settings.policy(config,db,index,{})
            b=p.builds[1]
            profile={kind="Z",size="S",personality="普通",plus=70,parents={"D","P"},grandparents={}}
            function forecast(size,nature)
                local s,n=I.canMaterial(p,b,profile)
                assert(s==size and n==nature,tostring(s).." / "..tostring(n))
            end
        """)

    def test_enlarge_only_if_no_stat_is_worse_and_keep_final_goal(self):
        self.vm.execute("""
            local peak=require("build_peak")
            local map=p.buildFamilies
            assert(b.size=="S" and b.focus==6)
            local target=I.material(b,profile,map)
            assert(target~=b and target.focus==6 and target.size=="L")
            assert(b.size=="S" and profile.size=="S" and profile.personality=="普通")
            for _,kind in ipairs({"D","P","Q","Z","メタルスライム","タイムマスター"}) do
                profile.kind=kind
                local species=peak.catalogKey(kind,map)
                local greater,less=false,false
                for i=1,6 do
                    local score=peak.score(i,profile.parents,profile.grandparents,map)
                    local small=peak.limit(species,i,"S",70,score,"冷静")
                    local large=peak.limit(species,i,"L",70,score,"冷静")
                    if large>small then greater=true end
                    if large<small then less=true end
                end
                for _,size in ipairs({"S","L"}) do
                    profile.size=size
                    local t=I.material(b,profile,map)
                    assert(t.focus==b.focus and t.size==(greater and not less and "L" or size))
                end
            end
            profile.grandparents[1]="unknown"
            assert(profile.size=="L" and I.material(b,profile,map).size==b.size)
            assert(I.material(b,{},map).size==b.size)
        """)

    def test_normal_build_uses_only_verified_enabled_items(self):
        self.vm.execute("""
            assert(p.reworkItems and not p.materialItems)
            forecast()
            Stock.postgame=false
            I.scan(p,config,sample)
            assert(reads==1 and p.materialItems.L==2 and p.materialItems[key]==1)
            forecast("L",key)
            profile.party=true
            forecast(nil,key)
            profile.party,profile.reserve=false,true
            forecast(nil,key)
            profile.reserve,profile.personality=false,key
            forecast("L")
            profile.personality="普通"
            config.buildAutoNature=false
            I.scan(p,config,sample)
            forecast("L")
            config.buildAutoNature,config.buildAutoSize=true,false
            I.scan(p,config,sample)
            forecast(nil,key)
            config.monsterConsent=false
            I.scan(p,config,sample)
            assert(reads==3 and not p.materialItems)
            forecast()
            config.monsterConsent=true
            require("roster").items=function()error("stale")end
            I.scan(p,config,sample)
            assert(not p.materialItems)
            forecast()
        """)

    def test_reserve_other_finals_and_invalidate_cached_surplus(self):
        self.vm.execute("""
            p.builds[2]={species=b.species,focus=b.focus,size="L",skills=b.skills}
            Stock.L,Stock[key]=1,1
            I.scan(p,config,sample)
            -- Each goal sees the other final as needing the last book.
            forecast()
            assert(not p.reworkItems[1].nature and not p.reworkItems[2].nature)
            local copy=assert(require("parent_policy").copy(p))
            local q=copy.builds[2]
            local size,nature=I.canMaterial(copy,q,profile)
            assert(size=="L" and not nature)
            local old=p.reworkItems
            I.scan(p,config,sample)
            assert(I.same(old,p.reworkItems))
            Stock.L=2
            assert(copy.materialItems.L==1 and p.materialItems.L==1)
            I.scan(p,config,sample)
            assert(not I.same(old,p.reworkItems) and not I.same(p.reworkItems,old))
            forecast("L")
            Stock[key]=2
            I.scan(p,config,sample)
            forecast("L",key)
            local job={policy=copy,index=2,rows={{},{buildFinal=true,buildSlot=2}}}
            local held=I.pending(job)
            assert(held.L==1 and held[key]==1)
            assert(not next(I.pending(job,true)))
            Stock.L=0
            assert(I.valid(copy,sample,2,job))
            assert(Stock[key]==2 and Stock.S==1)
        """)

    def test_holds_follow_only_reviewed_finals_without_blocking_ordinary_slots(self):
        self.vm.execute("""
            p.builds[3]={species=b.species,focus=b.focus,size=b.size,skills=b.skills,fresh="1234567890abcdef"}
            I.scan(p,config,sample)
            assert(not p.reworkItems[1].nature and p.reworkItems[3].nature)
            local ordinary={buildFinal=true,buildSlot=1}
            local copy={buildFinal=true,buildSlot=3}
            local material={buildFinal=true,intermediate=true,buildSlot=3}
            local job={policy=p,index=1,rows={ordinary,copy}}
            assert(I.pending(job)[key]==1 and I.pending(job,true)[key]==1)
            job.index=2
            assert(I.pending(job)[key]==1)
            job.rows={copy,ordinary}
            assert(not next(I.pending(job)))
            job.rows={material,ordinary}
            assert(I.pending(job)[key]==1 and not next(I.pending(job,true)))
            job.rows={copy,material,ordinary}
            job.index=3
            -- A correct first child left the book in stock. The material
            -- cannot take that released copy ahead of the ordinary final.
            assert(I.pending(job)[key]==1 and not next(I.pending(job,true)))
            job.index=2
            job.rows={ordinary,material}
            assert(not next(I.pending(job)))
            job.index=1
            Stock[key]=0
            assert(I.valid(p,sample,1,job))
            job.rows={ordinary,copy}
            assert(not I.valid(p,sample,3,job))
        """)


class MaterialBeforeOrdinaryFinal(unittest.TestCase):
    def test_live_callback_preserves_last_book_without_creating_a_dependency(self):
        test_material_training.MaterialTraining.setUp(self)
        self.vm.execute("""
            local prepare=B.prepare
            B.prepare=function(rows,snapshot,room,policy)
                policy.reworkItems={}
                require("rework_inventory").scan(policy,settings,snapshot)
                assert(policy.materialItems["冷静"]==bag["冷静"])
                assert(policy.reworkItems[2].observed and not policy.reworkItems[2].nature)
                return prepare(rows,snapshot,room,policy)
            end
            for stock=1,2 do
                calls,bag["冷静"]={},stock
                birth("held")
                local inventory=require("rework_inventory")
                assert(inventory.pending(job)["冷静"]==1 and not next(inventory.pending(job,true)))
                assert(apply()==raw and #calls==stock and calls[1]=="L")
                assert((body.personality=="冷静")==(stock==2))
                assert(bag["冷静"]==1 and #requests==0 and B.recheck(job,raw))
                bag["冷静"]=0
                assert(B.recheck(job,raw))
            end
        """)


if __name__ == "__main__":
    unittest.main()
