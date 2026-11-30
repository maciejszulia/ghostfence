-- Red Mountain emission: pure rules. No openmw.* requires, so the host test
-- runner (scripts/data/emission_tests/run.lua) can load this file in luajit.
-- Every tuning number below is a playtest hypothesis, not a measured value.
local M={}
M.VERSION=1
M.ZONE_REGION='red mountain region'
M.PHASES={idle=true,warning=true,impulse=true,aftermath=true}
M.MODES={'dream','lethal','mild'}
M.DEFAULTS={
    enabled=true,
    mode='dream',
    intervalMinHours=36,
    intervalMaxHours=96,
    warningSeconds=120,
    damagePerSecondPct=6,
    dreamThresholdPct=25,
    diseaseChancePct=100,
    affectsAlife=true,
}
M.IMPULSE_SECONDS=15
M.AFTERMATH_SECONDS=60
-- A wait or rest that jumps past the start by more than this skips the warning.
M.MISSED_HOURS=1
M.HELMET_FACTOR=.85
-- Corprus is a main-quest disease and is never given by the emission.
M.BLIGHT_DISEASES={'ash woe blight','black-heart blight','chanthrax blight','ash-chancre'}
M.QUEST_END='c3_destroydagoth'
M.STORY_QUESTS={'a2_2_6thhouse','a2_6_incarnate'}
-- Chance that ash ghouls, not the Buoyant Armigers, find the dreamer.
M.CITADEL_WEIGHT={[0]=.25,[1]=.5,[2]=.75}
M.DREAM_HOURS_MIN=4
M.DREAM_HOURS_MAX=8
-- Health the Armigers restore at Ghostgate, as a fraction of base health.
M.GHOSTGATE_HEAL=.5
M.MARK={willpower=10,personality=10,hours=48}
M.MARK_CURE_CELLS={'temple','high fane'}

-- Wake points are the exterior arrival spots of interior exit doors, read
-- from Morrowind.esm (DODT of the door inside each cell). All are exteriors;
-- Ghostgate (2,4) is Ashlands, outside the zone.
M.GHOSTGATE={
    {id='ghostgate_dusk',kind='ghostgate',pos={19715,38795,1369},rotZ=3.142},
    {id='ghostgate_dawn',kind='ghostgate',pos={21772,38791,1322},rotZ=3.142},
}
M.CITADELS={
    {id='dagoth_ur',kind='citadel',pos={19432,70400,11880},rotZ=1.5},
    {id='endusal',kind='citadel',pos={14158,61236,12858},rotZ=4.683},
    {id='odrosal',kind='citadel',pos={26314,60728,11270},rotZ=3.142},
    {id='tureynulal',kind='citadel',pos={33527,74814,14975},rotZ=1.6},
    {id='vemynal',kind='citadel',pos={3181,87848,9398},rotZ=5.484},
}

local function clamp(v,lo,hi) return math.max(lo,math.min(hi,v)) end
local function num(v,default,lo,hi)
    if type(v)~='number' or v~=v or math.abs(v)==math.huge then return default end
    return clamp(math.floor(v),lo,hi)
end

-- Values come from player storage and can be anything; clamp to spec 7.2.
function M.validate(raw)
    raw=type(raw)=='table' and raw or {}
    local D=M.DEFAULTS
    local s={}
    s.enabled=raw.enabled~=false
    s.mode=D.mode
    for _,m in ipairs(M.MODES) do if raw.mode==m then s.mode=m end end
    s.intervalMinHours=num(raw.intervalMinHours,D.intervalMinHours,12,240)
    s.intervalMaxHours=math.max(s.intervalMinHours,num(raw.intervalMaxHours,D.intervalMaxHours,12,480))
    s.warningSeconds=num(raw.warningSeconds,D.warningSeconds,30,300)
    s.damagePerSecondPct=num(raw.damagePerSecondPct,D.damagePerSecondPct,0,20)
    s.dreamThresholdPct=num(raw.dreamThresholdPct,D.dreamThresholdPct,1,90)
    s.diseaseChancePct=num(raw.diseaseChancePct,D.diseaseChancePct,0,100)
    s.affectsAlife=raw.affectsAlife~=false
    return s
end

function M.isZoneCell(cell)
    return cell~=nil and cell.isExterior==true and type(cell.region)=='string'
        and cell.region:lower()==M.ZONE_REGION
end

-- quest(id) returns {started=bool, finished=bool} or nil.
function M.storyLevel(quest)
    local function q(id) return quest(id) or {} end
    if q(M.QUEST_END).finished then return 3 end
    if q(M.STORY_QUESTS[2]).started then return 2 end
    if q(M.STORY_QUESTS[1]).started then return 1 end
    return 0
end

function M.nextInterval(s,rng)
    return s.intervalMinHours+rng()*(s.intervalMaxHours-s.intervalMinHours)
end

function M.newState(hour,s,rng)
    return {version=M.VERSION,phase='idle',phaseLeft=0,tickAcc=0,ticks=0,
        nextHour=hour+M.nextInterval(s,rng),ended=false}
end

-- Unknown or broken saved state is replaced, never trusted.
function M.restore(saved,hour,s,rng)
    if type(saved)~='table' or saved.version~=M.VERSION or not M.PHASES[saved.phase]
        or type(saved.nextHour)~='number' or type(saved.phaseLeft)~='number' then
        return M.newState(hour,s,rng)
    end
    saved.tickAcc=tonumber(saved.tickAcc) or 0
    saved.ticks=tonumber(saved.ticks) or 0
    return saved
end

-- Manual start (debug hook, integration tests): begins the warning now.
function M.trigger(st,s)
    if st.ended or not s.enabled or st.phase~='idle' then return false end
    st.phase,st.phaseLeft,st.tickAcc,st.ticks='warning',s.warningSeconds,0,0
    return true
end

-- Advances the schedule by dt simulation seconds at game hour `hour`.
-- Returns an ordered list of events: 'warning', 'impulse', 'tick' (one per
-- second of impulse, exactly IMPULSE_SECONDS per emission), 'aftermath', 'idle'.
function M.step(st,dt,hour,s,rng)
    local ev={}
    if st.ended or not s.enabled then
        if st.phase~='idle' then st.phase='idle';ev[#ev+1]='idle' end
        -- Do not leave a stale start behind; re-enabling must not fire at once.
        if hour>=st.nextHour then st.nextHour=hour+M.nextInterval(s,rng) end
        return ev
    end
    if st.phase=='idle' then
        if hour<st.nextHour then return ev end
        if hour-st.nextHour>M.MISSED_HOURS then
            st.phase,st.phaseLeft='impulse',M.IMPULSE_SECONDS
        else
            st.phase,st.phaseLeft='warning',s.warningSeconds
        end
        st.tickAcc,st.ticks=0,0
        ev[#ev+1]=st.phase
        dt=0
    end
    -- A long frame may cross several phases; handle each boundary in order.
    while dt>0 or st.phaseLeft<=0 do
        if st.phase=='idle' then break end
        local used=math.min(dt,math.max(st.phaseLeft,0))
        st.phaseLeft=st.phaseLeft-used
        dt=dt-used
        if st.phase=='impulse' then
            st.tickAcc=st.tickAcc+used
            while st.tickAcc>=1 and st.ticks<M.IMPULSE_SECONDS do
                st.tickAcc=st.tickAcc-1;st.ticks=st.ticks+1;ev[#ev+1]='tick'
            end
        end
        if st.phaseLeft>0 then break end
        if st.phase=='warning' then
            st.phase,st.phaseLeft,st.tickAcc,st.ticks='impulse',M.IMPULSE_SECONDS,0,0
        elseif st.phase=='impulse' then
            for _=st.ticks+1,M.IMPULSE_SECONDS do ev[#ev+1]='tick' end
            st.ticks=M.IMPULSE_SECONDS
            st.phase,st.phaseLeft='aftermath',M.AFTERMATH_SECONDS
            st.nextHour=hour+M.nextInterval(s,rng)
        else
            st.phase,st.phaseLeft='idle',0
        end
        ev[#ev+1]=st.phase
    end
    return ev
end

function M.secondsToImpulse(st)
    if st.phase=='warning' then return math.max(0,st.phaseLeft) end
    if st.phase=='impulse' then return 0 end
    return nil
end

-- resist: Resist Blight Disease magnitude (percent). Returns the damage and
-- disease multipliers. The disease chance falls in full proportion; the
-- damage only up to RESIST_DAMAGE_CAP, because Divayth Fyr's cure gives the
-- player "blight disease immunity" (resist 100) halfway through the main
-- quest, and an uncapped resist would end the pulse exactly when the Sixth
-- House grows.
M.RESIST_DAMAGE_CAP=.5
function M.protection(resist,hasHelmet)
    local r=clamp(tonumber(resist) or 0,0,100)/100
    return (1-math.min(r,M.RESIST_DAMAGE_CAP))*(hasHelmet and M.HELMET_FACTOR or 1),1-r
end

function M.tickDamage(s,baseHealth,damageFactor)
    if s.mode=='mild' then return 0 end
    return baseHealth*s.damagePerSecondPct/100*damageFactor
end

-- New health after one tick. Dream mode never takes health below 1.
function M.applyDamage(mode,current,damage)
    if mode=='mild' or damage<=0 then return current end
    local after=current-damage
    if mode=='dream' and after<1 then return math.min(current,1) end
    return after
end

function M.rollDisease(s,diseaseFactor,rng)
    if rng()>=s.diseaseChancePct/100*diseaseFactor then return nil end
    return M.BLIGHT_DISEASES[math.min(#M.BLIGHT_DISEASES,1+math.floor(rng()*#M.BLIGHT_DISEASES))]
end

function M.isTaken(s,health,baseHealth,exposed)
    return s.mode=='dream' and exposed and health<baseHealth*s.dreamThresholdPct/100
end

-- One second of impulse. Shelter (exposed=false) means no change at all.
function M.tickHealth(s,exposed,current,baseHealth,damageFactor)
    if not exposed then return current end
    return M.applyDamage(s.mode,current,M.tickDamage(s,baseHealth,damageFactor))
end

-- End of the impulse: disease id (or nil) and whether the Dream takes the player.
function M.impulseEnd(s,exposed,health,baseHealth,diseaseFactor,rng)
    if not exposed then return nil,false end
    return M.rollDisease(s,diseaseFactor,rng),M.isTaken(s,health,baseHealth,true)
end

-- pos: the player's position ({x=,y=}). Returns an exterior wake point.
function M.wakeAnchor(level,pos,rng)
    local list=M.GHOSTGATE
    if rng()<(M.CITADEL_WEIGHT[level] or 0) then list=M.CITADELS end
    if list==M.GHOSTGATE then return list[1+math.floor(rng()*#list)%#list] end
    local best,bestD
    for _,a in ipairs(list) do
        local dx,dy=a.pos[1]-pos.x,a.pos[2]-pos.y
        local d=dx*dx+dy*dy
        if not bestD or d<bestD then best,bestD=a,d end
    end
    return best
end

function M.dreamHours(rng)
    return M.DREAM_HOURS_MIN+rng()*(M.DREAM_HOURS_MAX-M.DREAM_HOURS_MIN)
end

function M.curesMark(cell)
    if not cell or cell.isExterior then return false end
    local name=type(cell.name)=='string' and cell.name:lower() or ''
    for _,k in ipairs(M.MARK_CURE_CELLS) do
        if name:find(k,1,true) then return true end
    end
    return false
end

return M
