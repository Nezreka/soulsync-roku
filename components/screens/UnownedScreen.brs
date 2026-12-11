' UnownedScreen — a TMDB title that is not in the
' library.
' TRANSLATION (method rule, Dec 10, 2026): a translation
' of UnownedTitleScreen.kt (UnownedTitleScreen,
' TitleRequester, MetaLine, CastLine, SeasonsShelf,
' SeasonView, EpisodeRow, BackdropHero) and
' TvUnownedTitle.kt (TvUnownedTabs) at Android main
' dece11d (0.8.4); the parse + label rules live as the
' uo* functions in source/player/unownedlogic.brs.
' Study: docs/pages/unowned-title.md.
'
' Endpoints: GET /api/video/tmdb/{movie|show}/{id},
' GET /api/video/tmdb/show/{id}/season/{n},
' GET /api/video/requests/options,
' POST /api/video/requests.
'
' DIVERGENCE (trailer): Android shows a Watch trailer
' action when the title has one. The Roku port has no
' trailer playback anywhere (the owned detail screen
' does not either), so the action is not built; the
' hasTrailer parse stays for parity.
' DIVERGENCE (season tabs): Android's TV face keeps the
' season tabs above the hero at all times; the port
' folds them into the seasons shelf in the list view
' and shows the tab row inside the open season view,
' where Back closes the view (Android's BackHandler
' does the same).

sub init()
    m.canvasRect = m.top.findNode("canvasRect")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.panelGroup = m.top.findNode("panelGroup")
    m.panelTitle = m.top.findNode("panelTitle")
    m.panelTagline = m.top.findNode("panelTagline")
    m.panelBody = m.top.findNode("panelBody")
    m.theme = thDefaultTheme()
    resetUnownedState()
end sub

sub onThemeData()
    td = m.top.themeData
    if td <> invalid and rkType(td) = "roAssociativeArray" and td.Count() > 0
        m.theme = td
        if m.canvasRect <> invalid then m.canvasRect.color = m.theme.bg
    end if
end sub

sub resetUnownedState()
    m.started = false
    m.revoked = false
    m.baseUrl = ""
    m.lastHttpCode = 0
    m.lastResponseBody = ""
    m.titleAA = invalid
    m.titleError = ""
    m.modes = invalid
    m.result = invalid
    m.requestBusy = false
    m.seasonResults = {}
    m.openSeason = -999
    m.seasonDetail = invalid
    m.seasonError = false
    m.panelOpen = false
    m.rows = []
    m.focusRowIdx = 0
    m.rowsScrollY = 0
    m.rowsBaseY = 64
    m.rowsTotalH = 0
    m.attempt = 0
end sub

' ------------------------------------------------------------ load

sub startUnowned()
    m.attempt = m.attempt + 1
    keepAttempt = m.attempt
    resetUnownedState()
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
    m.started = true
    m.loadingGroup.visible = true
    kindSeg = "movie"
    if m.top.kind = "show" then kindSeg = "show"
    fireApi("title", "get", "/api/video/tmdb/" + kindSeg + "/" + m.top.tmdbId, "")
    fireApi("options", "get", "/api/video/requests/options", "")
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
    if tag = "title"
        if outcome = "success"
            parsed = uoParseTmdbTitle(data)
            dest = uoRedirectDestination(parsed)
            if dest <> ""
                ' the title IS owned after all: replace
                ' this screen with the owned detail (the
                ' redirect's own kind picks the screen)
                emitNavigate({ destination: dest, id: iplIntStr(parsed.redirectId), replaceCurrent: true })
                return
            end if
            m.titleAA = parsed
        else if outcome = "unauthorized"
            if not m.revoked
                m.revoked = true
                m.top.deviceRevoked = true
            end if
            return
        else
            m.titleError = "Couldn't load " + m.top.title + "."
        end if
        m.loadingGroup.visible = false
        buildRows()
        return
    end if
    if tag = "options"
        if outcome = "success"
            m.modes = uoParseModes(data)
        else
            ' a failed options read still settles the
            ' requester: ask everywhere
            m.modes = uoErrorModes()
        end if
        if m.titleAA <> invalid or m.titleError <> "" then buildRows()
        return
    end if
    if tag = "season"
        if outcome = "success"
            m.seasonDetail = uoParseTmdbSeasonDetail(data)
            m.seasonError = false
        else if outcome = "unauthorized"
            if not m.revoked
                m.revoked = true
                m.top.deviceRevoked = true
            end if
            return
        else
            m.seasonDetail = invalid
            m.seasonError = true
        end if
        buildRows()
        return
    end if
    if tag = "request"
        m.requestBusy = false
        m.result = requestOutcome(outcome, data)
        buildRows()
        return
    end if
    if left(tag, len("requestep_")) = "requestep_"
        rest = mid(tag, len("requestep_") + 1)
        parts = rest.split("_")
        if parts.Count() = 2
            m.seasonResults[parts[0] + ":" + parts[1]] = requestOutcome(outcome, data)
        end if
        buildRows()
        return
    end if
end sub

' the request answer is read on ANY http code (the
' server's error body carries the owned case), so an
' http_error re-parses the raw body here
function requestOutcome(outcome as string, data as dynamic) as object
    if outcome = "success"
        return uoParseRequestResult(data, 200)
    else if outcome = "http_error"
        parsed = ParseJson(m.lastResponseBody)
        if parsed = invalid then parsed = {}
        return uoParseRequestResult(parsed, m.lastHttpCode)
    end if
    return uoResult("error", false, "Network error")
end function

sub emitNavigate(req as object)
    full = {}
    for each k in req
        full[k] = req[k]
    end for
    if not full.DoesExist("season") then full.season = -1
    if not full.DoesExist("episode") then full.episode = -1
    if not full.DoesExist("highlightTrackId") then full.highlightTrackId = ""
    if not full.DoesExist("channelName") then full.channelName = ""
    m.top.navigateRequest = full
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
    if m.titleError <> ""
        g = CreateObject("roSGNode", "Group")
        g.translation = [0, 200]
        m.rowsGroup.appendChild(g)
        lab = unLabel(m.titleError, 117, 0, 1386, 40, "font:MediumSystemFont", "0xFFFDA4AF")
        lab.horizAlign = "center"
        g.appendChild(lab)
        m.rows.Push({ id: "error", kind: "none", height: 44, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: 200, cellW: 0 })
        m.rowsTotalH = 244
    else if m.titleAA <> invalid
        if m.openSeason > -999
            buildSeasonRows()
        else
            buildListRows()
        end if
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
    if not restored
        for ri = 0 to m.rows.Count() - 1
            if m.rows[ri].nodes.Count() > 0
                m.focusRowIdx = ri
                exit for
            end if
        end for
    end if
    applyRowFocus()
end sub

function unLabel(text as string, x as integer, y as integer, w as integer, h as integer, font as string, color as string) as object
    lab = CreateObject("roSGNode", "Label")
    lab.translation = [x, y]
    lab.width = w
    lab.height = h
    lab.font = font
    lab.color = color
    lab.text = text
    return lab
end function

function unPill(x as integer, y as integer, text as string) as object
    w = len(text) * 11 + 36
    if w < 120 then w = 120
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

function unCard(x as integer, art as string, caption as string) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [x, 0]
    border = CreateObject("roSGNode", "Rectangle")
    border.translation = [-4, -4]
    border.width = 164
    border.height = 242
    border.color = "0xFFFFFFFF"
    border.visible = false
    g.appendChild(border)
    poster = CreateObject("roSGNode", "Poster")
    poster.width = 156
    poster.height = 234
    poster.loadDisplayMode = "scaleToZoom"
    if art <> "" then rkArt(poster, art)
    g.appendChild(poster)
    if caption <> ""
        lab = CreateObject("roSGNode", "Label")
        lab.translation = [0, 240]
        lab.width = 156
        lab.height = 24
        lab.font = "font:SmallSystemFont"
        lab.color = "0xFFFFFFCC"
        lab.text = caption
        lab.wrap = false
        g.appendChild(lab)
    end if
    return { group: g, border: border }
end function

sub buildListRows()
    t = m.titleAA
    y = 0
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    backdrop = uoBackdrop(t, m.baseUrl)
    if backdrop <> ""
        bp = CreateObject("roSGNode", "Poster")
        bp.translation = [117, 0]
        bp.width = 1000
        bp.height = 300
        bp.loadDisplayMode = "scaleToZoom"
        rkArt(bp, backdrop)
        g.appendChild(bp)
    end if
    logo = ""
    if t.hasLogo then logo = hmTrim(t.logo)
    if logo <> ""
        lp = CreateObject("roSGNode", "Poster")
        lp.translation = [117, 190]
        lp.width = 480
        lp.height = 100
        lp.loadDisplayMode = "scaleToFit"
        rkArt(lp, hmResolveArtwork(m.baseUrl, logo))
        g.appendChild(lp)
    else
        g.appendChild(unLabel(t.title, 117, 236, 1200, 56, "font:LargeBoldSystemFont", "0xFFFFFFFF"))
    end if
    hy = 312
    meta = uoMetaLine(t)
    if meta <> ""
        g.appendChild(unLabel(meta, 117, hy, 1386, 30, "font:MediumSystemFont", "0xFFFFFFCC"))
        hy = hy + 36
    end if
    starLine = ""
    if t.hasRating and t.rating > 0 then starLine = "★ " + unVoteText(t.rating)
    if t.hasContentRating and t.contentRating <> ""
        if starLine <> "" then starLine = starLine + "   "
        starLine = starLine + t.contentRating
    end if
    if starLine <> ""
        g.appendChild(unLabel(starLine, 117, hy, 1386, 28, "font:SmallBoldSystemFont", "0xFFFFFFCC"))
        hy = hy + 32
    end if
    g.appendChild(unLabel("Not in your library", 117, hy, 1386, 30, "font:MediumBoldSystemFont", m.theme.accent_light))
    hy = hy + 38
    if t.overview <> ""
        ov = unLabel(t.overview, 117, hy, 1200, 84, "font:MediumSystemFont", "0xFFFFFFCC")
        ov.wrap = true
        ov.maxLines = 3
        g.appendChild(ov)
        hy = hy + 90
    end if
    castLine = uoCastLine(t.cast)
    if castLine <> ""
        g.appendChild(unLabel(castLine, 117, hy, 1386, 28, "font:SmallSystemFont", "0xFFFFFF9E"))
        hy = hy + 32
    end if
    m.rows.Push({ id: "hero", kind: "none", height: hy, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + hy + 8
    ' the overview opens the full text panel
    if t.overview <> ""
        og = CreateObject("roSGNode", "Group")
        og.translation = [0, y]
        m.rowsGroup.appendChild(og)
        nodes = []
        op = unPill(117, 0, "Full overview")
        og.appendChild(op.group)
        op.def = { id: "overview" }
        nodes.Push(op)
        m.rows.Push({ id: "overviewrow", kind: "pills", height: 44, group: og, inner: og, nodes: nodes, items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 44 + 12
    end if
    ' the request action
    y = addRequestRow(y, "whole")
    ' seasons shelf (shows)
    if t.kind = "show"
        shelfSeasons = []
        for each s in t.seasons
            if s.episodeTotal > 0 then shelfSeasons.Push(s)
        end for
        if shelfSeasons.Count() > 0
            y = addRailHeading(y, "Seasons")
            y = addCardRow(y, "seasons", shelfSeasons, "season")
        end if
    end if
    if t.cast.Count() > 0
        y = addRailHeading(y, "Cast")
        castItems = []
        for ci = 0 to t.cast.Count() - 1
            if ci >= 24 then exit for
            castItems.Push(t.cast[ci])
        end for
        y = addCardRow(y, "cast", castItems, "cast")
    end if
    similar = uoSimilarMerged(t)
    if similar.Count() > 0
        y = addRailHeading(y, "More Like This")
        y = addCardRow(y, "similar", similar, "similar")
    end if
    m.rowsTotalH = y
end sub

function addRequestRow(y as integer, which as string) as integer
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    nodes = []
    kindFor = m.top.kind
    lbl = uoLabel(m.result, m.requestBusy, m.modes, kindFor)
    pill = unPill(117, 0, lbl)
    g.appendChild(pill.group)
    pill.def = { id: "request" }
    done = uoDone(m.result)
    ' mode() reads "ask" while the modes are unloaded, so
    ' the action is live before the options answer lands
    canAsk = uoModeFor(m.modes, kindFor) <> "none"
    pill.primary = canAsk and not done
    pill.dim = done or not canAsk
    nodes.Push(pill)
    m.rows.Push({ id: "requestrow", kind: "pills", height: 44, group: g, inner: g, nodes: nodes, items: [], focusIdx: 0, top: y, cellW: 0 })
    return y + 44 + 16
end function

function addRailHeading(y as integer, text as string) as integer
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    g.appendChild(unLabel(text, 117, 0, 1386, 34, "font:MediumBoldSystemFont", "0xFFFFFFFF"))
    m.rows.Push({ id: "head" + text, kind: "none", height: 38, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
    return y + 38 + 4
end function

function addCardRow(y as integer, rowId as string, items as object, flavor as string) as integer
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    inner = CreateObject("roSGNode", "Group")
    g.appendChild(inner)
    nodes = []
    cellW = 168
    for ci = 0 to items.Count() - 1
        it = items[ci]
        art = ""
        caption = ""
        if flavor = "season"
            art = it.posterUrl
            if art = "" then art = m.titleAA.posterUrl
            caption = uoShelfSeasonTitle(it)
        else if flavor = "cast"
            art = it.photoUrl
            caption = it.name
        else
            art = it.poster
            caption = it.title
        end if
        card = unCard(ci * cellW, hmResolveArtwork(m.baseUrl, art), caption)
        inner.appendChild(card.group)
        card.def = { id: flavor, item: it }
        card.x = ci * cellW
        nodes.Push(card)
    end for
    h = 242
    if items.Count() > 0 then h = 268
    m.rows.Push({ id: rowId, kind: "cards", height: h, group: g, inner: inner, nodes: nodes, items: items, focusIdx: 0, top: y, cellW: cellW })
    return y + h + 14
end function

sub buildSeasonRows()
    t = m.titleAA
    y = 0
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    g.appendChild(unLabel(t.title + " · " + uoSeasonDetailTitle(m.openSeason), 117, 0, 1386, 44, "font:LargeBoldSystemFont", "0xFFFFFFFF"))
    m.rows.Push({ id: "seasonhead", kind: "none", height: 48, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 48 + 8
    ' the season tabs
    tg = CreateObject("roSGNode", "Group")
    tg.translation = [0, y]
    m.rowsGroup.appendChild(tg)
    nodes = []
    bx = 117
    for each s in t.seasons
        if s.episodeTotal > 0
            pill = unPill(bx, 0, uoShelfSeasonTitle(s))
            tg.appendChild(pill.group)
            pill.def = { id: "tab", season: s.seasonNumber }
            pill.sel = (s.seasonNumber = m.openSeason)
            nodes.Push(pill)
            bx = bx + pill.w + 10
        end if
    end for
    m.rows.Push({ id: "seasontabs", kind: "pills", height: 44, group: tg, inner: tg, nodes: nodes, items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 44 + 12
    ' the whole-show request rides in the season view too
    y = addRequestRow(y, "whole")
    if m.seasonError
        eg = CreateObject("roSGNode", "Group")
        eg.translation = [0, y]
        m.rowsGroup.appendChild(eg)
        eg.appendChild(unLabel("Couldn't load this season.", 117, 0, 1386, 36, "font:MediumSystemFont", "0xFFFDA4AF"))
        m.rows.Push({ id: "seasonerror", kind: "none", height: 40, group: eg, inner: eg, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 40
    else if m.seasonDetail = invalid
        lg = CreateObject("roSGNode", "Group")
        lg.translation = [0, y]
        m.rowsGroup.appendChild(lg)
        lg.appendChild(unLabel("Loading…", 117, 0, 1386, 36, "font:MediumSystemFont", "0xFFFFFFA8"))
        m.rows.Push({ id: "seasonloading", kind: "none", height: 40, group: lg, inner: lg, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 40
    else
        for each ep in m.seasonDetail.episodes
            y = addEpisodeRow(y, ep)
        end for
    end if
    m.rowsTotalH = y
end sub

function addEpisodeRow(y as integer, ep as object) as integer
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    bg = CreateObject("roSGNode", "Rectangle")
    bg.translation = [117, 0]
    bg.width = 1386
    bg.height = 120
    bg.color = "0x00000000"
    g.appendChild(bg)
    if ep.stillUrl <> ""
        sp = CreateObject("roSGNode", "Poster")
        sp.translation = [129, 8]
        sp.width = 184
        sp.height = 104
        sp.loadDisplayMode = "scaleToZoom"
        rkArt(sp, hmResolveArtwork(m.baseUrl, ep.stillUrl))
        g.appendChild(sp)
    end if
    g.appendChild(unLabel("E" + iplIntStr(ep.episodeNumber), 330, 10, 90, 30, "font:MediumBoldSystemFont", "0xFFFFFFFF"))
    g.appendChild(unLabel(ep.title, 420, 10, 800, 30, "font:MediumSystemFont", "0xFFFFFFFF"))
    metaParts = []
    if ep.airDate <> "" then metaParts.Push(ep.airDate)
    if ep.runtimeMinutes > 0 then metaParts.Push(iplIntStr(ep.runtimeMinutes) + "m")
    metaText = ""
    for pi = 0 to metaParts.Count() - 1
        if pi > 0 then metaText = metaText + " · "
        metaText = metaText + metaParts[pi]
    end for
    if metaText <> "" then g.appendChild(unLabel(metaText, 420, 46, 800, 26, "font:SmallSystemFont", "0xFFFFFF9E"))
    if ep.overview <> ""
        ov = unLabel(ep.overview, 420, 74, 800, 40, "font:SmallSystemFont", "0xFFFFFF9E")
        ov.wrap = true
        ov.maxLines = 2
        g.appendChild(ov)
    end if
    epRes = invalid
    epKey = iplIntStr(m.openSeason) + ":" + iplIntStr(ep.episodeNumber)
    if m.seasonResults.DoesExist(epKey) then epRes = m.seasonResults[epKey]
    word = uoEpisodeWord(epRes, uoModeFor(m.modes, "show"))
    wl = unLabel(word, 1080, 40, 400, 34, "font:MediumBoldSystemFont", m.theme.accent_light)
    wl.horizAlign = "right"
    g.appendChild(wl)
    node = { group: g, bg: bg, def: { id: "episode", season: m.openSeason, episode: ep.episodeNumber } }
    m.rows.Push({ id: "ep" + iplIntStr(m.openSeason) + ":" + iplIntStr(ep.episodeNumber), kind: "episodes", height: 124, group: g, inner: g, nodes: [node], items: [], focusIdx: 0, top: y, cellW: 0 })
    return y + 124 + 6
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
                else if nd.DoesExist("sel") and nd.sel
                    nd.bg.color = m.theme.accent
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
                nd.border.visible = (focused and ni = row.focusIdx)
                if ni = row.focusIdx
                    cellX = ni * row.cellW
                    if cellX + 164 + tx > 1620 - 48 then tx = 1620 - 48 - (cellX + 164)
                    if cellX + tx < 117 then tx = 117 - cellX
                    if tx > 0 then tx = 0
                end if
            end for
            if row.inner <> invalid then row.inner.translation = [tx, 0]
        else if row.kind = "episodes"
            nd = row.nodes[0]
            if focused
                nd.bg.color = "0xFFFFFF1F"
            else
                nd.bg.color = "0x00000000"
            end if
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

sub pressFocused(row as object)
    if row.nodes.Count() = 0 then return
    nd = row.nodes[row.focusIdx]
    if row.id = "overviewrow"
        openPanel()
        return
    end if
    if row.id = "requestrow"
        requestWhole()
        return
    end if
    if row.id = "seasontabs"
        if nd.def.season <> m.openSeason then openSeason(nd.def.season)
        return
    end if
    if row.kind = "cards"
        it = nd.def.item
        if nd.def.id = "season"
            openSeason(it.seasonNumber)
        else if nd.def.id = "cast"
            if it.tmdbId > 0
                emitNavigate({ destination: "PersonDetail", id: iplIntStr(it.tmdbId), name: it.name })
            end if
        else if nd.def.id = "similar"
            dest = uoExtraDestination(it, m.baseUrl)
            emitNavigate(dest)
        end if
        return
    end if
    if row.kind = "episodes"
        requestEpisode(nd.def.season, nd.def.episode)
        return
    end if
end sub

sub requestWhole()
    if m.titleAA = invalid or m.requestBusy then return
    if uoDone(m.result) then return
    mode = uoModeFor(m.modes, m.top.kind)
    if mode = "none" then return
    t = m.titleAA
    m.requestBusy = true
    body = uoRequestBody(m.top.kind, val(m.top.tmdbId), t.title, t.hasYear, t.year, t.hasPoster, t.posterUrl, false, 0, false, 0, mode = "download")
    fireApi("request", "post", "/api/video/requests", body)
    buildRows()
end sub

sub requestEpisode(seasonNum as integer, episodeNum as integer)
    key = iplIntStr(seasonNum) + ":" + iplIntStr(episodeNum)
    ' a shown result sticks: pressing again does nothing
    if m.seasonResults.DoesExist(key) then return
    mode = uoModeFor(m.modes, "show")
    body = uoRequestBody("episode", val(m.top.tmdbId), m.titleAA.title, false, "", false, "", true, seasonNum, true, episodeNum, mode = "download")
    fireApi("requestep_" + iplIntStr(seasonNum) + "_" + iplIntStr(episodeNum), "post", "/api/video/requests", body)
end sub

sub openSeason(n as integer)
    m.openSeason = n
    m.seasonDetail = invalid
    m.seasonError = false
    buildRows()
    fireApi("season", "get", "/api/video/tmdb/show/" + m.top.tmdbId + "/season/" + iplIntStr(n), "")
end sub

sub closeSeason()
    m.openSeason = -999
    m.seasonDetail = invalid
    buildRows()
end sub

' "★ %.1f" (MetaLine): one decimal, always shown
function unVoteText(v as double) as string
    whole = int(v)
    frac = int((v - whole) * 10 + 0.5)
    if frac >= 10
        whole = whole + 1
        frac = 0
    end if
    return iplIntStr(whole) + "." + iplIntStr(frac)
end function

sub openPanel()
    t = m.titleAA
    if t = invalid then return
    m.panelTitle.text = t.title
    m.panelTagline.text = t.tagline
    m.panelBody.text = t.overview
    m.panelBody.wrap = true
    m.panelOpen = true
    m.panelGroup.visible = true
end sub

sub closePanel()
    m.panelOpen = false
    m.panelGroup.visible = false
end sub

' ------------------------------------------------------------ keys

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return true
    if m.panelOpen
        if key = "back" or key = "OK" then closePanel()
        return true
    end if
    if key = "back"
        if m.openSeason > -999
            closeSeason()
            return true
        end if
        return false
    end if
    if not m.started or m.titleAA = invalid then return true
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
