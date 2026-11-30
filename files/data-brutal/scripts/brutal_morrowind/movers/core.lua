-- Living world movers: pure core (module M1). No openmw.* requires, so the host test
-- runner (scripts/data/movers_tests/run.lua) loads this file in luajit.
--
-- INTERFACE (module M2 and later modules use it; change it only together with them)
-- Units: world units; t = game time in seconds (core.getGameTime()); angles in radians.
--
-- C.CELL_SIZE = 8192; C.YAW_LOOKAHEAD = 256 (units).
-- C.route(def) -> route
--     def: one entry of movers/routes.lua {id, kind, from, to, draft?, points = {{x, y, z}, ...}}.
--     Returns a new table {id, kind, from, to, draft, points, cum, length}; cum[i] is the arc
--     length at points[i]. Errors when def has fewer than 2 points or zero length.
-- C.index(defs) -> {[id] = route} for the whole routes.lua list. Errors on a duplicate id.
-- C.poseAt(route, s) -> x, y, z, yaw
--     s: arc length from route.from, clamped to [0, route.length]. The position moves linearly
--     along the polyline, so it stays on the segments that gen_routes.py validated. yaw =
--     atan2(dx, dy) of the chord from poseAt(s - YAW_LOOKAHEAD) to poseAt(s + YAW_LOOKAHEAD):
--     0 = facing +Y (north), pi/2 = facing +X (east). Position and yaw are continuous in s.
-- C.schedule(route, opts) -> sched (plain data, safe to store in a save)
--     opts.speed  units per game second, > 0 (required)
--     opts.dwell  game seconds docked at each end, >= 0 (default 0)
--     opts.depart game second of one departure from route.from (default 0)
--     opts.align  optional, > 0: the period is rounded up to a multiple of align
--                 (86400 = the same departure hour every day)
--     sched = {route, from, to, length, speed, travel, dwell, depart, period}, travel = length/speed.
--     One cycle from depart: [0, T) 'out' (from -> to), [T, T+D) 'at_to', [T+D, 2T+D) 'back'
--     (to -> from), [2T+D, period) 'at_from'. Errors on invalid opts.
-- C.state(sched, t) -> phase, s, reverse
--     Deterministic for every t (also t < depart). s = arc length from route.from;
--     reverse = true in 'back' and 'at_from' (the mover faces route.from).
-- C.poseAtTime(sched, route, t) -> x, y, z, yaw, phase   (yaw + pi when reverse)
-- C.nextDeparture(sched, t, stop) -> first game second >= t of a departure from stop
--     (stop = sched.from or sched.to). Errors on another stop.
-- C.cellOf(x, y) -> gx, gy   (exterior grid cell of a world position)
-- C.newMover(id, sched) -> {id = id, sched = sched, materialised = false}
-- C.plan(movers, routes, t, px, py, opts) -> spawn, despawn
--     movers: array of newMover tables; routes: C.index result; px, py: player world
--     position, nil when the player is in an interior (every mover de-materialises).
--     opts.radius (default 1): a mover is wanted when the Chebyshev distance between its
--     cell and the player cell is <= radius (rule of Sim:squadsInGrid, alife/sim/sim.lua).
--     opts.cap (default 3): at most cap movers materialised, nearest to (px, py) first,
--     equal distance by id. plan() sets mover.materialised and returns the movers that
--     must be spawned and the movers that must be removed, each sorted by id.
local C = {}
C.CELL_SIZE = 8192
C.YAW_LOOKAHEAD = 256

local atan2 = math.atan2 or math.atan
local floor, max, min, abs, pi = math.floor, math.max, math.min, math.abs, math.pi

function C.route(def)
    local pts = def.points
    if type(pts) ~= 'table' or #pts < 2 then error('route ' .. tostring(def.id) .. ': fewer than 2 points') end
    local cum = { 0 }
    for i = 2, #pts do
        local a, b = pts[i - 1], pts[i]
        cum[i] = cum[i - 1] + math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2 + (b[3] - a[3]) ^ 2)
    end
    if cum[#pts] <= 0 then error('route ' .. tostring(def.id) .. ': zero length') end
    return { id = def.id, kind = def.kind, from = def.from, to = def.to, draft = def.draft,
        points = pts, cum = cum, length = cum[#pts] }
end

function C.index(defs)
    local out = {}
    for _, def in ipairs(defs) do
        if out[def.id] then error('duplicate route id ' .. tostring(def.id)) end
        out[def.id] = C.route(def)
    end
    return out
end

local function position(r, s)
    s = min(max(s, 0), r.length)
    local cum, lo, hi = r.cum, 1, #r.cum
    while hi - lo > 1 do -- binary search: cum[lo] <= s <= cum[hi]
        local mid = floor((lo + hi) / 2)
        if cum[mid] <= s then lo = mid else hi = mid end
    end
    local a, b = r.points[lo], r.points[hi]
    local f = (s - cum[lo]) / (cum[hi] - cum[lo])
    if f ~= f then f = 0 end -- duplicate points: zero-length segment
    return a[1] + f * (b[1] - a[1]), a[2] + f * (b[2] - a[2]), a[3] + f * (b[3] - a[3])
end

function C.poseAt(r, s)
    local x, y, z = position(r, s)
    local ax, ay = position(r, s - C.YAW_LOOKAHEAD)
    local bx, by = position(r, s + C.YAW_LOOKAHEAD)
    return x, y, z, atan2(bx - ax, by - ay)
end

local function positive(v, name)
    if type(v) ~= 'number' or not (v > 0) or v == math.huge then error('schedule: ' .. name .. ' must be a number > 0') end
end

function C.schedule(r, opts)
    opts = opts or {}
    positive(opts.speed, 'speed')
    local dwell, depart = opts.dwell or 0, opts.depart or 0
    if type(dwell) ~= 'number' or not (dwell >= 0) or dwell == math.huge then error('schedule: dwell must be a number >= 0') end
    if type(depart) ~= 'number' or depart ~= depart or abs(depart) == math.huge then error('schedule: depart must be a finite number') end
    local travel = r.length / opts.speed
    local period = 2 * (travel + dwell)
    if opts.align ~= nil then
        positive(opts.align, 'align')
        period = math.ceil(period / opts.align) * opts.align
    end
    return { route = r.id, from = r.from, to = r.to, length = r.length, speed = opts.speed,
        travel = travel, dwell = dwell, depart = depart, period = period }
end

function C.state(sched, t)
    local u = (t - sched.depart) % sched.period
    local T, D = sched.travel, sched.dwell
    if u < T then return 'out', u * sched.speed, false end
    if u < T + D then return 'at_to', sched.length, false end
    if u < 2 * T + D then return 'back', sched.length - (u - T - D) * sched.speed, true end
    return 'at_from', 0, true
end

function C.poseAtTime(sched, r, t)
    local phase, s, reverse = C.state(sched, t)
    local x, y, z, yaw = C.poseAt(r, s)
    if reverse then yaw = yaw > 0 and yaw - pi or yaw + pi end
    return x, y, z, yaw, phase
end

function C.nextDeparture(sched, t, stop)
    local offset
    if stop == sched.from then offset = 0
    elseif stop == sched.to then offset = sched.travel + sched.dwell
    else error('nextDeparture: ' .. tostring(stop) .. ' is not a stop of ' .. tostring(sched.route)) end
    local first = sched.depart + offset
    return first + math.ceil((t - first) / sched.period) * sched.period
end

function C.cellOf(x, y)
    return floor(x / C.CELL_SIZE), floor(y / C.CELL_SIZE)
end

function C.newMover(id, sched)
    return { id = id, sched = sched, materialised = false }
end

local function byId(a, b) return a.id < b.id end

function C.plan(movers, routes, t, px, py, opts)
    opts = opts or {}
    local radius, cap = opts.radius or 1, opts.cap or 3
    local wanted = {}
    if px ~= nil and py ~= nil then
        local gx, gy = C.cellOf(px, py)
        local near = {}
        for _, m in ipairs(movers) do
            local r = routes[m.sched.route]
            if not r then error('mover ' .. tostring(m.id) .. ': unknown route ' .. tostring(m.sched.route)) end
            local x, y = C.poseAtTime(m.sched, r, t)
            local cx, cy = C.cellOf(x, y)
            if max(abs(cx - gx), abs(cy - gy)) <= radius then
                near[#near + 1] = { m = m, d = (x - px) ^ 2 + (y - py) ^ 2, id = m.id }
            end
        end
        table.sort(near, function(a, b) if a.d ~= b.d then return a.d < b.d end return a.id < b.id end)
        for i = 1, min(cap, #near) do wanted[near[i].m] = true end
    end
    local spawn, despawn = {}, {}
    for _, m in ipairs(movers) do
        local want = wanted[m] == true
        if want ~= m.materialised then
            m.materialised = want
            if want then spawn[#spawn + 1] = m else despawn[#despawn + 1] = m end
        end
    end
    table.sort(spawn, byId)
    table.sort(despawn, byId)
    return spawn, despawn
end

return C
