"""Favorite presets persist independently from synthesis policy and previews."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class TeamFavoritesTests(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name) / 'prefs'
        self.path = self.base.with_suffix('.favorites')
        self.vm = self.restart()

    def restart(self):
        vm = LuaRuntime()
        vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        vm.globals().base = self.base.as_posix()
        vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            fav=require('team_favorites')
        """)
        return vm

    def test_restart_and_unfavorite_leave_preview_generation_and_settings_unchanged(self):
        self.vm.execute("""
            prefs=require('synthesis_settings').open(base)
            assert(prefs:quota('hp3',1) and prefs:quota('hp3',2))
            generation=prefs:read().generation
            assert(next(fav.read(prefs.path))==nil)
        """)
        slots = [self.base.with_suffix(s) for s in ('.0', '.1')]
        before = [p.read_bytes() for p in slots]
        self.vm.execute("""
            assert(fav.toggle(prefs.path,'team-daily')['team-daily'])
            assert(fav.toggle(prefs.path,'team-cover')['team-daily'])
            assert(prefs:read().generation==generation)
        """)
        self.restart().execute("""
            local items=fav.read(base)
            assert(items['team-daily'] and items['team-cover'])
            local left=fav.toggle(base,'team-daily')
            assert(left['team-daily']==nil and left['team-cover'])
        """)
        self.restart().execute("assert(next(fav.toggle(base,'team-cover'))==nil)")
        self.restart().execute("assert(next(fav.read(base))==nil)")
        self.assertEqual(before, [p.read_bytes() for p in slots])

    def test_bad_ids_and_unreadable_or_corrupt_data_never_replace_existing_favorites(self):
        self.vm.execute(r"""
            assert(not fav.toggle(nil,'team-daily') and not fav.toggle(base,nil))
            for _,id in ipairs({false,1,{},'team-','team-A','team-1','team-x/y','team-a\nteam-b'}) do
                assert(fav.toggle(base,id)==nil)
            end
        """)
        self.assertFalse(self.path.exists())
        self.path.write_bytes(b'team-daily\nteam-cut')
        self.vm.execute("""
            assert(not fav.toggle(base,'team-daily'))
            local open=io.open
            io.open=function(path,mode)
                if mode=='rb' then return nil,'denied',13 end
                error('unexpected write')
            end
            assert(not fav.toggle(base,'team-cover'))
            io.open=open
        """)
        self.assertEqual(self.path.read_bytes(), b'team-daily\nteam-cut')

    def test_failed_publish_and_interruption_recover_only_the_last_committed_set(self):
        self.vm.execute("""
            assert(fav.toggle(base,'team-daily'))
            local rename=os.rename
            os.rename=function(src,dest)
                if src:match('%.tmp$') then return nil,'busy' end
                return rename(src,dest)
            end
            assert(fav.toggle(base,'team-cover')==nil)
        """)
        self.assertTrue(self.path.exists())
        self.path.rename(self.base.with_suffix('.favorites.bak'))
        self.restart().execute("""
            local items=fav.read(base)
            assert(items['team-daily'] and not items['team-cover'])
            assert(fav.toggle(base,'team-rush'))
        """)
        self.restart().execute("""
            local items=fav.read(base)
            assert(items['team-daily'] and items['team-rush'] and not items['team-cover'])
        """)
