-- Pure rules of the two hands (spec DESIGN_HANDS_MAGIC_MOVERS 2.1, phase H1).
-- No openmw.* here: scripts/data/hands_tests/run.lua runs this file in luajit.
--
-- Equipment view (built by hands/player.lua from the engine):
--   eq.right = nil | {kind='weapon', obj, id, twoHanded, shortBlade}
--   eq.left  = nil | {kind='weapon'|'shield'|'torch', obj, id}
-- Hand entries (saved): hands.left / hands.right = nil | {kind='spell'|'enchant', id}
-- Stance: 'nothing' | 'weapon' | 'spell'.
local M = {}

M.RESTORE_DELAY = 1.0 -- [PLACEHOLDER] s of idle in spell stance before the weapon comes back (spec 2.2 H1)
M.EQUIP_GRACE = 2.0 -- [PLACEHOLDER] s; fire without a seen 'spellcast' equip clip after this
M.CAST_TIMEOUT = 4.0 -- [PLACEHOLDER] s; a cast that cannot start by then is dropped

local TWO_HANDED = { 'LongBladeTwoHand', 'BluntTwoClose', 'BluntTwoWide', 'SpearTwoWide', 'AxeTwoHand',
    'MarksmanBow', 'MarksmanCrossbow' }

-- Set of two-handed weapon type numbers for the given types.Weapon.TYPE table.
function M.twoHandedTypes(TYPE)
    local set = {}
    for _, name in ipairs(TWO_HANDED) do set[TYPE[name]] = true end
    return set
end

-- What each hand holds: 'spell', 'enchant', 'weapon', 'weapon2h', 'shield', 'torch', 'locked', 'empty'.
function M.contents(eq, hands)
    local right
    if hands.right then right = hands.right.kind
    elseif eq.right then right = eq.right.twoHanded and 'weapon2h' or 'weapon'
    else right = 'empty' end
    local left
    if right == 'weapon2h' then left = 'locked'
    elseif hands.left then left = hands.left.kind
    elseif eq.left then left = eq.left.kind
    else left = 'empty' end
    return left, right
end

-- Action of one hand key (F = left, R and Use = right) on press and while held.
-- 'cast' (hand spell, stance swap), 'castSelected' (stock Use in spell stance),
-- 'draw' (weapon stance), 'attack' (hold), 'block' (hold), 'none'.
function M.action(hand, left, right, stance, isUse)
    -- Use in the sheathed stance does nothing, as in stock; the fork's object grab throws with it.
    if isUse and stance == 'nothing' then return 'none' end
    local c = hand == 'left' and left or right
    if c == 'spell' or c == 'enchant' then return 'cast' end
    if isUse and stance == 'spell' then return 'castSelected' end
    if stance ~= 'weapon' then return 'draw' end
    if c == 'weapon' or c == 'weapon2h' then return 'attack' end
    if c == 'shield' then return 'block' end
    -- Fists: both hands empty, the clip alternates them.
    if c == 'empty' and right == 'empty' then return 'attack' end
    -- ponytail: a torch does nothing yet; torch bash reuses the shield-bash flow later (spec 2.1).
    return 'none'
end

-- Plan of putting `item` into `hand`. item: an equipment view, {kind='spell'|'enchant', id}
-- or {kind='empty'}. Returns a plan or nil plus an l10n message key.
-- Plan fields: hand (where it went), equipRight/equipLeft (view to equip, false = unequip,
-- nil = unchanged), handRight/handLeft (entry, false = clear, nil = unchanged).
function M.assign(hand, item, eq, hands, dualWield)
    local p = { hand = hand }
    local k = item.kind
    if k == 'empty' then
        if hand == 'right' then p.handRight, p.equipRight = false, false
        else p.handLeft, p.equipLeft = false, false end
        return p
    end
    if k == 'spell' or k == 'enchant' then
        local entry = { kind = k, id = item.id }
        if hand == 'right' then
            p.handRight = entry
            if eq.right then p.equipRight = false end
        else
            p.handLeft = entry
            if eq.left then p.equipLeft = false end
            -- A two-handed weapon fills the left hand: a left spell takes it away (Skyrim).
            if eq.right and eq.right.twoHanded and not hands.right then p.equipRight = false end
        end
        return p
    end
    if k == 'shield' or k == 'torch' then
        p.hand, p.equipLeft, p.handLeft = 'left', item, false
        if eq.right and eq.right.twoHanded and not hands.right then p.equipRight = false end
        return p
    end
    if k ~= 'weapon' then return nil, 'cannotHold' end
    if item.twoHanded then
        p.hand, p.equipRight, p.handRight, p.handLeft = 'right', item, false, false
        if eq.left then p.equipLeft = false end
        return p
    end
    if hand == 'left' then
        -- H1: only the fork's second short blade goes left (character.cpp:2704-2730); H5 adds more.
        if not item.shortBlade then return nil, 'leftOnlyDagger' end
        if not dualWield then return nil, 'leftNeedsDualWield' end
        local rightBlade = not hands.right and eq.right and eq.right.shortBlade
        if rightBlade then
            if eq.right.obj == item.obj then return nil, 'sameItem' end
            p.equipLeft, p.handLeft = item, false
            return p
        end
        p.hand = 'right' -- no short blade on the right: the dagger moves there (spec 2.1)
    end
    p.equipRight, p.handRight = item, false
    if eq.left and (eq.left.obj == item.obj or (eq.left.kind == 'weapon' and not item.shortBlade)) then
        p.equipLeft = false
    end
    return p
end

-- Equipment view and hands after a plan (for presets: several plans in a row).
function M.applyPlan(eq, hands, p)
    local e = { right = eq.right, left = eq.left }
    local h = { right = hands.right, left = hands.left }
    if p.equipRight ~= nil then e.right = p.equipRight or nil end
    if p.equipLeft ~= nil then e.left = p.equipLeft or nil end
    if p.handRight ~= nil then h.right = p.handRight or nil end
    if p.handLeft ~= nil then h.left = p.handLeft or nil end
    return e, h
end

-- Stance-swap cast (H1). The engine casts when `controls.use` is set while the spell
-- stance is equipped (character.cpp:3175-3201) and repeats while it stays set, so the
-- caller pulses it exactly once on 'fire': a lost pulse costs a key press, never a second cast.
function M.newCast()
    return { phase = 'select', t = 0 }
end

-- stance: current stance; playing: the 'spellcast' group plays (equip or cast clip).
-- Returns 'wait', 'stance' (caller sets the spell stance now), 'fire' or 'drop'.
function M.stepCast(c, stance, playing, dt)
    c.t = c.t + dt
    if c.t > M.CAST_TIMEOUT then return 'drop' end
    if c.phase == 'select' then
        -- setSelectedSpell is a delayed action, setStance(Spell) refuses without a selection
        -- (types/actor.cpp setStance): ask for the stance one frame after the selection.
        if stance ~= 'spell' then
            c.phase, c.equipAt = 'equip', c.t
            return 'stance'
        end
        c.phase = 'busy'
    elseif c.phase == 'equip' then
        if stance ~= 'spell' then return 'drop' end
        if playing then c.phase = 'busy'; return 'wait' end
        if c.t - c.equipAt >= M.EQUIP_GRACE then return 'fire' end
        return 'wait'
    end
    if stance ~= 'spell' then return 'drop' end
    if playing then return 'wait' end -- equip clip or an earlier cast still runs
    return 'fire'
end

return M
