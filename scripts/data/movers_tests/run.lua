-- Host tests for the mover core and the generated routes (no engine needed).
-- Run from the repository root: luajit scripts/data/movers_tests/run.lua
local root=(arg and arg[0] or ''):match('^(.*)scripts/data/movers_tests/run%.lua$') or './'
package.path=root..'files/data-brutal/?.lua;'..package.path
local C=require('scripts.brutal_morrowind.movers.core')
local ROUTES=require('scripts.brutal_morrowind.movers.routes')

local passed,failed=0,0
local function test(name,fn)
    local ok,err=pcall(fn)
    if ok then passed=passed+1;print('PASS '..name)
    else failed=failed+1;print('FAIL '..name..': '..tostring(err)) end
end
local function eq(a,b,msg) if a~=b then error((msg or '')..' expected '..tostring(b)..', got '..tostring(a),2) end end
local function near(a,b,tol,msg) if math.abs(a-b)>tol then error((msg or '')..' expected '..b..' +- '..tol..', got '..a,2) end end
local function angle(a,b) local d=(a-b)%(2*math.pi) return math.min(d,2*math.pi-d) end
local function raises(fn,msg) if pcall(fn) then error((msg or '')..' expected an error',2) end end

-- L-shaped route: 1000 east, then 500 north.
local L=C.route({id='l',kind='sea',from='a',to='b',points={{0,0,0},{1000,0,0},{1000,500,0}}})
local HOUR,DAY=3600,86400

test('route arc length',function()
    eq(L.length,1500); eq(L.cum[2],1000); eq(#L.cum,3)
    raises(function() C.route({id='x',points={{0,0,0}}}) end,'one point')
    raises(function() C.route({id='x',points={{5,5,5},{5,5,5}}}) end,'zero length')
    raises(function() C.index({{id='d',points=L.points},{id='d',points=L.points}}) end,'duplicate id')
end)

test('poseAt ends, clamp and yaw convention',function()
    local x,y,z,yaw=C.poseAt(L,0); eq(x,0); eq(y,0); near(yaw,math.pi/2,1e-9,'east')
    x,y,z,yaw=C.poseAt(L,1500); eq(x,1000); eq(y,500); near(yaw,0,1e-9,'north')
    x,y=C.poseAt(L,-50); eq(x,0); eq(y,0)
    x,y=C.poseAt(L,9999); eq(x,1000); eq(y,500)
    x,y=C.poseAt(L,1250); eq(x,1000); eq(y,250)
end)

-- Criterion 1: poseAt is continuous at every segment join, on every generated route.
local function continuous(r)
    local e=1e-3
    for i=2,#r.cum-1 do
        local s=r.cum[i]
        local x1,y1,z1,a1=C.poseAt(r,s-e)
        local x2,y2,z2,a2=C.poseAt(r,s+e)
        local d=math.sqrt((x2-x1)^2+(y2-y1)^2+(z2-z1)^2)
        if d>4*e then error(r.id..' position jump '..d..' at join '..i) end
        if angle(a1,a2)>0.05 then error(r.id..' yaw jump '..angle(a1,a2)..' at join '..i) end
    end
end

test('poseAt continuous at joins (synthetic and all routes)',function()
    continuous(L)
    for _,r in pairs(C.index(ROUTES)) do continuous(r) end
    -- the L corner turns the yaw gradually over 2 * YAW_LOOKAHEAD
    local _,_,_,a=C.poseAt(L,1000); near(a,math.pi/4,1e-9,'corner')
end)

local S=C.schedule(L,{speed=0.5,dwell=HOUR,depart=8*HOUR}) -- travel 3000 s

test('schedule phases',function()
    eq(S.travel,3000); eq(S.period,2*(3000+HOUR)); eq(S.from,'a'); eq(S.to,'b')
    local t0=8*HOUR
    local p,s,rev=C.state(S,t0); eq(p,'out'); eq(s,0); eq(rev,false)
    p,s=C.state(S,t0+1000); eq(p,'out'); near(s,500,1e-9)
    p,s,rev=C.state(S,t0+3000); eq(p,'at_to'); eq(s,1500); eq(rev,false)
    p,s,rev=C.state(S,t0+3000+HOUR+1000); eq(p,'back'); near(s,1000,1e-9); eq(rev,true)
    p,s,rev=C.state(S,t0+2*3000+HOUR); eq(p,'at_from'); eq(s,0); eq(rev,true)
    p,s=C.state(S,t0-1); eq(p,'at_from'); eq(s,0) -- before the first departure
    local _,_,_,yaw,ph=C.poseAtTime(S,L,t0+3000+HOUR+250); eq(ph,'back'); near(yaw,math.pi,1e-9,'faces south')
end)

-- Criterion 2: the same game time gives the same state, whatever was asked before.
test('schedule deterministic',function()
    local ts={0,123.5,8*HOUR,1e7,-5e5}
    local first={}
    for i,t in ipairs(ts) do first[i]={C.state(S,t)} end
    for i=#ts,1,-1 do
        local p,s,r=C.state(S,ts[i])
        eq(p,first[i][1]); eq(s,first[i][2]); eq(r,first[i][3])
    end
    local again=C.schedule(L,{speed=0.5,dwell=HOUR,depart=8*HOUR})
    for k,v in pairs(S) do eq(again[k],v,k) end
end)

-- Criterion 3: progress after a 72 h wait matches the timetable formula.
test('virtual progress after 72 h wait',function()
    local sea=C.index(ROUTES)['sea_ebonheart_vivec']
    local sch=C.schedule(sea,{speed=5,dwell=2*HOUR,depart=9*HOUR,align=DAY})
    eq(sch.period%DAY,0,'aligned period')
    local t0=17*DAY+10*HOUR
    local t1=t0+72*HOUR
    local u=(t1-sch.depart)%sch.period
    local p,s=C.state(sch,t1)
    if u<sch.travel then eq(p,'out'); near(s,u*5,1e-6)
    elseif u<sch.travel+sch.dwell then eq(p,'at_to')
    elseif u<2*sch.travel+sch.dwell then eq(p,'back'); near(s,sea.length-(u-sch.travel-sch.dwell)*5,1e-6)
    else eq(p,'at_from') end
    -- the aligned period is whole days, so a 72 h wait lands on the same state
    local p0,s0=C.state(sch,t0); eq(p,p0); near(s,s0,1e-6)
    -- daily departures at 9:00
    eq(C.nextDeparture(sch,t0,sea.from),(t0-t0%DAY)+DAY+9*HOUR)
    eq(C.nextDeparture(sch,18*DAY+9*HOUR,sea.from),18*DAY+9*HOUR)
    near(C.nextDeparture(sch,t0,sea.to)%DAY,(9*HOUR+sch.travel+sch.dwell)%DAY,1e-6)
    raises(function() C.nextDeparture(sch,t0,'nowhere') end,'unknown stop')
end)

test('schedule rejects bad options',function()
    raises(function() C.schedule(L,{}) end,'no speed')
    raises(function() C.schedule(L,{speed=0}) end,'zero speed')
    raises(function() C.schedule(L,{speed=0/0}) end,'nan speed')
    raises(function() C.schedule(L,{speed=1,dwell=-1}) end,'negative dwell')
    raises(function() C.schedule(L,{speed=1,align=0}) end,'zero align')
    raises(function() C.schedule(L,{speed=1,depart=1/0}) end,'infinite depart')
end)

test('plan: radius, cap, interior',function()
    -- 5 straight routes along x at y = k * 8192 + 100, each docked at 'from' (x = 100).
    local defs,movers={},{}
    for k=0,4 do
        defs[#defs+1]={id='r'..k,kind='sea',from='a'..k,to='b'..k,points={{100,k*8192+100,0},{50000,k*8192+100,0}}}
    end
    local routes=C.index(defs)
    for k=0,4 do movers[#movers+1]=C.newMover('m'..k,C.schedule(routes['r'..k],{speed=1,depart=1e6})) end
    -- player in cell (0,1): movers in cells y 0..2 are within radius 1
    local sp,dp=C.plan(movers,routes,0,4000,8192+4000,{radius=1,cap=3})
    eq(#sp,3); eq(#dp,0); eq(sp[1].id,'m0'); eq(sp[2].id,'m1'); eq(sp[3].id,'m2')
    -- cap 2 keeps the 2 nearest: m1 (same cell), then m2 (nearer than m0 at y=4000+8192 -> 12192)
    sp,dp=C.plan(movers,routes,0,4000,8192+4000+100,{radius=1,cap=2})
    eq(#sp,0); eq(#dp,1); eq(dp[1].id,'m0')
    eq(movers[2].materialised,true); eq(movers[3].materialised,true)
    -- unchanged input: no changes
    sp,dp=C.plan(movers,routes,0,4000,8192+4000+100,{radius=1,cap=2}); eq(#sp,0); eq(#dp,0)
    -- player enters an interior: everything goes
    sp,dp=C.plan(movers,routes,0,nil,nil); eq(#sp,0); eq(#dp,2)
    for _,m in ipairs(movers) do eq(m.materialised,false) end
    raises(function() C.plan({C.newMover('x',{route='missing'})},routes,0,0,0) end,'unknown route')
end)

-- Generated data (M0 acceptance): counts, ids, caravan segment length, water heights.
test('routes.lua content',function()
    local count,ids,pairsBy={},{},{strider={},caravan={}}
    for _,r in ipairs(ROUTES) do
        count[r.kind]=(count[r.kind] or 0)+1
        if ids[r.id] then error('duplicate '..r.id) end
        ids[r.id]=true
        eq(r.id,r.kind..'_'..r.from..'_'..r.to,'id')
        if not (r.from<r.to) then error(r.id..' from >= to') end
        if pairsBy[r.kind] then pairsBy[r.kind][r.from..'|'..r.to]=true end
        local water=r.kind=='sea' or r.kind=='river' or r.kind=='gondola'
        if water and type(r.draft)~='number' then error(r.id..' has no draft') end
        for i,p in ipairs(r.points) do
            if water and p[3]~=0 then error(r.id..' water point '..i..' z '..p[3]) end
            if i>1 and r.kind=='caravan' then
                local q=r.points[i-1]
                local d=math.sqrt((p[1]-q[1])^2+(p[2]-q[2])^2)
                if d>6000 then error(r.id..' segment '..i..' is '..d..' units') end
            end
        end
    end
    eq(count.sea,22,'sea'); eq(count.strider,16,'strider'); eq(count.caravan,16,'caravan')
    eq(count.gondola,8,'gondola'); eq(count.river,1,'river')
    for k in pairs(pairsBy.strider) do eq(pairsBy.caravan[k],true,'caravan for strider edge '..k) end
end)

print(('%d passed, %d failed'):format(passed,failed))
os.exit(failed==0 and 0 or 1)
