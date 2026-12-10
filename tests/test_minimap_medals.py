"""Drive the minimap's real update and reward merge without a game or save."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import MAP_SCRIPTS


class MinimapMedals(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = MAP_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            local noop=function() end
            print=noop
            package.loaded['modhub.client']={register=noop,onApply=function(f) apply=f end,status=noop,tick=noop}
            package.loaded.ui_locale={set=noop,t=function(_,en) return en end,withLanguage=function(x) return x end}
            local world={IsValid=function() return true end,GetAddress=function() return 101 end}
            package.loaded.minimap_view={refresh=function() return {world=world,sheetKey='wm001_field_00'} end}
            package.loaded.fullmap_view={}
            package.loaded.mimic_visibility={pollScout=noop,resetScout=noop}
            package.loaded.map_pins={new=function() return {} end,reset=noop,
                draw=function(_,rows) result=rows; return 0,0,0 end}
            package.loaded.mapitems={reset=noop,snapshot=function(_,chests,gather)
                local rows={}
                if chests then rows[#rows+1]={id='crate',kind='chest',placementId='crate',wood=true} end
                if gather then
                    rows[#rows+1]={id='pot',kind='gather',placementId='pot',sprite='pot'}
                    rows[#rows+1]={id='bag',kind='gather',placementId='bag',sprite='bag'}
                end
                return rows
            end}
            rolls,design={},{}
            local info={crate={dynamic=true,medalIndices={[0]=true}},
                        pot={dynamic=true,medalIndices={[2]=true}},bag={medal=true}}
            package.loaded.fullmap_chests={collectibleInfo=function(key) return info[key] end,
                nearby=function() return design end}
            package.loadlib=function() return function(kind,key)
                assert(kind==(key=='bag' and 'fixed' or 'random'))
                local roll=rolls[key] or {}
                return roll.taken,roll.reward,roll.raw
            end end
            RegisterLoadMapPreHook=noop
            LoopInGameThreadWithDelay=function(ms,f) if ms==50 then update=f end end
            dofile(scripts..'/main.lua')
            function scan(chests,gather)
                result=nil
                apply({chests=chests,gather=gather,zoom=1.8,mapChests=false},true)
                update()
                assert(result,'missing draw')
                local seen={}
                for _,r in ipairs(result) do
                    assert(not seen[r.id])
                    seen[r.id]=require('map_icons').name(r)
                end
                return seen
            end
        """)

    def test_live_only_rewards_follow_verified_roll_and_independent_switches(self):
        self.vm.execute("""
            rolls.crate={reward=0,raw=0,taken=false}
            rolls.pot={reward=2,raw=2,taken=false}
            local r=scan(true,true)
            assert(r.bag=='mini-medal' and r.pot=='mini-medal' and r.crate=='mini-medal')
            r=scan(true,false)
            assert(not r.pot and not r.bag and r.crate=='mini-medal')
            r=scan(false,true)
            assert(r.pot=='mini-medal' and r.bag=='mini-medal' and not r.crate)
            rolls.crate.reward=nil
            rolls.pot.reward=1
            r=scan(true,true)
            assert(r.crate=='crate' and r.pot=='pot')
        """)

    def test_collection_or_reroll_supersedes_stale_design_coordinates(self):
        self.vm.execute("""
            design={{id='crate',kind='chest',medal=true},{id='pot',kind='gather',medal=true},
                    {id='bag',kind='gather',medal=true}}
            rolls.crate={taken=true}
            rolls.pot={taken=false,raw=2}
            rolls.bag={taken=true}
            local r=scan(true,true)
            assert(not r.bag and not r.crate and r.pot=='pot')
            rolls.pot.taken=true
            assert(not next(scan(false,true)))
        """)
