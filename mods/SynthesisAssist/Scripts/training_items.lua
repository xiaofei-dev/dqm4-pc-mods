-- A click is bound to the individual shown, never to a species or a slot
-- number. The inventory and native identity are checked again at use time.
local text=require("training_text")
local peak=require("build_peak")
local roster=require("roster")
local builds=require("build_roster")
local M={}
local personalities={"普通","頑張り屋","情熱家","勇敢","負けず嫌い","積極的","冷静",
    "命知らず","猪突猛進","楽天家","人情家","気まぐれ","高飛車"}
local function label(key)
    local l,words=text.words(),require("build_peak_text")()
    if key=="S" or key=="L" then return l.seed:format(key.." "..words[21]),"size" end
    for _,k in ipairs(personalities) do
        if key==k then return l.book:format(require("completed_compare").nature(key)),"nature" end
    end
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

-- Only an automatic graduation record can authorize an automatic item.
-- Manual locks, selected comparison slides and projected children are inert.
local function verified(store,m,db)
    local r=store.records[m.id]
    if not (m.completed and m.favorite and r and r.build and r.build.focus and store:verified(m)) then return end
    local b=builds.copy({r.build},db)
    if not b or builds.match(b,{m})[1]~=m.id then return end
    local policy={builds=b,buildMaxPlus=true}
    builds.setCaps(policy,db)
    local c=peak.check(policy,1,m)
    if c and c.met then return r.build end
end

-- Reopening the panel takes another snapshot. Rebuild the shopping reminder
-- from current stock without triggering any training or changing comparisons.
function M.hint(raw,m,b)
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
    if bag.postgame~=true then return l.later end
end

function M.train(raw,store,db,settings,log,only,read)
    if not (raw and raw.pairSession and settings and settings.monsterConsent and store and store.records) then return raw end
    -- The ledger is rebound on every snapshot. Never combine a previous
    -- training queue with a different roster, even if the IDs are the same.
    if store.raw~=raw then return nil,"stale" end
    local changed=false
    if settings.buildAutoPoints~=false then
        local ok,n=require("completed_points").apply(raw,store,db,log,only,settings.builds)
        if not ok then return nil,n end
        changed=n>0
    end
    local l=text.words()
    local notes={}
    for _,before in ipairs(raw.monsters) do
        if (not only or only==before.id) and before.completed and before.favorite
            and not require("build_rework").slot(settings.builds,before) then
            local m=store.live[before.id]
            local b=m and verified(store,m,db)
            local note={}
            if b then
                -- Another member's use may have refreshed the whole roster.
                -- Do not carry the old queue across a replacement of this UID.
                if before~=m and not sameMember(before,m) then return nil,"stale" end
                local list={}
                if m.size~=b.size and settings.buildAutoSize~=false then list[#list+1]=b.size end
                local name=peak.targetNature(b.focus)
                if m.personality~=name and settings.buildAutoNature~=false then list[#list+1]=name end
                local missing,waiting={},false
                for _,key in ipairs(list) do
                    local bag,err=roster.items(raw,m)
                    if not bag then note[#note+1]=text.message(err); break end
                    if count(bag,key)==0 then missing[#missing+1]=label(key)
                    elseif bag.postgame~=true then waiting=true
                    elseif key==b.size and inTeam(m) then note[#note+1]=l.unsafe
                    else
                        local ok,code=roster.useItem(raw,m,key)
                        if not ok then
                            if code=="uncertain" or code=="stale" then return nil,code end
                            note[#note+1]=label(key).." · "..text.message(code)
                        else
                            -- Size and nature are part of the live pair identity.
                            -- Never reuse the old proof for the second item.
                            local after=read()
                            if not after or after.pairSession~=raw.pairSession or after.saveKey~=raw.saveKey
                                or not store:bind(after) then return nil,"stale" end
                            raw,m=after,store.live[m.id]
                            if not m or verified(store,m,db)~=b or (key~=m.size and key~=m.personality) then
                                return nil,"uncertain"
                            end
                            changed=true
                            if log then log("verified graduation item: "..key) end
                        end
                    end
                end
                if #missing>0 then note[#note+1]=l.sold.." · "..table.concat(missing," / ").."\n"..l.buy end
                if waiting then note[#note+1]=l.later end
                if #note>0 then notes[m.id]=table.concat(note,"\n") end
            end
        end
    end
    for _,m in ipairs(raw.monsters) do m.trainingNotice=notes[m.id] end
    return raw,changed
end
return M
