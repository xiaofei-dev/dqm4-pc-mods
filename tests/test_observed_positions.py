"""Offline placement and cache checks. No game process, user cache or map website is needed."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import MAP_SCRIPTS


class ObservedPositions(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.lua = LuaRuntime()
        self.lua.globals().scripts = MAP_SCRIPTS.as_posix()
        self.lua.globals().cachefile = (Path(tmp.name) / "positions.tsv").as_posix()
        self.lua.execute(r"""
            package.path=scripts..'/?.lua'
            local cache=require('field_chest_cache')
            package.loaded.field_chest_cache={new=function() return cache.new(cachefile) end}
            bundle=require('observed_positions')
            names=require('field_map_names')
            ids={}
            for id,area in pairs(names) do ids[area]=id end
            function object(t)
                t=t or {}
                function t:IsValid() return true end
                function t:GetFName() return {ToString=function() return self.name end} end
                return t
            end
            function asset(rows)
                return object({ForEachRow=function(_,visit)
                    for i,row in ipairs(rows) do visit(i,row) end
                end})
            end
            fields,fixed,random,actors,spawners={},{},{},{},{}
            local assets={DT_FieldMap=asset(fields),DT_FieldFixedItemPlacement=asset(fixed),
                DT_FieldRandomItemPlacement=asset(random)}
            function StaticFindObject(path)
                if path:match('^/Script/') then return object() end
                return assert(assets[path:match('%.([%w_]+)$')],path)
            end
            function LoadAsset(path) error(path) end
            function RegisterCustomProperty() end
            PropertyTypes={StrProperty=1,IntProperty=2}
            package.loaded.field_sources={
                report=function() end,
                scope=function(world) return {physical=world,key='fixture'} end,
                scene=function() return {maps={}} end,
                actors=function(_,kind) return kind=='FieldSpawner' and spawners or actors,1,0 end,
                visible=function() return true end}
            function reload()
                package.loaded.fullmap_chests=nil
                C=require('fullmap_chests')
            end
            function context(area,sheet)
                return {mapId=assert(ids[area],area),sheetBaseKey=sheet:gsub('_wb',''),sheetKey=sheet,
                    sheetRows={{key=sheet,x=-200000,y=-200000,w=400000,h=400000}},
                    isOpened=function(_,key) return collected==true,choice,choice end}
            end
            function fake(area,sheet)
                fields[1]={id=area,asset_identifier=sheet}
                fixed[1]={field_map_id=area,id='box',symbol='宝箱',item='x'}
                fixed[2]={field_map_id=area,id='pot',symbol='ツボ',item='ちいさなメダル'}
                random[1]={field_map_id=area,id='roll',probability_one=1,symbol_one='茶宝箱',item_one='x',
                    probability_three=1,symbol_three='茶宝箱',item_three='ちいさなメダル'}
                return context(area,sheet)
            end
        """)

    def test_shared_sheet_without_placements_does_not_inherit_a_neighbour(self):
        self.lua.execute("""
            local sheet='wm777_fixture'
            fake(names[0],sheet)
            fields[2]={id=names[14],asset_identifier=sheet}
            local ctx=context(names[14],sheet)
            ctx.world=object({name='PL_'..sheet})
            reload()
            assert(C.areaFor(ctx)==names[14])
            assert(#C.nearby(ctx)==0)
        """)

    def test_pot_rewards_use_quantity_and_verified_compacted_slots(self):
        self.lua.execute("""
            local area=names[14]
            fake(area,'wm000_Town_Bar')
            local function fixedPot(id,kind,item,num)
                fixed[#fixed+1]={field_map_id=area,id=id,symbol='ツボ',kind=kind,item=item,num=num}
            end
            fixedPot('growth','アイテム','seed',1)
            fixedPot('coin','ゴールド','',50)
            fixedPot('accessory','アクセサリー','ring',1)
            fixedPot('empty','アイテム','',1)
            fixedPot('none','アイテム','None',1)
            fixedPot('zero','アイテム','seed',0)
            fixedPot('hint','ヒントオブジェクト','sign',1)
            random[1]={field_map_id=area,id='roll',
                probability_one=1,symbol_one='ツボ',item_one='seed',max_num_one=1,
                probability_three=1,symbol_three='ツボ',item_three='',max_num_three=0,
                probability_four=1,symbol_four='ツボ',item_four='enemy',spawn_kind_four='擬態',
                probability_six=1,symbol_six='ツボ',spawn_kind_six='ゴールド',max_num_six=3}
            reload()
            local loot=require('pot_loot')
            local function info(id) return assert(C.collectibleInfo(area..'!'..id)) end
            for _,id in ipairs({'growth','coin','accessory','pot'}) do
                assert(loot.confirmed(info(id)),id)
            end
            for _,id in ipairs({'empty','zero','none','hint'}) do
                assert(not loot.confirmed(info(id)),id)
            end
            local roll=info('roll')
            assert(loot.confirmed(roll,0,0) and loot.confirmed(roll,3,3))
            assert(not loot.confirmed(roll,nil,0) and not loot.confirmed(roll,1,1))
            assert(not loot.confirmed(roll,2,2) and not loot.confirmed(roll,9,9))
        """)

    def test_all_observations_need_matching_native_placements_and_uncollected_flags(self):
        self.lua.execute(r"""
            local seen,sheets,points={},{},{}
            assert(bundle.build=='6aec8094-25b6b000' and #bundle.points==108)
            for _,p in ipairs(bundle.points) do
                local area,id=p.key:match('^([^!]+)!([^!]+)$')
                assert(ids[area] and not points[p.key] and (p.x~=0 or p.y~=0 or p.z~=0),p.key)
                assert(not seen[area] or seen[area]==p.sheet)
                if not seen[area] then fields[#fields+1]={id=area,asset_identifier=p.sheet} end
                seen[area],sheets[p.sheet],points[p.key]=p.sheet,true,p
                -- Synthetic native rows validate matching, not real reward contents.
                fixed[#fixed+1]={field_map_id=area,id=id,symbol='宝箱',item='x'}
            end
            local count=0
            for _ in pairs(sheets) do count=count+1 end
            assert(count==14)
            reload()
            local n=0
            for area,sheet in pairs(seen) do
                local ctx=context(area,sheet)
                collected=false
                for _,row in ipairs(C.snapshot(ctx)) do
                    local p=assert(points[row.id])
                    assert(p.sheet==sheet and row.x==p.x and row.y==p.y and row.z==p.z)
                    assert(row.u==(p.x+200000)/400000 and row.v==(p.y+200000)/400000)
                    points[row.id]=nil
                    n=n+1
                end
                collected=true
                assert(#C.snapshot(ctx)==0)
                collected=false
                ctx.sheetKey='wm999_other'
                assert(#C.snapshot(ctx)==0)
            end
            assert(n==108 and not next(points))
            assert(not io.open(cachefile,'rb'),'bundled positions leaked into the local cache')
        """)

    def test_reject_wrong_executable_sheet_id_and_bad_coordinates(self):
        self.lua.execute(r"""
            local area,sheet=names[0],'wm777_fixture'
            local ctx=fake(area,sheet)
            local key=area..'!box'
            local function pos(s,k,x,y,z) return {sheet=s,key=k,x=x,y=y,z=z} end
            bundle.points={pos(sheet,key,10,20,30)}
            local version=bundle.build
            bundle.build='other-build'
            reload()
            assert(#C.snapshot(ctx)==0)
            bundle.build=version
            local read=ctx.isOpened
            ctx.isOpened=function() return nil end
            reload()
            assert(#C.snapshot(ctx)==0)
            ctx.isOpened=read
            for _,p in ipairs({pos('wm778_wrong',key,1,2,3),pos(sheet,area..'!other',1,2,3),
                    pos(sheet,key,0,0,0),pos(sheet,key,0/0,2,3),pos(sheet,key,math.huge,2,3)}) do
                bundle.points={p}
                reload()
                assert(#C.snapshot(ctx)==0)
            end
        """)

    def test_live_spawner_and_observed_medal_survive_reload_and_follow_the_save(self):
        self.lua.execute(r"""
            local area,sheet=names[0],'wm777_fixture'
            local ctx=fake(area,sheet)
            local w=object({name='PL_'..sheet})
            local box,pot,roll=area..'!box',area..'!pot',area..'!roll'
            bundle.points={}
            reload()
            assert(#C.snapshot(ctx)==0,'unvisited native placement has no known position')
            local function spawn(key,t,x)
                return object({_spawn_type=t,ExplorerSpawnerPlacementId=key,
                    K2_GetActorLocation=function() return {X=x,Y=70,Z=20} end})
            end
            ctx.world=w
            spawners={spawn(box,3,25),spawn(roll,4,75)}
            choice=0
            local function index(rows)
                local list={}
                for _,row in ipairs(rows) do assert(not list[row.id]); list[row.id]=row end
                return list
            end
            local now=index(C.nearby(ctx))
            assert(now[box].x==25 and now[roll].wood and not now[roll].medal and not now[pot])
            C.observeLivePickup(ctx,{placementId=pot,x=90,y=18,z=7})
            C.reset()
            ctx.world=nil
            spawners={}
            bundle.points={{key=box,sheet=sheet,x=999,y=2,z=3}}
            reload()
            choice=1
            local saved=index(C.snapshot(ctx))
            assert(saved[box].x==25 and saved[roll].medal and saved[pot].medal and saved[pot].kind=='gather')
            choice=0
            assert(not index(C.snapshot(ctx))[roll].medal)
            collected=true
            assert(#C.snapshot(ctx)==0)
            collected=false
            ctx.world=w
            spawners={spawn(box,3,120)}
            assert(index(C.nearby(ctx))[box].x==120)
            C.reset()
            reload()
            ctx.world=nil
            assert(index(C.snapshot(ctx))[box].x==120)
        """)
