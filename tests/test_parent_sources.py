"""Check scouting hints for a new partner without modifying the ranch or its locks."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class ParentSourceTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute(r"""
            package.path=scripts..'/?.lua;'..package.path
            M=require("parent_sources")
            L=require("synth_locale")
            L.set("zh-Hans")
            db={species={}}
            local names=require("local_names").species
            for _,s in pairs(require("species_recipes").species) do
                local id=s[1]=="キラーマシン2" and "live-k2" or s[1]
                db.species[id]={name=names[s[1]],catalogId=s[1],rank=s[3]}
            end
            raw={registered={},monsters={}}
            body,mate="メタルスライム","ドラキー"
            function check(q)
                assert(q and q.brief and #q.brief>0 and #q.text>0 and not q.text:find("%z"))
                local n,seen=0,{}
                for _,item in ipairs(q.items) do
                    assert(item.kind and item.name==db.species[item.kind].name and #item.name>0)
                    assert(item.location and #item.location>0 and not seen[item.kind] and item.count>=1)
                    assert(item.text:find(item.location,1,true) and item.text:find(item.name,1,true))
                    seen[item.kind],n=true,n+item.count
                end
                assert(n==q.cost)
                if n>0 then assert(q.location==q.items[1].location)
                else assert(q.recipe and not q.location) end
                return q
            end
        """)

    def test_field_site_is_localized_and_requires_no_recipe_index(self):
        self.vm.execute(r"""
            local c=M.context(db,raw,false)
            local areas={}
            for _,lang in ipairs(L.option('').values) do
                L.set(lang)
                local q=check(M.lookup(c,"ばくだんいわ"))
                assert(q.steps==0 and q.cost==1 and not q.recipe and not q.items[1].mole)
                assert(q.location:find(require("scout_locations").lookup(q.kind,lang)[1].how,1,true))
                areas[q.location]=true
            end
            local n=0
            for _ in pairs(areas) do n=n+1 end
            assert(n==9 and not c.parentIndex and not c.parentDirect)
            assert(not M.lookup(M.context({},nil),"stale"))
            assert(not M.lookup(c,"ボス_メタルスライム") and not M.lookup(c,"missing"))
        """)

    def test_mole_requires_registered_live_id_and_enabled_setting(self):
        self.vm.execute(r"""
            raw.registered["キラーマシン2"]=true
            local c=M.context(db,raw,true)
            local q=check(M.lookup(c,"live-k2"))
            assert(q.steps>1 and q.recipe:find(q.name,1,true) and not q.text:find("DLC",1,true))
            raw.registered["live-k2"]=true
            local direct=check(M.lookup(c,"live-k2"))
            assert(direct.items[1].mole and direct.items[1].grade=="A")
            assert(direct.location:find("物质",1,true) and direct.location:find("DLC",1,true))
            c.moleDlc=false
            local other=check(M.lookup(c,"live-k2"))
            assert(other.steps>1 and not other.text:find("DLC",1,true))
            c.moleDlc=true
            raw.registered["ファミリナイト"]=true
            assert(not M.lookup(c,"ファミリナイト"))
        """)

    def test_registered_donor_is_only_an_ingredient_for_required_lineage(self):
        self.vm.execute(r"""
            raw.registered[body]=true
            local c=M.context(db,raw,true)
            c.freeStock={[mate]=1}
            local q=check(M.lookup(c,body,{{"demon","slime"}}))
            assert(q.cost==1 and q.steps==1 and q.items[1].kind==body and q.items[1].mole)
            assert(q.parents[1]==body and q.parents[2]==mate)
            assert(q.recipe=="金属史莱姆 × 多拉奇 → 金属史莱姆")
            assert(not c.parentIndex and c.freeStock[mate]==1)
            assert(not M.lookup(c,body,{}))
            assert(not M.lookup(c,body,{{8,8}}))
        """)

    def test_only_authorized_stock_pays_for_preparation(self):
        self.vm.execute(r"""
            raw.monsters={{kind=body,id="locked"},{kind=mate,id="busy"}}
            local c=require("wanted_view").guidanceContext(raw,db,nil,nil,nil,false)
            local q=check(M.lookup(c,body,{{1,6}}))
            assert(q.cost==2 and q.steps==1)
            c.freeStock={[body]=1,[mate]=1}
            q=check(M.lookup(c,body,{{1,6}}))
            assert(q.cost==0 and q.steps==1 and q.brief==q.recipe and q.parents[2]==mate)
            assert(c.freeStock[mate]==1 and c.freeStock[body]==1)
            q=check(M.lookup(c,body,{{1,1}}))
            assert(q.cost==1 and q.items[1].kind==body and c.freeStock[body]==1)
            assert(raw.monsters[1].id=="locked" and c.stock[body]==1)
        """)

    def test_known_pair_can_replace_retention_and_duplicate_children_cost_two(self):
        self.vm.execute(r"""
            local c=M.context(db,raw,false)
            local q=check(M.lookup(c,"リップス",{{3,3}}))
            assert(q.steps==1 and q.parents[1]=="テールイーター" and q.parents[2]=="フロッガー")
            assert(q.cost==2 and q.items[2].kind==q.parents[2])
            c.freeStock={["もりもりスライム"]=1}
            local king=check(M.lookup(c,"キングスライム"))
            assert(king.steps==2 and king.cost==2 and king.parents[1]==king.parents[2])
            assert(c.freeStock["もりもりスライム"]==1)
        """)

    def test_full_catalogue_one_index_per_scan_and_no_fake_event_sources(self):
        self.vm.execute(r"""
            local c=M.context(db,raw,false)
            local count,missing,builds=0,0,0
            local paths=require("scout_path")
            local routes=paths.routes
            paths.routes=function(...)
                builds=builds+1
                return routes(...)
            end
            for id in pairs(db.species) do
                local q=M.lookup(c,id)
                if q then
                    check(q)
                    assert(q.kind==id and #q.text<2048 and not q.text:find("DLC",1,true))
                    assert(q.cost==q.steps+1)
                    count=count+1
                else
                    assert(paths.gift(c,id),id)
                    missing=missing+1
                end
            end
            assert(count==573 and missing==7 and builds==1)
            local long=check(M.lookup(c,"真邪黒鳥テペル"))
            assert(long.steps>100 and builds==1)
        """)

    def test_special_recipe_requires_all_four_ancestors_and_rechecks_stock(self):
        self.vm.execute(r"""
            local id="オルゴ・デミーラ"
            local q=check(M.lookup(M.context(db,raw,false),id,{{5,6}}))
            local required={["タイムマスター"]=true,["デスマシーン"]=true,
                ["グラコス"]=true,["ほうらい大王"]=true}
            assert(q.steps>=3 and #q.grandparents==4)
            for _,key in ipairs(q.grandparents) do
                assert(required[key] and q.text:find(db.species[key].name,1,true))
                required[key]=nil
            end
            local a,b=q.parents[1],q.parents[2]
            assert(a~=b)
            local c=M.context(db,raw,false)
            c.freeStock={[a]=2,[b]=2}
            c.freeCopies={
                {id="wrong1",kind=a,level=100,parents={body,mate}},
                {id="wrong2",kind=b,level=100,parents={body,mate}}}
            local bad=check(M.lookup(c,id,{{5,6}}))
            assert(bad.steps>=3 and not bad.nextUids)
            local g=q.grandparents
            c.freeCopies[3]={id="fit1",kind=a,level=40,parents={g[2],g[1]}}
            c.freeCopies[4]={id="fit2",kind=b,level=36,parents={g[3],g[4]}}
            local done=check(M.lookup(c,id,{{"material","demon"}}))
            assert(done.steps==1 and done.cost==0 and done.nextKind==id)
            for i,kind in ipairs(done.nextParents) do
                assert(done.nextUids[i]==(kind==a and "fit1" or "fit2"))
                assert(done.text:find("#"..done.nextUids[i],1,true))
            end
            assert(c.freeStock[a]==2 and c.freeStock[b]==2 and #c.freeCopies==4)
        """)
