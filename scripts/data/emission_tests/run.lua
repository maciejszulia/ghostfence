-- Host tests for the Red Mountain emission rules (no engine needed).
-- Run from the repository root: luajit scripts/data/emission_tests/run.lua
local root=(arg and arg[0] or ''):match('^(.*)scripts/data/emission_tests/run%.lua$') or './'
package.path=root..'files/data-brutal/?.lua;'..package.path
local L=require('scripts.brutal_morrowind.emission.logic')

local passed,failed=0,0
local function test(name,fn)
    local ok,err=pcall(fn)
    if ok then passed=passed+1;print('PASS '..name)
    else failed=failed+1;print('FAIL '..name..': '..tostring(err)) end
end
local function eq(a,b,msg) if a~=b then error((msg or '')..' expected '..tostring(b)..', got '..tostring(a),2) end end
local function near(a,b,tol,msg) if math.abs(a-b)>tol then error((msg or '')..' expected '..b..' +- '..tol..', got '..a,2) end end
local function seeded(seed)
    local x=seed
    return function() x=(1103515245*x+12345)%2147483648;return x/2147483648 end
end
local function count(ev,name) local n=0 for _,e in ipairs(ev) do if e==name then n=n+1 end end return n end

-- The 37 exterior cells of Red Mountain Region in Morrowind.esm.
local RM={}
for _,c in ipairs({{-2,10},{-1,9},{-1,10},{-1,11},{0,9},{0,10},{0,11},{1,5},{1,6},{1,7},{1,8},{1,9},{1,10},
    {1,11},{2,5},{2,6},{2,7},{2,8},{2,9},{2,10},{2,11},{3,5},{3,6},{3,7},{3,8},{3,9},{3,10},{3,11},{4,6},{4,7},
    {4,8},{4,9},{4,10},{4,11},{5,8},{5,9},{5,10}}) do RM[c[1]..','..c[2]]=true end
local function ext(x,y,region) return {isExterior=true,gridX=x,gridY=y,region=region} end
local RMR='Red Mountain Region'
local D=L.validate({})

-- Runs one full emission from a forced start at full health and returns the
-- final health, the disease and whether the Dream took the player.
local function runEmission(s,exposed,opts)
    opts=opts or {}
    local base=opts.base or 100
    local health=opts.health or base
    local dmg,dis=L.protection(opts.resist or 0,opts.helmet)
    local st=L.newState(0,s,seeded(1))
    assert(L.trigger(st,s))
    local disease,taken
    for _=1,(s.warningSeconds+L.IMPULSE_SECONDS+L.AFTERMATH_SECONDS+5)*60 do
        for _,e in ipairs(L.step(st,1/60,0,s,seeded(2))) do
            if e=='tick' then health=L.tickHealth(s,exposed,health,base,dmg) end
            if e=='aftermath' then disease,taken=L.impulseEnd(s,exposed,health,base,dis,opts.rng or seeded(3)) end
        end
    end
    eq(st.phase,'idle','phase after emission')
    return health,disease,taken
end

-- Specification 8.3, acceptance 1-7.
test('1 zone: Red Mountain exteriors only',function()
    eq(L.isZoneCell(ext(2,8,RMR)),true,'(2,8)')
    eq(L.isZoneCell(ext(0,10,'red mountain region')),true,'(0,10) lower case')
    eq(L.isZoneCell(ext(4,9,RMR)),true,'(4,9)')
    eq(L.isZoneCell(ext(2,4,'Ashlands Region')),false,'Ghostgate (2,4)')
    eq(L.isZoneCell(ext(-2,7,'West Gash Region')),false,'Ald-ruhn (-2,7)')
    eq(L.isZoneCell({isExterior=false,region=RMR,name='Dagoth Ur, Outer Facility'}),false,'interior')
    eq(L.isZoneCell(ext(3,3,nil)),false,'no region')
    eq(L.isZoneCell(nil),false,'nil cell')
end)
test('2 forced emission, lethal, full health: 10 % left and exactly 1 blight disease',function()
    local s=L.validate({mode='lethal'})
    local health,disease=runEmission(s,true)
    near(health,10,1,'health')
    local hits=0
    for _,id in ipairs(L.BLIGHT_DISEASES) do if id==disease then hits=hits+1 end end
    eq(hits,1,'disease '..tostring(disease))
end)
test('3 shelter: health unchanged, no disease, no Dream',function()
    local health,disease,taken=runEmission(D,false)
    eq(health,100);eq(disease,nil);eq(taken,false)
end)
test('4 outside the zone: Ghostgate cell is not exposed',function()
    local exposed=L.isZoneCell(ext(2,4,'Ashlands Region'))
    local health,disease=runEmission(L.validate({mode='lethal'}),exposed)
    eq(health,100);eq(disease,nil)
end)
test('5 damagePerSecondPct = 0: no health loss',function()
    local health=runEmission(L.validate({mode='lethal',damagePerSecondPct=0}),true)
    eq(health,100)
end)
test('6 after C3_DestroyDagoth: no phase in 200 game hours',function()
    local quests={c3_destroydagoth={started=true,finished=true}}
    local level=L.storyLevel(function(id) return quests[id] end)
    eq(level,3)
    local st=L.newState(0,D,seeded(4))
    st.ended=level>=3
    for h=0,200,0.01 do eq(#L.step(st,1,h,D,seeded(5)),0,'events at hour '..h) end
    eq(L.trigger(st,D),false,'debug trigger')
end)
test('7 save in warning, load: remaining time kept',function()
    local st=L.newState(0,D,seeded(6))
    L.trigger(st,D)
    L.step(st,47.5,0,D,seeded(7))
    local copy={}
    for k,v in pairs(st) do copy[k]=v end
    local back=L.restore(copy,0,D,seeded(8))
    eq(back.phase,'warning')
    near(L.secondsToImpulse(back),D.warningSeconds-47.5,1,'seconds to impulse')
    eq(L.restore({version=99},5,D,seeded(9)).phase,'idle','unknown version is reseeded')
end)

-- Lead requirements.
test('dream mode never lowers health below 1',function()
    local r=seeded(10)
    for _=1,20000 do
        local cur=r()*150
        local after=L.applyDamage('dream',cur,r()*200)
        if cur>=1 then assert(after>=1,'from '..cur..' to '..after) else eq(after,cur) end
    end
    local s=L.validate({mode='dream',damagePerSecondPct=20})
    local health=runEmission(s,true,{health=3})
    eq(health,1,'wounded player in dream mode')
end)
test('dream mode: unprotected player at full health is taken, protected is not',function()
    local health,_,taken=runEmission(D,true)
    near(health,10,1,'health');eq(taken,true,'unprotected')
    local _,_,taken2=runEmission(D,true,{resist=100,helmet=true})
    eq(taken2,false,'immune with helmet')
end)
test('wake point is never an interior and Ghostgate is outside the zone',function()
    local r=seeded(11)
    for level=0,3 do
        for _=1,2000 do
            local a=L.wakeAnchor(level,{x=(r()-.5)*2e5,y=(r()-.5)*2e5},r)
            assert(a.kind=='ghostgate' or a.kind=='citadel','kind '..tostring(a.kind))
            assert(a.cell==nil,'anchor names a cell')
            local key=math.floor(a.pos[1]/8192)..','..math.floor(a.pos[2]/8192)
            if a.kind=='ghostgate' then assert(not RM[key],'ghostgate in zone '..key) eq(key,'2,4')
            else assert(RM[key],'citadel outside zone '..key) end
        end
    end
end)
test('wake point: citadel share grows with story level, nearest citadel chosen',function()
    local share={}
    for level=0,2 do
        local r,n=seeded(12),0
        for _=1,4000 do if L.wakeAnchor(level,{x=0,y=0},r).kind=='citadel' then n=n+1 end end
        share[level]=n/4000
        near(share[level],L.CITADEL_WEIGHT[level],.05,'level '..level)
    end
    assert(share[0]<share[1] and share[1]<share[2])
    eq(L.wakeAnchor(1,{x=3000,y=88000},function() return 0 end).id,'vemynal')
end)
test('no effect outside the zone in every mode',function()
    for _,m in ipairs(L.MODES) do
        local health,disease,taken=runEmission(L.validate({mode=m}),L.isZoneCell(ext(-2,7,'West Gash Region')))
        eq(health,100,m);eq(disease,nil,m);eq(taken,false,m)
    end
end)
test('emissions end with C3_DestroyDagoth and not before',function()
    local q={}
    local function quest(id) return q[id] end
    eq(L.storyLevel(quest),0)
    q.a2_2_6thhouse={started=true};eq(L.storyLevel(quest),1)
    q.a2_6_incarnate={started=true};eq(L.storyLevel(quest),2)
    q.c3_destroydagoth={started=true,finished=false};eq(L.storyLevel(quest),2)
    q.c3_destroydagoth.finished=true;eq(L.storyLevel(quest),3)
end)

-- Rules behind the numbers.
test('impulse gives exactly 15 ticks at any frame rate',function()
    for _,dt in ipairs({1/144,1/30,.37,1,7,500}) do
        local st=L.newState(0,D,seeded(13))
        L.trigger(st,D)
        local ticks,t=0,0
        while t<400 do ticks=ticks+count(L.step(st,dt,0,D,seeded(14)),'tick');t=t+dt end
        eq(ticks,L.IMPULSE_SECONDS,'dt '..dt)
    end
end)
test('phases run in order and schedule the next emission',function()
    local st=L.newState(0,D,seeded(15))
    assert(st.nextHour>=36 and st.nextHour<=96,'first interval '..st.nextHour)
    local seen={}
    local h=st.nextHour
    for _=1,250*10 do
        for _,e in ipairs(L.step(st,.1,h,D,seeded(16))) do if e~='tick' then seen[#seen+1]=e end end
    end
    eq(table.concat(seen,','),'warning,impulse,aftermath,idle')
    assert(st.nextHour>=h+36 and st.nextHour<=h+96,'next interval')
end)
test('rest through the start skips the warning; disable does not fire on re-enable',function()
    local st=L.newState(0,D,seeded(17))
    local ev=L.step(st,.1,st.nextHour+5,D,seeded(18))
    eq(ev[1],'impulse')
    local off=L.validate({enabled=false})
    local st2=L.newState(0,D,seeded(19))
    L.step(st2,.1,st2.nextHour+50,off,seeded(20))
    eq(#L.step(st2,.1,st2.nextHour-1,D,seeded(21)),0,'re-enabled')
end)
test('protection: helmet 15 %, resist caps damage at 50 %, disease falls fully',function()
    local d,c=L.protection(0,true);near(d,.85,1e-9);eq(c,1)
    d,c=L.protection(50,false);near(d,.5,1e-9);near(c,.5,1e-9)
    d,c=L.protection(100,true);near(d,.425,1e-9);eq(c,0)
    d,c=L.protection(250,false);near(d,.5,1e-9);eq(c,0)
    for i=1,200 do eq(L.rollDisease(D,0,function() return (i-1)/200 end),nil,'immune') end
end)
test('mild mode: disease, no damage, no Dream',function()
    local health,disease,taken=runEmission(L.validate({mode='mild'}),true)
    eq(health,100);assert(disease,'disease');eq(taken,false)
end)
test('corprus is never given',function()
    local r=seeded(22)
    for _=1,5000 do local id=L.rollDisease(D,1,r);assert(id and id~='corprus',tostring(id)) end
end)
test('settings are clamped',function()
    local s=L.validate({mode='nuke',intervalMinHours=100,intervalMaxHours=20,damagePerSecondPct=1/0,
        warningSeconds=-5,dreamThresholdPct='x',diseaseChancePct=300})
    eq(s.mode,'dream');eq(s.intervalMinHours,100);eq(s.intervalMaxHours,100);eq(s.damagePerSecondPct,6)
    eq(s.warningSeconds,30);eq(s.dreamThresholdPct,25);eq(s.diseaseChancePct,100)
end)
test('Dreamer\'s Mark: Temple interiors cure, exteriors do not',function()
    eq(L.curesMark({isExterior=false,name='Ghostgate, Temple'}),true)
    eq(L.curesMark({isExterior=false,name='Vivec, High Fane'}),true)
    eq(L.curesMark({isExterior=false,name='Balmora, Council Club'}),false)
    eq(L.curesMark(ext(2,4,'Ashlands Region')),false)
end)

print(('%d passed, %d failed'):format(passed,failed))
os.exit(failed==0 and 0 or 1)
