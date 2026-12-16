"""Check the widget tree and the actual subject shown on a batch forecast."""
import unittest

import test_build_peak
import test_mouse_panel


class CardLayoutTests(unittest.TestCase):
    def test_batch_uses_its_own_unique_parent_not_an_unrelated_copy(self):
        fixture = test_build_peak.PeakTests()
        fixture.setUp()
        fixture.vm.execute("""
            local p=goldPolicy()
            local editor=require('build_view')
            local wrong=known(mon('05','D','a','b','c'),{'D','Q'},{'D','Q','Z','P'})
            body.parents={'D','P'}
            body.grandparents={}
            local raw={monsters={wrong,body,matter}}
            local pair={a=body.id,b=matter.id,species='D',final=true,required={a=true,b=true,c=true}}
            local report={{status='Testing',detail='Batch',pair=pair}}
            local function slot()
                return editor.model({slot=1},raw,db,index,p.builds,report,p).rows[1]
            end
            local r=slot()
            assert(r.overview.batch and r.card.uid==body.id)
            assert(r.card.score==4 and r.card.goalScore==10 and r.card.plus==70)
            assert(r.card.growth.growth.rows[6].score==4)
            pair.a,pair.b=matter.id,body.id
            assert(slot().card.uid==body.id)
            pair.a=wrong.id
            assert(not slot().card.uid,'two same-kind participants are ambiguous')
        """)

    def test_monsterpedia_selected_and_unselected_use_the_same_square_and_line_boxes(self):
        harness = test_mouse_panel.MousePanelTests()
        harness.setUp()
        harness._run_widget_case("""
            local lang=require('synth_locale')
            local workshop=require('workshop_ui')
            local window=P.window
            function props:SetPadding(v) self.padding=v end
            function props:SetHorizontalAlignment(v) self.align=v end
            local portraits=require('monster_portraits')
            portraits.page=function(U)
                return function(id,size)
                    if not id then return end
                    local image=U.construct('Image')
                    image.species=id
                    return U.sized(image,size,size)
                end
            end
            local function test(code,width,height,facet)
                lang.set(code)
                P.window=function(s,p,...) return window(s,{width=width,height=height},...) end
                local selected=facet=='selected'
                local note=selected and '本批先合成' or '？？？系'
                local screen={screen='wanted',queryable=true,rows={},defaultFacet=facet,
                    facets={{id='selected',label='已选取'},{id='unselected',label='未选取'}},
                    description='test'}
                local id=selected and 'A' or 'B'
                screen.rows[1]={id=id,portraitKind=id,grade=8,rank='S',label='聖なる竜 / 迦樓羅',
                    facets={[facet]=true},familyLabel=note,sections={{label='Info',text=note}},
                    remaining=3,estimate='3',scanned=true}
                local model=workshop.workspace(screen)
                assert(V.panel(pc,model,function() end))
                local entry=assert(V.padOwner().visibleRows[id],code..facet)
                local line=entry.w.children[1]
                assert(line.Slot.padding.Top==0 and line.Slot.padding.Bottom==0)
                local tile=line.children[2]
                assert(tile.width==26 and tile.height==26)
                local image=tile.children[1].children[1]
                assert(image.children[1].species==id and image.width==22 and image.height==22)
                local function check(t,height)
                    assert(t.parent.kind=='ScaleBox' and t.parent.stretch==2 and t.Slot.align==1)
                    local box=t.parent.parent.parent
                    assert(box.kind=='SizeBox' and box.height==height)
                    return box.height+(box.Slot.padding.Bottom or 0)
                end
                local total=check(entry.label.w,16)+check(assert(find(entry.w,'TextBlock',note)),14)
                assert(total+4<=P.goalPitch(model,height),'row exceeds pitch')
                V.close()
            end
            for _,code in ipairs(lang.option('').values) do
                for _,facet in ipairs({'selected','unselected'}) do
                    test(code,760,440,facet)
                    test(code,920,600,facet)
                    test(code,1140,670,facet)
                end
            end
        """)
