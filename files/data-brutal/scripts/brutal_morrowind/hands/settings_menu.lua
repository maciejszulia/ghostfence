-- Options > Scripts > Brutal Morrowind: group "Two hands". Off = stock F/R/Q controls.
local I = require('openmw.interfaces')
local B = require('scripts.brutal_morrowind.hands.bindings')
local settings = {
    { key = 'enabled', renderer = 'checkbox', name = 'enabled', description = 'enabledDescription',
        default = B.DEFAULTS.enabled },
}
for _, b in ipairs(B.BINDINGS) do
    settings[#settings + 1] = { key = b[1], renderer = 'inputBinding', name = b[1], description = 'bindingDescription',
        default = b[1], argument = { key = b[3], type = b[2] } }
end
I.Settings.registerGroup { key = B.GROUP, page = 'BrutalMorrowind', l10n = B.L10N, name = 'GroupName',
    description = 'GroupDescription', permanentStorage = true, settings = settings }
