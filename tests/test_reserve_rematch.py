"""Search-level counterexamples for inheritance limits and safe alternatives."""
import unittest

import test_batch_combinations


class ReserveRematchTests(unittest.TestCase):
    setUp = test_batch_combinations.CombinationPairingTests.setUp

    def test_fully_funded_upgrade_can_wait_when_the_ingredient_must_survive(self):
        self.vm.execute("""
            local policy={thresholds={P=1,Left=1,Right=1,F1=1}}
            db.species.new={name='New entry',rank='S',innate='Plain'}
            local function choices() return {'new'} end
            for _,sp in ipairs({99,100}) do
                local mons={mon('a',0,{{'P',sp},{'Left',0}}),mon('b',0,{{'Right',0}})}
                local scan,rows=search(mons,choices,policy)
                -- When P reaches 100, the game offers both P and F1. The
                -- three current floors leave no room for the optional F1.
                local witness={a='a',b='b',species='new',name='New entry',rank=8,
                    skills={'P','Left','Right'},skillPoints={sp//2,0,0}}
                local batch=require('batch')
                assert(batch.prepare({witness},scan.raw,'room',scan.input.parentContext.policy))
                assert(#rows==1,'optional evolution removed a legal discovery at '..sp..' SP')
                local reviewed=assert(Search.subset(scan,rows))
                assert(#reviewed==1 and reviewed[1].species=='new')
                local row=reviewed[1]
                assert(inherits(row,'P')==sp//2 and inherits(row,'Left') and inherits(row,'Right'))
                assert(not inherits(row,'F1'))
                assert(batch.prepare(reviewed,scan.raw,'room',scan.input.parentContext.policy))
            end
            -- An explicit F1 goal may never be silently replaced by its
            -- ingredient. It waits for a parent pair with enough slots.
            local mons={mon('a',0,{{'P',100},{'Left',0}}),mon('b',0,{{'Right',0}})}
            local _,goal=search(mons,choices,policy,{target='F1',copies=1})
            assert(#goal==0)
        """)

    def test_two_paths_share_three_slots_without_stealing_a_later_ingredient(self):
        self.vm.execute("""
            local mons={mon('a',0,{{'P',100},{'Left',0}}),mon('b',0,{{'Q',100}})}
            local policy={thresholds={P=1,Left=1,F1=1,F2=1}}
            local scan,rows=search(mons,nil,policy)
            assert(#rows==1)
            -- Trying F1 first leaves no way to save Q or F2. Falling back
            -- to the mandatory P frees the last slot to evolve Q into F2.
            local reviewed=assert(Search.subset(scan,rows))
            for _,row in ipairs({rows[1],reviewed[1]}) do
                assert(inherits(row,'P') and inherits(row,'Left') and inherits(row,'F2'))
                assert(not inherits(row,'F1') and #row.skills==3)
            end
            local batch=require('batch')
            assert(batch.prepare(reviewed,scan.raw,'room',scan.input.parentContext.policy))
            local forged={a='a',b='b',species='child',skills={'P','Left','F1'},skillPoints={50,0,0}}
            assert(not batch.prepare({forged},scan.raw,'room',scan.input.parentContext.policy))
            policy.thresholds.Left=nil
            local _,room=search(mons,nil,policy)
            assert(#room==1 and inherits(room[1],'P') and inherits(room[1],'F1') and inherits(room[1],'F2'))
        """)

    def test_replace_a_late_rejection_with_a_legal_pair_and_keep_the_discovery(self):
        self.vm.execute("""
            for _,k in ipairs({'T','A','B','C','D','E','F'}) do
                db.skills[k]={name=k}
                db.maxPoints[k]=100
            end
            db.species.new1={name='one',rank='S',innate='Plain'}
            db.species.new2={name='two',rank='X',innate='Plain'}
            local mons={mon('A',0,{{'T',0},{'A',0}}),mon('B',0,{{'B',0},{'C',0}}),
                        mon('C',0,{{'T',0},{'D',0}}),mon('D',0,{{'E',0},{'F',0}}),
                        mon('E',0,{{'Plain',0}})}
            local p={thresholds={T=1,A=1,B=1,C=1,D=1,E=1,F=1}}
            local function run(offers)
                local scan,rows=search(mons,function(a,b) return offers[a..b] or {} end,p)
                local batch=require('batch')
                local job=assert(batch.prepare(rows,scan.raw,'room',scan.input.parentContext.policy))
                assert(batch.confirm(job,scan.raw,'room') and batch.recheck(job,scan.raw))
                return scan,rows
            end
            -- Both discoveries together spend both copies of T. Each original
            -- pairing needs all three slots for its other protected trees.
            local _,limited=run({AB={'new1'},CD={'new2'}})
            assert(#limited==1)
            -- Either unused T donor can pair with E and return T instead.
            for _,other in ipairs({'AE','CE'}) do
                local fixed=other=='AE' and 'CD' or 'AB'
                local offers={AB={'new1'},CD={'new2'},[other]={'child'}}
                local _,witness=run({[fixed]=offers[fixed],[other]=offers[other]})
                assert(#witness==2)
                local scan,rows=run(offers)
                assert(#rows==2,'late reserve rejection wasted '..other..' after selecting '..#rows..' pair(s)')
                local seen={}
                for _,r in ipairs(rows) do seen[r.a..r.b]=r end
                assert(seen[fixed] and seen[other] and inherits(seen[other],'T'))
                local scope=require('selection_scope')
                local review=assert(scope.new(scan,rows))
                assert(#review.rows==2)
                review.cursor=review.order[seen[other].a]
                assert(scope.change(review,'toggle'))
                assert(#review.rows==1 and review.rows[1].a==seen[fixed].a)
                assert(scope.change(review,'all') and #review.rows==2)
            end
        """)

    def test_a_new_backup_can_free_a_slot_but_cannot_replenish_an_explicit_floor(self):
        self.vm.execute("""
            for _,id in ipairs({'U','V','F4','F5'}) do db.skills[id]={name=id}; db.maxPoints[id]=100 end
            db.evolutions.U,db.evolutions.V='F4','F5'
            local mons={mon('1',0,{{'Left',100},{'F1',0},{'F2',0}}),
                        mon('2',0,{{'Right',100},{'F3',100}}),
                        mon('3',0,{{'S',100},{'F4',0},{'F5',0}}),mon('4',0,{{'Plain',0}})}
            local function choices(a,b)
                return (a=='1' and b=='2' or a=='3' and b=='4') and {'child'} or {}
            end
            local scan,rows=search(mons,choices)
            assert(#rows==2 and rows[1].a=='3' and inherits(rows[1],'F3') and inherits(rows[2],'Z_Duo'))
            -- Removing the replacement from review must keep the last living
            -- final on the original child, or withhold that pair entirely.
            local scope=require('selection_scope')
            local review=assert(scope.new(scan,rows))
            assert(scope.change(review,'toggle'))
            assert(#review.rows==0 or (#review.rows==1 and inherits(review.rows[1],'F3')))
            local strict={thresholds={F3=1}}
            assert(require('batch').prepare(rows,scan.raw,'room',{}))
            assert(not require('batch').prepare(rows,scan.raw,'room',strict))
            local checked,protected=search(mons,choices,strict)
            assert(#protected==2)
            for _,row in ipairs(protected) do assert(inherits(row,'F3')) end
            assert(require('batch').prepare(protected,checked.raw,'room',checked.input.parentContext.policy))
        """)
