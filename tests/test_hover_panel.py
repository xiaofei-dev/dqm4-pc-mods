import unittest
from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class HoverPanelTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.lua.execute("""
            package.path=scripts..'/?.lua;'..package.path
            H=require('hover_panel')
            ui={state={model={screen='preview'}}}
            calls=0
            function hit(w) calls=calls+1; return w==point end
            function step(t,x,y,b) return H.tick(ui,t,x,y,b,hit) end
        """)

    def test_rest_delay_is_passive_and_scroll_rearms_it(self):
        self.lua.execute("""
            for i=1,200 do H.bind(ui,i,{text='row '..i}) end
            point=3
            assert(step(0,500,300)==nil and step(.50,503,301)==nil and calls==0)
            local evt,card=step(.53,503,302)
            assert(evt=='show' and card.text=='row 3')
            local saved=calls
            assert(step(.60,502,300)==nil and calls==saved+1)
            point=4
            assert(step(.62,502,300)=='hide')
            assert(step(.90,502,300)==nil)
            evt,card=step(1.2,502,300)
            assert(evt=='show' and card.text=='row 4')
            assert(step(1.21,520,301)=='hide')
            assert(step(1.8,520,301)=='show')
            assert(step(1.81,520,301,true)=='hide')
            assert(step(5,520,301)==nil and step(5.53,520,301)=='show')
            assert(step(5.54,nil,nil)=='hide')
            point=nil
            step(6,100,200); step(6.6,100,200)
            saved=calls
            for i=1,60 do step(6.6+i/60,100,200) end
            assert(calls==saved)
        """)

    def test_scroll_from_a_gap_under_a_stationary_pointer_restarts_delay(self):
        self.lua.execute("""
            local scroll={y=5,GetScrollOffset=function(self) return self.y end}
            ui.reviewScrolls={detail=scroll}
            H.bind(ui,1,{text='detail'})
            step(0,40,50)
            step(.6,40,50)
            assert(calls==1)
            point,scroll.y=1,15
            assert(not step(.8,40,50) and calls==1)
            assert(not step(1.2,40,50) and calls==1)
            assert(step(1.34,40,50)=='show' and calls==2)
        """)

    def test_popup_stays_in_bounds_and_away_from_pointer(self):
        self.lua.execute("""
            for _,screen in ipairs({{1280,800,1},{960,540,.75},{1920,1080,1.15},{3840,2160,2.3}}) do
                local w,h,u=table.unpack(screen)
                for _,x in ipairs({0,5,w/2,w-4,w}) do
                    for _,y in ipairs({0,h/2,h-3,h}) do
                        local l,t=H.place(x,y,w,h,332*u,180*u,u)
                        assert(l>=0 and t>=0 and l+332*u<=w and t+180*u<=h)
                        assert(l>x or l+332*u<x)
                    end
                end
            end
        """)

    def test_mastery_stock_and_reserve_are_read_only_and_lazy(self):
        self.lua.execute("""
            local db={skills={s={name='Insight'}},maxPoints={s=150}}
            local data={db=db,stock={s=5},policy={configuredThresholds={s=3}}}
            local model=ui.state.model
            model.hintData=data
            H.bind(ui,1,{skill='s'})
            point=1
            step(0,100,40); assert(not data.context)
            local e,c=step(.6,100,40)
            assert(e=='show' and c.title=='Insight' and c.text:find('150 SP',1,true))
            assert(c.text:find('Owned 5',1,true) and c.text:find('Minimum 3',1,true))
            assert(data.stock.s==5 and data.policy.configuredThresholds.s==3)
            assert(H.resolve(model,'all').text and H.resolve(model,{skill='not-a-tree'})==nil)
        """)


if __name__ == '__main__':
    unittest.main()
