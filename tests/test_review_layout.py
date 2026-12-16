import unittest

import test_mouse_panel


class ReviewLayoutTests(unittest.TestCase):
    def test_net_columns_and_reserve_uses_share_one_layout(self):
        host = test_mouse_panel.MousePanelTests()
        host.setUp()
        host._run_widget_case("""
            local locale=require('synth_locale')
            local workshop=require('workshop_ui')
            local window=P.window
            local function parent(id,tree)
                return {id=id,kind='m',skills={{id=tree,points=0}}}
            end
            local a,b=parent('a','a'),parent('b','b')
            local search={db={skills={a={name='A1'},b={name='B1'},c={name='C1'}},
                species={m={name='Ranch'}},maxPoints={a=100,b=150,c=200}},
                raw={monsters={a,b},registered={m=true}},byId={a=a,b=b}}
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local tr=locale.t
                for _,size in ipairs({{760,440},{1140,700}}) do
                    P.window=function(state,preferred,...)
                        return window(state,{width=size[1],height=size[2]},...)
                    end
                    local widths
                    for _,case in ipairs({
                        {{'a'},true,false}, {{'a','c'},true,true},
                        {{'a','b','c'},false,true}, {{'a','b'},false,false}
                    }) do
                        for _,reserved in ipairs(case[2] and {true,false} or {false}) do
                            local rows={{a='a',b='b',name='Child',species='m',rank=1,skills=case[1],
                                xReserveLoss=reserved and {b=1} or nil}}
                            local action=assert(workshop.batchConfirmation(search,rows))
                            local approved=0
                            assert(V.panel(pc,workshop.workspace({screen='preview',rows={},actions={action}}),
                                function(id) if id=='all' then approved=approved+1 end end))
                            assert(V.reviewBatch() and V.confirming())
                            local ui=V.padOwner()
                            local keys=ui.nav.keys
                            assert(ui.nav.focus==keys.confirm[1],code)
                            local left=ui.reviewScrolls.decreases.parent
                            local right=ui.reviewScrolls.increases.parent
                            assert(left.parent==right.parent and left.parent.children[1]==left and
                                left.parent.children[3]==right,code)
                            assert(left.Slot.size.Value==1 and right.Slot.size.Value==1,code)
                            for _,b in ipairs(keys.reviewTabs) do
                                assert(b.w.parent.height==27 and b.w.parent.Slot.verticalAlignment==2,code)
                            end
                            local w=keys.confirm[1].w.parent.width..'/'..keys.confirm[2].w.parent.width
                            assert(not widths or widths==w,code..' shifting actions')
                            widths=w
                            if not case[2] then assert(find(left,'TextBlock',tr('本批没有净减少的技能。','No net talent losses in this batch.')),code) end
                            if not case[3] then assert(find(right,'TextBlock',tr('本批没有净新增的技能。','No net talent gains in this batch.')),code) end
                            if reserved then
                                local pin=action.reviewSummary.reserveTitle
                                assert(pin and pick('TextBlock',pin) and not find(ui.summaryScroll,'TextBlock',pin),code)
                                assert(action.reviewSummary.reserveDetails[1]:find('B1 −1',1,true),code)
                                click('B1')
                                assert(pick('TextBlock',pin) and V.handlePad('back'))
                                click(P.costFilters()[4].label)
                                assert(pick('TextBlock',pin) and not pick('Button','B1'),code)
                                assert(pick('TextBlock',tr('此档位没有变化的技能。','No changes at this SP threshold.')),code)
                                click(tr('子代种族明细','Offspring by species'))
                                assert(pick('TextBlock',pin) and V.padOwner().reviewScrolls.offspring,code)
                            end
                            assert(V.handlePad('back') and not V.confirming() and approved==0,code)
                            V.close()
                        end
                    end
                end
            end
        """)

    def test_batch_tabs_warnings_and_controls_in_all_locales(self):
        host = test_mouse_panel.MousePanelTests()
        host.setUp()
        host._run_widget_case("""
            local locale=require('synth_locale')
            local workshop=require('workshop_ui')
            local window=P.window
            local function rowWidth(group,gap)
                local n=0
                for _,b in ipairs(group) do
                    n=n+assert(b.w.parent.width)+gap
                    assert(find(b.w,'ScaleBox'),'missing fit constraint')
                end
                return n
            end
            for _,code in ipairs(locale.option('Options').values) do
                locale.set(code)
                local tr=locale.t
                for _,size in ipairs({{760,440},{920,560},{1140,700}}) do
                    P.window=function(state,preferred,...)
                        return window(state,{width=size[1],height=size[2]},...)
                    end
                    local batch={id='all',label='Review',confirmTitle='Batch',destructive=true,
                        confirmText='Check pairs',confirmLabel=string.rep('Confirm ',10),cancelLabel=string.rep('Back ',12),
                        reviewRows={{}},offspring={total=1,newKinds=1,unidentified=0,kinds={{name='Species',count=1}}},
                        reviewSummary={onlineWarning='Warning',points=3,warning='Backup',autoBackup=true,highlights='',training=''},
                        skillChanges={decreases={},increases={{id='z',name='Z',count=1,cap=200,added=1,
                            removed=0,stockBefore=999,stockAfter=1000,contributions={}}}}}
                    local approvals=0
                    assert(V.panel(pc,workshop.workspace({screen='preview',rows={},actions={batch}}),
                        function(id) if id=='all' then approvals=approvals+1 end end))
                    assert(V.reviewBatch() and V.confirming())
                    local ui=V.padOwner()
                    local keys=ui.nav.keys
                    assert(ui.nav.focus==keys.confirm[1],code..' must default to cancel')
                    assert(rowWidth(keys.confirm,5)<=ui.width-32,code..' confirmation overflow')
                    assert(rowWidth(keys.reviewCost,3)<=ui.width-84,code..' SP filter overflow')
                    assert(rowWidth(keys.reviewTabs,3)<=(ui.width-90)/2+6,code..' warning crowded out')
                    local height=assert(ui.summaryScroll.parent.height)
                    ui.summaryScroll:SetScrollOffset(17)
                    click(tr('子代种族明细','Offspring by species'))
                    assert(V.padOwner().summaryScroll.parent.height==height and pick('TextBlock','Warning'))
                    assert(V.padOwner().summaryScroll:GetScrollOffset()==17)
                    local row=assert(pick('TextBlock','Species')).parent
                    local tile=row.children[1]
                    assert(tile.width==tile.height and tile.width==(ui.height<530 and 24 or 30),code..' missing portrait slot')
                    click(tr('技能变化','Talent changes'))
                    click('Z')
                    assert(rowWidth(V.padOwner().nav.keys.totals,4)<=ui.width-32)
                    assert(V.handlePad('back') and V.confirming())
                    assert(V.padOwner().nav.focus==V.padOwner().nav.keys.confirm[1])
                    assert(V.handlePad('back') and not V.confirming() and approvals==0)
                    V.close()
                end
            end
        """)
