"""Pin the same list shown by a verified preview. Exercise the field seam without UE."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class ScoutTrackerTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            require('synth_locale').set('zh-Hans')
            tracker=require('scout_tracker')
            view=require('wanted_view')
            local names=require('local_names').species
            db={species={}}
            for _,entry in pairs(require('species_recipes').species) do
                local id=entry[1]
                db.species[id]={name=names[id],catalogId=id,rank=entry[3]}
            end
            first,second='ケイローン','ゾーマ'
            k='キラーマシン2'
            raw={pairSession='a',registered={[k]=true},monsters={{id='a1',kind=k}}}
            route={goals={},rows={},held={}}
            settings={wantedEnabled=true,wantedSpecies={first,second}}
            function need(goal,id,n)
                route.goals[goal]={manual=true,state='missing',needs={[id]=n},held={},blockers={missing=true}}
            end
            function scan(mole)
                settings.moleDlc=mole
                local p={search={wantedRoute=route,wanted=settings.wantedSpecies,db=db,raw=raw,policy=settings},rows=route.rows}
                local sections,claims={},{}
                for i,g in ipairs(view.scouting(raw,db,settings,route,nil,nil,nil,claims)) do
                    sections[i]={portraitKind=g.id,members=g.advice.items}
                end
                tracker.remember(p,{scoutClaims=claims,routeNotice={sections=sections,scouting=true}},mole)
            end
            function live(ids)
                local snapshot={pairSession='a',registered={[k]=true},monsters={{id='a1',kind=k}}}
                for _,id in ipairs(ids or {}) do
                    table.insert(snapshot.monsters,{id=id,kind=k})
                end
                return snapshot
            end
            -- SCOUT3 distinguishes a cleared flag from the absent flags
            -- returned by legacy snapshots in live().
            function member(uid,flag)
                return {id=uid,kind=k,party=flag=='party',reserve=flag=='reserve',favorite=flag=='favorite'}
            end
            function expectRemaining(n,...)
                local snapshot={pairSession='a',registered={[k]=true},monsters={...}}
                local result=tracker.remaining(snapshot,true)
                if n==0 then assert(not result); return end
                assert(result and #result.items==1 and result.items[1].kind==k)
                assert(result.items[1].count==n)
            end
        """)

    def test_party_quantity_is_independent_of_remaining_catches(self):
        self.vm.execute("""
            raw.monsters[1].party=true
            need(first,k,1); need(second,k,1)
            scan(true)
            local rows=tracker.remaining(live(),true).items
            assert(#rows==1 and rows[1].count==2 and rows[1].partyCount==1)
            assert(rows[1].action=='队伍保护1只' and rows[1].reason=='另抓')
            local updated=tracker.remaining(live({'extra'}),true).items
            assert(updated[1].count==1 and updated[1].partyCount==1)
            assert(not tracker.remaining(live({'extra','extra2'}),true))
        """)

    def test_completed_x_stops_training_its_paid_intermediate_while_s_remains(self):
        self.vm.execute("""
            local lower='デスピサロ'
            settings.wantedSpecies={first,lower}
            need(first,k,1)
            need(lower,'スライム',1)
            scan(false)
            local s=live()
            s.monsters={member('a1'),member('young')}
            s.monsters[1].level,s.monsters[2].level=50,1
            local before=tracker.remaining(s,false).items
            assert(#before==2 and before[2].uid=='young' and before[2].mode=='training')
            s.registered[first]=true
            for _=1,3 do
                local rows=tracker.remaining(s,false).items
                assert(#rows==1 and rows[1].kind=='スライム' and rows[1].count==1)
            end
            s.registered[lower]=true
            assert(not tracker.remaining(s,false))
            -- An older save cannot resurrect a previously retired tracker.
            assert(not tracker.remaining(live(),false))
        """)

    def test_shared_row_keeps_first_position_when_the_first_goal_finishes(self):
        self.vm.execute("""
            need(first,k,1);need(second,k,1)
            local p={search={wantedRoute=route,wanted=settings.wantedSpecies,db=db,raw=raw,policy=settings}}
            local shared={kind='a',location='same',count=1}
            tracker.remember(p,{routeNotice={scouting=true,sections={
                {portraitKind=first,members={shared}},
                {portraitKind=second,members={{kind='b',location='same',count=1},shared}}
            }}},true)
            local before=tracker.remaining(live(),true).items
            assert(before[1].kind=='a' and before[1].count==2)
            local snapshot=live()
            snapshot.registered[first]=true
            local rows=tracker.remaining(snapshot,true).items
            assert(rows[1].kind=='a' and rows[1].count==1 and rows[2].kind=='b')
        """)

    def test_group_position_survives_goal_removal(self):
        self.vm.execute("""
            need(first,k,1);need(second,k,1)
            local p={search={wantedRoute=route,wanted=settings.wantedSpecies,db=db,raw=raw,policy=settings}}
            tracker.remember(p,{routeNotice={scouting=true,sections={
                {portraitKind=first,members={{kind='a',location='north',count=1}}},
                {portraitKind=second,members={{kind='b',location='south',count=1},{kind='c',location='north',count=1}}}
            }}},true)
            local snapshot=live()
            snapshot.registered[first]=true
            local rows=tracker.remaining(snapshot,true).items
            assert(#rows==2 and rows[1].groupOrder==2 and rows[2].groupOrder==1)
        """)

    def test_one_recruit_pays_required_before_optional_and_keeps_rank(self):
        self.vm.execute("""
            need(first,k,1);need(second,k,1)
            route.goals[first].reasons={[k]={reserve=true}}
            route.goals[first].unavailable={[k]=1}
            scan(true)
            local all=tracker.remaining(live(),true).items
            assert(#all==2 and all[1].mode=='optional' and all[2].mode=='required')
            local left=tracker.remaining(live({'new'}),true).items
            assert(#left==1 and left[1].mode=='optional' and left[1].reason=='技能预留')
            assert(left[1].mole and left[1].grade=='A' and left[1].familyName=='物质系')
            assert(not tracker.remaining(live({'new','newer'}),true))
        """)

    def test_two_goals_share_copies_no_credit_for_sightings_or_reorders(self):
        self.vm.execute("""
            need(first,k,1); need(second,k,2); scan(true)
            local function left(stock)
                local rows=tracker.remaining(stock,true).items
                assert(#rows==1 and rows[1].name=='杀戮机器2' and rows[1].location:find('A 级 · 物质系'))
                return rows[1].count
            end
            assert(left(live())==3)
            local s=live({'a2'})
            s.monsters[1],s.monsters[2]=s.monsters[2],s.monsters[1]
            s.registered['メタルハンター']=true
            assert(left(s)==2 and left(s)==2)
            tracker.hide()
            assert(left(live({'a2','a3'}))==1)
            assert(not tracker.remaining(live({'a2','a3','a4'}),true))
            assert(#raw.monsters==1 and route.goals[second].needs[k]==2)
        """)

    def test_exact_then_ranked_then_open_share_recruits_across_goals(self):
        self.vm.execute(r"""
            local graph=require('species_route_graph').build(db)
            local family=graph.group[k]
            local open,ranked='\0f'..family..':*','\0f'..family..':B'
            local lower,upper
            for _,id in ipairs(require('scout_path').members(graph,open)) do
                if graph.rank[id]<6 then lower=id end
                if graph.rank[id]>=6 and id~=k and id~=first and id~=second then upper=id end
            end
            assert(lower and upper)
            raw.registered[lower],raw.registered[upper]=true,true
            local p={search={wantedRoute=route,wanted=settings.wantedSpecies,db=db,raw=raw,policy=settings},rows={}}
            local function slot(id,rank) return {kind=id,family=family,rank=rank,name=family,location='',count=1} end
            local sections={{portraitKind=first,members={slot(open),slot(ranked,'B')}},
                {portraitKind=second,members={{kind=k,count=1,name='fixed',location='maze'}}}}
            tracker.remember(p,{routeNotice={sections=sections,scouting=true}},true)
            local s=live({'a2'})
            s.registered=raw.registered
            local items=tracker.remaining(s,true).items
            assert(#items==2 and items[1].kind==open and items[2].kind==ranked)
            s.monsters[3]={id='a3',kind=lower}
            items=tracker.remaining(s,true).items
            assert(#items==1 and items[1].kind==ranked)
            s.monsters[4]={id='a3',kind=upper}
            assert(not tracker.remaining(s,true))
            s.monsters[4]=nil
            assert(#tracker.remaining(s,true).items==1)
            s.monsters[4]={id='a4',kind=upper}
            assert(not tracker.remaining(s,true))
        """)

    def test_same_parent_cannot_reduce_two_goals_or_be_spent_by_checked_pair(self):
        self.vm.execute("""
            local kind='もりもりスライム'
            raw.monsters={{id='only',kind=kind}}
            raw.registered={[kind]=true}
            need(first,'キングスライム',1); need(second,'キングスライム',1)
            scan(true)
            assert(tracker.remaining(raw,true).items[1].count==3)
            route.rows={{a='only',b='other',species='スライム'}}
            scan(true)
            assert(tracker.remaining(raw,true).items[1].count==4)
            route.rows={}
            route.held.only=true;route.goals[second].held.only='キングスライム'
            scan(true)
            assert(tracker.remaining(raw,true).items[1].count==3)
        """)

    def test_first_catch_updates_location_without_replanning_other_goals(self):
        self.vm.execute("""
            local kind='スライム'
            need(first,kind,2);need(second,k,1);scan(true)
            local s=live()
            local initial=tracker.remaining(s,true)
            assert(#initial.items==2 and not initial.items[1].location:find('DLC'))
            view.scouting=function() error('field gains must not trigger planning') end
            s.registered[kind]=true
            s.monsters[2]={id='fresh',kind=kind}
            local t=tracker.remaining(s,true).items
            assert(#t==2 and t[1].count==1 and t[1].location:find('DLC'))
            assert(t[2].kind==k and t[2].count==1)
        """)

    def test_toggle_dlc_from_field_and_invalidate_on_slot_change_or_unlock(self):
        self.vm.execute("""
            need(first,k,1); scan(true)
            local field=tracker.remaining(live(),false)
            assert(#field.items>1)
            for _,v in ipairs(field.items) do assert(v.kind~=k and not v.location:find('DLC')) end
            assert(tracker.remaining(live(),true).items[1].kind==k)
            local s=live()
            s.registered[first]=true
            assert(not tracker.remaining(s,true))
            scan(true)
            s.pairSession='b'
            assert(not tracker.remaining(s,true) and not tracker.remaining(live(),true))
            scan(true)
            tracker.reset()
            assert(not tracker.remaining(live(),true))
        """)

    def test_no_native_reads_outside_field_and_no_polling_while_off(self):
        self.vm.execute("""
            local now,reads,visible,field,covered,owner=0,0,false,true,false,{IsValid=function() return true end}
            local snapshot=live()
            os.time=function() return now end
            package.loaded.UEHelpers={GetPlayerController=function() return owner end}
            package.loaded.game_language={inField=function() return field end}
            package.loaded.roster={scoutSnapshot=function() reads=reads+1;return snapshot end}
            package.loaded.scout_overlay={
                page=function(delta) assert(visible and delta==1);return true end,
                show=function(pc,m) assert(pc==owner and m.items[1].count==1);visible=true;return true end,
                close=function() visible=false end}
            function tick(show)
                tracker.tick(show,true,function() return covered end,error)
            end
            tick(true)
            need(first,k,1);scan(true)
            tick(false);field=false;tick(true);now=1;field=true;covered=true;tick(true)
            assert(reads==0 and not visible)
            now=2;covered=false;tick(true);tick(true)
            assert(reads==1 and visible)
            assert(tracker.page(1))
            tick(true);assert(reads==2)
            tick(false);assert(not visible)
            assert(not tracker.page(1))
            now=3;tick(true);assert(visible)
            now=4;snapshot=nil;tick(true);assert(not visible)
            now=5;snapshot=live();tick(true);assert(visible)
            now=6;snapshot=live({'b1'});tick(true);assert(not visible)
            tracker.remember({search={}}, {},true)
            local n=reads; now=7; tick(true); assert(reads==n)
        """)

    def test_party_and_standby_return_and_rejoin_after_list_clears(self):
        self.vm.execute("""
            for _,flag in ipairs({'party','reserve'}) do
                raw.monsters={member('a1',flag)}
                need(first,k,1)
                scan(true)
                expectRemaining(1,member('a1',flag))
                expectRemaining(0,member('a1'))
                expectRemaining(1,member('a1',flag))
                expectRemaining(0,member('a1'))
            end
        """)

    def test_paddock_return_cancels_all_lower_tiers_with_dlc_off(self):
        self.vm.execute("""
            raw.monsters={member('a1','party')}
            need(first,k,1)
            local p=route.goals[first]
            p.unavailable={[k]=1}
            p.reasons={[k]={protected=true,counts={protected=1}}}
            scan(false)
            local function check(flag)
                local s={registered=raw.registered,monsters={member('a1',flag)},pairSession='a'}
                return tracker.remaining(s,false)
            end
            local initial=check('party').items
            assert(#initial>1)
            assert(not check(nil) and not check(nil))
            local again=check('reserve').items
            assert(#again==#initial)
            for i,m in ipairs(initial) do assert(m.kind==again[i].kind and m.count==again[i].count) end
            assert(not check(nil))
        """)

    def test_new_recruit_only_counts_while_out_of_the_team(self):
        self.vm.execute("""
            need(first,k,1)
            scan(true)
            expectRemaining(1,member('a1'),member('new','party'))
            expectRemaining(1,member('a1'),member('new','reserve'))
            expectRemaining(0,member('a1'),member('new'))
            expectRemaining(1,member('a1'),member('new','party'))
        """)

    def test_returned_copy_pays_only_one_of_two_shared_goals(self):
        self.vm.execute("""
            raw.monsters={member('a1','party')}
            need(first,k,1);need(second,k,1)
            scan(true)
            expectRemaining(2,member('a1','party'))
            expectRemaining(1,member('a1'))
            expectRemaining(1,member('a1'))
            expectRemaining(0,member('a1'),member('new'))
            expectRemaining(1,member('new'),member('a1','reserve'))
        """)

    def test_unlock_releases_the_original_surviving_parent_once_for_other_goals(self):
        self.vm.execute("""
            raw.monsters={member('a1')}
            route.goals[first]={state='materials',held={a1=k}}
            route.held.a1=true
            need(second,k,2)
            scan(true)
            local original=member('a1')
            local s={pairSession='a',registered={[k]=true},monsters={original}}
            local function count(n)
                local list=tracker.remaining(s,true)
                if n==0 then assert(not list);return end
                assert(list and #list.items==1 and list.items[1].kind==k and list.items[1].count==n)
            end
            count(2)
            s.registered[first]=true
            count(1);count(1)
            original.reserve=true
            count(2)
            original.reserve,original.favorite=false,true
            count(2)
            original.favorite=false
            s.monsters[2]=member('new')
            count(0)
            s.monsters={member('new')}
            count(1)
            s.registered[first]=nil
            s.monsters={original,{id='unlock',kind=first,party=false}}
            count(1)
            s.monsters[1],s.monsters[2]=s.monsters[2],s.monsters[1]
            count(1)
        """)

    def test_young_swap_replaces_a_newly_protected_non_scoutable_parent(self):
        self.vm.execute("""
            raw.monsters={member('a1'),member('b2','reserve')}
            raw.monsters[2].level=3
            route.goals[first]={state='materials',held={a1=k}}
            route.held.a1=true
            scan(false)
            local swap=member('b2')
            swap.level=3
            local s={pairSession='a',registered={[k]=true},monsters={member('a1','party'),swap}}
            local function check()
                local list=tracker.remaining(s,false)
                assert(list and #list.items==1)
                local item=list.items[1]
                assert(item.mode=='training' and item.uid=='b2' and item.threshold==10)
            end
            check();check()
            swap.level=10
            assert(not tracker.remaining(s,false))
            swap.reserve=true
            assert(#tracker.remaining(s,false).items>1)
            swap.reserve=false
            assert(not tracker.remaining(s,false))
        """)

    def test_same_species_spare_cannot_replace_a_four_parent_carrier(self):
        self.vm.execute("""
            local function slime(id,flag)
                local m=member(id,flag)
                m.kind='スライム'
                return m
            end
            raw.registered={[k]=true,['Sキラーマシン']=true,['ドラゴンマシン']=true,['スライム']=true}
            raw.monsters={slime('a1'),slime('b2')}
            raw.pedigree={a1={k,'Sキラーマシン'}}
            need(first,'サージタウス',1)
            scan(true)
            local function check(flag,extra)
                local s={pairSession='a',registered=raw.registered,monsters={slime('a1',flag),slime('b2')}}
                local rows=tracker.remaining(s,true).items
                assert(#rows==(extra and 4 or 2))
                local got={}
                for _,row in ipairs(rows) do got[row.kind]=row.count end
                assert(not got['スライム'] and got['ドラゴンマシン']==1 and got['セルゲイナス']==1)
                if extra then assert(got[k]==1 and got['Sキラーマシン']==1) end
            end
            check(nil,false)
            check('party',true)
            check('reserve',true)
            check(nil,false)
            -- A genuine carrier works with the parents in reverse order,
            -- including when it has just returned from the standby team.
            raw.pedigree.b2={'Sキラーマシン',k}
            scan(true)
            check('party',false)
            raw.monsters[2].reserve=true
            scan(true)
            check('party',false)
        """)

    def test_returning_to_paddock_does_not_clear_favorite_or_manual_lock(self):
        self.vm.execute("""
            raw.monsters={member('a1','party'),member('locked','reserve')}
            route.blocked={locked=true}
            need(first,k,2)
            scan(true)
            expectRemaining(2,member('a1','favorite'),member('locked'))
            expectRemaining(1,member('a1'),member('locked'))
            expectRemaining(1,member('a1'),member('locked'),member('new','favorite'))
            expectRemaining(0,member('a1'),member('locked'),member('new'))
        """)

    def test_disabled_protections_do_not_create_credit_for_original_copy(self):
        self.vm.execute("""
            settings.protectTeam,settings.protectFavorite=false,false
            route.scoutPolicy=settings
            raw.monsters={member('a1','party')}
            need(first,k,1)
            scan(true)
            expectRemaining(1,member('a1'))
            expectRemaining(0,member('a1'),member('new','reserve'))
            expectRemaining(0,member('a1'),member('new','favorite'))
        """)

    def test_moving_an_assigned_parent_requires_a_replacement_unless_spare_exists(self):
        self.vm.execute("""
            need(first,k,1)
            route.goals[first].branches={{out=first,a=k,b=k,leftUid='a1',rightMissing=true}}
            raw.monsters={member('a1')}
            scan(true)
            expectRemaining(1,member('a1'))
            expectRemaining(2,member('a1','party'))
            expectRemaining(1,member('a1','party'),member('new'))
            expectRemaining(0,member('a1'),member('new'))
            raw.monsters={member('a1'),member('spare')}
            scan(true)
            expectRemaining(1,member('a1','party'),member('spare'))
            expectRemaining(2,member('a1','party'),member('spare','reserve'))
        """)

    def test_returned_young_parent_needs_training_before_it_is_ready(self):
        self.vm.execute("""
            local m=member('a1','reserve')
            m.level=4
            raw.monsters={m}
            settings.minLevel=15
            need(first,k,1)
            scan(true)
            local cur=member('a1')
            local s={pairSession='a',monsters={cur},registered={[k]=true}}
            cur.level=9
            local rows=tracker.remaining(s,true).items
            assert(#rows==1 and rows[1].mode=='training' and rows[1].threshold==15)
            cur.level=15
            assert(not tracker.remaining(s,true))
            expectRemaining(1,member('a1','party'))
        """)

    def test_catch_in_team_then_return_updates_level_without_reopening_the_menu(self):
        self.vm.execute("""
            need(first,k,1)
            scan(true)
            local now,rows=0,nil
            os.time=function() return now end
            package.loaded.UEHelpers={GetPlayerController=function()
                return {IsValid=function() return true end}
            end}
            package.loaded.game_language={inField=function() return true end}
            package.loaded.scout_overlay={show=function(_,m) rows=m.items;return true end,close=function() rows=nil end}
            package.loaded.roster={scoutSnapshot=function(ids)
                assert(not ids.a1 and not ids.c3)
                if now>1 then assert(ids.b2) end
                local b=member('b2',now==1 and 'reserve' or now==4 and 'party' or nil)
                if ids.b2 then b.level=now==2 and 3 or 10 end
                return {pairSession='a',registered=raw.registered,
                    monsters={member('a1'),b,{id='c3',kind='スライム',party=false}}}
            end}
            local function sample()
                now=now+1
                tracker.tick(true,true,function() return false end,error)
                return rows and rows[1].mode
            end
            assert(sample()=='required' and rows[1].partyCount==1)
            assert(sample()=='training' and rows[1].uid=='b2')
            assert(not sample())
            assert(sample()=='required' and rows[1].partyCount==1)
            assert(not sample())
        """)

    def test_empty_initial_list_reopens_for_a_selected_parent_but_not_an_ordinary_pair(self):
        self.vm.execute("""
            route.goals[first]={state='ready',held={}}
            route.rows={{a='p',b='q',wantedTarget=first,species=first},{a='other',b='free',species='スライム'}}
            raw.monsters={member('p'),member('q'),member('other'),member('free')}
            scan(true)
            expectRemaining(0,member('p'),member('q'),member('other','party'),member('free'))
            expectRemaining(1,member('p','reserve'),member('q'),member('other'),member('free'))
            expectRemaining(0,member('p'),member('q'),member('other'),member('free'))
        """)

    def test_party_protection_converts_optional_task_and_restores_it_on_return(self):
        self.vm.execute("""
            raw.monsters={member('a1')}
            need(first,k,1)
            route.goals[first].reasons={[k]={reserve=true}}
            route.goals[first].unavailable={[k]=1}
            scan(true)
            local function check(flag,mode)
                local s={pairSession='a',monsters={member('a1',flag)},registered={[k]=true}}
                local rows=tracker.remaining(s,true).items
                assert(#rows==1 and rows[1].count==1 and rows[1].mode==mode)
                if flag then assert(rows[1].partyCount==1 and rows[1].reason=='另抓')
                else assert(not rows[1].partyCount and rows[1].reason=='技能预留') end
            end
            check(nil,'optional')
            check('party','required')
            check('reserve','required')
            check(nil,'optional')
        """)

    def test_lost_family_parent_uses_the_same_ranked_slot_and_accepts_a_different_species(self):
        self.vm.execute("""
            local graph=require('species_route_graph').build(db)
            local slot='\\0f'..graph.group[k]..':B'
            local alt
            for _,v in ipairs(require('scout_path').members(graph,slot)) do if v~=k then alt=v;break end end
            assert(alt)
            route.goals[first]={branches={{out=first,a=k,leftUid='a1',leftSlot=slot}}}
            raw.monsters={member('a1')}
            scan(true)
            local s={pairSession='a',registered=raw.registered,monsters={member('a1','party')}}
            local items=tracker.remaining(s,true).items
            assert(#items==1 and items[1].family==graph.group[k] and items[1].rank=='B')
            s.monsters[2]={id='a2',kind=alt,party=false,reserve=false,favorite=false}
            assert(not tracker.remaining(s,true))
            s.monsters[2].reserve=true
            assert(tracker.remaining(s,true).items[1].kind==slot)
        """)
