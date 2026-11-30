local Sim = require('scripts.brutal_morrowind.alife.sim.sim')
local data = require('scripts.brutal_morrowind.alife.sim.data')
local fixture = require('esm_templates')

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end

local function check(cond, msg, ...)
    if not cond then error(string.format(msg, ...), 2) end
end

-- Canonical text of a plain table (sorted keys) for equality checks.
local function dump(v)
    local t = type(v)
    if t == 'table' then
        local keys = {}
        for k in pairs(v) do keys[#keys + 1] = k end
        table.sort(keys, function(a, b)
            if type(a) == type(b) then return a < b end
            return type(a) < type(b)
        end)
        local parts = {}
        for _, k in ipairs(keys) do parts[#parts + 1] = dump(k) .. '=' .. dump(v[k]) end
        return '{' .. table.concat(parts, ',') .. '}'
    elseif t == 'number' then
        return string.format('%.17g', v)
    end
    return tostring(v)
end

local nodeById = {}
for _, n in ipairs(data.nodes) do nodeById[n.id] = n end

local function counts(sim)
    local byFaction, total = {}, 0
    for _, sq in ipairs(sim.s.squads) do
        byFaction[sq.faction] = (byFaction[sq.faction] or 0) + 1
        total = total + 1
    end
    return byFaction, total
end

local function reach(start, useSea)
    local adj = {}
    for _, e in ipairs(data.edges) do
        if useSea or not e.sea then
            adj[e.a] = adj[e.a] or {}
            adj[e.b] = adj[e.b] or {}
            table.insert(adj[e.a], e.b)
            table.insert(adj[e.b], e.a)
        end
    end
    local seen, stack = { [start] = true }, { start }
    while #stack > 0 do
        local u = table.remove(stack)
        for _, v in ipairs(adj[u] or {}) do
            if not seen[v] then
                seen[v] = true
                stack[#stack + 1] = v
            end
        end
    end
    return seen
end

test('1 graph: nodes, connectivity, fence edges', function()
    check(#data.nodes == 55, 'nodes %d', #data.nodes)
    local land, sea = 0, 0
    for _, e in ipairs(data.edges) do
        if e.sea then sea = sea + 1 else land = land + 1 end
        check(nodeById[e.a] and nodeById[e.b], 'edge with unknown node %s-%s', e.a, e.b)
    end
    check(land == 96 and sea == 2, 'edges land %d sea %d', land, sea)
    local seenLand, seenAll = reach('balmora', false), reach('balmora', true)
    for _, n in ipairs(data.nodes) do
        check(seenAll[n.id], 'node %s unreachable with sea edges', n.id)
        if n.id ~= 'dagon_fel' then check(seenLand[n.id], 'node %s unreachable over land', n.id) end
    end
    local expected = {
        ['dagoth_ur|ghostgate'] = true, ['ghostgate|odrosal'] = true, ['ald_ruhn|dagoth_ur'] = true,
        ['ald_ruhn|vemynal'] = true, ['maar_gan|vemynal'] = true, ['kogoruhn|vemynal'] = true,
        ['odrosal|wild_ashlands_east'] = true, ['tureynulal|wild_ashlands_ne'] = true,
    }
    local fence = 0
    for _, e in ipairs(data.edges) do
        local rmA, rmB = nodeById[e.a].region == 'Red Mountain', nodeById[e.b].region == 'Red Mountain'
        check((e.fence == true) == (rmA ~= rmB), 'fence flag of %s-%s', e.a, e.b)
        if e.fence then
            local key = e.a < e.b and (e.a .. '|' .. e.b) or (e.b .. '|' .. e.a)
            check(expected[key], 'unexpected fence edge %s', key)
            fence = fence + 1
        end
    end
    check(fence == 8, 'fence edges %d', fence)
    local protected = 0
    for _, n in ipairs(data.nodes) do if n.protected then protected = protected + 1 end end
    check(protected == 36, 'protected nodes %d', protected)
end)

test('2 determinism: seed 42, 1000 ticks', function()
    local a = Sim.new(data, 42, 0, { density = 'medium' })
    local b = Sim.new(data, 42, 0, { density = 'medium' })
    for h = 1, 1000 do a:advanceTo(h) end
    b:advanceTo(500)
    for h = 501, 1000 do b:advanceTo(h) end
    -- b ran 500 hours in 1 call: only 72 ticks plus a skip, so compare a with a third identical run.
    local c = Sim.new(data, 42, 0, { density = 'medium' })
    for h = 1, 1000 do c:advanceTo(h) end
    check(dump(a:serialize()) == dump(c:serialize()), 'two identical runs differ')
    check(dump(a:serialize()) ~= dump(b:serialize()), 'catch-up cap had no effect')
    local d = Sim.new(data, 43, 0, { density = 'medium' })
    for h = 1, 1000 do d:advanceTo(h) end
    check(dump(a:serialize()) ~= dump(d:serialize()), 'different seeds gave the same world')
end)

test('3 caps: 10000 ticks at each density', function()
    for _, density in ipairs({ 'low', 'medium', 'high' }) do
        for _, level in ipairs({ 0, 2 }) do
            local sim = Sim.new(data, 7, 0, { density = density })
            sim:setStoryLevel(level)
            local peak = 0
            for h = 1, 10000 do
                sim:advanceTo(h)
                local byFaction, total = counts(sim)
                check(total <= sim:globalCap(), '%s: total %d > %d at hour %d', density, total, sim:globalCap(), h)
                for f, n in pairs(byFaction) do
                    check(n <= sim:factionCap(f), '%s: %s %d > %d', density, f, n, sim:factionCap(f))
                end
                if total > peak then peak = total end
            end
            check(peak > 0, '%s: no squads at all', density)
        end
    end
end)

test('4 Q1: protected nodes and hostile goals', function()
    local sim = Sim.new(data, 11, 0, { density = 'high' })
    sim:setStoryLevel(2)
    local hostileGoal = { raid = true, capture = true, expand = true, ambush = true }
    local changes = 0
    for h = 1, 10000 do
        for _, e in ipairs(sim:advanceTo(h)) do
            if e.kind == 'ownerChanged' then
                changes = changes + 1
                check(not nodeById[e.node].protected, 'protected node %s changed owner', e.node)
            end
        end
        for _, sq in ipairs(sim.s.squads) do
            if hostileGoal[sq.goal] then
                check(not nodeById[sq.goalNode].protected, 'squad %d goal %s targets protected %s', sq.id, sq.goal, sq.goalNode)
            end
            if sq.node and nodeById[sq.node].protected then
                check(data.relations[sq.faction][sim.s.nodes[sq.node].owner] > -1,
                    'squad %d (%s) entered hostile protected node %s', sq.id, sq.faction, sq.node)
            end
        end
    end
    for _, n in ipairs(data.nodes) do
        if n.protected then check(sim.s.nodes[n.id].owner == n.owner, 'owner of %s changed', n.id) end
    end
    check(changes > 0, 'no ownership change in 10000 ticks (test would be vacuous)')
end)

test('5 Q2: quest lock stops fights at its nodes', function()
    local function fightsAt(locked)
        local sim = Sim.new(data, 5, 0, { density = 'low' })
        if locked then sim:setQuestLocks({ 'B1_UnifyUrshilaku' }) end
        local a = sim:spawnSquad('bandit_gang', 'valenvaryon')
        local b = sim:spawnSquad('ashlander_hunt', 'valenvaryon')
        for _, id in ipairs({ a, b }) do
            local sq = sim:squad(id)
            sq.goal, sq.goalNode, sq.dwell = 'garrison', 'valenvaryon', -1
        end
        local n = 0
        for _, e in ipairs(sim:advanceTo(1)) do
            if e.kind == 'fight' and e.node == 'valenvaryon' then n = n + 1 end
        end
        return n, sim
    end
    check(fightsAt(false) > 0, 'control: hostile squads at an unlocked node did not fight')
    check(fightsAt(true) == 0, 'fight at a locked node')
    local _, sim = fightsAt(true)
    for h = 2, 2000 do
        for _, e in ipairs(sim:advanceTo(h)) do
            check(not (e.kind == 'fight' and (e.node == 'urshilaku_camp' or e.node == 'valenvaryon')),
                'fight at locked node %s at hour %d', tostring(e.node), h)
        end
    end
end)

test('6 Q4: templates not essential, no mwscript', function()
    local used = {}
    for typeId, T in pairs(data.squadTypes) do
        for _, variant in ipairs(T.members) do
            for _, g in ipairs(variant) do
                for _, id in ipairs(g.ids) do
                    local draft = data.drafts[id]
                    local tpl = draft and draft.template or id
                    check(data.templates[tpl], '%s: no template data for %s', typeId, tpl)
                    used[tpl] = true
                end
            end
        end
    end
    for _, d in pairs(data.drafts) do used[d.template] = true end
    for id in pairs(used) do
        local f = fixture[id]
        check(f, 'template %s missing from the ESM fixture', id)
        check(f.essential == false, 'template %s is essential', id)
        check(f.mwscript == '' or data.allowedScripts[f.mwscript], 'template %s carries mwscript %s', id, f.mwscript)
    end
end)

test('7 catch-up: at most 72 ticks', function()
    local sim = Sim.new(data, 3, 100, {})
    local _, ticks = sim:advanceTo(100 + 10000)
    check(ticks <= 72, 'ran %d ticks', ticks)
    check(sim.s.hour == 10100, 'hour %s', tostring(sim.s.hour))
    local _, again = sim:advanceTo(10100.5)
    check(again == 0, 'fractional hour ran %d ticks', again)
end)

test('8 serialise round trip', function()
    local s = Sim.new(data, 99, 0, { density = 'high' })
    s:setStoryLevel(1)
    s:setQuestLocks({ 'B2_AhemmusaSafe' })
    for h = 1, 200 do s:advanceTo(h) end
    local saved = s:serialize()
    local function plain(v, path)
        local t = type(v)
        check(t == 'number' or t == 'string' or t == 'boolean' or t == 'table', '%s is a %s', path, t)
        if t == 'table' then
            check(getmetatable(v) == nil, '%s has a metatable', path)
            for k, x in pairs(v) do plain(x, path .. '.' .. tostring(k)) end
        end
    end
    plain(saved, 'state')
    local r = assert(Sim.deserialize(data, saved))
    for h = 201, 300 do
        s:advanceTo(h)
        r:advanceTo(h)
    end
    check(dump(s:serialize()) == dump(r:serialize()), 'round trip diverged')
    local bad, err = Sim.deserialize(data, { version = 999 })
    check(bad == nil and err, 'unknown version accepted')
    saved = s:serialize()
    table.insert(saved.squads, { id = 9999, type = 'no_such_type', faction = 'LEG', members = {}, path = {}, dwell = 0 })
    local dropped = assert(Sim.deserialize(data, saved))
    check(dropped:squad(9999) == nil, 'invalid squad kept')
end)

test('9 emission: non-SIX at Red Mountain halved', function()
    local sim = Sim.new(data, 21, 0, { density = 'high' })
    local exposed = {}
    for _, node in ipairs({ 'dagoth_ur', 'odrosal' }) do
        exposed[#exposed + 1] = sim:spawnSquad('ordinator_patrol', node)
    end
    local onFence = sim:spawnSquad('legion_patrol', 'ghostgate')
    local f = sim:squad(onFence)
    f.node, f.from, f.to, f.progress = nil, 'ghostgate', 'dagoth_ur', 0.3
    exposed[#exposed + 1] = onFence
    local safe = sim:spawnSquad('legion_patrol', 'balmora')
    local before = {}
    for _, id in ipairs(exposed) do
        local n = 0
        for _, m in ipairs(sim:squad(id).members) do if m.alive then n = n + 1 end end
        before[id] = n
    end
    local function sixAtBlight()
        local n = 0
        for _, sq in ipairs(sim.s.squads) do
            if sq.faction == 'SIX' and sq.node and nodeById[sq.node].type == 'blight' then n = n + 1 end
        end
        return n
    end
    local six0 = sixAtBlight()
    local safeAlive0 = #sim:squad(safe).members
    sim:applyEmission()
    for _, id in ipairs(exposed) do
        local sq = sim:squad(id)
        local n = 0
        if sq then for _, m in ipairs(sq.members) do if m.alive then n = n + 1 end end end
        check(n <= math.ceil(before[id] / 2), 'squad %d kept %d of %d', id, n, before[id])
    end
    check(sixAtBlight() >= six0, 'SIX at blight nodes decreased')
    local alive = 0
    for _, m in ipairs(sim:squad(safe).members) do if m.alive then alive = alive + 1 end end
    check(alive == safeAlive0, 'squad outside the zone was hit')
end)

test('10 story level 3: no SIX spawns', function()
    local sim = Sim.new(data, 8, 0, { density = 'high' })
    sim:setStoryLevel(3)
    local spawned = 0
    for h = 1, 1000 do
        for _, e in ipairs(sim:advanceTo(h)) do
            if e.kind == 'squadSpawned' and e.faction == 'SIX' then spawned = spawned + 1 end
        end
    end
    for _, e in ipairs(sim:applyEmission()) do
        if e.kind == 'squadSpawned' and e.faction == 'SIX' then spawned = spawned + 1 end
    end
    check(spawned == 0, '%d SIX spawns', spawned)
end)

local perfSeconds
test('11 performance: 90 squads, 1000 ticks <= 2.0 s', function()
    local sim = Sim.new(data, 1234, 0, { density = 'high' })
    local i = 0
    while #sim.s.squads < 90 do
        i = i + 1
        local typeId = data.squadTypeOrder[(i % #data.squadTypeOrder) + 1]
        local node = data.nodes[(i % #data.nodes) + 1]
        sim:spawnSquad(typeId, node.id)
    end
    local sum = 0
    local started = os.clock()
    for h = 1, 1000 do
        sim:advanceTo(h)
        sum = sum + #sim.s.squads
    end
    perfSeconds = os.clock() - started
    print(string.format('     performance: %.3f s for 1000 ticks, mean %.1f squads', perfSeconds, sum / 1000))
    check(perfSeconds <= 2.0, '%.3f s', perfSeconds)
end)

test('12 player hostility matrix', function()
    local H = Sim.playerHostility
    local none = H(data, {})
    for _, f in ipairs(data.factions) do
        check(none[f] == data.playerHostility[f].base, 'base of %s', f)
    end
    check(none.CAM == -2 and none.BAN == -2 and none.SIX == -2 and none.LEG == 0, 'base stances')
    local tg = H(data, { ['Thieves Guild'] = 3 })
    check(tg.SMG == 0 and tg.CAM == -2, 'thieves guild: SMG %s CAM %s', tg.SMG, tg.CAM)
    local ct = H(data, { ['camonna tong'] = 1, ['thieves guild'] = 5 })
    check(ct.CAM == 1, 'own faction must win: CAM %s', ct.CAM)
    check(H(data, { hlaalu = 3 }).CAM == -2, 'hlaalu rank 3 spared')
    check(H(data, { hlaalu = 4 }).CAM == 0, 'hlaalu rank 4 not spared')
    check(H(data, { hlaalu = 4, ['thieves guild'] = 1 }).CAM == -2, 'most hostile membership must win')
    local il = H(data, { ['imperial legion'] = 2 })
    check(il.LEG == 1 and il.HLA == 1 and il.CAR == 1 and il.SMG == -2, 'imperial legion row')
    check(H(data, { ['clan quarra'] = 1 }).TMP == -2, 'vampire and Temple')
    check(H(data, { ['imperial legion'] = 0 }).LEG == 0, 'rank 0 is not a member')
    check(Sim.squadPlayerHostility(data, 'herd_grazer', none) == 0, 'grazer stance')
    check(Sim.squadPlayerHostility(data, 'racer_flock', none) == -2, 'racer stance')
    check(Sim.squadPlayerHostility(data, 'camonna_gang', ct) == 1, 'camonna gang for a member')
end)

test('13 interface: position, grid, online, deaths', function()
    local sim = Sim.new(data, 4, 0, { density = 'low' })
    local id = sim:spawnSquad('legion_patrol', 'balmora')
    local x, y = sim:squadPosition(id)
    check(math.floor(x / 8192) == -2 and math.floor(y / 8192) == -2, 'balmora grid')
    local found = false
    for _, s in ipairs(sim:squadsInGrid(-2, -2, 0)) do found = found or s == id end
    check(found, 'squadsInGrid missed the squad')
    local sq = sim:squad(id)
    sq.node, sq.from, sq.to, sq.progress, sq.path = nil, 'balmora', 'moonmoth_fort', 0, {}
    sim:setOnline(id, true)
    local a, b = nodeById.balmora, nodeById.moonmoth_fort
    local p = sim:reportPosition(id, (a.x + b.x) / 2, (a.y + b.y) / 2)
    check(math.abs(p - 0.5) < 1e-9, 'projected progress %s', p)
    local before = sq.progress
    sim:advanceTo(1)
    check(sq.progress == before, 'online squad moved by the offline tick')
    for i = 1, #sq.members - 1 do check(#sim:reportMemberDied(id, i) == 0, 'early squadDied') end
    local ev = sim:reportMemberDied(id, #sq.members)
    check(#ev == 1 and ev[1].kind == 'squadDied' and sim:squad(id) == nil, 'last death must remove the squad')
    check(sim:squadPosition(id) == nil, 'position of a removed squad')
end)

test('14 tuning: outlaws take unprotected nodes at story level 0', function()
    -- Owner order 2026-11-30: at storyLevel 0 bandits and smugglers must sometimes capture
    -- unprotected nodes (at least 1 owner change per 500 game hours on average).
    local seeds, changes, by = 10, 0, {}
    for seed = 1, seeds do
        local sim = Sim.new(data, seed, 0, { density = 'medium' })
        for h = 1, 500 do
            for _, e in ipairs(sim:advanceTo(h)) do
                if e.kind == 'ownerChanged' then
                    check(not nodeById[e.node].protected, 'protected node %s changed owner', e.node)
                    changes = changes + 1
                    by[e.to] = (by[e.to] or 0) + 1
                end
            end
        end
    end
    print(string.format('     owner changes per 500 h at level 0: %.2f (BAN %d, SMG %d, CAM %d)',
        changes / seeds, by.BAN or 0, by.SMG or 0, by.CAM or 0))
    check(changes >= seeds, 'only %d owner changes in %d runs of 500 h', changes, seeds)
    check((by.BAN or 0) > 0 and (by.SMG or 0) > 0, 'BAN %d, SMG %d captures', by.BAN or 0, by.SMG or 0)
end)

test('15 events: fight carries factions, squadDied carries node', function()
    local sim = Sim.new(data, 5, 0, { density = 'low' })
    local a = sim:spawnSquad('bandit_gang', 'valenvaryon')
    local b = sim:spawnSquad('ashlander_hunt', 'valenvaryon')
    for _, id in ipairs({ a, b }) do
        local sq = sim:squad(id)
        sq.goal, sq.goalNode, sq.dwell = 'garrison', 'valenvaryon', -1
    end
    local fight
    for _, e in ipairs(sim:advanceTo(1)) do
        if e.kind == 'fight' and e.node == 'valenvaryon' then fight = e end
    end
    check(fight, 'no fight')
    local fa, fb = fight.a == a and 'BAN' or 'ASH', fight.b == b and 'ASH' or 'BAN'
    check(fight.aFaction == fa and fight.bFaction == fb and fight.aType and fight.bType, 'fight factions')
    local id = sim:spawnSquad('legion_patrol', 'balmora')
    local ev
    for i = 1, #sim:squad(id).members do ev = sim:reportMemberDied(id, i) end
    check(ev[1] and ev[1].kind == 'squadDied' and ev[1].node == 'balmora', 'squadDied node')
end)

return tests
