-- DLC choices survive schema refreshes and pauses. Availability is reported
-- by the native adapter, independently of the user's saved preferences.
local M={}
local bits={bonus=1,vip=2,ring=4}
local function cooldownMinutes(value)
    local m=tonumber(value)
    return (m==10 or m==5 or m==1) and m or 0
end

function M.new(saved,locale,log)
    local t=locale.t
    local dlc={}
    local dlcMask,requested,lastBonus=-1,0,nil
    local rewardFactor,ringMinutes,vipMinutes=3,0,0
    -- Old switches are invalid list values. Migrate each enabled switch on
    -- first registration only. Reset then uses the original game settings.
    local migrated={}
    for id,value in pairs({bonus="10",ring="5",vip="5"}) do
        if saved:find("\n        "..id.." = true,",1,true) then migrated[id]=value end
    end

    function dlc.option(id)
        local bit=bits[id]
        local opt={tab="DLC",id=id,kind="list",label=t(id),help=t(id.."Help")}
        if bit==bits.bonus then
            opt.default=migrated[id] or "3"
            opt.values={"3","5","10","20"}
            opt.names={["3"]=t("baseReward"),["5"]="×5",["10"]="×10",["20"]="×20"}
        else
            opt.default=migrated[id] or "original"
            opt.values={"original","10","5","1"}
            opt.names={original=t("originalWait")}
            for _,n in ipairs({10,5,1}) do opt.names[tostring(n)]=t("minutes",n) end
        end
        if dlcMask<0 or (dlcMask & bit)==0 then
            -- Mod Hub's disabledBy compares a setting with a literal. This
            -- menu is rebuilt on every language or availability change.
            -- Keep the actual option so returning owners retain their preference.
            opt.disabledBy,opt.disabledIf="language",locale.token()
            opt.disabledText=t(dlcMask<0 and "dlcPending" or "dlcNeeded")
            opt.help=opt.disabledText.." · "..opt.help
        end
        return opt
    end

    function dlc.apply(values)
        local resetDefaults=next(migrated)~=nil
        if resetDefaults then migrated={} end
        local choice=tonumber(values.bonus)
        local factor=(choice==5 or choice==10 or choice==20) and choice or 3
        if factor~=rewardFactor then lastBonus=nil end
        rewardFactor=factor
        ringMinutes,vipMinutes=cooldownMinutes(values.ring),cooldownMinutes(values.vip)
        requested=(rewardFactor~=3 and bits.bonus or 0) | (vipMinutes>0 and bits.vip or 0) |
            (ringMinutes>0 and bits.ring or 0)
        return resetDefaults
    end

    -- The reward override is reversible. Leave already shortened timers alone.
    function dlc.park(api)
        api.dlc(0,3,0,0)
        lastBonus=nil
    end

    function dlc.poll(api,preferencesLoaded)
        local wanted=preferencesLoaded and requested or 0
        local mask,result,distance,changed=api.dlc(wanted,rewardFactor,ringMinutes,vipMinutes)
        local availabilityChanged=mask~=dlcMask
        if availabilityChanged then
            dlcMask=mask
            log("DLC availability mask: "..mask)
        end
        if changed~=0 then log("Shortened active timers: "..changed) end
        if result~=lastBonus then
            log(("Expedition: status=%s, top distance=%s, selected=x%d"):format(result,distance,rewardFactor))
            lastBonus=result
        end
        return availabilityChanged
    end

    return dlc
end

return M
