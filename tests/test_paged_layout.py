"""Check page boundaries in design units, including a late Slate layout pass."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class PagedLayoutTests(unittest.TestCase):
    def setUp(self):
        self.vm=LuaRuntime()
        self.vm.globals().scripts=SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            P=require('mouse_panel')
            function make(screen,n)
                local pair=screen=='preview'
                local columns=not pair and screen~='goals'
                local model={screen=screen,fitPairs=pair,queryable=not pair,rows={},
                    columns=columns and {} or nil,metrics=pair and {} or nil,
                    skillCostFilter=screen=='quotas' or screen=='goals'}
                if screen=='wanted' or screen=='routeReserves' then
                    model=require('workshop_ui').workspace(model)
                    assert(#model.tabs==5 and model.tabs[screen=='wanted' and 4 or 5].active)
                    assert(#model.subtabs==(screen=='wanted' and 4 or 2))
                    if screen=='routeReserves' then assert(model.subtabs[2].id=='locks') end
                    assert(model.subtabs[1].id==screen and model.subtabs[1].active)
                end
                for i=1,n do model.rows[i]={id=i,label='Item '..i} end
                return P.bind(nil,model,function() error('paging must not dispatch an action') end)
            end
            function roundTrip(s)
                local first,total,n=P.page(s)
                local seen={}
                P.turnPage(s,-1)
                assert(s.page==1)
                for p=1,total do
                    local rows=P.page(s)
                    assert(s.page==p and rows[1].id==s.selected)
                    for _,row in ipairs(rows) do
                        assert(not seen[row.id],row.id)
                        seen[row.id]=true
                    end
                    P.turnPage(s,1)
                end
                assert(s.page==total)
                for i=1,n do assert(seen[i],i) end
                for p=total,1,-1 do
                    assert(s.page==p and P.page(s)[1].id==s.selected)
                    P.turnPage(s,-1)
                end
                assert(s.page==1 and s.selected==1)
            end
        """)

    def test_4k_planning_pager_has_its_own_space_even_with_a_stale_geometry(self):
        self.vm.execute("""
            local s=make('wanted',53)
            local rect=P.window(s,{height=690,width=996},3840,2160,2)
            P.fitRows(s,rect.height,rect.width)
            assert(#P.page(s)==9) -- The two monster pages share a secondary tab strip.
            -- Available height from the observed 4K row and pager positions.
            local observed=(1800-1127)/(2160/936)
            local usable=P.listSpace(690,348,549,290,141,1)
            assert(usable==291 and P.listSpace(690,nil,549,290,141,1)==291)
            assert(P.listSpace(690,observed,nil)==observed)
            P.measurePairs(s,690,996,usable,true)
            assert(s.pageCapacity==9 and s.pageCapacity*31<=observed)
            roundTrip(s)
        """)

    def test_all_lists_first_last_and_reverse_including_partial_pages(self):
        self.vm.execute("""
            for _,screen in ipairs({'preview','wanted','routeReserves','quotas','goals'}) do
                for _,size in ipairs({{440,760,73},{560,920,231},{690,996,291},{900,1300,477}}) do
                    local s=make(screen,83)
                    local pitch=s.model.columns and 31 or 40
                    P.fitRows(s,size[1],size[2])
                    P.measurePairs(s,size[1],size[2],size[3],true)
                    assert(s.pageCapacity*pitch<=size[3],screen)
                    roundTrip(s)
                end
            end
        """)

    def test_editors_keep_measured_capacity_when_filter_is_empty(self):
        self.vm.execute("""
            for _,key in ipairs({'buildSpecies','buildSkills'}) do
                local s=make('builds',237)
                s.model.key=key
                P.fitRows(s,560,920)
                assert(P.fixedPager(s.model))
                P.measurePairs(s,560,920,231,true)
                assert(s.pageCapacity==7)
                local measurement=s.measuredList
                P.filter(s,'no matching monster')
                assert(#P.page(s)==0)
                P.filter(s,'')
                assert(s.measuredList==measurement and #P.page(s)==7)
                roundTrip(s)
                P.fitRows(s,640,920)
                assert(not s.measuredList)
            end
        """)

    def test_talent_filters_keep_row_pitch_until_window_resize(self):
        self.vm.execute("""
            for _,screen in ipairs({'goals','quotas'}) do
                local s=make(screen,319)
                s.model.facets={{id='all'},{id='owned'}}
                for i,row in ipairs(s.model.rows) do row.facets={owned=i<=237} end
                local pitch=s.model.columns and 31 or 40
                P.fitRows(s,812,1120)
                assert(P.fixedPager(s.model))
                -- Measuring a single search hit must not cap later lists to one row.
                P.filter(s,'Item 319')
                P.measurePairs(s,812,1120,474,true)
                local size=math.floor(474/pitch)
                assert(#P.page(s)==1 and s.pageCapacity==size)
                P.filter(s,'')
                P.facet(s,'owned')
                P.fitRows(s,812,1120)
                local rows,total,n=P.page(s)
                assert(#rows==size and n==237 and total==math.ceil(n/size))
                assert(not P.measurePairs(s,812,1120,474,true))
                P.fitRows(s,560,920)
                assert(not s.measuredList)
                P.measurePairs(s,560,920,231,true)
                assert(s.pageCapacity==math.floor(231/pitch))
                P.facet(s,'all')
                roundTrip(s)
            end
        """)

    def test_click_before_measurement_never_rebounds_or_skips_following_rows(self):
        self.vm.execute("""
            for _,available in ipairs({227,351}) do
                local s=make('wanted',53)
                P.fitRows(s,690,996)
                P.turnPage(s,1)
                assert(s.page==2 and s.selected==10)
                P.measurePairs(s,690,996,available,true)
                assert(s.page==2 and P.page(s)[1].id<=10)
                P.turnPage(s,-1)
                assert(s.page==1 and s.selected==1)
                roundTrip(s)
            end
        """)
