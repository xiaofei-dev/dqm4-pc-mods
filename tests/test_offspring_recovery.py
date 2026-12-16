"""Switch to the +70 fourth co-op child with the same missing UE text setter as in-game."""
from unittest import TestCase

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


GOLD_PAIR = """
    local names=require('local_names')
    local kind='ゴールデンスライム'
    local skills={'インテリ','MPアップ3','MPアップ4'}
    local a={id='0a',kind='ミリエラ',plus=10,level=100,unspent=0,size='S',personality='普通',
        parents={'ミリエラ','おおきづち'},grandparents={},baseStats={540,420,400,460,350,420},
        skills={{id='即死ガード',points=20},{id='ゴッドブレス',points=8}}}
    local b={id='0b',kind=kind,plus=70,level=100,unspent=0,size='S',personality='普通',
        parents={kind,'グレイトドラゴン'},grandparents={},baseStats={310,530,400,700,490,750},
        skills={{id=skills[1],points=0},{id=skills[2],points=40},{id=skills[3],points=0}}}
    local db={species={},skills={}}
    for _,m in ipairs({a,b}) do
        db.species[m.kind]={name=names.species[m.kind],rank='A'}
        for _,s in ipairs(m.skills) do db.skills[s.id]={name=names.skills[s.id]} end
    end
    local p={builds={[4]={species=kind,focus=2,size='S',skills=skills}},buildMaxPlus=true}
    require('build_roster').setCaps(p,db)
    local row={a=a.id,b=b.id,species=kind,name=names.species[kind],rank=7,
        skills=skills,skillPoints={0,20,0},buildSlot=4,buildTarget=kind,buildFinal=true,
        buildPeakScore=7,buildPeakGoal=7}
    local scope={base={row},byParent={[a.id]=row},mode='all'}
    local search={raw={monsters={a,b},registered={[kind]=true}},byId={[a.id]=a,[b.id]=b},
        eligible={a,b},db=db,policy=p}
    local gold=require('workshop_ui').preview({scope=scope,rows={row},search=search,actionable=true}).rows[1]
    assert(gold.name=='黄金史莱姆' and gold.plus==70 and gold.routeBadge=='血统 7/7' and gold.seedHint)
"""


class OffspringRecoveryTests(TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            require("synth_locale").set("zh-Hans")
        """ + GOLD_PAIR + """
            child=gold
            local pf=require('pad_focus')
            local props={}
            local function widget(kind) return setmetatable({kind=kind},{__index=props}) end
            function props:AddChild(c)
                assert(c.kind,"UMG needs a widget, not a Lua label table")
                self[#self+1]=c
                return {}
            end
            props.AddChildToVerticalBox=props.AddChild
            props.AddChildToHorizontalBox=props.AddChild
            function props:SetContent(c) self[1]=c; return {} end
            function props:SetVisibility() end
            local function same(x) return x end
            U={construct=widget,newGroup=function() return {buttons={},fields={},focus={}} end,
                sized=same,fill=same,pad=same,vcenter=same,spacer=function() end}
            package.loaded['mh.ui']=U
            local function label(text)
                local w=widget("TextBlock")
                w.text=text
                return {w=w}
            end
            art={label=label,outline=same,strong=same,portrait=widget,
                icon=function() end,glyph=widget,surface=widget,light=true}
            local card=require('offspring_card')
            region=require('detail_region')
            local function bind(ui,title)
                local b={title=title}
                ui.group.buttons[#ui.group.buttons+1]=b
                ui.group.focus[#ui.group.focus+1]=b
                pf.add(ui,b)
                if failFooter and title=='亲本与加点明细' then error('missing footer widget') end
                return widget('Button')
            end
            ui={art=art,width=920,height=660,state={selected=gold.id,model={screen='preview'}},group=U.newGroup(),
                widget={WidgetTree={}},detailBox=widget("SizeBox"),hintTargets={}}
            function ui.skillHit(ui,w,talent)
                ui.skillIndex=(ui.skillIndex or 0)+1
                pf.row(ui,'skill'..ui.skillIndex)
                bind(ui,talent.name)
                return w
            end
            function render(ui,_,r)
                ui.pendingDetail=widget('VerticalBox')
                card.mount(ui,ui.pendingDetail,r,art,bind)
            end
            function find(w,text)
                if w.text==text then return w end
                for _,v in ipairs(w) do
                    local match=find(v,text)
                    if match then return match end
                end
            end
            pf.row(ui,'list')
            bind(ui,'first row')
            ui.cardStart=region.mark(ui)
            ui.cardStop=region.mark(ui)
            pf.row(ui,'footer')
            bind(ui,'F9')
        """)

    def test_switch_to_gold_and_expand_without_auto_wrap_method(self):
        self.vm.execute("""
            for _,size in ipairs({{760,500},{920,660},{1320,820}}) do
                ui.width,ui.height=size[1],size[2]
                for _,expanded in ipairs({false,true,false}) do
                    ui.state.parentDetails=expanded and child or nil
                    region.swap(U,ui,child,render)
                    assert(find(ui.detailBox,child.seedHint).AutoWrapText)
                    assert(not find(ui.detailBox,'继承技能').AutoWrapText)
                    assert(not find(ui.detailBox,'未继承技能').AutoWrapText)
                    assert(find(ui.detailBox,'知识分子') and find(ui.detailBox,'MP提升4'))
                    if expanded then assert(find(ui.detailBox,'蜜莉耶拉')) end
                    assert(ui.state.selected=='0a' and ui.nav.keys.skill1 and ui.nav.keys.details)
                end
            end
        """)

    def test_late_error_restores_input_regions_and_renders_plain_details(self):
        self.vm.execute("""
            region.swap(U,ui,child,render)
            local count=#ui.group.buttons
            local footer=ui.group.buttons[count]
            assert(count>3 and #ui.hintTargets>0)
            failFooter=true
            region.swap(U,ui,child,render)
            assert(find(ui.detailBox,child.heading) and find(ui.detailBox,child.seedHint))
            for _,item in ipairs(child.sections) do
                assert(find(ui.detailBox,item.label) and find(ui.detailBox,item.text))
            end
            assert(ui.state.selected=='0a' and ui.nav.keys.details and not ui.nav.keys.skill1)
            assert(#ui.hintTargets==0 and #ui.group.buttons==2 and #ui.group.focus==2)
            assert(ui.group.buttons[2]==footer)
            failFooter=false
            region.swap(U,ui,child,render)
            assert(ui.nav.keys.skill1 and #ui.group.buttons==count and ui.group.buttons[count]==footer)
        """)

    def test_first_paint_failure_keeps_list_buttons(self):
        self.vm.execute("""
            failFooter=true
            render(ui,nil,child)
            assert(find(ui.pendingDetail,child.heading) and #ui.group.buttons==2)
            assert(ui.nav.keys.list and ui.nav.keys.footer and not ui.nav.keys.skill1)
            assert(ui.nav.keys.details and #ui.nav.rows==3)
        """)
