local tr=require("synth_locale").t
local search = require("pair_search")
local M = {perPage=3}

local nextMode={all="upgrades",upgrades="graduates",graduates="all",manual="all"}

-- A graduate appearing on a child is a gain when neither consumed parent
-- carried that tree. Retaining an existing copy does not qualify the row.
local function gainsGraduate(scan,row)
    for _,tree in ipairs(row.graduates or {}) do
        local present=false
        for _,id in ipairs({row.a,row.b}) do
            for _,s in ipairs(scan.byId[id].skills) do
                if s.id==tree then present=true end
            end
        end
        if not present then return true end
    end
    return false
end

local function matches(scan,row,mode)
    if mode=="builds" then return row.buildSlot~=nil end
    if mode=="upgrades" then return #(row.upgrades or {})>0 end
    if mode=="graduates" then return gainsGraduate(scan,row) end
    return true
end

local function indexRows(s,rows)
    s.byParent,s.order={},{}
    for i,row in ipairs(rows) do s.byParent[row.a],s.order[row.a]=row,i end
    s.rows=rows
    -- Mark excluded cleanup rows that still cannot be included on their
    -- own. A user can include them again after selecting their owner.
    local policy=s.scan.policy
    if policy and policy.buildFallback then
        local trial={table.unpack(rows)}
        for _,row in ipairs(s.base) do
            if not row.buildSlot and not s.byParent[row.a] then trial[#trial+1]=row end
        end
        s.materialHolds=require("build_seed_step").fallbackConflicts(policy,trial)
    end
end

function M.restore(scan,base,rows)
    local s={scan=scan,base=base,mode="all",cursor=1,held={},excluded={}}
    indexRows(s,rows)
    for _,row in ipairs(base) do if not s.byParent[row.a] then s.held[row.a]=true end end
    return s
end

function M.new(scan,base)
    local rows=base
    if (scan.withheld or 0)>0 and #base>0 then
        local err
        rows,err=search.subset(scan,base)
        if not rows then return nil,err end
    end
    return M.restore(scan,base,rows)
end

function M.page(s)
    return (s.cursor-1)//M.perPage+1
end

function M.change(s,action)
    local n=#s.base
    if action=="up" or action=="down" then
        if n>0 then s.cursor=(s.cursor-1+(action=="up" and -1 or 1))%n+1 end
        return true
    end
    if action=="page" then
        local count=math.max(1,(n+M.perPage-1)//M.perPage)
        s.cursor=(M.page(s)%count)*M.perPage+1
        return true
    end
    local mode=action=="filter" and nextMode[s.mode] or action
    if mode~="toggle" and mode~="all" and mode~="upgrades" and mode~="graduates" and mode~="builds" then return nil,tr("未知的筛选项","Unknown filter.") end
    -- Filters and the End key must never silently re-enable a pair removed
    -- in review. Only an explicit Select all or Include clears that choice.
    -- Stage edits until inheritance and reserve checks succeed.
    local excluded,requested={},{}
    if action~="all" then
        for id in pairs(s.excluded) do excluded[id]=true end
    end
    for i,row in ipairs(s.base) do
        local selected
        if mode=="toggle" then
            selected=s.byParent[row.a]~=nil
            if i==s.cursor then
                selected=not selected
                if not selected then excluded[row.a]=true end
            end
        else selected=not excluded[row.a] and matches(s.scan,row,mode) end
        if selected then requested[#requested+1]=row end
    end
    if mode=="toggle" then mode="manual" end
    local held={}
    local rows
    while true do
        local err
        rows,err=search.subset(s.scan,requested)
        if not rows then return nil,err end
        local keep,returned={},{}
        for _,row in ipairs(rows) do
            returned[row.a]=true
            if matches(s.scan,row,mode) then keep[#keep+1]=row end
        end
        for _,row in ipairs(requested) do if not returned[row.a] then held[row.a]=true end end
        if #keep==#rows then break end
        -- A changed set of available parents can change inheritance priorities.
        -- Check the final preview against the advertised filter before enabling F9.
        requested=keep
    end
    indexRows(s,rows)
    s.buildOnly=mode=="builds" or nil
    if mode=="builds" then
        mode="manual"
        for i,row in ipairs(s.base) do if s.byParent[row.a] then s.cursor=i;break end end
    end
    if action=="toggle" and s.base[s.cursor] then
        local id=s.base[s.cursor].a
        if s.byParent[id] then excluded[id]=nil end
    end
    s.mode,s.held,s.excluded=mode,held,excluded
    return true
end

return M
