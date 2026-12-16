local actions = require("mating_actions")
local M = {}

local screens = {
    {"parents_and_child","_select_parent_and_child","SelectParentAndChild","W_MonsterMating_SelectParentAndChild_C"},
    {"search_first_parent","_search_parent_one_select","SearchMating_ParentOneSelect","W_SearchMating_ParentOneSelect_C"},
    {"search_conditions","_search_condition","SearchMating_Setting","W_SearchMating_Setting_C"},
    {"search_child","_search_select_child","SearchMating_ChildSelect","W_SearchMating_ChildSelect_C"},
    {"search_parents","_search_select_parents","SearchMating_ParentSelect","W_SearchMating_ParentSelect_C"},
    {"search_pair_info","_search_parents_information","SearchMating_ParentInformation","W_SearchMating_ParentInformation_C"},
    {"search_dialog","_search_dialog","SearchMating_SearchDialog","W_SearchMating_SearchDialog_C"},
    {"skills","_select_skill","SelectSkill","W_MonsterMating_SelectSkill_C","_select_skill_widget"},
    {"final_confirm","_final_confirm","FinalConfirm","W_MonsterMating_FinalConfirm_C"},
    {"resident_info","_resident_info","ResidentInfo","W_MonsterMating_ResidentInfo_C"},
}
local screenByName,classes = {},{}
for _,s in ipairs(screens) do
    screenByName[s[4]] = s
    screenByName["UIMonsterMating_" .. s[3] .. "Widget"] = s
end

local last, lastReport
local function try(fn,...)
    local ok,value = pcall(fn,...)
    if ok then return value end
end
local function valid(o) return o ~= nil and try(function() return o:IsValid() end) == true end
local function address(o) return valid(o) and try(function() return o:GetAddress() end) or nil end
local function same(a,b)
    local x,y = address(a),address(b)
    return x ~= nil and x == y
end
local function object(path)
    if not valid(classes[path]) then classes[path] = try(StaticFindObject,path) end
    return classes[path]
end
local function actual(o)
    return valid(o) and try(function() return o:HasAnyFlags(0x30) end) ~= true
end
local function empty()
    return {stage="outside",visibleStages={},unconfirmedStages={},details={}}
end
local function className(o)
    return try(function()
        local name = o:GetClass():GetFName()
        return type(name) == "string" and name or name:ToString()
    end) or try(function()
        local name = o:GetClass():GetName()
        return type(name) == "string" and name or name:ToString()
    end)
end
local function scope(pc)
    local world = try(function() return pc:GetWorld() end)
    local gs = object("/Script/Engine.Default__GameplayStatics")
    local instance=valid(gs) and try(function() return gs:GetGameInstance(pc) end)
    return {pc=pc,world=world,gs=gs,
        player=try(function() return pc.Player end),
        instance=valid(instance) and instance or nil}
end
local function current(localScope)
    local pc=localScope.pc
    if not valid(pc) or not same(localScope.world,try(function() return pc:GetWorld() end)) then
        return false
    end
    return not localScope.instance or (valid(localScope.gs) and
        same(localScope.instance,try(function() return localScope.gs:GetGameInstance(pc) end)))
end
local function belongs(widget,localScope,worldQuery)
    local owner = try(function() return widget:GetOwningPlayer() end)
    if valid(owner) then return same(owner,localScope.pc) end
    local player = try(function() return widget:GetOwningLocalPlayer() end)
    if valid(player) and valid(localScope.player) then return same(player,localScope.player) end
    if worldQuery then return true end
    if same(try(function() return widget:GetWorld() end),localScope.world) then return true end
    if valid(localScope.instance) then
        return same(try(function() return localScope.gs:GetGameInstance(widget) end),localScope.instance)
    end
    return false
end
local function rootWidget(root,screen)
    return try(function()
        local owner = root[screen[2]]
        if not valid(owner) then return end
        local ref = owner[screen[5] or "_widget"]
        return ref and ref.obj
    end)
end
local function addObserved(out, seen, s, widget, localScope, worldQuery, visibilityOnly)
    if not actual(widget) then return end
    local ptr = address(widget)
    if not ptr or seen[ptr] then return end
    local ok,status,details = pcall(actions.observeWidget,not visibilityOnly and s[1] or nil,widget)
    if not ok or status == "unconfirmed" then
        out.unconfirmedStages[#out.unconfirmedStages+1] = s[1]
    elseif status == "viewport" and belongs(widget,localScope,worldQuery) then
        seen[ptr] = true
        out.visibleStages[#out.visibleStages+1] = s[1]
        out.details[s[1]] = details
    end
end
local function observe(meta,visibilityOnly)
    local out,seen = empty(),{}
    if not current(meta.scope) then return out end
    if meta.root then
        if not actual(meta.root) then return out end
        if meta.level and (not actual(meta.level) or
            not same(try(function() return meta.level._monster_mating end),meta.root)) then return out end
        for _,s in ipairs(screens) do
            local w = rootWidget(meta.root,s)
            local proof = meta.localWidgets and meta.localWidgets[address(w)]
            addObserved(out,seen,s,w,meta.scope,proof and same(w,proof),visibilityOnly)
        end
    else
        for _,item in ipairs(meta.widgets) do
            addObserved(out,seen,item.screen,item.widget,meta.scope,item.localQuery,visibilityOnly)
        end
    end
    -- The small resident information panel can persist behind the active page.
    if #out.visibleStages > 1 then
        for i=#out.visibleStages,1,-1 do
            if out.visibleStages[i] == "resident_info" then table.remove(out.visibleStages,i) end
        end
    end
    if #out.visibleStages == 1 then out.stage=out.visibleStages[1]
    elseif #out.visibleStages > 1 then out.stage="overlap"
    elseif #out.unconfirmedStages > 0 then out.stage="unconfirmed"
    else out.stage="no_screen" end
    return out
end
local function list(name) return try(FindAllOf,name) or {} end
-- UE4SS can return RemoteUnrealParams backed by the out-array. Unwrap
-- every entry before making another UFunction call. Never cache a param.
local function widgetResults(pc,topOnly)
    local lib=object("/Script/UMG.Default__WidgetBlueprintLibrary")
    local cls=object("/Script/UMG.UserWidget")
    local out,widgets={},{}
    if not valid(lib) or not valid(cls) then return widgets end
    if not pcall(function() lib:GetAllWidgetsOfClass(pc,out,cls,topOnly) end) then return widgets end
    for _,ref in ipairs(out) do
        local w=try(function()
            if ref.get then return ref:get() end
            if ref.IsValid then return ref end
        end)
        if w then widgets[#widgets+1]=w end
    end
    return widgets
end
local function whichScreen(widget)
    local name = className(widget)
    local s = screenByName[name]
    if s then return s end
    if name and not name:lower():find("mating",1,true) then return nil end
    for _,candidate in ipairs(screens) do
        local path = "/Script/Blossom.UIMonsterMating_" .. candidate[3] .. "Widget"
        local cls = object(path)
        if valid(cls) and try(function() return widget:IsA(cls) end) then return candidate end
    end
end
local function proxy(meta)
    local scene = {_monster_mating=meta.root}
    function scene:IsValid()
        if not valid(meta.scope.pc) then return false end
        if meta.root then return actual(meta.root) end
        return #observe(meta).visibleStages > 0
    end
    return scene
end
local function report(counts,selected)
    return ("source=%s world=%s levels=%d roots=%d visibleRoots=%d localStageWidgets=%d directStageWidgets=%d viewport=%s"):format(
        selected or "none",counts.world,counts.levels,counts.roots,counts.visible,counts.widgets,counts.direct,
        table.concat(counts.top,","))
end

-- Discovery is performed on an explicit room lookup. Once attached, observe()
-- checks the existing root's own widgets without repeating a global search.
function M.resolve(pc,requireRoot,narrow,attached)
    if not valid(pc) then return nil,"no local controller" end
    local readOnly
    if last and (not attached or rawequal(attached,last.scene)) and same(last.scope.pc,pc) then
        local page=observe(last,narrow)
        if #page.visibleStages > 0 then
            if not requireRoot or last.root then return last.scene,lastReport,page end
            -- A native root may appear after a read-only preview. A failed
            -- controller probe must not invalidate a still-visible preview.
            readOnly=last
        end
    end
    -- A command for a live panel must not switch to a new room or controller.
    if attached then return end
    last = readOnly
    local here,hit = scope(pc),nil
    if not valid(here.world) then return end
    local roots,order = {},{}
    local counts = {levels=0,roots=0,visible=0,widgets=0,direct=0,top={},
        world=tostring(try(function() return here.world:GetFName():ToString() end) or "?")}
    local function addRoot(root,level)
        local ptr = address(root)
        if not ptr or not actual(root) then return end
        if not roots[ptr] then
            roots[ptr] = {scope=here,root=root}
            order[#order+1] = roots[ptr]
            counts.roots = counts.roots+1
        end
        if level then roots[ptr].level=level end
    end
    for _,level in ipairs(list("LevelMonsterMating")) do
        if actual(level) then
            counts.levels=counts.levels+1
            addRoot(try(function() return level._monster_mating end),level)
        end
    end
    for _,root in ipairs(list("UIMonsterMating")) do addRoot(root) end
    -- A stick press in the field cannot use a read-only widget. Avoid the
    -- much broader fallback search when no native synthesis root exists.
    if requireRoot and #order==0 then return end
    for _,meta in ipairs(order) do
        if #observe(meta,narrow).visibleStages > 0 then
            hit,counts.visible = meta,counts.visible+1
        end
    end
    if counts.visible == 1 then
        hit.source = hit.level and "level" or "root"
        hit.scene = hit.level or proxy(hit)
    else
        -- Hidden or ambiguous roots are not proof of a live parent page.
        -- A keyboard-only preview may also use a directly identified parent
        -- widget when the game has not exposed a native root.
        if narrow and (#order>0 or requireRoot) then return end
        local widgets,added = {},{}
        local function candidate(w, s, worldQuery)
            if not actual(w) then return end
            s = s or whichScreen(w)
            if worldQuery and not s and #counts.top < 8 and
                try(function() return w:IsInViewport() and w:IsVisible() and w:GetRenderOpacity() > 0.01 end) then
                counts.top[#counts.top+1] = className(w) or "?"
            end
            local ptr = address(w)
            if not s or not ptr or added[ptr] then return end
            if worldQuery then counts.widgets=counts.widgets+1 else counts.direct=counts.direct+1 end
            if belongs(w,here,worldQuery) and try(actions.observeWidget,nil,w) == "viewport" then
                added[ptr],widgets[#widgets+1] = true,{screen=s,widget=w,localQuery=worldQuery}
            end
        end
        if not narrow then
            for _,w in ipairs(widgetResults(pc,false)) do candidate(w,nil,true) end
        end
        if #widgets == 0 then
            for i,s in ipairs(screens) do
                for _,w in ipairs(list(s[4])) do candidate(w,s,false) end
                for _,w in ipairs(list("UIMonsterMating_" .. s[3] .. "Widget")) do candidate(w,s,false) end
                -- Check for an overlapping synthesis dialog only if there is
                -- a visible, owned parent widget in the first place.
                if narrow and i==1 and #widgets~=1 then return end
            end
        end
        hit = nil
        if #widgets > 0 then
            -- The global controller and viewport may have distinct streamed
            -- Worlds. Link the actual widget object back to exactly one owner.
            local linked = {}
            for _,meta in ipairs(order) do
                local proofs = {}
                for _,item in ipairs(widgets) do
                    if item.localQuery and same(item.widget,rootWidget(meta.root,item.screen)) then
                        proofs[address(item.widget)] = item.widget
                    end
                end
                if next(proofs) then
                    meta.localWidgets = proofs
                    linked[#linked+1] = meta
                end
            end
            if #linked == 1 then
                hit = linked[1]
                hit.source = hit.level and "level-via-widget" or "root-via-widget"
                hit.scene = hit.level or proxy(hit)
            else
                hit = {scope=here,widgets=widgets,source="visible-widget"}
                hit.scene = proxy(hit)
            end
        end
    end
    if requireRoot and (not hit or not hit.root) then return end
    last,lastReport = hit,report(counts,hit and hit.source)
    return hit and hit.scene,lastReport
end

function M.observe(scene,visibilityOnly)
    if not last or not rawequal(scene,last.scene) then return empty() end
    return observe(last,visibilityOnly)
end
-- Cheap foreground proof for the cooperative search loop. Stop as soon
-- as one owned synthesis widget is visible and skip all list/detail reads.
-- nil means the original room is gone, false means a possible transition.
function M.searchVisible(scene)
    local meta=last
    if not meta or not rawequal(scene,meta.scene) or not current(meta.scope) then return nil end
    local function visible(w,proof)
        if not actual(w) then return false end
        local status=try(actions.observeWidget,nil,w)
        return status=="viewport" and belongs(w,meta.scope,proof)
    end
    if meta.root then
        if not actual(meta.root) or (meta.level and (not actual(meta.level)
            or not same(try(function() return meta.level._monster_mating end),meta.root))) then return nil end
        for _,s in ipairs(screens) do
            if s[1]~="resident_info" then
                local w=rootWidget(meta.root,s)
                local proof=meta.localWidgets and meta.localWidgets[address(w)]
                if visible(w,proof and same(w,proof)) then return true end
            end
        end
    else
        for _,item in ipairs(meta.widgets) do
            if item.screen[1]~="resident_info" and visible(item.widget,item.localQuery) then return true end
        end
    end
    return false
end
function M.resolveOpen(pc,requireRoot,narrow,attached)
    local scene,_,cached=M.resolve(pc,requireRoot,narrow,attached)
    if not scene then return end
    local page=cached or M.observe(scene,narrow)
    if #page.visibleStages==1 and page.stage~="resident_info" then
        return scene,page
    end
    -- A transition with overlapping mating widgets isn't a field shortcut.
    if #page.visibleStages>0 then return nil,nil,true end
end
function M.stageForRoot(root)
    if not last or not last.root or not same(last.root,root) then return nil end
    return observe(last).stage
end
function M.canAct(scene,page)
    if not last or not rawequal(scene,last.scene) or not last.root then return false end
    local stage = (page or observe(last)).stage
    return stage ~= "outside" and stage ~= "no_screen" and stage ~= "unconfirmed"
        and stage ~= "overlap" and stage ~= "resident_info"
end
function M.planningKey(pc,session)
    local live=scope(pc)
    local instance=address(live.instance)
    if session and instance and instance~=0 and current(live) then
        return table.concat({"instance",instance,session},":")
    end
end

function M.identity(scene,includeParentPage,planningSession)
    if not last or not rawequal(scene,last.scene) then return nil end
    if includeParentPage then
        if not same(last.scope.world,try(function() return last.scope.pc:GetWorld() end)) then return nil end
        local pc,world,root=address(last.scope.pc),address(last.scope.world),address(last.root)
        local page=root and address(rootWidget(last.root,screens[1]))
        if not pc or not world or not page then return nil end
        -- The menu rebuilds root and page when returning from the field.
        -- Only the value cache can span that change. Require a live menu
        -- and native save generation. Navigation, held input and execution
        -- still use the exact page or root identity on every call.
        if planningSession then
            if not current(last.scope) then return nil end
            local instance=address(last.scope.instance)
            -- The second key is only evidence for a *completed* value index
            -- at a map boundary. Never use it to authorise input or execution.
            local continuity=instance and instance~=0 and table.concat({"instance",instance,planningSession},":") or nil
            return table.concat({"plan",pc,world,instance or "-",planningSession},":"),continuity
        end
        return table.concat({pc,world,root,page},":")
    end
    if last.root then return "root:" .. tostring(address(last.root)) end
    return "widget:" .. tostring(address(last.widgets[1].widget))
end
function M.describe(scene)
    return lastReport or "source=none"
end
function M.inputTargets(pc)
    if not last or not same(last.scope.pc,pc) then return end
    local stage=observe(last).stage
    if stage~="parents_and_child" then return end
    local level=last.level
    if not actual(level) and actual(last.root) then
        local owner=try(function() return last.root:GetOwner() end)
        if actual(owner) and className(owner)=="LevelMonsterMating" then level=owner end
    end
    if not actual(level) or not same(try(function() return level._monster_mating end),last.root) then level=nil end
    for _,s in ipairs(screens) do
        if stage==s[1] then
            if last.root then return level,rootWidget(last.root,s),last.root end
            for _,item in ipairs(last.widgets or {}) do
                if item.screen==s then return nil,item.widget end
            end
        end
    end
end
-- Mod Hub owns a separate Lua VM. Its menu stays in the viewport while
-- closed, so neither the cursor nor the mere presence of a widget is proof.
-- Match the installed Hub's top-level window and first title, never the
-- page description, a toast or a nested copy of the words "Mod Hub".
local hubWindow
local titlePath={"SizeBox","Overlay","Border","VerticalBox","SizeBox","HorizontalBox","TextBlock"}
local function firstChild(node)
    if node.GetChildrenCount and node:GetChildrenCount()<1 then return end
    return node:GetChildAt(0)
end
local function hubTitle(w,pc)
    if not valid(w) or not w:IsInViewport() or not w:IsVisible() then return false end
    if className(w)~="UserWidget" then return false end
    local owner=w:GetOwningPlayer()
    if valid(owner) and not same(pc,owner) then return false end
    local tree=w.WidgetTree
    if not tree or (tree.IsValid and not valid(tree)) then return false end
    local node=tree.RootWidget
    if not valid(node) or className(node)~="CanvasPanel" then return false end
    node=firstChild(node)
    if valid(node) and className(node)=="ScaleBox" then node=firstChild(node) end
    for i,kind in ipairs(titlePath) do
        if not valid(node) or className(node)~=kind or not node:IsVisible() then return false end
        if i<#titlePath then node=firstChild(node) end
    end
    local value=node:GetText()
    local title=type(value)=="string" and value or value:ToString()
    return title:match("^Mod Hub%s")~=nil
end

function M.hubVisible(pc,discover)
    if not valid(pc) then return false end
    if valid(hubWindow) and try(function() return hubWindow:IsInViewport() and hubWindow:IsVisible() end)
        and try(hubTitle,hubWindow,pc) then return true end
    if not discover then return false end
    hubWindow=nil
    for _,w in ipairs(widgetResults(pc,true)) do
        if try(hubTitle,w,pc) then hubWindow=w; return true end
    end
    return false
end

function M.reset()
    hubWindow=nil
    last,lastReport = nil,nil
end
return M
