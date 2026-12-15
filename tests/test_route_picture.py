"""Native route thumbnails reflect the review selection, never alternative recipes."""
import os
from pathlib import Path
import unittest

import test_species_routes


class RoutePictureTests(unittest.TestCase):
    def setUp(self):
        test_species_routes.SpeciesRouteTests.setUp(self)
        self.vm.execute("""
            view=require('wanted_view')
            opts={wantedEnabled=true,wantedSpecies={'T'}}
            function chain()
                local scan=source({mon('1','A'),mon('2','B'),mon('3','C'),mon('4','D')},
                    {T={{'X','Y'},{'Step2','D'}},Step2={{'Step1','C'}},Step1={{'A','B'}}},
                    {['12']={'Step1'}},{'T'})
                local rows=run(scan)
                return scan,rows
            end
        """)

    def test_selected_route_and_held_individuals_follow_actual_scan(self):
        self.vm.execute("""
            local s,rows=chain()
            local route=s.wantedRoute
            local function goal(selected) return view.model(s.raw,s.db,opts,route,selected).rows[1] end
            local row=goal(rows)
            local tree=row.routePicture
            assert(row.portraitKind=='T' and row.actions[1].id=='removeWanted')
            assert(tree.kind=='T' and tree.first.kind=='Step2' and tree.second.kind=='D')
            assert(tree.second.state=='held' and tree.first.second.state=='held')
            local step=tree.first.first
            assert(step.kind=='Step1' and step.state=='batch')
            assert(step.first.kind=='A' and step.second.kind=='B')
            assert(row.sections[#row.sections].text:find('Step2',1,true))
            local reserves=view.reserves(s.raw,s.db,opts,route).rows
            assert(#reserves==2 and reserves[1].portraitKind=='C' and reserves[2].portraitKind=='D')
            local edited=goal({}).routePicture.first.first
            assert(edited.state~='batch' and not edited.first)
            assert(goal(rows).routePicture.first.first.state=='batch')
            route.goals.T.feasibility={impossible=true}
            assert(not goal(rows).routePicture)
            route.goals.T.feasibility=nil
            route.goals.T.manual=true
            assert(not goal(rows).routePicture)
        """)

    def test_x_tree_keeps_selected_branch_visible_while_a_sibling_is_missing(self):
        self.vm.execute("""
            local ab,cd=G.carrier('A','B'),G.carrier('C','D')
            local s,g=source({mon('1','A'),mon('2','B'),mon('3','C')},
                {T={{ab,cd}},[ab]={{'A','B'}},[cd]={{'C','D'}}},{['12']={'New'}},{'T'},{T='X'})
            g.carriers[ab],g.carriers[cd]={'A','B'},{'C','D'}
            g.rank[ab],g.rank[cd],g.rank.T=nil,nil,9
            local rows=run(s)
            local route=s.wantedRoute
            local plan=route.goals.T
            assert(plan.missing==1 and plan.treeLocked and not plan.singleReserve)
            local function goal(selected) return view.model(s.raw,s.db,opts,route,selected).rows[1] end
            local item=goal(rows)
            assert(item.treeLocked and item.brief=='Breed this batch')
            assert(item.sections[1].text=='A × B → New' and item.routePicture.first.state=='batch')
            assert(item.routePicture.second.state~='batch')
            assert(not goal({}).routePicture and goal({}).brief~='Breed this batch')
            local tree=view.model(s.raw,s.db,opts,route,rows).planTree(item)
            assert(not tree.actions[2] and tree.description:find('lock automatically',1,true))
            local root=tree.rows[1].routePicture
            assert(root.first.kind=='New' and root.first.state=='batch' and root.second.state~='batch')
            assert(root.second.first.locked and not root.second.second.locked)
            plan.manual=nil
            plan.singleReserve=true -- An old partial scan must not describe a one-parent X limit.
            for _,section in ipairs(goal(rows).sections) do
                assert(section.text~='All ingredients accounted for' and section.label~='Incomplete route · 1 held')
            end
            local reserves=view.reserves(s.raw,s.db,opts,route).rows
            assert(#reserves==1 and reserves[1].portraitKind=='C')
            for _,r in ipairs(reserves) do
                local found=false
                for _,section in ipairs(r.sections) do
                    if section.label=='Plan tree' then found=section.text:find('lock automatically',1,true) end
                    assert(not section.text:find('Only this parent',1,true))
                end
                assert(found)
            end
        """)

    def test_four_grandparents_combines_new_and_existing_carriers(self):
        self.vm.execute("""
            local ab,cd=G.carrier('A','B'),G.carrier('C','D')
            local s,g=source({mon('1','A'),mon('2','B'),mon('3','Existing')},
                {T={{ab,cd}},[ab]={{'A','B'}},[cd]={{'C','D'}}},{['12']={'New'}},{'T'},nil,nil,{['3']={'D','C'}})
            g.carriers[ab]={'A','B'};g.carriers[cd]={'C','D'};g.rank[ab],g.rank[cd]=nil,nil
            local rows=run(s)
            local tree=view.model(s.raw,s.db,opts,s.wantedRoute,rows).rows[1].routePicture
            assert(tree.first.kind=='New' and tree.first.state=='batch')
            assert(tree.second.kind=='Existing' and tree.second.state=='held')
            assert(tree.first.first.kind=='A' and tree.first.second.kind=='B')
            assert(tree.second.first.kind=='C' and tree.second.second.kind=='D')

            local raw={registered={},monsters={mon('1','New'),mon('2','Existing')}}
            local selected={{a='2',b='1',species='T'}}
            local result={goals={T={}}}
            local function current(ancestry)
                return view.model(raw,s.db,opts,result,selected,ancestry).rows[1].routePicture
            end
            tree=current({['1']={'A','B'},['2']={'D','C'}})
            assert(tree.state=='batch' and tree.first.kind=='Existing' and tree.second.kind=='New')
            assert(tree.first.first.kind=='D' and tree.second.first.kind=='A')
            assert(not current().first.first)
            assert(not current({['1']={'A','B'},['2']={'C','C'}}).first.first)
        """)

    def test_catalog_uses_native_keys_and_hides_virtual_slots_in_all_locales(self):
        self.vm.execute("""
            local db={species={}}
            for _,sp in pairs(require('species_recipes').species) do
                db.species[sp[1]]={name=require('local_names').species[sp[1]],rank=sp[3]}
            end
            local raw={registered={},monsters={}}
            local locale=require('synth_locale')
            local function check(n)
                assert(n and n.name and not n.name:find('%z'))
                if n.kind then assert(not n.kind:find('%z') and db.species[n.kind].name==n.name) end
                return n.first and 1+check(n.first)+check(n.second) or 1
            end
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local model=view.model(raw,db,opts)
                assert(#model.rows==580)
                for _,row in ipairs(model.rows) do
                    model.ensureDetails(row)
                    local tree=row.routePicture
                    if row.advisory then
                        assert(not tree and not row.actions[1] and not model.planTree(row))
                    else
                        assert(tree and tree.kind==row.id and tree.kind==row.portraitKind and check(tree)<=7,row.id)
                    end
                    if row.id=='ゾーマ' then
                        assert(check(tree)==7 and not tree.first.kind and not tree.second.kind)
                        assert(tree.first.name==locale.t('子代','Offspring'))
                    end
                end
            end
            raw.registered['ゾーマ']=true
            local model=view.model(raw,db,opts)
            for _,row in ipairs(model.rows) do
                if row.id=='ゾーマ' then
                    model.ensureDetails(row)
                    assert(not row.routePicture and not row.actions[1])
                end
            end
            assert(not view.model(raw,db,{wantedEnabled=false}).rows)
        """)

    def _render(self, checks):
        if not os.environ.get("DQM4_HUB_SCRIPTS"):
            self.skipTest("requires the Mod Hub widget helpers")
        hub = Path(os.environ["DQM4_HUB_SCRIPTS"], "mh/ui.lua")
        self.vm.globals().hub_source = hub.read_text(encoding="utf-8-sig")
        self.vm.execute("""
            local props={}
            local function widget(k)
                return setmetatable({kind=k,children={},Font={}},{__index=props})
            end
            function FText(s) return s end
            function StaticFindObject(path) return widget(path:match('%.(.*)$')) end
            function StaticConstructObject(cls) return widget(cls.kind) end
            function props:IsValid() return true end
            function props:add(item)
                self.children[#self.children+1]=item
                item.slot=widget('slot')
                return item.slot
            end
            props.AddChildToVerticalBox=props.add
            props.AddChildToHorizontalBox=props.add
            props.AddChildToCanvas=props.add
            props.SetContent=props.add
            for _,key in ipairs({'Size','Text','Font','WidthOverride','HeightOverride','Padding','BrushColor',
                'HorizontalAlignment','VerticalAlignment','Visibility','Stretch','StretchDirection','Offsets','Anchors','AutoSize'}) do
                props['Set'..key]=function(self,value) self[key]=value end
            end
            local U=assert(load(hub_source))()
            package.loaded['mh.ui']=U
            local renderer=require('route_picture')
        """ + checks)

    def test_real_hub_chart_is_passive_bounded_and_falls_back_without_canvas(self):
        self._render("""
            local s,rows=chain()
            local row=view.model(s.raw,s.db,opts,s.wantedRoute,rows).rows[1]
            local list=widget('VerticalBox')
            local requested={}
            local helpers={label=U.text,surface=function() return U.border('background') end,
                portrait=function(kind,size)
                    assert(not requested[kind])
                    requested[kind]=size
                    if kind~='D' then return U.sized(widget('Image'),size,size) end
                end}
            assert(renderer.mount({},list,row,helpers))
            assert(requested.T>requested.A and requested.D)
            local box=list.children[1]
            assert(box.Visibility==U.HIT_TEST_INVISIBLE and box.HeightOverride<=300)
            local canvas=box.children[1]
            local cards=0
            for _,child in ipairs(canvas.children) do
                local a,o=child.slot.Anchors,child.slot.Offsets
                assert(o.Top>=0 and o.Top+o.Bottom<=box.HeightOverride)
                if a.Minimum.X<a.Maximum.X then
                    assert(a.Minimum.X>=0 and a.Maximum.X<=1)
                    assert((a.Maximum.X-a.Minimum.X)*345-o.Left-o.Right>60)
                    cards=cards+1
                end
            end
            assert(cards==7)
            -- At the saved width the four-column CJK preview uses a
            -- side-by-side layout. On narrow panels it stacks again.
            require('synth_locale').set('zh-Hans')
            local marks,colors={},{}
            helpers.glyph=function(name,size,color)
                marks[name]=(marks[name] or 0)+1
                return U.sized(widget('Image'),size,size)
            end
            helpers.surface=function(role)
                colors[role]=(colors[role] or 0)+1
                return U.border('background')
            end
            for _,width in ipairs({1051,760}) do
                requested={}
                helpers.light=width==1051
                local host=widget('VerticalBox')
                assert(renderer.mount({width=width,detailBase=484},host,row,helpers))
                local graph=host.children[1]
                assert(graph.Visibility==U.HIT_TEST_INVISIBLE and graph.HeightOverride<=300)
                assert(requested.T>requested.A and requested.D)
                assert((width==760 and requested.A==27) or (width==1051 and requested.A>30))
                local pane=math.min(484+(width-920)*.5,width-426)-40
                for _,child in ipairs(graph.children[1].children) do
                    local a,o=child.slot.Anchors,child.slot.Offsets
                    assert(o.Top>=0 and o.Top+o.Bottom<=graph.HeightOverride)
                    if a.Minimum.X<a.Maximum.X then
                        assert((a.Maximum.X-a.Minimum.X)*pane-o.Left-o.Right>55)
                    end
                end
            end
            assert(marks.target==2 and marks.lock==4 and marks.pair==2 and marks.right==6)
            assert(colors.routeGoal>=2 and colors.routeBatch==2 and colors.routeReserve==4)
            assert(colors.routeRim==4 and colors.routePath>6 and colors.routeNode>=6)
            props.AddChildToCanvas=nil
            requested={}
            local message
            print=function(line) message=line end
            assert(not renderer.mount({},list,row,helpers) and #list.children==1)
            assert(message:find('AddChildToCanvas',1,true))
        """)

    def test_chain_and_grandparents_spacing_and_localized_names(self):
        self._render(r"""
            local function leaf(name) return {name=name,kind=name} end
            local function branch(name,a,b)
                return {name=name,kind=name,first=a,second=b}
            end
            local pair=branch("杀戮机器2",leaf("杀戮机器"),leaf("地狱猛将"))
            local later=branch("杀戮魔神",pair,leaf("战斗恐龙"))
            local missing=leaf("半人马机器")
            local dual=branch("双亲",leaf("日"),leaf("月"))
            local samples={
                branch("喀戎",later,missing),
                branch("喀戎",missing,later),
                branch("喀戎",pair,dual),
                branch("喀戎",leaf("杀戮魔神"),missing),
                branch("真邪黑鸟提佩尔特大号测试",branch("Overwhelmingly Long Name",pair,missing),dual.second)
            }
            local labels={}
            local helpers={
                label=function(text,...)
                    labels[text]=true
                    return U.text(text,...)
                end,
                surface=function() return U.border("background") end,
                portrait=function(id,n) return U.sized(widget("Image"),n,n) end
            }
            for _,width in ipairs({760,920,1051,1380}) do
                local pane=math.min(578+(width-920)*.5,width-368)-40
                for i,tree in ipairs(samples) do
                    require('synth_locale').set(i==5 and 'en' or 'zh-Hans')
                    labels={}
                    local host=widget('VerticalBox')
                    assert(renderer.mount({goalDeck=true,width=width,detailBase=578},host,{routePicture=tree},helpers))
                    local box=host.children[1]
                    assert(box.HeightOverride<=300 and box.Visibility==U.HIT_TEST_INVISIBLE)
                    local cards={}
                    for _,w in ipairs(box.children[1].children) do
                        local a,o=w.slot.Anchors,w.slot.Offsets
                        local start=a.Minimum.X*pane+o.Left
                        local finish=a.Maximum.X*pane-o.Right
                        local top,bottom=o.Top,o.Top+o.Bottom
                        assert(top>=0 and bottom<=box.HeightOverride)
                        if a.Minimum.X<a.Maximum.X then
                            assert(start>=0 and finish<=pane and finish>start)
                            for _,other in ipairs(cards) do
                                assert(other.bottom<top or other.top>bottom or other.finish<start or other.start>finish)
                            end
                            cards[#cards+1]={start=start,finish=finish,top=top,bottom=bottom,center=(top+bottom)/2}
                        end
                    end
                    assert(#cards==(i==4 and 3 or 7))
                    local goal=cards[#cards]
                    assert(goal.bottom-goal.top>cards[1].bottom-cards[1].top)
                    if i==3 then
                        assert(cards[3].center==(cards[1].center+cards[2].center)/2)
                        assert(cards[6].center==(cards[4].center+cards[5].center)/2)
                        assert(goal.center==(cards[3].center+cards[6].center)/2)
                    elseif i==1 and width==1051 then
                        assert(labels["半人马机器"] and labels["最终目标"])
                    elseif i==5 and width==1051 then
                        assert(labels["Overwhelmingly\nLong Name"] and labels["真邪黑鸟提佩\n尔特大号测试"])
                        assert(tree.first.name=="Overwhelmingly Long Name")
                    end
                end
            end
        """)
