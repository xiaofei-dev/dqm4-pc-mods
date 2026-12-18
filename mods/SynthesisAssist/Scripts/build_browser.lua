-- Right pane of the build browser. Selecting a team member is read-only.
-- Only the explicit apply buttons and a completed drag can write a slot.
local M={}
local locale=require("synth_locale")
local tr=locale.t
local text={
    ["zh-Hans"]={"概览","血统与成长","技能与饰品","返回队伍","放入","替换","点头像看详情。拖头像放入槽位，拖队名套用整队，拖槽位互换。","对勾表示种类、技能、血统和强化达标。性格与体型按提示调整。"},
    ["zh-Hant"]={"概覽","血統與成長","技能與飾品","返回隊伍","放入","替換","點頭像看詳情。拖頭像放入欄位，拖隊名套用整隊，拖欄位互換。","勾號代表種類、技能、血統與強化達標。性格與體型請依提示調整。"},
    en={"Overview","Lineage & growth","Talents & gear","Back to team","Add to","Replace","Click a portrait to inspect. Drag a portrait to a slot, a team name to apply all, or a slot to swap.","A check means species, talents, lineage and enhancement match. Check size and personality separately."},
    ja={"概要","血統と育成","スキルと装備","チームへ","追加","変更","顔を押して詳細を表示。顔を枠にドラッグして追加、チーム名で一括適用、枠同士で交換。","チェックは種族・スキル・血統・強化が一致。性格とサイズは別に調整してください。"},
    ko={"개요","혈통과 육성","스킬과 장비","팀으로","추가","교체","초상화를 눌러 상세 확인. 초상화나 팀 이름을 칸에 끌어 적용하고 칸끼리 끌어 교환합니다.","체크는 종족, 스킬, 혈통, 강화 일치입니다. 성격과 크기는 따로 조정하세요."},
    de={"Übersicht","Abstammung","Talente & Zubehör","Zum Team","Belegen","Ersetzen","Porträt anklicken für Details. Porträt oder Teamnamen auf einen Platz ziehen. Plätze zum Tauschen ziehen.","Haken für Art, Talente, Abstammung und Verstärkung. Größe und Wesen separat anpassen."},
    fr={"Aperçu","Lignée et élevage","Talents et objets","Équipe","Placer","Remplacer","Cliquez sur un portrait pour les détails. Faites glisser un portrait, un nom d’équipe ou un emplacement vers une case.","La coche valide espèce, talents, lignée et renforcement. Ajustez taille et personnalité séparément."},
    it={"Riepilogo","Stirpe e crescita","Talenti e oggetti","Squadra","Inserisci","Sostituisci","Clic sul ritratto per i dettagli. Trascina un ritratto, un nome squadra o uno slot in una casella.","La spunta indica specie, talenti, stirpe e potenziamento corretti. Regola taglia e personalità a parte."},
    es={"Resumen","Linaje y crianza","Talentos y equipo","Equipo","Añadir","Cambiar","Pulsa un retrato para ver detalles. Arrastra un retrato, nombre de equipo o puesto a una casilla.","La marca confirma especie, talentos, linaje y mejora. Ajusta el tamaño y el carácter por separado."},
}
function M.words() return text[locale.current()] or text.en end
-- The right pane takes half of any resize. Reserve its padding and scrollbar
-- even when a short card does not need the scrollbar yet.
function M.contentWidth(ui)
    return ui.detailBase+math.floor((ui.width-require("mouse_panel").size(ui.state))*.5)-42
end

-- Keep the title, menu, scroll viewport and handbook in the same slots on
-- every build page. Art may load late, so the lead tile always owns its space.
function M.frame(ui,right,row,d,kit,subtitle,role)
    local U=require("mh.ui")
    local add,beside=kit.attach,kit.horizontal
    local function box() return U.construct("VerticalBox") end
    local function line() return U.construct("HorizontalBox") end
    local frame,head,title,lead=box(),line(),box(),line()
    local bar,footer,tools,scroll,list=line(),line(),line(),U.construct("ScrollBox"),box()
    local short=ui.height<510
    local size=short and 35 or 43
    local function caption(parent,s,font,color,h,gap)
        local label=d.strong(d.label(s,font,color))
        add(parent,U.sized(kit.fit(label.w,1),nil,h),gap)
    end
    right:SetContent(frame)
    add(frame,U.sized(head,nil,short and 41 or 43),short and 4 or 6)
    U.vcenter(beside(head,U.sized(lead,size,size),8))
    if not (row.portraitKind and ui.art.icon(lead,row.portraitKind,size,0)) then
        local icon=d.glyph(row.team and "book" or "target",size-10,"gold")
        if icon then U.vcenter(U.pad(lead:AddChildToHorizontalBox(icon),5,0,5,0)) end
    end
    U.fill(U.vcenter(beside(head,title)))
    caption(title,row.heading,short and 14 or 16,"title",short and 21 or 23,1)
    caption(title,subtitle,13,role,19)
    add(frame,bar,short and 3 or 6)
    ui.detailScroll=scroll
    U.fill(add(frame,scroll,short and 2 or 5))
    scroll:AddChild(list)
    add(frame,footer)
    U.fill(beside(footer,tools,4)):SetSize({SizeRule=1,Value=2})
    local function handbook(disabled)
        local sheet=require("monster_effects").copy(locale.current())
        local hint=disabled and {text=sheet.title} or "monsterSheet"
        local b=kit.nav(ui,sheet.title,kit.sheet,"quiet",disabled,28,hint,12,"sky")
        U.fill(beside(footer,b))
        return sheet
    end
    return {head=head,bar=bar,height=short and 23 or 26,scroll=scroll,list=list,tools=tools,handbook=handbook}
end

function M.tabs(ui,kit,frame,section)
    local U=require("mh.ui")
    require("pad_focus").row(ui,"buildSections")
    local labels=M.words()
    for i=1,3 do
        local on=i==section
        local button=kit.nav(ui,labels[i],function() kit.section(i) end,
            on and "selected" or "quiet",not section,frame.height,{text=labels[i]},12,on and "mintInk" or "sky")
        U.fill(kit.horizontal(frame.bar,button,i<3 and 4 or 0))
    end
end

-- Keep three equally sized skill targets on both sides of the member
-- inspection. Long translations can wrap within a cell instead of switching
-- the whole page to a vertical list for just one monster.
function M.talents(ui,d,kit,list,talents,group,team)
    local U=require("mh.ui")
    local links=U.construct("HorizontalBox")
    local code=locale.current()
    local tall=code=="en" or code=="fr" or code=="de" or code=="es" or code=="it"
    local width=M.contentWidth(ui)-(team and 12 or 0)
    kit.attach(list,links,team and 2 or 7)
    for i=1,3 do
        local part=talents[i]
        local link
        if part then
            local name=d.label(part.text,12,"value",true)
            if tall then pcall(function() name.w:SetWrapTextAt(math.floor(width/3)-18) end) end
            local tile=d.surface(team and "odd" or "even",4,1,4)
            tile:SetContent(U.sized(kit.fit(name.w),nil,tall and 34 or 22))
            link=kit.skill(ui,tile,part,group)
        end
        U.fill(kit.horizontal(links,link or U.construct("Spacer"),i<3 and 3 or 0))
    end
end

function M.empty(ui,right,row,d,kit)
    local U=require("mh.ui")
    local model=ui.state.model
    local edit=row and row.actions[1]
    local subtitle=row and model.columns[1].label or tr("没有匹配项","No matches")
    local f=M.frame(ui,right,row or {heading=model.title},d,kit,subtitle,"hint")
    require("pad_focus").row(ui,"details")
    local label=edit and edit.label or tr("新建方案","New build")
    local go=edit and kit.action(ui,edit,row.id) or function() end
    local button=kit.nav(ui,label,go,"primary",not edit or edit.disabled,28,"buildEdit",12,"ink")
    U.fill(kit.horizontal(f.tools,button))
    f.handbook(true)
    M.tabs(ui,kit,f)
    local function note(s,role)
        if s and s~="" then kit.attach(f.list,kit.wrap(d.label(s,13,role)),7) end
    end
    if not row and ui.state.facet=="stars" and ui.state.query=="" then note(model.emptyFavorites,"value") end
    note(model.description,"text")
    if ui.height<510 then note(model.memberHint,"value") end
    if row then note(row.detail,"hint") end
end

-- The forecast is scoped to this team, even for four copies of one species.
-- Reuse the saved build renderer without assigning the preview a real slot.
function M.member(team,n,db)
    local part=team.sections[n+1]
    local c=part.card
    local plan=part.plan or {}
    local result=part.report
    local detail=part.matchText or result and result.detail
    local status=result and result.status or tr("待扫描","Scan needed")
    local row={id=n,teamId=team.id,portraitKind=part.portraitKind,heading=part.label,card=c,teamStatus=part.teamStatus,
        remaining=plan.remaining,estimate=part.estimate or require("synthesis_count").label(nil,false,false),
        sections={{label=tr("目标技能","Target talents"),talents=part.teamTalents},
            {label=status,text=detail,estimateNote=plan.note},
            {label=tr("入队理由","Why this monster").." · "..team.label,role="ok",
                text=part.reason,accessory=part.accessory}}}
    local info=require("build_progress")
    if plan.rows then
        row.previewTree=require("build_tree").fromProjection(plan,db,part.spec,n)
        row.previewTree.title=team.label.." · "..row.previewTree.title
    end
    -- The team forecast may use a different protected UID. A zero on its
    -- tree does not make the individual displayed in the portrait ready.
    local pending=c.secondaryPending or part.teamStatus and part.teamStatus.secondaryPending
    local finished=not pending and team.teamReady[n]~=nil and team.teamReady[n]~=false
    c.status=info.status(c,finished)
    local v=require("build_overview").summary(row,part.spec,db,finished and {finished=true} or nil,nil,plan)
    if pending then
        v.secondaryPending=true
        v.label=require("build_secondary").words()[5]
        if row.remaining==0 then row.remaining,row.estimate=nil,v.label end
    end
    if not v.text or v.text=="" then v.text=part.matchText end
    row.overview=v
    return row
end

function M.team(ui,right,row,d,kit)
    local U=require("mh.ui")
    local pf=require("pad_focus")
    local add,beside,fit,wrap=kit.attach,kit.horizontal,kit.fit,kit.wrap
    local function box() return U.construct("VerticalBox") end
    local function line() return U.construct("HorizontalBox") end
    local function word(host,s,role,size,gap,bold)
        if not s or s=="" then return end
        local t=d.label(s,size or 12,role)
        add(host,wrap(bold and d.strong(t) or t),gap or 4)
    end
    local tip=row.sections[1]
    local frame=M.frame(ui,right,row,d,kit,tip.label,"gold")
    local scroll,list,bar=frame.scroll,frame.list,frame.bar
    pf.row(ui,"details")
    for i,a in ipairs(row.detailActions) do
        local b=kit.nav(ui,a.label,kit.action(ui,a,row.id),i==1 and "primary" or "quiet",a.disabled,frame.height,a.id,12,i==1 and "ink" or "sky")
        U.fill(beside(bar,b,i==3 and 0 or 4))
    end
    local complete=0
    for _,status in ipairs(row.teamStatus or {}) do
        if status.kind=="full" then complete=complete+1 end
    end
    local progress=require("build_progress").copy()[2].."  "..complete.."/"..#row.team.."    ·    "..row.cells[1].text
    U.fill(U.vcenter(beside(frame.tools,fit(d.strong(d.label(progress,12,"value")).w,1))))
    frame.handbook(false)
    word(list,tip.text,"text",13,7)
    for i,id in ipairs(row.team) do
        local part=row.sections[i+1]
        local band=d.surface(i%2==1 and "even" or "odd",6,5,6)
        local block,top=box(),line()
        band:SetContent(block)
        add(list,band,5)
        add(block,top,3)
        pf.row(ui,"inspect"..i,scroll)
        local title=kit.nav(ui,part.label,function() kit.inspect(i) end,"quiet",false,30,
            {text=part.label},12,"sky",id)
        U.fill(U.vcenter(beside(top,title,5)))
        local value=row.forecast and row.forecast[i] or part.estimate or tr("待扫描","Scan needed")
        local countWidth=math.min(134,math.floor(M.contentWidth(ui)*.34))
        U.vcenter(beside(top,U.sized(fit(d.strong(d.label(value,12,"value")).w,3),countWidth,20)))
        word(block,require("team_equipment").describe(part.teamStatus),"value",12,3)
        word(block,require("build_secondary").guide(part.card,true),"gold",12,3,true)
        M.talents(ui,d,kit,block,part.teamTalents,"teamSkills"..i,true)
        word(block,part.reason,"ok",12,1)
    end
    word(list,M.words()[8],"hint",11,6)
    local link=row.sections[#row.sections]
    word(list,link.text,"hint",11,4)
    if link.guideUrl and require("team_guide").valid(link.guideUrl) then
        pf.row(ui,"teamGuideUrl",scroll)
        add(list,kit.nav(ui,link.guideUrl,kit.action(ui,{id="buildTeamGuide"},row.id),
            "quiet",false,27,"buildTeamGuide",11,"sky"),4)
    end
end
return M
