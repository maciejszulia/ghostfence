-- Host-side tests of the two hands and the Twin-Hand Wheel (no game needed).
-- Usage from the repository root: luajit scripts/data/hands_tests/run.lua
-- Part 1 tests the pure rules (state.lua, wheel_layout.lua). Part 2 loads hands/player.lua
-- and hands/wheel.lua against small stubs of the openmw.* packages and drives them frame by frame.
local root = (arg and arg[0] or ''):match('^(.*)scripts/data/hands_tests/run%.lua$') or './'
local DATA = root .. 'files/data-brutal/'
package.path = DATA .. '?.lua;' .. package.path
local H = require('scripts.brutal_morrowind.hands.state')
local WL = require('scripts.brutal_morrowind.hands.wheel_layout')

local function readFile(path)
    local f = assert(io.open(path, 'r'))
    local s = f:read('*a')
    f:close()
    return s
end

local STRINGS = {}
for line in readFile(DATA .. 'l10n/BrutalHands/en.yaml'):gmatch('[^\n]+') do
    local k, v = line:match('^([%w_]+):%s*"(.*)"%s*$')
    if k then STRINGS[k] = v end
end

local function eq(actual, expected, what)
    if actual ~= expected then
        error(string.format('%s: expected %s, got %s', what or 'value', tostring(expected), tostring(actual)), 2)
    end
end

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end

-- Part 1: pure rules ---------------------------------------------------------------------

local TYPE = { ShortBladeOneHand = 0, LongBladeOneHand = 1, LongBladeTwoHand = 2, BluntOneHand = 3, BluntTwoClose = 4,
    BluntTwoWide = 5, SpearTwoWide = 6, AxeOneHand = 7, AxeTwoHand = 8, MarksmanBow = 9, MarksmanCrossbow = 10,
    MarksmanThrown = 11, Arrow = 12, Bolt = 13 }
local dagger = { kind = 'weapon', obj = 'daggerA', id = 'iron dagger', twoHanded = false, shortBlade = true }
local dagger2 = { kind = 'weapon', obj = 'daggerB', id = 'steel dagger', twoHanded = false, shortBlade = true }
local sword = { kind = 'weapon', obj = 'sword', id = 'iron longsword', twoHanded = false, shortBlade = false }
local claymore = { kind = 'weapon', obj = 'claymore', id = 'iron claymore', twoHanded = true, shortBlade = false }
local shield = { kind = 'shield', obj = 'shield', id = 'iron shield' }
local torch = { kind = 'torch', obj = 'torch', id = 'torch' }
local fire = { kind = 'spell', id = 'fireball' }

test('two-handed types: 7 of 14 weapon types', function()
    local set, n = H.twoHandedTypes(TYPE), 0
    for _ in pairs(set) do n = n + 1 end
    eq(n, 7, 'count')
    eq(set[TYPE.MarksmanBow], true, 'bow')
    eq(set[TYPE.MarksmanThrown], nil, 'thrown is one-handed')
    eq(set[TYPE.ShortBladeOneHand], nil, 'dagger')
end)

test('contents: 2H locks the left hand, hand spells win, shield/torch left', function()
    local l, r = H.contents({ right = claymore, left = shield }, {})
    eq(l, 'locked'); eq(r, 'weapon2h')
    l, r = H.contents({ right = sword, left = shield }, { left = fire })
    eq(l, 'spell'); eq(r, 'weapon')
    l, r = H.contents({ left = torch }, { right = fire })
    eq(l, 'torch'); eq(r, 'spell')
    l, r = H.contents({}, {})
    eq(l, 'empty'); eq(r, 'empty')
end)

test('action: table 2.1 for F (left), R (right) and Use', function()
    local A = H.action
    eq(A('left', 'spell', 'weapon', 'weapon'), 'cast', 'left spell')
    eq(A('right', 'shield', 'enchant', 'nothing'), 'cast', 'right magic item while sheathed')
    eq(A('right', 'shield', 'weapon', 'nothing'), 'draw', 'R sheathed draws')
    eq(A('left', 'shield', 'weapon', 'spell'), 'draw', 'F in spell stance draws the weapon')
    eq(A('right', 'shield', 'weapon', 'weapon'), 'attack', 'R weapon')
    eq(A('left', 'weapon', 'weapon', 'weapon'), 'attack', 'F left dagger')
    eq(A('left', 'shield', 'weapon', 'weapon'), 'block', 'F shield')
    eq(A('left', 'torch', 'weapon', 'weapon'), 'none', 'F torch (bash not in H1)')
    eq(A('left', 'locked', 'weapon2h', 'weapon'), 'none', 'F with two-handed')
    eq(A('left', 'empty', 'empty', 'weapon'), 'attack', 'fists left')
    eq(A('left', 'empty', 'weapon', 'weapon'), 'none', 'empty left beside a weapon')
    eq(A('right', 'shield', 'empty', 'weapon'), 'attack', 'right fist beside a shield')
    eq(A('right', 'shield', 'weapon', 'nothing', true), 'none', 'Use while sheathed: stock, object grab throws')
    eq(A('right', 'spell', 'spell', 'nothing', true), 'none', 'Use while sheathed never casts')
    eq(A('right', 'empty', 'empty', 'spell', true), 'castSelected', 'Use in spell stance: stock cast')
    eq(A('right', 'empty', 'spell', 'spell', true), 'cast', 'Use with a right-hand spell')
    eq(A('right', 'shield', 'weapon', 'weapon', true), 'attack', 'Use = right weapon')
end)

test('assign: spells and magic items', function()
    local p = H.assign('right', fire, { right = sword, left = shield }, {}, true)
    eq(p.handRight.id, 'fireball'); eq(p.equipRight, false, 'right weapon goes away'); eq(p.equipLeft, nil)
    p = H.assign('left', fire, { right = claymore }, {}, true)
    eq(p.handLeft.kind, 'spell'); eq(p.equipRight, false, 'left spell drops the two-handed weapon')
    p = H.assign('left', { kind = 'enchant', id = 'sc_firebite' }, { right = sword, left = shield }, {}, true)
    eq(p.handLeft.kind, 'enchant'); eq(p.equipLeft, false, 'shield goes away'); eq(p.equipRight, nil)
    eq(p.handLeft.obj, nil, 'entry holds no game object')
end)

test('assign: shield and torch always go left', function()
    local p = H.assign('right', shield, { right = claymore }, {}, true)
    eq(p.hand, 'left'); eq(p.equipLeft, shield); eq(p.equipRight, false, 'two-handed off')
    p = H.assign('left', torch, { right = sword }, { left = fire }, true)
    eq(p.equipLeft, torch); eq(p.handLeft, false, 'left spell cleared'); eq(p.equipRight, nil)
end)

test('assign: weapons, the fork dagger rules and refusals', function()
    local p = H.assign('left', claymore, { right = sword, left = shield }, { left = fire, right = fire }, true)
    eq(p.hand, 'right'); eq(p.equipRight, claymore); eq(p.equipLeft, false); eq(p.handLeft, false); eq(p.handRight, false)
    p = H.assign('left', dagger2, { right = dagger }, {}, true)
    eq(p.hand, 'left'); eq(p.equipLeft, dagger2); eq(p.equipRight, nil)
    p = H.assign('left', dagger2, { right = sword }, {}, true)
    eq(p.hand, 'right', 'dagger moves right'); eq(p.equipRight, dagger2)
    local none, why = H.assign('left', sword, { right = dagger }, {}, true)
    eq(none, nil); eq(why, 'leftOnlyDagger')
    none, why = H.assign('left', dagger2, { right = dagger }, {}, false)
    eq(why, 'leftNeedsDualWield')
    none, why = H.assign('left', dagger, { right = dagger }, {}, true)
    eq(why, 'sameItem')
    none, why = H.assign('right', { kind = 'potion' }, {}, {}, true)
    eq(why, 'cannotHold')
    p = H.assign('right', sword, { right = dagger, left = dagger2 }, {}, true)
    eq(p.equipLeft, false, 'left dagger leaves beside a sword')
    p = H.assign('right', dagger2, { right = sword, left = dagger2 }, {}, true)
    eq(p.equipLeft, false, 'the left dagger moves to the right hand')
    p = H.assign('right', dagger2, { right = dagger, left = shield }, {}, true)
    eq(p.equipLeft, nil, 'shield stays')
    p = H.assign('right', { kind = 'empty' }, { right = sword }, { right = fire }, true)
    eq(p.equipRight, false); eq(p.handRight, false)
    for _, msg in ipairs({ 'leftOnlyDagger', 'leftNeedsDualWield', 'sameItem', 'cannotHold' }) do
        assert(STRINGS[msg], 'missing l10n ' .. msg)
    end
end)

test('applyPlan: a preset applies right then left on the updated view', function()
    local e, h = { right = sword, left = shield }, {}
    local p = H.assign('right', dagger, e, h, true)
    e, h = H.applyPlan(e, h, p)
    eq(e.right, dagger); eq(e.left, shield)
    p = H.assign('left', dagger2, e, h, true)
    e, h = H.applyPlan(e, h, p)
    eq(e.left, dagger2, 'left dagger accepted after the right one')
    p = H.assign('left', fire, e, h, true)
    e, h = H.applyPlan(e, h, p)
    eq(e.left, nil); eq(h.left.id, 'fireball'); eq(e.right, dagger)
end)

local function run(c, steps)
    local out = {}
    for _, s in ipairs(steps) do out[#out + 1] = H.stepCast(c, s[1], s[2], s[3] or 1 / 60) end
    return table.concat(out, ',')
end

test('cast: weapon stance swap fires exactly once after the equip clip', function()
    local c = H.newCast()
    eq(run(c, { { 'weapon', false }, { 'spell', false }, { 'spell', true }, { 'spell', true }, { 'spell', false } }),
        'stance,wait,wait,wait,fire')
end)

test('cast: already in spell stance fires on the first step; busy waits', function()
    eq(run(H.newCast(), { { 'spell', false } }), 'fire')
    eq(run(H.newCast(), { { 'spell', true }, { 'spell', true }, { 'spell', false } }), 'wait,wait,fire')
end)

test('cast: refused stance, sheathe and timeouts drop; grace fires without a clip', function()
    eq(run(H.newCast(), { { 'nothing', false }, { 'nothing', false } }), 'stance,drop')
    eq(run(H.newCast(), { { 'spell', true }, { 'nothing', false } }), 'wait,drop')
    eq(run(H.newCast(), { { 'weapon', false }, { 'spell', false, H.EQUIP_GRACE - 0.1 }, { 'spell', false, 0.2 } }),
        'stance,wait,fire')
    eq(run(H.newCast(), { { 'spell', true, H.CAST_TIMEOUT + 0.1 } }), 'drop')
end)

test('wheel: wedges, sorting, empty hand first, favourites', function()
    local e = {
        { kind = 'item', id = 'b', name = 'Beta', wedge = 'weapons' },
        { kind = 'item', id = 'a', name = 'Alpha', wedge = 'weapons' },
        { kind = 'empty', id = 'hand', name = 'Zzz bare hand', wedge = 'weapons' },
        { kind = 'spell', id = 'fireball', name = 'Fireball', wedge = 'spells' },
        { kind = 'item', id = 'x', name = 'X', wedge = 'unknown' },
    }
    local lists = WL.build(e, { { kind = 'spell', id = 'fireball' }, { kind = 'item', id = 'gone' }, { kind = 'item', id = 'b' } })
    eq(#WL.WEDGES, 6)
    eq(lists.weapons[1].kind, 'empty'); eq(lists.weapons[2].name, 'Alpha'); eq(lists.weapons[3].name, 'Beta')
    eq(#lists.favourites, 2, 'missing favourite skipped'); eq(lists.favourites[1].id, 'fireball'); eq(lists.favourites[2].id, 'b')
    for _, w in ipairs(WL.WEDGES) do assert(STRINGS['wedge_' .. w], 'missing l10n wedge_' .. w) end
end)

test('wheel: right stick sectors clockwise from the top, dead zone', function()
    eq(WL.wedgeAt(0, -1), 1, 'up'); eq(WL.wedgeAt(0.87, -0.5), 2, 'upper right'); eq(WL.wedgeAt(0.87, 0.5), 3, 'lower right')
    eq(WL.wedgeAt(0, 1), 4, 'down'); eq(WL.wedgeAt(-0.87, 0.5), 5, 'lower left'); eq(WL.wedgeAt(-0.87, -0.5), 6, 'upper left')
    eq(WL.wedgeAt(0.3, 0.3), nil, 'dead zone')
    eq(WL.wrap(0, 6), 6); eq(WL.wrap(7, 6), 1); eq(WL.clamp(9, 3), 3); eq(WL.clamp(1, 0), 1)
    eq(WL.windowStart(1, 30, 12), 1); eq(WL.windowStart(20, 30, 12), 14); eq(WL.windowStart(30, 30, 12), 19)
    eq(WL.windowStart(3, 5, 12), 1)
end)

test('wheel: favourites toggle, limit 8', function()
    local favs = {}
    for i = 1, 8 do eq(WL.toggleFavourite(favs, { kind = 'item', id = 'i' .. i, obj = {} }), 'added') end
    eq(favs[1].obj, nil, 'no game object saved')
    eq(WL.toggleFavourite(favs, { kind = 'item', id = 'i9' }), 'full')
    eq(WL.toggleFavourite(favs, { kind = 'item', id = 'i3' }), 'removed'); eq(#favs, 7)
end)

test('wheel: preset capture and sanitize of saved data', function()
    local p = WL.capture({ right = claymore, left = shield }, {})
    eq(p.right.id, 'iron claymore'); eq(p.left, nil, 'locked left hand stores nothing')
    p = WL.capture({ right = sword, left = shield }, { left = fire })
    eq(p.left.kind, 'spell'); eq(p.right.kind, 'item')
    local s = WL.sanitize({ hands = { left = fire, right = { kind = 'item', id = 'x' } },
        presets = { p, 'junk' }, favourites = { { kind = 'spell', id = 'a' }, 7, { kind = 'spell' } } })
    eq(s.hands.left.id, 'fireball'); eq(s.hands.right, nil, 'only magic stays in a hand')
    eq(s.presets[1].left.id, 'fireball'); eq(s.presets[2], false); eq(s.presets[4], false); eq(#s.favourites, 1)
    s = WL.sanitize('garbage')
    eq(#s.presets, 4); eq(s.presets[1], false)
end)

test('registration: omwscripts, CMake list, l10n keys of bindings', function()
    local scripts = readFile(DATA .. 'brutal-morrowind.omwscripts')
    assert(scripts:find('MENU: scripts/brutal_morrowind/hands/settings_menu.lua', 1, true), 'menu script')
    assert(scripts:find('PLAYER: scripts/brutal_morrowind/hands/player.lua', 1, true), 'player script')
    local cmake = readFile(DATA .. 'CMakeLists.txt')
    for _, f in ipairs({ 'bindings', 'player', 'settings_menu', 'state', 'wheel', 'wheel_layout' }) do
        local rel = 'scripts/brutal_morrowind/hands/' .. f .. '.lua'
        assert(cmake:find(rel, 1, true), 'CMake misses ' .. rel)
        assert(loadfile(DATA .. rel), 'syntax ' .. rel)
    end
    assert(cmake:find('l10n/BrutalHands/en.yaml', 1, true), 'CMake misses l10n')
    local src = readFile(DATA .. 'scripts/brutal_morrowind/hands/bindings.lua')
    for id in src:gmatch("{ '(Brutal%w+Binding)'") do assert(STRINGS[id], 'missing l10n ' .. id) end
    for _, key in ipairs({ 'BrutalHandLeft', 'BrutalHandRight', 'BrutalHandsSheathe', 'BrutalHandsWheel', 'BrutalHandsWheelPad' }) do
        assert(STRINGS[key .. '_name'] and STRINGS[key .. '_description'], 'missing l10n ' .. key)
    end
    for _, key in ipairs({ 'GroupName', 'GroupDescription', 'enabled', 'enabledDescription', 'bindingDescription' }) do
        assert(STRINGS[key], 'missing l10n ' .. key)
    end
end)

-- Part 2: player.lua and wheel.lua against openmw stubs ----------------------------------

local function enumTable(names)
    local t, n = {}, 100
    for _, name in ipairs(names) do n = n + 1; t[name] = n end
    return setmetatable(t, { __index = function(_, k) error('unknown enum ' .. tostring(k), 2) end })
end

local function newWorld()
    local W = { messages = {}, stance = 0, playing = false, equipment = {}, setEquipmentCalls = 0, shield = {},
        actions = {}, triggers = {}, sections = {}, mode = {}, override = {}, events = {}, autoMove = 0,
        stanceCalls = {}, wipes = 0, actionPressed = {}, selectedSpell = nil, selectedItem = nil }
    local function obj(t, recordId, rec, count)
        local o = { t = t, recordId = recordId, rec = rec, count = count or 1 }
        o.isValid = function() return true end
        o.type = { record = function(x) return x.rec end }
        return o
    end
    local WTYPE = TYPE
    W.items = {
        obj('Weapon', 'iron dagger', { type = WTYPE.ShortBladeOneHand, name = 'Iron Dagger', chopMinDamage = 3, chopMaxDamage = 8 }),
        obj('Weapon', 'steel dagger', { type = WTYPE.ShortBladeOneHand, name = 'Steel Dagger', chopMinDamage = 4, chopMaxDamage = 9 }),
        obj('Weapon', 'iron claymore', { type = WTYPE.LongBladeTwoHand, name = 'Iron Claymore', chopMinDamage = 6, chopMaxDamage = 24 }),
        obj('Weapon', 'iron arrow', { type = WTYPE.Arrow, name = 'Iron Arrow', chopMinDamage = 1, chopMaxDamage = 2 }, 20),
        obj('Armor', 'iron shield', { type = 'Shield', name = 'Iron Shield' }),
        obj('Light', 'torch', { name = 'Torch', isCarriable = true }),
        obj('Potion', 'p_heal', { name = 'Restore Health' }, 3),
        obj('Book', 'sc_firebite', { name = 'Scroll of Firebite', enchant = 'firebite_en' }),
        obj('Book', 'bk_novel', { name = 'A Novel', enchant = '' }),
    }
    W.byId = {}
    for _, o in ipairs(W.items) do W.byId[o.recordId] = o end
    local spellRecords = {
        fireball = { id = 'fireball', name = 'Fireball', type = 0, cost = 9 },
        ['flame'] = { id = 'flame', name = 'Flame', type = 0, cost = 3 },
        ['ancestor guardian'] = { id = 'ancestor guardian', name = 'Ancestor Guardian', type = 5, cost = 0 },
    }
    W.known = { 'fireball', 'flame', 'ancestor guardian' }
    local SLOT = { CarriedRight = 1, CarriedLeft = 2, Ammunition = 3 }
    local STANCE = { Nothing = 0, Weapon = 1, Spell = 2 }
    local function isType(t) return { objectIsInstance = function(o) return type(o) == 'table' and o.t == t end,
        record = function(o) return o.rec end } end
    local Weapon, Armor, Light = isType('Weapon'), isType('Armor'), isType('Light')
    Weapon.TYPE, Armor.TYPE = WTYPE, { Shield = 'Shield' }
    local function list(t) return t end
    local Actor = {
        STANCE = STANCE, EQUIPMENT_SLOT = SLOT,
        getStance = function() return W.stance end,
        setStance = function(_, s)
            W.stanceCalls[#W.stanceCalls + 1] = s
            if s == STANCE.Spell and not (W.selectedSpell or W.selectedItem) then return end -- engine refuses
            W.stance = s
        end,
        getEquipment = function(_, slot)
            if slot then return W.equipment[slot] end
            local copy = {}
            for k, v in pairs(W.equipment) do copy[k] = v end
            return copy
        end,
        setEquipment = function(_, e) W.setEquipmentCalls = W.setEquipmentCalls + 1; W.equipment = e end,
        spells = function()
            local t = {}
            for i, id in ipairs(W.known) do t[i] = spellRecords[id] end
            return setmetatable(t, { __index = function(_, id)
                for _, k in ipairs(W.known) do if k == id then return spellRecords[id] end end
            end })
        end,
        inventory = function()
            return {
                getAll = function() return list(W.items) end,
                findAll = function(_, id)
                    local out = {}
                    for _, o in ipairs(W.items) do if o.recordId == id then out[#out + 1] = o end end
                    return out
                end,
            }
        end,
        setSelectedSpell = function(_, id) W.selectedSpell, W.selectedItem = id, nil end,
        setSelectedEnchantedItem = function(_, o) W.selectedItem, W.selectedSpell = o, nil end,
        setShieldBlock = function(_, v) W.shield[#W.shield + 1] = v end,
    }
    local Player = {
        CONTROL_SWITCH = { Controls = 'c', Fighting = 'f', Magic = 'm' },
        getControlSwitch = function() return true end,
        isWerewolf = function() return false end,
        isCharGenFinished = function() return true end,
        _requestWeaponWipe = function() W.wipes = W.wipes + 1 end,
    }
    local section = function(name)
        W.sections[name] = W.sections[name] or {}
        local data = W.sections[name]
        return { get = function(_, k) return data[k] end, set = function(_, k, v) data[k] = v end,
            setLifeTime = function() end, subscribe = function() end }
    end
    local KEY = enumTable({ 'F', 'R', 'X', 'Q', 'W', 'A', 'S', 'D', 'UpArrow', 'DownArrow', 'LeftArrow', 'RightArrow',
        'Enter', 'NP_Enter', 'Space', 'Tab', '_1', '_2', '_3', '_4' })
    local PAD = enumTable({ 'A', 'B', 'X', 'Y', 'Back', 'Start', 'LeftShoulder', 'RightShoulder', 'RightStick',
        'DPadUp', 'DPadDown', 'DPadLeft', 'DPadRight' })
    local handlers = {}
    local input = {
        KEY = KEY, CONTROLLER_BUTTON = PAD, CONTROLLER_AXIS = { RightX = 1, RightY = 2 },
        ACTION = { AutoMove = 7 }, ACTION_TYPE = { Boolean = 1 }, actions = {}, triggers = {},
        registerAction = function(a) W.actions[a.key] = a end,
        registerTrigger = function(t) W.triggers[t.key] = t end,
        registerTriggerHandler = function(key, f) handlers[key] = handlers[key] or {}; table.insert(handlers[key], f) end,
        activateTrigger = function(key)
            if key == 'AutoMove' then W.autoMove = W.autoMove + 1 end
            for _, f in ipairs(handlers[key] or {}) do f() end
        end,
        getBooleanActionValue = function(id) return W.actionPressed[id] == true end,
        isActionPressed = function(a) return a == 7 and W.autoMoveKeyDown == true end,
        isMouseButtonPressed = function() return false end,
        getAxisValue = function(a) return (W.axis or {})[a] or 0 end,
        getKeyName = function(code) return 'key' .. code end,
    }
    W.input, W.KEY, W.PAD = input, KEY, PAD
    local function l10n() return function(key, args)
        assert(STRINGS[key], 'missing l10n key ' .. tostring(key))
        local s = STRINGS[key]
        return (s:gsub('{(%w+)}', function(n)
            assert(args and args[n] ~= nil, 'missing argument ' .. n .. ' for ' .. key)
            return tostring(args[n])
        end))
    end end
    local enchantments = { firebite_en = { type = 0 } }
    local core = {
        l10n = l10n, getGMST = function() return 'gmst' end, isWorldPaused = function() return false end,
        sendGlobalEvent = function(name, data) W.events[#W.events + 1] = { name = name, data = data } end,
        magic = { spells = { records = spellRecords }, enchantments = { records = enchantments },
            SPELL_TYPE = { Spell = 0, Power = 5 }, ENCHANTMENT_TYPE = { CastOnce = 0, CastOnUse = 2 } },
    }
    local templates = setmetatable({}, { __index = function(_, k) return { name = k } end })
    local modeStack = {}
    local I = {
        Controls = { overrideCombatControls = function(v) W.override[#W.override + 1] = v end },
        UI = { MODE = { Interface = 'Interface' },
            getMode = function() return modeStack[#modeStack] end,
            addMode = function(m) modeStack[#modeStack + 1] = m end,
            removeMode = function(m) for i = #modeStack, 1, -1 do if modeStack[i] == m then table.remove(modeStack, i) end end end,
            setMode = function(m) modeStack = { m }; W.setModeCalls = (W.setModeCalls or 0) + 1 end },
        MWUI = { templates = templates },
        Settings = { registerGroup = function(g) W.group = g end },
    }
    W.modeStack = function() return modeStack end
    local ui = {
        TYPE = { Widget = 'Widget', Flex = 'Flex' }, ALIGNMENT = {},
        content = function(t) return t end,
        showMessage = function(s) W.messages[#W.messages + 1] = s end,
        create = function(layout)
            local el = { layout = layout }
            el.update = function() W.drawn = (W.drawn or 0) + 1 end
            el.destroy = function()
                W.destroyed = (W.destroyed or 0) + 1
                if W.root == el then W.root = nil end
            end
            W.root = el
            return el
        end,
    }
    local self = { controls = { use = 0 }, ATTACK_TYPE = { NoAttack = 0, Any = 1 }, object = { t = 'Player' } }
    local brutalSettings = { dualWieldEnabled = true, activeBlockEnabled = true, parryEnabled = false }
    local stubs = {
        ['openmw.self'] = self, ['openmw.core'] = core, ['openmw.input'] = input, ['openmw.ui'] = ui,
        ['openmw.types'] = { Actor = Actor, Player = Player, Weapon = Weapon, Armor = Armor, Light = Light,
            Potion = isType('Potion'), Book = isType('Book'), Clothing = isType('Clothing') },
        ['openmw.async'] = { callback = function(_, f) return f end },
        ['openmw.storage'] = { playerSection = section, LIFE_TIME = { Persistent = 1 } },
        ['openmw.animation'] = { isPlaying = function(_, g) return g == 'spellcast' and W.playing end },
        ['openmw.interfaces'] = I,
        ['openmw.util'] = { vector2 = function(x, y) return { x = x, y = y } end },
        ['scripts.omw.mwui.constants'] = { textNormalSize = 16, textHeaderSize = 16, headerColor = 'header' },
        ['scripts.brutal_morrowind.settings'] = { get = function(k) return brutalSettings[k] end },
        ['scripts.brutal_morrowind.config'] = { blockButton = 3 },
    }
    for k, v in pairs(stubs) do package.loaded[k] = v end
    for _, m in ipairs({ 'bindings', 'wheel', 'player', 'settings_menu' }) do
        package.loaded['scripts.brutal_morrowind.hands.' .. m] = nil
    end
    W.settings, W.self, W.SLOT, W.STANCE, W.brutal = section, self, SLOT, STANCE, brutalSettings
    W.script = require('scripts.brutal_morrowind.hands.player')
    require('scripts.brutal_morrowind.hands.settings_menu')
    W.frame = function(n, dt) for _ = 1, n or 1 do W.script.engineHandlers.onFrame(dt or 1 / 60) end end
    W.key = function(code, shift) W.script.engineHandlers.onKeyPress({ code = code, withShift = shift == true }) end
    W.pad = function(id) W.script.engineHandlers.onControllerButtonPress(id) end
    W.trigger = function(key) input.activateTrigger(key) end
    return W
end

-- Text of every Text widget in the open wheel, for assertions on what the player sees.
local function wheelText(W)
    local out = {}
    local function walk(l)
        if type(l) ~= 'table' then return end
        if l.props and l.props.text then out[#out + 1] = l.props.text end
        for _, c in ipairs(l.content or {}) do walk(c) end
    end
    walk(W.root.layout)
    return table.concat(out, '\n')
end

test('stubbed game: defaults, bindings and the setting group', function()
    local W = newWorld()
    local b = W.sections.OMWInputBindings
    eq(b.BrutalHandLeftBinding.button, W.KEY.F); eq(b.BrutalHandRightBinding.button, W.KEY.R)
    eq(b.BrutalHandsSheatheBinding.button, W.KEY.X); eq(b.BrutalHandsWheelBinding.button, W.KEY.Q)
    eq(b.BrutalHandsWheelPadBinding.button, W.PAD.DPadUp); eq(b.BrutalHandLeftPadBinding.device, 'controller')
    eq(#W.group.settings, 9, 'enabled + 8 bindings')
    -- An unbound key stays unbound on the next load (marker written once).
    b.BrutalHandLeftBinding = nil
    W.input.actions = {}
    package.loaded['scripts.brutal_morrowind.hands.bindings'] = nil
    require('scripts.brutal_morrowind.hands.bindings')
    eq(b.BrutalHandLeftBinding, nil, 'cleared binding not restored')
end)

test('stubbed game: setting on overrides stock combat controls, off gives them back', function()
    local W = newWorld()
    W.frame()
    eq(W.override[1], true)
    W.sections.SettingsBrutalHands.enabled = false
    W.frame()
    eq(W.override[2], false)
    W.self.controls.use = 'stock'
    W.actionPressed.BrutalHandRight = true
    W.frame(3)
    eq(W.self.controls.use, 'stock', 'no writes while off')
    W.trigger('BrutalHandsWheel')
    eq(W.root, nil, 'wheel stays closed while off')
end)

test('stubbed game: R draws, holding then attacks only after a new press', function()
    local W = newWorld()
    W.equipment[W.SLOT.CarriedRight] = W.byId['iron dagger']
    W.frame()
    W.actionPressed.BrutalHandRight = true
    W.frame()
    eq(W.stance, W.STANCE.Weapon, 'drawn'); eq(W.self.controls.use, 0, 'the drawing press does not attack')
    W.frame(2)
    eq(W.self.controls.use, 0, 'still suppressed')
    W.actionPressed.BrutalHandRight = false
    W.frame()
    W.actionPressed.BrutalHandRight = true
    W.frame(2)
    eq(W.self.controls.use, 1, 'attack while held')
    W.actionPressed.BrutalHandRight = false
    W.frame()
    eq(W.self.controls.use, 0, 'release')
    W.actionPressed.Use = true
    W.frame()
    eq(W.self.controls.use, 1, 'Use is the right hand')
end)

test('stubbed game: F raises the shield while held, X sheathes with the wipe', function()
    local W = newWorld()
    W.equipment[W.SLOT.CarriedLeft] = W.byId['iron shield']
    W.stance = W.STANCE.Weapon
    W.frame()
    W.actionPressed.BrutalHandLeft = true
    W.frame(2)
    eq(W.shield[1], true); eq(#W.shield, 1, 'changes only')
    W.actionPressed.BrutalHandLeft = false
    W.frame()
    eq(W.shield[2], false)
    W.trigger('BrutalHandsSheathe')
    eq(W.stance, W.STANCE.Nothing); eq(W.wipes, 1)
end)

test('stubbed game: wheel puts Fireball in the right hand; R casts once and the weapon returns', function()
    local W = newWorld()
    W.equipment[W.SLOT.CarriedRight] = W.byId['iron dagger']
    W.equipment[W.SLOT.CarriedLeft] = W.byId['iron shield']
    W.stance = W.STANCE.Weapon
    W.frame()
    W.trigger('BrutalHandsWheel')
    assert(W.root, 'wheel open'); eq(W.modeStack()[1], 'Interface')
    assert(wheelText(W):find('> Weapons <', 1, true), 'opens on Weapons')
    assert(wheelText(W):find('Iron Dagger   3-8 [R]', 1, true), 'equipped marker')
    assert(not wheelText(W):find('Iron Arrow', 1, true), 'ammunition hidden')
    for _ = 1, 3 do W.key(W.KEY.RightArrow) end
    assert(wheelText(W):find('> Spells <', 1, true), 'spells wedge')
    eq(W.selectedSpell, nil)
    W.key(W.KEY.R) -- focus 1 = Fireball (sorted), R = right hand
    eq(W.equipment[W.SLOT.CarriedRight], nil, 'dagger unequipped')
    eq(W.equipment[W.SLOT.CarriedLeft], W.byId['iron shield'], 'shield kept')
    assert(wheelText(W):find('R: Fireball', 1, true), 'centre chip')
    W.trigger('BrutalHandsWheel')
    eq(W.root, nil); eq(#W.modeStack(), 0)
    W.script.eventHandlers.UiModeChanged({ newMode = nil })
    W.actionPressed.BrutalHandRight = true
    W.frame() -- press: selection only
    eq(W.selectedSpell, 'fireball'); eq(W.stance, W.STANCE.Weapon)
    W.frame() -- stance swap one frame later
    eq(W.stance, W.STANCE.Spell)
    W.playing = true
    W.frame(10)
    eq(W.self.controls.use, 0, 'no pulse during the equip clip')
    W.playing = false
    local pulses = 0
    for _ = 1, 20 do
        W.frame()
        if W.self.controls.use == 1 then pulses = pulses + 1 end
    end
    eq(pulses, 1, 'exactly one Use pulse')
    W.actionPressed.BrutalHandRight = false
    W.frame(70) -- about 1.2 s idle
    eq(W.stance, W.STANCE.Weapon, 'weapon stance restored')
end)

test('stubbed game: presets, favourites, scroll in the left hand, potion, power, save/load', function()
    local W = newWorld()
    W.equipment[W.SLOT.CarriedRight] = W.byId['iron dagger']
    W.frame()
    W.trigger('BrutalHandsWheel')
    W.key(W.KEY._1, true) -- store preset 1: dagger right, empty left
    eq(W.messages[#W.messages], 'Preset 1 saved.')
    W.key(W.KEY.DownArrow) -- Iron Claymore (row 2 after the bare hand)
    W.key(W.KEY.Enter)
    eq(W.equipment[W.SLOT.CarriedRight], W.byId['iron claymore'])
    assert(wheelText(W):find('L: Two-handed grip', 1, true), 'locked chip')
    W.key(W.KEY._1)
    eq(W.equipment[W.SLOT.CarriedRight], W.byId['iron dagger'], 'preset 1 back')
    W.key(W.KEY.DownArrow) -- Iron Dagger (row 3)
    W.key(W.KEY.Space)
    eq(W.messages[#W.messages], 'Pinned to Favourites.')
    W.key(W.KEY.RightArrow); W.key(W.KEY.RightArrow) -- Items & Scrolls
    W.key(W.KEY.F) -- first item: Restore Health (sorted before Scroll of Firebite) = use now
    eq(W.events[#W.events].name, 'UseItem'); eq(W.events[#W.events].data.object, W.byId['p_heal'])
    W.key(W.KEY.DownArrow); W.key(W.KEY.F)
    assert(wheelText(W):find('L: Scroll of Firebite', 1, true), 'scroll in the left hand')
    W.key(W.KEY._2) -- empty preset
    eq(W.messages[#W.messages], 'Preset 2 is empty.')
    W.key(W.KEY.LeftArrow); W.key(W.KEY.LeftArrow); W.key(W.KEY.LeftArrow) -- Favourites
    assert(wheelText(W):find('> Iron Dagger', 1, true), 'favourite listed')
    local saved = W.script.engineHandlers.onSave()
    eq(saved.hands.left.kind, 'enchant'); eq(saved.favourites[1].id, 'iron dagger'); eq(saved.presets[1].right.id, 'iron dagger')
    W.pad(W.PAD.B)
    eq(W.root, nil, 'B closes')
    -- Power from the wheel closes it and casts once.
    W.trigger('BrutalHandsWheelPad')
    assert(W.root, 'D-pad up opens')
    W.axis = { [1] = -0.9, [2] = -0.4 } -- right stick to the upper left: Powers
    W.frame()
    assert(wheelText(W):find('> Powers <', 1, true), 'stick picks Powers')
    W.axis = nil
    W.pad(W.PAD.Y)
    eq(W.root, nil, 'power closes the wheel'); eq(#W.modeStack(), 0)
    W.frame(3)
    eq(W.selectedSpell, 'ancestor guardian')
    -- Load into a fresh script: hands, presets and favourites come back; a lost spell empties its hand.
    local W2 = newWorld()
    saved.hands.right = { kind = 'spell', id = 'unknown spell' }
    W2.script.engineHandlers.onLoad(saved)
    W2.frame()
    local again = W2.script.engineHandlers.onSave()
    eq(again.hands.left.id, 'sc_firebite'); eq(again.hands.right, nil); eq(W2.messages[1], 'A hand lost its spell or item.')
end)

test('stubbed game: Tab and LB open the inventory; Q on an old AutoMove profile does not auto-move', function()
    local W = newWorld()
    W.frame()
    W.autoMoveKeyDown = true
    W.trigger('BrutalHandsWheel')
    eq(W.autoMove, 1, 'stock AutoMove toggled back once')
    W.autoMoveKeyDown = false
    W.modeStack()[1] = nil -- the stock Inventory handler removed the mode first
    W.trigger('Inventory')
    eq(W.root, nil); eq(W.setModeCalls, 1)
    W.modeStack()[1] = nil
    W.trigger('BrutalHandsWheel')
    W.pad(W.PAD.LeftShoulder)
    eq(W.root, nil); eq(W.setModeCalls, 2)
end)

local failed = 0
for _, t in ipairs(tests) do
    local ok, err = pcall(t.fn)
    if ok then
        print('ok   ' .. t.name)
    else
        failed = failed + 1
        print('FAIL ' .. t.name .. '\n     ' .. tostring(err))
    end
end
print(string.format('%d tests, %d failed', #tests, failed))
os.exit(failed == 0 and 0 or 1)
