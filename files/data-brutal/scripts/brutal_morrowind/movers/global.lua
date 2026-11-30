-- Ambient boats and gondolas (module M2), global side. Every mover exists as
-- a pose computed from game time (movers/core.lua). Near the player, at most
-- 3 of them become real objects that follow the route every frame. Vanilla
-- boats are never moved: movers are new objects with vanilla models.
local core=require('openmw.core')
local world=require('openmw.world')
local types=require('openmw.types')
local util=require('openmw.util')
local async=require('openmw.async')
local storage=require('openmw.storage')
local I=require('openmw.interfaces')
local A=require('scripts.brutal_morrowind.movers.ambient')
local MC=require('scripts.brutal_morrowind.movers.core')
local ROUTES=require('scripts.brutal_morrowind.movers.routes')

local VEHICLE='scripts/brutal_morrowind/movers/vehicle.lua'
-- All three hulls (A.sourceFor) are long along the model Y axis (bounding
-- boxes from Morrowind.bsa), so core yaw 0 = +Y points the hull along the route.
-- [PLACEHOLDER] bow sign not verified in game; set pi if a hull sails stern first.
local YAW_OFFSET=0
local LOG_SECONDS=10
local MAX_FRAME_MS=250 -- longer frames are loading screens or pauses, not measured

I.Settings.registerGroup{key=A.GROUP,page='BrutalMovers',l10n='BrutalMovers',name='GroupName',
    description='GroupDescription',permanentStorage=false,settings={
    {key='enabled',renderer='checkbox',name='enabled',description='enabledDescription',default=A.DEFAULTS.enabled},
    {key='maxBoats',renderer='number',name='maxBoats',description='maxBoatsDescription',
        default=A.DEFAULTS.maxBoats,argument={integer=true,min=0,max=A.CAP}},
    {key='logFrameTime',renderer='checkbox',name='logFrameTime',description='logFrameTimeDescription',
        default=A.DEFAULTS.logFrameTime},
}}
local section=storage.globalSection(A.GROUP)
local settings=A.validate(section:asTable())
section:subscribe(async:callback(function() settings=A.validate(section:asTable()) end))

-- Schedules are rebuilt from routes.lua on every start (deterministic in game
-- time), so the save holds only the spawned objects and the record ids.
local movers,routes=A.buildMovers(MC,ROUTES,core.getGameTimeScale())
local byId={}
for _,m in ipairs(movers) do byId[m.id]=m end
local spawned={}  -- mover id -> GameObject (saved)
local records={}  -- vanilla source record id -> generated Activator record id (saved)
local last={}     -- mover id -> last pose sent to the engine
local stats=A.newStats()
local lastReal,nextLog,spawnedLastFrame

-- A name-less Activator with the vanilla model and no MWScript: the vanilla
-- boat activators run the "Float" script, which would fight the movement.
local function recordFor(source)
    local id=records[source]
    if id and types.Activator.record(id) then return id end
    local src=types.Static.record(source) or types.Activator.record(source)
    if not src then return nil end
    id=world.createRecord(types.Activator.createRecordDraft{name='',model=src.model}).id
    records[source]=id
    return id
end

local function place(m,t)
    local x,y,z,yaw=MC.poseAtTime(m.sched,routes[m.id],t)
    local l=last[m.id]
    if l and l[1]==x and l[2]==y and l[3]==z and l[4]==yaw then return end -- docked: no navmesh work
    last[m.id]={x,y,z,yaw}
    spawned[m.id]:teleport('',util.vector3(x,y,z),{rotation=util.transform.rotateZ(yaw+YAW_OFFSET)})
end

local function spawn(m,t)
    local rec=recordFor(A.sourceFor(routes[m.id]))
    if not rec then m.materialised=false;return false end
    local obj=world.createObject(rec)
    obj:addScript(VEHICLE)
    spawned[m.id]=obj
    last[m.id]=nil
    place(m,t)
    return true
end

local function despawn(id)
    local obj=spawned[id]
    spawned[id]=nil
    last[id]=nil
    if byId[id] then byId[id].materialised=false end
    if obj and obj:isValid() and obj.count>0 then
        pcall(core.sound.stopSound3d,A.HULL_SOUND,obj)
        obj:remove()
    end
end

local function update()
    local p=world.players[1]
    for id,obj in pairs(spawned) do -- removed by someone else, or a mover gone from routes.lua
        if not obj:isValid() or obj.count==0 or not byId[id] then despawn(id) end
    end
    local on=settings.enabled and p and p.cell and p.cell.isExterior
    local t=core.getGameTime()
    -- Interior or switched off: no position, so plan() removes every mover; cap 0 wants none.
    local new,old=MC.plan(movers,routes,t,on and p.position.x or nil,on and p.position.y or nil,
        {radius=A.RADIUS,cap=settings.maxBoats})
    for _,m in ipairs(old) do despawn(m.id) end
    local any=false
    for _,m in ipairs(new) do any=spawn(m,t) or any end
    for id in pairs(spawned) do place(byId[id],t) end
    return any
end

local function measure(luaMs)
    local now=core.getRealTime()
    local frameMs=lastReal and (now-lastReal)*1000
    lastReal=now
    if not settings.logFrameTime then return end
    local n=0
    for _ in pairs(spawned) do n=n+1 end
    if frameMs and frameMs<MAX_FRAME_MS then A.addFrame(stats,frameMs,n,spawnedLastFrame,luaMs) end
    nextLog=nextLog or now+LOG_SECONDS
    if now>=nextLog then
        nextLog=now+LOG_SECONDS
        print('[BrutalMovers] '..A.summary(stats))
    end
end

return {
    interfaceName='BrutalMovers',
    interface={
        version=1,
        materialised=function()
            local out={}
            for id,obj in pairs(spawned) do out[id]=obj end
            return out
        end,
        frameStats=function() return A.summary(stats) end,
        resetFrameStats=function() stats=A.newStats() end,
    },
    engineHandlers={
        onUpdate=function()
            local t0=core.getRealTime()
            local any=update()
            measure((core.getRealTime()-t0)*1000)
            spawnedLastFrame=any
        end,
        onSave=function() return {version=1,spawned=spawned,records=records} end,
        onLoad=function(data)
            if type(data)~='table' then return end
            for source,id in pairs(type(data.records)=='table' and data.records or {}) do
                if type(source)=='string' and type(id)=='string' then records[source]=id end
            end
            -- Objects of the saved game are adopted; the next update moves
            -- them to the pose of the loaded game time or removes them.
            for id,obj in pairs(type(data.spawned)=='table' and data.spawned or {}) do
                if type(id)=='string' and type(obj)=='userdata' then
                    spawned[id]=obj
                    if byId[id] then byId[id].materialised=true end
                end
            end
        end,
    },
}
