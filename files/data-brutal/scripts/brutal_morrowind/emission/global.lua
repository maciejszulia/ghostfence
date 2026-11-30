-- Red Mountain emission, global side. The player script owns the schedule;
-- this script mirrors it for global consumers (A-Life) and performs the two
-- actions only a global script may do: advance game time and teleport.
local core=require('openmw.core')
local world=require('openmw.world')
local util=require('openmw.util')
local L=require('scripts.brutal_morrowind.emission.logic')

local mirror={phase='idle'}
local impulseAt         -- simulation time of the impulse during a warning

local ANCHORS={}
for _,list in ipairs({L.GHOSTGATE,L.CITADELS}) do
    for _,a in ipairs(list) do ANCHORS[a.id]=a end
end

local function player() return world.players[1] end

return {
    interfaceName='BrutalEmission',
    interface={
        version=1,
        isActive=function() return mirror.phase~='idle' end,
        nextEmissionHour=function() return mirror.nextEmissionHour end,
        isZoneCell=L.isZoneCell,
        phase=function() return mirror.phase end,
        secondsToImpulse=function()
            if mirror.phase=='impulse' then return 0 end
            if mirror.phase~='warning' or not impulseAt then return nil end
            return math.max(0,impulseAt-core.getSimulationTime())
        end,
        storyLevel=function() return mirror.storyLevel or 0 end,
        debugTrigger=function()
            local p=player()
            if p then p:sendEvent('BrutalEmission_Debug') end
        end,
    },
    eventHandlers={
        BrutalEmission_Phase=function(e)
            if type(e)~='table' or not L.PHASES[e.phase] then return end
            mirror=e
            impulseAt=e.secondsToImpulse and core.getSimulationTime()+e.secondsToImpulse or nil
        end,
        BrutalEmission_Dream=function(e)
            -- Event data is checked: only known exterior anchors, bounded hours.
            local anchor=type(e)=='table' and ANCHORS[e.anchor]
            local p=type(e)=='table' and e.player
            if not anchor or not p or not p:isValid() then return end
            local hours=math.max(L.DREAM_HOURS_MIN,math.min(L.DREAM_HOURS_MAX,tonumber(e.hours) or L.DREAM_HOURS_MIN))
            world.advanceTime(hours)
            p:teleport('',util.vector3(anchor.pos[1],anchor.pos[2],anchor.pos[3]),
                {rotation=util.transform.rotateZ(anchor.rotZ),onGround=true})
            p:sendEvent('BrutalEmission_Woke',{kind=anchor.kind})
        end,
    },
}
