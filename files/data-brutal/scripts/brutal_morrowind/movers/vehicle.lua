-- Ambient mover, local side (CUSTOM, added by movers/global.lua). The hull
-- sound loops while the mover's cell is active; the engine does not keep
-- looped 3D sounds across save/load or cell unloads, onActive restarts it.
-- ponytail: boats and gondolas only; the strider walk clip joins here in M6.
local core=require('openmw.core')
local self=require('openmw.self')
local A=require('scripts.brutal_morrowind.movers.ambient')

return {
    engineHandlers={
        onActive=function() core.sound.playSound3d(A.HULL_SOUND,self,{loop=true,volume=0.7}) end,
        onInactive=function() pcall(core.sound.stopSound3d,A.HULL_SOUND,self) end,
    },
}
