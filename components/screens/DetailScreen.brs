' DetailScreen — a movie's / a show's detail page.
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of TvCinemaDetailScreens.kt
' (TvCinemaMovieDetail, TvCinemaShowDetail) +
' TvShowSeasonView.kt (the season view) + the wrappers in
' MoviesAndTvScreens.kt, at Android main dece11d (0.8.4).
' Parsing and the presentation rules live in
' source/player/videologic.brs as pure functions; this file
' owns load orchestration, rendering and focus.
'
' Endpoints (PlayerApiClient): GET /api/video/detail/
' movie/{id} or .../show/{id}; GET /api/player/watchlist;
' PUT /api/player/watchlist; DELETE /api/player/watchlist
' ?item_type=&item_id=; POST /api/player/watched;
' GET /api/player/progress?item_type=&item_id=.
'
' The play action hands the shell Android's ActivePlayable
' payload plus its startIntent (playRequest) — the player
' itself is a later milestone; the shell logs the hand-off
' (TODO(milestone: player)).
'
' DIVERGENCE (marked): the overview is rendered as wrapped
' text, not a focus stop opening Android's full-text panel.
' DIVERGENCE: sections after cast on Android (server
' reviews, TMDB reviews, trailers/extras, discovery rails,
' franchise, similar) belong to other subsystems and are
' not built; cast is the last row, as it is the last
' in-scope row on Android too.
' DIVERGENCE: the season view's unowned-episode request
' button (the video-request subsystem) is not built; an
' unowned episode shows its state tag and its button row
' is empty — activation is a marked no-op
' (TODO(milestone: video requests)).
' DIVERGENCE: the hero/sections pin-and-scroll split
' follows Home's Roku shape (hero pinned, rows scrolling
' beneath) where Android scrolls the whole page; the
' layout, words and focus order are Android's.
' NOTE (the highlight's two shapes): the New Episodes
' click hands over an episode NUMBER, and Android's
' ShowDetail wrapper converts it to an episode ID through
' the initial season (MoviesAndTvScreens.kt) before the
' detail composable matches on IDs — the highlight works.
' The port mirrors the wrapper: the number rides the
' highlightEpisodeNumber field and is converted here once
' the show loads (vdHighlightEpisodeIdFromNumber).
' EpisodeDetail carries a real ID in highlightEpisodeId,
' which wins when both are set, as in the wrapper.

sub init()
    m.canvasRect = m.top.findNode("canvasRect")
    m.bgGroup = m.top.findNode("bgGroup")
    m.heroGroup = m.top.findNode("heroGroup")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.errorGroup = m.top.findNode("errorGroup")
    m.errorLabel = m.top.findNode("errorLabel")
    m.clockLabel = m.top.findNode("clockLabel")
    m.theme = thDefaultTheme()
    m.clockTimer = CreateObject("roSGNode", "Timer")
    m.clockTimer.duration = 15
    m.clockTimer.repeat = true
    m.clockTimer.observeField("fire", "onClockTimer")
    m.top.appendChild(m.clockTimer)
    resetDetailState()
    updateClock()
    m.clockTimer.control = "start"
end sub

sub onThemeData()
    td = m.top.themeData
    if td <> invalid and rkType(td) = "roAssociativeArray" and td.Count() > 0
        m.theme = td
        if m.canvasRect <> invalid then m.canvasRect.color = m.theme.bg
    end if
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

sub resetDetailState()
    m.loaded = false
    m.loadError = false
    m.revoked = false
    m.baseUrl = ""
    m.detail = invalid
    m.inWatchlist = false
    m.movieWatched = false
    m.overrides = {}
    m.progressCache = {}
    m.progressInFlight = ""
    m.heroResumeMs = 0&
    m.view = "show"
    m.seasonTab = -1
    m.rows = []
    m.focusRowIdx = 0
    m.rowsScrollY = 0
    m.rowsBaseY = 500
    m.rowsTotalH = 0
    m.focusEpId = 0
    m.epResumeMs = 0&
    m.attempt = 0
end sub

' ------------------------------------------------------------ load

sub startDetail()
    m.attempt = m.attempt + 1
    keepAttempt = m.attempt
    resetDetailState()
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
    m.errorGroup.visible = false
    kind = m.top.kind
    fireApi("detail", "get", "/api/video/detail/" + kind + "/" + m.top.itemId, "")
    fireApi("watchlist", "get", "/api/player/watchlist", "")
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
    ' the load attempt that fired this task; a retry bumps
    ' m.attempt, and results stamped with an older attempt
    ' are dropped in onApiOutcomeField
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
    ' a result from before the latest startDetail (a retry
    ' while the first attempt's calls were still in flight)
    ' belongs to a load the screen has already replaced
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
    if tag = "detail"
        if outcome = "success" and data <> invalid
            if m.top.kind = "movie"
                m.detail = vdParseMovieDetail(data)
            else
                m.detail = vdParseShowDetail(data)
            end if
            if m.detail = invalid
                showLoadError()
                return
            end if
            m.movieWatched = m.detail.watched
            onDetailLanded()
        else
            showLoadError()
        end if
        return
    end if
    if tag = "watchlist"
        if outcome = "success" and data <> invalid
            items = hmParseWatchlistItems(data)
            m.inWatchlist = false
            for each it in items
                if it.itemType = m.top.kind and it.itemId = m.top.itemId then m.inWatchlist = true
            end for
            if m.loaded then buildRows()
        end if
        return
    end if
    if tag = "watchlistToggle"
        ' Android flips the local state once the call
        ' completes, whatever it returned.
        if outcome <> "unauthorized"
            m.inWatchlist = not m.inWatchlist
            buildRows()
        end if
        return
    end if
    if tag = "progress"
        key = m.progressInFlight
        m.progressInFlight = ""
        if key <> ""
            ' rememberResumePoint's landing (ResumeControls):
            ' a successful fetch resolves through the row, or
            ' through the fallback when there is no row; a
            ' FAILED fetch reads 0 — Android's failure branch
            ' is the offline downloads store, which Roku does
            ' not have, so nothing replaces the 0.
            fetched = (outcome = "success" and data <> invalid)
            prog = { has: false, positionSeconds: 0.0, finished: false }
            if fetched then prog = vdParseProgress(data)
            parts = key.Split(":")
            if m.top.kind = "movie"
                m.heroResumeMs = 0&
                if fetched then m.heroResumeMs = vdResumeFromProgress(prog, 0&)
                m.progressCache[key] = m.heroResumeMs
            else
                ep = focusedEpisode()
                hero = heroEpisode()
                if hero <> invalid and parts.Count() = 2 and parts[1] = hero.episode.idStr
                    m.heroResumeMs = 0&
                    if fetched then m.heroResumeMs = vdResumeFromProgress(prog, vdHeroFallbackMs(m.detail, hero.seasonNumber, hero.episode))
                    m.progressCache[key] = m.heroResumeMs
                end if
                if ep <> invalid and parts.Count() = 2 and parts[1] = ep.idStr
                    m.epResumeMs = 0&
                    if fetched then m.epResumeMs = vdResumeFromProgress(prog, seasonEpFallback(ep))
                    m.progressCache[key] = m.epResumeMs
                end if
            end if
            buildRows()
            if m.view = "season"
                buildHero()
                ensureEpProgress()
            end if
        end if
        return
    end if
end sub

' The season view's focused-episode progress, fetched
' once the in-flight slot frees up.
sub ensureEpProgress()
    if m.view <> "season" then return
    ep = focusedEpisode()
    if ep = invalid or not ep.owned then return
    if m.progressCache.DoesExist("episode:" + ep.idStr) then return
    fetchProgress("episode", ep.idStr)
end sub

sub showLoadError()
    m.loadError = true
    m.loadingGroup.visible = false
    word = "movie"
    if m.top.kind = "show" then word = "show"
    m.errorLabel.text = "Couldn't load this " + word
    m.errorGroup.visible = true
end sub

' The highlight as an episode ID: the explicit ID when
' one was carried, else the wrapper's conversion of the
' episode NUMBER through the initial season (needs the
' loaded show). 0 for none.
function effectiveHighlightId() as integer
    if m.top.highlightEpisodeId <> 0 then return m.top.highlightEpisodeId
    if m.top.highlightEpisodeNumber <> 0 and m.detail <> invalid
        return vdHighlightEpisodeIdFromNumber(m.detail, m.top.initialSeason, m.top.highlightEpisodeNumber)
    end if
    return 0
end function

sub onDetailLanded()
    m.loaded = true
    m.loadingGroup.visible = false
    if m.top.kind = "show"
        ' the opening view: the highlight's season when the
        ' highlight names an episode in it, else the initial
        ' season when valid, else the show view
        m.view = "show"
        m.seasonTab = -1
        hl = effectiveHighlightId()
        if hl <> 0
            for each s in m.detail.seasons
                for each ep in s.episodes
                    if ep.id = hl then m.seasonTab = s.seasonNumber
                end for
            end for
        end if
        if m.seasonTab < 0 and m.top.initialSeason >= 0
            for each s in m.detail.seasons
                if s.seasonNumber = m.top.initialSeason then m.seasonTab = s.seasonNumber
            end for
        end if
        if m.seasonTab >= 0
            m.view = "season"
            enterSeason(m.seasonTab, false)
            return
        end if
    end if
    buildBackdrop()
    buildHero()
    buildRows()
    startHeroProgress()
end sub

' The hero resume point: fetched for the movie, or for
' the show's hero episode (rememberResumePoint).
sub startHeroProgress()
    if m.top.kind = "movie"
        fetchProgress("movie", m.top.itemId)
    else
        hero = heroEpisode()
        if hero <> invalid
            m.heroResumeMs = vdResumePointMs(vdHeroFallbackMs(m.detail, hero.seasonNumber, hero.episode), false)
            fetchProgress("episode", hero.episode.idStr)
        end if
    end if
end sub

sub fetchProgress(itemType as string, itemId as string)
    key = itemType + ":" + itemId
    if m.progressCache.DoesExist(key)
        cached = m.progressCache[key]
        if itemType = "movie" or itemId = heroEpisodeIdStr() then m.heroResumeMs = cached
        ep = focusedEpisode()
        if ep <> invalid and itemId = ep.idStr then m.epResumeMs = cached
        return
    end if
    if m.progressInFlight <> "" then return
    m.progressInFlight = key
    fireApi("progress", "get", "/api/player/progress?item_type=" + itemType + "&item_id=" + itemId, "")
end sub

function heroEpisodeIdStr() as string
    hero = heroEpisode()
    if hero = invalid then return ""
    return hero.episode.idStr
end function

' The show hero's playable: {seasonNumber, episode} from
' vdFirstPlayable, or invalid when nothing is owned.
function heroEpisode() as object
    if m.detail = invalid or m.top.kind <> "show" then return invalid
    return vdFirstPlayable(m.detail)
end function

' The season view's focused episode + its season.
function focusedEpisode() as object
    if m.detail = invalid then return invalid
    s = currentSeason()
    if s = invalid then return invalid
    for each ep in s.episodes
        if ep.id = m.focusEpId then return ep
    end for
    return invalid
end function

function currentSeason() as object
    if m.detail = invalid then return invalid
    for each s in m.detail.seasons
        if s.seasonNumber = m.seasonTab then return s
    end for
    return invalid
end function

' The season view's resume fallback for an episode: the
' nextUp offset when the server's resume pick names it.
function seasonEpFallback(ep as object) as longinteger
    s = currentSeason()
    if s = invalid then return 0&
    return vdNextUpOffsetMs(m.detail, s.seasonNumber, ep)
end function

' ------------------------------------------------------------ backdrop + hero

sub buildBackdrop()
    while m.bgGroup.getChildCount() > 0
        m.bgGroup.removeChildIndex(0)
    end while
    d = m.detail
    url = ""
    if d.hasBackdrop
        if m.top.kind = "movie" then url = hmMovieBackdropW(m.baseUrl, d.id, 1920) else url = hmShowBackdropW(m.baseUrl, d.id, 1920)
    else
        if m.top.kind = "movie" then url = hmMoviePosterW(m.baseUrl, d.id, 600) else url = hmShowPosterW(m.baseUrl, d.id, 600)
    end if
    bd = CreateObject("roSGNode", "Poster")
    bd.translation = [356, 0]
    bd.width = 1264
    bd.height = 864
    bd.loadDisplayMode = "scaleToFill"
    rkArt(bd, url)
    m.bgGroup.appendChild(bd)
    strips = [[356, 150, "FF"], [506, 130, "B0"], [636, 130, "5C"]]
    for each st in strips
        r = CreateObject("roSGNode", "Rectangle")
        r.translation = [st[0], 0]
        r.width = st[1]
        r.height = 864
        r.color = thAlpha(m.theme.bg, st[2])
        m.bgGroup.appendChild(r)
    end for
    bottom = CreateObject("roSGNode", "Rectangle")
    bottom.translation = [0, 640]
    bottom.width = 1620
    bottom.height = 224
    bottom.color = thAlpha(m.theme.bg, "73")
    m.bgGroup.appendChild(bottom)
end sub

sub buildHero()
    while m.heroGroup.getChildCount() > 0
        m.heroGroup.removeChildIndex(0)
    end while
    if m.detail = invalid then return
    if m.view = "season" and m.top.kind = "show"
        buildSeasonHero()
        return
    end if
    d = m.detail
    y = 120
    logoH = 126
    if m.top.kind = "show" then logoH = 114
    logoUrl = hmResolveArtwork(m.baseUrl, d.logo)
    if logoUrl <> ""
        logo = CreateObject("roSGNode", "Poster")
        logo.translation = [117, y]
        logo.width = 680
        logo.height = logoH
        logo.loadDisplayMode = "scaleToFit"
        rkArt(logo, logoUrl)
        m.heroGroup.appendChild(logo)
        y = y + logoH + 14
    else
        title = CreateObject("roSGNode", "Label")
        title.translation = [117, y]
        title.width = 1000
        title.height = 100
        title.font = "font:LargeBoldSystemFont"
        title.color = "0xFFFFFFFF"
        title.text = d.title
        title.wrap = true
        m.heroGroup.appendChild(title)
        y = y + 104
    end if
    meta = ""
    if m.top.kind = "movie" then meta = vdMovieMetaLine(d) else meta = vdShowMetaLine(d)
    if meta <> ""
        parts = [meta]
        if d.contentRating <> "" then parts.Push("[ " + d.contentRating + " ]")
        ml = CreateObject("roSGNode", "Label")
        ml.translation = [117, y]
        ml.width = 1100
        ml.height = 30
        ml.font = "font:MediumBoldSystemFont"
        ml.color = "0xFFFFFFE0"
        ml.text = hmJoinParts(parts, "   ")
        m.heroGroup.appendChild(ml)
        y = y + 38
    end if
    watched = false
    if m.top.kind = "movie" then watched = m.movieWatched else watched = vdShowWatched(d, m.overrides)
    if watched
        tag = CreateObject("roSGNode", "Group")
        tag.translation = [117, y]
        tagBg = CreateObject("roSGNode", "Rectangle")
        tagBg.width = 118
        tagBg.height = 30
        tagBg.color = "0x22C55E38"
        tag.appendChild(tagBg)
        tagLabel = CreateObject("roSGNode", "Label")
        tagLabel.width = 118
        tagLabel.height = 30
        tagLabel.horizAlign = "center"
        tagLabel.vertAlign = "center"
        tagLabel.font = "font:SmallBoldSystemFont"
        tagLabel.color = "0x86EFACFF"
        tagLabel.text = "Watched"
        tag.appendChild(tagLabel)
        m.heroGroup.appendChild(tag)
        y = y + 38
    end if
    scores = vdScores(d.imdbRating, d.rtRating, d.metacritic, d.rating)
    line = vdScoresLine(scores)
    if line <> ""
        sl = CreateObject("roSGNode", "Label")
        sl.translation = [117, y]
        sl.width = 1100
        sl.height = 30
        sl.font = "font:MediumBoldSystemFont"
        sl.color = "0xFFFFFFFF"
        sl.text = line
        m.heroGroup.appendChild(sl)
        y = y + 40
    end if
    credit = ""
    if m.top.kind = "movie" then credit = vdMovieCreditLine(d) else credit = vdShowCreditLine(d)
    if credit <> ""
        cl = CreateObject("roSGNode", "Label")
        cl.translation = [117, y]
        cl.width = 1004
        cl.height = 28
        cl.font = "font:SmallSystemFont"
        cl.color = "0xFFFFFF99"
        cl.text = credit
        m.heroGroup.appendChild(cl)
        y = y + 34
    end if
    if d.overview <> ""
        ov = CreateObject("roSGNode", "Label")
        ov.translation = [117, y]
        ov.width = 907
        ov.height = 87
        ov.font = "font:MediumSystemFont"
        ov.color = "0xFFFFFFFF"
        ov.text = d.overview
        ov.wrap = true
        m.heroGroup.appendChild(ov)
    end if
end sub

' The season view's hero: the show's logo small, then the
' FOCUSED episode's title, meta, scores and overview.
sub buildSeasonHero()
    d = m.detail
    s = currentSeason()
    ep = focusedEpisode()
    y = 110
    logoUrl = hmResolveArtwork(m.baseUrl, d.logo)
    if logoUrl <> ""
        logo = CreateObject("roSGNode", "Poster")
        logo.translation = [117, y]
        logo.width = 486
        logo.height = 78
        logo.loadDisplayMode = "scaleToFit"
        rkArt(logo, logoUrl)
        m.heroGroup.appendChild(logo)
        y = y + 90
    else
        title = CreateObject("roSGNode", "Label")
        title.translation = [117, y]
        title.width = 900
        title.height = 56
        title.font = "font:LargeBoldSystemFont"
        title.color = "0xFFFFFFFF"
        title.text = d.title
        m.heroGroup.appendChild(title)
        y = y + 62
    end if
    if ep = invalid or s = invalid then return
    et = CreateObject("roSGNode", "Label")
    et.translation = [117, y]
    et.width = 1004
    et.height = 44
    et.font = "font:LargeBoldSystemFont"
    et.color = "0xFFFFFFFF"
    et.text = ep.title
    m.heroGroup.appendChild(et)
    y = y + 50
    metaParts = [vdEpisodeMetaLine(s, ep)]
    if d.contentRating <> "" then metaParts.Push("[ " + d.contentRating + " ]")
    if ep.rating > 0 then metaParts.Push("★ " + hmFormatRating1(ep.rating))
    if vdIsEpWatched(ep, m.overrides) then metaParts.Push("Watched")
    ml = CreateObject("roSGNode", "Label")
    ml.translation = [117, y]
    ml.width = 1200
    ml.height = 30
    ml.font = "font:MediumBoldSystemFont"
    ml.color = "0xFFFFFFE0"
    ml.text = hmJoinParts(metaParts, "   ")
    m.heroGroup.appendChild(ml)
    y = y + 40
    if ep.overview <> ""
        ov = CreateObject("roSGNode", "Label")
        ov.translation = [117, y]
        ov.width = 907
        ov.height = 87
        ov.font = "font:MediumSystemFont"
        ov.color = "0xFFFFFFFF"
        ov.text = ep.overview
        ov.wrap = true
        m.heroGroup.appendChild(ov)
    end if
end sub

' ------------------------------------------------------------ rows

' The focus rows, top to bottom. Movie: buttons, cast.
' Show view: tabs, buttons, seasons, cast. Season view:
' tabs, strip, buttons, cast. Each row: {id, height, nodes,
' focusIdx, items} where items are the focusable entries.
sub buildRows()
    while m.rowsGroup.getChildCount() > 0
        m.rowsGroup.removeChildIndex(0)
    end while
    m.rows = []
    if not m.loaded or m.detail = invalid then return
    baseY = 500
    if m.top.kind = "show" then baseY = 452
    if m.view = "season" then baseY = 470
    m.rowsBaseY = baseY
    y = 0
    if m.top.kind = "show"
        row = buildTabsRow(y)
        m.rows.Push(row)
        y = y + row.height + 14
    end if
    if m.view = "season"
        row = buildStripRow(y)
        m.rows.Push(row)
        y = y + row.height + 14
    end if
    row = buildButtonsRow(y)
    m.rows.Push(row)
    y = y + row.height + 14
    if m.view = "show" and m.top.kind = "show"
        row = buildSeasonsRow(y)
        if row <> invalid
            m.rows.Push(row)
            y = y + row.height + 14
        end if
    end if
    row = buildCastRow(y)
    if row <> invalid
        m.rows.Push(row)
        y = y + row.height + 14
    end if
    m.rowsTotalH = y
    if m.focusRowIdx >= m.rows.Count() then m.focusRowIdx = m.rows.Count() - 1
    if m.focusRowIdx < 0 then m.focusRowIdx = 0
    applyRowFocus()
end sub

function buildTabsRow(topY as integer) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [117, topY]
    g.clippingRect = [0, 0, 660, 44]
    m.rowsGroup.appendChild(g)
    inner = CreateObject("roSGNode", "Group")
    g.appendChild(inner)
    items = [{ id: "show", label: "Show", season: -1 }]
    ordered = vdOrderedSeasons(m.detail.seasons)
    for each s in ordered
        items.Push({ id: "season", label: vdSeasonLabel(s), season: s.seasonNumber })
    end for
    nodes = []
    x = 0
    focusIdx = 0
    for i = 0 to items.Count() - 1
        it = items[i]
        w = len(it.label) * 11 + 36
        pill = CreateObject("roSGNode", "Group")
        pill.translation = [x, 0]
        bg = CreateObject("roSGNode", "Rectangle")
        bg.width = w
        bg.height = 38
        pill.appendChild(bg)
        lab = CreateObject("roSGNode", "Label")
        lab.width = w
        lab.height = 38
        lab.horizAlign = "center"
        lab.vertAlign = "center"
        lab.font = "font:SmallBoldSystemFont"
        lab.text = it.label
        pill.appendChild(lab)
        inner.appendChild(pill)
        selected = (m.view = "show" and it.season = -1) or (m.view = "season" and it.season = m.seasonTab)
        if selected then focusIdx = i
        nodes.Push({ group: pill, bg: bg, label: lab, item: it, x: x, w: w })
        x = x + w + 6
    end for
    return { id: "tabs", height: 44, group: g, inner: inner, nodes: nodes, items: items, focusIdx: focusIdx, top: topY }
end function

' TvHeroButton: a 51 px pill; resting primary = the theme
' accent, active = accent at 0.32, other = white 12%;
' focused = white bg + ink text.
function buildButtonsRow(topY as integer) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [117, topY]
    m.rowsGroup.appendChild(g)
    defs = buttonDefs()
    nodes = []
    x = 0
    for each def in defs
        w = len(def.label) * 12 + 44
        btn = CreateObject("roSGNode", "Group")
        btn.translation = [x, 0]
        bg = CreateObject("roSGNode", "Rectangle")
        bg.width = w
        bg.height = 51
        btn.appendChild(bg)
        lab = CreateObject("roSGNode", "Label")
        lab.width = w
        lab.height = 51
        lab.horizAlign = "center"
        lab.vertAlign = "center"
        lab.font = "font:MediumBoldSystemFont"
        lab.text = def.label
        btn.appendChild(lab)
        g.appendChild(btn)
        nodes.Push({ group: btn, bg: bg, label: lab, def: def, x: x, w: w })
        x = x + w + 12
    end for
    chipsText = ""
    if m.view = "season"
        ep = focusedEpisode()
        if ep <> invalid and ep.owned and ep.resolution <> ""
            chipsText = vdResolutionLabel(ep.resolution)
        end if
    else if m.top.kind = "movie"
        chips = vdMediaChips(m.detail.files, m.detail.subtitleLangs)
        chipsText = hmJoinParts(chips, "  ·  ")
    end if
    if chipsText <> ""
        cl = CreateObject("roSGNode", "Label")
        cl.translation = [x + 16, 12]
        cl.width = 700
        cl.height = 28
        cl.font = "font:SmallSystemFont"
        cl.color = "0xFFFFFFA6"
        cl.text = chipsText
        g.appendChild(cl)
    end if
    return { id: "buttons", height: 51, group: g, nodes: nodes, items: defs, focusIdx: 0, top: topY }
end function

' The button set for the current view, in Android's order.
function buttonDefs() as object
    defs = []
    guest = m.top.guestFlag
    if m.view = "season"
        ep = focusedEpisode()
        if ep <> invalid and ep.owned
            lbl = "Play"
            if m.epResumeMs > 0 then lbl = vdResumeLabel(m.epResumeMs)
            defs.Push({ id: "play", label: lbl, primary: true, active: false })
            if m.epResumeMs > 0 then defs.Push({ id: "startover", label: "Start over", primary: false, active: false })
        end if
        ' an unowned episode's request button belongs to
        ' the video-request subsystem (not built); the row
        ' is empty for it, as marked in the header.
        if ep <> invalid and not guest
            wlbl = "Mark watched"
            if vdIsEpWatched(ep, m.overrides) then wlbl = "Watched"
            defs.Push({ id: "watched", label: wlbl, primary: false, active: vdIsEpWatched(ep, m.overrides) })
        end if
        if not guest
            s = currentSeason()
            if s <> invalid
                sw = vdSeasonWatched(s, m.overrides)
                slbl = "Mark " + lcase(vdSeasonLabel(s)) + " watched"
                if sw then slbl = "Mark " + lcase(vdSeasonLabel(s)) + " unwatched"
                defs.Push({ id: "seasonwatched", label: slbl, primary: false, active: sw })
            end if
        end if
        return defs
    end if
    if m.top.kind = "movie"
        lbl = "Play"
        if m.heroResumeMs > 0 then lbl = vdResumeLabel(m.heroResumeMs)
        defs.Push({ id: "play", label: lbl, primary: true, active: false })
        if m.heroResumeMs > 0 then defs.Push({ id: "startover", label: "Start over", primary: false, active: false })
    else
        hero = heroEpisode()
        if hero <> invalid
            lbl = "Play"
            if m.heroResumeMs > 0 then lbl = "Resume " + vdClock(m.heroResumeMs) + " ·"
            lbl = lbl + " S" + iplIntStr(hero.seasonNumber) + " E" + iplIntStr(hero.episode.episodeNumber)
            defs.Push({ id: "play", label: lbl, primary: true, active: false })
            if m.heroResumeMs > 0 then defs.Push({ id: "startover", label: "Start over", primary: false, active: false })
        end if
    end if
    if not guest
        wlbl = "Watchlist"
        if m.inWatchlist then wlbl = "In Watchlist"
        defs.Push({ id: "watchlist", label: wlbl, primary: false, active: m.inWatchlist })
        tlbl = "Mark watched"
        watchedNow = false
        if m.top.kind = "movie"
            watchedNow = m.movieWatched
        else
            watchedNow = vdShowWatched(m.detail, m.overrides)
        end if
        if watchedNow then tlbl = "Watched"
        defs.Push({ id: "watched", label: tlbl, primary: false, active: watchedNow })
    end if
    return defs
end function

function buildSeasonsRow(topY as integer) as object
    ordered = vdOrderedSeasons(m.detail.seasons)
    if ordered.Count() = 0 then return invalid
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, topY]
    m.rowsGroup.appendChild(g)
    heading = CreateObject("roSGNode", "Label")
    heading.translation = [117, 0]
    heading.width = 900
    heading.height = 36
    heading.font = "font:MediumBoldSystemFont"
    heading.color = "0xFFFFFFFF"
    heading.text = vdSeasonsHeading(ordered)
    g.appendChild(heading)
    clip = CreateObject("roSGNode", "Group")
    clip.translation = [0, 48]
    clip.clippingRect = [0, 0, 1620, 340]
    g.appendChild(clip)
    inner = CreateObject("roSGNode", "Group")
    clip.appendChild(inner)
    nodes = []
    x = 117
    for each s in ordered
        cell = CreateObject("roSGNode", "Group")
        cell.translation = [x, 0]
        posterUrl = ""
        if s.hasPoster then posterUrl = hmSeasonPosterW(m.baseUrl, s.id, 400) else posterUrl = hmShowPosterW(m.baseUrl, m.detail.id, 400)
        bg = CreateObject("roSGNode", "Rectangle")
        bg.width = 177
        bg.height = 266
        bg.color = m.theme.panel2
        cell.appendChild(bg)
        if posterUrl <> ""
            p = CreateObject("roSGNode", "Poster")
            p.width = 177
            p.height = 266
            p.loadDisplayMode = "scaleToFill"
            rkArt(p, posterUrl)
            cell.appendChild(p)
        end if
        border = buildDetailBorder(177, 266, m.theme.line, 2)
        cell.appendChild(border)
        if vdSeasonWatched(s, m.overrides)
            chk = CreateObject("roSGNode", "Label")
            chk.translation = [177 - 32, 6]
            chk.width = 26
            chk.height = 26
            chk.horizAlign = "center"
            chk.vertAlign = "center"
            chk.font = "font:SmallBoldSystemFont"
            chk.color = "0xFFFFFFFF"
            chk.text = "✓"
            cell.appendChild(chk)
        end if
        lab = CreateObject("roSGNode", "Label")
        lab.translation = [-14, 272]
        lab.width = 205
        lab.height = 28
        lab.horizAlign = "center"
        lab.font = "font:SmallBoldSystemFont"
        lab.color = "0xFFFFFFFF"
        lab.text = vdSeasonLabel(s)
        cell.appendChild(lab)
        cntText = vdSeasonCountText(s)
        if cntText <> ""
            cnt = CreateObject("roSGNode", "Label")
            cnt.translation = [-14, 300]
            cnt.width = 205
            cnt.height = 24
            cnt.horizAlign = "center"
            cnt.font = "font:SmallSystemFont"
            cnt.color = "0xFFFFFF8C"
            cnt.text = cntText
            cell.appendChild(cnt)
        end if
        ring = buildDetailBorder(177, 266, "0xFFFFFFFF", 4)
        ring.visible = false
        cell.appendChild(ring)
        inner.appendChild(cell)
        nodes.Push({ group: cell, ring: ring, season: s, x: x })
        x = x + 177 + 21
    end for
    return { id: "seasons", height: 48 + 340, group: g, inner: inner, nodes: nodes, items: ordered, focusIdx: 0, top: topY }
end function

function buildCastRow(topY as integer) as object
    people = []
    if m.top.kind = "movie"
        people = vdMovieCastAndCrew(m.detail)
    else
        people = hmTake(m.detail.cast, 18)
    end if
    if people.Count() = 0 then return invalid
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, topY]
    m.rowsGroup.appendChild(g)
    heading = CreateObject("roSGNode", "Label")
    heading.translation = [117, 0]
    heading.width = 900
    heading.height = 36
    heading.font = "font:MediumBoldSystemFont"
    heading.color = "0xFFFFFFFF"
    heading.text = "Cast & Crew"
    g.appendChild(heading)
    clip = CreateObject("roSGNode", "Group")
    clip.translation = [0, 48]
    clip.clippingRect = [0, 0, 1620, 220]
    g.appendChild(clip)
    inner = CreateObject("roSGNode", "Group")
    clip.appendChild(inner)
    nodes = []
    x = 117
    for each person in people
        cell = CreateObject("roSGNode", "Group")
        cell.translation = [x, 0]
        bg = CreateObject("roSGNode", "Rectangle")
        bg.translation = [13, 0]
        bg.width = 129
        bg.height = 129
        bg.color = "0xFFFFFF14"
        cell.appendChild(bg)
        photoUrl = hmResolveArtwork(m.baseUrl, person.photo)
        if photoUrl <> ""
            p = CreateObject("roSGNode", "Poster")
            p.translation = [13, 0]
            p.width = 129
            p.height = 129
            p.loadDisplayMode = "scaleToFill"
            rkArt(p, photoUrl)
            cell.appendChild(p)
        else
            ini = CreateObject("roSGNode", "Label")
            ini.translation = [13, 0]
            ini.width = 129
            ini.height = 129
            ini.horizAlign = "center"
            ini.vertAlign = "center"
            ini.font = "font:LargeBoldSystemFont"
            ini.color = m.theme.text_secondary
            ini.text = ucase(left(person.name, 1))
            cell.appendChild(ini)
        end if
        ring = buildDetailBorder(129, 129, "0xFFFFFFFF", 4)
        ring.translation = [13 - 4, -4]
        ring.visible = false
        cell.appendChild(ring)
        nm = CreateObject("roSGNode", "Label")
        nm.translation = [0, 135]
        nm.width = 156
        nm.height = 26
        nm.font = "font:SmallBoldSystemFont"
        nm.color = "0xFFFFFFFF"
        nm.text = person.name
        cell.appendChild(nm)
        ch = CreateObject("roSGNode", "Label")
        ch.translation = [0, 161]
        ch.width = 156
        ch.height = 24
        ch.font = "font:SmallSystemFont"
        ch.color = "0xFFFFFF9E"
        ch.text = person.character
        cell.appendChild(ch)
        inner.appendChild(cell)
        nodes.Push({ group: cell, ring: ring, person: person, x: x })
        x = x + 156 + 21
    end for
    return { id: "cast", height: 48 + 200, group: g, inner: inner, nodes: nodes, items: people, focusIdx: 0, top: topY }
end function

function buildDetailBorder(w as integer, h as integer, color as string, t as integer) as object
    g = CreateObject("roSGNode", "Group")
    ww = w + (t * 2)
    hh = h + (t * 2)
    top = CreateObject("roSGNode", "Rectangle")
    top.width = ww
    top.height = t
    top.color = color
    g.appendChild(top)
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

' ------------------------------------------------------------ episode strip

function buildStripRow(topY as integer) as object
    s = currentSeason()
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, topY]
    m.rowsGroup.appendChild(g)
    clip = CreateObject("roSGNode", "Group")
    clip.clippingRect = [0, 0, 1620, 240]
    g.appendChild(clip)
    inner = CreateObject("roSGNode", "Group")
    clip.appendChild(inner)
    nodes = []
    focusIdx = 0
    if s <> invalid
        eps = vdSortedEpisodes(s)
        todayKey = vdTodayKey()
        x = 117
        for i = 0 to eps.Count() - 1
            ep = eps[i]
            cell = CreateObject("roSGNode", "Group")
            cell.translation = [x, 0]
            stillUrl = ""
            if ep.hasStill then stillUrl = hmEpisodeStillW(m.baseUrl, ep.id, 520) else stillUrl = hmShowBackdropW(m.baseUrl, m.detail.id, 1280)
            bg = CreateObject("roSGNode", "Rectangle")
            bg.width = 312
            bg.height = 176
            bg.color = m.theme.panel2
            cell.appendChild(bg)
            if stillUrl <> ""
                p = CreateObject("roSGNode", "Poster")
                p.width = 312
                p.height = 176
                p.loadDisplayMode = "scaleToFill"
                rkArt(p, stillUrl)
                cell.appendChild(p)
            end if
            state = vdEpisodeState(ep, todayKey)
            alpha = 0.62
            if state = "UPCOMING" then alpha = 0.3
            if state = "MISSING" and ep.wanted <> "preview" then alpha = 0.45
            cell.opacity = alpha
            tag = CreateObject("roSGNode", "Label")
            tag.translation = [312 - 58, 8]
            tag.width = 50
            tag.height = 24
            tag.horizAlign = "center"
            tag.vertAlign = "center"
            tag.font = "font:SmallBoldSystemFont"
            tag.color = "0xFFFFFFFF"
            tag.text = "E" + iplIntStr(ep.episodeNumber)
            cell.appendChild(tag)
            watched = vdIsEpWatched(ep, m.overrides)
            if watched
                chk = CreateObject("roSGNode", "Label")
                chk.translation = [8, 8]
                chk.width = 26
                chk.height = 26
                chk.horizAlign = "center"
                chk.vertAlign = "center"
                chk.font = "font:SmallBoldSystemFont"
                chk.color = "0xFFFFFFFF"
                chk.text = "✓"
                cell.appendChild(chk)
            else
                bar = hmYtProgress(ep.positionSeconds, int(ep.durationSeconds), false)
                if bar > 0
                    track = CreateObject("roSGNode", "Rectangle")
                    track.translation = [10, 162]
                    track.width = 292
                    track.height = 5
                    track.color = "0xFFFFFF47"
                    cell.appendChild(track)
                    frac = bar
                    if frac < 0.04 then frac = 0.04
                    if frac > 1.0 then frac = 1.0
                    fill = CreateObject("roSGNode", "Rectangle")
                    fill.translation = [10, 162]
                    fill.width = int(292 * frac)
                    fill.height = 5
                    fill.color = m.theme.accent_light
                    cell.appendChild(fill)
                end if
            end if
            stateTag = vdEpisodeStateTag(ep, todayKey)
            badgeLine = ""
            if m.top.episodeBadges and ep.owned
                bparts = []
                rl = vdResolutionLabel(ep.resolution)
                if rl <> "" then bparts.Push(rl)
                if ep.runtimeMinutes > 0 then bparts.Push(iplIntStr(ep.runtimeMinutes) + "m")
                if ep.rating > 0 then bparts.Push("★ " + hmFormatRating1(ep.rating))
                badgeLine = hmJoinParts(bparts, " · ")
            end if
            labelText = stateTag
            if badgeLine <> ""
                if labelText <> "" then labelText = labelText + " · "
                labelText = labelText + badgeLine
            end if
            if labelText <> ""
                st = CreateObject("roSGNode", "Label")
                st.translation = [2, 184]
                st.width = 312
                st.height = 24
                st.font = "font:SmallBoldSystemFont"
                if state = "UPCOMING" then st.color = "0x93C5FDFF" else st.color = "0xFCD34DFF"
                if ep.owned then st.color = "0xFFFFFFA6"
                st.text = labelText
                cell.appendChild(st)
            end if
            ring = buildDetailBorder(312, 176, "0xFFFFFFFF", 4)
            ring.visible = false
            cell.appendChild(ring)
            inner.appendChild(cell)
            if ep.id = m.focusEpId then focusIdx = i
            nodes.Push({ group: cell, ring: ring, ep: ep, x: x, alpha: alpha })
            x = x + 312 + 18
        end for
    end if
    return { id: "strip", height: 216, group: g, inner: inner, nodes: nodes, items: nodes, focusIdx: focusIdx, top: topY }
end function

function vdTodayKey() as integer
    dt = CreateObject("roDateTime")
    dt.ToLocalTime()
    return dt.GetYear() * 10000 + dt.GetMonth() * 100 + dt.GetDayOfMonth()
end function

' ------------------------------------------------------------ focus

sub applyRowFocus()
    if m.rows.Count() = 0 then return
    for ri = 0 to m.rows.Count() - 1
        row = m.rows[ri]
        focused = (ri = m.focusRowIdx)
        if row.id = "tabs"
            tx = 0
            for ni = 0 to row.nodes.Count() - 1
                nd = row.nodes[ni]
                sel = (row.items[ni].season = -1 and m.view = "show") or (row.items[ni].season = m.seasonTab and m.view = "season")
                if focused and ni = row.focusIdx
                    nd.bg.color = "0xFFFFFFFF"
                    nd.label.color = m.theme.ink
                else if sel
                    nd.bg.color = "0xFFFFFF29"
                    nd.label.color = "0xFFFFFFFF"
                else
                    nd.bg.color = "0x00000000"
                    nd.label.color = "0xFFFFFFA8"
                end if
            end for
            nd = row.nodes[row.focusIdx]
            if nd.x + nd.w + tx > 660 then tx = 660 - (nd.x + nd.w)
            if nd.x + tx < 0 then tx = -nd.x
            if tx > 0 then tx = 0
            row.inner.translation = [tx, 0]
        else if row.id = "buttons"
            for ni = 0 to row.nodes.Count() - 1
                nd = row.nodes[ni]
                def = nd.def
                if focused and ni = row.focusIdx
                    nd.bg.color = "0xFFFFFFFF"
                    nd.label.color = m.theme.ink
                else if def.primary
                    nd.bg.color = m.theme.accent
                    nd.label.color = "0xFFFFFFFF"
                else if def.active
                    nd.bg.color = thAlpha(m.theme.accent, "52")
                    nd.label.color = m.theme.accent_light
                else
                    nd.bg.color = "0xFFFFFF1F"
                    nd.label.color = "0xFFFFFFFF"
                end if
            end for
        else if row.id = "seasons" or row.id = "cast" or row.id = "strip"
            tx = 0
            for ni = 0 to row.nodes.Count() - 1
                nd = row.nodes[ni]
                nd.ring.visible = (focused and ni = row.focusIdx)
                if ni = row.focusIdx
                    leftEdge = nd.x
                    rightEdge = nd.x + cellWidth(row.id)
                    if leftEdge + tx < 117 then tx = 117 - leftEdge
                    if rightEdge + tx > 1620 - 48 then tx = 1620 - 48 - rightEdge
                    if tx > 0 then tx = 0
                end if
                if row.id = "strip"
                    if focused and ni = row.focusIdx then nd.group.opacity = 1.0 else nd.group.opacity = nd.alpha
                end if
            end for
            row.inner.translation = [tx, 0]
        end if
    end for
    ' vertical: keep the focused row in the window under the hero
    row = m.rows[m.focusRowIdx]
    top = m.rowsBaseY + row.top
    bottom = top + row.height
    viewTop = m.rowsBaseY
    viewH = 1080 - viewTop
    if row.top - m.rowsScrollY < 0 then m.rowsScrollY = row.top
    if row.top + row.height - m.rowsScrollY > viewH then m.rowsScrollY = row.top + row.height - viewH
    maxScroll = m.rowsTotalH - viewH
    if maxScroll < 0 then maxScroll = 0
    if m.rowsScrollY > maxScroll then m.rowsScrollY = maxScroll
    if m.rowsScrollY < 0 then m.rowsScrollY = 0
    m.rowsGroup.translation = [0, m.rowsBaseY - m.rowsScrollY]
end sub

function cellWidth(rowId as string) as integer
    if rowId = "seasons" then return 177
    if rowId = "cast" then return 156
    if rowId = "strip" then return 312
    return 0
end function

function focusRow() as object
    if m.rows.Count() = 0 then return invalid
    return m.rows[m.focusRowIdx]
end function

' ------------------------------------------------------------ season entry

sub enterSeason(seasonNumber as integer, moveFocus as boolean)
    m.view = "season"
    m.seasonTab = seasonNumber
    s = currentSeason()
    if s = invalid then return
    m.focusEpId = vdSeasonFocusEpisodeId(m.detail, s, effectiveHighlightId())
    ep = focusedEpisode()
    m.epResumeMs = 0&
    if ep <> invalid and ep.owned
        m.epResumeMs = vdResumePointMs(seasonEpFallback(ep), false)
        fetchProgress("episode", ep.idStr)
    end if
    buildBackdrop()
    buildHero()
    buildRows()
    ' focus lands on the strip (entering a season focuses
    ' its episode); from the tabs the strip is row 1
    for ri = 0 to m.rows.Count() - 1
        if m.rows[ri].id = "strip" then m.focusRowIdx = ri
    end for
    applyRowFocus()
    startHeroProgress()
end sub

sub exitSeason()
    m.view = "show"
    m.seasonTab = -1
    buildBackdrop()
    buildHero()
    buildRows()
    for ri = 0 to m.rows.Count() - 1
        if m.rows[ri].id = "buttons" then m.focusRowIdx = ri
    end for
    applyRowFocus()
end sub

' ------------------------------------------------------------ actions

sub pressButton(def as object)
    if def.id = "play" then playPrimary(false)
    if def.id = "startover" then playPrimary(true)
    if def.id = "watchlist" then toggleWatchlist()
    if def.id = "watched" then toggleWatched()
    if def.id = "seasonwatched" then toggleSeasonWatched()
end sub

sub emitPlay(payload as object)
    out = { itemType: payload.itemType, itemId: payload.itemId, title: payload.title, subtitle: payload.subtitle, artwork: payload.artwork, streamUrl: payload.streamUrl, resumeMs: payload.resumeMs, durationMs: payload.durationMs, parentId: payload.parentId, startIntent: payload.startIntent }
    m.top.playRequest = out
end sub

sub playPrimary(startOver as boolean)
    d = m.detail
    if m.view = "season"
        ep = focusedEpisode()
        s = currentSeason()
        if ep = invalid or s = invalid or not ep.owned then return
        intent = "SAVED"
        atMs = vdNextUpOffsetMs(d, s.seasonNumber, ep)
        if startOver
            intent = "START_OVER"
            atMs = m.epResumeMs
        else if m.epResumeMs > 0
            intent = "RESUME"
            atMs = m.epResumeMs
        end if
        emitPlay(vdPlayPayload("episode", ep.idStr, epTitle(ep), d.title + " • S" + iplIntStr(s.seasonNumber) + "E" + iplIntStr(ep.episodeNumber), hmShowPoster(m.baseUrl, d.id), hmStreamUrl(m.baseUrl, "episode", ep.idStr), atMs, ep.runtimeMinutes * 60000&, d.idStr, intent))
        return
    end if
    if m.top.kind = "movie"
        intent = "AUTO"
        atMs = 0&
        if startOver
            intent = "START_OVER"
            atMs = m.heroResumeMs
        else if m.heroResumeMs > 0
            intent = "RESUME"
            atMs = m.heroResumeMs
        end if
        sub_ = ""
        if d.year > 0 then sub_ = iplIntStr(d.year)
        emitPlay(vdPlayPayload("movie", d.idStr, d.title, sub_, hmMoviePoster(m.baseUrl, d.id), hmStreamUrl(m.baseUrl, "movie", d.idStr), atMs, d.runtimeMinutes * 60000&, "", intent))
        return
    end if
    hero = heroEpisode()
    if hero = invalid then return
    ep = hero.episode
    intent = "AUTO"
    atMs = 0&
    if startOver
        intent = "START_OVER"
        atMs = m.heroResumeMs
    else if m.heroResumeMs > 0
        intent = "RESUME"
        atMs = m.heroResumeMs
    end if
    emitPlay(vdPlayPayload("episode", ep.idStr, epTitle(ep), d.title + " • S" + iplIntStr(hero.seasonNumber) + "E" + iplIntStr(ep.episodeNumber), hmShowPoster(m.baseUrl, d.id), hmStreamUrl(m.baseUrl, "episode", ep.idStr), atMs, ep.runtimeMinutes * 60000&, d.idStr, intent))
end sub

function epTitle(ep as object) as string
    if ep.title <> "" then return ep.title
    return "Episode " + iplIntStr(ep.episodeNumber)
end function

sub toggleWatchlist()
    if m.inWatchlist
        fireApi("watchlistToggle", "delete", vdWatchlistDeletePath(m.top.kind, m.top.itemId), "")
    else
        fireApi("watchlistToggle", "put", "/api/player/watchlist", hmBuildWatchlistPutBody(m.top.kind, m.top.itemId))
    end if
end sub

sub toggleWatched()
    d = m.detail
    if m.view = "season"
        ep = focusedEpisode()
        if ep = invalid then return
        next_ = not vdIsEpWatched(ep, m.overrides)
        m.overrides[ep.idStr] = next_
        fireApi("markWatched", "post", "/api/player/watched", vdMarkWatchedBody("episode", ep.idStr, next_, []))
        buildHero()
        buildRows()
        return
    end if
    if m.top.kind = "movie"
        next_ = not m.movieWatched
        m.movieWatched = next_
        fireApi("markWatched", "post", "/api/player/watched", vdMarkWatchedBody("movie", d.idStr, next_, []))
        buildHero()
        buildRows()
        return
    end if
    next_ = not vdShowWatched(d, m.overrides)
    for each s in d.seasons
        for each ep in s.episodes
            m.overrides[ep.idStr] = next_
        end for
    end for
    ' the show toggle sends no item_ids: Android's detail
    ' screens call markWatched("show", id, watched) and let
    ' the server fold the episodes (TvCinemaDetailScreens'
    ' toggleShowWatched)
    fireApi("markWatched", "post", "/api/player/watched", vdMarkWatchedBody("show", d.idStr, next_, []))
    buildHero()
    buildRows()
end sub

' The season view's season-level toggle
' (TvCinemaDetailScreens' onToggleSeasonWatched, wired
' into TvSeasonButtons): every episode of the season
' flips locally, and one markWatched("season", ...) call
' carries it. On Android TV the action lives in the
' episode's More menu; Roku has no context-menu subsystem
' yet, so it rides the season button row instead —
' DIVERGENCE in placement only, same words and call.
sub toggleSeasonWatched()
    s = currentSeason()
    if s = invalid then return
    next_ = not vdSeasonWatched(s, m.overrides)
    for each ep in s.episodes
        m.overrides[ep.idStr] = next_
    end for
    fireApi("markWatched", "post", "/api/player/watched", vdMarkWatchedBody("season", iplIntStr(s.id), next_, []))
    buildHero()
    buildRows()
end sub

' ------------------------------------------------------------ keys

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return true
    if m.loadError or m.errorGroup.visible
        if key = "OK"
            m.errorGroup.visible = false
            startDetail()
            return true
        end if
        if key = "back" then return false
        return true
    end if
    if not m.loaded
        if key = "back" then return false
        return true
    end if
    if key = "back"
        if m.view = "season"
            ' the season view's own BackHandler: back to
            ' the show view; the shell pops from there
            exitSeason()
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
            if row.id = "strip" then onStripFocus()
        end if
        return true
    else if key = "left"
        if row.focusIdx > 0
            row.focusIdx = row.focusIdx - 1
            applyRowFocus()
            if row.id = "strip" then onStripFocus()
            return true
        end if
        return false
    else if key = "down"
        if m.focusRowIdx < m.rows.Count() - 1
            m.focusRowIdx = m.focusRowIdx + 1
            applyRowFocus()
        end if
        return true
    else if key = "up"
        if m.focusRowIdx > 0
            m.focusRowIdx = m.focusRowIdx - 1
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

sub onStripFocus()
    row = focusRow()
    if row = invalid or row.id <> "strip" then return
    nd = row.nodes[row.focusIdx]
    if nd = invalid then return
    if nd.ep.id <> m.focusEpId
        m.focusEpId = nd.ep.id
        m.epResumeMs = 0&
        if nd.ep.owned
            m.epResumeMs = vdResumePointMs(seasonEpFallback(nd.ep), false)
            fetchProgress("episode", nd.ep.idStr)
        end if
        buildHero()
        buildRows()
    end if
end sub

sub pressFocused(row as object)
    if row.id = "tabs"
        it = row.items[row.focusIdx]
        if it.season = -1
            if m.view = "season" then exitSeason()
        else
            enterSeason(it.season, true)
        end if
        return
    end if
    if row.id = "buttons"
        if row.nodes.Count() > 0 then pressButton(row.nodes[row.focusIdx].def)
        return
    end if
    if row.id = "seasons"
        s = row.items[row.focusIdx]
        enterSeason(s.seasonNumber, true)
        return
    end if
    if row.id = "cast"
        person = row.items[row.focusIdx]
        if person.tmdbId > 0
            out = { destination: "PersonDetail", id: iplIntStr(person.tmdbId), season: -1, episode: -1, highlightTrackId: "", channelName: "", name: person.name }
            m.top.navigateRequest = out
        end if
        return
    end if
    if row.id = "strip"
        ep = focusedEpisode()
        s = currentSeason()
        if ep = invalid or s = invalid then return
        if ep.owned
            atMs = vdNextUpOffsetMs(m.detail, s.seasonNumber, ep)
            emitPlay(vdPlayPayload("episode", ep.idStr, epTitle(ep), m.detail.title + " • S" + iplIntStr(s.seasonNumber) + "E" + iplIntStr(ep.episodeNumber), hmShowPoster(m.baseUrl, m.detail.id), hmStreamUrl(m.baseUrl, "episode", ep.idStr), atMs, ep.runtimeMinutes * 60000&, m.detail.idStr, "SAVED"))
        else
            ' an unowned episode's OK moves focus to the
            ' button row (its request button lives there
            ' on Android; the request subsystem is not
            ' built — TODO(milestone: video requests))
            for ri = 0 to m.rows.Count() - 1
                if m.rows[ri].id = "buttons" then m.focusRowIdx = ri
            end for
            applyRowFocus()
        end if
        return
    end if
end sub
