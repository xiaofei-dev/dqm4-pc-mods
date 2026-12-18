-- The ordinary birth comes first. A later rebuild owns the last item
-- promised at review. Use the real scan, job and ownership handoff.
return function(item,count,scenario)
    weak.baseStats=body.baseStats
    local ordinary=goal('D','a','other','c')
    ordinary.focus,ordinary.size=6,'S'
    local dual=scenario=='two_rebuilds'
    if dual then
        fresh.skills=mon('07','D','a','other','c').skills
        fresh.favorite,fresh.protected=true,true
        assert(store:add(fresh,ordinary))
        ordinary.rework,ordinary.redo=fresh.completionToken,{[fresh.completionToken]=true}
    end
    p.builds[3]=ordinary
    settings=assert(prefs:setBuilds(p.builds,settings.generation,db))
    settings=assert(prefs:setSeedMode('best',settings.generation))
    settings.maxPlus,settings.buildMaxPlus=99,true
    local single=scenario=='deselected'
    local intermediate=scenario=='intermediate'
    local size,book=item~='冷静',item~='S'
    local stock={S=size and count or 0,['冷静']=book and count or 0}
    roster=require('roster')
    roster.items=function() return {S=stock.S,['冷静']=stock['冷静']} end
    p=require('synthesis_settings').policy(settings,db,index,{P=true,Q=true,D=true,Z=true})
    require('rework_inventory').scan(p,settings,{nativeRoster=true,pairSession='live',saveKey='replay',monsters=list})
    assert(p.reworkItems[1].size==size and p.reworkItems[1].nature==book)
    local rows,s=scan(list,p.builds,p)
    if not dual and (not book or count==1) then
        -- Best range prices all birth rolls. The ordinary build cannot
        -- promise a final without a spare book for this zero-cost target.
        local estimate=assert(I.project(ordinary,fresh,strong,s.policy,3))
        assert(estimate.seedLow==0 and estimate.seedTotal>0)
        assert(require('build_seed_band').ceiling(s.policy,3)==0)
        for _,r in ipairs(rows) do assert(r.buildSlot~=3 or not r.buildFinal) end
        if intermediate then
            -- Replay an already-reviewed legacy pair. Ignore cannot
            -- distinguish an intermediate child from a completed one.
            -- The historical model exists only in this in-memory policy.
            p.buildSeedMode='strict'
        else
            settings=assert(prefs:setSeedMode('ignore',settings.generation))
            settings.maxPlus,settings.buildMaxPlus=99,true
            p=require('synthesis_settings').policy(settings,db,index,{P=true,Q=true,D=true,Z=true})
            require('rework_inventory').scan(p,settings,raw)
        end
        rows,s=scan(list,p.builds,p)
    end
    if dual then
        assert(#rows==2 and p.reworkItems[3].nature)
        local reviewed=assert(Search.subset(s,rows))
        local function prepare()
            local job=assert(B.prepare(reviewed,raw,'room',s.policy))
            assert(job.rows[1].reworkParent and job.rows[2].reworkParent)
            assert(require('rework_inventory').pending(job)[item]==2)
            return job
        end
        local ready,preview=prepare(),prepare()
        assert(B.confirm(ready,raw,'room') and B.recheck(ready,raw))
        stock[item]=1
        assert(not B.confirm(preview,raw,'room'))
        assert(not B.recheck(ready,raw))
        return
    end
    assert(p.reworkItems[3].observed and not p.reworkItems[3].nature and not p.reworkItems[3].size)
    assert(#rows==2 and rows[1].buildSlot==3 and rows[2].buildSlot==1)
    rows=assert(Search.subset(s,single and {rows[1]} or rows))
    policy=s.policy
    local job=assert(B.prepare(rows,raw,'room',policy))
    local held=require('rework_inventory').pending(job)
    local expected=single and 1 or count
    assert((held.S or 0)==(size and expected or 0))
    assert((held['冷静'] or 0)==(book and expected or 0))
    local required=require('rework_inventory').pending(job,true)
    assert((required.S or 0)==(size and not single and 1 or 0))
    assert((required['冷静'] or 0)==(book and not single and 1 or 0))
    assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
    assert(#job.rows==(single and 1 or 2) and job.rows[1].buildFinal and job.rows[1].buildSlot==3)
    assert(single or (job.rows[2].buildFinal and job.rows[2].buildSlot==1))
    tracker={invalidate=function()end}
    reserve=require('goal_reserve').open(root..'reserve')
    run={job=job}
    log=function() end

    local snapshot,first=raw,nil
    local function identify(m,prefix)
        m.pairIdentity=prefix..m.id
        m.buildIdentity=table.concat({m.size,'0',m.personality=='普通' and '0' or '6',
            '44','51','44','50','51','5a'},string.char(9))
    end
    local function birth(id,stat,expectedUses)
        local row=job.rows[job.index]
        local rebuild=row.buildSlot==1
        local now=rebuild and 2 or 0
        local child=known(mon(id,'D','a',rebuild and 'b' or 'other','c'),{'D','Q'},{'D','P','Q','Z'})
        child.plus,child.level=70,1
        child.baseStats={stat,stat,stat,stat,stat,stat}
        local correct=not rebuild and (scenario=='already' or intermediate)
        child.personality=(not book or correct) and '冷静' or '普通'
        child.size=(size and not correct) and 'L' or 'S'
        child.skills={}
        for i,key in ipairs(row.skills) do child.skills[i]={id=key,points=row.skillPoints[i]} end
        identify(child,'uid-')
        local function refresh()
            snapshot={nativeRoster=true,pairSession='live',saveKey='replay',registered=raw.registered,
                      monsters=rebuild and {first,child} or {child,body,weak}}
        end
        assert(B.advance(job,snapshot,'room',now,function()return true,nil,id end))
        refresh()
        assert(B.advance(job,snapshot,'room',now+1,function()error('duplicate submission')end))
        if rebuild then
            assert(job.state=='done')
            local ok,new=R.transfer(snapshot,job,store,prefs,settings,db)
            assert(ok,new)
            settings=new
        elseif single then
            assert(job.state=='done')
        else
            assert(job.state=='ready' and job.index==2 and B.recheck(job,snapshot))
        end
        roster.favoriteBuild=function(r,m) assert(r==snapshot and m==child) return true end
        assert(require('build_favorites').newborn(snapshot,job,db,log,store))
        assert(child.completed and child.favorite)
        local used=0
        roster.useItem=function(r,m,key)
            assert(r==snapshot and m==child and stock[key]>0)
            local nextBody={}
            for k,v in pairs(m) do nextBody[k]=v end
            if key=='S' then nextBody.size=key else nextBody.personality=key end
            identify(nextBody,'adjusted-'..key..'-')
            child=nextBody
            refresh()
            used,stock[key]=used+1,stock[key]-1
            return true,'ok'
        end
        roster.snapshot=function() return snapshot end
        for _=1,2 do
            local live,why=B.trainNewborn(job,snapshot,store,completed.train)
            assert(live==snapshot,why)
            assert(used==expectedUses,('slot %d expected %d debits, got %d'):format(row.buildSlot,expectedUses,used))
            assert(job.identities[id]==child.pairIdentity and job.expected[id]==B.fingerprint(child))
            assert(child.completed and child.favorite and store:verified(child))
        end
        if used>0 then assert(child.size=='S' and child.personality=='冷静') end
        return child
    end
    local kinds=item=='both' and 2 or 1
    first=birth('abc',9999,(count>1 or single) and kinds or 0)
    if single then
        assert(stock[item]==0 and store:verified(body))
        return
    end
    assert(stock.S+stock['冷静']==kinds and B.recheck(job,snapshot))
    if count==1 and scenario~='already' and not intermediate then assert(first.trainingNotice) end
    if scenario=='lost' then
        stock[item]=0
        assert(not B.recheck(job,snapshot))
        local invoked=false
        assert(not B.advance(job,snapshot,'room',2,function() invoked=true end))
        assert(not invoked and store:verified(first) and store:verified(body))
        return
    end
    local second=birth('abd',intermediate and 320 or 9999,intermediate and 0 or kinds)
    assert(stock.S+stock['冷静']==(intermediate and kinds or 0))
    assert(store:verified(first) and store:verified(second))
    if intermediate then
        assert(settings.builds[1].reworkChild and settings.builds[1].rework==second.completionToken)
        -- A new F6 scan, without a job, cannot turn an intermediate into a final birth.
        run=nil
        journal=J.open(root)
        journal.store=store
        settings=prefs:read()
        policy=require('synthesis_settings').policy(settings,db,index,snapshot.registered)
        assert(completed.train(snapshot)==snapshot and stock[item]==1)
        assert(store:verified(first) and store:verified(second))
    else
        assert(not settings.builds[1].rework)
    end
end
