"""Compare incrementally rebuilt candidate rows with fresh, ordered native offers."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class PackedPairReplayTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.lua.execute("""
            package.path=scripts..'/?.lua;'..package.path
            cache=require('pair_cache')
            safety=require('parent_policy')
            species={a={},b={},c={}}
            db={species=species}
            raw={pairSession='session',registered={},saveKey='one'}
            bank={}
            roster={}
            threshold={}
            for i=1,244 do
                roster[i]={id='p'..i,pairIdentity='uid'..i,kind='a',level=30,plus=0,
                    skills={{id='t',points=0}},unspent=0,protected=false}
            end
            local function answers(a,b)
                local k=(tonumber(a:sub(2))*7+tonumber(b:sub(2)))%5
                if k==0 then return {} elseif k==1 then return {'a','b'}
                elseif k==2 then return {'b','a'} else return {'c'} end
            end
            function query(rows)
                local r={}
                for i,p in ipairs(rows) do r[i]=answers(p[1],p[2]) end
                return r
            end
            function fill()
                local policy=assert(safety.copy{minLevel=30,maxPlus=50,maxPointGap=100,thresholds=threshold})
                local byId={}
                for _,m in ipairs(roster) do byId[m.id]=m end
                local quota=safety.budget(safety.stock(roster),policy)
                local s={eligible=roster,raw=raw,db=db,childrenBatch=query,queryCalls=0,
                    i=1,j=2,checked=0,input={pairs={},smart=true,sparseCleanup=true,
                    parentContext={policy=policy,quota=quota,originalById=byId}}}
                s.edgeWork=cache.begin(s,bank,'room')
                local total=#roster*(#roster-1)//2
                while s.checked<total do
                    local n=assert(cache.replayRun(s,39,function(_,keys) return keys end))
                    if n==0 then
                        local a,b=roster[s.i],roster[s.j]
                        if safety.pair(a,b,policy,quota) then
                            local offered=assert(cache.query(s,{{a.id,b.id}}))[1]
                            if #offered>0 then
                                table.insert(s.input.pairs,{a=a.id,b=b.id,children=offered})
                            end
                        end
                        s.j=s.j+1
                        if s.j>#roster then s.i,s.j=s.i+1,s.i+2 end
                        s.checked=s.checked+1
                    end
                end
                assert(s.checked==total)
                cache.finish(s,bank)
                local cursor=0
                for i,a in ipairs(roster) do
                    for j=i+1,#roster do
                        local b=roster[j]
                        if safety.pair(a,b,policy,quota) then
                            local choices=answers(a.id,b.id)
                            if #choices>0 then
                                cursor=cursor+1
                                local r=assert(s.input.pairs[cursor])
                                assert(r.a==a.id and r.b==b.id and
                                    table.concat(r.children,',')==table.concat(choices,','))
                            end
                        end
                    end
                end
                assert(cursor==#s.input.pairs)
                return s
            end
        """)

    def test_identity_and_order_changes_and_periodic_repack(self):
        self.lua.execute("""
            local total=244*243//2
            assert(fill().nativePairReads==total)
            roster[108].pairIdentity='replaced'
            local s=fill()
            assert(s.nativePairReads==243 and s.bulkPairHits==total-243)
            roster[3],roster[5]=roster[5],roster[3]
            s=fill()
            assert(s.nativePairReads==3 and s.bulkPairHits>total/2)
            local repacked=false
            for i=1,10 do
                s=fill()
                assert(not s.nativePairReads)
                if not s.bulkPairHits then repacked=true end
            end
            assert(repacked)
        """)

    def test_current_limits_holes_and_unknown_individuals(self):
        self.lua.execute("""
            fill()
            roster[16].unspent=101
            roster[18].favorite=true
            roster[21].skills={{id='only',points=0}}
            threshold={only=1}
            roster[23].pairIdentity=nil
            local s=fill()
            assert(s.bulkPairHits>0 and s.nativePairReads>0)
            roster[16].unspent=0
            roster[18].favorite=false
            threshold={}
            s=fill()
            assert(s.nativePairReads>243 and s.bulkPairHits>0)
            local nextScan=fill()
            assert(nextScan.nativePairReads==243)
            raw.pairSession='next'
            assert(fill().nativePairReads==244*243//2)
        """)
