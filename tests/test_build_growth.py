"""The personal training comparison never determines a build's match."""
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class BuildGrowthTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime(unpack_returned_tuples=True)
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            locale=require('synth_locale')
            locale.set('zh-Hans')
            G=require('build_growth')
            db={species={
                gold={rank='A',catalogId='ゴールデンスライム'},
                matter={catalogId='おどるほうせき'},
                bird={catalogId='ピッキー'},
                mystery={catalogId='ダークドレアム'},
            }}
            m={kind='gold',id='32',level=1,plus=70,personality='冷静',size='S',
                parents={'gold','matter'},grandparents={'gold','bird','matter','mystery'},
                baseStats={100,100,100,100,100,300},equipment=100,talentBonus=656}
            function report() return G.project(m,db) end
        """)

    def test_lv1_scout_wisdom_prediction(self):
        self.vm.execute("""
            for _,example in ipairs({{200,1126,79},{300,1226,46},{400,1326,12},{436,1362,0},{500,1362,0}}) do
                m.baseStats[6]=example[1]
                local p=report()
                assert(#p.rows==6 and p.level==1 and p.full==false)
                local w=p.rows[6]
                assert(w.label=='智力' and w.now==example[1] and w.cap==1362)
                assert(w.predicted==example[2] and w.gap==w.cap-w.predicted and w.seeds==example[3])
                assert(p.rows[2].score==2 and w.score==10)
            end
            local s=G.section(m,db)
            assert(s.text:find('1362') and s.caption:find('取整') and s.caption:find('F6'))
        """)

    def joker(self):
        self.vm.execute(r"""
            db={species={
                j={rank='C',catalogId='スライムジョーカー'},d={catalogId='ドラゴン'},
                u={catalogId='ゴースト'},v={catalogId='ベビーサタン'}}}
            goal={species='j',focus=2,size='S',skills={'a'}}
            local wire
            package.loadlib=function(_,name)
                assert(name=='roster_snapshot')
                return function() return wire end
            end
            function read(level,mp,identity,session,personality,plus)
                local hp=level==1 and 717 or level==100 and 1381 or 1303
                local stats=level==1 and '269\t247\t310\t382' or '316\t369\t604\t745'
                wire='ROSTER2\nM\t32\t6a\t0\t'..(plus or 35)..'\t0\t1\t0\t0\t\t'..level..'\t61:0\n'
                    ..'V\t32\t'..hp..'\t'..mp..'\t'..stats..'\nS\t'..(session or '1')..'\nI\t32\t'..(identity or '2')..'\n'
                    ..'B\t32\tS\t'..(personality or 2)..'\t6\t6a\t64\t6a\t64\t75\t76\n'
                return assert(require('roster').snapshot()).monsters[1]
            end
            function card(m) return require('build_card').make(goal,db,m,'light').growth end
        """)

    def test_joker_birth_level_87_and_measured_level_100(self):
        self.joker()
        self.vm.execute("""
            local birth=card(read(1,314))
            assert(birth.growth.rows[2].predicted==867 and birth.growth.rows[2].seeds==9)
            local m=read(87,784)
            local s=card(m)
            assert(s.levelForecast.fromBirth and s.caption:find('Lv.1',1,true))
            assert(s.growth.capped==4 and not s.growth.full and s.growth.seedTotal==nil)
            assert(s.levelForecast.capped==5 and s.levelForecast.seedTotal==9)
            assert(s.label:find('4/6') and s.label:find('≈5/6'))
            assert(s.text:find('HP · 9/10 · 1303 · ≈1381 · 1381 · 78 · ≈0 · ≈0',1,true))
            assert(s.text:find('MP · 7/7 · 784 · ≈867 · 892 · 108 · ≈25 · ≈9',1,true))
            assert(G.cells(s,3)[8]==0 and not s.levelForecast.rows[3].approx)
            assert(s.growth.target.seedTotal==nil and not s.growth.target.full)
            assert(not G.trainingCost(m,{},1))
            local final=card(read(100,867))
            assert(not final.levelForecast and not final.text:find('≈'))
            assert(final.growth.capped==5 and final.growth.seedTotal==9)
            assert(final.text:find('MP · 7/7 · 867 · 867 · 892 · 25 · 9',1,true))
            local line='按满级实测缺口，需普通种子或果实 9 个'
            assert(final.caption:find(line..' · MP ×9',1,true))
            assert(not final.caption:find('预计需',1,true))
            assert(select(2,final.caption:gsub(line,''))==1)
            assert(require('build_progress').training(final.growth)==line)
            local capped=card(read(100,892))
            assert(capped.growth.full and capped.caption:find('果实 0 个',1,true))
        """)

    def test_birth_proof_is_required_and_same_level_seed_use_revises_estimate(self):
        self.joker()
        self.vm.execute("""
            local average=card(read(87,784))
            assert(not average.levelForecast.fromBirth and average.levelForecast.seedTotal==12)
            assert(average.text:find('784 · ≈856 · 892 · 108 · ≈36 · ≈12',1,true))
            assert(average.text:find('1303 · ≈1381 · 1381 · 78 · ≈0 · ≈0',1,true))
            read(1,314) -- capture even if the player never opened the growth tab at birth
            local first=read(87,784)
            assert(card(read(87,784)).levelForecast.seedTotal==9)
            assert(card(first).levelForecast.fromBirth and card(first).levelForecast.seedTotal==9)
            assert(card(read(87,787)).levelForecast.seedTotal==8)
            assert(not card(first).levelForecast.fromBirth)
            assert(card(read(87,787)).levelForecast.seedTotal==8)
            assert(not card(read(87,784)).levelForecast.fromBirth)
            for _,change in ipairs({{87,784,'3'},{87,784,'2','4'},
                {87,784,'2','1',0},{87,784,'2','1',2,34}}) do
                read(1,314)
                assert(not card(read(table.unpack(change))).levelForecast.fromBirth)
                assert(not card(read(87,784)).levelForecast.fromBirth)
            end
            read(1,314)
            local f=card(read(99,880)).levelForecast
            assert(f.rows[2].predicted>=880)
            assert(not card(read(87,784)).levelForecast.fromBirth)
            local m=read(87,830)
            local s=card(m)
            assert(s.levelForecast.seedTotal==0 and s.label:find('≈6/6'))
            assert(s.growth.capped==4 and not s.growth.full and s.role=='hint')
            m.baseStats[2]=nil
            s=card(m)
            assert(s.levelForecast.partial and s.levelForecast.seedTotal==nil)
            assert(G.cells(s,2)[8]=='待核验' and s.label:find('待核验'))
        """)

    def test_g_to_x_hp_and_other_growth_rates(self):
        self.vm.execute("""
            m.baseStats={1,1,1,1,1,1}
            for n=1,9 do
                db.species.gold.rank=('GFEDCBASX'):sub(n,n)
                local rates={400,424,448,472,496,520,544,568,592}
                local other={500,530,560,590,620,650,680,710,740}
                for i,r in ipairs(report().rows) do
                    assert(r.predicted==1+(r.cap*(i==1 and rates[n] or other[n]))//1000)
                end
            end
        """)

    def test_lv100_rescans_book_size_seeds_and_clamps_without_changing_roster(self):
        self.vm.execute("""
            m.level=100
            m.baseStats={9999,9999,9999,9999,9999,1162}
            m.personality='普通'
            local p=report()
            assert(p.full and p.capped==6 and p.rows[6].now==1162)
            assert(p.rows[1].now==p.rows[1].cap and m.baseStats[1]==9999)
            m.personality='冷静'
            p=report()
            assert(p.full==false and p.capped==5)
            local w=p.rows[6]
            assert(w.now==1162 and w.predicted==1162 and w.cap==1362 and w.gap==200 and w.seeds==67)
            m.baseStats[6]=1062
            assert(report().rows[6].seeds==100)
            m.baseStats[6]=1362
            assert(report().full and G.section(m,db).label:find('6/6'))
            m.size='L'
            assert(report().rows[6].cap==1095)
            m.size='S'
            m.parents={}
            m.grandparents={}
            assert(report().rows[6].cap==1220 and report().rows[6].score==0)
        """)

    def test_current_gaps_stay_measured_and_estimates_are_display_only(self):
        self.vm.execute("""
            for _,level in ipairs({2,59,99}) do
                m.level=level
                local section=G.section(m,db)
                local p=section.growth
                local w=p.rows[6]
                assert(p.interim and p.full==nil and not p.partial)
                assert(w.now==300 and w.predicted==nil and w.seeds==nil and w.gap==1062)
                assert(G.forecast(300,1362,6,7,level)==nil and p.seedTotal==nil)
                local e=section.levelForecast.rows[6]
                assert(e.approx and e.predicted==300+926*(100-level)//99)
                assert(e.gap==1362-e.predicted and e.seeds==(e.gap+2)//3)
                assert(section.headers[6]=='当前差' and section.caption:find('成长曲线'))
            end
            m.level=100
            assert(G.section(m,db).headers[6]=='差值')
        """)

    def test_projected_and_measured_cells_stay_aligned_in_both_widget_layouts(self):
        import test_mouse_panel

        panel=test_mouse_panel.MousePanelTests()
        panel.setUp()
        panel._run_widget_case("""
            function props:SetHorizontalAlignment(n) self.align=n end
            local locale=require('synth_locale')
            local window=P.window
            local db={species={j={rank='C',catalogId='スライムジョーカー'}}}
            local m={level=87,plus=35,size='S',kind='j',personality='情熱家',
                parents={'j','ドラゴン'},grandparents={'j','ドラゴン','ゴースト','ベビーサタン'},
                baseStats={1303,784,316,369,604,745}}
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                for _,width in ipairs({760,1190}) do
                    P.window=function(s,_,...) return window(s,{width=width,height=640},...) end
                    local growth=require('build_growth').section(m,db)
                    local list={screen='wanted',queryable=true,defaultFacet='selected',
                        facets={{id='selected',label='Selected'}},description='test',
                        rows={{id='j',portraitKind='j',grade=5,rank='C',label='Joker',
                            facets={selected=true},sections={{label='Action',text='Next step'},growth}}}}
                    assert(V.panel(pc,require('workshop_ui').workspace(list),cb))
                    local grid=assert(pick('TextBlock','≈12'))
                    while grid.kind~='VerticalBox' do grid=grid.parent end
                    for _,value in ipairs({growth.headers[6],growth.headers[7],growth.headers[8],
                        '1303','≈1381','78','784','≈856','108','≈36','≈12','≈0','0'}) do
                        local cell=assert(find(grid,'TextBlock',value),code..' '..value)
                        assert(cell.parent.kind=='ScaleBox' and cell.Slot.align==3,code..' '..value)
                    end
                    assert(#events==0)
                    V.close()
                end
            end
        """)

    def test_missing_fields_and_unknown_ancestors_are_not_verified_founders(self):
        self.vm.execute("""
            assert(not G.section(nil,db) and not G.project({},db))
            for _,key in ipairs({'level','baseStats','personality','size','parents','grandparents','plus'}) do
                local saved=m[key]
                m[key]=nil
                local p=report()
                assert(p.full==nil and p.partial and p.rows[6].seeds==nil,key)
                m[key]=saved
            end
            m.parents[1]='missing'
            assert(not report().rows[6].cap and G.section(m,db).caption:find('待核验'))
            m.parents[1]='gold'
            db.species.gold.rank='unverified'
            assert(report().rows[6].predicted==nil)
            m.level=100
            assert(report().rows[6].gap==1062)
        """)

    def test_all_playable_species_both_sizes_use_known_limits(self):
        self.vm.execute("""
            local count=0
            local caps=require('synthesis_priorities')
            local graph=require('species_route_graph')
            for _,species in pairs(require('species_recipes').species) do
                local key,rank=species[1],species[3]
                local localDb={species={[key]={rank=rank,catalogId=key}}}
                for _,size in ipairs({'S','L'}) do
                    local body={kind=key,parents={},grandparents={},level=1,size=size,
                        personality='普通',baseStats={1,1,1,1,1,1},plus=caps.cap(graph.grade(rank))}
                    local check=G.project(body,localDb)
                    assert(not check.partial and check.full==false,key)
                    for _,r in ipairs(check.rows) do
                        assert(r.score==0 and r.cap>r.predicted and r.predicted>r.now and r.seeds>0,key)
                    end
                end
                count=count+1
            end
            assert(count==580)
        """)

    def test_growth_section_in_every_supported_language(self):
        self.vm.execute("""
            local predictions={}
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                for _,level in ipairs({1,90,100}) do
                    m.level=level
                    local s=G.section(m,db)
                    assert(#s.headers==(level==90 and 8 or 7) and #s.growth.rows==6 and s.caption:find('F6'))
                    if level==90 then
                        assert(s.headers[7]==require('build_growth_text')().finalGap)
                        assert(s.text:find('≈') and s.caption:find('≈'))
                    end
                    locale.setKeys('F5','F6')
                    assert(G.section(m,db).caption:find('F5'))
                    locale.setKeys('F6','F5')
                    assert(s.text:find('1362') and s.label:find('Lv.'..level,1,true))
                    if level==1 then
                        assert(not predictions[s.label])
                        predictions[s.label]=true
                    end
                    for i,r in ipairs(s.growth.rows) do
                        assert(r.label==require('build_peak_text')()[1][i])
                    end
                end
            end
        """)
