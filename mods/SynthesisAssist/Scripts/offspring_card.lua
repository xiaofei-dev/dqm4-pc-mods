-- A read-only view of the selected pair. Switching the right-hand card never
-- dispatches an action to the planner or changes the selection.
local U=require("mh.ui")
local tr=require("synth_locale").t
local hints=require("hover_panel")
local pf=require("pad_focus")
local M={}

local function add(parent,widget,gap,top)
    return U.pad(parent:AddChildToVerticalBox(widget),0,top or 0,0,gap or 0)
end
local function beside(parent,widget,gap)
    if widget then return U.pad(U.vcenter(parent:AddChildToHorizontalBox(widget)),0,0,gap or 0,0) end
end
local wrap=require("panel_skin").wrap
local function line(parent,gap,top)
    local row=U.construct("HorizontalBox")
    add(parent,row,gap,top)
    return row
end
local function rule(d)
    return U.sized(d.surface("rule",0,0,0),nil,1)
end
local function strong(ui,d,value,size,role)
    return ui.art.strong(d.label(value,size,role)).w
end
-- Approximate the width in Slate units only to choose between inline and
-- stacked layouts. Keep real text intact and let Slate wrap the fill slots.
local function estimated(text,size)
    local count=utf8.len(text) or #text
    return (count*.79+(#text-count)*.29)*size
end
local function space(ui)
    return (ui.detailBase or 383)+math.floor((ui.width-920)*.5)
        -(ui.width>=980 and ui.height>=600 and 56 or 40)
end
local function grade(ui,row,key)
    if type(key)~="string" then return end
    if not key:match("^[A-GSX]$") then
        local n=require("species_route_graph").grade(key)
        if not n then return end
        key=("GFEDCBASX"):sub(n,n)
    end
    local badge=ui.art.surface("badge"..key,6,1,5)
    badge:SetContent(ui.art.strong(ui.art.label(key,12,key=="X" and "rankX" or "title",true)).w)
    beside(row,badge,7)
end

-- Use the game skill ID, never the display language or slot index. A neutral
-- star covers unique trees without a known stat/healing specialization.
function M.iconName(id)
    id=tostring(id or "")
    if id:find("攻撃力アップ",1,true) or id:find("剣",1,true) or id:find("ソード",1,true) then return "skill_sword" end
    if id=="てっぺき" or id:find("守備力アップ",1,true) then return "skill_shield" end
    if id:find("ガード",1,true) then return "skill_guard" end
    if id:find("回復",1,true) then return "skill_heart" end
    if id:find("HPアップ",1,true) then return "skill_hp" end
    if id:find("すばやさアップ",1,true) then return "skill_wing" end
    if id:find("かしこさアップ",1,true) or id:find("MPアップ",1,true) then return "skill_gem" end
    return "skill_star"
end

local function portrait(ui,d,row,kind,size,gap)
    local picture=ui.art.portrait(kind,size)
    if not picture then
        if kind then beside(row,U.sized(U.construct("Spacer"),size+6,size+6),gap) end
        return
    end
    local radius=math.floor(size*.2)+3
    local rim=ui.art.outline(d.surface("rule",1,1,radius+1),d.light and "dayframe" or "sky",.55)
    local inner=d.surface("even",2,2,radius)
    inner:SetContent(picture)
    rim:SetContent(inner)
    beside(row,rim,gap)
end

local function header(ui,body,child,d,expanded,compact)
    if expanded then
        local row=line(body,7,2)
        portrait(ui,d,row,child.portraitKind,compact and 29 or 36,9)
        local name=child.name.." · "..tr("亲本与加点明细","Parents & SP")
        U.fill(beside(row,wrap(strong(ui,d,name,compact and 13 or 15,d.light and "title" or "gold"))))
        add(body,rule(d),4)
        return
    end
    local room=space(ui)
    local pic=compact and 50 or 78
    local row=line(body,compact and 9 or (ui.height>=650 and 18 or 14),3)
    local stack=U.construct("VerticalBox")
    U.fill(beside(row,stack,6))
    local caption=line(stack,5)
    beside(caption,d.glyph("star",15,"gold"),7)
    U.fill(beside(caption,wrap(strong(ui,d,tr("子代详情","Offspring details"),12,"gold"))))
    local title=line(stack,compact and 5 or 8)
    local budget=room-pic-100
    local size=compact and 16 or 19
    if estimated(child.name,size)>budget then size=compact and 14 or 16 end
    local name=strong(ui,d,child.name,size,d.light and "title" or "gold")
    local slot=beside(title,name,8)
    if estimated(child.name,size)>budget then wrap(name); U.fill(slot) end
    grade(ui,title,child.grade)
    if child.plus then beside(title,strong(ui,d,"+"..child.plus,14,"gold")) end
    local badge,glyph
    if child.targetName then
        badge=child.finalGoal and tr("目标","Goal") or tr("%s的路线材料","Ingredient for %s"):format(child.targetName)
        glyph=child.finalGoal and "target" or "path"
    elseif child.newEntry then badge,glyph=tr("新图鉴","New entry"),"book"
    elseif child.fusion then badge,glyph=tr("双材料","Fusion"),"pair" end
    if badge then
        local chip=ui.art.outline(d.surface("green",9,compact and 3 or 4,6),"accent",.32)
        local content=U.construct("HorizontalBox")
        chip:SetContent(content)
        beside(content,ui.art.glyph(glyph,13,"gold"),6)
        local tag=ui.art.strong(ui.art.label(badge,11,"title")).w
        U.fill(beside(content,wrap(tag)))
        local chipSlot=add(stack,chip)
        if estimated(badge,11)<room-pic-60 then pcall(function() chipSlot:SetHorizontalAlignment(1) end) end
    end
    portrait(ui,d,row,child.portraitKind,pic,1)
end

local function section(ui,body,d,glyph,title,ending)
    local row=line(body,6,3)
    beside(row,d.glyph(glyph,16,"gold"),7)
    local tight=estimated(title,13)+estimated(ending or "",10)+55>space(ui)
    -- Slate can put the last glyph of an auto-sized heading on a line of
    -- its own. Only a fill slot has a reliable width for wrapped text.
    local caption=strong(ui,d,title,13,d.light and "title" or "gold")
    local slot=beside(row,caption,9)
    if tight then wrap(caption); U.fill(slot)
    else U.fill(beside(row,rule(d),ending and 8 or 0)) end
    if ending then beside(row,strong(ui,d,ending,10,"hint")) end
end

local function talentHint(ui,widget,part)
    widget:SetVisibility(U.VISIBLE)
    hints.bind(ui,widget,{skill=part.skill,text=part.text})
end

local function skillRow(ui,parent,part,gap,top)
    local row=U.construct("HorizontalBox")
    add(parent,ui.skillHit and ui.skillHit(ui,row,part) or row,gap,top)
    return row
end

local function inherited(ui,body,d,parts,compact,expanded)
    section(ui,body,d,"book",tr("继承技能","Inherited talents"),tr("初始 SP","Starting SP"))
    local gap=expanded and 2 or (compact and 3 or (ui.height>=650 and 8 or 5))
    for _,part in ipairs(parts) do
        local row=skillRow(ui,body,part,gap,gap)
        local side=expanded and 17 or 21
        beside(row,ui.art.glyph(M.iconName(part.skill),side) or U.sized(U.construct("Spacer"),side,side),8)
        local name=part.name or part.text
        local source
        if expanded and part.sources and #part.sources>(part.fusion and 1 or 0) then
            local format=part.fusion and tr("（%s 合成）"," (fusion of %s)") or tr("（由%s进化）"," (evolved from %s)")
            source=format:format(table.concat(part.sources,tr("＋"," + ")))
        end
        local size=expanded and 12 or 13
        local first=part.fusion and tr("双材料","Fusion") or (part.evolved and tr("进化","Evolution"))
        local last=part.graduate and tr("毕业","Endgame")
        local flags=(first and estimated(first,10)+15 or 0)+(last and estimated(last,10)+15 or 0)
        local wide=estimated(name,size)+flags+105>space(ui)
        local inline=source and estimated(name,size)+flags+estimated(source,11)+84<=space(ui)
        local stacked=wide and (first or last)
        local flagRow,flagStack=row,nil
        -- Auto-sized text can wrap a trailing skill level on the next pass.
        -- Only enable wrapping in a width-constrained slot.
        local title=strong(ui,d,name,size,"title")
        if wide then wrap(title) end
        if (source and not inline) or stacked then
            local stack=U.construct("VerticalBox")
            U.fill(beside(row,stack,7))
            if stacked then
                add(stack,title,3)
                flagRow=line(stack)
                if first and last and flags+105>space(ui) then flagStack=stack end
            else
                flagRow=line(stack)
                beside(flagRow,title,7)
            end
            if source then add(stack,wrap(d.label(source,11,"hint").w),0,1) end
        else
            local slot=beside(row,title,7)
            if wide then U.fill(slot) end
        end
        local function flag(value,ink,background)
            local chip=ui.art.outline(d.surface(background,5,2,4),d.light and ("day"..ink) or ink,.26)
            chip:SetContent(strong(ui,d,value,10,ink))
            beside(flagRow,chip,5)
        end
        if first then flag(first,"accent","groupSafe") end
        if flagStack then flagRow=line(flagStack,0,2) end
        if last then flag(last,"rankS","badgeS") end
        if inline then U.fill(beside(row,wrap(d.label(source,11,"hint").w),6))
        elseif not wide and not source then U.spacer(row) end
        if part.points~=nil then
            beside(row,strong(ui,d,tostring(part.points),14,"title"),4)
            beside(row,d.label("SP",10,"hint").w)
        end
        talentHint(ui,row,part)
        if not expanded then add(body,rule(d)) end
    end
end

-- Use the actual allocations, not a split of the total. If the model lacks
-- any of the required information keep its original spending section intact.
local function parentAllocations(child)
    local parents,groups,total=0,{{sum=0},{sum=0}},0
    for _,item in ipairs(child.sections) do
        if item.kind=="parent" then parents=parents+1
        elseif item.kind=="spent" then
            if not item.talents or #item.talents==0 then return end
            for _,part in ipairs(item.talents) do
                local list=groups[part.parentIndex]
                if not list or type(part.amount)~="number" or not part.name then return end
                list[#list+1]=part
                list.sum=list.sum+part.amount
                total=total+part.amount
            end
        end
    end
    if parents==2 and total==child.cost then return groups end
end

local function parentRow(ui,body,d,item,name,spend,compact)
    local row=line(body,5,3)
    portrait(ui,d,row,item.portraitKind,compact and 33 or 42,9)
    local stack=U.construct("VerticalBox")
    U.fill(beside(row,stack))
    local top=line(stack,2)
    beside(top,d.label(item.label,11,"hint").w,7)
    local cost=spend and ("+%d SP"):format(spend.sum)
    local tight=name and estimated(item.label,11)+estimated(name,13)+182>space(ui)
    if tight then
        U.spacer(top)
        if cost then beside(top,strong(ui,d,cost,12,"value")) end
        top=line(stack,2)
    end
    local extra=item.text or ""
    if name and name~="" then
        -- All translations put the display name first. Leave the rest,
        -- including favourite/party tags and the full ID, untouched.
        if extra:sub(1,#name)==name then extra=extra:sub(#name+1):gsub("^%s+",""):gsub("^　","") end
        local title=strong(ui,d,name,13,"title")
        local slot=beside(top,title,6)
        if tight then wrap(title); U.fill(slot) end
        grade(ui,top,item.grade)
        if not tight then U.spacer(top) end
    else
        grade(ui,top,item.grade)
        U.spacer(top)
    end
    if cost and not tight then beside(top,strong(ui,d,cost,12,"value")) end
    if extra~="" then add(stack,wrap(d.label(extra,11,"hint").w)) end
    for _,part in ipairs(spend or {}) do
        local allocation=skillRow(ui,stack,part,0,3)
        beside(allocation,ui.art.glyph(M.iconName(part.skill),15),5)
        U.fill(beside(allocation,wrap(d.label(part.name.."  +"..part.amount,11,"text").w)))
        talentHint(ui,allocation,part)
    end
    add(body,rule(d),4)
end

local function omitted(ui,body,d,parts,compact,expanded)
    add(body,U.construct("Spacer"),compact and 5 or (ui.height>=650 and 16 or 11))
    section(ui,body,d,"minus",tr("未继承技能","Not inherited"))
    local row,used=nil,0
    for _,part in ipairs(parts) do
        local name=(expanded and part.text) or part.name or part.text
        local size=estimated(name,12)+28
        if not row or used+size+10>space(ui) then
            row=line(body,4)
            used=0
        else beside(row,U.sized(d.surface("rule",0,0,0),1,12),9) end
        local item=U.construct("HorizontalBox")
        local slot=beside(row,ui.skillHit and ui.skillHit(ui,item,part) or item,9)
        local wide=size>=space(ui)-15
        if wide then U.fill(slot) end
        beside(item,d.glyph("minus",13,"warn"),4)
        local title=d.label(name,12,"hint").w
        local labelSlot=beside(item,title)
        if wide then wrap(title); U.fill(labelSlot) end
        talentHint(ui,item,part)
        used=used+size+10
    end
end

local function note(ui,body,d,item)
    local row=line(body,5,3)
    if item.portraitKind then ui.art.icon(row,item.portraitKind,35)
    elseif item.role=="warn" then beside(row,d.glyph("warning",15,"warn"),6) end
    local text=U.construct("VerticalBox")
    U.fill(beside(row,text))
    local title=line(text,2)
    U.fill(beside(title,wrap(strong(ui,d,item.label,12,item.role or "gold")),6))
    grade(ui,title,item.grade)
    if item.talents then
        for _,part in ipairs(item.talents) do
            local w=wrap(d.label(part.text,12,"text").w)
            add(text,w,3)
            talentHint(ui,w,part)
        end
    elseif item.text then add(text,wrap(d.label(item.text,12,"text").w)) end
    add(body,rule(d),4)
end

local function richCard(ui,contents,child,d,button,change)
    local state=ui.state
    if state.parentDetails~=child then state.parentDetails=nil end
    local expanded=state.parentDetails~=nil
    local compact=ui.width<900 or ui.height<570
    local scroll=U.construct("ScrollBox")
    ui.detailScroll=scroll
    U.fill(add(contents,scroll,6))
    local body=U.construct("VerticalBox")
    scroll:AddChild(body)
    header(ui,body,child,d,expanded,compact)
    if child.estimate then
        add(body,wrap(strong(ui,d,child.estimate,compact and 12 or 13,"value")),6)
    end
    if child.seedHint then
        add(body,wrap(d.label(child.seedHint,compact and 11 or 12,"text").w),7)
    end
    if expanded then
        -- Keep exact ownership, fusion/evolution sources and per-parent
        -- allocations accessible even when tooltips are disabled.
        local groups=parentAllocations(child)
        local index=0
        for _,item in ipairs(child.sections) do
            if item.kind=="parent" then
                index=index+1
                parentRow(ui,body,d,item,child.parentNames and child.parentNames[index],groups and groups[index],compact)
            end
        end
        for _,item in ipairs(child.sections) do
            if item.kind=="inherited" and item.talents then inherited(ui,body,d,item.talents,compact,true)
            elseif item.kind=="omitted" and item.talents then omitted(ui,body,d,item.talents,true,true)
            elseif item.kind~="parent" and not (item.kind=="spent" and groups) then note(ui,body,d,item) end
        end
    else
        for _,item in ipairs(child.sections) do
            if item.kind=="inherited" then inherited(ui,body,d,item.talents,compact)
            elseif item.kind=="omitted" then omitted(ui,body,d,item.talents,compact)
            elseif item.kind~="spent" and item.kind~="parent" and item.kind~="target" then note(ui,body,d,item) end
        end
    end
    add(contents,rule(d),8)
    local foot=line(contents,1)
    beside(foot,d.glyph("gem",15,"gold"),6)
    local cost=tr("合成前投入 %d SP","%d SP planned"):format(child.cost or 0)
    U.fill(beside(foot,wrap(strong(ui,d,cost,compact and 11 or 13,"gold")),5))
    pf.row(ui,"details")
    local title=expanded and tr("子代详情","Offspring details") or tr("亲本与加点明细","Parents & SP")
    local font=compact and 10 or 11
    local buttonWidth=math.min(space(ui)-82,math.max(compact and 130 or 148,math.ceil(estimated(title,font)+37)))
    if estimated(title,font)+35>buttonWidth then font=10 end
    local arrow=estimated(title,font)+35<=buttonWidth and (expanded and "left" or "right") or nil
    local frame=button(ui,title,function()
        change(ui,function()
            if expanded then state.parentDetails=nil else state.parentDetails=child end
        end)
    end,d.light and "parchment" or "quiet",false,buttonWidth,30,nil,
        {after=arrow,tint=d.light and "daygold" or "gold",strong=true,size=font})
    beside(foot,frame)
end

-- Use the original localized description of every section, including SP,
-- parent IDs and warnings. A partial rich card must never remain clickable.
local function textCard(ui,contents,child,d)
    local scroll=U.construct("ScrollBox")
    ui.detailScroll=scroll
    ui.state.parentDetails=nil
    U.fill(add(contents,scroll))
    pf.row(ui,"details",scroll)
    local function paragraph(value,title)
        if value==nil or value=="" then return end
        local text=tostring(value)
        local ok,label=pcall(d.label,text,title and 14 or 13,title and "title" or "text")
        if not ok then label=U.text(text,13,d.light and "background" or "text") end
        scroll:AddChild(wrap(label.w))
    end
    paragraph(child.heading or child.name,true)
    paragraph(child.parents)
    paragraph(child.estimate)
    paragraph(child.seedHint)
    for _,item in ipairs(child.sections or {}) do
        paragraph(item.label,true)
        if item.text and item.text~="" then paragraph(item.text)
        else
            for _,part in ipairs(item.talents or {}) do paragraph(part.text or part.name) end
        end
    end
    paragraph(tr("合成前投入 %d SP","%d SP planned"):format(child.cost or 0),true)
end

function M.mount(ui,contents,child,d,button,change)
    local panel=U.construct("VerticalBox")
    local ok,err=require("detail_region").attempt(ui,richCard,panel,child,d,button,change)
    if ok then U.fill(add(contents,panel))
    else
        print("[SynthesisAssist] Offspring text fallback: "..tostring(err).."\n")
        textCard(ui,contents,child,d)
    end
end
return M
