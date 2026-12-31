' SoulCity.brs: see SoulCity.xml. the rules (what goes where, when) are
' citylogic.brs's; this file only makes and moves nodes.

sub init()
    m.w = 1920.0
    m.D = 120.0 ' the planes' animation runs this long, then is re-keyed from the clock
    m.plan = cyPlan(invalid)
    m.pack = invalid
    m.fx = invalid
    m.seed = 7
    m.items = {} ' dynamic things that aren't plane posters: key -> {node, anim, ...}
    m.built = false
    m.pendingArt = []
    m.emitSerial = 0
    m.packCheckAt = -1.0
end sub

' ------------------------------------------------------------ build

sub scBuild()
    if m.built then return
    m.built = true
    m.fx = ParseJSON(ReadAsciiFile("pkg:/images/city/effects.json"))
    if m.fx = invalid then m.fx = {}

    ' the sky: the engine's two-colour gradient (a rectangle of the bottom
    ' colour under a white fade tinted with the top one), the stars, then
    ' city()'s three washes and the sun or the moon. five layers as big as
    ' the screen: CitySkyTask draws them into one picture, and all but the
    ' rectangle only show until it's there. the rectangle stays: a roku
    ' skips everything under a solid one, and that is the whole app
    m.skyBottom = scRect(m.top, 0, 0, 1920, 1080, "0x43257EFF")
    m.skyTop = scPoster(m.top, "pkg:/images/city/fade.png", 0, 0, 1920, 1080, 1)
    m.stars = createObject("roSGNode", "Group")
    m.top.appendChild(m.stars)
    ' one small field of stars, repeated (one texture: 0.2 MB, not 2)
    for sx = 0 to 3
        for sy = 0 to 1
            scPoster(m.stars, "pkg:/images/city/stars.png", sx * 480, sy * 336, 480, 336, 1)
        end for
    end for
    m.washBase = scPoster(m.top, "pkg:/images/city/wash-base.png", 0, 0, 1920, 965, 1)
    m.washDay = scPoster(m.top, "pkg:/images/city/wash-day.png", 0, 0, 1920, 965, 0)
    m.washCloud = scPoster(m.top, "pkg:/images/city/wash-cloud.png", 0, 0, 1920, 965, 0.16)
    m.skyLayers = [m.skyTop, m.stars, m.washBase, m.washDay, m.washCloud]
    ' the picture, repeated across like the stars in it. two sets: the next
    ' hour's loads behind while the last one shows
    m.skyFlat = []
    for i = 0 to 1
        flat = createObject("roSGNode", "Group")
        flat.visible = false
        m.top.appendChild(flat)
        for sx = 0 to 3
            p = scPoster(flat, "", sx * 480, 0, 480, 1080, 1)
            p.observeField("loadStatus", "onSkyLoaded")
        end for
        m.skyFlat.Push(flat)
    end for
    m.skyShown = -1
    m.skyNext = -1
    m.skyKey = ""
    m.skyMade = 0
    m.skyTask = invalid
    m.sun = scPoster(m.top, "", 0, 0, 388, 388, 0)
    m.moon = scPoster(m.top, "", 0, 0, 388, 388, 0)

    ' the planes, far to near, in the web's draw order
    m.atmosphere = createObject("roSGNode","Group")
    m.top.appendChild(m.atmosphere)
    m.planes = {}
    m.planeOrder = []
    scPlane("cirrus0", cyCirrusSpeed(0))
    scPlane("cirrus1", cyCirrusSpeed(1))
    scPlane("hill0", 3)
    scPlane("hill1", 7)
    scPlane("hill2", 11)
    scPlane("ridge0", cyRidgeSpeed(0))
    scPlane("ridge1", cyRidgeSpeed(1))
    m.skyActors = createObject("roSGNode", "Group")
    m.top.appendChild(m.skyActors)
    scPlane("towers", 36 * 0.56)
    scPlane("water", 36)
    ' Keep moving highlights above tiles even when a new tile arrives late.
    scPlane("ripples", 36)
    scPlane("mid", 36)
    scPlane("world", 36)
    ' city()'s road in daylight, a grey wash over the street plane
    m.roadTint = scRect(m.top, 0, 947, 1920, 133, "0xB0B6BFFF")
    m.roadTint.opacity = 0
    scPlane("lamps", 36)
    scPlane("front", 36)
    scPlane("lane0", 130)
    scPlane("lane1", -164)
    ' a ground under the hills for the offline scene (the road covers it)
    m.ground = scRect(m.top, 0, 975, 1920, 105, "0x1D1833FF")
    m.ground.visible = false

    ' the hud: the find's line, the clock, the offline note
    m.weather = createObject("roSGNode","Group")
    m.top.appendChild(m.weather)
    m.hud = createObject("roSGNode", "Group")
    m.top.appendChild(m.hud)
    m.findLabel = scLabel(m.hud, "", 48, 44, 1400, 44, "Regular", 31, "0xFFF7EDFF", "left")
    m.findLabel.opacity = 0
    m.clock = scLabel(m.hud, "", 1920 - 48 - 500, 36, 500, 56, "Regular", 44, "0xFFFFFFFF", "right")
    m.clock.opacity = 0.55
    m.note = scLabel(m.hud, "", 0, 470, 1920, 60, "Medium", 30, "0xFFF7EDFF", "center")
    m.note.opacity = 0.8

    m.planeAnim = createObject("roSGNode", "Animation")
    m.planeAnim.repeat = false
    m.planeAnim.easeFunction = "linear"
    m.planeAnim.duration = m.D
    for each name in m.planeOrder
        it = createObject("roSGNode", "Vector2DFieldInterpolator")
        it.fieldToInterp = "pl_" + name + ".translation"
        it.key = [0.0, 1.0]
        m.planeAnim.appendChild(it)
        m.planes[name].interp = it
    end for
    m.top.appendChild(m.planeAnim)
    m.planeAnim.observeField("state", "onPlaneAnim")

    m.tick = createObject("roSGNode", "Timer")
    m.tick.duration = 0.5
    m.tick.repeat = true
    m.tick.observeField("fire", "onTick")
    m.top.appendChild(m.tick)
end sub

sub scPlane(name as string, v as float)
    g = createObject("roSGNode", "Group")
    g.id = "pl_" + name
    m.top.appendChild(g)
    m.planes[name] = { node: g, v: v, items: {}, interp: invalid }
    m.planeOrder.Push(name)
end sub

function scPoster(parent as object, uri as string, x as float, y as float, w as float, h as float, opacity as float, gate = invalid as dynamic) as object
    p = createObject("roSGNode", "Poster")
    p.translation = [x, y]
    p.width = w
    p.height = h
    p.opacity = opacity
    if Left(uri, 4) = "http"
        rkArt(p, uri)
        if Left(uri, Len(m.packBase)) = m.packBase
            if gate <> invalid
                gate.node.opacity = 0
                gate.remaining = gate.remaining + 1
            end if
            m.pendingArt.Push({poster:p, url:uri, retryAt:0, delay:1, gate:gate})
        end if
    else
        p.uri = uri
    end if
    parent.appendChild(p)
    return p
end function

function scRect(parent as object, x as float, y as float, w as float, h as float, color as string) as object
    r = createObject("roSGNode", "Rectangle")
    r.translation = [x, y]
    r.width = w
    r.height = h
    r.color = color
    parent.appendChild(r)
    return r
end function

function scFont(weight as string, px as integer) as object
    f = createObject("roSGNode", "Font")
    f.uri = "pkg:/fonts/Roboto-" + weight + ".ttf"
    f.size = px
    return f
end function

function scLabel(parent as object, text as string, x as float, y as float, w as float, h as float, weight as string, px as integer, color as string, align as string) as object
    l = createObject("roSGNode", "Label")
    l.translation = [x, y]
    l.width = w
    l.height = h
    l.horizAlign = align
    l.vertAlign = "center"
    l.font = scFont(weight, px)
    l.color = color
    l.text = text
    parent.appendChild(l)
    return l
end function

' ------------------------------------------------------------ start, stop

sub onRunning()
    if m.top.running then scStart() else scStop()
end sub

sub scStart()
    scBuild()
    if m.pack <> invalid then scSelectSeason(m.pack)
    m.top.setFocus(true)
    m.clockSpan = createObject("roTimespan")
    m.t0 = 0.0
    m.sceneryStart = invalid
    m.streetAsked = invalid
    m.lastSky = -99.0
    m.variant = ""
    m.note.text = ""
    m.ground.visible = false
    base = ""
    if m.global <> invalid and m.global.hasField("rkBase") then base = m.global.rkBase
    if base = invalid then base = ""
    m.packBase = base + "/static/screensaver/roku/"
    m.packRetryAt = -1.0
    if m.pack = invalid and base <> ""
        m.top.state = "loading"
        scFetchPack()
    else if m.pack = invalid
        scOffline("Pair SoulSync with your server to visit Soul City.")
    else
        m.top.state = "ready"
        ' the pack held from the last show: the server may have a new one
        scCheckPack(-1.0, false)
    end if
    scRekeyPlanes(scNow())
    onAmbient()
    m.tick.control = "start"
    onTick()
end sub

sub scFetchPack()
    task = createObject("roSGNode", "ApiTask")
    task.operation = "get"
    task.path = "/static/screensaver/roku/city.json"
    ' Use the same paired server for the index and its artwork.
    if m.global <> invalid and m.global.hasField("rkBase") then task.baseUrl = m.global.rkBase
    if m.global <> invalid and m.global.hasField("rkToken") then task.token = m.global.rkToken
    task.observeField("outcome", "onPack")
    m.packTask = task
    task.control = "run"
end sub

' read city.json again while a pack is drawn (a pack file failed, or came
' in another shape than its box): another version replaces it
sub scCheckPack(t as float, shapeOnly as boolean)
    if m.packTask <> invalid or m.pack = invalid then return
    if t >= 0
        if not cyPackRecheckDue(t, m.packCheckAt, shapeOnly) then return
        m.packCheckAt = t
    end if
    scFetchPack()
end sub

sub onPack()
    task = m.packTask
    m.packTask = invalid
    if task = invalid then return
    data = task.data
    if m.pack <> invalid
        ' a check: whatever it answers, the pack drawn stays until another version is in
        if task.outcome = "success" and cyPackOutcome(m.pack, data) = "swap" then scSwapPack(data)
        return
    end if
    if task.outcome <> "success" or data = invalid or data.layers = invalid
        if m.global <> invalid and m.global.hasField("demo") and m.global.demo = true
            scOffline("Soul City is built from your own music. It opens with a SoulSync server of your own.")
        ' a server that answers without the pack is older than the city
        else if task.httpCode = 404
            scOffline("Update SoulSync on your server to visit Soul City.")
        else if task.httpCode = 503
            ' a server installed from source fetches the city the first time
            ' a tv asks (core/screensaver/roku_pack.py): look again shortly
            scOffline("Soul City is on its way to your SoulSync server. It will be here in a minute or two.")
            m.packRetryAt = scNow() + 30
        else
            scOffline("Soul City couldn't reach your SoulSync server.")
        end if
        return
    end if
    ' a pack in a layout this channel doesn't read: say which side to update
    why = cyFormatNote(data)
    if why <> ""
        scOffline(why)
        return
    end if
    m.pack = data
    m.note.text = ""
    m.ground.visible = false
    scSelectSeason(data)
    onAmbient()
    if m.top.running
        m.top.state = "ready"
        onTick()
    end if
end sub

sub scOffline(why as string)
    m.top.state = "offline"
    m.note.text = why
    m.ground.visible = true
end sub

sub scStop()
    if not m.built then return
    m.tick.control = "stop"
    m.planeAnim.control = "stop"
    ' let go of every loaded texture: a roku's graphics memory is small and
    ' the app underneath needs it back
    scDropArt()
end sub

' the server's pack changed: every poster was placed by the old index, so
' all of them go and the next tick lays the street out again from the new one
sub scSwapPack(data as object)
    scDropArt()
    m.pack = data
    m.sceneryStart = invalid
    m.streetAsked = invalid
    scSelectSeason(data)
    onAmbient()
end sub

sub scDropArt()
    m.pendingArt = []
    for each name in m.planes
        pl = m.planes[name]
        for each key in pl.items
            pl.node.removeChild(pl.items[key])
        end for
        pl.items = {}
    end for
    gone = []
    for each key in m.items
        gone.Push(key)
    end for
    for each key in gone
        scDropItem(key)
    end for
    m.items = {}
    m.findLabel.opacity = 0
    if m.audio <> invalid
        m.audio.control = "stop"
        m.top.removeChild(m.audio)
        m.audio = invalid
    end if
end sub

' the journey clock in seconds (the web's renderer.time)
function scNow() as float
    if m.clockSpan = invalid then return 0.0
    return m.t0 + m.clockSpan.TotalMilliseconds() / 1000.0
end function

' ------------------------------------------------------------ the planes

sub scRekeyPlanes(t as float)
    for each name in m.planeOrder
        pl = m.planes[name]
        a = -pl.v * t
        b = -pl.v * (t + m.D)
        pl.node.translation = [a, 0]
        pl.interp.keyValue = [[a, 0.0], [b, 0.0]]
    end for
    m.planeAnim.control = "start"
end sub

sub onPlaneAnim()
    if m.planeAnim.state = "stopped" and m.top.running then scRekeyPlanes(scNow())
end sub

' The two light masks retain the full source bounds. Parent each pair to
' its landmark, so camera motion, tunnel clipping and coach visibility agree.
sub scIlluminate(parent as object, name as string, x as float, y as float, w as float, h as float)
    m.emitSerial = m.emitSerial + 1
    for i = 0 to 4
        lit = cyLitPart(scSprite("emit-" + name + "-" + i.ToStr()), x, y, w, h)
        if lit <> invalid
            p = scPoster(parent, scUrl(lit.file), lit.x, lit.y, lit.w, lit.h, 0)
            p.id = "paint" + m.emitSerial.ToStr() + "_" + i.ToStr()
            if i >= 3
                period = 3.81
                if i = 4 then period = 2.87
                anim = scAnim(period,true)
                scInterp(anim,"Float",p.id+".opacity",[0,0.25,0.5,0.75,1],[0.12,0.31,0.88,0.31,0.12])
            else if i = 2
                anim = scAnim(5.56,true)
                scInterp(anim,"Vector2D",p.id+".translation",[0,0.25,0.5,0.75,1],[[lit.x,lit.y],[lit.x+6,lit.y],[lit.x,lit.y],[lit.x-6,lit.y],[lit.x,lit.y]])
                scInterp(anim,"Float",p.id+".opacity",[0,0.25,0.5,0.75,1],[0.86,0.16,0.86,0.16,0.86])
            else
                period = 31 + i * 6
                anim = scAnim(period,true)
                times = []
                levels = []
                for j = 0 to 64
                    ph = cyMod(j/64 * period + i*19 + m.emitSerial*3.13,period)
                    times.Push(j/64)
                    levels.Push(0.0825 + 0.0175*Sin(ph*6.283185*8/period))
                end for
                scInterp(anim,"Float",p.id+".opacity",times,levels)
            end if
            parent.appendChild(anim)
            anim.control = "start"
        end if
    end for
end sub

' make the plane hold exactly `want` (key -> {uri, x, y, w, h, opacity})
sub scSyncPlane(name as string, want as object)
    pl = m.planes[name]
    gone = []
    for each key in pl.items
        if not want.DoesExist(key) then gone.Push(key)
    end for
    for each key in gone
        pl.node.removeChild(pl.items[key])
        pl.items.Delete(key)
    end for
    for each key in want
        if not pl.items.DoesExist(key)
            s = want[key]
            if s.driver = true
                p = createObject("roSGNode","Group")
                pl.node.appendChild(p)
                scPoster(p,s.uri,s.x,s.y,s.w,s.h,s.opacity)
                nose = s.x + 38
                if s.dir > 0 then nose = s.x+s.w-38
                glow = scPoster(p,"pkg:/images/city/glow.png",nose-48,s.ground-10,96,17,0.2)
                glow.blendColor = "0xFFE5B1FF"
                glow.id = "roadLight" + name + key
                pulse = scAnim(1.6+cyMod(key.ToInt(),5)*0.2,true)
                scInterp(pulse,"Float",glow.id+".opacity",[0,0.35,0.52,0.72,1],[0.19,0.25,0.17,0.26,0.19])
                p.appendChild(pulse)
                pulse.control = "start"
            else
                if s.emit <> invalid
                    p = createObject("roSGNode","Group")
                    pl.node.appendChild(p)
                    scPoster(p,s.uri,s.x,s.y,s.w,s.h,s.opacity)
                    if name = "towers"
                        scIlluminate(p,s.emit,s.x,s.y,s.w,s.h)
                    else
                        scIlluminate(p,s.emit,s.origin,0,m.pack.tile,1080)
                    end if
                else
                    p = scPoster(pl.node, s.uri, s.x, s.y, s.w, s.h, s.opacity)
                end if
            end if
            if s.id <> invalid then p.id = s.id
            pl.items[key] = p
        end if
    end for
end sub

function scUrl(file as string) as string
    version = invalid
    if m.pack <> invalid then version = m.pack.version
    return cyPackUrl(m.packBase + m.top.art + "/", file, version)
end function

function scLandmark(key as string) as string
    if m.season = "christmas" and scSprite("winter-"+key) <> invalid then return "winter-"+key
    return key
end function

function scSprite(key as string) as dynamic
    if m.pack = invalid then return invalid
    return m.pack.sprites[key]
end function

' ------------------------------------------------------------ the tick

' A Poster can fail after its plane has already reserved its key. Keep only
' outstanding loads, retry with backoff, and never retain an offscreen parent.
sub scRetryArt(t as float)
    pending = []
    budget = 4
    for each entry in m.pendingArt
        poster = entry.poster
        status = poster.loadStatus
        if status = "ready" and entry.gate <> invalid
            cyFrameReady(entry.gate)
        end if
        ' an image of another pack (an older server ignores ?v=) doesn't fit
        ' its box: city.json is read again (a new version lays everything out
        ' again; the same one leaves it be, a sprite may be drawn stretched)
        if status = "ready" and not cyShapeAgrees(poster.bitmapWidth, poster.bitmapHeight, poster.width, poster.height)
            scCheckPack(t, true)
        end if
        if status = "failed" then scCheckPack(t, false)
        if status <> "ready"
            parent = poster.getParent()
            while parent <> invalid
                if parent.isSameNode(m.top) then exit while
                parent = parent.getParent()
            end while
            if parent <> invalid
                if status = "failed" and t >= entry.retryAt and budget > 0
                    poster.uri = ""
                    rkArt(poster, entry.url)
                    entry.retryAt = t + entry.delay
                    entry.delay = cyMin(12, entry.delay * 2)
                    budget = budget - 1
                end if
                pending.Push(entry)
            end if
        end if
    end for
    m.pendingArt = pending
end sub

sub onTick()
    if not m.top.running then return
    t = scNow()
    scroll = t * m.plan.speed
    if t - m.lastSky >= 5 then scSkyUpdate(t)
    scClock()
    scHills(t)
    if m.pack = invalid and m.packRetryAt > 0 and t >= m.packRetryAt and m.packTask = invalid
        m.packRetryAt = -1.0
        scFetchPack()
    end if
    if m.pack <> invalid
        scTiles(scroll)
        scRetryArt(t)
        ' On cold launch wait for the visible street before lighting it.
        ' Once underway never blank a scene for an incoming network tile.
        if m.sceneryStart = invalid
            ' a picture that never comes must not keep the whole city dark
            if m.streetAsked = invalid then m.streetAsked = t
            ready = scStreetReady(scroll) or t - m.streetAsked > 12
            m.ground.visible = not ready
            if not ready
                m.planes["world"].node.opacity = 0
                m.planes["water"].node.opacity = 0
                m.roadTint.opacity = 0
                return
            end if
            m.planes["world"].node.opacity = 1
            m.planes["water"].node.opacity = 1
            m.sceneryStart = t
            scSkyUpdate(t)
        end if
        scCirrus(t)
        scRidges(t)
        scTowers(scroll)
        scAccents(t,scroll)
        scLamps(t, scroll)
        scLandmarks(t, scroll)
        scHerd(t, scroll)
        scFindTick(t)
        scGlass(t,scroll)
        scSigns(scroll)
        scMarquee(scroll)
        scSkyPass(t)
        scFlock(t)
        scBanner(t)
        scSnow(scroll)
        scStreetLife(scroll,t)
        scTraffic(t)
    end if
end sub

sub scSkyUpdate(t as float)
    m.lastSky = t
    dt = createObject("roDateTime")
    dt.ToLocalTime()
    clouds = 0.28
    if m.top.forecast <> invalid then clouds = m.top.forecast.clouds
    sky = cySky(cyHourOf(dt), m.w, clouds)
    m.sky = sky
    m.nightLight = cyClamp(1-clouds*.85,0,1)
    if sky.day then m.nightLight = 0
    m.skyBottom.color = cyColor(sky.skyTo)
    m.skyTop.blendColor = cyColor(sky.skyFrom)
    m.washDay.opacity = sky.dayWash
    m.washCloud.opacity = sky.cloudWash
    scFlattenSky(sky)
    body = m.moon
    other = m.sun
    if sky.day
        body = m.sun
        other = m.moon
    end if
    ' only the one in the sky holds a texture
    other.opacity = 0
    other.uri = ""
    if sky.day then body.uri = "pkg:/images/city/sun.png" else body.uri = "pkg:/images/city/moon.png"
    body.translation = [sky.sunX - 194, sky.sunY - 194]
    body.opacity = sky.sunAlpha
    m.planes["lamps"].node.opacity = 1 - sky.daylight
    m.roadTint.opacity = sky.daylight * 0.27
    variant = "night"
    if sky.daylight > 0.4 then variant = "day"
    m.variant = variant
end sub

' the sky's layers into one picture, again each time the hour has changed
' them by a step anyone could see
sub scFlattenSky(sky as object)
    key = cySkyKey(sky)
    if key = m.skyKey or m.skyTask <> invalid then return
    task = createObject("roSGNode", "CitySkyTask")
    if task = invalid then return
    m.skyKey = key
    ' a new name each time: a poster keeps the picture it knows by its address
    m.skyMade = m.skyMade + 1
    task.path = "tmp:/city-sky-" + m.skyMade.ToStr() + ".png"
    if m.skyMade > 2 then task.stale = "tmp:/city-sky-" + (m.skyMade - 2).ToStr() + ".png"
    task.look = { bottom: cyColorInt(sky.skyTo), top: cyColorInt(sky.skyFrom), day: sky.dayWash, cloud: sky.cloudWash }
    task.observeField("file", "onSkyDrawn")
    m.skyTask = task
    task.control = "run"
end sub

sub onSkyDrawn()
    task = m.skyTask
    m.skyTask = invalid
    if task = invalid or task.file = "" then return
    m.skyNext = 0
    if m.skyShown = 0 then m.skyNext = 1
    scSkyUri(m.skyNext, task.file)
end sub

sub scSkyUri(which as integer, uri as string)
    for i = 0 to 3
        m.skyFlat[which].getChild(i).uri = uri
    end for
end sub

' the four pieces are one file, but each says for itself when it has it
sub onSkyLoaded()
    if m.skyNext < 0 then return
    for i = 0 to 3
        if m.skyFlat[m.skyNext].getChild(i).loadStatus <> "ready" then return
    end for
    m.skyFlat[m.skyNext].visible = true
    if m.skyShown >= 0
        m.skyFlat[m.skyShown].visible = false
        scSkyUri(m.skyShown, "")
    else
        for each layer in m.skyLayers
            layer.visible = false
        end for
    end if
    m.skyShown = m.skyNext
    m.skyNext = -1
end sub

sub scClock()
    dt = createObject("roDateTime")
    dt.ToLocalTime()
    h = dt.GetHours()
    ap = " AM"
    if h >= 12 then ap = " PM"
    h = h mod 12
    if h = 0 then h = 12
    mm = dt.GetMinutes()
    pad = ""
    if mm < 10 then pad = "0"
    m.clock.text = h.ToStr() + ":" + pad + mm.ToStr() + ap
end sub

' the three hills: one 1596 px period each, tiled
sub scHills(t as float)
    for j = 0 to 2
        name = "hill" + j.ToStr()
        art = "hill-" + j.ToStr()
        fx = m.fx[art]
        if fx = invalid then return
        off = m.planes[name].v * t
        want = {}
        for n = Int(off / 1596) to Int((off + m.w) / 1596)
            want[n.ToStr()] = { uri: "pkg:/images/city/" + art + ".png", x: n * 1596, y: fx.top, w: 1597, h: fx.h, opacity: 1.0 }
        end for
        scSyncPlane(name, want)
    end for
end sub

sub scCirrus(t as float)
    for j = 0 to 1
        name = "cirrus" + j.ToStr()
        gap = 690
        if j = 1 then gap = 970
        off = m.planes[name].v * t
        want = {}
        for i = Int(off / gap) - 1 to Int((off + m.w) / gap)
            c = cyCirrus(i, j)
            key = "cirrus"
            if c.flip then key = "cirrus-m"
            sp = scSprite(key)
            if sp <> invalid then want[i.ToStr()] = { uri: scUrl(sp.file), x: c.x, y: c.y, w: c.w, h: c.h, opacity: c.alpha }
        end for
        scSyncPlane(name, want)
    end for
end sub

sub scRidges(t as float)
    for j = 0 to 1
        name = "ridge" + j.ToStr()
        r0 = cyRidge(0, j)
        span = r0.w - 1
        off = m.planes[name].v * t
        want = {}
        for n = Int(off / span) to Int((off + m.w) / span)
            r = cyRidge(n, j)
            key = "ridge"
            if r.flip then key = "ridge-m"
            sp = scSprite(key)
            if sp <> invalid then want[n.ToStr()] = { uri: scUrl(sp.file), x: r.x, y: r.y, w: r.w, h: r.h, opacity: r.alpha }
        end for
        scSyncPlane(name, want)
    end for
end sub

sub scTowers(scroll as float)
    sp = scSprite("towers")
    if sp = invalid then return
    off = scroll * 0.56
    want = {}
    di = Int(scroll / m.plan.spacing)
    for i = di - 1 to di + 2
        for each s in cyTowers(m.plan, i)
            h = s.w * sp.h / sp.w
            if s.x < off + m.w + 100 and s.x + s.w > off - 100
                want[s.key] = { emit:"towers", uri: scUrl(sp.file), x: s.x, y: s.bottom - h, w: s.w, h: h, opacity: s.alpha }
            end if
        end for
    end for
    scSyncPlane("towers", want)
end sub

' Only visible tiles block the reveal. The scheduler also preloads the
' next tile. Its pending download must not hide a complete street.
function scStreetReady(scroll as float) as boolean
    for k = Int(scroll/m.pack.tile) to Int((scroll+m.w-1)/m.pack.tile)
        for each layer in ["world","water"]
            key = k.ToStr()
            if layer = "water" then key = key + m.variant
            tile = m.planes[layer].items[key]
            if tile <> invalid
                ' scSyncPlane puts the base poster before the light masks.
                if tile.getChild(0).loadStatus <> "ready" then return false
            end if
        end for
    end for
    return true
end function

' the street: one tile on and off screen at a time, one tile ahead loading
sub scTiles(scroll as float)
    tile = Int(m.pack.tile)
    tiles = m.tileCount
    win = cyTileWindow(scroll, m.w, tile, tile)
    world = {}
    water = {}
    for k = win.first to win.last
        a = cyTileAsset(k, tiles).ToStr()
        e = m.tileIdx["world-" + m.worldVariant + "-" + a]
        if e <> invalid then world[k.ToStr()] = { origin:k*tile, emit:"world-" + m.worldVariant + "-" + a, uri: scUrl(e.file), x: k * tile + e.x, y: e.y, w: e.w, h: e.h, opacity: 1.0 }
        wa = cyWaterTile(a.ToInt(), tiles)
        e = m.tileIdx["water-" + m.variant + "-" + wa.ToStr()]
        if e <> invalid then water[k.ToStr() + m.variant] = { origin:k*tile, emit:"water-" + m.variant + "-" + wa.ToStr(), uri: scUrl(e.file), x: k * tile + e.x, y: e.y, w: e.w, h: e.h, opacity: 1.0 }
    end for
    scSyncPlane("world", world)
    scSyncPlane("water", water)
end sub

' One animation per visible path. SceneGraph handles in-between frames,
' and the half-second tick only adds and removes paths near the camera.
sub scAccents(t as float, scroll as float)
    if m.paths = invalid then return
    live = {}
    scAccentGroup("sky",0,"sky",0,t,scroll,live)
    for i = Int(scroll/m.plan.spacing)-1 to Int((scroll+m.w)/m.plan.spacing)
        origin = i*m.plan.spacing
        if origin+m.plan.spacing > scroll-300
            scAccentGroup(cyDistrict(m.plan,i),i,"world",origin,t,scroll,live)
            scAccentGroup("all",i,"world",origin,t,scroll,live)
        end if
    end for
    gone = []
    for each key in m.items
        if m.items[key].accent = true and live[key] = invalid then gone.Push(key)
    end for
    for each key in gone
        scDropItem(key)
    end for
end sub

sub scAccentGroup(zone as string, i as integer, layer as string, origin as float, t as float, scroll as float, live as object)
    list = m.paths[zone]
    if list = invalid then return
    for each path in list
        v = path.track
        x = origin + v.x
        reach = v.width + 240
        if (not v.night or m.nightLight > 0) and (layer = "sky" or (x > scroll-reach and x < scroll+m.w+reach))
            key = "accent" + i.ToStr() + "_" + path.index.ToStr()
            live[key] = true
            if m.items[key] = invalid
                parent = m.planes["front"].node
                if layer = "sky" then parent = m.atmosphere
                if v.plane = "water" then parent = m.planes["ripples"].node
                g = createObject("roSGNode","Group")
                g.translation = [x-v.width/2,v.y-v.height/2]
                parent.appendChild(g)
                seq = cyAccentPath(v,t,0)
                p = scPoster(g,scUrl(path.file),0,0,v.width,v.height,0)
                p.id = key
                anim = scAnim(v.period,true)
                scInterp(anim,"Vector2D",key+".translation",seq.times,seq.points)
                scInterp(anim,"Float",key+".opacity",seq.times,seq.values)
                g.appendChild(anim)
                anim.control = "start"
                m.items[key] = {node:g,anim:anim,accent:true}
            end if
            if v.night then m.items[key].node.opacity = m.nightLight
        end if
    end for
end sub

' street lamps' light (road()): the roku lights the baked poles itself.
' one in five flickers on its own 47 s loop
sub scLamps(t as float, scroll as float)
    want = {}
    for k = Int((scroll - 300) / 360) to Int((scroll + m.w + 300) / 360)
        lamp = cyStreetLamp(m.plan, k)
        if lamp <> invalid
            if m.season = "normal" and scSprite("jet") <> invalid and cyMod(k*360,m.plan.lap) = 1080 then lamp.bulb = lamp.bulb + 100
            fx = m.fx["lamp-" + lamp.kind.ToStr()]
            if fx <> invalid then want[k.ToStr()] = { uri: "pkg:/images/city/lamp-" + lamp.kind.ToStr() + ".png", x: lamp.bulb - fx.w / 2, y: fx.top, w: fx.w, h: fx.h, opacity: 1.0, id: "lamp_" + k.ToStr(), k: k }
        end if
    end for
    pl = m.planes["lamps"]
    for each key in pl.items
        if not want.DoesExist(key) then scDropItem("flicker" + key)
    end for
    scSyncPlane("lamps", want)
    for each key in want
        k = want[key].k
        if cyLampFlickers(k, m.seed) and not m.items.DoesExist("flicker" + key)
            lp = cyLampLoop(t, k, m.seed)
            anim = scAnim(47, true)
            scInterp(anim, "Float", "lamp_" + key + ".opacity", lp.key, lp.keyValue)
            pl.node.appendChild(anim)
            anim.control = "start"
            m.items["flicker" + key] = { node: invalid, anim: anim, parent: pl.node }
        end if
    end for
end sub

function scAnim(duration as float, rep as boolean) as object
    a = createObject("roSGNode", "Animation")
    a.duration = duration
    a.repeat = rep
    a.easeFunction = "linear"
    return a
end function

function scInterp(anim as object, kind as string, field as string, key as object, values as object) as object
    it = createObject("roSGNode", kind + "FieldInterpolator")
    it.fieldToInterp = field
    it.key = key
    it.keyValue = values
    anim.appendChild(it)
    return it
end function

' drop every item carrying `flag`, except `keep` while it's live
sub scDropFlagged(flag as string, keep as string, live as boolean)
    gone = []
    for each k in m.items
        if m.items[k][flag] = true and (k <> keep or not live) then gone.Push(k)
    end for
    for each k in gone
        scDropItem(k)
    end for
end sub

sub scDropItem(key as string)
    it = m.items[key]
    if it = invalid then return
    if it.anim <> invalid
        it.anim.control = "stop"
        p = it.anim.getParent()
        if p <> invalid then p.removeChild(it.anim)
    end if
    if it.node <> invalid
        p = it.node.getParent()
        if p <> invalid then p.removeChild(it.node)
    end if
    if it.extra <> invalid
        for each n in it.extra
            p = n.getParent()
            if p <> invalid then p.removeChild(n)
        end for
    end if
    m.items.Delete(key)
end sub

' ------------------------------------------------------------ landmarks that hold their place

' the lighthouse with its beam, the liner, the castle hill and the cove
' cabin: on the street plane, sliding against it while their bay or the
' highway passes
sub scLandmarks(t as float, scroll as float)
    di = Int(scroll / m.plan.spacing)
    alive = {}
    for i = di - 1 to di + 1
        d = cyDistrict(m.plan, i)
        xw = i * m.plan.spacing
        win = cyOnScreen(xw, m.plan.block, 0, m.plan, m.w)
        if t >= win.t0 - 1 and t < win.t1
            if d = "beacon" or d = "cruise"
                alive["bay" + i.ToStr()] = true
                if not m.items.DoesExist("bay" + i.ToStr()) then scBay(i, xw, d = "beacon", t, win.t1)
            else if d = "highway"
                alive["castle" + i.ToStr()] = true
                alive["cove" + i.ToStr()] = true
                alive["train" + i.ToStr()] = true
                if not m.items.DoesExist("castle" + i.ToStr()) then scCastle(i, xw, t, win.t1)
                if not m.items.DoesExist("train" + i.ToStr()) then scTrain(i, xw, t)
            end if
        end if
    end for
    gone = []
    for each key in m.items
        it = m.items[key]
        if it.landmark = true and not alive.DoesExist(key) then gone.Push(key)
    end for
    for each key in gone
        scDropItem(key)
    end for
    ' the express rolls on: a new train each 71 s
    for each key in m.items
        it = m.items[key]
        if it.train = true and t >= it.cycleEnd then scTrainCycle(it, t)
    end for
end sub

sub scBay(i as integer, xw as float, beacon as boolean, t as float, t1 as float)
    key = "bay" + i.ToStr()
    g = createObject("roSGNode", "Group")
    g.id = "lm_" + key
    m.planes["mid"].node.appendChild(g)
    extra = []
    if beacon
        lamp = scLandmark("light")
        sp = scSprite(lamp)
        leftEdge = -134.0
        if lamp = "winter-light" then leftEdge = -96.5
        if sp <> invalid then scPoster(g, scUrl(sp.file), leftEdge, 712 - sp.h, sp.w, sp.h, 1)
        if sp <> invalid then scIlluminate(g,lamp,leftEdge,712-sp.h,sp.w,sp.h)
        beam = scPoster(g, "pkg:/images/city/beam.png", 0, 465, 512, 160, 0.85)
        beam.id = "beam_" + key
        beam.scaleRotateCenter = [0,80]
        lp = cyBeamLoop(m.plan, 64)
        sweep = scAnim(m.plan.beaconPeriod,true)
        scInterp(sweep,"Float",beam.id + ".rotation",lp.key,lp.rotation)
        scInterp(sweep,"Vector2D",beam.id + ".scale",lp.key,lp.scale)
        scInterp(sweep,"Float",beam.id + ".opacity",lp.key,lp.opacity)
        ' Mask the beam with the tower only on the far half of its rotation.
        if sp <> invalid
            mask = scPoster(g, scUrl(sp.file), leftEdge, 712 - sp.h, sp.w, sp.h, 1)
            mask.id = "tower_" + key
            scInterp(sweep,"Float",mask.id + ".opacity",[0,0.24,0.26,0.74,0.76,1],[1,1,0,0,1,1])
        end if
        pool = scPoster(g,"pkg:/images/city/glow.png",0,0,268,48,0)
        pool.id = "pool_" + key
        pool.blendColor = "0xFFE9AEFF"
        points = []
        for each f in lp.key
            b = cyBeacon(240 + f * m.plan.beaconPeriod,m.seed,m.plan)
            points.Push([b.dx-134,b.y-24])
        end for
        scInterp(sweep,"Vector2D",pool.id + ".translation",lp.key,points)
        scInterp(sweep,"Float",pool.id + ".opacity",[0,0.25,0.31,0.69,0.75,1],[0,0,0.8,0.8,0,0])
        sea = scSprite("serpent")
        if sea <> invalid
            bearing = (cyHash(i + m.seed + 91)-0.5)*1.3
            target = scPoster(g,scUrl(sea.file),540*Sin(bearing)-83,659+199*Cos(bearing)-sea.h,sea.w,sea.h,0)
            target.id = "serpent_" + key
            reveal = scAnim(m.plan.beaconPeriod * 3,true)
            peak = (1.5 + bearing / 6.2831853) / 3
            scInterp(reveal,"Float",target.id + ".opacity",[0,peak-0.016,peak,peak+0.016,1],[0,0,1,0,0])
            g.appendChild(reveal)
            reveal.control = "start"
            extra.Push(reveal)
        end if
        glow = scPoster(g, "pkg:/images/city/glow.png", -56, 489, 112, 112, 0.8)
        glow.blendColor = "0xFFEAB6FF"
        g.appendChild(sweep)
        sweep.control = "start"
        extra.Push(sweep)
    else
        hull = scLandmark("harbor")
        sp = scSprite(hull)
        if sp <> invalid
            lineY = 738
            if hull = "winter-harbor" then lineY = 726
            scPoster(g, scUrl(sp.file), -398, lineY - sp.h, sp.w, sp.h, 1)
            scIlluminate(g,hull,-398,lineY-sp.h,sp.w,sp.h)
            if hull = "harbor" then scSmoke("stack"+key,-198,521,0.64,g)
            for band = 0 to 1
                strip = scSprite("wake-"+hull+"-"+band.ToStr())
                if strip <> invalid
                    wake = scPoster(g,scUrl(strip.file),-398,lineY,strip.w,strip.h,1)
                    wake.id = "wake"+key+"_"+band.ToStr()
                    drift = scAnim(3.7+band*0.9,true)
                    scInterp(drift,"Vector2D",wake.id+".translation",[0,0.5,1],[[-405,lineY],[-391,lineY+1],[-405,lineY]])
                    g.appendChild(drift)
                    drift.control = "start"
                end if
            end for
        end if
    end if
    fr = cyAnchorFrames("bay", xw, t, t1, m.plan, m.w, 2)
    anim = scSlide(g, "lm_" + key, fr, t1 - t)
    m.items[key] = { node: g, anim: anim, landmark: true, extra: extra }
end sub

' a landmark group slides along its key frames (x on the street plane)
function scSlide(g as object, id as string, fr as object, duration as float) as object
    pts = []
    for each x in fr.keyValue
        pts.Push([x, 0.0])
    end for
    g.translation = pts[0]
    if duration < 0.1 then return invalid
    anim = scAnim(duration, false)
    scInterp(anim, "Vector2D", id + ".translation", fr.key, pts)
    m.planes["mid"].node.appendChild(anim)
    anim.control = "start"
    return anim
end function

sub scCastle(i as integer, xw as float, t as float, t1 as float)
    track = m.plan.rail.track
    for each kind in ["castle", "cove"]
        key = kind + i.ToStr()
        g = createObject("roSGNode", "Group")
        g.id = "lm_" + key
        m.planes["mid"].node.appendChild(g)
        sp = scSprite(scLandmark(kind))
        if kind = "castle"
            if sp <> invalid
                scPoster(g, scUrl(sp.file), -sp.w / 2, sp.top, sp.w, sp.h, 1)
                scIlluminate(g,scLandmark("castle"),-695,sp.top,1390,1390*341/1738)
            end if
        else
            if sp <> invalid
                scPoster(g, scUrl(sp.file), -192, track + 6 - sp.h, sp.w, sp.h, 1)
                scIlluminate(g,scLandmark("cove"),-192,track+6-sp.h,sp.w,sp.h)
                scSmoke("cabin"+key,-39,track-203,0.78,g)
            end if
            glow = scPoster(g, "pkg:/images/city/glow.png", -31, track - 194 - 31, 62, 62, 0.33)
            glow.blendColor = "0xFFB661FF"
        end if
        fr = cyAnchorFrames(kind, xw, t, t1, m.plan, m.w, 2)
        anim = scSlide(g, "lm_" + key, fr, t1 - t)
        m.items[key] = { node: g, anim: anim, landmark: true }
    end for
end sub

' the express on the arches, clipped to its district like the web's
sub scTrain(i as integer, xw as float, t as float)
    key = "train" + i.ToStr()
    track = m.plan.rail.track
    clip = createObject("roSGNode", "Group")
    clip.translation = [xw, 0]
    ' the web draws the tunnel portals at both ends (x + 494, x + block -
    ' 494) over the train; they're in the baked street here, under it, so
    ' the train is cut at the bores instead and runs into the hill
    clip.clippingRect = [464, 0, m.plan.block - 928, 949]
    m.planes["front"].node.appendChild(clip)
    g = createObject("roSGNode", "Group")
    g.id = "tr_" + key
    clip.appendChild(g)
    scSteam(g,key,track)
    coaches = []
    bar = scRect(g, 320, track - 14, 5 * 384, 5, "0x100D29FF")
    cs = scSprite(scLandmark("coach"))
    for c = 0 to 4
        if cs <> invalid
            coach = createObject("roSGNode","Group")
            g.appendChild(coach)
            coaches.Push(coach)
            scPoster(coach,scUrl(cs.file),361+c*384,track-cs.h,cs.w,cs.h,1)
            scIlluminate(coach,scLandmark("coach"),361+c*384,track-cs.h,cs.w,cs.h)
        end if
    end for
    es = scSprite(scLandmark("engine"))
    if es <> invalid then scPoster(g, scUrl(es.file), 0, track - es.h, es.w, es.h, 1)
    if es <> invalid then scIlluminate(g,scLandmark("engine"),0,track-es.h,es.w,es.h)
    lampGlow = scPoster(g, "pkg:/images/city/glow.png", 34 - 44, track - 59 - 44, 88, 88, 0.6)
    lampGlow.blendColor = "0xFFCE70FF"
    it = { node: clip, anim: invalid, landmark: true, train: true, xw: xw, g: g, coaches: coaches, bar: bar, cycleEnd: 0.0 }
    m.items[key] = it
    scTrainCycle(it, t)
end sub

sub scTrainCycle(it as object, t as float)
    ex = cyExpress(t, it.xw, m.plan)
    for c = 0 to it.coaches.Count() - 1
        it.coaches[c].visible = c < ex.coaches
    end for
    it.bar.width = ex.coaches * 384
    if it.anim <> invalid
        it.anim.control = "stop"
        it.node.removeChild(it.anim)
    end if
    ' g sits inside the clip group, which already stands at the district
    a = ex.head - it.xw
    b = a - ex.left * m.plan.rail.speed
    it.g.translation = [a, 0]
    anim = scAnim(ex.left, false)
    scInterp(anim, "Vector2D", it.g.id + ".translation", [0.0, 1.0], [[a, 0.0], [b, 0.0]])
    it.node.appendChild(anim)
    anim.control = "start"
    it.anim = anim
    it.cycleEnd = t + ex.left
end sub

' ------------------------------------------------------------ the saucer and its cow (city-life herd)

sub scHerd(t as float, scroll as float)
    ev = invalid
    if m.pack.events <> invalid then ev = m.pack.events.herd
    if ev = invalid then return
    n = m.plan.route.Count()
    di = Int(scroll / m.plan.spacing)
    for i = di - 1 to di + 1
        key = "herd" + i.ToStr()
        if Int(cyMod(i, n)) = Int(ev.district)
            xw = i * m.plan.spacing
            u = xw + (ev.x - ev.district * m.plan.spacing)
            sx = u - scroll
            near = sx > -260 and sx < m.w + 260
            if near and not m.items.DoesExist(key) then scHerdMake(key, u, ev, xw)
            if not near and m.items.DoesExist(key) then scDropItem(key)
            it = m.items[key]
            if it <> invalid and it.anim = invalid
                age = cyHerdAge(t, xw, m.plan, m.w)
                if age >= -14.5 and age < 13.5 then scHerdVisit(it, t, age)
            end if
        end if
    end for
end sub

sub scHerdMake(key as string, u as float, ev as object, xw as float)
    flip = ""
    if ev.flip = true then flip = "-m"
    sp = scSprite("cow-" + Int(ev.id).ToStr() + flip)
    g = createObject("roSGNode", "Group")
    m.planes["front"].node.appendChild(g)
    it = { node: g, anim: invalid, u: u, y: ev.y, xw: xw, key: key }
    if sp <> invalid
        cow = scPoster(g, scUrl(sp.file), u - sp.w / 2, ev.y - sp.h, sp.w, sp.h, 1)
        cow.id = "cow_" + key
        cow.scaleRotateCenter = [sp.w / 2, sp.h / 2]
        it.cowW = sp.w
        it.cowH = sp.h
    end if
    tractor = scPoster(g, "pkg:/images/city/tractor.png", u - 84, ev.y - 320, 168, 320, 0)
    tractor.id = "tractor_" + key
    us = scSprite("ufo")
    if us <> invalid
        ufo = scPoster(g, scUrl(us.file), u - us.w / 2, -400, us.w, us.h, 1)
        ufo.id = "ufo_" + key
        it.ufoW = us.w
        it.ufoH = us.h
    end if
    glow = scPoster(g, "pkg:/images/city/glow.png", u - 45, -400, 90, 90, 0.65)
    glow.id = "uglow_" + key
    glow.blendColor = "0x77FFF0FF"
    m.items[key] = it
end sub

' the visit, as key frames every quarter second of its age from now to +14
sub scHerdVisit(it as object, t as float, age as float)
    if it.cowW = invalid or it.ufoW = invalid then return
    a0 = age
    if a0 < -14 then a0 = -14
    span = 14 - a0
    if span < 0.5 then return
    keys = []
    cowT = []
    cowR = []
    ufoT = []
    glowT = []
    beamT = []
    beamS = []
    beamA = []
    steps = Int(span / 0.25)
    if steps < 2 then steps = 2
    aspect = it.cowH / it.cowW
    for s = 0 to steps
        f = s / steps
        a = a0 + f * span
        tt = t + (a - age)
        p = cyHerdPose(a, tt, it.cowW, aspect)
        keys.Push(f)
        cowT.Push([it.u - it.cowW / 2, it.y - it.cowH + p.cowDy])
        cowR.Push(p.cowRot)
        b = it.u + p.ufoDx
        v = it.y + p.ufoDy
        ufoT.Push([b - it.ufoW / 2, v + 8 - it.ufoH])
        glowT.Push([b - 45, v - 45])
        beamT.Push([b - 84, v])
        sc = (it.y - v) / 320
        if sc < 0.01 then sc = 0.01
        beamS.Push([1.0, sc])
        beamA.Push(p.beam * 0.9)
    end for
    anim = scAnim(span, false)
    k = it.key
    scInterp(anim, "Vector2D", "cow_" + k + ".translation", keys, cowT)
    scInterp(anim, "Float", "cow_" + k + ".rotation", keys, cowR)
    scInterp(anim, "Vector2D", "ufo_" + k + ".translation", keys, ufoT)
    scInterp(anim, "Vector2D", "uglow_" + k + ".translation", keys, glowT)
    scInterp(anim, "Vector2D", "tractor_" + k + ".translation", keys, beamT)
    scInterp(anim, "Vector2D", "tractor_" + k + ".scale", keys, beamS)
    scInterp(anim, "Float", "tractor_" + k + ".opacity", keys, beamA)
    it.node.appendChild(anim)
    anim.control = "start"
    it.anim = anim
end sub

' ------------------------------------------------------------ the street find

sub scFindTick(t as float)
    f = cyFind(t, m.seed, m.plan, m.w)
    if f = invalid then return
    key = "find" + f.turn.ToStr()
    live = t >= f.born and t < f.born + f.duration
    scDropFlagged("find", key, live)
    if not live or m.items.DoesExist(key) then return
    sp = scSprite("find-" + f.id.ToStr())
    if sp = invalid then return
    p = createObject("roSGNode","Group")
    p.opacity = 0
    m.planes["front"].node.appendChild(p)
    firstPoster = scPoster(p, scUrl(sp.file), f.xw - sp.w / 2, f.y - sp.h, sp.w, sp.h, 1)
    p.id = "fd_" + key
    m.findLabel.text = "Find: " + f.name
    other = cyFind(t,m.seed,m.plan,m.w,true)
    if other <> invalid
        piece = scSprite("find-" + other.id.ToStr())
        if piece <> invalid
            secondPoster = scPoster(p,scUrl(piece.file),other.xw-piece.w/2,other.y-piece.h,piece.w,piece.h,1)
            m.findLabel.text = "Find: " + f.name + "  &  " + other.name
        end if
    end if
    phase = t - f.born
    keys = []
    vals = []
    for s = 0 to 10
        ph = phase + (f.duration - phase) * s / 10
        keys.Push(s / 10.0)
        vals.Push(cyFindAlpha(ph, f.duration))
    end for
    anim = scAnim(f.duration - phase, false)
    scInterp(anim, "Float", "fd_" + key + ".opacity", keys, vals)
    m.findLabel.id = "findLabel"
    scInterp(anim, "Float", "findLabel.opacity", keys, vals)
    m.top.appendChild(anim)
    anim.control = "start"
    m.items[key] = { node: p, anim: anim, find: true }
end sub

' ------------------------------------------------------------ the marquee

sub onMarquee()
    if not m.built then return
    scDropFlagged("marquee", "", false)
end sub

' what's playing, on the cinema's marquee (journey.ts city(): title)
sub scMarquee(scroll as float)
    title = m.top.marquee
    if title = "" and m.top.boards <> invalid
        if m.top.boards.Count() > 0 then title = m.top.boards[0].title
    end if
    if title = invalid or title = "" then return
    di = Int(scroll / m.plan.spacing)
    for i = di - 1 to di + 1
        key = "mq" + i.ToStr()
        if cyDistrict(m.plan, i) = "downtown" and not m.items.DoesExist(key)
            xw = i * m.plan.spacing
            g = createObject("roSGNode", "Group")
            m.planes["front"].node.appendChild(g)
            bounds = {normal:[951,768], christmas:[954,771], halloween:[965,779], thanksgiving:[959,776], fireworks:[959,781]}
            panel = bounds[m.season]
            board = scSprite("letterboard")
            if m.season = "normal" and board <> invalid
                panel = [949,776]
                scPoster(g,scUrl(board.file),xw+841,777,217,26,1)
            else
                scRect(g, xw + panel[0] - 112, panel[1], 224, 28, "0xFFF0C8FF")
            end if
            scLabel(g, title, xw + panel[0] - 108, panel[1], 216, 28, "Bold", 19, "0x100D29FF", "center")
            m.items[key] = { node: g, anim: invalid, marquee: true }
        end if
    end for
end sub

' ------------------------------------------------------------ things that pass overhead

sub scSkyPass(t as float)
    sp = cySkyPass(t, m.plan)
    key = "sky" + sp.turn.ToStr()
    live = sp.progress >= 0 and sp.progress <= 1
    scDropFlagged("sky", key, live)
    if not live or m.items.DoesExist(key) then return
    s = scSprite("sky-" + sp.id.ToStr())
    if s = invalid then return
    ax = s.w / 2
    ay = s.h / 2
    if sp.id = 0 and scSprite("jet") <> invalid
        s = scSprite("jet")
        ax = s.ax
        ay = s.ay - 34
    end if
    p = scPoster(m.skyActors, scUrl(s.file), 0, 0, s.w, s.h, 0.74)
    p.id = "sk_" + key
    p.scaleRotateCenter = [ax,ay]
    if sp.id = 0 then p.rotation = 0.035
    keys = []
    path = []
    rot = []
    left = sp.duration * (1 - sp.progress)
    for i = 0 to 12
        f = i / 12.0
        pr = sp.progress + (1 - sp.progress) * f
        tt = t + left * f
        at = cySkyAt2(sp.id, pr, tt, m.w)
        keys.Push(f)
        path.Push([at.x - ax, at.y - ay])
        rot.Push(-tt * 0.08)
    end for
    p.translation = path[0]
    anim = scAnim(left, false)
    scInterp(anim, "Vector2D", "sk_" + key + ".translation", keys, path)
    if sp.id = 1 then scInterp(anim, "Float", "sk_" + key + ".rotation", keys, rot)
    m.skyActors.appendChild(anim)
    anim.control = "start"
    m.items[key] = { node: p, anim: anim, sky: true }
end sub

' the geese (migration())
sub scFlock(t as float)
    f = cyFlock(t, m.seed)
    key = "flock" + f.turn.ToStr()
    live = t >= f.start and t <= f.start + f.duration
    scDropFlagged("flock", key, live)
    if not live or m.items.DoesExist(key) then return
    g = createObject("roSGNode", "Group")
    g.id = "fl_" + key
    g.opacity = 0.69
    m.skyActors.appendChild(g)
    for j = 0 to f.count - 1
        rank = Int((j + 1) / 2)
        dy = -18
        if j mod 2 = 1 then dy = 18
        u = -rank * 38 * f.dir
        if scSprite("goose-0") <> invalid
            wing = createObject("roSGNode","Group")
            wing.scale = [f.dir,1]
            wing.translation = [u,f.y + rank * dy + 34]
            g.appendChild(wing)
            scFrames(wing,key + "_" + j.ToStr(),"goose-",1 + 0.04*j)
        else
            scPoster(g, "pkg:/images/city/bird.png", u - 11, f.y + rank * dy - 4, 22, 8, 1)
        end if
    end for
    p0 = (t - f.start) / f.duration
    a = -320 + p0 * (m.w + 640)
    b = m.w + 320
    if f.dir < 0
        a = m.w - a
        b = -320
    end if
    g.translation = [a, 0]
    anim = scAnim(f.start + f.duration - t, false)
    scInterp(anim, "Vector2D", "fl_" + key + ".translation", [0.0, 1.0], [[a, 0.0], [b, 0.0]])
    m.skyActors.appendChild(anim)
    anim.control = "start"
    m.items[key] = { node: g, anim: anim, flock: true }
end sub

' the banner pass (city-life banner()): the biplane towing SOUL CITY, or
' a flying car, or a balloon
sub scBanner(t as float)
    b = cyBannerPass(t, m.seed, m.plan)
    key = "banner" + b.n.ToStr()
    live = t >= b.start and t <= b.start + b.duration
    scDropFlagged("banner", key, live)
    if not live or m.items.DoesExist(key) then return
    g = createObject("roSGNode", "Group")
    g.id = "bn_" + key
    m.skyActors.appendChild(g)
    if b.kind = "plane"
        sp = scSprite("aviator")
        if sp <> invalid
            scPoster(g,scUrl(sp.file),-sp.ax,48-sp.ay,sp.w,sp.h,1)
        else
            sp = scSprite("biplane")
            if sp <> invalid then scPoster(g, scUrl(sp.file), -sp.w / 2, 48 - sp.h, sp.w, sp.h, 1)
        end if
        scRect(g, 122, -23, 243, 46, "0xB53331FF")
        scRect(g, 122, -19, 243, 38, "0xFFEDBFFF")
        word = "SOUL CITY"
        for k = 0 to Len(word) - 1
            ch = Mid(word, k + 1, 1)
            if ch <> " " then scLabel(g, ch, 122 + 19 + 25 * k - 12, -21, 24, 40, "Bold", 30, "0x782434FF", "center")
        end for
    else
        name = "cameo-balloon"
        if b.kind = "car" then name = "cameo-car"
        sp = scSprite(name)
        if sp <> invalid then scPoster(g, scUrl(sp.file), -sp.w / 2, -sp.h, sp.w, sp.h, 1)
        if b.kind = "car" then g.rotation = -0.09
    end if
    keys = []
    path = []
    for i = 0 to 12
        f = i / 12.0
        tt = t + (b.start + b.duration - t) * f
        a = (tt - b.start) / b.duration
        if b.kind = "plane"
            path.Push([m.w + 110 - (m.w + 640) * a, 151 + 19 * Sin(tt * 0.38)])
        else if b.kind = "car"
            path.Push([m.w + 140 - (m.w + 280) * a, 324 - a * 177])
        else
            path.Push([m.w + 140 - (m.w + 280) * a, 238 + 17 * Sin(tt * 0.41)])
        end if
        keys.Push(f)
    end for
    g.translation = path[0]
    anim = scAnim(b.start + b.duration - t, false)
    scInterp(anim, "Vector2D", "bn_" + key + ".translation", keys, path)
    m.skyActors.appendChild(anim)
    anim.control = "start"
    m.items[key] = { node: g, anim: anim, banner: true }
end sub

' ------------------------------------------------------------ traffic

' each lane is a plane sliding at the lane's speed; cars are dealt to
' its slots exactly as the web deals them
sub scTraffic(t as float)
    taken = {}
    drivers = {}
    for each id in m.drivers
        taken[Mid(m.drivers[id],7)] = true
    end for
    for li = 0 to m.plan.lanes.Count() - 1
        lane = m.plan.lanes[li]
        dir = 1
        if lane.speed < 0 then dir = -1
        travel = t * lane.speed
        groundY = 1080 - lane.groundOffset
        want = {}
        g = cyTrafficGroups(lane, t, m.w)
        for gi = g.first to g.last
            xs = cyTrafficGroup(gi, lane, m.seed)
            for s = 0 to 3
                x = xs[s]
                sx = x + travel
                if sx > -340 and sx < m.w + 340
                    slot = gi * 4 + s
                    sp = scDriver(slot, li, dir, taken, drivers)
                    if sp <> invalid then want[slot.ToStr()] = { driver:true,dir:dir,ground:groundY,uri: scUrl(sp.file), x: x - sp.ax, y: groundY - sp.ay, w: sp.w, h: sp.h, opacity: 1.0 }
                end if
            end for
        end for
        scSyncPlane("lane" + li.ToStr(), want)
    end for
    m.drivers = drivers
end sub

' ------------------------------------------------------------ sound and keys

' the pack's music is PCM in a WAV container. roku's players disagree on the
' streamFormat that takes it, so try each in turn until one plays
sub scPlayAmbient()
    if m.audio = invalid or m.audioFormats = invalid or m.audioFormats.Count() = 0 then return
    fmt = m.audioFormats.Shift()
    c = createObject("roSGNode", "ContentNode")
    file = m.pack.audio
    if fmt = "mp3" and LCase(Right(file, 4)) = ".wav" then file = Left(file, Len(file) - 4) + ".mp3"
    c.url = cyPackUrl(m.packBase, file, m.pack.version)
    c.streamFormat = fmt
    ' the remote address refuses a request without the device token
    ' (remote_browser_needs_login): the music carries it, like the art
    if rkIsOwnServer(c.url)
        agent = rkArtAgent()
        if agent <> invalid then m.audio.setHttpAgent(agent)
    end if
    m.audio.content = c
    m.audio.loop = true
    m.audio.control = "play"
end sub

sub onAudioState()
    if m.audio = invalid then return
    st = m.audio.state
    if st = "error"
        print "soul city music: "; m.audio.errorMsg
        scPlayAmbient()
    end if
end sub

sub onAmbient()
    if not m.built then return
    if m.top.ambient and m.top.running and m.pack <> invalid and m.pack.audio <> invalid
        if m.audio = invalid
            m.audio = createObject("roSGNode", "Audio")
            m.top.appendChild(m.audio)
            m.audio.observeField("state", "onAudioState")
            ' the server makes an mp3 of the pack's wav (rokus played no sound from
            ' the wav); an older server answers 404 for it and the wav is tried
            m.audioFormats = ["mp3", "pcm", "wav"]
            scPlayAmbient()
        end if
    else if m.audio <> invalid
        m.audio.control = "stop"
        m.top.removeChild(m.audio)
        m.audio = invalid
    end if
end sub

' any key wakes it: the host closes it and the key does nothing else
function onKeyEvent(key as string, press as boolean) as boolean
    if not m.top.running then return false
    if cyWakes(true, press) then m.top.wake = true
    return true
end function

sub scSelectSeason(data as object)
    m.plan = cyPlan(data.plan)
    if data.seed <> invalid then m.seed = Int(data.seed)
    m.tileIdx = {}
    for each e in data.layers
        m.tileIdx[e.layer + "-" + e.variant + "-" + Int(e.i).ToStr()] = e
    end for
    m.drivers = {}
    m.season = "normal"
    m.worldVariant = "night"
    m.tileCount = Int(data.tiles)
    dt = createObject("roDateTime")
    dt.ToLocalTime()
    weekday = (Int(dt.AsSeconds() / 86400) + 4) mod 7
    name = cySeason(dt.GetMonth(), dt.GetDayOfMonth(), weekday)
    if data.seasons <> invalid and name <> "normal" and m.tileCount = 36
        complete = data.seasons[name] = 42
        for i = 0 to 41
            if m.tileIdx["world-" + name + "-" + i.ToStr()] = invalid then complete = false
        end for
        if complete
            m.season = name
            m.worldVariant = name
            m.tileCount = 42
            m.plan.route = ["downtown","neighborhood","beacon","valley","holiday","highway","cruise"]
            m.plan = cyPlanDerived(m.plan)
        end if
    end if
    m.paths = invalid
    if data.motion <> invalid
        m.paths = {}
        for n = 0 to data.motion.Count()-1
            v = data.motion[n]
            if (not v.winter or m.season = "christmas") and v.period > 0 and v.frames.Count() = 25
                art = data.sprites["emit-motion-"+v.ink]
                if art <> invalid
                    if m.paths[v.zone] = invalid then m.paths[v.zone] = []
                    m.paths[v.zone].Push({track:v,file:art.file,index:n})
                end if
            end if
        end for
    end if
    m.vents = []
    if data.chimneys <> invalid
        if data.chimneys[m.season] <> invalid then m.vents = data.chimneys[m.season]
    end if
end sub

function scDriver(slot as integer, li as integer, dir as integer, taken as object, drivers as object) as dynamic
    id = li.ToStr() + "_" + slot.ToStr()
    key = m.drivers[id]
    if key = invalid
        base = cyVehicle(slot, dir, m.seed, li)
        localKey = cyLocalCar(m.plan, slot, m.seed, li, m.season)
        if Instr(1, base, "visitors") > 0 then localKey = ""
        key = localKey
        if key = "" or scSprite(key) = invalid or taken[Mid(key,7)] = true then key = base
        for offset = 1 to 32
            if taken[Mid(key,7)] <> true then exit for
            key = cyVehicle(slot + offset, dir, m.seed, li)
        end for
        if taken[Mid(key,7)] = true then return invalid
    end if
    drivers[id] = key
    taken[Mid(key,7)] = true
    if m.season = "christmas"
        winter = scSprite("winter-" + key)
        if winter <> invalid then return winter
    end if
    return scSprite(key)
end function

' Only keep actors near the viewport. The front plane handles camera motion.
sub scStreetLife(scroll as float,t as float)
    live = {}
    if scSprite("bike-0") <> invalid
        live.cyclist = true
        if m.items.cyclist = invalid
            bike = createObject("roSGNode","Group")
            bike.id = "cyclist"
            m.weather.appendChild(bike)
            scFrames(bike,"cycle","bike-",1.46)
            ride = scAnim(65,true)
            scInterp(ride,"Vector2D","cyclist.translation",[0,1],[[-100,969],[5300,969]])
            m.weather.appendChild(ride)
            ride.control = "start"
            m.items.cyclist = {node:bike,anim:ride,street:true}
        end if
    end if
    for section = Int(scroll / m.plan.spacing)-1 to Int((scroll + m.w + 2400) / m.plan.spacing)
        zone = cyDistrict(m.plan,section)
        origin = section * m.plan.spacing
        if zone = "neighborhood" and m.season = "normal" and origin + 650 > scroll and scSprite("door-0") <> invalid
            key = "porch" + section.ToStr()
            live[key] = true
            if m.items[key] = invalid then scPorch(key,origin)
        else if zone = "downtown" and m.season = "normal" and origin + 1800 > scroll
            key = "neon" + section.ToStr()
            live[key] = true
            if m.items[key] = invalid then scNeon(key,origin)
        end if
        if (zone = "beacon" or zone = "cruise") and origin+m.plan.block > scroll
            key = "ripples" + section.ToStr()
            live[key] = true
            if m.items[key] = invalid then scRipples(key,origin)
        else if zone = "highway" and scSprite("gull-0") <> invalid
            x = origin + m.plan.block + 1190
            if x > scroll-550 and x < scroll+m.w+550
                key = "gulls" + section.ToStr()
                live[key] = true
                if m.items[key] = invalid then scGulls(key,x,t)
            end if
        end if
    end for
    for lap = Int((scroll - 300) / m.plan.lap) to Int((scroll + m.w + 300) / m.plan.lap)
        n = 0
        for each vent in m.vents
            n = n + 1
            x = lap * m.plan.lap + vent[0]
            if x > scroll - 200 and x < scroll + m.w + 200
                key = "vent" + lap.ToStr() + "_" + n.ToStr()
                live[key] = true
                if m.items[key] = invalid then scSmoke(key, x, vent[1], vent[2])
            end if
        end for
    end for
    if scSprite("walk-0-0") <> invalid
        styles = 6
        if scSprite("walk-15-0") <> invalid then styles = 16
        if scSprite("walk-47-0") <> invalid then styles = 48
        for section = Int(scroll/m.plan.spacing)-1 to Int((scroll+m.w)/m.plan.spacing)
            zone = cyDistrict(m.plan,section)
            origin = section*m.plan.spacing
            pathX = -1
            if zone = "downtown" then pathX = 117
            if zone = "valley" and m.season = "normal" then pathX = 228
            if zone = "cruise" then pathX = 1490
            x = origin + m.plan.block + pathX
            if pathX >= 0 and x > scroll-500 and x < scroll+m.w+100
                slot = section
                if m.season <> "normal" then slot = section - Int((section+2)/7)
                key = "path" + section.ToStr()
                live[key] = true
                pace = m.plan.speed + m.plan.motion.pathPace
                if m.items[key] = invalid then scWalk(key,x,slot,styles,pace,415,t*pace+slot*8,[[-23,-1,4]],958)
            end if
            if zone = "holiday" and m.pack.visitors <> invalid
                guests = m.pack.visitors[m.season]
                if guests <> invalid
                    for n = 0 to guests.Count()-1
                        v = guests[n]
                        x = origin + cyVisitorX(v,t)
                        if x > scroll-360 and x < scroll+m.w+360
                            key = "guest"+section.ToStr()+"_"+n.ToStr()
                            live[key] = true
                            if m.items[key] = invalid then scVisitor(key,v,x,t)
                        end if
                    end for
                end if
            end if
            if zone = "holiday" and m.season = "fireworks"
                for i = 0 to 8
                    p = cyParade(m.plan,i)
                    x = origin + p.startX + cyMod(t*p.pace+i*907,6100)*p.facing
                    if x > scroll-150 and x < scroll+m.w+150
                        key = "parade" + section.ToStr() + "_" + i.ToStr()
                        live[key] = true
                        if m.items[key] = invalid then scParade(key,origin,i,styles,t)
                    end if
                end for
            end if
        end for
        for k = Int((scroll - 360) / 360) to Int((scroll + m.w + 100) / 360)
            zone = cyDistrict(m.plan, Int(k * 360 / m.plan.spacing))
            if (zone = "downtown" or zone = "neighborhood") and cyMod(k * 360, m.plan.spacing) < m.plan.block
                key = "walk" + k.ToStr()
                live[key] = true
                if m.items[key] = invalid
                    extent = 210
                    if cyMod(k,18) = 3 then extent = 112
                    pace = cyStreetPace(m.plan,k,m.seed)
                    guests = []
                    if cyMod(k,3) <> 1 then guests.Push([-27,3,97])
                    if zone = "downtown" and k mod 2 = 0 then guests.Push([45,-3,173])
                    scWalk(key,k*360+61,k+m.seed,styles,pace,extent,t*pace+k*75,guests,962)
                end if
            end if
        end for
    end if
    gone = []
    for each key in m.items
        if m.items[key].street = true and live[key] = invalid then gone.Push(key)
    end for
    for each key in gone
        scDropItem(key)
    end for
end sub

sub scSmoke(key as string, x as float, y as float, size as float, parent = invalid as dynamic)
    g = createObject("roSGNode","Group")
    if parent = invalid
        m.planes["front"].node.appendChild(g)
    else
        parent.appendChild(g)
    end if
    wind = 39
    if m.top.forecast <> invalid
        if m.top.forecast.scene = "wind" then wind = 108
    end if
    g.translation = [x,y]
    g.scale = [size,size]
    anim = scAnim(6.2, true)
    for i = 0 to 5
        p = scPoster(g,"pkg:/images/city/glow.png",-30,-30,60,60,0)
        p.id = key + "_" + i.ToStr()
        p.scaleRotateCenter = [30,30]
        times = []
        points = []
        sizes = []
        opacity = []
        for j = 0 to 12
            a = cyMod(j + i * 2, 12) / 12
            times.Push(j / 12)
            points.Push([a * (wind + 13*Sin(a*6+i)) - 30, -30 - a * 117])
            sizes.Push([0.3 + a, 0.3 + a])
            opacity.Push(0.54 * (1-a) * (1-a) * cyMin(1, a * 12))
        end for
        scInterp(anim,"Vector2D",p.id + ".translation",times,points)
        scInterp(anim,"Vector2D",p.id + ".scale",times,sizes)
        scInterp(anim,"Float",p.id + ".opacity",times,opacity)
    end for
    g.appendChild(anim)
    anim.control = "start"
    if parent = invalid then m.items[key] = {node:g, anim:anim, street:true}
end sub

' Move a group along the pavement, mirroring only the people inside it.
' A new group starts at the live journey time even after a tile reload.
sub scWalk(key as string, x as float, style as integer, styles as integer, pace as float, extent as float, distance as float, companions as object, y as float)
    g = createObject("roSGNode","Group")
    g.id = key
    m.planes["front"].node.appendChild(g)
    period = 2 * extent
    anim = scAnim(period / pace,true)
    d = cyMod(distance,period)
    initial = cyTravel(d,extent)
    turn = (extent - cyMod(d,extent)) / period
    times = [0.0]
    points = [[x + initial.offset,y]]
    flips = [0.0]
    scales = [[initial.facing,1]]
    dir = initial.facing
    for j = 0 to 1
        at = turn + j * 0.5
        if at < 1
            turnX = x
            if dir > 0 then turnX = x + extent
            times.Push(at)
            points.Push([turnX,y])
            if at > 0.0001
                flips.Push(at - 0.0001)
                scales.Push([dir,1])
            end if
            dir = -dir
            flips.Push(at)
            scales.Push([dir,1])
        end if
    end for
    times.Push(1.0)
    points.Push(points[0])
    flips.Push(1.0)
    scales.Push([dir,1])
    scInterp(anim,"Vector2D",key + ".translation",times,points)
    people = [[0,0,0]]
    for each companion in companions
        people.Push(companion)
    end for
    for each person in people
        id = Int(cyMod(style+person[2],styles))
        actor = createObject("roSGNode","Group")
        actor.id = key + "_p" + person[2].ToStr()
        actor.translation = [person[0],person[1]]
        g.appendChild(actor)
        scFrames(actor,actor.id,"walk-" + id.ToStr() + "-",6.2831853*6.6*(0.91+0.25*cyHash(id+74))/pace)
        scInterp(anim,"Vector2D",actor.id + ".scale",flips,scales)
    end for
    m.planes["front"].node.appendChild(anim)
    anim.control = "start"
    m.items[key] = {node:g,anim:anim,street:true}
end sub

' Keep the artwork anchored at its feet and let the camera plane carry
' the actor. The scheduler removes offscreen actors before their path wraps.
sub scVisitor(key as string, v as object, x as float, t as float)
    g = createObject("roSGNode","Group")
    g.id = key
    g.translation = [x,v.y]
    g.scale = [v.facing,1]
    m.planes["front"].node.appendChild(g)
    pose = createObject("roSGNode","Group")
    pose.id = key+"_pose"
    g.appendChild(pose)
    scFrames(pose,key,v.actor+"-",v.period)
    height = 0
    if v.actor = "ghost" then height = 42
    if v.actor = "sleigh" or v.actor = "balloon" then height = 24
    if height > 0
        sway = scAnim(v.period,true)
        times = []
        points = []
        for i = 0 to 16
            times.Push(i/16)
            points.Push([0,height*Sin((t/v.period+i/16)*6.2831853+v.phase)])
        end for
        scInterp(sway,"Vector2D",pose.id+".translation",times,points)
        g.appendChild(sway)
        sway.control = "start"
    end if
    anim = invalid
    if v.span > 0 and v.speed > 0
        anim = scAnim(v.span/v.speed,false)
        scInterp(anim,"Vector2D",key+".translation",[0,1],[[x,v.y],[x+v.span*v.facing,v.y]])
        m.planes["front"].node.appendChild(anim)
        anim.control = "start"
    end if
    m.items[key] = {node:g,anim:anim,street:true}
end sub

sub scParade(key as string, origin as float, i as integer, styles as integer, t as float)
    p = cyParade(m.plan,i)
    g = createObject("roSGNode","Group")
    g.id = key
    g.scale = [p.facing,1]
    m.planes["front"].node.appendChild(g)
    id = i mod styles
    scFrames(g,key,"walk-"+id.ToStr()+"-",6.2831853*6.6*(0.91+0.25*cyHash(id+74))/p.pace)
    anim = scAnim(6100/p.pace,true)
    phase = cyMod(t*p.pace+i*907,6100)/6100
    a = origin + p.startX
    b = a + 6100*p.facing
    y = 924 + (i mod 3)*10
    x = a + (b-a)*phase
    if phase > 0.0001 and phase < 0.9999
        scInterp(anim,"Vector2D",key+".translation",[0,1-phase-0.00001,1-phase,1],[[x,y],[b,y],[a,y],[x,y]])
    else
        scInterp(anim,"Vector2D",key+".translation",[0,1],[[a,y],[b,y]])
    end if
    m.planes["front"].node.appendChild(anim)
    anim.control = "start"
    m.items[key] = {node:g,anim:anim,street:true}
end sub

sub scFrames(g as object, key as string, prefix as string, period as float)
    ' Let the clock run behind a single gate until every pose is decoded.
    poses = createObject("roSGNode","Group")
    g.appendChild(poses)
    gate = {node:poses, remaining:0}
    frames = scAnim(period,true)
    for i = 0 to 7
        sp = scSprite(prefix + i.ToStr())
        if sp = invalid then return
        p = scPoster(poses,scUrl(sp.file),-sp.ax,-sp.ay,sp.w,sp.h,0,gate)
        p.id = key + "_" + i.ToStr()
        times = []
        opacity = []
        for j = 0 to 8
            if j > 0
                times.Push(j / 8 - 0.001)
                opacity.Push(value)
            end if
            value = 0.0
            if (j mod 8) = i then value = 1.0
            times.Push(j / 8)
            opacity.Push(value)
        end for
        scInterp(frames,"Float",p.id + ".opacity",times,opacity)
    end for
    g.appendChild(frames)
    frames.control = "start"
end sub


' Two repeating bands per depth keep the flake count and animation cost bounded.
sub scSnow(scroll as float)
    mode = ""
    if m.top.forecast <> invalid then mode = m.top.forecast.scene
    if mode = "wind" and m.season = "christmas" then mode = "snow"
    active = mode = "rain" or mode = "snow" or mode = "wind"
    if not active and m.season = "christmas" then mode = "snow"
    if m.items.snow <> invalid
        if m.items.snow.mode <> mode then scDropItem("snow")
    end if
    if not active and m.season <> "christmas" then return
    center = 4 * m.plan.spacing + m.plan.block / 2
    distance = Abs(cyMod(scroll + m.w / 2 - center + m.plan.lap / 2, m.plan.lap) - m.plan.lap / 2)
    fade = cyWinterSnow(distance,m.w)
    if active then fade = 1
    if fade <= 0
        if m.items.snow <> invalid then scDropItem("snow")
        return
    end if
    if m.items.snow = invalid
        g = createObject("roSGNode","Group")
        m.weather.appendChild(g)
        for depth = 0 to 1
            band = createObject("roSGNode","Group")
            band.id = "snowBand" + depth.ToStr()
            g.appendChild(band)
            count = 33
            if mode = "snow" then count = 72
            for i = 0 to count - 1
                x = cyHash(i + depth * 79) * 2140
                y = cyHash(i + depth * 73 + 94) * 1080
                size = 2 + depth * 2
                for row = -1 to 0
                    dropH = size
                    dropW = size
                    if mode = "rain"
                        dropW = 1
                        dropH = 15
                    else if mode = "wind"
                        dropW = 9
                        dropH = 2
                    end if
                    flake = scRect(band,x - 200 * row,y + row * 1080,dropW,dropH,"0xFAF8FFFF")
                    if mode = "wind" then flake.color = "0xDBA461AA"
                    flake.opacity = 0.34 + depth * 0.32
                end for
            end for
            duration = 23 - 10 * depth
            if mode = "rain" then duration = 3 - depth
            anim = scAnim(duration,true)
            scInterp(anim,"Vector2D",band.id + ".translation",[0.0,0.5,1.0],[[0,0],[-100,540],[-200,1080]])
            g.appendChild(anim)
            anim.control = "start"
        end for
        m.items.snow = {node:g,anim:invalid,mode:mode}
    end if
    m.items.snow.node.opacity = fade
end sub

sub scGulls(key as string, x as float,t as float)
    g = createObject("roSGNode","Group")
    m.planes["front"].node.appendChild(g)
    anim = scAnim(6.2831853/m.plan.motion.gullRate,true)
    for n = 0 to 2
        gull = createObject("roSGNode","Group")
        gull.id = key + "_" + n.ToStr()
        g.appendChild(gull)
        scFrames(gull,gull.id,"gull-",8/9.0)
        times = []
        points = []
        flips = [0.0]
        startAngle = t*m.plan.motion.gullRate + n*0.43
        dir = cyGullFacing(m.plan,startAngle)
        scales = [[dir,1]]
        for i = 0 to 95
            a = startAngle + i*6.2831853/96
            times.Push(i/96)
            points.Push([x + m.plan.motion.gullRadius*Sin(a),516 + 48*Cos(2*a) + n*24])
            facing = cyGullFacing(m.plan,a+3.14159265/96)
            if i = 0
                scales[0] = [facing,1]
            else if facing <> dir
                flips.Push(i/96-0.0001)
                scales.Push([dir,1])
                flips.Push(i/96)
                scales.Push([facing,1])
            end if
            dir = facing
        end for
        times.Push(1.0)
        points.Push(points[0])
        flips.Push(1.0)
        scales.Push([dir,1])
        scInterp(anim,"Vector2D",gull.id + ".scale",flips,scales)
        scInterp(anim,"Vector2D",gull.id + ".translation",times,points)
    end for
    g.appendChild(anim)
    anim.control = "start"
    m.items[key] = {node:g,anim:anim,street:true}
end sub

sub scRipples(key as string, x as float)
    g = createObject("roSGNode","Group")
    m.planes["mid"].node.appendChild(g)
    anim = scAnim(7,true)
    for j = 0 to 5
        band = createObject("roSGNode","Group")
        g.appendChild(band)
        band.id = key + "_" + j.ToStr()
        for i = 0 to 13
            u = x + 135 + i*286 + cyHash(j*17+i)*220
            depth = cyHash(i*41+j)
            scRect(band,u,649+depth*275,12+depth*37,1+depth,"0xFFECC7FF")
        end for
        values = []
        for i = 0 to 4
            values.Push(0.13 + 0.12 * Sin(i*1.5707963+j))
        end for
        scInterp(anim,"Float",band.id + ".opacity",[0,0.25,0.5,0.75,1],values)
        scInterp(anim,"Vector2D",band.id + ".translation",[0,0.5,1],[[0,0],[-18-j*4,2],[0,0]])
    end for
    g.appendChild(anim)
    anim.control = "start"
    m.items[key] = {node:g,anim:anim,street:true}
end sub

sub scPorch(key as string, x as float)
    g = createObject("roSGNode","Group")
    m.planes["front"].node.appendChild(g)
    for each kind in ["door","garage"]
        duration = 37
        leftEdge = x + 227
        if kind = "door"
            duration = 23
            leftEdge = x + 530
        end if
        anim = scAnim(duration,true)
        for i = 0 to 7
            sp = scSprite(kind + "-" + i.ToStr())
            if sp <> invalid
                p = scPoster(g,scUrl(sp.file),leftEdge,951-sp.h,sp.w,sp.h,0)
                p.id = key + kind + i.ToStr()
                times = []
                values = []
                for j = 0 to 20
                    times.Push(j/20)
                    frame = cyClamp(9 - Abs(j-10), 0, 7)
                    values.Push(cyClamp(1 - Abs(i-frame), 0, 1))
                end for
                scInterp(anim,"Float",p.id + ".opacity",times,values)
            end if
        end for
        g.appendChild(anim)
        anim.control = "start"
    end for
    m.items[key] = {node:g,anim:invalid,street:true}
end sub

sub scNeon(key as string, x as float)
    g = createObject("roSGNode","Group")
    m.planes["front"].node.appendChild(g)
    anim = scAnim(3.8,true)
    for i = 0 to 2
        p = scPoster(g,"pkg:/images/city/glow.png",x+729+66*i,799,170,32,0)
        p.id = key + i.ToStr()
        p.blendColor = "0xFFBC53FF"
        a = 0.13 + i * 0.27
        scInterp(anim,"Float",p.id + ".opacity",[0,a-0.1,a,a+0.1,1],[0.12,0.12,0.55,0.12,0.12])
    end for
    p = scPoster(g,"pkg:/images/city/glow.png",x+1460,730,240,92,0)
    p.id = key + "arcade"
    p.blendColor = "0xFF4AF6FF"
    scInterp(anim,"Float",p.id + ".opacity",[0,0.41,0.43,0.45,0.7,1],[0.28,0.38,0.11,0.38,0.25,0.28])
    g.appendChild(anim)
    anim.control = "start"
    m.items[key] = {node:g,anim:anim,street:true}
end sub

sub scDataChanged()
    if not m.built then return
    scDropFlagged("sign", "", false)
    scDropFlagged("marquee", "", false)
    scDropItem("snow")
    m.lastSky = -99
end sub

sub scSigns(scroll as float)
    cards = m.top.boards
    report = m.top.forecast
    keep = {}
    for i = Int(scroll/m.plan.spacing) to Int((scroll+m.w+200)/m.plan.spacing)
        zone = cyDistrict(m.plan,i)
        origin = i*m.plan.spacing
        if cards <> invalid
            for slot = 0 to 2
                x = origin + [1250,570,2890][slot]
                y = [365,524,530][slot]
                here = (zone = "downtown" and slot = 0) or (zone = "highway" and slot > 0)
                if slot = 2 and cards.Count() = 1 then here = false
                if here and cards.Count() > 0 and x+190 > scroll and x-190 < scroll+m.w
                    key = "board" + i.ToStr() + "_" + slot.ToStr()
                    keep[key] = true
                    if m.items[key] = invalid
                        stride = 3
                        if cards.Count() = 3 then stride = 4
                        card = cards[Int(cyMod(Int(i/m.plan.route.Count())*stride+slot,cards.Count()))]
                        g = createObject("roSGNode","Group")
                        if slot = 0
                            m.planes["mid"].node.appendChild(g)
                            for each dx in [-103,103]
                                scRect(g,x+dx,y,8,650-y,"0x312838FF")
                            end for
                            scRect(g,x-171,y-195,342,198,"0x372741FF")
                            scRect(g,x-166,y-190,332,188,"0xE4AA68FF")
                        else
                            m.planes["front"].node.appendChild(g)
                        end if
                        scRect(g,x-163,y-187,326,182,"0x17152DFF")
                        art = scPoster(g,card.url,x-163,y-187,326,182,1)
                        art.loadDisplayMode = "scaleToFit"
                        scRect(g,x-163,y-73,326,68,"0x101029DF")
                        scLabel(g,"CONTINUE WATCHING",x-156,y-70,312,22,"Bold",14,"0xFFC170FF","center")
                        scLabel(g,card.title,x-156,y-48,312,37,"Bold",22,"0xFFFFFFFF","center")
                        m.items[key] = {node:g,anim:invalid,sign:true}
                    end if
                end if
            end for
        end if
        if report <> invalid
            coords = {downtown:[3225,229], neighborhood:[1390,491], highway:[1180,455]}
            point = coords[zone]
            if point <> invalid and report.label <> ""
                x = origin + point[0]
                y = point[1]
                key = "forecast" + i.ToStr()
                keep[key] = true
                if m.items[key] = invalid
                    g = createObject("roSGNode","Group")
                    m.planes["mid"].node.appendChild(g)
                    scRect(g,x-5,y,10,947-y,"0x352C40FF")
                    scRect(g,x-125,y-47,250,94,"0xDFB774FF")
                    scRect(g,x-122,y-44,244,88,"0x19223BFF")
                    scLabel(g,"LOCAL WEATHER",x-115,y-39,230,28,"Bold",14,"0xFFC170FF","center")
                    scLabel(g,report.label,x-115,y-10,230,41,"Bold",21,"0xFFFFFFFF","center")
                    m.items[key] = {node:g,anim:invalid,sign:true}
                end if
            end if
        end if
    end for
    gone = []
    for each key in m.items
        if m.items[key].sign = true and keep[key] = invalid then gone.Push(key)
    end for
    for each key in gone
        scDropItem(key)
    end for
end sub

' Per-tile glass planes share the same world clock, including when a
' window spans two tiles. Keep only the visible tiles and a short lead.
sub scGlass(t as float, scroll as float)
    if scSprite("rooms-0-0") = invalid then return
    live = {}
    clock = cyRoomClock(m.plan.motion,t)
    for k = Int((scroll-50)/1080) to Int((scroll+m.w+260)/1080)
        tile = Int(cyMod(k,m.tileCount))
        for each kind in ["rooms","shops"]
            prefix = cyGlassPrefix(m.season,kind,tile)
            if scSprite(prefix+"0") <> invalid
                key = kind + "_" + k.ToStr()
                live[key] = true
                if m.items[key] = invalid then scPanel(key,prefix,k*1080,t,kind="shops")
                if kind = "rooms" and (clock.frame mod 2) = 0 and m.items[key].node.opacity > 0
                    guest = scSprite(cyGlassPrefix(m.season,"guests",tile)+clock.frame.ToStr())
                    if guest <> invalid
                        name = "occupant_" + k.ToStr() + "_" + clock.frame.ToStr()
                        live[name] = true
                        if m.items[name] = invalid
                            pic = scPoster(m.planes["front"].node,scUrl(guest.file),0,0,guest.w*2,guest.h*2,0)
                            m.items[name] = {node:pic,anim:invalid,glass:true}
                        end if
                        pic = m.items[name].node
                        progress = cyGuestProgress(clock.elapsed)
                        pic.translation = [k*1080-guest.ax*2+4*progress-2,-guest.ay*2]
                        pic.opacity = cyClamp(5*progress,0,1)*cyClamp(5*(1-progress),0,1)
                    end if
                end if
            end if
        end for
    end for
    for i = Int(scroll/m.plan.spacing) to Int((scroll+m.w)/m.plan.spacing)
        if cyDistrict(m.plan,i) = "valley"
            for n = 0 to 3
                x = i*m.plan.spacing + [465,1530,2730,3840][n]
                if x >= scroll-50 and x < scroll+m.w+100
                    key = "mast" + i.ToStr() + "_" + n.ToStr()
                    live[key] = true
                    if m.items[key] = invalid
                        y = 742-(300+cyHash(n)*195)*0.98
                        scSignal(key,m.planes["front"].node,x,y,n)
                    end if
                end if
            end for
        end if
    end for
    off = scroll*0.56
    for i = Int(scroll/m.plan.spacing)-1 to Int(scroll/m.plan.spacing)+2
        for each s in cyTowers(m.plan,i)
            for each loc in [[47,133],[319,11],[522,89],[534,118],[616,114],[633,137]]
                x = s.x + s.w*loc[0]/880
                if x > off-50 and x < off+m.w+100
                    key = "towerTip" + s.key + "_" + loc[0].ToStr()
                    live[key] = true
                    if m.items[key] = invalid
                        y = s.bottom - s.w/3 + s.w*loc[1]/880
                        scSignal(key,m.planes["towers"].node,x,y,loc[0])
                    end if
                end if
            end for
        end for
    end for
    gone = []
    for each key in m.items
        if m.items[key].glass = true and live[key] = invalid then gone.Push(key)
    end for
    for each key in gone
        scDropItem(key)
    end for
end sub

sub scSignal(key as string, parent as object, x as float, y as float, seed as integer)
    g = createObject("roSGNode","Group")
    parent.appendChild(g)
    scRect(g,x-2,y-2,4,4,"0x37223AFF")
    glow = scPoster(g,"pkg:/images/city/glow.png",x-17,y-17,34,34,0)
    glow.id = key
    glow.blendColor = "0xFF2814FF"
    anim = scAnim(4.1 + cyMod(seed,7)*0.14,true)
    scInterp(anim,"Float",key+".opacity",[0,0.16,0.34,0.63,0.8,1],[0,0,1,1,0,0])
    g.appendChild(anim)
    anim.control = "start"
    m.items[key] = {node:g,anim:anim,glass:true}
end sub

sub scPanel(key as string, prefix as string, x as float, t as float, fast as boolean)
    stepTime = 0.44
    rooms = cyRoomClock(m.plan.motion,t)
    duration = rooms.duration
    if fast then duration = 8*stepTime
    g = createObject("roSGNode","Group")
    m.planes["front"].node.appendChild(g)
    gate = {node:g, remaining:0}
    anim = scAnim(duration,true)
    for n = 0 to 7
        sp = scSprite(prefix+n.ToStr())
        if sp <> invalid
            p = scPoster(g,scUrl(sp.file),x-sp.ax*2,-sp.ay*2,sp.w*2,sp.h*2,0,gate)
            p.id = key + "_" + n.ToStr()
            times = []
            values = []
            if not fast
                ' Crossfading two transparent masks relights every dark room.
                elapsed = -rooms.elapsed
                for j = 0 to 8
                    at = cyClamp(elapsed / duration,0,1)
                    if j > 0
                        times.Push(at * 0.999999)
                        values.Push(value)
                    else
                        at = 0
                    end if
                    value = 0.0
                    frame = (rooms.frame+j) mod 8
                    elapsed = elapsed + rooms.holds[frame]
                    if frame = n then value = 1.0
                    times.Push(at)
                    values.Push(value)
                end for
                if at < 1
                    times.Push(1.0)
                    values.Push(value)
                end if
            else
                for j = 0 to 64
                    phase = cyMod(t/stepTime+j/8-n,8)
                    times.Push(j/64)
                    value = 0.0
                    if phase < 1 then value = cyClamp((1-phase)*4,0,1)
                    if phase > 7.75 then value = (phase-7.75)*4
                    values.Push(value)
                end for
            end if
            scInterp(anim,"Float",p.id+".opacity",times,values)
        end if
    end for
    g.appendChild(anim)
    anim.control = "start"
    m.items[key] = {node:g,anim:anim,glass:true}
end sub

' The train moves under its smoke. The parent clip keeps the plume inside
' the tunnel bores, and disposing the train removes its animation too.
sub scSteam(g as object, key as string, track as float)
    anim = scAnim(5.5,true)
    drift = 12
    if m.top.forecast <> invalid
        if m.top.forecast.scene = "wind" then drift = 43
    end if
    for n = 0 to 15
        p = scPoster(g,"pkg:/images/city/glow.png",0,0,80,80,0)
        p.id = "steam" + key + "_" + n.ToStr()
        p.scaleRotateCenter = [40,40]
        p.blendColor = "0xE1DEEBFF"
        times = []
        points = []
        sizes = []
        alpha = []
        for j = 0 to 32
            age = cyMod(j+n*2,32)*5.5/32
            u = 55+(m.plan.rail.speed+drift)*age
            v = track-73-68*Log(1+age*1.55)-age*6
            size = (13+age*(12+cyHash(n)*7))/40
            times.Push(j/32)
            points.Push([u-40,v-40])
            sizes.Push([size,size])
            alpha.Push(0.68*(1-age/5.5)*cyMin(1,age*6))
        end for
        scInterp(anim,"Vector2D",p.id+".translation",times,points)
        scInterp(anim,"Vector2D",p.id+".scale",times,sizes)
        scInterp(anim,"Float",p.id+".opacity",times,alpha)
    end for
    g.appendChild(anim)
    anim.control = "start"
end sub
