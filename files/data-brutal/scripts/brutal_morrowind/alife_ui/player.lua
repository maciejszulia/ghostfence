-- PLAYER: Red Mountain sign (HUD) and the Outlander's Ledger window.
-- Data: a snapshot from alife_ui/global.lua (I.BrutalAlife, global I.BrutalEmission),
-- or I.BrutalEmission directly when module (c) exposes it in the player context.
local self=require('openmw.self')
local core=require('openmw.core')
local ui=require('openmw.ui')
local util=require('openmw.util')
local async=require('openmw.async')
local input=require('openmw.input')
local storage=require('openmw.storage')
local I=require('openmw.interfaces')
local constants=require('scripts.omw.mwui.constants')
local B=require('scripts.brutal_morrowind.alife_ui.bindings')
local VM=require('scripts.brutal_morrowind.alife_ui.viewmodel')
local v2=util.vector2
local l10n=core.l10n('BrutalAlifeUI')
local function tr(key,args) return l10n(key,args) end
local section=storage.playerSection(B.GROUP)
local ALERT=util.color.commaString(core.getGMST('FontColor_color_negative'))
local REFRESH=.5 -- real seconds between snapshot requests
local ANCHORS={topLeft={v2(0,0),v2(8,8)},topCenter={v2(.5,0),v2(0,8)},topRight={v2(1,0),v2(-8,8)}}

local AFTERMATH=60 -- [PLACEHOLDER] real seconds the event-only aftermath stays shown (spec 5.3)
local snapshot,eventPhase,eventPhaseAt,lastRequest=nil,nil,0,-math.huge
local hud,hudKey,ledger=nil,nil,nil

local function option(key)
    local value=section:get(key)
    local default=B.DEFAULTS[key]
    if type(value)~=type(default) then return default end
    if key=='hudPosition' and not ANCHORS[value] then return default end
    if key=='hudScale' then return (value==value) and math.max(.5,math.min(2,value)) or default end
    return value
end

local function sheltered()
    local cell=self.cell
    return cell~=nil and not cell.isExterior and not cell:hasTag('QuasiExterior')
end

local function emission()
    -- BrutalEmission_Phase has no "idle" phase: drop a stale aftermath ourselves.
    if eventPhase=='aftermath' and core.getRealTime()-eventPhaseAt>AFTERMATH then eventPhase=nil end
    local em
    if I.BrutalEmission then
        em=VM.readEmission(I.BrutalEmission,self.cell,core.getGameTime()/3600,eventPhase)
    else
        em=snapshot and snapshot.emission or {available=false}
        if not em.available then em.phase=eventPhase end
    end
    em.sheltered=sheltered()
    return em
end

local function text(value,props)
    local layout={template=I.MWUI.templates.textNormal,props={text=value}}
    for k,v in pairs(props or {}) do layout.props[k]=v end
    return layout
end

local function destroyHud()
    if hud then hud:destroy();hud=nil end
    hudKey=nil
end

local function drawHud()
    local lines=option('hudEnabled') and VM.hudLines(emission(),tr) or nil
    if not lines then destroyHud();return end
    local position,scale=option('hudPosition'),option('hudScale')
    local key=position..scale
    for _,line in ipairs(lines) do key=key..'|'..line.text end
    if key==hudKey then return end
    destroyHud()
    local size=math.floor(constants.textNormalSize*scale+.5)
    local content={}
    for _,line in ipairs(lines) do
        content[#content+1]=text(line.text,{textSize=size,
            textColor=line.alert and ALERT or (line.header and constants.headerColor or nil)})
    end
    local anchor=ANCHORS[position]
    hud=ui.create{layer='HUD',name='BrutalAlifeSign',template=I.MWUI.templates.boxTransparent,
        props={relativePosition=anchor[1],anchor=anchor[1],position=anchor[2]},
        content=ui.content{{template=I.MWUI.templates.padding,content=ui.content{
            {type=ui.TYPE.Flex,props={arrange=ui.ALIGNMENT.Center},content=ui.content(content)}}}}}
    hudKey=key
end

-- Ledger window ---------------------------------------------------------------

local function column(value,width,props)
    local layout=text(value,props)
    layout.props.autoSize=false
    layout.props.size=v2(width,constants.textNormalSize+4)
    return layout
end

local function row(cells)
    return {type=ui.TYPE.Flex,props={horizontal=true},content=ui.content(cells)}
end

local function ledgerContent()
    local pos=self.position
    local view=VM.window({alife=snapshot and snapshot.alife,relations=snapshot and snapshot.relations,
        emission=emission()},pos.x,pos.y,core.getGameTime()/3600,tr)
    local c={}
    local function add(layout) c[#c+1]=layout end
    local function header(key)
        add({template=I.MWUI.templates.interval})
        add(text(tr(key),{textColor=constants.headerColor}))
        add({template=I.MWUI.templates.horizontalLine,props={size=v2(570,2),relativeSize=v2(0,0)}})
    end
    add(text(tr('LedgerTitle'),{textColor=constants.headerColor,textSize=constants.textHeaderSize+4}))
    header('LedgerSectionMountain')
    add(text(view.emission))
    header('LedgerSectionRoads')
    if view.squadsNote then add(text(view.squadsNote)) end
    for _,r in ipairs(view.squads or {}) do
        local hostile=r.stance==-2 and {textColor=ALERT} or nil
        add(row{column(r.faction,170),column(r.squad,190,hostile),column(r.direction,100),column(r.distance,110)})
    end
    header('LedgerSectionStanding')
    if view.relationsNote then add(text(view.relationsNote)) end
    local rel=view.relations or {}
    for i=1,#rel,2 do
        local cells={column(rel[i].faction,170),column(rel[i].label,110)}
        if rel[i+1] then
            cells[#cells+1]=column(rel[i+1].faction,170)
            cells[#cells+1]=column(rel[i+1].label,110,rel[i+1].value==-2 and {textColor=ALERT} or nil)
        end
        if rel[i].value==-2 then cells[2].props.textColor=ALERT end
        add(row(cells))
    end
    header('LedgerSectionRumours')
    if view.rumorsNote then add(text(view.rumorsNote)) end
    for _,r in ipairs(view.rumors or {}) do
        add(row{column(r.age,100),text(r.text)})
    end
    add({template=I.MWUI.templates.interval})
    add({template=I.MWUI.templates.box,
        events={mouseClick=async:callback(function() I.UI.removeMode('Interface') end)},
        content=ui.content{{template=I.MWUI.templates.padding,content=ui.content{text(tr('LedgerClose'))}}}})
    return {type=ui.TYPE.Flex,content=ui.content(c)}
end

local function drawLedger()
    if not ledger then return end
    ledger.layout.content=ui.content{{template=I.MWUI.templates.padding,content=ui.content{ledgerContent()}}}
    ledger:update()
end

local function closeLedger()
    if ledger then ledger:destroy();ledger=nil end
end

local function toggleLedger()
    if ledger then I.UI.removeMode('Interface');return end
    -- Like the journal: open only from gameplay, never on top of another menu.
    if I.UI.getMode()~=nil then return end
    I.UI.addMode('Interface',{windows={}})
    ledger=ui.create{layer='Windows',name='BrutalAlifeLedger',template=I.MWUI.templates.boxTransparentThick,
        props={relativePosition=v2(.5,.5),anchor=v2(.5,.5)},content=ui.content{}}
    drawLedger()
end
input.registerTriggerHandler(B.LEDGER,async:callback(toggleLedger))

return {
    engineHandlers={
        -- onFrame also runs on pause, so the open ledger keeps refreshing.
        onFrame=function()
            local now=core.getRealTime()
            if now-lastRequest<REFRESH then return end
            lastRequest=now
            if option('hudEnabled') or ledger then
                core.sendGlobalEvent('BrutalAlifeUI_Request',{player=self.object})
            end
            drawHud()
        end,
    },
    eventHandlers={
        BrutalAlifeUI_Snapshot=function(data)
            snapshot=data
            drawLedger()
        end,
        BrutalEmission_Phase=function(data)
            eventPhase=type(data)=='table' and data.phase or nil
            if eventPhase~=nil then eventPhase=tostring(eventPhase) end
            eventPhaseAt=core.getRealTime()
            hudKey=nil
        end,
        UiModeChanged=function(data)
            if ledger and data.newMode~='Interface' then closeLedger() end
        end,
    },
}
