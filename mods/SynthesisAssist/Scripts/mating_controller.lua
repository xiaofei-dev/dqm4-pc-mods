local tr = require("synth_locale").t
local feedback = require("native_feedback")
local room = require("room_view")
local roster = require("roster")
local M = {snapshot=roster.snapshot,previewSkills=roster.skills}
local bindings = {}
local expected = {parents="parents_and_child",allocate="parents_and_child",skills="skills",confirm="final_confirm"}
local stages = {[0]="parents_and_child",[1]="skills",[2]="final_confirm",[11]="post_birth"}

local function hex(value)
    return (value:gsub(".",function(c) return ("%02x"):format(c:byte()) end))
end
local function unhex(value)
    assert(#value>0 and #value%2==0 and not value:find("[^0-9a-f]"),"invalid skill or species key")
    return (value:gsub("..",function(v) return string.char(tonumber(v,16)) end))
end
local function isId(value)
    return type(value)=="string" and #value<=16 and value:match("^[0-9a-f]+$") and not value:match("^0+$")
end
local function key(value)
    return type(value)=="string" and #value>=1 and #value<=255 and not value:find("%z")
end
-- The workshop can improve one assigned body above the ordinary + filter.
-- Never widen the partner's cap. Re-derive the exception for each request
-- from the bound slot, including the birth receipt, not from the UI row.
local function buildException(row,p,seen,limit)
    local uid=p.buildAnchor
    if not uid then return "" end
    local safety=require("parent_policy")
    local slot=row.buildSlot
    local body=p.buildBodies and p.buildBodies[slot]
    local crossing=row.bridge or p.builds and p.builds[slot] and p.builds[slot].bridgeKind
    if not (isId(uid) and (uid==row.a or uid==row.b) and math.type(slot)=="integer" and slot>=1 and slot<=4
        and p.buildMaxPlus and p.buildAnchors and p.buildAnchors[uid]==slot
        and body and body.id==uid
        and safety.isBuild(p,row) and safety.eligible(body,p)) then return end
    if row.seedStep~=nil then
        -- Normal route steps are intermediate by definition. Validate the
        -- same branch, individuals and measured stats as the batch review.
        local mate=p.seedMate
        if not mate or crossing or row.intermediate~=true or row.buildFinal~=false then return end
        local a,b=body,mate
        if uid==row.b then a,b=b,a end
        if not row.seedStats or require("build_seed_step").measure(a,b)~=row.seedStats
            or not safety.validBuildGain(p,row,a,b) then return end
        if body.kind~=row.species and body.plus>limit then return end
    elseif crossing then
        local pin=safety.bridgePin(p,row)
        -- The native enhancement exception requires a retained body.
        -- A species change always uses the ordinary numeric limits.
        if not pin or pin.body~=uid or row.reworkParent~=uid or body.plus>limit then return end
    elseif body.kind~=row.species or row.buildFinal~=true then return end
    for _,id in ipairs(p.builds[slot].skills) do
        if not row.buildRequired[id] or not seen[id] then return end
    end
    if body.plus<=limit then return "" end
    if body.plus<=100 then return ("!%d:%s:%d/"):format(slot,uid,body.plus) end
end
local function plan(row)
    if type(row)~="table" or not isId(row.a) or not isId(row.b) or row.a==row.b or not key(row.species) or
        type(row.skills)~="table" or type(row.skillPoints)~="table" or #row.skills<1 or #row.skills>3 or
        #row.skills~=#row.skillPoints then return nil,tr("配对或技能点数预览已过期", "The pairing or skill point preview is out of date.") end
    local parts,seen={row.a,row.b,hex(row.species)},{}
    for i,id in ipairs(row.skills) do
        local points=row.skillPoints[i]
        if not key(id) or seen[id] or math.type(points)~="integer" or points<0 or points>999 then
            return nil,tr("继承技能或点数无效", "Invalid inherited talents or points.")
        end
        seen[id]=true
        parts[#parts+1]=hex(id)..":"..points
    end
    local p=row.policy
    local prefix=""
    local approved=""
    local limit=p and require("parent_policy").effectiveMax(p)
    local extension=""
    if p and p.buildAnchor then
        extension=buildException(row,p,seen,limit)
        if not extension then return nil,tr("配对或亲本状态已变化", "A pairing or parent has changed.") end
    end
    if row.approvedFavoriteA or row.approvedFavoriteB then
        -- Keep the native favorite mask exact. Authorize just the reviewed
        -- rebuild anchor without changing the user's protection settings.
        if p and p.protectFavorite and row.reworkParent and p.buildAnchor==row.reworkParent
            and (row.buildFinal or row.bridge) and p.builds and p.builds[row.buildSlot] and p.builds[row.buildSlot].rework
            and ((row.approvedFavoriteA==row.reworkParent and not row.approvedFavoriteB)
                or (row.approvedFavoriteB==row.reworkParent and not row.approvedFavoriteA)) then
            p=setmetatable({protectFavorite=false},{__index=p})
        end
        if not p or p.protectFavorite~=false or (row.approvedFavoriteA and row.approvedFavoriteA~=row.a)
            or (row.approvedFavoriteB and row.approvedFavoriteB~=row.b) then
            return nil,tr("配对或亲本状态已变化", "A pairing or parent has changed.")
        end
        approved=(row.approvedFavoriteA and "1" or "0")..(row.approvedFavoriteB and "1" or "0")
    end
    if p and (extension~="" or p.maxPlus~=0 or not p.protectTeam or not p.protectFavorite or not p.onlyTwoSkills) then
        prefix=("@%d:%d%d%d%s/"):format(limit,p.protectTeam and 1 or 0,p.protectFavorite and 1 or 0,p.onlyTwoSkills and 1 or 0,approved)
    end
    return prefix..extension..table.concat(parts,",")
end
-- The native controller returns these status messages with its language-neutral wire data.
local nativeMessages = {
    ["等待配种界面就绪"]="Waiting for the synthesis screen.",
    ["等待最终确认页完成切换"]="Waiting for the final confirmation screen to finish opening.",
    ["当前画面与本地普通配种的最终确认页不符"]="The current screen is not the final confirmation for local synthesis.",
    ["无法读取配种按钮状态"]="Could not read the synthesis button state.",
    ["无法读取最终确认页的切换状态"]="Could not read the transition state of the final confirmation screen.",
    ["等待游戏结束最终确认页的过渡动画或弹窗"]="Waiting for the final confirmation animation or dialog to finish.",
    ["合成演出跳过结果未知，后续配对已停止"]="Could not verify that the synthesis animation was skipped. The remaining pairs have been stopped.",
    ["未能核对游戏的跳过结果，后续配对已停止"]="Could not verify the game's skip result. The remaining pairs have been stopped.",
    ["游戏已接受本对合成演出的跳过请求"]="The game accepted the request to skip this pair's synthesis animation.",
}

local function nativeMessage(message,fallback)
    local english = nativeMessages[message]
    if english then return tr(message,english) end
    if fallback then return feedback.report(message,fallback) end
    return message
end
local failure={current="room",parents="identity",allocate="points",skills="inherit",
    confirm="uncertain",post_birth="birth"}

local function invoke(name,argument)
    if not bindings[name] then
        local script=package.searchpath("mating_controller",package.path)
        if not script then return nil,tr("无法定位配种控制模块", "Could not locate the synthesis controller.") end
        local lib=name=="current" and "synthesis_selection.dll" or "synthesis_controller.dll"
        local loaded,err=package.loadlib(script:gsub("[^/\\]+$",lib),"mating_"..name)
        if not loaded then return nil,feedback.report(err,"load") end
        bindings[name]=loaded
    end
    local result,detail=bindings[name](argument)
    local reason
    if not result or result=="blocked" then reason=failure[name] or "native"
    elseif result=="wait" then reason="busy" end
    return result,nativeMessage(detail,reason)
end
local function call(name,root,request)
    local stage=room.stageForRoot(root)
    if not stage or stage=="outside" or stage=="no_screen" or stage=="overlap" or stage=="unconfirmed" or
        (expected[name] and stage~=expected[name]) then return nil,tr("当前配种画面尚未就绪", "The current synthesis screen is not ready.") end
    local full=root:GetFullName()
    if type(full)~="string" or #full==0 then return nil,tr("无法识别当前配种界面", "Unrecognized synthesis screen.") end
    return invoke(name,request and (full.."\n"..request) or full)
end
local function decode(wire)
    local phase,ready,body=wire:match("^CURRENT1\t(%d+)\t([01])\n(.*)$")
    assert(phase and (body=="" or body:sub(-1)=="\n"),tr("无效的配种界面快照", "Invalid synthesis screen snapshot."))
    phase=tonumber(phase)
    local result={phase=phase,screen=stages[phase] or "other",ready=ready=="1",selectedSkills={},skillPoints={}}
    for line in body:gmatch("([^\n]+)\n") do
        local tag,value=line:match("^([PCSW])\t(.+)$")
        if tag=="P" then
            assert(isId(value) and not result.parentB)
            if result.parentA then assert(result.parentA~=value);result.parentB=value else result.parentA=value end
        elseif tag=="C" then assert(not result.child);result.child=unhex(value)
        elseif tag=="S" then
            local id,points=value:match("^([0-9a-f]+)\t(%d+)$")
            assert(id and #result.selectedSkills<3)
            result.selectedSkills[#result.selectedSkills+1]=unhex(id)
            result.skillPoints[#result.skillPoints+1]=tonumber(points)
        elseif tag=="W" then
            assert(not result.ready and phase==2 and not result.waitReason)
            result.waitReason=nativeMessage(value,"busy")
        else error(tr("配种界面快照含未知记录", "Unknown entry in the synthesis screen snapshot.")) end
    end
    return result
end
function M.current(root)
    local raw,err=call("current",root)
    if not raw then return nil,err end
    local ok,state=pcall(decode,raw)
    if not ok then return nil,feedback.report(state,"room") end
    return state
end
local function action(name,root,row)
    local request,err=plan(row)
    if not request then return nil,err end
    return call(name,root,request)
end
function M.parents(root,row) return action("parents",root,row) end
function M.allocate(root,row)
    local request,err=plan(row)
    if not request then return nil,err,"not_sent" end
    local spend,why=roster.allocationWire(row.a,row.b,row.allocation)
    if not spend then return nil,why,"not_sent" end
    local status,detail=call("allocate",root,request.."\n"..spend)
    if status~="allocated" then return nil,detail or tr("游戏未确认本次加点", "The game did not confirm the point allocation.") end
    return true
end
function M.skills(root,row) return action("skills",root,row) end
function M.finalReady(root)
    local state,err=M.current(root)
    if not state then return nil,err end
    if state.phase==1 then return false,tr("等待游戏从技能页切换到最终确认页", "Waiting for the game to switch from talents to final confirmation.") end
    if state.phase~=2 then return nil,tr("普通配种的最终确认页已关闭", "The final synthesis confirmation screen has closed.") end
    return state.ready,state.waitReason
end
function M.confirm(root,row)
    local status,err=action("confirm",root,row)
    if status=="submitted" then return true,nil,nil end
    if status=="wait" then return false,err,nil,"wait" end
    local id=status and status:match("^submitted\t([0-9a-f]+)$")
    if isId(id) then return true,nil,id end
    return false,err or tr("游戏未确认本次配种结果", "The game did not confirm the synthesis result.")
end
function M.postBirth(_,row,childId,continueBatch)
    if type(continueBatch)~="boolean" or (childId~=nil and not isId(childId)) then return nil,tr("子代回执无效", "Invalid offspring receipt.") end
    local request,err=plan(row)
    if not request then return nil,err end
    -- The birth cinematic may already have closed the parent-selection screen.
    -- The native receipt restricts this call to the child of our latest submission.
    return invoke("post_birth",(continueBatch and "1," or "0,")..(childId or "0").."\n"..request)
end
return M
