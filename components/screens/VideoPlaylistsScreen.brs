' VideoPlaylistsScreen — the video playlists base: the
' list and the detail as two states of one screen.
' TRANSLATION (method rule, Dec 10, 2026): a translation
' of VideoPlaylistsScreen.kt (VideoPlaylistsScreen,
' entryToPlayable) at Android main ee39d5e6 (0.8.5); the
' parse / words / playable rules live as the vl* functions
' in source/player/videologic.brs. Study:
' docs/pages/video-playlists.md.
'
' Endpoints: GET /api/player/video-playlists,
' GET /api/player/video-playlists/{id},
' POST /api/player/video-playlists,
' DELETE /api/player/video-playlists/{id},
' DELETE /api/player/video-playlists/{pid}/items/{entryId}.
'
' The AddToVideoPlaylistSheet half of the Android file is
' not ported: it hangs off detail-page More menus, which
' the port's detail pages do not have (see the study).
'
' DIVERGENCE (text entry): Android's create row is an
' inline text field; the port opens the MiniKeyboard
' overlay for the name — the port's established
' text-entry pattern (Search, the credential sheet).

sub init()
    m.canvasRect = m.top.findNode("canvasRect")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.loadingLabel = m.top.findNode("loadingLabel")
    m.kbGroup = m.top.findNode("kbGroup")
    m.kb = m.top.findNode("kb")
    m.kbDoneBtn = m.top.findNode("kbDoneBtn")
    m.kbDoneBg = m.top.findNode("kbDoneBg")
    m.kbDoneLabel = m.top.findNode("kbDoneLabel")
    m.kbCancelBtn = m.top.findNode("kbCancelBtn")
    m.kbCancelBg = m.top.findNode("kbCancelBg")
    m.kbCancelLabel = m.top.findNode("kbCancelLabel")
    m.kbTitle = m.top.findNode("kbTitle")
    m.theme = thDefaultTheme()
    if m.loadingLabel <> invalid
        m.loadingLabel.font = uiFont(14, "regular")
        m.loadingLabel.color = m.theme.text_soft
    end if
    if m.kbTitle <> invalid then m.kbTitle.font = uiFont(20, "bold")
    if m.kbDoneLabel <> invalid then m.kbDoneLabel.font = uiFont(15, "bold")
    if m.kbCancelLabel <> invalid then m.kbCancelLabel.font = uiFont(15, "bold")
    resetPlaylistsState()
end sub

sub onThemeData()
    td = m.top.themeData
    if td <> invalid and rkType(td) = "roAssociativeArray" and td.Count() > 0
        m.theme = td
        if m.canvasRect <> invalid then m.canvasRect.color = m.theme.bg
    end if
end sub

sub resetPlaylistsState()
    m.loaded = false
    m.revoked = false
    m.baseUrl = ""
    m.lastHttpCode = 0
    m.lastResponseBody = ""
    m.view = "list"
    m.playlists = []
    m.detail = invalid
    m.detailId = ""
    m.creating = false
    m.createName = ""
    m.createError = ""
    m.kbOpen = false
    m.kbSnapshot = ""
    m.kbTextObserved = false
    m.rows = []
    m.focusRowIdx = 0
    m.rowsScrollY = 0
    m.rowsBaseY = 32
    m.rowsTotalH = 0
    m.attempt = 0
end sub

' ------------------------------------------------------------ load

sub startVideoPlaylists()
    m.attempt = m.attempt + 1
    keepAttempt = m.attempt
    view = m.view
    detailId = m.detailId
    resetPlaylistsState()
    m.attempt = keepAttempt
    m.view = view
    m.detailId = detailId
    record = vaultLoad()
    if record = invalid
        m.top.deviceRevoked = true
        return
    end if
    m.baseUrl = vaultPlaceBase(record)
    while right(m.baseUrl, 1) = "/"
        m.baseUrl = left(m.baseUrl, len(m.baseUrl) - 1)
    end while
    m.loadingGroup.visible = true
    fireApi("list", "get", "/api/player/video-playlists", "")
    if m.view = "detail" and m.detailId <> ""
        fireApi("detail", "get", "/api/player/video-playlists/" + m.detailId, "")
    end if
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
    if outcome = "unauthorized"
        if not m.revoked
            m.revoked = true
            m.top.deviceRevoked = true
        end if
        return
    end if
    if tag = "list"
        if outcome = "success"
            parsed = vlParsePlaylists(data)
            if parsed <> invalid then m.playlists = parsed
        end if
        if not m.loaded
            m.loaded = true
            m.loadingGroup.visible = false
        end if
        buildRows()
        return
    end if
    if tag = "detail"
        if outcome = "success"
            parsed = vlParsePlaylistDetail(data)
            if parsed <> invalid then m.detail = parsed
        end if
        buildRows()
        return
    end if
    if tag = "create"
        if outcome = "success"
            created = vlParsePlaylistDetail(data)
            m.creating = false
            m.createName = ""
            m.createError = ""
            fireApi("list", "get", "/api/player/video-playlists", "")
            if created <> invalid
                m.detail = created
                m.detailId = created.idStr
                m.view = "detail"
            end if
        else if outcome = "unreachable"
            m.createError = "Couldn't reach SoulSync."
        else
            m.createError = seHttpErrorText(m.lastHttpCode, m.lastResponseBody)
        end if
        buildRows()
        return
    end if
    if tag = "deletepl"
        ' back to the list + reload, whatever the answer
        m.view = "list"
        m.detail = invalid
        m.detailId = ""
        fireApi("list", "get", "/api/player/video-playlists", "")
        buildRows()
        return
    end if
    if tag = "removeitem"
        if m.detailId <> "" then fireApi("detail", "get", "/api/player/video-playlists/" + m.detailId, "")
        fireApi("list", "get", "/api/player/video-playlists", "")
        return
    end if
end sub

' ------------------------------------------------------------ rows

sub buildRows()
    keepId = ""
    keepIdx = 0
    keepRowIdx = 0
    if m.rows.Count() > 0 and m.focusRowIdx < m.rows.Count()
        keepId = m.rows[m.focusRowIdx].id
        keepIdx = m.rows[m.focusRowIdx].focusIdx
        keepRowIdx = m.focusRowIdx
    end if
    while m.rowsGroup.getChildCount() > 0
        m.rowsGroup.removeChildIndex(0)
    end while
    m.rows = []
    if m.view = "detail" then buildDetailRows() else buildListRows()
    m.focusRowIdx = 0
    restored = false
    for ri = 0 to m.rows.Count() - 1
        if m.rows[ri].id = keepId and m.rows[ri].nodes.Count() > 0
            m.focusRowIdx = ri
            if keepIdx < m.rows[ri].nodes.Count() then m.rows[ri].focusIdx = keepIdx
            restored = true
        end if
    end for
    if not restored and left(keepId, 5) = "item-"
        ' a mutation refresh (an item was removed): the
        ' row that held focus is gone, so land where it
        ' was — the row now at that position, clamped
        ' to the last focusable row at or before it
        cand = keepRowIdx
        if cand > m.rows.Count() - 1 then cand = m.rows.Count() - 1
        while cand > 0 and m.rows[cand].nodes.Count() = 0
            cand = cand - 1
        end while
        if cand >= 0 and m.rows[cand].nodes.Count() > 0
            m.focusRowIdx = cand
            if keepIdx < m.rows[cand].nodes.Count() then m.rows[cand].focusIdx = keepIdx
            restored = true
        end if
    end if
    if not restored then m.focusRowIdx = firstFocusableRow()
    applyRowFocus()
end sub

function firstFocusableRow() as integer
    for ri = 0 to m.rows.Count() - 1
        if m.rows[ri].nodes.Count() > 0 then return ri
    end for
    return 0
end function

function vwLabel(text as string, x as integer, y as integer, w as integer, h as integer, sp as float, weight as string, color as string) as object
    return uiLabel(text, x, y, w, h, sp, weight, color, "left")
end function

' Greedy word-wrap line count at a uiTextWidth measure
' (DetailScreen's dtWrapCount).
function vwWrapCount(text as string, sp as float, weight as string, w as integer) as integer
    if text = "" then return 0
    words = text.Split(" ")
    lines = 1
    cur = 0
    spaceW = uiTextWidth(" ", sp, weight)
    for each word in words
        ww = uiTextWidth(word, sp, weight)
        if cur = 0
            cur = ww
        else if cur + spaceW + ww <= w
            cur = cur + spaceW + ww
        else
            lines = lines + 1
            cur = ww
        end if
    end for
    return lines
end function

' A Material button as TvAwareButton draws it on TV
' (VideoPlaylistsScreen.kt's buttons): 40 dp tall,
' r 12 dp, label 14 sp Medium, a 18 dp icon with an
' 8 dp gap when there is one. Styles: accent (Accent
' fill, OnAccent words), ghost (white-10% fill, white
' words), outline (no fill, a white-25% ring, white
' words), danger (white-6% fill, rose words). Focus
' is the TV solid look: white fill, ink words —
' vwPaintPill paints all of it.
function vwButton(x as integer, y as integer, text as string, iconName as string, style as string) as object
    tw = uiTextWidth(text, 14, "medium")
    iconW = 0
    if iconName <> "" then iconW = 52
    w = 48 + iconW + tw + 48
    if iconName <> "" then w = 32 + iconW + tw + 48
    bgRest = "0xFFFFFF1A"
    fgRest = "0xFFFFFFFF"
    ringRest = ""
    if style = "accent"
        bgRest = m.theme.accent
        fgRest = m.theme.on_accent
    else if style = "outline"
        bgRest = "0x00000000"
        ringRest = "0xFFFFFF40"
    else if style = "danger"
        bgRest = "0xFFFFFF0F"
        fgRest = "0xFDA4AFFF"
    end if
    g = uiGroup(x, y)
    bg = uiRound(0, 0, w, 80, 24, bgRest)
    g.appendChild(bg)
    ring = uiRing(0, 0, w, 80, 24, 2, "0xFFFFFF40")
    ring.visible = ringRest <> ""
    g.appendChild(ring)
    tx = 48
    icon = invalid
    if iconName <> ""
        icon = uiIcon(iconName, 32, 22, 36, fgRest)
        g.appendChild(icon)
        tx = 32 + 52
    end if
    lab = uiLabel(text, tx, 0, w - tx - 24, 80, 14, "medium", fgRest, "left")
    g.appendChild(lab)
    return { group: g, bg: bg, ring: ring, icon: icon, label: lab, x: x, w: w, bgRest: bgRest, fgRest: fgRest, ringRest: ringRest }
end function

' A Material IconButton (the detail header's back and
' delete): a 48 dp circle, the 24 dp glyph centred;
' back rides a white-8% disc, delete is bare rose.
' Focus is the TV solid look (white fill, ink glyph).
function vwIconButton(x as integer, y as integer, iconName as string, tint as string, disc as boolean) as object
    g = uiGroup(x, y)
    bgRest = "0x00000000"
    if disc then bgRest = "0xFFFFFF14"
    bg = uiRound(0, 0, 96, 96, 48, bgRest)
    g.appendChild(bg)
    icon = uiIcon(iconName, 24, 24, 48, tint)
    g.appendChild(icon)
    return { group: g, bg: bg, icon: icon, x: x, w: 96, bgRest: bgRest, fgRest: tint, iconBtn: true }
end function

' The create row's name field: the port's stand-in
' for Android's OutlinedTextField (see the header
' divergence) — a 48 dp field, Line ring, the name
' or the hint in TextSecondary, 15 sp.
function vwField(x as integer, y as integer, text as string, hint as boolean) as object
    g = uiGroup(x, y)
    bg = uiRound(0, 0, 700, 96, 16, "0xFFFFFF08")
    g.appendChild(bg)
    ring = uiRing(0, 0, 700, 96, 16, 2, m.theme.line)
    g.appendChild(ring)
    fg = "0xFFFFFFFF"
    if hint then fg = m.theme.text_secondary
    lab = uiLabel(text, 24, 0, 652, 96, 15, "regular", fg, "left")
    g.appendChild(lab)
    return { group: g, bg: bg, ring: ring, label: lab, x: x, w: 700, bgRest: "0xFFFFFF08", fgRest: fg, ringRest: m.theme.line }
end function

sub buildListRows()
    y = 0
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    g.appendChild(vwLabel("Video playlists", 156, 0, 1250, 58, 24, "bold", "0xFFFFFFFF"))
    g.appendChild(vwLabel("Mix movies, episodes, YouTube, and home videos", 156, 62, 1250, 32, 13, "regular", m.theme.text_secondary))
    m.rows.Push({ id: "header", kind: "none", height: 94, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 94 + 28
    ' the New playlist button, and the create row it opens
    nodes = []
    cg = CreateObject("roSGNode", "Group")
    cg.translation = [0, y]
    m.rowsGroup.appendChild(cg)
    inner = CreateObject("roSGNode", "Group")
    cg.appendChild(inner)
    rowH = 80
    if m.creating then rowH = 96
    btnY = int((rowH - 80) / 2)
    pill = vwButton(156, btnY, "New playlist", "add", "accent")
    inner.appendChild(pill.group)
    pill.def = { id: "newpl" }
    nodes.Push(pill)
    bx = 156 + pill.w + 20
    if m.creating
        nameText = m.createName
        isHint = false
        if nameText = ""
            nameText = "Playlist name"
            isHint = true
        end if
        npill = vwField(bx, 0, nameText, isHint)
        inner.appendChild(npill.group)
        npill.def = { id: "name" }
        nodes.Push(npill)
        bx = bx + npill.w + 20
        cpill = vwButton(bx, btnY, "Create", "", "accent")
        inner.appendChild(cpill.group)
        cpill.def = { id: "create" }
        cpill.dim = (hmTrim(m.createName) = "")
        nodes.Push(cpill)
    end if
    m.rows.Push({ id: "actions", kind: "pills", height: rowH, group: cg, inner: inner, nodes: nodes, items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + rowH + 28
    if m.createError <> ""
        eg = CreateObject("roSGNode", "Group")
        eg.translation = [0, y]
        m.rowsGroup.appendChild(eg)
        eg.appendChild(vwLabel(m.createError, 156, 0, 1500, 32, 13, "regular", "0xFDA4AFFF"))
        m.rows.Push({ id: "error", kind: "none", height: 32, group: eg, inner: eg, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 32 + 28
    end if
    if m.loaded and m.playlists.Count() = 0
        eg = CreateObject("roSGNode", "Group")
        eg.translation = [0, y]
        m.rowsGroup.appendChild(eg)
        emptyText = "No video playlists yet. Create one above or add any movie, episode, YouTube video, or home video from its More menu."
        lines = vwWrapCount(emptyText, 14, "regular", 1684)
        if lines < 1 then lines = 1
        eg.appendChild(uiParagraph(emptyText, 156, 24, 1684, 14, 20, lines, "regular", m.theme.text_secondary))
        m.rows.Push({ id: "empty", kind: "none", height: 24 + lines * 40, group: eg, inner: eg, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 24 + lines * 40
    end if
    pi = 0
    for each s in m.playlists
        row = buildPlaylistRow(y, s, pi)
        pi = pi + 1
        m.rows.Push(row)
        y = y + row.height + 28
    end for
    m.rowsTotalH = y + 32
end sub

' One playlist row (VideoPlaylistsScreen.kt): a
' Surface at r 14 dp, white-5% fill, 1 dp white-9%
' border, 12 dp padding — an 80x48 dp thumb at
' r 8 dp on the 0x1A1E2E placeholder, the name
' 16 sp SemiBold, the count 12.5 sp TextSecondary
' under it, the text 14 dp from the thumb. Focus is
' tvArtFocus: a 3 dp white ring and the 1.028 lift.
function buildPlaylistRow(topY as integer, s as object, idx as integer) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, topY]
    m.rowsGroup.appendChild(g)
    surf = uiGroup(156, 0)
    g.appendChild(surf)
    surf.appendChild(uiRound(0, 0, 1684, 144, 28, "0xFFFFFF0D"))
    ringRest = uiRing(0, 0, 1684, 144, 28, 2, "0xFFFFFF17")
    surf.appendChild(ringRest)
    url = ""
    if s.hasCover then url = hmResolveArtwork(m.baseUrl, s.coverArtwork)
    art = uiArt(url, 24, 24, 160, 96, 16, "0x1A1E2EFF")
    surf.appendChild(art.group)
    surf.appendChild(vwLabel(s.name, 212, 30, 1448, 39, 16, "semibold", "0xFFFFFFFF"))
    surf.appendChild(vwLabel(vlSummaryLine(s), 212, 74, 1448, 31, 12.5, "regular", m.theme.text_secondary))
    ringFocus = uiRing(0, 0, 1684, 144, 28, 6, "0xFFFFFFFF")
    ringFocus.visible = false
    surf.appendChild(ringFocus)
    nd = { group: surf, ring: ringFocus, ringRest: ringRest, x: 156, item: s, fxScale: 1.028, fxC: [842, 72] }
    return { id: vlPlaylistRowId(idx), kind: "cards", height: 144, group: g, inner: g, nodes: [nd], items: [s], focusIdx: 0, top: topY, cellW: 1684 }
end function

sub buildDetailRows()
    y = 0
    d = m.detail
    name = ""
    countText = ""
    if d <> invalid
        name = d.name
        countText = vlCountLabel(d.items.Count())
    end if
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    g.appendChild(vwLabel(name, 156, 0, 1400, 53, 22, "bold", "0xFFFFFFFF"))
    g.appendChild(vwLabel(countText, 156, 57, 1250, 32, 13, "regular", m.theme.text_secondary))
    m.rows.Push({ id: "dheader", kind: "none", height: 89, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 89 + 28
    nodes = []
    cg = CreateObject("roSGNode", "Group")
    cg.translation = [0, y]
    m.rowsGroup.appendChild(cg)
    inner = CreateObject("roSGNode", "Group")
    cg.appendChild(inner)
    bx = 156
    back = vwIconButton(bx, 0, "arrow_back", "0xFFFFFFFF", true)
    inner.appendChild(back.group)
    back.def = { id: "back" }
    nodes.Push(back)
    bx = bx + 96 + 20
    if d <> invalid and d.items.Count() > 0
        pa = vwButton(bx, 8, "Play all", "play_arrow", "accent")
        inner.appendChild(pa.group)
        pa.def = { id: "playall" }
        nodes.Push(pa)
        bx = bx + pa.w + 20
        sh = vwButton(bx, 8, "Shuffle", "shuffle", "outline")
        inner.appendChild(sh.group)
        sh.def = { id: "shuffle" }
        nodes.Push(sh)
        bx = bx + sh.w + 20
    end if
    del = vwIconButton(bx, 0, "delete_outline", "0xFDA4AFFF", false)
    inner.appendChild(del.group)
    del.def = { id: "deletepl" }
    nodes.Push(del)
    m.rows.Push({ id: "dactions", kind: "pills", height: 96, group: cg, inner: inner, nodes: nodes, items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 96 + 28
    if d = invalid or d.items.Count() = 0
        eg = CreateObject("roSGNode", "Group")
        eg.translation = [0, y]
        m.rowsGroup.appendChild(eg)
        emptyText = "No videos in this playlist yet. Use the More menu on any movie, episode, YouTube video, or home video to add it."
        lines = vwWrapCount(emptyText, 14, "regular", 1684)
        if lines < 1 then lines = 1
        eg.appendChild(uiParagraph(emptyText, 156, 24, 1684, 14, 20, lines, "regular", m.theme.text_secondary))
        m.rows.Push({ id: "dempty", kind: "none", height: 24 + lines * 40, group: eg, inner: eg, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 24 + lines * 40
    else
        for i = 0 to d.items.Count() - 1
            row = buildItemRow(y, d.items[i], i)
            m.rows.Push(row)
            y = y + row.height + 16
        end for
    end if
    m.rowsTotalH = y + 168
end sub

' One detail entry row (VideoPlaylistsScreen.kt): a
' Surface at r 12 dp, white-5% fill, 1 dp white-8%
' border, 10 dp padding — a 72x44 dp thumb at r 8 dp
' on the 0x1A1E2E placeholder, the title 14.5 sp
' SemiBold, the "<Type> · <subtitle>" line 12 sp
' TextSecondary under it, and the remove IconButton
' (DeleteOutline, TextSecondary) at the row's end
' when the entry has an id. Row focus is tvArtFocus;
' the remove button takes the TV solid look.
function buildItemRow(topY as integer, e as object, idx as integer) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, topY]
    m.rowsGroup.appendChild(g)
    surf = uiGroup(156, 0)
    g.appendChild(surf)
    surf.appendChild(uiRound(0, 0, 1684, 128, 24, "0xFFFFFF0D"))
    ringRest = uiRing(0, 0, 1684, 128, 24, 2, "0xFFFFFF14")
    surf.appendChild(ringRest)
    url = ""
    if e.hasArtwork then url = hmResolveArtwork(m.baseUrl, e.artwork)
    art = uiArt(url, 20, 20, 144, 88, 16, "0x1A1E2EFF")
    surf.appendChild(art.group)
    surf.appendChild(vwLabel(vlEntryTitle(e), 192, 28, 1340, 35, 14.5, "semibold", "0xFFFFFFFF"))
    surf.appendChild(vwLabel(vlEntrySubtitle(e), 192, 67, 1340, 29, 12, "regular", m.theme.text_secondary))
    ringFocus = uiRing(0, 0, 1684, 128, 24, 6, "0xFFFFFFFF")
    ringFocus.visible = false
    surf.appendChild(ringFocus)
    nodes = [{ group: surf, ring: ringFocus, ringRest: ringRest, x: 156, item: e, idx: idx, role: "play", fxScale: 1.028, fxC: [842, 64] }]
    if e.hasId
        rpill = vwIconButton(1724, 16, "delete_outline", m.theme.text_secondary, false)
        g.appendChild(rpill.group)
        rpill.def = { id: "remove", idx: idx }
        nodes.Push(rpill)
    end if
    return { id: vlItemRowId(idx), kind: "items", height: 128, group: g, inner: g, nodes: nodes, items: [e], focusIdx: 0, top: topY, cellW: 1684 }
end function

' ------------------------------------------------------------ focus

' A button stop's states (vwButton / vwField /
' vwIconButton): focused = white fill, ink words and
' glyph, no ring; dim (the disabled Create) = a
' white-8% fill and white-45% words; rest = the
' style's own fill and words, its ring when it has
' one.
sub vwPaintPill(nd as object, isFocus as boolean)
    if isFocus
        uiTint(nd.bg, "0xFFFFFFFF")
        if nd.DoesExist("ring") and nd.ring <> invalid then nd.ring.visible = false
        if nd.DoesExist("label") and nd.label <> invalid then nd.label.color = m.theme.ink
        if nd.DoesExist("icon") and nd.icon <> invalid then uiTint(nd.icon, m.theme.ink)
    else if nd.DoesExist("dim") and nd.dim
        uiTint(nd.bg, "0xFFFFFF14")
        if nd.DoesExist("ring") and nd.ring <> invalid then nd.ring.visible = false
        if nd.DoesExist("label") and nd.label <> invalid then nd.label.color = "0xFFFFFF73"
        if nd.DoesExist("icon") and nd.icon <> invalid then uiTint(nd.icon, "0xFFFFFF73")
    else
        uiTint(nd.bg, nd.bgRest)
        if nd.DoesExist("ring") and nd.ring <> invalid then nd.ring.visible = (nd.ringRest <> "")
        if nd.DoesExist("label") and nd.label <> invalid then nd.label.color = nd.fgRest
        if nd.DoesExist("icon") and nd.icon <> invalid then uiTint(nd.icon, nd.fgRest)
    end if
end sub

sub applyRowFocus()
    if m.rows.Count() = 0 then return
    for ri = 0 to m.rows.Count() - 1
        row = m.rows[ri]
        focused = (ri = m.focusRowIdx)
        if row.kind = "pills"
            tx = 0
            for ni = 0 to row.nodes.Count() - 1
                nd = row.nodes[ni]
                vwPaintPill(nd, focused and ni = row.focusIdx)
                if ni = row.focusIdx
                    if nd.x + nd.w + tx > 1840 then tx = 1840 - (nd.x + nd.w)
                    if nd.x + tx < 150 then tx = 150 - nd.x
                    if tx > 0 then tx = 0
                end if
            end for
            if row.inner <> invalid then row.inner.translation = [tx, 0]
        else if row.kind = "cards" or row.kind = "items"
            for ni = 0 to row.nodes.Count() - 1
                nd = row.nodes[ni]
                isFocus = focused and ni = row.focusIdx
                if nd.DoesExist("iconBtn") and nd.iconBtn
                    vwPaintPill(nd, isFocus)
                else
                    if nd.DoesExist("ring") and nd.ring <> invalid then nd.ring.visible = isFocus
                    if nd.DoesExist("ringRest") and nd.ringRest <> invalid then nd.ringRest.visible = not isFocus
                    if nd.DoesExist("fxScale")
                        if isFocus
                            nd.group.scale = nd.fxScale
                        else
                            nd.group.scale = 1.0
                        end if
                        nd.group.scaleRotateCenter = nd.fxC
                    end if
                end if
            end for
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

sub openDetail(idStr as string)
    m.view = "detail"
    m.detailId = idStr
    m.detail = invalid
    fireApi("detail", "get", "/api/player/video-playlists/" + idStr, "")
    buildRows()
end sub

sub pressFocused(row as object)
    if row.nodes.Count() = 0 then return
    nd = row.nodes[row.focusIdx]
    if row.id = "actions"
        if nd.def.id = "newpl"
            m.creating = not m.creating
            m.createError = ""
            buildRows()
        else if nd.def.id = "name"
            openKeyboard()
        else if nd.def.id = "create"
            if hmTrim(m.createName) <> ""
                m.createError = ""
                fireApi("create", "post", "/api/player/video-playlists", vlCreateBody(hmTrim(m.createName)))
            end if
        end if
        return
    end if
    if left(row.id, 9) = "playlist-"
        openDetail(nd.item.idStr)
        return
    end if
    if row.id = "dactions"
        if nd.def.id = "back"
            m.view = "list"
            m.detail = invalid
            m.detailId = ""
            buildRows()
        else if nd.def.id = "playall"
            req = vlPlayRequest(m.detail.items, 0, m.baseUrl)
            if req <> invalid then m.top.playRequest = req
        else if nd.def.id = "shuffle"
            req = vlPlayRequest(vlShuffled(m.detail.items), 0, m.baseUrl)
            if req <> invalid then m.top.playRequest = req
        else if nd.def.id = "deletepl"
            fireApi("deletepl", "delete", "/api/player/video-playlists/" + m.detailId, "")
        end if
        return
    end if
    if left(row.id, 5) = "item-"
        if nd.DoesExist("role") and nd.role = "play"
            req = vlPlayRequest(m.detail.items, nd.idx, m.baseUrl)
            if req <> invalid then m.top.playRequest = req
        else if nd.DoesExist("def") and nd.def.id = "remove"
            e = m.detail.items[nd.def.idx]
            if e.hasId
                fireApi("removeitem", "delete", "/api/player/video-playlists/" + m.detailId + "/items/" + iplIntStr(e.id), "")
            end if
        end if
        return
    end if
end sub

' ------------------------------------------------------------ keyboard

function vwTextBox() as dynamic
    if m.kb = invalid then return invalid
    tbox = m.kb.textEditBox
    if tbox = invalid then tbox = m.kb.findNode("textEditBox")
    return tbox
end function

sub openKeyboard()
    m.kbOpen = true
    ' the prompt's Cancel rule: the name only changes on
    ' Done — snapshot it so Cancel / Back restore it
    m.kbSnapshot = m.createName
    m.kbGroup.visible = true
    tbox = vwTextBox()
    if tbox <> invalid
        tbox.text = m.createName
        tbox.hintText = "Playlist name"
        if not m.kbTextObserved
            m.kbTextObserved = true
            tbox.observeField("text", "onKbText")
        end if
    end if
    if m.kb <> invalid then m.kb.setFocus(true)
end sub

sub closeKeyboard()
    m.kbOpen = false
    m.kbGroup.visible = false
    m.top.setFocus(true)
end sub

sub onKbText(event as object)
    tbox = vwTextBox()
    if tbox = invalid then return
    m.createName = tbox.text
end sub

' ------------------------------------------------------------ keys

function onKeyEvent(key as string, press as boolean) as boolean
    rkPageKey(key, press)
    if not press then return true
    if m.kbOpen
        ' SearchScreen's keyboard contract: Back closes,
        ' OK on a button acts, everything else belongs to
        ' the keyboard node (native focus walks between
        ' the keyboard and the Done / Cancel buttons)
        if key = "back"
            m.createName = m.kbSnapshot
            closeKeyboard()
            buildRows()
            return true
        end if
        if key = "OK"
            if m.kbDoneBtn.hasFocus()
                closeKeyboard()
                buildRows()
                return true
            end if
            if m.kbCancelBtn.hasFocus()
                m.createName = m.kbSnapshot
                closeKeyboard()
                buildRows()
                return true
            end if
        end if
        return true
    end if
    if not m.loaded
        if key = "back" then return false
        return true
    end if
    if key = "back"
        if m.view = "detail"
            m.view = "list"
            m.detail = invalid
            m.detailId = ""
            buildRows()
            return true
        end if
        return false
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
