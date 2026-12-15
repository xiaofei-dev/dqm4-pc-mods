"""X-route skill exceptions must reach both the live preview and field checklist."""
import unittest

import test_scout_tasks
import test_scouting_guide


class XRouteScouting(unittest.TestCase):
    def setUp(self):
        test_scouting_guide.ScoutingGuideTests.setUp(self)
        self.vm.execute("""
            x,a,b,c='しんりゅう','竜神王','グレイナル','ほうおう'
            g=require('species_route_graph')
            slot=g.carrier(a,b)
            opts.wantedSpecies={x}
            route.goals={[x]=plan}
            for _,kind in ipairs({a,b,c}) do raw.registered[kind]=true end
            policy={wantedSpecies={x},xGoals=g.xGoals(db,{x},raw.registered),minLevel=10,maxPlus=99}
            route.scoutPolicy=policy
            raw.monsters={{id='a1',kind=a},{id='a2',kind=a},{id='a3',kind=a},
                {id='b1',kind=b},{id='b2',kind=b},{id='c1',kind=c}}
            plan.missing,plan.needs,plan.state,plan.blockers=0,{},'manual',{reserve=true}
            function guide()
                local claims={}
                local sections=require('scout_tasks').sections(raw,db,opts.wantedSpecies,route,true,claims)
                return sections[1] and sections[1].members or {},claims
            end
        """)

    def test_rejected_carrier_no_longer_requests_alternate_grandparents(self):
        self.vm.execute("""
            plan.blockedStep={out=b,a=a,b=b,reviewed=true}
            plan.branches={{a=slot,b=c,out=x,leftRejected=true,leftSpares={a,b,both=true},rightUid='c1'}}
            assert(#guide()==0)
            -- Ordinary S targets continue to use their own talent floors.
            local other='デスピサロ'
            assert(g.grade(db.species[other].rank)==8)
            opts.wantedSpecies,route.goals={other},{[other]=plan}
            plan.branches[1].out=other
            local items=guide()
            assert(#items==2 and items[1].mode=='optional' and items[2].mode=='optional')
        """)

    def test_skip_predicted_overflow_but_keep_real_missing_and_committed_parents(self):
        self.vm.execute("""
            local lower='スノードラゴン'
            raw.registered[lower]=true
            plan.missing,plan.needs,plan.blockers.missing=1,{[lower]=1},true
            local other=g.carrier(c,lower)
            plan.branches={
                {a=a,b=b,out=slot,leftUid='a1',rightUid='b1',leftBudget={u=0,v=0},rightBudget={w=0}},
                {a=c,b=lower,out=other,leftUid='c1',leftBudget={t=0},rightMissing=true},
                {a=slot,b=other,leftStep=1,rightStep=2,out=x}}
            local items,claims=guide()
            assert(#items==1 and items[1].kind==lower and items[1].mode=='required')
            for _,uid in ipairs({'a1','b1','c1'}) do assert(claims.owners[uid].target==x) end
            assert(not claims.owners.a2 and not claims.owners.a3 and not claims.owners.b2)
            plan.branches[1].blockedReason='reserve'
            plan.branches[1].spares={a,b,both=true}
            items=guide()
            assert(#items==1 and items[1].kind==lower and items[1].mode=='required')
        """)

    def test_owned_intermediate_with_future_talent_conflict_still_needs_training(self):
        self.vm.execute("""
            local c1=raw.monsters[6]
            c1.level,c1.protected,c1.skills,c1.plus=1,false,{'t'},0
            plan.training,plan.blockers.training={[c]=1},true
            plan.branches={
                {a=a,b=b,out=slot,leftUid='a1',rightUid='b1',leftBudget={u=0,v=0},rightBudget={w=0}},
                {a=slot,b=c,leftStep=1,out=x,rightUid='c1',rightBudget={t=0}}}
            local items=guide()
            assert(#items==1 and items[1].mode=='training' and items[1].uid=='c1')
            assert(items[1].threshold==10)
        """)

    def test_scheduled_inputs_cannot_pay_for_a_second_parent_or_hide_protection(self):
        self.vm.execute("""
            plan.blockers.missing=true
            plan.needs,plan.unavailable={[a]=3},{[a]=3}
            plan.reasons={[a]={reserve=true,protected=true,allocated=true,
                counts={reserve=1,protected=1,allocated=1}}}
            raw.monsters[3].party=true
            route.rows={{a='a1',b='b1',species=b,wantedTarget=x,xRouteGoal=x}}
            local items,claims=guide()
            assert(#items==2 and items[1].kind==a and items[1].count==1 and items[1].partyCount==1)
            assert(items[2].mode=='optional' and items[2].reason=='其他目标预留')
            assert(claims.owners.a2.target==x and not claims.owners.a3 and not claims.owners.a1)
        """)

    def test_native_failure_is_not_a_talent_conflict(self):
        self.vm.execute("""
            local parent='キラーマシン2'
            raw.registered[parent]=true
            plan.blockers.native=true
            plan.branches={{a=a,b=b,out=parent,blockedReason='native'},{out=x,leftStep=1}}
            local items=guide()
            assert(#items==1 and items[1].kind==parent and items[1].mode=='required')
        """)

    def test_partial_scheduled_or_living_pedigree_keeps_actual_missing_leaf(self):
        self.vm.execute("""
            local target,mid='ダークドレアム','デスピサロ'
            local A,B,C,D='エビルプリースト','ギガデーモン','アンドレアル','ヘルバトラー'
            local left,right=g.carrier(A,B),g.carrier(C,D)
            raw.registered={[mid]=true,[A]=true,[B]=true,[C]=true,[D]=true}
            raw.monsters={{id='a1',kind=A},{id='b1',kind=B},{id='c1',kind=C}}
            opts.wantedSpecies={target}
            policy.xGoals=g.xGoals(db,{target},raw.registered)
            route.goals={[target]=plan}
            plan.missing,plan.needs,plan.blockers,plan.state=1,{[D]=1},{missing=true},'ready'
            plan.branches={
                {out=right,a=C,b=D,leftUid='c1',rightMissing=true},
                {out=mid,a=left,b=right,leftParent='a1',rightStep=1},
                {out=target,a=mid,leftStep=2}}
            route.rows={{a='a1',b='b1',species=A,wantedTarget=target,xRouteGoal=target}}
            local items,claims=guide()
            assert(#items==1 and items[1].kind==D and items[1].count==1)
            assert(claims.owners.c1.target==target and not claims.owners.a1)
            raw.monsters={{id='carrier',kind=A},{id='c1',kind=C}}
            raw.pedigree={carrier={A,B}}
            route.rows={}
            plan.state='manual'
            plan.branches[2].leftParent,plan.branches[2].leftUid=nil,'carrier'
            items,claims=guide()
            assert(#items==1 and items[1].kind==D and items[1].count==1)
            assert(claims.owners.carrier.slot==left and claims.owners.c1.target==target)
        """)


class XFieldForecast(unittest.TestCase):
    def setUp(self):
        test_scout_tasks.FieldTasks.setUp(self)
        self.vm.execute("""
            raw.monsters,raw.registered={},{}
            dark,dragon='ダークドレアム','しんりゅう'
            dad,mom,snow,bird='竜神王','グレイナル','スノードラゴン','ほうおう'
            mid,boss,giant='デスピサロ','デスタムーア','邪竜軍王ガリンガ'
            A,B,C,D='エビルプリースト','ギガデーモン','アンドレアル','ヘルバトラー'
            settings.wantedSpecies={dark}
            function stock(kinds)
                for i,kind in ipairs(kinds) do add(tostring(i),kind) end
            end
        """)

    def test_registered_intermediate_and_post_birth_training(self):
        self.vm.execute("""
            raw.registered[mid]=true
            stock({dad,boss,giant,C,D,A,B})
            local items,claims=plan(true)
            assert(#items==0)
            for i=1,7 do assert(claims.owners[tostring(i)].target==dark) end
            local keep={}
            for _,m in ipairs(raw.monsters) do
                if m.kind~=A and m.kind~=B then keep[#keep+1]=m end
            end
            raw.monsters=keep
            local born=add('born',A,1)
            raw.pedigree.born={A,B}
            items,claims=plan(true)
            assert(#items==1 and items[1].mode=='training' and items[1].uid=='born')
            assert(claims.owners.born.slot==require('species_route_graph').carrier(A,B))
            born.level=10
            assert(#plan(true)==0)
            table.remove(raw.monsters,5)
            items,claims=plan(true)
            assert(#items==1 and items[1].kind==D and items[1].count==1)
            assert(claims.owners.born and claims.owners['4'])
        """)

    def test_other_goal_cannot_consume_last_matching_lineage_by_name(self):
        self.vm.execute("""
            stock({mid,boss,giant,dad,snow,bird})
            raw.registered[mom]=true
            raw.pedigree['4']={dad,mom}
            for _,goals in ipairs({{dark,dragon},{dragon,dark}}) do
                settings.wantedSpecies=goals
                local items,claims=plan(true)
                assert(#items==1 and items[1].kind==dad and items[1].count==1)
                assert(claims.owners['4'].target==dragon and claims.owners['4'].slot)
            end
            local spare=add('spare',dad)
            assert(#plan(true)==0)
            spare.party=true
            local items=plan(true)
            assert(#items==1 and items[1].kind==dad and items[1].partyCount==1)
            -- A second equivalent carrier may be a different species.
            add('other',mom)
            raw.pedigree.other={mom,dad}
            for _,goals in ipairs({{dark,dragon},{dragon,dark}}) do
                settings.wantedSpecies=goals
                local due,claims=plan(true)
                assert(#due==0 and claims.owners.other.target==dragon)
                assert(claims.owners['4'].target==dark and not claims.owners.spare)
            end
        """)

    def test_nested_family_births_use_distinct_stock_before_scouting(self):
        self.vm.execute("""
            -- The two ghost recipes inside Garinga need separate G slimes.
            stock({dad,boss,mid,'えんまのつかい','ウルフドラゴン','リビングデッド','くもの大王',
                'しにがみきぞく','アルゴングレート','おやぶんゴースト','シュプリンガー','まおうのつかい',
                'ほのおのせんし','タイムマスター','ホイミスライム','アンクルホーン','くろももじゃ',
                'エビルアップル','タマゴロン'})
            for id in pairs(db.species) do if id~=dark then raw.registered[id]=true end end
            local items,claims=plan(true)
            assert(#items==0 and claims.owners['15'].slot and claims.owners['19'].slot)
            for _,m in ipairs(raw.monsters) do
                if m.id=='19' or m.id=='8' or m.id=='10' then m.party=true end
            end
            items,claims=plan(true)
            assert(#items==1 and items[1].kind==giant and items[1].count==1)
            assert(not claims.owners['15'] and not claims.owners['19'])
        """)

    def test_tree_lock_denies_even_same_species_upgrades_but_keeps_route_rows(self):
        self.vm.execute("""
            stock({dad,boss,giant,C,A,B})
            raw.registered[D]=true
            local p=tasks.forecast(raw,db,settings,{})
            local route=p.wantedRoute
            route.treeLocksByUid,route.held={['4']=true},{['4']=true}
            route.rows={{a='5',b='6',species=A,wantedTarget=dark}}
            local function edge(a,b,k) return {a=a,b=b,children={{species=k}}} end
            p.input={pairs={edge('4','1',C),edge('5','4',C),edge('5','6',A)}}
            p.byId={}
            for _,m in ipairs(raw.monsters) do p.byId[m.id]=m end
            tasks.protect(p)
            assert(#p.input.pairs==1 and p.input.pairs[1].a=='5' and p.input.pairs[1].b=='6')
            assert(route.held['4'] and route.treeLocksByUid['4'] and not route.taskSlots['4'])
        """)
