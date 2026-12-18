"""Load the packaged Lua scripts with the installed Mod Hub's actual client/model.
Point PARTY_SWAP_TEST_SCRIPTS at a candidate Scripts directory to test before packaging.
Only simulate UE4SS shared variables, callbacks and the native entry point.
"""
import os
import shutil
import subprocess
import sys
import tempfile
import zipfile
import unicodedata
from pathlib import Path
from lupa.lua54 import LuaRuntime

root = Path(__file__).resolve().parents[2]
hub_scripts = Path(sys.argv[1]).resolve() / "ue4ss/Mods/ModHub/Scripts"
picker_test = Path(sys.argv[2]).resolve() if len(sys.argv) > 2 else None
hub_overlay = Path(sys.argv[3]).resolve() if len(sys.argv) > 3 else None
# Stock 1.3.2 saves a localized tab label. Only the optional overlay knows how
# to translate an old tab label to another language. Test both SDK contracts.
model_source = (hub_overlay or hub_scripts) / "mh/model.lua"
has_aliases = "self.schema.tabAliases" in model_source.read_text(encoding="utf-8")
sys.path.insert(0, str(root / "tools"))
from package import archive_name
package = root / "packages" / archive_name("Party-Swap", "1.1.13")
picker_package = root / "packages" / archive_name("DQM4Launcher-Optional", "1.1.13")
candidate = os.getenv("PARTY_SWAP_TEST_SCRIPTS")
prefix = "DragonQuestMonsters4/Binaries/Win64/ue4ss/Mods/PartySwap/"
for layout, with_hub, dll, launcher in [
    ("ue4ss/Mods", True, "ok", "active"), ("Mods", True, "ok", "active"),
    ("ue4ss/Mods", False, "ok", "absent"), ("ue4ss/Mods", True, "missing", "active"),
    ("ue4ss/Mods", True, "unsupported", "active"),
    ("ue4ss/Mods", True, "ok", "absent"), ("ue4ss/Mods", True, "ok", "unconfigured"),
    ("Mods", True, "ok", "legacy"), ("Mods", True, "ok", "no-env"),
    ("ue4ss/Mods", True, "ok", "prior-off"), ("Mods", True, "ok", "prior-on"),
    ("ue4ss/Mods", True, "ok", "stale"), ("Mods", True, "ok", "stale"),
    ("Mods", True, "ok", "prior-off"),
]:
    with tempfile.TemporaryDirectory() as temp:
        game_root = Path(temp) / "游戏 ４"
        base = game_root / "DragonQuestMonsters4/Binaries/Win64"
        target = base / layout / "PartySwap/Scripts"
        target.mkdir(parents=True)
        with zipfile.ZipFile(package) as release, zipfile.ZipFile(picker_package) as picker_zip:
            if launcher in ("unconfigured","prior-on"):
                (game_root/"DQM4Launcher.exe").write_bytes(picker_zip.read("DQM4Launcher.exe"))
            if launcher=="legacy":
                (base/"DQM4Launcher").mkdir()
                (base/"DQM4Launcher/DQM4Launcher.exe").write_bytes(picker_zip.read("DQM4Launcher.exe"))
            # A candidate can split modules that the last release still bundles.
            if candidate:
                scripts = sorted(path.name for path in Path(candidate).glob("*.lua"))
            else:
                scripts = sorted(name.removeprefix(prefix + "Scripts/") for name in release.namelist()
                                 if name.startswith(prefix + "Scripts/") and name.endswith(".lua"))
            if "main.lua" not in scripts or any(Path(name).name != name for name in scripts):
                raise ValueError("Expected Party Swap Lua files directly under Scripts")
            for name in ["party_swap_117.dll", *scripts]:
                if name == "party_swap_117.dll" and dll == "missing":
                    continue
                if candidate and name.endswith(".lua"):
                    shutil.copyfile(Path(candidate) / name, target / name)
                else:
                    (target / name).write_bytes(release.read(prefix + "Scripts/" + name))
        if with_hub:
            hub = base / layout / "ModHub"
            (hub / "Scripts").mkdir(parents=True)
            # Include the scripts-only SDK layout with no Hub entry point.
            if (layout,launcher)!=("Mods","prior-off"):
                (hub / "Scripts/main.lua").write_text("-- offline test")
            if launcher=="stale":
                # A second install can have its own settings, or only stale
                # settings can remain in front of the active Hub directory.
                shadow=base/("Mods" if layout=="ue4ss/Mods" else "ue4ss/Mods")/"ModHub"
                (shadow/"settings").mkdir(parents=True)
                if layout=="ue4ss/Mods":
                    (shadow/"Scripts").mkdir()
                    (shadow/"Scripts/main.lua").write_text("-- inactive entry point")
                (shadow/"settings/PartySwap.lua").write_text(
                    'return {\n    values = {\n        language = "zh-Hans/de",\n'
                    '        showLauncher = false,\n        ring = true,\n        bonus = true,\n    },\n}\n')
            if layout == "ue4ss/Mods":
                (hub / "settings").mkdir()
            if launcher.startswith("prior-"):
                config = hub / ("settings/PartySwap.lua" if layout=="ue4ss/Mods" else "PartySwap.settings.lua")
                config.write_text("return {\n    values = {\n        ring = "+
                                  ("false" if launcher=="prior-off" else "true")+",\n        vip = "+
                                  ("true" if launcher=="prior-off" else "false")+",\n        bonus = "+
                                  ("false" if launcher=="prior-off" else "true")+",\n        showLauncher = "+
                                  ("false" if launcher=="prior-off" else "true")+",\n    },\n}\n")
            for sub in ("modhub", "mh"):
                folder = base / layout / "ModHub/Scripts" / sub
                folder.mkdir(parents=True)
                for f in (hub_scripts / sub).glob("*.lua"):
                    shutil.copyfile(f, folder / f.name)
                if hub_overlay:
                    for f in (hub_overlay / sub).glob("*.lua"):
                        shutil.copyfile(f, folder / f.name)
        cwd = Path.cwd()
        try:
            os.chdir(base)
            lua = LuaRuntime()
            lua.globals().tabWidth = lambda s: sum(2 if unicodedata.east_asian_width(ch) in "WF" else 1 for ch in s)
            lua.globals().layout = layout
            lua.globals().withHub = with_hub
            lua.globals().dll = dll
            lua.globals().launcher = launcher
            if picker_test and dll == "ok":
                def check_picker(show,code='en'):
                    subprocess.run([picker_test, "--expect-picker", game_root, str(show), code],check=True)
                lua.globals().checkPicker = check_picker
            lua.execute(r"""
                package.path=""
                package.cpath=""
                os.getenv=function(k)
                    if k=="DQM4_LAUNCHER_ACTIVE" and launcher=="active" then return "1" end
                    if k=="LOCALAPPDATA" then return "." end
                end
                if launcher=="no-env" then os.getenv=nil end
                package.searchpath=function() return nil,"no absolute path" end
                package.preload.UEHelpers=function()
                    return {GetPlayerController=function() return nil end}
                end
                local logs,shared={}, {["MH.protocol"]=1,["MH.registry"]="GamePace;ModB"}
                function print(s) logs[#logs+1]=s end
                ModRef={GetSharedVariable=function(_,k) return shared[k] end,
                    SetSharedVariable=function(_,k,v) shared[k]=v end}
                local polls,key,pad,source,opened=0,0,0,0,0
                local ring,vip=nil,nil
                local expedition,applied,requested,available,multiplier=nil,nil,nil,7,0
                package.loadlib=function(path,sym)
                    local f=io.open(path,"rb")
                    if not f then return nil,"missing" end
                    assert(f:read(2)=="MZ");f:close()
                    assert(path==layout.."/PartySwap/Scripts/party_swap_117.dll")
                    assert(sym=="luaopen_party_swap")
                    return function()
                        opened=opened+1
                        return {supported=function() return dll~="unsupported" end,
                            action=function() error("should be blocked") end,
                            dlc=function(mask,factor,r,v)
                                local allowed={[0]=true,[10]=true,[5]=true,[1]=true}
                                assert(allowed[r] and allowed[v])
                                ring,vip=r,v
                                assert(factor==3 or factor==5 or factor==10 or factor==20)
                                multiplier=factor
                                requested=mask
                                applied=available<0 and 0 or mask & available
                                expedition=applied & 1
                                return available,expedition,1000,0
                            end,
                            decide=function() return false end,
                            poll=function(k,p,ms)
                                assert(ms==1000)
                                key,pad=k,p
                                polls=polls+1
                                return polls*20,source,source==2 and 15 or 0,false,1
                            end}
                    end
                end
                local tick
                function LoopInGameThreadWithDelay(ms,fn) assert(ms==20); tick=fn end
                dofile(layout.."/PartySwap/Scripts/main.lua")
                for i=1,32 do assert(tick()==false) end
                assert(opened==(dll=="missing" and 0 or 1))
                assert((polls>0)==(dll=="ok"))
                if dll=="ok" then
                    if withHub then
                        assert(polls==1 and key==0 and pad==0,"no shortcut until the first Hub payload")
                    else
                        assert(key==0x79 and pad==0x1000)
                    end
                    assert(requested==0 and multiplier==3 and ring==0 and vip==0)
                    assert(table.concat(logs):find("1.1.13 build 123 ready",1,true))
                end
                if withHub then
                    local sv=require("mh.sv")
                    local model=require("mh.model")
                    assert(shared["MH.registry"]=="GamePace;ModB;PartySwap")
                    assert(shared["MH.PartySwap.beat"]==30)
                    local schema=assert(model.check(sv.readTable("PartySwap","schema")))
                    assert(schema.name=="Party Swap" and schema.version=="1.1.13")
                    assert(schema.description:find("A / ×",1,true))
                    local locale=require("ui_locale")
                    local strings=require("ui_strings")
                    local lang=schema.options[1]
                    assert(schema.noPresets and lang.id=="language" and lang.tab=="General" and lang.global and lang.default=="auto")
                    assert(#lang.values==10 and lang.values[1]=="auto" and lang.names.auto=="Auto (game)")
                    assert(#schema.tabs==4 and #schema.options==10)
                    for k,row in pairs(strings) do
                        assert(#row==9,k)
                        local function placeholders(s)
                            local sig=""
                            for spec in s:gmatch("%%[sdg]") do sig=sig..spec end
                            return sig
                        end
                        for _,v in ipairs(row) do assert(v~="" and placeholders(v)==placeholders(row[1]),k) end
                    end
                    local savedToggle=(launcher=="prior-on")
                    if launcher=="prior-off" or savedToggle then
                        local registry=require("mh.registry")
                        registry.dir=layout.."/ModHub/"
                        local e={id="PartySwap",schemaRev=shared["MH.PartySwap.schemaRev"]}
                        local old=registry.loadData(e.id)
                        assert(old.values.bonus==savedToggle)
                        e.model=model.new(schema,old)
                        local expected=savedToggle and "10" or "3"
                        local oldRing=savedToggle and "5" or "original"
                        local oldVip=savedToggle and "original" or "5"
                        assert(e.model:get("ring")==oldRing and e.model:get("vip")==oldVip)
                        assert(e.model:get("bonus")==expected)
                        registry.changed(e);tick();tick()
                        assert(multiplier==tonumber(expected))
                        assert(ring==(savedToggle and 5 or 0) and vip==(savedToggle and 0 or 5))
                        schema=assert(model.check(sv.readTable("PartySwap","schema")))
                        local migrated=model.new(schema,registry.loadData(e.id))
                        assert(migrated:get("bonus")==expected)
                        assert(migrated:get("ring")==oldRing and migrated:get("vip")==oldVip)
                        migrated:resetToGame()
                        assert(migrated:get("ring")=="original" and migrated:get("vip")=="original")
                        assert(migrated:get("bonus")=="3")
                    end
                    for _,code in ipairs({"fr","it","de","es","zh-Hans","zh-Hant","ja","ko","en"}) do
                        sv.sendTable("PartySwap","values","valuesRev",{active=true,
                            values={language=code,field=false,showLauncher=savedToggle,shop=false,feedback=false},
                            schemaRev=shared["MH.PartySwap.schemaRev"]})
                        tick();tick()
                        schema=assert(model.check(sv.readTable("PartySwap","schema")))
                        assert(locale.current()==code and schema.tabs[1]==locale.t("general"),code)
                        local rev=shared["MH.PartySwap.schemaRev"]
                        sv.sendTable("PartySwap","values","valuesRev",{active=true,
                            values={language=code,field=false,showLauncher=savedToggle,shop=false,feedback=false},
                            schemaRev=rev})
                        tick();tick()
                        assert(shared["MH.PartySwap.schemaRev"]==rev,"same language must not rebuild the menu")
                        assert(schema.options[1].names[code] and schema.tabs[2]==locale.t("features") and schema.tabs[3]=="DLC" and schema.tabs[4]==locale.t("controls"))
                        for _,key in ipairs({"general","features","controls"}) do
                            for _,label in ipairs(strings[key]) do
                                assert(schema.tabAliases[label]==locale.t(key),label)
                            end
                        end
                        assert(schema.tabAliases.DLC=="DLC")
                        for _,tab in ipairs(schema.tabs) do assert(tabWidth(tab)<=10,tab) end
                        assert(schema.options[1].help:find("LB/RB",1,true))
                        assert(schema.description:find(schema.tabs[2],1,true),code)
                        for _,opt in ipairs(schema.options) do
                            assert(opt.label~="" and opt.help~="")
                            -- Conservative text budget for the 290-unit label before the stepper.
                            if opt.kind=="list" then assert(tabWidth(opt.label)<=27,code.." "..opt.label) end
                        end
                        assert(schema.options[2].label==locale.t("field") and schema.options[2].onText==locale.t("on"))
                        assert(schema.options[4].help:find(locale.t("penalty"),1,true))
                        assert(schema.options[10].label==locale.t("feedback"))
                        local current=model.new(schema,{values={language=code}})
                        for _,id in ipairs({"ring","vip"}) do
                            assert(current.byId[id].kind=="list" and not current:hasSlider(id))
                            assert(current:get(id)=="original" and current:display(id)==locale.t("originalWait"))
                            assert(not current:step(id,-1))
                            for _,m in ipairs({"10","5","1"}) do
                                assert(current:step(id,1) and current:get(id)==m)
                                assert(current:display(id)==locale.t("minutes",tonumber(m)))
                                local codec=require("mh.store")
                                local reloaded=model.new(schema,assert(codec.decode(codec.serialize(current:dump()))))
                                assert(reloaded:get(id)==m)
                            end
                            assert(not current:step(id,1) and current:step(id,-1) and current:get(id)=="5")
                            assert(not current:set(id,"99"))
                            current:resetToGame()
                            assert(current:get(id)=="original")
                        end
                        assert(current.byId.bonus.kind=="list" and not current:hasSlider("bonus"))
                        assert(current:get("bonus")=="3" and current:display("bonus")==locale.t("baseReward"))
                        assert(not current:step("bonus",-1))
                        for _,factor in ipairs({"5","10","20"}) do
                            assert(current:step("bonus",1) and current:get("bonus")==factor)
                            assert(current:display("bonus")=="×"..factor)
                            local codec=require("mh.store")
                            local reloaded=model.new(schema,assert(codec.decode(codec.serialize(current:dump()))))
                            assert(reloaded:get("bonus")==factor)
                        end
                        assert(not current:step("bonus",1))
                        assert(current:step("bonus",-1) and current:get("bonus")=="10")
                        assert(not current:set("bonus","50"))
                        current:resetToGame()
                        assert(current:get("bonus")=="3")
                        for _,id in ipairs({"ring","vip","bonus"}) do
                            assert(current.byId[id].tab=="DLC" and current.byId[id].label==locale.t(id))
                            assert(current:isDisabled(id)==(dll~="ok"))
                        end
                        assert(shared["MH.registry"]=="GamePace;ModB;PartySwap")
                        if dll=="ok" then assert(key==0 and pad==0) end
                    end
                    -- Restore the initial Auto mode. A switch from fixed
                    -- English still has to refresh the DLC predicates.
                    sv.sendTable("PartySwap","values","valuesRev",{active=true,
                        values={language="auto",field=false,showLauncher=savedToggle,shop=true},
                        schemaRev=shared["MH.PartySwap.schemaRev"]})
                    tick();tick()
                    schema=assert(model.check(sv.readTable("PartySwap","schema")))
                    local panel=model.new(schema,{values={field=false,shop=true}})
                    assert(locale.current()=="en" and locale.token()=="auto")
                    for _,id in ipairs({"ring","vip","bonus"}) do
                        assert(panel:isDisabled(id)==(dll~="ok"))
                    end
                    if launcher=="prior-off" or launcher=="prior-on" then
                        local registry=require("mh.registry")
                        registry.dir=layout.."/ModHub/"
                        local e={id="PartySwap",schemaRev=shared["MH.PartySwap.schemaRev"]}
                        e.model=model.new(schema,registry.loadData(e.id))
                        local prior=launcher=="prior-on"
                        assert(e.model.byId.showLauncher.kind=="bool")
                        assert(e.model:get("showLauncher")==prior)
                        assert(e.model:display("showLauncher",true):find(prior and "Setup required" or "Not installed",1,true))
                        registry.changed(e);tick()
                        assert(registry.loadData(e.id).values.showLauncher==prior and not shared["MH.PartySwap.notice"])
                        e.model:set("showLauncher",false)
                        registry.changed(e);tick()
                        assert(not shared["MH.PartySwap.notice"])
                        e.model:set("showLauncher",true)
                        registry.changed(e);tick()
                        assert(sv.readTable("PartySwap","notice").text:find("--steam %command%",1,true))
                        return
                    end
                    if launcher~="active" then
                        local opt=panel.byId.setupLauncher
                        local found=launcher=="unconfigured" or launcher=="legacy"
                        assert(opt and opt.kind=="action" and opt.tab=="Features" and not panel.byId.showLauncher)
                        assert(opt.button:find(found and "Steam setup help" or "Install guide",1,true))
                        assert(opt.help:find("UE4SS",1,true) and opt.help:find("--steam %command%",1,true))
                        assert(not shared["MH.PartySwap.notice"] and panel:get("shop") and not panel:get("field"))
                        local registry=require("mh.registry")
                        registry.sendAction({id="PartySwap"},opt.id)
                        tick()
                        local tip=sv.readTable("PartySwap","notice")
                        assert(tip.seconds==10 and tip.text:find("--steam %command%",1,true))
                        assert(tip.text:find(found and "Steam launch options" or "game folder",1,true))
                        if not found then assert(tip.text:find("optional launcher separately",1,true)) end
                        local seq=shared["MH.PartySwap.noticeSeq"]
                        tick();tick()
                        assert(shared["MH.PartySwap.noticeSeq"]==seq)
                        return
                    end
                    assert(not panel:get("field") and panel:get("showLauncher"))
                    assert(panel.byId.showLauncher.tab=="Features")
                    panel:markStartup()
                    assert(panel:set("showLauncher",false) and panel:pendingRestart("showLauncher"))
                    assert(panel:saveCustom("Custom 1"))
                    assert(panel.state.custom["Custom 1"].showLauncher==nil)
                    panel:applyPreset("Default")
                    panel:resetToGame()
                    panel:setActive(false)
                    local store=require("mh.store")
                    local saved=assert(store.decode(store.serialize(panel:dump())))
                    assert(saved.values.showLauncher==false and not saved.active)
                    local restored=model.new(schema,saved)
                    restored:setActive(true)
                    assert(not restored:get("showLauncher") and restored:set("showLauncher",true))
                    if checkPicker then
                        local registry=require("mh.registry")
                        registry.dir=layout.."/ModHub/"
                        local e={id="PartySwap",model=panel}
                        registry.save(e)
                        checkPicker(false)
                        e.model=restored
                        registry.save(e)
                        checkPicker(true)
                        for i,code in ipairs(lang.values) do
                            local enabled=(i%2==1)
                            restored:set("language",code)
                            restored:set("showLauncher",enabled)
                            restored:resetToGame()
                            restored:set("field",false)
                            registry.save(e)
                            checkPicker(enabled,code=="auto" and "en" or code)
                            local roundTrip=model.new(schema,registry.loadData("PartySwap"))
                            assert(roundTrip:get("language")==code and not roundTrip:get("field"))
                            assert(roundTrip:get("showLauncher")==enabled)
                        end
                        restored:set("language","auto")
                        restored:set("field",true)
                    end
                    local opts=restored.state.values
                    assert(opts.keyboard and opts.gamepad and opts.feedback and opts.shop and opts.bonus=="3" and opts.field)
                    local status=sv.readTable("PartySwap","status")
                    assert(status.level==(dll=="ok" and "ok" or "warn"))
                    if dll~="ok" then return end
                    local function set(active,k,p)
                        opts.keyboard=k;opts.gamepad=p
                        sv.sendTable("PartySwap","values","valuesRev",
                            {active=active,values=opts,schemaRev=shared["MH.PartySwap.schemaRev"]})
                        tick()
                    end
                    set(true,false,true);assert(key==0 and pad==0x1000)
                    set(true,true,false);assert(key==0x79 and pad==0)
                    local last=polls
                    set(false,true,true);assert(polls==last+1 and key==0 and pad==0 and expedition==0)
                    set(true,true,true);assert(polls==last+2)
                    assert(expedition==0 and multiplier==3)
                    opts.field,opts.bonus,opts.shop=false,"3",false
                    set(true,true,true);assert(key==0 and pad==0 and expedition==0)
                    opts.field,opts.bonus,opts.shop=true,"10",true
                    set(true,true,true);assert(key==0x79 and pad==0x1000 and expedition==1)
                    assert(applied==1 and multiplier==10 and ring==0 and vip==0)
                    for mask=-1,7 do
                        available=mask
                        for i=1,55 do tick() end
                        local current=model.new(assert(model.check(sv.readTable("PartySwap","schema"))),{values=opts})
                        for id,bit in pairs({ring=4,vip=2,bonus=1}) do
                            local locked,why=current:isDisabled(id)
                            assert(locked==(mask<0 or (mask&bit)==0),id)
                            if locked then assert(why==locale.t(mask<0 and "dlcPending" or "dlcNeeded")) end
                        end
                        assert(not current:isDisabled("field") and not current:isDisabled("shop"))
                        for config=0,7 do
                            opts.ring=(config&4)~=0 and "5" or "original"
                            opts.vip=(config&2)~=0 and "5" or "original"
                            opts.bonus=(config&1)~=0 and "10" or "3"
                            set(true,true,true)
                            assert(requested==config and applied==(mask<0 and 0 or mask & config))
                        end
                        local times={"original","10","5","1","invalid"}
                        for _,r in ipairs(times) do
                            for _,v in ipairs(times) do
                                opts.ring,opts.vip,opts.bonus=r,v,"20"
                                set(true,true,true)
                                assert(ring==(tonumber(r) or 0) and vip==(tonumber(v) or 0))
                                local flags=(ring>0 and 4 or 0) | (vip>0 and 2 or 0) | 1
                                assert(requested==flags and applied==(mask<0 and 0 or mask & flags))
                                assert(multiplier==20)
                            end
                        end
                        opts.ring,opts.vip="1","10"
                        for _,choice in ipairs({"3","5","10","20","5","99","3"}) do
                            opts.bonus=choice
                            set(true,true,true)
                            local selected=choice=="99" and 3 or tonumber(choice)
                            assert(multiplier==selected)
                            assert(expedition==((mask>=0 and selected>3) and (mask&1) or 0))
                            set(false,true,true);assert(requested==0 and expedition==0)
                            set(true,true,true);assert(multiplier==selected and ring==1 and vip==10)
                        end
                    end
                    source=2;tick();tick();source=0;tick()
                    assert(not shared["MH.PartySwap.notice"])
                    source=1;for i=1,55 do tick() end
                    assert(sv.readTable("PartySwap","notice").text:find("field",1,true))
                    assert(table.concat(logs):find("A passed through: no controller",1,true))
                    assert(table.concat(logs):find("Hold detected: F10",1,true))
                else
                    assert(shared["MH.registry"]=="GamePace;ModB")
                end
            """)
            if layout=="ue4ss/Mods" and with_hub and launcher=="active" and dll=="ok":
                # A fresh registry writes its very first schema back to disk. Registering
                # in English first loses the last tab when it was saved under another name.
                config=hub/"settings/PartySwap.lua"
                for code in ("en","fr","it","de","es","zh-Hans","zh-Hant","ja","ko"):
                    lua.globals().lang=code
                    names=lua.execute("""
                        local l=require("ui_locale")
                        l.set(lang)
                        return l.t("general"),l.t("features"),"DLC",l.t("controls")
                    """)
                    for name in names:
                        lua.globals().page=name
                        data=lua.execute("""
                            return require("mh.store").serialize({
                                tab=page,values={language=lang,ring="10",vip="1",bonus="20",showLauncher=false}
                            })
                        """)
                        config.write_text("return "+data+"\n",encoding="utf-8")
                        fresh=LuaRuntime()
                        fresh.globals().lang=code
                        fresh.globals().page=name
                        fresh.execute("""
                            local shared={}
                            ModRef={GetSharedVariable=function(_,k) return shared[k] end,
                                SetSharedVariable=function(_,k,v) shared[k]=v end}
                            package.path="ue4ss/Mods/ModHub/Scripts/?.lua"
                            package.preload.UEHelpers=function() return {} end
                            package.loadlib=function() return nil,"offline" end
                            os.getenv=function() return nil end
                            local update
                            function print() end
                            function LoopInGameThreadWithDelay(_,fn) update=fn end
                            local reg=require("mh.registry")
                            dofile("ue4ss/Mods/PartySwap/Scripts/main.lua")
                            for i=1,8 do reg.tick();update() end
                            local saved=reg.loadData("PartySwap")
                            assert(saved.tab==page and saved.values.language==lang,lang.." "..page)
                            assert(saved.values.ring=="10" and saved.values.vip=="1" and saved.values.bonus=="20")
                            assert(saved.values.showLauncher==false)
                            local m=reg.entries.PartySwap.model
                            assert(m.state.tab==page and m:isDisabled("ring") and m:isDisabled("vip"))
                        """)
                print("PASS: 36 localized tab restores across cold starts with the real Mod Hub registry")
                # Exercise the client, the actual registry and the saved settings
                # as one unit. Only simulate UE's culture and screen readiness.
                def run_game(game, mode, manual=None, picker=False, change=None):
                    vm=LuaRuntime()
                    vm.globals().game=game
                    vm.globals().mode=mode
                    vm.globals().manual=manual
                    vm.globals().change=change
                    vm.globals().checkTab=has_aliases
                    vm.execute("""
                        local shared={}
                        ModRef={GetSharedVariable=function(_,k) return shared[k] end,
                            SetSharedVariable=function(_,k,v) shared[k]=v end}
                        package.path="ue4ss/Mods/ModHub/Scripts/?.lua"
                        package.preload.UEHelpers=function() return {} end
                        package.searchpath=function() return nil end
                        package.loadlib=function() return nil,"offline" end
                        os.getenv=function() return nil end
                        local update,now,ready,current=nil,42,false,"en"
                        local probes,reads=0,0
                        os.time=function() return now end
                        function print(s)
                            assert(not s:find("applying the settings failed",1,true),s)
                        end
                        function LoopInGameThreadWithDelay(_,fn) update=fn end
                        local reg=require("mh.registry")
                        package.preload.game_language=function()
                            return {current=function() reads=reads+1;return current end,
                                    ready=function() probes=probes+1;return ready end}
                        end
                        dofile("ue4ss/Mods/PartySwap/Scripts/main.lua")
                        local locale=require("ui_locale")
                        local function settle()
                            for i=1,12 do now=now+1;reg.tick();update() end
                        end
                        local function verify(name)
                            local e=assert(reg.entries.PartySwap)
                            local m=e.model
                            local lang=name=="auto" and current or name
                            assert(m:get("language")==name, m:get("language").." ~= "..name)
                            assert(locale.current()==lang and locale.token()==name,locale.current().." ~= "..lang)
                            assert(m.byId.language.names[name] and #m.byId.language.values==10)
                            assert(m.byId.language.values[1]=="auto" and m.byId.language.names.auto)
                            assert(m.byId.language.default=="auto")
                            assert(m.byId.language.label==locale.t("language"))
                            assert(m:isDisabled("ring") and m:isDisabled("vip") and m:isDisabled("bonus"))
                            if checkTab then
                                assert(m.state.tab==locale.t("controls"),m.state.tab.." ~= "..locale.t("controls"))
                                assert(reg.loadData("PartySwap").tab==m.state.tab)
                            else
                                assert(m.state.tab==locale.t("general") or m.state.tab==locale.t("controls"))
                                assert(reg.loadData("PartySwap").tab==m.state.tab)
                            end
                            local values=reg.loadData("PartySwap").values
                            assert(values.language==name and values.ring=="5" and values.vip=="5")
                            assert(values.bonus=="20" and values.showLauncher==false and values.field==false)
                            local revision=e.schemaRev
                            settle()
                            assert(revision==e.schemaRev,"schema churn")
                        end
                        settle()
                        assert(reg.loadData("PartySwap").values.language==mode,"splash overwrite")
                        ready,current=true,game
                        settle()
                        verify(mode)
                        if mode~="auto" then
                            assert(reads==0 and probes>0,"manual must observe startup without reading language")
                            -- Enter a shop or menu that cannot prove startup on its own.
                            local previous=probes
                            ready=false
                            settle()
                            assert(probes==previous and reads==0,"still polling after manual startup")
                        end
                        if manual then
                            local e=reg.entries.PartySwap
                            assert(e.model:set("language",manual))
                            reg.changed(e)
                            settle()
                            verify(manual)
                        end
                        if change then
                            current=change
                            settle()
                            verify(manual or mode)
                        end
                    """)
                    if picker and picker_test:
                        value=manual or mode
                        check_picker(False,'en' if value=='auto' else value)

                def seed(value):
                    choice='' if value is None else '        language = "'+value+'",\n'
                    tab='    tab = "快捷键",\n'
                    config.write_text('return {\n'+tab+'    values = {\n'+choice+
                                      '        field = false,\n        showLauncher = false,\n'
                                      '        ring = "5",\n        vip = "5",\n        bonus = "20",\n    },\n}\n',encoding="utf-8")
                codes=("zh-Hans","zh-Hant","ja","ko","fr","it","de","es","en")
                seed(None)
                for code in codes:
                    other="fr" if code=="en" else "en"
                    # Choosing the current language explicitly must pin it.
                    run_game(code,"auto",code,True,other)
                    run_game(other,code)
                    run_game(other,code,"auto",True,code)
                    seed(code+"/"+code)
                    run_game(other,"auto",change=code)
                    seed(other+"/"+code)
                    run_game(other,code,change=other)
                    seed(code)
                    run_game(other,code,"auto",change=code)
                seed("xx/invalid")
                run_game("zh-Hans","auto")
                print("PASS: 55 language restarts, auto, fixed choices, legacy migration, DLC and picker settings")
        finally:
            os.chdir(cwd)
    print("PASS: nil searchpath,", layout, "hub:", with_hub, "DLL:", dll, "launcher:", launcher)
