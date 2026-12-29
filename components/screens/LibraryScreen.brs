' LibraryScreen — the Movies / TV Shows / per-library page.
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of TvCinemaVideoBrowse.kt
' (TvCinemaMoviesHub, TvCinemaTvHub, TvCinemaBrowseScaffold)
' + VideoBrowseScreens.kt (MoviesScreen / TvScreen) at
' Android main dece11d (0.8.4). All data shaping — the page
' set, the discover shelves, the SmartFilters grid model —
' lives in source/player/videologic.brs as pure functions;
' this file owns load orchestration, rendering and the
' focus/scroll model, in HomeScreen's grain.
'
' Modes (TvBrowseMode): DISCOVER (backdrop stage + shelves),
' LIBRARY (the filter pills + the full grid), COLLECTIONS
' (studio collections + named groups as full-width rows),
' GENRES (genre tiles). The header carries the page title,
' the page set's count, and the mode tabs.
'
' DESIGN PASS (Dec 11, 2026): the screen is drawn in the
' true 1920 frame at the 156 px gutter (MainScene's
' full-bleed map), at Android's x2 geometry — 264x392
' poster tiles, full-round pills in ONE header row, the
' gradient-stack backdrop behind all four modes, focus =
' white ring + 1.06 scale. The stage/backdrop swap follows
' SETTLED focus (a 200 ms timer, the enrichment cadence),
' and entry focus lands on the remembered per-page anchor
' card (shelf + card, kept across exits in m.anchors —
' Android delays the auto-focus ~90 ms; Roku applies it
' at the first build, which is the same paint).
' The page layout is read and applied: the hubs fetch
' /api/player/page-layout/<movies|tv> like Music and
' Listening fetch theirs, and vdArrangedHubShelves orders
' the Discover shelves by it.
' DIVERGENCE (marked): the Customize pill is drawn and
' focusable (Discover only, as Android's), but pressing it
' does nothing yet — Android opens PageRowsEditor (the
' HomeEditorSheet reused for the page); the port's
' HomeEditor is Home-shaped (static "Customize Home"
' title, a billboard switch the page editor hides, the
' legacy 1620 frame, HomeScreen's child), so the editor
' hand-off needs that component parameterized first. See
' openCustomize.
' DIVERGENCE: the stage's ambient color is the flat
' #151326 (Android extracts a hue from the focused card's
' art; BrightScript cannot read bitmap pixels — the same
' divergence Home and DetailScreen carry).
' DIVERGENCE: the focused tile's 16 dp shadow is not drawn
' (no shadow primitive; Home's and DetailScreen's
' treatment). The ring + scale carry the focus.
' DIVERGENCE: the clear-selection pill's mark is "×"
' (U+00D7) where Android draws "✕" — the system font's
' coverage decides, and × is the safe glyph.
' The filter seed: Android reseeds sorts from
' System.nanoTime(); Roku has no nanotime, so a pill press
' seeds from the wall clock's milliseconds (vdCyclePill
' takes the seed as a parameter for exactly this reason).

sub init()
    ' the session's catalog store (CatalogStoreTask): the page asks it
    ' for its lists instead of fetching + decoding the catalog itself
    m.store = invalid
    if m.global.hasField("catalogStore") then m.store = m.global.catalogStore
    if m.store <> invalid then m.store.observeField("libraryOut", "onStoreLibrary")
    m.storeSeq = 0
    m.storeReqId = ""
    m.storeBusy = false
    m.waitCollections = false
    m.collectionsTimer = CreateObject("roSGNode", "Timer")
    m.collectionsTimer.duration = 2
    m.collectionsTimer.repeat = false
    m.collectionsTimer.observeField("fire", "endWaitCollections")
    m.top.appendChild(m.collectionsTimer)
    m.canvasRect = m.top.findNode("canvasRect")
    m.bgGroup = m.top.findNode("bgGroup")
    m.contentGroup = m.top.findNode("contentGroup")
    m.headerGroup = m.top.findNode("headerGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.loadSpinner = m.top.findNode("loadSpinner")
    ' a BusySpinner draws nothing until its poster has an
    ' image (the PairingScreen idiom)
    if m.loadSpinner <> invalid then m.loadSpinner.poster.uri = "pkg:/images/spinner.png"
    m.clockGroup = m.top.findNode("clockGroup")
    m.theme = thDefaultTheme()
    ' the flat ambient the backdrop gradients tint (the
    ' artwork-extraction divergence in the header)
    m.ambient = "0x151326FF"
    ' the per-page focus anchors (Android's remembered
    ' shelf + card per page): component-lifetime state,
    ' deliberately NOT cleared by resetBrowseState — the
    ' shell reuses this one instance for every page, so
    ' the anchors are how a page remembers its place
    ' across exits.
    m.anchors = {}
    m.clockTimer = CreateObject("roSGNode", "Timer")
    m.clockTimer.duration = 15
    m.clockTimer.repeat = true
    m.clockTimer.observeField("fire", "onClockTimer")
    m.top.appendChild(m.clockTimer)
    ' the hub enrichment's 200 ms settle debounce
    ' (TvCinemaVideoBrowse delays 200 ms before fetching a
    ' settled card's detail)
    m.enrichTimer = CreateObject("roSGNode", "Timer")
    m.enrichTimer.duration = 0.2
    m.enrichTimer.repeat = false
    m.enrichTimer.observeField("fire", "onEnrichTimer")
    m.top.appendChild(m.enrichTimer)
    ' the stage/backdrop settle: the visual swap waits for
    ' focus to rest, on the same 200 ms cadence as the
    ' enrichment fetch (TvFocusSettle)
    m.stageTimer = CreateObject("roSGNode", "Timer")
    m.stageTimer.duration = 0.2
    m.stageTimer.repeat = false
    m.stageTimer.observeField("fire", "onStageTimer")
    m.top.appendChild(m.stageTimer)
    ' the motion engine (animlogic.brs, docs/motion-study.md)
    anInit()
    m.anTimer.observeField("fire", "anTimerFired")
    buildClock()
    resetBrowseState()
    updateClock()
    m.clockTimer.control = "start"
end sub

sub anTimerFired()
    anStep()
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
end sub

' The clock pill (TvCinemaBrowseScaffold's top-right HUD):
' full-round, black 36%, a white 12% ring, 13 sp SemiBold —
' DetailScreen's dtBuildClock idiom, at the header's top.
sub buildClock()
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

sub resetBrowseState()
    m.loaded = false
    m.loading = false
    m.revoked = false
    m.baseUrl = ""
    ' LibraryBuildTask state (see rebuildData): a build in
    ' flight belongs to the old page/profile — stop it, or
    ' its completion would draw stale data over the reset.
    if m.dataTask <> invalid
        m.dataTask.control = "STOP"
        m.top.removeChild(m.dataTask)
    end if
    m.dataTask = invalid
    m.dataDirty = false
    m.storeReqId = ""
    m.storeBusy = false
    m.waitCollections = false
    m.pendingCatalogData = invalid
    m.dataBuilt = false
    m.catalog = invalid
    m.collections = []
    m.collectionsLanded = false
    m.pageItems = []
    m.rowItems = []
    m.sortables = []
    m.decades = []
    m.knowsWatch = false
    m.shelves = []
    m.rawShelves = []
    m.pageLayoutRows = []
    m.pageArranged = false
    m.pageKey = ""
    m.pendingAnchor = invalid
    m.pageTitleText = ""
    m.countText = ""
    m.genreCounts = []
    m.namedGroups = []
    m.mode = "DISCOVER"
    m.filter = vdFilterDefault()
    m.selectedGenre = ""
    m.selectedGroup = ""
    m.tabIdx = 0
    m.tabNodes = []
    ' entry focus lands on content (the remembered anchor
    ' or the first card), never on the tab strip (G11)
    m.focusZone = "content"
    m.sections = []
    m.focusSection = 0
    m.scrollY = 0
    m.pills = []
    m.pillIdx = 0
    m.gridCards = []
    m.gridIdx = 0
    m.gridTop = 0
    m.gridWinFirst = -1
    m.gridFocus = invalid
    m.gridTiles = {}
    m.rows = []
    m.rowIdx = 0
    m.genreIdx = 0
    m.rowsScrollY = 0
    m.genreScrollY = 0
    m.shelvesTotalH = 0
    m.shelvesGroup = invalid
    m.gridGroup = invalid
    m.gridTiles = invalid
    m.pillNodes = []
    m.rowNodes = []
    m.genreTiles = []
    m.stageBackdrop = invalid
    m.stageInfo = invalid
    m.stageCard = invalid
    m.stageShownKey = ""
    m.stageBackdropUrl = ""
    m.logos = {}
    m.logoRequested = {}
    m.enrichCache = {}
    m.enrichPending = {}
    m.enrichInFlight = ""
    m.enrichInFlightCard = invalid
    m.enrichDebounceCard = invalid
    m.enrichDebounceKey = ""
    m.activeKey = ""
end sub

' ------------------------------------------------------------ load

' The page-layout key for this screen's kind: the TV hubs
' fetch "movies" / "tv" (TvCinemaVideoBrowse's
' rememberPageRows calls) — including for per-library
' pages, whose hubs share the page kind's layout.
function pageLayoutPage() as string
    if m.top.kind = "show" then return "tv"
    return "movies"
end function

' The page-layout fetch's device query (mirrors HomeScreen's
' layoutDeviceQuery). When vaultScreenId() came back "" (no
' entropy to mint one), the fetch proceeds WITHOUT a device
' id, because a literal device="" would normalize server-side
' to the shared slot and lie about which layout this screen
' is showing.
function pageLayoutDeviceQuery() as string
    screenId = vaultScreenId()
    if screenId = "" then return ""
    return "?device=" + hmUrlEncode(screenId)
end function

sub startLibrary()
    resetBrowseState()
    record = vaultLoad()
    if record = invalid
        m.top.deviceRevoked = true
        return
    end if
    m.baseUrl = vaultPlaceBase(record)
    while right(m.baseUrl, 1) = "/"
        m.baseUrl = left(m.baseUrl, len(m.baseUrl) - 1)
    end while
    m.loading = true
    m.loadingGroup.visible = true
    m.contentGroup.visible = false
    m.bgGroup.visible = false
    m.pageTitleText = m.top.pageTitle
    m.pageKey = m.top.kind + ":" + iplIntStr(m.top.libraryId)
    if m.anchors.DoesExist(m.pageKey) then m.pendingAnchor = m.anchors[m.pageKey]
    buildHeader()
    fireApi("collections", "get", "/api/player/collections", "")
    if m.store <> invalid
        ' the store has the catalog (or fetches it). the build waits for
        ' the collections call (a few hundred ms) so the page is derived
        ' once, not once without its collection shelves and again with
        m.waitCollections = true
        m.collectionsTimer.control = "start"
    else
        fireApi("catalog", "get", "/api/player/video-catalog", "")
    end if
    fireApi("pagelayout", "get", "/api/player/page-layout/" + pageLayoutPage() + pageLayoutDeviceQuery(), "")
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
    m.top.removeChild(task)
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
    if tag = "catalog"
        if outcome = "success" and data <> invalid
            ' The parsed body goes to the build task, which
            ' decodes it off this thread (the render-thread
            ' decode was the same watchdog risk as Home's).
            m.pendingCatalogData = data
            onCatalogLanded()
        else if not m.loaded
            ' the page set is unknowable without the catalog:
            ' an empty page (Android's failure lands the same
            ' empty scaffold)
            m.catalog = { movies: [], shows: [], recentEpisodes: [], youtube: [], kinds: { movies: false, shows: false, youtube: false }, libraries: [], watched: { movie: {}, episode: {}, youtube: {} } }
            onCatalogLanded()
        end if
        return
    end if
    if tag = "collections"
        if outcome = "success" and data <> invalid
            m.collections = hmParseCollections(data)
        end if
        m.collectionsLanded = true
        if m.waitCollections
            endWaitCollections()
        else if m.loaded
            rebuildData()
        end if
        return
    end if
    if tag = "pagelayout"
        if outcome = "success" and data <> invalid
            ' PageRows.take: the layout replaces the page's
            ' rows only when it carries a non-empty rows
            ' list; "arranged" is the response carrying a
            ' scope at all (Android reads scope != null —
            ' the server omits it until someone has arranged
            ' the page for this profile).
            parsed = lnParsePageLayoutResponse(data)
            if parsed.ok
                m.pageArranged = (hmPrimStr(data.scope) <> "")
                if parsed.hasRows and parsed.rows.Count() > 0
                    m.pageLayoutRows = parsed.rows
                else
                    m.pageLayoutRows = vdPageDefaultRows(pageLayoutPage())
                end if
                if m.dataBuilt
                    ' re-derive the Discover order under the
                    ' layout, keeping the person's place by
                    ' shelf id (indices may have moved)
                    keepShelfId = ""
                    keepCard = 0
                    if m.sections.Count() > 0 and m.focusSection >= 0 and m.focusSection < m.sections.Count()
                        keepShelfId = m.sections[m.focusSection].shelfId
                        keepCard = m.sections[m.focusSection].focusIdx
                    end if
                    refreshShelves()
                    buildContent()
                    if keepShelfId <> ""
                        for si = 0 to m.sections.Count() - 1
                            if m.sections[si].shelfId = keepShelfId
                                m.focusSection = si
                                sec = m.sections[si]
                                if keepCard >= sec.tiles.Count() then keepCard = sec.tiles.Count() - 1
                                if keepCard < 0 then keepCard = 0
                                sec.focusIdx = keepCard
                                applyFocus()
                                exit for
                            end if
                        end for
                    end if
                end if
            end if
        end if
        return
    end if
    if tag = "logos"
        if outcome = "success" and data <> invalid and rkType(data) = "roAssociativeArray" and data.DoesExist("logos") and rkType(data.logos) = "roAssociativeArray"
            for each k in data.logos
                v = hmResolveArtwork(m.baseUrl, hmPrimStr(data.logos[k]))
                if v <> "" then m.logos[k] = v
            end for
            if m.mode = "DISCOVER" then updateStage()
        end if
        return
    end if
    if tag = "enrich"
        key = m.enrichInFlight
        ecard = m.enrichInFlightCard
        m.enrichInFlight = ""
        m.enrichInFlightCard = invalid
        if key <> ""
            m.enrichPending.Delete(key)
            ' Android writes the enrichmentCache entry
            ' unconditionally — a failed fetch caches an
            ' empty entry and the card is never retried.
            entry = { overview: "", castLine: "", logo: "" }
            if ecard <> invalid and ecard.tmdbId > 0
                ' the entry's logo seeds from the prefetched
                ' logos, as Android's does
                lk = ecard.detailKind + ":" + iplIntStr(ecard.tmdbId)
                if m.logos.DoesExist(lk)
                    entry.logo = m.logos[lk]
                else if not m.logoRequested.DoesExist(lk)
                    ' Android's fallback when the prefetch
                    ' missed: one fetchLogos call for the key
                    m.logoRequested[lk] = true
                    fireApi("logos", "get", "/api/player/logos?items=" + lk, "")
                end if
            end if
            if outcome = "success" and data <> invalid
                if data.DoesExist("overview") then entry.overview = hmPrimStr(data.overview)
                names = []
                if data.DoesExist("cast") and rkType(data.cast) = "roArray"
                    for each c in data.cast
                        if rkType(c) = "roAssociativeArray" and c.DoesExist("name")
                            nm = hmPrimStr(c.name)
                            if nm <> "" then names.Push(nm)
                        end if
                        if names.Count() >= 4 then exit for
                    end for
                end if
                entry.castLine = hmJoinParts(names, ", ")
            end if
            m.enrichCache[key] = entry
            if m.mode = "DISCOVER" then updateStage()
        end if
        ' a card that settled while this fetch was in
        ' flight has already waited out its debounce in
        ' the pending set; it goes next
        nxt = m.enrichDebounceCard
        if nxt <> invalid and m.enrichInFlight = ""
            nk = nxt.detailKind + ":" + iplIntStr(nxt.detailId)
            if m.enrichPending.DoesExist(nk) and not m.enrichCache.DoesExist(nk) then startEnrich(nxt)
        end if
        return
    end if
end sub

sub onCatalogLanded()
    m.loading = false
    m.loaded = true
    ' The visibility flips and the logo prefetch ride the
    ' data build's completion now (onDataDone): the page
    ' has nothing to show until the task derives its lists.
    rebuildData()
end sub

' ------------------------------------------------------------ the data build (LibraryBuildTask)
' The task derives every list from the raw parsed catalog
' off this thread; its completion is the page's one data
' change event (onDataDone).

' The Discover shelves under the page layout (see the
' pagelayout landing): the task's raw shelves are the
' source; the layout orders/filters them.
sub refreshShelves()
    m.shelves = vdArrangedHubShelves(m.rawShelves, pageLayoutPage(), m.pageLayoutRows, m.pageArranged)
end sub

sub rebuildData()
    if m.dataTask <> invalid or m.storeBusy
        m.dataDirty = true
        return
    end if
    startDataBuild()
end sub

sub startDataBuild()
    if m.store <> invalid
        dt = CreateObject("roDateTime")
        m.storeSeq = m.storeSeq + 1
        m.storeReqId = "lib:" + m.top.kind + ":" + m.storeSeq.toStr()
        m.storeBusy = true
        m.dataDirty = false
        ' five minutes, Android's catalog age (fetchVideoCatalog)
        m.store.request = {
            id: m.storeReqId, op: "library", maxAge: 300,
            base: m.baseUrl, kind: m.top.kind, libraryId: m.top.libraryId,
            collections: m.collections, year: dt.GetYear()
        }
        return
    end if
    task = CreateObject("roSGNode", "LibraryBuildTask")
    if task = invalid
        ' No task, no page: fall back to the old inline
        ' derivation rather than sit on the loading state.
        rebuildDataInline()
        return
    end if
    dt = CreateObject("roDateTime")
    m.top.appendChild(task)
    task.observeField("done", "onDataDone")
    task.base = m.baseUrl
    task.kind = m.top.kind
    task.libraryId = m.top.libraryId
    task.catalogData = m.pendingCatalogData
    task.catalogIn = m.catalog
    task.collections = m.collections
    task.year = dt.GetYear()
    m.pendingCatalogData = invalid
    m.dataTask = task
    m.dataDirty = false
    task.control = "RUN"
end sub

sub endWaitCollections()
    if not m.waitCollections then return
    m.waitCollections = false
    m.collectionsTimer.control = "stop"
    if not m.revoked then onCatalogLanded()
end sub

sub onStoreLibrary(event as object)
    out = event.getData()
    if out = invalid or rkType(out) <> "roAssociativeArray" then return
    if m.storeReqId = "" or out.id <> m.storeReqId then return
    m.storeBusy = false
    if out.outcome = "unauthorized"
        if not m.revoked
            m.revoked = true
            m.top.deviceRevoked = true
        end if
        return
    end if
    if m.revoked then return
    applyDataBuild(out)
end sub

sub onDataDone(event as object)
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid then task = m.dataTask
    if task = invalid then return
    if not rkSameNode(task, m.dataTask)
        ' A superseded build (a reset stopped tracking it):
        ' drop it without applying anything.
        m.top.removeChild(task)
        return
    end if
    m.dataTask = invalid
    m.top.removeChild(task)
    ' A revocation that landed mid-build (Home's onBuildDone
    ' guards the same way): draw nothing, fire nothing.
    if m.revoked then return
    if task.catalogOut <> invalid then m.catalog = task.catalogOut
    applyDataBuild({
        pageItems: task.pageItems, rowItems: task.rowItems, sortables: task.sortables,
        decades: task.decades, knowsWatch: task.knowsWatch, shelves: task.shelves,
        genreCounts: task.genreCounts, namedGroups: task.namedGroups, pageCount: task.pageCount
    })
end sub

sub applyDataBuild(task as object)
    m.pageItems = task.pageItems
    m.rowItems = task.rowItems
    m.sortables = task.sortables
    m.decades = task.decades
    m.knowsWatch = task.knowsWatch
    m.rawShelves = task.shelves
    refreshShelves()
    m.genreCounts = task.genreCounts
    m.namedGroups = task.namedGroups
    ' the header count: "{n} films" / "{n} series"
    word = "films"
    if m.top.kind = "show" then word = "series"
    m.countText = iplIntStr(task.pageCount) + " " + word
    firstBuild = not m.dataBuilt
    m.dataBuilt = true
    if firstBuild
        m.loadingGroup.visible = false
        m.contentGroup.visible = true
        m.bgGroup.visible = true
    end if
    buildContent()
    if firstBuild then prefetchLogos()
    if m.dataDirty then rebuildData()
end sub

' The pre-task derivation, kept as the no-task fallback.
sub rebuildDataInline()
    if m.pendingCatalogData <> invalid
        m.catalog = hmDecodeCatalog(m.pendingCatalogData)
        m.pendingCatalogData = invalid
    end if
    if m.catalog = invalid
        ' Match the task path: an absent catalog builds the
        ' empty page rather than sitting on the loading state.
        m.catalog = { movies: [], shows: [], recentEpisodes: [], youtube: [], kinds: { movies: false, shows: false, youtube: false }, libraries: [], watched: { movie: {}, episode: {}, youtube: {} } }
    end if
    kind = m.top.kind
    m.pageItems = vdPageItems(m.catalog, kind, m.top.libraryId)
    copies = hmBuildCopies(m.catalog)
    if kind = "movie"
        m.rowItems = hmCopiesMovies(copies, m.pageItems)
    else
        m.rowItems = hmCopiesShows(copies, m.pageItems)
    end if
    m.sortables = vdBuildSortables(m.baseUrl, m.pageItems, kind)
    m.decades = vdLibraryDecades(m.sortables)
    m.knowsWatch = vdKnowsWatch(m.sortables)
    dt = CreateObject("roDateTime")
    year = dt.GetYear()
    hubCols = vdHubCollections(m.collections, kind)
    if kind = "movie"
        m.rawShelves = vdMovieShelves(m.baseUrl, m.rowItems, m.pageItems, hubCols, year)
        m.genreCounts = vdGenreCounts(m.rowItems)
        m.namedGroups = vdNamedGroups(m.rowItems)
    else
        recentEps = vdPageRecentEpisodes(m.catalog, m.pageItems)
        m.rawShelves = vdShowShelves(m.baseUrl, m.rowItems, m.pageItems, recentEps, hubCols)
        m.genreCounts = vdGenreCounts(m.pageItems)
        nets = vdNetworks(m.pageItems)
        m.namedGroups = []
        for each n in nets
            m.namedGroups.Push({ name: n.name, items: n.shows })
        end for
    end if
    refreshShelves()
    ' the header count: "{n} films" / "{n} series"
    word = "films"
    if kind = "show" then word = "series"
    m.countText = iplIntStr(m.pageItems.Count()) + " " + word
    firstBuild = not m.dataBuilt
    m.dataBuilt = true
    if firstBuild
        m.loadingGroup.visible = false
        m.contentGroup.visible = true
        m.bgGroup.visible = true
    end if
    buildContent()
    if firstBuild then prefetchLogos()
end sub

' The top shelves' logos, batched like Home's prefetch
' (12 per call, the client's own cap; the logos endpoint
' is keyed kind:tmdbId): the stage's logo is ready by the
' time focus settles, without fanning a request out over
' every title in the catalog.
sub prefetchLogos()
    keys = []
    seen = {}
    for si = 0 to m.shelves.Count() - 1
        if si >= 3 then exit for
        for each card in m.shelves[si].cards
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
        items = ""
        chunk = 0
        while start < keys.Count() and chunk < 12
            if items <> "" then items = items + ","
            items = items + keys[start]
            m.logoRequested[keys[start]] = true
            start = start + 1
            chunk = chunk + 1
        end while
        if items <> "" then fireApi("logos", "get", "/api/player/logos?items=" + items, "")
    end while
end sub

' ------------------------------------------------------------ header
' TvCinemaBrowseScaffold's header, ONE row at the top:
' the page title (20 sp ExtraBold), the set's count (12 sp
' SemiBold, white 56%), then the mode tabs as full-round
' pills (12.5 sp Bold, 28 px of side padding, 49 px tall).
' The Customize pill trails the tabs on Discover only.
' The row is rebuilt on every focus change — cheap label
' and pill nodes at real text metrics (uiTextWidth), so
' nothing is estimated.

function tabLabels() as object
    return ["Discover", "All " + m.top.pageTitle, "Collections", "Genres"]
end function

' A full-round pill in one of its three states:
'   focused  — white fill, theme-ink text
'   selected — the accent at 30% with an accent ring
'   resting  — black 34% with a white 14% ring
' Shared by the mode tabs and the Library filter pills
' (TvCinemaBrowseScaffold draws both the same way).
function buildPill(label as string, state as string) as object
    w = uiTextWidth(label, 12.5, "bold") + 56
    g = uiGroup(0, 0)
    bg = uiRound(0, 0, w, 49, 24, "0x00000057")
    g.appendChild(bg)
    ring = uiRing(0, 0, w, 49, 24, 2, "0xFFFFFF24")
    g.appendChild(ring)
    lab = uiLabel(label, 0, 0, w, 49, 12.5, "bold", "0xFFFFFFFF", "center")
    g.appendChild(lab)
    node = { group: g, bg: bg, ring: ring, label: lab, w: w }
    stylePill(node, state)
    return node
end function

sub stylePill(node as object, state as string)
    if state = "focused"
        uiTint(node.bg, "0xFFFFFFFF")
        uiTint(node.ring, "0xFFFFFFFF")
        node.label.color = m.theme.ink
    else if state = "selected"
        uiTint(node.bg, thAlpha(m.theme.accent, "4D"))
        uiTint(node.ring, m.theme.accent)
        node.label.color = m.theme.accent_light
    else
        uiTint(node.bg, "0x00000057")
        uiTint(node.ring, "0xFFFFFF24")
        node.label.color = "0xFFFFFFFF"
    end if
end sub

sub buildHeader()
    while m.headerGroup.getChildCount() > 0
        m.headerGroup.removeChildIndex(0)
    end while
    titleW = uiTextWidth(m.pageTitleText, 20, "extrabold")
    if titleW > 560 then titleW = 560
    m.titleLabel = uiLabel(m.pageTitleText, 156, 32, titleW + 4, 48, 20, "extrabold", "0xFFFFFFFF", "left")
    m.headerGroup.appendChild(m.titleLabel)
    x = 156 + titleW + 20
    m.countLabel = uiLabel(m.countText, x, 44, 320, 29, 12, "semibold", "0xFFFFFF8F", "left")
    m.headerGroup.appendChild(m.countLabel)
    if m.countText <> "" then x = x + uiTextWidth(m.countText, 12, "semibold") + 20
    labels = tabLabels()
    modes = ["DISCOVER", "LIBRARY", "COLLECTIONS", "GENRES"]
    m.tabNodes = []
    for i = 0 to labels.Count() - 1
        state = "resting"
        if m.focusZone = "tabs" and m.tabIdx = i
            state = "focused"
        else if m.mode = modes[i]
            state = "selected"
        end if
        pn = buildPill(labels[i], state)
        pn.group.translation = [x, 32]
        m.headerGroup.appendChild(pn.group)
        pn.mode = modes[i]
        m.tabNodes.Push(pn)
        x = x + pn.w + 20
    end for
    if m.mode = "DISCOVER"
        ' TvCinemaBrowseScaffold's Customize pill — present
        ' whenever a page layout exists for the page (this
        ' port always has one: the read side is wired).
        state = "resting"
        if m.focusZone = "tabs" and m.tabIdx = 4 then state = "focused"
        pn = buildPill("Customize", state)
        pn.group.translation = [x, 32]
        m.headerGroup.appendChild(pn.group)
        pn.mode = "CUSTOMIZE"
        m.tabNodes.Push(pn)
    end if
end sub

' DIVERGENCE (the header note): Android's Customize pill
' opens PageRowsEditor — the shared layout editor — for
' this page. The port's HomeEditor cannot serve a page
' yet (it is Home-shaped: static title, the billboard
' switch the page editor hides, the legacy 1620 frame,
' and it lives as HomeScreen's child), so the pill is
' drawn and focusable and pressing it does nothing. The
' layout read side IS wired: a page arranged on any other
' client orders this screen's shelves today.
sub openCustomize()
end sub

' ------------------------------------------------------------ modes

sub setMode(mode as string)
    if mode = m.mode
        buildContent()
        return
    end if
    m.mode = mode
    if mode <> "LIBRARY"
        m.selectedGenre = ""
        m.selectedGroup = ""
    end if
    modes = ["DISCOVER", "LIBRARY", "COLLECTIONS", "GENRES"]
    for i = 0 to modes.Count() - 1
        if modes[i] = mode then m.tabIdx = i
    end for
    m.focusSection = 0
    m.gridIdx = 0
    m.rowIdx = 0
    m.genreIdx = 0
    m.pillIdx = 0
    buildHeader()
    buildContent()
end sub

' The backdrop: Android's stage art with the gradient
' stack over it, behind ALL FOUR modes (each mode's
' scaffold call passes the same backdrop — the focused
' card's art, settled). Built once per buildContent; the
' settle timer swaps the poster and the info block.
sub buildBackdrop()
    while m.bgGroup.getChildCount() > 0
        m.bgGroup.removeChildIndex(0)
    end while
    m.bgGroup.appendChild(uiRect(0, 0, 1920, 1080, m.ambient))
    m.stageBackdrop = CreateObject("roSGNode", "Poster")
    m.stageBackdrop.translation = [499, 0]
    m.stageBackdrop.width = 1421
    m.stageBackdrop.height = 713
    m.stageBackdrop.loadDisplayMode = "scaleToFill"
    rkArt(m.stageBackdrop, m.stageBackdropUrl)
    m.bgGroup.appendChild(m.stageBackdrop)
    m.bgGroup.appendChild(uiGradient("grad_spot_h", 499, 0, 1421, 713, m.ambient))
    m.bgGroup.appendChild(uiGradient("grad_spot_v_black", 499, 0, 1421, 713, "0x000000FF"))
    m.bgGroup.appendChild(uiGradient("grad_spot_v_amb", 499, 0, 1421, 713, m.ambient))
    m.stageInfo = CreateObject("roSGNode", "Group")
    m.bgGroup.appendChild(m.stageInfo)
end sub

sub buildContent()
    buildBackdrop()
    while m.contentGroup.getChildCount() > 0
        m.contentGroup.removeChildIndex(0)
    end while
    if not m.loaded then return
    m.sections = []
    m.gridTiles = invalid
    if m.mode = "DISCOVER"
        buildShelves()
    else if m.mode = "LIBRARY"
        buildLibrary()
    else if m.mode = "COLLECTIONS"
        buildCollections()
    else if m.mode = "GENRES"
        buildGenres()
    end if
    ' re-entry: the remembered anchor (see init) puts the
    ' place back — Discover only; the other modes always
    ' started at their first row on Android too (their
    ' remembers are per-screen-instance there, and the
    ' port's single shared instance resets them in
    ' setMode/startLibrary the same way).
    if m.pendingAnchor <> invalid
        a = m.pendingAnchor
        m.pendingAnchor = invalid
        if m.mode = "DISCOVER" and m.sections.Count() > 0
            si = a.shelf
            if si >= m.sections.Count() then si = m.sections.Count() - 1
            if si < 0 then si = 0
            m.focusSection = si
            sec = m.sections[si]
            ci = a.card
            if ci >= sec.tiles.Count() then ci = sec.tiles.Count() - 1
            if ci < 0 then ci = 0
            sec.focusIdx = ci
        end if
    end if
    if m.mode = "DISCOVER"
        settleStage()
        updateStage()
    else if m.mode = "LIBRARY"
        settleStage()
    end if
    applyFocus()
end sub

' ------------------------------------------------------------ the stage
' The stage text block sits over the backdrop's lower
' left: a 957 px column bottom-anchored at y 413 (the
' stage is 421 px tall; Android's block bottom-pads 8).
' It draws the SETTLED card (m.stageCard), swapped by the
' settle timer — fast focus moves never repaint it.

' How many lines `text` takes at `width` under (sp,
' weight) — greedy word wrap on the measured widths
' (DetailScreen's dtWrapCount, same idiom).
function lbWrapCount(text as string, width as integer, sp as float, weight as string) as integer
    if text = "" then return 0
    words = text.split(" ")
    lines = 1
    cur = ""
    for each w in words
        trial = w
        if cur <> "" then trial = cur + " " + w
        if uiTextWidth(trial, sp, weight) > width and cur <> ""
            lines = lines + 1
            cur = w
        else
            cur = trial
        end if
    end for
    return lines
end function

sub updateStage()
    if m.mode <> "DISCOVER" or m.stageInfo = invalid then return
    card = m.stageCard
    if card = invalid then card = activeCard()
    while m.stageInfo.getChildCount() > 0
        m.stageInfo.removeChildIndex(0)
    end while
    if card = invalid
        if m.stageBackdrop <> invalid then rkArt(m.stageBackdrop, "")
        return
    end if
    entry = invalid
    if card.detailKind <> "" and card.detailId > 0
        ekey = card.detailKind + ":" + iplIntStr(card.detailId)
        if m.enrichCache.DoesExist(ekey) then entry = m.enrichCache[ekey]
    end if
    overview = card.overview
    if entry <> invalid and entry.overview <> "" then overview = entry.overview
    castLine = ""
    if entry <> invalid then castLine = entry.castLine
    ' the stage logo rides the enrichment entry (seeded
    ' from the prefetched logos, as Android's is); the
    ' prefetch map itself is the same source, read directly
    ' for cards whose enrichment has not landed yet
    logoUrl = ""
    if entry <> invalid and entry.logo <> "" then logoUrl = entry.logo
    if logoUrl = "" and card.tmdbId > 0 and m.logos.DoesExist(card.detailKind + ":" + iplIntStr(card.tmdbId))
        logoUrl = m.logos[card.detailKind + ":" + iplIntStr(card.tmdbId)]
    end if
    ' measure the block bottom-up: the logo (or a title of
    ' up to two lines), the subtitle, the meta row, the
    ' overview (two lines at most), the cast line — 10 px
    ' between blocks, the whole column bottom-anchored.
    blocks = []
    if logoUrl <> ""
        blocks.Push({ kind: "logo", h: 120 })
    else
        tl = lbWrapCount(card.title, 957, 26, "extrabold")
        if tl > 2 then tl = 2
        if tl < 1 then tl = 1
        blocks.Push({ kind: "title", h: tl * 68 })
    end if
    if card.subtitle <> "" then blocks.Push({ kind: "subtitle", h: 35 })
    if card.chips.Count() > 0 or card.ratingText <> "" or card.contentRating <> "" then blocks.Push({ kind: "meta", h: 32 })
    if overview <> ""
        ol = lbWrapCount(overview, 957, 13, "regular")
        if ol > 2 then ol = 2
        blocks.Push({ kind: "overview", h: ol * 36 })
    end if
    if castLine <> "" then blocks.Push({ kind: "cast", h: 29 })
    total = 0
    for i = 0 to blocks.Count() - 1
        total = total + blocks[i].h
        if i > 0 then total = total + 10
    end for
    y = 413 - total
    for each b in blocks
        if b.kind = "logo"
            logo = CreateObject("roSGNode", "Poster")
            logo.translation = [156, y]
            logo.width = 804
            logo.height = 120
            logo.loadDisplayMode = "scaleToFit"
            rkArt(logo, logoUrl)
            rkLogoBottomStart(logo)
            m.stageInfo.appendChild(logo)
        else if b.kind = "title"
            m.stageInfo.appendChild(uiParagraph(card.title, 156, y, 957, 26, 34, 2, "extrabold", "0xFFFFFFFF"))
        else if b.kind = "subtitle"
            m.stageInfo.appendChild(uiLabel(card.subtitle, 156, y, 957, 35, 14.5, "semibold", "0xFFFFFFE6", "left"))
        else if b.kind = "meta"
            x = 156
            chipsText = hmJoinParts(card.chips, "  ·  ")
            if chipsText <> ""
                m.stageInfo.appendChild(uiLabel(chipsText, x, y + 2, 700, 30, 12.5, "medium", "0xFFFFFFC7", "left"))
                x = x + uiTextWidth(chipsText, 12.5, "medium") + 16
            end if
            if card.ratingText <> ""
                m.stageInfo.appendChild(uiLabel(card.ratingText, x, y + 2, 140, 30, 12.5, "bold", "0xFBBF24FF", "left"))
                x = x + uiTextWidth(card.ratingText, 12.5, "bold") + 16
            end if
            if card.contentRating <> ""
                ' the content rating as a bordered box (the
                ' same treatment as DetailScreen's meta row)
                bw = uiTextWidth(card.contentRating, 10, "bold") + 20
                m.stageInfo.appendChild(uiRing(x, y + 3, bw, 26, 8, 2, "0xFFFFFF6B"))
                m.stageInfo.appendChild(uiLabel(card.contentRating, x, y + 3, bw, 26, 10, "bold", "0xFFFFFFFF", "center"))
            end if
        else if b.kind = "overview"
            m.stageInfo.appendChild(uiParagraph(overview, 156, y, 957, 13, 18, 2, "regular", "0xFFFFFFD6"))
        else if b.kind = "cast"
            m.stageInfo.appendChild(uiLabel(castLine, 156, y, 957, 29, 12, "regular", "0xFFFFFF8F", "left"))
        end if
        y = y + b.h + 10
    end for
    maybeEnrich(card)
end sub

' ------------------------------------------------------------ the settled-focus swap

' Focus moves call this (via applyFocus): when the
' focused card differs from the one the stage shows, the
' settle timer starts; a further move restarts it, so
' the backdrop and the stage text only swap once focus
' rests — TvFocusSettle's shape.
sub scheduleStage()
    if m.mode <> "DISCOVER" and m.mode <> "LIBRARY" then return
    if m.mode = "LIBRARY" and m.focusZone <> "grid" then return
    if m.mode = "DISCOVER" and m.focusZone <> "content" then return
    card = activeCard()
    if card = invalid then return
    if card.key = m.stageShownKey then return
    m.stageTimer.control = "stop"
    m.stageTimer.control = "start"
end sub

sub onStageTimer()
    settleStage()
end sub

sub settleStage()
    if m.mode <> "DISCOVER" and m.mode <> "LIBRARY" then return
    card = activeCard()
    if card = invalid then return
    if card.key = m.stageShownKey then return
    m.stageShownKey = card.key
    m.stageCard = card
    m.stageBackdropUrl = card.backdropUrl
    if m.stageBackdrop <> invalid then rkArt(m.stageBackdrop, card.backdropUrl)
    if m.mode = "DISCOVER" then updateStage()
end sub

' ------------------------------------------------------------ hub enrichment
' TvCinemaVideoBrowse's enrichment: when focus settles on
' a card whose detail the hub doesn't know yet, the hub
' fetches /api/player/detail/<kind>/<id> (200 ms debounce,
' one fetch in flight) for the overview, the cast line and
' a logo. A movie card's id is its movie id, a show card's
' its show id (the same ids the detail page opens).

sub maybeEnrich(card as object)
    if card.detailKind = "" or card.detailId = 0 then return
    key = card.detailKind + ":" + iplIntStr(card.detailId)
    if m.enrichCache.DoesExist(key) then return
    if m.enrichPending.DoesExist(key)
        if m.enrichInFlight <> key and m.enrichDebounceKey <> key
            m.enrichDebounceCard = card
            m.enrichDebounceKey = key
            m.enrichTimer.control = "stop"
            m.enrichTimer.control = "start"
        end if
        return
    end if
    m.enrichPending[key] = true
    m.enrichDebounceCard = card
    m.enrichDebounceKey = key
    m.enrichTimer.control = "stop"
    m.enrichTimer.control = "start"
end sub

sub onEnrichTimer()
    card = m.enrichDebounceCard
    if card = invalid then return
    if m.enrichInFlight <> "" then return
    startEnrich(card)
end sub

sub startEnrich(card as object)
    key = card.detailKind + ":" + iplIntStr(card.detailId)
    m.enrichInFlight = key
    m.enrichInFlightCard = card
    fireApi("enrich", "get", "/api/video/detail/" + card.detailKind + "/" + iplIntStr(card.detailId), "")
end sub

' ------------------------------------------------------------ discover shelves
' Each shelf: a header (16 sp Bold title, the subtitle
' beside it at 12 sp Medium, white 55%) and a card row
' under it. The shelves column is clipped to the frame
' below the stage and scrolls as one column; each row
' scrolls horizontally on its own translation.

sub buildShelves()
    clip = CreateObject("roSGNode", "Group")
    clip.clippingRect = [0, 429, 1920, 651]
    m.contentGroup.appendChild(clip)
    m.shelvesGroup = CreateObject("roSGNode", "Group")
    clip.appendChild(m.shelvesGroup)
    m.sections = []
    y = 0
    for si = 0 to m.shelves.Count() - 1
        section = buildShelfRow(m.shelves[si], si, y)
        m.sections.Push(section)
        y = y + section.height
    end for
    m.shelvesTotalH = y
    if m.focusSection >= m.sections.Count() then m.focusSection = m.sections.Count() - 1
    if m.focusSection < 0 then m.focusSection = 0
    if m.sections.Count() > 0
        sec = m.sections[m.focusSection]
        if sec.focusIdx >= sec.tiles.Count() then sec.focusIdx = sec.tiles.Count() - 1
        if sec.focusIdx < 0 then sec.focusIdx = 0
    end if
end sub

function buildShelfRow(shelf as object, shelfIdx as integer, topY as integer) as object
    group = uiGroup(0, topY)
    group.clippingRect = [0, 0, 1920, 486]
    m.shelvesGroup.appendChild(group)
    group.appendChild(uiLabel(shelf.title, 156, 0, 1200, 38, 16, "bold", "0xFFFFFFFF", "left"))
    if shelf.subtitle <> ""
        tw = uiTextWidth(shelf.title, 16, "bold")
        group.appendChild(uiLabel("· " + shelf.subtitle, 156 + tw + 16, 5, 1000, 30, 12, "medium", "0xFFFFFF8C", "left"))
    end if
    rowGroup = uiGroup(0, 58)
    group.appendChild(rowGroup)
    tiles = []
    x = 156
    for each card in shelf.cards
        tile = buildBrowseTile(card)
        tile.group.translation = [x, 0]
        rowGroup.appendChild(tile.group)
        tiles.Push(tile)
        x = x + 292
    end for
    return { shelfIdx: shelfIdx, shelfId: shelf.id, group: group, rowGroup: rowGroup, top: topY, height: 486, tiles: tiles, cards: shelf.cards, focusIdx: 0, rowTx: 0 }
end function

' The browse tile, shared by the Discover shelves and the
' Library grid (TvCinemaPosterTile): a 264x392 poster at
' radius 22 on the theme's Panel2, a white 8% resting
' ring, and the rank/badge chip at the top-left. The tile
' group rides at 0.99 opacity permanently — it scales on
' focus and its artwork is a MaskGroup (the device
' lesson: a scaled group holding a mask paints its
' bounding box black on the direct render path).
' posters for the shelves in view (the focused one, one above, two
' below) from just left of each row's scroll to a screen past it
sub libLoadArtWindow()
    if m.sections.Count() = 0 then return
    for si = m.focusSection - 1 to m.focusSection + 2
        if si >= 0 and si < m.sections.Count()
            sec = m.sections[si]
            first = int(-sec.rowTx / 292)
            for ti = first - 1 to first + 8
                if ti >= 0 and ti < sec.tiles.Count()
                    tile = sec.tiles[ti]
                    if not tile.artSet and tile.art <> invalid
                        tile.artSet = true
                        rkArt(tile.art, tile.card.posterUrl)
                    end if
                end if
            end for
        end if
    end for
end sub

function buildBrowseTile(card as object) as object
    group = uiGroup(0, 0)
    group.scaleRotateCenter = [132, 196]
    group.opacity = 0.99
    group.appendChild(uiRound(0, 0, 264, 392, 22, m.theme.panel2))
    artNode = invalid
    if card.posterUrl <> ""
        ' the poster loads when the tile comes near the screen
        ' (libLoadArtWindow): built with its url, every tile of every
        ' shelf asked for its poster at once and the ones on screen
        ' waited behind hundreds off it
        art = uiArt("", 0, 0, 264, 392, 22, "")
        artNode = art.poster
        group.appendChild(art.group)
    else
        group.appendChild(uiLabel(ucase(left(card.title, 1)), 0, 0, 264, 392, 40, "extrabold", m.theme.text_secondary, "center"))
    end if
    group.appendChild(uiRing(0, 0, 264, 392, 22, 2, "0xFFFFFF14"))
    chipText = ""
    if card.rank > 0
        chipText = "#" + iplIntStr(card.rank)
    else if card.badge <> ""
        chipText = card.badge
    end if
    if chipText <> ""
        chipGroup = uiGroup(14, 14)
        if card.rank > 0
            cw = uiTextWidth(chipText, 11, "extrabold") + 28
            chipGroup.appendChild(uiRound(0, 0, cw, 30, 12, "0x0B0D14D9"))
            chipGroup.appendChild(uiRing(0, 0, cw, 30, 12, 2, "0xFBBF24B3"))
            chipGroup.appendChild(uiLabel(chipText, 0, 0, cw, 30, 11, "extrabold", "0xFBBF24FF", "center"))
        else
            cw = uiTextWidth(chipText, 10, "bold") + 24
            chipGroup.appendChild(uiRound(0, 0, cw, 30, 10, "0x000000B8"))
            chipGroup.appendChild(uiLabel(chipText, 0, 0, cw, 30, 10, "bold", "0xFFFFFFFF", "center"))
        end if
        group.appendChild(chipGroup)
    end if
    ring = uiRing(0, 0, 264, 392, 22, 5, "0xFFFFFFFF")
    ring.visible = false
    group.appendChild(ring)
    return { group: group, ring: ring, card: card, art: artNode, artSet: false }
end function

' ------------------------------------------------------------ library (the grid)
' The filter bar under the header (full-round pills, the
' same builder as the tabs) and the full grid below it:
' six columns of the shared poster tile with the title
' captioned under each. The grid draws a window of rows
' around the focused row (the same window scheme as
' before, at the new pitch).

sub buildLibrary()
    m.gridCards = []
    sorted = vdFilterSortables(m.sortables, m.selectedGenre, m.selectedGroup, m.filter)
    for each s in sorted
        m.gridCards.Push(s.card)
    end for
    if m.gridIdx >= m.gridCards.Count() then m.gridIdx = m.gridCards.Count() - 1
    if m.gridIdx < 0 then m.gridIdx = 0
    bar = uiGroup(156, 97)
    m.contentGroup.appendChild(bar)
    m.pillNodes = []
    pills = currentPills()
    x = 0
    for i = 0 to pills.Count() - 1
        p = pills[i]
        state = "resting"
        if p.selected then state = "selected"
        pn = buildPill(p.label, state)
        pn.group.translation = [x, 0]
        bar.appendChild(pn.group)
        pn.id = p.id
        pn.selected = p.selected
        m.pillNodes.Push(pn)
        x = x + pn.w + 16
    end for
    ' the filtered count, right-aligned at the frame's
    ' right edge (Android's bar carries it at the end)
    countText = iplIntStr(m.gridCards.Count()) + " titles"
    cw = uiTextWidth(countText, 12.5, "semibold")
    bar.appendChild(uiLabel(countText, 1920 - 56 - cw - 156, 12, cw + 4, 30, 12.5, "semibold", "0xFFFFFFA6", "right"))
    clip = CreateObject("roSGNode", "Group")
    clip.clippingRect = [0, 158, 1920, 922]
    m.contentGroup.appendChild(clip)
    m.gridGroup = CreateObject("roSGNode", "Group")
    clip.appendChild(m.gridGroup)
    m.gridTop = 0
    m.gridWinFirst = -1
    m.gridFocus = invalid
    m.gridTiles = {}
    buildGridWindow()
end sub

' The pill set for the current filter: the selection's
' clear pill first (when a genre/group selection is
' active), then SmartFilters' own pills (vdPills).
function currentPills() as object
    out = []
    selName = m.selectedGenre
    if selName = "" then selName = m.selectedGroup
    if selName <> ""
        out.Push({ id: "clearSel", label: selName + " ×", selected: true })
    end if
    for each p in vdPills(m.filter, m.decades, m.knowsWatch)
        out.Push(p)
    end for
    return out
end function

sub stylePills()
    if m.pillNodes = invalid then return
    for i = 0 to m.pillNodes.Count() - 1
        pn = m.pillNodes[i]
        state = "resting"
        if m.focusZone = "pills" and m.pillIdx = i
            state = "focused"
        else if pn.selected
            state = "selected"
        end if
        stylePill(pn, state)
    end for
end sub

' Two complete rows fit. Clip and translate in the same coordinate space:
' the group scrolls once, cells always use absolute row numbers.
sub buildGridWindow()
    if m.gridGroup = invalid then return
    m.gridTop = vdGridTop(m.gridIdx, m.gridCards.Count(), m.gridTop)
    m.gridGroup.translation = [0, -m.gridTop * 470]
    first = m.gridTop - 1
    if first < 0 then first = 0
    last = m.gridTop + 2
    rowCount = (m.gridCards.Count() + 5) \ 6
    if last >= rowCount then last = rowCount - 1
    if first = m.gridWinFirst and last = m.gridWinLast then return
    m.gridWinFirst = first
    m.gridWinLast = last
    ' Keep overlapping rows and their poster requests across scrolls.
    for each k in m.gridTiles.keys()
        tile = m.gridTiles[k]
        if tile.gridRow < first or tile.gridRow > last
            m.gridGroup.removeChild(tile.cell)
            m.gridTiles.delete(k)
        end if
    end for
    for r = first to last
        for c = 0 to 5
            idx = r * 6 + c
            if idx < m.gridCards.Count() and not m.gridTiles.DoesExist(iplIntStr(idx))
                card = m.gridCards[idx]
                cell = uiGroup(156 + c * 292, 172 + r * 470)
                tile = buildBrowseTile(card)
                ' the grid is windowed already: its posters load at once
                ' (buildBrowseTile leaves the uri for the shelves' lazy window)
                if tile.art <> invalid
                    rkArt(tile.art, card.posterUrl)
                    tile.artSet = true
                end if
                cell.appendChild(tile.group)
                cell.appendChild(uiLabel(card.title, 0, 404, 264, 29, 12, "semibold", "0xFFFFFFEB", "left"))
                tile.cell = cell
                tile.gridRow = r
                m.gridGroup.appendChild(cell)
                m.gridTiles[iplIntStr(idx)] = tile
            end if
        end for
    end for
end sub

' ------------------------------------------------------------ collections
' Android draws ONE list: studio collections first, then
' the server's named groups — full-width rows (radius 32,
' black 36% + white 12% ring) carrying a strip of mini
' posters (92x136 at radius 14) and the row's name and
' counts. Focus flips the row to a white fill — title to
' the theme ink, subtitle to #475569.

sub buildCollections()
    m.rows = []
    kind = m.top.kind
    for each c in vdHubCollections(m.collections, kind)
        m.rows.Push({ type: "collection", c: c })
    end for
    word = "films"
    if kind = "show" then word = "series"
    for each g in m.namedGroups
        m.rows.Push({ type: "group", name: g.name, items: g.items, word: word })
    end for
    if m.rowIdx >= m.rows.Count() then m.rowIdx = m.rows.Count() - 1
    if m.rowIdx < 0 then m.rowIdx = 0
    clip = CreateObject("roSGNode", "Group")
    clip.clippingRect = [0, 100, 1920, 980]
    m.contentGroup.appendChild(clip)
    rowsGroup = uiGroup(0, 108 - m.rowsScrollY)
    clip.appendChild(rowsGroup)
    m.rowsGroup = rowsGroup
    m.rowNodes = []
    for i = 0 to m.rows.Count() - 1
        row = m.rows[i]
        g = uiGroup(156, i * 208)
        bg = uiRound(0, 0, 1708, 184, 32, "0x0000005C")
        g.appendChild(bg)
        ring = uiRing(0, 0, 1708, 184, 32, 2, "0xFFFFFF1F")
        g.appendChild(ring)
        posters = []
        title = ""
        subtitle = ""
        if row.type = "collection"
            posters = vdCollectionRowPosters(m.baseUrl, row.c, kind)
            title = row.c.name
            if row.c.pinned then title = "★ " + title
            subtitle = iplIntStr(row.c.members.Count()) + " titles · SoulSync Collection"
        else
            title = row.name
            subtitle = iplIntStr(row.items.Count()) + " " + row.word
            taken = 0
            for each it in row.items
                if taken >= 4 then exit for
                u = ""
                if kind = "movie" then u = hmMoviePosterW(m.baseUrl, it.id, 185) else u = hmShowPosterW(m.baseUrl, it.id, 185)
                if u <> ""
                    posters.Push(u)
                    taken = taken + 1
                end if
            end for
        end if
        px = 24
        for each u in posters
            art = uiArt(u, px, 24, 92, 136, 14, "")
            g.appendChild(art.group)
            px = px + 104
        end for
        textX = px + 32
        titleNode = uiLabel(title, textX, 56, 1708 - textX - 24, 38, 16, "bold", "0xFFFFFFFF", "left")
        g.appendChild(titleNode)
        subtitleNode = uiLabel(subtitle, textX, 100, 1708 - textX - 24, 30, 12.5, "regular", "0xFFFFFFA6", "left")
        g.appendChild(subtitleNode)
        rowsGroup.appendChild(g)
        m.rowNodes.Push({ group: g, bg: bg, ring: ring, title: titleNode, subtitle: subtitleNode, row: row })
    end for
end sub

' ------------------------------------------------------------ genres
' Genre tiles: four columns, at least 352 px wide (406 at
' this frame), radius 32, black 38% + white 14% ring,
' 36 px of padding — the genre name (17 sp ExtraBold)
' over its title count (12.5 sp Medium). Focus flips the
' tile to a white fill, ink name, #475569 count.

sub buildGenres()
    clip = CreateObject("roSGNode", "Group")
    clip.clippingRect = [0, 100, 1920, 980]
    m.contentGroup.appendChild(clip)
    gg = uiGroup(0, 108 - m.genreScrollY)
    clip.appendChild(gg)
    m.genreGroup = gg
    if m.genreIdx >= m.genreCounts.Count() then m.genreIdx = m.genreCounts.Count() - 1
    if m.genreIdx < 0 then m.genreIdx = 0
    m.genreTiles = []
    for i = 0 to m.genreCounts.Count() - 1
        gc = m.genreCounts[i]
        col = i mod 4
        row = i \ 4
        g = uiGroup(156 + col * 434, row * 180)
        bg = uiRound(0, 0, 406, 152, 32, "0x00000061")
        g.appendChild(bg)
        ring = uiRing(0, 0, 406, 152, 32, 2, "0xFFFFFF24")
        g.appendChild(ring)
        name = uiLabel(gc.name, 36, 36, 334, 41, 17, "extrabold", "0xFFFFFFFF", "left")
        g.appendChild(name)
        cnt = uiLabel(iplIntStr(gc.count) + " titles", 36, 84, 334, 30, 12.5, "medium", "0xFFFFFFA6", "left")
        g.appendChild(cnt)
        gg.appendChild(g)
        m.genreTiles.Push({ group: g, bg: bg, ring: ring, name: name, cnt: cnt, gc: gc })
    end for
end sub

' ------------------------------------------------------------ focus

function activeCard() as object
    if m.mode = "DISCOVER"
        if m.sections.Count() = 0 or m.focusSection < 0 or m.focusSection >= m.sections.Count() then return invalid
        sec = m.sections[m.focusSection]
        if sec.tiles.Count() = 0 then return invalid
        return sec.tiles[sec.focusIdx].card
    end if
    if m.mode = "LIBRARY"
        if m.gridCards.Count() = 0 then return invalid
        return m.gridCards[m.gridIdx]
    end if
    return invalid
end function

sub applyFocus()
    buildHeader()
    if m.mode = "DISCOVER"
        if m.shelvesGroup = invalid then return
        ' only the tile losing focus and the one gaining it change (the
        ' old loop re-tweened every tile on the page on each key)
        newTile = invalid
        if m.focusZone = "content" and m.focusSection >= 0 and m.focusSection < m.sections.Count()
            fsec = m.sections[m.focusSection]
            if fsec.focusIdx >= 0 and fsec.focusIdx < fsec.tiles.Count() then newTile = fsec.tiles[fsec.focusIdx]
        end if
        old = m.libFocusedTile
        if old <> invalid and (newTile = invalid or not rkSameNode(old.group, newTile.group))
            old.ring.visible = false
            ' the browse tile's focus scale animates
            ' (TvCinemaVideoBrowse.kt:1386, tween 180)
            anScaleTo(old.group, 1.0, 180.0)
        end if
        if newTile <> invalid
            newTile.ring.visible = true
            anScaleTo(newTile.group, 1.06, 180.0)
        end if
        m.libFocusedTile = newTile
        if m.sections.Count() > 0
            sec = m.sections[m.focusSection]
            ' bring into view: the focused shelf's header
            ' clears the top of the shelves column by 84 px
            ' (76 in column space — the column's base sits
            ' 8 px below its clip top); a section running
            ' past the bottom pulls up just enough to show
            ' its cards; the last section rests with 72 px
            ' of bottom padding.
            if sec.top - m.scrollY < 76 then m.scrollY = sec.top - 76
            if sec.top + sec.height - m.scrollY > 643 then m.scrollY = sec.top + sec.height - 643
            maxScroll = m.shelvesTotalH + 72 - 643
            if maxScroll < 0 then maxScroll = 0
            if m.scrollY > maxScroll then m.scrollY = maxScroll
            if m.scrollY < 0 then m.scrollY = 0
            ' the row scrolls so the focused tile sits
            ' inside the frame: the left clearance is the
            ' gutter (156), the right keeps 64 px clear.
            tileLeft = 156 + sec.focusIdx * 292
            tileRight = tileLeft + 264
            if tileLeft + sec.rowTx < 156 then sec.rowTx = 156 - tileLeft
            if tileRight + sec.rowTx > 1920 - 64 then sec.rowTx = 1920 - 64 - tileRight
            if sec.rowTx > 0 then sec.rowTx = 0
            sec.rowGroup.translation = [sec.rowTx, 58]
            if m.focusZone = "content" and m.pageKey <> ""
                ' the remembered anchor (Android remembers
                ' the focused shelf + card per page)
                m.anchors[m.pageKey] = { shelf: m.focusSection, card: sec.focusIdx }
            end if
        end if
        m.shelvesGroup.translation = [0, 437 - m.scrollY]
        libLoadArtWindow()
    else if m.mode = "LIBRARY"
        stylePills()
        buildGridWindow()
        if m.gridFocus <> invalid
            m.gridFocus.ring.visible = false
            m.gridFocus.group.scale = [1.0, 1.0]
            m.gridFocus = invalid
        end if
        key = iplIntStr(m.gridIdx)
        if m.focusZone = "grid" and m.gridTiles.DoesExist(key)
            m.gridFocus = m.gridTiles[key]
            m.gridFocus.ring.visible = true
            m.gridFocus.group.scale = [1.06, 1.06]
        end if
    else if m.mode = "COLLECTIONS"
        for i = 0 to m.rowNodes.Count() - 1
            rn = m.rowNodes[i]
            focused = (m.focusZone = "content" and i = m.rowIdx)
            if focused
                uiTint(rn.bg, "0xFFFFFFFF")
                rn.ring.visible = false
                rn.title.color = m.theme.ink
                rn.subtitle.color = "0x475569FF"
            else
                uiTint(rn.bg, "0x0000005C")
                rn.ring.visible = true
                rn.title.color = "0xFFFFFFFF"
                rn.subtitle.color = "0xFFFFFFA6"
            end if
        end for
        top = m.rowIdx * 208
        if top - m.rowsScrollY < 0 then m.rowsScrollY = top
        if top + 184 - m.rowsScrollY > 972 then m.rowsScrollY = top + 184 - 972
        if m.rowsScrollY < 0 then m.rowsScrollY = 0
        if m.rowsGroup <> invalid then m.rowsGroup.translation = [0, 108 - m.rowsScrollY]
    else if m.mode = "GENRES"
        for i = 0 to m.genreTiles.Count() - 1
            gt = m.genreTiles[i]
            focused = (m.focusZone = "content" and i = m.genreIdx)
            if focused
                uiTint(gt.bg, "0xFFFFFFFF")
                gt.ring.visible = false
                gt.name.color = m.theme.ink
                gt.cnt.color = "0x475569FF"
            else
                uiTint(gt.bg, "0x00000061")
                gt.ring.visible = true
                gt.name.color = "0xFFFFFFFF"
                gt.cnt.color = "0xFFFFFFA6"
            end if
        end for
        grow = 0
        if m.genreCounts.Count() > 0 then grow = m.genreIdx \ 4
        gtop = grow * 180
        if gtop - m.genreScrollY < 0 then m.genreScrollY = gtop
        if gtop + 152 - m.genreScrollY > 972 then m.genreScrollY = gtop + 152 - 972
        if m.genreScrollY < 0 then m.genreScrollY = 0
        if m.genreGroup <> invalid then m.genreGroup.translation = [0, 108 - m.genreScrollY]
    end if
    scheduleStage()
end sub

' ------------------------------------------------------------ activation

sub activateCard(card as object)
    act = card.action
    if act = invalid or act.kind = "none" then return
    if act.kind = "navigate"
        out = { destination: act.destination, id: act.id, season: act.season, episode: act.episode, highlightTrackId: act.highlightTrackId, channelName: act.channelName }
        m.top.navigateRequest = out
    end if
end sub

sub pressPill(pillId as string)
    if pillId = "clearSel"
        m.selectedGenre = ""
        m.selectedGroup = ""
        m.gridIdx = 0
        buildContent()
        return
    end if
    dt = CreateObject("roDateTime")
    seed = dt.AsSeconds() * 1000& + dt.GetMilliseconds()
    m.filter = vdCyclePill(m.filter, pillId, m.decades, seed)
    m.gridIdx = 0
    buildContent()
end sub

' ------------------------------------------------------------ keys

function onKeyEvent(key as string, press as boolean) as boolean
    rkPageKey(key, press)
    if not press then return true
    if not m.loaded
        if key = "back" then return false
        return true
    end if
    if key = "back" then return false
    if key = "options" then return true
    modes = ["DISCOVER", "LIBRARY", "COLLECTIONS", "GENRES"]
    if m.focusZone = "tabs"
        if key = "left"
            if m.tabIdx > 0
                m.tabIdx = m.tabIdx - 1
                buildHeader()
                return true
            end if
            return false
        else if key = "right"
            if m.tabIdx < m.tabNodes.Count() - 1
                m.tabIdx = m.tabIdx + 1
                buildHeader()
            end if
            return true
        else if key = "OK"
            if m.tabIdx < 4
                setMode(modes[m.tabIdx])
            else
                openCustomize()
            end if
            return true
        else if key = "down"
            m.focusZone = zoneBelowTabs()
            applyFocus()
            return true
        end if
        return true
    end if
    if m.mode = "DISCOVER" then return discoverKeys(key)
    if m.mode = "LIBRARY" then return libraryKeys(key)
    if m.mode = "COLLECTIONS" then return collectionsKeys(key)
    if m.mode = "GENRES" then return genresKeys(key)
    return true
end function

function zoneBelowTabs() as string
    if m.mode = "LIBRARY" then return "pills"
    return "content"
end function

function discoverKeys(key as string) as boolean
    if m.sections.Count() = 0
        if key = "up"
            m.focusZone = "tabs"
            buildHeader()
        end if
        return true
    end if
    sec = m.sections[m.focusSection]
    if key = "OK"
        card = activeCard()
        if card <> invalid then activateCard(card)
        return true
    else if key = "right"
        if sec.focusIdx < sec.cards.Count() - 1
            sec.focusIdx = sec.focusIdx + 1
            applyFocus()
        end if
        return true
    else if key = "left"
        if sec.focusIdx > 0
            sec.focusIdx = sec.focusIdx - 1
            applyFocus()
            return true
        end if
        return false
    else if key = "down"
        if m.focusSection < m.sections.Count() - 1
            m.focusSection = m.focusSection + 1
            applyFocus()
        end if
        return true
    else if key = "up"
        if m.focusSection > 0
            m.focusSection = m.focusSection - 1
            applyFocus()
            return true
        end if
        m.focusZone = "tabs"
        applyFocus()
        return true
    end if
    return true
end function

function libraryKeys(key as string) as boolean
    if m.focusZone = "pills"
        if key = "left"
            if m.pillIdx > 0
                m.pillIdx = m.pillIdx - 1
                stylePills()
                return true
            end if
            return false
        else if key = "right"
            if m.pillIdx < m.pillNodes.Count() - 1
                m.pillIdx = m.pillIdx + 1
                stylePills()
            end if
            return true
        else if key = "OK"
            if m.pillNodes.Count() > 0 then pressPill(m.pillNodes[m.pillIdx].id)
            return true
        else if key = "down"
            if m.gridCards.Count() > 0
                m.focusZone = "grid"
                applyFocus()
            end if
            return true
        else if key = "up"
            m.focusZone = "tabs"
            applyFocus()
            return true
        end if
        return true
    end if
    ' grid zone
    if key = "OK"
        card = activeCard()
        if card <> invalid then activateCard(card)
        return true
    else if key = "right"
        if m.gridIdx < m.gridCards.Count() - 1
            m.gridIdx = m.gridIdx + 1
            applyFocus()
        end if
        return true
    else if key = "left"
        if (m.gridIdx mod 6) > 0
            m.gridIdx = m.gridIdx - 1
            applyFocus()
            return true
        end if
        return false
    else if key = "down"
        nextIdx = vdGridDown(m.gridIdx, m.gridCards.Count(), 6)
        if nextIdx <> m.gridIdx
            m.gridIdx = nextIdx
            applyFocus()
        end if
        return true
    else if key = "up"
        if m.gridIdx >= 6
            m.gridIdx = m.gridIdx - 6
            applyFocus()
            return true
        end if
        m.focusZone = "pills"
        applyFocus()
        return true
    end if
    return true
end function

function collectionsKeys(key as string) as boolean
    if key = "OK"
        if m.rows.Count() > 0
            row = m.rows[m.rowIdx]
            if row.type = "collection"
                out = { destination: "CollectionDetail", id: iplIntStr(row.c.id), season: -1, episode: -1, highlightTrackId: "", channelName: "" }
                m.top.navigateRequest = out
            else
                m.selectedGroup = row.name
                m.selectedGenre = ""
                setMode("LIBRARY")
                m.focusZone = "pills"
                applyFocus()
            end if
        end if
        return true
    else if key = "down"
        if m.rowIdx < m.rows.Count() - 1
            m.rowIdx = m.rowIdx + 1
            applyFocus()
        end if
        return true
    else if key = "up"
        if m.rowIdx > 0
            m.rowIdx = m.rowIdx - 1
            applyFocus()
            return true
        end if
        m.focusZone = "tabs"
        applyFocus()
        return true
    else if key = "left"
        return false
    end if
    return true
end function

function genresKeys(key as string) as boolean
    if key = "OK"
        if m.genreCounts.Count() > 0
            m.selectedGenre = m.genreCounts[m.genreIdx].name
            m.selectedGroup = ""
            setMode("LIBRARY")
            m.focusZone = "pills"
            applyFocus()
        end if
        return true
    else if key = "right"
        if m.genreIdx < m.genreCounts.Count() - 1
            m.genreIdx = m.genreIdx + 1
            applyFocus()
        end if
        return true
    else if key = "left"
        if (m.genreIdx mod 4) > 0
            m.genreIdx = m.genreIdx - 1
            applyFocus()
            return true
        end if
        return false
    else if key = "down"
        nextIdx = vdGridDown(m.genreIdx, m.genreCounts.Count(), 4)
        if nextIdx <> m.genreIdx
            m.genreIdx = nextIdx
            applyFocus()
        end if
        return true
    else if key = "up"
        if m.genreIdx >= 4
            m.genreIdx = m.genreIdx - 4
            applyFocus()
            return true
        end if
        m.focusZone = "tabs"
        applyFocus()
        return true
    end if
    return true
end function
