' CollectionScreen — a studio collection's page.
' TRANSLATION (method rule, Dec 10, 2026): a translation of
' CollectionDetailScreen (VideoBrowseScreens.kt:1076) at
' Android main dece11d (0.8.4); the resolution rules live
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
    m.theme = thDefaultTheme()
    resetCollectionState()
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
    m.rowsBaseY = 64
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
    m.baseUrl = record.last_working_base_url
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
    y = y + row.height + 18
    if m.members.Count() = 0
        g = CreateObject("roSGNode", "Group")
        g.translation = [0, y]
        m.rowsGroup.appendChild(g)
        g.appendChild(csLabel("No matching titles found in this collection.", 117, 0, 1200, 36, "font:MediumSystemFont", "0xFFFFFF9E"))
        m.rows.Push({ id: "empty", kind: "none", height: 40, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 58
    else
        per = 7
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
            y = y + row.height + 14
            i = i + per
        end while
    end if
    m.rowsTotalH = y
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

function csLabel(text as string, x as integer, y as integer, w as integer, h as integer, font as string, color as string) as object
    lab = CreateObject("roSGNode", "Label")
    lab.translation = [x, y]
    lab.width = w
    lab.height = h
    lab.font = font
    lab.color = color
    lab.text = text
    return lab
end function

function buildBorder(w as integer, h as integer, color as string, t as integer) as object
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
    g.appendChild(csLabel(name, 117, 0, 1250, 56, "font:LargeBoldSystemFont", "0xFFFFFFFF"))
    y = 64
    if countText <> ""
        w = len(countText) * 11 + 36
        pillG = CreateObject("roSGNode", "Group")
        pillG.translation = [117, y]
        bg = CreateObject("roSGNode", "Rectangle")
        bg.width = w
        bg.height = 38
        bg.color = "0xFFFFFF1F"
        pillG.appendChild(bg)
        lab = csLabel(countText, 0, 0, w, 38, "font:SmallBoldSystemFont", "0xFFFFFFFF")
        lab.horizAlign = "center"
        lab.vertAlign = "center"
        pillG.appendChild(lab)
        g.appendChild(pillG)
        y = y + 50
    end if
    height = y
    if summary <> ""
        lines = (len(summary) \ 118) + 1
        if lines > 3 then lines = 3
        sumLab = csLabel(summary, 117, y, 1250, lines * 32, "font:MediumSystemFont", "0xFFFFFFCC")
        sumLab.wrap = true
        sumLab.maxLines = 3
        g.appendChild(sumLab)
        height = y + lines * 32
    end if
    return { id: "header", kind: "none", height: height, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: topY, cellW: 0 }
end function

function buildGridRow(topY as integer, slice as object) as object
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
    for each item in slice
        cell = CreateObject("roSGNode", "Group")
        cell.translation = [x, 0]
        bg = CreateObject("roSGNode", "Rectangle")
        bg.width = 156
        bg.height = 234
        bg.color = "0xFFFFFF14"
        cell.appendChild(bg)
        if item.poster <> ""
            p = CreateObject("roSGNode", "Poster")
            p.width = 156
            p.height = 234
            p.loadDisplayMode = "scaleToFill"
            rkArt(p, item.poster)
            cell.appendChild(p)
        end if
        ring = buildBorder(156, 234, "0xFFFFFFFF", 4)
        ring.visible = false
        cell.appendChild(ring)
        cell.appendChild(csLabel(item.title, 0, 242, 177, 26, "font:SmallBoldSystemFont", "0xFFFFFFFF"))
        cell.appendChild(csLabel(item.subtitle, 0, 268, 177, 24, "font:SmallSystemFont", "0xFFFFFF9E"))
        inner.appendChild(cell)
        nodes.Push({ group: cell, ring: ring, x: x, item: item })
        x = x + 156 + 21
    end for
    return { id: "grid", kind: "cards", height: 292, group: g, inner: inner, nodes: nodes, items: slice, focusIdx: 0, top: topY, cellW: 156 }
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
