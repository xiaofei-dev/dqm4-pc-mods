local locale=require("synth_locale")
local tr=locale.t
local roster=require("build_roster")
local tactics=require("team_tactics")
local accessories=require("team_accessories")
local M={}

local teams,byId=require("team_catalog"),{}
for _,team in ipairs(teams) do byId["team-"..team.id]=team end

local function tactic(team,members,talent,title)
    if not team.tip then return tactics[team.id].tip(members,talent,title) end
    local lang=locale.current()
    return (team.tip[lang]:gsub("{(%w+)}",function(key)
        return members[tonumber(key)] or require("talent_unlocks").labels[lang][key][1]
    end))
end

-- Old slots did not record the template or size. Match the complete set
-- using catalog keys, never a translated label or a single role talent.
function M.infer(b,db)
    if not (b and db and db.skills and db.species and db.species[b.species] and b.skills) then return end
    local species=db.species[b.species].catalogId or b.species
    local have={}
    for _,id in ipairs(b.skills) do
        local skill=db.skills[id]
        -- Field tracking has a species-only catalogue. Keep raw talent
        -- IDs (including full-width numerals) consistent with F6.
        have[skill and skill.catalogId or require("catalog").skillKey(db,id) or id]=true
    end
    for _,team in ipairs(teams) do
        for _,member in ipairs(team.members) do
            if species==member.species and #member.skills==#b.skills then
                local match=true
                for _,id in ipairs(member.skills) do
                    if not have[id] then match=false; break end
                end
                if match then return member.focus,member.size end
            end
        end
    end
end

-- Old slots did not record their template. Only copy a recommendation
-- when size, primary and the complete talent set identify one secondary.
-- Do not infer a target on new custom slots that explicitly chose None.
function M.legacySecondary(b)
    local catalog=require("catalog")
    local key=require("build_peak").catalogKey(catalog.legacyKey(b.species,true))
    local own={}
    for _,id in ipairs(b.skills) do own[catalog.legacyKey(id)]=true end
    local pick
    for _,team in ipairs(teams) do
        for _,m in ipairs(team.members) do
            if m.species==key and b.focus==m.focus and b.size==m.size and #m.skills==#b.skills then
                local same=true
                for _,skill in ipairs(m.skills) do if not own[skill] then same=false; break end end
                if same then
                    if pick and pick~=m.secondary then return end
                    pick=m.secondary
                end
            end
        end
    end
    return pick
end

-- Match playable, unambiguous live rows only. A form may have a completely
-- different native key, e.g. グルゴーマ２ for 凶座長グルゴーマ.
local function lookup(db,group,valid)
    local map={}
    for id,row in pairs(db[group]) do
        if valid(db,id) then
            local key=row.catalogId or id
            if map[key]==nil or id==key then map[key]=id
            elseif map[key]~=key then map[key]=false end
        end
    end
    return map
end
local function resolve(team,species,talents)
    local result={}
    for i,member in ipairs(team.members) do
        local kind=species[member.species]
        if not kind then return end
        local skills={}
        for j,key in ipairs(member.skills) do
            if not talents[key] then return end
            skills[j]=talents[key]
        end
        result[i]={species=kind,skills=skills,focus=member.focus,secondary=member.secondary,size=member.size}
    end
    return result
end
function M.apply(id,db)
    local team=byId[id]
    if team then
        local items=resolve(team,lookup(db,"species",roster.playable),lookup(db,"skills",roster.talent))
        return roster.copy(items,db)
    end
end

-- A single-member drop resolves the immutable team again on commit. Never
-- copy a filtered row number, a display name or an arbitrary widget payload.
function M.member(state,id,builds,db)
    if type(id)~="table" or math.type(id.slot)~="integer" or id.slot<1 or id.slot>4
        or math.type(id.member)~="integer" then return end
    local items=M.apply(id.team,db)
    local current=items and items[id.member]
    if not current then return end
    local nextBuilds=roster.copy(builds)
    if not nextBuilds then return end
    nextBuilds[id.slot]=current
    state.slot,state.browseTeam,state.notice=id.slot,nil,nil
    return "save",nextBuilds
end

function M.browse(state,action,id)
    local team=byId[id]
    if not team then return end
    local hadNotice=state.notice
    state.notice=nil
    if action=="buildTeamGuide" then
        if not require("team_guide").open(team.guide) then
            state.notice=tr("无法打开浏览器，请手动访问","Could not open the browser. Visit this address manually.").."\n"..team.guide
        elseif not hadNotice then
            -- A successful launch changes no UI state. Keep the current
            -- list, detail scroll and controller focus intact.
            return
        end
    elseif action=="buildTeamFavorite" then
        local saved=require("team_favorites").toggle(state.favoritesPath,id)
        if saved then state.favorites=saved
        else state.notice=tr("未能保存队伍收藏。","Could not save team favorites.") end
    else return end
    state.slot,state.browseTeam=nil,id
    return "refresh"
end

function M.append(model,db,replace,state,builds,inventory,monsters)
    state=state or {}
    local peak=require("build_peak")
    local matches={}
    local byId={}
    for _,m in ipairs(monsters or {}) do if m.id then byId[m.id]=m end end
    local rework=require("build_rework")
    local scanned=next(byId)~=nil or (inventory and inventory.registered)~=nil
    local species=lookup(db,"species",roster.playable)
    local talents=lookup(db,"skills",roster.talent)
    local modes={coop=tr("共斗","Co-op"),pve="PvE",pvp="PvP"}
    local heading=tr("推荐队伍","Recommended teams")
    local apply=tr("套用队伍","Apply team")
    local hint=require("training_text").words().sizeHelp
        .."\n"..tr("饰品按队员职责推荐，需自行装备，不影响毕业。","Accessories are suggested by role. Equip them manually. They do not affect completion.")
    local mages=tr("法师","Mages")
    local previous
    for _,team in ipairs(teams) do
        local items=resolve(team,species,talents)
        local boss=team.boss and db.species[species[team.boss]]
        local original=tactics[team.id]
        local title=team.title and team.title[locale.current()]
            or (original and original.title and original.title()) or (boss and boss.name)
        if items and title then
            local mode=modes[team.mode]
            local id="team-"..team.id
            -- Each lineup is independent, but four identical recommendations
            -- in one lineup require four different individuals.
            local policy={builds=items,buildMaxPlus=state.buildMaxPlus}
            roster.setCaps(policy,db)
            local gear,owned,ready={},{},{}
            for i=1,#items do gear[i]=accessories.get(team.id,i) end
            local badges=require("team_status").match(policy,byId,gear,scanned)
            local preview,portraits,sizes,names,members={},{},{},{},{}
            for slot,item in ipairs(items) do
                local size=item.size
                local skills,links={},{}
                for j,skill in ipairs(item.skills) do
                    skills[j]=db.skills[skill].name or skill
                    links[j]={skill=skill,name=skills[j],text=skills[j]}
                end
                members[slot]=db.species[item.species].name or item.species
                local name=size.."  "..members[slot]
                local missing=require("build_availability").missing(inventory,db,item.species)
                if missing then name=name.." · "..missing.status end
                local badge=badges[slot]
                local uid=badge.uid
                local rebuilding=rework.slot(builds,byId[uid])
                if rebuilding and badge.kind=="full" then badge.kind="training" end
                local nextStep
                if badge.kind=="training" or badge.kind=="full" then
                    owned[slot]=uid
                    local short,_,c=peak.describe(policy,slot,byId[uid])
                    if not rebuilding and c.met and not badge.secondaryPending and not byId[uid].completionUnverified then ready[slot]=uid end
                    local progress=require("build_progress").copy()
                    name=name.." · "..(rebuilding and rework.label() or badge.secondaryPending and require("build_secondary").words()[5]
                        or badge.kind=="full" and progress[2] or ready[slot] and progress[1] or short)
                    local labels=require("build_peak_text")()
                    local status={"+"..(byId[uid].plus or "?").."/"..(c.cap or "?")}
                    -- The portrait and overview already show both scores beside
                    -- the stat names. Keep their follow-up text about training.
                    if not item.secondary then table.insert(status,1,labels[6].." "..(c.score or "?").."/"..c.goal) end
                    if rebuilding then status[#status+1]=rework.label() end
                    if ready[slot] and not c.nature then status[#status+1]=peak.book(item.focus) end
                    if ready[slot] and not c.size then status[#status+1]=labels[9].." → "..item.size end
                    nextStep=table.concat(status," · ")
                elseif badge.kind=="owned" then
                    local needed={}
                    for _,pos in ipairs(badge.missingTalents) do needed[#needed+1]=skills[pos] end
                    nextStep=tr("还需要技能 %s","Talents needed: %s"):format(table.concat(needed," / "))
                end
                preview[slot]={label=name,portraitKind=item.species,spec=item,text=table.concat(skills,"  /  "),
                    accessory=gear[slot],teamStatus=badge,
                    card=require("build_card").make(item,db,byId[uid],nil,rebuilding),matchText=nextStep,
                    buildSources={{label=peak.hint(),text=peak.detail(item,db)}},
                    teamTalents=links,size=size,reason=require("team_roles").reason(id,slot)}
                portraits[slot],sizes[slot],names[slot]=item.species,size,name
                local card=preview[slot].card
                if ready[slot] and card and card.growth then
                    local step,full=require("build_progress").training(card.growth.growth)
                    if full then step=require("build_progress").copy()[2] end
                    if step and step~="" and not nextStep:find(step,1,true) then
                        preview[slot].matchText=nextStep.." · "..step
                    end
                end
            end
            if builds and replace then require("monster_profile").match(matches,builds,items,preview,title) end
            local mainTalent=items[1].skills[1]
            local tip=tactic(team,members,db.skills[mainTalent].name or mainTalent,title)
            local keys={mode,title,tip,team.magic and mages or ""}
            for _,member in ipairs(preview) do
                keys[#keys+1]=member.label.." "..member.text.." "..(member.reason or "").." "..member.buildSources[1].text
                local gear=member.accessory
                if gear then keys[#keys+1]=gear.title.." "..gear.traits end
            end
            local favorite=state.favorites and state.favorites[id] or false
            local source=team.guide:find("gamewith.jp",1,true) and "GameWith"
                or (team.guide:find("game8.jp",1,true) and "Game8" or "ggene")
            keys[#keys+1]=source
            local note=team.adapted and tr("参考日文攻略补配，部分成员或技能由助手搭配。","Adapted from a Japanese guide. Some members or talents were chosen by the mod.").."\n" or ""
            if state.browseTeam==id and state.notice then tip=state.notice.."\n"..tip end
            local how=tr("队伍用法","How to play")
            if team.adapted then how=how.." · "..tr("攻略改编","Adapted") end
            table.insert(preview,1,{label=how,text=tip,mark="target"})
            preview[#preview+1]={label=source,text=note..hint,guideUrl=team.guide,mark="book"}
            local action={id="buildApplyTeam",label=apply}
            if replace then
                action.destructive,action.confirmLabel=true,apply
                action.confirmTitle=tr("替换全部制作槽位？","Replace all build slots?")
                action.confirmText=mode.." · "..title.."\n"..table.concat(names,"\n").."\n\n"..
                    tr("将替换原有方案并清空多余槽位。不会立即合成。","This replaces existing builds and clears unused slots. Synthesis will not start.")
                action.cancelLabel=tr("取消","Cancel")
            end
            local row={id=id,label=title,heading=mode.." · "..title,sections=preview,
                keywords=table.concat(keys," "),teamGroup=heading.."  ·  "..mode,
                facets={[team.mode]=true,magic=team.magic or false,stars=favorite},
                team=portraits,teamCandidates=owned,teamReady=ready,teamStatus=badges,
                cells={{text=table.concat(sizes,"  "),sizes=sizes,role="accent"}},
                detailActions={action,
                    {id="buildTeamFavorite",label=favorite and tr("取消收藏","Unstar") or tr("收藏队伍","Star team")},
                    {id="buildTeamGuide",label=tr("日文攻略","JP guide").." · "..source}}}
            if mode~=previous then
                row.groupTitle=row.teamGroup
                previous=mode
            end
            model.rows[#model.rows+1]=row
        end
    end
    if builds and replace then
        for n=1,4 do
            if builds[n] then require("monster_profile").build(model.rows[n].sections,db,builds[n],matches[n]) end
        end
    end
    model.pageSize=#model.rows
    if #model.rows>4 then
        model.teamBrowser=true
        model.memberHint=require("build_browser").words()[7]
        model.searchHint=tr("搜索队伍、怪物、技能、饰品或打法","Search teams, monsters, talents, gear or tactics")
        model.facets={{id="all",label=tr("全部","All")},{id="coop",label=modes.coop},
            {id="pve",label="PvE"},{id="pvp",label="PvP"},{id="magic",label=mages},
            {id="stars",label=tr("收藏","Favorites")}}
        model.emptyFavorites=tr("暂无收藏。选中队伍后点「收藏队伍」。","No favorites yet. Select a team and choose Star team.")
    end
    if #model.rows<4+#teams then
        model.teamWarning=tr("当前数据缺少所需怪物或技能。","A required monster or talent is missing from the catalog.")
    end
end
return M
