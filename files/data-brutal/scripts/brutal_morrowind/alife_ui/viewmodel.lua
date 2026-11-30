-- Pure view-model of the Outlander's Ledger and the Red Mountain sign (HUD).
-- No openmw.* requires: the PLAYER/GLOBAL scripts pass in the interfaces,
-- positions, the game hour and a translate function tr(key, args).
-- Every interface call is protected, so a missing or failing A-Life bridge or
-- emission module shows "no data" instead of a Lua error.
local Data = require('scripts.brutal_morrowind.alife.sim.data')
local Sim = require('scripts.brutal_morrowind.alife.sim.sim')

local M = {}

M.CELL = Data.constants.cellSize or 8192
M.FACTIONS = Data.factions
-- [PLACEHOLDER] distance bands in game units (1 exterior cell = 8192 units).
M.DIST_VERY_CLOSE, M.DIST_CLOSE, M.DIST_FAR = 1024, 4096, 12288
M.SEARCH_RADIUS_CELLS = 2 -- [PLACEHOLDER] "nearby" = the 5x5 cells around the player
M.MAX_SQUADS, M.MAX_RUMORS = 8, 6

local DIRECTIONS = { 'dirN', 'dirNE', 'dirE', 'dirSE', 'dirS', 'dirSW', 'dirW', 'dirNW' }
local RELATIONS = { [-2] = 'relHostile', [-1] = 'relWary', [0] = 'relIndifferent', [1] = 'relFriendly' }
local NODES = {}
for _, n in ipairs(Data.nodes) do NODES[n.id] = n end

-- Calls f(...) and returns its first result; nil when f is missing or raises.
function M.try(f, warn, name, ...)
    if type(f) ~= 'function' then return nil end
    local ok, result = pcall(f, ...)
    if ok then return result end
    if warn then warn(name, result) end
    return nil
end

-- Snapshot data crosses an event boundary: keep only strings and finite numbers.
local function str(v) if v == nil then return nil end return tostring(v) end
local function num(v)
    v = tonumber(v)
    if v and v == v and math.abs(v) ~= math.huge then return v end
    return nil
end

function M.humanize(id)
    if type(id) ~= 'string' or id == '' then return '?' end
    return (id:gsub('[_%-]+', ' '):gsub('(%a)([%w\']*)', function(a, b) return a:upper() .. b end))
end

-- Translation with a readable fallback: OpenMW l10n returns the key itself when missing.
local function name(tr, key, id)
    local text = tr(key)
    if text == key then return M.humanize(id) end
    return text
end
function M.factionName(tr, key) return name(tr, 'faction' .. tostring(key), tostring(key)) end
function M.squadName(tr, kind) return name(tr, 'squad_' .. tostring(kind), tostring(kind)) end

-- Node id from data.lua -> cell name; unnamed wild nodes -> "the <region> wilds".
function M.placeName(nodeId, tr)
    local n = NODES[nodeId]
    if not n then return nodeId and M.humanize(nodeId) or tr('placeUnknown') end
    if n.cell and n.cell ~= '(unnamed)' then return n.cell end
    return tr('placeWilds', { region = n.region })
end

-- Compass point from (dx, dy); Morrowind world +Y is north, +X is east.
function M.directionKey(dx, dy)
    if dx == 0 and dy == 0 then return 'dirHere' end
    local angle = math.deg((math.atan2 or math.atan)(dx, dy)) % 360
    return DIRECTIONS[math.floor((angle + 22.5) / 45) % 8 + 1]
end

function M.distanceKey(d)
    if d <= M.DIST_VERY_CLOSE then return 'distVeryClose' end
    if d <= M.DIST_CLOSE then return 'distClose' end
    if d <= M.DIST_FAR then return 'distFar' end
    return 'distVeryFar'
end

function M.relationKey(value) return RELATIONS[value] or 'relUnknown' end

function M.formatClock(seconds)
    seconds = math.max(0, math.ceil(seconds))
    return string.format('%d:%02d', math.floor(seconds / 60), seconds % 60)
end

-- Stance of every A-Life faction to the player (Sim.playerHostility), from the
-- player's vanilla faction ranks {['imperial legion'] = 2, ...}. nil on failure.
function M.playerRelations(ranks, warn)
    return M.try(Sim.playerHostility, warn, 'playerHostility', Data, ranks)
end

-- Stance of one squad type to the player; nil for an unknown type or no relations.
function M.squadStance(typeId, relations)
    if not (relations and Data.squadTypes[typeId]) then return nil end
    return Sim.squadPlayerHostility(Data, typeId, relations)
end

-- Normalises one squad descriptor from module (b); nil when it has no usable position.
local function squad(s, gx, gy)
    if type(s) ~= 'table' then return nil end
    local x, y = num(s.x), num(s.y)
    if not (x and y) and gx and gy then x, y = (gx + .5) * M.CELL, (gy + .5) * M.CELL end
    if not (x and y) then return nil end
    return { id = str(s.id), type = str(s.type), faction = str(s.faction), x = x, y = y, alive = num(s.alive) }
end

local EVENT_FIELDS = { 'kind', 'a', 'b', 'winner', 'fled', 'aFaction', 'aType', 'bFaction', 'bType',
    'node', 'from', 'to', 'type', 'faction', 'cause' }

-- Reads module (b) (I.BrutalAlife). Squads: the proposed squadsNear(x, y, radius),
-- else the specified getSquadAt(gx, gy) over the cells around the player.
-- Rumours: the proposed recentEvents(limit), sim events stamped with `hour`.
function M.readAlife(A, px, py, warn)
    if type(A) ~= 'table' then return { available = false } end
    local result = { available = true, squads = {} }
    local list = M.try(A.squadsNear, warn, 'squadsNear', px, py, M.SEARCH_RADIUS_CELLS)
    if type(list) == 'table' then
        for _, s in ipairs(list) do result.squads[#result.squads + 1] = squad(s) end
    elseif type(A.getSquadAt) == 'function' then
        local cx, cy = math.floor(px / M.CELL), math.floor(py / M.CELL)
        local seen = {}
        for gx = cx - M.SEARCH_RADIUS_CELLS, cx + M.SEARCH_RADIUS_CELLS do
            for gy = cy - M.SEARCH_RADIUS_CELLS, cy + M.SEARCH_RADIUS_CELLS do
                local got = M.try(A.getSquadAt, warn, 'getSquadAt', gx, gy)
                -- The spec leaves the shape open: a single squad or a list of squads.
                if type(got) == 'table' and (got.faction or got.type) then got = { got } end
                for _, s in ipairs(type(got) == 'table' and got or {}) do
                    local row = squad(s, gx, gy)
                    local key = row and (row.id or (gx .. ',' .. gy .. ',' .. tostring(row.type)))
                    if row and not seen[key] then seen[key] = true; result.squads[#result.squads + 1] = row end
                end
            end
        end
    else
        result.squads = nil
    end
    local events = M.try(A.recentEvents, warn, 'recentEvents', M.MAX_RUMORS * 2)
    if type(events) == 'table' then
        result.events = {}
        for _, e in ipairs(events) do
            if type(e) == 'table' then
                local copy = { hour = num(e.hour) }
                for _, k in ipairs(EVENT_FIELDS) do copy[k] = str(e[k]) end
                result.events[#result.events + 1] = copy
            end
        end
    end
    return result
end

-- Reads module (c) (I.BrutalEmission). The phase event is the fallback phase source.
function M.readEmission(E, cell, hourNow, eventPhase, warn)
    if type(E) ~= 'table' then
        return { available = false, phase = eventPhase }
    end
    local phase = str(M.try(E.phase, warn, 'phase'))
    -- The event phase is only a fallback for a module without phase(): it never
    -- reports the return to idle, so it must not override an idle interface.
    if phase == nil and type(E.phase) ~= 'function' then phase = eventPhase end
    local nextHour = num(M.try(E.nextEmissionHour, warn, 'nextEmissionHour'))
    return {
        available = true,
        active = M.try(E.isActive, warn, 'isActive') == true,
        phase = phase,
        secondsToImpulse = num(M.try(E.secondsToImpulse, warn, 'secondsToImpulse')),
        hoursToNext = nextHour and hourNow and math.max(0, nextHour - hourNow) or nil,
        inZone = cell ~= nil and M.try(E.isZoneCell, warn, 'isZoneCell', cell) == true,
    }
end

local function emissionRunning(em)
    return em.active or em.phase == 'warning' or em.phase == 'impulse' or em.phase == 'aftermath'
end

local function phaseLine(em, tr)
    if em.phase == 'warning' then
        if em.secondsToImpulse then return tr('hudWarningCountdown', { time = M.formatClock(em.secondsToImpulse) }) end
        return tr('hudWarning')
    elseif em.phase == 'impulse' then return tr('hudImpulse')
    elseif em.phase == 'aftermath' then return tr('hudAftermath')
    end
    return tr('hudQuiet')
end

-- HUD lines, or nil when the sign must stay hidden (outside the zone and no emission).
-- em.sheltered comes from the player script (interior and not QuasiExterior).
function M.hudLines(em, tr)
    if type(em) ~= 'table' or not (em.inZone or emissionRunning(em)) then return nil end
    local lines = { { text = tr(em.inZone and 'hudZone' or 'hudZoneFar'), header = true }, { text = phaseLine(em, tr) } }
    if em.inZone and (em.phase == 'warning' or em.phase == 'impulse') then
        lines[#lines + 1] = { text = tr(em.sheltered and 'hudSheltered' or 'hudSeekShelter'), alert = not em.sheltered }
    end
    return lines
end

function M.emissionSummary(em, tr)
    if type(em) ~= 'table' or (not em.available and not em.phase) then return tr('emissionNoData') end
    if emissionRunning(em) or not em.hoursToNext then return phaseLine(em, tr) end
    return tr('emissionNext', { hours = math.max(1, math.floor(em.hoursToNext + .5)) })
end

function M.squadRows(squads, px, py, tr, relations, limit)
    local rows = {}
    for _, s in ipairs(squads or {}) do
        local dx, dy = s.x - px, s.y - py
        local d = math.sqrt(dx * dx + dy * dy)
        rows[#rows + 1] = { d = d, id = tostring(s.id or ''), faction = M.factionName(tr, s.faction),
            squad = M.squadName(tr, s.type), direction = tr(M.directionKey(dx, dy)), distance = tr(M.distanceKey(d)),
            stance = M.squadStance(s.type, relations) }
    end
    -- Nearest first; the id keeps the order stable between refreshes.
    table.sort(rows, function(a, b) if a.d ~= b.d then return a.d < b.d end return a.id < b.id end)
    for i = #rows, (limit or M.MAX_SQUADS) + 1, -1 do rows[i] = nil end
    return rows
end

function M.relationRows(relations, tr)
    local rows = {}
    for _, key in ipairs(M.FACTIONS) do
        local value = relations and relations[key]
        rows[#rows + 1] = { key = key, faction = M.factionName(tr, key), label = tr(M.relationKey(value)), value = value }
    end
    return rows
end

-- Rumour text for one sim event (kinds of Sim: fight, ownerChanged, squadSpawned,
-- squadDied); nil for other kinds. Fight events need aFaction/bFaction from module (b),
-- because Sim stores only squad ids (a, b, winner, fled).
function M.rumorText(e, tr)
    if type(e) ~= 'table' then return nil end
    local args = { place = e.node and M.placeName(e.node, tr) or nil }
    if e.kind == 'fight' then
        if e.node then args.where = tr('whereNear', { place = args.place })
        elseif e.from and e.to then
            args.where = tr('whereRoad', { from = M.placeName(e.from, tr), to = M.placeName(e.to, tr) })
        else args.where = tr('whereUnknown') end
        if not (e.aFaction and e.bFaction) then return tr('rumorFightUnknown', args) end
        args.faction, args.other = M.factionName(tr, e.aFaction), M.factionName(tr, e.bFaction)
        local function side(id) return id == e.a and args.faction or (id == e.b and args.other) or nil end
        if e.fled and side(e.fled) then args.fled = side(e.fled); return tr('rumorFightFled', args) end
        if e.winner and side(e.winner) then args.winner = side(e.winner); return tr('rumorFightWon', args) end
        return tr('rumorFight', args)
    end
    args.place = args.place or tr('placeUnknown')
    if e.kind == 'ownerChanged' then
        args.faction = M.factionName(tr, e.to)
        if e.from then args.other = M.factionName(tr, e.from); return tr('rumorOwnerTaken', args) end
        return tr('rumorOwnerChanged', args)
    elseif e.kind == 'squadSpawned' then
        args.squad = M.squadName(tr, e.type)
        return tr('rumorSquadSpawned', args)
    elseif e.kind == 'squadDied' then
        args.squad = M.squadName(tr, e.type)
        if e.cause == 'emission' then return tr('rumorSquadDiedStorm', args) end
        return tr(e.node and 'rumorSquadDiedAt' or 'rumorSquadDied', args)
    end
    return nil
end

function M.ageText(hours, tr)
    if not hours then return '' end
    if hours < 1 then return tr('ageNow') end
    if hours < 24 then return tr('ageHours', { hours = math.floor(hours) }) end
    return tr('ageDays', { days = math.floor(hours / 24) })
end

-- Newest first, at most `limit` rumours.
function M.rumorRows(events, hourNow, tr, limit)
    local list = {}
    for i, e in ipairs(events or {}) do list[#list + 1] = { e = e, i = i } end
    table.sort(list, function(a, b)
        local ha, hb = a.e.hour or -math.huge, b.e.hour or -math.huge
        if ha ~= hb then return ha > hb end
        return a.i > b.i
    end)
    local rows = {}
    for _, item in ipairs(list) do
        local text = M.rumorText(item.e, tr)
        if text then
            local age = item.e.hour and hourNow and math.max(0, hourNow - item.e.hour) or nil
            rows[#rows + 1] = { text = text, age = M.ageText(age, tr) }
            if #rows >= (limit or M.MAX_RUMORS) then break end
        end
    end
    return rows
end

-- Whole window content. snapshot = {alife = readAlife(...), relations = playerRelations(...),
-- emission = readEmission(...)}.
function M.window(snapshot, px, py, hourNow, tr)
    snapshot = snapshot or {}
    local alife = snapshot.alife or { available = false }
    local relations = snapshot.relations
    local view = { emission = M.emissionSummary(snapshot.emission, tr) }
    if not alife.available or not alife.squads then
        view.squadsNote = tr('noData')
    else
        view.squads = M.squadRows(alife.squads, px, py, tr, relations)
        if #view.squads == 0 then view.squadsNote = tr('squadsNone') end
    end
    if relations then view.relations = M.relationRows(relations, tr) else view.relationsNote = tr('noData') end
    if not alife.events then
        view.rumorsNote = tr('noData')
    else
        view.rumors = M.rumorRows(alife.events, hourNow, tr)
        if #view.rumors == 0 then view.rumorsNote = tr('rumorsNone') end
    end
    return view
end

return M
