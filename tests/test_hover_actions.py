"""Check the actual workshop hover strings, without starting the game."""
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class HoverActionTests(unittest.TestCase):
    def setUp(self):
        vm = self.vm = LuaRuntime()
        vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            locale=require('synth_locale')
            H=require('hover_actions')
        """)

    def test_all_actions_in_each_language_in_one_session(self):
        self.vm.execute("""
            local screens={
                preview='tabPreview settings skills monsters reserves guide recovery toggle all filter_all filter_upgrades filter_graduates facet_monsterRoute facet_material facet_newEntry facet_evolved',
                settings='parents priorities minLevel maxPlus maxPointGap onlyTwoSkills protectFavorite protectTeam allowMaxPlus unlimited applySettings discovery enhancement diversity talents rank raise lower reset',
                goals='goals searchQuery clearQuery costFilter lessQuota editQuota moreQuota toggleQuotas facet_all facet_owned facet_missing facet_fusion',
                locks='unlock',
                quotas='routeReserves quotas locks editQuota toggleQuotas facet_all facet_owned facet_missing',
                ['quota-123']='copies applyQuota defaultQuota quotas',
                wanted='wanted wantedEnabled enableWanted disableWanted toggleWantedLimits addWanted removeWanted facet_selected facet_unselected facet_collected rankFilter search planTree treeLock lineagePreview',
                monsterSettings='monsterConsent hideMonsters allowMonsters toggleBuildTrain',
                review='talents offspring skillDetail excludePair excludeReviewPair backToTotals confirmBatch costFilter',
                recovery='resume discard',
                running='stop',
            }
            local english={}
            local function check(code,key,text)
                assert(type(text)=='string' and text:find('%S'),code..'/'..key)
                assert(utf8.len(text) and not text:find(utf8.char(0xfffd),1,true),key)
                assert(not text:find('[%c]') and not text:find('%%[ds]'),key)
                assert(utf8.len(text)<=170,code..'/'..key..'/'..text)
                if code=='en' then english[key]=text
                else assert(text~=english[key],code..'/'..key..' fell back to English') end
            end
            local codes=locale.option('').values
            assert(#codes==9 and codes[1]=='en')
            for _,code in ipairs(codes) do
                locale.set(code)
                check(code,'setting',H.setting())
                check(code,'description',H.description())
                for screen,ids in pairs(screens) do
                    for id in ids:gmatch('%S+') do
                        check(code,screen..'/'..id,H.action(id,screen))
                    end
                end
                assert(H.action('all','preview')~=H.action('confirmBatch','preview'))
                assert(H.action('filter_all','preview')~=H.action('facet_all','quotas'))
                assert(H.action('filter_upgrades','preview')~=H.action('facet_evolved','preview'))
                assert(H.action('facet_owned','goals')==H.action('facet_owned','quotas'))
                assert(H.action('facet_missing','goals')==H.action('facet_missing','quotas'))
                assert(locale.t('　· 当前方案',' · Current plan')~=locale.t('　出战',' · Active'),code)
                local model=require('wanted_view').model({monsters={},registered={}},{species={}},
                    {wantedEnabled=true,wantedSpecies={},wantedIgnoreLimits=true})
                assert(not model.fields and H.action('toggleWantedLimits','monsterSettings')==model.routeCaption,code)
                assert(H.action('lessQuota','goals')==H.action('copies','quota-1'))
                assert(H.action('moreQuota','goals')==H.action('copies','quota-1'))
                assert(H.action('quotas','quotas')~=H.action('quotas','quota-1'))
                for _,id in ipairs({'route','reserve','copies','target','cleanup','browseCleanup','facet_reserved','facet_lineStock'}) do
                    assert(not H.action(id,'goals'),code..'/'..id)
                end
                assert(H.action('talents','settings')~=H.action('talents','preview'))
                assert(H.action('enableWanted')~=H.action('disableWanted'))
                assert(H.action('disableWanted')==H.action('wantedEnabled'))
                assert(H.action('allowMonsters')==H.action('monsters'))
                assert(H.action('monsterConsent')==H.action('hideMonsters'))
                assert(H.action('wanted')~=H.action('monsters'))
                assert(H.action('rankFilter'):find(locale.t('全部评级','All ranks'),1,true),code)
                assert(H.action('wanted'):find('4') and H.action('wanted'):find('G') and H.action('wanted'):find('X'),code)
                assert(H.action('protectX','settings')==nil,code)
                for _,old in ipairs({'kept','keepSpecies','unkeepSpecies','facet_kept'}) do
                    assert(H.action(old,'wanted')==nil,code..'/'..old)
                end
            end
            locale.set('en')
            assert(H.action('rank','settings')==english['settings/rank'])
            assert(H.setting()==english.setting)
        """)

    def test_reuses_settings_and_priority_help(self):
        self.vm.execute("""
            local ui=require('workshop_ui')
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local settings=ui.settings({maxPlus=0})
                for _,field in ipairs(settings.fields) do
                    assert(H.action(field.id,'settings')==field.help,code..'/'..field.id)
                    if field.checkboxAtMax then
                        local check=field.checkboxAtMax
                        assert(H.action(check.id,'settings')==check.help,code)
                    end
                end
                for id,option in pairs(settings.priorityOptions) do
                    assert(H.action(id,'settings')==option.help,code..'/'..id)
                end
                local preview=ui.workspace({screen='preview'})
                for _,tab in ipairs(preview.tabs) do assert(H.action(tab.id,'preview')) end
                assert(H.action(preview.lastBatch.id,'preview'))
            end
        """)

    def test_review_is_distinct_from_execution_and_unknown_actions_are_silent(self):
        self.vm.execute("""
            assert(H.action('all','preview'):find('No parents or SP',1,true))
            assert(H.action('confirmBatch','preview'):find('last save on disk',1,true))
            assert(H.action('resume','recovery'):find('unfinished original pairs',1,true))
            assert(H.action('discard','recovery'):find('Completed syntheses stay',1,true))
            assert(H.action('first','preview')==nil)
            assert(H.action('unknown')==nil and H.action({})==nil and H.action(nil)==nil)
            assert(H.action('_setting')==nil and H.action('_description')==nil)
        """)
