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
    m.theme = thDefaultTheme()
    ' visit generation (cross-visit staleness): startListening
    ' bumps it and every task stamp carries it, so a result
    ' from a previous visit can never land on this one
    m.visitGen = 0
    m.visitBase = 0
    m.taskNodes = []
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
    m.feedsPending = m.feedQueue.Count()
    m.feedSubs = {}
    m.feedResults = {}
    for each s in m.feedQueue
        m.feedSubs[s.idStr] = s
    end for
    pumpFeeds()
end sub

sub pumpFeeds()
    while m.feedInFlight < 4 and m.feedQueue.Count() > 0
        s = m.feedQueue[0]
        rest = []
        for i = 1 to m.feedQueue.Count() - 1
            rest.Push(m.feedQueue[i])
        end for
        m.feedQueue = rest
        m.feedInFlight = m.feedInFlight + 1
        fireApi("feed:" + s.idStr, "get", "/api/podcasts/show?url=" + hmUrlEncode(s.feedUrl), "")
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
        w = len(defs[i].label) * 11 + 42
        g = CreateObject("roSGNode", "Group")
        g.translation = [x, 0]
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
        lab.text = defs[i].label
        g.appendChild(lab)
        m.tabsGroup.appendChild(g)
        focused = (m.focusZone = "tabs" and m.tabIdx = i)
        selected = (m.tab = defs[i].id)
        if focused
            bg.color = "0xFFFFFFFF"
            lab.color = m.theme.ink
        else if selected
            bg.color = thAlpha(m.theme.accent, "4D")
            lab.color = m.theme.accent_light
        else
            bg.color = "0x00000057"
            lab.color = "0xFFFFFFFF"
        end if
        m.tabNodes.Push({ group: g, bg: bg, label: lab, w: w })
        x = x + w + 12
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
    ' HubTitle's meta, on the title line (podcasts /
    ' audiobooks only; YouTube's header carries no meta)
    if m.kind = "podcasts"
        n = m.subs.Count()
        word = "shows"
        if n = 1 then word = "show"
        m.metaLabel.text = iplIntStr(n) + " " + word
        m.metaLabel.translation = [300, 38]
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
        m.metaLabel.text = txt
        m.metaLabel.translation = [340, 38]
    else
        m.metaLabel.text = ""
    end if
end sub

' ------------------------------------------------------------ node builders

function buildListenBorder(w as integer, h as integer, color as string, t as integer) as object
    g = CreateObject("roSGNode", "Group")
    top = CreateObject("roSGNode", "Rectangle")
    top.width = w
    top.height = t
    top.color = color
    g.appendChild(top)
    bot = CreateObject("roSGNode", "Rectangle")
    bot.width = w
    bot.height = t
    bot.translation = [0, h - t]
    bot.color = color
    g.appendChild(bot)
    lft = CreateObject("roSGNode", "Rectangle")
    lft.width = t
    lft.height = h
    lft.color = color
    g.appendChild(lft)
    rgt = CreateObject("roSGNode", "Rectangle")
    rgt.width = t
    rgt.height = h
    rgt.translation = [w - t, 0]
    rgt.color = color
    g.appendChild(rgt)
    g.visible = false
    return g
end function

sub addProgressBar(g as object, x as integer, y as integer, w as integer, fraction as float)
    ' ListenBar / CardProgressBar: a white 18% track with an
    ' accent fill of width * fraction. Callers pass only a
    ' valid fraction (> 0); a watched/done card draws none.
    if fraction <= 0.0 then return
    if fraction > 1.0 then fraction = 1.0
    track = CreateObject("roSGNode", "Rectangle")
    track.translation = [x, y]
    track.width = w
    track.height = 4
    track.color = "0xFFFFFF2E"
    g.appendChild(track)
    fill = CreateObject("roSGNode", "Rectangle")
    fill.translation = [x, y]
    fill.width = int(w * fraction)
    if fill.width < 1 then fill.width = 1
    fill.height = 4
    fill.color = m.theme.accent
    g.appendChild(fill)
end sub

sub addWatchedCheck(g as object, x as integer, y as integer)
    ' WatchedCornerCheck / ListenArt's done check: an
    ' accent-filled 22px circle on Android; SceneGraph has
    ' no circle primitive, so the port's substitute is a
    ' 22px accent Rectangle with a white check Label
    ' centered (DetailScreen / HomeScreen draw the same
    ' check as a white "✓" Label at the art's top-right).
    bg = CreateObject("roSGNode", "Rectangle")
    bg.translation = [x, y]
    bg.width = 22
    bg.height = 22
    bg.color = m.theme.accent
    g.appendChild(bg)
    chk = CreateObject("roSGNode", "Label")
    chk.translation = [x, y]
    chk.width = 22
    chk.height = 22
    chk.horizAlign = "center"
    chk.vertAlign = "center"
    chk.font = "font:SmallBoldSystemFont"
    chk.color = "0xFFFFFFFF"
    chk.text = "✓"
    g.appendChild(chk)
end sub

sub addBadgeTopRight(g as object, artW as integer, text as string, textColor as string)
    ' SquareMediaCard / ListenCard count badge: black
    ' translucent pill at the art's top-right.
    if text = "" then return
    bw = len(text) * 9 + 16
    bg = CreateObject("roSGNode", "Rectangle")
    bg.translation = [artW - bw - 8, 8]
    bg.width = bw
    bg.height = 26
    bg.color = "0x000000B3"
    g.appendChild(bg)
    lab = CreateObject("roSGNode", "Label")
    lab.translation = [artW - bw - 8, 8]
    lab.width = bw
    lab.height = 26
    lab.horizAlign = "center"
    lab.vertAlign = "center"
    lab.font = "font:SmallestBoldSystemFont"
    lab.color = textColor
    lab.text = text
    g.appendChild(lab)
end sub

sub addCornerTopLeft(g as object, text as string)
    ' ListenArt's corner word ("{n} new", "#{seq}"): top-
    ' LEFT, black 62% background, white bold text.
    if text = "" then return
    bw = len(text) * 9 + 16
    bg = CreateObject("roSGNode", "Rectangle")
    bg.translation = [8, 8]
    bg.width = bw
    bg.height = 26
    bg.color = "0x0000009E"
    g.appendChild(bg)
    lab = CreateObject("roSGNode", "Label")
    lab.translation = [8, 8]
    lab.width = bw
    lab.height = 26
    lab.horizAlign = "center"
    lab.vertAlign = "center"
    lab.font = "font:SmallestBoldSystemFont"
    lab.color = "0xFFFFFFFF"
    lab.text = text
    g.appendChild(lab)
end sub

function buildPillNode(label as string, role as string, selected as boolean) as object
    w = len(label) * 11 + 42
    g = CreateObject("roSGNode", "Group")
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
    lab.text = label
    g.appendChild(lab)
    node = { group: g, bg: bg, label: lab, w: w, h: 38, border: invalid, role: role, selected: selected }
    stylePill(node, false)
    return node
end function

sub stylePill(node as object, focused as boolean)
    if node.bg = invalid then return
    if focused
        node.bg.color = "0xFFFFFFFF"
        node.label.color = m.theme.ink
    else if node.role = "primary"
        node.bg.color = m.theme.accent
        node.label.color = m.theme.on_accent
    else if node.role = "sort" and node.selected
        node.bg.color = thAlpha(m.theme.accent, "4D")
        node.label.color = m.theme.accent_light
    else
        node.bg.color = "0x00000057"
        node.label.color = "0xFFFFFFFF"
    end if
end sub

function buildSquareCard(item as object, w as integer) as object
    ' SquareMediaCard / ListenCard: square art, title under
    ' it, one line under that; progress along the art's
    ' bottom, the done check and badges on the art.
    g = CreateObject("roSGNode", "Group")
    bgRect = CreateObject("roSGNode", "Rectangle")
    bgRect.width = w
    bgRect.height = w
    bgRect.color = m.theme.panel_solid
    g.appendChild(bgRect)
    poster = CreateObject("roSGNode", "Poster")
    poster.width = w
    poster.height = w
    poster.loadDisplayMode = "scaleToFit"
    if item.art <> "" then rkArt(poster, item.art)
    g.appendChild(poster)
    if item.fraction > 0.0 and not item.done then addProgressBar(g, 8, w - 12, w - 16, item.fraction)
    if item.done then addWatchedCheck(g, w - 29, 7)
    addBadgeTopRight(g, w, item.badge, m.theme.hi_res)
    addCornerTopLeft(g, item.corner)
    border = buildListenBorder(w, w, "0xFFFFFFEB", 3)
    g.appendChild(border)
    title = CreateObject("roSGNode", "Label")
    title.translation = [0, w + 6]
    title.width = w
    title.height = 24
    title.font = "font:SmallBoldSystemFont"
    title.color = m.theme.text_primary
    title.text = item.title
    g.appendChild(title)
    subLab = CreateObject("roSGNode", "Label")
    subLab.translation = [0, w + 30]
    subLab.width = w
    subLab.height = 20
    subLab.font = "font:SmallSystemFont"
    subLab.color = m.theme.text_secondary
    subLab.text = item.subtitle
    g.appendChild(subLab)
    return { group: g, border: border, title: title, sub: subLab, w: w, h: w + 54 }
end function

function buildWideCard(item as object) as object
    ' WideMediaCard: 276x155 (16:9) art, title under it,
    ' subtitle under that, the progress bar along the
    ' art's bottom, the watched check at its top-right.
    w = 276
    artH = 155
    g = CreateObject("roSGNode", "Group")
    bgRect = CreateObject("roSGNode", "Rectangle")
    bgRect.width = w
    bgRect.height = artH
    bgRect.color = m.theme.panel_solid
    g.appendChild(bgRect)
    poster = CreateObject("roSGNode", "Poster")
    poster.width = w
    poster.height = artH
    poster.loadDisplayMode = "scaleToFit"
    if item.art <> "" then rkArt(poster, item.art)
    g.appendChild(poster)
    if item.fraction > 0.0 then addProgressBar(g, 8, artH - 12, w - 16, item.fraction)
    if item.done then addWatchedCheck(g, w - 29, 7)
    border = buildListenBorder(w, artH, "0xFFFFFFEB", 3)
    g.appendChild(border)
    title = CreateObject("roSGNode", "Label")
    title.translation = [0, artH + 6]
    title.width = w
    title.height = 24
    title.font = "font:SmallBoldSystemFont"
    title.color = m.theme.text_primary
    title.text = item.title
    g.appendChild(title)
    subLab = CreateObject("roSGNode", "Label")
    subLab.translation = [0, artH + 30]
    subLab.width = w
    subLab.height = 20
    subLab.font = "font:SmallSystemFont"
    subLab.color = m.theme.text_secondary
    subLab.text = item.subtitle
    g.appendChild(subLab)
    return { group: g, border: border, title: title, sub: subLab, w: w, h: artH + 54 }
end function

function buildYtListRowNode(item as object) as object
    ' The Downloaded tab's wide row: a 118x68 thumbnail
    ' (progress bar along its bottom, watched check at its
    ' top-right), a two-line title, the channel under it.
    ' DIVERGENCE: Android's row also carries a MoreActions
    ' button (the context menu, not built — see the header
    ' note in resetListenState); the row is one focus stop.
    v = item.data
    w = 1428
    h = 88
    g = CreateObject("roSGNode", "Group")
    bgRect = CreateObject("roSGNode", "Rectangle")
    bgRect.width = w
    bgRect.height = h
    bgRect.color = m.theme.panel_solid
    g.appendChild(bgRect)
    poster = CreateObject("roSGNode", "Poster")
    poster.width = 118
    poster.height = 68
    poster.translation = [10, 10]
    poster.loadDisplayMode = "scaleToFit"
    if item.art <> "" then rkArt(poster, item.art)
    g.appendChild(poster)
    if item.fraction > 0.0
        track = CreateObject("roSGNode", "Rectangle")
        track.translation = [18, 66]
        track.width = 102
        track.height = 4
        track.color = "0xFFFFFF2E"
        g.appendChild(track)
        fill = CreateObject("roSGNode", "Rectangle")
        fill.translation = [18, 66]
        fill.width = int(102 * item.fraction)
        if fill.width < 1 then fill.width = 1
        fill.height = 4
        fill.color = m.theme.accent
        g.appendChild(fill)
    end if
    if item.done
        chkBg = CreateObject("roSGNode", "Rectangle")
        chkBg.translation = [102, 14]
        chkBg.width = 22
        chkBg.height = 22
        chkBg.color = m.theme.accent
        g.appendChild(chkBg)
        chk = CreateObject("roSGNode", "Label")
        chk.translation = [102, 14]
        chk.width = 22
        chk.height = 22
        chk.horizAlign = "center"
        chk.vertAlign = "center"
        chk.font = "font:SmallBoldSystemFont"
        chk.color = "0xFFFFFFFF"
        chk.text = "✓"
        g.appendChild(chk)
    end if
    title = CreateObject("roSGNode", "Label")
    title.translation = [144, 10]
    title.width = 1240
    title.height = 52
    title.font = "font:MediumSystemFont"
    title.color = m.theme.text_primary
    title.text = v.title
    g.appendChild(title)
    subLab = CreateObject("roSGNode", "Label")
    subLab.translation = [144, 64]
    subLab.width = 1240
    subLab.height = 20
    subLab.font = "font:SmallSystemFont"
    subLab.color = m.theme.text_secondary
    subLab.text = v.channelTitle
    g.appendChild(subLab)
    border = buildListenBorder(w, h, "0xFFFFFFEB", 3)
    g.appendChild(border)
    return { group: g, border: border, title: title, sub: subLab, w: w, h: h }
end function

' ------------------------------------------------------------ heroes

sub addYtHeroRow(v as object)
    ' HeroSpotlight: the lead's thumbnail as a faded
    ' backdrop, eyebrow / title / channel, and ONE focus
    ' stop — the primary Play pill.
    g = newRowGroup()
    w = 1428
    h = 300
    bgRect = CreateObject("roSGNode", "Rectangle")
    bgRect.width = w
    bgRect.height = h
    bgRect.color = m.theme.panel_solid
    g.appendChild(bgRect)
    art = lnYtThumb(m.baseUrl, v)
    if art <> ""
        poster = CreateObject("roSGNode", "Poster")
        poster.width = w
        poster.height = h
        poster.loadDisplayMode = "scaleToFill"
        poster.opacity = 0.35
        rkArt(poster, art)
        g.appendChild(poster)
    end if
    eyebrow = CreateObject("roSGNode", "Label")
    eyebrow.translation = [36, 36]
    eyebrow.width = 900
    eyebrow.height = 24
    eyebrow.font = "font:SmallestBoldSystemFont"
    eyebrow.color = m.theme.accent_light
    eyebrow.text = "LATEST VIDEO"
    g.appendChild(eyebrow)
    title = CreateObject("roSGNode", "Label")
    title.translation = [36, 68]
    title.width = 1200
    title.height = 84
    title.font = "font:LargeBoldSystemFont"
    title.color = m.theme.text_primary
    title.text = v.title
    g.appendChild(title)
    subLab = CreateObject("roSGNode", "Label")
    subLab.translation = [36, 158]
    subLab.width = 1100
    subLab.height = 28
    subLab.font = "font:MediumSystemFont"
    subLab.color = m.theme.text_soft
    subLab.text = v.channelTitle
    g.appendChild(subLab)
    playNode = buildPillNode("Play", "primary", false)
    playNode.group.translation = [36, 216]
    g.appendChild(playNode.group)
    m.rows.Push({
        kind: "hero", height: h + 8, group: g, inner: invalid,
        nodes: [playNode], items: [{ kind: "heroAction", data: v }], focusIdx: 0, top: 0, focusable: true,
        actionNode: invalid, actionId: "", actionIdx: -1, actionTitle: ""
    })
end sub

sub addListenHeroRow(art as string, eyebrow as string, title as string, lines as object, fraction as float, leftLabel as string, primaryLabel as string, secondaryLabel as string)
    ' ListenHero at artSize 200: big square art left, the
    ' eyebrow (uppercased, as ListenHero draws it), the
    ' title, the lines, the progress bar + its left label,
    ' then the buttons — [primary, secondary] focus stops.
    g = newRowGroup()
    w = 1428
    h = 212
    posterBg = CreateObject("roSGNode", "Rectangle")
    posterBg.width = 200
    posterBg.height = 200
    posterBg.translation = [0, 6]
    posterBg.color = m.theme.panel_solid
    g.appendChild(posterBg)
    if art <> ""
        poster = CreateObject("roSGNode", "Poster")
        poster.width = 200
        poster.height = 200
        poster.translation = [0, 6]
        poster.loadDisplayMode = "scaleToFit"
        rkArt(poster, art)
        g.appendChild(poster)
    end if
    x = 230
    y = 6
    if eyebrow <> ""
        eb = CreateObject("roSGNode", "Label")
        eb.translation = [x, y]
        eb.width = 1100
        eb.height = 22
        eb.font = "font:SmallestBoldSystemFont"
        eb.color = m.theme.accent_light
        eb.text = ucase(eyebrow)
        g.appendChild(eb)
        y = y + 28
    end if
    titleLab = CreateObject("roSGNode", "Label")
    titleLab.translation = [x, y]
    titleLab.width = 1150
    titleLab.height = 76
    titleLab.font = "font:LargeBoldSystemFont"
    titleLab.color = m.theme.text_primary
    titleLab.text = title
    g.appendChild(titleLab)
    y = y + 80
    for each line in lines
        if line <> ""
            lab = CreateObject("roSGNode", "Label")
            lab.translation = [x, y]
            lab.width = 1150
            lab.height = 24
            lab.font = "font:SmallSystemFont"
            lab.color = m.theme.text_soft
            lab.text = line
            g.appendChild(lab)
            y = y + 26
        end if
    end for
    if fraction > 0.0
        addProgressBar(g, x, y + 4, 220, fraction)
        if leftLabel <> ""
            ll = CreateObject("roSGNode", "Label")
            ll.translation = [x + 232, y]
            ll.width = 300
            ll.height = 24
            ll.font = "font:SmallBoldSystemFont"
            ll.color = m.theme.text_soft
            ll.text = leftLabel
            g.appendChild(ll)
        end if
        y = y + 18
    end if
    primary = buildPillNode(primaryLabel, "primary", false)
    primary.group.translation = [x, y + 10]
    g.appendChild(primary.group)
    secondary = buildPillNode(secondaryLabel, "pill", false)
    secondary.group.translation = [x + primary.w + 12, y + 10]
    g.appendChild(secondary.group)
    m.rows.Push({
        kind: "hero", height: h + 8, group: g, inner: invalid,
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
    ' lay out: tops accumulate with a 12px gap
    y = 6
    for each row in m.rows
        row.top = y
        row.group.translation = [93, y]
        m.rowsGroup.appendChild(row.group)
        y = y + row.height + 12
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
    g = CreateObject("roSGNode", "Group")
    g.translation = [93, 0]
    return g
end function

sub addRailRow(title as string, note as string, actionLabel as string, actionId as string, actionTitle as string, items as object, cardW as integer, wideFlag as boolean)
    ' A MediaRail / Shelf: header (title, the Shelf note
    ' beside it, an optional action pill), then the cards
    ' in a horizontally scrolling inner group.
    if items.Count() = 0 then return
    g = newRowGroup()
    inner = CreateObject("roSGNode", "Group")
    inner.translation = [0, 44]
    g.appendChild(inner)
    titleLab = CreateObject("roSGNode", "Label")
    titleLab.width = 1000
    titleLab.height = 32
    titleLab.font = "font:MediumBoldSystemFont"
    titleLab.color = m.theme.text_primary
    titleLab.text = title
    g.appendChild(titleLab)
    if note <> ""
        noteLab = CreateObject("roSGNode", "Label")
        noteLab.translation = [len(title) * 12 + 10, 6]
        noteLab.width = 500
        noteLab.height = 24
        noteLab.font = "font:SmallSystemFont"
        noteLab.color = m.theme.text_secondary
        noteLab.text = note
        g.appendChild(noteLab)
    end if
    actionNode = invalid
    if actionLabel <> ""
        actionNode = buildPillNode(actionLabel, "pill", false)
        actionNode.group.translation = [1428 - actionNode.w, 0]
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
        x = x + node.w + 24
        cardH = node.h
    end for
    row = {
        kind: "rail", height: 44 + cardH + 8, group: g, inner: inner,
        nodes: nodes, items: items, focusIdx: 0, top: 0, focusable: true,
        actionNode: actionNode, actionId: actionId, actionIdx: -1, actionTitle: actionTitle
    }
    if actionNode <> invalid then row.actionIdx = items.Count()
    m.rows.Push(row)
end sub

sub addGridRows(items as object, cols as integer, cardW as integer, gap as integer)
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
                x = x + cardW + gap
                cardH = node.h
            end if
        end for
        m.rows.Push({
            kind: "grid", height: cardH, group: g, inner: invalid,
            nodes: nodes, items: rowItems, focusIdx: 0, top: 0, focusable: true,
            actionNode: invalid, actionId: "", actionIdx: -1, actionTitle: ""
        })
        i = i + cols
    end while
end sub

sub addTextRow(text as string, bigFlag as boolean)
    ' a non-focusable text row (empty-state lines, section
    ' headers like "Your shows")
    g = newRowGroup()
    lab = CreateObject("roSGNode", "Label")
    lab.width = 1428
    if bigFlag
        lab.height = 40
        lab.font = "font:MediumBoldSystemFont"
        lab.color = m.theme.text_primary
    else
        lab.height = 28
        lab.font = "font:MediumSystemFont"
        lab.color = m.theme.text_secondary
    end if
    lab.text = text
    g.appendChild(lab)
    h = 40
    if not bigFlag then h = 32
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
        kind: "retry", height: 56, group: g, inner: invalid,
        nodes: [node], items: [{ kind: "retry", data: invalid }], focusIdx: 0, top: 0, focusable: true,
        actionNode: invalid, actionId: "", actionIdx: -1, actionTitle: ""
    })
end sub

' ------------------------------------------------------------ youtube rows

sub buildYtRows()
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
    end for
end sub

sub buildYtChannelsRows()
    ov = m.ov
    if ov.channels.Count() = 0
        addTextRow("No YouTube channels followed yet.", false)
        return
    end if
    ' the adaptive grid: TV min 220, 12 gap
    cols = (1428 + 12) \ (220 + 12)
    if cols < 1 then cols = 1
    cardW = (1428 - (cols - 1) * 12) \ cols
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
    cols = (1428 + 18) \ (158 + 18)
    if cols < 1 then cols = 1
    gridW = (1428 - 18 * (cols - 1)) \ cols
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
    cols = (1428 + 18) \ (158 + 18)
    if cols < 1 then cols = 1
    gridW = (1428 - 18 * (cols - 1)) \ cols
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
    lab = CreateObject("roSGNode", "Label")
    lab.width = 130
    lab.height = 38
    lab.vertAlign = "center"
    lab.font = "font:MediumBoldSystemFont"
    lab.color = m.theme.text_primary
    lab.text = "All books"
    g.appendChild(lab)
    defs = [
        { key: "added", label: "Recently added" },
        { key: "title", label: "Title" },
        { key: "author", label: "Author" }
    ]
    nodes = []
    items = []
    x = 138
    for each d in defs
        node = buildPillNode(d.label, "sort", m.bookSort = d.key)
        node.group.translation = [x, 0]
        g.appendChild(node.group)
        nodes.Push(node)
        items.Push({ kind: "sortpill", data: d })
        x = x + node.w + 12
    end for
    m.rows.Push({
        kind: "sortchips", height: 50, group: g, inner: invalid,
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
    winH = 930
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
        else if x + w - shift > 1428
            shift = x + w - 1428
        end if
        row.inner.translation = [-shift, 44]
    end if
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
            end if
            return true
        end if
        if m.kind = "youtube" and not ytIsEmpty()
            m.focusZone = "tabs"
            applyRowFocus(row)
            buildTabs()
        end if
        return true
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
        if (m.kind = "podcasts" and m.subs.Count() = 0) or (m.kind = "audiobooks" and m.books.Count() = 0)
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
