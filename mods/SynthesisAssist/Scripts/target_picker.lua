local tr = require("synth_locale").t
local M={}
local perPage=8

function M.new(targets,current)
    local items={{name=tr("清理牧场（不限目标）", "Paddock cleanup (any target)")}}
    local cursor=1
    for _,target in ipairs(targets) do
        items[#items+1]=target
        if current and target.id==current.target then cursor=#items end
    end
    return {items=items,cursor=cursor,copies=current and current.copies or 1}
end

function M.move(s,delta)
    s.cursor=1+(s.cursor-1+delta)%#s.items
end

function M.nextPage(s)
    local pages=(#s.items+perPage-1)//perPage
    s.cursor=1+(((s.cursor-1)//perPage+1)%pages)*perPage
end

function M.quantity(s,delta)
    s.copies=math.max(1,math.min(99,s.copies+delta))
end

function M.choice(s)
    local target=s.items[s.cursor].id
    if target then return {target=target,copies=s.copies} end
end

function M.text(s)
    local page=(s.cursor-1)//perPage
    local lines={(tr("合成目标　　第 %d / %d 页", "Synthesis targets   Page %d / %d")):format(page+1,(#s.items+perPage-1)//perPage)}
    for i=page*perPage+1,math.min((page+1)*perPage,#s.items) do
        local item=s.items[i]
        lines[#lines+1]=(s.cursor==i and "> " or "　 ")..item.name..
            (item.id and i==s.cursor and (tr("　目标持有 %d 份", "   Target: %d copies")):format(s.copies) or "")
    end
    lines[#lines+1]=tr("PgUp / PgDn 选目标　 F7 翻页　 Insert 加一份　 End 减一份", "PgUp / PgDn  Select target   F7  Next page   Insert / End  Increase / decrease copies")
    lines[#lines+1]=tr("F6 按此目标搜索　 F8 返回", "F6  Search for this target   F8  Back")
    return table.concat(lines,"\n")
end

return M
