-- Birth size is a species trait. A parent's current size and the desired
-- training size can both be different from it.
-- https://gamewith.jp/monsters4/563439 (initial L forms, catalog icon IDs)
-- https://game8.jp/dqm4/839267 (a size change resets on synthesis)
local large={
    18,28,31,34,36,44,49,59,62,64,69,96,99,130,131,133,145,168,173,187,
    216,217,218,228,283,290,294,298,302,310,314,327,328,332,338,345,350,353,
    359,366,369,374,377,380,384,385,390,395,396,398,407,413,425,432,433,434,
    450,457,458,460,461,463,464,465,466,469,471,473,481,483,486,487,493,494,
    495,504,505,507,509,512,514,515,517,518,519,520,523,525,529,532,533,534,
    536,547,548,551,552,553,555,567,568,569,572,573,574,575,576,580,585,586,589,604,
}
local catalog=require("species_recipes").species
local aliases=require("monster_traits_data").aliases
local sizes={}
for _,s in pairs(catalog) do sizes[s[1]]="S" end
for _,id in ipairs(large) do sizes[catalog[id][1]]="L" end
local M={}
function M.size(key) return sizes[aliases[key] or key] end

-- As in roster.lua, in native enum order. A child can roll a personality
-- that neither parent has (https://gamewith.jp/monsters4/563454).
M.natures={"普通","頑張り屋","情熱家","勇敢","負けず嫌い","積極的","冷静",
    "命知らず","猪突猛進","楽天家","人情家","気まぐれ","高飛車"}
return M
