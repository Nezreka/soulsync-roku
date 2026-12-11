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
' DIVERGENCE: the clear button's mark is "×" (U+00D7)
' where Android draws "✕" — the system font's coverage
' decides, and × is the safe glyph (LibraryScreen's
' precedent).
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
    m.clockLabel = m.top.findNode("clockLabel")
    m.theme = thDefaultTheme()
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

function ssLabel(text as string, x as integer, y as integer, w as integer, h as integer, font as string, color as string) as object
    lab = CreateObject("roSGNode", "Label")
    lab.translation = [x, y]
    lab.width = w
    lab.height = h
    lab.font = font
    lab.color = color
    lab.text = text
    return lab
end function

function ssPill(x as integer, y as integer, text as string) as object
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

function ssBorder(w as integer, h as integer, color as string, t as integer) as object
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

function ssPosterCell(item as object, x as integer, w as integer, h as integer, artUrl as string, titleText as string, subText as string, progress as float) as object
    cell = CreateObject("roSGNode", "Group")
    cell.translation = [x, 0]
    bg = CreateObject("roSGNode", "Rectangle")
    bg.width = w
    bg.height = h
    bg.color = "0xFFFFFF14"
    cell.appendChild(bg)
    if artUrl <> ""
        p = CreateObject("roSGNode", "Poster")
        p.width = w
        p.height = h
        p.loadDisplayMode = "scaleToFill"
        rkArt(p, artUrl)
        cell.appendChild(p)
    end if
    if progress >= 0
        track = CreateObject("roSGNode", "Rectangle")
        track.translation = [0, h - 6]
        track.width = w
        track.height = 6
        track.color = "0x00000099"
        cell.appendChild(track)
        fill = CreateObject("roSGNode", "Rectangle")
        fill.translation = [0, h - 6]
        fill.width = int(w * progress)
        fill.height = 6
        fill.color = m.theme.accent
        cell.appendChild(fill)
    end if
    ring = ssBorder(w, h, "0xFFFFFFFF", 4)
    ring.visible = false
    cell.appendChild(ring)
    cell.appendChild(ssLabel(titleText, 0, h + 8, w + 21, 26, "font:SmallBoldSystemFont", "0xFFFFFFFF"))
    cell.appendChild(ssLabel(subText, 0, h + 34, w + 21, 24, "font:SmallSystemFont", "0xFFFFFF9E"))
    return { group: cell, ring: ring, x: x, item: item }
end function

function ssRailShell(topY as integer, headingText as string, cardH as integer) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, topY]
    m.rowsGroup.appendChild(g)
    if headingText <> "" then g.appendChild(ssLabel(headingText, 117, 0, 1100, 36, "font:MediumBoldSystemFont", "0xFFFFFFFF"))
    clip = CreateObject("roSGNode", "Group")
    clip.translation = [0, 48]
    clip.clippingRect = [0, 0, 1620, cardH]
    g.appendChild(clip)
    inner = CreateObject("roSGNode", "Group")
    clip.appendChild(inner)
    return { group: g, inner: inner }
end function

' ------------------------------------------------------------ the bar

sub buildBar()
    while m.barGroup.getChildCount() > 0
        m.barGroup.removeChildIndex(0)
    end while
    m.barNodes = []
    q = hmTrim(m.query)
    text = q
    if text = "" then text = "Press OK to search everything…"
    pill = ssPill(117, 46, text)
    ' the query pill is wider than its text: the bar is
    ' a fixed field, not a chip
    pill.bg.width = 880
    pill.label.width = 880
    pill.label.horizAlign = "left"
    pill.w = 880
    pill.def = { id: "query" }
    m.barGroup.appendChild(pill.group)
    m.barNodes.Push(pill)
    if q <> ""
        clr = ssPill(1017, 46, "×")
        clr.bg.width = 38
        clr.label.width = 38
        clr.w = 38
        clr.def = { id: "clear" }
        m.barGroup.appendChild(clr.group)
        m.barNodes.Push(clr)
    end if
    busy = m.musicPending or m.missingPending or m.link.mode = "loading"
    if busy and q <> ""
        line = CreateObject("roSGNode", "Rectangle")
        line.translation = [117, 96]
        line.width = 880
        line.height = 3
        line.color = m.theme.accent
        m.barGroup.appendChild(line)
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

function ssNoneRow(y as integer, rowId as string, text as string, height as integer) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    if text <> "" then g.appendChild(ssLabel(text, 117, 0, 1200, 36, "font:MediumBoldSystemFont", "0xFFFFFFFF"))
    return { id: rowId, kind: "none", height: height, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 }
end function

function ssHeadRow(y as integer, text as string, filterKey as string) as object
    ' a rail's "N found" action row (under "all" only)
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    inner = CreateObject("roSGNode", "Group")
    g.appendChild(inner)
    pill = ssPill(117, 0, text)
    inner.appendChild(pill.group)
    pill.def = { id: "seefilter", key: filterKey }
    pill.sel = false
    return { id: "head-" + filterKey, kind: "pills", height: 44, group: g, inner: inner, nodes: [pill], items: [], focusIdx: 0, top: y, cellW: 0 }
end function

function buildStartRows(y as integer) as object
    rows = []
    cy = y
    if m.history.Count() > 0
        rows.Push(ssNoneRow(cy, "recenthead", "Recent searches", 40))
        cy = cy + 40 + 8
        for each h in m.history
            rows.Push(ssListRow(cy, "recent", h, ""))
            cy = cy + 64 + 8
        end for
        g = CreateObject("roSGNode", "Group")
        g.translation = [0, cy]
        m.rowsGroup.appendChild(g)
        inner = CreateObject("roSGNode", "Group")
        g.appendChild(inner)
        pill = ssPill(117, 0, "Clear")
        inner.appendChild(pill.group)
        pill.def = { id: "clearhistory" }
        pill.sel = false
        rows.Push({ id: "clearhist", kind: "pills", height: 44, group: g, inner: inner, nodes: [pill], items: [], focusIdx: 0, top: cy, cellW: 0 })
        cy = cy + 44 + 16
    end if
    ' browse tiles: video kinds only when the catalog
    ' has any; music always; podcasts / books when
    ' their sources hold anything
    tiles = []
    kinds = { movies: false, shows: false, youtube: false }
    if m.src.catalog <> invalid then kinds = m.src.catalog.kinds
    if kinds.movies or kinds.shows or kinds.youtube
        tiles.Push({ destination: "Movies", label: "Movies" })
        tiles.Push({ destination: "Tv", label: "TV" })
        tiles.Push({ destination: "YouTube", label: "YouTube" })
    end if
    tiles.Push({ destination: "Music", label: "Music" })
    if m.src.podcasts.Count() > 0 then tiles.Push({ destination: "Podcasts", label: "Podcasts" })
    if m.src.books.Count() > 0 then tiles.Push({ destination: "Audiobooks", label: "Audiobooks" })
    rows.Push(ssNoneRow(cy, "browsehead", "Browse", 40))
    cy = cy + 40 + 8
    shell = ssRailShell(cy, "", 234)
    nodes = []
    x = 117
    for each t in tiles
        nd = ssTileCell(t, x, t.label)
        shell.inner.appendChild(nd.group)
        nodes.Push(nd)
        x = x + 312 + 21
    end for
    rows.Push({ id: "browse", kind: "cards", height: 48 + 234, group: shell.group, inner: shell.inner, nodes: nodes, items: tiles, focusIdx: 0, top: cy, cellW: 312 })
    return rows
end function

function ssListRow(y as integer, rowId as string, titleText as string, subText as string) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    ring = ssBorder(1386, 56, "0xFFFFFFFF", 4)
    ring.translation = [117 - 4, -4]
    ring.visible = false
    g.appendChild(ring)
    g.appendChild(ssLabel(titleText, 117, 8, 1200, 30, "font:MediumBoldSystemFont", "0xFFFFFFFF"))
    if subText <> "" then g.appendChild(ssLabel(subText, 117, 36, 1200, 22, "font:SmallSystemFont", "0xFFFFFF9E"))
    nd = { group: g, ring: ring, x: 117, item: { title: titleText } }
    return { id: rowId, kind: "cards", height: 64, group: g, inner: g, nodes: [nd], items: [nd.item], focusIdx: 0, top: y, cellW: 1386 }
end function

function ssTileCell(item as object, x as integer, labelText as string) as object
    cell = CreateObject("roSGNode", "Group")
    cell.translation = [x, 0]
    bg = CreateObject("roSGNode", "Rectangle")
    bg.width = 312
    bg.height = 176
    bg.color = "0xFFFFFF14"
    cell.appendChild(bg)
    lab = ssLabel(labelText, 0, 0, 312, 176, "font:LargeBoldSystemFont", "0xFFFFFFFF")
    lab.horizAlign = "center"
    lab.vertAlign = "center"
    cell.appendChild(lab)
    ring = ssBorder(312, 176, "0xFFFFFFFF", 4)
    ring.visible = false
    cell.appendChild(ring)
    return { group: cell, ring: ring, x: x, item: item }
end function

function buildResultRows(y as integer) as object
    rows = []
    cy = y
    if m.local = invalid then return rows
    counts = seCounts(m.local, m.music, m.missing)
    tabs = seTabs(counts)
    if tabs.Count() > 1
        g = CreateObject("roSGNode", "Group")
        g.translation = [0, cy]
        m.rowsGroup.appendChild(g)
        inner = CreateObject("roSGNode", "Group")
        g.appendChild(inner)
        nodes = []
        x = 117
        focusIdx = 0
        for i = 0 to tabs.Count() - 1
            pill = ssPill(x, 0, tabs[i].label)
            inner.appendChild(pill.group)
            pill.x = x
            pill.def = { id: "tab", key: tabs[i].key }
            pill.sel = (tabs[i].key = m.filter)
            nodes.Push(pill)
            if tabs[i].key = m.filter then focusIdx = i
            x = x + pill.w + 8
        end for
        rows.Push({ id: "tabs", kind: "pills", height: 44, group: g, inner: inner, nodes: nodes, items: tabs, focusIdx: focusIdx, top: cy, cellW: 0 })
        cy = cy + 44 + 16
    end if
    if counts.total = 0 and not m.musicPending and not m.missingPending
        rows.Push(ssNoneRow(cy, "nomatch", "No matches for " + chr(34) + hmTrim(m.query) + chr(34) + ".", 40))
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
            shell = ssRailShell(cy, "Top result", 351)
            art = ssTopArt(top)
            nd = ssPosterCell(top, 117, 520, 293, art, top.title, top.label + " · " + top.subtitle, -1.0)
            shell.inner.appendChild(nd.group)
            rows.Push({ id: "top", kind: "cards", height: 48 + 351, group: shell.group, inner: shell.inner, nodes: [nd], items: [top], focusIdx: 0, top: cy, cellW: 520 })
            cy = cy + 48 + 351 + 16
        end if
    end if
    if (f = "all" or f = "channels") and m.local.channels.Count() > 0
        if f = "all" and m.local.channels.Count() > 6
            rows.Push(ssHeadRow(cy, iplIntStr(m.local.channels.Count()) + " found", "channels"))
            cy = cy + 44 + 8
        end if
        shell = ssRailShell(cy, "Live Channels", 234)
        nodes = []
        x = 117
        for each ch in m.local.channels
            nd = ssPosterCell(ch, x, 312, 176, ch.artwork, ch.name, "CH " + iplIntStr(ch.number) + " · " + ch.programTitle, ch.progress)
            shell.inner.appendChild(nd.group)
            nodes.Push(nd)
            x = x + 312 + 21
        end for
        rows.Push({ id: "channels", kind: "cards", height: 48 + 234, group: shell.group, inner: shell.inner, nodes: nodes, items: m.local.channels, focusIdx: 0, top: cy, cellW: 312 })
        cy = cy + 48 + 234 + 16
    end if
    if (f = "all" or f = "playlists") and counts.playlists > 0
        shell = ssRailShell(cy, "Playlists", 234)
        nodes = []
        x = 117
        for each p in m.local.videoPlaylists
            item = { kind: "video", data: p }
            nd = ssPosterCell(item, x, 312, 176, hmResolveArtwork(m.baseUrl, p.coverArtwork), p.name, "Video playlist · " + iplIntStr(p.itemCount) + " videos", -1.0)
            shell.inner.appendChild(nd.group)
            nodes.Push(nd)
            x = x + 312 + 21
        end for
        for each p in m.local.musicPlaylists
            item = { kind: "music", data: p }
            art = ""
            if p.imageUrl <> "" then art = hmResolveArtwork(m.baseUrl, p.imageUrl)
            if art = "" and p.coverTiles.Count() > 0 then art = hmResolveArtwork(m.baseUrl, p.coverTiles[0])
            nd = ssPosterCell(item, x, 312, 176, art, p.name, "Music playlist · " + iplIntStr(p.trackCount) + " tracks", -1.0)
            shell.inner.appendChild(nd.group)
            nodes.Push(nd)
            x = x + 312 + 21
        end for
        rows.Push({ id: "playlists", kind: "cards", height: 48 + 234, group: shell.group, inner: shell.inner, nodes: nodes, items: [], focusIdx: 0, top: cy, cellW: 312 })
        cy = cy + 48 + 234 + 16
    end if
    if (f = "all" or f = "movies") and m.local.movies.Count() > 0
        if f = "all" and m.local.movies.Count() > 6
            rows.Push(ssHeadRow(cy, iplIntStr(m.local.movies.Count()) + " found", "movies"))
            cy = cy + 44 + 8
        end if
        shell = ssRailShell(cy, "Movies", 292)
        nodes = []
        x = 117
        for each mv in m.local.movies
            badge = ""
            if mv.rating >= 0 then badge = "★ " + hmFormatRating1(mv.rating)
            subTxt = ""
            if mv.year > 0 then subTxt = iplIntStr(mv.year)
            if badge <> ""
                if subTxt <> "" then subTxt = subTxt + "  " + badge else subTxt = badge
            end if
            nd = ssPosterCell(mv, x, 156, 234, hmMoviePoster(m.baseUrl, mv.id), mv.title, subTxt, -1.0)
            shell.inner.appendChild(nd.group)
            nodes.Push(nd)
            x = x + 156 + 21
        end for
        rows.Push({ id: "movies", kind: "cards", height: 48 + 292, group: shell.group, inner: shell.inner, nodes: nodes, items: m.local.movies, focusIdx: 0, top: cy, cellW: 156 })
        cy = cy + 48 + 292 + 16
    end if
    if (f = "all" or f = "tv") and m.local.shows.Count() > 0
        if f = "all" and m.local.shows.Count() > 6
            rows.Push(ssHeadRow(cy, iplIntStr(m.local.shows.Count()) + " found", "tv"))
            cy = cy + 44 + 8
        end if
        shell = ssRailShell(cy, "TV Shows", 292)
        nodes = []
        x = 117
        for each sh in m.local.shows
            subTxt = sh.network
            if subTxt = "" and sh.year > 0 then subTxt = iplIntStr(sh.year)
            if sh.episodeCount > 0
                if subTxt <> "" then subTxt = subTxt + "  " + iplIntStr(sh.episodeCount) + " eps" else subTxt = iplIntStr(sh.episodeCount) + " eps"
            end if
            nd = ssPosterCell(sh, x, 156, 234, hmShowPoster(m.baseUrl, sh.id), sh.title, subTxt, -1.0)
            shell.inner.appendChild(nd.group)
            nodes.Push(nd)
            x = x + 156 + 21
        end for
        rows.Push({ id: "shows", kind: "cards", height: 48 + 292, group: shell.group, inner: shell.inner, nodes: nodes, items: m.local.shows, focusIdx: 0, top: cy, cellW: 156 })
        cy = cy + 48 + 292 + 16
    end if
    if (f = "all" or f = "music") and m.music <> invalid
        if m.music.artists.Count() > 0
            shell = ssRailShell(cy, "Artists", 248)
            nodes = []
            x = 117
            for each a in m.music.artists
                nd = ssPosterCell(a, x, 156, 156, hmResolveArtwork(m.baseUrl, a.imageUrl), a.name, iplIntStr(a.albumCount) + " albums", -1.0)
                shell.inner.appendChild(nd.group)
                nodes.Push(nd)
                x = x + 156 + 21
            end for
            rows.Push({ id: "artists", kind: "cards", height: 48 + 248, group: shell.group, inner: shell.inner, nodes: nodes, items: m.music.artists, focusIdx: 0, top: cy, cellW: 156 })
            cy = cy + 48 + 248 + 16
        end if
        if m.music.albums.Count() > 0
            shell = ssRailShell(cy, "Albums", 248)
            nodes = []
            x = 117
            for each a in m.music.albums
                subTxt = a.artistName
                if a.year > 0
                    if subTxt <> "" then subTxt = subTxt + " · " + iplIntStr(a.year) else subTxt = iplIntStr(a.year)
                end if
                art = ""
                if a.imageUrl <> "" then art = hmResolveArtwork(m.baseUrl, a.imageUrl) else art = hmAlbumArtwork(m.baseUrl, a.id)
                nd = ssPosterCell(a, x, 156, 156, art, a.title, subTxt, -1.0)
                shell.inner.appendChild(nd.group)
                nodes.Push(nd)
                x = x + 156 + 21
            end for
            rows.Push({ id: "albums", kind: "cards", height: 48 + 248, group: shell.group, inner: shell.inner, nodes: nodes, items: m.music.albums, focusIdx: 0, top: cy, cellW: 156 })
            cy = cy + 48 + 248 + 16
        end if
        for each s in m.music.songs
            rows.Push(ssSongRow(cy, s))
            cy = cy + 72 + 8
        end for
    end if
    if (f = "all" or f = "youtube") and m.local.youtube.Count() > 0
        shell = ssRailShell(cy, "YouTube", 234)
        nodes = []
        x = 117
        for each v in m.local.youtube
            nd = ssPosterCell(v, x, 312, 176, hmResolveArtwork(m.baseUrl, v.thumbnailUrl), v.title, v.channelTitle, v.progress)
            shell.inner.appendChild(nd.group)
            nodes.Push(nd)
            x = x + 312 + 21
        end for
        rows.Push({ id: "youtube", kind: "cards", height: 48 + 234, group: shell.group, inner: shell.inner, nodes: nodes, items: m.local.youtube, focusIdx: 0, top: cy, cellW: 312 })
        cy = cy + 48 + 234 + 16
    end if
    if (f = "all" or f = "podcasts") and m.local.podcasts.Count() > 0
        shell = ssRailShell(cy, "Podcasts", 248)
        nodes = []
        x = 117
        for each p in m.local.podcasts
            nd = ssPosterCell(p, x, 156, 156, hmResolveArtwork(m.baseUrl, p.artworkUrl), p.title, p.author, -1.0)
            shell.inner.appendChild(nd.group)
            nodes.Push(nd)
            x = x + 156 + 21
        end for
        rows.Push({ id: "podcasts", kind: "cards", height: 48 + 248, group: shell.group, inner: shell.inner, nodes: nodes, items: m.local.podcasts, focusIdx: 0, top: cy, cellW: 156 })
        cy = cy + 48 + 248 + 16
    end if
    if (f = "all" or f = "audiobooks") and m.local.books.Count() > 0
        shell = ssRailShell(cy, "Audiobooks", 248)
        nodes = []
        x = 117
        for each b in m.local.books
            art = b.coverUrl
            if art = "" then art = hmAudiobookCover(m.baseUrl, b.asin) else art = hmResolveArtwork(m.baseUrl, art)
            nd = ssPosterCell(b, x, 156, 156, art, b.title, b.author, -1.0)
            shell.inner.appendChild(nd.group)
            nodes.Push(nd)
            x = x + 156 + 21
        end for
        rows.Push({ id: "books", kind: "cards", height: 48 + 248, group: shell.group, inner: shell.inner, nodes: nodes, items: m.local.books, focusIdx: 0, top: cy, cellW: 156 })
        cy = cy + 48 + 248 + 16
    end if
    if (f = "all" or f = "request") and m.missing.Count() > 0
        if f = "all" and m.missing.Count() > 6
            rows.Push(ssHeadRow(cy, iplIntStr(m.missing.Count()) + " to request", "request"))
            cy = cy + 44 + 8
        end if
        shell = ssRailShell(cy, "Not in your library", 292)
        nodes = []
        x = 117
        for each e in m.missing
            kindLabel = "Movie"
            if e.kind = "show" then kindLabel = "TV"
            subTxt = kindLabel
            if e.yearText <> "" then subTxt = subTxt + " · " + e.yearText
            art = hmResolveArtwork(m.baseUrl, e.poster)
            nd = ssPosterCell(e, x, 156, 234, art, e.title, subTxt, -1.0)
            shell.inner.appendChild(nd.group)
            nodes.Push(nd)
            x = x + 156 + 21
        end for
        rows.Push({ id: "missing", kind: "cards", height: 48 + 292, group: shell.group, inner: shell.inner, nodes: nodes, items: m.missing, focusIdx: 0, top: cy, cellW: 156 })
        cy = cy + 48 + 292 + 16
    end if
    return rows
end function

function ssSongRow(y as integer, s as object) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    ring = ssBorder(1386, 64, "0xFFFFFFFF", 4)
    ring.translation = [117 - 4, -4]
    ring.visible = false
    g.appendChild(ring)
    art = ""
    if s.albumId >= 0 then art = hmAlbumArtwork(m.baseUrl, s.albumId)
    if art <> ""
        p = CreateObject("roSGNode", "Poster")
        p.translation = [117, 4]
        p.width = 56
        p.height = 56
        p.loadDisplayMode = "scaleToFill"
        rkArt(p, art)
        g.appendChild(p)
    end if
    g.appendChild(ssLabel(s.title, 190, 6, 1000, 28, "font:MediumBoldSystemFont", "0xFFFFFFFF"))
    subTxt = "Unknown Artist"
    if s.hasArtist then subTxt = s.artistName
    if s.hasAlbum then subTxt = subTxt + " · " + s.albumTitle
    g.appendChild(ssLabel(subTxt, 190, 36, 1000, 24, "font:SmallSystemFont", "0xFFFFFF9E"))
    dur = ""
    if s.duration > 0&
        secs = s.duration \ 1000&
        ' a duration that reads as seconds shows as-is
        if s.duration >= 1& and s.duration <= 9999& then secs = s.duration
        dur = shFormatMoment(secs * 1.0)
    end if
    dl = ssLabel(dur, 1330, 20, 170, 26, "font:SmallSystemFont", "0xFFFFFF9E")
    dl.horizAlign = "right"
    g.appendChild(dl)
    nd = { group: g, ring: ring, x: 117, item: s }
    return { id: "songs", kind: "cards", height: 72, group: g, inner: g, nodes: [nd], items: [s], focusIdx: 0, top: y, cellW: 1386 }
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
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, cy]
    m.rowsGroup.appendChild(g)
    cardH = 120
    if m.link.mode = "loading"
        g.appendChild(ssLabel("Reading the link...", 117, 10, 900, 34, "font:MediumSystemFont", "0xFFFFFFCC"))
    else if m.link.mode = "failed"
        g.appendChild(ssLabel(m.link.note, 117, 10, 1200, 34, "font:MediumSystemFont", "0xFFFFFFCC"))
    else if m.link.mode = "ready"
        link = m.link.data
        art = seLinkArt(link, m.baseUrl)
        if art <> ""
            p = CreateObject("roSGNode", "Poster")
            p.translation = [117, 0]
            p.width = 104
            p.height = 104
            p.loadDisplayMode = "scaleToFill"
            rkArt(p, art)
            g.appendChild(p)
        end if
        g.appendChild(ssLabel(seLinkEyebrow(link), 245, 2, 900, 24, "font:SmallBoldSystemFont", m.theme.accent_light))
        titleText = link.title
        if titleText = "" then titleText = "Untitled"
        g.appendChild(ssLabel(titleText, 245, 28, 1100, 34, "font:MediumBoldSystemFont", "0xFFFFFFFF"))
        yy = 66
        if link.artist <> "" and link.kind <> "artist"
            g.appendChild(ssLabel(link.artist, 245, yy, 1100, 26, "font:SmallSystemFont", "0xFFFFFFCC"))
            yy = yy + 28
        end if
        g.appendChild(ssLabel(seLinkOwnership(link), 245, yy, 1100, 24, "font:SmallSystemFont", "0xFFFFFF9E"))
        cardH = 120
    end if
    rows.Push({ id: "linkcard", kind: "none", height: cardH, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: cy, cellW: 0 })
    cy = cy + cardH + 12
    if m.link.mode = "ready"
        actions = ssLinkActions(m.link.data)
        if actions.Count() > 0
            ag = CreateObject("roSGNode", "Group")
            ag.translation = [0, cy]
            m.rowsGroup.appendChild(ag)
            inner = CreateObject("roSGNode", "Group")
            ag.appendChild(inner)
            nodes = []
            x = 117
            for each a in actions
                label = a.label
                if m.link.busy = a.id
                    if a.id = "wishlist" then label = "Adding..."
                    if a.id = "download" then label = "Starting..."
                end if
                pill = ssPill(x, 0, label)
                inner.appendChild(pill.group)
                pill.x = x
                pill.def = a
                pill.sel = false
                nodes.Push(pill)
                x = x + pill.w + 8
            end for
            rows.Push({ id: "linkactions", kind: "pills", height: 44, group: ag, inner: inner, nodes: nodes, items: actions, focusIdx: 0, top: cy, cellW: 0 })
            cy = cy + 44 + 12
        end if
    end if
    if m.link.note <> "" and m.link.mode = "ready"
        rows.Push(ssNoneRow(cy, "linknote", m.link.note, 36))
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
    ' the bar's stops
    if m.barNodes <> invalid
        for ni = 0 to m.barNodes.Count() - 1
            nd = m.barNodes[ni]
            if m.focusOnBar and ni = m.barFocusIdx
                nd.bg.color = "0xFFFFFFFF"
                nd.label.color = m.theme.ink
            else
                nd.bg.color = "0xFFFFFF1F"
                nd.label.color = "0xFFFFFFFF"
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
                if focused and ni = row.focusIdx
                    nd.bg.color = "0xFFFFFFFF"
                    nd.label.color = m.theme.ink
                else if nd.DoesExist("sel") and nd.sel
                    nd.bg.color = "0xFFFFFF29"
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
                if ni = row.focusIdx and row.cellW > 0
                    if nd.x + tx < 117 then tx = 117 - nd.x
                    if nd.x + row.cellW + tx > 1620 - 48 then tx = 1620 - 48 - (nd.x + row.cellW)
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
    viewH = 1080 - m.rowsBaseY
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
    if row.id = "head-movies" or row.id = "head-tv" or row.id = "head-channels" or row.id = "head-request"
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
    if row.id = "browse"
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
