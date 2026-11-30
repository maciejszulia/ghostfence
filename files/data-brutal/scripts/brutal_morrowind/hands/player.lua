-- PLAYER: Skyrim-style hands (spec DESIGN_HANDS_MAGIC_MOVERS 2.1, phase H1, Lua only) and the
-- Twin-Hand Wheel (spec 3.2, Q1). F = left hand, R and Use = right hand, X = sheathe, Q = wheel.
-- Setting off: I.Controls gets the combat controls back and stock F/R/Use/Q work as before.
-- Rules live in state.lua and wheel_layout.lua (tested in luajit); this file talks to the engine.
local self = require('openmw.self')
local core = require('openmw.core')
local types = require('openmw.types')
local input = require('openmw.input')
local async = require('openmw.async')
local storage = require('openmw.storage')
local ui = require('openmw.ui')
local animation = require('openmw.animation')
local I = require('openmw.interfaces')
local B = require('scripts.brutal_morrowind.hands.bindings')
local H = require('scripts.brutal_morrowind.hands.state')
local WL = require('scripts.brutal_morrowind.hands.wheel_layout')
local W = require('scripts.brutal_morrowind.hands.wheel')
local S = require('scripts.brutal_morrowind.settings')
local C = require('scripts.brutal_morrowind.config')
local Actor, Player, Weapon = types.Actor, types.Player, types.Weapon
local SLOT = Actor.EQUIPMENT_SLOT
local section = storage.playerSection(B.GROUP)
local l10n = core.l10n(B.L10N)
local TWO_HANDED = H.twoHandedTypes(Weapon.TYPE)
local STANCES = { [Actor.STANCE.Nothing] = 'nothing', [Actor.STANCE.Weapon] = 'weapon', [Actor.STANCE.Spell] = 'spell' }
local hasShieldBlock, setShieldBlock = pcall(function() return Actor.setShieldBlock end)
-- Use keeps "right-hand action" (spec 2.1); RMB block stays in ../player.lua.
local SOURCES = { { id = B.LEFT, hand = 'left' }, { id = B.RIGHT, hand = 'right' }, { id = 'Use', hand = 'right', use = true } }

local saved = WL.sanitize(nil) -- {hands, presets, favourites}, kept in the save
local cast, castFresh, queued, restore = nil, false, nil, nil
local overriding, blocking, validated = false, false, false
local prev, suppress = {}, {}

local function enabled()
    local v = section:get('enabled')
    if v == nil then return B.DEFAULTS.enabled end
    return v == true
end

local function stance() return STANCES[Actor.getStance(self)] or 'nothing' end
local function message(key, args) ui.showMessage(l10n(key, args)) end
local function itemName(obj) return obj.type.record(obj).name end

local function describe(obj)
    if not obj or not obj:isValid() then return nil end
    if Weapon.objectIsInstance(obj) then
        local t = Weapon.record(obj).type
        return { kind = 'weapon', obj = obj, id = obj.recordId, twoHanded = TWO_HANDED[t] or false,
            shortBlade = t == Weapon.TYPE.ShortBladeOneHand }
    elseif types.Light.objectIsInstance(obj) then
        return { kind = 'torch', obj = obj, id = obj.recordId }
    elseif types.Armor.objectIsInstance(obj) and types.Armor.record(obj).type == types.Armor.TYPE.Shield then
        return { kind = 'shield', obj = obj, id = obj.recordId }
    end
end

local function equipment()
    return { right = describe(Actor.getEquipment(self, SLOT.CarriedRight)),
        left = describe(Actor.getEquipment(self, SLOT.CarriedLeft)) }
end

local function findItem(id, except)
    for _, obj in ipairs(Actor.inventory(self):findAll(id)) do
        if obj ~= except then return obj end
    end
end

local function known(e)
    if e.kind == 'spell' or e.kind == 'power' then return Actor.spells(self)[e.id] ~= nil end
    return findItem(e.id) ~= nil
end

local function entryName(e)
    if e.kind == 'empty' then return l10n('handEmpty') end
    if e.kind == 'spell' or e.kind == 'power' then
        local r = core.magic.spells.records[e.id]
        return r and r.name or e.id
    end
    local obj = findItem(e.id)
    return obj and itemName(obj) or e.id
end

-- Spell or magic item gone (cure, quest, scroll used up): empty the hand with a message (spec 2.4).
local function validateHands()
    for _, hand in ipairs({ 'left', 'right' }) do
        if saved.hands[hand] and not known(saved.hands[hand]) then
            saved.hands[hand] = nil
            message('handLost')
        end
    end
end

local function magicAllowed()
    if not Player.getControlSwitch(self, Player.CONTROL_SWITCH.Magic) then return false end
    if Player.isWerewolf(self) then
        ui.showMessage(core.getGMST('sWerewolfRefusal'))
        return false
    end
    return true
end

-- H1 stance swap: select, spell stance, one Use pulse, weapon back after idle (state.stepCast).
local function startCast(entry, hand)
    if cast then
        queued = { entry = entry, hand = hand } -- 1 cast at a time, 1 queued (spec 2.1)
        return
    end
    if not known(entry) then
        if hand then saved.hands[hand] = nil end
        message('handLost')
        return
    end
    if not magicAllowed() then return end
    if entry.kind == 'enchant' then Actor.setSelectedEnchantedItem(self, findItem(entry.id))
    else Actor.setSelectedSpell(self, entry.id) end
    if stance() == 'weapon' and not restore then restore = { idle = 0 } end
    cast, castFresh = H.newCast(), true
end

local function draw()
    if not Player.getControlSwitch(self, Player.CONTROL_SWITCH.Fighting) then return end
    cast, queued, restore = nil, nil, nil
    Actor.setStance(self, Actor.STANCE.Weapon)
end

local function setBlock(want)
    if want == blocking or not (hasShieldBlock and setShieldBlock) then return end
    blocking = want
    -- Never lower a shield that the right mouse button holds up (../player.lua updateBlock).
    if want or not input.isMouseButtonPressed(C.blockButton) then setShieldBlock(self, want) end
end

local function controlsAllowed()
    return not core.isWorldPaused() and Player.getControlSwitch(self, Player.CONTROL_SWITCH.Controls)
        and not I.UI.getMode()
end

local function updateHands(dt)
    local allowed = controlsAllowed()
    local s = stance()
    local left, right = H.contents(equipment(), saved.hands)
    local attack, block, pulse = false, false, false
    for _, src in ipairs(SOURCES) do
        -- Edges are tracked during menus too, so a key held while a menu closes does not fire.
        local v = input.getBooleanActionValue(src.id)
        local edge = v and not prev[src.id]
        prev[src.id] = v
        if not v then suppress[src.id] = false end
        if allowed and v and not suppress[src.id] then
            local a = H.action(src.hand, left, right, s, src.use)
            if edge then
                if a == 'cast' then startCast(saved.hands[src.hand], src.hand)
                elseif a == 'castSelected' then pulse = true
                elseif a == 'draw' then draw(); suppress[src.id] = true end
            end
            if a == 'attack' then attack = true elseif a == 'block' then block = true end
        end
    end
    setBlock(allowed and block and (S.get('activeBlockEnabled') or S.get('parryEnabled')) or false)
    if not allowed then return end -- like stock playercontrols: no controls.use outside gameplay
    if cast and not castFresh then
        local r = H.stepCast(cast, s, animation.isPlaying(self, 'spellcast'), dt)
        if r == 'stance' then Actor.setStance(self, Actor.STANCE.Spell)
        elseif r == 'fire' then pulse, cast = true, nil
        elseif r == 'drop' then cast = nil end
    end
    castFresh = false
    if not cast and queued and not pulse then
        local q = queued
        queued = nil
        startCast(q.entry, q.hand)
    end
    -- Spell stance: exactly one frame of Use per cast (stock playercontrols.lua:174-177).
    if s == 'spell' then
        self.controls.use = pulse and self.ATTACK_TYPE.Any or self.ATTACK_TYPE.NoAttack
    else
        self.controls.use = (s == 'weapon' and attack) and self.ATTACK_TYPE.Any or self.ATTACK_TYPE.NoAttack
    end
    if restore then
        if s ~= 'spell' and not cast then restore = nil -- the player changed stance himself
        elseif cast or queued or pulse or animation.isPlaying(self, 'spellcast') then restore.idle = 0
        else
            restore.idle = restore.idle + dt
            if restore.idle >= H.RESTORE_DELAY then
                restore = nil
                draw()
            end
        end
    end
end

-- Wheel actions -------------------------------------------------------------------------

local function castable(record)
    local id = record.enchant
    if not id or id == '' then return false end
    local ench = core.magic.enchantments.records[id]
    local T = core.magic.ENCHANTMENT_TYPE
    return ench ~= nil and (ench.type == T.CastOnce or ench.type == T.CastOnUse)
end

local function entries()
    local eq = equipment()
    local function mark(obj)
        if eq.right and eq.right.obj == obj then return ' [R]' end
        if eq.left and eq.left.obj == obj then return ' [L]' end
        return ''
    end
    local function markHand(kind, id)
        local h = saved.hands
        if h.left and h.left.kind == kind and h.left.id == id then return ' [L]' end
        if h.right and h.right.kind == kind and h.right.id == id then return ' [R]' end
        return ''
    end
    local list = { { kind = 'empty', id = 'hand', name = l10n('handEmpty'), wedge = 'weapons' } }
    for _, obj in ipairs(Actor.inventory(self):getAll()) do
        local v = describe(obj)
        if v and v.kind == 'weapon' then
            local r = Weapon.record(obj)
            if r.type ~= Weapon.TYPE.Arrow and r.type ~= Weapon.TYPE.Bolt then
                list[#list + 1] = { kind = 'item', id = obj.recordId, obj = obj, name = r.name, wedge = 'weapons',
                    detail = string.format('%d-%d', r.chopMinDamage, r.chopMaxDamage)
                        .. (v.twoHanded and ' 2H' or '') .. mark(obj) }
            end
        elseif v then
            if v.kind == 'shield' or types.Light.record(obj).isCarriable then
                list[#list + 1] = { kind = 'item', id = obj.recordId, obj = obj, name = itemName(obj),
                    wedge = 'shields', detail = mark(obj) }
            end
        elseif types.Potion.objectIsInstance(obj) then
            list[#list + 1] = { kind = 'use', id = obj.recordId, obj = obj, name = itemName(obj), wedge = 'items',
                detail = 'x' .. obj.count }
        elseif (types.Book.objectIsInstance(obj) or types.Clothing.objectIsInstance(obj)
                or types.Armor.objectIsInstance(obj)) and castable(obj.type.record(obj)) then
            list[#list + 1] = { kind = 'enchant', id = obj.recordId, obj = obj, name = itemName(obj), wedge = 'items',
                detail = markHand('enchant', obj.recordId) }
        end
    end
    local T = core.magic.SPELL_TYPE
    for _, spell in pairs(Actor.spells(self)) do
        if spell.type == T.Spell then
            list[#list + 1] = { kind = 'spell', id = spell.id, name = spell.name, wedge = 'spells',
                detail = tostring(spell.cost) .. markHand('spell', spell.id) }
        elseif spell.type == T.Power then
            list[#list + 1] = { kind = 'power', id = spell.id, name = spell.name, wedge = 'powers' }
        end
    end
    return list
end

-- Engine view of a wheel or preset entry; nil when the player no longer has it.
local function resolve(e, except)
    if e.kind == 'empty' then return { kind = 'empty' } end
    if e.kind == 'spell' then return Actor.spells(self)[e.id] and { kind = 'spell', id = e.id } or nil end
    local obj = e.obj
    if not (obj and obj:isValid() and obj.count > 0 and obj ~= except) then obj = findItem(e.id, except) end
    if not obj then return nil end
    if e.kind == 'enchant' then return { kind = 'enchant', id = e.id } end
    return describe(obj)
end

local function applyEquipment(eq)
    local e = Actor.getEquipment(self)
    e[SLOT.CarriedRight] = eq.right and eq.right.obj or nil
    e[SLOT.CarriedLeft] = eq.left and eq.left.obj or nil
    Actor.setEquipment(self, e)
end

local function assign(hand, e)
    if e.kind == 'power' then -- powers are cast at once, not held (spec 3.2)
        W.close(true)
        startCast(WL.ref(e))
        return
    end
    if e.kind == 'use' then
        local obj = (e.obj and e.obj:isValid() and e.obj.count > 0) and e.obj or findItem(e.id)
        if obj then core.sendGlobalEvent('UseItem', { object = obj, actor = self.object }) end
        return
    end
    local item = resolve(e)
    if not item then return message('notOwned') end
    local eq = equipment()
    local plan, why = H.assign(hand, item, eq, saved.hands, S.get('dualWieldEnabled'))
    if not plan then return message(why) end
    eq, saved.hands = H.applyPlan(eq, saved.hands, plan)
    applyEquipment(eq)
end

local function equipPreset(i)
    local p = saved.presets[i]
    if not p then return message('presetMissing', { n = i }) end
    local eq, hands, dualWield = equipment(), saved.hands, S.get('dualWieldEnabled')
    for _, hand in ipairs({ 'right', 'left' }) do
        local item = resolve(p[hand] or { kind = 'empty' }, hand == 'left' and eq.right and eq.right.obj or nil)
        local plan = item and H.assign(hand, item, eq, hands, dualWield)
        if plan then eq, hands = H.applyPlan(eq, hands, plan)
        elseif not item then message('notOwned') end
    end
    saved.hands = hands
    applyEquipment(eq)
end

local function handLabel(hand)
    local eq = equipment()
    local left, right = H.contents(eq, saved.hands)
    local c = hand == 'left' and left or right
    if c == 'locked' then return l10n('handLocked') end
    if c == 'empty' then return l10n('handEmpty') end
    if saved.hands[hand] then return entryName(saved.hands[hand]) end
    return itemName(eq[hand].obj)
end

local function openInventory()
    W.close(false)
    I.UI.setMode(I.UI.MODE.Interface)
end

local ctx = {
    entries = entries, entryName = entryName, handLabel = handLabel, assign = assign,
    favourites = function() return saved.favourites end,
    presets = function() return saved.presets end,
    togglePin = function(e)
        local r = WL.toggleFavourite(saved.favourites, e)
        message(r == 'added' and 'pinAdded' or r == 'removed' and 'pinRemoved' or 'pinFull')
    end,
    equipPreset = equipPreset,
    storePreset = function(i)
        saved.presets[i] = WL.capture(equipment(), saved.hands)
        message('presetStored', { n = i })
    end,
    openInventory = openInventory,
}

local function openWheel()
    if not enabled() or W.isOpen() or I.UI.getMode() ~= nil then return end
    if not Player.getControlSwitch(self, Player.CONTROL_SWITCH.Controls) or not Player.isCharGenFinished(self) then return end
    -- An old profile keeps AutoMove on Q (bindingsmanager.cpp:282). Its native action reaches
    -- Lua before the key event (keyboardmanager.cpp:59 before :63), so the stock handler has
    -- already toggled auto-move: toggle it back while gameplay controls still accept it.
    if input.isActionPressed(input.ACTION.AutoMove) then input.activateTrigger('AutoMove') end
    W.open(ctx)
end

input.registerTriggerHandler(B.WHEEL, async:callback(function()
    if W.isOpen() then W.close(true) else openWheel() end
end))
input.registerTriggerHandler(B.WHEEL_PAD, async:callback(openWheel)) -- D-pad up scrolls once open

-- Tab in the wheel: the stock Inventory handler (registered first) has just closed the
-- wheel's mode; open the full inventory in its place (spec 3.2).
input.registerTriggerHandler('Inventory', async:callback(function()
    if W.isOpen() and I.UI.getMode() == nil then openInventory() end
end))

input.registerTriggerHandler(B.SHEATHE, async:callback(function()
    if not enabled() or not controlsAllowed() then return end
    cast, queued, restore = nil, nil, nil
    local was = Actor.getStance(self)
    if was == Actor.STANCE.Nothing then return end
    Actor.setStance(self, Actor.STANCE.Nothing)
    -- Same wipe request as the stock ToggleWeapon handler (playercontrols.lua:157-163).
    if was == Actor.STANCE.Weapon and Actor.getStance(self) == Actor.STANCE.Nothing then
        Player._requestWeaponWipe(self)
    end
end))

local function syncEnabled()
    local on = enabled()
    if on ~= overriding then
        overriding = on
        I.Controls.overrideCombatControls(on)
        if not on then
            cast, queued, restore = nil, nil, nil
            setBlock(false)
            W.close(true)
        end
    end
    return on
end

return {
    engineHandlers = {
        onFrame = function(dt)
            if not syncEnabled() then return end
            if not validated then validated = true; validateHands() end
            updateHands(dt)
            W.onFrame()
        end,
        onKeyPress = function(e) W.onKeyPress(e) end,
        onControllerButtonPress = function(id) W.onControllerButtonPress(id) end,
        onSave = function()
            return { version = 1, hands = saved.hands, presets = saved.presets, favourites = saved.favourites }
        end,
        onLoad = function(data)
            saved = WL.sanitize(data)
            validated = false
        end,
    },
    eventHandlers = {
        UiModeChanged = function(data)
            if W.isOpen() and data.newMode ~= 'Interface' then W.close(false) end
        end,
    },
}
