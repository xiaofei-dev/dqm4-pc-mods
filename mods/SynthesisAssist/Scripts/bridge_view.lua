-- Presentation for an explicitly authorized detour. These strings and
-- task receipts carry no authority to consume a monster.
local M={}
local labels={
    ["zh-Hans"]={"跨种族培养","配回目标","回程亲本","预计种子缺口","中间代也按设置调整性格和体型。出生后按 F6 复核回程。","回程待核对","保留中间个体。请核对下列亲本、保护设置和血统，然后按 F6。","将消耗 #%s，暂时变为%s。合成后无法恢复原个体。","先练级","下一步","请保留同种亲本并按 F6 复核。","回程仍需改善。","中间个体仍受保护，已消耗的亲本无法恢复。"},
    ["zh-Hant"]={"跨種族培育","配回目標","回程親本","預計種子缺口","中間代也依設定調整性格和體型。出生後按 F6 確認回程。","回程待確認","保留中間個體。請核對下列親本、保護設定和血統，再按 F6。","將消耗 #%s，暫時變為%s。配種後無法還原。","先練級","下一步","請保留同種親本並按 F6 確認。","回程仍需改善。","中間個體仍受保護，已消耗的親本無法復原。"},
    en={"Species detour","Return to target","Return parent","Estimated seeds","Size and personality settings also apply to intermediates. Press F6 after birth to check the return.","Return pending","Keep the intermediate. Check this parent, protections and lineage, then press F6.","Uses #%s to make %s. This consumes the original permanently.","Train first","Next","Keep a parent of the target species and press F6.","The return still needs improvement.","The intermediate stays locked. Consumed parents cannot be restored."},
    ja={"別種経由","目標種へ戻す","戻すための親","必要な種の目安","中間個体にも性格とサイズの設定を適用します。誕生後 F6 で再確認。","戻し配合を確認","中間個体を残し、親、保護、血統を確認して F6 を押します。","#%s を使い %s にします。配合後は元に戻せません。","先に育成","次","目標と同種の親を残して F6 で確認。","さらに改善が必要です。","中間個体は保護されます。使用した親は戻りません。"},
    ko={"다른 종 경유","목표 종 복귀","복귀용 부모","예상 씨앗","중간 개체에도 성격과 크기 설정이 적용됩니다. 탄생 후 F6으로 확인하세요.","복귀 확인","중간 개체를 유지하고 부모와 보호 설정, 혈통을 확인한 뒤 F6을 누르세요.","#%s 개체를 사용해 %s 개체를 만듭니다. 배합 후에는 복구할 수 없습니다.","먼저 육성","다음","목표와 같은 종의 부모를 남겨 두고 F6으로 확인하세요.","추가 개선이 필요합니다.","중간 개체는 보호됩니다. 소모한 부모는 복구되지 않습니다."},
    fr={"Espèce intermédiaire","Retour à la cible","Parent de retour","Graines estimées","Les réglages de taille et de personnalité s’appliquent aussi à l’intermédiaire. Vérifiez avec F6 après la naissance.","Retour à vérifier","Gardez le monstre. Vérifiez ce parent, les protections et la lignée puis appuyez sur F6.","Sacrifie #%s pour obtenir %s. Le parent ne pourra pas être récupéré.","Entraîner","Suite","Gardez un parent de l’espèce cible et appuyez sur F6.","Le retour reste à améliorer.","L’intermédiaire reste protégé. Les parents utilisés ne reviendront pas."},
    es={"Especie intermedia","Volver al objetivo","Progenitor de retorno","Semillas estimadas","Los ajustes de tamaño y personalidad se aplican también al intermedio. Comprueba con F6 tras el nacimiento.","Revisar retorno","Conserva el ejemplar. Revisa el progenitor, la protección y el linaje y pulsa F6.","Se consume #%s para crear %s. El original no se puede recuperar.","Entrenar","Siguiente","Guarda un ejemplar de la especie objetivo y pulsa F6.","Falta mejorar el retorno.","El intermedio queda protegido. Los progenitores usados no se recuperan."},
    de={"Artenwechsel","Zurück zum Ziel","Rückkehr-Elternteil","Geschätzte Samen","Die Einstellungen für Größe und Wesen gelten auch für Zwischenformen. Nach der Geburt mit F6 prüfen.","Rückkehr prüfen","Zwischenform behalten. Elternteil, Schutz und Blutlinie prüfen und F6 drücken.","Verbraucht #%s für %s. Das Original geht dabei verloren.","Trainieren","Weiter","Ein Exemplar der Zielart behalten und F6 drücken.","Die Rückkehr braucht weitere Verbesserungen.","Die Zwischenform bleibt geschützt. Verbrauchte Eltern kehren nicht zurück."},
    it={"Specie intermedia","Torna alla specie","Genitore di ritorno","Semi stimati","Le impostazioni di taglia e carattere valgono anche per l’intermedio. Verifica con F6 dopo la nascita.","Verifica il ritorno","Conserva l’intermedio. Controlla genitore, protezione e stirpe e premi F6.","Consuma #%s per creare %s. Il genitore non può essere recuperato.","Allena","Avanti","Tieni un esemplare della specie richiesta e premi F6.","Il ritorno richiede miglioramenti.","L’intermedio resta protetto. I genitori usati non verranno ripristinati."}
}
function M.words() return labels[require("synth_locale").current()] or labels.en end
local function name(db,k) return (db.species[k] or {}).name or k end
function M.warning(row,db)
    local t,w=row.bridge,M.words()
    local id=t.body or row.reworkParent or row.a or "?"
    local price="\n"..w[4].." "..t.before.." → ≈ "..t.after.." · "..w[3].." #"..t.uid
    if not t.final then price=price.." · "..w[12] end
    if t.mateKind then
        return w[1].." · "..name(db,t.kind).." #"..id.." × "..name(db,t.mateKind).." #"..(t.donor or (id==row.a and row.b or row.a) or "?")..
            " → "..name(db,t.kind).." · "..w[13]..price
    end
    return w[8]:format(id,name(db,row.species))..price
end
function M.pending(p,slot,body)
    local w=M.words()
    return {body=body.id,status=w[6],short=w[6],detail=w[11],note=w[11],cross={body=body.id,paused=true,uid=p.builds[slot].bridgeReturn,via=p.builds[slot].bridgeVia}}
end
function M.paused(p,slot,body,db,by)
    local w,b=M.words(),p.builds[slot]
    local r=M.pending(p,slot,body)
    r.detail=w[7].."\n"..name(db,body.kind).." #"..body.id.." → "..name(db,b.species).."\n"..
        w[3].." · "..name(db,b.species).." #"..b.bridgeReturn
    if b.bridgeVia then
        r.detail=r.detail.."\n"..w[10].." · "..name(db,b.bridgeViaKind).." #"..b.bridgeVia
        r.note=r.detail
        return r
    end
    local target=by[b.bridgeReturn]
    if target and target.kind==b.species then
        local peak,dual=require("build_peak"),require("build_dual")
        local score=peak.predict(b,body,target,p.buildFamilies)
        if score then
            r.detail=r.detail.."\n"..dual.label(b.focus).." "..score.."/"..peak.goalScore(b,p.buildFamilies)
            if b.secondary then
                r.detail=r.detail.." · "..dual.label(b.secondary).." "..(dual.predict(b,body,target,p.buildFamilies) or "?").."/"..dual.target(b,p.buildFamilies)
            end
        end
    end
    r.note=r.detail
    return r
end
function M.report(p,slot,plan,db,by,row)
    local goal,w=p.builds[slot],M.words()
    local back=goal.bridgeKind~=nil and not goal.bridgeVia
    local high,target=name(db,plan.kind),name(db,goal.species)
    local heading=back and w[2] or w[1]
    local lines={}
    if goal.bridgeVia then
        lines[1]=high.." #"..plan.body.." × "..name(db,goal.bridgeViaKind).." #"..plan.donor.." → "..high
    elseif not back then
        lines[1]=target.." #"..plan.body.." × "..high.." #"..plan.donor.." → "..high
        if plan.via then
            lines[2]=high.." · ≈ Lv."..plan.level.." × "..name(db,plan.viaKind).." #"..plan.via.." → "..high
        end
    end
    lines[#lines+1]=w[3].." · "..target.." #"..plan.uid
    lines[#lines+1]=high..(back and " #"..plan.body or "").." · ≈ Lv."..(plan.viaLevel or plan.level).." × "..target.." → "..target
    local peak,dual=require("build_peak"),require("build_dual")
    local score=dual.label(goal.focus).." "..plan.score.."/"..peak.goalScore(goal,p.buildFamilies)
    if goal.secondary then score=score.." · "..dual.label(goal.secondary).." "..plan.secondary.."/"..dual.target(goal,p.buildFamilies) end
    lines[#lines+1]=score
    lines[#lines+1]=w[4].." · "..plan.before.." → ≈ "..plan.after
    local tasks={}
    for id,n in pairs(plan.training) do
        tasks[#tasks+1]=name(db,by[id].kind).." #"..id.." · Lv."..by[id].level.." → ≈ Lv."..n
    end
    table.sort(tasks)
    for i=#tasks,1,-1 do table.insert(lines,1,tasks[i]) end
    if not back then lines[#lines+1]=w[5] elseif not plan.final then lines[#lines+1]=w[12] end
    local text=table.concat(lines,"\n")
    local pair=row and {a=row.a,b=row.b,species=row.species,required=row.buildRequired,final=row.buildFinal}
    return {status=heading..(row and "" or " · "..w[9]),short=row and heading or w[9],body=plan.body,
        note=text,detail=text,cross=plan,training=plan.training,pair=pair or nil}
end
-- A cold field load has no verified offer. A saved chain can still
-- show training checkpoints for the exact individuals in this roster.
function M.field(p,slot,body,db,by,blocked)
    local goal=p.builds[slot]
    local spare=by[goal.bridgeReturn]
    local via=goal.bridgeVia and by[goal.bridgeVia]
    local gate=require("parent_policy")
    local policy=setmetatable({buildAnchor=body.id,bridgeSlot=slot,buildUse=true,minLevel=1},{__index=p})
    local function eligible(m)
        return m and not (blocked and blocked[m.id]) and gate.eligible(m,policy)
    end
    if eligible(body) and eligible(spare) and (not goal.bridgeVia or eligible(via)) then
        local calc=require("build_bridge")
        local plan
        if via then plan=calc.viaPlan(p,slot,body,via,spare,db)
        else plan=calc.returnPlan(p,slot,body,spare,db) end
        if plan and next(plan.training) then
            plan.donor,plan.body=(via or spare).id,body.id
            return M.report(p,slot,plan,db,by)
        end
    end
    return M.paused(p,slot,body,db,by)
end
function M.tree(db,item,r)
    local c=r.cross
    local n=not c.paused and (c.via and 3 or item.bridgeVia and 2 or item.bridgeKind and 1 or 2) or nil
    local estimate=n and require("synthesis_count").label(n,not c.final,true) or r.status
    local root={id="build",label=name(db,item.species),portraitKind=item.species,actions={},estimate=estimate,
        sections={{label=r.status,text=r.detail,mark="target",role="gold"}}}
    return {rows={root},hints={},text=estimate,scanned=true,currentId=r.body,remaining=n,lowerBound=not c.final,batch=r.pair~=nil}
end
return M
