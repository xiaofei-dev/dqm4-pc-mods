-- A small, read-only view of a route. Never recompute a recipe, load a
-- portrait or retain the search context while building the catalogue.
local locale=require("synth_locale")
local tr=locale.t
local grammar=require("species_route_graph")
local trees=require("plan_tree")
local M={}

function M.forGoal(step,id,plan)
    return step.species==id or step.wantedTarget==id or (step.alsoTargets and step.alsoTargets[id])
        or (plan.shared and plan.shared[step.species])
end

-- When both parents already exist their actual ancestry, not the first
-- possible grouping of the four grandparents, determines the two branches.
local function lineage(c,pair)
    if not c.pedigree then return end
    local a,b=c.pedigree[pair.a],c.pedigree[pair.b]
    if not (a and a[1] and a[2] and b and b[1] and b[2]) then return end
    local x,y=grammar.carrier(a[1],a[2]),grammar.carrier(b[1],b[2])
    for _,rule in ipairs(c.graph.rules[pair.species] or {}) do
        if (rule[1]==x and rule[2]==y) or (rule[1]==y and rule[2]==x) then return a,b end
    end
end

function M.build(c,goal,plan)
    -- A shortage proof supersedes the discarded branch. Put the explanation
    -- first for blocked routes rather than suggesting that they can run.
    local paused=plan and (plan.manual or plan.unresolved or (plan.feasibility and plan.feasibility.impossible))
    local g=c.graph
    local births,branches,held={},{},{}
    local source,root=plan
    local recipe,ids
    if not plan then
        recipe,ids=trees.reference(c,goal)
    else
        if plan.shared and c.route then source,root=trees.branch(c.route,goal) end
        for _,row in ipairs(c.rows or {}) do
            if M.forGoal(row,goal,plan) then
                local a,b=c.kindByUid[row.a],c.kindByUid[row.b]
                if a and b then
                    births[#births+1]={row=row,a=a,b=b,carrier=grammar.carrier(a,b)}
                end
            end
        end
        -- An embedded goal can borrow its owner's steps, but never its
        -- unrelated siblings. Bind the same individual as the full tree.
        local steps=source.branches or {}
        local included={}
        local function include(i)
            local step=steps[i]
            if not step or included[i] then return end
            included[i]=true
            include(step.leftStep)
            include(step.rightStep)
        end
        if source~=plan then include(root) end
        for i,step in ipairs(steps) do
            if source==plan or included[i] then
                local queue=branches[step.out] or {}
                queue[#queue+1]=step
                branches[step.out]=queue
            end
        end
        for uid,slot in pairs(source.held or {}) do
            local kind=c.kindByUid[uid]
            if kind and c.held and c.held[uid] then
                local key=g.carriers[slot] and slot or kind
                held[key]=(held[key] or 0)+1
            end
        end
    end
    local function entry(kind)
        local family,rank=grammar.familySlot(kind)
        if family then return {name=c.familyName(family,rank)} end
        local species=c.db.species[kind]
        if species and species.name and type(kind)=="string" and not kind:find("%z") then
            return {kind=kind,name=species.name}
        end
    end
    local function live(kind)
        for i,birth in ipairs(births) do
            if birth.row.species==kind or birth.carrier==kind then
                return table.remove(births,i)
            end
        end
    end
    local used={}
    local verified=false
    local queue={{slot=goal}}
    local expanded=0
    -- Breadth first keeps *both* sides of a four-grandparent recipe visible.
    -- Otherwise the third pair can show a further generation on either side.
    for _,node in ipairs(queue) do
        local key=node.slot
        local carrier=g.carriers[key]
        local uid=node.uid
        local existing=carrier and uid and not used[uid] and trees.lineageSlot(c,uid)==key
        local birth=not (node.fixed or existing) and live(key)
        local branch=not (birth or node.fixed or existing) and branches[key] and table.remove(branches[key])
        local parents,first,second,kind
        if birth then
            kind,parents=birth.row.species,{birth.a,birth.b}
            first,second=lineage(c,birth.row)
            node.state="batch"
            -- A missing sibling does not invalidate a selected, runnable branch.
            if (plan.missing or 0)>0 or (plan.blockers or {}).missing then verified=true end
        elseif node.fixed then
            kind,parents=key,node.history
        else
            if branch then
                parents={branch.a,branch.b}
            elseif node==queue[1] then
                parents=plan and plan.recipe or (not plan and (recipe or (g.rules[key] or {})[1]))
            end
            if carrier then
                if not (uid or branch) and source then
                    for id,slot in pairs(source.held or {}) do
                        if slot==key and not used[id] and trees.lineageSlot(c,id)==key then
                            uid,existing=id,true
                            break
                        end
                    end
                end
                if existing then
                    used[uid]=true
                    kind=c.kindByUid[uid]
                    node.uid,node.lineageMet,node.history=uid,true,true
                end
                parents=parents or carrier
            else
                kind=key
            end
            if not branch and (held[key] or 0)>0 then
                node.state="held"
                held[key]=held[key]-1
            elseif branch then node.state="later"
            elseif kind and not parents then node.owned=c.stock[kind] or 0 end
        end
        local item=kind and entry(kind) or nil
        if not item and carrier then item={name=tr("子代","Offspring")} end
        if not item or not item.name then return end
        node.kind,node.name=item.kind,item.name
        if node.lineageMet then verified=true end
        node.slot=nil
        if parents and parents[1] and parents[2] and expanded<3 then
            local fixed=birth~=nil or node.history
            node.first={slot=parents[1],fixed=fixed,history=first}
            node.second={slot=parents[2],fixed=fixed,history=second}
            if birth then
                node.first.state,node.second.state="parent1","parent2"
                if first and second then
                    node.first.uid,node.second.uid=birth.row.a,birth.row.b
                    node.first.lineageMet,node.second.lineageMet=true,true
                end
            elseif branch then
                if g.carriers[parents[1]] then node.first.uid=branch.leftUid end
                if g.carriers[parents[2]] then node.second.uid=branch.rightUid end
            elseif node==queue[1] and ids then
                node.first.uid,node.second.uid=ids[1],ids[2]
            end
            queue[#queue+1]=node.first
            queue[#queue+1]=node.second
            expanded=expanded+1
        end
        node.fixed,node.history=nil,nil
    end
    if queue[1].first and (not paused or verified) then return queue[1] end
end

local function caption(node,root)
    if node.lineageMet then
        return node.caption or tr("血统已满足","Lineage met"),"rankX","check"
    end
    if node.caption then
        local batch=node.state=="batch"
        local ink=root and (batch and "routeInk" or "routeGold")
            or (batch and "routeInk") or (node.state=="held" and "rankX") or "hint"
        local mark=(batch and "pair") or (node.state=="held" and "lock")
        return node.caption,ink,mark
    end
    if node.state=="batch" then return tr("本批产出","This batch"),"routeInk","pair" end
    if root then return tr("最终目标","Target"),"routeGold","target" end
    if node.state=="held" then return tr("已预留","Reserved"),"rankX","lock" end
    if node.state=="parent1" then return tr("亲本一","Parent 1"),"hint" end
    if node.state=="parent2" then return tr("亲本二","Parent 2"),"hint" end
    if node.owned then return tr("持有","Owned").." "..node.owned,"hint" end
    if node.state=="later" and node.first then
        local a,b=node.first.state,node.second.state
        if (a=="batch" and (b=="held" or b=="batch")) or (a=="held" and b=="batch") then
            return tr("下一步","Next step"),"hint"
        end
    end
end

-- Give long names a second line before asking ScaleToFit to shrink them.
-- Prefer a real word boundary. Never split a Latin word or a UTF-8 codepoint.
local function nameLines(value,width,font)
    if not utf8 or not utf8.codes or value:find("\n",1,true) then return value end
    local total,breaks=0,{}
    local previous
    local function east(c)
        return c and ((c>=0x3041 and c<=0x30ff) or (c>=0x3400 and c<=0x9fff) or (c>=0xac00 and c<=0xd7a3))
    end
    for i,c in utf8.codes(value) do
        if c==32 or (east(c) and east(previous)) then
            breaks[#breaks+1]={pos=i,width=total}
        end
        total=total+(c<128 and .55 or 1)
        previous=c
    end
    if total*font<=width then return value end
    local best,distance=nil,total*.30
    for _,b in ipairs(breaks) do
        local delta=math.abs(b.width-total/2)
        if delta<distance then best,distance=b.pos,delta end
    end
    if best then return value:sub(1,best-1).."\n"..value:sub(best):gsub("^ +",""),true end
    return value
end

local function card(U,d,node,root,compact,span)
    local batch=node.state=="batch"
    local held=node.state=="held" or node.lineageMet
    local stacked=compact or root
    local bg=root and "routeGoal" or (batch and "routeBatch") or (held and "routeReserve") or "routeNode"
    local edge=root and "routeGold" or (batch and "accent") or (held and "routeRim") or "frame"
    local frame=d.surface(edge,1,1,root and 15 or 11)
    local face=d.surface(bg,stacked and 3 or 6,stacked and 2 or 4,root and 14 or 10)
    frame:SetContent(face)
    local group=U.construct(stacked and "VerticalBox" or "HorizontalBox")
    face:SetContent(group)
    local size=root and (compact and 43 or 62) or (compact and 27 or math.min(39,math.floor(span*.31)))
    local image=node.kind and d.portrait and d.portrait(node.kind,size)
    if node.kind and d.portrait and not image then
        -- Keep each label on its column while a native portrait is unavailable.
        image=(d.glyph and d.glyph("paw",size,"hint")) or U.sized(U.construct("Spacer"),size,size)
    end
    local room=span-(stacked and 8 or 14)-(not stacked and image and (size+9) or 0)
    local font=root and 16 or 12
    local name,two=nameLines(node.name,room,font)
    if image then
        local rim=d.surface((root or batch) and "routeInk" or "frame",1,1,math.ceil(size*.26))
        rim:SetContent(image)
        if stacked then
            local line=U.construct("HorizontalBox")
            U.spacer(line)
            line:AddChildToHorizontalBox(rim)
            U.spacer(line)
            U.pad(group:AddChildToVerticalBox(line),0,root and not two and 6 or 0,0,root and 3 or 0)
        else
            U.pad(U.vcenter(group:AddChildToHorizontalBox(rim)),0,0,7,0)
        end
    end
    local words=U.construct("VerticalBox")
    if stacked then U.fill(U.vcenter(group:AddChildToVerticalBox(words)))
    else U.fill(U.vcenter(group:AddChildToHorizontalBox(words))) end
    local function fit(value,font,role,icon,wrapped)
        local centered=stacked or not image
        local label=d.label(value,font,role,centered)
        if font>=12 and d.strong then d.strong(label) end
        -- Keep the complete native label even on a narrow, resized window.
        -- The scrollable text below repeats the full recipe at normal size.
        local scale=U.construct("ScaleBox")
        scale:SetStretch(2) -- ScaleToFit
        pcall(function() scale:SetStretchDirection(1) end) -- DownOnly
        local slot=scale:SetContent(label.w)
        if not centered then pcall(function() slot:SetHorizontalAlignment(1) end) end
        local line=U.sized(scale,nil,wrapped and (root and 35 or compact and image and 19 or 33) or (font+6))
        if icon and d.glyph then
            local mark=d.glyph(icon,root and 13 or 11,role)
            if mark then
                local row=U.construct("HorizontalBox")
                U.pad(U.vcenter(row:AddChildToHorizontalBox(mark)),0,0,3,0)
                U.fill(row:AddChildToHorizontalBox(line))
                line=row
                if centered and room>80 then
                    local center=U.construct("HorizontalBox")
                    U.spacer(center)
                    local width=node.caption and room or math.min(room,root and 77 or 68)
                    center:AddChildToHorizontalBox(U.sized(row,width,font+6))
                    U.spacer(center)
                    line=center
                end
            end
        end
        words:AddChildToVerticalBox(line)
    end
    fit(name,font,(root or batch) and "routeInk" or "title",nil,two)
    local note,role,icon=caption(node,root)
    if note then fit(note,root and 11 or 10,role,icon) end
    return frame
end

local function draw(tree,d,ui)
    local U=require("mh.ui")
    local canvas=U.construct("CanvasPanel")
    local columns=1
    local function depth(node,n)
        columns=math.max(columns,n)
        if node.first then depth(node.first,n+1);depth(node.second,n+1) end
    end
    depth(tree,1)
    -- Match the wanted panel's half-width growth and its left-hand controls.
    -- Leave room for padding + scrollbar. Portrait-over-text remains usable
    -- in a narrow four-generation tree and for long localized names.
    local width=ui.width or 920
    local pane=math.min((ui.detailBase or 484)+(width-920)*.5,width-(ui.goalDeck and 368 or 426))
    if ui.state and ui.state.model and ui.state.model.treeGoal then pane=math.min(width-288,578+(width-920)*.65) end
    local columnWidth=(pane-40)/columns
    local gap=math.max(8,math.min(15,math.floor(columnWidth*.103)))
    local span=columnWidth-2*gap
    local compact=span<91 or (span<121 and not locale.current():find("^zh"))
    -- Siblings share one interval unless both have two visible parents.
    -- A long chain therefore takes three rows, with the next result midway
    -- between its inputs. A four-grandparent recipe keeps four distinct rows.
    local balanced=tree.first and tree.first.first and tree.second.first
    local pitch=balanced and 75 or (compact and 80 or 90)
    local height=compact and 70 or 65
    local targetHeight=compact and 108 or 131
    local low,high=-targetHeight/2,targetHeight/2
    local function layout(node,y)
        local p={data=node,y=y}
        low=math.min(low,y-height/2)
        high=math.max(high,y+height/2)
        if node.first then
            local offset=(node.first.first and node.second.first) and pitch or pitch/2
            p.first=layout(node.first,y-offset)
            p.second=layout(node.second,y+offset)
        end
        return p
    end
    local graph=layout(tree,0)
    -- Fractional x anchors respond to window drags without remounting any
    -- widgets. Y offsets stay in UI design units inside the details scroll.
    local function place(widget,left,right,x,y,w,h)
        local slot=canvas:AddChildToCanvas(widget)
        slot:SetAutoSize(false)
        slot:SetAnchors({Minimum={X=left,Y=0},Maximum={X=right,Y=0}})
        slot:SetOffsets({Left=x,Top=y,Right=w,Bottom=h})
    end
    local function paint(p,column)
        local node=p.data
        local x=column/columns
        local y=p.y-low+2
        if node.first then
            local top=paint(p.first,column-1)
            local bottom=paint(p.second,column-1)
            local batch=node.state=="batch"
            local color=batch and "accent" or "routePath"
            local function wire(dx,dy,w,h,r)
                place(d.surface(color,0,0,r or 0),x,x,dx,dy,w,h)
            end
            -- Shift the joint slightly left so that arrow tips, rings and
            -- destination cards never share pixels, even on narrow panels.
            local joint=gap<=10 and -2 or -1
            local ringSize=gap<=10 and 6 or 9
            local arrowSize=gap<=10 and 8 or 12
            local elbow=gap+joint
            wire(-gap,top-1,elbow+1,2,1)
            wire(-gap,bottom-1,elbow+1,2,1)
            -- Solid links identify real selections. Dashed links express
            -- dependencies only, including unconfirmed catalogue recipes.
            if batch then wire(joint-1,top-1,2,bottom-top+2,1)
            else
                local n=math.min(20,math.ceil((bottom-top)/8))
                local step=(bottom-top+2)/(n-.42)
                for i=0,n-1 do
                    wire(joint-1,top-1+i*step,2,step*.58,1)
                end
            end
            local arrow=d.glyph and d.glyph("right",arrowSize,color)
            wire(joint,y-1,gap-joint-(arrow and 2 or 0),2)
            local inset=ringSize>6 and 2 or 1
            local ring=d.surface(color,inset,inset,5)
            ring:SetContent(d.surface(d.light and "routeNode" or "routeGoal",0,0,3))
            place(ring,x,x,joint-ringSize/2,y-ringSize/2,ringSize,ringSize)
            if arrow then place(arrow,x,x,gap-arrowSize+1,y-arrowSize/2,arrowSize,arrowSize) end
        end
        local root=node==tree
        local h=root and targetHeight or height
        local left,right=column==0 and 0 or gap,root and 0 or gap
        place(card(U,d,node,root,compact,columnWidth-left-right),x,(column+1)/columns,left,
            y-h/2,right,h)
        return y
    end
    paint(graph,columns-1)
    local box=U.sized(canvas,nil,high-low+4)
    box:SetVisibility(U.HIT_TEST_INVISIBLE)
    return box
end

-- Construct off-tree. A host lacking a required layout primitive should
-- leave the native details and the rest of the controls intact.
local warned=false
function M.mount(ui,parent,row,d)
    if not row.routePicture then return false end
    local ok,box=pcall(draw,row.routePicture,d,ui)
    if not ok then
        if not warned then
            warned=true
            print("[SynthesisAssist] Route diagram unavailable: "..tostring(box).."\n")
        end
        return false
    end
    require("mh.ui").pad(parent:AddChildToVerticalBox(box),0,0,0,8)
    return true
end

return M
