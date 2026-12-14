"""Offline recruitment suggestions using the packaged DQM4 recipes."""
import unittest
from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class MoleScoutingTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.lua.execute("""
            package.path=scripts..'/?.lua;'..package.path
            L=require('synth_locale')
            L.set('zh-Hans')
            facts=require('species_recipes')
            names=require('local_names').species
            db={species={}}
            for _,s in pairs(facts.species) do
                local k=s[1]
                db.species[k=='キラーマシン2' and 'live-K2' or k]={name=names[k],catalogId=k,rank=s[3]}
            end
            target='ケイローン'
            raw={monsters={},registered={}}
            p={manual=true,needs={},missing=1,blockers={missing=true},held={}}
            function validItem(item)
                local graph=require('species_route_graph')
                local family,rank=graph.familySlot(item.kind)
                if family then
                    assert(item.family==family and item.rank==rank and not item.portraitKind)
                    assert(item.location=='' and item.text==item.brief and not item.text:find('%z'))
                    local g=graph.build(db)
                    local ids=require('scout_path').members(g,item.kind)
                    assert(#ids>0)
                    for _,id in ipairs(ids) do
                        assert(g.group[id]==family)
                        if rank then
                            local upper=tonumber(rank:match('^<(%d+)$'))
                            assert(upper and g.rank[id]<upper or rank=='B' and g.rank[id]>=6 or g.rank[id]==graph.grade(rank))
                        end
                    end
                else
                    assert(db.species[item.kind] and item.portraitKind==item.kind and #item.location>0)
                end
            end
            function view(id,count,dlc)
                p.needs=id and {[id]=count or 1} or {}
                local route={goals={[target]=p},held={},rows={}}
                local opts={wantedEnabled=true,wantedSpecies={target},moleDlc=dlc}
                local model=require('wanted_view').model(raw,db,opts,route)
                for _,r in ipairs(model.rows) do
                    if r.id==target then
                        for i,s in ipairs(r.sections) do
                            if s.scoutGuide then
                                assert(i==1 and not s.alternative and not s.text:find('→',1,true))
                                local seen={}
                                for _,item in ipairs(s.items) do
                                    assert(not seen[item.kind] and item.count>0)
                                    validItem(item)
                                    assert(dlc~=false or not item.location:find('DLC',1,true))
                                    seen[item.kind]=true
                                end
                            end
                        end
                        return r.sections[1]
                    end
                end
                error('goal missing')
            end
        """)

    def test_registered_native_id_grade_family_and_non_dlc_choice(self):
        self.lua.execute("""
            local id='live-K2'
            raw.registered['キラーマシン2']=true
            raw.registered[id]=false
            local t=view(id)
            assert(t.portraitKind=='メタルハンター' and not t.text:find('DLC',1,true))
            raw.registered[id]=true
            local locales={}
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                local top=view(id,2)
                assert(top.nextStep and top.portraitKind==id)
                assert(top.complete and #top.items==1 and top.items[1].count==2)
                assert(top.text:find('DLC',1,true) and top.text:find('A',1,true))
                assert(top.text:find(L.t('物质系','Material family'),1,true))
                assert(not locales[top.text])
                locales[top.text]=true
                local alt=view(id,2,false)
                assert(alt.complete and alt.portraitKind~=id and not alt.text:find('DLC',1,true))
                assert(#alt.items==7 and alt.items[1].kind=='メタルハンター')
                for _,item in ipairs(alt.items) do assert(item.count==2) end
            end
            L.set('zh-Hans')
            local actual=view(id,2)
            assert(actual.text:find('捕获 杀戮机器2 × 2',1,true))
            assert(actual.text:find('选 A 级 · 物质系',1,true))
            raw.registered={}
            assert(view(id).portraitKind~=id)
            assert(not next(p.held))
        """)

    def test_recursive_choice_uses_an_existing_parent_and_registered_sibling(self):
        self.lua.execute("""
            raw.monsters={{kind='キラーマシン',id='kept'}}
            raw.registered={['キラーマシン']=true,['ヘルクラッシャー']=true}
            local top=view('live-K2')
            assert(top.portraitKind=='ヘルクラッシャー')
            assert(top.text:find('A 级 · 僵尸系',1,true))
            assert(top.brief=='必须捕获 地狱猛将 × 1' and #top.items==1)
            local alt=view('live-K2',1,false)
            assert(alt.portraitKind and not alt.text:find('DLC',1,true))
            assert(not alt.text:find('杀戮机器',1,true) and not alt.text:find('金属猎人',1,true))
            assert(#raw.monsters==1 and raw.monsters[1].id=='kept')
            raw.monsters[2]={kind='ヘルクラッシャー',id='owned'}
            local ready=view('live-K2')
            assert(ready.stockReady and ready.brief=='核对亲本' and not ready.scoutGuide)
        """)

    def test_quad_carriers_and_explicit_shortage_precede_speculative_splits(self):
        self.lua.execute("""
            local id='サージタウス'
            raw.registered={['live-K2']=true,['Sキラーマシン']=true,['ドラゴンマシン']=true}
            local top=view(id)
            assert(top.complete and #top.items==4)
            for _,name in ipairs({'超级杀戮机器','杀戮机器2','机械龙','赛尔盖纳斯'}) do
                assert(top.text:find('捕获 '..name..' × 1',1,true))
            end
            raw.monsters={{id='carrier',kind='スライム'}}
            raw.pedigree={carrier={'live-K2','Sキラーマシン'}}
            top=view(id)
            assert(top.complete and #top.items==2 and not top.text:find('杀戮机器',1,true))
            assert(top.portraitKind=='ドラゴンマシン' or top.portraitKind=='セルゲイナス')
            p.recruit={materials={{id=id,count=1,options={},
                pedigree={groups={},stock={},missing={{id='live-K2',count=1}},adviceOnly=true}}}}
            top=view(id)
            assert(top.portraitKind=='live-K2' and #top.items==1)
            raw.registered[id]=true
            top=view(id)
            assert(top.portraitKind==id and #top.items==1)
            assert(raw.pedigree.carrier[1]=='live-K2' and not next(p.held))
        """)

    def test_repeated_slots_and_unavailable_parents(self):
        self.lua.execute("""
            local kind='もりもりスライム'
            raw.registered[kind]=true
            assert(view('キングスライム').brief=='必须捕获 健壮史莱姆 × 2')
            raw.monsters={{id='one',kind=kind}}
            local top=view('キングスライム')
            assert(top.brief=='必须捕获 健壮史莱姆 × 1')
            local alt=view('キングスライム',1,false)
            assert(alt.items[1].family=='slime' and alt.items[1].rank=='E' and not alt.text:find('DLC',1,true))
            p.state='missing'
            p.unavailable={[kind]=1}
            assert(not view(kind).portraitKind)
            assert(view(kind,2).brief=='必须捕获 健壮史莱姆 × 1')
            p.unavailable=nil
            p.state='manual'
            assert(view(kind).brief=='必须捕获 健壮史莱姆 × 1')
            p.feasibility={impossible=true,shortageKind=kind,shortageHave=1,shortageNeed=2}
            assert(view(kind,1).brief=='必须捕获 健壮史莱姆 × 1')
            p.feasibility=nil
            p.blockers={training=true}
            p.training={[kind]=1}
            p.minLevel=30
            assert(not view(kind).portraitKind)
        """)

    def test_multiple_levels_consume_stock_once_and_reprice_the_remainder(self):
        self.lua.execute("""
            -- Two kings need four behemoths. Use one from the paddock,
            -- then scout three or expand those three to six family slots.
            local kind='もりもりスライム'
            raw.registered[kind]=true
            raw.monsters={{id='one',kind=kind}}
            local top=view('キングスライム',2,true)
            assert(top.complete and #top.items==1 and top.brief=='必须捕获 健壮史莱姆 × 3')
            local field=view('キングスライム',2,false)
            assert(field.complete and #field.items==2)
            assert(field.text:find('捕获 E 级 · 史莱姆系 × 3',1,true) and field.text:find('捕获 魔兽系 × 3',1,true))
            assert(not field.text:find('饭团史莱姆',1,true) and not field.text:find('捣蛋鼹鼠',1,true))
            assert(view('キングスライム',2,true).text==top.text)
            assert(#raw.monsters==1 and not next(p.held))
        """)

    def test_registered_monster_has_one_source_and_switches_to_field_without_dlc(self):
        self.lua.execute("""
            local id='いっかくうさぎ'
            raw.registered[id]=true
            local t=view(id)
            assert(#t.items==1 and t.text:find('G 级 · 魔兽系',1,true) and not t.text:find('枯木平原',1,true))
            local wild=view(id,1,false)
            assert(#wild.items==1 and wild.text:find('枯木平原',1,true) and wild.text:find('进战斗找随从',1,true))
            raw.registered[id]=false
            assert(view(id,1,true).text==wild.text)
            raw.registered=nil
            local c={db=db,graph=require('species_route_graph').build(db)}
            assert(not require('scout_path').source(c,id).mole)
        """)

    def test_every_standard_entry_reaches_a_verified_field_source_without_dlc(self):
        self.lua.execute("""
            local gr=require('species_route_graph')
            local paths=require('scout_path')
            local advice=require('route_advice')
            local c={db=db,graph=gr.build(db),stock={},kindByUid={},registered={},moleDlc=false,
                familyName=function(group) return group end}
            local total,events=0,0
            for id,row in pairs(db.species) do
                local result=advice.next(c,{manual=true,needs={[id]=1},blockers={missing=true}},target)
                assert(result and not result.text:find('暂无可靠捕获地点',1,true),id)
                if paths.gift(c,id) then
                    events=events+1
                    assert(not gr.canPlan(db,id) and result.text:find('特典',1,true))
                    c.registered[id]=true
                    c.moleDlc=true
                    assert(not paths.source(c,id))
                    c.moleDlc=false
                else
                    total=total+1
                    assert(result.complete and result.kind and #result.items>0,id)
                    local seen={}
                    for _,item in ipairs(result.items) do
                        assert(not seen[item.kind] and item.count>0,id)
                        validItem(item)
                        if not item.family then assert(require('scout_places').species[db.species[item.kind].catalogId],id) end
                        seen[item.kind]=true
                    end
                    assert(not result.text:find('%z') and not result.text:find('DLC',1,true),id)
                    assert(not result.text:find('杀戮机器 × 杀戮机器 → 杀戮机器2',1,true))
                end
            end
            assert(total==573 and events==7)
            p.feasibility={impossible=true,sourceMissing=true}
            p.unresolved=true
            assert(view(nil).portraitKind)
        """)
