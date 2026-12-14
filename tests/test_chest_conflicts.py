"""Exercise both marker feeds while a streaming level still has two chest actors."""
import unittest

import test_observed_positions as positions


class ChestConflictTests(unittest.TestCase):
    def setUp(self):
        positions.ObservedPositions.setUp(self)
        self.lua.execute("""
            local area,sheet=names[40],'wm005_dungeon01_00'
            local fixedId,rollId='WM005_03_03','WMRand005_03_02'
            local key,wood=area..'!'..fixedId,area..'!'..rollId
            local points={}
            for _,p in ipairs(bundle.points) do
                if p.sheet==sheet then points[p.key]=p end
            end
            assert(points[key] and points[wood])
            fields[1]={id=area,asset_identifier=sheet}
            fixed[1]={field_map_id=area,id=fixedId,symbol='宝箱',item='x'}
            random[1]={field_map_id=area,id=rollId,probability_one=1,symbol_one='茶宝箱',item_one='y'}
            local ctx=context(area,sheet)
            ctx.world=object({name='PL_'..sheet})
            local function actor(state)
                local p=points[key]
                return object({ExplorerChestPlacementId=key,ExplorerLargeMapChestState=state,
                    IsA=function() return true end,IsActorBeingDestroyed=function() return false end,
                    K2_GetActorLocation=function() return {X=p.x,Y=p.y,Z=p.z} end})
            end
            local registered
            local registry=object({_items={ForEach=function(_,visit)
                if registered then visit(1,{get=function() return {actor=registered} end}) end
            end}})
            local map={_field_map_level_data={field_item_manager=object({_registory=registry})}}
            package.loaded.field_sources.scene=function() return {maps={map}} end
            reload()
            function check(feed,first,last,taken,expectHidden)
                registered=first~=nil and actor(first) or nil
                actors=last~=nil and {actor(last)} or {}
                ctx.isOpened=function(kind,id)
                    if id==key then assert(kind=='fixed'); return taken end
                    assert(id==wood and kind=='random')
                    return false,0,0
                end
                local tag=table.concat({feed,tostring(first),tostring(last),tostring(taken)},'/')
                local seen={}
                for _,row in ipairs(C[feed](ctx)) do
                    assert(not seen[row.id],tag..' duplicate pin')
                    seen[row.id]=true
                end
                assert(seen[wood],tag..' unrelated wooden chest disappeared')
                assert((not seen[key])==expectHidden,tag..' incorrect fixed pin')
                assert((not not (ctx.chestSuppressed and ctx.chestSuppressed[key]))==expectHidden,
                    tag..' incorrect suppression for cached field rows')
            end
        """)

    def test_opening_or_opened_wins_in_either_actor_order_for_one_snapshot(self):
        self.lua.execute("""
            for _,feed in ipairs({'snapshot','nearby'}) do
                for _,state in ipairs({1,10}) do
                    check(feed,state,0,false,true)
                    check(feed,0,state,false,true)
                    check(feed,0,0,false,false)
                end
            end
        """)

    def test_saved_flag_overrides_actors_but_does_not_leak_to_next_read(self):
        self.lua.execute("""
            for _,feed in ipairs({'snapshot','nearby'}) do
                check(feed,0,0,true,true)
                check(feed,nil,nil,true,true)
                check(feed,0,nil,false,false)
            end
        """)
