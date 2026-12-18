-- A click is bound to the individual shown, never to a species or a slot
-- number. The inventory and native identity are checked again at use time.
local text=require("training_text")
local peak=require("build_peak")
local roster=require("roster")
local authority=require("training_authority")
local rework=require("build_rework")
local trace=require("decision_log")
local M={}
local personalities={"普通","頑張り屋","情熱家","勇敢","負けず嫌い","積極的","冷静",
    "命知らず","猪突猛進","楽天家","人情家","気まぐれ","高飛車"}
local function isNature(key)
    for _,k in ipairs(personalities) do if key==k then return true end end
end
local function label(key)
    local l,words=text.words(),require("build_peak_text")()
    if key=="S" or key=="L" then return l.seed:format(key.." "..words[21]),"size" end
    if isNature(key) then return l.book:format(require("completed_compare").nature(key)),"nature" end
    local n=tonumber(key:match("(%d)$"))
    local s=(n and n<=2 and l.fruit or l.seed):format(n and words[1][n] or l.sp)
    return key:match("^super") and l.large:format(s) or s,"seeds",n
end
local function count(bag,key)
    local n=bag and bag[key]
    return math.type(n)=="integer" and n>=0 and n or 0
end
local function inTeam(m) return m.party or m.reserve end

-- Streamed floors can have a map controller in PL_wm* and the active
-- player in L_Field. Resolve the actual viewport pawn in that case. The
-- caller separately proves controller, world and save continuity.
function M.field(helpers,language,pc)
    if not language.inField then return end
    if language.inField(helpers,pc) then return "field" end
    if not helpers.GetGameViewportClient then return end
    local ok,viewport=pcall(helpers.GetGameViewportClient)
    if ok and viewport and viewport:IsValid() and language.inField(helpers,viewport) then return "viewport" end
end

function M.model(m,db,bag,ctx,focus,notice,used)
    local l,words=text.words(),require("build_peak_text")()
    local entry=db.species[m.kind]
    local name=entry and entry.name or m.kind
    local title=name.."   ·   #"..m.id
    if m.nickname and m.nickname~="" and m.nickname~=name then title=title.."   ·   "..m.nickname end
    local current=words[21].." "..(m.size or "–").."    ·    "..words[20].." "..require("completed_compare").nature(m.personality)
    local rows={}
    local growth=m.baseStats and require("build_growth").project(m,db)
    ctx.keys=ctx.keys or {}
    local function add(key)
        local n=count(bag,key)
        if n==0 and not ctx.keys[key] then return end
        ctx.keys[key]=true -- keep a depleted row in place until the sheet closes
        local item,group,stat=label(key)
        local conflict=group=="size" and inTeam(m)
        local same=m.size==key or m.personality==key
        local caption=n==0 and l.sold or same and l.none or conflict and l.unsafe or l.note
        local parts={{label=item.."   × "..n,text=caption}}
        local message=notice and key==focus and notice or ctx.blocked
        if message then
            table.insert(parts,1,{label=l.open,text=message,role=used and "ok" or "warn"})
        end
        if group=="seeds" then
            local value=stat and m.baseStats and m.baseStats[stat] or not stat and m.unspent
            local cap=stat and growth and growth.rows and growth.rows[stat] and growth.rows[stat].cap
            if value then
                local amount=tostring(cap and math.min(value,cap) or value)..(cap and " / "..cap or "")
                parts[#parts+1]={label=l.diff,text=(stat and words[1][stat] or "SP").."   "..amount}
                if cap and value>=cap then
                    parts[message and 2 or 1].text=l.none
                    same=true
                end
            end
        elseif m.completed then parts[#parts+1]={label=group=="size" and l.size or l.nature,text=l.manual} end
        rows[#rows+1]={id=key,label=item.."    × "..n,heading=title,comparison=current,
            facets={[group]=true},sections=parts,
            detailActions={{id="itemUse",label=l.use.." · "..item,disabled=ctx.blocked~=nil or n==0 or same or conflict}}}
    end
    add("S"); add("L")
    for _,key in ipairs(personalities) do add(key) end
    for i=1,6 do add("seed"..i); add("super"..i) end
    add("skill"); add("superSkill")
    return {screen="trainingItems",key="trainingItems:"..m.id,title=l.open.." · "..title,selectedId=focus,
        itemOrigin=ctx.slot and "builds" or "completed",itemTarget=ctx.slot or m.id,
        queryable=true,searchHint=l.open,emptyText=notice or ctx.blocked or (title.."\n"..l.empty.."\n"..l.buy),
        rows=rows,facets={{id="all",label=l.all},{id="size",label=words[21]},
            {id="nature",label=words[8]},{id="seeds",label=text.seeds()}},
        actions={{id="itemBack",label=l.back}}}
end

function M.member(raw,id)
    for _,m in ipairs(raw and raw.monsters or {}) do if m.id==id then return m end end
end

local function sameMember(a,m)
    local fingerprint=require("batch").fingerprint
    if not (a and m and a.pairIdentity and a.pairIdentity==m.pairIdentity and a.completed==m.completed
        and a.completionToken==m.completionToken and fingerprint(a)==fingerprint(m)) then return end
    for i=1,6 do
        if (a.baseStats or {})[i]~=(m.baseStats or {})[i] then return end
    end
    return m
end

function M.same(before,raw,id)
    if not (before and raw and before.pairSession and before.pairSession==raw.pairSession and before.saveKey==raw.saveKey) then return end
    return sameMember(M.member(before,id),M.member(raw,id))
end

function M.use(ctx,raw,key)
    if ctx.blocked then return nil,"readOnly" end
    local m=M.same(ctx.before,raw,ctx.id)
    if not (m and ctx.keys[key] and count(ctx.bag,key)>0) then return nil,"stale" end
    if key==m.size or key==m.personality then return nil,"noeffect" end
    if (key=="S" or key=="L") and inTeam(m) then return nil,"unsafe" end
    local bag,reason=roster.items(raw,m)
    if not bag then return nil,reason or "unavailable" end
    if count(bag,key)~=ctx.bag[key] then return nil,"stockChanged" end
    local before={id=m.id,kind=m.kind,size=m.size,personality=m.personality,unspent=m.unspent,
        generation=m.pairIdentity,completionToken=m.completionToken,
        baseStats=m.baseStats and {table.unpack(m.baseStats)}}
    local ok,code=roster.useItem(raw,m,key)
    return ok,code,before
end

-- Only report an effect seen on the same individual after the native call.
-- A second inventory read also has to account for exactly one item.
function M.receipt(before,after,key,stock,remaining)
    if before.id~=after.id or before.kind~=after.kind or not stock or stock<1 or remaining~=stock-1 then return end
    local _,group,stat=label(key)
    -- A size seed or a book changes the native trait proof. Stat and SP
    -- items leave it intact. The archive token survives all three changes.
    if before.generation and (before.completionToken~=after.completionToken
        or group=="seeds" and before.generation~=after.pairIdentity) then return end
    local l,words=text.words(),require("build_peak_text")()
    local name,old,new
    if group=="size" then
        name,old,new=words[21],before.size,after.size
        if not old or old==new or new~=key then return end
    elseif group=="nature" then
        if not before.personality or before.personality==key or after.personality~=key then return end
        local nature=require("completed_compare").nature
        name,old,new=words[20],nature(before.personality),nature(after.personality)
    else
        name=stat and words[1][stat] or "SP"
        if stat then
            old=before.baseStats and before.baseStats[stat]
            new=after.baseStats and after.baseStats[stat]
        else old,new=before.unspent,after.unspent end
        if not old or not new or new<=old then return end
    end
    return l.done.." · "..name.." "..old.." → "..new.." · "..l.bag.." "..remaining
end

local sameTarget=require("build_recipe").same

-- The reminder is read-only. It cannot grant item use on a later scan.
-- Expire it when this build changes or the individual leaves the roster.
local waiting={}
local function plannedNature(plan)
    return plan.stepNature or peak.targetNature(plan.focus)
end
local function remember(raw,m,slot,goal,plan)
    if m.size==plan.size and m.personality==plannedNature(plan) then
        waiting[m.id]=nil
        return
    end
    local live={}
    for _,v in ipairs(raw.monsters) do live[v.id]=true end
    for id,r in pairs(waiting) do
        if not live[id] or r.save~=raw.saveKey then waiting[id]=nil end
    end
    waiting[m.id]={save=raw.saveKey,slot=slot,goal=goal,plan=plan,kind=m.kind,plus=m.plus,token=m.completionToken,
        father=m.parents and m.parents[1],mother=m.parents and m.parents[2]}
end

-- At most one native refusal per slot. Planning and the live inventory
-- use distinct snapshots. Carry a code, never a target, purchase or retry.
local denials={}
local function goalProof(b)
    -- The planner receives a copy of the goal without the settings generation.
    return table.concat({b.species or "",b.focus or 0,b.secondary or 0,b.size or "",
        tostring(b.fresh or ""),tostring(b.rework or ""),table.concat(b.skills or {},"\0")},"\0")
end
local function denial(raw,m,task,p)
    local d=denials[task.seedSlot]
    if not d or not raw or not raw.pairSession or not m or not p then return end
    local goal=p.builds and p.builds[task.seedSlot]
    if raw.pairSession~=d.session or raw.saveKey~=d.save or m.id~=d.uid or m.kind~=d.kind
        or m.pairIdentity~=d.pair or m.buildIdentity~=d.build or m.level~=d.level
        or m.party~=d.party or m.reserve~=d.reserve or m.favorite~=d.favorite or m.completed
        or task.seedSize~=d.size or task.seedNature~=d.nature
        or (p.generation and p.generation~=d.generation)
        or p.blockedParents and p.blockedParents[m.id] or p.buildLocks and p.buildLocks[m.id]
        or not goal or goalProof(goal)~=d.goal then
        denials[task.seedSlot]=nil
        return
    end
    if m.size~=d.key and m.personality~=d.key then return label(d.key).." · "..text.message(d.code) end
end

local function advice(raw,m,size,nature,task,settings)
    local keys={}
    if not m or m.size~=size then keys[#keys+1]=size end
    if not m or m.personality~=nature then keys[#keys+1]=nature end
    if not keys[1] then return end
    local names,missing,l={},{},text.words()
    local bag,err
    if raw and (raw.itemRoster or raw.nativeRoster) and m and roster.items then bag,err=roster.items(raw,m) end
    for _,key in ipairs(keys) do
        names[#names+1]=label(key)
        if bag and count(bag,key)==0 then missing[#missing+1]=label(key) end
    end
    local action=l.open.." · "..table.concat(names," / ")
    if task and not bag then
        return action..require("synth_locale").keys(" · F6"),action.."\n"..text.message(err or "unavailable")
    end
    if missing[1] then
        local need=l.sold.." · "..table.concat(missing," / ")
        local brief=l.restock.." · "..table.concat(missing," / ")
        -- The missing item may have to be applied first to avoid losing
        -- inherited stats. Show only the shopping step until it is back.
        if task and task.seedSlot and m and denials[task.seedSlot] and denials[task.seedSlot].uid==m.id then
            denials[task.seedSlot]=nil
        end
        return brief,need.."\n"..l.buy
    end
    if m and inTeam(m) and m.size~=size then return label(size).." · "..l.unsafe,action.."\n"..l.unsafe end
    if task and settings and (m.size~=size and settings.buildAutoSize==false
        or m.personality~=nature and settings.buildAutoNature==false) then
        return action,action.."\n"..l.disabled
    end
    if task then
        local why=denial(raw,m,task,settings)
        if why then return why,why end
        local hint=settings and settings.fieldItemHint
        if hint and m and (m.size==size or hint.size) and (m.personality==nature or hint.nature) then
            action=require("synth_locale").keys("F6 · ")..action
        end
    end
    return action,action
end

function M.advice(raw,m,p)
    local r=m and waiting[m.id]
    if not r or not raw or not p or not p.builds or r.save~=raw.saveKey then return end
    local goal=p.builds[r.slot]
    if not goal then return end
    if r.plan.stepNature and (p.buildSeedMode~="best" or not p.buildMaxPlus)
        or m.completionToken~=r.token or (m.completed and not r.token) or m.kind~=r.kind or m.plus~=r.plus or not sameTarget(r.goal,goal)
        or not m.parents or r.father~=m.parents[1] or r.mother~=m.parents[2] then
        waiting[m.id]=nil
        return
    end
    local brief,detail=advice(raw,m,r.plan.size,plannedNature(r.plan))
    if not brief then waiting[m.id]=nil end
    return brief,detail,r.slot
end

-- Field tasks outlive a single F6 snapshot. Recompute this hint from the
-- real traits. A missing inventory proof must never turn into a level task.
local function parentTraits(task)
    return task and (task.seedSize=="S" or task.seedSize=="L") and isNature(task.seedNature)
end
function M.parentAdvice(raw,m,task,settings)
    if not parentTraits(task) then return text.words().check,text.words().check end
    if m and (m.id~=task.uid or m.kind~=task.kind) then m=nil end
    return advice(raw,m,task.seedSize,task.seedNature,task,settings)
end

local function material(raw,m,settings,authorize,job)
    if not (authorize and settings.builds and settings.buildsEnabled~=false and not settings.onlyTwoSkills) then return end
    local batch=require("batch")
    local goal,slot,step=batch.materialGoal(job,raw,m)
    if not (goal and sameTarget(goal,settings.builds[slot]) and job.expected[m.id]==batch.fingerprint(m)
        and job.identities[m.id]==m.pairIdentity) then return end
    if step then
        if settings.buildSeedMode~="best" or not settings.buildMaxPlus then return end
        return {size=step.size,stepNature=step.nature},slot,goal
    end
    return require("rework_inventory").material(goal,m,job.policy.buildFamilies),slot,goal
end

-- An active token means another cross is still possible. Only adopt()
-- can release it, after checking the live child's traits and seed budget.
-- Require a matching handoff receipt for in-batch rebuild adjustments.
local function eligible(raw,store,m,db,settings,authorize,job,log)
    local saved,_,skip=authority.target(raw,store,m,db,settings.builds)
    if not saved then
        if log and skip then log("graduation items skipped: "..skip) end
        return
    end
    local row=job and job.rows and job.index and job.rows[job.index-1]
    if not (row and row.reworkToken) then return saved end
    local slot=row.buildSlot
    local goal=settings.builds and settings.builds[slot]
    if not (rework.finished(goal,row,m) and sameTarget(goal,saved)
        and job.lastBornId==m.id
        and m.level==1 and m.pairIdentity and m.buildIdentity and not (m.party and m.reserve)
        and settings.buildMaxPlus and settings.buildsEnabled~=false and not settings.onlyTwoSkills
        and (raw.nativeRoster or raw.itemRoster) and authorize
        and m.archivedBuild==saved and store.records[m.id].blood and store.records[m.id].blood~="") then return end
    return saved,slot
end

-- Reopening the panel takes another snapshot. Rebuild the shopping reminder
-- from current stock without triggering any training or changing comparisons.
function M.hint(raw,m,b)
    if b and b.rework then return end
    if m.trainingNotice then return m.trainingNotice end
    if not (m.completed and b and b.focus and roster.items and (raw.itemRoster or raw.nativeRoster)) then return end
    local nature=peak.targetNature(b.focus)
    if m.size==b.size and m.personality==nature then return end
    local bag=roster.items(raw,m)
    if not bag then return end
    local l=text.words()
    local missing={}
    if m.size~=b.size and count(bag,b.size)==0 then missing[#missing+1]=label(b.size) end
    if m.personality~=nature and count(bag,nature)==0 then missing[#missing+1]=label(nature) end
    if #missing>0 then return l.sold.." · "..table.concat(missing," / ").."\n"..l.buy end
    if m.size~=b.size and inTeam(m) then return l.unsafe end
end

local heldText={
    ["zh-Hans"]="已为后续配对预留",["zh-Hant"]="已為後續配對預留",
    en="Reserved for a later pair",ja="次の配合用に確保",ko="이후 배합용으로 보관",
    de="Für ein späteres Paar reserviert",fr="Réservé pour un autre couple",
    es="Reservado para otra pareja",it="Riservato per un’altra coppia",
}
-- The same trait order and debit rules apply to a new birth and to a
-- recruited parent. Only the owner of the task can authorise a mutation.
local function adjust(raw,store,m,b,db,settings,log,read,held,permit,verified,stage,slot)
    local l,list,note=text.words(),{},{}
    local id,kind=m.id,m.kind
    local function report(key,result,reason,stock,...)
        trace.emit("item","stage",stage,"slot",slot,"uid",id,"kind",kind,"item",key,
            "result",result,"reason",reason,"stock",stock,...)
    end
    if m.size~=b.size then
        if settings.buildAutoSize~=false then list[#list+1]=b.size
        else
            report(b.size,"skip","size_disabled")
            note[#note+1]=l.size.." · "..l.disabled
        end
    end
    local name=plannedNature(b)
    if m.personality~=name then
        if settings.buildAutoNature~=false then list[#list+1]=name
        else
            report(name,"skip","nature_disabled")
            note[#note+1]=l.nature.." · "..l.disabled
        end
    end
    if slot and m.size==b.size and m.personality==name then
        report(nil,"skip","already_matches",nil,"size",b.size,"nature",name)
    end
    local first=require("build_growth").itemOrder(m,db,b.size,name)
    if first and list[2]==first then list[1],list[2]=list[2],list[1] end
    local missing,spent,refused={},false,nil
    for _,key in ipairs(list) do
        local bag,err=roster.items(raw,m)
        if not bag then
            report(key,"skip","inventory_unavailable",nil,"code",err)
            note[#note+1]=text.message(err)
            break
        end
        local stock=count(bag,key)
        if stock==0 then
            report(key,"skip","out_of_stock",stock)
            missing[#missing+1]=label(key)
        elseif first and first~=key and m.personality~=name and m.size~=b.size then
            -- Report both missing items, but never spend the other one
            -- first if that would discard inherited stats.
            report(key,"skip","required_first",stock,"first",first)
            break
        elseif held and stock<=(held[key] or 0) then
            report(key,"skip","reserved",stock,"held",held[key])
            local msg=heldText[require("synth_locale").current()] or heldText.en
            note[#note+1]=label(key).." · "..msg
        elseif key==b.size and inTeam(m) then
            report(key,"skip","in_team",stock)
            note[#note+1]=l.unsafe
        else
            if permit then
                local ok,why=permit(raw,m,key)
                if not ok then
                    report(key,"skip",why or "not_authorized",stock,"prior_use",spent)
                    if spent then return nil,"stale" end
                    break
                end
            end
            local size,nature,token=m.size,m.personality,m.completionToken
            local ok,code=roster.useItem(raw,m,key)
            if not ok then
                report(key,code=="uncertain" and "unconfirmed" or "rejected",code or "unknown",stock)
                if code=="uncertain" or code=="stale" then return nil,code end
                note[#note+1]=label(key).." · "..text.message(code)
                if code~="empty" and not refused then refused={key=key,code=code} end
            else
                -- A size seed or book invalidates the live pair proof.
                -- Never reuse a previous identity for the next item.
                local after=read()
                if not after or after.pairSession~=raw.pairSession or after.saveKey~=raw.saveKey
                    or not store:bind(after) then
                    report(key,"unconfirmed","roster_stale",stock)
                    return nil,"stale"
                end
                raw,m=after,store.live[m.id]
                if not m or (key~=m.size and key~=m.personality) or not verified(raw,m) then
                    report(key,"unconfirmed",not m and "missing_parent" or "traits_or_identity",stock)
                    return nil,"uncertain"
                end
                local remaining
                if permit then
                    if not m.pairIdentity or not m.buildIdentity or token~=m.completionToken
                        or (key==b.size and nature~=m.personality)
                        or (key~=b.size and size~=m.size) then
                        report(key,"unconfirmed","identity_or_other_trait",stock)
                        return nil,"uncertain"
                    end
                    remaining=roster.items(raw,m)
                    if not remaining or remaining[key]~=stock-1 then
                        report(key,"unconfirmed","inventory_mismatch",stock,"remaining",remaining and remaining[key])
                        return nil,"uncertain"
                    end
                end
                report(key,"used","verified",stock,"remaining",remaining and remaining[key],
                    "before",key==b.size and size or nature)
                spent=true
                if log then log("verified graduation item: "..key) end
            end
        end
    end
    if #missing>0 then note[#note+1]=l.sold.." · "..table.concat(missing," / ").."\n"..l.buy end
    return raw,spent,#note>0 and table.concat(note,"\n") or nil,refused
end

-- Compare accessory values rather than the address of a newly parsed E row.
local function parentProof(m)
    local gear=m.accessory
    if type(gear)=="table" then
        local traits=gear.traits and table.concat(gear.traits,",") or "-"
        local key=table.concat({gear.id,gear.plus,traits},"/")
        m=setmetatable({accessory=key},{__index=m})
    end
    return require("batch").materialProof(m)
end

local function present(s) return type(s)=="string" and s~="" end
local function parentEligible(raw,store,m,task,settings)
    if not m then return false,"missing_parent" end
    if not (m==store.live[task.uid] and m.id==task.uid and m.kind==task.kind
        and present(m.pairIdentity) and present(m.buildIdentity)) then return false,"identity_changed" end
    if m.completed or m.completionUnverified or m.completionToken or store.records[m.id] then
        return false,"completed_or_unverified"
    end
    if not (m.level and m.level>=1 and m.level<task.threshold
        and m.baseStats and #m.baseStats==6 and (m.size=="S" or m.size=="L") and isNature(m.personality)
        and (raw.nativeRoster==true or raw.itemRoster==true) and not (m.party and m.reserve)) then
        return false,"invalid_training_state"
    end
    if m.favorite and settings.protectFavorite~=false then return false,"favorite_protected" end
    if inTeam(m) and settings.protectTeam~=false then return false,"team_protected" end
    if not require("parent_policy").flags(m,settings) then return false,"parent_protected" end
    return true
end

-- Only a current route's individual training step can authorise work on
-- an unarchived parent. Advice, species counts and a shopping task cannot.
function M.prepareParent(raw,store,db,settings,log,task,read,authorize)
    local function skip(why)
        trace.emit("item","stage","parent","slot",task and task.seedSlot,"uid",task and task.uid,
            "kind",task and task.kind,"result","skip","reason",why)
        return raw,false
    end
    if task and task.seedSlot then denials[task.seedSlot]=nil end
    if not (raw and present(raw.pairSession) and store and store.live and store.records and read and authorize
        and settings and settings.monsterConsent and settings.buildsEnabled~=false and not settings.onlyTwoSkills
        and settings.buildMaxPlus and (settings.buildSeedMode=="best" or settings.buildSeedMode=="strict")
        and parentTraits(task) and present(task.uid) and present(task.kind)
        and task.mode=="training" and task.threshold==100 and task.seedRoute==true
        and math.type(task.seedSlot)=="integer" and task.seedSlot>=1 and task.seedSlot<=4
        and settings.builds and settings.builds[task.seedSlot]) then return skip("invalid_task_or_settings") end
    if store.raw~=raw then skip("roster_stale");return nil,"stale" end
    local m=store.live[task.uid]
    local allowed,reason=parentEligible(raw,store,m,task,settings)
    if not allowed then return skip(reason) end
    local plan={size=task.seedSize,stepNature=task.seedNature}
    if m.size==plan.size and m.personality==plan.stepNature then return skip("already_matches") end
    local proof=parentProof(m)
    local function verified(now,live)
        return parentEligible(now,store,live,task,settings) and parentProof(live)==proof
    end
    local function permit(now,live,key)
        if task.seedSize~=plan.size or task.seedNature~=plan.stepNature then return false,"task_changed" end
        return authorize(now,task,live,key)
    end
    local after,changed,notice,refused=adjust(raw,store,m,plan,db,settings,log,read,nil,permit,verified,"parent",task.seedSlot)
    if after and refused then
        local live,goal=store.live[m.id],settings.builds[task.seedSlot]
        denials[task.seedSlot]={key=refused.key,code=refused.code,session=after.pairSession,save=after.saveKey,
            uid=m.id,kind=m.kind,level=m.level,pair=live.pairIdentity,build=live.buildIdentity,
            party=m.party,reserve=m.reserve,favorite=m.favorite,size=task.seedSize,nature=task.seedNature,
            generation=settings.generation,goal=goalProof(goal)}
    end
    return after,changed,notice,refused~=nil
end

function M.train(raw,store,db,settings,log,only,read,authorize,job)
    local row=only and job and job.rows and job.index and job.rows[job.index-1]
    local function skipped(why)
        if only then trace.emit("item","stage","birth","slot",row and row.buildSlot,
            "uid",only,"kind",row and row.species,"result","skip","reason",why) end
    end
    if not (raw and raw.pairSession and settings and settings.monsterConsent and store and store.records) then
        skipped(settings and not settings.monsterConsent and "builds_disabled" or "no_live_roster")
        return raw
    end
    -- The ledger is rebound on every snapshot. Never combine a previous
    -- training queue with a different roster, even if the IDs are the same.
    if store.raw~=raw then skipped("roster_stale");return nil,"stale" end
    local changed=false
    if settings.buildAutoPoints~=false then
        local ok,n=require("completed_points").apply(raw,store,db,log,only,settings.builds)
        if not ok then skipped("points_failed");return nil,n end
        changed=n>0
    end
    local held=only and require("rework_inventory").pending(job)
    local notes={}
    for _,before in ipairs(authority.candidates(raw,only)) do
        if before.completed and before.favorite or only and job and not before.completed then
            local m=store.live[before.id]
            local b,slot,source
            if m and m.completed then b,slot=eligible(raw,store,m,db,settings,authorize,job,log)
            elseif m then b,slot,source=material(raw,m,settings,authorize,job) end
            if b then
                -- Another member's use may have refreshed the whole roster.
                -- Do not carry the old queue across a replacement of this UID.
                if before~=m and not sameMember(before,m) then skipped("identity_changed");return nil,"stale" end
                local batch=source and require("batch")
                local stable=source and batch.materialProof(m)
                local function permit(now,live) return authorize(now,slot,live) end
                local function verified(now,live)
                    if slot and live.level~=1 then return false end
                    if source then
                        return batch.materialGoal(job,now,live)==source and batch.materialProof(live)==stable
                    end
                    return eligible(now,store,live,db,settings,authorize,job)==b
                end
                local after,spent,notice=adjust(raw,store,m,b,db,settings,log,read,held,slot and permit,verified,
                    source and "material" or "graduate",slot or row and row.buildSlot)
                if not after then return nil,spent end
                raw,m,changed=after,store.live[m.id],changed or spent
                local current=row and row.buildSlot and settings.builds and settings.builds[row.buildSlot]
                if source then remember(raw,m,slot,source,b)
                elseif current and m.completed and job.lastBornId==m.id and sameTarget(b,current) then
                    remember(raw,m,row.buildSlot,current,b)
                end
                if notice then
                    notes[m.id]=notice
                    if log and only then log("graduation items: "..notice:gsub("\n"," ")) end
                end
            else skipped(not m and "missing_child" or m.completed and "unverified_graduate" or "unverified_material") end
        else skipped("not_eligible") end
    end
    for _,m in ipairs(raw.monsters) do m.trainingNotice=notes[m.id] end
    return raw,changed
end
return M
