"""Individual reviews, projected pedigrees and independent training checks."""
import unittest

import test_build_peak


class LineageTreeTests(unittest.TestCase):
    def setUp(self):
        test_build_peak.PeakTests.setUp(self)
        self.vm.execute("""
            local T=require('build_tree')
            L=require('synth_locale')
            L.set('zh-Hans')
            function review(people,p)
                p=p or goldPolicy()
                local _,s=scan(people,p.builds,p)
                local reports,bound=bp.report(p.builds,raw,db,s,p)
                local guide=T.guide(raw,db,index,goalD,1,reports[1],bound)
                local result=T.project(raw,db,index,goalD,1,reports[1],bound)
                assert(result.text==guide.description)
                local parts={}
                for _,item in ipairs(guide.rows[1].sections) do
                    parts[#parts+1]=item.label
                    parts[#parts+1]=item.text
                end
                return guide.rows[1],result.remaining,table.concat(parts,' | '),guide.rows[2]
            end
            function growth(row)
                for _,s in ipairs(row.sections) do if s.growth then return s.growth end end
            end
        """)

    def test_current_then_batch_then_final_plan_are_distinct(self):
        self.vm.execute("""
            local root,n,details,pair=review({body,nature,matter,mystery})
            assert(n==3 and root.heading:find('0/10 → 4/10',1,true))
            assert(root.routePicture.state=='batch' and root.routePicture.caption:find('4/10'))
            assert(pair.id=='pair' and pair.sections[1].label:find('本批预计'))
            assert(details:find('(史莱姆 × 自然) × (物质 × ？？？)',1,true))
            assert(details:find('四体配方另行核验',1,true))
            body.parents={'D','P'}
            root,n,details,pair=review({body,matter,mystery})
            assert(n==2 and root.heading:find('4/10 → 10/10',1,true))
            assert(root.routePicture.state=='later')
            assert(root.routePicture.first.state=='held' and root.routePicture.second.state=='batch')
            assert(pair.routePicture.first.kind~=body.kind and pair.sections[1].label:find('后续预计'))
            assert(not pair.sections[1].label:find('已达标'))
            assert(details:find('四系加成 +2',1,true))
            matter.parents={'Q','Z'}
            root,n,details,pair=review({body,matter})
            assert(n==1 and pair.sections[1].label:find('本批预计'))
            local pic=pair.routePicture
            assert(pic.state=='batch' and pic.caption:find('10/10',1,true))
            assert(pic.first.caption:find('+2',1,true) and pic.first.first.caption:find('+1',1,true))
            assert(growth(root).rows[6].score==4)
        """)

    def test_held_low_level_branch_contributes_only_once_with_actual_anchor_level(self):
        self.vm.execute("""
            body.parents={'D','P'}
            matter.parents={'Q','Z'}
            body.level,body.plus,matter.level=100,60,1
            local p=goldPolicy()
            p.minLevel=17
            local root,n,details=review({body,matter},p)
            assert(n==1,n)
            assert(details:find('Lv.1 → Lv.17',1,true))
            assert(root.routePicture.second.state=='held' and root.routePicture.second.kind=='Q')
            assert(root.routePicture.caption:find('后续预计',1,true))
            assert(not details:find('本批预计',1,true))
            body.level,body.plus=1,70
            body.parents={}
            root,n=review({body,nature,matter},p)
            assert(n==2,n)
            matter.favorite=true
            p.protectFavorite=true
            root,n=review({body,nature,matter},p)
            assert(n==3,n)
        """)

    def test_same_family_requires_extra_training_to_cap_on_final_cross(self):
        self.vm.execute("""
            body.parents={'D','P'}
            body.plus=60
            local other=known(mon('06','D','a','other'),{'Q','Z'})
            local root,n,details=review({body,other})
            assert(n==1,n)
            assert(details:find('ID 01 · Lv.30 → Lv.50',1,true))
            assert(details:find('ID 06 · Lv.30 → Lv.50',1,true))
            assert(not details:find('最低 10 级',1,true))
            body.plus=40
            root,n,details=review({body,other})
            assert(root.routePicture.state~='later' and not details:find('后续预计',1,true))
        """)

    def test_post_breeding_tasks_stay_visible_at_zero_syntheses(self):
        self.vm.execute("""
            perfect()
            body.size,body.personality,body.level='L','普通',100
            local root,n,details=review({body,matter})
            assert(n==0 and root.heading:find('10/10'))
            assert(root.routePicture.state=='history')
            assert(details:find('使用冷静之书',1,true))
            assert(details:find('调整体型 · L → S',1,true))
            assert(not details:find('需练到',1,true))
            assert(growth(root).level==100 and not growth(root).full)
            body.size,body.personality='S','冷静'
            body.level=1
            root,n,details=review({body,matter})
            assert(n==0 and growth(root).rows[6].cap==1362)
            assert(not details:find('使用冷静之书') and not details:find('调整体型'))
        """)

    def test_only_this_slots_actual_individual_supplies_stats_and_current_ancestry(self):
        self.vm.execute("""
            local T=require('build_tree')
            local other=known(mon('other','D','a','b','c'),{'D','Q'},{'D','P','Q','Z'})
            other.plus=70
            local p=goldPolicy()
            p.buildLocks={[other.id]=2}
            p.builds[2]=goalD
            local raw={monsters={other,body}}
            local function project(report)
                return T.project(raw,db,index,goalD,1,report,p).rows[1]
            end
            local root=project()
            assert(not root.heading and not growth(root))
            root=project({body=other.id})
            assert(not root.heading and not growth(root))
            root=project({body=body.id})
            assert(root.heading:find('0/10',1,true) and growth(root).rows[6].score==0)
            body.id=nil
            root=project()
            assert(not root.heading and not growth(root))
        """)

    def test_family_bonus_does_not_require_all_grandparents_to_boost_the_stat(self):
        self.vm.execute("""
            perfect()
            body.grandparents[4]='ドラゴン'
            local root,n,details=review({body})
            assert(root.heading:find('9/10',1,true))
            assert(details:find('龙 +0',1,true) and details:find('四系加成 +2',1,true))
            assert(details:find('祖父母缺少 · ？？？',1,true))
            body.grandparents[4]='Q'
            root,n,details=review({body})
            assert(root.heading:find('8/10',1,true) and details:find('四系加成 +0',1,true))
            body.grandparents=nil
            root,n,details=review({body})
            assert(root.heading:find('?/10',1,true) and not root.routePicture and not n)
        """)

    def test_localized_tree_preserves_sparse_positions_and_scoring(self):
        self.vm.execute("""
            body.parents={'D','Q'}
            body.grandparents={[3]='Z',[4]='Q'}
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                local root,n,details=review({body})
                local names=require('build_peak_text')()
                assert(root.heading:find(names[1][6],1,true))
                local pic=root.routePicture
                assert(pic.caption:find('6/10',1,true) and not pic.first.first)
                assert(pic.second.first.kind=='Z' and pic.second.second.kind=='Q')
                assert(utf8.len(details) and details:find(names[3][3],1,true))
                assert(not details:find('nil',1,true))
            end
        """)
