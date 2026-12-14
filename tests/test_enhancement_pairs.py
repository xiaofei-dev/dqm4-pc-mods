"""Extra ordinary matches only, using the real offer, spend and review paths."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import test_batch_combinations


class EnhancementPairTests(unittest.TestCase):
    def setUp(self):
        test_batch_combinations.CombinationPairingTests.setUp(self)
        self.vm.execute("""
            extra=require('enhancement_pairs')
            function residual(left,right,pa,pb,edit,children)
                local a,b=mon('a',0,left),mon('b',0,right)
                a.plus,b.plus=pa or 10,pb or 20
                local policy={maxPlus=100,protectMaxPlus=false,
                    thresholds={Left=1,Right=1,ExtraL=1,ExtraR=1}}
                local scan=search({a,b},children or function() return {'rare'} end,policy)
                scan.enhancePins,scan.enhancement=nil,nil
                scan.input.pulse=function() end
                if edit then edit(scan) end
                return extra.extend(scan,{},Search.subset),scan
            end
            l={{'Left',0}}
            r={{'Right',0}}
            plain={{'Plain',0}}
        """)

    def test_sparse_cleanup_revisits_unsampled_native_offers_without_requerying(self):
        self.vm.execute("""
            local mons,queries={},0
            for i=1,242 do
                mons[i]=mon(tostring(i),0,{{'F1',0},{'F2',0},{'F3',0}})
            end
            mons[1]=mon('1',0,{{'F1',0}})
            mons[3]=mon('3',0,{{'F2',0}})
            local s,rows=search(mons,function()
                queries=queries+1
                return {'rare'}
            end,{})
            assert(s.input.sparseCleanup and queries==29161)
            for _,e in ipairs(s.input.pairs) do assert(not (e.a=='1' and e.b=='3')) end
            assert(#rows==1 and s.refill and s.refill.added==1,#rows)
            assert(rows[1].a=='1' and rows[1].b=='3')
            local checked=assert(Search.subset(s,rows))
            assert(#checked==1 and inherits(checked[1],'F1') and inherits(checked[1],'F2'))
            assert(require('batch').prepare(checked,s.raw,'room',s.input.parentContext.policy))
        """)

    def test_refill_respects_remaining_stock_and_route_claims(self):
        self.vm.execute("""
            local mons={}
            for i=1,6 do mons[i]=mon(tostring(i),0,plain) end
            local s=search(mons,function(a,b)
                return tonumber(a)%2==1 and tonumber(b)==tonumber(a)+1 and {'rare'} or {}
            end,{thresholds={Plain=5}})
            s.input.withheld=3
            local pool=s.input.pairs
            s.input.pairs={}
            local rows=extra.extend(s,{},Search.subset,pool,{['1']=true})
            assert(#rows==1 and rows[1].a=='3')
            local again=extra.extend(s,rows,Search.subset,pool,{})
            assert(#again==1 and again[1]==rows[1])
            assert(require('batch').prepare(again,s.raw,'room',s.input.parentContext.policy))
        """)

    def test_competing_offers_preserve_incumbents_and_improve_cardinality(self):
        self.vm.execute("""
            function ramp()
                local policy={maxPlus=100,protectMaxPlus=false,
                    thresholds={Left=3,Right=3,F1=3,P=3,Q=3,ExtraL=3,ExtraR=3}}
                local mons={}
                for i,row in ipairs({
                    {76,'Q','Plain'},{67,'Left','Right','Plain'},{19,'Plain','P','ExtraR'},
                    {37,'ExtraL','ExtraR','P'},{73,'F1','Q','Left'},{65,'Q','Plain'},
                    {64,'Left','ExtraR','F1'},{72,'Plain','F1','P'},{81,'F1','Plain','ExtraR'},
                    {12,'ExtraR','ExtraL'},{27,'Plain','P','Right'},{70,'ExtraL','F1','Right'}
                }) do
                    local sk={}
                    for j=2,#row do sk[#sk+1]={row[j],0} end
                    local m=mon(tostring(i),0,sk)
                    m.plus=row[1]
                    mons[i]=m
                end
                return search(mons,function() return {'child','rare'} end,policy)
            end
            local extend=extra.extend
            extra.extend=function(s,rows) return rows end
            local _,base=ramp()
            extra.extend=extend
            local scan,rows=ramp()
            assert(#base==4 and #rows==5 and scan.refill.added==1)
            for i,old in ipairs(base) do
                local row=rows[i]
                assert(row.a==old.a and row.b==old.b and row.species==old.species)
                assert(row.spend==old.spend and table.concat(row.skills)==table.concat(old.skills))
            end
            local function carries(row)
                assert(row.a=='2' and row.b=='8' and row.species=='rare')
                assert(inherits(row,'Left') and inherits(row,'P') and inherits(row,'Right'))
            end
            carries(rows[5])
            local checked=assert(Search.subset(scan,rows))
            carries(checked[5])
            assert(require('batch').prepare(checked,scan.raw,'room',scan.input.parentContext.policy))
            carries(assert(Search.firstOnly(scan,rows[5])))
            local scope=require('selection_scope')
            local view=assert(scope.new(scan,rows))
            view.cursor=5
            assert(scope.change(view,'toggle') and #view.rows==4)
            assert(scope.change(view,'toggle') and #view.rows==5)
            carries(view.rows[5])
            local cache={}
            assert(not Search.reuse(scan,cache,'room'))
            scan.preparedScope=view
            require('scan_reuse').store(scan)
            scan.enhancePins=nil
            assert(Search.reuse(scan,cache,'room'))
            assert(scan.enhancePins['2'].carrySkills.Left)
            carries(assert(Search.firstOnly(scan,scan.preparedScope.base[5])))
        """)

    def test_f5_keeps_the_confirmed_trees_when_the_matcher_reverses_parents(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.vm.globals().path = (Path(temp.name) / 'resume').as_posix()
        # Without the F5 pin, the extra pair 3/10 reverses and replaces
        # F3 with A_Solo. F3's regular one-copy floor cannot detect this.
        self.vm.execute("""
            local function fixture()
                local policy={maxPlus=100,protectMaxPlus=false,thresholds={
                    Plain=3,F3=1,ExtraL=3,F1=3,F2=3,P=3,Right=3,ExtraR=1,Q=2,S=2}}
                local mons={}
                for i,row in ipairs({
                    {43,100,{'Right',100},{'S',0},{'SoloSource',0}},
                    {21,100,{'P',100},{'ExtraR',0},{'F2',0}},
                    {36,100,{'F3',100},{'SoloSource',0}},
                    {23,100,{'F3',100},{'F1',0}},
                    {11,0,{'Left',100},{'F3',100},{'ExtraL',0}},
                    {30,0,{'SoloSource',0},{'ExtraL',0}},
                    {35,100,{'SoloSource',0},{'P',0}},
                    {21,100,{'ExtraR',100},{'F2',0},{'ExtraL',0}},
                    {34,0,{'F2',0},{'S',0},{'Right',0}},
                    {47,0,{'F2',100},{'F1',100}},
                    {73,100,{'F1',100},{'S',0},{'F2',0}},
                    {67,0,{'ExtraL',0},{'SoloSource',100},{'F3',100}}
                }) do
                    local m=mon(tostring(i),row[2],{table.unpack(row,3)})
                    m.plus=row[1]
                    mons[i]=m
                end
                return search(mons,function() return {'child','rare'} end,policy)
            end
            local scan,rows=fixture()
            local raw,policy=scan.raw,scan.input.parentContext.policy
            local J,B=require('resume_journal'),require('batch')
            local function start(subset,resuming)
                local job=assert(B.prepare(subset,raw,'room',policy))
                return J.open(path):begin(job,raw,{resuming=resuming})
            end
            local function resume(query,preview)
                local report=assert(J.open(path):inspect(raw,policy))
                local filter=assert(Search.prepare(raw,policy,report.remainingOriginalStock))
                local s=assert(Search.begin(raw,db,scan.index,query or scan.children,preview or scan.readSkills,nil,filter))
                s.resume=true
                assert(Search.restrict(s,report.pairs))
                local done,result
                repeat done,result=Search.step(s,2000,1);assert(done~=nil,result) until done
                return s,result
            end
            local function check(r)
                assert(r.species=='rare' and inherits(r,'F1') and inherits(r,'F2') and inherits(r,'F3'))
                assert(r.carrySkills and r.carrySkills.F1 and r.carrySkills.F2 and r.carrySkills.F3)
            end
            assert(#rows==6 and B.prepare(rows,raw,'room',policy))
            -- F5 must recover the *old* batch, even though a new search
            -- now matches all six pairs. Recreate the original pins.
            local previous={}
            scan.enhancePins={}
            for i,p in ipairs({{'1','5'},{'2','6'},{'4','7'},
                    {'3','10',{F1=true,F2=true,F3=true}},{'8','9',{ExtraR=true,Right=true,S=true}}}) do
                local row={a=p[1],b=p[2],species='rare',rank=9,name='Rare',carrySkills=p[3]}
                previous[i]=row
                if p[3] then scan.enhancePins[row.a]=row end
            end
            rows=assert(Search.subset(scan,previous))
            assert(#rows==5 and rows[4].a=='3' and rows[4].b=='10' and rows[5].carrySkills.S)
            check(rows[4])
            assert(start(rows,false))
            local s,f5=resume()
            local pin
            for _,r in ipairs(f5) do if r.a=='10' and r.b=='3' then pin=r end end
            assert(pin)
            check(pin)
            check(assert(Search.firstOnly(s,pin)))
            assert(start(f5,true))
            local _,checked=resume()
            local found=false
            local extraPin=false
            for _,r in ipairs(checked) do
                if r.carrySkills and r.carrySkills.F1 then check(r);found=true
                elseif r.carrySkills then
                    assert(inherits(r,'S') and inherits(r,'Right') and inherits(r,'ExtraR'))
                    extraPin=true
                end
            end
            assert(found and extraPin)
            -- Losing the specific native offer must not authorize a different child.
            local _,skipped=resume(function() return {'child'} end)
            for _,r in ipairs(skipped) do assert(r.a~='10' and r.b~='10') end
            local function fewer(a,b,child,allocation)
                local native=scan.readSkills(a,b,child,allocation)
                if a=='10' or b=='10' then native.slots=2 end
                return native
            end
            local saved=policy.thresholds
            for _,thresholds in ipairs({saved,{}}) do
                policy.thresholds=thresholds
                local _,partial=resume(nil,fewer)
                assert(#partial>0)
                for _,r in ipairs(partial) do assert(r.a~='10' and r.b~='10') end
            end
            policy.thresholds=saved
            -- Both the sealed batch and journal reject a stale carry, including a
            -- caller that dropped the marker along with the protected talent.
            pin.skills,pin.skillPoints={'A_Solo','F1','F2'},{0,50,50}
            assert(not B.prepare({pin},raw,'room',policy))
            pin.carrySkills=nil
            local stale=assert(B.prepare({pin},raw,'room',policy))
            assert(not J.open(path):begin(stale,raw,{resuming=true}))
        """)

    def test_two_talent_parents_can_spend_only_budgeted_graduate_surplus(self):
        self.vm.execute("""
            function check(left,right,f1,f2,spares)
                local mons={mon('a',0,left),mon('b',0,right)}
                for i=1,spares do
                    local m=mon('stock'..i,0,{{'F1',0},{'F2',0}})
                    m.level=1
                    mons[#mons+1]=m
                end
                local policy={thresholds={Left=1,Right=1,F1=f1,F2=f2}}
                local s,rows=search(mons,function() return {'rare'} end,policy)
                if #rows==1 then
                    local row=rows[1]
                    assert(inherits(row,'Left') and inherits(row,'Right') and #row.skills==3)
                    assert(require('batch').prepare(rows,s.raw,'room',policy))
                    assert(#assert(Search.subset(s,rows))==1 and Search.firstOnly(s,row))
                    local cache={}
                    assert(not Search.reuse(s,cache,'room'))
                    s.preparedScope=assert(require('selection_scope').new(s,rows))
                    require('scan_reuse').store(s)
                    local replay=assert(Search.begin(s.raw,db,s.index,s.children,s.readSkills,s.childrenBatch,
                        assert(Search.prepare(s.raw,policy))))
                    assert(Search.reuse(replay,cache,'room'))
                    assert(#assert(Search.subset(replay,replay.preparedScope.base))==1)
                    local copy=assert(Search.begin(s.raw,db,s.index,s.children,s.readSkills,nil,
                        assert(Search.prepare(s.raw,policy))))
                    copy.resume=true
                    assert(Search.restrict(copy,rows))
                    local done,replayed
                    repeat done,replayed=Search.step(copy,64,1); assert(done~=nil,replayed) until done
                    assert(#replayed==1 and inherits(replayed[1],'Left') and inherits(replayed[1],'Right'))
                end
                return #rows,rows[1]
            end
            local a,b={{'F1',0},{'Left',0}},{{'F2',0},{'Right',0}}
            assert(check(a,b,4,4,8)==1)
            assert(check(a,b,4,4,3)==0)
            assert(check(a,b,4,4,2)==0)
            assert(check(a,b,nil,nil,8)==0)
            local dup={{'F1',0},{'Right',0}}
            local n,row=check(a,dup,1,nil,0)
            assert(n==1 and inherits(row,'F1'))
            assert(check(a,dup,2,nil,0)==0)
        """)

    def test_two_plus_two_precedes_mixed_then_regular_pairs(self):
        self.vm.execute("""
            local two={{'Left',0},{'Right',0}}
            local other={{'ExtraL',0},{'ExtraR',0}}
            local full={{'Plain',0},{'Left',0},{'ExtraR',0}}
            local function run(n,lower)
                local mons={}
                for i=1,n do
                    local sk=i<=n-lower and full or i==n and two or other
                    mons[i]=mon(('%03d'):format(i),0,sk)
                end
                local scan,rows=search(mons,function() return {'rare'} end,{})
                assert(#rows==n//2)
                local used={}
                for _,r in ipairs(rows) do
                    used[r.a],used[r.b]=r.b,r.a
                    assert(#r.skills==3)
                end
                local last=('%03d'):format(n)
                assert(used[last],n)
                if lower==2 then assert(used[last]==('%03d'):format(n-1),n) end
            end
            for _,n in ipairs({3,4,11,243}) do run(n,2);run(n,1) end
            local a,b,c=mon('a',0,plain),mon('b',0,two),mon('c',0,other)
            local _,rows=search({a,b,c},function(i,j) return i..j=='ac' and {} or {'rare'} end,{})
            assert(#rows==1 and rows[1].a=='b' and rows[1].b=='c')
        """)

    def test_mixed_and_three_plus_three_use_only_surplus_and_recheck_shared_floors(self):
        self.vm.execute("""
            for _,mixed in ipairs({true,false}) do
                local left={{'Left',0},{'F1',0}}
                if not mixed then left[3]={'F3',0} end
                local right={{'Right',0},{'ExtraL',0},{'F2',0}}
                local m=mon('stock',0,{{'F1',0},{'F2',0},{'F3',0}})
                m.level=1
                local policy={thresholds={Left=1,Right=1,ExtraL=1,F1=1,F2=1,F3=1}}
                local scan,rows=search({mon('a',0,left),mon('b',0,right),m},function() return {'rare'} end,policy)
                assert(#rows==1 and #rows[1].skills==3)
                for _,id in ipairs({'Left','Right','ExtraL'}) do assert(inherits(rows[1],id)) end
                assert(require('batch').prepare(rows,scan.raw,'room',policy))
                policy.thresholds.F1=2
                local _,blocked=search(scan.raw.monsters,function() return {'rare'} end,policy)
                assert(#blocked==0)
            end
            -- Both copies of Right and F2 appear in the second pair,
            -- but the first pair has already spent one of each spare.
            local a=mon('3',0,{{'Left',0},{'Right',0},{'F2',0}})
            local b=mon('4',0,{{'Right',0},{'F2',0},{'F1',0}})
            local c=mon('1',0,{{'Right',0},{'F2',0},{'Plain',0}})
            local d=mon('2',0,{{'ExtraL',0},{'ExtraR',0},{'P',0}})
            local e=mon('stock',0,{{'F1',0}});e.level=1
            local s=search({a,b,c,d,e},function(x,y) return x..y=='34' and {'rare'} or {} end,
                {thresholds={Left=1,Right=1,F2=1,F1=1}})
            s.input.pulse=function() end
            local prefix={a='1',b='2',skills={'Plain','ExtraL','ExtraR'},species='rare',rank=9,name='Rare',
                skillPoints={0,0,0},upgrades={},combinations={},spend=0}
            local rows=extra.extend(s,{prefix},Search.subset,s.input.pairs)
            assert(#rows==2 and inherits(rows[2],'Right') and inherits(rows[2],'F2') and inherits(rows[2],'Left'))
        """)

    def test_one_spare_cannot_pay_for_two_pairs(self):
        self.vm.execute("""
            local mons={}
            for i=1,4 do
                mons[i]=mon(tostring(i),0,{{'F1',0},{i%2==1 and 'Left' or 'Right',0}})
            end
            local policy={thresholds={Left=2,Right=2,F1=3}}
            local s,rows=search(mons,function(a,b)
                return (a=='1' and b=='2' or a=='3' and b=='4') and {'rare'} or {}
            end,policy)
            assert(#rows==1 and inherits(rows[1],'F1') and inherits(rows[1],'Left') and inherits(rows[1],'Right'))
            assert(require('batch').prepare(rows,s.raw,'room',policy))
        """)

    def test_future_skill_claims_are_explained_on_both_two_talent_parents(self):
        self.vm.execute("""
            local a=mon('a',0,{{'Left',0},{'ExtraL',0}})
            local b=mon('b',0,{{'Right',0},{'ExtraR',0}})
            local s,rows=search({a,b},nil,{thresholds={Left=1,Right=1,Y_Duo=1}})
            local stats=s.filterCounts.pairStats
            assert(#rows==0 and stats.unmatched.loss==2 and stats.unmatched.none==0)
            local model=require('workshop_ui').preview({search=s,rows=rows,scope={base=rows,mode='all'}})
            local detail=model.emptyReport[3]
            assert(detail.kind=='twoSkill' and detail.text:find('ExtraL',1,true) and detail.text:find('ExtraR',1,true))
            local _,count=detail.text:gsub('→ Y_Duo','')
            assert(count==2)
        """)

    def test_mixed_pairs_carry_all_three_skills_without_duplicate_copy_loss(self):
        self.vm.execute("""
            local one=residual(l,plain)
            assert(#one==1 and inherits(one[1],'Left'))
            local full=residual(l,{{'Right',0},{'F1',0}})
            assert(#full==1 and inherits(full[1],'Left') and inherits(full[1],'Right')
                and inherits(full[1],'F1'))
            assert(#residual(l,l)==0)
            assert(#residual({{'Left',0},{'F1',0}},{{'Right',0},{'F1',0}})==0)
            assert(#residual({{'Left',0},{'ExtraL',0}},{{'Right',0},{'ExtraR',0}})==0)
            assert(#residual(plain,plain)==0)
        """)

    def test_no_plus_loss_and_no_protected_capped_parent(self):
        self.vm.execute("""
            assert(#residual(l,r,100,100)==0)
            assert(#residual(l,r,100,55)==1)
            assert(#residual(l,plain,100,55)==0)
            local function protect(s)
                s.input.parentContext.policy.maxPlus=99
                s.input.parentContext.policy.protectMaxPlus=true
            end
            assert(#residual(l,r,100,55,protect)==0)
            assert(#residual(l,r,55,100,protect)==0)
            assert(#residual(l,r,10,20,nil,function() return {'child'} end)==0)
        """)

    def test_occupied_shortlists_refill_from_each_parents_own_offers(self):
        self.vm.execute("""
            -- Two groups compete for the same few high-gain partners.
            -- Pre-ranking only eight offers per parent left 16 pairs here.
            local policy={maxPlus=100,protectMaxPlus=false,thresholds={Left=1,Right=1}}
            local roster={}
            for i=1,200 do
                local m=mon(tostring(i),0,i%2==0 and l or r)
                m.plus=(i*11)%90
                roster[i]=m
            end
            local raw={monsters=roster,registered={parent=true,rare=true,child=true}}
            local previews=0
            local function preview()
                previews=previews+1
                return {slots=3,skills={{id='Left',points=0},{id='Right',points=0},{id='Plain',points=0}}}
            end
            local idx=assert(require('upgrade_plan').new(db))
            local scan=assert(Search.begin(raw,db,idx,function() error('re-query') end,preview,nil,
                assert(Search.prepare(raw,policy))))
            local offers=scan.input.pairs
            local children={{species='rare',name='Rare',rank=9}}
            for i=1,#roster do
                for j=i+1,#roster do
                    offers[#offers+1]={a=tostring(i),b=tostring(j),children=children}
                end
            end
            local rows=extra.extend(scan,{},Search.subset)
            assert(#offers==19900 and #rows==96 and scan.enhancement.reviews==96 and previews==96)
            local seen={}
            for _,row in ipairs(rows) do
                assert(not seen[row.a] and not seen[row.b] and row.a~=row.b)
                seen[row.a],seen[row.b]=true,true
                assert(inherits(row,'Left') and inherits(row,'Right'))
            end
        """)

    def test_ordinary_only_and_never_touches_route_or_blocked_parents(self):
        self.vm.execute("""
            for _,edit in ipairs({
                function(s) s.wantedRoute={held={a=true}} end,
                function(s) s.wantedRoute={pedigreePins={b=true}} end,
                function(s) s.wantedRoute={rows={{a='a',b='q'}}} end,
                function(s) s.wantedRoute={goals={rare=true}} end,
                function(s) s.input.parentContext.blocked={a=true} end,
                function(s) s.input.pairs[1].routeOnly=true end,
                function(s) s.input.smart=false end,
                function(s) s.onlyPairs={} end,
                function(s) s.resume={} end,
                function(s) s.goal={} end,
                function(s) s.input.prioritizeCopies=true end,
                function(s) s.input.maxPairs=1 end
            }) do assert(#residual(l,r,10,20,edit)==0) end
        """)

    def test_native_preview_must_confirm_slots_and_each_talent(self):
        self.vm.execute("""
            for _,preview in ipairs({
                function() return nil,'unavailable' end,
                function() return {slots=1,skills={{id='Left',points=0},{id='Right',points=0}}} end,
                function() return {slots=2,skills={{id='Left',points=0},{id='Plain',points=0}}} end
            }) do
                local result,scan=residual(l,r,10,20,function(s) s.readSkills=preview end)
                assert(#result==0 and not scan.enhancePins and scan.enhancement.reviews==1)
            end
        """)
