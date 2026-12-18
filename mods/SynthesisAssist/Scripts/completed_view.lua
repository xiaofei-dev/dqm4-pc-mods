-- One card per ranch individual. Comparing a preset never edits the four
-- build slots, spends an item, or changes the saved target of a completed build.
local M={}
local locale=require("synth_locale")
local copy={
    ["zh-Hans"]={"已完成","从牧场添加","加入已完成并锁定","移出已完成","助手已锁定 · 已设为喜爱","助手已锁定 · 回选亲页补设喜爱","未锁定 · 加入后持续保护","自动匹配","手动选择","上一方案","下一方案","自定义","移出后解除助手的完成锁，保留游戏喜爱。其他预留和保护规则仍然有效。","点击「从牧场添加」，选择已有怪物。完成锁按个体保留，换队或重扫不会解除。","无法核对已完成记录，已暂停合成。","搜索怪物、昵称、技能或 ID"},
    ["zh-Hant"]={"已完成","從牧場加入","加入已完成並鎖定","移出已完成","助手已鎖定 · 已設為最愛","助手已鎖定 · 回選親頁補設最愛","尚未鎖定 · 加入後持續保護","自動配對","手動選擇","上一方案","下一方案","自訂","移出後解除助手的完成鎖，保留遊戲最愛。其他預留與保護規則仍然有效。","從牧場加入已有怪物。完成鎖依個體保留，換隊或重掃不會解除。","無法核對已完成紀錄，已暫停合成。","搜尋怪物、暱稱、技能或 ID"},
    en={"Completed","Add from paddock","Add and lock","Remove from completed","Locked · Favourite set","Locked · Favourite pending in synthesis","Unlocked · Add for lasting protection","Auto match","Manual","Prev. build","Next build","Custom","Remove only this completed lock. The game favourite, other reserves and protection rules stay in effect.","Add an owned monster from the paddock. Changing teams and rescanning keep each individual locked.","Could not verify completed locks. Synthesis paused.","Search monster, nickname, talent or ID"},
    ja={"完成済み","牧場から追加","追加してロック","完成済みから外す","保護中 · お気に入り登録済み","保護中 · 親選択画面でお気に入り登録","未保護 · 追加すると継続保護","自動選択","手動選択","前の構成","次の構成","カスタム","この個体の完成ロックのみ解除します。お気に入り、ほかの確保と保護設定は維持します。","牧場から仲間を追加できます。チーム変更や再検索後も個体ごとの保護を維持します。","完成記録を確認できないため、配合を停止しました。","名前、愛称、スキル、IDを検索"},
    ko={"완성","목장에서 추가","추가 및 잠금","완성 목록에서 제거","잠김 · 즐겨찾기 등록됨","잠김 · 부모 선택 시 즐겨찾기 등록","미잠금 · 추가하면 계속 보호","자동 선택","직접 선택","이전 구성","다음 구성","사용자 지정","이 개체의 완성 잠금만 해제합니다. 즐겨찾기와 다른 예약 및 보호 설정은 유지됩니다.","목장의 동료를 추가하세요. 팀 변경이나 재검색 후에도 개체별 잠금이 유지됩니다.","완성 기록 확인 실패로 배합을 중지했습니다.","몬스터, 별명, 스킬 또는 ID 검색"},
    de={"Fertig","Aus dem Gehege","Hinzufügen und sperren","Sperre entfernen","Gesperrt · Favorit","Gesperrt · Favorit bei Elternwahl","Offen · Zum Schutz hinzufügen","Automatisch","Manuell","Plan zurück","Plan weiter","Eigener Plan","Nur diese Sperre entfernen. Favorit, andere Reservierungen und Schutzregeln bleiben bestehen.","Monster aus dem Gehege hinzufügen. Teamwechsel und neue Suchen behalten die Sperren bei.","Sperren nicht prüfbar. Synthese pausiert.","Monster, Spitzname, Talent oder ID"},
    fr={"Terminés","Ajouter du parc","Ajouter et verrouiller","Retirer des terminés","Protégé · Favori","Protégé · Favori au choix des parents","Libre · Ajouter pour protéger","Auto","Manuel","Plan préc.","Plan suivant","Personnalisé","Seul ce verrou sera retiré. Le favori du jeu, les autres réserves et les protections restent en place.","Ajoutez un monstre du parc. Les verrous persistent après un changement d’équipe ou une recherche.","Verrous non vérifiés. Synthèse suspendue.","Monstre, surnom, talent ou ID"},
    es={"Completados","Añadir del prado","Añadir y bloquear","Quitar de completados","Protegido · Favorito","Protegido · Favorito al elegir padres","Libre · Añade para proteger","Automático","Manual","Plan anterior","Plan siguiente","Personalizado","Solo se quita este bloqueo. El favorito del juego, otras reservas y protecciones se mantienen.","Añade un monstruo del prado. Cambiar de equipo o buscar de nuevo mantiene los bloqueos.","No se verificaron los bloqueos. Síntesis pausada.","Monstruo, apodo, talento o ID"},
    it={"Completati","Aggiungi dal recinto","Aggiungi e blocca","Togli dai completati","Protetto · Preferito","Protetto · Preferito alla scelta dei genitori","Libero · Aggiungi per proteggere","Automatico","Manuale","Piano prec.","Piano succ.","Personalizzato","Rimuovi solo questo blocco. Il preferito, le altre riserve e le protezioni restano attivi.","Aggiungi un mostro dal recinto. I blocchi restano anche cambiando squadra o ripetendo la ricerca.","Verifica blocchi fallita. Sintesi sospesa.","Mostro, soprannome, talento o ID"},
}
function M.words() return copy[locale.current()] or copy.en end

local compare=require("completed_compare")
local rework=require("build_rework")
local intent=require("build_intent")

-- Switching the comparison rebuilds the model using the same snapshot.
-- Keep the supply message local to that snapshot and archived target. A
-- read-only visit must never add a shopping task to the shared roster.
local supplies=setmetatable({},{__mode="k"})
local function supplyNotice(raw,m,saved,check)
    if m.trainingNotice then return m.trainingNotice end
    local lang=locale.current()
    if check then
        local text=require("training_items").hint(raw,m,saved)
        supplies[m]=text and {target=saved,language=lang,text=text} or nil
    end
    local notice=supplies[m]
    if notice and notice.target==saved and notice.language==lang then return notice.text end
end

-- Resolve the destination twice: for the displayed button and again on
-- the fresh roster at dispatch. Never replace an unrelated active build.
function M.anotherTarget(raw,records,db,builds,policy,m)
    if not (policy and policy.buildsEnabled~=false and not policy.onlyTwoSkills
        and m and m.completed and m.completionToken and not m.completionUnverified) then return end
    local roster=require("build_roster")
    builds=builds or {}
    local active=rework.slot(builds,m)
    if active then return active,builds[active] end
    if next(builds) then
        local p={}
        for k,v in pairs(policy) do p[k]=v end
        p.builds=builds
        roster.setCaps(p,db)
        require("parent_policy").bindBuilds(p,raw.monsters,raw)
        local slot=p.buildLocks and p.buildLocks[m.id]
        if slot and builds[slot] and not builds[slot].rework then return slot,builds[slot] end
        -- Reopening the original should show its existing new build.
        for n=1,4 do
            local b=builds[n]
            if b and intent.preserved(b)==m.completionToken and b.species==m.kind then return n,b end
        end
    end
    local record=records[m.id]
    local target=record and record.build
    if target then
        if target.species~=m.kind or not roster.copy({target},db) then return end
    else
        -- A comparison is read-only. A manual lock with no saved build
        -- starts from its actual talents, even if a preset looks similar.
        target={species=m.kind,skills={}}
        for _,skill in ipairs(m.skills or {}) do
            local key=type(skill)=="table" and skill.id or skill
            if not roster.talent(db,key) then return end
            target.skills[#target.skills+1]=key
        end
        if not roster.copy({target},db) then return end
        target.focus,target.size=require("build_peak").default(target,db)
        if m.size=="S" or m.size=="L" then target.size=m.size end
    end
    for n=1,4 do if not builds[n] then return n,target end end
    return false
end

function M.model(raw,records,db,builds,focus,policy,enabled)
    local l=M.words()
    local rows,n={},0
    for _,m in ipairs(raw.monsters) do
        local entry=db.species[m.kind]
        local name=entry and entry.name or m.kind
        local label=name.."   Lv."..(m.level or "–").."   ·   #"..m.id
        local nickname=m.nickname or ""
        local keys={nickname,m.kind}
        for _,s in ipairs(m.skills or {}) do
            local id=s.id or s
            keys[#keys+1]=db.skills[id] and db.skills[id].name or id
        end
        if m.completed then n=n+1 end
        local slot=rework.slot(builds,m)
        rows[#rows+1]={id=m.id,portraitKind=m.kind,label=label,displayLabel=name,member=m,
            reworkSlot=slot,reworkLabel=slot and locale.t("制作 #%d","Build #%d"):format(slot) or nil,
            heading=nickname~="" and nickname~=name and (nickname.." · "..label) or label,
            keywords=table.concat(keys," "),facets={[m.completed and "done" or "add"]=true}}
    end
    local model={screen="completed",title=l[1],queryable=true,searchHint=l[16],rows=rows,
        facets={{id="done",label=l[1].."  "..n},{id="add",label=l[2].."  "..(#rows-n)}},
        defaultFacet="done",selectedId=focus,emptyText=l[14],
        actions={{id="back",label=locale.t("返回预览","Back to preview")}}}
    -- Browsing a comparison never selects its parents. Offer a shortcut
    -- only when this exact archive already owns the matching saved slot.
    local locked
    local function rebuildLink(m,b)
        if not (policy and policy.buildsEnabled~=false and not policy.onlyTwoSkills and b and b.secondary
            and m.completionToken and not m.completionUnverified and next(builds or {})) then return end
        if not locked then
            local p={}
            for k,v in pairs(policy) do p[k]=v end
            p.builds=builds
            require("build_roster").setCaps(p,db)
            require("parent_policy").bindBuilds(p,raw.monsters,raw)
            locked=p.buildLocks
        end
        local slot=locked[m.id]
        local item=slot and builds[slot]
        if not (item and item.species==b.species and not item.rework and item.focus==b.focus
            and item.size==b.size and item.secondary==b.secondary and #item.skills==#b.skills) then return end
        local skills={}
        for _,id in ipairs(item.skills) do skills[id]=true end
        for _,id in ipairs(b.skills) do if not skills[id] then return end end
        return {id="viewReserveBuild",slot=slot,label=locale.t("制作 #%d","Build #%d"):format(slot).."  ›"}
    end
    -- Only resolve visible badges. A paddock can have hundreds of entries.
    -- Never build the entire report or read inventory to render a list row.
    function model.ensureComparison(row)
        if row.reference then return end
        local m=row.member
        local options,i,manual=compare.reference(m,db,builds,records[m.id],l[12])
        local option=options[i]
        row.reference=option
        row.teamStatus=m.completed and compare.status(m,option,db) or nil
        if row.reworkSlot and row.teamStatus and row.teamStatus.kind=="full" then row.teamStatus.kind="training" end
        row.secondaryPending=row.teamStatus and row.teamStatus.secondaryPending
        row.estimate=m.completed and (m.favorite and l[5] or l[6]) or l[7]
        if row.reworkLabel then row.estimate=row.reworkLabel.."  ·  "..row.estimate end
        row.remaining=m.completed and not row.secondaryPending and not row.reworkSlot and not m.completionUnverified and 0 or nil
        row.comparison=option.custom and not manual and l[12]
            or ((manual and l[9] or l[8]).."  ·  "..option.label.."   "..i.."/"..#options)
        if m.completed then
            row.detailActions={{id="completedRemove",label=l[4],destructive=true,disabled=row.reworkSlot~=nil,
                confirmTitle=l[4],confirmText=row.heading.."\n\n"..l[13],confirmLabel=l[4],cancelLabel=locale.t("返回","Back")}}
            if #options>1 or manual then
                row.compareChoices={{id="completedPrev",label=l[10],disabled=#options<2},
                    {id="completedAuto",label=l[8],active=not manual},
                    {id="completedNext",label=l[11],disabled=#options<2}}
            end
        else
            row.detailActions={{id="completedAdd",label=l[3]}}
        end
    end
    function model.ensureDetails(row)
        if row.sections then return end
        model.ensureComparison(row)
        local m,option=row.member,row.reference
        if row.secondaryPending and not row.reworkSlot then row.rebuildLink=rebuildLink(m,option.build) end
        row.sections=compare.detail(m,option,db,row.teamStatus,row.reworkSlot)
        if m.completed and enabled~=false then
            local slot,source=M.anotherTarget(raw,records,db,builds,policy,m)
            local choice=require("build_strategy").another()
            if slot and (row.reworkSlot or intent.preserved(source)==m.completionToken) then
                row.rebuildLink={id="viewReserveBuild",slot=slot,label=locale.t("制作 #%d","Build #%d"):format(slot).."  ›"}
            end
            if slot~=nil then
                row.anotherLink={id="archiveAnother",label=choice.label,reworkToken=m.completionToken,
                    slot=slot,disabled=not slot}
                if not slot then table.insert(row.sections,1,{label=choice.label,text=choice.full}) end
            end
        end
        local saved=m.completed and records[m.id] and records[m.id].build
        if saved and saved.focus and not row.reworkSlot and not m.completionUnverified then
            local notice=supplyNotice(raw,m,saved,model.checkSupplies)
            -- Inventory hints describe the archived training target. A comparison
            -- can ask for a different book or size without changing that target.
            if notice then
                local other=not option.build or option.build.focus~=saved.focus or option.build.size~=saved.size
                local label=other and compare.archiveTitle(saved) or require("training_text").words().open
                table.insert(row.sections,other and #row.sections+1 or 1,{label=label,text=notice})
            end
        end
    end
    return model
end

function M.change(store,raw,records,m,action,db,builds,log)
    if action=="completedAdd" and not m.completed then
        return require("build_favorites").manual(raw,m,log,store)
    end
    if not m.completed then return nil,"stale completed action" end
    if action=="completedRemove" then
        local slot=rework.slot(builds,m)
        if slot then return nil,locale.t("制作 #%d","Build #%d"):format(slot) end
        return store:remove(m)
    end
    if action=="completedAuto" then return store:choose(m,nil) end
    if action=="completedPrev" or action=="completedNext" then
        local options,i=compare.reference(m,db,builds,records[m.id],M.words()[12])
        if #options>1 then
            local delta=action=="completedNext" and 1 or -1
            return store:choose(m,options[(i-1+delta)%#options+1].id)
        end
    end
    return nil,"invalid comparison"
end
return M
