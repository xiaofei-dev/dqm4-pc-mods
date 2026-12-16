-- A detail card is a separate focus region. Replacing it must
-- not reconstruct the search edit, list, scroll offset or input shield.
local M={}
function M.mark(ui)
    return {buttons=#ui.group.buttons,focus=#ui.group.focus,fields=#ui.group.fields,rows=ui.nav and #ui.nav.rows or 0,
        hints=#(ui.hintTargets or {})}
end

-- Build a rich card off the visible tree. On a missing widget method, remove
-- all controls registered by that card before attaching its text fallback.
-- The list, its selected row and the modal input owner must stay unchanged.
function M.attempt(ui,render,...)
    local mark=M.mark(ui)
    local nav,index,scroll=ui.nav,ui.skillIndex,ui.detailScroll
    local row,padScroll,hint=nav and nav.row,nav and nav.scroll,nav and nav.hint
    local ok,err=pcall(render,ui,...)
    if not ok then
        local function truncate(list,count)
            for i=#list,count+1,-1 do list[i]=nil end
        end
        truncate(ui.group.buttons,mark.buttons)
        truncate(ui.group.focus,mark.focus)
        truncate(ui.group.fields,mark.fields)
        if ui.hintTargets then truncate(ui.hintTargets,mark.hints) end
        if nav then
            for i=#nav.rows,mark.rows+1,-1 do
                nav.keys[nav.rows[i].key]=nil
                nav.rows[i]=nil
            end
            nav.row,nav.scroll,nav.hint=row,padScroll,hint
        end
        ui.nav,ui.skillIndex,ui.detailScroll=nav,index,scroll
    end
    return ok,err
end

local function replace(list,first,last,items)
    for i=last,first+1,-1 do table.remove(list,i) end
    for i,v in ipairs(items) do table.insert(list,first+i,v) end
    return first+#items
end

function M.swap(U,ui,selected,render)
    local tree,group,nav,targets=U.tree,ui.group,ui.nav,ui.hintTargets or {}
    local start,stop=ui.cardStart,ui.cardStop
    local temp=U.newGroup()
    U.tree=ui.widget.WidgetTree
    ui.group,ui.nav,ui.hintTargets=temp,nil,{}
    ui.skillIndex,ui.detailScroll,ui.updateGoal=nil,nil,nil
    -- The target-count control lives only on talent rows. Its value was
    -- captured into state.draft before the swap. Keep the search edit intact.
    if ui.state.model.goalSections then
        ui.edits.copies=nil
        if ui.numbers then ui.numbers.copies=nil end
    end
    local ok,err=pcall(render,ui,nil,selected)
    local newNav,newHints,card=ui.nav,ui.hintTargets,ui.pendingDetail
    U.tree,ui.group,ui.nav,ui.hintTargets=tree,group,nav,targets
    ui.pendingDetail=nil
    if not ok then error(err) end
    assert(card and newNav)
    ui.detailBox:SetContent(card)
    stop.buttons=replace(group.buttons,start.buttons,stop.buttons,temp.buttons)
    stop.focus=replace(group.focus,start.focus,stop.focus,temp.focus)
    stop.fields=replace(group.fields,start.fields,stop.fields,temp.fields)
    stop.hints=replace(targets,start.hints,stop.hints,newHints)
    stop.rows=replace(nav.rows,start.rows,stop.rows,newNav.rows)
    nav.keys={}
    for index,row in ipairs(nav.rows) do
        row.index=index
        nav.keys[row.key]=row
    end
    if nav.row then
        nav.row=nav.keys[nav.row.key]
        nav.scroll=nav.row and nav.row[1] and nav.row[1].padScroll
    end
    pcall(function() ui.detailBox:ForceLayoutPrepass() end)
end
return M
