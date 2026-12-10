local scene, ready, time, binds, scans = {}, true, 0, 0, 0
os.time=function() return time end
local nextAddress=1
local function obj(t)
    t=t or {}
    t.address=nextAddress
    nextAddress=nextAddress+1
    function t:IsValid() return not self.invalid end
    function t:GetAddress() return self.address end
    function t:GetFName() return {ToString=function() return self.name end} end
    function t:IsA(c) return self.kind==c.name end
    function t:IsActorBeingDestroyed() return self.dying end
    function t:K2_GetActorLocation() return {X=self.x or 0,Y=0,Z=self.z or 0} end
    return t
end
local key,target="Area!WMRand_01","Area!Enemy_01"
local fieldWorld=obj({name="PL_wm003_Dungeon00_01"})
local rolled,taken=3,false
local ctx={world=obj(),fieldWorld=fieldWorld,sheetKey="wm003_Dungeon00_01",
    isOpened=function(kind,k) assert(kind=="random" and k==key); return taken,nil,rolled end}
package.loaded.field_sources={
    scope=function(w,c,area)
        return {key=table.concat({w:GetAddress(),c.fieldWorld:GetAddress(),area},"/")}
    end,
    scene=function() return ready and scene or {maps={}} end,
    report=function(tag,msg) error(msg) end
}
PropertyTypes={IntProperty=1,ByteProperty=2,StrProperty=3}
function StaticFindObject(path) return obj({name=path:match("([^%.]+)$")}) end
function RegisterCustomProperty(s) binds=binds+1; assert(s.OffsetInternal.Property) end
local function ref(t) return {get=function() return t end} end
local enemy=obj({kind="EnemySpawner",ExplorerMimicCharacterId=17,ExplorerMimicHasCharacterId=1,
    ExplorerMimicHasSource=1,ExplorerMimicSource=key})
local sp=obj({ExplorerMimicSpawnerKey=target,_spawner=enemy,RootComponent=obj()})
local anim=obj({kind="MonsterAnimInstance",_param={_is_mimicry=true,_mimicry=obj()}})
local actor=obj({Mesh=obj({GetAnimInstance=function() return anim end})})
local unrelated=obj({Mesh=actor.Mesh})
local actors={[17]=actor,[6]=unrelated}
local lookups=0
local chars={Contains=function(_,id) return actors[id]~=nil end,
             Find=function(_,id) lookups=lookups+1; return ref(assert(actors[id])) end}
local player=obj()
local spawns={sp}
function spawns:ForEach(fn) scans=scans+1; for i,s in ipairs(self) do fn(i,ref(s)) end end
local im=obj({_registory=obj()})
scene.field=obj({monster_manager=obj({_characters=chars}),player=player})
scene.maps={obj({_field_map_level_data={field_item_manager=im, field_spawner_manager=obj({_field_spawners=spawns})}})}
local M=require("mimic_visibility")
local function read(step,context)
    time=time+(step or 1)
    return M.visible(context or ctx,key,target)
end

rolled=nil
assert(read()==nil and binds==0)                          -- Unsupported or unrecorded build.
rolled=3
assert(read()==true and binds==5)
local n=lookups
for _=1,50 do assert(read(0)==true) end
assert(lookups==n and scans==1)
anim._param._is_mimicry=false
assert(read()==false)                                    -- Same actor has unfolded.
anim._param._is_mimicry=true
assert(read()==true)                                     -- Escape/redisguise is authoritative.
enemy.ExplorerMimicSource="Area!AnotherBox"
assert(read()==nil)                                      -- Adjacent mimic never matches.
enemy.ExplorerMimicSource=key
actors[17]=nil
player.x=10000
for _=1,4 do assert(read()==nil) end                      -- Culling never marks defeat.
player.x=30
ready=false
for _=1,4 do assert(read()==nil) end                      -- Field still restoring after battle.
ready=true
assert(read()==nil and read()==nil and read()==false)     -- Mixer has restored the exact source.
player.x=12000
assert(read()==false)                                    -- Dead icon stays gone away from anchor.
local menu={world=obj(),fieldWorld=fieldWorld,sheetKey="wm002_Field_00",isOpened=ctx.isOpened}
assert(read(1,menu)==false and read(1,ctx)==false)        -- Menu changes worlds without reviving target.
actors[17]=actor
anim._param._is_mimicry=true
assert(read()==true)                                     -- Genuine respawn restores pin even at distance.
actors[17]=nil
player.x=10
assert(read()==nil and read()==nil and read()==false)
rolled=4
player.x=12000
assert(read()==nil)                                      -- Prior roll cannot suppress a reroll.
rolled=3
taken=true
assert(read()==false)
taken=false
ctx.fieldWorld=obj({name="PL_wm003_Dungeon00_01"})
assert(read()==nil)                                      -- New world/save, same sheet and rolled index.
actors[17]=actor
spawns[2]=obj({ExplorerMimicSpawnerKey=target,_spawner=enemy})
assert(read()==nil)                                      -- Ambiguous duplicate owner during streaming.
spawns[2]=nil
assert(read()==true)
anim._param._is_mimicry=nil
assert(read()==nil)                                      -- Uninitialized animation is inconclusive.
anim._param._is_mimicry=false
anim._param._mimicry=nil
assert(read()==nil)                                      -- Native setter skips unloaded disguise assets.
assert(M.visible(ctx,key,"OtherArea!Enemy")==nil)

-- The native optional back-reference is often empty on the enemy placement.
-- The item placement itself can survive its runtime _spawner being cleared.
local anchor=obj({_spawn_type=4,ExplorerMimicSpawnerKey=key,RootComponent=obj(),x=12000})
local itemList={anchor,ForEach=spawns.ForEach}
local itemMap=obj({_field_map_level_data={field_spawner_manager=obj({_field_spawners=itemList}),
    field_item_manager=im}})
scene.maps[2]=itemMap
local targetMap=scene.maps[1]._field_map_level_data
targetMap.field_item_manager=nil                         -- Enemy-only streamed layer.
local unique=false
ctx.mimicTargetUnique=function(k,t) assert(k==key and t==target); return unique end
enemy.ExplorerMimicHasSource=0
enemy.ExplorerMimicSource="stale bytes"
enemy.ExplorerMimicHasCharacterId=1
anim._param._mimicry=obj()
anim._param._is_mimicry=true
M.reset()
assert(read()==nil)                                      -- Shared target cannot stand in for a source ID.
unique=true
assert(read()==true)                                     -- First observation has no optional source.
actors[17]=nil
player.x=0
for _=1,4 do assert(read()==nil) end                      -- Close to enemy anchor only.
player.x=anchor.x
itemMap._field_map_level_data.field_item_manager=nil
for _=1,4 do assert(read()==nil) end                      -- Exact random anchor has no ready registry.
itemMap._field_map_level_data.field_item_manager=im
local mapCtx={world=ctx.fieldWorld,fieldWorld=ctx.fieldWorld,sheetKey=ctx.sheetKey,
    isOpened=ctx.isOpened,mimicTargetUnique=ctx.mimicTargetUnique}
M.reset()                                                -- Already gone before the first sample.
assert(read()==nil and read(1,mapCtx)==nil and read()==false)
assert(read(1,mapCtx)==false)
actors[17]=actor
assert(read()==true)                                     -- A fresh, disguised spawn at the same roll.
enemy.ExplorerMimicSource="Area!DifferentBox"
enemy.ExplorerMimicHasSource=1
assert(read()==nil)                                      -- Explicitly conflicting ownership wins.
enemy.ExplorerMimicSource=key
-- A linked runtime spawner can own the item even when its placement ID is
-- different from the authored monster target.
sp.ExplorerMimicSpawnerKey="Area!RuntimeEnemy"
M.reset()
assert(read()==true)

-- Some teardowns release both the character and EnemySpawner object.
sp.ExplorerMimicSpawnerKey=target
sp._spawn_type=1
sp._spawner=nil
M.reset()
for _=1,5 do assert(read()==nil) end                     -- Initial bare placement can still be streaming.
assert(read()==false)
sp._spawner=enemy
assert(read()==true)
sp._spawner=nil
assert(read()==nil and read()==nil and read()==false)     -- Already seen here, both anchors still loaded.
M.reset()
spawns[1]=nil
for _=1,7 do assert(read()==nil) end                      -- Entire target layer absent, never confirms defeat.
spawns[1]=sp
sp._spawner=obj({kind="UnrelatedSpawner"})
for _=1,7 do assert(read()==nil) end                      -- A different runtime class gives no authority.
