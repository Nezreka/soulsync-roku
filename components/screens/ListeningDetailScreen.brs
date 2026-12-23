' ListeningDetailScreen — the pushed listening detail
' pages: a YouTube channel (a show whose seasons are
' years), a podcast show, an audiobook.
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of the Android code at main
' dece11dcae117ae8aa5eea50adb793068583615a (0.8.4):
'   android/app/.../player/TvYoutubeChannelDetail.kt
'     (TvYoutubeChannelDetail, TvYoutubeVideoButtons,
'     TvUnwatchedOnlyButton, nextYtVideo)
'   android/app/.../player/YoutubeChannelParts.kt
'     (ytChannelSeasons' screen wiring, requestYtVideo,
'     TvYoutubeRequestButton)
'   android/app/.../player/YoutubeWatchedParts.kt
'     (YtMarkAsk, ytUnwatchedIds)
'   android/app/.../player/ListeningScreens.kt
'     (PodcastDetailScreen, EpisodeRow, AudiobookDetailScreen,
'     ChapterSheet, bookPlayable, compactCount's screen use)
'   android/app/.../player/ResumeControls.kt
'     (rememberResumePoint, resumeAt, startOverFrom)
'   android/core/player/.../PlayerApiClient.kt
'     (fetchYoutubeChannel, fetchVideoRequestOptions,
'     requestYoutubeVideo / postVideoRequest, fetchPodcastShow,
'     fetchBookAbout, fetchBookChapters, fetchProgress,
'     fetchWatchedIds, fetchListening, markWatched)
' All data shaping lives in source/player/listeninglogic.brs
' (the ln* functions); this file owns load orchestration,
' rendering and focus. Studies: docs/pages/youtube-channel.md,
' docs/pages/podcast-detail.md, docs/pages/audiobook-detail.md.
'
' DIVERGENCE (ambient colour): Android extracts a colour
' from the backdrop bitmap and animates the page wash to
' it (channel page) / ListenBackdrop's art-derived ambient
' (listening pages). SceneGraph cannot sample a loaded
' bitmap; the channel page sits on the theme canvas under
' the baked gradient stack (DetailScreen's stand-in), and
' the listening pages keep the art faded top-right, the
' standing divergence of the other detail pages.
' DIVERGENCE (hero synopsis placement): Android's
' TvFocusableSynopsis sits in the hero text column above
' the buttons. Here the About block is an extra stop in
' the actions zone AFTER the buttons (a text node that
' fills white-12% on focus), which keeps one focus zone
' for everything the hero offers; OK opens the same
' TvTextPanel overlay. Its text now matches Android's
' spec (14sp / 20sp line height, 3 lines, 0.56 frame
' wide).
' DIVERGENCE (season focus order): Android's season view
' runs focus hero -> strip -> buttons (the buttons sit
' under the strip). The port's zone machine runs tabs ->
' actions -> rows on every detail page, so the season
' buttons (drawn under the strip, Android's geometry)
' take focus before the strip. Standing rows-model
' divergence, shared with the podcast/book pages.
'
' THE YTCHANNEL DESIGN LAYER (Dec 11, 2026): the channel
' page is a full-bleed 1920 page on Android, so it draws
' on its own full-frame layer in this component (the
' ytGroup in the XML, shifted back to the frame origin —
' the UtilityScreen guide precedent): gradient backdrop,
' one scrolling column, TvShowTabs / TvHeroButton /
' TvSeasonsShelf / TvSeasonStrip geometry at the house
' x2 scale, built by the yt* functions below. Podcast
' and audiobook keep the 1620 canvas and every builder
' they use today; nothing on their paths changed.

sub init()
    m.canvasRect = m.top.findNode("canvasRect")
    m.backdropPoster = m.top.findNode("backdropPoster")
    m.heroGroup = m.top.findNode("heroGroup")
    m.rowsClip = m.top.findNode("rowsClip")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.overlayGroup = m.top.findNode("overlayGroup")
    m.overlayInner = m.top.findNode("overlayInner")
    m.clockGroup = m.top.findNode("clockGroup")
    m.clockLabel = m.top.findNode("clockLabel")
    ' the ytchannel full-frame layer (see the header)
    m.ytGroup = m.top.findNode("ytGroup")
    m.ytCanvasRect = m.top.findNode("ytCanvasRect")
    m.ytBgGroup = m.top.findNode("ytBgGroup")
    m.ytContent = m.top.findNode("ytContent")
    m.ytHeroGroup = m.top.findNode("ytHeroGroup")
    m.ytRowsGroup = m.top.findNode("ytRowsGroup")
    m.ytLoadGroup = m.top.findNode("ytLoadGroup")
    m.ytClockGroup = m.top.findNode("ytClockGroup")
    m.ytOverlayGroup = m.top.findNode("ytOverlayGroup")
    m.ytOverlayInner = m.top.findNode("ytOverlayInner")
    m.ytBackdropGroup = invalid
    m.ytClockLabel = invalid
    ytSpinner = m.top.findNode("ytSpinner")
    if ytSpinner <> invalid
        ' a BusySpinner draws nothing until its poster
        ' has an image (the PairingScreen idiom)
        ytSpinner.poster.uri = "pkg:/images/spinner.png"
        ytSpinner.poster.width = 96
        ytSpinner.poster.height = 96
    end if
    ytBuildClock()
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
        applyTheme()
    end if
end sub

sub applyTheme()
    if m.canvasRect <> invalid then m.canvasRect.color = m.theme.bg
    if m.ytCanvasRect <> invalid then m.ytCanvasRect.color = m.theme.bg
    if m.loaded then buildHero()
    if m.rows.Count() > 0 then rebuildRows()
end sub

' the yt page's clock pill (TvDetailTopRightHud, built
' the DetailScreen way): top-right, black 36%, a white
' 12% ring, 13sp SemiBold; it fades out once the page
' scrolls (applyYtFocus).
sub ytBuildClock()
    if m.ytClockGroup = invalid then return
    m.ytClockLabel = uiLabel("", 0, 0, 10, 34, 13, "semibold", "0xFFFFFFFF", "center")
    w = uiTextWidth("12:00 AM", 13, "semibold") + 48
    g = uiGroup(1920 - 48 - w, 32)
    g.appendChild(uiRound(0, 0, w, 44, 22, "0x0000005C"))
    g.appendChild(uiRing(0, 0, w, 44, 22, 2, "0xFFFFFF1F"))
    m.ytClockLabel.translation = [0, 5]
    m.ytClockLabel.width = w
    g.appendChild(m.ytClockLabel)
    m.ytClockGroup.appendChild(g)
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
    text = iplIntStr(h12) + ":" + ms + " " + ap
    if m.clockLabel <> invalid then m.clockLabel.text = text
    if m.ytClockLabel <> invalid then m.ytClockLabel.text = text
end sub

sub onClockTimer()
    updateClock()
end sub

sub resetDetailState()
    ' a ListeningBuildTask in flight belongs to the
    ' previous detail visit (see requestDetailBuild):
    ' stop it, or its completion would draw stale data
    ' over this one
    if m.buildTask <> invalid
        m.buildTask.control = "STOP"
        m.top.removeChild(m.buildTask)
    end if
    m.buildTask = invalid
    m.buildMode = ""
    m.buildFollow = ""
    m.buildDirty = false
    m.buildDirtyMode = ""
    m.buildDirtyFollow = ""
    m.buildHadPage = false
    m.buildHadShow = false
    m.pendingPageData = invalid
    m.pendingShowData = invalid
    m.pendingResolveData = invalid
    ' the ytchannel derived caches (the build task's
    ' outputs): while ytDerivedReady the yt* helpers
    ' read them; while not, they compute fresh, the
    ' pre-task way
    m.effVideos = []
    m.ytNext = invalid
    m.ytAllW = false
    m.ytDerivedReady = false
    ' the podcast hero aggregates, computed once by the
    ' build task (invalid = not computed: the pod*
    ' helpers then compute fresh, as they always did)
    m.podAgg = invalid
    m.loaded = false
    m.failed = false
    m.revoked = false
    m.baseUrl = ""
    m.attempt = 0
    m.tagEpoch = {}
    m.kind = "podcast"
    ' "now" for the age / NEW derivations: the local zone's
    ' offset rides along (lnAge works on tz-shifted dates,
    ' Android uses the system zone). AsSeconds() is
    ' captured BEFORE ToLocalTime() (ListeningScreen's
    ' order): after the conversion AsSeconds reads back
    ' shifted, so nowSec would stop being true epoch and
    ' the offset would be applied twice
    dt = CreateObject("roDateTime")
    m.nowSec = dt.AsSeconds()
    utcSec = dt.AsSeconds()
    dt.ToLocalTime()
    m.tzOffsetSec = dt.AsSeconds() - utcSec
    ' hero + rows focus (the MusicDetailScreen rows model)
    m.actions = []
    m.actionNodes = []
    m.actionIdx = 0
    m.focusZone = "actions"
    m.rows = []
    m.rowIdx = 0
    m.rowsScrollY = 0
    ' the yt layer's scroll model: one column, the hero
    ' sections and the rows stacked in content coords
    m.ytScrollY = 0
    m.ytRowsTop = 0
    m.ytContentH = 0
    m.tabs = []
    m.tabNodes = []
    m.tabIdx = 0
    ' overlays: "" | "text" | "ask" | "chapters"
    m.overlay = ""
    m.overlayFocus = 0
    m.textPanel = invalid
    m.ask = invalid
    ' rememberResumePoint's cache: "type:id" -> ms, seeded
    ' with resumePointMs(fallback) while the fetch flies
    m.resumeCache = {}
    m.resumePending = {}
    m.resumeFallback = {}
    m.progressTagKey = {}
    ' ytchannel state
    m.channel = invalid
    m.channelLoaded = false
    m.videos = []
    m.intIdOf = {}
    m.watchedIds = {}
    m.watchedOverrides = {}
    m.wantedOverrides = {}
    m.unwatchedOnly = invalid
    m.seasons = []
    m.seasonTab = invalid
    m.focusedIntId = 0
    m.focusStripOnOpen = false
    m.requestMode = "ask"
    m.reqResult = {}
    m.reqBusy = {}
    m.heroFocusInit = false
    ' podcast state
    m.sub = invalid
    m.show = invalid
    m.playedSet = {}
    m.progressRows = []
    m.progressMap = {}
    m.filter = "all"
    m.showAttempt = 0
    ' audiobook state
    m.book = invalid
    m.bookResolved = true
    m.about = invalid
    m.chapters = []
    m.finished = false
    m.durationSec = -1.0
    m.bookResumeMs = 0&
end sub

' ------------------------------------------------------------ load

sub startDetail()
    kind = m.top.kind
    subData = m.top.subData
    bookData = m.top.bookData
    resetDetailState()
    m.kind = kind
    m.top.subData = subData
    m.top.bookData = bookData
    record = vaultLoad()
    if record = invalid
        m.top.deviceRevoked = true
        return
    end if
    m.baseUrl = record.last_working_base_url
    while right(m.baseUrl, 1) = "/"
        m.baseUrl = left(m.baseUrl, len(m.baseUrl) - 1)
    end while
    if m.kind = "ytchannel"
        ' the channel page lives on its full-frame
        ' layer: the 1620 chrome stays hidden for the
        ' whole visit and the centered spinner (no
        ' skeleton — Android's LoadingBox) shows until
        ' the channel lands
        m.canvasRect.visible = false
        m.backdropPoster.visible = false
        m.heroGroup.visible = false
        m.rowsClip.visible = false
        m.loadingGroup.visible = false
        m.clockGroup.visible = false
        m.ytGroup.visible = true
        m.ytLoadGroup.visible = true
    else
        m.loadingGroup.visible = true
        m.rowsClip.visible = false
    end if
    if m.kind = "ytchannel"
        ' TvYoutubeChannelDetail's two effects: the request
        ' options on their own, then the channel with the
        ' watched ids behind it. Loading until the channel
        ' lands (a channel Error is swallowed there: the
        ' page draws with the fallback title and no videos).
        fireApi("options", "get", "/api/video/requests/options", "")
        fireApi("channel", "get", "/api/player/youtube/channel/" + m.top.channelId, "")
        fireApi("ytwatched", "get", "/api/player/watched?item_type=youtube", "")
    else if m.kind = "podcast"
        if subData <> invalid and rkType(subData) = "roAssociativeArray"
            m.sub = subData
            firePodcastLoads()
        else
            ' Pushed with only the sub's id (Home's podcast
            ' cards carry no feed URL): resolve the sub from
            ' the watchlist first, then load as usual.
            fireApi("subs", "get", "/api/podcasts/watchlist", "")
        end if
    else if m.kind = "audiobook"
        if bookData <> invalid and rkType(bookData) = "roAssociativeArray"
            m.book = bookData
            m.bookResolved = true
            fireBookLoads()
        else
            ' Pushed with only the asin (Home's audiobook
            ' cards): resolve the book from the library
            ' first, then load as usual.
            m.bookResolved = false
            fireApi("booksresolve", "get", "/api/audiobooks/library", "")
        end if
    end if
end sub

sub firePodcastLoads()
    fireApi("show", "get", "/api/podcasts/show?url=" + hmUrlEncode(m.sub.feedUrl), "")
    fireApi("podwatched", "get", "/api/player/watched?item_type=podcast_episode", "")
    fireApi("listening", "get", "/api/player/continue?item_type=audiobook,podcast_episode&limit=50", "")
end sub

sub fireBookLoads()
    if m.book.runtimeMinutes > 0 then m.durationSec = m.book.runtimeMinutes * 60.0
    ' AudiobookDetailScreen's four parallel fetches;
    ' each failure leaves its default (an about Error —
    ' an older server — leaves the page book-only)
    asin = hmUrlEncode(m.book.asin)
    fireApi("about", "get", "/api/audiobooks/library/" + asin + "/about", "")
    fireApi("chapters", "get", "/api/player/playable/audiobook/" + asin, "")
    fireApi("bookwatched", "get", "/api/player/watched?item_type=audiobook", "")
    fireApi("listening", "get", "/api/player/continue?item_type=audiobook,podcast_episode&limit=50", "")
    ensureResume("audiobook", m.book.asin, 0&)
    ' no loading state on this page: it draws from the
    ' book at once and the fetches fill in
    m.loaded = true
    m.loadingGroup.visible = false
    m.rowsClip.visible = true
    buildHero()
    rebuildRows()
end sub

sub fireApi(tag as string, operation as string, path as string, body as string)
    m.attempt = m.attempt + 1
    m.tagEpoch[tag] = m.attempt
    task = CreateObject("roSGNode", "ApiTask")
    if task = invalid
        onApiResult(tag, "unreachable", invalid, "", 0)
        return
    end if
    m.top.appendChild(task)
    task.observeField("outcome", "onApiOutcomeField")
    task.tag = tag
    task.operation = operation
    task.path = path
    task.body = body
    task.epoch = m.attempt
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
    response = task.response
    httpCode = task.httpCode
    m.top.removeChild(task)
    if m.tagEpoch.DoesExist(tag) and epoch < m.tagEpoch[tag] then return
    onApiResult(tag, outcome, data, response, httpCode)
end sub

sub onApiResult(tag as string, outcome as string, data as dynamic, response as string, httpCode as integer)
    if outcome = "unauthorized"
        if not m.revoked
            m.revoked = true
            m.top.deviceRevoked = true
        end if
        return
    end if
    if left(tag, 9) = "progress:"
        onProgressResult(tag, outcome, data)
        return
    end if
    if tag = "options"
        if outcome = "success" and data <> invalid
            modes = lnParseRequestModes(data)
            m.requestMode = modes.youtube
            if m.loaded then buildHero()
        end if
        return
    end if
    if tag = "channel"
        onChannelResult(outcome, data)
        return
    end if
    if tag = "ytwatched"
        if outcome = "success" and data <> invalid
            m.watchedIds = lnParseWatchedSet(data)
            if m.channelLoaded
                refreshYtSeasons("redraw")
            else if m.buildTask <> invalid and m.buildMode = "ytchannel"
                ' landed while the channel build is in
                ' flight: it snapshotted the old watched
                ' ids, so coalesce a follow-up build that
                ' re-derives with these
                requestDetailBuild("ytchannel", "redraw")
            end if
        end if
        return
    end if
    if tag = "subs"
        ' The id-only push's resolution: find the sub in
        ' the watchlist, then run the normal loads. A
        ' failed resolve (or an id the list does not hold)
        ' lands in the error state with NO sub: no stub is
        ' fabricated and no show fetch fires — Android's
        ' page has no sub to show without one. Retry
        ' (actRetry) refires this resolve first.
        parsedSubs = invalid
        if outcome = "success" and data <> invalid then parsedSubs = lnParsePodcastSubs(data)
        if parsedSubs <> invalid
            for each s in parsedSubs
                if s.idStr = m.top.itemId then m.sub = s
            end for
        end if
        if m.sub = invalid
            m.failed = true
            m.loaded = true
            m.loadingGroup.visible = false
            m.rowsClip.visible = true
            buildPodcastHero()
            rebuildRows()
            return
        end if
        firePodcastLoads()
        return
    end if
    if tag = "booksresolve"
        ' The id-only push's resolution: the whole-
        ' library parse runs on the build task (see
        ' requestDetailBuild); finishBookResolve finds
        ' the book in its output, or stubs it, and runs
        ' the normal loads.
        if outcome = "success" and data <> invalid
            m.pendingResolveData = data
            requestDetailBuild("bookresolve", "resolve")
        else
            finishBookResolve(invalid)
        end if
        return
    end if
    if tag = "show"
        onShowResult(outcome, data)
        return
    end if
    if tag = "podwatched"
        if outcome = "success" and data <> invalid
            m.playedSet = lnParseWatchedSet(data)
            if m.buildTask <> invalid and m.buildMode = "poddetail"
                ' a build is deriving from the old set:
                ' coalesce a follow-up that re-snapshots
                ' it (the hero aggregates read this set)
                requestDetailBuild("poddetail", "herorows")
            else if m.loaded
                ' the hero aggregates read the played
                ' set: recompute them on the build task,
                ' rows redraw when it lands
                if m.show <> invalid
                    refreshPodAgg("rows")
                else
                    rebuildRows()
                end if
            end if
        end if
        return
    end if
    if tag = "listening"
        if outcome = "success" and data <> invalid
            rows = hmParseContinueItems(data)
            if m.kind = "podcast"
                m.progressRows = lnRowsForType(rows, "podcast_episode")
                m.progressMap = lnProgressMap(m.progressRows)
                if m.buildTask <> invalid and m.buildMode = "poddetail"
                    ' same in-flight treatment as
                    ' podwatched above (the next-episode
                    ' aggregates read this map)
                    requestDetailBuild("poddetail", "herorows")
                else if m.loaded
                    if m.show <> invalid
                        refreshPodAgg("rows")
                    else
                        rebuildRows()
                    end if
                end if
            else if m.kind = "audiobook"
                ' fetchListening's firstOrNull: the FIRST
                ' matching row only, its durationSeconds
                ' taken verbatim — a null duration (the -1.0
                ' sentinel) leaves the runtime-derived value
                ' alone, and no later row overwrites
                for each r in rows
                    if r.itemType = "audiobook" and r.itemId = m.book.asin
                        if r.durationSeconds <> -1.0 then m.durationSec = r.durationSeconds
                        exit for
                    end if
                end for
                if m.loaded then buildHero()
            end if
        end if
        return
    end if
    if tag = "about"
        if outcome = "success" and data <> invalid
            parsedAbout = lnParseBookAbout(data)
            if parsedAbout <> invalid then m.about = parsedAbout
            if not m.bookResolved and m.about.book <> invalid
                ' the id-only push's stub gives way to the
                ' book the about response itself carries
                m.book = m.about.book
                m.bookResolved = true
                if m.book.runtimeMinutes > 0 and m.durationSec < 0 then m.durationSec = m.book.runtimeMinutes * 60.0
            end if
            if m.loaded
                buildHero()
                rebuildRows()
            end if
        end if
        return
    end if
    if tag = "chapters"
        if outcome = "success" and data <> invalid
            m.chapters = lnParseBookChapters(m.baseUrl, data)
            if m.loaded
                buildHero()
                rebuildRows()
            end if
        end if
        return
    end if
    if tag = "bookwatched"
        if outcome = "success" and data <> invalid
            m.finished = lnParseWatchedSet(data).DoesExist(m.book.asin)
            if m.loaded then buildHero()
        end if
        return
    end if
    if left(tag, 8) = "request:"
        onYtRequestResult(tag, outcome, response, httpCode)
        return
    end if
    ' "watched" writes: fire and forget, like Android's
    ' scope.launch { api.markWatched(...) } — the local
    ' state already flipped at the call site
end sub

' ------------------------------------------------------------ resume points
' rememberResumePoint (ResumeControls.kt): the point seeds
' at resumePointMs(fallbackMs); a landed fetch reads
' resumePointMs(position, finished) off its row, or
' resumePointMs(fallbackMs) when there is no row.
' DIVERGENCE: Android's failure branch reads an offline
' download's own saved place; Roku has no offline store,
' so any failure outcome reads 0.

sub ensureResume(itemType as string, itemId as string, fallbackMs as longinteger)
    if itemId = "" then return
    key = itemType + ":" + itemId
    if m.resumeCache.DoesExist(key) then return
    m.resumeCache[key] = vdResumePointMs(fallbackMs, false)
    m.resumeFallback[key] = fallbackMs
    tag = "progress:" + key
    m.progressTagKey[tag] = key
    fireApi(tag, "get", "/api/player/progress?item_type=" + itemType + "&item_id=" + hmUrlEncode(itemId), "")
end sub

function resumeFor(itemType as string, itemId as string) as longinteger
    key = itemType + ":" + itemId
    if m.resumeCache.DoesExist(key) then return m.resumeCache[key]
    return 0&
end function

sub onProgressResult(tag as string, outcome as string, data as dynamic)
    if not m.progressTagKey.DoesExist(tag) then return
    key = m.progressTagKey[tag]
    fallback = 0&
    if m.resumeFallback.DoesExist(key) then fallback = m.resumeFallback[key]
    ms = 0&
    if outcome = "success"
        ms = vdResumeFromProgress(vdParseProgress(data), fallback)
    end if
    ' any other outcome: 0 (the DIVERGENCE above)
    changed = true
    if m.resumeCache.DoesExist(key) and m.resumeCache[key] = ms then changed = false
    m.resumeCache[key] = ms
    if m.kind = "audiobook" then m.bookResumeMs = ms
    if changed and m.loaded
        buildHero()
        if m.kind = "audiobook" then rebuildRows()
    end if
end sub

' ------------------------------------------------------------ watched writes

sub postWatched(itemType as string, itemId as string, watchedFlag as boolean, itemIds as object)
    fireApi("watched", "post", "/api/player/watched", vdMarkWatchedBody(itemType, itemId, watchedFlag, itemIds))
end sub

' A watched mark, either way, starts the items over (the
' server finished or dropped their rows): the page forgets
' the old places so Play reads 0 and no bar is drawn.
sub ytForgetPlaces(ids as object)
    lnForgetResume(m.resumeCache, m.progressTagKey, "youtube", ids)
    lnResetVideoPlaces(m.videos, ids)
end sub

sub podForgetPlaces(keys as object)
    m.progressRows = lnDropProgressRows(m.progressRows, keys)
    m.progressMap = lnProgressMap(m.progressRows)
end sub

' ------------------------------------------------------------ shared node builders

function buildDetailPill(label as string, primary as boolean) as object
    w = len(label) * 11 + 56
    g = CreateObject("roSGNode", "Group")
    bg = CreateObject("roSGNode", "Rectangle")
    bg.width = w
    bg.height = 46
    if primary
        bg.color = m.theme.accent
    else
        bg.color = "0x00000057"
    end if
    g.appendChild(bg)
    lab = CreateObject("roSGNode", "Label")
    lab.width = w
    lab.height = 46
    lab.horizAlign = "center"
    lab.vertAlign = "center"
    lab.font = "font:SmallBoldSystemFont"
    lab.text = label
    if primary
        lab.color = m.theme.on_accent
    else
        lab.color = "0xFFFFFFFF"
    end if
    g.appendChild(lab)
    return { group: g, bg: bg, label: lab, w: w }
end function

function buildDetailBorder(w as integer, h as integer, color as string, t as integer) as object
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

sub addHeroLabel(x as integer, y as integer, w as integer, h as integer, font as string, color as string, text as string) as object
    lab = CreateObject("roSGNode", "Label")
    lab.translation = [x, y]
    lab.width = w
    lab.height = h
    lab.font = font
    lab.color = color
    lab.text = text
    m.heroGroup.appendChild(lab)
    return lab
end sub

sub addHeroPoster(x as integer, y as integer, w as integer, h as integer, uri as string)
    bgRect = CreateObject("roSGNode", "Rectangle")
    bgRect.translation = [x, y]
    bgRect.width = w
    bgRect.height = h
    bgRect.color = m.theme.panel_solid
    m.heroGroup.appendChild(bgRect)
    if uri <> ""
        poster = CreateObject("roSGNode", "Poster")
        poster.translation = [x, y]
        poster.width = w
        poster.height = h
        poster.loadDisplayMode = "scaleToFit"
        rkArt(poster, uri)
        m.heroGroup.appendChild(poster)
    end if
end sub

sub clearHero()
    if m.kind = "ytchannel"
        while m.ytHeroGroup.getChildCount() > 0
            m.ytHeroGroup.removeChildIndex(0)
        end while
        m.actions = []
        m.actionNodes = []
        m.tabNodes = []
        return
    end if
    while m.heroGroup.getChildCount() > 0
        m.heroGroup.removeChildIndex(0)
    end while
    m.actions = []
    m.actionNodes = []
    m.tabNodes = []
end sub

sub buildHero()
    if not m.loaded then return
    clearHero()
    if m.kind = "ytchannel" then buildYtHero()
    if m.kind = "podcast" then buildPodcastHero()
    if m.kind = "audiobook" then buildBookHero()
    styleActions()
    styleTabs()
end sub

' the actions row(s): pills flow left to right from x;
' an "about" stop (isText) drops to its own line under
' the pills, as the hero's synopsis sits under the
' buttons on Android
sub layoutActions(x0 as integer, y as integer)
    x = x0
    for i = 0 to m.actions.Count() - 1
        act = m.actions[i]
        if act.DoesExist("isText") and act.isText
            node = buildAboutNode(act.label)
            node.group.translation = [x0, y + 60]
            m.heroGroup.appendChild(node.group)
            m.actionNodes.Push(node)
        else
            node = buildDetailPill(act.label, act.primary)
            if x + node.w > 1521 and x > x0
                x = x0
                y = y + 60
            end if
            node.group.translation = [x, y]
            m.heroGroup.appendChild(node.group)
            m.actionNodes.Push(node)
            x = x + node.w + 14
        end if
    end for
end sub

function buildAboutNode(text as string) as object
    g = CreateObject("roSGNode", "Group")
    lab = CreateObject("roSGNode", "Label")
    lab.width = 800
    lab.height = 72
    lab.font = "font:SmallSystemFont"
    lab.color = m.theme.text_soft
    lab.wrap = true
    lab.text = text
    g.appendChild(lab)
    border = buildDetailBorder(800, 72, "0xFFFFFFEB", 3)
    g.appendChild(border)
    return { group: g, bg: invalid, label: lab, border: border, w: 800 }
end function

sub styleActions()
    if m.kind = "ytchannel"
        layoutYtActions()
        return
    end if
    for i = 0 to m.actionNodes.Count() - 1
        node = m.actionNodes[i]
        act = m.actions[i]
        if node.bg = invalid
            ' the About text stop: a focus border, no fill
            if node.border <> invalid then node.border.visible = (m.focusZone = "actions" and m.actionIdx = i)
        else if m.focusZone = "actions" and m.actionIdx = i
            node.bg.color = "0xFFFFFFFF"
            node.label.color = m.theme.ink
        else if act.primary
            node.bg.color = m.theme.accent
            node.label.color = m.theme.on_accent
        else if act.DoesExist("active") and act.active
            node.bg.color = m.theme.accent
            node.label.color = m.theme.on_accent
        else
            node.bg.color = "0x00000057"
            node.label.color = "0xFFFFFFFF"
        end if
    end for
end sub

sub styleTabs()
    if m.kind = "ytchannel"
        styleYtTabs()
        return
    end if
    for i = 0 to m.tabNodes.Count() - 1
        node = m.tabNodes[i]
        selected = (m.tabs[i].season = tabSeasonValue())
        if m.focusZone = "tabs" and m.tabIdx = i
            node.bg.color = "0xFFFFFFFF"
            node.label.color = m.theme.ink
        else if selected
            node.bg.color = thAlpha(m.theme.accent, "52")
            node.label.color = "0xFFFFFFFF"
        else
            node.bg.color = "0x00000057"
            node.label.color = "0xFFFFFFFF"
        end if
    end for
end sub

function tabSeasonValue() as integer
    if m.seasonTab = invalid then return -9999
    return m.seasonTab
end function

' (the ytchannel tab strip is buildYtTabsRow, on the
' yt layer — see the yt hero section)

' ------------------------------------------------------------ rows model

function newRowGroup() as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [93, 0]
    return g
end function

sub addLabelRow(text as string, big as boolean)
    g = newRowGroup()
    lab = CreateObject("roSGNode", "Label")
    lab.width = 1428
    lab.height = 36
    if big
        lab.font = "font:MediumBoldSystemFont"
        lab.color = m.theme.text_primary
    else
        lab.font = "font:SmallSystemFont"
        lab.color = m.theme.text_secondary
    end if
    lab.text = text
    g.appendChild(lab)
    m.rows.Push({
        kind: "label", height: 44, group: g, inner: invalid,
        nodes: [], items: [], focusIdx: 0, top: 0, focusable: false
    })
end sub

' a rail of cards: heading + a horizontal inner group the
' focus code pans (the MusicDetailScreen rail grain)
sub addRailRow(heading as string, note as string, items as object, cardW as integer, builderName as string)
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
    titleLab.text = heading
    g.appendChild(titleLab)
    if note <> ""
        noteLab = CreateObject("roSGNode", "Label")
        noteLab.translation = [len(heading) * 13 + 16, 4]
        noteLab.width = 600
        noteLab.height = 26
        noteLab.font = "font:SmallSystemFont"
        noteLab.color = m.theme.text_secondary
        noteLab.text = note
        g.appendChild(noteLab)
    end if
    nodes = []
    x = 0
    cardH = 0
    for each item in items
        node = invalid
        if builderName = "book" then node = buildBookCard(item, cardW)
        node.group.translation = [x, 0]
        inner.appendChild(node.group)
        nodes.Push(node)
        x = x + node.w + 24
        cardH = node.h
    end for
    rowKind = "rail"
    if builderName = "strip" then rowKind = "strip"
    m.rows.Push({
        kind: rowKind, height: 44 + cardH + 8, group: g, inner: inner,
        nodes: nodes, items: items, focusIdx: 0, top: 0, focusable: true
    })
end sub

sub rebuildRows()
    if m.kind = "ytchannel"
        rebuildYtRows()
        return
    end if
    while m.rowsGroup.getChildCount() > 0
        m.rowsGroup.removeChildIndex(0)
    end while
    m.rows = []
    if not m.loaded then return
    if m.kind = "ytchannel" then buildYtRows()
    if m.kind = "podcast" then buildPodcastRows()
    if m.kind = "audiobook" then buildBookRows()
    y = 6
    for each row in m.rows
        row.top = y
        row.group.translation = [93, y]
        m.rowsGroup.appendChild(row.group)
        y = y + row.height + 12
    end for
    if m.rowIdx >= m.rows.Count() then m.rowIdx = m.rows.Count() - 1
    if m.rowIdx < 0 then m.rowIdx = 0
    if m.rows.Count() > 0 and not m.rows[m.rowIdx].focusable
        for i = 0 to m.rows.Count() - 1
            if m.rows[i].focusable
                m.rowIdx = i
                exit for
            end if
        end for
    end if
    applyDetailFocus(invalid)
end sub

sub applyDetailFocus(prevRow as dynamic)
    if m.kind = "ytchannel"
        applyYtFocus(prevRow)
        return
    end if
    if prevRow <> invalid and rkType(prevRow) = "roAssociativeArray"
        styleDetailRow(prevRow, false)
    end if
    if m.rows.Count() = 0 then return
    if m.rowIdx < 0 then m.rowIdx = 0
    if m.rowIdx >= m.rows.Count() then m.rowIdx = m.rows.Count() - 1
    row = m.rows[m.rowIdx]
    if m.focusZone = "rows" then styleDetailRow(row, true)
    winH = 1080 - m.rowsClip.translation[1]
    top = row.top
    bottom = top + row.height
    if top - m.rowsScrollY < 0
        m.rowsScrollY = top
    else if bottom - m.rowsScrollY > winH
        m.rowsScrollY = bottom - winH
    end if
    if m.rowsScrollY < 0 then m.rowsScrollY = 0
    m.rowsGroup.translation = [0, -m.rowsScrollY]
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
        innerY = 44
        if row.kind = "strip" then innerY = 0
        row.inner.translation = [-shift, innerY]
    end if
end sub

sub styleDetailRow(row as object, focused as boolean)
    if row.kind = "episode"
        node = row.nodes[0]
        if focused and row.focusIdx = 1
            node.border.visible = false
            if node.toggleBorder <> invalid then node.toggleBorder.visible = true
            node.bgRect.color = "0x00000000"
        else if focused
            node.border.visible = true
            if node.toggleBorder <> invalid then node.toggleBorder.visible = false
            node.bgRect.color = m.theme.panel2
        else
            node.border.visible = false
            if node.toggleBorder <> invalid then node.toggleBorder.visible = false
            node.bgRect.color = "0x00000000"
        end if
        return
    end if
    if row.kind = "chips"
        for i = 0 to row.nodes.Count() - 1
            node = row.nodes[i]
            on = focused and row.focusIdx = i
            selected = (row.items[i].id = m.filter)
            if on
                node.bg.color = "0xFFFFFFFF"
                node.label.color = m.theme.ink
            else if selected
                node.bg.color = thAlpha(m.theme.accent, "52")
                node.label.color = "0xFFFFFFFF"
            else
                node.bg.color = "0x00000057"
                node.label.color = "0xFFFFFFFF"
            end if
        end for
        return
    end if
    for i = 0 to row.nodes.Count() - 1
        node = row.nodes[i]
        on = focused and row.focusIdx = i
        if node.border <> invalid then node.border.visible = on
    end for
end sub

function detailRowStops(row as object) as integer
    if row.kind = "episode" then return row.nodes[0].stops
    return row.items.Count()
end function

' ------------------------------------------------------------ build task
' The page's heavy derivations — the channel page's
' parse + effective videos + seasons, the podcast
' show's parse + hero aggregates, the audiobook
' id-resolve's whole-library parse — run on a
' ListeningBuildTask, not this thread (the Home /
' Library pattern): the screen snapshots its inputs,
' and the completion applies the finished structures
' and performs the follow-up draw the caller would
' have done synchronously. Requests that land while
' a build runs coalesce into one follow-up build
' carrying the strongest follow-up.

function followRank(f as string) as integer
    if f = "channel" then return 5
    if f = "show" then return 4
    if f = "resolve" then return 4
    if f = "herorows" then return 3
    if f = "redraw" then return 2
    if f = "rows" then return 1
    return 0
end function

sub requestDetailBuild(mode as string, follow as string)
    ' A "channel" follow means finishChannelLoad —
    ' the season tab + focus re-init. Once a channel
    ' load has completed, a "channel" request that
    ' survived coalescing is really just a redraw:
    ' re-running the load tail would yank the tab
    ' and focus back to the open state.
    if follow = "channel" and m.channelLoaded then follow = "redraw"
    if m.buildTask <> invalid
        m.buildDirty = true
        ' mode and follow are stored as a pair, from
        ' the winning request: keeping the latest
        ' mode beside the strongest follow could pair
        ' one request's mode with another's follow-up
        if followRank(follow) >= followRank(m.buildDirtyFollow)
            m.buildDirtyMode = mode
            m.buildDirtyFollow = follow
        end if
        return
    end if
    startDetailBuild(mode, follow)
end sub

sub startDetailBuild(mode as string, follow as string)
    ' Any outstanding build means the derived caches
    ' are stale from this moment: the follow-up build
    ' onDetailBuildDone starts (below) bypasses the
    ' refresh entries (refreshYtSeasons / refreshPodAgg)
    ' that normally invalidate first, so invalidate
    ' here, per mode. The yt* / pod* helpers then
    ' compute fresh for any draw that lands while
    ' this build runs, and the apply functions mark
    ' the caches current again when it lands.
    if mode = "ytchannel"
        m.ytDerivedReady = false
    else if mode = "poddetail"
        m.podAgg = invalid
    end if
    m.buildHadPage = (m.pendingPageData <> invalid)
    m.buildHadShow = (m.pendingShowData <> invalid)
    task = CreateObject("roSGNode", "ListeningBuildTask")
    if task = invalid
        ' No task, no page: run the same derivation
        ' inline rather than sit on the loading state.
        buildDetailInline(mode, follow)
        return
    end if
    m.top.appendChild(task)
    task.observeField("done", "onDetailBuildDone")
    task.mode = mode
    if mode = "ytchannel"
        task.pageData = m.pendingPageData
        task.videosIn = m.videos
        task.watchedIds = m.watchedIds
        task.watchedOverrides = m.watchedOverrides
        task.wantedOverrides = m.wantedOverrides
        task.unwatchedOnly = m.unwatchedOnly
        m.pendingPageData = invalid
    else if mode = "poddetail"
        task.showData = m.pendingShowData
        task.showIn = m.show
        task.playedSet = m.playedSet
        task.progressMap = m.progressMap
        m.pendingShowData = invalid
    else if mode = "bookresolve"
        task.booksData = m.pendingResolveData
        m.pendingResolveData = invalid
    end if
    m.buildTask = task
    m.buildMode = mode
    m.buildFollow = follow
    m.buildDirty = false
    m.buildDirtyMode = ""
    m.buildDirtyFollow = ""
    task.control = "RUN"
end sub

sub onDetailBuildDone(event as object)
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
    mode = m.buildMode
    follow = m.buildFollow
    m.buildTask = invalid
    m.top.removeChild(task)
    m.buildMode = ""
    m.buildFollow = ""
    ' A revocation that landed mid-build (Home's
    ' onBuildDone guards the same way): draw nothing.
    if m.revoked then return
    if mode = "ytchannel"
        applyYtBuild(task)
        if follow = "channel"
            finishChannelLoad()
        else
            buildHero()
            rebuildRows()
        end if
    else if mode = "poddetail"
        if task.showOut <> invalid then m.show = task.showOut
        if m.show = invalid
            ' no show (a first load whose parse failed):
            ' the retry state, exactly as onShowResult
            ' drew it
            m.failed = true
            m.loaded = true
            m.loadingGroup.visible = false
            m.rowsClip.visible = true
            buildPodcastHero()
            rebuildRows()
        else
            applyPodAgg(task)
            if follow = "show"
                m.failed = false
                m.loaded = true
                m.loadingGroup.visible = false
                m.rowsClip.visible = true
                buildHero()
                rebuildRows()
            else if follow = "herorows"
                buildHero()
                rebuildRows()
            else
                rebuildRows()
            end if
        end if
    else if mode = "bookresolve"
        finishBookResolve(task.booksOut)
    end if
    if m.buildDirty
        dMode = m.buildDirtyMode
        dFollow = m.buildDirtyFollow
        m.buildDirty = false
        m.buildDirtyMode = ""
        m.buildDirtyFollow = ""
        if dMode <> "" then requestDetailBuild(dMode, dFollow)
    end if
end sub

sub applyYtBuild(task as object)
    if m.buildHadPage
        m.buildHadPage = false
        m.channel = task.channelOut
        m.videos = task.videosOut
        m.intIdOf = task.intIdOfOut
    end if
    m.effVideos = task.effVideos
    m.seasons = task.seasons
    m.ytNext = task.nextVideo
    m.ytAllW = task.allWatched
    m.ytDerivedReady = true
end sub

sub applyPodAgg(task as object)
    m.podAgg = {
        keys: task.podKeys, unplayedCount: task.podUnplayed,
        allPlayed: task.podAllPlayed, nextEp: task.podNextEp, nextPos: task.podNextPos
    }
end sub

' The channel load's tail (onChannelResult's, once the
' build has applied the page + seasons): the initial
' season tab, the first draw, the open-focus rule.
sub finishChannelLoad()
    m.channelLoaded = true
    m.loaded = true
    m.ytLoadGroup.visible = false
    ' the initial season tab: focusVideoId's year,
    ' computed from its video's publishedAt (Android's
    ' focusYear)
    if m.top.focusVideoId <> ""
        for each v in m.videos
            if v.id = m.top.focusVideoId
                yv = hmIntOrInvalid(left(v.publishedAt, 4))
                if yv <> invalid then m.seasonTab = yv
            end if
        end for
        m.focusStripOnOpen = true
    end if
    if m.seasonTab <> invalid
        s = currentSeason()
        if s <> invalid then initFocusedEpisode(s)
    end if
    buildHero()
    rebuildRows()
    ' Android's FocusOnOpen lands on Play, or on the
    ' Mark watched button when there is no next video
    if not m.heroFocusInit
        m.heroFocusInit = true
        m.focusZone = "actions"
        m.actionIdx = 0
        if ytNextVideo() = invalid
            for i = 0 to m.actions.Count() - 1
                if m.actions[i].id = "markchannel" then m.actionIdx = i
            end for
        end if
        styleActions()
    end if
end sub

' The id-only push's resolution tail: find the book in
' the parsed library, then run the normal loads. An
' unresolvable asin leaves a stub book; the about
' fetch may still carry the real one (adopted in the
' "about" result).
sub finishBookResolve(parsedBooks as dynamic)
    if parsedBooks <> invalid
        for each b in parsedBooks
            if b.asin = m.top.itemId then m.book = b
        end for
    end if
    if m.book = invalid
        m.book = { asin: m.top.itemId, title: "Audiobook", author: "", narrator: "", seriesTitle: "", runtimeMinutes: -1, coverUrl: "", seriesSequence: "", importedAt: "" }
    else
        m.bookResolved = true
    end if
    fireBookLoads()
end sub

' refreshPodAgg is the podcast aggregates' request
' entry (see requestDetailBuild): follow names the
' redraw the caller would have done synchronously —
' "show" (the show load's tail), "herorows" (hero +
' rows), "rows". The cached aggregates are dropped
' first, so a draw that lands mid-build computes
' fresh from the current sets instead of reading
' stale counts.
sub refreshPodAgg(follow as string)
    m.podAgg = invalid
    requestDetailBuild("poddetail", follow)
end sub

' The pre-task derivations, kept as the no-task
' fallback: the same ln* calls the task makes, on
' this thread, then the same follow-up draws.
sub buildDetailInline(mode as string, follow as string)
    if mode = "ytchannel"
        if m.pendingPageData <> invalid
            page = lnParseYtChannelPage(m.pendingPageData)
            m.pendingPageData = invalid
            if page <> invalid
                m.channel = page.channel
                m.videos = page.videos
                m.intIdOf = {}
                for i = 0 to m.videos.Count() - 1
                    m.intIdOf[m.videos[i].id] = i + 1
                end for
            else
                m.channel = invalid
                m.videos = []
                m.intIdOf = {}
            end if
        end if
        eff = ytEffectiveVideosCalc()
        shown = eff
        if m.unwatchedOnly <> invalid
            shown = []
            for each v in eff
                if m.unwatchedOnly.DoesExist(v.id) then shown.Push(v)
            end for
        end if
        m.effVideos = eff
        m.seasons = lnYtSeasons(shown, m.intIdOf)
        m.ytNext = lnNextYtVideo(eff)
        m.ytAllW = false
        if m.videos.Count() > 0
            m.ytAllW = true
            for each v in eff
                if not v.watchedEff then m.ytAllW = false
            end for
        end if
        m.ytDerivedReady = true
        if follow = "channel"
            finishChannelLoad()
        else
            buildHero()
            rebuildRows()
        end if
    else if mode = "poddetail"
        if m.pendingShowData <> invalid
            parsed = lnParsePodcastShow(m.pendingShowData)
            m.pendingShowData = invalid
            if parsed <> invalid then m.show = parsed
        end if
        if m.show = invalid
            m.failed = true
            m.loaded = true
            m.loadingGroup.visible = false
            m.rowsClip.visible = true
            buildPodcastHero()
            rebuildRows()
        else
            ' the aggregates stay uncomputed: the pod*
            ' helpers compute fresh from the current
            ' sets, as they always did
            m.podAgg = invalid
            if follow = "show"
                m.failed = false
                m.loaded = true
                m.loadingGroup.visible = false
                m.rowsClip.visible = true
                buildHero()
                rebuildRows()
            else if follow = "herorows"
                buildHero()
                rebuildRows()
            else
                rebuildRows()
            end if
        end if
    else if mode = "bookresolve"
        parsedBooks = lnParseBooks(m.pendingResolveData)
        m.pendingResolveData = invalid
        finishBookResolve(parsedBooks)
    end if
end sub

' ------------------------------------------------------------ ytchannel: state

sub onChannelResult(outcome as string, data as dynamic)
    ' TvYoutubeChannelDetail: a Success fills channel +
    ' videos; an Error is swallowed (Unit) — the page then
    ' draws with the fallback title and no videos. Either
    ' way loading stops (finishChannelLoad, once the
    ' build lands or, on failure, at once).
    if outcome = "success" and data <> invalid
        ' the parse + seasons derivation runs on the
        ' build task; its completion runs the load tail
        m.pendingPageData = data
        requestDetailBuild("ytchannel", "channel")
        return
    end if
    m.channel = invalid
    m.videos = []
    m.intIdOf = {}
    m.effVideos = []
    m.seasons = []
    m.ytNext = invalid
    m.ytAllW = false
    m.ytDerivedReady = true
    finishChannelLoad()
end sub

function ytTitle() as string
    if m.channel <> invalid then return m.channel.title
    return m.top.channelTitle
end function

' the screen's effective videos: shallow copies carrying
' watchedEff / wantedEff (the parsed originals are never
' mutated — lnYtSeasons reads the Eff fields). The build
' task computes them (its lbEffectiveVideos mirrors this
' code); while its output is current the helpers below
' read the cache, and while a build is outstanding they
' compute fresh through ytEffectiveVideosCalc.
function ytEffectiveVideos() as object
    if m.ytDerivedReady then return m.effVideos
    return ytEffectiveVideosCalc()
end function

function ytEffectiveVideosCalc() as object
    out = []
    for each v in m.videos
        c = {}
        for each k in v
            c[k] = v[k]
        end for
        w = v.watched
        if m.watchedIds.DoesExist(v.id) then w = true
        if m.watchedOverrides.DoesExist(v.id) then w = m.watchedOverrides[v.id]
        c.watchedEff = w
        ' the lambda the page hands ytChannelSeasons for
        ' the progress gate: payload watched or the id in
        ' watchedIds — WITHOUT watchedOverrides, which the
        ' screen's own watched() above does include
        c.watchedLambda = v.watched or m.watchedIds.DoesExist(v.id)
        we = v.wanted
        if m.wantedOverrides.DoesExist(v.id) then we = m.wantedOverrides[v.id]
        c.wantedEff = we
        out.Push(c)
    end for
    return out
end function

' refreshYtSeasons is the request entry: the effective
' videos + seasons derivation runs on the build task
' (see requestDetailBuild). follow names the redraw
' the caller would have done synchronously ("redraw" =
' buildHero + rebuildRows). The derived cache is
' marked stale first, so a draw that lands mid-build
' computes fresh instead of reading it.
sub refreshYtSeasons(follow as string)
    m.ytDerivedReady = false
    requestDetailBuild("ytchannel", follow)
end sub

function ytAllWatched() as boolean
    if m.ytDerivedReady then return m.ytAllW
    if m.videos.Count() = 0 then return false
    for each v in ytEffectiveVideos()
        if not v.watchedEff then return false
    end for
    return true
end function

function ytNextVideo() as object
    if m.ytDerivedReady then return m.ytNext
    return lnNextYtVideo(ytEffectiveVideos())
end function

' the seasons, dual-path like the helpers above:
' the build task's output while it is current, and
' a fresh computation while a build is outstanding
' — otherwise a mid-build draw would mix the
' previous build's seasons with fresh effective
' videos. The fresh path is runYtChannel's
' derivation verbatim over screen-side state: the
' effective videos (ytEffectiveVideosCalc mirrors
' the task's lbEffectiveVideos), the unwatchedOnly
' filter, and lnYtSeasons over m.intIdOf, the map
' for the same m.videos list the task snapshots.
function ytSeasonsNow() as object
    if m.ytDerivedReady then return m.seasons
    eff = ytEffectiveVideos()
    shown = eff
    if m.unwatchedOnly <> invalid
        shown = []
        for each v in eff
            if m.unwatchedOnly.DoesExist(v.id) then shown.Push(v)
        end for
    end if
    return lnYtSeasons(shown, m.intIdOf)
end function

function currentSeason() as object
    if m.seasonTab = invalid then return invalid
    for each s in ytSeasonsNow()
        if s.seasonNumber = m.seasonTab then return s
    end for
    return invalid
end function

function videoByIntId(intId as integer) as object
    if intId < 1 or intId > m.videos.Count() then return invalid
    return m.videos[intId - 1]
end function

function focusedEpisode() as object
    s = currentSeason()
    if s = invalid then return invalid
    for each ep in s.episodes
        if ep.intId = m.focusedIntId then return ep
    end for
    return invalid
end function

' TvYoutubeChannelDetail's focusedEpisodeId initializer:
' focusVideoId's episode when it is in this season, else
' the first owned and unwatched, else the first
' unwatched, else the last episode
sub initFocusedEpisode(s as object)
    m.focusedIntId = 0
    want = 0
    if m.top.focusVideoId <> "" and m.intIdOf.DoesExist(m.top.focusVideoId)
        cand = m.intIdOf[m.top.focusVideoId]
        for each ep in s.episodes
            if ep.intId = cand then want = cand
        end for
    end if
    if want <> 0
        m.focusedIntId = want
        return
    end if
    for each ep in s.episodes
        if ep.owned and not ep.watched
            m.focusedIntId = ep.intId
            return
        end if
    end for
    for each ep in s.episodes
        if not ep.watched
            m.focusedIntId = ep.intId
            return
        end if
    end for
    if s.episodes.Count() > 0 then m.focusedIntId = s.episodes[s.episodes.Count() - 1].intId
end sub

sub openSeason(seasonNumber as integer, stripFocus as boolean)
    m.seasonTab = seasonNumber
    m.ytScrollY = 0
    m.focusStripOnOpen = stripFocus
    s = currentSeason()
    if s <> invalid then initFocusedEpisode(s)
    buildHero()
    rebuildRows()
    if stripFocus
        ' opening from the shelf focuses the strip, on the
        ' focused episode
        m.focusZone = "rows"
        m.rowIdx = 0
        if m.rows.Count() > 0
            row = m.rows[0]
            for i = 0 to row.items.Count() - 1
                if row.items[i].intId = m.focusedIntId then row.focusIdx = i
            end for
        end if
        styleActions()
        styleTabs()
        applyDetailFocus(invalid)
    end if
end sub

sub closeSeason()
    m.seasonTab = invalid
    m.ytScrollY = 0
    buildHero()
    rebuildRows()
end sub

' ------------------------------------------------------------ ytchannel: hero

sub buildYtHero()
    title = ytTitle()
    ' backdrop: the channel banner, else the newest
    ' video's thumbnail (newest by publishedAt string)
    backdrop = ""
    if m.channel <> invalid then backdrop = hmResolveArtwork(m.baseUrl, m.channel.banner)
    if backdrop = ""
        newest = invalid
        for each v in m.videos
            if newest = invalid or vxStrCodePointCompare(v.publishedAt, newest.publishedAt) > 0 then newest = v
        end for
        if newest <> invalid then backdrop = hmResolveArtwork(m.baseUrl, newest.thumbnail)
    end if
    ytBuildBackdrop(backdrop)
    ' the column: tabs at the top pad (28dp), then the
    ' hero, then the rows — one scrolling column, the
    ' sections 22dp apart (Android's LazyColumn)
    y = 56
    if ytSeasonsNow().Count() > 0
        buildYtTabsRow(y)
        y = y + 50 + 44
    end if
    if m.seasonTab = invalid
        m.ytRowsTop = buildYtChannelHero(title, y)
    else
        m.ytRowsTop = buildYtSeasonHero(title, y)
    end if
    ytApplyBackdropFade()
end sub

' the backdrop stack (TvBackdropArt, DetailScreen's
' idiom): the art at the top-right 0.78 x 0.80 of the
' frame, washed to the canvas colour by the baked
' gradient stack; the whole stack fades to 0.22 once
' the page scrolls past 140dp (ytApplyBackdropFade)
sub ytBuildBackdrop(url as string)
    while m.ytBgGroup.getChildCount() > 0
        m.ytBgGroup.removeChildIndex(0)
    end while
    g = uiGroup(0, 0)
    bd = CreateObject("roSGNode", "Poster")
    bd.translation = [422, 0]
    bd.width = 1498
    bd.height = 864
    bd.loadDisplayMode = "scaleToZoom"
    rkArt(bd, url)
    g.appendChild(bd)
    g.appendChild(uiGradient("grad_spot_h", 0, 0, 1920, 1080, m.theme.bg))
    g.appendChild(uiGradient("grad_spot_v_black", 0, 0, 1920, 1080, "0x000000FF"))
    g.appendChild(uiGradient("grad_spot_v_amb", 0, 0, 1920, 1080, m.theme.bg))
    m.ytBgGroup.appendChild(g)
    m.ytBackdropGroup = g
end sub

sub ytApplyBackdropFade()
    if m.ytBackdropGroup = invalid then return
    if m.ytScrollY > 280
        m.ytBackdropGroup.opacity = 0.22
    else
        m.ytBackdropGroup.opacity = 1.0
    end if
    if m.ytClockGroup <> invalid
        if m.ytScrollY > 120
            m.ytClockGroup.opacity = 0.0
        else
            m.ytClockGroup.opacity = 1.0
        end if
    end if
end sub

' the yt tab strip (TvShowTabs): "Show" then one pill
' per season, in a row clipped to 440dp wide at the
' gutter. Resting: transparent, white-66% text;
' selected: white-16% fill + a white-55% ring; focused:
' white fill, ink text (styleYtTabs paints).
sub buildYtTabsRow(y as integer)
    m.tabs = []
    m.tabNodes = []
    seasons = ytSeasonsNow()
    if seasons.Count() = 0 then return
    m.tabs.Push({ label: "Show", season: -9999 })
    for each s in seasons
        m.tabs.Push({ label: s.title, season: s.seasonNumber })
    end for
    m.tabIdx = 0
    for i = 0 to m.tabs.Count() - 1
        if m.tabs[i].season = tabSeasonValue() then m.tabIdx = i
    end for
    clip = uiGroup(156, y)
    clip.clippingRect = [0, 0, 880, 50]
    m.ytHeroGroup.appendChild(clip)
    inner = uiGroup(0, 0)
    clip.appendChild(inner)
    x = 0
    for i = 0 to m.tabs.Count() - 1
        w = uiTextWidth(m.tabs[i].label, 12.5, "semibold") + 48
        pill = uiGroup(x, 0)
        bg = uiRound(0, 0, w, 50, 24, "0x00000000")
        pill.appendChild(bg)
        ring = uiRing(0, 0, w, 50, 24, 2, "0xFFFFFF8C")
        ring.visible = false
        pill.appendChild(ring)
        lab = uiLabel(m.tabs[i].label, 0, 0, w, 50, 12.5, "semibold", "0xFFFFFFA8", "center")
        pill.appendChild(lab)
        inner.appendChild(pill)
        m.tabNodes.Push({ group: pill, bg: bg, ring: ring, label: lab, w: w })
        x = x + w + 8
    end for
end sub

sub styleYtTabs()
    for i = 0 to m.tabNodes.Count() - 1
        node = m.tabNodes[i]
        selected = (m.tabs[i].season = tabSeasonValue())
        if m.focusZone = "tabs" and m.tabIdx = i
            uiTint(node.bg, "0xFFFFFFFF")
            node.ring.visible = false
            node.label.color = m.theme.ink
            node.label.font = uiFont(12.5, "bold")
        else if selected
            uiTint(node.bg, "0xFFFFFF29")
            node.ring.visible = true
            node.label.color = "0xFFFFFFFF"
            node.label.font = uiFont(12.5, "bold")
        else
            uiTint(node.bg, "0x00000000")
            node.ring.visible = false
            node.label.color = "0xFFFFFFA8"
            node.label.font = uiFont(12.5, "semibold")
        end if
    end for
end sub

' ------------------------------------------------------------ yt hero buttons
' TvHeroButton, DetailScreen's dtFillButtonsGroup /
' dtLayoutButtons idiom: 68px icon circles (34px icon)
' that grow a measured label when primary, always-
' labelled, active-labelled or focused; white + ink +
' the AccentLight ring at 1.08 scale when focused. The
' label is MEASURED (uiTextWidth) — the old pill row
' estimated widths from the character count and wrapped
' at a fixed edge, which is what cut the buttons off.
' A def: { icon, label, primary, active, alwaysLabel }.
' Start over is one of these, NOT a special component:
' Android's TvStartOverButton IS a TvHeroButton
' (ResumeControls.kt) — the replay-icon circle, its
' label showing on focus like every other hero button.

function ytFillButtons(g as object, defs as object) as object
    nodes = []
    for each def in defs
        btn = uiGroup(0, 0)
        bg = uiRound(0, 0, 68, 68, 32, "0xFFFFFF1F")
        btn.appendChild(bg)
        ringEdge = uiRing(0, 0, 68, 68, 32, 2, m.theme.accent_light)
        ringEdge.visible = false
        btn.appendChild(ringEdge)
        ring = uiRing(0, 0, 68, 68, 32, 5, m.theme.accent_light)
        ring.visible = false
        btn.appendChild(ring)
        icon = uiIcon(def.icon, 17, 17, 34, "0xFFFFFFFF")
        btn.appendChild(icon)
        lab = uiLabel(def.label, 61, 0, 300, 68, 12, "bold", "0xFFFFFFFF", "left")
        btn.appendChild(lab)
        btn.scaleRotateCenter = [34, 34]
        g.appendChild(btn)
        wLabel = 84 + uiTextWidth(def.label, 12, "bold")
        nodes.Push({ kind: "hbtn", group: btn, bg: bg, ring: ring, ringEdge: ringEdge, icon: icon, label: lab, def: def, x: 0, wRest: 68, wLabel: wLabel })
    end for
    return nodes
end function

' lay a ytFillButtons node list out along its row group
' (local coords, the group sits at the gutter): the
' focused node — and every primary / always-labelled
' one — shows its label; widths and x positions follow
sub ytLayoutButtons(nodes as object, focusIdx as integer, zoneActive as boolean)
    x = 0
    for ni = 0 to nodes.Count() - 1
        nd = nodes[ni]
        def = nd.def
        focused = zoneActive and ni = focusIdx
        labelled = def.alwaysLabel or def.primary or focused
        w = nd.wRest
        if labelled then w = nd.wLabel
        nd.group.translation = [x, 0]
        nd.group.scaleRotateCenter = [w / 2, 34]
        if focused then nd.group.scale = [1.08, 1.08] else nd.group.scale = [1.0, 1.0]
        nd.bg.width = w
        nd.ring.width = w
        nd.ring.visible = focused
        nd.ringEdge.width = w
        uiTint(nd.ringEdge, thAlpha(m.theme.accent_light, "8C"))
        nd.ringEdge.visible = (def.primary and not focused)
        nd.label.visible = labelled
        nd.label.width = w - 70
        if focused
            uiTint(nd.bg, "0xFFFFFFFF")
            uiTint(nd.icon, m.theme.ink)
            nd.label.color = m.theme.ink
        else if def.primary
            uiTint(nd.bg, m.theme.accent)
            uiTint(nd.icon, "0xFFFFFFFF")
            nd.label.color = "0xFFFFFFFF"
        else if def.active
            uiTint(nd.bg, thAlpha(m.theme.accent, "52"))
            uiTint(nd.icon, m.theme.accent_light)
            nd.label.color = m.theme.accent_light
        else
            uiTint(nd.bg, "0xFFFFFF1F")
            uiTint(nd.icon, "0xFFFFFFFF")
            nd.label.color = "0xFFFFFFFF"
        end if
        nd.x = x
        x = x + w + 20
    end for
end sub

' the actions zone's styler on the yt path: the hero
' button row reflows, and the About stop (drawn at its
' own place under the row) just takes its focus fill
sub layoutYtActions()
    btnNodes = []
    for i = 0 to m.actionNodes.Count() - 1
        nd = m.actionNodes[i]
        if nd.kind = "about"
            nd.bg.visible = (m.focusZone = "actions" and m.actionIdx = i)
        else
            btnNodes.Push(nd)
        end if
    end for
    ' the buttons keep their action order at the head of
    ' the list; the focus index maps straight over
    ytLayoutButtons(btnNodes, m.actionIdx, m.focusZone = "actions")
end sub

' the About stop: Android's TvFocusableSynopsis text
' (14sp on a 20sp line height, 3 lines, 0.56 of the
' frame) with the white-12% focus fill
function buildYtAboutNode(text as string) as object
    g = uiGroup(0, 0)
    bg = uiRound(0, 0, 1075, 120, 16, "0xFFFFFF1F")
    bg.visible = false
    g.appendChild(bg)
    lab = uiParagraph(text, 0, 0, 1075, 14, 20, 3, "regular", "0xFFFFFFE0")
    g.appendChild(lab)
    return { kind: "about", group: g, bg: bg, label: lab, w: 1075 }
end function

' the channel hero (TvYoutubeChannelDetail's hero
' column): the circular avatar + TvHeroTitleText, the
' meta row with the green TvWatchedTag, the hero
' buttons, then the focusable synopsis. Returns the y
' the rows start at (the sections stack 22dp apart).
function buildYtChannelHero(title as string, top as integer) as integer
    avatar = ""
    handle = ""
    desc = ""
    if m.channel <> invalid
        avatar = hmResolveArtwork(m.baseUrl, m.channel.avatar)
        handle = m.channel.handle
        ' Android's hero draws channel.description as the
        ' focusable synopsis; lnParseYtChannel carries it
        if m.channel.DoesExist("description") then desc = m.channel.description
    end if
    ' the avatar: a 64dp circle (the 128x128_r64 mask),
    ' or the SmartDisplay fallback tile when the channel
    ' carries none
    if avatar <> ""
        art = uiArt(avatar, 156, top, 128, 128, 64, "")
        m.ytHeroGroup.appendChild(art.group)
    else
        tile = uiGroup(156, top)
        tile.appendChild(uiRound(0, 0, 128, 128, 64, m.theme.panel2))
        tile.appendChild(uiIcon("smart_display", 16, 16, 96, m.theme.text_secondary))
        m.ytHeroGroup.appendChild(tile)
    end if
    ' TvHeroTitleText: 30sp ExtraBold on a 40sp line,
    ' two lines; the row is as tall as the title needs
    ' (the avatar's 128 floor). The line estimate runs
    ' against 1100, not the label's 1250 width: a title
    ' whose words wrap early (a long word crossing the
    ' edge) takes two lines at widths the raw measure
    ' calls one, and the meta row below must still
    ' clear the second line — the headroom costs a
    ' slightly lower meta row on borderline titles,
    ' never an overlap
    titleW = uiTextWidth(title, 30, "black")
    lines = int(titleW / 1100) + 1
    if lines > 2 then lines = 2
    rowH = 128
    if lines * 80 > rowH then rowH = lines * 80
    ttl = uiLabel(title, 312, top, 1250, rowH, 30, "black", "0xFFFFFFFF", "left")
    ttl.wrap = true
    ttl.maxLines = 2
    ttl.vertAlign = "top"
    m.ytHeroGroup.appendChild(ttl)
    parts = []
    if hmTrim(handle) <> "" then parts.Push(handle)
    seasonCount = ytSeasonsNow().Count()
    if seasonCount = 1
        parts.Push("1 Year")
    else
        parts.Push(iplIntStr(seasonCount) + " Years")
    end if
    if m.videos.Count() = 1
        parts.Push("1 video")
    else
        parts.Push(iplIntStr(m.videos.Count()) + " videos")
    end if
    dl = 0
    for each v in m.videos
        if v.downloaded then dl = dl + 1
    end for
    if dl > 0 then parts.Push(iplIntStr(dl) + " downloaded")
    parts.Push("YouTube")
    meta = hmJoinParts(parts, "  ·  ")
    metaY = top + rowH + 20
    m.ytHeroGroup.appendChild(uiLabel(meta, 156, metaY, 1500, 40, 13.5, "semibold", "0xFFFFFFE0", "left"))
    if ytAllWatched()
        ' TvWatchedTag: green wash + ring, a green check,
        ' green "Watched" — never the accent
        tagW = 64 + uiTextWidth("Watched", 10.5, "bold")
        tagX = 156 + uiTextWidth(meta, 13.5, "semibold") + 20
        tag = uiGroup(tagX, metaY + 5)
        tag.appendChild(uiRound(0, 0, tagW, 29, 14, "0x22C55E38"))
        tag.appendChild(uiRing(0, 0, tagW, 29, 14, 2, "0x22C55E8C"))
        tag.appendChild(uiIcon("check", 16, 2, 24, "0x4ADE80FF"))
        tag.appendChild(uiLabel("Watched", 48, 0, tagW - 48, 29, 10.5, "bold", "0x86EFACFF", "left"))
        m.ytHeroGroup.appendChild(tag)
    end if
    m.actions = []
    defs = []
    nextV = ytNextVideo()
    resumeMs = 0&
    if nextV <> invalid
        ensureResume("youtube", nextV.id, 0&)
        resumeMs = resumeFor("youtube", nextV.id)
        short = nextV.title
        if len(short) > 28 then short = left(short, 28) + "…"
        lbl = "Play " + short
        if resumeMs > 0& then lbl = vdResumeLabel(resumeMs) + " · " + short
        m.actions.Push({ id: "playnext", label: lbl, primary: true })
        defs.Push({ icon: "play_arrow", label: lbl, primary: true, active: false, alwaysLabel: true })
        if resumeMs > 0&
            m.actions.Push({ id: "startover", label: "Start over", primary: false })
            defs.Push({ icon: "replay", label: "Start over", primary: false, active: false, alwaysLabel: false })
        end if
    end if
    allW = ytAllWatched()
    m.actions.Push({ id: "markchannel", label: "Mark watched", primary: false, active: allW })
    if allW then m.actions[m.actions.Count() - 1].label = "Watched"
    markIcon = "check"
    if allW then markIcon = "check_circle"
    defs.Push({ icon: markIcon, label: m.actions[m.actions.Count() - 1].label, primary: false, active: allW, alwaysLabel: false })
    m.actions.Push({ id: "unwatched", label: "Unwatched", primary: false, active: m.unwatchedOnly <> invalid })
    defs.Push({ icon: "visibility", label: "Unwatched", primary: false, active: m.unwatchedOnly <> invalid, alwaysLabel: false })
    btnY = metaY + 47
    btnGroup = uiGroup(156, btnY)
    m.ytHeroGroup.appendChild(btnGroup)
    m.actionNodes = ytFillButtons(btnGroup, defs)
    y = btnY + 68
    if hmTrim(desc) <> ""
        m.actions.Push({ id: "about", label: desc, primary: false, isText: true })
        aboutNode = buildYtAboutNode(desc)
        aboutNode.group.translation = [156, y + 20]
        m.ytHeroGroup.appendChild(aboutNode.group)
        m.actionNodes.Push(aboutNode)
        y = y + 20 + 120
    end if
    if m.actionIdx >= m.actions.Count() then m.actionIdx = m.actions.Count() - 1
    if m.actionIdx < 0 then m.actionIdx = 0
    return y + 44
end function

' the season (year) hero (TvSeasonHero's meta-line
' variant + TvYoutubeVideoButtons): text only — show
' title, the focused video's title, its meta line —
' then the episode strip (a row), then the buttons
' UNDER the strip, Android's order. Returns the y the
' strip row starts at; the buttons are drawn below it
' (strip height + the 22dp section gap).
function buildYtSeasonHero(title as string, top as integer) as integer
    s = currentSeason()
    ep = focusedEpisode()
    v = invalid
    if ep <> invalid then v = videoByIntId(ep.intId)
    if v = invalid
        m.ytHeroGroup.appendChild(uiLabel(title, 156, top, 1500, 58, 24, "black", "0xFFFFFFFF", "left"))
        m.actions = []
        m.actionNodes = []
        return top + 58 + 44
    end if
    m.ytHeroGroup.appendChild(uiLabel(title, 156, top, 1500, 58, 24, "black", "0xFFFFFFFF", "left"))
    epTtl = uiLabel(v.title, 156, top + 60, 1190, 46, 19, "bold", "0xFFFFFFFF", "left")
    m.ytHeroGroup.appendChild(epTtl)
    parts = []
    ' prettyEpisodeDay: vdPrettyDay reads the same
    ' "MMM d, yyyy" shape off publishedAt's date
    d = vdPrettyDay(v.publishedAt)
    if d <> "" then parts.Push(d)
    if v.durationSeconds > 0 then parts.Push(lnYtClock(v.durationSeconds))
    if v.views >= 0 then parts.Push(lnYtViews(v.views))
    if v.downloaded then parts.Push("Downloaded")
    meta = hmJoinParts(parts, "   ")
    metaY = top + 118
    m.ytHeroGroup.appendChild(uiLabel(meta, 156, metaY, 1190, 32, 12.5, "semibold", "0xFFFFFFD1", "left"))
    if ep.watched
        ' the season hero's watched mark is plain green
        ' text (the channel hero's pill is TvWatchedTag;
        ' this one is not)
        wX = 156 + uiTextWidth(meta, 12.5, "semibold") + 20
        if meta = "" then wX = 156
        m.ytHeroGroup.appendChild(uiLabel("Watched", wX, metaY, 200, 32, 11.5, "bold", "0x86EFACFF", "left"))
    end if
    ' the buttons sit under the strip: the strip row
    ' starts at the return value (the text block's
    ' bottom + the 22dp section gap) and runs 242,
    ' then another section gap
    btnY = top + 194 + 242 + 44
    m.actions = []
    defs = []
    if v.downloaded
        ' rememberResumePoint(api, "youtube", video.id) —
        ' the focused video's point, downloaded only
        ensureResume("youtube", v.id, 0&)
        resumeMs = resumeFor("youtube", v.id)
        lbl = "Play"
        if resumeMs > 0& then lbl = vdResumeLabel(resumeMs)
        m.actions.Push({ id: "playvideo", label: lbl, primary: true })
        defs.Push({ icon: "play_arrow", label: lbl, primary: true, active: false, alwaysLabel: true })
        if resumeMs > 0&
            m.actions.Push({ id: "startovervideo", label: "Start over", primary: false })
            defs.Push({ icon: "replay", label: "Start over", primary: false, active: false, alwaysLabel: false })
        end if
    else
        res = ytReqResultFor(v, ep)
        busy = m.reqBusy.DoesExist(v.id)
        lbl = lnYtRequestLabel(res, busy, m.requestMode)
        canReq = (m.requestMode = "download" or m.requestMode = "ask") and not lnYtRequestDone(res)
        done = lnYtRequestDone(res)
        m.actions.Push({ id: "request", label: lbl, primary: canReq and not busy, active: done })
        reqIcon = "download"
        if m.requestMode = "ask" then reqIcon = "bookmark_add"
        if done then reqIcon = "check"
        defs.Push({ icon: reqIcon, label: lbl, primary: canReq and not busy, active: done, alwaysLabel: true })
    end if
    if not m.top.guestFlag
        ' TvYoutubeVideoButtons gates its mark buttons
        ' with !LocalIsGuest (the channel hero's mark
        ' button above is NOT gated there — code as
        ' written, site by site)
        w = false
        eff = ytEffectiveVideos()
        for each ev in eff
            if ev.id = v.id then w = ev.watchedEff
        end for
        m.actions.Push({ id: "markvideo", label: "Mark watched", primary: false, active: w })
        if w then m.actions[m.actions.Count() - 1].label = "Watched"
        markIcon = "check"
        if w then markIcon = "check_circle"
        defs.Push({ icon: markIcon, label: m.actions[m.actions.Count() - 1].label, primary: false, active: w, alwaysLabel: false })
        yearW = true
        if s <> invalid
            if s.episodes.Count() = 0 then yearW = false
            for each e2 in s.episodes
                if not e2.watched then yearW = false
            end for
        end if
        m.actions.Push({ id: "markyear", label: "Mark year watched", primary: false, active: false })
        if yearW then m.actions[m.actions.Count() - 1].label = "Mark year unwatched"
        defs.Push({ icon: "visibility", label: m.actions[m.actions.Count() - 1].label, primary: false, active: false, alwaysLabel: false })
    end if
    btnGroup = uiGroup(156, btnY)
    m.ytHeroGroup.appendChild(btnGroup)
    m.actionNodes = ytFillButtons(btnGroup, defs)
    if m.actionIdx >= m.actions.Count() then m.actionIdx = m.actions.Count() - 1
    if m.actionIdx < 0 then m.actionIdx = 0
    return top + 194
end function

' TvYoutubeRequestButton's result state: seeded by
' ytInitialResult(ep.wanted) until a request lands
function ytReqResultFor(v as object, ep as object) as object
    if m.reqResult.DoesExist(v.id) then return m.reqResult[v.id]
    wanted = ""
    if ep <> invalid then wanted = ep.wanted
    return lnYtInitialResult(wanted)
end function

' ------------------------------------------------------------ ytchannel: rows

' the yt rows, in the one scrolling column: the
' channel view is the years shelf (a heading row, then
' the card rail); the season view is the episode
' strip. Rows stack from m.ytRowsTop (set by the hero
' build) with the sections 22dp apart, and the column
' gets Android's 300dp bottom pad.
sub rebuildYtRows()
    while m.ytRowsGroup.getChildCount() > 0
        m.ytRowsGroup.removeChildIndex(0)
    end while
    m.rows = []
    if not m.loaded then return
    buildYtRows()
    ' rows stack back to back: each row's height
    ' already carries the gap under it (the heading
    ' row's 54 = its 34 of text + the 20 above the
    ' cards), the sections' 22dp spacing lives in the
    ' hero's return value
    y = m.ytRowsTop
    for each row in m.rows
        row.top = y
        row.group.translation = [0, y]
        m.ytRowsGroup.appendChild(row.group)
        y = y + row.height
    end for
    m.ytContentH = y + 600
    if m.rowIdx >= m.rows.Count() then m.rowIdx = m.rows.Count() - 1
    if m.rowIdx < 0 then m.rowIdx = 0
    if m.rows.Count() > 0 and not m.rows[m.rowIdx].focusable
        for i = 0 to m.rows.Count() - 1
            if m.rows[i].focusable
                m.rowIdx = i
                exit for
            end if
        end for
    end if
    applyDetailFocus(invalid)
end sub

sub buildYtRows()
    if m.seasonTab = invalid
        seasons = ytSeasonsNow()
        if seasons.Count() > 0
            heading = "1 Year"
            if seasons.Count() <> 1 then heading = iplIntStr(seasons.Count()) + " Years"
            ' the heading row (TvSectionTitle)
            hg = uiGroup(0, 0)
            hg.appendChild(uiLabel(heading, 156, 0, 1000, 40, 17, "bold", "0xFFFFFFFF", "left"))
            m.rows.Push({
                kind: "label", height: 54, group: hg, inner: invalid,
                nodes: [], items: [], focusIdx: 0, top: 0, focusable: false
            })
            ' the shelf rail
            g = uiGroup(0, 0)
            inner = uiGroup(156, 0)
            g.appendChild(inner)
            nodes = []
            x = 0
            for each s in seasons
                node = buildSeasonCard(s)
                node.group.translation = [x, 0]
                inner.appendChild(node.group)
                nodes.Push(node)
                x = x + node.w + 28
            end for
            m.rows.Push({
                kind: "rail", height: 417, group: g, inner: inner, innerY: 0,
                nodes: nodes, items: seasons, focusIdx: 0, top: 0, focusable: true
            })
        end if
    else
        s = currentSeason()
        if s <> invalid
            ' the strip row carries no heading of its own
            g = uiGroup(0, 0)
            inner = uiGroup(156, 0)
            g.appendChild(inner)
            nodes = []
            x = 0
            for each ep in s.episodes
                node = buildStripCard(ep)
                node.group.translation = [x, 0]
                inner.appendChild(node.group)
                nodes.Push(node)
                x = x + node.w + 24
            end for
            m.rows.Push({
                kind: "strip", height: 242, group: g, inner: inner, innerY: 0,
                nodes: nodes, items: s.episodes, focusIdx: 0, top: 0, focusable: true
            })
            ' land the strip on the focused episode
            row = m.rows[m.rows.Count() - 1]
            for i = 0 to row.items.Count() - 1
                if row.items[i].intId = m.focusedIntId then row.focusIdx = i
            end for
        end if
    end if
end sub

' the yt focus + scroll model: the whole column
' (hero + rows) scrolls under the frame; the focused
' row is kept in view, the backdrop fades past 140dp
' of scroll, and the focused card takes its ring +
' scale + full art alpha (styleYtRow)
sub applyYtFocus(prevRow as dynamic)
    if prevRow <> invalid and rkType(prevRow) = "roAssociativeArray"
        styleYtRow(prevRow, false)
    end if
    if m.rows.Count() = 0
        m.ytContent.translation = [0, -m.ytScrollY]
        return
    end if
    if m.rowIdx < 0 then m.rowIdx = 0
    if m.rowIdx >= m.rows.Count() then m.rowIdx = m.rows.Count() - 1
    row = m.rows[m.rowIdx]
    if m.focusZone = "rows" then styleYtRow(row, true)
    top = row.top
    bottom = top + row.height
    if top - m.ytScrollY < 0
        m.ytScrollY = top
    else if bottom - m.ytScrollY > 1080
        m.ytScrollY = bottom - 1080
    end if
    maxScroll = m.ytContentH - 1080
    if maxScroll < 0 then maxScroll = 0
    if m.ytScrollY > maxScroll then m.ytScrollY = maxScroll
    if m.ytScrollY < 0 then m.ytScrollY = 0
    m.ytContent.translation = [0, -m.ytScrollY]
    ytApplyBackdropFade()
    if row.inner <> invalid and row.focusIdx < row.nodes.Count()
        node = row.nodes[row.focusIdx]
        x = node.group.translation[0]
        w = node.w
        shift = 0
        if row.inner.translation <> invalid then shift = 156 - row.inner.translation[0]
        if x - shift < 0
            shift = x
        else if x + w - shift > 1764
            shift = x + w - 1764
        end if
        row.inner.translation = [156 - shift, row.innerY]
    end if
end sub

sub styleYtRow(row as object, focused as boolean)
    for i = 0 to row.nodes.Count() - 1
        node = row.nodes[i]
        on = focused and row.focusIdx = i
        if node.border <> invalid then node.border.visible = on
        if on
            if row.kind = "strip" then node.group.scale = [1.04, 1.04] else node.group.scale = [1.05, 1.05]
            if node.DoesExist("artGroup") and node.artGroup <> invalid then node.artGroup.opacity = 1.0
        else
            node.group.scale = [1.0, 1.0]
            if node.DoesExist("artGroup") and node.artGroup <> invalid then node.artGroup.opacity = node.alphaRest
        end if
    end for
end sub

function ytTodayKey() as integer
    dt = CreateObject("roDateTime")
    dt.ToLocalTime()
    return dt.GetYear() * 10000 + dt.GetMonth() * 100 + dt.GetDayOfMonth()
end function

' the strip card's TvEpisodeState for one episode: the
' vd state machine over a mapped record (airDate from
' the video's publishedAt), through vdYtEpisodeState —
' an undated, unowned video reads MISSING, Android's
' undatedIsMissing (never "Not aired yet")
function ytEpisodeState(ep as object) as string
    airDate = ""
    v = videoByIntId(ep.intId)
    if v <> invalid then airDate = v.publishedAt
    mapped = { owned: ep.owned, wanted: ep.wanted, airDate: airDate }
    return vdYtEpisodeState(mapped, ytTodayKey())
end function

' one years-shelf card (TvSeasonsShelf's season card):
' a 118x177dp poster (r20) on Panel2, the white focus
' ring + 1.05 scale (styleYtRow), the TvTinyCheck when
' the year is fully watched, then the year and its
' video count centered under it
function buildSeasonCard(s as object) as object
    g = uiGroup(0, 0)
    ' the focus scale rides the whole column (poster +
    ' the two labels under it, 417 tall), so the pivot
    ' is the column's centre, not the poster's
    g.scaleRotateCenter = [118, 208.5]
    g.appendChild(uiRound(0, 0, 236, 354, 20, m.theme.panel2))
    uri = ytSeasonPoster(s)
    if uri <> ""
        art = uiArt(uri, 0, 0, 236, 354, 20, "")
        g.appendChild(art.group)
    end if
    allW = s.episodes.Count() > 0
    for each ep in s.episodes
        if not ep.watched then allW = false
    end for
    if allW
        chk = uiGroup(194, 12)
        chk.appendChild(uiRound(0, 0, 30, 30, 15, "0x00000099"))
        chk.appendChild(uiIcon("check", 4, 4, 22, "0xFFFFFFFF"))
        g.appendChild(chk)
    end if
    ring = uiRing(0, 0, 236, 354, 20, 5, "0xFFFFFFFF")
    ring.visible = false
    g.appendChild(ring)
    g.appendChild(uiLabel(s.title, -14, 362, 264, 30, 12.5, "semibold", "0xFFFFFFFF", "center"))
    ' the count line: the episode count (falling back
    ' to episodeTotal), "{n} Video(s)" — the shelf's
    ' countWord is "Video"
    cnt = s.episodes.Count()
    if cnt = 0 then cnt = s.episodeTotal
    cntText = ""
    if cnt > 0
        cw = "Videos"
        if cnt = 1 then cw = "Video"
        cntText = iplIntStr(cnt) + " " + cw
    end if
    g.appendChild(uiLabel(cntText, -14, 398, 264, 26, 11, "regular", "0xFFFFFF8C", "center"))
    return { group: g, border: ring, w: 236, h: 417 }
end function

function ytSeasonPoster(s as object) as string
    ' a year's poster: the server-composed poster of its
    ' newest DOWNLOADED video, else the channel avatar
    best = invalid
    for each ep in s.episodes
        v = videoByIntId(ep.intId)
        if v <> invalid and v.downloaded
            if best = invalid or vxStrCodePointCompare(v.publishedAt, best.publishedAt) > 0 then best = v
        end if
    end for
    if best <> invalid then return hmResolveArtwork(m.baseUrl, "/api/player/youtube-poster/" + best.id)
    if m.channel <> invalid then return hmResolveArtwork(m.baseUrl, m.channel.avatar)
    return ""
end function

' one episode strip card (TvSeasonStrip's item): a
' 208x117dp still (r20, cropped), its alpha by state
' (focused 1.0, missing 0.45, upcoming 0.30, else
' 0.62 — the ART only, the tags stay full strength),
' the duration tag top-right, the TvTinyCheck top-left
' when watched, the state word bottom-left, and the
' progress bar riding the bottom edge. No text under
' the card: the hero carries the focused video.
function buildStripCard(ep as object) as object
    v = videoByIntId(ep.intId)
    g = uiGroup(0, 0)
    g.scaleRotateCenter = [208, 117]
    state = ytEpisodeState(ep)
    alphaRest = 0.62
    if state = "MISSING" then alphaRest = 0.45
    if state = "UPCOMING" then alphaRest = 0.3
    artGroup = uiGroup(0, 0)
    artGroup.appendChild(uiRound(0, 0, 416, 234, 20, m.theme.panel2))
    if v <> invalid
        uri = hmResolveArtwork(m.baseUrl, v.thumbnail)
        if uri <> ""
            art = uiArt(uri, 0, 0, 416, 234, 20, "")
            artGroup.appendChild(art.group)
        end if
    end if
    artGroup.opacity = alphaRest
    g.appendChild(artGroup)
    if ep.watched
        chk = uiGroup(10, 10)
        chk.appendChild(uiRound(0, 0, 30, 30, 15, "0x00000099"))
        chk.appendChild(uiIcon("check", 4, 4, 22, "0xFFFFFFFF"))
        g.appendChild(chk)
    end if
    if v <> invalid and v.durationSeconds > 0
        ' TvTinyTag: black-60% r8, 9.5sp Bold, top-right
        tag = lnYtClock(v.durationSeconds)
        tagW = uiTextWidth(tag, 9.5, "bold") + 16
        tagG = uiGroup(416 - 10 - tagW, 10)
        tagG.appendChild(uiRound(0, 0, tagW, 23, 8, "0x00000099"))
        tagG.appendChild(uiLabel(tag, 0, 0, tagW, 23, 9.5, "bold", "0xFFFFFFFF", "center"))
        g.appendChild(tagG)
    end if
    if state = "MISSING"
        word = vdWantedWord(ep)
        if word = "" then word = "Missing"
        g.appendChild(uiLabel(word, 10, 201, uiTextWidth(word, 9.5, "bold") + 8, 23, 9.5, "bold", "0xFCD34DFF", "left"))
    else if state = "UPCOMING"
        airDate = ""
        if v <> invalid then airDate = v.publishedAt
        mapped = { owned: ep.owned, wanted: ep.wanted, airDate: airDate }
        word = vdEpisodeStateTag(mapped, ytTodayKey())
        if word <> "" then g.appendChild(uiLabel(word, 10, 201, uiTextWidth(word, 9.5, "bold") + 8, 23, 9.5, "bold", "0x93C5FDFF", "left"))
    end if
    if ep.progress >= 0 and not ep.watched
        ' CardProgressBar: full width, ~3dp, riding the
        ' still's bottom edge. The bar rides INSIDE the
        ' card's r20 mask (hand-built MaskGroup, the
        ' uiArt idiom: uiMaskDim, 0.99 opacity)
        ' — as bare rects its square ends poked past the
        ' still's rounded bottom corners
        fillW = int(416 * ep.progress)
        if uiHasMask(416, 234, 20)
            barG = CreateObject("roSGNode", "MaskGroup")
            barG.maskUri = "pkg:/images/ui/mask_416x234_r20.png"
            barG.maskSize = [uiMaskDim(416), uiMaskDim(234)]
            barG.opacity = 0.99
            barG.appendChild(uiRect(0, 228, 416, 6, "0xFFFFFF2E"))
            if fillW > 0 then barG.appendChild(uiRect(0, 228, fillW, 6, m.theme.accent))
            g.appendChild(barG)
        else
            g.appendChild(uiRect(0, 228, 416, 6, "0xFFFFFF2E"))
            if fillW > 0 then g.appendChild(uiRect(0, 228, fillW, 6, m.theme.accent))
        end if
    end if
    ring = uiRing(0, 0, 416, 234, 20, 5, "0xFFFFFFFF")
    ring.visible = false
    g.appendChild(ring)
    return { group: g, border: ring, w: 416, h: 234, artGroup: artGroup, alphaRest: alphaRest }
end function

' ------------------------------------------------------------ ytchannel: actions

sub ytPlayVideo(v as object, resumeMs as longinteger, intent as string)
    ' TvYoutubeChannelDetail.playAt's ActivePlayable, built
    ' here rather than through the hub's lnYtPlayable:
    ' the subtitle is the channel PAGE's title, parentId
    ' is the page's channel id unconditionally, the
    ' artwork is resolve(v.thumbnail) with NO forItem
    ' fallback behind it, and durationMs is set from the
    ' video (the hub's playable leaves it 0)
    durMs = 0&
    if v.durationSeconds > 0 then durMs = v.durationSeconds * 1000&
    p = vdPlayPayload("youtube", v.id, v.title, ytTitle(), hmResolveArtwork(m.baseUrl, v.thumbnail), hmStreamUrl(m.baseUrl, "youtube", v.id), lnResumeMsOrZero(resumeMs), durMs, m.top.channelId, lnResumeIntent(resumeMs))
    if intent = "START_OVER"
        p = lnStartOver(p, resumeMs)
    else if intent <> ""
        p.startIntent = intent
    end if
    m.top.playRequest = p
end sub

sub onYtAction(id as string)
    if m.seasonTab = invalid
        if id = "playnext"
            nextV = ytNextVideo()
            if nextV <> invalid
                resumeMs = resumeFor("youtube", nextV.id)
                if resumeMs > 0&
                    ytPlayVideo(nextV, resumeMs, "RESUME")
                else
                    ytPlayVideo(nextV, 0&, "")
                end if
            end if
        else if id = "startover"
            nextV = ytNextVideo()
            if nextV <> invalid
                resumeMs = resumeFor("youtube", nextV.id)
                ytPlayVideo(nextV, resumeMs, "START_OVER")
            end if
        else if id = "markchannel"
            eff = ytEffectiveVideos()
            unw = 0
            for each v in eff
                if not v.watchedEff then unw = unw + 1
            end for
            words = lnYtMarkWords("channel", unw, m.videos.Count())
            name = ytTitle()
            m.ask = { words: words, name: name, context: "channel", season: invalid }
            openAskOverlay()
        else if id = "unwatched"
            if m.unwatchedOnly = invalid
                m.unwatchedOnly = lnYtUnwatchedIds(ytEffectiveVideos())
            else
                m.unwatchedOnly = invalid
            end if
            refreshYtSeasons("redraw")
        else if id = "about"
            if m.channel <> invalid and m.channel.DoesExist("description")
                openTextPanel(ytTitle(), m.channel.handle, m.channel.description)
            end if
        end if
        return
    end if
    ' season view
    ep = focusedEpisode()
    v = invalid
    if ep <> invalid then v = videoByIntId(ep.intId)
    if v = invalid then return
    if id = "playvideo"
        resumeMs = resumeFor("youtube", v.id)
        if resumeMs > 0&
            ytPlayVideo(v, resumeMs, "RESUME")
        else
            ytPlayVideo(v, 0&, "")
        end if
    else if id = "startovervideo"
        resumeMs = resumeFor("youtube", v.id)
        ytPlayVideo(v, resumeMs, "START_OVER")
    else if id = "request"
        requestYtVideo(v, ep)
    else if id = "markvideo"
        eff = ytEffectiveVideos()
        w = false
        for each ev in eff
            if ev.id = v.id then w = ev.watchedEff
        end for
        m.watchedOverrides[v.id] = not w
        postWatched("youtube", v.id, not w, invalid)
        ytForgetPlaces([v.id])
        refreshYtSeasons("redraw")
    else if id = "markyear"
        s = currentSeason()
        if s = invalid then return
        if s.episodes.Count() = 0 then return
        unw = 0
        for each e2 in s.episodes
            if not e2.watched then unw = unw + 1
        end for
        what = s.title
        words = lnYtMarkWords(what, unw, s.episodes.Count())
        m.ask = { words: words, name: ytTitle(), context: "year", season: s }
        openAskOverlay()
    end if
end sub

' TvYoutubeRequestButton's click: one video at a time,
' only in download / ask mode, never when done or busy.
' requestYtVideo posts with the video's own channel id
' when it carries one, else the page's (Android's
' video.channelId ?: channelId in requestYtVideo)
sub requestYtVideo(v as object, ep as object)
    if m.requestMode <> "download" and m.requestMode <> "ask" then return
    if m.reqBusy.DoesExist(v.id) then return
    if lnYtRequestDone(ytReqResultFor(v, ep)) then return
    m.reqBusy[v.id] = true
    ' video.channelId ?: channelId reads PRESENCE: a
    ' present-but-empty channel_id stays "" (the request
    ' body then omits the channel block, as
    ' requestYoutubeVideo does); only an absent one
    ' falls back to the page's id
    chId = v.channelId
    if not v.DoesExist("hasChannelId") or not v.hasChannelId then chId = m.top.channelId
    body = lnYtRequestBody(v, chId, ytTitle(), m.requestMode = "download")
    fireApi("request:" + v.id, "post", "/api/video/requests", body)
    buildHero()
end sub

sub onYtRequestResult(tag as string, outcome as string, response as string, httpCode as integer)
    vid = mid(tag, 9)
    m.reqBusy.Delete(vid)
    if outcome = "unauthorized" then return
    ' postVideoRequest parses the body on ANY http code
    ' (only a revocation short-circuits, already handled
    ' as "unauthorized" above); a transport failure is
    ' Android's caught Exception -> Error("Network error")
    ' — the port cannot see the exception's text, so the
    ' fallback words ride here
    result = invalid
    if outcome = "unreachable"
        result = { kind: "error", already: false, message: "Network error" }
    else
        data = ParseJSON(response)
        result = lnParseVideoRequestResult(data, httpCode)
    end if
    m.reqResult[vid] = result
    wa = lnYtWantedAfter(result.kind)
    if wa <> ""
        m.wantedOverrides[vid] = wa
        ' the seasons carry the new wanted state: the
        ' build's follow-up does this handler's redraw
        refreshYtSeasons("redraw")
        return
    end if
    if m.loaded
        buildHero()
        rebuildRows()
    end if
end sub

' ------------------------------------------------------------ podcast

sub onShowResult(outcome as string, data as dynamic)
    ' PodcastDetailScreen: a Success fills the show (and
    ' Android's session cache — Roku has no hub cache to
    ' write back to); an Error with no show is the retry
    ' state, keyed on the show effect's attempt. The
    ' parse + hero aggregates run on the build task;
    ' its "show" follow-up runs the tails below.
    if outcome = "success" and data <> invalid
        m.pendingShowData = data
        refreshPodAgg("show")
        return
    end if
    if m.show = invalid
        m.failed = true
        m.loaded = true
        m.loadingGroup.visible = false
        m.rowsClip.visible = true
        buildPodcastHero()
        rebuildRows()
        return
    end if
    m.failed = false
    m.loaded = true
    m.loadingGroup.visible = false
    m.rowsClip.visible = true
    buildHero()
    rebuildRows()
end sub

function podEpisodes() as object
    if m.show = invalid then return []
    return m.show.episodes
end function

' The hero aggregates (keys / counts / next episode)
' are computed once per input change by the build
' task (its runPodDetail mirrors these walks); while
' its output is cached the helpers read it, and while
' a build is outstanding (m.podAgg = invalid) they
' compute fresh, the pre-task way.
function podKeys() as object
    if m.podAgg <> invalid then return m.podAgg.keys
    out = []
    for each ep in podEpisodes()
        out.Push(lnEpisodeKey(ep))
    end for
    return out
end function

function podAllPlayed() as boolean
    if m.podAgg <> invalid then return m.podAgg.allPlayed
    keys = podKeys()
    if keys.Count() = 0 then return false
    for each k in keys
        if not m.playedSet.DoesExist(k) then return false
    end for
    return true
end function

function podUnplayedCount() as integer
    if m.podAgg <> invalid then return m.podAgg.unplayedCount
    n = 0
    for each k in podKeys()
        if not m.playedSet.DoesExist(k) then n = n + 1
    end for
    return n
end function

' the play episode: the resume episode (first with a
' progress row that is not finished and started), else
' the first unplayed with an enclosure, else the first
' with an enclosure, else invalid
function podNextEp() as object
    if m.podAgg <> invalid then return m.podAgg.nextEp
    eps = podEpisodes()
    for each ep in eps
        row = invalid
        k = lnEpisodeKey(ep)
        if m.progressMap.DoesExist(k) then row = m.progressMap[k]
        if row <> invalid and not row.finished and row.positionSeconds > 0 then return ep
    end for
    for each ep in eps
        if ep.hasEnclosure and not m.playedSet.DoesExist(lnEpisodeKey(ep)) then return ep
    end for
    for each ep in eps
        if ep.hasEnclosure then return ep
    end for
    return invalid
end function

function podNextPos() as object
    if m.podAgg <> invalid then return m.podAgg.nextPos
    eps = podEpisodes()
    for each ep in eps
        k = lnEpisodeKey(ep)
        if m.progressMap.DoesExist(k)
            row = m.progressMap[k]
            if not row.finished and row.positionSeconds > 0 then return row
        end if
    end for
    return invalid
end function

sub buildPodcastHero()
    subAA = m.sub
    if m.failed or m.show = invalid
        ' RetryBox("Couldn't load {sub.title}"): the label
        ' and one Retry pill, which bumps the attempt and
        ' reloads. With no sub at all (the id-only push's
        ' resolve failed) there is no title to name: the
        ' generic label stands in, and Retry refires the
        ' resolve rather than the show fetch
        failTitle = "Podcast"
        failArt = ""
        if subAA <> invalid
            failTitle = subAA.title
            failArt = subAA.artworkUrl
        end if
        addHeroLabel(93, 300, 1300, 40, "font:LargeBoldSystemFont", m.theme.text_primary, "Couldn't load " + failTitle)
        m.actions = [{ id: "retry", label: "Retry", primary: true }]
        m.focusZone = "actions"
        m.actionIdx = 0
        layoutActions(93, 360)
        styleActions()
        rkArt(m.backdropPoster, hmResolveArtwork(m.baseUrl, failArt))
        return
    end if
    if subAA = invalid then return
    show = m.show
    ' the hero's chains are presence chains (?:), not
    ' emptiness fallbacks: a present-but-empty show
    ' artwork wins over the sub's, and likewise below
    art = ""
    if show.hasArtwork
        art = hmResolveArtwork(m.baseUrl, show.artworkUrl)
    else
        art = hmResolveArtwork(m.baseUrl, subAA.artworkUrl)
    end if
    rkArt(m.backdropPoster, art)
    addHeroPoster(93, 40, 220, 220, art)
    addHeroLabel(345, 44, 400, 22, "font:SmallestBoldSystemFont", m.theme.accent_light, "PODCAST")
    addHeroLabel(345, 70, 1150, 44, "font:LargeBoldSystemFont", m.theme.text_primary, subAA.title)
    author = show.author
    if subAA.DoesExist("hasAuthor") and subAA.hasAuthor then author = subAA.author
    if author <> ""
        addHeroLabel(345, 122, 1150, 28, "font:MediumSystemFont", m.theme.text_soft, author)
    end if
    eps = podEpisodes()
    parts = []
    if eps.Count() = 1
        parts.Push("1 episode")
    else
        parts.Push(iplIntStr(eps.Count()) + " episodes")
    end if
    unplayed = podUnplayedCount()
    if unplayed > 0 and unplayed < eps.Count() then parts.Push(iplIntStr(unplayed) + " unplayed")
    if eps.Count() > 0
        pub = lnPubEpoch(eps[0].pubDate)
        if pub.has
            age = lnAge(pub.sec, m.nowSec, m.tzOffsetSec)
            if age <> "" then parts.Push("newest " + age)
        end if
    end if
    addHeroLabel(345, 156, 1150, 26, "font:SmallSystemFont", m.theme.text_secondary, hmJoinParts(parts, "  ·  "))
    m.actions = []
    nextEp = podNextEp()
    nextPos = podNextPos()
    if nextEp <> invalid
        lbl = "Play"
        if nextPos <> invalid then lbl = "Resume"
        m.actions.Push({ id: "playnext", label: lbl, primary: true })
    end if
    if podKeys().Count() > 0
        allP = podAllPlayed()
        m.actions.Push({ id: "markall", label: "Mark all played", primary: false, active: allP })
        if allP then m.actions[m.actions.Count() - 1].label = "All played"
    end if
    ' DIVERGENCE: Android's "More" hero button opens the
    ' show's context menu; the context-menu subsystem is
    ' not in this milestone, so the button is not drawn
    ' (no dead buttons)
    descRaw = subAA.description
    if show.hasDescription then descRaw = show.description
    desc = lnPodcastTextPlain(descRaw)
    if hmTrim(desc) <> ""
        m.actions.Push({ id: "about", label: desc, primary: false, isText: true })
    end if
    if m.actionIdx >= m.actions.Count() then m.actionIdx = m.actions.Count() - 1
    if m.actionIdx < 0 then m.actionIdx = 0
    layoutActions(345, 200)
    if nextEp <> invalid
        line = "Up next: " + nextEp.title
        if nextPos <> invalid then line = "Resume: " + nextEp.title
        addHeroLabel(345, 330, 1150, 24, "font:SmallSystemFont", m.theme.text_secondary, line)
    end if
end sub

sub buildPodcastRows()
    if m.failed or m.show = invalid then return
    eps = podEpisodes()
    unplayed = podUnplayedCount()
    ' the filter row: "Episodes" + the SortPill chips
    g = newRowGroup()
    lab = CreateObject("roSGNode", "Label")
    lab.width = 200
    lab.height = 36
    lab.font = "font:MediumBoldSystemFont"
    lab.color = m.theme.text_primary
    lab.text = "Episodes"
    g.appendChild(lab)
    chips = [{ id: "all", label: "All " + iplIntStr(eps.Count()) }]
    if unplayed > 0 and unplayed < eps.Count()
        chips.Push({ id: "unplayed", label: "Unplayed " + iplIntStr(unplayed) })
    end if
    nodes = []
    x = 220
    for each chip in chips
        node = buildDetailPill(chip.label, false)
        node.group.translation = [x, 0]
        g.appendChild(node.group)
        nodes.Push(node)
        x = x + node.w + 12
    end for
    m.rows.Push({
        kind: "chips", height: 52, group: g, inner: invalid,
        nodes: nodes, items: chips, focusIdx: 0, top: 0, focusable: true
    })
    shown = []
    for each ep in eps
        if m.filter = "unplayed"
            if not m.playedSet.DoesExist(lnEpisodeKey(ep)) then shown.Push(ep)
        else
            shown.Push(ep)
        end if
    end for
    if shown.Count() = 0
        addLabelRow("You've heard them all.", false)
        return
    end if
    inProg = lnInProgressKeys(m.progressRows)
    for each ep in shown
        item = { kind: "episode", data: ep }
        g2 = newRowGroup()
        node = buildEpisodeRowNode(ep, inProg)
        g2.appendChild(node.group)
        m.rows.Push({
            kind: "episode", height: 96, group: g2, inner: invalid,
            nodes: [node], items: [item], focusIdx: 0, top: 0, focusable: true
        })
    end for
end sub

function buildEpisodeRowNode(ep as object, inProg as object) as object
    subAA = m.sub
    w = 1428
    h = 96
    g = CreateObject("roSGNode", "Group")
    bgRect = CreateObject("roSGNode", "Rectangle")
    bgRect.width = w
    bgRect.height = h
    bgRect.color = "0x00000000"
    g.appendChild(bgRect)
    state = lnEpisodeState(ep, m.playedSet, inProg, m.nowSec)
    playedNow = (state = "PLAYED")
    ' episode art else the SUBSCRIPTION's art (never the
    ' fetched show's — EpisodeRow's art read)
    art = hmResolveArtwork(m.baseUrl, ep.artworkUrl)
    if not ep.hasArtwork then art = hmResolveArtwork(m.baseUrl, subAA.artworkUrl)
    bgArt = CreateObject("roSGNode", "Rectangle")
    bgArt.width = 76
    bgArt.height = 76
    bgArt.translation = [10, 10]
    bgArt.color = m.theme.panel_solid
    g.appendChild(bgArt)
    if art <> ""
        poster = CreateObject("roSGNode", "Poster")
        poster.width = 76
        poster.height = 76
        poster.translation = [10, 10]
        poster.loadDisplayMode = "scaleToFit"
        rkArt(poster, art)
        g.appendChild(poster)
    end if
    if playedNow
        ' played art is dimmed (Android: alpha 0.55)
        dimRect = CreateObject("roSGNode", "Rectangle")
        dimRect.translation = [10, 10]
        dimRect.width = 76
        dimRect.height = 76
        dimRect.color = "0x00000073"
        g.appendChild(dimRect)
    end if
    ' the meta line: NEW draws its 8dp dot before the text
    metaX = 106
    if state = "NEW"
        dot = CreateObject("roSGNode", "Rectangle")
        dot.translation = [106, 16]
        dot.width = 8
        dot.height = 8
        dot.color = m.theme.accent_light
        g.appendChild(dot)
        metaX = 122
    end if
    parts = []
    pub = lnPubEpoch(ep.pubDate)
    age = ""
    if pub.has then age = lnAge(pub.sec, m.nowSec, m.tzOffsetSec)
    if age <> "" then parts.Push(age)
    row = invalid
    k = lnEpisodeKey(ep)
    if m.progressMap.DoesExist(k) then row = m.progressMap[k]
    if state = "IN_PROGRESS" and row <> invalid
        dur = row.durationSeconds
        if dur < 0 then dur = ep.durationSeconds
        left = lnTimeLeft(row.positionSeconds, dur)
        if left <> "" then parts.Push(left)
    else
        length = lnPodcastLength(ep.durationSeconds)
        if length <> "" then parts.Push(length)
    end if
    if playedNow then parts.Push("Played")
    meta = CreateObject("roSGNode", "Label")
    meta.translation = [metaX, 8]
    meta.width = 1080
    meta.height = 22
    meta.font = "font:SmallestBoldSystemFont"
    if state = "NEW"
        meta.color = m.theme.accent_light
    else
        meta.color = m.theme.text_secondary
    end if
    meta.text = hmJoinParts(parts, "  ·  ")
    g.appendChild(meta)
    title = CreateObject("roSGNode", "Label")
    title.translation = [106, 32]
    title.width = 1080
    title.height = 26
    title.font = "font:MediumSystemFont"
    if playedNow
        title.color = "0xFFFFFF99"
    else
        title.color = m.theme.text_primary
    end if
    title.text = ep.title
    g.appendChild(title)
    desc = lnPodcastTextPlain(ep.description)
    if hmTrim(desc) <> ""
        dLab = CreateObject("roSGNode", "Label")
        dLab.translation = [106, 60]
        dLab.width = 1080
        dLab.height = 20
        dLab.font = "font:SmallSystemFont"
        dLab.color = "0xFFFFFF80"
        dLab.text = desc
        g.appendChild(dLab)
    end if
    if state = "IN_PROGRESS" and row <> invalid
        frac = hmProgressFraction(row.positionSeconds, row.durationSeconds)
        track = CreateObject("roSGNode", "Rectangle")
        track.translation = [106, 86]
        track.width = 160
        track.height = 3
        track.color = "0xFFFFFF2E"
        g.appendChild(track)
        fill = CreateObject("roSGNode", "Rectangle")
        fill.translation = [106, 86]
        fill.width = int(160 * frac)
        fill.height = 3
        fill.color = m.theme.accent
        g.appendChild(fill)
    end if
    ' the played toggle: Android's RoundIcon (40dp round
    ' button) — a 40px rect stand-in with the check glyph
    tBg = CreateObject("roSGNode", "Rectangle")
    tBg.translation = [1360, 28]
    tBg.width = 40
    tBg.height = 40
    tBg.color = "0xFFFFFF14"
    g.appendChild(tBg)
    tLab = CreateObject("roSGNode", "Label")
    tLab.translation = [1360, 28]
    tLab.width = 40
    tLab.height = 40
    tLab.horizAlign = "center"
    tLab.vertAlign = "center"
    tLab.font = "font:MediumSystemFont"
    tLab.text = "✓"
    if playedNow
        tLab.color = m.theme.accent_light
    else
        tLab.color = "0xFFFFFFBF"
    end if
    g.appendChild(tLab)
    toggleBorder = buildDetailBorder(40, 40, "0xFFFFFFEB", 3)
    toggleBorder.translation = [1360, 28]
    g.appendChild(toggleBorder)
    ' DIVERGENCE: the row's trailing "More" round button
    ' opens the episode's context menu (and is the only
    ' route to its report dialog); the context-menu and
    ' report subsystems are not in this milestone, so the
    ' button is not drawn — the played toggle is
    border = buildDetailBorder(w, h, "0xFFFFFFEB", 3)
    g.appendChild(border)
    return { group: g, border: border, toggleBorder: toggleBorder, bgRect: bgRect, w: w, h: h, stops: 2 }
end function

sub onPodcastAction(id as string)
    if id = "retry"
        m.showAttempt = m.showAttempt + 1
        m.failed = false
        m.loadingGroup.visible = true
        if m.sub = invalid
            ' the id-only push never resolved its sub:
            ' refire the resolve; the "subs" result runs
            ' the show fetch once a real sub exists
            fireApi("subs", "get", "/api/podcasts/watchlist", "")
        else
            fireApi("show", "get", "/api/podcasts/show?url=" + hmUrlEncode(m.sub.feedUrl), "")
        end if
        return
    end if
    if id = "playnext"
        nextEp = podNextEp()
        if nextEp <> invalid
            nextPos = podNextPos()
            resumeMs = 0&
            if nextPos <> invalid then resumeMs = int(nextPos.positionSeconds * 1000.0) * 1&
            m.top.playRequest = lnEpisodePlayable(m.baseUrl, m.sub, nextEp, resumeMs)
        end if
        return
    end if
    if id = "markall"
        keys = podKeys()
        if keys.Count() = 0 then return
        nxt = not podAllPlayed()
        ' the local set flips wholesale first, then the
        ' one write (Android's toggleAll)
        if nxt
            for each k in keys
                m.playedSet[k] = true
            end for
        else
            for each k in keys
                m.playedSet.Delete(k)
            end for
        end if
        postWatched("podcast_episode", m.sub.idStr, nxt, keys)
        podForgetPlaces(keys)
        refreshPodAgg("herorows")
        return
    end if
    if id = "about"
        ' the same presence chain as the hero's
        descRaw = m.sub.description
        if m.show.hasDescription then descRaw = m.show.description
        openTextPanel(m.sub.title, m.sub.author, lnPodcastTextPlain(descRaw))
        return
    end if
end sub

sub onEpisodeRowOK(row as object)
    ep = row.items[0].data
    k = lnEpisodeKey(ep)
    if row.focusIdx = 1
        ' the played toggle: local flip first, then the
        ' single-episode write
        nxt = not m.playedSet.DoesExist(k)
        if nxt
            m.playedSet[k] = true
        else
            m.playedSet.Delete(k)
        end if
        postWatched("podcast_episode", k, nxt, invalid)
        podForgetPlaces([k])
        refreshPodAgg("herorows")
        return
    end if
    ' the row body plays only with an enclosure
    ' (EpisodeRow's onPlay checks enclosureUrl != null;
    ' without one the tap is a no-op)
    if not ep.hasEnclosure then return
    inProg = lnInProgressKeys(m.progressRows)
    state = lnEpisodeState(ep, m.playedSet, inProg, m.nowSec)
    resumeMs = 0&
    if state = "IN_PROGRESS" and m.progressMap.DoesExist(k)
        resumeMs = int(m.progressMap[k].positionSeconds * 1000.0) * 1&
    end if
    m.top.playRequest = lnEpisodePlayable(m.baseUrl, m.sub, ep, resumeMs)
end sub

' ------------------------------------------------------------ audiobook

sub buildBookHero()
    book = m.book
    if book = invalid then return
    cover = hmResolveArtwork(m.baseUrl, book.coverUrl)
    rkArt(m.backdropPoster, cover)
    addHeroPoster(93, 40, 236, 236, cover)
    eyebrow = lnSeriesLine(book)
    tx = 361
    y = 44
    if eyebrow <> ""
        addHeroLabel(tx, y, 1150, 22, "font:SmallestBoldSystemFont", m.theme.accent_light, ucase(eyebrow))
        y = y + 28
    end if
    addHeroLabel(tx, y, 1150, 44, "font:LargeBoldSystemFont", m.theme.text_primary, book.title)
    y = y + 52
    line1Parts = []
    if book.author <> "" then line1Parts.Push("By " + book.author)
    if book.narrator <> "" then line1Parts.Push("Narrated by " + book.narrator)
    line1 = hmJoinParts(line1Parts, "  ·  ")
    if line1 <> ""
        addHeroLabel(tx, y, 1150, 28, "font:MediumSystemFont", m.theme.text_soft, line1)
        y = y + 34
    end if
    story = invalid
    if m.about <> invalid then story = m.about.about
    metaParts = []
    rt = lnBookRuntime(book.runtimeMinutes)
    if rt <> "" then metaParts.Push(rt)
    if story <> invalid
        if story.releaseDate <> "" then metaParts.Push(left(story.releaseDate, 4))
        if story.genres.Count() > 0 then metaParts.Push(story.genres[0])
    end if
    if m.chapters.Count() > 1 then metaParts.Push(iplIntStr(m.chapters.Count()) + " chapters")
    meta = hmJoinParts(metaParts, "  ·  ")
    rating = ""
    if story <> invalid and story.ratingAvg >= 0
        rating = "★ " + bookOneDecimal(story.ratingAvg)
        if story.ratingCount > 0 then rating = rating + " (" + lnCompactCount(story.ratingCount) + ")"
    end if
    line2Parts = []
    if meta <> "" then line2Parts.Push(meta)
    if rating <> "" then line2Parts.Push(rating)
    line2 = hmJoinParts(line2Parts, "  ·  ")
    if line2 <> ""
        addHeroLabel(tx, y, 1150, 26, "font:SmallSystemFont", m.theme.text_secondary, line2)
        y = y + 32
    end if
    ' progress: no bar at all for a finished book
    resumeMs = m.bookResumeMs
    frac = 0.0
    if resumeMs > 0& and m.durationSec > 0 then frac = (resumeMs / 1000.0) / m.durationSec
    if not m.finished and frac > 0
        track = CreateObject("roSGNode", "Rectangle")
        track.translation = [tx, y + 4]
        track.width = 220
        track.height = 4
        track.color = "0xFFFFFF2E"
        m.heroGroup.appendChild(track)
        fill = CreateObject("roSGNode", "Rectangle")
        fill.translation = [tx, y + 4]
        fill.width = int(220 * frac)
        fill.height = 4
        fill.color = m.theme.accent
        m.heroGroup.appendChild(fill)
        cur = lnCurrentChapter(m.chapters, resumeMs)
        lbl = ""
        if cur >= 0 and m.chapters.Count() > 1
            ' Android concatenates " · " + timeLeft even
            ' when timeLeft reads "" — mirrored as written
            lbl = "Chapter " + iplIntStr(cur + 1) + " of " + iplIntStr(m.chapters.Count()) + " · " + lnTimeLeft(resumeMs / 1000.0, m.durationSec)
        else
            lbl = lnTimeLeft(resumeMs / 1000.0, m.durationSec)
        end if
        if lbl <> "" then addHeroLabel(tx + 232, y, 800, 22, "font:SmallSystemFont", m.theme.text_soft, lbl)
        y = y + 30
    end if
    m.actions = []
    playLbl = "Play"
    if resumeMs > 0& and not m.finished then playLbl = "Resume"
    m.actions.Push({ id: "play", label: playLbl, primary: true })
    if resumeMs > 0& then m.actions.Push({ id: "startover", label: "Start over", primary: false })
    if m.chapters.Count() > 1 then m.actions.Push({ id: "chapters", label: "Chapters", primary: false })
    m.actions.Push({ id: "markfinished", label: "Mark finished", primary: false, active: m.finished })
    if m.finished then m.actions[m.actions.Count() - 1].label = "Finished"
    ' DIVERGENCE: Android's Rate button (TvRateButton) and
    ' "More" button (the book's context menu) belong to
    ' the ratings and context-menu subsystems, neither in
    ' this milestone — neither button is drawn
    if story <> invalid and hmTrim(story.summary) <> ""
        m.actions.Push({ id: "about", label: story.summary, primary: false, isText: true })
    end if
    if m.actionIdx >= m.actions.Count() then m.actionIdx = m.actions.Count() - 1
    if m.actionIdx < 0 then m.actionIdx = 0
    layoutActions(tx, y + 6)
end sub

function bookOneDecimal(x as float) as string
    ' "%.1f" for the rating line (no ".0" strip here —
    ' Android's format keeps it: "★ 4.0")
    scaled = int(x * 10.0 + 0.5)
    return iplIntStr(scaled \ 10) + "." + iplIntStr(scaled mod 10)
end function

sub buildBookRows()
    ' DIVERGENCE: the reviews section (ServerReviewsSection)
    ' belongs to the ratings/reviews subsystem, not in
    ' this milestone — nothing is drawn where it would
    ' render, below the shelves
    if m.about = invalid then return
    series = m.about.series
    if series.Count() > 1
        heading = hmTrim(m.book.seriesTitle)
        if heading = "" then heading = "In this series"
        items = []
        for each b in series
            items.Push({ kind: "seriesbook", data: b })
        end for
        addRailRow(heading, iplIntStr(series.Count()) + " on your shelf", items, 150, "book")
    end if
    if m.about.byAuthor.Count() > 0
        author = m.book.author
        if author = "" then author = "this author"
        items = []
        for each b in m.about.byAuthor
            items.Push({ kind: "authorbook", data: b })
        end for
        addRailRow("More by " + author, "", items, 150, "book")
    end if
end sub

function buildBookCard(item as object, w as integer) as object
    b = item.data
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
    uri = hmResolveArtwork(m.baseUrl, b.coverUrl)
    if uri <> "" then rkArt(poster, uri)
    g.appendChild(poster)
    here = (item.kind = "seriesbook" and b.asin = m.book.asin)
    seq = lnSequenceNumber(b.seriesSequence)
    if seq.has
        cornerBg = CreateObject("roSGNode", "Rectangle")
        cornerBg.translation = [7, 7]
        cornerBg.width = 44
        cornerBg.height = 24
        cornerBg.color = "0x0000009E"
        g.appendChild(cornerBg)
        corner = CreateObject("roSGNode", "Label")
        corner.translation = [7, 7]
        corner.width = 44
        corner.height = 24
        corner.horizAlign = "center"
        corner.vertAlign = "center"
        corner.font = "font:SmallestBoldSystemFont"
        corner.color = "0xFFFFFFFF"
        corner.text = "#" + lnFmtSeqNum(seq.value)
        g.appendChild(corner)
    end if
    border = buildDetailBorder(w, w, "0xFFFFFFEB", 3)
    g.appendChild(border)
    title = CreateObject("roSGNode", "Label")
    title.translation = [0, w + 6]
    title.width = w
    title.height = 24
    title.font = "font:SmallBoldSystemFont"
    title.color = m.theme.text_primary
    title.text = b.title
    g.appendChild(title)
    line = ""
    lineColor = m.theme.text_secondary
    if item.kind = "seriesbook"
        if here
            line = "You're here"
            lineColor = m.theme.accent_light
        else
            line = lnBookLine(b)
        end if
    else
        line = lnSeriesLine(b)
        if line = "" then line = lnBookRuntime(b.runtimeMinutes)
    end if
    subLab = CreateObject("roSGNode", "Label")
    subLab.translation = [0, w + 30]
    subLab.width = w
    subLab.height = 20
    subLab.font = "font:SmallSystemFont"
    subLab.color = lineColor
    subLab.text = line
    g.appendChild(subLab)
    return { group: g, border: border, w: w, h: w + 54 }
end function

sub onBookAction(id as string)
    if id = "play"
        resumeMs = m.bookResumeMs
        if m.finished then resumeMs = 0&
        m.top.playRequest = lnBookPlayable(m.baseUrl, m.book, resumeMs)
    else if id = "startover"
        p = lnBookPlayable(m.baseUrl, m.book, m.bookResumeMs)
        m.top.playRequest = lnStartOver(p, m.bookResumeMs)
    else if id = "chapters"
        openChapterSheet()
    else if id = "markfinished"
        nxt = not m.finished
        m.finished = nxt
        postWatched("audiobook", m.book.asin, nxt, invalid)
        ' either way the book starts over: no Resume, no bar
        lnForgetResume(m.resumeCache, m.progressTagKey, "audiobook", [m.book.asin])
        m.bookResumeMs = 0&
        buildHero()
    else if id = "about"
        if m.about <> invalid
            openTextPanel(m.book.title, m.about.about.subtitle, m.about.about.summary)
        end if
    end if
end sub

' ------------------------------------------------------------ overlays
' One overlay group, three fillings: the text panel
' (Android's TvTextPanel), the mark ask (YtMarkAsk) and
' the chapter sheet (ChapterSheet). While one is open,
' onKeyEvent routes only within it (m.overlay).

sub openTextPanel(title as string, subtitle as string, body as string)
    m.overlay = "text"
    m.textPanel = { title: title, subtitle: subtitle, body: body }
    buildOverlay()
end sub

sub openAskOverlay()
    m.overlay = "ask"
    m.overlayFocus = 0
    buildOverlay()
end sub

sub openChapterSheet()
    m.overlay = "chapters"
    cur = lnCurrentChapter(m.chapters, m.bookResumeMs)
    if cur < 0 then cur = 0
    m.overlayFocus = cur
    buildOverlay()
end sub

sub closeOverlay()
    m.overlay = ""
    m.overlayGroup.visible = false
    while m.overlayInner.getChildCount() > 0
        m.overlayInner.removeChildIndex(0)
    end while
    if m.ytOverlayGroup <> invalid
        m.ytOverlayGroup.visible = false
        while m.ytOverlayInner.getChildCount() > 0
            m.ytOverlayInner.removeChildIndex(0)
        end while
    end if
end sub

sub buildOverlay()
    if m.kind = "ytchannel"
        ' the yt page's overlays draw on its own layer
        ' at full-frame geometry
        while m.ytOverlayInner.getChildCount() > 0
            m.ytOverlayInner.removeChildIndex(0)
        end while
        m.ytOverlayGroup.visible = true
        if m.overlay = "text" then buildTextPanel()
        if m.overlay = "ask" then buildAskPanel()
        return
    end if
    while m.overlayInner.getChildCount() > 0
        m.overlayInner.removeChildIndex(0)
    end while
    m.overlayGroup.visible = true
    if m.overlay = "text" then buildTextPanel()
    if m.overlay = "ask" then buildAskPanel()
    if m.overlay = "chapters" then buildChapterPanel()
end sub

function overlayPanel(x as integer, y as integer, w as integer, h as integer) as object
    panel = CreateObject("roSGNode", "Rectangle")
    panel.translation = [x, y]
    panel.width = w
    panel.height = h
    panel.color = m.theme.panel2
    m.overlayInner.appendChild(panel)
    return panel
end function

sub addOverlayLabel(x as integer, y as integer, w as integer, h as integer, font as string, color as string, text as string, wrap as boolean) as object
    lab = CreateObject("roSGNode", "Label")
    lab.translation = [x, y]
    lab.width = w
    lab.height = h
    lab.font = font
    lab.color = color
    lab.wrap = wrap
    lab.text = text
    m.overlayInner.appendChild(lab)
    return lab
end sub

sub buildTextPanel()
    if m.kind = "ytchannel"
        buildYtTextPanel()
        return
    end if
    p = m.textPanel
    overlayPanel(310, 190, 1000, 700)
    addOverlayLabel(350, 226, 920, 40, "font:LargeBoldSystemFont", m.theme.text_primary, p.title, false)
    if p.subtitle <> ""
        addOverlayLabel(350, 274, 920, 26, "font:SmallSystemFont", m.theme.text_secondary, p.subtitle, false)
    end if
    addOverlayLabel(350, 316, 920, 540, "font:MediumSystemFont", m.theme.text_soft, p.body, true)
end sub

' the yt text panel (TvTextPanel): a right-docked
' sheet 520dp wide on Panel2, the title 20sp
' ExtraBold, the subtitle 13sp white-60%, the body
' 15sp on a 23sp line height (DetailScreen's sheet
' idiom)
sub buildYtTextPanel()
    p = m.textPanel
    panel = uiGroup(880, 0)
    panel.appendChild(uiRect(0, 0, 1040, 1080, m.theme.panel2))
    m.ytOverlayInner.appendChild(panel)
    panel.appendChild(uiLabel(p.title, 40, 48, 960, 48, 20, "black", "0xFFFFFFFF", "left"))
    if p.subtitle <> ""
        panel.appendChild(uiLabel(p.subtitle, 40, 100, 960, 32, 13, "regular", "0xFFFFFF99", "left"))
    end if
    panel.appendChild(uiParagraph(p.body, 40, 158, 960, 15, 23, 19, "regular", "0xFFFFFFE6"))
end sub

sub buildAskPanel()
    if m.kind = "ytchannel"
        buildYtAskPanel()
        return
    end if
    a = m.ask
    overlayPanel(410, 360, 800, 360)
    addOverlayLabel(450, 396, 720, 36, "font:MediumBoldSystemFont", m.theme.text_primary, a.words.title, false)
    addOverlayLabel(450, 444, 720, 90, "font:MediumSystemFont", m.theme.text_soft, a.name + ": " + a.words.body, true)
    confirm = buildDetailPill(a.words.label, false)
    confirm.group.translation = [450, 560]
    m.overlayInner.appendChild(confirm.group)
    cancel = buildDetailPill("Cancel", false)
    cancel.group.translation = [450 + confirm.w + 16, 560]
    m.overlayInner.appendChild(cancel.group)
    m.askNodes = [confirm, cancel]
    styleAsk()
end sub

' the yt mark ask (YtMarkAsk): a centered Panel2
' dialog — the words' title and body, then two hero
' buttons (the confirm words / Cancel)
sub buildYtAskPanel()
    a = m.ask
    panel = uiGroup(520, 360)
    panel.appendChild(uiRound(0, 0, 880, 360, 24, m.theme.panel2))
    m.ytOverlayInner.appendChild(panel)
    panel.appendChild(uiLabel(a.words.title, 40, 36, 800, 48, 20, "black", "0xFFFFFFFF", "left"))
    panel.appendChild(uiParagraph(a.name + ": " + a.words.body, 40, 96, 800, 15, 23, 3, "regular", "0xFFFFFFE0"))
    ' the buttons sit below the body's full 3 lines
    ' (96 + 3 x 46 = 234): at 220 a long channel name's
    ' third line ran under them
    btnGroup = uiGroup(40, 252)
    panel.appendChild(btnGroup)
    defs = [
        { icon: "check", label: a.words.label, primary: false, active: false, alwaysLabel: true },
        { icon: "close", label: "Cancel", primary: false, active: false, alwaysLabel: true }
    ]
    m.askNodes = ytFillButtons(btnGroup, defs)
    styleAsk()
end sub

sub styleAsk()
    if m.askNodes = invalid then return
    if m.kind = "ytchannel"
        ytLayoutButtons(m.askNodes, m.overlayFocus, true)
        return
    end if
    for i = 0 to m.askNodes.Count() - 1
        node = m.askNodes[i]
        if m.overlayFocus = i
            node.bg.color = "0xFFFFFFFF"
            node.label.color = m.theme.ink
        else
            node.bg.color = "0x00000057"
            node.label.color = "0xFFFFFFFF"
        end if
    end for
end sub

sub onAskConfirm()
    a = m.ask
    if a = invalid
        closeOverlay()
        return
    end if
    nxt = a.words.markWatched
    if a.context = "channel"
        ' the whole channel goes by the server's own list
        ' (past the page's 400-video page size): no item_ids
        chIds = []
        for each v in m.videos
            m.watchedOverrides[v.id] = nxt
            chIds.Push(v.id)
        end for
        postWatched("youtube_channel", m.top.channelId, nxt, invalid)
        ytForgetPlaces(chIds)
    else
        ' one year: the type stays "youtube", the CHANNEL
        ' id is the item id, the year's ids ride item_ids
        ids = []
        for each ep in a.season.episodes
            v = videoByIntId(ep.intId)
            if v <> invalid
                m.watchedOverrides[v.id] = nxt
                ids.Push(v.id)
            end if
        end for
        postWatched("youtube", m.top.channelId, nxt, ids)
        ytForgetPlaces(ids)
    end if
    m.ask = invalid
    closeOverlay()
    refreshYtSeasons("redraw")
end sub

sub buildChapterPanel()
    overlayPanel(460, 120, 700, 840)
    addOverlayLabel(500, 150, 620, 36, "font:LargeBoldSystemFont", m.theme.text_primary, "Chapters", false)
    addOverlayLabel(500, 192, 620, 26, "font:SmallSystemFont", m.theme.text_secondary, m.book.title, false)
    clip = CreateObject("roSGNode", "Group")
    clip.translation = [460, 236]
    clip.clippingRect = [0, 0, 700, 700]
    m.overlayInner.appendChild(clip)
    inner = CreateObject("roSGNode", "Group")
    clip.appendChild(inner)
    m.chapterInner = inner
    m.chapterNodes = []
    cur = lnCurrentChapter(m.chapters, m.bookResumeMs)
    for i = 0 to m.chapters.Count() - 1
        ch = m.chapters[i]
        g = CreateObject("roSGNode", "Group")
        g.translation = [12, i * 52]
        bg = CreateObject("roSGNode", "Rectangle")
        bg.width = 676
        bg.height = 46
        bg.color = "0x00000000"
        g.appendChild(bg)
        name = lnChapterName(ch.title, i)
        x = 12
        if left(name, len("Chapter " + iplIntStr(i + 1))) <> "Chapter " + iplIntStr(i + 1)
            numLab = CreateObject("roSGNode", "Label")
            numLab.translation = [12, 10]
            numLab.width = 40
            numLab.height = 26
            numLab.font = "font:SmallSystemFont"
            numLab.color = m.theme.text_secondary
            numLab.text = iplIntStr(i + 1)
            g.appendChild(numLab)
            x = 52
        end if
        nameLab = CreateObject("roSGNode", "Label")
        nameLab.translation = [x, 10]
        nameLab.width = 440
        nameLab.height = 26
        nameLab.font = "font:MediumSystemFont"
        nameLab.color = m.theme.text_primary
        nameLab.text = name
        g.appendChild(nameLab)
        nowLab = invalid
        if i = cur
            nowLab = CreateObject("roSGNode", "Label")
            nowLab.translation = [500, 10]
            nowLab.width = 50
            nowLab.height = 26
            nowLab.font = "font:SmallBoldSystemFont"
            nowLab.color = m.theme.accent_light
            nowLab.text = "Now"
            g.appendChild(nowLab)
        end if
        timeLab = CreateObject("roSGNode", "Label")
        timeLab.translation = [566, 10]
        timeLab.width = 98
        timeLab.height = 26
        timeLab.horizAlign = "right"
        timeLab.font = "font:SmallSystemFont"
        timeLab.color = m.theme.text_secondary
        timeLab.text = vdClock(ch.startMs)
        g.appendChild(timeLab)
        inner.appendChild(g)
        m.chapterNodes.Push({ group: g, bg: bg, nameLab: nameLab, timeLab: timeLab, nowLab: nowLab })
    end for
    styleChapters()
end sub

sub styleChapters()
    if m.chapterNodes = invalid then return
    cur = lnCurrentChapter(m.chapters, m.bookResumeMs)
    for i = 0 to m.chapterNodes.Count() - 1
        node = m.chapterNodes[i]
        if i = m.overlayFocus
            node.bg.color = "0xFFFFFFFF"
            node.nameLab.color = m.theme.ink
            node.timeLab.color = m.theme.ink
            if node.nowLab <> invalid then node.nowLab.color = m.theme.ink
        else if i = cur
            node.bg.color = thAlpha(m.theme.accent, "38")
            node.nameLab.color = m.theme.text_primary
            node.timeLab.color = m.theme.text_secondary
            if node.nowLab <> invalid then node.nowLab.color = m.theme.accent_light
        else
            node.bg.color = "0x00000000"
            node.nameLab.color = m.theme.text_primary
            node.timeLab.color = m.theme.text_secondary
            if node.nowLab <> invalid then node.nowLab.color = m.theme.accent_light
        end if
    end for
    ' keep the focused row inside the 700px window
    shift = 0
    top = m.overlayFocus * 52
    if top > 600 then shift = top - 300
    maxShift = m.chapters.Count() * 52 - 700
    if maxShift < 0 then maxShift = 0
    if shift > maxShift then shift = maxShift
    if m.chapterInner <> invalid then m.chapterInner.translation = [0, -shift]
end sub

sub onChapterPick()
    ch = m.chapters[m.overlayFocus]
    closeOverlay()
    p = lnBookPlayable(m.baseUrl, m.book, 0&)
    p.startIntent = "RESUME"
    if ch.startMs > 1&
        p.resumeMs = ch.startMs
    else
        p.resumeMs = 1&
    end if
    m.top.playRequest = p
end sub

function onOverlayKey(key as string) as boolean
    if m.overlay = "text"
        ' TvTextPanel: any key dismisses
        closeOverlay()
        return true
    end if
    if m.overlay = "ask"
        if key = "left" or key = "right"
            if m.overlayFocus = 0 then m.overlayFocus = 1 else m.overlayFocus = 0
            styleAsk()
            return true
        end if
        if key = "OK"
            if m.overlayFocus = 0
                onAskConfirm()
            else
                m.ask = invalid
                closeOverlay()
            end if
            return true
        end if
        if key = "back"
            m.ask = invalid
            closeOverlay()
            return true
        end if
        return true
    end if
    if m.overlay = "chapters"
        if key = "up"
            if m.overlayFocus > 0 then m.overlayFocus = m.overlayFocus - 1
            styleChapters()
            return true
        end if
        if key = "down"
            if m.overlayFocus < m.chapters.Count() - 1 then m.overlayFocus = m.overlayFocus + 1
            styleChapters()
            return true
        end if
        if key = "OK"
            onChapterPick()
            return true
        end if
        if key = "back"
            closeOverlay()
            return true
        end if
        return true
    end if
    return true
end function

' ------------------------------------------------------------ keys + activation

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if m.overlay <> "" then return onOverlayKey(key)
    if key = "back"
        ' the season view's BackHandler: back from a year
        ' returns to the channel home before the shell pops
        if m.kind = "ytchannel" and m.seasonTab <> invalid
            closeSeason()
            return true
        end if
        return false
    end if
    if not m.loaded then return false
    if m.focusZone = "tabs"
        if key = "left"
            if m.tabIdx = 0 then return false
            m.tabIdx = m.tabIdx - 1
            styleTabs()
            return true
        end if
        if key = "right"
            if m.tabIdx < m.tabs.Count() - 1 then m.tabIdx = m.tabIdx + 1
            styleTabs()
            return true
        end if
        if key = "down"
            if m.actions.Count() > 0
                m.focusZone = "actions"
                styleTabs()
                styleActions()
            end if
            return true
        end if
        if key = "OK"
            onTabOK()
            return true
        end if
        return false
    end if
    if m.focusZone = "actions"
        if key = "left"
            if m.actionIdx = 0 then return false
            m.actionIdx = m.actionIdx - 1
            styleActions()
            return true
        end if
        if key = "right"
            if m.actionIdx < m.actions.Count() - 1 then m.actionIdx = m.actionIdx + 1
            styleActions()
            return true
        end if
        if key = "up"
            if m.tabs.Count() > 0
                m.focusZone = "tabs"
                styleActions()
                styleTabs()
                return true
            end if
            return false
        end if
        if key = "down"
            if m.rows.Count() > 0
                m.focusZone = "rows"
                styleActions()
                applyDetailFocus(invalid)
            end if
            return true
        end if
        if key = "OK"
            onActionOK()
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
            applyDetailFocus(prev)
            if row.kind = "strip" then onStripFocus(row)
            return true
        end if
        return false
    end if
    if key = "right"
        if row.focusIdx < detailRowStops(row) - 1
            prev = row
            row.focusIdx = row.focusIdx + 1
            applyDetailFocus(prev)
            if row.kind = "strip" then onStripFocus(row)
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
                if nrow.focusIdx > detailRowStops(nrow) - 1 then nrow.focusIdx = detailRowStops(nrow) - 1
                applyDetailFocus(prev)
            end if
            return true
        end if
        m.focusZone = "actions"
        applyDetailFocus(row)
        styleActions()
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
                if nrow.focusIdx > detailRowStops(nrow) - 1 then nrow.focusIdx = detailRowStops(nrow) - 1
                applyDetailFocus(prev)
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

sub onTabOK()
    if m.tabIdx < 0 or m.tabIdx >= m.tabs.Count() then return
    season = m.tabs[m.tabIdx].season
    if season = -9999
        if m.seasonTab <> invalid then closeSeason()
        styleTabs()
    else
        ' opening from a tab does NOT focus the strip
        ' (Android distinguishes it from the shelf open)
        m.focusStripOnOpen = false
        m.seasonTab = season
        m.ytScrollY = 0
        s = currentSeason()
        if s <> invalid then initFocusedEpisode(s)
        buildHero()
        rebuildRows()
    end if
end sub

sub onStripFocus(row as object)
    ep = row.items[row.focusIdx]
    if ep.intId <> m.focusedIntId
        m.focusedIntId = ep.intId
        buildHero()
    end if
end sub

sub onActionOK()
    if m.actionIdx < 0 or m.actionIdx >= m.actions.Count() then return
    id = m.actions[m.actionIdx].id
    if m.kind = "ytchannel" then onYtAction(id)
    if m.kind = "podcast" then onPodcastAction(id)
    if m.kind = "audiobook" then onBookAction(id)
end sub

sub onRowOK(row as object)
    if row.kind = "rail"
        if row.focusIdx < 0 or row.focusIdx >= row.items.Count() then return
        item = row.items[row.focusIdx]
        if m.kind = "ytchannel"
            openSeason(item.seasonNumber, true)
        else if m.kind = "audiobook"
            b = item.data
            here = (item.kind = "seriesbook" and b.asin = m.book.asin)
            ' this book's own series card does nothing
            if not here
                m.top.navigateRequest = { destination: "AudiobookDetail", bookData: b }
            end if
        end if
        return
    end if
    if row.kind = "strip"
        ep = row.items[row.focusIdx]
        v = videoByIntId(ep.intId)
        if v = invalid then return
        if v.downloaded
            ytPlayVideo(v, 0&, "")
        else
            ' a missing video does not play: activation
            ' moves focus to its request button under the
            ' strip (here: the actions zone's request stop)
            for i = 0 to m.actions.Count() - 1
                if m.actions[i].id = "request"
                    m.focusZone = "actions"
                    m.actionIdx = i
                    applyDetailFocus(row)
                    styleActions()
                end if
            end for
        end if
        return
    end if
    if row.kind = "chips"
        chip = row.items[row.focusIdx]
        if chip.id <> m.filter
            m.filter = chip.id
            rebuildRows()
        end if
        return
    end if
    if row.kind = "episode"
        onEpisodeRowOK(row)
        return
    end if
end sub
