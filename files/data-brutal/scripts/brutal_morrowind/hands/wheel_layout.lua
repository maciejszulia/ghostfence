-- Pure model of the Twin-Hand Wheel (spec 3.2 option A): wedges, lists, focus,
-- favourites and presets. No openmw.*: tested by scripts/data/hands_tests/run.lua.
-- Entry: {kind='item'|'enchant'|'use'|'spell'|'power'|'empty', id, name, detail, wedge, obj?}.
local M = {}

-- Clockwise from the top, as drawn in spec 3.2.
M.WEDGES = { 'favourites', 'weapons', 'shields', 'items', 'spells', 'powers' }
M.MAX_FAVOURITES = 8
M.PRESETS = 4
M.STICK_DEAD_ZONE = 0.6 -- [PLACEHOLDER] right stick deflection that picks a wedge

function M.key(e) return e.kind .. ':' .. tostring(e.id) end

-- Saved form of an entry: kind and id only (no game objects in saves).
function M.ref(e) return e and { kind = e.kind, id = e.id } or nil end

local function before(a, b)
    if (a.kind == 'empty') ~= (b.kind == 'empty') then return a.kind == 'empty' end
    if a.name ~= b.name then return a.name < b.name end
    return M.key(a) < M.key(b)
end

-- Lists per wedge; the favourites wedge lists pinned entries the player still has.
function M.build(entries, favourites)
    local lists, byKey = {}, {}
    for _, w in ipairs(M.WEDGES) do lists[w] = {} end
    for _, e in ipairs(entries) do
        local list = lists[e.wedge]
        if list then list[#list + 1] = e end
        byKey[M.key(e)] = byKey[M.key(e)] or e
    end
    for w, list in pairs(lists) do
        if w ~= 'favourites' then table.sort(list, before) end
    end
    for _, f in ipairs(favourites) do
        local e = byKey[M.key(f)]
        if e then lists.favourites[#lists.favourites + 1] = e end
    end
    return lists, byKey
end

function M.wrap(i, n)
    if n < 1 then return 1 end
    return (i - 1) % n + 1
end

function M.clamp(i, n)
    if n < 1 then return 1 end
    return math.max(1, math.min(n, i))
end

-- Wedge index under a stick deflection (y < 0 is up, as SDL reports), nil inside the dead zone.
function M.wedgeAt(x, y, deadZone)
    deadZone = deadZone or M.STICK_DEAD_ZONE
    if x * x + y * y < deadZone * deadZone then return nil end
    local angle = math.deg(math.atan2(x, -y)) % 360
    return math.floor((angle + 30) / 60) % #M.WEDGES + 1
end

-- First row of a scrolled window of `rows` rows that keeps `focus` visible.
function M.windowStart(focus, count, rows)
    return math.max(1, math.min(focus - math.floor(rows / 2), count - rows + 1))
end

-- Pin or unpin. Returns 'added', 'removed' or 'full'.
function M.toggleFavourite(favourites, e)
    local key = M.key(e)
    for i, f in ipairs(favourites) do
        if M.key(f) == key then
            table.remove(favourites, i)
            return 'removed'
        end
    end
    if #favourites >= M.MAX_FAVOURITES then return 'full' end
    favourites[#favourites + 1] = M.ref(e)
    return 'added'
end

-- Preset of the current hands (state.lua views). A locked left hand stores nothing.
function M.capture(eq, hands)
    local function item(v) return v and { kind = 'item', id = v.id } or nil end
    local p = { right = M.ref(hands.right) or item(eq.right) }
    if hands.right or not (eq.right and eq.right.twoHanded) then
        p.left = M.ref(hands.left) or item(eq.left)
    end
    return p
end

-- Saved data from an older or damaged save: keep only well-formed entries.
function M.sanitize(data)
    local function entry(e)
        if type(e) == 'table' and type(e.kind) == 'string' and type(e.id) == 'string' then return M.ref(e) end
    end
    local out = { hands = {}, presets = {}, favourites = {} }
    data = type(data) == 'table' and data or {}
    local h = type(data.hands) == 'table' and data.hands or {}
    for _, side in ipairs({ 'left', 'right' }) do
        local e = entry(h[side])
        if e and (e.kind == 'spell' or e.kind == 'enchant') then out.hands[side] = e end
    end
    local p = type(data.presets) == 'table' and data.presets or {}
    for i = 1, M.PRESETS do
        local v = p[i]
        out.presets[i] = type(v) == 'table' and { left = entry(v.left), right = entry(v.right) } or false
    end
    for _, f in ipairs(type(data.favourites) == 'table' and data.favourites or {}) do
        local e = entry(f)
        if e and #out.favourites < M.MAX_FAVOURITES then out.favourites[#out.favourites + 1] = e end
    end
    return out
end

return M
