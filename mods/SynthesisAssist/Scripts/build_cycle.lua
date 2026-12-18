-- Follow verified births inside one save, slot and build. Ordinary
-- intermediate loops and missed final estimates are separate signals.
local peak=require("build_peak")
local M={}
local last,misses={},{}

local function key(goal)
    return table.concat({goal.species,goal.size or "",goal.focus,goal.secondary or 0,
        table.concat(goal.skills or {},","),tostring(goal.fresh or "")},"/")
end

local function prior(raw,p,slot,a,b)
    local t=last[slot]
    if t and t.save==raw.saveKey and t.goal==key(p.builds[slot]) and t.mode==p.buildSeedMode
        and (t.id==a.id and a.kind==t.kind or t.id==b.id and b.kind==t.kind) then return t.best end
end

local function signature(p,slot,a,b)
    local spec,map=p.builds[slot],p.buildFamilies
    local child=require("build_inheritance").material(spec,a,b,p,slot)
    if not (child and child.seedTotal and child.plus and child.score) then return end
    local side=require("build_dual").predict(spec,a,b,map) or 0
    local f,g=peak.family(map,a.kind),peak.family(map,b.kind)
    if not (f and g) then return end
    return table.concat({child.plus,child.score,side,math.min(f,g),math.max(f,g)},"/"),child.seedTotal
end

-- A new UID alone is not progress. Competing live parents are compared
-- before reserving any resources or suppressing a different valid pair.
function M.repeats(raw,p,slot,a,b)
    local spec=p.builds[slot]
    if not (last[slot] and spec and spec.focus and not spec.rework and p.buildMaxPlus) then return end
    local seen=prior(raw,p,slot,a,b)
    if not seen or require("build_rework").freshFits(p,slot,a,b) then return end
    local state,cost=signature(p,slot,a,b)
    return state and seen[state] and cost>=seen[state]
end

function M.review(raw,p,row,a,b)
    if not (raw and row.buildFinal and row.intermediate and not row.seedStep and raw.saveKey) then return end
    local slot=row.buildSlot
    local spec=p.builds[slot]
    if not (spec and spec.focus and not spec.rework and p.buildMaxPlus) then return end
    local state,cost=signature(p,slot,a,b)
    if not state then return end
    local best={}
    for k,v in pairs(prior(raw,p,slot,a,b) or {}) do best[k]=v end
    best[state]=math.min(best[state] or cost,cost)
    return {best=best,goal=key(spec),mode=p.buildSeedMode,save=raw.saveKey}
end

-- Only verified material transfers may carry a missed forecast forward.
-- No mutable policy, parent or roster objects survive the batch.
local function history(raw,p,slot,a,b)
    local v=misses[slot]
    if v and v.save==raw.saveKey and v.goal==key(p.builds[slot]) and v.mode==p.buildSeedMode
        and (v.id==a or v.id==b) then return v end
end

function M.observe(raw,p,row,m)
    local slot=row.buildSlot
    local spec=slot and p.builds[slot]
    if not (raw.saveKey and p.buildMaxPlus and p.buildSeedMode=="best" and spec and spec.focus
        and not spec.rework and not spec.bridgeKind and m.id and m.kind==row.species) then return end
    local prev=history(raw,p,slot,row.a,row.b)
    if not row.buildFinal or row.intermediate then
        if prev and row.seedStep and next(row.buildRequired or {}) then prev.id,prev.kind=m.id,m.kind end
        return
    end
    if m.kind~=spec.species or m.level~=1 then return end
    local ref=require("build_seed_band").reference(p,slot)
    if not ref then return end
    local check=peak.check(p,slot,m)
    if not (check and check.met) then return end
    local target=require("build_growth").reworkTarget(m,p,slot)
    local cost=target and (target.immediateSeedTotal or target.seedTotal)
    if not cost or cost<=ref.high then misses[slot]=nil;return end
    local count=1
    if prev and prev.high==ref.high and cost>=prev.best then count=prev.count+1 end
    misses[slot]={id=m.id,kind=m.kind,goal=key(spec),save=raw.saveKey,mode=p.buildSeedMode,
        best=count==1 and cost or prev.best,high=ref.high,count=count}
end

-- Let training, new live final pairs, independent slots and new copy
-- requests proceed. Avoid spending another tree of donors after two
-- verified non-improving misses on this carrier.
local warning={
    ["zh-Hans"]={"复核成品","连续两次超出路线预估（%d > %d）。保留此个体，补充其他亲本后按 F6，或选择新做一只。"},
    ["zh-Hant"]={"複查成品","連續兩次超出路線預估（%d > %d）。保留此個體，補充其他親本後按 F6，或選擇新做一隻。"},
    en={"Check offspring","Two births exceeded the estimate (%d > %d). Keep this monster. Add another parent and press F6, or start a new copy."},
    ja={"子を確認","2回連続で予測を超えました（%d > %d）。この個体を残し、別の親を加えて F6 を押すか、新しい個体を育ててください。"},
    ko={"자손 확인","두 번 연속 예상치를 초과했습니다(%d > %d). 이 개체를 유지하고 다른 부모를 추가한 뒤 F6을 누르거나 새로 육성하세요."},
    fr={"Vérifier le résultat","Deux naissances dépassent la prévision (%d > %d). Gardez ce monstre. Ajoutez un autre parent et appuyez sur F6 ou lancez une nouvelle copie."},
    de={"Nachwuchs prüfen","Zweimal über der Prognose (%d > %d). Monster behalten, ein anderes Elternteil hinzufügen und F6 drücken oder ein weiteres Exemplar züchten."},
    it={"Verifica la prole","Due nascite oltre la stima (%d > %d). Tieni il mostro. Aggiungi un altro genitore e premi F6 o avvia una nuova copia."},
    es={"Revisar la cría","Dos crías superaron la previsión (%d > %d). Conserva este monstruo. Añade otro progenitor y pulsa F6 o inicia otra copia."},
}
function M.retryNotice(raw,p,slot,m)
    if not (misses[slot] and m and m.level==100 and not m.completed and not m.completionUnverified) then return end
    local v=history(raw,p,slot,m.id)
    if not v or v.kind~=m.kind or v.count<2 then return end
    local ref=require("build_seed_band").reference(p,slot)
    if not ref or ref.high~=v.high then return end
    local t=require("build_growth").reworkTarget(m,p,slot)
    if not t or not t.seedTotal or t.seedTotal<v.best or t.seedTotal<=ref.high then return end
    local w=warning[require("synth_locale").current()] or warning.en
    local note="ID "..m.id.." · "..w[2]:format(t.seedTotal,ref.high)
    return {body=m.id,short=w[1],status=w[1],detail=note,note=note,seedRoute=true,retryNotice=true}
end

-- No side effects from a preview, a declined F9 or an unverified birth.
function M.birth(row,m)
    local t=row.cycleReview
    if t and m.kind==row.buildTarget then
        t.id,t.kind=m.id,m.kind
        last[row.buildSlot]=t
    end
end
return M
