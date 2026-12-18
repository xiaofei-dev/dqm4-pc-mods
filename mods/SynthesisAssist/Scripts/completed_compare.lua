-- Read-only comparisons for a protected individual. Changing the reference
-- here must never edit a slot, change a favourite or schedule another birth.
local locale=require("synth_locale")
local tr=locale.t
local peak=require("build_peak")
local secondary=require("build_secondary")
local labels=require("build_peak_text")
local growth=require("build_growth")
local progress=require("build_progress")
local catalog=require("catalog")
local teams=require("team_catalog")
local tactics=require("team_tactics")
local M={}

-- The six optimal personalities are already translated in build_peak_text.
local other={"普通","積極的","命知らず","楽天家","人情家","気まぐれ","高飛車"}
local words={
    ["zh-Hans"]={"归档方案","当前 → 目标","缺少","普通","积极","不怕死","乐天派","重感情","心血来潮","傲慢"},
    ["zh-Hant"]={"封存方案","目前 → 目標","缺少","普通","積極","不怕死","樂天派","重感情","心血來潮","傲慢"},
    en={"Saved build","Current → Target","Missing","Ordinary","Proactive","Fearless","Optimistic","Kind","Fickle","Haughty"},
    ja={"保存した育成案","現在 → 目標","不足","普通","積極的","命知らず","楽天家","人情家","気まぐれ","高飛車"},
    ko={"저장한 구성","현재 → 목표","부족","보통","적극적","겁 없음","낙천가","인정 많음","변덕쟁이","거만함"},
    fr={"Configuration enregistrée","Actuel → Objectif","Manque","Ordinaire","Dynamique","Intrépide","Optimiste","Sensible","Lunatique","Hautain"},
    de={"Gespeicherter Plan","Aktuell → Ziel","Fehlt","Normal","Aktiv","Furchtlos","Optimistisch","Herzlich","Launisch","Hochmütig"},
    it={"Piano salvato","Attuale → Obiettivo","Manca","Normale","Intraprendente","Impavido","Ottimista","Sensibile","Volubile","Altezzoso"},
    es={"Plan guardado","Actual → Objetivo","Falta","Normal","Proactivo","Intrépido","Optimista","Amable","Voluble","Altivo"},
}
local function nature(key,l,w)
    for i=1,6 do if peak.targetNature(i)==key then return l[2][i] end end
    for i,k in ipairs(other) do if k==key then return w[i+3] end end
    return l[11]
end
function M.nature(key)
    return nature(key,labels(),words[locale.current()] or words.en)
end
function M.archiveTitle(b)
    local w=words[locale.current()] or words.en
    local l=labels()
    local parts={w[1],l[1][b.focus],l[2][b.focus],b.size}
    if b.secondary then parts[#parts+1]=secondary.words()[1].." "..l[1][b.secondary] end
    return table.concat(parts," · ")
end
local function title(team)
    local original=tactics[team.id]
    local name=team.title and team.title[locale.current()] or original and original.title and original.title()
    if not name and team.boss then
        local lang=locale.current()
        local names=require("local_names_world")[lang] or (lang=="en" and require("local_names_en") or require("local_names"))
        name=names.species[team.boss]
    end
    local mode=team.mode=="coop" and tr("共斗","Co-op") or team.mode=="pvp" and "PvP" or "PvE"
    return mode.." · "..(name or team.boss or team.id)
end

local function skillId(s)
    if type(s)=="table" then return s.id end
    return s
end
local function key(db,id) return catalog.skillKey(db,id) or id end
local function name(db,id)
    local row=db.skills and db.skills[id]
    local _,translated=catalog.skillKey(db,id)
    return row and row.name or translated or id
end

-- Only resolve the talents on this individual. A missing talent still
-- belongs in the comparison, even in the limited catalogue outside the lab.
local function held(m,db)
    local ids={}
    for _,s in ipairs(m.skills or {}) do
        local id=skillId(s)
        if id then ids[key(db,id)]=id end
    end
    return ids
end

function M.options(m,db,builds,saved)
    local out,seen,variants={},{},{}
    if not (m and m.kind and db) then return out end
    local map=peak.families(db)
    local species=peak.catalogKey(m.kind,map)
    local have=held(m,db)
    local g=growth.project(m,db)
    local function add(spec,team,slot,archive)
        if not (spec and spec.skills and #spec.skills>0 and peak.catalogKey(spec.species,map)==species) then return end
        local focus,size=peak.default(spec,db)
        local b={species=m.kind,focus=focus,size=size,secondary=spec.secondary,skills={}}
        local matched,keys=0,{}
        for i,id in ipairs(spec.skills) do
            local k=key(db,id)
            keys[i]=k
            b.skills[i]=have[k] or id
            if have[k] then matched=matched+1 end
        end
        table.sort(keys)
        -- Identical slots (e.g. four scouts) are one choice. Keep the team
        -- label and accessory when a saved plan duplicates a recommendation.
        -- Preserve all previously saved no-secondary comparison IDs. A
        -- distinct secondary must remain selectable even on the same UID.
        local signature=focus..size..(b.secondary and "+"..b.secondary or "").."/"..table.concat(keys,"/")
        if team then
            -- Two teams can share the same talents but use different gear
            -- or tactics. Only collapse interchangeable copies on one team.
            local role=type(spec.role)=="table" and (spec.role.en or slot) or spec.role
            local key=table.concat({team.id,signature,role or "",spec.crown or "",
                table.concat(spec.traits or {},",")},"|")
            if variants[key] then return end
            variants[key]=true
        elseif seen[signature] then
            if archive then seen[signature].saved=true end
            return
        end
        local label=team and title(team) or archive and (words[locale.current()] or words.en)[1]
            or tr("制作槽位","Build slot").." #"..slot
        local id=team and ("team-"..team.id.."/"..slot) or "build-"..signature
        local r=g.rows[focus]
        -- One more matching talent outweighs all tie-breakers combined.
        -- Normalise by the attainable lineage for this species and role.
        local score=matched*100+(matched==#keys and 32 or 0)
            +(r.score and math.min(1,r.score/r.goal)*24 or 0)
            +(r.score and r.score>=r.goal and 16 or 0)
            +(m.personality==peak.targetNature(focus) and 8 or 0)
            +(size==m.size and 4 or 0)
            +(r.now and r.cap and r.cap>0 and r.now/r.cap*3 or 0)
        -- Reward an achievable second target without letting it outrank
        -- matching talents or a maxed primary. A pre-update archive with
        -- no secondary remains a separate, manually selectable reference.
        local side=secondary.describe(b,map,m)
        if side and side.target then
            score=score+1+(side.met and 8 or 0)+math.min(1,(side.score or 0)/side.target)*2
        end
        local option={id=id,label=label,build=b,team=team and team.id,slot=slot,
            score=score,matched=matched,saved=archive,order=#out+1}
        seen[signature]=seen[signature] or option
        out[#out+1]=option
    end
    for _,team in ipairs(teams) do
        for i,member in ipairs(team.members) do add(member,team,i) end
    end
    add(saved,nil,nil,true)
    for i=1,4 do add(builds and builds[i],nil,i) end
    table.sort(out,function(a,b)
        if a.score~=b.score then return a.score>b.score end
        if a.saved~=b.saved then return a.saved==true end
        return a.order<b.order
    end)
    return out
end

-- Keep a stable explicit opt-out distinct from automatic mode (nil).
-- A missing saved preset is not permission to pin another team's build.
function M.reference(m,db,builds,record,custom)
    local options=M.options(m,db,builds,record and record.build)
    local selected=record and record.choice
    options[#options+1]={id="custom",label=custom,custom=true}
    if selected then
        for i,o in ipairs(options) do if o.id==selected then return options,i,true end end
    elseif (options[1].matched or 0)>0 then
        return options,1,false
    end
    return options,#options,selected~=nil
end

function M.status(m,option,db)
    if not (option and option.build) then return end
    local accessory=option.team and require("team_accessories").get(option.team,option.slot)
    return require("team_status").individual(m,option.build,db,accessory)
end

function M.detail(m,option,db,status,rebuilding)
    if not (m and m.kind and db) then return {} end
    local b=option and option.build
    if b and b.species~=m.kind then b=nil end
    local l,w=labels(),words[locale.current()] or words.en
    local section
    local parts={}
    local function add(label,text) parts[#parts+1]={label=label,text=text} end
    local actual={}
    for _,s in ipairs(m.skills or {}) do
        local id=skillId(s)
        if id then actual[#actual+1]=name(db,id) end
    end
    if b then
        local policy={builds={b}}
        require("build_roster").setCaps(policy,db)
        local c=peak.check(policy,1,m)
        local i=b.focus
        local cap=peak.limit(peak.catalogKey(m.kind,peak.families(db)),i,b.size,c.cap,c.goal,peak.targetNature(i))
        local have,missing,desired=held(m,db),{},{}
        for j,id in ipairs(b.skills) do
            desired[j]=name(db,id)
            if not have[key(db,id)] then missing[#missing+1]=desired[j] end
        end
        local ready=not rebuilding and #missing==0 and c.met and not m.completionUnverified
        -- A mismatched reference cannot send a protected monster back to
        -- the planner. Keep the raw report and omit donor training prompts.
        section=growth.section(m,db,ready and b or nil,nil,rebuilding)
        local g=section.growth
        local summary={
            l[1][i].." · "..l[6].."  "..(c.score or "–").." / "..c.goal.."  ·  "..l[12].."  +"..(m.plus or "–").." / +"..(c.cap or "–"),
            l[20].."  "..nature(m.personality,l,w).." → "..l[2][i].."  ·  "..l[21].."  "..(m.size or "–").." → "..b.size,
            l[1][i].." · "..l[5].."  "..(g.rows[i].cap or "–").." → "..(cap or "–"),
        }
        if b.secondary then
            local side=secondary.describe(b,policy.buildFamilies,m)
            if side then
                table.insert(summary,2,side.line)
                if not side.met then
                    section.role="warn"
                    if m.completed then summary[#summary+1]=secondary.words()[6] end
                end
            end
        end
        if ready then
            local note,full=progress.training(g)
            summary[#summary+1]=full and progress.copy()[2] or progress.copy()[1]
            if not full and note and note~="" then summary[#summary+1]=note end
        elseif not c.known then summary[#summary+1]=l[11] end
        if status then summary[#summary+1]=require("team_equipment").describe(status) end
        add(w[2],table.concat(summary,"\n"))
        local talents={tr("持有","Owned").." · "..(#actual>0 and table.concat(actual," / ") or "–"),
            tr("目标技能","Target talents").." · "..table.concat(desired," / ")}
        if #missing>0 then talents[#talents+1]=w[3].." · "..table.concat(missing," / ") end
        add(tr("技能","Talents").."  "..(#desired-#missing).."/"..#desired,table.concat(talents,"\n"))
        if not ready then add(l[4],peak.lineageGoal(b,db)) end
        if b.secondary then section.caption=secondary.tableHint().."\n"..(section.caption or "") end
    else
        section=growth.section(m,db,nil,nil,rebuilding)
        add(l[20].." · "..l[21].." · "..l[12],nature(m.personality,l,w).." · "..(m.size or "–").." · +"..(m.plus or "–"))
        add(tr("技能","Talents"),#actual>0 and table.concat(actual," / ") or "–")
    end
    parts[#parts+1]=section
    if b and option.team then
        local role=require("team_roles").reason("team-"..option.team,option.slot)
        if role then add(option.label,role) end
        local accessory=require("team_accessories").get(option.team,option.slot)
        if accessory then
            add(accessory.title,table.concat({accessory.bonus,accessory.traits,accessory.note},"\n"))
        end
    end
    return parts
end
return M
