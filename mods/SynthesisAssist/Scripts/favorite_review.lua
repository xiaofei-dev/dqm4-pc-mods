-- Only the extra favourite-parent prompt is covered by this batch consent.
local locale=require("synth_locale")
local M={}
local copy={
    ["zh-Hans"]={"将消耗 %d 只喜欢的怪物。确认本批后，助手会自动通过下列亲本的喜爱提示。","关闭后，确认批次即同意消耗其中列出的喜爱亲本。"},
    ["zh-Hant"]={"將消耗 %d 隻喜歡的怪物。確認本批後，助手會自動通過下列親本的喜愛提示。","關閉後，確認批次即同意消耗其中列出的喜愛親本。"},
    en={"Favourites consumed: %d. Starting this batch accepts the favourite prompt for the listed parents.","With protection off, confirming a batch authorizes using its listed favourites."},
    ja={"お気に入りを %d 体消費します。開始すると以下の親のお気に入り確認に自動で同意します。","オフの場合、実行時に一覧のお気に入りの消費を許可します。"},
    ko={"즐겨찾기 몬스터 %d마리를 소모합니다. 시작하면 아래 부모의 즐겨찾기 확인에 자동으로 동의합니다.","끄면 일괄 합성 확인 시 목록에 있는 즐겨찾기 몬스터의 소모에 동의합니다."},
    de={"Verbrauchte Favoriten: %d. Beim Start wird die Favoritenabfrage für die aufgeführten Eltern bestätigt.","Ohne Schutz gibst du beim Bestätigen die aufgeführten Favoriten zum Verbrauch frei."},
    fr={"Favoris consommés : %d. Le démarrage valide la demande de confirmation pour ces parents favoris.","Sans protection, la confirmation du lot autorise la consommation des favoris indiqués."},
    it={"Preferiti consumati: %d. All’avvio verrà accettata la conferma per questi genitori preferiti.","Se disattivi la protezione, confermando il lotto autorizzi il consumo dei preferiti elencati."},
    es={"Favoritos consumidos: %d. Al iniciar, se aceptará el aviso de favoritos para estos progenitores.","Sin protección, confirmar el lote autoriza el consumo de los favoritos indicados."},
}
local function words() return copy[locale.current()] or copy.en end

function M.help()
    return locale.t("开启后，标记为喜欢的怪物会从候选亲本中排除。","Exclude monsters marked as favourites from the parent pool.").." "..words()[2]
end

function M.warning(search,rows,name)
    local list={}
    for i,r in ipairs(rows) do
        for _,side in ipairs({"a","b"}) do
            local m=search.byId[r[side]]
            if m.favorite==true then
                list[#list+1]=("#%d%s %s"):format(i,side:upper(),name(m,search.db))
            end
        end
    end
    if #list>0 then return words()[1]:format(#list).."\n"..table.concat(list,"  ·  ") end
end
return M
