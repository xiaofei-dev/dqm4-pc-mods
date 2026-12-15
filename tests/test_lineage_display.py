"""Four-grandparent portraits distinguish living offspring from future ones."""
import unittest

import test_route_picture


class LineageDisplayTests(unittest.TestCase):
    def setUp(self):
        test_route_picture.RoutePictureTests.setUp(self)
        self.vm.execute("""
            require('synth_locale').set('zh-Hans')
            recipes=require('species_recipes')
            pictures=require('route_picture')
            trees=require('plan_tree')
            db={species={},skills={}}
            local names=require('local_names').species
            for _,v in pairs(recipes.species) do db.species[v[1]]={name=names[v[1]],rank=v[3]} end
            function k(n) return recipes.species[n][1] end
            function checkLiving(node,kind)
                assert(node.kind==kind and node.name==db.species[kind].name,node.name)
                assert(node.lineageMet==true,node.name)
                assert(not node.first.lineageMet and not node.second.lineageMet)
            end
            function section(row,title)
                for _,s in ipairs(row.sections) do
                    if s.label==title then return s.text end
                end
                error(title)
            end
            function dragonPages(model)
                for _,row in ipairs(model.rows) do
                    if row.id==k(534) then return row,assert(model.planTree(row).rows[1]) end
                end
                error('Missing dragon goal')
            end
            function dragon()
                -- The outer goal owns the finished carrier. It has the
                -- same species as one of its own grandparents.
                local raw={monsters={},registered={},pairSession='local',pedigree={
                    ['1']={k(551),k(533)},['5']={k(331),k(366)}}}
                for i,n in ipairs({533,519,526,469,331,551}) do
                    raw.monsters[i]=mon(tostring(i),k(n))
                    raw.registered[k(n)]=true
                end
                local options={wantedEnabled=true,wantedSpecies={k(486),k(534)},
                    wantedIgnoreLimits=true,maxPlus=100,thresholds={}}
                local function query(a,b)
                    return (a..b=='23' or a..b=='32') and {k(526)} or {}
                end
                local function preview()
                    return {slots=2,skills={{id='t',points=0},{id='u',points=0}}}
                end
                local s=assert(P.begin(raw,db,nil,query,preview,nil,assert(P.prepare(raw,options))))
                s.moleDlc=true
                local rows=run(s)
                assert(#rows==1 and s.wantedRoute.goals[k(534)].shared[k(486)])
                return dragonPages(view.model(raw,db,options,s.wantedRoute,rows))
            end
            function finishedDragon(limit,four)
                R.forgetRoutes(db)
                local ids=four and {k(486),k(575),k(534),k(523)} or {k(486),k(534)}
                local raw={monsters={},registered={},pairSession='case'..limit..tostring(four),pedigree={
                    ['1']={k(551),k(533)},['2']={k(519),k(526)},['5']={k(331),k(366)}}}
                for i,n in ipairs({533,526,551,469,331}) do raw.monsters[i]=mon(tostring(i),k(n),100) end
                for _,n in ipairs({533,526,551,469,331,519,366}) do raw.registered[k(n)]=true end
                -- The second target can also use parent 1 in a legitimate 499 × 533 → 481 cross.
                if four then
                    raw.monsters[6]=mon('6',k(499),100)
                    raw.registered[k(499)]=true
                end
                local options={wantedEnabled=true,wantedSpecies=ids,wantedIgnoreLimits=true,maxPlus=100,
                    protectMaxPlus=false,thresholds={},moleDlc=true,treeLocks=four and {[k(523)]=true} or {}}
                local skills={}
                for i,id in ipairs({'a','b','c','d','e','f'}) do
                    db.skills[id]={name=id}
                    skills[i]={id=id,points=0}
                    if i<=limit then options.thresholds[id]=1 end
                end
                -- Three protected skills require inheritance from both sides.
                raw.monsters[1].skills={skills[1],skills[3],skills[5]}
                raw.monsters[2].skills={skills[2],skills[4],skills[6]}
                local competing=false
                local function query(a,b)
                    if four and (a..b=='16' or a..b=='61') then competing=true;return {k(481)} end
                    return (a..b=='12' or a..b=='21') and {k(534)} or {}
                end
                local function preview(a,b)
                    local candidates={}
                    for _,uid in ipairs({a,b}) do
                        for _,skill in ipairs(raw.monsters[tonumber(uid)].skills) do candidates[#candidates+1]=skill end
                    end
                    return {slots=3,skills=candidates}
                end
                local s=assert(P.begin(raw,db,nil,query,preview,nil,assert(P.prepare(raw,options))))
                s.moleDlc=true
                -- A locked fourth goal can reserve more than the one-copy default.
                local rows
                for pass=1,100 do
                    local done,result=P.step(s,100,0.1)
                    assert(done~=nil,tostring(result))
                    if done then rows=result;break end
                end
                assert(rows)
                assert(not four or competing,'missing competing offer')
                local route=s.wantedRoute
                local plan=route.goals[k(534)]
                local detail,tree=dragonPages(view.model(raw,db,options,route,rows))
                assert(#rows==1 and rows[1].species==k(534) and rows[1].wantedFinal)
                assert(plan.missing==0 and plan.ready==1 and not plan.manual)
                assert(not route.held['1'] and not route.held['2'] and not detail.lineagePreview)
                checkKept(rows[1],options.thresholds,limit)
                for _,row in ipairs({detail,tree}) do
                    local root=assert(row.routePicture)
                    local king,god=root.first,root.second
                    if king.kind==k(526) then king,god=god,king end
                    checkLiving(king,k(533))
                    checkLiving(god,k(526))
                    assert(king.uid=='1' and god.uid=='2')
                end
                for _,section in ipairs(require('scout_tasks').sections(raw,db,s.wanted,route,true,{})) do
                    if section.portraitKind==k(534) or section.portraitKind==k(486) then
                        assert(#section.members==0,section.portraitKind)
                    end
                end
            end
            function checkKept(row,minimum,limit)
                local kept,missing,n={},{},0
                assert(#row.skills==3)
                for _,id in ipairs(row.skills) do
                    assert(not kept[id])
                    kept[id]=true
                end
                for id in pairs(minimum) do
                    if not kept[id] then missing[id]=true;n=n+1 end
                end
                assert(n==math.max(0,limit-3),n)
                for id,copies in pairs(row.xReserveLoss or {}) do
                    assert(missing[id] and copies==1,id)
                    missing[id]=nil
                end
                assert(not next(missing) and (n>0 or not row.xReserveLoss))
            end
            function singleConfig(overrides,scarce,alternate,autoX)
                -- S keeps the opt-in preview. X gets the unlock in a normal search.
                if not autoX then
                    -- Both targets must be S here: 534 is an intermediate
                    -- for 486 and otherwise inherits that X route's priority.
                    for _,id in ipairs({k(534),k(486)}) do
                        db.species[id].rank='S'
                        G.build(db).rank[id]=G.grade('S')
                    end
                end
                local settings={wantedEnabled=true,wantedSpecies={k(486),k(534)},wantedIgnoreLimits=true,
                    maxPlus=100,protectMaxPlus=false,overrides=overrides or {},moleDlc=true}
                local raw={monsters={},registered={},pairSession='single',pedigree={
                    ['1']={k(551),k(533)},['2']={k(519),k(526)}}}
                -- Two young monsters hold the spare skills. A third adult is
                -- eligible but must never enter the single-pair query.
                local ids=alternate and {533,526,551,519,469} or {533,526,1,2,469}
                for i,n in ipairs(ids) do
                    raw.monsters[i]=mon(tostring(i),k(n),(i==3 or i==4) and 1 or 100)
                    raw.registered[k(n)]=true
                end
                -- Give each talent one native owner, so the real policy recommends two.
                db.maxPoints,db.evolutions,db.recipeGroups={},{},{}
                for i,id in ipairs({'a','b','c','d','e','f','t','u'}) do
                    db.skills[id]={name=id}
                    db.maxPoints[id]=100
                    if i<=6 then db.species[k(i)].innate=id end
                end
                for i,list in ipairs({'abc','def','abc','def','tu'}) do
                    local slots={}
                    for id in list:gmatch('.') do
                        if i<=2 or not (scarce and scarce[id]) then slots[#slots+1]={id=id,points=0} end
                    end
                    raw.monsters[i].skills=slots
                end
                local index=assert(require('upgrade_plan').new(db))
                local policy=require('synthesis_settings').policy(settings,db,index,raw.registered)
                for id in ('abcdef'):gmatch('.') do assert(policy.suggested[id]==2,id) end
                local function search(pair,wrong)
                    local calls={}
                    local function query(a,b)
                        calls[#calls+1]=a..b
                        if a..b=='12' or a..b=='21' then return wrong and {k(533)} or {k(533),k(534)} end
                        return {}
                    end
                    local function preview(a,b,child)
                        local candidates={}
                        for _,uid in ipairs({a,b}) do
                            for _,skill in ipairs(raw.monsters[tonumber(uid)].skills) do candidates[#candidates+1]=skill end
                        end
                        return {slots=3,skills=candidates}
                    end
                    local filtered=assert(P.prepare(raw,policy,nil,pair))
                    local s=assert(P.begin(raw,db,index,query,preview,nil,filtered))
                    assert(s.input.smart)
                    if pair then
                        assert(P.restrict(s,{pair}))
                        s.lineagePreview=pair
                    end
                    local rows=run(s)
                    return s,rows,calls
                end
                local ordinary,before=search()
                local goal=ordinary.wantedRoute.goals[k(534)]
                if autoX then return ordinary,before,search,settings,policy,raw end
                assert(#before==0 and goal.finishedLineage and goal.blockedStep.requiredSlots==6)
                local pair=P.lineagePair(raw,db,settings,ordinary.wantedRoute,k(534))
                local detail=dragonPages(view.model(raw,db,settings,ordinary.wantedRoute,before))
                assert((pair~=nil)==(detail.lineagePreview~=nil))
                return pair,search,settings,policy,raw,ordinary.wantedRoute
            end
        """)

    def test_f6_finishes_dragon_before_its_next_goal_without_changing_default_floors(self):
        self.vm.execute("""
            local s,rows,search,settings,policy,raw=singleConfig(nil,nil,false,true)
            local id=k(534)
            local row=assert(rows[1])
            assert(#rows==1 and row.species==id and row.wantedFinal and row.wantedTarget)
            assert(row.a..row.b=='12' or row.a..row.b=='21')
            assert(s.wantedRoute.goals[id].ready==1 and not s.lineagePreview and not s.onlyPairs)
            assert(not next(settings.overrides))
            local floors={}
            for talent in ('abcdef'):gmatch('.') do
                floors[talent]=2
                assert(policy.thresholds[talent]==2 and s.input.parentContext.policy.thresholds[talent]==2)
            end
            checkKept(row,floors,6)
            local selected=assert(P.subset(s,rows))
            assert(#selected==1 and selected[1].species==id)
            checkKept(selected[1],floors,6)
            local batch=require('batch')
            local job=assert(batch.prepare(selected,raw,'room',s.input.parentContext.policy))
            assert(batch.confirm(job,raw,'room'))
            -- An unavailable native child must not turn into an unprotected parent copy.
            local _,wrong=search(nil,true)
            assert(#wrong==0)
            raw.registered[id]=true
            local done,again=search()
            -- Registration ends the original X goal. These two parents
            -- are still present in this fixture and supply a different X.
            assert(not done.wantedRoute.goals[id] and #again==1)
            assert(again[1].species==id and again[1].xRouteGoal==k(486) and not again[1].wantedFinal)
            raw.registered[k(486)]=true
            local released,cleanup=search()
            assert(not released.wantedRoute and #cleanup==0)
        """)

    def test_lineage_preview_queries_only_the_selected_pair_and_preserves_settings(self):
        self.vm.execute("""
            local pair,search,settings,policy,raw,route=singleConfig()
            assert(pair and pair.species==k(534))
            local s,rows,calls=search(pair)
            local preview=s.input.parentContext.policy
            assert(s.total==1 and #calls==1 and calls[1]==pair.a..pair.b)
            assert(P.matchesLineage(pair,rows) and rows[1].wantedFinal)
            for id in ('abcdef'):gmatch('.') do
                assert(pair.reduce[id]==2 and preview.thresholds[id]==1)
                assert(policy.thresholds[id]==2 and policy.suggested[id]==2 and route.scoutPolicy.thresholds[id]==2)
            end
            assert(not next(settings.overrides) and #settings.wantedSpecies==2 and #policy.wantedSpecies==2)
            local batch=require('batch')
            assert(batch.prepare(rows,raw,'room',preview))
            assert(not batch.prepare(rows,raw,'room',policy))
            local _,again=search()
            assert(#again==0)
        """)

    def test_x_preserves_last_copies_ahead_of_replaceable_manual_reserves(self):
        self.vm.execute("""
            local floors={a=2,b=2,c=2,d=2,e=2,f=2}
            local s,rows,_,settings,policy=singleConfig(floors,{c=true,e=true,f=true},false,true)
            local row=assert(rows[1])
            assert(#rows==1 and row.species==k(534) and row.wantedFinal)
            checkKept(row,floors,6)
            for _,id in ipairs({'a','b','d'}) do assert(row.xReserveLoss[id]==1,id) end
            for id in ('abcdef'):gmatch('.') do
                assert(settings.overrides[id]==2 and policy.thresholds[id]==2)
                assert(s.input.parentContext.policy.thresholds[id]==2)
            end
        """)

    def test_lineage_preview_honors_explicit_floors_and_last_copies(self):
        self.vm.execute("""
            -- Even an override equal to the recommendation is explicit.
            for _,override in ipairs({false,true}) do
                local pair,search,settings,policy,raw=singleConfig(override and {f=2} or {},not override and {f=true})
                assert(pair and (not override or not pair.reduce.f))
                local s,rows=search(pair)
                local preview=s.input.parentContext.policy
                assert(P.matchesLineage(pair,rows) and preview.thresholds.f==(override and 2 or 1))
                local kept={}
                for _,id in ipairs(rows[1].skills) do kept[id]=true end
                assert(kept.f)
                local batch=require('batch')
                assert(batch.prepare(rows,raw,'room',preview))
                rows[1].skills={'a','b','c'}
                assert(not batch.prepare(rows,raw,'room',preview))
            end
            assert(not singleConfig({a=2,b=2,c=2,d=2}))
            assert(not singleConfig({}, {a=true,b=true,d=true,e=true}))
        """)

    def test_lineage_preview_cannot_lower_a_rare_default_even_with_stale_reductions(self):
        self.vm.execute("""
            local pair,_,settings,policy,raw,route=singleConfig()
            local id=assert(next(pair.reduce))
            for _,p in ipairs({policy,route.scoutPolicy}) do
                p.coopRare={[id]=true}
                p.thresholds[id]=99
            end
            policy.suggested[id]=99
            local fresh=P.lineagePair(raw,db,settings,route,k(534))
            assert(not fresh or not fresh.reduce[id])
            pair.reduce[id]=99
            local filter=assert(P.prepare(raw,policy,nil,pair))
            assert(filter.policy.coopRare[id] and filter.policy.thresholds[id]==99)
        """)

    def test_lineage_preview_rejects_changed_ancestry_other_births_and_extra_pairs(self):
        self.vm.execute("""
            local pair,search,settings,_,raw,route=singleConfig()
            local _,rows=search(pair,true)
            assert(#rows==0 and not P.matchesLineage(pair,rows))
            local row={a=pair.a,b=pair.b,species=pair.species,wantedTarget=pair.species}
            assert(not P.matchesLineage(pair,{row,row}))
            row.species=k(533)
            assert(not P.matchesLineage(pair,{row}))
            row.species,row.b=pair.species,'5'
            assert(not P.matchesLineage(pair,{row}))
            raw.pedigree['2']={k(551),k(526)}
            assert(not P.lineagePair(raw,db,settings,route,k(534)))
            -- Even a matching stale step cannot invent a four-way recipe.
            local step=route.goals[k(534)].branches[1]
            step.b=G.carrier(k(551),k(526))
            assert(not P.lineagePair(raw,db,settings,route,k(534)))
        """)

    def test_finished_lineage_precedes_rebuilding_from_young_grandparents(self):
        self.vm.execute("""
            local pair,search=singleConfig({},nil,true)
            local _,rows=search(assert(pair))
            assert(P.matchesLineage(pair,rows))
        """)

    def test_finished_dragon_and_its_next_goal_keep_both_lineages(self):
        for limit in (0, 3, 5, 6):
            with self.subTest(reserved=limit):
                self.vm.globals().finishedDragon(limit, False)

    def test_finished_dragon_with_a_competing_offer_and_four_targets(self):
        for limit in (0, 3, 5, 6):
            with self.subTest(reserved=limit):
                self.vm.globals().finishedDragon(limit, True)

    def test_shared_dragon_shows_the_existing_carrier_beside_a_pending_birth(self):
        self.vm.execute("""
            local detail,tree=dragon()
            for _,row in ipairs({detail,tree}) do
                local root=row.routePicture
                checkLiving(root.first,k(533))
                assert(root.second.kind==k(526) and root.second.state=='batch')
                assert(not root.second.lineageMet and not root.lineageMet)
            end
            assert(tree.routePicture.first.uid=='1')
            local recipe=section(detail,'四体合成配方')
            assert(recipe:find('极龙王',1,true) and recipe:find('血统已满足',1,true),recipe)
            local parents=section(tree,'直接所需的亲本')
            assert(parents:find('极龙王',1,true) and parents:find('血统已满足',1,true),parents)
        """)

    def test_before_scan_alternative_grouping_is_display_only(self):
        self.vm.execute("""
            -- The actual child has the first and fourth grandparents. A
            -- pedigree for a monster that left the paddock is not enough.
            local goal=k(534)
            local raw={monsters={mon('x',k(1),1)},registered={},
                pedigree={x={k(526),k(533)},gone={k(551),k(519)}}}
            local options={wantedEnabled=true,wantedSpecies={goal}}
            local detail,tree=dragonPages(view.model(raw,db,options))
            for _,r in ipairs({detail,tree}) do
                local living,other=r.routePicture.first,r.routePicture.second
                if not living.lineageMet then living,other=other,living end
                checkLiving(living,k(1))
                assert(G.carrier(living.first.kind,living.second.kind)==G.carrier(k(533),k(526)))
                assert(G.carrier(other.first.kind,other.second.kind)==G.carrier(k(551),k(519)))
                assert(not other.lineageMet and not other.kind)
            end
            local parents=section(tree,'直接所需的亲本')
            assert(parents:find('血统已满足',1,true) and parents:find('Lv.1 → 10',1,true),parents)
            local built=trees.build(raw,db,goal)
            assert(built.count==0 and not next(built.materials) and not next(trees.materials(raw,db,goal)))
            assert(not options.treeLocks)
        """)

    def test_every_shipped_pairing_recognizes_both_actual_parents(self):
        self.vm.execute("""
            local g=G.build(db)
            local total=0
            for _,r in ipairs(recipes.recipes) do
                if r[5] then
                    local goal=k(r[1])
                    local count=0
                    for _,rule in ipairs(g.rules[goal]) do
                        local a,b=g.carriers[rule[1]],g.carriers[rule[2]]
                        if a and b then
                            -- Reverse both the slot order and the ancestry.
                            local pedigree={x={a[2],a[1]},y={b[2],b[1]}}
                            local raw={registered={},monsters={mon('x',k(1)),mon('y',k(2))},pedigree=pedigree}
                            local plan={recipe=rule}
                            local route={goals={[goal]=plan},rows={{a='y',b='x',species=goal}}}
                            local context={db=db,graph=g,rows=route.rows,stock={},pedigree=pedigree,
                                kindByUid={x=k(1),y=k(2)}}
                            local detail=pictures.build(context,goal,plan)
                            local tree=trees.build(raw,db,goal,route)
                            assert(tree.count==2 and tree.steps==1)
                            assert(detail and tree.rows[1].routePicture,goal)
                            for _,root in ipairs({detail,tree.rows[1].routePicture}) do
                                checkLiving(root.first,k(2))
                                checkLiving(root.second,k(1))
                                assert(not root.lineageMet)
                            end
                            count=count+1
                        end
                    end
                    assert(count==3,goal)
                    total=total+1
                end
            end
            assert(total>=22)
        """)

    def test_one_living_carrier_cannot_fill_both_identical_slots(self):
        self.vm.execute("""
            local ab=G.carrier('A','B')
            local s,g=source({mon('1','Existing'),mon('2','A'),mon('3','B')},
                {T={{ab,ab}},[ab]={{'A','B'}}},{['23']={'Next'}},{'T'},nil,nil,{['1']={'A','B'}})
            g.carriers[ab]={'A','B'};g.rank[ab]=nil
            local rows=run(s)
            local model=view.model(s.raw,s.db,opts,s.wantedRoute,rows)
            local row=model.rows[1]
            for _,r in ipairs({row,assert(model.planTree(row).rows[1])}) do
                local living,pending=r.routePicture.first,r.routePicture.second
                if living.kind=='Next' then living,pending=pending,living end
                assert(living.kind=='Existing' and living.name=='Existing' and living.lineageMet==true)
                assert(pending.kind=='Next' and pending.state=='batch' and not pending.lineageMet)
            end
        """)

    def test_stock_and_unrelated_ancestry_do_not_prove_lineage(self):
        self.vm.execute("""
            local raw={monsters={},registered={},pedigree={['1']={k(433),k(410)}}}
            for i,n in ipairs({533,551,519,526}) do raw.monsters[i]=mon(tostring(i),k(n)) end
            local options={wantedEnabled=true,wantedSpecies={k(534)}}
            local function check(node)
                assert(not node.lineageMet)
                if node.first then check(node.first);check(node.second) end
            end
            local detail,tree=dragonPages(view.model(raw,db,options))
            check(detail.routePicture)
            check(tree.routePicture)
        """)

    def test_real_hub_renders_portrait_name_and_one_completed_label(self):
        test_route_picture.RoutePictureTests._render(self,"""
            local detail,tree=dragon()
            for _,row in ipairs({detail,tree}) do
                local text,icons={},{}
                local helpers={surface=function() return U.border('background') end,
                    label=function(value,...)
                        if value:find('血统已满足',1,true) then text.met=(text.met or 0)+1 end
                        if value=='极龙王' then text.names=(text.names or 0)+1 end
                        return U.text(value,...)
                    end,
                    portrait=function(kind,size)
                        icons[kind]=(icons[kind] or 0)+1
                        return U.sized(widget('Image'),size,size)
                    end}
                assert(renderer.mount({width=1051,detailBase=484},widget('VerticalBox'),row,helpers))
                -- The carrier and its grandparent each have their own card.
                assert(icons[k(533)]==2 and text.names==2 and text.met==1)
            end
        """)
