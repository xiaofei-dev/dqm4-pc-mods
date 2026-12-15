"""Verify hover text against the real planner models without loading a game."""
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class HoverCopyTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            L=require('synth_locale')
            H=require('hover_copy')
            function has(text,s) return text:find(s,1,true)~=nil end
            db={skills={},species={p={name='Parent'}},maxPoints={},
                evolutions={one='two',two='three'},recipeGroups={finish={{'one','two'},{'one','ice'}}}}
            for id,label in pairs({one='Wisdom I',two='Wisdom II',three='Wisdom III',
                ice='Frost',finish='Fusion tree'}) do
                db.skills[id]={name=label}
                db.maxPoints[id]=id=='finish' and 200 or 100
            end
            idx=assert(require('upgrade_plan').new(db))
            policy={quotasPaused=true,thresholds={},configuredThresholds={three=4,finish=2}}
            stock={one=2,two=5,three=1,ice=8}
            ctx=H.prepare(db,idx,stock,policy)
        """)

    def test_all_nine_locales_use_the_selected_catalog_and_localized_status(self):
        self.vm.execute("""
            local catalogs=require('local_names_world')
            local key='火の心'
            local intros={}
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                local names=code=='en' and require('local_names_en') or
                    code=='zh-Hans' and require('local_names') or catalogs[code]
                db.skills.finish.name=assert(names.skills[key])
                local tip=assert(H.skill(db,'finish',ctx))
                assert(tip.title==names.skills[key] and has(tip.text,'200 SP'),code)
                assert(has(tip.text,L.t('持有','Owned')..' 0'),code)
                assert(has(tip.text,L.t('预留','Minimum')..' 2'),code)
                assert(has(tip.text,L.t('预留已暂停。','Reserves are paused.')),code)
                assert(has(tip.text,'Wisdom I + Frost → '..tip.title),code)
                assert(utf8.len(tip.text) and not has(tip.text,utf8.char(0xfffd)),code)
                assert(not intros[tip.text],code)
                intros[tip.text]=true
            end
        """)

    def test_coop_minimum_copy_matches_editor_hover_pause_and_manual_override(self):
        self.vm.execute("""
            local view=require('reserve_view')
            local p={suggested={finish=50},thresholds={finish=50},configuredThresholds={finish=50},
                coopRare={finish=true},reserveDetails={finish={coopRare=true,team={coop=1}}}}
            local items={{id='finish',name='Fusion tree'}}
            local raw={monsters={{id='a',skills={{id='finish'}}}}}
            local function status()
                local row=assert(view.list(items,raw,p).rows[1])
                local tip=H.skill(db,'finish',H.prepare(db,idx,{finish=1},p),row)
                return row.sections[1].text,tip.text,row.sections[#row.sections].text
            end
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                p.quotasPaused,p.configuredThresholds.finish=false,50
                local text,tip,reason=status()
                assert(has(text,'X') and not has(text,'49'),code)
                assert(has(tip,'X') and has(tip,'50'),code)
                assert(has(reason,'50') and not has(reason,'49'),code)
                local edit=view.editor('finish','Fusion tree',99,50,false,true)
                assert(has(edit.description,'50') and has(edit.description,'0'),code)
                assert(edit.fields[1].value==99 and edit.fields[1].max==99,code)
                assert(edit.description~=view.editor('finish','Fusion tree',99,50,false).description,code)
                p.configuredThresholds.finish=2
                text,tip=status()
                assert(has(text,'X') and has(text,'2') and has(tip,'X'),code)
                p.quotasPaused=true
                text,tip=status()
                assert(not has(text,'X') and not has(tip,'X'),code)
                assert(has(tip,L.t('预留已暂停。','Reserves are paused.')),code)
                p.quotasPaused,p.configuredThresholds.finish=false,nil
                text,tip=status()
                assert(not has(text,'X') and not has(tip,'X'),code)
            end
        """)

    def test_shared_minimum_keeps_exact_tier_inventory_in_all_nine_languages(self):
        self.vm.execute("""
            local view=require('reserve_view')
            -- Remove the alternative fusion uses of Wisdom I and II for this linear route.
            db.recipeGroups={}
            local idx=assert(require('upgrade_plan').new(db))
            local p={family={one='three',two='three',three='three'},families={three={'one','two','three'}},
                suggested={three=50},configuredThresholds={three=50},coopRare={three=true},
                reserveDetails={three={coopRare=true}}}
            local raw={monsters={}}
            for id,n in pairs(stock) do
                for i=1,n do table.insert(raw.monsters,{id=id..i,skills={{id=id}}}) end
            end
            local items={{id='one',name='Wisdom I'},{id='two',name='Wisdom II'},{id='three',name='Wisdom III'}}
            local c=H.prepare(db,idx,stock,p)
            local empty=H.prepare(db,idx,nil,p)
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                local list=view.list(items,raw,p,idx)
                local row=assert(list.rows[1])
                assert(#list.rows==1 and row.stageHeld==1 and row.held==8 and row.quota==50,code)
                assert(row.facets.owned and not row.facets.missing and row.facets.reserved,code)
                local edit=view.editor('three',row.label,45,50,false,true,true)
                assert(edit.fields[1].label==L.t('全线最低份数','Minimum across tiers'),code)
                assert(has(edit.description,'50') and edit.fields[1].value==45,code)
                local total=L.t('全线持有','Line total')
                local limit=L.t('全线预留','Line minimum')
                for id,held in pairs({one=2,two=5,three=1}) do
                    local tip=H.skill(db,id,c).text
                    assert(has(tip,L.t('持有','Owned')..' '..held),code)
                    assert(has(tip,total..' 8') and has(tip,limit..' 50') and has(tip,'X'),code)
                end
                assert(has(H.skill(db,'three',empty,row).text,total..' 8'),code)
                assert(not has(H.skill(db,'one',empty).text,total),code)
                assert(not has(H.skill(db,'ice',c).text,limit),code)
            end
        """)

    def test_native_alternatives_are_examples_not_cartesian_product_or_duplicate_donors(self):
        self.vm.execute("""
            local tip=H.skill(db,'two',ctx)
            assert(tip.title=='Wisdom II' and has(tip.text,'Evolves from  Wisdom I'))
            assert(has(tip.text,'Evolves into  Wisdom III'))
            -- Selecting Wisdom I and II together makes the game choose I first.
            -- Only Frost can satisfy the second group while actually using II.
            assert(has(tip.text,'Wisdom II + Frost → Fusion tree'),tip.text)
            assert(not has(tip.text,'Wisdom II + Wisdom I'))
            local overlap={recipes={groups={finish={{'one','two'},{'one'}}}}}
            local unknown=H.prepare(db,overlap)
            assert(not has(H.skill(db,'finish',unknown).text,'Fusion example'))
            assert(not has(H.skill(db,'two',unknown).text,'Fusion tree'))
            local legacy={recipes={special={['two'..string.char(0)..'ice']={'finish'}}}}
            assert(has(H.skill(db,'ice',H.prepare(db,legacy)).text,'Wisdom II + Frost → Fusion tree'))
        """)

    def test_existing_goals_reserves_and_batch_review_use_matching_counts(self):
        self.vm.execute("""
            local ui=require('workshop_ui')
            local goals=require('goal_view')
            local reserves=require('reserve_view')
            local parents=require('parent_policy')
            local raw={monsters={}}
            for i,tree in ipairs({'one','ice'}) do
                raw.monsters[i]={id=i,kind='p',level=30,plus=0,skills={{id=tree,points=100}}}
            end
            local items=require('goal_planner').targets(idx,db)
            local picker={items=items,copies=1,cursor=1}
            local model=goals.build(picker,raw,db,idx)
            local own=H.prepare(db,idx,parents.stock(raw.monsters),policy)
            for _,row in ipairs(model.rows) do
                local tip=assert(H.skill(db,row.id,own,row))
                assert(tip.title==row.label and has(tip.text,row.cap..' SP'))
            end
            for _,row in ipairs(reserves.list(items,raw,policy,idx).rows) do
                local tip=assert(H.skill(db,row.id,ctx,row))
                assert(has(tip.text,'Owned '..row.held) and has(tip.text,'Minimum '..row.quota))
            end
            local search={db=db,index=idx,raw=raw,byId=raw.monsters}
            local pair={a=1,b=2,skills={'finish'},upgrades={'finish'},combinations={'finish'}}
            local changes=assert(ui.batchConfirmation(search,{pair})).skillChanges
            local before=changes.increases[1]
            assert(before.stockBefore==0 and before.stockAfter==1)
            assert(has(H.skill(db,before.id,ctx,before).text,'Owned 0'))
            for _,loss in ipairs(changes.decreases) do
                assert(has(H.skill(db,loss.id,ctx,loss).text,'Owned 1'))
            end
        """)

    def test_unknown_values_never_turn_into_guesses_or_malformed_recipe_fragments(self):
        self.vm.execute("""
            assert(not H.skill(nil,'one'))
            assert(not H.skill(db,'@cleanup',ctx))
            assert(not H.skill(db,'missing',ctx))
            local partial={skills={a={name='Known'},b={name='#22327'},c={name=utf8.char(0xfffd)}}}
            local sparse=H.prepare(partial,{recipes={groups={a={{'b'},{'c'}}}}})
            assert(not H.skill(partial,'a',sparse))
            assert(not H.skill(partial,'b',sparse,{cap=100}))
            assert(not H.skill(partial,'c',sparse,{held=5}))
            assert(not H.skill(partial,'a',sparse,{cap=0,quota=-2,held=0.5}))
            assert(H.skill(partial,'a',sparse,{cap=140}).text=='Mastery 140 SP')
            assert(not H.skill(partial,'a',ctx,{id='other',quota=99}))
            local only=H.skill(db,'one')
            assert(only.text=='Mastery 100 SP')
        """)

    def test_index_is_reused_without_rescanning_recipes_or_leaking_past_inventory(self):
        self.vm.execute("""
            local function noScan() error('unexpected second scan') end
            for _,map in ipairs({idx.recipes.nextSkills,idx.recipes.special,idx.recipes.groups}) do
                setmetatable(map,{__pairs=noScan})
            end
            local empty=H.prepare(db,idx,{}, {thresholds={}})
            assert(has(H.skill(db,'two',ctx).text,'Owned 5'))
            assert(has(H.skill(db,'two',empty).text,'Owned 0'))
            assert(has(H.skill(db,'three',ctx).text,'Minimum 4'))
            assert(not has(H.skill(db,'three',empty).text,'paused'))
            assert(not has(H.skill(db,'two',H.prepare(db,idx)).text,'Owned'))
        """)


if __name__ == "__main__":
    unittest.main()
