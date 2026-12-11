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
    m.clockLabel = m.top.findNode("clockLabel")
    m.canvasRect = m.top.findNode("canvasRect")
    m.skeletonRects = []
    for i = 0 to m.loadingGroup.getChildCount() - 1
        m.skeletonRects.Push(m.loadingGroup.getChild(i))
    end for
    m.pageGroup.clippingRect = [0, 0, 1620, 1080]

    m.editor.observeField("saveEvent", "onEditorSave")
    m.editor.observeField("resetEvent", "onEditorReset")
    m.editor.observeField("dismissEvent", "onEditorDismiss")

    m.refreshTimer = CreateObject("roSGNode", "Timer")
    m.refreshTimer.duration = 60
    m.refreshTimer.repeat = true
    m.refreshTimer.observeField("fire", "onRefreshTimer")
    m.top.appendChild(m.refreshTimer)

    ' secondary calls land one by one: rebuild once for the batch, not
    ' once per call (each rebuild is hundreds of nodes)
    m.rebuildTimer = CreateObject("roSGNode", "Timer")
    m.rebuildTimer.duration = 0.3
    m.rebuildTimer.repeat = false
    m.rebuildTimer.observeField("fire", "onRebuildTimer")
    m.top.appendChild(m.rebuildTimer)

    m.clockTimer = CreateObject("roSGNode", "Timer")
    m.clockTimer.duration = 15
    m.clockTimer.repeat = true
    m.clockTimer.observeField("fire", "onClockTimer")
    m.top.appendChild(m.clockTimer)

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
    if m.canvasRect <> invalid then m.canvasRect.color = m.theme.bg
    for each r in m.skeletonRects
        r.color = m.theme.card
    end for
    if m.clockLabel <> invalid then m.clockLabel.color = "0xFFFFFFEB"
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
    m.catalog = { movies: [], shows: [], recentEpisodes: [], youtube: [], kinds: { movies: false, shows: false, youtube: false }, libraries: [], watched: { movie: {}, episode: {}, youtube: {} } }
    m.copies = { movieMain: {}, showMain: {}, movie4k: {}, show4k: {}, moviesById: {}, showsById: {} }
    m.watchlist = []
    m.albums = []
    m.podcasts = []
    m.books = []
    m.collections = []
    m.discover = []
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
    m.sections = []
    m.focusSection = -1
    m.scrollY = 0
    ' TvFocusMemory "home" anchor (session scope)
    m.focusShelfIdx = 0
    m.focusCardIdx = 0
    m.focusCardKey = ""
    m.activeKey = ""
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
    resetState()
    applyTheme()
    m.started = true
    beginLoad()
    return true
end function

sub beginLoad()
    record = vaultLoad()
    if record = invalid
        ' No pairing: the shell only starts Home when paired, so
        ' this is the revoked path by another route.
        m.top.deviceRevoked = true
        return
    end if
    m.baseUrl = record.last_working_base_url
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

    ' The primary trio gates the screen. A catalog under 120 s
    ' old for this base URL is reused (HomeWarmCache.isCatalogFresh
    ' at the fast-path age); settings ride along but never gate.
    ' DIVERGENCE: Android's fast path fetches Continue Watching
    ' ONLY; this screen always rides the layout along (it is one
    ' cheap call and the editor's scope state stays current).
    tags = ["continue", "layout"]
    if catalogCacheFresh()
        m.results["catalog"] = { outcome: "success", data: invalid, cached: true }
    else
        tags.Push("catalog")
    end if
    m.pendingCount = tags.Count()
    for each tag in tags
        fireLoadCall(tag)
    end for
    fireApi("settings", "get", "/api/player/settings", "")
    if m.pendingCount = 0 then finishLoad()
end sub

function catalogCacheFresh() as boolean
    if m.catalogCache = invalid then return false
    if m.catalogCacheBase <> m.baseUrl then return false
    if m.catalogCache.movies.Count() = 0 and m.catalogCache.shows.Count() = 0 then return false
    now = CreateObject("roDateTime").AsSeconds()
    return (now - m.catalogCacheAt) < 120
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
    if tag = "continue"
        fireApi(tag, "get", "/api/player/continue?limit=50", "")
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
    end if
end sub

sub fireSecondary()
    m.secondaryAt = CreateObject("roDateTime").AsSeconds()
    for each tag in ["watchlist", "albumsRecent", "collections", "podcasts", "audiobooks", "discover"]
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
    data = task.data
    ' The raw body rides along for the catalog fingerprint
    ' (hmCatalogBodyHash); onApiResult reads it as m.pendingBody,
    ' set here, synchronously, before the call.
    m.pendingBody = task.response
    m.top.removeChild(task)
    onApiResult(tag, outcome, data)
end sub

sub onApiResult(tag as string, outcome as string, data as dynamic)
    if tag = "settings"
        if outcome = "success"
            m.settings = hmParseSettings(data)
            m.theme = thThemeFor(m.settings)
            applyTheme()
            if m.loaded then scheduleRebuild()
        end if
        return
    end if
    if tag = "logos"
        if outcome = "success" and data <> invalid and type(data) = "roAssociativeArray" and data.DoesExist("logos") and type(data.logos) = "roAssociativeArray"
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
            if data <> invalid and type(data) = "roAssociativeArray"
                entry.overview = hmPrimStr(data.overview)
                names = []
                if data.DoesExist("cast") and type(data.cast) = "roArray"
                    for each person in data.cast
                        if type(person) = "roAssociativeArray"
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

    ' Secondary batch: each applies the moment it lands.
    if tag = "watchlist" or tag = "albumsRecent" or tag = "albums" or tag = "collections" or tag = "podcasts" or tag = "audiobooks" or tag = "discover"
        if outcome = "success"
            if tag = "watchlist" then m.watchlist = hmParseWatchlistItems(data)
            if tag = "albumsRecent" or tag = "albums" then m.albums = hmParseAlbums(data)
            if tag = "collections" then m.collections = hmParseCollections(data)
            if tag = "podcasts" then m.podcasts = hmParsePodcasts(data)
            if tag = "audiobooks" then m.books = hmParseBooks(data)
            if tag = "discover" then m.discover = hmParseDiscoverPlaylists(data)
            if m.loaded then scheduleRebuild()
        else if tag = "albumsRecent"
            ' fetchRecentAlbums falls back to the album page
            fireLoadCall("albums")
        end if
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
        m.catalogCache = hmDecodeCatalog(data)
        m.catalogCacheAt = CreateObject("roDateTime").AsSeconds()
        m.catalogCacheBase = m.baseUrl
        m.catalogHash = hmCatalogBodyHash(m.pendingBody)
    end if
    m.results[tag] = { outcome: outcome, data: data, body: m.pendingBody, cached: false }
    m.pendingCount = m.pendingCount - 1
    if m.pendingCount <= 0 and m.loading then finishLoad()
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
        if h <> "" and h = m.catalogHash and m.catalogCache <> invalid
            m.catalogCacheAt = CreateObject("roDateTime").AsSeconds()
            m.catalogCacheBase = m.baseUrl
        else
            m.catalog = hmDecodeCatalog(data)
            m.catalogCache = m.catalog
            m.catalogCacheAt = CreateObject("roDateTime").AsSeconds()
            m.catalogCacheBase = m.baseUrl
            m.catalogHash = h
            m.copies = hmBuildCopies(m.catalog)
            publishLibraries()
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
    m.top.ownPageLibraries = sbOwnPageLibraries(m.catalog.libraries)
end sub

sub finishLoad()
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
        if res.cached = true and m.catalogCache <> invalid
            m.catalog = m.catalogCache
        else
            m.catalog = hmDecodeCatalog(res.data)
        end if
        m.copies = hmBuildCopies(m.catalog)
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
    publishLibraries()

    m.loaded = true
    m.loadingGroup.visible = false
    m.pageGroup.visible = true
    buildContent(false)
    if secondaryStale() then fireSecondary()
    m.refreshTimer.control = "start"
    if m.top.openEditorInitially then openEditor()
end sub

sub onRefreshTimer()
    ' Home revalidates every 60 s while on screen (the server's
    ' own cache is fine: what's new shows up within the minute).
    if not m.loaded or m.editorOpen or m.loading then return
    if m.refreshPending > 0 then return
    m.refreshPending = 3
    fireLoadCall("continue")
    fireLoadCall("catalog")
    fireLoadCall("layout")
    if secondaryStale() then fireSecondary()
end sub

sub onClockTimer()
    updateClock()
end sub

sub updateClock()
    if m.clockLabel = invalid then return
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
    m.clockLabel.text = iplIntStr(h12) + ":" + minText + " " + ampm
end sub

' ------------------------------------------------------------ content
' buildContent rebuilds the stage + shelves from state. With
' preserveFocus the remembered anchor (shelf/card, matched by
' card key where possible) is restored — data refreshes land
' without yanking the user back to the top.

sub scheduleRebuild()
    m.rebuildTimer.control = "stop"
    m.rebuildTimer.control = "start"
end sub

sub onRebuildTimer()
    if m.loaded and not m.revoked then buildContent(true)
end sub

sub buildContent(preserveFocus as boolean)
    if not m.loaded then return
    dt = CreateObject("roDateTime")
    ctx = {
        base: m.baseUrl, catalog: m.catalog, copies: m.copies,
        continueItems: m.continueItems, watchlist: m.watchlist,
        albums: m.albums, podcasts: m.podcasts, books: m.books,
        collections: m.collections, discover: m.discover,
        month0: dt.GetMonth() - 1, dayOfMonth: dt.GetDayOfMonth()
    }
    m.shelves = hmBuildShelves(m.layout, ctx)

    while m.pageGroup.getChildCount() > 0
        m.pageGroup.removeChildIndex(0)
    end while

    buildStage()
    m.shelvesGroup = CreateObject("roSGNode", "Group")
    m.pageGroup.appendChild(m.shelvesGroup)

    m.sections = []
    y = 0
    for si = 0 to m.shelves.Count() - 1
        shelf = m.shelves[si]
        section = buildShelf(shelf, si, y)
        m.sections.Push(section)
        y = y + section.height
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
end sub

sub buildStage()
    m.stageGroup = CreateObject("roSGNode", "Group")
    m.pageGroup.appendChild(m.stageGroup)
    ' the focused card's backdrop, anchored top-right (76% x 68%)
    m.stageBackdrop = CreateObject("roSGNode", "Poster")
    m.stageBackdrop.translation = [389, 0]
    m.stageBackdrop.width = 1231
    m.stageBackdrop.height = 734
    m.stageBackdrop.loadDisplayMode = "scaleToFill"
    m.stageGroup.appendChild(m.stageBackdrop)
    ' feathering into the ambient canvas: three strips of
    ' decreasing opacity stand in for the gradient brush —
    ' the canvas color is the theme's bg, at the strips'
    ' own alphas
    strips = [[389, 150, "FF"], [539, 130, "B0"], [669, 130, "5C"]]
    for each st in strips
        r = CreateObject("roSGNode", "Rectangle")
        r.translation = [st[0], 0]
        r.width = st[1]
        r.height = 734
        r.color = thAlpha(m.theme.bg, st[2])
        m.stageGroup.appendChild(r)
    end for
    bottom = CreateObject("roSGNode", "Rectangle")
    bottom.translation = [0, 560]
    bottom.width = 1620
    bottom.height = 174
    bottom.color = thAlpha(m.theme.bg, "73")
    m.stageGroup.appendChild(bottom)
    m.stageInfo = CreateObject("roSGNode", "Group")
    m.stageGroup.appendChild(m.stageInfo)
end sub

function tileSize(form as string) as object
    ' TvCinemaPosterTile sizes, dp x 1.5
    if form = "wide" then return [336, 189]
    if form = "square" then return [222, 222]
    return [197, 294]
end function

function buildShelf(shelf as object, shelfIdx as integer, topY as integer) as object
    group = CreateObject("roSGNode", "Group")
    group.translation = [0, topY]
    m.shelvesGroup.appendChild(group)

    title = CreateObject("roSGNode", "Label")
    title.translation = [114, 0]
    title.width = 1200
    title.height = 36
    title.text = shelf.title
    title.font = "font:MediumBoldSystemFont"
    title.color = "0xFFFFFFFF"
    group.appendChild(title)
    if shelf.subtitle <> ""
        subLabel = CreateObject("roSGNode", "Label")
        subLabel.translation = [114 + len(shelf.title) * 15 + 12, 4]
        subLabel.width = 600
        subLabel.height = 32
        subLabel.text = "· " + shelf.subtitle
        subLabel.font = "font:SmallSystemFont"
        subLabel.color = "0xFFFFFF85"
        group.appendChild(subLabel)
    end if

    size = tileSize(shelf.form)
    tileW = size[0]
    tileH = size[1]
    ' the clip lives on the section group (which never moves
    ' horizontally) so the sliding row clips at the screen edge
    group.clippingRect = [0, 40, 1620, tileH + 48]
    rowGroup = CreateObject("roSGNode", "Group")
    rowGroup.translation = [0, 51]
    group.appendChild(rowGroup)

    tiles = []
    x = 114
    for each card in shelf.cards
        tile = buildTile(card, tileW, tileH)
        tile.group.translation = [x, 6]
        rowGroup.appendChild(tile.group)
        tiles.Push(tile)
        x = x + tileW + 21
    end for

    return {
        shelfIdx: shelfIdx, group: group, rowGroup: rowGroup,
        top: topY, height: 51 + tileH + 12 + 27,
        tileW: tileW, tileH: tileH, tiles: tiles,
        cards: shelf.cards, focusIdx: 0, rowTx: 0
    }
end function

function buildTile(card as object, tileW as integer, tileH as integer) as object
    group = CreateObject("roSGNode", "Group")
    bg = CreateObject("roSGNode", "Rectangle")
    bg.width = tileW
    bg.height = tileH
    bg.color = m.theme.panel2
    group.appendChild(bg)
    if card.posterUrl <> ""
        poster = CreateObject("roSGNode", "Poster")
        poster.width = tileW
        poster.height = tileH
        poster.loadDisplayMode = "scaleToFill"
        rkArt(poster, card.posterUrl)
        group.appendChild(poster)
    else
        initial = CreateObject("roSGNode", "Label")
        initial.width = tileW
        initial.height = tileH
        initial.horizAlign = "center"
        initial.vertAlign = "center"
        initial.font = "font:LargeBoldSystemFont"
        initial.color = m.theme.text_secondary
        initial.text = ucase(left(card.title, 1))
        group.appendChild(initial)
    end if
    ' unfocused chrome: a 1 dp border in the theme's Line
    ' token (white 8%) — four thin rects
    border = buildTileBorder(tileW, tileH, m.theme.line, 2)
    group.appendChild(border)
    if card.badge <> ""
        badgeGroup = CreateObject("roSGNode", "Group")
        badgeGroup.translation = [11, 11]
        badgeBg = CreateObject("roSGNode", "Rectangle")
        badgeBg.width = len(card.badge) * 11 + 18
        badgeBg.height = 30
        badgeBg.color = "0x000000B8"
        badgeGroup.appendChild(badgeBg)
        badgeLabel = CreateObject("roSGNode", "Label")
        badgeLabel.width = badgeBg.width
        badgeLabel.height = 30
        badgeLabel.horizAlign = "center"
        badgeLabel.vertAlign = "center"
        badgeLabel.font = "font:SmallSystemFont"
        badgeLabel.color = "0xFFFFFFFF"
        badgeLabel.text = card.badge
        badgeGroup.appendChild(badgeLabel)
        group.appendChild(badgeGroup)
    end if
    if card.watched
        checkBg = CreateObject("roSGNode", "Rectangle")
        checkBg.translation = [tileW - 38, 9]
        checkBg.width = 27
        checkBg.height = 27
        checkBg.color = "0x000000A8"
        group.appendChild(checkBg)
        checkLabel = CreateObject("roSGNode", "Label")
        checkLabel.translation = [tileW - 38, 9]
        checkLabel.width = 27
        checkLabel.height = 27
        checkLabel.horizAlign = "center"
        checkLabel.vertAlign = "center"
        checkLabel.font = "font:SmallSystemFont"
        checkLabel.color = "0xFFFFFFFF"
        checkLabel.text = "✓"
        group.appendChild(checkLabel)
    end if
    if card.captionShow <> "" and card.captionTitle <> ""
        ' TODO(unknown): Android gates the YouTube caption
        ' overlay on youtubeTitlesOn(), a device setting whose
        ' default this build does not read; captions render.
        capGroup = CreateObject("roSGNode", "Group")
        capGroup.translation = [12, tileH - 64]
        capShow = CreateObject("roSGNode", "Label")
        capShow.width = tileW - 24
        capShow.height = 26
        capShow.font = "font:SmallBoldSystemFont"
        capShow.color = "0xFFFFFFFF"
        capShow.text = card.captionShow
        capGroup.appendChild(capShow)
        capTitle = CreateObject("roSGNode", "Label")
        capTitle.translation = [0, 26]
        capTitle.width = tileW - 24
        capTitle.height = 26
        capTitle.font = "font:SmallSystemFont"
        capTitle.color = "0xFFFFFFD9"
        capTitle.text = card.captionTitle
        capGroup.appendChild(capTitle)
        group.appendChild(capGroup)
    end if
    if card.progress > 0
        track = CreateObject("roSGNode", "Rectangle")
        track.translation = [12, tileH - 17]
        track.width = tileW - 24
        track.height = 6
        track.color = "0xFFFFFF47"
        group.appendChild(track)
        frac = card.progress
        if frac < 0.04 then frac = 0.04
        if frac > 1.0 then frac = 1.0
        fill = CreateObject("roSGNode", "Rectangle")
        fill.translation = [12, tileH - 17]
        fill.width = int((tileW - 24) * frac)
        fill.height = 6
        fill.color = m.theme.accent_light
        group.appendChild(fill)
    end if
    ring = buildTileBorder(tileW, tileH, "0xFFFFFFFF", 4)
    ring.translation = [-4, -4]
    ring.visible = false
    group.appendChild(ring)
    return { group: group, ring: ring, card: card }
end function

function buildTileBorder(tileW as integer, tileH as integer, color as string, t as integer) as object
    g = CreateObject("roSGNode", "Group")
    w = tileW + (t * 2)
    h = tileH + (t * 2)
    top = CreateObject("roSGNode", "Rectangle")
    top.width = w
    top.height = t
    top.color = color
    g.appendChild(top)
    bottomR = CreateObject("roSGNode", "Rectangle")
    bottomR.translation = [0, h - t]
    bottomR.width = w
    bottomR.height = t
    bottomR.color = color
    g.appendChild(bottomR)
    leftR = CreateObject("roSGNode", "Rectangle")
    leftR.width = t
    leftR.height = h
    leftR.color = color
    g.appendChild(leftR)
    rightR = CreateObject("roSGNode", "Rectangle")
    rightR.translation = [w - t, 0]
    rightR.width = t
    rightR.height = h
    rightR.color = color
    g.appendChild(rightR)
    g.translation = [-t, -t]
    return g
end function

' ------------------------------------------------------------ spotlight

function activeCard() as object
    if m.focusSection < 0 or m.focusSection >= m.sections.Count() then return invalid
    sec = m.sections[m.focusSection]
    if sec.focusIdx < 0 or sec.focusIdx >= sec.cards.Count() then return invalid
    return sec.cards[sec.focusIdx]
end function

sub updateSpotlight()
    if m.stageInfo = invalid then return
    card = activeCard()
    while m.stageInfo.getChildCount() > 0
        m.stageInfo.removeChildIndex(0)
    end while
    if card = invalid
        rkArt(m.stageBackdrop, "")
        m.stageBackdrop.visible = false
        return
    end if
    art = card.backdropUrl
    if art = "" then art = card.posterUrl
    m.stageBackdrop.visible = art <> ""
    if art <> "" then rkArt(m.stageBackdrop, art)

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
        else if m.enrichPending = ""
            m.enrichPending = eKey
            fireApi("enrich", "get", "/api/video/detail/" + card.detailKind + "/" + iplIntStr(card.detailId), "")
        end if
    end if
    if card.detailKind <> "" and card.tmdbId > 0
        logoKey = card.detailKind + ":" + iplIntStr(card.tmdbId)
        if m.logos.DoesExist(logoKey) then logoUrl = m.logos[logoKey]
        if logoUrl = "" and not m.logoRequested.DoesExist(logoKey)
            m.logoRequested[logoKey] = true
            fireApi("logos", "get", "/api/player/logos?items=" + logoKey, "")
        end if
    end if

    ' the info column, stacked from the stage's bottom-left
    heights = []
    if logoUrl <> "" or card.title <> "" then heights.Push(102)
    if card.subtitle <> "" then heights.Push(49)
    chipsText = hmJoinParts(card.chips, "  ·  ")
    if chipsText <> "" or card.ratingText <> "" or card.contentRating <> "" then heights.Push(39)
    if overview <> "" then heights.Push(62)
    if castLine <> "" then heights.Push(32)
    totalH = 0
    for each h in heights
        totalH = totalH + h
    end for
    y = 486 - 18 - totalH

    if logoUrl <> ""
        logo = CreateObject("roSGNode", "Poster")
        logo.translation = [114, y]
        logo.width = 780
        logo.height = 99
        logo.loadDisplayMode = "scaleToFit"
        rkArt(logo, logoUrl)
        m.stageInfo.appendChild(logo)
    else
        title = CreateObject("roSGNode", "Label")
        title.translation = [114, y]
        title.width = 850
        title.height = 102
        title.vertAlign = "bottom"
        title.font = "font:LargeBoldSystemFont"
        title.color = "0xFFFFFFFF"
        title.text = card.title
        title.wrap = true
        m.stageInfo.appendChild(title)
    end if
    y = y + 102
    if card.subtitle <> ""
        subLabel = CreateObject("roSGNode", "Label")
        subLabel.translation = [114, y]
        subLabel.width = 850
        subLabel.height = 40
        subLabel.font = "font:MediumSystemFont"
        subLabel.color = "0xFFFFFFEB"
        subLabel.text = card.subtitle
        m.stageInfo.appendChild(subLabel)
        y = y + 49
    end if
    if chipsText <> "" or card.ratingText <> "" or card.contentRating <> ""
        x = 114
        if chipsText <> ""
            chipsLabel = CreateObject("roSGNode", "Label")
            chipsLabel.translation = [x, y]
            chipsLabel.width = 700
            chipsLabel.height = 30
            chipsLabel.font = "font:SmallSystemFont"
            chipsLabel.color = "0xFFFFFFC7"
            chipsLabel.text = chipsText
            m.stageInfo.appendChild(chipsLabel)
            x = x + len(chipsText) * 12 + 16
        end if
        if card.ratingText <> ""
            ratingLabel = CreateObject("roSGNode", "Label")
            ratingLabel.translation = [x, y]
            ratingLabel.width = 120
            ratingLabel.height = 30
            ratingLabel.font = "font:SmallBoldSystemFont"
            ratingLabel.color = m.theme.warning
            ratingLabel.text = card.ratingText
            m.stageInfo.appendChild(ratingLabel)
            x = x + len(card.ratingText) * 13 + 16
        end if
        if card.contentRating <> ""
            ' Android's pill is border-only: a 1 dp white
            ' @0.42 outline, NO fill, white @0.88 text
            pillW = len(card.contentRating) * 12 + 16
            pillBorder = buildTileBorder(pillW, 27, "0xFFFFFF6B", 2)
            pillBorder.translation = [x, y + 2]
            m.stageInfo.appendChild(pillBorder)
            pillLabel = CreateObject("roSGNode", "Label")
            pillLabel.translation = [x, y + 2]
            pillLabel.width = pillW
            pillLabel.height = 27
            pillLabel.horizAlign = "center"
            pillLabel.vertAlign = "center"
            pillLabel.font = "font:SmallSystemFont"
            pillLabel.color = "0xFFFFFFE0"
            pillLabel.text = card.contentRating
            m.stageInfo.appendChild(pillLabel)
        end if
        y = y + 39
    end if
    if overview <> ""
        ov = CreateObject("roSGNode", "Label")
        ov.translation = [114, y]
        ov.width = 850
        ov.height = 56
        ov.font = "font:SmallSystemFont"
        ov.color = "0xFFFFFFD6"
        ov.text = overview
        ov.wrap = true
        m.stageInfo.appendChild(ov)
        y = y + 62
    end if
    if castLine <> ""
        cast = CreateObject("roSGNode", "Label")
        cast.translation = [114, y]
        cast.width = 850
        cast.height = 26
        cast.font = "font:SmallSystemFont"
        cast.color = "0xFFFFFF8F"
        cast.text = castLine
        m.stageInfo.appendChild(cast)
    end if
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
        if items <> "" then fireApi("logos", "get", "/api/player/logos?items=" + items, "")
        start = start + 12
    end while
end sub

' ------------------------------------------------------------ focus

sub applyFocus()
    if m.sections.Count() = 0 or m.focusSection < 0
        m.shelvesGroup.translation = [0, 486]
        return
    end if
    for si = 0 to m.sections.Count() - 1
        sec = m.sections[si]
        for ti = 0 to sec.tiles.Count() - 1
            sec.tiles[ti].ring.visible = (si = m.focusSection and ti = sec.focusIdx)
        end for
    end for
    sec = m.sections[m.focusSection]
    ' vertical: keep the focused shelf in the 594 px window
    viewH = 594
    top = sec.top
    bottom = sec.top + sec.height
    if top - m.scrollY < 0 then m.scrollY = top
    if bottom - m.scrollY > viewH then m.scrollY = bottom - viewH
    maxScroll = m.shelvesTotalH - viewH
    if maxScroll < 0 then maxScroll = 0
    if m.scrollY > maxScroll then m.scrollY = maxScroll
    if m.scrollY < 0 then m.scrollY = 0
    m.shelvesGroup.translation = [0, 486 - m.scrollY]
    m.top.scrolled = m.scrollY > 36
    ' horizontal: keep the focused tile in view with the 114 px
    ' left clearance the shelves draw at
    tileLeft = 114 + sec.focusIdx * (sec.tileW + 21)
    tileRight = tileLeft + sec.tileW
    if tileLeft + sec.rowTx < 114 then sec.rowTx = 114 - tileLeft
    if tileRight + sec.rowTx > 1620 - 48 then sec.rowTx = 1620 - 48 - tileRight
    if sec.rowTx > 0 then sec.rowTx = 0
    sec.rowGroup.translation = [sec.rowTx, 51]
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
    if m.editorOpen then return true
    if not press then return true
    if not m.loaded
        ' the skeleton is up: swallow everything but back, which
        ' the shell owns (Home is the root; back exits)
        if key = "back" then return false
        return true
    end if
    if key = "back" then return false
    if key = "options"
        ' TODO(milestone: context menu): open the focused card's
        ' menu here (Android's long-press), once the shared
        ' context-menu component exists.
        return true
    end if
    if m.sections.Count() = 0 then return true
    sec = m.sections[m.focusSection]
    if key = "OK"
        card = activeCard()
        if card <> invalid then activateCard(card)
        return true
    else if key = "right"
        if sec.focusIdx < sec.cards.Count() - 1
            sec.focusIdx = sec.focusIdx + 1
            applyFocus()
            updateSpotlight()
        end if
        return true
    else if key = "left"
        if sec.focusIdx > 0
            sec.focusIdx = sec.focusIdx - 1
            applyFocus()
            updateSpotlight()
            return true
        end if
        ' at the start of a row, left opens the sidebar (the
        ' shell's shuttle): let the key bubble
        return false
    else if key = "down"
        if m.focusSection < m.sections.Count() - 1
            m.focusSection = m.focusSection + 1
            applyFocus()
            updateSpotlight()
        end if
        return true
    else if key = "up"
        if m.focusSection > 0
            m.focusSection = m.focusSection - 1
            applyFocus()
            updateSpotlight()
            return true
        end if
        ' up from the top shelf goes to the shell's HUD on
        ' Android (the bell); Roku's shell owns that shuttle
        return false
    end if
    return true
end function

sub activateCard(card as object)
    act = card.action
    if act = invalid or act.kind = "none" then return
    if act.kind = "navigate"
        out = { destination: act.destination, id: act.id, season: act.season, episode: act.episode, highlightTrackId: act.highlightTrackId, channelName: act.channelName }
        m.top.navigateRequest = out
    else if act.kind = "play"
        out = { itemType: act.itemType, itemId: act.itemId, title: act.title, subtitle: act.subtitle, artwork: act.artwork, streamUrl: act.streamUrl, resumeMs: act.resumeMs, durationMs: act.durationMs, parentId: act.parentId }
        m.top.playRequest = out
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
    m.editorOpen = true
    args = {
        layout: hmCopyLayout(m.layout),
        sharedFlag: m.layoutShared,
        movieGenres: hmDistinctSortedGenres(m.catalog.movies),
        showGenres: hmDistinctSortedShowGenres(m.catalog.shows),
        catalog: m.layoutCatalog,
        libraries: m.catalog.libraries,
        theme: m.theme
    }
    m.editor.callFunc("openEditor", args)
    m.editor.visible = true
    m.editor.setFocus(true)
    return true
end function

sub onOpenEditorInitially()
    if m.top.openEditorInitially and m.loaded and not m.editorOpen then openEditor()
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
