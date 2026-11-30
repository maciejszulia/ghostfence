-- Options > Scripts > Brutal Morrowind: Red Mountain Emission.
-- Permanent player storage; the player script validates every value.
local I=require('openmw.interfaces')
local L=require('scripts.brutal_morrowind.emission.logic')
local D=L.DEFAULTS
local CTX='BrutalEmission'
I.Settings.registerPage{key='BrutalEmission',l10n=CTX,name='PageName',description='PageDescription'}
local function setting(key,renderer,argument)
    return {key=key,renderer=renderer,argument=argument,name=key,description=key..'Description',default=D[key]}
end
local function int(lo,hi) return {integer=true,min=lo,max=hi} end
I.Settings.registerGroup{key='SettingsBrutalEmission',page='BrutalEmission',l10n=CTX,name='GroupName',
    permanentStorage=true,settings={
        setting('enabled','checkbox'),
        setting('mode','select',{l10n=CTX,items=L.MODES}),
        setting('intervalMinHours','number',int(12,240)),
        setting('intervalMaxHours','number',int(12,480)),
        setting('warningSeconds','number',int(30,300)),
        setting('damagePerSecondPct','number',int(0,20)),
        setting('dreamThresholdPct','number',int(1,90)),
        setting('diseaseChancePct','number',int(0,100)),
        setting('affectsAlife','checkbox'),
    }}
