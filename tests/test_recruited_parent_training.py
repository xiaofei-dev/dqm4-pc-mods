"""Exercise a recruited route parent through roster.lua's native wire protocol."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class RecruitedParentTraining(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.globals().archive = (Path(directory.name) / "test").as_posix()
        self.vm.execute(r"""
            package.path=scripts..'/?.lua;'..package.path
            T=require('training_items')
            R=require('roster')
            locale=require('synth_locale')
            locale.set('zh-Hans')
            db={species={A={name="Parent",rank="F"}}}
            ledger=assert(require('completed_store').open(archive))
            R.bindCompleted(function(roster,preview) return ledger:bind(roster,preview) end)

            -- b1 and a1 are the same species. Only a1 was selected by the route.
            local function member()
                return table.concat({'M','a1','41',xp,0,50,favorite,party,reserve,'',level,'61:20'},'\t')..'\n'
            end
            local function proof()
                return session..'\t'..generation..'\t'..member()
            end
            local function bag()
                local data={'0'}
                for i=41,70 do if i~=48 then data[#data+1]=stock[i] end end
                return table.concat(data,'\t')
            end
            package.loadlib=function(_,entry)
                if entry=='roster_snapshot' then return function()
                    return 'ROSTER2\nM\tb1\t41\t0\t0\t50\t0\t0\t0\t\t40\t61:20\n'..
                        member()..'S\t'..session..'\nI\ta1\t'..generation..'\nI\tb1\t1\n'..
                        'B\ta1\t'..size..'\t'..nature..'\t0\nE\ta1\t'..gear..'\n'..
                        'V\ta1\t210\t211\t212\t213\t214\t215\n'
                end end
                if entry=='roster_scout_snapshot' then return function()
                    return 'SCOUT3\nM\tb1\t41\t-\t0\t0\t0\nM\ta1\t41\t-\t'..
                        favorite..'\t'..party..'\t'..reserve..'\nS\t'..session..'\n'
                end end
                if entry=='roster_training_items' then return function(request)
                    assert(request==proof())
                    if failBag then error("unreadable inventory") end
                    return bag()
                end end
                assert(entry=='roster_use_training_item',entry)
                return function(request)
                    local head=proof()
                    assert(request:sub(1,#head)==head)
                    local i,expected=request:sub(#head+1):match('^(%d+)\t(%d+)$')
                    i,expected=tonumber(i),tonumber(expected)
                    assert(i==69 or i==70 or i>=56 and i<=68)
                    assert(stock[i]>0)
                    calls[#calls+1]=i
                    if failUse then return failUse end
                    if i>=69 then
                        assert(expected==(size=='L' and 1 or 0) and party==0 and reserve==0)
                        size=i==69 and 'S' or 'L'
                    else
                        assert(expected==nature)
                        nature=i-56
                    end
                    stock[i]=stock[i]-1
                    generation=generation+1
                    return 'ok'
                end
            end
            function setup()
                failBag,failUse,onRead,deny=nil,nil,nil,nil
                xp,level,party,reserve,favorite=10000,40,0,0,0
                gear,session,generation,size,nature='none','1',1,'S',0
                calls,auth,stock={},{},{}
                for i=41,70 do stock[i]=3 end
                task={seedRoute=true,seedSize='L',seedNature='積極的',seedSlot=2,
                    uid='a1',kind='A',mode='training',threshold=100}
                settings={builds={[2]={species='B',focus=2}},buildMaxPlus=true,
                    monsterConsent=true,buildSeedMode='best',protectFavorite=true,protectTeam=true}
            end
            function read()
                if onRead then onRead() end
                return field and R.taskSnapshot() or R.snapshot()
            end
            function permit(now,t,m,key)
                assert(now==ledger.raw and m==ledger.live.a1 and t==task)
                auth[#auth+1]={m.pairIdentity,key}
                return not deny or not deny(#auth)
            end
            function apply(raw)
                return T.prepareParent(raw or read(),ledger,db,settings,nil,task,read,permit)
            end
            function hint()
                local r=assert(read())
                return T.parentAdvice(r,ledger.live.a1,task,settings)
            end
            setup()
        """)

    def test_fresh_pair_proof_per_item_and_no_duplicate_after_rescan(self):
        self.vm.execute(r"""
            for _,isField in ipairs({true,false}) do
                for _,equipment in ipairs({'none','12\t11'}) do
                    setup()
                    field,gear=isField,equipment
                    local raw,changed=apply()
                    assert(raw==ledger.raw and changed==true)
                    assert(#calls==2 and calls[1]==70 and calls[2]==61)
                    assert(auth[1][1]=='1' and auth[2][1]=='2')
                    assert(ledger.live.a1.size=='L' and ledger.live.a1.personality=='積極的')
                    assert(ledger.live.a1.level==40 and ledger.live.a1.unspent==50)
                    assert(not next(ledger.records) and stock[61]==2 and stock[70]==2)
                    assert(not hint())
                    local fresh,again=apply()
                    assert(fresh==ledger.raw and not again and #calls==2)
                end
            end
        """)

    def test_search_handoff_spends_only_for_the_uncontested_live_arrival(self):
        self.vm.execute("""
            local materials=require('material_training')
            local fingerprint=require('batch').fingerprint
            local function unchanged(a,b)
                for i,m in ipairs(a.monsters) do
                    local other=b.monsters[i]
                    if m.pairIdentity~=other.pairIdentity or fingerprint(m)~=fingerprint(other) then return false end
                end
                return a.pairSession==b.pairSession
            end
            local function active() return true end
            for _,source in ipairs({R.snapshot,R.taskSnapshot}) do
                setup()
                settings.generation=7
                settings.builds[2].skills={'a','b','c'}
                local search={raw=source(),policy=settings,prefsGeneration=7,preparedScope={base={}},
                    buildReport={[2]={seedTask=task,held={a1=true}}}}
                local prefs={read=function() return settings end}
                local locked={a1=true}
                local guards=0
                local function held(now)
                    assert(ledger.raw==now)
                    guards=guards+1
                    return locked
                end
                assert(#materials.jobs(search,{b1=true})==0)
                search.buildReport[3]={held={a1=true}}
                assert(#materials.jobs(search,{a1=true})==0)
                search.buildReport[3]=nil
                local jobs=materials.jobs(search,{a1=true})
                assert(#jobs==1 and jobs[1].uid=='a1')
                local function run()
                    return materials.apply(search,jobs,ledger,db,source,prefs,held,unchanged,active,function() end)
                end
                local first,changed=run()
                assert(first and not changed and #calls==0 and guards>0)
                locked.a1=nil
                guards=0
                local fresh,spent=run()
                assert(fresh==ledger.raw and spent and guards>=2 and #calls==2)
                assert(stock[70]==2 and stock[61]==2)
                search.raw=fresh
                assert(#materials.jobs(search)==0)
            end
        """)

    def test_restock_one_or_both_then_train_only_when_both_match(self):
        self.vm.execute("""
            for _,i in ipairs({61,70,0}) do
                setup()
                stock[i]=0
                if i==0 then stock[61],stock[70]=0,0 end
                local raw,changed,notice=apply()
                local words=require('training_text').words()
                assert(raw and notice:find(words.sold,1,true))
                assert(changed==(i~=0) and #calls==(i==0 and 0 or 1))
                local short,long=hint()
                assert(short:find(words.restock,1,true) and long:find(words.buy,1,true))
                assert((short:find('积极之书',1,true)~=nil)==(i~=70))
                assert((short:find('L ',1,true)~=nil)==(i~=61))
                stock[61],stock[70]=2,2
                assert(apply() and not hint() and #calls==2)
            end
        """)

    def test_all_books_both_directions_and_advice_in_each_language(self):
        self.vm.execute("""
            local books={'普通','頑張り屋','情熱家','勇敢','負けず嫌い','積極的','冷静',
                '命知らず','猪突猛進','楽天家','人情家','気まぐれ','高飛車'}
            for i,book in ipairs(books) do
                for _,target in ipairs({'L','S'}) do
                    setup()
                    nature,size=i%13,target=='L' and 'S' or 'L'
                    task.seedNature,task.seedSize=book,target
                    local raw=read()
                    for _,code in ipairs(locale.option('').values) do
                        locale.set(code)
                        local short,detail=T.parentAdvice(raw,ledger.live.a1,task,settings)
                        assert(locale.readableName(short) and locale.readableName(detail))
                        assert(short:find(target..' ',1,true) and #calls==0)
                    end
                    assert(apply(raw) and #calls==2 and not hint())
                    assert(stock[55+i]==2 and stock[target=='L' and 70 or 69]==2)
                end
            end
        """)

    def test_settings_and_team_safety_remain_independent(self):
        self.vm.execute("""
            settings.buildAutoNature=false
            assert(apply() and #calls==1 and calls[1]==70 and hint())
            settings.buildAutoNature=true
            assert(apply() and #calls==2 and not hint())
            for _,side in ipairs({'party','reserve'}) do
                setup()
                if side=='party' then party=1 else reserve=1 end
                assert(apply() and #calls==0)
                settings.protectTeam=false
                assert(apply() and #calls==1 and calls[1]==61)
                assert(hint():find(require('training_text').words().unsafe,1,true))
                party,reserve=0,0
                assert(apply() and #calls==2 and not hint())
            end
        """)

    def test_unreadable_inventory_never_simulates_empty_stock(self):
        self.vm.execute("""
            failBag=true
            locale.setKeys('F7','F5')
            local live,changed,notice=apply()
            assert(live and not changed and #calls==0 and notice)
            for _,r in ipairs({live,{}}) do
                local short,detail=T.parentAdvice(r,ledger.live.a1,task,settings)
                assert(short:find('L ',1,true) and short:find('积极之书',1,true) and short:find('F7',1,true))
                assert(not detail:find(require('training_text').words().buy,1,true))
            end
        """)

    def test_wrong_or_stale_assignment_never_spends(self):
        self.vm.execute("""
            for name,change in pairs({
                consent=function() settings.monsterConsent=false end,
                disabled=function() settings.buildsEnabled=false end,
                bothOff=function() settings.buildAutoSize=false;settings.buildAutoNature=false end,
                noGoal=function() settings.builds[2]=nil end,
                noRoute=function() task.seedRoute=nil end,
                wrongType=function() task.mode='required' end,
                wrongUID=function() task.uid='a2' end,
                wrongKind=function() task.kind='B' end,
                noTraits=function(m) m.buildIdentity=nil end,
                blankTraits=function(m) m.buildIdentity='' end,
                wrongMode=function() settings.buildSeedMode='ignore' end,
                noStats=function(m) m.baseStats=nil end,
                protected=function(m) m.protected=true end,
                completed=function(m) m.completed=true end,
                unverified=function(m) m.completionUnverified=true end,
                missingProof=function(m) m.pairIdentity=nil end,
                blankProof=function(m) m.pairIdentity='' end,
                seedInSize=function() task.seedSize='seed1' end,
                seedInBook=function() task.seedNature='skill' end,
                maxLevel=function(m) m.level=100 end,
                stale=function() ledger.raw={} end,
                reserved=function() deny=function() return true end end
            }) do
                setup()
                local raw=read()
                change(ledger.live.a1)
                apply(raw)
                assert(#calls==0,name)
            end
        """)

    def test_first_item_cannot_prove_the_second_after_a_stale_read(self):
        self.vm.execute("""
            for name,change in pairs({
                moved=function() party=1 end,
                experience=function() xp=xp+1 end,
                gear=function() gear='14' end,
                stock=function() stock[70]=stock[70]+1 end,
                session=function() session='461' end,
                wrongSize=function() size='S' end,
                wrongNature=function() nature=4 end,
                held=function() deny=function() return true end end
            }) do
                setup()
                local raw=read()
                onRead=change
                local fresh,why=apply(raw)
                assert(not fresh and (why=='uncertain' or why=='stale'),name)
                assert(#calls==1 and calls[1]==70 and stock[61]==3,name)
            end
        """)

    def test_uncertain_write_is_not_retried(self):
        self.vm.execute("""
            failUse='uncertain'
            local live,why=apply()
            assert(not live and why=='uncertain' and #calls==1)
        """)

    def test_native_refusal_explains_the_pending_item(self):
        self.vm.execute("""
            nature=5
            failUse='preset'
            local raw,changed=apply()
            assert(raw and not changed and stock[70]==3 and #calls==1)
            local short,detail=T.parentAdvice(raw,ledger.live.a1,task,settings)
            assert(short:find('L ',1,true))
            assert(detail:find(require('training_text').message('preset'),1,true))
        """)

    def test_refusal_survives_real_snapshot_handoff_and_expires_on_change(self):
        self.vm.execute("""
            local materials=require('material_training')
            local messages=require('training_text')
            for _,source in ipairs({R.snapshot,R.taskSnapshot}) do
                for _,code in ipairs({'preset','service','registry'}) do
                    setup()
                    nature,failUse=5,code
                    settings.generation=7
                    settings.builds[2].skills={'a','b','c'}
                    local s={raw=source(),policy=settings,prefsGeneration=7,preparedScope={base={}},
                        buildReport={[2]={seedTask=task,held={a1=true}}}}
                    local prefs={read=function() return settings end}
                    local function run()
                        return materials.apply(s,materials.jobs(s),ledger,db,source,prefs,function() return {} end,
                            function(a,b) return a.pairSession==b.pairSession end,function() return true end,function() end)
                    end
                    local live,changed,refresh=run()
                    assert(live and not changed and refresh and live~=s.raw and #calls==1)
                    local function has(d)
                        for _,m in ipairs(d.monsters) do
                            if m.id=='a1' then
                                local brief,detail=T.parentAdvice(d,m,task,settings)
                                return brief and brief:find(messages.message(code),1,true)
                                    and detail:find(messages.message(code),1,true)
                            end
                        end
                    end
                    assert(has(live) and has(s.raw) and has(source()))
                    assert(#calls==1 and stock[70]==3)
                    stock[70]=0
                    assert(hint():find(messages.words().restock,1,true))
                    stock[70]=3
                    assert(not has(source()))
                    assert(run() and has(source()))
                    generation=generation+1
                    assert(not has(source()))
                    generation=generation-1
                    assert(run() and has(source()))
                    settings.builds[2].skills[3]='d'
                    assert(not has(source()))
                    settings.builds[2].skills[3]='c'
                    assert(run() and has(source()))
                    failUse=nil
                    live,changed,refresh=run()
                    assert(changed and not refresh and not has(source()) and stock[70]==2 and #calls==5)
                end
            end
        """)

    def test_when_order_matters_do_not_spend_the_second_item_first(self):
        self.vm.execute("""
            require('build_growth').itemOrder=function() return '積極的' end
            stock[61]=0
            assert(apply() and #calls==0)
            assert(hint()=='去买 · 积极之书')
            stock[61]=1
            assert(apply() and #calls==2 and calls[1]==61 and calls[2]==70 and not hint())
        """)
