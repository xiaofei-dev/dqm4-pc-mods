"""Offline checks for the in-game guide. No engine, files or save data needed."""
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class WorkshopGuideTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.lua.execute("""
            package.path=scripts..'/?.lua;'..package.path
            L=require('synth_locale')
            G=require('workshop_guide')
            P=require('mouse_panel')
        """)

    def test_build_adjustments_share_the_nine_locales(self):
        self.lua.execute("""
            local unique={}
            local T=require('training_text')
            local C=require('build_condition')
            local V=require('bridge_view')
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                local l=T.words()
                for _,hint in ipairs({l.autoItems,l.restock,l.sizeHelp,l.natureHelp,C.adjustmentNote(),V.words()[5]}) do
                    assert(L.readableName(hint) and not unique[hint],code)
                    unique[hint]=true
                end
                assert(l.restock and l.autoItems and l.restock~=l.sold,code)
                assert(l.autoItems:find(L.t('毕业制作','Monster builds')..' · ',1,true)==1,code)
                if code=='zh-Hans' then
                    assert(l.restock=='去买' and C.adjustmentNote():find('库存'))
                    assert(l.autoItems=='毕业制作 · 自动使用道具')
                    assert(l.sizeHelp:find('新抓的培养材料') and l.natureHelp:find('新抓的培养材料'))
                    assert(V.words()[5]:find('中间代也按设置'))
                elseif code=='en' then
                    assert(l.autoItems=='Monster builds · Auto-use items')
                    assert(l.sizeHelp:find('newly recruited parents') and l.natureHelp:find('newly recruited parents'))
                end
            end
        """)

    def test_complete_localized_sections_and_current_shortcuts(self):
        self.lua.execute("""
            local codes=L.option('').values
            local ids={'start','rules','goals','reserves','monsters','review','recovery','gamepad','builds'}
            local starts={}
            assert(#codes==9 and G.button()=='Guide')
            for _,code in ipairs(codes) do
                L.set(code)
                local m=G.model('preview')
                assert(m.screen=='guide' and m.title==G.button() and m.selectedId=='start',code)
                assert(utf8.len(m.title)<=14 and #m.rows==#ids,code)
                local intro=m.rows[1].sections[1].text
                for _,hint in ipairs({L.t("配种后的命名 → 略过","Naming after synthesis → Skip"),
                    L.t("配种后送至寄放所 → 自动","Send to the paddock after synthesis → Auto")}) do
                    assert(intro:find(hint,1,true),code)
                end
                assert(not starts[intro],code..' duplicate localized introduction')
                starts[intro]=true
                for i,row in ipairs(m.rows) do
                    local count=row.id=='builds' and 6 or row.id=='gamepad' and 4 or 3
                    assert(row.id==ids[i] and row.label==row.heading and #row.sections==count,code)
                    assert(L.readableName(row.label) and utf8.len(row.label)<=26,code..' '..row.label)
                    for _,section in ipairs(row.sections) do
                        assert(section.role=='value' and L.readableName(section.label),code)
                        assert(L.readableName(section.text),code..' '..row.id)
                        assert(not (section.label..section.text):find('F'..'10',1,true),code)
                    end
                end
                for _,s in ipairs(m.rows[5].sections) do
                    assert(s.label~='Keep species' and s.label~='永久保留',code)
                end
                local start=m.rows[1].sections
                local plus=require('priority_view').options().enhancement
                local words=require('reserve_controls').words()
                local rules=m.rows[2].sections
                assert(rules[1].text:find(require('priority_view').plusCheckboxHelp(),1,true),code)
                for _,hint in ipairs({words[2],words[6],words[7],words[8],plus.help}) do
                    assert(rules[3].text:find(hint,1,true),code..' '..hint)
                end
                local reserves=m.rows[4].sections
                local prefix=words[1]..' → '
                local talents=m.rows[3]
                local title=L.t('技能预留','Talent reserves')
                local buildPath=L.t('怪物','Monsters')..' → '..L.t('毕业制作','Monster builds')
                assert(talents.label==title,code..' '..title)
                assert(talents.sections[1].text:find('Home',1,true),code)
                assert(talents.sections[1].text:find('0',1,true),code)
                assert(talents.sections[2].text:find('SP',1,true),code)
                assert(talents.sections[3].label==buildPath,code)
                assert(require('hover_actions').action('skills'):find(buildPath,1,true),code)
                assert(reserves[1].label:find(title..' → '..L.t('预留','Minimum'),1,true),code)
                assert(reserves[1].text:find(require('priority_view').xReserveHelp(),1,true),code)
                assert(reserves[2].label=='F2 · '..L.t('已锁亲本','Locked parents'),code)
                assert(reserves[3].label==L.t('解除材料预留','Release materials'),code)
                assert(reserves[3].text:find(prefix..L.t('已锁亲本','Locked parents'),1,true),code)
                assert(m.rows[5].sections[2].text:find(prefix..L.t('毕业和图鉴预留','Build & dex reserves'),1,true),code)
                assert(start[1].label:find('F6',1,true),code)
                assert(start[3].label=='F9 · '..L.t('核对所选配对','Review selected pairs'),code)
                assert(m.rows[6].sections[3].text:find('latest.zip',1,true),code)
                assert(m.rows[7].sections[1].label:find('F8',1,true),code)
                assert(m.rows[7].sections[2].label:find('F5',1,true),code)
            end
        """)

    def test_rebound_keys_and_parent_report_are_explained_in_each_language(self):
        self.lua.execute("""
            local tips=require('hover_actions')
            local pad=require('pad_copy')
            L.setKeys('Num 3','Pause')
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                local rows=G.model('preview').rows
                local setup=rows[1].sections[1].text
                for _,s in ipairs({'Num 3','Pause','F4','Mod Hub','Synthesis Assist'}) do
                    assert(setup:find(s,1,true),code..' '..s)
                end
                assert(not setup:find('F[56]'),code)
                local entry=rows[1].sections[2].text
                local help=tips.action('eligibility','preview')
                assert(entry:find(L.t('详情','Details'),1,true) and entry:find(help,1,true),code)
                assert(not help:find('50',1,true),code)
                local pairs=rows[5].sections[2].text
                assert(pairs:find(L.t("怪物路线","Monster routes"),1,true),code)
                assert(pairs:find(tips.action("facet_monsterRoute","preview"),1,true),code)
                local gamepad=rows[8].sections
                for _,hint in ipairs({pad.description(),gamepad[1].text,setup,rows[5].sections[3].text}) do
                    assert(hint:find('L3',1,true) and hint:match('L3.-1[^.,%d]'),code..' '..hint)
                    assert(not hint:match('[01][.,][82]'),code..' '..hint)
                end
                assert(gamepad[3].text:find('B',1,true) and pad.legend('number'):find('A/B',1,true),code)
            end
        """)

    def test_field_task_shortcuts_share_the_saved_setting_and_follow_the_keyboard_binding(self):
        self.lua.execute("""
            local pad=require('pad_copy')
            local seen={}
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                L.setKeys('F6','F5')
                local original=pad.fieldHelp()
                assert(original:find('F6',1,true) and not seen[original],code)
                seen[original]=true
                L.setKeys('Num 3','Pause')
                local help=pad.fieldHelp()
                local rows=G.model('gamepad').rows
                local field=rows[8].sections[4]
                assert(field.label==L.t('抓怪指引','Scouting guide') and field.text==help,code)
                assert(rows[5].sections[3].text:find(help,1,true),code)
                assert(not help:find('F6',1,true) and help:match('L3.-1[^.,%d]'),code)
                for _,key in ipairs({'L3','F2','F4','Num 3','PgUp','PgDn'}) do
                    assert(help:find(key,1,true),code..' '..key)
                end
                local _,count=rows[8].sections[1].text:gsub('L3','')
                assert(count==2,code)
                if code=='zh-Hans' then
                    assert(help:find('保存到 F4',1,true) and help:find('键盘按 Num 3',1,true),code)
                end
            end
        """)

    def test_review_explains_both_columns_and_localizes_each_empty_state(self):
        self.lua.execute("""
            local seen={}
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                local info=G.model('review').rows[6].sections[1].text
                assert(info:find('+',1,true) and info:find('−',1,true) and info:find('SP',1,true),code)
                local up=L.t('本批没有净新增的技能。','No net talent gains in this batch.')
                local down=L.t('本批没有净减少的技能。','No net talent losses in this batch.')
                for _,line in ipairs({up,down}) do
                    assert(L.readableName(line) and not seen[line],code..' '..line)
                    seen[line]=true
                end
            end
        """)

    def test_builds_topic_matches_menu_and_rebound_search_in_each_language(self):
        self.lua.execute("""
            L.setKeys('Num 3','Pause')
            local seen={}
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                local m=G.model('builds')
                local topic
                for _,row in ipairs(m.rows) do
                    if row.id==m.selectedId then topic=row end
                end
                local title=L.t('毕业制作','Monster builds')
                assert(topic.id=='builds' and topic.label==title,code)
                local s=topic.sections
                assert(s[1].text:find(L.t('怪物','Monsters')..' → '..title,1,true),code)
                assert(s[1].text:find('4') and not seen[s[1].text],code)
                seen[s[1].text]=true
                assert(s[2].label:find('Num 3',1,true) and s[2].text:find('F9',1,true),code)
                assert(s[3].text:find('+100',1,true),code)
                local fields=require('wanted_view').controls({wantedEnabled=true}).fields
                local labels={}
                for _,field in ipairs(fields) do labels[field.id]=field.label end
                assert(s[4].label==labels.buildTrain and #s[4].text>0,code)
                local l=require('training_text').words()
                assert(s[5].label==l.open and s[5].text:find(l.pointHelp,1,true) and s[5].text:find('Num 3',1,true),code)
                for _,hint in ipairs({l.autoItems,l.sizeHelp,l.natureHelp,l.buy}) do
                    assert(L.readableName(hint) and s[5].text:find(hint,1,true),code)
                end
                if code=='zh-Hans' then
                    assert(s[3].text:find('每次毕业合成（含中间代）') and s[3].text:find('体型种子'))
                    assert(l.buy:find('枯木之国道具店') and l.natureHelp:find('不自动购买或使用属性种子'))
                    assert(l.points:find('毕业后'))
                end
                local fromSettings=G.model('monsterSettings')
                assert(fromSettings.selectedId=='monsters',code)
                for _,row in ipairs(fromSettings.rows) do
                    if row.id=='monsters' then
                        assert(row.label==L.t('图鉴目标','Monsterpedia goals'),code)
                        assert(row.sections[1].text:find(fields[1].label,1,true),code)
                        assert(row.sections[1].text:find(fields[2].label,1,true),code)
                        assert(row.sections[1].text:find(labels.monsterConsent,1,true),code)
                        assert(row.sections[1].text:find(L.t('只考虑两条技能树','Exactly two talent trees'),1,true),code)
                        local goals=row.sections[2].text
                        assert(goals:find(L.t('全部评级','All ranks'),1,true),code)
                        assert(goals:find('4') and goals:find('G') and goals:find('X'),code)
                        assert(row.sections[3].text:find('7') and row.sections[3].text:find('2'),code)
                    end
                end
                assert(s[3].text:find(labels.buildMaxPlus,1,true),code)
            end
        """)

    def test_context_navigation_on_smallest_panel_is_read_only(self):
        self.lua.execute("""
            local sources={preview='start',status='start',unknown='start',settings='rules',
                goals='goals',skills='goals',quotas='goals',['quota-12']='goals',
                reserves='reserves',locks='reserves',wanted='monsters',wantedDone='monsters',
                routeReserves='reserves',monsterSettings='monsters',
                confirm='review',review='review',recovery='recovery',gamepad='gamepad',builds='builds'}
            for source,id in pairs(sources) do
                local calls=0
                local m=G.model(source)
                local state=P.bind(nil,m,function(action) assert(action=='select'); calls=calls+1 end)
                P.fitRows(state,440,760)
                assert(P.selected(state).id==id and calls==0,source)
                for _=1,#m.rows do P.select(state,P.navigate(state,'down')) end
                assert(P.selected(state).id==id and calls==#m.rows,source)
            end
        """)

    def test_gamepad_chapter_is_complete_for_every_language(self):
        self.lua.execute("""
            local seen={}
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                local m=G.model('gamepad')
                assert(m.selectedId=='gamepad' and m.pageSize==#m.rows,code)
                local steps=m.rows[8].sections
                local nav=steps[1].label..' '..steps[1].text
                local actions=steps[2].text
                local input=steps[3].text
                for _,text in ipairs({nav,actions,input}) do
                    assert(not seen[text],code..' duplicate paragraph')
                    seen[text]=true
                end
                assert(not nav:find('R3',1,true),code)
                for _,button in ipairs({'L3','LB/RB','LT/RT'}) do
                    assert(nav:find(button,1,true),code..'/'..button)
                end
                for _,button in ipairs({'A','B','X','Y','Menu','View'}) do
                    assert(actions:find(button,1,true),code..'/'..button)
                end
                for _,button in ipairs({'-10','+10','A','Steam Deck','Steam+X'}) do
                    assert(input:find(button,1,true),code..'/'..button)
                end
            end
        """)

    def test_reopening_and_switching_language_retains_no_old_selection_or_edits(self):
        self.lua.execute("""
            local prior=G.model('recovery')
            prior.rows[1].sections[1].text='modified'
            L.set('zh-Hans')
            local m=G.model()
            assert(G.button()=='使用说明' and m.rows[1].label=='快速上手')
            assert(m.selectedId=='start' and prior.selectedId=='recovery')
            L.set('en')
            assert(G.model().rows[1].sections[1].text~='modified')
        """)


if __name__ == "__main__":
    unittest.main()
