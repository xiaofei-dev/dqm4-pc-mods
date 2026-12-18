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
    reserve=true,unreserve=true,unlock=true,route=true,excludeReviewPair=true}
function M.decorate(model)
    local l=strings()
    if model.screen=="locks" then
        -- The protection list is safe to inspect outside synthesis.
        -- Releasing a goal is workshop-only, including on the detail card.
        for _,row in ipairs(model.rows or {}) do
            for _,a in ipairs(row.detailActions or {}) do
                if M.blocked[a.id] then a.disabled=true end
            end
        end
    end
    if model.lastBatch then model.lastBatch={id="planTasks",label=l[2],discardEdits=true} end
    for _,row in ipairs(model.tabs or {}) do if row.id=="tabPreview" then row.label=l[1] end end
    for _,list in ipairs({model.subtabs or {},model.actions or {}}) do
        for _,a in ipairs(list) do
            if M.blocked[a.id] then a.disabled=true
            elseif a.id=="search" or a.id=="buildSearch" or a.id=="applySettings" then
                a.label=l[3]
            elseif a.id=="back" or a.id=="buildBack" and a.label==tr("返回预览","Back to preview") then
                a.label=tr("关闭","Close")
            end
        end
    end
end

local function taskHint() return locale.keys(strings()[4]) end

function M.title() return strings()[1] end

-- The task ledger owns identity, target levels and quantities. Both surfaces
-- render the same subject and never infer ownership from a recipe or name.
local actions={
    ["zh-Hans"]={"捕获","需要练级","使用道具","合成核对","可合成","槽位","已完成","配方","另一亲本","可用道具调整","技能","领取","建议捕获"},
    ["zh-Hant"]={"捕捉","需要練級","使用道具","配種核對","可配種","欄位","已完成","配方","另一親代","可用道具調整","技能","領取","建議捕捉"},
    en={"Scout","Training","Items","Check synthesis","Ready","Slot","Completed","Recipe","Partner","Adjustable with items","Talents","Claim","Optional scout"},
    ja={"スカウト","育成","道具","配合確認","配合可能","枠","完成済み","配合例","相手","道具で変更可能","スキル","受け取り","任意のスカウト"},
    ko={"스카우트","육성","아이템","배합 확인","배합 가능","슬롯","완료","배합식","상대","아이템으로 변경 가능","스킬","수령","선택 스카우트"},
    fr={"Recruter","Entraînement","Objets","Vérifier la synthèse","Prêt","Case","Terminé","Recette","Partenaire","Modifiable avec des objets","Talents","Recevoir","Facultatif"},
    de={"Anwerben","Training","Gegenstände","Synthese prüfen","Bereit","Platz","Fertig","Rezept","Partner","Mit Gegenständen anpassbar","Talente","Abholen","Optional"},
    es={"Reclutar","Entrenar","Objetos","Revisar síntesis","Listo","Puesto","Completado","Receta","Pareja","Ajustable con objetos","Talentos","Recoger","Opcional"},
    it={"Recluta","Allenamento","Oggetti","Verifica sintesi","Pronto","Posto","Completato","Ricetta","Partner","Modificabile con oggetti","Talenti","Ritira","Facoltativo"}
}
local symbols={[1]="◎ ",[2]="↑ ",[3]="◇ ",[4]="× ",[5]="✓ ",[11]="☆ ",[12]="+ ",[13]="◎ "}
local function category(r)
    if r.adjustment then return 3 end
    if r.trainingTarget or r.mode=="training" then return 2 end
    if r.mode=="build" then return r.verifiedPair and 5 or 4 end
    if r.mode=="talent" then return 11 end
    if r.mode=="gift" then return 12 end
    if r.mode=="optional" then return 13 end
    return 1
end

function M.task(row,compact)
    local words=actions[locale.current()] or actions.en
    local k=category(row)
    local name=row.subjectName or row.name or row.brief or M.title()
    local owned=row.uid and k>=2 and k<=5
    if owned then name=name.." · ID "..row.uid end
    local targets={}
    for i=1,4 do
        local n=row.slotCounts and row.slotCounts[i] or not row.slotCounts and row.seedSlot==i and row.count
        if n and n>0 then
            local target=row.slotNames and row.slotNames[i]
            targets[#targets+1]=words[6].." "..i..(target and target~=row.subjectName and " · "..target or "")
                ..(n>1 and n<row.count and " × "..n or "")
        end
    end
    if not targets[1] and row.archived then targets[1]=words[7] end
    local action,reason=require("material_guidance").display(row)
    local location=row.location or ""
    local scout=k==1 or k==13
    local notes={}
    if not compact and row.adjustment and row.itemDetail and row.itemDetail~=action then
        notes[#notes+1]=row.itemDetail
    end
    if row.replacement and row.name~=name and row.subjectName then
        notes[#notes+1]=row.name
    end
    if targets[1] then notes[#notes+1]=table.concat(targets," / ") end
    if row.seedInput and scout then notes[#notes+1]=words[10] end
    if row.protection and row.protection~="" then notes[#notes+1]=row.protection end
    if row.recipe and location~="" then
        if not compact or row.mateUid then notes[#notes+1]=words[8].." · "..location end
    elseif location~="" and location~=action and location~=reason and (not compact or row.replacement or k==11 or k==12) then
        notes[#notes+1]=location
    end
    if row.mateUid and row.mateUid~=row.uid and not (row.recipe and location:find("ID "..row.mateUid,1,true)) then
        notes[#notes+1]=words[9].." · "..(row.mateName and row.mateName.." · " or "").."ID "..row.mateUid
    end
    if not compact and row.verifiedPair and row.inherited and row.inherited[1] then
        notes[#notes+1]=words[11].." · "..table.concat(row.inherited," / ")
    end
    if compact and k==13 then k=1 end  -- Optional advice shares its floor with mandatory scouts.
    return {name=name,header=symbols[k]..words[k],category=k,scout=scout,owned=owned,
        action=action,reason=reason,notes=notes}
end

function M.status(hud,notice)
    local l=strings()
    local sections={}
    for _,row in ipairs(hud and hud.items or {}) do
        local task=M.task(row)
        local label=task.header.." · "..task.name
        if task.scout or (row.count or 0)>1 then label=label.." × "..(row.count or 1) end
        local detail=task.action or ""
        if task.reason and task.reason~="" and task.reason~=detail then
            detail=detail..(detail~="" and " · " or "")..task.reason
        end
        if detail~="" then table.insert(task.notes,1,detail) end
        sections[#sections+1]={label=label,text=table.concat(task.notes,"\n")}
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
function M.start(plan,db,index,settings,policy,blocked,dlc,_,continuity,previous)
    if not continuity or not blocked or db.planningOnly or not plan.raw.pairSession then return end
    local raw=M.inventory(plan.raw)
    for _,m in ipairs(raw.monsters) do if not m.pairIdentity then return end end
    local search,roster=require("pair_search"),require("roster")
    policy.blockedParents=next(blocked) and blocked or nil
    if plan.idlePulse then plan.idlePulse() end
    local filtered=assert(search.prepare(raw,policy))
    filtered.blocked=blocked
    local eligible={}
    for _,m in ipairs(filtered.eligible) do if not blocked[m.id] then eligible[#eligible+1]=m end end
    filtered.eligible=eligible
    local counts=require("parent_policy").explain(raw.monsters,filtered.policy,blocked)
    if plan.idlePulse then plan.idlePulse() end
    local s=assert(search.begin(raw,db,index,roster.children,roster.skills,roster.childrenBatch,filtered))
    s.idleIndex,s.idlePulse=plan.idlePulse~=nil,plan.idlePulse
    s.planningOnly,s.filterCounts,s.moleDlc=true,counts,dlc
    s.prefsGeneration,s.priorities=settings.generation,require("synthesis_priorities").normalize(settings.priorities)
    s.policy,s.originalStock=filtered.policy,filtered.stock
    s.started,s.preparePreview=os.clock(),require("selection_scope").new
    local cache={}
    local old=previous.variants
    if s.idleIndex then
        -- Only the provider's verified, ordered pair facts survive a local
        -- roster edit. Rebuild all shared reservations and the final batch.
        cache.edges=previous.edges
    elseif old and old.continuity==continuity then
        cache.travel,cache.variants=true,copy(old)
        cache.variants.entries=copy(old.entries)
    end
    if not s.idleIndex then cache.warm,previous.warm=previous.warm,nil end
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
    require("plan_diagnostics").publish("field",j.s,rows)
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
