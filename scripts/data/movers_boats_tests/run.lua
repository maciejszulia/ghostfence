-- Host tests for ambient boats and gondolas (module M2), no engine needed.
-- Run from the repository root: luajit scripts/data/movers_boats_tests/run.lua
local root=(arg and arg[0] or ''):match('^(.*)scripts/data/movers_boats_tests/run%.lua$') or './'
package.path=root..'files/data-brutal/?.lua;'..package.path
local A=require('scripts.brutal_morrowind.movers.ambient')

local passed,failed=0,0
local function test(name,fn)
    local ok,err=pcall(fn)
    if ok then passed=passed+1;print('PASS '..name)
    else failed=failed+1;print('FAIL '..name..': '..tostring(err)) end
end
local function eq(a,b,msg) if a~=b then error((msg or '')..' expected '..tostring(b)..', got '..tostring(a),2) end end
local function list(t) return table.concat(t,',') end

test('validate: defaults for missing or wrong types',function()
    local s=A.validate(nil)
    eq(s.enabled,true);eq(s.maxBoats,3);eq(s.logFrameTime,false)
    s=A.validate({enabled='yes',maxBoats='x',logFrameTime=1})
    eq(s.enabled,true);eq(s.maxBoats,3);eq(s.logFrameTime,false)
end)
test('validate: maxBoats clamped to 0..CAP and floored',function()
    eq(A.validate({maxBoats=99}).maxBoats,3)
    eq(A.validate({maxBoats=-5}).maxBoats,0)
    eq(A.validate({maxBoats=2.9}).maxBoats,2)
    eq(A.validate({maxBoats=0/0}).maxBoats,3,'NaN')
    eq(A.validate({maxBoats=math.huge}).maxBoats,3)
    eq(A.validate({enabled=false}).enabled,false)
end)

test('sourceFor: model per kind and draft, nothing for land kinds',function()
    eq(A.sourceFor({kind='gondola'}),'ex_gondola_01')
    eq(A.sourceFor({kind='river'}),'ex_de_rowboat')
    eq(A.sourceFor({kind='sea',draft=-150}),'ex_longboat')
    eq(A.sourceFor({kind='sea'}),'ex_longboat')
    eq(A.sourceFor({kind='sea',draft=-60}),'ex_de_rowboat')
    eq(A.sourceFor({kind='strider'}),nil)
    eq(A.sourceFor({kind='caravan'}),nil)
end)

-- The M1 core (movers/core.lua) lives on its own branch until both merge.
-- Before the merge: LUA_PATH='<movers-core worktree>/files/data-brutal/?.lua;;'
local okCore,MC=pcall(require,'scripts.brutal_morrowind.movers.core')
-- Stub routes in the routes.lua format (design 4.2): Vivec canal, Odai, sea lane, strider.
local DEFS={
    {id='gondola_a_b',kind='gondola',from='a',to='b',draft=-150,points={{30000,-88000,0},{33000,-88000,0},{33000,-80000,0}}},
    {id='river_balmora_hla_oad',kind='river',from='balmora',to='hla_oad',draft=-20,points={{-20000,-15000,0},{-40000,-35000,0}}},
    {id='sea_x_y',kind='sea',from='x',to='y',draft=-150,points={{35700,-74300,0},{113900,-61200,0}}},
    {id='strider_p_q',kind='strider',from='p',to='q',points={{0,0,900},{8000,0,950}}},
}
local function coreTest(name,fn)
    if okCore then test(name,fn) else print('SKIP '..name..' (movers/core.lua not on package.path)') end
end
coreTest('buildMovers: one mover per water route, strider left out',function()
    local movers,routes=A.buildMovers(MC,DEFS,30)
    eq(#movers,3)
    eq(movers[1].id,'gondola_a_b');eq(movers[2].id,'river_balmora_hla_oad');eq(movers[3].id,'sea_x_y')
    assert(routes.strider_p_q,'index keeps every route')
    -- 90 units per real second at time scale 30 = 3 units per game second.
    eq(movers[1].sched.speed,3);eq(movers[1].sched.dwell,3600)
    assert(movers[1].sched.depart~=movers[2].sched.depart,'routes do not depart in sync')
end)
coreTest('buildMovers: bad time scale falls back to 30',function()
    for _,ts in ipairs({0,-1,0/0,math.huge,'x'}) do
        eq(A.buildMovers(MC,DEFS,ts)[1].sched.speed,3,tostring(ts))
    end
end)
coreTest('cap and radius: at most maxBoats near the player, none in interiors',function()
    local movers,routes=A.buildMovers(MC,DEFS,30)
    local t=movers[1].sched.depart -- gondola leaves its first stop
    local x,y=MC.poseAtTime(movers[1].sched,routes.gondola_a_b,t)
    local spawn=MC.plan(movers,routes,t,x,y,{radius=A.RADIUS,cap=1})
    eq(#spawn,1);eq(spawn[1].id,'gondola_a_b')
    local _,despawn=MC.plan(movers,routes,t,nil,nil,{radius=A.RADIUS,cap=3})
    eq(#despawn,1)
end)
coreTest('save/load: pose is a function of game time only',function()
    local m1,r1=A.buildMovers(MC,DEFS,30)
    local m2,r2=A.buildMovers(MC,DEFS,30) -- a fresh session after load
    for _,t in ipairs({0,12345.5,86400*3+77}) do
        for i=1,#m1 do
            local a={MC.poseAtTime(m1[i].sched,r1[m1[i].id],t)}
            local b={MC.poseAtTime(m2[i].sched,r2[m2[i].id],t)}
            for k=1,4 do eq(a[k],b[k],m1[i].id..' t='..t) end
        end
    end
end)
-- movers/global.lua against fake openmw modules: spawn, cap, follow, interior, save/load.
local function loadGlobal(fake)
    local loaded={'openmw.core','openmw.world','openmw.types','openmw.util','openmw.async','openmw.storage',
        'openmw.interfaces','scripts.brutal_morrowind.movers.routes','scripts.brutal_morrowind.movers.global'}
    for _,k in ipairs(loaded) do package.loaded[k]=nil end
    package.preload['openmw.core']=function() return fake.core end
    package.preload['openmw.world']=function() return fake.world end
    package.preload['openmw.types']=function() return fake.types end
    package.preload['openmw.util']=function() return {vector3=function(x,y,z) return {x=x,y=y,z=z} end,
        transform={rotateZ=function(a) return {yaw=a} end}} end
    package.preload['openmw.async']=function() return {callback=function(_,f) return f end} end
    package.preload['openmw.storage']=function() return {globalSection=function() return {
        asTable=function() return fake.settings end,subscribe=function(_,cb) fake.changed=cb end} end} end
    package.preload['openmw.interfaces']=function() return {Settings={registerGroup=function(g) fake.group=g end}} end
    package.preload['scripts.brutal_morrowind.movers.routes']=function() return DEFS end
    return require('scripts.brutal_morrowind.movers.global')
end
local function newFake()
    local f={time=0,settings={},objects={},records={},sounds=0}
    f.core={getGameTime=function() return f.time end,getGameTimeScale=function() return 30 end,
        getRealTime=function() return f.time/30 end,
        sound={stopSound3d=function() f.sounds=f.sounds+1 end}}
    local function newObject(rec)
        local o={recordId=rec,count=1,valid=true,scripts={}}
        function o:isValid() return self.valid end
        function o:addScript(path) self.scripts[#self.scripts+1]=path end
        function o:teleport(cell,pos,opts) self.cell=cell;self.pos=pos;self.rot=opts.rotation end
        function o:remove() self.valid=false;self.count=0 end
        return setmetatable(o,{__index=function(_,k) if k=='__fake' then return true end end})
    end
    f.newObject=newObject
    f.player={cell={isExterior=true},position={x=0,y=0}}
    f.world={players={f.player},createObject=function(rec)
            local o=newObject(rec);f.objects[#f.objects+1]=o;return o end,
        createRecord=function(draft) local id='Generated:0x'..(#f.records+1);f.records[#f.records+1]=draft;return {id=id} end}
    local statics={ex_longboat={model='meshes/x/ex_longboat.nif'},ex_de_rowboat={model='meshes/x/ex_de_rowboat.nif'}}
    local actis={ex_gondola_01={model='meshes/x/ex_gondola_01.nif'}}
    f.types={Static={record=function(id) return statics[id] end},
        Activator={record=function(id) if id:find('^Generated') then return {id=id} end return actis[id] end,
            createRecordDraft=function(t) return t end}}
    return f
end
local function alive(f) local n=0 for _,o in ipairs(f.objects) do if o.valid then n=n+1 end end return n end
coreTest('global: spawns near the player, follows the route, removes in interiors',function()
    local f=newFake()
    local G=loadGlobal(f)
    local movers,routes=A.buildMovers(MC,DEFS,30)
    f.time=movers[1].sched.depart+600 -- gondola under way
    local x,y=MC.poseAtTime(movers[1].sched,routes.gondola_a_b,f.time)
    f.player.position={x=x+100,y=y}
    G.engineHandlers.onUpdate(0.016)
    eq(alive(f),1);eq(#f.records,1);eq(f.records[1].name,'');eq(f.records[1].model,'meshes/x/ex_gondola_01.nif')
    local o=f.objects[1]
    eq(o.scripts[1],'scripts/brutal_morrowind/movers/vehicle.lua');eq(o.cell,'')
    f.time=f.time+30
    G.engineHandlers.onUpdate(0.016)
    local nx,ny=MC.poseAtTime(movers[1].sched,routes.gondola_a_b,f.time)
    eq(o.pos.x,nx);eq(o.pos.y,ny);eq(alive(f),1,'no second object for the same mover')
    f.player.cell={isExterior=false}
    G.engineHandlers.onUpdate(0.016)
    eq(alive(f),0);eq(f.sounds,1)
end)
coreTest('global: cap from settings, switch off removes all',function()
    local f=newFake()
    -- 5 gondola routes stacked in one cell, all under way.
    local defs={}
    for i=1,5 do defs[i]={id='gondola_'..i,kind='gondola',from='a',to='b',points={{1000*i,100,0},{1000*i,7000,0}}} end
    local saved=DEFS;DEFS=defs
    local G=loadGlobal(f)
    DEFS=saved
    f.player.position={x=4000,y=4000}
    f.time=600
    local function set(v) f.settings=v;f.changed();G.engineHandlers.onUpdate(0.016) end
    set({maxBoats=99});eq(alive(f),3,'CAP holds even for maxBoats=99')
    eq(#f.records,1,'one record per model')
    set({maxBoats=2});eq(alive(f),2)
    set({maxBoats=0});eq(alive(f),0)
    set({maxBoats=3});eq(alive(f),3)
    set({maxBoats=3,enabled=false});eq(alive(f),0)
end)
coreTest('global: save/load adopts objects, no duplicates',function()
    local f=newFake()
    local G=loadGlobal(f)
    local movers,routes=A.buildMovers(MC,DEFS,30)
    f.time=movers[1].sched.depart+600
    local x,y=MC.poseAtTime(movers[1].sched,routes.gondola_a_b,f.time)
    f.player.position={x=x,y=y}
    G.engineHandlers.onUpdate(0.016)
    local data=G.engineHandlers.onSave()
    eq(data.spawned.gondola_a_b,f.objects[1])
    -- New session: fresh script, the saved object comes back as userdata in the engine.
    local G2=loadGlobal(f)
    local ud=newproxy(true);local obj=f.objects[1]
    getmetatable(ud).__index=function(_,k) local v=obj[k];if type(v)=='function' then return function(_,...) return v(obj,...) end end return v end
    data.spawned.gondola_a_b=ud
    G2.engineHandlers.onLoad(data)
    f.time=f.time+60
    G2.engineHandlers.onUpdate(0.016)
    eq(#f.objects,1,'adopted, not created again');eq(alive(f),1)
    local nx=MC.poseAtTime(movers[1].sched,routes.gondola_a_b,f.time)
    eq(obj.pos.x,nx)
    eq(G2.engineHandlers.onSave().records.ex_gondola_01,'Generated:0x1','record id reused')
    eq(#f.records,1)
end)
test('frame stats: buckets, spawn spike gate, lua cost',function()
    local st=A.newStats()
    for _=1,10 do A.addFrame(st,10,0,false,nil) end
    for _=1,10 do A.addFrame(st,12,2,false,0.1) end
    A.addFrame(st,15,2,true,0.5)   -- +3 ms over the movers mean: no spike
    A.addFrame(st,17,3,true,0.2)   -- +5 ms: spike
    eq(st.idle.n,10);eq(A.mean(st.idle),10);eq(st.movers.n,10);eq(A.mean(st.movers),12)
    eq(st.spawn.n,2);eq(st.spawn.spikes,1);eq(st.spawn.worst,5)
    eq(st.lua.n,12);eq(st.lua.max,0.5)
    assert(A.summary(st):find('spikes>4ms=1',1,true),A.summary(st))
end)
test('frame stats: first spawn compares to idle frames',function()
    local st=A.newStats()
    for _=1,4 do A.addFrame(st,8,0,false) end
    A.addFrame(st,13,1,true)
    eq(st.spawn.spikes,1);eq(st.spawn.worst,5)
end)

print(('%d passed, %d failed'):format(passed,failed))
os.exit(failed==0 and 0 or 1)
