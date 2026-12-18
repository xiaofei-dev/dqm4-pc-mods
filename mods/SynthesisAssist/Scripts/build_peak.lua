-- Stat potential is independent of trained points, equipment and the stat
-- colour. See https://hyperwiki.jp/dqm4/status/ for the order of operations.
local labels=require("build_peak_text")
local graph=require("species_route_graph")
local ranks=require("synthesis_priorities")
local M={}
local keys={"slime","dragon","nature","beast","material","demon","undead","unknown"}
local sets={{1,2,7,8},{2,4,6,7},{2,5,6,8},{3,4,5,6},{1,3,4,7},{1,3,5,8}}
local types,base={},{}
for i,k in ipairs(keys) do types[k]=i end
for _,s in pairs(require("species_recipes").species) do base[s[1]]=types[s[2]] end
local aliases=require("monster_traits_data").aliases
local cache=setmetatable({},{__mode="k"})
local catalogIds=setmetatable({},{__mode="k"})
function M.catalogKey(id,map)
    local ids=catalogIds[map]
    local key=ids and ids[id] or id
    return base[key] and key or aliases[key] or key
end
function M.goalScore(b,map)
    return require("build_limits").score(b,map) or 10
end
function M.families(db)
    if not db or not db.species then return base end
    if cache[db] then return cache[db] end
    local map=setmetatable({},{__index=base})
    local ids={}
    for id,row in pairs(db.species) do
        local key=row.catalogId or id
        ids[id]=key
        map[id]=base[key] or base[aliases[key]]
    end
    catalogIds[map]=ids
    cache[db]=map
    return map
end

local nature={"頑張り屋","情熱家","勇敢","負けず嫌い","猪突猛進","冷静"}
function M.targetNature(focus) return nature[focus] end
local bonuses={
    ["普通"]={0,0,0,0,0,0},["頑張り屋"]={2,-1,0,0,-1,0},
    ["情熱家"]={0,2,-1,-1,0,0},["勇敢"]={-1,0,2,0,0,-1},
    ["負けず嫌い"]={0,0,-1,2,0,-1},["積極的"]={-1,1,-1,0,1,0},
    ["冷静"]={-1,0,0,0,-1,2},["命知らず"]={0,0,1,-1,1,-1},
    ["猪突猛進"]={0,-1,0,-1,2,0},["楽天家"]={1,-1,1,0,-1,0},
    ["人情家"]={0,-1,-1,1,0,1},["気まぐれ"]={1,0,0,1,-1,-1},
    ["高飛車"]={-1,1,0,-1,0,1},
}
local boosts={"HPアップ","MPアップ","攻撃力アップ","守備力アップ","すばやさアップ","かしこさアップ"}
function M.default(b,db)
    if b.focus then return b.focus,b.size end
    if db and db.species and db.skills then
        local focus,size=require("build_teams").infer(b,db)
        if focus then return focus,size end
    end
    for _,skill in ipairs(b.skills or {}) do
        local t=db and db.skills and db.skills[skill]
        local key=t and t.catalogId or require("catalog").skillKey(db,skill) or skill
        for i,s in ipairs(boosts) do if key:sub(1,#s)==s then return i,"S" end end
    end
    local row=db and db.species and db.species[b.species]
    local data=require("monster_traits").get(row and row.catalogId or b.species)
    local best=1
    if data then for i=2,6 do if data.ranks[i]<data.ranks[best] then best=i end end end
    return best,"S"
end

local function family(map,id)
    if id then return (map or base)[id] or base[aliases[id]] end
end
local function included(focus,t)
    for _,f in ipairs(sets[focus]) do if t==f then return true end end
    return false
end
M.family,M.included=family,included

local function bit(b,id,map)
    local f=family(map,id)
    return included(b.focus,f) and (1<<f) or 0
end
local function pairMask(b,a,d,map)
    local x,y=bit(b,a,map),bit(b,d,map)
    if x~=0 and y~=0 and x~=y then return x|y end
end
-- With a score ceiling of seven the retained species' family does not
-- contribute points. It still counts for the four-family diversity bonus.
local function viable(b,mask,map)
    if b.secondary then return require("build_dual").branch(b,mask,map) end
    return mask
end
local function firstMask(b,kind,mate,map)
    local x,y=family(map,kind),bit(b,mate,map)
    if x and y~=0 and 1<<x~=y and (included(b.focus,x) or M.goalScore(b,map)==7) then
        return viable(b,(1<<x)|y,map)
    end
end
function M.branch(b,m,map)
    if not m.parents then return end
    local a,d=m.parents[1],m.parents[2]
    if bit(b,m.kind,map)~=0 or (m.kind==b.species and M.goalScore(b,map)==8) then
        local mask=pairMask(b,a,d,map)
        if m.kind==b.species then return viable(b,mask,map) end
        return mask
    end
    if m.kind==b.species and M.goalScore(b,map)==7 then
        -- Keep a valid non-boosting family even when the body was made
        -- with a special recipe rather than its own species.
        if bit(b,a,map)~=0 then a,d=d,a end
        return firstMask(b,a,d,map)
    end
end
function M.complement(b,body,map)
    local mask=M.branch(b,body,map)
    if not mask then return end
    local available=0
    if b.secondary then
        local choices=require("build_dual").options(b,mask,map)
        for right in pairs(choices or {}) do available=available|right end
        if available~=0 then return available end
    end
    for _,f in ipairs(sets[b.focus]) do available=available|(1<<f) end
    return available & ~mask
end
function M.fits(need,part)
    return need and part and (need&part)==part
end
function M.sides(b,body,map)
    local need=M.complement(b,body,map)
    if not need then return end
    local l,left,right=labels(),{},{}
    local mask=M.branch(b,body,map)
    for f=1,#keys do
        if mask&(1<<f)~=0 then left[#left+1]=l[3][f] end
        if need&(1<<f)~=0 then right[#right+1]=l[3][f] end
    end
    return table.concat(left," × "),table.concat(right,#right==2 and " × " or " / ")
end
-- Even a different-family cross can exhaust the usable dual branches.
-- When the child cannot continue, this last cross must also reach the
-- enhancement cap as well. Keep a viable young partner and show the extra
-- training needed instead of reserving an impossible pairing indefinitely.
function M.partnerLevels(p,slot,body,mate,final)
    local minimum=p and p.minLevel or 10
    local cap=p and p.buildCaps and p.buildCaps[slot]
    local spec=p and p.builds and p.builds[slot]
    local last=final or spec and (M.goalScore(spec,p.buildFamilies)==8
        or spec.secondary and not firstMask(spec,body.kind,mate.kind,p.buildFamilies))
    if not cap or not body.plus or not mate.plus or
        not last and family(p.buildFamilies,body.kind)~=family(p.buildFamilies,mate.kind) then
        return minimum,minimum
    end
    local left,right=math.max(body.level or 1,minimum),math.max(mate.level or 1,minimum)
    local function reaches(x,y)
        local _,_,after=ranks.enhancement({level=x,plus=body.plus},{level=y,plus=mate.plus},cap.rank)
        return after and after>=cap.cap
    end
    if reaches(left,right) then return minimum,minimum end
    if not reaches(100,100) then return end
    local low,high=left+right+1,200
    while low<high do
        local mid=(low+high)//2
        if reaches(mid//2,mid-mid//2) then high=mid else low=mid+1 end
    end
    local target=math.max(left,math.min(low-right,low//2))
    return target,low-target
end
function M.partner(p,slot,body,a,d,kind,rank)
    local b,map=p.builds[slot],p.buildFamilies
    if not b.focus or not p.buildMaxPlus or not body or not a or not d or not kind then return false end
    local needed=M.complement(b,body,map)
    if bit(b,kind,map)==0 or not M.fits(needed,pairMask(b,a.kind,d.kind,map)) then return false end
    if b.secondary and not require("build_dual").canPair(b,body,{kind=kind,parents={a.kind,d.kind}},map) then return false end
    if b.secondary or family(map,body.kind)==family(map,kind) or M.goalScore(b,map)==8 then
        local target=p.buildCaps and p.buildCaps[slot]
        local _,_,plus=ranks.enhancement(a,d,rank or (body.kind==kind and target and target.rank)
            or require("build_limits").rank(kind,map) or 9)
        if not M.partnerLevels(p,slot,body,{kind=kind,plus=plus,level=1}) then return false end
    end
    return true
end
function M.prefer(b,m)
    return m.baseStats and m.baseStats[b.focus] or m.level or 0
end
-- An intermediate body has no known final mate yet. Compare the six
-- inheritable stats, never equipped bonuses or the sum of skill points.
function M.foundation(m,map)
    local values=require("build_inheritance").base(m,map)
    if values then return values[1]+values[2]+values[3]+values[4]+values[5]+values[6] end
    return 0
end
-- Keep this separate from eligibility and pedigree. An unreadable forecast
-- must never masquerade as a zero-seed result, or prevent a legal birth.
function M.quality(b,a,d,p,slot,intermediate)
    local focus=M.prefer(b,a)+M.prefer(b,d)
    if p.buildSeedMode=="ignore" then return 0,focus end
    if intermediate then
        -- Reserve zero for a completed cross needing no seeds.
        return 1+M.foundation(a,p.buildFamilies)+M.foundation(d,p.buildFamilies),focus
    end
    local seeds,count,largest,fit=require("build_inheritance").cost(b,a,d,p,slot)
    -- Keep compliant pairs ahead of cheaper but disallowed distributions.
    if seeds and p.buildSeedMode then
        local band=require("build_seed_band")
        if not band.accepts(p,slot,seeds,count,largest) then
            seeds=seeds+10000
        else
            seeds=band.rank(p,slot,seeds)
        end
    end
    return seeds and -seeds or -math.huge,focus,fit
end
-- Apply the surplus tie-break only to concrete offers. Speculative
-- holds and body selection must not tie up a potential replacement.
function M.offerQuality(...)
    local quality,focus,fit=M.quality(...)
    return quality,fit and -fit or focus
end
-- Rank candidates at the same training stage by their six-stat foundation.
-- Keep two per family: the first pick may itself be the prepared sibling.
local function better(b,a,d,minimum,map)
    if not d then return true end
    local x,y=math.max(0,minimum-(a.level or 1)),math.max(0,minimum-(d.level or 1))
    if x~=y then return x<y end
    local left,right=M.foundation(a,map),M.foundation(d,map)
    if left~=right then return left>right end
    if M.prefer(b,a)~=M.prefer(b,d) then return M.prefer(b,a)>M.prefer(b,d) end
    return tostring(a.id)<tostring(d.id)
end
function M.sources(b,m,map,available,p,slot,db)
    local need=M.complement(b,m,map)
    local own=family(map,m.kind)
    if not own then return {},{} end
    local minimum=p and p.minLevel or 10
    local cap=p and p.buildCaps and p.buildCaps[slot]
    local best,levels,training
    local byFamily,spare,candidates={},{},{}
    -- An eligible donor that can never meet the seed budget must not
    -- outrank a complementary young branch just because it is Lv.100.
    -- Keep the same preference in the field guide and in the workshop.
    local stages,remaining={},{}
    local function stage(other)
        if not stages[other] then
            stages[other],remaining[other]=require("build_condition").trainingStage(p,slot,m,other,db)
        end
        return stages[other]
    end
    local function prefer(other,train)
        if not best then return true end
        if need and m.baseStats and p and p.buildSeedMode and p.buildSeedMode~="ignore" then
            local nextStage,current=stage(other),stage(best)
            if nextStage~=current then return nextStage<current end
            -- For intermediate generations compare the projected gap after
            -- training, not just which donor reaches the level filter first.
            if current==1 and (train==0)==(training==0)
                and remaining[other] and remaining[best] and remaining[other]~=remaining[best] then
                return remaining[other]<remaining[best]
            end
        end
        if train~=training then return train<training end
        if need and p and m.baseStats then
            local left,lf=M.quality(b,m,other,p,slot)
            local right,rf=M.quality(b,m,best,p,slot)
            if left~=right then return left>right end
            if lf~=rf then return lf>rf end
        end
        return better(b,other,best,minimum,map)
    end
    local function eligible(other)
        if not (p and m.id and other.id) then return true end
        local safety=require("parent_policy")
        if other.completed or p.blockedParents and p.blockedParents[other.id]
            or p.buildLocks and p.buildLocks[other.id] or p.buildAnchors and p.buildAnchors[other.id]
            or p.maxPlus and other.plus and other.plus>safety.effectiveMax(p)
            or other.skills and not safety.validTrees(other.skills,p.onlyTwoSkills) then return false end
        -- A protected teammate already in training can stay on the field
        -- checklist. The workshop never passes protected donors here.
        if p.maxPointGap then
            local _,gap=safety.numericLimits(m,other,p)
            if gap~=false then return false end
        end
        return true
    end
    for _,other in ipairs(available) do
        local f=bit(b,other.kind,map)
        if f~=0 and other.id~=m.id then
            local part=M.branch(b,other,map)
            if M.fits(need,part) and (not b.secondary or require("build_dual").canPair(b,m,other,map))
                and eligible(other) then
                local left,right=M.partnerLevels(p,slot,m,other)
                if left then
                    local train=math.max(0,left-(m.level or 1))+math.max(0,right-(other.level or 1))
                    if prefer(other,train) then
                        best,training,levels=other,train,{left,right}
                    end
                end
            elseif not need and part and part&(1<<own)==0 then
                candidates[#candidates+1]={mate=other,mask=part}
            end
            if (need and need&f~=0 or not need and f~=(1<<own)) then
                if better(b,other,byFamily[f],minimum,map) then
                    spare[f],byFamily[f]=byFamily[f],other
                elseif better(b,other,spare[f],minimum,map) then spare[f]=other end
            end
        end
    end
    if best then return {best},{},true,nil,levels end

    -- A founder needs one fresh parent and then the opposite branch.
    -- Do not dismantle that branch just because the fresh parent is young
    -- or missing. The sixth return is the sibling to protect this batch.
    local function projected(donor)
        local _,_,plus=ranks.enhancement(
            {level=math.max(minimum,m.level or 1),plus=m.plus},
            {level=math.max(minimum,donor and donor.level or 1),plus=donor and donor.plus or 0},
            cap and cap.rank)
        return {kind=m.kind,level=1,plus=plus}
    end
    -- A donor with a stronger foundation can still leave the last cross
    -- short of the enhancement cap. Keep a bounded fallback per family.
    local strongest
    local function alternate(flag,mate)
        if not strongest then
            strongest={}
            for _,d in ipairs(available) do
                local f=bit(b,d.kind,map)
                if d.id~=m.id and byFamily[f] then
                    local plus=projected(d).plus
                    local picks=strongest[f] or {}
                    strongest[f]=picks
                    if plus and plus>(picks[1] or -1) then
                        picks[3],picks[4]=picks[1],picks[2]
                        picks[1],picks[2]=plus,d
                    elseif plus and plus>(picks[3] or -1) then picks[3],picks[4]=plus,d end
                end
            end
        end
        local picks=strongest[flag]
        if not picks then return end
        if picks[2]==mate then return picks[4] end
        return picks[2]
    end
    local first,mask
    for _,c in ipairs(candidates) do
        for _,f in ipairs(sets[b.focus]) do
            local bit=1<<f
            local routes=b.secondary and require("build_dual").options(b,(1<<own)|bit,map)
            if f~=own and c.mask&bit==0 and (not b.secondary or routes and routes[c.mask]
                and routes[c.mask]&(1<<family(map,c.mate.kind))~=0) then
                local donor=byFamily[bit]
                if donor==c.mate then donor=spare[bit] end
                local feasible=M.partnerLevels(p,slot,projected(donor),c.mate)
                if not feasible and donor and b.secondary then
                    donor=alternate(bit,c.mate)
                    feasible=donor and M.partnerLevels(p,slot,projected(donor),c.mate)
                end
                local train=math.max(0,minimum-(c.mate.level or 1))
                if donor then train=train+math.max(0,minimum-(donor.level or 1))
                else train=train+1000 end
                if feasible and
                    (prefer(c.mate,train) or best==c.mate and train==training and donor and better(b,donor,first,minimum,map)) then
                    best,training,first,mask=c.mate,train,donor,c.mask
                end
            end
        end
    end
    if first then return {first,best},{},false,nil,nil,best end
    -- Keep only donors on the same attainable tree. The other branch
    -- can need a family that would be invalid as the founder's first mate.
    if b.secondary and not best then
        local limits=require("build_limits")
        local exact,choice,effort
        local function cost(donor)
            return donor and math.max(0,minimum-(donor.level or 1)) or 1000
        end
        local function consider(flag,right,x,y,recipe)
            local total=cost(x)+cost(y)+(flag and cost(byFamily[flag]) or 0)
            local key=(flag or 0)*1024+right
            if not choice or total<effort or total==effort and key<choice.key then
                choice,effort={flag=flag,right=right,x=x,y=y,recipe=recipe,key=key},total
            end
        end
        local function index()
            exact={}
            local function add(id,donor)
                if id and better(b,donor,exact[id],minimum,map) then exact[id]=donor end
            end
            for _,donor in ipairs(available) do
                if donor.id~=m.id then
                    local id,ancestors=limits.partnerKeys(donor,map)
                    add(id,donor)
                    add(ancestors,donor)
                end
            end
        end
        local function plan(left,flag)
            for right,outputs in pairs(require("build_dual").options(b,left,map) or {}) do
                if right&outputs~=0 then
                    local one=right&-right
                    consider(flag,right,byFamily[one],byFamily[right~one])
                else
                    if not exact then index() end
                    for _,recipe in ipairs(limits.partnerRecipes(right,outputs)) do
                        consider(flag,right,exact[recipe.left],exact[recipe.right],recipe)
                    end
                end
            end
        end
        if need then plan(M.branch(b,m,map))
        else
            for _,f in ipairs(sets[b.focus]) do
                local flag=1<<f
                if f~=own and byFamily[flag] then plan((1<<own)|flag,flag) end
            end
        end
        if choice then
            if choice.flag or choice.recipe then
                local held={}
                if choice.flag then held[1]=byFamily[choice.flag] end
                if choice.x then held[#held+1]=choice.x end
                if choice.y then held[#held+1]=choice.y end
                return held,{},false,{},nil,nil,not choice.flag and choice.recipe or nil
            end
            need=choice.right
        end
    end
    local held,missing,families={},{},{}
    if best then held[1]=best end
    for _,f in ipairs(sets[b.focus]) do
        local flag=1<<f
        if (need and need&flag~=0 or not need and f~=own and viable(b,flag|(1<<own),map) and (not mask or mask&flag==0)) then
            local other=byFamily[flag]
            if other and other~=best then
                held[#held+1]=other
            else
                missing[#missing+1]=labels()[3][f]
                families[#families+1]=keys[f]
            end
        end
    end
    -- A 7-point route has one spare family to choose from. Hold only
    -- two for a prepared body, three for a founder and one for each role.
    local quantity=need and 2 or 3
    while #held>quantity do table.remove(held) end
    if need then
        while #missing>quantity-#held do table.remove(missing);table.remove(families) end
    elseif not best and #held>0 then
        -- First step can start. The remaining two families are billed
        -- individually when the actual branch is known on rescan.
        missing,families={},{}
    end
    return held,missing,false,families,nil,best
end
-- nil means the bridge or catalogue could not identify an ancestor. An
-- explicitly empty position is different and contributes zero points.
function M.score(focus,parents,grandparents,map)
    if not (parents and grandparents) then return end
    local score,seen,count=0,{},0
    for i=1,6 do
        local id
        if i<=2 then id=parents[i] else id=grandparents[i-2] end
        if id then
            local f=family(map,id)
            if not f then return end
            if included(focus,f) then score=score+(i<=2 and 2 or 1) end
            if i>2 and not seen[f] then count=count+1; seen[f]=true end
        end
    end
    return score+(count==4 and 2 or 0)
end
function M.predict(b,a,m,map)
    if not (b.focus and a.parents and m.parents) then return end
    return M.score(b.focus,{a.kind,m.kind},{a.parents[1],a.parents[2],m.parents[1],m.parents[2]},map)
end

local turns={[59]={90,85},[9]={80,70},[5]={80,70},[61]={70,55}}
function M.limit(key,stat,size,plus,score,personality)
    local data=require("monster_traits_data")
    local row=data.species[data.aliases[key] or key]
    if not row or not score or not plus or not bonuses[personality] or (size~="S" and size~="L") then return end
    local metal,action=false,nil
    for i=7,size=="L" and 12 or 9 do
        if row[i]==210 then metal=true end
        action=turns[row[i]] or action
    end
    local factor=size=="S" and 10 or stat<=2 and 15 or 11
    local multi=action and action[metal and 2 or 1] or 100
    if metal and (stat==4 or stat==5) then multi=100 end
    local hp=metal and stat==1 and 3333 or 10000
    return (row[stat]*factor*multi*hp*(5000+plus*score))//50000000000+bonuses[personality][stat]*100
end

function M.check(p,slot,m)
    local b=p.builds[slot]
    if not b.focus then return end
    local target=p.buildCaps and p.buildCaps[slot]
    local cap=target and target.cap
    local score=M.score(b.focus,m.parents,m.grandparents,p.buildFamilies)
    local goal=M.goalScore(b,p.buildFamilies)
    local result={score=score,goal=goal,cap=cap,nature=nature[b.focus]==m.personality,size=b.size==m.size}
    result.known=score~=nil and bonuses[m.personality]~=nil and (m.size=="S" or m.size=="L") and cap~=nil and m.plus~=nil
    -- A correct birth is final. Personality books and size changes belong to
    -- training, not the breeding pool. Never trade this individual away.
    result.reworking=require("build_rework").matches(b,m)
    if b.secondary then
        local dual=require("build_dual")
        result.secondaryGoal=dual.target(b,p.buildFamilies)
        result.secondaryScore=dual.score(b,m,p.buildFamilies)
        result.secondaryMet=result.secondaryGoal~=nil and (result.secondaryScore or -1)>=result.secondaryGoal
        result.known=result.known and result.secondaryGoal~=nil and result.secondaryScore~=nil
    end
    result.met=result.known and score>=goal and result.secondaryMet~=false and m.plus==cap and not result.reworking
    result.strict=result.met and result.nature and result.size
    result.breed=result.known and not result.met
    -- At a perfect score two parents can share a family, but that family
    -- would appear twice among the next newborn's four grandparents.
    local branch=M.branch(b,m,p.buildFamilies)
    -- A manual retry may rebuild a missing branch. With a non-scoring
    -- parent the last cross is capped at eight (2 + 4 + 2), and reaching
    -- eight still requires two distinct scoring families on this side.
    result.direct=(included(b.focus,family(p.buildFamilies,m.kind)) or goal==7 or goal==8 and branch~=nil)
        and not (result.breed and score>=goal and result.secondaryMet~=false and not branch and not result.reworking)
    if b.secondary and result.breed then
        local plan=require("build_limits").dual(b,p.buildFamilies)
        result.direct=not not (plan and (branch or plan.retainedFounder) and result.direct)
        if result.reworking and score>=goal and result.secondaryMet and not branch then result.direct=false end
    end
    result.key=target and target.key or b.species
    return result
end

-- Do not discard a complete pedigree for a higher plus, nor breed in
-- circles when a book or size adjustment is the only missing requirement.
function M.gain(p,slot,body,mate,after)
    if not after or not p.buildMaxPlus or after<body.plus then return false end
    local c=M.check(p,slot,body)
    if not c then return after>body.plus end
    if not c.breed or not c.direct then return false end
    local b,map=p.builds[slot],p.buildFamilies
    local score=M.predict(b,body,mate,map)
    if not score then return false end
    if score>=c.goal and (not b.secondary or require("build_dual").canPair(b,body,mate,map)) then
        -- Below cap, the new child must itself be a usable branch.
        if after<c.cap and not firstMask(b,body.kind,mate.kind,map) then return false end
        return c.reworking or score>c.score or c.secondaryMet==false or after>body.plus
    end
    -- Once a complete branch exists, prepare the complementary mate instead
    -- of repeatedly remaking the same half. Never break a full pedigree.
    if c.reworking and c.secondaryMet and c.score>=c.goal then return false end
    return (c.reworking or c.score<c.goal or c.secondaryMet==false) and not M.branch(b,body,map) and firstMask(b,body.kind,mate.kind,map)~=nil
end
-- If recycling cannot reach (or preserve) ten, keep the build intact
-- and accept an independent native recipe
-- only if that single birth can already achieve the full cap and pedigree.
function M.replacement(p,slot,body,a,d)
    if not (p.buildMaxPlus and a and d and body) then return false end
    local c=M.check(p,slot,body)
    if not c or c.reworking or not c.breed or c.direct then return false end
    local _,_,after=ranks.enhancement(a,d,p.buildCaps[slot].rank)
    if (M.predict(p.builds[slot],a,d,p.buildFamilies) or -1)<c.goal then return false end
    if not require("build_dual").canPair(p.builds[slot],a,d,p.buildFamilies) then return false end
    if after==c.cap then return true end
    -- F9 must still reject an untrained pair. Preview can separately use
    -- the proposed levels to keep the two physical parents out of cleanup.
    local left,right=M.partnerLevels(p,slot,a,d,true)
    return false,left,right
end
function M.book(focus)
    local lang=require("synth_locale").current()
    local l=labels()
    local name=l[2][focus]
    if lang=="zh-Hans" or lang=="zh-Hant" then return "使用"..name..(lang=="zh-Hans" and "之书" or "之書") end
    if lang=="ja" then return name.."の本を使う" end
    return l[8].." · "..name
end
function M.hint() return labels()[4] end
function M.caption() return labels()[15] end
function M.preview() return labels()[13] end
local function format(key,i,size,cap,goal)
    local l=labels()
    local limit=M.limit(key,i,size,cap,goal,nature[i])
    return l[1][i].." · "..l[20].." "..l[2][i].." (+200) · "..size.." · +"..(cap or "?")..
        (limit and (" · "..l[5].." "..limit) or "")
end
function M.title(b,db)
    local i,size=M.default(b,db)
    local row=db and db.species and db.species[b.species]
    local cap=row and ranks.cap(graph.grade(row.rank))
    local goal=M.goalScore({focus=i,species=b.species},M.families(db))
    return format(row and row.catalogId or b.species,i,size,cap,goal)
end
local function families(i,b,map)
    local l,a=labels(),{}
    for j,f in ipairs(sets[i]) do a[j]=l[3][f] end
    local goal=M.goalScore({focus=i,species=b.species},map)
    local title=l[6].." "..goal.."/"..goal
    if goal==7 then
        local own=l[3][family(map,b.species)] or "?"
        local list=table.concat(a," / ")
        return title.." · "..l[16].." "..own.." × ("..list..")\n"..l[17].." · "..require("build_progress").seven().."\n"..list
    end
    return title.." · "..(goal==10 and l[7] or l[19]).."\n"..table.concat(a," / ")
end
function M.lineageGoal(b,db)
    local map=M.families(db)
    local text=families(M.default(b,db),b,map)
    local extra=b.secondary and require("build_secondary").line(b,map)
    if extra then text=text.."\n"..extra end
    return text
end
function M.detail(b,db)
    return M.title(b,db).."\n"..M.lineageGoal(b,db)
end
function M.describe(p,slot,m)
    local c=M.check(p,slot,m)
    local l,b=labels(),p.builds[slot]
    local text,stat={},b.focus
    local function add(value) text[#text+1]=value end
    local function relatives(ids,n)
        local out={}
        for i=1,n do
            local f=family(p.buildFamilies,ids[i])
            out[i]=l[3][f] or (ids[i] and "?" or "–")
        end
        return table.concat(out," / ")
    end
    local bonus=bonuses[m.personality] and bonuses[m.personality][stat]*100
    local value=M.limit(c.key,stat,m.size,m.plus,c.score,m.personality)
    add(l[1][stat].." · "..l[6].." "..(c.score or "?").."/"..c.goal.." · +"..(m.plus or "?").."/"..(c.cap or "?"))
    if b.secondary then add(require("build_secondary").line(b,p.buildFamilies,m)) end
    if value and c.known then
        local current=m.baseStats and m.baseStats[stat]
        if current then current=math.min(current,value) end
        add((current and (l[1][stat].." "..current.." · ") or "")..l[5].." "..value.." → "..M.limit(c.key,stat,b.size,c.cap,c.goal,nature[stat]))
    end
    if m.parents and m.grandparents then
        add(l[16].." · "..relatives(m.parents,2))
        add(l[17].." · "..relatives(m.grandparents,4))
    end
    if not c.known then add(l[11]) end
    if c.breed then
        if not p.buildMaxPlus then add(l[18]) end
        if not c.direct then add(l[19]) end
        local left,right=M.sides(b,m,p.buildFamilies)
        if left then add(l[17].." · ("..left..") × ("..right..") → "..c.goal.."/"..c.goal) end
    end
    if not c.nature and c.known and not c.breed then
        add(M.book(stat).." · "..("%+d"):format(bonus).." → +200")
    end
    if not c.size and c.known and not c.breed then add(l[9].." · "..m.size.." → "..b.size) end
    local short=not c.known and l[11] or (c.score<c.goal or c.secondaryMet==false) and l[10] or m.plus<c.cap and l[12]
        or not c.nature and l[8] or not c.size and l[9] or l[14]
    return short,table.concat(text,"\n"),c
end
return M
