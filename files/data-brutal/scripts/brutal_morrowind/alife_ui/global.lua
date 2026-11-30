-- GLOBAL relay for the Outlander's Ledger. I.BrutalAlife and a global
-- I.BrutalEmission are visible only to global scripts, so the PLAYER UI asks
-- here and gets a plain-data snapshot back. Works with both modules absent;
-- the standing table needs only the pure A-Life core (Sim.playerHostility).
local world=require('openmw.world')
local types=require('openmw.types')
local I=require('openmw.interfaces')
local VM=require('scripts.brutal_morrowind.alife_ui.viewmodel')
local warned={}
local function warn(name,err)
    if warned[name] then return end
    warned[name]=true
    print(('[BrutalAlifeUI] %s failed: %s'):format(name,tostring(err)))
end
-- Player's vanilla faction ranks for Sim.playerHostility (rank 0 = not a member).
local function playerRanks(player)
    local ranks={}
    for _,id in pairs(types.NPC.getFactions(player)) do ranks[id]=types.NPC.getFactionRank(player,id) end
    return ranks
end
local function onRequest(data)
    local player=data and data.player
    if not (player and player:isValid()) then return end
    local pos=player.position
    local hour=world.getGameTime()/3600
    player:sendEvent('BrutalAlifeUI_Snapshot',{
        alife=VM.readAlife(I.BrutalAlife,pos.x,pos.y,warn),
        relations=VM.playerRelations(VM.try(playerRanks,warn,'playerRanks',player),warn),
        emission=VM.readEmission(I.BrutalEmission,player.cell,hour,nil,warn),
    })
end
return {eventHandlers={BrutalAlifeUI_Request=onRequest}}
