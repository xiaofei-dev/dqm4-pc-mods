-- Resolve the same model keys as the game. Never infer a texture from a
-- nickname, the displayed rank, a translated name or a row number.
local M={}
local paths,logged=nil,{}
local root="/Game/DataTable/Parameter/Monster/"
local folder="/Game/2D/Texture/Icon/IconMonster/"
local function once(key,message)
    if logged[key] then return end
    logged[key]=true
    print("[SynthesisAssist] "..message.."\n")
end

local function field(v)
    if v==nil then return "" end
    if type(v)=="number" or type(v)=="string" then return tostring(v) end
    return v:ToString()
end
local function lookup(get,name)
    local file="DT_Monster"..name
    return get(root.."Monster"..name.."/"..file.."."..file)
end
local function visit(name,t,callback)
    if not t then return end
    t:ForEachRow(function(key,r)
        local ok,err=pcall(callback,r,key)
        if not ok then once("row-"..name,"Portrait "..name.." row ignored: "..tostring(err)) end
    end)
end
local function index(get)
    -- A field page may need to defer even the two lookup tables. Wait for
    -- both before enumerating rows so a partial index is never published.
    local model,wait=lookup(get,"Model")
    if wait then return end
    local kinds,pending=lookup(get,"Kind")
    if pending then return end
    local models,byRow,map={},{},{}
    visit("Model",model,function(r,k)
        local key=field(r.id)
        local a,b,name=tonumber(field(r.model_major_id)),tonumber(field(r.model_minor_id)),field(r.model_name)
        if a and b and a>=0 and b>=0 and name~="" and name~="None" and not name:find("[/%.\\]") then
            local file=("IconMons_M%03d_%02d_%s"):format(a,b,name)
            local path=folder..file.."."..file
            if key~="" and key~="None" then models[key]=path end
            local row=field(k)
            if row~="" and row~="None" then byRow[row]=path end
        end
    end)
    local count=0
    visit("Kind",kinds,function(r)
        local id=field(r.id)
        local ref=field(r.model_id)
        local path=models[ref]
        -- Numeric enum keys may refer to the table row rather than the
        -- named id. Never use a coincidental row ordinal for a named link.
        if not path and type(r.model_id)=="number" and ref:match("^%d+$") then path=byRow[ref] end
        if path and id~="" and id~="None" and not map[id] then map[id]=path;count=count+1 end
    end)
    once("map",("Portrait model lookup: %d species"):format(count))
    return map
end
-- Keep only strings between panels. All live texture references belong to
-- this page and are released with it. Do not scan the roster or poll on Tick.
-- The workshop uses the original immediate policy. The field HUD passes
-- zero while drawing and one when filling its next empty slot. A deferred
-- lookup returns nil,true, distinct from an invalid model or failed load.
function M.page(U,coldBudget)
    local textures,remaining,waiting={},32,false
    local function get(path)
        local ref=StaticFindObject(path)
        if not ref or not ref:IsValid() then
            if coldBudget==0 then return nil,true end
            if coldBudget then coldBudget=coldBudget-1 end
            ref=LoadAsset(path)
        end
        if ref and ref:IsValid() then return ref end
    end
    return function(kind,size)
        if type(kind)~="string" or kind=="" or kind=="None" then return end
        if waiting then return nil,true end
        if not paths then
            local ok,data=pcall(index,get)
            if ok and not data then waiting=true;return nil,true end
            paths=ok and data or {}
            if not ok then once("lookup","Portrait table unavailable: "..tostring(data)) end
        end
        local path=paths[kind]
        if not path or textures[path]==false then return end
        if textures[path]=="pending" then return nil,true end
        local ok,result,pending=pcall(function()
            local t=textures[path]
            if not t or not t:IsValid() then
                if remaining<=0 then return end
                remaining=remaining-1
                textures[path]=false
                local texture,defer=get(path)
                if defer then textures[path]="pending";return nil,true end
                t=assert(texture,"unavailable: "..path)
                textures[path]=t
            end
            local icon=M.image(U,t,size,size)
            if icon then once("image","Native portrait loaded: "..kind.." -> "..path) end
            return icon
        end)
        if ok then return result,pending end
        once("failure","Showing text for unavailable portrait: "..tostring(result))
    end
end
function M.image(U,t,width,height)
    if not t then return end
    local ok,w=pcall(function()
        local image=U.construct("Image")
        image:SetBrushFromTexture(t,false)
        local frame=U.sized(image,width,height)
        frame:SetVisibility(U.HIT_TEST_INVISIBLE)
        return frame
    end)
    if ok then return w end
    -- UBorder can display the same native texture on hosts without the
    -- reflected UImage setter. It must not intercept a row's click latch.
    local success,frame=pcall(function()
        local b=U.border("background",0)
        local brush=b.Background
        local white={R=1,G=1,B=1,A=1}
        brush.ImageSize={X=width,Y=height}
        brush.ResourceObject=t
        brush.DrawAs=2
        brush.TintColor={SpecifiedColor=white,ColorUseRule=0}
        b:SetBrush(brush)
        b:SetBrushColor(white)
        local box=U.sized(b,width,height)
        box:SetVisibility(U.HIT_TEST_INVISIBLE)
        return box
    end)
    if success then return frame end
    once("widget","Image control unavailable: "..tostring(w))
end
function M.reset() paths=nil end
return M
