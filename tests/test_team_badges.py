"""Portrait corners, accessory checks and localized details in the Hub widget harness."""
import unittest

import test_mouse_panel
from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class TeamBadgeTests(unittest.TestCase):
    def test_gear_is_checked_by_three_fields_in_any_locale(self):
        lua = LuaRuntime()
        lua.globals().scripts = SYNTH_SCRIPTS.as_posix()
        lua.execute("""
            package.path=scripts..'/?.lua;'..package.path
            local locale=require("synth_locale")
            local gear=require("team_equipment")
            local seen={}
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local spec=require('team_accessories').get('scout',1)
                local function check(value,expected)
                    local ok,state=gear.check({accessory=value},spec)
                    assert(ok==(expected=='match') and state==expected,code..state)
                end
                check(nil,'unknown')
                check(false,'empty')
                check({crown='wisdom',plus=2,traits={249}},'unknown')
                check({plus=2,traits={249,98}},'unknown')
                check({crown='wisdom',traits={249,98}},'unknown')
                check({crown=false,plus=2,traits={249,98}},'wrong')
                check({crown='magic',plus=2,traits={249,98}},'wrong')
                check({crown='wisdom',plus=1,traits={249}},'wrong')
                check({crown='wisdom',plus=2,traits=false},'wrong')
                check({crown='wisdom',plus=2,traits={249,249}},'wrong')
                check({crown='wisdom',plus=2,traits={98,249}},'match')
                check({crown='wisdom',plus=2,traits={249,98}},'match')
                local texts={}
                for _,kind in ipairs({'training','full','owned'}) do
                    for _,equipment in ipairs({'empty','wrong','match','unknown'}) do
                        local s=gear.describe({kind=kind,gear=equipment})
                        assert(not texts[s] and locale.readableName(s))
                        texts[s]=true
                    end
                end
                local legend=gear.legend()
                assert(not seen[legend.text] and not seen[legend.label])
                seen[legend.text],seen[legend.label]=true,true
                local sections=require("workshop_guide").model("builds").rows[9].sections
                assert(sections[#sections].text==legend.text)
            end
        """)

    def test_real_buttons_keep_corners_text_and_click_target(self):
        harness = test_mouse_panel.MousePanelTests()
        harness.setUp()
        harness._run_widget_case("""
            local locale=require('synth_locale')
            local gear=require('team_equipment')
            local names=require('local_names')
            local db={species={},skills={},maxPoints={}}
            for id,n in pairs(names.species) do db.species[id]={name=n,rank='A'} end
            for id,n in pairs(names.skills) do db.skills[id]={name=n}; db.maxPoints[id]=200 end
            local gen=require('build_view')
            local b=require('build_teams').apply('team-scout',db)[1]
            local function slime(id,level,skills,accessory)
                return {id=id,kind=b.species,skills=skills,level=level,plus=70,accessory=accessory,
                    baseStats={174,678,517,1300,1067,1362},size='S',personality='冷静',
                    parents={'スライム','ピッキー'},grandparents={'スライム','ピッキー','おどるほうせき','ダークドレアム'}}
            end
            local a=slime('1',100,b.skills,{crown='wisdom',plus=2,traits={98,249}})
            local c=slime('2',99,b.skills,false)
            local e=slime('3',100,{b.skills[1]},{crown='strength',plus=2,traits={249,98}})
            props.AddChildToOverlay=props.AddChild
            function props:SetHorizontalAlignment(n) self.align=n end
            function props:SetClickMethod(n) self.method=n end
            function props:SetRenderOpacity(n) self.opacity=n end
            local textures
            function props:ImportFileAsTexture2D(_,path) if textures then return w(path) end end
            function props:SetBrushFromTexture(t) self.texture=t.kind end
            local U=require('mh.ui')
            local window=P.window
            local function verify(code,width)
                P.window=function(state,_,...) return window(state,{width=width,height=680},...) end
                if width==920 then c.accessory=nil else c.accessory=false end
                local m=gen.model({},{monsters={e,c,a}},db,{}, {})
                local row
                for _,r in ipairs(m.rows) do if r.id=='team-scout' then row=r end end
                assert(row)
                local only=require("workshop_ui").workspace(m)
                assert(V.panel(pc,only,function(action) assert(action=="select",action) end))
                local ui=V.padOwner()
                local nav=ui.nav.keys['row:team-scout']
                local function mark(tile,align,glyph,symbol)
                    assert(tile.Slot.align==align and tile.Slot.verticalAlignment==align)
                    assert(tile.width==tile.height and tile.width<=11)
                    if textures and glyph then
                        local img=assert(find(tile,'Image'),glyph)
                        assert(img.texture:find('glyph_'..glyph..'.png',1,true))
                    else assert(find(tile,'TextBlock',symbol),symbol) end
                end
                local first,second,third,last=nav[2],nav[3],nav[4],nav[5]
                assert(first.w.bg~=second.w.bg and second.w.bg~=third.w.bg)
                for i,kind in ipairs({'full','training','owned','missing'}) do
                    local member=nav[i+1]
                    local status=row.teamStatus[i]
                    assert(status.kind==kind,code..kind..status.kind)
                    assert(member.teamMember.text:find(gear.describe(status),1,true))
                    assert(member.dragSource==member.teamMember and member.latch)
                    if i<4 then
                        local overlay=member.w.children[1]
                        assert(overlay.kind=='Overlay' and overlay.visibility==U.HIT_TEST_INVISIBLE)
                        assert(#overlay.children==(i==2 and width~=920 and 2 or 3))
                        if i==2 and width==920 then mark(overlay.children[3],3,nil,'?') end
                        mark(overlay.children[2],1,i==3 and 'plus' or 'tick',i==3 and '+' or '✓')
                        if i==1 then mark(overlay.children[3],3,'gem','◆') end
                        if i==3 then mark(overlay.children[3],3,'x','×') end
                    end
                end
                first.latch.hover,first.latch.checked=true,true
                V.tick()
                assert(ui.state.inspectMember==1 and not V.confirming())
                assert(find(ui.detailBox,'TextBlock',gear.describe(row.teamStatus[1])),code)
                V.close()
            end
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                for _,width in ipairs({760,920,1140}) do
                    textures=width~=760
                    verify(code,width)
                end
            end
        """)
