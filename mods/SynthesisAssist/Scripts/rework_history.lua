-- A diagnostic ledger, never an authorization source. Log only a verified
-- individual on a foreground scan or a confirmed handoff. Do not perform
-- disk I/O from the field ticker or hold references to a live game roster.
local M={}
local last={}
local function capture(path,p,slot,m,transfer)
    local b=p.builds[slot]
    if not (b and m and m.completed and not m.completionUnverified and m.kind==(b.bridgeKind or b.species)
        and m.completionToken and m.baseStats and (m.level==1 or m.level==100)
        and (transfer or b.rework==m.completionToken)) then return end
    local g=require("build_growth")
    local t,best,actual=nil,b.bridgeKind and b.reworkBest
    if not b.bridgeKind then
        local forecast,_,prior=g.reworkTarget(m,p,slot)
        t,best,actual=forecast,prior,g.current(m,p,slot)
    end
    local step=transfer and (transfer.bridge or type(transfer.reworkProgress)=="table" and transfer.reworkProgress)
    local function stat(row) return row and row.seedTotal or "-" end
    local event=transfer and "birth" or "scan"
    if b.bridgeKind then event="bridge-"..event end
    local line=table.concat({event,slot,m.id,m.completionToken,
        transfer and transfer.reworkToken or "-",m.level,m.plus or "-",m.size or "-",m.personality or "-",
        b.focus or "-",b.secondary or "-",table.concat(m.baseStats,","),
        stat(actual),stat(t),best or "-",step and step.before or "-",step and step.after or "-"},"\t")
    if line==last[slot] or line:find("[\r\n]") then return end
    local f=io.open(path..".rework.tsv","ab")
    if not f then return end
    local n=f:seek("end")
    local ok
    if n and n<2*1024*1024 then
        if n==0 then
            f:write("event\tslot\tid\ttoken\tprevious\tlevel\tplus\tsize\tnature\tprimary\tsecondary\tbase_stats\tcurrent_seeds\ttarget_seeds\tbest\tbefore\tplan\n")
        end
        ok=f:write(line,"\n")
    end
    if f:close() and ok then last[slot]=line end
end

function M.birth(prefs,p,slot,m,transfer)
    if prefs.path then pcall(capture,prefs.path,p,slot,m,transfer) end
end
function M.scan(prefs,p,raw)
    if not (prefs.path and p and p.reworkItems and raw and raw.pairSession) then return end
    for _,m in ipairs(raw.monsters) do
        if m.completed and (m.level==1 or m.level==100) then
            local slot=require("build_rework").slot(p.builds,m)
            if slot then pcall(capture,prefs.path,p,slot,m) end
        end
    end
end
return M
