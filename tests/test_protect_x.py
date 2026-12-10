"""An obsolete rank filter must never override independent parent protections."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class RankNeutralParentTests(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.stem = Path(tmp.name) / "prefs"
        self.vm.globals().stem = self.stem.as_posix()
        # A real DQMSET1 slot from the old format. Construct the checksum here
        # so the test cannot accidentally depend on the current writer.
        body = (b"DQMSET1 1 100 75 1 1\n1\t@settings.protectX\n"
                b"1\t@settings.allowMaxPlus\n30\t@settings.levelAbove10\n3\ttree\n")
        checksum = 2166136261
        for byte in body:
            checksum = ((checksum ^ byte) * 16777619) & 0xffffffff
        self.stem.with_suffix(".1").write_bytes(body + f"{checksum:08x}\n".encode())
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            settings=require('synthesis_settings')
            search=require('pair_search')
            safety=require('parent_policy')
            batch=require('batch')
            store=settings.open(stem)
            function parent(id,kind)
                return {id=id,kind=kind,nickname='',level=60,plus=12,unspent=0,
                        protected=false,skills={{id='T',points=0}}}
            end
            a,b,c=parent('a','x'),parent('b','s'),parent('c','g')
            raw={monsters={a,b,c},registered={x=true,s=true,g=true},saveKey='slot1'}
            row={a='a',b='b',species='x',rank=9,skills={'T'},skillPoints={0}}
            safeRow={a='b',b='c',species='x',rank=9,skills={'T'},skillPoints={0}}
            db={species={x={name='X',rank='X',innate='T'},s={name='S',rank='S',innate='T'},
                        g={name='G',rank='G',innate='T'}},
                skills={T={name='T'}},maxPoints={T=100},evolutions={},recipeGroups={}}
            function policy()
                local pref=assert(store:read())
                pref.quotasPaused=true
                return assert(settings.policy(pref,db,{}))
            end
        """)

    def test_legacy_slot_ignores_rank_and_preserves_unrelated_preferences(self):
        self.vm.execute("""
            local p=assert(store:read())
            assert(p.generation==1 and p.protectX==nil and p.overrides['@settings.protectX']==nil)
            assert(not p.protectMaxPlus and p.protectFavorite and p.protectTeam)
            assert(p.maxPlus==100 and p.minLevel==40 and p.maxPointGap==75 and p.overrides.tree==3)
            assert(#search.prepare(raw,policy()).eligible==3)
            assert(not store:quota('@settings.protectX',1))
            p.protectX=true -- a stale draft from a previous build
            p.maxPointGap=90
            assert(store:filters(p))
            local saved=assert(settings.open(stem):read())
            assert(saved.generation==2 and saved.maxPointGap==90 and saved.minLevel==40)
            assert(saved.protectX==nil and not saved.protectMaxPlus and saved.overrides.tree==3)
            assert(saved.protectFavorite and saved.protectTeam and saved.overrides['@settings.protectX']==nil)
        """)
        self.assertNotIn(b"@settings.protectX", self.stem.with_suffix(".0").read_bytes())

    def test_parent_eligibility_is_independent_of_grade_and_stale_allowlist(self):
        self.vm.execute("""
            for _,rank in ipairs({'X','x','Ｘ','Rank_X','Ｘランク','X 级','X級','S','Ｓ','Rank-S','Ｇ','?','',9,false}) do
                db.species.x.rank=rank
                local p=policy()
                assert(p.protectX==nil and p.allowedKinds==nil and #search.prepare(raw,p).eligible==3,tostring(rank))
            end
            db.species.x.rank=nil
            assert(#search.prepare(raw,policy()).eligible==3)
            local stale={protectX=true,allowedKinds={g=true},maxPlus=100}
            local p=assert(safety.copy(stale))
            assert(p.protectX==nil and p.allowedKinds==nil)
            assert(#search.prepare(raw,stale).eligible==3 and batch.prepare({row},raw,'room',stale))
        """)

    def test_x_and_s_can_pair_through_search_subset_and_confirmation(self):
        self.vm.execute("""
            local p=policy()
            local filter=assert(search.prepare(raw,p))
            assert(#filter.eligible==3)
            local calls=0
            local function choices(x,y)
                calls=calls+1
                if x=='a' and y=='b' then return {'x'} end
                return {}
            end
            local index=assert(require('upgrade_plan').new(db))
            local function skills() return {slots=1,skills={{id='T',points=0}}} end
            local s=assert(search.begin(raw,db,index,choices,skills,nil,filter))
            local done,rows
            repeat done,rows=search.step(s,32,0.1); assert(done~=nil,rows) until done
            assert(calls==3 and #rows==1 and rows[1].species=='x')
            local chosen=assert(search.subset(s,rows))
            assert(#chosen==1 and chosen[1].a=='a' and chosen[1].b=='b')
            local job=assert(batch.prepare(chosen,raw,'room',p))
            assert(batch.confirm(job,raw,'room') and batch.recheck(job,raw))
            a.favorite,a.protected=true,true
            assert(not batch.recheck(job,raw))
        """)

    def test_favourite_x_stays_protected_without_blocking_another_x(self):
        self.vm.execute("""
            local p=policy()
            c.kind='x'
            a.favorite,a.protected=true,true
            local filter=assert(search.prepare(raw,p))
            assert(#filter.eligible==2 and filter.eligible[1].id=='b' and filter.eligible[2].id=='c')
            local counts=safety.explain(raw.monsters,filter.policy)
            assert(counts.favorite==1 and counts.eligible==2 and counts.rankX==nil)
            assert(not batch.prepare({row},raw,'room',p))
            assert(batch.prepare({safeRow},raw,'room',p))
            p.protectFavorite=false
            assert(#search.prepare(raw,p).eligible==3 and batch.prepare({row},raw,'room',p))
            a.party=true
            assert(not batch.prepare({row},raw,'room',p))
        """)

    def test_resume_ignores_legacy_rank_filter_but_rechecks_favourites(self):
        self.vm.execute("""
            local journal=require('resume_journal')
            local job=assert(batch.prepare({row},raw,'room',policy()))
            assert(batch.confirm(job,raw,'room'))
            assert(journal.open(stem..'.journal'):begin(job,raw))
            local function remaining()
                return #assert(journal.open(stem..'.journal'):inspect(raw,policy())).pairs
            end
            assert(remaining()==1)
            a.favorite,a.protected=true,true
            assert(remaining()==0)
            a.favorite,a.protected=false,false
            assert(remaining()==1)
        """)


if __name__ == "__main__":
    unittest.main()
