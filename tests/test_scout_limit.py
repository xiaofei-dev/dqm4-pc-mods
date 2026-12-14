"""The scouting budget limits catches, never an ingredient ledger or UID."""
import unittest
import test_scout_tasks


class ScoutBatchTests(unittest.TestCase):
    def setUp(self):
        test_scout_tasks.FieldTasks.setUp(self)
        self.vm.execute("""
            limit=require("scout_limit")
            tracker=require("scout_tracker")
            prefs={read=function() return settings end}
            locks={inspect=function() return {held={}} end}
            require("roster").taskSnapshot=function() return raw end
            function counts(sections)
                local catches,training=0,0
                for _,section in ipairs(sections) do
                    for _,r in ipairs(section.members or {}) do
                        if r.mode=="training" then training=training+r.count
                        else catches=catches+r.count end
                    end
                end
                return catches,training
            end
            function row(kind,n,mode)
                local text=kind.." × "..n
                return {kind=kind,name=kind,location="",mode=mode,count=n,brief=text,text=text}
            end
            function guide(id,...)
                return {id=id,name=id,advice={items={...},complete=true,scoutGuide=true}}
            end
        """)

    def test_cross_goal_priority_split_deferred_and_training(self):
        self.vm.execute("""
            local opt=row("A",8,"optional")
            local train=row("B",1,"training")
            train.uid="u"
            local last=row("C2",15)
            local source={guide(1,opt,train),guide(2,row("C2",95)),guide(3,last),guide(4,row("D",2))}
            local details,claims={},{}
            local shown=limit.guides(source,details,claims)
            assert(#shown==3 and #shown[1].advice.items==1 and shown[1].advice.items[1]==train)
            assert(shown[3].advice.items[1].count==5 and shown[3].advice.brief=="C2 × 5")
            assert(details[3].text:find("C2 × 5",1,true) and not details[3].text:find("× 15",1,true))
            assert(#details[4].items==0 and details[4].scoutGuide and details[4].text==claims.batchNote)
            assert(claims.guided[4] and claims.batchNote:find("20",1,true))
            local total,training=counts(claims.fullSections)
            assert(total==120 and training==1 and last.count==15 and opt.count==8)
            assert(limit.guides(source,nil,{unlimited=true})==source)
            local snapshot=limit.hud(claims,{row("A",8,"optional"),train,row("C2",110),row("D",2)})
            assert(snapshot.note==claims.batchNote and #snapshot.items==2 and snapshot.items[2].count==100)
            local preview=limit.preview(guide(1,row("E",121)).advice)
            assert(preview.items[1].count==100 and preview.text:find("× 100",1,true))
            assert(preview.text:find("21",1,true))
        """)

    def test_real_new_save_full_ledger_and_switch(self):
        self.vm.execute("""
            raw.monsters,raw.registered={},{}
            settings.wantedSpecies={"真邪黒鳥テペル"}
            local p,model=tasks.read(prefs,locks,locks,db,true)
            local total=counts(model.scoutClaims.fullSections)
            assert(total>100 and counts(model.routeNotice.sections)==100)
            assert(model.scoutClaims.batchNote:find(tostring(total-100),1,true))
            tracker.remember(p,model,true)
            local hud=tracker.remaining(raw,true)
            assert(counts({{members=hud.items}})==100 and hud.note==model.scoutClaims.batchNote)
            assert(counts({{members=tracker.remaining(raw,true,true).items}})==total)
            raw.pairSession="other"
            assert(not tracker.remaining(raw,true))
            raw.pairSession="slot"
            assert(not tracker.remaining(raw,true))
        """)

    def test_real_empty_roster_workshop_details_hud_and_all_following_batches(self):
        self.vm.execute("""
            raw.monsters,raw.registered={},{}
            settings.wantedSpecies={"真邪黒鳥テペル"}
            local p,model=tasks.read(prefs,locks,locks,db,true)
            p.search.byId,p.search.eligible,p.scope={},{},{mode="all",base={},byParent={}}
            local preview=require("workshop_ui").preview(p,"Tab",true)
            local details=require("wanted_view").model(raw,db,settings,p.search.wantedRoute)
            local first
            for _,r in ipairs(details.rows) do
                if r.facets.selected then first=r.sections[1] end
            end
            local note=model.scoutClaims.batchNote
            assert(preview.routeNotice.sections[1].text==note)
            assert(counts(preview.routeNotice.sections)==100)
            assert(first.text:find(note,1,true) and counts({{members=first.items}})==100)
            tracker.remember(p,preview,true)
            local graph=require("species_route_graph").build(db)
            local places=require("scout_places").species
            local total=counts(model.scoutClaims.fullSections)
            while #raw.monsters<total do
                local hud=tracker.remaining(raw,true)
                assert(counts({{members=hud.items}})==math.min(100,total-#raw.monsters))
                for _,item in ipairs(hud.items) do
                    local id=item.kind
                    if item.family then
                        for _,candidate in ipairs(require("scout_path").members(graph,id)) do
                            if places[candidate] or raw.registered[candidate] then id=candidate;break end
                        end
                    end
                    assert(db.species[id])
                    for i=1,item.count do add(tostring(#raw.monsters+1),id) end
                end
                local left=tracker.remaining(raw,true)
                if #raw.monsters<total then
                    assert(left.status and #left.items==0)
                    tracker.command("refresh",true,prefs,locks,locks,db,true,function(msg)
                        assert(msg:find("remaining="..(total-#raw.monsters),1,true),msg)
                    end)
                else assert(not left) end
            end
        """)

    def test_manual_refresh_advances_only_finished_batches(self):
        self.vm.execute("""
            raw.monsters={}
            local needed=225
            require("synth_locale").setKeys("F10","F5")
            tasks.read=function()
                local claims={}
                local parts={{portraitKind=goal,members={row(k,needed-#raw.monsters)}}}
                local model={scoutClaims=claims,routeNotice={scouting=true,sections=limit.sections(parts,claims)}}
                local p={search=tasks.forecast(raw,db,settings,{}),rows={}}
                return p,model
            end
            local function refresh(kept)
                local log
                tracker.command("refresh",true,prefs,locks,locks,db,true,function(t) log=t end)
                assert(log:find("retained="..tostring(kept),1,true),log)
            end
            local function remaining(n,training)
                local hud=tracker.remaining(raw,true)
                local left,t=counts({{members=hud.items}})
                assert(left==n and t==training,left.." / "..t)
                if needed-#raw.monsters>n then
                    assert((hud.note or hud.status):find("F10",1,true))
                end
            end
            refresh(false)
            remaining(100,0)
            for i=1,73 do add(tostring(i),k) end
            remaining(27,0)
            refresh(true)
            remaining(27,0)
            for i=74,100 do add(tostring(i),k) end
            remaining(0,0)
            refresh(true)
            remaining(100,0)
            for i=101,200 do add(tostring(i),k) end
            remaining(0,0)
            refresh(true)
            remaining(25,0)
            for i=201,225 do add(tostring(i),k) end
            assert(not tracker.remaining(raw,true))
        """)

    def test_lost_parent_cannot_overfill_or_starve_required_rows(self):
        self.vm.execute("""
            local state={}
            local rows={row(k,100,"optional"),row(s,7)}
            local hud=limit.hud(state,rows)
            assert(hud.items[1].count==93 and hud.items[2].count==7)
            hud=limit.hud(state,{row(k,100,"optional")})
            assert(hud.items[1].count==93 and hud.note)
            local training=row(d,1,"training")
            training.uid="train"
            hud=limit.hud(state,{row(k,7,"optional"),training})
            assert(#hud.items==1 and hud.items[1]==training and hud.note:find("F6",1,true))
            hud=limit.hud(state,{row(k,7,"optional"),training},true)
            assert(#hud.items==2 and hud.items[1].count==7 and not hud.note)
        """)
