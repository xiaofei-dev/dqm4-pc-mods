"""Integration of scarcity-aware forest search with actual catalogue rules."""
import random
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class AllocationTests(unittest.TestCase):
    def check_campaign(self, seed, targets, expected):
        lua = LuaRuntime()
        g = lua.globals()
        g.scripts = SYNTH_SCRIPTS.as_posix()
        lua.execute("""
            package.path=scripts..'/?.lua;'..package.path
            data=require('species_recipes')
            function key(i) return data.species[i][1] end
        """)
        species = sorted(i for i, row in g.data.species.items() if row[3] != "X")
        g.pool = lua.table_from(random.Random(seed + 100000).choices(species, k=200))
        g.targets = lua.table_from(targets)
        g.expected = lua.table_from({g.key(i): True for i in expected})
        lua.execute("""
            local db={species={},skills={}}
            for _,s in pairs(data.species) do db.species[s[1]]={name=s[1],rank=s[3]} end
            local G=require('species_route_graph')
            local graph=G.build(db)
            local R=require('species_routes')
            local P=require('pair_search')
            local wanted,raw,offers,children={},{monsters={},registered={},pedigree={}},{},{}
            for _,k in ipairs(targets) do wanted[#wanted+1]=key(k) end
            for i,k in ipairs(pool) do
                local kind=key(k)
                raw.registered[kind]=true
                raw.monsters[i]={kind=kind,id=('%05d'):format(i),level=50,plus=0,unspent=0,protected=false,
                    skills={{id='t',points=0},{id='u',points=0}}}
            end
            -- All initial parents are +0, level 50, with no known pedigree.
            -- Index both orders for matching families. Include inheritance
            -- so the four-grandparent carrier slots have real offers too.
            local bySlot={}
            for _,r in ipairs(data.recipes) do
                if not r[5] then
                    local row=bySlot[r[3]] or {}
                    bySlot[r[3]]=row
                    local cell=row[r[4]] or {}
                    row[r[4]]=cell
                    cell[#cell+1]=key(r[1])
                end
            end
            for i,a in ipairs(raw.monsters) do
                for j=i+1,#raw.monsters do
                    local b=raw.monsters[j]
                    local list,seen={},{}
                    local function add(k)
                        if not seen[k] then
                            list[#list+1]={species=k,rank=graph.rank[k]}
                            seen[k],children[k]=true,true
                        end
                    end
                    local function lookup(x,y)
                        for _,k in ipairs((bySlot[x] or {})[y] or {}) do
                            if G.permits(graph,k,a.kind,b.kind,10) then add(k) end
                        end
                    end
                    local x,y=pool[i],pool[j]
                    local f,h=graph.group[a.kind],graph.group[b.kind]
                    lookup(x,y);lookup(y,x);lookup(x,h);lookup(y,f);lookup(f,h);lookup(h,f)
                    add(a.kind);add(b.kind)
                    offers[#offers+1]={a=a.id,b=b.id,children=list}
                end
            end
            local filter=assert(P.prepare(raw,{minLevel=30,maxPlus=50,wantedIgnoreLimits=next(expected)~=nil,wantedSpecies=wanted}))
            local scan={db=db,raw=raw,species=children,eligible=raw.monsters,input={parentContext=filter}}
            local plan=R.select(scan,offers,wanted)
            for _,id in ipairs(wanted) do
                local d=assert(plan.goals[id])
                if expected[id] then
                    assert(not d.manual and d.missing==0 and d.ready>0,id)
                else
                    assert(d.manual and d.feasibility.impossible and d.ready==0 and not d.limited,id)
                end
            end
            local claimed={}
            for _,row in ipairs(plan.rows) do
                for _,uid in ipairs({row.a,row.b}) do
                    assert(not claimed[uid] and not plan.held[uid],uid)
                    claimed[uid]=true
                end
            end
            if not next(expected) then
                assert(not next(claimed) and plan.visits==0)
                local count=0
                for _,m in ipairs(raw.monsters) do
                    if plan.held[m.id] then count=count+1 end
                    if m.kind==key(23) or m.kind==key(36) then assert(plan.held[m.id]) end
                end
                assert(count<#raw.monsters//2)
            end
        """)

    def test_two_routes_and_embedded_registration(self):
        self.check_campaign(1162482, [526, 395, 384, 575], [526, 395, 384])

    def test_depleted_family_can_be_bred_again(self):
        self.check_campaign(65456253, [523, 384, 575, 526], [523, 384, 526])

    def test_proved_shortages_keep_named_stock_and_release_flexible_members(self):
        self.check_campaign(7252658, [534, 380, 575, 432], [])
