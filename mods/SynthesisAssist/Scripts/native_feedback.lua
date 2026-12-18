-- Keep native receipts and status codes intact. Translate only their display details.
local tr=require("synth_locale").t
local M={}
local messages={
    build=function() return tr("这个游戏版本不支持此操作。请核对游戏和 Mod 版本。","This action is unavailable in this game build. Check your game and mod versions.") end,
    load=function() return tr("无法加载合成助手组件。请检查安装文件。","A Synthesis Assist component could not load. Check the mod installation.") end,
    roster=function() return tr("无法读取当前队伍和牧场。请回到普通配种界面重试。","Could not read the party and paddock. Reopen standard synthesis and try again.") end,
    room=function() return tr("当前配种页面已变化。请回到普通配种的选亲页。","The synthesis screen changed. Return to parent selection in standard synthesis.") end,
    empty=function() return tr("请先清除普通配种页已选的亲本，再重新搜索。","Clear the parents selected on the standard synthesis screen, then search again.") end,
    eligible=function() return tr("亲本已不符合筛选条件。请重新搜索。","A parent no longer meets the filters. Search again.") end,
    team=function() return tr("检测到队伍中的怪物。请核对队伍和保护设置。","A monster is in the party. Check your party and protection settings.") end,
    enhance=function() return tr("亲本超过允许的强化上限。请检查亲本设置。","A parent exceeds the enhancement limit. Check Parent settings.") end,
    trees=function() return tr("亲本的技能树数量与筛选条件不符。请重新搜索。","A parent's talent count no longer matches the filter. Search again.") end,
    preview=function() return tr("无法核对子代候选。请回到选亲页重新搜索。","Could not verify the possible offspring. Return to parent selection and search again.") end,
    identity=function() return tr("游戏里选中的怪物与预览不符。请重新搜索。","The monster selected in the game differs from the preview. Search again.") end,
    inherit=function() return tr("无法核对要继承的技能和点数。请重新检查配对。","Could not verify the inherited talents and points. Review the pairing again.") end,
    points=function() return tr("亲本的技能或可用点数已变化。请重新搜索。","A parent's talents or available points changed. Search again.") end,
    restored=function() return tr("加点失败，已恢复原有点数。","Point allocation failed. The original points were restored.") end,
    partial=function() return tr("加点被中断。继续前请检查两个亲本的剩余点数和已加点数。","Point allocation was interrupted. Check both parents' spent and remaining points before continuing.") end,
    warning=function() return tr("游戏要求确认特殊子代。请在游戏提示中查看详情。","The game requires confirmation for this special offspring. Review the in-game prompt.") end,
    birth=function() return tr("无法核对新生怪物。请查看牧场和「上次批次」，再决定是否继续。","Could not verify the newborn. Check the paddock and batch history before continuing.") end,
    birth_party=function() return tr("新生怪物进入了队伍。请核对队伍和牧场后再继续。","The newborn joined the party. Check the party and paddock before continuing.") end,
    uncertain=function() return tr("无法确认这次配种是否已完成。请先查看牧场和「上次批次」。","The synthesis result is uncertain. Check the paddock and batch history before trying again.") end,
    busy=function() return tr("请等当前游戏动画或对话框结束。","Wait for the current animation or dialog to finish.") end,
    native=function() return tr("无法核对游戏当前状态。请查看「上次批次」，详细原因已写入日志。","Could not verify the game state. Check batch history. Details are in the log.") end,
}

local reason={
    ["unsupported game build"]="build", ["unsupported skill picker build"]="build",
    ["unsupported native birth implementation"]="build", ["unsupported local mating callback"]="build",
    ["no active save"]="roster", ["no active local roster"]="roster",
    ["open the ordinary synthesis menu with no parents selected before allocating points"]="empty",
    ["a planned parent exceeds the approved enhancement limit"]="enhance",
    ["displayed parent exceeds the approved enhancement limit"]="enhance",
    ["roster parent exceeds the approved enhancement limit"]="enhance",
    ["parent is on a team"]="team", ["newborn or approved parent is on a team"]="team",
    ["unexpected team change during birth"]="birth", ["could not read team slots during birth"]="birth",
    ["parent count differs from the two-talent filter"]="trees",
    ["parent talent count differs from the approved filter"]="trees",
    ["parent no longer eligible"]="eligible", ["parent no longer meets the native breeding level"]="eligible",
    ["native preview needs two available level 10+ parents"]="eligible",
    ["selected parent IDs differ"]="identity", ["selected child species differs"]="identity",
    ["the displayed parent identity changed"]="identity",
    ["the native menu has different parents selected"]="identity",
    ["press Decide in the game to review its special offspring warning"]="warning",
    ["parent eligibility, skill tree, cap or balance changed"]="points",
    ["parent points changed before allocation"]="points",
    ["allocation failed; original points restored"]="restored",
    ["allocation interrupted; inspect both parents before continuing"]="partial",
    ["final inherited skill points differ"]="inherit", ["final skill count differs"]="inherit",
    ["game skill or inherited points differ; stop"]="inherit",
    ["inherited points changed since preview"]="inherit",
    ["newborn joined a party instead of staying in the ranch"]="birth_party",
    ["submission result unknown; stop batch"]="uncertain",
    ["final screen transition was interrupted; stop"]="uncertain",
    ["native transition unconfirmed; stop batch"]="uncertain",
    ["normal synthesis menu is not active"]="room", ["no active synthesis room"]="room",
    ["visible mating room no longer registered"]="room",
}
local lastDetail,pending
function M.flush()
    if not pending then return end
    local msg=pending
    pending=nil
    print(msg)
end
function M.report(detail,fallback)
    if detail and detail~=lastDetail then
        pending="[SynthesisAssist] Native "..tostring(fallback)..": "..tostring(detail).."\n"
        local _,main=coroutine.running()
        if main then M.flush() end
        lastDetail=detail
    end
    return (messages[reason[detail] or fallback] or messages.native)()
end
return M
