"""End-to-end goal hints use stable game identifiers, not localized names."""
import unittest
from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class NextStepTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            locale=require('synth_locale')
            locale.set('zh-Hans')
            local names=require('local_names').species
            db={species={}}
            for _,r in pairs(require('species_recipes').species) do
                local key=r[1]
                local id=key=='ばくだんいわ' and 'opaque' or key
                db.species[id]={rank=r[3],name=names[key],catalogId=key}
            end
            target='ケイローン'
            settings={wantedEnabled=true,wantedSpecies={target}}
            raw={monsters={},registered={}}
            plan={manual=true,missing=1,needs={},blockers={missing=true},held={}}
            function first(p)
                local route=p and {goals={[target]=p},held={},rows={}}
                local view=require('wanted_view').model(raw,db,settings,route)
                for _,r in ipairs(view.rows) do
                    if r.id==target then return r.sections[1],r end
                end
                error('goal not found')
            end
        """)

    def test_scouting_place_count_interaction_and_manual_language_change(self):
        self.vm.execute("""
            plan.needs.opaque=2
            local top,row=first(plan)
            assert(top.nextStep and row.brief=='必须捕获 炸弹岩 × 2' and top.portraitKind=='opaque')
            assert(top.text:find('坚冻冰河',1,true) and top.text:find('调查冰块',1,true))
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local site=require('scout_locations').lookup('ばくだんいわ',code)[1]
                local t=first(plan)
                assert(t.text:find(site.area,1,true) and t.text:find(site.how,1,true))
            end
            locale.set('zh-Hans')
            plan.needs={['ひょうがまじん']=1}
            assert(first(plan).text:find('夜晚',1,true))
        """)

    def test_no_false_scout_for_owned_filtered_or_unknown_parent(self):
        self.vm.execute("""
            plan.needs.opaque=1
            raw.monsters={{id='x',kind='opaque',protected=true}}
            assert(not first(plan).portraitKind)
            raw.monsters={}
            plan.unavailable={opaque=1}
            assert(not first(plan).portraitKind)
            plan.needs={}
            plan.unavailable=nil
            plan.limited=true
            assert(not first(plan).portraitKind)
            plan.blockers={training=true}
            plan.training={opaque=1}
            plan.minLevel=30
            local t=first(plan)
            assert(t.label:find('30',1,true) and t.text=='炸弹岩')
            assert(first(nil).text:find('F6',1,true))
        """)

    def test_only_the_net_shortage_of_a_partly_protected_species_is_scouted(self):
        self.vm.execute("""
            local id='いっかくうさぎ'
            raw.monsters={{id='safe',kind=id,protected=true}}
            plan.state='manual'
            plan.needs={[id]=2}
            plan.unavailable={[id]=1}
            plan.blockers={protected=true}
            local t,row=first(plan)
            assert(t.scoutGuide and t.brief=='必须捕获 独角兔 × 1' and #t.items==1)
            assert(t.text:find('枯木平原',1,true) and t.text:find('进战斗找随从',1,true))
            assert(row.sections[2].text:find('保护名单',1,true))
            assert(not row.sections[2].text:find('缺 独角兔',1,true))
            plan.needs[id]=1
            assert(not first(plan).scoutGuide and raw.monsters[1].protected)
        """)

    def test_existing_pair_never_gets_a_second_contradictory_scouting_instruction(self):
        self.vm.execute("""
            plan.needs={['キラーマシン2']=1}
            raw.monsters={{kind='キラーマシン',id='a'},{kind='ヘルクラッシャー',id='b'}}
            local t,row=first(plan)
            assert(t.stockReady and t.brief=='核对亲本')
            for _,section in ipairs(row.sections) do
                assert(not section.scoutGuide and not section.text:find('还缺',1,true))
                assert(not section.text:find('缺 杀戮机器2',1,true))
            end
        """)

    def test_fixed_subrecipe_and_grandparents_give_a_field_step_without_locking(self):
        self.vm.execute("""
            plan.needs={['キラーマシン']=1}
            local t=first(plan)
            assert(t.portraitKind=='メタルハンター' and t.text:find('捕获 金属猎人 × 1',1,true))
            assert(t.text:find('豪雪岳',1,true) and not t.text:find('→',1,true))
            assert(#t.items==4 and t.complete and not t.alternative)
            plan.needs={['サージタウス']=1}
            plan.recruit={materials={{id='サージタウス',count=1,options={},
                pedigree={groups={},stock={},missing={{id='セルゲイナス',count=1}},adviceOnly=true}}}}
            local top=first(plan)
            assert(top.portraitKind=='セルゲイナス' and top.text:find('愁叹魔巢·15楼',1,true))
            assert(#top.items==1 and top.complete and not top.text:find('→',1,true))
            assert(not next(plan.held))
            raw.monsters={{id='existing',kind='セルゲイナス'}}
            assert(not first(plan).portraitKind)
        """)

    def test_four_incomplete_targets_use_at_most_four_unique_individuals(self):
        self.vm.execute("""
            local route={goals={},rows={},held={}}
            local id=0
            for i,n in ipairs({9,16,36,46}) do
                local d={needs={Q=1},missing=1,manual=true,held={},recipe={'セルゲイナス','Q'},
                    deferred={},supplyHolds={Q={}},familyReserves={{slot='other',required=n,held=n-1}}}
                route.goals['T'..i]=d
                for j=1,n do
                    id=id+1
                    local m={id=tostring(id),kind=j==n and 'セルゲイナス' or 'opaque'}
                    raw.monsters[id]=m
                    route.held[m.id]=true
                    d.held[m.id]=j==n and 'T'..i or 'other'
                    d.supplyHolds.Q[m.id]=true
                    d.deferred[m.id]={loose=true}
                end
            end
            assert(id==107)
            require('route_reservations').commit({raw=raw,db=db,input={},wantedRoute=route})
            local n=0
            for uid in pairs(route.held) do n=n+1;assert(raw.monsters[tonumber(uid)].kind=='セルゲイナス') end
            assert(n==4)
            for _,d in pairs(route.goals) do
                local uid=assert(next(d.held))
                assert(route.held[uid] and not next(d.held,uid) and not d.deferred[uid].loose)
                assert(d.supplyHolds.Q[uid] and not next(d.supplyHolds.Q,uid))
                assert(d.singleReserve and d.familyReserves[1].held==0)
            end
        """)
