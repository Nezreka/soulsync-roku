' VideoPlaylistsScreen — the video playlists base: the
' list and the detail as two states of one screen.
' TRANSLATION (method rule, Dec 10, 2026): a translation
' of VideoPlaylistsScreen.kt (VideoPlaylistsScreen,
' entryToPlayable) at Android main dece11d (0.8.4); the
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
    m.kbGroup = m.top.findNode("kbGroup")
    m.kb = m.top.findNode("kb")
    m.kbDoneBtn = m.top.findNode("kbDoneBtn")
    m.kbDoneBg = m.top.findNode("kbDoneBg")
    m.kbCancelBtn = m.top.findNode("kbCancelBtn")
    m.kbCancelBg = m.top.findNode("kbCancelBg")
    m.theme = thDefaultTheme()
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
    m.rowsBaseY = 64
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
    m.baseUrl = record.last_working_base_url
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

function vwLabel(text as string, x as integer, y as integer, w as integer, h as integer, font as string, color as string) as object
    lab = CreateObject("roSGNode", "Label")
    lab.translation = [x, y]
    lab.width = w
    lab.height = h
    lab.font = font
    lab.color = color
    lab.text = text
    return lab
end function

function vwPill(x as integer, y as integer, text as string) as object
    w = len(text) * 11 + 36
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

function vwBorder(w as integer, h as integer, color as string, t as integer) as object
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

sub buildListRows()
    y = 0
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    g.appendChild(vwLabel("Video playlists", 117, 0, 1250, 56, "font:LargeBoldSystemFont", "0xFFFFFFFF"))
    g.appendChild(vwLabel("Mix movies, episodes, YouTube, and home videos", 117, 62, 1250, 34, "font:MediumSystemFont", "0xFFFFFF9E"))
    m.rows.Push({ id: "header", kind: "none", height: 100, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 100 + 16
    ' the New playlist button, and the create row it opens
    nodes = []
    cg = CreateObject("roSGNode", "Group")
    cg.translation = [0, y]
    m.rowsGroup.appendChild(cg)
    inner = CreateObject("roSGNode", "Group")
    cg.appendChild(inner)
    pill = vwPill(117, 0, "New playlist")
    inner.appendChild(pill.group)
    pill.def = { id: "newpl" }
    nodes.Push(pill)
    bx = 117 + pill.w + 12
    if m.creating
        nameText = m.createName
        if nameText = "" then nameText = "Playlist name"
        npill = vwPill(bx, 0, nameText)
        inner.appendChild(npill.group)
        npill.def = { id: "name" }
        nodes.Push(npill)
        bx = bx + npill.w + 12
        cpill = vwPill(bx, 0, "Create")
        inner.appendChild(cpill.group)
        cpill.def = { id: "create" }
        cpill.dim = (hmTrim(m.createName) = "")
        nodes.Push(cpill)
    end if
    m.rows.Push({ id: "actions", kind: "pills", height: 44, group: cg, inner: inner, nodes: nodes, items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 44 + 12
    if m.createError <> ""
        eg = CreateObject("roSGNode", "Group")
        eg.translation = [0, y]
        m.rowsGroup.appendChild(eg)
        eg.appendChild(vwLabel(m.createError, 117, 0, 1300, 34, "font:MediumSystemFont", "0xFFFDA4AF"))
        m.rows.Push({ id: "error", kind: "none", height: 36, group: eg, inner: eg, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 36 + 12
    end if
    if m.loaded and m.playlists.Count() = 0
        eg = CreateObject("roSGNode", "Group")
        eg.translation = [0, y]
        m.rowsGroup.appendChild(eg)
        lab = vwLabel("No video playlists yet. Create one above or add any movie, episode, YouTube video, or home video from its More menu.", 117, 0, 1250, 68, "font:MediumSystemFont", "0xFFFFFF9E")
        lab.wrap = true
        eg.appendChild(lab)
        m.rows.Push({ id: "empty", kind: "none", height: 72, group: eg, inner: eg, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 72
    end if
    pi = 0
    for each s in m.playlists
        row = buildPlaylistRow(y, s, pi)
        pi = pi + 1
        m.rows.Push(row)
        y = y + row.height + 12
    end for
    m.rowsTotalH = y
end sub

function buildPlaylistRow(topY as integer, s as object, idx as integer) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, topY]
    m.rowsGroup.appendChild(g)
    ring = vwBorder(1386, 96, "0xFFFFFFFF", 4)
    ring.translation = [117 - 4, -4]
    ring.visible = false
    g.appendChild(ring)
    cell = CreateObject("roSGNode", "Group")
    cell.translation = [117, 0]
    g.appendChild(cell)
    bg = CreateObject("roSGNode", "Rectangle")
    bg.width = 128
    bg.height = 96
    bg.color = "0xFFFFFF14"
    cell.appendChild(bg)
    if s.hasCover
        url = hmResolveArtwork(m.baseUrl, s.coverArtwork)
        if url <> ""
            p = CreateObject("roSGNode", "Poster")
            p.width = 128
            p.height = 96
            p.loadDisplayMode = "scaleToFill"
            rkArt(p, url)
            cell.appendChild(p)
        end if
    end if
    cell.appendChild(vwLabel(s.name, 152, 12, 1150, 36, "font:MediumBoldSystemFont", "0xFFFFFFFF"))
    cell.appendChild(vwLabel(vlSummaryLine(s), 152, 54, 1150, 28, "font:SmallSystemFont", "0xFFFFFF9E"))
    nd = { group: cell, ring: ring, x: 117, item: s }
    return { id: vlPlaylistRowId(idx), kind: "cards", height: 96, group: g, inner: g, nodes: [nd], items: [s], focusIdx: 0, top: topY, cellW: 1386 }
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
    g.appendChild(vwLabel(name, 117, 0, 1250, 56, "font:LargeBoldSystemFont", "0xFFFFFFFF"))
    g.appendChild(vwLabel(countText, 117, 62, 1250, 34, "font:MediumSystemFont", "0xFFFFFF9E"))
    m.rows.Push({ id: "dheader", kind: "none", height: 100, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 100 + 16
    nodes = []
    cg = CreateObject("roSGNode", "Group")
    cg.translation = [0, y]
    m.rowsGroup.appendChild(cg)
    inner = CreateObject("roSGNode", "Group")
    cg.appendChild(inner)
    bx = 117
    back = vwPill(bx, 0, "‹ Playlists")
    inner.appendChild(back.group)
    back.def = { id: "back" }
    nodes.Push(back)
    bx = bx + back.w + 12
    if d <> invalid and d.items.Count() > 0
        pa = vwPill(bx, 0, "Play all")
        inner.appendChild(pa.group)
        pa.def = { id: "playall" }
        nodes.Push(pa)
        bx = bx + pa.w + 12
        sh = vwPill(bx, 0, "Shuffle")
        inner.appendChild(sh.group)
        sh.def = { id: "shuffle" }
        nodes.Push(sh)
        bx = bx + sh.w + 12
    end if
    del = vwPill(bx, 0, "Delete playlist")
    inner.appendChild(del.group)
    del.def = { id: "deletepl" }
    nodes.Push(del)
    m.rows.Push({ id: "dactions", kind: "pills", height: 44, group: cg, inner: inner, nodes: nodes, items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 44 + 16
    if d = invalid or d.items.Count() = 0
        eg = CreateObject("roSGNode", "Group")
        eg.translation = [0, y]
        m.rowsGroup.appendChild(eg)
        lab = vwLabel("No videos in this playlist yet. Use the More menu on any movie, episode, YouTube video, or home video to add it.", 117, 0, 1250, 68, "font:MediumSystemFont", "0xFFFFFF9E")
        lab.wrap = true
        eg.appendChild(lab)
        m.rows.Push({ id: "dempty", kind: "none", height: 72, group: eg, inner: eg, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 72
    else
        for i = 0 to d.items.Count() - 1
            row = buildItemRow(y, d.items[i], i)
            m.rows.Push(row)
            y = y + row.height + 10
        end for
    end if
    m.rowsTotalH = y
end sub

function buildItemRow(topY as integer, e as object, idx as integer) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, topY]
    m.rowsGroup.appendChild(g)
    ring = vwBorder(1150, 72, "0xFFFFFFFF", 4)
    ring.translation = [117 - 4, -4]
    ring.visible = false
    g.appendChild(ring)
    cell = CreateObject("roSGNode", "Group")
    cell.translation = [117, 0]
    g.appendChild(cell)
    bg = CreateObject("roSGNode", "Rectangle")
    bg.width = 128
    bg.height = 72
    bg.color = "0xFFFFFF14"
    cell.appendChild(bg)
    if e.hasArtwork
        url = hmResolveArtwork(m.baseUrl, e.artwork)
        if url <> ""
            p = CreateObject("roSGNode", "Poster")
            p.width = 128
            p.height = 72
            p.loadDisplayMode = "scaleToFill"
            rkArt(p, url)
            cell.appendChild(p)
        end if
    end if
    cell.appendChild(vwLabel(vlEntryTitle(e), 152, 6, 980, 32, "font:MediumBoldSystemFont", "0xFFFFFFFF"))
    cell.appendChild(vwLabel(vlEntrySubtitle(e), 152, 42, 980, 26, "font:SmallSystemFont", "0xFFFFFF9E"))
    nodes = [{ group: cell, ring: ring, x: 117, item: e, idx: idx, role: "play" }]
    if e.hasId
        rpill = vwPill(1290, 17, "Remove")
        g.appendChild(rpill.group)
        rpill.def = { id: "remove", idx: idx }
        rpill.ring = invalid
        nodes.Push(rpill)
    end if
    return { id: vlItemRowId(idx), kind: "items", height: 72, group: g, inner: g, nodes: nodes, items: [e], focusIdx: 0, top: topY, cellW: 1150 }
end function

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
                else if nd.DoesExist("dim") and nd.dim
                    nd.bg.color = "0xFFFFFF14"
                    nd.label.color = "0xFFFFFF73"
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
        else if row.kind = "cards" or row.kind = "items"
            for ni = 0 to row.nodes.Count() - 1
                nd = row.nodes[ni]
                if nd.DoesExist("ring") and nd.ring <> invalid then nd.ring.visible = (focused and ni = row.focusIdx)
                if row.kind = "items" and nd.DoesExist("bg") and nd.bg <> invalid
                    ' the remove pill paints like a pill
                    if focused and ni = row.focusIdx
                        nd.bg.color = "0xFFFFFFFF"
                        nd.label.color = m.theme.ink
                    else
                        nd.bg.color = "0xFFFFFF1F"
                        nd.label.color = "0xFFFFFFFF"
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
