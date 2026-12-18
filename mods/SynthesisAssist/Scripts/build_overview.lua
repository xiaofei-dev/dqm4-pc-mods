-- Keep the active slot's decision and its reference material separate.
-- The full species handbook and tree remain independent detail screens.
local M={}
local locale=require("synth_locale")
local tr=locale.t
local peak=require("build_peak")
local progress=require("build_progress")
local labels={
    ["zh-Hans"]={"编辑血统","六维满值","预计满值","先查看方案树中的双亲与血统要求"},
    ["zh-Hant"]={"編輯血統","六維滿值","預計滿值","先查看方案樹中的雙親與血統要求"},
    en={"Edit lineage","At cap","Projected","Check the parents and lineage in the plan tree."},
    ja={"血統を編集","上限到達","到達予測","計画ツリーで親と血統の条件を確認してください。"},
    ko={"혈통 편집","상한 도달","도달 예상","계획도에서 부모와 혈통 조건을 확인하세요."},
    de={"Abstammung","Am Limit","Prognose","Prüfe Eltern und Abstammung im Zuchtplan."},
    fr={"Modifier la lignée","Au plafond","Prévision","Vérifiez les parents et la lignée dans le plan."},
    it={"Modifica stirpe","Al limite","Previsione","Controlla i genitori e la stirpe nel piano."},
    es={"Editar linaje","Al máximo","Previsión","Comprueba los progenitores y el linaje en el plan."},
}
local function words() return labels[locale.current()] or labels.en end
local stages={
    ["zh-Hans"]={"当前个体","本批预计","尚未确定本体","下一步"},
    ["zh-Hant"]={"目前個體","本批預估","尚未確定本體","下一步"},
    en={"Current monster","Batch forecast","No individual confirmed yet","Next step"},
    ja={"現在の個体","今回の予測","対象の個体は未確定","次の手順"},
    ko={"현재 개체","이번 배합 예상","개체 미확정","다음 단계"},
    de={"Aktuelles Monster","Zuchtprognose","Noch kein Monster bestätigt","Nächster Schritt"},
    fr={"Monstre actuel","Résultat prévu","Aucun individu confirmé","Étape suivante"},
    it={"Mostro attuale","Esito previsto","Nessun esemplare confermato","Passo successivo"},
    es={"Monstruo actual","Previsión del lote","Ejemplar sin confirmar","Siguiente paso"},
}
local reorder={
    ["zh-Hans"]={"移动到","互换"},["zh-Hant"]={"移動至","交換"},
    en={"Move to","Swap"},ja={"移動","入替"},ko={"이동","교환"},
    de={"Verschieben","Tauschen"},fr={"Déplacer","Échanger"},
    it={"Sposta","Scambia"},es={"Mover a","Cambiar"},
}
function M.summary(row,item,db,result,p,plan,byId)
    local c,step=row.card,row.sections[2]
    local l=require("build_peak_text")()
    local key=db.species[item.species].catalogId or item.species
    local target=peak.limit(key,c.focus,c.size,c.cap,c.goalScore,peak.targetNature(c.focus))
    local view={label=step.label,text=step.text,hints=plan.hints,footnote=step.estimateNote,seedHint=plan.seedHint,batch=plan.batch,
        target=l[1][c.focus].." "..(target or "–"),nature=l[2][c.focus]}
    if result and (result.seedLimit or result.retryNotice) then
        view.label,view.text,view.hints=result.short,result.detail,nil
        return view
    end
    if result and result.cross then
        view.label,view.text,view.hints=result.status,result.detail,nil
        return view
    end
    if plan.waiting then
        -- The acquisition instructions are already in the first action.
        -- Keep the complete SP recipe on the tree's talent page.
        view.label,view.text,view.hints=plan.waiting.status,plan.waiting.detail,nil
        return view
    end
    if not result then return view end
    if result.finished then
        if result.secondaryPending then
            local w=require("build_secondary").words()
            view.label,view.text,view.secondaryPending=w[5],w[6],true
        else
            view.label=progress.copy()[c.trained and 2 or 1]
            view.text=c.nextStep
        end
        view.locked=true
    elseif not result.condition and not result.pair and not result.needsScan and result.body and p and p.buildAnchors
        and p.buildAnchors[result.body]==row.id and p.builds and p.builds[row.id] and byId[result.body] then
        -- The older detail string contains the whole family tree. Show the
        -- immediate blocker here and leave the relatives on the tree page.
        local check=peak.check(p,row.id,byId[result.body])
        if check then
            if check.breed and not p.buildMaxPlus then view.text=l[18]
            elseif not check.known then view.text=l[11]
            else view.text=result.note or (not check.direct and l[19]) or words()[4] end
        end
    end
    return view
end

function M.mount(ui,right,row,d,kit)
    local U=require("mh.ui")
    local pf=require("pad_focus")
    local panel=require("mouse_panel")
    local add,beside,fit,wrap=kit.attach,kit.horizontal,kit.fit,kit.wrap
    local c,v=row.card,row.overview
    local growth=c.growth and c.growth.growth
    local l,w=require("build_peak_text")(),words()
    local function box() return U.construct("VerticalBox") end
    local function line() return U.construct("HorizontalBox") end
    local function rule(parent,gap) add(parent,U.sized(d.surface("rule",0,0,0),nil,1),gap or 6) end
    local function paragraph(parent,text,role,size,gap,bold)
        if not text or text=="" then return end
        local label=d.label(text,size or 12,role)
        add(parent,wrap(bold and d.strong(label) or label),gap or 4)
    end
    local function cell(text,font,role,bold,height,align)
        local t=d.label(text,font,role,align==nil)
        if bold then d.strong(t) end
        return U.sized(fit(t.w,align or 2),nil,height or 19)
    end
    local browser=require("build_browser")
    local ink=v.secondaryPending and "warn" or row.remaining==nil and "hint" or row.remaining==0 and "ok" or "value"
    local frame=browser.frame(ui,right,row,d,kit,row.estimate,ink)
    local labels=browser.words()
    local section=ui.state.buildSection or 1
    local manage,tools,scroll,list=line(),frame.tools,frame.scroll,frame.list
    local function action(index,parent,primary,label)
        local a=row.detailActions[index]
        local control=kit.nav(ui,label or a.label,kit.action(ui,a,row.id),primary and "primary" or "quiet",
            a.disabled,parent==manage and 25 or 28,a.id,12,primary and "ink" or "sky")
        U.fill(beside(parent,control,index%2==0 and 0 or 4))
    end
    -- The same four drop targets are accessible without a drag. A saved
    -- build is moved or exchanged, a recommended member replaces one slot.
    local function destinations(parent,source)
        local code=locale.current()
        local verbs=reorder[code] or reorder.en
        local width=math.floor(browser.contentWidth(ui)/(source and 4 or 6))-6
        for n=1,4 do
            local slot=ui.state.model.rows[n]
            local verb=source and verbs[slot.portraitKind and 2 or 1] or labels[slot.portraitKind and 6 or 5]
            local title=verb.." #"..n
            local apply=source and kit.action(ui,{id="buildSwap",discardEdits=true},{from=source,slot=n})
                or function() kit.place(n) end
            local b=kit.nav(ui,title,apply,"quiet",source==n,28,{title=title,text=slot.label},12,"sky")
            local entry=ui.nav.row[#ui.nav.row]
            if entry and type(entry.label)=="table" and entry.label.w then
                pcall(function() entry.label.w:SetWrapTextAt(width) end)
            end
            U.fill(beside(parent,b,n<4 and 4 or 0))
        end
    end
    if row.teamId then
        pf.row(ui,"details")
        local back=kit.nav(ui,labels[4],function() kit.inspect(nil) end,
            "quiet",false,27,"teamBack",12,"sky")
        U.vcenter(beside(frame.head,U.sized(back,96,27)))
        destinations(tools)
    else
        if section==1 then
            pf.row(ui,"details",scroll)
            action(1,manage)
            action(2,manage)
        end
        pf.row(ui,"details")
        local title=require("training_text").words().open
        local use=kit.nav(ui,title,kit.action(ui,{id="openItems"},{uid=c.uid,slot=row.id}),
            "quiet",not c.uid,28,"openItems",12,"sky")
        U.vcenter(beside(frame.head,U.sized(use,math.min(122,panel.buttonWidth(title,80)),28)))
        action(3,tools,true)
        action(4,tools,false,w[1])
    end
    local sheet=frame.handbook(false)
    browser.tabs(ui,kit,frame,section)
    local stage=stages[locale.current()] or stages.en
    local function goalFields()
        local goal=line()
        add(list,goal,5)
        local function field(label,value,weight)
            local pair=box()
            U.fill(beside(goal,pair,3)):SetSize({SizeRule=1,Value=weight})
            add(pair,cell(label,11,"hint",false,16,1))
            add(pair,cell(value,12,"value",true,19,1))
        end
        field(progress.copy()[7],v.target,2)
        field(l[20],v.nature.." (+200)",2.5)
        field(l[21],c.size,1)
        field(l[12],c.cap and "+"..c.cap or l[11],1.25)
    end
    if row.teamStatus then
        paragraph(list,require("team_equipment").describe(row.teamStatus),"value",12,4,true)
    end
    local lineage=require("build_secondary")
    local guide=row.teamId and lineage.guide(c)
    if guide and (section==3 or section==1 and not (c.uid or growth)) then
        paragraph(list,guide,"gold",12,4,true)
    end
    local score=c.score or growth and growth.rows[c.focus].score
    local ancestry=score and score.."/"..c.goalScore or l[11]
    local enhancement=c.plus and c.cap and "+"..c.plus.."/"..c.cap or l[11]
    if section==1 or section==2 then
        if c.uid or growth then
            local current=stage[1]..(c.uid and "  ·  ID "..c.uid or "")
            if section==2 then current=current.."  ·  "..l[6].." "..ancestry.."  ·  "..l[12].." "..enhancement end
            paragraph(list,current,"gold",12,section==2 and 5 or 2,true)
            if section==2 then
                paragraph(list,c.secondaryLine,c.secondaryMet and "ok" or "warn",12,4,true)
            end
        else
            paragraph(list,stage[3],"hint",12,5)
            if section==1 and not guide then paragraph(list,c.secondaryLine,"value",12,4,true) end
        end
    end
    if section==1 and (c.uid or growth) then
        local metrics=line()
        add(list,metrics,7)
        local function metric(label,value,met,first)
            if not first then U.vcenter(beside(metrics,U.sized(d.surface("rule",0,0,0),1,29),3)) end
            local col=box()
            U.fill(beside(metrics,col,3))
            add(col,cell(label,11,"hint",false,16))
            add(col,cell(value,14,met and "ok" or "value",true,21))
        end
        metric(c.secondary and lineage.primary().." · "..l[1][c.focus] or l[6],ancestry,score and score>=c.goalScore,true)
        if c.secondary then
            local title=lineage.words()[1].." · "..l[1][c.secondary]
            metric(title,(c.secondaryScore or "–").."/"..(c.secondaryGoal or "–"),c.secondaryMet)
        end
        metric(l[12],enhancement,c.plus and c.plus==c.cap)
        metric(growth and growth.level==1 and w[3] or w[2],
            growth and not growth.partial and growth.capped and growth.capped.."/6" or l[11],growth and growth.full)
    end
    if section==1 or section==2 then
        local band=d.surface("even",8,6,6)
        local nextStep=box()
        band:SetContent(nextStep)
        add(list,band,7)
        local state=line()
        add(nextStep,state,2)
        local tint=v.secondaryPending and "warn" or v.locked and "ok" or "gold"
        local mark=d.glyph(v.locked and "lock" or "target",14,tint)
        if mark then U.vcenter(beside(state,mark,5)) end
        local heading=v.locked and v.label or (v.batch and stage[2] or stage[4]).." · "..v.label
        U.fill(beside(state,wrap(d.strong(d.label(heading,12,tint)))))
        if section==1 and row.previewTree then
            pf.row(ui,"previewPlan",scroll)
            local title=tr("方案树","Plan tree")
            local link=kit.nav(ui,title,function() kit.openGuide(row.previewTree) end,
                "quiet",false,24,"buildPlan",12,"sky")
            U.vcenter(beside(state,U.sized(link,math.min(106,panel.buttonWidth(title,70)),24)))
        end
        if not row.teamId then
            if row.recoverId then
                pf.row(ui,"previewRecover",scroll)
                add(nextStep,kit.nav(ui,row.recoverLabel,kit.action(ui,{id="recoverBuild"},row.id),"primary",false,26,"recoverBuild",12,"ink"),4)
            elseif row.canStartFresh then
                pf.row(ui,"previewFresh",scroll)
                local action={id="freshBuild",bodyId=row.bodyId,reworkToken=row.reworkToken}
                local title=require("build_strategy").another().label
                local link=kit.nav(ui,title,kit.action(ui,action,row.id),"quiet",false,26,"freshBuild",12,"sky")
                add(nextStep,link,4)
            end
        end
        paragraph(nextStep,section==2 and not v.locked and row.sections[2].text or v.text,"text",13,3)
        paragraph(nextStep,c.trainingNotice,"warn",12,4)
        paragraph(nextStep,v.seedHint,"value",12,2)
        paragraph(nextStep,v.seedBand,"value",12,2)
        if section==2 then
            paragraph(list,peak.hint().." · "..(guide and lineage.primary().." " or "")..l[1][c.focus],"gold",12,3,true)
            goalFields()
            paragraph(list,c.lineageGoal or c.goal,"text",12,6)
            paragraph(list,c.secondaryExample,"value",12,4)
            paragraph(list,c.warning,"warn")
            if c.growth then
                rule(list)
                paragraph(list,stage[1].." · "..c.growth.label,c.growth.role,12,4,true)
                if c.secondary then paragraph(list,require("build_secondary").tableHint(),"hint",11,4) end
                require("build_card").table(d,list,c.growth,add,beside,fit,wrap,browser.contentWidth(ui))
            end
            return
        end
        for _,hint in ipairs(v.hints or {}) do
            paragraph(nextStep,hint.label,"gold",12,2,true)
            paragraph(nextStep,hint.text,"text",12,2)
        end
        paragraph(nextStep,v.footnote,"hint",11,1)

        goalFields()
    end
    local skills=row.sections[1]
    paragraph(list,skills.label,"gold",12,2,true)
    browser.talents(ui,d,kit,list,skills.talents,"teamSkills1")

    if section==3 then
        for _,part in ipairs(row.sections) do
            if part.accessory or part.role=="ok" and not part.growth and part.text then
                paragraph(list,part.label,"gold",12,2,true)
                paragraph(list,part.text,"text",13,5)
                local gear=part.accessory
                if gear then
                    local band,items=d.surface("even",7,6,5),box()
                    band:SetContent(items)
                    add(list,band,6)
                    paragraph(items,gear.title.."  ·  "..gear.bonus,"value",13,2,true)
                    paragraph(items,gear.traits,"text")
                    paragraph(items,gear.note,"hint",11,2)
                end
            end
        end
        -- Use the same talent descriptions as the dedicated skill page.
        for _,part in ipairs(skills.talents) do
            local tree=require("talent_details").get(ui.state.model.monsterCatalog,part.skill)
            if tree and #tree.rows>0 then
                rule(list)
                paragraph(list,tree.name,"gold",12,3,true)
                for _,move in ipairs(tree.rows) do
                    local name=move.kind=="stat" and move.description or move.name
                    local unlock=line()
                    add(list,unlock,2)
                    beside(unlock,U.sized(cell(tostring(move.sp).." SP",12,"value",true,19,3),55),8)
                    U.fill(beside(unlock,wrap(d.label(name or "–",12,"text"))))
                end
            end
        end
        return
    end
    rule(list)
    paragraph(list,c.label,"gold",12,4,true)
    if #c.stats==6 then
        require("build_card").stats(d,list,c,add,beside,fit)
    else paragraph(list,sheet.unavailable,"hint") end
    if #c.traits>0 then
        paragraph(list,tr("固有特性","Innate traits").." · "..c.size.."   "..table.concat(c.traits," / "),"text",12,7)
    end
    for _,part in ipairs(row.sections) do
        if part.role=="ok" and not part.growth and part.text then
            rule(list)
            paragraph(list,part.label,"gold",12,3,true)
            paragraph(list,part.text,"text",12,4)
            if part.accessory then
                paragraph(list,part.accessory.title.."  ·  "..part.accessory.bonus,"value",12,2)
                paragraph(list,part.accessory.traits,"text")
            end
        end
    end
    if not row.teamId then
        rule(list)
        local swap=line()
        pf.row(ui,"buildSwap",scroll)
        destinations(swap,row.id)
        add(list,swap,4)
        add(list,manage,3)
    end
end
return M
