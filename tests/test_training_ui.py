"""Replay the training sheet and settings through the shipped widget handlers."""
import unittest

import test_mouse_panel


WIDGETS = r"""
    local locale=require('synth_locale')
    local workspace=require('workshop_ui').workspace
    local items=require('training_items')
    local text=require('training_text')
    local db={species={gold={name='Gold',rank='A',catalogId='ゴールデンスライム'}},skills={}}
    local m={id='32a00',kind='gold',level=100,plus=70,completed=true,
        personality='普通',size='S',baseStats={234,456,567,890,1001,1234},unspent=123}
    local books={'普通','頑張り屋','情熱家','勇敢','負けず嫌い','積極的','冷静',
        '命知らず','猪突猛進','楽天家','人情家','気まぐれ','高飛車'}
    local bag={S=1,L=2,skill=99,superSkill=1}
    for _,id in ipairs(books) do bag[id]=5 end
    for i=1,6 do bag['seed'..i]=i; bag['super'..i]=i+1 end
    local window=P.window
    local actions,case,l
    local function dispatch(action,id)
        if action~='select' then actions[#actions+1]={action,id} end
    end
    local function show(model)
        assert(V.panel(pc,workspace(model),dispatch),case)
        local owner=V.padOwner()
        assert(owner and #owner.nav.keys.subtabs==4,case)
        return owner
    end
    local function press(b)
        b.hover,b.pressed=true,true; V.tick()
        b.hover,b.pressed=true,false; V.tick()
        b.hover=false
    end
    local function walk(key)
        for _=1,40 do
            local n=V.padOwner().nav
            if n.focus.padRow.key==key then return n.focus end
            V.handlePad('down')
        end
        error(case..' unreachable '..key)
    end
    local function cases(check)
        local langs=locale.option('').values
        assert(#langs==9)
        for _,code in ipairs(langs) do
            locale.set(code)
            for _,size in ipairs({{760,440},{1190,720}}) do
                local width,height=size[1],size[2]
                P.window=function(state,_,...) return window(state,{width=width,height=height},...) end
                case=code..' '..width..'x'..height
                actions,l={},text.words()
                check()
                V.close()
            end
        end
    end
"""


class TrainingUiTests(unittest.TestCase):
    def run_widgets(self, scenario):
        panel = test_mouse_panel.MousePanelTests()
        panel.setUp()
        panel._run_widget_case(WIDGETS + scenario)

    def test_lost_slate_click_recovers_navigation_only_never_item_debit(self):
        self.run_widgets(r"""
            props.AddChildToOverlay=props.AddChild
            function props:SetHorizontalAlignment(n) self.align=n end
            function props:SetClickMethod(n) self.method=n end
            function props:SetRenderOpacity(n) self.opacity=n end
            local physical=0
            require('pad_input').pointer=function() return physical end
            local function mount(model)
                assert(V.panel(pc,workspace(model),dispatch))
                return assert(V.padOwner())
            end
            local function physicalOnly(button)
                local latch=assert(button.latch)
                V.tick()
                focus=nativeParent
                physical,latch.hover,latch.pressed=1,true,true
                if V.modalLostFocus() then V.recoverFocus() end
                V.tick()
                physical,latch.pressed=0,false
                if V.modalLostFocus() then V.recoverFocus() end
                V.tick(); V.tick(); V.tick()
                latch.hover=false
            end
            local function find(owner,tag)
                for _,b in ipairs(owner.group.buttons) do
                    if b.padHint==tag then return b end
                end
                error('missing button: '..tag)
            end
            m.skills={{id='wisdom',points=45}}
            m.parents,m.grandparents={'gold','matter'},{'gold','bird','matter','mystery'}
            m.favorite,m.personality=true,'冷静'
            db.species.matter={rank='A',name='Matter',catalogId='おどるほうせき'}
            db.species.bird={rank='G',name='Bird',catalogId='ピッキー'}
            db.species.mystery={rank='S',name='Mystery',catalogId='ダークドレアム'}
            db.skills.wisdom={name='Wisdom'}
            db.maxPoints={wisdom=100}
            local raw={monsters={m}}
            local builds={[2]={species=m.kind,focus=6,size='S',skills={'wisdom'}}}
            local report,p=require('build_planner').report(builds,raw,db,nil,{buildMaxPlus=true})
            actions={}
            for i,model in ipairs({
                require('completed_view').model(raw,{[m.id]={}},db,{},m.id),
                require('build_view').model({slot=2},raw,db,{},builds,report,p)
            }) do
                local owner=mount(model)
                physicalOnly(find(owner,'openItems'))
                assert(#actions==i and actions[i][1]=='openItems' and actions[i][2].uid==m.id,
                    'lost openItems on '..model.screen)
                V.close()
            end
            local owner=mount(items.model(m,db,{super2=2},{}))
            local use=find(owner,'itemUse')
            assert(use.enabled and not use.pointerSafe)
            physicalOnly(use)
            assert(#actions==2,'release alone must not consume inventory')
            local pending=assert(V.padOwner().state.confirm)
            assert(pending.rowId=='super2' and pending.action.id=='itemUse')
            assert(pending.action.label:find(m.id,1,true) and pending.action.confirmText:find(use.label.w.text,1,true))
            -- A physical release on the confirmation cannot confirm itself.
            physicalOnly(find(V.padOwner(),'itemUse'))
            assert(V.confirming() and #actions==2)
            assert(V.backFromConfirmation() and not V.confirming())
            physicalOnly(find(V.padOwner(),'itemBack'))
            assert(#actions==3 and actions[3][1]=='itemBack')
            V.close()
            owner=mount(items.model(m,db,{super2=2},{}))
            physicalOnly(find(owner,'itemUse'))
            local confirm=assert(V.padOwner().state.confirm)
            V.tick()
            local accept=assert(find(V.padOwner(),'itemUse').latch)
            physical,accept.hover,accept.pressed=1,true,true
            V.tick()
            physical,accept.checked,accept.pressed=0,true,false
            V.tick(); V.tick()
            assert(#actions==4 and actions[4][1]=='itemUse' and actions[4][2]=='super2')
        """)

    def test_one_super_mp_fruit_survives_checkbox_focus_loss(self):
        self.run_widgets(r"""
            -- Match the reported individual and use the real roster wire format.
            -- Only the native stock and use calls are replaced by in-memory data.
            m.id,m.kind,m.favorite,m.personality,m.plus='32cc9','スライムジョーカー',true,'情熱家',35
            db.species[m.kind]={name='小丑史莱姆',rank='C'}
            m.parents={'スライム','ドラゴン'}
            m.grandparents={'スライム','ドラゴン','おおきづち','ゴースト'}
            m.baseStats={1381,867,316,369,604,745}
            m.pairIdentity='abc'
            m.experience,m.nickname,m.skills=2345,'',{{id='HPアップ3',points=20}}
            local raw={monsters={m},nativeRoster=true,pairSession='bb'}
            props.AddChildToOverlay=props.AddChild
            function props:SetHorizontalAlignment(n) self.align=n end
            function props:SetClickMethod(n) self.method=n end
            function props:SetRenderOpacity(n) self.opacity=n end
            local physical=0
            require('pad_input').pointer=function() return physical end
            local roster=require('roster')
            local stock,calls=1,0
            package.loadlib=function(_,entry)
                if entry=='roster_training_items' then return function(request)
                    local t={'1'}
                    for i=41,70 do if i~=48 then t[#t+1]=i==50 and stock or 0 end end
                    return table.concat(t,'\t')
                end end
                assert(entry=='roster_use_training_item')
                return function(request)
                    assert(request:find('\t32cc9\t',1,true) and request:match('\n50\t867$'))
                    calls=calls+1
                    m.baseStats[2]=877
                    stock=stock-1
                    return 'ok'
                end
            end
            local ctx={before=raw,id=m.id,bag=assert(roster.items(raw,m))}
            local function use(action,id)
                if action~='itemUse' then return end
                assert(id=='super2')
                local ok,_,before=items.use(ctx,raw,id)
                assert(ok)
                local current=assert(roster.items(raw,m))
                local receipt=assert(items.receipt(before,m,id,ctx.bag[id],current[id]))
                ctx.bag=current
                assert(V.panel(pc,workspace(items.model(m,db,current,ctx,id,receipt,ok)),use))
            end
            local model=workspace(items.model(m,db,ctx.bag,ctx))
            assert(model.rows[1].sections[2].text:find('867 / 892',1,true))
            assert(V.panel(pc,model,use))
            V.tick()
            local b=V.padOwner().nav.keys.completionLock[1]
            assert(b.padHint=='itemUse' and b.enabled)
            local hit=assert(b.latch)
            local function frame()
                if V.modalLostFocus() then V.recoverFocus() end
                V.tick()
            end
            -- Losing the cursor to the game in mid-press must not consume it.
            physical,hit.hover,hit.pressed=1,true,true
            frame()
            focus,pc.bShowMouseCursor=nativeParent,false
            frame()
            physical,hit.checked,hit.pressed=0,true,false
            frame(); frame()
            assert(calls==0 and stock==1 and not hit.checked and pc.bShowMouseCursor)
            -- A checkbox alone can move keyboard focus on a legitimate click.
            physical,focus,hit.hover,hit.pressed=1,nativeParent,true,true
            frame()
            assert(calls==0)
            physical,hit.checked,hit.pressed=0,true,false
            frame(); frame(); frame()
            assert(calls==1 and stock==0 and V.selectedId()=='super2')
            assert(not V.padOwner().nav.keys.completionLock[1].enabled)
            assert(pick('TextBlock','已使用 · MP 867 → 877 · 持有 0'))
        """)

    def test_completed_and_paddock_buttons_target_the_selected_uid(self):
        self.run_widgets(r"""
            local C=require('completed_view')
            local other={id='babc',kind=m.kind,size='S',personality='普通',level=100,
                plus=70,baseStats=m.baseStats,skills={}}
            cases(function()
                local model=C.model({monsters={m,other}},{[m.id]={}},db,{})
                show(model)
                click(l.open)
                assert(#actions==1 and actions[1][1]=='openItems' and actions[1][2].uid==m.id,case)
                click(model.facets[2].label)
                assert(V.selectedId()==other.id,case)
                click(l.open)
                assert(#actions==2 and actions[2][1]=='openItems' and actions[2][2].uid==other.id,case)
                V.startPad()
                V.handlePad('right')
                assert(V.padOwner().nav.focus.padHint=='openItems',case)
                V.handlePad('accept')
                assert(#actions==3 and actions[3][1]=='openItems' and actions[3][2].uid==other.id,case)
                V.handlePad('left')
                assert(V.padOwner().nav.focus.padRow.key=='row:'..other.id,case)
                assert(m.completed and not other.completed and not V.confirming(),case)
            end)
        """)

    def test_newly_added_and_saved_builds_use_the_same_individual_by_pad_or_mouse(self):
        self.run_widgets(r"""
            local completed=require('completed_view')
            local editor=require('build_view')
            local saved={species=m.kind,focus=6,size='S',skills={'wisdom'}}
            db.species.matter={rank='A',name='Matter',catalogId='おどるほうせき'}
            db.species.bird={rank='G',name='Bird',catalogId='ピッキー'}
            db.species.mystery={rank='S',name='Mystery',catalogId='ダークドレアム'}
            db.skills.wisdom={name='Wisdom'}
            db.maxPoints={wisdom=100}
            m.skills={{id='wisdom',points=45}}
            m.parents,m.grandparents={'gold','matter'},{'gold','bird','matter','mystery'}
            m.favorite,m.personality=true,'冷静'
            local raw={monsters={m}}
            local function used(n,slot)
                assert(#actions==n and actions[n][1]=='openItems' and actions[n][2].uid==m.id
                    and actions[n][2].slot==slot,case..' wrong target '..n)
            end
            cases(function()
                local justAdded=completed.model(raw,{[m.id]={}},db,{},m.id)
                justAdded.justAdded=true
                show(justAdded)
                click(l.open)
                used(1)
                V.startPad()
                V.handlePad('right')
                assert(V.padOwner().nav.focus.padHint=='openItems',case)
                V.handlePad('accept')
                used(2)
                V.close()
                local builds={[2]=saved}
                local report,p=require('build_planner').report(builds,raw,db,nil,{buildMaxPlus=true})
                local model=editor.model({slot=2},raw,db,{},builds,report,p)
                show(model)
                assert(V.selectedId()==2 and model.rows[2].card.uid==m.id,case)
                click(l.open)
                used(3,2)
                V.startPad()
                for _,key in ipairs({'right','right','right','left'}) do V.handlePad(key) end
                local focused=V.padOwner().nav.focus
                assert(focused.padHint=='openItems',case..' unexpected focus '..tostring(focused.padHint))
                V.handlePad('accept')
                used(4,2)
            end)
        """)

    def test_complete_inventory_clicks_dispatch_only_the_selected_item(self):
        self.run_widgets(r"""
            cases(function()
                local model=items.model(m,db,bag,{})
                assert(#model.rows==29,case)
                local ui=show(model)
                assert(ui.detailScroll and ui.detailBox,case)
                local seen={}
                for _,row in ipairs(model.rows) do
                    local key=row.id
                    assert(bag[key] and not seen[key],case..' '..key)
                    seen[key]=true
                    if not V.padOwner().nav.keys['row:'..key] then assert(V.navigate('page')) end
                    local button=assert(V.padOwner().nav.keys['row:'..key],case..' '..key)[1]
                    press(button.w)
                    assert(V.selectedId()==key,case..' '..key..' selected '..tostring(V.selectedId()))
                    local info=assert(P.selected(V.padOwner().state))
                    assert(pick('TextBlock',info.comparison) and pick('TextBlock',info.heading),case)
                    local use=info.detailActions[1]
                    assert(use.id=='itemUse' and pick('Button',use.label),case..' '..key)
                    local old=#actions
                    click(use.label)
                    if key=='S' or key=='普通' then
                        assert(use.disabled and #actions==old,case..' '..key)
                    else
                        assert(#actions==old+1 and actions[#actions][1]=='itemUse' and
                            actions[#actions][2]==key,case..' '..key)
                    end
                end
                for key in pairs(bag) do assert(seen[key],case..' '..key) end
                click(l.back)
                assert(#actions==28 and actions[28][1]=='itemBack',case)
            end)
        """)

    def test_capped_stat_does_not_offer_either_seed_size(self):
        self.run_widgets(r"""
            m.parents,m.grandparents={},{}
            local g=require('build_growth').project(m,db)
            local cap=assert(g.rows[6].cap)
            m.baseStats[6]=cap+5
            local model=items.model(m,db,{seed6=3,super6=1},{})
            assert(#model.rows==2)
            for _,row in ipairs(model.rows) do
                assert(row.detailActions[1].disabled)
                assert(row.sections[2].text:find(cap..' / '..cap,1,true))
            end
            m.baseStats[6]=cap-1
            model=items.model(m,db,{seed6=1},{})
            assert(not model.rows[1].detailActions[1].disabled)
        """)

    def test_controller_use_and_return_preserve_the_individual_and_selection(self):
        self.run_widgets(r"""
            cases(function()
                local ui=show(items.model(m,db,{L=2,['冷静']=1,seed6=7},{},'冷静'))
                V.startPad()
                assert(V.selectedId()=='冷静',case..' focus '..tostring(V.selectedId()))
                local target=assert(ui.nav.keys['row:冷静'])[1]
                assert(ui.nav.focus==target,case..' controller did not start on selected row')
                V.handlePad('right')
                local b=V.padOwner().nav.focus
                assert(b.padHint=='itemUse' and V.selectedId()=='冷静',
                    case..' cannot reach use for the selected row, focus '..tostring(b.padRow.key))
                V.handlePad('left')
                assert(V.padOwner().nav.focus==target and #actions==0,case)
                V.handlePad('right')
                V.handlePad('accept')
                assert(#actions==1 and actions[1][1]=='itemUse' and actions[1][2]=='冷静',case)
                walk('footer')
                V.handlePad('accept')
                assert(#actions==2 and actions[2][1]=='itemBack',case)
            end)
        """)

    def test_facet_counts_and_size_conflicts_do_not_block_other_items(self):
        self.run_widgets(r"""
            cases(function()
                for _,status in ipairs({'party','reserve'}) do
                    m[status]=true
                    local model=items.model(m,db,bag,{})
                    show(model)
                    for i,expected in ipairs({29,2,13,14}) do
                        if i>1 then click(model.facets[i].label) end
                        local s=V.padOwner().state
                        local rows,_,count=P.page(s)
                        assert(s.facet==model.facets[i].id and count==expected,case..' '..s.facet..' '..tostring(count))
                        assert(#rows>0,case)
                        if i==2 then
                            if not V.padOwner().nav.keys['row:L'] then assert(V.navigate('page')) end
                            press(V.padOwner().nav.keys['row:L'][1].w)
                            local row=P.selected(V.padOwner().state)
                            assert(row.id=='L' and row.detailActions[1].disabled,case)
                            assert(pick('TextBlock',l.unsafe),case)
                            local n=#actions
                            click(row.detailActions[1].label)
                            assert(#actions==n,case)
                        elseif i==4 then
                            local row=P.selected(s)
                            local n=#actions
                            click(row.detailActions[1].label)
                            assert(#actions==n+1 and actions[#actions][1]=='itemUse' and
                                actions[#actions][2]==row.id,case)
                        end
                    end
                    m[status]=nil
                    V.close()
                end
            end)
        """)

    def test_empty_inventory_and_depleted_rows_never_fire_use(self):
        self.run_widgets(r"""
            cases(function()
                local model=items.model(m,db,{},{})
                local ui=show(model)
                assert(#model.rows==0 and not V.selectedId() and not ui.nav.keys.completionLock,case)
                assert(pick('TextBlock',model.emptyText) and model.emptyText:find(l.empty,1,true),case)
                V.startPad()
                walk('footer'); V.handlePad('accept')
                assert(#actions==1 and actions[1][1]=='itemBack',case)
                local ctx={}
                show(items.model(m,db,{seed6=1},ctx))
                local exhausted=items.model(m,db,{seed6=0},ctx,'seed6',l.done)
                ui=show(exhausted)
                assert(#exhausted.rows==1 and V.selectedId()=='seed6' and pick('TextBlock',l.done),case)
                local use=P.selected(ui.state).detailActions[1]
                assert(use.disabled,case)
                click(use.label)
                assert(#actions==1,case)
                click(l.back)
                assert(#actions==2 and actions[2][1]=='itemBack',case)
            end)
        """)

    def test_seed_choices_work_by_mouse_and_pad_across_languages_and_widths(self):
        self.run_widgets(r"""
            local controls=require('wanted_view').controls
            local seed=require('build_seed_mode')
            local settings=assert(require('synthesis_settings').open(scripts..'/__training_test_new__'):read())
            assert(settings.buildSeedMode=='best')
            cases(function()
                local words=seed.words()
                for i,mode in ipairs({'ignore','best'}) do
                    settings.buildTrain=i==1
                    local model=controls(settings)
                    local choice=model.fields[6]
                    assert(choice.id=='buildSeedMode' and choice.type=='choice',case)
                    assert(choice.label==words[1] and choice.caption==words[5] and choice.help==words[5],case)
                    assert(choice.value==settings.buildSeedMode and choice.value~=mode,case)
                    local key='field:buildSeedMode'
                    local buttons=show(model).nav.keys[key]
                    assert(#buttons==2,case)
                    for j,b in ipairs(buttons) do
                        local label=words[j==1 and 2 or 4]
                        assert(b.enabled~=false and b.label.w.text==label,case..' button '..j)
                        assert(P.buttonWidth(label,74)<=148,case..' button width '..j)
                    end
                    local old=#actions
                    press(buttons[choice.value=='best' and 2 or 1].w)
                    assert(#actions==old,case..' active choice must not write')
                    V.startPad()
                    assert(walk(key)==buttons[1],case)
                    for j=2,i do V.handlePad('right') end
                    assert(V.padOwner().nav.focus==buttons[i],case..' focus '..mode)
                    V.handlePad('accept')
                    assert(#actions==old+1 and actions[#actions][1]=='setSeedMode'
                        and actions[#actions][2]==mode,case..' pad '..mode)
                    press(V.padOwner().nav.keys[key][i].w)
                    assert(#actions==old+2 and actions[#actions][1]=='setSeedMode'
                        and actions[#actions][2]==mode,case..' mouse '..mode)
                    settings.buildSeedMode=mode
                    V.close()
                end
            end)
        """)

    def test_monster_settings_defaults_are_reachable_with_both_inputs(self):
        self.run_widgets(r"""
            local settings=assert(require('synthesis_settings').open(scripts..'/__training_test_new__'):read())
            local controls=require('wanted_view').controls
            cases(function()
                local model=controls(settings)
                local sp,size,nature=table.unpack(model.fields,7,9)
                assert(sp.id=='buildAutoPoints' and sp.caption==l.pointHelp and not sp.section,case)
                assert(size.id=='buildAutoSize' and size.section==l.autoItems and size.caption==l.sizeHelp,case)
                assert(nature.id=='buildAutoNature' and not nature.section and nature.caption==l.natureHelp,case)
                show(model)
                assert(pick('TextBlock',l.autoItems) and pick('TextBlock',l.sizeHelp)
                    and pick('TextBlock',l.natureHelp),case)
                V.startPad()
                for _,pair in ipairs({
                    {'buildMaxPlus','toggleBuildMaxPlus'},{'buildTrain','toggleBuildTrain'},
                    {'buildAutoPoints','toggleAutoPoints'},{'buildAutoSize','toggleAutoSize'},
                    {'buildAutoNature','toggleAutoNature'}}) do
                    local key,action=pair[1],pair[2]
                    assert(settings[key]==true,case..' default '..key)
                    local b=walk('field:'..key)
                    assert(b.enabled~=false and b.label.w.text==locale.t('已开启','On'),case..' '..key)
                    local old=#actions
                    V.handlePad('accept')
                    assert(#actions==old+1 and actions[#actions][1]==action,case..' pad '..key)
                    press(V.padOwner().nav.keys['field:'..key][1].w)
                    assert(#actions==old+2 and actions[#actions][1]==action,case..' mouse '..key)
                    V.startPad()
                end
                assert(walk('field:monsterConsent'),case)
            end)
        """)


if __name__ == "__main__":
    unittest.main()
