"""Exercise actual pair selection and inherited skill trees with competing recipes."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class CombinationPairingTests(unittest.TestCase):
    def setUp(self):
        vm = self.vm = LuaRuntime()
        vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            Search=require('pair_search')
            db={species={parent={name='亲本',rank='G',innate='Plain'},
                         child={name='普通子代',rank='G',innate='Plain'},
                         rare={name='高评级子代',rank='X',innate='Plain'}},
                skills={},maxPoints={},evolutions={SoloSource='A_Solo',P='F1',Q='F2',S='F3'},
                recipeGroups={Z_Duo={{'Left'},{'Right'}},Y_Duo={{'ExtraL'},{'ExtraR'}}}}
            for _,id in ipairs({'Plain','Left','Right','ExtraL','ExtraR','SoloSource','A_Solo',
                                'P','F1','Q','F2','S','F3','Z_Duo','Y_Duo'}) do
                db.skills[id]={name=id}
                db.maxPoints[id]=100
            end
            function mon(id,sp,trees)
                local skills={}
                for i,t in ipairs(trees) do skills[i]={id=t[1],points=t[2]} end
                return {id=id,kind='parent',level=30,plus=0,nickname='',protected=false,
                        unspent=sp,skills=skills}
            end
            function inherits(row,tree)
                for i,id in ipairs(row.skills) do if id==tree then return row.skillPoints[i] end end
            end
            function search(roster,children,policy,goal,extraSpecies,identified)
                local idx=assert(require('upgrade_plan').new(db))
                local raw={monsters=roster,registered={parent=true,rare=true,child=true}}
                if identified then
                    raw.pairSession='fixture'
                    for _,m in ipairs(roster) do m.pairIdentity='member'..m.id end
                end
                for _,id in ipairs(extraSpecies or {}) do raw.registered[id]=true end
                local filtered=assert(Search.prepare(raw,policy))
                local nativeReads=0
                local function preview(a,b,species,allocation)
                    nativeReads=nativeReads+1
                    local points,options={},{[db.species[species].innate]=0}
                    for _,id in ipairs({a,b}) do
                        for i,tree in ipairs(filtered.byId[id].skills) do
                            local n=tree.points+(allocation and allocation[id].skills[i].add or 0)
                            points[tree.id]=(points[tree.id] or 0)+n
                        end
                    end
                    for id,n in pairs(points) do
                        options[id]=n//2
                        if db.evolutions[id] and n>=db.maxPoints[id] then
                            local out=db.evolutions[id]
                            options[out]=options[out] or 0
                        end
                    end
                    -- These fixtures have exactly two singleton ingredient groups.
                    for out,groups in pairs(db.recipeGroups) do
                        local left,right=groups[1][1],groups[2][1]
                        if (points[left] or 0)>=db.maxPoints[left] and (points[right] or 0)>=db.maxPoints[right] then
                            options[out]=options[out] or 0
                        end
                    end
                    local skills={}
                    for id,n in pairs(options) do skills[#skills+1]={id=id,points=n} end
                    return {skills=skills,slots=math.min(3,#skills)}
                end
                local query=function(a,b) return children and children(a,b) or {'child'} end
                local function queryBatch(pairs)
                    local results={}
                    for i,pair in ipairs(pairs) do results[i]=query(pair[1],pair[2]) end
                    return results
                end
                local scan=assert(Search.begin(raw,db,idx,query,preview,queryBatch,filtered,goal))
                scan.nativeReads=function() return nativeReads end
                scan.filterCounts=require('parent_policy').explain(roster,filtered.policy)
                local done,rows
                repeat done,rows=Search.step(scan,2000,1); assert(done~=nil,rows) until done
                return scan,rows
            end
        """)

    def test_details_count_individuals_when_offers_share_the_same_parent(self):
        self.vm.execute("""
            local roster={}
            for i=1,6 do roster[i]=mon(tostring(i),0,{{'Plain',0}}) end
            local scan,rows=search(roster,function(a,b)
                if a=='6' or b=='6' then return {} end
                return (a=='1' or b=='1') and {'child'} or {}
            end)
            local p=scan.filterCounts.pairStats
            local u=p.unmatched
            assert(p.checked==15 and p.offers==4 and #rows==1)
            assert(u.total==4 and u.busy==3 and u.none==1)
            assert(u.total+2*p.planned==#scan.eligible)
        """)

    def test_raw_preview_reuse_preserves_batch_decisions_after_manual_edits_and_reserves(self):
        self.vm.execute("""
            local Scope=require('selection_scope')
            local Batch=require('batch')
            local function campaign(identified,minimum)
                local mons={mon('1',100,{{'Left',0},{'F1',0},{'F2',0}}),
                            mon('2',0,{{'Right',100},{'F3',100}}),
                            mon('3',0,{{'S',100},{'F4',0},{'F5',0}}),
                            mon('4',0,{{'Plain',0}})}
                db.evolutions.U,db.evolutions.V='F4','F5'
                for _,id in ipairs({'U','V','F4','F5'}) do db.skills[id]={name=id};db.maxPoints[id]=100 end
                local function choices(a,b)
                    if a=='1' and b=='2' or a=='3' and b=='4' then return {'child'} end
                    return {}
                end
                local policy=minimum>0 and {thresholds={F3=minimum}} or {}
                local scan,rows=search(mons,choices,policy,nil,nil,identified)
                local sel=assert(Scope.new(scan,rows))
                local facts={}
                for step=1,3 do
                    if step>1 then
                        for i,r in ipairs(sel.base) do if r.a=='3' then sel.cursor=i end end
                        assert(sel.base[sel.cursor].a=='3' and Scope.change(sel,'toggle'))
                    end
                    local job=assert(Batch.prepare(sel.rows,scan.raw,'room',policy))
                    assert(Batch.confirm(job,scan.raw,'room'))
                    local entries={}
                    for _,r in ipairs(sel.rows) do
                        local allocation=r.allocation and assert(require('roster').allocationWire(r.a,r.b,r.allocation)) or '-'
                        entries[#entries+1]=table.concat({r.a,r.b,r.species,table.concat(r.skills,','),
                            table.concat(r.skillPoints,','),r.spend,allocation},' | ')
                    end
                    facts[step]=table.concat(entries,' / ')
                end
                return facts,scan.nativeReads()
            end
            for _,floor in ipairs({0,1}) do
                local baseline,before=campaign(false,floor)
                local optimized,after=campaign(true,floor)
                for i=1,3 do assert(baseline[i]==optimized[i],baseline[i]..' versus '..optimized[i]) end
                if floor==0 then assert(optimized[1]:find('Z_Duo',1,true)) end
                assert(optimized[2]:find('F3',1,true) and not optimized[2]:find('Z_Duo',1,true))
                assert(optimized[1]==optimized[3] and after<before,after..' versus '..before)
            end
        """)

    def test_two_reserved_trees_can_share_a_child_and_batch_rechecks_actual_returns(self):
        self.vm.execute("""
            local batch=require('batch')
            local parents={mon('1',0,{{'Left',100}}),mon('2',0,{{'Right',100}})}
            local p={thresholds={Left=4,Right=1}}
            local scan,rows=search(parents,nil,p)
            assert(#scan.eligible==2 and #rows==1)
            local row=assert(Search.subset(scan,rows))[1]
            assert(inherits(row,'Left') and inherits(row,'Right') and inherits(row,'Z_Duo'))
            local job=assert(batch.prepare({row},scan.raw,'room',p))
            assert(batch.confirm(job,scan.raw,'room') and batch.recheck(job,scan.raw))
            for i,id in ipairs(row.skills) do if id=='Left' then row.skills[i]='Plain' end end
            assert(not batch.prepare({row},scan.raw,'room',p))
            local blocked,impossible=search({mon(1,0,{{'Left',0},{'P',0}}),mon(2,0,{{'Right',0},{'Q',0}})},
                nil,{thresholds={Left=1,Right=1,P=1,Q=1}})
            assert(#impossible==0 and blocked.filterCounts.pairStats.reserve==1)
            local _,same=search({mon(1,0,{{'Left',0}}),mon(2,0,{{'Left',0}})},nil,{thresholds={Left=2}})
            assert(#same==0)
        """)

    def test_37_protected_parents_can_fill_all_18_pairs_without_spending_any_tree(self):
        self.vm.execute("""
            local mons,p={}, {thresholds={},minLevel=40,maxPointGap=150}
            for i=1,37 do
                local id='Protected'..i
                db.skills[id],db.maxPoints[id],p.thresholds[id]={name=id},100,1
                mons[i]=mon(tostring(i),0,{{id,0},{'Plain',0}})
                mons[i].level=50
            end
            local scan,rows=search(mons,nil,p)
            assert(#scan.eligible==37 and scan.checked==666 and #rows==18)
            local stats=scan.filterCounts.pairStats
            assert(stats.checked==666 and stats.gap==0 and stats.reserve==0 and stats.offers==666 and stats.planned==18)
            local seen={}
            for _,row in ipairs(rows) do
                assert(not seen[row.a] and not seen[row.b])
                seen[row.a],seen[row.b]=true,true
                assert(inherits(row,'Protected'..row.a) and inherits(row,'Protected'..row.b))
            end
            table.remove(rows,3)
            local selected=assert(Search.subset(scan,rows))
            assert(#selected==17 and require('batch').prepare(selected,scan.raw,'room',p))
        """)

    def test_breakdown_reconciles_eligible_counts_and_keeps_sp_gap_separate(self):
        self.vm.execute("""
            local p={thresholds={Plain=10},minLevel=40,maxPlus=90,maxPointGap=10,onlyTwoSkills=true}
            local ranch={}
            for i=1,12 do
                ranch[i]=mon(i,0,{{'Plain',0},{'Left',0}})
                ranch[i].level=50
            end
            ranch[1].level=39
            ranch[2].party,ranch[2].favorite=true,true
            ranch[3].favorite=true
            ranch[4].plus=100
            ranch[5].kind='rare'
            ranch[6].plus=99
            ranch[7].skills[2]=nil
            ranch[8].protected=true
            ranch[10].unspent=200
            local f=assert(Search.prepare({monsters=ranch},p))
            local safe=require('parent_policy')
            local c=safe.explain(ranch,f.policy,{[9]=true})
            assert(c.total==12 and c.atLevel==11 and c.eligible==4 and #f.eligible==5)
            assert(c.rankX==nil and f.eligible[1].kind=='rare')
            for _,k in ipairs({'level','team','favorite','maxed','maxPlus','trees','other','locked'}) do
                assert(c[k]==1,k)
            end
            assert(not safe.pair(ranch[10],ranch[11],f.policy,f.quota))
            assert(safe.pair(ranch[11],ranch[12],f.policy,f.quota))
            local scan=search({ranch[10],ranch[11],ranch[12]},nil,{maxPointGap=10})
            local stats=scan.filterCounts.pairStats
            assert(stats.gap==2 and stats.offers==1 and stats.planned==1)
            assert(stats.unmatched.gap==1 and stats.unmatched.total==1)
        """)

    def test_rank_and_talent_order_reach_actual_search_goal_and_subset(self):
        self.vm.execute("""
            local mons={mon(1,0,{{'Left',100}}),mon(2,0,{{'Right',100}}),
                        mon(3,0,{{'Plain',0}}),mon(4,0,{{'Plain',0}})}
            db.species.grad={name='Graduate',rank='G',innate='A_Solo'}
            local rank={priorities={'rank','talents','diversity','discovery'}}
            local skill={priorities={'talents','rank','discovery','diversity','enhancement'}}
            local function offers(a,b)
                if a==1 and b==2 then return {'grad','rare'} end
                return {}
            end
            local native,rows=search(mons,offers,rank,nil,{'grad'})
            assert(#rows==1 and rows[1].species=='rare' and inherits(rows[1],'Z_Duo')==0)
            assert(Search.firstOnly(native,rows[1]).species=='rare')
            assert(Search.subset(native,rows)[1].species=='rare')
            local _,skills=search(mons,offers,skill,nil,{'grad'})
            assert(#skills==1 and skills[1].species=='grad' and inherits(skills[1],'A_Solo')==0)
            local function copies(a,b)
                if a==1 and b==2 then return {'rare'} end
                if (a==1 and b==3) or (a==2 and b==4) then return {'child'} end
                return {}
            end
            db.species.rare.innate='A_Solo'
            db.species.child.innate='A_Solo'
            local _,single=search(mons,copies,rank,{target='A_Solo',copies=1})
            assert(#single==1 and single[1].a==1 and single[1].b==2 and single[1].species=='rare')
            local _,both=search(mons,copies,rank,{target='A_Solo',copies=2})
            assert(#both==2 and both[1].species=='child' and both[2].species=='child')
        """)

    def test_wanted_species_precedes_a_conflicting_talent_and_skips_unrelated_cleanup(self):
        self.vm.execute("""
            db.species.wish={name='Wish',rank='X',innate='Plain',catalogId='ケイローン'}
            db.species.talent={name='Talent',rank='G',innate='A_Solo'}
            local mons={}
            for i=1,6 do mons[i]=mon(tostring(i),0,{{'Plain',0}}) end
            local function offers(a,b)
                if a..b=='12' then return {'wish'} end
                if a..b=='13' or a..b=='34' then return {'talent'} end
                if a..b=='56' then return {'child'} end
                return {}
            end
            local _,rows=search(mons,offers,{wantedSpecies={'wish'}},{target='A_Solo',copies=1})
            assert(#rows==2 and rows[1].species=='wish' and rows[1].wantedFinal)
            assert(rows[2].species=='talent' and rows[2].a=='3' and rows[2].b=='4')
            local function noRoute(a,b)
                if a..b=='12' then return {} end
                return offers(a,b)
            end
            local _,fallback=search(mons,noRoute,{wantedSpecies={'wish'}},{target='A_Solo',copies=1})
            assert(#fallback==1 and fallback[1].species=='talent')
        """)

    def test_hundred_parents_trade_one_tempting_pair_for_fifty_completed_recipes(self):
        self.vm.execute("""
            local mons={}
            for id=1,100 do
                local material=(id-1)%4<2 and 'Left' or 'Right'
                local trees={{material,100}}
                if id==1 then trees[2]={'ExtraL',100} end
                if id==2 then trees[2]={'ExtraR',100} end
                mons[id]=mon(id,0,trees)
            end
            local function choices(a,b)
                if a==1 and b==2 then return {'rare'} end
                if b==a+1 and a%2==1 then return {'rareSolo'} end
                if b==a+1 or a==1 and b==100 then return {'child'} end
                return {}
            end
            -- Both perfect matchings of the even cycle inherit 50 final trees.
            -- The X-ranked matching gets one Y_Duo and 49 innate A_Solo.
            -- Shifting all 50 pairs by one position gets 50 Z_Duo instead.
            db.species.rareSolo={name='高评级固有终阶',rank='X',innate='A_Solo'}
            local scan,rows=search(mons,choices,{priorities={"discovery","talents","diversity","rank","enhancement"}},nil,{"rareSolo"})
            assert(scan.checked==4950 and #rows==50)
            local used,duos={},0
            for _,row in ipairs(rows) do
                assert(row.a~=row.b and not used[row.a] and not used[row.b])
                used[row.a],used[row.b]=true,true
                for _,id in ipairs({'Z_Duo','Y_Duo'}) do
                    if inherits(row,id)==0 then duos=duos+1 end
                end
            end
            assert(duos==50,'actually inherited '..duos..' of 50 feasible dual-material trees')
            local one=assert(Search.firstOnly(scan,rows[1]))
            local subset=assert(Search.subset(scan,{rows[1],rows[2]}))
            assert(inherits(one,'Z_Duo')==0 and #subset==2)
            for _,row in ipairs(subset) do assert(inherits(row,'Z_Duo')==0) end
        """)

    def test_double_material_wins_a_competing_single_upgrade_on_same_budget(self):
        self.vm.execute("""
            local mons={mon(1,100,{{'SoloSource',0},{'Left',0}}),mon(2,0,{{'Right',100}})}
            local scan,rows=search(mons)
            assert(#rows==1 and rows[1].spend==100)
            local row=rows[1]
            assert(inherits(row,'Z_Duo')==0 and not inherits(row,'A_Solo'),table.concat(row.skills,','))
            assert(row.allocation[1].skills[2].add==100)
            assert(inherits(assert(Search.firstOnly(scan,row)),'Z_Duo')==0)
            local _,targeted=search(mons,nil,nil,{target='A_Solo',copies=1})
            assert(#targeted==1 and inherits(targeted[1],'A_Solo')==0)
        """)

    def test_all_4950_legal_pairs_retain_fifty_completed_recipes(self):
        self.vm.execute("""
            db.species.rareSolo={name='高评级固有终阶',rank='X',innate='A_Solo'}
            local mons={}
            for id=1,100 do
                local skills={{id<=50 and 'Left' or 'Right',100}}
                if id==1 then skills[2]={'ExtraL',100} end
                if id==2 then skills[2]={'ExtraR',100} end
                mons[id]=mon(id,0,skills)
            end
            local function choices(a,b)
                if a==1 and b==2 then return {'rare'} end
                return {(a<=50)==(b<=50) and 'rareSolo' or 'child'}
            end
            local scan,rows=search(mons,choices,{priorities={"discovery","talents","diversity","rank","enhancement"}})
            assert(#scan.input.pairs==4950 and #rows==50)
            local combos,new=0,0
            for _,row in ipairs(rows) do
                if inherits(row,'Z_Duo')==0 then combos=combos+1 end
                if row.species=='rareSolo' then new=new+1 end
            end
            assert(combos==48 and new>=1)
            _,rows=search(mons,choices,{priorities={"discovery","talents","diversity","rank","enhancement"}},nil,{'rareSolo'})
            assert(#rows==50)
            for _,row in ipairs(rows) do assert(inherits(row,'Z_Duo')==0) end
        """)

    def test_combo_respects_parent_locks_and_last_three_graduates(self):
        self.vm.execute("""
            local mons={mon(1,0,{{'Left',100},{'F1',0},{'F2',0}}),
                        mon(2,0,{{'Right',100},{'F3',0}})}
            local scan,rows=search(mons)
            assert(#rows==1)
            for _,id in ipairs({'F1','F2','F3'}) do assert(inherits(rows[1],id)==0) end
            assert(not inherits(rows[1],'Z_Duo'))
            assert((scan.input.pairs[1].combos or 0)==0,'all three slots protect final trees')
            local _,protected=search(mons,nil,{thresholds={F1=1}})
            assert(#protected==1 and inherits(protected[1],'F1')==0)
            mons[1].favorite,mons[1].protected=true,true
            _,protected=search(mons)
            assert(#protected==0)
        """)

    def test_backup_inherits_last_graduate_to_free_original_pairs_combo_slot(self):
        self.vm.execute("""
            for _,id in ipairs({'U','V','F4','F5'}) do db.skills[id]={name=id}; db.maxPoints[id]=100 end
            db.evolutions.U,db.evolutions.V='F4','F5'
            local mons={mon(1,0,{{'Left',100},{'F1',0},{'F2',0}}),
                        mon(2,0,{{'Right',100},{'F3',100}}),
                        mon(3,0,{{'S',100},{'F4',0},{'F5',0}}),mon(4,0,{{'Plain',0}})}
            local function choices(a,b)
                if a==1 and b==2 or a==3 and b==4 then return {'child'} end
                return {}
            end
            local scan,rows=search(mons,choices)
            assert(#rows==2)
            local copy,combo=rows[1],rows[2]
            assert(copy.a==3 and inherits(copy,'F3')==0 and inherits(copy,'F4') and inherits(copy,'F5'),
                   'a backup must be born first: '..table.concat(copy.skills,','))
            assert(combo.a==1 and inherits(combo,'F1') and inherits(combo,'F2') and inherits(combo,'Z_Duo')==0,
                   'the original pair has three usable slots: '..table.concat(combo.skills,','))
            assert(not inherits(combo,'F3'))
        """)
