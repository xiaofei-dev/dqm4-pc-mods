"""The preview keeps parent exclusions separate from the pair search funnel."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class ParentReportTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            ui=require('workshop_ui')
            locale=require('synth_locale')
            c={total=225,eligible=48,level=148,team=8,favorite=5,maxed=3,
                maxPlus=10,trees=2,locked=1,other=0,minLevel=40,atLevel=77,plusCap=90}
            function report(code)
                locale.set(code)
                local m=ui.preview({search={filterCounts=c,eligible={}},
                    rows={},scope={mode='all',base={}}})
                return m.metrics[1].report.sections
            end
        """)

    def test_retired_target_mode_cannot_leak_into_parent_exclusion_counts(self):
        self.vm.execute("""
            for _,code in ipairs(locale.option().values) do
                c.target,c.eligible=nil,48
                local normal=report(code)
                c.target=0
                assert(report(code)[2].text==normal[2].text,code)
                c.target=11
                local rows=report(code)
                assert(#rows==3 and rows[2].text==normal[2].text,code)
                assert(not rows[3].label:find('150',1,true),code)
                c.locked=11
                assert(report(code)[2].text:find('11   ',1,true),code)
                c.locked=1
            end
        """)

    def test_full_height_empty_report_tracks_the_same_scan_and_actions(self):
        self.vm.execute("""
            local api=require("rare_route_status")
            local goal={manual=true,minLevel=40,blockers={training=true,missing=true,limited=true},limitScope="branch"}
            local eligible={{id="one"},{id="two"},{id="three"}}
            c.eligible=3
            c.pairStats={unmatched={total=3,route=1,gap=0,loss=2,none=0,busy=0,batch=0},
                checked=3,gap=0,reserve=1,offers=2,planned=0,withheld=1}
            local scan={db={species={a={name="Alpha"}}},wantedRoute={goals={a=goal},rows={}},
                wanted={"a"},filterCounts=c,eligible=eligible}
            local state={search=scan,scope={base={},mode="all"},rows={}}
            for _,code in ipairs(locale.option().values) do
                locale.set(code)
                local m=ui.preview(state)
                local r=m.emptyReport
                assert(#r==4 and r[1].role=="gold" and r[2].kind=="unmatched" and r[3].kind=="checks",code)
                assert(r[2].text:find("1   ",1,true) and r[2].text:find("2   ",1,true))
                assert(r[4].label=="Alpha" and r[4].text:find("40",1,true) and r[4].portraitKind=="a")
                assert(m.actions[#m.actions].id=="search" and not m.actions[#m.actions].destructive)
                assert(api.brief(goal):find("40",1,true))
                state.scope.excluded={x=true}
                assert(not ui.preview(state).emptyReport)
                state.scope.excluded=nil
                scan.eligible={}
                assert(ui.preview(state).emptyReport[2].kind=="exclusions")
                scan.eligible=eligible
            end
        """)

    def test_reserve_count_matches_the_list_and_explains_filter_overlap(self):
        self.vm.execute("""
            local db={species={alpha={rank='X',name='Alpha',catalogId='ケイローン'},
                beta={rank='S',name='Beta',catalogId='竜王'},adult={name='Adult',rank='F'}}}
            local raw={registered={},monsters={}}
            for i=1,4 do
                raw.monsters[i]={id='u'..i,kind='adult',skills={},level=30,plus=1}
            end
            local opts={wantedEnabled=true,wantedSpecies={'alpha','beta'}}
            local route={rows={},held={u1=true,u2=true,u3=true,gone=true},
                goals={alpha={held={u1='adult',u2='adult',u4='adult',gone='adult'}},
                       beta={held={u1='adult',u3='adult'}}}}
            local data={db=db,raw=raw,policy=opts,wanted={'alpha','beta'},wantedRoute=route,
                filterCounts=c,eligible={raw.monsters[1],raw.monsters[3],raw.monsters[4]}}
            local function preview()
                return ui.preview({search=data,scope={mode='all',base={},excluded={u4=true}},rows={}},'Tab')
            end
            local function check(n)
                local m=preview()
                local rows=require('wanted_view').reserves(raw,db,opts,route).rows
                assert(m.routeReserveCount==n and #rows==n)
                local first=m.actions[1]
                if n>0 then
                    assert(first.id=='routeReserves' and not first.destructive and first.label:find('Tab',1,true))
                    assert(m.actions[2].id=='goals' and not m.actions[3])
                else
                    assert(first.id=='goals' and not m.actions[2] and m.description:find('0',1,true))
                end
                return m.metrics[1].report.sections[2]
            end
            local seen={}
            for _,code in ipairs(locale.option().values) do
                locale.set(code)
                local s=check(3)
                assert(s.label:find('3',1,true) and s.text:find('Alpha × 2',1,true) and s.text:find('Beta × 1',1,true))
                local note=s.text:match('([^\\n]+)$')
                assert(note:find('2',1,true) and not seen[note],code)
                seen[note]=true
            end
            raw.registered.alpha=true
            local beta=check(2)
            assert(not beta.text:find('Alpha',1,true) and beta.text:find('Beta × 2',1,true))
            raw.registered.alpha=nil
            opts.wantedSpecies={'alpha'}
            route.goals.beta.manual=true
            assert(not check(2).text:find('Beta',1,true) and not preview().description:find('Beta',1,true))
            route.held={}
            assert(check(0).text=='Alpha × 0')
            route.held={u1=true,u3=true}
            local function hidden()
                local model=preview()
                assert(model.routeReserveCount==nil and model.actions[1].id=='goals')
                assert(not model.description:find('Alpha',1,true) and not model.description:find('Beta',1,true))
                for _,s in ipairs(model.metrics[1].report.sections) do
                    assert(not s.text:find('Alpha',1,true) and not s.text:find('Beta',1,true))
                end
            end
            raw.registered.alpha=true
            hidden()
            raw.registered.alpha=nil
            opts.wantedSpecies={'alpha','beta'}
            opts.wantedEnabled=false
            hidden()
            opts.wantedEnabled,opts.onlyTwoSkills=true,true
            hidden()
            opts.onlyTwoSkills=false
            opts.wantedSpecies={}
            hidden()
        """)

    def test_pair_stats_separate_from_individual_exclusions_in_all_languages(self):
        self.vm.execute("""
            c.eligible=48
            c.gap=150
            for _,code in ipairs(locale.option().values) do
                c.pairStats=nil
                local before=report(code)
                c.pairStats={checked=1128,gap=312,reserve=224,offers=502,planned=23}
                local rows=report(code)
                assert(#rows==4 and rows[1].label==before[1].label and rows[2].text==before[2].text,code)
                assert(rows[3].label:find('1128.*502') and rows[3].text:find('312.*224.*90'),code)
                assert(rows[4].label:find('150',1,true) and rows[4].text==before[3].text,code)
                assert((code=='en')==not not rows[3].text:find('Other exclusions',1,true),code)
                assert(utf8.len(rows[3].label)<86 and rows[3].text:find(string.char(10)),code)
                c.pairStats={checked=0,gap=0,reserve=0,offers=0,planned=0}
                assert(report(code)[3].label:find('0.*0'),code)
            end
        """)


    def test_discovery_report_separates_initial_candidates_from_plan(self):
        self.vm.execute("""
            local stats={planned=5,offered=7,added=1}
            c.pairStats={checked=100,gap=10,reserve=4,offers=50,planned=9,discovery=stats}
            local labels,notes={},{}
            for _,code in ipairs(locale.option().values) do
                stats.added=1
                local row=report(code)[3]
                assert(row.label:find('5.*7') and row.text:find(string.char(10)) and row.text:find('1'),code)
                assert(not labels[row.label] and not notes[row.text],code)
                labels[row.label],notes[row.text]=true,true
                stats.added=0
                local plain=report(code)[3]
                assert(not plain.text:find(string.char(10)) and row.text:find(plain.text,1,true)==1,code)
            end
            assert(report('zh-Hans')[3].label:find('原计划 5 种 / 初筛候选 7 种',1,true))
            assert(report('zh-Hans')[3].text:find('未必能在同一批合成',1,true))
        """)

    def test_selected_discoveries_follow_exclusions_and_actual_offspring(self):
        self.vm.execute("""
            local search={db={species={p={name='Parent'}},skills={A={name='A'}}},
                eligible={},byId={},raw={registered={known=true}},wantedRoute=true}
            for i=1,8 do
                local m={id='p'..i,kind='p',level=30,plus=0,unspent=100,skills={{id='A',points=1}}}
                search.eligible[i],search.byId[m.id]=m,m
            end
            local base={}
            for i,id in ipairs({'x','x','known','y'}) do
                base[i]={a='p'..(2*i-1),b='p'..(2*i),name='Same name',rank=1,species=id,skills={'A'}}
            end
            base[1].wantedTarget,base[1].wantedFinal,base[1].combinations='x',true,{'A'}
            local function preview(rows)
                local scope={mode='manual',base=base,byParent={}}
                for _,r in ipairs(rows) do scope.byParent[r.a]=r end
                return ui.preview({search=search,scope=scope,rows=rows,actionable=true})
            end
            for _,code in ipairs(locale.option().values) do
                locale.set(code)
                local badge='['..locale.t('新图鉴','New entry')..']'
                local count=locale.t('已选新图鉴 %d 种','New entries selected: %d')
                local function check(rows,n,tagged)
                    local m=preview(rows)
                    assert(m.description:find(count:format(n),1,true)==1,code)
                    if #rows>0 then assert(m.actions[#m.actions].offspring.newKinds==n,code) end
                    for i,r in ipairs(m.rows) do
                        assert((r.label:find(badge,1,true)~=nil)==(tagged[i]==true),code)
                    end
                    return m
                end
                search.raw.monsters={{kind='x',skills={}}}
                check(base,1,{[4]=true})
                assert(search.raw.registered.x==nil)
                search.raw.monsters=nil
                local all=check(base,2,{[1]=true,[4]=true})
                assert(all.rows[1].label:find(locale.t(' · 双材料',' · Fusion'),1,true),code)
                assert(all.rows[1].label:find(locale.t(' · 最终目标',' · Goal'),1,true),code)
                check({base[2],base[3],base[4]},2,{[2]=true,[4]=true})
                check({base[3]},0,{})
                check({},0,{})
                local replacement={a='p5',b='p6',name='New',rank=1,species='other',skills={'A'}}
                check({replacement},1,{[3]=true})
                search.raw.registered=nil
                local unknown=preview(base)
                assert(not unknown.description:find(count:format(0),1,true),code)
                for _,r in ipairs(unknown.rows) do assert(not r.label:find(badge,1,true),code) end
                search.raw.registered={known=true}
            end
        """)

    def test_live_threshold_and_planned_parent_totals_across_languages(self):
        self.vm.execute("""
            local policy=require('parent_policy')
            local monsters={}
            for i=1,235 do
                monsters[i]={id=i,level=i<=161 and 39 or (i==162 and 40 or 55),
                    party=i==235,protected=i==235,plus=0,skills={{id='skill'}}}
            end
            local rule=assert(policy.copy({minLevel=40,maxPlus=100}))
            c=policy.explain(monsters,rule)
            assert(c.atLevel==74 and c.level==161 and c.eligible==73 and c.team==1)
            -- The aggregate totals come from a search. The distribution
            -- among the remaining parents here is deliberately synthetic.
            c.pairStats={checked=2628,gap=741,reserve=323,offers=1564,planned=17,withheld=2,
                unmatched={total=39,route=1,gap=2,none=3,busy=4,loss=5,batch=24}}
            for _,code in ipairs(locale.option().values) do
                local rows=report(code)
                assert(rows[1].label:find('40.*74') and rows[1].text:find('235.*73'),code)
                assert(rows[3].label:find('17.*34.*39') and rows[3].text:find('24   '),code)
                assert(rows[4].label:find('2628.*1564') and rows[4].text:find('741.*323'),code)
            end
            for _,lv in ipairs({10,39,40,41,55,100}) do
                rule.minLevel=lv
                c=policy.explain(monsters,rule)
                local count=lv<=39 and 235 or lv==40 and 74 or lv<=55 and 73 or 0
                assert(c.atLevel==count and report('en')[1].label:find(lv..'.*'..count))
            end
        """)

    def test_incomplete_hub_stops_before_registering_callbacks(self):
        self.vm.execute("""
            local logged=false
            print=function(s) logged=s:find('Mod Hub is required',1,true) end
            package.loaded['modhub.client']={register=function() error('bad register') end,onApply=function() end}
            dofile(scripts..'/main.lua')
            assert(logged)
        """)


if __name__ == "__main__":
    unittest.main()
