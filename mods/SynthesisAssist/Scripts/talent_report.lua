-- Display only. Never feed reference data back into the SP planner.
local tr=require("synth_locale").t
local M={}
function M.get(db,id,name)
    local info=require("talent_details").get(db,id)
    local title=(info and info.name) or name or id
    local report={screen="eligibility",title=title,sections={}}
    if info then
        for _,node in ipairs(info.rows) do
            report.sections[#report.sections+1]={label=("%d SP   %s"):format(node.sp,node.name),
                text=node.description,role=node.kind=="stat" and "ok" or "gold"}
        end
    else
        report.sections[1]={label=title,text=tr("暂无该技能的学习明细。","No unlock details for this talent.")}
    end
    return report
end
return M
