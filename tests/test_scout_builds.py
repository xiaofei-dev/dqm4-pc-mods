"""One scouting queue for registered build bodies, donors and entry recipes."""
import unittest

import test_entry
import test_scout_tasks


class BuildScouting(unittest.TestCase):
    def setUp(self):
        self.vm = test_entry.EntryTest.entry_vm(self)
        self.vm.execute(test_scout_tasks.DATA + """
            tracker=require("scout_tracker")
            settings.wantedEnabled=false
            settings.minLevel=29
            settings.builds={}
            db.species[d].innate="body"
            db.species[k].innate="donor"
            prefs={read=function() return settings end}
            locks={inspect=function() return {held={}} end}
            snapshots=0
            package.loaded.roster={
                taskSnapshot=function() snapshots=snapshots+1;return raw end,
                scoutSnapshot=function() return raw end
            }
            function build(i,kind,...)
                settings.builds[i]={species=kind,skills={...}}
            end
            function refresh()
                local p,model=tasks.read(prefs,locks,locks,db,true)
                assert(p,model)
                tracker.remember(p,model,true)
                return tracker.remaining(raw,true),p,model
            end
            function expect(list,kind,n,uid)
                for _,item in ipairs(list and list.items or {}) do
                    if item.kind==kind and item.uid==uid then
                        assert(item.count==n)
                        if uid then assert(item.mode=='training' and item.threshold==29)
                        else assert(item.mode=='required' and item.location~='') end
                        return
                    end
                end
                error('missing '..kind..' '..tostring(uid))
            end
        """)

    def test_repeated_species_are_not_paid_by_registration_or_one_finished_copy(self):
        self.vm.execute("""
            for i=1,4 do build(i,d,"t") end
            for _,m in ipairs(raw.monsters) do m.level=30 end
            add("done",d,1)
            local young=add("young",d,2)
            young.skills={{id="other"}}
            local list=refresh()
            expect(list,d,2)
            expect(list,d,1,"young")
            assert(#list.items==2)
            young.level=29
            add("fresh",d,30)
            expect(tracker.remaining(raw,true),d,1)
            expect(refresh(),d,1)
            add("last",d,1)
            young.skills={{id="t"}}
            assert(not refresh())
        """)

    def test_one_body_and_two_donors_train_once_at_the_configured_level(self):
        self.vm.execute("""
            build(2,d,"body","donor","online")
            local base=add("young",d,7)
            raw.monsters[1].skills={{id="donor"},{id="online"}}
            local list=refresh()
            expect(list,d,1,"young")
            expect(list,k,1,"1")
            assert(#list.items==2)
            raw.monsters[1].level=29
            base.level=29
            assert(not tracker.remaining(raw,true))
            raw.monsters[1].skills={{id="t"}}
            list=refresh()
            expect(list,k,1)
            assert(#list.items==1)
        """)

    def test_one_needed_copy_can_belong_to_only_one_slot(self):
        self.vm.execute("""
            build(1,d,"donor"); build(4,d,"donor")
            raw.monsters[1].skills={{id="donor"}}
            raw.monsters[1].level=40
            local list=refresh()
            expect(list,k,1);expect(list,d,2)
            assert(#list.items==2)
        """)

    def test_build_survives_last_entry_and_only_charges_its_own_quantity(self):
        self.vm.execute("""
            settings.wantedEnabled=true
            settings.minLevel=10
            build(1,d,"body")
            local list=refresh()
            expect(list,d,2)
            raw.registered[goal]=true
            list=tracker.remaining(raw,true)
            expect(list,d,1)
            assert(#list.items==1)
            expect(refresh(),d,1)
            add("body",d,10)
            assert(not refresh())
        """)

    def test_enhancement_uses_only_matching_anchor_until_its_rank_cap(self):
        self.vm.execute("""
            build(4,d,"t")
            local baby=add("baby",d,1)
            assert(not refresh())
            settings.buildMaxPlus=true
            local list,p=refresh()
            expect(list,d,1,"baby")
            assert(#list.items==1)
            baby.plus=p.search.policy.buildCaps[4].cap
            assert(not refresh())
        """)

    def test_unregistered_build_expands_only_its_missing_ingredients(self):
        self.vm.execute("""
            settings.minLevel=10
            build(1,goal,"exclusive")
            local list=refresh()
            expect(list,d,1)
            assert(#list.items==1)
            add("new",d,10)
            assert(not refresh())
        """)

    def test_missing_gift_does_not_claim_or_recruit_donors_until_a_body_arrives(self):
        self.vm.execute("""
            local gift="ファミリナイト"
            assert(db.species[gift].catalogId==gift)
            build(1,gift,"donor","other")
            build(4,d,"body")
            -- One talent is on a young donor. The other is available from
            -- a recruit. Neither task belongs on the HUD without the gift.
            raw.monsters[2].skills={{id="other"}}
            for _,known in ipairs({false,true}) do
                raw.registered[gift]=known or nil
                local list,p,model=refresh()
                expect(list,d,1)
                assert(#list.items==1)
                local claims=model.scoutClaims
                assert(not next(claims.owners or {}) and not next(claims.buildNeeds or {}))

                p.search.wantedRoute=nil
                p.search.eligible={}
                p.scope={base={},mode='all',rows={},excluded={}}
                local preview=require('workshop_ui').preview(p,nil,true)
                tracker.remember(p,preview,true)
                local hud=tracker.remaining(raw,true)
                expect(hud,d,1)
                assert(#hud.items==1)
            end
            add("gift",gift,4)
            local list=refresh()
            expect(list,d,1)
            expect(list,gift,1,"gift")
            expect(list,s,1,"2")
            expect(list,k,1)
            assert(#list.items==4)
        """)

    def test_training_an_enhancement_anchor_in_party_never_requests_a_spare(self):
        self.vm.execute("""
            build(1,d,"t")
            settings.buildMaxPlus=true
            local baby=add("baby",d,4)
            expect(refresh(),d,1,"baby")
            for _,field in ipairs({"party","reserve"}) do
                baby[field],baby.protected=true,true
                local live=tracker.remaining(raw,true)
                expect(live,d,1,"baby")
                assert(#live.items==1)
                expect(refresh(),d,1,"baby")
                baby[field],baby.protected=false,false
                expect(tracker.remaining(raw,true),d,1,"baby")
            end
            baby.level=29
            assert(not tracker.remaining(raw,true))
            baby.party,baby.protected=true,true
            assert(not tracker.remaining(raw,true))
        """)

    def test_repeated_body_assignment_maximizes_skills_across_the_whole_team(self):
        self.vm.execute("""
            settings.minLevel=10
            db.species[m].innate="other"
            build(1,d,"donor","other")
            build(4,d,"donor","exclusive")
            local body=add("a",d,50)
            body.skills={{id="donor"}}
            add("b",d,15).skills={{id="other"}}
            for _,uid in ipairs({"a","z"}) do
                body.id=uid
                local list=refresh()
                expect(list,k,1)
                assert(#list.items==1)
            end
        """)

    def test_recipe_parent_can_supply_a_talent_without_a_second_catch(self):
        self.vm.execute("""
            settings.minLevel=10
            build(1,goal,"donor","body")
            raw.monsters[1].skills={{id="donor"}}
            local list=refresh()
            expect(list,d,1)
            assert(#list.items==1)
            add("new",d,20).skills={{id="body"}}
            assert(not refresh())
        """)

    def test_workshop_without_a_monsterpedia_route_populates_the_same_hud(self):
        self.vm.execute("""
            build(3,d,"body")
            local _,p=refresh()
            p.search.wantedRoute=nil
            p.search.eligible={}
            p.scope={base={},mode='all',rows={},excluded={}}
            local model=require('workshop_ui').preview(p,nil,true)
            assert(model.routeNotice and model.routeNotice.scouting)
            assert(model.routeNotice.sections[1].members[1].kind==d)
            tracker.remember(p,model,true)
            expect(tracker.remaining(raw,true),d,1)
        """)

    def test_workshop_combines_catches_without_erasing_goal_ownership(self):
        self.vm.execute("""
            settings.wantedEnabled=true
            settings.minLevel=10
            build(3,d,"body")
            local _,p=refresh()
            p.search.eligible={}
            p.scope={base={},mode='all',rows={},excluded={}}
            local model=require('workshop_ui').preview(p,nil,true)
            local sections=model.routeNotice.sections
            assert(#sections==1 and #sections[1].members==1)
            local item=sections[1].members[1]
            assert(item.kind==d and item.count==2 and item.text:find("× 2",1,true))
            tracker.remember(p,model,true)
            expect(tracker.remaining(raw,true),d,2)
            raw.registered[goal]=true
            expect(tracker.remaining(raw,true),d,1)
        """)

    def test_field_refresh_and_newborn_rebase_use_talents_only_when_needed(self):
        self.vm.execute("""
            local owner={IsValid=function() return true end}
            package.loaded.UEHelpers={GetPlayerController=function() return owner end}
            package.loaded.game_language={inField=function() return true end}
            package.loaded.scout_overlay={
                show=function(_,model) display=model;return true end,
                close=function() display=nil end}
            local now=1
            os.time=function() return now end
            local function update()
                now=now+1
                tracker.tick(true,true,function() return false end,error,"right",prefs,locks,locks)
            end
            build(1,d,"t")
            tracker.command("refresh",true,prefs,locks,locks,db,true,function() end)
            update()
            expect(display,d,1)
            assert(snapshots==1)
            local baby=add("baby",d,4)
            baby.skills={{id="other"}}
            update()
            expect(display,d,1,"baby")
            assert(snapshots==2)
            baby.level=29
            update()
            assert(snapshots==2)
            tracker.born()
            baby.skills={{id="t"}}
            update();update()
            assert(not display and snapshots==3)
        """)

    def test_alternate_talent_carrier_removes_old_donor_request_after_one_read(self):
        self.vm.execute("""
            local owner={IsValid=function() return true end}
            package.loaded.UEHelpers={GetPlayerController=function() return owner end}
            package.loaded.game_language={inField=function() return true end}
            package.loaded.scout_overlay={
                show=function(_,model) display=model;return true end,
                close=function() display=nil end}
            local now=1
            os.time=function() return now end
            local function update()
                now=now+1
                tracker.tick(true,true,function() return false end,error,"right",prefs,locks,locks)
            end
            db.species[s].innate="donor"
            add("body",d,40)
            build(1,d,"donor")
            tracker.command("refresh",true,prefs,locks,locks,db,true,function() end)
            update()
            assert(display and #display.items==1)
            local alternate=display.items[1].kind==k and s or k
            local carrier=add("fresh",alternate,10)
            carrier.skills={{id="donor"}}
            update()
            expect(display,alternate,1,"fresh")
            assert(#display.items==1 and snapshots==2)
            carrier.level=29
            update();update()
            assert(not display and snapshots==2)
        """)

    def test_approved_build_and_entry_unlock_do_not_generate_second_requests(self):
        self.vm.execute("""
            settings.wantedEnabled=true
            settings.minLevel=10
            build(1,goal,"body")
            local list,p=refresh()
            expect(list,d,1)
            assert(#list.items==1)
            settings.wantedEnabled=false
            build(1,d,"body")
            local _,p=refresh()
            p.search.wantedRoute=nil
            p.rows={{a="1",b="2",species=d,buildSlot=1}}
            tracker.remember(p,{},true)
            assert(not tracker.remaining(raw,true))
        """)
