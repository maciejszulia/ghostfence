-- Quest-safety guard (CUSTOM, spec Q5). alife/global.lua attaches it to essential actors and to
-- actors with an mwscript while A-Life squads are online. A hit from an online A-Life actor
-- does no damage, so A-Life can never kill a quest NPC in melee or with a missile.
-- ponytail: area spell damage does not pass through onHit; a C++ hook would close that gap.
local storage = require('openmw.storage')
local I = require('openmw.interfaces')

local runtime = storage.globalSection('BrutalAlifeRuntime')

I.Combat.addOnHitHandler(function(attack)
    local attacker = attack.attacker
    local set = attacker and runtime:get('actors')
    if set and set[attacker.id] then
        attack.successful = false
        attack.damage = {}
        return false
    end
end)
