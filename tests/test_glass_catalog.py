"""Real preference round trips and the engine-independent Slate brush contract."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class WorkshopRegression(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            P=require('mouse_panel')
            locale=require('synth_locale')
        """)

    def test_valid_edits_flush_before_navigation_and_never_publish_stale_values(self):
        with TemporaryDirectory() as temp:
            self.vm.globals().filename = (Path(temp) / 'rules').as_posix()
            self.vm.execute("""
                local store=require('synthesis_settings').open(filename)
                local function open()
                    local model=require('workshop_ui').settings(assert(store:read()))
                    model.saveRules=function(v)
                        if v.maxPointGap==-1 then v.maxPointGap=nil end
                        return store:filters(v)
                    end
                    return P.bind(nil,model,function() error('autosave dispatched a menu action') end)
                end
                local s=open()
                assert(s.draft.minLevel==30 and s.draft.maxPlus==50 and s.draft.maxPointGap==100)
                assert(not s.draft.onlyTwoSkills and s.draft.protectFavorite and s.draft.protectTeam and s.draft.allowMaxPlus==false)
                assert(P.saveRules(s,0,true))
                assert(s.model.generation==0)
                s.draft.maxPointGap=-1
                assert(P.saveRules(s,0,true))
                local generation=s.model.generation
                assert(generation==1 and store:read().maxPointGap==nil)
                for _,code in ipairs(locale.option('').values) do
                    locale.set(code)
                    s.draft.maxPointGap=locale.t('不限','Any')
                    assert(P.saveRules(s,1,true))
                    assert(store:read().generation==generation)
                end
                s.draft.minLevel='3'
                assert(not P.saveRules(s,2,false))
                assert(not P.saveRules(s,3,false) and s.saveError)
                assert(store:read().generation==generation)
                s.draft.minLevel='31'
                assert(not P.saveRules(s,4,false))
                s.draft.maxPlus='18'
                assert(not P.saveRules(s,4.1,false))
                s=P.bind(s,open().model,function() end)
                assert(s.draft.maxPlus=='18' and not P.saveRules(s,4.11,false))
                assert(not P.saveRules(s,4.3,false))
                assert(P.saveRules(s,4.5,false))
                assert(P.saveRules(s,4.6,true) and store:read().generation==generation+1)
                s.draft.onlyTwoSkills=true
                s.draft.protectFavorite=false
                s.draft.maxPointGap='90'
                require('priority_view').adjust(s,'lower',s.priorityOrder[1])
                assert(P.saveRules(s,5,true))
                local new=open()
                assert(new.draft.maxPlus==18 and new.draft.minLevel==31 and new.draft.maxPointGap==90)
                assert(new.draft.onlyTwoSkills and not new.draft.protectFavorite and new.draft.protectTeam)
                assert(s.priorityOrder[1]==new.priorityOrder[1])
                assert(new.model.generation==generation+2)
                new.draft.protectTeam=false
                assert(P.saveRules(new,6,true))
                s.draft.maxPlus=19
                assert(not P.saveRules(s,7,true) and s.saveError)
                assert(store:read().maxPlus==18 and store:read().protectTeam==false)
                local current=P.bind(s,open().model,function() end)
                assert(current.draft.maxPlus==18 and current.draft.protectTeam==false)
            """)

    def test_recovery_scope_survives_rules_autosave_and_back(self):
        import test_batch_review_entry
        for action in ('back','tabPreview','f8','applySettings'):
            vm = test_batch_review_entry.BatchReviewEntryTests.fixture(self, mouse=True)
            vm.globals().exitMode = action
            vm.execute("""
                recoveryEnabled=true
                local before=require('synthesis_settings').open():read().generation
                keys[5](); keys[6](); retrieve()
                assert(#action('all').reviewRows==1)
                ui.dispatch('settings')
                assert(ui.model.saveRules)
                require('search_view').flushRules=function() return P.saveRules(ui,0,true) end
                ui.draft.maxPlus='37'
                if exitMode=='f8' then keys[8]() else ui.dispatch(exitMode) end
                retrieve()
                local saved=require('synthesis_settings').open():read()
                assert(saved.maxPlus==37 and saved.generation==before+1)
                assert(ui.model.screen=='preview' and not ui.confirm and started==0)
                local rows=action('all').reviewRows
                assert(#rows==1 and rows[1].a=='c' and #backupCalls==0)
            """)

    def test_brush_roles_hover_press_cache_and_fallback(self):
        self.vm.execute("""
            local skin=require('panel_skin')
            assert(skin.beginWindow({COLLAPSED=1,tree={},valid=function(w) return w~=nil end,construct=function()
                return {SetVisibility=function() end,SetBrushFromTexture=function(self,t) self.texture=t end,
                    AddChildToVerticalBox=function(self,child) self[#self+1]=child; return {} end}
            end}))
            local imported=0
            function StaticFindObject()
                return {IsValid=function() return true end,ImportFileAsTexture2D=function(_,pc,path)
                    local file=assert(io.open(path,'rb'))
                    assert(file:read(4)==string.char(137)..'PNG')
                    file:close()
                    imported=imported+1
                    return {name=path,IsValid=function() return true end}
                end}
            end
            local function brush() return {OutlineSettings={}} end
            local button={WidgetStyle={Normal=brush(),Pressed=brush(),Hovered=brush(),Disabled=brush()},
                SetStyle=function() end,SetBackgroundColor=function() end}
            local frame={Background=brush(),SetBrush=function() end,SetBrushColor=function() end}
            assert(skin.frame({},frame) and frame.Background.OutlineSettings.CornerRadii.X==19)
            for _,role in ipairs({'primary','selected','button','quiet','rowSelected','even','odd','tab','step'}) do
                assert(skin.button({},button,role))
                local b=button.WidgetStyle.Normal
                local old=b.TintColor.SpecifiedColor.R
                assert(b.ResourceObject and b.DrawAs==4 and b.Margin.Top==0)
                assert(skin.button({},button,role,'hovered') and b.TintColor.SpecifiedColor.R>old)
                assert(skin.button({},button,role,'pressed') and b.TintColor.SpecifiedColor.R<old)
            end
            assert(imported==6) -- frame, gold CTA, mint active, idle, selected row and plain row
            skin.reset()
            StaticFindObject=nil
            assert(not skin.frame({},frame) and not skin.button({},button,'tab'))
        """)

    def test_all_workshop_labels_available_in_each_language(self):
        self.vm.execute("""
            local tr=require('synth_translations')
            for _,key in ipairs({'Missing','All ranks','Goal pool %d/8','Back to list','Empty slot',
                'Uncollected','Autosaved','Saving…'}) do
                assert(#tr[key]==6,key)
                for _,v in ipairs(tr[key]) do assert(v~='' and utf8.len(v)) end
            end
        """)
