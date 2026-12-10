-- Known births are hints for finding four-grandparent routes after a restart.
-- The game's current two-parent preview still decides whether a birth is legal.
local M={}
local function location()
    local path=package.searchpath("species_pedigree",package.path)
    local dir=path and path:gsub("\\","/"):match("^(.*)Mods/SynthesisAssist/Scripts/[^/]+$")
    return dir and dir.."SynthesisAssist-pedigree"
end
local function digest(text)
    local h=2166136261
    for i=1,#text do h=((h~text:byte(i))*16777619)&0xffffffff end
    return ("%08x"):format(h)
end
local function read(path)
    local f=io.open(path,"rb")
    if not f then return end
    local data=f:read(2*1024*1024)
    f:close()
    if not data then return end
    local gen,sum,body=data:match("^PED1 (%d+) (%x+)\n(.*)$")
    if not body or digest(body)~=sum then return end
    local rows={}
    for line in body:gmatch("([^\n]+)\n") do
        local record={}
        for field in (line.."\t"):gmatch("([^\t]*)\t") do record[#record+1]=field end
        if #record~=7 or record[2]=="" then return end
        rows[record[2]]=record
    end
    return tonumber(gen),rows
end
local function load(path)
    if not path then return 0,{} end
    local a,x=read(path..".0")
    local b,y=read(path..".1")
    if a and (not b or a>b) then return a,x end
    return b or 0,y or {}
end
local function byId(raw)
    local map={}
    for _,m in ipairs(raw.monsters) do map[m.id]=m end
    return map
end
local function valid(r,map,key)
    return r and map[r[2]] and map[r[2]].kind==r[3] and
        ((key~="" and r[1]==key) or (r[1]=="" and r[6]~="" and map[r[6]] and map[r[6]].kind==r[7]))
end
function M.known(raw,path)
    local _,rows=load(path or location())
    local map,key,result=byId(raw),tostring(raw.saveKey or ""),{}
    for id,r in pairs(rows) do
        if valid(r,map,key) then result[id]={r[4],r[5]} end
    end
    return result
end
function M.remember(raw,child,kind,a,b,path,after)
    path=path or location()
    if not path or not raw or not child or child=="" or not kind then return false end
    local map=byId(raw)
    if map[child] or not map[a] or not map[b] or a==b then return false end
    local key=tostring(raw.saveKey or "")
    local survivors=after and byId(after) or map
    if after and (not survivors[child] or survivors[child].kind~=kind or
        survivors[a] or survivors[b] or tostring(after.saveKey or "")~=key) then return false end
    local witness,wkind="",""
    for _,m in pairs(survivors) do
        if m.id~=a and m.id~=b and m.id~=child and map[m.id] and map[m.id].kind==m.kind
            and (witness=="" or m.id<witness) then witness,wkind=m.id,m.kind end
    end
    local gen,old=load(path)
    local records={}
    local function append(r)
        for _,v in ipairs(r) do if type(v)~="string" or v:find("[%c]") then return end end
        records[#records+1]=table.concat(r,"\t").."\n"
    end
    for id,r in pairs(old) do
        if id~=a and id~=b and valid(r,map,key) and survivors[id] and survivors[id].kind==r[3] then
            -- Refresh a lost witness with another known survivor before committing.
            if r[6]==a or r[6]==b or not survivors[r[6]] or survivors[r[6]].kind~=r[7] then
                r[6],r[7]=child,kind
            end
            append(r)
        end
    end
    if key=="" and witness=="" then
        -- With only the two parents in the entire save, rely on native previews
        -- until a later verified birth supplies a corroborating witness.
        return false
    end
    append({key,child,kind,map[a].kind,map[b].kind,witness,wkind})
    local body=table.concat(records)
    local f=io.open(path.."."..((gen+1)%2),"wb")
    if not f then return false end
    local ok=f:write("PED1 "..(gen+1).." "..digest(body).."\n",body)
    local closed=f:close()
    return ok~=nil and closed~=nil
end
return M
