-- Back up the most recent on-disk save before a confirmed batch may spend points.
local tr=require("synth_locale").t
local M={}
local binding
local function call(request)
    if not binding then
        local script=package.searchpath("batch_backup",package.path)
        local dll=script and script:gsub("[^/\\]+$","synthesis_backup.dll")
        if not dll then return nil,"storage" end
        local why
        binding,why=package.loadlib(dll,"synthesis_backup")
        if not binding then
            print("[SynthesisAssist] Backup helper: "..tostring(why).."\n")
            return nil,"storage"
        end
    end
    local ok,result,why=pcall(binding,request)
    if not ok then return nil,"storage" end
    return result,why
end
local function message(code)
    if code=="missing" then
        return tr("找不到完整的本机游戏存档。请先在游戏中存档，再开始批量合成。","No complete local save was found. Save in game before starting a batch.")
    elseif code=="profile" then
        return tr("无法确认当前 Steam 账号的存档。请核对当前登录账号后再试。","Could not identify the current Steam profile's save. Check the signed-in account and try again.")
    elseif code=="busy" then
        return tr("存档正在写入或暂时无法读取。请等游戏保存完毕后重试。","The save changed or could not be read. Wait for the game to finish saving and try again.")
    elseif code=="locked" then
        return tr("另一个批次正在使用备份。请等该批次结束后再试。","Another batch is using the backup. Wait for it to finish and try again.")
    elseif code=="receipt" then
        return tr("无法写入合成记录。请检查磁盘空间与备份目录，再查看「上次批次」。","Could not write the batch history. Check disk space and the backup folder, then review the last batch.")
    end
    return tr("无法写入或核对存档备份。请检查磁盘空间与备份目录，然后重试。","Could not write or verify the save backup. Check disk space and the backup folder, then try again.")
end
local function field(value)
    local s=tostring(value or ""):gsub("[%%\0-\31\127]",function(c) return ("%%%02X"):format(c:byte()) end)
    if s:match("^[=+@%-]") then return "'"..s end
    return s
end
local function line(...)
    local out={}
    for i=1,select("#",...) do out[i]=field(select(i,...)) end
    return table.concat(out,"\t")
end
local function label(dictionary,id)
    local entry=dictionary and dictionary[id]
    return entry and entry.name or id
end
local function plan(job,raw,db)
    local parents={}
    for _,m in ipairs(raw.monsters) do parents[m.id]=m end
    local rows={line("pairs",#job.rows)}
    for i,r in ipairs(job.rows) do
        rows[#rows+1]=line("pair",i,r.a,r.b,r.species,label(db.species,r.species),r.cost or 0)
        for _,id in ipairs({r.a,r.b}) do
            local m=assert(parents[id],"confirmed parent missing from snapshot")
            rows[#rows+1]=line("parent",i,id,m.kind,label(db.species,m.kind),m.nickname,m.level,m.plus,m.unspent)
            for _,t in ipairs(m.skills or {}) do
                rows[#rows+1]=line("parent_talent",i,id,t.id,label(db.skills,t.id),t.points)
            end
            local allocation=(r.allocation or {})[id]
            for _,t in ipairs(allocation and allocation.skills or {}) do
                if t.add>0 then rows[#rows+1]=line("invest",i,id,t.id,label(db.skills,t.id),t.add) end
            end
        end
        for slot,id in ipairs(r.skills) do
            rows[#rows+1]=line("inherit",i,id,label(db.skills,id),r.skillPoints[slot])
        end
    end
    return table.concat(rows,"\n").."\n"
end
function M.journal(recovery,db,backend)
    local request=backend or call
    local proxy={id=nil}
    function proxy:begin(job,raw,options)
        local historyOnly=options and options.autoBackup==false
        local id,err=request((historyOnly and "history\n" or "stage\n")..plan(job,raw,db))
        if not id then return nil,message(historyOnly and err~="locked" and "receipt" or err) end
        local called,saved,why=pcall(recovery.begin,recovery,job,raw,options)
        if not called or not saved then
            request("abort\n"..id)
            if not called then error(saved) end
            return nil,why
        end
        local published,ok,reason=pcall(request,"publish\n"..id)
        if not published or not ok then
            local rolledBack,withdrawn=pcall(recovery.withdrawUnstarted,recovery)
            request("abort\n"..id)
            local detail=message(historyOnly and "receipt" or reason)
            if not rolledBack or not withdrawn then detail=detail.."\n"..message("receipt") end
            return nil,detail
        end
        self.id=id
        return true
    end
    function proxy:event(index,phase,child,monster)
        local saved,why=recovery:event(index,phase,child,monster)
        -- Capture a verified birth even if writing the resumable journal failed.
        if not saved and phase~="born" then return nil,why end
        local record=line("event",index,phase,child,monster and monster.kind,
            monster and label(db.species,monster.kind))
        local ok,err=request("event\n"..self.id.."\n"..record)
        if not ok then return nil,message(err) end
        return saved,why
    end
    function proxy:finish(status,detail)
        if not self.id then return true end
        local id=self.id
        self.id=nil
        local ok,err=request("finish\n"..id.."\n"..line("end",status,detail))
        if not ok then return nil,message(err) end
        return true
    end
    return proxy
end
return M
