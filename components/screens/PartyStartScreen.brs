' PartyStartScreen — start a watch party: the title
' picker, the show-seed resolving state, and the choices.
' TRANSLATION (method rule, Dec 10, 2026): a translation
' of TvPartyStart.kt (TvPartyStartScreen,
' TvPartyTitlePicker, PartyStartLayout, PartyStartChoices,
' partyCandidates), TvPartyParts.kt (PartyBackdrop,
' PartyTvButton, PartyTvChoice, PartySettingRow,
' PartyWaiting) and WatchPartyText.kt's create words at
' Android main ee39d5e6 (0.8.5); the rules live as the wp*
' functions in source/player/partylogic.brs. Study:
' docs/pages/watch-party.md.
'
' DESIGN REBUILD (Dec 11, 2026): the rendering is the
' Android layout at the 1920x1080 frame — the picker over
' Ink with its header-row search buttons and the adaptive
' grid's 316px tiles, the choices as two columns (the
' fixed title column at the left, the setting rows at
' x=642) over the picked title's PartyBackdrop. Behavior
' (flows, focus model, polling) is the earlier port's,
' unchanged.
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
    m.bgGroup = m.top.findNode("bgGroup")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.titleGroup = m.top.findNode("titleGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.loadingLabel = m.top.findNode("loadingLabel")
    m.kbGroup = m.top.findNode("kbGroup")
    m.kb = m.top.findNode("kb")
    m.kbTitle = m.top.findNode("kbTitle")
    m.kbDoneBtn = m.top.findNode("kbDoneBtn")
    m.kbDoneLabel = m.top.findNode("kbDoneLabel")
    m.kbDoneBg = m.top.findNode("kbDoneBg")
    m.kbCancelBtn = m.top.findNode("kbCancelBtn")
    m.kbCancelLabel = m.top.findNode("kbCancelLabel")
    m.kbCancelBg = m.top.findNode("kbCancelBg")
    m.theme = thDefaultTheme()
    ' the static chrome's fonts: the loading line is
    ' PartyWaiting's words (18 sp semibold, TextSoft), the
    ' prompt's title and buttons take the Roboto faces
    if m.loadingLabel <> invalid then m.loadingLabel.font = uiFont(18, "semibold")
    if m.kbTitle <> invalid then m.kbTitle.font = uiFont(20, "extrabold")
    if m.kbDoneLabel <> invalid then m.kbDoneLabel.font = uiFont(15, "semibold")
    if m.kbCancelLabel <> invalid then m.kbCancelLabel.font = uiFont(15, "semibold")
    resetStartState()
end sub

sub onThemeData()
    td = m.top.themeData
    if td <> invalid and rkType(td) = "roAssociativeArray" and td.Count() > 0
        m.theme = td
        ' both phases sit on Ink (PartyBackdrop's fill and
        ' the picker's background), not the canvas bg
        if m.canvasRect <> invalid then m.canvasRect.color = m.theme.ink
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
    ' rows are laid out in frame coordinates (the first
    ' row's top is its frame y), so no base offset
    m.rowsBaseY = 0
    m.rowsTotalH = 0
    ' the left edge the focused pill/tile is kept inside:
    ' the picker's content edge, or the choices column's
    m.focusLeft = 112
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
    while m.bgGroup.getChildCount() > 0
        m.bgGroup.removeChildIndex(0)
    end while
    while m.titleGroup.getChildCount() > 0
        m.titleGroup.removeChildIndex(0)
    end while
    m.rows = []
    if m.phase = "resolving"
        ' PartyWaiting: the words centered over Ink
        m.focusLeft = 112
        g = CreateObject("roSGNode", "Group")
        g.translation = [0, 0]
        m.rowsGroup.appendChild(g)
        g.appendChild(uiLabel("Finding the episode to watch…", 0, 516, 1920, 44, 18, "semibold", m.theme.text_soft, "center"))
        m.rows.Push({ id: "waiting", kind: "none", height: 1080, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: 0, cellW: 0 })
        m.rowsTotalH = 1080
    else if m.phase = "choices"
        m.focusLeft = 642
        buildChoiceRows()
    else
        m.focusLeft = 112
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

' ------------------------------------------------------------ pieces
' PartyTvButton / PartyTvChoice (TvPartyParts.kt): a pill
' that hugs its measured content (18 dp sides, 10 dp top
' and bottom), white-filled with ink content while focused
' (tvFocusFill), the accent at rest for the primary, rose
' at 0.18 for danger, white at 0.10 for the rest; a choice
' is the smaller pill with a check when chosen. Widths are
' measured (uiTextWidth), never counted.

function ptLabel(text as string, x as integer, y as integer, w as integer, h as integer, sp as float, weight as string, color as string) as object
    return uiLabel(text, x, y, w, h, sp, weight, color, "left")
end function

' the eyebrow's 1.4 sp tracking: hair spaces between the
' letters (the sidebar's sbTracked idiom)
function ptTracked(text as string) as string
    out = ""
    for i = 1 to len(text)
        if i > 1 then out = out + chr(8202)
        out = out + mid(text, i, 1)
    end for
    return out
end function

' repaint a pill's fill: a 9-patch Poster takes a tint, a
' Rectangle its color
sub ptSetBg(node as object, color as string)
    if node = invalid then return
    if node.subtype() = "Rectangle"
        node.color = color
    else
        uiTint(node, color)
    end if
end sub

function ptButton(x as integer, y as integer, text as string, opts as object) as object
    primary = false
    danger = false
    iconName = ""
    emoji = ""
    fixedW = 0
    dimmed = false
    if opts <> invalid
        if opts.DoesExist("primary") then primary = opts.primary
        if opts.DoesExist("danger") then danger = opts.danger
        if opts.DoesExist("icon") then iconName = opts.icon
        if opts.DoesExist("emoji") then emoji = opts.emoji
        if opts.DoesExist("fixedW") then fixedW = opts.fixedW
        if opts.DoesExist("dimmed") then dimmed = opts.dimmed
    end if
    weight = "semibold"
    if primary then weight = "extrabold"
    labelW = uiTextWidth(text, 15, weight) + 4
    iconW = 0
    if iconName <> "" then iconW = 52
    emojiW = 0
    if emoji <> "" then emojiW = 60
    contentW = iconW + emojiW + labelW
    w = fixedW
    if w <= 0 then w = 72 + contentW
    g = CreateObject("roSGNode", "Group")
    g.translation = [x, y]
    fill = "0xFFFFFF1A"
    if primary then fill = m.theme.accent
    if danger then fill = "0xF43F5E2E"
    bg = uiRound(0, 0, w, 76, 38, fill)
    g.appendChild(bg)
    ringColor = "0xFFFFFF29"
    if danger then ringColor = "0xF43F5E77"
    ring = uiRing(0, 0, w, 76, 38, 2, ringColor)
    g.appendChild(ring)
    startX = (w - contentW) \ 2
    iconNode = invalid
    if iconName <> ""
        iconNode = uiIcon(iconName, startX, 20, 36, "0xFFFFFFFF")
        g.appendChild(iconNode)
    end if
    emojiNode = invalid
    if emoji <> ""
        ' the emoji rides over the tint in its own colours,
        ' in a system font (Roboto carries no emoji glyphs)
        emojiNode = CreateObject("roSGNode", "Label")
        emojiNode.translation = [startX + iconW, 0]
        emojiNode.width = 44
        emojiNode.height = 76
        emojiNode.horizAlign = "center"
        emojiNode.vertAlign = "center"
        emojiNode.font = "font:LargeBoldSystemFont"
        emojiNode.text = emoji
        g.appendChild(emojiNode)
    end if
    labelColor = "0xFFFFFFFF"
    if danger then labelColor = "0xFDA4AFFF"
    lab = uiLabel(text, startX + iconW + emojiW, 0, labelW, 76, 15, weight, labelColor, "left")
    g.appendChild(lab)
    if dimmed then g.opacity = 0.42
    rec = { group: g, bg: bg, ring: ring, label: lab, icon: iconNode, checkIcon: invalid, emojiLabel: emojiNode, x: x, w: w, h: 76, isChoice: false, primary: primary, danger: danger, sel: false }
    rec.dim = dimmed
    return rec
end function

function ptChoice(x as integer, y as integer, text as string, selected as boolean) as object
    checkW = 0
    if selected then checkW = 42
    labelW = uiTextWidth(text, 14, "semibold") + 4
    w = 56 + checkW + labelW
    g = CreateObject("roSGNode", "Group")
    g.translation = [x, y]
    fill = "0xFFFFFF1A"
    if selected then fill = thAlpha(m.theme.accent, "57")
    bg = uiRound(0, 0, w, 66, 33, fill)
    g.appendChild(bg)
    ringColor = "0xFFFFFF24"
    if selected then ringColor = m.theme.accent_light
    ring = uiRing(0, 0, w, 66, 33, 2, ringColor)
    g.appendChild(ring)
    checkNode = invalid
    if selected
        checkNode = uiIcon("check", 28, 18, 30, "0xFFFFFFFF")
        g.appendChild(checkNode)
    end if
    lab = uiLabel(text, 28 + checkW, 0, labelW, 66, 14, "semibold", "0xFFFFFFFF", "left")
    g.appendChild(lab)
    rec = { group: g, bg: bg, ring: ring, label: lab, icon: invalid, checkIcon: checkNode, emojiLabel: invalid, x: x, w: w, h: 66, isChoice: true, primary: false, danger: false, sel: selected }
    rec.dim = false
    return rec
end function

' the focus dress: white fill, ink content while focused
' (the emoji keeps its colours — it is not tinted); at
' rest, the fill Android gives the button's kind
sub ptPaintPill(nd as object, focused as boolean)
    if focused
        ptSetBg(nd.bg, "0xFFFFFFFF")
        nd.label.color = m.theme.ink
        if nd.icon <> invalid then uiTint(nd.icon, m.theme.ink)
        if nd.checkIcon <> invalid then uiTint(nd.checkIcon, m.theme.ink)
    else if nd.isChoice
        if nd.sel
            ptSetBg(nd.bg, thAlpha(m.theme.accent, "57"))
        else
            ptSetBg(nd.bg, "0xFFFFFF1A")
        end if
        nd.label.color = "0xFFFFFFFF"
        if nd.checkIcon <> invalid then uiTint(nd.checkIcon, "0xFFFFFFFF")
    else if nd.primary
        ptSetBg(nd.bg, m.theme.accent)
        nd.label.color = "0xFFFFFFFF"
        if nd.icon <> invalid then uiTint(nd.icon, "0xFFFFFFFF")
    else if nd.danger
        ptSetBg(nd.bg, "0xF43F5E2E")
        nd.label.color = "0xFDA4AFFF"
        if nd.icon <> invalid then uiTint(nd.icon, "0xFFFFFFFF")
    else
        ptSetBg(nd.bg, "0xFFFFFF1A")
        nd.label.color = "0xFFFFFFFF"
        if nd.icon <> invalid then uiTint(nd.icon, "0xFFFFFFFF")
    end if
end sub

sub buildPickerRows()
    ' the header: title and subline at the left, the
    ' search buttons at the right of the same row
    y = 64
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    g.appendChild(ptLabel("What are you watching together?", 112, 0, 1150, 58, 24, "extrabold", "0xFFFFFFFF"))
    subText = "Pick a movie or a show. A show starts at the episode you'd watch next."
    subColor = m.theme.text_soft
    if m.error <> ""
        subText = m.error
        subColor = "0xFCA5A5FF"
    else if m.query <> ""
        subText = "Results for """ + m.query + """"
    end if
    g.appendChild(ptLabel(subText, 112, 62, 1150, 34, 14, "regular", subColor))
    m.rows.Push({ id: "pheader", kind: "none", height: 100, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
    ' the search buttons ride the header row (their own
    ' focus row, right-aligned to the end padding)
    nodes = []
    cg = CreateObject("roSGNode", "Group")
    cg.translation = [0, y]
    m.rowsGroup.appendChild(cg)
    inner = CreateObject("roSGNode", "Group")
    cg.appendChild(inner)
    searchLabel = "Search"
    if m.query <> "" then searchLabel = "Search again"
    search = ptButton(0, 0, searchLabel, { icon: "search" })
    search.def = { id: "search" }
    nodes.Push(search)
    showall = invalid
    if m.query <> ""
        showall = ptButton(0, 0, "Show everything", {})
        showall.def = { id: "showall" }
        nodes.Push(showall)
    end if
    cursor = 1824
    if showall <> invalid
        cursor = cursor - showall.w
        showall.x = cursor
        showall.group.translation = [cursor, 0]
        cursor = cursor - 32
    end if
    cursor = cursor - search.w
    search.x = cursor
    search.group.translation = [cursor, 0]
    inner.appendChild(search.group)
    if showall <> invalid then inner.appendChild(showall.group)
    m.rows.Push({ id: "psearch", kind: "pills", height: 76, group: cg, inner: inner, nodes: nodes, items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 100 + 28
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
        colr = m.theme.text_soft
        if m.loadFailed then colr = "0xFCA5A5FF"
        sg.appendChild(ptLabel(statusText, 112, 0, 1500, 36, 15, "regular", colr))
        m.rows.Push({ id: "pstatus", kind: "none", height: 40, group: sg, inner: sg, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 40
    else
        per = 5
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
            y = y + row.height + 36
            i = i + per
        end while
    end if
    m.rowsTotalH = y + 64
end sub

function buildTileRow(topY as integer, slice as object, rowIdx as integer) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, topY]
    m.rowsGroup.appendChild(g)
    ' the clip carries headroom for the focused tile's
    ' 1.028 lift (tvArtFocus), so the ring and the scaled
    ' art are not cut at the row's edges; the shift node
    ' takes the focus scroll, the offset node the headroom
    clip = CreateObject("roSGNode", "Group")
    clip.translation = [0, -12]
    clip.clippingRect = [0, 0, 1920, 576]
    g.appendChild(clip)
    inner = CreateObject("roSGNode", "Group")
    clip.appendChild(inner)
    offset = CreateObject("roSGNode", "Group")
    offset.translation = [0, 12]
    inner.appendChild(offset)
    nodes = []
    x = 112
    for each s in slice
        cell = CreateObject("roSGNode", "Group")
        cell.translation = [x, 0]
        cell.scaleRotateCenter = [158, 237]
        url = ""
        if s.hasArtwork then url = hmResolveArtwork(m.baseUrl, s.artwork)
        art = uiArt(url, 0, 0, 316, 474, 20, m.theme.card)
        cell.appendChild(art.group)
        ring = uiRing(0, 0, 316, 474, 20, 6, "0xFFFFFFFF")
        ring.visible = false
        cell.appendChild(ring)
        cell.appendChild(ptLabel(s.title, 0, 486, 316, 32, 13, "bold", "0xFFFFFFFF"))
        tileSub = "Show"
        if s.itemType = "movie"
            tileSub = s.subtitle
            if tileSub = "" then tileSub = "Movie"
        end if
        cell.appendChild(ptLabel(tileSub, 0, 522, 316, 27, 11, "regular", m.theme.text_secondary))
        offset.appendChild(cell)
        nodes.Push({ group: cell, ring: ring, x: x, item: s })
        x = x + 316 + 32
    end for
    return { id: wpTileRowId(rowIdx), kind: "cards", height: 552, group: g, inner: inner, nodes: nodes, items: slice, focusIdx: 0, top: topY, cellW: 316 }
end function

' a setting's row (PartySettingRow): the name in
' TextSecondary bold at the choices column's left, its
' choices right of the 118 dp name column, 10 dp apart.
' useChoices draws PartyTvChoices; otherwise buttons.
function buildSettingRow(topY as integer, rowId as string, labelText as string, defs as object, useChoices as boolean) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, topY]
    m.rowsGroup.appendChild(g)
    g.appendChild(ptLabel(labelText, 642, 0, 236, 66, 13, "bold", m.theme.text_secondary))
    inner = CreateObject("roSGNode", "Group")
    g.appendChild(inner)
    nodes = []
    x = 878
    for each d in defs
        if useChoices
            pill = ptChoice(x, 0, d.label, d.sel)
        else
            opts = {}
            if d.DoesExist("fixedW") then opts.fixedW = d.fixedW
            pill = ptButton(x, 0, d.label, opts)
        end if
        inner.appendChild(pill.group)
        pill.def = d.def
        nodes.Push(pill)
        x = x + pill.w + 20
    end for
    h = 66
    if not useChoices then h = 76
    return { id: rowId, kind: "pills", height: h, group: g, inner: inner, nodes: nodes, items: defs, focusIdx: 0, top: topY, cellW: 0 }
end function

sub buildChoiceRows()
    sel = m.picked
    ' PartyBackdrop: the picked title's backdrop (else
    ' its artwork) at 0.42 under the ink gradient.
    ' DIVERGENCE (backdrop gradient): Android's gradient
    ' is three ink stops (0.96 / 0.82 / 0.62); the port
    ' layers a solid ink at the 0.62 stop under the
    ' flipped ramp sprite, which lands the same ends.
    backPath = ""
    if sel.hasBackdrop
        backPath = sel.backdrop
    else if sel.hasArtwork
        backPath = sel.artwork
    end if
    if backPath <> ""
        burl = hmResolveArtwork(m.baseUrl, backPath)
        if burl <> ""
            bp = CreateObject("roSGNode", "Poster")
            bp.width = 1920
            bp.height = 1080
            bp.loadDisplayMode = "scaleToZoom"
            bp.opacity = 0.42
            rkArt(bp, burl)
            m.bgGroup.appendChild(bp)
            m.bgGroup.appendChild(uiRect(0, 0, 1920, 1080, thAlpha(m.theme.ink, "9E")))
            grad = uiGradient("grad_h", 0, 0, 1920, 1080, thAlpha(m.theme.ink, "E3"))
            grad.scale = [-1, 1]
            grad.translation = [1920, 0]
            m.bgGroup.appendChild(grad)
        end if
    end if
    ' PartyTitleColumn, fixed at the left: poster (0.7 of
    ' the column, 2:3, r 12 dp), eyebrow, title, subtitle
    ' (when not contained in the title)
    artUrl = ""
    if sel.hasArtwork then artUrl = hmResolveArtwork(m.baseUrl, sel.artwork)
    art = uiArt(artUrl, 112, 72, 326, 489, 24, m.theme.card)
    m.titleGroup.appendChild(art.group)
    m.titleGroup.appendChild(ptLabel(ptTracked("WATCH PARTY"), 112, 601, 466, 29, 12, "extrabold", m.theme.accent_light))
    titleW = uiTextWidth(sel.title, 22, "extrabold")
    titleLines = (titleW + 465) \ 466
    if titleLines < 1 then titleLines = 1
    if titleLines > 2 then titleLines = 2
    m.titleGroup.appendChild(uiParagraph(sel.title, 112, 646, 466, 22, 26, 2, "extrabold", "0xFFFFFFFF"))
    if sel.hasSubtitle and hmTrim(sel.subtitle) <> "" and instr(1, sel.title, sel.subtitle) = 0
        subY = 646 + (titleLines * 53) + 16
        m.titleGroup.appendChild(uiParagraph(sel.subtitle, 112, subY, 466, 14, 17, 2, "regular", m.theme.text_soft))
    end if
    ' the choices column
    y = 72
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    g.appendChild(ptLabel("Start a watch party", 642, 0, 1198, 58, 24, "extrabold", "0xFFFFFFFF"))
    m.rows.Push({ id: "chead", kind: "none", height: 58, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 58 + 24
    row = buildSettingRow(y, "watching", "Watching", [{ label: "Change title", sel: false, def: { id: "change" } }], false)
    m.rows.Push(row)
    y = y + row.height + 24
    nameLabel = m.name
    if hmTrim(nameLabel) = "" then nameLabel = sel.title
    row = buildSettingRow(y, "name", "Name", [{ label: nameLabel, sel: false, fixedW: 640, def: { id: "name" } }], false)
    m.rows.Push(row)
    y = y + row.height + 24
    if sel.hasStartAt
        defs = [
            { label: wpFromHereLabel(sel.startAtSec), sel: m.fromHere, def: { id: "fromhere" } },
            { label: "The beginning", sel: not m.fromHere, def: { id: "beginning" } }
        ]
        row = buildSettingRow(y, "startfrom", "Start from", defs, true)
        m.rows.Push(row)
        y = y + row.height + 24
    end if
    schedDefs = []
    schedOpts = [{ has: false, mins: 0 }, { has: true, mins: 30 }, { has: true, mins: 60 }, { has: true, mins: 120 }]
    for i = 0 to schedOpts.Count() - 1
        o = schedOpts[i]
        schedDefs.Push({ label: wpWhenLabel(o.has, o.mins), sel: (i = m.schedIdx), def: { id: "when", idx: i } })
    end for
    row = buildSettingRow(y, "when", "When", schedDefs, true)
    m.rows.Push(row)
    y = y + row.height + 24
    modeDefs = [
        { label: wpControlLabel("host"), sel: (m.mode = "host"), def: { id: "mode", mode: "host" } },
        { label: wpControlLabel("everyone"), sel: (m.mode = "everyone"), def: { id: "mode", mode: "everyone" } }
    ]
    row = buildSettingRow(y, "playback", "Playback", modeDefs, true)
    m.rows.Push(row)
    y = y + row.height + 24
    musicDefs = [
        { label: "On", sel: m.lobbyMusic, def: { id: "music", on: true } },
        { label: "Off", sel: not m.lobbyMusic, def: { id: "music", on: false } }
    ]
    row = buildSettingRow(y, "music", "Lobby music", musicDefs, true)
    m.rows.Push(row)
    y = y + row.height + 24
    hasSchedule = m.schedIdx > 0
    ng = CreateObject("roSGNode", "Group")
    ng.translation = [0, y]
    m.rowsGroup.appendChild(ng)
    ng.appendChild(ptLabel(wpCreateNote(hasSchedule), 642, 0, 1198, 32, 13, "regular", m.theme.text_soft))
    m.rows.Push({ id: "note", kind: "none", height: 32, group: ng, inner: ng, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 32 + 24
    if m.error <> ""
        eg = CreateObject("roSGNode", "Group")
        eg.translation = [0, y]
        m.rowsGroup.appendChild(eg)
        eg.appendChild(ptLabel(m.error, 642, 0, 1198, 32, 13, "semibold", "0xFCA5A5FF"))
        m.rows.Push({ id: "cerror", kind: "none", height: 32, group: eg, inner: eg, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 32 + 24
    end if
    nodes = []
    cg = CreateObject("roSGNode", "Group")
    cg.translation = [0, y]
    m.rowsGroup.appendChild(cg)
    inner = CreateObject("roSGNode", "Group")
    cg.appendChild(inner)
    create = ptButton(642, 0, wpCreateLabel(hasSchedule, m.creating), { primary: true })
    inner.appendChild(create.group)
    create.def = { id: "create" }
    nodes.Push(create)
    cancel = ptButton(642 + create.w + 24, 0, "Cancel", {})
    inner.appendChild(cancel.group)
    cancel.def = { id: "cancel" }
    nodes.Push(cancel)
    m.rows.Push({ id: "cactions", kind: "pills", height: 76, group: cg, inner: inner, nodes: nodes, items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 76
    m.rowsTotalH = y + 56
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
                ptPaintPill(nd, focused and ni = row.focusIdx)
                if ni = row.focusIdx
                    if nd.x + nd.w + tx > 1872 then tx = 1872 - (nd.x + nd.w)
                    if nd.x + tx < m.focusLeft then tx = m.focusLeft - nd.x
                    if tx > 0 then tx = 0
                end if
            end for
            if row.inner <> invalid then row.inner.translation = [tx, 0]
        else if row.kind = "cards"
            tx = 0
            for ni = 0 to row.nodes.Count() - 1
                nd = row.nodes[ni]
                isFoc = (focused and ni = row.focusIdx)
                if nd.DoesExist("ring") and nd.ring <> invalid then nd.ring.visible = isFoc
                ' tvArtFocus: the white ring and the 1.028 lift
                if isFoc
                    nd.group.scale = [1.028, 1.028]
                else
                    nd.group.scale = [1.0, 1.0]
                end if
                if ni = row.focusIdx
                    if nd.x + tx < 112 then tx = 112 - nd.x
                    if nd.x + row.cellW + tx > 1872 then tx = 1872 - (nd.x + row.cellW)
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
' The MiniKeyboard takes focus. The Done/Cancel buttons
' under it are reached by the DetailScreen keyboard
' pattern (see onKeyEvent): a Down the keyboard cannot
' use (its bottom row) bubbles up and moves focus to
' Done, Left/Right walk the two buttons, Up hands
' focus back to the keyboard.

function ptTextBox() as dynamic
    if m.kb = invalid then return invalid
    tbox = m.kb.textEditBox
    if tbox = invalid then tbox = m.kb.findNode("textEditBox")
    return tbox
end function

' True while either keyboard button holds focus.
function ptKbButtonFocused() as boolean
    if m.kbDoneBtn <> invalid and m.kbDoneBtn.hasFocus() then return true
    if m.kbCancelBtn <> invalid and m.kbCancelBtn.hasFocus() then return true
    return false
end function

' The keyboard buttons' focus dress (DetailScreen's
' dtStyleKbDone, widened to the two buttons): the
' focused button grows slightly and takes its
' focused fill — Done takes AccentLight, Cancel a
' plain white fill with ink words; at rest both sit
' plain (the keyboard shows its own cursor then).
' which is "done", "cancel", or "" when the keyboard
' itself holds focus.
sub ptStyleKbButtons(which as string)
    if m.kbDoneBtn <> invalid
        if which = "done"
            m.kbDoneBtn.scaleRotateCenter = [110, 28]
            m.kbDoneBtn.scale = [1.08, 1.08]
            if m.kbDoneBg <> invalid then m.kbDoneBg.color = m.theme.accent_light
        else
            m.kbDoneBtn.scale = [1.0, 1.0]
            if m.kbDoneBg <> invalid then m.kbDoneBg.color = "0xFFFFFFFF"
        end if
    end if
    if m.kbCancelBtn <> invalid
        if which = "cancel"
            m.kbCancelBtn.scaleRotateCenter = [110, 28]
            m.kbCancelBtn.scale = [1.08, 1.08]
            if m.kbCancelBg <> invalid then m.kbCancelBg.color = "0xFFFFFFFF"
            if m.kbCancelLabel <> invalid then m.kbCancelLabel.color = "0x04140AFF"
        else
            m.kbCancelBtn.scale = [1.0, 1.0]
            if m.kbCancelBg <> invalid then m.kbCancelBg.color = "0xFFFFFF1F"
            if m.kbCancelLabel <> invalid then m.kbCancelLabel.color = "0xFFFFFFFF"
        end if
    end if
end sub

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
    ptStyleKbButtons("")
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
    rkPageKey(key, press)
    if not press then return true
    if m.kbOpen
        if key = "back"
            closeKeyboard(false)
            return true
        end if
        if key = "down" and not ptKbButtonFocused()
            ' the keyboard node keeps the direction keys
            ' it can use; a Down it cannot (its bottom
            ' row) bubbles up here — move focus to the
            ' Done button explicitly (the DetailScreen
            ' keyboard pattern)
            if m.kbDoneBtn <> invalid
                m.kbDoneBtn.setFocus(true)
                ptStyleKbButtons("done")
            end if
            return true
        end if
        if key = "up" and ptKbButtonFocused()
            if m.kb <> invalid then m.kb.setFocus(true)
            ptStyleKbButtons("")
            return true
        end if
        if key = "right" and m.kbDoneBtn <> invalid and m.kbDoneBtn.hasFocus()
            if m.kbCancelBtn <> invalid
                m.kbCancelBtn.setFocus(true)
                ptStyleKbButtons("cancel")
            end if
            return true
        end if
        if key = "left" and m.kbCancelBtn <> invalid and m.kbCancelBtn.hasFocus()
            if m.kbDoneBtn <> invalid
                m.kbDoneBtn.setFocus(true)
                ptStyleKbButtons("done")
            end if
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
