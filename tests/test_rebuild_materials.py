"""Keep real roster IDs out of cleanup while preparing a donor."""
import unittest

import test_guidance_stock
import test_ranch_partner_switch


class RebuildMaterials(unittest.TestCase):
    def setUp(self):
        test_guidance_stock.ReplacementStock.setUp(self)
        self.vm.execute("""
            local materials=require("build_materials")
            policy.minLevel,policy.maxPlus=60,99
            policy.buildAnchors={[body.id]=3}
            policy.buildBodies={[3]=body}
            policy.buildLocks={}
            raw.nativeRoster,raw.pairSession=true,'session'
            function stage(edges,busy,block,pass)
                local report={body=body.id,condition=failed.condition,detail=failed.detail,training={}}
                local input={parentContext={policy=policy,blocked=block,quota={}},pairs=edges or {},pulse=function() end,
                    savePreviews=function() return function() end end}
                local s={db=db,raw=raw,moleDlc=true,byId={},input=input,buildReport={[3]=report}}
                for _,m in ipairs(raw.monsters) do
                    s.byId[m.id]=m
                    m.pairIdentity='live-'..m.id
                end
                local info={rows={},held={}}
                local function verify(scan,trial) if pass then return trial end end
                local function add(row) info.rows[#info.rows+1]=row end
                busy=busy or {}
                busy[mate.id]=true
                materials.apply(s,3,info,busy,verify,add,function(scan,r)
                    return {pair=r,detail='ready'}
                end)
                return s.buildReport[3],info
            end
            x=add("338d4",king,93)
            z=add("338df",king,93)
            spare=add("33361",body.kind,98)
            function edge(a,b)
                return {{a=a.id,b=b.id,children={{species=king,name='King',rank=7}}}}
            end
        """)

    def test_held_materials_exclude_only_required_copies_from_cleanup(self):
        self.vm.execute("""
            local r,info=stage()
            assert(r.guide and r.guide.kind and r.guide.kind~=king and r.guide.used[king]==1)
            assert(info.held[x.id] and not info.held[z.id] and not info.held[body.id])
            assert(info.held[spare.id] and r.returnSpare==spare.id and #info.rows==0)
            local taken=stage(nil,{[x.id]=true,[spare.id]=true})
            assert(taken.held[z.id] and not taken.held[x.id] and not taken.returnSpare)
            local blocked,nothing=stage(nil,nil,{[body.id]=true})
            assert(not next(nothing.held) and not blocked.returnSpare)
        """)

    def test_one_catch_then_training_then_verified_native_step(self):
        self.vm.execute("""
            local needed=stage().guide.kind
            y=add("beast",needed,1)
            local r,i=stage()
            assert(r.guide.nextUids and not r.guide.kind and i.held[x.id] and i.held[y.id])
            assert(not i.held[z.id] and #i.rows==0)
            y.level=93
            local rejected,j=stage({},nil,nil,true)
            assert(not j.held[y.id] and #j.rows==0 and rejected.guide.incompatible)
            local _,k=stage(edge(x,y),nil,nil,false)
            assert(#k.rows==0 and k.held[x.id] and k.held[y.id])
            local ready,l=stage(edge(x,y),nil,nil,true)
            local row=assert(l.rows[1])
            assert(#l.rows==1 and row.a==x.id and row.b==y.id and row.species==king)
            assert(not row.buildFinal and row.buildSlot==3 and not l.held[x.id] and l.held[spare.id])
            assert(body.completed and ready.body==body.id and not z.completed)
        """)


class NativeRebuildMaterials(unittest.TestCase):
    def test_two_kings_spare_slime_and_cleanup_in_one_real_planner_pass(self):
        test_ranch_partner_switch.RanchPartnerSwitch.setUp(self)
        test_ranch_partner_switch.RanchPartnerSwitch.metal_slime(self)
        self.vm.execute("""
            body.level=100
            body.baseStats={140,709,774,1087,1047,687}
            db.species.W.catalogId='ワイトキング'
            db=setmetatable({}, {__index=db})
            R.setCaps(p,db)
            strong.parents={}
            strong.grandparents={}
            strong.id,strong.level,strong.plus='338d4',93,0
            local spare=known(mon('33361','D','b','other'),{},{});spare.level,spare.plus=98,0
            local extra=known(mon('338df','W','b','other'),{},{});extra.level,extra.plus=93,0
            local free=known(mon('free','P','b','other'),{},{});free.level,free.plus=99,0
            local list={strong,weak,body,spare,extra,free}
            for _,m in ipairs(list) do m.pairIdentity='uid-'..m.id end
            local original=Search.prepare
            function Search.prepare(raw,...)
                raw.pairSession,raw.nativeRoster='live',true
                return original(raw,...)
            end
            function offer(x,y)
                if x==body.id or y==body.id then
                    if x==weak.id or y==weak.id then return {'D'} end
                    return {}
                end
                if x==weak.id or y==weak.id then return {'W'} end
                return {'P'}
            end
            local r,rows,s=trial(list)
            assert(#rows==2 and r.guide and not r.guide.kind and r.pair and not r.pair.final)
            assert(r.held[spare.id] and r.returnSpare==spare.id and body.completed)
            local prepared,cleaned
            for _,o in ipairs(rows) do
                assert(o.a~=body.id and o.b~=body.id and o.a~=spare.id and o.b~=spare.id)
                if o.buildSlot then
                    assert(o.buildSlot==1 and o.species=='W' and not o.buildFinal)
                    assert(o.a==strong.id and o.b==weak.id or o.b==strong.id and o.a==weak.id)
                    prepared=true
                else
                    assert(o.a==extra.id and o.b==free.id or o.b==extra.id and o.a==free.id)
                    cleaned=true
                end
            end
            assert(prepared and cleaned)
            local j=assert(B.prepare(rows,raw,'room',s.policy))
            assert(B.confirm(j,raw,'room') and B.recheck(j,raw))
        """)
