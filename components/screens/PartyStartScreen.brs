' PartyStartScreen — start a watch party: the title
' picker, the show-seed resolving state, and the choices.
' TRANSLATION (method rule, Dec 10, 2026): a translation
' of TvPartyStart.kt (TvPartyStartScreen,
' TvPartyTitlePicker, PartyStartLayout, PartyStartChoices,
' partyCandidates) and WatchPartyText.kt's create words at
' Android main dece11d (0.8.4); the rules live as the wp*
' functions in source/player/partylogic.brs. Study:
' docs/pages/watch-party.md.
'
' Endpoints: GET /api/player/video-catalog (the picker),
' GET /api/video/detail/show/{id} (a show seed's episode
' resolution), POST /api/player/parties (create).
'
' Hosting note: Android renders this surface as an
' overlay over Watching Now; the port pushes it in the
' shell stack (the port's pattern — see the study).

sub init()
    m.canvasRect = m.top.findNode("canvasRect")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.kbGroup = m.top.findNode("kbGroup")
    m.kb = m.top.findNode("kb")
    m.kbTitle = m.top.findNode("kbTitle")
    m.kbDoneBtn = m.top.findNode("kbDoneBtn")
    m.kbDoneLabel = m.top.findNode("kbDoneLabel")
    m.kbCancelBtn = m.top.findNode("kbCancelBtn")
    m.theme = thDefaultTheme()
    resetStartState()
end sub

sub onThemeData()
    td = m.top.themeData
    if td <> invalid and rkType(td) = "roAssociativeArray" and td.Count() > 0
        m.theme = td
        if m.canvasRect <> invalid then m.canvasRect.color = m.theme.bg
    end if
end sub

sub resetStartState()
    m.loaded = false
    m.revoked = false
    m.baseUrl = ""
    ' A decode in flight belongs to the old page/profile —
    ' stop it, or its completion would draw stale data
    ' over the reset (the Home/Library task pattern).
    if m.decodeTask <> invalid
        m.decodeTask.control = "STOP"
        m.top.removeChild(m.decodeTask)
    end if
    m.decodeTask = invalid
    m.lastHttpCode = 0
    m.lastResponseBody = ""
    m.phase = "picker"
    m.catalog = invalid
    m.catalogDone = false
    m.loadFailed = false
    m.query = ""
    m.candidates = []
    m.picked = invalid
    m.pickedFromPicker = false
    m.resolvingFromPicker = false
    m.resolveSeed = invalid
    m.name = ""
    m.schedIdx = 0
    m.mode = "host"
    m.lobbyMusic = true
    m.fromHere = true
    m.creating = false
    m.error = ""
    m.kbMode = ""
    m.kbOpen = false
    m.kbSnapshot = ""
    m.kbTextObserved = false
    m.rows = []
    m.focusRowIdx = 0
    m.rowsScrollY = 0
    m.rowsBaseY = 64
    m.rowsTotalH = 0
    m.attempt = 0
end sub

' ------------------------------------------------------------ load

sub startPartyStart()
    m.attempt = m.attempt + 1
    keepAttempt = m.attempt
    resetStartState()
    m.attempt = keepAttempt
    record = vaultLoad()
    if record = invalid
        m.top.deviceRevoked = true
        return
    end if
    m.baseUrl = record.last_working_base_url
    while right(m.baseUrl, 1) = "/"
        m.baseUrl = left(m.baseUrl, len(m.baseUrl) - 1)
    end while
    if m.top.hasSeed
        seed = wpSeed(m.top.seedType, m.top.seedId, m.top.seedTitle, m.top.seedSubtitle, m.top.seedArtwork, m.top.seedBackdrop, m.top.seedShowId >= 0, m.top.seedShowId, m.top.seedStartAt >= 0, m.top.seedStartAt)
        types = wpPartyTypes()
        if types.DoesExist(seed.itemType)
            m.picked = seed
            m.name = seed.title
            m.phase = "choices"
            m.loaded = true
            buildRows()
            return
        end if
        ' a show (or anything else) resolves first;
        ' resolvePartySeed returns the seed itself for
        ' party types, null for non-shows
        m.resolvingFromPicker = false
        if seed.itemType = "show"
            m.phase = "resolving"
            m.resolveSeed = seed
            m.loaded = true
            buildRows()
            showId = seed.itemId
            if seed.hasShowId then showId = iplIntStr(seed.showId)
            fireApi("showdetail", "get", "/api/video/detail/show/" + showId, "")
            return
        end if
        m.error = seed.title + " has no episodes to watch yet."
        m.phase = "picker"
    end if
    m.loadingGroup.visible = true
    fireApi("catalog", "get", "/api/player/video-catalog", "")
end sub

sub fireApi(tag as string, operation as string, path as string, body as string)
    task = CreateObject("roSGNode", "ApiTask")
    if task = invalid
        onApiResult(tag, "unreachable", invalid)
        return
    end if
    m.top.appendChild(task)
    task.observeField("outcome", "onApiOutcomeField")
    task.tag = tag
    task.epoch = m.attempt
    task.operation = operation
    task.path = path
    task.body = body
    task.control = "RUN"
end sub

sub onApiOutcomeField(event as object)
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid then return
    tag = task.tag
    outcome = task.outcome
    data = task.data
    attempt = task.epoch
    m.lastHttpCode = task.httpCode
    m.lastResponseBody = task.response
    m.top.removeChild(task)
    if attempt <> m.attempt then return
    onApiResult(tag, outcome, data)
end sub

sub onApiResult(tag as string, outcome as string, data as dynamic)
    if tag = "showdetail"
        ' resolvePartySeed reads ANY non-Success as null —
        ' including a revocation — and the start screen
        ' answers with the no-episodes error, not an
        ' unpair (TvPartyStartScreen.choose)
        resolved = invalid
        if outcome = "success"
            detail = vdParseShowDetail(data)
            if detail <> invalid then resolved = wpEpisodeSeed(detail, m.resolveSeed)
        end if
        if resolved = invalid
            m.error = m.resolveSeed.title + " has no episodes to watch yet."
            m.phase = "picker"
            if m.catalog = invalid and not m.catalogDone
                fireApi("catalog", "get", "/api/player/video-catalog", "")
            end if
        else
            m.picked = resolved
            m.name = resolved.title
            m.error = ""
            m.phase = "choices"
        end if
        buildRows()
        return
    end if
    if outcome = "unauthorized"
        if tag = "create"
            ' createWatchParty's DeviceRevoked branch is
            ' an error line on this surface, not an unpair
            m.creating = false
            m.error = "This device was signed out."
            buildRows()
            return
        end if
        if not m.revoked
            m.revoked = true
            m.top.deviceRevoked = true
        end if
        return
    end if
    if tag = "catalog"
        m.catalogDone = true
        if outcome = "success"
            ' The decode runs on CatalogDecodeTask, not
            ' this thread — the picker keeps its loading
            ' state until onDecodeDone lands (see below).
            startCatalogDecode(data)
        else
            m.loadFailed = true
            m.catalog = { movies: [], shows: [], recentEpisodes: [], youtube: [], kinds: { movies: false, shows: false, youtube: false }, libraries: [], watched: { movie: {}, episode: {}, youtube: {} } }
            m.candidates = []
            finishCatalogLoad()
        end if
        return
    end if
    if tag = "create"
        m.creating = false
        if outcome = "success"
            party = wpParsePartyEnvelope(data)
            if party <> invalid
                hasPoint = m.picked.hasStartAt and m.fromHere
                pointSec = 0.0
                if m.picked.hasStartAt then pointSec = m.picked.startAtSec
                m.top.createdParty = { id: party.id, hasPoint: hasPoint, pointSec: pointSec }
                return
            end if
            m.error = "Couldn't open the party. Try again."
        else if outcome = "unreachable"
            m.error = "Couldn't open the party. Try again."
        else
            msg = seHttpErrorText(m.lastHttpCode, m.lastResponseBody)
            if msg = "" then msg = "Couldn't open the party. Try again."
            m.error = msg
        end if
        buildRows()
        return
    end if
end sub

' ------------------------------------------------ catalog decode

' The catalog decode runs on the shared CatalogDecodeTask:
' hmDecodeCatalog walks the whole library, and on a large
' one it blows the render thread's watchdog (the Home
' kill, Dec 11 2026). The page stays in its loading state
' until the decode lands in onDecodeDone.
sub startCatalogDecode(data as dynamic)
    task = CreateObject("roSGNode", "CatalogDecodeTask")
    if task = invalid
        ' No task, no page: decode inline as a last
        ' resort rather than sit on the loading state.
        m.catalog = hmDecodeCatalog(data)
        m.candidates = wpPartyCandidates(m.catalog, m.query, m.baseUrl)
        finishCatalogLoad()
        return
    end if
    m.top.appendChild(task)
    task.observeField("done", "onDecodeDone")
    task.catalogData = data
    m.decodeTask = task
    task.control = "RUN"
end sub

sub onDecodeDone(event as object)
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid then task = m.decodeTask
    if task = invalid then return
    if not rkSameNode(task, m.decodeTask)
        ' A superseded decode (a reset stopped tracking
        ' it): drop it without applying anything.
        m.top.removeChild(task)
        return
    end if
    m.decodeTask = invalid
    m.top.removeChild(task)
    ' A revocation that landed mid-decode: draw nothing,
    ' fire nothing.
    if m.revoked then return
    m.catalog = task.catalogOut
    m.candidates = wpPartyCandidates(m.catalog, m.query, m.baseUrl)
    finishCatalogLoad()
end sub

sub finishCatalogLoad()
    if not m.loaded
        m.loaded = true
        m.loadingGroup.visible = false
    end if
    buildRows()
end sub

' ------------------------------------------------------------ rows

sub buildRows()
    keepId = ""
    keepIdx = 0
    if m.rows.Count() > 0 and m.focusRowIdx < m.rows.Count()
        keepId = m.rows[m.focusRowIdx].id
        keepIdx = m.rows[m.focusRowIdx].focusIdx
    end if
    while m.rowsGroup.getChildCount() > 0
        m.rowsGroup.removeChildIndex(0)
    end while
    m.rows = []
    if m.phase = "resolving"
        g = CreateObject("roSGNode", "Group")
        g.translation = [0, 200]
        m.rowsGroup.appendChild(g)
        g.appendChild(ptLabel("Finding the episode to watch…", 117, 0, 1200, 40, "font:MediumSystemFont", "0xFFFFFF9E"))
        m.rows.Push({ id: "waiting", kind: "none", height: 40, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: 200, cellW: 0 })
        m.rowsTotalH = 240
    else if m.phase = "choices"
        buildChoiceRows()
    else
        buildPickerRows()
    end if
    m.focusRowIdx = 0
    restored = false
    for ri = 0 to m.rows.Count() - 1
        if m.rows[ri].id = keepId and m.rows[ri].nodes.Count() > 0
            m.focusRowIdx = ri
            if keepIdx < m.rows[ri].nodes.Count() then m.rows[ri].focusIdx = keepIdx
            restored = true
        end if
    end for
    if not restored then m.focusRowIdx = firstFocusableRow()
    applyRowFocus()
end sub

function firstFocusableRow() as integer
    for ri = 0 to m.rows.Count() - 1
        if m.rows[ri].nodes.Count() > 0 then return ri
    end for
    return 0
end function

function ptLabel(text as string, x as integer, y as integer, w as integer, h as integer, font as string, color as string) as object
    lab = CreateObject("roSGNode", "Label")
    lab.translation = [x, y]
    lab.width = w
    lab.height = h
    lab.font = font
    lab.color = color
    lab.text = text
    return lab
end function

function ptPill(x as integer, y as integer, text as string) as object
    w = len(text) * 11 + 36
    if w < 90 then w = 90
    g = CreateObject("roSGNode", "Group")
    g.translation = [x, y]
    bg = CreateObject("roSGNode", "Rectangle")
    bg.width = w
    bg.height = 38
    g.appendChild(bg)
    lab = CreateObject("roSGNode", "Label")
    lab.width = w
    lab.height = 38
    lab.horizAlign = "center"
    lab.vertAlign = "center"
    lab.font = "font:SmallBoldSystemFont"
    lab.text = text
    g.appendChild(lab)
    return { group: g, bg: bg, label: lab, x: x, w: w }
end function

function ptBorder(w as integer, h as integer, color as string, t as integer) as object
    g = CreateObject("roSGNode", "Group")
    ww = w + (t * 2)
    hh = h + (t * 2)
    topR = CreateObject("roSGNode", "Rectangle")
    topR.width = ww
    topR.height = t
    topR.color = color
    g.appendChild(topR)
    bottomR = CreateObject("roSGNode", "Rectangle")
    bottomR.translation = [0, hh - t]
    bottomR.width = ww
    bottomR.height = t
    bottomR.color = color
    g.appendChild(bottomR)
    leftR = CreateObject("roSGNode", "Rectangle")
    leftR.width = t
    leftR.height = hh
    leftR.color = color
    g.appendChild(leftR)
    rightR = CreateObject("roSGNode", "Rectangle")
    rightR.translation = [ww - t, 0]
    rightR.width = t
    rightR.height = hh
    rightR.color = color
    g.appendChild(rightR)
    g.translation = [-t, -t]
    return g
end function

sub buildPickerRows()
    y = 0
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    g.appendChild(ptLabel("What are you watching together?", 117, 0, 1250, 52, "font:LargeBoldSystemFont", "0xFFFFFFFF"))
    subText = "Pick a movie or a show. A show starts at the episode you'd watch next."
    subColor = "0xFFFFFF9E"
    if m.error <> ""
        subText = m.error
        subColor = "0xFFFCA5A5"
    else if m.query <> ""
        subText = "Results for """ + m.query + """"
    end if
    g.appendChild(ptLabel(subText, 117, 58, 1250, 34, "font:MediumSystemFont", subColor))
    m.rows.Push({ id: "pheader", kind: "none", height: 96, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 96 + 14
    nodes = []
    cg = CreateObject("roSGNode", "Group")
    cg.translation = [0, y]
    m.rowsGroup.appendChild(cg)
    inner = CreateObject("roSGNode", "Group")
    cg.appendChild(inner)
    searchLabel = "Search"
    if m.query <> "" then searchLabel = "Search again"
    pill = ptPill(117, 0, searchLabel)
    inner.appendChild(pill.group)
    pill.def = { id: "search" }
    nodes.Push(pill)
    if m.query <> ""
        pill2 = ptPill(117 + pill.w + 12, 0, "Show everything")
        inner.appendChild(pill2.group)
        pill2.def = { id: "showall" }
        nodes.Push(pill2)
    end if
    m.rows.Push({ id: "psearch", kind: "pills", height: 44, group: cg, inner: inner, nodes: nodes, items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 44 + 16
    statusText = ""
    if m.catalog = invalid
        statusText = "Loading your library…"
    else if m.loadFailed
        statusText = "Couldn't load your library. Check the server and try again."
    else if m.candidates.Count() = 0 and m.query <> ""
        statusText = "Nothing matches. Try another search."
    else if m.candidates.Count() = 0
        statusText = "No movies or shows to watch yet."
    end if
    if statusText <> ""
        sg = CreateObject("roSGNode", "Group")
        sg.translation = [0, y]
        m.rowsGroup.appendChild(sg)
        colr = "0xFFFFFF9E"
        if m.loadFailed then colr = "0xFFFCA5A5"
        sg.appendChild(ptLabel(statusText, 117, 0, 1250, 36, "font:MediumSystemFont", colr))
        m.rows.Push({ id: "pstatus", kind: "none", height: 40, group: sg, inner: sg, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 40
    else
        per = 7
        i = 0
        tileRow = 0
        while i < m.candidates.Count()
            slice = []
            j = i
            while j < m.candidates.Count() and j < i + per
                slice.Push(m.candidates[j])
                j = j + 1
            end while
            row = buildTileRow(y, slice, tileRow)
            tileRow = tileRow + 1
            m.rows.Push(row)
            y = y + row.height + 14
            i = i + per
        end while
    end if
    m.rowsTotalH = y
end sub

function buildTileRow(topY as integer, slice as object, rowIdx as integer) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, topY]
    m.rowsGroup.appendChild(g)
    clip = CreateObject("roSGNode", "Group")
    clip.clippingRect = [0, 0, 1620, 292]
    g.appendChild(clip)
    inner = CreateObject("roSGNode", "Group")
    clip.appendChild(inner)
    nodes = []
    x = 117
    for each s in slice
        cell = CreateObject("roSGNode", "Group")
        cell.translation = [x, 0]
        bg = CreateObject("roSGNode", "Rectangle")
        bg.width = 156
        bg.height = 234
        bg.color = "0xFFFFFF14"
        cell.appendChild(bg)
        if s.hasArtwork
            url = hmResolveArtwork(m.baseUrl, s.artwork)
            if url <> ""
                p = CreateObject("roSGNode", "Poster")
                p.width = 156
                p.height = 234
                p.loadDisplayMode = "scaleToFill"
                rkArt(p, url)
                cell.appendChild(p)
            end if
        end if
        ring = ptBorder(156, 234, "0xFFFFFFFF", 4)
        ring.visible = false
        cell.appendChild(ring)
        cell.appendChild(ptLabel(s.title, 0, 242, 177, 26, "font:SmallBoldSystemFont", "0xFFFFFFFF"))
        tileSub = "Show"
        if s.itemType = "movie"
            tileSub = s.subtitle
            if tileSub = "" then tileSub = "Movie"
        end if
        cell.appendChild(ptLabel(tileSub, 0, 268, 177, 24, "font:SmallSystemFont", "0xFFFFFF9E"))
        inner.appendChild(cell)
        nodes.Push({ group: cell, ring: ring, x: x, item: s })
        x = x + 156 + 21
    end for
    return { id: wpTileRowId(rowIdx), kind: "cards", height: 292, group: g, inner: inner, nodes: nodes, items: slice, focusIdx: 0, top: topY, cellW: 156 }
end function

function buildSettingRow(topY as integer, rowId as string, labelText as string, defs as object) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, topY]
    m.rowsGroup.appendChild(g)
    g.appendChild(ptLabel(labelText, 117, 4, 210, 32, "font:MediumSystemFont", "0xFFFFFF9E"))
    inner = CreateObject("roSGNode", "Group")
    g.appendChild(inner)
    nodes = []
    x = 340
    for each d in defs
        pill = ptPill(x, 0, d.label)
        inner.appendChild(pill.group)
        pill.def = d.def
        pill.sel = d.sel
        nodes.Push(pill)
        x = x + pill.w + 10
    end for
    return { id: rowId, kind: "pills", height: 44, group: g, inner: inner, nodes: nodes, items: defs, focusIdx: 0, top: topY, cellW: 0 }
end function

sub buildChoiceRows()
    sel = m.picked
    y = 0
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    g.appendChild(ptLabel("Start a watch party", 117, 0, 1250, 52, "font:LargeBoldSystemFont", "0xFFFFFFFF"))
    m.rows.Push({ id: "chead", kind: "none", height: 56, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 56 + 14
    ' the title column, stacked: poster, eyebrow, title,
    ' subtitle (when not contained in the title)
    tg = CreateObject("roSGNode", "Group")
    tg.translation = [0, y]
    m.rowsGroup.appendChild(tg)
    bg = CreateObject("roSGNode", "Rectangle")
    bg.translation = [117, 0]
    bg.width = 120
    bg.height = 180
    bg.color = "0xFFFFFF14"
    tg.appendChild(bg)
    if sel.hasArtwork
        url = hmResolveArtwork(m.baseUrl, sel.artwork)
        if url <> ""
            p = CreateObject("roSGNode", "Poster")
            p.translation = [117, 0]
            p.width = 120
            p.height = 180
            p.loadDisplayMode = "scaleToFill"
            rkArt(p, url)
            tg.appendChild(p)
        end if
    end if
    tg.appendChild(ptLabel("WATCH PARTY", 261, 6, 1100, 28, "font:SmallBoldSystemFont", m.theme.accent_light))
    titleLab = ptLabel(sel.title, 261, 38, 1100, 76, "font:LargeBoldSystemFont", "0xFFFFFFFF")
    titleLab.wrap = true
    titleLab.maxLines = 2
    tg.appendChild(titleLab)
    if sel.hasSubtitle and hmTrim(sel.subtitle) <> "" and instr(1, sel.title, sel.subtitle) = 0
        tg.appendChild(ptLabel(sel.subtitle, 261, 118, 1100, 30, "font:MediumSystemFont", "0xFFFFFF9E"))
    end if
    m.rows.Push({ id: "ctitle", kind: "none", height: 180, group: tg, inner: tg, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 180 + 18
    row = buildSettingRow(y, "watching", "Watching", [{ label: "Change title", sel: false, def: { id: "change" } }])
    m.rows.Push(row)
    y = y + 44 + 10
    nameLabel = m.name
    if hmTrim(nameLabel) = "" then nameLabel = sel.title
    row = buildSettingRow(y, "name", "Name", [{ label: nameLabel, sel: false, def: { id: "name" } }])
    m.rows.Push(row)
    y = y + 44 + 10
    if sel.hasStartAt
        defs = [
            { label: wpFromHereLabel(sel.startAtSec), sel: m.fromHere, def: { id: "fromhere" } },
            { label: "The beginning", sel: not m.fromHere, def: { id: "beginning" } }
        ]
        row = buildSettingRow(y, "startfrom", "Start from", defs)
        m.rows.Push(row)
        y = y + 44 + 10
    end if
    schedDefs = []
    schedOpts = [{ has: false, mins: 0 }, { has: true, mins: 30 }, { has: true, mins: 60 }, { has: true, mins: 120 }]
    for i = 0 to schedOpts.Count() - 1
        o = schedOpts[i]
        schedDefs.Push({ label: wpWhenLabel(o.has, o.mins), sel: (i = m.schedIdx), def: { id: "when", idx: i } })
    end for
    row = buildSettingRow(y, "when", "When", schedDefs)
    m.rows.Push(row)
    y = y + 44 + 10
    modeDefs = [
        { label: wpControlLabel("host"), sel: (m.mode = "host"), def: { id: "mode", mode: "host" } },
        { label: wpControlLabel("everyone"), sel: (m.mode = "everyone"), def: { id: "mode", mode: "everyone" } }
    ]
    row = buildSettingRow(y, "playback", "Playback", modeDefs)
    m.rows.Push(row)
    y = y + 44 + 10
    musicDefs = [
        { label: "On", sel: m.lobbyMusic, def: { id: "music", on: true } },
        { label: "Off", sel: not m.lobbyMusic, def: { id: "music", on: false } }
    ]
    row = buildSettingRow(y, "music", "Lobby music", musicDefs)
    m.rows.Push(row)
    y = y + 44 + 14
    hasSchedule = m.schedIdx > 0
    ng = CreateObject("roSGNode", "Group")
    ng.translation = [0, y]
    m.rowsGroup.appendChild(ng)
    ng.appendChild(ptLabel(wpCreateNote(hasSchedule), 117, 0, 1300, 32, "font:MediumSystemFont", "0xFFFFFF9E"))
    m.rows.Push({ id: "note", kind: "none", height: 34, group: ng, inner: ng, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 34 + 8
    if m.error <> ""
        eg = CreateObject("roSGNode", "Group")
        eg.translation = [0, y]
        m.rowsGroup.appendChild(eg)
        eg.appendChild(ptLabel(m.error, 117, 0, 1300, 32, "font:MediumSystemFont", "0xFFFCA5A5"))
        m.rows.Push({ id: "cerror", kind: "none", height: 34, group: eg, inner: eg, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 34 + 8
    end if
    nodes = []
    cg = CreateObject("roSGNode", "Group")
    cg.translation = [0, y]
    m.rowsGroup.appendChild(cg)
    inner = CreateObject("roSGNode", "Group")
    cg.appendChild(inner)
    create = ptPill(117, 0, wpCreateLabel(hasSchedule, m.creating))
    inner.appendChild(create.group)
    create.def = { id: "create" }
    create.primary = true
    nodes.Push(create)
    cancel = ptPill(117 + create.w + 12, 0, "Cancel")
    inner.appendChild(cancel.group)
    cancel.def = { id: "cancel" }
    nodes.Push(cancel)
    m.rows.Push({ id: "cactions", kind: "pills", height: 44, group: cg, inner: inner, nodes: nodes, items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 44
    m.rowsTotalH = y
end sub

' ------------------------------------------------------------ focus

sub applyRowFocus()
    if m.rows.Count() = 0 then return
    for ri = 0 to m.rows.Count() - 1
        row = m.rows[ri]
        focused = (ri = m.focusRowIdx)
        if row.kind = "pills"
            tx = 0
            for ni = 0 to row.nodes.Count() - 1
                nd = row.nodes[ni]
                if focused and ni = row.focusIdx
                    nd.bg.color = "0xFFFFFFFF"
                    nd.label.color = m.theme.ink
                else if nd.DoesExist("sel") and nd.sel
                    nd.bg.color = "0xFFFFFF29"
                    nd.label.color = "0xFFFFFFFF"
                else if nd.DoesExist("primary") and nd.primary
                    nd.bg.color = m.theme.accent
                    nd.label.color = "0xFFFFFFFF"
                else
                    nd.bg.color = "0xFFFFFF1F"
                    nd.label.color = "0xFFFFFFFF"
                end if
                if ni = row.focusIdx
                    if nd.x + nd.w + tx > 1620 - 48 then tx = 1620 - 48 - (nd.x + nd.w)
                    if nd.x + tx < 117 then tx = 117 - nd.x
                    if tx > 0 then tx = 0
                end if
            end for
            if row.inner <> invalid then row.inner.translation = [tx, 0]
        else if row.kind = "cards"
            tx = 0
            for ni = 0 to row.nodes.Count() - 1
                nd = row.nodes[ni]
                if nd.DoesExist("ring") and nd.ring <> invalid then nd.ring.visible = (focused and ni = row.focusIdx)
                if ni = row.focusIdx
                    if nd.x + tx < 117 then tx = 117 - nd.x
                    if nd.x + row.cellW + tx > 1620 - 48 then tx = 1620 - 48 - (nd.x + row.cellW)
                    if tx > 0 then tx = 0
                end if
            end for
            if row.inner <> invalid then row.inner.translation = [tx, 0]
        end if
    end for
    row = m.rows[m.focusRowIdx]
    viewH = 1080 - m.rowsBaseY
    if row.top - m.rowsScrollY < 0 then m.rowsScrollY = row.top
    if row.top + row.height - m.rowsScrollY > viewH then m.rowsScrollY = row.top + row.height - viewH
    maxScroll = m.rowsTotalH - viewH
    if maxScroll < 0 then maxScroll = 0
    if m.rowsScrollY > maxScroll then m.rowsScrollY = maxScroll
    if m.rowsScrollY < 0 then m.rowsScrollY = 0
    m.rowsGroup.translation = [0, m.rowsBaseY - m.rowsScrollY]
end sub

function focusRow() as object
    if m.rows.Count() = 0 then return invalid
    return m.rows[m.focusRowIdx]
end function

function nextFocusable(fromIdx as integer, dir as integer) as integer
    i = fromIdx + dir
    while i >= 0 and i < m.rows.Count()
        if m.rows[i].nodes.Count() > 0 then return i
        i = i + dir
    end while
    return -1
end function

' ------------------------------------------------------------ actions

sub chooseCandidate(s as object)
    m.error = ""
    types = wpPartyTypes()
    if types.DoesExist(s.itemType)
        m.picked = s
        m.name = s.title
        m.pickedFromPicker = true
        m.phase = "choices"
        buildRows()
        return
    end if
    m.resolvingFromPicker = true
    m.pickedFromPicker = true
    m.resolveSeed = s
    m.phase = "resolving"
    buildRows()
    showId = s.itemId
    if s.hasShowId then showId = iplIntStr(s.showId)
    fireApi("showdetail", "get", "/api/video/detail/show/" + showId, "")
end sub

sub doCreate()
    sel = m.picked
    if sel = invalid or m.creating then return
    m.creating = true
    m.error = ""
    buildRows()
    hasSchedule = m.schedIdx > 0
    schedSec = 0&
    if hasSchedule
        mins = [0, 30, 60, 120][m.schedIdx]
        nowDt = CreateObject("roDateTime")
        schedSec = nowDt.asSeconds() * 1& + mins * 60&
    end if
    fireApi("create", "post", "/api/player/parties", wpCreateBody(m.name, sel, hasSchedule, schedSec, m.mode, m.lobbyMusic, m.fromHere))
end sub

sub pressFocused(row as object)
    if row.nodes.Count() = 0 then return
    nd = row.nodes[row.focusIdx]
    if row.id = "psearch"
        if nd.def.id = "search"
            openKeyboard("search")
        else if nd.def.id = "showall"
            m.query = ""
            m.candidates = wpPartyCandidates(m.catalog, "", m.baseUrl)
            buildRows()
        end if
        return
    end if
    if left(row.id, 6) = "tiles-"
        chooseCandidate(nd.item)
        return
    end if
    if row.id = "watching"
        m.phase = "picker"
        ' a seeded start never fetched the catalog the
        ' picker needs; fetch it on first entry
        if m.catalog = invalid and not m.catalogDone
            fireApi("catalog", "get", "/api/player/video-catalog", "")
        end if
        buildRows()
        return
    end if
    if row.id = "name"
        openKeyboard("name")
        return
    end if
    if row.id = "startfrom"
        m.fromHere = (nd.def.id = "fromhere")
        buildRows()
        return
    end if
    if row.id = "when"
        m.schedIdx = nd.def.idx
        buildRows()
        return
    end if
    if row.id = "playback"
        m.mode = nd.def.mode
        buildRows()
        return
    end if
    if row.id = "music"
        m.lobbyMusic = nd.def.on
        buildRows()
        return
    end if
    if row.id = "cactions"
        if nd.def.id = "create" then doCreate()
        if nd.def.id = "cancel" then m.top.closeRequest = "cancel"
        return
    end if
end sub

' ------------------------------------------------------------ keyboard

function ptTextBox() as dynamic
    if m.kb = invalid then return invalid
    tbox = m.kb.textEditBox
    if tbox = invalid then tbox = m.kb.findNode("textEditBox")
    return tbox
end function

sub openKeyboard(mode as string)
    m.kbMode = mode
    m.kbOpen = true
    if mode = "search"
        m.kbTitle.text = "Search movies and shows"
        m.kbDoneLabel.text = "Search"
        m.kbSnapshot = m.query
    else
        m.kbTitle.text = "Name the party"
        m.kbDoneLabel.text = "Save"
        m.kbSnapshot = m.name
    end if
    m.kbGroup.visible = true
    tbox = ptTextBox()
    if tbox <> invalid
        if mode = "search"
            tbox.text = m.query
            tbox.hintText = "Title"
        else
            tbox.text = m.name
            tbox.hintText = "Party name"
            if m.picked <> invalid and m.picked.title <> "" then tbox.hintText = m.picked.title
        end if
        if not m.kbTextObserved
            m.kbTextObserved = true
            tbox.observeField("text", "onKbText")
        end if
    end if
    if m.kb <> invalid then m.kb.setFocus(true)
end sub

sub closeKeyboard(commit as boolean)
    tbox = ptTextBox()
    text = ""
    if tbox <> invalid then text = hmTrim(tbox.text)
    if commit
        if m.kbMode = "search"
            m.query = text
            m.candidates = wpPartyCandidates(m.catalog, m.query, m.baseUrl)
        else
            m.name = text
            if m.name = "" and m.picked <> invalid then m.name = m.picked.title
        end if
    else
        if m.kbMode = "search" then m.query = m.kbSnapshot else m.name = m.kbSnapshot
    end if
    m.kbOpen = false
    m.kbMode = ""
    m.kbGroup.visible = false
    m.top.setFocus(true)
    buildRows()
end sub

sub onKbText(event as object)
    ' the prompt's text commits on Done (TvPartyTextPrompt
    ' holds its own state until then); nothing live here
end sub

' ------------------------------------------------------------ keys

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return true
    if m.kbOpen
        if key = "back"
            closeKeyboard(false)
            return true
        end if
        if key = "OK"
            if m.kbDoneBtn.hasFocus()
                closeKeyboard(true)
                return true
            end if
            if m.kbCancelBtn.hasFocus()
                closeKeyboard(false)
                return true
            end if
        end if
        return true
    end if
    if key = "back"
        if m.phase = "picker" and m.picked <> invalid
            m.phase = "choices"
            buildRows()
            return true
        end if
        if m.phase = "resolving" and m.resolvingFromPicker
            ' cancel the resolve: the attempt bump drops
            ' its late answer
            m.attempt = m.attempt + 1
            m.phase = "picker"
            buildRows()
            return true
        end if
        return false
    end if
    if not m.loaded
        return true
    end if
    if key = "options" then return true
    row = focusRow()
    if row = invalid then return true
    if key = "right"
        if row.focusIdx < row.nodes.Count() - 1
            row.focusIdx = row.focusIdx + 1
            applyRowFocus()
        end if
        return true
    else if key = "left"
        if row.focusIdx > 0
            row.focusIdx = row.focusIdx - 1
            applyRowFocus()
            return true
        end if
        return false
    else if key = "down"
        nxt = nextFocusable(m.focusRowIdx, 1)
        if nxt >= 0
            m.focusRowIdx = nxt
            applyRowFocus()
        end if
        return true
    else if key = "up"
        nxt = nextFocusable(m.focusRowIdx, -1)
        if nxt >= 0
            m.focusRowIdx = nxt
            applyRowFocus()
            return true
        end if
        return false
    else if key = "OK"
        pressFocused(row)
        return true
    end if
    return true
end function
