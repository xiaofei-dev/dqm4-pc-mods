-- Project workshop results into read-only field advice. Merge all four
-- slots as one publication. A mismatched recipe or parent invalidates the
-- proposed update without modifying the previously published checklist.
local recipe=require("build_recipe")
local M={}

local function talents(pair)
    return pair.skills and {table.unpack(pair.skills)}
end

-- A rejected offer is a scan result, not a new route or an instruction
-- to retry the same birth. Keep no native preview or persistent lock.
function M.rejection(b,r)
    local status=require("synth_locale").t("待核对","To verify")
    local detail=require("synth_locale").t("无法核对要继承的技能和点数。请重新检查配对。","Could not verify the inherited talents and points. Review the pairing again.")
    return {request=b.fresh,body=r.body,short=status,status=status,detail=detail,note=detail,
        retryNotice=true,seedRejected=true,seedRoute=true}
end

-- Carry the workshop's rejection through a relabel or field refresh of
-- this pair. Never retain the donor pool, recipe holds or native preview.
function M.checkedCondition(report)
    return {body=report.body,condition=report.condition,replacement=report.replacement,training=report.training,
        rejectedGuide=report.rejectedGuide or report.guide and report.guide.incompatible}
end

-- A new copy may use an ordinary free parent. Retain only the checked
-- task values, never a native offer, identity lock or permission to breed.
function M.newCopy(b,r)
    if not (b and b.fresh and not b.rework and r and (r.cross or r.progress))
        or r.request and r.request~=b.fresh or r.finished or r.missingSkills then return end
    local pair=r.pair
    return {request=b.fresh,body=r.body,cross=r.cross,progress=r.progress,training=r.training,
        pair=pair and {a=pair.a,b=pair.b,species=pair.species,final=pair.final},
        detail=r.detail,status=r.status}
end

-- Repricing a reserve conflict needs the two verified parents and the
-- original native talent pools. Field snapshots omit the upgrade index.
function M.seedReceipt(b,r)
    if not (b and r) or r.request and r.request~=b.fresh then return end
    local task=r.seedTask
    local loss=r.seedLoss or task and task.seedLoss
    if loss and loss.a and loss.b and loss.a~=loss.b then
        return {request=b.fresh,seedLoss=loss,materials={loss.a,loss.b}}
    end
    if not task or not (task.seedInput or task.uid and task.threshold) then return end
    local language=require("synth_locale").current()
    if r.seedLanguage and r.seedLanguage~=language then return end
    local copy,held={},{}
    for k,v in pairs(task) do
        local t=type(v)
        if t=="string" or t=="number" or t=="boolean" then copy[k]=v end
    end
    for uid in pairs(r.held or {}) do held[uid]=true end
    if task.uid then held[task.uid]=true end
    return {request=b.fresh,seedTask=copy,seedLanguage=language,held=held}
end

-- "final" means that the child can inherit all the requested talents.
-- The field must still check both bloodlines, enhancement and growth on
-- the two living parents before retiring its longer training plan.
function M.finish(b,r)
    local pair=r and r.pair
    if not (b and pair and pair.final and pair.species==b.species and pair.a and pair.b and pair.a~=pair.b)
        or r.progress or r.cross or r.finished or r.missingSkills or r.seedRoute
        or r.request and r.request~=b.fresh then return end
    return {request=b.fresh,finish={a=pair.a,b=pair.b,species=b.species,skills=talents(pair)},materials={pair.a,pair.b}}
end

-- A field preview only needs the checked tasks for its own roster. Keep
-- the task payload independent of native offers, closures and previews.
function M.checkedBuilds(search,route,original)
    if not (search and search.buildReport) then return end
    local policy=route.buildPolicy or route.scoutPolicy
    local checked={}
    for slot,r in pairs(route.checkedBuilds or {}) do checked[slot]=r end
    local changed=false
    for i=1,4 do
        local r=search.buildReport[i]
        local old=checked[i]
        local pair=r and (r.condition or r.replacement)
        local b=policy.builds[i]
        local current=search.policy and search.policy.builds and search.policy.builds[i]
        local reserve=M.seedReceipt(b,r)
        local fresh=r and (r.cross or r.progress) and (b and b.fresh or current and current.fresh)
        if r and r.seedRejected and b and current and b.fresh==current.fresh and recipe.same(b,current)
            and original[r.body] then
            checked[i]=M.rejection(b,r)
            changed=true
        elseif reserve or fresh then
            if not b or fresh and not b.fresh or search.policy and search.policy.builds and not current then return end
            if current and (b.fresh~=current.fresh or not recipe.same(b,current)) then return end
            if reserve then
                for _,uid in ipairs(reserve.materials or {}) do if not original[uid] then return end end
                local task=reserve.seedTask
                if task and task.uid and original[task.uid]~=task.kind then return end
                if task and task.mateUid and not original[task.mateUid] then return end
            end
            checked[i]=reserve or M.newCopy(b,r)
            changed=true
        elseif r and r.cross and original[r.body] then
            checked[i]={body=r.body,cross=r.cross,detail=r.detail,status=r.status}
            changed=true
        elseif pair and (r.training or pair.blocked) and original[pair.a] and original[pair.b] then
            checked[i]=M.checkedCondition(r)
            changed=true
        elseif route.field and b and r and r.seedRoute and r.pair and r.pair.seedStep and not r.pair.final then
            if not current or b.fresh~=current.fresh or not recipe.same(b,current)
                or not original[r.pair.a] or not original[r.pair.b] then return end
            checked[i]={seedPair={a=r.pair.a,b=r.pair.b,species=r.pair.species,step=r.pair.seedStep,skills=talents(r.pair)}}
            changed=true
        elseif route.field and b and r and r.preparedMate and r.pair and not r.pair.final
            and original[r.body] and original[r.pair.a] and original[r.pair.b] then
            checked[i]={checkedPair={a=r.pair.a,b=r.pair.b,species=r.pair.species,body=r.body,skills=talents(r.pair)}}
            changed=true
        elseif route.field and r and r.pair and r.pair.final and original[r.pair.a] and original[r.pair.b] then
            -- The field estimate may have picked a different, over-budget mate.
            -- Retain only the checked UIDs, never the preview or native offer.
            if require("build_seed_band").reference(policy,i) then
                if not current or b.fresh~=current.fresh or not recipe.same(b,current) then return end
                checked[i]=M.finish(b,r)
            else
                checked[i]={checkedPair={a=r.pair.a,b=r.pair.b,skills=talents(r.pair)}}
            end
            changed=true
        elseif old and (old.condition or old.replacement or old.checkedPair or old.cross or old.progress or old.seedLoss or old.seedTask or old.finish or old.seedRejected or old.seedPair) and r and not pair then
            -- A new scan can replace an impossible adult pair with a young,
            -- trainable partner before that partner has a native offer.
            checked[i]=nil
            changed=true
        end
    end
    if changed then return checked end
end

return M
