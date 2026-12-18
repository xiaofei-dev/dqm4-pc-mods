"""Check the passive area map hint and delayed key dispatch without the game."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import MAP_SCRIPTS


class MapFilterView(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.globals().scripts = MAP_SCRIPTS.as_posix()
        self.lua.execute("""
            package.path=scripts..'/?.lua;'..package.path
            print=function() end
            local serial,methods=0,{}
            function widget(kind)
                serial=serial+1
                return setmetatable({id=serial,kind=kind,Font={FontObject='localized'},shown=true},
                    {__index=methods})
            end
            function methods:IsValid()
                assert(not inputThread,'UObject accessed during key dispatch')
                if self.expired then error('expired wrapper') end
                return not self.dead
            end
            function methods:IsVisible() return self.shown end
            function methods:IsA(cls) return self.kind==cls.kind end
            function methods:GetAddress() return self.id end
            function methods:GetOuter() return tree end
            function methods:GetParent() return self.parent end
            function methods:SetVisibility(v) assert(v==3 or v==1); self.visibility=v end
            function methods:SetText(v) self.text=v; writes=writes+1 end
            function methods:SetFont(f) assert(f.FontObject=='localized' and f.Size==14) end
            function methods:SetContent(w) self.content=w end
            function methods:SetPadding(p) end
            function methods:SetVerticalAlignment(v) end
            function methods:SetColorAndOpacity(c) end
            function methods:SetBrushColor(c) end
            function methods:SetPosition(p) self.pos=p end
            function methods:SetAutoSize(v) self.auto=v end
            function methods:SetZOrder(z) self.z=z; if broken then error('changing layout') end end
            function methods:AddChildToHorizontalBox(w)
                if self.first then self.second=w else self.first=w end
                return widget('cell')
            end
            function methods:AddChildToCanvas(w)
                assert(self~=zooming,'chip attached inside the moving map')
                self.child=w
                w.parent=self
                w.slot=widget('slot')
                return w.slot
            end
            function methods:RemoveFromParent()
                if self.parent then self.parent.child=nil; self.parent=nil end
            end
            tree=widget('WidgetTree')
            menu=widget('UIMapWidget')
            panel=widget('CanvasPanel')
            zooming=widget('CanvasPanel')
            menu._map_range,menu._map_image_canvas=panel,zooming
            ctx={widget=menu,pinCanvas=zooming}
            created,writes,calls=0,0,0
            function StaticFindObject(p) return widget(p:match('[^.]+$')) end
            function StaticConstructObject(cls,outer)
                assert(outer==tree)
                created=created+1
                return widget(cls.kind)
            end
            function FText(t) return t end
            function RegisterKeyBind(key,cb) assert(key==118 and not keydown); keydown=cb end
            function ExecuteInGameThread(cb) queued=cb end
            function press()
                queued=nil
                inputThread=true
                keydown()
                inputThread=false
            end
            function start()
                Key={F7=118}
                assert(view.bind(function() calls=calls+1 end))
                assert(not view.bind(function() end))
            end
            locale=require('ui_locale')
            translations=0
            local original=locale.t
            locale.t=function(...)
                translations=translations+1
                return original(...)
            end
            view=require('map_filter_view')
            locale.t=original
        """)

    def open_maps(self):
        # Run the actual settings callback, collection merge, category mask,
        # quick filter and key handler, replacing only data providers and pins.
        self.lua.execute("""
            local function noop() end
            Key={F7=118}
            package.loaded['modhub.client']={register=function(s) schema=s end,
                onApply=function(f) apply=f end,status=function(text) lastStatus=text end,tick=noop}
            local world=widget('World')
            function world:GetFName()
                return {ToString=function() return 'PL_wm005_dungeon00_00' end}
            end
            local function context(id)
                local sheet=id==38 and (activeSheet or 'wm005_dungeon00_00') or 'wm005_dungeon00_01'
                return {world=world,widget=menu,sheetRows={{key=sheet}},mapId=id,
                    sheetKey=sheet,sheetBaseKey=sheet}
            end
            page=38
            package.loaded.minimap_view={clear=noop,refresh=function(_,needPins)
                if hiddenHUD then return end
                local c=context(38)
                if not needPins then c.sheetKey,c.sheetBaseKey,c.sheetRows=nil,nil,nil end
                return c
            end}
            local area={clear=noop}
            area.refresh=function()
                if type(page)=='string' then area.stage=page; return end
                area.stage='native-icons'
                return context(page)
            end
            package.loaded.fullmap_view=area
            resets=0
            package.loaded.mimic_visibility={pollScout=noop,resetScout=noop,reset=function() resets=resets+1 end}
            local function summary(rows)
                local names={}
                for i,r in ipairs(rows) do
                    local icon=require('map_icons').name(r)
                    if icon=='mini-medal' then assert(i<=2,'medals did not load first') end
                    names[i]=r.id
                end
                table.sort(names)
                return table.concat(names,',')
            end
            local function totals(rows)
                local boxes,wood,medals=0,0,0
                for _,r in ipairs(rows) do
                    if r.kind=='chest' then boxes=boxes+1 end
                    if r.wood then wood=wood+1 end
                    if require('map_icons').name(r)=='mini-medal' then medals=medals+1 end
                end
                return boxes,#rows-boxes,wood,medals
            end
            package.loaded.map_pins={
                new=function(only)
                    assert(not only,'area renderer still excludes other categories')
                    return {reset=function() shownArea='' end,
                        draw=function(c,rows) shownArea=summary(rows); return totals(rows) end}
                end,
                reset=function() shownMini='' end,
                draw=function(c,rows) shownMini=summary(rows); return totals(rows) end}
            local info={gold1={medal=true},gold2={dynamic=true,medalIndices={[0]=true}},
                pot={symbol='ツボ',hasItem=true,item='やくそう'}}
            package.loadlib=function() return function(_,key)
                return false,key=='gold2' and 0 or nil
            end end
            package.loaded.mapitems={reset=noop,snapshot=function(_,boxes,gather,c)
                assert(c.mapId==38,'borrowed local actors for another floor')
                local rows={}
                local function add(id,kind,sprite)
                    rows[#rows+1]={id=id,placementId=id,kind=kind,sprite=sprite,wood=sprite=='crate'}
                end
                if boxes then
                    add('red','chest','chest')
                    add('wood','chest','crate')
                    add('gold1','chest','chest')
                    if medalAbove then rows[#rows].z=900 end
                end
                if gather then
                    if layered then
                        local function visible(_,_,z) return z~=900 end
                        if c.isMinimap then c.onMinimapFloor=visible else c.onFieldFloor=visible end
                        rows[#rows+1]={id='other-floor',kind='gather',sprite='bag',z=900}
                    end
                    for _,id in ipairs({'leaf','ore','bag','barrel','bottle','pot','book','dresser'}) do
                        add(id,'gather',id)
                    end
                    add('gold2','gather','bag')
                    if duplicateActor then add('gold2','gather','bag') end
                end
                return rows
            end}
            package.loaded.fullmap_chests={reset=noop,observeLivePickup=noop,
                sheetForMap=function(id) return context(id).sheetKey end,
                collectibleInfo=function(k) return info[k] end,
                isMedal=function(k) return k=='gold1' or k=='gold2' end,
                nearby=function() return {} end,
                snapshot=function(c)
                    if c.mapId==39 then return {{id='upstairs',kind='gather',medal=true}} end
                    return {{id='gold1',kind='chest',medal=true}}
                end}
            RegisterLoadMapPreHook=function(fn) travel=fn end
            LoopInGameThreadWithDelay=function(ms,fn) if ms==50 then tick=fn else heartbeat=fn end end
            dofile(scripts..'/main.lua')
            shownMini,shownArea='',''
            local groups={{'gold1','gold2'},{'red'},{'wood'},{'leaf','ore'},
                {'bag','barrel','book','bottle','dresser','pot'}}
            function expected(mask)
                local ids={}
                for i,list in ipairs(groups) do
                    if mask & (1<<(i-1))~=0 then
                        for _,id in ipairs(list) do ids[#ids+1]=id end
                    end
                end
                table.sort(ids)
                return table.concat(ids,',')
            end
            function configure(mini,full,active,changed)
                local values={zoom=1.8,mapIconSize=2.75,language=language}
                for i,key in ipairs({'medals','chests','wood','gather','containers'}) do
                    values[key]=mini & (1<<(i-1))~=0
                    values['map'..key:sub(1,1):upper()..key:sub(2)]=full & (1<<(i-1))~=0
                end
                apply(values,active~=false,changed); tick()
            end
            function cycle()
                press(); assert(queued); queued(); tick()
            end
        """)

    def test_hub_interruption_stops_both_maps_and_travel_discards_mimic_cache(self):
        self.open_maps()
        self.lua.execute("""
            configure(31,31)
            assert(shownMini==expected(31) and shownArea==expected(31))
            local client=package.loaded['modhub.client']
            local good=client.tick
            client.tick=function() error('shared state unavailable') end
            heartbeat(); tick()
            assert(shownMini=='' and shownArea=='' and resets==1)
            client.tick=good
            heartbeat();tick()
            assert(shownMini==expected(31) and shownArea==expected(31))
            travel()
            assert(resets==2)
            configure(31,31,false)
            assert(resets==3)
            client.tick=function() error('shared state unavailable') end
            heartbeat();tick()
            client.tick=good
            heartbeat();tick()
            assert(shownMini=='' and shownArea=='')
        """)

    def test_switching_language_keeps_each_f7_filter_until_map_options_change(self):
        self.open_maps()
        self.lua.execute("""
            language='en'
            configure(31,31)
            for i,mask in ipairs({1,6,8,16,31}) do
                cycle()
                assert(shownArea==expected(mask),shownArea)
                for _,code in ipairs({'zh-Hans','ja','de','auto','en'}) do
                    language=code
                    configure(31,31,true,{'language'})
                    assert(shownArea==expected(mask),code..' '..shownArea)
                end
            end
            cycle()
            configure(31,8)
            assert(shownArea==expected(8),shownArea)
        """)

    def test_status_counts_each_visible_medal_once_and_refreshes_after_closing_the_area_map(self):
        self.open_maps()
        self.lua.execute("""
            duplicateActor=true
            local function verify(mini,area,pattern)
                configure(mini,area)
                for i=1,10 do tick() end
                assert(lastStatus and lastStatus:match(pattern),lastStatus)
            end
            for _,code in ipairs({'en','de','fr','it','es','zh-Hans','zh-Hant','ja','ko'}) do
                language=code
                page='no-menu'
                verify(1,31,'1%.8×%D+2%D+2%D*$')
                verify(16,31,'1%.8×%D+6%D+0%D*$')
                page=38
                verify(1,31,'^%D+12%D+2%D*$')
                cycle()
                for i=1,10 do tick() end
                assert(lastStatus:match('^%D+2%D+2%D*$'),lastStatus)
                page='no-menu'
                for i=1,10 do tick() end
                assert(lastStatus:match('1%.8×%D+2%D+2%D*$'),lastStatus)
                verify(0,0,'1%.8×$')
                verify(1,31,'1%.8×%D+2%D+2%D*$')
                configure(1,31,false)
                for i=1,10 do tick() end
                assert(lastStatus=='')
            end
        """)

    def test_streamed_floor_uses_the_live_sheet_and_filters_other_levels_on_both_maps(self):
        self.open_maps()
        self.lua.execute("""
            layered=true
            configure(0,31)
            assert(shownArea==expected(31),shownArea)
            activeSheet='wm005_dungeon00_02'
            configure(31,31)
            assert(shownMini==expected(31) and shownArea==expected(31),shownArea)
            page=39
            tick()
            assert(shownArea=='upstairs',shownArea)
        """)

    def test_area_live_floor_is_independent_of_minimap_categories_and_temporary_hud_hiding(self):
        self.open_maps()
        self.lua.execute("""
            layered=true
            activeSheet='wm005_dungeon00_02'
            for _,mini in ipairs({0,8,2,31}) do
                configure(mini,31)
                assert(shownArea==expected(31),'streamed floor '..mini..' '..shownArea)
                hiddenHUD=true
                for i=1,24 do tick() end
                assert(shownArea==expected(31),'hidden HUD '..mini..' '..shownArea)
                page=39; tick()
                assert(shownArea=='upstairs','wrong floor '..mini..' '..shownArea)
                page=38; hiddenHUD=false
            end
            hiddenHUD=true; travel(); tick()
            assert(shownArea=='gold1','travel kept the old floor')
        """)

    def test_all_switch_combinations_are_independent_between_maps(self):
        self.open_maps()
        self.lua.execute("""
            for mask=0,31 do
                configure(mask,31-mask)
                assert(shownMini==expected(mask),'minimap '..mask..' '..shownMini)
                assert(shownArea==expected(31-mask),'area '..(31-mask)..' '..shownArea)
            end
            configure(1,1)
            assert(shownMini=='gold1,gold2' and shownArea==shownMini)
            configure(31,31,false)
            assert(shownMini=='' and shownArea=='' and not panel.child)
        """)

    def test_active_floor_cannot_regain_a_hidden_medal_from_a_heightless_design_row(self):
        self.open_maps()
        self.lua.execute("""
            layered,medalAbove=true,true
            configure(1,1)
            assert(shownMini=='gold2' and shownArea=='gold2','cached '..shownArea)
            configure(0,1)
            assert(shownArea=='gold2','map only '..shownArea)
            page=39; tick()
            assert(shownArea=='upstairs')
        """)

    def test_two_live_actors_for_one_placement_make_one_pin_per_map(self):
        self.open_maps()
        self.lua.execute("""
            duplicateActor=true
            configure(1,1)
            assert(shownMini==expected(1) and shownArea==expected(1))
        """)

    def test_area_key_cycles_only_enabled_groups_and_resets_on_close(self):
        self.open_maps()
        self.lua.execute("""
            configure(31,31)
            for _,mask in ipairs({1,6,8,16,31}) do
                cycle()
                assert(shownArea==expected(mask) and shownMini==expected(31))
            end
            configure(8,21)
            for _,mask in ipairs({1,4,16,21,1}) do
                cycle()
                assert(shownArea==expected(mask) and shownMini==expected(8))
            end
            page='no-menu'
            tick(); press()
            assert(not queued and not panel.child and shownArea=='')
            page=38; tick()
            assert(shownArea==expected(21))
        """)

    def test_map_key_rechecks_floor_and_rejects_keys_during_travel(self):
        self.open_maps()
        self.lua.execute("""
            configure(31,31)
            cycle(); assert(shownArea==expected(1))
            press(); page=39; queued(); tick()
            assert(shownArea=='upstairs' and shownMini==expected(31))
            page='no-sheet'; tick()
            assert(shownArea=='' and not panel.child)
            page=38; tick()
            assert(shownArea==expected(1))
            press(); travel(); queued(); tick()
            assert(shownArea==expected(31))
            press(); page='no-menu'; queued(); tick(); page=38; tick()
            assert(shownArea==expected(31))
        """)

    def test_hub_menu_rebound_to_f7_takes_precedence(self):
        self.open_maps()
        self.lua.execute("""
            configure(31,31)
            local key="F7"
            require('language_follow').hubRoot=function() return "Mods/ModHub/" end
            package.loaded['mh.store']={loadFile=function(path)
                assert(path=="Mods/ModHub/settings/ModHub.lua")
                return {values={["menu.key"]=key}}
            end}
            cycle(); assert(shownArea==expected(31))
            key="F4"
            cycle(); assert(shownArea==expected(1))
        """)

    def test_queued_f7_does_not_cross_a_pause_between_two_map_refreshes(self):
        self.open_maps()
        self.lua.execute("""
            configure(31,31)
            cycle(); assert(shownArea==expected(1))
            press(); assert(queued)
            apply({zoom=1.8,mapMedals=true},false)
            assert(not panel.child)
            configure(31,31)
            queued(); tick()
            assert(shownArea==expected(31) and shownMini==expected(31))
            cycle(); assert(shownArea==expected(1))
        """)

    def test_partial_005_options_keep_the_original_medal_sources(self):
        self.open_maps()
        self.lua.execute("""
            apply({zoom=1.8,chests=true,gather=false,mapChests=true},true); tick()
            assert(shownMini=='gold1,red,wood' and shownArea==expected(7))
            apply({zoom=1.8,chests=false,gather=true,mapChests=false},true); tick()
            assert(shownMini=='bag,barrel,book,bottle,dresser,gold2,leaf,ore,pot' and shownArea=='')
            apply({zoom=1.8,chests=false,gather=false,mapChests=false},true); tick()
            assert(shownMini=='' and shownArea=='')
        """)

    def test_passive_chip_is_reused_across_modes_languages_and_pan(self):
        self.lua.execute("""
            start()
            view.draw(ctx,'configured')
            local chip=panel.child
            local row=chip.content
            for _,w in ipairs({chip,row,row.first,row.first.content,row.second}) do
                assert(w.visibility==3)
            end
            assert(chip.slot.auto and chip.slot.z>0 and row.first.content.text=='F7')
            local initial=created
            local count=writes
            for _=1,50 do view.draw(ctx,'configured') end
            assert(writes==count)
            for _,code in ipairs({'en','fr','es','it','de','zh-Hans','zh-Hant','ko','ja'}) do
                locale.set(code)
                local labels={}
                for _,mode in ipairs({'configured','medals','chests','gather','containers'}) do
                    view.draw(ctx,mode)
                    assert(not labels[row.second.text] and row.second.text~='')
                    labels[row.second.text]=true
                end
                assert(created==initial and panel.child==chip)
            end
            locale.set('zh-Hans')
            view.draw(ctx,'medals',{confirmed=2,pending=1,taken=4,other=3,missing=1,encounters=2})
            assert(row.second.text:find('小徽章',1,true))
            assert(row.second.text:find('确定 2   ? 待确认 1   本轮未出 3   已搜 4',1,true))
            assert(row.second.text:find('未定位 1',1,true))
            assert(row.second.text:find('! 拟态箱 2',1,true))
            view.draw(ctx,'medals',{confirmed=0,pending=0,taken=5,other=5,missing=0})
            assert(not row.second.text:find('未定位',1,true))
            menu._map_range=widget('CanvasPanel')
            view.draw(ctx,'medals')
            assert(not panel.child and menu._map_range.child)
            view.reset()
            assert(not menu._map_range.child)
        """)

    def test_caption_cache_tracks_mutable_counts_locale_and_host(self):
        self.lua.execute("""
            start()
            local c={confirmed=1,pending=2,taken=3,other=4,missing=0}
            view.draw(ctx,'medals',c)
            local row=panel.child.content
            local initial=translations
            assert(initial>0)
            for _=1,1000 do view.draw(ctx,'medals',c) end
            assert(initial==translations)
            for _,key in ipairs({'confirmed','pending','other','taken','missing','encounters'}) do
                local previous=row.second.text
                c[key]=(c[key] or 0)+1
                view.draw(ctx,'medals',c)
                assert(previous~=row.second.text,key)
            end
            locale.set('zh-Hans')
            view.draw(ctx,'medals',c)
            assert(row.second.text:find('确定 2',1,true))
            panel.child:RemoveFromParent()
            view.draw(ctx,'medals',c)
            assert(panel.child.content~=row and panel.child.content.second.text==row.second.text)
            view.draw(ctx,'medals')
            assert(not panel.child.content.second.text:find('确定',1,true))
        """)

    def test_key_only_runs_inside_the_same_visible_map_session(self):
        self.lua.execute("""
            start()
            press(); assert(not queued)
            view.draw(ctx,'configured')
            press(); assert(calls==0); queued(); assert(calls==1)
            press(); menu.shown=false; queued(); assert(calls==1)
            menu.shown=true
            press(); view.reset(); view.draw(ctx,'chests'); queued(); assert(calls==1)
            press(); menu.dead=true; queued(); assert(calls==1)
            view.draw(ctx,'gather')
            press(); assert(not queued and not panel.child)
        """)

    def test_optional_input_and_expired_widgets_recover_without_orphaned_chips(self):
        self.lua.execute("""
            assert(not view.bind(function() end))
            view.draw(ctx,'configured'); assert(not panel.child)
            start()
            broken=true
            view.draw(ctx,'configured')
            assert(not panel.child)
            broken=false
            for _=1,22 do view.draw(ctx,'configured') end
            local old=assert(panel.child)
            old.content.second.expired=true
            view.draw(ctx,'gather')
            assert(not panel.child and old.visibility==1)
            for _=1,22 do view.draw(ctx,'gather') end
            assert(panel.child and panel.child~=old)
            view.draw(nil,'configured')
            assert(not panel.child)
            menu._map_range=widget('SizeBox')
            menu._map_range.parent=panel
            view.draw(ctx,'configured')
            assert(panel.child)
            view.reset(); view.reset()
        """)
