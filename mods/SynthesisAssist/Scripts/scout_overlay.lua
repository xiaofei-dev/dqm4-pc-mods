-- Passive field HUD. The scan owns all counts, registration and locations.
local U=require("mh.ui")
local tr=require("synth_locale").t
local panel=require("mouse_panel")
local portraits=require("monster_portraits")
local planner=require("field_planner")
local M={}
local active,bookmark
local WIDTH=316
local TOP,SPACE=.14,.54
local TITLE,NAME,PLACE,DETAIL=24,21,20,18
local GAP,INDENT,COUNT=5,8,34
local PORTRAIT,ICON_GAP=20,4
local HEADER,FOOTER=TITLE,PLACE+GAP
local MAXROW=GAP+2*NAME+4*PLACE+2*DETAIL
local GUIDE_LINES=4
local LIB="/Script/UMG.Default__WidgetBlueprintLibrary"
local CLASS="/Script/UMG.UserWidget"

local function line(s)
    if type(s)~="string" or not utf8.len(s) then return "" end
    return s:gsub("[%z\1-\31]+"," "):match("^%s*(.-)%s*$")
end

-- Estimate text in ems without touching Slate or querying a live font. Keep
-- the area, rank and family together where possible. The last line is never
-- truncated: the scale box can fit unusually long translations.
local function advance(c)
    if c>=0x300 and c<=0x36f then return 0 end
    if c==32 or c==0xb7 then return .33 end
    if c<0x300 then return c>=65 and c<=90 and .71 or .56 end
    return 1
end

local function measure(s,size)
    if s=="" then return 0 end
    local em=0
    for _,c in utf8.codes(s) do em=em+advance(c) end
    return math.ceil(em*size*1.34)+6
end

local function wrap(s,width,size,limit)
    local out={}
    local room=width/(size*1.34)
    while s~="" do
        local used,word,division,cut=0
        if #out<limit-1 then
            for i,c in utf8.codes(s) do
                if c==0xb7 and used>room*.42 and not division then division=i end
                if c==32 then word=i end
                used=used+advance(c)
                if used>room then
                    cut=division or word or i
                    break
                end
            end
        end
        if not cut then out[#out+1]=s;break end
        out[#out+1]=line(s:sub(1,cut-1))
        s=line(s:sub(cut):gsub("^·%s*",""))
    end
    return out
end

-- Visit maze floors in descending rank before field areas, then train.
-- Use the tracker’s original area order even after the first catch there.
-- Within each group, retain the supplied row order.
local floors={X=1,S=2,A=3,B=4,C=5,D=6,E=7,F=8,G=9}
local function grouped(items)
    local groups,lookup={},{}
    for _,item in ipairs(items) do
        local count=math.tointeger(item.count)
        if count and count>0 and line(item.name)~="" then
            local task=planner.task(item,true)
            local name=line(task.name)
            local grade=line(item.grade)
            local mode=line(item.mode)
            local place=task.scout and (item.mole and grade~="" and
                tr("鼹鼠迷宫 · %s 级","Mole Hole · Rank %s"):format(grade) or line(item.location)) or ""
            if place=="" and item.family then place=tr("按系别捕获","Scout by family") end
            local order=mode=="talent" and 0 or task.category==2 and 12 or task.category==3 and 11
                or mode=="build" and (item.replacement and 10 or 13) or item.mole and floors[grade] or 10
            local key=order..":"..task.category..":"..place
            local g=lookup[key]
            if not g then
                local heading=task.header..(place~="" and " · "..place or "")
                g={labels=wrap(heading,WIDTH-4,11,4),familyWidth=0,
                    order=order,area=math.tointeger(item.groupOrder) or #groups+1,first=#groups+1}
                lookup[key]=g
                groups[#groups+1]=g
            end
            local family=item.mole and mode~="training" and line(item.familyName) or ""
            local action,reason=line(task.action),line(task.reason)
            if action==place then action="" end
            local detail=action..(action~="" and reason~="" and " · " or "")..reason
            -- A family constraint is a placeholder, never a named species.
            local portrait=item.portraitKind or item.kind
            local kind=not item.family and type(portrait)=="string" and portrait~="None"
                and portrait:match("^[^%z]+$") or ""
            local extra=kind~="" and PORTRAIT+ICON_GAP-INDENT or 0
            g.familyWidth=math.min(116,math.max(g.familyWidth,measure(family,10)))
            -- The tracker assigns each task a stable number for this scan.
            local token=task.owned and "uid:"..item.uid or math.tointeger(item.order) or table.concat({key,mode,kind,name},"\1")
            -- An individual task needs space for both the current and target
            -- levels. Only group tasks need a separate quantity column.
            local single=count==1 and (mode=="build" or mode=="training" and item.uid)
            g[#g+1]={name=name,amount=(single or mode=="talent" and count==1) and "" or "× "..count,
                countWidth=single and 0 or COUNT,
                family=family,detail=detail,mode=mode,kind=kind,extra=extra,token=token,
                hints=task.notes,notesLimit=item.replacement and GUIDE_LINES or 2}
        end
    end
    table.sort(groups,function(a,b)
        if a.order~=b.order then return a.order<b.order end
        if a.area~=b.area then return a.area<b.area end
        return a.first<b.first
    end)
    return groups
end

-- Keep the tasks the player paged to when an earlier floor shrinks. A
-- split floor can spill one row to the preceding page, so prefer the
-- largest overlap and retain the page number on ties. Do not adopt an
-- unrelated floor simply because it now fits beside the selected one.
local function choosePage(pages)
    local request=active and active.request
    local index=math.min(request or bookmark and bookmark.page or 1,#pages)
    if bookmark and not request then
        local best=0
        for i,page in ipairs(pages) do
            local matches=0
            for _,row in ipairs(page) do
                if bookmark.tasks[row.token] then matches=matches+1 end
            end
            if matches>best or matches==best and i==bookmark.page then index,best=i,matches end
        end
        if best>0 then return index,{page=index,tasks=bookmark.tasks} end
    end
    local tasks={}
    for _,row in ipairs(pages[index]) do tasks[row.token]=true end
    return index,{page=index,tasks=tasks}
end

local function snapshot(model,capacity)
    local title,note,status=line(model.title),line(model.note),line(model.status)
    if title=="" then title=planner.title() end
    if status~="" then
        local messages=wrap(status,WIDTH-4,11,2)
        return {title=title,status=messages,pages=1,page=1,rows={height=HEADER+GAP+#messages*PLACE},
            key=table.concat({"status",title,status},"\2")}
    end
    local groups=grouped(model.items or {})
    if not groups[1] then return end
    local start=HEADER+(note~="" and FOOTER or 0)
    local pages={}
    local function nextPage()
        local p={height=start}
        pages[#pages+1]=p
        return p
    end
    local page=nextPage()
    local column,space=0,WIDTH-INDENT-4
    -- Decide what fits per monster. A long party warning must not move
    -- every other action on that floor below its quantity. Share a small
    -- shortfall between the name and action using their existing ScaleBoxes.
    for _,g in ipairs(groups) do
        for _,r in ipairs(g) do
            local name,detail=measure(r.name,12),measure(r.detail,10)
            local room=space-r.extra-g.familyWidth-r.countWidth
            local fit=math.min(1,room/(name+detail))
            r.compact=fit>=.85
            if r.compact then
                r.detailWidth=math.floor(detail*fit)
            elseif detail<=room*.4 then
                -- Wrap an unusually long name but keep a short action inline.
                r.detailWidth=detail
            else
                r.detailWidth=0
            end
            r.spare=room-name
            column=math.max(column,r.detailWidth)
        end
    end
    for _,g in ipairs(groups) do
        local heading=GAP+#g.labels*PLACE
        local total=heading
        local available=space-g.familyWidth
        for _,r in ipairs(g) do
            -- Align actions when space permits without changing line breaks.
            if r.detailWidth>0 then r.detailWidth=math.max(r.detailWidth,math.min(column,r.spare)) end
            r.names=r.compact and {r.name} or wrap(r.name,available-r.detailWidth-r.extra-r.countWidth,12,2)
            r.families=wrap(r.family,g.familyWidth-4,10,r.family:find(" ",1,true) and 2 or 1)
            r.notes=r.detailWidth==0 and wrap(r.detail,WIDTH-INDENT-4,10,r.notesLimit) or {}
            for _,hint in ipairs(r.hints) do
                for _,value in ipairs(wrap(line(hint),WIDTH-INDENT-4,10,2)) do
                    r.notes[#r.notes+1]=value
                end
            end
            r.mainHeight=NAME*math.max(#r.names,#r.families)
            r.height=r.mainHeight+#r.notes*DETAIL
            total=total+r.height
        end
        -- Move intact groups to the next page when necessary. Repeat the
        -- heading only when a group would not fit on a page of its own.
        if #page>0 and page.height+total>capacity and start+total<=capacity then page=nextPage() end
        for i,r in ipairs(g) do
            local first=i==1
            if #page>0 and page.height+r.height+(first and heading or 0)>capacity then
                page=nextPage()
                first=true
            end
            if first then r.labels=g.labels end
            r.familyWidth=g.familyWidth
            page[#page+1]=r
            page.height=page.height+r.height+(first and heading or 0)
        end
    end
    local index,mark=choosePage(pages)
    local key={title,note,index,#pages}
    for _,r in ipairs(pages[index]) do
        key[#key+1]=table.concat({r.labels and table.concat(r.labels,"\3") or "",r.name,r.family,r.amount,
            r.familyWidth,r.detailWidth,r.mode,r.detail,r.kind,table.concat(r.notes,"\3")},"\1")
    end
    return {title=title,note=note,page=index,pages=#pages,mark=mark,rows=pages[index],key=table.concat(key,"\2")}
end

local gold={R=1,G=.77,B=.31,A=1}
local white={R=1,G=1,B=1,A=1}
local sky={R=.60,G=.81,B=1,A=1}
local mint={R=.37,G=1,B=.78,A=1}
local dark={R=.002,G=.006,B=.015,A=1}
local actionColors={training={R=.48,G=.82,B=1,A=1},optional={R=.86,G=.74,B=1,A=1},required=gold}

-- Leave the field visible between glyphs. Either effect can work alone on
-- builds that do not expose both text styling APIs.
local function text(value,size,color,height,width,right)
    local t=U.text(value,size,"text").w
    t:SetColorAndOpacity({SpecifiedColor=color,ColorUseRule=0})
    pcall(function()
        local font=t.Font
        font.OutlineSettings.OutlineSize=1
        font.OutlineSettings.OutlineColor=dark
        t:SetFont(font)
    end)
    pcall(function()
        t:SetShadowColorAndOpacity(dark)
        t:SetShadowOffset({X=1,Y=1})
    end)
    local fit=U.construct("ScaleBox")
    fit:SetStretch(2)
    pcall(function() fit:SetStretchDirection(1) end)
    fit:SetContent(t)
    pcall(function() t.Slot:SetHorizontalAlignment(right and 3 or 1) end)
    return U.sized(fit,width,height)
end

local function lines(values,size,color,width)
    local box=U.construct("VerticalBox")
    for _,value in ipairs(values) do box:AddChild(text(value,size,color,NAME,width)) end
    return box
end

local function draw(data,pending)
    local rows=data.rows
    -- Only look up visible species while constructing a changed page.
    -- The widget owns the brushes. No live texture is saved in active.
    local portrait=rows[1] and portraits.page(U,0)
    local byKind={}
    local stack=U.construct("VerticalBox")
    local top=U.construct("HorizontalBox")
    stack:AddChild(top)
    U.fill(top:AddChild(text(data.title,13,gold,TITLE)))
    if data.pages>1 then
        top:AddChild(text("PgUp / PgDn",10,sky,TITLE,88,true))
        top:AddChild(text(data.page.." / "..data.pages,11,white,TITLE,54,true))
    end
    for _,r in ipairs(rows) do
        if r.labels then
            for i,value in ipairs(r.labels) do
                U.pad(stack:AddChild(text(value,11,mint,PLACE)),0,i==1 and GAP or 0,0,0)
            end
        end
        local row=U.construct("HorizontalBox")
        local icon,defer
        if r.kind~="" then icon,defer=portrait(r.kind,PORTRAIT) end
        if defer then
            -- Use the final dimensions from the first paint. Keep only
            -- indices and addresses across callbacks, never a UE wrapper.
            icon=U.construct("SizeBox")
            icon:SetWidthOverride(PORTRAIT)
            icon:SetHeightOverride(PORTRAIT)
            icon:SetVisibility(U.HIT_TEST_INVISIBLE)
            local group=byKind[r.kind]
            if not group then
                group={kind=r.kind}
                pending[#pending+1]=group
                byKind[r.kind]=group
            end
            group[#group+1]={row=stack:GetChildrenCount(),id=icon:GetAddress()}
        end
        -- Match the space reserved when wrapping this name, even if its
        -- texture is still unavailable when the next page is painted.
        U.pad(stack:AddChild(row),icon and 0 or INDENT+r.extra,r.labels and #r.labels==0 and GAP or 0,0,0)
        if icon then U.pad(row:AddChild(icon),0,0,ICON_GAP,r.mainHeight-PORTRAIT) end
        U.fill(U.pad(row:AddChild(lines(r.names,12,white)),0,0,4,0))
        if r.familyWidth>0 then row:AddChild(U.sized(lines(r.families,10,sky),r.familyWidth,r.mainHeight)) end
        local tone=actionColors[r.mode] or sky
        if r.detailWidth>0 then row:AddChild(text(r.detail,10,tone,NAME,r.detailWidth)) end
        if r.countWidth>0 then U.pad(row:AddChild(text(r.amount,12,white,NAME,r.countWidth,true)),0,0,0,r.mainHeight-NAME) end
        for _,v in ipairs(r.notes) do U.pad(stack:AddChild(text(v,10,tone,DETAIL)),INDENT,0,0,0) end
    end
    if data.status then
        for i,value in ipairs(data.status) do
            U.pad(stack:AddChild(text(value,11,white,PLACE)),0,i==1 and GAP or 0,0,0)
        end
    elseif data.note~="" then U.pad(stack:AddChild(text(data.note,10,sky,PLACE)),0,GAP,0,0) end
    local fit=U.construct("ScaleBox")
    fit:SetStretch(2)
    fit:SetContent(U.sized(stack,WIDTH,rows.height))
    return fit
end

-- Never keep a controller, widget or out-array reference across map loads.
-- Resolve only our own top-level widget on the live viewport, including
-- when the engine has dismissed it without a change to the shopping list.
local function live(context)
    if not active then return end
    local out,widgets={},{}
    U.obj(LIB):GetAllWidgetsOfClass(context,out,U.obj(CLASS),true)
    for _,ref in ipairs(out) do
        if ref.get then widgets[#widgets+1]=ref:get()
        else widgets[#widgets+1]=ref end
    end
    for _,w in ipairs(widgets) do
        if U.valid(w) and w:GetAddress()==active.id and w:GetFullName()==active.name
            and w:IsInViewport() then
            local tree=w.WidgetTree
            local root=U.valid(tree) and tree.RootWidget
            if U.valid(root) and root:GetAddress()==active.root then return w end
        end
    end
end

local function close(pc)
    if not active then return end
    active.pending=nil
    if not U.valid(pc) then
        local helpers=require("UEHelpers")
        pc=helpers.GetGameViewportClient and helpers.GetGameViewportClient()
        if not U.valid(pc) then pc=helpers.GetPlayerController() end
    end
    if U.valid(pc) then
        local w=live(pc)
        if w then w:RemoveFromParent() end
        active=nil
    end
end

local function show(pc,model,position)
    if not model then return close(pc) end
    if not U.valid(pc) then return close() end
    local world=pc:GetWorld()
    if not U.valid(world) then return close(pc) end
    local layout=U.obj("/Script/UMG.Default__WidgetLayoutLibrary")
    local size=layout:GetViewportSize(pc)
    local vw,vh=size.X,size.Y
    local dpi=layout:GetViewportScale(pc)
    if vw<100 or vh<100 or dpi<=0 then return close(pc) end
    -- Keep the bottom of the field clear for the map and item/save HUD.
    -- A short last page uses the same top edge and type size as a full page.
    local anchor=position=="left" and 0 or 1
    local minimum=HEADER+FOOTER+MAXROW
    for _,item in ipairs(model.items or {}) do
        if item.replacement then minimum=minimum+(GUIDE_LINES-2)*DETAIL; break end
    end
    local unit=math.min(panel.slotSize(WIDTH,minimum,vw,vh,dpi)/WIDTH,vw*.31/(dpi*WIDTH),vh*SPACE/(dpi*minimum))
    local capacity=math.floor(vh*SPACE/(dpi*unit))
    local data=snapshot(model,capacity)
    if not data then return close(pc) end
    local old=live(pc)
    if old and active.anchor==anchor and active.world==world:GetAddress() and active.owner==pc:GetAddress()
        and active.key==data.key and active.vw==vw and active.vh==vh and active.dpi==dpi then
        active.request=nil
        bookmark=data.mark or bookmark
        return
    end
    local w=U.obj(LIB):Create(pc,U.obj(CLASS),pc)
    assert(U.valid(w),"Cannot create scouting HUD")
    local tree=w.WidgetTree
    if not U.valid(tree) then
        tree=StaticConstructObject(U.obj("/Script/UMG.WidgetTree"),w)
        w.WidgetTree=tree
    end
    local saved=U.tree
    U.tree=tree
    local ok,reason=pcall(function()
        local canvas=U.construct("CanvasPanel")
        tree.RootWidget=canvas
        canvas:SetVisibility(U.HIT_TEST_INVISIBLE)
        local pending={delay=3}
        local slot=canvas:AddChildToCanvas(draw(data,pending))
        slot:SetAnchors({Minimum={X=anchor,Y=0},Maximum={X=anchor,Y=0}})
        slot:SetAlignment({X=anchor,Y=0})
        slot:SetPosition({X=(anchor==0 and 18 or -18)*unit,Y=vh*TOP/dpi})
        slot:SetSize({X=WIDTH*unit,Y=data.rows.height*unit})
        local stamp={owner=pc:GetAddress(),world=world:GetAddress(),key=data.key,anchor=anchor,
            vw=vw,vh=vh,dpi=dpi,page=data.page,pages=data.pages,id=w:GetAddress(),name=w:GetFullName(),root=canvas:GetAddress()}
        if pending[1] then stamp.pending=pending end
        pcall(function() w:SetIsFocusable(false) end)
        w:SetVisibility(U.HIT_TEST_INVISIBLE)
        w:AddToViewport(5000)
        w:SetVisibility(U.HIT_TEST_INVISIBLE)
        if old then old:RemoveFromParent() end
        active=stamp
        bookmark=data.mark or bookmark
    end)
    U.tree=saved
    if not ok then
        pcall(function() w:RemoveFromParent() end)
        error(reason)
    end
end

-- The page owns its brushes. Resolve the current canvas and the exact slot
-- again before filling it. A map transition can destroy the entire tree.
local function fill(page,pending)
    local pc=require("UEHelpers").GetPlayerController()
    if not U.valid(pc) or pc:GetAddress()~=page.owner then return end
    local world=pc:GetWorld()
    if not U.valid(world) or world:GetAddress()~=page.world then return end
    local w=live(pc)
    if not w or (w.IsVisible and not w:IsVisible()) then return end
    local tree=w.WidgetTree
    -- CanvasPanel > ScaleBox > SizeBox > VerticalBox, as constructed above.
    local stack=tree.RootWidget:GetChildAt(0):GetChildAt(0):GetChildAt(0)
    local group=pending[1]
    local portrait=portraits.page(U,1)
    U.tree=tree
    for _,target in ipairs(group) do
        local slot=stack:GetChildAt(target.row):GetChildAt(0)
        if not U.valid(slot) or slot:GetAddress()~=target.id then return end
        local icon,defer=portrait(group.kind,PORTRAIT)
        if defer then
            -- Either lookup table may have been cold too. Bound retries
            -- if the engine repeatedly evicts a table during travel.
            group.tries=(group.tries or 0)+1
            if group.tries<=2 then return pending end
            break
        end
        if icon then slot:SetContent(icon) end
    end
    table.remove(pending,1)
    if pending[1] then return pending end
end

-- Called by the existing field heartbeat. No work on warm or hidden pages.
-- Separate cold requests by several callbacks so they cannot load in a burst.
function M.tick()
    local page=active
    local pending=page and page.pending
    if not pending or page.request then return end
    if pending.delay>0 then pending.delay=pending.delay-1;return end
    pending.delay=3
    local saved=U.tree
    local ok,left=pcall(fill,page,pending)
    U.tree=saved
    page.pending=ok and left or nil
end

-- Input only changes the requested page. The tracker supplies fresh data
-- and the current viewport before a pending page can be mounted.
function M.page(delta)
    delta=math.tointeger(delta)
    if not active or not delta or delta==0 then return false end
    local from=active.request or active.page
    local to=math.max(1,math.min(active.pages,from+math.max(-active.pages,math.min(active.pages,delta))))
    if from==to then return false end
    active.request=to
    return true
end

-- Closing for the Hub or a map transition is temporary. Only a new scan
-- or a reset should discard the plain task IDs kept across those hides.
function M.forget()
    bookmark=nil
    if active then active.request,active.pending=nil,nil end
end

function M.show(pc,model,position) return pcall(show,pc,model,position) end
function M.close(pc) return pcall(close,pc) end
return M
