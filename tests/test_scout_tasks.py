"""Exercise cold field entry, read-only planning and inventory continuity."""
import os
from pathlib import Path
import unittest
import test_pad_entry
import test_entry


DATA = r"""
    local names=require("local_names").species
    db={species={}}
    for _,entry in pairs(require("species_recipes").species) do
        local k=entry[1]
        db.species[k]={name=names[k],catalogId=k,rank=entry[3]}
    end
    goal,k,s,d,g,m="ケイローン","キラーマシン2","Sキラーマシン","ドラゴンマシン","セルゲイナス","キラーマジンガ"
    raw={monsters={},pairSession="slot",registered={[k]=true,[s]=true,[d]=true,[g]=true,[m]=true},pedigree={}}
    function add(id,kind,level,party)
        local t={id=id,kind=kind,level=level or 25,plus=0,party=party or false,reserve=false,
            favorite=false,protected=party or false,unspent=0,skills={{id="t",points=20}}}
        raw.monsters[#raw.monsters+1]=t
        raw.registered[kind]=true
        return t
    end
    add("1",k);add("2",s);add("3",g);add("4",m)
    tasks=require("scout_tasks")
    settings={wantedEnabled=true,wantedSpecies={goal},protectTeam=true,protectFavorite=true,
        minLevel=10,maxPlus=99,wantedIgnoreLimits=true,thresholds={}}
    function plan(useDlc,locks)
        local p=tasks.forecast(raw,db,settings,locks or {})
        local claims={}
        local sections=tasks.sections(raw,db,p.wanted,p.wantedRoute,useDlc,claims)
        local items={}
        for _,section in ipairs(sections) do
            for _,item in ipairs(section.members) do items[#items+1]=item end
        end
        return items,claims,p
    end
"""


class FieldTasks(unittest.TestCase):
    def setUp(self):
        self.vm=test_entry.EntryTest.entry_vm(self)
        self.vm.execute(DATA)

    def test_field_refresh_uses_only_unregistered_goals_in_this_save(self):
        self.vm.execute("""
            local lower='デスピサロ'
            settings.wantedSpecies={goal,lower}
            -- Read directly from preferences. X locks are never persisted.
            settings.treeLocks={[lower]=true}
            raw.registered[goal]=true
            local prefs={read=function() return settings end}
            require('roster').taskSnapshot=function() return raw end
            local reserve={inspect=function() return {held={['2']=true}} end}
            local journal={inspect=function(_,_,p)
                assert(#p.wantedSpecies==1 and p.wantedSpecies[1]==lower)
                assert(not next(p.xGoals) and not p.treeLocks[goal] and p.treeLocks[lower])
                return {held={['3']=true}}
            end}
            local search=tasks.read(prefs,reserve,journal,db,true).search
            assert(search.wantedRoute.blocked['2'] and search.wantedRoute.blocked['3'])
            assert(not search.wantedRoute.goals[goal] and search.wantedRoute.goals[lower])
            raw.registered[lower]=true
            reserve.inspect=function() error('no route still needs parents') end
            for _=1,2 do assert(not tasks.read(prefs,reserve,journal,db,true)) end
            local empty=tasks.forecast(raw,db,settings,{})
            assert(not next(empty.policy.treeLocks) and not next(empty.policy.xGoals))
            assert(not empty.policy.wantedIgnoreLimits and not empty.policy.wantedSpecies[1])
            raw.registered[goal]=nil
            local loaded=tasks.forecast(raw,db,settings,{})
            assert(#loaded.wanted==1 and loaded.wanted[1]==goal and loaded.policy.xGoals[goal])
            assert(loaded.policy.treeLocks[goal] and not settings.treeLocks[goal] and settings.treeLocks[lower] and #settings.wantedSpecies==2)
        """)

    def test_deep_recipe_and_duplicate_copy_training(self):
        self.vm.execute("""
            local tasks,claims=plan(true)
            assert(#tasks==1 and tasks[1].kind==d and tasks[1].mole and tasks[1].count==1)
            for _,uid in ipairs({"1","2","3","4"}) do assert(claims.owners[uid]) end
            local young=add("5",d,1)
            tasks=plan(true)
            assert(#tasks==1 and tasks[1].uid=="5" and tasks[1].mode=="training" and tasks[1].threshold==10)
            local older=add("6",d,100)
            assert(#plan(true)==0)
            older.party,older.protected=true,true
            tasks=plan(true)
            assert(#tasks==1 and tasks[1].uid=="5")
            young.level=10
            assert(#plan(true)==0)
            assert(plan(true,{["5"]=true})[1].kind==d)
            raw.registered[goal]=true
            assert(#plan(true)==0)
        """)

    def test_dlc_switch_stock_and_unregistered_parents(self):
        self.vm.execute("""
            local items=plan(false)
            assert(#items>0)
            for _,r in ipairs(items) do assert(not r.mole and r.kind~=d) end
            raw.registered[d]=nil
            items=plan(true)
            assert(#items>0)
            for _,r in ipairs(items) do assert(r.kind~=d and r.kind~=k) end
            local young=add("5",d,2)
            settings.minLevel=18
            assert(plan(true)[1].threshold==18)
            young.plus,young.level=100,100
            settings.wantedIgnoreLimits=false
            assert(plan(true)[1].kind==d)
            settings.wantedIgnoreLimits=true
            assert(#plan(true)==0)
        """)

    def test_ordinary_pair_may_strengthen_but_not_consume_a_task_parent(self):
        self.vm.execute("""
            local x=add("6","スライム")
            local _,claims,p=plan(true)
            local function edge(a,b)
                return {a=a,b=b,children={{species="スライム"},{species=k}}}
            end
            p.input={pairs={edge("1","6"),edge("2","3")}}
            p.byId={}
            for _,v in ipairs(raw.monsters) do p.byId[v.id]=v end
            tasks.protect(p)
            assert(#p.input.pairs==1 and #p.input.pairs[1].children==1)
            assert(p.input.pairs[1].children[1].species==k)
            assert(not next(p.wantedRoute.held))
            p.wantedRoute.rows={{a="1",b="6",species=k}}
            local active={}
            local guide=tasks.sections(raw,db,p.wanted,p.wantedRoute,true,active)
            assert(#guide==1 and #guide[1].members==1 and guide[1].members[1].kind==d)
            assert(active.owners["1"] and not active.owners["6"])
            p.input.pairs={edge("1","6")}
            p.resume=true
            tasks.protect(p)
            assert(#p.input.pairs[1].children==2)
        """)

    def test_all_rare_recipes_have_actionable_roots_in_both_modes(self):
        self.vm.execute("""
            local graph=require("species_route_graph")
            raw.monsters,raw.registered={},{}
            local count=0
            for id,species in pairs(db.species) do
                if graph.grade(species.rank)>=8 then
                    settings.wantedSpecies={id}
                    for _,dlc in ipairs({false,true}) do
                        local rows=plan(dlc)
                        assert(#rows>0,species.name)
                        for _,r in ipairs(rows) do
                            assert(r.count>=1 and not r.mole and (r.family or r.location~=""),species.name)
                        end
                        count=count+1
                    end
                end
            end
            assert(count==96)
        """)

    def test_selected_intermediary_only_needs_one_registration(self):
        self.vm.execute("""
            raw.monsters,raw.registered={},{}
            local function basket(ids)
                settings.wantedSpecies=ids
                local result={}
                for _,r in ipairs(plan(true)) do result[r.kind]=(result[r.kind] or 0)+r.count end
                return result
            end
            for _,ids in ipairs({{m,goal},{"にじくじゃく","聖鳥エルロ"}}) do
                local single=basket({ids[2]})
                for _,order in ipairs({ids,{ids[2],ids[1]}}) do
                    local both=basket(order)
                    for id,n in pairs(single) do assert(both[id]==n,id) end
                    for id,n in pairs(both) do assert(single[id]==n,id) end
                end
            end
        """)

    def test_fill_field_lists_and_rescan_with_mixed_inventory(self):
        self.vm.execute("""
            local graph=require("species_route_graph")
            local recipes=graph.build(db)
            local places=require("scout_places").species
            local tracker=require("scout_tracker")
            local kinds,targets={},{}
            for id,sp in pairs(db.species) do
                kinds[#kinds+1]=id
                if graph.grade(sp.rank)>=8 then targets[#targets+1]=id end
            end
            table.sort(kinds);table.sort(targets);math.randomseed(74)
            local prefs={read=function() return settings end}
            local locks={inspect=function() return {held={}} end}
            require("roster").taskSnapshot=function() return raw end
            local function refresh(dlc)
                local remaining
                tracker.command("refresh",true,prefs,locks,locks,db,dlc,function(msg)
                    remaining=tonumber(msg:match("remaining=(%d+)"))
                    assert(remaining,msg)
                end)
                return remaining
            end
            local function recruit(id,n)
                for i=1,n do add(string.format("%x",#raw.monsters+1),id) end
            end
            local function check(ids,dlc)
                tracker.reset()
                settings.wantedSpecies=ids
                raw.monsters,raw.registered={},{}
                for i=1,160 do
                    local k=kinds[math.random(#kinds)]
                    if graph.grade(db.species[k].rank)<8 then recruit(k,1) end
                end
                local rows=plan(dlc)
                assert(refresh(dlc))
                local before=raw.registered
                raw.registered={}
                for id in pairs(before) do raw.registered[id]=true end
                for _,r in ipairs(rows) do
                    local id=r.kind
                    if r.family then
                        local valid={}
                        for _,k in ipairs(require("scout_path").members(recipes,id)) do
                            if places[k] or dlc and raw.registered[k] then valid[#valid+1]=k end
                        end
                        assert(#valid>0,r.name)
                        id=valid[math.random(#valid)]
                    end
                    recruit(id,r.count)
                end
                assert(refresh(dlc)==0,db.species[ids[1]].name)
            end
            for _,id in ipairs(targets) do check({id},true);check({id},false) end
            check({"しんりゅう","ケイローン","バラモスゾンビ","神さま"},true)
        """)

    def test_snapshot_fails_closed_on_team_or_session_change(self):
        self.vm.execute("""
            local r=require("roster")
            local live={pairSession="slot",monsters={},registered=raw.registered}
            for i,m in ipairs(raw.monsters) do
                live.monsters[i]={id=m.id,kind=m.kind,party=m.party,reserve=m.reserve,favorite=m.favorite}
            end
            r.scoutSnapshot=function() return live end
            r.snapshot=function() return raw end
            assert(r.taskSnapshot())
            live.monsters[1].party=true
            assert(not r.taskSnapshot())
            live.monsters[1].party=false
            live.pairSession="new"
            assert(not r.taskSnapshot())
        """)


class WorkshopContinuity(unittest.TestCase):
    def setUp(self):
        self.vm=test_entry.EntryTest.entry_vm(self)
        self.vm.execute(DATA+r"""
            tracker=require("scout_tracker")
            settings.generation=81
            locks={}
            local prefs={read=function() return settings end}
            local reserve={inspect=function() return {held=locks} end}
            local journal={inspect=function() return {held={}} end}
            local reads=0
            require("roster").taskSnapshot=function() reads=reads+1;return raw end
            function refresh(checked,dlc)
                local message
                local before=reads
                tracker.command("refresh",true,prefs,reserve,journal,db,dlc~=false,function(msg) message=msg end)
                assert(reads==before+1)
                if checked~=nil then
                    assert(message and message:find(checked and "source=workshop" or "source=field",1,true),message)
                end
                local due=tracker.remaining(raw,dlc~=false)
                return due and due.items or {}
            end
            function workshop(desc,dlc)
                -- Mimic a real scan: the generation belongs to 'search',
                -- not to its route. The checked branch can require another
                -- copy even if the simplest reference recipe did not.
                local search=tasks.forecast(raw,db,settings,locks)
                local route=search.wantedRoute
                route.field,route.generation=nil,nil
                search.prefsGeneration=settings.generation
                route.goals[goal]=desc or {manual=true,state="missing",blockers={missing=true},
                    needs={[k]=1},unavailable={[k]=1},reasons={[k]={reserve=true}},held={}}
                local claims={}
                local sections=tasks.sections(raw,db,search.wanted,route,dlc~=false,claims)
                tracker.remember({search=search,rows={}},{
                    scoutClaims=claims,routeNotice={sections=sections,scouting=true}},dlc~=false)
            end
        """)

    def test_selected_x_does_not_turn_an_existing_holder_into_a_reserve_scout(self):
        self.vm.execute("""
            assert(db.species[goal].rank=='X')
            workshop()
            assert(not tracker.remaining(raw,true))
            assert(#refresh(true)==0)
        """)

    def test_checked_branch_survives_f6_catches_party_and_training(self):
        self.vm.execute("""
            -- Simulate the same recipe as an S goal. Only a non-X route
            -- can still require an optional scout due to talent reserves.
            db.species[goal].rank='S'
            assert(plan(true)[1].kind==d)
            workshop()
            local reference=assert(tracker.remaining(raw,true)).items[1]
            assert(reference.kind==k and reference.mode=="optional")
            for i=1,2 do
                local rows=refresh(true)
                assert(#rows==1 and rows[1].kind==k and rows[1].mode=="optional")
            end
            local young=add("a",k,1,true)
            assert(refresh(true)[1].kind==k)
            young.party,young.protected=false,false
            local trainer=refresh(true)
            assert(#trainer==1 and trainer[1].mode=="training" and trainer[1].uid=="a")
            young.level=10
            assert(#refresh(true)==0 and #refresh(true)==0)
            young.favorite=true
            assert(refresh(true)[1].kind==k)
            raw.registered[goal]=true
            assert(#refresh(nil)==0)
        """)

    def test_checked_recipe_survives_paid_intermediate_and_reopens_on_move(self):
        self.vm.execute("""
            local original=add("5",d,20,true)
            workshop({manual=true,state="missing",blockers={missing=true},needs={[d]=1},
                unavailable={[d]=1},reasons={[d]={protected=true}},held={}},false)
            local first=refresh(true,false)
            assert(#first>0 and first[1].kind~=d)
            original.party,original.protected=false,false
            assert(#refresh(true,false)==0 and #refresh(true,false)==0)
            original.reserve,original.protected=true,true
            local later=refresh(true,false)
            assert(#later==#first)
            for i,r in ipairs(first) do assert(later[i].kind==r.kind and later[i].count==r.count) end
        """)

    def test_changed_rule_identity_or_lock_forces_fresh_inventory(self):
        self.vm.execute("""
            workshop()
            settings.generation=settings.generation+1
            assert(refresh(false)[1].kind==d)
            workshop()
            raw.monsters[1].pairIdentity="different"
            assert(refresh(false)[1].kind==d)
            workshop()
            raw.monsters[1].skills[1].points=40
            assert(refresh(false)[1].kind==d)
            workshop()
            locks["2"]=true
            local needed={}
            for _,r in ipairs(refresh(false)) do needed[r.kind]=true end
            assert(needed[d] and needed[s])
            locks["2"]=nil
            workshop()
            table.remove(raw.monsters,1)
            assert(#refresh(false)>=2)
        """)

    def test_manual_birth_refresh_and_next_workshop_scan_replace_old_assignments(self):
        self.vm.execute("""
            db.species[goal].rank='S'
            workshop()
            tracker.born()
            add("5",d,1)
            local list=refresh(false)
            assert(#list==1 and list[1].mode=="training" and list[1].uid=="5")
            tracker.born()
            workshop()
            assert(refresh(true)[1].kind==k)
        """)


class FieldShortcuts(unittest.TestCase):
    def setUp(self):
        test_pad_entry.PadEntryTests.setUp(self)
        self.vm.execute(DATA+r"""
            unload()
            outside=true
            blocked=false
            inField=true
            local pc=require("UEHelpers").GetPlayerController()
            local function yes() return true end
            pc.GetAddress=function() return 42 end
            worldId=11
            pc.GetWorld=function() return {IsValid=yes,GetAddress=function() return worldId end} end
            require("game_language").inField=function() return inField end
            require("room_view").hubVisible=function() return blocked end
            require("synthesis_settings").open().read=function() return settings end
            require("catalog").speciesOnly=function() return db end
            reads=0
            local roster=require("roster")
            roster.taskSnapshot=function() reads=reads+1; return raw end
            roster.scoutSnapshot=function() return raw end
            roster.matingOptions=function() error("mating options outside the workshop") end
            package.loaded.scout_overlay={
                show=function(_,model) displayed=model;return true end,
                close=function() displayed=nil end,
                page=function() return false end}
            displayed=nil
            now=400
            os.time=function() return now end
            function nextTick() now=now+1;frame(0) end
            function setGuide(show)
                apply({language="zh-Hans",gamepad=true,scoutOverlay=show},true)
            end
            -- The full client/registry round trip is covered separately.
            local hub=require('modhub.client')
            hub.register=function(s)
                for _,option in ipairs(s.options) do
                    if option.id=="scoutOverlay" then
                        guide=option
                        if option.kind=="list" then
                            assert(#option.values==1 and option.values[1]==option.default)
                            queued=option.default
                        end
                    end
                end
            end
            hub.tick=function()
                if queued~=nil then
                    setGuide(queued)
                    queued=nil
                    assert(guide.kind=="bool")
                end
            end
            setGuide(false)
        """)

    def test_keyboard_refresh_toggle_and_change_key(self):
        self.vm.execute("""
            keys[6]();nextTick()
            assert(reads==1 and not displayed)
            keys[2]();nextTick()
            assert(reads==1 and displayed and displayed.items[1].kind==d)
            keys[2]();nextTick()
            keys[6]();nextTick()
            assert(not displayed and reads==2)
            keys[2]();nextTick()
            assert(displayed and reads==2)
            add("5",d,100)
            nextTick()
            assert(not displayed)
            apply({language="zh-Hans",searchKey="F5",historyKey="F6",scoutOverlay=true},true)
            keys[6]();nextTick()
            assert(reads==2)
            keys[5]();nextTick()
            assert(reads==3 and displayed and displayed.status)
            assert(not ui and started==0 and snapshots==0)
        """)

    def test_confirmed_birth_rebases_once_after_returning_to_the_field(self):
        self.vm.execute("""
            setGuide(true)
            keys[6]();nextTick()
            assert(reads==1 and displayed.items[1].kind==d)
            inField=false
            local t=require("scout_tracker")
            t.born();t.born()
            add("5",d,1)
            nextTick()
            assert(reads==1 and not displayed)
            inField=true
            nextTick();nextTick()
            assert(reads==2 and displayed.items[1].uid=="5" and displayed.items[1].mode=="training")
        """)

    def test_last_registered_birth_closes_tasks_and_stops_polling(self):
        self.vm.execute("""
            setGuide(true)
            keys[6]();nextTick()
            assert(reads==1 and displayed.items[1].kind==d)
            inField=false
            require('scout_tracker').born()
            add('final',goal,1)
            nextTick()
            assert(not displayed and reads==1)
            inField=true
            nextTick()
            assert(not displayed and reads==2)
            local polls=0
            require('roster').scoutSnapshot=function() polls=polls+1;return raw end
            for _=1,5 do nextTick() end
            assert(not displayed and polls==0 and reads==2)
        """)

    def test_blocked_and_empty_states(self):
        self.vm.execute("""
            blocked=true;keys[6]();nextTick()
            blocked=false;inField=false;keys[6]();nextTick()
            inField=true;outside=false;stage="skills";keys[6]();nextTick()
            assert(not displayed and reads==0)
            outside=true
            setGuide(true)
            settings.wantedEnabled=false;keys[6]();nextTick()
            assert(displayed.status and reads==0)
            settings.wantedEnabled=true
            raw.registered[goal]=true;keys[6]();nextTick()
            assert(displayed.status and reads==1)
            now=now+4;nextTick()
            assert(not displayed and not ui and snapshots==0)
        """)

    def test_field_l3_release_hold_and_transition(self):
        self.vm.execute("""
            -- Even with the complete planner installed, L3 only toggles.
            require('search_view').beginPlanSession=function() opened=true end
            gesture(0x80); gesture(0xc0); gesture(0x240); nextTick()
            frame(L3,55);frame(0,5);nextTick()
            assert(reads==0 and not ui)
            gesture(L3);nextTick()
            assert(reads==1 and displayed and not ui and not opened)
            frame(L3,180);frame(0,6);nextTick()
            assert(not displayed and reads==1 and not opened)
            gesture(L3);nextTick()
            assert(displayed and reads==1)
            keys[2]();nextTick()
            assert(reads==1 and not displayed)
            keys[2]();nextTick()
            assert(reads==1 and displayed)
            frame(L3,55);worldId=31;frame(L3,15);frame(0,8)
            frame(L3,40);inField=false;frame(L3,8);inField=true;frame(L3,40);frame(0,8)
            frame(L3,40);blocked=true;frame(L3,8);blocked=false;frame(L3,40);frame(0,8)
            nextTick()
            assert(displayed and reads==1 and started==0 and snapshots==0 and not opened)
            frame(L3,55);keys[2]();frame(L3,15);frame(0,8);nextTick()
            assert(not displayed and reads==1)
        """)

    @unittest.skipUnless(os.environ.get("DQM4_HUB_SCRIPTS"), "Requires Mod Hub scripts")
    def test_field_gestures_save_the_same_f4_boolean_across_restarts(self):
        scripts = Path(os.environ["DQM4_HUB_SCRIPTS"])
        load = self.vm.eval("function(k,src) package.preload[k]=assert(load(src,'@'..k)) end")
        for key in ("mh.format", "mh.store", "mh.model", "mh.sv", "mh.registry", "modhub.client"):
            load(key, (scripts / (key.replace(".", "/") + ".lua")).read_text("utf-8-sig"))
        self.vm.execute("""
            -- Use the real Hub transport, registry and settings codec with
            -- isolated shared variables and an in-memory filesystem.
            local files,store={},require("mh.store")
            store.readFile=function(path) return files[path] end
            store.writeFile=function(path,src) files[path]=src; return true end
            function restart()
                unload()
                require('scout_tracker').reset()
                package.loaded['modhub.client']=nil
                package.loaded['mh.registry']=nil
                keys={}
                ModRef={GetSharedVariable=function(t,k) return t[k] end,
                    SetSharedVariable=function(t,k,v) t[k]=v end}
                registry=require("mh.registry")
                dofile(scripts.."/main.lua")
                local update=tick
                tick=function() update(); registry.tick() end
                frame(0,8)
                entry=assert(registry.entries.SynthesisAssist)
            end
            function check(show)
                local row=entry.model.byId.scoutOverlay
                assert(row.kind=="bool" and row.default==false)
                assert(entry.model:get(row.id)==show and require("modhub.client").get(row.id)==show)
                local saved=registry.loadData(entry.id)
                assert(saved.values.scoutOverlay==show and saved.values.scoutPosition=="left")
                assert(saved.values.autoBackup==false and saved.values.moleDlc==true)
            end
            restart()
            entry.model:set("scoutPosition","left")
            entry.model:set("autoBackup",false)
            registry.changed(entry)
            frame(0,8)
            check(false)
            gesture(L3); check(true); assert(displayed)
            restart(); check(true); assert(displayed)
            keys[2](); frame(0,6); check(false); assert(not displayed)
            keys[6](); frame(0,6); check(false); assert(not displayed)
            unload(); worldId=12; nextTick(); check(false); assert(not displayed)
            restart(); check(false); assert(not displayed)
            keys[2](); frame(0,6); check(true); assert(displayed)
            gesture(L3); check(false); assert(not displayed)
            restart(); check(false); assert(not displayed)
            entry.model:step("scoutOverlay",1); registry.changed(entry); frame(0,6)
            check(true); assert(displayed)
            gesture(L3); check(false); assert(not displayed)
        """)
