"""Cross the full/sparse search boundary in both directions in one F6 session."""
import unittest

import test_scan_reuse


class RanchSizeTransitionTests(unittest.TestCase):
    def test_captures_and_party_moves_cross_the_sparse_threshold(self):
        base = test_scan_reuse.RepeatScanTests()
        self.addCleanup(base.doCleanups)
        base.setUp()
        base.vm.execute("""
            local q=db.species.q
            q.rank='X'
            q.catalogId=require('species_recipes').species[35][1]
            for _,id in ipairs({'r','z','spare'}) do db.species[id]={rank='G',name=id,innate='a'} end
            db.wantedGraph={rules={q={{'p','r'}}},carriers={},rank={p=1,r=1,z=1,spare=1,q=9},outputs={'q'}}
            raw={registered={p=true,r=true,z=true},monsters={},nativeRoster=true,pairSession='session',
                saveKey='same',pedigree={}}
            policy={wantedSpecies={'q'},minLevel=30,protectTeam=true,protectFavorite=true}
            local function add(kind)
                local id=('%03d'):format(#raw.monsters+1)
                local m=mon(id,30)
                m.kind,m.pairIdentity=kind,'gen'..id
                raw.monsters[#raw.monsters+1]=m
                return m
            end
            local left=add('p')
            add('r')
            for i=3,240 do add('z') end
            local function offers(x,y)
                if x=='001' and y=='002' then return {'q'} end
                if x=='003' and y=='004' or x=='239' and y=='241' then return {'spare'} end
                return {}
            end
            local function batch(pairs)
                local results={}
                for i,p in ipairs(pairs) do results[i]=offers(p[1],p[2]) end
                return results
            end
            local function scan(bank,limit,sparse)
                local f=assert(search.prepare(raw,policy))
                local s=assert(search.begin(raw,db,idx,offers,skills,batch,f))
                s.preparePreview,s.policy=scopes.new,f.policy
                local hit=search.reuse(s,bank,room)
                local done,rows
                repeat done,rows=search.step(s,limit,.10);assert(done~=nil,rows) until done
                if not hit then assert((s.input.sparseCleanup==true)==sparse,s.total) end
                assert(s.checked==s.total)
                local ids={}
                for _,r in ipairs(s.preparedScope.rows) do
                    ids[#ids+1]=r.a..r.b..r.species
                end
                table.sort(ids)
                local job=assert(require('batch').prepare(s.preparedScope.rows,raw,room,f.policy))
                assert(require('batch').confirm(job,raw,room))
                return table.concat(ids,','),hit
            end
            local function check(sparse,extra)
                local live=scan(cache,607,sparse)
                local fresh=scan({},2048,sparse)
                assert(live==fresh,live..' vs '..fresh)
                local expected='001002q,003004spare'..(extra and ',239241spare' or '')
                assert(live==expected,live)
                local again,hit=scan(cache,71,sparse)
                assert(hit and again==live)
            end
            check(false,false)
            local caught=add('z')
            check(true,true)
            caught.party=true
            check(false,false)
            caught.party=false
            left.pairIdentity='new'
            check(true,true)
        """)
