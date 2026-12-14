local tr = require("synth_locale").t
-- Local write-ahead record for confirmed batches. A fresh confirmation writes
-- an inactive slot completely before it supersedes the previous generation.
-- During execution only a short checksummed event is appended at each boundary.
local batch=require("batch")
local safety=require("parent_policy")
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
local function makeBase(state)
    local lines={line("SAJ1",state.gen,state.mode,state.target,state.copies,state.saveKey,state.mixed and 1 or 0)}
    if state.original then
        lines[#lines+1]=line("V")
        for id,value in pairs(state.original) do lines[#lines+1]=line("O",id,value) end
    end
    for id,value in pairs(state.anchors) do lines[#lines+1]=line("M",id,value) end
    for id in pairs(state.registered) do lines[#lines+1]=line("K",id) end
    for _,r in ipairs(state.rows) do
        local row=line("R",r.a,r.b,r.beforeA,r.beforeB,r.afterA,r.afterB,r.signature,r.phase,r.child,r.identity,r.wantedTarget or "")
        -- Ordinary SAJ1 rows are unchanged. Only an enhancement promise
        -- requires the extra field, so older builds cannot ignore it on F5.
        if r.carrySkills and next(r.carrySkills) then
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
    local s={anchors={},registered={},rows={},seq=0}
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
        elseif v[1]=="R" and (#v==11 or #v==12 or #v==13) and phases[v[9]] and v[2]~=v[3] then
            local carry
            if v[13] then
                local listed,ids,child={},fields(v[13]),fields(v[8])
                if v[12]~="" or not child[1] or child[1]=="" or #ids<1 or #ids>3 then return nil end
                for i=2,#child do listed[fields(child[i])[1]]=true end
                carry={}
                for _,id in ipairs(ids) do
                    if id=="" or carry[id] or not listed[id] then return nil end
                    carry[id]=true
                end
            end
            s.rows[#s.rows+1]={a=v[2],b=v[3],beforeA=v[4],beforeB=v[5],afterA=v[6],afterB=v[7],
                signature=v[8],phase=v[9],child=v[10],identity=v[11],wantedTarget=v[12]~="" and v[12] or nil,carrySkills=carry}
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
local function inspect(state,raw,policy)
    local report={enabled=false,completed=0,spent=0,uncertain=0,pending=0,changed=0,pairs={},held={},
        total=state and #state.rows or 0,spentIds={},spentPairs={},heldPairs={},skippedPairs={},receipts={},text=""}
    if report.total==0 then
        report.text=tr("没有未完成的批次", "No unfinished batch.")
        return report
    end
    report.mode,report.target,report.copies,report.mixed=state.mode,state.target,state.copies,state.mixed
    local by,dead,births,consumed={},{},{},{}
    local allDone=true
    for _,m in ipairs(raw.monsters) do by[m.id]=m end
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
            end
        end
        if r.phase=="born" and r.child~="" then births[r.child]=r.identity end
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
    if allDone then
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
        local rowPolicy=safety.forRow(policy,r)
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
                if safety.pair(a,b,rowPolicy,quota) then
                    report.pending=report.pending+1
                    if fa~=r.beforeA or fb~=r.beforeB then report.changed=report.changed+1 end
                    safe=true
                else report.changed=report.changed+1 end
            else
                report.uncertain=report.uncertain+1
                report.held[r.a],report.held[r.b]=true,true
            end
        else report.changed=report.changed+1 end
        if safe and safety.pair(a,b,rowPolicy,quota) then
            report.pairs[#report.pairs+1]={a=r.a,b=r.b,spent=phase~="pending",wantedTarget=r.wantedTarget,
                species=(r.wantedTarget or r.carrySkills) and fields(r.signature)[1] or nil,carrySkills=r.carrySkills}
        elseif phase~="born" and not report.receipts[r.a] and not report.held[r.a] then
            -- A changed fingerprint alone does not disqualify a pair. Count
            -- only parents that actually failed the current eligibility check.
            report.skippedPairs[#report.skippedPairs+1]={a=r.a,b=r.b}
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
function J:inspect(raw,settings)
    local policy,why=safety.copy(settings)
    if not policy then return nil,why end
    local state,err=self:load()
    if err then return nil,err end
    return inspect(state,raw,policy)
end
function J:begin(job,raw,opts)
    opts=opts or {}
    local previous,err=self:load()
    if err then return nil,err end
    local report=inspect(previous,raw,job.policy)
    if opts.resuming and (not report.enabled or report.foreign or report.damaged) then
        return nil,tr("当前牧场无法续做该记录，请重新搜索", "Cannot resume this record with the current paddock. Search again.")
    end
    local reuse=report.enabled and not report.foreign
    local allowed,claimed={},{}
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
            if not old or old~=allowed[r.b] or r.a==r.b then
                return nil,tr("续做配对已变化，请重新预览", "A recovery pairing changed. Preview it again.")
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
        if reuse and (report.held[r.a] or report.held[r.b]) then return nil,tr("这只亲本上次提交或加点结果待核实", "Check the last submission or point allocation for this parent.") end
        claimed[r.a],claimed[r.b]=true,true
        local paid=opts.resuming and report.spentIds[r.a]
        if paid then r.resumeSpent=true end
        s.rows[#s.rows+1]={a=r.a,b=r.b,beforeA=job.expected[r.a],beforeB=job.expected[r.b],
            afterA=paid and job.expected[r.a] or (r.after and r.after[r.a] or ""),
            afterB=paid and job.expected[r.b] or (r.after and r.after[r.b] or ""),
            signature=signature(r.species,r.skills,r.skillPoints),phase=paid and "spent" or "pending",child="",identity="",
            wantedTarget=r.wantedTarget,carrySkills=r.carrySkills}
    end
    if reuse then
        for _,r in ipairs(previous.rows) do
            if not claimed[r.a] and not claimed[r.b] then
                -- Carry the unfinished rows the player did not select on this
                -- confirmation, including uncertain submissions. Finished rows
                -- retain their receipt, never becoming candidates again.
                local born=report.receipts[r.a]
                if born then r.phase,r.child,r.identity="born",born.id,stable(born) end
                if report.damaged and report.held[r.a] then r.phase="submitting" end
                if r.phase~="born" and (previous.mixed or previous.mode~=s.mode or previous.target~=s.target or
                    previous.copies~=s.copies) then s.mixed=true end
                s.rows[#s.rows+1]=r
            end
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
