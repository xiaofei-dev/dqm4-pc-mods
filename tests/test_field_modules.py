"""Check the field mods' decision boundaries without UE objects or native writes."""
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import MAP_SCRIPTS, MODS, PACE_SCRIPTS


def module(scripts, name, setup=""):
    vm = LuaRuntime()
    vm.execute(setup)
    vm.globals().subject = vm.execute((scripts / (name + ".lua")).read_text(encoding="utf-8"))
    return vm


class ProjectionTests(unittest.TestCase):
    def setUp(self):
        self.vm = module(MAP_SCRIPTS, "map_projection")

    def test_world_pin_and_browsed_atlas_use_different_sources(self):
        self.vm.execute("""
            local m={sheetKey="lower", minX=0,maxX=100,minY=0,maxY=100,
                playerX=50,playerY=50,pxX=1,pxY=1,zoomX=2,zoomY=2,
                cosine=0,sine=1,cx=80,cy=80,radius=75}
            local a={sheetKey="lower",art={x=0,y=0,xx=100,yy=100,xy=0,yx=0}}
            local pin={sheetKey="LOWER",u=0.25,v=0.75}
            -- Physical pots use their own world position even with a cached UV.
            local x,y=subject.minimap(m,60,50,nil,0,pin)
            assert(x==80 and y==100)
            m.playerX=60
            x,y=subject.minimap(m,60,50,nil,0,pin)
            assert(x==80 and y==80)
            x,y=subject.area(a,60,50,nil,0,pin)
            assert(x==25 and y==75)
            a.sheetKey,m.sheetKey="upper","upper"
            assert(not subject.minimap(m,60,50,nil,0,pin))
            assert(not subject.area(a,60,50,nil,0,pin))
            assert(pin.u==0.25 and pin.v==0.75 and pin.sheetKey=="LOWER")
        """)

    def test_exact_sheet_matches_need_no_per_pin_case_conversion(self):
        self.vm.execute("""
            local lower,calls=string.lower,0
            string.lower=function(s) calls=calls+1; return lower(s) end
            local c={sheetKey="A", minX=0,maxX=100,minY=0,maxY=100,
                playerX=50,playerY=50,pxX=1,pxY=1,zoomX=1,zoomY=1,
                cosine=1,sine=0,cx=80,cy=80,radius=75,
                sheetRows={{key="A",x=0,y=0,w=100,h=100}},
                art={x=0,y=0,xx=100,yy=100,xy=0,yx=0}}
            local pin={sheetKey="A"}
            for i=1,1000 do
                assert(subject.minimap(c,50,50,nil,0,pin)==80)
                assert(subject.area(c,50,50,nil,0,pin)==50)
            end
            assert(calls==0)
            pin.sheetKey="a"
            assert(subject.area(c,50,50,nil,0,pin)==50 and calls>0)
        """)

    def test_unnamed_floor_cache_is_local_and_retries_on_frame_ten(self):
        self.vm.execute("""
            local function floor(x) return {x=x,y=0,w=500,h=500} end
            local left,right=floor(0),floor(1000)
            local function row(rows,x,frame)
                return subject.minimapRow(rows,{X=x,Y=250},0.5,0.5,256,256,frame)
            end
            local a={matched={},variants={},all={left,right},nextCheck=0}
            local b={matched={},variants={},all={left,right},nextCheck=0}
            assert(row(a,250,1)==left)
            assert(row(b,1250,1)==right)
            assert(not row(a,1250,10))
            assert(row(a,1250,11)==right)
            a.all={right,floor(1001)}
            a.verified=nil
            assert(not row(a,1250,21))
            assert(row(b,1250,21)==right)
        """)


class PaceLifecycleTests(unittest.TestCase):
    def setUp(self):
        self.vm = module(PACE_SCRIPTS, "pace_controls", """
            resets,errors,moves={},{},{}
            function report(name) errors[#errors+1]=name end
            for _,key in ipairs({"runspeed","tempo.encounter","tempo.doors","tempo.battle",
                                 "scout_movement","scout_speed"}) do
                package.loaded[key]={onStart=function() end,tick=function() end,
                    reset=function() resets[#resets+1]=key end}
            end
            movement=package.loaded.scout_movement
            speed=package.loaded.scout_speed
        """)

    def test_movement_recovery_guards_speed_and_disable_cancels_backoff(self):
        self.vm.execute("""
            local attempts=0
            movement.tick=function(on)
                attempts=attempts+1
                if on then error("lost pawn") end
                return false
            end
            speed.tick=function(rate,moving)
                assert(rate==3)
                moves[#moves+1]=moving
            end
            local c=subject.new(report)
            local values={moveWhileScouting=true,scoutEnabled=true,speed=3}
            c.configure(values,true)
            assert(c.tick(1,values) and c.tick(59,values))
            assert(attempts==1 and moves[1] and moves[2])
            assert(#errors==1 and errors[1]=="scout movement" and resets[1]=="scout_movement")
            values.moveWhileScouting=false
            c.configure(values,true)
            assert(not c.tick(60,values) and attempts==2 and moves[3]==false)
        """)

    def test_world_reset_isolates_each_driver_and_keeps_zoom_listener(self):
        self.vm.execute("""
            package.loaded.runspeed.reset=function() error("expired component") end
            local calls=0
            package.loaded["tempo.doors"].tick=function(rate,zoom)
                calls=calls+1
                if calls==1 then assert(rate==1 and zoom==2)
                else assert(rate==nil and zoom==nil) end
            end
            local c=subject.new(report)
            local v={runEnabled=true,["movement.runSpeed"]=2,rulaEnabled=true,tempoEnabled=false}
            c.configure(v,true)
            assert(not c.tick(1,v))
            c.travel()
            assert(#errors==1 and errors[1]=="run reset")
            assert(table.concat(resets,",")=="tempo.battle,tempo.doors,scout_movement,scout_speed")
            c.configure(v,false)
            assert(not c.tick(2,v) and not c.tick(3,v) and calls==2)
        """)


class PaceSubscriptionTests(unittest.TestCase):
    def test_door_setup_retries_after_60_frames_without_stalling_other_controls(self):
        vm = LuaRuntime()
        vm.globals().scripts = PACE_SCRIPTS.as_posix()
        vm.execute("""
            package.path=scripts.."/?.lua"
            local calls,steps,warnings=0,0,0
            function NotifyOnNewObject(key,fn)
                calls=calls+1
                if calls==2 then error("missing fade") end
            end
            local function noop() end
            for _,key in ipairs({"runspeed","tempo.encounter","tempo.battle",
                                 "scout_movement","scout_speed"}) do
                package.loaded[key]={onStart=noop,reset=noop,tick=noop}
            end
            package.loaded.runspeed.tick=function() steps=steps+1 end
            local c=require("pace_controls").new(function(name)
                assert(name=="doors")
                warnings=warnings+1
            end)
            local v={tempoEnabled=true,doors=2,runEnabled=true,["movement.runSpeed"]=2}
            c.configure(v,true)
            for i=1,60 do assert(c.tick(i,v)) end
            assert(calls==2 and warnings==1 and steps==60)
            assert(not c.tick(61,v))
            assert(calls==4 and warnings==1 and steps==61)
        """)

    def test_retry_after_each_partial_registration_and_disable(self):
        for driver in ("encounter", "doors"):
            for fail_at in (1, 2, 3):
                for throws in (True, False):
                    with self.subTest(driver=driver, fail_at=fail_at, throws=throws):
                        vm = LuaRuntime()
                        vm.globals().scripts = PACE_SCRIPTS.as_posix()
                        vm.globals().driver = driver
                        vm.globals().failAt = fail_at
                        vm.globals().throws = throws
                        vm.execute("""
                            package.path=scripts.."/?.lua"
                            local calls,live=0,{}
                            function NotifyOnNewObject(key,fn)
                                calls=calls+1
                                if calls==failAt then
                                    if throws then error("temporary failure") end
                                    return false
                                end
                                assert(not live[key],key)
                                live[key]=fn
                            end
                            function RegisterLoadMapPreHook(fn) return NotifyOnNewObject("map",fn) end
                            local m=require("tempo."..driver)
                            assert(not pcall(m.tick,2))
                            m.tick(nil)
                            assert(calls==failAt)
                            m.tick(2)
                            for i=1,100 do m.tick(nil); m.tick(2) end
                            assert(calls==4)
                            if driver=="encounter" then
                                assert(live["/Script/Blossom.BattleOccurDirection"])
                                assert(live["/Script/Blossom.InBattlePlaySequencerComponent"])
                                live.map()
                            else
                                assert(live["/Script/Blossom.LevelField"] and live["/Script/Blossom.UIFadeActor"])
                                assert(live["/Script/Blossom.FieldLevelChangeShortPlayBase"])
                            end
                        """)


class PartyDlcTests(unittest.TestCase):
    def setUp(self):
        self.vm = module(MODS / "PartySwap/Scripts", "party_dlc", """
            locale={t=function(id) return id end,token=function() return "auto" end}
            function noop() end
            api={dlc=function(wanted,factor,ring,vip)
                last={wanted,factor,ring,vip}
                return available,0,0,0
            end}
        """)

    def test_migration_is_one_shot_and_pause_preserves_user_choice(self):
        self.vm.execute(r"""
            available=7
            local d=subject.new("\n        bonus = true,\n        vip = true,",locale,noop)
            assert(d.option("bonus").default=="10" and d.option("vip").default=="5")
            local v={bonus="20",vip="1",ring="10"}
            assert(d.apply(v) and not d.apply(v))
            assert(d.option("bonus").default=="3" and d.option("vip").default=="original")
            assert(d.poll(api,false) and last[1]==0)
            assert(not d.poll(api,true) and table.concat(last,",")=="7,20,10,1")
            d.park(api)
            assert(table.concat(last,",")=="0,3,0,0")
            assert(not d.poll(api,true) and table.concat(last,",")=="7,20,10,1")
            d.apply({bonus="99",ring="2",vip=true})
            d.poll(api,true)
            assert(table.concat(last,",")=="0,3,0,0")
        """)

    def test_visibility_and_native_requests_use_the_same_bits(self):
        self.vm.execute("""
            local d=subject.new("",locale,noop)
            for id,bit in pairs({ring=4,vip=2,bonus=1}) do
                d.apply({[id]="5"})
                for mask=0,7 do
                    available=mask
                    d.poll(api,true)
                    assert(last[1]==bit)
                    assert((d.option(id).disabledBy==nil)==((mask & bit)~=0))
                end
            end
        """)
