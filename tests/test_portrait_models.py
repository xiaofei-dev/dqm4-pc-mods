"""Native portrait IDs must survive localization, filtering and recovery."""
from unittest import TestCase

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class PortraitModels(TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            locale=require('synth_locale')
            ui=require('workshop_ui')
            k1,k2,child,target='キラーマシン','スライム','キラーマシン２','サージタウス'
            db={species={[k1]={name='Machine'},[k2]={name='Slime'},
                [child]={name='Killing Machine 2',catalogId='キラーマシン2'},[target]={name='Chiron'}},
                skills={a={name='Attack'},b={name='Defence'},c={name='Combined'}}}
            raw={monsters={},registered={}}
            search={raw=raw,db=db,byId={},eligible=raw.monsters,index={terminal={c=true}}}
            for i,key in ipairs({k1,k2,k1,k2}) do
                local m={id=tostring(i),kind=key,level=30,plus=17,unspent=10,
                    skills={{id=i%2==1 and 'a' or 'b',points=5}}}
                raw.monsters[i]=m
                search.byId[m.id]=m
            end
            raw.monsters[1].nickname='Slime'
            first={a='1',b='2',species=child,name=db.species[child].name,rank=7,wantedTarget=target,
                skills={'c'},upgrades={'c'},combinations={'c'},spend=17,skillPoints={0}}
            other={a='3',b='4',species=child,name=first.name,rank=7,skills={'a'}}
            function preview(rows)
                local scope={base={first,other},byParent={},mode='all'}
                for _,r in ipairs(rows) do scope.byParent[r.a]=r end
                return ui.preview({scope=scope,rows=rows,search=search,actionable=true})
            end
        """)

    def test_preview_and_review_preserve_exact_kind_and_current_selection(self):
        self.vm.execute("""
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local model=preview({first,other})
                local row=model.rows[1]
                assert(row.portraitKind==child and row.name==first.name)
                assert(row.grade=='A' and row.plus==22 and row.cost==17)
                assert(row.targetName=='Chiron' and row.material and not row.finalGoal)
                assert(row.parents=='Slime × Slime' and row.parentNames[1]=='Slime')
                assert(row.parentKinds[1]==k1 and row.parentKinds[2]==k2)
                assert(row.newEntry and not model.rows[2].newEntry and model.newCount==1)
                assert(row.evolved and row.fusion and row.actions[1].id=='toggle')
                local tree=row.sections[1].talents[1]
                assert(tree.points==0 and tree.evolved and tree.fusion and tree.graduate)
                local review=model.actions[#model.actions]
                assert(review.offspring.kinds[1].portraitKind==child and review.offspring.kinds[1].count==2)
                assert(review.skillChanges.increases[1].contributions[1].portraitKind==child)
                local changed=preview({other})
                assert(not changed.rows[1].newEntry and changed.rows[2].newEntry)
                assert(changed.rows[1].portraitKind==child and changed.rows[1].selected==false)
            end
            first.wantedTarget,first.wantedFinal=child,true
            local row=preview({first}).rows[1]
            assert(row.finalGoal and not row.material)
            other.species=nil
            local model=preview({other})
            assert(not model.rows[2].portraitKind and model.actions[#model.actions].offspring.unidentified==1)
            assert(not other.portraitKind and not first.portraitKind)
        """)

    def test_locks_keep_species_with_each_individual_after_sorting(self):
        self.vm.execute("""
            local locks={targets={'a','b','c'},byTarget={a={['2']=true,['1']=true},b={['3']=true,['1']=true}}}
            local rows=ui.materials(raw,db,locks).rows
            assert(#rows==4)
            local byId={}
            for _,row in ipairs(rows) do byId[row.id]=row end
            assert(byId['1'].portraitKind==k1 and byId['2'].portraitKind==k2 and byId['3'].portraitKind==k1)
            assert(not byId.c.portraitKind and byId.c.detailActions[1].targetId=='c')
            local both=byId['1'].detailActions
            assert(#both==2 and both[1].id=='unlock' and both[1].targetId=='a' and both[2].targetId=='b')
            assert(byId['1'].sections[2].text:find('Slime',1,true))
        """)

    def test_recovery_never_guesses_missing_offspring_from_parent_or_goal(self):
        self.vm.execute("""
            local report={enabled=true,pairs={first,other},heldPairs={{a='5',kindA=k2,b='6'}}}
            other.species=nil
            local model=require('recovery_view').build(report,raw,db)
            local held=model.sections[1].members[1]
            assert(held.parentKinds[1]==k2 and not held.parentKinds[2] and not held.portraitKind)
            local ready=model.sections[2].members
            assert(ready[1].portraitKind==child and ready[1].parentKinds[1]==k1)
            assert(not ready[2].portraitKind and ready[2].parentKinds[2]==k2)
        """)
