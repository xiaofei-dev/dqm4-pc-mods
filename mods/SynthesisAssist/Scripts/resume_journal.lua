local tr = require("synth_locale").t
-- Local write-ahead record for confirmed batches. A fresh confirmation writes
-- an inactive slot completely before it supersedes the previous generation.
-- During execution only a short checksummed event is appended at each boundary.
local batch=require("batch")
local safety=require("parent_policy")
local stepProof=require("build_seed_step")
local J={}
J.__index=J
local limit=16*1024*1024
local phases={pending=true,allocating=true,spent=true,submitting=true,submitted=true,born=true}

local function encode(value)
    return (tostring(value):gsub("[%%\0-\31]",function(c) return ("%%%02X"):format(c:byte()) end))
end
local function decode(s)
    return (s:gsub("%%(%x%x)",function(v) return string.char(tonumber(v,16)) end))
end
local function line(...)
    local t=table.pack(...)
    for i=1,t.n do t[i]=encode(t[i]) end
    return table.concat(t,"\t",1,t.n)
end
local function fields(s)
    local t={}
    for v in (s.."\t"):gmatch("([^\t]*)\t") do t[#t+1]=decode(v) end
    return t
end
local function checksum(s)
    local h=2166136261
    for i=1,#s do h=((h~s:byte(i))*16777619)&0xffffffff end
    return ("%08x"):format(h)
end
local function stable(m)
    local trees={}
    for _,sk in ipairs(m.skills) do trees[#trees+1]=sk.id end
    table.sort(trees)
    return line(m.kind,m.plus,table.unpack(trees))
end
local function signature(kind,skills,points)
    local trees={}
    for i,id in ipairs(skills) do trees[i]=line(id,points[i]) end
    table.sort(trees)
    return line(kind,table.unpack(trees))
end
local function bornSignature(m)
    local ids,points={},{}
    for i,s in ipairs(m.skills) do ids[i],points[i]=s.id,s.points end
    return signature(m.kind,ids,points)
end
-- Compare raw IDs rather than names, catalogue completion or unrelated
-- preference generations. The order is part of the user's saved build.
local function buildKey(goal)
    if goal and goal.secondary then
        return line(goal.species,goal.size,goal.focus,"secondary-"..goal.secondary,table.unpack(goal.skills))
    end
    if goal and goal.focus then return line(goal.species,goal.size,goal.focus,table.unpack(goal.skills)) end
    return goal and line(goal.species,table.unpack(goal.skills))
end
-- Match both branches, allowing the game to reverse the displayed parents.
-- Native session and object identities must never be written to disk.
local function pedigree(a,b,aa,ab,ba,bb)
    local left,right=line(a,aa or "",ab or ""),line(b,ba or "",bb or "")
    if left>right then left,right=right,left end
    return line(left,right)
end
-- Decode only complete length-prefixed batch.fingerprint records. Nicknames
-- can contain colons, digits or tabs. Never use a suffix or text search.
local function parentProbe(uid,bytes)
    local v,at={},1
    while at<=#bytes and #v<18 do
        local n,pos=bytes:match("^(%d+):()",at)
        if not n or #n>5 or pos+tonumber(n)>#bytes+1 then return end
        at=pos+tonumber(n)
        v[#v+1]=bytes:sub(pos,at-1)
    end
    if at~=#bytes+1 or v[1]~=uid or #v<14 or #v%2~=0 or v[2]=="" then return end
    local m={id=uid,kind=v[2],plus=tonumber(v[5]),level=tonumber(v[7]),skills={},parents={},grandparents={}}
    if math.type(m.plus)~="integer" or m.plus<0 or m.plus>100 then return end
    for i=12,#v-1,2 do m.skills[#m.skills+1]=v[i] end
    local t=fields(v[#v])
    if #t==3 and t[3]=="0" then return m end
    if #t~=9 or t[3]~="6" then return end
    for i=4,9 do
        local hex=t[i]
        if #hex%2~=0 or #hex>90 or hex:find("[^0-9a-f]") then return end
        local kind=hex:gsub("..",function(x) return string.char(tonumber(x,16)) end)
        if i<6 then m.parents[i-3]=kind else m.grandparents[i-5]=kind end
    end
    return m
end
local function rebuildProof(r,m,goal,raw,store,by,cap)
    if not goal or not m or m.completionRemoved then return end
    -- Migration keeps the old identity as a match exclusion. It can prove
    -- a birth, but it cannot authorize a recovery or reserve a build slot.
    local retired=not goal.rework
    local token=goal.rework or goal.fresh
    if retired then
        if not (token and goal.redo and goal.redo[token] and store and store.rows and not m.completed
            and not m.completionUnverified and (r.phase=="born" or r.bridge or cap and cap.rank)) then return end
        -- Inspect can run against a snapshot that hasn't been bound yet.
        -- Check any existing record (including an explicit removal) without
        -- disturbing the archive's live write context.
        if store.rows[m.id] then
            local probe={id=m.id,kind=m.kind,plus=m.plus,skills=m.skills,parents=m.parents,grandparents=m.grandparents}
            if not store:bind({monsters={probe},saveKey=raw.saveKey},true)
                or probe.completed or probe.completionRemoved then return end
        end
    end
    -- Pre-125 receipts can only relink a proven child to the exact old
    -- slot. Never use this migration to resume or authorize a new pair.
    local legacy=goal.legacySecondary and goal.legacySecondary==goal.secondary
        and r.buildKey==line(goal.species,goal.size,goal.focus,table.unpack(goal.skills))
    local trip=r.bridge
    -- parse() already verified the historical bridge shape. The live
    -- bridge pins no longer exist for a migrated build.
    if trip and not (store and r.reworkToken and r.buildKey==buildKey(goal)
        and (retired or require("build_rework").validBridge(goal,r))) then return end
    if goal.bridgeVia and not trip then return end
    if not ((r.buildFinal or trip) and token and (buildKey(goal)==r.buildKey or legacy)
        and m.id:match("^[1-9a-f][0-9a-f]*$") and #m.id<=16 and m.pairIdentity
        and not (m.party and m.reserve)
        and m.kind==(trip and trip.kind or goal.species) and m.parents and m.grandparents) then return end
    -- Publication of the archive and preferences is independent. If a
    -- verified child was already archived before a failed preferences write,
    -- allow explicit relinking only for an exact build on the same receipt.
    if m.completed then
        if trip or goal.bridgeKind and not m.archivedBuild then
            if not store then return end
            if not store:bridgeReceipt(raw,m,goal.rework) then return end
        elseif not (store and store:receiptMatches(raw,m) and m.archivedBuild
            and buildKey(m.archivedBuild)==buildKey(goal)) then return end
    end
    local planned=fields(r.signature)
    if planned[1]~=m.kind or #m.skills~=#planned-1 then return end
    for _,id in ipairs(goal.skills) do if not r.buildRequired[id] then return end end
    for _,sk in ipairs(m.skills) do if not r.buildRequired[sk.id] then return end end
    if r.phase=="born" and r.identity~=stable(m) then return end
    local p,g=m.parents,m.grandparents
    if not p[1] or not p[2] then return end
    local blood=pedigree(p[1],p[2],g[1],g[2],g[3],g[4])
    local parent=r.reworkParent
    if r.reworkToken then
        if r.reworkToken~=token or r.pedigree~=blood then return end
    elseif not store or r.phase~="born" then return end
    if r.reworkFresh then
        local original=by[parent]
        if not (original and original.pairIdentity and original.completed and not original.completionUnverified
            and original.kind==(goal.bridgeKind or goal.species) and original.completionToken==token
            and (not store or store:receiptMatches(raw,original))) then return end
    end
    if store then
        -- A legacy birth has no saved token. Both its recorded parents and
        -- the unique historical archive entry must independently agree.
        local a,b=parentProbe(r.a,r.beforeA),parentProbe(r.b,r.beforeB)
        if not a or not b or blood~=pedigree(a.kind,b.kind,a.parents[1],a.parents[2],b.parents[1],b.parents[2]) then return end
        -- A submitted receipt has no stable newborn fingerprint yet.
        -- Its plus can still be checked from the confirmed parent levels.
        local rank=trip and trip.rank or cap and cap.rank
        if rank and select(3,require("synthesis_priorities").enhancement(a,b,rank))~=m.plus then return end
        local prior=goal.bridgeKind or goal.species
        -- A return from a retired bridge can have a different parent
        -- species. The exact archive token includes species and pedigree.
        local checkCarrier=retired and r.reworkToken~=nil
        local left=(a.kind==prior or checkCarrier) and store:archivedToken(r.a,raw,a)==token
        local right=(b.kind==prior or checkCarrier) and store:archivedToken(r.b,raw,b)==token
        if r.reworkFresh then
            if left or right then return end
        else
            if left==right then return end
            local uid=left and r.a or r.b
            if parent and uid~=parent then return end
            parent=uid
        end
    end
    if retired then return {id=m.id,retired=true} end
    return {id=m.id,parent=parent,slot=r.buildSlot,token=goal.rework,a=r.a,b=r.b,
        fresh=r.reworkFresh,archived=m.completed==true,bridge=trip}
end
local function recordedSkills(sig)
    local child,required=fields(sig),{}
    if #child<2 or #child>4 or child[1]=="" then return end
    for i=2,#child do
        local pair=fields(child[i])
        local points=tonumber(pair[2])
        if #pair~=2 or pair[1]=="" or required[pair[1]] or not points or points<0 or points%1~=0 then return end
        required[pair[1]]=true
    end
    return required
end
local function makeBase(state)
    local lines={line("SAJ1",state.gen,state.mode,state.target,state.copies,state.saveKey,state.mixed and 1 or 0)}
    if state.original then
        lines[#lines+1]=line("V")
        for id,value in pairs(state.original) do lines[#lines+1]=line("O",id,value) end
    end
    for id,value in pairs(state.anchors) do lines[#lines+1]=line("M",id,value) end
    for id in pairs(state.registered) do lines[#lines+1]=line("K",id) end
    for _,r in ipairs(state.rows) do
        local row=line(r.guard and "H" or "R",r.a,r.b,r.beforeA,r.beforeB,r.afterA,r.afterB,r.signature,r.phase,r.child,r.identity,r.wantedTarget or "")
        -- F records a direct X unlock, including one on another goal's route.
        -- X records an ingredient that may itself be a selected S goal.
        if r.buildSlot then
            local info=line(r.buildSlot,r.buildFinal and 1 or 0,r.buildKey)
            if r.seedStats then
                -- Keep mandatory carrier talents separate from the filler
                -- chosen for the previous inventory and reserve settings.
                local ids={}
                for id in pairs(r.buildRequired) do ids[#ids+1]=id end
                table.sort(ids)
                info=info.."\t"..line("ST2",r.seedStep,r.seedStats,line(table.unpack(ids)))
            elseif r.seedStep then info=info.."\t"..line("ST1",r.seedStep) end
            if r.reworkToken then info=info.."\t"..line(r.reworkParent,r.reworkToken,r.pedigree) end
            if r.reworkFresh then info=info.."\tF" end
            if r.bridge then
                local t=r.bridge
                info=info.."\t"..line("BR1",t.uid,t.key,t.before,t.after,t.rank)
                if t.via then info=info.."\t"..line("V",t.via,t.viaKind)
                elseif t.mateKind then info=info.."\t"..line("M",t.mateKind) end
            end
            row=row.."\t"..line("B",info)
        elseif r.xRouteGoal then
            row=row.."\t"..line("X",r.wantedFinal and 1 or 0)
        elseif r.xFinal then
            row=row.."\t"..line("F",1)
        elseif r.carrySkills and next(r.carrySkills) then
            local ids={}
            for id in pairs(r.carrySkills) do ids[#ids+1]=id end
            table.sort(ids)
            row=row.."\t"..encode(line(table.unpack(ids)))
        end
        lines[#lines+1]=row
    end
    local body=table.concat(lines,"\n").."\n"
    return body.."END\t"..checksum(body).."\n"
end
local function parse(blob)
    local body,sum,tail=blob:match("^(.-\n)END\t(%x%x%x%x%x%x%x%x)\n(.*)$")
    if not body or checksum(body)~=sum then return nil end
    local s={anchors={},registered={},rows={},guards={},seq=0}
    for row in body:gmatch("([^\n]+)\n") do
        local v=fields(row)
        if not s.gen then
            s.gen=tonumber(v[2])
            if v[1]~="SAJ1" or #v~=7 or math.type(s.gen)~="integer" or s.gen<1 then return nil end
            s.mode,s.target,s.copies,s.saveKey=v[3],v[4],tonumber(v[5]),v[6]
            s.mixed=v[7]=="1"
            if math.type(s.copies)~="integer" or s.copies<0 then return nil end
        elseif v[1]=="V" and #v==1 and not s.original then s.original={}
        elseif v[1]=="O" and #v==3 and s.original and not s.original[v[2]] then s.original[v[2]]=v[3]
        elseif v[1]=="M" and #v==3 and not s.anchors[v[2]] then s.anchors[v[2]]=v[3]
        elseif v[1]=="K" and #v==2 then s.registered[v[2]]=true
        elseif (v[1]=="R" or v[1]=="H") and #v>=11 and #v<=14 and phases[v[9]] and v[2]~=v[3] then
            local carry,routeGoal,final,xFinal
            local slot,isFinal,key,required,parent,token,blood,fresh,trip,seedStep,seedStats
            if #v==14 then
                local species=fields(v[8])[1]
                if not species or species=="" then return nil end
                if v[13]=="B" then
                    local info=fields(v[14])
                    if v[12]~="" or (#info~=3 and #info~=5 and #info~=6 and #info~=7 and #info~=12 and #info~=14 and #info~=15)
                        or not info[1]:match("^[1-4]$")
                        or (info[2]~="0" and info[2]~="1") or info[3]=="" then return nil end
                    slot,isFinal,key=tonumber(info[1]),info[2]=="1",info[3]
                    -- Only a recorded intermediate can request the same
                    -- training step on a new, independently verified preview.
                    required=recordedSkills(v[8])
                    if not required then return nil end
                    if #info==5 or (#info==7 and info[4]=="ST2") then
                        if isFinal or (#info==5 and info[4]~="ST1") or not info[5]:match("^[1-9]%d?%d?$") then return nil end
                        seedStep=tonumber(info[5])
                        if #info==7 then
                            seedStats=info[6]
                            local count=0
                            for value in (seedStats..","):gmatch("([^,]*),") do
                                if not value:match("^[1-9]%d?%d?%d?$") then return nil end
                                count=count+1
                            end
                            if count~=12 then return nil end
                            local pins={}
                            if info[7]~="" then
                                for _,id in ipairs(fields(info[7])) do
                                    if pins[id] or not required[id] then return nil end
                                    pins[id]=true
                                end
                            end
                            required=pins
                        end
                    elseif #info>=6 then
                        -- Older B rows lack a rebuild token. Never infer one
                        -- from a matching species or the slot's current settings.
                        parent,token,blood=info[4],info[5],info[6]
                        if #info==7 then
                            if info[7]~="F" or parent=="" or parent==v[2] or parent==v[3] then return nil end
                            fresh=true
                        elseif parent~=v[2] and parent~=v[3] then return nil end
                        if #info>=12 then
                            if isFinal or info[7]~="BR1" or not info[12]:match("^[1-9]$") then return nil end
                            trip={kind=species,uid=info[8],key=info[9],
                                before=tonumber(info[10]),after=tonumber(info[11]),rank=tonumber(info[12])}
                            local source={species=fields(key)[1],focus=true,rework=token}
                            if #info==15 then
                                if info[13]~="V" then return nil end
                                trip.via,trip.viaKind=info[14],info[15]
                            elseif #info==14 then
                                if info[13]~="M" then return nil end
                                trip.mateKind=info[14]
                                source.bridgeKind,source.bridgeReturn=species,trip.uid
                                source.bridgeVia,source.bridgeViaKind=parent==v[2] and v[3] or v[2],trip.mateKind
                            end
                            if not require("build_rework").validBridge(source,
                                {a=v[2],b=v[3],species=species,bridge=trip}) then return nil end
                        end
                        if not (isFinal or trip) or blood==""
                            or #token~=16 or not token:match("^[0-9a-f]+$") then return nil end
                    end
                elseif v[12]=="" then return nil
                elseif v[13]=="F" and v[14]=="1" then
                    xFinal,final=true,true
                elseif v[13]=="X" and species~=v[12] and (v[14]=="0" or v[14]=="1") then
                    routeGoal,final=v[12],v[14]=="1"
                else return nil end
            elseif v[13] then
                local listed,ids,child={},fields(v[13]),fields(v[8])
                if v[12]~="" or not child[1] or child[1]=="" or #ids<1 or #ids>3 then return nil end
                for i=2,#child do listed[fields(child[i])[1]]=true end
                carry={}
                for _,id in ipairs(ids) do
                    if id=="" or carry[id] or not listed[id] then return nil end
                    carry[id]=true
                end
            end
            local guard=v[1]=="H"
            if guard and (not (isFinal or trip) or v[9]~="born" or v[10]=="" or v[11]=="") then return nil end
            local rows=guard and s.guards or s.rows
            rows[#rows+1]={guard=guard,a=v[2],b=v[3],beforeA=v[4],beforeB=v[5],afterA=v[6],afterB=v[7],
                signature=v[8],phase=v[9],child=v[10],identity=v[11],wantedTarget=v[12]~="" and v[12] or nil,
                buildSlot=slot,buildFinal=isFinal,buildKey=key,buildRequired=required,seedStep=seedStep,seedStats=seedStats,
                reworkParent=parent,reworkToken=token,pedigree=blood,reworkFresh=fresh,bridge=trip,species=trip and trip.kind,
                xRouteGoal=routeGoal,xFinal=xFinal,wantedFinal=final,carrySkills=carry}
        else return nil end
    end
    if not s.gen then return nil end
    local pos=1
    while pos<=#tail do
        local nextLine=tail:find("\n",pos,true)
        if not nextLine then s.damaged=true; break end
        local record=tail:sub(pos,nextLine-1)
        local payload,check=record:match("^(.*)\t(%x%x%x%x%x%x%x%x)$")
        if not payload or checksum(payload)~=check then s.damaged=true; break end
        local v=fields(payload)
        local i=tonumber(v[3])
        if #v~=6 or v[1]~="T" or tonumber(v[2])~=s.seq+1 or not i or not s.rows[i] or not phases[v[4]] then
            s.damaged=true; break
        end
        s.rows[i].phase,s.rows[i].child,s.rows[i].identity=v[4],v[5],v[6]
        s.seq,pos,s.lastIndex=s.seq+1,nextLine+1,i
    end
    s.bytes=#blob
    return s
end

function J.open(path)
    if not path then
        local source=package.searchpath("resume_journal",package.path)
        local parent=source and source:gsub("\\","/"):match("^(.*)Mods/SynthesisAssist/Scripts/[^/]+$")
        path=parent and parent.."SynthesisAssist-resume"
    end
    return setmetatable({path=path},J)
end
local function readSlot(path)
    local f,err,code=io.open(path,"rb")
    if not f then
        if code==2 then return nil end
        return nil,tr("无法读取续做记录：", "Could not read the recovery record: ")..tostring(err)
    end
    local data=f:read(limit+1) or ""
    f:close()
    if #data>limit then return nil,tr("续做记录过大", "Recovery record is too large.") end
    local state=parse(data)
    local gen=tonumber(data:match("^SAJ1\t(%d+)\t"))
    return state,state==nil and tr("续做记录未完整写入", "Recovery record was only partially written.") or nil,gen
end
function J:load()
    if not self.path then return nil,tr("无法定位续做记录目录", "Could not locate the recovery directory.") end
    local best,issue,badGeneration
    for i=1,2 do
        local state,err,gen=readSlot(self.path.."."..i)
        if state and (not best or state.gen>best.gen) then best=state end
        if err then issue=err; badGeneration=math.max(badGeneration or 0,gen or math.maxinteger) end
    end
    if best and badGeneration and badGeneration>=best.gen then return nil,issue end
    if best then return best end
    return nil,issue
end
local function writeFile(path,mode,bytes)
    local f,err=io.open(path,mode)
    if not f then return nil,err end
    local ok,why=f:write(bytes)
    if ok then ok,why=f:flush() end
    local closed,detail=f:close()
    if not ok or not closed then return nil,why or detail or tr("写入失败", "Write failed.") end
    return true
end
-- An explicit discard clears the mod's receipt only. Use a fresh generation
-- so an older slot cannot silently become active again after a restart.
function J:discard()
    if not self.path then return nil,tr("无法定位续做记录目录", "Could not locate the recovery directory.") end
    local highest=0
    for i=1,2 do
        local f,why,code=io.open(self.path.."."..i,"rb")
        if f then
            local prefix=f:read(80) or ""
            f:close()
            highest=math.max(highest,tonumber(prefix:match("^SAJ1\t(%d+)\t")) or 0)
        elseif code~=2 then return nil,why end
    end
    if highest>=math.maxinteger-2 then return nil,tr("续做记录编号无效", "Invalid ID in recovery record.") end
    local empty={gen=highest+1,mode="cleanup",target="",copies=0,saveKey="",anchors={},registered={},rows={}}
    for _=1,2 do
        local ok,why=writeFile(self.path.."."..(empty.gen%2+1),"wb",makeBase(empty))
        if not ok then return nil,why end
        empty.gen=empty.gen+1
    end
    self.state=nil
    return true
end
local function inspect(state,raw,policy,store)
    local finished=safety.bindBuilds(policy,raw.monsters,raw)
    local report={enabled=false,completed=0,spent=0,uncertain=0,pending=0,changed=0,pairs={},held={},rebuilds={},retiredChildren={},
        total=state and #state.rows or 0,spentIds={},spentPairs={},heldPairs={},skippedPairs={},receipts={},text=""}
    if report.total==0 then
        report.text=tr("没有未完成的批次", "No unfinished batch.")
        return report
    end
    report.mode,report.target,report.copies,report.mixed=state.mode,state.target,state.copies,state.mixed
    local by,dead,births,consumed,bornSpecies={},{},{},{},{}
    local allDone,rebuilds,retired=true,{},{}
    for _,m in ipairs(raw.monsters) do by[m.id]=m end
    local function protect(r)
        if not (r.buildFinal or r.bridge) or state.damaged or by[r.a] or by[r.b] or
            (not r.guard and state.original and state.original[r.child]) or
            not ((raw.nativeRoster or raw.itemRoster) and raw.pairSession) then return end
        local proof=rebuildProof(r,by[r.child],policy.builds[r.buildSlot],raw,store,by,
            policy.buildCaps and policy.buildCaps[r.buildSlot])
        if proof and proof.retired then
            retired[proof.id]=true
        elseif proof then
            if rebuilds[r.buildSlot]~=nil then rebuilds[r.buildSlot]=false
            else rebuilds[r.buildSlot]=proof end
        end
    end
    for _,r in ipairs(state.guards) do protect(r) end
    for _,r in ipairs(state.rows) do
        if r.phase~="born" then allDone=false end
        if r.phase=="born" or r.phase=="submitting" or r.phase=="submitted" then
            dead[r.a],dead[r.b]=true,true
            if not by[r.a] and not by[r.b] then
                local child=by[r.child]
                if r.phase=="born" then
                    consumed[r.a],consumed[r.b]=true,true
                -- A matching submitted UID can be recovered after an automatic
                -- team assignment too. Never offer this child as a pending parent.
                elseif child and not state.anchors[r.child] and not (child.party and child.reserve)
                    and bornSignature(child)==r.signature then
                    consumed[r.a],consumed[r.b]=true,true
                    report.receipts[r.a]=child
                end
                -- A placement failure can happen after the native game has
                -- consumed the parents but before the archive is transferred.
                -- Protect only that receipt. Never restore a retry permission.
                if r.phase=="born" or r.phase=="submitted" and report.receipts[r.a] then protect(r) end
            end
        end
        if r.phase=="born" and r.child~="" then births[r.child]=r.identity end
        if r.phase=="born" or report.receipts[r.a] then bornSpecies[fields(r.signature)[1]]=true end
    end
    -- Collect every mismatch before exposing any original pairs. These are
    -- counts only: names, UIDs, save keys and talent keys stay out of logs.
    local mismatch={save=0,missing=0,changed=0,unregistered=0,offspring=0,returned=0}
    local species,plus,talents=0,0,0
    local function foreign()
        report.foreign=true
        report.mismatch=mismatch
        report.pairs,report.held,report.spentIds,report.spentPairs,report.heldPairs,report.receipts,report.skippedPairs={},{},{},{},{},{},{}
        print(("[SynthesisAssist] recovery mismatch pairs=%d save=%d missing=%d changed=%d species=%d plus=%d talents=%d unregistered=%d offspring=%d returned=%d\n"):format(
            report.total,mismatch.save,mismatch.missing,mismatch.changed,species,plus,talents,
            mismatch.unregistered,mismatch.offspring,mismatch.returned))
        report.text=tr("当前牧场与上次批次记录不同，无法续做。可按当前牧场重新搜索。", "The current paddock differs from the last batch. Search again using the current paddock.")
        return report
    end
    report.enabled=not allDone
    if state.saveKey~="" and tostring(raw.saveKey or "")~=state.saveKey then
        mismatch.save=1
        return foreign()
    end
    if allDone and not next(rebuilds) and not next(retired) then
        report.completed=report.total
        report.text=tr("这批配对已全部完成。", "All pairs in this batch are complete.")
        return report
    end
    -- Match the roster outside the requested pairs as well. Monster IDs in
    -- two files may coincide. Added recruits or XP earned since then are fine.
    local changed={}
    local function compare(id,identity)
        local live=stable(by[id])
        if live==identity or changed[id] then return end
        changed[id]=true
        mismatch.changed=mismatch.changed+1
        local expected,actual=fields(identity),fields(live)
        if expected[1]~=actual[1] then species=species+1 end
        if expected[2]~=actual[2] then plus=plus+1 end
        for i=3,math.max(#expected,#actual) do
            if expected[i]~=actual[i] then talents=talents+1; break end
        end
    end
    for id,identity in pairs(state.anchors) do
        if by[id] then
            compare(id,identity)
        elseif not dead[id] then
            -- A previously confirmed child can also be an anchor. Count a
            -- missing individual in one category without relaxing either test.
            if not births[id] or consumed[id] then mismatch.missing=mismatch.missing+1 end
        end
    end
    for id in pairs(state.registered) do
        if not raw.registered[id] then mismatch.unregistered=mismatch.unregistered+1 end
    end
    -- A separately confirmed batch may reuse a previous child. Its original
    -- receipt remains valid when a later, verified birth consumed that child.
    for id,identity in pairs(births) do
        if by[id] then
            compare(id,identity)
        elseif not consumed[id] then mismatch.offspring=mismatch.offspring+1 end
    end
    for _,r in ipairs(state.rows) do
        if r.phase=="born" and (by[r.a] or by[r.b]) then mismatch.returned=mismatch.returned+1 end
    end
    for _,count in pairs(mismatch) do if count>0 then return foreign() end end
    for id in pairs(retired) do
        report.held[id],report.retiredChildren[id]=true,true
    end
    for slot,proof in pairs(rebuilds) do
        if proof then
            report.held[proof.id],report.rebuilds[slot]=true,proof
            if proof.fresh then report.held[proof.parent]=true end
            if proof.bridge then
                for _,uid in ipairs({proof.bridge.uid,proof.bridge.via}) do
                    if by[uid] and stable(by[uid])==state.anchors[uid] then report.held[uid]=true end
                end
            end
        end
    end
    if allDone then
        report.completed=report.total
        report.text=tr("这批配对已全部完成。", "All pairs in this batch are complete.")
        return report
    end
    local originals={}
    for id,value in pairs(state.original or state.anchors) do
        local m=by[id]
        if m and not births[id] and stable(m)==value then originals[#originals+1]=m end
    end
    report.remainingOriginalStock=safety.stock(originals)
    local quota=safety.budget(report.remainingOriginalStock,policy)
    local function heldPair(r)
        -- A submitted parent may already have left the paddock. The original
        -- identity contains its species key, but no trusted current nickname.
        local function missingKind(id)
            if not by[id] and state.anchors[id] then return fields(state.anchors[id])[1] end
        end
        return {a=r.a,b=r.b,kindA=missingKind(r.a),kindB=missingKind(r.b)}
    end
    for _,r in ipairs(state.rows) do
        local a,b=by[r.a],by[r.b]
        -- Only the recorded child can qualify on a fresh F5 preview. Rebuild
        -- the decision from today's goals and Monsterpedia, not a saved waiver.
        local species=(r.wantedTarget or r.carrySkills or r.buildSlot) and fields(r.signature)[1] or nil
        local final=r.wantedFinal
        if r.wantedTarget and final==nil then
            -- Older records did not distinguish shared X births from other
            -- steps. A newly registered result cannot safely be replayed as
            -- an ordinary pair just because it dropped out of today's goals.
            final=policy.xGoals[species] or (not state.registered[species] and
                (raw.registered[species] or bornSpecies[species]))
        end
        local candidate={a=r.a,b=r.b,wantedTarget=r.wantedTarget,wantedFinal=final,
            buildSlot=r.buildSlot,buildRequired=r.buildRequired,buildFinal=r.buildFinal,seedStep=r.seedStep,
            buildTarget=r.buildSlot and policy.builds[r.buildSlot] and policy.builds[r.buildSlot].species,
            xRouteGoal=r.xRouteGoal,species=species,carrySkills=r.carrySkills}
        local rowPolicy=stepProof.optional(candidate) and policy or safety.forRow(policy,candidate)
        -- A route across species must be priced again under a full F6 scan.
        -- Neither an old UID nor a pending confirmation authorizes a replay.
        local goal=r.buildSlot and policy.builds[r.buildSlot]
        local active=not r.bridge and not (goal and goal.bridgeKind)
            and (not r.reworkToken or goal and goal.rework==r.reworkToken)
            and (not r.xFinal or rowPolicy.xUnlock) and
            batch.activeRoute(candidate,rowPolicy,raw.registered,bornSpecies) and
            a and b and safety.validBuildGain(policy,candidate,a,b)
        if r.buildSlot then
            active=active and r.buildKey==buildKey(policy.builds[r.buildSlot])
                and batch.validBuild(candidate,policy,r.buildRequired,finished)
            -- Legacy ST1 receipts remain readable, but have no evidence of
            -- the measurements or required talents. Replan them with F6.
            if r.seedStep then
                active=active and r.seedStats and r.seedStats==stepProof.measure(a,b)
                if active then
                    local fa,fb=batch.fingerprint(a),batch.fingerprint(b)
                    active=(fa==r.beforeA and fb==r.beforeB) or (fa==r.afterA and fb==r.afterB)
                end
            end
        end
        local phase=r.phase
        local safe=false
        if phase=="born" then
            report.completed=report.completed+1
        elseif phase=="submitting" or phase=="submitted" then
            if report.receipts[r.a] then
                report.completed=report.completed+1
            else
                report.uncertain=report.uncertain+1
                report.held[r.a],report.held[r.b]=true,true
            end
        elseif a and b then
            local fa,fb=batch.fingerprint(a),batch.fingerprint(b)
            if (phase=="spent" or phase=="allocating") and r.afterA==fa and r.afterB==fb then
                report.spent=report.spent+1
                report.spentIds[r.a],report.spentIds[r.b]=true,true
                safe=true
            elseif phase=="pending" then
                if active and safety.pair(a,b,rowPolicy,quota) then
                    report.pending=report.pending+1
                    if fa~=r.beforeA or fb~=r.beforeB then report.changed=report.changed+1 end
                    safe=true
                else report.changed=report.changed+1 end
            else
                report.uncertain=report.uncertain+1
                report.held[r.a],report.held[r.b]=true,true
            end
        else report.changed=report.changed+1 end
        if safe and active and safety.pair(a,b,rowPolicy,quota) then
            candidate.spent=phase~="pending"
            report.pairs[#report.pairs+1]=candidate
            if r.buildSlot then finished[r.buildSlot]=true end
        elseif phase~="born" and not report.receipts[r.a] and not report.held[r.a] then
            -- A changed fingerprint alone does not disqualify a pair. Count
            -- only parents that actually failed the current eligibility check.
            report.skippedPairs[#report.skippedPairs+1]={a=r.a,b=r.b}
            if r.buildSlot then
                report.routeNotice=tr("制作方案已变化，请重新搜索。","The build changed. Search again.")
            elseif not active and r.wantedTarget then
                report.routeNotice=tr("牧场已变化，请按 F6 重新搜索。","The roster changed. Press F6 to search again.")
            end
        end
        if report.spentIds[r.a] then report.spentPairs[#report.spentPairs+1]={a=r.a,b=r.b} end
        if report.held[r.a] then report.heldPairs[#report.heldPairs+1]=heldPair(r) end
    end
    if state.damaged then
        report.pairs,report.skippedPairs={},{}
        report.damaged=true
        local index=state.lastIndex or 1
        if state.rows[index] and state.rows[index].phase=="born" then index=index+1 end
        local ambiguous=state.rows[index]
        if ambiguous and not report.held[ambiguous.a] then
            report.held[ambiguous.a],report.held[ambiguous.b]=true,true
            report.heldPairs[#report.heldPairs+1]=heldPair(ambiguous)
        end
        report.text=tr("上次续做记录尾部不完整，请核对牧场后重新搜索。", "The last recovery record is incomplete. Check the paddock and search again.")
    else
        report.text=(tr("上次批次：已出生 %d 对，已加点待配 %d 对，待配 %d 对，待核实 %d 对", "Last batch: %d born, %d with points assigned awaiting synthesis, %d pending, %d to verify")):format(
            report.completed,report.spent,report.pending,report.uncertain)
        if report.changed>0 then report.text=report.text..(tr("；状态有变化 %d 对", ". Changed pairs: %d")):format(report.changed) end
        if report.routeNotice then report.text=report.text.."\n"..report.routeNotice end
        for _,item in ipairs({{tr("已加点", "Points assigned"),report.spentPairs},{tr("待核实", "Needs verification"),report.heldPairs}}) do
            if #item[2]>0 then
                local names={}
                for i=1,math.min(3,#item[2]) do
                    local p=item[2][i]
                    names[#names+1]="#"..p.a.." × #"..p.b
                end
                report.text=report.text.."\n"..item[1]..tr("：",": ")..table.concat(names,tr("、",", "))..
                    (#item[2]>#names and "…" or "")
            end
        end
        if state.mixed then report.text=report.text..tr("。包含不同目标，续做时按原亲本对以清牧场模式重算。", ". Multiple targets were found. On resume, the original pairs will be recalculated in paddock cleanup mode.") end
        if report.completed==#state.rows then
            report.enabled=false
            report.text=tr("这批配对已全部完成。", "All pairs in this batch are complete.")
        end
    end
    return report
end
function J:inspect(raw,settings,store)
    local policy,why=safety.copy(settings)
    if not policy then return nil,why end
    local state,err=self:load()
    if err then return nil,err end
    local report=inspect(state,raw,policy,store or self.store)
    for id in pairs(report.retiredChildren) do
        report.text=report.text.."\n"..tr("已锁亲本","Locked parents").." · #"..id
    end
    return report
end
function J:begin(job,raw,opts)
    opts=opts or {}
    local previous,err=self:load()
    if err then return nil,err end
    local report=inspect(previous,raw,job.policy,self.store)
    if opts.resuming and (not report.enabled or report.foreign or report.damaged) then
        return nil,tr("当前牧场无法续做该记录，请重新搜索", "Cannot resume this record with the current paddock. Search again.")
    end
    local reuse=report.enabled and not report.foreign
    local allowed,claimed,claimedSlots={},{},{}
    if opts.resuming then
        for _,r in ipairs(report.pairs) do
            allowed[r.a],allowed[r.b]=r,r
        end
    end
    local s={gen=(previous and previous.gen or 0)+1,seq=0,rows={},anchors={},registered={},
        mode=opts.mode or "",target=opts.target or "",copies=opts.copies or 0,saveKey=tostring(raw.saveKey or "")}
    for _,m in ipairs(raw.monsters) do s.anchors[m.id]=stable(m) end
    s.original=s.anchors
    if reuse then
        s.original={}
        local retained=previous.original or previous.anchors
        for id,value in pairs(s.anchors) do
            if value==retained[id] then s.original[id]=value end
        end
        for _,r in ipairs(previous.rows) do if r.child~="" then s.original[r.child]=nil end end
        if opts.resuming then
            local originalById={}
            for _,m in ipairs(raw.monsters) do originalById[m.id]=m end
            local context={stock=report.remainingOriginalStock,policy=job.policy,originalById=originalById}
            if #safety.limit(job.rows,context)~=#job.rows then return nil,tr("续做超过原批次技能预留余量", "Resuming would exceed the original talent reserve allowance.") end
        end
    end
    for id,v in pairs(raw.registered) do if v then s.registered[id]=true end end
    for _,r in ipairs(job.rows) do
        if opts.resuming then
            local old=allowed[r.a]
            -- A pinned route can relax numeric filters even without an X
            -- unlock. Keep that permission tied to the recorded child/goal.
            if not old or old~=allowed[r.b] or r.a==r.b or old.xRouteGoal~=r.xRouteGoal or old.buildSlot~=r.buildSlot or
                old.wantedTarget and (old.wantedTarget~=r.wantedTarget or old.species~=r.species) or
                (old.wantedFinal or old.xRouteGoal or r.policy.xUnlock) and
                (not r.policy.xUnlock or not old.wantedTarget or (old.wantedFinal==true)~=(r.wantedFinal==true)) then
                return nil,tr("续做配对已变化，请重新预览", "A recovery pairing changed. Preview it again.")
            end
            if old.buildSlot then
                local inherited={}
                for _,id in ipairs(r.skills) do inherited[id]=true end
                if r.species~=old.species or r.buildFinal~=old.buildFinal or r.seedStep~=old.seedStep or
                    not batch.validBuild(old,job.policy,inherited,{}) then
                    return nil,tr("制作方案已变化，请重新搜索。","The build changed. Search again.")
                end
            end
            if old.carrySkills then
                local inherited={}
                for _,id in ipairs(r.skills) do inherited[id]=true end
                for id in pairs(old.carrySkills) do
                    if r.species~=old.species or r.wantedTarget or not inherited[id] then
                        return nil,tr("续做配对已变化，请重新预览", "A recovery pairing changed. Preview it again.")
                    end
                end
                r.carrySkills=old.carrySkills
            end
        end
        if opts.resuming and report.spentIds[r.a] and (r.cost or 0)>0 then
            return nil,tr("该续做对已加过点，请按现有点数重新预览", "Points were already assigned for this pair. Preview again using its current points.")
        end
        if report.held[r.a] or report.held[r.b] or report.rebuilds[r.buildSlot] then
            return nil,tr("这只亲本上次提交或加点结果待核实", "Check the last submission or point allocation for this parent.")
        end
        claimed[r.a],claimed[r.b]=true,true
        if r.buildSlot then claimedSlots[r.buildSlot]=true end
        local paid=opts.resuming and report.spentIds[r.a]
        if paid then r.resumeSpent=true end
        s.rows[#s.rows+1]={a=r.a,b=r.b,beforeA=job.expected[r.a],beforeB=job.expected[r.b],
            afterA=paid and job.expected[r.a] or (r.after and r.after[r.a] or ""),
            afterB=paid and job.expected[r.b] or (r.after and r.after[r.b] or ""),
            signature=signature(r.species,r.skills,r.skillPoints),phase=paid and "spent" or "pending",child="",identity="",
            buildSlot=r.buildSlot,buildFinal=r.buildFinal,seedStep=r.seedStep,seedStats=r.seedStats,
            buildRequired=r.buildRequired,buildKey=buildKey(job.policy.builds[r.buildSlot]),
            wantedTarget=r.wantedTarget,xRouteGoal=r.xRouteGoal,wantedFinal=r.wantedFinal,carrySkills=r.carrySkills,
            xFinal=r.policy.xUnlock and not r.xRouteGoal and r.wantedFinal}
        if (r.reworkParent or r.reworkFresh) and raw.nativeRoster then
            local a,b,original,spare,via
            for _,m in ipairs(raw.monsters) do
                if m.id==r.a then a=m elseif m.id==r.b then b=m end
                if m.id==r.reworkFresh then original=m end
                if r.bridge and m.id==r.bridge.uid then spare=m end
                if r.bridge and m.id==r.bridge.via then via=m end
            end
            local goal=job.policy.builds[r.buildSlot]
            local valid=r.reworkFresh and not r.reworkParent and a and b and a.parents and b.parents
                and require("build_rework").matches(goal,original)
                and safety.freshOriginal(job.policy,r,a,b)==r.reworkFresh
            local trip=r.bridge
            if trip and not (require("build_rework").validBridge(goal,r) and a and b and a.parents and b.parents
                and spare and spare.kind==goal.species and not spare.completed
                and (not trip.via or via and via.kind==trip.viaKind and not via.completed)
                and (r.reworkParent==r.a and b or a).kind==(trip.mateKind or trip.kind)
                and math.type(trip.rank)=="integer" and require("synthesis_priorities").cap(trip.rank)) then
                return nil,tr("制作方案已变化，请重新搜索。","The build changed. Search again.")
            end
            if not (a and b and (r.buildFinal or trip) and (valid or not r.reworkFresh
                and (r.reworkParent==r.a or r.reworkParent==r.b)
                and require("build_rework").matches(goal,r.reworkParent==r.a and a or b))) then
                return nil,tr("制作方案已变化，请重新搜索。","The build changed. Search again.")
            end
            if a.parents and b.parents then
                local rec=s.rows[#s.rows]
                rec.reworkParent,rec.reworkToken=r.reworkParent or r.reworkFresh,goal.rework
                rec.reworkFresh=r.reworkFresh and true or nil
                rec.bridge=trip
                rec.pedigree=pedigree(a.kind,b.kind,a.parents[1],a.parents[2],b.parents[1],b.parents[2])
            end
        end
    end
    if reuse or next(report.rebuilds) or next(report.retiredChildren) then
        local function keep(r)
            local proof=report.rebuilds[r.buildSlot]
            return report.retiredChildren[r.child] or proof and proof.id==r.child
        end
        for _,r in ipairs(previous.rows) do
            -- A fresh selection supersedes an unstarted step in the same
            -- build slot. Keep all spent or uncertain rows for reconciliation.
            if (reuse or keep(r)) and not claimed[r.a] and not claimed[r.b] and
                not (claimedSlots[r.buildSlot] and r.phase=="pending" and not report.held[r.a]) then
                -- Carry the unfinished rows the player did not select on this
                -- confirmation, including uncertain submissions. Finished rows
                -- retain their receipt, never becoming candidates again.
                local born=report.receipts[r.a]
                if born then r.phase,r.child,r.identity="born",born.id,stable(born) end
                r.guard=not reuse
                if report.damaged and report.held[r.a] then r.phase="submitting" end
                if r.phase~="born" and (previous.mixed or previous.mode~=s.mode or previous.target~=s.target or
                    previous.copies~=s.copies) then s.mixed=true end
                s.rows[#s.rows+1]=r
            end
        end
        -- A past receipt must not increase the new batch's pair count,
        -- become an executable row or change its original stock allowance.
        for _,r in ipairs(previous.guards) do
            if keep(r) then s.rows[#s.rows+1]=r end
        end
    end
    if s.mixed then s.mode,s.target,s.copies="cleanup","",0 end
    local bytes=makeBase(s)
    if #bytes>limit then return nil,tr("续做记录超过容量限制", "Recovery record exceeds capacity.") end
    local destination=self.path.."."..(s.gen%2+1)
    local staging=destination..".tmp"
    local ok,why=writeFile(staging,"wb",bytes)
    if not ok then return nil,tr("无法保存本次确认：", "Could not save this confirmation: ")..tostring(why) end
    local verified,detail=readSlot(staging)
    if not verified or verified.damaged or verified.gen~=s.gen or verified.bytes~=#bytes then
        return nil,detail or tr("本次确认写入后未能校验", "Could not verify the saved confirmation.")
    end
    -- Replace the inactive slot only after a complete, readable write. The
    -- previous generation remains usable if the disk fills up mid-write.
    local removed,err,code=os.remove(destination)
    if removed or code==2 then removed,err=os.rename(staging,destination) end
    if not removed then return nil,tr("无法保存本次确认：", "Could not save this confirmation: ")..tostring(err) end
    s.bytes,self.state,self.file=#bytes,s,destination
    return true
end

-- Called only under the backup writer's lock when publishing the ZIP failed.
-- Never withdraw a journal that has seen a submission or an external write.
function J:withdrawUnstarted()
    local s=self.state
    if not s or s.seq~=0 then return false end
    local f=io.open(self.file,"rb")
    if not f then return false end
    local bytes=f:read(s.bytes+1)
    f:close()
    if bytes~=makeBase(s) or not os.remove(self.file) then return false end
    self.state,self.file=nil,nil
    return true
end

function J:event(index,phase,child,monster)
    local s=self.state
    if not s or not s.rows[index] or not phases[phase] then return nil,tr("续做记录状态无效", "Invalid recovery record state.") end
    local identity=monster and stable(monster) or ""
    local r=s.rows[index]
    local id=child or ""
    local payload=line("T",s.seq+1,index,phase,id,identity)
    local event=payload.."\t"..checksum(payload).."\n"
    local previous,why,code=io.open(self.path.."."..((s.gen+1)%2+1),"rb")
    if previous then
        local prefix=previous:read(80) or ""
        previous:close()
        local gen=tonumber(prefix:match("^SAJ1\t(%d+)\t"))
        if gen and gen>s.gen then return nil,tr("另一次批量确认已更新续做记录", "Another batch confirmation updated the recovery record.") end
    elseif code~=2 then return nil,why end
    local f,err=io.open(self.file,"r+b")
    if not f then return nil,tr("无法打开续做记录：", "Could not open the recovery record: ")..tostring(err) end
    local prefix=f:read(80) or ""
    local size=f:seek("end")
    if tonumber(prefix:match("^SAJ1\t(%d+)\t"))~=s.gen or size~=s.bytes or size+#event>limit then
        f:close()
        return nil,tr("续做记录已变化或容量不足", "Recovery record has changed or is full.")
    end
    local ok,why=f:write(event)
    if ok then ok,why=f:flush() end
    local closed,detail=f:close()
    if not ok or not closed then return nil,tr("续做记录写入失败：", "Could not write the recovery record: ")..tostring(why or detail) end
    s.bytes=size+#event
    s.seq=s.seq+1
    r.phase,r.child,r.identity=phase,id,identity
    return true
end
return J
