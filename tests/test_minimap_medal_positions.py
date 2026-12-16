"""Medal positions seen on the HUD must survive streaming without opening the map."""
import unittest

import test_observed_positions as positions


class MinimapMedalPositions(unittest.TestCase):
    def setUp(self):
        fixture = positions.ObservedPositions()
        self.addCleanup(fixture.doCleanups)
        fixture.setUp()
        self.lua = fixture.lua
        self.lua.execute("""
            local noop=function() end
            print=noop
            local area,sheet=names[0],'wm777_fixture'
            local ctx=fake(area,sheet)
            ctx.world=object({name='PL_'..sheet,GetAddress=function() return 101 end})
            ctx.onMinimapFloor=function(_,_,z) return z~=900 end
            bundle.points={}
            reload()
            pot,roll,box=area..'!pot',area..'!roll',area..'!box'
            local function view() return ctx end
            package.loaded['modhub.client']={register=noop,onApply=function(f) apply=f end,status=noop,tick=noop}
            package.loaded.minimap_view={refresh=view}
            package.loaded.fullmap_view={refresh=function() if areaOpen then return ctx end end,clear=noop}
            package.loaded.mimic_visibility={pollScout=noop,resetScout=noop,reset=noop,visible=function() return disguised end}
            package.loaded.map_pins={reset=noop,draw=function(_,rows) hud=rows;return 0,0,0 end,
                new=function() return {reset=noop,draw=function(_,rows) map=rows;return 0,0,0 end} end}
            package.loaded.map_filter_view={bind=function(f) cycle=f end,reset=noop,
                draw=function(_,mode,counts) filter,stats=mode,counts end}
            function pickup(key,x,y,z)
                local chest=key~=pot
                return {id=key,placementId=key,kind=chest and 'chest' or 'gather',
                    sprite=chest and 'chest' or 'pot',x=x,y=y,z=z}
            end
            live={}
            -- mergeChests appends design rows in place. Each actor scan owns its list.
            package.loaded.mapitems={reset=noop,snapshot=function() return {table.unpack(live)} end}
            package.loadlib=function() return function(kind,key)
                if key==unknown then return nil end
                return key==taken,choice,raw or choice
            end end
            RegisterLoadMapPreHook=noop
            LoopInGameThreadWithDelay=function(ms,f) if ms==50 then update=f end end
            dofile(scripts..'/main.lua')
            function scan(lootOnly,containers)
                apply({zoom=2,medals=true,mapMedals=true,medalDisplay=display,
                    containers=containers,mapContainers=containers,mapLootPotsOnly=lootOnly},true)
                update()
            end
            scan() -- initialize the cache with a supported executable
            function change()
                cycle()
                for i=1,11 do update() end
            end
            function unload()
                live={}
                for i=1,12 do update() end
                areaOpen=true
                for i=1,12 do update() end
            end
        """)

    def test_hud_only_pot_and_random_chest_remain_until_collection_or_reroll(self):
        self.lua.execute("""
            choice=1
            live={pickup(pot,11,22,900),pickup(pot,127,221,42),pickup(roll,365,221,42)}
            scan()
            assert(#hud==2 and not map)
            unload()
            assert(hud and map)
            for _,rows in ipairs({hud,map}) do
                assert(#rows==2)
                local seen={}
                for _,row in ipairs(rows) do
                    assert(row.medal and row.z==42)
                    seen[row.id]=row.x
                end
                assert(seen[pot]==127 and seen[roll]==365)
            end
            taken,choice=pot,0
            scan()
            assert(#hud==0 and #map==0)
        """)

    def test_an_ordinary_roll_can_become_a_medal_after_streaming(self):
        self.lua.execute("""
            choice=0
            live={pickup(roll,41,42,43)}
            scan()
            assert(#hud==0)
            choice=1
            unload()
            assert(#hud==1 and #map==1 and hud[1].medal and map[1].x==41)
        """)

    def test_no_positions_for_unknown_availability_or_invalid_coordinates(self):
        self.lua.execute("""
            choice=0
            taken=pot
            live={pickup(box,23,24,25),pickup(pot,31,32,33)}
            scan()
            taken,unknown=nil,pot
            live={pickup(pot,51,52,53)}
            scan()
            unknown=nil
            live={pickup(pot,11,22,900),pickup(pot,0,0,0),pickup(pot,math.huge,1,1)}
            scan()
            choice=1
            unload()
            assert(#hud==0 and #map==0)
            assert(not io.open(cachefile,'rb'),'unexpected coordinate persisted')
        """)

    def test_f7_distinguishes_unread_rerolls_confirmed_and_searched(self):
        self.lua.execute("""
            local icons=require("map_icons")
            display="manual"
            areaOpen=true
            taken,raw,choice=pot,1,nil
            live={pickup(roll,365,221,42)}
            scan()
            assert(#hud==0 and #map==0)
            change()
            assert(filter=="medals" and #map==1 and #hud==0)
            assert(icons.name(map[1])=="pending-medal" and not map[1].medal)
            assert(stats.confirmed==0 and stats.pending==1 and stats.taken==1 and stats.missing==0)
            raw,choice=nil,0
            for i=1,11 do update() end
            assert(#map==0 and stats.other==1 and stats.confirmed==0 and stats.pending==0)
            choice=1
            for i=1,11 do update() end
            assert(#map==1 and icons.name(map[1])=="mini-medal" and stats.confirmed==1)
            assert(#hud==1 and icons.name(hud[1])=="mini-medal")
            taken=roll
            for i=1,11 do update() end
            assert(#map==0 and #hud==0 and stats.taken==1 and stats.pending==0)
            taken,choice=pot,nil
            for i=1,11 do update() end
            assert(#map==1 and icons.name(map[1])=="pending-medal" and #hud==0)
            change()
            assert(filter=="configured" and #map==0)
        """)

    def test_anonymous_live_chest_does_not_lose_pending_marker_or_claim_second_box(self):
        self.lua.execute("""
            areaOpen=true
            taken,choice=pot,1
            live={pickup(roll,110,100,42)}
            scan()
            assert(#map==1)
            local anonymous=pickup("actor/123",111,103,42)
            anonymous.placementId=nil
            live={anonymous}
            choice=nil
            change()
            assert(#map==1 and map[1].pendingMedal and not map[1].placementId)
            assert(stats.pending==1 and stats.missing==0)
            choice=1
            for i=1,11 do update() end
            assert(#map==1 and map[1].medal and stats.confirmed==1 and stats.missing==0)
            assert(not map[1].pendingMedal and not anonymous.placementId)
        """)

    def test_disguised_chest_needs_live_confirmation_and_never_counts_as_gold(self):
        self.lua.execute("""
            local info=C.collectibleInfo(roll)
            info.mimicIndices,info.mimicChests,info.medalIndices={[0]=true},{[0]=true},nil
            areaOpen=true
            display="manual"
            taken,raw,choice=pot,0,nil
            live={pickup(roll,15,20,1)}
            scan()
            change()
            assert(#map==0 and stats.encounters==0)
            disguised=true
            for i=1,11 do update() end
            assert(#map==1 and stats.encounters==1 and stats.confirmed==0 and stats.pending==0)
            assert(require("map_icons").name(map[1])=="medal-encounter")
            assert(#hud==0)
            disguised=false
            for i=1,11 do update() end
            assert(#map==0 and stats.encounters==0)
        """)

    def test_loot_filter_in_both_views_with_live_and_cached_pots(self):
        self.lua.execute("""
            local info=C.collectibleInfo(roll)
            info.chest,info.symbol=false,'ツボ'
            info.itemIndices={[0]=false,[1]=true}
            local p=pickup(roll,110,120,42)
            p.kind,p.sprite='gather','pot'
            areaOpen=true
            live={pickup(pot,10,20,42),p}
            raw,choice=1,nil
            local function verify()
                scan(nil,true)
                assert(#hud==1 and #map==1 and hud[1].medal and map[1].id==pot)
                assert(stats.confirmed==1 and stats.pending==0 and stats.missing==0)
                scan(false,true)
                assert(#hud==2 and #map==2 and stats.pending==1 and stats.missing==0)
                scan(true,true)
                assert(#hud==1 and #map==1 and stats.pending==0)
                choice=1
                scan(true,true)
                assert(#hud==2 and #map==2 and stats.confirmed==2)
                raw,choice=1,nil
            end
            verify()
            raw,choice=0,0
            scan(true,true)
            assert(#hud==1 and #map==1,"empty slot")
            info.itemIndices[0]=true
            scan(true,true)
            assert(#hud==2 and #map==2 and stats.confirmed==1,"non-medal at slot zero")
            raw,choice=1,nil
            live={}
            verify()
            taken=pot
            scan(true,true)
            assert(#map==0 and #hud==0 and stats.taken==1)
        """)

    def test_live_pots_require_loot_not_just_an_interaction_cursor(self):
        self.lua.execute("""
            local function obj(id,sprite,glow)
                return {id=id,kind="gather",sprite=sprite,potGlow=glow,x=20,y=30,z=40}
            end
            areaOpen=true
            live={obj('cursor','pot',false),obj('item','pot',true),obj('barrel','barrel'),obj('bag','bag')}
            scan(nil,true)
            for _,rows in ipairs({hud,map}) do
                assert(#rows==3)
                for _,r in ipairs(rows) do assert(r.id~='cursor') end
            end
            scan(false,true)
            assert(#hud==4 and #map==4)
            scan(true,false)
            assert(#hud==0 and #map==0)
        """)

    def test_pot_and_sparse_slots_require_confirmed_reward_even_at_index_zero(self):
        self.lua.execute("""
            local info=C.collectibleInfo(roll)
            info.medalIndices={[0]=true}
            info.mimicIndices={[1]=true}
            info.chest=false
            areaOpen=true
            display="manual"
            taken,raw,choice=pot,0,nil
            local p=pickup(roll,15,20,1)
            p.kind,p.sprite="gather","pot"
            live={p}
            scan(false) -- include unverified rewards for this F7 test
            change()
            assert(#map==1 and map[1].pendingMedal and stats.pending==1)
            live={}
            for i=1,11 do update() end
            assert(#map==1 and map[1].pendingMedal and #hud==0)
            choice=0
            for i=1,11 do update() end
            assert(#map==1 and map[1].medal and stats.confirmed==1 and #hud==1)
            raw,choice=1,nil
            for i=1,11 do update() end
            assert(#hud==0 and #map==0 and stats.other==1 and stats.encounters==0)
        """)

    def test_old_settings_get_special_markers_on_both_maps_without_f7(self):
        self.lua.execute("""
            local icons=require("map_icons")
            areaOpen,taken,raw,choice=true,pot,1,nil
            live={pickup(roll,365,221,42)}
            scan()
            assert(filter=="highlight" and #hud==1 and #map==1)
            assert(icons.name(hud[1])=="pending-medal" and icons.name(map[1])=="pending-medal")
            change()
            assert(filter=="medals" and #map==1 and #hud==1)
            raw,choice=nil,0
            for i=1,11 do update() end
            assert(#hud==0 and #map==0)
            raw,choice=nil,1
            for i=1,11 do update() end
            assert(icons.name(hud[1])=="mini-medal" and icons.name(map[1])=="mini-medal")
            local info=C.collectibleInfo(roll)
            info.mimicIndices,info.mimicChests,info.medalIndices={[0]=true},{[0]=true},nil
            disguised,raw,choice=true,0,nil
            scan()
            assert(filter=="highlight" and stats.encounters==1)
            assert(icons.name(hud[1])=="medal-encounter" and icons.name(map[1])=="medal-encounter")
            disguised=false
            for i=1,11 do update() end
            assert(#hud==0 and #map==0)
        """)

    def test_normal_markers_focus_reopen_and_independent_medal_switches(self):
        self.lua.execute("""
            areaOpen,taken,raw,choice=true,pot,1,nil
            live={pickup(roll,365,221,42),pickup(box,95,101,12)}
            local function configure(mode,mini,area)
                apply({zoom=2,medals=mini,mapMedals=area,medalDisplay=mode,
                       chests=true,mapChests=true,wood=true,mapWood=true},true)
                update()
            end
            configure(nil,true,true)
            assert(filter=="highlight" and #map==2 and #hud==2)
            assert(map[1].pendingMedal and hud[1].pendingMedal)
            configure("focus",true,true)
            assert(filter=="medals" and #map==1 and #hud==2)
            change()
            assert(filter=="highlight" and #map==2 and #hud==2)
            areaOpen=false
            update()
            areaOpen=true
            update()
            assert(filter=="medals" and #map==1 and #hud==2)
            configure("focus",false,true)
            assert(not hud[1].pendingMedal and map[1].pendingMedal)
            configure("focus",true,false)
            assert(filter=="configured" and #map==2 and not map[1].pendingMedal and hud[1].pendingMedal)
            configure("manual",true,true)
            assert(filter=="configured" and #map==2 and #hud==2)
            assert(not map[1].pendingMedal and not hud[1].pendingMedal)
            change()
            assert(filter=="medals" and map[1].pendingMedal and not hud[1].pendingMedal)
        """)
