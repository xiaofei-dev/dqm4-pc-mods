-- Compare the delivered plans, reservations, task rows and accepted batches.
-- Never serialize live cache entries, object addresses, times or callback counts.
package.path=scripts.."/?.lua;"..package.path

-- Sort key encodings, including numeric positions. Swapping two list members
-- still changes the result. A missing value differs from false and from {}.
local function encode(x)
    local t=type(x)
    if t=="string" then return string.format("%q",x) end
    if t=="boolean" or t=="number" then return tostring(x) end
    assert(t=="table","unexpected value in comparison: "..t)
    local parts={}
    for k,v in pairs(x) do parts[#parts+1]=encode(k).."="..encode(v) end
    table.sort(parts)
    return "{"..table.concat(parts,",").."}"
end

local function pick(x,keys)
    local result={}
    for key in keys:gmatch("%S+") do result[key]=x[key] end
    return result
end

local function project(entries,keys)
    local result={}
    for key,x in pairs(entries or {}) do result[key]=pick(x,keys) end
    return result
end

local function pairsOf(rows)
    return project(rows,[[
        a b species plus skills skillPoints spend allocation cost after graduates
        wantedTarget wantedFinal xRouteGoal buildSlot buildTarget buildFinal
        buildRequired carrySkills reworkParent upgradeCount
    ]])
end

local function routes(route)
    if not route then return end
    return {
        held=route.held, blocked=route.blocked, rows=pairsOf(route.rows),
        goals=project(route.goals,[[
            manual state ready proposed remaining missing held needs shared
            unresolved blockers finishedLineage familyReserves singleReserve treeLocked
        ]])
    }
end

local function locks(p)
    return p and pick(p,"xGoals treeLocks blockedParents buildLocks buildAnchors thresholds")
end

local function scan(s,rows)
    local context=s.input and s.input.parentContext
    return encode({
        rows=pairsOf(rows), withheld=s.withheld, wanted=s.wanted,
        routes=routes(s.wantedRoute), locks=locks(s.policy or context and context.policy),
        builds=project(s.buildReport,"status body needsScan strict slot finished")
    })
end

local function tasks(items)
    return project(items,"kind count mode uid threshold mole source target action reason location")
end

if group=="routes" or group=="fieldplay" then
    local tracker=require("scout_tracker")
    local tick=tracker.tick
    local display,observed
    function tracker.tick(...)
        local overlay=package.loaded.scout_overlay
        if overlay and overlay~=observed then
            observed=overlay
            local show,close=overlay.show,overlay.close
            function overlay.show(view,model,...)
                display=model
                return show(view,model,...)
            end
            function overlay.close(...)
                display=nil
                return close(...)
            end
        end
        local result=table.pack(tick(...))
        capture("hud",encode(display and {items=tasks(display.items),note=display.note} or false))
        return table.unpack(result,1,result.n)
    end
    if group=="routes" then
        local field=require("scout_tasks")
        local sections=field.sections
        function field.sections(raw,db,targets,route,dlc,claims)
            local result=sections(raw,db,targets,route,dlc,claims)
            local groups={}
            for i,section in ipairs(result) do
                groups[i]={target=section.portraitKind,items=tasks(section.members)}
            end
            capture("reservations",encode({
                route=routes(route),locks=locks(route.scoutPolicy),
                owners=claims and claims.owners,groups=groups,targets=targets
            }))
            return result
        end
    end
end

if group~="fieldplay" then
    local search=require("pair_search")
    local step=search.step
    function search.step(s,...)
        local done,result=step(s,...)
        if done then
            local active=s.preparedScope
            capture("plan",scan(active and active.scan or s,result),#result)
            if active then capture("selected",encode(pairsOf(active.rows))) end
        end
        return done,result
    end
    local selection=require("selection_scope")
    local change=selection.change
    function selection.change(scope,...)
        local ok,why=change(scope,...)
        if ok then
            capture("edit",encode({rows=pairsOf(scope.rows),held=scope.held,excluded=scope.excluded}))
        end
        return ok,why
    end
    local batch=require("batch")
    local confirm=batch.confirm
    function batch.confirm(job,...)
        local ok,why=confirm(job,...)
        if ok then
            capture("confirmed",encode({
                rows=pairsOf(job.rows),favorites=job.favorites,quota=job.quota
            }),#job.rows)
        end
        return ok,why
    end
end
