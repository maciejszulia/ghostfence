-- Red Mountain emission, player side. Owns the schedule: player storage holds
-- the settings and only the player script can change the player's health.
-- The global script mirrors the state and moves the dreamer (teleport, time).
local self=require('openmw.self')
local core=require('openmw.core')
local types=require('openmw.types')
local storage=require('openmw.storage')
local async=require('openmw.async')
local ambient=require('openmw.ambient')
local ui=require('openmw.ui')
local util=require('openmw.util')
local L=require('scripts.brutal_morrowind.emission.logic')

local text=core.l10n('BrutalEmission','en')
local section=storage.playerSection('SettingsBrutalEmission')
local settings=L.validate(section:asTable())
section:subscribe(async:callback(function() settings=L.validate(section:asTable()) end))

local WHISPERS=6
local NIGHTMARES=4
local CUE_SECONDS=20      -- rumble, whisper and weather refresh period
local NIGHTMARE_SECONDS=300
local FADE_OUT,FADE_IN,WOKE_TIMEOUT=2,3,6

local st              -- saved schedule state (logic.lua)
local level=0         -- story level, 0..3
local cue=0           -- seconds until the next warning cue
local warned=false    -- warning shown for this emission
local lastHour        -- detects waits and rests
local nightmareIn=NIGHTMARE_SECONDS
local dream           -- transient: {stage, t, overlay}

local function hour() return core.getGameTime()/3600 end
local function rng() return math.random() end
local function inZone() return L.isZoneCell(self.cell) end
local function say(key,args) ui.showMessage(text(key,args)) end
local function quest(id)
    local q=types.Player.quests(self)[id]
    return q and {started=q.started,finished=q.finished} or nil
end

local function forceWeather()
    -- The engine rerolls region weather; refresh it while the emission lasts.
    local ok,err=pcall(core.weather.changeWeather,L.ZONE_REGION,core.weather.records['Blight'])
    if not ok then print('[BrutalEmission] changeWeather failed: '..tostring(err)) end
end

local function payload(extra)
    local p={phase=st.phase,secondsToImpulse=L.secondsToImpulse(st),
        nextEmissionHour=(not st.ended) and st.nextHour or nil,inZone=inZone(),storyLevel=level,mode=settings.mode}
    for k,v in pairs(extra or {}) do p[k]=v end
    return p
end
local function broadcast()
    local p=payload()
    self:sendEvent('BrutalEmission_Phase',p)
    core.sendGlobalEvent('BrutalEmission_Phase',p)
end
local function syncGlobal() core.sendGlobalEvent('BrutalEmission_Phase',payload{sync=true}) end

local function exposure()
    local resist=types.Actor.activeEffects(self):getEffect(core.magic.EFFECT_TYPE.ResistBlightDisease)
    local helmet=types.Actor.getEquipment(self,types.Actor.EQUIPMENT_SLOT.Helmet)
    return L.protection(resist and resist.magnitude or 0,helmet~=nil)
end

-- Dreamer's Mark: plain attribute modifiers, reverted exactly on cure.
-- ponytail: not shown in the Active Effects list; a Spell record from
-- world.createRecord would show it, once its save persistence is verified.
local function markAttrs(sign)
    local attrs=types.Actor.stats.attributes
    for _,a in ipairs({'willpower','personality'}) do
        local stat=attrs[a](self)
        stat.modifier=stat.modifier+sign*st.mark[a]
    end
end
local function giveMark()
    if st.mark then st.mark.untilHour=hour()+L.MARK.hours;return end
    st.mark={willpower=L.MARK.willpower,personality=L.MARK.personality,untilHour=hour()+L.MARK.hours}
    markAttrs(-1)
end
local function clearMark(key)
    markAttrs(1)
    st.mark=nil
    say(key)
end

local function setOverlay(alpha)
    if not dream.overlay then
        dream.overlay=ui.create{layer='HUD',type=ui.TYPE.Image,props={resource=ui.texture{path='white'},
            relativeSize=util.vector2(1,1),color=util.color.rgb(0,0,0),alpha=alpha}}
    end
    dream.overlay.layout.props.alpha=alpha
    dream.overlay:update()
end
local function endDream()
    if dream and dream.overlay then dream.overlay:destroy() end
    dream=nil
end
local function updateDream(dt)
    dream.t=dream.t+dt
    if dream.stage=='out' then
        setOverlay(math.min(1,dream.t/FADE_OUT))
        if dream.t>=FADE_OUT then
            local p=self.position
            local anchor=L.wakeAnchor(level,{x=p.x,y=p.y},rng)
            core.sendGlobalEvent('BrutalEmission_Dream',{player=self.object,anchor=anchor.id,hours=L.dreamHours(rng)})
            dream.stage,dream.t='dark',0
        end
    elseif dream.stage=='dark' then
        -- No answer (global script missing): fade back where the player fell.
        if dream.t>=WOKE_TIMEOUT then dream.stage,dream.t='in',0 end
    else
        setOverlay(math.max(0,1-dream.t/FADE_IN))
        if dream.t>=FADE_IN then endDream() end
    end
end

local function impulseEnded()
    if not inZone() then return end
    local _,diseaseFactor=exposure()
    local health=types.Actor.stats.dynamic.health(self)
    local disease,taken=L.impulseEnd(settings,true,health.current,health.base,diseaseFactor,rng)
    local spells=types.Actor.spells(self)
    if disease and not spells[disease] then
        spells:add(disease)
        local rec=core.magic.spells.records[disease]
        say('diseaseCaught',{name=rec and rec.name or disease})
    end
    if taken and not dream then
        say('dreamTaken')
        dream={stage='out',t=0}
    end
end

local function cueWarning()
    ambient.playSound('rumble'..math.random(1,4))
    say('whisper'..math.random(1,WHISPERS))
end

local function onPhase(ev)
    if ev=='tick' then
        if not inZone() then return end
        local damageFactor=exposure()
        local health=types.Actor.stats.dynamic.health(self)
        local after=L.tickHealth(settings,true,health.current,health.base,damageFactor)
        if after~=health.current then health.current=after end
        ambient.playSound('Heart')
        return
    end
    if ev=='warning' then
        warned,cue=false,CUE_SECONDS
        forceWeather()
    elseif ev=='impulse' then
        forceWeather()
        if settings.affectsAlife then core.sendGlobalEvent('BrutalEmission_Impulse',{gameHour=hour()}) end
        if inZone() then ambient.playSound('volcano rumble');say('impulseStart') end
    elseif ev=='aftermath' then
        impulseEnded()
        if inZone() then say('aftermath') end
    end
    broadcast()
end

local function setLevel()
    level=L.storyLevel(quest)
    if level>=3 then st.ended=true end
end

local function init(saved)
    st=L.restore(saved,hour(),settings,rng)
    setLevel()
    lastHour=hour()
    syncGlobal()
end

local function onUpdate(dt)
    if dt<=0 or not st then return end
    local now=hour()
    if dream then updateDream(dt) end
    if st.mark then
        if now>=st.mark.untilHour then clearMark('markExpired')
        elseif L.curesMark(self.cell) then clearMark('markCured')
        else
            nightmareIn=nightmareIn-dt
            -- A wait or rest of an hour or more is a night of bad dreams.
            if nightmareIn<=0 or now-lastHour>=1 then
                nightmareIn=NIGHTMARE_SECONDS
                say('nightmare'..math.random(1,NIGHTMARES))
            end
        end
    end
    lastHour=now
    for _,ev in ipairs(L.step(st,dt,now,settings,rng)) do onPhase(ev) end
    if st.phase=='warning' or st.phase=='impulse' then
        cue=cue-dt
        if cue<=0 then
            cue=CUE_SECONDS
            forceWeather()
            if st.phase=='warning' and inZone() then cueWarning() end
        end
        if st.phase=='warning' and not warned and inZone() then
            warned=true
            say('warningStart')
            cueWarning()
        end
    end
end

return {
    interfaceName='BrutalEmission',
    interface={
        version=1,
        isActive=function() return st~=nil and st.phase~='idle' end,
        nextEmissionHour=function() return st and not st.ended and st.nextHour or nil end,
        isZoneCell=L.isZoneCell,
        phase=function() return st and st.phase or 'idle' end,
        secondsToImpulse=function() return st and L.secondsToImpulse(st) end,
        storyLevel=function() return level end,
        debugTrigger=function() if st and L.trigger(st,settings) then onPhase('warning') return true end return false end,
    },
    engineHandlers={
        onInit=function() init(nil) end,
        onLoad=function(data) endDream();init(data) end,
        onSave=function() return st end,
        onUpdate=onUpdate,
        onQuestUpdate=function() if st then setLevel() end end,
    },
    eventHandlers={
        BrutalEmission_Debug=function() if st and L.trigger(st,settings) then onPhase('warning') end end,
        BrutalEmission_Woke=function(e)
            local health=types.Actor.stats.dynamic.health(self)
            if e.kind=='ghostgate' then
                health.current=math.max(health.current,health.base*L.GHOSTGATE_HEAL)
                say('wokeGhostgate')
            else
                say('wokeCitadel')
            end
            giveMark()
            say('markGained')
            if dream then dream.stage,dream.t='in',0 end
        end,
    },
}
