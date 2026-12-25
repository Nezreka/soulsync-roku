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
    m.adv = invalid
    ' what's left out of your taste: invalid until the server said, and "no"
    ' where it won't
    m.taste = invalid
    m.tasteNo = false
    m.tasteAsking = false
    m.tasteSaves = {}
    m.tasteN = 0
    m.wanted = invalid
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
    m.wanted = invalid
    if m.spec.adding = invalid then m.spec.adding = m.top.musicPlaying
    askTaste()
    m.rows = menuRows()
    if m.rows.Count() = 0
        ' the one thing it could offer isn't known yet
        m.mode = ""
        if m.tasteAsking and taThing(spec) <> invalid then m.wanted = spec
        return
    end if
    m.idx = 0
    m.scrollY = 0
    paintFrame()
    paintRows()
    m.sheetGroup.visible = true
    m.top.setFocus(true)
end sub

function menuRows() as object
    visiting = vaultVisitId() > 0
    rows = rdMenuRows(m.spec, visiting)
    thing = taThing(m.spec)
    if m.taste <> invalid and thing <> invalid and not visiting then rows.Push(taRow(taFind(m.taste, thing) <> invalid))
    return rows
end function

sub closeSheet()
    if m.mode = "adventure" then m.asked = m.asked + 1
    m.mode = ""
    m.sheetGroup.visible = false
    m.top.closed = true
end sub

' the page has something more urgent to show
sub dismiss()
    if m.textDialog <> invalid
        m.textDialog.unobserveField("wasClosed")
        m.textDialog.close = true
        m.textDialog = invalid
    end if
    if m.mode <> "" then closeSheet()
end sub

' where the sheet sits and where its rows run, sheet coordinates
function frameOf() as object
    if m.mode = "adventure" then return { left: 1040, x: 1076, w: 808, top: 176, bottom: 1024, gap: 8 }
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
    if r.note = true then return 56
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
    if r.note = true
        g.appendChild(uiLabel(r.label, 24, 0, w - 48, r.h, 13.5, "regular", m.theme.text_secondary, "left"))
        m.sheetRows.appendChild(g)
        return { i: i, bg: invalid, icon: invalid, label: invalid, detail: invalid }
    end if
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
        if n.bg <> invalid then uiTint(n.bg, bg)
        if n.icon <> invalid then uiTint(n.icon, glyph)
        if n.label <> invalid then n.label.color = fg
        if n.detail <> invalid then n.detail.color = soft
    end for
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if m.mode = "" then return false
    if not press then return true
    if key = "back" and m.mode = "adventure" and m.adv.dest <> invalid
        pickAnother()
    else if key = "back" or key = "options" or (key = "left" and m.mode = "menu")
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
    ' past a line that's only there to read
    if i > m.idx then stp = 1 else stp = -1
    while i >= 0 and i < m.rows.Count() and m.rows[i].note = true
        i = i + stp
    end while
    if i < 0 or i >= m.rows.Count() then return
    m.idx = i
    shown = false
    for each n in m.nodes
        if n.i = i then shown = true
    end for
    if shown then styleRows() else paintRows()
end sub

sub pickRow()
    if m.idx >= m.rows.Count() then return
    r = m.rows[m.idx]
    if m.mode = "adventure"
        pickAdventureRow(r)
        return
    end if
    spec = m.spec
    if r.id = "adventure"
        openAdventure(spec)
        return
    end if
    closeSheet()
    if r.id = "keepout" or r.id = "letin"
        saveTaste(spec)
    else if r.id = "radio"
        startRadio(spec)
    else if (r.id = "playnext" or r.id = "queue") and spec.ownPage <> true
        addSongs(spec, r.id)
    else
        m.top.picked = { id: r.id, spec: spec }
    end if
end sub

' ------------------------------------------------------------ out of your taste

' what's left out, asked for once the first menu opens
sub askTaste()
    if m.taste <> invalid or m.tasteNo or m.tasteAsking or vaultVisitId() > 0 then return
    m.tasteAsking = true
    askTo("taste", "get", taPath(), "", 0)
end sub

sub onTaste(outcome as string, data as dynamic)
    m.tasteAsking = false
    m.taste = taParse(outcome, data)
    wanted = m.wanted
    m.wanted = invalid
    if m.taste = invalid
        ' refused, or an older server. no answer at all is asked again
        if outcome <> "unreachable" then m.tasteNo = true
        return
    end if
    if not m.top.tasteOpen then m.top.tasteOpen = true
    if wanted <> invalid
        ' only on a page that's still the one in front
        page = m.top.getParent()
        if page <> invalid and page.isInFocusChain() and m.mode = "" then openMenu(wanted)
    else if m.mode = "menu"
        ' its row comes last, so nothing moves under the focus
        m.rows = menuRows()
        paintRows()
    end if
end sub

sub saveTaste(spec as object)
    thing = taThing(spec)
    if m.taste = invalid or thing = invalid then return
    held = taFind(m.taste, thing)
    m.tasteN = m.tasteN + 1
    m.tasteSaves[iplIntStr(m.tasteN)] = { name: thing.name, keepOut: held = invalid }
    if held = invalid
        askTo("tastesave", "post", taPath(), taBody(thing), m.tasteN)
    else
        askTo("tastesave", "delete", taPath() + "/" + iplIntStr(held.id), "", m.tasteN)
    end if
end sub

sub onTasteSaved(outcome as string, data as dynamic, seq as integer)
    saved = m.tasteSaves[iplIntStr(seq)]
    if saved = invalid then return
    m.tasteSaves.Delete(iplIntStr(seq))
    plays = 0
    if outcome = "success" and rkType(data) = "roAssociativeArray" then plays = hmIntOrDef(data.plays, 0)
    showToast(taWords(saved.name, saved.keepOut, outcome = "success", plays), false)
    ' its new number is the server's to give
    if outcome = "success" and not m.tasteAsking
        m.tasteAsking = true
        askTo("taste", "get", taPath(), "", 0)
    end if
end sub

' ------------------------------------------------------------ a sonic adventure
'
' from one song to another through the songs that sound like the way there:
' pick where it ends, look at the way, change it, play it.

sub openAdventure(spec as object)
    dropRadio()
    m.adv = {
        from: { id: spec.id, title: spec.title }, dest: invalid, query: "", songs: [],
        steps: 12, avoid: [], tracks: [], busy: false, note: "", land: ""
    }
    m.mode = "adventure"
    showAdventure("find")
    m.sheetGroup.visible = true
    m.top.setFocus(true)
end sub

' the sheet as the adventure stands, on the row with that id
sub showAdventure(id as string)
    m.spec = { title: "Sonic adventure", subtitle: "From “" + m.adv.from.title + "”" }
    if m.adv.dest <> invalid then m.spec.subtitle = m.spec.subtitle + " to “" + m.adv.dest.title + "”"
    m.rows = rdAdventureRows(m.adv)
    m.idx = -1
    for i = 0 to m.rows.Count() - 1
        if m.rows[i].id = id and m.idx < 0 then m.idx = i
    end for
    if m.idx < 0 then m.idx = 0
    if m.rows[m.idx].note = true then moveTo(m.idx + 1)
    m.scrollY = 0
    paintFrame()
    paintRows()
end sub

sub pickAdventureRow(r as object)
    adv = m.adv
    if r.id = "find"
        uiOpenTextDialog("Find the song to end on", adv.query, ["Search", "Cancel"])
    else if r.id = "dest"
        s = adv.songs[r.n]
        adv.dest = { id: iplIntStr(s.id), title: s.title }
        adv.land = "play"
        planAdventure()
    else if r.id = "other"
        adv.avoid = rdAvoid(adv.avoid, adv.tracks)
        adv.land = "other"
        planAdventure()
    else if r.id = "steps"
        adv.steps = rdNextSteps(adv.steps)
        adv.avoid = []
        adv.land = "steps"
        planAdventure()
    else if r.id = "again"
        pickAnother()
    else if r.id = "play"
        playAdventure(0)
    else if r.id = "song"
        playAdventure(r.n)
    end if
end sub

sub onTextDialogClosed()
    draft = m.textDialog.text
    if uiFinishTextDialog() <> 0 or m.mode <> "adventure" then return
    q = hmTrim(draft)
    if len(q) < 2 then return
    m.adv.query = q
    m.adv.songs = []
    m.adv.note = ""
    m.adv.busy = true
    showAdventure("find")
    m.asked = m.asked + 1
    ask("advsearch", "/api/library/v2/quick-search?q=" + hmUrlEncode(q) + "&artists=0&albums=0&songs=15")
end sub

sub onAdventureSearch(outcome as string, data as dynamic)
    m.adv.busy = false
    if outcome = "success"
        m.adv.songs = rdAdventureSearch(data, int(val(m.adv.from.id)))
        if m.adv.songs.Count() = 0 then m.adv.note = "No songs found for “" + m.adv.query + "”"
    else
        m.adv.note = "Couldn't search. Try again."
    end if
    showAdventure("dest")
end sub

sub planAdventure()
    m.adv.busy = true
    m.adv.note = ""
    showAdventure(m.adv.land)
    m.asked = m.asked + 1
    ask("advplan", rdAdventurePath(m.adv.from.id, m.adv.dest.id, m.adv.steps, m.adv.avoid))
end sub

sub onAdventurePlan(outcome as string, data as dynamic)
    adv = m.adv
    adv.busy = false
    plan = invalid
    if outcome = "success" then plan = rdParseAdventure(data)
    if rdAdventurePlayable(plan)
        if adv.land = "other" and rdSameWay(adv.tracks, plan.tracks) then showToast("No other way between those two songs", false)
        adv.tracks = plan.tracks
    else if adv.tracks.Count() > 0
        ' the way that's shown still stands
        words = "Couldn't plan that journey"
        if outcome = "success" then words = "No other way between those two songs"
        adv.avoid = []
        showToast(words, false)
    else
        adv.note = rdAdventureText(plan, adv.dest.title)
    end if
    showAdventure(adv.land)
end sub

sub pickAnother()
    m.asked = m.asked + 1
    m.adv.dest = invalid
    m.adv.tracks = []
    m.adv.avoid = []
    m.adv.note = ""
    m.adv.busy = false
    if m.adv.songs.Count() > 0 then showAdventure("dest") else showAdventure("find")
end sub

sub playAdventure(fromIdx as integer)
    items = []
    for i = fromIdx to m.adv.tracks.Count() - 1
        items.Push(muTopTrackPlayable(m.top.baseUrl, m.adv.tracks[i], "", ""))
    end for
    if items.Count() = 0 then return
    title = m.adv.dest.title
    n = items.Count()
    lead = items.Shift()
    req = muPlayRequest(lead, items, "AUTO")
    req.note = "Sonic adventure to “" + title + "”: " + muPlural(n, "song")
    closeSheet()
    m.top.playRequest = req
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

' ------------------------------------------------------------ into the queue
'
' a song goes there as it is. the songs of an album, an artist or a list
' are asked for first. the page hears from the player what became of it.

sub addSongs(spec as object, how as string)
    dropRadio()
    if spec.kind = "song"
        if spec.playable <> invalid then sendSongs([spec.playable], how)
        return
    end if
    path = rdSetSongsPath(spec.kind, spec.id)
    if path = "" then return
    m.asked = m.asked + 1
    m.radio = { spec: spec, how: how }
    showToast("Getting the songs…", true)
    ask("addset", path)
end sub

sub onAddSet(outcome as string, data as dynamic)
    if m.radio = invalid then return
    spec = m.radio.spec
    how = m.radio.how
    if outcome <> "success"
        endRadio("Couldn't get those songs. Try again.")
        return
    end if
    items = rdSetPlayables(m.top.baseUrl, spec, data)
    if items.Count() = 0
        endRadio("No songs here to add")
        return
    end if
    m.radio = invalid
    hideToast()
    sendSongs(items, how)
end sub

sub sendSongs(items as object, how as string)
    lead = items.Shift()
    req = muPlayRequest(lead, items, "AUTO")
    req.addTo = "end"
    if how = "playnext" then req.addTo = "next"
    m.top.playRequest = req
end sub

' ------------------------------------------------------------ the server

sub ask(tag as string, path as string)
    askTo(tag, "get", path, "", m.asked)
end sub

sub askTo(tag as string, operation as string, path as string, body as string, stamp as integer)
    task = CreateObject("roSGNode", "ApiTask")
    if task = invalid then return
    m.top.appendChild(task)
    task.observeField("outcome", "onAnswer")
    task.tag = tag
    task.epoch = stamp
    task.operation = operation
    task.path = path
    task.body = body
    ' a song nobody analysed yet is analysed on the spot
    task.deadlineMs = 30000
    if tag = "shuffle" then task.deadlineMs = 12000
    if tag = "taste" then task.deadlineMs = 5000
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
    if tag = "taste"
        onTaste(outcome, data)
        return
    end if
    if tag = "tastesave"
        onTasteSaved(outcome, data, stamp)
        return
    end if
    if stamp <> m.asked then return
    if left(tag, 5) = "radio" then onRadioAnswer(tag, outcome, code, data)
    if tag = "shuffle" then onShuffleAnswer(outcome, data)
    if tag = "addset" then onAddSet(outcome, data)
    if tag = "advsearch" and m.mode = "adventure" then onAdventureSearch(outcome, data)
    if tag = "advplan" and m.mode = "adventure" then onAdventurePlan(outcome, data)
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
