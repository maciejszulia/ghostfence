-- A-Life offline simulation core: squads, goals, paths, abstract combat, ownership, respawn,
-- emission effect and serialisation. Pure Lua: no openmw.* modules. Time, the RNG seed and
-- the saved state come in as arguments; module (b) drives it from the global script.
local Rng = require('scripts.brutal_morrowind.alife.sim.rng')

local Sim = {}
Sim.__index = Sim

local STATE_VERSION = 1
local ATTACK_GOALS = { raid = true, ambush = true, hunt = true }
local DENSITIES = { low = true, medium = true, high = true }
local GOLDEN_ANGLE = 2.399963229728653

local floor, ceil, min, max = math.floor, math.ceil, math.min, math.max

-- Lookup tables derived from the static data, cached per data table.
local indexCache = setmetatable({}, { __mode = 'k' })

local function buildIndex(data)
    local ix = indexCache[data]
    if ix then return ix end
    local C = data.constants
    ix = { node = {}, adj = {}, edge = {}, edgeOrder = {}, redMountain = {} }
    for _, n in ipairs(data.nodes) do
        ix.node[n.id] = n
        ix.adj[n.id] = {}
        ix.edge[n.id] = {}
        ix.redMountain[n.id] = n.region == data.redMountainRegion
    end
    for i, e in ipairs(data.edges) do
        local hours = e.d * (e.sea and C.seaHoursPerCell or C.hoursPerCell)
        local info = { a = e.a, b = e.b, hours = hours, sea = e.sea or false, fence = e.fence or false, order = i }
        ix.edgeOrder[i] = info
        ix.edge[e.a][e.b] = info
        ix.edge[e.b][e.a] = info
        table.insert(ix.adj[e.a], { to = e.b, edge = info })
        table.insert(ix.adj[e.b], { to = e.a, edge = info })
    end
    indexCache[data] = ix
    return ix
end

local function copy(v)
    if type(v) ~= 'table' then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = copy(x) end
    return t
end

local function aliveCount(sq)
    local n = 0
    for _, m in ipairs(sq.members) do
        if m.alive then n = n + 1 end
    end
    return n
end

-- Kills the last k living members; returns the number killed.
local function kill(sq, k)
    local killed = 0
    for i = #sq.members, 1, -1 do
        if killed >= k then break end
        if sq.members[i].alive then
            sq.members[i].alive = false
            killed = killed + 1
        end
    end
    return killed
end

-- Construction ---------------------------------------------------------------------------

local function newSim(data)
    local self = setmetatable({}, Sim)
    self.data = data
    self.ix = buildIndex(data)
    self.C = data.constants
    self._pathCache = {}
    self._byId = {}
    self._locked = {}
    return self
end

-- options = { density = 'low'|'medium'|'high', factions = { LEG = true, ... } (nil = all),
--             storyLevel = 0..3 (story level used for the initial seeding) }
function Sim.new(data, seed, hourNow, options)
    options = options or {}
    local self = newSim(data)
    local density = DENSITIES[options.density] and options.density or 'medium'
    local factions
    if type(options.factions) == 'table' then
        factions = {}
        for _, f in ipairs(data.factions) do factions[f] = options.factions[f] and true or false end
    end
    local hour = tonumber(hourNow) or 0
    self.rng = Rng.new(seed)
    self.s = {
        version = STATE_VERSION,
        hour = hour,
        respawnAt = hour + self.C.respawnHours,
        storyLevel = 0,
        nextId = 1,
        density = density,
        factions = factions,
        questLocks = {},
        nodes = {},
        squads = {},
    }
    for _, n in ipairs(data.nodes) do
        self.s.nodes[n.id] = { owner = n.owner, captureHours = 0 }
    end
    self:setStoryLevel(options.storyLevel or 0)
    self:_seed()
    return self
end

-- Relations and permissions ----------------------------------------------------------------

function Sim:_rel(a, b)
    return self.data.relations[a][b]
end

function Sim:_canAttack(a, b)
    local r = self:_rel(a.faction, b.faction)
    if r > -1 or (r == -1 and not ATTACK_GOALS[a.goal]) then return false end
    local escort = self.data.spareEscorted[a.faction]
    if escort then
        for _, m in ipairs(b.members) do
            if m.alive and m.recordKey == escort then return false end
        end
    end
    return true
end

function Sim:_hostile(a, b)
    return self:_canAttack(a, b) or self:_canAttack(b, a)
end

function Sim:_factionEnabled(f)
    return self.s.factions == nil or self.s.factions[f] == true
end

-- Q1: a squad never enters a protected node whose owner it is hostile to.
function Sim:_nodeOk(faction, nodeId)
    local n = self.ix.node[nodeId]
    return not (n.protected and self:_rel(faction, self.s.nodes[nodeId].owner) <= -1)
end

function Sim:_edgeOk(T, e)
    if e.sea then return T.sea == true end
    if e.fence then
        if T.faction == 'SIX' then return self.s.storyLevel >= 1 end
        return T.fence == true and (e.a == 'ghostgate' or e.b == 'ghostgate')
    end
    return true
end

-- Dijkstra over permitted edges (travel hours). Valid for a whole story level: protected
-- nodes never change owner, so permissions only depend on the type and the story level.
function Sim:_paths(typeId, source)
    local key = typeId .. '|' .. self.s.storyLevel .. '|' .. source
    local cached = self._pathCache[key]
    if cached then return cached end
    local T = self.data.squadTypes[typeId]
    local nodes = self.data.nodes
    local dist, hops, prev, done = { [source] = 0 }, { [source] = 0 }, {}, {}
    while true do
        local u, best
        for _, n in ipairs(nodes) do
            local d = dist[n.id]
            if d and not done[n.id] and (best == nil or d < best) then u, best = n.id, d end
        end
        if not u then break end
        done[u] = true
        for _, a in ipairs(self.ix.adj[u]) do
            local v = a.to
            if not done[v] and self:_edgeOk(T, a.edge) and self:_nodeOk(T.faction, v) then
                local nd = best + a.edge.hours
                if dist[v] == nil or nd < dist[v] - 1e-9 then
                    dist[v], hops[v], prev[v] = nd, hops[u] + 1, u
                end
            end
        end
    end
    cached = { dist = dist, hops = hops, prev = prev }
    self._pathCache[key] = cached
    return cached
end

local function buildPath(paths, target)
    local rev = {}
    local n = target
    while paths.prev[n] do
        rev[#rev + 1] = n
        n = paths.prev[n]
    end
    local path = {}
    for i = #rev, 1, -1 do path[#path + 1] = rev[i] end
    return path
end

-- Caps -----------------------------------------------------------------------------------

function Sim:globalCap()
    return self.C.globalCap[self.s.density]
end

function Sim:factionCap(f)
    local cap = self:globalCap() * self.C.factionShare[f]
    if f == 'SIX' and self.s.storyLevel >= 2 then cap = cap * self.C.sixCapBonus end
    return max(1, floor(cap + 0.5))
end

function Sim:_counts()
    local byFaction, total = {}, 0
    for _, sq in ipairs(self.s.squads) do
        byFaction[sq.faction] = (byFaction[sq.faction] or 0) + 1
        total = total + 1
    end
    return byFaction, total
end

function Sim:_squadsAtNode(nodeId)
    local n = 0
    for _, sq in ipairs(self.s.squads) do
        if sq.node == nodeId then n = n + 1 end
    end
    return n
end

-- Spawning -------------------------------------------------------------------------------

function Sim:_templateOf(recordKey)
    local draft = self.data.drafts[recordKey]
    return self.data.templates[draft and draft.template or recordKey]
end

function Sim:_spawn(typeId, nodeId, events)
    local T = self.data.squadTypes[typeId]
    local rng = self.rng
    local variant = T.members[rng:int(1, #T.members)]
    local members = {}
    for _, g in ipairs(variant) do
        for _ = 1, rng:int(g.min, g.max) do
            local id = g.ids[rng:int(1, #g.ids)]
            local tpl = self:_templateOf(id)
            members[#members + 1] = { recordKey = id, level = tpl and tpl.level or 1, alive = true }
        end
    end
    local s = self.s
    local sq = {
        id = s.nextId, type = typeId, faction = T.faction, members = members,
        node = nodeId, path = {}, homeNode = nodeId, dwell = 0, online = false, lastFightHour = -1,
    }
    s.nextId = s.nextId + 1
    s.squads[#s.squads + 1] = sq
    self._byId[sq.id] = sq
    if events then
        events[#events + 1] = { kind = 'squadSpawned', id = sq.id, type = typeId, faction = T.faction, node = nodeId }
    end
    return sq
end

-- Squad types that faction f may spawn at node n now.
function Sim:_spawnTypes(n, f)
    local out = {}
    local L = self.s.storyLevel
    if f == 'SIX' and L >= 3 then return out end
    local owner = self.s.nodes[n.id].owner
    for _, typeId in ipairs(self.data.squadTypeOrder) do
        local T = self.data.squadTypes[typeId]
        local ok = T.faction == f and L >= (T.minStory or 0)
        if ok then
            if T.anyOwner then
                ok = self:_rel(f, owner) >= 0 and self:_rel(owner, f) >= 0
            else
                ok = owner == f
            end
        end
        if ok then
            local typeOk = false
            for _, t in ipairs(T.spawnAt) do
                if t == 'any' or t == n.type then typeOk = true end
            end
            ok = typeOk
        end
        if ok then out[#out + 1] = typeId end
    end
    return out
end

-- Factions that roll at node n: its owner, and every faction with an anyOwner type.
function Sim:_rollers(n)
    local out = { self.s.nodes[n.id].owner }
    for _, typeId in ipairs(self.data.squadTypeOrder) do
        local T = self.data.squadTypes[typeId]
        if T.anyOwner and T.faction ~= out[1] then
            local seen = false
            for _, f in ipairs(out) do seen = seen or f == T.faction end
            if not seen then out[#out + 1] = T.faction end
        end
    end
    return out
end

-- Tries to spawn 1 squad of faction f at node n; respects every cap.
function Sim:_trySpawn(n, f, byFaction, total, events)
    if not self:_factionEnabled(f) then return false end
    if total >= self:globalCap() or (byFaction[f] or 0) >= self:factionCap(f) then return false end
    if self:_squadsAtNode(n.id) >= n.cap then return false end
    local types = self:_spawnTypes(n, f)
    if #types == 0 then return false end
    self:_spawn(types[self.rng:int(1, #types)], n.id, events)
    byFaction[f] = (byFaction[f] or 0) + 1
    return true
end

function Sim:_respawn(events)
    local byFaction, total = self:_counts()
    for _, n in ipairs(self.data.nodes) do
        for _, f in ipairs(self:_rollers(n)) do
            if self:_trySpawn(n, f, byFaction, total, events) then total = total + 1 end
        end
    end
end

-- Initial seeding: fill seedShare of each faction cap at the nodes it may spawn at.
function Sim:_seed()
    local byFaction, total = self:_counts()
    for _, f in ipairs(self.data.factions) do
        local target = floor(self:factionCap(f) * self.C.seedShare + 0.5)
        local progress = true
        while progress and (byFaction[f] or 0) < target do
            progress = false
            for _, n in ipairs(self.data.nodes) do
                if (byFaction[f] or 0) >= target then break end
                if self:_trySpawn(n, f, byFaction, total, nil) then
                    total = total + 1
                    progress = true
                end
            end
        end
    end
end

-- Goal selection (spec 3.3) ---------------------------------------------------------------

-- near[nodeId] = squads at the node or travelling to it as their goal.
function Sim:_buildNear()
    local near = {}
    for _, sq in ipairs(self.s.squads) do
        local key = sq.node or sq.goalNode
        if key then
            near[key] = near[key] or {}
            table.insert(near[key], sq)
        end
    end
    self._near = near
end

function Sim:_sideCount(nodeId, f)
    local n = 0
    for _, sq in ipairs(self._near[nodeId] or {}) do
        if sq.faction == f or self:_rel(f, sq.faction) == 1 then n = n + 1 end
    end
    return n
end

-- Nodes within sixExpandHops of any SIX-owned node over SIX-permitted edges.
function Sim:_expandSet()
    local reach, frontier = {}, {}
    for _, n in ipairs(self.data.nodes) do
        if self.s.nodes[n.id].owner == 'SIX' then
            reach[n.id] = true
            frontier[#frontier + 1] = n.id
        end
    end
    local T = self.data.squadTypes.sixth_house_host
    for _ = 1, self.C.sixExpandHops do
        local nextF = {}
        for _, u in ipairs(frontier) do
            for _, a in ipairs(self.ix.adj[u]) do
                if not reach[a.to] and self:_edgeOk(T, a.edge) then
                    reach[a.to] = true
                    nextF[#nextF + 1] = a.to
                end
            end
        end
        frontier = nextF
    end
    return reach
end

function Sim:_goalAllowed(goal, sq, n, owner)
    local f = sq.faction
    local r = self:_rel(f, owner)
    local allied = owner == f or r == 1
    if goal == 'patrol' then return allied end
    if goal == 'trade' then return (n.type == 'town' or owner == f) and r >= 0 end
    if goal == 'hunt' or goal == 'migrate' then return n.type == 'wild' end
    if n.protected or owner == f then return false end
    if goal == 'raid' then return r <= -1 end
    if goal == 'capture' then return r <= 0 end
    if goal == 'expand' then
        if f ~= 'SIX' or self.s.storyLevel < 1 then return false end
        self._expand = self._expand or self:_expandSet()
        return self._expand[n.id] == true
    end
    return false
end

function Sim:_ownerBonus(goal, sq, n, owner)
    local r = self:_rel(sq.faction, owner)
    if goal == 'patrol' or goal == 'trade' then
        return (owner == sq.faction or r == 1) and 1 or 0
    end
    if goal == 'raid' or goal == 'capture' or goal == 'expand' then
        return (r <= -1 and not n.protected) and 1 or 0
    end
    return 0
end

function Sim:_hopLimit(goal, sq)
    if goal == 'raid' and sq.faction == 'SIX' then return self.C.sixRaidHops[self.s.storyLevel] end
    return self.C.maxHops
end

function Sim:_chooseGoal(sq)
    local C, rng = self.C, self.rng
    local T = self.data.squadTypes[sq.type]
    local paths = self:_paths(sq.type, sq.node)
    local best, bestU
    local function offer(u, choice)
        if bestU == nil or u > bestU then best, bestU = choice, u end
    end
    for _, goal in ipairs(T.goals) do
        local base = C.goalBase[goal]
        if goal == 'garrison' then
            if self.s.nodes[sq.node].owner == sq.faction then
                offer(base + rng:next(), { goal = goal, node = sq.node })
            end
        elseif goal == 'ambush' then
            -- Wait at the middle of edge u -> v; v is never a protected node (Q1).
            for _, n in ipairs(self.data.nodes) do
                local hops = paths.hops[n.id]
                if hops and hops < C.maxHops then
                    for _, a in ipairs(self.ix.adj[n.id]) do
                        local v = self.ix.node[a.to]
                        if not v.protected and self:_edgeOk(T, a.edge) then
                            local busy = n.type == 'town' and 1 or 0
                            offer(base - C.weightDistance * hops + C.weightOwner * busy + rng:next(),
                                { goal = goal, node = a.to, via = n.id })
                        end
                    end
                end
            end
        else
            local limit = self:_hopLimit(goal, sq)
            for _, n in ipairs(self.data.nodes) do
                local hops = paths.hops[n.id]
                if hops and hops > 0 and hops <= limit then
                    local owner = self.s.nodes[n.id].owner
                    if self:_goalAllowed(goal, sq, n, owner) and self:_sideCount(n.id, sq.faction) < n.cap then
                        offer(base - C.weightDistance * hops + C.weightOwner * self:_ownerBonus(goal, sq, n, owner) + rng:next(),
                            { goal = goal, node = n.id })
                    end
                end
            end
        end
    end
    return best, paths
end

function Sim:_selectGoals()
    local C = self.C
    self._expand = nil
    for _, sq in ipairs(self.s.squads) do
        if sq.node and #sq.path == 0 then
            local idle = false
            if sq.dwell < 0 then
                idle = self.rng:next() < C.garrisonRegoalChance
            elseif sq.dwell > 0 then
                sq.dwell = max(0, sq.dwell - C.tickHours)
                idle = sq.dwell == 0
            else
                idle = true
            end
            if idle then
                local choice, paths = self:_chooseGoal(sq)
                if not choice then
                    sq.goal, sq.goalNode, sq.dwell = nil, nil, C.tickHours
                elseif choice.goal == 'garrison' then
                    sq.goal, sq.goalNode, sq.dwell = 'garrison', sq.node, -1
                else
                    sq.goal, sq.goalNode, sq.dwell = choice.goal, choice.node, 0
                    if choice.via then
                        sq.path = buildPath(paths, choice.via)
                        sq.path[#sq.path + 1] = choice.node
                    else
                        sq.path = buildPath(paths, choice.node)
                    end
                    self._near[choice.node] = self._near[choice.node] or {}
                    table.insert(self._near[choice.node], sq)
                end
            end
        end
    end
end

-- Movement (spec 3.4) --------------------------------------------------------------------

function Sim:_arrive(sq)
    sq.node, sq.from, sq.to, sq.progress, sq.stopAt = sq.to, nil, nil, nil, nil
    if #sq.path == 0 then
        sq.dwell = self.C.dwell[sq.goal] or 0
    end
end

function Sim:_move()
    local C = self.C
    for _, sq in ipairs(self.s.squads) do
        if sq.node and #sq.path > 0 and sq.dwell == 0 then
            local nextNode = table.remove(sq.path, 1)
            sq.prevNode, sq.from, sq.to, sq.node, sq.progress = sq.node, sq.node, nextNode, nil, 0
            if sq.goal == 'ambush' and nextNode == sq.goalNode then sq.stopAt = 0.5 end
        end
        if not sq.node then
            if sq.dwell > 0 then
                sq.dwell = max(0, sq.dwell - C.tickHours)
            else
                if not sq.online then
                    sq.progress = sq.progress + C.tickHours / self.ix.edge[sq.from][sq.to].hours
                end
                if sq.stopAt and sq.progress >= sq.stopAt then
                    sq.progress, sq.stopAt = sq.stopAt, nil
                    sq.dwell = self.rng:int(C.ambushWait[1], C.ambushWait[2])
                elseif sq.progress >= 1 then
                    self:_arrive(sq)
                end
            end
        end
    end
end

-- Encounters and abstract combat (spec 3.5) ------------------------------------------------

function Sim:_power(sq)
    local C, p = self.C, 0
    for _, m in ipairs(sq.members) do
        if m.alive then
            local tpl = self:_templateOf(m.recordKey)
            p = p + m.level * ((tpl and tpl.creature) and C.powerCreature or C.powerNpc)
        end
    end
    return p
end

-- Sends a squad back where it came from; false when it has nowhere to go.
function Sim:_flee(sq)
    if sq.node then
        local back = sq.prevNode
        if not back or not self.ix.edge[sq.node][back] then return false end
        sq.from, sq.to, sq.node, sq.progress = sq.node, back, nil, 0
    else
        sq.from, sq.to, sq.progress = sq.to, sq.from, 1 - sq.progress
    end
    sq.path, sq.stopAt, sq.dwell, sq.goal, sq.goalNode = {}, nil, 0, 'flee', nil
    return true
end

local function fightable(sq, hour)
    return not sq.online and sq.lastFightHour ~= hour and aliveCount(sq) > 0
end

function Sim:_fight(a, b, bystanders, place, events)
    local C, rng, hour = self.C, self.rng, self.s.hour
    local pa, pb = self:_power(a), self:_power(b)
    for _, x in ipairs(bystanders or {}) do
        if x ~= a and x ~= b and not x.online and aliveCount(x) > 0 then
            if self:_rel(a.faction, x.faction) == 1 and self:_rel(b.faction, x.faction) < 1 then
                pa = pa + self:_power(x)
            elseif self:_rel(b.faction, x.faction) == 1 and self:_rel(a.faction, x.faction) < 1 then
                pb = pb + self:_power(x)
            end
        end
    end
    a.lastFightHour, b.lastFightHour = hour, hour
    local ga, gb = pa ^ C.gamma, pb ^ C.gamma
    local pA = (ga + gb) > 0 and ga / (ga + gb) or 0.5
    local ev = { kind = 'fight', a = a.id, b = b.id, node = place.node, from = place.from, to = place.to, hour = hour,
        aFaction = a.faction, aType = a.type, bFaction = b.faction, bType = b.type }
    events[#events + 1] = ev
    local typeA, typeB = self.data.squadTypes[a.type], self.data.squadTypes[b.type]
    if typeA.flee and pA < C.fleeBelow and rng:next() < C.fleeChance and self:_flee(a) then
        ev.fled = a.id
        return
    end
    if typeB.flee and (1 - pA) < C.fleeBelow and rng:next() < C.fleeChance and self:_flee(b) then
        ev.fled = b.id
        return
    end
    local winner, loser, pw, pl = a, b, pa, pb
    if rng:next() >= pA then winner, loser, pw, pl = b, a, pb, pa end
    local nl, nw = aliveCount(loser), aliveCount(winner)
    local lostL = kill(loser, rng:int(ceil(C.loserMinShare * nl), nl))
    local lostW = (pw + pl) > 0 and kill(winner, floor(nw * pl / (pw + pl) * C.winnerLossFactor)) or 0
    ev.winner = winner.id
    ev.lossesA = winner == a and lostW or lostL
    ev.lossesB = winner == b and lostW or lostL
end

function Sim:_combat(events)
    local hour = self.s.hour
    local atNode, onEdge = {}, {}
    for _, sq in ipairs(self.s.squads) do
        if sq.node then
            atNode[sq.node] = atNode[sq.node] or {}
            table.insert(atNode[sq.node], sq)
        else
            local e = self.ix.edge[sq.from][sq.to]
            onEdge[e.order] = onEdge[e.order] or {}
            table.insert(onEdge[e.order], sq)
        end
    end
    for _, n in ipairs(self.data.nodes) do
        local list = atNode[n.id]
        if list and #list > 1 and not self._locked[n.id] then
            for i = 1, #list do
                for j = i + 1, #list do
                    local a, b = list[i], list[j]
                    if fightable(a, hour) and fightable(b, hour) and self:_hostile(a, b) then
                        self:_fight(a, b, list, { node = n.id }, events)
                    end
                end
            end
        end
    end
    local limit = self.C.encounterProgress
    for order, e in ipairs(self.ix.edgeOrder) do
        local list = onEdge[order]
        if list and #list > 1 then
            for i = 1, #list do
                for j = i + 1, #list do
                    local a, b = list[i], list[j]
                    local pa = a.from == e.a and a.progress or 1 - a.progress
                    local pb = b.from == e.a and b.progress or 1 - b.progress
                    if math.abs(pa - pb) <= limit and fightable(a, hour) and fightable(b, hour) and self:_hostile(a, b) then
                        self:_fight(a, b, nil, { from = e.a, to = e.b }, events)
                    end
                end
            end
        end
    end
end

function Sim:_removeDead(events, cause)
    local keep = {}
    for _, sq in ipairs(self.s.squads) do
        if aliveCount(sq) > 0 then
            keep[#keep + 1] = sq
        else
            self._byId[sq.id] = nil
            events[#events + 1] = { kind = 'squadDied', id = sq.id, type = sq.type, faction = sq.faction, node = sq.node,
                cause = cause or 'fight' }
        end
    end
    self.s.squads = keep
end

-- Ownership (spec 3.6) -------------------------------------------------------------------

function Sim:_ownership(events)
    local C = self.C
    local atNode = {}
    for _, sq in ipairs(self.s.squads) do
        if sq.node then
            atNode[sq.node] = atNode[sq.node] or {}
            table.insert(atNode[sq.node], sq)
        end
    end
    for _, n in ipairs(self.data.nodes) do
        if not n.protected then
            local st = self.s.nodes[n.id]
            local list = atNode[n.id] or {}
            local f
            for _, sq in ipairs(list) do
                if not f and (sq.goal == 'capture' or sq.goal == 'expand') then f = sq.faction end
            end
            local only = f ~= nil and f ~= st.owner
            if only then
                for _, sq in ipairs(list) do
                    if sq.faction ~= f and self:_rel(f, sq.faction) ~= 1 then only = false end
                end
            end
            if not only then
                st.captureBy, st.captureHours = nil, 0
            else
                if st.captureBy == f then
                    st.captureHours = st.captureHours + C.tickHours
                else
                    st.captureBy, st.captureHours = f, C.tickHours
                end
                if st.captureHours >= C.captureHours then
                    events[#events + 1] = { kind = 'ownerChanged', node = n.id, from = st.owner, to = f }
                    st.owner, st.captureBy, st.captureHours = f, nil, 0
                    for _, sq in ipairs(list) do
                        if sq.faction == f and (sq.goal == 'capture' or sq.goal == 'expand') then
                            sq.goal, sq.dwell = 'garrison', -1
                        end
                    end
                end
            end
        end
    end
end

-- Tick driver (spec 3.2) -----------------------------------------------------------------

function Sim:_tick(events)
    local s = self.s
    if s.hour >= s.respawnAt then
        self:_respawn(events)
        s.respawnAt = s.hour + self.C.respawnHours
    end
    self:_buildNear()
    self:_selectGoals()
    self:_move()
    self:_combat(events)
    self:_removeDead(events, 'fight')
    self:_ownership(events)
end

-- Runs the capped catch-up up to hourNow. Returns events and the number of full ticks run.
-- Hours beyond catchupTicks only advance the respawn timer (at most 1 respawn pass).
function Sim:advanceTo(hourNow)
    local s, C = self.s, self.C
    local events = {}
    hourNow = tonumber(hourNow)
    if not hourNow then return events, 0 end
    local n = floor((hourNow - s.hour) / C.tickHours + 1e-9)
    if n <= 0 then return events, 0 end
    local ticks = min(n, C.catchupTicks)
    local skip = n - ticks
    if skip > 0 then
        s.hour = s.hour + skip * C.tickHours
        if s.hour >= s.respawnAt then
            self:_respawn(events)
            s.respawnAt = s.hour + C.respawnHours
        end
    end
    for _ = 1, ticks do
        s.hour = s.hour + C.tickHours
        self:_tick(events)
    end
    return events, ticks
end

-- Queries and reports from module (b) ------------------------------------------------------

function Sim:squad(id)
    return self._byId[id]
end

function Sim:squadPosition(id)
    local sq = self._byId[id]
    if not sq then return nil end
    if sq.node then
        local n = self.ix.node[sq.node]
        local angle = sq.id * GOLDEN_ANGLE
        local r = self.C.nodeRingRadius
        return n.x + r * math.cos(angle), n.y + r * math.sin(angle), n.z
    end
    local a, b, t = self.ix.node[sq.from], self.ix.node[sq.to], sq.progress
    return a.x + t * (b.x - a.x), a.y + t * (b.y - a.y), a.z + t * (b.z - a.z)
end

-- Ids of squads whose position grid is within Chebyshev distance `radius` (default 1) of
-- (gx, gy). Squads on sea edges are aboard a boat and never listed.
function Sim:squadsInGrid(gx, gy, radius)
    radius = radius or 1
    local size = self.C.cellSize
    local out = {}
    for _, sq in ipairs(self.s.squads) do
        if sq.node or not self.ix.edge[sq.from][sq.to].sea then
            local x, y = self:squadPosition(sq.id)
            local sx, sy = floor(x / size), floor(y / size)
            if max(math.abs(sx - gx), math.abs(sy - gy)) <= radius then out[#out + 1] = sq.id end
        end
    end
    return out
end

function Sim:setOnline(id, on)
    local sq = self._byId[id]
    if sq then sq.online = on and true or false end
end

-- Marks member index `member` dead; returns events (squadDied when no member is left).
function Sim:reportMemberDied(id, member)
    local events = {}
    local sq = self._byId[id]
    local m = sq and sq.members[member]
    if m and m.alive then
        m.alive = false
        if aliveCount(sq) == 0 then self:_removeDead(events, 'online') end
    end
    return events
end

-- Projects an online squad's reported position onto its edge; returns the new progress.
function Sim:reportPosition(id, x, y)
    local sq = self._byId[id]
    if not sq or sq.node or type(x) ~= 'number' or type(y) ~= 'number' then return nil end
    local a, b = self.ix.node[sq.from], self.ix.node[sq.to]
    local dx, dy = b.x - a.x, b.y - a.y
    local len2 = dx * dx + dy * dy
    local t = len2 > 0 and ((x - a.x) * dx + (y - a.y) * dy) / len2 or 1
    sq.progress = min(1, max(0, t))
    return sq.progress
end

function Sim:setStoryLevel(level)
    level = min(3, max(0, floor(tonumber(level) or 0)))
    if level ~= self.s.storyLevel then
        self.s.storyLevel = level
        self._pathCache = {}
    end
end

-- activeLockIds: quest ids of the active locks in data.questLocks; unknown ids are ignored.
function Sim:setQuestLocks(activeLockIds)
    local active = {}
    for _, id in ipairs(activeLockIds or {}) do active[id] = true end
    self.s.questLocks = {}
    self._locked = {}
    for _, lock in ipairs(self.data.questLocks) do
        if active[lock.quest] then
            table.insert(self.s.questLocks, lock.quest)
            for _, nodeId in ipairs(lock.nodes) do self._locked[nodeId] = true end
        end
    end
end

-- Spawns 1 squad of a type at a node outside the respawn rules (debug, integration tests).
-- Returns the squad id and the events, or nil for an unknown type or node.
function Sim:spawnSquad(typeId, nodeId)
    if not self.data.squadTypes[typeId] or not self.ix.node[nodeId] then return nil end
    local events = {}
    return self:_spawn(typeId, nodeId, events).id, events
end

-- Red Mountain emission (spec 5.4): every offline non-SIX squad at a Red Mountain node or on a
-- fence edge loses half its members (rounded up); each blight node then spawns 1
-- sixth_house_host within capacity and caps. Returns events.
function Sim:applyEmission()
    local events = {}
    for _, sq in ipairs(self.s.squads) do
        if sq.faction ~= 'SIX' and not sq.online then
            local exposed
            if sq.node then
                exposed = self.ix.redMountain[sq.node]
            else
                exposed = self.ix.edge[sq.from][sq.to].fence
            end
            if exposed then kill(sq, ceil(aliveCount(sq) * self.C.emissionLossShare)) end
        end
    end
    self:_removeDead(events, 'emission')
    if self.s.storyLevel < 3 and self:_factionEnabled('SIX') then
        local byFaction, total = self:_counts()
        for _, n in ipairs(self.data.nodes) do
            if n.type == 'blight' and self.s.nodes[n.id].owner == 'SIX'
                and total < self:globalCap() and (byFaction.SIX or 0) < self:factionCap('SIX')
                and self:_squadsAtNode(n.id) < n.cap then
                self:_spawn('sixth_house_host', n.id, events)
                byFaction.SIX = (byFaction.SIX or 0) + 1
                total = total + 1
            end
        end
    end
    return events
end

-- Hostility to the player ----------------------------------------------------------------

-- ranks: player rank by vanilla faction id ({ ['thieves guild'] = 3 }; rank >= 1 = member).
-- Returns { LEG = stance, ... } for every A-Life faction, scale as data.relations.
function Sim.playerHostility(data, ranks)
    local member = {}
    for id, r in pairs(ranks or {}) do
        if type(id) == 'string' and type(r) == 'number' and r >= 1 then member[id:lower()] = r end
    end
    local out = {}
    for _, f in ipairs(data.factions) do
        local row = data.playerHostility[f]
        local own = data.playerOwnFaction[f]
        if own and member[own] then
            out[f] = 1
        else
            local v
            for factionId, cell in pairs(row.cells) do
                local rank = member[factionId]
                if rank then
                    local value, minRank = cell, 1
                    if type(cell) == 'table' then value, minRank = cell[1], cell[2] end
                    if rank >= minRank and (v == nil or value < v) then v = value end
                end
            end
            out[f] = v == nil and row.base or v
        end
    end
    return out
end

-- Stance of one squad type to the player, given the result of Sim.playerHostility.
function Sim.squadPlayerHostility(data, typeId, hostility)
    local T = data.squadTypes[typeId]
    if T.playerStance ~= nil then return T.playerStance end
    return hostility[T.faction]
end

-- Serialisation (spec 4.7) ---------------------------------------------------------------

function Sim:serialize()
    local t = copy(self.s)
    t.rng = self.rng.state
    return t
end

local function validSquad(self, sq)
    if type(sq) ~= 'table' or type(sq.id) ~= 'number' or type(sq.members) ~= 'table' then return false end
    local T = self.data.squadTypes[sq.type]
    if not T or T.faction ~= sq.faction or type(sq.path) ~= 'table' or type(sq.dwell) ~= 'number' then return false end
    for _, nodeId in ipairs(sq.path) do
        if not self.ix.node[nodeId] then return false end
    end
    for _, m in ipairs(sq.members) do
        if type(m) ~= 'table' or type(m.recordKey) ~= 'string' or type(m.level) ~= 'number' then return false end
    end
    for _, field in ipairs({ 'goalNode', 'prevNode', 'homeNode' }) do
        if sq[field] ~= nil and not self.ix.node[sq[field]] then sq[field] = nil end
    end
    if sq.node then return self.ix.node[sq.node] ~= nil end
    return self.ix.node[sq.from] ~= nil and self.ix.node[sq.to] ~= nil and self.ix.edge[sq.from][sq.to] ~= nil
        and type(sq.progress) == 'number'
end

-- Returns a sim, or nil and an error text for a state of an unknown version (caller reseeds).
-- Squads that reference unknown types, nodes or edges are dropped.
function Sim.deserialize(data, t)
    if type(t) ~= 'table' or t.version ~= STATE_VERSION then
        return nil, 'unknown A-Life state version: ' .. tostring(type(t) == 'table' and t.version or t)
    end
    local self = newSim(data)
    local s = copy(t)
    s.rng = nil
    self.rng = Rng.new(t.rng)
    s.density = DENSITIES[s.density] and s.density or 'medium'
    s.nodes = type(s.nodes) == 'table' and s.nodes or {}
    for _, n in ipairs(data.nodes) do
        local st = s.nodes[n.id]
        if type(st) ~= 'table' or not data.relations[st.owner] then
            s.nodes[n.id] = { owner = n.owner, captureHours = 0 }
        elseif n.protected then
            st.owner = n.owner
        end
    end
    for id in pairs(s.nodes) do
        if not self.ix.node[id] then s.nodes[id] = nil end
    end
    local squads = {}
    for _, sq in ipairs(type(s.squads) == 'table' and s.squads or {}) do
        if validSquad(self, sq) then
            squads[#squads + 1] = sq
            self._byId[sq.id] = sq
        end
    end
    table.sort(squads, function(a, b) return a.id < b.id end)
    s.squads = squads
    s.hour = tonumber(s.hour) or 0
    s.respawnAt = tonumber(s.respawnAt) or s.hour
    s.nextId = max(tonumber(s.nextId) or 1, (squads[#squads] and squads[#squads].id or 0) + 1)
    local level = s.storyLevel
    s.storyLevel = 0
    self.s = s
    self:setStoryLevel(level)
    self:setQuestLocks(type(s.questLocks) == 'table' and s.questLocks or {})
    return self
end

return Sim
