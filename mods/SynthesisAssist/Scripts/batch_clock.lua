-- Own only the secondary clock of one local world. Do not keep any
-- UObject wrappers over a level transition or stack another speed mod.
local M={}
local RATE=5
local owned

local function address(obj)
    if obj and obj:IsValid() then
        local id=obj:GetAddress()
        if math.type(id)=="integer" and id>0 then return id end
    end
end

local function offline(world)
    local net=world.NetDriver
    return not net or not net:IsValid()
end

local function current(pc,worldId)
    if not address(pc) then return end
    local world=pc:GetWorld()
    if address(world)~=worldId then return end
    local level=world.PersistentLevel
    if not address(level) then return end
    local settings=level.WorldSettings
    if address(settings) then return settings,world end
end

local function restore(s,settings)
    if not settings or address(settings)~=s.id or settings:GetFullName()~=s.name then return false end
    if settings.DemoPlayTimeDilation~=RATE then return true end
    settings.DemoPlayTimeDilation=s.previous
    return settings.DemoPlayTimeDilation==s.previous
end

function M.reset(pc)
    local s=owned
    if not s then return true end
    s.releasing=true
    local ok,done=pcall(function() return restore(s,current(pc,s.world)) end)
    if not ok or not done then
        -- The old world can still be alive after the controller moves.
        ok,done=pcall(function() return restore(s,StaticFindObject(s.path)) end)
    end
    if ok and done then owned=nil; return true end
    -- A transient lookup/write failure must not latch fast mode. Retry
    -- during cleanup, bounded so a destroyed world is never polled forever.
    s.retries=s.retries+1
    if s.retries>=8 then
        owned=nil
        print("[SynthesisAssist] batch clock: original settings no longer verifiable\n")
    end
    return false
end

local function start(pc,worldId)
    local settings,world=current(pc,worldId)
    if not settings then return false,"missing settings" end
    if not offline(world) then return false,"network session" end
    if settings.TimeDilation~=1 or settings.DemoPlayTimeDilation~=1 then return false,"non-default clock" end
    local name=settings:GetFullName()
    local path=name:match("^%S+ (/.+)$")
    if not path or path:find("Default__",1,true) then return false,"unknown settings path" end
    owned={id=address(settings),name=name,path=path,world=worldId,owner=address(pc),
        previous=settings.DemoPlayTimeDilation,retries=0}
    settings.DemoPlayTimeDilation=RATE
    return settings.DemoPlayTimeDilation==RATE,"clock readback"
end

function M.begin(pc,worldId)
    if owned then return false,"pending release" end
    local ok,changed,reason=pcall(start,pc,worldId)
    if ok and changed then return true end
    M.reset(pc)
    return false,ok and reason or "settings unavailable"
end

local function matches(s,pc,worldId)
    if worldId~=s.world or address(pc)~=s.owner then return false end
    local settings,world=current(pc,worldId)
    return settings and address(settings)==s.id and offline(world)
        and settings.TimeDilation==1 and settings.DemoPlayTimeDilation==RATE
end

function M.active()
    return owned~=nil and not owned.releasing
end

function M.tick(pc,worldId)
    if not owned then return false end
    if not owned.releasing and worldId then
        local ok,same=pcall(matches,owned,pc,worldId)
        if ok and same then return true end
    end
    M.reset(pc)
    return false
end

return M
