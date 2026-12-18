-- All workshop searches start unapproved. Background HUD pricing uses
-- its own read-only entry point and cannot enter this effect table.
local M={}
local modes={
    manual={archive=true,train=true},
    build={archive=true,train=true,buildOnly=true},
    plan={archive=true,buildOnly=true},
    lineage={archive=true},
    resume={archive=true,resume=true},
    passive={}
}

-- Reject a missing or unexpected payload before closing a live view.
function M.mode(name,data)
    local mode=assert(modes[name],"Unknown workshop search")
    if name=="passive" then
        assert(data and data.raw and data.report,"Missing birth receipt")
    elseif name=="lineage" then
        assert(data and data.id and data.raw,"Missing lineage preview")
    else
        assert(data==nil,"Unexpected workshop payload")
    end
    return mode
end

-- The first workshop visit can already contain a viable custom graduate.
-- Resolve its stat range before the normal, single archive/training pass.
-- Routes without a possible living match stay in the regular pair search.
function M.preflight(mode,raw,p,settings)
    if (mode~=modes.manual and mode~=modes.build and mode~=modes.plan)
        or not settings.monsterConsent or not raw.nativeRoster or not raw.pairSession
        or not p.buildMaxPlus or p.buildSeedMode~="best" or p.onlyTwoSkills then return end
    local candidates={}
    for slot,b in pairs(p.builds or {}) do
        local cap=p.buildCaps and p.buildCaps[slot]
        if cap and b.focus and not b.rework and not require("build_seed_band").reference(p,slot) then
            for _,m in ipairs(raw.monsters) do
                if m.kind==b.species and m.plus==cap.cap and not m.completed and not m.completionRemoved
                    and require("build_peak").check(p,slot,m).met then
                    candidates[slot]=b
                    break
                end
            end
        end
    end
    if not next(candidates) then return end
    local subset=setmetatable({builds=candidates},{__index=p})
    return {raw=raw,input={parentContext={policy=subset}},warmup=mode,prefsGeneration=settings.generation}
end

return M
