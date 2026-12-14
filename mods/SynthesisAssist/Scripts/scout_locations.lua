-- Locations are suggestions for scouting. They do not establish inventory,
-- story progress, recipe feasibility or permission to consume a monster.
local places=require("scout_places")
local M={}
local codes={en=1,fr=2,it=3,de=4,es=5,ja=6,ko=7,["zh-Hans"]=8,["zh-Hant"]=9}
local hints={
    grass={"Search tall grass","Fouiller les hautes herbes","Cerca nell'erba alta","Hohes Gras durchsuchen","Busca en la hierba alta","草むらを調べる","풀숲 조사","调查草丛","調查草叢"},
    barrel={"Check barrels","Examiner les tonneaux","Controlla le botti","Fässer untersuchen","Examina los barriles","タルを調べる","나무통 조사","调查木桶","調查木桶"},
    bamboo={"Check bamboo shoots","Examiner les pousses de bambou","Esamina i germogli di bambù","Bambussprossen untersuchen","Examina los brotes de bambú","タケノコを調べる","죽순 조사","调查竹笋","調查竹筍"},
    statue={"Check stone statues","Examiner les statues de pierre","Controlla le statue di pietra","Steinstatuen untersuchen","Examina las estatuas de piedra","お地蔵さんを調べる","석상 조사","调查地藏像","調查地藏像"},
    ice={"Check ice blocks","Examiner les blocs de glace","Controlla i blocchi di ghiaccio","Eisblöcke untersuchen","Examina los bloques de hielo","氷塊を調べる","얼음 덩어리 조사","调查冰块","調查冰塊"},
    snowman={"Check snowmen","Examiner les bonshommes de neige","Controlla i pupazzi di neve","Schneemänner untersuchen","Examina los muñecos de nieve","雪だるまを調べる","눈사람 조사","调查雪人","調查雪人"},
    pumpkin={"Check pumpkins","Examiner les citrouilles","Controlla le zucche","Kürbisse untersuchen","Examina las calabazas","かぼちゃを調べる","호박 조사","调查南瓜","調查南瓜"},
    apple={"Check apples","Examiner les pommes","Controlla le mele","Äpfel untersuchen","Examina las manzanas","リンゴを調べる","사과 조사","调查苹果","調查蘋果"},
    strong={"Strong foe · lower its HP first","Ennemi puissant · réduire ses PV","Nemico forte · riduci i PV","Starker Gegner · erst LP senken","Rival fuerte · reduce sus PV","強敵 · HPを減らしてスカウト","강적 · HP를 줄인 뒤 스카우트","强敌，先压低生命值再驯服","強敵，先壓低生命值再馴服"},
    ally={"Check enemy groups in battle","Chercher dans les groupes ennemis","Cerca tra i nemici in battaglia","In Gegnergruppen suchen","Busca en grupos enemigos","戦闘でお供を確認","전투에서 동반 몬스터 확인","进战斗找随从","進戰鬥找隨從"},
    withLead={"Fight %s · check its allies","Combattre %s et vérifier ses alliés","Affronta %s e cerca tra gli alleati","Begleiter von %s im Kampf","Busca entre los aliados de %s","%sの戦闘でお供を確認","%s 전투에서 동반 몬스터 확인","与%s战斗，找随从","與%s戰鬥，找隨從"},
    metal={"Rare · depends on story progress","Rare · selon l'avancement","Raro · dipende dai progressi","Selten · je nach Fortschritt","Raro · según tu progreso","レア · 進行度による","희귀 · 스토리 진행도에 따라 출현","稀有，受剧情进度影响","稀有，受劇情進度影響"},
    story={"Rare · clear Pays de l'Oseille first","Rare · finir Palma d'abord","Raro · completa Litoramo","Selten · erst Zastra abschließen","Raro · completa Marées","レア · マルタ地方クリア後","희귀 · 통나무 지방 클리어 후","稀有，通关原木地区后寻找","稀有，通關原木地區後尋找"},
}

local function nameOf(id,code)
    local names=code=="en" and require("local_names_en")
        or code=="zh-Hans" and require("local_names")
        or require("local_names_world")[code]
    return names and names.species and names.species[id]
end

function M.lookup(catalogId,code)
    if not codes[code] then code="en" end
    local column=codes[code]
    local result={}
    for _,site in ipairs(places.species[catalogId] or {}) do
        local area=places.areas[site[1]]
        local mode,leader=site[3],site[4]
        local how=mode and hints[mode][column]
        if leader then
            local name=nameOf(leader,code)
            if name then how=hints.withLead[column]:format(name) end
        end
        result[#result+1]={region=places.regions[area.region][column],area=area[column],
            period=site[2],how=how}
    end
    return result
end
return M
