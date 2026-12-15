"""Check all Monsterpedia entry points against the packaged recipe tables."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class ScoutingGuideTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            L=require('synth_locale')
            L.set('zh-Hans')
            view=require('wanted_view')
            local names=require('local_names').species
            db={species={}}
            for _,entry in pairs(require('species_recipes').species) do
                local key=entry[1]
                local id=key=='キラーマジンガ' and 'opaque' or key
                db.species[id]={name=names[key],catalogId=key,rank=entry[3]}
            end
            goal='ケイローン'
            half='サージタウス'
            raw={registered={},monsters={}}
            opts={wantedEnabled=true,wantedSpecies={goal}}
            plan={manual=true,missing=1,state='missing',blockers={missing=true},
                needs={[half]=1},held={},singleReserve=true}
            route={goals={[goal]=plan},held={},rows={}}
            function row(id,source,checked)
                local model=view.model(raw,db,opts,source,checked)
                for _,entry in ipairs(model.rows) do
                    if entry.id==id then model.ensureDetails(entry); return entry end
                end
                error('missing row '..id)
            end
        """)

    def test_all_pedigree_partitions_use_named_ancestor_and_never_a_carrier(self):
        self.vm.execute("""
            local g=require('species_route_graph').build(db)
            local path=require('scout_path')
            local c={db=db,graph=g,stock={},registered=raw.registered,familyName=function() return 'family' end}
            local checked=0
            for output,rules in pairs(g.rules) do
                for _,r in ipairs(rules) do
                    if g.carriers[r[1]] and g.carriers[r[2]] then
                        for i=1,2 do
                            local slot=r[i]
                            plan.branches={{out=slot,blockedReason='reserve',stalled=true},
                                {out=output,a=r[1],b=r[2],leftStep=i==1 and 1 or nil,rightStep=i==2 and 1 or nil}}
                            plan.blockers={reserve=true}
                            raw.registered[output]=true
                            local extra,_,all=path.shortcuts(c,plan)
                            assert(all and #extra==1 and extra[1].id==output and extra[1].n==1)
                            raw.registered[output]=nil
                            checked=checked+1
                        end
                    end
                end
            end
            assert(checked>12,checked)
        """)

    def test_spare_grandparents_respect_remaining_slots_and_direct_sources(self):
        self.vm.execute("""
            local a,b='Sキラーマシン','キラーマシン2'
            local slot=require('species_route_graph').carrier(a,b)
            plan.blockers,plan.needs={reserve=true},{}
            raw.registered[a],raw.registered[b]=true,true
            raw.monsters={{kind=a,id='one'},{kind=b,id='two'}}
            local spares={a,b,both=true}
            plan.branches={{out=half,a=slot,leftRejected=true,leftSpares=spares},
                {out=goal,leftStep=1}}
            local function guide() return view.scouting(raw,db,opts,route)[1].advice end
            local g=guide()
            assert(#g.items==2 and g.complete and g.items[1].kind==a and g.items[2].kind==b)
            for _,item in ipairs(g.items) do
                assert(item.mode=='optional' and item.reason=='技能预留' and item.action=='建议再抓')
                assert(item.mole and item.grade=='A' and item.familyName=='物质系')
            end
            spares.both=false
            assert(#guide().items==1 and guide().kind==a)
            raw.registered[half]=true
            assert(#guide().items==1 and guide().kind==half)
            opts.moleDlc=false
            local down=guide()
            assert(#down.items>=1 and not down.text:find('DLC',1,true) and not down.text:find('→',1,true))
            for _,item in ipairs(down.items) do assert(item.kind~=a and item.kind~=half) end
        """)

    def test_protected_and_reserved_copies_have_different_actions(self):
        self.vm.execute("""
            local id='キラーマシン2'
            raw.registered[id]=true
            plan.needs,plan.unavailable={[id]=1},{[id]=1}
            local function item()
                local hints=view.scouting(raw,db,opts,route)
                assert(#hints==1 and #hints[1].advice.items==1)
                return hints[1].advice.items[1]
            end
            for key,label in pairs({party='队伍保护1只',reserve='队伍保护1只',favorite='已收藏'}) do
                raw.monsters={{kind=id,id='owned',protected=true,[key]=true}}
                plan.reasons={[id]={protected=true}}
                local a=item()
                assert(a.mode=='required' and a.count==1)
                if key=='favorite' then
                    assert(a.action=='必须抓' and a.reason==label)
                else
                    assert(a.action==label and a.reason=='另抓' and a.partyCount==1)
                    assert(a.brief:find('队伍保护1只 · 另抓 × 1',1,true))
                end
            end
            raw.monsters={{kind=id,id='owned'}}
            plan.reasons={[id]={allocated=true}}
            assert(item().mode=='optional' and item().reason=='其他目标预留')
            plan.reasons={[id]={reserve=true}}
            assert(item().mode=='optional' and item().reason=='技能预留')
            plan.unavailable,plan.reasons=nil,nil
            raw.monsters={}
            assert(item().mode=='required' and not item().reason)
        """)

    def test_independent_occurrences_only_replace_covered_shortages(self):
        self.vm.execute("""
            local lower='いっかくうさぎ'
            local parent='キラーマシン2'
            raw.registered[parent]=true
            plan.needs={[lower]=2}
            plan.branches={{out=parent,a=lower,leftMissing=true},
                {out=goal,a=parent,b=lower,leftStep=1,rightMissing=true}}
            local guide=view.scouting(raw,db,opts,route)[1].advice
            assert(guide.shortcut and guide.complete and #guide.items==2)
            assert(guide.items[1].kind==lower and guide.items[1].count==1)
            assert(guide.items[2].kind==parent and guide.items[2].count==1)
            assert(plan.needs[lower]==2)
            opts.moleDlc=false
            guide=view.scouting(raw,db,opts,route)[1].advice
            assert(#guide.items==1 and guide.items[1].kind==lower and guide.items[1].count==2)
            opts.moleDlc=true
            plan.blockers,plan.needs={native=true},{}
            plan.branches={{out=parent,blockedReason='native'},{out=parent,blockedReason='native'},
                {out=goal,leftStep=1,rightStep=2}}
            guide=view.scouting(raw,db,opts,route)[1].advice
            assert(guide.complete and #guide.items==1 and guide.items[1].kind==parent and guide.items[1].count==2)
            plan.blockers,plan.branches={reserve=true},{}
            plan.blockedStep={out=parent,a='a',b='b'}
            guide=view.scouting(raw,db,opts,route)[1].advice
            assert(guide.complete and guide.items[1].kind==parent and guide.items[1].count==1)
            raw.monsters={{id='party',kind=parent,protected=true}}
            plan.branches={{out=goal,a=parent,leftRejected=true}}
            plan.blockedStep.reviewed=true
            assert(#view.scouting(raw,db,opts,route)==0)
            plan.unusableStock={[parent]=true}
            guide=view.scouting(raw,db,opts,route)[1].advice
            assert(guide.complete and guide.items[1].kind==parent and guide.items[1].count==1)
            plan.branches,plan.unusableStock,raw.monsters={},nil,{}
            for _,other in ipairs({'training','locked','allocated','gap','maxed','limited'}) do
                plan.blockers={[other]=true}
                assert(#view.scouting(raw,db,opts,route)==0)
            end
        """)

    def test_collected_tab_lists_rank_and_family_without_a_route_or_a_mutation(self):
        self.vm.execute("""
            local families={['守護者ラズバーン']='？？？系',opaque='物质系',['竜王']='龙系',
                ['ロイヤルブルーム']='自然系'}
            for id in pairs(families) do raw.registered[id]=true end
            raw.monsters={{kind='opaque',id='existing'}}
            for id,family in pairs(families) do
                local r=row(id)
                assert(r.facets.collected and #r.actions==0 and not r.routePicture)
                local top=r.sections[1]
                assert(top.scoutGuide and top.nextStep and top.label=='再次捕获')
                assert(top.text:find('选 S 级 · '..family,1,true),top.text)
                assert(top.text:find(db.species[id].name,1,true) and not top.text:find('F6',1,true))
                assert(r.sections[2].text==(id=='opaque' and '持有 1' or '持有 0'))
            end
            raw.registered.opaque=false
            local unseen=row('opaque')
            assert(unseen.facets.unselected and not unseen.sections[1].text:find('选 S 级 · 物质系',1,true))
            opts.moleDlc=false
            raw.registered.opaque=true
            local lower=row('opaque')
            local guide=lower.sections[1]
            assert(guide.label=='抓怪指引' and guide.portraitKind~='opaque')
            assert(guide.scoutGuide and guide.text:find('捕获 金属猎人',1,true))
            assert(not guide.text:find('DLC',1,true) and not guide.text:find('→',1,true))
            assert(lower.facets.collected and #lower.actions==0 and raw.monsters[1].id=='existing')
        """)

    def test_catalogue_previews_share_one_recipe_search_and_stay_separate_from_live_shortages(self):
        self.vm.execute("""
            local paths=require('scout_path')
            local collect,graphs,calls=paths.collect,{},0
            paths.collect=function(c,requests,preview)
                assert(preview and c.moleDlc~=false)
                local leaves,complete=collect(c,requests,preview)
                if c.sources then graphs[c.sources]=true end
                calls=calls+1
                return leaves,complete
            end
            local catalogue=view.model(raw,db,opts)
            assert(#catalogue.rows==580 and calls<20)
            for _,item in ipairs(catalogue.rows) do
                catalogue.ensureDetails(item)
                local top=item.sections[1]
                if item.advisory then
                    assert(not item.actions[1] and not item.routePicture)
                else
                    assert(top.nextStep and not top.scoutGuide and top.text:find('F6',1,true),item.label)
                    if item.grade>=8 or top.portraitKind then
                        assert(top.portraitKind and top.text:find('捕获',1,true),item.label)
                        assert(not top.text:find('DLC',1,true) and top.label:find('参考',1,true))
                    end
                    assert(item.brief==(item.id==goal and '待扫描' or '加入目标'))
                end
            end
            assert(calls>1 and next(graphs) and not next(graphs,next(graphs)))
            assert(#view.scouting(raw,db,opts,nil)==0)
            opts.wantedEnabled=false
            assert(not view.model(raw,db,opts,route).rows and #view.scouting(raw,db,opts,route)==0)
            opts.wantedEnabled,opts.onlyTwoSkills=true,true
            assert(view.controls(opts).fields[1].disabled and #view.scouting(raw,db,opts,route)==0)
        """)

    def test_chiron_missing_grandparent_is_the_first_step_on_three_screens(self):
        self.vm.execute("""
            raw.registered['キラーマシン']=true
            raw.monsters={{kind='ヘルクラッシャー',id='held',level=38,plus=0,skills={},unspent=72}}
            plan.held.held='キラーマシン2'
            route.held.held=true
            plan.recruit={materials={{id=half,count=1,options={},
                pedigree={groups={},stock={},missing={{id='キラーマシン2',count=1}}}}}}
            route.rows={{species='スライム',wantedTarget=goal}}
            local target=row(goal,route)
            local preview=view.scouting(raw,db,opts,route)
            local reserve=view.reserves(raw,db,opts,route).rows[1]
            assert(reserve.reserveGoalId==goal and reserve.sections[2].mark=='target')
            assert(#preview==1 and preview[1].id==goal and preview[1].name=='喀戎')
            local a=target.sections[1]
            assert(a.scoutGuide and a.label=='抓怪指引' and a.text:find('B 级 · 物质系',1,true),a.text)
            assert(a.complete and #a.items==1 and a.brief=='必须捕获 杀戮机器 × 1')
            assert(not a.text:find('→',1,true) and not a.text:find('地狱猛将',1,true))
            assert(a.text==preview[1].advice.text and a.text==reserve.sections[1].text)
            assert(preview[1].advice.brief:find('鼹鼠迷宫',1,true))
            assert(not a.alternative)
            local search={raw=raw,db=db,eligible={},byId={},wanted=opts.wantedSpecies,
                wantedRoute=route,policy=opts}
            local p={search=search,rows={},scope={mode='all',base={},byParent={}}}
            local w=require('workshop_ui')
            local report=w.preview(p,'Tab').routeNotice
            assert(report.scouting and report.title=='抓怪指引' and report.screen=='eligibility')
            assert(report.brief:find('喀戎',1,true) and not report.details and #report.sections==1)
            assert(#report.sections[1].members==1 and report.sections[1].members[1].text==a.text)
            opts.moleDlc=false
            local wild=row(goal,route).sections[1]
            local other=view.scouting(raw,db,opts,route)
            local reserveWild=view.reserves(raw,db,opts,route).rows[1].sections[1]
            assert(wild.complete and #wild.items>1 and not wild.text:find('DLC',1,true))
            assert(wild.text==other[1].advice.text and wild.text==reserveWild.text)
            local field=w.preview(p,'Tab',false).routeNotice
            assert(#field.sections==1 and #field.sections[1].members==#wild.items and not field.details)
            for i,item in ipairs(field.sections[1].members) do assert(item.text==wild.items[i].text) end
            opts.moleDlc=true
            assert(row(goal,route).sections[1].text==a.text)
            opts.wantedEnabled=false
            assert(not w.preview(p,'Tab').routeNotice)
            opts.wantedEnabled=true
            assert(raw.monsters[1].id=='held' and route.held.held and plan.held.held=='キラーマシン2')
            local final={{species=goal}}
            assert(#view.scouting(raw,db,opts,route,final)==0)
            assert(not view.reserves(raw,db,opts,route,final).rows[1].sections[1].scoutGuide)
            assert(not row(goal,route,final).sections[1].scoutGuide)
        """)

    def test_preview_follows_live_policy_and_does_not_treat_other_blockers_as_missing(self):
        self.vm.execute("""
            opts.wantedSpecies={'ゾーマ',goal}
            local other={manual=true,missing=1,blockers={missing=true},needs={['ばくだんいわ']=2}}
            route.goals['ゾーマ']=other
            local items=view.scouting(raw,db,opts,route)
            assert(#items==2 and items[1].name=='索玛' and items[2].id==goal)
            assert(items[1].advice.brief:find('炸弹岩 × 2',1,true) and items[1].advice.brief:find('坚冻冰河',1,true))
            assert(items[1].advice.text:find('调查冰块',1,true))
            local search={raw=raw,db=db,eligible={},byId={},wanted=opts.wantedSpecies,wantedRoute=route,policy=opts}
            local p={search=search,rows={},scope={mode='all',base={},byParent={}}}
            local report=require('workshop_ui').preview(p,'Tab',true).routeNotice
            assert(report.scouting and #report.sections==2 and not report.details)
            for i,item in ipairs(items) do
                local group=report.sections[i]
                assert(group.label==item.name and group.portraitKind==item.id and group.scouting)
                assert(#group.members==#item.advice.items)
                local seen={}
                for j,member in ipairs(group.members) do
                    assert(member.text==item.advice.items[j].text and not member.text:find('→',1,true))
                    assert(not seen[member.kind] and member.count>0)
                    local family,rank=require('species_route_graph').familySlot(member.kind)
                    if family then
                        assert(member.family==family and member.rank==rank and member.location=='' and not member.portraitKind)
                    else assert(#member.location>0 and member.portraitKind==member.kind) end
                    seen[member.kind]=true
                end
            end
            other.blockers={training=true}
            plan.blockers={reserve=true}
            assert(#view.scouting(raw,db,opts,route)==0)
            plan.blockers={missing=true}
            plan.unavailable={[half]=1}
            assert(#view.scouting(raw,db,opts,route)==0)
            plan.unavailable=nil
            raw.registered[goal]=true
            assert(#view.scouting(raw,db,opts,route)==0)
        """)
