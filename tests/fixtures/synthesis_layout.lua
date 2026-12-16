-- See docs/synthesis-ui-ux.md. Uses the same mock viewport and click events
-- as the integration tests. Measure widget constraints, never physical pixels.
local locale=require("synth_locale")
local workshop=require("workshop_ui")
local wanted=require("wanted_view")
local graph=require("species_route_graph")
local U=require("mh.ui")
local glass=require("glass_workshop")
local window,new=P.window,glass.new
function props:SetPadding(p) self.padding=p end
function props:SetFont(font) self.Font=font end
function props:ClearHeightOverride() self.height=nil end
-- The first row has a portrait. The second one exercises the fallback.
glass.new=function(...)
    local art=new(...)
    art.portrait=function(kind,size)
        if kind and kind~="T2" then
            local image=U.sized(U.construct("Spacer"),size,size)
            image.portrait=true
            return image
        end
    end
    return art
end

local function box(node)
    while node and node.kind~="SizeBox" do node=node.parent end
    return assert(node,"missing size constraint")
end
local function hasSquare(node,edge)
    if node.portrait then
        local pad=node.parent.padding
        return pad and node.width+pad.Left+pad.Right==edge and node.height+pad.Top+pad.Bottom==edge
    end
    if node.kind=="SizeBox" and node.width==edge and node.height==edge then return true end
    for _,child in ipairs(node.children) do
        if hasSquare(child,edge) then return true end
    end
    return false
end
local function weights(items)
    local widths={}
    for i,item in ipairs(items) do
        local w=item.w
        while w and not (w.Slot and w.Slot.size and w.Slot.size.Value) do w=w.parent end
        widths[i]=assert(w and w.Slot.size.Value,"missing column weight")
    end
    return table.concat(widths,",")
end

local ids={}
for _,species in pairs(require("species_recipes").species) do
    local id,rank=species[1],species[3]
    if rank=="A" and graph.canPlan({species={[id]={name=id,rank=rank}}},id) then ids[#ids+1]=id end
end
table.sort(ids)
local function tour(code,width,height)
    locale.set(code)
    local tr=locale.t
    P.window=function(state,_,...) return window(state,{width=width,height=height},...) end
    local db={species={A={name="A",rank="G"},B={name="B",rank="G"}},
        wantedGraph={rules={},carriers={},rank={A=1,B=1}}}
    local raw={registered={A=true,B=true},monsters={}}
    local settings={wantedEnabled=true,wantedSpecies={"T1","T2","T3","T4"}}
    local count=math.min(32,#ids)
    assert(count>=8)
    for i=1,count do
        local id="T"..i
        local name=("%02d "):format(i)..(i%2==1 and "Monster" or "A monster with a very long translated name")
        db.species[id]={name=name,rank="A",catalogId=assert(ids[i])}
        db.wantedGraph.rules[id]={{"A","B"}}
        db.wantedGraph.rank[id]=7
        raw.registered[id]=i>math.floor(count/2)+2
    end

    local baseline={}
    local function check(view)
        local ui=V.padOwner()
        local q,nav=ui.state,ui.nav.keys
        local tag=("%s %dx%d %s "):format(code,width,height,view)
        local function stable(key,value)
            assert(value~=nil,tag..key.." missing")
            if baseline[key]==nil then baseline[key]=value end
            assert(value==baseline[key],tag..key.." changed from "..baseline[key].." to "..value)
        end
        assert(ui.goalDeck and ui.width==width and ui.height==height,tag.."viewport")
        local pitch,capacity=P.goalPitch(q.model,height)
        assert(q.pageCapacity==capacity,tag.."capacity")
        stable("pitch",pitch)
        stable("capacity",capacity)
        stable("facets",weights(nav.facets))
        stable("rank",weights(nav.rank))
        local first=ui.visibleRows[q.selected]
        if first then
            assert(box(first.w).height==pitch-2 and first.label.w.Font.Size==12,tag.."row metrics")
            assert(hasSquare(first.w,26),tag.."portrait cell")
        end
        assert(ui.detailBox.width==math.min(math.floor(578+(width-920)*.5),width-368),tag.."split")
        local header=ui.detailScroll.parent.children[1]
        assert(header.height==46 and hasSquare(header,42),tag.."detail header")
        assert(#nav.pager==2,tag.."pager")
        for i,b in ipairs(nav.pager) do stable("page"..i,box(b.w).width) end
        local footer=nav.footer
        assert(#footer==4 and footer[1].padHint=="lineagePreview" and footer[2].padHint=="planTree"
            and footer[4].padHint=="search",tag.."footer order")
        local used=0
        for i,b in ipairs(footer) do
            local frame=box(b.w)
            assert(frame.height==34,tag.."footer height")
            stable("button"..i,frame.width)
            local gap=frame.Slot.padding
            used=used+frame.width+(gap and gap.Left+gap.Right or 0)
        end
        -- Of the 246 units reserved by goalDeck, 32 are panel insets,
        -- 12 separate the caption, and 3 x 8 separate the four buttons.
        assert(width-44-used>=178,tag.."footer caption overflow")
        local caption=assert(pick("TextBlock",q.model.routeLabel),tag.."route label")
        local pad=ui.padLegend.w
        assert(caption~=pad and caption.parent.height==34 and caption.wrap,tag.."caption")
        local old=ui.nav.focus
        if first then ui.nav.focus=first end
        V.handlePad("qaIdle")
        assert(pad:IsVisible() and #pad.text>0 and caption.parent:IsVisible(),tag.."pad legend")
        V.resetPad()
        assert(not pad:IsVisible() and caption.parent:IsVisible(),tag.."mouse legend")
        ui.nav.focus=old
    end

    local function open()
        local m=workshop.workspace(wanted.model(raw,db,settings))
        for _,r in ipairs(m.rows) do
            if r.id=="T1" then r.lineagePreview={id="lineagePreview",label=tr("单对预览","Preview pair")} end
        end
        assert(V.panel(pc,m,cb))
    end
    open()
    for _,id in ipairs({"T1","T2"}) do
        click(V.padOwner().visibleRows[id].label.w.text)
        assert(V.selectedId()==id)
        check(id)
    end
    click(tr("未选取","Unselected")); check("unselected")
    click(tr("已获得","Collected")); check("collected")
    click(tr("已选取","Selected")); click("S")
    assert(not V.selectedId())
    check("empty")
    click(tr("未选取","Unselected")); check("return")
    V.close()
    settings.wantedIgnoreLimits=true
    open(); check("relaxed"); V.close()
    settings.wantedSpecies={}
    open(); click(tr("已选取","Selected"))
    assert(not V.selectedId())
    check("no goals"); V.close()
    for id in pairs(db.species) do raw.registered[id]=true end
    open(); check("complete"); V.close()
end

local sizes={{760,440},{920,560},{1140,670},{760,479},{760,480},{850,509},{850,510},
    {919,579},{920,580},{920,589},{920,590},{979,599},{980,600},{980,601},{1140,440}}
for _,code in ipairs(locale.option("").values) do
    for _,wh in ipairs(sizes) do tour(code,wh[1],wh[2]) end
end
