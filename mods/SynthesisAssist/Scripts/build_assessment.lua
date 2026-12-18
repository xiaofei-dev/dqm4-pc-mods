-- Read-only facts for a living body after the roster's individual,
-- species and talent checks. A breeding match says nothing about the
-- observed six stats, the price of finishing or an existing archive.
local peak=require("build_peak")
local growth=require("build_growth")
local budget=require("build_seed_mode")
local band=require("build_seed_band")
local M={}

function M.budgeted(p)
    return p.buildMaxPlus and (p.buildSeedMode=="strict" or p.buildSeedMode=="best")
end

function M.facts(p,slot,m,check)
    local c=check or peak.check(p,slot,m)
    if not c then return end
    local f={breedingMatch=c.met,traitsMatch=c.nature and c.size,
        secondaryMet=c.secondaryMet,archived=m.completed==true,budgetKnown=false}
    if c.score~=nil then f.primaryMet=c.score>=c.goal end
    if c.cap and m.plus then f.enhancementMet=m.plus==c.cap end
    local t,estimated
    if c.met then t,estimated=growth.reworkTarget(m,p,slot) end
    if t then f.currentCapped=t.currentCapped
    elseif m.baseStats then f.currentCapped=growth.currentCapped(growth.current(m,p,slot)) end
    if f.currentCapped then f.currentFull=f.currentCapped==6 end
    if not f.traitsMatch or m.level and m.level<100 then f.trainingRemaining=true
    elseif m.level==100 and f.currentFull~=nil then f.trainingRemaining=not f.currentFull end
    if not t then return f end
    local count,largest,total=budget.count(t.rows)
    if not total or total~=t.seedTotal then return f end
    f.budgetKnown,f.seedTotal,f.estimated=true,total,estimated==true
    f.budgetMet=band.accepts(p,slot,total,count,largest)
    -- Only a known price for the immediate adjustment can support a
    -- training task when the unadjusted projection exceeds the budget.
    f.immediateSeedTotal=t.immediateSeedTotal
    return f
end

-- Keep existing archives and the legacy breeding-only policy. On a live
-- budgeted scan, a missing projection grants neither completion nor
-- permission to replace the individual with another birth.
function M.admission(p,slot,m,f)
    if not f.breedingMatch then return "unmatched" end
    if f.archived then return "archived" end
    local b=p.builds[slot]
    if M.budgeted(p) then
        if not f.budgetKnown then return "pending" end
        if budget.stages(p,b) and not f.budgetMet then
            -- A nonmatching exclusion cannot turn the same Lv.1 training
            -- task into another breeding step. No item is authorized here.
            if m.level==1 and f.immediateSeedTotal and
                (f.immediateSeedTotal==0 or p.buildSeedMode=="best" and band.accepts(p,slot,f.immediateSeedTotal)) then
                return "admit"
            end
            return "over"
        end
    end
    return "admit"
end

return M
