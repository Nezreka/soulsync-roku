' MusicSheet: see the xml. the logic is source/player/radiologic.brs; this
' file draws the sheet, reads the remote and asks the server.

sub init()
    m.sheetGroup = m.top.findNode("sheetGroup")
    m.sheetBg = m.top.findNode("sheetBg")
    m.sheetRows = m.top.findNode("sheetRows")
    m.toastGroup = m.top.findNode("toastGroup")
    m.toastTimer = m.top.findNode("toastTimer")
    m.toastTimer.observeField("fire", "onToastTimer")
    m.theme = thDefaultTheme()
    m.mode = ""
    m.spec = invalid
    m.rows = []
    m.nodes = []
    m.idx = 0
    m.scrollY = 0
    m.radio = invalid
    ' a radio asked for after another one: the first answer lands nowhere
    m.asked = 0
end sub

sub onThemeData()
    td = m.top.themeData
    if td <> invalid and rkType(td) = "roAssociativeArray" and td.Count() > 0 then m.theme = td
end sub

' ------------------------------------------------------------ the sheet

sub openMenu(spec as object)
    m.spec = spec
    m.mode = "menu"
    m.rows = rdMenuRows(spec, vaultVisitId() > 0)
    if m.rows.Count() = 0
        m.mode = ""
        return
    end if
    m.idx = 0
    m.scrollY = 0
    paintFrame()
    paintRows()
    m.sheetGroup.visible = true
    m.top.setFocus(true)
end sub

sub closeSheet()
    m.mode = ""
    m.sheetGroup.visible = false
    m.top.closed = true
end sub

' where the sheet sits and where its rows run, sheet coordinates
function frameOf() as object
    return { left: 1240, x: 1276, w: 608, top: 176, bottom: 1024, gap: 8 }
end function

sub paintFrame()
    while m.sheetBg.getChildCount() > 0
        m.sheetBg.removeChildIndex(0)
    end while
    f = frameOf()
    m.sheetBg.appendChild(uiRect(f.left, 0, 1920 - f.left, 1080, "0x0B0D14FF"))
    m.sheetBg.appendChild(uiRect(f.left, 0, 2, 1080, "0xFFFFFF0F"))
    m.sheetBg.appendChild(uiLabel(m.spec.title, f.x, 56, f.w, 44, 20, "extrabold", "0xFFFFFFFF", "left"))
    if m.spec.subtitle <> "" then m.sheetBg.appendChild(uiLabel(m.spec.subtitle, f.x, 104, f.w, 30, 12.5, "regular", "0xFFFFFF8C", "left"))
end sub

function rowHeight(r as object) as integer
    if r.detail <> "" then return 96
    return 80
end function

sub paintRows()
    while m.sheetRows.getChildCount() > 0
        m.sheetRows.removeChildIndex(0)
    end while
    m.nodes = []
    f = frameOf()
    y = f.top
    for each r in m.rows
        r.y = y
        r.h = rowHeight(r)
        y = y + r.h + f.gap
    end for
    if m.idx < m.rows.Count()
        fr = m.rows[m.idx]
        if fr.y - m.scrollY < f.top then m.scrollY = fr.y - f.top
        if fr.y + fr.h - m.scrollY > f.bottom then m.scrollY = fr.y + fr.h - f.bottom
        if m.scrollY < 0 then m.scrollY = 0
    end if
    for i = 0 to m.rows.Count() - 1
        r = m.rows[i]
        ry = r.y - m.scrollY
        if ry >= f.top and ry + r.h <= f.bottom then m.nodes.Push(paintRow(r, i, f.x, ry, f.w))
    end for
    styleRows()
end sub

function paintRow(r as object, i as integer, x as integer, y as integer, w as integer) as object
    g = uiGroup(x, y)
    n = { i: i, bg: uiRound(0, 0, w, r.h, 24, "0xFFFFFF00"), icon: invalid, label: invalid, detail: invalid }
    g.appendChild(n.bg)
    n.icon = uiIcon(r.icon, 24, (r.h - 40) \ 2, 40, "0xFFFFFFE6")
    g.appendChild(n.icon)
    if r.detail <> ""
        n.label = uiLabel(r.label, 88, 20, w - 112, 30, 14.5, "semibold", "0xFFFFFFFF", "left")
        n.detail = uiLabel(r.detail, 88, 52, w - 112, 26, 12, "regular", "0xFFFFFF8C", "left")
        g.appendChild(n.detail)
    else
        n.label = uiLabel(r.label, 88, 0, w - 112, r.h, 14.5, "semibold", "0xFFFFFFFF", "left")
    end if
    g.appendChild(n.label)
    m.sheetRows.appendChild(g)
    return n
end function

sub styleRows()
    for each n in m.nodes
        on = (n.i = m.idx)
        bg = "0xFFFFFF00"
        fg = "0xFFFFFFFF"
        soft = "0xFFFFFF8C"
        glyph = "0xFFFFFFE6"
        if on
            bg = "0xFFFFFFFF"
            fg = "0x0B0D14FF"
            soft = fg
            glyph = fg
        end if
        uiTint(n.bg, bg)
        if n.icon <> invalid then uiTint(n.icon, glyph)
        if n.label <> invalid then n.label.color = fg
        if n.detail <> invalid then n.detail.color = soft
    end for
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if m.mode = "" then return false
    if not press then return true
    if key = "back" or key = "options" or key = "left"
        closeSheet()
    else if key = "up"
        moveTo(m.idx - 1)
    else if key = "down"
        moveTo(m.idx + 1)
    else if key = "OK"
        pickRow()
    end if
    return true
end function

sub moveTo(i as integer)
    if i < 0 or i >= m.rows.Count() then return
    m.idx = i
    shown = false
    for each n in m.nodes
        if n.i = i then shown = true
    end for
    if shown then styleRows() else paintRows()
end sub

sub pickRow()
    r = m.rows[m.idx]
    spec = m.spec
    closeSheet()
    if r.id = "radio"
        startRadio(spec)
    else
        m.top.picked = { id: r.id, spec: spec }
    end if
end sub

' ------------------------------------------------------------ a radio

sub startRadio(spec as object)
    m.asked = m.asked + 1
    m.radio = { spec: spec }
    lim = rdLimits()
    if spec.kind = "song"
        m.radio.ask = "radio"
        path = rdSongPath(spec.id, lim.radio, [], [])
    else
        m.radio.ask = "radioset"
        path = rdSetPath(spec.kind, spec.id, lim.radio)
    end if
    showToast("Starting a radio…", true)
    ask(m.radio.ask, path)
end sub

' the whole library, or an artist's songs (spec.kind "artist"), a batch at a
' time. a server that can't: the page plays what it has ("shufflelocal")
sub startShuffle(spec as object)
    m.asked = m.asked + 1
    artist = ""
    if spec.kind = "artist" then artist = spec.id
    m.radio = { spec: spec, source: rdShuffleSource(artist) }
    showToast("Shuffling…", true)
    ask("shuffle", rdShufflePath(m.radio.source, rdLimits().first))
end sub

sub onShuffleAnswer(outcome as string, data as dynamic)
    if m.radio = invalid then return
    spec = m.radio.spec
    batch = invalid
    if outcome = "success" then batch = rdParseShuffle(m.top.baseUrl, data, m.radio.source)
    m.radio = invalid
    hideToast()
    if batch = invalid or batch.items.Count() = 0
        m.top.picked = { id: "shufflelocal", spec: spec }
        return
    end if
    items = batch.items
    lead = items.Shift()
    req = muPlayRequest(lead, items, "AUTO")
    req.songSource = batch.source
    m.top.playRequest = req
end sub

' something else was played meanwhile
sub dropRadio()
    if m.radio = invalid then return
    m.radio = invalid
    m.asked = m.asked + 1
    hideToast()
end sub

sub onRadioAnswer(tag as string, outcome as string, code as integer, data as dynamic)
    if m.radio = invalid then return
    spec = m.radio.spec
    if tag = "radiosongs"
        ids = []
        if outcome = "success" then ids = rdSetSongIds(spec.kind, data)
        if ids.Count() = 0
            endRadio(rdRadioFailed(spec.title))
        else
            ask("radio", rdSongPath(ids[Rnd(ids.Count()) - 1], rdLimits().radio, [], []))
        end if
        return
    end if
    if outcome <> "success"
        ' an older server has no radio from a set: one of its songs will do
        songs = ""
        if tag = "radioset" and code = 404 then songs = rdSetSongsPath(spec.kind, spec.id)
        if songs = ""
            endRadio(rdRadioFailed(spec.title))
        else
            ask("radiosongs", songs)
        end if
        return
    end if
    radio = rdParseRadio(data)
    first = invalid
    if spec.kind = "song" and spec.playable <> invalid then first = spec.playable
    words = rdRadioWords(spec.kind, radio.kind, spec.title)
    if radio.tracks.Count() = 0
        endRadio(rdRadioWords(spec.kind, "none", spec.title))
        return
    end if
    items = rdRadioQueue(m.top.baseUrl, first, radio)
    lead = items.Shift()
    req = muPlayRequest(lead, items, "AUTO")
    req.note = words
    m.radio = invalid
    hideToast()
    m.top.playRequest = req
end sub

sub endRadio(words as string)
    m.radio = invalid
    showToast(words, false)
end sub

' ------------------------------------------------------------ the server

sub ask(tag as string, path as string)
    task = CreateObject("roSGNode", "ApiTask")
    if task = invalid then return
    m.top.appendChild(task)
    task.observeField("outcome", "onAnswer")
    task.tag = tag
    task.epoch = m.asked
    task.path = path
    ' a song nobody analysed yet is analysed on the spot
    task.deadlineMs = 30000
    if tag = "shuffle" then task.deadlineMs = 12000
    task.control = "RUN"
end sub

sub onAnswer(event as object)
    task = event.getRoSGNode()
    if task = invalid then return
    tag = task.tag
    outcome = task.outcome
    code = task.httpCode
    data = task.data
    stamp = task.epoch
    m.top.removeChild(task)
    if outcome = "unauthorized"
        m.top.deviceRevoked = true
        return
    end if
    if stamp <> m.asked then return
    if left(tag, 5) = "radio" then onRadioAnswer(tag, outcome, code, data)
    if tag = "shuffle" then onShuffleAnswer(outcome, data)
end sub

' ------------------------------------------------------------ a line at the bottom

' the page's own words, once something was done
sub say(text as string)
    showToast(text, false)
end sub

sub showToast(text as string, stays as boolean)
    while m.toastGroup.getChildCount() > 0
        m.toastGroup.removeChildIndex(0)
    end while
    w = uiTextWidth(text, 14, "semibold") + 72
    if w > 1500 then w = 1500
    x = (1920 - w) \ 2
    m.toastGroup.appendChild(uiRound(x, 956, w, 64, 32, "0x14141CF2"))
    m.toastGroup.appendChild(uiRing(x, 956, w, 64, 32, 2, "0xFFFFFF2E"))
    m.toastGroup.appendChild(uiLabel(text, x + 24, 956, w - 48, 64, 14, "semibold", "0xFFFFFFFF", "center"))
    m.toastGroup.visible = true
    m.toastTimer.control = "stop"
    if not stays then m.toastTimer.control = "start"
end sub

sub hideToast()
    m.toastTimer.control = "stop"
    m.toastGroup.visible = false
end sub

sub onToastTimer()
    m.toastGroup.visible = false
end sub
