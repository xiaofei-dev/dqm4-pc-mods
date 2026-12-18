"""Reference builds are read-only. Training gaps do not invalidate a birth."""
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class CompletedCompareTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime(unpack_returned_tuples=True)
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            locale=require("synth_locale")
            locale.set("zh-Hans")
            C=require("completed_compare")
            db={species={
                gold={rank='A',catalogId='ゴールデンスライム'},
                matter={catalogId='おどるほうせき'},
                bird={catalogId='ピッキー'},
                mystery={catalogId='ダークドレアム'},
            },skills={mp3={catalogId='MPアップ3',name='MP提升3'}}}
            m={kind='gold',id='32',level=100,plus=70,personality='普通',size='S',
                parents={'gold','matter'},grandparents={'gold','bird','matter','mystery'},
                baseStats={100,100,100,100,100,1200},equipment=100,talentBonus=656,
                skills={{id='インテリ'},'mp3',{id='ＭＰアップ４'}}}
            function scout()
                m.skills={{id='かしこさアップ3'},'かしこさアップ2',{id='かしこさアップ4'}}
                -- Slime + Nature keeps Wisdom at 10 and reaches Agility 8.
                m.parents={'gold','bird'}
            end
            function details(option)
                local parts=C.detail(m,option,db)
                local text,stats={},nil
                for _,s in ipairs(parts) do
                    assert(type(s.label)=='string' and type(s.text)=='string' and #s.text>0)
                    text[#text+1]=s.label..' '..s.text
                    if s.growth then stats=s end
                end
                assert(stats and #stats.growth.rows==6 and #stats.headers==7)
                return table.concat(text,' / '),stats
            end
        """)

    def test_coop_to_scout_comparison_is_read_only(self):
        self.vm.execute("""
            local options=C.options(m,db)
            local first=options[1]
            assert(first.team=='daily' and first.matched==3 and first.label:find('共斗'))
            local old=details(first)
            assert(old:find('技能  3/3') and old:find('MP提升3') and old:find('推荐饰品'))
            local n=0
            for _,o in ipairs(options) do
                assert(o.build.species=='gold')
                if o.team=='scout' then
                    n=n+1
                    local text,s=details(o)
                    assert(o.label:find('野外驯服') and text:find('智力') and text:find('1362'))
                    assert(text:find('技能  0/3') and text:find('缺少') and not s.growth.target)
                    assert(not text:find('合成达标') and not text:find('使用冷静之书'))
                end
            end
            assert(n==1 and details(first)==old and m.skills[2]=='mp3' and m.personality=='普通')
        """)

    def test_book_and_seeds_before_perfect(self):
        self.vm.execute("""
            scout()
            local o=C.options(m,db)[1]
            assert(o.team=='scout')
            local text,s=details(o)
            assert(text:find('合成达标') and text:find('使用冷静之书') and not text:find('完美毕业'))
            assert(s.growth.target.needsBook and s.growth.target.rows[6].cap==1362)
            assert(s.growth.target.rows[6].seeds==67 and s.caption:find('1362'))
            m.personality='冷静'
            m.baseStats={9999,9999,9999,9999,9999,9999}
            assert(details(o):find('完美毕业'))
            m.plus=69
            assert(not details(o):find('合成达标') and not details(o):find('完美毕业'))
            m.parents=nil
            assert(details(o):find('待核验'))
        """)

    def test_manual_reference_survives_rescan_and_auto_restores(self):
        self.vm.execute("""
            local view=require('completed_view')
            m.completed=true
            local raw={monsters={m}}
            local records={[m.id]={}}
            local store={choose=function(_,member,choice)
                assert(member==m and member.completed)
                records[member.id].choice=choice
                return true
            end}
            local function row()
                local model=view.model(raw,records,db,{})
                local r=model.rows[1]
                model.ensureDetails(r)
                assert(#r.compareChoices==3 and r.sections[1].text)
                return r
            end
            assert(row().comparison:find('共斗'))
            local options=C.options(m,db)
            for _=1,#options do
                assert(view.change(store,raw,records,m,'completedNext',db,{}))
                if row().comparison:find('野外驯服') then break end
            end
            assert(row().comparison:find('野外驯服'))
            m.level,m.personality=1,'情熱家'
            assert(row().comparison:find('手动选择') and row().comparison:find('野外驯服'))
            assert(view.change(store,raw,records,m,'completedAuto',db,{}))
            assert(row().comparison:find('自动匹配') and row().comparison:find('共斗'))
            assert(records[m.id].choice==nil and m.completed)
        """)

    def test_each_uid_keeps_manual_and_custom_choices_across_real_store_restarts(self):
        with TemporaryDirectory() as tmp:
            self.vm.globals().settings_path = (Path(tmp) / "settings").as_posix()
            self.vm.execute("""
                local Store=require("completed_store")
                local view=require("completed_view")
                local twin={}
                for k,v in pairs(m) do twin[k]=v end
                twin.id='33'
                local raw={saveKey='sample',monsters={m,twin}}
                local store,records
                local function reload()
                    store=assert(Store.open(settings_path))
                    records=assert(store:bind(raw))
                end
                reload()
                local saved={species=m.kind,skills={'インテリ','mp3','ＭＰアップ４'},focus=2,size='S'}
                assert(store:add(m,saved) and store:add(twin))
                local token=m.completionToken
                local function inspect(i)
                    local model=view.model(raw,records,db,{})
                    local row=model.rows[i]
                    model.ensureComparison(row)
                    assert(not row.sections)
                    model.ensureDetails(row)
                    return row
                end
                assert(inspect(1).reference.team=='daily' and inspect(2).reference.team=='daily')
                assert(view.change(store,raw,records,m,'completedPrev',db,{}))
                local a=inspect(1)
                assert(a.reference.custom and not a.teamStatus and not a.compareChoices[2].active)
                assert(a.sections[3].growth and not a.sections[3].growth.target)
                for _=1,#C.options(twin,db) do
                    assert(view.change(store,raw,records,twin,'completedNext',db,{}))
                    if inspect(2).reference.team=='scout' then break end
                end
                for _,code in ipairs(locale.option('').values) do
                    locale.set(code)
                    m.level,m.personality=95,'情熱家'
                    reload()
                    assert(m.completionToken==token and records[m.id].build.focus==2)
                    local r,s=inspect(1),inspect(2)
                    assert(r.reference.custom and r.comparison:find(view.words()[12],1,true))
                    assert(not r.teamStatus and s.reference.team=='scout' and s.teamStatus.kind=='owned')
                    assert(s.teamStatus.uid==twin.id and not s.compareChoices[2].active)
                end
                assert(view.change(store,raw,records,m,'completedAuto',db,{}))
                reload()
                assert(not records[m.id].choice and inspect(1).reference.team=='daily')
                assert(inspect(2).reference.team=='scout')
            """)

    def test_unknown_or_unrelated_references_are_neutral_and_rework_blocks_removal(self):
        self.vm.execute("""
            local view=require("completed_view")
            m.skills={'unrelated'}
            m.completed,m.completionToken=true,'aaaabbbbccccdddd'
            local raw={monsters={m}}
            local records={[m.id]={}}
            local builds={[2]={species=m.kind,skills={'other'},focus=2,size='S',rework=m.completionToken}}
            local function show()
                local model=view.model(raw,records,db,builds)
                local r=model.rows[1]
                model.ensureDetails(r)
                return r
            end
            local r=show()
            assert(r.reworkSlot==2 and r.estimate:find('制作 #2',1,true) and r.detailActions[1].disabled)
            assert(r.reference.custom and r.comparison=='自定义' and not r.teamStatus and r.compareChoices[2].active)
            assert(r.sections[3].growth and not r.sections[3].growth.target)
            local store={remove=function() error('unexpected release') end,
                choose=function(_,member,value) records[member.id].choice=value; return true end}
            assert(not view.change(store,raw,records,m,'completedRemove',db,builds))
            assert(view.change(store,raw,records,m,'completedNext',db,builds))
            assert(show().teamStatus.kind=='owned')
            records[m.id].choice='team-removed/7'
            m.skills={'インテリ'}
            assert(show().reference.custom and not show().teamStatus)
            assert(view.change(store,raw,records,m,'completedAuto',db,builds))
            assert(show().reference.matched==1 and show().teamStatus.kind=='owned')
            builds[2].rework=nil
            assert(not show().detailActions[1].disabled and not show().reworkLabel)
            m.kind='NoTeam'
            assert(show().reference.custom and not show().teamStatus and not show().compareChoices)
        """)

    def test_shop_notice_stays_with_the_archived_build_and_not_the_comparison(self):
        self.vm.execute("""
            local view=require('completed_view')
            local saved={species='gold',skills={'インテリ','mp3','ＭＰアップ４'},focus=2,size='S'}
            local options=C.options(m,db,nil,saved)
            local records={[m.id]={build=saved}}
            m.completed=true
            m.trainingNotice='未持有 · 热情之书'
            local function row()
                local model=view.model({monsters={m}},records,db,{})
                model.ensureDetails(model.rows[1])
                return model.rows[1]
            end
            local first=row()
            assert(first.comparison:find('共斗') and first.sections[1].text==m.trainingNotice)
            for _,option in ipairs(options) do
                if option.team=='scout' then records[m.id].choice=option.id end
            end
            local scout=row()
            assert(scout.comparison:find('野外驯服') and scout.sections[1].text:find('智力'))
            local note=scout.sections[#scout.sections]
            assert(note.label:find('归档方案') and note.label:find('MP') and note.text==m.trainingNotice)
            records[m.id].choice=nil
            assert(row().sections[1].text==m.trainingNotice)
            m.completed,records[m.id]=nil,nil
            for _,s in ipairs(row().sections) do assert(s.text~=m.trainingNotice) end
        """)

    def test_same_talents_different_focus_uses_lineage_then_attributes(self):
        self.vm.execute("""
            m.skills={'a','b'}
            local first={species='gold',skills=m.skills,focus=2,size='S'}
            local second={species='gold',skills=m.skills,focus=6,size='S'}
            local builds={first,second}
            assert(C.options(m,db,builds)[1].build.focus==6)
            m.parents,m.grandparents={},{}
            m.baseStats[2]=9999
            m.baseStats[6]=1
            assert(C.options(m,db,builds)[1].build.focus==2)
            m.personality='冷静'
            assert(C.options(m,db,builds)[1].build.focus==6)
            m.personality,m.size='普通','L'
            second.size='L'
            assert(C.options(m,db,builds)[1].build.focus==6)
        """)

    def test_saved_and_live_custom_builds_and_repeat_slots(self):
        self.vm.execute("""
            scout()
            local saved={species='gold',focus=6,secondary=5,size='S',
                skills={'かしこさアップ2','かしこさアップ4','かしこさアップ3'}}
            local other={species='gold',focus=2,size='S',skills=saved.skills}
            local builds={[2]=other,[3]={species='bird',skills={'x'}},[4]=saved}
            local choices=C.options(m,db,builds,saved)
            assert(#choices==#C.options(m,db)+1 and choices[1].team=='scout' and choices[1].saved)
            assert(choices[2].slot==2 and choices[2].matched==3)
            local id=choices[2].id
            assert(C.options(m,db,nil,other)[2].id==id)
            assert(choices[2].build.skills~=saved.skills and saved.skills[1]=='かしこさアップ2')
            m.skills={'a','b'}
            local custom={species='gold',skills={'b','a'},focus=3,size='L'}
            local o=C.options(m,db,nil,custom)[1]
            assert(o.saved and not o.team and o.build.focus==3 and o.build.size=='L')
            assert(details(o):find('攻击力') and not details(o):find('推荐饰品'))
        """)

    def test_no_team_and_no_stats(self):
        self.vm.execute("""
            m={kind='other',id='34'}
            assert(#C.options(m,db)==0)
            local text,s=details(nil)
            assert(s.growth.partial and text:find('待核验'))
            assert(#C.options(nil,db)==0 and #C.detail(nil,nil,db)==0)
        """)

    def test_all_recommended_variants_and_languages(self):
        self.vm.execute("""
            local ids={}
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local seen={}
                for _,t in ipairs(require('team_catalog')) do
                    for _,b in ipairs(t.members) do
                        if not seen[b.species] then
                            seen[b.species]=true
                            m.kind=b.species
                            m.skills=b.skills
                            db.species[m.kind]={rank='A'}
                            local options=C.options(m,db)
                            assert(options[1].matched==3)
                            local current={}
                            for _,o in ipairs(options) do
                                assert(#o.label>0 and #o.id<=1024)
                                current[#current+1]=o.id
                                details(o)
                            end
                            local list=table.concat(current,',')
                            assert(not ids[m.kind] or ids[m.kind]==list)
                            ids[m.kind]=list
                        end
                    end
                end
            end
        """)
