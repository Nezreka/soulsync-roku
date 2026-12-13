' SearchScreen — the shell's search base.
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of GuideWatchlistWatchingScreens
' .kt's SearchScreen + SearchEngine.kt (LocalSearch,
' UnownedSearch) + SearchParts.kt + PastedLinks.kt
' (MusicLinks, PastedLinkCard), at Android main dece11d
' (0.8.4). Parsing and rules live in
' source/player/searchlogic.brs; this file owns the
' nine source fetches, the search runner, rendering
' and focus.
'
' DESIGN PASS (Dec 11, 2026): the rendering was rebuilt
' on the true 1920 frame against the same screens at
' Android main ee39d5e6 (0.8.5): the TV page edges
' (24 dp), the SearchField pill and its clear circle,
' Android's card system (136 dp posters, 224 dp wide,
' 140 dp square, the 108 dp artist medallion, r10 art
' with the white rim on the picture), the SectionHeader
' rails with their "N found" action folded in, the
' Top Result hero card, SearchStart's rows and browse
' tiles, and SearchSongRow's borderless track list.
' Behaviour — sources, runner, focus model, recents,
' link flow — is the translation above, unchanged.
'
' Endpoints (PlayerApiClient): GET /api/player/video-
' catalog, /api/podcasts/watchlist, /api/audiobooks/
' library, /api/player/collections, /api/player/guide/
' channels, /api/player/guide/lineup, /api/player/
' music-channels, /api/player/playlists, /api/player/
' video-playlists (the nine sources); GET /api/library/
' v2/quick-search (music, with the artists/albums/songs
' page fetches as its failure fallback); GET /api/
' video/search (not in your library); POST /api/links/
' resolve and /api/links/action (the link card).
'
' DIVERGENCE: the TV query field opens this port's
' MiniKeyboard dialog (the credential overlay's pattern)
' instead of Android's in-page TV keyboard; the words,
' live-typing behaviour and buttons are Android's.
' DIVERGENCE: the Top Result's artwork aura is a 36 dp
' blur on Android; Roku has no blur, so the port draws
' the artwork straight (masked to the card) under a
' baked three-stop shade (grad_top_shade) carrying
' Android's brush alphas — the designed screens' shade
' idiom, at card scale.
' DIVERGENCE: a focused song row takes Android's
' trackRowPaint tint (white at 0.10, rounded) and no
' rim — SearchSongRow's "zero white borders" rule; the
' generic dpad rim its tvRowArtFocus overlay draws is
' not carried.
' DIVERGENCE: Android seeds the sources from Home's
' warm cache when the base URL matches; the port always
' fetches (the end state — sources from the same nine
' endpoints — is identical, the first paint is later).
' DIVERGENCE: a song row's long-press menu (like /
' add-to-playlist) is not ported — the context-menu
' subsystem doesn't exist in this port yet.
' DIVERGENCE: the channel candidates build with empty
' song / playlist-detail pools (Android's come from
' the guide's warm cache when it exists); a cold guide
' cache on Android builds exactly the same channels.

sub init()
    m.canvasRect = m.top.findNode("canvasRect")
    m.barGroup = m.top.findNode("barGroup")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.kbGroup = m.top.findNode("kbGroup")
    m.kb = m.top.findNode("kb")
    m.kbSearchBtn = m.top.findNode("kbSearchBtn")
    m.kbCancelBtn = m.top.findNode("kbCancelBtn")
    m.kbSearchBg = m.top.findNode("kbSearchBg")
    m.kbCancelBg = m.top.findNode("kbCancelBg")
    m.clockGroup = m.top.findNode("clockGroup")
    m.theme = thDefaultTheme()
    buildClock()
    kbTitle = m.top.findNode("kbTitle")
    if kbTitle <> invalid then kbTitle.font = uiFont(20, "bold")
    kbSearchLabel = m.top.findNode("kbSearchLabel")
    if kbSearchLabel <> invalid then kbSearchLabel.font = uiFont(16, "semibold")
    kbCancelLabel = m.top.findNode("kbCancelLabel")
    if kbCancelLabel <> invalid then kbCancelLabel.font = uiFont(16, "semibold")
    m.clockTimer = CreateObject("roSGNode", "Timer")
    m.clockTimer.duration = 15
    m.clockTimer.repeat = true
    m.clockTimer.observeField("fire", "onClockTimer")
    m.top.appendChild(m.clockTimer)
    m.debounce = CreateObject("roSGNode", "Timer")
    m.debounce.duration = 0.3
    m.debounce.repeat = false
    m.debounce.observeField("fire", "onDebounce")
    m.top.appendChild(m.debounce)
    m.settle = CreateObject("roSGNode", "Timer")
    m.settle.duration = 2.5
    m.settle.repeat = false
    m.settle.observeField("fire", "onSettle")
    m.top.appendChild(m.settle)
    resetSearchState()
    m.session = { query: "", filter: "all" }
    m.history = []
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

' The clock pill (the designed screens' HUD): full-round,
' black 36%, a white 12% ring, 13 sp SemiBold, the width
' measured — LibraryScreen's buildClock idiom.
sub buildClock()
    if m.clockGroup = invalid then return
    while m.clockGroup.getChildCount() > 0
        m.clockGroup.removeChildIndex(0)
    end while
    w = uiTextWidth("12:00 AM", 13, "semibold") + 48
    g = uiGroup(1920 - 48 - w, 32)
    g.appendChild(uiRound(0, 0, w, 44, 22, "0x0000005C"))
    g.appendChild(uiRing(0, 0, w, 44, 22, 2, "0xFFFFFF1F"))
    m.clockLabel = uiLabel("", 0, 5, w, 34, 13, "semibold", "0xFFFFFFFF", "center")
    g.appendChild(m.clockLabel)
    m.clockGroup.appendChild(g)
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

sub resetSearchState()
    m.revoked = false
    m.baseUrl = ""
    m.attempt = 0
    m.querySeq = 0
    m.lastHttpCode = 0
    m.lastResponseBody = ""
    m.barNodes = []
    m.kbTextObserved = false
    m.query = ""
    m.filter = "all"
    ' SearchBuildTask state (see rebuildChannels): a
    ' build in flight belongs to the old session — stop
    ' it, or its completion would apply stale sources
    ' over the reset.
    if m.buildTask <> invalid
        m.buildTask.control = "STOP"
        m.top.removeChild(m.buildTask)
    end if
    m.buildTask = invalid
    m.buildDirty = false
    m.pendingCatalogData = invalid
    m.src = {
        catalog: invalid, homeItems: [], clock: { has: false, offsetMin: invalid },
        musicChannels: [], collections: [], saved: [], lineup: [],
        videoPlaylists: [], musicPlaylists: [], podcasts: [], books: [],
        channelCands: []
    }
    m.local = invalid
    m.music = invalid
    m.musicPending = false
    m.musicFallback = invalid
    m.missing = []
    m.missingPending = false
    m.topLocked = invalid
    m.link = { mode: "", url: "", data: invalid, note: "", busy: "" }
    m.kbOpen = false
    m.rows = []
    m.focusRowIdx = 0
    m.focusOnBar = true
    m.barFocusIdx = 0
    m.rowsScrollY = 0
    m.rowsBaseY = 150
    m.rowsTotalH = 0
end sub

' ------------------------------------------------------------ start + session

sub startSearch(handedQuery as string)
    m.attempt = m.attempt + 1
    keepAttempt = m.attempt
    keepSession = m.session
    keepHistory = m.history
    resetSearchState()
    m.attempt = keepAttempt
    m.session = keepSession
    m.history = keepHistory
    if m.history.Count() = 0 then m.history = ssHistoryLoad()
    ' the session restores; a handed-over query (a
    ' notification's SearchQuery route) wins over it and
    ' resets the filter — applied here, BEFORE the first
    ' run below, so the base searches once with the
    ' final query instead of running the session's
    ' search and then re-running with the handed one
    m.query = m.session.query
    m.filter = m.session.filter
    if handedQuery <> ""
        m.query = handedQuery
        m.filter = "all"
    end if
    record = vaultLoad()
    if record = invalid
        m.top.deviceRevoked = true
        return
    end if
    m.baseUrl = record.last_working_base_url
    while right(m.baseUrl, 1) = "/"
        m.baseUrl = left(m.baseUrl, len(m.baseUrl) - 1)
    end while
    fireApi("gcat", "get", "/api/player/video-catalog", "")
    fireApi("gpod", "get", "/api/podcasts/watchlist", "")
    fireApi("gbook", "get", "/api/audiobooks/library", "")
    fireApi("gcoll", "get", "/api/player/collections", "")
    fireApi("gchannels", "get", "/api/player/guide/channels", "")
    fireApi("glineup", "get", "/api/player/guide/lineup", "")
    fireApi("gmchannels", "get", "/api/player/music-channels", "")
    fireApi("gplaylists", "get", "/api/player/playlists", "")
    fireApi("gvplaylists", "get", "/api/player/video-playlists", "")
    buildBar()
    runSearch(true)
end sub

sub saveSession()
    m.session = { query: m.query, filter: m.filter }
end sub

' ------------------------------------------------------------ api plumbing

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

function ssSeqOf(tag as string) as integer
    ' query fetches carry their sequence in the tag
    ' ("music:3"); anything else is -1
    ci = instr(1, tag, ":")
    if ci = 0 then return -1
    rest = mid(tag, ci + 1)
    if not hmIsIntText(rest) then return -1
    return int(val(rest))
end function

function ssTagBase(tag as string) as string
    ci = instr(1, tag, ":")
    if ci = 0 then return tag
    return left(tag, ci - 1)
end function

sub onApiResult(tag as string, outcome as string, data as dynamic)
    base = ssTagBase(tag)
    if base = "music" or base = "musica" or base = "musicb" or base = "musicc" or base = "missing" or base = "resolve" or base = "linkact" or base = "album"
        if ssSeqOf(tag) <> m.querySeq then return
        onQueryResult(base, outcome, data)
        return
    end if
    if outcome = "unauthorized"
        ' only the catalog fetch's revocation unpairs;
        ' the other sources read it as a failure (their
        ' runCatching lands the source empty)
        if tag = "gcat" and not m.revoked
            m.revoked = true
            m.top.deviceRevoked = true
        end if
        return
    end if
    ok = outcome = "success" and data <> invalid
    if tag = "gcat"
        if ok
            ' The parsed body goes to the build task,
            ' which decodes and parses it off this thread
            ' (the render-thread decode was the same
            ' watchdog risk as Home's).
            m.pendingCatalogData = data
            rebuildChannels()
        end if
    else if tag = "gpod"
        if ok
            subs = lnParsePodcastSubs(data)
            if subs <> invalid then m.src.podcasts = subs
        end if
    else if tag = "gbook"
        if ok
            books = lnParseBooks(data)
            if books <> invalid then m.src.books = books
        end if
    else if tag = "gcoll"
        if ok
            m.src.collections = utParseGuideCollections(data)
            ' Collections are a channel-build input; the
            ' pre-task code never rebuilt on this landing,
            ' so late collections silently never reached
            ' the channel candidates.
            rebuildChannels()
        end if
    else if tag = "gchannels"
        if ok
            m.src.saved = utParseSavedChannels(data)
            rebuildChannels()
        end if
    else if tag = "glineup"
        if ok
            m.src.lineup = utParseLineup(data)
            rebuildChannels()
        end if
    else if tag = "gmchannels"
        if ok
            m.src.musicChannels = utParseMusicChannels(data)
            rebuildChannels()
        end if
    else if tag = "gplaylists"
        if ok then m.src.musicPlaylists = muParsePlaylists(data).all
    else if tag = "gvplaylists"
        if ok then m.src.videoPlaylists = seParseVideoPlaylists(data)
    end if
    ' a source landing re-runs the current query (the
    ' runner's sources-change re-submit); on the start
    ' page it re-deals the browse tiles instead
    if hmTrim(m.query) = ""
        buildRows()
    else if not seIsLinkQuery(m.query)
        runLocalAndRender()
    end if
end sub

' rebuildChannels is the request entry: the catalog
' decode, the guide parses and the channel build run
' on a SearchBuildTask, not this thread — together they
' walk the whole catalog, the work that blew the render
' thread's watchdog on Home (Dec 11 2026). It is called
' when a channel-build input lands (the catalog, the
' collections, the saved channels, the lineup, the
' music channels); requests that land while a build is
' running coalesce into one follow-up build with the
' newer snapshot.
sub rebuildChannels()
    ' The in-flight check comes FIRST: during the first
    ' build the no-catalog guard below is always true
    ' (startBuild consumed the pending body and the
    ' decoded catalog only lands in onBuildDone), so a
    ' landing that hit the guard first would be dropped
    ' without ever setting the dirty flag — the build
    ' would apply candidates built from the pre-landing
    ' snapshot and nothing would ever rebuild.
    if m.buildTask <> invalid
        m.buildDirty = true
        return
    end if
    if m.src.catalog = invalid and m.pendingCatalogData = invalid
        m.src.channelCands = []
        return
    end if
    startBuild()
end sub

sub startBuild()
    task = CreateObject("roSGNode", "SearchBuildTask")
    if task = invalid
        ' No task, no channels: fall back to the old
        ' inline build rather than sit on empty sources.
        rebuildChannelsInline()
        return
    end if
    dt = CreateObject("roDateTime")
    m.top.appendChild(task)
    task.observeField("done", "onBuildDone")
    task.base = m.baseUrl
    task.catalogData = m.pendingCatalogData
    task.catalogIn = m.src.catalog
    task.clockIn = m.src.clock
    task.homeItemsIn = m.src.homeItems
    task.musicChannels = m.src.musicChannels
    task.collections = m.src.collections
    task.saved = m.src.saved
    task.lineup = m.src.lineup
    task.nowSec = dt.AsSeconds()
    m.pendingCatalogData = invalid
    m.buildTask = task
    m.buildDirty = false
    task.control = "RUN"
end sub

sub onBuildDone(event as object)
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid then task = m.buildTask
    if task = invalid then return
    if not rkSameNode(task, m.buildTask)
        ' A superseded build (a reset stopped tracking
        ' it): drop it without applying anything.
        m.top.removeChild(task)
        return
    end if
    m.buildTask = invalid
    m.top.removeChild(task)
    ' A revocation that landed mid-build (the catalog
    ' fetch's 401): apply nothing.
    if m.revoked then return
    if task.catalogOut <> invalid then m.src.catalog = task.catalogOut
    m.src.clock = task.clockOut
    m.src.homeItems = task.homeItemsOut
    m.src.channelCands = task.channelCands
    ' the build landing is a source landing: re-run the
    ' current query (or re-deal the start page), exactly
    ' as onApiResult's tail does for the other sources
    rerunQueryTail()
    if m.buildDirty
        rebuildChannels()
        if m.buildTask = invalid
            ' The follow-up ran inline (no task node) or
            ' cleared the candidates: its results landed
            ' after the tail above, so run it again. (The
            ' dirty flag is consumed here — neither of
            ' those paths passes through startBuild, the
            ' only place that clears it.)
            m.buildDirty = false
            rerunQueryTail()
        end if
    end if
end sub

' onApiResult's source-landing tail, shared with the
' build completion: an empty query re-deals the start
' page, a real query re-runs the local search.
sub rerunQueryTail()
    if hmTrim(m.query) = ""
        buildRows()
    else if not seIsLinkQuery(m.query)
        runLocalAndRender()
    end if
end sub

' The pre-task build, kept as the no-task fallback.
sub rebuildChannelsInline()
    if m.pendingCatalogData <> invalid
        m.src.catalog = hmDecodeCatalog(m.pendingCatalogData)
        m.src.clock = utParseGuideClock(m.pendingCatalogData)
        m.src.homeItems = utParseGuideHome(m.pendingCatalogData)
        m.pendingCatalogData = invalid
        seBuildSearchIndex(m.src.catalog)
    end if
    if m.src.catalog = invalid
        m.src.channelCands = []
        return
    end if
    dt = CreateObject("roDateTime")
    nowSec = dt.AsSeconds()
    raw = utBuildRawChannels(m.src.catalog, m.src.homeItems, [], [], m.src.musicChannels, m.src.collections, m.src.saved, m.baseUrl, nowSec * 1000&)
    finished = utFinishChannels(raw, m.src.lineup, [], invalid, nowSec - 1800, nowSec + 14400, m.src.clock.offsetMin, m.baseUrl)
    m.src.channelCands = seChannelCandidates(finished, nowSec)
    seStampChannelText(m.src.channelCands)
end sub

' ------------------------------------------------------------ the runner

sub onDebounce()
    runSearch(true)
end sub

sub onSettle()
    ' a query that sat for 2.5s is remembered (the
    ' runner's settle rule; link queries never are)
    q = hmTrim(m.query)
    if q <> "" and not seIsLinkQuery(q) then rememberQuery(q)
end sub

sub rememberQuery(q as string)
    m.history = seHistoryAdd(m.history, q)
    ssHistorySave(m.history)
    if hmTrim(m.query) = "" then buildRows()
end sub

sub scheduleSearch()
    m.debounce.control = "stop"
    m.debounce.control = "start"
    m.settle.control = "stop"
    m.settle.control = "start"
end sub

sub runSearch(immediate as boolean)
    saveSession()
    q = hmTrim(m.query)
    m.querySeq = m.querySeq + 1
    seq = m.querySeq
    m.topLocked = invalid
    if q = ""
        m.local = invalid
        m.music = invalid
        m.musicPending = false
        m.musicFallback = invalid
        m.missing = []
        m.missingPending = false
        m.link.mode = ""
        buildRows()
        return
    end if
    if seIsLinkQuery(q)
        m.local = invalid
        m.music = invalid
        m.musicPending = false
        m.musicFallback = invalid
        m.missing = []
        m.missingPending = false
        url = seFindLink(q)
        if m.link.url <> url or m.link.mode = ""
            m.link = { mode: "loading", url: url, data: invalid, note: "", busy: "" }
            fireApi("resolve:" + iplIntStr(seq), "post", "/api/links/resolve", seResolveBody(url))
        end if
        buildRows()
        return
    end if
    m.link.mode = ""
    runLocalAndRender()
    ql = lcase(q)
    if len(ql) >= 2
        m.musicPending = true
        m.musicFallback = invalid
        m.missingPending = true
        fireApi("music:" + iplIntStr(seq), "get", "/api/library/v2/quick-search?q=" + hmUrlEncode(q) + "&artists=12&albums=12&songs=20", "")
        fireApi("missing:" + iplIntStr(seq), "get", "/api/video/search?q=" + hmUrlEncode(q), "")
    else
        m.music = invalid
        m.musicPending = false
        m.musicFallback = invalid
        m.missing = []
        m.missingPending = false
    end if
    buildRows()
end sub

sub runLocalAndRender()
    sources = {
        channels: m.src.channelCands,
        videoPlaylists: m.src.videoPlaylists,
        musicPlaylists: m.src.musicPlaylists,
        movies: [], shows: [], youtube: [], podcasts: m.src.podcasts, books: m.src.books
    }
    if m.src.catalog <> invalid
        sources.movies = m.src.catalog.movies
        sources.shows = m.src.catalog.shows
        sources.youtube = m.src.catalog.youtube
    end if
    m.local = seLocalSearch(sources, m.query)
    buildRows()
end sub

sub onQueryResult(base as string, outcome as string, data as dynamic)
    if base = "music"
        if outcome = "success" and data <> invalid
            m.music = {
                artists: muParseArtistsPage(data).items,
                albums: muParseAlbumsPage(data).items,
                songs: muParseSongsPage(data).items
            }
            m.musicPending = false
            m.musicFallback = invalid
            buildRows()
        else
            ' the quick-search failure fallback: the
            ' three page fetches, same limits
            seq = m.querySeq
            q = hmUrlEncode(hmTrim(m.query))
            m.musicFallback = seFallbackStart()
            fireApi("musica:" + iplIntStr(seq), "get", "/api/library/v2/artists?search=" + q + "&limit=12", "")
            fireApi("musicb:" + iplIntStr(seq), "get", "/api/library/v2/albums?search=" + q + "&limit=12", "")
            fireApi("musicc:" + iplIntStr(seq), "get", "/api/library/v2/songs?search=" + q + "&limit=20", "")
            if m.music = invalid then m.music = { artists: [], albums: [], songs: [] }
        end if
        return
    end if
    if base = "musica" or base = "musicb" or base = "musicc"
        if m.music = invalid then m.music = { artists: [], albums: [], songs: [] }
        if outcome = "success" and data <> invalid
            if base = "musica" then m.music.artists = muParseArtistsPage(data).items
            if base = "musicb" then m.music.albums = muParseAlbumsPage(data).items
            if base = "musicc" then m.music.songs = muParseSongsPage(data).items
        end if
        ' the fallback settles only when ALL THREE pages
        ' have landed (or failed): Android awaits the
        ' three fetches and emits one combined result,
        ' so a partial arrival just fills its slot in
        ' m.music and the rows build once, at the end
        if m.musicFallback = invalid then m.musicFallback = seFallbackStart()
        if seFallbackLanded(m.musicFallback, base)
            m.musicPending = false
            buildRows()
        end if
        return
    end if
    if base = "missing"
        m.missingPending = false
        if outcome = "success" and data <> invalid
            ownedM = {}
            ownedS = {}
            if m.local <> invalid
                for each mv in m.local.movies
                    if mv.tmdbId > 0 then ownedM[iplIntStr(mv.tmdbId)] = true
                end for
                for each sh in m.local.shows
                    if sh.tmdbId > 0 then ownedS[iplIntStr(sh.tmdbId)] = true
                end for
            end if
            m.missing = seMissingFilter(seParseMissing(data), ownedM, ownedS)
        end if
        buildRows()
        return
    end if
    if base = "resolve"
        if outcome = "success" and data <> invalid
            link = seParseResolvedLink(data)
            if link = invalid
                m.link.mode = "failed"
                m.link.note = "Couldn't read that link."
            else if not link.available
                m.link.mode = "failed"
                if link.error <> "" then m.link.note = link.error else m.link.note = "Couldn't read that link."
            else
                m.link.mode = "ready"
                m.link.data = link
            end if
        else if outcome = "success"
            ' a 2xx whose body isn't the link payload:
            ' the client's decode error lands here
            m.link.mode = "failed"
            m.link.note = "Couldn't read that link."
        else if outcome = "http_error"
            errText = seHttpErrorText(m.lastHttpCode, m.lastResponseBody)
            m.link.mode = "failed"
            if seLinksMissing(m.lastHttpCode, errText)
                m.link.note = "This server doesn't read links yet. Update SoulSync to use them."
            else
                m.link.note = errText
            end if
        else
            m.link.mode = "failed"
            m.link.note = "Couldn't reach SoulSync."
        end if
        buildRows()
        return
    end if
    if base = "album"
        m.link.busy = ""
        played = false
        if outcome = "success" and data <> invalid
            det = muParseAlbumDetail(data)
            if det <> invalid
                cover = hmResolveArtwork(m.baseUrl, det.imageUrl)
                if cover = "" then cover = hmAlbumArtwork(m.baseUrl, det.id)
                playables = muPlayableTracks(m.baseUrl, det, cover)
                if playables.Count() > 0
                    rest = []
                    for i = 1 to playables.Count() - 1
                        rest.Push(playables[i])
                    end for
                    m.top.playRequest = muPlayRequest(playables[0], rest, "watch")
                    played = true
                end if
            end if
        end if
        if not played then m.link.note = "Couldn't load the album's songs"
        buildRows()
        return
    end if
    if base = "linkact"
        action = m.link.busy
        m.link.busy = ""
        if outcome = "success" and data <> invalid
            r = seParseLinkActionResult(data)
            m.link.note = seLinkQueued(action, r.added, r.updated, r.total)
        else if outcome = "http_error"
            m.link.note = seHttpErrorText(m.lastHttpCode, m.lastResponseBody)
        else
            m.link.note = "Couldn't reach SoulSync."
        end if
        buildRows()
        return
    end if
end sub

' ------------------------------------------------------------ history (device-local)

function ssHistoryLoad() as object
    sec = CreateObject("roRegistrySection", "soulsync_search")
    if sec = invalid then return []
    v = sec.Read("recent")
    if v = invalid then return []
    return seHistoryParse(v)
end function

sub ssHistorySave(history as object)
    sec = CreateObject("roRegistrySection", "soulsync_search")
    if sec = invalid then return
    sec.Write("recent", seHistorySerialize(history))
    sec.Flush()
end sub

' ------------------------------------------------------------ helpers

' Android's tracked group label (SearchGroupLabel): the
' words uppercased with a hair space between the letters
' (the sidebar's tracking idiom — Roku labels have no
' letterSpacing)
function ssTracked(text as string) as string
    t = ucase(text)
    out = ""
    for i = 1 to len(t)
        if i > 1 then out = out + chr(8202)
        out = out + mid(t, i, 1)
    end for
    return out
end function

' a measured pill in Android's chip dress: a quiet fill,
' a hairline ring, and the dpad focus look (an accent-
' light wash + a white rim) carried on the node for
' ssStyleChip. The text is measured, never estimated.
' kind: "tab" (the filter chips), "pill" (actions),
' "ghost" (a text-only action — Clear)
function ssChip(x as integer, y as integer, text as string, sp as float, weight as string, h as integer, padH as integer, kind as string) as object
    w = uiTextWidth(text, sp, weight) + padH * 2
    g = uiGroup(x, y)
    fill = uiRound(0, 0, w, h, h \ 2, "0xFFFFFF12")
    g.appendChild(fill)
    wash = uiRound(0, 0, w, h, h \ 2, thAlpha(m.theme.accent_light, "24"))
    wash.visible = false
    g.appendChild(wash)
    ring = uiRing(0, 0, w, h, h \ 2, 2, "0xFFFFFF1F")
    g.appendChild(ring)
    lab = uiLabel(text, 0, 0, w, h, sp, weight, m.theme.text_soft, "center")
    g.appendChild(lab)
    return { group: g, fill: fill, wash: wash, ring: ring, label: lab, x: x, w: w, kind: kind, sel: false }
end function

' a chip's dress per state (applySearchFocus calls
' this): a selected tab rests solid white with ink
' words (Android's selected filter chip) and takes an
' accent rim under focus; an unselected one rests at
' white 0.07 with a white 0.12 hairline and TextSoft
' words, and focus adds the dpad wash + white rim
sub ssStyleChip(nd as object, focused as boolean)
    if nd.sel
        uiTint(nd.fill, "0xFFFFFFFF")
        nd.label.color = m.theme.ink
        nd.wash.visible = false
        if focused then uiTint(nd.ring, m.theme.accent) else uiTint(nd.ring, "0xFFFFFFFF")
    else
        if nd.kind = "ghost" then uiTint(nd.fill, "0xFFFFFF00") else uiTint(nd.fill, "0xFFFFFF12")
        if focused
            uiTint(nd.ring, "0xFFFFFFFF")
            nd.wash.visible = true
        else
            uiTint(nd.ring, "0xFFFFFF1F")
            nd.wash.visible = false
        end if
    end if
end sub

' one media card in Android's shape system (PosterCard /
' SquareMediaCard / WideMediaCard): the art at its
' kind's size with r10 corners, a Line hairline at rest,
' and — focused — the white rim and the 1.06 lift on
' the whole cell, words and all (applySearchFocus
' scales the cell group, Detail/Library's idiom).
' kind: "poster" 272x408, "wide" 448x252, "square"
' 280x280, "artist" the 216 medallion in its 236
' column. badge is the on-art chip (a movie's rating, a
' show's episode count); cornerMark is the not-in-
' library amber disc.
function ssCardCell(kind as string, item as object, x as integer, artUrl as string, titleText as string, subText as string, badge as string, badgeTone as string, progress as float, fallbackIcon as string, cornerMark as boolean) as object
    artW = 272
    artH = 408
    rad = 20
    if kind = "wide"
        artW = 448
        artH = 252
    else if kind = "square"
        artW = 280
        artH = 280
    else if kind = "artist"
        artW = 216
        artH = 216
        rad = 108
    end if
    cellW = artW
    artX = 0
    artY = 0
    if kind = "artist"
        cellW = 236
        artX = 10
        artY = 8
    end if
    cell = uiGroup(x, 0)
    art = uiArt(artUrl, artX, artY, artW, artH, rad, m.theme.panel_solid)
    cell.appendChild(art.group)
    if artUrl = "" and fallbackIcon <> ""
        isz = 64
        if kind = "artist" then isz = 72
        cell.appendChild(uiIcon(fallbackIcon, artX + (artW - isz) \ 2, artY + (artH - isz) \ 2, isz, m.theme.text_secondary))
    end if
    if kind = "wide"
        ' WideMediaCard's shade: clear at the middle,
        ' the canvas at 0.7 over the bottom
        cell.appendChild(uiGradient("grad_v_ease", artX, artY, artW, artH, thAlpha(m.theme.bg, "B3")))
    end if
    restColor = m.theme.line
    if kind = "artist" then restColor = m.theme.line_strong
    cell.appendChild(uiRing(artX, artY, artW, artH, rad, 2, restColor))
    ring = uiRing(artX, artY, artW, artH, rad, 5, "0xFFFFFFFF")
    ring.visible = false
    cell.appendChild(ring)
    if badge <> ""
        bw = uiTextWidth(badge, 10, "bold") + 24
        chip = uiGroup(artX + artW - 12 - bw, artY + artH - 12 - 32)
        chip.appendChild(uiRound(0, 0, bw, 32, 12, "0x07070AD6"))
        chip.appendChild(uiRing(0, 0, bw, 32, 12, 2, m.theme.line))
        tone = m.theme.accent_light
        if badgeTone = "warning" then tone = m.theme.warning
        chip.appendChild(uiLabel(badge, 0, 0, bw, 32, 10, "bold", tone, "center"))
        cell.appendChild(chip)
    end if
    if cornerMark
        mark = uiGroup(artX + artW - 12 - 42, artY + 12)
        mark.appendChild(uiRound(0, 0, 42, 42, 21, "0xF59E0BFF"))
        mark.appendChild(uiRing(0, 0, 42, 42, 21, 3, "0x00000073"))
        mark.appendChild(uiIcon("add", 7, 7, 28, "0x14110AFF"))
        cell.appendChild(mark)
    end if
    if progress >= 0
        cell.appendChild(uiRect(artX, artY + artH - 6, artW, 6, "0x000000B3"))
        cell.appendChild(uiRect(artX, artY + artH - 6, int(artW * progress), 6, m.theme.accent_light))
    end if
    titleY = artY + artH + 14
    tAlign = "left"
    if kind = "artist" then tAlign = "center"
    cell.appendChild(uiLabel(titleText, 0, titleY, cellW, 32, 13, "semibold", m.theme.text_primary, tAlign))
    if subText <> "" then cell.appendChild(uiLabel(subText, 0, titleY + 34, cellW, 28, 11, "regular", m.theme.text_secondary, tAlign))
    cell.scaleRotateCenter = [artX + artW \ 2, artY + artH \ 2]
    return { group: cell, ring: ring, x: x, item: item, scalable: true }
end function

' a rail's body: the cards' row under its header,
' clipped to the frame. Android's MediaRail pads
' 10 dp around the cards; the pad lives inside the
' clip (a pad group above the scrolled inner, so the
' focus pass can slide the inner freely) and the
' clip carries that 10 dp as headroom above and
' below the cards, so a focused cell's 1.06 scale
' fits inside the clip whole
function ssRail(topY as integer, cellH as integer) as object
    g = uiGroup(0, topY)
    m.rowsGroup.appendChild(g)
    clip = uiGroup(0, 0)
    clip.clippingRect = [0, 0, 1920, cellH + 40]
    g.appendChild(clip)
    pad = uiGroup(0, 20)
    clip.appendChild(pad)
    inner = uiGroup(0, 0)
    pad.appendChild(inner)
    return { group: g, inner: inner }
end function

' a SectionHeader as a row of its own: 17 sp Bold at
' the rail edge, and — when the rail has one — its
' action ("N found") as a stop at the right edge,
' Android's accent-light text button folded into the
' header row (the port's rows carry the header so the
' action keeps its own stop, as the old "N found" row
' had)
function ssSectionRow(y as integer, text as string, actionText as string, filterKey as string) as object
    g = uiGroup(0, y)
    m.rowsGroup.appendChild(g)
    g.appendChild(uiLabel(text, 96, 12, 1200, 42, 17, "bold", m.theme.text_primary, "left"))
    if actionText = ""
        return { id: "hdr-" + filterKey, kind: "none", height: 66, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 }
    end if
    inner = uiGroup(0, 0)
    g.appendChild(inner)
    chip = ssChip(0, 7, actionText, 13, "semibold", 52, 20, "pill")
    chip.label.color = m.theme.accent_light
    chip.group.translation = [1872 - chip.w, 7]
    chip.x = 1872 - chip.w
    inner.appendChild(chip.group)
    chip.def = { id: "seefilter", key: filterKey }
    return { id: "head-" + filterKey, kind: "pills", height: 66, group: g, inner: inner, nodes: [chip], items: [], focusIdx: 0, top: y, cellW: 0 }
end function

' a plain line of words as a row (the group labels'
' quieter kin: the no-matches line, a link note)
function ssTextRow(y as integer, rowId as string, text as string, sp as float, weight as string, color as string, height as integer) as object
    g = uiGroup(0, y)
    m.rowsGroup.appendChild(g)
    if text <> "" then g.appendChild(uiLabel(text, 48, 0, 1500, height, sp, weight, color, "left"))
    return { id: rowId, kind: "none", height: height, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 }
end function

' a SearchGroupLabel as a row: tracked, uppercased,
' 11 sp ExtraBold in TextSecondary
function ssGroupRow(y as integer, text as string) as object
    g = uiGroup(0, y)
    m.rowsGroup.appendChild(g)
    g.appendChild(uiLabel(ssTracked(text), 48, 12, 1400, 28, 11, "extrabold", m.theme.text_secondary, "left"))
    return { id: "group-" + text, kind: "none", height: 52, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 }
end function

' ------------------------------------------------------------ the bar

' the SearchField, TV face: a focusable pill 50 dp
' tall, PanelSolid with a LineStrong hairline, the
' search icon in AccentLight, and — when a query
' stands — the clear as its own 46 dp circle beside
' it. Under it, the searching line (AccentLight at
' 0.7, in space that's always there). The bar's stops
' carry their fill / wash / ring for applySearchFocus.
sub buildBar()
    while m.barGroup.getChildCount() > 0
        m.barGroup.removeChildIndex(0)
    end while
    m.barNodes = []
    q = hmTrim(m.query)
    barW = 1688
    if q <> "" then barW = 1576
    g = uiGroup(48, 20)
    fill = uiRound(0, 0, barW, 100, 50, m.theme.panel_solid)
    g.appendChild(fill)
    wash = uiRound(0, 0, barW, 100, 50, thAlpha(m.theme.accent_light, "24"))
    wash.visible = false
    g.appendChild(wash)
    ring = uiRing(0, 0, barW, 100, 50, 2, m.theme.line_strong)
    g.appendChild(ring)
    g.appendChild(uiIcon("search", 36, 30, 40, m.theme.accent_light))
    text = q
    tColor = "0xFFFFFFFF"
    tWeight = "semibold"
    if text = ""
        text = "Press OK to search everything…"
        tColor = m.theme.text_secondary
        tWeight = "regular"
    end if
    lab = uiLabel(text, 100, 0, barW - 136, 100, 16, tWeight, tColor, "left")
    g.appendChild(lab)
    m.barGroup.appendChild(g)
    m.barNodes.Push({ group: g, fill: fill, wash: wash, ring: ring, label: lab, def: { id: "query" }, x: 48, w: barW })
    if q <> ""
        cg = uiGroup(1644, 24)
        cfill = uiRound(0, 0, 92, 92, 46, m.theme.panel_solid)
        cg.appendChild(cfill)
        cwash = uiRound(0, 0, 92, 92, 46, thAlpha(m.theme.accent_light, "24"))
        cwash.visible = false
        cg.appendChild(cwash)
        cring = uiRing(0, 0, 92, 92, 46, 2, m.theme.line_strong)
        cg.appendChild(cring)
        cg.appendChild(uiIcon("close", 26, 26, 40, "0xFFFFFFFF"))
        m.barGroup.appendChild(cg)
        m.barNodes.Push({ group: cg, fill: cfill, wash: cwash, ring: cring, label: invalid, def: { id: "clear" }, x: 1644, w: 92 })
    end if
    busy = m.musicPending or m.missingPending or m.link.mode = "loading"
    if busy and q <> ""
        m.barGroup.appendChild(uiRound(96, 122, 1592, 6, 3, thAlpha(m.theme.accent_light, "B3")))
    end if
    applySearchFocus()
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
    q = hmTrim(m.query)
    y = 0
    if m.link.mode <> ""
        for each r in buildLinkRows(y)
            m.rows.Push(r)
            y = r.top + r.height + 16
        end for
    else if q = ""
        for each r in buildStartRows(y)
            m.rows.Push(r)
            y = r.top + r.height + 16
        end for
    else
        for each r in buildResultRows(y)
            m.rows.Push(r)
            y = r.top + r.height + 16
        end for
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
    if not restored
        for ri = 0 to m.rows.Count() - 1
            if m.rows[ri].nodes.Count() > 0
                m.focusRowIdx = ri
                exit for
            end if
        end for
    end if
    buildBar()
end sub

function buildStartRows(y as integer) as object
    rows = []
    cy = y
    if m.history.Count() > 0
        rows.Push(ssGroupRow(cy, "Recent searches"))
        cy = cy + 52 + 12
        for each h in m.history
            rows.Push(ssRecentRow(cy, h))
            cy = cy + 96 + 12
        end for
        ' Clear: Android sets it at the right of the
        ' "Recent searches" label, a quiet text button;
        ' the port's rows keep it as its own stop under
        ' the list, right-aligned to the same edge
        g = uiGroup(0, cy)
        m.rowsGroup.appendChild(g)
        inner = uiGroup(0, 0)
        g.appendChild(inner)
        chip = ssChip(0, 0, "Clear", 13, "regular", 52, 20, "ghost")
        chip.group.translation = [1872 - chip.w, 0]
        chip.x = 1872 - chip.w
        inner.appendChild(chip.group)
        chip.def = { id: "clearhistory" }
        rows.Push({ id: "clearhist", kind: "pills", height: 52, group: g, inner: inner, nodes: [chip], items: [], focusIdx: 0, top: cy, cellW: 0 })
        cy = cy + 52 + 16
    end if
    ' browse tiles: video kinds only when the catalog
    ' has any; music always; podcasts / books when
    ' their sources hold anything
    tiles = []
    kinds = { movies: false, shows: false, youtube: false }
    if m.src.catalog <> invalid then kinds = m.src.catalog.kinds
    if kinds.movies or kinds.shows or kinds.youtube
        tiles.Push({ destination: "Movies", label: "Movies", icon: "movie" })
        tiles.Push({ destination: "Tv", label: "TV", icon: "tv" })
        tiles.Push({ destination: "YouTube", label: "YouTube", icon: "smart_display" })
    end if
    tiles.Push({ destination: "Music", label: "Music", icon: "music_note" })
    if m.src.podcasts.Count() > 0 then tiles.Push({ destination: "Podcasts", label: "Podcasts", icon: "podcasts" })
    if m.src.books.Count() > 0 then tiles.Push({ destination: "Audiobooks", label: "Audiobooks", icon: "menu_book" })
    rows.Push(ssGroupRow(cy, "Browse"))
    cy = cy + 52 + 12
    ' Android deals the tiles four to a row (its TV
    ' grid); a second row of tiles is its own stop row
    rowIdx = 0
    while rowIdx < tiles.Count()
        chunk = []
        for ci = rowIdx to tiles.Count() - 1
            if chunk.Count() < 4 then chunk.Push(tiles[ci])
        end for
        g = uiGroup(0, cy)
        m.rowsGroup.appendChild(g)
        inner = uiGroup(0, 0)
        g.appendChild(inner)
        nodes = []
        x = 48
        for each t in chunk
            nd = ssTileCell(t, x)
            inner.appendChild(nd.group)
            nodes.Push(nd)
            x = x + 438 + 24
        end for
        rid = "browse"
        if rowIdx > 0 then rid = "browse2"
        rows.Push({ id: rid, kind: "cards", height: 116, group: g, inner: inner, nodes: nodes, items: chunk, focusIdx: 0, top: cy, cellW: 438, edgeL: 48 })
        cy = cy + 116 + 12
        rowIdx = rowIdx + 4
    end while
    return rows
end function

' a recent search (SearchStart's row): 48 dp tall, no
' fill at rest — the History icon and the words on the
' page's own ground; focused it takes the dpad wash +
' rim, carried as one group in the node's ring slot
function ssRecentRow(y as integer, titleText as string) as object
    g = uiGroup(0, y)
    m.rowsGroup.appendChild(g)
    focusG = uiGroup(48, 0)
    focusG.appendChild(uiRound(0, 0, 1688, 96, 20, thAlpha(m.theme.accent_light, "24")))
    focusG.appendChild(uiRing(0, 0, 1688, 96, 20, 4, "0xFFFFFFE0"))
    focusG.visible = false
    g.appendChild(focusG)
    g.appendChild(uiIcon("history", 48, 30, 36, m.theme.text_secondary))
    g.appendChild(uiLabel(titleText, 112, 0, 1700, 96, 16, "regular", m.theme.text_primary, "left"))
    nd = { group: g, ring: focusG, x: 48, item: { title: titleText } }
    return { id: "recent", kind: "cards", height: 96, group: g, inner: g, nodes: [nd], items: [nd.item], focusIdx: 0, top: y, cellW: 1688 }
end function

' a browse tile (SearchStart's BrowseTile): a white
' wash (Android's 0.06 -> 0.02 gradient, flat here)
' with a Line hairline, the section's icon in an
' accent chip, the label at 15 sp SemiBold
function ssTileCell(item as object, x as integer) as object
    cell = uiGroup(x, 0)
    cell.appendChild(uiRound(0, 0, 438, 116, 28, "0xFFFFFF0D"))
    cell.appendChild(uiRing(0, 0, 438, 116, 28, 2, m.theme.line))
    focusG = uiGroup(0, 0)
    focusG.appendChild(uiRound(0, 0, 438, 116, 28, thAlpha(m.theme.accent_light, "24")))
    focusG.appendChild(uiRing(0, 0, 438, 116, 28, 4, "0xFFFFFFE0"))
    focusG.visible = false
    cell.appendChild(focusG)
    cell.appendChild(uiRound(24, 24, 68, 68, 20, thAlpha(m.theme.accent, "29")))
    cell.appendChild(uiIcon(item.icon, 39, 39, 38, m.theme.accent_light))
    cell.appendChild(uiLabel(item.label, 116, 0, 306, 116, 15, "semibold", m.theme.text_primary, "left"))
    return { group: cell, ring: focusG, x: x, item: item }
end function

function buildResultRows(y as integer) as object
    rows = []
    cy = y
    if m.local = invalid then return rows
    counts = seCounts(m.local, m.music, m.missing)
    tabs = seTabs(counts)
    if tabs.Count() > 1
        g = uiGroup(0, cy)
        m.rowsGroup.appendChild(g)
        inner = uiGroup(0, 0)
        g.appendChild(inner)
        nodes = []
        x = 48
        focusIdx = 0
        for i = 0 to tabs.Count() - 1
            chip = ssChip(x, 0, tabs[i].label, 12.5, "bold", 58, 28, "tab")
            inner.appendChild(chip.group)
            chip.def = { id: "tab", key: tabs[i].key }
            chip.sel = (tabs[i].key = m.filter)
            nodes.Push(chip)
            if tabs[i].key = m.filter then focusIdx = i
            x = x + chip.w + 16
        end for
        rows.Push({ id: "tabs", kind: "pills", height: 58, group: g, inner: inner, nodes: nodes, items: tabs, focusIdx: focusIdx, top: cy, cellW: 0 })
        cy = cy + 58 + 16
    end if
    if counts.total = 0 and not m.musicPending and not m.missingPending
        rows.Push(ssTextRow(cy, "nomatch", "No matches for " + chr(34) + hmTrim(m.query) + chr(34) + ".", 16, "regular", m.theme.text_soft, 52))
        return rows
    end if
    f = m.filter
    ' the top result (All only), locked once focused so
    ' late music never swaps it under the user
    if f = "all"
        top = invalid
        if m.topLocked <> invalid and m.topLocked.query = hmTrim(m.query) then top = m.topLocked.cand
        if top = invalid then top = seTopResult(m.local, m.music, m.query)
        if top <> invalid
            rows.Push(ssSectionRow(cy, "Top Result", "", "top"))
            cy = cy + 66 + 16
            topRow = ssTopRow(cy, top)
            rows.Push(topRow)
            cy = cy + topRow.height + 16
        end if
    end if
    if (f = "all" or f = "channels") and m.local.channels.Count() > 0
        act = ""
        if f = "all" and m.local.channels.Count() > 6 then act = iplIntStr(m.local.channels.Count()) + " found"
        rows.Push(ssSectionRow(cy, "Live Channels", act, "channels"))
        cy = cy + 66 + 16
        rail = ssRail(cy, 328)
        nodes = []
        x = 96
        for each ch in m.local.channels
            nd = ssCardCell("wide", ch, x, ch.artwork, ch.name, "CH " + iplIntStr(ch.number) + " · " + ch.programTitle, "", "", -1.0, "", false)
            rail.inner.appendChild(nd.group)
            nodes.Push(nd)
            x = x + 448 + 32
        end for
        rows.Push({ id: "channels", kind: "cards", height: 40 + 328, group: rail.group, inner: rail.inner, nodes: nodes, items: m.local.channels, focusIdx: 0, top: cy, cellW: 448 })
        cy = cy + 40 + 328 + 16
    end if
    if (f = "all" or f = "playlists") and counts.playlists > 0
        act = ""
        if f = "all" and counts.playlists > 6 then act = iplIntStr(counts.playlists) + " found"
        rows.Push(ssSectionRow(cy, "Playlists", act, "playlists"))
        cy = cy + 66 + 16
        rail = ssRail(cy, 328)
        nodes = []
        x = 96
        for each p in m.local.videoPlaylists
            item = { kind: "video", data: p }
            noun = "videos"
            if p.itemCount = 1 then noun = "video"
            nd = ssCardCell("wide", item, x, hmResolveArtwork(m.baseUrl, p.coverArtwork), p.name, "Video playlist · " + iplIntStr(p.itemCount) + " " + noun, "", "", -1.0, "", false)
            rail.inner.appendChild(nd.group)
            nodes.Push(nd)
            x = x + 448 + 32
        end for
        for each p in m.local.musicPlaylists
            item = { kind: "music", data: p }
            art = ""
            if p.imageUrl <> "" then art = hmResolveArtwork(m.baseUrl, p.imageUrl)
            if art = "" and p.coverTiles.Count() > 0 then art = hmResolveArtwork(m.baseUrl, p.coverTiles[0])
            noun = "tracks"
            if p.trackCount = 1 then noun = "track"
            nd = ssCardCell("wide", item, x, art, p.name, "Music playlist · " + iplIntStr(p.trackCount) + " " + noun, "", "", -1.0, "", false)
            rail.inner.appendChild(nd.group)
            nodes.Push(nd)
            x = x + 448 + 32
        end for
        rows.Push({ id: "playlists", kind: "cards", height: 40 + 328, group: rail.group, inner: rail.inner, nodes: nodes, items: [], focusIdx: 0, top: cy, cellW: 448 })
        cy = cy + 40 + 328 + 16
    end if
    if (f = "all" or f = "movies") and m.local.movies.Count() > 0
        act = ""
        if f = "all" and m.local.movies.Count() > 6 then act = iplIntStr(m.local.movies.Count()) + " found"
        rows.Push(ssSectionRow(cy, "Movies", act, "movies"))
        cy = cy + 66 + 16
        rail = ssRail(cy, 484)
        nodes = []
        x = 96
        for each mv in m.local.movies
            badge = ""
            if mv.rating >= 0 then badge = "★ " + hmFormatRating1(mv.rating)
            subTxt = ""
            if mv.year > 0 then subTxt = iplIntStr(mv.year)
            nd = ssCardCell("poster", mv, x, hmMoviePoster(m.baseUrl, mv.id), mv.title, subTxt, badge, "warning", -1.0, "movie", false)
            rail.inner.appendChild(nd.group)
            nodes.Push(nd)
            x = x + 272 + 32
        end for
        rows.Push({ id: "movies", kind: "cards", height: 40 + 484, group: rail.group, inner: rail.inner, nodes: nodes, items: m.local.movies, focusIdx: 0, top: cy, cellW: 272 })
        cy = cy + 40 + 484 + 16
    end if
    if (f = "all" or f = "tv") and m.local.shows.Count() > 0
        act = ""
        if f = "all" and m.local.shows.Count() > 6 then act = iplIntStr(m.local.shows.Count()) + " found"
        rows.Push(ssSectionRow(cy, "TV Shows", act, "tv"))
        cy = cy + 66 + 16
        rail = ssRail(cy, 484)
        nodes = []
        x = 96
        for each sh in m.local.shows
            subTxt = sh.network
            if subTxt = "" and sh.year > 0 then subTxt = iplIntStr(sh.year)
            badge = ""
            if sh.episodeCount > 0 then badge = iplIntStr(sh.episodeCount) + " eps"
            nd = ssCardCell("poster", sh, x, hmShowPoster(m.baseUrl, sh.id), sh.title, subTxt, badge, "accent", -1.0, "movie", false)
            rail.inner.appendChild(nd.group)
            nodes.Push(nd)
            x = x + 272 + 32
        end for
        rows.Push({ id: "shows", kind: "cards", height: 40 + 484, group: rail.group, inner: rail.inner, nodes: nodes, items: m.local.shows, focusIdx: 0, top: cy, cellW: 272 })
        cy = cy + 40 + 484 + 16
    end if
    if (f = "all" or f = "music") and m.music <> invalid
        if m.music.artists.Count() > 0
            rows.Push(ssSectionRow(cy, "Artists", "", "artists"))
            cy = cy + 66 + 16
            rail = ssRail(cy, 300)
            nodes = []
            x = 96
            for each a in m.music.artists
                noun = "albums"
                if a.albumCount = 1 then noun = "album"
                nd = ssCardCell("artist", a, x, hmResolveArtwork(m.baseUrl, a.imageUrl), a.name, iplIntStr(a.albumCount) + " " + noun, "", "", -1.0, "person", false)
                rail.inner.appendChild(nd.group)
                nodes.Push(nd)
                x = x + 236 + 32
            end for
            rows.Push({ id: "artists", kind: "cards", height: 40 + 300, group: rail.group, inner: rail.inner, nodes: nodes, items: m.music.artists, focusIdx: 0, top: cy, cellW: 236 })
            cy = cy + 40 + 300 + 16
        end if
        if m.music.albums.Count() > 0
            rows.Push(ssSectionRow(cy, "Albums", "", "albums"))
            cy = cy + 66 + 16
            rail = ssRail(cy, 356)
            nodes = []
            x = 96
            for each a in m.music.albums
                subTxt = a.artistName
                if a.year > 0
                    if subTxt <> "" then subTxt = subTxt + " · " + iplIntStr(a.year) else subTxt = iplIntStr(a.year)
                end if
                art = ""
                if a.imageUrl <> "" then art = hmResolveArtwork(m.baseUrl, a.imageUrl) else art = hmAlbumArtwork(m.baseUrl, a.id)
                nd = ssCardCell("square", a, x, art, a.title, subTxt, "", "", -1.0, "music_note", false)
                rail.inner.appendChild(nd.group)
                nodes.Push(nd)
                x = x + 280 + 32
            end for
            rows.Push({ id: "albums", kind: "cards", height: 40 + 356, group: rail.group, inner: rail.inner, nodes: nodes, items: m.music.albums, focusIdx: 0, top: cy, cellW: 280 })
            cy = cy + 40 + 356 + 16
        end if
        if m.music.songs.Count() > 0
            rows.Push(ssSectionRow(cy, "Songs", "", "songs"))
            cy = cy + 66 + 16
            for si = 0 to m.music.songs.Count() - 1
                rows.Push(ssSongRow(cy, m.music.songs[si], si = m.music.songs.Count() - 1))
                cy = cy + 132 + 16
            end for
        end if
    end if
    if (f = "all" or f = "youtube") and m.local.youtube.Count() > 0
        rows.Push(ssSectionRow(cy, "YouTube", "", "youtube"))
        cy = cy + 66 + 16
        rail = ssRail(cy, 328)
        nodes = []
        x = 96
        for each v in m.local.youtube
            nd = ssCardCell("wide", v, x, hmResolveArtwork(m.baseUrl, v.thumbnailUrl), v.title, v.channelTitle, "", "", v.progress, "", false)
            rail.inner.appendChild(nd.group)
            nodes.Push(nd)
            x = x + 448 + 32
        end for
        rows.Push({ id: "youtube", kind: "cards", height: 40 + 328, group: rail.group, inner: rail.inner, nodes: nodes, items: m.local.youtube, focusIdx: 0, top: cy, cellW: 448 })
        cy = cy + 40 + 328 + 16
    end if
    if (f = "all" or f = "podcasts") and m.local.podcasts.Count() > 0
        rows.Push(ssSectionRow(cy, "Podcasts", "", "podcasts"))
        cy = cy + 66 + 16
        rail = ssRail(cy, 356)
        nodes = []
        x = 96
        for each p in m.local.podcasts
            nd = ssCardCell("square", p, x, hmResolveArtwork(m.baseUrl, p.artworkUrl), p.title, p.author, "", "", -1.0, "podcasts", false)
            rail.inner.appendChild(nd.group)
            nodes.Push(nd)
            x = x + 280 + 32
        end for
        rows.Push({ id: "podcasts", kind: "cards", height: 40 + 356, group: rail.group, inner: rail.inner, nodes: nodes, items: m.local.podcasts, focusIdx: 0, top: cy, cellW: 280 })
        cy = cy + 40 + 356 + 16
    end if
    if (f = "all" or f = "audiobooks") and m.local.books.Count() > 0
        rows.Push(ssSectionRow(cy, "Audiobooks", "", "audiobooks"))
        cy = cy + 66 + 16
        rail = ssRail(cy, 356)
        nodes = []
        x = 96
        for each b in m.local.books
            art = b.coverUrl
            if art = "" then art = hmAudiobookCover(m.baseUrl, b.asin) else art = hmResolveArtwork(m.baseUrl, art)
            nd = ssCardCell("square", b, x, art, b.title, b.author, "", "", -1.0, "headphones", false)
            rail.inner.appendChild(nd.group)
            nodes.Push(nd)
            x = x + 280 + 32
        end for
        rows.Push({ id: "books", kind: "cards", height: 40 + 356, group: rail.group, inner: rail.inner, nodes: nodes, items: m.local.books, focusIdx: 0, top: cy, cellW: 280 })
        cy = cy + 40 + 356 + 16
    end if
    if (f = "all" or f = "request") and m.missing.Count() > 0
        act = ""
        if f = "all" and m.missing.Count() > 6 then act = iplIntStr(m.missing.Count()) + " to request"
        rows.Push(ssSectionRow(cy, "Not in your library", act, "request"))
        cy = cy + 66 + 16
        rail = ssRail(cy, 484)
        nodes = []
        x = 96
        for each e in m.missing
            kindLabel = "Movie"
            if e.kind = "show" then kindLabel = "TV"
            subTxt = kindLabel
            if e.yearText <> "" then subTxt = subTxt + " · " + e.yearText
            art = hmResolveArtwork(m.baseUrl, e.poster)
            nd = ssCardCell("poster", e, x, art, e.title, subTxt, "", "", -1.0, "movie", true)
            rail.inner.appendChild(nd.group)
            nodes.Push(nd)
            x = x + 272 + 32
        end for
        rows.Push({ id: "missing", kind: "cards", height: 40 + 484, group: rail.group, inner: rail.inner, nodes: nodes, items: m.missing, focusIdx: 0, top: cy, cellW: 272 })
        cy = cy + 40 + 484 + 16
    end if
    return rows
end function

' the Top Result (SearchScreen's hero card): a wide
' card in 0x141624 with an accent hairline, the
' artwork laid under Android's shade brush (see the
' header's divergence note), the kind chip, the title
' at 21 sp ExtraBold, and the Play / Open pill — an
' accent pill at rest, white while the card is
' focused (Android's tvFocusFill), its parts carried
' on the node for applySearchFocus
function ssTopRow(y as integer, top as object) as object
    isPoster = top.kind = "movie" or top.kind = "show"
    isArtist = top.kind = "artist"
    cardH = 204
    if isPoster then cardH = 240
    g = uiGroup(0, y)
    m.rowsGroup.appendChild(g)
    card = uiGroup(48, 0)
    g.appendChild(card)
    card.appendChild(uiRound(0, 0, 1688, cardH, 36, "0x141624FF"))
    art = ssTopArt(top)
    if art <> ""
        backdrop = uiArt(art, 0, 0, 1688, cardH, 36, "")
        backdrop.group.appendChild(uiGradient("grad_top_shade", 0, 0, 1688, cardH, "0x10121EFF"))
        card.appendChild(backdrop.group)
    end if
    card.appendChild(uiRing(0, 0, 1688, cardH, 36, 2, thAlpha(m.theme.accent, "52")))
    focusG = uiGroup(0, 0)
    focusG.appendChild(uiRound(0, 0, 1688, cardH, 36, thAlpha(m.theme.accent_light, "24")))
    focusG.appendChild(uiRing(0, 0, 1688, cardH, 36, 4, "0xFFFFFFE0"))
    focusG.visible = false
    card.appendChild(focusG)
    ' the artwork: a poster for movies and shows, the
    ' artist's disc, a square for everything else
    artW = 148
    artH = 148
    artR = 24
    if isPoster
        artW = 124
        artH = 184
    else if isArtist
        artR = 74
    end if
    artY = (cardH - artH) \ 2
    artN = uiArt(art, 28, artY, artW, artH, artR, m.theme.panel_solid)
    card.appendChild(artN.group)
    if art = ""
        fb = "music_note"
        if isArtist then fb = "person"
        card.appendChild(uiIcon(fb, 28 + (artW - 56) \ 2, artY + (artH - 56) \ 2, 56, m.theme.text_secondary))
    end if
    ' the pill: Play for a song, Open for the rest
    pillText = "Open"
    pillIcon = "chevron_right"
    if top.kind = "song"
        pillText = "Play"
        pillIcon = "play_arrow"
    end if
    pillW = uiTextWidth(pillText, 12.5, "bold") + 56 + 32 + 8
    pillX = 1688 - 28 - pillW
    textX = 28 + artW + 32
    ' the words, centred as one column: chip, title, sub
    colH = 34 + 10 + 50
    if top.subtitle <> "" then colH = colH + 10 + 32
    colY = (cardH - colH) \ 2
    chipW = uiTextWidth(top.label, 10, "extrabold") + 36
    chip = uiGroup(textX, colY)
    chip.appendChild(uiRound(0, 0, chipW, 34, 17, thAlpha(m.theme.accent, "47")))
    chip.appendChild(uiLabel(top.label, 0, 0, chipW, 34, 10, "extrabold", m.theme.accent_light, "center"))
    card.appendChild(chip)
    card.appendChild(uiLabel(top.title, textX, colY + 44, pillX - textX - 24, 50, 21, "extrabold", "0xFFFFFFFF", "left"))
    if top.subtitle <> "" then card.appendChild(uiLabel(top.subtitle, textX, colY + 104, pillX - textX - 24, 32, 13, "regular", m.theme.text_soft, "left"))
    pill = uiGroup(pillX, (cardH - 46) \ 2)
    playBg = uiRound(0, 0, pillW, 46, 23, m.theme.accent)
    pill.appendChild(playBg)
    playIcon = uiIcon(pillIcon, 28, 7, 32, m.theme.ink)
    pill.appendChild(playIcon)
    playLabel = uiLabel(pillText, 68, 0, pillW - 68, 46, 12.5, "bold", m.theme.ink, "left")
    pill.appendChild(playLabel)
    card.appendChild(pill)
    nd = { group: g, ring: focusG, x: 48, item: top, playBg: playBg, playIcon: playIcon, playLabel: playLabel }
    return { id: "top", kind: "cards", height: cardH, group: g, inner: g, nodes: [nd], items: [top], focusIdx: 0, top: y, cellW: 1688, edgeL: 48 }
end function

' a song (SearchSongRow): borderless — no card, no
' ring. 48 dp of art at r8, the title at 14.5 sp
' SemiBold, the artist · album line under it, the
' duration right-aligned at 12 sp, and a hairline
' divider from the text's edge except after the last.
' DIVERGENCE: Android's track rows carry no focus rim
' at all (its tvRowArtFocus rim is deliberately not
' carried onto rows there); the port shows the row's
' focus as Android's row tint only — the wash in the
' node's ring slot, nothing else
function ssSongRow(y as integer, s as object, isLast as boolean) as object
    g = uiGroup(0, y)
    m.rowsGroup.appendChild(g)
    wash = uiRound(48, 0, 1688, 128, 20, "0xFFFFFF1A")
    wash.visible = false
    g.appendChild(wash)
    art = ""
    if s.albumId >= 0 then art = hmAlbumArtwork(m.baseUrl, s.albumId)
    artN = uiArt(art, 64, 16, 96, 96, 16, m.theme.panel_solid)
    g.appendChild(artN.group)
    if art = "" then g.appendChild(uiIcon("music_note", 96, 48, 32, m.theme.text_secondary))
    g.appendChild(uiLabel(s.title, 184, 26, 1360, 36, 14.5, "semibold", "0xFFFFFFFF", "left"))
    ' SearchSongRow's subtitle: the artist · album
    ' line, album alone when there is no artist, and
    ' no subtitle at all when there is neither
    subTxt = ""
    if s.hasArtist then subTxt = s.artistName
    if s.hasAlbum
        if subTxt <> ""
            subTxt = subTxt + " · " + s.albumTitle
        else
            subTxt = s.albumTitle
        end if
    end if
    if subTxt <> "" then g.appendChild(uiLabel(subTxt, 184, 68, 1360, 32, 12.5, "regular", m.theme.text_secondary, "left"))
    dur = ""
    if s.duration > 0&
        secs = s.duration \ 1000&
        ' a duration that reads as seconds shows as-is
        if s.duration >= 1& and s.duration <= 9999& then secs = s.duration
        dur = shFormatMoment(secs * 1.0)
    end if
    g.appendChild(uiLabel(dur, 1572, 49, 284, 30, 12, "medium", m.theme.text_secondary, "right"))
    if not isLast then g.appendChild(uiRect(184, 130, 1672, 2, "0xFFFFFF0F"))
    nd = { group: g, ring: wash, x: 48, item: s }
    return { id: "songs", kind: "cards", height: 132, group: g, inner: g, nodes: [nd], items: [s], focusIdx: 0, top: y, cellW: 1688 }
end function

function ssTopArt(top as object) as string
    it = top.item
    if top.kind = "channel" then return it.artwork
    if top.kind = "videoPlaylist" then return hmResolveArtwork(m.baseUrl, it.coverArtwork)
    if top.kind = "musicPlaylist"
        if it.imageUrl <> "" then return hmResolveArtwork(m.baseUrl, it.imageUrl)
        return ""
    end if
    if top.kind = "movie" then return hmMovieBackdropW(m.baseUrl, it.id, 780)
    if top.kind = "show" then return hmShowBackdropW(m.baseUrl, it.id, 780)
    if top.kind = "artist" then return hmResolveArtwork(m.baseUrl, it.imageUrl)
    if top.kind = "album"
        if it.imageUrl <> "" then return hmResolveArtwork(m.baseUrl, it.imageUrl)
        return hmAlbumArtwork(m.baseUrl, it.id)
    end if
    if top.kind = "song"
        if it.albumId >= 0 then return hmAlbumArtwork(m.baseUrl, it.albumId)
        return ""
    end if
    return ""
end function

function buildLinkRows(y as integer) as object
    rows = []
    cy = y
    g = uiGroup(0, cy)
    m.rowsGroup.appendChild(g)
    cardH = 120
    if m.link.mode = "loading"
        g.appendChild(uiLabel("Reading the link...", 48, 10, 1200, 34, 15, "regular", m.theme.text_soft, "left"))
    else if m.link.mode = "failed"
        g.appendChild(uiLabel(m.link.note, 48, 10, 1500, 34, 15, "regular", m.theme.text_soft, "left"))
    else if m.link.mode = "ready"
        link = m.link.data
        art = seLinkArt(link, m.baseUrl)
        artN = uiArt(art, 48, 0, 104, 104, 20, m.theme.panel_solid)
        g.appendChild(artN.group)
        if art = "" then g.appendChild(uiIcon("music_note", 84, 36, 32, m.theme.text_secondary))
        g.appendChild(uiLabel(seLinkEyebrow(link), 176, 2, 1200, 24, 12, "bold", m.theme.accent_light, "left"))
        titleText = link.title
        if titleText = "" then titleText = "Untitled"
        g.appendChild(uiLabel(titleText, 176, 28, 1400, 34, 17, "bold", m.theme.text_primary, "left"))
        yy = 66
        if link.artist <> "" and link.kind <> "artist"
            g.appendChild(uiLabel(link.artist, 176, yy, 1400, 26, 13, "regular", m.theme.text_soft, "left"))
            yy = yy + 28
        end if
        g.appendChild(uiLabel(seLinkOwnership(link), 176, yy, 1400, 24, 12, "regular", m.theme.text_secondary, "left"))
        cardH = 120
    end if
    rows.Push({ id: "linkcard", kind: "none", height: cardH, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: cy, cellW: 0 })
    cy = cy + cardH + 12
    if m.link.mode = "ready"
        actions = ssLinkActions(m.link.data)
        if actions.Count() > 0
            ag = uiGroup(0, cy)
            m.rowsGroup.appendChild(ag)
            inner = uiGroup(0, 0)
            ag.appendChild(inner)
            nodes = []
            x = 48
            for each a in actions
                label = a.label
                if m.link.busy = a.id
                    if a.id = "wishlist" then label = "Adding..."
                    if a.id = "download" then label = "Starting..."
                end if
                chip = ssChip(x, 0, label, 12.5, "bold", 56, 28, "pill")
                uiTint(chip.label, "0xFFFFFFFF")
                inner.appendChild(chip.group)
                chip.def = a
                chip.sel = false
                nodes.Push(chip)
                x = x + chip.w + 16
            end for
            rows.Push({ id: "linkactions", kind: "pills", height: 56, group: ag, inner: inner, nodes: nodes, items: actions, focusIdx: 0, top: cy, cellW: 0 })
            cy = cy + 56 + 12
        end if
    end if
    if m.link.note <> "" and m.link.mode = "ready"
        rows.Push(ssTextRow(cy, "linknote", m.link.note, 13, "regular", m.theme.text_secondary, 40))
    end if
    return rows
end function

function ssLinkActions(link as object) as object
    ' PastedLinkCard's action row, in its order
    out = []
    lib = link.library
    if link.actions.playNow and lib.trackId >= 0 then out.Push({ id: "playtrack", label: "Play" })
    if seLinkPlaysAlbum(link) then out.Push({ id: "playalbum", label: "Play" })
    if link.actions.openAlbum and lib.albumId >= 0 then out.Push({ id: "openalbum", label: "Open album" })
    if link.actions.openArtist and lib.artistId >= 0 then out.Push({ id: "openartist", label: "Open artist" })
    if link.actions.wishlist then out.Push({ id: "wishlist", label: "Add to wishlist" })
    if link.actions.downloadNow then out.Push({ id: "download", label: "Download now" })
    return out
end function

' ------------------------------------------------------------ focus

sub applySearchFocus()
    ' the bar's stops: the focused one takes the white
    ' rim and the accent wash over its hairline
    if m.barNodes <> invalid
        for ni = 0 to m.barNodes.Count() - 1
            nd = m.barNodes[ni]
            if m.focusOnBar and ni = m.barFocusIdx
                uiTint(nd.ring, "0xFFFFFFFF")
                nd.wash.visible = true
            else
                uiTint(nd.ring, m.theme.line_strong)
                nd.wash.visible = false
            end if
        end for
    end if
    if m.rows.Count() = 0 then return
    for ri = 0 to m.rows.Count() - 1
        row = m.rows[ri]
        focused = (not m.focusOnBar and ri = m.focusRowIdx)
        if focused and row.id = "top" and row.items.Count() > 0
            ' focusing the top result locks it for this
            ' query (SearchScreen's lockedTop)
            m.topLocked = { query: hmTrim(m.query), cand: row.items[0] }
        end if
        if row.kind = "pills"
            tx = 0
            for ni = 0 to row.nodes.Count() - 1
                nd = row.nodes[ni]
                ssStyleChip(nd, focused and ni = row.focusIdx)
                if ni = row.focusIdx
                    if nd.x + nd.w + tx > 1872 then tx = 1872 - (nd.x + nd.w)
                    if nd.x + tx < 48 then tx = 48 - nd.x
                    if tx > 0 then tx = 0
                end if
            end for
            if row.inner <> invalid then row.inner.translation = [tx, 0]
        else if row.kind = "cards"
            tx = 0
            edgeL = 96
            if row.DoesExist("edgeL") then edgeL = row.edgeL
            for ni = 0 to row.nodes.Count() - 1
                nd = row.nodes[ni]
                isF = focused and ni = row.focusIdx
                if nd.DoesExist("ring") and nd.ring <> invalid then nd.ring.visible = isF
                if nd.DoesExist("scalable")
                    if isF
                        nd.group.scale = [1.06, 1.06]
                    else
                        nd.group.scale = [1, 1]
                    end if
                end if
                if nd.DoesExist("playBg")
                    if isF
                        uiTint(nd.playBg, "0xFFFFFFFF")
                        uiTint(nd.playIcon, m.theme.ink)
                        uiTint(nd.playLabel, m.theme.ink)
                    else
                        uiTint(nd.playBg, m.theme.accent)
                        uiTint(nd.playIcon, m.theme.ink)
                        uiTint(nd.playLabel, m.theme.ink)
                    end if
                end if
                if ni = row.focusIdx and row.cellW > 0
                    if nd.x + tx < edgeL then tx = edgeL - nd.x
                    if nd.x + row.cellW + tx > 1872 then tx = 1872 - (nd.x + row.cellW)
                    if tx > 0 then tx = 0
                end if
            end for
            if row.inner <> invalid and row.id <> "songs" and row.id <> "recent" then row.inner.translation = [tx, 0]
        end if
    end for
    if m.focusOnBar
        m.rowsGroup.translation = [0, m.rowsBaseY]
        return
    end if
    row = m.rows[m.focusRowIdx]
    ' the rows sit 100 px lower than they were drawn for (under the clock)
    viewH = 1080 - 100 - m.rowsBaseY
    if row.top - m.rowsScrollY < 0 then m.rowsScrollY = row.top
    if row.top + row.height - m.rowsScrollY > viewH then m.rowsScrollY = row.top + row.height - viewH
    maxScroll = m.rowsTotalH - viewH
    if maxScroll < 0 then maxScroll = 0
    if m.rowsScrollY > maxScroll then m.rowsScrollY = maxScroll
    if m.rowsScrollY < 0 then m.rowsScrollY = 0
    m.rowsGroup.translation = [0, m.rowsBaseY - m.rowsScrollY]
end sub

function ssFocusRow() as object
    if m.rows.Count() = 0 then return invalid
    return m.rows[m.focusRowIdx]
end function

function ssNextFocusable(fromIdx as integer, dir as integer) as integer
    i = fromIdx + dir
    while i >= 0 and i < m.rows.Count()
        if m.rows[i].nodes.Count() > 0 then return i
        i = i + dir
    end while
    return -1
end function

' ------------------------------------------------------------ keyboard dialog

function ssTextBox() as dynamic
    if m.kb = invalid then return invalid
    tbox = m.kb.textEditBox
    if tbox = invalid then tbox = m.kb.findNode("textEditBox")
    return tbox
end function

sub syncKbText()
    tbox = ssTextBox()
    if tbox <> invalid then tbox.text = m.query
end sub

sub openKeyboard()
    m.kbOpen = true
    m.kbGroup.visible = true
    syncKbText()
    tbox = ssTextBox()
    if tbox <> invalid
        tbox.hintText = "Movies, shows, artists, albums, songs…"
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
    ' typing in the dialog updates the query live (the
    ' dialog's field IS the query state on Android) —
    ' and EVERY text change resets the filter to "all"
    ' (SearchField.onValueChange: query = it AND
    ' filter = "all"), so typing out of a filtered
    ' view lands back on the full results
    tbox = ssTextBox()
    if tbox = invalid then return
    chg = seTextChanged(m.query, tbox.text)
    if chg <> invalid
        m.query = chg.query
        m.filter = chg.filter
        saveSession()
        buildBar()
        scheduleSearch()
    end if
end sub

sub submitFromKeyboard()
    ' Search: remember + run at once, and close
    q = hmTrim(m.query)
    if q <> "" and not seIsLinkQuery(q) then rememberQuery(q)
    runSearch(true)
    closeKeyboard()
end sub

' ------------------------------------------------------------ activations

sub ssNavigate(out as object)
    full = { destination: out.destination, id: "", season: -1, episode: -1, highlightTrackId: "", channelName: "", name: "", kind: "", title: "", year: "", subtitle: "", poster: "", seedTitle: "", seedArtist: "", seedArt: "", focusVideoId: "" }
    for each k in out
        full[k] = out[k]
    end for
    if out.DoesExist("subData") then full.subData = out.subData
    if out.DoesExist("bookData") then full.bookData = out.bookData
    m.top.navigateRequest = full
end sub

sub ssLedSomewhere()
    ' a result opened: the query is remembered (the
    ' runner's "led somewhere" rule)
    q = hmTrim(m.query)
    if q <> "" and not seIsLinkQuery(q) then rememberQuery(q)
end sub

sub ssTuneChannel(cand as object)
    ch = cand.channel
    dt = CreateObject("roDateTime")
    nowSec = dt.AsSeconds()
    if ch.isMusic
        playables = utGuideMusicPlayables(m.baseUrl, ch, cand.airing.itemId)
        if playables.Count() = 0 then return
        rest = []
        for i = 1 to playables.Count() - 1
            rest.Push(playables[i])
        end for
        m.top.playRequest = muPlayRequest(playables[0], rest, "watch")
    else
        hand = seChannelHandOff(m.baseUrl, ch, cand.airing, nowSec)
        m.top.playRequest = muPlayRequest(hand.primary, hand.queue, "watch")
    end if
    ssLedSomewhere()
end sub

sub ssOpenTop(top as object)
    if top.kind = "channel"
        ssTuneChannel(top.item)
    else if top.kind = "videoPlaylist"
        ssNavigate({ destination: "VideoPlaylists" })
        ssLedSomewhere()
    else if top.kind = "musicPlaylist"
        ssOpenMusicPlaylist(top.item)
    else if top.kind = "movie"
        ssNavigate({ destination: "MovieDetail", id: top.item.idStr })
        ssLedSomewhere()
    else if top.kind = "show"
        ssNavigate({ destination: "ShowDetail", id: top.item.idStr })
        ssLedSomewhere()
    else if top.kind = "artist"
        ssNavigate({ destination: "ArtistDetail", id: top.item.idStr, seedTitle: top.item.name, seedArt: hmResolveArtwork(m.baseUrl, top.item.imageUrl) })
        ssLedSomewhere()
    else if top.kind = "album"
        ssNavigate({ destination: "AlbumDetail", id: top.item.idStr, seedTitle: top.item.title, seedArtist: top.item.artistName, seedArt: ssTopArt(top) })
        ssLedSomewhere()
    else if top.kind = "song"
        ssPlaySongs(0, [top.item])
    end if
end sub

sub ssOpenMusicPlaylist(p as object)
    if hmIsIntText(p.idStr)
        ssNavigate({ destination: "PlaylistDetail", id: p.idStr })
    else
        ssNavigate({ destination: "Playlists" })
    end if
    ssLedSomewhere()
end sub

sub ssPlaySongs(fromIdx as integer, songs as object)
    if songs.Count() = 0 then return
    playables = []
    for i = fromIdx to songs.Count() - 1
        playables.Push(seSongPlayable(m.baseUrl, songs[i]))
    end for
    if playables.Count() = 0 then return
    rest = []
    for i = 1 to playables.Count() - 1
        rest.Push(playables[i])
    end for
    m.top.playRequest = muPlayRequest(playables[0], rest, "watch")
    ssLedSomewhere()
end sub

sub pressSearchFocused(row as object)
    nd = row.nodes[row.focusIdx]
    if row.id = "tabs"
        if nd.def.key <> m.filter
            m.filter = nd.def.key
            saveSession()
            buildRows()
        end if
        return
    end if
    if row.id = "head-movies" or row.id = "head-tv" or row.id = "head-channels" or row.id = "head-request" or row.id = "head-playlists"
        m.filter = nd.def.key
        saveSession()
        buildRows()
        return
    end if
    if row.id = "top"
        ssOpenTop(nd.item)
        return
    end if
    if row.id = "channels"
        ssTuneChannel(nd.item)
        return
    end if
    if row.id = "playlists"
        item = nd.item
        if item.kind = "video"
            ssNavigate({ destination: "VideoPlaylists" })
            ssLedSomewhere()
        else
            ssOpenMusicPlaylist(item.data)
        end if
        return
    end if
    if row.id = "movies"
        ssNavigate({ destination: "MovieDetail", id: nd.item.idStr })
        ssLedSomewhere()
        return
    end if
    if row.id = "shows"
        ssNavigate({ destination: "ShowDetail", id: nd.item.idStr })
        ssLedSomewhere()
        return
    end if
    if row.id = "artists"
        ssNavigate({ destination: "ArtistDetail", id: nd.item.idStr, seedTitle: nd.item.name, seedArt: hmResolveArtwork(m.baseUrl, nd.item.imageUrl) })
        ssLedSomewhere()
        return
    end if
    if row.id = "albums"
        art = nd.item.imageUrl
        if art = "" then art = hmAlbumArtwork(m.baseUrl, nd.item.id) else art = hmResolveArtwork(m.baseUrl, art)
        ssNavigate({ destination: "AlbumDetail", id: nd.item.idStr, seedTitle: nd.item.title, seedArtist: nd.item.artistName, seedArt: art })
        ssLedSomewhere()
        return
    end if
    if row.id = "songs"
        if m.music <> invalid
            idx = 0
            for i = 0 to m.music.songs.Count() - 1
                if m.music.songs[i].id = nd.item.id then idx = i
            end for
            ssPlaySongs(idx, m.music.songs)
        end if
        return
    end if
    if row.id = "youtube"
        v = nd.item
        if v.channelId <> ""
            ttl = v.channelTitle
            if ttl = "" then ttl = "Channel"
            ssNavigate({ destination: "YouTubeChannel", id: v.channelId, title: ttl, focusVideoId: v.id })
        else
            resumeMs = 0&
            if v.DoesExist("positionSeconds") then resumeMs = int(v.positionSeconds * 1000) * 1&
            playable = { itemType: "youtube", itemId: v.id, title: v.title, subtitle: v.channelTitle, artwork: hmResolveArtwork(m.baseUrl, v.thumbnailUrl), streamUrl: hmStreamUrl(m.baseUrl, "youtube", v.id), resumeMs: resumeMs, durationMs: 0&, parentId: "", startIntent: "AUTO" }
            m.top.playRequest = playable
        end if
        ssLedSomewhere()
        return
    end if
    if row.id = "podcasts"
        ssNavigate({ destination: "PodcastDetail", id: nd.item.idStr, subData: nd.item })
        ssLedSomewhere()
        return
    end if
    if row.id = "books"
        ssNavigate({ destination: "AudiobookDetail", id: nd.item.asin, bookData: nd.item })
        ssLedSomewhere()
        return
    end if
    if row.id = "missing"
        e = nd.item
        ssNavigate({ destination: "UnownedTitle", id: iplIntStr(e.tmdbId), kind: e.kind, title: e.title, poster: hmResolveArtwork(m.baseUrl, e.poster) })
        ssLedSomewhere()
        return
    end if
    if row.id = "recent"
        ' a recent-search tap is a query change too:
        ' the same onValueChange rule applies (the
        ' filter resets to "all")
        chg = seTextChanged(m.query, nd.item.title)
        if chg <> invalid
            m.query = chg.query
            m.filter = chg.filter
        end if
        saveSession()
        syncKbText()
        buildBar()
        runSearch(true)
        return
    end if
    if row.id = "clearhist"
        m.history = []
        ssHistorySave(m.history)
        buildRows()
        return
    end if
    if row.id = "browse" or row.id = "browse2"
        ssNavigate({ destination: nd.item.destination })
        return
    end if
    if row.id = "linkactions"
        pressLinkAction(nd.def.id)
        return
    end if
end sub

sub pressLinkAction(actionId as string)
    link = m.link.data
    if link = invalid then return
    lib = link.library
    if actionId = "playtrack"
        playable = muPlayable(m.baseUrl, iplIntStr(lib.trackId), link.title, link.artist, seLinkArt(link, m.baseUrl), "", 0&)
        if playable.subtitle = "" then playable.subtitle = "Unknown Artist"
        m.top.playRequest = muPlayRequest(playable, [], "watch")
        return
    end if
    if actionId = "playalbum"
        ' fetch the album, play its owned tracks (the
        ' PastedLinkCard Play for an album link)
        m.link.busy = "playalbum"
        fireApi("album:" + iplIntStr(m.querySeq), "get", "/api/library/v2/albums/" + iplIntStr(lib.albumId), "")
        return
    end if
    if actionId = "openalbum"
        ssNavigate({ destination: "AlbumDetail", id: iplIntStr(lib.albumId) })
        return
    end if
    if actionId = "openartist"
        ssNavigate({ destination: "ArtistDetail", id: iplIntStr(lib.artistId) })
        return
    end if
    if actionId = "wishlist" or actionId = "download"
        if m.link.busy <> "" then return
        m.link.busy = actionId
        fireApi("linkact:" + iplIntStr(m.querySeq), "post", "/api/links/action", seLinkActionBody(actionId, m.link.url))
        buildRows()
        return
    end if
end sub

' ------------------------------------------------------------ keys

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return true
    if m.kbOpen
        if key = "back"
            closeKeyboard()
            return true
        end if
        if key = "OK"
            if m.kbSearchBtn.hasFocus()
                submitFromKeyboard()
                return true
            end if
            if m.kbCancelBtn.hasFocus()
                closeKeyboard()
                return true
            end if
        end if
        ' everything else belongs to the keyboard node
        ' (it holds focus); unhandled keys bubble here
        ' and are swallowed so the page beneath stays put
        return true
    end if
    if key = "back" then return false
    if key = "options" then return true
    if m.focusOnBar
        if key = "right"
            if m.barFocusIdx < m.barNodes.Count() - 1
                m.barFocusIdx = m.barFocusIdx + 1
                applySearchFocus()
            end if
            return true
        else if key = "left"
            if m.barFocusIdx > 0
                m.barFocusIdx = m.barFocusIdx - 1
                applySearchFocus()
                return true
            end if
            return false
        else if key = "down"
            nxt = ssNextFocusable(-1, 1)
            if nxt >= 0
                m.focusOnBar = false
                m.focusRowIdx = nxt
                applySearchFocus()
            end if
            return true
        else if key = "up"
            return false
        else if key = "OK"
            nd = m.barNodes[m.barFocusIdx]
            if nd.def.id = "query"
                openKeyboard()
            else if nd.def.id = "clear"
                ' clearing is a text change: the filter
                ' resets to "all" with the query (the
                ' onValueChange rule)
                chg = seTextChanged(m.query, "")
                if chg <> invalid
                    m.query = chg.query
                    m.filter = chg.filter
                end if
                saveSession()
                syncKbText()
                buildBar()
                runSearch(true)
            end if
            return true
        end if
        return true
    end if
    row = ssFocusRow()
    if row = invalid then return true
    if key = "right"
        if row.focusIdx < row.nodes.Count() - 1
            row.focusIdx = row.focusIdx + 1
            applySearchFocus()
        end if
        return true
    else if key = "left"
        if row.focusIdx > 0
            row.focusIdx = row.focusIdx - 1
            applySearchFocus()
            return true
        end if
        return false
    else if key = "down"
        nxt = ssNextFocusable(m.focusRowIdx, 1)
        if nxt >= 0
            m.focusRowIdx = nxt
            applySearchFocus()
        end if
        return true
    else if key = "up"
        nxt = ssNextFocusable(m.focusRowIdx, -1)
        if nxt >= 0
            m.focusRowIdx = nxt
            applySearchFocus()
            return true
        end if
        m.focusOnBar = true
        m.barFocusIdx = 0
        applySearchFocus()
        return true
    else if key = "OK"
        pressSearchFocused(row)
        return true
    end if
    return true
end function
