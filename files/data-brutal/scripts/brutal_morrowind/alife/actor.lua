-- A-Life actor (CUSTOM, attached by alife/global.lua with addScript). Applies the orders of the
-- global bridge when the actor is not fighting, re-targets fights against enemy A-Life squads,
-- sets the fight value from the squad's stance to the player and reports activity and death.
local self = require('openmw.self')
local core = require('openmw.core')
local types = require('openmw.types')
local nearby = require('openmw.nearby')
local I = require('openmw.interfaces')

local ENEMY_RANGE = 4000 -- PLACEHOLDER: enemies farther than this are ignored
local st = {}
local enemies = {} -- GameObjects of the enemy squad; not saved (the bridge re-sends them)
local accum = 0

local function report(name, extra)
    local e = { actor = self.object, squad = st.squad, member = st.member }
    for k, v in pairs(extra or {}) do e[k] = v end
    core.sendGlobalEvent(name, e)
end

-- Stance to the player (Sim.squadPlayerHostility): -2 attacks on sight, -1 keeps the record's
-- own fight value, 0 and +1 never start a fight with the player.
local function applyStance()
    local fight = types.Actor.stats.ai.fight(self)
    if st.stance == -2 then fight.base = 100
    elseif st.stance ~= nil and st.stance >= 0 then fight.base = 0 end
end

-- Combat targets of every Combat package, not only the active one: AiCombat pushes temporary
-- packages (internal travel, type 'Unknown' in Lua) on top of itself while it fights.
local function combatTargets()
    local alive = {}
    for _, t in ipairs(I.AI.getTargets('Combat')) do
        if t:isValid() and not types.Actor.isDead(t) then alive[#alive + 1] = t end
    end
    return alive
end

local function nearestEnemy()
    local best, bestD
    for _, e in ipairs(enemies) do
        if e:isValid() and not types.Actor.isDead(e) and e.cell and e.cell:isInSameSpace(self) then
            local d = (e.position - self.position):length()
            if d <= ENEMY_RANGE and (bestD == nil or d < bestD) then best, bestD = e, d end
        end
    end
    return best
end

local function tick()
    if types.Actor.isDead(self) then
        if not st.died then
            st.died = true
            report('BrutalAlife_MemberDied')
        end
        return
    end
    local targets = combatTargets()
    local fightingPlayer = false
    for _, t in ipairs(targets) do fightingPlayer = fightingPlayer or types.Player.objectIsInstance(t) end
    if fightingPlayer ~= (st.playerFight == true) then
        st.playerFight = fightingPlayer
        report('BrutalAlife_PlayerFight', { fighting = fightingPlayer })
    end
    if #targets > 0 then
        st.applied = false -- the Combat package replaced the order; re-apply it afterwards
        return
    end
    local enemy = nearestEnemy()
    if enemy then
        I.AI.startPackage({ type = 'Combat', target = enemy })
        st.applied = false
        return
    end
    enemies = {}
    if st.order and not st.applied then
        st.applied = true
        I.AI.startPackage(st.order)
    end
end

return {
    engineHandlers = {
        onInit = function(data)
            data = data or {}
            st = { squad = data.squad, member = data.member, stance = data.stance }
        end,
        onSave = function() return st end,
        onLoad = function(saved) st = saved or {}; st.applied = false end,
        onActive = function()
            if not st.snapped then
                st.snapped = true
                applyStance()
                local pos = nearby.findNearestNavMeshPosition(self.position,
                    { agentBounds = types.Actor.getPathfindingAgentBounds(self) })
                if pos and (pos - self.position):length() > 32 then report('BrutalAlife_Snap', { pos = pos }) end
            end
            report('BrutalAlife_ActorActive')
        end,
        onInactive = function() report('BrutalAlife_ActorInactive') end,
        onUpdate = function(dt)
            accum = accum + dt
            if accum < 1 then return end
            accum = 0
            tick()
        end,
    },
    eventHandlers = {
        BrutalAlife_Order = function(order)
            if type(order) ~= 'table' then return end
            st.order, st.applied = order, false
        end,
        BrutalAlife_Engage = function(e)
            if type(e) == 'table' and type(e.enemies) == 'table' then enemies = e.enemies end
        end,
    },
}
