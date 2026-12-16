"""A single count for the Monsterpedia goal and all pages of its recipe."""
import unittest

import test_plan_tree
import test_scout_tasks


class DexEstimateTests(unittest.TestCase):
    def setUp(self):
        test_plan_tree.PlanTreeTests.setUp(self)
        self.vm.execute("""
            function compare(model,goal,n,scanned,bound)
                local row
                for _,item in ipairs(model.rows) do if item.id==goal then row=item end end
                assert(row,goal)
                model.ensureDetails(row)
                assert(row.remaining==n,goal..' expected '..tostring(n)..' got '..tostring(row.remaining))
                assert(row.scanned==scanned and row.lowerBound==not not bound,row.estimate)
                local text=require('synthesis_count').label(n,bound,scanned)
                assert(row.estimate==text,row.estimate)
                for _,s in ipairs(row.sections or {}) do
                    if s.countSummary then assert(s.text==text,s.text) end
                end
                local page=model.planTree(row)
                if row.facets.collected or row.advisory then assert(not page);return row end
                assert(page.routeEstimate==text and page.rows[1].estimate==text)
                assert(page.rows[1].remaining==n and page.rows[1].lowerBound==row.lowerBound)
                return row,page
            end
        """)

    def test_distinct_copy_required_in_each_branch_and_no_reference_locks(self):
        self.vm.execute("""
            local s=source({mon('1','X'),mon('2','A'),mon('3','B')},
                {T={{'X','X'}},X={{'A','B'}}},{},{'T'})
            local options={wantedEnabled=true,wantedSpecies={'T'},moleDlc=false}
            local m=view.model(s.raw,s.db,options)
            local row,guide=compare(m,'T',2,false)
            assert(not row.treeLocked and #guide.rows==2)
            local root=guide.rows[1].routePicture
            assert(root.first.uid=='1' and root.second.first.uid=='2' and root.second.second.uid=='3')
            assert(s.raw.monsters[1].kind=='X' and not s.raw.monsters[1].favorite)
            options.wantedSpecies={}
            local preview=view.model(s.raw,s.db,options)
            assert(not preview.rows[1].sections and not preview.rows[1].estimate)
            compare(preview,'T',2,false)
            table.insert(s.raw.monsters,mon('4','X'))
            compare(view.model(s.raw,s.db,options),'T',1,false)
            s.raw.registered.T=true
            compare(view.model(s.raw,s.db,options),'T',0,false)
        """)

    def test_nested_low_level_four_grandparent_carriers_are_already_made(self):
        self.vm.execute("""
            local ab,cd=G.carrier('A','B'),G.carrier('C','D')
            local s,g=source({mon('1','A',1),mon('2','Y',1),mon('3','D')},
                {T={{'X','D'}},X={{ab,cd}},[ab]={{'A','B'}},[cd]={{'C','D'}}},
                {},{'T'},nil,nil,{['1']={'A','B'},['2']={'D','C'}})
            g.carriers[ab],g.carriers[cd]={'A','B'},{'C','D'}
            g.rank[ab],g.rank[cd]=nil,nil
            local row,page=compare(view.model(s.raw,s.db,opts),'T',2,false)
            local sub=page.rows[2].routePicture
            assert(sub.first.lineageMet and sub.second.lineageMet)
            assert(sub.first.uid=='1' and sub.second.uid=='2' and sub.first.threshold==10)
            local route={goals={T={minLevel=38,training={A=1,Y=1},held={['1']=ab,['2']=cd,['3']='D'},
                branches={{out='X',a=ab,b=cd,leftUid='1',rightUid='2'},
                          {out='T',a='X',b='D',leftStep=1,rightUid='3'}}}}}
            local live,checked=compare(view.model(s.raw,s.db,opts,route),'T',2,true)
            assert(checked.rows[2].routePicture.first.threshold==38)
        """)

    def test_shortcut_replaces_one_repeated_occurrence_and_includes_current_batch(self):
        self.vm.execute("""
            local s,g=source({mon('1','A'),mon('2','B'),mon('3','C'),mon('4','D')},
                {T={{'X','X'}},X={{'A','B'},{'C','D'}}},{},{'T'})
            g.group={X='beast'}
            s.raw.registered.X=true
            local p={manual=true,blockers={reserve=true},remaining=3,
                branches={{out='X',a='A',b='B',leftUid='1',rightUid='2',blockedReason='reserve'},
                          {out='X',a='C',b='D',leftUid='3',rightUid='4'},
                          {out='T',a='X',b='X',leftStep=1,rightStep=2}}}
            local route={goals={T=p}}
            local row,page=compare(view.model(s.raw,s.db,opts,route),'T',2,true)
            assert(page.rows[1].routePicture.first.state=='scout')
            route.rows={{species='T',a='1',b='2',wantedTarget='T'}}
            compare(view.model(s.raw,s.db,opts,route),'T',1,true)
            route.rows={}
            p.feasibility={impossible=true}
            -- The failed proof concerns stock only. A complete catch
            -- shortcut is still usable until its DLC source disappears.
            compare(view.model(s.raw,s.db,opts,route),'T',2,true)
            opts.moleDlc=false
            compare(view.model(s.raw,s.db,opts,route),'T',nil,true)
        """)

    def test_partial_tree_is_a_bound_and_unknown_root_has_no_fake_zero(self):
        self.vm.execute("""
            local s=source({mon('1','B')},{T={{'A','B'}}},{},{'T'})
            local m=view.model(s.raw,s.db,opts)
            compare(m,'T',1,false,true)
            s.db.wantedGraph.rules.T={}
            compare(view.model(s.raw,s.db,opts),'T',nil,false)
        """)

    def test_confirmed_deep_route_count_is_visible_in_all_languages(self):
        self.vm.execute("""
            local s,rows=chain()
            local locale=require('synth_locale')
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local row,guide=compare(view.model(s.raw,s.db,opts,s.wantedRoute,rows),'T',3,true)
                assert(#guide.rows==3 and guide.rows[1].sections[#guide.rows[1].sections].countSummary)
                assert(row.estimate:find('3',1,true))
            end
        """)

    def test_complete_scouting_path_supplies_missing_branches_in_field_and_f6(self):
        self.vm.execute(test_scout_tasks.DATA)
        self.vm.execute("""
            -- Cheiron cannot be made with the four current monsters alone.
            -- Its missing Dragon Machine can be caught in Mole Hole, or
            -- obtained from a longer chain of field recruits with DLC off.
            local function check(route,n)
                local model=view.model(raw,db,settings,route)
                local row,page=compare(model,goal,n,true)
                local first=row.sections[1]
                assert(first.scoutGuide and first.complete and #first.items>0)
                local total=0
                for _,branch in ipairs(page.rows) do
                    local picture=branch.routePicture
                    if picture and not picture.uid then total=total+branch.amount end
                end
                assert(total==n)
            end
            for _,dlc in ipairs({true,false}) do
                settings.moleDlc=dlc
                local expected=dlc and 4 or 14
                local items,claims,field=plan(dlc)
                check(field.wantedRoute,expected)
                local filter=assert(P.prepare(raw,settings))
                local function native() return {} end
                local function preview() return {slots=1,skills={{id='t',points=20}}} end
                local s=assert(P.begin(raw,db,nil,native,preview,nil,filter))
                s.moleDlc=dlc
                for i=1,100 do
                    local done,rows=P.step(s,100,0.1)
                    assert(done~=nil,tostring(rows))
                    if done then break end
                end
                local p=s.wantedRoute.goals[goal]
                assert(p.feasibility.impossible and p.remaining==4)
                check(s.wantedRoute,expected)
            end
        """)
