' UtilityScreen — the six utility destinations in one
' component, selected by the mode field: Live Guide,
' Calendar, Watchlist, Watching Now, Notifications,
' Your Ratings.
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of the Android code at main
' dece11dcae117ae8aa5eea50adb793068583615a (0.8.4):
'   app/player/GuideScreen.kt + GuidePreload /
'     GuideWatchlistWatchingScreens.kt's neighbours
'     (the guide: channels, scheduler, favourites)
'   app/player/CalendarLogic.kt + TvCinemaCalendar.kt
'     (the calendar week, cards, modals, request flow)
'   app/player/GuideWatchlistWatchingScreens.kt
'     (WatchlistScreen)
'   app/player/WatchPartyAndWatchingScreen.kt +
'     TvWatchingNow.kt (WatchingNowScreen)
'   core/player PlayerNotifications.kt +
'     NotificationRoutes.kt + the notifications screen
'   app/player/Social.kt (MyRatingsPage via RatingsHub)
' All data shaping lives in source/player/utilitylogic.brs
' as pure ut* functions (with the ln*/mu*/hm*/sb*
' helpers it builds on); this file owns load
' orchestration, rendering and the focus model, on
' ListeningScreen.brs's architecture. Studies:
' docs/pages/{guide,calendar,watchlist,watching-now,
' notifications,your-ratings}.md (the CODE governs).
'
' DIVERGENCE (marked): the guide's channel-viewer
' avatars / presence pins are not rendered and the
' guide presence poll is not run — the port has no
' avatar strip on this page yet (the presence feed is
' the one data the grid does not carry; see
' guide-design-spec.md §5). Everything else in the
' guide is the grid below.
' The guide itself is NOT the line/stop list the other
' five modes share: it is Android's time grid (channels
' x time, every programme a focusable cell) built as
' real focusable groups in the gd* section of this
' file, on its own full-frame surface (guideGroup in
' the XML, shifted back to the frame origin — the
' other modes keep the 1620 canvas). The Make-a-
' Channel form still renders through the list engine
' (renderGuide delegates to it while the form is open).
' The calendar is NOT the line/stop list either: it
' is TvCinemaCalendar's cinema layout (ambient
' canvas, spotlight stage, 7-day ribbon with week
' navigation, filter row, release shelf) on its own
' full-frame surface (calGroup in the XML, shifted
' back to the frame origin), built by the cal*
' section of this file, with the spotlight's TMDB
' wordmark logos fetched like Android's.
' DIVERGENCE: Android extracts the ambient colour
' from the active backdrop's own pixels
' (extractCinemaAmbientColor); SceneGraph cannot
' sample bitmap pixels, so the calendar sits on
' Android's own starting ambient (0x151326) — the
' standing divergence the Home/Detail spotlights
' already carry.
' DIVERGENCE: notifications' Settings gear lands on
' the shell's Settings stub (Player Settings is a
' later milestone).

sub init()
    m.canvasRect = m.top.findNode("canvasRect")
    m.washRect = m.top.findNode("washRect")
    m.rowsClip = m.top.findNode("rowsClip")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.headerGroup = m.top.findNode("headerGroup")
    m.clockGroup = m.top.findNode("clockGroup")
    m.titleLabel = m.top.findNode("titleLabel")
    m.metaLabel = m.top.findNode("metaLabel")
    m.guideGroup = m.top.findNode("guideGroup")
    m.gdBg = m.top.findNode("gdBg")
    m.gdHeadGroup = m.top.findNode("gdHeadGroup")
    m.gdPanelGroup = m.top.findNode("gdPanelGroup")
    m.gdBrowseGroup = m.top.findNode("gdBrowseGroup")
    m.gdRulerGroup = m.top.findNode("gdRulerGroup")
    m.gdGridClip = m.top.findNode("gdGridClip")
    m.gdColumnGroup = m.top.findNode("gdColumnGroup")
    m.gdMsgGroup = m.top.findNode("gdMsgGroup")
    m.gdLoadGroup = m.top.findNode("gdLoadGroup")
    m.gdLoadLabel = m.top.findNode("gdLoadLabel")
    if m.gdLoadLabel <> invalid then m.gdLoadLabel.font = uiFont(13, "medium")
    gdSpinner = m.top.findNode("gdSpinner")
    if gdSpinner <> invalid
        ' a BusySpinner draws nothing until its poster
        ' has an image (the PairingScreen idiom)
        gdSpinner.poster.uri = "pkg:/images/spinner.png"
        gdSpinner.poster.width = 96
        gdSpinner.poster.height = 96
    end if
    m.gdKbGroup = m.top.findNode("gdKbGroup")
    m.gdKb = m.top.findNode("gdKb")
    m.gdKbDoneBtn = m.top.findNode("gdKbDoneBtn")
    m.gdKbClearBtn = m.top.findNode("gdKbClearBtn")
    m.calGroup = m.top.findNode("calGroup")
    m.calBackdropGroup = m.top.findNode("calBackdropGroup")
    m.calSpotGroup = m.top.findNode("calSpotGroup")
    m.calRibbonGroup = m.top.findNode("calRibbonGroup")
    m.calFilterGroup = m.top.findNode("calFilterGroup")
    m.calShelfGroup = m.top.findNode("calShelfGroup")
    m.calShelfMsgGroup = m.top.findNode("calShelfMsgGroup")
    m.calClockGroup = m.top.findNode("calClockGroup")
    ' the spotlight's settled-focus timer
    ' (rememberSettledFocus' 170 ms rest)
    m.calSettleTimer = CreateObject("roSGNode", "Timer")
    m.calSettleTimer.duration = 0.17
    m.calSettleTimer.repeat = false
    m.calSettleTimer.observeField("fire", "onCalSettleTimer")
    m.top.appendChild(m.calSettleTimer)
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.modalGroup = m.top.findNode("modalGroup")
    m.modalContent = m.top.findNode("modalContent")
    m.mkKbGroup = m.top.findNode("mkKbGroup")
    m.mkKb = m.top.findNode("mkKb")
    m.mkKbDoneBtn = m.top.findNode("mkKbDoneBtn")
    m.mkKbCancelBtn = m.top.findNode("mkKbCancelBtn")
    m.clockLabel = m.top.findNode("clockLabel")
    m.theme = thDefaultTheme()
    m.visitGen = 0
    m.visitBase = 0
    m.taskNodes = []
    m.clockTimer = CreateObject("roSGNode", "Timer")
    m.clockTimer.duration = 15
    m.clockTimer.repeat = true
    m.clockTimer.observeField("fire", "onClockTimer")
    m.top.appendChild(m.clockTimer)
    m.pollTimer = CreateObject("roSGNode", "Timer")
    m.pollTimer.duration = 8
    m.pollTimer.repeat = true
    m.pollTimer.observeField("fire", "onPollTimer")
    m.top.appendChild(m.pollTimer)
    resetUtilityState()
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
    if m.gdBg <> invalid then m.gdBg.color = m.theme.bg
    if m.loaded then rebuildLines()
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
    ' the guide's "now" moves with the clock, so the
    ' current programme stays current.
    ' DIVERGENCE (watchdog fix, Dec 11 2026): this tick
    ' used to call buildGuideChannels() — a full catalog
    ' decode + channel build + schedule, every 15
    ' seconds. That work now runs on a UtilityBuildTask,
    ' and the built channels already carry the whole
    ' browse window (4 hours of programmes), so a tick
    ' only repaints what the clock moves (gdTick). A
    ' rebuild is requested only once "now" runs past
    ' the built window's end (and only for the live
    ' window — while browsing an offset window, the
    ' built window is the one on screen and does not
    ' expire).
    if m.mode = "guide" and m.loaded
        if m.guideOffsetHours = 0 and m.guideWinEnd > 0& and nowSec() >= m.guideWinEnd
            buildGuideChannels()
        else if m.makeForm = invalid and m.gdBuilt
            ' the grid tick is cheap: needle, now pill,
            ' in-cell progress and the clock repaint in
            ' place (gdTick) — the tree is NOT rebuilt
            gdTick()
        else
            rebuildLines()
        end if
    end if
    if m.mode = "calendar" and m.calChrome
        ' the calendar's HUD clock pill is measured to
        ' its text, so a minute change rebuilds just it
        calBuildClock()
    end if
end sub

function nowSec() as longinteger
    return CreateObject("roDateTime").AsSeconds() * 1&
end function

function todayIso() as string
    dt = CreateObject("roDateTime")
    dt.ToLocalTime()
    return utIsoOf(dt.GetYear(), dt.GetMonth(), dt.GetDayOfMonth())
end function

function fmtClockSec(sec as longinteger) as string
    dt = utDateTimeFromEpochSec(sec)
    dt.ToLocalTime()
    h = dt.GetHours()
    ap = "AM"
    if h >= 12 then ap = "PM"
    h12 = h mod 12
    if h12 = 0 then h12 = 12
    mm = dt.GetMinutes()
    ms = iplIntStr(mm)
    if mm < 10 then ms = "0" + ms
    return iplIntStr(h12) + ":" + ms + " " + ap
end function

sub resetUtilityState()
    if m.taskNodes <> invalid
        for each t in m.taskNodes
            if t <> invalid
                t.control = "STOP"
                m.top.removeChild(t)
            end if
        end for
        m.taskNodes = []
    end if
    ' UtilityBuildTask state (see buildGuideChannels): a
    ' build in flight belongs to the old page/profile —
    ' stop it, or its completion would draw stale data
    ' over the reset.
    if m.buildTask <> invalid
        m.buildTask.control = "STOP"
        m.top.removeChild(m.buildTask)
    end if
    m.buildTask = invalid
    if m.guideTask <> invalid
        m.guideTask.control = "STOP"
        m.top.removeChild(m.guideTask)
    end if
    m.guideTask = invalid
    m.tuneSeq = 0
    m.guideBuildDirty = false
    m.pendingGuideCatalogData = invalid
    m.guideWinStart = 0&
    m.guideWinEnd = 0&
    if m.pollTimer <> invalid then m.pollTimer.control = "stop"
    m.mode = "guide"
    m.loaded = false
    m.loading = false
    m.revoked = false
    m.baseUrl = ""
    m.attempt = 0
    m.tagEpoch = {}
    m.pending = {}
    m.lines = []
    m.lineIdx = 0
    m.stopIdx = 0
    m.scrollY = 0
    m.modal = invalid
    if m.modalGroup <> invalid then m.modalGroup.visible = false
    ' guide state
    m.g = invalid
    m.guideChannels = []
    m.guideFilter = "all"
    m.guideOffsetHours = 0
    m.guideRaw = []
    m.guideShiftPending = false
    m.pendingTune = invalid
    ' guide grid state (the gd* section): view mode,
    ' the search query ("" until the Filter pill's
    ' keyboard commits one), the pick behind the
    ' preview panel, and the grid's focus/scroll model
    m.guideViewMode = "grid"
    m.guideQuery = ""
    m.gdChrome = false
    m.gdBuilt = false
    m.gdFocusables = []
    m.gdChromeF = []
    m.gdFocus = invalid
    m.gdFocusKey = ""
    m.gdVScroll = 0
    m.gdHScroll = 0
    m.gdContentH = 0
    m.gdGridTop = 0
    m.gdPick = invalid
    m.gdPickKey = ""
    m.gdProgGroups = []
    m.gdNeedles = []
    m.gdNowRows = []
    m.gdOnNowCards = []
    m.gdRulerStrip = invalid
    m.gdNowPill = invalid
    m.gdClockLabel = invalid
    m.gdKbOpen = false
    if m.guideGroup <> invalid then m.guideGroup.visible = false
    if m.gdKbGroup <> invalid then m.gdKbGroup.visible = false
    ' Make-a-Channel form state (docs/pages/make-channel.md)
    m.makeForm = invalid
    m.makeKbOpen = false
    m.makeSaving = false
    m.makeSentSpec = invalid
    m.lastHttpCode = 0
    m.lastResponseBody = ""
    ' calendar state
    m.cal = invalid
    m.calFollowed = invalid
    m.calEntries = []
    m.calDay = ""
    m.calFilter = "all"
    m.calRequestMode = "none"
    m.calRequested = {}
    m.calReqState = {}
    m.pendingReqKey = ""
    ' calendar cinema state (the cal* section): the
    ' week window and the server's today, the focus
    ' model's three zone lists, the settled spotlight
    ' and the logo session map
    m.calWeekStart = ""
    m.calTodayIso = ""
    m.calWeekLoading = false
    m.calChrome = false
    m.calRibbonF = []
    m.calFilterF = []
    m.calCardF = []
    m.calFocus = invalid
    m.calFocusKey = ""
    m.calFocusZone = ""
    m.calFocusIdx = 0
    m.calShelfScroll = 0
    m.calVisCards = []
    m.calAllCards = []
    m.calSpotKey = ""
    m.calPendKey = ""
    m.calLogos = {}
    m.calLogoAsked = {}
    m.calLogoBad = {}
    m.calLogoQueue = []
    m.calLogoFlying = false
    m.calLogoBatchKeys = []
    ' the outgoing week's entries, held for the
    ' render while a week shift is in flight (the
    ' atomic swap: the live set is a hybrid merge
    ' until the new week's reads are all in)
    m.calHeldEntries = invalid
    m.calLogoPoster = invalid
    if m.calGroup <> invalid then m.calGroup.visible = false
    if m.calSettleTimer <> invalid then m.calSettleTimer.control = "stop"
    ' watchlist state
    m.wlItems = []
    m.wlTab = "all"
    m.wlByTitle = false
    m.wlGrid = false
    m.wlMovieTitles = {}
    m.wlShowTitles = {}
    m.wlFailed = false
    ' watching state
    m.watchPresence = invalid
    m.watchParties = []
    m.watchTogether = []
    m.pendingJoinPlay = invalid
    ' notifications state
    m.notifyItems = []
    m.notifyFailed = false
    ' ratings state
    m.ratingKind = ""
    m.ratingSort = "recent"
    m.ratingCounts = {}
    m.ratingRows = []
    m.ratingFailed = false
    m.ratingsHavePage = false
end sub

' ------------------------------------------------------------ load orchestration

sub startUtility()
    resetUtilityState()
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
    m.mode = m.top.mode
    titles = { guide: "Guide", calendar: "Calendar", watchlist: "Watchlist", watching: "Watching Now", notifications: "Notifications", ratings: "Your Ratings" }
    ttl = "Guide"
    if titles.DoesExist(m.mode) then ttl = titles[m.mode]
    m.titleLabel.text = ttl
    m.metaLabel.text = ""
    m.loading = true
    m.loadingGroup.visible = true
    m.rowsClip.visible = false
    applyTheme()
    startLoads()
    if m.mode = "guide"
        ' the guide shows its own loading state on its
        ' own surface, not the shared skeleton
        m.loadingGroup.visible = false
        gdSetChrome(true)
        gdShowLoad(true)
    end if
    if m.mode = "calendar"
        ' the calendar shows its cinema surface from
        ' the first frame (the fallback spotlight and
        ' the shelf's loading row), not the skeleton
        m.loadingGroup.visible = false
        calSetChrome(true)
        calRender()
    end if
end sub

sub startLoads()
    if m.mode = "guide"
        fireApi("gcat", "get", "/api/player/video-catalog?guide=1", "")
        fireApi("gprem", "get", "/api/player/guide/premieres", "")
        fireApi("gsaved", "get", "/api/player/guide/channels", "")
        fireApi("glineup", "get", "/api/player/guide/lineup", "")
        fireApi("gfav", "get", "/api/player/guide/favorites", "")
        fireApi("gcoll", "get", "/api/player/collections", "")
        fireApi("gcomm", "get", "/api/player/commercials/config?guide=1", "")
        fireApi("gmusic", "get", "/api/player/music-channels", "")
        fireApi("gsongs", "get", "/api/library/v2/songs?page=1&limit=150&sort=title", "")
        fireApi("gplaylists", "get", "/api/player/playlists", "")
        ns = nowSec()
        winStart = utGuideWindowStartSec(ns, 0)
        fireApi("glive", "get", "/api/live/channels", "")
        fireApi("gliveepg", "get", "/api/live/programs?start=" + vxLongToStr(winStart) + "&end=" + vxLongToStr(utGuideWindowEndSec(winStart)), "")
    else if m.mode = "calendar"
        wk = utIsoAddDays(todayIso(), -5)
        m.calWeekStart = wk
        m.calDay = todayIso()
        m.calTodayIso = todayIso()
        fireApi("ccal", "get", "/api/video/calendar?start=" + wk + "&days=7&scope=watchlist", "")
        fireApi("cfol", "get", "/api/video/calendar/followed?start=" + wk + "&days=7", "")
        fireApi("copt", "get", "/api/video/requests/options", "")
    else if m.mode = "watchlist"
        fireApi("wlist", "get", "/api/player/watchlist", "")
    else if m.mode = "watching"
        fireApi("ppresence", "get", "/api/player/presence", "")
        fireApi("pparties", "get", "/api/player/parties", "")
        fireApi("ptogether", "get", "/api/player/presence/together", "")
        m.pollTimer.control = "start"
    else if m.mode = "notifications"
        fireApi("nfeed", "get", "/api/player/notifications?limit=100", "")
    else if m.mode = "ratings"
        fireApi("rpage", "get", utRatingPath("", m.ratingSort), "")
    end if
end sub

sub onPollTimer()
    if m.mode = "watching" and m.loaded and not m.revoked
        fireApi("ppresence", "get", "/api/player/presence", "")
        fireApi("pparties", "get", "/api/player/parties", "")
        fireApi("ptogether", "get", "/api/player/presence/together", "")
    end if
end sub

sub fireApi(tag as string, operation as string, path as string, body as string)
    m.attempt = m.attempt + 1
    if m.tagEpoch = invalid then m.tagEpoch = {}
    stamp = m.visitBase + m.attempt
    m.tagEpoch[tag] = stamp
    if m.pending = invalid then m.pending = {}
    m.pending[tag] = true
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
    m.lastHttpCode = task.httpCode
    ' the body is only read for error text: a success keeps none
    ' (the guide's catalog body is 3 MB)
    m.lastResponseBody = ""
    if outcome <> "success" then m.lastResponseBody = task.response
    m.top.removeChild(task)
    if m.taskNodes <> invalid
        kept = []
        for each t in m.taskNodes
            if not rkSameNode(t, task) then kept.Push(t)
        end for
        m.taskNodes = kept
    end if
    if epoch < m.visitBase then return
    if m.tagEpoch <> invalid and m.tagEpoch.DoesExist(tag) and epoch < m.tagEpoch[tag] then return
    onApiResult(tag, outcome, data)
end sub

sub settle(tag as string)
    if m.pending <> invalid and m.pending.DoesExist(tag) then m.pending.Delete(tag)
    if not m.loaded
        checkLoadComplete()
    else
        rebuildLines()
    end if
end sub

' the load-completion checks, in one place so every
' path that drains m.pending runs the same ones:
' settle (the reads), the calendar's week tail, and
' the calendar's logo handler. A logo batch is not
' a read, but its tag rides m.pending, so when a
' batch is the last thing in flight its landing is
' what empties the map — the checks must run there
' too, or the load (and a week shift's spinner)
' never completes. The logo handler calls this
' before firing the next batch, so the load itself
' never waits on logos.
sub checkLoadComplete()
    if m.pending = invalid or m.pending.Count() > 0 then return
    if not m.loaded then finishLoad()
    if m.calWeekLoading
        ' the shifted week's reads are all in: the
        ' shelf swaps its spinner for the new cards,
        ' and the held week's render set is released
        m.calWeekLoading = false
        m.calHeldEntries = invalid
        rebuildLines()
    end if
end sub

sub finishLoad()
    if not m.loaded
        m.loaded = true
        m.loading = false
        m.loadingGroup.visible = false
        m.rowsClip.visible = true
        if m.mode = "guide"
            buildGuideChannels()
            ' Draw once either way: with a build in flight
            ' renderGuide shows its loading state until the
            ' build lands; with no build (catalog failed,
            ' startGuideBuild early-returned) it shows the
            ' "Couldn't load the guide." text now instead of
            ' a blank page until the next clock tick.
            rebuildLines()
        else
            rebuildLines()
        end if
    end if
end sub

sub onApiResult(tag as string, outcome as string, data as dynamic)
    if tag = "gmake"
        ' Make-a-Channel's create call: Android's dialog
        ' just stops saving on ANY failure (a 401 here
        ' does NOT unpair — the generic path below is
        ' deliberately bypassed for this tag)
        m.makeSaving = false
        if outcome = "success"
            created = utParseCreatedChannel(data, m.makeSentSpec)
            if created <> invalid
                g = guideStore()
                g.saved.Push(created)
                m.makeForm = invalid
                buildGuideChannels()
                return
            end if
        end if
        if m.makeForm <> invalid
            msg = seHttpErrorText(m.lastHttpCode, m.lastResponseBody)
            if msg = "" then msg = "Couldn't create the channel."
            m.makeForm.error = msg
            rebuildLines()
        end if
        settle(tag)
        return
    end if
    if outcome = "unauthorized"
        if not m.revoked
            m.revoked = true
            m.top.deviceRevoked = true
        end if
        settle(tag)
        return
    end if
    if m.mode = "guide"
        onGuideResult(tag, outcome, data)
    else if m.mode = "calendar"
        onCalendarResult(tag, outcome, data)
    else if m.mode = "watchlist"
        onWatchlistResult(tag, outcome, data)
    else if m.mode = "watching"
        onWatchingResult(tag, outcome, data)
    else if m.mode = "notifications"
        onNotifyResult(tag, outcome, data)
    else if m.mode = "ratings"
        onRatingsResult(tag, outcome, data)
    end if
end sub

' ------------------------------------------------------------ rendering engine

function usMkRect(w as integer, h as integer, color as string) as object
    r = CreateObject("roSGNode", "Rectangle")
    r.width = w
    r.height = h
    r.color = color
    return r
end function

function usMkLabel(text as string, font as string, color as string, w as integer, h as integer) as object
    l = CreateObject("roSGNode", "Label")
    l.text = text
    l.font = font
    l.color = color
    l.width = w
    l.height = h
    l.wrap = true
    l.vertAlign = "center"
    return l
end function

sub usBeginLines()
    while m.rowsGroup.getChildCount() > 0
        m.rowsGroup.removeChild(m.rowsGroup.getChild(0))
    end while
    m.lines = []
    m.yCursor = 0
end sub

sub usPushLine(stops as object, height as integer)
    m.lines.Push({ y: m.yCursor, h: height, stops: stops })
    m.yCursor = m.yCursor + height + 10
end sub

sub usAddSection(text as string)
    g = CreateObject("roSGNode", "Group")
    g.translation = [93, m.yCursor + 6]
    lbl = usMkLabel(text, "font:MediumBoldSystemFont", "0xFFFFFFEB", 1200, 30)
    g.appendChild(lbl)
    m.rowsGroup.appendChild(g)
    usPushLine([], 40)
end sub

sub usAddText(text as string, big as boolean)
    g = CreateObject("roSGNode", "Group")
    g.translation = [93, m.yCursor + 4]
    fnt = "font:MediumSystemFont"
    if big then fnt = "font:LargeBoldSystemFont"
    lbl = usMkLabel(text, fnt, "0xFFFFFFC8", 1434, 30)
    g.appendChild(lbl)
    m.rowsGroup.appendChild(g)
    usPushLine([], 38)
end sub

sub usAddChips(chips as object)
    ' chips: [{label, selected, action, data}]
    stops = []
    x = 93
    y = m.yCursor
    for each chip in chips
        w = len(chip.label) * 11 + 34
        if w < 64 then w = 64
        g = CreateObject("roSGNode", "Group")
        g.translation = [x, y + 4]
        base = "0xFFFFFF14"
        if chip.selected then base = thAlpha(m.theme.accent, "66")
        bg = usMkRect(w, 44, base)
        g.appendChild(bg)
        lbl = usMkLabel(chip.label, "font:SmallBoldSystemFont", "0xFFFFFFFF", w, 44)
        lbl.horizAlign = "center"
        g.appendChild(lbl)
        m.rowsGroup.appendChild(g)
        stops.Push({ x: x, y: y, w: w, h: 52, bg: bg, baseColor: base, action: chip.action, data: chip.data })
        x = x + w + 12
    end for
    usPushLine(stops, 52)
end sub

sub usAddCard(spec as object)
    ' spec: {art, artW, title, line1, line2, right,
    ' rightColor, mainAction, mainData, buttons:
    ' [{label, action, data}]}
    y = m.yCursor
    x0 = 93
    cardW = 1434
    cardH = 98
    if spec.DoesExist("h") then cardH = spec.h
    g = CreateObject("roSGNode", "Group")
    g.translation = [x0, y]
    bg = usMkRect(cardW, cardH, "0xFFFFFF0D")
    g.appendChild(bg)
    artW = 122
    if spec.DoesExist("artW") then artW = spec.artW
    if spec.DoesExist("art") and spec.art <> ""
        p = CreateObject("roSGNode", "Poster")
        rkArt(p, spec.art)
        p.width = artW
        p.height = cardH - 16
        p.loadDisplayMode = "scaleToFill"
        p.translation = [10, 8]
        g.appendChild(p)
    end if
    textX = artW + 26
    btnW = 0
    buttons = []
    if spec.DoesExist("buttons") then buttons = spec.buttons
    btnW = buttons.Count() * 130
    titleLbl = usMkLabel(spec.title, "font:MediumBoldSystemFont", "0xFFFFFFFF", cardW - textX - btnW - 170, 30)
    titleLbl.translation = [textX, 10]
    g.appendChild(titleLbl)
    if spec.DoesExist("line1") and spec.line1 <> ""
        l1 = usMkLabel(spec.line1, "font:SmallSystemFont", "0xFFFFFFB0", cardW - textX - btnW - 20, 24)
        l1.translation = [textX, 42]
        g.appendChild(l1)
    end if
    if spec.DoesExist("line2") and spec.line2 <> ""
        l2 = usMkLabel(spec.line2, "font:SmallSystemFont", "0xFFFFFF8F", cardW - textX - btnW - 20, 24)
        l2.translation = [textX, 66]
        g.appendChild(l2)
    end if
    if spec.DoesExist("right") and spec.right <> ""
        rc = "0xFFFFFFB0"
        if spec.DoesExist("rightColor") and spec.rightColor <> "" then rc = spec.rightColor
        rl = usMkLabel(spec.right, "font:SmallBoldSystemFont", rc, 170, 30)
        rl.horizAlign = "right"
        rl.translation = [cardW - btnW - 180, 10]
        g.appendChild(rl)
    end if
    m.rowsGroup.appendChild(g)
    stops = []
    mainW = cardW - btnW
    stops.Push({ x: x0, y: y, w: mainW, h: cardH, bg: bg, baseColor: "0xFFFFFF0D", action: spec.mainAction, data: spec.mainData })
    bx = x0 + cardW - btnW + 6
    for each b in buttons
        bgB = usMkRect(118, 52, "0xFFFFFF1A")
        bgB.translation = [bx - x0, (cardH - 52) / 2]
        g.appendChild(bgB)
        bl = usMkLabel(b.label, "font:SmallBoldSystemFont", "0xFFFFFFFF", 118, 52)
        bl.horizAlign = "center"
        bl.translation = [bx - x0, (cardH - 52) / 2]
        g.appendChild(bl)
        stops.Push({ x: bx, y: y, w: 118, h: cardH, bg: bgB, baseColor: "0xFFFFFF1A", action: b.action, data: b.data })
        bx = bx + 130
    end for
    usPushLine(stops, cardH)
end sub

sub rebuildLines()
    if m.mode = "guide" and m.makeForm = invalid
        ' the guide's grid is its own rendering path
        ' (the gd* section), not the line/stop list
        gdBuildView()
        return
    end if
    if m.mode = "calendar"
        ' the calendar's cinema surface is its own
        ' rendering path (the cal* section), not the
        ' line/stop list
        calRender()
        return
    end if
    if m.gdChrome then gdSetChrome(false)
    if m.calChrome then calSetChrome(false)
    usBeginLines()
    if m.mode = "guide"
        renderGuide()
    else if m.mode = "watchlist"
        renderWatchlist()
    else if m.mode = "watching"
        renderWatching()
    else if m.mode = "notifications"
        renderNotifications()
    else if m.mode = "ratings"
        renderRatings()
    end if
    if m.lineIdx >= m.lines.Count() then m.lineIdx = m.lines.Count() - 1
    if m.lineIdx < 0 then m.lineIdx = 0
    applyFocus()
end sub

sub applyFocus()
    ' keep the focus on a line that has stops
    guard = 0
    while m.lines.Count() > 0 and m.lines[m.lineIdx].stops.Count() = 0 and guard < 200
        if m.lineIdx < m.lines.Count() - 1 then m.lineIdx = m.lineIdx + 1 else m.lineIdx = 0
        guard = guard + 1
    end while
    for li = 0 to m.lines.Count() - 1
        line = m.lines[li]
        for si = 0 to line.stops.Count() - 1
            stp = line.stops[si]
            if li = m.lineIdx and si = m.stopIdx
                stp.bg.color = "0xFFFFFF40"
            else
                stp.bg.color = stp.baseColor
            end if
        end for
    end for
    if m.lines.Count() = 0 then return
    line = m.lines[m.lineIdx]
    if line.y - m.scrollY < 0 then m.scrollY = line.y
    if line.y + line.h - m.scrollY > 920 then m.scrollY = line.y + line.h - 920
    if m.scrollY < 0 then m.scrollY = 0
    m.rowsGroup.translation = [0, -m.scrollY]
end sub

' ------------------------------------------------------------ modal

sub openModal(spec as object)
    m.modal = spec
    m.modal.idx = 0
    renderModal()
    m.modalGroup.visible = true
end sub

sub closeModal()
    m.modal = invalid
    m.modalGroup.visible = false
end sub

sub renderModal()
    if m.modal = invalid then return
    while m.modalContent.getChildCount() > 0
        m.modalContent.removeChild(m.modalContent.getChild(0))
    end while
    t = usMkLabel(m.modal.title, "font:LargeBoldSystemFont", "0xFFFFFFFF", 820, 36)
    t.translation = [40, 30]
    m.modalContent.appendChild(t)
    yy = 78
    for each lineText in m.modal.bodyLines
        l = usMkLabel(lineText, "font:MediumSystemFont", "0xFFFFFFC8", 820, 28)
        l.translation = [40, yy]
        m.modalContent.appendChild(l)
        yy = yy + 32
    end for
    yy = 380
    for i = 0 to m.modal.stops.Count() - 1
        stp = m.modal.stops[i]
        base = "0xFFFFFF1A"
        if i = m.modal.idx then base = "0xFFFFFF40"
        bg = usMkRect(820, 52, base)
        bg.translation = [40, yy]
        m.modalContent.appendChild(bg)
        l = usMkLabel(stp.label, "font:MediumBoldSystemFont", "0xFFFFFFFF", 820, 52)
        l.horizAlign = "center"
        l.translation = [40, yy]
        m.modalContent.appendChild(l)
        yy = yy + 62
    end for
end sub

' ------------------------------------------------------------ keys

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if m.gdKbOpen
        ' the guide filter keyboard owns keys while open
        ' (the same contract as the Make-a-Channel one):
        ' back cancels, OK on Done commits, OK on Clear
        ' commits an empty query, everything else is
        ' swallowed and native focus walks
        if key = "back"
            closeGuideKeyboard(false)
            return true
        end if
        if key = "OK"
            if m.gdKbDoneBtn.hasFocus()
                closeGuideKeyboard(true)
                return true
            end if
            if m.gdKbClearBtn.hasFocus()
                clearGuideKeyboard()
                return true
            end if
        end if
        return true
    end if
    if m.makeKbOpen
        ' the Make-a-Channel keyboard owns keys while open
        ' (the Search screen's contract): back cancels,
        ' OK on Done / Cancel acts, everything else is
        ' swallowed and native focus walks
        if key = "back"
            closeMakeKeyboard(false)
            return true
        end if
        if key = "OK"
            if m.mkKbDoneBtn.hasFocus()
                closeMakeKeyboard(true)
                return true
            end if
            if m.mkKbCancelBtn.hasFocus()
                closeMakeKeyboard(false)
                return true
            end if
        end if
        return true
    end if
    if m.makeForm <> invalid and key = "back"
        ' Back leaves the Make-a-Channel form, like
        ' dismissing Android's dialog
        m.makeForm = invalid
        rebuildLines()
        return true
    end if
    if m.modal <> invalid
        if key = "up"
            if m.modal.idx > 0 then m.modal.idx = m.modal.idx - 1
            renderModal()
            return true
        end if
        if key = "down"
            if m.modal.idx < m.modal.stops.Count() - 1 then m.modal.idx = m.modal.idx + 1
            renderModal()
            return true
        end if
        if key = "OK"
            stp = m.modal.stops[m.modal.idx]
            activateModalStop(stp)
            return true
        end if
        if key = "back"
            closeModal()
            return true
        end if
        return true
    end if
    if m.mode = "calendar" and m.calChrome
        ' the calendar cinema has its own focus model
        ' (the cal* section); the modal above still
        ' owns its keys first
        return calOnKey(key)
    end if
    if m.mode = "guide" and m.makeForm = invalid and m.gdBuilt
        ' the guide grid has its own focus model (the
        ' gd* section); the line engine below serves
        ' the other modes and the Make-a-Channel form
        return gdOnKey(key)
    end if
    if m.lines.Count() = 0 then return false
    if key = "up"
        prev = m.lineIdx
        i = m.lineIdx - 1
        while i >= 0 and m.lines[i].stops.Count() = 0
            i = i - 1
        end while
        if i >= 0
            m.lineIdx = i
            if m.stopIdx >= m.lines[m.lineIdx].stops.Count() then m.stopIdx = m.lines[m.lineIdx].stops.Count() - 1
            applyFocus()
        end if
        return true
    end if
    if key = "down"
        i = m.lineIdx + 1
        while i < m.lines.Count() and m.lines[i].stops.Count() = 0
            i = i + 1
        end while
        if i < m.lines.Count()
            m.lineIdx = i
            if m.stopIdx >= m.lines[m.lineIdx].stops.Count() then m.stopIdx = m.lines[m.lineIdx].stops.Count() - 1
            applyFocus()
        end if
        return true
    end if
    if key = "left"
        if m.stopIdx > 0
            m.stopIdx = m.stopIdx - 1
            applyFocus()
            return true
        end if
        return false
    end if
    if key = "right"
        if m.lineIdx < m.lines.Count() and m.stopIdx < m.lines[m.lineIdx].stops.Count() - 1
            m.stopIdx = m.stopIdx + 1
            applyFocus()
            return true
        end if
        return false
    end if
    if key = "OK"
        line = m.lines[m.lineIdx]
        if m.stopIdx < line.stops.Count()
            activateStop(line.stops[m.stopIdx])
            return true
        end if
        return false
    end if
    return false
end function

sub activateModalStop(stp as object)
    if stp.action = "close"
        closeModal()
        return
    end if
    if m.mode = "calendar" then activateCalendarModalStop(stp)
end sub

' ------------------------------------------------------------ route emit

sub emitRoute(route as dynamic)
    ' a utRouteFor destination AA → the shell's
    ' navigateRequest shape (MainScene.onNavigateEvent).
    if route = invalid then return
    req = { destination: route.destination }
    if route.id <> "" then req.id = route.id
    if route.season >= 0 then req.season = route.season
    if route.episode > 0 then req.episode = route.episode
    if route.destination = "AlbumDetail" and route.track >= 0 then req.highlightTrackId = route.track
    if route.destination = "YouTubeChannel"
        req.title = route.name
        if route.video <> "" then req.focusVideoId = route.video
    end if
    if route.destination = "PersonDetail" and route.name <> "" then req.seedTitle = route.name
    if route.destination = "SearchQuery" then req.query = route.query
    if route.opensNotifySettings then req.section = "notifications"
    m.top.navigateRequest = req
end sub

sub activateStop(stp as object)
    a = stp.action
    if m.mode = "guide"
        activateGuideStop(stp)
    else if m.mode = "watchlist"
        activateWatchlistStop(stp)
    else if m.mode = "watching"
        activateWatchingStop(stp)
    else if m.mode = "notifications"
        activateNotifyStop(stp)
    else if m.mode = "ratings"
        activateRatingsStop(stp)
    end if
end sub

' ------------------------------------------------------------ guide

function guideStore() as object
    if m.g = invalid
        m.g = {
            catalog: invalid, homeItems: [], songs: [], playlistDetails: [],
            musicChannels: [], collections: [], saved: [], lineup: [],
            favorites: [], premieres: [], commercials: invalid,
            liveChannels: [], livePrograms: {},
            clock: { has: false, offsetMin: invalid },
            plQueue: []
        }
    end if
    return m.g
end function

sub onGuideResult(tag as string, outcome as string, data as dynamic)
    g = guideStore()
    ok = outcome = "success" and data <> invalid
    if tag = "gcat"
        if ok
            ' The decode moved to the UtilityBuildTask
            ' (see buildGuideChannels): the parsed body
            ' waits in pendingGuideCatalogData and the
            ' task decodes it, once. The clock / home
            ' extractions stay here — small walks of the
            ' same body, not catalog-sized work.
            m.pendingGuideCatalogData = data
            g.clock = utParseGuideClock(data)
            g.homeItems = utParseGuideHome(data)
        end if
    else if tag = "gprem"
        if ok
            parsed = utParsePremieres(data)
            if parsed <> invalid then g.premieres = parsed
        end if
    else if tag = "gsaved"
        if ok then g.saved = utParseSavedChannels(data)
    else if tag = "glineup"
        if ok then g.lineup = utParseLineup(data)
    else if tag = "gfav"
        if ok then g.favorites = utParseFavoritesList(data)
    else if tag = "gcoll"
        if ok then g.collections = utParseGuideCollections(data)
    else if tag = "gcomm"
        if ok then g.commercials = utParseCommercials(data)
    else if tag = "gmusic"
        if ok then g.musicChannels = utParseMusicChannels(data)
    else if tag = "gsongs"
        if ok then g.songs = muParseSongsPage(data).items
    else if tag = "gplaylists"
        if ok
            ' GuidePreload's candidates: your own
            ' playlists with more than 2 tracks, the
            ' first 8; a candidate whose id isn't an
            ' Int is dropped at the detail fetch, its
            ' slot already spent.
            pls = muParsePlaylists(data)
            cands = []
            for each p in pls.all
                if p.kind = "yours" and p.trackCount > 2 then cands.Push(p)
            end for
            queue = []
            for i = 0 to cands.Count() - 1
                if i >= 8 then exit for
                pid = utPrimInt(cands[i].idStr)
                if pid <> invalid then queue.Push(iplIntStr(pid))
            end for
            g.plQueue = queue
            if queue.Count() > 0
                fireApi("gpldetail", "get", "/api/player/playlists/" + queue[0], "")
            end if
        end if
    else if tag = "gpldetail"
        if ok
            det = muParsePlaylistDetail(data)
            if det <> invalid then g.playlistDetails.Push(det)
        end if
        if g.plQueue.Count() > 0 then g.plQueue.Shift()
        if g.plQueue.Count() > 0
            fireApi("gpldetail", "get", "/api/player/playlists/" + g.plQueue[0], "")
            return
        end if
    else if tag = "glive"
        if ok then g.liveChannels = utParseLiveChannels(data)
    else if tag = "gliveepg"
        if ok then g.livePrograms = utParseLivePrograms(data)
    else if tag = "gtune"
        ' the tune answer is consumed, never settled
        ' into the guide store: a session plays, an
        ' error (or a session-less 200) plays nothing
        pend = m.pendingTune
        m.pendingTune = invalid
        if ok and pend <> invalid
            sess = utParseTuneSession(data)
            if sess.ok
                ttl = pend.channel.name
                if pend.prog <> invalid then ttl = pend.prog.title
                m.top.playRequest = utGuideLivePlayable(pend.channel, ttl, utResolveServerPath(m.baseUrl, sess.playlistUrl))
            end if
        end if
    else if tag = "gfavput"
        ' fire-and-forget: the local apply already landed
    end if
    ' a moved window rebuilds once its premieres and
    ' live TV answers have all landed
    if m.guideShiftPending and (tag = "gprem" or tag = "glive" or tag = "gliveepg")
        othersPending = false
        for each t in ["gprem", "glive", "gliveepg"]
            if t <> tag and m.pending <> invalid and m.pending.DoesExist(t) then othersPending = true
        end for
        if not othersPending
            m.guideShiftPending = false
            buildGuideChannels()
        end if
    end if
    settle(tag)
end sub

' ------------------------------------------------------------ Make-a-Channel form
' (docs/pages/make-channel.md; Android's
' CreateChannelDialog as a full guide-mode form)

sub openMakeForm()
    g = guideStore()
    ' g.catalog holds the build task's summary (the decoded
    ' catalog stays on the task's thread)
    genreOptions = []
    ytOptions = []
    if g.catalog <> invalid
        genreOptions = g.catalog.genreOptions
        ytOptions = g.catalog.ytOptions
    end if
    m.makeForm = {
        name: "", kinds: ["movies", "tv"], genres: [], decades: [], yt: [],
        kids: false, order: "shuffle", error: "",
        genreOptions: genreOptions,
        ytOptions: ytOptions
    }
    m.makeSaving = false
    rebuildLines()
end sub

sub usAddMakeError(text as string)
    g = CreateObject("roSGNode", "Group")
    g.translation = [93, m.yCursor + 4]
    lbl = usMkLabel(text, "font:MediumSystemFont", "0xFFFBBF24", 1434, 30)
    g.appendChild(lbl)
    m.rowsGroup.appendChild(g)
    usPushLine([], 38)
end sub

sub mkChipLines(chips as object, perLine as integer)
    i = 0
    while i < chips.Count()
        slice = []
        for j = 0 to perLine - 1
            if i + j < chips.Count() then slice.Push(chips[i + j])
        end for
        usAddChips(slice)
        i = i + perLine
    end while
end sub

function mkInList(list as object, value as dynamic) as boolean
    for each v in list
        if v = value then return true
    end for
    return false
end function

sub renderMakeForm()
    f = m.makeForm
    usAddText("Make a channel", true)
    nameLabel = "Name: " + f.name
    if f.name = "" then nameLabel = "Name: Channel name"
    usAddChips([{ label: nameLabel, selected: false, action: "mkname", data: "" }])
    kindChips = []
    for each k in [{ key: "movies", label: "Movies" }, { key: "tv", label: "TV" }, { key: "youtube", label: "YouTube" }]
        kindChips.Push({ label: k.label, selected: mkInList(f.kinds, k.key), action: "mkkind", data: k.key })
    end for
    usAddChips(kindChips)
    if f.genreOptions.Count() > 0
        usAddSection("Genres")
        genreChips = []
        for each gn in f.genreOptions
            genreChips.Push({ label: gn, selected: mkInList(f.genres, gn), action: "mkgenre", data: gn })
        end for
        mkChipLines(genreChips, 4)
    end if
    usAddSection("Decades")
    decadeChips = []
    for each d in utMakeChannelDecades()
        decadeChips.Push({ label: iplIntStr(d), selected: mkInList(f.decades, d), action: "mkdecade", data: iplIntStr(d) })
    end for
    mkChipLines(decadeChips, 7)
    if mkInList(f.kinds, "youtube") and f.ytOptions.Count() > 0
        usAddSection("YouTube channels")
        ytChips = []
        for each cn in f.ytOptions
            ytChips.Push({ label: cn, selected: mkInList(f.yt, cn), action: "mkyt", data: cn })
        end for
        mkChipLines(ytChips, 3)
    end if
    kidsLabel = "Kids Only"
    if f.kids then kidsLabel = "✓ Kids Only"
    usAddChips([
        { label: kidsLabel, selected: f.kids, action: "mkkids", data: "" },
        { label: utMakeChannelOrderLabel(f.order), selected: false, action: "mkorder", data: "" }
    ])
    if f.error <> "" then usAddMakeError(f.error)
    createLabel = "Make Channel"
    if m.makeSaving then createLabel = "Saving…"
    usAddChips([
        { label: createLabel, selected: false, action: "mkcreate", data: "" },
        { label: "Cancel", selected: false, action: "mkcancel", data: "" }
    ])
end sub

sub doMakeCreate()
    if m.makeForm = invalid or m.makeSaving then return
    f = m.makeForm
    err = utMakeChannelValidate(f.name, f.kinds)
    if err <> ""
        f.error = err
        rebuildLines()
        return
    end if
    spec = utMakeChannelSpec(f.name, f.kinds, f.genres, f.decades, f.yt, f.kids, f.order)
    m.makeSentSpec = spec
    m.makeSaving = true
    f.error = ""
    fireApi("gmake", "post", "/api/player/guide/channels", utMakeChannelBody(spec))
    rebuildLines()
end sub

function mkTextBox() as dynamic
    if m.mkKb = invalid then return invalid
    tbox = m.mkKb.textEditBox
    if tbox = invalid then tbox = m.mkKb.findNode("textEditBox")
    return tbox
end function

sub openMakeKeyboard()
    if m.makeForm = invalid then return
    m.makeKbOpen = true
    m.makeKbSnapshot = m.makeForm.name
    m.mkKbGroup.visible = true
    tbox = mkTextBox()
    if tbox <> invalid
        tbox.text = m.makeForm.name
        tbox.hintText = "Channel name"
    end if
    if m.mkKb <> invalid then m.mkKb.setFocus(true)
end sub

sub closeMakeKeyboard(commit as boolean)
    if commit
        tbox = mkTextBox()
        if tbox <> invalid then m.makeForm.name = tbox.text
    else
        m.makeForm.name = m.makeKbSnapshot
    end if
    m.makeKbOpen = false
    m.mkKbGroup.visible = false
    m.top.setFocus(true)
    rebuildLines()
end sub

sub refetchGuideWindow()
    ' GuideScreen's LaunchedEffect(windowStartSec):
    ' when the browse window moves, premieres and
    ' live TV are asked again for the new window; the
    ' showing guide stays up until they land (the
    ' rebuild fires from onGuideResult).
    m.guideShiftPending = true
    ns = nowSec()
    winStart = utGuideWindowStartSec(ns, m.guideOffsetHours)
    fireApi("gprem", "get", "/api/player/guide/premieres", "")
    fireApi("glive", "get", "/api/live/channels", "")
    fireApi("gliveepg", "get", "/api/live/programs?start=" + vxLongToStr(winStart) + "&end=" + vxLongToStr(utGuideWindowEndSec(winStart)), "")
end sub

' buildGuideChannels is the request entry: the build runs
' on a UtilityBuildTask, not this thread — the decode +
' raw-channel build + scheduling walk the whole catalog,
' the same work that blew the render-thread watchdog on
' Home (Dec 11 2026). Requests that land while a build is
' running coalesce into one follow-up build.
sub buildGuideChannels()
    if m.buildTask <> invalid
        m.guideBuildDirty = true
        return
    end if
    startGuideBuild()
end sub

sub startGuideBuild()
    g = guideStore()
    if g.catalog = invalid and m.pendingGuideCatalogData = invalid
        m.guideChannels = []
        return
    end if
    task = m.guideTask
    if task = invalid
        task = CreateObject("roSGNode", "UtilityBuildTask")
        if task = invalid
            ' No task, no guide: fall back to the old inline
            ' build rather than sit on the loading state.
            buildGuideChannelsInline()
            return
        end if
        m.top.appendChild(task)
        task.observeField("done", "onGuideBuildDone")
        task.observeField("partialDone", "onGuidePartial")
        task.observeField("tuneResult", "onGuideTuneResult")
        task.mode = "guide"
    end if
    task.base = m.baseUrl
    ' the raw catalog crosses only when it changed; the task
    ' keeps the decoded one between builds
    if m.pendingGuideCatalogData <> invalid then task.catalogData = m.pendingGuideCatalogData
    task.homeItems = g.homeItems
    task.songs = g.songs
    task.playlistDetails = g.playlistDetails
    task.musicChannels = g.musicChannels
    task.collections = g.collections
    task.saved = g.saved
    task.lineup = g.lineup
    task.premieres = g.premieres
    task.commercials = g.commercials
    task.liveChannels = g.liveChannels
    task.livePrograms = g.livePrograms
    task.clock = g.clock
    task.offsetHours = m.guideOffsetHours
    m.pendingGuideCatalogData = invalid
    m.buildTask = task
    m.guideBuildDirty = false
    if m.guideTask = invalid
        m.guideTask = task
        task.control = "RUN"
    else
        task.request = true
    end if
end sub

' The first screenful of channels, while the rest schedule: shown
' only on the first build (a window shift keeps the full lineup it
' has until its rebuild lands, so focus never jumps).
sub onGuidePartial(event as object)
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid or not rkSameNode(task, m.buildTask) then return
    if m.revoked or m.guideChannels.Count() > 0 then return
    g = guideStore()
    sum = task.catalogSummary
    if sum <> invalid and sum.DoesExist("genreOptions") then g.catalog = sum
    m.guideChannels = task.guideChannels
    ' the long-lived task's field would keep its own copy forever
    task.guideChannels = []
    m.guideWinStart = task.guideWinStart
    m.guideWinEnd = task.guideWinEnd
    m.metaLabel.text = utFormatDayLabel(utGuideDayKey(task.guideDayStartMs, g.clock.offsetMin)) + " · " + fmtClockSec(m.guideWinStart) + " - " + fmtClockSec(m.guideWinEnd)
    m.gdPick = invalid
    if m.loaded then rebuildLines()
end sub

sub onGuideBuildDone(event as object)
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
    if m.revoked then return
    g = guideStore()
    sum = task.catalogSummary
    if sum <> invalid and sum.DoesExist("genreOptions") then g.catalog = sum
    m.guideChannels = []
    m.guideChannels = task.guideChannels
    task.guideChannels = []
    m.guideWinStart = task.guideWinStart
    m.guideWinEnd = task.guideWinEnd
    m.metaLabel.text = utFormatDayLabel(utGuideDayKey(task.guideDayStartMs, g.clock.offsetMin)) + " · " + fmtClockSec(m.guideWinStart) + " - " + fmtClockSec(m.guideWinEnd)
    ' a fresh lineup replaces the channel objects: a
    ' pick into the old ones is dropped (focus restores
    ' by key where the cell still exists)
    m.gdPick = invalid
    if m.loaded then rebuildLines()
    if m.guideBuildDirty then buildGuideChannels()
end sub

' The pre-task build, kept as the no-task fallback.
sub buildGuideChannelsInline()
    g = guideStore()
    if m.pendingGuideCatalogData <> invalid
        g.catalog = hmDecodeCatalog(m.pendingGuideCatalogData)
        m.pendingGuideCatalogData = invalid
    end if
    if g.catalog = invalid
        m.guideChannels = []
        return
    end if
    if not g.catalog.DoesExist("genreOptions")
        ' the inline build keeps the whole catalog: give it the
        ' summary's fields so the Make-a-Channel form reads it
        g.catalog.genreOptions = utMakeChannelGenres(g.catalog)
        g.catalog.ytOptions = utMakeChannelYoutubeChannels(g.catalog)
    end if
    ns = nowSec()
    offMin = g.clock.offsetMin
    dayStartMs = utGuideDayStartMs(ns * 1000&, offMin)
    m.guideRaw = utBuildRawChannels(g.catalog, g.homeItems, g.songs, g.playlistDetails, g.musicChannels, g.collections, g.saved, m.baseUrl, ns * 1000&)
    winStart = utGuideWindowStartSec(ns, m.guideOffsetHours)
    winEnd = utGuideWindowEndSec(winStart)
    chans = utFinishChannels(m.guideRaw, g.lineup, g.premieres, g.commercials, winStart, winEnd, offMin, m.baseUrl)
    live = utBuildLiveChannels(g.liveChannels, g.livePrograms, winStart, winEnd, m.baseUrl)
    all = []
    for each c in live
        all.Push(c)
    end for
    for each c in chans
        all.Push(c)
    end for
    m.guideChannels = all
    m.guideWinStart = winStart
    m.guideWinEnd = winEnd
    m.metaLabel.text = utFormatDayLabel(utGuideDayKey(dayStartMs, offMin)) + " · " + fmtClockSec(winStart) + " - " + fmtClockSec(winEnd)
    m.gdPick = invalid
    if m.loaded then rebuildLines()
end sub

sub renderGuide()
    if m.makeForm <> invalid
        renderMakeForm()
        return
    end if
    chips = []
    for each f in [{ key: "all", label: "All" }, { key: "favorites", label: "Favorites" }, { key: "video", label: "Video" }, { key: "music", label: "Music" }, { key: "kids", label: "Kids" }]
        chips.Push({ label: f.label, selected: m.guideFilter = f.key, action: "gfilter", data: f.key })
    end for
    chips.Push({ label: "Earlier", selected: false, action: "gearlier", data: "" })
    chips.Push({ label: "Later", selected: false, action: "glater", data: "" })
    chips.Push({ label: "Make a Channel", selected: false, action: "gmake", data: "" })
    usAddChips(chips)
    g = guideStore()
    if g.catalog = invalid
        if m.buildTask <> invalid or m.pendingGuideCatalogData <> invalid
            usAddText("Loading the guide.", true)
        else
            usAddText("Couldn't load the guide.", true)
        end if
        return
    end if
    ns = nowSec()
    result = utGuideSections(m.guideChannels, m.guideFilter, g.favorites, "")
    if result.sections.Count() = 0
        usAddText("No channels match.", false)
        return
    end if
    favSet = {}
    for each fid in g.favorites
        favSet[fid] = true
    end for
    for each section in result.sections
        usAddSection(section.label)
        for each ch in section.channels
            cur = utGuideCurrentProgram(ch, ns)
            nxt = utGuideNextProgram(ch, ns)
            line1 = ""
            line2 = ""
            art = ""
            if ch.mosaic.Count() > 0 then art = ch.mosaic[0]
            if cur <> invalid
                line1 = "Now: " + utGuideProgramLabel(cur) + " · " + fmtClockSec(cur.startSec) + " - " + fmtClockSec(cur.endSec)
                if art = "" then art = cur.artworkUrl
            else
                line1 = "Nothing on in this window"
            end if
            if nxt <> invalid then line2 = "Next: " + utGuideProgramLabel(nxt) + " · " + fmtClockSec(nxt.startSec)
            buttons = []
            starLabel = "☆"
            if favSet.DoesExist(ch.id) then starLabel = "★"
            buttons.Push({ label: starLabel, action: "gstar", data: ch })
            if cur <> invalid and cur.detailId >= 0 and (cur.itemType = "movie" or cur.itemType = "episode" or cur.itemType = "track")
                buttons.Push({ label: "Details", action: "gdetails", data: cur })
            end if
            usAddCard({
                art: art, title: iplIntStr(ch.number) + "  " + ch.name,
                line1: line1, line2: line2,
                mainAction: "gwatch", mainData: ch, buttons: buttons
            })
        end for
    end for
end sub

sub activateGuideStop(stp as object)
    a = stp.action
    if a = "gfilter"
        m.guideFilter = stp.data
        rebuildLines()
    else if a = "gearlier"
        if m.guideOffsetHours > -24
            m.guideOffsetHours = m.guideOffsetHours - 2
            refetchGuideWindow()
        end if
    else if a = "glater"
        if m.guideOffsetHours < 24
            m.guideOffsetHours = m.guideOffsetHours + 2
            refetchGuideWindow()
        end if
    else if a = "gmake"
        openMakeForm()
    else if a = "mkname"
        openMakeKeyboard()
    else if a = "mkkind"
        m.makeForm.kinds = utToggleString(m.makeForm.kinds, stp.data)
        rebuildLines()
    else if a = "mkgenre"
        m.makeForm.genres = utToggleString(m.makeForm.genres, stp.data)
        rebuildLines()
    else if a = "mkdecade"
        m.makeForm.decades = utToggleInt(m.makeForm.decades, val(stp.data))
        rebuildLines()
    else if a = "mkyt"
        m.makeForm.yt = utToggleString(m.makeForm.yt, stp.data)
        rebuildLines()
    else if a = "mkkids"
        m.makeForm.kids = not m.makeForm.kids
        rebuildLines()
    else if a = "mkorder"
        m.makeForm.order = utMakeChannelOrderNext(m.makeForm.order)
        rebuildLines()
    else if a = "mkcreate"
        doMakeCreate()
    else if a = "mkcancel"
        m.makeForm = invalid
        rebuildLines()
    else if a = "gstar"
        ch = stp.data
        g = guideStore()
        favs = []
        found = false
        for each fid in g.favorites
            if fid = ch.id then found = true else favs.Push(fid)
        end for
        if not found then favs.Push(ch.id)
        g.favorites = favs
        fireApi("gfavput", "put", "/api/player/guide/favorites", utFavoritesPutBody(favs))
        buildGuideChannels()
    else if a = "gwatch"
        ' tuneInChannel lives in gdTuneChannel (the
        ' grid's tune path) — one implementation
        gdTuneChannel(stp.data, invalid)
    else if a = "gdetails"
        cur = stp.data
        if cur.itemType = "movie"
            m.top.navigateRequest = { destination: "MovieDetail", id: iplIntStr(cur.detailId) }
        else if cur.itemType = "track"
            m.top.navigateRequest = { destination: "AlbumDetail", id: iplIntStr(cur.detailId) }
        else
            m.top.navigateRequest = { destination: "ShowDetail", id: iplIntStr(cur.detailId) }
        end if
    end if
end sub

' ------------------------------------------------------------ guide grid
' The guide's own rendering path (GuideScreen.kt's
' time grid): real focusable groups in two zones —
' "chrome" (the pinned header furniture, preview
' panel and time-browse bar, in screen coordinates)
' and "grid" (section rows in a scrolling column, in
' content coordinates: x is the pinned column plus
' time at 7.2px/min, y is the column offset). One
' shared horizontal offset scrolls the ruler strip
' and every row's programme area in lockstep; the
' channel column and section bands never move
' sideways. Focus is real (setFocus on the target
' group) and painted the Android way: cells and pills
' get a white ring + wash, channel headers a 6px ring
' + 1.028 lift. The picked programme is a selection
' state independent of focus.
' DIVERGENCE (marked): section captions and the
' ruler's CHANNELS caption draw without Android's
' letterSpacing (SceneGraph labels have none).

sub gdSetChrome(on as boolean)
    m.gdChrome = on
    if m.guideGroup <> invalid then m.guideGroup.visible = on
    if on
        if m.headerGroup <> invalid then m.headerGroup.visible = false
        if m.clockGroup <> invalid then m.clockGroup.visible = false
        m.rowsClip.visible = false
    else
        if m.headerGroup <> invalid then m.headerGroup.visible = true
        if m.clockGroup <> invalid then m.clockGroup.visible = true
        if m.loaded then m.rowsClip.visible = true
    end if
end sub

sub gdShowLoad(on as boolean)
    if m.gdLoadGroup <> invalid then m.gdLoadGroup.visible = on
end sub

sub gdClearGroup(grp as object)
    if grp = invalid then return
    while grp.getChildCount() > 0
        grp.removeChild(grp.getChild(0))
    end while
end sub

sub gdShowMessage(text as string, y as integer)
    gdClearGroup(m.gdMsgGroup)
    if text = "" then return
    lbl = uiLabel(text, 32, y, 1400, 34, 13, "medium", m.theme.text_secondary, "left")
    m.gdMsgGroup.appendChild(lbl)
end sub

function gdClockText() as string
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
    return iplIntStr(h12) + ":" + ms + " " + ap
end function

' a single-line label with Android's ellipsis (uiLabel
' clips instead): wrap + maxLines 1 + ellipsize
function gdTextLabel(text as string, x as integer, y as integer, w as integer, h as integer, sp as float, weight as string, color as string) as object
    lbl = CreateObject("roSGNode", "Label")
    lbl.font = uiFont(sp, weight)
    lbl.text = text
    lbl.translation = [x, y]
    lbl.width = w
    lbl.height = h
    lbl.color = color
    lbl.horizAlign = "left"
    lbl.vertAlign = "top"
    lbl.wrap = true
    lbl.maxLines = 1
    lbl.ellipsizeOnBoundary = true
    return lbl
end function

' a wrapping label (the channel name: 2 lines at a
' 13sp line height, ellipsized)
function gdWrapLabel(text as string, x as integer, y as integer, w as integer, sp as float, weight as string, color as string, maxLines as integer, lineSp as float) as object
    lbl = CreateObject("roSGNode", "Label")
    lbl.font = uiFont(sp, weight)
    lbl.text = text
    lbl.translation = [x, y]
    lbl.width = w
    lbl.height = int(lineSp * 2 * maxLines + 0.5)
    lbl.color = color
    lbl.horizAlign = "left"
    lbl.vertAlign = "top"
    lbl.wrap = true
    lbl.maxLines = maxLines
    ls = int((lineSp - sp * 1.17) * 2 + 0.5)
    if ls < 0 then ls = 0
    lbl.lineSpacing = ls
    lbl.ellipsizeOnBoundary = true
    return lbl
end function

' a focusable shell: a group carrying the focus wash
' and ring above whatever the caller draws into it
' (the caller inserts fill/content at index 0, 1, ...
' so wash and ring stay on top). ringT: 3 for cells
' and pills (Android's 1.75dp ring as uiRing
' quantizes it), 6 for channel headers (the 3dp
' ArtRing).
function gdShell(parent as object, x as integer, y as integer, w as integer, h as integer, radius as integer, ringT as integer) as object
    g = uiGroup(x, y)
    wash = uiRound(0, 0, w, h, radius, "0xFFFFFF1A")
    wash.visible = false
    g.appendChild(wash)
    ring = uiRing(0, 0, w, h, radius, ringT, "0xFFFFFFE0")
    ring.visible = false
    g.appendChild(ring)
    parent.appendChild(g)
    return { group: g, wash: wash, ring: ring }
end function

sub gdReg(list as object, shell as object, key as string, kind as string, zone as string, x as integer, y as integer, w as integer, h as integer, data as dynamic)
    list.Push({
        node: shell.group, wash: shell.wash, ring: shell.ring,
        key: key, kind: kind, zone: zone,
        x: x, y: y, w: w, h: h, cx: x + w / 2.0, cy: y + h / 2.0,
        data: data, fill: invalid, border: invalid, bar: invalid, titleLbl: invalid
    })
end sub

function gdFindKey(list as object, key as string) as dynamic
    for each d in list
        if d.key = key then return d
    end for
    return invalid
end function

sub gdTint(node as object, color as string)
    if node = invalid then return
    if node.subtype() = "Rectangle" then node.color = color else uiTint(node, color)
end sub

sub gdPaintFocus(desc as dynamic, on as boolean)
    if desc = invalid then return
    desc.wash.visible = on
    desc.ring.visible = on
    if desc.kind = "header" or desc.kind = "card"
        if on then desc.node.scale = [1.028, 1.028] else desc.node.scale = [1.0, 1.0]
    end if
end sub

sub gdSetFocus(desc as dynamic, grab as boolean)
    if desc = invalid then return
    if m.gdFocus <> invalid and m.gdFocus.key <> desc.key then gdPaintFocus(m.gdFocus, false)
    m.gdFocus = desc
    m.gdFocusKey = desc.key
    gdPaintFocus(desc, true)
    if desc.zone = "grid" then gdScrollToFocus(desc)
    if grab then desc.node.setFocus(true)
end sub

sub gdScrollToFocus(desc as object)
    clipH = 1080 - m.gdGridTop
    vs = m.gdVScroll
    if desc.y < vs then vs = desc.y
    if desc.y + desc.h > vs + clipH then vs = desc.y + desc.h - clipH
    maxVs = m.gdContentH - clipH
    if maxVs < 0 then maxVs = 0
    if vs > maxVs then vs = maxVs
    if vs < 0 then vs = 0
    if vs <> m.gdVScroll
        m.gdVScroll = vs
        m.gdColumnGroup.translation = [0, m.gdGridTop - vs]
    end if
    if m.guideViewMode = "grid" then gdEnsureRows(m.gdVScroll)
    if desc.kind = "cell"
        hs = m.gdHScroll
        if desc.x - hs < 256 then hs = desc.x - 256
        if desc.x + desc.w - hs > 1920 then hs = desc.x + desc.w - 1920
        if hs > 64 then hs = 64
        if hs < 0 then hs = 0
        if hs <> m.gdHScroll then gdApplyHScroll(hs)
    end if
end sub

sub gdApplyHScroll(hs as integer)
    m.gdHScroll = hs
    for each pg in m.gdProgGroups
        pg.translation = [256 - hs, 0]
    end for
    if m.gdRulerStrip <> invalid then m.gdRulerStrip.translation = [256 - hs, 0]
end sub

' directional search over one zone's focusables:
' nearest centre on the pressed axis wins, the
' off-axis distance breaks ties; sideways moves stay
' inside the row band
function gdFindDir(list as object, cur as object, dir as string) as dynamic
    best = invalid
    bestP = 0.0
    bestS = 0.0
    for each d in list
        if d.key <> cur.key
            dx = d.cx - cur.cx
            dy = d.cy - cur.cy
            p = -1.0
            s = 0.0
            if dir = "right" and dx > 1.0 and abs(dy) < 70.0
                p = dx
                s = abs(dy)
            else if dir = "left" and dx < -1.0 and abs(dy) < 70.0
                p = -dx
                s = abs(dy)
            else if dir = "down" and dy > 1.0
                p = dy
                s = abs(dx)
            else if dir = "up" and dy < -1.0
                p = -dy
                s = abs(dx)
            end if
            if p >= 0.0
                if best = invalid or p < bestP - 0.5 or (abs(p - bestP) <= 0.5 and s < bestS)
                    best = d
                    bestP = p
                    bestS = s
                end if
            end if
        end if
    end for
    return best
end function

' entering the grid from the furniture above it lands
' on a channel header, never a programme cell: the
' topmost visible row's header (grid) or card (on now)
function gdGridEntry() as dynamic
    best = invalid
    for each d in m.gdFocusables
        if d.y + d.h > m.gdVScroll
            if best = invalid or d.y < best.y - 0.5 or (abs(d.y - best.y) <= 0.5 and d.kind = "header" and best.kind <> "header")
                best = d
            end if
        end if
    end for
    return best
end function

' leaving the grid upwards lands on the furniture's
' bottom row, nearest the column the user came from
function gdChromeBottom(cx as float) as dynamic
    best = invalid
    bestCy = -1.0
    bestDx = 0.0
    for each d in m.gdChromeF
        if d.cy > bestCy + 0.5 or (abs(d.cy - bestCy) <= 0.5 and (best = invalid or abs(d.cx - cx) < bestDx))
            best = d
            bestCy = d.cy
            bestDx = abs(d.cx - cx)
        end if
    end for
    return best
end function

sub gdRestoreFocus()
    target = invalid
    if m.gdFocusKey <> ""
        target = gdFindKey(m.gdChromeF, m.gdFocusKey)
        if target = invalid then target = gdFindKey(m.gdFocusables, m.gdFocusKey)
    end if
    if target = invalid then target = gdGridEntry()
    if target = invalid and m.gdChromeF.Count() > 0 then target = m.gdChromeF[0]
    if target <> invalid then gdSetFocus(target, true)
end sub

function gdOnKey(key as string) as boolean
    if key = "back"
        if m.gdPick <> invalid
            gdClearPick()
            return true
        end if
        return false
    end if
    cur = m.gdFocus
    if cur = invalid
        entry = gdGridEntry()
        if entry <> invalid then gdSetFocus(entry, true)
        return true
    end if
    if key = "OK"
        gdActivate(cur)
        return true
    end if
    if key = "left" or key = "right" or key = "up" or key = "down"
        list = m.gdChromeF
        if cur.zone = "grid" then list = m.gdFocusables
        nxt = invalid
        if key = "left" and cur.kind = "cell"
            ' spec §2.1: Left from a row's first programme
            ' cell reaches the channel header — the pure
            ' nearest-centre search would land on the star
            ' (nearer centre, same band), so a first cell
            ' targets its row's header explicitly. The star
            ' stays a stop from every other direction.
            isFirst = true
            for each d in m.gdFocusables
                if d.kind = "cell" and d.y = cur.y and d.x < cur.x - 0.5 then isFirst = false
            end for
            if isFirst
                for each d in m.gdFocusables
                    if d.kind = "header" and d.y = cur.y then nxt = d
                end for
            end if
        end if
        if nxt = invalid then nxt = gdFindDir(list, cur, key)
        if nxt <> invalid
            gdSetFocus(nxt, true)
            return true
        end if
        if key = "down" and cur.zone = "chrome"
            entry = gdGridEntry()
            if entry <> invalid
                gdSetFocus(entry, true)
                return true
            end if
        end if
        if key = "up" and cur.zone = "grid"
            bottom = gdChromeBottom(cur.cx)
            if bottom <> invalid
                gdSetFocus(bottom, true)
                return true
            end if
        end if
        if key = "left" or key = "right" then return false
        return true
    end if
    return false
end function

sub gdActivate(desc as object)
    k = desc.kind
    if k = "filterpill"
        openGuideKeyboard()
    else if k = "makepill"
        openMakeForm()
    else if k = "toggle"
        if m.guideViewMode <> desc.data
            m.guideViewMode = desc.data
            gdBuildView()
        end if
    else if k = "chip"
        if m.guideFilter <> desc.data
            m.guideFilter = desc.data
            gdBuildView()
        end if
    else if k = "browse"
        if desc.data = "earlier"
            if m.guideOffsetHours > -24
                m.guideOffsetHours = m.guideOffsetHours - 2
                refetchGuideWindow()
            end if
        else if desc.data = "later"
            if m.guideOffsetHours < 24
                m.guideOffsetHours = m.guideOffsetHours + 2
                refetchGuideWindow()
            end if
        else if desc.data = "now"
            if m.guideOffsetHours <> 0
                m.guideOffsetHours = 0
                refetchGuideWindow()
            end if
        end if
    else if k = "header" or k = "cardplay"
        gdTuneChannel(desc.data, invalid)
    else if k = "star"
        gdToggleFavorite(desc.data)
    else if k = "cell" or k = "card"
        gdPickProgram(desc.data.ch, desc.data.prog, desc.key)
    else if k = "pvTune"
        if m.gdPick <> invalid
            ch = m.gdPick.ch
            prog = m.gdPick.prog
            gdClearPick()
            gdTuneChannel(ch, prog)
        end if
    else if k = "pvDetails"
        if m.gdPick <> invalid then gdRouteDetails(m.gdPick.prog)
    else if k = "pvClose"
        gdClearPick()
    end if
end sub

' tuneInChannel (GuideScreen.kt): live TV tunes
' first and plays only what the tune answer carries;
' music plays its pool queue rotated to the picked
' (or current) track; video plays the picked (or
' current) programme — at its live offset when it is
' on now, from the top otherwise — with the channel's
' following programmes as the queue. prog = invalid
' is the channel-header form: the current programme,
' falling back to the window's first.
sub onGuideTuneResult(event as object)
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid or not rkSameNode(task, m.guideTask) then return
    res = task.tuneResult
    if res = invalid or not res.DoesExist("seq") or res.seq <> m.tuneSeq then return
    playables = res.playables
    if playables = invalid or playables.Count() = 0 then return
    rest = []
    for i = 1 to playables.Count() - 1
        rest.Push(playables[i])
    end for
    m.top.playRequest = muPlayRequest(playables[0], rest, "watch")
end sub

sub gdTuneChannel(ch as object, prog as dynamic)
    ns = nowSec()
    cur = prog
    if cur = invalid
        cur = utGuideCurrentProgram(ch, ns)
        if cur = invalid and ch.programs.Count() > 0 then cur = ch.programs[0]
    end if
    if ch.liveTvChannelId <> ""
        m.pendingTune = { channel: ch, prog: cur }
        fireApi("gtune", "post", "/api/live/tune/" + ch.liveTvChannelId, "{}")
        return
    end if
    if cur = invalid then return
    if ch.isMusic and ch.musicPool.Count() = 0 and ch.DoesExist("musicPoolCount") and m.guideTask <> invalid
        ' the pool stays on the guide task: ask it for the queue
        m.tuneSeq = m.tuneSeq + 1
        m.guideTask.tuneRequest = {
            seq: m.tuneSeq, base: m.baseUrl, itemId: cur.itemId,
            channel: { id: ch.id, number: ch.number, name: ch.name }
        }
        return
    end if
    if ch.isMusic and ch.musicPool.Count() > 0
        playables = utGuideMusicPlayables(m.baseUrl, ch, cur.itemId)
        if playables.Count() = 0 then return
        rest = []
        for i = 1 to playables.Count() - 1
            rest.Push(playables[i])
        end for
        m.top.playRequest = muPlayRequest(playables[0], rest, "watch")
    else
        hand = utGuideVideoHandOff(m.baseUrl, ch, cur, ns)
        m.top.playRequest = muPlayRequest(hand.primary, hand.queue, "watch")
    end if
end sub

sub gdToggleFavorite(ch as object)
    g = guideStore()
    favs = []
    found = false
    for each fid in g.favorites
        if fid = ch.id then found = true else favs.Push(fid)
    end for
    if not found then favs.Push(ch.id)
    g.favorites = favs
    fireApi("gfavput", "put", "/api/player/guide/favorites", utFavoritesPutBody(favs))
    buildGuideChannels()
end sub

sub gdRouteDetails(prog as object)
    if prog.detailId < 0 then return
    if prog.itemType = "movie"
        m.top.navigateRequest = { destination: "MovieDetail", id: iplIntStr(prog.detailId) }
    else if prog.itemType = "track"
        m.top.navigateRequest = { destination: "AlbumDetail", id: iplIntStr(prog.detailId) }
    else if prog.itemType = "episode"
        m.top.navigateRequest = { destination: "ShowDetail", id: iplIntStr(prog.detailId) }
    end if
end sub

sub gdPickProgram(ch as object, prog as object, key as string)
    m.gdPick = { ch: ch, prog: prog }
    m.gdPickKey = key
    gdBuildView()
    tune = gdFindKey(m.gdChromeF, "pv:tune")
    if tune <> invalid then gdSetFocus(tune, true)
end sub

sub gdClearPick()
    m.gdPick = invalid
    gdBuildView()
    back = gdFindKey(m.gdFocusables, m.gdPickKey)
    if back <> invalid then gdSetFocus(back, true)
end sub

' ------------------------------------------------ guide filter search

function gdKbTextBox() as dynamic
    if m.gdKb = invalid then return invalid
    tbox = m.gdKb.textEditBox
    if tbox = invalid then tbox = m.gdKb.findNode("textEditBox")
    return tbox
end function

sub openGuideKeyboard()
    m.gdKbOpen = true
    m.gdKbSnapshot = m.guideQuery
    m.gdKbGroup.visible = true
    tbox = gdKbTextBox()
    if tbox <> invalid
        tbox.text = m.guideQuery
        tbox.hintText = "Channel name, show, number…"
    end if
    if m.gdKb <> invalid then m.gdKb.setFocus(true)
end sub

sub closeGuideKeyboard(commit as boolean)
    if commit
        tbox = gdKbTextBox()
        if tbox <> invalid then m.guideQuery = tbox.text
    else
        m.guideQuery = m.gdKbSnapshot
    end if
    m.gdKbOpen = false
    m.gdKbGroup.visible = false
    gdBuildView()
    pill = gdFindKey(m.gdChromeF, "filterpill")
    if pill <> invalid then gdSetFocus(pill, true)
end sub

sub clearGuideKeyboard()
    m.guideQuery = ""
    m.gdKbOpen = false
    m.gdKbGroup.visible = false
    gdBuildView()
    pill = gdFindKey(m.gdChromeF, "filterpill")
    if pill <> invalid then gdSetFocus(pill, true)
end sub

' ------------------------------------------------ view construction
' gdBuildView is the grid's one full render: header
' furniture, the preview panel when a programme is
' picked, the time-browse bar + ruler (grid mode),
' then the scrolling column of section bands and
' channel rows (grid) or On-now cards. It runs on
' data landings, filter / view / pick changes and
' window moves — never on the clock tick (gdTick
' repaints the moving parts in place).

sub gdBuildView()
    gdSetChrome(true)
    if m.gdBg <> invalid then m.gdBg.color = m.theme.bg
    gdClearGroup(m.gdMsgGroup)
    g = guideStore()
    if g.catalog = invalid
        gdClearGroup(m.gdHeadGroup)
        gdClearGroup(m.gdPanelGroup)
        gdClearGroup(m.gdBrowseGroup)
        gdClearGroup(m.gdRulerGroup)
        gdClearGroup(m.gdColumnGroup)
        m.gdFocusables = []
        m.gdChromeF = []
        m.gdProgGroups = []
        m.gdNeedles = []
        m.gdNowRows = []
        m.gdOnNowCards = []
        m.gdRulerStrip = invalid
        m.gdNowPill = invalid
        m.gdBuilt = false
        if m.buildTask <> invalid or m.pendingGuideCatalogData <> invalid
            gdShowLoad(true)
        else
            gdShowLoad(false)
            gdShowMessage("Couldn't load the guide.", 480)
        end if
        return
    end if
    gdShowLoad(false)
    result = utGuideSections(m.guideChannels, m.guideFilter, g.favorites, m.guideQuery)
    m.gdFocusables = []
    m.gdChromeF = []
    m.gdProgGroups = []
    m.gdNeedles = []
    m.gdNowRows = []
    m.gdOnNowCards = []
    m.gdRulerStrip = invalid
    m.gdNowPill = invalid
    m.gdClockLabel = invalid
    gdBuildHead(result)
    panelH = 0
    if m.gdPick <> invalid
        panelH = gdBuildPanel()
    else
        gdClearGroup(m.gdPanelGroup)
    end if
    y = 189 + panelH
    if m.guideViewMode = "grid"
        gdBuildBrowse(y)
        gdBuildRuler(y + 48)
        m.gdGridTop = y + 112
    else
        gdClearGroup(m.gdBrowseGroup)
        gdClearGroup(m.gdRulerGroup)
        m.gdGridTop = y + 16
    end if
    m.gdGridClip.clippingRect = [0, m.gdGridTop, 1920, 1080 - m.gdGridTop]
    gdBuildColumn(result)
    m.gdBuilt = true
    if not m.gdKbOpen and not m.makeKbOpen then gdRestoreFocus()
end sub

' the header block (GuideScreen's header Column):
' title + settled channel count, the Filter / Make
' Channel pills and the Grid / On-now toggle on the
' right, then the filter pill row
sub gdBuildHead(result as object)
    gdClearGroup(m.gdHeadGroup)
    th = m.theme
    ttl = uiLabel("Guide", 32, 16, 700, 58, 24, "extrabold", th.text_primary, "left")
    m.gdHeadGroup.appendChild(ttl)
    settled = m.guideChannels.Count() > 0 or m.buildTask = invalid
    countText = "Tuning in…"
    if settled then countText = iplIntStr(result.shownCount) + " of " + iplIntStr(m.guideChannels.Count()) + " channels"
    cnt = uiLabel(countText, 32, 78, 900, 30, 11, "medium", th.text_secondary, "left")
    m.gdHeadGroup.appendChild(cnt)
    ' the right cluster is laid out from the right
    ' edge (x = 1888) leftwards: toggle, Make, Filter
    filterText = "Filter"
    if m.guideQuery <> "" then filterText = "Filter: " + m.guideQuery
    filterW = uiTextWidth(filterText, 11, "bold") + 48
    if filterW > 480 then filterW = 480
    makeW = uiTextWidth("+ Make Channel", 11, "extrabold") + 48
    gridSegW = 12 + 28 + 8 + uiTextWidth("Grid", 11, "bold") + 16
    onSegW = 12 + 28 + 8 + uiTextWidth("On now", 11, "bold") + 16
    toggleW = 12 + gridSegW + onSegW
    toggleX = 1888 - toggleW
    makeX = toggleX - 16 - makeW
    filterX = makeX - 16 - filterW
    ' Filter pill (TV search: opens the filter keyboard)
    fShell = gdShell(m.gdHeadGroup, filterX, 36, filterW, 48, 24, 3)
    if m.guideQuery <> ""
        fFill = uiRound(0, 0, filterW, 48, 24, thAlpha(th.accent, "40"))
        fBorder = uiRing(0, 0, filterW, 48, 24, 2, th.accent_light)
    else
        fFill = uiRound(0, 0, filterW, 48, 24, "0xFFFFFF14")
        fBorder = uiRing(0, 0, filterW, 48, 24, 2, th.line)
    end if
    fShell.group.insertChild(fFill, 0)
    fShell.group.insertChild(fBorder, 1)
    fLbl = gdTextLabel(filterText, 24, 9, filterW - 48, 30, 11, "bold", th.text_primary)
    fShell.group.insertChild(fLbl, 2)
    gdReg(m.gdChromeF, fShell, "filterpill", "filterpill", "chrome", filterX, 36, filterW, 48, invalid)
    ' + Make Channel pill
    mkShell = gdShell(m.gdHeadGroup, makeX, 36, makeW, 48, 24, 3)
    mkFill = uiRound(0, 0, makeW, 48, 24, thAlpha(th.accent, "38"))
    mkShell.group.insertChild(mkFill, 0)
    mkBorder = uiRing(0, 0, makeW, 48, 24, 2, thAlpha(th.accent_light, "A6"))
    mkShell.group.insertChild(mkBorder, 1)
    mkLbl = gdTextLabel("+ Make Channel", 24, 9, makeW - 48, 30, 11, "extrabold", th.text_primary)
    mkShell.group.insertChild(mkLbl, 2)
    gdReg(m.gdChromeF, mkShell, "makepill", "makepill", "chrome", makeX, 36, makeW, 48, invalid)
    ' the view-mode toggle: a black-40% container with
    ' two segments, the active one Accent-filled
    tGroup = uiGroup(toggleX, 32)
    tGroup.appendChild(uiRound(0, 0, toggleW, 56, 28, "0x00000066"))
    m.gdHeadGroup.appendChild(tGroup)
    segX = [toggleX + 6, toggleX + 6 + gridSegW]
    segW = [gridSegW, onSegW]
    segIcon = ["grid_view", "view_list"]
    segText = ["Grid", "On now"]
    segMode = ["grid", "onnow"]
    for i = 0 to 1
        active = m.guideViewMode = segMode[i]
        sShell = gdShell(m.gdHeadGroup, segX[i], 38, segW[i], 44, 22, 3)
        tcol = th.text_soft
        if active
            sFill = uiRound(0, 0, segW[i], 44, 22, thAlpha(th.accent, "3D"))
            sShell.group.insertChild(sFill, 0)
            tcol = th.text_primary
        end if
        sIconNode = uiIcon(segIcon[i], 12, 8, 28, tcol)
        sShell.group.appendChild(sIconNode)
        sLbl = gdTextLabel(segText[i], 48, 7, segW[i] - 56, 30, 11, "bold", tcol)
        sShell.group.appendChild(sLbl)
        gdReg(m.gdChromeF, sShell, "toggle:" + segMode[i], "toggle", "chrome", segX[i], 38, segW[i], 44, segMode[i])
    end for
    ' the filter pill row
    chips = [{ key: "all", label: "All" }, { key: "favorites", label: "Favorites" }, { key: "video", label: "Video" }, { key: "music", label: "Music" }, { key: "kids", label: "Kids" }]
    cx = 32
    for each c in chips
        w = uiTextWidth(c.label, 12, "semibold") + 48
        cShell = gdShell(m.gdHeadGroup, cx, 125, w, 52, 26, 3)
        if m.guideFilter = c.key
            cFill = uiRound(0, 0, w, 52, 26, thAlpha(th.accent, "33"))
            cBorder = uiRing(0, 0, w, 52, 26, 2, thAlpha(th.accent, "99"))
            cCol = th.text_primary
        else
            cFill = uiRound(0, 0, w, 52, 26, "0xFFFFFF0D")
            cBorder = uiRing(0, 0, w, 52, 26, 2, th.line)
            cCol = th.text_soft
        end if
        cShell.group.insertChild(cFill, 0)
        cShell.group.insertChild(cBorder, 1)
        cLbl = gdTextLabel(c.label, 24, 11, w - 48, 30, 12, "semibold", cCol)
        cShell.group.insertChild(cLbl, 2)
        gdReg(m.gdChromeF, cShell, "chip:" + c.key, "chip", "chrome", cx, 125, w, 52, c.key)
        cx = cx + w + 12
    end for
end sub

' the time-browse bar (grid mode): Earlier / Now /
' Later pills stepping the window +-2h (clamped
' +-24h; the end pills dim and stop registering at
' the clamp), the live clock at the right edge
sub gdBuildBrowse(y as integer)
    gdClearGroup(m.gdBrowseGroup)
    th = m.theme
    items = [{ key: "browse:earlier", label: "‹ Earlier", data: "earlier" }, { key: "browse:now", label: "Now", data: "now" }, { key: "browse:later", label: "Later ›", data: "later" }]
    bx = 32
    for each it in items
        w = uiTextWidth(it.label, 11, "semibold") + 40
        disabled = (it.data = "earlier" and m.guideOffsetHours <= -24) or (it.data = "later" and m.guideOffsetHours >= 24)
        bShell = gdShell(m.gdBrowseGroup, bx, y, w, 40, 20, 3)
        if it.data = "now" and m.guideOffsetHours = 0
            bFill = uiRound(0, 0, w, 40, 20, thAlpha(th.accent, "3D"))
            bBorder = uiRing(0, 0, w, 40, 20, 2, th.accent)
        else
            bFill = uiRound(0, 0, w, 40, 20, "0xFFFFFF0F")
            bBorder = uiRing(0, 0, w, 40, 20, 2, th.line)
        end if
        bShell.group.insertChild(bFill, 0)
        bShell.group.insertChild(bBorder, 1)
        bLbl = gdTextLabel(it.label, 20, 5, w - 40, 30, 11, "semibold", th.text_primary)
        bShell.group.insertChild(bLbl, 2)
        if disabled
            bShell.group.opacity = 0.4
        else
            gdReg(m.gdChromeF, bShell, it.key, "browse", "chrome", bx, y, w, 40, it.data)
        end if
        bx = bx + w + 16
    end for
    clk = uiLabel(gdClockText(), 1400, y, 488, 40, 11, "bold", th.accent_light, "right")
    m.gdBrowseGroup.appendChild(clk)
    m.gdClockLabel = clk
end sub

' the time ruler (grid mode): a pinned CHANNELS cell
' over the channel column, then the 30-minute slot
' labels on the shared horizontal scroll, with the
' Accent now pill riding the strip when the real
' "now" is inside the window (the slot label it
' covers is suppressed, as on Android)
sub gdBuildRuler(y as integer)
    gdClearGroup(m.gdRulerGroup)
    th = m.theme
    m.gdRulerGroup.appendChild(uiRect(0, y, 1920, 64, "0xFFFFFF08"))
    m.gdRulerGroup.appendChild(uiRect(0, y, 1920, 2, th.line))
    m.gdRulerGroup.appendChild(uiRect(0, y + 62, 1920, 2, th.line))
    m.gdRulerGroup.appendChild(uiRect(0, y, 256, 64, th.panel_solid))
    m.gdRulerGroup.appendChild(uiRect(254, y, 2, 64, th.line))
    cap = uiLabel("CHANNELS", 20, y, 220, 64, 10, "bold", th.text_secondary, "left")
    m.gdRulerGroup.appendChild(cap)
    clipG = uiGroup(0, y)
    clipG.clippingRect = [256, 0, 1664, 64]
    m.gdRulerGroup.appendChild(clipG)
    strip = uiGroup(256 - m.gdHScroll, 0)
    clipG.appendChild(strip)
    m.gdRulerStrip = strip
    winStart = m.guideWinStart
    ns = nowSec()
    nowIn = ns >= winStart and ns < m.guideWinEnd
    nowX = -1
    pillX = 0
    pillW = 0
    if nowIn
        nowX = int((ns - winStart) * 0.12 + 0.5)
        pillW = uiTextWidth(gdClockText(), 10, "extrabold") + 28
        pillX = nowX - 56
        if pillX < 0 then pillX = 0
    end if
    slots = []
    for s = 0 to 7
        slotX = s * 216
        lbl = uiLabel(fmtClockSec(winStart + s * 1800&), slotX + 12, 0, 200, 64, 11, "medium", th.text_secondary, "left")
        if nowIn and slotX < pillX + pillW and pillX < slotX + 216 then lbl.visible = false
        strip.appendChild(lbl)
        slots.Push({ lbl: lbl, slotX: slotX })
    end for
    if nowIn
        pill = uiGroup(pillX, 16)
        pbg = uiRound(0, 0, pillW, 32, 16, th.accent)
        pill.appendChild(pbg)
        plbl = uiLabel(gdClockText(), 0, 0, pillW, 32, 10, "extrabold", th.on_accent, "center")
        pill.appendChild(plbl)
        strip.appendChild(pill)
        m.gdNowPill = { group: pill, label: plbl, bg: pbg, pillW: pillW, pillX: pillX, text: gdClockText(), slots: slots }
    end if
end sub

' the ruler pill's slot-label suppression for its
' current span: a slot label the pill overlaps hides,
' and un-hides when the pill moves or re-widths away
sub gdPillSuppress()
    pill = m.gdNowPill
    if pill = invalid then return
    for each sl in pill.slots
        overlapped = sl.slotX < pill.pillX + pill.pillW and pill.pillX < sl.slotX + 216
        sl.lbl.visible = not overlapped
    end for
end sub

' the scrolling column under the ruler: section
' bands and rows, translated by the vertical scroll;
' the kept scroll is clamped into the new content
sub gdBuildColumn(result as object)
    gdClearGroup(m.gdColumnGroup)
    gdClearGroup(m.gdMsgGroup)
    if result.sections.Count() = 0
        gdShowMessage("No channels match this filter.", m.gdGridTop + 40)
        m.gdContentH = 0
        m.gdColumnGroup.translation = [0, m.gdGridTop]
        return
    end if
    m.gdRowSpecs = invalid
    if m.guideViewMode = "grid"
        gdBuildGridRows(result)
    else
        gdBuildOnNowRows(result)
    end if
    clipH = 1080 - m.gdGridTop
    maxVs = m.gdContentH - clipH
    if maxVs < 0 then maxVs = 0
    if m.gdVScroll > maxVs then m.gdVScroll = maxVs
    if m.gdVScroll < 0 then m.gdVScroll = 0
    m.gdColumnGroup.translation = [0, m.gdGridTop - m.gdVScroll]
    if m.guideViewMode = "grid" then gdEnsureRows(m.gdVScroll)
    gdApplyHScroll(m.gdHScroll)
end sub

' a section band: full width (it never scrolls
' sideways), CardRaised at 65%, the label uppercased
sub gdSectionBand(y as integer, label as string)
    band = uiGroup(0, y)
    band.appendChild(uiRect(0, 0, 1920, 48, thAlpha(m.theme.card_raised, "A6")))
    lbl = uiLabel(UCase(label), 24, 0, 1200, 48, 10.5, "bold", m.theme.text_secondary, "left")
    band.appendChild(lbl)
    m.gdColumnGroup.appendChild(band)
end sub

' The grid lays every row out (positions, content height) but
' builds rows only as far as the view needs plus a few ahead,
' appending more as focus scrolls down (gdEnsureRows). Building
' every channel's row and cells at once took ~70 MB on a big
' lineup and put the app over the channel memory limit as the
' guide landed (Dec 11 2026). Focus moves one row at a time, and
' the rows ahead are always built, so Down always finds one.
sub gdBuildGridRows(result as object)
    g = guideStore()
    favSet = {}
    for each fid in g.favorites
        favSet[fid] = true
    end for
    specs = []
    y = 0
    for each section in result.sections
        specs.Push({ band: true, y: y, label: section.label })
        y = y + 48
        for each ch in section.channels
            specs.Push({ band: false, y: y, ch: ch })
            y = y + 138
        end for
    end for
    m.gdContentH = y + 56
    m.gdRowSpecs = specs
    m.gdRowsBuilt = 0
    m.gdFavSet = favSet
    gdEnsureRows(m.gdVScroll)
end sub

sub gdEnsureRows(vs as integer)
    if m.gdRowSpecs = invalid then return
    limit = vs + (1080 - m.gdGridTop) + 3 * 138
    if m.gdRowsBuilt >= m.gdRowSpecs.Count() then return
    if m.gdRowSpecs[m.gdRowsBuilt].y >= limit then return
    winStart = m.guideWinStart
    winEnd = m.guideWinEnd
    ns = nowSec()
    nowX = -1
    if ns >= winStart and ns < winEnd then nowX = int((ns - winStart) * 0.12 + 0.5)
    while m.gdRowsBuilt < m.gdRowSpecs.Count() and m.gdRowSpecs[m.gdRowsBuilt].y < limit
        sp = m.gdRowSpecs[m.gdRowsBuilt]
        if sp.band
            gdSectionBand(sp.y, sp.label)
        else
            gdBuildChannelRow(sp.ch, sp.y, m.gdFavSet, winStart, winEnd, nowX)
        end if
        m.gdRowsBuilt = m.gdRowsBuilt + 1
    end while
end sub

' one channel row: the clipped programme area (grid
' lines, cells, the now needle) under the pinned
' channel header — mosaic tile, number, name, and
' the favourite star as its own stop inside the
' header. The header scales on focus and carries
' masked art, so it rides at 0.99 (the device rule
' for scaled groups holding a MaskGroup).
sub gdBuildChannelRow(ch as object, rowY as integer, favSet as object, winStart as longinteger, winEnd as longinteger, nowX as integer)
    th = m.theme
    ' a channel can appear twice (Favorites + its kind
    ' section): focus keys carry this row occurrence's
    ' tag so a key-based restore returns to the twin
    ' the user was actually on, not the first twin
    rowTag = ch.id + "@" + iplIntStr(rowY)
    row = uiGroup(0, rowY)
    m.gdColumnGroup.appendChild(row)
    clipG = uiGroup(0, 0)
    clipG.clippingRect = [256, 0, 1664, 136]
    row.appendChild(clipG)
    progGroup = uiGroup(256 - m.gdHScroll, 0)
    clipG.appendChild(progGroup)
    m.gdProgGroups.Push(progGroup)
    for s = 0 to 8
        progGroup.appendChild(uiRect(s * 216 - 1, 0, 2, 136, "0xFFFFFF0D"))
    end for
    nowBefore = m.gdNowRows.Count()
    for each p in ch.programs
        gdBuildCell(progGroup, ch, p, rowY, rowTag, winStart, winEnd)
    end for
    if m.gdNowRows.Count() = nowBefore
        ' nothing on this row is current at build (a
        ' lineup gap): the row still gets a now entry,
        ' empty, so the tick can adopt a programme that
        ' becomes current mid-window (gdRetargetNowRow)
        m.gdNowRows.Push({ chId: ch.id, rowY: rowY, key: "", desc: invalid, prog: invalid, clipStart: 0&, clipEnd: 0&, visW: 0 })
    end if
    if nowX >= 0
        needle = uiRect(nowX - 2, 0, 4, 136, th.accent_light)
        progGroup.appendChild(needle)
        m.gdNeedles.Push(needle)
    end if
    row.appendChild(uiRect(0, 136, 1920, 2, th.line))
    shell = gdShell(row, 0, 0, 256, 136, 8, 6)
    shell.group.scaleRotateCenter = [128, 68]
    shell.group.opacity = 0.99
    bgRect = uiRect(0, 0, 256, 136, th.panel_solid)
    shell.group.insertChild(bgRect, 0)
    content = uiGroup(0, 0)
    content.appendChild(gdMosaicTile(ch, 16, 32))
    numLbl = uiLabel(iplIntStr(ch.number), 102, 24, 146, 26, 11, "extrabold", th.accent_light, "left")
    content.appendChild(numLbl)
    nameLbl = gdWrapLabel(ch.name, 102, 53, 146, 11, "semibold", th.text_primary, 2, 13)
    content.appendChild(nameLbl)
    shell.group.insertChild(content, 1)
    gdReg(m.gdFocusables, shell, "header:" + rowTag, "header", "grid", 0, rowY, 256, 136, ch)
    isFav = favSet.DoesExist(ch.id)
    sShell = gdShell(shell.group, 204, 14, 44, 44, 22, 3)
    if isFav
        sIcon = uiIcon("star", 9, 9, 26, th.warning)
    else
        sIcon = uiIcon("star_border", 9, 9, 26, "0x9AA0AA59")
    end if
    sShell.group.insertChild(sIcon, 0)
    gdReg(m.gdFocusables, sShell, "star:" + rowTag, "star", "grid", 204, rowY + 14, 44, 44, ch)
end sub

' the 72px mosaic tile: a 2x2 poster mosaic when the
' channel carries 4+ URLs, the first poster alone
' below that, a Radio / PlayArrow icon when it
' carries none — CardRaised behind, a Line ring over
' the art. The MaskGroup is hand-built (uiArt has no
' multi-poster form) with the 2/3 maskSize rule and
' the 0.99 buffered-path opacity.
function gdMosaicTile(ch as object, x as integer, y as integer) as object
    th = m.theme
    tile = uiGroup(x, y)
    tile.appendChild(uiRound(0, 0, 72, 72, 14, th.card_raised))
    urls = ch.mosaic
    if urls.Count() = 0
        iconName = "play_arrow"
        if ch.isMusic then iconName = "radio"
        tile.appendChild(uiIcon(iconName, 18, 18, 36, th.accent_light))
    else
        mg = CreateObject("roSGNode", "MaskGroup")
        mg.maskUri = "pkg:/images/ui/mask_72x72_r14.png"
        mg.maskSize = [uiMaskDim(72), uiMaskDim(72)]
        mg.opacity = 0.99
        if urls.Count() >= 4
            positions = [[0, 0], [36, 0], [0, 36], [36, 36]]
            for i = 0 to 3
                p = CreateObject("roSGNode", "Poster")
                p.translation = positions[i]
                p.width = 36
                p.height = 36
                p.loadWidth = 36
                p.loadHeight = 36
                p.loadDisplayMode = "scaleToZoom"
                rkArt(p, urls[i])
                mg.appendChild(p)
            end for
        else
            p = CreateObject("roSGNode", "Poster")
            p.width = 72
            p.height = 72
            p.loadWidth = 72
            p.loadHeight = 72
            p.loadDisplayMode = "scaleToZoom"
            rkArt(p, urls[0])
            mg.appendChild(p)
        end if
        tile.appendChild(mg)
    end if
    tile.appendChild(uiRing(0, 0, 72, 72, 14, 2, th.line))
    return tile
end function

' one programme cell, positioned and sized by its
' true start / duration at 7.2px per minute, clipped
' to the window. Commercials draw as inert slivers
' (never focusable, no text). Text rides only on
' cells at least 52px wide; the now cell carries its
' progress bar (grown by gdTick from there).
sub gdBuildCell(progGroup as object, ch as object, p as object, rowY as integer, rowTag as string, winStart as longinteger, winEnd as longinteger)
    if p.endSec <= winStart or p.startSec >= winEnd then return
    clipStart = p.startSec
    if clipStart < winStart then clipStart = winStart
    clipEnd = p.endSec
    if clipEnd > winEnd then clipEnd = winEnd
    cellX = int((clipStart - winStart) * 0.12 + 0.5)
    cellW = int((clipEnd - clipStart) * 0.12 + 0.5)
    if cellW < 8 then cellW = 8
    th = m.theme
    if p.itemType = "commercial"
        progGroup.appendChild(uiRound(cellX + 3, 8, cellW - 6, 120, 16, "0xFFFFFF04"))
        progGroup.appendChild(uiRing(cellX + 3, 8, cellW - 6, 120, 16, 2, "0xFFFFFF0A"))
        return
    end if
    ns = nowSec()
    isNow = ns >= p.startSec and ns < p.endSec
    key = "cell:" + rowTag + ":" + vxLongToStr(p.startSec)
    isPicked = m.gdPick <> invalid and m.gdPickKey = key
    shell = gdShell(progGroup, cellX + 3, 8, cellW - 6, 120, 16, 3)
    fillColor = "0xFFFFFF08"
    borderColor = th.line
    if isNow
        fillColor = "0xFFFFFF14"
        borderColor = thAlpha(th.accent, "73")
    end if
    if isPicked
        fillColor = thAlpha(th.accent, "47")
        borderColor = th.accent_light
    end if
    fill = uiRound(0, 0, cellW - 6, 120, 16, fillColor)
    shell.group.insertChild(fill, 0)
    border = uiRing(0, 0, cellW - 6, 120, 16, 2, borderColor)
    shell.group.insertChild(border, 1)
    titleLbl = invalid
    if cellW >= 52
        titleText = p.title
        if p.premiere then titleText = "NEW · " + titleText
        if p.startSec < winStart then titleText = "◀ " + titleText
        tWeight = "medium"
        tColor = th.text_soft
        if isNow or isPicked
            tWeight = "bold"
            tColor = th.text_primary
        end if
        titleLbl = gdTextLabel(titleText, 14, 31, cellW - 34, 30, 12, tWeight, tColor)
        shell.group.insertChild(titleLbl, 2)
        subText = ""
        if p.subtitle <> "" then subText = p.subtitle + " · "
        if p.startSec < winStart then subText = subText + "Started "
        subText = subText + fmtClockSec(p.startSec)
        subLbl = gdTextLabel(subText, 14, 64, cellW - 34, 26, 10, "medium", th.text_secondary)
        shell.group.insertChild(subLbl, 3)
    end if
    bar = invalid
    if isNow
        frac = (ns - clipStart) / (clipEnd - clipStart)
        barW = int(frac * (cellW - 6) + 0.5)
        if barW < 0 then barW = 0
        if barW > cellW - 6 then barW = cellW - 6
        bar = uiRect(0, 115, barW, 5, th.accent)
        shell.group.appendChild(bar)
    end if
    gdReg(m.gdFocusables, shell, key, "cell", "grid", 256 + cellX, rowY, cellW, 136, { ch: ch, prog: p })
    desc = m.gdFocusables[m.gdFocusables.Count() - 1]
    desc.fill = fill
    desc.border = border
    desc.bar = bar
    desc.titleLbl = titleLbl
    if isNow
        desc.nowAdopted = true
        m.gdNowRows.Push({ chId: ch.id, rowY: rowY, key: key, desc: desc, prog: p, clipStart: clipStart, clipEnd: clipEnd, visW: cellW - 6 })
    end if
end sub

' ------------------------------------------------ the On-now view
' the toggle's second mode: the same sections, one
' card per channel — mosaic, CH eyebrow, the current
' programme, Next, a progress bar, and a play stop
' that tunes directly. OK on the card picks, exactly
' like a grid cell. "Current" here is the real now
' (Android derives this mode from the live clock);
' in an offset window a channel with nothing current
' falls back to its first programme so the card is
' never blank.

sub gdBuildOnNowRows(result as object)
    ns = nowSec()
    y = 0
    for each section in result.sections
        gdSectionBand(y, section.label)
        y = y + 48
        for each ch in section.channels
            gdBuildOnNowCard(ch, y, ns)
            y = y + 156
        end for
    end for
    m.gdContentH = y + 56
end sub

sub gdBuildOnNowCard(ch as object, cardY as integer, ns as longinteger)
    th = m.theme
    rowTag = ch.id + "@" + iplIntStr(cardY)
    cur = utGuideCurrentProgram(ch, ns)
    disp = cur
    if disp = invalid and ch.programs.Count() > 0 then disp = ch.programs[0]
    ' spec §1.5: art cards take the same focus treatment
    ' as channel headers — 6px ring + the 1.028 lift in
    ' gdPaintFocus. The shell scales and holds the
    ' mosaic's MaskGroup, so it rides at 0.99 (the
    ' device rule for scaled groups holding a MaskGroup)
    shell = gdShell(m.gdColumnGroup, 32, cardY, 1856, 144, 24, 6)
    shell.group.scaleRotateCenter = [928, 72]
    shell.group.opacity = 0.99
    fill = uiRound(0, 0, 1856, 144, 24, th.card)
    shell.group.insertChild(fill, 0)
    border = uiRing(0, 0, 1856, 144, 24, 2, th.line)
    shell.group.insertChild(border, 1)
    content = uiGroup(0, 0)
    content.appendChild(gdMosaicTile(ch, 24, 24))
    eyebrow = uiLabel("CH " + iplIntStr(ch.number) + " · " + ch.name, 120, 24, 1500, 26, 10, "extrabold", th.accent_light, "left")
    content.appendChild(eyebrow)
    titleLbl = invalid
    nextLbl = invalid
    if disp <> invalid
        titleLbl = gdTextLabel(utGuideProgramLabel(disp), 120, 52, 1560, 34, 14, "bold", th.text_primary)
        content.appendChild(titleLbl)
        nxt = utGuideNextProgram(ch, ns)
        if nxt <> invalid
            nextLbl = uiLabel("Next: " + utGuideProgramLabel(nxt), 120, 92, 1560, 28, 11, "medium", th.text_secondary, "left")
            content.appendChild(nextLbl)
        end if
    end if
    shell.group.insertChild(content, 2)
    track = invalid
    bar = invalid
    if cur <> invalid
        track = uiRect(24, 120, 1808, 5, "0xFFFFFF14")
        shell.group.appendChild(track)
        frac = (ns - cur.startSec) / (cur.endSec - cur.startSec)
        barW = int(frac * 1808 + 0.5)
        if barW < 0 then barW = 0
        if barW > 1808 then barW = 1808
        bar = uiRect(24, 120, barW, 5, th.accent)
        shell.group.appendChild(bar)
    end if
    gdReg(m.gdFocusables, shell, "card:" + rowTag, "card", "grid", 32, cardY, 1856, 144, { ch: ch, prog: disp })
    cardDesc = m.gdFocusables[m.gdFocusables.Count() - 1]
    ' the tick rolls this card over in place when its
    ' current programme ends (gdTickOnNowCard): title,
    ' Next line, bar and the pick payload all follow
    ' the live clock, like Android's On-now derivation
    m.gdOnNowCards.Push({ ch: ch, desc: cardDesc, content: content, titleLbl: titleLbl, nextLbl: nextLbl, track: track, bar: bar, prog: cur })
    pShell = gdShell(shell.group, 1760, 36, 72, 72, 36, 3)
    pFill = uiRound(0, 0, 72, 72, 36, "0xFFFFFF14")
    pShell.group.insertChild(pFill, 0)
    pIcon = uiIcon("play_arrow", 18, 18, 36, th.accent_light)
    pShell.group.insertChild(pIcon, 1)
    gdReg(m.gdFocusables, pShell, "cardplay:" + rowTag, "cardplay", "grid", 1792, cardY + 36, 72, 72, ch)
end sub

' ------------------------------------------------ the preview panel
' picking a programme opens this panel between the
' header and the browse bar (GuideScreen's preview):
' the programme's artwork as a backdrop under a
' left-to-right scrim, times eyebrow, title,
' subtitle, Tune in / Play now, Details where the
' programme routes somewhere, and a close circle.
' Returns the vertical space it takes (296 + the
' 12px gap below it), 0 when there is no pick.

function gdBuildPanel() as integer
    gdClearGroup(m.gdPanelGroup)
    if m.gdPick = invalid or m.gdPick.prog = invalid then return 0
    th = m.theme
    ch = m.gdPick.ch
    prog = m.gdPick.prog
    panel = uiGroup(28, 189)
    m.gdPanelGroup.appendChild(panel)
    panel.appendChild(uiRound(0, 0, 1864, 296, 28, th.card_raised))
    if prog.artworkUrl <> ""
        art = uiArt(prog.artworkUrl, 0, 0, 1864, 296, 28, "")
        panel.appendChild(art.group)
        panel.appendChild(uiRect(0, 0, 1864, 296, thAlpha(th.bg, "59")))
        panel.appendChild(uiGradient("grad_spot_h", 0, 0, 1864, 296, th.bg))
    end if
    panel.appendChild(uiRing(0, 0, 1864, 296, 28, 2, thAlpha(th.accent, "73")))
    ns = nowSec()
    isLive = ns >= prog.startSec and ns < prog.endSec
    eyebrowText = ""
    if isLive then eyebrowText = "● ON NOW · "
    eyebrowText = eyebrowText + "CH " + iplIntStr(ch.number) + " " + ch.name + " · " + fmtClockSec(prog.startSec) + "–" + fmtClockSec(prog.endSec)
    eb = uiLabel(eyebrowText, 28, 28, 1500, 26, 10, "extrabold", th.accent_light, "left")
    panel.appendChild(eb)
    ttl = gdTextLabel(prog.title, 28, 60, 1700, 40, 17, "extrabold", th.text_primary)
    panel.appendChild(ttl)
    if prog.subtitle <> ""
        subLbl = gdTextLabel(prog.subtitle, 28, 108, 1700, 32, 12, "medium", th.text_soft)
        panel.appendChild(subLbl)
    end if
    tuneLabel = "Play now"
    if isLive then tuneLabel = "Tune in"
    tuneW = 28 + 24 + 8 + uiTextWidth(tuneLabel, 12, "bold") + 28
    tShell = gdShell(panel, 28, 200, tuneW, 68, 34, 3)
    tFill = uiRound(0, 0, tuneW, 68, 34, "0xFFFFFFFF")
    tShell.group.insertChild(tFill, 0)
    tIcon = uiIcon("play_arrow", 24, 22, 24, "0x000000FF")
    tShell.group.insertChild(tIcon, 1)
    tLbl = gdTextLabel(tuneLabel, 56, 19, tuneW - 84, 30, 12, "bold", "0x000000FF")
    tShell.group.insertChild(tLbl, 2)
    gdReg(m.gdChromeF, tShell, "pv:tune", "pvTune", "chrome", 56, 389, tuneW, 68, invalid)
    if prog.detailId >= 0 and (prog.itemType = "movie" or prog.itemType = "episode" or prog.itemType = "track")
        dW = 28 + 24 + 8 + uiTextWidth("Details", 12, "bold") + 28
        dX = 28 + tuneW + 16
        dShell = gdShell(panel, dX, 200, dW, 68, 34, 3)
        dBorder = uiRing(0, 0, dW, 68, 34, 2, th.line_strong)
        dShell.group.insertChild(dBorder, 0)
        dIcon = uiIcon("info", 24, 22, 24, th.text_primary)
        dShell.group.insertChild(dIcon, 1)
        dLbl = gdTextLabel("Details", 56, 19, dW - 84, 30, 12, "bold", th.text_primary)
        dShell.group.insertChild(dLbl, 2)
        gdReg(m.gdChromeF, dShell, "pv:details", "pvDetails", "chrome", 28 + dX, 389, dW, 68, invalid)
    end if
    cShell = gdShell(panel, 1776, 28, 60, 60, 30, 3)
    cFill = uiRound(0, 0, 60, 60, 30, "0x00000066")
    cShell.group.insertChild(cFill, 0)
    cIcon = uiIcon("close", 15, 15, 30, "0xFFFFFFFF")
    cShell.group.insertChild(cIcon, 1)
    gdReg(m.gdChromeF, cShell, "pv:close", "pvClose", "chrome", 1804, 217, 60, 60, invalid)
    return 308
end function

' ------------------------------------------------ the cheap tick
' the 15s clock tick repaints only what the clock
' moves: the needles, the ruler's now pill, the
' browse-bar clock, the now cells' progress (and the
' On-now cards' bars). When a "now" programme ends,
' its cell hands the now styling to the programme
' that replaced it (gdRetargetNowRow) — the tree is
' never rebuilt here; rebuilds are for window moves
' and data landings.

sub gdStyleCell(desc as object, isNow as boolean, isPicked as boolean)
    th = m.theme
    fillColor = "0xFFFFFF08"
    borderColor = th.line
    if isNow
        fillColor = "0xFFFFFF14"
        borderColor = thAlpha(th.accent, "73")
    end if
    if isPicked
        fillColor = thAlpha(th.accent, "47")
        borderColor = th.accent_light
    end if
    gdTint(desc.fill, fillColor)
    gdTint(desc.border, borderColor)
    if desc.titleLbl <> invalid
        if isNow or isPicked
            desc.titleLbl.color = th.text_primary
        else
            desc.titleLbl.color = th.text_soft
        end if
    end if
end sub

sub gdTick()
    if not m.gdBuilt then return
    ns = nowSec()
    winStart = m.guideWinStart
    nowIn = ns >= winStart and ns < m.guideWinEnd
    nowX = -1
    if nowIn then nowX = int((ns - winStart) * 0.12 + 0.5)
    for each needle in m.gdNeedles
        needle.visible = nowIn
        if nowIn then needle.translation = [nowX - 2, 0]
    end for
    if m.gdNowPill <> invalid
        m.gdNowPill.group.visible = nowIn
        if nowIn
            pillX = nowX - 56
            if pillX < 0 then pillX = 0
            spanChanged = pillX <> m.gdNowPill.pillX
            m.gdNowPill.pillX = pillX
            m.gdNowPill.group.translation = [pillX, 16]
            ctext = gdClockText()
            if ctext <> m.gdNowPill.text
                ' the clock text changed (a minute rolled,
                ' or the hour gained/lost a digit): the
                ' pill re-widths to fit it, or the label
                ' outgrows the pill built for an earlier
                ' clock
                m.gdNowPill.text = ctext
                m.gdNowPill.label.text = ctext
                pillW = uiTextWidth(ctext, 10, "extrabold") + 28
                if pillW <> m.gdNowPill.pillW
                    m.gdNowPill.pillW = pillW
                    m.gdNowPill.bg.width = pillW
                    m.gdNowPill.label.width = pillW
                    spanChanged = true
                end if
            end if
            if spanChanged then gdPillSuppress()
        end if
    end if
    if m.gdClockLabel <> invalid then m.gdClockLabel.text = gdClockText()
    for each nr in m.gdNowRows
        gdTickNowRow(nr, ns)
    end for
    if m.gdOnNowCards <> invalid
        for each oc in m.gdOnNowCards
            gdTickOnNowCard(oc, ns)
        end for
    end if
end sub

' one On-now card against the live clock: while its
' programme is still current only the bar grows; at
' a boundary the card rolls over in place — new
' current title, new Next line, bar reset (created
' here when the card was built in a gap, hidden when
' the channel falls into one) — and the card's pick
' payload follows, so OK never picks the programme
' that just ended
sub gdTickOnNowCard(oc as object, ns as longinteger)
    cur = utGuideCurrentProgram(oc.ch, ns)
    same = false
    if cur = invalid and oc.prog = invalid
        same = true
    else if cur <> invalid and oc.prog <> invalid
        if cur.startSec = oc.prog.startSec and cur.endSec = oc.prog.endSec then same = true
    end if
    if same
        if cur <> invalid and oc.bar <> invalid
            frac = (ns - cur.startSec) / (cur.endSec - cur.startSec)
            barW = int(frac * 1808 + 0.5)
            if barW < 0 then barW = 0
            if barW > 1808 then barW = 1808
            oc.bar.width = barW
        end if
        return
    end if
    oc.prog = cur
    th = m.theme
    disp = cur
    if disp = invalid and oc.ch.programs.Count() > 0 then disp = oc.ch.programs[0]
    if disp <> invalid
        if oc.titleLbl = invalid
            oc.titleLbl = gdTextLabel(utGuideProgramLabel(disp), 120, 52, 1560, 34, 14, "bold", th.text_primary)
            oc.content.appendChild(oc.titleLbl)
        else
            oc.titleLbl.text = utGuideProgramLabel(disp)
        end if
        nxt = utGuideNextProgram(oc.ch, ns)
        if nxt <> invalid
            if oc.nextLbl = invalid
                oc.nextLbl = uiLabel("Next: " + utGuideProgramLabel(nxt), 120, 92, 1560, 28, 11, "medium", th.text_secondary, "left")
                oc.content.appendChild(oc.nextLbl)
            else
                oc.nextLbl.text = "Next: " + utGuideProgramLabel(nxt)
                oc.nextLbl.visible = true
            end if
        else if oc.nextLbl <> invalid
            oc.nextLbl.visible = false
        end if
    end if
    if cur <> invalid
        if oc.bar = invalid
            oc.track = uiRect(24, 120, 1808, 5, "0xFFFFFF14")
            oc.desc.node.appendChild(oc.track)
            oc.bar = uiRect(24, 120, 0, 5, th.accent)
            oc.desc.node.appendChild(oc.bar)
        end if
        oc.track.visible = true
        oc.bar.visible = true
        frac = (ns - cur.startSec) / (cur.endSec - cur.startSec)
        barW = int(frac * 1808 + 0.5)
        if barW < 0 then barW = 0
        if barW > 1808 then barW = 1808
        oc.bar.width = barW
    else if oc.bar <> invalid
        oc.track.visible = false
        oc.bar.visible = false
    end if
    oc.desc.data = { ch: oc.ch, prog: disp }
end sub

sub gdTickNowRow(nr as object, ns as longinteger)
    prog = nr.prog
    if prog <> invalid and ns >= prog.startSec and ns < prog.endSec
        if nr.desc.bar <> invalid
            frac = (ns - nr.clipStart) / (nr.clipEnd - nr.clipStart)
            barW = int(frac * nr.visW + 0.5)
            if barW < 0 then barW = 0
            if barW > nr.visW then barW = nr.visW
            nr.desc.bar.width = barW
        end if
        return
    end if
    gdRetargetNowRow(nr, ns)
end sub

sub gdRetargetNowRow(nr as object, ns as longinteger)
    if nr.prog <> invalid
        wasPicked = m.gdPick <> invalid and m.gdPickKey = nr.key
        gdStyleCell(nr.desc, false, wasPicked)
        if nr.desc.bar <> invalid then nr.desc.bar.width = 0
        nr.desc.nowAdopted = false
    end if
    nr.prog = invalid
    for each d in m.gdFocusables
        if d.kind = "cell" and d.data.ch.id = nr.chId and d.y = nr.rowY
            p = d.data.prog
            if ns >= p.startSec and ns < p.endSec
                adopted = false
                if d.DoesExist("nowAdopted") then adopted = d.nowAdopted
                if not adopted
                    clipStart = p.startSec
                    if clipStart < m.guideWinStart then clipStart = m.guideWinStart
                    clipEnd = p.endSec
                    if clipEnd > m.guideWinEnd then clipEnd = m.guideWinEnd
                    isPicked = m.gdPick <> invalid and m.gdPickKey = d.key
                    gdStyleCell(d, true, isPicked)
                    if d.bar = invalid
                        d.bar = uiRect(0, 115, 0, 5, m.theme.accent)
                        d.node.appendChild(d.bar)
                    end if
                    d.nowAdopted = true
                    nr.prog = p
                    nr.key = d.key
                    nr.desc = d
                    nr.clipStart = clipStart
                    nr.clipEnd = clipEnd
                    nr.visW = d.w - 6
                    gdTickNowRow(nr, ns)
                    return
                end if
            end if
        end if
    end for
end sub

' ------------------------------------------------------------ calendar

sub onCalendarResult(tag as string, outcome as string, data as dynamic)
    ok = outcome = "success" and data <> invalid
    if tag = "clogo"
        ' logo answers feed the spotlight only: the
        ' tag leaves pending here (it never settles),
        ' so a batch in flight can't drain the load —
        ' or a week shift's spinner — early. But when
        ' the batch is the LAST thing in flight, its
        ' landing is what empties pending, so the
        ' completion checks run here too — before the
        ' next batch fires, so the load never waits
        ' on logos, and never wedges on them either
        if m.pending <> invalid and m.pending.DoesExist(tag) then m.pending.Delete(tag)
        checkLoadComplete()
        if ok
            found = utParseCalLogos(data)
            for each k in found
                resolved = hmResolveArtwork(m.baseUrl, found[k])
                if resolved <> "" then m.calLogos[k] = resolved
            end for
        end if
        ' a key this batch answered without a logo
        ' (absent from the answer, or resolving to
        ' nothing) is un-asked: Android's prefetch
        ' filters only on keys that HAVE a logo, so
        ' the next data change asks for it again. A
        ' key that yielded one sits in m.calLogos
        ' and is never re-asked.
        for each k in m.calLogoBatchKeys
            if not m.calLogos.DoesExist(k) and m.calLogoAsked.DoesExist(k) then m.calLogoAsked.Delete(k)
        end for
        m.calLogoBatchKeys = []
        m.calLogoFlying = false
        calFireLogoBatch()
        if m.calChrome then calRenderSpotlight()
        return
    end if
    if tag = "ccal"
        if ok
            parsed = utParseCalendar(data)
            if parsed <> invalid
                m.cal = parsed
                ' "today" is the server's once the read
                ' lands (CalendarScreen keeps both: the
                ' window opens on the device's today,
                ' and the response's today drives the
                ' today tests and jump-to-today from
                ' then on — calToday() is that switch)
                if parsed.today <> "" then m.calTodayIso = parsed.today
            end if
        end if
    else if tag = "cfol"
        if ok
            parsed = utParseCalendarFollowed(data)
            if parsed <> invalid then m.calFollowed = parsed
        end if
    else if tag = "copt"
        if ok then m.calRequestMode = utCalRequestMode(lnParseRequestModes(data))
    else if tag = "creq"
        key = m.pendingReqKey
        if key <> ""
            ' a 200 whose body maps to an error result
            ' (postVideoRequest's in-band error) is an
            ' error state, not a done one — the same
            ' read the other request surfaces make
            reqState = "error"
            if outcome = "success"
                reqState = "done"
                if data <> invalid
                    res = lnParseVideoRequestResult(data, 200)
                    if res.kind = "error" then reqState = "error"
                end if
            end if
            m.calReqState[key] = reqState
            m.pendingReqKey = ""
        end if
        if m.modal <> invalid then renderModal()
        return
    end if
    ' merge before settle: settle can finish the load
    ' and rebuild, and the rebuild reads m.calEntries
    if m.cal <> invalid
        fol = []
        if m.calFollowed <> invalid then fol = m.calFollowed
        merged = utMergeCalendarEpisodes(m.cal.episodes, fol)
        m.calEntries = utCalEntries(merged, m.cal.movies)
        calPrefetchLogos()
    end if
    settle(tag)
    ' the shifted week's completion (a no-op unless
    ' the shift's reads have all landed)
    checkLoadComplete()
end sub

' ------------------------------------------------------------ calendar cinema
'
' TvCinemaCalendar (Android ee39d5e6), translated
' function by function: the ambient canvas with the
' active item's feathered backdrop, the spotlight
' stage (status pill, TMDB wordmark logo or title,
' subtitle, runtime/rating, overview), the 7-day
' ribbon with week navigation, the filter row and
' the release shelf of 248x142 dp cards. Focus is
' the gd* idiom: descriptor lists per zone (ribbon /
' filters / shelf), restored by key across rebuilds;
' the spotlight follows SETTLED card focus
' (rememberSettledFocus: focus rests 170 ms before
' the swap). All geometry is Android's dp x 2 on the
' 1920x1080 frame.
'
' DIVERGENCE: the ambient colour is not extracted
' from the backdrop's pixels (SceneGraph cannot
' sample them); the canvas is Android's own starting
' ambient, 0xFF151326, and the cross-fades / the
' 480 ms ambient animation are not ported (the
' house no-motion rule) — the settled-focus delay
' that paces them is. The HUD's mini music player
' is not drawn: the port has no shell playback
' session for it to read (the standing mini-player
' gap); the live clock pill beside it is.

function calAmbient() as string
    return "0x151326FF"
end function

function calToday() as string
    ' the response's "today" once it has landed, the
    ' device's until then
    if m.calTodayIso <> "" then return m.calTodayIso
    return todayIso()
end function

sub calSetChrome(on as boolean)
    m.calChrome = on
    if m.calGroup <> invalid then m.calGroup.visible = on
    if on
        if m.headerGroup <> invalid then m.headerGroup.visible = false
        if m.clockGroup <> invalid then m.clockGroup.visible = false
        m.rowsClip.visible = false
        if m.loadingGroup <> invalid then m.loadingGroup.visible = false
    else
        if m.headerGroup <> invalid then m.headerGroup.visible = true
        if m.clockGroup <> invalid then m.clockGroup.visible = true
        if m.loaded then m.rowsClip.visible = true
    end if
end sub

sub calClearGroup(grp as object)
    if grp = invalid then return
    while grp.getChildCount() > 0
        grp.removeChild(grp.getChild(0))
    end while
end sub

' a single-line label with Android's ellipsis (the
' gdTextLabel shape)
function calText(text as string, x as integer, y as integer, w as integer, h as integer, sp as float, weight as string, color as string) as object
    lbl = CreateObject("roSGNode", "Label")
    lbl.font = uiFont(sp, weight)
    lbl.text = text
    lbl.translation = [x, y]
    lbl.width = w
    lbl.height = h
    lbl.color = color
    lbl.horizAlign = "left"
    lbl.vertAlign = "center"
    lbl.wrap = true
    lbl.maxLines = 1
    lbl.ellipsizeOnBoundary = true
    return lbl
end function

' Android's 0.6 sp letter tracking on the pill caps:
' hair spaces between the letters (the sidebar's
' sbTracked idiom)
function calTracked(text as string) as string
    out = ""
    for i = 1 to len(text)
        if i > 1 then out = out + chr(8202)
        out = out + mid(text, i, 1)
    end for
    return out
end function

sub calRender()
    ' while a week shift is in flight the render
    ' reads the held (outgoing) week's entries: the
    ' live set is a hybrid merge until the new
    ' week's reads are all in, and Android holds
    ' its old lists whole until the reload lands,
    ' then swaps atomically. The spotlight and the
    ' ribbon dots therefore keep showing the old
    ' week until the swap (the shelf masks itself
    ' with its loading row either way).
    renderEntries = m.calEntries
    if m.calWeekLoading and m.calHeldEntries <> invalid then renderEntries = m.calHeldEntries
    ' TvCinemaCalendar's auto-deselect: a picked day
    ' that ended up with nothing on it falls back to
    ' the whole week once the entries are in. The
    ' test is gated on the load being complete (the
    ' Kotlin gates it on !loading): a mid-load render
    ' sees a partial merge whose missing day may
    ' simply not have landed yet, and dropping the
    ' selection then loses it for good.
    if m.loaded and not m.calWeekLoading and m.calDay <> "" and renderEntries.Count() > 0
        dayHas = false
        for each e in renderEntries
            if e.dateKey = m.calDay then dayHas = true
        end for
        if not dayHas then m.calDay = ""
    end if
    m.calAllCards = utCalTvCards(renderEntries, m.baseUrl)
    dayEntries = []
    for each e in renderEntries
        if m.calDay = "" or e.dateKey = m.calDay then dayEntries.Push(e)
    end for
    m.calVisCards = utCalTvCards(utCalFilter(dayEntries, m.calFilter), m.baseUrl)
    calRenderSpotlight()
    calBuildRibbon()
    calBuildFilters()
    calBuildShelf()
    calBuildClock()
    calRestoreFocus()
end sub

' ------------------------------------------------------------ spotlight

' the active item: the settled card when it is still
' visible, else the first visible card, else the
' first card of the week (TvCinemaCalendar's
' activeItem derivation)
function calActiveCard() as dynamic
    if m.calSpotKey <> ""
        for each c in m.calVisCards
            if c.key = m.calSpotKey then return c
        end for
    end if
    if m.calVisCards.Count() > 0 then return m.calVisCards[0]
    if m.calAllCards.Count() > 0 then return m.calAllCards[0]
    return invalid
end function

sub calRenderSpotlight()
    if m.calBackdropGroup = invalid then return
    active = calActiveCard()
    ' the backdrop: the active item's backdrop (its
    ' card art when it has none of its own), anchored
    ' top-right at 74% x 64% of the frame, feathered
    ' into the ambient by the house gradient stack
    calClearGroup(m.calBackdropGroup)
    if active <> invalid
        art = active.backdropUrl
        if art = "" then art = active.cardArtUrl
        if art <> ""
            p = CreateObject("roSGNode", "Poster")
            rkArt(p, art)
            p.width = 1421
            p.height = 691
            p.loadWidth = 1280
            p.loadHeight = 720
            p.loadDisplayMode = "scaleToZoom"
            p.translation = [499, 0]
            m.calBackdropGroup.appendChild(p)
        end if
    end if
    amb = calAmbient()
    m.calBackdropGroup.appendChild(uiGradient("grad_spot_h", 0, 0, 1920, 1080, amb))
    m.calBackdropGroup.appendChild(uiGradient("grad_spot_v_black", 0, 0, 1920, 1080, "0x000000FF"))
    m.calBackdropGroup.appendChild(uiGradient("grad_spot_v_amb", 0, 0, 1920, 1080, amb))
    calBuildSpotMeta(active)
end sub

sub calBuildSpotMeta(active as dynamic)
    if m.calSpotGroup = invalid then return
    calClearGroup(m.calSpotGroup)
    m.calLogoPoster = invalid
    g = m.calSpotGroup
    if active = invalid
        ' the empty week's stage (TvCinemaCalendar's
        ' else branch, verbatim): the screen's name
        ' and what it does
        g.appendChild(calText("Release Calendar", 156, 340, 1100, 68, 30, "extrabold", "0xFFFFFFFF"))
        g.appendChild(calText("Track upcoming episodes, new drops, and missing releases across your watchlist.", 156, 416, 1500, 32, 13.5, "regular", "0xFFFFFFB8"))
        return
    end if
    ' the rows, top to bottom at 6 dp spacing: the
    ' status / when pill row, the logo or the title,
    ' the subtitle, the runtime/rating line, the
    ' overview. The column's bottom sits at the
    ' stage's bottom (43% of the frame, 8 dp up).
    statusCol = utCalStatusColor(active.acq)
    statusTxt = calTracked(ucase(utCalStatusLabel(active.acq, active.hasProgress, active.progress, true)))
    pillW = 18 + 12 + 10 + uiTextWidth(statusTxt, 10, "extrabold") + 18
    whenParts = []
    dl = utCalDateLabel(active.dateKey, calToday())
    if dl <> "" then whenParts.Push(dl)
    if active.timeLabel <> "" then whenParts.Push(active.timeLabel)
    if active.networkOrStudio <> "" then whenParts.Push(active.networkOrStudio)
    whenTxt = ""
    for each wp in whenParts
        if whenTxt <> "" then whenTxt = whenTxt + "  ·  "
        whenTxt = whenTxt + wp
    end for
    logoUrl = ""
    if active.logoKey <> "" and m.calLogos.DoesExist(active.logoKey) and not m.calLogoBad.DoesExist(active.logoKey) then logoUrl = m.calLogos[active.logoKey]
    metaBits = ""
    if active.runtimeLabel <> "" then metaBits = active.runtimeLabel
    if active.ratingText <> ""
        if metaBits <> "" then metaBits = metaBits + "  ·  "
        metaBits = metaBits + active.ratingText
    end if
    rows = [{ kind: "pill", h: 36 }]
    if logoUrl <> "" then rows.Push({ kind: "logo", h: 120 }) else rows.Push({ kind: "title", h: 136 })
    if active.subtitle <> "" then rows.Push({ kind: "sub", h: 36 })
    if metaBits <> "" then rows.Push({ kind: "meta", h: 30 })
    if active.overview <> "" then rows.Push({ kind: "over", h: 72 })
    total = 0
    for each r in rows
        total = total + r.h
    end for
    total = total + 12 * (rows.Count() - 1)
    y = 448 - total
    for each r in rows
        if r.kind = "pill"
            pill = uiGroup(156, y)
            pill.appendChild(uiRound(0, 0, pillW, 36, 18, thAlpha(statusCol, "38")))
            pill.appendChild(uiRing(0, 0, pillW, 36, 18, 2, thAlpha(statusCol, "8C")))
            pill.appendChild(uiRound(18, 12, 12, 12, 6, statusCol))
            pill.appendChild(calText(statusTxt, 40, 0, pillW - 58, 36, 10, "extrabold", "0xFFFFFFFF"))
            g.appendChild(pill)
            if whenTxt <> ""
                g.appendChild(calText(whenTxt, 156 + pillW + 16, y, 1864 - (156 + pillW + 16), 36, 12.5, "semibold", "0xFFFFFFD9"))
            end if
        else if r.kind = "logo"
            lp = CreateObject("roSGNode", "Poster")
            rkArt(lp, logoUrl)
            lp.width = 832
            lp.height = 120
            lp.loadWidth = 900
            lp.loadDisplayMode = "scaleToFit"
            lp.translation = [156, y]
            lp.observeField("loadStatus", "onCalLogoStatus")
            m.calLogoPoster = lp
            g.appendChild(lp)
        else if r.kind = "title"
            g.appendChild(uiParagraph(active.title, 156, y, 990, 30, 34, 2, "extrabold", "0xFFFFFFFF"))
        else if r.kind = "sub"
            g.appendChild(calText(active.subtitle, 156, y, 990, 36, 15, "semibold", "0xFFFFFFEB"))
        else if r.kind = "meta"
            g.appendChild(calText(metaBits, 156, y, 990, 30, 12.5, "bold", "0xFBBF24FF"))
        else if r.kind = "over"
            g.appendChild(uiParagraph(active.overview, 156, y, 990, 13, 18, 2, "regular", "0xFFFFFFD1"))
        end if
        y = y + r.h + 12
    end for
end sub

sub onCalLogoStatus()
    lp = m.calLogoPoster
    if lp = invalid then return
    if lp.loadStatus <> "failed" then return
    ' a wordmark that fails falls back to the title
    ' text (the Android image's error slot): mark it
    ' and rebuild the stage with the title row
    active = calActiveCard()
    if active <> invalid and active.logoKey <> "" then m.calLogoBad[active.logoKey] = true
    calBuildSpotMeta(active)
end sub

' ------------------------------------------------------------ ribbon + filters

sub calBuildRibbon()
    if m.calRibbonGroup = invalid then return
    calClearGroup(m.calRibbonGroup)
    m.calRibbonF = []
    g = m.calRibbonGroup
    dots = utCalDayDots(m.calAllCards)
    today = calToday()
    x = calAddIconPill(g, 156, 478, "keyboard_arrow_left", "cprev")
    x = calAddChipPill(g, x, 472, "All 7 Days", m.calAllCards.Count(), m.calDay = "", "call")
    for i = 0 to 6
        iso = utIsoAddDays(m.calWeekStart, i)
        x = calAddDayPill(g, x, 464, iso, iso = today, dots)
    end for
    x = calAddIconPill(g, x, 478, "keyboard_arrow_right", "cnext")
    calAddChipPill(g, x, 472, "Today", -1, false, "ctoday")
end sub

function calAddIconPill(parent as object, x as integer, y as integer, iconName as string, key as string) as integer
    grp = uiGroup(x, y)
    bg = uiRound(0, 0, 80, 80, 40, "0x00000057")
    grp.appendChild(bg)
    ring = uiRing(0, 0, 80, 80, 40, 2, "0xFFFFFF24")
    grp.appendChild(ring)
    ic = uiIcon(iconName, 20, 20, 40, "0xFFFFFFFF")
    grp.appendChild(ic)
    parent.appendChild(grp)
    m.calRibbonF.Push({
        node: grp, bg: bg, ring: ring, icon: ic, lbl: invalid, lbl2: invalid, emptyDot: invalid,
        focusRing: invalid, idleRing: invalid,
        kind: "icon", zone: "ribbon", key: key, data: invalid, selected: false, isToday: false,
        x: x, y: y, w: 80, h: 80, cx: x + 40.0, cy: y + 40.0, idx: m.calRibbonF.Count()
    })
    return x + 80 + 16
end function

function calAddChipPill(parent as object, x as integer, y as integer, label as string, count as integer, selected as boolean, key as string) as integer
    lw = uiTextWidth(label, 12.5, "bold")
    cw = 0
    if count >= 0 then cw = 12 + uiTextWidth(iplIntStr(count), 11.5, "bold")
    w = 28 + lw + cw + 28
    bgC = "0x00000052"
    ringC = "0xFFFFFF24"
    if selected
        bgC = thAlpha(m.theme.accent, "57")
        ringC = thAlpha(m.theme.accent_light, "D9")
    end if
    grp = uiGroup(x, y)
    bg = uiRound(0, 0, w, 92, 28, bgC)
    grp.appendChild(bg)
    ring = uiRing(0, 0, w, 92, 28, 2, ringC)
    grp.appendChild(ring)
    lbl = calText(label, 28, 0, lw + 4, 92, 12.5, "bold", "0xFFFFFFFF")
    grp.appendChild(lbl)
    lbl2 = invalid
    if count >= 0
        lbl2 = calText(iplIntStr(count), 28 + lw + 12, 0, cw, 92, 11.5, "bold", "0xFFFFFFA6")
        grp.appendChild(lbl2)
    end if
    parent.appendChild(grp)
    m.calRibbonF.Push({
        node: grp, bg: bg, ring: ring, icon: invalid, lbl: lbl, lbl2: lbl2, emptyDot: invalid,
        focusRing: invalid, idleRing: invalid,
        kind: "chip", zone: "ribbon", key: key, data: invalid, selected: selected, isToday: false,
        x: x, y: y, w: w, h: 92, cx: x + w / 2.0, cy: y + 46.0, idx: m.calRibbonF.Count()
    })
    return x + w + 16
end function

function calAddDayPill(parent as object, x as integer, y as integer, iso as string, isToday as boolean, dots as object) as integer
    dt = vdParseIsoDate(iso)
    dow = ""
    num = ""
    if dt <> invalid
        wd = int((lnEpochDays(dt.y, dt.m, dt.d) + 4) mod 7)
        if wd < 0 then wd = wd + 7
        weekdays = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"]
        dow = weekdays[wd]
        num = iplIntStr(dt.d)
    end if
    if isToday then dow = "TODAY"
    selected = m.calDay = iso
    bgC = "0x00000052"
    ringC = "0xFFFFFF1F"
    if selected
        bgC = thAlpha(m.theme.accent, "57")
        ringC = thAlpha(m.theme.accent_light, "D9")
    else if isToday
        bgC = "0xFFFFFF24"
        ringC = "0xFFFFFF59"
    end if
    grp = uiGroup(x, y)
    bg = uiRound(0, 0, 136, 108, 28, bgC)
    grp.appendChild(bg)
    ring = uiRing(0, 0, 136, 108, 28, 2, ringC)
    grp.appendChild(ring)
    dowLbl = uiLabel(calTracked(dow), 0, 14, 136, 24, 9.5, "extrabold", "0xFFFFFFAD", "center")
    grp.appendChild(dowLbl)
    numLbl = uiLabel(num, 0, 40, 136, 40, 16, "extrabold", "0xFFFFFFFF", "center")
    grp.appendChild(numLbl)
    dayDots = []
    if dots.DoesExist(iso) then dayDots = dots[iso]
    emptyDot = invalid
    if dayDots.Count() = 0
        emptyDot = uiRound(64, 86, 8, 8, 4, "0xFFFFFF29")
        grp.appendChild(emptyDot)
    else
        dw = dayDots.Count() * 10 + (dayDots.Count() - 1) * 6
        dx = (136 - dw) \ 2
        for each col in dayDots
            grp.appendChild(uiRound(dx, 85, 10, 10, 5, col))
            dx = dx + 16
        end for
    end if
    parent.appendChild(grp)
    m.calRibbonF.Push({
        node: grp, bg: bg, ring: ring, icon: invalid, lbl: numLbl, lbl2: dowLbl, emptyDot: emptyDot,
        focusRing: invalid, idleRing: invalid,
        kind: "day", zone: "ribbon", key: "cday-" + iso, data: iso, selected: selected, isToday: isToday,
        x: x, y: y, w: 136, h: 108, cx: x + 68.0, cy: y + 54.0, idx: m.calRibbonF.Count()
    })
    return x + 136 + 16
end function

sub calBuildFilters()
    if m.calFilterGroup = invalid then return
    calClearGroup(m.calFilterGroup)
    m.calFilterF = []
    g = m.calFilterGroup
    if m.calDay <> ""
        heading = utCalDateLabel(m.calDay, calToday())
    else
        heading = utCalRangeLabel(m.calWeekStart)
    end if
    hw = uiTextWidth(heading, 15, "bold")
    g.appendChild(calText(heading, 156, 596, hw + 8, 40, 15, "bold", "0xFFFFFFFF"))
    n = m.calVisCards.Count()
    cntTxt = "· " + iplIntStr(n) + " release"
    if n <> 1 then cntTxt = cntTxt + "s"
    g.appendChild(calText(cntTxt, 156 + hw + 16, 596, 320, 40, 12.5, "medium", "0xFFFFFF9E"))
    ' the five status chips, right-aligned to the
    ' stage's end inset (Android's order: All, Ready,
    ' Missing, Wanted, Upcoming)
    defs = [
        { key: "all", label: "All", dot: "" },
        { key: "owned", label: "Ready", dot: "owned" },
        { key: "missing", label: "Missing", dot: "missing" },
        { key: "wishlist", label: "Wanted", dot: "wishlist" },
        { key: "upcoming", label: "Upcoming", dot: "upcoming" }
    ]
    widths = []
    total = 0
    for each d in defs
        w = 22 + uiTextWidth(d.label, 11.5, "semibold") + 22
        if d.dot <> "" then w = w + 22
        widths.Push(w)
        total = total + w
    end for
    total = total + 16 * (defs.Count() - 1)
    x = 1864 - total
    for i = 0 to defs.Count() - 1
        calAddFilterChip(g, x, 592, defs[i], widths[i])
        x = x + widths[i] + 16
    end for
end sub

sub calAddFilterChip(parent as object, x as integer, y as integer, def as object, w as integer)
    selected = m.calFilter = def.key
    bgC = "0x00000047"
    ringC = "0xFFFFFF1F"
    if selected
        bgC = "0xFFFFFF2E"
        ringC = "0xFFFFFF73"
    end if
    grp = uiGroup(x, y)
    bg = uiRound(0, 0, w, 48, 24, bgC)
    grp.appendChild(bg)
    ring = uiRing(0, 0, w, 48, 24, 2, ringC)
    grp.appendChild(ring)
    tx = 22
    if def.dot <> ""
        grp.appendChild(uiRound(tx, 18, 12, 12, 6, utCalStatusColor(def.dot)))
        tx = tx + 22
    end if
    lbl = calText(def.label, tx, 0, w - tx - 18, 48, 11.5, "semibold", "0xFFFFFFFF")
    grp.appendChild(lbl)
    parent.appendChild(grp)
    m.calFilterF.Push({
        node: grp, bg: bg, ring: ring, icon: invalid, lbl: lbl, lbl2: invalid, emptyDot: invalid,
        focusRing: invalid, idleRing: invalid,
        kind: "filter", zone: "filters", key: "cfilter-" + def.key, data: def.key, selected: selected, isToday: false,
        x: x, y: y, w: w, h: 48, cx: x + w / 2.0, cy: y + 24.0, idx: m.calFilterF.Count()
    })
end sub

' ------------------------------------------------------------ shelf

sub calBuildShelf()
    if m.calShelfGroup = invalid then return
    calClearGroup(m.calShelfGroup)
    calClearGroup(m.calShelfMsgGroup)
    m.calCardF = []
    if not m.loaded or m.calWeekLoading
        ' the shelf's loading row (the ribbon and the
        ' spotlight still render)
        calShelfMessage(true)
        return
    end if
    if m.calVisCards.Count() = 0
        calShelfMessage(false)
        return
    end if
    x = 156
    for each card in m.calVisCards
        calAddCard(m.calShelfGroup, x, 704, card)
        x = x + 496 + 32
    end for
    calClampScroll()
    m.calShelfGroup.translation = [-m.calShelfScroll, 0]
end sub

sub calShelfMessage(loading as boolean)
    g = m.calShelfMsgGroup
    if g = invalid then return
    if loading
        bs = CreateObject("roSGNode", "BusySpinner")
        bs.translation = [156, 832]
        bs.poster.uri = "pkg:/images/spinner.png"
        bs.poster.width = 44
        bs.poster.height = 44
        uiTint(bs.poster, m.theme.accent_light)
        g.appendChild(bs)
        g.appendChild(calText("Loading releases…", 224, 832, 700, 44, 14, "medium", "0xFFFFFFC7"))
    else
        g.appendChild(uiIcon("calendar_month", 156, 832, 44, "0xFFFFFF73"))
        g.appendChild(calText("Nothing out on this day for this filter. Pick another day, or All 7 Days.", 220, 832, 1500, 44, 14, "regular", "0xFFFFFFB3"))
    end if
end sub

sub calAddCard(parent as object, x as integer, y as integer, card as object)
    grp = uiGroup(x, y)
    grp.scaleRotateCenter = [248, 142]
    ' Panel2 ground under the art (Android's card
    ' colour; the art covers it when it loads)
    grp.appendChild(uiRound(0, 0, 496, 284, 24, m.theme.panel2))
    icName = "tv"
    if card.isMovie then icName = "movie"
    if card.cardArtUrl <> ""
        art = uiArt(card.cardArtUrl, 0, 0, 496, 284, 24, m.theme.card_raised)
        ' SoulSyncArtwork's fallback glyph, centred
        ' between the placeholder and the poster: it
        ' shows when there is no art or the art fails
        art.group.insertChild(uiIcon(icName, 224, 118, 48, m.theme.text_secondary), 1)
        grp.appendChild(art.group)
    else
        grp.appendChild(uiRound(0, 0, 496, 284, 24, m.theme.card_raised))
        grp.appendChild(uiIcon(icName, 224, 118, 48, m.theme.text_secondary))
    end if
    ' the lower-third scrim (Android's four stops,
    ' baked as grad_cal_scrim)
    grp.appendChild(uiGradient("grad_cal_scrim", 0, 0, 496, 284, "0x000000FF"))
    ' the status pill, top-left
    statusCol = utCalStatusColor(card.acq)
    shortTxt = utCalShortLabel(card.acq, card.hasProgress, card.progress)
    pw = 16 + 12 + 10 + uiTextWidth(shortTxt, 10, "bold") + 16
    pill = uiGroup(16, 16)
    pill.appendChild(uiRound(0, 0, pw, 36, 18, "0x000000AD"))
    pill.appendChild(uiRing(0, 0, pw, 36, 18, 2, thAlpha(statusCol, "8C")))
    pill.appendChild(uiRound(16, 12, 12, 12, 6, statusCol))
    pill.appendChild(calText(shortTxt, 38, 0, pw - 50, 36, 10, "bold", "0xFFFFFFFF"))
    grp.appendChild(pill)
    ' the date/time badge, top-right: the date (up to
    ' its comma) and the time when the whole week is
    ' on show, the time alone on a picked day
    badge = ""
    if m.calDay = ""
        dl = utCalDateLabel(card.dateKey, calToday())
        comma = instr(dl, ",")
        if comma > 0 then dl = left(dl, comma - 1)
        badge = dl
        if card.timeLabel <> ""
            if badge <> "" then badge = badge + " · "
            badge = badge + card.timeLabel
        end if
    else
        badge = card.timeLabel
    end if
    if badge <> ""
        bw = uiTextWidth(badge, 10, "semibold") + 28
        bgrp = uiGroup(496 - 16 - bw, 16)
        bgrp.appendChild(uiRound(0, 0, bw, 36, 12, "0x000000A3"))
        bgrp.appendChild(calText(badge, 14, 0, bw - 28, 36, 10, "semibold", "0xFFFFFFEB"))
        grp.appendChild(bgrp)
    end if
    ' the title and subtitle along the bottom
    grp.appendChild(calText(card.title, 22, 202, 452, 34, 14, "bold", "0xFFFFFFFF"))
    if card.subtitle <> ""
        grp.appendChild(calText(card.subtitle, 22, 240, 452, 26, 11, "regular", "0xFFFFFFC7"))
    end if
    ' the borders ride above everything: a hairline
    ' at rest, the white ring under focus
    idleRing = uiRing(0, 0, 496, 284, 24, 2, "0xFFFFFF1A")
    grp.appendChild(idleRing)
    focusRing = uiRing(0, 0, 496, 284, 24, 5, "0xFFFFFFFF")
    focusRing.visible = false
    grp.appendChild(focusRing)
    parent.appendChild(grp)
    m.calCardF.Push({
        node: grp, bg: invalid, ring: invalid, icon: invalid, lbl: invalid, lbl2: invalid, emptyDot: invalid,
        focusRing: focusRing, idleRing: idleRing,
        kind: "card", zone: "shelf", key: "ccard-" + card.key, data: card, selected: false, isToday: false,
        x: x, y: y, w: 496, h: 284, cx: x + 248.0, cy: y + 142.0, idx: m.calCardF.Count()
    })
end sub

' ------------------------------------------------------------ clock

sub calBuildClock()
    if m.calClockGroup = invalid then return
    calClearGroup(m.calClockGroup)
    txt = ""
    if m.clockLabel <> invalid then txt = m.clockLabel.text
    if txt = "" then return
    ' the live clock pill, top-right (Android's HUD:
    ' black 34%, a white 10% ring, 12x5 dp padding)
    w = uiTextWidth(txt, 13, "semibold") + 48
    grp = uiGroup(1920 - 48 - w, 36)
    grp.appendChild(uiRound(0, 0, w, 42, 21, "0x00000057"))
    grp.appendChild(uiRing(0, 0, w, 42, 21, 2, "0xFFFFFF1A"))
    lbl = calText(txt, 0, 0, w, 42, 13, "semibold", "0xFFFFFFEB")
    lbl.horizAlign = "center"
    grp.appendChild(lbl)
    m.calClockGroup.appendChild(grp)
end sub

' ------------------------------------------------------------ focus model

sub calPaintFocus(desc as dynamic, on as boolean)
    if desc = invalid then return
    if desc.kind = "card"
        if desc.focusRing <> invalid then desc.focusRing.visible = on
        if desc.idleRing <> invalid then desc.idleRing.visible = not on
        if on then desc.node.scale = [1.055, 1.055] else desc.node.scale = [1.0, 1.0]
        return
    end if
    ' the pills invert under focus: white ground, ink
    ' content (TvCalDayPill / TvCalChipPill /
    ' TvCalIconPill / TvCalFilterChip share the rule)
    if on
        bgC = "0xFFFFFFFF"
        ringC = "0xFFFFFFFF"
        fgC = m.theme.ink
    else if desc.selected and desc.kind = "filter"
        bgC = "0xFFFFFF2E"
        ringC = "0xFFFFFF73"
        fgC = "0xFFFFFFFF"
    else if desc.selected
        bgC = thAlpha(m.theme.accent, "57")
        ringC = thAlpha(m.theme.accent_light, "D9")
        fgC = "0xFFFFFFFF"
    else if desc.kind = "day" and desc.isToday
        bgC = "0xFFFFFF24"
        ringC = "0xFFFFFF59"
        fgC = "0xFFFFFFFF"
    else if desc.kind = "icon"
        bgC = "0x00000057"
        ringC = "0xFFFFFF24"
        fgC = "0xFFFFFFFF"
    else if desc.kind = "filter"
        bgC = "0x00000047"
        ringC = "0xFFFFFF1F"
        fgC = "0xFFFFFFFF"
    else if desc.kind = "day"
        bgC = "0x00000052"
        ringC = "0xFFFFFF1F"
        fgC = "0xFFFFFFFF"
    else
        bgC = "0x00000052"
        ringC = "0xFFFFFF24"
        fgC = "0xFFFFFFFF"
    end if
    if desc.bg <> invalid then gdTint(desc.bg, bgC)
    if desc.ring <> invalid then gdTint(desc.ring, ringC)
    if desc.kind = "icon"
        if desc.icon <> invalid then gdTint(desc.icon, fgC)
    else if desc.kind = "day"
        if desc.lbl <> invalid then desc.lbl.color = fgC
        if desc.lbl2 <> invalid
            if on then desc.lbl2.color = "0x334155FF" else desc.lbl2.color = "0xFFFFFFAD"
        end if
        if desc.emptyDot <> invalid
            if on then gdTint(desc.emptyDot, "0x0000002E") else gdTint(desc.emptyDot, "0xFFFFFF29")
        end if
    else if desc.kind = "chip"
        if desc.lbl <> invalid then desc.lbl.color = fgC
        if desc.lbl2 <> invalid
            if on then desc.lbl2.color = "0x475569FF" else desc.lbl2.color = "0xFFFFFFA6"
        end if
    else if desc.kind = "filter"
        if desc.lbl <> invalid then desc.lbl.color = fgC
    end if
end sub

sub calSetFocus(desc as dynamic, grab as boolean)
    if desc = invalid then return
    if m.calFocus <> invalid and m.calFocus.key <> desc.key then calPaintFocus(m.calFocus, false)
    m.calFocus = desc
    m.calFocusKey = desc.key
    m.calFocusZone = desc.zone
    m.calFocusIdx = desc.idx
    calPaintFocus(desc, true)
    if desc.zone = "shelf" then calScrollShelf(desc)
    if desc.kind = "card"
        ' the spotlight follows settled focus: the
        ' swap waits for focus to come to rest
        m.calPendKey = desc.data.key
        if m.calSettleTimer <> invalid
            m.calSettleTimer.control = "stop"
            m.calSettleTimer.control = "start"
        end if
    end if
    if grab then desc.node.setFocus(true)
end sub

sub onCalSettleTimer()
    if m.calPendKey = "" then return
    if m.calPendKey = m.calSpotKey then return
    m.calSpotKey = m.calPendKey
    if m.calChrome then calRenderSpotlight()
end sub

sub calScrollShelf(desc as object)
    sx = desc.x - m.calShelfScroll
    if sx < 156 then m.calShelfScroll = desc.x - 156
    if sx + desc.w > 1856 then m.calShelfScroll = desc.x + desc.w - 1856
    calClampScroll()
    if m.calShelfGroup <> invalid then m.calShelfGroup.translation = [-m.calShelfScroll, 0]
end sub

sub calClampScroll()
    n = m.calVisCards.Count()
    maxS = 0
    if n > 0 then maxS = 156 + n * 496 + (n - 1) * 32 + 72 - 1920
    if maxS < 0 then maxS = 0
    if m.calShelfScroll > maxS then m.calShelfScroll = maxS
    if m.calShelfScroll < 0 then m.calShelfScroll = 0
end sub

function calFindKey(key as string) as dynamic
    for each lst in [m.calRibbonF, m.calFilterF, m.calCardF]
        for each d in lst
            if d.key = key then return d
        end for
    end for
    return invalid
end function

function calFirstOf(lists as object) as dynamic
    for each lst in lists
        if lst.Count() > 0 then return lst[0]
    end for
    return invalid
end function

function calZoneIdx(lst as object, idx as integer) as dynamic
    if lst.Count() = 0 then return invalid
    if idx < 0 then idx = 0
    if idx >= lst.Count() then idx = lst.Count() - 1
    return lst[idx]
end function

function calZoneList(zone as string) as object
    if zone = "ribbon" then return m.calRibbonF
    if zone = "filters" then return m.calFilterF
    return m.calCardF
end function

sub calRestoreFocus()
    target = invalid
    if m.calFocusKey <> "" then target = calFindKey(m.calFocusKey)
    if target = invalid
        if m.calFocusZone = "shelf"
            target = calFirstOf([m.calCardF, m.calFilterF, m.calRibbonF])
        else if m.calFocusZone = "filters"
            target = calZoneIdx(m.calFilterF, m.calFocusIdx)
            if target = invalid then target = calFirstOf([m.calCardF, m.calRibbonF])
        else if m.calFocusZone = "ribbon"
            target = calZoneIdx(m.calRibbonF, m.calFocusIdx)
            if target = invalid then target = calFirstOf([m.calCardF, m.calFilterF])
        else
            ' focus starts on the first card, not on
            ' the ribbon (TvCinemaCalendar's
            ' firstCardFocus)
            target = calFirstOf([m.calCardF, m.calFilterF, m.calRibbonF])
        end if
    end if
    if target <> invalid then calSetFocus(target, true)
end sub

function calOnKey(key as string) as boolean
    if key = "back" then return false
    cur = m.calFocus
    if cur = invalid
        if key = "OK" or key = "up" or key = "down" or key = "left" or key = "right"
            calRestoreFocus()
            return true
        end if
        return false
    end if
    if key = "left" or key = "right"
        lst = calZoneList(cur.zone)
        ni = cur.idx
        if key = "left" then ni = ni - 1 else ni = ni + 1
        if ni < 0 or ni >= lst.Count() then return false
        calSetFocus(lst[ni], true)
        return true
    end if
    if key = "up" or key = "down"
        zones = ["ribbon", "filters", "shelf"]
        zi = 0
        for i = 0 to 2
            if zones[i] = cur.zone then zi = i
        end for
        if key = "up" then zi = zi - 1 else zi = zi + 1
        if zi < 0 or zi > 2 then return true
        lst = calZoneList(zones[zi])
        if lst.Count() = 0 then return true
        ' the nearest centre column in the next zone
        best = invalid
        bestD = 0.0
        for each d in lst
            dd = abs(d.cx - cur.cx)
            if best = invalid or dd < bestD
                best = d
                bestD = dd
            end if
        end for
        if best <> invalid then calSetFocus(best, true)
        return true
    end if
    if key = "OK"
        calActivate(cur)
        return true
    end if
    return false
end function

sub calActivate(desc as object)
    k = desc.key
    if k = "cprev"
        calShiftWeek(-7)
    else if k = "cnext"
        calShiftWeek(7)
    else if k = "ctoday"
        calJumpToday()
    else if k = "call"
        if m.calDay <> ""
            m.calDay = ""
            rebuildLines()
        end if
    else if desc.kind = "day"
        ' a day pill toggles: the picked day again
        ' goes back to the whole week
        if m.calDay = desc.data then m.calDay = "" else m.calDay = desc.data
        rebuildLines()
    else if desc.kind = "filter"
        if m.calFilter <> desc.data
            m.calFilter = desc.data
            rebuildLines()
        end if
    else if desc.kind = "card"
        openCalendarModal(desc.data)
    end if
end sub

' ------------------------------------------------------------ week navigation

' CalendarScreen's onShiftWeek / onJumpToday: the
' window moves, the day selection resets (a jump
' selects today), and the week's reads fire again —
' the same load the screen opened with
sub calShiftWeek(delta as integer)
    calLoadWeek(utIsoAddDays(m.calWeekStart, delta), "")
end sub

sub calJumpToday()
    t = calToday()
    calLoadWeek(utIsoAddDays(t, -5), t)
end sub

sub calLoadWeek(newStart as string, newDay as string)
    if newStart = m.calWeekStart
        ' the same window (a Today jump from the
        ' opening week): only the selection moves —
        ' Android's load keys on the week start, so
        ' nothing refetches
        if m.calDay <> newDay
            m.calDay = newDay
            rebuildLines()
        end if
        return
    end if
    m.calWeekStart = newStart
    m.calDay = newDay
    ' the old week's followed set must never merge
    ' into the new week; the entries themselves stay
    ' until the new read lands (Android keeps its
    ' lists across the reload, with the shelf on its
    ' loading row). The render reads a held snapshot
    ' of the outgoing week's entries until the swap,
    ' so the spotlight and ribbon dots never show
    ' the hybrid merge — a shift fired mid-shift
    ' keeps the original hold (the live set is
    ' already a hybrid then)
    if not m.calWeekLoading then m.calHeldEntries = m.calEntries
    m.calFollowed = invalid
    m.calWeekLoading = true
    fireApi("ccal", "get", "/api/video/calendar?start=" + newStart + "&days=7&scope=watchlist", "")
    fireApi("cfol", "get", "/api/video/calendar/followed?start=" + newStart + "&days=7", "")
    fireApi("copt", "get", "/api/video/requests/options", "")
    rebuildLines()
end sub

' ------------------------------------------------------------ logos

' the spotlight's TMDB wordmarks: every distinct
' logoKey in the week is asked for in Android's
' chunk pattern (utCalLogoBatches); the calls run
' one at a time (the screen's epoch guard drops a
' same-tag answer that lands after a newer call was
' fired) and the answers wait, resolved, in
' m.calLogos
sub calPrefetchLogos()
    cards = utCalTvCards(m.calEntries, m.baseUrl)
    keys = []
    seen = {}
    for each c in cards
        k = c.logoKey
        if k <> "" and not seen.DoesExist(k) and not m.calLogos.DoesExist(k) and not m.calLogoAsked.DoesExist(k)
            seen[k] = true
            keys.Push(k)
        end if
    end for
    if keys.Count() = 0 then return
    for each b in utCalLogoBatches(keys)
        m.calLogoQueue.Push(b)
        for each k in b.Split(",")
            m.calLogoAsked[k] = true
        end for
    end for
    calFireLogoBatch()
end sub

sub calFireLogoBatch()
    if m.calLogoFlying then return
    if m.calLogoQueue.Count() = 0 then return
    items = m.calLogoQueue[0]
    rest = []
    for i = 1 to m.calLogoQueue.Count() - 1
        rest.Push(m.calLogoQueue[i])
    end for
    m.calLogoQueue = rest
    m.calLogoFlying = true
    ' the batch's keys ride along so its answer can
    ' un-ask the ones it yields no logo for
    m.calLogoBatchKeys = items.Split(",")
    fireApi("clogo", "get", "/api/player/logos?items=" + items, "")
end sub

sub openCalendarModal(card as object)
    body = []
    body.Push(card.subtitle)
    if card.timeLabel <> "" then body.Push(card.timeLabel)
    body.Push(utCalStatusLabel(card.acq, card.hasProgress, card.progress, true))
    if card.overview <> "" then body.Push(card.overview)
    stops = []
    today = calToday()
    if card.isMovie
        mv = card.mv
        key = utCalRequestKey(true, mv.tmdbId, 0, 0)
        canReq = utCalCanRequest(m.calRequestMode, mv.acq, mv.effectiveDate, today, mv.tmdbId > 0)
        if canReq
            lbl = "Request"
            if m.calRequestMode = "download" then lbl = "Get"
            if m.calReqState.DoesExist(key)
                if m.calReqState[key] = "done" then lbl = "Requested" else lbl = "Error - tap to retry"
            end if
            stops.Push({ label: lbl, action: "crequest", data: card })
        end if
        if mv.hasLibrary
            stops.Push({ label: "Open movie", action: "copenmovie", data: card })
        end if
    else
        ep = card.ep
        key = ""
        if ep.hasResolvedTmdb then key = utCalRequestKey(false, ep.resolvedTmdb, ep.seasonNumber, ep.episodeNumber)
        canReq = key <> "" and utCalCanRequest(m.calRequestMode, ep.acq, ep.airDate, today, ep.hasResolvedTmdb)
        if canReq
            lbl = "Request"
            if m.calRequestMode = "download" then lbl = "Get"
            if m.calReqState.DoesExist(key)
                if m.calReqState[key] = "done" then lbl = "Requested" else lbl = "Error - tap to retry"
            end if
            stops.Push({ label: lbl, action: "crequest", data: card })
        end if
        if ep.hasShowId and not ep.notInLibrary
            stops.Push({ label: "Go to episode", action: "copenshow", data: card })
        end if
    end if
    stops.Push({ label: "Close", action: "close", data: invalid })
    openModal({ title: card.title, bodyLines: body, stops: stops })
end sub

sub activateCalendarModalStop(stp as object)
    card = stp.data
    if stp.action = "crequest"
        getFlag = m.calRequestMode = "download"
        if card.isMovie
            mv = card.mv
            m.pendingReqKey = utCalRequestKey(true, mv.tmdbId, 0, 0)
            yr = ""
            if mv.hasYear then yr = iplIntStr(mv.year)
            fireApi("creq", "post", "/api/video/requests", utCalRequestBody("movie", mv.tmdbId, mv.title, yr, -1, -1, getFlag))
        else
            ep = card.ep
            m.pendingReqKey = utCalRequestKey(false, ep.resolvedTmdb, ep.seasonNumber, ep.episodeNumber)
            ttl = ep.showTitle + " · S" + iplIntStr(ep.seasonNumber) + "E" + iplIntStr(ep.episodeNumber)
            fireApi("creq", "post", "/api/video/requests", utCalRequestBody("episode", ep.resolvedTmdb, ttl, "", ep.seasonNumber, ep.episodeNumber, getFlag))
        end if
        closeModal()
    else if stp.action = "copenmovie"
        closeModal()
        m.top.navigateRequest = { destination: "MovieDetail", id: iplIntStr(card.mv.effectiveLibraryId) }
    else if stp.action = "copenshow"
        closeModal()
        m.top.navigateRequest = { destination: "ShowDetail", id: iplIntStr(card.ep.showId), season: card.ep.seasonNumber, episode: card.ep.episodeNumber }
    end if
end sub

' ------------------------------------------------------------ watchlist

sub onWatchlistResult(tag as string, outcome as string, data as dynamic)
    ok = outcome = "success" and data <> invalid
    if tag = "wlist"
        if ok
            parsed = utParseWatchlist(data)
            if parsed <> invalid
                m.wlItems = parsed
                needsCatalog = false
                for each item in parsed
                    if (item.itemType = "movie" or item.itemType = "show") and item.meta.title = "" then needsCatalog = true
                end for
                if needsCatalog
                    fireApi("wcat", "get", "/api/player/video-catalog", "")
                end if
            else
                m.wlFailed = true
            end if
        else
            m.wlFailed = true
        end if
    else if tag = "wcat"
        if ok
            ' The decode + title maps moved to the
            ' UtilityBuildTask: settle() rides the
            ' build's completion (onWatchlistBuildDone)
            ' instead of this return.
            startWatchlistBuild(data)
            return
        end if
    else if tag = "wdel"
        return
    end if
    settle(tag)
end sub

sub startWatchlistBuild(data as dynamic)
    if m.buildTask <> invalid
        ' Guard the shared slot like buildGuideChannels
        ' does: never leave a predecessor running untracked.
        m.buildTask.control = "STOP"
        m.top.removeChild(m.buildTask)
        m.buildTask = invalid
    end if
    task = CreateObject("roSGNode", "UtilityBuildTask")
    if task = invalid
        ' No task: fall back to the old inline decode
        ' rather than never settling the tag.
        applyWatchlistCatalog(hmDecodeCatalog(data))
        settle("wcat")
        return
    end if
    m.top.appendChild(task)
    task.observeField("done", "onWatchlistBuildDone")
    task.mode = "watchlist"
    task.catalogData = data
    m.buildTask = task
    task.control = "RUN"
end sub

sub onWatchlistBuildDone(event as object)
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
    ' Settle before the revocation bail: the tag must drain
    ' from m.pending either way, or finishLoad never fires
    ' and the page wedges on its loading state.
    if m.revoked
        settle("wcat")
        return
    end if
    if task.movieTitles <> invalid then m.wlMovieTitles = task.movieTitles
    if task.showTitles <> invalid then m.wlShowTitles = task.showTitles
    settle("wcat")
end sub

' The pre-task title-map build, kept as the no-task
' fallback.
sub applyWatchlistCatalog(cat as dynamic)
    if cat <> invalid
        for each mv in cat.movies
            m.wlMovieTitles[mv.idStr] = mv.title
        end for
        for each sh in cat.shows
            m.wlShowTitles[sh.idStr] = sh.title
        end for
    end if
end sub

sub renderWatchlist()
    if m.wlItems.Count() = 0
        usAddText("Nothing saved yet", true)
        usAddText("Movies, shows and videos you save show up here.", false)
        return
    end if
    chips = []
    for each wt in utWatchlistTabs(m.wlItems)
        chips.Push({ label: wt.label, selected: m.wlTab = wt.key, action: "wtab", data: wt.key })
    end for
    usAddChips(chips)
    sortLbl = "Recently added"
    if m.wlByTitle then sortLbl = "A to Z"
    layoutLbl = "List"
    if m.wlGrid then layoutLbl = "Grid"
    usAddChips([
        { label: sortLbl, selected: false, action: "wsort", data: "" },
        { label: layoutLbl, selected: false, action: "wlayout", data: "" }
    ])
    visible = utWatchlistVisible(m.wlItems, m.wlTab, m.wlByTitle, m.wlMovieTitles, m.wlShowTitles)
    if visible.Count() = 0
        usAddText("Nothing saved yet", false)
        return
    end if
    if m.wlGrid
        i = 0
        while i < visible.Count()
            rowItems = []
            for j = 0 to 5
                if i + j < visible.Count() then rowItems.Push(visible[i + j])
            end for
            usAddGridRow(rowItems)
            i = i + 6
        end while
    else
        for each item in visible
            buttons = [{ label: "✕", action: "wremove", data: item }]
            usAddCard({
                art: utWatchlistArt(item, m.baseUrl),
                title: utWatchlistTitle(item, m.wlMovieTitles, m.wlShowTitles),
                line1: utWatchlistSubtitle(item.itemType), line2: "",
                mainAction: "wcard", mainData: item, buttons: buttons
            })
        end for
    end if
end sub

sub usAddGridRow(items as object)
    stops = []
    y = m.yCursor
    x = 93
    for each item in items
        g = CreateObject("roSGNode", "Group")
        g.translation = [x, y]
        bg = usMkRect(222, 268, "0xFFFFFF0D")
        g.appendChild(bg)
        art = utWatchlistArt(item, m.baseUrl)
        if art <> ""
            p = CreateObject("roSGNode", "Poster")
            rkArt(p, art)
            p.width = 198
            p.height = 196
            p.loadDisplayMode = "scaleToFill"
            p.translation = [12, 10]
            g.appendChild(p)
        end if
        lbl = usMkLabel(utWatchlistTitle(item, m.wlMovieTitles, m.wlShowTitles), "font:SmallBoldSystemFont", "0xFFFFFFFF", 198, 52)
        lbl.translation = [12, 212]
        g.appendChild(lbl)
        m.rowsGroup.appendChild(g)
        stops.Push({ x: x, y: y, w: 222, h: 268, bg: bg, baseColor: "0xFFFFFF0D", action: "wcard", data: item })
        x = x + 234
    end for
    usPushLine(stops, 268)
end sub

sub activateWatchlistStop(stp as object)
    a = stp.action
    if a = "wtab"
        m.wlTab = stp.data
        m.lineIdx = 0
        m.stopIdx = 0
        rebuildLines()
    else if a = "wsort"
        m.wlByTitle = not m.wlByTitle
        rebuildLines()
    else if a = "wlayout"
        m.wlGrid = not m.wlGrid
        rebuildLines()
    else if a = "wremove"
        item = stp.data
        kept = []
        for each it in m.wlItems
            if not (it.itemType = item.itemType and it.itemId = item.itemId) then kept.Push(it)
        end for
        m.wlItems = kept
        fireApi("wdel", "delete", "/api/player/watchlist?item_type=" + hmUrlEncode(item.itemType) + "&item_id=" + hmUrlEncode(item.itemId), "")
        rebuildLines()
    else if a = "wcard"
        nav = utWatchlistNav(stp.data)
        if nav <> invalid then m.top.navigateRequest = nav
    end if
end sub

' ------------------------------------------------------------ watching now

sub onWatchingResult(tag as string, outcome as string, data as dynamic)
    ok = outcome = "success" and data <> invalid
    if tag = "ppresence"
        if ok
            parsed = utParsePresence(data)
            if parsed <> invalid then m.watchPresence = parsed
        end if
    else if tag = "pparties"
        if ok
            parsed = utParseParties(data)
            if parsed <> invalid then m.watchParties = parsed
        end if
    else if tag = "ptogether"
        if ok
            parsed = utParseTogether(data)
            if parsed <> invalid then m.watchTogether = parsed
        end if
    else if tag = "pjoin"
        if m.pendingJoinPlay <> invalid
            m.top.playRequest = m.pendingJoinPlay
            m.pendingJoinPlay = invalid
        end if
        return
    end if
    settle(tag)
end sub

sub renderWatching()
    sessions = []
    sharing = true
    if m.watchPresence <> invalid
        sessions = m.watchPresence.sessions
        sharing = m.watchPresence.sharing
    end if
    m.metaLabel.text = utWatchSummary(sessions, m.watchParties, sharing)
    usAddChips([{ label: "Start a watch party", selected: false, action: "wpartycreate", data: "" }])
    ' TV face: the sharing-off notice is a suffix on the
    ' summary line above (utWatchSummary), not its own
    ' card — the card wording is the phone face's.
    if sessions.Count() > 0
        usAddSection("Playing now")
        for each s in sessions
            art = hmResolveArtwork(m.baseUrl, s.resolvedArtwork)
            buttons = []
            det = utWatchingDetails(s)
            if det <> invalid then buttons.Push({ label: "Details", action: "wsessiondetails", data: det })
            usAddCard({
                art: art, title: s.resolvedTitle,
                line1: utWatchStatus(s), line2: s.resolvedSubtitle,
                right: utWatchTimeLine(s.resolvedPosition, s.hasResolvedDuration, s.resolvedDuration),
                mainAction: "wsession", mainData: s, buttons: buttons
            })
        end for
    end if
    if m.watchParties.Count() > 0
        usAddSection("Watch parties")
        for each p in m.watchParties
            art = hmResolveArtwork(m.baseUrl, p.meta.backdrop)
            if art = "" then art = hmResolveArtwork(m.baseUrl, p.meta.artwork)
            usAddCard({
                art: art, title: p.title,
                line1: utPartySubtitle(p), line2: utPartyPrimary(p),
                right: utPartyStatus(p, nowSec() * 1.0),
                mainAction: "wparty", mainData: p, buttons: []
            })
        end for
    end if
    if m.watchTogether.Count() > 0
        usAddSection("Finish together")
        for each t in m.watchTogether
            sub1 = ""
            if t.mine <> invalid and t.others.Count() > 0
                sub1 = "You left off at " + utWatchClock(t.mine.position)
            end if
            usAddCard({
                art: hmResolveArtwork(m.baseUrl, t.artwork), title: t.title,
                line1: sub1, line2: "",
                mainAction: "wtogether", mainData: t, buttons: []
            })
        end for
    end if
    if sessions.Count() = 0 and m.watchParties.Count() = 0 and m.watchTogether.Count() = 0
        usAddText("Nothing playing right now", false)
    end if
end sub

sub activateWatchingStop(stp as object)
    a = stp.action
    if a = "wpartycreate"
        ' the party create surface is its own deferred
        ' study (see watching-now.md); the shell stub
        ' stands in.
        m.top.navigateRequest = { destination: "WatchPartyCreate" }
    else if a = "wsession"
        s = stp.data
        resume = int(s.resolvedPosition * 1000.0)
        if resume < 0 then resume = 0
        m.top.playRequest = { itemType: s.itemType, itemId: s.itemId, resumeMs: resume * 1&, streamUrl: "", startIntent: "watch" }
    else if a = "wsessiondetails"
        m.top.navigateRequest = stp.data
    else if a = "wparty"
        p = stp.data
        if p.status = "playing" or p.status = "paused"
            resume = int(p.livePosition * 1000.0)
            if resume < 0 then resume = 0
            req = { itemType: p.itemType, itemId: p.itemId, resumeMs: resume * 1&, streamUrl: "", startIntent: "watch", partyId: p.id }
            if p.isMember
                m.top.playRequest = req
            else
                m.pendingJoinPlay = req
                fireApi("pjoin", "post", "/api/player/parties/" + hmUrlEncode(p.id) + "/join", "{""ready"":true,""rsvp"":false}")
            end if
        else
            ' the party room is its own deferred surface.
            m.top.navigateRequest = { destination: "WatchPartyRoom", id: p.id }
        end if
    else if a = "wtogether"
        t = stp.data
        resume = 0&
        if t.mine <> invalid then resume = int(t.mine.position * 1000.0) * 1&
        m.top.playRequest = { itemType: t.itemType, itemId: t.itemId, resumeMs: resume, streamUrl: "", startIntent: "watch" }
    end if
end sub

' ------------------------------------------------------------ notifications

sub onNotifyResult(tag as string, outcome as string, data as dynamic)
    ok = outcome = "success" and data <> invalid
    if tag = "nfeed"
        if ok
            feed = utParseNotifyFeed(data)
            m.notifyItems = utNotifySortDesc(feed.items)
        else
            m.notifyFailed = true
        end if
    else if tag = "nread" or tag = "nreadall" or tag = "ndel"
        return
    end if
    settle(tag)
end sub

function notifyUnreadCount() as integer
    n = 0
    for each item in m.notifyItems
        if not item.read then n = n + 1
    end for
    return n
end function

sub renderNotifications()
    if m.notifyFailed and m.notifyItems.Count() = 0
        usAddText("Couldn't load notifications.", true)
        return
    end if
    unread = notifyUnreadCount()
    if unread > 0
        m.metaLabel.text = iplIntStr(unread) + " unread"
    else
        m.metaLabel.text = "You're all caught up"
    end if
    chips = []
    if unread > 0 then chips.Push({ label: "Mark all read", selected: false, action: "nmarkall", data: "" })
    chips.Push({ label: "Settings", selected: false, action: "nsettings", data: "" })
    usAddChips(chips)
    if m.notifyItems.Count() = 0
        usAddText("Nothing yet", true)
        usAddText("New episodes, films worth watching and finished requests show up here.", false)
        return
    end if
    ns = nowSec()
    ' the New (unread) partition first, then Earlier —
    ' the screen's stable partition of the id-desc list
    ordered = []
    for each item in m.notifyItems
        if not item.read then ordered.Push(item)
    end for
    for each item in m.notifyItems
        if item.read then ordered.Push(item)
    end for
    section = ""
    for each item in ordered
        want = "Earlier"
        if not item.read then want = "New"
        if want <> section
            section = want
            usAddSection(section)
        end if
        ago = utNotifyAgo(item.createdAt, ns)
        line1 = utNotifyKindLabel(item.kind)
        if ago <> "" then line1 = line1 + " · " + ago
        buttons = [{ label: "✕", action: "nremove", data: item }]
        usAddCard({
            art: hmResolveArtwork(m.baseUrl, item.image), title: item.title,
            line1: line1, line2: item.body,
            mainAction: "nitem", mainData: item, buttons: buttons
        })
    end for
end sub

sub activateNotifyStop(stp as object)
    a = stp.action
    if a = "nmarkall"
        for each item in m.notifyItems
            item.read = true
        end for
        fireApi("nreadall", "post", "/api/player/notifications/read", "{""all"":true}")
        rebuildLines()
    else if a = "nsettings"
        m.top.navigateRequest = { destination: "Settings" }
    else if a = "nremove"
        item = stp.data
        wasUnread = not item.read
        kept = []
        for each it in m.notifyItems
            if it.id <> item.id then kept.Push(it)
        end for
        m.notifyItems = kept
        fireApi("ndel", "delete", "/api/player/notifications/" + vxLongToStr(item.id), "")
        if wasUnread
            ' deleting from New also reports the read
            ' (the onRead asymmetry, notifications.md)
            fireApi("nread", "post", "/api/player/notifications/read", utMarkReadBody([item.id]))
        end if
        rebuildLines()
    else if a = "nitem"
        item = stp.data
        if not item.read
            item.read = true
            fireApi("nread", "post", "/api/player/notifications/read", utMarkReadBody([item.id]))
        end if
        if item.link <> ""
            route = utRouteFor(item.link)
            if route <> invalid then emitRoute(route)
        end if
        rebuildLines()
    end if
end sub

' ------------------------------------------------------------ ratings

sub onRatingsResult(tag as string, outcome as string, data as dynamic)
    ok = outcome = "success" and data <> invalid
    if tag = "rpage"
        if ok
            page = utParseRatingsPage(data)
            if page <> invalid
                m.ratingRows = page.ratings
                m.ratingsHavePage = true
                if m.ratingKind = "" then m.ratingCounts = page.counts
            else if not m.ratingsHavePage
                ' an undecodable page is a failed fetch
                m.ratingFailed = true
            end if
        else
            if not m.ratingsHavePage then m.ratingFailed = true
        end if
    end if
    settle(tag)
end sub

sub renderRatings()
    if m.ratingFailed and not m.ratingsHavePage
        usAddText("Couldn't load your ratings", true)
        return
    end if
    chips = []
    for each pill in utRatingPills(m.ratingCounts)
        chips.Push({ label: pill.label, selected: m.ratingKind = pill.key, action: "rkind", data: pill.key })
    end for
    usAddChips(chips)
    sortChips = []
    for each s in utRatingSorts()
        sortChips.Push({ label: s.label, selected: m.ratingSort = s.key, action: "rsort", data: s.key })
    end for
    usAddChips(sortChips)
    if m.ratingRows.Count() = 0
        if m.ratingKind <> ""
            usAddText("Nothing rated here yet", true)
        else
            usAddText("Nothing rated yet", true)
        end if
        return
    end if
    ns = nowSec()
    for each row in m.ratingRows
        stars = ""
        for i = 0 to 4
            if utStarsFill(row.rating, i) >= 0.5 then stars = stars + "★" else stars = stars + "☆"
        end for
        line2 = ""
        if row.hasReview and not row.reviewSpoiler and hmTrim(row.reviewBody) <> ""
            line2 = chr(8220) + row.reviewBody + chr(8221)
        end if
        artW = 46
        if utRatingSquareKind(row.itemType) then artW = 82
        usAddCard({
            art: hmResolveArtwork(m.baseUrl, row.artwork), artW: artW,
            title: row.title,
            line1: utRatingSubtitle(row), line2: line2,
            right: stars + "  " + utRatingAge(row.ratedAt, ns),
            mainAction: "rrow", mainData: row, buttons: []
        })
    end for
end sub

sub activateRatingsStop(stp as object)
    a = stp.action
    if a = "rkind"
        if m.ratingKind <> stp.data
            m.ratingKind = stp.data
            m.lineIdx = 0
            m.stopIdx = 0
            fireApi("rpage", "get", utRatingPath(m.ratingKind, m.ratingSort), "")
        end if
    else if a = "rsort"
        if m.ratingSort <> stp.data
            m.ratingSort = stp.data
            fireApi("rpage", "get", utRatingPath(m.ratingKind, m.ratingSort), "")
        end if
    else if a = "rrow"
        href = utHrefFor(stp.data)
        if href <> ""
            route = utRouteFor(href)
            if route <> invalid then emitRoute(route)
        end if
    end if
end sub
