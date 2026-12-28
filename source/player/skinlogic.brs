' skinlogic.brs: how now playing looks, by skin.
'
' a skin is a small file of names and colours (soulsync, webui
' src/routes/player/-skins/skin.ts): the web player, the phone and the tv read
' the same one. here is what a roku makes of it: its colours with the song's
' own two filled in, where every picture of the stage goes, and how the moving
' ones move. the pictures are cut from the web player's drawings by
' tools/skins (images/skins/pieces.json says where each one belongs).
'
' nothing here touches a node. SkinStage.brs does what this says.

' the stages a roku can draw. the whole players (desktop, pocket, rack) are
' their own screens, not here yet: such a skin isn't offered
function skStages() as object
    return ["cover", "poster", "polaroid", "vinyl", "cassette", "reel", "disc", "meters", "tuner", "orbit", "type", "globe"]
end function

function skHas(list as object, one as string) as boolean
    for each s in list
        if s = one then return true
    end for
    return false
end function

' ---------------------------------------------------------------- colours
' a colour is [red, green, blue, solid]: 0 to 255, and 0 to 1

function skWhite() as object
    return [255, 255, 255, 1.0]
end function

function skBlack() as object
    return [0, 0, 0, 1.0]
end function

' soulsync's own two, for a song without a cover
function skOurs() as object
    return { main: [108, 92, 231, 1.0], accent: [34, 211, 238, 1.0] }
end function

function skClamp(v as float, low as float, high as float) as float
    if v < low then return low
    if v > high then return high
    return v
end function

function skMix(a as object, b as object, k as float) as object
    out = []
    for i = 0 to 2
        out.Push(int(a[i] + (b[i] - a[i]) * k + 0.5))
    end for
    out.Push(a[3])
    return out
end function

function skAlpha(c as object, a as float) as object
    return [c[0], c[1], c[2], a]
end function

' c as it looks over ground: nothing shines through any more. a piece is drawn
' in layers that count on solid colours
function skOver(c as object, ground as object) as object
    if c[3] >= 1.0 then return c
    return skAlpha(skMix(ground, c, c[3]), 1.0)
end function

function skHex2(v as integer) as string
    if v < 0 then v = 0
    if v > 255 then v = 255
    digits = "0123456789ABCDEF"
    return mid(digits, (v \ 16) + 1, 1) + mid(digits, (v mod 16) + 1, 1)
end function

function skHex(c as object) as string
    return "0x" + skHex2(c[0]) + skHex2(c[1]) + skHex2(c[2]) + skHex2(int(c[3] * 255.0 + 0.5))
end function

' the same for a bitmap, which wants a number
function skInt(c as object) as integer
    return (c[0] << 24) + (c[1] << 16) + (c[2] << 8) + int(c[3] * 255.0 + 0.5)
end function

' "#1B1B1F", "$main" or "$accent", then any of *0.4 (towards black), +0.4
' (towards white), @0.6 (see-through). invalid when it isn't written right
function skColorBits(text as string) as object
    if m.skShape = invalid then m.skShape = CreateObject("roRegex", "^(#[0-9a-fA-F]{6}|\$main|\$accent)((?:[*+@](?:0(?:\.[0-9]+)?|1(?:\.0+)?|\.[0-9]+))*)$", "")
    hit = m.skShape.Match(text)
    if hit.Count() < 2 then return invalid
    rest = ""
    if hit.Count() > 2 then rest = hit[2]
    ops = []
    i = 1
    while i <= len(rest)
        how = mid(rest, i, 1)
        n = ""
        i = i + 1
        while i <= len(rest) and instr(1, "*+@", mid(rest, i, 1)) = 0
            n = n + mid(rest, i, 1)
            i = i + 1
        end while
        ops.Push({ how: how, k: skClamp(val(n), 0.0, 1.0) })
    end while
    return { base: hit[1], ops: ops }
end function

function skRead(text as dynamic, cover as object) as object
    if text = invalid then return skWhite()
    bits = skColorBits(text)
    if bits = invalid then return skWhite()
    if bits.base = "$main"
        c = cover.main
    else if bits.base = "$accent"
        c = cover.accent
    else
        c = [val(mid(bits.base, 2, 2), 16), val(mid(bits.base, 4, 2), 16), val(mid(bits.base, 6, 2), 16), 1.0]
    end if
    for each op in bits.ops
        if op.how = "*"
            c = skMix(c, skBlack(), 1.0 - op.k)
        else if op.how = "+"
            c = skMix(c, skWhite(), op.k)
        else
            c = skAlpha(c, op.k)
        end if
    end for
    return c
end function

function skLinear(v as float) as float
    x = v / 255.0
    if x <= 0.03928 then return x / 12.92
    return ((x + 0.055) / 1.055) ^ 2.4
end function

' how light it is to an eye, 0 to 1
function skLuminance(c as object) as float
    return 0.2126 * skLinear(c[0]) + 0.7152 * skLinear(c[1]) + 0.0722 * skLinear(c[2])
end function

' 1 (the same) to 21 (black on white)
function skContrast(a as object, b as object) as float
    x = skLuminance(a)
    y = skLuminance(b)
    if x < y then return (y + 0.05) / (x + 0.05)
    return (x + 0.05) / (y + 0.05)
end function

' ink when it can be read on ground, else with as much black or white in it as
' that takes. a cover's colours are anything, so no skin can promise it
function skReadable(ink as object, ground as object, least as float) as object
    if skContrast(ink, ground) >= least then return ink
    toward = skBlack()
    if skContrast(skWhite(), ground) >= skContrast(skBlack(), ground) then toward = skWhite()
    for k = 1 to 10
        c = skMix(ink, toward, k / 10.0)
        if skContrast(c, ground) >= least then return c
    end for
    return skMix(ink, toward, 1.0)
end function

' ------------------------------------------------------- the cover's two colours

function skHue(r as float, g as float, b as float) as float
    top = r
    if g > top then top = g
    if b > top then top = b
    low = r
    if g < low then low = g
    if b < low then low = b
    d = top - low
    if d < 12 then return -1.0
    if top = r
        h = (g - b) / d
    else if top = g
        h = (b - r) / d + 2
    else
        h = (r - g) / d + 4
    end if
    h = h * 60
    if h < 0 then h = h + 360
    return h
end function

function skByte(v as float) as integer
    if v < 0 then return 0
    if v > 255 then return 255
    return int(v + 0.5)
end function

' a bit livelier, and never too dark to glow
function skPunch(c as object) as object
    top = skClamp(c[0], c[1], 255)
    if c[2] > top then top = c[2]
    low = skClamp(c[0], 0, c[1])
    if c[2] < low then low = c[2]
    if top = low then return [c[0], c[1], c[2], 1.0]
    middle = (top + low) / 2.0
    out = []
    bright = 0.0
    for i = 0 to 2
        v = int(middle + (c[i] - middle) * 1.3 + 0.5)
        out.Push(v)
        bright = bright + v / 3.0
    end for
    lift = 1.0
    if bright < 1 then bright = 1.0
    if bright < 70 then lift = 70.0 / bright
    return [skByte(out[0] * lift), skByte(out[1] * lift), skByte(out[2] * lift), 1.0]
end function

' the strongest lively colour of a small cover, and a second one that is
' clearly another. px: red, green, blue, solid for every pixel (a byte array).
' invalid when it's all black, white or empty
' px: r, g, b, a over black. the fourth is left alone: a roku says 0 there for
' a picture that has no see-through parts
function skCoverColors(px as object) as object
    bins = {}
    for i = 0 to px.Count() - 4 step 16
        r = px[i]
        g = px[i + 1]
        b = px[i + 2]
        sum = r + g + b
        if sum > 0
            ' next to black and next to white say nothing
            if sum >= 72 and sum <= 720
                top = r
                if g > top then top = g
                if b > top then top = b
                low = r
                if g < low then low = g
                if b < low then low = b
                sat = 0.0
                if top > 0 then sat = (top - low) / top
                key = ((r \ 16) * 256 + (g \ 16) * 16 + b \ 16).toStr()
                bin = bins[key]
                if bin = invalid
                    bins[key] = { r: r, g: g, b: b, n: 1, w: 0.15 + sat * sat, at: i }
                else
                    bin.r = bin.r + r
                    bin.g = bin.g + g
                    bin.b = bin.b + b
                    bin.n = bin.n + 1
                    bin.w = bin.w + 0.15 + sat * sat
                end if
            end if
        end if
    end for
    best = invalid
    for each key in bins
        bin = bins[key]
        if best = invalid
            best = bin
        else if bin.w > best.w or (bin.w = best.w and bin.at < best.at)
            best = bin
        end if
    end for
    if best = invalid then return invalid
    first = [best.r / best.n, best.g / best.n, best.b / best.n]
    h0 = skHue(first[0], first[1], first[2])
    pick = invalid
    for each key in bins
        bin = bins[key]
        if bin.at <> best.at and bin.w >= best.w * 0.12
            h = skHue(bin.r / bin.n, bin.g / bin.n, bin.b / bin.n)
            if h >= 0 and h0 >= 0
                dh = abs(h - h0)
                if 360 - dh < dh then dh = 360 - dh
                if dh >= 40
                    if pick = invalid
                        pick = bin
                    else if bin.w > pick.w or (bin.w = pick.w and bin.at < pick.at)
                        pick = bin
                    end if
                end if
            end if
        end if
    end for
    if pick <> invalid
        second = [int(pick.r / pick.n + 0.5), int(pick.g / pick.n + 0.5), int(pick.b / pick.n + 0.5)]
    else
        ' a cover of one colour: its neighbour, 35 degrees on, a little lighter
        co = 0.8191520
        k = (1.0 - co) / 3.0
        q = 0.5773503 * 0.5735764
        second = [
            skByte((first[0] * (co + k) + first[1] * (k - q) + first[2] * (k + q)) * 1.12 + 10),
            skByte((first[0] * (k + q) + first[1] * (co + k) + first[2] * (k - q)) * 1.12 + 10),
            skByte((first[0] * (k - q) + first[1] * (k + q) + first[2] * (co + k)) * 1.12 + 10)
        ]
    end if
    return { main: skPunch([int(first[0] + 0.5), int(first[1] + 0.5), int(first[2] + 0.5)]), accent: skPunch(second) }
end function

' --------------------------------------------------------------- the skin file

function skText(raw as object, key as string, otherwise as string) as dynamic
    v = raw[key]
    if v = invalid then return otherwise
    if rkType(v) <> "String" and rkType(v) <> "roString" then return invalid
    return v
end function

' a skin from anything parsed, with what it leaves out filled in. invalid when
' it isn't one, or needs something this player doesn't know
function skTake(raw as dynamic) as object
    if rkType(raw) <> "roAssociativeArray" then return invalid
    s = { v: 1, corner: 22, parts: {} }
    defaults = { id: "", name: "", by: "SoulSync", stage: "cover", ink: "#FFFFFF", accent: "$main+0.25", seek: "wave", font: "sans" }
    for each key in defaults
        got = skText(raw, key, defaults[key])
        if got = invalid then return invalid
        s[key] = got
    end for
    if s.id = "" or s.name = "" then return invalid
    if raw.v <> invalid and skIntOr(raw.v, 99) > 1 then return invalid
    if raw.corner <> invalid then s.corner = skIntOr(raw.corner, 22)
    if s.corner < 0 then s.corner = 0
    if s.corner > 200 then s.corner = 200
    if not skHas(skStages(), s.stage) then return invalid
    if not skHas(["wave", "line", "dots", "ticks"], s.seek) then return invalid
    if not skHas(["sans", "condensed", "serif", "mono", "hand", "script"], s.font) then return invalid
    if skColorBits(s.ink) = invalid or skColorBits(s.accent) = invalid then return invalid
    if rkType(raw.parts) = "roAssociativeArray"
        for each key in raw.parts
            c = skText(raw.parts, key, "")
            if c = invalid then return invalid
            if skColorBits(c) = invalid then return invalid
            s.parts[key] = c
        end for
    end if
    back = { kind: "blur", colors: ["#07080E"], dim: 0.62, grain: false }
    b = raw.back
    if rkType(b) = "roAssociativeArray"
        kind = skText(b, "kind", "blur")
        if kind = invalid then return invalid
        if not skHas(["blur", "cover", "flat", "fade", "glow"], kind) then return invalid
        back.kind = kind
        if rkType(b.colors) = "roArray" and b.colors.Count() > 0
            back.colors = []
            for each c in b.colors
                if rkType(c) <> "String" and rkType(c) <> "roString" then return invalid
                if skColorBits(c) = invalid then return invalid
                back.colors.Push(c)
            end for
        end if
        if b.dim <> invalid then back.dim = skClamp(skFloatOr(b.dim, 0.62), 0.0, 1.0)
        if b.grain <> invalid then back.grain = (b.grain = true)
    end if
    s.back = back
    return s
end function

function skIntOr(v as dynamic, otherwise as integer) as integer
    t = rkType(v)
    if t = "Integer" or t = "Float" or t = "Double" or t = "LongInteger" then return int(v)
    return otherwise
end function

function skFloatOr(v as dynamic, otherwise as float) as float
    t = rkType(v)
    if t = "Integer" or t = "Float" or t = "Double" or t = "LongInteger" then return v * 1.0
    return otherwise
end function

' the ones of a list this player can show
function skShelf(raw as dynamic) as object
    out = []
    if rkType(raw) <> "roArray" then return out
    for each r in raw
        s = skTake(r)
        if s <> invalid then out.Push(s)
    end for
    return out
end function

function skFind(list as object, id as string) as object
    for each s in list
        if s.id = id then return s
    end for
    return invalid
end function

' the skin with the song's colours in it: what everything on the page is drawn in
function skLook(skin as object, cover as object) as object
    back = []
    for each c in skin.back.colors
        back.Push(skRead(c, cover))
    end for
    first = back[0]
    ground = first
    if skin.back.kind = "fade"
        ground = skMix(first, back[back.Count() - 1], 0.7)
    else if skin.back.kind = "glow" and back.Count() > 1
        ground = skMix(first, back[1], 0.25)
    end if
    ground = skAlpha(ground, 1.0)
    ink = skReadable(skRead(skin.ink, cover), ground, 7.0)
    accent = skRead(skin.accent, cover)
    return {
        skin: skin
        cover: cover
        back: back
        ground: ground
        ink: ink
        accent: skReadable(accent, ground, 3.0)
        bright: skReadable(accent, ground, 6.0)
        on_ink: skReadable(ground, ink, 4.5)
        light: skContrast(ground, skBlack()) > 10
    }
end function

' one of the app's own colours in the look: white, however see-through, is the
' ink, and the dark words on a white button are what can be read on it
function skInk(look as dynamic, color as string) as string
    if look = invalid then return color
    rgb = ucase(mid(color, 3, 6))
    if rgb = "FFFFFF" then return left(skHex(look.ink), 8) + mid(color, 9)
    if rgb = "14141C" then return skHex(look.on_ink)
    if rgb = "000000"
        if mid(color, 9) = "FF" then return skHex(look.on_ink)
        ' on paper the dark behind a button is a light grey
        if look.light then return skHex(skAlpha(look.ink, 0.08))
    end if
    return color
end function

' a part of the stage, solid over what's under it
function skPart(look as object, name as string, otherwise as string, under as object) as object
    text = look.skin.parts[name]
    if text = invalid then text = otherwise
    return skOver(skRead(text, look.cover), under)
end function

' the font a text is drawn with. the hand written ones only have latin letters
function skFontFile(font as string, text as string) as string
    if font = "sans" then return ""
    if font = "hand" or font = "script"
        for i = 1 to len(text)
            c = asc(mid(text, i, 1))
            ' past the latin letters, but not a dash or a quote
            if c > 383 and (c < 8192 or c > 8303) then return ""
        end for
    end if
    return "pkg:/fonts/Skin-" + font + ".ttf"
end function

' ------------------------------------------------------------ the sums of the decks

function skAcos(x as float) as float
    if x >= 1.0 then return 0.0
    if x <= -1.0 then return 3.1415927
    return 1.5707963 - atn(x / sqr(1.0 - x * x))
end function

' the arm's direction, clockwise from the right, with the needle over the
' groove that plays. a record is a circle of 1: the grooves go from 0.94 in to
' 0.42, the arm turns around 1.12, -0.92 and is 1.52 long
function skArmAt(radius as float) as float
    far = 1.4494136
    toMiddle = 2.4539567
    return toMiddle - skAcos((2.3104 + far * far - radius * radius) / (2.0 * 1.52 * far))
end function

function skGroove(at as float) as float
    return 0.94 - 0.52 * skClamp(at, 0.0, 1.0)
end function

function skArm(at as float) as float
    return skArmAt(skGroove(at))
end function

' beside the record
function skArmRest() as float
    return skArmAt(1.1)
end function

' how far the tape reaches on a reel that holds this share of it
function skWound(share as float, core as float, full as float) as float
    return sqr(core * core + (full * full - core * core) * skClamp(share, 0.0, 1.0))
end function

' a needle like a real meter's: a third of a second to get there, a hair too
' far, back. n is { at, speed }
sub skNeedle(n as object, target as float, seconds as float)
    left_ = skClamp(seconds, 0.0, 0.25)
    at = n.at
    speed = n.speed
    while left_ > 0.0
        dt = 0.004
        if left_ < dt then dt = left_
        speed = speed + (289.0 * (target - at) - 27.54 * speed) * dt
        at = at + speed * dt
        if at < 0.0 then at = 0.0
        if at > 1.04 then at = 1.04
        left_ = left_ - dt
    end while
    n.at = at
    n.speed = speed
end sub

' where a loudness (0 to 1, rms) puts it: 0 db at 71 % of the scale
function skVuPlace(rms as float) as float
    return skClamp(0.708 * rms / 0.2238721, 0.0, 1.0)
end function

' what moves, and how fast it goes now
function skMotion() as object
    st = { pace: 0.0, turned: 0.0, a: { at: 0.0, speed: 0.0 }, b: { at: 0.0, speed: 0.0 }, arm: skArmRest(), reel_a: 0.0, reel_b: 0.6, open: 0.0, bands: [], x: [], y: [], vx: [], vy: [], size: [], at: 0.0, off: true }
    for i = 0 to 23
        st.bands.Push(0.0)
    end for
    return st
end function

' the flakes in the globe: a circle of 1 around the middle
sub skSnow(st as object, count as integer)
    while st.x.Count() < count
        x = rnd(0) * 2.0 - 1.0
        y = rnd(0) * 2.0 - 1.0
        if x * x + y * y < 0.94
            st.x.Push(x)
            st.y.Push(y)
            st.vx.Push(0.0)
            st.vy.Push(0.0)
            st.size.Push(0.5 + rnd(0))
        end if
    end while
end sub

' a step of dt seconds. at: how far the song is, 0 to 1. level: how loud it is
' there, below 0 when nobody measured it. gear: skGear's speeds of this stage
sub skStep(st as object, stage as string, dt as float, playing as boolean, at as float, level as float, gear as object)
    want = 0.0
    fast = 2.4
    if playing
        want = 1.0
        fast = 3.2
    end if
    st.pace = st.pace + (want - st.pace) * skClamp(dt * fast, 0.0, 1.0)
    if abs(want - st.pace) < 0.004 then st.pace = want
    st.turned = st.turned + dt * st.pace
    st.at = at
    st.off = not playing
    st.open = st.open + dt
    loud = level
    if loud < 0.0 then loud = 0.6
    t = st.turned
    if gear.needles
        sway = 0.86 + 0.14 * sin(t * 7.3) * sin(t * 2.9)
        l = 0.0
        r = 0.0
        if playing
            l = skVuPlace(loud * 0.24 * sway)
            r = skVuPlace(loud * 0.24 * (1.72 - sway))
        end if
        skNeedle(st.a, l, dt)
        skNeedle(st.b, r, dt)
    end if
    if stage = "vinyl"
        goal = skArm(at)
        if not playing then goal = skArmRest()
        st.arm = st.arm + (goal - st.arm) * (1.0 - exp(-5.5 * dt))
        if abs(goal - st.arm) < 0.0004 then st.arm = goal
    else if stage = "cassette" or stage = "reel"
        st.reel_a = skTurn(st.reel_a + gear.tape / skWound(1.0 - at, gear.core, gear.full) * st.pace * dt)
        st.reel_b = skTurn(st.reel_b + gear.tape / skWound(at, gear.core, gear.full) * st.pace * dt)
    else if stage = "orbit"
        for i = 0 to st.bands.Count() - 1
            v = 0.5 + 0.5 * sin(t * 2.6 + i * 0.95) * sin(t * 1.7 + i * 0.41)
            goal = loud * (1.0 - i * 0.016) * (0.35 + v * 0.65) * st.pace
            fast = 5.0
            if goal > st.bands[i] then fast = 12.0
            st.bands[i] = st.bands[i] + (goal - st.bands[i]) * skClamp(dt * fast, 0.0, 1.0)
        end for
    else if stage = "globe"
        ' light flakes hang longer than heavy ones, and none falls straight
        beat = loud * 0.35 * st.pace
        drag = 1.0 - 1.6 * dt
        for i = 0 to st.x.Count() - 1
            vx = (st.vx[i] + (rnd(0) - 0.5) * 0.9 * dt) * drag
            vy = (st.vy[i] + (0.1 + 0.1 * st.size[i] + (rnd(0) - 0.5) * 0.9 - beat * rnd(0)) * dt) * drag
            x = st.x[i] + vx * dt
            y = st.y[i] + vy * dt
            r = sqr(x * x + y * y)
            if r > 0.97
                ' along the glass, not through it
                x = x * 0.97 / r
                y = y * 0.97 / r
                out = (vx * x + vy * y) / 0.9409
                if out > 0
                    vx = vx - out * x
                    vy = vy - out * y
                end if
            end if
            st.x[i] = x
            st.y[i] = y
            st.vx[i] = vx
            st.vy[i] = vy
        end for
    end if
end sub

function skTurn(a as float) as float
    if a > 6.2831853 then return a - 6.2831853
    return a
end function

' nothing moves any more: the clock can stop
function skAtRest(st as object, stage as string) as boolean
    if stage = "polaroid" then return st.open >= 4.2
    if st.pace > 0.0 or st.a.at > 0.002 or st.b.at > 0.002 then return false
    if stage = "vinyl" then return abs(st.arm - skArmRest()) < 0.001
    return true
end function

' the speeds of a stage. needles: it has some. every: seconds between two
' pictures, 0 when nothing on it moves by itself
function skGear(stage as string, places as object) as object
    g = { needles: false, every: 0.0, tape: 0.0, core: 1.0, full: 1.0 }
    if stage = "cassette"
        g = { needles: true, every: 0.05, tape: 104.0, core: places.tape.hub, full: places.tape.full }
    else if stage = "reel"
        g = { needles: true, every: 0.05, tape: 149.0, core: places.reel.core, full: places.reel.full }
    else if stage = "meters" or stage = "tuner"
        g.needles = true
        g.every = 0.05
    else if stage = "vinyl"
        g.every = 0.05
    else if stage = "orbit" or stage = "globe" or stage = "polaroid"
        g.every = 0.1
    end if
    return g
end function

' ---------------------------------------------------------------- the stage
'
' a stage is a list of things to put on the page, from the back to the front,
' in the cover's own box of 800 by 800:
'   pic    a picture, tinted              file, x, y, w, h, color
'   rect   a plain box                    x, y, w, h, color
'   words  a line of text, its middle at y   text, x, y, w, size, font, weight, color, align
'   cover  the song's cover               x, y, w, h, cut (a round_ picture), "" for square
'   round  a box with round corners       x, y, w, h, r, color
'   group  a point things turn around     x, y, kids. rot, zoom, fade, clip (a box
'          only what's inside shows), spin: seconds for a whole turn
' and an id for what moves (skPose). the poster and the big title are laid out
' by SkinStage: one fills the page, the other has to measure its words.

function skPic(file as string, x as float, y as float, w as float, h as float, color as string) as object
    return { k: "pic", file: file, x: x, y: y, w: w, h: h, color: color }
end function

' the layers of a piece. own: its colours by name. around a point when it turns
sub skPiece(out as object, set as object, name as string, own as object, turns = false as boolean)
    p = set.pieces[name]
    if p = invalid then return
    x = p.x
    y = p.y
    if turns
        x = -p.px
        y = -p.py
    end if
    for each l in p.layers
        color = "0xFFFFFFFF"
        if l[1] <> "" then color = skHex(own[l[1]])
        out.Push(skPic("skins/" + l[0], x, y, p.w, p.h, color))
    end for
end sub

function skWords(text as string, x as float, y as float, w as float, size as float, font as string, weight as string, color as object, align as string) as object
    ' this hand writes smaller than its size
    if font = "hand" then size = size * 1.2
    return { k: "words", text: text, x: x, y: y, w: w, size: size, font: font, weight: weight, color: skHex(color), align: align }
end function

function skGroup(id as string, x as float, y as float) as object
    return { k: "group", id: id, x: x, y: y, kids: [] }
end function

function skCover(x as float, y as float, w as float, cut as string) as object
    return { k: "cover", x: x, y: y, w: w, h: w, cut: cut }
end function

' the round corners there is a picture for, by the skin's number (22 is the app's own)
function skCornerCut(corner as integer) as string
    best = 0
    for each c in [4, 14, 22, 30, 60, 100, 200]
        if abs(corner - c) < abs(corner - best) then best = c
    end for
    if best = 0 then return ""
    return "corner" + best.toStr()
end function

' song: { title, artist, sec (0: not known), levels (0 to 1 along it, or invalid) }
function skStage(look as object, song as object, set as object) as object
    stage = look.skin.stage
    ground = look.ground
    at = set.places
    out = []
    if stage = "cover"
        if look.skin.back.kind <> "flat" or look.light then out.Push(skPic("skins/cover-shadow", -80, -80, 960, 960, "0xFFFFFFFF"))
        out.Push(skCover(0, 0, 800, skCornerCut(look.skin.corner)))
    else if stage = "polaroid"
        paper = skPart(look, "paper", "#F7F3EA", ground)
        ph = at.photo
        g = skGroup("photo", 400, 400)
        g.rot = 2.4 * 0.0174533
        g.kids.Push(skCover(ph.pad - ph.w / 2 - 2, ph.top - ph.h / 2 - 2, ph.side + 4, ""))
        ' it develops when the song starts
        g.kids.Push({ k: "rect", id: "veil", x: ph.pad - ph.w / 2 - 2, y: ph.top - ph.h / 2 - 2, w: ph.side + 4, h: ph.side + 4, color: "0x241A14FF" })
        out.Push(g)
        skPiece(out, set, "photo-paper", { paper: paper })
        pen = skReadable(skPart(look, "pen", "#2B2A33", paper), paper, 4.5)
        w = skGroup("caption", 400, 400)
        w.rot = g.rot
        w.kids.Push(skWords(song.title, ph.pad - ph.w / 2, (ph.top + ph.side + ph.h) / 2 - ph.h / 2, ph.side, ph.h * 0.055, "hand", "regular", pen, "center"))
        out.Push(w)
    else if stage = "vinyl"
        v = at.vinyl
        record = skPart(look, "record", "#0C0C0E", [26, 26, 28, 1.0])
        metal = skPart(look, "arm", "#D9D4CB", ground)
        piece = "vinyl-deck"
        if skLuminance(record) > 0.35 then piece = "vinyl-white"
        skPiece(out, set, piece, { record: record, plate: skPart(look, "plate", "#3A2616", ground) })
        turn = skGroup("turn", v.x, v.y)
        turn.spin = 1.8
        turn.kids.Push(skCover(-v.label, -v.label, v.label * 2, "label"))
        out.Push(turn)
        skPiece(out, set, "vinyl-pin", {})
        ring = skGroup("ring", v.x, v.y)
        ring.fade = 0.55
        p = set.pieces["vinyl-ring"]
        ring.kids.Push(skPic("skins/vinyl-ring_accent", -p.w / 2, -p.h / 2, p.w, p.h, skHex(look.accent)))
        out.Push(ring)
        skPiece(out, set, "vinyl-foot", { arm: metal })
        shadow = skGroup("shadow", v.px + v.r * 0.02, v.py + v.r * 0.03)
        skPiece(shadow.kids, set, "vinyl-shadow", {}, true)
        out.Push(shadow)
        arm = skGroup("arm", v.px, v.py)
        skPiece(arm.kids, set, "vinyl-arm", { arm: metal }, true)
        out.Push(arm)
    else if stage = "cassette"
        t = at.tape
        shell = skPart(look, "shell", "#1E2024", ground)
        label = skPart(look, "label", "#E9E4D6", shell)
        lines = skPart(look, "lines", "#C24B2E", label)
        reel = { reel: skPart(look, "reel", "#F1EFEA", shell) }
        pen = skReadable(skPart(look, "pen", "#24242B", label), label, 4.5)
        skPiece(out, set, "tape-body", { shell: shell, label: label, lines: lines })
        skPiece(out, set, "tape-window", { window: skPart(look, "window", "#0B0C0E", shell) })
        ' the wound tape shows in the window only
        pane = { k: "group", id: "window", x: 0, y: 0, clip: t.window, kids: [] }
        for each side in ["a", "b"]
            c = t.left
            if side = "b" then c = t.right
            g = skGroup("wound_" + side, c[0], c[1])
            p = set.pieces["tape-wound"]
            g.kids.Push(skPic("skins/tape-wound", -p.w / 2, -p.h / 2, p.w, p.h, "0xFFFFFFFF"))
            pane.kids.Push(g)
        end for
        out.Push(pane)
        ' the box that cuts them has square corners, the window doesn't
        skPiece(out, set, "tape-frame", { shell: shell, label: label, lines: lines })
        for each side in ["a", "b"]
            c = t.left
            if side = "b" then c = t.right
            g = skGroup("reel_" + side, c[0], c[1])
            skPiece(g.kids, set, "tape-hub", reel, true)
            out.Push(g)
        end for
        skPiece(out, set, "tape-shine", {})
        out.Push(skWords(song.title, 120, t.y + t.h * 0.165, 592, 37, "hand", "bold", pen, "left"))
        out.Push(skWords(song.artist, 120, t.y + t.h * 0.275, 592, 27, "hand", "regular", skAlpha(pen, 0.8), "left"))
        skMeters(out, set, "tape", { label: label, pen: pen, lines: lines }, t.hands)
    else if stage = "reel"
        r = at.reel
        plate = skPart(look, "plate", "#A9ADB3", ground)
        reel = skPart(look, "reel", "#E3E5E8", plate)
        tape = skPart(look, "tape", "#4A2C1C", plate)
        own = { reel: reel, tape: tape, plate: plate }
        skPiece(out, set, "reel-deck", own)
        for each side in ["a", "b"]
            g = skGroup("run_" + side, 0, 0)
            g.kids.Push({ k: "rect", x: 0, y: -r.line / 2, w: 100, h: r.line, color: skHex(tape), id: "line_" + side })
            out.Push(g)
        end for
        skPiece(out, set, "reel-heads", own)
        for each side in ["a", "b"]
            c = r.left
            if side = "b" then c = r.right
            g = skGroup("back_" + side, c[0], c[1])
            skCentred(g.kids, set, "reel-back", own)
            out.Push(g)
            g = skGroup("wound_" + side, c[0], c[1])
            skCentred(g.kids, set, "reel-wound", own)
            out.Push(g)
            g = skGroup("reel_" + side, c[0], c[1])
            skPiece(g.kids, set, "reel-arms", own, true)
            out.Push(g)
        end for
        face = skPart(look, "face", "#F4EBCF", plate)
        skMeters(out, set, "reel", { face: face, mark: skReadable(skPart(look, "mark", "#26221B", face), face, 4.5), needle: skPart(look, "needle", "#D6402B", face) }, r.hands)
    else if stage = "meters"
        case_ = skPart(look, "case", "#2A1A10", ground)
        face = skPart(look, "face", "#F6EBCB", case_)
        skPiece(out, set, "meters-case", { case: case_ })
        skMeters(out, set, "meters", { face: face, mark: skReadable(skPart(look, "mark", "#2B2116", face), face, 4.5), needle: skPart(look, "needle", "#B3261E", face) }, at.meters.hands)
    else if stage = "disc"
        plastic = skPart(look, "disc", "#D7DBE2", ground)
        burned = look.skin.parts.pen <> invalid
        skPiece(out, set, "disc-plate", { disc: plastic })
        turn = skGroup("turn", 400, 400)
        turn.spin = 2.4
        r = at.disc.r
        light = 0.68
        if burned
            light = 1.0
            pen = skPart(look, "pen", "#16251C", plastic)
            size = r * 0.12
            for each l in skTwoLines(song.title, 26)
                turn.kids.Push(skWords(l, -r * 0.66, turn.kids.Count() * size * 1.14 - r * 0.68, r * 1.32, size, "hand", "bold", pen, "center"))
            end for
            turn.kids.Push(skWords(song.artist, -r * 0.6, r * 0.62, r * 1.2, r * 0.09, "hand", "regular", skAlpha(pen, 0.8), "center"))
        else
            turn.kids.Push(skCover(-376, -376, 752, "disc"))
        end if
        out.Push(turn)
        g = skGroup("light", 0, 0)
        g.fade = light
        skPiece(g.kids, set, "disc-light", { shine: skPart(look, "shine", "#FFFFFF", plastic) })
        out.Push(g)
        skPiece(out, set, "disc-hub", { disc: plastic, ground: ground })
    else if stage = "tuner"
        skTuner(out, look, song, set)
    else if stage = "orbit"
        o = at.orbit
        skPiece(out, set, "orbit-shade", {})
        out.Push(skCover(400 - o.cover, 400 - o.cover, o.cover * 2, "orbit"))
        skPiece(out, set, "orbit-ring", { ink: skAlpha(look.ink, 0.24) })
        ' the way so far: a half behind each half's edge, turned into view
        for each side in ["b", "a"]
            clip = [400, 0, 400, 800]
            if side = "b" then clip = [0, 0, 400, 800]
            g = skGroup("half_" + side, 400, 400)
            skPiece(g.kids, set, "orbit-half", { accent: look.accent }, true)
            out.Push({ k: "group", id: "side_" + side, x: 0, y: 0, clip: clip, kids: [g] })
        end for
        ' what you hear, bass at the top on both sides
        for i = 0 to 47
            g = skGroup("ray_" + i.toStr(), 400, 400)
            g.rot = 1.5707963 - (i + 0.5) * 0.1308997
            g.kids.Push({ k: "pic", id: "bar_" + i.toStr(), file: "skins/orbit-ray_accent", x: 337, y: -4, w: 12, h: 8, color: skHex(look.accent) })
            out.Push(g)
        end for
        g = skGroup("knob", 400, 400 - o.r)
        skPiece(g.kids, set, "orbit-knob", { ink: look.ink }, true)
        out.Push(g)
    else if stage = "globe"
        g = at.globe
        wood = skPart(look, "base", "#4A2F1C", ground)
        skPiece(out, set, "globe-base", { base: wood })
        out.Push(skCover(400 - g.r * 0.97, g.y - g.r * 0.97, g.r * 1.94, "globe"))
        snow = skPart(look, "snow", "#FFFFFF", ground)
        for i = 0 to 43
            f = skGroup("flake_" + i.toStr(), 400, g.y)
            f.zoom = 0.45 + (i mod 5) * 0.14
            skCentred(f.kids, set, "globe-flake", { snow: snow })
            out.Push(f)
        end for
        skPiece(out, set, "globe-glass", {})
        out.Push(skWords(song.title, 400 - g.wide / 2, g.title, g.wide, g.size, "script", "regular", skReadable([243, 223, 168, 1.0], wood, 4.5), "center"))
    end if
    return out
end function

' a piece around its own middle
sub skCentred(out as object, set as object, name as string, own as object)
    p = set.pieces[name]
    if p = invalid then return
    from = out.Count()
    skPiece(out, set, name, own)
    for i = from to out.Count() - 1
        out[i].x = -p.w / 2.0
        out[i].y = -p.h / 2.0
    end for
end sub

' the plates, a needle for each, and what's in front of the needles
sub skMeters(out as object, set as object, name as string, own as object, hands as object)
    skPiece(out, set, name + "-plates", own)
    for i = 0 to 1
        side = "a"
        if i = 1 then side = "b"
        g = skGroup("hand_" + side, hands[i].x, hands[i].y)
        g.rot = 2.3561945
        skPiece(g.kids, set, name + "-hand", own, true)
        out.Push(g)
    end for
    skPiece(out, set, name + "-glass", own)
end sub

' the minutes where a radio has its stations, the song's loudness between them
sub skTuner(out as object, look as object, song as object, set as object)
    t = set.places.tuner
    wood = skPart(look, "case", "#24150C", look.ground)
    face = skPart(look, "face", "#F2D9A0", wood)
    mark = skReadable(skPart(look, "mark", "#3A2413", face), face, 4.5)
    skPiece(out, set, "tuner-case", { case: wood, face: face })
    gx = t.glass[0]
    gy = t.glass[1]
    gw = t.glass[2]
    gh = t.glass[3]
    top = gy + gh * 0.3
    foot = gy + gh * 0.8
    ink = skHex(mark)
    soft = skHex(skAlpha(mark, 0.55))
    sec = song.sec
    if sec <= 0 then sec = 240
    gap = 7200
    for each v in [3600, 1800, 600, 300, 120, 60, 30, 15, 10]
        if sec / v <= 9 then gap = v
    end for
    wide = t.to - t.from
    s = 0
    while s <= sec
        x = t.from + wide * s / sec
        out.Push({ k: "rect", x: x - 2, y: top, w: 4, h: gh * 0.13, color: ink })
        if s mod (gap * 2) = 0
            lx = skClamp(x, gx + 40, gx + gw - 40)
            out.Push(skWords(skMinutes(s), lx - 50, gy + gh * 0.16, 100, gh * 0.105, "condensed", "regular", mark, "center"))
        end if
        for i = 1 to 4
            f = (s + gap * i / 5.0) / sec
            if f <= 1.0 then out.Push({ k: "rect", x: t.from + wide * f - 1, y: top, w: 2, h: gh * 0.07, color: soft })
        end for
        s = s + gap
    end while
    out.Push({ k: "rect", x: t.from, y: top - 1.5, w: wide, h: 3, color: ink })
    soft = skHex(skAlpha(mark, 0.32))
    step_ = wide / 56.0
    for i = 0 to 55
        v = 0.3
        if song.levels <> invalid and song.levels.Count() > 0 then v = song.levels[(i * song.levels.Count()) \ 56]
        h = gh * 0.26 * v
        if h >= 1 then out.Push({ k: "rect", x: t.from + i * step_, y: foot - h, w: step_ * 0.62, h: h, color: soft })
    end for
    ' the lamp is out while the music stands
    g = skGroup("dark", 0, 0)
    skPiece(g.kids, set, "tuner-dark", {})
    out.Push(g)
    g = skGroup("needle", t.from, t.glass[1])
    skPiece(g.kids, set, "tuner-needle", { needle: skPart(look, "needle", "#D6402B", face) }, true)
    for each one in g.kids
        one.y = set.pieces["tuner-needle"].y - int(t.glass[1] + 0.5)
    end for
    out.Push(g)
    skPiece(out, set, "tuner-shine", {})
    ' the green eye: every step of it side by side, one shows
    p = set.pieces["tuner-eye"]
    e = t.eye
    g = { k: "group", id: "eye", x: p.x, y: p.y, clip: [0, 0, e, e], kids: [] }
    strip = skGroup("eye_at", 0, 0)
    skPiece(strip.kids, set, "tuner-eye", {})
    for each one in strip.kids
        one.x = 0
        one.y = 0
    end for
    g.kids.Push(strip)
    out.Push(g)
    skPiece(out, set, "tuner-knob", { case: wood })
    g = skGroup("knob", t.knob[0], t.knob[1])
    skPiece(g.kids, set, "tuner-turn", {}, true)
    out.Push(g)
end sub

function skMinutes(sec as integer) as string
    r = sec mod 60
    text = r.toStr()
    if r < 10 then text = "0" + text
    return (sec \ 60).toStr() + ":" + text
end function

' words over two lines, by letters: a hand writes until the edge comes
function skTwoLines(text as string, most as integer) as object
    if len(text) <= most then return [text]
    first = ""
    words = text.Split(" ")
    i = 0
    while i < words.Count()
        next_ = words[i]
        if first <> "" then next_ = first + " " + words[i]
        if first <> "" and len(next_) > most then exit while
        first = next_
        i = i + 1
    end while
    rest = ""
    while i < words.Count()
        if rest <> "" then rest = rest + " "
        rest = rest + words[i]
        i = i + 1
    end while
    if rest = "" then return [first]
    return [first, rest]
end function

' where everything that moves is now: a list of [id, field, value]
function skPose(stage as string, st as object, set as object) as object
    at = set.places
    now = st.at
    out = []
    if stage = "vinyl"
        out.Push(["arm", "rotation", -st.arm])
        out.Push(["shadow", "rotation", -st.arm])
        r = skGroove(now)
        out.Push(["ring", "visible", not st.off])
        out.Push(["ring", "scale", [r, r]])
    else if stage = "cassette" or stage = "reel"
        g = at.tape
        if stage = "reel" then g = at.reel
        core = g.core
        if stage = "cassette" then core = g.hub
        spent = skWound(1.0 - now, core, g.full)
        wound = skWound(now, core, g.full)
        out.Push(["wound_a", "scale", [spent / g.full, spent / g.full]])
        out.Push(["wound_b", "scale", [wound / g.full, wound / g.full]])
        out.Push(["reel_a", "rotation", -st.reel_a])
        out.Push(["reel_b", "rotation", -st.reel_b])
        if stage = "reel"
            skRun(out, "a", g.left[0] - spent * 0.92, g.left[1] + spent * 0.38, g.from)
            skRun(out, "b", g.right[0] + wound * 0.92, g.right[1] + wound * 0.38, g.to)
        end if
        skHands(out, st)
    else if stage = "meters"
        skHands(out, st)
    else if stage = "tuner"
        t = at.tuner
        out.Push(["needle", "translation", [t.from + (t.to - t.from) * now, t.glass[1]]])
        ' a whole turn of the knob is half a minute of the song
        out.Push(["knob", "rotation", -skWhole(now * st.sec / 30.0)])
        i = int((st.a.at + st.b.at) / 2.0 * t.eyes)
        if i > t.eyes - 1 then i = t.eyes - 1
        out.Push(["eye_at", "translation", [-(i mod t.eyewide) * t.eye, -(i \ t.eyewide) * t.eye]])
        out.Push(["dark", "visible", st.off])
    else if stage = "polaroid"
        left_ = 1.0 - skClamp(st.open / 4.2, 0.0, 1.0)
        out.Push(["veil", "opacity", left_ * left_])
    else if stage = "orbit"
        o = at.orbit
        a = 6.2831853 * skClamp(now, 0.0, 1.0)
        half = a
        if half > 3.1415927 then half = 3.1415927
        out.Push(["half_a", "rotation", 3.1415927 - half])
        out.Push(["half_b", "rotation", 3.1415927 - a])
        out.Push(["side_b", "visible", a > 3.1415927])
        out.Push(["knob", "translation", [400 + o.r * sin(a), 400 - o.r * cos(a)]])
        for i = 0 to 47
            h = i
            if i > 23 then h = 47 - i
            v = st.bands[h]
            id = "bar_" + i.toStr()
            out.Push([id, "width", int(8 + 52 * v)])
            out.Push([id, "opacity", 0.3 + 0.7 * v])
        end for
    else if stage = "globe"
        g = at.globe
        r = g.r * 0.95
        for i = 0 to st.x.Count() - 1
            out.Push(["flake_" + i.toStr(), "translation", [400 + st.x[i] * r, g.y + st.y[i] * r]])
        end for
    end if
    return out
end function

function skWhole(turns as float) as float
    return (turns - int(turns)) * 6.2831853
end function

sub skHands(out as object, st as object)
    out.Push(["hand_a", "rotation", 2.3561945 - 1.5707963 * st.a.at])
    out.Push(["hand_b", "rotation", 2.3561945 - 1.5707963 * st.b.at])
end sub

' the tape from a reel to its roller: a thin box from one point to the other
sub skRun(out as object, side as string, x as float, y as float, toward as object)
    dx = toward[0] - x
    dy = toward[1] - y
    out.Push(["run_" + side, "translation", [x, y]])
    out.Push(["run_" + side, "rotation", -skAtan2(dy, dx)])
    out.Push(["line_" + side, "width", sqr(dx * dx + dy * dy)])
end sub

function skAtan2(y as float, x as float) as float
    if x = 0.0
        if y > 0 then return 1.5707963
        return -1.5707963
    end if
    a = atn(y / x)
    if x < 0
        if y >= 0 then return a + 3.1415927
        return a - 3.1415927
    end if
    return a
end function

' ------------------------------------------------------ the title as big as it fits

' words: { text, wide } each measured at a size of 100. the biggest letters
' that keep every word whole and all of them inside w by h: { size, lines }
function skBiggest(words as object, space as float, w as float, h as float) as object
    low = 14.0
    high = h
    if high < 20 then high = 20.0
    for i = 1 to 12
        size = (low + high) / 2.0
        lines = skLay(words, space, w, size)
        fits = lines.Count() * size * 0.98 <= h
        for each l in lines
            if l.wide > w then fits = false
        end for
        if fits then low = size else high = size
    end for
    return { size: int(low), lines: skLay(words, space, w, int(low)) }
end function

function skLay(words as object, space as float, w as float, size as float) as object
    k = size / 100.0
    lines = []
    text = ""
    wide = 0.0
    for each one in words
        more = wide + (space + one.wide) * k
        if text = ""
            text = one.text
            wide = one.wide * k
        else if more <= w
            text = text + " " + one.text
            wide = more
        else
            lines.Push({ text: text, wide: wide })
            text = one.text
            wide = one.wide * k
        end if
    end for
    lines.Push({ text: text, wide: wide })
    return lines
end function

' how much of each line is played when all of it is at (0 to 1)
function skFilled(lines as object, at as float) as object
    total = 0.0
    for each l in lines
        total = total + l.wide
    end for
    rest = total * skClamp(at, 0.0, 1.0)
    out = []
    for each l in lines
        part = rest
        if part > l.wide then part = l.wide
        out.Push(part)
        rest = rest - part
    end for
    return out
end function

' ---------------------------------------------------------------- the seek bar

' one bar of the song's shape as this skin draws it: { w, h, r } in a room of
' most px. v is how loud it is there
function skSeekBar(kind as string, i as integer, v as float, most as integer) as object
    if kind = "line" then return { w: 11, h: 6 }
    if kind = "dots"
        d = 4 + int(v * 5 + 0.5)
        return { w: d, h: d }
    end if
    if kind = "ticks"
        h = 14
        if i mod 5 = 0 then h = 26
        if i mod 10 = 0 then h = 38
        return { w: 2, h: h }
    end if
    h = int(v * most)
    if h < 4 then h = 4
    return { w: 6, h: h }
end function
