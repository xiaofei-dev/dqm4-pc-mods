local tr=require("synth_locale").t
local priorities=require("synthesis_priorities")
-- Screen state has no UE objects. Only an explicit release on the confirmation
-- screen dispatches a consuming action. Replacing the model invalidates it.
local M = {}

function M.costFilters()
    return {{min=0,label=tr("全部","All")},{min=100,label=tr("100 SP 起","100+ SP")},
        {min=150,label=tr("150 SP 起","150+ SP")},{min=200,label=tr("200 SP 起","200+ SP")}}
end
function M.meetsSkillCost(cap,min)
    return not min or min==0 or (type(cap)=="number" and cap>=min)
end

-- All pages share the same outer frame. Content flows and scrolls inside it.
local baseW,baseH=920,560
function M.size() return baseW,baseH end

function M.slotSize(width,height,vw,vh,dpi)
    -- At 720p retain native-sized text. From 1080p upwards scale with
    -- physical pixels; a 4K viewport with a 2x UMG scale must not double twice.
    local normal=math.max(1,math.min(vw/1664,vh/936))
    local k=math.min(normal, (vw-24)/width, (vh-24)/height)
    return width*k/dpi, height*k/dpi
end

local function clamp(n,lo,hi) return math.max(lo,math.min(n,hi)) end

-- Coordinates are design units measured from the viewport centre. Keep the
-- scale of the original design while dragging so extra space goes to layout.
function M.window(state,preferred,vw,vh,dpi)
    local slotW=M.slotSize(baseW,baseH,vw,vh,dpi)
    local unit=slotW/baseW
    local maxW,maxH=(vw-24)/(dpi*unit),(vh-24)/(dpi*unit)
    local minW,minH=math.min(760,maxW),math.min(440,maxH)
    preferred=preferred or {}
    local w=clamp(preferred.width or baseW,minW,maxW)
    local h=clamp(preferred.height or baseH,minH,maxH)
    return {width=w,height=h,unit=unit,minW=minW,minH=minH,maxW=maxW,maxH=maxH,
        x=clamp(preferred.x or 0,(w-maxW)/2,(maxW-w)/2),
        y=clamp(preferred.y or (h-maxH)*.32,(h-maxH)/2,(maxH-h)/2)}
end

function M.dragWindow(start,dx,dy,horizontal,vertical)
    local function axis(size,centre,delta,edge,minimum,extent)
        if edge==0 then return size,centre end
        local opposite=centre-edge*size/2
        local nextSize=clamp(size+edge*delta,minimum,extent/2-edge*opposite)
        return nextSize,opposite+edge*nextSize/2
    end
    local w,x=axis(start.width,start.x,dx,horizontal,start.minW,start.maxW)
    local h,y=axis(start.height,start.y,dy,vertical,start.minH,start.maxH)
    return {width=w,height=h,x=x,y=y}
end

function M.adaptive(model)
    return model.screen=="completed" or model.screen=="trainingItems" or model.fitPairs or model.skillCostFilter or model.screen=="wanted" or model.screen=="routeReserves"
        or (model.screen=="locks" and model.queryable)
        or (model.screen=="builds" and model.queryable)
end

-- Keep the same list area for every filter, including zero matches. Otherwise
-- switching back to a long list briefly paints the estimated number of rows.
function M.fixedPager(model)
    return model.screen=="completed" or model.screen=="trainingItems" or model.skillCostFilter or (model.roomyPairs and model.facets~=nil)
        or (model.screen=="locks" and model.queryable)
        or (model.screen=="builds" and model.queryable and not model.teamBrowser)
end

function M.largeReserves(model,height,width)
    return model.reserveCards and width and width>=920 and height>=590
end

function M.goalHint(model,height)
    return model.reserveCards or height>=480
end

-- The viewport sets density once for the whole catalog. A short list must
-- leave blank space below its last row rather than enlarge the portraits.
function M.goalPitch(model,height)
    if ((model.screen=="wanted" and model.queryable and model.facets)
        or (model.screen=="routeReserves" and model.reserveCards)) and model.subtabs then
        -- As the frame grows, keep space for the next header size. Otherwise
        -- the hint at 480 or the larger toolbar at 600 takes a page row back.
        local available=height>=600 and height-364 or math.min(height-356,600-364)
        if model.screen=="wanted" then
            -- The two compact-window rows fit even with the hint hidden.
            available=math.max(2*40,available-32)
        end
        local capacity=clamp(math.floor(available/34),2,64)
        return clamp(math.floor(available/capacity),34,40),capacity
    end
end

function M.fitRows(state,height,width)
    if state.confirm or not state.model.rows then return end
    -- The four slots and grouped teams share one ScrollBox. Shrinking its
    -- page size switches the renderer to clipped rows when filters change.
    if state.model.teamBrowser then
        state.pageCapacity,state.page=math.max(1,#state.model.rows),1
        return
    end
    local pitch,capacity=M.goalPitch(state.model,height)
    if pitch then
        if capacity~=state.pageCapacity then
            state.pageCapacity=capacity
            M.page(state,state.selected)
        end
        return
    end
    if M.adaptive(state.model) then
        -- The page, not a nested scroll area, owns every row in the viewport.
        local m=state.measuredList
        if m and (m.height~=height or m.width~=width) then state.measuredList=nil; m=nil end
        local fallback=state.model.metrics and math.floor((height-302)/40) or math.ceil((height-222)/40)
        if state.model.roomyPairs then
            local extra=0
            if width and M.pairToolbar(state.model,width,height) then
                local summary=M.pairSummaryHeight(state.model,state.pairOptions,height)
                extra=(state.pairOptions and 33 or 0)+(summary and summary+5 or 0)
            end
            fallback=math.floor((height-351-extra)/52)
        end
        if state.model.queryable then
            -- The second rare-route toggle has a caption above the list.
            local reserve=({wanted=370,goals=392,quotas=366})[state.model.screen] or 366
            -- Inline goals replace the old 32px subtab bar with a 22px
            -- column header. Use the measured viewport once Slate lays it out.
            if state.model.inlineQuotas then reserve=reserve+22-(state.model.subtabs and 0 or 32) end
            if state.model.screen=="wanted" then
                reserve=reserve+32
                if #(state.model.fields or {})>1 then reserve=reserve+55 end
            end
            if width and width<880 then reserve=reserve+36 end
            if M.largeReserves(state.model,height,width) then reserve=322 end
            local pitch=M.largeReserves(state.model,height,width) and 57 or (state.model.columns and 31 or 40)
            fallback=math.floor((height-reserve)/pitch)
        end
        local capacity=clamp(m and m.count or fallback,1,64)
        if capacity~=state.pageCapacity then
            state.pageCapacity=capacity
            state.listPosition=nil
            M.page(state,not state.pageTurn and state.selected or nil)
        end
        return
    end
    local base=state.model.pageSize or 8
    local rowHeight=state.model.columns and 31 or 40
    if state.model.subtabs then height=height-32 end
    local capacity=clamp(base+math.floor((height-baseH+.01)/rowHeight),1,64)
    if capacity~=(state.pageCapacity or base) then
        state.pageCapacity=capacity
        M.page(state,state.selected)
    end
end

function M.measurePairs(state,height,width,available,hasPager)
    local roomy=state.model.roomyPairs and width and width>=980 and height>=650
    local pitch=M.largeReserves(state.model,height,width) and 57 or
        (state.model.roomyPairs and (roomy and 60 or 52) or (state.model.columns and 31 or 40))
    if state.confirm or not M.adaptive(state.model) or state.measuredList or
        type(available)~="number" or not (available>0 and available<=height) then return false end
    local count=clamp(math.floor(available/pitch),1,64)
    -- If removing the pager would only just make every pair fit, keep all
    -- rows together. Otherwise account for the pager the next render adds.
    local _,_,n=M.page(state)
    if not M.fixedPager(state.model) then
        if hasPager and not state.model.roomyPairs and n*pitch<=available+32 then count=math.max(1,math.min(n,64))
        elseif not hasPager and n>count then count=math.max(1,math.floor((available-32)/pitch)) end
    end
    local previous=state.pageCapacity
    -- Growing a page after the first navigation could skip the items between
    -- the old and new boundaries. Keep that page size until the next reflow.
    if state.pageTurn and previous then count=math.min(previous,count) end
    state.measuredList={height=height,width=width,count=count}
    M.fitRows(state,height,width)
    state.pageTurn=nil
    local showParents=n*60<=count*40
    local wasExpanded=n*60<=(previous or 0)*40
    return previous~=count and (n>count or n>(previous or 0) or showParents~=wasExpanded)
end

-- Desired heights stay available on game builds where Slate's FGeometry
-- cannot be marshalled. Subtract all siblings of the middle section and all
-- siblings of the list itself, including a wrapped header or footer.
function M.listSpace(height,cached,outer,middle,left,list)
    local function valid(n) return type(n)=="number" and n>0 and n<math.huge end
    local available=valid(cached) and cached<=height and cached or nil
    if valid(outer) and valid(middle) and valid(left) and valid(list)
        and outer>=middle and middle>=left and left>=list then
        local room=height-(outer-middle)-(left-list)
        if room>0 and room<=height then available=math.min(available or room,room) end
    end
    return available
end

function M.buttonWidth(label,minimum)
    local width=20
    for _,c in utf8.codes(label) do
        if c>=0x300 and c<=0x36f then -- Combining accent shares the previous glyph.
        elseif c<0x300 or c>=0x2000 and c<=0x206f then width=width+9
        else width=width+19 end
    end
    return math.max(minimum or 62,math.min(400,width))
end

-- The preview list shares the window with the detail card. Count the
-- window insets, column gap and list padding before fitting its toolbar.
function M.pairFilterLayout(width,selectLabel,facets)
    local available=width-32-14-12-math.floor(383+(width-baseW)*.5)
    local plan={selectWidth=M.buttonWidth(selectLabel,64)+12,menuWidth=29,gap=2,weights={}}
    local first=available-plan.selectWidth-1-plan.menuWidth-1
    local total=0
    for i,facet in ipairs(facets) do
        -- The captions are 12 pt rather than the normal 14 pt.
        local weight=math.max(40,math.ceil((M.buttonWidth(facet.label,0)-20)*12/14)+14)
        plan.weights[i]=weight
        total=total+weight+plan.gap
    end
    if total-plan.gap>first then
        -- Keep the choices in order. Balance the space used on each row,
        -- accounting for Select all and its menu only on the first row.
        local used,best=0,math.huge
        for i=1,#facets do
            local ratio=math.max((used-plan.gap)/math.max(1,first),(total-used-plan.gap)/available)
            if ratio<best then best,plan.wrapBefore=ratio,i end
            used=used+plan.weights[i]+plan.gap
        end
    end
    return plan
end

local function find(rows, id)
    if id == nil then return nil end
    for _, row in ipairs(rows or {}) do
        if row.id == id then return row end
    end
end

local function text(v)
    if type(v) == "table" then return table.concat(v, " ") end
    return tostring(v or "")
end

local function values(state)
    local result = {}
    if state.priorityOrder then
        result.priorities=priorities.normalize(state.priorityOrder)
        result.generation=state.model.generation
    end
    for _, f in ipairs(state.model.fields or {}) do
        local v = state.draft[f.id]
        if f.type == "number" then
            local unlimited = f.unlimitedValue or -1
            local s = tostring(v):match("^%s*(.-)%s*$")
            local n = s:match("^%-?%d+$") and tonumber(s) or nil
            if f.allowUnlimited and (s:lower() == tr("不限","Any"):lower() or n == unlimited) then
                n = unlimited
            elseif not n or n < (f.min or 0) or n > (f.max or math.huge) then
                return nil, (tr("%s请输入 %s 到 %s 的整数%s","%s: enter a whole number from %s to %s%s.")):format(f.label or f.id,
                    f.min or 0, f.max or tr("允许上限","the limit"), f.allowUnlimited and tr("，或填「不限」",", or enter 'Any'") or "")
            end
            result[f.id] = n
            if f.checkboxAtMax then
                local id=f.checkboxAtMax.id
                result[id]=n==f.max and state.draft[id]==true
            end
        else
            result[f.id] = v
        end
    end
    return result
end

-- Only the rules screen has a save callback. Never persist batch selection,
-- confirmation state or drafts from the talent editor as parent preferences.
local function rulesKey(s)
    local parts={table.concat(s.priorityOrder or {},",")}
    for _,f in ipairs(s.model.fields) do
        local value=s.draft[f.id]
        if f.allowUnlimited and value==tr("不限","Any") then value=f.unlimitedValue or -1 end
        parts[#parts+1]=tostring(value)
        if f.checkboxAtMax then parts[#parts+1]=tostring(s.draft[f.checkboxAtMax.id]) end
    end
    return table.concat(parts,"|")
end

function M.saveRules(s,now,flush)
    if not s.model.saveRules then return true end
    local key=rulesKey(s)
    if key==s.savedKey then
        s.saveDue,s.saveKey,s.saveError=nil,nil,nil
        return true
    end
    if key~=s.saveKey then s.saveDue,s.saveKey,s.saveError=now+.32,key,nil end
    if not flush and (s.saveError or now<s.saveDue) then return false,s.saveError end
    local draft,err=values(s)
    local saved
    if draft then
        local ok,result,why=pcall(s.model.saveRules,draft)
        if ok then saved,err=result,why else err=tostring(result) end
    end
    if not saved then
        s.saveError=err or tr("亲本设置无效", "Invalid parent settings.")
        return false,s.saveError
    end
    s.model.generation=saved.generation
    if s.model.prioritySwitches then
        s.model.prioritySwitches=require("reserve_controls").switches(saved)
    end
    s.savedKey,s.saveDue,s.saveKey,s.saveError=key,nil,nil,nil
    return true
end

local function listMark(state)
    return {query=state.query,rank=state.rank,selected=state.selected,page=state.page,facet=state.facet}
end
local function restoreList(state,mark)
    state.query,state.rank,state.page,state.selected=mark.query,mark.rank,mark.page,mark.selected
end

function M.pairToolbar(model,width,height)
    return model.roomyPairs and model.facets and model.filters and #model.filters==3 and width>=900 and height>=550
end

-- Keep targeted-search and resume notices visible even while the extra
-- selection controls are closed. A route already has its own notice.
function M.pairSummaryHeight(model,open,height)
    if not model.description or model.description=="" then return end
    if open or (model.previewNotice and not model.routeNotice) then
        return height>=600 and 58 or 42
    end
end

local function reuseMeasurement(old,model,state)
    if not old or not old.measuredList or #(old.model.actions or {})~=#(model.actions or {}) then return end
    if model.buildSkills and old.model.buildSkills then return old.measuredList end
    if not model.fitPairs or not model.planKey or old.model.planKey~=model.planKey then return end
    local m=old.measuredList
    local function summary(page)
        if M.pairToolbar(page,m.width,m.height) then
            local height=M.pairSummaryHeight(page,state.pairOptions,m.height)
            return (page.routeNotice and "route:" or "toolbar:")..(height or 0)
        end
        if page.routeNotice then return "route" end
        return page.description
    end
    if #(old.model.filters or {})==#(model.filters or {}) and #(old.model.facets or {})==#(model.facets or {})
        and summary(old.model)==summary(model) then return m end
end

function M.bind(previous, model, dispatch)
    assert(type(model) == "table" and type(dispatch) == "function")
    local key = model.key or model.screen or "preview"
    local old = previous and previous.key == key and previous or nil
    if model.saveRules and old and old.model.generation~=model.generation then old=nil end
    local state = {
        model=model, dispatch=dispatch, key=key, query=old and old.query or "",facet=old and old.facet or model.defaultFacet or "all",
        rank=old and old.rank or "all",
        page=old and old.page or 1, pageCapacity=old and old.pageCapacity, listPosition=old and old.listPosition,
        selected=model.selectedId or (old and old.selected), minSkillCost=old and old.minSkillCost or 0,
        draft={}, defaults={}, scopes={},reviewMinCost=old and old.reviewMinCost or 0,
    }
    if old and model.planKey and old.model.planKey==model.planKey then
        state.pairOptions=old.pairOptions
        -- Rechecking a pair refreshes the same preview. A new search has
        -- its own planKey even when it happens to reuse the first parent.
        state.detailPosition=old.detailPosition
    end
    if model.justAdded then
        state.facet,state.query,state.page,state.listPosition="done","",1,nil
    end
    state.measuredList=reuseMeasurement(old,model,state)
    if not find(model.rows, state.selected) then state.selected=nil end
    -- A drop should leave the next portrait under the cursor, even in a
    -- filtered team list. Whole-team actions still jump to the editable slots.
    if model.teamBrowser and old and old.dropping then
        if old.facet~="all" or old.query~="" then state.selected=old.selected end
    elseif model.teamBrowser and type(model.selectedId)=="number" then
        state.facet,state.query,state.page,state.listPosition="all","",1,nil
    end
    if old and not old.dropping and old.selected~=state.selected and model.key=="builds" and model.selectedId then
        state.listPosition=nil
        state.followSelection=true
    end
    -- The goal list is a browser. Adding a goal removes it from the current
    -- filter, but should never send the player to the first row or a new tab.
    if model.screen=="wanted" and model.queryable then
        if old then
            state.goalMarks=old.goalMarks
            local row=find(model.rows,state.selected)
            if old.selected and not (row and row.facets and row.facets[state.facet]) then
                local index=1
                local prior=old.selected
                for i,r in ipairs(M.page(old)) do if r.id==prior then index=i; break end end
                local rows=M.page(state)
                local nearest=rows[math.min(index,#rows)]
                state.selected=nearest and nearest.id
            end
        elseif previous and previous.goalReturn and previous.goalReturn.key==key then
            local saved=previous.goalReturn
            restoreList(state,saved.mark)
            state.facet,state.goalMarks,state.pageCapacity=saved.mark.facet,saved.marks,saved.capacity
            M.page(state,state.selected)
        end
        -- A newly registered entry can empty the old Selected view, for
        -- example after completing the last X while S goals remain.
        local prior=old and old.selected or (previous and previous.goalReturn and previous.goalReturn.mark.selected)
        local completed=state.facet=="selected" and prior and find(model.rows,prior)
        if completed and completed.facets.collected and #M.page(state)==0 then
            state.facet,state.rank,state.query,state.page=model.defaultFacet,"all","",1
            M.page(state)
        end
        local focus=find(model.rows,model.focusGoal)
        if focus and focus.facets and focus.facets.selected then
            state.goalMarks=state.goalMarks or {}
            state.goalMarks[state.facet]=listMark(state)
            state.facet,state.query,state.rank,state.selected="selected","","all",focus.id
            M.page(state,focus.id)
        end
    elseif model.screen=="routeReserves" and previous then
        if previous.model.screen=="wanted" and previous.model.queryable then
            state.goalReturn={key=previous.key,mark=listMark(previous),marks=previous.goalMarks,capacity=previous.pageCapacity}
        elseif old then state.goalReturn=old.goalReturn end
        local mark=previous.reserveReturn
        if mark and model.queryable then
            restoreList(state,mark)
            if find(model.facets,mark.facet) then state.facet=mark.facet end
            M.page(state,state.selected)
        end
    end
    -- An item sheet may replace itself after each use. Keep only view
    -- coordinates, never a roster, draft, callback or stock snapshot.
    if model.screen=="trainingItems" and previous then
        if old and old.model.itemOrigin==model.itemOrigin and old.model.itemTarget==model.itemTarget then
            state.itemReturn=old.itemReturn
        elseif previous.model.screen==model.itemOrigin and previous.selected==model.itemTarget then
            state.itemReturn={key=previous.key,mark=listMark(previous),capacity=previous.pageCapacity,
                position=previous.listPosition,section=previous.buildSection}
        end
    elseif previous and previous.itemReturn and previous.itemReturn.key==key and model.selectedId
        and previous.itemReturn.mark.selected==model.selectedId and state.selected==model.selectedId then
        local saved=previous.itemReturn
        local candidate={model=model,facet=saved.mark.facet,pageCapacity=saved.capacity,minSkillCost=0}
        restoreList(candidate,saved.mark)
        M.page(candidate,model.selectedId)
        -- A refreshed name or facet can invalidate the old filter. In that
        -- case keep the intended monster visible with the new model defaults.
        if candidate.selected==model.selectedId then
            restoreList(state,candidate)
            state.facet,state.pageCapacity,state.listPosition=candidate.facet,saved.capacity,saved.position
            if model.screen=="builds" then state.buildSection=saved.section end
        end
    end
    if model.screen=="wanted" or model.screen=="builds" then
        if previous and previous.model.screen=="routeReserves" then state.reserveReturn=listMark(previous)
        elseif old then state.reserveReturn=old.reserveReturn end
    end
    if model.priorityOrder then
        local carry=old and old.priorityOrder and model.generation==old.model.generation
        state.priorityOrder=priorities.normalize(carry and old.priorityOrder or model.priorityOrder)
        state.priorityCursor=carry and old.priorityCursor or 1
        if model.returnPriority then
            state.rulePage="priorities"
            state.returnFocus={row="reserveOrder",col=model.returnPriority}
            if previous and previous.priorityCursor then state.priorityCursor=previous.priorityCursor end
        end
    end
    -- Preserve the reviewed row while browsing rules or talents. A new search
    -- has a new base table, even when the same parent IDs appear again.
    if model.screen=="preview" and model.planKey then
        local mark=previous and previous.pairBookmark
        if mark and mark.key==model.planKey and not old and (not mark.id or find(model.rows,mark.id)) then
            if find(model.facets,mark.facet) then state.facet=mark.facet end
            state.selected=mark.id
            state.listPosition=mark.offset
            M.page(state,mark.id)
        end
    elseif previous and previous.model.screen=="preview" and previous.model.planKey then
        state.pairBookmark={key=previous.model.planKey,id=previous.selected,offset=previous.listPosition,facet=previous.facet}
    elseif previous then
        state.pairBookmark=previous.pairBookmark
    end
    -- The quota editor also carries the list search and filters.
    if previous and model.screen and model.screen:sub(1,6)=="quota-" then
        if previous.model.screen=="quotas" or previous.model.inlineQuotas then
            local edited=model.screen:sub(7)
            local owner=find(previous.model.rows,model.originId or edited)
            if not owner then
                -- A saved quota for an intermediate skill opens from its final skill's details.
                owner=find(previous.model.rows,previous.selected)
            end
            state.quotaList={query=previous.query,facet=previous.facet,page=previous.page,minSkillCost=previous.minSkillCost,
                selected=owner and owner.id or edited}
        elseif old then state.quotaList=old.quotaList end
    elseif (model.screen=="quotas" or model.inlineQuotas) and previous and previous.quotaList then
        local bookmark=previous.quotaList
        state.minSkillCost=bookmark.minSkillCost or 0
        state.query,state.facet,state.page,state.selected=bookmark.query,bookmark.facet,bookmark.page,bookmark.selected
        M.page(state,bookmark.selected)
    elseif model.selectedId and state.selected then
        M.page(state,state.selected)
    end
    for _, f in ipairs(model.fields or {}) do
        local scope = f.key or model.fieldContext
        state.draft[f.id] = f.value
        if old and old.scopes[f.id] == scope and old.defaults[f.id] == f.value then
            state.draft[f.id] = old.draft[f.id]
        end
        state.defaults[f.id],state.scopes[f.id] = f.value,scope
        local check=f.checkboxAtMax
        if check then
            local picked=check.value
            if old and old.scopes[check.id]==scope and old.defaults[check.id]==check.value then
                picked=old.draft[check.id]
            end
            state.draft[check.id]=tonumber(state.draft[f.id])==f.max and picked==true
            state.defaults[check.id],state.scopes[check.id]=check.value,scope
        end
    end
    if model.roomyPairs and old and (old.model.planKey~=model.planKey or not model.facets) then
        state.facet,state.page="all",1
    end
    if model.saveRules then state.savedKey=old and old.savedKey or rulesKey(state) end
    return state
end

function M.filter(state, query)
    state.inspectMember,state.buildSection=nil,nil
    if not M.fixedPager(state.model) then state.measuredList=nil end
    state.pageTurn=nil
    state.query = text(query):match("^%s*(.-)%s*$")
    state.page = 1
    if state.model.screen=="wanted" then state.selected=nil end
    if state.model.teamBrowser then state.selected,state.listPosition=nil,nil end
end

function M.facet(state,id)
    if not find(state.model.facets,id) then return end
    state.inspectMember,state.buildSection=nil,nil
    if not M.fixedPager(state.model) then state.measuredList=nil end
    state.pageTurn=nil
    if state.model.screen=="wanted" and state.model.queryable then
        state.goalMarks=state.goalMarks or {}
        state.goalMarks[state.facet]=listMark(state)
        state.facet=id
        restoreList(state,state.goalMarks[id] or {query="",rank="all",page=1})
        M.page(state,state.selected)
        return
    end
    state.facet=id
    state.page=1
    if state.model.teamBrowser then state.selected,state.listPosition=nil,nil end
end

-- Lua's bytewise lower() only handles ASCII in the game runtime. Normalize
-- common Latin accents and full-width typed characters for display searches.
local folded={}
for replacement,group in pairs({a="ÁÀÂÄÃÅáàâäãå",c="Çç",e="ÉÈÊËéèêë",i="ÍÌÎÏíìîï",
        n="Ññ",o="ÓÒÔÖÕóòôöõ",u="ÚÙÛÜúùûü",y="ÝŸýÿ",oe="Œœ",ae="Ææ",ss="ẞß"}) do
    for character in group:gmatch(utf8.charpattern) do folded[character]=replacement end
end
function M.searchText(value)
    return (value:gsub(utf8.charpattern,function(ch)
        if folded[ch] then return folded[ch] end
        local cp=utf8.codepoint(ch)
        if cp>=0xff01 and cp<=0xff5e then return string.char(cp-0xfee0) end
        if cp>=0x300 and cp<=0x36f then return "" end
        if cp==0x3000 then return " " end
    end):lower())
end

-- Keep a single grade as a number and multiple grades as a set. Replace
-- sets on edit so facet and reserve return marks keep their original filter.
function M.rankSelected(rank,grade)
    return rank==grade or (type(rank)=="table" and rank[grade]==true)
end

function M.toggleRank(state,grade)
    if state.confirm then return end
    local rank="all"
    if grade~="all" then
        if math.type(grade)~="integer" or grade<1 or grade>9 then return end
        local selected,n={},0
        for i=1,9 do
            if M.rankSelected(state.rank,i)~=(grade==i) then
                selected[i],n=true,n+1
            end
        end
        if n==1 then rank=next(selected)
        elseif n>1 and n<9 then rank=selected end
    end
    state.rank,state.page,state.selected=rank,1,nil
    state.measuredList,state.pageTurn,state.listPosition=nil,nil,nil
end

local function filteredRows(state,counts)
    local matches = {}
    local q = M.searchText(state.query)
    for _, row in ipairs(state.model.rows or {}) do
        local inFacet=not state.model.facets or state.facet=="all" or (row.facets and row.facets[state.facet])
        if state.model.teamBrowser and q~="" and not row.team then inFacet=false end
        local inCost=not state.model.skillCostFilter or M.meetsSkillCost(row.cap,state.minSkillCost)
        local rankOK=not state.rank or state.rank=="all" or M.rankSelected(state.rank,row.grade)
        if inFacet and inCost and (rankOK or counts) then
            local matched=true
            if q~="" then
                state.searchIndex=state.searchIndex or {}
                local haystack=state.searchIndex[row]
                if not haystack then
                    haystack=M.searchText(text(row.label).." "..text(row.id).." "..text(row.keywords))
                    state.searchIndex[row]=haystack
                end
                matched=haystack:find(q,1,true)~=nil
            end
            if matched then
                if counts then
                    counts.all=counts.all+1
                    if row.grade then counts[row.grade]=(counts[row.grade] or 0)+1 end
                end
                if rankOK then matches[#matches+1]=row end
            end
        end
    end
    return matches
end

local function pageStarts(matches,configuredSize)
    local size=math.max(1,math.min(64,math.floor(tonumber(configuredSize) or 8)))
    local starts={1}
    for i,row in ipairs(matches) do
        local used=i-starts[#starts]
        if used>0 then
            local span=1
            if row.pageGroup and row.pageGroup~=matches[i-1].pageGroup then
                while span<size and matches[i+span] and matches[i+span].pageGroup==row.pageGroup do
                    span=span+1
                end
            end
            if used+span>size then starts[#starts+1]=i end
        end
    end
    return starts
end

local function containingPage(starts,index)
    for p=#starts,1,-1 do
        if starts[p]<=index then return p end
    end
end

function M.page(state,followId,countRanks)
    -- Per-grade totals follow the search and facet, including grades hidden
    -- by the current selection. Only the visible matches are paginated.
    local counts=countRanks and {all=0}
    local matches=filteredRows(state,counts)
    local starts=pageStarts(matches,state.pageCapacity or state.model.pageSize)
    if followId~=nil then
        for i,row in ipairs(matches) do
            if row.id==followId then state.page=containingPage(starts,i); break end
        end
    end
    local total=#starts
    state.page = math.max(1,math.min(total,state.page))
    local first=starts[state.page]
    local last=(starts[state.page+1] or (#matches+1))-1
    local shown={}
    for i=first,last do shown[#shown+1]=matches[i] end
    if not find(shown,state.selected) then state.selected=shown[1] and shown[1].id end
    return shown,total,#matches,counts
end

-- Commit the destination before rebuilding widgets. A late geometry sample
-- must not follow the old selection back to the page we just left.
function M.turnPage(state,delta)
    if state.confirm then return end
    local _,total=M.page(state)
    local target=clamp(state.page+delta,1,total)
    if target==state.page then return end
    state.page,state.selected,state.listPosition=target,nil,nil
    state.pageTurn=not state.measuredList or nil
    M.page(state)
end

function M.navigate(state,action)
    if state.confirm then return end
    local matches=filteredRows(state)
    if #matches==0 then return end
    local starts=pageStarts(matches,state.pageCapacity or state.model.pageSize)
    local index
    if action=="page" then
        index=starts[state.page%#starts+1]
    else
        index=1
        for i,r in ipairs(matches) do if r.id==state.selected then index=i; break end end
        index=(index-1+(action=="up" and -1 or 1))%#matches+1
    end
    -- Keep the rendered page and the selected row together. select() ignores
    -- disabled items, so returning one would strand PgUp/PgDn at that item.
    local step=action=="up" and -1 or 1
    for _=1,#matches do
        if not matches[index].disabled then
            state.page=containingPage(starts,index)
            return matches[index]
        end
        index=(index-1+step)%#matches+1
    end
end

function M.selected(state)
    local row=find(state.model.rows, state.selected)
    if row and state.model.ensureDetails then state.model.ensureDetails(row) end
    return row
end

function M.select(state,row)
    if state.confirm or row.disabled then return end
    if state.model.ensureDetails then state.model.ensureDetails(row) end
    state.pageTurn=nil
    state.selected=row.id
    state.dispatch("select",row.id)
end

function M.action(state, action, rowId)
    if state.confirm or action.disabled or action.enabled == false then return end
    if action.id=="editQuota" then rowId=action.targetId or rowId end
    -- A parent can belong to multiple goals. Never use its individual ID
    -- in place of the specific goal named in the release confirmation.
    if action.id=="unlock" then
        if not action.targetId then return end
        rowId=action.targetId
    end
    if not action.destructive and (action.id=="back" or action.id=="close" or action.discardEdits or action.id=="toggleQuotas") then
        state.error=nil
        state.dispatch(action.id,rowId,{})
        return
    end
    local contents,err=values(state)
    if not contents then
        if state.model.rulePages then state.rulePage="parents" end
        state.error=err
        return
    end
    state.error=nil
    if action.id=="freshBuild" or action.id=="archiveAnother" then
        contents.reworkToken,contents.anotherSlot,contents.bodyId=action.reworkToken,action.slot,action.bodyId
    end
    if action.destructive then
        state.confirm={action=action, rowId=rowId, values=contents}
    else
        if action.id=="freshBuild" then state.freshSlot=rowId end
        state.dispatch(action.id,rowId,contents)
        state.freshSlot=nil
    end
end

function M.confirm(state, accept)
    local pending=state.confirm
    if pending and pending.skill and accept then return end
    state.confirm=nil
    if pending and not accept then state.returnFocus=pending.returnFocus end
    if pending and accept then
        state.dispatch(pending.action.id,pending.rowId,pending.values,pending.action.reviewRows)
    end
end

function M.excludeReviewPair(state,id)
    local review=state.confirm
    if not (review and review.skill and review.action.reviewRows) then return end
    for _,pair in ipairs(review.skill.contributions) do
        if pair.pairId==id then
            state.confirm=nil
            state.dispatch("excludeReviewPair",id,{},review.action.reviewRows)
            return
        end
    end
end

function M.hasPress(group,isTrue)
    if group.waitForRelease or group.pointerTarget or group.pendingClick then return true end
    for _,b in ipairs(group.buttons or {}) do
        -- IsPressed can lag the completed DownAndUp event by one frame.
        if not b.ignoreRelease and not b.finished and
            (b.pressed or isTrue(function() return (b.latch or b.w):IsPressed() end)) then return true end
    end
    return false
end

-- A held press belongs to the control that received it, even across a redraw.
function M.transferPress(previous,group,isTrue)
    if previous and M.hasPress(previous,isTrue) then group.waitForRelease=true end
    if previous and previous.pointerOutside then group.pointerOutside=true end
end

function M.cancelPointer(group)
    group.pointerLast,group.pointerTarget,group.pendingClick=nil,nil,nil
    group.memberRelease=nil
end

local function checked(w) return w:IsChecked() end
local function takeClick(w)
    if not w then return false end
    local ok,on=pcall(checked,w)
    if not ok or on~=true then return false end
    -- Clear before dispatch. A failed reset must never replay a confirmation.
    w:SetIsChecked(false)
    return w:IsChecked()==false
end

-- Dispatch at most one action each tick. Only steppers opt into held repeats.
function M.release(group, isTrue, now, mouseDown, physical)
    -- A controller user can leave the pointer outside the client. Still
    -- drain an old held press so it cannot block gamepad navigation.
    -- Slate can deliver a late click when focus returns, even if the press
    -- began outside our window. Drain it until the first neutral sample.
    -- Keep this flag separate from waitForRelease so the pad stays usable.
    if physical==-1 then group.pointerOutside=true end
    if group.pointerOutside and not group.waitForRelease then
        M.cancelPointer(group)
        for _,b in ipairs(group.buttons) do
            takeClick(b.latch)
            b.pressed,b.armed,b.repeated,b.finished=false,false,false,false
            -- A release from before the window switch can reach Slate
            -- after the OS already reports neutral. Quarantine only the
            -- control still holding capture, not the next deliberate click.
            if physical==0 or physical==nil then
                b.ignoreRelease=isTrue(function() return (b.latch or b.w):IsPressed() end) or nil
            end
        end
        if physical==0 or physical==nil then
            group.pointerOutside=nil
            group.pointerLast=physical
        end
        return
    end
    if group.waitForRelease then
        local release=group.memberRelease
        M.cancelPointer(group)
        if release and (group.pointerOutside or now-release.at>.42) then release=nil end
        -- Keep the release barrier for every action. Only an independently
        -- pressed member selector may claim the next click, and only if its
        -- own latch was clear before the new press. Never start another drag.
        if release and physical==1 then
            if not release.target then
                for _,b in ipairs(group.buttons) do
                    if b.dragSource and b.enabled and b.latch and b.latch~=release.control
                        and not b.ignoreRelease and isTrue(function()
                            return b.latch:IsHovered() and b.latch:IsPressed() and not b.latch:IsChecked()
                        end) then
                        release.target=b
                        break
                    end
                end
            end
            if release.target then group.memberRelease=release end
        end
        local stableUp=physical==0 and group.sawRelease
        group.sawRelease=physical==0
        if physical==1 or (physical~=0 and mouseDown and mouseDown()) then return end
        local held,selection=false,nil
        for _,b in ipairs(group.buttons) do
            local clicked=takeClick(b.latch)
            if clicked and physical==0 and release and release.target==b and b.enabled
                and isTrue(function() return b.latch:IsHovered() and not b.latch:IsPressed() end) then
                selection=b.onClick
            end
            -- Physical release can arrive before Slate's release. Do not
            -- replay a cancelled drag as a click on the unlatched button.
            b.pressed,b.armed,b.repeated,b.finished=false,false,false,false
            if isTrue(function() return (b.latch or b.w):IsPressed() end) then
                -- After a lost capture Slate may keep this one widget down
                -- indefinitely. Two physical up samples unblock the rest of
                -- the page, but its eventual release must never confirm.
                if stableUp then b.ignoreRelease=true else held=true end
            else b.ignoreRelease=nil end
        end
        if not held then
            group.waitForRelease,group.sawRelease=nil,nil
            if physical~=-1 then group.pointerOutside=nil end
            group.pointerLast=physical
            return selection
        end
        return
    end
    local previous=group.pointerLast
    local target,pending=group.pointerTarget,group.pendingClick
    local action,candidate,recovered
    M.cancelPointer(group)
    group.pointerLast=physical
    for _,b in ipairs(group.buttons) do
        local w=b.latch or b.w
        local completed=takeClick(b.latch)
        local ignore=b.ignoreRelease
        if ignore then
            completed=false
            if not isTrue(function() return w:IsPressed() end) then b.ignoreRelease=nil end
        end
        local hovered=not ignore and b.latch and b.enabled and isTrue(function() return w:IsHovered() end)
        -- On a fresh native down Slate can still report hover on the
        -- previous row. Prefer the navigation widget that received the
        -- press. Leave drag sources to the member gesture recognizer.
        local sampleDown=physical==1 and previous==0 and b.pointerSafe and b.enabled
            and not b.dragSource and not b.finished and not b.pressed
        -- Keep sampling the released target while waiting for Slate. The
        -- pointer may already be travelling to another button by this tick.
        local pressed=not ignore and (not b.latch or hovered or b.pressed or b.repeatable or pending==b or sampleDown)
            and isTrue(function() return w:IsPressed() end) or false
        -- Only a fresh down and up on the very same visible navigation
        -- widget can repair a missing Slate click. Give Slate one more tick.
        if physical==1 then b.repairedUntil=nil end
        if not ignore and b.enabled and b.latch and (b.pointerSafe or b.onMissedClick) and not b.repeated then
            if sampleDown and pressed then
                candidate=b
            elseif hovered and physical==1 and (previous==0 or target==b) then
                candidate=candidate or b
            elseif hovered and physical==0 and previous==1 and target==b then
                group.pendingClick=b
                b.grace=2
            elseif physical==0 and pending==b and (hovered or b.pointerSafe) then
                -- Down and up were both inside this navigation button.
                -- The grace tick must not require a third hover sample.
                if not pressed then recovered=b
                elseif b.grace>0 then
                    b.grace=b.grace-1
                    group.pendingClick=b
                end
            end
        end
        if b.mouseLook then
            local look=hovered and (pressed and "pressed" or "hovered") or "normal"
            if look~=b.mouseState then
                b.mouseState=look
                pcall(b.mouseLook,look)
            end
        end
        b.finished=completed and physical~=1
        if completed and b.enabled and not b.repeated and not (b.repairedUntil and now<b.repairedUntil) then
            action=action or b.onClick
        end
        if pressed and not b.pressed then
            b.armed=b.enabled and (hovered or isTrue(function() return w:IsHovered() or w:HasMouseCapture() end))
            if b.armed and b.repeatable then
                b.startTime=now
                b.nextTime=now+.38
            end
        elseif pressed and b.armed and b.repeatable then
            if not b.enabled or not (hovered or isTrue(function() return w:IsHovered() end)) then
                b.armed=false
            elseif now>=b.nextTime then
                b.repeated=true
                b.nextTime=now+(now-b.startTime>=1.45 and .058 or .112)
                action=action or b.onClick
            end
        elseif b.pressed and not pressed then
            -- With a latch only Slate can certify a release inside this button.
            local fire=not b.latch and b.armed and b.enabled and not b.repeated and isTrue(function() return w:IsHovered() end)
            b.pressed,b.armed,b.repeated=false,false,false
            if fire then action=action or b.onClick end
        end
        b.pressed=pressed
    end
    if action then
        group.pendingClick=nil
    elseif recovered then
        recovered.repairedUntil=now+.10
        if recovered.onMissedClick then return recovered.onMissedClick end
        print("[SynthesisAssist] recovered navigation click\n")
        return recovered.onClick
    else
        group.pointerTarget=candidate
    end
    return action
end
return M
