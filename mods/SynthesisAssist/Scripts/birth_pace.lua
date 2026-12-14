-- The batch driver starts this window only after the native direction
-- accepts the skip for its verified newborn. Never advance a direction,
-- a dialog or a world clock here. Only the local fade actor is eligible.
local M={}
local RATE,WINDOW=3,3.5
local active

local function address(o)
    if o and o:IsValid() then
        local id=o:GetAddress()
        if math.type(id)=="integer" and id>0 then return id end
    end
end

local function localOwner(pc,world)
    local owner=address(pc)
    if not owner or not world then return end
    local current=pc:GetWorld()
    if address(current)~=world then return end
    local driver=current.NetDriver
    if driver and driver:IsValid() then return end
    return owner
end

local function identify(actor,world)
    local id=address(actor)
    if not id or actor:HasAnyFlags(0x30) or address(actor:GetWorld())~=world then return end
    local path=actor:GetFullName():match("^UIFadeActor (/.+)$")
    if path and not path:find("Default__",1,true) then return id,path end
end

local function resolve(s)
    local actor=StaticFindObject(s.path)
    local id,path=identify(actor,s.world)
    if s.id==id and s.path==path then return actor end
end

local function restore(s,actor)
    if actor.CustomTimeDilation==RATE then actor.CustomTimeDilation=s.base end
end

-- Keep only value identities across ticks. Re-resolve on cleanup, including
-- when a map change or an input error ended the batch before naming.
function M.reset()
    local s=active
    active=nil
    if not s then return end
    local ok,actor=pcall(resolve,s)
    if ok and actor and pcall(restore,s,actor) then return end
    -- A path lookup can fail during teardown. One bounded class lookup on
    -- exit may still recover the original actor. Never touch a replacement.
    local found,list=pcall(FindAllOf,"UIFadeActor")
    if found and type(list)=="table" then
        for _,item in ipairs(list) do
            local valid,id,path=pcall(identify,item,s.world)
            if valid and s.id==id and s.path==path then
                pcall(restore,s,item)
                return
            end
        end
    end
end

local function start(pc,world,now)
    local owner=localOwner(pc,world)
    if not owner then return end
    local s
    for _,actor in ipairs(FindAllOf("UIFadeActor") or {}) do
        local id,path=identify(actor,world)
        if id then
            if s then return end
            s={id=id,path=path,owner=owner,world=world,started=now}
        end
    end
    if not s then return end
    -- Establish a working restore path BEFORE changing the clock. Do not
    -- multiply another mod's rate or take over a paused actor.
    local actor=resolve(s)
    if not actor or actor.CustomTimeDilation~=1 then return end
    s.base=1
    active=s
    actor.CustomTimeDilation=RATE
    return actor.CustomTimeDilation==RATE
end

function M.begin(pc,world,now)
    if active then return M.tick(pc,world,now) end
    if type(now)~="number" or not (now>=0 and now<math.huge) then return false end
    local ok,changed=pcall(start,pc,world,now)
    if ok and changed then return true end
    M.reset()
    return false
end

function M.tick(pc,world,now)
    local s=active
    if not s then return false end
    if world==s.world and type(now)=="number" and now>=s.started and now-s.started<WINDOW then
        local ok,owner=pcall(localOwner,pc,world)
        if ok and owner==s.owner then return true end
    end
    M.reset()
    return false
end
return M
