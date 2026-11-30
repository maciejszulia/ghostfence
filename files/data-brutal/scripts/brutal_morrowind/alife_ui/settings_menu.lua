-- Options > Scripts > Brutal Morrowind: group "A-Life UI".
local I=require('openmw.interfaces')
local B=require('scripts.brutal_morrowind.alife_ui.bindings')
local L='BrutalAlifeUI'
local D=B.DEFAULTS
I.Settings.registerGroup{key=B.GROUP,page='BrutalMorrowind',l10n=L,name='GroupName',description='GroupDescription',
    permanentStorage=true,settings={
    {key='hudEnabled',renderer='checkbox',name='hudEnabled',description='hudEnabledDescription',default=D.hudEnabled},
    {key='hudPosition',renderer='select',name='hudPosition',description='hudPositionDescription',default=D.hudPosition,
        argument={l10n=L,items={'topLeft','topCenter','topRight'}}},
    {key='hudScale',renderer='number',name='hudScale',description='hudScaleDescription',default=D.hudScale,
        argument={min=.5,max=2}},
    {key='ledgerBinding',renderer='inputBinding',name='ledgerBinding',description='ledgerBindingDescription',
        default=D.ledgerBinding,argument={key=B.LEDGER,type='trigger'}},
}}
