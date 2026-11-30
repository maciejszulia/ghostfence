-- Shared by MENU and PLAYER, same pattern as ../input_bindings.lua: the trigger
-- exists before the binding renderer or the player resolver looks it up.
-- The player rebinds it in Options > Scripts > Brutal Morrowind > A-Life UI.
local input=require('openmw.input')
local storage=require('openmw.storage')
local LEDGER='BrutalAlifeLedger'
local BINDING='BrutalAlifeLedgerBinding'
local GROUP='SettingsBrutalAlifeUI'
if not input.triggers[LEDGER] then
    input.registerTrigger{key=LEDGER,l10n='BrutalAlifeUI',name='ledgerBindingTrigger',description='ledgerBindingTriggerDescription'}
end
local bindings=storage.playerSection('OMWInputBindings')
local initialized=storage.playerSection('BrutalMorrowindBindingDefaults')
bindings:setLifeTime(storage.LIFE_TIME.Persistent)
initialized:setLifeTime(storage.LIFE_TIME.Persistent)
-- Default L ("Ledger") on first installation only; a cleared binding stays cleared.
if not initialized:get(BINDING) then
    if bindings:get(BINDING)==nil then
        bindings:set(BINDING,{device='keyboard',button=input.KEY.L,type='trigger',key=LEDGER})
    end
    initialized:set(BINDING,true)
end
return {LEDGER=LEDGER,BINDING=BINDING,GROUP=GROUP,
    DEFAULTS={hudEnabled=true,hudPosition='topCenter',hudScale=1,ledgerBinding=BINDING}}
