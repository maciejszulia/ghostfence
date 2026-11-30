-- In-game tests of the A-Life online bridge (spec 8.2 acceptance). Needs Morrowind.esm.
-- Run headless (never on the owner's display):
--   xvfb-run -a "$OPENMW_BINARY_DIR/brutalmorrowind" --replace=config \
--       --config scripts/data/alife_game_tests --data "$MORROWIND_DATA_DIR" --user-data <tmp> --no-grab
local testing = require('testing_util')
local core = require('openmw.core')
local world = require('openmw.world')
local types = require('openmw.types')
local util = require('openmw.util')
local storage = require('openmw.storage')
local I = require('openmw.interfaces')

local GUARD = 'scripts/brutal_morrowind/alife/guard.lua'
local settings = storage.globalSection('SettingsBrutalAlife')
local memo = storage.globalSection('BrutalAlifeTest')
memo:setLifeTime(storage.LIFE_TIME.GameSession)

-- Moonmoth Legion Fort cell (-1,-3), 5.9k units from the node anchor: the player shares the
-- squad's cell, so the 30 s offline cooldown does not apply, and the 3000-unit rule holds.
local HOME = util.vector3(-1000, -23500, 2000)
local FAR = util.vector3(5 * 8192 + 4000, -23500, 2000)

local function p() return world.players[1] end

local function waitUntil(cond, seconds)
    local limit = core.getSimulationTime() + seconds
    while not cond() do
        if core.getSimulationTime() > limit then return false end
        coroutine.yield()
    end
    return true
end

local function goTo(pos)
    p():teleport('', pos, { onGround = true })
    coroutine.yield()
    coroutine.yield()
end

local function squad(id) return I.BrutalAlife.getSquad(id) end

local function liveActors(id)
    local n = 0
    for _, a in ipairs((squad(id) or {}).actors or {}) do
        if a:isValid() and a.count > 0 and a.enabled and not types.Actor.isDead(a) then n = n + 1 end
    end
    return n
end

local function dump(v)
    if type(v) ~= 'table' then
        return type(v) == 'number' and string.format('%.17g', v) or tostring(v)
    end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b)
        if type(a) == type(b) then return a < b end
        return type(a) < type(b)
    end)
    local parts = {}
    for _, k in ipairs(keys) do parts[#parts + 1] = dump(k) .. '=' .. dump(v[k]) end
    return '{' .. table.concat(parts, ',') .. '}'
end

-- Saved state without the online flag and the progress of squads near the player: actors keep
-- walking between the save and the check, the bridge reports their positions every second,
-- and a squad near the player may spawn or despawn between the 2 snapshots.
local function stateText(near)
    local s = I.BrutalAlife.stateForTest()
    for _, sq in ipairs(s.squads) do
        if near[sq.id] then sq.progress, sq.online = nil, nil end
    end
    return dump(s)
end

local function nearIds()
    local ids = {}
    for _, sq in ipairs(I.BrutalAlife.squadsNear(p().position.x, p().position.y, 2)) do ids[sq.id] = true end
    return ids
end

local patrol

testing.registerGlobalTest('[alife] setup', function()
    testing.expect(I.BrutalAlife ~= nil, 'I.BrutalAlife exists')
    print('[alife test] god mode:', pcall(function()
        local debug = require('openmw.debug')
        if not debug.isGodMode() then debug.toggleGodMode() end
        return debug.isGodMode()
    end))
    settings:set('maxOnlineActors', 48)
    settings:set('debugLog', true)
    goTo(HOME)
    testing.expect(p().cell.isExterior, 'player outdoors')
end)

testing.registerGlobalTest('[alife] spawn', function()
    patrol = I.BrutalAlife.spawnSquad('legion_patrol', 'moonmoth_fort')
    testing.expect(patrol ~= nil, 'squad injected')
    testing.expect(waitUntil(function() return liveActors(patrol) > 0 end, 5), 'actors appear within 5 s')
    for _, a in ipairs(squad(patrol).actors) do
        testing.expect(I.BrutalAlife.isAlifeActor(a), 'isAlifeActor')
        testing.expectGreaterOrEqual((a.position - p().position):length(), 2500, 'no spawn in the player\'s face')
    end
end)

testing.registerGlobalTest('[alife] death', function()
    local before = squad(patrol).alive
    local victim = squad(patrol).actors[1]
    victim:sendEvent('ModifyStat', { stat = 'health', amount = -100000 })
    testing.expect(waitUntil(function() return squad(patrol) == nil or squad(patrol).alive == before - 1 end, 5),
        'alive count drops by 1')
    testing.expect(waitUntil(function() return types.Actor.isDead(victim) end, 1), 'victim is dead')
end)

testing.registerGlobalTest('[alife] despawn', function()
    local alive = squad(patrol).alive
    goTo(FAR)
    testing.expect(waitUntil(function() return not squad(patrol).online end, 5), 'squad offline within 5 s')
    testing.expectEqual(liveActors(patrol), 0, 'no live actors of the squad')
    testing.expectEqual(squad(patrol).alive, alive, 'alive count unchanged')
end)

testing.registerGlobalTest('[alife] interior', function()
    goTo(HOME)
    testing.expect(waitUntil(function() return squad(patrol).online end, 5), 'squad back online')
    p():teleport('Seyda Neen, Census and Excise Office', util.vector3(0, 0, 0))
    testing.expect(waitUntil(function() return I.BrutalAlife.onlineActorCount() == 0 end, 5), '0 A-Life actors')
    goTo(HOME)
end)

testing.registerGlobalTest('[alife] quest guard', function()
    testing.expect(waitUntil(function() return liveActors(patrol) > 0 end, 5), 'patrol online')
    local attacker = squad(patrol).actors[1]
    local rec = world.createRecord(types.NPC.createRecordDraft({
        template = types.NPC.records['imperial guard'], name = 'Quest Test NPC', isEssential = true }))
    local npc = world.createObject(rec.id)
    npc:teleport('', p().position + util.vector3(200, 0, 0), { onGround = true })
    testing.expect(waitUntil(function() return npc:hasScript(GUARD) end, 3), 'guard attached to essential NPC')
    local health = types.Actor.stats.dynamic.health(npc).current
    npc:sendEvent('Hit', { attacker = attacker, successful = true, sourceType = 'melee', strength = 1,
        damage = { health = 50 } })
    waitUntil(function() return false end, 1)
    testing.expectEqual(types.Actor.stats.dynamic.health(npc).current, health, 'no damage from an A-Life attacker')
    npc:remove()
end)

testing.registerGlobalTest('[alife] online fight', function()
    -- Q3 path: 2 hostile online squads get Combat packages against each other's members only.
    -- ponytail: checks that the fight starts, not that it ends; see the bridge report (open problem).
    local bandits = I.BrutalAlife.spawnSquad('bandit_gang', 'moonmoth_fort')
    testing.expect(waitUntil(function() return liveActors(bandits) > 0 end, 5), 'bandits online')
    testing.expect(waitUntil(function()
        for _, e in ipairs(I.BrutalAlife.recentEvents(50)) do
            if e.kind == 'onlineFight' and ((e.a == bandits and e.b == patrol) or (e.a == patrol and e.b == bandits)) then
                return true
            end
        end
        return false
    end, 10), 'online fight between the bandits and the patrol')
end)

testing.registerGlobalTest('[alife] record cache', function()
    local caravan = I.BrutalAlife.spawnSquad('caravan', 'moonmoth_fort')
    for _ = 1, 20 do
        settings:set('online', false)
        testing.expect(waitUntil(function() return not squad(caravan).online end, 5), 'caravan offline')
        settings:set('online', true)
        testing.expect(waitUntil(function() return squad(caravan).online end, 5), 'caravan online')
    end
    local drafts = 0
    for _ in pairs(require('scripts.brutal_morrowind.alife.sim.data').drafts) do drafts = drafts + 1 end
    testing.expectLessOrEqual(I.BrutalAlife.recordCount(), drafts, 'generated records')
end)

testing.registerGlobalTest('[alife] disabled', function()
    settings:set('enabled', false)
    testing.expect(waitUntil(function() return I.BrutalAlife.onlineActorCount() == 0 end, 5), '0 A-Life actors')
    settings:set('enabled', true)
    testing.expect(waitUntil(function() return I.BrutalAlife.onlineActorCount() > 0 end, 5), 'back online')
end)

testing.registerGlobalTest('[alife] time jump', function()
    local hour = I.BrutalAlife.stateForTest().hour
    world.advanceTime(48)
    testing.expect(waitUntil(function() return I.BrutalAlife.stateForTest().hour >= hour + 47 end, 3), 'sim hour advanced')
    testing.expect(waitUntil(function() return I.BrutalAlife.onlineActorCount() > 0 end, 5), 'squads online again')
end)

testing.registerGlobalTest('[alife] save - prepare', function()
    patrol = I.BrutalAlife.spawnSquad('legion_patrol', 'moonmoth_fort')
    testing.expect(waitUntil(function() return liveActors(patrol) > 0 end, 5), 'patrol online')
    local near = nearIds()
    memo:set('near', near)
    memo:set('state', stateText(near))
    memo:set('alive', liveActors(patrol))
    memo:set('patrol', patrol)
end)

testing.registerGlobalTest('[alife] save - verify', function()
    patrol = memo:get('patrol')
    testing.expectEqual(liveActors(patrol), memo:get('alive'), 'actors kept after load')
    testing.expectEqual(stateText(memo:getCopy('near')), memo:get('state'), 'A-Life state after load')
end)

return {
    engineHandlers = { onUpdate = testing.updateGlobal },
    eventHandlers = testing.globalEventHandlers,
}
