"""The navigable plan and the material lock must describe the same physical copies."""
import unittest

import test_route_picture
import test_scout_tasks


class PlanTreeTests(unittest.TestCase):
    def setUp(self):
        test_route_picture.RoutePictureTests.setUp(self)
        self.vm.execute("""
            tree=require('plan_tree')
            function fixture(id,letters)
                local db={species={},wantedGraph={rules={},carriers={},rank={},outputs={},group={}}}
                for ch in (letters or 'ABCDTXY'):gmatch('.') do
                    db.species[ch]={name=ch,rank='A'}
                    db.wantedGraph.rank[ch]=7
                    db.wantedGraph.group[ch]='beast'
                end
                local plan={held={},branches={}}
                local route={goals={[id]=plan},held={},rows={}}
                local raw={monsters={},registered={},pedigree={}}
                return raw,db,route,plan,db.wantedGraph
            end
        """)

    def test_deep_checked_plan_uses_the_actual_recipe_and_both_live_parents(self):
        self.vm.execute("""
            local s,rows=chain()
            local t=tree.build(s.raw,s.db,'T',s.wantedRoute,rows)
            assert(t.count==4 and t.steps==3 and #t.rows==3)
            local one,two,three=t.rows[1],t.rows[2],t.rows[3]
            assert(one.portraitKind=='T' and one.routePicture.first.branch==2)
            assert(two.portraitKind=='Step2' and two.routePicture.first.branch==3)
            assert(three.portraitKind=='Step1' and three.routePicture.state=='batch')
            assert(three.routePicture.first.uid=='1' and three.routePicture.second.uid=='2')
            assert(one.routePicture.second.uid=='4' and one.routePicture.second.state=='held')
            assert(t.materials['1']=='A' and t.materials['4']=='D')
            assert(not one.routePicture.first.first.first)
            local unchecked=tree.build(s.raw,s.db,'T',s.wantedRoute,{})
            for _,r in ipairs(unchecked.rows) do assert(r.routePicture.state~='batch') end
            assert(not unchecked.materials['1'] and not unchecked.materials['2'])
            local options={wantedEnabled=true,wantedSpecies={'T'}}
            local model=view.model(s.raw,s.db,options,s.wantedRoute,rows)
            local page=model.planTree(model.rows[1])
            assert(page.treeGoal=='T' and #page.rows==3 and page.rows[1].routePicture.first.branch==2)
        """)

    def test_identical_species_different_slots_and_training(self):
        self.vm.execute("""
            local raw,db,route,p=fixture('T')
            raw.monsters={mon('1','A'),mon('2','A',1),mon('3','A'),mon('4','B'),mon('5','B')}
            p.branches={{out='X',a='A',b='B',leftUid='1',rightUid='4'},
                {out='T',a='X',b='A',leftStep=1,rightUid='2'}}
            p.gateTrainingById={['2']=27}
            local t=tree.build(raw,db,'T',route,nil,nil,{locked={['2']=true}})
            local root=t.rows[1].routePicture
            assert(t.count==3 and t.materials['2']=='A' and not t.materials['3'] and not t.materials['5'])
            assert(root.first.first.uid=='1' and root.second.uid=='2' and root.second.locked)
            assert(root.second.threshold==27 and root.second.caption:find('27'))
            raw.monsters[1].party=true
            route.blocked={['4']=true}
            local kept=tree.materials(raw,db,'T',route)
            assert(kept['2'] and not kept['1'] and not kept['4'])
            raw.registered.T=true
            assert(not next(tree.materials(raw,db,'T',route)))
            assert(not tree.build(raw,db,'T',route).rows[1])
        """)

    def test_scout_shortcut_removes_only_the_replaced_occurrence(self):
        self.vm.execute("""
            local raw,db,route,p,g=fixture('T')
            raw.monsters={mon('1','A'),mon('2','B'),mon('3','A'),mon('4','B')}
            p.branches={{out='X',a='A',b='B',leftUid='1',rightUid='2',blockedReason='reserve'},
                {out='X',a='A',b='B',leftUid='3',rightUid='4'},
                {out='T',a='X',b='X',leftStep=1,rightStep=2}}
            p.held={['1']='X'}
            raw.registered.X=true
            p.blockers={reserve=true}
            local claims={walked={T=true},owners={}}
            local ctx={graph=g,db=db,stock={},registered=raw.registered,familyName=function() return 'family' end,
                ledger={used={},target='T',claims=claims}}
            local extra=assert(require('scout_path').shortcuts(ctx,p))
            assert(extra[1].id=='X' and claims.shortcuts.T[1])
            for uid in pairs(ctx.ledger.used) do claims.owners[uid]={target='T'} end
            local t=tree.build(raw,db,'T',route,nil,claims)
            assert(t.count==2 and t.materials['3']=='A' and t.materials['4']=='B')
            assert(not t.materials['1'] and not t.materials['2'])
            local root=t.rows[1].routePicture
            assert(not root.first.first and root.first.state=='scout')
            assert(root.second.first.uid=='3' and root.second.second.uid=='4')
        """)

    def test_missing_left_copy_does_not_borrow_the_concrete_right_copy(self):
        self.vm.execute("""
            local raw,db,route,p=fixture('T')
            raw.monsters={mon('1','A')}
            raw.registered.A=true
            p.branches={{out='T',a='A',b='A',leftMissing=true,rightUid='1'}}
            local t=tree.build(raw,db,'T',route)
            local root=t.rows[1].routePicture
            assert(t.count==1 and root.first.state=='scout' and not root.first.uid and root.second.uid=='1')
        """)

    def test_four_way_cross_has_real_carriers_and_never_locks_consumed_grandparents(self):
        self.vm.execute("""
            local s,g=source({mon('1','A'),mon('2','B'),mon('3','Existing')},{},
                {['12']={'New'}},{'T'},nil,nil,{['3']={'D','C'}})
            local ab,cd=G.carrier('A','B'),G.carrier('C','D')
            g.rules.T={{ab,cd}}
            g.carriers[ab],g.carriers[cd]={'A','B'},{'C','D'}
            s.db.species.C,s.db.species.D={name='C'},{name='D'}
            local route={goals={T={branches={{out='T',a=ab,b=cd,leftParent='1',rightUid='3'}}}},
                rows={{a='1',b='2',species='New',wantedTarget='T'}}}
            local t=tree.build(s.raw,s.db,'T',route)
            local root=t.rows[1].routePicture
            assert(t.count==3 and t.steps==2 and t.materials['3']==cd)
            assert(root.first.kind=='New' and root.first.state=='batch' and root.second.kind=='Existing')
            assert(root.second.first.kind=='D' and root.second.second.kind=='C')
            assert(root.second.first.state=='history' and not root.second.first.uid)
            local raw={registered={},monsters={mon('1','New'),mon('2','Existing'),mon('3','A'),mon('4','B')},
                pedigree={['1']={'A','B'},['2']={'D','C'}}}
            route.goals.T={recipe={ab,cd}}
            route.rows={{a='2',b='1',species='T'}}
            local final=tree.build(raw,s.db,'T',route)
            local birth=final.rows[1].routePicture
            assert(final.count==2 and final.steps==1 and not final.materials['3'] and not final.materials['4'])
            assert(final.materials['1']==ab and final.materials['2']==cd)
            assert(birth.state=='batch' and birth.first.first.kind=='D' and birth.second.second.kind=='B')
        """)

    def test_shared_dependency_is_a_subtree_only(self):
        self.vm.execute("""
            local raw,db,route,p=fixture('T')
            raw.monsters={mon('1','A'),mon('2','B'),mon('3','C'),mon('4','D')}
            p.branches={{out='Y',a='X',b='C',leftParent='1',rightUid='3'},
                {out='T',a='Y',b='D',leftStep=1,rightUid='4'}}
            route.rows={{a='1',b='2',species='X',wantedTarget='T',alsoTargets={Y=true}}}
            route.goals.Y={shared={T=true}}
            local t=tree.build(raw,db,'Y',route)
            assert(t.count==3 and t.steps==2 and not t.materials['4'])
            assert(t.rows[1].routePicture.first.state=='batch' and t.rows[1].routePicture.second.uid=='3')
        """)

    def test_new_save_repeated_recipe_dag_does_not_expand_exponentially(self):
        self.vm.execute("""
            local raw,db,route,p,g=fixture('T','ABCDEFGHIJKLMNOPQRST')
            local node={id='A',mole=true}
            raw.registered.A=true
            for code=66,84 do node={id=string.char(code),a=node,b=node} end
            local claims={recipes={T={{node=node,n=1}}}}
            local result=tree.build(raw,db,'T',route,nil,claims)
            assert(result.count==0 and result.steps==2^19-1 and #result.rows==19 and not result.truncated)
            assert(result.rows[19].amount==2^18 and result.rows[19].routePicture.first.amount==2^19)
            assert(result.rows[1].routePicture.first.branch==result.rows[1].routePicture.second.branch)
            local fam=string.char(0)..'fbeast:B'
            p.recipe={fam,'A'}
            local incomplete=tree.build(raw,db,'T',route)
            assert(not incomplete.rows[1].routePicture.first.kind)
            assert(incomplete.rows[1].routePicture.first.name:find('B') and not incomplete.rows[1].brief:find('%z'))
            p.recipe={'T','T'}
            local cycle=tree.build(raw,db,'T',route)
            assert(#cycle.rows==1 and cycle.rows[1].routePicture.first.state=='unknown')
        """)

    def test_no_umg_or_view_dependencies_in_material_extraction(self):
        self.vm.execute("""
            package.loaded['plan_tree']=nil
            for _,key in ipairs({'mh.ui','wanted_view','route_picture','synth_locale','route_advice','scout_path'}) do
                package.loaded[key]=nil
                package.preload[key]=function() error('unexpected dependency: '..key) end
            end
            local raw,db,route,p=fixture('T')
            raw.monsters={mon('1','A'),mon('2','B'),mon('3','C')}
            local fam=string.char(0)..'fbeast:B'
            local claims={owners={['1']={target='T',slot=fam},['2']={target='T'},['3']={target='X'}}}
            local keep=require('plan_tree').materials(raw,db,'T',route,nil,claims)
            assert(keep['1']==fam and keep['2']=='B' and not keep['3'])
        """)

    def test_diagrams_render_for_deep_routes_in_a_compact_panel(self):
        test_route_picture.RoutePictureTests._render(self, """
            local s,rows=chain()
            local t=tree.build(s.raw,s.db,'T',s.wantedRoute,rows)
            local rendered={}
            local helpers={label=U.text,surface=function() return U.border('background') end,
                glyph=function() return widget('Image') end,
                portrait=function(kind,size)
                    rendered[kind]=true
                    return U.sized(widget('Image'),size,size)
                end}
            for _,row in ipairs(t.rows) do
                local list=widget('VerticalBox')
                assert(renderer.mount({width=850,detailBase=590},list,row,helpers))
                assert(#list.children==1)
            end
            assert(rendered.A and rendered.D and rendered.Step1 and rendered.T)
        """)

    def test_minimal_graph_omits_optional_indices(self):
        self.vm.execute("""
            local raw,db,route,p=fixture('T')
            db.wantedGraph={rules={T={{'A','B'}}}}
            p.recipe={'A','B'}
            local row=tree.build(raw,db,'T',route).rows[1]
            assert(row and not row.rank and row.routePicture.first.kind=='A')
            db.wantedGraph={}
            p.branches={{out='T',a='A',b='B'}}
            assert(tree.build(raw,db,'T',route).rows[1].routePicture.second.kind=='B')
        """)

    def test_dlc_shortcut_does_not_keep_a_hold_from_a_discarded_subtree(self):
        self.vm.execute("""
            local stock={mon('a','A'),mon('b','B'),mon('c','C'),mon('d','D'),mon('e','E'),mon('f','F')}
            local fixture,g=source(stock,{T={{'X','Y'}},X={{'A','B'}},Y={{'C','D'}}},
                {ab={'X'},cd={'Y'},ae={'D'},bf={'D'}},{'T'},nil,{X=true},nil,{t=6})
            g.group={X='material',Y='beast'}
            local f=assert(P.prepare(fixture.raw,{maxPlus=50,wantedSpecies={'T'},treeLocks={T=true},thresholds={t=6}}))
            local s=assert(P.begin(fixture.raw,fixture.db,nil,fixture.children,fixture.readSkills,nil,f))
            s.moleDlc=true
            local done,rows
            repeat
                done,rows=P.step(s,100,0.1)
                assert(done~=nil,tostring(rows))
            until done
            local r=s.wantedRoute
            local claims={}
            local sections=require('scout_tasks').sections(s.raw,s.db,s.wanted,r,true,claims)
            assert(sections[1].members[1].kind=='X')
            local t=tree.build(s.raw,s.db,'T',r,r.rows,claims)
            assert(t.count==2 and t.materials.c=='C' and t.materials.d=='D')
            for _,uid in ipairs({'a','b','c','d','e','f'}) do
                assert((not not r.held[uid])==(not not t.materials[uid]),uid)
                assert((not not r.held[uid])==(not not r.goals.T.held[uid]),uid)
            end
        """)

    def test_real_field_tasks_and_tree_use_the_same_live_ids_and_dlc(self):
        self.vm.execute(test_scout_tasks.DATA)
        self.vm.execute("""
            local function current(dlc)
                local items,claims,p=plan(dlc)
                local t=tree.build(raw,db,goal,p.wantedRoute,nil,claims,{moleDlc=dlc})
                for uid in pairs(claims.owners) do assert(t.materials[uid]) end
                local byUid,scout={},{}
                for _,r in ipairs(t.rows) do
                    byUid[r.routePicture.first.uid or false]=r.routePicture.first
                    byUid[r.routePicture.second.uid or false]=r.routePicture.second
                    for _,n in ipairs({r.routePicture.first,r.routePicture.second}) do
                        if n.state=='scout' and n.kind then scout[n.kind]=true end
                    end
                end
                for uid in pairs(t.materials) do assert(byUid[uid]) end
                return t,scout,byUid
            end
            local t,catches=current(true)
            assert(t.count==4 and #t.rows==4 and catches[d] and not catches[k])
            local base,noDlc=current(false)
            assert(not noDlc[d] and #base.rows>#t.rows)
            raw.registered[d]=nil
            local unexplored,withoutEntry=current(true)
            assert(not withoutEntry[d] and #unexplored.rows>#t.rows)
            local child=add('5',d,1)
            local present,none,byUid=current(true)
            assert(not next(none) and present.count==5 and byUid['5'].threshold==10)
            local ready=add('6',d,100)
            local adults=current(true)
            assert(adults.count==5 and adults.materials['6']==d and not adults.materials['5'])
            ready.party=true
            local changed=current(true)
            assert(changed.count==5 and changed.materials['5']==d and not changed.materials['6'])
        """)

    def test_all_recipes_in_all_locales_are_navigable_without_internal_keys(self):
        self.vm.execute(test_scout_tasks.DATA)
        self.vm.execute("""
            raw.monsters,raw.registered={},{}
            local locale=require('synth_locale')
            local count=0
            for id,m in pairs(db.species) do
                if G.canPlan(db,id) then
                    settings.wantedSpecies={id}
                    local items,claims,p=plan(false)
                    for _,code in ipairs(locale.option('').values) do
                        locale.set(code)
                        local t=tree.build(raw,db,id,p.wantedRoute,nil,claims,{moleDlc=false})
                        assert(#t.rows>=1 and t.steps>=0 and t.count==0 and not t.truncated,id)
                        if t.steps==0 then
                            -- A directly scoutable species needs no synthesis.
                            assert(G.grade(m.rank)<8 and #items==1 and items[1].kind==id,id)
                            assert(#t.rows==1 and t.rows[1].brief==locale.t('待捕获','To scout'),id)
                        end
                        for i,r in ipairs(t.rows) do
                            assert(not r.label:find('%z') and not r.brief:find('%z'),m.name)
                            assert(r.number==i)
                            local function check(n,depth)
                                assert(depth<=3 and n.name and n.caption and not n.name:find('%z'))
                                if n.kind then assert(n.name==db.species[n.kind].name) end
                                if n.branch then assert(t.rows[n.branch].portraitKind==n.kind) end
                                if n.first then check(n.first,depth+1);check(n.second,depth+1) end
                            end
                            if t.steps>0 then check(r.routePicture,1)
                            else assert(not r.routePicture) end
                            for _,s in ipairs(r.sections) do assert(not s.text:find('%z')) end
                        end
                        count=count+1
                    end
                end
            end
            assert(count==9*571)
        """)

    def test_locked_direct_goal_unlocks_x_but_preserves_both_parents_for_s_when_five_talents_need_three_slots(self):
        self.vm.execute(test_scout_tasks.DATA)
        self.vm.execute("""
            db.skills={}
            local god,dragon,orgo,domedi='神さま','しんりゅう','オルゴ・デミーラ','ドメディ'
            for _,id in ipairs({'A','B','C','D','E'}) do db.skills[id]={name='Talent '..id} end
            local function scan(targets,lock,spare,level)
                raw.monsters,raw.registered={},{}
                add('d',domedi,level or 100).skills={{id='A',points=0},{id='B',points=0}}
                add('o',orgo,100).skills={{id='C',points=0},{id='D',points=0},{id='E',points=0}}
                add('f','アントベア',40).skills={{id='F',points=0}}
                -- Two additional copies free the three inheritance slots for Orgo.
                if spare=='new' then
                    add('n',domedi,10).skills={{id='A',points=0},{id='F',points=0}}
                elseif spare then
                    add('s','スライム',1).skills={{id='A',points=0},{id='B',points=0}}
                end
                settings.wantedSpecies=targets
                settings.treeLocks=lock and {[god]=true} or {}
                settings.thresholds={A=1,B=1,C=1,D=1,E=1}
                local filter=assert(P.prepare(raw,settings))
                local function native(a,b)
                    if a..b=='do' or a..b=='od' or a..b=='no' or a..b=='on' then return {god} end
                    if a..b=='df' or a..b=='fd' then return {domedi} end
                    return {}
                end
                local function preview(a,b)
                    local skills={}
                    for _,id in ipairs({a,b}) do
                        for _,skill in ipairs(filter.byId[id].skills) do skills[#skills+1]=skill end
                    end
                    return {slots=3,skills=skills}
                end
                local s=assert(P.begin(raw,db,nil,native,preview,nil,filter))
                s.moleDlc=true
                for i=1,100 do
                    local done,rows=P.step(s,100,0.1)
                    assert(done~=nil,tostring(rows))
                    if done then return rows,s.wantedRoute,s.wantedRoute.goals[god] end
                end
                error('scan stalled')
            end
            -- The actual X registration has priority with or without a
            -- tree lock, whether selected alone or shared with another goal.
            for _,targets in ipairs({{god},{dragon,god},{god,dragon}}) do
                for _,lock in ipairs({false,true}) do
                    local rows,r,p=scan(targets,lock)
                    assert(#rows==1 and rows[1].species==god and rows[1].wantedFinal)
                    local losses=0
                    for _,n in pairs(rows[1].xReserveLoss) do losses=losses+n end
                    assert(losses==2 and #rows[1].skills==3 and p.ready==1)
                    local waiting,low,t=scan(targets,lock,false,1)
                    assert(#waiting==0 and t.blockers.training)
                end
            end
            -- Run the identical recipe as an S target. Neither the shared
            -- dependency nor cleanup may take the protected parents.
            db.species[god].rank='S'
            for _,targets in ipairs({{god},{dragon,god},{god,dragon}}) do
                local rows,r,p=scan(targets,true)
                assert(p.blockers.reserve and p.blockedStep.requiredSlots==5 and p.ready==0)
                assert(p.treeLocked and not p.singleReserve and p.held.o and p.held.d)
                assert(r.held.o and r.held.d and #rows==0)
                assert(p.missing==0 and p.remaining==1 and p.recipe and #p.branches==1,
                    table.concat(targets,'+')..' missing='..p.missing..' remaining='..p.remaining..' branches='..#p.branches)
                local function checkNames(d)
                    local text=require('rare_route_status').message(db,d,settings,true,true)
                    for _,id in ipairs({'A','B','C','D','E'}) do assert(text:find('Talent '..id,1,true),text) end
                end
                checkNames(p)
                for _,dlc in ipairs({false,true}) do
                    local count=0
                    for _,section in ipairs(tasks.sections(raw,db,targets,r,dlc,{})) do
                        for _,m in ipairs(section.members) do
                            if m.kind==domedi or m.kind==orgo or section.portraitKind==god then
                                assert(m.kind==domedi and m.mode=='optional' and m.count==1)
                                count=count+1
                            end
                        end
                    end
                    assert(count==(dlc and 1 or 0))
                end
                local waiting,low,t=scan(targets,true,false,1)
                assert(#waiting==0 and t.blockers.training and low.held.d and low.held.o)
                checkNames(t)
                -- The freshly caught replacement carries one talent that is
                -- already covered. The original can stay at level 1.
                local replacement=scan(targets,true,'new',1)
                assert(#replacement==1 and replacement[1].wantedFinal and replacement[1].species==god)
                assert(replacement[1].a=='n' or replacement[1].b=='n')
                local open,_,q=scan(targets,false)
                assert(not q.treeLocked and q.blockers.reserve)
                assert(q.held.o and q.held.d)
                for _,row in ipairs(open) do assert(row.species~=god) end
                local safe=scan(targets,true,true)
                assert(#safe==1 and safe[1].wantedFinal and safe[1].species==god)
                assert(#safe[1].skills==3)
                local inherited={}
                for _,id in ipairs(safe[1].skills) do inherited[id]=true end
                assert(inherited.C and inherited.D and inherited.E)
            end
        """)

    def test_partial_proof_holds_exact_ingredients_through_recovery_and_talent_mode(self):
        self.vm.execute(test_scout_tasks.DATA)
        self.vm.execute("""
            function finish(scan)
                local n=0
                while n<200 do
                    local done,rows=P.step(scan,100,0.1)
                    assert(done~=nil,tostring(rows))
                    if done then return rows,scan.wantedRoute end
                    n=n+1
                end
                error('stalled')
            end
            function scan(lock,resume,talent)
                local native={['15']={'スライム'},['26']={'スライム'},['37']={'スライム'},['48']={'スライム'},['90']={'スライム'}}
                local f=assert(P.prepare(raw,{wantedSpecies={goal},treeLocks=lock and {[goal]=true} or nil,maxPlus=80,wantedIgnoreLimits=true}))
                local function read(a,b) return native[a..b] or native[b..a] or {} end
                local config,index
                local function preview()
                    if not talent then return {slots=1,skills={{id="t",points=20}}} end
                    return {slots=2,skills={{id="t",points=20},{id="Master",points=0}}}
                end
                if talent then
                    db.skills,db.maxPoints={t={name="T"},Master={name="Master"}},{t=100,Master=100}
                    db.recipeGroups={}; db.evolutions={t="Master"}
                    db.species["スライム"].innate="Master"
                    index=assert(require("upgrade_plan").new(db))
                    config={target="Master",copies=5}
                end
                local s=assert(P.begin(raw,db,index,read,preview,nil,f,config))
                s.moleDlc=true
                if resume then
                    local rs={}
                    for k,v in pairs(native) do rs[#rs+1]={a=k:sub(1,1),b=k:sub(2,2),species=v[1]} end
                    assert(P.restrict(s,rs));s.resume=true
                end
                return finish(s)
            end
            for _,uid in ipairs({'5','6','7','8','9','0'}) do add(uid,'スライム') end
            for _,talent in ipairs({false,true}) do
                raw.registered[goal]=nil
                for _,resume in ipairs({false,true}) do
                    local rows,r=scan(true,resume,talent)
                    local locked=r.goals[goal]
                    assert(locked.treeLocked and not locked.singleReserve and not locked.deferred)
                    -- One missing grandparent in a partial proof can leave a
                    -- second healthy grandparent marked unavailable. Both F6
                    -- and recovery must keep the latter in the paddock.
                    for i=1,4 do assert(locked.held[tostring(i)] and r.held[tostring(i)],i) end
                    for i=5,9 do assert(not r.held[tostring(i)],i) end
                    assert(#rows==1 and rows[1].a=='0' and rows[1].b=='9')
                    if talent then assert(rows[1].goalSkill=='Master') end
                end
                local open,r=scan(false,false,talent)
                local p=r.goals[goal]
                assert(p.treeLocked and not p.singleReserve and #open==1)
                for i=1,4 do assert(p.held[tostring(i)] and r.treeLocksByUid[tostring(i)]) end
                raw.registered[goal]=true
                local released,none=scan(true,false,talent)
                assert(not none and #released==5)
            end
        """)
