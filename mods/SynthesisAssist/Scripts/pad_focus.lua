-- Logical focus only. The game's real focus stays on the modal shield.
-- Register the same enabled actions the mouse uses, without simulating clicks.
local M={}
function M.row(ui,key,scroll,hint)
    local n=ui.nav or {rows={},keys={}}
    ui.nav=n
    local r=n.keys[key]
    if not r then
        r={key=key,index=#n.rows+1}
        -- These keys are reused by every detail card. Remember which item
        -- they belonged to even when the same state is filtered in place.
        if key=="details" or key=="completionLock" or key=="teamGuideUrl" or
            key=="buildSections" or key=="buildSwap" or key=="previewPlan" or key=="previewFresh" or key=="previewRecover" or key:match("^inspect%d+$") or
            key:match("^skill%d+$") or key:match("^teamSkills%d+$") or (key=="footer" and ui.goalDeck) then
            r.owner=ui.state.selected
        end
        n.rows[r.index],n.keys[key]=r,r
    end
    n.row,n.scroll,n.hint=r,scroll,hint
    return r
end

function M.add(ui,b,hint)
    if not ui.nav then M.row(ui,"head") end
    local n=ui.nav
    local r=n.row
    b.padRow,b.padCol,b.padScroll,b.padHint=r,#r+1,n.scroll,hint or n.hint
    r[b.padCol]=b
    return b
end

local function enabled(b) return b and b.enabled~=false end
local function nearest(r,col)
    if not r then return end
    -- A vertical move or a redraw can only reach Cancel, never Start.
    if r.key=="confirm" then return r[1] end
    col=math.min(#r,col or 1)
    for d=0,#r do
        if enabled(r[col-d]) then return r[col-d] end
        if enabled(r[col+d]) then return r[col+d] end
    end
end

function M.bind(ui,previous)
    local n=ui.nav
    if not n then return end
    local s=ui.state
    local c=s.confirm
    n.screen=table.concat({s.model.screen=="builds" and s.model.key or s.model.screen or "",s.rulePage or "",tostring(s.page or 1),
        c and (c.skill and "skill" or c.section or "confirm") or "",s.facet or ""},"/")
    local old=previous and previous.nav
    local prior=old and old.focus
    -- Applying a team or duplicating a build selects the destination slot.
    -- Reusing focus on the old row would make X act on a different monster.
    local newSlot=s.model.key=="builds" and s.model.selectedId and previous and previous.state
        and previous.state.selected~=s.selected
    local keepRank=ui.goalDeck and prior and prior.padRow.key=="rank"
    if not c and s.returnFocus then
        -- The requested control wins over focus inherited from a redraw.
        -- If it disappeared, prefer the selected item over an adjacent action.
        local mark=s.returnFocus
        s.returnFocus=nil
        local r=n.keys[mark.row]
        if r and (mark.selected==nil or mark.selected==s.selected) and enabled(r[mark.col or 1]) then
            n.focus=nearest(r,mark.col)
        end
    elseif not newSlot and old and (old.screen==n.screen or keepRank) and prior and previous.padActive then
        local r=n.keys[prior.padRow.key]
        if r and r.owner==prior.padRow.owner then n.focus=nearest(r,prior.padCol) end
    end
    -- A redraw can select a different individual without changing screens.
    -- Do not tint or invoke a previously focused row next to someone else's card.
    if n.focus and n.focus.padRow[1].listItem
        and n.focus.padRow~=n.keys["row:"..tostring(s.selected)] then n.focus=nil end
    n.focus=n.focus or nearest(n.keys.confirm) or nearest(n.keys.totals)
    if not n.focus and (ui.goalDeck or s.model.teamBrowser or (not s.selected and (s.model.queryable or s.model.facets))) then
        -- With no matches, keep focus on the active filter. The first setting
        -- can clear all goals and must never be the fallback for an empty list.
        local filters=n.keys.facets or n.keys.query or n.keys.subtabs
        n.focus=nearest(n.keys["row:"..tostring(s.selected)]) or nearest(filters,filters and filters.active)
    end
    if not n.focus then
        for _,r in ipairs(n.rows) do
            local b=nearest(r)
            if b and b.w==ui.focusRow then n.focus=b; break end
            if b and (b.listItem or r.key:match("^field:") or r.key:match("^priority:")) then
                n.focus=n.focus or b
            end
        end
    end
    if not n.focus then
        for _,r in ipairs(n.rows) do
            if r.key~="head" and nearest(r) then n.focus=nearest(r); break end
        end
    end
    n.focus=n.focus or nearest(n.keys.head)
    return n.focus
end

function M.move(n,key)
    local b=n.focus
    if not b then return end
    local r,col=b.padRow,b.padCol
    local step=(key=="left" or key=="up") and -1 or 1
    if key=="left" or key=="right" then
        for i=col+step,step>0 and #r or 1,step do
            if enabled(r[i]) then n.focus=r[i]; return n.focus end
        end
    elseif key=="up" or key=="down" then
        for d=1,#n.rows-1 do
            local dest=n.rows[1+(r.index-1+step*d)%#n.rows]
            local item=nearest(dest,col)
            if item then n.focus=item; return item end
        end
    end
end

function M.tab(n,event)
    local main=event=="nextTab" or event=="prevTab"
    local r
    if main then r=n.keys.tabs
    else r=n.keys.subtabs or n.keys.rules or n.keys.reviewTabs or n.keys.facets or n.keys.filters end
    if not r then return end
    local step=(event=="nextTab" or event=="nextSub") and 1 or -1
    for d=1,#r-1 do
        local b=r[1+((r.active or 1)-1+step*d)%#r]
        if enabled(b) then return b end
    end
end
return M
