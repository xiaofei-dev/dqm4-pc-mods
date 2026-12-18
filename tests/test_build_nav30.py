"""Exercise the workshop's D-pad handler without a game viewport."""
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class BuildNavigationTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            package.loaded['mh.ui']={valid=function(w) return w~=nil and w.alive==true end}
            package.loaded.window_geometry={open=function() return {} end}
            local view=require('search_view')
            local pad=require('pad_focus')
            view.typing=function() return false end
            function menu(key,selected)
                local state={model={screen='builds',key=key,monsterCatalog=true},selected=selected}
                local ui={group={},state=state,padActive=true}
                view.padOwner=function() return ui end
                local function button(hint,disabled)
                    local b={w={alive=true},enabled=not disabled,outline={alive=true,SetBrushColor=function() end}}
                    return pad.add(ui,b,hint)
                end
                pad.row(ui,'row:'..selected)
                local row=button('list')
                row.listItem=true
                ui.nav.focus=row
                local function details() pad.row(ui,'details') end
                local function move(key,expected)
                    assert(view.handlePad(key))
                    assert(ui.nav.focus.padHint==expected,key..' reached '..ui.nav.focus.padHint)
                    assert(ui.state.selected==selected and not ui.state.confirm)
                end
                return button,details,move
            end
        """)

    def test_saved_slot_enters_plan_and_returns_even_when_duplicate_is_disabled(self):
        self.vm.execute("""
            local editor=require('build_view')
            local db={species={gem={name='Gem',rank='A'}},skills={a={name='Talent'}}}
            local item={species='gem',skills={'a'},focus=6,size='S'}
            for _,full in ipairs({true,false}) do
                local builds=full and {item,item,item,item} or {[3]=item}
                local slot=editor.model({slot=3},{monsters={}},db,{},builds).rows[3]
                local button,details,move=menu('builds',3)
                for _,a in ipairs(slot.actions) do button(a.id,a.disabled) end
                details()
                for _,a in ipairs(slot.detailActions) do button(a.id,a.disabled) end
                button('monsterSheet')
                move('right','buildEdit')
                move('right','buildDelete')
                move('right','buildPlan')
                move('right','buildLineage')
                move('right','monsterSheet')
                move('left','buildLineage')
                move('left','buildPlan')
                move('left','buildDelete')
                if not full then move('left','buildCopy') end
                move('left','list')
            end
        """)

    def test_empty_slot_never_reaches_disabled_monster_sheet(self):
        self.vm.execute("""
            local button,details,move=menu('builds',1)
            button('buildEdit')
            details()
            button('buildEdit')
            button('monsterSheet',true)
            move('right','buildEdit')
            move('right','buildEdit')
            move('left','list')
        """)

    def test_team_and_species_keep_their_existing_detail_shortcuts(self):
        self.vm.execute("""
            local button,details,move=menu('builds','team-daily')
            button('member')
            details()
            button('buildApplyTeam')
            button('monsterSheet')
            move('right','buildApplyTeam')
            move('left','list')
            button,details,move=menu('buildSpecies',3)
            button('buildPick',true)
            details()
            button('buildPick',true)
            button('monsterSheet')
            move('right','monsterSheet')
            move('left','list')
        """)

    def test_saved_slot_plan_renders_unowned_species_branches(self):
        self.vm.execute("""
            local db={species={},skills={},maxPoints={}}
            for _,sp in pairs(require('species_recipes').species) do
                db.species[sp[1]]={name=sp[1],rank=sp[3]}
            end
            local raw={registered={},monsters={}}
            local item={species='ゴールデンスライム',skills={'a'},focus=6,size='S'}
            db.skills.a={name='Talent'}
            local report,bound=require('build_planner').report({item},raw,db,nil,{buildMaxPlus=true},true)
            local guide=require('build_tree').guide(raw,db,{},item,1,report[1],bound)
            assert(guide.routeEstimate:match('%d') and guide.routeEstimate==guide.rows[1].estimate)
            local branch=false
            for _,row in ipairs(guide.rows) do
                if row.id:match('^branch%-') then branch=true end
                for i in ipairs(row.cells or {}) do
                    assert(guide.columns[i+1],row.id..' has no column for cell '..i)
                end
            end
            assert(branch,'No species recipe branches to test')
        """)
