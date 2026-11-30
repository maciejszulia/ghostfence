-- Ambient boats and gondolas (module M2), pure rules. No openmw.* here, so
-- the host tests them with luajit: scripts/data/movers_boats_tests/run.lua.
local M={}

M.GROUP='SettingsBrutalMovers'
M.RADIUS=1           -- [PLACEHOLDER] cells around the player cell (rule of Sim:squadsInGrid)
M.CAP=3              -- [PLACEHOLDER] hard cap of materialised movers (design 4.3)
M.SPIKE_MS=4         -- [PLACEHOLDER] failure gate: a spawn frame this much above the mean
M.HULL_SOUND='boat hull' -- Morrowind.esm SOUN "Boat Hull", Fx\envrn\boat_waves.wav
M.DEFAULTS={enabled=true,maxBoats=3,logFrameTime=false}

-- Validates raw setting values (storage is a trust boundary).
function M.validate(raw)
    raw=type(raw)=='table' and raw or {}
    local s={}
    for _,k in ipairs({'enabled','logFrameTime'}) do
        if type(raw[k])=='boolean' then s[k]=raw[k] else s[k]=M.DEFAULTS[k] end
    end
    local n=tonumber(raw.maxBoats)
    s.maxBoats=n and n==n and math.max(0,math.min(M.CAP,math.floor(n))) or M.DEFAULTS.maxBoats
    return s
end

-- Vanilla record whose model a route reuses; nil for kinds outside M2.
-- Sea routes keep `draft` from gen_routes.py: -150 = longboat, shallower = rowboat.
function M.sourceFor(route)
    if route.kind=='gondola' then return 'ex_gondola_01' end
    if route.kind=='river' then return 'ex_de_rowboat' end
    if route.kind=='sea' then return (route.draft or -150)<=-150 and 'ex_longboat' or 'ex_de_rowboat' end
end

-- [PLACEHOLDER] speeds in units per real second; dwell in game hours at each stop.
M.SPEED={sea=200,river=120,gondola=90}
M.DWELL_HOURS=1
M.DEPART_STEP=7919 -- game seconds between departures of consecutive routes: boats do not sail in sync

-- One mover per M2 route (id = route id). C is movers/core.lua; defs is
-- movers/routes.lua; timeScale is core.getGameTimeScale() (schedules are in
-- game seconds). Returns the movers list and the C.index of every route.
function M.buildMovers(C, defs, timeScale)
    local routes=C.index(defs)
    local scale=(type(timeScale)=='number' and timeScale>0 and timeScale<math.huge) and timeScale or 30
    local movers={}
    for i,def in ipairs(defs) do
        local r=routes[def.id]
        if M.sourceFor(r) then
            movers[#movers+1]=C.newMover(r.id,C.schedule(r,{speed=M.SPEED[r.kind]/scale,
                dwell=M.DWELL_HOURS*3600,depart=i*M.DEPART_STEP}))
        end
    end
    return movers,routes
end

-- Frame-time statistics: frames without materialised movers, frames with
-- them, and the frames right after a spawn (the 4 ms gate of design 6).
function M.newStats()
    return {idle={n=0,sum=0,max=0},movers={n=0,sum=0,max=0},
        spawn={n=0,worst=0,spikes=0},lua={n=0,sum=0,max=0}}
end
local function add(b,v) b.n=b.n+1;b.sum=b.sum+v;if v>b.max then b.max=v end end
local function mean(b) return b.n>0 and b.sum/b.n or 0 end
M.mean=mean

-- ms: whole frame duration; materialised: movers in the world this frame;
-- afterSpawn: a mover was created in the previous frame; luaMs: our update.
function M.addFrame(st, ms, materialised, afterSpawn, luaMs)
    if afterSpawn then
        local base=mean(st.movers.n>0 and st.movers or st.idle)
        local over=ms-base
        st.spawn.n=st.spawn.n+1
        if over>st.spawn.worst then st.spawn.worst=over end
        if over>M.SPIKE_MS then st.spawn.spikes=st.spawn.spikes+1 end
    else
        add(materialised>0 and st.movers or st.idle,ms)
    end
    if luaMs then add(st.lua,luaMs) end
end

function M.summary(st)
    return ('frames idle n=%d avg=%.2fms max=%.2fms | with movers n=%d avg=%.2fms max=%.2fms'
        ..' | spawn frames n=%d worst=+%.2fms spikes>%dms=%d | movers lua avg=%.3fms max=%.3fms'):format(
        st.idle.n,mean(st.idle),st.idle.max,st.movers.n,mean(st.movers),st.movers.max,
        st.spawn.n,st.spawn.worst,M.SPIKE_MS,st.spawn.spikes,mean(st.lua),st.lua.max)
end

return M
