-- Twin-Hand Wheel (spec 3.2 option A): window and menu input; the model is wheel_layout.lua,
-- the game actions come from hands/player.lua through `ctx`. The game is paused while open.
-- Hand keys follow the player's bindings; menu navigation keys are fixed like vanilla menus.
local ui = require('openmw.ui')
local util = require('openmw.util')
local async = require('openmw.async')
local input = require('openmw.input')
local core = require('openmw.core')
local storage = require('openmw.storage')
local I = require('openmw.interfaces')
local constants = require('scripts.omw.mwui.constants')
local B = require('scripts.brutal_morrowind.hands.bindings')
local WL = require('scripts.brutal_morrowind.hands.wheel_layout')
local v2 = util.vector2
local l10n = core.l10n(B.L10N)
local bindingSection = storage.playerSection('OMWInputBindings')
local KEY, PAD = input.KEY, input.CONTROLLER_BUTTON
local ROWS = 12 -- item rows shown at once
local ROW = v2(360, constants.textNormalSize + 4)
local PAD_NAMES = { [PAD.A] = 'A', [PAD.B] = 'B', [PAD.X] = 'X', [PAD.Y] = 'Y', [PAD.LeftShoulder] = 'LB',
    [PAD.RightShoulder] = 'RB', [PAD.DPadUp] = 'D-pad Up', [PAD.DPadDown] = 'D-pad Down',
    [PAD.DPadLeft] = 'D-pad Left', [PAD.DPadRight] = 'D-pad Right', [PAD.Back] = 'Back', [PAD.Start] = 'Start' }

local M = {}
local root, ctx, lists = nil, nil, nil
local wedge, item, preset = 2, 1, 1 -- opens on Weapons

local function bound(id, device, button)
    local b = bindingSection:get(id)
    return type(b) == 'table' and b.device == device and b.button == button
end

local function keyName(id)
    local b = bindingSection:get(id)
    if type(b) ~= 'table' or b.button == nil then return '-' end
    if b.device == 'keyboard' then return input.getKeyName(b.button) end
    if b.device == 'controller' then return PAD_NAMES[b.button] or '?' end
    return l10n('mouseButton', { n = b.button })
end

local function text(s, props)
    local layout = { template = I.MWUI.templates.textNormal, props = { text = s } }
    for k, v in pairs(props or {}) do layout.props[k] = v end
    return layout
end

local function cb(f) return async:callback(f) end

local function button(label, onPress)
    return { template = I.MWUI.templates.box, events = { mousePress = cb(onPress) },
        content = ui.content { { template = I.MWUI.templates.padding, content = ui.content { text(label) } } } }
end

local function list() return lists[WL.WEDGES[wedge]] end

local draw

local function refresh()
    if not root then return end
    lists = WL.build(ctx.entries(), ctx.favourites())
    item = WL.clamp(item, #list())
    draw()
end

local function selectWedge(i)
    if i == wedge then return end
    wedge, item = i, 1
    draw()
end

local function selectItem(i)
    if i == item then return end -- the redraw re-sends focusGain for the same row
    item = i
    draw()
end

local function act(hand, i)
    local e = list()[i]
    if not e then return end
    ctx.assign(hand, e)
    refresh()
end

local function pin(i)
    local e = list()[i]
    if not e then return end
    ctx.togglePin(e)
    refresh()
end

local function usePreset(i, store)
    preset = i
    if store then ctx.storePreset(i) else ctx.equipPreset(i) end
    refresh()
end

local function entryName(e) return e and ctx.entryName(e) or l10n('handEmpty') end

local function wheelWidget()
    local c = {}
    for i, w in ipairs(WL.WEDGES) do
        local a, on = math.rad((i - 1) * 60), i == wedge
        local label = text((on and '> ' or '') .. l10n('wedge_' .. w) .. (on and ' <' or ''), {
            textColor = on and constants.headerColor or nil, anchor = v2(.5, .5),
            relativePosition = v2(.5 + .36 * math.sin(a), .5 - .42 * math.cos(a)) })
        label.events = { focusGain = cb(function() selectWedge(i) end), mousePress = cb(function() selectWedge(i) end) }
        c[#c + 1] = label
    end
    c[#c + 1] = { template = I.MWUI.templates.box, props = { relativePosition = v2(.5, .5), anchor = v2(.5, .5) },
        content = ui.content { { template = I.MWUI.templates.padding, content = ui.content { { type = ui.TYPE.Flex,
            content = ui.content { text(l10n('chipLeft', { item = ctx.handLabel('left') })),
                text(l10n('chipRight', { item = ctx.handLabel('right') })) } } } } } }
    return { type = ui.TYPE.Widget, props = { size = v2(460, 300) }, content = ui.content(c) }
end

local function column()
    local entries = list()
    local c = { text(l10n('wedge_' .. WL.WEDGES[wedge]), { textColor = constants.headerColor }) }
    if #entries == 0 then c[#c + 1] = text(l10n('wedgeEmpty')) end
    local first = WL.windowStart(item, #entries, ROWS)
    for i = first, math.min(#entries, first + ROWS - 1) do
        local e, on = entries[i], i == item
        local row = text((on and '> ' or '  ') .. e.name .. ((e.detail and e.detail ~= '') and ('   ' .. e.detail) or ''),
            { textColor = on and constants.headerColor or nil, autoSize = false, size = ROW })
        row.events = { focusGain = cb(function() selectItem(i) end), mousePress = cb(function(ev)
            -- Skyrim PC convention inside the menu: left button = left hand, right button = right hand.
            if ev.button == 1 then act('left', i) elseif ev.button == 3 then act('right', i)
            elseif ev.button == 2 then pin(i) end
        end) }
        c[#c + 1] = row
    end
    return { type = ui.TYPE.Flex, content = ui.content(c) }
end

local function body()
    local presets = {}
    for i = 1, WL.PRESETS do
        local p = ctx.presets()[i]
        local label = p and l10n('presetLabel', { n = i, left = entryName(p.left), right = entryName(p.right) })
            or l10n('presetEmpty', { n = i })
        presets[#presets + 1] = button((i == preset and '> ' or '') .. label, function(e) usePreset(i, e.button == 3) end)
        presets[#presets + 1] = { template = I.MWUI.templates.interval }
    end
    local names = { left = keyName('BrutalHandLeftBinding'), leftPad = keyName('BrutalHandLeftPadBinding'),
        right = keyName('BrutalHandRightBinding'), rightPad = keyName('BrutalHandRightPadBinding'),
        close = keyName('BrutalHandsWheelBinding') }
    return { type = ui.TYPE.Flex, content = ui.content {
        text(l10n('wheelTitle'), { textColor = constants.headerColor, textSize = constants.textHeaderSize + 4 }),
        { type = ui.TYPE.Flex, props = { horizontal = true }, content = ui.content {
            wheelWidget(), { template = I.MWUI.templates.interval }, column() } },
        text(l10n('helpHands', names)),
        text(l10n('helpMove')),
        text(l10n('helpPresets', names)),
        { template = I.MWUI.templates.interval },
        { type = ui.TYPE.Flex, props = { horizontal = true }, content = ui.content(presets) },
        { template = I.MWUI.templates.interval },
        { type = ui.TYPE.Flex, props = { horizontal = true }, content = ui.content {
            button(l10n('buttonInventory'), function() ctx.openInventory() end),
            { template = I.MWUI.templates.interval },
            button(l10n('buttonClose'), function() M.close(true) end) } },
    } }
end

draw = function()
    if not root then return end
    root.layout.content = ui.content { { template = I.MWUI.templates.padding, content = ui.content { body() } } }
    root:update()
end

function M.isOpen() return root ~= nil end

function M.open(context)
    if root then return end
    ctx = context
    I.UI.addMode('Interface', { windows = {} }) -- pauses the game, Esc closes it (spec 3.1)
    root = ui.create { layer = 'Windows', name = 'BrutalHandsWheel', template = I.MWUI.templates.boxTransparentThick,
        props = { relativePosition = v2(.5, .5), anchor = v2(.5, .5) }, content = ui.content {} }
    refresh()
end

-- removeMode=false when the mode is already gone (Esc, Tab, another window).
function M.close(removeMode)
    if root then root:destroy(); root = nil end
    if removeMode and I.UI.getMode() == 'Interface' then I.UI.removeMode('Interface') end
end

function M.onKeyPress(e)
    if not root then return end
    local k = e.code
    if bound('BrutalHandLeftBinding', 'keyboard', k) then act('left', item)
    elseif bound('BrutalHandRightBinding', 'keyboard', k) then act('right', item)
    elseif k == KEY.UpArrow or k == KEY.W then item = WL.clamp(item - 1, #list()); draw()
    elseif k == KEY.DownArrow or k == KEY.S then item = WL.clamp(item + 1, #list()); draw()
    elseif k == KEY.LeftArrow or k == KEY.A then selectWedge(WL.wrap(wedge - 1, #WL.WEDGES))
    elseif k == KEY.RightArrow or k == KEY.D then selectWedge(WL.wrap(wedge + 1, #WL.WEDGES))
    elseif k == KEY.Enter or k == KEY.NP_Enter then act('right', item)
    elseif k == KEY.Space then pin(item)
    else
        for i = 1, WL.PRESETS do
            if k == KEY['_' .. i] then usePreset(i, e.withShift) end
        end
    end
end

function M.onControllerButtonPress(id)
    if not root then return end
    if bound('BrutalHandLeftPadBinding', 'controller', id) then act('left', item)
    elseif bound('BrutalHandRightPadBinding', 'controller', id) then act('right', item)
    elseif id == PAD.DPadUp then item = WL.clamp(item - 1, #list()); draw()
    elseif id == PAD.DPadDown then item = WL.clamp(item + 1, #list()); draw()
    elseif id == PAD.DPadLeft or id == PAD.DPadRight then
        usePreset(WL.wrap(preset + (id == PAD.DPadLeft and -1 or 1), WL.PRESETS), false)
    elseif id == PAD.RightShoulder then usePreset(preset, true)
    elseif id == PAD.RightStick then pin(item)
    elseif id == PAD.LeftShoulder then ctx.openInventory()
    elseif id == PAD.B then M.close(true) end
end

-- The right stick picks a wedge (spec 3.2); onFrame runs while the game is paused.
function M.onFrame()
    if not root then return end
    local w = WL.wedgeAt(input.getAxisValue(input.CONTROLLER_AXIS.RightX), input.getAxisValue(input.CONTROLLER_AXIS.RightY))
    if w then selectWedge(w) end
end

return M
