-- A-Life player script: tells the bridge about teleports (silt strider, boat, Mark/Recall),
-- so that hostile squads do not appear next to the landing point (spec 4.6).
local self = require('openmw.self')
local core = require('openmw.core')

return {
    engineHandlers = {
        onTeleported = function() core.sendGlobalEvent('BrutalAlife_PlayerTeleported', { player = self.object }) end,
    },
}
