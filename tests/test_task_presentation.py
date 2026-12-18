"""Exercise the same rendered field actions in the HUD and the F6 checklist."""
import unittest

import test_build_fallback
import test_scout_overlay
import test_task_ownership


def render(vm):
    vm.execute(test_scout_overlay.HOST)
    vm.execute("""
        field=require('field_planner')
        tracker=require('scout_tracker')
        function views(roster)
            local rows=tracker.remaining(roster,false,true)
            local card=field.status(rows)
            local sections={}
            for i,s in ipairs(card.sections) do sections[i]=s.label.."|"..s.text end
            assert(hud.show(pc,tracker.remaining(roster,false)))
            local brief=texts()
            assert(brief:find("任务清单",1,true))
            return table.concat(sections,"|"),brief
        end
        function both(all,brief,...)
            for _,key in ipairs({...}) do
                assert(all:find(key,1,true),all.." missing "..key)
                assert(brief:find(key,1,true),brief.." missing "..key)
            end
        end
    """)


class TaskPresentation(unittest.TestCase):
    def test_rejected_direct_keeps_the_trainee_id_and_checked_step_in_both_views(self):
        case = test_build_fallback.BuildFallbackTests()
        self.addCleanup(case.doCleanups)
        case.setUp()
        render(case.vm)
        case.vm.execute("""
            db.species[gold].name,db.species[young].name="黄金史莱姆","宝箱怪"
            local base=native
            function native(x,y,c)
                local old=omit
                if x=="2" or y=="2" then omit="a" end
                local result=base(x,y,c)
                omit=old
                return result
            end
            function offer(a,b)
                local k=a<b and a..b or b..a
                if k=="12" or party[3].level==100 and k=="13" then return {gold} end
                return {}
            end
            for _,level in ipairs({60,100}) do
                party[3].level=level
                if level==60 then party[3].size,party[3].personality="L","積極的" end
                cache={}
                for pass=1,2 do
                    local rows,s=scan(party,{b},p)
                    local view={search=s,rows=rows,scope=s.preparedScope,actionable=true,autoBackup=true}
                    tracker.remember(view,ui.preview(view,"Tab",false),false)
                    local f,h=views(s.raw)
                    both(f,h,"槽位 1","宝箱怪 · ID 3","配方 ·","ID 1")
                    -- A compact recipe may wrap before the second parent's ID.
                    assert(f:find("黄金史莱姆 · ID 1",1,true),f)
                    assert(h:find("黄金史莱姆 · ID 1",1,true) or h:find("黄金史莱姆|ID 1",1,true),h)
                    for _,v in ipairs({f,h}) do
                        assert(v:find("ID 3",1,true)<v:find("ID 1",1,true),v)
                        assert(not v:find("ID 2",1,true),v)
                    end
                    if level==60 then
                        both(f,h,"需要练级","当前 Lv.60 → 目标 Lv.100")
                        assert(#rows==0 and not f:find("可合成"))
                    else
                        both(f,h,"可合成")
                        assert(#rows==1 and f:find("技能 · ",1,true),f)
                    end
                end
            end
        """)

    def test_two_slots_progress_from_scout_to_train_to_review(self):
        case = test_task_ownership.TaskOwnership()
        case.setUp()
        render(case.vm)
        case.vm.execute("""
            local other=double()
            plan(other)
            local f,h=views(raw)
            both(f,h,"钢铁甲龟","× 2","槽位 1","槽位 2","原木地区","L · 积极")
            assert(not f:find("× 1") and not h:find("× 1"))
            weak.level=35
            plan(other,weak)
            f,h=views(raw)
            both(f,h,"需要练级","钢铁甲龟 · ID 003","槽位 1","槽位 2","× 1","原木地区")
            strong.level,strong.personality=15,"積極的"
            plan(other,weak,strong)
            f,h=views(raw)
            both(f,h,"ID 003","ID 004","Lv.35","Lv.15","槽位 1","槽位 2")
            assert(not f:find("捕获") and not h:find("捕获"))
            weak.level,strong.level=100,100
            plan(other,weak,strong)
            f,h=views(raw)
            both(f,h,"合成核对","槽位 1","槽位 2","ID 005","ID 001")
            assert(not f:find("可合成") and not h:find("可合成"))
            body.party,body.reserve,body.favorite=false,false,false
            for _,party in ipairs({true,false}) do
                p.protectTeam,p.protectFavorite=true,true
                p.builds[2]=nil
                strong.party,strong.reserve,strong.favorite=party,false,not party
                plan(strong)
                f,h=views(raw)
                both(f,h,"L · 积极","可用道具调整","原木地区",party and "队伍保护" or "已收藏")
                assert(not h:find("ID 004",1,true))
            end
        """)

    def test_localized_same_level_copies_and_item_first(self):
        test_scout_overlay.ScoutOverlayTests.setUp(self)
        self.vm.execute("""
            local field=require('field_planner')
            local a={name="机械龙",count=1,mode="build",uid="32cc9",trainingTarget=100,
                     action="Lv.100",reason="Lv.38",slotCounts={[1]=1}}
            local b={name=a.name,count=1,mode=a.mode,uid="32cd0",trainingTarget=100,
                     action=a.action,reason=a.reason,slotCounts={[2]=1}}
            local c={name="宝箱怪",count=1,mode="build",uid="123",adjustment=true,action="Book",
                     itemDetail="Manual",archived=true}
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                local items={a,b,c}
                local view=field.status({items=items})
                assert(hud.show(pc,{items=items}))
                local h=texts()
                for i,row in ipairs(items) do
                    local t=field.task(row)
                    local s=view.sections[i]
                    assert(s.label:find(t.header,1,true) and h:find(t.header,1,true),h)
                    assert(s.label:find("ID "..row.uid,1,true) and h:find("ID "..row.uid,1,true),h)
                    assert(s.text:find(t.notes[#t.notes],1,true) and h:find(t.notes[#t.notes],1,true),h)
                end
                assert(view.sections[3].text:find("Manual") and not view.sections[3].text:find("100"))
            end
        """)
