' UnownedScreen — a TMDB title that is not in the
' library.
' TRANSLATION (method rule, Dec 10, 2026): a translation
' of UnownedTitleScreen.kt (UnownedTitleScreen,
' TitleRequester, MetaLine, CastLine, SeasonsShelf,
' SeasonView, EpisodeRow, BackdropHero) and
' TvUnownedTitle.kt (TvUnownedTabs) at Android main
' ee39d5e6 (0.8.5); the parse + label rules live as the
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
' DIVERGENCE (ambient): Android extracts the backdrop's
' ambient colour and animates the canvas to it; Roku
' cannot read poster pixels back, so the port keeps
' Android's initial ambient (0x151326) throughout.
' DIVERGENCE (season view): Android's TV season view is
' a hero that follows the focused episode over a
' horizontal episode strip, with the episode request
' as a hero button under the strip; the port's season
' view is a vertical episode list whose rows carry
' the request word (its established shape). The list
' view's hero, shelves and actions translate the TV
' face directly.

sub init()
    m.canvasRect = m.top.findNode("canvasRect")
    m.bgGroup = m.top.findNode("bgGroup")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.loadingLabel = m.top.findNode("loadingLabel")
    m.panelGroup = m.top.findNode("panelGroup")
    m.askGroup = m.top.findNode("askGroup")
    m.panelRect = m.top.findNode("panelRect")
    m.panelTitle = m.top.findNode("panelTitle")
    m.panelTagline = m.top.findNode("panelTagline")
    m.panelBody = m.top.findNode("panelBody")
    m.clockGroup = m.top.findNode("clockGroup")
    m.theme = thDefaultTheme()
    m.ambient = "0x151326FF"
    if m.loadingLabel <> invalid
        m.loadingLabel.font = uiFont(14, "regular")
        m.loadingLabel.color = m.theme.text_soft
    end if
    if m.panelTitle <> invalid then m.panelTitle.font = uiFont(20, "bold")
    if m.panelTagline <> invalid
        m.panelTagline.font = uiFont(13, "regular")
        m.panelTagline.color = m.theme.text_soft
    end if
    if m.panelBody <> invalid
        m.panelBody.font = uiFont(14.5, "regular")
        m.panelBody.color = "0xFFFFFFE0"
    end if
    m.clockTimer = CreateObject("roSGNode", "Timer")
    m.clockTimer.duration = 15
    m.clockTimer.repeat = true
    m.clockTimer.observeField("fire", "onClockTimer")
    m.top.appendChild(m.clockTimer)
    resetUnownedState()
    unBuildClock()
    updateClock()
    m.clockTimer.control = "start"
end sub

sub onThemeData()
    td = m.top.themeData
    if td <> invalid and rkType(td) = "roAssociativeArray" and td.Count() > 0
        m.theme = td
        if m.canvasRect <> invalid then m.canvasRect.color = m.theme.bg
        if m.panelRect <> invalid then m.panelRect.color = m.theme.panel2
    end if
end sub

' The clock pill (TvDetailTopRightHud, DetailScreen's
' dtBuildClock): top-right, black 36%, a 1 dp white-12%
' ring, 13 sp SemiBold.
sub unBuildClock()
    while m.clockGroup.getChildCount() > 0
        m.clockGroup.removeChildIndex(0)
    end while
    m.clockLabel = uiLabel("", 0, 0, 10, 34, 13, "semibold", "0xFFFFFFFF", "center")
    w = uiTextWidth("12:00 AM", 13, "semibold") + 48
    g = uiGroup(1920 - 48 - w, 32)
    g.appendChild(uiRound(0, 0, w, 44, 22, "0x0000005C"))
    g.appendChild(uiRing(0, 0, w, 44, 22, 2, "0xFFFFFF1F"))
    m.clockLabel.translation = [0, 5]
    m.clockLabel.width = w
    g.appendChild(m.clockLabel)
    m.clockGroup.appendChild(g)
    m.clockPill = g
end sub

sub updateClock()
    dt = CreateObject("roDateTime")
    dt.ToLocalTime()
    h = dt.GetHours()
    ap = "AM"
    if h >= 12 then ap = "PM"
    h12 = h mod 12
    if h12 = 0 then h12 = 12
    mins = dt.GetMinutes()
    ms = iplIntStr(mins)
    if mins < 10 then ms = "0" + ms
    if m.clockLabel <> invalid then m.clockLabel.text = iplIntStr(h12) + ":" + ms + " " + ap
end sub

sub onClockTimer()
    updateClock()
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
    m.askOpen = false
    m.askGroup.visible = false
    m.askPick = "all" ' which seasons (uoSeasonChoices)
    m.askSaid = "" ' new episodes too: "" until the switch is touched, then "yes" or "no"
    m.askIdx = 0
    m.rows = []
    m.focusRowIdx = 0
    m.rowsScrollY = 0
    m.rowsBaseY = 56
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
    optShow = ""
    if m.top.kind = "show" then optShow = m.top.tmdbId
    fireApi("options", "get", uoOptionsPath(optShow), "")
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
        lab = unLabel(m.titleError, 156, 0, 1608, 40, 16, "regular", "0xFDA4AFFF")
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

function unLabel(text as string, x as integer, y as integer, w as integer, h as integer, sp as float, weight as string, color as string) as object
    return uiLabel(text, x, y, w, h, sp, weight, color, "left")
end function

' Greedy word-wrap line count at a uiTextWidth measure
' (DetailScreen's dtWrapCount).
function unWrapCount(text as string, sp as float, weight as string, w as integer) as integer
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

' The backdrop (TvUnownedTitle's BackdropHero, drawn
' the way DetailScreen's dtBuildBackdrop draws it):
' the picture at the top-right, 78% of the frame wide
' and 80% tall, under the spot gradients tinted with
' the ambient; the canvas itself is the ambient. The
' stack fades once the page scrolls (applyRowFocus).
sub buildBackdrop()
    while m.bgGroup.getChildCount() > 0
        m.bgGroup.removeChildIndex(0)
    end while
    m.backdropGroup = invalid
    t = m.titleAA
    if t = invalid then return
    url = uoBackdrop(t, m.baseUrl)
    if m.canvasRect <> invalid then m.canvasRect.color = m.ambient
    g = uiGroup(0, 0)
    if url <> ""
        bd = CreateObject("roSGNode", "Poster")
        bd.translation = [422, 0]
        bd.width = 1498
        bd.height = 864
        bd.loadDisplayMode = "scaleToFill"
        rkArt(bd, url)
        g.appendChild(bd)
    end if
    g.appendChild(uiGradient("grad_spot_h", 0, 0, 1920, 1080, m.ambient))
    g.appendChild(uiGradient("grad_spot_v_black", 0, 0, 1920, 1080, "0x000000FF"))
    g.appendChild(uiGradient("grad_spot_v_amb", 0, 0, 1920, 1080, m.ambient))
    m.bgGroup.appendChild(g)
    m.backdropGroup = g
end sub

' A TvHeroButton (TvDetailParts.kt, drawn the way
' DetailScreen's dtFillButtonsGroup draws it): a
' 68 px pill, r 32; rest — primary: Accent fill,
' white words, an AccentLight edge; active (the
' request landed): Accent at 32%, AccentLight words;
' plain: white-12% fill, white words. The icon is
' 34 px at 17 in, the label 12 sp Bold 10 in after
' it. Focus: white fill, ink words, an AccentLight
' 5 px ring, a 1.08 lift.
function unHeroButton(x as integer, y as integer, text as string, iconName as string, primary as boolean, active as boolean) as object
    w = 84 + uiTextWidth(text, 12, "bold")
    g = uiGroup(x, y)
    bgRest = "0xFFFFFF1F"
    fgRest = "0xFFFFFFFF"
    if primary
        bgRest = m.theme.accent
    else if active
        bgRest = thAlpha(m.theme.accent, "52")
        fgRest = m.theme.accent_light
    end if
    bg = uiRound(0, 0, w, 68, 32, bgRest)
    g.appendChild(bg)
    ringEdge = uiRing(0, 0, w, 68, 32, 2, thAlpha(m.theme.accent_light, "8C"))
    ringEdge.visible = primary
    g.appendChild(ringEdge)
    icon = uiIcon(iconName, 17, 17, 34, fgRest)
    g.appendChild(icon)
    lab = uiLabel(text, 61, 0, w - 61, 68, 12, "bold", fgRest, "left")
    g.appendChild(lab)
    ringFocus = uiRing(0, 0, w, 68, 32, 5, m.theme.accent_light)
    ringFocus.visible = false
    g.appendChild(ringFocus)
    return { group: g, bg: bg, ringEdge: ringEdge, ringFocus: ringFocus, icon: icon, label: lab, x: x, w: w, bgRest: bgRest, fgRest: fgRest, primary: primary, fxScale: 1.08, fxC: [int(w / 2), 34] }
end function

' A season tab (TvShowTabs' TvTabPill): the label
' 12.5 sp at h 12 dp v 5 dp padding; rest bare with
' white-66% Medium words; selected: white-16% fill,
' a 1 dp white-55% ring, white Bold words; focused:
' white fill, ink Bold words.
function unTabPill(x as integer, y as integer, text as string, selected as boolean) as object
    w = uiTextWidth(text, 12.5, "medium") + 48
    if selected then w = uiTextWidth(text, 12.5, "bold") + 48
    g = uiGroup(x, y)
    bg = uiRound(0, 0, w, 50, 25, "0x00000000")
    if selected then bg = uiRound(0, 0, w, 50, 25, "0xFFFFFF29")
    g.appendChild(bg)
    ring = uiRing(0, 0, w, 50, 25, 2, "0xFFFFFF8C")
    ring.visible = selected
    g.appendChild(ring)
    weight = "medium"
    fg = "0xFFFFFFA8"
    if selected
        weight = "bold"
        fg = "0xFFFFFFFF"
    end if
    lab = uiLabel(text, 0, 0, w, 50, 12.5, weight, fg, "center")
    g.appendChild(lab)
    return { group: g, bg: bg, ring: ring, label: lab, x: x, w: w, sel: selected, tab: true }
end function

' The corner badge (LibraryCornerBadge): a 21 dp
' disc at the art's top-right, 6 dp in — green with
' a white check when owned, amber with a dark plus
' when not; a 1.5 dp black-45% ring round it.
sub unCornerBadge(cell as object, artW as integer, owned as boolean)
    bx = artW - 12 - 42
    if owned
        cell.appendChild(uiRound(bx, 12, 42, 42, 21, "0x22C55EFF"))
        cell.appendChild(uiRing(bx, 12, 42, 42, 21, 3, "0x00000073"))
        cell.appendChild(uiIcon("check", bx + 8, 20, 26, "0xFFFFFFFF"))
    else
        cell.appendChild(uiRound(bx, 12, 42, 42, 21, "0xF59E0BFF"))
        cell.appendChild(uiRing(bx, 12, 42, 42, 21, 3, "0x00000073"))
        cell.appendChild(uiIcon("add", bx + 7, 19, 28, "0x14110AFF"))
    end if
end sub

sub buildListRows()
    buildBackdrop()
    t = m.titleAA
    y = 0
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    ' the hero column (TvUnownedTitle): at the detail
    ' gutter, children 10 dp apart — a 40 dp lead for
    ' movies, 10 dp for shows (their tabs row sits in
    ' the seasons shelf's place in this port)
    hy = 80
    if t.kind = "show" then hy = 20
    logo = ""
    if t.hasLogo then logo = hmTrim(t.logo)
    if logo <> ""
        lp = CreateObject("roSGNode", "Poster")
        lp.translation = [156, hy]
        lp.width = 960
        lp.height = 240
        lp.loadDisplayMode = "scaleToFit"
        rkArt(lp, hmResolveArtwork(m.baseUrl, logo))
        g.appendChild(lp)
        hy = hy + 240
    else
        lines = unWrapCount(t.title, 30, "extrabold", 1692)
        if lines > 2 then lines = 2
        if lines < 1 then lines = 1
        g.appendChild(uiParagraph(t.title, 156, hy, 1692, 30, 40, 2, "extrabold", "0xFFFFFFFF"))
        hy = hy + lines * 80
    end if
    hy = hy + 20
    ' the meta row: the meta line 13.5 sp SemiBold
    ' white-88%, the rating in warning gold, the
    ' content rating as a TvTinyTag
    meta = uoMetaLine(t)
    hasStar = t.hasRating and t.rating > 0
    hasTag = t.hasContentRating and t.contentRating <> ""
    if meta <> "" or hasStar or hasTag
        mx = 156
        if meta <> ""
            mw = uiTextWidth(meta, 13.5, "semibold")
            g.appendChild(unLabel(meta, mx, hy, mw + 4, 33, 13.5, "semibold", "0xFFFFFFE0"))
            mx = mx + mw + 20
        end if
        if hasStar
            starText = "★ " + unVoteText(t.rating)
            sw = uiTextWidth(starText, 13.5, "bold")
            g.appendChild(unLabel(starText, mx, hy, sw + 4, 33, 13.5, "bold", "0xFBBF24FF"))
            mx = mx + sw + 20
        end if
        if hasTag
            tagW = uiTextWidth(t.contentRating, 9.5, "bold") + 16
            g.appendChild(uiRound(mx, hy + 3, tagW, 27, 8, "0x00000099"))
            tagLab = uiLabel(t.contentRating, mx, hy + 3, tagW, 27, 9.5, "bold", "0xFFFFFFFF", "center")
            g.appendChild(tagLab)
        end if
        hy = hy + 33 + 20
    end if
    g.appendChild(unLabel("Not in your library", 156, hy, 1386, 31, 12.5, "semibold", m.theme.accent_light))
    hy = hy + 31
    m.rows.Push({ id: "hero", kind: "none", height: hy, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + hy
    ' the synopsis is its own focus stop (TvFocusable
    ' Synopsis): the text at 0.56 of the frame, 14/20 sp
    ' white-88%, in a box padded 6 dp by 4 dp whose
    ' fill rises to white-12% on focus; OK opens the
    ' full text panel
    if t.overview <> ""
        y = y + 20
        og = CreateObject("roSGNode", "Group")
        og.translation = [0, y]
        m.rowsGroup.appendChild(og)
        lines = unWrapCount(t.overview, 14, "regular", 1075)
        if lines > 3 then lines = 3
        if lines < 1 then lines = 1
        boxH = lines * 40 + 16
        bg = uiRound(150, 0, 1087, boxH, 16, "0x00000000")
        og.appendChild(bg)
        og.appendChild(uiParagraph(t.overview, 156, 8, 1075, 14, 20, 3, "regular", "0xFFFFFFE0"))
        nd = { group: og, bg: bg, def: { id: "overview" } }
        m.rows.Push({ id: "overviewrow", kind: "synopsis", height: boxH, group: og, inner: og, nodes: [nd], items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + boxH
    end if
    ' the cast line rides after the synopsis (Android's
    ' order): the top four names, 12.5 sp white-55%
    castLine = uoCastLine(t.cast)
    if castLine <> ""
        y = y + 20
        cg2 = CreateObject("roSGNode", "Group")
        cg2.translation = [0, y]
        m.rowsGroup.appendChild(cg2)
        cg2.appendChild(unLabel(castLine, 156, 0, 1608, 31, 12.5, "regular", "0xFFFFFF8C"))
        m.rows.Push({ id: "castline", kind: "none", height: 31, group: cg2, inner: cg2, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 31
    end if
    ' the request action (a 2 dp spacer's worth of air
    ' past the hero column's 10 dp rhythm)
    y = y + 24
    y = addRequestRow(y, "whole")
    ' seasons shelf (shows)
    if t.kind = "show"
        shelfSeasons = []
        for each s in t.seasons
            if s.episodeTotal > 0 then shelfSeasons.Push(s)
        end for
        if shelfSeasons.Count() > 0
            y = y + 44
            y = addRailHeading(y, uoSeasonsHeading(shelfSeasons), "")
            y = addCardRow(y, "seasons", shelfSeasons, "season")
        end if
    end if
    if t.cast.Count() > 0
        y = y + 44
        y = addRailHeading(y, "Cast", "")
        castItems = []
        for ci = 0 to t.cast.Count() - 1
            if ci >= 24 then exit for
            castItems.Push(t.cast[ci])
        end for
        y = addCardRow(y, "cast", castItems, "cast")
    end if
    similar = uoSimilarMerged(t)
    if similar.Count() > 0
        y = y + 44
        y = addRailHeading(y, "More Like This", "Recommended & similar")
        y = addCardRow(y, "similar", similar, "similar")
    end if
    m.rowsTotalH = y + 600
end sub

' TvSeasonsShelf's heading words: the numbered
' seasons counted, specials named apart.
function uoSeasonsHeading(seasons as object) as string
    numbered = 0
    specials = false
    for each s in seasons
        if s.seasonNumber > 0 then numbered = numbered + 1
        if s.seasonNumber = 0 then specials = true
    end for
    if numbered = 0 then return "Specials"
    word = "Seasons"
    if numbered = 1 then word = "Season"
    h = iplIntStr(numbered) + " " + word
    if specials then h = h + " + Specials"
    return h
end function

function addRequestRow(y as integer, which as string) as integer
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    nodes = []
    kindFor = m.top.kind
    lbl = uoLabel(m.result, m.requestBusy, m.modes, kindFor)
    done = uoDone(m.result)
    ' mode() reads "ask" while the modes are unloaded, so
    ' the action is live before the options answer lands
    canAsk = uoModeFor(m.modes, kindFor) <> "none"
    iconName = "download"
    if done then iconName = "check"
    pill = unHeroButton(156, 0, lbl, iconName, canAsk and not done, done)
    g.appendChild(pill.group)
    pill.def = { id: "request" }
    nodes.Push(pill)
    m.rows.Push({ id: "requestrow", kind: "pills", height: 68, group: g, inner: g, nodes: nodes, items: [], focusIdx: 0, top: y, cellW: 0 })
    return y + 68
end function

' A shelf heading (TvSectionTitle): 17 sp Bold at
' the gutter, with the note ("· …", 12.5 sp white-55%)
' 8 dp after the title when there is one.
function addRailHeading(y as integer, text as string, note as string) as integer
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    tw = uiTextWidth(text, 17, "bold")
    g.appendChild(unLabel(text, 156, 0, tw + 4, 41, 17, "bold", "0xFFFFFFFF"))
    if note <> ""
        g.appendChild(unLabel("· " + note, 156 + tw + 16, 4, 800, 31, 12.5, "regular", "0xFFFFFF8C"))
    end if
    m.rows.Push({ id: "head" + text, kind: "none", height: 41, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
    return y + 41
end function

' One shelf of cards. Flavours (the Android shelves
' they translate):
'  season — TvSeasonsShelf: a 118 dp poster column,
'    the art r 10 dp on Panel2, focus a 2.5 dp white
'    border on the art + a 1.05 lift; the season
'    label 12.5 sp SemiBold centred under it, the
'    episode count 11 sp white-55% under that.
'  cast — TvDetailCastShelf: a 104 dp column, the
'    photo an 86 dp circle (white-8% fill, 1 dp
'    white-16% ring; focus: a 2.5 dp white ring +
'    a 1.06 lift), the name 12.5 sp Bold centred,
'    the character 11 sp white-62% under it.
'  similar — TvDetailExtraTitlesShelf: a 126 dp
'    poster column, the art r 11 dp on Panel2 with
'    a 1 dp white-10% border (focus: 2.5 dp white +
'    a 1.06 lift), unowned art at 0.65 alpha, the
'    corner badge, the title 12 sp SemiBold under
'    it (white owned, white-72% not).
function addCardRow(y as integer, rowId as string, items as object, flavor as string) as integer
    gap = 20
    if flavor = "cast" then gap = 24
    y = y + gap
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    clip = CreateObject("roSGNode", "Group")
    clip.translation = [0, -12]
    g.appendChild(clip)
    inner = CreateObject("roSGNode", "Group")
    inner.translation = [0, 12]
    clip.appendChild(inner)
    nodes = []
    cellW = 236
    rowH = 428
    if flavor = "cast"
        cellW = 208
        rowH = 244
    else if flavor = "similar"
        cellW = 252
        rowH = 416
    end if
    clip.clippingRect = [0, 0, 1920, rowH + 24]
    x = 156
    for ci = 0 to items.Count() - 1
        it = items[ci]
        cell = CreateObject("roSGNode", "Group")
        cell.translation = [x, 0]
        inner.appendChild(cell)
        nd = invalid
        if flavor = "season"
            art = it.posterUrl
            if art = "" then art = m.titleAA.posterUrl
            nd = unSeasonCard(cell, it, hmResolveArtwork(m.baseUrl, art))
        else if flavor = "cast"
            nd = unCastCard(cell, it, hmResolveArtwork(m.baseUrl, it.photoUrl))
        else
            nd = unSimilarCard(cell, it, hmResolveArtwork(m.baseUrl, it.poster))
        end if
        nd.def = { id: flavor, item: it }
        nd.x = x
        nodes.Push(nd)
        x = x + cellW + 28
    end for
    m.rows.Push({ id: rowId, kind: "cards", height: rowH, group: g, inner: inner, nodes: nodes, items: items, focusIdx: 0, top: y, cellW: cellW })
    return y + rowH
end function

function unSeasonCard(cell as object, it as object, artUrl as string) as object
    art = uiArt(artUrl, 0, 0, 236, 354, 20, m.theme.panel2)
    cell.appendChild(art.group)
    ringFocus = uiRing(0, 0, 236, 354, 20, 5, "0xFFFFFFFF")
    ringFocus.visible = false
    cell.appendChild(ringFocus)
    titleLab = unLabel(uoShelfSeasonTitle(it), 0, 362, 236, 31, 12.5, "semibold", "0xFFFFFFFF")
    titleLab.horizAlign = "center"
    cell.appendChild(titleLab)
    countLab = unLabel(iplIntStr(it.episodeTotal) + " " + uoEpisodeWordPlural(it.episodeTotal), 0, 401, 236, 27, 11, "regular", "0xFFFFFF8C")
    countLab.horizAlign = "center"
    cell.appendChild(countLab)
    return { group: cell, ring: ringFocus, fxScale: 1.05, fxC: [118, 177] }
end function

' "Episode" / "Episodes" (TvSeasonsShelf's countWord)
function uoEpisodeWordPlural(n as integer) as string
    if n = 1 then return "Episode"
    return "Episodes"
end function

function unCastCard(cell as object, it as object, artUrl as string) as object
    art = uiArt(artUrl, 18, 0, 172, 172, 86, "0xFFFFFF14")
    cell.appendChild(art.group)
    if artUrl = ""
        cell.appendChild(uiIcon("person", 56, 38, 96, m.theme.text_secondary))
    end if
    ringRest = uiRing(18, 0, 172, 172, 86, 2, "0xFFFFFF29")
    cell.appendChild(ringRest)
    ringFocus = uiRing(18, 0, 172, 172, 86, 5, "0xFFFFFFFF")
    ringFocus.visible = false
    cell.appendChild(ringFocus)
    nameLab = unLabel(it.name, 0, 186, 208, 31, 12.5, "bold", "0xFFFFFFFF")
    nameLab.horizAlign = "center"
    cell.appendChild(nameLab)
    if it.character <> ""
        charLab = unLabel(it.character, 0, 217, 208, 27, 11, "regular", "0xFFFFFF9E")
        charLab.horizAlign = "center"
        cell.appendChild(charLab)
    end if
    return { group: cell, ring: ringFocus, ringRest: ringRest, fxScale: 1.06, fxC: [104, 100] }
end function

function unSimilarCard(cell as object, it as object, artUrl as string) as object
    owned = it.hasLibraryId
    art = uiArt(artUrl, 0, 0, 252, 376, 22, m.theme.panel2)
    if not owned then art.group.opacity = 0.65
    cell.appendChild(art.group)
    ringRest = uiRing(0, 0, 252, 376, 22, 2, "0xFFFFFF1A")
    cell.appendChild(ringRest)
    ringFocus = uiRing(0, 0, 252, 376, 22, 5, "0xFFFFFFFF")
    ringFocus.visible = false
    cell.appendChild(ringFocus)
    unCornerBadge(cell, 252, owned)
    tc = "0xFFFFFFB8"
    if owned then tc = "0xFFFFFFFF"
    cell.appendChild(unLabel(it.title, 0, 386, 252, 30, 12, "semibold", tc))
    return { group: cell, ring: ringFocus, ringRest: ringRest, fxScale: 1.06, fxC: [126, 188] }
end function

sub buildSeasonRows()
    buildBackdrop()
    t = m.titleAA
    y = 0
    ' the season tabs ride first (TvShowTabs above the
    ' season view — see the header divergence for the
    ' port's fold)
    tg = CreateObject("roSGNode", "Group")
    tg.translation = [0, y]
    m.rowsGroup.appendChild(tg)
    inner = CreateObject("roSGNode", "Group")
    tg.appendChild(inner)
    nodes = []
    bx = 156
    for each s in t.seasons
        if s.episodeTotal > 0
            pill = unTabPill(bx, 0, uoShelfSeasonTitle(s), s.seasonNumber = m.openSeason)
            inner.appendChild(pill.group)
            pill.def = { id: "tab", season: s.seasonNumber }
            nodes.Push(pill)
            bx = bx + pill.w + 16
        end if
    end for
    m.rows.Push({ id: "seasontabs", kind: "pills", height: 50, group: tg, inner: inner, nodes: nodes, items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 50 + 28
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    g.appendChild(unLabel(t.title + " · " + uoSeasonDetailTitle(m.openSeason), 156, 0, 1608, 58, 24, "extrabold", "0xFFFFFFFF"))
    m.rows.Push({ id: "seasonhead", kind: "none", height: 58, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 58 + 28
    ' the whole-show request rides in the season view too
    y = addRequestRow(y, "whole")
    y = y + 28
    if m.seasonError
        eg = CreateObject("roSGNode", "Group")
        eg.translation = [0, y]
        m.rowsGroup.appendChild(eg)
        eg.appendChild(unLabel("Couldn't load this season.", 156, 0, 1386, 34, 14, "regular", "0xFDA4AFFF"))
        m.rows.Push({ id: "seasonerror", kind: "none", height: 40, group: eg, inner: eg, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 40
    else if m.seasonDetail = invalid
        lg = CreateObject("roSGNode", "Group")
        lg.translation = [0, y]
        m.rowsGroup.appendChild(lg)
        lg.appendChild(unLabel("Loading…", 156, 0, 1386, 34, 14, "regular", m.theme.text_soft))
        m.rows.Push({ id: "seasonloading", kind: "none", height: 40, group: lg, inner: lg, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 40
    else
        for each ep in m.seasonDetail.episodes
            y = addEpisodeRow(y, ep)
        end for
    end if
    m.rowsTotalH = y + 600
end sub

' One episode row (the port's list form of the season
' strip — see the header divergence): the still
' 160x90 dp at r 8 dp with its "E<n>" corner tag,
' the title 15 sp SemiBold, the air date + runtime
' 12.5 sp TextSecondary, the overview two lines of
' 12.5/17 sp TextSoft, and the request word at the
' right in AccentLight. Focus is the universal TV
' indication: the AccentLight-14% + white-10% wash
' and the white-88% rim.
function addEpisodeRow(y as integer, ep as object) as integer
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    wash = CreateObject("roSGNode", "Group")
    wash.visible = false
    wash.appendChild(uiRound(150, 0, 1692, 204, 24, thAlpha(m.theme.accent_light, "24")))
    wash.appendChild(uiRound(150, 0, 1692, 204, 24, "0xFFFFFF1A"))
    wash.appendChild(uiRing(152, 2, 1688, 200, 24, 4, "0xFFFFFFE0"))
    g.appendChild(wash)
    stillUrl = hmResolveArtwork(m.baseUrl, ep.stillUrl)
    art = uiArt(stillUrl, 156, 12, 320, 180, 16, m.theme.card)
    g.appendChild(art.group)
    tagText = "E" + iplIntStr(ep.episodeNumber)
    tagW = uiTextWidth(tagText, 9.5, "bold") + 16
    g.appendChild(uiRound(168, 24, tagW, 27, 8, "0x00000099"))
    tagLab = uiLabel(tagText, 168, 24, tagW, 27, 9.5, "bold", "0xFFFFFFFF", "center")
    g.appendChild(tagLab)
    g.appendChild(unLabel(ep.title, 500, 22, 1000, 36, 15, "semibold", "0xFFFFFFFF"))
    metaParts = []
    if ep.airDate <> "" then metaParts.Push(ep.airDate)
    if ep.runtimeMinutes > 0 then metaParts.Push(iplIntStr(ep.runtimeMinutes) + "m")
    metaText = ""
    for pi = 0 to metaParts.Count() - 1
        if pi > 0 then metaText = metaText + " · "
        metaText = metaText + metaParts[pi]
    end for
    if metaText <> "" then g.appendChild(unLabel(metaText, 500, 62, 1000, 31, 12.5, "regular", m.theme.text_secondary))
    if ep.overview <> ""
        g.appendChild(uiParagraph(ep.overview, 500, 98, 1000, 12.5, 17, 2, "regular", m.theme.text_soft))
    end if
    epRes = invalid
    epKey = iplIntStr(m.openSeason) + ":" + iplIntStr(ep.episodeNumber)
    if m.seasonResults.DoesExist(epKey) then epRes = m.seasonResults[epKey]
    word = uoEpisodeWord(epRes, uoModeFor(m.modes, "show"))
    wl = unLabel(word, 1400, 22, 364, 34, 13, "semibold", m.theme.accent_light)
    wl.horizAlign = "right"
    g.appendChild(wl)
    node = { group: g, wash: wash, def: { id: "episode", season: m.openSeason, episode: ep.episodeNumber } }
    m.rows.Push({ id: "ep" + iplIntStr(m.openSeason) + ":" + iplIntStr(ep.episodeNumber), kind: "episodes", height: 204, group: g, inner: g, nodes: [node], items: [], focusIdx: 0, top: y, cellW: 0 })
    return y + 204 + 8
end function

' ------------------------------------------------------------ focus

' A TvHeroButton's states (unHeroButton): focused =
' white fill, ink words, the AccentLight ring, the
' lift; rest = the button's own fill and words with
' its edge when primary.
sub unPaintHeroButton(nd as object, isFocus as boolean)
    if isFocus
        uiTint(nd.bg, "0xFFFFFFFF")
        nd.label.color = m.theme.ink
        uiTint(nd.icon, m.theme.ink)
        nd.ringEdge.visible = false
        nd.ringFocus.visible = true
        nd.group.scale = nd.fxScale
        nd.group.scaleRotateCenter = nd.fxC
    else
        uiTint(nd.bg, nd.bgRest)
        nd.label.color = nd.fgRest
        uiTint(nd.icon, nd.fgRest)
        nd.ringEdge.visible = nd.primary
        nd.ringFocus.visible = false
        nd.group.scale = 1.0
    end if
end sub

' A season tab's states (unTabPill): focused = white
' fill, ink Bold words; selected = white-16% fill,
' white-55% ring, white Bold words; rest = bare,
' white-66% Medium words.
sub unPaintTab(nd as object, isFocus as boolean)
    if isFocus
        uiTint(nd.bg, "0xFFFFFFFF")
        nd.ring.visible = false
        nd.label.color = m.theme.ink
        nd.label.font = uiFont(12.5, "bold")
    else if nd.sel
        uiTint(nd.bg, "0xFFFFFF29")
        nd.ring.visible = true
        nd.label.color = "0xFFFFFFFF"
        nd.label.font = uiFont(12.5, "bold")
    else
        uiTint(nd.bg, "0x00000000")
        nd.ring.visible = false
        nd.label.color = "0xFFFFFFA8"
        nd.label.font = uiFont(12.5, "medium")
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
                isFocus = focused and ni = row.focusIdx
                if nd.DoesExist("tab") and nd.tab
                    unPaintTab(nd, isFocus)
                else
                    unPaintHeroButton(nd, isFocus)
                end if
                if ni = row.focusIdx
                    if nd.x + nd.w + tx > 1872 then tx = 1872 - (nd.x + nd.w)
                    if nd.x + tx < 150 then tx = 150 - nd.x
                    if tx > 0 then tx = 0
                end if
            end for
            if row.inner <> invalid then row.inner.translation = [tx, 0]
        else if row.kind = "synopsis"
            nd = row.nodes[0]
            if focused
                uiTint(nd.bg, "0xFFFFFF1F")
            else
                uiTint(nd.bg, "0x00000000")
            end if
        else if row.kind = "cards"
            tx = 0
            for ni = 0 to row.nodes.Count() - 1
                nd = row.nodes[ni]
                isFocus = focused and ni = row.focusIdx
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
                if ni = row.focusIdx
                    if nd.x + tx < 150 then tx = 150 - nd.x
                    if nd.x + row.cellW + tx > 1872 then tx = 1872 - (nd.x + row.cellW)
                    if tx > 0 then tx = 0
                end if
            end for
            if row.inner <> invalid then row.inner.translation = [tx, 12]
        else if row.kind = "episodes"
            nd = row.nodes[0]
            nd.wash.visible = focused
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
    ' the backdrop fades out once the page has
    ' scrolled past it (DetailScreen's rule)
    if m.backdropGroup <> invalid
        if m.rowsScrollY > 280 then m.backdropGroup.opacity = 0.22 else m.backdropGroup.opacity = 1.0
    end if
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
        if m.top.kind = "show" then openAsk() else requestWhole()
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
    if m.top.kind = "show" then body = uoWithSeasons(body, m.askPick, m.askSaid, mayFollow())
    fireApi("request", "post", "/api/video/requests", body)
    buildRows()
end sub

function mayFollow() as boolean
    if m.modes = invalid then return false
    return m.modes.follow = true
end function

' which seasons, before a show is asked for. the button has the focus:
' OK twice asks for all of it, like it did before there was a choice
sub openAsk()
    if m.titleAA = invalid or m.requestBusy or uoDone(m.result) then return
    if uoModeFor(m.modes, "show") = "none" then return
    m.askIdx = uoAskRows(m.askPick, mayFollow()).Count() - 1
    m.askOpen = true
    paintAsk()
    m.askGroup.visible = true
end sub

sub closeAsk()
    m.askOpen = false
    m.askGroup.visible = false
end sub

sub paintAsk()
    g = m.askGroup
    while g.getChildCount() > 0
        g.removeChildIndex(0)
    end while
    g.appendChild(uiRect(0, 0, 1920, 1080, "0x000000B3"))
    g.appendChild(uiRect(1160, 0, 760, 1080, "0x131520FF"))
    g.appendChild(uiLabel("Which seasons?", 1216, 72, 648, 56, 22, "extrabold", "0xFFFFFFFF", "left"))
    g.appendChild(uiLabel(m.titleAA.title, 1216, 130, 648, 40, 14, "regular", "0xFFFFFF9E", "left"))
    names = {}
    for each c in uoSeasonChoices()
        names[c.id] = c
    end for
    rows = uoAskRows(m.askPick, mayFollow())
    if m.askIdx > rows.Count() - 1 then m.askIdx = rows.Count() - 1
    y = 200
    for i = 0 to rows.Count() - 1
        id = rows[i]
        here = i = m.askIdx
        if id = "go"
            word = "Request show"
            if uoModeFor(m.modes, "show") = "download" then word = "Get show"
            y = y + 20
            g.appendChild(uiRound(1216, y, 648, 80, 24, m.theme.accent))
            g.appendChild(uiLabel(word, 1216, y, 648, 80, 15, "bold", "0xFFFFFFFF", "center"))
            if here then g.appendChild(uiRing(1208, y - 8, 664, 96, 32, 4, "0xFFFFFFFF"))
        else
            on = false
            if id = "follow"
                name = "New episodes too"
                hint = "As they come out, later seasons included"
                on = uoAskFollows(m.askPick, m.askSaid)
            else
                name = names[id].name
                hint = names[id].hint
                on = id = m.askPick
            end if
            fill = "0xFFFFFF0A"
            if on and id <> "follow" then fill = thAlpha(m.theme.accent, "2E")
            g.appendChild(uiRound(1216, y, 648, 104, 24, fill))
            g.appendChild(uiLabel(name, 1244, y + 16, 500, 40, 15, "semibold", "0xFFFFFFFF", "left"))
            g.appendChild(uiLabel(hint, 1244, y + 56, 540, 32, 12, "regular", "0xFFFFFF9E", "left"))
            if id = "follow"
                track = "0xFFFFFF29"
                knob = 1764
                if on
                    track = m.theme.accent
                    knob = 1796
                end if
                g.appendChild(uiRound(1760, y + 32, 76, 40, 20, track))
                g.appendChild(uiRound(knob + 2, y + 36, 32, 32, 16, "0xFFFFFFFF"))
            else if on
                g.appendChild(uiIcon("check", 1796, y + 32, 40, m.theme.accent_light))
            end if
            if here then g.appendChild(uiRing(1216, y, 648, 104, 24, 4, "0xFFFFFFFF"))
            y = y + 116
        end if
    end for
end sub

sub pressAsk()
    rows = uoAskRows(m.askPick, mayFollow())
    id = rows[m.askIdx]
    if id = "go"
        closeAsk()
        requestWhole()
        return
    end if
    if id = "follow"
        if uoAskFollows(m.askPick, m.askSaid) then m.askSaid = "no" else m.askSaid = "yes"
    else
        m.askPick = id
    end if
    paintAsk()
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
    rkPageKey(key, press)
    if not press then return true
    if m.askOpen
        if key = "back"
            closeAsk()
        else if key = "OK"
            pressAsk()
        else if key = "down" or key = "up"
            last = uoAskRows(m.askPick, mayFollow()).Count() - 1
            at = m.askIdx + 1
            if key = "up" then at = m.askIdx - 1
            if at >= 0 and at <= last
                m.askIdx = at
                paintAsk()
            end if
        end if
        return true
    end if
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
