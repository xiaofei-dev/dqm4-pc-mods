-- Display only. The species reference never supplies stats to the planner.
local locale=require("synth_locale")
local tr=locale.t
local M={}

local function sameBuild(a,b)
    if not a or a.species~=b.species or #a.skills~=#b.skills then return false end
    if a.secondary and (a.secondary~=b.secondary or a.focus~=b.focus or a.size~=b.size) then return false end
    local found={}
    for _,id in ipairs(a.skills) do found[id]=true end
    for _,id in ipairs(b.skills) do if not found[id] then return false end end
    return true
end

-- Saved slots contain no template ID. Match actual talents regardless of order.
-- A single matching slot cannot identify size when several presets share
-- the same build. Only show a role with unambiguous supporting teammates.
function M.match(matches,builds,items,preview,title)
    local score=0
    for i,b in ipairs(items) do
        if sameBuild(builds[i],b) then score=score+1 end
    end
    -- An exact two-L lineup can also share two builds with a four-S one.
    local exact=score==#items
    for i=#items+1,4 do if builds[i] then exact=false end end
    if exact then score=score+1 end
    for n=1,4 do
        for i,b in ipairs(items) do
            -- Identical twins may carry different gear. A complete lineup
            -- identifies their slots even when the saved builds are equal.
            if (not exact or i==n) and sameBuild(builds[n],b) then
                local weight=score-(sameBuild(builds[i],b) and 1 or 0)
                local old=matches[n]
                if not old or weight>old.weight then
                    matches[n]={weight=weight,title=title,size=preview[i].size,reason=preview[i].reason,
                        accessory=preview[i].accessory}
                elseif weight==old.weight and (old.size~=preview[i].size or old.reason~=preview[i].reason or old.title~=title) then
                    old.ambiguous=true
                end
            end
        end
    end
end

local function traits(group,code)
    local lines={}
    local effects=require("monster_effects")
    for _,t in ipairs(group) do
        t.effect=effects.get(t.id,code)
        lines[#lines+1]="Lv."..t.level.."  "..t.name
    end
    return table.concat(lines,"\n")
end

function M.species(sections,db,id)
    local species=db.species[id]
    local info=species and require("monster_traits").get(species.catalogId or id)
    local code=locale.current()
    local copy=require("monster_effects").copy(code)
    if not info then
        sections[#sections+1]={label=copy.title,text=copy.unavailable,role="hint"}
        return
    end
    local labels=require("talent_unlocks").labels[code]
    if info.stats and labels then
        local stats={}
        for i,key in ipairs({"hp","mp","atk","def","agi","wis"}) do
            stats[i]={label=labels[key],value=info.stats[i],rank=info.ranks[i],total=info.total,peak=info.peaks[i]}
        end
        sections[#sections+1]={label=tr("基础能力上限","Base stat caps").." · "..info.statsSource,stats=stats,
            sum={label=copy.total,value=info.sum,rank=info.sumRank,total=info.total,peak=info.peaks[7]},
            caption=copy.caption}
    end
    sections[#sections+1]={label=tr("固有特性","Innate traits").." · S / L",text=traits(info.S,code),traits=info.S}
    sections[#sections+1]={label=tr("L 体型追加特性","Additional L traits"),text=traits(info.L,code),traits=info.L}
end

-- Keep the handbook local to the visible list or recipe. Do not reveal
-- unselected species through a hidden tab or mutate the caller's filters.
function M.report(model,selected,visible)
    local db=model.monsterCatalog
    if not db or not selected then return end
    local rows,seen={},{}
    local function add(id,card,n)
        local species=db.species[id]
        if species and (not seen[id] or n) and #rows<8 then
            seen[id]=true
            local sections={}
            M.species(sections,db,id)
            if card then
                if card.growth then table.insert(sections,1,card.growth) end
                sections[#sections+1]={label=require("build_peak").hint(),text=card.goal,mark="target"}
                if card.warning then sections[#sections+1]={label=require("build_peak_text")()[6],text=card.warning,role="warn"} end
            end
            local name=species.name or id
            rows[#rows+1]={id=n and ("slot-"..n) or id,portraitKind=id,
                label=n and ("#"..n.."  "..name) or name,sections=sections,actions={}}
        end
    end
    local function parents(node)
        if not node then return end
        add(node.kind)
        parents(node.first)
        parents(node.second)
    end
    -- Four identical species may be four distinct trained individuals.
    -- Keep each numbered member and its own measured stats in that case.
    local function slotRow(row)
        return model.key=="builds" and row.card and type(row.id)=="number" and row.id or nil
    end
    add(selected.portraitKind or (model.buildHeader and model.buildHeader.portraitKind),selected.card,slotRow(selected))
    for n,id in ipairs(selected.team or {}) do
        local section=selected.sections and selected.sections[n+1]
        add(id,section and section.card,section and section.card and n or nil)
    end
    parents(selected.routePicture)
    if not selected.team and visible then
        for _,row in ipairs(model.rows or {}) do
            if visible[row.id] and row.id~=selected.id then add(row.portraitKind,row.card,slotRow(row)) end
        end
    end
    if #rows==0 then return end
    return {screen="guide",monsterSheet=true,title=require("monster_effects").copy(locale.current()).title,
        rows=rows,pageSize=8,columns={{label=tr("怪物","Monster")}},
        actions={{id="back",label=tr("返回","Back")}}}
end

function M.build(sections,db,item,match)
    if match and not match.ambiguous and match.reason and (not item.size or item.size==match.size) then
        sections[#sections+1]={label=tr("入队理由","Why this monster").." · "..match.title.." · "..match.size,
            role="ok",text=match.reason,accessory=match.accessory}
    end
    M.species(sections,db,item.species)
    -- Use the same checked unlocks as the full talent view. Never imply
    -- that equipping a tree automatically grants every move.
    for _,id in ipairs(item.skills) do
        local tree=require("talent_details").get(db,id)
        if tree then
            local moves,totals,order={},{},{}
            for _,r in ipairs(tree.rows) do
                if r.kind=="stat" then
                    if not totals[r.stat] then order[#order+1]=r.stat end
                    totals[r.stat]=r.description
                else
                    moves[#moves+1]=r.sp.." SP  "..r.name
                end
            end
            for _,key in ipairs(order) do moves[#moves+1]=totals[key] end
            if #moves>0 then
                sections[#sections+1]={label=tr("可学特技与加成","Learnable moves and bonuses").." · "..tree.name,
                    text=table.concat(moves,"\n"),mark="book"}
            end
        end
    end
end
return M
