-- Host-side unit tests of the A-Life simulation core (pure Lua, no game needed).
-- Usage from the repository root: luajit scripts/data/alife_tests/run.lua
local root = (arg and arg[0] or ''):match('^(.*)scripts/data/alife_tests/run%.lua$') or './'
package.path = root .. 'files/data-brutal/?.lua;' .. root .. 'scripts/data/alife_tests/?.lua;' .. package.path

local tests = require('test_sim')
local passed, failed = 0, 0
for _, t in ipairs(tests) do
    local started = os.clock()
    local ok, err = xpcall(t.fn, debug.traceback)
    local took = os.clock() - started
    if ok then
        passed = passed + 1
        print(string.format('PASS %-40s %.3f s', t.name, took))
    else
        failed = failed + 1
        print(string.format('FAIL %-40s %s', t.name, tostring(err)))
    end
end
print(string.format('%d tests, %d passed, %d failed', #tests, passed, failed))
os.exit(failed == 0 and 0 or 1)
