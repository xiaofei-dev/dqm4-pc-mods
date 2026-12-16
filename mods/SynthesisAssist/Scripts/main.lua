for _, folder in ipairs({
    "ue4ss/Mods/SynthesisAssist/Scripts/", "Mods/SynthesisAssist/Scripts/",
    "ue4ss/Mods/ModHub/Scripts/", "Mods/ModHub/Scripts/",
}) do package.path = folder .. "?.lua;" .. package.path end

local hasHub,hub=pcall(require,"modhub.client")
if not hasHub or type(hub)~="table" or type(hub.register)~="function"
    or type(hub.onApply)~="function" or type(hub.tick)~="function" then
    print("[SynthesisAssist] Mod Hub is required.\n")
    return
end

local locale = require("synth_locale")
local gameLanguage=require("game_language")
local hoverActions=require("hover_actions")
local padCopy=require("pad_copy")
local padInput=require("pad_input").new()
local padEnabled,padOwner,padSlot,padSleep=true,nil,nil,0
local tr = locale.t
local feedback = require("native_feedback")
local helpers = require("UEHelpers")
local catalog = require("catalog")
local roster = require("roster")
local upgradePlan = require("upgrade_plan")
local pairSearch = require("pair_search")
local searchCache={}
local pages = require("preview_pages")
local room = require("room_view")
local view = require("search_view")
local version="3.2.14"
view.version=version
local batch = require("batch")
local driver = require("batch_driver")
local controller = require("mating_controller")
local goals = require("goal_planner")
local goalView = require("goal_view")
local picker = require("target_picker")
local scopes = require("selection_scope")
local journal = require("resume_journal").open()
local reserve = require("goal_reserve").open()
local prefModule=require("synthesis_settings")
local prefs=prefModule.open()
local ui=require("workshop_ui")
local priorities=require("synthesis_priorities")
local priorityView=require("priority_view")
local parentPolicy=require("parent_policy")
local wantedView=require("wanted_view")
local settings,policy,rawRoster,pageName,editingTree,textPriorities
local buildState,fieldPlan
local dispatch,problem,dismiss,loadRules
local moleDlc,scoutOverlay,displayedMoleDlc=true,false
local scoutPosition="right"
local tracker=require("scout_tracker")
local birthPace=require("birth_pace")
local batchClock=require("batch_clock")
local target,choosing,recovery,lastRecovery,routeOpen,lockMenu,discardPrompt
local pending,run,shownStatus,resumeSearch,readySearch
local enabled, pc, scene, scan, db, skillIndex, lastReport, sample
local noticeUntil,returnMenu,hubCovered,hadFocusLoss,hubProbe
local follow={mode="auto"}
local function log(s) print("[SynthesisAssist] " .. s .. "\n") end
local completed=require("completed_view")
completed.store,completed.issue=require("completed_store").open(prefs.path)
function completed.failure(err)
    log("completed: "..tostring(err or completed.issue))
    return completed.words()[15]
end
if roster.bindCompleted then
    roster.bindCompleted(function(raw)
        if not completed.store then return nil,completed.failure() end
        local records,why=completed.store:bind(raw)
        if not records then return nil,completed.failure(why) end
        return true
    end)
end
function completed.refresh(raw,rules)
    if completed.store then
        local ok,err=require("build_favorites").refresh(raw,rules,db,log,completed.store)
        if ok then return true end
        problem(completed.failure(err))
    else problem(completed.failure()) end
end

local function valid(o)
    if not o then return false end
    local ok,live=pcall(function() return o:IsValid() end)
    return ok and live==true
end
local function finishBackup(status,detail)
    if not run or not run.backup then return end
    local ok,err=run.backup:finish(status,detail)
    run.backup=nil
    if not ok then log("batch history: "..tostring(err)); return err end
end
local function releaseClock(reason)
    if run then run.clockTried=true end
    local active=batchClock.active()
    local restored=batchClock.reset(pc)
    if active then
        log("batch clock="..(restored and "released" or "restoring").." reason="..reason)
        shownStatus=nil
    end
end
local function close(keepView,immediate)
    releaseClock("close")
    birthPace.reset()
    noticeUntil,returnMenu,hubCovered,hadFocusLoss,hubProbe=nil,nil,nil,nil,nil
    follow.notice=nil
    padInput:reset()
    padOwner,padSlot=nil,nil
    if not keepView and view.resetPad then pcall(view.resetPad) end
    if run then log("batch stopped: panel closed or scene changed") end
    finishBackup("interrupted")
    pending,run,shownStatus,resumeSearch,readySearch=nil,nil,nil,nil,nil
    choosing,recovery,lastRecovery,routeOpen=nil,nil,nil,nil
    lockMenu,discardPrompt=nil,nil
    pageName,editingTree,rawRoster,textPriorities=nil,nil,nil,nil
    buildState,fieldPlan,completed.bag=nil,nil,nil
    pc,scene,scan,lastReport,sample = nil,nil,nil,nil,nil
    if keepView~=true then
        room.reset()
        view.close(immediate)
    end
end

-- UE4SS keeps key handlers for the life of the VM. Register each physical
-- key once, then resolve its current action on the game thread.
local shortcuts={search="F6",history="F5",keys={},order={},generation=0,bindingRevision=0}
for i,id in ipairs({"F1","F5","F6","PAUSE","NUM_ZERO","NUM_ONE","NUM_TWO","NUM_THREE",
        "NUM_FOUR","NUM_FIVE","NUM_SIX","NUM_SEVEN","NUM_EIGHT","NUM_NINE"}) do
    local key=Key[id]
    if key or id=="F5" or id=="F6" then
        local label=id
        if id=="PAUSE" then label="Pause"
        elseif id:match("^NUM_") then label="Num "..tostring(i-5) end
        shortcuts.order[#shortcuts.order+1]=label
        shortcuts.keys[label]=key
    end
end
local function keyOption(tab,id,label,help,default,other)
    local list={}
    -- The initial schema accepts *both* defaults for either slot, so a saved
    -- swap survives a restart. Once loaded, hide the other action's key.
    for _,name in ipairs(shortcuts.order) do
        if not shortcuts.loaded or name~=other then list[#list+1]=name end
    end
    if shortcuts.loaded and default==other then
        default=id=="searchKey" and shortcuts.search or shortcuts.history
    end
    return {id=id,tab=tab,label=label,help=help,kind="list",global=true,values=list,default=default}
end
local registeredLanguage, requestedLanguage
do
    local ok,chosen,game=pcall(locale.savedChoice)
    if ok and chosen then
        follow.mode=chosen
        -- Only an out-of-list legacy pair needs a one-registration default.
        -- Once the Hub saves the bare choice, restore Auto as the default.
        if game and chosen~="auto" then follow.seed=chosen end
        locale.set(chosen=="auto" and (game or "en") or chosen)
    end
end
local autoBackup=true
local fastBatch=true
local batchFiveX=true
-- Mod Hub owns the online notice. Publish only our local state, including
-- what to check after a batch was interrupted instead of resuming it.
function shortcuts.status()
    if type(hub.status)~="function" then return end
    if not enabled then return hub.status("") end
    if shortcuts.interrupted then
        return hub.status(tr("批次已中断，按 F5 核对记录。","Batch interrupted. Press F5 to check the record."),"warn")
    end
    local on,off=tr("开启","On"),tr("关闭","Off")
    hub.status(ui.backupLabel().." "..(autoBackup and on or off).."  ·  "..
        tr("抓怪指引","Scouting guide").." "..(scoutOverlay and on or off),autoBackup and "info" or "warn")
end
local function registerHub()
    local language = (follow.seed or "").."/"..locale.current()..(shortcuts.loaded and shortcuts.search.."/"..shortcuts.history or "")
    local request=shortcuts.overlayRequest
    if request then language=language.."/guide="..tostring(request.show) end
    if language == registeredLanguage then return end
    registeredLanguage = language
    local tab = tr("设置", "Settings")
    local batchTab=tr("批量合成","Batch synthesis")
    local scoutTab=tr("抓怪指引","Scouting guide")
    local guide={id="scoutOverlay",label=tr("常驻抓怪指引","Keep scouting guide visible"),tab=scoutTab,
        kind="bool",default=false,help=padCopy.fieldHelp(),onText=tr("开启","On"),offText=tr("关闭","Off")}
    if request then
        -- Hub protocol 1 has no setter. On registration it keeps valid
        -- options and persists the default for an out-of-list value. Offer
        -- just the requested boolean until the Hub acknowledges it, then
        -- restore the ordinary checkbox. The stored type never changes.
        guide.kind,guide.default,guide.values="list",request.show,{request.show}
    end
    local schema={protocol=1,id="SynthesisAssist",name="Synthesis Assist",version=version,noPresets=true,
        description=tr("F6 打开方案并刷新任务。在空白选亲页按 F6 搜索配对。F8 取消，F5 查看上次批次。","F6 opens plans and refreshes tasks. With both parent slots empty, F6 finds pairs. F8 cancels. F5 shows the last batch."),
        tabs={tab,batchTab,scoutTab},tabAliases=locale.tabAliases(),options={locale.hubOption(tab,follow.seed),
            keyOption(tab,"searchKey",tr("搜索配对 / 刷新任务","Find pairs / Refresh tasks"),
                tr("打开毕业方案，按当前牧场更新抓怪和练级任务。只有空白选亲页能开始合成。","Open builds and update scouting and training tasks from the current paddock. Start synthesis only with both parent slots empty."),"F6",shortcuts.history),
            keyOption(tab,"historyKey",tr("上次批次快捷键","Last batch key"),
                tr("在选亲页查看已完成、跳过和待核实的配对。查看记录不会继续合成。","At parent selection, check completed, skipped and unverified pairs. Opening the record never resumes synthesis."),"F5",shortcuts.search),
            {id="hoverHints",label=hoverActions.setting(),help=hoverActions.description(),tab=tab,kind="bool",default=true,
             onText=tr("开启","On"),offText=tr("关闭","Off")},
            {id="gamepad",label=padCopy.setting(),help=padCopy.description(),tab=tab,kind="bool",default=true,
             onText=tr("开启","On"),offText=tr("关闭","Off")},
            {id="autoBackup",label=ui.backupLabel(),help=ui.backupHelp(),tab=batchTab,kind="bool",default=true,
             onText=tr("开启","On"),offText=tr("关闭","Off")},
            {id="fastBatch",label=tr("加速批量合成","Faster batch synthesis"),tab=batchTab,kind="bool",default=true,
             help=tr("更快操作配种菜单，仍逐对核验。关闭后，下次确认批次时使用原速。","Respond faster to menus. Each pair is still verified. Turn off to use normal speed from the next batch."),
             onText=tr("开启","On"),offText=tr("关闭","Off")},
            {id="batchFiveX",label=tr("批量合成全程 5 倍速","5× game speed during batches"),tab=batchTab,kind="bool",default=true,
             disabledBy="fastBatch",disabledIf=false,disabledText=tr("加速批量合成","Faster batch synthesis").." · "..tr("关闭","Off"),
             help=tr("需开启加速批量合成。确认后临时将单机游戏调至 5 倍速。结束或按 F8 即恢复。关闭此项只加快菜单和过场。","Requires faster batch synthesis. Runs the offline game at 5× during a confirmed batch. Restores speed at the end or on F8. Turn this off for menu and fade acceleration only."),
             onText=tr("开启","On"),offText=tr("关闭","Off")},
            {id="moleDlc",label=tr("有鼹鼠迷宫 DLC","I have the Mega Mole Hole DLC"),tab=scoutTab,kind="bool",default=true,
             help=tr("抓怪指引可推荐去鼹鼠迷宫再抓已获得的怪物。关闭后只查野外地点和可捕获的下级材料。","The scouting guide can suggest the Mega Mole Hole for monsters you have obtained. Turn this off to see only wild locations and lower-tier materials you can scout."),
             onText=tr("开启","On"),offText=tr("关闭","Off")},
            guide,
            {id="scoutPosition",label=tr("抓怪指引位置","Scouting guide position"),tab=scoutTab,kind="list",default="right",
             disabledBy="scoutOverlay",disabledIf=false,disabledText=scoutTab.." · "..tr("关闭","Off"),
             help=tr("选择屏幕左侧或右侧，避开底部道具栏。","Choose a side for the guide above the item bar."),
             values={"right","left"},names={right=tr("右上","Upper right"),left=tr("左上","Upper left")}}}}
    if type(hub.connected)=="function" and hub.connected() then
        shortcuts.schema=schema
    else
        hub.register(schema)
    end
end
function shortcuts.syncHub()
    -- Consume the current revision first, including any pending pause.
    -- Changing the schema before that read would discard the old revision's
    -- pause. Register and send the new revision in one game-thread callback.
    hub.tick()
    if shortcuts.schema then
        hub.register(shortcuts.schema)
        shortcuts.schema=nil
        hub.tick()
    end
end
local function flushBeforeHandoff()
    if pageName=="settings" and view.flushRules then
        local ok,saved=pcall(view.flushRules)
        if not ok or not saved then log("Rules draft could not be saved before leaving the workshop") end
    end
end
local function applyLanguage()
    if not requestedLanguage or run then return end
    if requestedLanguage~=locale.current() then flushBeforeHandoff() end
    if locale.set(requestedLanguage) then
        shortcuts.generation=shortcuts.generation+1
        if pc or scan or pending or readySearch or pageName then close(false,true) end
        db,skillIndex,searchCache=nil,nil,{}
        tracker.invalidate()
        if noticeUntil and follow.notice then follow.refreshNotice() end
        registerHub()
        shortcuts.status()
    end
    requestedLanguage=nil
end
function follow.poll()
    if follow.ready and (follow.mode~="auto" or not shortcuts.loaded) then return end
    local now=os.time()
    if now==follow.lastPoll then return end
    follow.lastPoll=now
    -- Record startup readiness once, even when the saved mode is manual.
    -- The player may select Auto later in a menu with no title or field UI.
    if not follow.ready then
        if not gameLanguage.ready() then return end
        follow.ready=true
        if not shortcuts.loaded then follow.lastPoll=nil; return end
        if follow.mode~="auto" then return end
    end
    local game=gameLanguage.current()
    if not game or game=="auto" or locale.decodeChoice(game)~=game then return end
    requestedLanguage=game
    applyLanguage()
end
registerHub()
hub.onApply(function(values, active)
    -- A guard pause and manual deactivation both invalidate all pending
    -- confirmations, scans and key events, regardless of the saved switch.
    if not active then
        enabled=false
        shortcuts.generation=shortcuts.generation+1
        if run then shortcuts.interrupted=true end
        searchCache={}
        flushBeforeHandoff()
        close(false,true)
        tracker.reset()
    end
    -- A pause or language change can arrive while an accepted F2 / L3
    -- toggle is still queued. Only its requested value acknowledges it.
    if shortcuts.overlayRequest and values.scoutOverlay==shortcuts.overlayRequest.show then
        shortcuts.overlayRequest=nil
    end
    autoBackup=values.autoBackup~=false
    fastBatch=values.fastBatch~=false
    batchFiveX=values.batchFiveX~=false
    if run and (not fastBatch or not batchFiveX) then releaseClock("settings") end
    if active and (scoutOverlay~=(values.scoutOverlay==true) or not enabled) then
        tracker.useDefault(values.scoutOverlay==true)
    end
    moleDlc,scoutOverlay=values.moleDlc~=false,values.scoutOverlay==true
    scoutPosition=values.scoutPosition=="left" and "left" or "right"
    if padEnabled~=(values.gamepad~=false) then
        padEnabled,padSleep=values.gamepad~=false,0
        padOwner,padSlot=nil,nil
        padInput:reset()
        if view.resetPad then pcall(view.resetPad) end
    end
    if view.setHints then view.setHints(values.hoverHints~=false) end
    local search=shortcuts.keys[values.searchKey] and values.searchKey or "F6"
    local history=shortcuts.keys[values.historyKey] and values.historyKey or "F5"
    if history==search then history=search=="F5" and "F6" or "F5" end
    if not shortcuts.loaded or shortcuts.search~=search or shortcuts.history~=history then
        -- Only the configurable shortcuts change meaning here. A queued
        -- F8 must still be able to stop a live batch after a remap.
        shortcuts.bindingRevision=shortcuts.bindingRevision+1
        log("shortcuts search="..search.." lastBatch="..history)
    end
    shortcuts.loaded,shortcuts.search,shortcuts.history=true,search,history
    locale.setKeys(search,history)
    local choice=locale.decodeChoice(values.language)
    if choice then
        if choice~=follow.mode then
            -- A later manual choice or a return to Auto supersedes any
            -- language change queued while a birth was being verified.
            requestedLanguage,follow.lastPoll=nil,nil
        end
        follow.mode,follow.seed=choice,nil
        if choice=="auto" then follow.poll()
        else requestedLanguage=choice; applyLanguage() end
    end
    registerHub()
    enabled = active==true
    shortcuts.status()
end)

local function showText(owner,content,firstPage,passThrough,requireModal)
    local ok,err=pcall(view.show,owner,content,firstPage,passThrough)
    if not ok then
        view.close(true)
        log("text overlay: "..tostring(err))
        if not passThrough and not requireModal then pcall(view.show,owner,content,firstPage,true) end
    end
    return ok and err~=false
end

-- Retain only the passive report data, never the job or its approved actions.
-- If a queued language arrives at batch completion, the notice and the
-- returning workshop must agree with the newly translated controls.
function follow.summary(n)
    return (tr("已完成 %d 对合成，共投入 %d 点，子代继承了 %d 条进化树", "Completed %d pairs, spent %d points and passed down %d evolved talents.")):format(n.count,n.spent,n.upgrades)
end
function follow.details(s,historyError,births)
    if historyError then s=s.."\n"..historyError end
    if births and #births>0 then
        local code=locale.current()
        local names=require("local_names_world")[code] or (code=="en" and require("local_names_en") or require("local_names"))
        local entries={}
        for i,birth in ipairs(births) do entries[i]=names.species[birth.key] or birth.name end
        s=s.."\n"..tr("已解锁图鉴目标：%s","Monsterpedia goals unlocked: %s"):format(table.concat(entries,tr("、",", ")))
    end
    return s
end
function follow.refreshNotice()
    local n=follow.notice
    local report=follow.details(follow.summary(n),n.error,n.births)
    if returnMenu then returnMenu.report=report end
    if valid(n.owner) then showText(n.owner,{report..tr("\nF8 收起", "\nF8  Close")},nil,true) end
end

-- A verified newborn can reach the paddock before the native exit fade finishes.
-- Reports never acquire focus or stop the actor that completes that transition.
local function finishWithNotice(s,status,summary)
    releaseClock(status or "notice")
    local owner=pc
    local historyError=finishBackup(status or "stopped",s)
    local births=run and run.wantedBirths
    s=follow.details(s,historyError,births)
    local completed=status=="done" and run and run.returnToWorkshop and not run.stopAfter and
        {world=run.world,report=s,fromPad=run.fromPad,delay=5}
    run=nil
    close()
    if valid(owner) then
        if summary then
            summary.owner,summary.error,summary.births=owner,historyError,births
            follow.notice=summary
        end
        showText(owner,{s..tr("\nF8 收起", "\nF8  Close")},nil,true)
        -- This report passes input to the game. Do not bind B here: the
        -- native screen also receives it. F8 can still dismiss it early.
        noticeUntil=os.time()+12
        returnMenu=completed
    end
end

local function display(model)
    if not view.panel or not valid(pc) then return false end
    if db and (model.screen=="goals" or model.screen=="quotas" or model.screen=="preview" or model.screen=="builds") then
        local search=pending and pending.search
        model.hintData={db=db,index=skillIndex,policy=policy,stock=search and search.originalStock
            or (rawRoster and rawRoster.monsters and parentPolicy.stock(rawRoster.monsters))}
    end
    local hasRoute=pending and not pending.scopeError and pending.search.goal~=nil
    local workspace=ui.workspace(model,hasRoute)
    if fieldPlan then require("field_planner").decorate(workspace) end
    local ok,shown,err=pcall(view.panel,pc,workspace,dispatch)
    if ok and shown then
        -- A guide is an overlay. Switching workspaces, in contrast, retires
        -- the editor so its draft cannot hide a later field task refresh.
        if model.screen~="builds" then buildState=nil end
        if fieldPlan then fieldPlan.taskModel,fieldPlan.taskRefresh=nil,nil end
        if pageName~=model.screen then log("panel "..model.screen) end
        pageName=model.screen
        displayedMoleDlc=moleDlc
        return true
    end
    log("mouse panel: "..tostring(err or shown))
    pageName=nil
    return false
end
-- A background search never owns input. Keep the native menu usable even
-- when the compact widget cannot be created on the current viewport.
local function background(s,meter)
    local ok,shown=false,false
    if view.background then ok,shown=pcall(view.background,pc,s,meter) end
    if not ok or not shown then showText(pc,{s},nil,true) end
    pageName="background"
end
local function message(s,meter)
    if not valid(pc) then return end
    if run and view.progress then
        local ok,shown=pcall(view.progress,pc,s,function() dismiss() end)
        if ok and shown then pageName="running"; return end
    end
    if scan then return background(s,meter) end
    if not scan and not run and not choosing and not recovery and not routeOpen then
        local m=ui.status(s)
        if pending then m.actions[#m.actions+1]=ui.action("back",tr("返回预览", "Back to preview")) end
        if display(m) then return end
    end
    pageName=nil
    showText(pc,{tr("合成搜索\n", "Synthesis Search\n") .. s .. tr("\nF8 收起", "\nF8  Close")},nil,true)
end
local function showPreview()
    if not pending then return end
    local p=pending
    p.autoBackup=autoBackup
    p.scopeError=nil
    if p.search.goal and p.reportRows~=p.rows then
        p.report=goals.report(p.search,p.rows)
        p.reportRows=p.rows
    end
    local report=p.report
    if view.panel then
        local model=ui.preview(p,Key.TAB and "Tab",moleDlc)
        if not p.search.lineagePreview then tracker.remember(p,model,moleDlc) end
        p.hasRouteReserves=(model.routeReserveCount or 0)>0
        if display(model) then return end
    end
    local content=pages.make(p.search,p.rows,p.actionable,p.scope,report)
    for i,line in ipairs(content) do
        content[i]=line..(report and tr("\nF2 查看培养步骤", "\nF2  Breeding steps") or tr("\nF2 查看已锁亲本", "\nF2  Locked parents"))..
            (lastRecovery and lastRecovery.enabled and tr("\nF5 查看上次合成进度", "\nF5  Last batch progress") or "")..
            (p.resume and tr("\n续做范围：上次确认的剩余配对", "\nResume includes only the pairs remaining from the last confirmation.") or "")
    end
    pageName=nil
    showText(pc,content,scopes.page(p.scope))
end
local function drawLocks()
    local lines={tr("已预留的目标", "Targets with reserved materials")}
    local ids=lockMenu.targets
    if view.panel then
        local m=ui.materials(lockMenu.raw,db,lockMenu.locks,settings and settings.wantedEnabled and settings.wantedSpecies or {})
        if display(m) then return end
    end
    local first=((lockMenu.cursor-1)//8)*8+1
    for i=first,math.min(#ids,first+7) do
        local skill=db and db.skills[ids[i]]
        lines[#lines+1]=(i==lockMenu.cursor and "> " or "　 ")..(skill and skill.name or ids[i])
    end
    if #ids==0 then lines[#lines+1]=tr("暂无预留。可在目标的两代路线中预留现有材料。", "No materials reserved. Open a target's two-generation route to reserve current material holders.") end
    lines[#lines+1]=tr("PgUp / PgDn 选择　 Insert 解除这个目标的预留　 F8 返回", "PgUp / PgDn  Select   Insert  Release this target's reserves   F8  Back")
    showText(pc,{table.concat(lines,"\n")})
end
local function inventory()
    if fieldPlan then return fieldPlan.raw end
    return roster.snapshot()
end
local function openMaterials()
    local ok,err=loadRules()
    if not ok then return problem(err) end
    local raw,why=inventory()
    if not raw then return problem(why) end
    local locks,issue=reserve:inspect(raw)
    if not locks then return problem(issue) end
    lockMenu={targets=locks.targets or {},cursor=1,raw=raw,locks=locks}
    return drawLocks()
end
local function showGoalRoute()
    if not valid(pc) then return end
    if not pending or pending.scopeError or not pending.search.goal then return openMaterials() end
    routeOpen=not routeOpen
    if not routeOpen then return showPreview() end
    local report=pending.report or goals.report(pending.search,pending.rows)
    pending.report=report
    local locks,why=reserve:inspect(pending.raw,report.target)
    if not locks then return problem(why) end
    if display(ui.steps(report,locks.saved)) then return end
    local content,lines={},{}
    for _,line in ipairs(report.lines or {}) do
        lines[#lines+1]=line
        if #lines==8 then content[#content+1]=table.concat(lines,"\n"); lines={} end
    end
    if #lines>0 or #content==0 then content[#content+1]=table.concat(lines,"\n") end
    for i,line in ipairs(content) do
        content[i]=(tr("目标路线　%d / %d\n%s\nInsert 预留这些材料或更新名单　End 解除本目标预留\nF7 翻页　 F2 或 F8 返回预览", "Target route  %d / %d\n%s\nInsert  Reserve or update these materials   End  Release target reserves\nF7  Next page   F2 / F8  Back to preview")):format(i,#content,line)
    end
    showText(pc,content)
end
problem=function(err)
    searchCache={}
    log("search stopped: " .. tostring(err))
    finishWithNotice(tostring(err) .. (sample and #sample>0 and tr("\n已读到的亲本\n", "\nParents found\n") .. table.concat(sample,"\n") or ""))
end
dismiss=function()
    if run then releaseClock("cancel") end
    if discardPrompt then return dispatch("recovery") end
    if pageName=="settings" then return dispatch("back") end
    if pageName=="builds" then return dispatch("buildBack") end
    if pageName=="trainingItems" then return dispatch("itemBack") end
    if pageName=="wanted" or pageName=="routeReserves" or pageName=="completed" or pageName=="monsterSettings" then return dispatch("back") end
    if pageName=="status" and not run and not pending then return close(false,true) end
    if pending and pending.textReview then
        pending.textReview=nil
        return showPreview()
    end
    if editingTree and pageName=="quota-"..editingTree and dispatch then return dispatch("quotas") end
    -- Saving a reserve invalidates the old preview. Follow the same path
    -- as the preview tab, without entering confirmation or reusing old rows.
    if not run and not recovery and (pageName=="quotas" or pageName=="goals" or pageName=="locks") then
        return dispatch("back")
    end
    if choosing or recovery or routeOpen or lockMenu or editingTree then
        choosing,recovery,routeOpen,lockMenu,discardPrompt=nil,nil,nil,nil,nil
        editingTree,textPriorities=nil,nil
        if pending then return showPreview() end
    end
    if run and run.job.state=="waiting" then
        run.stopAfter=true
        birthPace.reset()
        message(tr("这对已经提交，正在核对出生结果。后续配对已取消。", "This pair has been submitted. Verifying the offspring. The remaining pairs have been cancelled."))
        return
    end
    if run and run.spendIndex==run.job.index then
        return finishWithNotice(tr("后续合成已取消。这一对已投入的技能点会留在亲本身上。", "The remaining pairs have been cancelled. Points already assigned to these parents will stay with them."),"cancelled")
    end
    local historyError=finishBackup("cancelled")
    if historyError then return finishWithNotice(historyError,"cancelled") end
    close()
end
loadRules=function()
    if not db then
        db=catalog.load()
        log(("species=%d skills=%d caps=%d localNames=%d/%d"):format(db.counts.kinds,db.counts.skills,db.counts.skillPoints,
            db.counts.kindNames or 0,db.counts.skillNames or 0))
        if db.unmatchedSkills and #db.unmatchedSkills>0 then
            log("unmatched skill names: "..table.concat(db.unmatchedSkills,", ",1,math.min(8,#db.unmatchedSkills)))
        end
    end
    if not skillIndex then
        local err
        skillIndex,err=upgradePlan.new(db)
        if not skillIndex then return nil,err or tr("无法读取技能进化路线", "Could not read the talent evolution routes.") end
    end
    return true
end
-- The scan and the menus use the same exclusions. Read on tab entry,
-- never during cursor movement, and keep these IDs out of saved settings.
local function heldParents(raw,p,config,history)
    local locks,why=reserve:inspect(raw,config and config.target)
    if not locks then return nil,why end
    if not history then
        history,why=journal:inspect(raw,p)
        if not history then return nil,why end
    end
    local blocked={}
    for id in pairs(locks.held) do blocked[id]=true end
    for id in pairs(history.held or {}) do blocked[id]=true end
    return blocked
end
local function chooseGoal()
    if run or scan or not valid(pc) or not enabled then return end
    if choosing then return dismiss() end
    local ok,err=loadRules()
    if not ok then return problem(err) end
    if settings then policy=prefModule.policy(settings,db,skillIndex,rawRoster and rawRoster.registered) end
    local current=target
    if pending and pending.resume then current=pending.search.config end
    if rawRoster and view.panel and policy then
        local blocked,why=heldParents(rawRoster,policy,current)
        if not blocked then return problem(why) end
        policy.blockedParents=next(blocked) and blocked or nil
    end
    choosing=picker.new(goals.targets(skillIndex,db),current)
    recovery,routeOpen,lockMenu,discardPrompt=nil,nil,nil,nil
    if rawRoster and view.panel and display(goalView.build(choosing,rawRoster,db,skillIndex,current,pending and pending.report,policy and policy.priorities,policy and policy.wantedSpecies,policy)) then return end
    showText(pc,{picker.text(choosing)})
end
local function hubOwnsInput(discover,owner)
    if not room.hubVisible then return false end
    owner=owner or pc
    if not valid(owner) then
        local ok,player=pcall(helpers.GetPlayerController)
        if not ok or not valid(player) then return false end
        owner=player
    end
    return room.hubVisible(owner,discover)
end
-- Establish the local parent page before touching Mod Hub, our widgets or
-- the native selection reader. A world can change while the same PC lives on.
local function parentRoom(forPad,attached)
    local okOwner,owner=pcall(helpers.GetPlayerController)
    if not okOwner or not valid(owner) then return end
    local ok,detected,page,transition=pcall(room.resolveOpen,owner,forPad,true,attached)
    if not ok or (attached and not rawequal(attached,detected)) then return end
    if not detected then
        if not transition and not attached then return nil,nil,nil,owner end
        return
    end
    if not page then
        local observed
        observed,page=pcall(room.observe,detected)
        if not observed then return end
    end
    if not page or page.stage~="parents_and_child" then
        if not attached and page and not transition and view.beginPlanSession and roster.taskSnapshot then
            return nil,nil,nil,owner
        end
        return
    end
    return owner,detected,page
end
local function searchRoom(forPad,owner,detected,page)
    if not detected then owner,detected,page=parentRoom(forPad) end
    if not detected then return end
    local root=detected._monster_mating
    if valid(root) then
        local read,state=pcall(controller.current,root)
        if not read or not state or state.screen~="parents_and_child" or not state.ready then return end
        if (forPad or readySearch) and (state.ready~=true or state.parentA or state.parentB or state.child
            or not room.canAct(detected,page)) then return end
    elseif forPad then
        return
    end
    return owner,detected
end

local function reportScan()
    local phase=scan.phase
    local title
    if phase=="routes" then title=tr("规划怪物路线","Planning monster routes")
    elseif phase=="ingredients" then title=tr("核对补料方案","Checking ingredients")
    elseif phase=="score" then title=tr("评估候选配对","Evaluating pairs")
    elseif phase=="sort" then title=tr("整理候选配对","Sorting candidates")
    elseif phase=="match" then title=tr("匹配亲本","Matching parents")
    elseif phase=="offspring" then title=tr("选择子代","Choosing offspring")
    elseif phase=="compare" then title=tr("比较备选配对","Comparing alternatives")
    elseif phase=="options" then title=tr("比较技能组合","Comparing talents")
    elseif phase=="inherit" then title=tr("核对技能继承","Verifying inheritance")
    elseif phase=="points" then title=tr("核对技能点","Checking skill points")
    elseif phase=="review" then title=tr("生成配对预览","Preparing preview")
    else title=tr("查询配对","Checking pairs") end
    local stage=not phase and 1 or scan.finalizing and 3 or 2
    local done,total=scan.phaseDone or scan.checked,scan.phaseTotal or scan.total
    local now=os.clock()
    local elapsed=math.max(0,math.floor(now-scan.started))
    local m={
        heading=("%d / 3    %s"):format(stage,title),
        clock=("%s  %02d:%02d"):format(tr("已用时间","Elapsed"),elapsed//60,elapsed%60),
        summary=tr("合格亲本 %d 只　已查 %d / %d 种配对", "Eligible parents: %d   Pairs checked: %d / %d"):format(#scan.eligible,scan.checked,scan.total),
        cancel=(padEnabled and "F8 / L3    " or "F8    ")..tr("取消搜索","Cancel search"),
        count=total>0 and ("%d / %d"):format(done,total) or "",
        -- Each meter describes only its named step, never a time estimate.
        fraction=total>0 and math.min(1,done/total) or 0
    }
    if not phase then
        m.summary=tr("牧场和队伍共 %d 只，符合条件 %d 只。\n正在查询 %d 种配对。", "%d monsters in the paddock and party. %d eligible.\nChecking %d possible pairs."):format(#scan.raw.monsters,#scan.eligible,scan.total)
    elseif phase=="routes" then
        m.count=tr("第 %d 轮 · 累计检查 %d 次","Pass %d · %d checks total"):format(scan.routePass or 1,scan.routeChecks or 0)
        m.indeterminate=true
    elseif phase=="ingredients" then
        m.indeterminate=true
    elseif phase=="match" then
        m.count=tr("第 %d 轮，已配 %d 对，最多 %d 对","Pass %d, %d pairs matched, up to %d"):format(scan.matchPass,done,total)
    end
    message(table.concat({m.heading.."    "..m.count,m.summary,m.clock.."    "..m.cancel},"\n"),m)
    lastReport,scan.lastPhase=now,phase
end

local function verifyMatingOptions()
    local ok,flags=pcall(roster.matingOptions)
    if not ok or type(flags)~="string" or not flags:match("^[01][01]$") then
        return nil,tr("无法读取游戏的配种设置，已暂停操作。请检查模组版本，回到选亲页后重试。","Cannot read the game's synthesis settings. Check the mod version and try again on the parent screen.")
    end
    if flags=="11" then return true end
    local lines={tr("请先修改游戏设置，再回到选亲页重试。","Change these game settings, then try again on the parent screen.")}
    if flags:sub(1,1)=="0" then
        lines[#lines+1]=tr("配种后的命名 → 略过","Naming after synthesis → Skip")
    end
    if flags:sub(2,2)=="0" then
        lines[#lines+1]=tr("配种后送至寄放所 → 自动","Send to the paddock after synthesis → Auto")
    end
    return nil,table.concat(lines,"\n")
end

local function sameRoster(before,after)
    if #before.monsters~=#after.monsters or before.saveKey~=after.saveKey or before.pairSession~=after.pairSession then return false end
    for id,v in pairs(before.registered) do if after.registered[id]~=v then return false end end
    for id,v in pairs(after.registered) do if before.registered[id]~=v then return false end end
    local byId={}
    for _,m in ipairs(before.monsters) do byId[m.id]=m end
    for _,m in ipairs(after.monsters) do
        local original=byId[m.id]
        if not original or original.completed~=m.completed or original.pairIdentity~=m.pairIdentity or batch.fingerprint(original)~=batch.fingerprint(m) then return false end
        -- A seed can change the training forecast without changing level,
        -- talents or the individual identity used by the pair index.
        local a,b=original.baseStats,m.baseStats
        if a~=b then
            if not a or not b then return false end
            for i=1,6 do if a[i]~=b[i] then return false end end
        end
        byId[m.id]=nil
    end
    return not next(byId)
end

function completed.train(raw,id)
    local train=require("training_items")
    local reader=fieldPlan and roster.taskSnapshot or roster.snapshot
    local ok,live,changed=pcall(train.train,raw,completed.store,db,settings,log,id,reader)
    if not ok or not live then
        log("training stopped: "..tostring(ok and changed or live))
        pending,resumeSearch,searchCache=nil,false,{}
        tracker.invalidate()
        return nil,require("training_text").words().check
    end
    if changed then
        pending,searchCache=nil,{}
        tracker.invalidate()
    end
    return live
end

local function search(resuming,owner,detected,fromPad,onePair,buildOnly)
    if not enabled or run or scan then return end
    if fieldPlan then return shortcuts.replan(true,true) end
    if not owner then owner,detected=searchRoom() end
    if not detected then return end
    close(true)
    pc,scene=owner,detected
    local compatible,warning=verifyMatingOptions()
    if not compatible then return problem(warning) end
    resumeSearch=resuming==true
    local started = os.clock()
    local snapshot,err = roster.snapshot()
    if not snapshot then return problem(err) end
    rawRoster=snapshot
    settings,err=prefs:read()
    if not settings then return problem(err) end
    if not db and not target and not resuming then
        -- The first screen can be opened with an empty ranch. No recipe or
        -- localization tables are needed to rule out an undersized parent pool.
        local base,why=pairSearch.prepare(snapshot,settings)
        if not base then return problem(why) end
        if #base.eligible<2 and not next(parentPolicy.activeBuilds(settings)) and (#snapshot.monsters==0 or not settings.wantedEnabled)
            and not next(completed.store and completed.store.records or {}) then
            return message((tr("已筛选 %d 只，符合条件 %d 只。至少需要两只达到 %d 级的亲本。\n强化上限 +%d　%s", "Screened %d monsters. %d eligible. At least two parents at level %d or higher are required.\nMaximum plus value +%d. %s.")):format(
                #snapshot.monsters,#base.eligible,settings.minLevel or 10,parentPolicy.effectiveMax(settings),settings.onlyTwoSkills and tr("仅两条技能树", "Exactly two talents") or tr("允许一至三条技能树", "One to three talents")))
        end
    end
    local rules,reason=loadRules()
    if not rules then return problem(reason) end
    policy=prefModule.policy(settings,db,skillIndex,snapshot.registered)
    if not completed.refresh(snapshot,policy) then return end
    if not resuming and not onePair and settings.monsterConsent then
        snapshot,err=completed.train(snapshot)
        if not snapshot then return problem(err) end
        rawRoster=snapshot
    end
    if #policy.wantedSpecies==0 then
        if not next(policy.builds or {}) then tracker.reset() end
        require("species_routes").forgetRoutes(db)
    end
    lastRecovery,err=journal:inspect(snapshot,policy)
    if not lastRecovery then return problem((err or tr("无法读取上次合成记录", "Could not read the last synthesis record."))..tr("\nF5 查看记录处理选项", "\nF5  Review recovery options")) end
    local config=target
    local pair
    if onePair then
        if not resuming and settings.generation==onePair.generation and sameRoster(onePair.raw,snapshot) then
            pair=pairSearch.lineagePair(snapshot,db,settings,onePair.route,onePair.id)
        end
        if not pair then return message(tr("牧场已变化，请按 F6 重新搜索。","The roster changed. Press F6 to search again.")) end
        config=nil
    end
    if resuming then
        if not lastRecovery.enabled or #lastRecovery.pairs==0 then return message(lastRecovery.text or tr("上次没有可以续做的配对", "There are no unfinished pairs to resume.")) end
        config=lastRecovery.target and lastRecovery.target~="" and {target=lastRecovery.target,copies=lastRecovery.copies} or nil
    end
    local blocked,lockError=heldParents(snapshot,policy,config,lastRecovery)
    if not blocked then return problem(lockError) end
    -- Bind unfinished builds only after applying explicit and recovery
    -- holds. The preview retains the original independent lock checks.
    policy.blockedParents=next(blocked) and blocked or nil
    local filtered
    filtered,err = pairSearch.prepare(snapshot,policy,resuming and lastRecovery.remainingOriginalStock or nil,pair)
    if not filtered then return problem(err) end
    filtered.blocked=blocked
    if next(blocked) then
        local remaining={}
        for _,m in ipairs(filtered.eligible) do
            if not filtered.blocked[m.id] then remaining[#remaining+1]=m end
        end
        filtered.eligible=remaining
    end
    local eligible = #filtered.eligible
    local filterCounts=parentPolicy.explain(snapshot.monsters,filtered.policy,filtered.blocked)
    log(("parent breakdown atLevel=%d minLevel=%d below=%d team=%d favorites=%d +100=%d aboveCap=%d trees=%d locked=%d other=%d eligible=%d"):format(
        filterCounts.atLevel,filterCounts.minLevel,filterCounts.level,filterCounts.team,filterCounts.favorite,
        filterCounts.maxed,filterCounts.maxPlus,filterCounts.trees,filterCounts.locked,filterCounts.other,filterCounts.eligible))
    local total = #snapshot.monsters
    local filterSeconds = os.clock()-started
    sample = {}
    local function displayName(map,id) return map[id] and map[id].name or id end
    for i=1,math.min(3,eligible) do
        local m=filtered.eligible[i]
        local names={}
        for j,sk in ipairs(m.skills) do names[j]=displayName(db.skills,sk.id) end
        sample[i]=(tr("%s　%d级　个体编号 %s　%s", "%s  Lv. %d  ID %s  %s")):format(
            locale.monsterName(m,displayName(db.species,m.kind)),
            m.level,m.id,table.concat(names," / "))
    end
    local counts={0,0,0}
    for _,m in ipairs(filtered.eligible) do counts[#m.skills]=counts[#m.skills]+1 end
    log(("roster=%d eligible=%d one/two/three=%s onlyTwoSkills=%s maxPlus=%d maxGap=%s team=%s favorites=%s protectMaxPlus=%s filterSeconds=%.3f"):format(
        total,eligible,table.concat(counts,"/"),tostring(policy.onlyTwoSkills),policy.maxPlus,tostring(policy.maxPointGap),
        tostring(policy.protectTeam),tostring(policy.protectFavorite),tostring(policy.protectMaxPlus),filterSeconds))
    if eligible < 2 and not config and not next(policy.builds or {}) and (total==0 or #policy.wantedSpecies==0) then
        return message((tr("已筛选 %d 只，符合条件 %d 只。\n最低 %d 级，强化上限 +%d，%s。\n已排除受保护和预留的亲本。", "Screened %d monsters. %d eligible.\nMinimum level %d, maximum plus value +%d. %s.\nProtected and reserved parents are excluded.")):format(
            total,eligible,policy.minLevel,parentPolicy.effectiveMax(policy),policy.onlyTwoSkills and tr("仅两条技能树", "Exactly two talents") or tr("允许一至三条技能树", "One to three talents")))
    end
    log(shortcuts.search.." world=" .. tostring(pc:GetWorld():GetFullName()) .. " room=" ..
        tostring(room.describe(scene)))
    scan,err = pairSearch.begin(snapshot,db,skillIndex,roster.children,roster.skills,roster.childrenBatch,filtered,config)
    if not scan then return problem(err) end
    if pair then
        local restricted,why=pairSearch.restrict(scan,{pair})
        if not restricted then return problem(why) end
        scan.lineagePreview=pair
    elseif resuming then
        local restricted,why=pairSearch.restrict(scan,lastRecovery.pairs)
        if not restricted then return problem(why) end
        -- These pairs already spent their approved budget. Plan only from
        -- the real gained tree points, with no further spending available.
        for _,pair in ipairs(lastRecovery.pairs) do
            if pair.spent then
                for _,id in ipairs({pair.a,pair.b}) do
                    local m=filtered.byId[id]
                    if m then filtered.byId[id]=setmetatable({unspent=0},{__index=m}) end
                end
            end
        end
    end
    scan.resume,scan.config=resuming==true,config
    scan.buildOnly=buildOnly
    if scan.goal and #scan.eligible<filterCounts.eligible then
        filterCounts.target=filterCounts.eligible-#scan.eligible
        filterCounts.eligible=#scan.eligible
    end
    scan.filterCounts=filterCounts
    scan.fromPad=fromPad==true
    scan.moleDlc=moleDlc
    scan.prefsGeneration=settings.generation
    scan.priorities=priorities.normalize(settings.priorities)
    scan.policy,scan.originalStock=filtered.policy,filtered.stock
    scan.roomKey=scene and room.identity(scene) or nil
    scan.started=started
    -- A fresh scan may have been launched from a modal settings/preview
    -- page. Return its input lease now, including any deferred release.
    if view.resetPad then view.resetPad() end
    view.close()
    scan.preparePreview=scopes.new
    if not pair and pairSearch.reuse then
        local planningRoom,continuity=room.identity(scene,true,snapshot.nativeRoster and snapshot.pairSession)
        if pairSearch.reuse(scan,searchCache,planningRoom,continuity) then
            log("reused completed search with identical planning inputs")
            return
        end
    end
    reportScan()
end
local function atParentSelection()
    if not scene then return false end
    local page=room.observe(scene)
    return page.stage=="parents_and_child" and room.canAct(scene,page)
end
-- Do not let a cached room object outlive the visible synthesis menu.
-- A page switch may hide all widgets for a few frames. Suspend native
-- previews during that gap, then discard the search if the room is gone.
local function searchVisible(work)
    if not valid(pc) or not scene or not work.roomKey or room.identity(scene)~=work.roomKey then
        close()
        return false
    end
    local visible
    if room.searchVisible then
        visible=room.searchVisible(scene)
    else
        local stage=room.observe(scene).stage
        visible=stage~="outside" and stage~="no_screen" and stage~="unconfirmed" and stage~="resident_info"
    end
    if not visible then
        local now=os.clock()
        work.hiddenAt=work.hiddenAt or now
        if visible==nil or now-work.hiddenAt>=0.75 then close() end
        return false
    end
    work.hiddenAt=nil
    return true
end

local function verifyPreviewInputs(p,detected)
    if not p.room or p.room~=room.identity(detected) then return close() end
    local compatible,warning=verifyMatingOptions()
    if not compatible then return problem(warning) end
    local current,why=prefs:read()
    if not current then return problem(why) end
    if current.generation~=p.search.prefsGeneration then
        return problem(tr("亲本设置或技能预留已修改，请重新搜索", "Parent settings or talent reserves changed. Search again."))
    end
    local live,err=roster.snapshot()
    if not live then return problem(err) end
    if not sameRoster(p.raw,live) then
        return finishWithNotice(tr("牧场已变化，请按 F6 重新搜索。","The roster changed. Press F6 to search again."))
    end
    return true
end

local function openResults(owner,detected,fromPad)
    local p=readySearch
    if not p or not detected or not verifyPreviewInputs(p,detected) then return end
    pc,scene=owner,detected
    p.actionable=p.search.rankUpKnown and atParentSelection()
    pending,readySearch=p,nil
    if view.beginParentSession then view.beginParentSession(detected._monster_mating) end
    if fromPad then view.startPad() end
    showPreview()
end
-- The native parent page is the only page on which our input lease is
-- supported. Leave the result pending during a native dialog, an existing
-- selection or Mod Hub, then revalidate the same room and roster on return.
local function tryAutoPreview()
    local p=readySearch
    if not enabled or not p or hubCovered then return end
    if (p.waitTicks or 0)>0 then p.waitTicks=p.waitTicks-1; return end
    p.waitTicks=7
    if view.canAutoOpen and not view.canAutoOpen(pc) then return end
    local owner,detected=searchRoom(true)
    if not detected or hubOwnsInput(true) then return end
    padInput:reset()
    openResults(owner,detected,padEnabled and p.search.fromPad)
end
local function updateReady()
    tryAutoPreview()
    -- A deferred preview can outlive a shortcut or controller change in
    -- Mod Hub. Refresh only the passive strip and leave the plan untouched.
    local p=readySearch
    if not p or (p.hintKey==shortcuts.search and p.hintPad==padEnabled) then return end
    p.hintKey,p.hintPad=shortcuts.search,padEnabled
    local hint=tr("配对完成，返回空白选亲页查看预览","Search complete. Return to empty parent slots to view pairs.")
    background(hint.."\n"..p.hintKey..(padEnabled and " / L3 (1s)    " or "    ")..tr("查看配对","View pairs"))
end
local function step()
    if not searchVisible(scan or readySearch.search) then return end
    if not scan then return updateReady() end
    local large=scan.eligible and #(scan.queryParents or scan.eligible)>240
    local tickStart=os.clock()
    local budget=large and pairSearch.queryBudget(scan,tickStart)
        or pairSearch.frameBudget and pairSearch.frameBudget(scan,tickStart) or 0.003
    local done,result = pairSearch.step(scan,large and 512 or 256,budget)
    scan.scanWork=(scan.scanWork or 0)+os.clock()-tickStart
    scan.scanTicks=(scan.scanTicks or 0)+1
    if done == nil then return problem(result) end
    if done then
        log(("pairs checked=%d planned=%d recipeQueryCalls=%d seconds=%.3f reuse=%s cachedPairs=%d nativePairs=%d matchingHits=%d"):format(
            scan.checked,#result,scan.queryCalls,os.clock()-scan.started,
            scan.reused and "preview" or scan.routeReused and "route" or "none",
            scan.pairCacheHits or 0,scan.nativePairReads or 0,scan.matchCacheHits or 0))
        log(("search detail index=%s ticks=%d work=%.3f query=%.3f plan=%.3f"):format(
            scan.reuseReason or "bypass",scan.scanTicks,scan.scanWork,scan.queryWork or 0,
            math.max(0,scan.scanWork-(scan.queryWork or 0))))
        if scan.exchange then
            local x=scan.exchange
            log(("safe rematch before=%d after=%d paths=%d reviews=%d"):format(x.before,#result,x.paths,x.reviews))
        end
        if scan.discovery then
            local d=scan.discovery
            log(("Monsterpedia candidates=%d planned=%d recovered=%d reviews=%d"):format(
                d.offered,d.planned,d.added,d.reviews))
        end
        if scan.refill then
            log(("unused parent recheck added=%d reviews=%d"):format(scan.refill.added,scan.refill.reviews))
        end
        if scan.nativeOffers then
            log(("large paddock offers=%d scored=%d querySeconds=%.3f"):format(
                scan.nativeOffers,#scan.input.pairs,scan.queryWork or 0))
        end
        if scan.wantedRoute then
            log(("route search visits=%d limited=%s"):format(scan.wantedRoute.visits or 0,tostring(scan.wantedRoute.limited or false)))
            for _,id in ipairs(scan.wanted or {}) do
                local goal=scan.wantedRoute.goals[id]
                if goal then
                    local held=0
                    for _ in pairs(goal.held) do held=held+1 end
                    log(("monster route goal=%s ready=%d remaining=%d missing=%d rejected=%s attempts=%d held=%d mode=%s"):format(
                        id,goal.ready,goal.remaining,goal.missing,tostring(goal.rejected),scan.wantedRoute.attempts or 1,
                        held,goal.treeLocked and "tree" or goal.singleReserve and "single" or "recipe"))
                    if goal.manual then
                        local reasons,step={},goal.blockedStep or {}
                        for reason in pairs(goal.blockers or {}) do reasons[#reasons+1]=reason end
                        table.sort(reasons)
                        log(("route waiting goal=%s reasons=%s parents=%s+%s requiredSlots=%s"):format(
                            id,table.concat(reasons,","),step.a or "-",step.b or "-",step.requiredSlots or "-"))
                    end
                end
            end
        end
        local stats=scan.filterCounts and scan.filterCounts.pairStats
        if stats then
            log(("pair breakdown gap=%d reserves=%d other=%d offers=%d planned=%d withheld=%d"):format(
                stats.gap,stats.reserve,stats.checked-stats.gap-stats.reserve-stats.offers,
                stats.offers,stats.planned,scan.withheld or 0))
            local u=stats.unmatched
            if u then
                log(("unused parents total=%d routes=%d gap=%d noOffer=%d busy=%d loss=%d batch=%d"):format(
                    u.total,u.route,u.gap,u.none,u.busy,u.loss,u.batch))
            end
        end
        if scan.lineagePreview and not pairSearch.matchesLineage(scan.lineagePreview,result) then
            scan=nil
            return message(tr("材料已有，但目前的亲本组合不满足配对或预留条件。","You have the materials, but no current pair meets the pairing and reserve requirements."))
        end
        local scope,err=scan.preparedScope
        scan.preparedScope=nil
        if not scope then scope,err=scopes.new(scan,result) end
        if not scope then return problem(err or tr("无法核对整批预览", "Could not verify the batch preview.")) end
        -- Apply the explicit build-only selection after cache lookup. The
        -- regular F6 plan remains complete and independently selectable.
        if scan.buildOnly then
            local ok,why=scopes.change(scope,"builds")
            if not ok then return problem(why) end
        end
        readySearch={raw=scan.raw,rows=scope.rows,room=scan.roomKey,search=scan,scope=scope,resume=scan.resume}
        -- Discard the gesture that was in progress when the search finished.
        padInput:reset()
        local combinations=0
        for _,row in ipairs(scope.rows) do combinations=combinations+#(row.combinations or {}) end
        log(("results ready mode=%s target=%s copies=%s selected=%d doubleMaterialTrees=%d"):format(scan.resume and "resume" or
            (scan.config and "target" or "cleanup"),scan.config and scan.config.target or "-",scan.config and scan.config.copies or "-",#scope.rows,combinations))
        scan=nil
        updateReady()
    elseif scan.phase~=scan.lastPhase or os.clock()-lastReport>=0.15 then
        reportScan()
    end
end
local function readyRoom()
    if not enabled or run or not pending or not pending.actionable or choosing or recovery or routeOpen or lockMenu or
        (pageName and pageName~="preview") then return end
    if pending.scopeError then showPreview(); return end
    if #pending.rows==0 then return end
    if hubCovered or hubOwnsInput(true) then return end
    if view.canConfirm and not view.canConfirm(pc) then close(); return end
    if not atParentSelection() then problem(tr("已离开选亲页，请按 F6 重新搜索", "You left parent selection. Press F6 there to search again.")); return end
    local roomKey=room.identity(scene)
    if roomKey~=pending.room then
        problem(tr("请在普通选亲页面重新搜索", "Search again on the standard parent selection screen.")); return
    end
    local root=scene._monster_mating
    if not valid(root) then problem(tr("无法定位本次普通配种界面", "Could not locate the current synthesis screen.")); return end
    local state,why=controller.current(root)
    if not state or state.screen~="parents_and_child" or state.ready~=true then
        problem(why or tr("普通配种名单尚未就绪，请重新搜索", "The parent list is not ready. Search again.")); return
    end
    if state.parentA or state.parentB or state.child then
        message(tr("请先取消原来选中的亲本。关闭助手后，在游戏名单中取消选择，再按 F6 搜索。", "Parents are already selected. Close Synthesis Assist, clear the selection in the game, then press F6 to search.")); return
    end
    return roomKey
end
local function requestBatchReview()
    if not readyRoom() then return end
    if pageName=="preview" and view.reviewBatch and view.reviewBatch() then return end
    local review,why=ui.batchConfirmation(pending.search,pending.rows,autoBackup)
    if not review then return problem(why) end
    if not showText(pc,pages.batchReview(review),nil,false,true) then
        return problem(tr("无法核对整批预览", "Could not verify the batch preview."))
    end
    pageName=nil
    pending.textReview=review
end
local function beginBatch(reviewRows)
    if not pending or reviewRows~=pending.rows then return end
    local roomKey=readyRoom()
    if not roomKey then return end
    -- Never execute under different backup terms than the ones reviewed.
    if pending.autoBackup~=autoBackup then
        pending.textReview=nil
        return showPreview()
    end
    local compatible,warning=verifyMatingOptions()
    if not compatible then return problem(warning) end
    local rows=pending.rows
    local current,whySettings=prefs:read()
    if not current then return problem(whySettings) end
    if current.generation~=pending.search.prefsGeneration then return problem(tr("亲本设置或技能预留已修改，请重新搜索", "Parent settings or talent reserves changed. Search again.")) end
    if pending.search.lineagePreview and not pairSearch.matchesLineage(pending.search.lineagePreview,rows) then
        return problem(tr("牧场已变化，请按 F6 重新搜索。","The roster changed. Press F6 to search again."))
    end
    local job,err=batch.prepare(rows,pending.raw,roomKey,pending.search.policy,pending.search.originalStock)
    if not job then return problem(err) end
    local raw
    raw,err=roster.snapshot()
    if not raw then return problem(err) end
    local config=pending.search.config
    local backup=assert(require("batch_backup").journal(journal,db))
    run,err=driver.start(job,raw,roomKey,os.clock(),backup,{
        autoBackup=autoBackup,resuming=pending.resume,mode=config and "target" or "cleanup",
        target=config and config.target,copies=config and config.copies,
    })
    if not run then return problem(err) end
    if shortcuts.interrupted then shortcuts.interrupted=nil; shortcuts.status() end
    require("scan_reuse").clear(searchCache)
    run.backup=backup
    run.fromPad=pending.search.fromPad
    -- The last native "Continue synthesis?" choice controls whether the
    -- empty parent screen will exist at all. The workshop needs that page.
    run.returnToWorkshop=type(view.panel)=="function" and type(view.canAutoOpen)=="function"
    run.fastBatch=fastBatch
    run.wantClock=fastBatch and batchFiveX
    run.verifyOptions=verifyMatingOptions
    run.startSnapshot=raw
    if next(current.builds or {}) then
        run.trackPedigree=true
    elseif current.wantedEnabled then
        -- Keep ancestry for future goals until this save has every breedable entry.
        local graph=require("species_route_graph")
        for id in pairs(db.species) do
            if not raw.registered[id] and graph.canPlan(db,id) then
                run.trackPedigree=true
                break
            end
        end
    end
    run.wantedGoals={}
    for _,id in ipairs(pending.search.policy.wantedSpecies or {}) do
        if not raw.registered[id] then run.wantedGoals[id]=true end
    end
    pending,shownStatus=nil,nil
    run.world=pc:GetWorld():GetAddress()
    log(("confirmed %d pairs"):format(#rows))
    log("batch pace="..(run.wantClock and "request-5x" or run.fastBatch and "fast" or "normal"))
    message((tr("已确认 %d 对　F8 停止后续配对", "Confirmed %d pairs. F8  Stop remaining pairs")):format(#rows))
    -- History and any requested backup are ready before native execution.
    run.activity=os.clock()
    run.batchStarted=run.activity
end
local function stoppedNotice(why)
    local report=tr("已合成 %d / %d 对，后续已停止\n%s", "Completed %d / %d pairs. Remaining pairs stopped.\n%s")
    finishWithNotice(report:format(run.job.index-1,#run.job.rows,tostring(why)),run.stoppedAfterBirth and "cancelled" or "stopped")
end
local function execution()
    if not valid(pc) or pc:GetWorld():GetAddress()~=run.world then return problem(tr("已离开这次合成所在的区域", "You left the area where synthesis started.")) end
    -- The normal one-frame handoff can stall before the driver's own timeout
    -- starts running. Keep the view's restore retries alive, but retire the
    -- confirmation so late input recovery cannot start a forgotten batch.
    local now=os.clock()
    if run.inputDeadline and now>=run.inputDeadline then
        local why=tr("上一页的输入仍在恢复", "Still restoring input from the previous screen.")
        log("batch stopped: input restoration timed out")
        batch.cancel(run.job,why)
        return stoppedNotice(why)
    end
    if view.inputRestored and not view.inputRestored() then
        if batchClock.active() then releaseClock("input") end
        run.inputDeadline=run.inputDeadline or now+5
        return
    end
    run.inputDeadline=nil
    -- Confirm can unload LevelMonsterMating before the next tick. Birth
    -- verification uses only the receipt and roster, never the old menu.
    local root,roomId
    local stage="outside"
    if run.job.state~="waiting" then
        -- Avoid extra global lookups early in the transition. Probe more
        -- closely around menu return, then back off if the room is slow.
        local attempts=run.lookupCount or 0
        local retry=run.fastBatch and (attempts>=2 or batchClock.active()) and attempts<8 and 0.12 or 0.5
        if run.afterBirth and not scene and (not run.lastLookup or now-run.lastLookup>=retry) then
            run.lookupCount=attempts+1
            run.lastLookup=now
            scene=room.resolve(pc,true,true)
        end
        if scene then
            stage=room.observe(scene,true).stage
            if stage~="outside" and (not run.afterBirth or stage=="parents_and_child") then
                root=scene._monster_mating
                if valid(root) then roomId=room.identity(scene) else root=nil end
            end
            if run.afterBirth and not roomId then
                scene=nil
                room.reset()
            end
        end
        if not root and not run.afterBirth then return problem(tr("配种页面已关闭", "The synthesis screen has closed.")) end
    end
    -- Only a verified, handed-off first menu can take the local clock.
    -- Never re-arm after a stop, a manual prompt or a change of owner.
    if run.wantClock and not run.clockTried and root and roomId==run.job.room and stage=="parents_and_child" then
        run.clockTried=true
        local changed,reason=batchClock.begin(pc,run.world)
        log("batch clock="..(changed and "5x" or "unchanged "..tostring(reason)))
        if changed then run.clockIndex,run.clockSince=run.job.index,now end
    end
    local before=run.job.index
    local status,why=driver.tick(run,controller,root,roomId,stage,now)
    if status=="need_player" or status=="stopped" or status=="done" then releaseClock(status) end
    if batchClock.active() and run.clockIndex~=run.job.index then
        run.clockIndex,run.clockSince=run.job.index,now
    end
    if run.fastBatch then
        if status=="submitted" then
            run.birthPeriod=batchClock.active() and 2 or 4
        elseif status=="cinematic_skipped" and not run.stopAfter then
            run.birthPeriod=batchClock.active() and 3 or 6
            if not run.wantClock then
                local changed=birthPace.begin(pc,run.world,now)
                log("batch fade="..(changed and "3x" or "normal"))
            end
        elseif status=="choice_sent" or (type(status)=="string" and status:sub(1,6)=="named_") then
            run.birthPeriod=batchClock.active() and 2 or 3
            birthPace.reset()
        elseif run.job.state~="waiting" or status=="need_player" then
            birthPace.reset()
        end
    end
    if status=="submitted" then
        scene,run.lastLookup,run.lookupCount=nil,nil,nil
        room.reset()
    end
    local count=#run.job.rows
    local finished=run.job.index-1
    if run.job.index>before then
        local row=run.job.rows[before]
        local species=db.species[row.species]
        if run.job.lastBornId then
            if row.reworkToken then
                local ok,saved=require("build_rework").transfer(run.verifiedRoster,run.job,completed.store,prefs,settings,db)
                if not ok then
                    releaseClock("stopped")
                    return stoppedNotice(completed.failure(saved))
                end
                settings=saved
                searchCache={}
                tracker.invalidate()
            end
            local locked,issue=require("build_favorites").newborn(run.verifiedRoster,run.job,db,log,completed.store)
            if not locked then
                releaseClock("stopped")
                return stoppedNotice(completed.failure(issue))
            end
            local live,why=batch.trainNewborn(run.job,run.verifiedRoster,completed.store,completed.train)
            if not live then releaseClock("stopped"); return stoppedNotice(why) end
            run.verifiedRoster=live
            tracker.born()
            if run.trackPedigree then
                local ok,saved,why=pcall(require("species_routes").remember,run.startSnapshot,run.job.lastBornId,row.species,row.a,row.b,nil,run.verifiedRoster)
                if not ok or (not saved and why) then log("pedigree: "..tostring(why or saved)) end
            end
            if run.wantedGoals and run.wantedGoals[row.species] then
                run.wantedGoals[row.species]=nil
                run.wantedBirths=run.wantedBirths or {}
                run.wantedBirths[#run.wantedBirths+1]={key=species and species.catalogId or row.species,
                    name=species and species.name or row.species}
            end
        end
        run.startSnapshot=run.verifiedRoster or run.startSnapshot
        run.verifiedRoster=nil
        local trees={}
        for i,id in ipairs(row.skills) do
            local tree=db.skills[id]
            trees[i]=("%s(%d)"):format(tree and tree.name or id,row.skillPoints[i])
        end
        log(("birth verified %d/%d child=%s skills=%s destination=%s spent=%d unspent=%s"):format(
            before,count,species and species.name or row.species,table.concat(trees," / "),run.job.lastBornDestination or "ranch",row.cost or 0,tostring(run.job.lastBornUnspent)))
        run.totalSpent=(run.totalSpent or 0)+(row.cost or 0)
        run.totalUpgrades=(run.totalUpgrades or 0)+row.upgradeCount
    end
    local key=finished .. "/" .. count .. " " .. status
    if shownStatus ~= key then
        log("batch " .. key .. " " .. tostring(why or ""))
        shownStatus=key
        local title=(tr("已合成 %d / %d 对　F8 停止后续配对", "Completed %d / %d pairs. F8  Stop remaining pairs")):format(finished,count)
        if batchClock.active() then title="5×  ·  "..title end
        if status=="need_player" then title=title .. tr("\n请处理当前游戏提示，随后会继续核对这只子代。", "\nRespond to the current game prompt to continue verifying this offspring.") end
        if status=="wait_final" then title=title .. tr("\n正在等游戏的「配种」按钮就绪…", "\nWaiting for the game's synthesis button.") end
        if status=="cinematic_skipped" then title=title .. tr("\n已跳过本对的合成演出。", "\nSkipped the synthesis animation for this pair.") end
        if status~="done" and status~="stopped" then message(title) end
    end
    if status=="done" then
        if count>0 and run.batchStarted then
            local elapsed=now-run.batchStarted
            log(("batch timing pace=%s pairs=%d seconds=%.2f mean=%.2f"):format(
                run.clockSince and "5x-used" or run.fastBatch and "fast" or "normal",count,elapsed,elapsed/count))
        end
        local summary={count=count,spent=run.totalSpent or 0,upgrades=run.totalUpgrades or 0}
        local report=follow.summary(summary)
        log(report)
        finishWithNotice(report,"done",summary)
    elseif status=="stopped" then
        stoppedNotice(why)
    end
end
-- The fourth parentRoom result is a possible field player, never a
-- permission to open a workshop. Resolve the world again on key release.
function shortcuts.replan(showTasks,changed,initial)
    if not fieldPlan then return end
    local planner=require("field_planner")
    local raw=initial or roster.taskSnapshot()
    if not raw or not raw.pairSession or raw.pairSession~=fieldPlan.raw.pairSession then
        log("field planner: save changed or unavailable")
        return close(false,true)
    end
    local why
    settings,why=prefs:read()
    if not settings then return problem(why) end
    local loaded,err=loadRules()
    if not loaded then return problem(err) end
    policy=prefModule.policy(settings,db,skillIndex,raw.registered)
    if not completed.refresh(raw,policy) then return end
    if raw.itemRoster and gameLanguage.inField and gameLanguage.inField(helpers,pc) then
        raw,why=completed.train(raw)
        if not raw then return problem(why) end
    end
    local keep=fieldPlan.generation==settings.generation and fieldPlan.target==target
        and fieldPlan.dlc==moleDlc and sameRoster(fieldPlan.raw,raw)
    if not keep then fieldPlan.job,fieldPlan.checked=nil,nil end
    fieldPlan.raw,fieldPlan.generation,fieldPlan.target,fieldPlan.dlc=raw,settings.generation,target,moleDlc
    rawRoster=raw
    local goal=target and {target=target.target,copies=target.copies,session=raw.pairSession}
    local refreshed,notice=tracker.command("refresh",scoutOverlay,prefs,reserve,journal,db,moleDlc,log,
        {raw=planner.inventory(raw),setGoal=changed or goal~=nil,goal=goal})
    if fieldPlan.checked and tracker.seedTasks then tracker.seedTasks(fieldPlan.checked) end
    if not (fieldPlan.job or fieldPlan.checked) then
        local ok,whyIndex=pcall(function()
            local rules=prefModule.policy(settings,db,skillIndex,raw.registered)
            local blocked=heldParents(raw,rules,target)
            planner.start(fieldPlan,db,skillIndex,settings,rules,blocked,moleDlc,target,
                room.planningKey(pc,raw.pairSession),searchCache)
        end)
        if not ok then log("field index unavailable: "..tostring(whyIndex)) end
    end
    if showTasks then
        local hud=refreshed and tracker.remaining(raw,moleDlc,true)
        choosing,editingTree,buildState=nil,nil,nil
        local model=planner.status(hud,notice)
        if not display(model) then return close(false,true) end
        if refreshed and fieldPlan.job then fieldPlan.taskModel=model end
    end
end

function shortcuts.openPlan(owner)
    local world=owner:GetWorld()
    if not valid(world) then return end
    local raw=roster.taskSnapshot()
    if not raw or not raw.pairSession or not valid(owner) or owner:GetWorld():GetAddress()~=world:GetAddress() then return end
    fieldPlan={world=world:GetAddress(),raw=raw}
    pc=owner
    view.beginPlanSession()
    local saved=assert(prefs:read())
    shortcuts.replan(not saved.monsterConsent,false,raw)
    if fieldPlan and saved.monsterConsent then dispatch("builds") end
    if fieldPlan and not pageName then close(false,true) end
    if fieldPlan then log("opened plan-only workspace") end
end

function shortcuts.field(owner,action,s,event,origin)
    if pc or scene or scan or run or pending or readySearch or pageName or noticeUntil or hubCovered
        or not valid(owner) or (view.hasModal and view.hasModal())
        or ((s or action=="toggle" or not (view.beginPlanSession and roster.taskSnapshot)) and
            (not gameLanguage.inField or not gameLanguage.inField(helpers,owner)))
        or hubOwnsInput(true,owner) then
        if s then padInput:reset() end
        return
    end
    if s then
        local world=owner:GetWorld()
        if not valid(world) then return padInput:reset() end
        local identity="field:"..owner:GetAddress()..":"..world:GetAddress()
        action=padInput:field(s,identity,event,origin)
        if action~="toggle" then return end
    else
        -- A keyboard gesture must not leave a half-held L3 armed.
        padInput:reset()
    end
    if action=="refresh" and view.beginPlanSession and roster.taskSnapshot then
        local ok,err=pcall(shortcuts.openPlan,owner)
        if not ok then
            log("field planner: "..tostring(err))
            if fieldPlan then close(false,true) end
        end
    elseif action then
        if action=="toggle" then
            if shortcuts.overlayRequest then return end
            scoutOverlay=not scoutOverlay
            shortcuts.overlayRequest={show=scoutOverlay,ticks=90}
            registerHub()
        end
        tracker.command(action,scoutOverlay,prefs,reserve,journal,db,moleDlc,log)
    end
end

-- Re-open the underlying page before handling the user's configured search
-- shortcut. Other keys (notably F9) must never pass through a guide.
function shortcuts.guide(key,back,choice)
    if not view.guideKey then return false end
    if choice==shortcuts.search then
        view.guideKey(key,true)
        return false
    end
    return view.guideKey(key,back)
end

local function bind(key,fn,allowTextReview,backFromModal,choice,fieldPage)
    if not key then return end
    local function dispatchKey(generation,bindingRevision)
        -- The Hub can publish a pause between our frame and this callback.
        -- Consume it on the game thread before even opening a preview.
        if type(hub.online)=="function" then shortcuts.syncHub() end
        if not enabled or generation~=shortcuts.generation then return end
        local handler=fn
        if choice then
            if bindingRevision~=shortcuts.bindingRevision then return end
            if choice==shortcuts.search then handler=shortcuts.find
            elseif choice==shortcuts.history then handler=shortcuts.review
            else return end
        end
        if hubCovered then return end
        -- The Hub and workshop have separate key callbacks. The menu can
        -- still be opening, or have just closed, before we see its widget.
        -- Read only on an actionable press. F8 remains an emergency stop.
        if not run and not scan and (choice or pc or key==Key.F2 or fieldPage and scoutOverlay) then
            local ok,reserved=pcall(locale.isHubKey,key)
            if ok and reserved then return end
        end
        if fieldPlan then
            if not require("field_planner").live(fieldPlan,pc,helpers) then return close(false,true) end
            if hubOwnsInput(true,pc) or shortcuts.guide(key,backFromModal,choice) then return end
            if view.confirming and view.confirming() then
                if backFromModal and view.backFromConfirmation then pcall(view.backFromConfirmation) end
                return
            end
            if backFromModal then return dismiss() end
            if view.typing and view.typing() then return end
            -- Route only controls owned by this page. The normal keyboard
            -- handlers can enter a workshop, edit a journal or start a scan.
            local ok,err=pcall(function()
                if choice==shortcuts.search then
                    if pageName=="settings" and view.flushRules and not view.flushRules(false) then return end
                    if pageName=="goals" and view.acceptTarget and view.acceptTarget() then return end
                    return shortcuts.replan(not (buildState and buildState.draft))
                end
                if choice then return end
                local ins=key==(Key.INS or Key.INSERT)
                if pageName=="settings" then
                    local step=fieldPage and (fieldPage<0 and "up" or "down") or ins and "raise"
                        or key==Key.END and "lower" or key==Key.HOME and "reset"
                    if step and view.editPriorities then view.editPriorities(step) end
                elseif (fieldPage or key==Key.F7) and view.navigate then
                    view.navigate(fieldPage and (fieldPage<0 and "up" or "down") or "page")
                elseif pageName=="goals" and (ins or key==Key.END) and view.adjustGoalCopies then
                    view.adjustGoalCopies(ins and 1 or -1)
                end
            end)
            if not ok then pcall(problem,feedback.report(err,"native")) end
            return
        end
        -- Cancellation must work between native pages, including the birth
        -- animation. Never feed any other key to a hidden workshop.
        if run or scan or (backFromModal and (readySearch or noticeUntil)) then
            if backFromModal then
                if (scan or readySearch) and valid(pc) and scene and room.searchVisible
                    and room.searchVisible(scene) and hubOwnsInput(true,pc) then return end
                local ok,err=pcall(dismiss)
                if not ok then pcall(problem,feedback.report(err,"native")) end
            end
            return
        end
        if readySearch and choice~=shortcuts.search then return end
        if not choice and not pc and key~=Key.F2 then
            if fieldPage and scoutOverlay and not (scene or noticeUntil) then tracker.page(fieldPage) end
            return
        end
        -- Without a preview, F2 belongs only to field movement. Avoid
        -- probing the workshop or its widgets at the title or parent menu.
        if not pc and key==Key.F2 then
            local ok,actor=pcall(helpers.GetPlayerController)
            if not ok or not valid(actor) or not gameLanguage.inField or not gameLanguage.inField(helpers,actor) then return end
        end
        if pc and (not valid(pc) or not scene) then
            if backFromModal then close(false,true) end
            return
        end
        local owner,detected,page,field=parentRoom(false,scene)
        if not detected then
            if field and (key==Key.F2 or choice==shortcuts.search) then
                local ok,err=pcall(shortcuts.field,field,key==Key.F2 and "toggle" or "refresh")
                if not ok then log("field shortcut: "..tostring(err)) end
            end
            if backFromModal and pc then close(false,true) end
            return
        end
        if (not pc and key==Key.F2) or hubOwnsInput(true,owner) then return end
        if discardPrompt and not backFromModal and key~=Key.END then return end
        if shortcuts.guide(key,backFromModal,choice) then return end
        if view.confirming and view.confirming() then
            if backFromModal and view.backFromConfirmation then pcall(view.backFromConfirmation) end
            return
        end
        if view.typing and view.typing() and not backFromModal then return end
        if pending and pending.textReview and not allowTextReview then return end
        local ok,err=pcall(handler,owner,detected,page)
        if not ok then pcall(problem,feedback.report(err,"native")) end
    end
    RegisterKeyBind(key,function()
        if not enabled then return end
        local generation,bindingRevision=shortcuts.generation,shortcuts.bindingRevision
        ExecuteInGameThread(function() dispatchKey(generation,bindingRevision) end)
    end)
end
local function scopeAction(action)
    if not pending or run or scan or recovery or choosing or routeOpen or lockMenu or
        (pageName and pageName~="preview" and pageName~="status") then return end
    local changing=action=="filter" or action=="toggle" or action=="all" or action=="upgrades" or action=="graduates"
    if changing and pending.raw.nativeRoster and pending.raw.pairSession and not pending.resume then
        if not scene or not atParentSelection() then
            return finishWithNotice(tr("已离开选亲页，请按 F6 重新搜索", "You left parent selection. Press F6 there to search again."))
        end
        if not verifyPreviewInputs(pending,scene) then return end
    end
    local ok,err=scopes.change(pending.scope,action)
    if not ok then
        pending.scopeError=true
        return message((err or tr("无法重算所选配对", "Could not recalculate the selected pairs."))..tr("\nF7 返回预览", "\nF7  Back to preview"))
    end
    pending.rows=pending.scope.rows
    if changing then
        log(("selection mode=%s selected=%d"):format(pending.scope.mode,#pending.rows))
    end
    showPreview()
end
local saveRules
local function editPriorities(action)
    if pageName~="settings" then return end
    if view.editPriorities and view.editPriorities(action) then return end
    if not textPriorities then return end
    if action=="save" then return dispatch("applySettings") end
    priorityView.adjust(textPriorities,action)
    if table.concat(textPriorities.priorityOrder,",")~=table.concat(priorities.normalize(settings.priorities),",") then
        local draft={}
        for k,v in pairs(settings) do draft[k]=v end
        draft.priorities=priorities.normalize(textPriorities.priorityOrder)
        local saved,err=saveRules(draft)
        if not saved then return problem(err) end
    end
    local options=priorityView.options()
    local fixed=require("reserve_controls")
    local lines={fixed.words()[2]}
    for i,a in ipairs(fixed.switches(settings)) do lines[#lines+1]=fixed.caption(i,a) end
    lines[#lines+1]=fixed.words()[6]
    for i,id in ipairs(textPriorities.priorityOrder) do
        lines[#lines+1]=(i==textPriorities.priorityCursor and "> " or "  ")..i..". "..options[id].label
    end
    lines[#lines+1]=options[textPriorities.priorityOrder[textPriorities.priorityCursor]].help
    lines[#lines+1]=priorityView.keys()
    showText(pc,{table.concat(lines,"\n")},nil,true)
end
local function nav(action,explicitRow)
    if not explicitRow and view.reviewRelease and
        ((pageName=="locks" and action=="toggle") or (pageName=="route" and action=="filter")) then
        return view.reviewRelease()
    end
    if pageName=="settings" then
        return editPriorities(({toggle="raise",filter="lower",up="up",down="down"})[action])
    end
    if (action=="up" or action=="down" or action=="page") and view.navigate and view.navigate(action) then return end
    -- Mouse paging/filtering can highlight a new row without a click. Resolve
    -- Insert against the row on screen before touching a pair or a reserve.
    if action=="toggle" and view.selectedId and (pageName=="preview" or pageName=="locks") then
        local id=explicitRow or view.selectedId()
        if not id or not dispatch("select",id) then return end
    end
    if recovery then
        if action=="filter" and lastRecovery.enabled then
            if not discardPrompt then
                local prompt=tr("放弃这份续做名单后，未完成的配对需要重新搜索。\n再次按 End 确认放弃，F8 返回。", "Discarding this list means you must search again for unfinished pairs.\nPress End again to discard, or F8 to go back.")
                if not showText(pc,{prompt},nil,false,true) then return close(false,true) end
                pageName=nil
                discardPrompt=true
                return
            end
            if view.canConfirm and not view.canConfirm(pc) then return close(false,true) end
            discardPrompt=nil
            local ok,why=journal:discard()
            if not ok then return problem(why) end
            return search(false)
        end
        return
    end
    if lockMenu then
        local n=#lockMenu.targets
        if n==0 then return end
        if action=="toggle" then
            local raw,err=roster.snapshot()
            if not raw then return problem(err) end
            local ok,why=reserve:clear(raw,lockMenu.targets[lockMenu.cursor])
            if not ok then return problem(why) end
            return search(resumeSearch==true)
        elseif action=="up" or action=="down" then
            lockMenu.cursor=(lockMenu.cursor-1+(action=="up" and -1 or 1))%n+1
            return drawLocks()
        end
        return
    end
    if choosing then
        if pageName=="goals" and view.adjustGoalCopies and (action=="toggle" or action=="filter") then
            return view.adjustGoalCopies(action=="toggle" and 1 or -1)
        end
        if action=="page" then picker.nextPage(choosing)
        elseif action=="up" then picker.move(choosing,-1)
        elseif action=="down" then picker.move(choosing,1)
        elseif action=="toggle" then picker.quantity(choosing,1)
        elseif action=="filter" then picker.quantity(choosing,-1) end
        if pageName=="goals" and view.panel then
            local m=goalView.build(choosing,rawRoster,db,skillIndex,target,nil,policy and policy.priorities,policy and policy.wantedSpecies,policy)
            if display(m) then return end
        end
        return showText(pc,{picker.text(choosing)})
    end
    if routeOpen then
        if action=="page" then return view.next() end
        if action=="toggle" or action=="filter" then
            local raw,err=roster.snapshot()
            if not raw then return problem(err) end
            local id=pending.report.target
            local ok,why
            if action=="filter" then ok,why=reserve:clear(raw,id)
            else
                local probe,check=batch.prepare(pending.rows,pending.raw,pending.room or "preview",pending.search.policy,pending.search.originalStock)
                if #pending.rows>0 and (not probe or not batch.recheck(probe,raw)) then return problem(check or tr("牧场已变化，请重新搜索再预留", "The paddock changed. Search again before reserving.")) end
                ok,why=reserve:saveMaterials(raw,id,pending.report.reserved)
            end
            if not ok then return problem(why) end
            log("target reserve: "..tostring(ok))
            routeOpen=nil
            pending=nil
            return message(tostring(ok)..tr("\n请重新搜索以应用材料预留", "\nSearch again to apply the material reserves."))
        end
        return
    end
    return scopeAction(action)
end
local function reviewRecovery()
    if not enabled or run or scan or not valid(pc) or choosing then return end
    local raw,why=roster.snapshot()
    if not raw then return problem(why) end
    rawRoster=raw
    local ok,err=loadRules()
    if not ok then return problem(err) end
    settings,err=prefs:read()
    if not settings then return problem(err) end
    policy=prefModule.policy(settings,db,skillIndex,raw.registered)
    local report,why=journal:inspect(raw,policy)
    if report and shortcuts.interrupted then shortcuts.interrupted=nil; shortcuts.status() end
    if not report then report={enabled=true,pairs={},text=why or tr("无法读取上次记录", "Could not read the last batch record.")} end
    local held={}
    if #(report.pairs or {})>0 then
        local locks,lockError=reserve:inspect(raw,report.target~="" and report.target or nil)
        if not locks then return problem(lockError) end
        held=locks.held
    end
    local model,text,ready=require("recovery_view").build(report,raw,db,held)
    -- F6 and the review button see the same candidates. Neither can start a
    -- batch here, and the journal's authorisation remains unchanged.
    lastRecovery={enabled=report.enabled,pairs=ready,freshPreview=model.freshPreview}
    log(("history total=%d completed=%d ready=%d held=%d mismatch=%s damaged=%s"):format(
        report.total or 0,report.foreign and 0 or report.completed or 0,#ready,#(report.heldPairs or {}),
        tostring(report.foreign==true),tostring(report.damaged==true)))
    -- A direct F5 has no previous preview to return to. Keep the journal
    -- scope if the player visits the rules or catalogue before recalculating.
    if not pending and report.enabled and #(report.pairs or {})>0 then resumeSearch=true end
    routeOpen=nil
    recovery=true
    discardPrompt=nil
    if display(model) then return end
    showText(pc,{text})
end
local function refreshPrefs()
    local err
    settings,err=prefs:read()
    if not settings then problem(err); return false end
    local ok,why=loadRules()
    if not ok then problem(why); return false end
    policy=prefModule.policy(settings,db,skillIndex,rawRoster and rawRoster.registered)
    return true
end
-- The birth can replace both the mating actor and its widgets. Leave the
-- report passive until two probes see the same empty, actionable parent
-- page. Never reopen a confirmed preview or start another search here.
local function returnToWorkshop()
    local request=returnMenu
    if not enabled or pc or run or pending or scan or readySearch or pageName then
        returnMenu=nil
        return
    end
    if request.delay>0 then request.delay=request.delay-1; return end
    request.delay=5
    local owner,detected=searchRoom(true)
    if not detected or hubOwnsInput(true,owner) or not view.canAutoOpen(owner) then
        request.page=nil
        return
    end
    if owner:GetWorld():GetAddress()~=request.world then return close() end
    local key=room.identity(detected,true)
    if not key or key~=request.page then request.page=key;return end
    -- Some rooms become interactive before the paddock read succeeds.
    -- Retry only this read during the passive notice, never the birth.
    local read,raw,why=pcall(roster.snapshot)
    if not read or not raw then
        local err=tostring(read and why or raw)
        if request.lastError~=err then log("workshop return: "..err); request.lastError=err end
        request.page=nil
        return
    end
    returnMenu,noticeUntil,follow.notice=nil,nil,nil
    pc,scene,rawRoster=owner,detected,raw
    if not refreshPrefs() then return end
    if view.beginParentSession then view.beginParentSession(detected._monster_mating) end
    padInput:reset()
    if padEnabled and request.fromPad and view.startPad then view.startPad() end
    local model=ui.status(request.report)
    table.insert(model.actions,1,ui.action("settings",tr("配对规则","Pairing rules")))
    if not display(model) then finishWithNotice(request.report) end
end
local function listQuotas()
    if not refreshPrefs() then return end
    local raw,err=inventory()
    if not raw then return problem(err) end
    rawRoster=raw
    editingTree,choosing,recovery,routeOpen,lockMenu=nil,nil,nil,nil,nil
    display(ui.quotas(goals.targets(skillIndex,db),raw,policy,skillIndex))
end
local function drawWanted(screen,focusGoal)
    settings.moleDlc=moleDlc
    local checked=pending and pending.search or fieldPlan and fieldPlan.checked
    local current=checked and checked.prefsGeneration==settings.generation and checked.wantedRoute or nil
    local rows=pending and pending.rows
    local pedigree=pending and pending.search.raw and pending.search.raw.pedigree
    if not pedigree and rawRoster and settings.wantedEnabled then
        pedigree=rawRoster.pedigree or require("species_pedigree").known(rawRoster)
    end
    if screen=="routeReserves" then
        local options=settings
        if not pending and next(parentPolicy.activeBuilds(settings)) then
            local blocked,why=heldParents(rawRoster,prefModule.policy(settings,db,skillIndex,rawRoster.registered))
            if not blocked then return problem(why) end
            if next(blocked) then options=setmetatable({blockedParents=blocked},{__index=settings}) end
        end
        local m=wantedView.reserves(rawRoster,db,options,current,rows,pedigree,pending and pending.search)
        if settings.wantedEnabled or next(parentPolicy.activeBuilds(settings)) then
            m.actions={{id="search",label=tr("扫描牧场","Scan paddock")}}
            m.reserveHint=m.description or m.emptyText or m.title
        end
        return display(m)
    end
    local model=wantedView.model(rawRoster,db,settings,current,rows,pedigree)
    model.focusGoal=focusGoal
    return display(model)
end
local function showWanted(screen,focusGoal)
    local err
    settings,err=prefs:read()
    if not settings then return problem(err) end
    if screen=="monsterSettings" then return display(wantedView.controls(settings)) end
    if settings.wantedEnabled or (screen=="routeReserves" and next(parentPolicy.activeBuilds(settings))) then
        local ok,why=loadRules()
        if not ok then return problem(why) end
        rawRoster,err=inventory()
        if not rawRoster then return problem(err) end
        if pending and not sameRoster(pending.raw,rawRoster) then pending=nil end
    end
    if pending and settings.generation~=pending.search.prefsGeneration then pending=nil end
    return drawWanted(screen,focusGoal)
end
function completed.show(action,id)
    local opening=action=="completed"
    if not opening and (pageName~="completed" or not rawRoster or not id) then return end
    local lockEdit=action=="completedAdd" or action=="completedRemove"
    local store,raw,why=completed.store,rawRoster
    if opening or lockEdit then
        local generation=settings and settings.generation
        if fieldPlan then
            raw=roster.taskSnapshot()
            if not raw or not raw.pairSession or raw.pairSession~=fieldPlan.raw.pairSession then return close(false,true) end
        else raw,why=roster.snapshot() end
        if not raw then return problem(why) end
        local before=rawRoster
        rawRoster=raw
        if not refreshPrefs() then return end
        if not settings.monsterConsent then return close() end
        -- A stale click must not cause any writes, even a favourite retry.
        if lockEdit and (settings.generation~=generation or not sameRoster(before,raw)) then
            return problem(tr("牧场已变化，请按 F6 重新搜索。","The roster changed. Press F6 to search again."))
        end
        if opening and not completed.refresh(raw,policy) then return end
    end
    if not opening then
        -- Comparison arrows only edit the local reference. Use the roster
        -- shown on screen even if a background task bound a different one.
        local records,err=store:bind(raw)
        if not records then return problem(completed.failure(err)) end
        local member=store.live[id]
        if not member then return end
        local ok,issue=completed.change(store,raw,records,member,action,db,settings.builds,log)
        if not ok then return problem(completed.failure(issue)) end
        if not lockEdit then return display(completed.model(raw,records,db,settings.builds,id)) end
    end
    if lockEdit or (pending and (pending.search.prefsGeneration~=settings.generation or not sameRoster(pending.raw,raw))) then
        pending,resumeSearch,searchCache=nil,false,{}
        tracker.invalidate()
    end
    if fieldPlan then
        if lockEdit or not sameRoster(fieldPlan.raw,raw) then
            fieldPlan.job,fieldPlan.checked=nil,nil
            tracker.invalidate()
        end
        fieldPlan.raw=raw
    end
    local model=completed.model(raw,store.records,db,settings.builds,action~="completedRemove" and id or nil)
    model.checkSupplies=opening
    model.justAdded=action=="completedAdd"
    return display(model)
end

local function buildReport(checked)
    local options=buildState.blockedParents and setmetatable({blockedParents=buildState.blockedParents},{__index=settings}) or settings
    if settings.buildsEnabled==false or checked and checked.prefsGeneration~=settings.generation then checked=nil end
    local report,bound=require("build_planner").report(settings.builds,rawRoster,db,checked,options,moleDlc)
    -- Paused builds can still be inspected, but cannot start a rebuild.
    if settings.buildsEnabled==false then bound.buildsEnabled=false end
    return report,bound
end

function shortcuts.projectBuildSlots(previous)
    local report,bound=buildReport(fieldPlan.checked)
    return require("build_view").projectSlots(rawRoster,db,skillIndex,settings.builds,report,bound,previous)
end

local function buildAction(action,id,values)
    local editor=require("build_view")
    local focus=action=="viewReserveBuild" and id
    if action=="builds" or focus then
        local raw,why=inventory()
        if not raw then return problem(why) end
        rawRoster=raw
        if not refreshPrefs() then return end
        if not completed.refresh(raw,policy) then return end
        if pending and (pending.search.prefsGeneration~=settings.generation or not sameRoster(pending.raw,raw)) then pending=nil end
        buildState={favoritesPath=prefs.path,favorites=require("team_favorites").read(prefs.path)}
        action="builds"
    elseif not buildState or pageName~="builds" then return end
    local result,items
    local optimize=action=="optimizeBuild" or action=="freshBuild" or action=="cancelOptimizeBuild"
    if action=="optimizeBuild" and settings.buildsEnabled==false then return end
    if optimize then
        local raw,why=inventory()
        if not raw then return problem(why) end
        if not sameRoster(rawRoster,raw) then return buildAction("viewReserveBuild",id) end
        rawRoster=raw
        result,items=editor.optimize(buildState,action,id,settings.builds,raw,buildReport())
    else
        result,items=editor.action(buildState,action,id,values,settings.builds or {},db,skillIndex)
    end
    if focus and settings.builds and settings.builds[focus] then buildState.slot=focus end
    if result=="back" then return dispatch("back") end
    if result=="search" then
        target=nil
        return search(false,nil,nil,nil,nil,true)
    end
    if result=="save" then
        local saved,err=prefs:setBuilds(items,settings.generation,db)
        if not saved then return problem(err) end
        settings,pending,resumeSearch=saved,nil,false
        tracker.invalidate()
        local live=next(saved.builds or {}) and inventory()
        if live then rawRoster=live end
        policy=prefModule.policy(settings,db,skillIndex,rawRoster.registered)
        if live and not completed.refresh(live,policy) then return end
        if optimize and fieldPlan then shortcuts.replan(false,false,live)
        elseif action=="freshBuild" and live then
            target=nil
            return search(false,nil,nil,nil,nil,true)
        end
    elseif result~="refresh" and result~="tree" then return end
    if not pending and next(parentPolicy.activeBuilds(settings)) and (action=="builds" or result=="save") then
        local blocked,why=heldParents(rawRoster,policy)
        if not blocked then return problem(why) end
        buildState.blockedParents=next(blocked) and blocked or nil
    end
    local checked=pending and pending.search or fieldPlan and fieldPlan.checked
    local report,bound=buildReport(checked)
    buildState.buildMaxPlus,buildState.buildsEnabled=settings.buildMaxPlus,settings.buildsEnabled
    if result=="tree" then
        return view.openGuide(require("build_tree").guide(rawRoster,db,skillIndex,settings.builds[id],id,report[id],bound))
    end
    if fieldPlan then fieldPlan.refreshBuilds=nil end
    return display(editor.model(buildState,rawRoster,db,skillIndex,settings.builds or {},report,bound))
end
function completed.items(action,id)
    local module=require("training_items")
    local text=require("training_text")
    local ctx=completed.bag
    log("training item request="..action.." screen="..tostring(pageName))
    if action=="openItems" then
        if (pageName~="builds" and pageName~="completed") or type(id)~="table" or not id.uid then
            log("training item rejected: outdated entry")
            return
        end
        ctx={id=id.uid,slot=id.slot,before=rawRoster,generation=settings.generation}
    elseif not ctx or pageName~="trainingItems" then return
    elseif action=="itemBack" then
        completed.bag=nil
        if ctx.slot then return buildAction("viewReserveBuild",ctx.slot) end
        local records,err=completed.store:bind(rawRoster)
        if not records then return problem(completed.failure(err)) end
        local member=completed.store.live[ctx.id]
        local model=completed.model(rawRoster,records,db,settings.builds,ctx.id)
        if member and not member.completed then model.defaultFacet="add" end
        return display(model)
    end
    local original=module.member(ctx.before,ctx.id)
    if ctx.blocked then return end
    -- An ordinary item rejection must not dismantle the workspace. Never
    -- leave stale counts or a live retry button after an uncertain write.
    local function stopped(code,stage)
        log("training item "..action.." "..stage.." result="..tostring(code))
        ctx.blocked=text.message(code)
        ctx.keys,ctx.bag,completed.bag={},{},ctx
        return display(module.model(original or {id=ctx.id,kind="?"},db,{},ctx,nil,ctx.blocked))
    end
    if not original then return stopped("stale","missing target") end
    local place
    if fieldPlan then
        if not require("field_planner").live(fieldPlan,pc,helpers) then return close(false,true) end
        place=module.field(helpers,gameLanguage,pc)
        if not place then
            -- F6 can open a plan while the workshop UI is still mounting.
            -- Only a freshly verified empty parent page can authorize use.
            local owner=searchRoom(true)
            if owner and owner:GetAddress()==pc:GetAddress() then place="parents" end
        end
    elseif atParentSelection() then place="workshop"
    else return close() end
    local saved=prefs:read()
    if not saved or not saved.monsterConsent or saved.generation~=ctx.generation then return stopped("stale","settings") end
    local read=fieldPlan and roster.taskSnapshot or roster.snapshot
    local live=read()
    local m=module.same(ctx.before,live,ctx.id)
    if not m then return stopped("stale","individual") end
    local focus,notice,used,before
    if not place then
        ctx.blocked=text.message("readOnly")
        log("training item "..action.." read-only: no active field player or empty parent page")
    elseif action=="itemUse" then
        -- No queued retries, even on an ambiguous native result.
        completed.bag=nil
        local code
        used,code,before=module.use(ctx,live,id)
        log("training item "..tostring(id).." result="..tostring(code))
        pending,resumeSearch,searchCache=nil,false,{}
        tracker.invalidate()
        if fieldPlan then fieldPlan.job,fieldPlan.checked=nil,nil end
        if not used and (code=="uncertain" or code=="stale") then return stopped(code,"use") end
        focus=id
        if not used then notice=text.message(code) end
        live=read()
        if not live or live.pairSession~=ctx.before.pairSession or live.saveKey~=ctx.before.saveKey then return stopped("stale","save") end
        local after=module.member(live,ctx.id)
        if not after or after.kind~=m.kind or after.completed~=m.completed then return stopped("stale","target") end
        m=after
    end
    local bag,err=roster.items(live,m)
    if not bag then return stopped(used and "uncertain" or err,"inventory") end
    if action=="openItems" then log("training items opened in "..(place or "read-only")) end
    if used then
        notice=module.receipt(before,m,id,ctx.bag[id],bag[id])
        if not notice then return stopped("uncertain","receipt") end
        log("training item "..tostring(id).." verified: "..notice)
    end
    if fieldPlan then fieldPlan.raw=live end
    rawRoster,ctx.before,ctx.bag,completed.bag=live,live,bag,ctx
    return display(module.model(m,db,bag,ctx,focus,notice,used))
end

function shortcuts.rules(column)
    if not refreshPrefs() then return end
    local model=ui.settings(settings)
    model.saveRules,model.returnPriority=saveRules,column
    if not display(model) then
        pageName="settings"
        textPriorities={priorityOrder=priorities.normalize(settings.priorities),priorityCursor=1}
        editPriorities("select")
    end
end
function shortcuts.reserveChanged(saved)
    settings,pending,resumeSearch,searchCache=saved,nil,false,{}
    if fieldPlan then fieldPlan.job,fieldPlan.checked,fieldPlan.refreshBuilds=nil,nil,nil end
    tracker.invalidate()
    if db then
        require("species_routes").forgetRoutes(db)
        policy=prefModule.policy(saved,db,skillIndex,rawRoster and rawRoster.registered)
    end
end
saveRules=function(values)
    if values.maxPointGap==-1 then values.maxPointGap=nil end
    local saved,err=prefs:filters(values)
    if not saved then return nil,err end
    settings,pending=saved,nil
    tracker.invalidate()
    policy=prefModule.policy(saved,db,skillIndex,rawRoster and rawRoster.registered)
    log(("filters saved minLevel=%d maxPlus=%d maxGap=%s team=%s favorites=%s protectMaxPlus=%s onlyTwoSkills=%s priorities=%s"):format(saved.minLevel,saved.maxPlus,tostring(saved.maxPointGap),
        tostring(saved.protectTeam),tostring(saved.protectFavorite),tostring(saved.protectMaxPlus),tostring(saved.onlyTwoSkills),table.concat(saved.priorities,">")))
    return saved
end
dispatch=function(action,id,values,reviewRows)
    if not enabled or not valid(pc) or run or scan or readySearch then return end
    if action=="discardRuleDraft" and pageName=="settings" then return close() end
    if pageName=="settings" and view.flushRules and not view.flushRules(action=="close") then return end
    if action=="close" then return close() end
    if action=="back" and pageName=="trainingItems" then return completed.items("itemBack") end
    if fieldPlan then
        local planner=require("field_planner")
        if not planner.live(fieldPlan,pc,helpers) then return close(false,true) end
        if planner.blocked[action] then return end
        if action=="back" then return close() end
        if action=="planTasks" or action=="tabPreview" or action=="search" then return shortcuts.replan(true) end
    end
    values=values or {}
    if pending and pending.textReview then return end
    if action=="skills" then action="goals" end
    if action=="reserves" then
        -- Talent counts remain available before accepting monster spoilers.
        action=settings and settings.monsterConsent and "routeReserves" or "quotas"
    end
    -- Gate before clearing the current page or loading the catalog. Keyboard
    -- shortcuts, controller navigation and the cleanup link use this same path.
    if action=="allowMonsters" or (action=="hideMonsters" and pageName=="monsterSettings") then
        local reveal=action=="allowMonsters"
        if reveal and type(id)~="table" then return end
        local single=reveal and id.screen=="reserveConsent" and (id.column==2 and "builds" or "dex") or nil
        local saved,err=prefs:setMonsterConsent(reveal,reveal and id.generation or settings.generation,single)
        if not saved then return problem(err) end
        -- The first reveal alone changes no pairing inputs. Preserve checked
        -- rows only across this exact write, never across restored plans.
        if reveal and pending and pending.search.prefsGeneration==id.generation
            and not next(saved.wantedSpecies) and not next(saved.builds) then
            pending.search.prefsGeneration=saved.generation
        else pending=nil end
        settings,buildState=saved,nil
        tracker.invalidate()
        if db then
            require("species_routes").forgetRoutes(db)
            policy=prefModule.policy(saved,db,skillIndex,rawRoster and rawRoster.registered)
        end
        if reveal and id.screen=="reserveConsent" then
            shortcuts.reserveChanged(saved)
            return shortcuts.rules(id.column)
        end
        action,id=reveal and id.screen or "back",nil
    end
    if action=="reserveDex" or action=="reserveBuild" or action=="reserveTalent" then
        local inRules=pageName=="settings"
        if not inRules and not (action=="reserveBuild" and (pageName=="monsterSettings" or pageName=="builds")) then return end
        local column=action=="reserveDex" and 1 or action=="reserveBuild" and 2 or 3
        local switch=require("reserve_controls").switches(settings)[column]
        if switch.disabled then return end
        if column~=3 and not settings.monsterConsent then
            return view.requestConfirmation(wantedView.spoilerPrompt(),{screen="reserveConsent",generation=settings.generation,column=column})
        end
        local saved,err
        if column==1 then saved,err=prefs:enableWanted(not switch.on,settings.generation)
        elseif column==2 then saved,err=prefs:setBuildsEnabled(not switch.on,settings.generation)
        else saved,err=prefs:pauseQuotas(switch.on,settings.generation) end
        if not saved then return problem(err) end
        shortcuts.reserveChanged(saved)
        if not inRules then
            if pageName=="builds" then return buildAction("builds") end
            return showWanted("monsterSettings")
        end
        return shortcuts.rules(column)
    end
    if action=="monsters" or action=="wanted" or action=="routeReserves" or action=="completed" or action=="builds" or action=="monsterSettings" then
        local saved,err=prefs:read()
        if not saved then return problem(err) end
        if not saved.monsterConsent then
            return view.requestConfirmation(wantedView.spoilerPrompt(),{screen=action,generation=saved.generation})
        end
    end
    if action=="tabPreview" or action=="back" or action=="settings" or action=="goals" or action=="quotas" or action=="recovery" or action=="wanted" or action=="monsters" or action=="routeReserves" or action=="completed" or action=="builds" or action=="monsterSettings" or action=="locks" or action=="route" then
        editingTree,choosing,recovery,routeOpen,lockMenu,discardPrompt=nil,nil,nil,nil,nil,nil
        textPriorities=nil
    end
    if action=="tabPreview" or action=="back" then
        if pending and not pending.scopeError then return showPreview() end
        return search(resumeSearch==true)
    end
    if action=="select" then
        if pageName=="goals" and choosing then
            if id==goalView.cleanupId then choosing.cursor=1; return true end
            for i,v in ipairs(choosing.items) do if v.id==id then choosing.cursor=i; return true end end
        elseif pageName=="preview" and pending then
            for i,r in ipairs(pending.scope.base) do if r.a==id then pending.scope.cursor=i; return true end end
        elseif pageName=="locks" and lockMenu then
            for i,tree in ipairs(lockMenu.targets) do if tree==id then lockMenu.cursor=i; return true end end
        end
        return false
    end
    if action=="openItems" or action=="itemUse" or action=="itemBack" then return completed.items(action,id) end
    if pageName=="monsterSettings" and require("training_text").keys[action] then
        local key=require("training_text").keys[action]
        local saved,err=prefs:setTraining(key,settings[key]==false,settings.generation)
        if not saved then return problem(err) end
        pending,resumeSearch=nil,false
        tracker.invalidate()
        return showWanted(pageName)
    end
    if type(action)=="string" and action:sub(1,9)=="completed" then return completed.show(action,id) end
    if action=="optimizeBuild" or action=="freshBuild" or action=="cancelOptimizeBuild" then return buildAction(action,id,values) end
    if type(action)=="string" and action:sub(1,5)=="build" then return buildAction(action,id,values) end
    if action=="search" then return search(resumeSearch==true) end
    if action=="monsters" or action=="wanted" or action=="routeReserves" or action=="monsterSettings" then
        return showWanted(action)
    elseif action=="viewReserveBuild" and pageName=="routeReserves" then
        return buildAction(action,id)
    elseif action=="viewReserveGoal" and pageName=="routeReserves" then
        return showWanted("wanted",id)
    elseif ((action=="enableWanted" or action=="disableWanted") and pageName=="monsterSettings")
        or (action=="enableWanted" and pageName=="wanted") then
        local saved,err=prefs:enableWanted(action=="enableWanted",settings.generation)
        if not saved then return problem(err) end
        shortcuts.reserveChanged(saved)
        return showWanted(pageName)
    elseif action=="setSeedMode" and pageName=="monsterSettings" then
        local saved,err=prefs:setSeedMode(id,settings.generation)
        if not saved then return problem(err) end
        pending,resumeSearch=nil,false
        tracker.invalidate()
        return showWanted(pageName)
    elseif action=="toggleBuildTrain" and pageName=="monsterSettings" then
        local saved,err=prefs:setBuildTrain(not settings.buildTrain,settings.generation)
        if not saved then return problem(err) end
        pending,resumeSearch=nil,false
        tracker.invalidate()
        return showWanted(pageName)
    elseif action=="toggleBuildMaxPlus" and pageName=="monsterSettings" then
        local saved,err=prefs:setBuildMaxPlus(not settings.buildMaxPlus,settings.generation)
        if not saved then return problem(err) end
        pending,resumeSearch=nil,false
        tracker.invalidate()
        if db and not saved.buildMaxPlus and next(saved.builds or {}) then
            local live=inventory()
            if live then
                rawRoster=live
                if not completed.refresh(live,prefModule.policy(saved,db,skillIndex,live.registered)) then return end
            end
        end
        return showWanted(pageName)
    elseif action=="toggleWantedLimits" and pageName=="monsterSettings" and settings.wantedEnabled then
        local saved,err=prefs:setWantedIgnoreLimits(not settings.wantedIgnoreLimits,settings.generation)
        if not saved then return problem(err) end
        pending=nil
        tracker.invalidate()
        require("species_routes").forgetRoutes(db)
        return showWanted(pageName)
    elseif action=="lineagePreview" and pageName=="wanted" and pending and settings.wantedEnabled then
        return search(false,nil,nil,nil,{id=id,raw=pending.raw,route=pending.search.wantedRoute,
            generation=pending.search.prefsGeneration})
    elseif action=="treeLock" and pageName=="wanted" and settings.wantedEnabled then
        local snapshot,err=inventory()
        if not snapshot then return problem(err) end
        if not sameRoster(rawRoster,snapshot) then return showWanted("wanted",id) end
        if db.species[id] and require("species_route_graph").grade(db.species[id].rank)==9 then return showWanted("wanted",id) end
        local saved,why=prefs:setTreeLock(id,not (settings.treeLocks or {})[id],settings.generation,db,snapshot.registered)
        if not saved then return problem(why) end
        pending=nil
        tracker.invalidate()
        return showWanted("wanted",id)
    elseif (action=="addWanted" or action=="removeWanted") and pageName=="wanted" and settings.wantedEnabled then
        local snapshot,err=inventory()
        if not snapshot then return problem(err) end
        if not wantedView.allowed(snapshot,db,id) then return showWanted() end
        local saved,err=prefs:setWanted(id,action=="addWanted" and "add" or "remove",settings.generation,db,snapshot.registered)
        if not saved then return problem(err) end
        pending=nil
        tracker.invalidate()
        return showWanted()
    elseif action=="settings" then
        return shortcuts.rules()
    elseif action=="applySettings" and pageName=="settings" then
        return search(resumeSearch)
    elseif action=="quotas" then return listQuotas()
    elseif action=="toggleQuotas" and pageName=="quotas" then
        local saved,err=prefs:pauseQuotas(not policy.quotasPaused,settings.generation)
        if not saved then return problem(err) end
        shortcuts.reserveChanged(saved)
        return listQuotas()
    elseif action=="editQuota" and pageName=="quotas" and db.skills[id] then
        id=parentPolicy.key(policy,id)
        editingTree=id
        return display(ui.quota(id,db.skills[id].name,policy.configuredThresholds[id] or 0,policy.suggested[id] or 0,
            policy.quotasPaused,policy.coopRare[id],policy.families[id]~=nil))
    elseif (action=="applyQuota" or action=="defaultQuota") and editingTree and pageName=="quota-"..editingTree then
        local n=action=="applyQuota" and values.copies or nil
        if action=="applyQuota" and math.type(n)~="integer" then return problem(tr("请输入 0 到 99 的整数", "Enter a whole number from 0 to 99.")) end
        local saved,err=prefs:quota(editingTree,n,policy.families[editingTree],settings.generation)
        if not saved then return problem(err) end
        log("skill reserve saved "..db.skills[editingTree].name.."="..tostring(n or "default"))
        shortcuts.reserveChanged(saved)
        return listQuotas()
    elseif action=="goals" then return chooseGoal()
    elseif action=="cleanup" and pageName=="goals" then target=nil; return search(false)
    elseif action=="target" and pageName=="goals" and db.skills[id] then
        if math.type(values.copies)~="integer" or values.copies<1 or values.copies>99 then return problem(tr("目标份数须为 1 到 99", "The target must be between 1 and 99 copies.")) end
        target={target=id,copies=values.copies}
        return search(false)
    elseif (action=="toggle" or action=="excludeReviewPair") and pageName=="preview" and pending then
        local fromReview=action=="excludeReviewPair"
        if fromReview and (reviewRows~=pending.rows or not pending.scope.byParent[id]) then return end
        for i,r in ipairs(pending.scope.base) do
            if r.a==id then
                pending.scope.cursor=i
                scopeAction("toggle")
                if fromReview and pending and not pending.scopeError and pending.rows~=reviewRows and #pending.rows>0 then
                    return requestBatchReview()
                end
                return
            end
        end
    elseif pageName=="preview" and (action=="filter_all" or action=="filter_upgrades" or action=="filter_graduates") then
        return scopeAction(action:sub(8))
    elseif action=="filter" and pageName=="preview" then return scopeAction("filter")
    elseif action=="locks" then return openMaterials()
    elseif action=="route" then return showGoalRoute()
    elseif action=="recovery" then return reviewRecovery()
    elseif action=="freshPreview" and recovery and lastRecovery and lastRecovery.freshPreview then
        return search(false)
    elseif action=="resume" and recovery and lastRecovery and #(lastRecovery.pairs or {})>0 then return search(true)
    elseif action=="discard" and recovery and lastRecovery and lastRecovery.enabled then
        local ok,err=journal:discard()
        if not ok then return problem(err) end
        return search(false)
    elseif action=="unlock" and lockMenu then
        if dispatch("select",id) then return nav("toggle",id) end
    elseif action=="reserve" and routeOpen then return nav("toggle")
    elseif action=="unreserve" and routeOpen then return nav("filter",pending.report.target)
    elseif action=="all" then
        if reviewRows then return beginBatch(reviewRows) end
        return requestBatchReview()
    end
end
function shortcuts.review(owner,detected,page)
    if not enabled or scan or run then return end
    owner,detected=searchRoom(false,owner,detected,page)
    if not detected then return end
    if not valid(pc) then
        if view.beginParentSession then view.beginParentSession(detected._monster_mating) end
        pc,scene=owner,detected
    end
    return dispatch("recovery")
end
bind(Key.F3,function(owner,detected,page)
    if not run and not scan and valid(pc) and not choosing and not recovery and not routeOpen and not lockMenu and
        (not pageName or pageName=="preview" or pageName=="status") then
        if searchRoom(false,owner,detected,page) then dispatch("settings") end
    end
end)
function shortcuts.find(owner,detected,page)
    if not enabled or scan or run then return end
    if not pc and not readySearch and detected and valid(detected._monster_mating) and view.beginPlanSession then
        local read,state=pcall(controller.current,detected._monster_mating)
        if read and state and (state.parentA or state.parentB or state.child or not state.ready) then
            return shortcuts.field(owner,"refresh")
        end
    end
    owner,detected=searchRoom(false,owner,detected,page)
    if not detected then return end
    if readySearch then return openResults(owner,detected,false) end
    if view.beginParentSession then view.beginParentSession(detected._monster_mating) end
    if pageName=="settings" then return editPriorities("save") end
    if pageName=="builds" then
        if buildState and buildState.draft then return end
        -- The search shortcut is the combined plan on every roster page.
        -- Only the explicit Preview builds button narrows the selection.
        target=nil
        return search(false,owner,detected)
    end
    if pageName=="goals" and view.acceptTarget and view.acceptTarget() then return end
    if choosing then target=picker.choice(choosing); return search(false,owner,detected) end
    if recovery and lastRecovery and lastRecovery.freshPreview then return search(false,owner,detected) end
    if recovery and (not lastRecovery or #(lastRecovery.pairs or {})==0) then return end
    -- Repeating F6 must match Search again even outside the recovery page.
    search(recovery==true or resumeSearch==true,owner,detected)
end
for _,name in ipairs(shortcuts.order) do
    bind(shortcuts.keys[name],nil,false,false,name)
end
bind(Key.F7,function()
    if pending and pending.textReview then return view.next() end
    nav("page")
end,true)
bind(Key.F8,dismiss,true,true)
bind(Key.F9,requestBatchReview)
bind(Key.TAB,function()
    if pageName=="preview" and pending and pending.hasRouteReserves then return dispatch("routeReserves") end
end)
bind(Key.ENTER or Key.RETURN or 0x0D,function()
    local review=pending and pending.textReview
    if review then
        pending.textReview=nil
        beginBatch(review.reviewRows)
    end
end,true)
bind(Key.F2,function() if not choosing and not recovery and not run and (not pageName or pageName=="preview" or pageName=="route" or pageName=="status") then showGoalRoute() end end)
bind(Key.HOME,function() if pageName=="settings" then editPriorities("reset") else chooseGoal() end end)
bind(Key.END,function() nav("filter") end)
bind(Key.INS or Key.INSERT,function() nav("toggle") end)
bind(Key.PAGE_UP or Key.PRIOR,function() nav("up") end,nil,nil,nil,-1)
bind(Key.PAGE_DOWN or Key.NEXT,function() nav("down") end,nil,nil,nil,1)
RegisterLoadMapPreHook(function()
    shortcuts.generation=shortcuts.generation+1
    releaseClock("load-map")
    tracker.hide()
    local hadPlan=searchCache.variants~=nil
    searchCache=require("scan_reuse").afterTravel(searchCache)
    if hadPlan then
        log(searchCache.travel and "map changed: holding completed plan for revalidation"
            or "map changed: discarded plan without full native identity")
    end
    close(false,true)
    require("panel_skin").reset()
    require("monster_portraits").reset()
end)
local function padFrame()
    if not enabled or not padEnabled then return end
    if padSleep>0 then padSleep=padSleep-1; return end
    local s=padInput:poll()
    if not s or not s.foreground or not s.connected then
        padInput:reset()
        if padOwner and view.resetPad then view.resetPad() end
        padOwner,padSlot=nil,nil
        padSleep=s and 12 or 120
        return
    end
    local owner=not run and pageName and view.padOwner and view.padOwner() or nil
    if padSlot~=s.slot or padOwner~=owner then
        if padOwner and (not owner or padSlot~=s.slot) then view.resetPad() end
        padInput:reset()
        padOwner,padSlot=owner,s.slot
    end
    local mode="blocked"
    if run then mode="run"
    elseif owner then mode="panel"
    elseif not (view.hasModal and view.hasModal()) and (scan or readySearch or not (pageName or pending or scene)) then mode="closed" end
    local event,origin=padInput:step(s,mode=="closed" and scan and "cancel" or mode)
    local held=padInput:trackingRelease()
    if not event and not held then return end
    local player,detected
    if mode=="closed" then
        local actor,roomScene,page,field=parentRoom(true)
        if field then return shortcuts.field(field,nil,s,event,origin) end
        if not roomScene then return padInput:reset() end
        player,detected=searchRoom(true,actor,roomScene,page)
        if not detected then return padInput:reset() end
    end
    -- The Hub can close on the same B release, before this VM gets a tick.
    -- Reject the whole press if either menu lost ownership at any sample.
    if hubOwnsInput(true) then
        padInput:reset()
        if owner and view.resetPad then view.resetPad() end
        return
    end
    if mode=="closed" or (mode=="panel" and pending and pending.actionable and
        (held or origin)) then
        local current=(detected or atParentSelection()) and room.identity(detected or scene,true)
        local start=origin or padInput.origin
        if not current or (start and current~=start) or (event and not start) then
            padInput:reset()
            if owner then view.resetPad() end
            return
        end
        if held then padInput.origin=current end
    end
    if not event then return end
    if mode=="closed" and event=="cancel" and scan then return dismiss() end
    if mode=="closed" and event=="open" and not scan then
        if readySearch then return openResults(player,detected,true) end
        view.beginParentSession(detected._monster_mating)
        view.startPad()
        return search(false,player,detected,true)
    end
    if mode=="run" then
        if event=="back" then dismiss() end
        return
    end
    if mode=="panel" then
        local consumed=view.handlePad(event,padInput)
        if not consumed and event=="back" then dismiss() end
        -- A direction may rebuild just the list. Preserve its repeat timer.
        if pageName and not run and view.padOwner then padOwner=view.padOwner() end
    end
end
local frame = 0
local function checkHub()
    if run or not pc or not view.coverForHub or not view.hasModal() then return false end
    if not valid(pc) or (not scene and not fieldPlan) then close(false,true); return true end
    if hubCovered then
        if hubProbe>0 then hubProbe=hubProbe-1; return true end
        hubProbe=5
        if not fieldPlan and room.observe(scene,true).stage~="parents_and_child" then close(false,true); return true end
        if hubOwnsInput(true) then return true end
        -- A changed/missing native page must never regain a stale review.
        if (not fieldPlan and not atParentSelection()) or not view.coverForHub(false) then close(false,true); return true end
        hubCovered,hadFocusLoss,hubProbe=nil,nil,nil
        padInput:reset()
        if discardPrompt or (pending and pending.textReview) then dismiss() end
        return true
    end
    local lost=view.modalLostFocus()
    -- Only a focus change or an explicit command discovers top-level widgets.
    -- While another window holds focus, throttle retries to twice a second.
    local discover=lost and (not hadFocusLoss or not hubProbe or hubProbe<=0)
    hadFocusLoss=lost
    hubProbe=discover and 30 or math.max(0,(hubProbe or 0)-1)
    if discover and not fieldPlan and room.observe(scene,true).stage~="parents_and_child" then close(false,true); return true end
    if not hubOwnsInput(discover) then
        if discover and view.recoverFocus and view.recoverFocus(padEnabled and padInput or nil) then
            padInput:reset()
            padOwner,padSlot=nil,nil
            log("modal focus restored "..(fieldPlan and "plan" or "workshop"))
        end
        return false
    end
    flushBeforeHandoff()
    if not view.coverForHub(true) then return false end
    hubCovered,hubProbe=true,5
    padInput:reset()
    padSlot,padOwner=nil,nil
    return true
end
local function updateFrame()
    -- Read active before touching field tasks, acceleration or native input.
    -- A released clock may still need a bounded retry after world teardown.
    shortcuts.syncHub()
    if fieldPlan then
        local planner=require("field_planner")
        if not planner.live(fieldPlan,pc,helpers) then return close(false,true) end
        if fieldPlan.job and not hubCovered then
            local ok,cache=pcall(planner.tick,fieldPlan,settings,roster,sameRoster,log)
            if not ok then fieldPlan.job=nil; log("field index skipped: "..tostring(cache))
            elseif cache then searchCache=cache end
            if ok and fieldPlan.checked and pageName=="builds" and buildState and not buildState.draft
                and next(parentPolicy.activeBuilds(settings)) then fieldPlan.refreshBuilds=true end
        end
    end
    local active=batchClock.active()
    if active and run and os.clock()-run.clockSince>=8 then
        releaseClock("pair timeout")
    elseif not batchClock.tick(pc,run and run.world) and active then
        shownStatus=nil
        log("batch clock=withdrawn (world or speed changed)")
    end
    if run and run.fastBatch then birthPace.tick(pc,run.world,os.clock()) end
    follow.poll()
    local request=shortcuts.overlayRequest
    if request then
        request.ticks=request.ticks-1
        if request.ticks<=0 then
            -- Restore the checkbox even if the Hub goes offline mid-toggle.
            shortcuts.overlayRequest=nil
            registerHub()
            log("guide toggle not acknowledged by Mod Hub")
        end
    end
    if requestedLanguage then applyLanguage() end
    if not enabled then
        -- A native setter may have failed during close. Finish releasing
        -- the old input lease without polling a disabled panel or gamepad.
        if view.retryRelease then view.retryRelease() end
        return false
    end
    tracker.tick(scoutOverlay and not (pc or scene or run or scan or readySearch or noticeUntil),
        moleDlc,hubOwnsInput,log,scoutPosition,prefs,reserve,journal)
    if noticeUntil and os.time()>=noticeUntil then
        noticeUntil,returnMenu,follow.notice=nil,nil,nil
        if not (pc or scene or pending or scan or run or pageName) then view.close() end
    elseif returnMenu then
        returnToWorkshop()
    end
    if pc and not run then
        local ok,blocked=pcall(checkHub)
        if not ok then close(false,true); log("Hub input: "..tostring(blocked)); return false end
        if blocked then return false end
    end
    if pending and (pageName=="preview" or pending.textReview) and pending.autoBackup~=autoBackup then
        -- F4 can cover a review. Rebuild it only after the Hub releases input.
        pending.textReview=nil
        showPreview()
        return false
    end
    -- Update scouting suggestions without changing an approved pair.
    -- The next scan can reprice missing ingredients for this DLC setting.
    if displayedMoleDlc~=moleDlc and pc and not run and not scan and
        (pageName=="wanted" or pageName=="routeReserves" or (pageName=="preview" and pending)) and
        not (view.confirming and view.confirming()) then
        local ok,err=pcall(pageName=="preview" and showPreview or drawWanted,pageName)
        if not ok then close(false,true);log("scouting guide: "..tostring(err)) end
        return false
    end
    if view.tick and (pageName or (view.hasModal and view.hasModal())) then
        local ok,err=pcall(view.tick)
        if not ok then close(); log("mouse input: "..tostring(err))
        elseif err==false then close() end
    end
    local padOK,padError=pcall(padFrame)
    if not padOK then
        padEnabled=false
        padInput:reset()
        if view.resetPad then pcall(view.resetPad) end
        log("Gamepad suspended: "..tostring(padError))
    end
    -- Input above may have opened a guide, edited a build or changed pages.
    -- Publish the newly checked forecast once, after the gesture finishes.
    if fieldPlan and fieldPlan.taskRefresh then
        if not fieldPlan.checked or not view.refreshPlanTasks or pageName~="status"
            or fieldPlan.checked.prefsGeneration~=settings.generation then
            fieldPlan.taskRefresh=nil
        elseif not padInput:trackingRelease() then
            local ok,shown=pcall(view.refreshPlanTasks,pc,fieldPlan.taskRefresh)
            if not ok or shown then fieldPlan.taskRefresh=nil end
            if not ok then log("field checklist refresh skipped: "..tostring(shown)) end
        end
    end
    if fieldPlan and fieldPlan.refreshBuilds then
        if not fieldPlan.checked or not view.refreshPlanSlots or pageName~="builds"
            or not buildState or buildState.draft or fieldPlan.checked.prefsGeneration~=settings.generation then
            fieldPlan.refreshBuilds=nil
        elseif not padInput:trackingRelease() then
            local ok,shown=pcall(view.refreshPlanSlots,pc,shortcuts.projectBuildSlots)
            if not ok or shown then fieldPlan.refreshBuilds=nil end
            if not ok then log("field forecast refresh skipped: "..tostring(shown)) end
        end
    end
    if scan or readySearch then
        local ok,err=pcall(step)
        if not ok then pcall(problem,feedback.report(err,"native")) end
    end
    frame=frame+1
    -- At most one action per callback. Count from the last action so a
    -- change of phase cannot cause two consecutive submissions.
    local due=false
    if run and run.fastBatch then
        run.paceTicks=(run.paceTicks or 0)+1
        local period=run.job.state=="waiting" and (run.birthPeriod or 4) or 2
        due=run.paceTicks>=period
        if due then run.paceTicks=0 end
    elseif run then
        due=frame%(run.job.state=="waiting" and 12 or 4)==0
    end
    if due then
        local ok,err=pcall(execution)
        if not ok then
            releaseClock("execution error")
            pcall(problem,feedback.report(err,"native"))
        end
    end
    if pending and pending.actionable and frame%4==0 and not atParentSelection() then
        finishWithNotice(tr("已离开选亲页，回到普通配种后可按 F6 重新搜索", "You left parent selection. Return to standard synthesis and press F6 to search again."))
    end
    return false
end
LoopInGameThreadWithDelay(16,function()
    local ok,result=pcall(updateFrame)
    if not ok then
        -- Also cover errors in the hub or overlay outside the driver.
        releaseClock("frame error")
        pcall(close,false,true)
        log("frame error: "..tostring(result))
    end
    return false
end)
log("3.2.14 build 118 synthesis search loaded")
