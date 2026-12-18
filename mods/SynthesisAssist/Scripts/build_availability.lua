-- Registration and physical copies answer different questions. Neither is
-- a prerequisite for a native synthesis offer. Count even protected bodies
-- here, leaving eligibility and per-slot assignments to the planner.
local tr=require("synth_locale").t
local M={}

function M.snapshot(raw)
    local stock={}
    for _,m in ipairs(raw.monsters or {}) do
        if m.kind then stock[m.kind]=(stock[m.kind] or 0)+1 end
    end
    return {stock=stock,registered=raw.registered}
end

function M.missing(view,db,id)
    if not view or view.stock[id] or not db.species[id] then return end
    local gift=require("scout_path").gift({db=db},id)
    if not view.registered and not gift then return end
    local known=view.registered and view.registered[id]
    local status=known and tr("未持有","Missing") or tr("未获得","Uncollected")
    local detail
    if gift then
        local title,action=require("scout_path").giftHint(db,id)
        detail=title.." · "..action
    elseif known then
        detail=tr("图鉴已解锁，牧场里没有这只怪物。","The entry is unlocked, but there are no copies in the paddock.")
    else
        detail=tr("可直接保存方案。预览制作会查找合成路线，无需另设图鉴目标。",
            "Save the build and preview it to check synthesis routes. No separate Monsterpedia goal is needed.")
    end
    return {status=status,detail=detail,gift=gift}
end

return M
