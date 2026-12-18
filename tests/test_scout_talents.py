"""Co-op talent guidance uses real trees, including when only a skill is selected."""
import unittest

import test_scout_builds
import test_scout_overlay


class TalentTasks(unittest.TestCase):
    def setUp(self):
        test_scout_builds.BuildScouting.setUp(self)
        self.vm.execute("""
            L=require("synth_locale"); L.set("zh-Hans")
            guide=require("scout_talents")
            final,first,second="覚醒術士","混沌術士","黒騎士"
            novice,fighter,dragon="かけだし術士","ダークファイター","竜の片鱗"
            db.skills={}
            for _,id in ipairs({final,first,second,novice,fighter,dragon}) do
                db.skills[id]={name=require("local_names").skills[id]}
            end
            function carry(id,...)
                local copy=add(id,d,55)
                copy.skills={}
                for i,id in ipairs({...}) do copy.skills[i]={id=id,points=0} end
                return copy
            end
            function workshop(goal,copies)
                local s=tasks.forecast(raw,db,settings,{})
                s.eligible,s.wantedRoute={},nil
                s.goal=goal and {target=goal,copies=copies or 1}
                local p={search=s,rows={},scope={base={},mode='all',rows={},excluded={}}}
                local model=require("workshop_ui").preview(p,nil,true)
                tracker.remember(p,model,true)
                return tracker.remaining(raw,true),model
            end
            function installHUD()
                local owner={IsValid=function() return true end}
                package.loaded.UEHelpers={GetPlayerController=function() return owner end}
                package.loaded.game_language={inField=function() return true end}
                package.loaded.scout_overlay={
                    show=function(_,model) display=model;return true end,
                    close=function() display=nil end}
                local now=1
                os.time=function() return now end
                function update()
                    now=now+3
                    tracker.tick(true,true,function() return false end,error,"right",prefs,locks,locks)
                end
            end
        """)

    def test_build_reports_missing_eggs_before_training_the_body(self):
        self.vm.execute("""
            attackBuild(1,final,"body")
            carry("bird","body").level=3
            for _,read in ipairs({refresh,workshop}) do
                local list=read()
                assert(#list.items==1)
                local r=list.items[1]
                assert(r.mode=="talent" and r.count==1 and r.name=="觉醒术士")
                assert(r.location:find("共斗") and r.location:find("3") and r.location:find("活动"))
                assert(r.action=="新手术士 / 黑暗战士 / 龙之片鳞",r.action)
            end
            local tip=guide.detail(raw,db,final)
            assert(tip.steps==3 and tip.missing==3)
            assert(tip.picture.name=="觉醒术士" and tip.picture.first.name=="混沌术士")
            assert(tip.picture.first.first.state=="scout" and tip.picture.second.second.name=="龙之片鳞")
            assert(tip.text:find("100 SP") and tip.text:find("200 SP"))
            carry("mage",first).kind=s
            local tree=guide.detail(raw,db,final).picture
            assert(tree.first.state=="owned" and not tree.first.first and tree.first.caption=="已持有")
            assert(tree.second.state=="later" and tree.second.first.caption:find("共斗"))
            assert(not guide.detail(raw,db,novice).picture)
            local r=refresh().items[1]
            assert(r.action=="黑暗战士 / 龙之片鳞")
            carry("knight",second).kind=g
            for _,read in ipairs({refresh,workshop}) do
                local list=read()
                expect(list,d,1,"bird")
                assert(#list.items==2)
                local r=list.items[2]
                assert(not r.location:find("共斗") and r.action:find("混沌术士") and r.action:find("黑骑士"))
            end
            attackBody(carry("done",final,"body"))
            assert(not refresh())
        """)

    def test_no_locked_or_enhancement_only_monster_is_suggested_as_donor(self):
        self.vm.execute("""
            build(1,d,first)
            build(2,k,final)
            carry("protected",first)
            carry("free",second)
            for _,enhance in ipairs({false,true}) do
                settings.buildMaxPlus=enhance
                local list,p=refresh()
                local r=list.items[#list.items]
                assert(r.action=="新手术士 / 黑暗战士",r.action)
                local tip=guide.detail(raw,db,final,1,p.search.policy)
                assert(tip.missing==2 and tip.steps==2)
            end
        """)

    def test_field_rechecks_manual_and_recovery_holds_for_talent_ingredients(self):
        self.vm.execute("""
            attackBuild(1,final,"body")
            carry("bird","body")
            carry("mage",first).kind=s
            carry("knight",second).kind=g
            local frozen={inspect=function() return {held={mage=true}} end}
            for _,manual in ipairs({false,true}) do
                local p,model=tasks.read(prefs,manual and frozen or locks,manual and locks or frozen,db,true)
                assert(p.search.policy.blockedParents.mage and p.search.wantedRoute.blocked.mage)
                tracker.remember(p,model,true)
                local list=tracker.remaining(raw,true)
                local r=list.items[#list.items]
                assert(r.mode=="talent" and r.action=="新手术士 / 黑暗战士")
                assert(r.reason:find("已保护") and r.reason:find("混沌术士"))
            end
            local list,p=refresh()
            assert(not p.search.policy.blockedParents and not p.search.wantedRoute.blocked.mage)
            assert(list.items[#list.items].action:find("混沌术士"))
        """)

    def test_protected_fusion_ingredients_are_excluded_without_losing_total_ownership(self):
        self.vm.execute("""
            attackBuild(1,final,"body")
            carry("bird","body")
            local holder=carry("mage",first)
            holder.kind=s
            carry("knight",second).kind=g
            for _,flag in ipairs({"favorite","party","reserve"}) do
                local setting=flag=="favorite" and "protectFavorite" or "protectTeam"
                holder[flag],holder.protected=true,true
                settings[setting]=true
                for _,read in ipairs({refresh,workshop}) do
                    local list=read()
                    local r=list.items[#list.items]
                    assert(r.mode=="talent" and r.action=="新手术士 / 黑暗战士")
                    assert(r.reason:find("已保护") and r.reason:find("混沌术士"))
                end
                settings[setting]=false
                local list=refresh()
                local r=list.items[#list.items]
                assert(not r.reason and r.action:find("混沌术士") and r.action:find("黑骑士"))
                holder[flag],holder.protected=false,false
                settings[setting]=true
            end
            settings.builds={}
            holder.favorite,holder.protected=true,true
            assert(not workshop(first))
            assert(not guide.detail(raw,db,first,1,settings))
            local more=guide.detail(raw,db,first,2,settings)
            assert(more.steps==1 and more.reason:find("混沌术士"))
        """)

    def test_build_talent_detail_and_hud_share_the_protected_ingredient_warning(self):
        self.vm.execute("""
            local holder=carry("mage",first)
            holder.favorite,holder.protected=true,true
            carry("knight",second).kind=g
            local function tip()
                local policy=tasks.forecast(raw,db,settings,{}).policy
                return guide.detail(raw,db,final,1,policy,true)
            end
            for _,code in ipairs(L.option("").values) do
                L.set(code)
                local section=tip()
                local list=workshop(final)
                assert(section.missing==2 and section.reason==list.items[1].reason,code)
                assert(section.picture.first.state=="later",code)
                settings.protectFavorite=false
                assert(tip().missing==0 and not tip().reason,code)
                settings.protectFavorite=true
            end
            holder.favorite,holder.protected=false,false
            build(1,d,first)
            assert(tip().missing==2 and settings.buildLocks==nil)
        """)

    def test_workshop_ingredient_flag_changes_trigger_one_refresh_each(self):
        self.vm.execute("""
            installHUD()
            local holder=carry("mage",first)
            holder.kind=s
            carry("knight",second).kind=g
            local irrelevant=carry("other","body")
            assert(workshop(final))
            irrelevant.favorite=true
            update()
            assert(not display.items[1].reason and snapshots==0)
            holder.favorite,holder.protected=true,true
            update();update()
            assert(display.items[1].reason:find("混沌术士") and snapshots==1)
            holder.favorite,holder.party=false,true
            update()
            assert(snapshots==1)
            holder.party,holder.protected=false,false
            update();update()
            assert(not display.items[1].reason and snapshots==2)
        """)

    def test_standalone_goal_tracks_hatching_rechecks_once_then_cleanup_clears_it(self):
        self.vm.execute("""
            installHUD()
            local list,model=workshop(final)
            assert(#list.items==1 and list.items[1].mode=="talent")
            assert(model.routeNotice and model.routeNotice.brief:find("共斗"))
            tracker.command("refresh",true,prefs,locks,locks,db,true,function() end)
            update()
            assert(display.items[1].name=="觉醒术士" and snapshots==1)
            carry("random-egg",novice)
            update();update()
            assert(display.items[1].action=="黑暗战士 / 龙之片鳞" and snapshots==2)
            carry("another",final)
            update();update()
            assert(not display and snapshots==3)
            assert(not workshop(final))
            assert(workshop(final,2).items[1].count==1)
            assert(not workshop(nil))
            tracker.command("refresh",true,prefs,locks,locks,db,true,function() end)
            assert(snapshots==3)
        """)

    def test_live_and_frozen_talent_ids_resolve_in_all_locales(self):
        self.vm.execute("""
            db.skills["native"]={catalogId=final,name="Alias"}
            for _,code in ipairs(L.option("").values) do
                L.set(code)
                local tip=guide.detail(raw,db,"native")
                assert(tip.label:find("3") and tip.missing==3 and tip.steps==3,code)
                if code=="en" then assert(tip.label:find("co%-op")) end
                for _,id in ipairs({"スーパーガードＳＰ","ウルトラガードSP","ミラクルガードSP",
                    novice,fighter,dragon,"風の舞",first,second,"のぼり竜","光の踊り子",
                    final,"剣聖","覇竜","天舞"}) do
                    local tip=guide.detail(raw,{species=db.species},id)
                    assert(tip and #tip.text>0 and tip.missing>0,code..id)
                end
            end
            assert(not guide.detail({monsters={{skills={"native"}}}},db,final))
        """)

    def test_build_guidance_keeps_the_coop_chain_without_creating_a_reserve_task(self):
        self.vm.execute("""
            local tip=guide.detail(raw,db,final,1,tasks.forecast(raw,db,settings,{}).policy,true)
            assert(tip.label:find("共斗") and tip.text:find("混沌术士"))
            local m=require("goal_view").reserves({{id=final,name="觉醒术士"}},raw,db,
                {caps={[final]=200},recipes={nextSkills={},special={}}},{configuredThresholds={[final]=1}})
            assert(#m.rows==1 and m.rows[1].quota==1 and m.rows[1].held==0 and not m.rows[1].detailActions)
            local sections=m.goalSections(m.rows[1])
            assert(#sections>0)
            for _,section in ipairs(sections) do
                assert(not section.picture and not section.missing and not section.action)
            end
        """)

    def test_known_innate_goals_use_a_real_location_and_unknown_goals_do_not(self):
        self.vm.execute("""
            local list=workshop("body")
            expect(list,d,1)
            assert(not workshop("unknown"))
            carry("have","body")
            assert(not workshop("body"))
            expect(workshop("body",2),d,1)
        """)


class TalentOverlay(unittest.TestCase):
    def test_coop_guidance_is_not_a_species_or_part_of_the_hundred_catch_limit(self):
        test_scout_overlay.ScoutOverlayTests.setUp(self)
        self.vm.execute("""
            local t=require("scout_talents")
            local sections,claims={},{}
            t.append({monsters={}}, {species={}}, {},{target="覚醒術士",copies=1},claims,sections,true)
            local item=sections[1].members[1]
            local list={{members={{kind="a",count=150},item}}}
            local shown=require("scout_limit").sections(list,{})
            assert(shown[1].members[1].count==100 and shown[1].members[2]==item)
            assert(hud.show(pc,{items={item}}))
            local s=texts()
            for _,part in ipairs({"共斗","觉醒术士","新手术士","黑暗战士","龙之片鳞"}) do
                assert(s:find(part,1,true),s)
            end
            assert(not s:find("× 1",1,true))
        """)
