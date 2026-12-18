-- This fixture provides two deterministic pair offers and a fake journal sink.
-- No input sequence may start a job without reviewing the currently selected set.
math.randomseed(scenarioSeed,91)
local rand=math.random
local counts,path={},{}
local function mark(k)
    path[#path+1]=k
    counts[k]=(counts[k] or 0)+1
end
local function expect(ok)
    assert(ok,table.concat(path,' > ')..' screen='..tostring(ui and ui.model.screen))
end
local function openReview()
    expect(not ui.confirm)
    if rand(2)==1 then keys[9]();mark('hotkey')
    else P.action(ui,action('all'));mark('click') end
    expect(ui.confirm and ui.confirm.action.id=='all')
    expect(started==0)
end
local function back()
    if rand(2)==1 then keys[8]() else P.confirm(ui,false) end
    expect(not ui.confirm)
end
identifyPreview()
keys[6]();retrieve()
local drop=rand(2)==1 and 'a' or 'c'
local keep=drop=='a' and 'c' or 'a'
local stale=action('all').reviewRows
openReview()
ui.dispatch('excludeReviewPair',drop,{},stale)
expect(#ui.confirm.action.reviewRows==1 and ui.confirm.action.reviewRows[1].a==keep)
back()
local function pending()
    expect(ui and ui.model.screen=='preview' and not ui.confirm)
    local list=action('all').reviewRows
    expect(#list==1 and list[1].a==keep)
    expect(started==0 and backupGates==0 and #backupCalls==0 and discarded==0)
    mark('preserved')
end
pending()
local view,room=require('search_view'),require('room_view')
local hub,covered=false,false
room.hubVisible=function() return hub end
view.hasModal=function() return ui~=nil end
view.modalLostFocus=function() return hub end
view.coverForHub=function(on) covered=on;return true end
local backup=true
local function visit()
    ui.dispatch('wanted')
    if ui.confirm then
        expect(ui.confirm.action.id=='allowMonsters')
        P.confirm(ui,true)
    end
    expect(ui.model.screen=='wanted')
    ui.dispatch('routeReserves')
    expect(ui.model.screen=='routeReserves')
    keys[8]()
    mark('reserves')
end
local function help()
    ui.dispatch('skills')
    expect(ui.model.screen=='goals' and ui.model.inlineQuotas)
    ui.dispatch('editQuota','hp1')
    expect(ui.model.screen=='quota-hp3')
    keys[8]()
    expect(ui.model.screen=='goals' and ui.selected=='hp1')
    keys[8]()
    mark('talent_back')
end
local function hubVisit()
    openReview()
    hub=true;tick()
    expect(covered)
    backup=not backup
    setBackup(backup)
    for i=1,rand(1,9) do tick() end
    expect(started==0 and covered)
    hub=false
    for i=1,10 do tick() end
    expect(not covered)
    mark('hub_return')
end
local function replay()
    openReview()
    ui.dispatch('excludeReviewPair',keep,{},stale)
    ui.dispatch('all',nil,{},stale)
    expect(ui.confirm and #ui.confirm.action.reviewRows==1 and ui.confirm.action.reviewRows[1].a==keep)
    back()
    mark('stale_review')
end
local function detail()
    openReview()
    local changes=ui.confirm.action.skillChanges
    ui.confirm.skill=assert(changes.increases[1] or changes.decreases[1])
    keys[8]()
    expect(ui.confirm and not ui.confirm.skill)
    back()
    mark('nested_back')
end
local todo={visit,help,hubVisit,replay,detail}
for i=1,rand(2,6) do todo[#todo+1]=todo[rand(5)] end
while #todo>0 do
    local f=table.remove(todo,rand(#todo))
    f()
    pending()
end
if not backup then setBackup(true);tick();pending() end
openReview()
local mode=scenarioSeed%5
if mode==0 then
    mark('unload')
    unload()
    keys[13]();keys[9]()
    expect(not ui and started==0 and backupGates==0)
elseif mode==1 then
    mark('session_change')
    replaceIdentity('save')
    P.confirm(ui,true)
    expect(started==0 and #backupCalls==0)
elseif mode==2 then
    mark('settings_race')
    setBackup(false)
    P.confirm(ui,true)
    pending()
    openReview()
    P.confirm(ui,true)
    expect(started==1 and #consumed==1 and consumed[1].a==keep and #backupCalls==2)
    expect(backupCalls[1]:match('^history\n'))
elseif mode==3 then
    mark('backup_busy')
    failBackup=true
    P.confirm(ui,true)
    expect(started==0 and #backupCalls==1)
else
    mark('submit_one')
    keys[9]()
    expect(started==0 and ui.confirm)
    P.confirm(ui,true)
    expect(started==1 and #consumed==1 and consumed[1].a==keep and #backupCalls==2)
    expect(backupCalls[1]:match('^stage\n'))
end
return counts
