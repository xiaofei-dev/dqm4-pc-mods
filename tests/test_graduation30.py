"""Regression cases through the team editor and the real task tracker."""
import unittest

import test_build_teams
import test_build_peak
import test_scout_builds


class GraduationAcceptance(unittest.TestCase):
    def test_four_identical_slots_keep_their_partners_at_f9(self):
        # Reproduced from random paddock 930/117. Two complementary pairs
        # were approved by F6, but reassigning bodies 5 and 6 invalidated F9.
        test_build_peak.PeakTests.setUp(self)
        self.vm.execute("""
            local p=goldPolicy()
            for i=2,4 do p.builds[i]=goalD end
            R.setCaps(p,db)
            local data={
                {'D',17,69,'PQ','QPZQ'}, {'D',47,66,'ZQ','QPZZ'},
                {'D',38,60,'QZ','ZDQZ'}, {'D',23,51,'QQ','DDPZ'},
                {'D',57,50,'PD','PQPD'}, {'D',63,58,'QZ','QQDP'},
                {'P',17,0,'PQ','DQPQ'}, {'Q',14,0,'PD','ZPPP'},
                {'Z',66,0,'ZD','DQZQ'}, {'P',57,0,'PZ','PQZZ'},
                {'Q',57,0,'PD','ZPDD'}, {'Z',33,0,'DZ','PPQQ'}}
            local function ids(s)
                local out={}
                for id in s:gmatch('.') do out[#out+1]=id end
                return out
            end
            local list={}
            for i,r in ipairs(data) do
                local m=known(mon(tostring(i),r[1],'a','b'),ids(r[4]),ids(r[5]))
                if r[1]=='D' then m.skills[3]={id='c',points=0} end
                if i==2 or i==11 then m.favorite,m.protected=true,true end
                if i==5 or i==6 or i==11 then m.personality='普通' end
                m.level,m.plus=r[2],r[3]
                list[i]=m
            end
            p.blockedParents={['2']=true,['10']=true,['12']=true}
            local rows,s=scan(list,p.builds,p)
            assert(count(rows)==2)
            local job=assert(B.prepare(rows,raw,'room',s.policy))
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            for uid,slot in pairs(s.policy.buildAnchors) do assert(job.policy.buildAnchors[uid]==slot) end
        """)

    def test_all_recommended_members_and_saved_slots_before_pair_scan(self):
        test_build_teams.BuildTeamTests.setUp(self)
        self.vm.execute("""
            local raw={monsters={},registered={},pairSession='test'}
            for _,s in pairs(require('species_recipes').species) do
                local v=db.species[aliases[s[1]] or s[1]]
                if v then v.rank=s[3] end
            end
            local builds=teams.apply("team-daily",db)
            local report,p=require('build_planner').report(builds,raw,db,nil,
                {buildMaxPlus=true,minLevel=30,maxPlus=50})
            local m=editor.model({},raw,db,{},builds,report,p)
            local scores={}
            local added={['team-twincast']={7,7,7,7},['team-buon']={7,10,10},
                ['team-estark']={10,10,10,10},['team-insight']={10,7,10},
                ['team-dragonstrike']={10,7},['team-dragonrevenge']={7,7,7,10},
                ['team-machine']={7,7},['team-sagittar']={7,7},
                ['team-goldboss']={10,10},['team-goldrush']={7,7},
                ['team-laststand']={10,7},['team-pierce']={7,10,7}}
            for i,row in ipairs(m.rows) do
                if i<=4 then
                    local tree=require('build_tree').guide(raw,db,{},builds[i],i,report[i],p)
                    assert(row.remaining>0 and row.card.goalScore==7)
                    assert(row.estimate==tree.routeEstimate and row.estimate:find(tostring(row.remaining)))
                    assert(row.sections[2].estimate==row.estimate)
                else
                    m.teamForecast(row)
                    for j,member in ipairs(row.team) do
                        local part=row.sections[j+1]
                        local goal=part.card.goalScore
                        if added[row.id] then
                            assert(added[row.id][j]==goal, row.id..' slot '..j)
                        else
                            scores[goal]=(scores[goal] or 0)+1
                        end
                        assert(part.estimate:find('%d') and row.forecast[j]:match('%d.*%d'))
                        assert(#part.card.stats==6)
                    end
                    if added[row.id] then
                        assert(#added[row.id]==#row.team)
                        added[row.id]=nil
                    end
                end
            end
            assert(next(added)==nil)
            assert(scores[7]==16 and scores[8]==3 and scores[10]==35)
        """)

    def test_last_locked_member_stays_tracked_until_fully_trained(self):
        test_scout_builds.BuildScouting.setUp(self)
        self.vm.execute("""
            require('synth_locale').set('zh-Hans')
            raw.monsters={}
            attackBuild(1,"t")
            settings.buildMaxPlus=true
            local m=attackBody(add("body",d,38))
            m.baseStats={100,100,100,100,100,100}
            local list,p=refresh()
            assert(p.search.policy.buildLocks.body==1 and list.items[1].action:find('练到 100 级'))
            m.favorite=true
            m.personality="普通"
            assert(refresh().items[1].action:find('勇敢之书'))
            m.personality="勇敢"
            m.level=100
            list=refresh()
            assert(list.items[1].uid=="body" and list.items[1].action:find("种子"))
            local seeds=list.items[1].action
            for _,label in ipairs(require('build_peak_text')()[1]) do assert(seeds:find(label.." ×")) end
            m.baseStats={9000,9000,9000,9000,9000,9000}
            assert(not refresh())
        """)
