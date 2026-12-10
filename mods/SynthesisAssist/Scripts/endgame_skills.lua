-- Each pool has its own trained monsters. Variants share slots, so take
-- each talent's peak within a pool and sum across independent pools.
local M={}
local coverage,copies={},{}
local function pool(mode,...)
    local peak={}
    for _,lineup in ipairs({...}) do
        local counts={}
        for _,member in ipairs(lineup) do
            for _,id in ipairs(member) do counts[id]=(counts[id] or 0)+1 end
        end
        for id,n in pairs(counts) do peak[id]=math.max(peak[id] or 0,n) end
    end
    for id,n in pairs(peak) do
        local needs=coverage[id] or {}
        needs[mode]=(needs[mode] or 0)+n
        coverage[id]=needs
        copies[id]=(copies[id] or 0)+n
    end
end
-- Postgame damage, healing and defensive specialists. The physical trio
-- can share its first attacker with the large-monster setup.
local physical={"戦鬼","攻撃力アップ4","攻撃力アップ3"}
pool("pve",{
    {"グランスペルSP","覚醒術士","かしこさアップ4"},
    physical,physical,physical,physical, -- Three physical attackers and Chiron
    {"聖鳥エルロ","超回復SP","かしこさアップ4"},
    {"守護神","HPアップ4","HPアップ3"},
    {"超回復SP","てんのめぐみ","ジェネラル"},
    {"超回復SP","ミラクルガードSP","ウルトラガードSP"},
    {"真邪黒鳥テペル","すばやさアップ4","すばやさアップ3"},
    {"凶座長グルゴーマ","攻撃力アップ4","攻撃力アップ3"},
})
-- Scouting and metal hunting use separately trained monsters.
local scout={"インテリ","かしこさアップ4","かしこさアップ3"}
pool("pve",{scout,scout,scout,scout})
pool("pve",{
    {"クラッシャー","電撃ガード","MP吸収ガード"},
    {"ストーム","すばやさアップ4","すばやさアップ3"},
})
-- Ranked variants: physical, fast four, double cover, counter, endurance.
local fast={"凶座長グルゴーマ","聖鳥テペル","すばやさアップ4"}
pool("pvp",{
    {"剣闘士","攻撃力アップ4","すばやさアップ4"},
    {"ジャスティス","デスタムーア","爆風ガードSP"},
    {"デスタムーア","超回復SP","すばやさアップ4"},
},{
    fast,fast,fast,{"じこぎせい","ウルトラガードSP","爆風ガードSP"},
},{
    {"戦鬼","攻撃力アップ4","すばやさアップ4"},
    {"守護神","ウルトラガードSP","爆風ガードSP"},
    {"てっぺき","神獣カシャル","爆風ガードSP"},
},{
    physical,{"天舞","凶座長グルゴーマ","すばやさアップ4"},
    {"守護神","凶座長グルゴーマ","HPアップ4"},
},{
    {"聖鳥テペル","守備力アップ4","守護神"},
    {"聖鳥テペル","守備力アップ3","守備力アップ4"},
    {"デスタムーア","すばやさアップ4","守護神"},
})
pool("pvp",{{"ゾーマ","かしこさアップ4","ウルトラガードSP"}})
-- Daily Madante and longer battles. Changing a support talent does
-- not require training another full set of four MP boosters.
local function mana(id) return {id,"MPアップ4","MPアップ3"} end
pool("coop",{
    mana("覚醒術士"),mana("エスパー"),mana("インテリ"),mana("インテリ"),
},{
    mana("覚醒術士"),mana("エスパー"),mana("ソーサラー"),mana("ソーサラー"),
},{
    {"覚醒術士","封じガード","MPアップ4"},mana("エスパー"),mana("わたぼう"),mana("わたぼう"),
})
-- Two boss specialists share a support. The arena guide specifies
-- only the healing slot for its healer, so leave the other slots open.
pool("coop",{
    {"キラーマジンガ","攻撃力アップ4","攻撃力アップ3"},
    {"水の心","攻撃力アップ4","攻撃力アップ3"},
    {"聖鳥エルロ","わたぼう","HPアップ4"},
})
pool("coop",{
    {"地の心","攻撃力アップ4","攻撃力アップ3"},
    {"超回復SP"},
    {"けんごうSP","攻撃力アップ4","攻撃力アップ3"},
})
-- Reserve a second training set without inflating the number of team slots
-- shown in the UI. Even a single specialist should have four copies.
for id,n in pairs(copies) do copies[id]=math.max(4,2*n) end
-- Independent floors for interim builds and alternatives.
local options={
    ["禁術"]=4, ["マッドキラー"]=4, ["デストロイ"]=4, ["スラフォース"]=4,
    ["全体回復"]=4, ["サムライ"]=4, ["ケイローン"]=4, ["ドルマゲス"]=4,
    ["大魔王ウルノーガ"]=4, ["おじゃま虫"]=2,
}
for id,n in pairs(options) do copies[id]=math.max(n,copies[id] or 0) end
-- Rare guards, the four egg talents, their four intermediate fusions and
-- the four final fusions. Some guards also have non-egg acquisition paths.
local coopRare={}
for _,id in ipairs({
    "スーパーガードSP","ウルトラガードSP","ミラクルガードSP",
    "かけだし術士","ダークファイター","竜の片鱗","風の舞",
    "混沌術士","黒騎士","のぼり竜","光の踊り子",
    "覚醒術士","剣聖","覇竜","天舞",
}) do
    coopRare[id]=true
    copies[id]=math.max(4,copies[id] or 0)
end
local narrow={["Ｈ"]="H",["Ｐ"]="P",["Ｍ"]="M",["Ｓ"]="S",["１"]="1",["２"]="2",["３"]="3",["４"]="4"}
local function key(value)
    return type(value)=="string" and (value:gsub(utf8.charpattern,function(ch) return narrow[ch] or ch end)) or ""
end
-- Catalog IDs are used for identification only. All quotas, upgrades and
-- submissions keep the native IDs from the living roster.
local names=require("local_names")
local skills=names.skills
local catalog=require("catalog")
local function identity(id,name,catalogId)
    local canonical=key(catalogId or id)
    if catalogId or skills[canonical] then return canonical end
    if type(name)=="string" and catalog.namedId then
        local resolved=catalog.namedId("skills",name)
        if resolved then return key(resolved) end
    end
    return canonical
end
function M.recommended(id,name,catalogId)
    return copies[identity(id,name,catalogId)]
end

-- Use actual innate owners, not translated names or the player's current
-- stock. Multiple encounter rows must not hide a unique playable owner.
local internal=require("species_route_graph").internal
local basic={}
for _,stat in ipairs({"HP","MP","攻撃力","守備力","すばやさ","かしこさ"}) do
    for tier=1,2 do basic[stat.."アップ"..tier]=true end
end
function M.minimums(db,index)
    local owners,minimums,details={},{},{}
    for kind,species in pairs(db.species or {}) do
        local id=species.innate
        if db.skills[id] and not internal(kind) then
            local owner=species.catalogId or kind
            if owners[id]==nil then owners[id]=owner
            elseif owners[id]~=owner then owners[id]=false end
        end
    end
    for id,tree in pairs(db.skills) do
        local k=identity(id,tree.name,tree.catalogId)
        if not basic[k] then
            local evolved=(index.evolved and index.evolved[id]) or (index.terminal and index.terminal[id])
            -- A shared innate talent can still be the player's last copy.
            -- Keep this floor separate from recommended(): it must not turn
            -- ordinary talents or ingredients into endgame scoring targets.
            local playable=skills[k] or owners[id]~=nil or (index.upgradeable and index.upgradeable[id])
            local n=copies[k] or ((owners[id] or evolved) and 2) or (playable and 1)
            if n then
                minimums[id]=n
                details[id]={team=coverage[k],coopRare=coopRare[k],unique=not not owners[id],
                    evolved=not not evolved,fallback=n==1}
            end
        end
    end
    return minimums,details
end
return M
