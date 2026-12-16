"""Replay raw XInput samples without connecting a controller or loading a DLL."""
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class PadInputTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            Pad=require('pad_input')
            pad=Pad.new()
            ms,mode,slot=0,'panel',0
            A,B,X,Y,Menu,View,LB,RB,L3,R3=0x1000,0x2000,0x4000,0x8000,16,32,256,512,64,128
            function sample(mask,extra,delta)
                ms=ms+(delta or 16)
                local s={foreground=true,connected=true,slot=slot,mask=mask or 0,ms=ms,
                    lx=0,ly=0,rx=0,ry=0,lt=0,rt=0}
                for k,v in pairs(extra or {}) do s[k]=v end
                return s
            end
            function tick(mask,extra,delta)
                local event=pad:step(sample(mask,extra,delta),mode)
                return event
            end
            function idle(mask,extra,delta)
                local actual=tick(mask,extra,delta)
                assert(actual==nil,'unexpected '..tostring(actual)..' at '..ms)
            end
            function tap(mask,event)
                idle(mask)
                assert(tick()==event,'expected '..event..' at '..ms)
                idle()
            end
            function openOnce()
                idle(L3)
                for _=1,3 do idle(L3,nil,333) end
                assert(tick(L3,nil,1)=='open')
                for _=1,10 do idle(L3,nil,250) end
                idle()
            end
        """)

    def test_dll_loaded_once_from_active_module_directory_no_implicit_self_argument(self):
        self.vm.execute(r"""
            local loaded,polled=0,0
            package.searchpath=function(name,path)
                assert(name=='pad_input' and path==package.path)
                return [[Z:\Game\ue4ss\Mods\SynthesisAssist\Scripts\pad_input.lua]]
            end
            package.loadlib=function(file,symbol)
                loaded=loaded+1
                assert(file==[[Z:\Game\ue4ss\Mods\SynthesisAssist\Scripts\synthesis_pad.dll]])
                assert(symbol=='luaopen_synthesis_pad')
                return function()
                    return {poll=function(...)
                        assert(select('#',...)==0)
                        polled=polled+1
                        return sample(polled==2 and A or 0)
                    end}
                end
            end
            assert(pad:step(pad:poll(),mode)==nil)
            assert(pad:step(pad:poll(),mode)==nil)
            assert(pad:step(pad:poll(),mode)=='accept')
            pad:reset()
            assert(pad:poll().ms==ms and loaded==1 and polled==4)
        """)

    def test_deck_keyboard_requires_an_explicit_request_on_the_accept_release_frame(self):
        self.vm.execute("""
            local calls,mask=0,0
            local api={poll=function() return sample(mask) end}
            package.loadlib=function() return function() return api end end
            api.showKeyboard=function(...)
                assert(select('#',...)==0)
                calls=calls+1
                return true
            end
            local function frame(m)
                mask=m
                local event=pad:step(pad:poll(),'panel')
                return event
            end
            frame(0); frame(A); frame(A)
            assert(not pad:showKeyboard() and calls==0)
            assert(frame(0)=='accept' and calls==0)
            assert(pad:showKeyboard() and not pad:showKeyboard() and calls==1)
            assert(frame(1)=='up' and not pad:showKeyboard())
            frame(0); frame(B); assert(frame(0)=='back' and not pad:showKeyboard())
            frame(A); assert(frame(0)=='accept')
            frame(0); assert(not pad:showKeyboard() and calls==1)
            for _,show in ipairs({false,function() return false end,function() error('no Steam') end}) do
                api.showKeyboard=show
                pad:reset(); frame(0); frame(A)
                assert(frame(0)=='accept' and not pad:showKeyboard())
            end
        """)

    def test_unavailable_export_initializer_and_poll_fail_silently(self):
        self.vm.execute("""
            local logs=0
            print=function() logs=logs+1 end
            local attempts=0
            package.searchpath=function() attempts=attempts+1; return nil end
            assert(not pad:poll() and not pad:poll() and attempts==1)
            package.searchpath=function() return 'Mods/SynthesisAssist/Scripts/pad_input.lua' end
            for _,loader in ipairs({
                function() return nil,'DLL missing' end,
                function() error('bad loader') end,
                function() return function() error('bad initializer') end end,
                function() return function() return {poll=false} end end,
                function() return function() return {poll=function() error('bad poll') end} end end
            }) do
                package.loadlib=loader
                local p=Pad.new()
                assert(not p:poll() and not p:poll())
            end
            package.loadlib=nil
            assert(not Pad.new():poll() and logs==0)
        """)

    def test_failed_poll_cancels_a_press_even_if_caller_skips_nil_samples(self):
        self.vm.execute("""
            local provider
            package.loadlib=function() return function()
                return {poll=function() return provider() end}
            end end
            for _,fn in ipairs({
                function() error('transient') end, function() return nil end,
                function() return {foreground=false} end, function() return {connected=false} end,
                function() return {foreground=true,connected=true} end
            }) do
                pad:reset()
                idle(); idle(A)
                provider=fn
                local s=pad:poll()
                assert(not s or s.foreground==false or s.connected==false)
                provider=function() return sample() end
                assert(not pad:step(pad:poll(),mode))
                tap(A,'accept')
            end
        """)

    def test_panel_single_shots_fire_only_on_release_and_reject_contact_bounce(self):
        self.vm.execute("""
            for mask,event in pairs({[A]='accept',[B]='back',[X]='toggle',[Y]='hint',
                [Menu]='review',[View]='guide',[LB]='prevTab',[RB]='nextTab'}) do
                pad:reset()
                idle(mask); idle()  -- Already down when the panel appeared.
                idle(mask)
                for _=1,8 do idle(mask,nil,250) end
                assert(tick()==event,event)
                idle(mask); idle()  -- Electrical bounce cannot confirm twice.
                idle(mask); idle()
                idle(0,nil,90); tap(mask,event)
            end
        """)

    def test_dpad_and_analog_repeat_at_most_once_per_sample_with_hysteresis(self):
        self.vm.execute("""
            idle()
            for mask,event in pairs({[1]='up',[2]='down',[4]='left',[8]='right'}) do
                assert(tick(mask)==event)
                idle(mask,nil,300)
                assert(tick(mask,nil,40)==event)
                idle(mask,nil,0)
                idle(mask,nil,94)
                assert(tick(mask,nil,1)==event)
                assert(tick(mask,nil,310)==event)
                idle(mask,nil,1)
                idle()
            end
            for _,v in ipairs({{'lx',-32768,'left'},{'lx',32767,'right'},
                {'ly',-32768,'down'},{'ly',32767,'up'},
                {'ry',-32768,'scrollDown'},{'ry',32767,'scrollUp'}}) do
                idle(0,{[v[1]]=12000})
                assert(tick(0,{[v[1]]=v[2]})==v[3])
                local reduced={[v[1]]=v[2]>0 and 12000 or -12000}
                idle(0,reduced,220)
                assert(tick(0,reduced,125)==v[3])
                idle(0,{[v[1]]=8000})
                idle(0,reduced,120)
                idle()
            end
            idle(0,{rx=30000})
            idle()
            idle(0,{lx=22000,ly=22000})
            idle()
            assert(tick(0,{lx=20000,ly=32000})=='up')
        """)

    def test_triggers_release_once_ignore_noise_and_never_repeat(self):
        self.vm.execute("""
            idle()
            for key,event in pairs({lt='prevSub',rt='nextSub'}) do
                idle(0,{[key]=65}); idle()
                idle(0,{[key]=80}); idle(0,{[key]=250})
                for _=1,5 do idle(0,{[key]=240},160) end
                idle(0,{[key]=55})
                idle(0,{[key]=150})
                assert(tick(0,{[key]=12})==event)
                idle()
            end
            idle(A,{lt=20,rt=20,lx=2500,ry=-4100})
            assert(tick()=='accept')
        """)

    def test_open_needs_a_full_second_and_never_repeats_before_neutral(self):
        self.vm.execute("""
            mode='closed'
            idle(); idle(L3); idle()
            idle(L3); idle(L3,nil,333); idle(L3,nil,333); idle(0,nil,333)
            idle(L3); idle(L3,nil,333); idle(L3,nil,333); idle(0,nil,334)
            openOnce(); openOnce()
        """)

    def test_cancel_requires_a_fresh_click_and_cannot_leak_into_open(self):
        self.vm.execute("""
            mode='closed'; idle(); idle(L3)
            for _=1,4 do idle(L3,nil,200) end
            assert(tick(L3,nil,200)=='open')
            mode='cancel'
            for _=1,6 do idle(L3,nil,200) end
            idle(); tap(L3,'cancel')
            idle(L3); idle(L3|RB); idle(L3); idle()
            idle(L3); for _=1,7 do idle(L3,nil,200) end; idle()
            idle(L3); mode='closed'
            for _=1,6 do idle(L3,nil,200) end
            idle(); openOnce()
        """)

    def test_open_requires_solo_l3_from_neutral_to_threshold(self):
        self.vm.execute("""
            mode='closed'
            idle(L3); idle()
            for _,m in ipairs({A,B,X,Y,Menu,View,LB,RB,R3,L3|R3,1,2,4,8}) do idle(m); idle() end
            idle(L3); idle(R3); idle()
            idle(R3); idle(L3); idle()
            idle(L3); idle(L3|R3); idle(L3); idle()
            idle(R3); idle(L3|R3); idle(L3); idle()
            idle(L3); idle(0,{lt=200}); idle()
            idle(L3); idle(L3,{ry=21000}); idle()
            idle(L3); for _=1,4 do idle(L3,nil,200) end
            idle(L3|RB,nil,200); idle(L3,nil,200); idle()
            openOnce()
        """)

    def field_gestures(self):
        self.vm.execute("""
            mode='closed'
            owner='field:pc1:world1'
            function field(mask,dt,key,extra)
                local s=sample(mask,extra,dt)
                local event,origin=pad:step(s,mode)
                if event or pad:trackingRelease() then
                    return pad:field(s,key or owner,event,origin)
                end
            end
            function hold(n,dt)
                for _=1,n do assert(not field(L3,dt)) end
            end
        """)

    def test_field_requires_the_same_full_second_and_does_not_toggle_on_release(self):
        self.field_gestures()
        self.vm.execute("""
            -- Already held on entry. Wait for a fresh gesture.
            hold(5,200); assert(not field())
            assert(not field(L3)); assert(not field(L3,90))
            assert(not field(0,70))
            assert(not field()); assert(not field())
            assert(not field(L3)); hold(9,100); assert(not field(0,99))
            assert(not field(L3)); hold(3,333)
            assert(field(L3,1)=='toggle')
            hold(18,200); assert(not field())
            assert(not field(L3)); hold(4,205); assert(field(L3,205)=='toggle')
            assert(not field())
        """)

    def test_field_gesture_rejects_changed_context_button_or_controller(self):
        self.field_gestures()
        self.vm.execute("""
            local other='field:pc1:world2'
            for _,fault in ipairs({
                function() return field(L3,16,other) end,
                function() return field(0,16,other) end,
                function() return field(L3,16,{}) end,
                function() return field(L3,16,'') end,
                function() return field(L3,16,owner,{foreground=false}) end,
                function() return field(L3,16,owner,{connected=false}) end,
                function() return field(L3,16,owner,{slot=1}) end,
                function() return field(L3,16,owner,{lx=22000}) end,
                function() return field(L3,16,owner,{rt=255}) end,
                function() return field(L3|RB) end,
                function() return field(0,421) end,
                function() return pad:reset() end,
                function() return pad:step(sample(L3),'blocked') end,
                function() return pad:step(sample(L3),'run') end,
                function() return pad:step(sample(L3),'panel') end
            }) do
                pad:reset(); field(); hold(4,328)
                assert(not fault())
                assert(not field())
                assert(not pad.origin and not pad.fieldStart)
            end
            -- A gesture whose first sample belonged to the workshop is invalid.
            field(); idle(L3); pad.origin='room:1'
            assert(not field(L3)); assert(not field())
            field(); idle(L3); pad.origin='room:1'; assert(not field())
            -- A gap in polling, R3 alone, and the Mod Hub combo do nothing.
            field(); hold(3,300); assert(not field(L3,421)); hold(6,200); assert(not field())
            field(); assert(not field(R3)); assert(not field())
            field(); assert(not field(RB|L3)); assert(not field(L3)); assert(not field())
            field(); hold(2,110); assert(not field(R3)); assert(not field(0,241))
            field(); hold(5,200); assert(field(L3,200)=='toggle')
        """)

    def test_mod_hub_and_multi_button_gestures_cannot_confirm_on_partial_release(self):
        self.vm.execute("""
            local keys={A,B,X,Y,Menu,View,LB,RB,L3,R3,1,2,4,8,0x0400,0x0800}
            for _,m in ipairs({'panel','run','closed'}) do
                mode=m
                for _,a in ipairs(keys) do
                    for _,b in ipairs(keys) do
                        if a~=b then
                            pad:reset(); idle()
                            idle(a|b); idle(a); idle()
                            pad:reset(); idle()
                            local first=tick(a)
                            assert(not first or a<=8)
                            idle(a|b); idle(b); idle()
                        end
                    end
                end
                idle(RB); idle(RB|L3); idle(L3); idle(L3|R3); idle()
                idle(L3); idle(RB|L3); idle(RB); idle()
                idle(L3|R3); idle(L3|R3|RB); idle(L3|R3); idle()
            end
            mode='panel'
            for _,extra in ipairs({{lt=255},{rt=255},{lx=20000},{ly=-30000},{ry=20000},{rx=30000}}) do
                idle(); idle(A); idle(A,extra); idle(A); idle()
                idle(A,extra); idle(A); idle()
            end
            idle(0,{lt=240,rt=210}); idle(0,{lt=150}); idle()
            idle(A); idle(Menu); idle()
            tap(A,'accept')
        """)

    def test_blocked_and_run_accept_only_the_allowed_commands(self):
        self.vm.execute("""
            for _,m in ipairs({'blocked','unknown','run'}) do
                mode=m; idle()
                for _,mask in ipairs({A,X,Y,View,Menu,LB,RB,L3,R3,L3|R3,1,2,4,8}) do idle(mask); idle() end
                idle(0,{ly=21000}); idle()
                idle(0,{lt=225}); idle()
                if m=='run' then tap(B,'back') else idle(B); idle() end
            end
            mode='panel'; idle(); idle(A)
            mode='blocked'; idle(A); idle()
            mode='panel'; idle(A); idle(); tap(A,'accept')
            idle(B); mode='run'; idle(B); idle(); tap(B,'back')
            idle(B); mode='panel'; idle(); tap(B,'back')
        """)

    def test_focus_device_gap_clock_reset_and_malformed_samples_require_a_fresh_press(self):
        self.vm.execute("""
            for _,change in ipairs({{foreground=false},{connected=false},{slot=2},
                {slot=8},{lt=-1},{rt=256},{mask=1.5},{lx=32768},{ry=-32769},
                {ms=0/0},{ms=math.huge},{ms=-1},{ms='100'},{foreground=1}}) do
                pad:reset(); idle(); idle(A); idle(0,change)
                idle(A); idle(); tap(A,'accept')
            end
            idle(A); idle(0,nil,800)
            idle(0,nil,100); tap(A,'accept')
            idle(A); idle(0,nil,-10); idle(0,nil,120); tap(A,'accept')
            idle(A); pad:reset(); idle(A); idle(); tap(A,'accept')
            idle(A); assert(not pad:step(nil,mode)); idle(); tap(A,'accept')
            idle(A); local bad=sample(); bad.ry=nil
            assert(not pad:step(bad,mode)); idle(); tap(A,'accept')
            idle(A); slot=1; idle(A); idle(); tap(A,'accept')
            assert(tick(2)=='down'); idle(2,nil,900); idle(2,nil,100); idle()
            mode='closed'; idle(); idle(L3); idle(0,{foreground=false}); idle()
            openOnce()
        """)


if __name__ == "__main__":
    unittest.main()
