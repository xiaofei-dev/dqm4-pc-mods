local locale=require("synth_locale")
local tr=locale.t
local goals=require("goal_planner")
local parents=require("parent_policy")
local reserves=require("reserve_view")
local priorityView=require("priority_view")
local priorities=require("synthesis_priorities")
local M={}
local grades={"G","F","E","D","C","B","A","S","X"}
local function action(id,label)
    return {id=id,label=label}
end
local function destructive(id,label,detail)
    return {id=id,label=label,destructive=true,confirmText=detail}
end
local function label(map,id)
    local r=map[id]
    return r and r.name and r.name~="" and r.name or id
end
-- The game's MonsterKind FName is distinct from a localized label, nickname
-- or recipe key. In particular, do not normalize the width of digits here.
local function portraitKind(kind)
    return locale.readableName(kind) and kind~="None" and kind or nil
end
local function parentName(m,db)
    local species=label(db.species or {},m.kind)
    return locale.monsterName(m,species or tostring(m.id))
end
local function parent(m,db)
    local name=parentName(m,db)
    local points=m.unspent
    for _,sk in ipairs(m.skills) do
        if type(points)=="number" and type(sk)=="table" and type(sk.points)=="number" then points=points+sk.points else points=nil end
    end
    local tags=(m.favorite and tr("　喜欢"," · Favourite") or "")..(m.party and tr("　出战"," · Active") or (m.reserve and tr("　替补"," · Reserve") or ""))
    return (tr("%s　%d级 +%d%s%s　个体编号 %s","%s   Lv. %d  +%d%s%s   ID %s")):format(name,m.level,m.plus,points and (tr("　总技能点 ","   Total SP: ")..points) or "",tags,m.id)
end
local currentTab={
    status="tabPreview",preview="tabPreview",settings="settings",goals="skills",
    quotas="skills",wanted="monsters",routeReserves="reserves",completed="monsters",trainingItems="monsters",builds="monsters",monsterSettings="monsters",
    recovery="recovery",locks="reserves"
}
-- Short captions are used only when a translated name cannot fit one column
-- of the strip. Keep the full name on the model and in contextual help.
local compactMonsterTabs={
    en={wanted="Monsterpedia",builds="Builds",monsterSettings="Settings"},
    ja={monsterSettings="設定"},
    fr={wanted="Bestiaire",builds="Profils",monsterSettings="Réglages"},
    de={wanted="Monsterziele",builds="Profile",monsterSettings="Einstellungen"},
    es={wanted="Bestiario",builds="Perfiles",monsterSettings="Ajustes"},
    it={wanted="Bestiario",builds="Profili",monsterSettings="Opzioni"},
}
function M.workspace(model)
    local screen=model.screen
    local quota=screen:match("^quota%-")
    local active=currentTab[screen] or (quota and "skills")
    if not active then return model end
    model.tabs={}
    local tabs={
        {"tabPreview",tr("配对预览","Pairs")},{"settings",tr("配对规则","Pairing rules")},
        {"skills",tr("技能预留","Talent reserves")},{"monsters",tr("怪物","Monsters")},
        {"reserves",require("reserve_controls").words()[1]}
    }
    model.lastBatch={id="recovery",label=locale.lastBatchLabel(),
        active=screen=="recovery",disabled=screen=="recovery",discardEdits=true}
    local short={settings=({fr="Règles",es="Reglas",it="Regole"})[locale.current()],
        skills=({en="Talent min.",fr="Min. talents",es="Mín. talentos",it="Min. talenti",de="Talentmin."})[locale.current()]}
    for i,tab in ipairs(tabs) do
        model.tabs[i]={id=tab[1],label=tab[2],active=active==tab[1],shortLabel=short[tab[1]],
            disabled=active==tab[1],discardEdits=true}
    end
    if active=="monsters" or active=="reserves" then
        model.subtabs={}
        local function add(id,name)
            model.subtabs[#model.subtabs+1]={id=id,label=name,active=screen==id,
                disabled=screen==id,discardEdits=true}
        end
        if active=="monsters" then
            add("wanted",tr("图鉴目标","Monsterpedia goals"))
            add("builds",tr("毕业制作","Monster builds"))
            add("completed",require("completed_view").words()[1])
            add("monsterSettings",tr("怪物设置","Monster settings"))
            local compact=compactMonsterTabs[locale.current()] or {}
            for _,tab in ipairs(model.subtabs) do
                tab.shortLabel=compact[tab.id]
                if screen=="trainingItems" then tab.active=tab.id==(model.itemOrigin or "completed") end
            end
        else
            add("routeReserves",tr("毕业和图鉴预留","Build & dex reserves"))
            add("locks",tr("已锁亲本","Locked parents"))
        end
    end
    return model
end
function M.status(text,busy)
    local actions=busy and {} or {action("search",tr("重新搜索","Search again"))}
    return {screen="status",title=tr("合成助手","Synthesis Assist"),description=text,actions=actions}
end
-- Use the same recipes as the planner. A displayed source must be mastered by
-- these parents after the planned spending, with only one qualifying recipe.
local function evolutionRoute(index,target,points,cache)
    if not index or not index.recipes or not index.caps then return end
    if not cache[target] then cache[target]=goals.routes(index,target) end
    local match
    for _,route in ipairs(cache[target]) do
        local ready=true
        for _,id in ipairs(route) do
            if not points[id] or not index.caps[id] or points[id]<index.caps[id] then ready=false; break end
        end
        if ready then
            if match then return end
            match=route
        end
    end
    return match
end
local function treeId(skill)
    if type(skill)=="table" then return skill.id end
    return skill
end
local function inheritance(search,r,cache)
    local names=search.db.skills
    local points,owners,order,spend,spendHints={},{},{},{},{}
    for n,parentId in ipairs({r.a,r.b}) do
        for _,tree in ipairs(search.byId[parentId].skills) do
            local id=treeId(tree)
            if not owners[id] then order[#order+1]=id end
            owners[id]=owners[id] and 3 or n
            if type(tree)=="table" and type(tree.points)=="number" then points[id]=(points[id] or 0)+tree.points end
        end
        local allocation=r.allocation and r.allocation[parentId]
        for _,sk in ipairs(allocation and allocation.skills or {}) do
            if sk.add>0 then
                if points[sk.id] then points[sk.id]=points[sk.id]+sk.add end
                spend[#spend+1]=(tr("亲本%d　%s +%d","Parent %d: %s +%d")):format(n,label(names,sk.id),sk.add)
                spendHints[#spendHints+1]={skill=sk.id,text=spend[#spend],parentIndex=n,amount=sk.add,name=label(names,sk.id)}
            end
        end
    end
    local evolved,combined,materials,kept,trees,routes,treeHints={},{},{},{},{},{},{}
    for _,id in ipairs(r.upgrades or {}) do evolved[id]=true end
    for _,id in ipairs(r.combinations or {}) do combined[id]=true end
    for j,skill in ipairs(r.skills or {}) do
        local id=treeId(skill)
        kept[id]=true
        local value=r.skillPoints and r.skillPoints[j]
        if not value and search.inherited and search.inherited[r.a] then value=search.inherited[r.a][id] end
        local name=label(names,id)
        local line=name..(value and (tr("　%d 点","   %d SP")):format(value) or "")
        if evolved[id] then
            local route=evolutionRoute(search.index,id,points,cache)
            local sources={}
            for _,ingredient in ipairs(route or {}) do
                sources[#sources+1]=label(names,ingredient)
                materials[ingredient]=materials[ingredient] or {}
                table.insert(materials[ingredient],label(names,id))
            end
            routes[id]=sources
            if combined[id] then
                line=line..(#sources>1 and tr("（%s 合成）"," (fusion of %s)"):format(table.concat(sources,tr("＋"," + "))) or tr("（双材料合成）"," (two-talent fusion)"))
            else
                line=line..(#sources>0 and tr("（由%s进化）"," (evolved from %s)"):format(table.concat(sources,tr("＋"," + "))) or tr("（本次进化）"," (evolved)"))
            end
        end
        trees[#trees+1]=line
        treeHints[#treeHints+1]={skill=id,text=line,name=name,points=value,evolved=evolved[id],fusion=combined[id],
            sources=routes[id],graduate=search.index and search.index.terminal and search.index.terminal[id]}
    end
    return {owners=owners,order=order,kept=kept,trees=trees,spend=spend,materials=materials,
        routes=routes,evolved=evolved,combined=combined,treeHints=treeHints,spendHints=spendHints}
end
local function skillSections(info,names)
    local sections={}
    if #info.trees==0 then return sections end
    sections[#sections+1]={kind="inherited",label=tr("子代技能与起始点数","Inherited talents and starting SP"),text=table.concat(info.trees,"\n"),role="ok",talents=info.treeHints}
    local omitted={{},{},{}}
    for _,id in ipairs(info.order) do
        if not info.kept[id] then
            local list=omitted[info.owners[id]]
            list[#list+1]=label(names,id)..(info.materials[id] and tr("（材料）"," (ingredient)") or "")
        end
    end
    local lines,omittedHints={},{}
    for n,side in ipairs({tr("亲本一","Parent 1"),tr("亲本二","Parent 2"),tr("双方都有","Both parents")}) do
        if #omitted[n]>0 then lines[#lines+1]=side..tr("　","  ")..table.concat(omitted[n],tr("、",", ")) end
        local position=0
        for _,id in ipairs(info.order) do
            if not info.kept[id] and info.owners[id]==n then
                position=position+1
                omittedHints[#omittedHints+1]={skill=id,parentIndex=n,name=omitted[n][position],text=side..tr("　","  ")..omitted[n][position]}
            end
        end
    end
    if #lines>0 then sections[#sections+1]={kind="omitted",label=tr("亲本原有、子代未选","Parent talents left behind"),text=table.concat(lines,"\n"),role="warn",talents=omittedHints} end
    if #info.spend>0 then sections[#sections+1]={kind="spent",label=tr("合成前给亲本加点","SP to spend before synthesis"),text=table.concat(info.spend,"\n"),talents=info.spendHints} end
    return sections
end

local function gainReason(info,id,species)
    local sources=info.routes[id]
    if sources and #sources>0 then
        local reason=#sources>1 and tr("由%s合成，子代已继承。","The offspring inherits a fusion of %s.") or
            tr("由%s进化，子代已继承。","The offspring inherits the next tier of %s.")
        return reason:format(table.concat(sources,tr("＋"," + ")))
    end
    if info.combined[id] then return tr("本对解锁双材料合成树，子代已继承。","The parents unlock this two-talent fusion and the offspring inherits it.") end
    if info.evolved[id] then return tr("本对解锁进化树，子代已继承。","The parents unlock this evolution and the offspring inherits it.") end
    if species and species.innate==id then return tr("子代继承了本种族的固有技能树。","The offspring inherits its species' innate talent.") end
    return tr("双方亲本均未携带，子代选入了这棵树。","Neither parent has this talent. The offspring gains a copy.")
end
local function lossReason(info,id,childTrees,search)
    local side=({tr("亲本一携带","Parent 1 carries this talent"),tr("亲本二携带","Parent 2 carries this talent"),tr("双方亲本各带一份","Both parents carry this talent")})[info.owners[id]]
    if info.kept[id] then return side..tr("，子代合并继承一份。",". The offspring inherits a single copy.") end
    if info.materials[id] then
        return side..tr("，作为「%s」的进化材料，原树未继承。",". It was used to evolve %s. The offspring did not keep the original talent."):format(table.concat(info.materials[id],tr("、",", ")))
    end
    local lineage=search.index and search.index.lineage
    if lineage and lineage.family[id] then
        for _,tree in ipairs(childTrees) do
            local kept=treeId(tree)
            if lineage.family[kept]==lineage.family[id] and lineage.rank[kept]>lineage.rank[id] then
                return side..tr("，子代保留了同路线的更高阶「%s」。",". The offspring keeps %s, a higher tier in the same line."):format(label(search.db.skills,kept))
            end
        end
    end
    if #childTrees==3 then return side..tr("，三个继承位均用于其他技能。",". All three slots go to other talents.") end
    return side..tr("，本对选定的子代技能中未保留此树。",". The offspring's selected talents leave it out.")
end
local function buildLabel(r,db)
    if not r.buildSlot then return end
    local slot=tr("制作 #%d","Build #%d"):format(r.buildSlot)
    local stage=r.bridge and require("bridge_view").words()[1] or r.bridgeReturn and require("bridge_view").words()[2]
        or r.buildProgress and require("build_strategy").words()[1] or r.buildPeakScore and (require("build_peak_text")()[6].." "..r.buildPeakScore.."/"..(r.buildPeakGoal or 10))
        or r.buildNeedsEnhancement and tr("配装已齐，待强化","Build ready for enhancement")
        or r.buildFinal and tr("成品","Finished monster") or tr("中间材料","Ingredient")
    local name=label(db.species or {},r.buildTarget or r.species)
    return slot.." · "..stage.." · "..name,slot,stage,name
end

local function collectChanges(entries,search,r,pairIndex,info)
    local db=search.db
    local pair=parentName(search.byId[r.a],db).." × "..parentName(search.byId[r.b],db)
    local child=r.name or label(db.species or {},r.species) or tr("子代","Offspring")
    if r.buildSlot then child=child.."  ·  "..buildLabel(r,db) end
    local childKind=portraitKind(r.species)
    local inherited={}
    for _,skill in ipairs(r.skills) do
        local id=treeId(skill)
        local flags={}
        if search.index and search.index.terminal and search.index.terminal[id] then flags[#flags+1]=tr("毕业","Endgame") end
        if info.combined[id] then flags[#flags+1]=tr("双材料","Fusion") elseif info.evolved[id] then flags[#flags+1]=tr("进化"," (evolution)") end
        inherited[#inherited+1]=label(db.skills,id)..(#flags>0 and tr("（"," (")..table.concat(flags,tr("、",", "))..tr("）",")") or "")
    end
    local inheritedText=table.concat(inherited,tr("、",", "))
    local function record(id,before,after,reason)
        local item=entries[id]
        if not item then
            local cap=(db.maxPoints and db.maxPoints[id]) or (search.index and search.index.caps and search.index.caps[id])
            item={id=id,name=tostring(label(db.skills,id)),cap=cap,added=0,removed=0,contributions={}}
            entries[id]=item
        end
        local delta=after-before
        if delta>0 then item.added=item.added+delta else item.removed=item.removed-delta end
        item.contributions[#item.contributions+1]={pairId=r.a,pairIndex=pairIndex,parentA=r.a,parentB=r.b,
            parents=pair,child=child,portraitKind=childKind,before=before,after=after,delta=delta,reason=reason,inherited=inheritedText}
    end
    for _,id in ipairs(info.order) do
        local before=info.owners[id]==3 and 2 or 1
        local after=info.kept[id] and 1 or 0
        if before~=after then record(id,before,after,lossReason(info,id,r.skills,search)) end
    end
    local species=db.species and db.species[r.species]
    for _,skill in ipairs(r.skills) do
        local id=treeId(skill)
        if not info.owners[id] then record(id,0,1,gainReason(info,id,species)) end
    end
end

function M.backupLabel()
    return tr("合成前自动备份","Auto backup before synthesis")
end
function M.backupHelp()
    return tr("默认开启。合成前备份最近写入磁盘的游戏存档。关闭后不再新建备份，已有备份会保留。",
        "On by default. Backs up the latest save on disk before synthesis. Turn it off to skip new backups and keep any existing backup.")
end

local reserveKinds={"xReserveLoss","buildReserveLoss"}
local function reserveLabel(kind,copies)
    if kind=="buildReserveLoss" then
        return tr("毕业制作 · 动用预留技能 %d 份","Builds · Reserved talent copies used × %d"):format(copies)
    end
    return tr("X 级图鉴路线 · 动用预留技能 %d 份","X goal route · Reserved talent copies used × %d"):format(copies)
end

-- Both parents may contribute a copy of the same talent.
local function reserveCost(loss,names)
    local copies,items=0,{}
    for id,count in pairs(loss) do
        if count>0 then
            copies=copies+count
            items[#items+1]=label(names,id).." −"..count
        end
    end
    if copies>0 then
        table.sort(items)
        return copies,table.concat(items,tr("、",", "))
    end
end

local function onlineReductionLabel()
    return tr("在线技能 · 份数减少","Online talents · Fewer copies")
end

-- Warn on the exact tiers lost across the whole selection, even if the
-- shared family minimum is met or the player has paused reserve checks.
local function onlineWarning(changes)
    local lost,reduced,lines={},{},{}
    for _,item in ipairs(changes.decreases) do
        if item.buildOnlineLoss then
            if item.stockAfter==0 then
                lost[#lost+1]=item.name
            else
                local left=locale.reviewStock(item.stockAfter,true)
                reduced[#reduced+1]=item.name.." −"..item.count..(left and " ("..left..")" or "")
            end
        end
    end
    local sep=tr("、",", ")
    if #lost>0 then
        lines[#lines+1]=tr("在线技能 · 将失去最后一份","Online talents · Last copy lost").."  "..table.concat(lost,sep)
    end
    if #reduced>0 then lines[#lines+1]=onlineReductionLabel().."  "..table.concat(reduced,sep) end
    if #lines>0 then return table.concat(lines,"\n") end
end

-- Use the same individual and pair checks as batch preparation. A species
-- match or an offer for a different selection cannot identify the original.
local function rebuildWarning(search,row,a,b)
    if row.bridge then return require("bridge_view").warning(row,search.db) end
    local p=search.policy
    local goal=row.buildFinal and p and p.builds and p.builds[row.buildSlot]
    if not (goal and goal.rework) then return end
    local id=parents.reworkParent(p,row,a,b)
    if id then return require("build_strategy").actions()[7]:format(id) end
    local pin=p.autoFresh and p.autoFresh[row.buildSlot]
    if pin and pin.session and search.raw and search.raw.nativeRoster and pin.session==search.raw.pairSession then
        id=parents.freshOriginal(p,row,a,b)
        if id then return require("build_strategy").actions()[8]:format(id) end
    end
end

local function batchConfirmation(search,rows,routeCache,inspected,autoBackup)
    if type(rows)~="table" or #rows==0 then return nil,tr("请先选择配对","No pairs selected.") end
    if not search or not search.byId or not search.db or not search.db.skills then
        return nil,tr("无法读取亲本及技能资料，请重新搜索","Could not read the parents or their talents. Run the search again.")
    end
    if require("build_seed_step").fallbackConflicts(search.policy,rows) then
        return nil,tr("制作方案已变化，请重新搜索。","The build changed. Search again.")
    end
    local entries,used={},{}
    local bySpecies,builds,rebuilds={},{},{}
    local offspring={total=#rows,kinds={},unidentified=0,newKinds=0}
    local registered=priorities.known(search.raw,search.input and search.input.previousBirths)
    local points,copies=0,{xReserveLoss=0,buildReserveLoss=0}
    -- A later pair may replace a spent copy. Track use separately from net stock.
    local spent={xReserveLoss={},buildReserveLoss={}}
    for i=1,#rows do
        local r=rows[i]
        if type(r)~="table" then return nil,tr("无法核对所选配对，请重新搜索","Could not verify the selected pairs. Run the search again.") end
        local a,b=search.byId[r.a],search.byId[r.b]
        if not a or not b or a==b or used[r.a] or used[r.b] then
            return nil,tr("无法核对这批配对的亲本，请重新搜索","Could not verify the parents in this batch. Run the search again.")
        end
        if not parents.validTrees(a.skills) or not parents.validTrees(b.skills) or not parents.validTrees(r.skills) then
            return nil,tr("无法核对这批配对的技能树，请重新搜索","Could not verify the talents in this batch. Run the search again.")
        end
        used[r.a],used[r.b]=true,true
        local rebuild=rebuildWarning(search,r,a,b)
        if rebuild then rebuilds[#rebuilds+1]=rebuild end
        local info=inheritance(search,r,routeCache)
        if inspected then inspected[r]=info end
        collectChanges(entries,search,r,i,info)
        if r.buildOnlineLoss then
            for id,count in pairs(r.buildOnlineLoss) do
                if count>0 and entries[id] then entries[id].buildOnlineLoss=true end
            end
        end
        for _,kind in ipairs(reserveKinds) do
            if r[kind] then
                for id,count in pairs(r[kind]) do
                    copies[kind]=copies[kind]+count
                    spent[kind][id]=(spent[kind][id] or 0)+count
                    if count>0 and entries[id] then
                        entries[id][kind]=true
                        entries[id].lastReserveUse=kind
                        local pair=entries[id].contributions[#entries[id].contributions]
                        if pair and pair.pairIndex==i then
                            pair.reserveUse=(pair.reserveUse and pair.reserveUse.."  ·  " or "")..reserveLabel(kind,count)
                        end
                    end
                end
            end
        end
        points=points+(r.spend or r.cost or 0)
        if r.species and r.species~="" then
            local kind=bySpecies[r.species]
            if not kind then
                local data=search.db.species and search.db.species[r.species]
                kind={id=r.species,portraitKind=portraitKind(r.species),name=data and data.name~="" and data.name or r.name or r.species,
                    count=0,new=registered and not registered[r.species]}
                bySpecies[r.species]=kind
                offspring.kinds[#offspring.kinds+1]=kind
                if kind.new then offspring.newKinds=offspring.newKinds+1 end
            end
            kind.count=kind.count+1
            if r.buildSlot then
                local title=buildLabel(r,search.db)
                kind.builds=kind.builds or {}
                kind.builds[#kind.builds+1]=title
                builds[#builds+1]=title
            end
        else
            offspring.unidentified=offspring.unidentified+1
        end
    end
    table.sort(offspring.kinds,function(a,b)
        if a.count~=b.count then return a.count>b.count end
        if a.name~=b.name then return a.name<b.name end
        return a.id<b.id
    end)
    -- All other carriers survive this batch, so only these parents and their
    -- selected offspring contribute to the roster-wide difference.
    local changes={decreases={},increases={}}
    local finals=search.index and search.index.terminal
    local stock=search.raw and search.raw.monsters and parents.stock(search.raw.monsters)
    local finalDelta,newFinals=0,0
    for id,item in pairs(entries) do
        local n=item.added-item.removed
        if n~=0 then
            local list=n<0 and changes.decreases or changes.increases
            item.count=math.abs(n)
            if stock then
                item.stockBefore=stock[id] or 0
                item.stockAfter=item.stockBefore+n
            end
            list[#list+1]=item
            if finals and finals[id] then
                finalDelta=finalDelta+n
                if stock and (stock[id] or 0)==0 and n>0 then newFinals=newFinals+1 end
            end
        end
    end
    reserves.sortBySeries(changes.decreases)
    reserves.sortBySeries(changes.increases)
    local result=destructive("all",tr("核对所选配对","Review selected pairs"),
        (tr("共 %d 对，消耗 %d 只亲本，投入 %d 技能点。","Selected pairs: %d. Parents consumed: %d. SP to spend: %d.")):format(#rows,2*#rows,points))
    result.offspring=offspring
    result.confirmText=result.confirmText.."\n"..tr("预计子代 %d 只，共 %d 种","Expected offspring: %d across %d species"):format(offspring.total,#offspring.kinds)
    if offspring.unidentified>0 then
        result.confirmText=result.confirmText..tr("，另有 %d 只种族未知"," (%d with unknown species)"):format(offspring.unidentified)
    end
    local highlights={}
    if finalDelta~=0 then
        highlights[#highlights+1]=(tr("毕业树净%s %d 份","Net endgame talent %s: %d")):format(finalDelta>0 and tr("增","gain") or tr("减","loss"),math.abs(finalDelta))
    end
    if newFinals>0 then highlights[#highlights+1]=(tr("补齐此前未持有的毕业树 %d 种","previously unowned endgame talents: %d")):format(newFinals) end
    if offspring.newKinds>0 then highlights[#highlights+1]=tr("预计新开图鉴 %d 种","new species expected: %d"):format(offspring.newKinds) end
    if #builds>0 then highlights[#highlights+1]=table.concat(builds,"   /   ") end
    if #highlights>0 then result.confirmText=result.confirmText.."\n"..table.concat(highlights,tr("，",", "))..tr("。",".") end
    local training=require("rare_route_status").summary(search,rows)
    if training~="" then result.confirmText=result.confirmText.."\n"..training end
    local warning=autoBackup==false
        and tr("自动备份已关闭。本批不会新建备份，已有备份会保留。","Auto backup is off. This batch will not create a backup. Any existing backup will be kept.")
        or tr("开始前会备份最近写入磁盘的游戏存档，替换上次批量备份。","Starting this batch replaces the previous backup with the latest save written to disk.")
    local notes,details={},{}
    local reserveTitle
    for _,kind in ipairs(reserveKinds) do
        if copies[kind]>0 then
            reserveTitle=reserveLabel(kind,copies[kind])
            local message=reserveTitle
            local _,items=reserveCost(spent[kind],search.db.skills)
            local detail=items
            -- Report each last copy once, and only if no selected birth replaces it.
            local last={}
            for _,item in ipairs(changes.decreases) do
                if item.lastReserveUse==kind and item.stockAfter==0 and not item.buildOnlineLoss then
                    last[#last+1]=item.name
                end
            end
            if #last>0 then
                local suffix="  ·  "..tr("将失去最后一份","Last copy lost").."  "..table.concat(last,tr("、",", "))
                message=message..suffix
                detail=detail..suffix
            end
            notes[#notes+1]=message
            details[#details+1]={title=reserveTitle,text=detail}
            if kind=="xReserveLoss" then result.xReserveWarning=message else result.buildReserveWarning=message end
        end
    end
    if #notes>0 then result.reserveWarning=table.concat(notes,"   /   ") end
    -- The route strip is a single line. Put both totals before any talent
    -- names so a long X warning cannot hide the build cost.
    if #notes>1 then
        result.reserveBrief=tr("动用预留 · X 路线 %d 份 · 毕业制作 %d 份",
            "Reserves used · X routes × %d · Builds × %d"):format(copies.xReserveLoss,copies.buildReserveLoss)
    end
    if reserveTitle then
        reserveTitle=result.reserveBrief or reserveTitle
        for i,row in ipairs(details) do
            details[i]=(result.reserveBrief and row.title.."  ·  " or "")..row.text
        end
        result.confirmText=result.reserveWarning.."\n"..result.confirmText
    elseif search.lineagePreview then
        local note=tr("仅本对放宽默认技能预留","Reduced default reserves for this pair only")
        training=note..(training~="" and "  ·  "..training or "")
        result.confirmText=note.."\n"..result.confirmText
    end
    result.favoriteWarning=require("favorite_review").warning(search,rows,parentName)
    if result.favoriteWarning then result.confirmText=result.favoriteWarning.."\n"..result.confirmText end
    result.onlineWarning=onlineWarning(changes)
    if result.onlineWarning then result.confirmText=result.onlineWarning.."\n"..result.confirmText end
    result.confirmText=result.confirmText.."\n"..warning
    if #rebuilds>0 then
        result.bridgeWarning=table.concat(rebuilds,"\n")
        result.confirmText=result.bridgeWarning.."\n"..result.confirmText
    end
    result.confirmTitle=tr("核对批量合成","Review batch")
    result.confirmLabel=result.reserveWarning and tr("动用预留并合成","Use reserves and start synthesis")
        or tr("确认并开始合成","Confirm and start synthesis")
    result.cancelLabel=tr("返回预览","Back to preview")
    result.reviewSummary={points=points,warning=warning,bridgeWarning=result.bridgeWarning,autoBackup=autoBackup~=false,
        reserveTitle=reserveTitle,reserveDetails=details,
        onlineWarning=result.onlineWarning,favoriteWarning=result.favoriteWarning,training=training,highlights=table.concat(highlights,tr("，",", "))}
    result.skillChanges=changes
    result.reviewRows=rows
    return result
end
function M.batchConfirmation(search,rows,autoBackup)
    return batchConfirmation(search,rows,{},nil,autoBackup)
end

-- The parent count belongs to the search snapshot, even after the user
-- changes which pairs are selected. Pair constraints never subtract a parent.
local function unpairedDetails(sections,search,byId,labels)
    if not byId or not next(byId) then return end
    local context=search.input.parentContext
    local trees=search.input.terminal or {}
    local species=search.db.species
    local goals=search.wantedRoute and search.wantedRoute.goals or {}
    local title=tr("未配对的双技能亲本 · 持有 / 预留","Unpaired two-talent parents · Owned / Reserved")
    local lines={}
    local function flush()
        if #lines==0 then return end
        sections[#sections+1]={kind="twoSkill",label=title,text=table.concat(lines,"\n")}
        lines={}
    end
    for _,m in ipairs(search.eligible) do
        local reason=byId[m.id]
        if reason then
            local why=labels[reason]
            if reason=="route" then
                for _,target in ipairs(search.wanted or {}) do
                    local goal=goals[target]
                    if goal and goal.held and goal.held[m.id] then
                        why=why.." · "..label(species,target)
                        break
                    end
                end
            end
            local skills={}
            for _,sk in ipairs(m.skills) do
                local id=sk.id
                local key=parents.key(context.policy,id)
                local floor=context.policy.thresholds[key] or (not context.policy.family or not context.policy.family[id]) and trees[id] and 1 or 0
                local line=("%s %d/%d"):format(label(search.db.skills,id),parents.poolCount(context.stock,context.policy,id),floor)
                local claim=search.claims and search.claims[m.id]
                for _,item in ipairs(claim and claim.items or {}) do
                    if item.id==id and item.path[1] then
                        line=line..tr("（材料）"," (ingredient)").." → "..label(search.db.skills,item.path[1])
                    end
                end
                skills[#skills+1]=line
            end
            lines[#lines+1]=("%s  #%s  ·  %s\n%s"):format(parentName(m,search.db),m.id,why,table.concat(skills,"    "))
            if #lines==8 then flush() end
        end
    end
    flush()
end

local function eligibility(c,reserved,search)
    local excluded={}
    local function add(count,name)
        if count>0 then excluded[#excluded+1]=("%d   %s"):format(count,name) end
    end
    add(c.level,tr("低于 %d 级","Below level %d"):format(c.minLevel))
    add(c.team,tr("保护出战和替补","Protect party and reserves"))
    add(c.favorite,tr("保护喜欢的怪物","Protect favourites"))
    add(c.maxed,tr("未开启 +100 合成","+100 synthesis off"))
    add(c.maxPlus,tr("强化超过 +%d","Enhancement above +%d"):format(c.plusCap))
    add(c.trees,tr("技能树不符合条件","Talent tree requirements not met"))
    add(c.locked,tr("已锁亲本","Locked parents"))
    add(c.other,tr("其他保护或数据异常","Other protections or invalid data"))
    local sections={{label=tr("%d 级及以上共 %d 只","Level %d and above: %d monsters"):format(c.minLevel,c.atLevel),
        text=tr("牧场共 %d 只，筛选后可用 %d 只。","Roster: %d   ·   Eligible after filters: %d"):format(c.total,c.eligible),role="ok"}}
    if reserved then sections[#sections+1]=reserved end
    if #excluded>0 then
        sections[#sections+1]={kind="exclusions",label=tr("排除原因（每只只计首个原因）","Exclusions by first matching reason"),text=table.concat(excluded,"\n"),role="warn"}
    end
    local pairs=c.pairStats
    if pairs then
        if pairs.sampled then
            sections[#sections+1]={label=tr("配对规则","Pairing rules"),
                text=tr("路线筛选覆盖全部候选，清理统计基于精选的 %d 种配对。","All candidates were checked for goals. Cleanup results use a shortlist of %d pairs."):format(pairs.sampled)}
        end
        local discovery=pairs.discovery
        if discovery then
            local note=tr("每种只计一次。候选可能共用亲本或受预留限制，未必能在同一批合成。","Each species counts once. Shared parents or reserves may prevent you from obtaining every candidate in one batch.")
            if (discovery.added or 0)>0 then
                note=note.."\n"..tr("原计划已包含最终核对时补回的 %d 种。","Entries restored during final checks and included in the plan: %d"):format(discovery.added)
            end
            sections[#sections+1]={
                label=tr("新图鉴　原计划 %d 种 / 初筛候选 %d 种","New entries   ·   Original plan %d / Candidates %d"):format(discovery.planned,discovery.offered),
                text=note,role="ok"}
        end
        local u=pairs.unmatched
        if u then
            local reasons,labels={},{}
            local function why(key,reason)
                local n=u[key]
                labels[key]=reason
                if n>0 then reasons[#reasons+1]=("%d   %s"):format(n,reason) end
            end
            why("route",tr("留作怪物目标的材料","Set aside for monster goals"))
            why("gap",tr("与所有其他亲本的技能点差都超限","SP gap too large with every partner"))
            why("none",tr("没有通过预留和配方检查的搭档","No partner passed reserve and recipe checks"))
            why("busy",tr("合适的搭档已配对或留给怪物目标","Suitable partners already paired or reserved for goals"))
            why("loss",tr("与剩余搭档合成会减少毕业或预留技能","Remaining options would lose endgame or reserved talents"))
            why("batch",tr("仍有备选搭档，本批按优先级和继承限制未选用","Alternatives left out by batch priorities or inheritance limits"))
            if (pairs.withheld or 0)>0 then
                reasons[#reasons+1]=tr("为保住毕业技能和预留份数，暂缓 %d 对。","Endgame and reserve checks held back %d pairs."):format(pairs.withheld)
            end
            sections[#sections+1]={kind="unmatched",label=tr("本批 %d 对，使用 %d 只，剩余 %d 只","Plan: %d pairs   ·   Parents used: %d   ·   Unpaired: %d"):format(pairs.planned,pairs.planned*2,u.total),
                text=table.concat(reasons,"\n"),role="ok"}
            unpairedDetails(sections,search,pairs.twoSkill,labels)
        end
        sections[#sections+1]={
            kind="checks",label=tr("检查 %d 种组合，%d 种通过初筛","Combinations checked: %d   ·   Passed first checks: %d"):format(pairs.checked,pairs.offers),
            text=tr("技能点差超限 %d 对，受技能或材料预留限制 %d 对。","Excluded by SP gap: %d   ·   By talent or parent reserves: %d"):format(pairs.gap,pairs.reserve).."\n"..
                tr("其他条件排除 %d 种。不同组合可能用到同一只亲本，本批每只只能用一次。","Other exclusions: %d. Combinations can share a parent. Each parent can be used only once."):format(pairs.checked-pairs.gap-pairs.reserve-pairs.offers)}
    end
    sections[#sections+1]={label=tr("最大技能点差","Max SP difference").."   "..(c.gap or tr("不限","Any")),
        text=tr("技能点差只在配对时检查。子代能继承预留技能时，亲本仍可参与合成。","The SP gap applies only to pairs. Parents can still be used if the offspring inherits the reserved talents.")}
    return {screen="eligibility",title=tr("亲本筛选明细","Parent eligibility"),sections=sections}
end

local function currentTargets(search)
    local targets={}
    if search.wantedRoute then
        local registered=search.raw and search.raw.registered or {}
        for _,id in ipairs(require("rare_route_status").targets(search)) do
            if not registered[id] then targets[#targets+1]=id end
        end
    end
    return targets
end

local function reserveReport(search,model,key,parts,targets)
    local groups,total=require("wanted_view").reserveGroups(search.raw,search.db,targets,search.wantedRoute,search)
    if not groups then return end
    local title=tr("毕业和图鉴预留","Build & dex reserves").."  "..total..tr(" 只","")
    model.routeReserveCount=total
    if total>0 then
        model.actions[#model.actions+1]=action("routeReserves",key and (key.."  "..title) or title)
    else
        parts[#parts+1]=title
    end
    local eligible,lines,count={},{},0
    for _,m in ipairs(search.eligible) do if m.id then eligible[m.id]=true end end
    for _,group in ipairs(groups) do
        local plan=group.id and search.wantedRoute.goals[group.id]
        local reason=group.buildSlot and tr("毕业","Build")
            or group.automatic and tr("整树自动锁定","Tree auto-locked")
            or plan.singleReserve and tr("路线未齐，最多留 1 只","Incomplete · at most 1 held")
            or tr("按配方用量预留","Recipe quantities")
        lines[#lines+1]=group.name.." × "..#group.members..(#group.members>0 and "  ·  "..reason or "")
        for _,item in ipairs(group.members) do
            if eligible[item.monster.id] then count=count+1 end
        end
    end
    if total>0 then
        model.eligibleReserves=count
        lines[#lines+1]=tr("这些个体用于图鉴或毕业制作，不参加普通配对。其中 %d 只通过了亲本筛选。","These monsters are reserved for entries or builds and skip ordinary pairs. %d passed the parent filters."):format(count)
    end
    return {label=title,text=table.concat(lines,"\n"),role="value"}
end

-- Build this once per preview, from the same roster and checked rows that
-- the player is reviewing. Opening the report never starts a new scan.
local function routeNotice(p,notices,moleDlc,targets,estimates)
    local search=p.search
    local tasks=require("scout_builds")
    local builds=tasks.policy(search)
    local talents=require("scout_talents")
    local goal=talents.goal(search)
    if not targets[1] and not builds and not goal then return nil,"" end
    local status=require("rare_route_status")
    local claims={unlimited=builds~=nil or goal~=nil}
    local wanted,advice=require("wanted_view"),{}
    local hints=wanted.scouting(search.raw,search.db,
        {wantedEnabled=true,wantedSpecies=targets,moleDlc=moleDlc},search.wantedRoute,p.rows,nil,advice,claims)
    if targets[1] and search.raw and search.wantedRoute then
        local context=search.input and search.input.parentContext
        local policy=context and context.policy or search.policy or {}
        local estimate=wanted.estimator(search.raw,search.db,search.wantedRoute,p.rows,nil,moleDlc,
            claims,advice,policy.treeLocks or {})
        for _,id in ipairs(targets) do
            local plan=search.wantedRoute.goals[id]
            if plan then
                local row={id=id,facets={}}
                estimate(row,plan)
                estimates.goals[id]=row.estimate
            end
        end
    end
    local sections,shown,brief={},claims.guided or {},nil
    for _,goal in ipairs(hints) do
        local a=goal.advice
        shown[goal.id]=a.complete
        brief=brief or goal.name.." · "..a.brief
        sections[#sections+1]={label=goal.name,role="gold",portraitKind=goal.id,members=a.items,scouting=true}
    end
    if builds or goal then
        claims.unlimited=nil
        tasks.append(search.raw,search.db,builds,search.wantedRoute or {},p.rows,claims,sections,moleDlc,
            search.buildReport,search.index)
        talents.append(search.raw,search.db,builds or search.policy,goal,claims,sections,moleDlc)
        local limits=require("scout_limit")
        sections=limits.combined(limits.sections(sections,claims),claims)
        local first=sections[1] and sections[1].members[1]
        if first then brief=first.brief..(first.location and first.location~="" and " · "..first.location or "") end
    end
    local paused=status.summary(search,nil,notices,shown)
    for _,item in ipairs(notices) do
        local count=estimates.goals[item.portraitKind]
        if count then item.text=count.."\n"..item.text end
    end
    local details
    if notices[1] then
        local first=notices[1]
        local plan=search.wantedRoute.goals[first.portraitKind]
        details={screen="eligibility",title=tr("路线详情","Route details"),sections=notices,
            brief=first.label.." · "..(status.brief(plan,search.db) or first.text)}
    end
    if claims.batchNote then table.insert(sections,1,{label=tr("抓怪指引","Scouting guide"),text=claims.batchNote,role="warn"}) end
    if not brief then return details,paused,claims end
    return {screen="eligibility",title=tr("抓怪指引","Scouting guide"),brief=brief,
        sections=sections,scouting=true,details=details},paused,claims
end

-- A search can produce ordinary cleanup pairs while every build is waiting.
-- Keep the reason visible on the same row as the existing route notices.
local function buildNotice(p,notice,notices,estimates,moleDlc)
    local report=p.search.buildReport
    if not report or not next(report) then return notice end
    local context=p.search.input and p.search.input.parentContext
    local policy=context and context.policy or p.search.policy or {}
    local requests=policy.builds or {}
    local bound
    if next(requests) and p.search.raw and p.search.raw.monsters then
        report,bound=require("build_planner").report(requests,p.search.raw,p.search.db,p.search,policy,moleDlc)
    end
    local selection={}
    for _,r in ipairs(p.scope.base) do
        if r.buildSlot then selection[r.buildSlot]=false end
    end
    for _,r in ipairs(p.rows) do
        if r.buildSlot then selection[r.buildSlot]=true end
    end
    local sections={}
    for slot=1,4 do
        local item=report[slot]
        if item then
            local kind=requests[slot] and requests[slot].species
            local title=tr("制作 #%d","Build #%d"):format(slot)
            if kind then title=title.." · "..label(p.search.db.species,kind) end
            local waiting=item.missingSkills and #item.missingSkills>0
            local status=not waiting and selection[slot]==false and tr("已排除","Excluded") or item.status
            local entry={kind="build",label=title.." · "..status,text=item.detail,portraitKind=portraitKind(kind),
                role=waiting and "warn" or selection[slot] and "ok" or "gold"}
            if bound and kind and selection[slot]~=false then
                local plan=require("build_tree").project(p.search.raw,p.search.db,p.search.index,requests[slot],slot,item,bound)
                estimates.builds[slot]=plan.text
                entry.text=plan.text.."\n"..(item.detail or "")
            end
            sections[#sections+1]=entry
            -- Existing route details and the empty report use this same list.
            notices[#notices+1]=entry
        end
    end
    if not sections[1] then return notice end
    local brief=sections[1].label.." · "..sections[1].text
    local summary={screen="eligibility",title=tr("毕业制作","Monster builds"),brief=brief,sections=sections}
    if not notice then return summary end
    if notice.scouting and not notice.details then notice.details=summary end
    if not notice.scouting then notice.brief=notice.brief.."   /   "..brief end
    return notice
end

function M.preview(p,reserveKey,moleDlc)
    local modes={all=tr("全选","Select all"),manual=tr("手动选择","Custom selection"),upgrades=tr("只选有进化的配对","Select evolutions"),graduates=tr("只选新增毕业技能","Select endgame gains")}
    local s=p.scope
    local hasExclusions=s.excluded and next(s.excluded)~=nil
    if hasExclusions then modes.all=tr("重新全选","Select all") end
    local confirmation
    local routeCache,inspected={},{}
    if p.actionable and #p.rows>0 then
        local reason
        confirmation,reason=batchConfirmation(p.search,p.rows,routeCache,inspected,p.autoBackup)
        if not confirmation then return M.status(reason) end
    end
    p.planKey=p.planKey or {}
    local model={screen="preview",title=tr("配对预览","Pairs"),rows={},actions={},fitPairs=true,roomyPairs=true,planKey=p.planKey}
    local parts={}
    if p.search.reused then parts[#parts+1]=tr("已沿用上次扫描","Previous scan reused") end
    local buildsOnly=p.search.buildOnly and s.buildOnly
    if s.mode=="manual" and not buildsOnly then parts[#parts+1]=modes.manual end
    local targets=currentTargets(p.search)
    local registeredGoals=p.search.raw and p.search.raw.registered or {}
    local function routeTarget(row)
        if not registeredGoals[row.wantedTarget] then return row.wantedTarget end
        -- A shared branch may still serve another selected entry.
        for _,id in ipairs(targets) do
            if row.alsoTargets and row.alsoTargets[id] then return id end
        end
    end
    if targets[1] then
        local count=0
        for _,r in ipairs(p.rows) do if routeTarget(r) then count=count+1 end end
        parts[#parts+1]=count>0 and tr("目标路线已选 %d 对","%d selected pairs advance monster goals"):format(count) or
            tr("本批未选中目标路线配对","No monster goal steps selected in this batch")
    end
    if p.resume then parts[#parts+1]=tr("续做上次批次","Resuming last batch") end
    local points,upgrades,combos=0,0,0
    -- The first selected pair for each missing species earns the label.
    -- Rebuild from the selection after an exclusion or a change of offspring.
    local registered=priorities.known(p.search.raw,p.search.input and p.search.input.previousBirths)
    local discoveries,newCount={},0
    for _,r in ipairs(p.rows) do
        if registered and r.species and r.species~="" and not registered[r.species] and not discoveries[r.species] then
            discoveries[r.species]=r.a
            newCount=newCount+1
        end
        points=points+(r.cost or r.spend or 0)
        upgrades=upgrades+#(r.upgrades or {})
        combos=combos+#(r.combinations or {})
    end
    model.newCount=registered and newCount
    if registered and #s.base>0 then
        table.insert(parts,1,tr("已选新图鉴 %d 种","New entries selected: %d"):format(newCount))
    end
    if #s.base>0 then parts[#parts+1]=(tr("双技能合成 %d 条","Two-talent fusions: %d")):format(combos) end
    model.metrics={{label=tr("可用亲本","Eligible parents"),value=#p.search.eligible..tr(" 只","")},
        {label=tr("已选配对","Selected pairs"),value=("%d / %d"):format(#p.rows,#s.base)},
        {label=tr("计划投入","Planned SP"),value=points..tr(" 点","")},{label=tr("技能进化","Evolutions"),value=upgrades..tr(" 条","")}}
    local reserved=reserveReport(p.search,model,reserveKey,parts,targets)
    if p.search.filterCounts then model.metrics[1].report=eligibility(p.search.filterCounts,reserved,p.search) end
    if #s.base>0 then
        -- Facets narrow the displayed list only. The original selection
        -- actions and the confirm screen always describe the whole batch.
        model.facets={{id="all",label=tr("全部","All")},{id="monsterRoute",label=tr("怪物路线","Monster routes")},
            {id="material",label=tr("路线材料","Ingredient")},
            {id="newEntry",label=tr("新图鉴","New entry")},{id="evolved",label=tr("进化","Evolution")}}
        for _,row in ipairs(s.base) do
            if row.buildSlot then
                table.insert(model.facets,2,{id="builds",label=tr("毕业制作","Monster builds")})
                break
            end
        end
        model.filters={}
        for i,mode in ipairs({"all","upgrades","graduates"}) do
            model.filters[i]={id="filter_"..mode,label=modes[mode],active=s.mode==mode and not (mode=="all" and hasExclusions)}
        end
    end
    if #s.base==0 then
        parts[#parts+1]=tr("当前条件下无可用配对","No pairs meet the current settings.")
    end
    model.description=table.concat(parts,tr("　｜　","   |   "))
    local empty=#s.base==0 and not hasExclusions and not p.resume
    local notices={}
    local paused
    local estimates={goals={},builds={}}
    model.routeNotice,paused,model.scoutClaims=routeNotice(p,notices,moleDlc,targets,estimates)
    model.routeNotice=buildNotice(p,model.routeNotice,notices,estimates,moleDlc)
    model.previewNotice=paused~="" or p.resume or p.search.reused or s.mode=="upgrades" or s.mode=="graduates"
    if paused~="" then model.description=paused.."\n"..model.description end
    local function announce(warning,brief)
        model.previewNotice=true
        model.description=warning.."\n"..model.description
        -- A route banner replaces the summary on the compact toolbar.
        if model.routeNotice then model.routeNotice.brief=(brief or warning).."  ·  "..model.routeNotice.brief end
    end
    if buildsOnly then
        local hasRoute=false
        for _,row in ipairs(s.base) do
            if routeTarget(row) then hasRoute=true; break end
        end
        if #p.rows==0 then
            local note=tr("仅预览毕业制作，本批没有可勾选的毕业配对。","Build preview only. No build pairs are available this batch.")
            announce(note)
            if empty then parts[#parts]=note end
        elseif hasRoute then
            announce(tr("仅勾选毕业制作。按 F6 可同时安排图鉴路线。","Only build pairs are checked. Press F6 to include Monsterpedia routes."))
        else
            announce(tr("本批仅勾选毕业制作。","Only build pairs are checked."))
        end
    end
    if confirmation and confirmation.reserveWarning then announce(confirmation.reserveWarning,confirmation.reserveBrief) end
    if confirmation and confirmation.onlineWarning then announce(confirmation.onlineWarning) end
    -- A scan with no offers has no list to page through. Show the same
    -- snapshot as the parent report, with the per-parent reasons first.
    if empty then
        local title=table.remove(parts)
        local context=table.concat(parts,tr("　｜　","   |   "))
        if model.eligibleReserves then
            context=context.."\n"..tr("全牧场预留 %d 只，其中 %d 只通过亲本筛选。","Reserves across the roster: %d   ·   Eligible: %d"):format(model.routeReserveCount,model.eligibleReserves)
        end
        local report={{label=title,text=context,role="gold"}}
        local counts=model.metrics[1].report
        for _,item in ipairs(counts and counts.sections or {}) do
            if item.kind=="unmatched" or item.kind=="twoSkill" or item.kind=="checks" or
                (item.kind=="exclusions" and #p.search.eligible<2) then
                report[#report+1]=item
            end
        end
        for _,item in ipairs(notices) do report[#report+1]=item end
        model.emptyReport=report
    end
    for i,base in ipairs(s.base) do
        local r=s.byParent[base.a] or base
        local checked=s.byParent[base.a]~=nil
        local info=inspected[r] or inheritance(p.search,r,routeCache)
        local sections=skillSections(info,p.search.db.skills)
        local first,second=p.search.byId[r.a],p.search.byId[r.b]
        local lost,wasted,actual,cap=priorities.enhancement(first,second,r.rank)
        if actual and (lost<0 or wasted<0) then
            local note=lost<0 and tr("已有强化减少 %d","Existing enhancement lost: %d"):format(-lost)
                or tr("等级奖励溢出 %d","Unused level bonus: %d"):format(-wasted)
            table.insert(sections,1,{label=tr("强化等级","Enhancement"),role="warn",
                text=("+%d → +%d  ·  %s"):format(math.max(first.plus,second.plus),cap,note)})
        end
        local names={parentName(first,p.search.db),parentName(second,p.search.db)}
        local kinds={portraitKind(first.kind),portraitKind(second.kind)}
        for side,m in ipairs({first,second}) do
            local species=(p.search.db.species or {})[m.kind]
            sections[#sections+1]={kind="parent",label=side==1 and tr("亲本一","Parent 1") or tr("亲本二","Parent 2"),
                text=parent(m,p.search.db),portraitKind=kinds[side],grade=species and species.rank}
        end
        local grade=grades[r.rank] or "?"
        local fusion=#(r.combinations or {})>0
        local tag=fusion and tr(" · 双材料"," · Fusion") or ""
        local targetName,routeBadge,routeFor
        local seedHint
        local target=routeTarget(r)
        local finalGoal=target~=nil and ((target==r.wantedTarget and r.wantedFinal) or
            (target~=r.wantedTarget and target==r.species))
        if r.buildSlot then
            local title,slot,stage,name=buildLabel(r,p.search.db)
            routeFor,routeBadge=slot,stage
            local detail=p.search.buildReport and p.search.buildReport[r.buildSlot]
            if detail and detail.cross then
                name=detail.detail
            elseif r.buildFinal then
                local context=p.search.input and p.search.input.parentContext
                seedHint=require("build_seed_tip")(context and context.policy or p.search.policy,
                    r.buildSlot,r.species,first,second,p.search.db)
            end
            if r.buildProgress then seedHint=require("build_strategy").step(r.buildProgress) end
            table.insert(sections,1,{kind="build",label=slot.." · "..stage,text=name,role="ok",portraitKind=portraitKind(r.buildTarget)})
            tag=tag.." · "..title
        elseif target then
            targetName=label(p.search.db.species,target)
            sections[#sections+1]={kind="target",label=tr("想要的怪物","Wanted monsters"),text=targetName,role="ok",portraitKind=portraitKind(target)}
            tag=tag..(finalGoal and tr(" · 最终目标"," · Goal") or tr(" · 路线材料"," · Ingredient"))
        elseif s.materialHolds and s.materialHolds[base.a] then
            routeFor=tr("制作 #%d","Build #%d"):format(s.materialHolds[base.a])
            routeBadge=tr("已预留","Reserved")
            local title=routeBadge.." · "..routeFor
            table.insert(sections,1,{kind="routeReserve",label=title,text=tr("制作材料","Build material"),role="value"})
            tag=tag.." · "..title
        elseif (r.routeCarry or r.routeSwap) and not registeredGoals[r.routeCarry or r.routeSwap] then
            -- These cleanup pairs protect a material without advancing a goal.
            -- Both offspring card views render ordinary notes, not target badges.
            local id=r.routeCarry or r.routeSwap
            routeFor=label(p.search.db.species,id)
            routeBadge=r.routeCarry and tr("同种接替","Same species") or tr("另有预留","Spare held")
            local title=routeBadge.." · "..routeFor
            local note=r.routeCarry and tr("子代将接替同种材料。练到亲本最低等级后重新搜索。","The offspring replaces a parent of the same species. Train it to the minimum parent level, then search again.")
                or tr("已为该目标另留一只合格亲本。本对不计入路线进度。","Another eligible parent is reserved for this goal. This pair does not advance the route.")
            table.insert(sections,1,{kind="routeReserve",label=title,text=note,role="value",portraitKind=portraitKind(id)})
            tag=tag.." · "..title
        end
        if checked then
            for _,kind in ipairs(reserveKinds) do
                if r[kind] then
                    local copies,items=reserveCost(r[kind],p.search.db.skills)
                    if items then
                        table.insert(sections,1,{kind=kind,role="warn",label=reserveLabel(kind,copies),text=items})
                    end
                end
            end
            if r.buildOnlineLoss then
                local _,items=reserveCost(r.buildOnlineLoss,p.search.db.skills)
                if items then
                    table.insert(sections,1,{kind="buildOnlineLoss",role="warn",label=onlineReductionLabel(),text=items})
                end
            end
        end
        local heading=tr("%s　%s 级","%s   Rank %s"):format(r.name,grade)
        local newEntry=checked and discoveries[r.species]==r.a
        local badge=newEntry and ("["..tr("新图鉴","New entry").."] ") or ""
        model.rows[i]={id=base.a,label=("%d. %s%s [%s]%s"):format(i,badge,r.name,grade,tag),heading=heading..(actual and ("  +"..actual) or ""),
            estimate=checked and (estimates.builds[r.buildSlot] or estimates.goals[target]) or nil,
            seedHint=seedHint,
            portraitKind=portraitKind(r.species),name=r.name,grade=grade,plus=actual,cost=r.cost or r.spend or 0,
            targetName=targetName,routeBadge=routeBadge,routeFor=routeFor,
            buildSlot=r.buildSlot,buildFinal=r.buildFinal,buildTarget=r.buildTarget,
            material=target~=nil and not finalGoal,finalGoal=finalGoal,
            newEntry=newEntry,fusion=fusion,evolved=#(r.upgrades or {})>0,
            facets={monsterRoute=target~=nil,material=(target~=nil and not finalGoal) or (r.buildSlot~=nil and not r.buildFinal),
                builds=r.buildSlot~=nil,
                newEntry=newEntry,evolved=#(r.upgrades or {})>0},
            selected=checked,sections=sections,parents=names[1].." × "..names[2],parentNames=names,parentKinds=kinds,
            actions={action("toggle",checked and tr("排除","Exclude") or tr("选入","Include"))}}
    end
    model.actions[#model.actions+1]=action("goals",tr("技能预留","Talent reserves"))
    if model.emptyReport then
        model.actions[#model.actions+1]=action("search",tr("重新搜索","Search again"))
    elseif confirmation then
        model.actions[#model.actions+1]=confirmation
    end
    return model
end
local function releaseAction(id,name,target)
    local a=destructive(id,name,target.."\n\n"..tr("解除后，这些亲本可用于普通配对和其他目标。其他保护规则仍然有效。",
        "These parents can be used for paddock cleanup and other goals. All other protections still apply."))
    a.confirmTitle=tr("解除材料预留","Release materials")
    a.confirmLabel=name
    a.cancelLabel=tr("返回","Back")
    return a
end

-- A protection belongs to an individual. A material release, however,
-- belongs to one talent goal, possibly spanning several individuals.
local lockText={
    ["zh-Hans"]={"保护原因","当前没有锁定的亲本。"},
    ["zh-Hant"]={"保護原因","目前沒有鎖定的親本。"},
    en={"Reason","No parents are locked."},
    ja={"保護理由","ロック中の親はいません。"},
    ko={"보호 사유","잠긴 부모가 없습니다."},
    fr={"Motif","Aucun parent verrouillé."},
    de={"Grund","Keine Eltern gesperrt."},
    it={"Motivo","Nessun genitore bloccato."},
    es={"Motivo","No hay progenitores bloqueados."},
}
function M.materials(raw,db,locks,wantedSpecies,rules,held)
    local copy=lockText[locale.current()] or lockText.en
    local rows,byId,targets,orphaned={},{},{},{}
    rules=rules or {}
    for _,m in ipairs(raw.monsters) do byId[m.id]=m end
    for _,id in ipairs(locks.targets) do
        local names={}
        local title=label(db.skills,id)
        local group={title=title}
        for uid in pairs(locks.byTarget and locks.byTarget[id] or {}) do
            local m=byId[uid]
            if m then
                names[#names+1]=parent(m,db)
                targets[uid]=targets[uid] or {}
                table.insert(targets[uid],group)
            end
        end
        table.sort(names)
        local caption=title.."  ("..#names..")"
        local release=tr("解除材料预留","Release materials")
        group.release=releaseAction("unlock",release,caption.."\n"..table.concat(names,"\n"))
        group.release.label=release.." · "..caption
        group.release.targetId=id
        -- Preserve the ability to clear a saved target after its last
        -- witness disappeared. Never attribute that lock to a new holder.
        if #names==0 then
            orphaned[#orphaned+1]={id=byId[id] and "@talent:"..id or id,label=caption,heading=title,detailActions={group.release},
                detail=tr("当前没有可预留的实际亲本","No current parents can be reserved.")}
        end
    end
    local protected=tr("保护名单","Protected monsters")
    local favourite=tr("保护喜欢的怪物","Protect favourites")
    local team=tr("保护出战和替补","Protect party and reserves")
    local function state(value) return value~=false and tr("已开启","On") or tr("已关闭","Off") end
    local status=favourite.." · "..state(rules.protectFavorite).."     "..team.." · "..state(rules.protectTeam)
    for uid,m in pairs(byId) do
        local reasons,actions,first={},{}
        local function add(reason,brief)
            reasons[#reasons+1]=reason
            first=first or brief or reason
        end
        if m.completed then add(tr("已完成并锁定","Completed and protected"),tr("已完成","Completed")) end
        if held and held[uid] then add(tr("上次批次","Last batch")) end
        if rules.protectFavorite~=false and m.favorite then add(favourite,tr("　喜欢"," · Favourite")) end
        if rules.protectTeam~=false and (m.party or m.reserve) then
            local slot=m.party and tr("　出战"," · Active") or tr("　替补"," · Reserve")
            add(team..slot,slot)
        end
        if m.protected==true and not (m.favorite or m.party or m.reserve) then
            add(tr("其他保护或数据异常","Other protections or invalid data"),tr("已锁定","Locked"))
        end
        for _,group in ipairs(targets[uid] or {}) do
            local goal=tr("技能目标","Talent goal")
            add(goal.." · "..group.title,goal)
            actions[#actions+1]=group.release
        end
        if #reasons>0 then
            local name=parentName(m,db)
            local identity="Lv."..m.level.."  +"..m.plus.."  ·  #"..uid
            local title=name.."  Lv."..m.level.."  #"..uid
            local why=table.concat(reasons,"\n")
            local species=label(db.species or {},m.kind)
            local brief=first:gsub("^　",""):gsub("^ · ","")..(#reasons>1 and " +"..(#reasons-1) or "")
            rows[#rows+1]={id=uid,label=title.."   ·   "..reasons[1],heading=title,portraitKind=portraitKind(m.kind),
                displayLabel=name,lockIdentity=identity,
                cells={{text=m.level,role="sky"},{text="#"..uid,role="hint"},{text=brief,role="ok"}},
                keywords=species.." "..why.." "..brief,detailActions=actions,
                sections={{label=copy[1],text=why,role="ok",mark="shield"},{label=species,text=parent(m,db),mark="paw"}}}
        end
    end
    table.sort(rows,function(a,b) return a.label<b.label end)
    local count=#rows
    for _,row in ipairs(orphaned) do rows[#rows+1]=row end
    local title=tr("已锁亲本","Locked parents")
    local model={screen="locks",title=title,rows=rows,queryable=count>0,
        description=title.."  ("..count..")     "..status,
        emptyText=copy[2],
        actions={action("settings",tr("亲本筛选","Parent filters")),action("back",tr("返回预览","Back to preview"))}}
    if count>0 then
        model.columns={{label=tr("怪物","Monsters")},{label="Lv.",width=42},{label="ID",width=74},{label=copy[1],width=110}}
    end
    if not rows[1] then
        local reserveSummary=priorityView.reserveSummary(raw,db,rules.onlyTwoSkills and {} or wantedSpecies)
        local route=tr("毕业和图鉴预留","Build & dex reserves")
        local controls=require("reserve_controls")
        model.sections={
            {label=protected,text=status,role="gold"},
            {label=tr("技能预留","Talent reserves"),text=rules.quotasPaused and tr("预留已暂停。","Reserves are paused.") or reserveSummary,role="ok"},
            {label=route,text=rules.onlyTwoSkills and controls.twoTreeCaption() or controls.words()[1].." → "..route,role="gold"},
        }
    end
    table.insert(model.actions,2,action("routeReserves",tr("毕业和图鉴预留","Build & dex reserves")))
    return model
end

function M.settings(s)
    return {screen="settings",title=tr("配对规则","Pairing rules"),
        lockedParents=action("locks",tr("已锁亲本","Locked parents")),
        rulePages={{id="parents",label=tr("亲本筛选","Parent filters")},{id="priorities",label=tr("合成优先级","Synthesis priorities")}},
        prioritySwitches=require("reserve_controls").switches(s),
        priorityOrder=priorities.normalize(s.priorities),priorityOptions=priorityView.options(),generation=s.generation,
        fields={{id="minLevel",section=tr("候选亲本","Eligible parents"),label=tr("最低亲本等级","Minimum parent level"),type="number",value=s.minLevel or 10,min=10,max=100,step=10,slider=true,
                caption=tr("范围 10 至 100 级","Level 10–100"),help=tr("10 至 100 级。两只亲本都达到这个等级，才会进入配对。","Both parents must meet this minimum, from level 10 to 100.")},
            {id="maxPlus",section=tr("候选亲本","Eligible parents"),label=tr("最高强化","Max plus value"),type="number",value=math.min(s.maxPlus or 0,99),min=0,max=99,step=10,slider=true,
                caption=tr("范围 +0 至 +99","+0 to +99"),help=priorityView.plusHelp(),
                checkboxAtMax={id="allowMaxPlus",label=tr("开启 +100 合成","Allow +100 synthesis"),help=priorityView.plusCheckboxHelp(),
                    value=s.maxPlus==100 and s.protectMaxPlus==false}},
            {id="maxPointGap",section=tr("候选亲本","Eligible parents"),label=tr("最大技能点差","Max SP difference"),type="number",value=s.maxPointGap or -1,min=0,max=9999,step=10,allowUnlimited=true,
                caption=tr("已加点数与剩余点数合计","Includes spent and unspent SP"),help=tr("分别加总每只亲本已投入和剩余的技能点，再比较两只的差值。","Compares the parents' total SP, counting spent and unspent points.")},
            {id="onlyTwoSkills",section=tr("候选亲本","Eligible parents"),label=tr("只考虑两条技能树","Exactly two talent trees"),type="toggle",value=s.onlyTwoSkills==true,
                caption=require("reserve_controls").twoTreeCaption(),help=require("reserve_controls").twoTreeCaption()},
            {id="protectFavorite",section=tr("保护名单","Protected monsters"),sectionRole="green",label=tr("保护喜欢的怪物","Protect favourites"),type="toggle",value=s.protectFavorite~=false,
                help=require("favorite_review").help()},
            {id="protectTeam",section=tr("保护名单","Protected monsters"),sectionRole="green",label=tr("保护出战和替补","Protect party and reserves"),type="toggle",value=s.protectTeam~=false,
                help=tr("开启后，出战和替补栏中的怪物都受保护。","Protect all monsters in the active party and reserve slots.")}},
        actions={action("applySettings",tr("重新搜索","Search again")),action("back",tr("返回","Back"))}}
end
M.quotas=reserves.list
M.quota=reserves.editor
M.action=action
M.parentSummary=parent
return M
