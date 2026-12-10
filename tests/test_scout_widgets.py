"""Exercise the production UMG tracker against simulated, naturally finishing playbacks."""
import unittest


from lupa.lua54 import LuaRuntime

from mod_paths import PACE_SCRIPTS


class ScoutWidgetTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime(unpack_returned_tuples=True)
        script = PACE_SCRIPTS / "scout_widgets.lua"
        self.vm.globals().module = self.vm.execute(script.read_text(encoding="utf-8"))
        self.vm.execute("""
            local function valid() return true end
            local function clip()
                return {IsValid=valid, cursor=0, playing=false, writes={}}
            end
            judgement, countUp, colour = clip(), clip(), clip()
            widget = {IsValid=valid, GetAddress=function() return 100 end,
                _irritate_field_anim=judgement, _count_up_anim=countUp,
                _gauge_color_change_01_anim=colour}
            function widget:IsAnimationPlaying(a) return a.playing end
            function widget:GetAnimationCurrentTime(a) return a.cursor end
            function widget:SetPlaybackSpeed(a, speed)
                assert(a.playing)
                a.speed = speed
                a.writes[#a.writes + 1] = speed
            end
            now = 0
            tracker = module.new(function() return now end)
            function start(a, speed, duration)
                a.playing, a.cursor, a.duration, a.speed = true, 0, duration, speed
            end
            function frame(setting)
                now = now + 1/60
                for _, a in ipairs({judgement, countUp, colour}) do
                    if a.playing then
                        a.cursor = a.cursor + a.speed/60
                        if a.cursor >= a.duration then a.playing = false end
                    end
                end
                return tracker:update(widget, "gauge", setting)
            end
            function frames(number, setting)
                for i=1,number-1 do frame(setting) end
                return frame(setting)
            end
        """)

    def test_three_checkpoints_complete_naturally_at_each_setting(self):
        # Synthetic cue times measure the effect of retiming the whole player.
        # They do not stand for keyframes extracted from the game asset.
        durations = self.vm.execute("""
            local result = {}
            for _, setting in ipairs({1, 4}) do
                local elapsed = now
                start(judgement, 1.1, 3.3)
                for i=1,3 do
                    while judgement.playing and judgement.cursor < 1.1*i do frame(setting) end
                    result[#result + 1] = now - elapsed
                    elapsed = now
                end
                assert(not judgement.playing)
                if setting == 1 then assert(#judgement.writes == 0) end
                tracker:reset()
            end
            assert(#judgement.writes == 1 and judgement.writes[1] == 4.4)
            return table.unpack(result)
        """)
        for duration in durations[:3]:
            self.assertAlmostEqual(duration, 1, delta=1/60 + 1e-6)
        self.assertGreater(durations[3], 0.25)
        self.assertLess(durations[3], 0.36)  # Includes time to measure stock rate.
        for duration in durations[4:]:
            self.assertAlmostEqual(duration, 0.25, delta=1/60 + 1e-6)

    def test_slider_and_release_preserve_each_players_baseline(self):
        self.vm.execute("""
            start(judgement, 1.1, 10)
            start(countUp, 1, 10)
            start(colour, 1, 10)
            local n, rate = frames(15, 4)
            assert(n==2 and rate==4.4 and judgement.speed==4.4 and countUp.speed==4)
            n, rate = frame(2)
            assert(n==2 and rate==2.2 and countUp.speed==2)
            n, rate = frame(1)
            assert(n==0 and rate==nil and judgement.speed==1.1 and countUp.speed==1)
            assert(#colour.writes==0 and colour.speed==1)
        """)

    def test_replay_remeasures_rate_without_an_idle_frame(self):
        self.vm.execute("""
            start(judgement, 1.1, 10)
            assert(select(2,frames(15,4))==4.4)
            start(judgement, 1, 10)
            local _, reported = frame(4)
            assert(reported==nil and judgement.speed==1)
            assert(select(2,frames(15,4))==4)
            tracker:reset()
            assert(judgement.speed==1)
        """)

    def test_preserve_external_speed_and_rearm_after_replay(self):
        self.vm.execute("""
            start(judgement, 1.1, 10)
            frames(15,4)
            judgement.speed = 2
            local n, rate = frames(40,4)
            assert(n==0 and rate==nil and judgement.speed==2 and #judgement.writes==1)
            start(judgement, 1.1, 10)
            assert(select(2,frames(15,4))==4.4)
            tracker:reset()
            assert(judgement.speed==1.1)
            start(judgement, 1.5, 10)
            local prior = #judgement.writes
            frames(45,4)
            tracker:reset()
            assert(judgement.speed==1.5 and #judgement.writes==prior)
        """)

    def test_short_clips_and_non_judgement_diagnostics(self):
        self.vm.execute("""
            start(judgement,1.1,0.055)
            start(countUp,1,10)
            local n, rate = frames(15,4)
            assert(n==1 and rate==nil and #judgement.writes==0)
            tracker:reset()
            assert(countUp.speed==1)
        """)

    def test_reset_forgets_destroyed_widget_and_restores_live_playback(self):
        self.vm.execute("""
            start(judgement, 1.1, 10)
            frames(15, 4)
            local result = {IsValid=function() return true end, GetAddress=function() return 200 end}
            tracker:update(result, "result", 4)
            result.IsValid = function() error("stale widget") end
            tracker:reset()
            assert(judgement.speed==1.1 and next(tracker.slots)==nil)
            assert(select(2, frames(15, 4))==4.4)
        """)


if __name__ == "__main__":
    unittest.main()
