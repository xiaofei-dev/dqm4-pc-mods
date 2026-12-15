local tr = require("synth_locale").t
local feedback = require("native_feedback")
local M = {}
local bindings = {}

local function unhex(value)
    assert(#value % 2 == 0 and not value:find("[^0-9a-f]"), "invalid roster text")
    return (value:gsub("..", function(pair) return string.char(tonumber(pair,16)) end))
end

local function parse(raw)
    assert(raw:sub(1,8) == "ROSTER2\n" and raw:sub(-1)=="\n", "incomplete or unrecognized roster")
    local monsters, registered, ids = {}, {}, {}
    local pairSession
    for line in raw:sub(9):gmatch("([^\n]+)\n") do
        local fields={}
        for value in (line.."\t"):gmatch("([^\t]*)\t") do fields[#fields+1]=value end
        if fields[1]=="S" then
            assert(not pairSession and #fields==2 and fields[2]:match("^[0-9a-f]+$"),"invalid roster session")
            pairSession=fields[2]
        elseif fields[1]=="I" then
            local member=ids[fields[2]]
            assert(#fields==3 and member and not member.pairIdentity and fields[3]:match("^[0-9a-f]+$"),"invalid parent identity")
            member.pairIdentity=fields[3]
        elseif fields[1]=="K" then
            assert(#fields==2, "invalid bestiary row")
            registered[unhex(fields[2])]=true
        else
            assert(fields[1]=="M" and #fields>=11 and #fields<=14, "invalid monster row")
            local id=fields[2]
            assert(#id>0 and #id<=16 and not id:find("[^0-9a-f]") and not ids[id], "invalid individual ID")
            for i=7,9 do
                assert(fields[i]=="0" or fields[i]=="1","invalid favorite or party flag")
            end
            local mon={id=id, kind=unhex(fields[3]), experience=assert(tonumber(fields[4])),
                plus=assert(tonumber(fields[5])), unspent=assert(tonumber(fields[6])),
                favorite=fields[7]=="1", party=fields[8]=="1", reserve=fields[9]=="1",
                nickname=unhex(fields[10]), level=assert(tonumber(fields[11])), skills={}}
            mon.protected=mon.favorite or mon.party or mon.reserve
            ids[id]=mon
            for i=12,#fields do
                local key,spent=fields[i]:match("^([0-9a-f]+):(%d+)$")
                assert(key,"invalid skill row")
                mon.skills[#mon.skills+1]={id=unhex(key),points=tonumber(spent)}
            end
            monsters[#monsters+1]=mon
        end
    end
    assert(#monsters>0,"empty active roster")
    table.sort(monsters,function(a,b) return #a.id==#b.id and a.id<b.id or #a.id<#b.id end)
    return {monsters=monsters, registered=registered,pairSession=pairSession,nativeRoster=true}
end

-- Call synchronously on the game thread. The field uses scoutSnapshot
-- for polling and taskSnapshot for an explicit request. Breeding operations
-- still require the mating screen.
local failures={roster_snapshot="roster",roster_scout_snapshot="roster",roster_pairs="preview",roster_skills="inherit",roster_skill_caps="inherit"}
local function invoke(name,...)
    if not bindings[name] then
        local path=package.searchpath("roster",package.path)
        if not path then return nil,feedback.report("roster module path unavailable","load") end
        local dll=path:gsub("[^/\\]+$","synthesis_roster.dll")
        local errorMessage
        bindings[name],errorMessage=package.loadlib(dll,name)
        if not bindings[name] then return nil,feedback.report(errorMessage,"load") end
    end
    local value,err=bindings[name](...)
    if not value then return nil,feedback.report(err,failures[name] or "native") end
    return value,err
end

-- Read the live system settings separately from the roster. Never cache
-- the result across a search, a manual review or a new parent selection.
function M.matingOptions()
    return invoke("synthesis_mating_options")
end

function M.snapshot()
    local raw,err=invoke("roster_snapshot")
    if not raw then return nil,err end
    local ok,result=pcall(parse,raw)
    if ok then return result end
    return nil,feedback.report(result,"roster")
end

-- Only the full workshop snapshot carries an individual generation proof.
-- Recreate its complete native member line so the game thread can compare
-- every field again immediately before setting the favorite flag.
function M.favoriteBuild(raw,m)
    if raw.nativeRoster~=true or not raw.pairSession or not m.pairIdentity
        or m.favorite~=false or #m.skills<1 or #m.skills>3 then return end
    local function hex(text)
        return (text:gsub(".",function(c) return ("%02x"):format(c:byte()) end))
    end
    local fields={raw.pairSession,m.pairIdentity,"M",m.id,hex(m.kind),m.experience,m.plus,m.unspent,
        0,m.party and 1 or 0,m.reserve and 1 or 0,hex(m.nickname),m.level}
    for _,s in ipairs(m.skills) do fields[#fields+1]=hex(s.id)..":"..s.points end
    return invoke("roster_favorite_build",table.concat(fields,"\t").."\n")
end

-- Read-only inventory, not enough evidence to start or resume synthesis.
-- The native reader only emits complete rows and a final save generation.
local function traineeIds(tracked)
    if type(tracked)~="table" then return end
    local ids={}
    for uid,watch in pairs(tracked) do
        if watch and type(uid)=="string" and #uid<=16 and uid:match("^[1-9a-f][0-9a-f]*$") then
            ids[#ids+1]=uid
            if #ids>8192 then return end
        end
    end
    if #ids>0 then
        table.sort(ids)
        return table.concat(ids,",")
    end
end

local function scoutSnapshot(tracked)
    local idsForLevel=traineeIds(tracked)
    local raw,err
    if idsForLevel then raw,err=invoke("roster_scout_snapshot",idsForLevel)
    else raw,err=invoke("roster_scout_snapshot") end
    if not raw then return nil,err end
    local version,rows,session=raw:match("^SCOUT([123])\n(.*\n)S\t([1-9a-f][0-9a-f]*)\n$")
    assert(rows and #session<=16,"invalid field roster session")
    local monsters,registered,ids,names={},{},{},{}
    for line in rows:gmatch("([^\n]*)\n") do
        -- Legacy snapshots leave all three protection flags unknown (nil).
        local id,key,level,favorite,party,reserve
        if version~="1" then
            local value
            if version=="3" then
                id,key,value,favorite,party,reserve=line:match("^M\t([1-9a-f][0-9a-f]*)\t([0-9a-f]+)\t([^\t]+)\t([01])\t([01])\t([01])$")
                if id then
                    favorite,party,reserve=favorite=="1",party=="1",reserve=="1"
                    assert(not (party and reserve),"invalid field team flags")
                end
            else
                id,key,value=line:match("^M\t([1-9a-f][0-9a-f]*)\t([0-9a-f]+)\t([^\t]+)$")
            end
            if id and value~="-" then
                assert(#value<=3 and value:match("^[1-9][0-9]*$") and tonumber(value)<=100,"invalid field level")
                if tracked and tracked[id] then level=tonumber(value) end
            end
        else
            id,key=line:match("^M\t([1-9a-f][0-9a-f]*)\t([0-9a-f]+)$")
        end
        if not id then key=line:match("^K\t([0-9a-f]+)$") end
        assert(key and #key<=510,"invalid field roster row")
        local kind=names[key]
        if not kind then
            kind=unhex(key)
            assert(not kind:find("%z"),"invalid field species")
            names[key]=kind
        end
        if id then
            assert(#id<=16 and not ids[id],"invalid field monster ID")
            ids[id]=true
            monsters[#monsters+1]={id=id,kind=kind,level=level,favorite=favorite,party=party,reserve=reserve}
        else
            assert(not registered[kind],"duplicate field registration")
            registered[kind]=true
        end
    end
    assert(#monsters>0,"empty field roster")
    return {monsters=monsters,registered=registered,pairSession=session}
end

function M.scoutSnapshot(tracked)
    local ok,snapshot,err=pcall(scoutSnapshot,tracked)
    if not ok then return nil,feedback.report(snapshot,"roster") end
    return snapshot,err
end

-- A single inventory read is needed for actual levels, plus values, and
-- talent/lock fingerprints. The roster reader does not query any pairs.
-- Check ownership and team flags against the lightweight field reader
-- before publishing. Never hand the result to a batch or a preview.
function M.taskSnapshot()
    local first=M.scoutSnapshot()
    if not first or not first.pairSession then return end
    local raw=M.snapshot()
    if not raw or raw.pairSession~=first.pairSession then return end
    local tail=M.scoutSnapshot()
    if not tail or tail.pairSession~=raw.pairSession or #tail.monsters~=#raw.monsters then return end
    local by={}
    for _,m in ipairs(tail.monsters) do by[m.id]=m end
    for _,m in ipairs(raw.monsters) do
        local t=by[m.id]
        if not t or t.kind~=m.kind or t.party~=m.party or t.reserve~=m.reserve or t.favorite~=m.favorite then return end
    end
    for k in pairs(raw.registered) do if not tail.registered[k] then return end end
    for k in pairs(tail.registered) do if not raw.registered[k] then return end end
    raw.nativeRoster=nil
    return raw
end

-- Each result array is in the order returned by the game's preview.
function M.childrenBatch(pairs)
    if type(pairs)~="table" or #pairs<1 or #pairs>64 then return nil,feedback.report("invalid preview batch","preview") end
    local lines={}
    for i,pair in ipairs(pairs) do
        if type(pair)~="table" or type(pair[1])~="string" or type(pair[2])~="string" or
            #pair[1]>16 or #pair[2]>16 or not pair[1]:match("^[0-9a-f]+$") or
            not pair[2]:match("^[0-9a-f]+$") then return nil,feedback.report("invalid preview IDs","preview") end
        lines[i]=pair[1]..","..pair[2]
    end
    local wire,err=invoke("roster_pairs",table.concat(lines,"\n"))
    if not wire then return nil,err end
    if wire:sub(1,7)~="PAIRS1\n" or wire:sub(-1)~="\n" then return nil,feedback.report("invalid preview response","preview") end
    local result,current,names={},nil,{}
    for line in wire:sub(8):gmatch("([^\n]+)\n") do
        if line=="P" then
            current={}
            result[#result+1]=current
        else
            if not current then return nil,feedback.report("invalid preview row","preview") end
            local key=names[line]
            if not key then
                if #line%2~=0 or not line:match("^[0-9a-f]+$") then return nil,feedback.report("invalid preview row","preview") end
                key=unhex(line)
                names[line]=key
            end
            current[#current+1]=key
        end
    end
    if #result~=#pairs then return nil,feedback.report("incomplete preview batch","preview") end
    return result
end

function M.children(first,second)
    local rows,err=M.childrenBatch({{first,second}})
    if rows then return rows[1] end
    return nil,err
end

local function pointValue(n) return math.type(n)=="integer" and n>=0 and n<=999 end
function M.allocationWire(first,second,allocation)
    if type(allocation)~="table" or first==second then return nil,tr("无效的加点方案", "Invalid point allocation.") end
    for key in pairs(allocation) do
        if key~=first and key~=second then return nil,tr("加点方案含有其他亲本", "Point allocation contains another parent.") end
    end
    local rows={}
    for _,id in ipairs({first,second}) do
        local p=allocation[id]
        if type(p)~="table" or not pointValue(p.unspent) or type(p.skills)~="table" or #p.skills<1 or #p.skills>3 then
            return nil,tr("亲本的技能或剩余点数无效", "Invalid talents or unspent points for a parent.")
        end
        local fields,seen,total={id,p.unspent},{},0
        for _,s in ipairs(p.skills) do
            if type(s)~="table" or type(s.id)~="string" or #s.id<1 or #s.id>255 or s.id:find("%z") or seen[s.id]
                or not pointValue(s.points) or not pointValue(s.add) then return nil,tr("分配的技能点无效", "Invalid assigned skill points.") end
            seen[s.id]=true
            total=total+s.add
            fields[#fields+1]=s.id:gsub(".",function(c) return ("%02x"):format(c:byte()) end)
            fields[#fields+1]=s.points
            fields[#fields+1]=s.add
        end
        if total>p.unspent then return nil,tr("可用技能点不足", "Not enough unspent points.") end
        rows[#rows+1]=table.concat(fields,",")
    end
    return table.concat(rows,"\n")
end

function M.skillCaps()
    local raw,err=invoke("roster_skill_caps")
    if not raw then return nil,err end
    if raw:sub(1,6)~="CAPS1\n" or raw:sub(-1)~="\n" then return nil,tr("技能上限数据不完整", "Talent point caps are incomplete.") end
    local caps,recipes,evolutions={},{},{}
    for row in raw:sub(7):gmatch("([^\n]+)\n") do
        local rule,successor=row:match("^([^\t]+)\t([0-9a-f]+)$")
        if rule then row=rule end
        local id,cap,groups=row:match("^([0-9a-f]+):(%d+)(.*)$")
        if not id or #id%2~=0 then return nil,tr("技能上限条目无效", "Invalid talent cap entry.") end
        id,cap=unhex(id),tonumber(cap)
        if caps[id] or not pointValue(cap) or cap<1 then return nil,tr("技能上限数据不一致", "Inconsistent talent cap data.") end
        caps[id]=cap
        if successor then
            if #successor%2~=0 then return nil,tr("进化技能名称无效", "Invalid evolved talent name.") end
            evolutions[id]=unhex(successor)
        end
        if groups~="" then
            if groups:sub(1,1)~=";" then return nil,tr("组合技能数据不完整", "Incomplete combination talent data.") end
            local recipe={}
            for group in groups:gmatch(";([^;]*)") do
                local list={}
                if #group>0 then
                    for value in (group..","):gmatch("([^,]*),") do
                        if #value==0 or #value%2~=0 or not value:match("^[0-9a-f]+$") then return nil,tr("配方引用了无效技能", "Recipe references an invalid talent.") end
                        list[#list+1]=unhex(value)
                    end
                end
                recipe[#recipe+1]=list
            end
            recipes[id]=recipe
        end
    end
    if not next(caps) then return nil,tr("技能上限数据为空", "No talent point caps were loaded.") end
    return caps,nil,recipes,evolutions
end

function M.skills(first,second,child,allocation)
    if type(first)~="string" or type(second)~="string" or first==second or #first>16 or #second>16 or
        not first:match("^[0-9a-f]+$") or not second:match("^[0-9a-f]+$") or
        type(child)~="string" or #child==0 or #child>255 then return nil,feedback.report("invalid inheritance request","inherit") end
    local key=child:gsub(".",function(c) return string.format("%02x",c:byte()) end)
    local request=first..","..second..","..key
    if allocation then
        local value,err=M.allocationWire(first,second,allocation)
        if not value then return nil,err end
        request=request.."\n"..value
    end
    local wire,err=invoke("roster_skills",request)
    if not wire then return nil,err end
    local count,body=wire:match("^SKILLS1\t(%d+)\n(.*)$")
    local slots=tonumber(count)
    if slots~=3 or not body or body:sub(-1)~="\n" then return nil,feedback.report("invalid inheritance response","inherit") end
    local skills,seen={},{}
    for line in body:gmatch("([^\n]+)\n") do
        local id,points=line:match("^([0-9a-f]+):(%d+)$")
        if not id or #id%2~=0 or seen[id] then return nil,feedback.report("invalid inheritance row","inherit") end
        seen[id]=true
        skills[#skills+1]={id=unhex(id),points=tonumber(points)}
    end
    if #skills==0 then return nil,feedback.report("empty inheritance list","inherit") end
    return {slots=math.min(slots,#skills),skills=skills}
end

return M
