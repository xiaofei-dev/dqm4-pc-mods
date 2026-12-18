"""Two-generation rework forecasts on synthetic ranch snapshots."""

import unittest

import test_progressive_rework


class BridgeForecast(unittest.TestCase):
    def setUp(self):
        test_progressive_rework.Progressive.setUp(self)
        self.vm.execute(r"""
            br=require("build_bridge")
            db.species.D.rank="E"
            db.species.D.catalogId="メタルスライム"
            db.species.P.catalogId="アンドレアル"
            db.species.P.rank="A"
            db.species.Q.catalogId="ゴースト"
            db.species.Z.catalogId="ブオーン"
            db.species.Z.rank="S"
            db=setmetatable({}, {__index=db})
            goal=p.builds[1]
            goal.focus,goal.secondary,goal.size=2,5,"S"
            p.minLevel,p.maxPlus=60,99
            body.kind,body.id,body.level,body.plus,body.personality="D","3337f",1,10,"勇敢"
            body.parents={"P","D"}
            body.grandparents={"ギガデーモン","P","ジャミ","D"}
            body.baseStats={422,321,306,410,419,358}
            p.reworkItems={{nature=true,size=true,observed=true}}
            R.setCaps(p,db)
            goal=p.builds[1]
            high=known(mon("hi","Z","a","b"),{"ジャミ","ゴースト"},{"スライム","ドラゴン","ゴースト","ジャミ"})
            high.plus,high.level,high.personality,high.baseStats=85,100,"情熱家",stats(1800)
            spare=known(mon("back","D","other","extra"),{"P","Q"},{"スライム","ドラゴン","ゴースト","ジャミ"})
            spare.plus,spare.level,spare.personality,spare.baseStats=10,100,"情熱家",stats(1800)

            function prepared()
                -- Same ancestry as the level-one sample, with controlled
                -- measured level-100 values for a profitable detour.
                body.level=100
                body.baseStats={580,640,530,980,1000,730}
            end
            function route() return br.evaluate(p,1,body,high,spare,db) end
            function returned(before)
                local m=known(mon("carry","Z","a","b","c"),{"D","Z"},{"P","D","ジャミ","ゴースト"})
                m.level,m.plus,m.personality,m.baseStats=100,85,"情熱家",stats(1800)
                m.completed,m.completionToken=true,"abcdef0123456789"
                goal.bridgeKind,goal.reworkChild,goal.bridgeKey,goal.reworkBest="Z",true,"1234567890abcdef",before
                goal.rework=m.completionToken
                goal.redo={[goal.rework]=true}
                goal.bridgeReturn=spare.id
                return m
            end
        """)

    def test_both_pedigrees_and_native_training_before_the_first_birth(self):
        self.vm.execute(r"""
            local q,why=route()
            assert(not q and why.reason=="budget" and why.before==169 and why.after==172)
            prepared()
            q=assert(route())
            assert(q.ready and not next(q.training) and not q.final and q.uid==spare.id)
            assert(q.kind==high.kind and q.plus==85 and q.level==60)
            assert(q.before==245 and q.after==172 and q.score==7 and q.secondary==9)
            assert(#q.key==16 and not q.key:find("[^0-9a-f]"))
            for _,m in ipairs({body,spare,high}) do assert(m.level==100) end
            assert(body.baseStats[1]==580 and high.baseStats[1]==1800 and spare.baseStats[1]==1800)
            high.level,high.baseStats=30,stats(560)
            spare.level,spare.baseStats=20,stats(570)
            local train=assert(route())
            assert(not train.ready and train.training.hi>=60 and train.training.back>=60)
            assert(train.after<train.before and not train.training[body.id])
            assert(train.key==q.key and high.level==30 and spare.level==20)
            -- Training suggestions never enter the actual stat rows.
            high.level,spare.level=100,100
            assert(not route())
        """)

    def test_return_needs_live_lineage_level_skills_and_improvement(self):
        self.vm.execute(r"""
            local m=returned(169)
            local function check() return br.returnPlan(p,1,m,spare,db) end
            local q=assert(check())
            assert(q.ready and not q.final and q.before==169 and q.after==77)
            assert(q.score==7 and q.secondary==9 and q.uid==spare.id and q.key==goal.bridgeKey)
            m.parents={"Z","D"}
            assert(check().after==q.after)
            m.level,m.baseStats=1,stats(20)
            local train=assert(check())
            assert(not train.ready and train.training[m.id]==train.level and train.level>=60)
            assert(train.after==125 and train.after>q.after and train.after<169)
            m.level,m.baseStats=100,stats(1800)
            m.personality="勇敢"
            local r,e=check()
            assert(not r and e.blocked and e.reason=="budget" and e.after==172)
            m.personality="情熱家"
            goal.reworkMiss=77
            assert(not check())
            goal.reworkMiss=78
            assert(check().after==77)
            m.completionUnverified=true
            assert(not check())
            m.completionUnverified=nil
            m.parents={"P","Q"}
            assert(not check())
            m.parents={"D","Z"}
            m.skills[3]=nil
            assert(not check())
            m.skills[3]={id="c",points=0}
            spare.parents={"D","D"}
            assert(not check())
            spare.parents={"P","Q"}
            spare.id="replacement"
            assert(check().uid=="replacement")
            assert(goal.bridgeReturn=="back" and goal.reworkBest==169)
        """)

    def test_strict_identity_rank_and_stat_rejections(self):
        self.vm.execute(r"""
            prepared()
            local function deny(t,k,v)
                local saved=t[k]
                t[k]=v
                assert(not route(),k)
                t[k]=saved
            end
            deny(p,"onlyTwoSkills",true)
            deny(p,"buildMaxPlus",false)
            deny(p,"buildSeedMode","ignore")
            deny(goal,"rework",nil)
            deny(body,"completionUnverified",true)
            deny(body,"completionToken","different")
            deny(high,"id",body.id)
            deny(spare,"id",high.id)
            deny(spare,"kind","P")
            deny(spare,"completed",true)
            deny(spare,"parents",{"D","D"})
            deny(db.species.Z,"rank","invalid")
            deny(high,"completed",true)
            deny(high,"baseStats",nil)
            deny(body.baseStats,3,0)
            deny(spare.baseStats,4,0.25)
            deny(high,"grandparents",nil)
            deny(high,"personality","unknown")
            deny(spare,"level",101)
            deny(spare,"size","?")
            deny(high,"plus",100)
            deny(body,"plus",100)
            deny(spare,"plus",100)
            deny(p,"maxPlus",80)
            deny(goal,"reworkBest",173)
            deny(goal,"reworkMiss",173)
            deny(goal,"bridgeKind","Z")
            assert(route())
            body.skills={"a","c"}
            assert(route()) -- donor can supply the second target talent
            body.skills={"a","extra"}
            assert(not route()) -- third talent would be lost
        """)

    def test_repeated_route_is_blocked_until_the_measured_record_changes(self):
        self.vm.execute(r"""
            prepared()
            local q=assert(route())
            goal.bridgeTried=q.key
            spare.id,high.id="copy1","copy2"
            high.parents={"ゴースト","ジャミ"}
            spare.parents={"Q","P"}
            local no,why=route()
            assert(not no and why.reason=="repeat")
            goal.reworkBest=q.before-10
            local better=assert(route())
            assert(better.key~=q.key and better.before==q.before-10)
            goal.reworkMiss=better.after
            assert(not route())
        """)

    def test_projected_carrier_must_stay_under_the_effective_parent_limit(self):
        self.vm.execute(r"""
            prepared()
            high.plus,p.maxPlus=35,50
            local q,e=route()
            assert(not q and e.reason=="enhancement")
            high.plus,p.maxPlus=20,40
            q=assert(route())
            assert(q.ready and q.plus==40)
            high.level=30
            p.maxPlus=36
            q=assert(route())
            assert(q.plus<=36 and not q.ready and q.training.hi>=60 and q.training.hi<100)
        """)

    def test_independent_replay_prices_each_retained_profile_without_items(self):
        self.vm.execute(r"""
            local I=require("build_inheritance")
            local growth=require("build_growth")
            local plus=require("synthesis_priorities")
            local map=p.buildFamilies
            local function simulate(template,q)
                local initial={kind=high.kind,parents={body.kind,high.kind},
                    grandparents={body.parents[1],body.parents[2],high.parents[1],high.parents[2]},
                    level=q.level,size=template.size,personality=template.personality,baseStats={},
                    plus=select(3,plus.enhancement(body,high,8))}
                local a,b=I.base(body,map),I.base(high,map)
                local left,right=I.caps(body,map),I.caps(high,map)
                for i=1,6 do
                    local s=P.score(i,initial.parents,initial.grandparents,map)
                    local cap=P.limit("ブオーン",i,template.size,initial.plus,s,template.personality)
                    local gain=growth.forecast(0,cap,i,8,1)
                    -- Independently price the enhancement bonus before adding growth.
                    local top=math.max(P.limit("ブオーン",i,"S",initial.plus,s,P.targetNature(i)),
                        P.limit("ブオーン",i,"L",initial.plus,s,P.targetNature(i)))
                    local born=math.max(10,(a[i]+b[i])//4)+initial.plus*(left[i]+right[i])//(2*top)
                    initial.baseStats[i]=math.min(cap,born+gain*(q.level-1)//99)
                end
                assert(require("build_rework").lineageFits(p,1,initial,spare))
                local actual=assert(I.project(goal,initial,spare,p,1,true))
                return actual.seedTotal
            end
            prepared()
            math.randomseed(130)
            local accepted,blocked=0,0
            for k=1,120 do
                for i=1,6 do
                    body.baseStats[i]=math.random(300,1200)
                    high.baseStats[i]=math.random(200,1500)
                    spare.baseStats[i]=math.random(300,1300)
                end
                for _,m in ipairs({high,spare}) do
                    m.size=k%2==0 and "L" or "S"
                    m.personality=P.targetNature(math.random(1,6))
                end
                high.plus=math.random(1,85)
                local q=route()
                if q then
                    assert(q.ready and not q.final and q.after+1<q.before)
                    local cost=math.max(simulate(body,q),simulate(high,q))
                    assert(cost==q.after)
                    accepted=accepted+1
                else blocked=blocked+1 end
            end
            assert(accepted>20 and blocked>0)
        """)

    def test_only_confirmed_final_inventory_can_close_the_last_gap(self):
        self.vm.execute(r"""
            db.species.D.rank="S"
            db.species.D.catalogId="グランスライム"
            db=setmetatable({}, {__index=db})
            R.setCaps(p,db)
            goal=p.builds[1]
            goal.secondary=nil
            body.level,body.plus,body.baseStats=100,85,stats(600)
            -- Full caps would close the gap at Lv.60 with the birth bonus.
            -- Keep a real training requirement beyond the min-level gate.
            spare.plus,spare.baseStats=85,stats(1050)
            for _,m in ipairs({body,spare,high}) do m.personality="勇敢" end
            local q=assert(route())
            assert(q.final and q.ready and q.level==65 and q.after==0)
            p.reworkItems={{observed=true}}
            local no=assert(route())
            assert(not no.final and no.after==135)
            p.reworkItems=nil
            assert(route().after==135)
            p.reworkItems={{observed=true,nature=true,size=true}}
            p.buildAutoNature=false
            assert(route().after==135)
        """)

    def test_second_retention_repairs_two_slime_grandparents(self):
        # Capped external parents are synthetic references. The level-one
        # Metal Slime and selected rules reproduce the recorded budget.
        self.vm.execute(r"""
            spare.parents={"P","D"}
            via=known(mon("via","Q","a","extra"),{"ゴースト","D"},{"スライム","ドラゴン","ゴースト","ジャミ"})
            via.plus,via.level,via.personality,via.baseStats=3,100,"情熱家",stats(1800)

            db.species.Q.catalogId,db.species.Q.rank="バラモスゾンビ","S"
            db=setmetatable({},{__index=db})
            R.setCaps(p,db)
            goal=p.builds[1]
            high.baseStats,via.baseStats=stats(2800),stats(2800)
            via.plus=85
            high.parents={"Z","P"}
            high.grandparents={"Z","ゴースト","P","D"}
            via.parents={"Q","P"}
            via.grandparents={"Q","ゴースト","P","D"}
            spare.grandparents={"P","ピッキー","D","おどるほうせき"}
            spare.personality="積極的"
            high.personality,via.personality="普通","普通"
            assert(not br.viable(p,1,body,high,spare))
            assert(br.viable(p,1,body,high,spare,via))
            assert(not route())
            local function assess() return br.evaluate(p,1,body,high,spare,db,via) end
            local train=assert(assess())
            assert(train.before==169 and train.after==161 and not train.ready)
            assert(train.training["3337f"]==100 and train.level==60 and train.viaLevel==61)
            assert(train.score==7 and train.secondary==9 and not train.final)
            via.id=spare.id
            assert(not assess())
            via.id="via"
            via.completed=true
            assert(not assess())
            via.completed=nil
            via.level=5
            local early=assert(assess())
            assert(not early.ready and early.training.via>=60)
            via.level=100
            prepared()
            local q=assert(assess())
            assert(q.ready and q.via==via.id and q.viaKind==via.kind and q.viaPlus==85)
            local m=returned(q.before)
            goal.bridgeKey,goal.bridgeVia,goal.bridgeViaKind=q.key,q.via,q.viaKind
            m.personality,m.grandparents="普通",{"P","D","Z","P"}
            local function step() return br.viaPlan(p,1,m,via,spare,db) end
            local q2=assert(step())
            assert(q2.ready and q2.after==99 and q2.key~=q.key and not q2.via)
            assert(q2.mateKind==via.kind and q2.plus==85 and q2.kind==q.kind)
            assert(not br.returnPlan(p,1,m,spare,db))
            via.id="wrong"
            assert(not step())
            via.id="via"
            via.kind="P"
            assert(not step())
            via.kind="Q"
            goal.bridgeVia,goal.bridgeViaKind,goal.bridgeTried,goal.bridgeKey=nil,nil,q.key,q2.key
            assert(not step())
            m.parents,m.grandparents={"Z","Q"},{"D","Z","Q","P"}
            local q3=assert(br.returnPlan(p,1,m,spare,db))
            assert(q3.ready and q3.after==99 and q3.key==q2.key and not q3.via)
            assert(q3.score==7 and q3.secondary==9)
            m.grandparents={"Z","Q","Q","P"}
            assert(not br.returnPlan(p,1,m,spare,db))
        """)

    def test_running_out_of_enhancement_room_on_the_second_retention(self):
        self.vm.execute(r"""
            body.level,body.baseStats=100,stats(600)
            db.species.Q.rank="G"
            spare.parents={"P","D"}
            local via=known(mon("via","Q","a","extra"),{"ゴースト","D"},
                {"スライム","ドラゴン","ゴースト","ジャミ"})
            via.plus,via.level,via.personality,via.baseStats=3,100,"情熱家",stats(1800)
            high.plus,high.level=20,35
            p.maxPlus=52
            local q=assert(br.evaluate(p,1,body,high,spare,db,via))
            assert(q.plus==36 and q.viaPlus==52 and q.training.hi==60)
            p.maxPlus=51
            local bad,e=br.evaluate(p,1,body,high,spare,db,via)
            assert(not bad and e.reason=="enhancement")
        """)

    def test_x_rank_carrier_cannot_inherit_authority_for_plus_one_hundred(self):
        self.vm.execute(r"""
            body.level,body.baseStats=100,stats(600)
            db.species.Z.catalogId,db.species.Z.rank="しんりゅう","X"
            db=setmetatable({},{__index=db})
            spare.parents={"ジャミ","Q"}
            R.setCaps(p,db)
            goal=p.builds[1]
            goal.secondary=nil
            local q,e=route()
            assert(not q and e.reason=="enhancement")
            p.maxPlus=100
            assert(not route())
            p.protectMaxPlus=false
            local valid=assert(route())
            assert(valid.plus==100 and valid.ready and valid.after<valid.before)
        """)
