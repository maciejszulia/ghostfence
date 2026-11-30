-- A-Life online bridge (GLOBAL): drives the offline simulation, turns squads near the player
-- into real actors and back, reports online deaths and positions to the simulation, cleans up
-- corpses, saves and loads the whole A-Life state and exposes I.BrutalAlife.
-- Spec: ALIFE_SPEC sections 4 and 6 (quest safety Q1-Q6).
local core = require('openmw.core')
local world = require('openmw.world')
local types = require('openmw.types')
local util = require('openmw.util')
local storage = require('openmw.storage')
local I = require('openmw.interfaces')
local Sim = require('scripts.brutal_morrowind.alife.sim.sim')
local Data = require('scripts.brutal_morrowind.alife.sim.data')

local ACTOR_SCRIPT = 'scripts/brutal_morrowind/alife/actor.lua'
local GUARD_SCRIPT = 'scripts/brutal_morrowind/alife/guard.lua'
local GROUP = 'SettingsBrutalAlife'
local STATE_VERSION = 1

-- Tuning values (spec 4.x); every one is a PLACEHOLDER until a playtest confirms it.
local UPDATE_PERIOD = 1 -- s of simulation time between bridge updates
local SPAWN_MIN_DIST = 3000 -- an actor never appears closer than this to the player
local OFFLINE_COOLDOWN = 30 -- s before a squad that went offline may spawn again
local TELEPORT_SAFE_DIST, TELEPORT_SAFE_TIME = 4000, 20 -- no hostile spawn near a teleport landing
local CORPSE_HOURS = 72 -- game hours before an A-Life corpse in an inactive cell is removed
local ENGAGE_DIST = 2500 -- leaders of 2 hostile online squads closer than this start fighting
local TRAVEL_STEP = 2500 -- a new Travel order every 2500 units; AiTravel ignores targets > 7168 away
local ARRIVE_DIST = 500 -- leader this close to the next node = squad arrived
local WANDER_DIST = 500
local MEMBER_SPACING = 120
local MAX_EVENTS = 50 -- rumour buffer for the UI
local JUMP_HOURS = 1 -- a game-hour jump larger than this in 1 update = wait, rest or travel

local DEFAULTS = {
    enabled = true, density = 'medium', online = true, maxOnlineActors = 24,
    factionsHuman = true, factionsWildlife = true, sixthHouse = true, debugLog = false,
}
local DENSITIES = { 'low', 'medium', 'high' }
local HUMAN = { LEG = true, RED = true, HLA = true, TEL = true, TMP = true, ASH = true, CAM = true,
    SMG = true, SLV = true, BAN = true, CAR = true }

local CELL = Data.constants.cellSize
local NODES = {}
for _, n in ipairs(Data.nodes) do NODES[n.id] = n end

-- Online actor ids, readable by guard.lua in any actor (Q5); not saved.
local runtime = storage.globalSection('BrutalAlifeRuntime')
runtime:setLifeTime(storage.LIFE_TIME.Temporary)

local settingsSection = storage.globalSection(GROUP)
pcall(function()
    local L = 'BrutalAlife'
    local function s(key, renderer, argument)
        return { key = key, renderer = renderer, argument = argument, name = key, description = key .. 'Description',
            default = DEFAULTS[key] }
    end
    I.Settings.registerGroup { key = GROUP, page = 'BrutalMorrowind', l10n = L, name = 'GroupName',
        description = 'GroupDescription', permanentStorage = true, settings = {
            s('enabled', 'checkbox'),
            s('density', 'select', { l10n = L, items = DENSITIES }),
            s('online', 'checkbox'),
            s('maxOnlineActors', 'number', { integer = true, min = 8, max = 48 }),
            s('factionsHuman', 'checkbox'),
            s('factionsWildlife', 'checkbox'),
            s('sixthHouse', 'checkbox'),
            s('debugLog', 'checkbox'),
        } }
end)

local function setting(key)
    local v, d = settingsSection:get(key), DEFAULTS[key]
    if type(v) ~= type(d) then return d end
    if key == 'density' then
        for _, x in ipairs(DENSITIES) do if x == v then return v end end
        return d
    end
    if key == 'maxOnlineActors' then return math.max(8, math.min(48, math.floor(v))) end
    return v
end

-- State ------------------------------------------------------------------------------------

local sim -- Sim instance
local records = {} -- draft key -> generated record id
local online = {} -- squad id -> { members = {[i] = GameObject}, inactive = {}, orders = key }
local corpses = {} -- { obj = GameObject, hour = number }
local events = {} -- newest last, at most MAX_EVENTS
local cooldown = {} -- squad id -> simulation time when it may spawn again (not saved)
local engaged = {} -- 'a|b' -> true while 2 online squads fight (not saved)
local safe -- { pos, untilTime } after a player teleport (not saved)
local lastHour, accum, goHomeDone, actorsKey = nil, 0, false, nil
local storyChecked = -1

local function player() return world.players[1] end
local function hourNow() return world.getGameTime() / 3600 end
local function grid(x, y) return math.floor(x / CELL), math.floor(y / CELL) end
local function cheb(ax, ay, bx, by) return math.max(math.abs(ax - bx), math.abs(ay - by)) end
local function valid(o) return o ~= nil and o:isValid() and o.count > 0 end

local function log(fmt, ...)
    if setting('debugLog') then print('[BrutalAlife] ' .. string.format(fmt, ...)) end
end

local function pushEvents(list)
    local h = sim and sim.s.hour or hourNow()
    for _, e in ipairs(list or {}) do
        e.hour = e.hour or h
        events[#events + 1] = e
        log('%s %s', e.kind, tostring(e.node or e.id or ''))
    end
    while #events > MAX_EVENTS do table.remove(events, 1) end
end

local function factionsOption()
    local h, w, x = setting('factionsHuman'), setting('factionsWildlife'), setting('sixthHouse')
    if h and w and x then return nil end
    local t = {}
    for _, f in ipairs(Data.factions) do
        t[f] = (HUMAN[f] and h) or (f == 'WLD' and w) or (f == 'SIX' and x) or false
    end
    return t
end

-- Player ranks for Sim.playerHostility; expelled memberships are left out (sim.lua:886).
local function playerRanks(p)
    local ranks = {}
    for _, id in ipairs(types.NPC.getFactions(p)) do
        if not types.NPC.isExpelled(p, id) then ranks[id] = types.NPC.getFactionRank(p, id) end
    end
    return ranks
end

local function questState(p, id)
    local q = types.Player.quests(p)[id]
    return q and q.started or false, q and q.finished or false
end

-- Story level (spec 3.7) and quest locks (Q2) from the player's journal.
local function updateStory(p)
    local level = 0
    for _, s in ipairs(Data.storyLevels) do
        local started, finished = questState(p, s.quest)
        if (s.when == 'started' and started) or (s.when == 'finished' and finished) then
            level = math.max(level, s.level)
        end
    end
    sim:setStoryLevel(level)
    local locks = {}
    for _, lock in ipairs(Data.questLocks) do
        local started, finished = questState(p, lock.quest)
        if started and not finished then locks[#locks + 1] = lock.quest end
    end
    sim:setQuestLocks(locks)
end

-- Records ----------------------------------------------------------------------------------

-- One generated NPC record per draft key, cached in the save (spec 4.3).
local function recordFor(key)
    local draft = Data.drafts[key]
    if not draft then return key end
    local id = records[key]
    if id and types.NPC.records[id] then return id end
    local tpl = types.NPC.records[draft.template]
    if not tpl then return nil end
    id = world.createRecord(types.NPC.createRecordDraft({ template = tpl, name = draft.name })).id
    records[key] = id
    goHomeDone = false
    return id
end

local function registerGoHome()
    if goHomeDone then return end
    goHomeDone = true
    local G = I.GoHome
    if not (G and G.RegisterActorBlacklist) then return end
    local ids = {}
    for _, id in pairs(records) do ids[#ids + 1] = id end
    -- ponytail: only generated drafts; vanilla-id members (guards) are not blacklisted, because
    -- the blacklist is per record id and would also cover vanilla NPCs.
    if #ids > 0 then pcall(G.RegisterActorBlacklist, ids) end
end

-- Online set for the guard script (Q5) ------------------------------------------------------

local function publishActors()
    local set, keys = {}, {}
    for _, o in pairs(online) do
        for _, a in pairs(o.members) do
            if valid(a) then set[a.id] = true; keys[#keys + 1] = a.id end
        end
    end
    table.sort(keys)
    local key = table.concat(keys, ',')
    if key ~= actorsKey then
        actorsKey = key
        runtime:set('actors', set)
    end
end

local function guardNeeded(a)
    if types.Player.objectIsInstance(a) or a:hasScript(ACTOR_SCRIPT) or a:hasScript(GUARD_SCRIPT) then return false end
    local rec = a.type.record(a)
    return rec.isEssential or (rec.mwscript ~= nil and rec.mwscript ~= '')
end

local function attachGuard(a)
    if (types.NPC.objectIsInstance(a) or types.Creature.objectIsInstance(a)) and guardNeeded(a) then
        a:addScript(GUARD_SCRIPT)
    end
end

-- Spawn and despawn ------------------------------------------------------------------------

local function aliveMembers(sq)
    local n = 0
    for _, m in ipairs(sq.members) do if m.alive then n = n + 1 end end
    return n
end

local function onlineActorCount()
    local n = 0
    for _, o in pairs(online) do
        for _, a in pairs(o.members) do if valid(a) then n = n + 1 end end
    end
    return n
end

local function leader(o)
    local best
    for i, a in pairs(o.members) do
        if valid(a) and (best == nil or i < best) then best = i end
    end
    return best and o.members[best] or nil
end

local function goOffline(id, why)
    local o = online[id]
    if not o then return end
    for _, a in pairs(o.members) do
        if valid(a) and not types.Actor.isDead(a) then a:remove() end
    end
    online[id] = nil
    sim:setOnline(id, false)
    cooldown[id] = core.getSimulationTime() + OFFLINE_COOLDOWN
    log('squad %d offline (%s)', id, why)
end

local function despawnAll(why)
    for id in pairs(online) do goOffline(id, why) end
    engaged = {}
end

local function terrainZ(x, y, z, cell)
    local ok, h = pcall(core.land.getHeightAt, util.vector3(x, y, z), cell)
    return ok and type(h) == 'number' and h or z
end

-- Position where squad sq may appear, or nil (spec 4.2: at least SPAWN_MIN_DIST from the
-- player; an edge squad is moved back along its edge, a node squad waits).
local function spawnPoint(sq, ppos, pgx, pgy)
    local x, y, z = sim:squadPosition(sq.id)
    local function ok(px, py)
        local gx, gy = grid(px, py)
        return cheb(gx, gy, pgx, pgy) <= 1 and (util.vector2(px - ppos.x, py - ppos.y)):length() >= SPAWN_MIN_DIST
    end
    if ok(x, y) then return x, y, z end
    if sq.node then return nil end
    local a, b = NODES[sq.from], NODES[sq.to]
    local len = (util.vector2(b.x - a.x, b.y - a.y)):length()
    local t = sq.progress
    while t > 0 do
        t = math.max(0, t - 500 / len)
        local px, py = a.x + t * (b.x - a.x), a.y + t * (b.y - a.y)
        if ok(px, py) then return px, py, a.z + t * (b.z - a.z), t end
    end
    return nil
end

-- Q2: hostile squads do not appear at nodes of an active quest lock.
local function lockedHostile(sq)
    local nodeId = sq.node or sq.to
    if not sim._locked[nodeId] then return false end
    return Data.relations[sq.faction][sim.s.nodes[nodeId].owner] <= -1
end

local function goOnline(sq, x, y, z, p, stanceTable)
    local stance = Sim.squadPlayerHostility(Data, sq.type, stanceTable)
    local o = { members = {}, inactive = {} }
    local n, cell = 0, p.cell
    for i, m in ipairs(sq.members) do
        if m.alive then
            local recordId = recordFor(m.recordKey)
            if recordId then
                local angle = i * 2.399963229728653
                local px, py = x + MEMBER_SPACING * math.cos(angle), y + MEMBER_SPACING * math.sin(angle)
                local pz = math.max(z, terrainZ(px, py, z, cell)) + 50
                local a = world.createObject(recordId)
                a:addScript(ACTOR_SCRIPT, { squad = sq.id, member = i, stance = stance })
                a:teleport('', util.vector3(px, py, pz), { onGround = true })
                o.members[i] = a
                n = n + 1
            end
        end
    end
    if n == 0 then return end
    online[sq.id] = o
    sim:setOnline(sq.id, true)
    for _, a in ipairs(world.activeActors) do attachGuard(a) end
    log('squad %d (%s) online with %d actors', sq.id, sq.type, n)
end

local function trySpawns(p)
    if not setting('online') or not p.cell.isExterior then return end
    local ppos = p.position
    local pgx, pgy = grid(ppos.x, ppos.y)
    local now = core.getSimulationTime()
    local candidates = {}
    for _, id in ipairs(sim:squadsInGrid(pgx, pgy, 1)) do
        local sq = sim:squad(id)
        if not online[id] and not lockedHostile(sq) then
            local x, y = sim:squadPosition(id)
            local sgx, sgy = grid(x, y)
            if (cooldown[id] or 0) <= now or (sgx == pgx and sgy == pgy) then
                candidates[#candidates + 1] = { sq = sq, d = (util.vector2(x - ppos.x, y - ppos.y)):length() }
            end
        end
    end
    if #candidates == 0 then return end
    table.sort(candidates, function(a, b) if a.d ~= b.d then return a.d < b.d end return a.sq.id < b.sq.id end)
    local budget = setting('maxOnlineActors') - onlineActorCount()
    local stances = Sim.playerHostility(Data, playerRanks(p))
    for _, c in ipairs(candidates) do
        local sq = c.sq
        local need = aliveMembers(sq)
        if need > budget then break end
        local x, y, z, t = spawnPoint(sq, ppos, pgx, pgy)
        local hostile = Sim.squadPlayerHostility(Data, sq.type, stances) <= -2
        if x and hostile and safe and now < safe.untilTime
            and (util.vector2(x - safe.pos.x, y - safe.pos.y)):length() < TELEPORT_SAFE_DIST then
            x = nil
        end
        if x then
            if t then
                local a, b = NODES[sq.from], NODES[sq.to]
                sim:reportPosition(sq.id, a.x + t * (b.x - a.x), a.y + t * (b.y - a.y))
            end
            goOnline(sq, x, y, z, p, stances)
            budget = budget - need
        end
    end
end

-- Orders, positions and fights of online squads ------------------------------------------------

local function sendOrder(o, sq, p)
    local key, pkg
    if sq.node then
        key, pkg = 'w:' .. sq.node, { type = 'Wander', distance = WANDER_DIST }
    elseif sq.dwell ~= 0 then
        key, pkg = 'wa:' .. sq.from .. '>' .. sq.to, { type = 'Wander', distance = WANDER_DIST }
    else
        local a, b = NODES[sq.from], NODES[sq.to]
        local len = math.max(1, (util.vector2(b.x - a.x, b.y - a.y)):length())
        local step = math.floor(sq.progress * len / TRAVEL_STEP)
        local t = math.min(1, (step + 2) * TRAVEL_STEP / len)
        key = 't:' .. sq.from .. '>' .. sq.to .. ':' .. step
        local x, y = a.x + t * (b.x - a.x), a.y + t * (b.y - a.y)
        pkg = { type = 'Travel', x = x, y = y, z = terrainZ(x, y, a.z + t * (b.z - a.z), p.cell) }
    end
    if o.orders == key then return end
    o.orders = key
    for i, a in pairs(o.members) do
        if valid(a) then
            local order = { type = pkg.type, distance = pkg.distance }
            if pkg.type == 'Travel' then
                local angle = i * 2.399963229728653
                order.destPosition = util.vector3(pkg.x + MEMBER_SPACING * math.cos(angle),
                    pkg.y + MEMBER_SPACING * math.sin(angle), pkg.z)
            end
            a:sendEvent('BrutalAlife_Order', order)
        end
    end
end

local function updateOnline(p)
    local exterior = p.cell.isExterior
    local ppos = p.position
    local pgx, pgy = grid(ppos.x, ppos.y)
    for id, o in pairs(online) do
        local sq = sim:squad(id)
        local lead = leader(o)
        if not sq or not lead then
            -- The squad died out, or its actors were lost (load, cell reset).
            for _, a in pairs(o.members) do if valid(a) and not types.Actor.isDead(a) then a:remove() end end
            online[id] = nil
            if sq then sim:setOnline(id, false) end
        elseif not exterior then
            goOffline(id, 'interior')
        else
            local lx, ly = lead.position.x, lead.position.y
            local gx, gy = grid(lx, ly)
            local allInactive = true
            for i, a in pairs(o.members) do
                if valid(a) and not o.inactive[i] then allInactive = false end
            end
            if allInactive then
                goOffline(id, 'inactive')
            elseif cheb(gx, gy, pgx, pgy) >= 2 and not o.playerFight then
                goOffline(id, 'far')
            else
                if not sq.node then
                    local b = NODES[sq.to]
                    if (util.vector2(b.x - lx, b.y - ly)):length() <= ARRIVE_DIST then
                        sim:reportPosition(id, b.x, b.y)
                    else
                        sim:reportPosition(id, lx, ly)
                    end
                end
                sendOrder(o, sq, p)
            end
        end
    end
    for _, sq in ipairs(sim.s.squads) do
        if sq.online and not online[sq.id] then sim:setOnline(sq.id, false) end
    end
end

-- Q3: Combat packages only between hostile online A-Life squads (actor.lua keeps re-targeting).
local function updateFights()
    local ids = {}
    for id in pairs(online) do ids[#ids + 1] = id end
    table.sort(ids)
    local now = {}
    for i = 1, #ids do
        for j = i + 1, #ids do
            local a, b = sim:squad(ids[i]), sim:squad(ids[j])
            local oa, ob = online[ids[i]], online[ids[j]]
            local la, lb = oa and leader(oa), ob and leader(ob)
            if a and b and la and lb and not sim._locked[a.node or ''] and not sim._locked[b.node or '']
                and sim:_hostile(a, b) and (la.position - lb.position):length() <= ENGAGE_DIST then
                local key = ids[i] .. '|' .. ids[j]
                now[key] = true
                if not engaged[key] then
                    local function list(o)
                        local t = {}
                        for _, x in pairs(o.members) do if valid(x) and not types.Actor.isDead(x) then t[#t + 1] = x end end
                        return t
                    end
                    local ea, eb = list(ob), list(oa)
                    for _, x in pairs(oa.members) do if valid(x) then x:sendEvent('BrutalAlife_Engage', { enemies = ea }) end end
                    for _, x in pairs(ob.members) do if valid(x) then x:sendEvent('BrutalAlife_Engage', { enemies = eb }) end end
                    log('online fight %s', key)
                    pushEvents({ { kind = 'onlineFight', a = a.id, b = b.id, aFaction = a.faction, aType = a.type,
                        bFaction = b.faction, bType = b.type, node = a.node } })
                end
            end
        end
    end
    engaged = now
end

local function cleanCorpses(p, h)
    local keep = {}
    local pgx, pgy = grid(p.position.x, p.position.y)
    for _, c in ipairs(corpses) do
        if valid(c.obj) and c.obj.cell then
            local far = not p.cell.isExterior or not c.obj.cell.isExterior
                or cheb(pgx, pgy, grid(c.obj.position.x, c.obj.position.y)) >= 2
            if h - c.hour >= CORPSE_HOURS and far then
                c.obj:remove()
            else
                keep[#keep + 1] = c
            end
        end
    end
    corpses = keep
end

-- Driver ---------------------------------------------------------------------------------

local function newSim()
    local seed = math.floor(world.getGameTime()) % 2147483647 + 1
    sim = Sim.new(Data, seed, hourNow(), { density = setting('density'), factions = factionsOption() })
end

local function applySettings()
    sim.s.density = setting('density')
    sim.s.factions = factionsOption()
end

local function update(dt)
    if not sim then newSim() end
    accum = accum + dt
    if accum < UPDATE_PERIOD then return end
    accum = 0
    local p = player()
    if not p then return end
    if not setting('enabled') then
        if next(online) then despawnAll('disabled') end
        publishActors()
        return
    end
    registerGoHome()
    applySettings()
    local h = hourNow()
    if lastHour and h - lastHour > JUMP_HOURS then despawnAll('time jump') end
    lastHour = h
    local storyHour = math.floor(h)
    if storyHour ~= storyChecked then
        storyChecked = storyHour
        updateStory(p)
    end
    pushEvents((sim:advanceTo(h)))
    if not setting('online') then
        if next(online) then despawnAll('online off') end
    else
        updateOnline(p)
        trySpawns(p)
        updateFights()
    end
    cleanCorpses(p, h)
    publishActors()
end

-- Events from actor.lua; every field is checked against the online table (trust boundary).
local function member(e)
    if type(e) ~= 'table' or type(e.squad) ~= 'number' or type(e.member) ~= 'number' then return nil end
    local o = online[e.squad]
    if o and e.actor and o.members[e.member] == e.actor then return o end
    return nil
end

local function onActorActive(e)
    local o = member(e)
    if o then
        o.inactive[e.member] = nil
        publishActors() -- before the actor can strike anyone (Q5)
        return
    end
    -- An actor whose squad is gone (save from another state, reseed): remove it.
    if type(e) == 'table' and valid(e.actor) and e.actor:hasScript(ACTOR_SCRIPT) and not types.Actor.isDead(e.actor) then
        e.actor:remove()
    end
end

local function onMemberDied(e)
    local o = member(e)
    if not o then return end
    o.members[e.member] = nil
    corpses[#corpses + 1] = { obj = e.actor, hour = hourNow() }
    local died = sim:reportMemberDied(e.squad, e.member)
    if died[1] and died[1].kind == 'squadDied' then online[e.squad] = nil end
    pushEvents(died)
end

local function squadInfo(sq)
    local x, y = sim:squadPosition(sq.id)
    local o = online[sq.id]
    local lead = o and leader(o)
    if lead then x, y = lead.position.x, lead.position.y end
    return { id = sq.id, type = sq.type, faction = sq.faction, x = x, y = y, alive = aliveMembers(sq),
        online = o ~= nil, node = sq.node, goal = sq.goal, goalNode = sq.goalNode }
end

local function squadsNear(x, y, radiusCells)
    if not sim or type(x) ~= 'number' or type(y) ~= 'number' then return {} end
    local gx, gy = grid(x, y)
    local out = {}
    for _, id in ipairs(sim:squadsInGrid(gx, gy, math.max(0, math.floor(tonumber(radiusCells) or 1)))) do
        out[#out + 1] = squadInfo(sim:squad(id))
    end
    return out
end

local function copyEvent(e)
    local t = {}
    for k, v in pairs(e) do t[k] = v end
    return t
end

return {
    interfaceName = 'BrutalAlife',
    interface = {
        version = 1,
        -- true when obj is an actor spawned by A-Life.
        isAlifeActor = function(obj)
            return obj ~= nil and obj:isValid() and obj:hasScript(ACTOR_SCRIPT)
        end,
        -- List of squads whose position is in exterior cell (gx, gy): same rows as squadsNear.
        getSquadAt = function(gx, gy) return squadsNear((gx + 0.5) * CELL, (gy + 0.5) * CELL, 0) end,
        -- Squads within radiusCells (Chebyshev, in exterior cells) of world point (x, y):
        -- { {id, type, faction, x, y, alive, online, node, goal, goalNode}, ... }.
        squadsNear = squadsNear,
        -- Last `limit` simulation events, oldest first; each has `hour` (game hours) and `kind`
        -- ('fight' with aFaction/aType/bFaction/bType, 'ownerChanged', 'squadSpawned', 'squadDied').
        recentEvents = function(limit)
            limit = math.max(0, math.floor(tonumber(limit) or MAX_EVENTS))
            local out = {}
            for i = math.max(1, #events - limit + 1), #events do out[#out + 1] = copyEvent(events[i]) end
            return out
        end,
        -- Debug and integration tests.
        spawnSquad = function(typeId, nodeId)
            if not sim then newSim() end
            local id, ev = sim:spawnSquad(typeId, nodeId)
            pushEvents(ev)
            return id
        end,
        -- squadsNear row of squad `id` plus `actors` (its online GameObjects), or nil.
        getSquad = function(id)
            local sq = sim and sim:squad(id)
            if not sq then return nil end
            local info = squadInfo(sq)
            info.actors = {}
            for _, a in pairs((online[id] or {}).members or {}) do info.actors[#info.actors + 1] = a end
            return info
        end,
        onlineActorCount = onlineActorCount,
        recordCount = function()
            local n = 0
            for _ in pairs(records) do n = n + 1 end
            return n
        end,
        stateForTest = function() return sim and sim:serialize() end,
    },
    engineHandlers = {
        onInit = function() newSim() end,
        onSave = function()
            return { version = STATE_VERSION, sim = sim and sim:serialize(), records = records, online = online,
                corpses = corpses, events = events }
        end,
        onLoad = function(saved)
            sim = nil
            if type(saved) == 'table' and saved.version == STATE_VERSION and saved.sim then
                local s, err = Sim.deserialize(Data, saved.sim)
                if not s then print('[BrutalAlife] ' .. tostring(err) .. '; reseeding') end
                sim = s
            elseif saved ~= nil then
                print('[BrutalAlife] unknown A-Life save version; reseeding')
            end
            if sim then
                records = type(saved.records) == 'table' and saved.records or {}
                online = type(saved.online) == 'table' and saved.online or {}
                corpses = type(saved.corpses) == 'table' and saved.corpses or {}
                events = type(saved.events) == 'table' and saved.events or {}
                for id, o in pairs(online) do
                    if type(o) ~= 'table' or type(o.members) ~= 'table' then online[id] = nil
                    else o.inactive, o.orders = {}, nil end
                end
            else
                records, online, corpses, events = {}, {}, {}, {}
                newSim()
            end
            lastHour, cooldown, engaged, goHomeDone, actorsKey, storyChecked = nil, {}, {}, false, nil, -1
        end,
        onUpdate = update,
        onActorActive = function(a)
            if next(online) and a:isValid() then attachGuard(a) end
        end,
    },
    eventHandlers = {
        BrutalAlife_ActorActive = onActorActive,
        BrutalAlife_ActorInactive = function(e)
            local o = member(e)
            if o then o.inactive[e.member] = true end
        end,
        BrutalAlife_MemberDied = onMemberDied,
        BrutalAlife_PlayerFight = function(e)
            local o = member(e)
            if o then o.playerFight = e.fighting == true or nil end
        end,
        BrutalAlife_Snap = function(e)
            -- Navmesh snap from actor.lua: only small corrections of A-Life actors are accepted.
            local o = member(e)
            if o and valid(e.actor) and e.pos and (e.pos - e.actor.position):length() < 1000 then
                e.actor:teleport(e.actor.cell, e.pos)
            end
        end,
        BrutalAlife_PlayerTeleported = function(e)
            local p = player()
            if p and type(e) == 'table' and e.player == p then
                safe = { pos = p.position, untilTime = core.getSimulationTime() + TELEPORT_SAFE_TIME }
            end
        end,
        BrutalEmission_Impulse = function()
            if sim and setting('enabled') then pushEvents(sim:applyEmission()) end
        end,
    },
}
