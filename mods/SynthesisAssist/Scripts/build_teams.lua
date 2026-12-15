-- Published lineups checked 2026-12-14. Keys here identify catalog entries,
-- never the localized text, recipe number or actual FName sent to the game.
-- https://gamewith.jp/monsters4/594675 (daily)
-- https://game8.jp/dqm4/851704 (long battles and boss counters)
-- https://gamewith.jp/monsters4/563309 (postgame, scouting and ranked)
local tr=require("synth_locale").t
local roster=require("build_roster")
local tactics=require("team_tactics")
local accessories=require("team_accessories")
local M={}

local function mana(skill) return {skill,"MPアップ3","MPアップ4"} end
local physical={"戦鬼","攻撃力アップ4","攻撃力アップ3"}
local healer={"聖鳥エルロ","聖鳥テペル","かしこさアップ4"}
local support={"わたぼう","聖鳥エルロ","超回復SP"}
local scout={"かしこさアップ4","かしこさアップ3","かしこさアップ2"}
local fast={"凶座長グルゴーマ","聖鳥テペル","すばやさアップ4"}
-- Size is advice only. Each individual, including an L, is one build.
local presets={
    {id="daily",mode="coop",magic=true,guide="https://gamewith.jp/monsters4/594675",title=function() return tr("玛达恩特速刷","Magic Burst speed farm") end,
        {"S","ロックちょう",mana("覚醒術士")},{"S","スライムジョーカー",mana("エスパー")},
        {"S","メタルスライム",mana("インテリ")},{"S","ゴールデンスライム",mana("インテリ")}},
    {id="sustain",mode="coop",magic=true,guide="https://game8.jp/dqm4/851704",title=function() return tr("玛达恩特续航","Sustained Magic Burst") end,
        {"S","ロックちょう",{"覚醒術士","封じガード","MPアップ4"}},{"S","タイムマスター",mana("エスパー")},
        {"S","メタルスライム",mana("わたぼう")},{"S","ゴールデンスライム",mana("わたぼう")}},
    {id="kandar",mode="coop",boss="カンダタ",guide="https://game8.jp/dqm4/852340",
        {"L","がいこつけんし",{"マッドキラー","攻撃力アップ4","攻撃力アップ3"}},{"L","聖鳥エルロ",support}},
    {id="rider",mode="coop",boss="ゴッドライダー",guide="https://game8.jp/dqm4/852742",
        {"L","ウルフドラゴン",{"水の心","攻撃力アップ4","攻撃力アップ3"}},{"L","聖鳥エルロ",support}},
    {id="break",mode="pve",title=function() return tr("双大破掩护","Double L breakthrough") end,
        {"L","ダークドレアム",physical},{"L","聖鳥エルロ",healer}},
    {id="rush",mode="pve",title=function() return tr("四小速攻","Four S rush") end,
        {"S","ダークドレアム",physical},{"S","ギュメイ将軍",physical},
        {"S","キラーマシン2",physical},{"S","聖鳥エルロ",healer}},
    {id="debuff",mode="pve",title=function() return tr("全体削攻","Attack debuffs") end,
        {"L","ケイローン",physical},{"L","聖鳥エルロ",healer}},
    {id="scout",mode="pve",title=function() return tr("野外驯服","Field scouting") end,
        {"S","ゴールデンスライム",scout},{"S","ゴールデンスライム",scout},
        {"S","ゴールデンスライム",scout},{"S","ゴールデンスライム",scout}},
    {id="fast",mode="pvp",title=function() return tr("四小速控","Fast disruption") end,
        {"S","ダークドレアム",fast},{"S","ギュメイ将軍",fast},{"S","キラーマシン2",fast},
        {"S","ビッグハット",{"じこぎせい","ウルトラガードSP","爆風ガードSP"}}},
    {id="cover",mode="pvp",title=function() return tr("双掩护","Double cover") end,
        {"L","ダークドレアム",{"戦鬼","攻撃力アップ4","すばやさアップ4"}},
        {"S","わたぼう",{"守護神","ウルトラガードSP","爆風ガードSP"}},
        {"S","ワルぼう",{"てっぺき","神獣カシャル","爆風ガードSP"}}},
    {id="counter",mode="pvp",title=function() return tr("残血反击","Last stand") end,
        {"L","スカルドン",physical},{"S","魔犬レオパルド",{"天舞","凶座長グルゴーマ","すばやさアップ4"}},
        {"S","ゴールデンスライム",{"守護神","凶座長グルゴーマ","HPアップ4"}}},
}

-- Keep the original order within each mode. Both Apply and the guide action
-- look up the immutable preset ID, never a filtered row index or user text.
local teams,byId={},{}
local sources={presets,require("team_mages"),(require("team_alternatives"))}
for _,mode in ipairs({"coop","pve","pvp"}) do
    for _,source in ipairs(sources) do
        for _,team in ipairs(source) do
            if team.mode==mode then
                if source==presets then
                    team.guide=team.guide or "https://gamewith.jp/monsters4/563309"
                    team.tip=tactics[team.id]
                end
                teams[#teams+1]=team
                byId["team-"..team.id]=team
            end
        end
    end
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
    for i,member in ipairs(team) do
        local kind=species[member[2]]
        if not kind then return end
        local skills={}
        for j,key in ipairs(member[3]) do
            if not talents[key] then return end
            skills[j]=talents[key]
        end
        result[i]={species=kind,skills=skills}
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

-- Portrait ownership uses species and talents alone. Among identical copies
-- show fully enhanced ones first so each check still stands for one monster.
local function enhancementOrder(db,monsters,maxPlus)
    if not maxPlus then return end
    local caps=require("synthesis_priorities")
    local grade=require("species_route_graph").grade
    local complete={}
    for _,m in ipairs(monsters or {}) do
        local species=db.species[m.kind]
        local cap=species and caps.cap(grade(species.rank))
        if m.id and cap and m.plus and m.plus>=cap then complete[m.id]=true end
    end
    return complete,function(m) return complete[m.id] and 0 or 1 end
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
    local matches={}
    local complete,preferComplete=enhancementOrder(db,monsters,state.buildMaxPlus)
    local species=lookup(db,"species",roster.playable)
    local talents=lookup(db,"skills",roster.talent)
    local modes={coop=tr("共斗","Co-op"),pve="PvE",pvp="PvP"}
    local heading=tr("推荐队伍","Recommended teams")
    local apply=tr("套用队伍","Apply team")
    local hint=tr("套用后可逐只编辑。体型需在游戏中自行调整。","You can edit each build after applying. Set sizes in the game.")
        .."\n"..tr("饰品按队员职责推荐，需自行装备，不影响毕业。","Accessories are suggested by role. Equip them manually. They do not affect completion.")
    local mages=tr("法师","Mages")
    local previous
    for _,team in ipairs(teams) do
        local items=resolve(team,species,talents)
        local boss=team.boss and db.species[species[team.boss]]
        local title=team.title and team.title() or (boss and boss.name)
        if items and title then
            local mode=modes[team.mode]
            local id="team-"..team.id
            -- Each lineup is independent, but four identical recommendations
            -- in one lineup require four different individuals.
            local owned=roster.match(items,monsters or {},preferComplete)
            local ready={}
            local preview,portraits,sizes,names,members={},{},{},{},{}
            for slot,item in ipairs(items) do
                local size=team[slot][1]
                local skills,links={},{}
                for j,skill in ipairs(item.skills) do
                    skills[j]=db.skills[skill].name or skill
                    links[j]={skill=skill,name=skills[j],text=skills[j]}
                end
                members[slot]=db.species[item.species].name or item.species
                local name=size.."  "..members[slot]
                local missing=require("build_availability").missing(inventory,db,item.species)
                if missing then name=name.." · "..missing.status end
                local uid=owned[slot]
                if uid and (not complete or complete[uid]) then
                    ready[slot]=uid
                    name=name.." · "..tr("已完成","Completed")
                elseif uid then name=name.." · "..tr("待强化","Needs boost") end
                preview[slot]={label=name,portraitKind=item.species,text=table.concat(skills,"  /  "),
                    accessory=accessories.get(team.id,slot),
                    teamTalents=links,size=size,reason=require("team_roles").reason(id,slot)}
                portraits[slot],sizes[slot],names[slot]=item.species,size,name
            end
            if builds and replace then require("monster_profile").match(matches,builds,items,preview,title) end
            local mainTalent=items[1].skills[1]
            local tip=team.tip(members,db.skills[mainTalent].name or mainTalent,title)
            local keys={mode,title,tip,team.magic and mages or ""}
            for _,member in ipairs(preview) do
                keys[#keys+1]=member.label.." "..member.text.." "..(member.reason or "")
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
                team=portraits,teamOwned=owned,teamReady=ready,cells={{text=table.concat(sizes,"  "),role="accent"}},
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
        model.memberHint=tr("拖推荐头像到槽位直接替换，点击可先确认。拖方案可移动或互换，松在槽外取消。对勾表示已有同种同技能，饰品不限。",
            "Drop portraits to replace, click to review. Drag builds to move or swap. Drop outside to cancel. Checks match species and talents, any gear.")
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
