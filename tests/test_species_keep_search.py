"""Old species lists cannot block cleanup, goals, talent selection, or ancestry."""
import unittest
import test_species_routes
import test_batch_combinations


class KeptSpeciesSearchTests(unittest.TestCase):
    def setUp(self):
        test_species_routes.SpeciesRouteTests.setUp(self)
        self.vm.execute("""
            function keptSource(monsters, rules, offers, wanted, keep, ancestry)
                local fixture,graph,raw=source(monsters,rules,offers,wanted,nil,nil,ancestry)
                local filtered=assert(P.prepare(raw,{maxPlus=3,wantedSpecies=wanted,keptSpecies=keep}))
                local queried={}
                local scan=assert(P.begin(raw,fixture.db,nil,function(a,b)
                    queried[a..b]=true
                    return fixture.children(a,b)
                end,fixture.readSkills,nil,filtered))
                return scan,graph,queried
            end
        """)

    def test_multiple_legacy_species_do_not_restrict_cleanup_resume_or_first_pair(self):
        self.vm.execute("""
            local monsters={mon('1','S1'),mon('2','X1'),mon('3','S2'),mon('4','X2')}
            local old={S1=true,X1=true,S2=true,X2=true}
            local offers={['12']={'New1','S1'},['34']={'X2','New2'}}
            for _,resume in ipairs({false,true}) do
                local s,_,asked=keptSource(monsters,{},offers,{},old)
                if resume then assert(P.restrict(s,{{a='1',b='2'},{a='3',b='4'}})) end
                local rows=run(s)
                assert(asked['12'] and asked['34'] and #rows==2)
                assert(count(rows,'species','New1')==1 and count(rows,'species','New2')==1)
                assert(P.firstOnly(s,rows[1]).species==rows[1].species)
                local subset,removed=P.subset(s,rows)
                assert(#subset==2 and removed==0)
            end
            monsters[1].favorite,monsters[1].protected=true,true
            local s,_,asked=keptSource(monsters,{},offers,{},old)
            local rows=run(s)
            assert(not asked['12'] and #rows==1 and rows[1].species=='New2')
        """)

    def test_legacy_species_can_be_born_and_reserved_for_a_later_family_slot(self):
        self.vm.execute("""
            local monsters={mon('a','First'),mon('b','Second'),mon('c','Held'),mon('d','Spare')}
            local family='family-slot'
            local rules={Goal={{family,'Held'}},[family]={{'Intermediate'},{'Alt'}}}
            local keep={First=true,Second=true,Intermediate=true,Held=true}
            local s,g=keptSource(monsters,rules,{ab={'Intermediate'},cd={'Bonus'}},{'Goal'},keep)
            g.rank[family]=nil
            local rows=run(s)
            local path=s.wantedRoute
            assert(path.goals.Goal.missing==0 and path.steps.Intermediate==1 and path.held.c)
            assert(#rows==1 and rows[1].species=='Intermediate' and rows[1].wantedTarget=='Goal')
            local nextStock={mon('i','Intermediate'),mon('c','Held')}
            s,g=keptSource(nextStock,rules,{ic={'Goal'}},{'Goal'},keep)
            g.rank[family]=nil
            rows=run(s)
            assert(#rows==1 and rows[1].wantedFinal and rows[1].species=='Goal')
        """)

    def test_legacy_list_does_not_exclude_existing_or_new_grandparent_carriers(self):
        self.vm.execute("""
            local ac=G.carrier('A','C')
            local rules={Goal={{ac,'Held'}},[ac]={{'A','C'}}}
            local keep={A=true,C=true,Held=true,Carrier=true}
            local monsters={mon('1','A'),mon('2','C'),mon('3','Held',20)}
            local s,g=keptSource(monsters,rules,{['12']={'Carrier'}},{'Goal'},keep)
            g.carriers[ac]={'A','C'}; g.rank[ac]=nil
            local rows=run(s)
            assert(#rows==1 and s.wantedRoute.steps.Carrier==1 and s.wantedRoute.held['3'])
            s,g=keptSource({mon('3','Held',1),mon('4','Carrier',1)},rules,{}, {'Goal'},keep,
                {['4']={'A','C'}})
            g.carriers[ac]={'A','C'}; g.rank[ac]=nil
            rows=run(s)
            local path=s.wantedRoute
            assert(#rows==0 and path.goals.Goal.missing==0 and path.held['3'] and path.held['4'])
        """)


class KeptSpeciesTalentTests(unittest.TestCase):
    setUp = test_batch_combinations.CombinationPairingTests.setUp

    def test_selected_talent_can_use_two_previously_kept_species(self):
        self.vm.execute("""
            db.species.parent.rank='S'
            db.species.foreign={name='Other',rank='X',innate='A_Solo'}
            db.species.ordinary={name='Ordinary',rank='G',innate='Plain'}
            local mons={mon(1,0,{{'Plain',0}}),mon(2,0,{{'Plain',0}})}
            mons[2].kind='ordinary'
            local offers=function() return {'parent','foreign'} end
            local goal={target='A_Solo',copies=1}
            local _,rows=search(mons,offers,{},goal)
            assert(#rows==1 and rows[1].species=='foreign')
            _,rows=search(mons,offers,{keptSpecies={parent=true,ordinary=true}},goal)
            assert(#rows==1 and rows[1].species=='foreign')
            mons[1].favorite,mons[1].protected=true,true
            _,rows=search(mons,offers,{keptSpecies={parent=true,ordinary=true}},goal)
            assert(#rows==0)
        """)
