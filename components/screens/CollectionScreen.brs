' CollectionScreen — a studio collection's page.
' TRANSLATION (method rule, Dec 10, 2026): a translation of
' CollectionDetailScreen (VideoBrowseScreens.kt:1076) at
' Android main ee39d5e6 (0.8.5); the resolution rules live
' as vdCollectionMembers / vdCollectionCountLabel in
' source/player/videologic.brs. Study:
' docs/pages/collection-detail.md.
'
' Endpoints: GET /api/player/collections and
' GET /api/player/video-catalog in parallel.
'
' Data-source note (not a behavior divergence): Android's
' destination carries the whole StudioCollection object;
' the port routes an id, so the screen re-fetches the
' collections list and finds its collection by id. The
' resolved screen is identical.

sub init()
    m.canvasRect = m.top.findNode("canvasRect")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.loadingLabel = m.top.findNode("loadingLabel")
    m.theme = thDefaultTheme()
    if m.loadingLabel <> invalid
        m.loadingLabel.font = uiFont(14, "regular")
        m.loadingLabel.color = m.theme.text_soft
    end if
    ' the motion engine (animlogic.brs, docs/motion-study.md)
    anInit()
    m.anTimer.observeField("fire", "anTimerFired")
    resetCollectionState()
end sub

sub anTimerFired()
    anStep()
end sub

sub onThemeData()
    td = m.top.themeData
    if td <> invalid and rkType(td) = "roAssociativeArray" and td.Count() > 0
        m.theme = td
        if m.canvasRect <> invalid then m.canvasRect.color = m.theme.bg
    end if
end sub

sub resetCollectionState()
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
    m.collections = invalid
    m.catalog = invalid
    m.collectionsDone = false
    m.catalogDone = false
    m.collection = invalid
    m.members = []
    m.rows = []
    m.focusRowIdx = 0
    m.rowsScrollY = 0
    m.rowsBaseY = 16
    m.rowsTotalH = 0
    m.attempt = 0
end sub

' ------------------------------------------------------------ load

sub startCollection()
    m.attempt = m.attempt + 1
    keepAttempt = m.attempt
    resetCollectionState()
    m.attempt = keepAttempt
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
    fireApi("collections", "get", "/api/player/collections", "")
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
    if tag = "collections"
        m.collectionsDone = true
        if outcome = "success" then m.collections = hmParseCollections(data)
    else if tag = "catalog"
        if outcome = "success"
            ' The decode runs on CatalogDecodeTask, not
            ' this thread — catalogDone (and the join
            ' below) wait for onDecodeDone.
            startCatalogDecode(data)
            return
        end if
        m.catalogDone = true
    end if
    maybeFinishCollectionLoad()
end sub

sub maybeFinishCollectionLoad()
    if m.collectionsDone and m.catalogDone and not m.loaded
        m.loaded = true
        m.loadingGroup.visible = false
        resolveCollection()
        buildRows()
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
        m.catalogDone = true
        maybeFinishCollectionLoad()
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
    m.catalogDone = true
    maybeFinishCollectionLoad()
end sub

sub resolveCollection()
    m.collection = invalid
    m.members = []
    if m.collections = invalid or m.catalog = invalid then return
    want = m.top.collectionId
    for each c in m.collections
        if c.idStr = want
            m.collection = c
            exit for
        end if
    end for
    if m.collection <> invalid
        m.members = vdCollectionMembers(m.catalog, m.collection, m.baseUrl)
    end if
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
    y = 0
    row = buildHeaderRow(y)
    m.rows.Push(row)
    y = y + row.height
    if m.members.Count() = 0
        g = CreateObject("roSGNode", "Group")
        g.translation = [0, y]
        m.rowsGroup.appendChild(g)
        lab = csLabel("No matching titles found in this collection.", 48, 160, 1824, 34, 14, "regular", m.theme.text_primary)
        lab.horizAlign = "center"
        g.appendChild(lab)
        m.rows.Push({ id: "empty", kind: "none", height: 200, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 200
    else
        per = 6
        i = 0
        while i < m.members.Count()
            slice = []
            j = i
            while j < m.members.Count() and j < i + per
                slice.Push(m.members[j])
                j = j + 1
            end while
            row = buildGridRow(y, slice)
            m.rows.Push(row)
            y = y + row.height + 32
            i = i + per
        end while
    end if
    m.rowsTotalH = y + 64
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

function csLabel(text as string, x as integer, y as integer, w as integer, h as integer, sp as float, weight as string, color as string) as object
    return uiLabel(text, x, y, w, h, sp, weight, color, "left")
end function

' Greedy word-wrap line count at a uiTextWidth measure
' (DetailScreen's dtWrapCount).
function csWrapCount(text as string, sp as float, weight as string, w as integer) as integer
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

' The header (CollectionDetailScreen): the name
' 26 sp ExtraBold (up to 2 lines) with the count pill
' riding beside it — a circle pill in Accent-22%
' with a 1 dp AccentLight-45% border and an 11 sp
' Bold AccentLight label, padding h 10 dp v 4 dp;
' 10 dp of row spacing between the name and the pill.
' Under it, 6 dp down, the summary: TextSecondary
' 13 sp, up to 3 lines; a 14 dp spacer closes the
' header block. The page padding is 24 dp.
function buildHeaderRow(topY as integer) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, topY]
    m.rowsGroup.appendChild(g)
    name = ""
    summary = ""
    countText = ""
    if m.collection <> invalid
        name = m.collection.name
        summary = m.collection.summary
        countText = vdCollectionCountLabel(m.collection, m.members.Count())
    end if
    nameW = uiTextWidth(name, 26, "extrabold")
    nameLines = 1
    if nameW > 1400
        nameLines = csWrapCount(name, 26, "extrabold", 1400)
        if nameLines > 2 then nameLines = 2
    end if
    g.appendChild(uiParagraph(name, 48, 0, 1400, 26, 31, 2, "extrabold", "0xFFFFFFFF"))
    nameH = nameLines * 62
    if countText <> ""
        pw = uiTextWidth(countText, 11, "bold") + 40
        px = 48 + nameW + 20
        if nameLines > 1 then px = 48 + 1400 + 20
        if px + pw > 1872 then px = 1872 - pw
        pillG = uiGroup(px, 13)
        pillG.appendChild(uiRound(0, 0, pw, 36, 18, thAlpha(m.theme.accent, "38")))
        pillG.appendChild(uiRing(0, 0, pw, 36, 18, 2, thAlpha(m.theme.accent_light, "73")))
        lab = uiLabel(countText, 0, 0, pw, 36, 11, "bold", m.theme.accent_light, "center")
        pillG.appendChild(lab)
        g.appendChild(pillG)
    end if
    height = nameH
    if summary <> ""
        lines = csWrapCount(summary, 13, "regular", 1824)
        if lines > 3 then lines = 3
        if lines < 1 then lines = 1
        g.appendChild(uiParagraph(summary, 48, nameH + 12, 1824, 13, 16, 3, "regular", m.theme.text_secondary))
        height = nameH + 12 + lines * 32
    end if
    height = height + 28
    return { id: "header", kind: "none", height: height, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: topY, cellW: 0 }
end function

' One grid row of PosterCards (PlayerComponents.kt):
' the adaptive grid fits 6 across the 1824 px content
' width at the 136 dp minimum, 12 dp across and
' 16 dp down. A card: art 136x204 dp at r 10 dp on
' PanelSolid with a 1 dp Line border, the title
' 13 sp SemiBold TextPrimary 7 dp under the art, the
' subtitle 11 sp TextSecondary under that. Focus
' (dpadFocusable, scaleOnFocus, drawRim = false):
' the art's border turns 2 dp white-92% and the
' card lifts 1.028.
function buildGridRow(topY as integer, slice as object) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, topY]
    m.rowsGroup.appendChild(g)
    clip = CreateObject("roSGNode", "Group")
    clip.translation = [0, -12]
    clip.clippingRect = [0, 0, 1920, 512]
    g.appendChild(clip)
    inner = CreateObject("roSGNode", "Group")
    inner.translation = [0, 12]
    clip.appendChild(inner)
    nodes = []
    x = 48
    for each item in slice
        cell = CreateObject("roSGNode", "Group")
        cell.translation = [x, 0]
        art = uiArt(item.poster, 0, 0, 272, 408, 20, m.theme.panel_solid)
        cell.appendChild(art.group)
        if item.poster = ""
            cell.appendChild(uiIcon("movie", 104, 172, 64, "0xFFFFFF59"))
        end if
        ringRest = uiRing(0, 0, 272, 408, 20, 2, m.theme.line)
        cell.appendChild(ringRest)
        ringFocus = uiRing(0, 0, 272, 408, 20, 5, "0xFFFFFFEB")
        ringFocus.visible = false
        cell.appendChild(ringFocus)
        cell.appendChild(csLabel(item.title, 0, 422, 272, 32, 13, "semibold", m.theme.text_primary))
        if item.subtitle <> ""
            cell.appendChild(csLabel(item.subtitle, 0, 454, 272, 27, 11, "regular", m.theme.text_secondary))
        end if
        inner.appendChild(cell)
        nodes.Push({ group: cell, ring: ringFocus, ringRest: ringRest, x: x, item: item, fxScale: 1.028, fxC: [136, 204] })
        x = x + 272 + 24
    end for
    return { id: "grid", kind: "cards", height: 481, group: g, inner: inner, nodes: nodes, items: slice, focusIdx: 0, top: topY, cellW: 272 }
end function

' ------------------------------------------------------------ focus

sub applyRowFocus()
    if m.rows.Count() = 0 then return
    for ri = 0 to m.rows.Count() - 1
        row = m.rows[ri]
        focused = (ri = m.focusRowIdx)
        if row.kind = "cards"
            tx = 0
            for ni = 0 to row.nodes.Count() - 1
                nd = row.nodes[ni]
                isFocus = focused and ni = row.focusIdx
                if nd.DoesExist("ring") and nd.ring <> invalid then nd.ring.visible = isFocus
                if nd.DoesExist("ringRest") and nd.ringRest <> invalid then nd.ringRest.visible = not isFocus
                if nd.DoesExist("fxScale")
                    nd.group.scaleRotateCenter = nd.fxC
                    if isFocus
                        anScaleTo(nd.group, nd.fxScale, 190.0)
                    else
                        anScaleTo(nd.group, 1.0, 190.0)
                    end if
                end if
                if ni = row.focusIdx
                    if nd.x + tx < 42 then tx = 42 - nd.x
                    if nd.x + row.cellW + tx > 1872 then tx = 1872 - (nd.x + row.cellW)
                    if tx > 0 then tx = 0
                end if
            end for
            if row.inner <> invalid then row.inner.translation = [tx, 12]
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

sub emitNavigate(out as object)
    full = { destination: out.destination, id: out.id, season: -1, episode: -1, highlightTrackId: "", channelName: "", name: "", kind: "", title: "", year: "", subtitle: "", poster: "" }
    for each k in out
        full[k] = out[k]
    end for
    m.top.navigateRequest = full
end sub

sub pressFocused(row as object)
    if row.nodes.Count() = 0 then return
    nd = row.nodes[row.focusIdx]
    if row.id = "grid"
        if m.collection = invalid then return
        if m.collection.mediaType = "movie"
            emitNavigate({ destination: "MovieDetail", id: nd.item.idStr })
        else
            emitNavigate({ destination: "ShowDetail", id: nd.item.idStr })
        end if
    end if
end sub

' ------------------------------------------------------------ keys

function onKeyEvent(key as string, press as boolean) as boolean
    rkPageKey(key, press)
    if not press then return true
    if not m.loaded
        if key = "back" then return false
        return true
    end if
    if key = "back" then return false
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
