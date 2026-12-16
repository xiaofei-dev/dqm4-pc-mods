import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class MemberDragTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            M=require('team_members')
            function rect(x,y,w,h)
                local r={left=x,top=y,width=w,height=h}
                function r:GetCachedGeometry() return self end
                function r:IsHovered() return self.hover or false end
                function r:IsPressed() return self.pressed or false end
                function r:HasMouseCapture() return self.capture or false end
                function r:SetClickMethod(n) self.method=n end
                return r
            end
            ui={group={},dragSources={},memberTargets={},memberRows={},memberHits={},
                listScroll=rect(10,60,400,240),nativeDrag=true}
            head={enabled=true,latch=rect(10,10,95,40)}
            row={enabled=true,latch=rect(10,60,280,40)}
            portrait={enabled=true,latch=rect(335,245,30,30)}
            for i=1,4 do
                ui.memberHits[i]=rect(10+100*(i-1),10,95,40)
                ui.memberTargets[i]=rect(15+100*(i-1),15,85,30)
                ui.memberRows[i]=rect(10,60+42*(i-1),400,40)
            end
            M.bind(ui,head,{from=1},true)
            M.bind(ui,row,{from=1})
            M.bind(ui,portrait,{team='coop',member=4})
            slate,layout={},{}
            local mx,my
            function layout:GetMousePositionOnPlatform() return {X=mx+900,Y=my+150} end
            function slate:IsUnderLocation(g,p)
                local x,y=p.X-900-g.left,p.Y-150-g.top
                return x>=0 and y>=0 and x<g.width and y<g.height
            end
            function frame(x,y,down,prev)
                mx,my=x,y
                if down==nil then down,prev=M.slateButton(ui) end
                return M.tick(ui,down,function() return x/2,y/2 end,
                    function() return slate,layout end,prev)
            end
        """)

    def test_physical_edge_without_hover_or_capture(self):
        self.vm.execute("""
            -- Initial hover remains on a different slot, as with a Slate capture.
            head.mouseState='hovered'
            assert(not frame(340,250,1,0))
            assert(ui.memberDrag.source.member==4)
            local moving,n=frame(312,11,1,1)
            assert(moving and n==4,'edge of the full header should accept a drop')
            local done,slot,source=frame(25,155,0,1)
            assert(done and slot==3 and not ui.memberDrag)
            local action,arg=M.drop(source,slot)
            assert(action=='buildApplyMember' and arg.slot==3 and arg.team=='coop' and arg.member==4)
        """)

    def test_empty_slate_geometry_and_capture_with_scaled_scrolled_ui(self):
        self.vm.execute("""
            -- The OS can report mouse-up a tick before Slate lets go.
            -- No destination becomes hovered, and GetCachedGeometry
            -- silently reports no hit anywhere in the window.
            slate.IsUnderLocation=function() return false end
            local function size(width,height)
                return {GetDesiredSize=function() return {X=width,Y=height} end}
            end
            ui.layout={width=920,height=560,x=40,y=-40,unit=.8}
            ui.memberViewport={width=2560,height=1440,dpi=2}
            ui.memberTop,ui.memberHeading,ui.memberBottom=size(888,200),size(427,26),size(888,47)
            ui.detailBox=size(439,218)
            function ui.listScroll:GetScrollOffset() return offset or 0 end
            for n=1,4 do ui.memberRows[n]=size(427,29) end
            portrait.latch.capture=true
            portrait.mouseState='normal'
            local x,y=0,0
            function layout:GetMousePositionOnPlatform() return {X=900+2*x,Y=150+2*y} end
            local function sample(px,py,down,prev,freeze)
                -- Design origin in the viewport = (304,104). Real desktop
                -- origin is offset to model a window on a second monitor.
                x,y=304+.8*px,104+.8*py
                return M.tick(ui,down,function()
                    if freeze=='first' then return 304+.8*74,104+.8*231 end
                    if freeze then return 0,0 end
                    return x,y
                end,function() return slate,layout end,prev)
            end
            for n=1,4 do
                sample(400,420,0,0)
                sample(404,415,1,0,n==1)
                assert(ui.memberDrag and ui.memberDrag.source.member==4)
                local moved,over=sample(74+(n-1)*107.5,231,1,1,true)
                assert(moved and over==n)
                local done,to,source=sample(74+(n-1)*107.5,231,0,1,true)
                assert(done and to==n and source.member==4)
            end
            -- Slate capture can freeze after motion, at a nonzero point.
            -- The floating portrait and actual release must both reach #4.
            sample(404,415,1,0)
            assert(select(2,sample(74,231,1,1))==1)
            local moved,over,source,vx,vy=sample(396.5,231,1,1,'first')
            assert(moved and over==4 and math.abs(vx-621.2)<.01 and math.abs(vy-288.8)<.01,
                'stale viewport point, expected #4 but got '..tostring(over))
            assert(select(2,sample(396.5,231,0,1,'first'))==4)
            sample(404,415,1,0)
            offset=62
            local done,n=sample(110,260,0,1)
            assert(done and n==3)
            -- Clipped rows, footer and adjacent card never accept the drop.
            for _,pos in ipairs({{110,245},{110,511},{538,231},{110,184}}) do
                sample(404,415,1,0)
                local done,n=sample(pos[1],pos[2],0,1)
                assert(done and not n)
            end
            ui.memberRows={}
            sample(404,415,1,0)
            assert(not select(2,sample(110,260,0,1)))
            sample(404,415,1,0)
            assert(select(2,sample(400,231,0,1))==4)
        """)

    def test_real_slots_accept_drag_without_slate_hits(self):
        import test_mouse_panel
        harness = test_mouse_panel.MousePanelTests()
        harness.setUp()
        harness._run_widget_case("""
            local editor=require('build_view')
            local workshop=require('workshop_ui')
            local names=require('local_names')
            local db={species={},skills={},maxPoints={}}
            for id,n in pairs(names.species) do db.species[id]={name=n,rank='S'} end
            for id,n in pairs(names.skills) do db.skills[id]={name=n}; db.maxPoints[id]=200 end
            props.AddChildToOverlay=props.AddChild
            function props:SetHorizontalAlignment(n) self.align=n end
            function props:SetClickMethod(n) self.method=n end
            function props:SetRenderOpacity(n) self.opacity=n end
            function props:HasMouseCapture() return self.capture==true end
            local mx,my,physical=0,0,0
            function props:GetMousePositionOnPlatform() return {X=mx*dpi+200,Y=my*dpi+80} end
            function props:GetMousePositionOnViewport() return {X=mx,Y=my} end
            function props:GetCachedGeometry() return {} end
            function props:IsUnderLocation() return false end
            require('pad_input').pointer=function() return physical end
            local builds=require('build_teams').apply('team-scout',db)
            local state={slot=1}
            local writes={}
            local function dispatch(action,id) writes[#writes+1]={action,id} end
            local model=editor.model(state,{monsters={}},db,{},builds)
            assert(V.panel(pc,workshop.workspace(model),dispatch))
            local u=V.padOwner()
            local function height(h) return function() return {Y=h} end end
            u.memberTop.GetDesiredSize=height(200)
            u.memberBottom.GetDesiredSize=height(47)
            u.memberHeading.GetDesiredSize=height(26)
            u.detailBox.GetDesiredSize=function() return {X=u.detailBox.width} end
            for _,row in pairs(u.memberRows) do row.GetDesiredSize=height(29) end
            local function sample(x,y,on)
                local r=u.layout
                mx=vw/dpi/2+(r.x-r.width/2+x)*r.unit
                my=vh/dpi/2+(r.y-r.height/2+y)*r.unit
                physical=on
                V.tick()
            end
            local button=u.memberButtons[1].latch
            local portraitBuilds,positions,checks=0,0,0
            local frameCallback
            EngineTickAvailable=true
            function LoopInGameThreadAfterFrames(count,callback)
                assert(count==1)
                frameCallback=callback
            end
            local originalPortrait=u.art.portrait
            function u.art.portrait(kind,size)
                portraitBuilds=portraitBuilds+1
                local face=w('Image')
                face.monster=kind
                return face
            end
            function props:SetRenderTranslation(p)
                self.pos=p
                positions=positions+1
            end
            function props:SetZOrder(z) self.z=z end
            for _,key in ipairs({'IsChecked','IsPressed','IsHovered'}) do
                local original=props[key]
                props[key]=function(...)
                    checks=checks+1
                    return original(...)
                end
            end
            V.setHints(false)
            sample(340,410,0)
            button.capture=true
            sample(340,410,1)
            assert(frameCallback and not u.dragPreview)
            local x=22+(u.layout.width-54-u.detailBox.width)*.625
            checks=0
            sample(x,231,1)
            assert(u.dropSlot==3)
            local c=assert(u.dragPreview)
            assert(c.visible and c.source==u.memberButtons[1].dragSource and c.root.visibility==3)
            assert(c.icons.children[1].children[1].monster==c.source.portrait and c.target=='#3')
            assert(c.slot.z==100 and c.root.pos.X>mx and c.root.pos.Y>my)
            assert(u.visibleRows[3].rowLook=='drop' and u.visibleRows[1].rowLook=='normal')
            local startX=mx
            for i=1,60 do
                mx=startX+i*.1
                assert(frameCallback()==false and u.dragPreview==c and c.root.pos.X>mx)
                V.tick()
            end
            for i=1,60 do assert(frameCallback()==false) end
            assert(positions==61 and portraitBuilds==1 and checks==0,
                'held drag repolled the page or relaid out its portrait')
            mx,my=vw/dpi-1,vh/dpi-2
            assert(frameCallback()==false and c.target=='×')
            assert(c.root.pos.X+c.width<=mx and c.root.pos.Y+c.height<=my)
            assert(u.visibleRows[1].rowLook=='selected' and u.visibleRows[3].rowLook=='normal')
            assert(#writes==0,'frame callback committed a slot')
            sample(x,231,0)
            assert(frameCallback() and not c.visible and not c.source and c.root.visibility==1)
            V.setHints(true)
            EngineTickAvailable=false
            u.art.portrait=originalPortrait
            button.capture=false
            button.checked=true
            V.tick()
            assert(#writes==1 and writes[1][1]=='buildApplyMember' and writes[1][2].slot==3)
            -- Release or focus loss can arrive on the motion callback only.
            -- The input tick may not run again until the next press.
            EngineTickAvailable=true
            local function frameEnd(xEnd,yEnd,status)
                sample(120,270,0)
                u.memberHits[1].capture=true
                sample(120,270,1)
                local callback=frameCallback
                sample(x,231,1)
                assert(c.visible and u.dropSlot==3)
                local r=u.layout
                mx=vw/dpi/2+(r.x-r.width/2+xEnd)*r.unit
                my=vh/dpi/2+(r.y-r.height/2+yEnd)*r.unit
                physical=status
                u.memberHits[1].capture=false
                assert(callback() and not u.memberDrag and not u.dropSlot and not c.visible,
                    'the first up/focus-loss sample must end the gesture')
                return callback
            end
            for _,ending in ipairs({{700,231,0},{x,231,-1},{120,270,0}}) do
                local callback=frameEnd(table.unpack(ending))
                sample(x,231,1)
                assert(callback() and not c.visible and not u.memberDrag)
                sample(x,231,0)
                sample(x,231,0)
                assert(#writes==1,'cancelled drag was applied on the next click')
            end
            frameEnd(x,231,0)
            sample(125,296,1) -- a new press supersedes a deferred release
            sample(125,296,0)
            sample(125,296,0)
            assert(not u.memberDrop and #writes==1)
            for _,failure in ipairs({'stale','lostOrigin'}) do
                u.memberHits[1].capture=true
                sample(120,270,1)
                sample(x,231,1)
                if failure=='stale' then
                    u.memberDrag.sampleAt=os.clock()-1
                else
                    u.memberDrag.ox,u.memberDrag.oy=nil,nil
                    mx,my=0,0
                end
                assert(frameCallback() and not u.memberDrag and not u.dropSlot and not c.visible)
                u.memberHits[1].capture=false
                sample(x,231,0)
                sample(x,231,0)
                assert(#writes==1)
            end
            local callback=frameEnd(x,231,0)
            assert(#writes==1,'the paint loop must never dispatch a write')
            sample(125,296,0) -- pointer has already moved on to slot 2
            assert(#writes==2 and writes[2][1]=='buildSwap' and writes[2][2].slot==3,
                'wrong destination after a frame-only release')
            assert(callback())
            sample(125,296,0)
            assert(#writes==2,'release replayed')
            writes[2]=nil
            -- The pointer can move after mouse-up but before the regular tick.
            -- Without a single held movement this cannot be a drag.
            u.memberHits[1].capture=true
            sample(120,270,1)
            u.memberHits[1].capture=false
            sample(x,231,0)
            sample(x,231,0)
            assert(#writes==1 and not u.memberDrag,'ordinary click became a swap')
            EngineTickAvailable=false
            -- Without render translation or native art use the canvas and
            -- a readable fallback. A late callback cannot reopen the ghost.
            props.SetRenderTranslation=nil
            u.art.portrait=function() return nil end
            sample(340,410,0)
            button.capture=true
            sample(340,410,1)
            sample(x+1,231,1)
            assert(c.slot.position.X>mx and c.visible and c.target=='#3')
            assert(c.icons.children[1].children[1].children[1].text=='#1')
            assert(frameCallback() and u.dragPreview==c)
            sample(x,231,-1)
            assert(not c.visible and not u.dropSlot and not u.memberDrag and #writes==1)
            button.capture=false
            sample(340,410,0)
            sample(340,410,0)
            u.art.portrait=originalPortrait
            local function capturedDrop(origin,px,py)
                sample(121,280,0)
                origin.capture=true
                sample(121,280,1)
                sample(px,py,1)
                sample(px,py,0)
                origin.capture=false
                sample(px,py,0)
            end
            capturedDrop(u.memberHits[1],125,296)
            assert(#writes==2 and writes[2][1]=='buildSwap')
            assert(writes[2][2].from==1 and writes[2][2].slot==2)
            capturedDrop(u.visibleRows[2].latch,x,231)
            assert(#writes==3 and writes[3][2].from==2 and writes[3][2].slot==3)
            capturedDrop(u.visibleRows['team-daily'].latch,110,260)
            assert(V.confirming() and #writes==3)
        """)

    def test_move_and_swap_across_rows_and_header(self):
        self.vm.execute("""
            for _,pressY in ipairs({20,75}) do
                for _,endY in ipairs({12,119}) do
                    frame(35,pressY,1,0)
                    local done,n,source=frame(165,endY,0,1)
                    assert(done and n==2 and not ui.memberDrag)
                    local action,arg=M.drop(source,n)
                    assert(action=='buildSwap' and arg.slot==2 and arg.from==1)
                end
            end
            -- The last part of a list row is for edit/remove, not drag.
            frame(360,75,1,0)
            frame(35,75,1,1)
            assert(not ui.memberDrag)
        """)

    def test_cancel_and_click(self):
        self.vm.execute("""
            frame(340,250,1,0)
            assert(not frame(341,250,0,1) and not ui.memberDrag)
            for _,point in ipairs({{470,120,0},{150,10,-1},{14,14,0}}) do
                frame(75,75,1,0)
                local block,n=frame(point[1],point[2],point[3],1)
                assert(block and not n and not ui.memberDrag)
            end
            -- A scrolled row painted beneath another control cannot receive a drop.
            ui.memberRows[2].top=315
            frame(340,250,1,0)
            local done,n=frame(15,320,0,1)
            assert(done and not n)
            portrait.latch.top=315
            frame(340,325,1,0)
            assert(not ui.memberDrag)
        """)

    def test_viewport_fallback_and_marshalling_failure(self):
        self.vm.execute("""
            layout.GetMousePositionOnPlatform=nil
            function layout:GetViewportWidgetGeometry() return 'viewport' end
            function slate:LocalToAbsolute(g,p)
                assert(g=='viewport')
                return {X=p.X*2+900,Y=p.Y*2+150}
            end
            frame(340,250,1,0)
            local done,n=frame(215,11,0,1)
            assert(done and n==3)
            function slate:IsUnderLocation() error('no FGeometry support') end
            portrait.mouseState='hovered'
            frame(340,250,1,0)
            ui.memberHits[2].hover=true
            done,n=frame(118,13,0,1)
            assert(done and n==2)
        """)

    def test_cached_geometry_can_return_false_without_throwing(self):
        self.vm.execute("""
            slate.IsUnderLocation=function() return false end
            portrait.pressed,portrait.armed=true,true
            for _,target in ipairs({2,4}) do
                frame(340,250,1,0)
                local hit=ui.memberHits[target]
                if target==4 then
                    hit=rect(0,0,0,0)
                    ui.visibleRows={[4]={latch=hit}}
                end
                hit.hover=true
                local done,n=frame(120,20,0,1)
                assert(done and n==target)
                hit.hover=false
            end
        """)

    def test_captured_viewport_can_stay_at_zero(self):
        self.vm.execute("""
            local pos={X=1240,Y=400}
            function layout:GetMousePositionOnPlatform() return pos end
            local function sample(on,prev)
                return M.tick(ui,on,function() return 0,0 end,function() return slate,layout end,prev)
            end
            sample(1,0)
            pos.X,pos.Y=1120,170
            local done,n=sample(0,1)
            assert(done and n==3)
        """)

    def test_only_desktop_pointer_available(self):
        self.vm.execute("""
            local pos={X=1240,Y=400}
            function layout:GetMousePositionOnPlatform() return pos end
            local function step(on,prev)
                return M.tick(ui,on,function() end,function() return slate,layout end,prev)
            end
            step(1,0)
            assert(ui.memberDrag and ui.memberDrag.platform)
            pos.X,pos.Y=1020,170
            local moving,n,hint=step(1,1)
            assert(moving and n==2 and not hint)
            local done,slot,source=step(0,1)
            assert(done and slot==2 and source.member==4)
        """)

    def test_late_slate_release_after_cancel_does_not_replay_click(self):
        self.vm.execute("""
            local P=require('mouse_panel')
            local b={w=portrait.latch,enabled=true,onClick=function() error('unexpected click') end}
            local g={buttons={b},pointerLast=0}
            local function release(physical)
                return P.release(g,function(read) return read() end,0,nil,physical)
            end
            b.w.hover,b.w.pressed=true,true
            assert(not release(1) and b.pressed and b.armed)
            P.cancelPointer(g)
            g.waitForRelease=true
            assert(not release(0) and g.waitForRelease)
            b.w.pressed=false
            assert(not release(0) and not g.waitForRelease)
            assert(not release(0))
            b.w.pressed=true
            assert(not release(1))
            b.w.pressed=false
            assert(release(0)==b.onClick)
        """)

    def test_optional_adapter_with_slate_capture(self):
        self.vm.execute("""
            portrait.pressed,portrait.armed,portrait.latch.capture=true,true,true
            frame(340,250)
            portrait.pressed=false
            local moving,n=frame(112,12)
            assert(moving and n==2 and ui.memberDrag)
            portrait.latch.capture=false
            local done,slot=frame(112,12)
            assert(done and slot==2 and not ui.memberDrag)
        """)
