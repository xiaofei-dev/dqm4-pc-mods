-- Assemble the real workspace and use the same viewport, cursor and input
-- routes as the native widget smoke test. Compare constraints, not pixels.
local locale=require("synth_locale")
local workshop=require("workshop_ui")
local editor=require("build_view")
local reserve=require("reserve_view")
local window=P.window
local function box(w)
    while w and w.kind~="SizeBox" do w=w.parent end
    return assert(w,"missing size constraint")
end
local function audit(code,w,h)
    local tr=locale.t
    local tag=("%s %dx%d "):format(code,w,h)
    local db={species={},skills={}}
    local raw,index,trees={monsters={}},{caps={}},{ }
    for i=1,32 do
        local id="qa"..i
        local name=(i==1 and string.rep(tr("技能预留","Talent reserves"),5) or "Test").." #"..i
        db.species[id]={rank="S",name=name}
        db.skills[id]={name=name,id=id}
        trees[i]=db.skills[id]
        index.caps[id]=150
    end
    P.window=function(state,_,...) return window(state,{width=w,height=h},...) end
    local anchors={}
    local function check(group,ui)
        local nav=ui.nav.keys
        local function stable(key,n)
            assert(n,tag..key)
            if anchors[key]==nil then anchors[key]=n end
            assert(anchors[key]==n,tag..group.." drift: "..key.." "..anchors[key].." -> "..n)
        end
        assert(ui.width==w and ui.height==h and #nav.tabs==5,tag..group)
        for _,band in ipairs({nav.tabs,nav.subtabs}) do
            local line
            for _,b in ipairs(band) do
                local p=b.w
                while p and p.kind~="HorizontalBox" do p=p.parent end
                line=line or p
                assert(line and line==p,tag..group.." wrapped navigation")
            end
        end
        if nav.cost then
            local used=P.buttonWidth(tr("满树 SP","Full SP"),0)+16
            for _,b in ipairs(nav.cost) do used=used+box(b.w).width+2 end
            assert(used<=w-36,tag.."SP controls overflow")
        end
        for i,b in ipairs(nav.head) do stable("header"..i,box(b.w).width) end
        local used,parent=0
        for i,b in ipairs(nav.footer) do
            local frame=box(b.w)
            stable(group.." footer "..i,frame.width)
            used=used+frame.width+4
            parent=parent or frame.parent
            assert(parent==frame.parent,tag..group.." unexpected footer wrap")
        end
        assert(used<=w-48,tag..group.." footer overflow")
        if group=="skills" or group=="species" or group=="peak" or group=="locks" or group=="quotas" or group=="goals" then
            stable("detail pane",ui.detailBox and ui.detailBox.width)
            assert(ui.detailScroll and ui.detailBox.width==math.floor(353+(w-920)/2),tag..group)
        end
        if ui.state.model.queryable then
            assert(#nav.pager==2 and ui.hasPager,tag..group.." pager")
            for i,b in ipairs(nav.pager) do stable("pager "..i,box(b.w).width) end
        end
        assert(not ui.nav.focus or ui.nav.focus.enabled~=false,tag..group.." disabled focus")
        return ui
    end
    local function open(group,model)
        local ok,why=V.panel(pc,workshop.workspace(model),function() error("unexpected action") end)
        assert(ok,tostring(why))
        return check(group,V.padOwner())
    end
    local function filter(group,model)
        local ui=open(group,model)
        local root,slot=ui.widget,ui.slot
        local function verify(empty)
            ui=check(group,V.padOwner())
            assert(root==ui.widget and slot==ui.slot,tag..group.." frame changed")
            assert((not V.selectedId())==empty,tag..group.." selection")
            if group=="species" or group=="skills" then
                local button=assert(ui.nav.keys.details[#ui.nav.keys.details])
                assert(button.padHint=="monsterSheet" and button.enabled==not empty,tag..group.." sheet")
            end
            if empty then
                for _,b in ipairs(ui.nav.keys.pager) do assert(not b.enabled,tag.." no page") end
            end
        end
        verify(false)
        for _,term in ipairs({"#31","__absent__",""}) do
            local search=term~=""
            if search then ui.query.w:SetText(term) end
            click(search and tr("搜索","Search") or tr("清空","Clear"))
            verify(term=="__absent__")
        end
        V.close()
    end
    local function draft(mode,skills)
        return editor.model({slot=1,pickSpecies=mode=="species",pickPeak=mode=="peak",
            draft={species="qa1",skills=skills or {"qa2","qa3"}}},raw,db,index,{})
    end
    filter("species",draft("species"))
    filter("skills",draft("skills"))
    open("skills",draft("skills",{}))
    V.close()
    open("peak",draft("peak"))
    V.close()
    filter("goals",require("goal_view").build(require("target_picker").new(trees),raw,db,index))
    for _,paused in ipairs({true,false}) do
        local model=reserve.list(trees,raw,{thresholds={qa2=2},quotasPaused=paused},index)
        filter("quotas",model)
        local quota=reserve.editor("qa1",trees[1].name,2,1,paused,true,true)
        open("edit",quota)
        assert(pick("TextBlock",quota.title),tag.." missing talent")
        V.close()
        local locks=workshop.materials(raw,db,{targets=paused and {"qa2"} or {},byTarget={qa2={}}})
        open("locks",locks)
        if not paused then assert(pick("TextBlock",locks.sections[2].text),tag.." reserve guidance") end
        V.close()
    end
    local settings=open("settings",workshop.settings({}))
    local root=settings.widget
    click(tr("合成优先级","Synthesis priorities"))
    local rules=check("settings",V.padOwner())
    assert(root==rules.widget and settings.ruleColumnWeight==rules.ruleColumnWeight,tag.." rules moved")
    click(tr("亲本筛选","Parent filters"))
    check("settings",V.padOwner())
    V.close()
    local plan={}
    for _,selected in ipairs({true,false,true}) do
        local model={screen="preview",planKey=plan,roomyPairs=true,fitPairs=true,
            description=selected and "Plan" or string.rep("Review ",80),
            facets={{id="all",label=tr("全部","All")},{id="builds",label=tr("毕业制作","Monster builds")},
                {id="monsterRoute",label=tr("怪物路线","Monster routes")},{id="material",label=tr("路线材料","Ingredient")},
                {id="newEntry",label=tr("新图鉴","New entry")},{id="evolved",label=tr("进化","Evolution")}},
            filters={{id="filter_all",label=selected and tr("全选","Select all") or tr("重新全选","Select all")},
                {id="filter_upgrades",label=tr("只选有进化的配对","Select evolutions")},
                {id="filter_graduates",label=tr("只选新增毕业技能","Select endgame gains")}},
            metrics={{label=tr("可用亲本","Eligible parents"),value="150",report={}},
                {label=tr("已选配对","Selected pairs"),value=selected and "100 / 100" or "0 / 100"},
                {label=tr("计划投入","Planned SP"),value=selected and 99999 or 0},
                {label=tr("技能进化","Evolutions"),value=selected and 123 or 0}},
            rows={{id=1,label="Test",selected=selected,actions={{id="toggle",label="Toggle"}}}},
            actions={{id="goals",label=tr("选择技能目标","Choose talent goal")}}}
        if selected then
            model.actions[2]={id="all",label=tr("核对所选配对","Review selected pairs")}
        end
        local ui=open("preview",model)
        local nav=ui.nav.keys
        assert(#nav.footer==3 and nav.footer[2].padHint=="search" and nav.footer[3].padHint=="all",tag.." footer")
        assert(nav.footer[3].enabled==selected,tag.." review availability")
        if not selected then
            assert(#model.actions==1 and not V.reviewBatch() and not V.confirming(),tag.." review without selection")
            local b=nav.footer[3]
            b.w.hover,b.w.pressed=true,true; V.tick()
            b.w.hover,b.w.pressed=false,false; V.tick()
            assert(V.padOwner()==ui and not V.confirming() and ui.nav.focus~=b,tag.." inert review")
        end
        local bulk=nav.bulk and box(nav.bulk[1].w).width or box(nav.filters[1].w).parent.Slot.size.Value
        anchors.select=anchors.select or bulk
        assert(anchors.select==bulk,tag.." select all width")
        if not ui.pairToolbar then assert(ui.summaryScroll.parent.height==(h>=600 and 58 or 42),tag.." summary") end
    end
    V.close()
end
for _,code in ipairs(locale.option("").values) do
    locale.set(code)
    for _,wh in ipairs({{760,440},{920,560},{1140,670}}) do audit(code,wh[1],wh[2]) end
end
