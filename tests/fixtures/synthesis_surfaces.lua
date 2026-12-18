-- Use Slate-style click latches, including the second tick after release.
props.AddChildToOverlay=props.AddChild
function props:SetHorizontalAlignment(n) self.align=n end
function props:SetClickMethod(n) self.method=n end
function props:SetRenderOpacity(n) self.opacity=n end
require('pad_input').pointer=function() return 0 end
local W=require('workshop_ui')
local F=require('field_planner')
local C=require('completed_view')
local B=require('build_view')
local R=require('reserve_view')
local darkskin=require('glass_workshop')
local index,trees={caps={}},{ }
for i=1,14 do
    local id='qa'..i
    db.skills[id]={name="Test"..i,id=id}
    trees[i]=db.skills[id]
    db.species[id]={rank="S",name="Monster"..i}
    index.caps[id]=200
end
m.favorite,m.skills=true,{}
local m2={}
for k,v in pairs(m) do m2[k]=v end
m2.id='32cc9'
local raw,records={monsters={m,m2},registered={}},{[m.id]={},[m2.id]={}}
local wanted=require('wanted_view')
local catalog={species={T={name="Target",rank="X",catalogId="ケイローン"},
    A={name="First",rank="G"},B={name="Second",rank="G"},C={name="Third",rank="G"}},
    wantedGraph={rules={T={{"A","B"}},A={{"B","C"}}},carriers={},rank={T=9,A=1,B=1,C=1}}}
local dex={registered={},monsters={}}
local choices={wantedEnabled=true,wantedSpecies={"T"},monsterConsent=true}
local function expect(value,why)
    assert(value,case..': '..tostring(why))
    return value
end
local function checked(ui)
    local selected=ui.state.selected
    local n=0
    for id,b in pairs(ui.visibleRows or {}) do
        if b.padRole=='rowSelected' then
            expect(id==selected,'wrong background '..tostring(id))
            expect(b.rowLook=='selected' or b.rowLook=='pad','stale tint '..tostring(b.rowLook))
            n=n+1
        else
            expect(b.rowLook~='selected','two selected backgrounds')
        end
    end
    if ui.visibleRows and ui.visibleRows[selected] then expect(n==1,'no unique selection') end
end
local hits={}
local function roundtrip(page,topic,field)
    case=locale.current()..' '..tostring(darkskin.dark)..' '..page.screen
    actions={}
    page=workspace(page,true)
    if field then F.decorate(page) end
    local ok,why=V.panel(pc,page,dispatch)
    expect(ok,why)
    local ui=V.padOwner()
    expect(ui and ui.state.model.screen==page.screen,'screen')
    case=case..' '..ui.width..'x'..ui.height
    expect(#ui.nav.keys.tabs==5,'main tab count')
    if page.subtabs then expect(#ui.nav.keys.subtabs==#page.subtabs,'subtabs') end
    checked(ui)
    for _,row in ipairs(page.rows or {}) do
        local id=row.id
        local b=ui.visibleRows and ui.visibleRows[id]
        if b and id~=ui.state.selected and b.enabled~=false and b.latch and b.inactiveRole then
            hits[page.screen]=(hits[page.screen] or 0)+1
            b.latch.checked=true
            V.tick()
            V.tick()
            ui=V.padOwner()
            expect(ui.state.selected==id,'click lost '..tostring(id))
            checked(ui)
            break
        end
    end
    if page.screen=='completed' then
        local previous=ui.state.selected
        expect(V.navigate(previous==m.id and 'down' or 'up'),'keyboard')
        ui=V.padOwner()
        expect(previous~=ui.state.selected,'keyboard selection did not move')
        checked(ui)
    end
    local selected=ui.state.selected
    expect(V.openGuide(),'F8 help')
    local guide=V.padOwner()
    expect(guide.state.selected==topic,'help opened '..tostring(guide.state.selected)..' instead of '..topic)
    checked(guide)
    V.navigate('down')
    expect(V.padOwner().state.selected~=topic,'guide selection did not move')
    checked(V.padOwner())
    expect(V.guideKey(0,true),'return')
    local back=V.padOwner()
    expect(back.state.model==page and back.state.selected==selected,'return changed selection')
    expect(#actions==0,'unexpected action while browsing')
    checked(back)
    V.close()
end
for _,code in ipairs(locale.option('').values) do
    locale.set(code)
    for _,dark in ipairs({true,false}) do
        darkskin.dark=dark
        for _,size in ipairs({{760,440},{920,560},{1140,670}}) do
            local width,height=table.unpack(size)
            P.window=function(state,_,...)return window(state,{width=width,height=height},...)end
            roundtrip(C.model(raw,records,db,{}),'builds')
            roundtrip(items.model(m,db,bag,{}),'builds')
            roundtrip(items.model(m,db,{},{slot=1}),'builds')
            roundtrip(wanted.controls({monsterConsent=true,wantedEnabled=true}),'monsters')
            roundtrip(wanted.model(dex,catalog,choices),'monsters',true)
            roundtrip(wanted.reserves(dex,catalog,{wantedEnabled=false,buildsEnabled=false}),'reserves')
            roundtrip(wanted.reserves(dex,catalog,choices),'reserves')
            roundtrip({screen='preview',title='Preview',rows={{id=1,label='First'},{id=2,label='Second'}}},'start')
            roundtrip(B.model({slot=1,pickSpecies=true,draft={skills={}}},raw,db,index,{}),'builds')
            roundtrip(B.model({slot=1,pickPeak=true,draft={species='qa1',skills={}}},raw,db,index,{}),'builds')
            roundtrip(B.model({slot=1,draft={species='qa1',skills={}}},raw,db,index,{}),'builds')
            roundtrip(require('goal_view').reserves(trees,raw,db,index,{configuredThresholds={qa2=2}}),'goals',true)
            roundtrip(R.list(trees,raw,{thresholds={qa2=2}},index),'goals',true)
            roundtrip(R.editor('qa1',trees[1].name,2,1,false,true,true),'goals')
            roundtrip(require('goal_view').reserves(trees,raw,db,index,
                {configuredThresholds={qa2=2},quotasPaused=true},'qa2'),'goals',true)
            local locks=W.materials({monsters={},registered={}},db,{targets={}})
            assert(locks.sections[3].text==require('reserve_controls').words()[1]..' → '..locks.actions[2].label)
            roundtrip(locks,'reserves')
            local held=W.materials(raw,db,{targets={'qa1'},byTarget={qa1={[m.id]=true}}})
            assert(#held.rows==2)
            roundtrip(held,'reserves',true)
            roundtrip(W.settings({}),'rules',true)
            roundtrip(require('recovery_view').build({enabled=false,pairs={}},raw,db,{}),'recovery')
            roundtrip(F.status({items={{name='A',action='Lv.100',reason='Lv.49'}}}),'start',true)
        end
    end
end

for _,id in ipairs({'builds','completed','trainingItems','goals','quotas','locks'}) do
    assert((hits[id] or 0)>=36,id..' did not receive single clicks in both larger windows')
end
