"""The static graph index must agree with the live comparison for empty stock."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class EdgePriorityIndexTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.lua.execute("""
            package.path=scripts..'/?.lua;'..package.path
            local plan=require('planner').plan
            local policy=require('synthesis_priorities')
            for i=1,100 do
                local key,value=debug.getupvalue(plan,i)
                if key=='buildGraph' then buildGraph=value; break end
            end
            assert(buildGraph)
            local ids,index,roster={},{},{}
            for i=1,23 do
                local id=i<=12 and i or tostring(i-12)
                ids[i],index[id],roster[id]=id,i,{level=10+i,plus=i%7}
            end
            function check(offers,known,order,pulse)
                local edges,graph=buildGraph(offers,ids,index,known,true,pulse,true,order,roster)
                assert(#edges==#offers)
                local expected,empty={},{}
                for i,edge in ipairs(edges) do
                    assert(edge.sortKey==nil)
                    expected[i]=edge
                end
                table.sort(expected,function(x,y)
                    local a,b=x.children[1],y.children[1]
                    if policy.precedes(a,b,empty,known,empty,x,order,y) then return true end
                    if policy.precedes(b,a,empty,known,empty,y,order,x) then return false end
                    local dx,dy=#graph[x.a]+#graph[x.b],#graph[y.a]+#graph[y.b]
                    if dx~=dy then return dx<dy end
                    if x.a~=y.a then return x.a<y.a end
                    return x.b<y.b
                end)
                for i,e in ipairs(edges) do assert(e==expected[i],i) end
                return edges
            end
            function offers(tied)
                local out={}
                local species={1,'1',2,'2','a','A'}
                for i=23,2,-1 do
                    for j=i-1,1,-1 do
                        local v=i*29+j*13
                        if v%5~=0 then
                            local k=species[v%#species+1]
                            local score={retainedPlus=0,usablePlus=0}
                            local p={a=ids[i],b=ids[j],children={{species=k,name='Child',
                                rank=tied and 2 or v%7+1,score=score}}}
                            if not tied then
                                for t,field in ipairs(policy.additive) do
                                    p[field]=(v+t)%5-2
                                    if (v+t)%3~=0 then score[field]=(i-t*j)%4-2 end
                                end
                            end
                            out[#out+1]=p
                        end
                    end
                end
                return out
            end
        """)

    def test_every_priority_order_including_legacy_layouts(self):
        self.lua.execute("""
            local input=offers(false)
            local known={[1]=true,['2']=true,a=false}
            local tests=0
            local function permute(order,i)
                if i>#order then
                    check(input,known,order)
                    tests=tests+1
                    return
                end
                for j=i,#order do
                    order[i],order[j]=order[j],order[i]
                    permute(order,i+1)
                    order[i],order[j]=order[j],order[i]
                end
            end
            permute({'discovery','talents','rank','diversity','enhancement'},1)
            permute({'discovery','talents','rank','diversity'},1)
            assert(tests==144)
        """)

    def test_chunked_sort_mixed_ids_degree_ties_and_fresh_discoveries(self):
        self.lua.execute("""
            local input=offers(true)
            local known={}
            local pulses=0
            local function pulse(phase) if phase=='sort' then pulses=pulses+1 end end
            assert(check(input,known,nil,pulse)[1].children[1].species==1)
            known[1]=true
            assert(check(input,known,nil,pulse)[1].children[1].species==2)
            assert(pulses>2)
            local shared=input[1].children[1]
            shared.score=nil
            for _,p in ipairs(input) do p.children[1]=shared end
            check(input,known,nil,pulse)
            assert(not shared.score and not shared.sortKey)
        """)
