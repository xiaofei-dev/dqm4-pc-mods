"""Check goal-specific search evidence on the published panel and preview models."""
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class RouteLimitStatusTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            status=require('rare_route_status')
            wanted=require('wanted_view')
            panel=require('mouse_panel')
            locale=require('synth_locale')
            db={species={alpha={name='Alpha',rank='X',catalogId='ケイローン'},
                         beta={name='Beta',rank='S',catalogId='竜王'},
                         part={name='Ingredient C',rank='A'}}}
            opts={wantedEnabled=true,wantedSpecies={'alpha','beta'}}
            raw={registered={},monsters={}}
            alpha={manual=true,unresolved=true,missing=1,blockers={limited=true},
                   limited=true,limitScope='branch',limitIngredient='part'}
            beta={ready=1,missing=0}
            route={limited=true,goals={alpha=alpha,beta=beta},rows={}}
            search={db=db,raw=raw,wanted=opts.wantedSpecies,wantedRoute=route}
        """)

    def test_scout_card_suppresses_only_duplicate_shortages(self):
        self.vm.execute("""
            locale.set('zh-Hans')
            db.species.alpha.name='喀戎'
            db.species.part.name='半人马机器'
            db.species.beta.name='彩虹孔雀'
            db.species.bird,db.species.phoenix={name='大鹏鸟'},{name='凤凰'}
            local a={manual=true,blockers={missing=true},needs={part=1},missing=1,
                     blockedStep={a='part',b='bird',out='alpha'}}
            local b={manual=true,blockers={reserve=true},blockedStep={a='bird',b='phoenix',out='phoenix'}}
            route.goals={alpha=a,beta=b}
            assert(status.brief(a,db)=='缺 半人马机器 × 1')
            assert(status.message(db,a,opts,true)=='缺 半人马机器 × 1')
            assert(status.message(db,a,opts,true,true)=='')
            local entries={}
            local line=status.summary(search,nil,entries,{alpha=true,beta=true})
            assert(#entries==1 and entries[1].portraitKind=='beta' and entries[1].label=='彩虹孔雀')
            assert(line=='彩虹孔雀 · 大鹏鸟 / 凤凰 · 这对可能保不住预留技能。换亲本，或到「技能 / 技能预留」核对份数。',line)
            assert(not line:find('→') and not line:find('喀戎'))
            a.limited,a.limitScope=true,'scan'
            entries={}
            line=status.summary(search,nil,entries,{alpha=true})
            assert(#entries==2 and entries[1].text==status.limitMessage(db,a))
            assert(not line:find('半人马机器'))
        """)

    def test_only_named_unfilled_slots_are_counted_as_shortages(self):
        self.vm.execute("""
            local p={manual=true,needs={part=3,['internal.slot']=10},unavailable={part=2},
                     blockers={protected=true},missing=13}
            local text=status.message(db,p,opts,true)
            assert(status.brief(p,db)=='This route needs Ingredient C × 1')
            assert(text:find('This route needs Ingredient C × 1',1,true))
            assert(text:find('Owned but unavailable Ingredient C × 2',1,true))
            assert(not text:find('internal.slot',1,true) and not text:find('× 3',1,true))
            local retained=status.message(db,p,opts,true,true)
            assert(retained:find('Protected monsters',1,true) and not retained:find('This route needs',1,true))
            p.unavailable.part=3
            assert(status.brief(p,db)=='Owned but unavailable Ingredient C × 3')
            assert(not status.message(db,p,opts,true):find('This route needs',1,true))
            alpha.recruit={materials={{id='alpha',count=1}}}
            assert(status.brief(alpha,db)=='Search incomplete')
            assert(status.message(db,alpha,opts)==status.limitMessage(db,alpha))
            alpha.feasibility={impossible=true,shortageKind='part',shortageNeed=4,shortageHave=1}
            assert(status.brief(alpha,db)=='This route needs Ingredient C × 3')
            assert(status.summary(search,nil,{}, {alpha=true})=='')
        """)

    def test_localized_branch_scan_and_unknown_prerequisite(self):
        self.vm.execute("""
            local seen={branch={},scan={},unnamed={}}
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                alpha.limitScope,alpha.limitIngredient='branch','part'
                local branch=status.message(db,alpha,opts)
                alpha.limitScope='scan'
                local scan=status.message(db,alpha,opts)
                alpha.limitScope,alpha.limitIngredient='branch','internal.slot'
                local unnamed=status.message(db,alpha,opts)
                assert(branch:find('Ingredient C',1,true) and not scan:find('Ingredient C',1,true))
                assert(not unnamed:find('internal.slot',1,true) and branch~=unnamed and scan~=unnamed)
                for key,label in pairs({branch=branch,scan=scan,unnamed=unnamed}) do
                    assert(not seen[key][label],code..' '..key)
                    seen[key][label]=true
                end
            end
        """)

    def test_moving_between_goals_does_not_transfer_or_execute_the_warning(self):
        self.vm.execute("""
            local warning=status.message(db,alpha,opts)
            alpha.blockers.missing=true
            assert(status.message(db,alpha,opts)==warning)
            assert(status.summary(search)=='Alpha · '..warning)
            assert(status.summary(search,{})=='')
            local state=panel.bind(nil,wanted.model(raw,db,opts,route),function(action)
                assert(action=='select')
            end)
            panel.page(state)
            assert(state.selected=='alpha')
            local function hasWarning()
                for _,s in ipairs(panel.selected(state).sections or {}) do
                    if s.text==warning then return true end
                end
            end
            assert(hasWarning())
            for _,s in ipairs(panel.selected(state).sections) do
                assert(not s.text:find('Eligible monsters missing',1,true))
            end
            panel.select(state,panel.navigate(state,'down'))
            assert(state.selected=='beta' and not hasWarning() and not state.confirm)
            panel.select(state,panel.navigate(state,'up'))
            assert(state.selected=='alpha' and hasWarning() and not state.confirm)
            raw.registered.alpha=true
            assert(status.summary(search)=='')
            local collected=wanted.model(raw,db,opts,route)
            for _,row in ipairs(collected.rows) do
                if row.id=='alpha' then
                    collected.ensureDetails(row)
                    assert(row.facets.collected and #row.actions==0 and not row.routePicture)
                    assert(row.sections[1].scoutGuide and row.sections[1].text:find('DLC',1,true))
                    for _,item in ipairs(row.sections) do
                        assert(not item.text:find('Ingredient C',1,true) and item.text~=warning)
                    end
                end
            end
        """)

    def test_proof_of_a_missing_source_and_complete_goal_take_precedence(self):
        self.vm.execute("""
            alpha.recruit={targetMissing=true,materials={}}
            assert(not status.limitMessage(db,alpha))
            assert(status.message(db,alpha,opts):find('No known recipe chain',1,true))
            assert(not status.limitMessage(db,beta))
            beta.limited,beta.limitScope=true,'scan'
            assert(not status.limitMessage(db,beta))
            assert(not status.summary(search):find('Beta',1,true))
        """)

    def test_roster_bounds_supersede_inconclusive_branch_and_partial_plan(self):
        self.vm.execute("""
            local f={impossible=true,shortageKind='part',shortageNeed=3,shortageHave=1,
                     minimumParents=26,availableParents=25,minimumCap=82,forecastLevel=30,configuredCap=50}
            alpha.feasibility=f
            alpha.blockers.missing=true
            alpha.recipe={'part','part'}
            alpha.remaining=8
            local expected='Ingredient C · At least 3 needed, 1 in the paddock.'
            assert(status.message(db,alpha,opts)==expected)
            assert(status.summary(search)=='Alpha · '..expected)
            assert(not status.limitMessage(db,alpha) and not status.forecast(alpha,opts))
            assert(status.summary(search,{})=='')
            local state=panel.bind(nil,wanted.model(raw,db,opts,route),function(action)
                assert(action=='select')
            end)
            panel.page(state)
            local sections=panel.selected(state).sections
            local both=expected..'\\nWith these species, you need at least 26 starting monsters. You have 25.'
            assert(#sections==3 and sections[1].text==both and sections[1].role=='warn' and sections[3].mark=='lock')
            assert(sections[2].label=='Direct parents')
            panel.select(state,panel.navigate(state,'down'))
            assert(state.selected=='beta' and not state.confirm)
            for _,s in ipairs(panel.selected(state).sections) do assert(s.text~=both) end
            panel.select(state,panel.navigate(state,'up'))
            assert(panel.selected(state).sections[1].text==both and not state.confirm)
            f.shortageKind='internal.slot'
            local total=status.message(db,alpha,opts)
            assert(total:find('at least 26',1,true) and total:find('25',1,true))
            assert(not total:find('internal.slot',1,true))
            alpha.manual=false
            f.minimumParents=nil
            assert(status.summary(search):find('No known recipe chain',1,true))
            f.sourceMissing,f.partial=true,true
            route.rows={{wantedTarget='alpha',species='part'}}
            local branch=wanted.model(raw,db,opts,route).rows[1].sections
            assert(#branch==4 and branch[2].label=='Breed this batch' and branch[2].text=='Ingredient C' and branch[4].mark=='lock')
            f.impossible=nil
            assert(status.limitMessage(db,alpha) and not status.shortageMessage(db,alpha))
        """)

    def test_forecast_is_conditional_and_distinct_from_a_blocked_step(self):
        self.vm.execute("""
            local f={minimumCap=83,forecastLevel=31,configuredCap=50}
            beta.feasibility=f
            raw.registered.alpha=true
            local forecast=status.forecast(beta,opts)
            assert(forecast:find('level 31',1,true) and forecast:find('+83',1,true) and forecast:find('+50',1,true))
            assert(status.summary(search)=='Beta · '..forecast)
            assert(status.summary(search,{{wantedTarget='beta',species='part'}})=='')
            route.rows={{wantedTarget='beta',wantedFinal=true,species='beta'}}
            assert(status.summary(search)=='')
            route.rows={}
            beta.recruit={targetMissing=true,materials={}}
            assert(not status.forecast(beta,opts))
            beta.recruit=nil
            assert(not beta.manual and not status.message(db,beta,opts))
            beta.manual,beta.blockers,beta.blockedStep=true,{gap=true},{a='alpha',b='part',out='beta'}
            local function detail(rows)
                for _,row in ipairs(wanted.model(raw,db,opts,route,rows).rows) do
                    if row.id=='beta' then return row.sections end
                end
            end
            local parts=detail()
            assert(parts[1].text:find('Max SP difference',1,true) and parts[1].text:find('Alpha / Ingredient C',1,true))
            assert(parts[2].label=='Enhancement forecast' and parts[2].text==forecast)
            local final=detail({{species='beta'}})
            assert(final[1].text=='Can unlock this batch')
            for _,s in ipairs(final) do assert(s.text~=forecast) end
            opts.wantedIgnoreLimits=true
            assert(not status.forecast(beta,opts))
            for _,s in ipairs(detail()) do assert(s.text~=forecast) end
            opts.wantedIgnoreLimits=false
            for _,cap in ipairs({83,100}) do
                f.configuredCap=cap
                assert(not status.forecast(beta,opts))
            end
            f.configuredCap=nil
            assert(not status.forecast(beta,opts))
        """)

    def test_rising_training_ceiling_never_recommends_training_to_the_ceiling(self):
        self.vm.execute("""
            raw.registered.alpha=true
            beta.feasibility={minimumCap=70,forecastLevel=50,configuredCap=50}
            for _,level in ipairs({39,49,40}) do
                beta.feasibility.latestTrainingLevel=level
                for code,words in pairs({
                    ['zh-Hans']={'最低亲本等级','别超过 '..level..' 级','每批重扫','别调高练级目标'},
                    ['zh-Hant']={'最低親本等級','別超過 '..level..' 級','每批重新掃描','別調高練級目標'},
                    en={'minimum eligible level','estimated limit of level '..level,'Rescan each batch','even if the limit rises'}
                }) do
                    locale.set(code)
                    local note=status.forecast(beta,opts)
                    for _,part in ipairs(words) do assert(note:find(part,1,true),code..' '..part) end
                    assert(status.summary(search)=='Beta · '..note)
                    local rows=wanted.model(raw,db,opts,route).rows
                    for _,row in ipairs(rows) do
                        if row.id=='beta' then assert(row.sections[1].text==note) end
                    end
                end
            end
        """)

    def test_bounds_and_forecast_in_every_language(self):
        self.vm.execute("""
            local seen={specific={},total={},forecast={},label={},advice={}}
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local f={impossible=true,shortageKind='part',shortageNeed=9,shortageHave=0,
                         minimumParents=26,availableParents=25,minimumCap=100,forecastLevel=30,configuredCap=0}
                alpha.feasibility=f
                local specific=status.shortageMessage(db,alpha)
                assert(specific:find('Ingredient C',1,true) and specific:find('9') and specific:find('0'))
                f.shortageKind=nil
                local total=status.shortageMessage(db,alpha)
                assert(total:find('26') and total:find('25'))
                f.impossible=nil
                local forecast=status.forecast(alpha,opts)
                assert(forecast:find('30') and forecast:find('+100',1,true) and forecast:find('+0',1,true))
                f.latestTrainingLevel=22
                local extended=status.forecast(alpha,opts)
                assert(extended:sub(1,#forecast)==forecast,code)
                local advice=extended:sub(#forecast+1)
                assert(advice:find('22') and not status.forecast(alpha,{wantedIgnoreLimits=true}),code)
                local label=wanted.model(raw,db,opts,route).rows[1].sections[2].label
                for k,v in pairs({specific=specific,total=total,forecast=forecast,label=label,advice=advice}) do
                    assert(not seen[k][v],code..' '..k)
                    seen[k][v]=true
                end
            end
        """)
