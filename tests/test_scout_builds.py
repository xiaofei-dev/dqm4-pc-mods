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
            -- Dragon Machine is A rank. This fixture targets attack, with
            -- the material, dragon, demon and ??? grandparent families.
            function attackBuild(i,...)
                build(i,d,...)
                settings.builds[i].focus,settings.builds[i].size=3,"S"
            end
            function attackBody(m,plus)
                assert(m.kind==d)
                m.plus,m.size,m.personality=plus or 70,"S","勇敢"
                m.parents={d,"ドラゴン"}
                m.grandparents={d,"ドラゴン","ドラキー","ゾーマ"}
                return m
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
            for i=1,4 do attackBuild(i,"t") end
            for _,m in ipairs(raw.monsters) do m.level=30 end
            attackBody(add("done",d,1))
            local young=add("young",d,2)
            young.skills={{id="other"}}
            local list=refresh()
            expect(list,d,2)
            expect(list,d,1,"young")
            assert(#list.items==2)
            young.level=29
            attackBody(add("fresh",d,30))
            expect(tracker.remaining(raw,true),d,1)
            expect(refresh(),d,1)
            attackBody(add("last",d,1))
            attackBody(young)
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
            attackBuild(4,"t")
            local baby=attackBody(add("baby",d,1),0)
            add("partner","ドラキー",30).parents={"ドラキー","ゾーマ"}
            -- Switching automatic enhancement off pauses this step. It
            -- cannot turn a +0 anchor into a finished +70 Dragon Machine.
            local paused,plan=refresh()
            assert(not paused and plan.search.policy.buildAnchors.baby==4)
            settings.buildMaxPlus=true
            local list,p=refresh()
            expect(list,d,1,"baby")
            assert(#list.items==1)
            baby.level=29
            local ready,progress,model=refresh()
            assert(not ready and progress.search.policy.buildAnchors.baby==4)
            assert(model.scoutClaims.owners.partner.partner)
            baby.plus=p.search.policy.buildCaps[4].cap
            local finished,checked=refresh()
            assert(not finished and checked.search.policy.buildLocks.baby==4)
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
                assert(#list.items==2)
                local promo=list.items[1].mode=="gift" and list.items[1] or list.items[2]
                assert(promo.mode=="gift" and promo.name:find("FamilyMart",1,true) and not promo.mole)
                local claims=model.scoutClaims
                assert(not next(claims.owners or {}) and not next(claims.buildNeeds or {}))

                p.search.wantedRoute=nil
                p.search.eligible={}
                p.scope={base={},mode='all',rows={},excluded={}}
                local preview=require('workshop_ui').preview(p,nil,true)
                tracker.remember(p,preview,true)
                local hud=tracker.remaining(raw,true)
                expect(hud,d,1)
                assert(#hud.items==2)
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
            attackBuild(1,"t")
            settings.buildMaxPlus=true
            local baby=attackBody(add("baby",d,4),0)
            add("partner","ドラキー",30).parents={"ドラキー","ゾーマ"}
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

    def test_pedigree_targets_bill_each_family_once_or_a_single_alternative(self):
        self.vm.execute("""
            raw.monsters={}
            attackBuild(1,"t")
            settings.buildMaxPlus=true
            local baby=attackBody(add("baby",d,32),40)
            local list=refresh()
            assert(#list.items==2)
            for i,key in ipairs({"demon","unknown"}) do
                local row=list.items[i]
                assert(row.count==1 and row.family and row.mode=="required" and row.kind)
                assert(#row.familyKeys==1 and row.familyKeys[1]==key)
            end
            add("demon","ドラキー",44)
            add("extra","ドラキー",45)
            local due=tracker.remaining(raw,true)
            assert(#due.items==1 and due.items[1].familyKeys[1]=="unknown")
            add("young","ゾーマ",4)
            expect(tracker.remaining(raw,true),"ゾーマ",1,"young")
            expect(refresh(),"ゾーマ",1,"young")

            raw.monsters={baby}
            baby.parents,baby.grandparents={},{}
            local alternatives=refresh()
            local first=alternatives.items[1]
            assert(#alternatives.items==1 and first.count==1 and #first.familyKeys==3)
            add("otherMaterial",k,30)
            assert(tracker.remaining(raw,true).items[1].count==1)
            add("any","ドラゴン",30)
            assert(not tracker.remaining(raw,true))
        """)

    def test_prepared_partner_stays_reserved_while_training_in_party(self):
        self.vm.execute("""
            raw.monsters={}
            attackBuild(1,"t")
            settings.buildMaxPlus=true
            local m=attackBody(add("body",d,47),67)
            local mate=add("match",k,8)
            mate.parents={"ドラキー","ゾーマ"}
            local list=refresh()
            assert(#list.items==1)
            expect(list,k,1,"match")
            mate.party,mate.protected=true,true
            expect(tracker.remaining(raw,true),k,1,"match")
            expect(refresh(),k,1,"match")
            mate.level=29
            assert(not tracker.remaining(raw,true))
            -- This 10-point individual has two parents of the same
            -- family. Breeding it cannot preserve four distinct families.
            m.parents={d,d}
            local rows,plan=refresh()
            assert(not rows and plan.search.policy.buildAnchors.body==1)
            m.parents=nil
            local unknown,plan=refresh()
            assert(not unknown and plan.search.policy.buildAnchors.body==1)
        """)

    def test_lineage_only_reserves_ready_parents_without_a_field_task(self):
        self.vm.execute("""
            require('synth_locale').set('zh-Hans')
            raw.monsters={}
            settings.buildMaxPlus=true
            local metal="メタルスライム"
            build(3,metal,"t")
            settings.builds[3].focus,settings.builds[3].size=2,"S"
            local body=add("32a1a",metal,100)
            body.plus,body.personality,body.size=10,"情熱家","S"
            body.parents={metal,"ドラゴン"}
            body.grandparents={metal,"ドラゴン","ももんじゃ",k}
            local mate=add("partner","ドラキー",100)
            mate.parents={"ももんじゃ","ゴースト"}
            local list,p,model=refresh()
            local policy=p.search.policy
            local c=require('build_peak').check(policy,3,body)
            assert(c.score==6 and c.goal==7 and c.breed and c.direct)
            assert(not list and not model.routeNotice.sections[1],"automatic lineage is not a field task")
            assert(policy.buildAnchors[body.id]==3 and not policy.buildLocks[body.id])
            local owners=model.scoutClaims.owners
            assert(owners[body.id] and owners[mate.id].partner)

            -- Unrelated work still appears and a low-level mate still needs training.
            attackBuild(2,"t")
            local book=attackBody(add("32cc9",d,100))
            book.personality="普通"
            local pending=refresh()
            assert(#pending.items==1 and pending.items[1].uid==book.id)
            assert(pending.items[1].action:find("勇敢之书"))
            mate.level=10
            local due=refresh()
            assert(#due.items==2)
            expect(due,mate.kind,1,mate.id)
            mate.level=29
            local after=tracker.remaining(raw,true)
            assert(#after.items==1 and after.items[1].uid==book.id)
            book.personality="勇敢"
            assert(not refresh())
        """)

    def test_blocked_cross_keeps_both_parents_without_implying_minimum_level_training(self):
        self.vm.execute("""
            raw.monsters={}
            attackBuild(1,"t")
            settings.buildMaxPlus=true
            local body=attackBody(add("body",d,3),67)
            local mate=add("mate",k,4)
            mate.parents={"ドラキー","ゾーマ"}
            local policy=tasks.forecast(raw,db,settings,{}).policy
            local function check(reports)
                local claims,sections={},{}
                require("scout_builds").append(raw,db,policy,{}, {},claims,sections,false,reports)
                assert(claims.owners[body.id] and claims.owners[mate.id])
                return claims.checkedBuilds,sections
            end
            local cached,sections=check({{condition={a=body.id,b=mate.id,blocked=true},training={}}})
            local _,replayed=check(cached)
            for _,list in ipairs({sections,replayed}) do
                local row=list[1].members[1]
                assert(#list[1].members==1 and row.mode=="build" and row.uid==body.id and not row.threshold)
                assert(row.action==require('build_peak_text')()[11] and not row.text:find("New parent"))
            end
            -- Both parents are below minimum, only one benefits from training.
            local _,active=check({{condition={a=body.id,b=mate.id},training={[mate.id]=100}}})
            local tasks=active[1].members
            assert(#tasks==1 and tasks[1].uid==mate.id and tasks[1].threshold==100)
            assert(tasks[1].action=="Train to level 100" and tasks[1].reason=="Lv.4")
        """)

    def test_estimated_training_is_distinct_and_follows_live_parent_levels(self):
        self.vm.execute("""
            local locale=require("synth_locale")
            raw.monsters={}
            attackBuild(1,"t")
            settings.buildMaxPlus=true
            local body=attackBody(add("body",d,3),67)
            local mate=add("mate",k,64)
            mate.parents={"ドラキー","ゾーマ"}
            local p={search=tasks.forecast(raw,db,settings,{}),rows={}}
            p.search.buildReport={{condition={a=body.id,b=mate.id,estimated=true},training={[mate.id]=87}}}
            tracker.remember(p,{},true)
            for _,lang in ipairs(locale.option("").values) do
                locale.set(lang)
                mate.level=mate.level+1
                local list=tracker.remaining(raw,true)
                assert(#list.items==1 and list.items[1].uid==mate.id,lang)
                local row=list.items[1]
                assert(row.action=="≈ Lv.87" and row.threshold==87 and row.reason=="Lv."..mate.level,lang)
            end
            mate.level=87
            assert(not tracker.remaining(raw,true))
        """)

    def test_finished_build_hud_refreshes_each_copy_with_its_own_id_and_level(self):
        self.vm.execute("""
            require("synth_locale").set("zh-Hans")
            raw.monsters={}
            attackBuild(1,"t")
            attackBuild(2,"t")
            settings.buildMaxPlus=true
            local a=attackBody(add("32cc9",d,38))
            local b=attackBody(add("32cd0",d,82))
            for _,m in ipairs({a,b}) do m.baseStats={100,100,100,100,100,100} end
            local list=refresh()
            local function check(hud)
                assert(#hud.items==2)
                local levels={[a.id]=a.level,[b.id]=b.level}
                for _,item in ipairs(hud.items) do
                    assert(item.count==1 and item.mode=="build" and item.action=="练到 100 级")
                    assert(item.reason=="Lv."..levels[item.uid])
                    levels[item.uid]=nil
                end
                assert(not next(levels))
                local status=require("field_planner").status(hud)
                for i,s in ipairs(status.sections) do
                    local uid=hud.items[i].uid
                    assert(s.label:find("ID "..uid,1,true) and s.text:find("槽位 ",1,true))
                    assert(s.text:find("Lv."..(uid==a.id and a.level or b.level),1,true))
                end
            end
            check(list)
            a.level,b.level=39,90
            a.party,b.favorite=true,true
            raw.monsters={b,a}
            check(tracker.remaining(raw,true))
        """)

    def test_one_monster_cannot_pay_for_a_build_body_and_another_slots_partner(self):
        self.vm.execute("""
            raw.monsters={}
            attackBuild(1,"t")
            build(2,k,"donor")
            settings.buildMaxPlus=true
            attackBody(add("body",d,42),40)
            local only=add("only",k,4)
            only.parents={"ドラキー","ゾーマ"}
            local list=refresh()
            expect(list,k,1,"only")
            local families,charged=0,0
            for _,r in ipairs(list.items) do
                if r.family then families=families+r.count end
                if r.uid=="only" then charged=charged+r.count end
            end
            assert(families==2 and charged==1)
        """)

    def test_book_and_size_tasks_require_that_individual_and_refresh_after_each_edit(self):
        self.vm.execute("""
            require('synth_locale').set('zh-Hans')
            raw.monsters={}
            attackBuild(1,"t")
            settings.buildMaxPlus=true
            local body=attackBody(add("body",d,38))
            body.personality,body.size="普通","L"
            local list,p=refresh()
            local r=list.items[1]
            assert(p.search.policy.buildLocks.body==1 and not p.search.policy.buildAnchors)
            assert(p.search.policy.buildAdjustments.body==1)
            assert(r.mode=="build" and r.uid=="body")
            assert(r.action:find("勇敢之书") and r.action:find("→ S"))
            body.favorite,body.party,body.protected=true,true,true
            local marked=tracker.remaining(raw,true)
            assert(#marked.items==1 and marked.items[1].action==r.action)
            p.search.wantedRoute=nil
            p.search.eligible={}
            p.scope={base={},mode='all',rows={},excluded={}}
            local model=require('workshop_ui').preview(p,nil,true)
            tracker.remember(p,model,true)
            assert(model.routeNotice.scouting and tracker.remaining(raw,true).items[1].action==r.action)
            add("spare",d,46).skills={{id="other"}}
            local after=tracker.remaining(raw,true)
            assert(#after.items==1 and after.items[1].action==r.action)
            -- Keep the same ID, kind, +, talents and level between reads.
            local function update()
                tracker.command("refresh",true,prefs,locks,locks,db,true,function() end)
                return tracker.remaining(raw,true)
            end
            assert(update().items[1].action==r.action)
            body.personality="勇敢"
            local nextStep=update().items[1]
            assert(not nextStep.action:find("勇敢之书") and nextStep.action:find("→ S"))
            body.size="S"
            assert(not update())
        """)

    def test_same_family_final_pair_is_reserved_only_if_the_cap_is_reachable(self):
        self.vm.execute("""
            raw.monsters={}
            attackBuild(1,"t")
            settings.buildMaxPlus=true
            local body=attackBody(add("body",d,30),40)
            local mate=add("mate",k,30)
            mate.parents={"ドラキー","ゾーマ"}
            local list=refresh()
            assert(#list.items==2 and list.items[1].family and list.items[2].family)
            body.plus=60
            list=refresh()
            assert(#list.items==2)
            for _,row in ipairs(list.items) do
                assert(row.mode=='training' and row.threshold==50)
            end
            body.level,mate.level=50,49
            local last=tracker.remaining(raw,true)
            assert(#last.items==1 and last.items[1].uid=='mate' and last.items[1].threshold==50)
            mate.level=50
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
            attackBuild(1,"t")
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
            attackBody(baby)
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
