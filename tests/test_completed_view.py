"""Exercise completed individuals through the same dispatcher and UMG tree as F6."""
import unittest

import test_batch_review_entry
import test_mouse_panel
import test_field_planner


class CompletedViewTests(unittest.TestCase):
    entry_vm = test_field_planner.FieldPlannerTests.entry_vm

    def room(self):
        vm = test_batch_review_entry.BatchReviewEntryTests.fixture(self, mouse=True)
        vm.execute("""
            identifyPreview()
            local roster=require('roster')
            local raw=roster.snapshot()
            first=raw.monsters[1]
            first.favorite=false
            marks=0
            roster.favoriteBuild=function(r,m)
                assert(r==raw and m==first and m.completed)
                marks=marks+1
                return true
            end
            ui.dispatch('completed')
            assert(ui.confirm and ui.confirm.action.id=='allowMonsters')
            P.confirm(ui,true)
            assert(ui.model.screen=='completed' and ui.model.subtabs[3].active)
            assert(ui.model.subtabs[3].id=='completed' and #P.page(ui)==0)
            P.facet(ui,'add')
            assert(#P.page(ui)==4)
            function press()
                local row=assert(P.selected(ui))
                P.action(ui,row.detailActions[1],row.id)
            end
            function archiveWeakBody(prefs)
                -- A matching pedigree alone cannot pass the default seed check.
                assert(prefs:read().buildSeedMode=='best')
                ui.dispatch('builds')
                assert(not first.completed and not first.completionToken and marks==0)
                -- A previous graduate must survive a later change of seed policy.
                assert(prefs:setSeedMode('ignore',prefs:read().generation))
                ui.dispatch('builds')
                local token=assert(first.completionToken)
                assert(prefs:setSeedMode('best',prefs:read().generation))
                ui.dispatch('builds')
                assert(first.completionToken==token and first.completed and first.favorite and marks==1)
            end
        """)
        return vm

    def test_fresh_build_preserves_the_archived_individual(self):
        self.room().execute("""
            local db=require('catalog').load()
            db.species.p.catalogId='ゴールデンスライム'
            db.species.p.rank='A'
            db.species.n={catalogId='ピッキー',rank='G',name='N'}
            db.species.q={catalogId='おどるほうせき',rank='G',name='Q'}
            db.species.z={catalogId='ダークドレアム',rank='S',name='Z'}
            first.level,first.plus,first.size,first.personality=100,70,'S','冷静'
            first.parents,first.grandparents={'p','q'},{'p','n','q','z'}
            first.baseStats={10,10,10,10,10,10}
            local prefs=require('synthesis_settings').open()
            local build={species='p',skills={'hp2'},focus=6,size='S'}
            local s=assert(prefs:setBuilds({build},prefs:read().generation,db))
            archiveWeakBody(prefs)
            assert(ui.model.rows[1].canStartFresh and ui.model.rows[1].cells[1].short=='合成达标')
            ui.dispatch('freshBuild',1)
            retrieve()
            assert(started==0)
            ui.dispatch('builds')
            assert(ui.model.rows[1].canStartFresh and not ui.model.rows[1].optimizing)
            assert(ui.model.rows[1].remaining~=0)
            local live=prefs:read()
            assert(live.builds[1].redo[first.completionToken] and live.builds[1].skills[1]=='hp2')
            assert(first.completed and first.favorite and marks==1 and started==0)
            ui.dispatch('builds')
            assert(ui.model.rows[1].canStartFresh)
            ui.dispatch('cancelOptimizeBuild',1)
            assert(prefs:read().builds[1].redo[first.completionToken])
            assert(ui.model.rows[1].canStartFresh and ui.model.rows[1].remaining~=0)
            ui.dispatch('freshBuild',1)
            retrieve()
            assert(started==0)
            ui.dispatch('builds')
            local raw=require('roster').snapshot()
            local other={}
            for k,v in pairs(first) do other[k]=v end
            other.id,other.pairIdentity='fresh','individual-fresh'
            other.completed,other.completionToken=nil,nil
            -- Native snapshots are distinct objects. Do not mutate the
            -- search snapshot that the dispatcher uses for comparison.
            raw=setmetatable({monsters={table.unpack(raw.monsters)}},{__index=raw})
            raw.monsters[#raw.monsters+1]=other
            require('roster').snapshot=function() return raw end
            ui.dispatch('builds')
            -- Matching the talents alone cannot complete an over-budget request.
            assert(not other.completed and first.completed and not other.completionToken)
            other.baseStats={9999,9999,9999,9999,9999,9999}
            ui.dispatch('builds')
            assert(other.completed and first.completed and other.completionToken~=first.completionToken)
            assert(ui.model.rows[1].card.uid==other.id)
            assert(ui.model.rows[1].canStartFresh and not ui.model.rows[1].optimizing and started==0)
            local policy=require('synthesis_settings').policy(prefs:read(),db,{},raw.registered)
            require('parent_policy').bindBuilds(policy,raw.monsters,raw)
            assert(not policy.buildLocks[first.id] and policy.buildLocks[other.id]==1)
            assert(not require('parent_policy').flags(first,policy))
        """)

    def test_add_rescan_cancel_and_remove(self):
        self.room().execute("""
            assert(ui.selected=='a' and not first.completed and marks==0)
            press()
            assert(ui.facet=='done' and #P.page(ui)==1 and ui.selected=='a')
            assert(first.completed and first.favorite and marks==1)
            assert(P.selected(ui).estimate:find('已设为喜爱'))
            ui.dispatch('routeReserves')
            ui.dispatch('completed')
            assert(#P.page(ui)==1 and ui.selected=='a' and marks==1)
            press()
            assert(ui.confirm and ui.confirm.action.id=='completedRemove')
            P.confirm(ui,false)
            assert(first.completed and not ui.confirm)
            press()
            P.confirm(ui,true)
            assert(#P.page(ui)==0 and not first.completed and first.favorite and marks==1)
            assert(started==0)
        """)

    def test_comparison_never_reads_native_inventory_or_retries_a_favourite(self):
        self.room().execute("""
            local raw=require('roster').snapshot()
            local db=require('catalog').load()
            db.species.gold={name='Gold',rank='A',catalogId='ゴールデンスライム'}
            first.kind='gold'
            first.skills={{id='インテリ',points=0},{id='MPアップ3',points=0},{id='MPアップ4',points=0}}
            require('roster').favoriteBuild=function() marks=marks+1; return false end
            ui.dispatch('completed')
            P.facet(ui,'add')
            P.page(ui)
            press()
            local n=snapshots
            assert(first.completed and not first.favorite and marks==1)
            local function compare(cmd)
                local row=P.selected(ui)
                assert(row.id==first.id and row.compareChoices[cmd])
                P.action(ui,row.compareChoices[cmd],row.id)
                return P.selected(ui).comparison
            end
            local before=P.selected(ui).comparison
            assert(compare(3)~=before and compare(1):find('手动选择'))
            assert(compare(2)==before)
            assert(snapshots==n and marks==1 and first.completed and started==0)
        """)

    def test_same_id_replacement_before_click_is_not_marked(self):
        self.room().execute("""
            replaceIdentity('individual')
            press()
            assert(not first.completed and marks==0 and started==0)
        """)

    def test_field_add_protects_first_and_sets_favourite_in_room_without_builds(self):
        test_field_planner.FieldPlannerTests.workspace(self, True).execute("""
            local raw=r.snapshot()
            local m=raw.monsters[1]
            local marks=0
            m.favorite=false
            function r.favoriteBuild(now,which)
                assert(now.nativeRoster and which==m and m.completed)
                marks=marks+1
                return true
            end
            keys[6](); advance()
            fire('completed')
            assert(ui.model.screen=='completed',trace())
            fire('completedAdd',m.id)
            assert(ui.facet=='done' and ui.selected==m.id and marks==0 and m.completed,trace())
            assert(require('mouse_panel').selected(ui).estimate:find('回选亲页'))
            keys[9](); fire('all')
            assert(started==0 and flagsRead==0 and marks==0)
            keys[8](); things.LevelMonsterMating={level}; keys[6](); advance()
            assert(marks==1 and m.completed and m.favorite and started==0,trace())
            assert(not trace():find('index=travel-hit',1,true))
            fire('completed')
            assert(ui.model.screen=='completed' and #require('mouse_panel').page(ui)==1)
        """)

    def test_nine_languages_with_real_widgets_and_controller(self):
        h = test_mouse_panel.MousePanelTests()
        h.setUp()
        h._run_widget_case("""
            local locale=require('synth_locale')
            local W=require('workshop_ui')
            local C=require('completed_view')
            local db={species={gold={name='Gold',rank='A',catalogId='ゴールデンスライム'}},skills={}}
            local monsters={}
            for i=1,50 do
                monsters[i]={id=tostring(i),kind='gold',level=100,plus=70,nickname='Nick'..i,
                    favorite=i==1,completed=i<3 or nil,personality='普通',size='S',
                    baseStats={100,100,100,100,100,1200},skills={{id='インテリ'},{id='MPアップ3'},{id='MPアップ4'}}}
            end
            local window=P.window
            local function check(code,width,height)
                locale.set(code)
                P.window=function(state,_,...) return window(state,{width=width,height=height},...) end
                local records={['1']={},['2']={}}
                local model=W.workspace(C.model({monsters=monsters},records,db,{}))
                local copy=C.words()
                local last
                local function dispatch(id,key) last=id..'/'..tostring(key) end
                assert(V.panel(pc,model,dispatch))
                local ui=V.padOwner()
                assert(ui.detailScroll and ui.detailBox and #ui.nav.keys.subtabs==4)
                assert(ui.state.facet=='done' and ui.state.selected=='1',code)
                assert(#ui.nav.keys.details==3 and #ui.nav.keys.completionLock==2 and ui.nav.keys.completionLock[1].padHint=="openItems")
                local row=P.selected(ui.state)
                assert(pick('TextBlock',row.comparison) and pick('TextBlock',copy[5]),code)
                local growth
                for _,part in ipairs(row.sections) do growth=part.growth or growth end
                assert(growth and #growth.rows==6)
                click(copy[11])
                assert(last=='completedNext/1',code..width..' '..tostring(last))
                click(copy[4])
                assert(V.confirming() and V.backFromConfirmation())
                assert(last=='completedNext/1')
                click(model.facets[2].label)
                ui=V.padOwner()
                assert(ui.state.facet=='add' and ui.state.selected=='3')
                assert(pick('Button',copy[3]) and not pick('Button',copy[4]))
                assert(not pick('Button',copy[11]))
                click(copy[3])
                assert(last=='completedAdd/3',tostring(last))
                click(model.facets[1].label)
                V.startPad()
                for _=1,20 do
                    if V.padOwner().nav.focus.padRow.key=='details' then break end
                    V.handlePad('down')
                end
                assert(V.padOwner().nav.focus.padRow.key=='details',code)
                V.handlePad('right')
                V.handlePad('right')
                local target=V.selectedId()
                assert(target=='1' or target=='2')
                V.handlePad('accept')
                assert(last=='completedNext/'..target,tostring(last))
                V.close()
            end
            for _,code in ipairs({'zh-Hans','zh-Hant','en','ja','ko','de','fr','es','it'}) do
                check(code,760,440)
                check(code,1190,720)
            end
        """)
