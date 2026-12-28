' ui.brs: the android tv app's look, in scenegraph nodes.
'
' android draws the tv ui at 2 px per dp on a 1920x1080 frame (the shield
' is density 320), the same frame a roku fhd channel draws: every size here
' is dp x 2 and sp x 2, straight from the compose source. assets come from
' tools/make_assets.py: roboto (android's own static build), the material
' icons android uses, rounded 9-patches, artwork masks, android's gradient
' stops.

' a roboto Font node at an android sp size. weight: regular, medium,
' semibold, bold, extrabold (android 11's static roboto has no 600 or 800:
' it draws 600 as bold and 800 as black, and so does this)
function uiFont(sp as float, weight as string) as object
    f = CreateObject("roSGNode", "Font")
    f.uri = "pkg:/fonts/Roboto-" + uiWeightFile(weight) + ".ttf"
    f.size = int(sp * 2 + 0.5)
    return f
end function

function uiWeightFile(weight as string) as string
    w = lcase(weight)
    if w = "medium" then return "Medium"
    if w = "semibold" or w = "bold" then return "Bold"
    if w = "extrabold" or w = "black" then return "Black"
    return "Regular"
end function

' a Label: x, y, w, h in px; sp and weight as compose writes them. the box
' is at least one line of the font tall (a label shorter than its line
' draws nothing on a real roku)
function uiLabel(text as string, x as integer, y as integer, w as integer, h as integer, sp as float, weight as string, color as string, align as string) as object
    lbl = CreateObject("roSGNode", "Label")
    lbl.font = uiFont(sp, weight)
    lbl.text = text
    lbl.translation = [x, y]
    lbl.width = w
    minH = int(sp * 2 * 1.2 + 0.5)
    if h < minH then h = minH
    lbl.height = h
    lbl.color = color
    lbl.horizAlign = align
    lbl.vertAlign = "center"
    lbl.wrap = false
    return lbl
end function

' a wrapping block of text: maxLines lines at lineHeight sp, with an
' ellipsis on the last
function uiParagraph(text as string, x as integer, y as integer, w as integer, sp as float, lineHeightSp as float, maxLines as integer, weight as string, color as string) as object
    lbl = CreateObject("roSGNode", "Label")
    lbl.font = uiFont(sp, weight)
    lbl.text = text
    lbl.translation = [x, y]
    lbl.width = w
    lbl.wrap = true
    lbl.maxLines = maxLines
    lbl.lineSpacing = int((lineHeightSp - sp * 1.17) * 2 + 0.5)
    if lbl.lineSpacing < 0 then lbl.lineSpacing = 0
    lbl.color = color
    lbl.horizAlign = "left"
    lbl.vertAlign = "top"
    lbl.ellipsizeOnBoundary = true
    return lbl
end function

' how wide text draws, in px (for chips and pills that hug their text)
function uiTextWidth(text as string, sp as float, weight as string) as integer
    if m.uiMeasure = invalid
        m.uiMeasure = CreateObject("roSGNode", "Label")
    end if
    ' our font has no star: the roku draws one of its own, and measures it at
    ' half its width. "★ 6.3" ran into the box behind it
    star = "★"
    plain = text.Replace(star, "")
    m.uiMeasure.font = uiFont(sp, weight)
    m.uiMeasure.text = plain
    m.uiMeasure.wrap = false
    m.uiMeasure.width = 0
    m.uiMeasure.height = 0
    r = m.uiMeasure.boundingRect()
    return int(r.width + 0.5) + int((len(text) - len(plain)) / len(star) * sp * 2.1)
end function

' a material icon (pkg:/images/icons, white) tinted with color, size px
' square
function uiIcon(name as string, x as integer, y as integer, size as integer, color as string) as object
    p = CreateObject("roSGNode", "Poster")
    p.uri = "pkg:/images/icons/" + name + ".png"
    p.translation = [x, y]
    p.width = size
    p.height = size
    p.loadWidth = 96
    p.loadHeight = 96
    uiTint(p, color)
    return p
end function

' white assets take a colour: blendColor carries the rgb, opacity the alpha
sub uiTint(node as object, color as string)
    c = color
    if left(c, 2) <> "0x" and left(c, 2) <> "0X" then c = "0x" + c
    hex = mid(c, 3)
    if len(hex) = 6 then hex = hex + "FF"
    node.blendColor = "0x" + left(hex, 6) + "FF"
    node.opacity = val(right(hex, 2), 16) / 255.0
end sub

' the generated radii (px). a 9-patch needs room for both corners, so the
' radius is clamped to half the shorter side
function uiRadius(r as integer, w as integer, h as integer) as integer
    avail = [8, 12, 16, 20, 22, 24, 28, 32, 36, 40, 44, 48, 56, 64, 80, 96]
    limit = w
    if h < limit then limit = h
    limit = int(limit / 2)
    want = r
    if want > limit then want = limit
    best = 8
    for each a in avail
        if a <= want then best = a
    end for
    if want < 8 then return 0
    return best
end function

' a filled rounded rect, radius px (a pill: radius = h / 2)
function uiRound(x as integer, y as integer, w as integer, h as integer, radius as integer, color as string) as object
    r = uiRadius(radius, w, h)
    if r = 0
        rect = CreateObject("roSGNode", "Rectangle")
        rect.translation = [x, y]
        rect.width = w
        rect.height = h
        rect.color = color
        return rect
    end if
    p = CreateObject("roSGNode", "Poster")
    p.uri = "pkg:/images/ui/r" + r.toStr() + ".9.png"
    p.translation = [x, y]
    p.width = w
    p.height = h
    uiTint(p, color)
    return p
end function

' a rounded outline t px thick (t: 2 to 6), drawn on the box
function uiRing(x as integer, y as integer, w as integer, h as integer, radius as integer, t as integer, color as string) as object
    r = uiRadius(radius, w, h)
    if r = 0 then r = 8
    tt = 2
    for each a in [2, 3, 4, 5, 6]
        if a <= t then tt = a
    end for
    p = CreateObject("roSGNode", "Poster")
    p.uri = "pkg:/images/ui/ring" + r.toStr() + "_" + tt.toStr() + ".9.png"
    p.translation = [x, y]
    p.width = w
    p.height = h
    uiTint(p, color)
    return p
end function

' artwork with rounded corners: a MaskGroup when a mask for this size was
' generated, else square corners. returns { group, poster }
' Roku MaskGroup takes maskSize in the device's ui pixels, not the
' fhd manifest's: a 720p-ui device (Boulder's 4-series tv) scales the
' app by 2/3 but not the mask, so it needs size * 2/3; a 1080p-ui
' device (the streaming stick 4k) needs the size as it is. A mask
' smaller than its art repeats its edge rows, which drew bars out of
' every avatar on the stick when 2/3 was used everywhere.
function uiMaskDim(n as integer) as integer
    if m.uiMaskUiH = invalid
        h = 1080
        res = CreateObject("roDeviceInfo").GetUIResolution()
        if res <> invalid and res.DoesExist("height") and res.height > 0 then h = res.height
        m.uiMaskUiH = h
    end if
    return (n * m.uiMaskUiH) \ 1080
end function

function uiArt(url as string, x as integer, y as integer, w as integer, h as integer, radius as integer, placeholder as string) as object
    g = CreateObject("roSGNode", "MaskGroup")
    maskUri = "pkg:/images/ui/mask_" + w.toStr() + "x" + h.toStr() + "_r" + radius.toStr() + ".png"
    if uiHasMask(w, h, radius)
        g.maskUri = maskUri
        ' maskSize is in the device's own ui pixels (uiMaskDim)
        g.maskSize = [uiMaskDim(w), uiMaskDim(h)]
        ' 0.99, not 1.0: at exactly 1.0 the masked group is
        ' composited directly and Boulder's TV paints the mask's
        ' bounding square black behind the rounded art; below 1.0
        ' it renders through a buffer and the corners come out
        ' clear. Same fix the gate tiles needed (57f4f81, be00842).
        g.opacity = 0.99
    end if
    g.translation = [x, y]
    if placeholder <> ""
        bg = CreateObject("roSGNode", "Rectangle")
        bg.width = w
        bg.height = h
        bg.color = placeholder
        g.appendChild(bg)
    end if
    p = CreateObject("roSGNode", "Poster")
    p.width = w
    p.height = h
    p.loadWidth = w
    p.loadHeight = h
    p.loadDisplayMode = "scaleToZoom"
    rkArt(p, url)
    g.appendChild(p)
    return { group: g, poster: p }
end function

function uiHasMask(w as integer, h as integer, r as integer) as boolean
    if m.uiMasks = invalid
        m.uiMasks = {}
        for each s in uiMaskList()
            m.uiMasks[s] = true
        end for
    end if
    return m.uiMasks.DoesExist(w.toStr() + "x" + h.toStr() + "_r" + r.toStr())
end function

' a gradient image stretched over a box, tinted (name: grad_h, grad_v,
' grad_v_ease, grad_h_ease, grad_spot_h, grad_spot_v_black, grad_spot_v_amb)
function uiGradient(name as string, x as integer, y as integer, w as integer, h as integer, color as string) as object
    p = CreateObject("roSGNode", "Poster")
    p.uri = "pkg:/images/ui/" + name + ".png"
    p.translation = [x, y]
    p.width = w
    p.height = h
    p.loadDisplayMode = "scaleToFill"
    uiTint(p, color)
    return p
end function

' the round "more" button at the end of a song's row, a focus stop of its own
function uiDots(g as object, x as integer, y as integer, color as string) as object
    bg = uiRound(x, y, 48, 48, 24, "0x00000000")
    g.appendChild(bg)
    icon = uiIcon("more_horiz", x + 8, y + 8, 32, color)
    g.appendChild(icon)
    return { bg: bg, icon: icon, rest: color }
end function

' lit: the row itself has the focus. on: this button does
sub uiDotsStyle(d as dynamic, lit as boolean, on as boolean, ink as string)
    if d = invalid then return
    if on then uiTint(d.bg, "0xFFFFFFFF") else uiTint(d.bg, "0x00000000")
    if lit or on then uiTint(d.icon, ink) else uiTint(d.icon, d.rest)
end sub

function uiRect(x as integer, y as integer, w as integer, h as integer, color as string) as object
    r = CreateObject("roSGNode", "Rectangle")
    r.translation = [x, y]
    r.width = w
    r.height = h
    r.color = color
    return r
end function

function uiGroup(x as integer, y as integer) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [x, y]
    return g
end function
