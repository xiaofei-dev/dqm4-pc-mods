-- Conditioning is a pause on a verified, necessary birth. It must neither
-- create a new cross nor re-open a finished build to chase a stat roll.
local locale=require("synth_locale")
local peak=require("build_peak")
local M={}
local words={
    ["zh-Hans"]={"先练亲本，减少种子","多项差值大时先预留亲本。练级后按 F6 复核，差距缩小可提前合成。","先练亲本",
        "现在合成，子代到 Lv.100 预计需 %d 个种子或果实。亲本练满相关属性最多省 %d 个。",
        "练级后按 F6 复核。每次合成后按子代实际六维再规划。","当前共差约 %d 个种子或果实。先按路线合成、练子代，血统和技能达标后再补。"},
    ["zh-Hant"]={"先練親本，減少種子","多項差距大時先預留親本。練級後按 F6 複查，差距縮小可提前合成。","先練親本",
        "現在合成，子代到 Lv.100 預計需 %d 個種子或果實。親本練滿相關能力最多省 %d 個。",
        "練級後按 F6 複查。每次合成後依子代實際六維重新規劃。","目前共差約 %d 個種子或果實。先依路線合成、練子代，血統和技能達標後再補。"},
    en={"Train parents to save seeds","Reserve parents for large gaps across several stats. Check again with F6 as they level. You may be able to synthesise earlier.","Train parents",
        "Breeding now would cost about %d seeds or fruit at Lv.100. Capping the relevant parent stats could save up to %d.",
        "Press F6 after training. Recheck the child's six stats after each birth.","About %d seeds or fruit short today. Breed and train first. Save items until the lineage and talents match."},
    ja={"親を育てて種を節約","複数の能力が大きく不足する場合に親を確保。育成後に F6 で再確認し、差が縮めば早めに配合できます。","親を育成",
        "今配合すると子が Lv.100 で必要な種・木の実は約 %d 個。親の該当能力が上限なら最大 %d 個節約。",
        "育成後に F6 で再確認。配合ごとに子の能力6項目を確認。","今の不足分は種・木の実で約 %d 個。まず配合と育成を進め、血統とスキルが揃ってから補いましょう。"},
    ko={"부모 육성으로 씨앗 절약","여러 능력치가 크게 부족하면 부모를 확보합니다. 육성 후 F6으로 확인하면 일찍 배합할 수도 있습니다.","부모 육성",
        "지금 배합하면 자손이 Lv.100에 필요한 씨앗과 열매는 약 %d개입니다. 부모의 해당 능력치가 상한에 도달하면 최대 %d개를 아낄 수 있습니다.",
        "육성 후 F6으로 확인하세요. 배합할 때마다 자손의 여섯 능력치를 다시 확인합니다.","현재 씨앗과 열매 약 %d개가 필요합니다. 배합과 육성을 먼저 하고 혈통과 스킬이 맞으면 보충하세요."},
    fr={"Entraîner les parents","Réserve les parents si plusieurs stats sont faibles. Vérifiez avec F6 après entraînement pour accélérer la synthèse.","Entraîner les parents",
        "Synthèse immédiate : environ %d graines ou fruits au niv. 100. Parents au plafond utile : économie maximale de %d.",
        "Après entraînement, appuyez sur F6. Vérifiez les six stats après chaque naissance.","Il manque environ %d graines ou fruits. Faites les synthèses et entraînez les petits. Attendez la lignée et les talents voulus avant de les utiliser."},
    de={"Eltern trainieren","Reserviert Eltern bei mehreren großen Lücken. Nach dem Training mit F6 prüfen, ob die Synthese schon sinnvoll ist.","Eltern trainieren",
        "Bei sofortiger Synthese fehlen auf Stufe 100 etwa %d Samen oder Früchte. Mit maximalen Elternwerten lassen sich bis zu %d sparen.",
        "Nach Training F6 drücken. Nach jeder Synthese die sechs Werte neu prüfen.","Aktuell fehlen etwa %d Samen oder Früchte. Erst synthetisieren und trainieren. Nur bei passender Linie und Talenten auffüllen."},
    es={"Entrenar a los progenitores","Si faltan muchos puntos en varios atributos, reserva a los progenitores. Pulsa F6 tras entrenar para comprobar si ya puedes sintetizar.","Entrenar progenitores",
        "Si sintetizas ahora, harán falta unas %d semillas o frutas al niv. 100. Maximizar los atributos útiles de los progenitores ahorraría hasta %d.",
        "Pulsa F6 tras entrenar. Revisa los seis atributos después de cada síntesis.","Ahora faltan unas %d semillas o frutas. Sintetiza y entrena primero. Espera al linaje y los talentos deseados antes de usarlas."},
    it={"Allena i genitori","Riserva i genitori se più statistiche sono molto basse. Premi F6 dopo averli allenati per verificare se puoi già eseguire la sintesi.","Allena i genitori",
        "Con la sintesi ora servirebbero circa %d semi o frutti al liv. 100. Con le statistiche utili dei genitori al massimo puoi risparmiarne fino a %d.",
        "Premi F6 dopo l'allenamento. Ricontrolla le sei statistiche dopo ogni sintesi.","Ora mancano circa %d semi o frutti. Prima esegui la sintesi e allena i figli. Usa gli oggetti solo quando lignaggio e talenti corrispondono."},
}
function M.words() return words[locale.current()] or words.en end
function M.caption() return locale.keys(M.words()[2]) end

-- Advisory text for a living, unfinished individual.
function M.warning(g,mode)
    if g.level~=100 or g.target or not g.seedTotal then return end
    local b=require("build_seed_mode")
    if not b.accepts(mode or "light",b.count(g.rows)) then return M.words()[6]:format(g.seedTotal) end
end

local function ceiling(m,base,i,map)
    if m.level>=100 then return base[i] end
    local score=peak.score(i,m.parents,m.grandparents,map)
    return peak.limit(peak.catalogKey(m.kind,map),i,m.size,m.plus,score,m.personality)
end

local budget=require("build_seed_mode")
-- Short labels are also used in the field overlay. A missing projection
-- is distinct from a verified pair whose best case still exceeds the cap.
local limits={
    ["zh-Hans"]={"预计至少 %d 颗","现在合成，子代到 Lv.100 预计需 %d 颗。亲本练满最多省 %d 颗，仍至少需 %d 颗。","要求 0 颗","最多 2 项，每项不超过 9 颗"},
    ["zh-Hant"]={"預計至少 %d 顆","現在配種，子代到 Lv.100 預計需 %d 顆。親本練滿最多省 %d 顆，仍至少需 %d 顆。","要求 0 顆","最多 2 項，每項不超過 9 顆"},
    en={"Est. at least %d seeds","At Lv.100 the child would need about %d seeds. Training both parents could save up to %d, leaving at least %d.","Zero seeds","Up to 2 stats, at most 9 seeds each"},
    ja={"最低でも約%d個","今配合すると子はLv.100で約%d個必要です。親を育てても最大%d個しか減らせず、最低%d個必要です。","種は0個","2項目まで、各9個以内"},
    ko={"최소 약 %d개","지금 배합하면 자식은 Lv.100에 약 %d개가 필요합니다. 부모를 키워도 최대 %d개만 절약되어 최소 %d개가 필요합니다.","씨앗 0개","능력치 2개까지, 각각 9개 이하"},
    fr={"Au moins %d graines","Au niv. 100, le petit aurait besoin d’environ %d graines. Entraîner les parents en économiserait au plus %d. Il en faudrait encore au moins %d.","Aucune graine","2 stats au plus, 9 graines par stat maximum"},
    it={"Almeno %d semi","Al liv. 100 il figlio richiederebbe circa %d semi. Allenando i genitori si risparmiano fino a %d semi. Ne servirebbero ancora almeno %d.","Nessun seme","Fino a 2 statistiche, massimo 9 semi ciascuna"},
    de={"Mind. ca. %d Samen","Auf Stufe 100 bräuchte der Nachwuchs etwa %d Samen. Training der Eltern spart höchstens %d. Mindestens %d bleiben nötig.","Keine Samen","Bis zu 2 Werte mit je höchstens 9 Samen"},
    es={"Al menos %d semillas","Al nv. 100 la cría necesitaría unas %d semillas. Entrenar a los padres ahorraría como máximo %d. Aún harían falta al menos %d.","Cero semillas","Hasta 2 atributos con 9 semillas como máximo por atributo"},
}
local function minimum(c)
    if c and c.cost and c.saving then return c.minimum or c.cost-c.saving end
end
function M.blockedAction(c)
    local n=minimum(c)
    if not n then return require("build_peak_text")()[11] end
    local l=limits[locale.current()] or limits.en
    return budget.words()[6].." · "..l[1]:format(n)
end
function M.blockedDetail(c)
    local n=minimum(c)
    if not n then return budget.words()[8] end
    local l=limits[locale.current()] or limits.en
    local note=c.original and (require("build_strategy").original(c.original).."\n") or ""
    return note..l[2]:format(c.cost,c.saving,n).."\n"..l[c.mode=="strict" and 3 or 4].." · "..budget.words()[7]
end
local inherit=require("build_inheritance")
local grade=require("species_route_graph").grade
local forecast=require("build_growth").forecast

-- The ranch snapshot has the actual six values but no per-stat level
-- curves. Average gains are only for picking a training checkpoint. The
-- decision to breed ALWAYS uses the live parents, never this estimate.
local function parent(m,map,db)
    local base=inherit.base(m,map)
    local species=db.species[m.kind]
    local rank=species and grade(species.rank)
    local limit,gain={},{}
    for i=1,6 do
        limit[i]=ceiling(m,base,i,map)
        if not limit[i] then return end
        gain[i]=forecast(0,limit[i],i,rank,1) or 0
    end
    return function(i,levels,optimistic)
        if optimistic then return limit[i] end
        return math.min(limit[i],base[i]+gain[i]*math.min(levels,100-m.level)//99)
    end
end

local function baseline(p,slot,a,b,child)
    local spec=p.builds[slot]
    if not (spec.rework and p.buildMaxPlus and p.buildSeedMode and child
        and child.score and child.score>=peak.goalScore(spec,p.buildFamilies)
        and child.plus>=p.buildCaps[slot].cap) then return end
    local matches=require("build_rework").matches
    local body=matches(spec,a) and a or matches(spec,b) and b
    if not body then return end
    local t,estimate=require("build_growth").reworkTarget(body,p,slot)
    if not (t and t.seedTotal) then return end
    if budget.accepts(p.buildSeedMode,budget.count(t.rows)) then return nil,nil,t.seedTotal end
    return t.seedTotal,estimate and body or nil,t.seedTotal
end

-- This is a preview annotation only. The batch validates both parents and
-- repeats assess() on the live snapshot before each irreversible operation.
function M.progress(p,slot,a,b)
    local spec=p.builds and p.builds[slot]
    if not (spec and spec.rework and spec.focus and p.buildSeedMode and p.buildSeedMode~="ignore") then return end
    local child=inherit.project(spec,a,b,p,slot)
    local before,uncertain=baseline(p,slot,a,b,child)
    if before and not uncertain and child.seedTotal<before and not budget.accepts(p.buildSeedMode,budget.count(child.rows))
        and not M.assess(p,slot,a,b) then
        return {before=before,after=child.seedTotal}
    end
end

local function checkpoints(mode,a,b,map,child,db,last,before,uncertain)
    local x,y=parent(a,map,db),parent(b,map,db)
    if not x or not y then return end
    local function usage(left,right,optimistic)
        local count,largest,total=0,0,0
        for i,r in ipairs(child.rows) do
            if r.gap>0 then
                local born=math.max(1,(x(i,left,optimistic)+y(i,right,optimistic))//4)
                local n=(math.max(0,r.gap+r.now-born)+2)//3
                total=total+n
                if n>0 then count=count+1; largest=math.max(largest,n) end
            end
        end
        return budget.accepts(mode,count,largest),total
    end
    local possible,best=usage(0,0,true)
    local saving=child.seedTotal-best
    if last and not possible and (not before or best>=before) then return {},saving,true end
    local improving=last and not possible and before~=nil
    if saving<=0 and not (improving and uncertain) then return {},0,false end
    local left,right=100-a.level,100-b.level
    local fits,low=usage(left,right)
    if last and not fits and before and low<before then improving=true end
    if improving and low>=before then return {},saving,true end
    -- Find the shortest shared training interval. Both parents can gain
    -- levels together. Trim unnecessary levels from either parent's task.
    local function first(upper,ok)
        local lo=0
        while lo<upper do
            local mid=(lo+upper)//2
            if ok(mid) then upper=mid else lo=mid+1 end
        end
        return lo
    end
    if fits or low<child.seedTotal then
        local function useful(l,r)
            local pass,total=usage(l,r)
            return pass or not fits and total<=low
        end
        local n=first(math.max(left,right),function(k) return useful(k,k) end)
        left=first(math.min(n,left),function(k) return useful(k,n) end)
        right=first(math.min(n,right),function(k) return useful(left,k) end)
    else
        -- Unknown rank or a flat average near Lv.100. Only train a parent
        -- that can still contribute to one of the deficient attributes.
        local l,r=false,false
        for i,row in ipairs(child.rows) do
            if row.gap>0 then
                l=l or x(i,0,true)>x(i,0)
                r=r or y(i,0,true)>y(i,0)
            end
        end
        if not l then left=0 end
        if not r then right=0 end
    end
    local training={}
    if left>0 then training[a.id]=a.level+left end
    if right>0 then training[b.id]=b.level+right end
    if improving and uncertain then training[uncertain.id]=100 end
    return training,saving,false,improving
end

function M.assess(p,slot,a,b,db)
    local spec=p.builds and p.builds[slot]
    local mode=budget.mode(p)
    if mode=="ignore" or not (spec and spec.focus and a and b) then return end
    db=db or {species={}}
    local map=p.buildFamilies
    local cap=p.buildCaps and p.buildCaps[slot]
    if not cap then return end
    local goal=peak.goalScore(spec,map)
    local child=inherit.project(spec,a,b,p,slot)
    local score=child and child.score or peak.predict(spec,a,b,map)
    local plus=child and child.plus or select(3,require("synthesis_priorities").enhancement(a,b,cap.rank))
    local last=plus and plus>=cap.cap and (not score or score>=goal)
    if not last and not p.buildTrain then return end
    local training,saving,blocked,improving,original
    if child then
        if budget.accepts(mode,budget.count(child.rows)) then return end
        local before,uncertain
        before,uncertain,original=baseline(p,slot,a,b,child)
        training,saving,blocked,improving=checkpoints(mode,a,b,map,child,db,last,before,uncertain)
        -- Intermediate crosses may be necessary to improve the foundation.
        -- Never block them on an unreachable final budget.
        if training and not blocked and not next(training) then return end
    end
    local condition={a=a.id,b=b.id,cost=child and child.seedTotal,saving=saving,score=score,mode=mode}
    condition.minimum=minimum(condition)
    condition.improving,condition.original=improving,original
    local l,t=M.words(),budget.words()
    local lines={budget.title(mode)}
    local status=l[3]
    local function name(m)
        local row=db.species[m.kind]
        return row and row.name or m.kind
    end
    if not training then
        if not last or not p.buildSeedMode then return end
        training,blocked,status={},true,require("build_peak_text")()[11]
        lines[#lines+1]=t[8]
    else
        if blocked then
            status=t[6]
        else
            for _,m in ipairs({a,b}) do
                if training[m.id] then
                    lines[#lines+1]=name(m).." · Lv."..m.level.." → ≈ Lv."..training[m.id]
                end
            end
        end
        local labels,items=require("build_peak_text")()[1],{}
        local lineage=score.."/"..goal
        if spec.rework then
            local matches=require("build_rework").matches
            local body=matches(spec,a) and a or matches(spec,b) and b
            local current=body and peak.score(spec.focus,body.parents,body.grandparents,map)
            if current then lineage=current.."/"..goal.." → "..lineage end
        end
        lines[#lines+1]=name(a).." × "..name(b).." → "..name({kind=spec.species}).." +"..child.plus..
            " · "..labels[spec.focus].." "..require("build_peak_text")()[6].." "..lineage
        for i,row in ipairs(child.rows) do
            if row.seeds>0 then items[#items+1]=labels[i].." × "..row.seeds end
        end
        if not blocked and original then lines[#lines+1]=require("build_strategy").original(original) end
        lines[#lines+1]=blocked and M.blockedDetail(condition) or l[4]:format(child.seedTotal,saving)
        lines[#lines+1]=table.concat(items," / ")
        if not blocked then lines[#lines+1]=locale.keys(improving and require("build_strategy").words()[3] or l[5]) end
    end
    condition.blocked,condition.estimated=blocked,not blocked
    local detail=table.concat(lines,"\n")
    return {status=status,short=status,detail=detail,note=detail,training=training,
        body=(a.kind==spec.species and a.id or b.kind==spec.species and b.id or nil),
        condition=condition}
end

-- Compare prospective mates before they are old enough for a native
-- offer. A final result outranks a useful intermediate, then a dead end.
function M.trainingStage(p,slot,a,b,db)
    local r=M.assess(p,slot,a,b,db)
    if r then return r.condition.blocked and 2 or r.condition.improving and 1 or 0 end
    return M.progress(p,slot,a,b) and 1 or 0
end

-- A matching branch can be known before both parents are eligible for
-- native offers. Combine minimum level/plus gates with the training plan.
function M.levels(p,slot,a,b,db,levels)
    if not (levels and a and b and p.buildSeedMode and p.buildSeedMode~="ignore") then return levels end
    local r=M.assess(p,slot,a,b,db)
    if not r or r.condition.blocked then return levels,r and r.condition end
    local x,y=r.training[a.id],r.training[b.id]
    return {math.max(levels[1],x or 0),math.max(levels[2],y or 0),
        estimated={x and x>levels[1],y and y>levels[2]}}
end
return M
