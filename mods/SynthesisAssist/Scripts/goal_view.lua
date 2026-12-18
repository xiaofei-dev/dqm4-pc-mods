local tr=require("synth_locale").t
local planner=require("goal_planner")
local reserves=require("reserve_view")
local parents=require("parent_policy")
local M={}

-- Keep the exact tier under the cursor. Only the minimum is shared
-- across a linear evolution family, including while reserves are paused.
function M.reserves(items,raw,db,index,policy,focusId)
    local stock=parents.stock(raw.monsters)
    local model=reserves.list(items,raw,policy or {},index,stock)
    model.screen,model.inlineQuotas,model.pageSize="goals",true,6
    table.insert(model.actions,1,{id="back",label=tr("返回预览","Back to preview")})
    model.reserveNotice=model.reservesPaused and tr("预留已暂停。","Reserves are paused.") or
        tr("持有按本阶计算，分支图标表示各阶共用预留。","Owned counts this tier. The branch marks a shared minimum.")
    local fusion=reserves.fusions(index)
    for _,item in ipairs(items) do
        local id=item.id
        local minimum=id and model.minimum(id)
        if minimum then
            local held=stock[id] or 0
            local row={id=id,label=item.name,heading=item.name,keywords=reserves.boosterAlias(item.name,id),
                cap=index and index.caps and index.caps[id],held=held,quota=minimum.quota,shared=minimum.shared,
                facets={owned=held>0,missing=held==0,fusion=fusion[id]}}
            model.rows[#model.rows+1]=row
            if id==focusId then model.selectedId=id end
            local caption=row.shared and tr("全线预留","Line minimum") or tr("预留","Minimum")
            row.actions={
                {id="lessQuota",label="−",disabled=row.quota<=0,discardEdits=true},
                {id="editQuota",label=caption.." "..row.quota,shortLabel=tostring(row.quota),discardEdits=true},
                {id="moreQuota",label="+",disabled=row.quota>=99,discardEdits=true},
            }
        end
    end
    if not model.selectedId and model.rows[1] then model.selectedId=model.rows[1].id end

    -- Render only the selected talent. Show the recipe with the fewest
    -- missing ingredients, using the same native choice rules as builds.
    local function bestRecipe(choices)
        local best,missing
        for _,route in ipairs(choices) do
            local gap=0
            for _,id in ipairs(route) do if not stock[id] then gap=gap+1 end end
            if not best or gap<missing then best,missing=route,gap end
        end
        return best
    end
    local details={}
    function model.goalSections(row)
        local id=row.id
        if details[id] then return details[id] end
        local sections={}
        for _,section in ipairs(model.details(id)) do sections[#sections+1]=section end
        local choices=index and index.recipes and index.recipes.nextSkills and planner.routes(index,id) or {}
        local best=bestRecipe(choices)
        if best then
            local parts={}
            for _,input in ipairs(best) do
                local name=db.skills[input] and db.skills[input].name or input
                local cap=index.caps and index.caps[input]
                parts[#parts+1]=cap and (tr("%s　%d 点 · 持有 %d 份","%s   %d SP · Owned: %d")):format(name,cap,stock[input] or 0)
                    or (tr("%s　持有 %d","%s   Owned: %d")):format(name,stock[input] or 0)
            end
            local caption=#choices==1 and tr("所需材料","Required ingredients") or (tr("材料示例 · 共 %d 种配方","Example recipe · %d available")):format(#choices)
            sections[#sections+1]={label=caption,text=table.concat(parts,"\n")}
        end
        details[id]=sections
        return sections
    end
    return model
end
return M
