-- Menu-side runner of the A-Life in-game tests (needs a menu script for save and load).
local testing = require('testing_util')
local menu = require('openmw.menu')

local SAVE = 'alife save load'

testing.registerMenuTest('A-Life online bridge', function()
    menu.newGame()
    coroutine.yield()
    for _, name in ipairs({ 'setup', 'spawn', 'death', 'despawn', 'interior', 'quest guard', 'online fight', 'record cache',
        'disabled', 'time jump', 'save - prepare' }) do
        testing.runGlobalTest('[alife] ' .. name)
    end
    menu.saveGame(SAVE)
    coroutine.yield()
    local dir = menu.getCurrentSaveDir()
    local file
    for name in pairs(menu.getSaves(dir)) do file = file or name end
    menu.loadGame(dir, file)
    for _ = 1, 10 do coroutine.yield() end
    testing.runGlobalTest('[alife] save - verify')
    menu.deleteGame(dir, file)
end)

return {
    engineHandlers = { onFrame = testing.makeUpdateMenu() },
    eventHandlers = testing.menuEventHandlers,
}
