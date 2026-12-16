-- Plan-only workspace. No controller, input driver, journal writes or batch.
local M={}
local locale=require("synth_locale")
local tr=locale.t
local labels={
    ["zh-Hans"]={"任务清单","仅规划","刷新任务","请到合成室的空白选亲页按 F6，核对配对后再合成。","暂无抓怪或练级任务。"},
    ["zh-Hant"]={"任務清單","僅規劃","更新任務","請在配種室尚未選擇親代時按 F6，核對配對後再配種。","目前沒有抓怪或練級任務。"},
    en={"Tasks","Plan only","Refresh tasks","Press F6 with no parents selected in the synthesis room to review pairs and start synthesis.","No scouting or training tasks right now."},
    ja={"タスク","計画のみ","タスク更新","配合所で親を選ぶ前に F6 を押し、組み合わせを確認してから配合してください。","スカウトや育成のタスクはありません。"},
    ko={"할 일","계획 전용","목록 갱신","배합소에서 부모를 선택하기 전에 F6을 눌러 조합을 확인하고 배합하세요.","스카우트 또는 육성할 몬스터가 없습니다."},
    fr={"Tâches","Plan seul","Actualiser","Dans la salle de synthèse, appuyez sur F6 avant de choisir les parents pour vérifier les paires et lancer la synthèse.","Aucune tâche de recrutement ou d’entraînement."},
    de={"Aufgaben","Nur Plan","Aktualisieren","Drücke im Syntheseraum vor der Elternwahl F6, um die Paare zu prüfen und die Synthese zu starten.","Keine Anwerbe- oder Trainingsaufgaben."},
    it={"Attività","Solo piano","Aggiorna","Nella sala di sintesi premi F6 prima di scegliere i genitori per controllare le coppie e avviare la sintesi.","Nessun mostro da reclutare o allenare."},
    es={"Tareas","Solo plan","Actualizar","Pulsa F6 en la sala de síntesis antes de elegir progenitores para revisar las parejas e iniciar la síntesis.","No hay tareas de reclutamiento ni de entrenamiento."}
}
local function strings() return labels[locale.current()] or labels.en end
M.blocked={all=true,recovery=true,resume=true,discard=true,freshPreview=true,lineagePreview=true,
    reserve=true,unreserve=true,unlock=true,locks=true,route=true,excludeReviewPair=true}
function M.decorate(model)
    local l=strings()
    -- Talent goals live in the selected row's detail card, not the footer.
    if model.screen=="goals" then
        for _,row in ipairs(model.rows or {}) do
            for _,a in ipairs(row.detailActions or {}) do
                if a.id=="target" or a.id=="cleanup" then a.label=l[3] end
            end
        end
    end
    if model.lastBatch then model.lastBatch={id="planTasks",label=l[2],discardEdits=true} end
    for _,row in ipairs(model.tabs or {}) do if row.id=="tabPreview" then row.label=l[1] end end
    for _,list in ipairs({model.subtabs or {},model.actions or {}}) do
        for _,a in ipairs(list) do
            if M.blocked[a.id] then a.disabled=true
            elseif a.id=="search" or a.id=="buildSearch" or a.id=="applySettings" or a.id=="target" or a.id=="cleanup" then
                a.label=l[3]
            elseif a.id=="back" or a.id=="buildBack" and a.label==tr("返回预览","Back to preview") then
                a.label=tr("关闭","Close")
            end
        end
    end
end

local function taskHint() return locale.keys(strings()[4]) end

function M.status(hud,notice)
    local l=strings()
    local sections={}
    for _,row in ipairs(hud and hud.items or {}) do
        local detail,seen={},{}
        for _,key in ipairs({"action","reason","location"}) do
            local text=row[key]
            if type(text)=="string" and text~="" and not seen[text] then
                detail[#detail+1]=text
                seen[text]=true
            end
        end
        local label=row.name or row.brief or l[1]
        if (row.count or 0)>1 then label=label.." × "..row.count end
        sections[#sections+1]={label=label,text=table.concat(detail," · ")}
    end
    if not sections[1] then sections[1]={label=l[1],text=notice or l[5]} end
    return {screen="status",title=l[2],description=taskHint(),descriptionForKeys=taskHint,sections=sections,
        actions={{id="builds",label=tr("毕业制作","Monster builds")},{id="search",label=l[3]}}}
end

function M.live(plan,pc,helpers)
    local ok,live=pcall(function()
        local owner=helpers.GetPlayerController()
        return pc:IsValid() and owner:IsValid() and owner:GetAddress()==pc:GetAddress()
            and pc:GetWorld():IsValid() and pc:GetWorld():GetAddress()==plan.world
    end)
    return ok and live
end
local function copy(t)
    local out={}
    for k,v in pairs(t) do out[k]=v end
    return out
end
function M.inventory(raw)
    local other=copy(raw)
    other.monsters=copy(raw.monsters)
    return other
end

-- A separate job can only publish a value index. The real search must still
-- validate the save generation, complete input signature, holds and live room.
function M.start(plan,db,index,settings,policy,blocked,dlc,goal,continuity,previous)
    if not continuity or not blocked or db.planningOnly or not plan.raw.pairSession then return end
    local raw=M.inventory(plan.raw)
    for _,m in ipairs(raw.monsters) do if not m.pairIdentity then return end end
    local search,roster=require("pair_search"),require("roster")
    policy.blockedParents=next(blocked) and blocked or nil
    local filtered=assert(search.prepare(raw,policy))
    filtered.blocked=blocked
    local eligible={}
    for _,m in ipairs(filtered.eligible) do if not blocked[m.id] then eligible[#eligible+1]=m end end
    filtered.eligible=eligible
    local counts=require("parent_policy").explain(raw.monsters,filtered.policy,blocked)
    local s=assert(search.begin(raw,db,index,roster.children,roster.skills,roster.childrenBatch,filtered,goal))
    s.planningOnly,s.config,s.filterCounts,s.moleDlc=true,goal,counts,dlc
    s.prefsGeneration,s.priorities=settings.generation,require("synthesis_priorities").normalize(settings.priorities)
    s.policy,s.originalStock=filtered.policy,filtered.stock
    s.started,s.preparePreview=os.clock(),require("selection_scope").new
    local cache={}
    local old=previous.variants
    if old and old.continuity==continuity then
        cache.travel,cache.variants=true,copy(old)
        cache.variants.entries=copy(old.entries)
    end
    search.reuse(s,cache,"outside:"..continuity,continuity)
    plan.job={s=s,cache=cache}
end
function M.tick(plan,settings,roster,sameRoster,log)
    local j=plan.job
    if not settings or settings.generation~=j.s.prefsGeneration then plan.job=nil;return end
    local done,rows=require("pair_search").step(j.s,128,0.0025)
    if done==nil then
        plan.job=nil
        log("field index unavailable: "..tostring(rows))
        return
    end
    if not done then return end
    plan.job=nil
    local live=rows and roster.taskSnapshot()
    if not live or not sameRoster(plan.raw,live) then log("field index discarded: changed or unavailable"); return end
    plan.checked=j.s
    if j.s.buildReport then
        local tracker=require("scout_tracker")
        if tracker.seedTasks(j.s) and plan.taskModel then
            -- A short list can be open before the checked parents arrive.
            -- Publish the same ledger as the HUD, even if the HUD is hidden.
            local hud=tracker.remaining(live,plan.dlc,true)
            plan.taskRefresh={model=plan.taskModel,sections=M.status(hud).sections}
        end
    end
    local result=require("scan_reuse").afterTravel(j.cache)
    if result.variants then
        log(("field index ready pairs=%d index=%s"):format(#rows,tostring(j.s.reuseReason)))
        return result
    end
end
return M
