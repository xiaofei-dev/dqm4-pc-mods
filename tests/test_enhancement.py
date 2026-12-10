"""Verify enhancement predictions and their effect on real synthesis plans."""
from collections import Counter
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS
from test_planner_release import child, monster, pair, snapshot


class EnhancementTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime(unpack_returned_tuples=True)
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("package.path=scripts..'/?.lua;'..package.path")
        self.priorities = self.vm.eval("(require('synthesis_priorities'))")
        self.planner = self.vm.eval("(require('planner'))")

    def predict(self, left, right, rank):
        parents = [self.vm.table(level=level, plus=plus) for level, plus in (left, right)]
        return self.priorities.enhancement(*parents, rank)

    def plan(self, data):
        rows = self.planner.plan(self.vm.table_from(data, recursive=True))
        return list(rows.values())

    def test_displayed_level_breakpoints_inherit_only_the_larger_plus(self):
        # Each threshold and its preceding level are checked, including +8 to +10.
        thresholds = [(20, 1), (30, 2), (40, 3), (50, 4), (60, 5), (70, 6),
                      (80, 7), (90, 8), (100, 10), (120, 12), (140, 14),
                      (160, 16), (180, 18), (200, 20)]
        previous = None
        for start, bonus in thresholds:
            for total, expected in ((start - 1, previous), (start, bonus)):
                if expected is None:
                    continue
                with self.subTest(total=total):
                    left, right = (total // 2, 20), (total - total // 2, 18)
                    result = (0, 0, 20 + expected, 100)
                    self.assertEqual(self.predict(left, right, 9), result)
                    self.assertEqual(self.predict(right, left, 9), result)
            previous = bonus

    def test_rank_caps_distinguish_lost_existing_points_from_wasted_bonus(self):
        for rank, cap in enumerate((3, 5, 10, 20, 35, 50, 70, 85, 100), 1):
            with self.subTest(rank=rank):
                self.assertEqual(self.predict((10, cap - 1), (10, 0), rank), (0, 0, cap, cap))
                self.assertEqual(self.predict((10, cap), (10, 0), rank), (0, -1, cap, cap))
        self.assertEqual(self.predict((10, 99), (10, 0), 4), (-79, -1, 20, 20))
        self.assertEqual(self.predict((100, 99), (100, 0), 9), (0, -19, 100, 100))
        self.assertEqual(self.predict((60, 22), (55, 18), 6), (0, 0, 32, 50))

    def test_real_scan_prioritizes_discovery_then_enhancement_and_respects_reordering(self):
        # Only native child and inheritance queries are substituted.
        self.vm.execute("""
            local search=require('pair_search')
            local db={species={},skills={},maxPoints={},evolutions={Starter='Master'},recipeGroups={}}
            for _,id in ipairs({'Plain','Starter','Master'}) do
                db.skills[id]={name=id}
                db.maxPoints[id]=100
            end
            for id,rank in pairs({parent='X',high='X',low='D'}) do
                db.species[id]={name=id,rank=rank,innate=id=='low' and 'Master' or 'Plain'}
            end
            local index=assert(require('upgrade_plan').new(db))
            assert(index.terminal.Master)
            local function parent(id,plus)
                return {id=id,kind='parent',nickname='',level=10,plus=plus,unspent=0,
                    protected=false,skills={{id='Plain',points=0}}}
            end
            local function scan(lowKnown,order,plus,goal)
                local raw={registered={parent=true,high=true,low=lowKnown},
                    monsters={parent('a',plus),parent('b',0),parent('c',100),parent('d',100)}}
                local settings={maxPlus=100,priorities=order}
                local filter=assert(search.prepare(raw,settings))
                local function choices(a,b)
                    assert(a=='a' and b=='b','a +100 parent reached the native query')
                    return {'low','high'}
                end
                local function skills(a,b,id)
                    local list={{id='Plain',points=0}}
                    if id=='low' then list[2]={id='Master',points=0} end
                    return {slots=#list,skills=list}
                end
                local state=assert(search.begin(raw,db,index,choices,skills,nil,filter,goal))
                for _=1,100 do
                    local done,rows=search.step(state,32,0.1)
                    assert(done~=nil,rows)
                    if done then
                        assert(#rows==1,'expected one eligible pair')
                        assert(rows[1].a=='a' and rows[1].b=='b','protected parent consumed')
                        return rows[1].species
                    end
                end
                error('scan did not finish')
            end
            local keepFirst={'enhancement','discovery','diversity','talents','rank'}
            local skillsFirst={'discovery','talents','enhancement','diversity','rank'}
            assert(scan(false,nil,99)=='low','lost a new Monsterpedia entry')
            assert(scan(false,keepFirst,99)=='high','enhancement-first order ignored')
            assert(scan(true,nil,99)=='high','traded +99 for a known D with a graduate')
            assert(scan(true,skillsFirst,99)=='low','talents-first order ignored')
            assert(scan(true,nil,19)=='low','an exact fit must leave talents as a tiebreaker')
            assert(scan(true,nil,19,{target='Master',copies=2})=='low','lost the only legal target pair')
        """)

    def test_hard_protection_leaves_other_parents_free_even_if_marked_allowed(self):
        ranch = [monster(i, plus=plus, allowed=True) for i, plus in enumerate((100, 99, 100, 0), 1)]
        offers = [pair(1, 2, child('newA', 9)), pair(3, 4, child('newB', 9)),
                  pair(2, 4, child('known', 9))]
        for copies in (False, True):
            data = snapshot(ranch, offers, ['known']) | {'prioritizeCopies': copies}
            rows = self.plan(data)
            self.assertEqual([(r.a, r.b, r.species) for r in rows], [(2, 4, 'known')])

    def test_legacy_filter_at_100_admits_99_only_when_requested(self):
        self.vm.execute("""
            local search=require('pair_search')
            local raw={monsters={},registered={}}
            for plus=98,100 do
                raw.monsters[#raw.monsters+1]={id=tostring(plus),kind='parent',level=100,
                    plus=plus,unspent=0,protected=false,skills={{id='Plain',points=0}}}
            end
            for cap=98,100 do
                local filter=assert(search.prepare(raw,{maxPlus=cap}))
                assert(#filter.eligible==(cap==98 and 1 or 2))
                for _,m in ipairs(filter.eligible) do assert(m.plus<=cap and m.plus<100) end
            end
        """)

    def test_two_level_100_parents_can_still_finish_an_x_at_plus_100(self):
        # The extra 19 points are wasted, but the pair still gains one point.
        for size in (2, 32):
            ranch = [monster(i, level=100, plus=99 if i % 2 else 0, allowed=True)
                     for i in range(1, size+1)]
            offers = [pair(i, i+1, child('high', 9)) for i in range(1, size, 2)]
            rows = self.plan(snapshot(ranch, offers, ['high']))
            self.assertEqual(len(rows), size//2)
            self.assertTrue(all(r.species == 'high' for r in rows))

    def test_discovery_uses_the_pair_that_can_afford_its_rank_cap(self):
        ranch = [monster(i, plus=plus, allowed=True) for i, plus in enumerate((99, 0, 19, 0), 1)]
        offers = [pair(i, i+1, child('new', 4), child('known', 9)) for i in (1, 3)]
        for order in (offers, offers[::-1]):
            rows = self.plan(snapshot(ranch, order, ['known']))
            self.assertEqual({row.a: row.species for row in rows}, {1: 'known', 3: 'new'})

    def test_preview_shows_cap_and_confirmation_rechecks_finished_parents(self):
        self.vm.execute("""
            local ui=require('workshop_ui')
            local locale=require('synth_locale')
            local batch=require('batch')
            local function mon(id,plus)
                return {id=id,kind='parent',nickname='',level=100,plus=plus,unspent=0,
                    protected=false,skills={{id='T',points=0}}}
            end
            local a,b=mon('a',99),mon('b',0)
            local row={a='a',b='b',name='Child',species='child',rank=9,skills={'T'},skillPoints={0}}
            local p={rows={row},scope={base={row},byParent={a=row},mode='all'},
                search={eligible={a,b},byId={a=a,b=b},db={skills={T={name='T'}},species={}}}}
            for _,code in ipairs({'en','fr','it','de','es','zh-Hans','zh-Hant','ja','ko'}) do
                locale.set(code)
                row.rank=9
                local view=ui.preview(p).rows[1]
                assert(view.heading:find('+100',1,true) and view.sections[1].role=='warn')
                assert(view.sections[1].text:find('19',1,true))
                row.rank=4
                view=ui.preview(p).rows[1]
                assert(view.heading:find('+20',1,true) and view.sections[1].text:find('79',1,true))
            end
            row.rank=9
            local raw={monsters={a,b},registered={}}
            local job=assert(batch.prepare({row},raw,'room',{maxPlus=100}))
            a.plus=100
            assert(not batch.confirm(job,raw,'room') and job.state=='stopped')
            assert(not batch.prepare({row},raw,'room',{maxPlus=100}))
        """)

    def test_diversity_breaks_ties_only_when_the_bonus_fits(self):
        for size in (4, 32):
            offers = [pair(i, i+1, child('high', 9), child('low', 4)) for i in range(1, size, 2)]
            for plus in (19, 20, 99):
                with self.subTest(size=size, plus=plus):
                    ranch = [monster(i, plus=plus if i % 2 else 0, allowed=True)
                             for i in range(1, size+1)]
                    data = snapshot(ranch, offers, ['high', 'low'])
                    counts = Counter(row.species for row in self.plan(data))
                    split = {'high': size//4, 'low': size//4}
                    self.assertEqual(counts, split if plus == 19 else {'high': size//2})
                    data['priorities'] = ['discovery', 'diversity', 'enhancement', 'talents', 'rank']
                    self.assertEqual(Counter(row.species for row in self.plan(data)), split)

    def test_same_species_mix_changes_partners_to_avoid_a_downgrade(self):
        # This cycle has exactly two perfect matchings, both with a single D.
        # Only one assigns the X result to the +99 parent. The large cycle
        # cannot be fixed by swapping two pairs or refining small components.
        for size in (4, 32, 100):
            ranch = [monster(i, plus=99 if i == 1 else 0, allowed=True)
                     for i in range(1, size+1)]
            offers = [pair(i, i % size + 1, child('low', 4) if i in (1, 2) else child('high', 9))
                      for i in range(1, size+1)]
            rows = self.plan(snapshot(ranch, offers, ['high', 'low']))
            self.assertEqual(len(rows), size//2)
            kept = [row.species for row in rows if 1 in (row.a, row.b)]
            self.assertEqual(kept, ['high'])
