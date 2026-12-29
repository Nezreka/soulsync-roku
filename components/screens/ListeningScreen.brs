' ListeningScreen — the listening HUB: the sidebar's
' YouTube, Podcasts and Audiobooks destinations in one
' component, selected by the kind field.
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of the Android code at main
' dece11dcae117ae8aa5eea50adb793068583615a (0.8.4):
'   app/player/YouTubePodcastAudiobookScreens.kt
'     (YouTubeScreen)
'   app/player/ListeningScreens.kt (AudiobooksScreen,
'     PodcastsScreen + the shared ListenHero / ListenCard /
'     ListenArt / HubTitle / Shelf / SortPill pieces)
'   core/player PageShelves.kt (DEFAULT_ROWS["youtube"] =
'     [continue, latest, channels, downloaded, by-channel],
'     via listeninglogic's lnPageShelfYoutube)
'   app/player/PageRows.kt (rows = the layout rows filtered
'     on, in order, via hmParseHomeLayoutResponse)
' All data shaping lives in source/player/listeninglogic.brs
' as pure ln* functions; this file owns load orchestration,
' rendering and the focus model, on MusicScreen.brs's
' architecture. Studies: docs/pages/youtube.md,
' docs/pages/podcasts.md, docs/pages/audiobooks.md (the
' CODE governs over the studies).
'
' DIVERGENCE (marked): the warm cache (HomeWarmCache) and
' the PodcastFeeds session cache have no Roku counterpart —
' the shell keeps no cross-screen cache, so this page
' always loads its own data (MusicScreen behaves the same
' way). The feed fan-out itself (24 subs max, 4 in flight)
' IS kept, per podcasts.md.
' DIVERGENCE: the For You "Customize this page" button is
' not drawn — it opens the page-rows arrangement editor, a
' subsystem deferred with Home's page rows (MusicScreen
' carries the same note). The rows still arrange by the
' page-layout contract (default rows until the fetch lands).
' DIVERGENCE: ListenBackdrop's artwork-derived ambient
' colour + faded artwork backdrop, and YouTube's radial
' accent wash, are not reproduced — SceneGraph cannot
' sample bitmap pixels and has no gradient fill; the page
' sits on the theme canvas with MusicScreen's flat accent
' wash, and the YouTube hero draws its backdrop art faded
' inside the hero only (the standing detail-page treatment).
' DIVERGENCE: the hero opens-on-Play focus ask
' (rememberOpenOnPlay) is not reproduced: focus starts on
' the tab strip (YouTube) or the first row, the shell's
' standing browse pattern.

sub init()
    m.canvasRect = m.top.findNode("canvasRect")
    m.washRect = m.top.findNode("washRect")
    m.rowsClip = m.top.findNode("rowsClip")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.titleLabel = m.top.findNode("titleLabel")
    m.metaLabel = m.top.findNode("metaLabel")
    m.tabsGroup = m.top.findNode("tabsGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.clockLabel = m.top.findNode("clockLabel")
    ' android's header at 2 px per dp: the title 22 sp black, the meta
    ' beside it, the clock in its pill (the other redrawn pages' chrome)
    m.titleLabel.font = uiFont(22, "extrabold")
    m.metaLabel.font = uiFont(12.5, "medium")
    m.clockLabel.font = uiFont(13, "bold")
    clockGroup = m.top.findNode("clockGroup")
    clockGroup.insertChild(uiRing(0, 0, 156, 46, 23, 2, "0xFFFFFF1F"), 0)
    clockGroup.insertChild(uiRound(0, 0, 156, 46, 23, "0x00000057"), 0)
    m.theme = thDefaultTheme()
    ' visit generation (cross-visit staleness): startListening
    ' bumps it and every task stamp carries it, so a result
    ' from a previous visit can never land on this one
    m.visitGen = 0
    m.visitBase = 0
    m.taskNodes = []
    m.artNew = []
    m.artWait = []
    m.artTimer = CreateObject("roSGNode", "Timer")
    m.artTimer.duration = 1.5
    m.artTimer.observeField("fire", "onArtTimer")
    m.top.appendChild(m.artTimer)
    m.clockTimer = CreateObject("roSGNode", "Timer")
    m.clockTimer.duration = 15
    m.clockTimer.repeat = true
    m.clockTimer.observeField("fire", "onClockTimer")
    m.top.appendChild(m.clockTimer)
    resetListenState()
    updateClock()
    m.clockTimer.control = "start"
end sub

sub onThemeData()
    td = m.top.themeData
    if td <> invalid and rkType(td) = "roAssociativeArray" and td.Count() > 0
        m.theme = td
        applyTheme()
    end if
end sub

sub applyTheme()
    if m.canvasRect <> invalid then m.canvasRect.color = m.theme.bg
    if m.washRect <> invalid then m.washRect.color = thAlpha(m.theme.accent, "24")
    if m.loaded then rebuildAll()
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

sub resetListenState()
    ' kill the previous visit's in-flight tasks: the shell
    ' reuses this one screen, and a detached task's outcome
    ' must never reach the new visit's state
    if m.taskNodes <> invalid
        for each t in m.taskNodes
            if t <> invalid
                t.control = "STOP"
                m.top.removeChild(t)
            end if
        end for
        m.taskNodes = []
    end if
    ' a build in flight belongs to the previous visit too
    ' (see rebuildRows): stop it, or its completion would
    ' draw stale data over this one
    if m.buildTask <> invalid
        m.buildTask.control = "STOP"
        m.top.removeChild(m.buildTask)
    end if
    m.buildTask = invalid
    m.buildDirty = false
    m.buildingGen = 0
    m.derivedGen = 0
    m.builtGen = 0
    m.buildHadBooks = false
    m.pendingOvData = invalid
    m.pendingBooksData = invalid
    m.pendingShowsRaw = invalid
    ' the build task's derived outputs (the row builders
    ' draw from these; they start empty, as the page does)
    m.ytByChannel = []
    m.ytCategories = { quick: [], sitDown: [], long: [] }
    m.ytShelves = {}
    m.podLatest = []
    m.podByKey = {}
    m.podNewCount = {}
    m.bookListening = []
    m.bookSeries = []
    m.bookRecent = []
    m.bookSorted = []
    m.kind = "youtube"
    m.loaded = false
    m.loading = false
    m.revoked = false
    m.baseUrl = ""
    m.attempt = 0
    m.tagEpoch = {}
    m.focusZone = "rows"
    m.tab = "foryou"
    m.tabIdx = 0
    m.tabNodes = []
    ' youtube state
    m.ov = invalid
    m.pageRows = ytDefaultRows()
    m.nowMs = 0&
    m.watchedNow = {}
    m.channelLeft = {}
    ' DIVERGENCE: Android's ytContext long-press context menu
    ' (play / download / info / watched, and the channel
    ' card's bulk mark through YtChannelMarkAsk) is its own
    ' subsystem and is not built this milestone — the cards
    ' here are plain stops, and m.watchedNow / m.channelLeft
    ' stay empty on the hub (nothing writes them); the
    ' channel detail page carries the watched tools. The
    ' guestFlag field is accepted for the same reason: the
    ' only hub surface that read it was that context menu.
    ' podcasts state
    m.subs = []
    m.subsLoaded = false
    m.subsFailed = false
    m.ytFailed = false
    m.shows = []
    m.feedQueue = []
    m.feedOrder = []
    m.feedInFlight = 0
    m.feedsPending = 0
    m.feedSubs = {}
    m.feedResults = {}
    m.continueAll = []
    m.playedSet = {}
    m.tzOffsetSec = 0&
    ' audiobooks state
    m.books = []
    m.booksLoaded = false
    m.booksFailed = false
    m.finishedSet = {}
    m.bookSort = "added"
    ' hero context (recomputed by every rebuildRows)
    m.heroVideo = invalid
    m.heroSub = invalid
    m.heroEp = invalid
    m.heroResumeRow = invalid
    m.heroBook = invalid
    m.heroResumeMs = 0&
    m.heroEpResumeMs = 0&
    ' rows / focus
    m.rows = []
    m.rowIdx = 0
    m.rowsScrollY = 0
end sub

function ytDefaultRows() as object
    ' PageShelves.DEFAULT_ROWS["youtube"], all on, in order.
    ' The "continue" row is in the list exactly as Android
    ' has it; no piece below draws it (see buildYtForYouRows).
    return [
        { id: "continue", style: "wide", on: true },
        { id: "latest", style: "wide", on: true },
        { id: "channels", style: "standard", on: true },
        { id: "downloaded", style: "wide", on: true },
        { id: "by-channel", style: "wide", on: true }
    ]
end function

' ------------------------------------------------------------ load orchestration

sub startListening()
    resetListenState()
    ' a new visit: stamps from here out carry this visit's
    ' generation (see fireApi / onApiOutcomeField)
    m.visitGen = m.visitGen + 1
    m.visitBase = m.visitGen * 1000000
    record = vaultLoad()
    if record = invalid
        m.top.deviceRevoked = true
        return
    end if
    m.baseUrl = record.last_working_base_url
    while right(m.baseUrl, 1) = "/"
        m.baseUrl = left(m.baseUrl, len(m.baseUrl) - 1)
    end while
    m.kind = m.top.kind
    if m.kind <> "podcasts" and m.kind <> "audiobooks" then m.kind = "youtube"
    ' the local zone's UTC offset, for PodcastShelf.age
    ' (Android uses the system zone; computed once per visit)
    dt = CreateObject("roDateTime")
    utcSec = dt.AsSeconds()
    dt.ToLocalTime()
    m.tzOffsetSec = (dt.AsSeconds() - utcSec) * 1&
    if m.kind = "youtube"
        m.titleLabel.text = "YouTube"
        m.focusZone = "tabs"
    else if m.kind = "podcasts"
        m.titleLabel.text = "Podcasts"
        m.focusZone = "rows"
    else
        m.titleLabel.text = "Audiobooks"
        m.focusZone = "rows"
    end if
    m.metaLabel.text = ""
    m.loading = true
    m.loadingGroup.visible = true
    m.rowsClip.visible = false
    applyTheme()
    buildTabs()
    startLoads()
end sub

sub startLoads()
    ' Each screen's entry loads (YouTubeScreen's
    ' LaunchedEffect(api), PodcastsScreen's and
    ' AudiobooksScreen's LaunchedEffect(api, attempt) plus
    ' their (api, tick) progress/watched effects — the tick
    ' refetch has no Roku counterpart yet, as no playback
    ' coordinator writes progress this milestone).
    if m.kind = "youtube"
        m.nowMs = CreateObject("roDateTime").AsSeconds() * 1000&
        fireApi("overview", "get", "/api/player/youtube", "")
        fireApi("layout", "get", "/api/player/page-layout/youtube?device=" + hmUrlEncode(vaultScreenId()), "")
    else if m.kind = "podcasts"
        fireApi("subs", "get", "/api/podcasts/watchlist", "")
        fireApi("listening", "get", "/api/player/continue?item_type=audiobook,podcast_episode&limit=50", "")
        fireApi("watched", "get", "/api/player/watched?item_type=podcast_episode", "")
    else
        fireApi("books", "get", "/api/audiobooks/library", "")
        fireApi("listening", "get", "/api/player/continue?item_type=audiobook,podcast_episode&limit=50", "")
        fireApi("watched", "get", "/api/player/watched?item_type=audiobook", "")
    end if
end sub

sub fireApi(tag as string, operation as string, path as string, body as string)
    m.attempt = m.attempt + 1
    if m.tagEpoch = invalid then m.tagEpoch = {}
    ' the stamp carries the visit generation: within a
    ' visit it orders same-tag calls, across visits it
    ' marks the task as belonging to its own visit only
    stamp = m.visitBase + m.attempt
    m.tagEpoch[tag] = stamp
    task = CreateObject("roSGNode", "ApiTask")
    if task = invalid
        onApiResult(tag, "unreachable", invalid)
        return
    end if
    m.top.appendChild(task)
    if m.taskNodes = invalid then m.taskNodes = []
    m.taskNodes.Push(task)
    task.observeField("outcome", "onApiOutcomeField")
    task.tag = tag
    task.operation = operation
    task.path = path
    task.body = body
    task.epoch = stamp
    task.control = "RUN"
end sub

sub onApiOutcomeField(event as object)
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid then return
    tag = task.tag
    outcome = task.outcome
    data = task.data
    epoch = task.epoch
    m.top.removeChild(task)
    if m.taskNodes <> invalid
        kept = []
        for each t in m.taskNodes
            if not rkSameNode(t, task) then kept.Push(t)
        end for
        m.taskNodes = kept
    end if
    ' a result from a previous visit never lands: the
    ' shell reuses this screen across visits
    if epoch < m.visitBase then return
    ' a newer call with the same tag supersedes this one
    if m.tagEpoch <> invalid and m.tagEpoch.DoesExist(tag) and epoch < m.tagEpoch[tag] then return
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
    if m.kind = "youtube"
        onYtResult(tag, outcome, data)
    else if m.kind = "podcasts"
        onPodResult(tag, outcome, data)
    else
        onBookResult(tag, outcome, data)
    end if
end sub

sub finishLoad()
    if not m.loaded
        m.loaded = true
        m.loading = false
        m.loadingGroup.visible = false
        m.rowsClip.visible = true
        rebuildAll()
    end if
end sub

' ------------------------------------------------------------ youtube loads

sub onYtResult(tag as string, outcome as string, data as dynamic)
    if tag = "overview"
        if outcome = "success" and data <> invalid
            ' the parse runs on the build task (see
            ' rebuildRows): the raw body waits in
            ' pendingOvData and the derived generation
            ' bump marks every yt derivation stale
            m.pendingOvData = data
            m.derivedGen = m.derivedGen + 1
            m.ytFailed = false
        else if ytIsEmpty()
            ' nothing held and the load failed: say so with a retry, not
            ' "No channels yet" (what a busy server read as on Dec 12)
            m.ytFailed = true
        end if
        ' a load Error is SWALLOWED on Android (the Error
        ' branch is Unit): the page shows whatever it holds,
        ' or the empty state — there is no retry box here
        finishLoad()
        if m.loaded then rebuildAll()
        return
    end if
    if tag = "layout"
        if outcome = "success" and data <> invalid
            ' PageRows.take: a fetched layout replaces the
            ' page's rows ONLY when its rows are non-empty;
            ' an empty or absent layout keeps the YouTube
            ' defaults (lnParsePageLayoutResponse never
            ' substitutes Home's rows the way the Home
            ' layout parser does)
            parsed = lnParsePageLayoutResponse(data)
            if parsed.ok and parsed.rows.Count() > 0
                rows = []
                for each r in parsed.rows
                    if r.on then rows.Push(r)
                end for
                m.pageRows = rows
                ' the shelves are cut per layout row: a
                ' replaced layout re-derives them
                m.derivedGen = m.derivedGen + 1
            end if
        end if
        if m.loaded and m.tab = "foryou" then rebuildRows()
        return
    end if
end sub

' ------------------------------------------------------------ podcast loads

sub onPodResult(tag as string, outcome as string, data as dynamic)
    if tag = "subs"
        parsedSubs = invalid
        if outcome = "success" and data <> invalid then parsedSubs = lnParsePodcastSubs(data)
        if parsedSubs <> invalid
            m.subs = parsedSubs
            m.subsLoaded = true
            m.subsFailed = false
        else
            ' RetryBox shows only with nothing held
            ' (failed = subs.isEmpty() on Android)
            if m.subs.Count() = 0 then m.subsFailed = true
        end if
        finishLoad()
        if m.loaded then rebuildAll()
        if m.subsLoaded and m.subs.Count() > 0 then startFeeds()
        return
    end if
    if tag = "listening"
        if outcome = "success" and data <> invalid
            m.continueAll = hmParseContinueItems(data)
        end if
        if m.loaded then rebuildRows()
        return
    end if
    if tag = "watched"
        if outcome = "success" and data <> invalid
            m.playedSet = lnParseWatchedSet(data)
            ' the NEW counts read the played set
            m.derivedGen = m.derivedGen + 1
        end if
        if m.loaded then rebuildRows()
        return
    end if
    if left(tag, 5) = "feed:"
        onFeedResult(tag, outcome, data)
        return
    end if
end sub

sub startFeeds()
    ' PodcastsScreen's feed fan-out: the first 24 subs,
    ' at most 4 in flight (a Semaphore(4) on Android; the
    ' server caches feeds). Results land in m.feedResults
    ' and are published ONCE, in subs order, when every
    ' feed has settled — Android's awaitAll + single
    ' assignment of `shows` (here: a single hand-off of
    ' the raw bodies to the build task, which parses them
    ' and assigns m.shows when it lands).
    m.feedQueue = hmTake(m.subs, 24)
    m.feedOrder = m.feedQueue
    m.feedInFlight = 0
    ' two until it's clear how big an answer is (onFeedResult)
    m.feedsAtOnce = 2
    m.feedsPending = m.feedQueue.Count()
    m.feedSubs = {}
    m.feedResults = {}
    for each s in m.feedQueue
        m.feedSubs[s.idStr] = s
    end for
    pumpFeeds()
end sub

sub pumpFeeds()
    while m.feedInFlight < m.feedsAtOnce and m.feedQueue.Count() > 0
        s = m.feedQueue[0]
        rest = []
        for i = 1 to m.feedQueue.Count() - 1
            rest.Push(m.feedQueue[i])
        end for
        m.feedQueue = rest
        m.feedInFlight = m.feedInFlight + 1
        fireApi("feed:" + s.idStr, "get", "/api/podcasts/show?url=" + hmUrlEncode(s.feedUrl) + "&limit=40&brief=1", "")
    end while
end sub

sub onFeedResult(tag as string, outcome as string, data as dynamic)
    idStr = mid(tag, 6)
    if m.feedSubs.DoesExist(idStr)
        s = m.feedSubs[idStr]
        if outcome = "success" and data <> invalid
            ' the feed's parse runs on the build task
            ' (see rebuildRows): the raw body is what
            ' lands here — a show whose feed fails (or
            ' whose envelope carries no show) is simply
            ' absent from the shelves; its grid card
            ' still draws
            m.feedResults[idStr] = { sub: s, data: data }
            ' whole feeds come one by one, short ones four at a time
            m.feedsAtOnce = 4
            if data.DoesExist("whole") then m.feedsAtOnce = 1
        end if
    end if
    m.feedInFlight = m.feedInFlight - 1
    if m.feedInFlight < 0 then m.feedInFlight = 0
    m.feedsPending = m.feedsPending - 1
    if m.feedsPending <= 0
        raw = []
        for each s in m.feedOrder
            if m.feedResults.DoesExist(s.idStr) then raw.Push(m.feedResults[s.idStr])
        end for
        m.pendingShowsRaw = raw
        m.derivedGen = m.derivedGen + 1
        if m.loaded then rebuildRows()
    else
        pumpFeeds()
    end if
end sub

' ------------------------------------------------------------ audiobook loads

sub onBookResult(tag as string, outcome as string, data as dynamic)
    if tag = "books"
        if outcome = "success" and data <> invalid
            ' the parse runs on the build task (see
            ' rebuildRows): booksLoaded / booksFailed are
            ' settled from its verdict in onBuildDone (or
            ' buildInline), not here
            m.pendingBooksData = data
            m.derivedGen = m.derivedGen + 1
        else
            if m.books.Count() = 0 then m.booksFailed = true
        end if
        finishLoad()
        if m.loaded then rebuildAll()
        return
    end if
    if tag = "listening"
        if outcome = "success" and data <> invalid
            m.continueAll = hmParseContinueItems(data)
            ' the listening derivation reads the rows
            m.derivedGen = m.derivedGen + 1
        end if
        if m.loaded then rebuildRows()
        return
    end if
    if tag = "watched"
        if outcome = "success" and data <> invalid
            m.finishedSet = lnParseWatchedSet(data)
        end if
        if m.loaded then rebuildRows()
        return
    end if
end sub

' ------------------------------------------------------------ youtube helpers

function isWatched(v as object) as boolean
    ' YouTubeScreen.isWatched: the local override wins.
    if m.watchedNow.DoesExist(v.id) then return m.watchedNow[v.id]
    return v.watched
end function

function barOf(v as object) as float
    ' YouTubeScreen.barOf reads v.progress, which
    ' ytProgress computes from the video's PAYLOAD watched
    ' flag — the effective (override) flag drives the
    ' card's done check instead, not this bar.
    return lnYtProgress(v.positionSeconds, v.durationSeconds, v.watched)
end function

function leftOf(ch as object) as integer
    ' YouTubeScreen.leftOf: the local override wins, else
    ' the server's unwatchedCount (-1 = an older server's
    ' null, which lnYtChannelLine / the badge read as none).
    if m.channelLeft.DoesExist(ch.id) then return m.channelLeft[ch.id]
    return ch.unwatchedCount
end function

function ytBadgeFor(ch as object) as string
    ' the badge of a copy of ch with unwatchedCount = leftOf
    tmp = { hasUnwatched: false, unwatchedCount: -1 }
    if ch.hasUnwatched or m.channelLeft.DoesExist(ch.id)
        tmp.hasUnwatched = true
        tmp.unwatchedCount = leftOf(ch)
    end if
    return lnYtChannelBadge(tmp)
end function

function ytAllWatchedFor(ch as object) as boolean
    tmp = { hasUnwatched: false, unwatchedCount: -1, videoCount: ch.videoCount, downloadedCount: ch.downloadedCount }
    if ch.hasUnwatched or m.channelLeft.DoesExist(ch.id)
        tmp.hasUnwatched = true
        tmp.unwatchedCount = leftOf(ch)
    end if
    return lnYtChannelAllWatched(tmp)
end function

sub playYt(v as object)
    ' YouTubeScreen.playYt: an ActivePlayable built inline
    ' (NOT through the channel page's playAt, which sets
    ' its duration) — Android's hub ActivePlayable leaves
    ' durationMs at its default 0, and so does
    ' lnYtPlayable.
    m.top.playRequest = lnYtPlayable(m.baseUrl, v, 0&)
end sub

sub openYt(v as object)
    ' YouTubeScreen.openYt: a card opens the video on its
    ' channel page when it has one; play is one more press
    ' there. A blank channel id (Android's isNullOrBlank —
    ' whitespace-only counts) plays directly.
    if hmTrim(v.channelId) <> ""
        ttl = v.channelTitle
        if hmTrim(ttl) = "" then ttl = "Channel"
        m.top.navigateRequest = { destination: "YouTubeChannel", id: v.channelId, title: ttl, focusVideoId: v.id }
    else
        playYt(v)
    end if
end sub

function ytVideoItem(v as object, subtitleOverride as string) as object
    subTxt = v.channelTitle
    if subtitleOverride <> "" then subTxt = subtitleOverride
    return {
        kind: "ytvideo", data: v, title: v.title, subtitle: subTxt,
        art: lnYtThumb(m.baseUrl, v), badge: "", corner: "",
        fraction: barOf(v), done: isWatched(v), resumeMs: 0&
    }
end function

function ytChannelItem(ch as object, restWord as string) as object
    rest = iplIntStr(ch.downloadedCount) + " " + restWord
    return {
        kind: "ytchannel", data: ch, title: ch.title,
        subtitle: lnYtChannelLine(leftOf(ch), rest),
        art: hmResolveArtwork(m.baseUrl, ch.avatar), badge: ytBadgeFor(ch), corner: "",
        fraction: -1.0, done: ytAllWatchedFor(ch), resumeMs: 0&
    }
end function

' ------------------------------------------------------------ tabs (youtube)

function ytTabDefs() as object
    return [
        { id: "foryou", label: "For you" },
        { id: "downloaded", label: "Downloaded" },
        { id: "channels", label: "Channels" },
        { id: "categories", label: "Categories" }
    ]
end function

function ytIsEmpty() as boolean
    if m.ov = invalid then return true
    return m.ov.channels.Count() = 0 and m.ov.videos.Count() = 0
end function

sub buildTabs()
    while m.tabsGroup.getChildCount() > 0
        m.tabsGroup.removeChildIndex(0)
    end while
    m.tabNodes = []
    ' BrowseHeaderAndTabs never draws on the loading or
    ' empty page: YouTubeScreen returns before it in both
    if m.kind <> "youtube" then return
    if not m.loaded then return
    if ytIsEmpty() then return
    defs = ytTabDefs()
    x = 0
    for i = 0 to defs.Count() - 1
        node = buildPillNode(defs[i].label, "tab", m.tab = defs[i].id)
        node.group.translation = [x, 0]
        m.tabsGroup.appendChild(node.group)
        stylePill(node, m.focusZone = "tabs" and m.tabIdx = i)
        m.tabNodes.Push(node)
        x = x + node.w + 16
    end for
end sub

sub setTab(tabId as string, focusContent as boolean)
    defs = ytTabDefs()
    for i = 0 to defs.Count() - 1
        if defs[i].id = tabId then m.tabIdx = i
    end for
    m.tab = tabId
    m.rowIdx = 0
    m.rowsScrollY = 0
    buildTabs()
    rebuildRows()
    if focusContent
        if m.rows.Count() > 0
            m.focusZone = "rows"
        end if
        applyRowFocus(invalid)
    end if
end sub

sub updateHeaderMeta()
    ' HubTitle's meta, beside the title (podcasts /
    ' audiobooks only; YouTube's header carries no meta)
    txt = ""
    if m.kind = "podcasts"
        n = m.subs.Count()
        word = "shows"
        if n = 1 then word = "show"
        txt = iplIntStr(n) + " " + word
    else if m.kind = "audiobooks"
        n = m.books.Count()
        word = "books"
        if n = 1 then word = "book"
        txt = iplIntStr(n) + " " + word
        totalMin = 0
        for each b in m.books
            if b.runtimeMinutes > 0 then totalMin = totalMin + b.runtimeMinutes
        end for
        hours = totalMin \ 60
        if hours > 0 then txt = txt + " · " + iplIntStr(hours) + " hours"
    end if
    m.metaLabel.text = txt
    m.metaLabel.translation = [156 + uiTextWidth(m.titleLabel.text, 22, "extrabold") + 22, 44]
end sub

' ------------------------------------------------------------ node builders

function buildListenBorder(w as integer, h as integer, color as string, t as integer) as object
    ' the focus ring: white, rounded like the art under it
    r = 20
    if w = h and w <= 224 then r = w \ 2
    g = uiRing(0, 0, w, h, r, 5, "0xFFFFFFFF")
    g.visible = false
    return g
end function

sub addProgressBar(g as object, x as integer, y as integer, w as integer, fraction as float)
    ' ListenBar / CardProgressBar: a white 18% track with an
    ' accent fill of width * fraction (3 dp, rounded)
    if fraction <= 0.0 then return
    if fraction > 1.0 then fraction = 1.0
    g.appendChild(uiRound(x, y, w, 6, 3, "0xFFFFFF2E"))
    fw = int(w * fraction)
    if fw < 6 then fw = 6
    g.appendChild(uiRound(x, y, fw, 6, 3, m.theme.accent))
end sub

sub addWatchedCheck(g as object, x as integer, y as integer)
    ' WatchedCornerCheck: an accent circle with a white check
    g.appendChild(uiRound(x - 22, y, 44, 44, 22, m.theme.accent))
    g.appendChild(uiIcon("check", x - 14, y + 8, 28, "0xFFFFFFFF"))
end sub

sub addBadgeTopRight(g as object, artW as integer, text as string, textColor as string)
    if text = "" then return
    bw = uiTextWidth(text, 10.5, "bold") + 24
    g.appendChild(uiRound(artW - bw - 14, 14, bw, 36, 10, "0x000000B3"))
    g.appendChild(uiLabel(text, artW - bw - 14, 14, bw, 36, 10.5, "bold", textColor, "center"))
end sub

sub addCornerTopLeft(g as object, text as string)
    ' ListenArt's corner word ("{n} new", "#{seq}")
    if text = "" then return
    bw = uiTextWidth(text, 11, "extrabold") + 24
    g.appendChild(uiRound(14, 14, bw, 38, 10, "0x0000009E"))
    g.appendChild(uiLabel(text, 14, 14, bw, 38, 11, "extrabold", "0xFFFFFFFF", "center"))
end sub

function buildPillNode(label as string, role as string, selected as boolean) as object
    ' the browse pill (LibraryScreen.buildPill): 24.5 dp tall, a
    ' hairline ring, bold 12.5 sp; a primary pill leads with a play icon
    lw = uiTextWidth(label, 12.5, "bold")
    iconW = 0
    if role = "primary" then iconW = 40
    w = lw + 56 + iconW
    h = 56
    if role = "tab" or role = "sort" then h = 49
    g = uiGroup(0, 0)
    bg = uiRound(0, 0, w, h, h \ 2, "0x00000057")
    g.appendChild(bg)
    ring = uiRing(0, 0, w, h, h \ 2, 2, "0xFFFFFF24")
    g.appendChild(ring)
    icon = invalid
    if iconW > 0
        icon = uiIcon("play_arrow", 24, (h - 36) \ 2, 36, "0xFFFFFFFF")
        g.appendChild(icon)
    end if
    lab = uiLabel(label, iconW, 0, w - iconW, h, 12.5, "bold", "0xFFFFFFFF", "center")
    g.appendChild(lab)
    node = { group: g, bg: bg, ring: ring, icon: icon, label: lab, w: w, h: h, border: invalid, role: role, selected: selected }
    stylePill(node, false)
    return node
end function

sub stylePill(node as object, focused as boolean)
    if node.bg = invalid then return
    ink = "0xFFFFFFFF"
    if focused
        uiTint(node.bg, "0xFFFFFFFF")
        uiTint(node.ring, "0xFFFFFFFF")
        ink = m.theme.ink
    else if node.role = "primary"
        uiTint(node.bg, m.theme.accent)
        uiTint(node.ring, m.theme.accent)
        ink = m.theme.on_accent
    else if (node.role = "sort" or node.role = "tab") and node.selected
        uiTint(node.bg, thAlpha(m.theme.accent, "4D"))
        uiTint(node.ring, m.theme.accent)
        ink = m.theme.accent_light
    else
        uiTint(node.bg, "0x00000057")
        uiTint(node.ring, "0xFFFFFF24")
    end if
    node.label.color = ink
    if node.icon <> invalid then uiTint(node.icon, ink)
end sub

' A card's picture, asked for later (askArt): a stick loads the
' ones asked for last first, one after another, so with a
' page's hundred asked at once the ones in sight came last,
' twelve seconds in.
function lateArt(url as string, x as integer, y as integer, w as integer, h as integer, radius as integer) as object
    a = uiArt("", x, y, w, h, radius, "")
    m.artNew.Push({ poster: a.poster, url: url })
    return a
end function

' what the cards made since the last call wait for, with where they are
sub artPlaced(row as object)
    for each a in m.artNew
        a.row = row
        m.artWait.Push(a)
    end for
    m.artNew = []
end sub

' the pictures in sight (and a row and a card further) now, the
' rest when those had their time. all: whatever still waits
sub askArt(all as boolean)
    rest = []
    for i = m.artWait.Count() - 1 to 0 step -1
        a = m.artWait[i]
        if all or lnArtNear(a.row.top - m.rowsScrollY, a.row.height, artLeft(a))
            rkArt(a.poster, a.url)
        else
            rest.Unshift(a)
        end if
    end for
    m.artWait = rest
    if rest.Count() > 0 and not all
        m.artTimer.control = "stop"
        m.artTimer.control = "start"
    end if
end sub

' how far from the left of the page a picture's card stands now
function artLeft(a as object) as integer
    x = 0
    card = a.poster.getParent()
    if card <> invalid then card = card.getParent()
    if card <> invalid then x = int(card.translation[0])
    if a.row.inner <> invalid then x = x + int(a.row.inner.translation[0])
    return x
end function

sub onArtTimer()
    askArt(true)
end sub

function buildSquareCard(item as object, wDp as integer) as object
    ' SquareMediaCard / ListenCard at 2 px per dp: rounded square
    ' art, a bold title under it, one quiet line under that
    w = wDp * 2
    r = 20
    if item.kind = "ytchannel" and w <= 224 then r = w \ 2
    g = uiGroup(0, 0)
    g.appendChild(uiRound(0, 0, w, w, r, m.theme.panel_solid))
    if item.art <> ""
        art = lateArt(item.art, 0, 0, w, w, r)
        g.appendChild(art.group)
    end if
    if item.fraction > 0.0 and not item.done then addProgressBar(g, 16, w - 22, w - 32, item.fraction)
    if item.done then addWatchedCheck(g, w - 14, 14)
    addBadgeTopRight(g, w, item.badge, m.theme.hi_res)
    addCornerTopLeft(g, item.corner)
    border = buildListenBorder(w, w, "", 5)
    g.appendChild(border)
    align = "left"
    if r = w \ 2 then align = "center"
    title = uiLabel(item.title, 0, w + 12, w, 36, 13, "bold", m.theme.text_primary, align)
    g.appendChild(title)
    subLab = uiLabel(item.subtitle, 0, w + 48, w, 30, 11.5, "regular", m.theme.text_secondary, align)
    g.appendChild(subLab)
    return { group: g, border: border, title: title, sub: subLab, w: w, h: w + 84 }
end function

function buildWideCard(item as object) as object
    ' WideMediaCard: 276x155 dp art, title, subtitle; the progress
    ' bar along the art's bottom, the watched check at its corner
    w = 552
    artH = 310
    g = uiGroup(0, 0)
    g.appendChild(uiRound(0, 0, w, artH, 22, m.theme.panel_solid))
    if item.art <> ""
        art = lateArt(item.art, 0, 0, w, artH, 22)
        g.appendChild(art.group)
    end if
    if item.fraction > 0.0 then addProgressBar(g, 16, artH - 22, w - 32, item.fraction)
    if item.done then addWatchedCheck(g, w - 14, 14)
    border = buildListenBorder(w, artH, "", 5)
    g.appendChild(border)
    title = uiLabel(item.title, 0, artH + 12, w, 36, 13, "bold", m.theme.text_primary, "left")
    g.appendChild(title)
    subLab = uiLabel(item.subtitle, 0, artH + 48, w, 30, 11.5, "regular", m.theme.text_secondary, "left")
    g.appendChild(subLab)
    return { group: g, border: border, title: title, sub: subLab, w: w, h: artH + 84 }
end function

function buildYtListRowNode(item as object) as object
    ' The Downloaded tab's wide row: a 118x68 dp thumbnail (progress
    ' along its bottom, watched check at its corner), a two-line
    ' title, the channel under it. One focus stop.
    v = item.data
    w = 1608
    h = 168
    g = uiGroup(0, 0)
    g.appendChild(uiRound(0, 0, w, h, 24, m.theme.panel_solid))
    if item.art <> ""
        art = lateArt(item.art, 16, 16, 236, 136, 12)
        g.appendChild(art.group)
    end if
    if item.fraction > 0.0 then addProgressBar(g, 28, 136, 212, item.fraction)
    if item.done then addWatchedCheck(g, 238, 22)
    title = uiParagraph(v.title, 284, 22, 1280, 15, 20, 2, "bold", m.theme.text_primary)
    g.appendChild(title)
    subLab = uiLabel(v.channelTitle, 284, 110, 1280, 36, 12, "regular", m.theme.text_secondary, "left")
    g.appendChild(subLab)
    border = uiRing(0, 0, w, h, 24, 5, "0xFFFFFFFF")
    border.visible = false
    g.appendChild(border)
    return { group: g, border: border, title: title, sub: subLab, w: w, h: h }
end function

' ------------------------------------------------------------ heroes

sub addYtHeroRow(v as object)
    ' HeroSpotlight: the lead's thumbnail as a faded backdrop,
    ' eyebrow / title / channel, ONE focus stop (the Play pill)
    g = newRowGroup()
    w = 1608
    h = 440
    g.appendChild(uiRound(0, 0, w, h, 36, m.theme.panel_solid))
    art = lnYtThumb(m.baseUrl, v)
    if art <> ""
        a = uiArt(art, 0, 0, w, h, 0, "")
        a.poster.loadDisplayMode = "scaleToZoom"
        a.group.opacity = 0.4
        g.appendChild(a.group)
        g.appendChild(uiGradient("grad_h", 0, 0, w, h, m.theme.panel_solid))
    end if
    g.appendChild(uiLabel("LATEST VIDEO", 56, 52, 900, 30, 11, "extrabold", m.theme.accent_light, "left"))
    g.appendChild(uiParagraph(v.title, 56, 96, 1100, 26, 32, 2, "extrabold", m.theme.text_primary))
    g.appendChild(uiLabel(v.channelTitle, 56, 236, 1100, 40, 14, "medium", m.theme.text_soft, "left"))
    playNode = buildPillNode("Play", "primary", false)
    playNode.group.translation = [56, 316]
    g.appendChild(playNode.group)
    m.rows.Push({
        kind: "hero", height: h + 16, group: g, inner: invalid,
        nodes: [playNode], items: [{ kind: "heroAction", data: v }], focusIdx: 0, top: 0, focusable: true,
        actionNode: invalid, actionId: "", actionIdx: -1, actionTitle: ""
    })
end sub

sub addListenHeroRow(art as string, eyebrow as string, title as string, lines as object, fraction as float, leftLabel as string, primaryLabel as string, secondaryLabel as string)
    ' ListenHero at artSize 200 dp: the big square art left, the
    ' eyebrow (uppercased), the title, the lines, the progress bar +
    ' its left label, then the buttons: [primary, secondary]
    g = newRowGroup()
    h = 400
    g.appendChild(uiRound(0, 0, 400, 400, 24, m.theme.panel_solid))
    if art <> ""
        a = uiArt(art, 0, 0, 400, 400, 24, "")
        g.appendChild(a.group)
    end if
    x = 460
    y = 36
    if eyebrow <> ""
        g.appendChild(uiLabel(ucase(eyebrow), x, y, 1100, 30, 11, "extrabold", m.theme.accent_light, "left"))
        y = y + 40
    end if
    g.appendChild(uiParagraph(title, x, y, 1140, 26, 32, 2, "extrabold", m.theme.text_primary))
    if uiTextWidth(title, 26, "extrabold") > 1140 then y = y + 128 else y = y + 70
    first = true
    for each line in lines
        if line <> ""
            if first
                g.appendChild(uiLabel(line, x, y, 1140, 36, 14, "medium", m.theme.text_soft, "left"))
                y = y + 44
            else
                g.appendChild(uiLabel(line, x, y, 1140, 32, 12, "regular", m.theme.text_secondary, "left"))
                y = y + 38
            end if
            first = false
        end if
    end for
    if fraction > 0.0
        addProgressBar(g, x, y + 14, 440, fraction)
        if leftLabel <> "" then g.appendChild(uiLabel(leftLabel, x + 460, y, 400, 34, 12, "bold", m.theme.text_soft, "left"))
        y = y + 40
    end if
    by = y + 16
    if by > h - 60 then by = h - 60
    primary = buildPillNode(primaryLabel, "primary", false)
    primary.group.translation = [x, by]
    g.appendChild(primary.group)
    secondary = buildPillNode(secondaryLabel, "pill", false)
    secondary.group.translation = [x + primary.w + 20, by]
    g.appendChild(secondary.group)
    m.rows.Push({
        kind: "hero", height: h + 24, group: g, inner: invalid,
        nodes: [primary, secondary],
        items: [{ kind: "heroAction", data: invalid }, { kind: "heroAction", data: invalid }],
        focusIdx: 0, top: 0, focusable: true,
        actionNode: invalid, actionId: "", actionIdx: -1, actionTitle: ""
    })
end sub

' ------------------------------------------------------------ row assembly

sub rebuildAll()
    buildTabs()
    updateHeaderMeta()
    rebuildRows()
end sub

' rebuildRows is the request entry: the parses and
' derivations behind the rows run on a ListeningBuildTask,
' not this thread — a whole feed archive / channel /
' library walked on the render thread is the same
' watchdog kill Home and Library took (Dec 11 2026).
' The screen snapshots its raw inputs, the task returns
' the derived structures, and drawRows (the old
' rebuildRows body) builds nodes from them. A rebuild
' whose inputs have not changed since the last build
' (m.derivedGen = m.builtGen — a tab switch, a theme
' change, a watched landing the derivations don't read)
' draws at once; requests that land while a build runs
' coalesce into one follow-up build.
sub rebuildRows()
    if not m.loaded
        drawRows()
        return
    end if
    if m.buildTask <> invalid
        m.buildDirty = true
        return
    end if
    if m.builtGen = m.derivedGen
        drawRows()
        return
    end if
    startBuild()
end sub

sub startBuild()
    task = CreateObject("roSGNode", "ListeningBuildTask")
    if task = invalid
        ' No task, no page: run the same derivations
        ' inline rather than sit on the loading state.
        buildInline()
        return
    end if
    m.top.appendChild(task)
    task.observeField("done", "onBuildDone")
    task.mode = m.kind
    if m.kind = "youtube"
        task.ovData = m.pendingOvData
        task.ovIn = m.ov
        task.pageRows = m.pageRows
        task.nowMsText = vxLongToStr(m.nowMs)
    else if m.kind = "podcasts"
        task.showsRaw = m.pendingShowsRaw
        task.showsIn = m.shows
        task.playedSet = m.playedSet
        task.nowSec = int(CreateObject("roDateTime").AsSeconds())
    else
        task.booksData = m.pendingBooksData
        task.booksIn = m.books
        task.continueAll = m.continueAll
        task.bookSort = m.bookSort
        m.buildHadBooks = (m.pendingBooksData <> invalid)
    end if
    m.pendingOvData = invalid
    m.pendingBooksData = invalid
    m.pendingShowsRaw = invalid
    m.buildTask = task
    m.buildingGen = m.derivedGen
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
    ' A revocation that landed mid-build (Home's
    ' onBuildDone guards the same way): draw nothing.
    if m.revoked then return
    if m.kind = "youtube"
        if task.ovOut <> invalid then m.ov = task.ovOut
        m.ytByChannel = task.ytByChannel
        m.ytCategories = task.ytCategories
        m.ytShelves = task.ytShelves
    else if m.kind = "podcasts"
        m.shows = task.showsOut
        m.podLatest = task.podLatest
        m.podByKey = task.podByKey
        m.podNewCount = task.podNewCount
    else
        if m.buildHadBooks
            m.buildHadBooks = false
            if task.booksOut <> invalid
                m.books = task.booksOut
                m.booksLoaded = true
                m.booksFailed = false
            else if m.books.Count() = 0
                m.booksFailed = true
            end if
        end if
        m.bookListening = task.bookListening
        m.bookSeries = task.bookSeries
        m.bookRecent = task.bookRecent
        m.bookSorted = task.bookSorted
    end if
    m.builtGen = m.buildingGen
    m.buildDirty = false
    ' rebuildAll, not just drawRows: the tabs (YouTube)
    ' and the header meta (Audiobooks) read state the
    ' build may have just applied. Its rebuildRows draws
    ' at once when the generations agree, and starts the
    ' follow-up build when a landing mid-build moved
    ' them apart (the coalesced dirty request).
    rebuildAll()
end sub

' The pre-task derivations, kept as the no-task
' fallback: the same ln* calls the task makes, on this
' thread, then the same settle + redraw.
sub buildInline()
    if m.kind = "youtube"
        if m.pendingOvData <> invalid
            parsedOv = lnParseYtOverview(m.pendingOvData)
            m.pendingOvData = invalid
            if parsedOv <> invalid then m.ov = parsedOv
        end if
        if m.ov <> invalid
            m.ytByChannel = lnYtByChannel(m.ov.channels, m.ov.videos)
            m.ytCategories = lnYtCategories(m.ov.videos)
            shelves = {}
            for each rowAA in m.pageRows
                rid = rowAA.id
                if rid <> "downloaded" and rid <> "latest" and rid <> "channels" and rid <> "by-channel"
                    shelf = lnPageShelfYoutube(rid, m.ov.videos, m.nowMs)
                    if shelf <> invalid then shelves[rid] = shelf
                end if
            end for
            m.ytShelves = shelves
        end if
    else if m.kind = "podcasts"
        if m.pendingShowsRaw <> invalid
            shows = []
            for each entry in m.pendingShowsRaw
                show = lnParsePodcastShow(entry.data)
                if show <> invalid then shows.Push({ sub: entry.sub, show: show })
            end for
            m.pendingShowsRaw = invalid
            m.shows = shows
        end if
        m.podLatest = lnLatestEpisodes(m.shows, 24)
        m.podByKey = lnEpisodeByKey(m.shows)
        newCount = {}
        emptySet = {}
        nowSec = CreateObject("roDateTime").AsSeconds() * 1&
        for each pair in m.shows
            cnt = 0
            for each ep in pair.show.episodes
                if lnEpisodeState(ep, m.playedSet, emptySet, nowSec) = "NEW" then cnt = cnt + 1
            end for
            newCount[pair.sub.idStr] = cnt
        end for
        m.podNewCount = newCount
    else
        if m.pendingBooksData <> invalid
            parsedBooks = lnParseBooks(m.pendingBooksData)
            m.pendingBooksData = invalid
            if parsedBooks <> invalid
                m.books = parsedBooks
                m.booksLoaded = true
                m.booksFailed = false
            else if m.books.Count() = 0
                m.booksFailed = true
            end if
        end if
        m.bookListening = lnBookListening(m.books, m.continueAll)
        m.bookSeries = lnBookSeries(m.books)
        m.bookRecent = lnRecentlyAddedBooks(m.books)
        m.bookSorted = lnSortBooks(m.books, m.bookSort)
    end if
    m.builtGen = m.derivedGen
    rebuildAll()
end sub

' The draw half of the old rebuildRows: rebuilds the
' row nodes from the derived structures (m.ov /
' m.podLatest / m.bookSeries / ...), all of which the
' build task — or the inline fallback — has applied.
sub drawRows()
    while m.rowsGroup.getChildCount() > 0
        m.rowsGroup.removeChildIndex(0)
    end while
    m.rows = []
    m.artNew = []
    m.artWait = []
    m.artTimer.control = "stop"
    m.heroVideo = invalid
    m.heroSub = invalid
    m.heroEp = invalid
    m.heroResumeRow = invalid
    m.heroBook = invalid
    m.heroResumeMs = 0&
    m.heroEpResumeMs = 0&
    if not m.loaded then return
    if m.kind = "youtube"
        buildYtRows()
    else if m.kind = "podcasts"
        buildPodRows()
    else
        buildBookRows()
    end if
    ' lay out: tops accumulate with a 16 dp gap (YouTube's rows start
    ' under its tabs)
    y = 6
    if m.kind = "youtube" and not ytIsEmpty() then y = 64
    for each row in m.rows
        row.top = y
        row.group.translation = [156, y]
        m.rowsGroup.appendChild(row.group)
        y = y + row.height + 32
    end for
    if m.rowIdx >= m.rows.Count() then m.rowIdx = m.rows.Count() - 1
    if m.rowIdx < 0 then m.rowIdx = 0
    ' skip non-focusable rows (labels / messages) when landing
    if m.rows.Count() > 0 and not m.rows[m.rowIdx].focusable
        for i = 0 to m.rows.Count() - 1
            if m.rows[i].focusable
                m.rowIdx = i
                exit for
            end if
        end for
    end if
    applyRowFocus(invalid)
end sub

function newRowGroup() as object
    return uiGroup(156, 0)
end function

sub addRailRow(title as string, note as string, actionLabel as string, actionId as string, actionTitle as string, items as object, cardW as integer, wideFlag as boolean)
    ' A MediaRail / Shelf: header (title, the note beside it, an
    ' optional action pill), then the cards in a scrolling row.
    ' cardW is in dp (2 px each)
    if items.Count() = 0 then return
    g = newRowGroup()
    inner = uiGroup(0, 64)
    g.appendChild(inner)
    g.appendChild(uiLabel(title, 0, 0, 1200, 44, 15, "bold", m.theme.text_primary, "left"))
    if note <> ""
        tw = uiTextWidth(title, 15, "bold")
        g.appendChild(uiLabel(note, tw + 16, 2, 800, 44, 12, "regular", m.theme.text_secondary, "left"))
    end if
    actionNode = invalid
    if actionLabel <> ""
        actionNode = buildPillNode(actionLabel, "pill", false)
        actionNode.group.translation = [1608 - actionNode.w, -6]
        g.appendChild(actionNode.group)
    end if
    nodes = []
    x = 0
    cardH = 0
    for each item in items
        node = invalid
        if wideFlag
            node = buildWideCard(item)
        else
            node = buildSquareCard(item, cardW)
        end if
        node.group.translation = [x, 0]
        inner.appendChild(node.group)
        nodes.Push(node)
        x = x + node.w + 36
        cardH = node.h
    end for
    row = {
        kind: "rail", height: 64 + cardH, group: g, inner: inner,
        nodes: nodes, items: items, focusIdx: 0, top: 0, focusable: true,
        actionNode: actionNode, actionId: actionId, actionIdx: -1, actionTitle: actionTitle
    }
    if actionNode <> invalid then row.actionIdx = items.Count()
    m.rows.Push(row)
    artPlaced(row)
end sub

sub addGridRows(items as object, cols as integer, cardW as integer, gap as integer)
    ' cardW and gap in dp
    i = 0
    while i < items.Count()
        g = newRowGroup()
        nodes = []
        rowItems = []
        x = 0
        cardH = 0
        for c = 0 to cols - 1
            if i + c < items.Count()
                item = items[i + c]
                node = buildSquareCard(item, cardW)
                node.group.translation = [x, 0]
                g.appendChild(node.group)
                nodes.Push(node)
                rowItems.Push(item)
                x = x + node.w + gap * 2
                cardH = node.h
            end if
        end for
        m.rows.Push({
            kind: "grid", height: cardH, group: g, inner: invalid,
            nodes: nodes, items: rowItems, focusIdx: 0, top: 0, focusable: true,
            actionNode: invalid, actionId: "", actionIdx: -1, actionTitle: ""
        })
        artPlaced(m.rows[m.rows.Count() - 1])
        i = i + cols
    end while
end sub

sub addTextRow(text as string, bigFlag as boolean)
    ' a non-focusable text row (empty-state lines, section
    ' headers like "Your shows")
    g = newRowGroup()
    h = 44
    if bigFlag
        g.appendChild(uiLabel(text, 0, 0, 1608, 52, 17, "bold", m.theme.text_primary, "left"))
        h = 52
    else
        g.appendChild(uiLabel(text, 0, 0, 1608, 40, 13, "regular", m.theme.text_secondary, "left"))
    end if
    m.rows.Push({
        kind: "label", height: h, group: g, inner: invalid,
        nodes: [], items: [], focusIdx: 0, top: 0, focusable: false,
        actionNode: invalid, actionId: "", actionIdx: -1, actionTitle: ""
    })
end sub

sub addRetryRows(message as string)
    ' RetryBox: the message, then a focusable Retry pill
    addTextRow(message, true)
    g = newRowGroup()
    node = buildPillNode("Retry", "pill", false)
    node.group.translation = [0, 6]
    g.appendChild(node.group)
    m.rows.Push({
        kind: "retry", height: 72, group: g, inner: invalid,
        nodes: [node], items: [{ kind: "retry", data: invalid }], focusIdx: 0, top: 0, focusable: true,
        actionNode: invalid, actionId: "", actionIdx: -1, actionTitle: ""
    })
end sub

' ------------------------------------------------------------ youtube rows

sub buildYtRows()
    if m.ytFailed = true and ytIsEmpty()
        addRetryRows("Couldn't load YouTube")
        return
    end if
    if ytIsEmpty()
        ' EmptyPage("YouTube", "No channels yet", ...) as
        ' non-focusable rows under the header
        addTextRow("No channels yet", true)
        addTextRow("Follow a channel in SoulSync and its videos show up here.", false)
        return
    end if
    if m.tab = "foryou"
        buildYtForYouRows()
    else if m.tab = "downloaded"
        buildYtDownloadedRows()
    else if m.tab = "channels"
        buildYtChannelsRows()
    else if m.tab = "categories"
        buildYtCategoriesRows()
    end if
end sub

sub buildYtForYouRows()
    ov = m.ov
    lead = invalid
    if ov.downloadedVideos.Count() > 0
        lead = ov.downloadedVideos[0]
    else if ov.latest.Count() > 0
        lead = ov.latest[0]
    end if
    if lead <> invalid
        m.heroVideo = lead
        addYtHeroRow(lead)
    end if
    ' the arranged rows, in the layout's order (PageRows:
    ' the on rows only — m.pageRows was filtered on the
    ' layout's arrival; the default list is all on)
    for each rowAA in m.pageRows
        rid = rowAA.id
        if rid = "downloaded"
            items = []
            for each v in hmTake(ov.downloadedVideos, 24)
                items.Push(ytVideoItem(v, ""))
            end for
            addRailRow("Latest Downloads (" + iplIntStr(ov.downloadedVideos.Count()) + ")", "", "All", "tab:downloaded", "", items, 276, true)
        else if rid = "latest"
            items = []
            for each v in hmTake(ov.latest, 24)
                items.Push(ytVideoItem(v, ""))
            end for
            addRailRow("New From Followed Channels", "", "", "", "", items, 276, true)
        else if rid = "channels"
            items = []
            for each ch in ov.channels
                items.Push(ytChannelItem(ch, "downloaded"))
            end for
            addRailRow("Followed Channels (" + iplIntStr(ov.channels.Count()) + ")", "", "All", "tab:channels", "", items, 112, false)
        else if rid = "by-channel"
            for each entry in m.ytByChannel
                items = []
                for each v in hmTake(entry.videos, 12)
                    items.Push(ytVideoItem(v, entry.channel.title))
                end for
                addRailRow(entry.channel.title, "", "Channel", "channel:" + entry.channel.id, entry.channel.title, items, 276, true)
            end for
        else
            ' a row cut from the videos themselves
            ' (PageShelves.youtube). "continue" — and any
            ' other unknown id — yields invalid there and
            ' draws NOTHING, exactly as on Android: the
            ' default list's first row is "continue", and
            ' no Continue Watching rail appears on this page.
            shelf = invalid
            if m.ytShelves.DoesExist(rid) then shelf = m.ytShelves[rid]
            if shelf <> invalid and shelf.items.Count() > 0
                items = []
                for each v in shelf.items
                    items.Push(ytVideoItem(v, ""))
                end for
                addRailRow(shelf.title, "", "", "", "", items, 276, true)
            end if
        end if
    end for
    ' DIVERGENCE: Android's foot "Customize this page"
    ' button (PageRowsEditor) is not drawn — see header.
end sub

sub buildYtDownloadedRows()
    ov = m.ov
    dlList = ov.downloadedVideos
    if dlList.Count() = 0 then dlList = ov.videos
    if dlList.Count() = 0
        addTextRow("No downloaded YouTube videos yet.", false)
        return
    end if
    for each v in dlList
        item = ytVideoItem(v, "")
        g = newRowGroup()
        node = buildYtListRowNode(item)
        g.appendChild(node.group)
        m.rows.Push({
            kind: "list", height: 88, group: g, inner: invalid,
            nodes: [node], items: [item], focusIdx: 0, top: 0, focusable: true,
            actionNode: invalid, actionId: "", actionIdx: -1, actionTitle: ""
        })
        artPlaced(m.rows[m.rows.Count() - 1])
    end for
end sub

sub buildYtChannelsRows()
    ov = m.ov
    if ov.channels.Count() = 0
        addTextRow("No YouTube channels followed yet.", false)
        return
    end if
    ' the adaptive grid: TV min 220, 12 gap
    cols = (804 + 12) \ (220 + 12)
    if cols < 1 then cols = 1
    cardW = (804 - (cols - 1) * 12) \ cols
    items = []
    for each ch in ov.channels
        items.Push(ytChannelItem(ch, "videos"))
    end for
    addGridRows(items, cols, cardW, 12)
end sub

sub buildYtCategoriesRows()
    ov = m.ov
    buckets = m.ytCategories
    anyRail = false
    if buckets.quick.Count() > 0
        anyRail = true
        items = []
        for each v in hmTake(buckets.quick, 18)
            items.Push(ytVideoItem(v, ""))
        end for
        addRailRow("Quick watches · under 10 minutes", "", "", "", "", items, 276, true)
    end if
    if buckets.sitDown.Count() > 0
        anyRail = true
        items = []
        for each v in hmTake(buckets.sitDown, 18)
            items.Push(ytVideoItem(v, ""))
        end for
        addRailRow("Sit-down watches · 10 to 30 minutes", "", "", "", "", items, 276, true)
    end if
    if buckets.long.Count() > 0
        anyRail = true
        items = []
        for each v in hmTake(buckets.long, 18)
            items.Push(ytVideoItem(v, ""))
        end for
        addRailRow("Long watches · 30 minutes or more", "", "", "", "", items, 276, true)
    end if
    if not anyRail
        items = []
        for each v in hmTake(ov.videos, 24)
            items.Push(ytVideoItem(v, ""))
        end for
        addRailRow("All Videos", "", "", "", "", items, 276, true)
    end if
end sub

' ------------------------------------------------------------ podcast rows

function podInProgress() as object
    ' the hub's in-progress rows: podcast_episode rows
    ' only (Android's fetchListening filter, applied in
    ' the screen), unfinished and started, in server order
    out = []
    for each r in m.continueAll
        if r.itemType = "podcast_episode" and not r.finished and r.positionSeconds > 0.0
            out.Push(r)
        end if
    end for
    return out
end function

function epArt(subItem as object, ep as object) as string
    ' artwork.resolve(episode.artworkUrl ?: sub.artworkUrl):
    ' the episode's own when it carries one (a present-but-
    ' empty episode artwork does NOT fall through)
    raw = subItem.artworkUrl
    if ep.hasArtwork then raw = ep.artworkUrl
    return hmResolveArtwork(m.baseUrl, raw)
end function

function resumeMsOf(row as object) as longinteger
    ' (positionSeconds * 1000).toLong(): truncation
    if row = invalid then return 0&
    return int(row.positionSeconds * 1000.0) * 1&
end function

sub buildPodRows()
    if m.subsFailed
        addRetryRows("Couldn't load your podcasts")
        return
    end if
    if m.subs.Count() = 0
        if m.subsLoaded
            addTextRow("No podcasts yet", true)
            addTextRow("Follow a podcast on SoulSync's Podcasts page and its episodes show up here.", false)
        end if
        return
    end if
    nowSec = CreateObject("roDateTime").AsSeconds() * 1&
    latest = m.podLatest
    ' episodeKey -> {sub, episode} over all loaded shows
    ' (lnEpisodeByKey: Android's .toMap(), so a later
    ' duplicate key overwrites the earlier episode)
    byKey = m.podByKey
    inProgress = podInProgress()
    progByKey = {}
    for each r in inProgress
        progByKey[r.itemId] = r
    end for
    resumeRow = invalid
    resumePair = invalid
    for each r in inProgress
        if byKey.DoesExist(r.itemId)
            resumeRow = r
            resumePair = byKey[r.itemId]
            exit for
        end if
    end for
    ' the hero episode: the resume candidate, else the
    ' first latest that is not played — if every latest is
    ' played there is NO hero, only the title (Android's
    ' exact rule; no fallback to a played episode)
    heroPair = resumePair
    if heroPair = invalid
        for each l in latest
            if not m.playedSet.DoesExist(lnEpisodeKey(l.episode))
                heroPair = { sub: l.sub, episode: l.episode }
                exit for
            end if
        end for
    end if
    if heroPair <> invalid
        podSub = heroPair.sub
        ep = heroPair.episode
        if ep <> invalid
            m.heroSub = podSub
            m.heroEp = ep
            isResume = (resumeRow <> invalid and resumePair <> invalid)
            if isResume
                m.heroResumeRow = resumeRow
                m.heroEpResumeMs = resumeMsOf(resumeRow)
            end if
            eyebrow = "Newest episode"
            if isResume then eyebrow = "Continue listening"
            lines = []
            lines.Push(podSub.title)
            parts = []
            pub = lnPubEpoch(ep.pubDate)
            ageStr = ""
            if pub.has then ageStr = lnAge(pub.sec, nowSec, m.tzOffsetSec)
            if ageStr <> "" then parts.Push(ageStr)
            lenStr = lnPodcastLength(ep.durationSeconds)
            if lenStr <> "" then parts.Push(lenStr)
            lines.Push(hmJoinParts(parts, "  ·  "))
            frac = 0.0
            leftLabel = ""
            primaryLabel = "Play"
            if isResume
                frac = hmProgressFraction(resumeRow.positionSeconds, resumeRow.durationSeconds)
                leftLabel = lnTimeLeft(resumeRow.positionSeconds, resumeRow.durationSeconds)
                primaryLabel = "Resume"
            end if
            addListenHeroRow(epArt(podSub, ep), eyebrow, ep.title, lines, frac, leftLabel, primaryLabel, "Show")
        end if
    end if
    ' Continue listening: the in-progress rows mapped to
    ' their episodes, the hero's row dropped
    mapped = []
    for each r in inProgress
        if byKey.DoesExist(r.itemId)
            pair = byKey[r.itemId]
            mapped.Push({ row: r, sub: pair.sub, episode: pair.episode })
        end if
    end for
    moreProgress = []
    for i = 1 to mapped.Count() - 1
        moreProgress.Push(mapped[i])
    end for
    if moreProgress.Count() > 0
        items = []
        for each mp in moreProgress
            items.Push({
                kind: "episode", data: mp.episode, subData: mp.sub, title: mp.episode.title,
                subtitle: mp.sub.title, art: epArt(mp.sub, mp.episode), badge: "", corner: "",
                fraction: hmProgressFraction(mp.row.positionSeconds, mp.row.durationSeconds),
                done: false, resumeMs: resumeMsOf(mp.row)
            })
        end for
        addRailRow("Continue listening", "", "", "", "", items, 158, false)
    end if
    ' New episodes
    if latest.Count() > 0
        items = []
        for each l in latest
            key = lnEpisodeKey(l.episode)
            frac = 0.0
            if progByKey.DoesExist(key)
                pr = progByKey[key]
                frac = hmProgressFraction(pr.positionSeconds, pr.durationSeconds)
            end if
            rms = 0&
            if progByKey.DoesExist(key) then rms = resumeMsOf(progByKey[key])
            lineParts = []
            lineParts.Push(l.sub.title)
            age2 = lnAge(l.epochSec, nowSec, m.tzOffsetSec)
            if age2 <> "" then lineParts.Push(age2)
            items.Push({
                kind: "episode", data: l.episode, subData: l.sub, title: l.episode.title,
                subtitle: hmJoinParts(lineParts, " · "), art: epArt(l.sub, l.episode), badge: "", corner: "",
                fraction: frac, done: m.playedSet.DoesExist(key), resumeMs: rms
            })
        end for
        addRailRow("New episodes", "from your shows", "", "", "", items, 190, false)
    end if
    ' Your shows: a header, then the subs as a grid. The
    ' "new" count passes an EMPTY in-progress set on the
    ' hub (Android's own call — an in-progress episode
    ' published this week still counts as new here; the
    ' detail page passes the real set).
    newCount = m.podNewCount
    addTextRow("Your shows", true)
    cols = (804 + 18) \ (158 + 18)
    if cols < 1 then cols = 1
    gridW = (804 - 18 * (cols - 1)) \ cols
    items = []
    for each s in m.subs
        corner = ""
        if newCount.DoesExist(s.idStr) and newCount[s.idStr] > 0
            corner = iplIntStr(newCount[s.idStr]) + " new"
        end if
        items.Push({
            kind: "podshow", data: s, title: s.title, subtitle: s.author,
            art: hmResolveArtwork(m.baseUrl, s.artworkUrl), badge: "", corner: corner,
            fraction: -1.0, done: false, resumeMs: 0&
        })
    end for
    addGridRows(items, cols, gridW, 18)
end sub

' ------------------------------------------------------------ audiobook rows

sub buildBookRows()
    if m.booksFailed
        addRetryRows("Couldn't load your audiobooks")
        return
    end if
    if m.books.Count() = 0
        if m.booksLoaded
            addTextRow("No audiobooks yet", true)
            addTextRow("Books show up here once SoulSync has them in your library.", false)
        end if
        return
    end if
    listening = m.bookListening
    listenByAsin = {}
    for each l in listening
        listenByAsin[l.book.asin] = l
    end for
    series = m.bookSeries
    recentAll = m.bookRecent
    recent = hmTake(recentAll, 18)
    heroListening = invalid
    if listening.Count() > 0 then heroListening = listening[0]
    heroBook = invalid
    if heroListening <> invalid then heroBook = heroListening.book
    if heroBook = invalid
        ' Android's chain considers only the FIRST series
        ' with any finished book: its up-next, or — when
        ' that series is finished through (up-next null)
        ' — the most-recent fallback below, never a later
        ' series
        for each s in series
            anyFin = false
            for each b in s.books
                if m.finishedSet.DoesExist(b.asin) then anyFin = true
            end for
            if anyFin
                heroBook = lnUpNext(s, m.finishedSet)
                exit for
            end if
        end for
    end if
    if heroBook = invalid and recent.Count() > 0 then heroBook = recent[0]
    if heroBook <> invalid
        m.heroBook = heroBook
        heroResumeMs = 0&
        if heroListening <> invalid then heroResumeMs = int(heroListening.positionSec * 1000.0) * 1&
        m.heroResumeMs = heroResumeMs
        eyebrow = ""
        if heroListening <> invalid
            eyebrow = "Continue listening"
        else if recent.Count() > 0 and heroBook.asin <> recent[0].asin
            sl = lnSeriesLine(heroBook)
            if sl <> "" then eyebrow = sl else eyebrow = "Up next"
        else
            eyebrow = "Newest on your shelf"
        end if
        lines = []
        if heroBook.author <> "" then lines.Push("By " + heroBook.author)
        if heroBook.narrator <> "" then lines.Push("Narrated by " + heroBook.narrator)
        frac = 0.0
        leftLabel = ""
        if heroListening <> invalid
            frac = heroListening.fraction
            leftLabel = heroListening.left
        end if
        primaryLabel = "Play"
        if heroResumeMs > 0& then primaryLabel = "Resume"
        addListenHeroRow(hmResolveArtwork(m.baseUrl, heroBook.coverUrl), eyebrow, heroBook.title, lines, frac, leftLabel, primaryLabel, "Details")
    end if
    ' Continue listening: the rest, and a card here PLAYS
    ' (the one shelf whose cards don't open the detail page)
    if listening.Count() > 1
        items = []
        for i = 1 to listening.Count() - 1
            l = listening[i]
            items.Push({
                kind: "bookplay", data: l.book, title: l.book.title, subtitle: l.left,
                art: hmResolveArtwork(m.baseUrl, l.book.coverUrl), badge: "", corner: "",
                fraction: l.fraction, done: false, resumeMs: int(l.positionSec * 1000.0) * 1&
            })
        end for
        addRailRow("Continue listening", "", "", "", "", items, 158, false)
    end if
    ' series shelves, at most 6
    takenSeries = 0
    for each s in series
        if takenSeries >= 6 then exit for
        takenSeries = takenSeries + 1
        doneCount = 0
        for each b in s.books
            if m.finishedSet.DoesExist(b.asin) then doneCount = doneCount + 1
        end for
        noteParts = []
        noteParts.Push(iplIntStr(s.count) + " books")
        if doneCount > 0 then noteParts.Push(iplIntStr(doneCount) + " finished")
        items = []
        for each b in s.books
            line = ""
            if listenByAsin.DoesExist(b.asin)
                line = listenByAsin[b.asin].left
            end if
            if line = "" then line = lnBookRuntime(b.runtimeMinutes)
            if line = "" then line = b.author
            frac = 0.0
            if listenByAsin.DoesExist(b.asin) then frac = listenByAsin[b.asin].fraction
            corner = ""
            seq = lnSequenceNumber(b.seriesSequence)
            if seq.has then corner = "#" + lnFmtSeqNum(seq.value)
            items.Push({
                kind: "book", data: b, title: b.title, subtitle: line,
                art: hmResolveArtwork(m.baseUrl, b.coverUrl), badge: "", corner: corner,
                fraction: frac, done: m.finishedSet.DoesExist(b.asin), resumeMs: 0&
            })
        end for
        addRailRow(s.title, hmJoinParts(noteParts, " · "), "", "", "", items, 158, false)
    end for
    ' Recently added: Android's cards here pass no
    ' fraction (ListenCard's default 0) — the All-books
    ' grid below keeps its per-book fraction
    items = []
    for each b in recent
        items.Push({
            kind: "book", data: b, title: b.title, subtitle: lnBookLine(b),
            art: hmResolveArtwork(m.baseUrl, b.coverUrl), badge: "", corner: "",
            fraction: 0.0, done: m.finishedSet.DoesExist(b.asin), resumeMs: 0&
        })
    end for
    addRailRow("Recently added", "", "", "", "", items, 158, false)
    ' All books: the heading row with the sort pills, then
    ' the grid in the chosen order
    addSortChipsRow()
    cols = (804 + 18) \ (158 + 18)
    if cols < 1 then cols = 1
    gridW = (804 - 18 * (cols - 1)) \ cols
    sorted = m.bookSorted
    gitems = []
    for each b in sorted
        gitems.Push({
            kind: "book", data: b, title: b.title, subtitle: b.author,
            art: hmResolveArtwork(m.baseUrl, b.coverUrl), badge: "", corner: "",
            fraction: bookFraction(listenByAsin, b), done: m.finishedSet.DoesExist(b.asin), resumeMs: 0&
        })
    end for
    addGridRows(gitems, cols, gridW, 18)
end sub

function bookFraction(listenByAsin as object, b as object) as float
    if listenByAsin.DoesExist(b.asin) then return listenByAsin[b.asin].fraction
    return 0.0
end function

sub addSortChipsRow()
    g = newRowGroup()
    g.appendChild(uiLabel("All books", 0, 0, 300, 49, 15, "bold", m.theme.text_primary, "left"))
    defs = [
        { key: "added", label: "Recently added" },
        { key: "title", label: "Title" },
        { key: "author", label: "Author" }
    ]
    nodes = []
    items = []
    x = uiTextWidth("All books", 15, "bold") + 32
    for each d in defs
        node = buildPillNode(d.label, "sort", m.bookSort = d.key)
        node.group.translation = [x, 0]
        g.appendChild(node.group)
        nodes.Push(node)
        items.Push({ kind: "sortpill", data: d })
        x = x + node.w + 16
    end for
    m.rows.Push({
        kind: "sortchips", height: 56, group: g, inner: invalid,
        nodes: nodes, items: items, focusIdx: 0, top: 0, focusable: true,
        actionNode: invalid, actionId: "", actionIdx: -1, actionTitle: ""
    })
end sub

' ------------------------------------------------------------ focus + scroll

sub applyRowFocus(prevRow as dynamic)
    if prevRow <> invalid and rkType(prevRow) = "roAssociativeArray"
        styleRowFocus(prevRow, false)
    end if
    if m.rows.Count() = 0 then return
    if m.rowIdx < 0 then m.rowIdx = 0
    if m.rowIdx >= m.rows.Count() then m.rowIdx = m.rows.Count() - 1
    row = m.rows[m.rowIdx]
    if m.focusZone = "rows" then styleRowFocus(row, true)
    ' vertical scroll: keep the focused row in the window
    winH = 900
    top = row.top
    bottom = top + row.height
    if top - m.rowsScrollY < 0
        m.rowsScrollY = top
    else if bottom - m.rowsScrollY > winH
        m.rowsScrollY = bottom - winH
    end if
    if m.rowsScrollY < 0 then m.rowsScrollY = 0
    m.rowsGroup.translation = [0, -m.rowsScrollY]
    ' horizontal scroll inside a rail: keep the focused
    ' card in the window
    if row.inner <> invalid and row.focusIdx < row.nodes.Count()
        node = row.nodes[row.focusIdx]
        x = node.group.translation[0]
        w = node.w
        shift = 0
        if row.inner.translation <> invalid then shift = -row.inner.translation[0]
        if x - shift < 0
            shift = x
        else if x + w - shift > 1608
            shift = x + w - 1608
        end if
        row.inner.translation = [-shift, 64]
    end if
    askArt(false)
end sub

sub styleRowFocus(row as object, focused as boolean)
    for i = 0 to row.nodes.Count() - 1
        node = row.nodes[i]
        on = focused and row.focusIdx = i
        if node.border <> invalid then node.border.visible = on
        if node.bg <> invalid then stylePill(node, on)
    end for
    if row.actionNode <> invalid
        on = focused and row.focusIdx = row.actionIdx
        stylePill(row.actionNode, on)
    end if
end sub

function rowMaxFocus(row as object) as integer
    n = row.items.Count() - 1
    if row.actionIdx > n then n = row.actionIdx
    return n
end function

function onKeyEvent(key as string, press as boolean) as boolean
    rkPageKey(key, press)
    if not press then return false
    if key = "back" then return false
    if m.focusZone = "tabs"
        if key = "left" and m.tabIdx = 0 then return false
        if key = "left" or key = "right"
            d = 1
            if key = "left" then d = -1
            nt = m.tabIdx + d
            if nt < 0 then nt = 0
            if nt > 3 then nt = 3
            if nt <> m.tabIdx
                m.tabIdx = nt
                setTab(ytTabDefs()[nt].id, false)
                m.focusZone = "tabs"
                buildTabs()
            end if
            return true
        end if
        if key = "OK"
            setTab(ytTabDefs()[m.tabIdx].id, false)
            m.focusZone = "tabs"
            buildTabs()
            return true
        end if
        if key = "down"
            if m.rows.Count() > 0
                m.focusZone = "rows"
                buildTabs()
                applyRowFocus(invalid)
            end if
            return true
        end if
        return false
    end if
    ' rows zone
    if m.rows.Count() = 0 then return false
    row = m.rows[m.rowIdx]
    if key = "left"
        if row.focusIdx > 0
            prev = row
            row.focusIdx = row.focusIdx - 1
            applyRowFocus(prev)
            return true
        end if
        ' left at a row's first stop: the shell shuttles
        ' to the sidebar
        return false
    end if
    if key = "right"
        if row.focusIdx < rowMaxFocus(row)
            prev = row
            row.focusIdx = row.focusIdx + 1
            applyRowFocus(prev)
        end if
        return true
    end if
    if key = "up"
        if m.rowIdx > 0
            prev = row
            ni = m.rowIdx - 1
            while ni > 0 and not m.rows[ni].focusable
                ni = ni - 1
            end while
            if m.rows[ni].focusable
                m.rowIdx = ni
                nrow = m.rows[m.rowIdx]
                if nrow.focusIdx > rowMaxFocus(nrow) then nrow.focusIdx = rowMaxFocus(nrow)
                applyRowFocus(prev)
                return true
            end if
        end if
        if m.kind = "youtube" and not ytIsEmpty()
            m.focusZone = "tabs"
            applyRowFocus(row)
            buildTabs()
            return true
        end if
        ' nothing above: the shell takes it to the mini player
        return false
    end if
    if key = "down"
        if m.rowIdx < m.rows.Count() - 1
            prev = row
            ni = m.rowIdx + 1
            while ni < m.rows.Count() - 1 and not m.rows[ni].focusable
                ni = ni + 1
            end while
            if m.rows[ni].focusable
                m.rowIdx = ni
                nrow = m.rows[m.rowIdx]
                if nrow.focusIdx > rowMaxFocus(nrow) then nrow.focusIdx = rowMaxFocus(nrow)
                applyRowFocus(prev)
            end if
        end if
        return true
    end if
    if key = "OK"
        onRowOK(row)
        return true
    end if
    return false
end function

' ------------------------------------------------------------ activation

sub onRowOK(row as object)
    if row.kind = "retry"
        ' attempt++: the primary loads run again (the
        ' progress / watched loads ride along, as they do
        ' on any startListening)
        if m.kind = "podcasts" then m.subsFailed = false
        if m.kind = "audiobooks" then m.booksFailed = false
        if m.kind = "youtube" then m.ytFailed = false
        if (m.kind = "podcasts" and m.subs.Count() = 0) or (m.kind = "audiobooks" and m.books.Count() = 0) or m.kind = "youtube"
            m.loaded = false
            m.loading = true
            m.loadingGroup.visible = true
            m.rowsClip.visible = false
        end if
        startLoads()
        return
    end if
    if row.kind = "hero"
        onHeroOK(row.focusIdx)
        return
    end if
    if row.kind = "sortchips"
        if row.focusIdx >= 0 and row.focusIdx < row.items.Count()
            m.bookSort = row.items[row.focusIdx].data.key
            ' the sorted grid is a build-task derivation
            m.derivedGen = m.derivedGen + 1
            rebuildRows()
        end if
        return
    end if
    if row.actionIdx >= 0 and row.focusIdx = row.actionIdx
        if left(row.actionId, 4) = "tab:"
            setTab(mid(row.actionId, 5), true)
        else if left(row.actionId, 8) = "channel:"
            m.top.navigateRequest = { destination: "YouTubeChannel", id: mid(row.actionId, 9), title: row.actionTitle, focusVideoId: "" }
        end if
        return
    end if
    if row.focusIdx < 0 or row.focusIdx >= row.items.Count() then return
    item = row.items[row.focusIdx]
    activateItem(item)
end sub

sub onHeroOK(focusIdx as integer)
    if m.kind = "youtube"
        if m.heroVideo <> invalid then playYt(m.heroVideo)
        return
    end if
    if m.kind = "podcasts"
        if m.heroEp = invalid or m.heroSub = invalid then return
        if focusIdx = 1
            m.top.navigateRequest = { destination: "PodcastDetail", subData: m.heroSub }
        else
            m.top.playRequest = lnEpisodePlayable(m.baseUrl, m.heroSub, m.heroEp, m.heroEpResumeMs)
        end if
        return
    end if
    ' audiobooks
    if m.heroBook = invalid then return
    if focusIdx = 1
        m.top.navigateRequest = { destination: "AudiobookDetail", bookData: m.heroBook }
    else
        m.top.playRequest = lnBookPlayable(m.baseUrl, m.heroBook, m.heroResumeMs)
    end if
end sub

sub activateItem(item as object)
    if item.kind = "ytvideo"
        openYt(item.data)
    else if item.kind = "ytchannel"
        ch = item.data
        m.top.navigateRequest = { destination: "YouTubeChannel", id: ch.id, title: ch.title, focusVideoId: "" }
    else if item.kind = "episode"
        m.top.playRequest = lnEpisodePlayable(m.baseUrl, item.subData, item.data, item.resumeMs)
    else if item.kind = "podshow"
        m.top.navigateRequest = { destination: "PodcastDetail", subData: item.data }
    else if item.kind = "bookplay"
        m.top.playRequest = lnBookPlayable(m.baseUrl, item.data, item.resumeMs)
    else if item.kind = "book"
        m.top.navigateRequest = { destination: "AudiobookDetail", bookData: item.data }
    end if
end sub
