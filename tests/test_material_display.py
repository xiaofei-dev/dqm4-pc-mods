import unittest
import test_seed_carrier


class MaterialDisplay(unittest.TestCase):
    def setUp(self):
        test_seed_carrier.SeedCarrier.setUp(self)

    def test_slot_card_and_plan_tree_follow_the_same_stock_as_the_field_task(self):
        self.vm.execute("""
            require("synth_locale").set("zh-Hans")
            local young=trained('005',mate,'S','普通','other','extra')
            young.level=40
            local live=snapshot(young,spare,weak).policy
            local t,held=steps.task(live,1,db,raw,false,{body,young})
            assert(t.uid==young.id and t.threshold==100)
            local initial=t.text
            local r={body=body.id,seedRoute=true,seedTask=t,held=held,status=t.brief,detail=t.text,note=t.text}
            local scan={policy=live,buildReport={r}}
            local bag={}
            local count=0
            require("roster").items=function(x,m)
                assert(x==raw and m==young)
                count=count+1
                return bag
            end
            local function check(expected,training)
                local list={t}
                require("material_guidance").decorate(raw,list,{},p)
                assert(list[1].action==expected,list[1].action)
                local n=count
                local report,bound=require("build_planner").report(p.builds,raw,db,scan,p,false)
                local card=require("build_view").projectSlots(raw,db,index,p.builds,report,bound)[1]
                local tree=require("build_tree").project(raw,db,index,b,1,report[1],bound)
                local caption="Turtle · "..expected
                assert(card.cells[1].text==caption,card.cells[1].text)
                assert(card.sections[2].label==caption and card.sections[2].text:find("005"))
                assert(card.sections[2].text:find(t.location,1,true))
                if not training then assert(not card.sections[2].text:find("Lv.100",1,true)) end
                local seen=false
                for _,row in ipairs(tree.rows) do for _,part in ipairs(row.sections or {}) do
                    if part.label==caption then seen=true end
                end end
                assert(seen and count==n+(training and 0 or 1))
                assert(r.status==t.brief and r.detail==initial and t.text==initial)
                assert(r.seedTask==t and t.mode=="training" and t.threshold==100 and held[young.id])
            end
            check("去买 · L 体型种子 / 积极之书")
            bag.L=1
            check("去买 · 积极之书")
            bag["積極的"]=1
            check("使用道具 · L 体型种子 / 积极之书")
            p.fieldItemHint={size=true,nature=true}
            check("F6 · 使用道具 · L 体型种子 / 积极之书")
            p.fieldItemHint.size=false
            check("使用道具 · L 体型种子 / 积极之书")
            p.fieldItemHint=nil
            young.personality="積極的"
            check("使用道具 · L 体型种子")
            young.size="L"
            check("当前 Lv.40 → 目标 Lv.100",true)
            r.status="Parallel pair"
            local report=require("build_planner").report(p.builds,raw,db,scan,p,false)
            assert(report[1].status=="Parallel pair")
        """)
