using System;
using System.Collections.Generic;

namespace DqmLauncher
{
    // Match Party Swap's General > Language order. This also works without UE4SS.
    internal static class Ui
    {
        internal static readonly string[] Languages = { "en", "fr", "it", "de", "es", "zh-Hans", "zh-Hant", "ja", "ko" };
        static int index;
        internal static string Language { get { return Languages[index]; } }
        internal static void Set(string code) { index = Math.Max(0, Array.IndexOf(Languages, code)); }
        internal static string T(string key) { return Messages[key][index]; }
        internal static readonly Dictionary<string,string[]> Messages = new Dictionary<string,string[]> {
            { "launcher", new [] {
                "Launcher",
                "Lanceur",
                "Avvio",
                "Launcher",
                "Lanzador",
                "启动器",
                "啟動器",
                "ランチャー",
                "런처"
            } },
            { "choose", new [] {
                "Choose a launch mode",
                "Choisir un mode de lancement",
                "Scegli la modalità di avvio",
                "Startmodus wählen",
                "Elige un modo de inicio",
                "选择启动模式",
                "選擇啟動模式",
                "起動モードを選択",
                "시작 모드 선택"
            } },
            { "mods", new [] {
                "MOD mode",
                "Mode MOD",
                "Modalità MOD",
                "Mod-Modus",
                "Modo MOD",
                "MOD 模式",
                "MOD 模式",
                "MOD モード",
                "MOD 모드"
            } },
            { "online", new [] {
                "Online mode",
                "Mode en ligne",
                "Modalità online",
                "Online-Modus",
                "Modo en línea",
                "联网模式",
                "連線模式",
                "オンラインモード",
                "온라인 모드"
            } },
            { "load", new [] {
                "Use current mod settings",
                "Charger les mods configurés",
                "Usa i mod configurati",
                "Aktuelle Mods laden",
                "Carga los mods configurados",
                "按当前配置加载 MOD",
                "依目前設定載入 MOD",
                "現在の設定で MOD を読み込む",
                "현재 설정으로 MOD 로드"
            } },
            { "disable", new [] {
                "Disable UE4SS and its mods",
                "Désactiver UE4SS et ses mods",
                "Disattiva UE4SS e i suoi mod",
                "UE4SS und seine Mods aus",
                "Desactiva UE4SS y sus mods",
                "本次禁用 UE4SS 及其 MOD",
                "本次停用 UE4SS 及其 MOD",
                "UE4SS と関連 MOD を無効化",
                "UE4SS 및 관련 MOD 끄기"
            } },
            { "close", new [] {
                "Cancel launch",
                "Annuler le lancement",
                "Annulla avvio",
                "Start abbrechen",
                "Cancelar inicio",
                "取消启动",
                "取消啟動",
                "起動をキャンセル",
                "시작 취소"
            } },
            { "move", new [] {
                "Switch",
                "Changer",
                "Cambia",
                "Wechseln",
                "Cambiar",
                "切换",
                "切換",
                "切替",
                "전환"
            } },
            { "start", new [] {
                "Start",
                "Lancer",
                "Avvia",
                "Starten",
                "Iniciar",
                "启动",
                "啟動",
                "起動",
                "시작"
            } },
            { "cancel", new [] {
                "Cancel",
                "Annuler",
                "Annulla",
                "Abbruch",
                "Cancelar",
                "取消",
                "取消",
                "中止",
                "취소"
            } },
            { "info", new [] {
                "Info",
                "Infos",
                "Info",
                "Info",
                "Info",
                "说明",
                "說明",
                "説明",
                "안내"
            } },
            { "once", new [] {
                "This run only",
                "Cette fois",
                "Solo ora",
                "Einmalig",
                "Solo esta vez",
                "仅本次生效",
                "僅本次生效",
                "今回のみ",
                "이번만 적용"
            } },
            { "back", new [] {
                "Back",
                "Retour",
                "Indietro",
                "Zurück",
                "Volver",
                "返回",
                "返回",
                "戻る",
                "뒤로"
            } },
            { "hide", new [] {
                "Click ⓘ again or press F1 / Y to close",
                "Fermer avec ⓘ ou F1 / Y",
                "Chiudi con ⓘ o F1 / Y",
                "Mit ⓘ oder F1 / Y schließen",
                "Pulsa ⓘ o F1 / Y para cerrar",
                "再次点击信息图标或按 F1 / Y 收起",
                "再按資訊圖示或 F1 / Y 收起",
                "情報アイコンか F1 / Y で閉じる",
                "정보 버튼 또는 F1 / Y로 닫기"
            } },
            { "pin", new [] {
                "Click ⓘ to keep this open",
                "Cliquer sur ⓘ pour épingler",
                "Fai clic su ⓘ per fissare",
                "Mit ⓘ geöffnet lassen",
                "Pulsa ⓘ para fijar",
                "点击信息图标可固定说明",
                "按資訊圖示可固定說明",
                "情報アイコンで説明を固定",
                "정보 버튼으로 안내 고정"
            } },
            { "title", new [] {
                "Online mode disclaimer",
                "Avertissement sur le mode en ligne",
                "Avvertenze per la modalità online",
                "Hinweise zum Online-Modus",
                "Aviso sobre el modo en línea",
                "联网模式免责声明",
                "連線模式免責聲明",
                "オンラインモードの免責事項",
                "온라인 모드 면책 안내"
            } },
            { "scope", new [] {
                "Only UE4SS and its mods are disabled this time. Other tools stay active.",
                "Seuls UE4SS et ses mods sont désactivés pour cette session.",
                "Solo UE4SS e i suoi mod vengono disattivati per questa sessione.",
                "Nur UE4SS und seine Mods werden für diese Sitzung deaktiviert.",
                "Solo se desactivan UE4SS y sus mods durante esta sesión.",
                "本次仅禁用 UE4SS 及其 MOD，其他独立工具不受影响。",
                "本次僅停用 UE4SS 及其 MOD，其他獨立工具不受影響。",
                "今回は UE4SS とその MOD のみ無効です。他のツールには影響しません。",
                "이번에만 UE4SS와 관련 MOD를 끕니다. 다른 도구에는 영향이 없습니다."
            } },
            { "data", new [] {
                "The launcher cannot check or restore saves or undo game data edits.",
                "Le lanceur ne vérifie ni ne restaure les sauvegardes ou données.",
                "Il programma non controlla né ripristina salvataggi o dati modificati.",
                "Spielstände und Spieldaten werden weder geprüft noch zurückgesetzt.",
                "El lanzador no comprueba ni restaura partidas ni datos modificados.",
                "启动器不会检查或还原存档，也无法撤销对游戏数据的修改。",
                "啟動器不會檢查或還原存檔，也無法撤銷遊戲資料的變更。",
                "セーブデータの確認や復元、ゲームデータの変更の取り消しはできません。",
                "저장 데이터를 검사하거나 복원하지 않으며 게임 데이터 변경을 되돌릴 수 없습니다."
            } },
            { "cheats", new [] {
                "Past cheating or prohibited edits can still lead to penalties.",
                "Tricheries et modifications interdites peuvent encore être sanctionnées.",
                "Trucchi e modifiche vietate passate possono ancora comportare sanzioni.",
                "Frühere Cheats oder unerlaubte Änderungen können bestraft werden.",
                "Las trampas y los cambios prohibidos anteriores pueden conllevar sanciones.",
                "即使已停用 MOD，先前作弊或违规修改数据仍可能受罚。",
                "即使已停用 MOD，先前作弊或違規修改資料仍可能受罰。",
                "過去の不正行為や規約違反の改変は処罰の対象になる場合があります。",
                "이전의 부정행위나 금지된 데이터 변경으로 여전히 제재를 받을 수 있습니다."
            } },
            { "rules", new [] {
                "Follow game and platform rules. Account safety is not guaranteed.",
                "Respectez les règles du jeu et de la plateforme. Aucune garantie pour le compte.",
                "Rispetta le regole del gioco e della piattaforma. Nessuna garanzia per l’account.",
                "Beachte Spiel- und Plattformregeln. Kein Schutz vor Kontosperren.",
                "Respeta las normas del juego y la plataforma. Tu cuenta sigue en riesgo.",
                "请遵守游戏和平台的联机规则。作者不保证联机合规或账号安全。",
                "請遵守遊戲和平台的連線規範。作者不保證連線合規或帳號安全。",
                "ゲームとプラットフォームの規約をお守りください。アカウントの安全は保証されません。",
                "게임과 플랫폼의 규칙을 지켜 주세요. 계정 안전을 보장하지 않습니다."
            } },
            { "risk", new [] {
                "Use this feature at your own risk.",
                "Vous assumez les risques liés à cette fonction.",
                "Usa questa funzione a tuo rischio.",
                "Nutzung auf eigene Gefahr.",
                "Usa esta función bajo tu responsabilidad.",
                "使用本功能的风险及后果由玩家自行承担。",
                "本功能的使用風險與後果由玩家自行承擔。",
                "ご自身の責任でご利用ください。",
                "이 기능의 사용에 따른 위험과 결과는 사용자에게 있습니다."
            } },
            { "command", new [] {
                "Missing launch command. Keep %command% in Steam launch options.",
                "Commande absente. Conservez %command% dans les options de lancement Steam.",
                "Comando mancante. Mantieni %command% nelle opzioni di avvio di Steam.",
                "Startbefehl fehlt. %command% muss in den Steam-Startoptionen stehen.",
                "Falta el comando. Conserva %command% en las opciones de lanzamiento de Steam.",
                "未收到启动命令，请检查 Steam 启动选项是否保留了 %command%。",
                "未收到啟動命令，請檢查 Steam 啟動選項是否保留了 %command%。",
                "起動コマンドがありません。Steam の起動オプションに %command% を残してください。",
                "실행 명령이 없습니다. Steam 시작 옵션에 %command%를 남겨 주세요."
            } },
            { "missing", new [] {
                "Game executable missing. Restart from Steam.",
                "Jeu introuvable. Relancez-le depuis Steam.",
                "Eseguibile non trovato. Riavvia da Steam.",
                "Spiel nicht gefunden. Über Steam neu starten.",
                "No se encuentra el juego. Vuelve a iniciarlo desde Steam.",
                "找不到游戏主程序。请从 Steam 重新启动。",
                "找不到遊戲主程式。請從 Steam 重新啟動。",
                "ゲームが見つかりません。Steam から再起動してください。",
                "실행 파일을 찾을 수 없습니다. Steam에서 다시 시작하세요."
            } },
            { "modules", new [] {
                "Could not list game modules.",
                "Liste des modules indisponible.",
                "Elenco dei moduli non disponibile.",
                "Modulliste nicht verfügbar.",
                "No se pudieron listar los módulos.",
                "无法读取游戏模块列表。",
                "無法讀取遊戲模組清單。",
                "ゲームモジュールの一覧を取得できません。",
                "게임 모듈 목록을 읽을 수 없습니다."
            } },
            { "unknown", new [] {
                "Unable to verify UE4SS status. Check the game before going online.",
                "État d’UE4SS inconnu. Vérifiez le jeu avant de vous connecter.",
                "Stato di UE4SS sconosciuto. Controlla il gioco prima di collegarti.",
                "UE4SS-Status unbekannt. Prüfe das Spiel vor dem Online-Spielen.",
                "Estado de UE4SS desconocido. Comprueba el juego antes de conectarte.",
                "无法确认 UE4SS 的加载状态，请先检查游戏再使用联网功能。",
                "無法確認 UE4SS 的載入狀態，請先檢查遊戲再使用連線功能。",
                "UE4SS の状態を確認できません。オンライン接続の前にゲームを確認してください。",
                "UE4SS 상태를 확인할 수 없습니다. 온라인 접속 전에 게임을 확인하세요."
            } },
            { "detected", new [] {
                "UE4SS is still loaded in Online mode. Exit and check Steam launch options.",
                "UE4SS reste actif en ligne. Quittez et vérifiez les options de lancement Steam.",
                "UE4SS è ancora attivo online. Esci e controlla le opzioni di avvio di Steam.",
                "UE4SS ist im Online-Modus aktiv. Beende das Spiel und prüfe die Steam-Startoptionen.",
                "UE4SS sigue activo en línea. Sal y revisa las opciones de lanzamiento de Steam.",
                "联网模式下仍检测到 UE4SS。请先退出游戏，检查 Steam 启动选项后再试。",
                "連線模式仍偵測到 UE4SS。請先退出遊戲，檢查 Steam 啟動選項後再試。",
                "オンラインモードで UE4SS が読み込まれています。終了し、Steam の起動オプションを確認してください。",
                "온라인 모드에서 UE4SS가 감지되었습니다. 종료 후 Steam 시작 옵션을 확인하세요."
            } },
            { "absent", new [] {
                "UE4SS was not detected. Check its installation.",
                "UE4SS introuvable. Vérifiez son installation.",
                "UE4SS non rilevato. Verifica l’installazione.",
                "UE4SS nicht erkannt. Prüfe die Installation.",
                "No se detectó UE4SS. Comprueba la instalación.",
                "未检测到 UE4SS，请检查安装。",
                "未偵測到 UE4SS，請檢查安裝。",
                "UE4SS が検出されません。インストールを確認してください。",
                "UE4SS가 감지되지 않았습니다. 설치 상태를 확인하세요."
            } },
            { "running", new [] {
                "Exit the running game before choosing a mode.",
                "Quittez le jeu avant de choisir un mode.",
                "Chiudi il gioco prima di scegliere una modalità.",
                "Beende das Spiel vor der Moduswahl.",
                "Cierra el juego antes de elegir el modo.",
                "游戏已在运行。请先正常退出，再选择启动模式。",
                "遊戲正在執行。請先正常退出，再選擇啟動模式。",
                "ゲームを終了してから起動モードを選択してください。",
                "게임을 종료한 후 시작 모드를 선택하세요."
            } },
            { "failed", new [] {
                "Could not start the game.",
                "Impossible de lancer le jeu.",
                "Impossibile avviare il gioco.",
                "Spielstart fehlgeschlagen.",
                "No se pudo iniciar el juego.",
                "启动游戏失败。",
                "啟動遊戲失敗。",
                "ゲームを起動できませんでした。",
                "게임을 시작하지 못했습니다."
            } },
        };
    }
}
