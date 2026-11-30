-- Host-side unit tests of the A-Life UI view-model (pure Lua, no game needed).
-- Usage from the repository root: luajit scripts/data/alife_ui_tests/run.lua
local root = (arg and arg[0] or ''):match('^(.*)scripts/data/alife_ui_tests/run%.lua$') or './'
package.path = root .. 'files/data-brutal/?.lua;' .. package.path
local VM = require('scripts.brutal_morrowind.alife_ui.viewmodel')
local UI_DIR = root .. 'files/data-brutal/scripts/brutal_morrowind/alife_ui/'

local function readFile(path)
    local f = assert(io.open(path, 'r'))
    local s = f:read('*a')
    f:close()
    return s
end

-- The en.yaml strings with OpenMW-like lookup: a missing key returns the key itself.
local STRINGS = {}
for line in readFile(root .. 'files/data-brutal/l10n/BrutalAlifeUI/en.yaml'):gmatch('[^\n]+') do
    local k, v = line:match('^([%w_]+):%s*"(.*)"%s*$')
    if k then STRINGS[k] = v end
end
local used = {}
local function tr(key, args)
    used[key] = true
    local s = STRINGS[key]
    if not s then return key end
    return (s:gsub('{(%w+)}', function(name)
        assert(args and args[name] ~= nil, 'missing argument ' .. name .. ' for ' .. key)
        return tostring(args[name])
    end))
end

local function eq(actual, expected, what)
    if actual ~= expected then
        error(string.format('%s: expected %q, got %q', what or 'value', tostring(expected), tostring(actual)), 2)
    end
end

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end

test('direction: 8 compass points and here', function()
    local cases = { { 0, 100, 'dirN' }, { 100, 100, 'dirNE' }, { 100, 0, 'dirE' }, { 100, -100, 'dirSE' },
        { 0, -1, 'dirS' }, { -1, -1, 'dirSW' }, { -100, 0, 'dirW' }, { -100, 100, 'dirNW' }, { 0, 0, 'dirHere' } }
    for _, c in ipairs(cases) do eq(VM.directionKey(c[1], c[2]), c[3], c[1] .. ',' .. c[2]) end
    -- Sector edges at 22.5 degrees from north.
    local function at(deg) local r = math.rad(deg); return VM.directionKey(math.sin(r), math.cos(r)) end
    eq(at(22.4), 'dirN', '22.4'); eq(at(22.6), 'dirNE', '22.6'); eq(at(337.6), 'dirN', '337.6'); eq(at(337.4), 'dirNW', '337.4')
end)

test('distance: bands at their edges', function()
    local cases = { { 0, 'distVeryClose' }, { 1024, 'distVeryClose' }, { 1025, 'distClose' }, { 4096, 'distClose' },
        { 4097, 'distFar' }, { 12288, 'distFar' }, { 12289, 'distVeryFar' } }
    for _, c in ipairs(cases) do eq(VM.distanceKey(c[1]), c[2], 'd=' .. c[1]) end
    eq(tr(VM.distanceKey(500)), "a stone's throw", 'text')
end)

test('squads: nearest first, stable ties, limit, text', function()
    local squads = {}
    for i = 10, 1, -1 do squads[#squads + 1] = { id = 'q' .. i, type = 'legion_patrol', faction = 'LEG', x = i * 1000, y = 0 } end
    squads[#squads + 1] = { id = 'a', type = 'bandit_gang', faction = 'BAN', x = 0, y = 2000 }
    local rows = VM.squadRows(squads, 0, 0, tr, nil)
    eq(#rows, VM.MAX_SQUADS, 'limit')
    eq(rows[1].id, 'q1', 'nearest'); eq(rows[2].id, 'a', 'tie a'); eq(rows[3].id, 'q2', 'tie q2')
    eq(rows[1].faction, 'Imperial Legion', 'faction'); eq(rows[1].squad, 'Legion patrol', 'squad')
    eq(rows[1].direction, 'east', 'direction'); eq(rows[2].direction, 'north', 'direction a')
    eq(rows[2].distance, 'close', 'distance a')
end)

test('squads: player stance from Sim.squadPlayerHostility', function()
    local rel = VM.playerRelations({})
    local rows = VM.squadRows({ { id = 1, type = 'bandit_gang', faction = 'BAN', x = 1, y = 1 },
        { id = 2, type = 'herd_grazer', faction = 'WLD', x = 2, y = 2 } }, 0, 0, tr, rel)
    eq(rows[1].stance, -2, 'bandits'); eq(rows[2].stance, 0, 'grazers override WLD -1')
    eq(VM.squadStance('no_such_type', rel), nil, 'unknown type')
    eq(VM.squadStance('bandit_gang', nil), nil, 'no relations')
end)

test('readAlife: getSquadAt single, list, dedupe, cell centre', function()
    local calls = 0
    local A = { getSquadAt = function(gx, gy)
        calls = calls + 1
        if gx == 0 and gy == 0 then return { id = 7, type = 'caravan', faction = 'CAR' } end -- no x/y
        if gx == 1 and gy == 0 then return { { id = 8, type = 'bandit_gang', faction = 'BAN', x = 9000, y = 100 },
            { id = 7, type = 'caravan', faction = 'CAR', x = 1, y = 1 } } end
        return nil
    end }
    local r = VM.readAlife(A, 100, 100)
    eq(calls, 25, '5x5 cells'); eq(#r.squads, 2, 'deduped')
    local byId = {}
    for _, s in ipairs(r.squads) do byId[s.id] = s end
    eq(byId['7'].x, 4096, 'cell centre x'); eq(byId['8'].x, 9000, 'own x')
    eq(r.events, nil, 'no recentEvents')
end)

test('readAlife: squadsNear preferred, events sanitised', function()
    local A = {
        squadsNear = function(x, y, radius) return { { id = 1, type = 'caravan', faction = 'CAR', x = x, y = y } } end,
        getSquadAt = function() error('must not be called') end,
        recentEvents = function() return { { kind = 'fight', a = 1, b = 2, hour = 10, extra = function() end }, 'junk' } end,
    }
    local r = VM.readAlife(A, 5, 6)
    eq(#r.squads, 1, 'one'); eq(r.squads[1].x, 5, 'x')
    eq(#r.events, 1, 'junk dropped'); eq(r.events[1].a, '1', 'id as string'); eq(r.events[1].extra, nil, 'unknown field')
end)

test('rumours: every Sim event kind', function()
    eq(VM.rumorText({ kind = 'fight', a = '1', b = '2', aFaction = 'BAN', bFaction = 'CAR', node = 'pelagiad' }, tr),
        'Bandits fell upon Caravaners near Pelagiad.', 'fight')
    eq(VM.rumorText({ kind = 'fight', a = '1', b = '2', aFaction = 'BAN', bFaction = 'CAR', winner = '2', node = 'pelagiad' }, tr),
        'Bandits fell upon Caravaners near Pelagiad. Caravaners prevailed.', 'fight won')
    eq(VM.rumorText({ kind = 'fight', a = '1', b = '2', aFaction = 'BAN', bFaction = 'CAR', fled = '2',
        from = 'balmora', to = 'pelagiad' }, tr),
        'Bandits fell upon Caravaners on the road from Balmora to Pelagiad. Caravaners fled.', 'fight fled road')
    eq(VM.rumorText({ kind = 'fight', a = '1', b = '2', node = 'wild_ashlands_ne' }, tr),
        'There was fighting near the Ashlands wilds.', 'fight without factions')
    eq(VM.rumorText({ kind = 'ownerChanged', node = 'odai_plateau', from = 'WLD', to = 'BAN' }, tr),
        'Bandits took Odai Plateau from Wild beasts.', 'owner taken')
    eq(VM.rumorText({ kind = 'ownerChanged', node = 'odai_plateau', to = 'BAN' }, tr),
        'Odai Plateau is now held by Bandits.', 'owner')
    eq(VM.rumorText({ kind = 'squadSpawned', type = 'caravan', faction = 'CAR', node = 'balmora' }, tr),
        'Guar caravan set out from Balmora.', 'spawned')
    eq(VM.rumorText({ kind = 'squadDied', type = 'ordinator_patrol', faction = 'TMP', cause = 'emission' }, tr),
        'Ordinator patrol perished in the blight storm.', 'died storm')
    eq(VM.rumorText({ kind = 'squadDied', type = 'bandit_gang', faction = 'BAN', cause = 'fight' }, tr),
        'Bandit gang never came back.', 'died')
    eq(VM.rumorText({ kind = 'squadDied', type = 'bandit_gang', node = 'no_such_node' }, tr),
        'Bandit gang never came back from No Such Node.', 'died at unknown node')
    eq(VM.rumorText({ kind = 'somethingElse' }, tr), nil, 'unknown kind')
    eq(VM.rumorText('junk', tr), nil, 'junk')
end)

test('rumours: newest first, limit, age', function()
    local events = {}
    for h = 1, 10 do events[#events + 1] = { kind = 'squadSpawned', type = 'caravan', node = 'balmora', hour = h * 10 } end
    events[#events + 1] = { kind = 'unknown', hour = 1000 }
    local rows = VM.rumorRows(events, 100.5, tr)
    eq(#rows, VM.MAX_RUMORS, 'limit')
    eq(rows[1].age, 'just now', 'newest'); eq(rows[2].age, '10 h ago', 'second'); eq(rows[6].age, '2 d ago', 'sixth')
    eq(VM.ageText(49, tr), '2 d ago', 'days'); eq(VM.ageText(nil, tr), '', 'no hour')
end)

test('no data: both modules absent', function()
    local alife, em = VM.readAlife(nil, 0, 0), VM.readEmission(nil, {}, 0, nil)
    eq(alife.available, false, 'alife'); eq(em.available, false, 'emission')
    local view = VM.window({ alife = alife, emission = em }, 0, 0, 0, tr)
    eq(view.squadsNote, 'No word yet.', 'squads'); eq(view.relationsNote, 'No word yet.', 'relations')
    eq(view.rumorsNote, 'No word yet.', 'rumours'); eq(view.emission, 'No word from the Mountain.', 'emission')
    eq(VM.hudLines(em, tr), nil, 'hud hidden')
    local empty = VM.window(nil, 0, 0, nil, tr)
    eq(empty.squadsNote, 'No word yet.', 'nil snapshot')
    -- Bridge present but quiet.
    local quiet = VM.window({ alife = VM.readAlife({ squadsNear = function() return {} end, recentEvents = function() return {} end }, 0, 0) }, 0, 0, 0, tr)
    eq(quiet.squadsNote, 'The roads nearby are quiet.', 'quiet roads'); eq(quiet.rumorsNote, 'No rumours reach your ears.', 'no rumours')
end)

test('no data: failing interfaces do not raise', function()
    local warnings = {}
    local function warn(name) warnings[#warnings + 1] = name end
    local boom = function() error('boom') end
    local alife = VM.readAlife({ squadsNear = boom, getSquadAt = boom, recentEvents = boom }, 0, 0, warn)
    eq(#alife.squads, 0, 'no squads'); eq(alife.events, nil, 'no events')
    local em = VM.readEmission({ isActive = boom, phase = boom, nextEmissionHour = function() return 0 / 0 end,
        isZoneCell = boom, secondsToImpulse = function() return math.huge end }, {}, 5, 'warning', warn)
    eq(em.available, true, 'available'); eq(em.phase, nil, 'phase() exists: no event fallback')
    eq(em.hoursToNext, nil, 'NaN dropped'); eq(em.secondsToImpulse, nil, 'inf dropped'); eq(em.inZone, false, 'zone')
    assert(#warnings >= 4, 'warnings reported')
    eq(VM.playerRelations('not a table'), nil, 'bad ranks')
    eq(VM.readEmission({}, nil, 0, 'warning').phase, 'warning', 'no phase(): event fallback')
    eq(VM.readEmission({ phase = function() return nil end }, nil, 0, 'aftermath').phase, nil, 'idle interface wins')
end)

test('relations: labels and the full 13-faction table', function()
    eq(tr(VM.relationKey(-2)), 'Hostile'); eq(tr(VM.relationKey(-1)), 'Wary')
    eq(tr(VM.relationKey(0)), 'Indifferent'); eq(tr(VM.relationKey(1)), 'Friendly')
    eq(tr(VM.relationKey(nil)), '-'); eq(tr(VM.relationKey(2)), '-'); eq(tr(VM.relationKey(0.5)), '-')
    local base = VM.playerRelations({})
    local rows = VM.relationRows(base, tr)
    eq(#rows, 13, 'rows')
    local expected = { LEG = 'Indifferent', CAM = 'Hostile', SMG = 'Wary', BAN = 'Hostile', SIX = 'Hostile', WLD = 'Wary', CAR = 'Indifferent' }
    for _, r in ipairs(rows) do
        if expected[r.key] then eq(r.label, expected[r.key], r.key) end
        assert(STRINGS['faction' .. r.key], 'faction name ' .. r.key)
    end
    eq(rows[1].faction, 'Imperial Legion', 'order')
    local legion = VM.playerRelations({ ['Imperial Legion'] = 1 })
    eq(legion.LEG, 1, 'own faction'); eq(legion.HLA, 1, 'Hlaalu backs Legion'); eq(legion.SMG, -2, 'smugglers')
    eq(VM.playerRelations({ ['imperial legion'] = 0 }).LEG, 0, 'rank 0 is not a member')
end)

test('hud: zone, phases, countdown, shelter, hidden', function()
    local function texts(em)
        local lines = VM.hudLines(em, tr)
        if not lines then return nil end
        local out = {}
        for _, l in ipairs(lines) do out[#out + 1] = l.text end
        return table.concat(out, ' | '), lines
    end
    eq(texts({ available = true, inZone = true }), "Red Mountain: the Blight's domain | The Mountain is quiet.", 'idle')
    local t, lines = texts({ available = true, inZone = true, phase = 'warning', secondsToImpulse = 74.2 })
    eq(t, "Red Mountain: the Blight's domain | The Mountain stirs! Ash in 1:15 | Seek a roof!", 'warning')
    eq(lines[3].alert, true, 'alert')
    eq(texts({ available = true, inZone = true, phase = 'warning' }),
        "Red Mountain: the Blight's domain | The Mountain stirs! Find a roof. | Seek a roof!", 'warning without countdown')
    eq(texts({ available = true, inZone = true, phase = 'impulse', sheltered = true }),
        "Red Mountain: the Blight's domain | Blight storm! | Under a roof. The ash cannot reach you.", 'sheltered')
    eq(texts({ available = true, inZone = false, phase = 'impulse' }), 'The Mountain is restless | Blight storm!', 'far impulse')
    eq(texts({ available = true, inZone = true, phase = 'aftermath' }), "Red Mountain: the Blight's domain | The Mountain sleeps.", 'aftermath')
    eq(texts({ available = true, inZone = false }), nil, 'outside zone, no emission')
    eq(texts({ available = false, phase = 'warning', inZone = false }), 'The Mountain is restless | The Mountain stirs! Find a roof.', 'event-only phase')
end)

test('emission summary and clock', function()
    eq(VM.emissionSummary({ available = true, hoursToNext = 40.6 }, tr), 'The Mountain will stir in about 41 h.', 'next')
    eq(VM.emissionSummary({ available = true, hoursToNext = 0.1 }, tr), 'The Mountain will stir in about 1 h.', 'min 1 h')
    eq(VM.emissionSummary({ available = true }, tr), 'The Mountain is quiet.', 'unknown schedule')
    eq(VM.emissionSummary({ available = true, active = true, phase = 'impulse', hoursToNext = 3 }, tr), 'Blight storm!', 'running')
    eq(VM.formatClock(75), '1:15'); eq(VM.formatClock(0.2), '0:01'); eq(VM.formatClock(-5), '0:00'); eq(VM.formatClock(600), '10:00')
end)

test('l10n: every used key exists in en.yaml', function()
    -- Keys requested by the tests above, plus literal keys of the game scripts.
    for _, file in ipairs({ 'player.lua', 'settings_menu.lua', 'bindings.lua' }) do
        local src = readFile(UI_DIR .. file)
        for k in src:gmatch("tr%('([%w_]+)'") do used[k] = true end
        if file ~= 'player.lua' then -- player.lua uses name= for UI element names
            for k in src:gmatch("name='([%w_]+)'") do used[k] = true end
            for k in src:gmatch("description='([%w_]+)'") do used[k] = true end
        end
        local items = src:match('items={([^}]*)}')
        if items then for k in items:gmatch("'([%w_]+)'") do used[k] = true end end
    end
    for _, k in ipairs(VM.FACTIONS) do used['faction' .. k] = true end
    local types = require('scripts.brutal_morrowind.alife.sim.data').squadTypeOrder
    for _, k in ipairs(types) do used['squad_' .. k] = true end
    local missing = {}
    for k in pairs(used) do if not STRINGS[k] then missing[#missing + 1] = k end end
    table.sort(missing)
    eq(#missing, 0, 'missing keys: ' .. table.concat(missing, ', '))
end)

local passed, failed = 0, 0
for _, t in ipairs(tests) do
    local ok, err = xpcall(t.fn, debug.traceback)
    if ok then
        passed = passed + 1
        print('PASS ' .. t.name)
    else
        failed = failed + 1
        print('FAIL ' .. t.name .. '\n' .. tostring(err))
    end
end
print(string.format('%d tests, %d passed, %d failed', #tests, passed, failed))
os.exit(failed == 0 and 0 or 1)
