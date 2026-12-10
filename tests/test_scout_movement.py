"""Exercise field movement without a game executable, gamepad, or native DLL."""
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import PACE_SCRIPTS


class ScoutMovementTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime(unpack_returned_tuples=True)
        self.vm.globals().scripts = PACE_SCRIPTS.as_posix()
        self.vm.execute(r"""
            package.path = scripts .. "/?.lua"
            local id = 0
            function object(t)
                id = id + 1
                t.id = id
                function t:IsValid() return not self.invalid end
                function t:GetAddress() return self.id end
                return t
            end
            function StaticFindObject(path)
                if path ~= "/Script/Blossom.TakeFieldScoutComponent" then
                    return object({path=path})
                end
            end
            PropertyTypes = {IntProperty=1, ByteProperty=2}
            function RegisterCustomProperty() end
            function FName(key) return key end
            keys, writes, reads, x, y, yaw = {}, {}, 0, 0, 0, 0
            pc = object({
                IsLocalPlayerController=function() return not remote end,
                IsMoveInputIgnored=function() return ignored end,
                IsInputKeyDown=function(_, k) return keys[k.KeyName] == true end,
                GetInputAnalogKeyState=function(_, k)
                    reads = reads + 1
                    if bad then error("controller unavailable") end
                    if k.KeyName == "Gamepad_LeftX" then return x end
                    assert(k.KeyName == "Gamepad_LeftY")
                    return y
                end,
                GetControlRotation=function() return {Yaw=yaw} end,
            })
            move = object({
                _walk_speed=240, _move_speed=600, _dash_speed=750, MaxWalkSpeed=317,
                _input_threshold=0.15, _walk_input_threshold=0.65, Velocity={X=0, Y=0},
                IsMovingOnGround=function() return not airborne end,
                GetFullName=function() return "test movement" end,
                AddInputVector=function(self, v, force)
                    assert(force == false and v.Z == 0)
                    writes[#writes+1] = {x=v.X, y=v.Y, cap=self.MaxWalkSpeed}
                end,
            })
            pawn = object({
                Controller=pc, CharacterMovement=move,
                IsA=function(_, cls) return cls.path == "/Script/Blossom.FieldPlayer" end,
                isScoutMode=function() return not roaming end, isScoutAction=function() return true end,
                K2_GetActorLocation=function() return {X=1,Y=2} end,
                GetComponentByClass=function() return move end,
            })
            action = object({_owner=pawn, _lock_on_chara=object({}),
                GamePaceScoutMovementState=4, GamePaceScoutMeatHit=1})
            pawn._field_scout_action = action
            playable = object({IsA=function(_, cls)
                return cls.path == "/Script/Blossom.LevelFieldState_Playable" end})
            menu = object({IsA=function() return false end})
            manager = object({_level_field_state=playable})
            field = object({_level_field_data=object({player=pawn,level_field_state_manager=manager})})
            function FindFirstOf(name) assert(name == "LevelField"); return field end
            local viewport = object({})
            local gameplay = object({
                GetPlayerPawn=function() return pawn end, IsGamePaused=function() return paused end,
            })
            package.loaded.UEHelpers = {GetGameViewportClient=function() return viewport end,
                GetGameplayStatics=function() return gameplay end}
            walk, run = require("scout_movement"), require("runspeed")
            -- Exercise the supported executable path without opening any real files.
            local dos = "MZ"..string.rep("\0",58)..string.pack("<I4",64)
            local pe = "PE\0\0"..string.rep("\0",4)..string.pack("<I4",0x6aec8094)
                ..string.rep("\0",68)..string.pack("<I4",0x25b6b000)
            io.open = function()
                return {read=function(_,n) return n == 64 and dos or pe end,
                    seek=function(_,mode,pos) return pos end, close=function() end}
            end
            guardTicks, guardResets = 0, 0
            package.loadlib = function(_,name)
                return function()
                    if name == "scout_guard_start" then return true end
                    if name == "scout_guard_tick" then guardTicks = guardTicks + 1 end
                    if name == "scout_guard_reset" then guardResets = guardResets + 1 end
                end
            end
            function tick()
                return walk.tick(true, {runEnabled=true, ["movement.runSpeed"]=2.2})
            end
            function expect(cap)
                local n = #writes
                tick()
                if cap then
                    assert(#writes == n+1 and math.abs(writes[n+1].cap - cap) < 1e-5)
                else
                    assert(#writes == n, "unexpected movement")
                end
            end
        """)

    def test_radial_dead_zone_and_walk_threshold(self):
        self.vm.execute("""
            x, y = .12, .12; expect(nil)
            x, y = .20, .10; expect(nil)
            x, y = .50, 0; expect(240)
            x = .66; expect(240)
            x = .70; expect(600)
            x = .64; expect(600)
            x = .60; expect(240)
            x = 0; expect(nil); assert(move.MaxWalkSpeed == 317)
            move._input_threshold = .42
            x = .4; expect(nil)
            x, y, yaw = .5, .5, 90; expect(600)
            local v = writes[#writes]
            assert(math.abs(v.x + 1/math.sqrt(2)) < 1e-6 and math.abs(v.y + v.x) < 1e-6)
            x, y = -32768/32767, 0; expect(600)
            yaw = 0/0; expect(nil); assert(move.MaxWalkSpeed == 317)
        """)

    def test_menu_pause_and_local_controller_require_neutral(self):
        self.vm.execute("""
            for _, flag in ipairs({"ignored", "paused", "remote", "menuOpen", "missing"}) do
                x = 1; expect(600)
                local n = reads
                _G[flag] = true
                if menuOpen then manager._level_field_state = menu end
                pc.invalid = missing
                expect(nil); assert(reads == n and move.MaxWalkSpeed == 317)
                _G[flag] = false
                pc.invalid, manager._level_field_state = false, playable
                expect(nil)
                keys.W = true; expect(600)
                keys.W = false; expect(nil)
                x = 0; expect(nil)
                x = .5; expect(240)
            end
            assert(guardTicks == 35 and guardResets == 0)
        """)

    def test_interrupted_axis_sample_does_not_abort_the_throw_guard(self):
        self.vm.execute("""
            for _, issue in ipairs({"nil", "nan", "infinite", "range", "exception"}) do
                x, y = 1, 0; expect(600)
                if issue == "nil" then x = nil
                elseif issue == "nan" then y = 0/0
                elseif issue == "infinite" then x = math.huge
                elseif issue == "range" then y = -2
                else bad = true end
                expect(nil); assert(move.MaxWalkSpeed == 317)
                keys.D = true; expect(600); keys.D = false
                x, y, bad = 0, 1, false; expect(nil)
                y = 0; expect(nil)
                y = .5; expect(240)
            end
            assert(guardTicks == 30 and guardResets == 0)
        """)

    def test_keyboard_override_and_release_preserve_external_cap(self):
        self.vm.execute("""
            y = -1
            keys.W, keys.S = true, true; expect(nil)
            keys.S = false; expect(600)
            assert(reads == 0 and writes[1].x == 1 and writes[1].y == 0)
            keys = {}; expect(600); assert(writes[2].x == -1)
            move.MaxWalkSpeed = 444
            y = 0; expect(nil); assert(move.MaxWalkSpeed == 444)
            y = .5; expect(240)
            walk.reset()
            assert(move.MaxWalkSpeed == 444 and guardResets == 1)
        """)

    def test_dash_uses_the_field_selection_and_live_multiplier_once(self):
        self.vm.execute("""
            run.tick(2.2)
            move.MaxWalkSpeed, roaming = move._dash_speed, true
            expect(nil)
            move.MaxWalkSpeed, roaming = 317, false
            x = .5
            for i=1,3 do expect(nil) end
            expect(1650)
            run.tick(2.5); expect(1875)
            x, y = .12, .12; expect(nil); assert(move.MaxWalkSpeed == 317)
            x = 1; expect(1875)
            run.tick(1); expect(750)
            action.GamePaceScoutMovementState = 5; expect(nil)
            assert(move.MaxWalkSpeed == 317)
        """)

    def test_native_throw_recruitment_and_cleanup_are_untouched(self):
        self.vm.execute("""
            y = 1
            action.GamePaceScoutMovementState = 3; expect(nil)
            action.GamePaceScoutMovementState, action.GamePaceScoutMeatHit = 4, 0; expect(nil)
            action.GamePaceScoutMeatHit, airborne = 1, true; expect(nil)
            airborne = false; expect(600)
            for phase=5,7 do
                action.GamePaceScoutMovementState = phase; expect(nil)
                assert(move.MaxWalkSpeed == 317 and action.GamePaceScoutMovementState == phase)
            end
            assert(reads == 2)
        """)
