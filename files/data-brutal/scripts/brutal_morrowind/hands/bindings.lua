-- Shared by MENU and PLAYER, same pattern as ../input_bindings.lua: actions and triggers
-- exist before the binding renderer or the player resolver looks them up. Each default
-- is written once; a binding the player cleared stays cleared after a reload.
-- The player rebinds them in Options > Scripts > Brutal Morrowind > Two hands.
local input = require('openmw.input')
local storage = require('openmw.storage')
local L10N = 'BrutalHands'
local LEFT, RIGHT = 'BrutalHandLeft', 'BrutalHandRight'
local SHEATHE, WHEEL, WHEEL_PAD = 'BrutalHandsSheathe', 'BrutalHandsWheel', 'BrutalHandsWheelPad'
for _, key in ipairs({ LEFT, RIGHT }) do
    if not input.actions[key] then
        input.registerAction { key = key, type = input.ACTION_TYPE.Boolean, defaultValue = false,
            l10n = L10N, name = key .. '_name', description = key .. '_description' }
    end
end
for _, key in ipairs({ SHEATHE, WHEEL, WHEEL_PAD }) do
    if not input.triggers[key] then
        input.registerTrigger { key = key, l10n = L10N, name = key .. '_name', description = key .. '_description' }
    end
end
local bindings = storage.playerSection('OMWInputBindings')
local initialized = storage.playerSection('BrutalMorrowindBindingDefaults')
bindings:setLifeTime(storage.LIFE_TIME.Persistent)
initialized:setLifeTime(storage.LIFE_TIME.Persistent)
local KEY, PAD = input.KEY, input.CONTROLLER_BUTTON
-- Binding id (setting key), type, action/trigger, device, default button.
local BINDINGS = {
    { 'BrutalHandLeftBinding', 'action', LEFT, 'keyboard', KEY.F },
    { 'BrutalHandRightBinding', 'action', RIGHT, 'keyboard', KEY.R },
    { 'BrutalHandsSheatheBinding', 'trigger', SHEATHE, 'keyboard', KEY.X },
    { 'BrutalHandsWheelBinding', 'trigger', WHEEL, 'keyboard', KEY.Q },
    { 'BrutalHandLeftPadBinding', 'action', LEFT, 'controller', PAD.X },
    { 'BrutalHandRightPadBinding', 'action', RIGHT, 'controller', PAD.Y },
    { 'BrutalHandsSheathePadBinding', 'trigger', SHEATHE, 'controller', PAD.DPadDown },
    { 'BrutalHandsWheelPadBinding', 'trigger', WHEEL_PAD, 'controller', PAD.DPadUp },
}
for _, b in ipairs(BINDINGS) do
    local id = b[1]
    if not initialized:get(id) then
        if bindings:get(id) == nil then
            bindings:set(id, { device = b[4], button = b[5], type = b[2], key = b[3] })
        end
        initialized:set(id, true)
    end
end
return { L10N = L10N, GROUP = 'SettingsBrutalHands', LEFT = LEFT, RIGHT = RIGHT, SHEATHE = SHEATHE,
    WHEEL = WHEEL, WHEEL_PAD = WHEEL_PAD, BINDINGS = BINDINGS, DEFAULTS = { enabled = true } }
