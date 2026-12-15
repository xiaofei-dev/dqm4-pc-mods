-- Display only. The species reference never supplies stats to the planner.
local locale=require("synth_locale")
local tr=locale.t
local M={}

local function sameBuild(a,b)
    if not a or a.species~=b.species or #a.skills~=#b.skills then return false end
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
            if sameBuild(builds[n],b) then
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

local function traits(group)
    local lines={}
    for _,t in ipairs(group) do lines[#lines+1]="Lv."..t.level.."  "..t.name end
    return table.concat(lines,"\n")
end

function M.species(sections,db,id)
    local species=db.species[id]
    local info=species and require("monster_traits").get(species.catalogId or id)
    if not info then return end
    local labels=require("talent_unlocks").labels[locale.current()]
    if info.stats and labels then
        local stats={}
        for i,key in ipairs({"hp","mp","atk","def","agi","wis"}) do
            stats[i]={label=labels[key],value=info.stats[i],rank=info.ranks[i],total=info.total}
        end
        sections[#sections+1]={label=tr("基础能力上限","Base stat caps").." · "..info.statsSource,stats=stats}
    end
    sections[#sections+1]={label=tr("固有特性","Innate traits").." · S / L",text=traits(info.S)}
    sections[#sections+1]={label=tr("L 体型追加特性","Additional L traits"),text=traits(info.L)}
end

function M.build(sections,db,item,match)
    if match and not match.ambiguous and match.reason then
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
