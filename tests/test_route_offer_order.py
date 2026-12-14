"""Compare the production route selector with ordered iteration as reservations change."""
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class RouteOfferOrderTests(unittest.TestCase):
    def test_shared_parent_runs_preserve_bucket_order_and_preview_exclusions(self):
        vm = LuaRuntime()
        vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            local seen={}
            local function find(fn)
                if seen[fn] then return end
                seen[fn]=true
                for i=1,math.huge do
                    local name,value=debug.getupvalue(fn,i)
                    if not name then break end
                    if name=='choice' then return value end
                    if type(value)=='function' and debug.getinfo(value,'S').source:find('species_routes.lua',1,true) then
                        local result=find(value)
                        if result then return result end
                    end
                end
            end
            local choose=assert(find(require('species_routes').select))
            local high,low,all={},{},{}
            local function offer(bucket,a,b)
                local o={a=a,b=b}
                bucket[#bucket+1]=o
                all[#all+1]=o
            end
            for k=1,350 do
                if k%2==0 then offer(high,'A',k) else offer(high,k,'A') end
            end
            offer(high,'B','A');offer(high,'B','C');offer(high,'C','B');offer(high,'B','D')
            offer(low,'C','D');offer(low,'D','A')
            local buckets={high,low}
            local pulses=0
            local c={direct={out=all},g={carriers={}},groups={[all]=buckets},
                     pulse=function() pulses=pulses+1 end}
            local function first(used,avoided)
                for _,bucket in ipairs(buckets) do
                    for _,o in ipairs(bucket) do
                        if not used[o.a] and not used[o.b] and not avoided[o] then return o end
                    end
                end
            end
            assert(choose(c,'out',{A=true},{})==high[352] and pulses>0)
            for rotation=1,4 do
                for mask=0,15 do
                    local used,avoided={},{}
                    for i,id in ipairs({'A','B','C','D'}) do
                        if (mask & (1<<(i-1)))~=0 then used[id]=true end
                    end
                    for i,o in ipairs(all) do
                        if i%4==rotation-1 then avoided[o]=true end
                        if i%9==0 then used[i]=true end
                    end
                    assert(choose(c,'out',used,avoided)==first(used,avoided))
                end
            end
        """)
