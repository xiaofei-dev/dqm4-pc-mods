-- Styling shared by the preview, the goal diagram and the review screens.
-- All interactive elements still use search_view's native latch / focus map.
local U=require("mh.ui")
local tr=require("synth_locale").t
local skin=require("panel_skin")
local portraits=require("monster_portraits")
local M={dark=false}
local blurNote
function M.glass(body)
    -- Older game builds may have BackgroundBlur but no corner setter.
    local ok,blur=pcall(function()
        local b=U.construct("BackgroundBlur")
        b:SetBlurStrength(7)
        pcall(function() b:SetCornerRadius({X=19,Y=19,Z=19,W=19}) end)
        b:SetContent(body)
        return b
    end)
    if not blurNote then
        print("[SynthesisAssist] "..(ok and "BackgroundBlur attached" or "Tinted glass fallback").."\n")
        blurNote=true
    end
    return ok and blur or body
end

function M.palette(theme,rgb)
    theme.ghost=rgb(48,80,115,.23)
    theme.nav=theme.ghost
    theme.navActive=rgb(74,117,152,.47)
    theme.facet=theme.ghost
    theme.facetActive=rgb(22,81,99)
    theme.pairRow=rgb(17,41,71,.25)
    theme.ring=rgb(87,121,152,.42)
    theme.parchment=rgb(255,233,190)
    theme.ink=rgb(83,46,7)
    theme.mintInk=rgb(8,42,57)
    theme.sky=rgb(213,230,252)
    theme.keycap=rgb(125,159,203,.14)
    theme.tagGold=rgb(148,109,47,.26)
    theme.tagTeal=rgb(33,118,123,.28)
    theme.tagViolet=rgb(96,71,155,.34)
    theme.tagPlain=rgb(84,119,157,.24)
    theme.dayrankS=rgb(98,60,148)
    theme.daybadgeS=rgb(231,217,255)
    theme.daygold=rgb(131,73,17)
    theme.daygreen=rgb(16,106,105)
    theme.dayaction=rgb(255,231,176)
    theme.routePath=theme.rankX
    theme.routeRim=theme.rankX
    theme.dayroutePath=rgb(183,119,43)
    theme.dayrouteRim=rgb(235,185,114)
    theme.routeNode=rgb(22,47,72)
    theme.dayrouteNode=rgb(255,253,246)
    theme.routeReserve=rgb(51,53,61)
    theme.dayrouteReserve=rgb(255,239,203)
    theme.routeGoal=rgb(19,47,72)
    theme.routeBatch=rgb(11,111,109)
    theme.routeInk=rgb(255,255,250)
    theme.routeGold=rgb(255,219,139)
    for _,k in ipairs({"routeGoal","routeBatch","routeInk","routeGold"}) do theme["day"..k]=theme[k] end
    theme.gold=rgb(255,224,157)
    theme.daytitle=rgb(17,39,66)
    theme.daytext=rgb(29,49,72)
    theme.dayhint=rgb(95,76,51)
    theme.dayok=rgb(11,101,83)
    theme.daywarn=rgb(146,65,26)
    theme.dayaccent=rgb(13,116,114)
    theme.dayvalue=rgb(30,81,122)
    theme.dayrankX=rgb(138,78,10)
    theme.dayframe=rgb(185,134,72,.42)
    theme.dayodd=rgb(253,240,211,.76)
    theme.dayeven=rgb(255,255,255,.9)
    theme.dayselected=rgb(183,221,238)
    theme.daybadgeX=rgb(255,231,176)
    theme.daygroupSafe=rgb(187,237,221)
    theme.dayrule=rgb(189,132,64,.33)
    theme.daycard=rgb(255,246,223)
    theme.badgeA=rgb(173,73,49)
    theme.badgeB=rgb(158,92,31)
    theme.badgeC=rgb(35,112,112)
    theme.badgeD=rgb(26,105,92)
    theme.badgeE=rgb(53,87,142)
    theme.badgeF=rgb(75,95,115)
    theme.badgeG=rgb(79,86,111)
    for _,grade in ipairs({"A","B","C","D","E","F","G"}) do
        theme["rank"..grade]=theme.routeInk
        theme["dayrank"..grade]=theme.routeInk
        theme["daybadge"..grade]=theme["badge"..grade]
    end
end

function M.statusRole(badge)
    local kind=badge and badge.kind
    if not kind or kind=="missing" then return "quiet" end
    return kind=="full" and "green" or kind
end

function M.new(ui,label,panel,theme)
    local self={portrait=portraits.page(U),label=label,surface=panel}
    function self.strong(t)
        -- Do not replace localized composite fonts with the engine fallback.
        pcall(function()
            local font=t.w.Font
            local family=U.obj("/Engine/EngineFonts/Roboto.Roboto")
            if family and (font.FontObject==family or font.FontObject:GetAddress()==family:GetAddress()) then
                font.TypefaceFontName=FName("Bold")
                t.w:SetFont(font)
            end
        end)
        return t
    end
    function self.glyph(name,size,role,owner)
        if not name then return end
        local t=skin.glyph(ui.pc,name)
        if not t then return end
        local ok,frame=pcall(function()
            local image=U.construct("Image")
            image:SetBrushFromTexture(t,false)
            if role and theme[role] then image:SetColorAndOpacity(theme[role]) end
            local box=U.sized(image,size,size)
            box:SetVisibility(U.HIT_TEST_INVISIBLE)
            if owner then owner.glyphImage=image end
            return box
        end)
        if ok then return frame end
    end
    function self.outline(b,role,alpha)
        pcall(function()
            local brush=b.Background
            local ink=theme[role]
            brush.OutlineSettings.Width=.75
            brush.OutlineSettings.Color={SpecifiedColor={R=ink.R,G=ink.G,B=ink.B,A=alpha or .36},ColorUseRule=0}
            b:SetBrush(brush)
        end)
        return b
    end
    function self.key(text,warm)
        local tint=warm and "ink" or "sky"
        local key=self.outline(panel(warm and "dayaction" or "keycap",6,2,5),tint,.4)
        key:SetContent(self.strong(label(text,10,tint,true)).w)
        return key
    end
    -- A single button owns its text, key well and line art. Neither the
    -- decorations nor the native images can intercept a press or release.
    function self.decorate(b,o)
        local tint=o.tint or "sky"
        local icon=self.glyph(o.glyph,o.iconSize or 15,o.iconTint or tint,b)
        local tail=self.glyph(o.after,o.iconSize or 14,tint)
        local line=U.construct("HorizontalBox")
        -- Let long translations scale inside the button as a single unit.
        -- The key, icon and caption keep their spacing and full hit target.
        local fit=U.construct("ScaleBox")
        fit:SetStretch(2)
        pcall(function() fit:SetStretchDirection(1) end)
        local slot=b.w:SetContent(fit)
        fit:SetContent(line)
        pcall(function() slot:SetHorizontalAlignment(0) end)
        U.spacer(line)
        if o.key then U.pad(U.vcenter(line:AddChildToHorizontalBox(self.key(o.key,tint=="ink"))),0,0,6,0) end
        if icon then U.pad(U.vcenter(line:AddChildToHorizontalBox(icon)),0,0,o.iconOnly and 0 or 6,0) end
        if o.strong then self.strong(b.label) end
        U.vcenter(line:AddChildToHorizontalBox(b.label.w))
        if icon and o.iconOnly then b.label.w:SetVisibility(U.COLLAPSED)
        elseif o.iconOnly and o.glyph=="x" then U.setText(b.label,"×") end
        if tail then U.pad(U.vcenter(line:AddChildToHorizontalBox(tail)),5,0,0,0) end
        U.spacer(line)
    end
    function self.card(role,x,y,radius)
        local b=panel(role=="cream" and "daycard" or "surface",x,y,radius)
        skin.section(ui.pc,b,role)
        return b
    end
    function self.crest()
        return portraits.image(U,skin.crest(ui.pc),43,34)
    end
    -- Both team buttons and individual comparisons use these marks. Keep
    -- the original portrait dimensions, and let the button own every hit.
    function self.badged(portrait,badge,size)
        if not badge or badge.kind=="missing" then return portrait end
        local ok,stack=pcall(function()
            local layer=U.construct("Overlay")
            local face=layer:AddChildToOverlay(portrait)
            face:SetHorizontalAlignment(2)
            face:SetVerticalAlignment(2)
            local function corner(alignment,glyph,fallback,tint)
                local side=size>=38 and 16 or size>=24 and 11 or 10
                local tile=panel("badgeInk",0,0,4)
                local image=glyph and self.glyph(glyph,side,tint)
                if not image then
                    image=U.construct("ScaleBox")
                    image:SetStretch(2)
                    pcall(function() image:SetStretchDirection(1) end)
                    image:SetContent(label(fallback,side>=16 and 11 or 9,tint,true).w)
                end
                tile:SetContent(image)
                local mark=layer:AddChildToOverlay(U.sized(tile,side,side))
                mark:SetHorizontalAlignment(alignment)
                mark:SetVerticalAlignment(alignment)
            end
            if badge.kind=="owned" then corner(1,"plus","+","sky")
            else corner(1,"tick","✓",badge.kind=="full" and "ok" or "warn") end
            if badge.gear=="match" then corner(3,"gem","◆","gold")
            elseif badge.gear=="wrong" then corner(3,"x","×","warn")
            elseif badge.gear~="empty" then corner(3,nil,"?","title") end
            layer:SetVisibility(U.HIT_TEST_INVISIBLE)
            return layer
        end)
        return ok and stack or portrait
    end
    -- Native monster art ends at the texture bounds. Inset it into a single
    -- tile without increasing the row's height. Route nodes and offspring
    -- cards already have a rim and use self.portrait directly.
    function self.medallion(kind,size,badge)
        local pad=math.max(2,math.floor(size*.065))
        local image=self.portrait(kind,size-2*pad)
        if not image and not badge then return end
        image=image or self.glyph("shield",size-2*pad,"sky") or U.sized(U.construct("Spacer"),size-2*pad,size-2*pad)
        local role=badge and M.statusRole(badge) or "routeNode"
        local frame=self.outline(panel(role,pad,pad,math.floor(size*.2)),"sky",.52)
        local inset=frame:SetContent(image)
        U.pad(inset,pad,pad,pad,pad)
        frame:SetVisibility(U.HIT_TEST_INVISIBLE)
        -- Keep the texture square even if the native border slot supplies
        -- different horizontal and vertical margins when it is attached.
        local tile=U.sized(frame,size,size)
        tile:SetVisibility(U.HIT_TEST_INVISIBLE)
        return self.badged(tile,badge,size)
    end
    function self.icon(parent,kind,size,pad,badge)
        local w=self.medallion(kind,size,badge)
        if w then U.pad(U.vcenter(parent:AddChildToHorizontalBox(w)),0,0,pad or 7,0) end
        return w
    end
    function self.details(light)
        local function role(key)
            key=key or "text"
            return light and (theme["day"..key] and "day"..key or "daytext") or key
        end
        return {
            portrait=self.portrait,light=light,strong=self.strong,
            color=function(key) return theme[role(key)] end,
            glyph=function(name,size,color,owner) return self.glyph(name,size,role(color),owner) end,
            label=function(value,size,color,center) return label(value,size,role(color),center) end,
            surface=function(color,x,y,radius) return panel(role(color),x,y,radius or 0) end
        }
    end
    function self.tag(line,text,color,bg,mark,constrain,width)
        local chip=panel(bg,mark and 7 or 5,mark and 3 or 1,5)
        local inner=U.construct("HorizontalBox")
        chip:SetContent(inner)
        local glyph=self.glyph(mark,12,color)
        if glyph then U.pad(U.vcenter(inner:AddChildToHorizontalBox(glyph)),0,0,4,0) end
        if mark then self.outline(chip,color,.32) end
        local name=self.strong(label(text,11,color,true)).w
        if width then
            local fit=U.construct("ScaleBox")
            fit:SetStretch(2)
            pcall(function() fit:SetStretchDirection(1) end)
            fit:SetContent(name)
            name=U.sized(fit,width,17)
        end
        local nameSlot=U.vcenter(inner:AddChildToHorizontalBox(name))
        local chipSlot=U.vcenter(line:AddChildToHorizontalBox(chip))
        if constrain then
            U.fill(nameSlot)
            U.fill(chipSlot)
            pcall(function() name:SetTextOverflowPolicy(1) end)
        end
        U.pad(chipSlot,3,0,3,0)
    end
    return self
end

-- Place portraits inside the existing button. Decorative children are never
-- independent hit targets. The original label is retained for focus painting.
function M.reserveRow(ui,b,r,label)
    local row=U.construct("HorizontalBox")
    local slot=b.w:SetContent(row)
    U.pad(slot,4,0,4,0)
    pcall(function() slot:SetHorizontalAlignment(0) end)
    if not ui.art.icon(row,r.portraitKind,39,8) then
        U.pad(U.vcenter(row:AddChildToHorizontalBox(U.sized(U.construct("Spacer"),39,39))),0,0,8,0)
    end
    local info=U.construct("VerticalBox")
    U.fill(U.vcenter(row:AddChildToHorizontalBox(info)))
    local header=U.construct("HorizontalBox")
    info:AddChildToVerticalBox(header)
    U.setText(b.label,r.label)
    pcall(function() b.label.w:SetTextOverflowPolicy(1) end)
    local name=U.construct("SizeBox")
    name:SetContent(ui.art.strong(b.label).w)
    name:SetMaxDesiredWidth(math.max(110,166+(ui.width-920)*.35))
    U.vcenter(header:AddChildToHorizontalBox(name))
    if r.reserveGrade then ui.art.tag(header,r.reserveGrade,"title","badge"..r.reserveGrade) end
    if r.plus then U.vcenter(header:AddChildToHorizontalBox(label("+"..r.plus,12,"hint").w)) end
    local origin=r.reserveOrigin and r.reserveOrigin.." · " or ""
    info:AddChildToVerticalBox(label(origin.."#"..r.id.."   ·   Lv. "..r.level,11,"hint").w)
    local holder=U.construct("SizeBox")
    holder:SetMaxDesiredWidth(math.max(120,ui.width*.16))
    local tag=U.construct("HorizontalBox")
    holder:SetContent(tag)
    ui.art.tag(tag,r.reserveTarget,"gold","tagGold","lock",true)
    U.vcenter(row:AddChildToHorizontalBox(holder))
    local arrow=ui.art.glyph("right",13,"hint")
    if arrow then U.pad(U.vcenter(row:AddChildToHorizontalBox(arrow)),6,0,5,0) end
end

-- The header and all rows share one grid, regardless of locale and count.
function M.talentGrid(width)
    local step=width>=900 and 30 or 26
    local count=width>=900 and 60 or 50
    return {sp=width>=900 and 46 or 0,owned=width>=900 and 62 or 52,
        step=step,count=count,group=step*2+count+6}
end

function M.row(ui,b,r,twoLines,label)
    local pair=r.name and r.parents and r.grade
    local size=twoLines and 38 or 26
    local image
    if ui.state.model.screen=="goals" then
        image=ui.art.glyph(require("offspring_card").iconName(r.id),23)
        size=23
    elseif r.portraitKind or pair then
        image=ui.art.medallion(r.portraitKind,size,ui.state.model.screen=="completed" and r.teamStatus or nil)
    else size=nil end
    if not size and not twoLines then return end
    if size and not image then image=U.sized(U.construct("Spacer"),size,size) end
    local strip=U.construct("HorizontalBox")
    local slot=b.w:SetContent(strip)
    U.pad(slot,4,0,4,0)
    pcall(function() strip:SetClipping(1) end)
    pcall(function() slot:SetHorizontalAlignment(0) end)
    if image then U.pad(U.vcenter(strip:AddChildToHorizontalBox(image)),5,0,0,0) end
    local stack=U.construct("VerticalBox")
    pcall(function() stack:SetClipping(1) end)
    U.pad(U.fill(U.vcenter(strip:AddChildToHorizontalBox(stack))),6,0,4,0)
    if pair then
        local heading=U.construct("HorizontalBox")
        stack:AddChildToVerticalBox(heading)
        U.setText(b.label,r.name)
        ui.art.strong(b.label)
        local name=U.construct("SizeBox")
        name:SetContent(b.label.w)
        pcall(function() name:SetClipping(1) end)
        pcall(function() b.label.w:SetTextOverflowPolicy(1) end)
        local dual=r.newEntry and (r.material or r.finalGoal or r.routeBadge) and ui.width>=1010
        name:SetMaxDesiredWidth(math.max(77,(ui.width-920)*.5+(dual and 95 or 159)))
        U.vcenter(heading:AddChildToHorizontalBox(name))
        local bg=("badge"..r.grade)
        ui.art.tag(heading,r.grade,"title",r.grade:match("^[A-GSX]$") and bg or "off")
        if r.plus then U.vcenter(heading:AddChildToHorizontalBox(label("+"..r.plus,12,"hint").w)) end
    else
        pcall(function() b.label.w:SetJustification(0) end)
        pcall(function() b.label.w:SetTextOverflowPolicy(1) end)
        stack:AddChildToVerticalBox(b.label.w)
        if ui.state.model.screen=="completed" and r.member then
            -- Keep level and identity in the same columns for both lists.
            local function column(value,width,role)
                local text=label(value,12,role)
                pcall(function() text.w:SetJustification(2) end)
                local fit=U.construct("ScaleBox")
                fit:SetStretch(2)
                pcall(function() fit:SetStretchDirection(1) end)
                local slot=fit:SetContent(text.w)
                pcall(function() slot:SetHorizontalAlignment(2) end)
                U.pad(U.vcenter(strip:AddChildToHorizontalBox(U.sized(fit,width,22))),0,0,8,0)
            end
            column("Lv."..(r.member.level or "–"),54,"sky")
            if r.reworkLabel then column(r.reworkLabel,ui.width<840 and 62 or 76,"gold") end
            if not r.reworkLabel or ui.width>=960 then column("#"..r.id,ui.width<840 and 62 or 76,"hint") end
        elseif ui.state.model.inlineQuotas then
            local grid=ui.talentGrid
            local function number(n,width,role)
                local value=label(tostring(n),13,role,true)
                local fit=U.construct("ScaleBox")
                fit:SetStretch(2)
                pcall(function() fit:SetStretchDirection(1) end)
                fit:SetContent(value.w)
                U.vcenter(strip:AddChildToHorizontalBox(U.sized(fit,width,22)))
            end
            if grid.sp>0 then number(r.cap or "",grid.sp,"hint") end
            number(r.held,grid.owned,r.held>0 and "accent" or "hint")
        end
    end
    if twoLines then
        local goal=r.routeFor or (ui.state.facet=="monsterRoute" and r.material and r.targetName)
        local sub=label(goal and (goal.." · "..r.parents) or r.parents,11,"hint").w
        pcall(function() sub:SetTextOverflowPolicy(1) end)
        stack:AddChildToVerticalBox(sub)
    end
    if pair and ui.width>=870 then
        local add=ui.art.tag
        local dual=r.newEntry and (r.material or r.finalGoal or r.routeBadge) and ui.width>=1010
            and (require("synth_locale").current():match("^zh") or ui.width>=1280)
        if dual then add(strip,tr("新图鉴","New entry"),"accent","tagTeal","book") end
        if r.material or r.finalGoal then
            add(strip,r.finalGoal and tr("目标","Goal") or tr("路线材料","Ingredient"),"rankX","tagGold",r.finalGoal and "target" or "path")
        elseif r.routeBadge then add(strip,r.routeBadge,"accent","tagTeal","lock")
        elseif r.newEntry then add(strip,tr("新图鉴","New entry"),"accent","tagTeal","book")
        elseif r.evolved then add(strip,tr("进化","Evolution"),"rankS","tagViolet","evo")
        elseif ui.width>=960 then add(strip,tr("普通","Standard"),"sky","tagPlain","pair") end
        local arrow=ui.art.glyph("right",13,"hint")
        if arrow then U.pad(U.vcenter(strip:AddChildToHorizontalBox(arrow)),6,0,5,0) end
    end
end

return M
