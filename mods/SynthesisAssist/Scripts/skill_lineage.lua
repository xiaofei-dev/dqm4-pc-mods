-- Nonbranching single-tree upgrades used by reserves and inheritance.
local M={}

function M.build(skills,recipes)
    local outputs,inputs,ingredient,compound={},{},{},{}
    local function direct(a,b)
        outputs[a]=outputs[a] or {}
        inputs[b]=inputs[b] or {}
        outputs[a][b],inputs[b][a]=true,true
    end
    for a,results in pairs(recipes.nextSkills or {}) do
        for _,b in ipairs(results) do direct(a,b) end
    end
    for key,results in pairs(recipes.special or {}) do
        local a,b=key:match("^([^%z]+)%z([^%z]+)$")
        ingredient[a],ingredient[b]=true,true
        for _,id in ipairs(results) do compound[id]=true end
    end
    for result,groups in pairs(recipes.groups or {}) do
        if #groups==1 then
            for _,id in ipairs(groups[1]) do direct(id,result) end
        elseif #groups>1 then
            compound[result]=true
            for _,group in ipairs(groups) do
                for _,id in ipairs(group) do ingredient[id]=true end
            end
        end
    end
    local function only(set)
        local id=next(set)
        if id and not next(set,id) then return id end
    end
    local function reaches(id,target,seen)
        if id==target then return true end
        if seen[id] then return false end
        seen[id]=true
        for result in pairs(outputs[id] or {}) do
            if reaches(result,target,seen) then return true end
        end
        return false
    end
    local before,after={},{}
    for a,results in pairs(outputs) do
        local b=only(results)
        -- A material with another use keeps its own editable quota. Likewise
        -- two recipes converging on the same result are independent routes.
        if skills[a] and skills[b] and only(inputs[b])==a and not ingredient[a]
            and not compound[b] and not reaches(b,a,{}) then
            before[b],after[a]=a,b
        end
    end
    local family,rank={},{}
    for last in pairs(before) do
        if not after[last] then
            local ids={}
            local id=last
            while id do
                ids[#ids+1]=id
                id=before[id]
            end
            for i,member in ipairs(ids) do
                family[member],rank[member]=last,#ids-i+1
            end
        end
    end
    return {before=before,after=after,family=family,rank=rank}
end

-- Give a route's best opportunity to its highest available stage. The
-- A real newly unlocked stage can still take a spare slot once its higher
-- sibling is secure, so a lower, redundant parent tree cannot displace it.
-- Explicit targets and required materials keep their original priority.
function M.orderOptions(lineage,options,profile,goal)
    if not lineage then return end
    local families={}
    for _,option in ipairs(options) do
        local id=option.id
        local family=lineage.family[id]
        if family and id~=goal and not (profile.required and profile.required[id]) then
            local stages=families[family] or {}
            stages[#stages+1]=id
            families[family]=stages
        end
    end
    profile.higher={}
    for _,stages in pairs(families) do
        if #stages>1 then
            table.sort(stages,function(a,b) return lineage.rank[a]>lineage.rank[b] end)
            local priorities={}
            for i,id in ipairs(stages) do
                priorities[i]={group=profile.group[id],score=profile.preference[id]}
            end
            table.sort(priorities,function(a,b)
                if a.group~=b.group then return a.group>b.group end
                return a.score>b.score
            end)
            for i,id in ipairs(stages) do
                local assigned=priorities[i].group
                if profile.made and profile.made[id] then assigned=math.max(assigned,profile.group[id]) end
                profile.group[id],profile.preference[id]=assigned,priorities[i].score
                profile.higher[id]=stages[i-1]
            end
        end
    end
end

return M
