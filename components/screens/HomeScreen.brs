' HomeScreen — the TV player Home.
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of TvSpotlightHome.kt + the home load
' in HomeScreen.kt, Android main dece11d (0.8.4) — NOT of the
' page study, which described the phone app. Where the study
' and the code disagreed, the code won (see the milestone
' report for the full list).
' DIVERGENCE (marked, at the sites): the spotlight follows
' focus immediately where Android debounces through
' TvFocusSettle (Roku focus moves in discrete presses, so
' there is nothing to settle); the ambient canvas stays the
' canvas token where Android extracts a hue from the focused
' card's art (extractCinemaAmbientColor needs bitmap pixels
' BrightScript cannot read); tiles get the white focus ring
' without Android's 1.06x scale + shadow (no shadow primitive;
' the ring carries the read).
'
' Shape: a pinned spotlight stage (top ~45%) showing the
' FOCUSED card's backdrop, logo-or-title, subtitle, meta chips,
' rating, content rating, overview and cast over an ambient
' canvas; shelves of tiles below. No billboard, no rotation,
' no QuickJump strip, no Customize footer on TV.
'
' Feed construction lives in source/player/homelogic.brs as
' pure functions; this file owns load orchestration, rendering
' and the focus/scroll model.
'
' Load model (current HomeScreen.kt): a primary trio (continue,
' catalog, layout) gates the screen; a secondary batch
' (watchlist, recent albums, collections, podcast subs,
' audiobooks, discover playlists) lands progressively and is
' skipped when under 180 s old; Home revalidates every 60 s
' while on screen. A 401 unpairs ONLY when its body carries a
' revocation marker (ApiTask maps that to "unauthorized"), and
' revocation is honored in EVERY load path, as in
' loadHomeData: the catalog's in the full and revalidation
' paths, and Continue Watching's in the cached fast path (the
' one place Android checks it there); the unpair fires once.
'
' Geometry: Android TV dp x 1.5 onto the 1620x1080 content
' area. SceneGraph limits, flagged not hidden: no rounded
' corners, gradients, or shadows (layered rectangles stand
' in), no bitmap color extraction (the ambient canvas stays
' the canvas token; Android extracts a hue from the focused
' card's art — TODO(unknown): no pixel access on Roku), no
' Material icons (text glyphs stand in), Poster scaleToFill
' where Compose crops.
'
' Focus (TvSpotlightHome): tiles scale-free here — the focused
' tile gets a 2.5 dp white border ring (Android also scales
' 1.06x with a drop shadow; a SceneGraph group scale around
' the focused tile is possible but the ring is the readable
' treatment, scale omitted). Focus is remembered per session
' (TvFocusMemory's "home" anchor): returning to Home lands on
' the remembered card.
'
' TODO(milestone: context menu): Android opens a card's menu
' by long-press; Roku maps it to the Options (*) key. The
' shared context-menu component is a later milestone — the
' Options key is claimed here so the mapping is not lost.
' TODO(milestone: social/ratings): the always-on SentToYou
' (shares) and ReviewedOnServer (ratings) rows render nothing
' until those subsystems exist; hmBuildShelves notes it too.
' TODO(milestone: notifications): the HUD bell is not drawn;
' the clock pill is.
'
' Theme: the profile's theme AA (source/player/theme.brs)
' is derived from this screen's own settings fetch, the
' way the layout is; every settings landing re-derives it
' and the built surfaces re-render from it (buildContent
' on a data landing, applyTheme for the static chrome) —
' PlayerShell's applyAccent / applyCanvas recomposition,
' SceneGraph style. The spotlight's text stays white and
' white-alpha over the backdrop, as TvSpotlightHome draws
' it; the canvas the backdrop feathers into, the tiles'
' ground and border, the progress fill and the rating
' star's color are the theme's.

sub init()
    m.pageGroup = m.top.findNode("pageGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.editor = m.top.findNode("editor")
    m.hudGroup = m.top.findNode("hudGroup")
    m.bellFocused = false
    m.ambient = "0x161326FF"
    m.canvasRect = m.top.findNode("canvasRect")
    m.skeletonRects = []
    for i = 0 to m.loadingGroup.getChildCount() - 1
        m.skeletonRects.Push(m.loadingGroup.getChild(i))
    end for
    m.pageGroup.clippingRect = [0, 0, 1920, 1080]

    m.editor.observeField("saveEvent", "onEditorSave")
    m.editor.observeField("resetEvent", "onEditorReset")
    m.editor.observeField("dismissEvent", "onEditorDismiss")

    m.refreshTimer = CreateObject("roSGNode", "Timer")
    m.refreshTimer.duration = 60
    m.refreshTimer.repeat = true
    m.refreshTimer.observeField("fire", "onRefreshTimer")
    m.top.appendChild(m.refreshTimer)
    ' a Home whose catalog didn't come asks again after a few seconds,
    ' not at the next minute
    m.soonTimer = CreateObject("roSGNode", "Timer")
    m.soonTimer.repeat = false
    m.soonTimer.observeField("fire", "onSoonTimer")
    m.top.appendChild(m.soonTimer)
    m.soonTries = 0
    m.homeReleased = false
    m.top.observeField("visible", "onHomeVisible")
    ' the session's catalog store (CatalogStoreTask): when it exists
    ' Home never fetches or decodes the catalog itself
    m.store = invalid
    if m.global.hasField("catalogStore") then m.store = m.global.catalogStore
    if m.store <> invalid then m.store.observeField("homeOut", "onStoreHome")
    m.storeSeq = 0
    m.storeReqId = ""

    ' secondary calls land one by one: rebuild once for the batch, not
    ' once per call (each rebuild is hundreds of nodes)
    m.rebuildTimer = CreateObject("roSGNode", "Timer")
    m.rebuildTimer.duration = 0.3
    m.rebuildTimer.repeat = false
    m.rebuildTimer.observeField("fire", "onRebuildTimer")
    m.top.appendChild(m.rebuildTimer)

    ' the longest Home waits on the secondary batch before its one
    ' redraw over the saved rows
    m.waitTimer = CreateObject("roSGNode", "Timer")
    m.waitTimer.duration = 2.5
    m.waitTimer.repeat = false
    m.waitTimer.observeField("fire", "endWaitSecondary")
    m.top.appendChild(m.waitTimer)

    ' with nothing saved to draw, Home paints what it has as answers
    ' land (Continue Watching, music, playlists...) while the catalog
    ' is fetched and decoded: one redraw per burst of answers
    m.earlyTimer = CreateObject("roSGNode", "Timer")
    m.earlyTimer.duration = 0.25
    m.earlyTimer.repeat = false
    m.earlyTimer.observeField("fire", "onEarlyTimer")
    m.top.appendChild(m.earlyTimer)

    ' with nothing saved on screen, a slow Continue Watching or layout
    ' (12 s each on a busy server, Dec 16 2026) no longer holds the
    ' catalog's rows back: past this the build goes ahead without them
    ' and they rebuild Home when they land
    m.trioTimer = CreateObject("roSGNode", "Timer")
    m.trioTimer.duration = 3
    m.trioTimer.repeat = false
    m.trioTimer.observeField("fire", "onTrioTimer")
    m.top.appendChild(m.trioTimer)

    ' Favorite Channels: what's on moves on, so the row asks again
    ' every 90 s while Home is up (and 2 s after a 202 / 503)
    m.favTimer = CreateObject("roSGNode", "Timer")
    m.favTimer.duration = 90
    m.favTimer.repeat = false
    m.favTimer.observeField("fire", "onFavTimer")
    m.top.appendChild(m.favTimer)

    m.clockTimer = CreateObject("roSGNode", "Timer")
    m.clockTimer.duration = 15
    m.clockTimer.repeat = true
    m.clockTimer.observeField("fire", "onClockTimer")
    m.top.appendChild(m.clockTimer)

    ' the motion engine (animlogic.brs, docs/motion-study.md)
    anInit()
    m.anTimer.observeField("fire", "anTimerFired")
    m.spotlightKey = ""
    m.stageFrontNode = invalid
    m.stageOutNode = invalid
    m.stageArt = ""
    m.stageInfoOld = invalid
    ' the hero's muted clip (HomeHero.brs, herologic.brs)
    heroInit()

    resetState()
    applyTheme()
    updateClock()
    m.clockTimer.control = "start"
end sub

' The static chrome re-rendered from the theme: the
' canvas under everything, the skeleton's card blocks
' while the trio loads, the clock's text. The dynamic
' surfaces (stage, shelves, tiles) read m.theme as
' buildContent builds them.
sub applyTheme()
    ' the canvas is the ambient the backdrop feathers into (android's
    ' fallback hue: roku can't sample the art)
    if m.canvasRect <> invalid then m.canvasRect.color = m.ambient
    updateClock()
end sub

sub resetState()
    m.started = false
    m.loading = false
    m.loaded = false
    m.editorOpen = false
    m.revoked = false
    m.baseUrl = ""
    m.screenId = ""
    m.settings = hmDefaultSettings()
    m.theme = thDefaultTheme()
    m.layout = hmDefaultLayout()
    m.layoutShared = true
    m.layoutCatalog = { version: 1, rows: [] }
    m.continueItems = []
    ' the decoded catalog lives on the build task's thread; the
    ' screen keeps only hmCatalogSummary (libraries, genres, counts)
    m.catalogSummary = hmCatalogSummary(invalid)
    ' HomeBuildTask state: the catalog decode / copies /
    ' shelves build runs on a Task thread (see buildContent).
    ' pendingCatalogData is a parsed catalog body waiting for
    ' the task to decode it; it is consumed by the next build.
    ' A build still in flight belongs to the old profile:
    ' stop it and drop it, or its completion would draw the
    ' old profile's shelves over the new one's load.
    if m.buildTask <> invalid
        m.buildTask.control = "STOP"
        m.top.removeChild(m.buildTask)
    end if
    m.buildTask = invalid
    m.buildBusy = false
    m.homeReleased = false
    m.buildDirty = false
    m.buildPreserve = false
    m.buildHadData = false
    m.pendingCatalogData = invalid
    m.firstDrawDone = false
    m.openEditorDeferred = false
    m.watchlist = []
    m.albums = []
    m.podcasts = []
    m.books = []
    m.collections = []
    m.discover = []
    m.favChannels = []
    m.favRaw = invalid
    m.favSig = ""
    m.favRetries = 0
    if m.favTimer <> invalid then m.favTimer.control = "stop"
    m.logos = {}
    m.logoRequested = {}
    m.enrichCache = {}
    m.enrichPending = ""
    m.catalogCache = invalid
    m.catalogCacheAt = 0
    m.catalogCacheBase = ""
    m.catalogHash = ""
    m.pendingBody = ""
    m.secondaryAt = 0
    m.pendingCount = 0
    m.results = {}
    m.refreshPending = 0
    m.shelves = []
    ' the shelves json on screen (the build skips an identical redraw)
    ' and the saved copy a launch draws from before the network answers
    m.drawnSig = ""
    m.summarySig = ""
    m.storeReqId = ""
    m.snapPath = ""
    m.snapDrawn = false
    m.earlyDrawn = false
    m.lateTrio = {}
    m.waitSecondary = false
    m.secondaryPending = 0
    m.logoQueue = []
    m.logoInFlight = false
    m.sections = []
    m.focusSection = -1
    m.scrollY = 0
    ' TvFocusMemory "home" anchor (session scope)
    m.focusShelfIdx = 0
    m.focusCardIdx = 0
    m.focusCardKey = ""
    m.activeKey = ""
    m.keyed = false
    ' a reset (profile switch) empties the published libraries
    ' with the catalog: the sidebar re-derives from nothing
    ' until the new profile's catalog lands
    m.top.ownPageLibraries = []
end sub

' ------------------------------------------------------------ lifecycle

function startHome() as boolean
    if m.started then return true
    m.started = true
    beginLoad()
    return true
end function

function reloadHome() as boolean
    ' The profile-switch epoch reset (how-it-works section 1):
    ' every profile-scoped value is discarded and Home performs
    ' its full load from scratch, landing on Home. The shell
    ' calls this after a successful switch-profile; nothing of
    ' the previous profile survives it.
    m.refreshTimer.control = "stop"
    m.soonTimer.control = "stop"
    m.soonTries = 0
    resetState()
    applyTheme()
    m.started = true
    beginLoad()
    return true
end function

' Stage timing on the debug console: ms since this load began.
sub homeMark(label as string)
    if m.homeClock = invalid then return
    print "[home] "; m.homeClock.TotalMilliseconds(); "ms "; label
end sub

sub beginLoad()
    m.homeClock = CreateObject("roTimespan")
    homeMark("load start")
    record = vaultLoad()
    if record = invalid
        ' No pairing: the shell only starts Home when paired, so
        ' this is the revoked path by another route.
        m.top.deviceRevoked = true
        return
    end if
    m.baseUrl = vaultPlaceBase(record)
    while right(m.baseUrl, 1) = "/"
        m.baseUrl = left(m.baseUrl, len(m.baseUrl) - 1)
    end while
    m.screenId = vaultScreenId()

    m.loading = true
    m.loaded = false
    m.loadingGroup.visible = true
    m.pageGroup.visible = false
    m.results = {}
    m.revoked = false
    kept = thKeptColours(record.profile_id)
    if kept <> invalid
        m.theme = thThemeFor(kept)
        applyTheme()
    end if
    drawSnapshot(record)

    ' The primary trio gates the screen. A catalog under 120 s
    ' old for this base URL is reused (HomeWarmCache.isCatalogFresh
    ' at the fast-path age); settings ride along but never gate.
    ' DIVERGENCE: Android's fast path fetches Continue Watching
    ' ONLY; this screen always rides the layout along (it is one
    ' cheap call and the editor's scope state stays current).
    tags = ["continue", "layout"]
    if m.store <> invalid
        ' the store fetches + decodes it now, alongside the trio (the
        ' build that asks later finds it ready, or nearly)
        m.store.request = { id: "prefetch", op: "prefetch", maxAge: 120 }
    else if catalogCacheFresh()
        m.results["catalog"] = { outcome: "success", data: invalid, cached: true }
    else
        tags.Push("catalog")
    end if
    m.pendingCount = tags.Count()
    for each tag in tags
        fireLoadCall(tag)
    end for
    fireApi("settings", "get", "/api/player/settings", "")
    ' the secondary rows (music, playlists, collections...) don't wait
    ' for the trio: they ask now and paint as they land
    if secondaryStale() then fireSecondary()
    if not m.snapDrawn
        m.trioTimer.control = "stop"
        m.trioTimer.control = "start"
    end if
    if m.pendingCount = 0 then finishLoad()
end sub

sub onTrioTimer()
    if not m.loading or m.snapDrawn or m.revoked then return
    for each tag in ["continue", "layout"]
        if not m.results.DoesExist(tag) then m.lateTrio[tag] = true
    end for
    if m.lateTrio.Count() = 0 then return
    homeMark("going ahead without " + FormatJSON(m.lateTrio))
    m.pendingCount = 0
    finishLoad()
end sub

' ------------------------------------------------------------ early paint
' No saved rows (a first launch, a new profile, a device whose cache
' was cleared): Home used to show its skeleton until the whole catalog
' was fetched, decoded and every row built, 20 s on a big library with
' a busy server. Now each answer that lands paints the rows that don't
' need the catalog (Continue Watching, music, playlists, audiobooks,
' podcasts) on the spot; the catalog's rows join them when its build
' lands. Never over the saved rows or a real build.
sub queueEarlyPaint()
    if m.snapDrawn or m.firstDrawDone or m.revoked then return
    m.earlyTimer.control = "stop"
    m.earlyTimer.control = "start"
end sub

sub onEarlyTimer()
    if m.snapDrawn or m.firstDrawDone or m.revoked then return
    if not m.top.visible then return
    dt = CreateObject("roDateTime")
    empty = hmDecodeCatalog(invalid)
    ctx = {
        base: m.baseUrl, catalog: empty, copies: hmBuildCopies(empty),
        continueItems: m.continueItems, watchlist: m.watchlist,
        albums: m.albums, podcasts: m.podcasts, books: m.books,
        collections: [], discover: m.discover, favChannels: m.favChannels,
        month0: dt.GetMonth() - 1, dayOfMonth: dt.GetDayOfMonth()
    }
    shelves = hmBuildShelves(m.layout, ctx)
    if shelves.Count() = 0 then return
    m.shelves = shelves
    drawContent(m.earlyDrawn)
    m.earlyDrawn = true
    homeMark("early rows drawn (" + shelves.Count().toStr() + ")")
end sub

' The last Home this profile saw, saved by the build task
' (cachefs: survives a relaunch while the device has room). Drawn
' at once, so a launch shows rows in well under a second instead of
' a skeleton for the 4-6 s the catalog fetch + decode + build take;
' the real build replaces it in place (focus kept) when it lands,
' or leaves it be when nothing changed.
sub drawSnapshot(record as object)
    m.snapDrawn = false
    m.snapPath = ""
    ' a friend's home is asked for fresh: a visit lasts as long as the channel
    if vaultVisitId() = 0 then m.snapPath = hmSnapPath(record, m.baseUrl)
    if m.snapPath = "" then return
    raw = ReadAsciiFile(m.snapPath)
    if raw = "" then return
    shelves = ParseJSON(raw)
    if shelves = invalid or rkType(shelves) <> "roArray" or shelves.Count() = 0 then return
    m.shelves = shelves
    m.drawnSig = raw
    drawContent(false)
    m.snapDrawn = true
    homeMark("snapshot drawn")
    m.top.drawn = true
end sub

function catalogCacheFresh() as boolean
    ' The cache holds the PARSED catalog body (decoding it is
    ' the build task's job now), so freshness reads the raw
    ' movies / shows arrays.
    if not hasDecodedCatalog() then return false
    if m.catalogCacheBase <> m.baseUrl then return false
    now = CreateObject("roDateTime").AsSeconds()
    return (now - m.catalogCacheAt) < 120
end function

' Home keeps ONE catalog: the decoded one the build hands back.
' The raw parsed body is dropped once decoded (holding both, for
' 9016 movies + 3492 shows, pushed Home past the channel memory
' limit on refresh, Dec 11 2026); rebuilds send the decoded copy.
function hasDecodedCatalog() as boolean
    ' the task holding it must still be alive (a reset drops both)
    if m.buildTask = invalid or m.catalogSummary = invalid then return false
    return m.catalogSummary.movies > 0 or m.catalogSummary.shows > 0
end function

function secondaryStale() as boolean
    if m.secondaryAt = 0 then return true
    now = CreateObject("roDateTime").AsSeconds()
    return (now - m.secondaryAt) >= 180
end function

' The layout fetch's device query. When vaultScreenId() came
' back "" (no entropy to mint one), the fetch proceeds WITHOUT
' a device id — the server answers with the shared/default
' layout — because a literal device="" would normalize
' server-side to the shared slot and lie about which layout
' this screen is showing.
function layoutDeviceQuery() as string
    if m.screenId = "" then return ""
    return "?device=" + m.screenId
end function

sub fireLoadCall(tag as string)
    ' music off for the server: its rows stay empty. the server still
    ' answers with whatever is left in its library
    if (tag = "albumsRecent" or tag = "albums" or tag = "discover") and sdIsOff(sdGlobalOff(), "music")
        onApiResult(tag, "success", {})
        return
    end if
    if tag = "continue"
        fireApi(tag, "get", "/api/player/continue?limit=50&friends=1", "")
    else if tag = "catalog"
        fireApi(tag, "get", "/api/player/video-catalog", "")
    else if tag = "layout"
        fireApi(tag, "get", "/api/player/home-layout" + layoutDeviceQuery(), "")
    else if tag = "watchlist"
        fireApi(tag, "get", "/api/player/watchlist", "")
    else if tag = "albumsRecent"
        fireApi(tag, "get", "/api/library/v2/recent-albums?limit=50", "")
    else if tag = "albums"
        fireApi(tag, "get", "/api/library/v2/albums?page=1&limit=50&sort=added", "")
    else if tag = "collections"
        fireApi(tag, "get", "/api/player/collections", "")
    else if tag = "podcasts"
        fireApi(tag, "get", "/api/podcasts/watchlist", "")
    else if tag = "audiobooks"
        fireApi(tag, "get", "/api/audiobooks/library", "")
    else if tag = "discover"
        fireApi(tag, "get", "/api/player/discover-playlists", "")
    else if tag = "favnow" or tag = "favnow2"
        fireApi(tag, "get", hmFavNowPath(), "")
    end if
end sub

sub fireSecondary()
    m.secondaryAt = CreateObject("roDateTime").AsSeconds()
    m.secondaryPending = 7
    for each tag in ["watchlist", "albumsRecent", "collections", "podcasts", "audiobooks", "discover", "favnow"]
        fireLoadCall(tag)
    end for
end sub

sub fireApi(tag as string, operation as string, path as string, body as string)
    task = CreateObject("roSGNode", "ApiTask")
    if task = invalid
        m.pendingBody = ""
        onApiResult(tag, "unreachable", invalid)
        return
    end if
    m.top.appendChild(task)
    task.observeField("outcome", "onApiOutcomeField")
    task.tag = tag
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
    homeMark("answer " + tag)
    data = task.data
    ' The raw body rides along for the catalog fingerprint
    ' (hmCatalogBodyHash); onApiResult reads it as m.pendingBody,
    ' set here, synchronously, before the call.
    m.pendingBody = task.response
    m.pendingCode = task.httpCode
    homeMark("copied " + tag)
    m.top.removeChild(task)
    onApiResult(tag, outcome, data)
    m.pendingBody = ""
end sub

sub onApiResult(tag as string, outcome as string, data as dynamic)
    if left(tag, 4) = "hero"
        heroOnApi(tag, outcome, data)
        return
    end if
    if tag = "settings"
        if outcome = "success"
            m.settings = hmParseSettings(data)
            m.theme = thThemeFor(m.settings)
            applyTheme()
            if m.loaded then scheduleRebuild()
        end if
        return
    end if
    if tag = "logos" or tag = "logo1"
        if tag = "logos"
            m.logoInFlight = false
            fireNextLogos()
        end if
        if outcome = "success" and data <> invalid and rkType(data) = "roAssociativeArray" and data.DoesExist("logos") and rkType(data.logos) = "roAssociativeArray"
            for each k in data.logos
                v = hmResolveArtwork(m.baseUrl, hmPrimStr(data.logos[k]))
                if v <> "" then m.logos[k] = v
            end for
            updateSpotlight()
        end if
        return
    end if
    if tag = "enrich"
        key = m.enrichPending
        m.enrichPending = ""
        if outcome = "success" and key <> ""
            entry = { overview: "", castLine: "" }
            if data <> invalid and rkType(data) = "roAssociativeArray"
                entry.overview = hmPrimStr(data.overview)
                names = []
                if data.DoesExist("cast") and rkType(data.cast) = "roArray"
                    for each person in data.cast
                        if rkType(person) = "roAssociativeArray"
                            nm = hmPrimStr(person.name)
                            if nm <> "" then names.Push(nm)
                        end if
                        if names.Count() >= 4 then exit for
                    end for
                end if
                entry.castLine = hmJoinParts(names, ", ")
            end if
            m.enrichCache[key] = entry
            updateSpotlight()
        end if
        return
    end if
    if tag = "layoutSave"
        parsed = invalid
        if outcome = "success" then parsed = hmParseHomeLayoutResponse(data)
        if parsed <> invalid and parsed.ok
            ' The server cleans what it stores (a style a row
            ' can't take goes back): show that, not the draft.
            if parsed.layout.rows.Count() > 0
                m.layout = parsed.layout
                if m.loaded then scheduleRebuild()
            end if
        else
            ' A failed save — including a 2xx whose body won't
            ' parse (Android's decode failure lands in the same
            ' else) — refetches: back to what the server has,
            ' not a layout that only exists here.
            fireApi("layoutRefetch", "get", "/api/player/home-layout" + layoutDeviceQuery(), "")
        end if
        return
    end if
    if tag = "layoutReset"
        fireApi("layoutRefetch", "get", "/api/player/home-layout" + layoutDeviceQuery(), "")
        return
    end if
    if tag = "layoutRefetch"
        if outcome = "success"
            parsed = hmParseHomeLayoutResponse(data)
            if parsed.ok
                ' Android applies the refetched layout as it
                ' comes (no rows check on this path).
                m.layout = parsed.layout
                m.layoutShared = (parsed.scope <> "device")
                m.layoutCatalog = parsed.catalog
                if m.loaded then scheduleRebuild()
            end if
        end if
        return
    end if
    if tag = "watchlistWrite"
        fireApi("watchlistRefetch", "get", "/api/player/watchlist", "")
        return
    end if
    if tag = "watchlistRefetch"
        if outcome = "success"
            m.watchlist = hmParseWatchlistItems(data)
            if m.loaded then scheduleRebuild()
        end if
        return
    end if

    if tag = "favnow" or tag = "favnow2"
        onFavResult(tag, outcome, data)
        return
    end if

    ' Secondary batch: each applies the moment it lands.
    if tag = "watchlist" or tag = "albumsRecent" or tag = "albums" or tag = "collections" or tag = "podcasts" or tag = "audiobooks" or tag = "discover"
        if outcome = "success"
            if tag = "watchlist" then m.watchlist = hmParseWatchlistItems(data)
            if tag = "albumsRecent" or tag = "albums" then m.albums = hmParseAlbums(data)
            if tag = "collections" then m.collections = hmParseCollections(data)
            if tag = "podcasts" then m.podcasts = hmParsePodcasts(data)
            if tag = "audiobooks" then m.books = hmParseBooks(data)
            if tag = "discover" then m.discover = hmParseDiscoverPlaylists(data)
        else if tag = "albumsRecent"
            ' fetchRecentAlbums falls back to the album page
            fireLoadCall("albums")
            ' (its answer counts for this one)
            return
        end if
        m.secondaryPending = m.secondaryPending - 1
        if outcome = "success" then queueEarlyPaint()
        if m.waitSecondary
            if m.secondaryPending <= 0 then endWaitSecondary()
        else if outcome = "success" and m.loaded
            scheduleRebuild()
        end if
        return
    end if

    ' a trio answer that came after the build went ahead without it
    if m.lateTrio.DoesExist(tag) and (tag = "continue" or tag = "layout")
        m.lateTrio.Delete(tag)
        applyTrioResult(tag, outcome, data)
        if m.loaded and not m.revoked then scheduleRebuild()
        return
    end if

    ' A refresh trio result (60 s revalidation): apply in place.
    if m.refreshPending > 0 and (tag = "continue" or tag = "catalog" or tag = "layout")
        applyTrioResult(tag, outcome, data)
        m.refreshPending = m.refreshPending - 1
        if m.refreshPending <= 0 and m.loaded and not m.revoked then scheduleRebuild()
        return
    end if

    ' One of the primary trio (initial load).
    if tag = "catalog" and outcome = "unauthorized"
        ' The full path checks the CATALOG for revocation
        ' (loadHomeData); finishLoad unpairs before anything
        ' is applied.
        m.revoked = true
    end if
    if tag = "continue" and outcome = "unauthorized"
        ' In the full path Android ignores Continue Watching's
        ' revocation (only a Success applies). The cached FAST
        ' path is the opposite: there, continue is the only
        ' call and its DeviceRevoked unpairs.
        catRes = m.results["catalog"]
        if catRes <> invalid and catRes.DoesExist("cached") and catRes.cached = true then m.revoked = true
    end if
    if tag = "catalog" and outcome = "success"
        ' Cache the PARSED body only — decoding it here, on
        ' the render thread, was half of the double work that
        ' blew the watchdog on large libraries. The build
        ' task decodes it once, off-thread.
        m.catalogCacheAt = CreateObject("roDateTime").AsSeconds()
        m.catalogCacheBase = m.baseUrl
        m.catalogHash = hmCatalogBodyHash(m.pendingBody)
    end if
    m.results[tag] = { outcome: outcome, data: data, body: m.pendingBody, cached: false }
    if outcome = "success" and not m.snapDrawn and not m.firstDrawDone
        ' the early paint reads them as they land (finishLoad parses
        ' them again, the same way, once the trio is in)
        if tag = "continue" then m.continueItems = hmParseContinueItems(data)
        if tag = "layout"
            parsed = hmParseHomeLayoutResponse(data)
            if parsed.ok and parsed.layout.rows.Count() > 0 then m.layout = parsed.layout
        end if
        queueEarlyPaint()
    end if
    m.pendingCount = m.pendingCount - 1
    if m.pendingCount <= 0 and m.loading then finishLoad()
end sub

' ------------------------------------------------------------ favorite channels
' 202 {building} and 503 ask again in 2 s (a few times); 404 (an older
' server) and 500 drop the row; a success replaces it. "favnow" is
' the load's (it counts in the secondary batch), "favnow2" a refresh.
sub onFavResult(tag as string, outcome as string, data as dynamic)
    code = 0
    if m.pendingCode <> invalid then code = m.pendingCode
    building = outcome = "success" and data <> invalid and type(data) = "roAssociativeArray" and hmBoolOrDef(data.building, false)
    again = building or (outcome = "http_error" and code = 503)
    if again and m.favRetries < 5
        m.favRetries = m.favRetries + 1
        m.favTimer.control = "stop"
        m.favTimer.duration = 2
        m.favTimer.control = "start"
    else
        m.favRetries = 0
        if outcome = "success" and not building
            m.favRaw = { base_s: hmPrimStr(data.base_s), channels: data.channels }
            m.favChannels = hmParseFavChannelsNow(data, m.baseUrl, CreateObject("roDateTime").AsSeconds() * 1&)
        else if outcome <> "unreachable"
            ' 404 (a server without the row), 500, or giving up
            m.favRaw = invalid
            m.favChannels = []
        end if
        ' (unreachable: the last answer stays)
        armFavTimer(90)
    end if
    sig = FormatJSON(m.favChannels)
    changed = sig <> m.favSig
    m.favSig = sig
    if tag = "favnow"
        m.secondaryPending = m.secondaryPending - 1
        if outcome = "success" then queueEarlyPaint()
        if m.waitSecondary
            if m.secondaryPending <= 0 then endWaitSecondary()
            return
        end if
    end if
    if changed and m.loaded and not m.revoked then scheduleRebuild()
end sub

sub armFavTimer(secs as integer)
    m.favTimer.control = "stop"
    m.favTimer.duration = secs
    m.favTimer.control = "start"
end sub

sub onFavTimer()
    if m.revoked or not m.started then return
    if not m.top.visible
        ' asked again when Home is back (onHomeVisible's refresh)
        armFavTimer(90)
        return
    end if
    fireLoadCall("favnow2")
end sub

' OK on a favourite channel: tune it as the guide does, with the row's
' channels riding along for CH - / CH + in the player
sub tuneFavChannel(channelId as string)
    surf = m.favRaw
    if surf = invalid or surf.channels = invalid then return
    raw = invalid
    for each c in surf.channels
        if type(c) = "roAssociativeArray" and hmPrimStr(c.id) = channelId then raw = c
    end for
    if raw = invalid then return
    req = utFavTuneRequest(m.baseUrl, raw, hmBaseSec(surf.base_s), CreateObject("roDateTime").AsSeconds() * 1&)
    if req = invalid
        ' the window ran out under us: ask again, the next answer has it
        fireLoadCall("favnow2")
        return
    end if
    req.guideSurf = { base_s: surf.base_s, channels: surf.channels }
    m.top.playRequest = req
end sub

sub applyTrioResult(tag as string, outcome as string, data as dynamic)
    if m.revoked then return
    if tag = "catalog" and outcome = "unauthorized"
        ' Revalidation checks the catalog too (loadHomeData's
        ' full path runs for a revalidate): unpair, once, and
        ' nothing else from this pass applies.
        m.revoked = true
        m.top.deviceRevoked = true
        return
    end if
    if outcome <> "success" then return
    if tag = "continue"
        m.continueItems = hmParseContinueItems(data)
    else if tag = "catalog"
        ' CatalogPrint identity: an unchanged body means the
        ' catalog is the same object — skip the re-decode and
        ' the copies rebuild entirely; continue and layout
        ' still apply from their own results, as Android's do.
        h = hmCatalogBodyHash(m.pendingBody)
        homeMark("catalog hashed")
        if h <> "" and h = m.catalogHash and hasDecodedCatalog()
            m.catalogCacheAt = CreateObject("roDateTime").AsSeconds()
            m.catalogCacheBase = m.baseUrl
        else
            ' Changed body: cache the parsed form and hand
            ' it to the next build, which decodes it on the
            ' task thread and republishes the libraries
            ' when it lands.
            m.catalogCacheAt = CreateObject("roDateTime").AsSeconds()
            m.catalogCacheBase = m.baseUrl
            m.catalogHash = h
            m.pendingCatalogData = data
        end if
    else if tag = "layout"
        parsed = hmParseHomeLayoutResponse(data)
        if parsed.ok and parsed.layout.rows.Count() > 0
            m.layout = parsed.layout
            m.layoutShared = (parsed.scope <> "device")
            m.layoutCatalog = parsed.catalog
        end if
    end if
end sub

' HomeWarmCache's catalog setter, mirrored for the shell:
' the libraries with a page of their own are published on
' the ownPageLibraries field, and the sidebar lists them.
' Called wherever the catalog lands (initial load and the
' revalidation path); an unchanged catalog body skips the
' re-decode above, so it never republishes.
sub publishLibraries()
    m.top.ownPageLibraries = sbOwnPageLibraries(m.catalogSummary.libraries)
end sub

sub finishLoad()
    homeMark("finish load")
    m.loading = false
    if m.revoked
        m.top.deviceRevoked = true
        return
    end if
    ' Failure is silent and per-call: a failed call leaves its
    ' state at the empty default and its shelves never appear.
    ' No error UI exists on this screen; an unreachable Home is
    ' the ambient canvas with an empty spotlight.
    res = m.results["continue"]
    if res <> invalid and res.outcome = "success" then m.continueItems = hmParseContinueItems(res.data)
    res = m.results["catalog"]
    if res <> invalid and res.outcome = "success"
        ' No decode here: the parsed body (or the cached
        ' parsed body on the warm path) goes to the build
        ' task, which decodes it once on its own thread.
        if res.cached = true
            ' the decoded catalog rides to the build as catalogIn
        else
            m.pendingCatalogData = res.data
        end if
    end if
    res = m.results["layout"]
    if res <> invalid and res.outcome = "success"
        parsed = hmParseHomeLayoutResponse(res.data)
        if parsed.ok and parsed.layout.rows.Count() > 0
            m.layout = parsed.layout
            ' The editor's shared switch reads the response's
            ' scope: "device" = this screen's own rows; anything
            ' else ("all", or null = the server default) means
            ' the screen follows the shared rows (HomeLayout-
            ' Response.shared = scope != "device").
            m.layoutShared = (parsed.scope <> "device")
            m.layoutCatalog = parsed.catalog
        end if
    end if
    ' publishLibraries rides the first build's completion
    ' now (the catalog only exists once the task decodes it).

    m.loaded = true
    ' The loading state stays up until the first build
    ' lands and drawContent flips the page visible.
    ' With the saved rows on screen, a build of the trio alone would
    ' swap in a shorter Home and then grow it back as the secondary
    ' calls land (rows vanishing and returning): wait for the batch,
    ' a few seconds at most, and redraw once.
    ' (fired at load start now) one build for the whole batch: a build
    ' of the trio alone swapped a shorter Home in over the saved rows
    ' and grew it back as the rest landed, and on a big library each
    ' build is seconds of the store's thread
    if secondaryStale() then fireSecondary()
    if m.secondaryPending > 0
        m.waitSecondary = true
        m.waitTimer.control = "start"
    else
        buildContent(false)
    end if
    m.refreshTimer.control = "start"
end sub

' Hidden under another page, Home lets go of its build task and
' the decoded catalog it holds: with the guide's own catalog and
' schedule on top, both together went over the channel memory
' limit (Dec 11 2026). Its drawn rows stay; coming back shows
' them at once and a refresh rebuilds them behind.
sub onHomeVisible()
    ' a screen over Home (a page, the player) stops the hero's clip;
    ' back on screen, focus rests again
    if m.top.visible
        m.heroOn = heroReadEnabled()
        ' a page over Home may have marked something watched or
        ' unwatched (it starts over): the plans kept from before
        ' carry the old place, so each is asked again
        m.heroPlans = {}
        if m.loaded or m.snapDrawn then heroOnFocus()
    else
        heroLeave()
    end if
    if m.store <> invalid
        ' the store keeps the catalog; back on screen, Home checks
        ' Continue Watching + layout (what changes after watching
        ' something) and rebuilds over the store's copy, redrawing
        ' only if a row changed
        if m.top.visible and m.loaded and not m.revoked
            m.refreshPending = 0
            onRefreshTimer()
            ' back from a channel or a page: what's on now
            fireLoadCall("favnow2")
        end if
        return
    end if
    if m.top.visible
        ' stays released until a build brings the catalog back
        ' (startBuild clears it), so nothing draws an empty Home
        if m.homeReleased and m.loaded and not m.revoked
            m.refreshPending = 0
            onRefreshTimer()
        end if
        return
    end if
    if m.buildTask <> invalid and not m.buildBusy and m.loaded
        m.buildTask.control = "STOP"
        m.top.removeChild(m.buildTask)
        m.buildTask = invalid
        m.homeReleased = true
    end if
end sub

sub onRefreshTimer()
    ' Home revalidates every 60 s while on screen (the server's
    ' own cache is fine: what's new shows up within the minute).
    if not m.loaded or m.editorOpen or m.loading then return
    ' hidden under another page: no catalog re-download (a second
    ' 3 MB catalog alongside the guide's put the app over the
    ' memory limit, Dec 11 2026); the next tick on screen catches up
    if not m.top.visible then return
    if m.refreshPending > 0 then return
    if m.store <> invalid
        m.refreshPending = 2
    else
        m.refreshPending = 3
        fireLoadCall("catalog")
    end if
    fireLoadCall("continue")
    fireLoadCall("layout")
    if secondaryStale() then fireSecondary()
end sub

sub askAgainSoon()
    m.soonTimer.duration = hmSoonSecs(m.soonTries)
    m.soonTries = m.soonTries + 1
    m.soonTimer.control = "stop"
    m.soonTimer.control = "start"
end sub

sub onSoonTimer()
    if m.revoked then return
    ' the other rows' calls failed with it
    m.secondaryAt = 0
    m.refreshPending = 0
    onRefreshTimer()
end sub

sub onClockTimer()
    updateClock()
end sub

sub updateClock()
    if m.hudGroup = invalid then return
    dt = CreateObject("roDateTime")
    dt.ToLocalTime()
    h = dt.GetHours()
    mins = dt.GetMinutes()
    ampm = "AM"
    if h >= 12 then ampm = "PM"
    h12 = h mod 12
    if h12 = 0 then h12 = 12
    minText = iplIntStr(mins)
    if mins < 10 then minText = "0" + minText
    m.clockText = iplIntStr(h12) + ":" + minText + " " + ampm
    drawHud()
end sub

' the top-right hud, right to left from 24 dp in, 18 dp down: the clock
' pill (black 34%, white 10% ring, 12 x 5 dp padding, 13 sp semibold),
' 10 dp, the 32 dp bell with its unread badge
sub drawHud()
    while m.hudGroup.getChildCount() > 0
        m.hudGroup.removeChildIndex(0)
    end while
    if m.clockText = invalid then m.clockText = ""
    right = 1920 - 48
    ' the parked session's mini bar owns the row's right
    ' end while it plays (the shell draws it at right edge
    ' 1872): the clock and bell shift left past it, as
    ' Android's HUD row reflows around the mini player.
    ' The reserve is the bar's width + 20 slack — 580 at
    ' rest, 812 while the bar holds focus and stands at
    ' its expanded width (the shell publishes miniExpanded
    ' with the bar's focus, so the expanded bar pushes the
    ' strip instead of covering it)
    if m.top.miniSession <> invalid
        if m.top.miniExpanded then right = right - 812 else right = right - 580
    end if
    top = 36
    pillH = 64
    if m.clockText <> ""
        tw = uiTextWidth(m.clockText, 13, "semibold")
        pw = tw + 48
        x = right - pw
        m.hudGroup.appendChild(uiRound(x, top, pw, pillH, pillH \ 2, "0x00000057"))
        m.hudGroup.appendChild(uiRing(x, top, pw, pillH, pillH \ 2, 2, "0xFFFFFF1A"))
        m.hudGroup.appendChild(uiLabel(m.clockText, x, top, pw, pillH, 13, "semibold", "0xFFFFFFEB", "center"))
        right = x - 20
    end if
    ' NotificationBellButton: a 32 dp circle, black glass; white when focused
    bs = 64
    bx = right - bs
    by = top + (pillH - bs) \ 2
    if m.bellFocused
        m.hudGroup.appendChild(uiRound(bx, by, bs, bs, bs \ 2, "0xFFFFFFFF"))
        m.hudGroup.appendChild(uiIcon("notifications", bx + 14, by + 14, 36, "0x0A0C16FF"))
    else
        m.hudGroup.appendChild(uiRound(bx, by, bs, bs, bs \ 2, "0x00000057"))
        m.hudGroup.appendChild(uiIcon("notifications", bx + 14, by + 14, 36, "0xFFFFFFEB"))
    end if
    n = m.top.notifyCount
    if n > 0
        t = iplIntStr(n)
        if n > 99 then t = "99+"
        bw = uiTextWidth(t, 10, "extrabold") + 16
        if bw < 32 then bw = 32
        m.hudGroup.appendChild(uiRound(bx + bs - bw + 8, by - 6, bw, 32, 16, "0x10B981FF"))
        m.hudGroup.appendChild(uiLabel(t, bx + bs - bw + 8, by - 6, bw, 32, 10, "extrabold", "0xFFFFFFFF", "center"))
    end if
end sub

sub onNotifyCount()
    drawHud()
end sub

sub onMiniSession()
    drawHud()
end sub

sub onMiniExpanded()
    drawHud()
end sub

' ------------------------------------------------------------ content
' buildContent rebuilds the stage + shelves from state. With
' preserveFocus the remembered anchor (shelf/card, matched by
' card key where possible) is restored — data refreshes land
' without yanking the user back to the top.

sub endWaitSecondary()
    if not m.waitSecondary then return
    m.waitSecondary = false
    m.waitTimer.control = "stop"
    if m.loaded and not m.revoked then buildContent(true)
end sub

sub scheduleRebuild()
    m.rebuildTimer.control = "stop"
    m.rebuildTimer.control = "start"
end sub

sub onRebuildTimer()
    if m.loaded and not m.revoked then buildContent(true)
end sub

' buildContent is the request entry: the shelves build runs
' on a HomeBuildTask, not this thread — on a large library
' the decode + copies + shelves work outlasts the render
' thread's watchdog and the device kills the app (Dec 11
' 2026). Requests that land while a build is running
' coalesce into one follow-up build.
sub buildContent(preserveFocus as boolean)
    if not m.loaded then return
    ' waiting on the secondary batch: its end builds (a settings
    ' answer's rebuild used to jump the wait, Dec 16 2026)
    if m.waitSecondary then return
    ' released (hidden): only a build that brings the catalog back
    if m.homeReleased and m.pendingCatalogData = invalid then return
    if m.buildBusy
        m.buildDirty = true
        if preserveFocus then m.buildPreserve = true
        return
    end if
    startBuild(preserveFocus)
end sub

sub startBuild(preserveFocus as boolean)
    if m.store <> invalid
        storeBuild(preserveFocus)
        return
    end if
    ' one long-lived build task per load: it keeps the decoded
    ' catalog between builds (see HomeBuildTask.xml)
    task = m.buildTask
    if task = invalid
        task = CreateObject("roSGNode", "HomeBuildTask")
        if task <> invalid
            m.top.appendChild(task)
            task.observeField("done", "onBuildDone")
        end if
    end if
    if task = invalid
        ' No task, no screen: fall back to the old inline
        ' build rather than sit on the loading state.
        if m.pendingCatalogData <> invalid
            m.inlineCatalog = hmDecodeCatalog(m.pendingCatalogData)
            m.pendingCatalogData = invalid
            m.inlineCopies = hmBuildCopies(m.inlineCatalog)
            m.catalogSummary = hmCatalogSummary(m.inlineCatalog)
            publishLibraries()
        end if
        if m.inlineCatalog = invalid
            m.inlineCatalog = hmDecodeCatalog(invalid)
            m.inlineCopies = hmBuildCopies(m.inlineCatalog)
        end if
        dt = CreateObject("roDateTime")
        ctx = {
            base: m.baseUrl, catalog: m.inlineCatalog, copies: m.inlineCopies,
            continueItems: m.continueItems, watchlist: m.watchlist,
            albums: m.albums, podcasts: m.podcasts, books: m.books,
            collections: m.collections, discover: m.discover, favChannels: m.favChannels,
            month0: dt.GetMonth() - 1, dayOfMonth: dt.GetDayOfMonth()
        }
        m.shelves = hmBuildShelves(m.layout, ctx)
        m.firstDrawDone = true
        drawContent(preserveFocus)
        afterFirstDraw()
        return
    end if
    dt = CreateObject("roDateTime")
    task.base = m.baseUrl
    ' the raw catalog crosses only when it changed; the task keeps
    ' the decoded one between builds
    if m.pendingCatalogData <> invalid then task.catalogData = m.pendingCatalogData
    task.layout = m.layout
    task.continueItems = m.continueItems
    task.watchlist = m.watchlist
    task.albums = m.albums
    task.podcasts = m.podcasts
    task.books = m.books
    task.collections = m.collections
    task.discover = m.discover
    task.favChannels = m.favChannels
    task.month0 = dt.GetMonth() - 1
    task.dayOfMonth = dt.GetDayOfMonth()
    task.lastSig = m.drawnSig
    task.snapPath = m.snapPath
    m.buildHadData = (m.pendingCatalogData <> invalid)
    if m.buildHadData then m.homeReleased = false
    m.pendingCatalogData = invalid
    m.buildPreserve = preserveFocus
    m.buildDirty = false
    m.buildBusy = true
    homeMark("build task run")
    if m.buildTask = invalid
        m.buildTask = task
        task.control = "RUN"
    else
        task.request = true
    end if
end sub

' the build on the catalog store's thread: the same inputs as
' HomeBuildTask; the store fetches the catalog when its copy is
' older than two minutes (Home's own cache age) and keeps it
sub storeBuild(preserveFocus as boolean)
    dt = CreateObject("roDateTime")
    m.storeSeq = m.storeSeq + 1
    m.storeReqId = "home:" + m.storeSeq.toStr()
    m.buildPreserve = preserveFocus
    m.buildDirty = false
    m.buildBusy = true
    homeMark("store build asked")
    m.store.request = {
        id: m.storeReqId, op: "home", maxAge: 120,
        base: m.baseUrl, layout: m.layout, continueItems: m.continueItems,
        watchlist: m.watchlist, albums: m.albums, podcasts: m.podcasts,
        books: m.books, collections: m.collections, discover: m.discover,
        favChannels: m.favChannels,
        month0: dt.GetMonth() - 1, dayOfMonth: dt.GetDayOfMonth(),
        lastSig: m.drawnSig, snapPath: m.snapPath
    }
end sub

sub onStoreHome(event as object)
    out = event.getData()
    if out = invalid or rkType(out) <> "roAssociativeArray" then return
    if out.id <> m.storeReqId then return
    m.buildBusy = false
    homeMark("store build done")
    if out.outcome = "unauthorized"
        if not m.revoked
            m.revoked = true
            m.top.deviceRevoked = true
        end if
        return
    end if
    if m.revoked then return
    if out.partial = true
        askAgainSoon()
        ' the network or the server is away for a moment: the rows on
        ' screen stay, rather than give way to an empty Home
        if m.snapDrawn or m.drawnSig <> ""
            homeMark("kept, the catalog didn't come")
            return
        end if
    else
        m.soonTries = 0
        m.soonTimer.control = "stop"
    end if
    if out.summary <> invalid and out.summarySig <> m.summarySig
        m.summarySig = out.summarySig
        m.catalogSummary = out.summary
        publishLibraries()
    end if
    firstDraw = not m.firstDrawDone
    m.firstDrawDone = true
    if out.unchanged and m.drawnSig <> ""
        homeMark("unchanged, kept")
        ' the same rows, in another colour now
        if m.drawnAccent <> m.theme.accent_id then drawContent(true)
    else
        m.shelves = out.shelves
        m.drawnSig = out.shelvesSig
        drawContent(m.buildPreserve or m.snapDrawn or m.earlyDrawn)
        homeMark("drawn")
        m.top.drawn = true
    end if
    m.snapDrawn = false
    m.earlyDrawn = false
    if firstDraw then afterFirstDraw()
    if m.buildDirty then buildContent(m.buildPreserve)
end sub

sub onBuildDone(event as object)
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid then task = m.buildTask
    if task = invalid then return
    if not rkSameNode(task, m.buildTask)
        ' A superseded build (a reset stopped tracking it):
        ' drop it without applying anything.
        m.top.removeChild(task)
        return
    end if
    m.buildBusy = false
    homeMark("build done")
    if m.revoked then return
    if m.buildHadData
        m.buildHadData = false
        sum = task.summary
        if sum <> invalid and sum.DoesExist("movies") then m.catalogSummary = sum
        ' the raw body and its parsed form are spent: drop them
        if m.results.DoesExist("catalog")
            r = m.results["catalog"]
            r.data = invalid
            r.body = ""
        end if
        publishLibraries()
    end if
    firstDraw = not m.firstDrawDone
    m.firstDrawDone = true
    if task.unchanged and m.drawnSig <> ""
        homeMark("unchanged, kept")
        if m.drawnAccent <> m.theme.accent_id then drawContent(true)
    else
        m.shelves = task.shelves
        m.drawnSig = task.shelvesSig
        ' the saved rows were on screen: keep the place in them
        drawContent(m.buildPreserve or m.snapDrawn or m.earlyDrawn)
        homeMark("drawn")
        m.top.drawn = true
    end if
    m.snapDrawn = false
    m.earlyDrawn = false
    if firstDraw then afterFirstDraw()
    if m.buildDirty then buildContent(m.buildPreserve)
end sub

' The draw half of the old buildContent: rebuilds the stage
' + shelves nodes from m.shelves, restoring the remembered
' focus anchor when preserveFocus is set.
sub drawContent(preserveFocus as boolean)
    ' rows come in one after the other. as long as nobody pressed a key the
    ' remote waits at the top: it stood on the first row that was there, and
    ' home opened three rows down when that was the music
    if m.keyed <> true then preserveFocus = false
    m.drawnAccent = m.theme.accent_id
    m.loadingGroup.visible = false
    m.pageGroup.visible = true

    while m.pageGroup.getChildCount() > 0
        m.pageGroup.removeChildIndex(0)
    end while

    buildStage()
    ' the shelf band: the bottom 55%, clipped (with room for a focused
    ' tile's 6% grow above the first row)
    band = uiGroup(0, 486)
    band.clippingRect = [0, -24, 1920, 1080 - 486 + 24]
    m.pageGroup.appendChild(band)
    m.shelvesGroup = CreateObject("roSGNode", "Group")
    band.appendChild(m.shelvesGroup)
    m.focusedTile = invalid

    m.sections = []
    y = 8
    for si = 0 to m.shelves.Count() - 1
        shelf = m.shelves[si]
        section = buildShelf(shelf, si, y)
        m.sections.Push(section)
        y = y + section.height + 36
    end for
    m.shelvesTotalH = y
    m.top.hasHero = m.shelves.Count() > 0

    ' focus: the remembered anchor, else the first card
    m.focusSection = -1
    if preserveFocus and m.focusCardKey <> ""
        for si = 0 to m.sections.Count() - 1
            sec = m.sections[si]
            for ci = 0 to sec.cards.Count() - 1
                if sec.cards[ci].key = m.focusCardKey
                    m.focusSection = si
                    sec.focusIdx = ci
                    exit for
                end if
            end for
            if m.focusSection >= 0 then exit for
        end for
    end if
    if m.focusSection < 0 and m.sections.Count() > 0
        m.focusSection = 0
        if preserveFocus
            sec = m.sections[0]
            if m.focusCardIdx < sec.cards.Count() then sec.focusIdx = m.focusCardIdx
        end if
    end if
    m.scrollY = 0
    applyFocus()
    updateSpotlight()
    prefetchLogos()
    ' a new stage: the clip on the old one is gone, rest again
    heroOnFocus()
end sub

sub buildStage()
    ' a rebuild discards the old stage whole: cancel any
    ' crossfade still writing to its posters and reset
    ' the ping-pong state for the fresh pair
    if m.stageBackdrop <> invalid then anCancel(m.stageBackdrop, "opacity")
    if m.stageBackdropAlt <> invalid then anCancel(m.stageBackdropAlt, "opacity")
    if m.stageInfo <> invalid then anCancel(m.stageInfo, "opacity")
    if m.stageInfoOld <> invalid then anCancel(m.stageInfoOld, "opacity")
    m.stageFrontNode = invalid
    m.stageOutNode = invalid
    m.stageArt = ""
    m.stageInfoOld = invalid
    m.stageGroup = CreateObject("roSGNode", "Group")
    m.pageGroup.appendChild(m.stageGroup)
    ' 1. the focused card's backdrop, top-right, 76% x 68% of the frame,
    ' cropped from its top centre
    m.stageBackdrop = CreateObject("roSGNode", "Poster")
    m.stageBackdrop.translation = [1920 - 1459, 0]
    m.stageBackdrop.width = 1459
    m.stageBackdrop.height = 734
    m.stageBackdrop.loadWidth = 1280
    m.stageBackdrop.loadHeight = 720
    m.stageBackdrop.loadDisplayMode = "scaleToZoom"
    m.stageBackdrop.visible = false
    m.stageGroup.appendChild(m.stageBackdrop)
    ' the crossfade's second poster (TvSpotlightHome.kt:
    ' 1180-1185): the two ping-pong — the incoming one
    ' fades in over the outgoing one, whose URI is then
    ' cleared, so only one backdrop bitmap ever stays
    ' resident (the memory discipline the study calls for)
    m.stageBackdropAlt = CreateObject("roSGNode", "Poster")
    m.stageBackdropAlt.translation = [1920 - 1459, 0]
    m.stageBackdropAlt.width = 1459
    m.stageBackdropAlt.height = 734
    m.stageBackdropAlt.loadWidth = 1280
    m.stageBackdropAlt.loadHeight = 720
    m.stageBackdropAlt.loadDisplayMode = "scaleToZoom"
    m.stageBackdropAlt.visible = false
    m.stageGroup.appendChild(m.stageBackdropAlt)
    ' the hero's clip: over the art, under the feathering
    heroBuildVideo(m.stageGroup)
    ' feathered into the ambient from the left and the bottom: android's
    ' two brushes, at their own stops, over the whole frame
    m.stageGroup.appendChild(uiGradient("grad_spot_h", 0, 0, 1920, 1080, m.ambient))
    m.stageGroup.appendChild(uiGradient("grad_spot_v_black", 0, 0, 1920, 1080, "0x000000FF"))
    m.stageGroup.appendChild(uiGradient("grad_spot_v_amb", 0, 0, 1920, 1080, m.ambient))
    m.stageInfo = CreateObject("roSGNode", "Group")
    m.stageGroup.appendChild(m.stageInfo)
    heroBuildLabel(m.stageGroup)
end sub

' TvCinemaPosterTile: poster 131x196, wide 224x126, square 148x148 dp
function tileSize(form as string) as object
    if form = "wide" then return [448, 252]
    if form = "square" then return [296, 296]
    return [262, 392]
end function

' shelves: the bottom 55% (from y 486), 4 dp top padding, 18 dp between;
' a 14.5 sp bold title 76 dp in, 10 dp, the row 78 dp in with 14 dp gaps
function shelfGap() as integer
    return 28
end function

function buildShelf(shelf as object, shelfIdx as integer, topY as integer) as object
    group = uiGroup(0, topY)
    m.shelvesGroup.appendChild(group)
    group.appendChild(uiLabel(shelf.title, 152, 0, 1100, 40, 14.5, "bold", "0xFFFFFFFF", "left"))
    if shelf.subtitle <> ""
        tw = uiTextWidth(shelf.title, 14.5, "bold")
        group.appendChild(uiLabel("· " + shelf.subtitle, 152 + tw + 16, 0, 700, 40, 12, "medium", "0xFFFFFF85", "left"))
    end if
    size = tileSize(shelf.form)
    tileW = size[0]
    tileH = size[1]
    rowGroup = uiGroup(0, 60)
    group.appendChild(rowGroup)
    return {
        id: shelf.id, shelfIdx: shelfIdx, group: group, rowGroup: rowGroup,
        top: topY, height: 60 + tileH,
        tileW: tileW, tileH: tileH, tiles: {},
        cards: shelf.cards, focusIdx: 0, rowTx: 0
    }
end function

' build the tiles near the focus, drop the rest: 50 cards a row on ten
' shelves would be hundreds of decoded posters, past a roku's texture
' memory (android's rows are lazy for the same reason)
sub windowTiles(si as integer, live as boolean)
    sec = m.sections[si]
    lo = 0
    hi = -1
    if live
        perScreen = int(1920 / (sec.tileW + shelfGap())) + 1
        lo = sec.focusIdx - 2
        if lo < 0 then lo = 0
        hi = sec.focusIdx + perScreen + 1
        if hi > sec.cards.Count() - 1 then hi = sec.cards.Count() - 1
    end if
    for each k in sec.tiles.Keys()
        idx = val(k)
        if idx < lo or idx > hi
            sec.rowGroup.removeChild(sec.tiles[k].group)
            sec.tiles.Delete(k)
        end if
    end for
    for i = lo to hi
        k = i.toStr()
        if not sec.tiles.DoesExist(k)
            tile = buildTile(sec.cards[i], sec.tileW, sec.tileH)
            tile.group.translation = [156 + i * (sec.tileW + shelfGap()), 0]
            sec.rowGroup.appendChild(tile.group)
            sec.tiles[k] = tile
        end if
    end for
end sub

function buildTile(card as object, tileW as integer, tileH as integer) as object
    group = CreateObject("roSGNode", "Group")
    group.scaleRotateCenter = [tileW / 2, tileH / 2]
    ' the focused tile's soft shadow (16 dp elevation)
    shadow = uiRound(-10, 0, tileW + 20, tileH + 24, 32, "0x00000066")
    shadow.visible = false
    group.appendChild(shadow)
    art = uiArt(card.posterUrl, 0, 0, tileW, tileH, 22, m.theme.panel2)
    ' a poster on a wide tile: whole, not cut (#2819)
    if card.DoesExist("fitWhole") and card.fitWhole = true then art.poster.loadDisplayMode = "scaleToFit"
    group.appendChild(art.group)
    if card.posterUrl = ""
        art.group.appendChild(uiLabel(ucase(left(card.title, 1)), 0, 0, tileW, tileH, 30, "extrabold", m.theme.text_secondary, "center"))
    end if
    ' over the art, inside the corners
    over = art.group
    if card.progress > 0 or (card.DoesExist("isLive") and card.isLive = true)
        over.appendChild(uiGradient("grad_v", 0, tileH - 68, tileW, 68, "0x000000B8"))
    end if
    if card.badge <> ""
        bw = uiTextWidth(card.badge, 10, "bold") + 24
        over.appendChild(uiRound(14, 14, bw, 32, 10, "0x000000B8"))
        over.appendChild(uiLabel(card.badge, 14, 14, bw, 32, 10, "bold", "0xFFFFFFFF", "center"))
    end if
    if card.watched
        over.appendChild(uiRound(tileW - 12 - 36, 12, 36, 36, 18, "0x000000A8"))
        over.appendChild(uiIcon("check", tileW - 12 - 36 + 6, 18, 24, "0xFFFFFFFF"))
    end if
    if card.captionShow <> "" and card.captionTitle <> ""
        ' CardCaption: the show (bold) over the episode title on a scrim
        capY = tileH - 92
        if card.progress > 0 then capY = capY - 18
        over.appendChild(uiGradient("grad_v_ease", 0, capY - 40, tileW, tileH - capY + 40, "0x000000C8"))
        over.appendChild(uiLabel(card.captionShow, 16, capY, tileW - 32, 34, 12, "bold", "0xFFFFFFFF", "left"))
        over.appendChild(uiLabel(card.captionTitle, 16, capY + 34, tileW - 32, 30, 10.5, "regular", "0xFFFFFFD9", "left"))
    end if
    if card.progress > 0
        ' the bottom bar: 8 x 7 dp in, 4 dp, white 28% under the accent
        frac = card.progress
        if frac < 0.04 then frac = 0.04
        if frac > 1.0 then frac = 1.0
        tw = tileW - 32
        over.appendChild(uiRound(16, tileH - 14 - 8, tw, 8, 4, "0xFFFFFF47"))
        over.appendChild(uiRound(16, tileH - 14 - 8, int(tw * frac), 8, 4, m.theme.accent_light))
    end if
    ' unfocused: a 1 dp white 8% edge; focused: 2.5 dp white
    edge = uiRing(0, 0, tileW, tileH, 22, 2, "0xFFFFFF14")
    group.appendChild(edge)
    ring = uiRing(0, 0, tileW, tileH, 22, 5, "0xFFFFFFFF")
    ring.visible = false
    group.appendChild(ring)
    return { group: group, ring: ring, edge: edge, shadow: shadow, card: card }
end function

' ------------------------------------------------------------ spotlight

function activeCard() as object
    if m.focusSection < 0 or m.focusSection >= m.sections.Count() then return invalid
    sec = m.sections[m.focusSection]
    if sec.focusIdx < 0 or sec.focusIdx >= sec.cards.Count() then return invalid
    return sec.cards[sec.focusIdx]
end function

' The spotlight backdrop crossfade (TvSpotlightHome.kt:
' 1180-1185): a new backdrop fades in over 380 ms while
' the old one fades out over 260 ms and is then cleared,
' so only one bitmap stays resident. Rapid focus moves
' retarget: a poster still fading out from an earlier
' card is cleared on the spot when a newer one takes
' its place as the outgoing.
sub setStageBackdrop(art as string)
    if art = m.stageArt then return
    m.stageArt = art
    if art = ""
        if m.stageFrontNode <> invalid
            if m.stageOutNode <> invalid and not m.stageOutNode.isSameNode(m.stageFrontNode)
                ' Cancel its "stageout" tween before clearing:
                ' left running, the tween would still complete
                ' and fire the tag, and anHandleDone acts on
                ' whatever m.stageOutNode points to THEN (the
                ' new outgoing poster below), cutting its
                ' fade-to-empty short.
                anCancel(m.stageOutNode, "opacity")
                rkArt(m.stageOutNode, "")
                m.stageOutNode.visible = false
                m.stageOutNode.opacity = 1.0
            end if
            m.stageOutNode = m.stageFrontNode
            m.stageFrontNode = invalid
            anFade(m.stageOutNode, 0.0, 260.0, "stageout")
        end if
        return
    end if
    incoming = m.stageBackdrop
    if m.stageFrontNode <> invalid and m.stageFrontNode.isSameNode(m.stageBackdrop) then incoming = m.stageBackdropAlt
    if m.stageOutNode <> invalid
        if m.stageOutNode.isSameNode(incoming)
            ' the poster still fading out IS the one coming
            ' in (art -> "" -> new art inside the fade
            ' window): it takes over as the front, so the
            ' outgoing slot lets go of it. Leaving it set
            ' would alias front and out on one node, and
            ' the NEXT change would eager-clear the live
            ' front poster below. Its fade-out tween is
            ' replaced by the fade-in further down, so the
            ' "stageout" completion never fires for it.
            m.stageOutNode = invalid
        else
            rkArt(m.stageOutNode, "")
            m.stageOutNode.visible = false
            m.stageOutNode.opacity = 1.0
            m.stageOutNode = invalid
        end if
    end if
    if m.stageFrontNode <> invalid and not m.stageFrontNode.isSameNode(incoming)
        m.stageOutNode = m.stageFrontNode
        anFade(m.stageOutNode, 0.0, 260.0, "stageout")
    end if
    rkArt(incoming, art)
    incoming.visible = true
    incoming.opacity = 0.0
    anFade(incoming, 1.0, 380.0)
    m.stageFrontNode = incoming
end sub

sub anTimerFired()
    tags = anStep()
    for each t in tags
        anHandleDone(t)
    end for
end sub

sub anHandleDone(tag as string)
    if tag = "stageout"
        if m.stageOutNode <> invalid
            rkArt(m.stageOutNode, "")
            m.stageOutNode.visible = false
            m.stageOutNode.opacity = 1.0
            m.stageOutNode = invalid
        end if
    else if tag = "herooff"
        heroFadeDone()
    else if tag = "infoout"
        if m.stageInfoOld <> invalid
            if m.stageInfoOld.getParent() <> invalid then m.stageInfoOld.getParent().removeChild(m.stageInfoOld)
            m.stageInfoOld = invalid
        end if
    end if
end sub

sub updateSpotlight()
    if m.stageInfo = invalid then return
    card = activeCard()
    ' Android keys both AnimatedContents (backdrop by URL,
    ' meta by card key): the same card re-landing — an
    ' enrichment arriving — rebuilds without a transition
    sameCard = card <> invalid and m.spotlightKey <> "" and card.key = m.spotlightKey
    if card <> invalid then m.spotlightKey = card.key else m.spotlightKey = ""
    if sameCard
        anSnap(m.stageInfo, "opacity", 1.0)
        if m.stageInfoOld <> invalid
            anCancel(m.stageInfoOld, "opacity")
            if m.stageInfoOld.getParent() <> invalid then m.stageInfoOld.getParent().removeChild(m.stageInfoOld)
            m.stageInfoOld = invalid
        end if
        while m.stageInfo.getChildCount() > 0
            m.stageInfo.removeChildIndex(0)
        end while
    else
        ' the meta column crossfades (TvSpotlightHome.kt:
        ' 1261-1265): the old column moves to a dying group
        ' that fades out over 140 ms while the new one
        ' fades in over 220 ms
        if m.stageInfoOld <> invalid
            anCancel(m.stageInfoOld, "opacity")
            if m.stageInfoOld.getParent() <> invalid then m.stageInfoOld.getParent().removeChild(m.stageInfoOld)
            m.stageInfoOld = invalid
        end if
        if m.stageInfo.getChildCount() > 0
            dying = CreateObject("roSGNode", "Group")
            while m.stageInfo.getChildCount() > 0
                child = m.stageInfo.getChild(0)
                m.stageInfo.removeChild(child)
                dying.appendChild(child)
            end while
            m.stageGroup.appendChild(dying)
            m.stageInfoOld = dying
            anFade(dying, 0.0, 140.0, "infoout")
        end if
        m.stageInfo.opacity = 0.0
        anFade(m.stageInfo, 1.0, 220.0)
    end if
    if card = invalid
        setStageBackdrop("")
        return
    end if
    art = card.backdropUrl
    if art = "" then art = card.posterUrl
    setStageBackdrop(art)

    ' enrichment: overview/cast from the detail fetch, the logo
    ' from the logos map — both keyed like Android's caches
    overview = card.overview
    castLine = ""
    logoUrl = ""
    if card.detailKind <> "" and card.detailId > 0
        eKey = card.detailKind + ":" + iplIntStr(card.detailId)
        if m.enrichCache.DoesExist(eKey)
            entry = m.enrichCache[eKey]
            if overview = "" then overview = entry.overview
            castLine = entry.castLine
        else if m.enrichPending = "" and not sdIsOff(sdGlobalOff(), "video")
            ' video off for the server (soulsync #2783): its detail reads 404
            m.enrichPending = eKey
            fireApi("enrich", "get", "/api/video/detail/" + card.detailKind + "/" + iplIntStr(card.detailId), "")
        end if
    end if
    if card.detailKind <> "" and card.tmdbId > 0
        logoKey = card.detailKind + ":" + iplIntStr(card.tmdbId)
        if m.logos.DoesExist(logoKey) then logoUrl = m.logos[logoKey]
        if logoUrl = "" and not m.logoRequested.DoesExist(logoKey)
            m.logoRequested[logoKey] = true
            fireApi("logo1", "get", "/api/player/logos?items=" + logoKey, "")
        end if
    end if

    ' the info column, stacked up from the stage's bottom (y 474) 76 dp in,
    ' 56% of the stage wide, 6 dp between: logo (66 dp, 86% wide) or the
    ' 26 sp extrabold title, the 15 sp semibold subtitle, the meta line,
    ' the 13 sp overview (two lines), the 12 sp cast
    infoW = 959
    blocks = []
    if logoUrl <> ""
        blocks.Push({ kind: "logo", h: 132 })
    else if card.title <> ""
        th = 72
        if uiTextWidth(card.title, 26, "extrabold") > infoW then th = 144
        blocks.Push({ kind: "title", h: th })
    end if
    if card.subtitle <> "" then blocks.Push({ kind: "subtitle", h: 40 })
    chipsText = hmJoinParts(card.chips, "  ·  ")
    if chipsText <> "" or card.ratingText <> "" or card.contentRating <> "" then blocks.Push({ kind: "meta", h: 36 })
    if overview <> ""
        oh = 36
        if uiTextWidth(overview, 13, "regular") > infoW then oh = 72
        blocks.Push({ kind: "overview", h: oh })
    end if
    if castLine <> "" then blocks.Push({ kind: "cast", h: 32 })
    totalH = 0
    for each bl in blocks
        totalH = totalH + bl.h + 12
    end for
    y = 474 - totalH + 12
    x0 = 152
    for each bl in blocks
        if bl.kind = "logo"
            logo = CreateObject("roSGNode", "Poster")
            logo.translation = [x0, y]
            logo.width = 825
            logo.height = 132
            logo.loadWidth = 900
            logo.loadHeight = 144
            logo.loadDisplayMode = "scaleToFit"
            ' ContentScale.Fit, aligned bottom-start
            logo.loadingBitmapUri = ""
            rkArt(logo, logoUrl)
            logo.observeField("loadStatus", "onLogoLoaded")
            rkLogoBottomStart(logo)
            m.stageInfo.appendChild(logo)
        else if bl.kind = "title"
            t = uiParagraph(card.title, x0, y, infoW, 26, 36, 2, "extrabold", "0xFFFFFFFF")
            m.stageInfo.appendChild(t)
        else if bl.kind = "subtitle"
            m.stageInfo.appendChild(uiLabel(card.subtitle, x0, y, infoW, 40, 15, "semibold", "0xFFFFFFEB", "left"))
        else if bl.kind = "meta"
            x = x0
            if chipsText <> ""
                w = uiTextWidth(chipsText, 12.5, "medium")
                if w > infoW - 200 then w = infoW - 200
                m.stageInfo.appendChild(uiLabel(chipsText, x, y, w, 36, 12.5, "medium", "0xFFFFFFC7", "left"))
                x = x + w + 16
            end if
            if card.ratingText <> ""
                w = uiTextWidth(card.ratingText, 12.5, "bold")
                m.stageInfo.appendChild(uiLabel(card.ratingText, x, y, w + 4, 36, 12.5, "bold", "0xFBBF24FF", "left"))
                x = x + w + 16
            end if
            if card.contentRating <> ""
                ' border only: 1 dp white 42%, r 4 dp, 5 x 1 dp padding, 10 sp bold
                pw = uiTextWidth(card.contentRating, 10, "bold") + 20
                m.stageInfo.appendChild(uiRing(x, y + 4, pw, 28, 8, 2, "0xFFFFFF6B"))
                m.stageInfo.appendChild(uiLabel(card.contentRating, x, y + 4, pw, 28, 10, "bold", "0xFFFFFFE0", "center"))
            end if
        else if bl.kind = "overview"
            m.stageInfo.appendChild(uiParagraph(overview, x0, y, infoW, 13, 18, 2, "regular", "0xFFFFFFD6"))
        else if bl.kind = "cast"
            m.stageInfo.appendChild(uiLabel(castLine, x0, y, infoW, 32, 12, "regular", "0xFFFFFF8F", "left"))
        end if
        y = y + bl.h + 12
    end for
end sub

' a logo that fails to load falls back to the title (android's error slot)
sub onLogoLoaded(event as object)
    logo = event.getRoSGNode()
    if logo.loadStatus <> "failed" then return
    card = activeCard()
    if card = invalid then return
    t = uiParagraph(card.title, 152, logo.translation[1] + 132 - 72, 959, 26, 36, 2, "extrabold", "0xFFFFFFFF")
    logo.visible = false
    m.stageInfo.appendChild(t)
end sub

sub prefetchLogos()
    ' batch-prefetch logos for the top 3 shelves (12 per call,
    ' the client's own cap), so the spotlight's logo is ready
    ' by the time focus lands
    keys = []
    seen = {}
    for si = 0 to m.sections.Count() - 1
        if si >= 3 then exit for
        for each card in m.sections[si].cards
            if card.detailKind <> "" and card.tmdbId > 0
                k = card.detailKind + ":" + iplIntStr(card.tmdbId)
                if not seen.DoesExist(k) and not m.logoRequested.DoesExist(k) and not m.logos.DoesExist(k)
                    seen[k] = true
                    keys.Push(k)
                end if
            end if
        end for
    end for
    start = 0
    while start < keys.Count()
        chunk = []
        for i = start to keys.Count() - 1
            if chunk.Count() >= 12 then exit for
            chunk.Push(keys[i])
            m.logoRequested[keys[i]] = true
        end for
        items = ""
        for each k in chunk
            if items <> "" then items = items + ","
            items = items + k
        end for
        if items <> "" then m.logoQueue.Push(items)
        start = start + 12
    end while
    fireNextLogos()
end sub

' one logos batch in flight at a time: each is up to 12 cold tmdb
' lookups (seconds), and six at once held the server's attention while
' the posters on screen waited behind them
sub fireNextLogos()
    if m.logoInFlight or m.logoQueue.Count() = 0 then return
    m.logoInFlight = true
    fireApi("logos", "get", "/api/player/logos?items=" + m.logoQueue.Shift(), "")
end sub

' ------------------------------------------------------------ focus

sub applyFocus()
    if m.sections.Count() = 0 or m.focusSection < 0
        m.shelvesGroup.translation = [0, 0]
        return
    end if
    ' the focused shelf rides to the top of the shelf area, the focused
    ' tile to the row's start (the one before it peeks in from the edge)
    sec = m.sections[m.focusSection]
    m.scrollY = sec.top - 8
    if m.scrollY < 0 then m.scrollY = 0
    m.shelvesGroup.translation = [0, -m.scrollY]
    m.top.scrolled = m.scrollY > 36
    for si = 0 to m.sections.Count() - 1
        live = si >= m.focusSection - 1 and si <= m.focusSection + 2
        windowTiles(si, live)
        s2 = m.sections[si]
        s2.rowTx = -s2.focusIdx * (s2.tileW + shelfGap())
        s2.rowGroup.translation = [s2.rowTx, 60]
    end for
    ' the focused tile: 1.06x, white 2.5 dp ring, shadow.
    ' The scale ANIMATES (TvSpotlightHome.kt:1526-1530,
    ' tween 190) — the writes route through the engine
    ' and land on exactly 1.06 / 1.0.
    if m.focusedTile <> invalid
        anScaleTo(m.focusedTile.group, 1.0, 190.0)
        m.focusedTile.ring.visible = false
        m.focusedTile.edge.visible = true
        m.focusedTile.shadow.visible = false
        m.focusedTile = invalid
    end if
    k = sec.focusIdx.toStr()
    if not m.bellFocused and sec.tiles.DoesExist(k)
        t = sec.tiles[k]
        anScaleTo(t.group, 1.06, 190.0)
        t.ring.visible = true
        t.edge.visible = false
        t.shadow.visible = true
        m.focusedTile = t
    end if
    ' focus memory (TvFocusMemory "home")
    card = activeCard()
    if card <> invalid
        m.focusShelfIdx = m.focusSection
        m.focusCardIdx = sec.focusIdx
        m.focusCardKey = card.key
        m.activeKey = card.key
    end if
end sub

' ------------------------------------------------------------ keys

function onKeyEvent(key as string, press as boolean) as boolean
    rkPageKey(key, press)
    if m.editorOpen then return true
    if not press then return true
    if not m.loaded and not m.snapDrawn
        ' the skeleton is up: swallow everything but back, which
        ' the shell owns (Home is the root; back exits)
        if key = "back" then return false
        return true
    end if
    if key = "back" then return false
    m.keyed = true
    if key = "options"
        if not m.bellFocused then openCardMenu(hmContinueSpec(activeCard()))
        return true
    end if
    if m.bellFocused
        if key = "OK"
            m.top.navigateRequest = { destination: "Notifications" }
        else if key = "left" and m.top.miniSession <> invalid
            ' the mini bar sits left of the bell in the HUD
            ' row while a session is parked: Left hands
            ' focus to the shell's bar
            m.bellFocused = false
            drawHud()
            applyFocus()
            m.top.miniAction = "focus"
        else if key = "down" or key = "left"
            m.bellFocused = false
            drawHud()
            applyFocus()
            heroOnFocus()
        end if
        return true
    end if
    if m.sections.Count() = 0 then return true
    sec = m.sections[m.focusSection]
    ' Play while the hero's clip shows: the title, from the moment
    ' shown (HomeHero.brs). otherwise the key goes on to the shell
    ' (a parked session's media keys)
    if key = "play"
        return heroPlayKey()
    end if
    if key = "OK"
        card = activeCard()
        if card <> invalid then activateCard(card)
        return true
    else if key = "right"
        if sec.focusIdx < sec.cards.Count() - 1
            sec.focusIdx = sec.focusIdx + 1
            applyFocus()
            updateSpotlight()
            heroOnFocus()
        end if
        return true
    else if key = "left"
        if sec.focusIdx > 0
            sec.focusIdx = sec.focusIdx - 1
            applyFocus()
            updateSpotlight()
            heroOnFocus()
            return true
        end if
        ' at the start of a row, left opens the sidebar (the
        ' shell's shuttle): let the key bubble
        heroLeave()
        return false
    else if key = "down"
        if m.focusSection < m.sections.Count() - 1
            m.focusSection = m.focusSection + 1
            applyFocus()
            updateSpotlight()
            heroOnFocus()
        end if
        return true
    else if key = "up"
        if m.focusSection > 0
            m.focusSection = m.focusSection - 1
            applyFocus()
            updateSpotlight()
            heroOnFocus()
            return true
        end if
        ' up from the top shelf: with a parked session the
        ' mini bar is the row's first stop (Android's HUD
        ' row leads with it); otherwise the bell (android's
        ' focusProperties up)
        heroLeave()
        if m.top.miniSession <> invalid
            m.top.miniAction = "focus"
            return true
        end if
        m.bellFocused = true
        drawHud()
        applyFocus()
        return true
    end if
    return true
end function

' `*` on a continue watching card, in the music pages'
' sheet: made the first time it's asked for
sub openCardMenu(spec as dynamic)
    if spec = invalid then return
    heroLeave()
    if m.sheet = invalid
        m.sheet = CreateObject("roSGNode", "MusicSheet")
        m.sheet.observeField("picked", "onSheetPicked")
        m.sheet.observeField("closed", "onSheetClosed")
        m.sheet.observeField("deviceRevoked", "onSheetRevoked")
        m.top.appendChild(m.sheet)
    end if
    m.sheet.themeData = m.theme
    m.sheet.baseUrl = m.baseUrl
    m.sheet.callFunc("openMenu", spec)
end sub

sub onSheetClosed()
    m.top.setFocus(true)
    heroOnFocus()
end sub

sub onSheetRevoked()
    m.top.deviceRevoked = true
end sub

' off the row at once, then the server
sub onSheetPicked()
    picked = m.sheet.picked
    if picked = invalid or picked.spec = invalid or picked.spec.cont = invalid then return
    cont = picked.spec.cont
    cut = hmDropContinue(m.shelves, m.continueItems, cont, m.focusCardKey)
    m.shelves = cut.shelves
    m.continueItems = cut.items
    m.focusCardKey = cut.standKey
    if cut.standKey = "" then m.focusCardIdx = 0
    if m.buildBusy
        ' it's building from the old list
        m.buildDirty = true
        m.buildPreserve = true
    end if
    if picked.id = "cwwatched"
        fireApi("cwwatched", "post", "/api/player/watched", vdMarkWatchedBody(cont.itemType, cont.itemId, true, []))
    else
        fireApi("cwdrop", "delete", hmContinueDropPath(cont), "")
    end if
    drawContent(true)
end sub

sub activateCard(card as object)
    act = card.action
    if act = invalid or act.kind = "none" then return
    heroLeave()
    if act.kind = "friend"
        m.top.navigateRequest = { destination: "FriendTitle", friend: act.friend, page: sbFriendPage(act.href) }
    else if act.kind = "navigate"
        out = { destination: act.destination, id: act.id, season: act.season, episode: act.episode, highlightTrackId: act.highlightTrackId, channelName: act.channelName }
        m.top.navigateRequest = out
    else if act.kind = "play"
        out = { itemType: act.itemType, itemId: act.itemId, title: act.title, subtitle: act.subtitle, artwork: act.artwork, streamUrl: act.streamUrl, resumeMs: act.resumeMs, durationMs: act.durationMs, parentId: act.parentId }
        m.top.playRequest = out
    else if act.kind = "tune"
        tuneFavChannel(act.channelId)
    end if
end sub

' ------------------------------------------------------------ editor
' On Android TV the editor opens from the profile sheet (the
' shell owns that entry; it calls openEditor() or sets
' openEditorInitially). Saves follow the current contract:
' the draft applies at once, the PUT's cleaned response
' replaces it, and a failed save refetches and reverts.
' Reset sends this screen's id when the screen has its own
' rows, and NO device parameter when it follows the shared
' rows (the whole profile goes back to the default).

function openEditor() as boolean
    if not m.loaded or m.editorOpen then return false
    if not m.firstDrawDone
        ' The editor reads the catalog (genres, libraries);
        ' before the first build lands that is still the
        ' empty reset state. Defer to the first draw —
        ' afterFirstDraw() performs the open there.
        m.openEditorDeferred = true
        return false
    end if
    m.editorOpen = true
    args = {
        layout: hmCopyLayout(m.layout),
        sharedFlag: m.layoutShared,
        movieGenres: m.catalogSummary.movieGenres,
        showGenres: m.catalogSummary.showGenres,
        catalog: m.layoutCatalog,
        libraries: m.catalogSummary.libraries,
        theme: m.theme
    }
    m.editor.callFunc("openEditor", args)
    m.editor.visible = true
    m.editor.setFocus(true)
    return true
end function

sub onOpenEditorInitially()
    if m.top.openEditorInitially and m.loaded and not m.editorOpen and m.firstDrawDone then openEditor()
end sub

' Runs once, when the first build's draw lands: performs an
' editor open that was requested while the catalog was
' still building (deferred), or the shell's initial one.
sub afterFirstDraw()
    if m.openEditorDeferred
        m.openEditorDeferred = false
        openEditor()
    else
        onOpenEditorInitially()
    end if
end sub

sub closeEditor()
    m.editor.visible = false
    m.editorOpen = false
    m.top.setFocus(true)
end sub

sub onEditorSave()
    ev = m.editor.saveEvent
    if ev = invalid then return
    m.layout = ev.layout
    m.layoutShared = ev.sharedFlag
    closeEditor()
    buildContent(true)
    ' With no screen id (""), the per-device save is inert: a
    ' PUT for this screen would have to name device:"" — the
    ' server normalizes that to the shared slot, silently
    ' overwriting every screen's layout. The draft stands
    ' locally; nothing is sent. A SHARED save names "*" and
    ' goes out as usual.
    if m.screenId = "" and not ev.sharedFlag then return
    body = hmBuildLayoutPutBody(m.layout, m.layoutShared, m.screenId)
    fireApi("layoutSave", "put", "/api/player/home-layout", body)
end sub

sub onEditorReset()
    closeEditor()
    if m.layoutShared
        fireApi("layoutReset", "delete", "/api/player/home-layout", "")
    else if m.screenId = ""
        ' Per-device reset is inert with no screen id: a DELETE
        ' naming device:"" would normalize to the whole-profile
        ' reset — every screen, not just this one.
        return
    else
        fireApi("layoutReset", "delete", "/api/player/home-layout?device=" + m.screenId, "")
    end if
end sub

sub onEditorDismiss()
    closeEditor()
end sub
