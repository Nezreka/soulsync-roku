' SkinStage.brs: see SkinStage.xml.

sub init()
    m.ground = m.top.findNode("ground")
    m.behind = m.top.findNode("behind")
    m.poster = m.top.findNode("poster")
    m.grain = m.top.findNode("grain")
    m.stage = m.top.findNode("stage")
    m.spin = m.top.findNode("spin")
    m.turner = m.top.findNode("turner")
    m.clock = m.top.findNode("clock")
    m.later = m.top.findNode("later")
    m.clock.observeField("fire", "onClock")
    m.later.observeField("fire", "askForArt")
    m.swap = m.top.findNode("swap")
    m.swap.observeField("fire", "stDropOld")
    m.set = ParseJson(ReadAsciiFile("pkg:/images/skins/pieces.json"))
    m.skin = invalid
    m.song = { title: "", artist: "", art: "", sec: 0, levels: invalid }
    m.colors = skOurs()
    m.look = invalid
    m.kind = "" ' the stage that is up
    m.by = {} ' its nodes that move, by id
    m.motion = skMotion()
    m.gear = invalid
    m.seen = { posMs: -1&, atMs: 0& }
    m.beat = CreateObject("roTimespan")
    m.type = invalid ' the big title, laid out: { lines, fills }
    m.task = invalid
    m.asked = "" ' the art and the skin the background was last painted for
    m.had = "" ' the cover the task has in tmp
    m.tries = 0 ' how often this cover didn't come
    m.turn = 0
    m.file = ""
    m.waiting = false ' the art is asked for in a moment (m.later)
    m.spun = "" ' "", "on" or "held": what the animation was last told
    m.page = invalid ' the group the stage is in, the one before it goes when this one's pictures are in
    m.old = invalid
    m.shown = "" ' the skin on the page
end sub

sub onSkin()
    skin = m.top.skin
    if skin = invalid then return
    m.skin = skin
    m.motion = skMotion()
    ' looking through the list goes on faster than a picture is made
    m.waiting = true
    stBuild()
    m.later.control = "stop"
    m.later.control = "start"
end sub

sub onSong()
    song = m.top.song
    if song = invalid then return
    other = song.art <> m.song.art
    m.song = song
    m.motion.at = 0.0
    if other
        m.tries = 0
        m.motion.open = 0.0
    end if
    if m.skin = invalid then return
    stBuild()
    if other then askForArt()
end sub

sub onBare()
    m.stage.visible = not m.top.bare
    m.poster.visible = not m.top.bare
    onRun()
end sub

' ---------------------------------------------------------------- the cover's colours

sub askForArt()
    m.waiting = false
    m.later.control = "stop"
    m.later.duration = 0.25
    if m.skin = invalid or not m.top.running then return
    key = m.song.art + "|" + FormatJson(m.skin.back) + m.skin.ink + m.skin.accent
    if key = m.asked then return
    m.asked = key
    if m.task <> invalid
        m.task.unobserveField("answer")
        m.task.control = "STOP"
    end if
    m.task = CreateObject("roSGNode", "SkinArtTask")
    m.task.observeField("answer", "onArt")
    m.turn = m.turn + 1
    token = ""
    if rkIsOwnServer(m.song.art) and m.global.rkToken <> invalid then token = m.global.rkToken
    m.task.ask = { key: key, art: rkCoverSize(m.song.art), skin: m.skin, token: token, path: "tmp:/skin-back-" + m.turn.toStr() + ".png", stale: "", had: m.had }
    m.task.control = "RUN"
end sub

sub onArt()
    if m.task = invalid then return
    got = m.task.answer
    if got = invalid or got.key <> m.asked then return
    m.had = ""
    if got.main <> invalid
        m.had = got.art
        m.colors = { main: got.main, accent: got.accent }
    else
        m.colors = skOurs()
    end if
    ' the server was busy: once more in a while, a few times
    if got.missed and m.tries < 3
        m.tries = m.tries + 1
        m.asked = ""
        m.waiting = true
        m.later.duration = 4
        m.later.control = "start"
    end if
    old = m.file
    m.file = got.file
    if m.file = ""
        m.behind.visible = false
        m.behind.uri = ""
    else
        m.behind.uri = m.file
        m.behind.visible = true
    end if
    if old <> "" and old <> m.file then DeleteFile(old)
    stBuild()
end sub

' ---------------------------------------------------------------- the nodes

sub stEmpty(g as object)
    n = g.getChildCount()
    if n > 0 then g.removeChildrenIndex(n, 0)
end sub

sub stBuild()
    m.look = skLook(m.skin, m.colors)
    m.ground.color = skHex(skAlpha(m.look.back[0], 1.0))
    if m.skin.back.kind = "flat" then m.behind.visible = false
    stGrain()
    m.spin.control = "stop"
    m.kind = m.skin.stage
    m.gear = skGear(m.kind, m.set.places)
    m.by = {}
    m.type = invalid
    m.spun = ""
    ' the same skin in other colours goes over the one that's there: taking
    ' that away first shows an empty page until the pictures are read
    stDropOld()
    if m.shown = m.skin.id then m.old = m.page else stEmpty(m.stage)
    m.shown = m.skin.id
    m.page = CreateObject("roSGNode", "Group")
    m.stage.appendChild(m.page)
    if m.old <> invalid then m.swap.control = "start"
    stEmpty(m.poster)
    if m.kind = "poster"
        stPoster()
    else if m.kind = "type"
        stType()
        m.gear.every = 0.5
    else
        if m.kind = "globe" then skSnow(m.motion, 44)
        for each one in skStage(m.look, m.song, m.set)
            stPut(m.page, one)
        end for
    end if
    ' the node it turns is a new one each time
    m.turner.fieldToInterp = "turn.rotation"
    m.motion.sec = m.song.sec
    m.motion.at = stSongAt()
    m.motion.off = not m.top.playing
    if m.kind = "vinyl" and m.top.playing and m.motion.turned = 0.0 then m.motion.arm = skArm(m.motion.at)
    stPose()
    m.top.look = m.look
    onRun()
end sub

sub stDropOld()
    m.swap.control = "stop"
    if m.old <> invalid then m.stage.removeChild(m.old)
    m.old = invalid
end sub

sub stPut(parent as object, one as object)
    k = one.k
    if k = "pic"
        node = CreateObject("roSGNode", "Poster")
        node.uri = "pkg:/images/" + one.file + ".png"
        node.width = one.w
        node.height = one.h
        node.translation = [one.x, one.y]
        uiTint(node, one.color)
    else if k = "rect"
        node = uiRect(one.x, one.y, one.w, one.h, one.color)
        node.translation = [one.x, one.y]
    else if k = "round"
        node = uiRound(one.x, one.y, one.w, one.h, one.r, one.color)
    else if k = "words"
        node = stWords(one)
    else if k = "cover"
        node = stCover(one)
    else
        node = CreateObject("roSGNode", "Group")
        node.translation = [one.x, one.y]
        if one.rot <> invalid then node.rotation = one.rot
        if one.zoom <> invalid then node.scale = [one.zoom, one.zoom]
        if one.fade <> invalid then node.opacity = one.fade
        if one.clip <> invalid then node.clippingRect = one.clip
        for each kid in one.kids
            stPut(node, kid)
        end for
        if one.spin <> invalid then m.spin.duration = one.spin
    end if
    if one.id <> invalid
        node.id = one.id
        m.by[one.id] = node
    end if
    parent.appendChild(node)
end sub

function stFont(name as string, text as string, size as float, weight as string) as object
    file = skFontFile(name, text)
    if file = "" then file = "pkg:/fonts/Roboto-" + uiWeightFile(weight) + ".ttf"
    f = CreateObject("roSGNode", "Font")
    f.uri = file
    f.size = int(size + 0.5)
    return f
end function

function stWords(one as object) as object
    node = CreateObject("roSGNode", "Label")
    node.font = stFont(one.font, one.text, one.size, one.weight)
    node.text = one.text
    h = int(one.size * 1.5)
    node.translation = [one.x, one.y - h / 2.0]
    node.width = one.w
    node.height = h
    node.color = one.color
    node.horizAlign = one.align
    node.vertAlign = "center"
    node.wrap = false
    return node
end function

' the song's cover, cut round. without one its place has the two colours' first
function stCover(one as object) as object
    node = CreateObject("roSGNode", "MaskGroup")
    if one.cut <> ""
        node.maskUri = "pkg:/images/skins/round_" + one.cut + ".png"
        node.maskSize = [uiMaskDim(int(one.w)), uiMaskDim(int(one.h))]
        ' see uiArt: at exactly 1.0 some tvs draw the corners black
        node.opacity = 0.99
    end if
    node.translation = [one.x, one.y]
    node.appendChild(uiRect(0, 0, int(one.w + 0.5), int(one.h + 0.5), skHex(skMix(m.colors.main, skBlack(), 0.35))))
    if m.song.art = ""
        side = int(one.w * 0.34)
        node.appendChild(uiIcon("music_note", int((one.w - side) / 2), int((one.h - side) / 2), side, "0xFFFFFF99"))
        return node
    end if
    art = CreateObject("roSGNode", "Poster")
    art.width = one.w
    art.height = one.h
    art.loadWidth = int(one.w + 0.5)
    art.loadHeight = int(one.h + 0.5)
    art.loadDisplayMode = "scaleToZoom"
    rkArt(art, m.song.art)
    node.appendChild(art)
    return node
end function

' the cover from the top down, running out before the words
sub stPoster()
    if m.song.art = "" then return
    node = CreateObject("roSGNode", "MaskGroup")
    node.maskUri = "pkg:/images/skins/round_poster.png"
    node.maskSize = [uiMaskDim(1114), uiMaskDim(1080)]
    node.opacity = 0.99
    art = CreateObject("roSGNode", "Poster")
    art.width = 1114
    art.height = 1114
    art.loadWidth = 1114
    art.loadHeight = 1114
    art.loadDisplayMode = "scaleToZoom"
    rkArt(art, m.song.art)
    node.appendChild(art)
    m.poster.appendChild(node)
end sub

' the title in the biggest letters that fit, filling with colour as the song goes on
sub stType()
    ' the tv's edge is further than a phone's: keep off it
    w = 800.0
    room = 700.0
    meter = CreateObject("roSGNode", "Label")
    title = m.song.title
    if title = "" then title = " "
    meter.font = stFont(m.skin.font, title, 100, "black")
    list = []
    for each one in title.Split(" ")
        if one <> ""
            meter.text = one
            list.Push({ text: one, wide: meter.boundingRect().width })
        end if
    end for
    if list.Count() = 0 then return
    laid = skBiggest(list, 26.0, w, room)
    font = stFont(m.skin.font, title, laid.size, "black")
    gap = laid.size * 0.98
    top = (room - gap * laid.lines.Count()) / 2.0
    fills = []
    for i = 0 to laid.lines.Count() - 1
        l = laid.lines[i]
        y = top + gap * i
        for each played in [false, true]
            node = CreateObject("roSGNode", "Label")
            node.font = font
            node.text = l.text
            node.height = int(laid.size * 1.3)
            node.translation = [0, int((gap - laid.size * 1.3) / 2)]
            node.vertAlign = "center"
            if played then node.color = skHex(m.look.accent) else node.color = skHex(skAlpha(m.look.ink, 0.26))
            line = CreateObject("roSGNode", "Group")
            line.translation = [0, y]
            line.appendChild(node)
            m.page.appendChild(line)
            if played then fills.Push(line)
        end for
    end for
    m.type = { lines: laid.lines, fills: fills, high: gap }
    stPut(m.page, skCover(0, 736, 64, ""))
    stPut(m.page, skWords(m.song.artist, 82, 768, 700, 25, m.skin.font, "bold", m.look.ink, "left"))
end sub

sub stGrain()
    m.grain.visible = m.skin.back.grain
    if not m.skin.back.grain or m.grain.getChildCount() > 0 then return
    for y = 0 to 2
        for x = 0 to 3
            p = CreateObject("roSGNode", "Poster")
            p.uri = "pkg:/images/skins/grain.png"
            p.translation = [x * 480, y * 480]
            p.width = 480
            p.height = 480
            m.grain.appendChild(p)
        end for
    end for
end sub

' ---------------------------------------------------------------- the clock

function stNow() as longinteger
    dt = CreateObject("roDateTime")
    return dt.asSeconds() * 1000& + dt.getMilliseconds()
end function

function stSpot() as longinteger
    if not m.top.playing then return m.top.spot
    return pbVizPos(m.seen, m.top.spot, stNow())
end function

function stSongAt() as float
    if m.song.sec <= 0 then return 0.0
    return skClamp(stSpot() / (m.song.sec * 1000.0), 0.0, 1.0)
end function

' where the song is while nothing moves by itself
sub onSpot()
    if m.look = invalid or not m.top.running then return
    if m.top.playing and m.gear.every > 0.0 then return
    m.motion.at = stSongAt()
    stPose()
end sub

sub stHold()
    if m.spun <> "on" then return
    m.spin.control = "pause"
    m.spun = "held"
end sub

sub onRun()
    if m.look = invalid then return
    if not m.top.running
        m.clock.control = "stop"
        stHold()
        return
    end if
    if not m.waiting then askForArt()
    turning = m.by.DoesExist("turn") and m.top.playing and not m.top.bare
    if turning and m.spun <> "on"
        if m.spun = "held"
            m.spin.control = "resume"
        else
            m.spin.control = "start"
        end if
        m.spun = "on"
    else if not turning
        stHold()
    end if
    m.motion.off = not m.top.playing
    if not m.top.playing then m.seen.posMs = -1&
    if m.gear.every > 0.0 and not m.top.bare
        m.clock.duration = m.gear.every
        m.beat.Mark()
        m.clock.control = "start"
    else
        m.clock.control = "stop"
        stPose()
    end if
end sub

sub onClock()
    dt = m.beat.TotalMilliseconds() / 1000.0
    m.beat.Mark()
    if dt > 0.25 then dt = 0.25
    if m.type <> invalid
        m.motion.at = stSongAt()
        stPose()
        return
    end if
    at = stSongAt()
    level = pbVizLevelAt(m.song.levels, stSpot(), m.song.sec * 1000&)
    skStep(m.motion, m.kind, dt, m.top.playing, at, level, m.gear)
    stPose()
    if (m.kind = "polaroid" or not m.top.playing) and skAtRest(m.motion, m.kind) then m.clock.control = "stop"
end sub

sub stPose()
    if m.type <> invalid
        wide = skFilled(m.type.lines, m.motion.at)
        for i = 0 to wide.Count() - 1
            m.type.fills[i].clippingRect = [0, 0, wide[i], m.type.high]
            m.type.fills[i].visible = wide[i] > 0
        end for
        return
    end if
    for each move in skPose(m.kind, m.motion, m.set)
        node = m.by[move[0]]
        if node <> invalid then node.setField(move[1], move[2])
    end for
end sub
