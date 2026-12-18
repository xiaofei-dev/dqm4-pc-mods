-- Shared by the workshop planner and the field checklist. Match real
-- individuals before either caller asks for additional recruits.
local function has(m,tree)
    for _,skill in ipairs(m.skills or {}) do
        if skill==tree or type(skill)=="table" and skill.id==tree then return true end
    end
end

local function coverage(job,m)
    local n=0
    for _,tree in ipairs(job.skills) do
        if not job.owned[tree] and has(m,tree) then n=n+1 end
    end
    return n
end

-- Count a sibling's donor as an optional role, never an extra body.
-- Total roles remain bounded by the four active slots. Body coverage
-- wins before route feasibility, surviving ownership and stable UID.
local function better(a,b,n)
    if not b or a.score~=b.score then return not b or a.score>b.score end
    a.tied,b.tied=true,true
    if a.route~=b.route then return a.route>b.route end
    if a.kept~=b.kept then return a.kept>b.kept end
    for i=1,n do
        if a[i]~=b[i] then
            if not a[i] or not b[i] then return a[i]~=nil end
            return (a[i].id or "")<(b[i].id or "")
        end
    end
end

local function solve(jobs,free,donors,owners)
    local best={[0]={score=0,route=0,kept=0}}
    local n=#jobs+#donors
    local last=(1<<n)-1
    for _,m in ipairs(free) do
        local gains
        for i,job in ipairs(jobs) do
            if not m.completed and not job.pending and m.kind==job.kind then
                gains=gains or {}
                -- Bodies first, then requested talents, then levels.
                gains[i]=100000+coverage(job,m)*1000+m.level
            end
        end
        for i,options in ipairs(donors) do
            if options[m.id] then
                gains=gains or {}
                gains[#jobs+i]=options[m.id]
            end
        end
        if gains then
            -- Descending masks ensure this individual is spent once.
            for mask=last-1,0,-1 do
                local prev=best[mask]
                if prev then
                    for i=1,n do
                        local bit=1<<(i-1)
                        if gains[i] and mask&bit==0 then
                            local key=mask|bit
                            local score=prev.score+(jobs[i] and gains[i] or 0)
                            if not best[key] or score>=best[key].score then
                                local kept=owners and jobs[i] and owners[m.id]==jobs[i].slot
                                local nextMatch={score=score,route=prev.route+(jobs[i] and 0 or gains[i]),
                                    kept=prev.kept+(kept and 1 or 0),tied=prev.tied}
                                for j=1,n do nextMatch[j]=prev[j] end
                                nextMatch[i]=m
                                if better(nextMatch,best[key],n) then best[key]=nextMatch end
                            end
                        end
                    end
                end
            end
        end
    end
    local result=best[0]
    for mask=1,last do
        if best[mask] and better(best[mask],result,n) then result=best[mask] end
    end
    return result
end

-- Price alternatives only when the optimal body match actually tied.
local function assignBodies(jobs,free,alternatives,owners)
    local result=solve(jobs,free,{},owners)
    if result.tied and alternatives and #jobs<4 then
        local donors=alternatives(result)
        if donors[1] then return solve(jobs,free,donors,owners) end
    end
    return result
end

return {has=has,coverage=coverage,assignBodies=assignBodies}
