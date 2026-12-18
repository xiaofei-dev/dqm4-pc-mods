local tr = require("synth_locale").t
local B = require("batch")
local M = {}
local placements={birth_finished="ranch",birth_finished_party="party",birth_finished_reserve="reserve"}

-- The UI adapter exposes individually checked native selection steps. A
-- preview cannot enter this driver before the player confirms that exact plan.
function M.start(job, raw, room, now, journal, options)
    local ok,err=B.confirm(job,raw,room)
    if not ok then return nil,err or tr("当前配对预览已过期", "The preview for this pair is out of date.") end
    if journal then
        ok,err=journal:begin(job,raw,options)
        if not ok then B.cancel(job,err); return nil,err end
    end
    return {job=job,activity=now,lastStep="",commits=0,checked=0,nextScreen="parents_and_child",stable=0,journal=journal}
end

local function checkpoint(d,index,phase,id,monster)
    if not d.journal then return true end
    return d.journal:event(index,phase,id,monster)
end

local function stop(d,message)
    if d.spendIndex==d.job.index then
        message=message..tr("。本对已开始加点，请以牧场实际点数为准", ". Point allocation has already started for this pair. Check the parents' current points.")
    end
    B.cancel(d.job,message)
    return "stopped",message
end

local function hasSelection(api,row,allocation)
    local info,why=api.previewSkills(row.a,row.b,row.species,allocation)
    if not info then return false,why end
    if (info.slots or 0)<#row.skills then return false,tr("子代继承栏位已变化", "The offspring's inheritance slots changed.") end
    local legal={}
    for _,s in ipairs(info.skills) do legal[s.id]=s.points end
    for i,id in ipairs(row.skills) do
        if legal[id]~=row.skillPoints[i] then return false,tr("技能或继承点数与预览不符", "The talents or inherited points differ from the preview.") end
    end
    return true
end

function M.tick(d, api, root, room, visible, now)
    local job=d.job
    if job.state=="done" then return "done" end
    if job.state=="stopped" then return "stopped",job.reason end
    if now-d.activity>60 then
        return stop(d,d.finalWait and (d.finalWait..tr("超时，本对尚未提交", " timed out before this pair was submitted.")) or tr("合成界面长时间没有变化，已停止后续配对", "The synthesis screen stopped responding. The remaining pairs have been stopped."))
    end
    local row=job.rows[job.index]
    if job.state=="waiting" then
        local index=job.index
        local raw,err=api.snapshot()
        if not raw then return stop(d,err) end
        -- Birth uses a separate controller. The native receipt ties this
        -- operation to the one provisional child approved by confirm().
        local placement
        if api.postBirth then
            local ok,why=B.advance(job,raw,job.room,now,nil,true)
            if not ok then return "stopped",why end
            if job.bornId and d.loggedChild~=job.bornId then
                ok,why=checkpoint(d,index,"submitted",job.bornId)
                if not ok then return stop(d,why) end
                d.loggedChild=job.bornId
            end
            -- The native dialog verifies the exact choice it queued. F8 may
            -- still stop the batch, but cannot change a choice already sent.
            local more=d.sentContinuation
            -- Continuing the native menu does not extend the approved job.
            if more==nil then more=not d.stopAfter and (job.index<#job.rows or d.returnToWorkshop==true) end
            local status,detail=api.postBirth(root,row,job.receipt or job.bornId,more)
            if not status or status=="blocked" then return stop(d,detail or tr("无法核实出生界面", "Could not verify the birth screen.")) end
            if status=="choice_sent" then d.sentContinuation=more end
            placement=placements[status]
            if status~="waiting" and status~="wait" and status~=d.lastStep then d.activity,job.started=now,now end
            d.lastStep=status
            if not placement or not job.bornId then return status,detail end
            raw,err=api.snapshot()
            if not raw then return stop(d,err) end
        end
        local ok,why=B.advance(job,raw,job.room,now,nil,false,placement)
        if not ok then return "stopped",why end
        if job.state~="waiting" then
            d.verifiedRoster=raw
            if d.journal then
                local born
                for _,m in ipairs(raw.monsters) do if m.id==job.lastBornId then born=m; break end end
                if not born then return stop(d,tr("新生个体的入场记录不完整", "The newborn monster's arrival record is incomplete.")) end
                local saved,reason=checkpoint(d,index,"born",born.id,born)
                if not saved then return stop(d,reason) end
            end
            d.loggedChild,d.sentContinuation=nil,nil
            d.lastStep,d.activity="",now
            d.afterBirth=true
            d.nextScreen,d.stable,d.previousScreen="parents_and_child",0,nil
            if d.stopAfter then
                d.stoppedAfterBirth=true
                return stop(d,tr("本对已完成，后续配对已取消", "This pair is complete. The remaining pairs have been cancelled."))
            end
            return job.state=="done" and "done" or "born"
        end
        return "waiting"
    end
    if d.afterBirth then
        if not root or not room or visible~="parents_and_child" then d.stable=0; return "waiting" end
        if api.current then
            local current=api.current(root)
            if not current or not current.ready or current.screen~="parents_and_child" or
                current.parentA or current.parentB or current.child then d.stable=0; return "waiting" end
        end
        if d.returnRoom~=room then d.returnRoom,d.stable=room,0 end
        d.stable=d.stable+1
        if d.stable<2 then return "waiting" end
        -- The game's Continue Synthesis rebuilds its menu in this same world.
        job.room=room
        d.afterBirth,d.returnRoom=nil,nil
    end
    if job.room~=room or not root then return stop(d,tr("已离开这次配种界面", "You left the current synthesis screen.")) end
    if visible=="no_screen" or visible=="overlap" or visible=="unconfirmed" then return "waiting" end
    if visible~=d.nextScreen then
        if visible==d.previousScreen then return "waiting" end
        return stop(d,tr("配种页面与当前步骤不符，已停止后续配对", "The synthesis screen does not match the expected step. The remaining pairs have been stopped."))
    end
    -- Never interrupt verification of an already submitted birth. Check
    -- before spending points on a new pair and before its native commit.
    if d.verifyOptions and (d.checked~=job.index or visible=="final_confirm") then
        local ready,why=d.verifyOptions()
        if not ready then return stop(d,why) end
    end
    if d.checked~=job.index then
        local live,err=api.snapshot()
        local valid,why=B.recheck(job,live)
        if not valid then return stop(d,err or why or tr("牧场名单已变化，请重新搜索", "The paddock roster changed. Search again.")) end
        if row.allocation then
            local current=api.current(root)
            if not current or current.screen~="parents_and_child" or not current.ready or
                current.parentA or current.parentB or current.child then
                return stop(d,tr("亲本选择页尚未清空", "Clear the parent selection first."))
            end
            if not api.allocate or not api.previewSkills then return stop(d,tr("当前版本未提供配种前加点接口", "This version does not support assigning points before synthesis.")) end
            local matches,why=hasSelection(api,row,row.allocation)
            if not matches then return stop(d,why or tr("无法核对本对加点后的继承选项", "Could not verify inheritance options after point allocation.")) end
            local recorded,reason=checkpoint(d,job.index,"allocating")
            if not recorded then return stop(d,reason) end
            d.spendIndex=job.index
            d.allocationIndex,d.allocationStatus=job.index,"unverified"
            local applied,reason,dispatch=api.allocate(root,row)
            if not applied and dispatch=="not_sent" then
                -- Only a local validation failure can prove there was no
                -- native call. A missing reply must stay uncertain.
                d.spendIndex=nil
                d.allocationStatus="not_sent"
                local saved,err=checkpoint(d,job.index,row.resumeSpent and "spent" or "pending")
                if not saved then return stop(d,err) end
            end
            if not applied then return stop(d,reason or tr("游戏未确认加点", "The game did not confirm the point allocation.")) end
            local updated=api.snapshot()
            if not updated or not B.acceptAllocation(job,updated) then return stop(d,tr("实际加点与预览不符", "The actual point allocation differs from the preview.")) end
            d.allocationStatus="verified"
            recorded,reason=checkpoint(d,job.index,"spent")
            if not recorded then return stop(d,reason) end
            matches,why=hasSelection(api,row)
            if not matches then return stop(d,why or tr("加点后未找到预览的继承技能", "The previewed talent was missing after point allocation.")) end
            d.checked,d.activity=job.index,now
            return "points_allocated",(tr("本对已核对 %d 点", "Verified %d points for this pair.")):format(row.cost)
        end
        d.checked=job.index
    end
    local action
    if visible=="parents_and_child" then action=api.parents
    elseif visible=="skills" then action=api.skills
    elseif visible=="final_confirm" then
        if api.finalReady then
            local ready,why=api.finalReady(root)
            if ready==nil then return stop(d,why or tr("无法核对最终确认页", "Could not verify the final confirmation screen.")) end
            if not ready then
                d.finalWait=why or tr("等待最终确认页就绪", "Waiting for final confirmation to become available.")
                return "wait_final",d.finalWait
            end
        end
        local raw,err=api.snapshot()
        if not raw then return stop(d,err) end
        local ok,why,disposition=B.advance(job,raw,room,now,function(entry)
            local recorded,detail=checkpoint(d,job.index,"submitting")
            if not recorded then return false,detail end
            return api.confirm(root,entry)
        end)
        if not ok then return "stopped",why end
        if disposition=="wait" then
            local paid=d.spendIndex==job.index or row.resumeSpent
            local saved,detail=checkpoint(d,job.index,paid and "spent" or "pending")
            if not saved then return stop(d,detail) end
            d.finalWait=why or tr("等待最终确认页就绪", "Waiting for final confirmation to become available.")
            return "wait_final",d.finalWait
        end
        local saved,detail=checkpoint(d,job.index,"submitted",job.receipt)
        if not saved then return stop(d,detail) end
        d.loggedChild=job.receipt
        d.finalWait=nil
        d.commits,d.activity=d.commits+1,now
        return "submitted"
    else return stop(d,tr("请回到普通配种界面重新搜索", "Return to the standard synthesis screen and search again.")) end
    local status,reason=action(root,row)
    if not status or status=="blocked" then return stop(d,reason or tr("原生配种界面拒绝了这一步", "The game's synthesis screen rejected this step.")) end
    if status=="parent_prompt" or status=="child_prompt" then return stop(d,tr("游戏要求额外确认这次配种，已停止后续配对", "The game requested additional confirmation. The remaining pairs have been stopped.")) end
    if status=="child_submitted" then d.previousScreen,d.nextScreen=visible,"skills"
    elseif status=="skills_selected" then d.previousScreen,d.nextScreen=visible,"final_confirm" end
    if status~="wait" and status~=d.lastStep then d.activity=now end
    d.lastStep=status
    return status,reason
end
return M
