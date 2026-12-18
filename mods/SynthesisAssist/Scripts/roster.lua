local tr = require("synth_locale").t
local feedback = require("native_feedback")
local byUid = require("roster_order")
local M = {}
local bindings = {}

local bytes={}
for i=0,255 do bytes[("%02x"):format(i)]=string.char(i) end
local function unhex(value)
    assert(#value % 2 == 0 and not value:find("[^0-9a-f]"), "invalid roster text")
    return (value:gsub("..",bytes))
end

-- Only the spelling of an enum is immutable. Keep one scan of validated
-- hex -> string conversions. Never infer registration or ownership from it.
local previousNames={}
local function species(key)
    return previousNames[key] or unhex(key)
end

-- Original enum order (RVA 0456C050). Keys, like monster kinds and talent
-- IDs, stay in the game's own spelling regardless of the UI language.
local personalities={[0]="普通","頑張り屋","情熱家","勇敢","負けず嫌い","積極的","冷静",
    "命知らず","猪突猛進","楽天家","人情家","気まぐれ","高飛車"}

-- EAccessory and added characteristic enum tables (04571810 / 045723D0).
-- The latter has its own numbering, distinct from the monster trait table.
-- Translate only the crowns and traits used by the local team catalogue.
local crowns={[12]="life",[13]="magic",[14]="strength",[16]="agility",
    [17]="wisdom",[50]="fortitude",[58]="impulse"}
local accessoryTraits={
    [7]=121,[11]=16,[31]=8,[32]=40,[34]=122,[36]=202,[37]=203,[38]=225,
    [39]=226,[40]=227,[41]=228,[43]=230,[44]=231,[45]=232,[46]=233,
    [53]=97,[56]=98,[57]=95,
    [61]=37,[62]=91,[64]=17,[66]=29,[67]=22,[68]=78,[70]=116,[71]=10,
    [72]=96,[78]=245,[82]=249,[90]=257,[98]=265,[99]=266,
}
local function enumNumber(value,maximum)
    local n=tonumber(value)
    assert(n and n>=0 and n<=maximum and tostring(n)==value and math.type(n)=="integer",
        "invalid accessory enum")
    return n
end
local function parseAccessory(member,fields)
    assert(member and member.accessory==nil and #fields>=3 and #fields<=5,"invalid accessory row")
    -- Missing E (old DLL or failed read) remains unknown. Only a confirmed
    -- empty slot gets false. Enhancement level counts occupied trait slots.
    if fields[3]=="none" then
        assert(#fields==3,"traits on empty accessory")
        member.accessory=false
        return
    end
    local id=enumNumber(fields[3],65)
    local gear={id=id,crown=crowns[id] or false,plus=#fields-3,traits={}}
    for i=4,#fields do
        local trait=accessoryTraits[enumNumber(fields[i],120)]
        assert(i==4 or fields[i]~=fields[4],"duplicate accessory trait")
        if not trait then gear.traits=false -- valid trait outside the catalogue
        elseif gear.traits then gear.traits[i-3]=trait end
    end
    member.accessory=gear
end

local function parseBuild(member,fields)
    local size,nature,count=fields[3],fields[4],fields[5]
    assert(member and member.pairIdentity and not member.buildIdentity
        and (size=="S" or size=="L" or size=="-")
        and (nature=="-" or (nature:match("^%d+$") and personalities[tonumber(nature)]))
        and (((count=="-" or count=="0") and #fields==5) or (count=="6" and #fields==11)),
        "invalid build traits")
    member.buildIdentity=table.concat(fields,"\t",3)
    member.size=size~="-" and size or nil
    member.personality=personalities[tonumber(nature)]
    -- Absent/failed read = unknown. Confirmed founders have empty tables.
    -- Keep slot positions even if one side of the pedigree has no ancestors.
    if count=="-" then return end
    member.parents,member.grandparents={},{}
    for i=6,#fields do
        if fields[i]~="" then
            local key=species(fields[i])
            assert(#key<46 and not key:find("%z") and utf8.len(key),"invalid ancestor key")
            if i<=7 then member.parents[i-5]=key else member.grandparents[i-7]=key end
        end
    end
end

local function parse(raw,previewOnly,pulse)
    assert(raw:sub(1,8) == "ROSTER2\n" and raw:sub(-1)=="\n", "incomplete or unrecognized roster")
    local monsters, registered, ids = {}, {}, {}
    local pairSession
    local lines,individuals=0,0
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
        elseif fields[1]=="B" then
            parseBuild(ids[fields[2]],fields)
        elseif fields[1]=="E" then
            parseAccessory(ids[fields[2]],fields)
        elseif fields[1]=="V" then
            local member=ids[fields[2]]
            assert(member and not member.baseStats and #fields==8,"invalid base stat row")
            -- Current HP capacity, MP capacity, attack, defence, agility,
            -- wisdom without skill or equipment bonuses. Not the caps.
            member.baseStats={}
            for i=3,8 do
                local value=fields[i]
                assert(#value<=4 and value:match("^[1-9]%d*$"),"invalid base stat")
                member.baseStats[i-2]=tonumber(value)
            end
        elseif fields[1]=="K" then
            assert(#fields==2, "invalid bestiary row")
            registered[species(fields[2])]=true
        else
            assert(fields[1]=="M" and #fields>=11 and #fields<=14, "invalid monster row")
            local id=fields[2]
            assert(#id>0 and #id<=16 and not id:find("[^0-9a-f]") and not ids[id], "invalid individual ID")
            for i=7,9 do
                assert(fields[i]=="0" or fields[i]=="1","invalid favorite or party flag")
            end
            local mon={id=id, kind=species(fields[3]), experience=assert(tonumber(fields[4])),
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
        if pulse then
            lines=lines+1
            if lines>=64 or #monsters-individuals>=24 then
                lines,individuals=0,#monsters
                pulse()
            end
        end
    end
    assert(#monsters>0,"empty active roster")
    table.sort(monsters,byUid)
    local snapshot={monsters=monsters, registered=registered,pairSession=pairSession,nativeRoster=true}
    if not previewOnly then require("build_growth").observe(snapshot) end
    return snapshot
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

-- Bind every full snapshot, including reads made by the batch driver and
-- the field planner. A damaged lock file cannot mean an empty lock list.
local completionBinder
function M.bindCompleted(fn) completionBinder=fn end
function M.snapshot(previewOnly,pulse)
    -- A suspended read must never commit growth or replace the active
    -- completion binding with a snapshot captured in an earlier frame.
    if previewOnly~=true then pulse=nil end
    local raw,err=invoke("roster_snapshot","accessories")
    if not raw then return nil,err end
    if pulse then pulse() end
    local ok,result=pcall(parse,raw,previewOnly==true,pulse)
    if not ok then return nil,feedback.report(result,"roster") end
    if completionBinder then
        local bound,why=completionBinder(result,previewOnly==true)
        if not bound then return nil,why end
    end
    if pulse then return result,raw end
    return result
end

-- Only the full workshop snapshot carries an individual generation proof.
-- Recreate its complete native member line so the game thread can compare
-- every field again immediately before a completed-build action.
M.invoke=invoke
local function memberProof(raw,m,items)
    if not raw or not m or (raw.nativeRoster~=true and not (items and raw.itemRoster==true))
        or not raw.pairSession or not m.pairIdentity
        or type(m.favorite)~="boolean" or #m.skills<1 or #m.skills>3 then return end
    local function hex(text)
        return (text:gsub(".",function(c) return ("%02x"):format(c:byte()) end))
    end
    local fields={raw.pairSession,m.pairIdentity,"M",m.id,hex(m.kind),m.experience,m.plus,m.unspent,
        m.favorite and 1 or 0,m.party and 1 or 0,m.reserve and 1 or 0,hex(m.nickname),m.level}
    for _,s in ipairs(m.skills) do fields[#fields+1]=hex(s.id)..":"..s.points end
    return table.concat(fields,"\t").."\n"
end
function M.memberProof(raw,m) return memberProof(raw,m,false) end
-- The field task snapshot cross-checks the complete roster against two
-- inventory reads. Only an already locked favorite may spend training SP.
-- This does not grant synthesis or favorite access in the field.
function M.completedPointProof(raw,m)
    if m and m.completed and m.favorite==true and not (m.party and m.reserve) then
        return memberProof(raw,m,true)
    end
end
function M.favoriteBuild(raw,m)
    if m.favorite~=false then return end
    local proof=M.memberProof(raw,m)
    if proof then return invoke("roster_favorite_build",proof) end
end

-- Match the game's item enum. Entries are shared across locales. Exclude the
-- intervening EXP seed. Both actions use fresh, full individual proofs.
local trainingKeys={[47]="skill",[55]="superSkill",[69]="S",[70]="L"}
local trainingIds={}
for i=1,6 do trainingKeys[40+i]="seed"..i; trainingKeys[48+i]="super"..i end
for i=0,12 do trainingKeys[56+i]=personalities[i] end
for id,key in pairs(trainingKeys) do trainingIds[key]=id end

function M.items(raw,m)
    local proof=memberProof(raw,m,true)
    if not proof then return nil,"stale" end
    -- A load or call failure here cannot have consumed anything. Keep the
    -- rest of the workshop usable even if this optional export is missing.
    local ok,wire=pcall(invoke,"roster_training_items",proof)
    if not ok then return nil,"unavailable" end
    if type(wire)~="string" or not wire:match("^[01]\t") then
        return nil,wire=="stale" and "stale" or "unavailable"
    end
    local counts={postgame=wire:sub(1,1)=="1"}
    local index=3
    for id=41,70 do
        local key=trainingKeys[id]
        if key then
            local nextTab=wire:find("\t",index,true) or #wire+1
            local text=wire:sub(index,nextTab-1)
            if #text>4 or not text:match("^%d+$") then return nil,"unavailable" end
            counts[key]=tonumber(text)
            index=nextTab+1
        end
    end
    if index~=#wire+2 then return nil,"unavailable" end
    return counts
end

function M.useItem(raw,m,key)
    local id=trainingIds[key]
    if not id then return nil,"invalid" end
    local proof=memberProof(raw,m,true)
    if not proof then return nil,"stale" end
    local expected
    if id>=69 then
        expected=({S=0,L=1})[m.size]
    elseif id>=56 then
        if m.personality and trainingIds[m.personality] then expected=trainingIds[m.personality]-56 end
    elseif id==47 or id==55 then
        expected=m.unspent
    else
        expected=m.baseStats and m.baseStats[(id-41)%8+1]
    end
    if not expected or expected<0 then return nil,"stale" end
    -- Once dispatched, only the native receipt may certify success. A
    -- thrown error or an unknown response must not arm a second attempt.
    local called,code=pcall(invoke,"roster_use_training_item",proof..id.."\t"..expected)
    if not called then return nil,"uncertain" end
    if code=="ok" then return true,code end
    if code=="service" or code=="registry" or code=="signature" or code=="catalog" or code=="allocation" or
        code=="unsafe" or code=="preset" or code=="noeffect" or code=="empty" or
        code=="stale" or code=="unavailable" or code=="invalid" then return nil,code end
    return nil,"uncertain"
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
        if line:sub(1,2)=="K\t" then
            key=line:match("^K\t([0-9a-f]+)$")
        elseif version~="1" then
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
        assert(key and #key<=510,"invalid field roster row")
        local kind=names[key]
        if not kind then
            kind=species(key)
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
    previousNames=names
    return {monsters=monsters,registered=registered,pairSession=session}
end

-- The caller supplies a new scope for a single game-thread callback only.
-- Combining the tracker and idle watches saves a second native traversal
-- while each consumer still sees only its own level requests.
local function sharedScout(tracked,reads)
    local sample=reads.scout
    if not sample then
        local watch,count={},0
        for _,requests in ipairs({reads.watch,tracked or nil}) do
            for id,value in pairs(requests) do
                if value and not watch[id] then
                    -- The native cap applies to a single request. Never let
                    -- a large union silently remove either consumer's levels.
                    count=count+1
                    if count>8192 then return scoutSnapshot(tracked) end
                    watch[id]=true
                end
            end
        end
        local live,err=scoutSnapshot(watch)
        if not live then return nil,err end
        sample={watch=watch,live=live}
        reads.scout=sample
    else
        for id,value in pairs(tracked or {}) do
            if value and not sample.watch[id] then return scoutSnapshot(tracked) end
        end
    end
    local monsters,registered={},{}
    for i,m in ipairs(sample.live.monsters) do
        monsters[i]={id=m.id,kind=m.kind,favorite=m.favorite,party=m.party,reserve=m.reserve,
            level=tracked and tracked[m.id] and m.level or nil}
    end
    for kind in pairs(sample.live.registered) do registered[kind]=true end
    return {monsters=monsters,registered=registered,pairSession=sample.live.pairSession}
end

function M.scoutSnapshot(tracked,reads)
    local read=reads and reads.watch and sharedScout or scoutSnapshot
    local ok,snapshot,err=pcall(read,tracked,reads)
    if not ok then return nil,feedback.report(snapshot,"roster") end
    return snapshot,err
end

-- A single inventory read is needed for actual levels, plus values, and
-- talent/lock fingerprints. The roster reader does not query any pairs.
-- Check ownership and team flags against the lightweight field reader
-- before publishing. Never hand the result to a batch or a preview.
function M.taskSnapshot(previewOnly,pulse)
    if previewOnly~=true then pulse=nil end
    local first=M.scoutSnapshot()
    if not first or not first.pairSession then return end
    local raw,token=M.snapshot(previewOnly==true,pulse)
    if not raw or raw.pairSession~=first.pairSession then return end
    if pulse then pulse() end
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
    raw.itemRoster=true
    if pulse then return raw,token end
    return raw
end

-- Revalidate a suspended task just before display. The native wire carries
-- the save session, parent generations, equipment, stats and all team flags.
-- A changed order also fails closed. No table decoding or binding is needed.
function M.taskCurrent(token)
    if type(token)~="string" or token:sub(1,8)~="ROSTER2\n" then return false end
    local ok,wire=pcall(invoke,"roster_snapshot","accessories")
    return ok and wire==token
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
function M.allocationRow(id,p)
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
    return table.concat(fields,",")
end
function M.allocationWire(first,second,allocation)
    if type(allocation)~="table" or first==second then return nil,tr("无效的加点方案", "Invalid point allocation.") end
    for key in pairs(allocation) do
        if key~=first and key~=second then return nil,tr("加点方案含有其他亲本", "Point allocation contains another parent.") end
    end
    local rows={}
    for _,id in ipairs({first,second}) do
        local row,err=M.allocationRow(id,allocation[id])
        if not row then return nil,err end
        rows[#rows+1]=row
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
