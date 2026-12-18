"""Localised UI models retain the real search and confirmation semantics."""
from unittest import TestCase

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class EnglishViewTests(TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            -- UE can initialise the language library after the mod loads.
            ui=require('workshop_ui')
            G=require('goal_view')
            R=require('reserve_view')
            P=require('mouse_panel')
            pages=require('preview_pages')
            StaticFindObject=function()
                return {GetCurrentLanguage=function() return 'en-US' end}
            end
        """)

    def test_english_batch_lists_net_contributions_and_shows_review_in_both_views(self):
        self.vm.execute("""
            local a={id='a',kind='p',level=15,plus=0,skills={{id='w3',points=4}}}
            local b={id='b',kind='p',level=22,plus=0,skills={{id='hp',points=0}}}
            local s={db={species={p={name='Slime'}},skills={w3={name='Wisdom Booster III'},
                hp={name='HP Booster I'},w4={name='Wisdom Booster IV'}}},
                raw={registered={},monsters={a,b}},byId={a=a,b=b},eligible={a,b},inherited={a={}},
                index={terminal={w4=true},caps={w3=100,w4=200},lineage={
                    family={w3='wisdom',w4='wisdom'},rank={w3=3,w4=4}}}}
            local pair={a='a',b='b',name='She-slime',species='she',rank=2,
                skills={'w4','hp'},skillPoints={0,0},upgrades={'w4'},graduates={'w4'}}
            local rows={pair}
            local m=ui.workspace(ui.preview({search=s,rows=rows,scope={mode='all',base=rows,
                byParent={a=pair}},actionable=true}))
            assert(m.title=='Pairs' and m.tabs[3].label=='Talent reserves' and m.filters[2].label=='Select evolutions')
            assert(#m.tabs==5 and m.lastBatch.label=='F5  Last batch' and m.actions[1].id=='goals')
            local review=m.actions[#m.actions]
            assert(review.label=='Review selected pairs' and review.cancelLabel=='Back to preview')
            assert(review.confirmTitle=='Review batch' and review.confirmLabel=='Confirm and start synthesis')
            assert(review.confirmText:find('Selected pairs: 1. Parents consumed: 2.',1,true))
            local loss=review.skillChanges.decreases[1]
            assert(loss.name=='Wisdom Booster III' and loss.count==1)
            assert(loss.contributions[1].reason:find('Wisdom Booster IV',1,true))
            assert(loss.contributions[1].inherited:find('Endgame',1,true))
            assert(review.skillChanges.increases[1].name=='Wisdom Booster IV')
            local text=table.concat(pages.batchReview(review),' ')
            assert(text:find('Losses',1,true) and text:find('Gains',1,true) and text:find('Enter: start synthesis',1,true))
            assert(P.costFilters()[2].label=='100+ SP')
        """)

    def test_empty_preview_identifies_the_paused_goal_pair_and_limits(self):
        self.vm.execute("""
            local s={eligible={},db={species={x={name='Chiron'},a={name='Sagittar'},b={name='Killing machine'}},skills={}},
                raw={registered={},monsters={}},byId={},wanted={'x'},policy={maxPlus=50,maxPointGap=100},
                wantedRoute={goals={x={manual=true,blockers={gap=true,maxed=true},blockedStep={a='a',b='b',out='x'}}}}}
            local view=ui.preview({rows={},search=s,scope={mode='all',base={},byParent={}}})
            assert(view.description:find('Chiron',1,true) and view.description:find('100',1,true))
            assert(view.description:find('Max SP difference',1,true) and view.description:find('+100 synthesis off',1,true))
            assert(view.description:find('Sagittar / Killing machine',1,true))
            assert(view.description:find('Pairing rules / Parent filters',1,true))
        """)

    def test_missing_material_options_give_whole_groups_and_stay_hidden_when_disabled(self):
        self.vm.execute("""
            local db={species={['ケイローン']={name='Chiron',rank='X'},
                king={name='Metal King Slime',rank='C'},metal={name='Metal Slime',rank='D'},
                liquid={name='Liquid metal slime',rank='D'}}}
            local raw={registered={},monsters={}}
            local plan={manual=true,missing=1,blockers={missing=true},needs={king=1},
                recruit={materials={{id='king',count=1,options={
                    {{id='king',count=1}},{{id='metal',count=4}},
                    {{id='liquid',count=1},{id='metal',count=2}}}}}}}
            local route={goals={['ケイローン']=plan},rows={}}
            local settings={wantedEnabled=true,wantedSpecies={'ケイローン'}}
            local status=require('rare_route_status')
            assert(status.summary({db=db,wantedRoute=route,wanted=settings.wantedSpecies})
                :find('This route needs Metal King Slime × 1',1,true))
            local view=require('wanted_view')
            local row=view.model(raw,db,settings,route).rows[1]
            local groups
            for _,section in ipairs(row.sections) do
                if section.label=='Supply Metal King Slime × 1 (choose one group)' then groups=section.text end
            end
            assert(groups=='Metal King Slime × 1\\nMetal Slime × 4\\nLiquid metal slime × 1 + Metal Slime × 2')
            assert(not status.message(db,plan,settings):find('No known recipe chain',1,true))
            plan.limited=true
            local warning='Search limit reached. Other routes may exist.'
            local text=status.message(db,plan,settings)
            assert(text:find('This route needs Metal King Slime × 1',1,true) and text:find(warning,1,true))
            plan.recruit.targetMissing=true
            assert(status.message(db,plan,settings):find('No known recipe chain',1,true))
            assert(not status.message(db,plan,settings):find(warning,1,true))
            settings.wantedEnabled=false
            assert(not view.model(raw,db,settings,route).rows)
        """)

    def test_last_copy_advice_is_localized_and_separate_from_manual_zero(self):
        self.vm.execute("""
            local locale=require('synth_locale')
            local items={{id='暴君',name='Despot'}}
            local raw={monsters={{skills={{id='暴君'}}}}}
            local policy={thresholds={},suggested={['暴君']=1},reserveDetails={['暴君']={fallback=true}}}
            local seen={}
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local row=R.list(items,raw,policy).rows[1]
                assert(row.held==1 and row.quota==0 and not row.facets.reserved)
                assert(row.sections[1].text==locale.t('手动设置 %d 份','Custom minimum: %d'):format(0))
                local advice=row.sections[2].text
                assert(advice:find('×1',1,true) and not seen[advice],code)
                seen[advice]=true
                if code=='zh-Hans' then assert(advice:find('保留最后一份',1,true)) end
                if code=='en' then assert(advice:find('Keep the last copy',1,true)) end
            end
        """)

    def test_english_roman_tiers_and_numeric_aliases_reach_correct_tier_and_shared_minimum(self):
        self.vm.execute("""
            local items,db,nextSkills,caps={}, {skills={}}, {}, {}
            local ranks={'I','II','III','IV'}
            for i,rank in ipairs(ranks) do
                local id='かしこさアップ'..i
                local name='Wisdom Booster '..rank
                db.skills[id]={name=name}
                items[i]={id=id,name=name}
                caps[id]=100
                if i<4 then nextSkills[id]={'かしこさアップ'..(i+1)} end
            end
            local idx={recipes={nextSkills=nextSkills,special={}},caps=caps}
            local raw={monsters={}}
            local reserves=R.list(items,raw,{thresholds={['かしこさアップ4']=3}},idx)
            assert(#reserves.rows==1 and reserves.rows[1].label=='Wisdom Booster IV')
            local p=P.bind(nil,reserves,function() end)
            P.filter(p,'wisdom3')
            assert(#P.page(p)==1 and P.selected(p).label=='Wisdom Booster IV')
            assert(reserves.rows[1].sections[3].text:find('lower tiers',1,true))
            local final=items[4].id
            local policy={configuredThresholds={[final]=3},family={},families={[final]={}}}
            for i,tree in ipairs(items) do
                policy.family[tree.id]=final
                policy.families[final][i]=tree.id
            end
            local goals=G.reserves(items,raw,db,idx,policy)
            p=P.bind(nil,goals,function() end)
            P.filter(p,'wisdom 3')
            assert(#P.page(p)==1 and P.selected(p).label=='Wisdom Booster III')
            local details=goals.goalSections(P.selected(p))
            local text=''
            for _,section in ipairs(details) do text=text..section.text..' ' end
            for _,item in ipairs(items) do assert(text:find(item.name,1,true),text) end
            assert(details[#details].text:find('Wisdom Booster II',1,true),text)
            assert(P.selected(p).shared and P.selected(p).quota==3 and not P.selected(p).detailActions,text)
        """)
