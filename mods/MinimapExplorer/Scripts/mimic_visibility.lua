local sources = require("field_sources")
local scout = require("mimic_scout")
local M = {}
local classes, sample, scopeKey, pawnWorld
local managerIndexes, missing, decisions, confirmed, answered = {}, {}, {}, {}, {}
local watched, watchField = {}, nil

local function valid(o) return o ~= nil and o:IsValid() end
local function stringValue(s)
    if type(s) == "string" then return s end
    return s and s:ToString() or ""
end

-- The native save reader verifies the PE timestamp, image size and function
-- fingerprints. Callers must pass that reader before using these build offsets.
local function bind()
    if classes then return classes end
    local c = {}
    for k,n in pairs({map="FieldMapLevel", field="LevelField", enemy="EnemySpawner", anim="MonsterAnimInstance"}) do
        c[k]=StaticFindObject("/Script/Blossom."..n)
        if not valid(c[k]) then return end
    end
    local function property(class, name, anchor, offset, kind)
        RegisterCustomProperty({Name=name, BelongsToClass="/Script/Blossom."..class, Type=kind,
            OffsetInternal={Property=anchor,RelativeOffset=offset}})
    end
    property("FieldSpawner","ExplorerMimicSpawnerKey","_point_id",16,PropertyTypes.StrProperty)
    -- The spawn call stores the spawned character ID and the optional's flag
    -- together. The field then looks up that ID in monster_manager._characters.
    property("EnemySpawner","ExplorerMimicCharacterId","_group_child_spawner",-120,PropertyTypes.IntProperty)
    property("EnemySpawner","ExplorerMimicHasCharacterId","_group_child_spawner",-116,PropertyTypes.ByteProperty)
    property("EnemySpawner","ExplorerMimicSource","_group_child_spawner",104,PropertyTypes.StrProperty)
    property("EnemySpawner","ExplorerMimicHasSource","_group_child_spawner",120,PropertyTypes.ByteProperty)
    classes=c
    return c
end

function M.resetScout()
    scout.reset()
    watched, watchField = {}, nil
end

function M.forget(key)
    watched[key], missing[key], confirmed[key], answered[key] = nil, nil, nil, nil
end

function M.reset()
    sample,scopeKey,managerIndexes,missing,decisions,confirmed,answered=nil,nil,{},{},{},{},{}
    pawnWorld=nil
    M.resetScout()
end

local function physical(ctx,area,now)
    if not valid(ctx.world) or not valid(ctx.fieldWorld) then return end
    local sheet=ctx.sheetKey or ctx.sheetBaseKey
    if not sheet or ctx.fieldWorld:GetFName():ToString():lower()~="pl_"..sheet:lower() then return end
    -- Both the full map and the minimap observe this same physical field.
    -- Their UI worlds can alternate even in a single frame.
    local scope=sources.scope(ctx.fieldWorld,ctx,area)
    if scope.key~=scopeKey then
        sample,scopeKey,pawnWorld,managerIndexes,missing=nil,scope.key,nil,{},{}
    end
    -- The minimap also supplies the pawn's root world. Some maps attach the
    -- LevelField controller there and the placement sublevels to PL_*.
    if ctx.world:GetAddress()~=ctx.fieldWorld:GetAddress() then pawnWorld=ctx.world end
    local root=valid(pawnWorld) and pawnWorld or ctx.fieldWorld
    local address=root:GetAddress()
    if sample and sample.time==now and sample.root==address then return sample.scene end
    local scene=ctx.mimicScene
    if not scene or not scene.scope or scene.scope.key~=scope.key or not valid(scene.field) then
        scene=sources.scene(root,classes.map,classes.field,scope)
    end
    if not valid(scene.field) or not valid(scene.field.monster_manager) then scene=nil end
    sample={time=now,root=address,scene=scene}
    return scene
end

-- A random-item placement names an enemy placement in its rolled disguise
-- row. They are separate FieldSpawners and can belong to separate sublevels.
local function mergeCandidate(current, candidate)
    if current==false or candidate==false then return false end
    if not valid(candidate) then return current end
    if valid(current) and current:GetAddress()~=candidate:GetAddress() then return false end
    return candidate
end

local function targets(manager,now)
    local list=manager._field_spawners
    local address,count=manager:GetAddress(),#list
    local index=managerIndexes[address]
    if not index or index.count~=count or now>=index.retry then
        index={enemies={},anchors={},owners={},count=count,retry=now+5}
        list:ForEach(function(_,ref)
            local s=ref:get()
            if not valid(s) or s:IsActorBeingDestroyed() then return end
            local implementation,kind=s._spawner,s._spawn_type
            local enemy=valid(implementation) and implementation:IsA(classes.enemy)
            -- Monster=1 and Random=4 are separate authored placements.
            -- The live implementation may already have been removed.
            local enemyPlacement=enemy or (kind==1 and not valid(implementation))
            if not enemyPlacement and kind~=4 then return end
            local id=stringValue(s.ExplorerMimicSpawnerKey)
            if id~="" and kind==4 then index.anchors[id]=mergeCandidate(index.anchors[id],s) end
            if id~="" and enemyPlacement then index.enemies[id]=mergeCandidate(index.enemies[id],s) end
            if enemy and implementation.ExplorerMimicHasSource==1 then
                local source=stringValue(implementation.ExplorerMimicSource)
                if source~="" then index.owners[source]=mergeCandidate(index.owners[source],s) end
            end
        end)
        managerIndexes[address]=index
    end
    return index
end

local function targetInScene(scene,key,target,now)
    local owner,found,anchor,readyTarget
    for _,map in ipairs(scene.maps) do
        local data=map._field_map_level_data
        local im=data.field_item_manager
        local sm=data.field_spawner_manager
        if valid(sm) then
            local index=targets(sm,now)
            found=mergeCandidate(found,index.enemies[target])
            owner=mergeCandidate(owner,index.owners[key])
            if valid(im) and valid(im._registory) then
                anchor=mergeCandidate(anchor,index.anchors[key])
                if index.enemies[target] or index.owners[key] then readyTarget=true end
            end
        end
    end
    if owner==false or found==false or anchor==false then return end
    -- The optional back-reference can be cleared between index refreshes.
    if valid(owner) and valid(owner._spawner) and owner._spawner:IsA(classes.enemy) and
            owner._spawner.ExplorerMimicHasSource==1 and stringValue(owner._spawner.ExplorerMimicSource)==key then
        return owner,anchor,readyTarget
    end
    return found,anchor,readyTarget
end

local function nearby(player,spawner)
    if not valid(player) or not valid(spawner.RootComponent) then return false end
    local p,s=player:K2_GetActorLocation(),spawner:K2_GetActorLocation()
    local dx,dy,dz=p.X-s.X,p.Y-s.Y,p.Z-s.Z
    return dx*dx+dy*dy+dz*dz<=1000*1000
end

local function observe(ctx,key,target,area,now)
    local scene=physical(ctx,area,now)
    if not scene then missing[key]=nil; return nil,"waiting-field" end
    local spawner,anchor,readyTarget=targetInScene(scene,key,target,now)
    if not valid(spawner) or spawner:IsActorBeingDestroyed() then missing[key]=nil; return nil,"waiting-spawner" end
    local enemy=spawner._spawner
    local hasEnemy=valid(enemy)
    if (hasEnemy and not enemy:IsA(classes.enemy)) or (not hasEnemy and spawner._spawn_type~=1) then
        missing[key]=nil
        return nil,"waiting-spawner"
    end
    local linked=hasEnemy and enemy.ExplorerMimicHasSource==1
    if linked and stringValue(enemy.ExplorerMimicSource)~=key then
        missing[key],watched[key]=nil,nil
        if confirmed[key] and confirmed[key].value~=false then confirmed[key]=nil end
        return nil,"unrelated-source"
    end
    if not linked and (not ctx.mimicTargetUnique or ctx.mimicTargetUnique(key,target)~=true) then
        missing[key]=nil
        return nil,"waiting-source-key"
    end
    local generation=hasEnemy and enemy:GetAddress() or spawner:GetAddress()
    local id=hasEnemy and enemy.ExplorerMimicCharacterId
    local characters=scene.field.monster_manager._characters
    if hasEnemy and enemy.ExplorerMimicHasCharacterId==1 and characters:Contains(id) then
        local actor=characters:Find(id):get()
        if valid(actor) and not actor:IsActorBeingDestroyed() then
            missing[key]=nil
            local mesh=actor.Mesh
            if not valid(mesh) then return nil,"waiting-mesh" end
            local anim=mesh:GetAnimInstance()
            if not valid(anim) or not anim:IsA(classes.anim) then return nil,"waiting-animation" end
            -- The game's disguise setter only writes the flag when this
            -- animation asset is available. An unloaded asset's false is its default.
            local param=anim._param
            if not param or not valid(param._mimicry) then return nil,"waiting-pose" end
            local disguised=param._is_mimicry
            if type(disguised)=="boolean" then
                return disguised,disguised and "disguised" or "revealed",generation,actor
            end
            return nil,"waiting-pose"
        end
    end
    -- A missing spawned character alone also describes distance culling and
    -- battle teardown. Require this exact, initialized spawner and a nearby
    -- pawn in a restored field for consecutive samples. Recheck on respawn.
    if valid(anchor) and anchor:IsActorBeingDestroyed() then anchor=nil end
    if not valid(anchor) and (not linked or not readyTarget) then missing[key]=nil; return nil,"waiting-item-anchor" end
    local location=valid(anchor) and anchor or spawner
    if not nearby(scene.field.player,location) then missing[key]=nil; return nil,"out-of-range" end
    local stamp=missing[key]
    local anchorId,fieldId=location:GetAddress(),scene.field:GetAddress()
    if not stamp or stamp.generation~=generation or stamp.anchor~=anchorId or stamp.field~=fieldId or now-stamp.last>2 then
        stamp={first=now,last=now,generation=generation,anchor=anchorId,field=fieldId}
        missing[key]=stamp
    end
    stamp.last=now
    -- A bare placement can also occur while a level is first streaming in,
    -- so allow longer for its implementation if no actor was ever observed.
    local grace=not hasEnemy and not confirmed[key] and 5 or 2
    if now-stamp.first>=grace then return false,"absent-at-loaded-spawner",generation end
    return nil,"waiting-character"
end

local function query(ctx,key,target)
    if type(key)~="string" or type(target)~="string" or not ctx or not ctx.isOpened then return nil end
    local area=key:match("^([^!]+)!.+")
    if not area or target:match("^([^!]+)!.+")~=area then return nil end
    local opened,_,roll=ctx.isOpened("random",key)
    if opened==true then M.forget(key); return false end
    if opened~=false or type(roll)~="number" then return nil end
    if not valid(ctx.fieldWorld) or not valid(ctx.world) or not bind() then return nil end
    local now=os.time()
    local field=ctx.fieldWorld:GetAddress()
    local identity=table.concat({field,roll,target},"|")
    local previous=confirmed[key]
    if previous and (previous.identity~=identity or not valid(previous.field)) then
        M.forget(key)
        previous=nil
    end
    local signature=table.concat({identity,ctx.world:GetAddress(),ctx.sheetKey or ctx.sheetBaseKey or ""},"|")
    local old=answered[key]
    if old and old.time==now and old.signature==signature then return old.value end
    local value,reason,generation,actor=observe(ctx,key,target,area,now)
    if value~=nil then
        -- A captured actor can retain its folded pose through the result animation.
        -- A new actor, or a spawn after confirmed absence, is a new encounter.
        local captured = actor and previous and previous.captured and valid(previous.actor)
            and previous.actor:GetAddress()==actor:GetAddress()
        if captured then value,reason=false,"scouted" end
        local current={identity=identity,field=ctx.fieldWorld,generation=generation,value=value,
            actor=actor,captured=captured}
        confirmed[key]=current
        if watchField~=field then
            M.resetScout()
            watchField=field
        end
        watched[key]=actor and not captured and current or nil
    elseif confirmed[key] and confirmed[key].value==false then
        value=false
    elseif not confirmed[key] then
        watched[key]=nil
    end
    local decision=reason.."/"..tostring(value)
    if decisions[key]~=decision then
        decisions[key]=decision
        print(("[MinimapExplorer] mimic-actor key=%s target=%s roll=%d status=%s visible=%s\n")
            :format(key,target,roll,reason,tostring(value)))
    end
    answered[key]={time=now,signature=signature,value=value}
    return value
end

local function watchedPlacement(actor)
    local address=actor:GetAddress()
    local matched
    for key,record in pairs(watched) do
        if confirmed[key]~=record or not valid(record.field) or not valid(record.actor) then
            watched[key]=nil
        elseif record.field:GetAddress()==watchField and record.actor:GetAddress()==address then
            if matched then return nil end
            matched=key
        end
    end
    return matched
end

local function pollScout()
    local scene=sample and sample.scene
    if not scene or not valid(scene.field) or not valid(scene.field.player) then
        scout.reset()
        return
    end
    local key,actor=scout.poll(scene.field.player,watchedPlacement)
    local record=key and watched[key]
    if record and valid(actor) and watchedPlacement(actor)==key then
        record.captured,record.value=true,false
        watched[key],answered[key]=nil,nil
        print(("[MinimapExplorer] mimic captured key=%s\n"):format(key))
        return true
    end
end

function M.pollScout()
    if not next(watched) then return false end
    local ok,changed=pcall(pollScout)
    if ok then return changed end
    M.resetScout()
    sources.report("mimic-scout","cannot read field scout: "..tostring(changed))
end

function M.visible(ctx,key,target)
    local ok,value=pcall(query,ctx,key,target)
    if ok then return value end
    sources.report("mimic-probe","probe unavailable: "..tostring(value))
    return nil
end

return M
