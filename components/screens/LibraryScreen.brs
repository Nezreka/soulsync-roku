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
' DIVERGENCE (marked): the Customize pill is not drawn —
' it opens the page-rows arrangement editor (arrangedHub /
' PageRowsEditor), a subsystem deferred with Home's page
' rows; with no arrangement the hub renders its built
' order, which is what this screen renders.
' DIVERGENCE: the stage's ambient color stays the theme
' canvas (Android extracts a hue from the focused card's
' art; BrightScript cannot read bitmap pixels — the same
' divergence Home carries).
' DIVERGENCE: tiles get the white focus ring without
' Android's 1.06x scale (no shadow primitive; Home's
' treatment).
' DIVERGENCE: the clear-selection pill's mark is "×"
' (U+00D7) where Android draws "✕" — the system font's
' coverage decides, and × is the safe glyph.
' The filter seed: Android reseeds sorts from
' System.nanoTime(); Roku has no nanotime, so a pill press
' seeds from the wall clock's milliseconds (vdCyclePill
' takes the seed as a parameter for exactly this reason).

sub init()
    m.canvasRect = m.top.findNode("canvasRect")
    m.bgGroup = m.top.findNode("bgGroup")
    m.contentGroup = m.top.findNode("contentGroup")
    m.headerGroup = m.top.findNode("headerGroup")
    m.titleLabel = m.top.findNode("titleLabel")
    m.countLabel = m.top.findNode("countLabel")
    m.tabsGroup = m.top.findNode("tabsGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.clockLabel = m.top.findNode("clockLabel")
    m.theme = thDefaultTheme()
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
    resetBrowseState()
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
    m.genreCounts = []
    m.namedGroups = []
    m.mode = "DISCOVER"
    m.filter = vdFilterDefault()
    m.selectedGenre = ""
    m.selectedGroup = ""
    m.tabIdx = 0
    m.focusZone = "tabs"
    m.sections = []
    m.focusSection = 0
    m.scrollY = 0
    m.pills = []
    m.pillIdx = 0
    m.gridCards = []
    m.gridIdx = 0
    m.gridWinFirst = -1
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

sub startLibrary()
    resetBrowseState()
    record = vaultLoad()
    if record = invalid
        m.top.deviceRevoked = true
        return
    end if
    m.baseUrl = record.last_working_base_url
    while right(m.baseUrl, 1) = "/"
        m.baseUrl = left(m.baseUrl, len(m.baseUrl) - 1)
    end while
    m.loading = true
    m.loadingGroup.visible = true
    m.contentGroup.visible = false
    m.bgGroup.visible = false
    m.titleLabel.text = m.top.pageTitle
    m.countLabel.text = ""
    buildTabs()
    fireApi("catalog", "get", "/api/player/video-catalog", "")
    fireApi("collections", "get", "/api/player/collections", "")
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
        if m.loaded then rebuildData()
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

' Every derived list for the page, recomputed when the
' catalog or the collections land (Android's LaunchedEffect
' over rowMovies / studioCollections).
' rebuildData is the request entry: the derivation runs on
' a LibraryBuildTask, not this thread — it decodes the whole
' catalog and walks it half a dozen times, the same work
' that blew the render-thread watchdog on Home (Dec 11
' 2026). Requests that land while a build is running
' coalesce into one follow-up build.
sub rebuildData()
    if m.dataTask <> invalid
        m.dataDirty = true
        return
    end if
    startDataBuild()
end sub

sub startDataBuild()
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
    m.pageItems = task.pageItems
    m.rowItems = task.rowItems
    m.sortables = task.sortables
    m.decades = task.decades
    m.knowsWatch = task.knowsWatch
    m.shelves = task.shelves
    m.genreCounts = task.genreCounts
    m.namedGroups = task.namedGroups
    ' the header count: "{n} films" / "{n} series"
    word = "films"
    if m.top.kind = "show" then word = "series"
    m.countLabel.text = iplIntStr(task.pageCount) + " " + word
    tw = len(m.titleLabel.text) * 17 + 133
    m.countLabel.translation = [tw, 32]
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
        m.shelves = vdMovieShelves(m.baseUrl, m.rowItems, m.pageItems, hubCols, year)
        m.genreCounts = vdGenreCounts(m.rowItems)
        m.namedGroups = vdNamedGroups(m.rowItems)
    else
        recentEps = vdPageRecentEpisodes(m.catalog, m.pageItems)
        m.shelves = vdShowShelves(m.baseUrl, m.rowItems, m.pageItems, recentEps, hubCols)
        m.genreCounts = vdGenreCounts(m.pageItems)
        nets = vdNetworks(m.pageItems)
        m.namedGroups = []
        for each n in nets
            m.namedGroups.Push({ name: n.name, items: n.shows })
        end for
    end if
    ' the header count: "{n} films" / "{n} series"
    word = "films"
    if kind = "show" then word = "series"
    m.countLabel.text = iplIntStr(m.pageItems.Count()) + " " + word
    tw = len(m.titleLabel.text) * 17 + 133
    m.countLabel.translation = [tw, 32]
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

' ------------------------------------------------------------ header tabs

function tabLabels() as object
    return ["Discover", "All " + m.top.pageTitle, "Collections", "Genres"]
end function

' TvCinemaPillTab: focused = white bg + ink text; selected =
' accent 30% bg + accent text; resting = black 34% + white.
sub buildTabs()
    while m.tabsGroup.getChildCount() > 0
        m.tabsGroup.removeChildIndex(0)
    end while
    m.tabNodes = []
    labels = tabLabels()
    modes = ["DISCOVER", "LIBRARY", "COLLECTIONS", "GENRES"]
    x = 0
    for i = 0 to labels.Count() - 1
        w = len(labels[i]) * 11 + 42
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
        lab.text = labels[i]
        g.appendChild(lab)
        m.tabsGroup.appendChild(g)
        focused = (m.focusZone = "tabs" and m.tabIdx = i)
        selected = (m.mode = modes[i])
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
    buildTabs()
    buildContent()
end sub

' ------------------------------------------------------------ content build

sub buildContent()
    while m.contentGroup.getChildCount() > 0
        m.contentGroup.removeChildIndex(0)
    end while
    while m.bgGroup.getChildCount() > 0
        m.bgGroup.removeChildIndex(0)
    end while
    if not m.loaded then return
    if m.mode = "DISCOVER"
        buildStage()
        buildShelves()
    else if m.mode = "LIBRARY"
        buildLibrary()
    else if m.mode = "COLLECTIONS"
        buildCollections()
    else if m.mode = "GENRES"
        buildGenres()
    end if
    applyFocus()
end sub

' The discover stage: the settled card's backdrop anchored
' top-right (74% x 66% of the screen) with the feathering
' strips, and the text block bottom-left — logo or title,
' subtitle, chips, overview, cast. The block rebuilds on
' every focus change (updateStage), the Android
' AnimatedContent's Roku shape (no crossfade primitive).
sub buildStage()
    m.stageBackdrop = CreateObject("roSGNode", "Poster")
    m.stageBackdrop.translation = [421, 0]
    m.stageBackdrop.width = 1199
    m.stageBackdrop.height = 713
    m.stageBackdrop.loadDisplayMode = "scaleToFill"
    m.bgGroup.appendChild(m.stageBackdrop)
    strips = [[421, 150, "FF"], [571, 130, "B0"], [701, 130, "5C"]]
    for each st in strips
        r = CreateObject("roSGNode", "Rectangle")
        r.translation = [st[0], 0]
        r.width = st[1]
        r.height = 713
        r.color = thAlpha(m.theme.bg, st[2])
        m.bgGroup.appendChild(r)
    end for
    bottom = CreateObject("roSGNode", "Rectangle")
    bottom.translation = [0, 545]
    bottom.width = 1620
    bottom.height = 168
    bottom.color = thAlpha(m.theme.bg, "73")
    m.bgGroup.appendChild(bottom)
    m.stageInfo = CreateObject("roSGNode", "Group")
    m.bgGroup.appendChild(m.stageInfo)
end sub

sub updateStage()
    if m.mode <> "DISCOVER" or m.stageBackdrop = invalid then return
    card = activeCard()
    while m.stageInfo.getChildCount() > 0
        m.stageInfo.removeChildIndex(0)
    end while
    if card = invalid
        rkArt(m.stageBackdrop, "")
        return
    end if
    rkArt(m.stageBackdrop, card.backdropUrl)
    entry = invalid
    if card.detailKind <> "" and card.detailId <> 0
        ekey = card.detailKind + ":" + iplIntStr(card.detailId)
        if m.enrichCache.DoesExist(ekey) then entry = m.enrichCache[ekey]
    end if
    ' the stage logo rides the enrichment entry (seeded
    ' from the prefetched logos, as Android's is); the
    ' prefetch map itself is the same source, read directly
    ' for cards whose enrichment has not landed yet
    logoUrl = ""
    if entry <> invalid and entry.logo <> "" then logoUrl = entry.logo
    if logoUrl = "" and card.tmdbId > 0 and m.logos.DoesExist(card.detailKind + ":" + iplIntStr(card.tmdbId))
        logoUrl = m.logos[card.detailKind + ":" + iplIntStr(card.tmdbId)]
    end if
    y = 168
    if logoUrl <> ""
        logo = CreateObject("roSGNode", "Poster")
        logo.translation = [117, y]
        logo.width = 700
        logo.height = 90
        logo.loadDisplayMode = "scaleToFit"
        rkArt(logo, logoUrl)
        m.stageInfo.appendChild(logo)
        y = y + 102
    else
        title = CreateObject("roSGNode", "Label")
        title.translation = [117, y]
        title.width = 907
        title.height = 92
        title.font = "font:LargeBoldSystemFont"
        title.color = "0xFFFFFFFF"
        title.text = card.title
        title.wrap = true
        m.stageInfo.appendChild(title)
        y = y + 96
    end if
    if card.subtitle <> ""
        subLab = CreateObject("roSGNode", "Label")
        subLab.translation = [117, y]
        subLab.width = 907
        subLab.height = 32
        subLab.font = "font:MediumBoldSystemFont"
        subLab.color = "0xFFFFFFE6"
        subLab.text = card.subtitle
        m.stageInfo.appendChild(subLab)
        y = y + 38
    end if
    metaParts = []
    for each chip in card.chips
        metaParts.Push(chip)
    end for
    if card.ratingText <> "" then metaParts.Push(card.ratingText)
    if card.contentRating <> "" then metaParts.Push("[ " + card.contentRating + " ]")
    if metaParts.Count() > 0
        meta = CreateObject("roSGNode", "Label")
        meta.translation = [117, y]
        meta.width = 907
        meta.height = 28
        meta.font = "font:SmallSystemFont"
        meta.color = "0xFFFFFFC7"
        meta.text = hmJoinParts(metaParts, " · ")
        m.stageInfo.appendChild(meta)
        y = y + 34
    end if
    overview = card.overview
    castLine = ""
    if entry <> invalid
        if entry.overview <> "" then overview = entry.overview
        castLine = entry.castLine
    end if
    if overview <> ""
        ov = CreateObject("roSGNode", "Label")
        ov.translation = [117, y]
        ov.width = 907
        ov.height = 58
        ov.font = "font:SmallSystemFont"
        ov.color = "0xFFFFFFFF"
        ov.text = overview
        ov.wrap = true
        m.stageInfo.appendChild(ov)
        y = y + 62
    end if
    if castLine <> ""
        cast = CreateObject("roSGNode", "Label")
        cast.translation = [117, y]
        cast.width = 907
        cast.height = 26
        cast.font = "font:SmallSystemFont"
        cast.color = "0xFFFFFF8F"
        cast.text = castLine
        m.stageInfo.appendChild(cast)
    end if
    maybeEnrich(card)
end sub

' The settled card's overview + cast + logo come from its
' detail payload (they are not in the catalog): Android's
' hub enrichment — keyed "kind:id" (the same title in two
' shelves enriches once), a 200 ms debounce behind the
' settle so fast focus moves skip the fetch, one fetch in
' flight, and the result cached even on failure.
sub maybeEnrich(card as object)
    if card.detailKind = "" or card.detailId = 0 then return
    key = card.detailKind + ":" + iplIntStr(card.detailId)
    if m.enrichCache.DoesExist(key) then return
    if m.enrichPending.DoesExist(key)
        ' already queued: if a later settle superseded it
        ' before its debounce ran, re-arm the debounce —
        ' otherwise the entry would sit pending forever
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
    ' another fetch is in flight: this card stays pending
    ' and the enrich result handler starts it on landing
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

sub buildShelves()
    clip = CreateObject("roSGNode", "Group")
    clip.clippingRect = [0, 430, 1620, 650]
    m.contentGroup.appendChild(clip)
    m.shelvesGroup = CreateObject("roSGNode", "Group")
    clip.appendChild(m.shelvesGroup)
    m.sections = []
    y = 0
    for si = 0 to m.shelves.Count() - 1
        shelf = m.shelves[si]
        section = buildShelfRow(shelf, si, y)
        m.sections.Push(section)
        y = y + section.height
    end for
    m.shelvesTotalH = y
    if m.sections.Count() > 0 and m.focusSection >= m.sections.Count() then m.focusSection = m.sections.Count() - 1
    if m.focusSection < 0 then m.focusSection = 0
end sub

function buildShelfRow(shelf as object, shelfIdx as integer, topY as integer) as object
    group = CreateObject("roSGNode", "Group")
    group.translation = [0, topY]
    m.shelvesGroup.appendChild(group)
    title = CreateObject("roSGNode", "Label")
    title.translation = [117, 0]
    title.width = 1200
    title.height = 34
    title.text = shelf.title
    title.font = "font:MediumBoldSystemFont"
    title.color = "0xFFFFFFFF"
    group.appendChild(title)
    if shelf.subtitle <> ""
        subLabel = CreateObject("roSGNode", "Label")
        subLabel.translation = [117 + len(shelf.title) * 15 + 12, 5]
        subLabel.width = 700
        subLabel.height = 30
        subLabel.text = "· " + shelf.subtitle
        subLabel.font = "font:SmallSystemFont"
        subLabel.color = "0xFFFFFF8C"
        group.appendChild(subLabel)
    end if
    group.clippingRect = [0, 40, 1620, 294 + 54]
    rowGroup = CreateObject("roSGNode", "Group")
    rowGroup.translation = [0, 48]
    group.appendChild(rowGroup)
    tiles = []
    x = 117
    for each card in shelf.cards
        tile = buildBrowseTile(card)
        tile.group.translation = [x, 6]
        rowGroup.appendChild(tile.group)
        tiles.Push(tile)
        x = x + 197 + 27
    end for
    return {
        shelfIdx: shelfIdx, group: group, rowGroup: rowGroup,
        top: topY, height: 48 + 294 + 12 + 27,
        tiles: tiles, cards: shelf.cards, focusIdx: 0, rowTx: 0
    }
end function

' TvBrowsePosterTile: poster only, 132x196 dp (197x294 px),
' a rank chip or a badge top-left; NO watched check, NO
' progress bar (those are Home's tiles, not the hub's).
function buildBrowseTile(card as object) as object
    group = CreateObject("roSGNode", "Group")
    bg = CreateObject("roSGNode", "Rectangle")
    bg.width = 197
    bg.height = 294
    bg.color = m.theme.panel2
    group.appendChild(bg)
    if card.posterUrl <> ""
        poster = CreateObject("roSGNode", "Poster")
        poster.width = 197
        poster.height = 294
        poster.loadDisplayMode = "scaleToFill"
        rkArt(poster, card.posterUrl)
        group.appendChild(poster)
    else
        initial = CreateObject("roSGNode", "Label")
        initial.width = 197
        initial.height = 294
        initial.horizAlign = "center"
        initial.vertAlign = "center"
        initial.font = "font:LargeBoldSystemFont"
        initial.color = m.theme.text_secondary
        initial.text = ucase(left(card.title, 1))
        group.appendChild(initial)
    end if
    border = buildBorder(197, 294, m.theme.line, 2)
    group.appendChild(border)
    chipText = ""
    chipColor = "0xFFFFFFFF"
    if card.rank > 0
        chipText = "#" + iplIntStr(card.rank)
        chipColor = "0xFFFBBF24"
    else if card.badge <> ""
        chipText = card.badge
    end if
    if chipText <> ""
        chipGroup = CreateObject("roSGNode", "Group")
        chipGroup.translation = [9, 9]
        chipBg = CreateObject("roSGNode", "Rectangle")
        chipBg.width = len(chipText) * 11 + 16
        chipBg.height = 28
        chipBg.color = "0x000000B8"
        chipGroup.appendChild(chipBg)
        chipLabel = CreateObject("roSGNode", "Label")
        chipLabel.width = chipBg.width
        chipLabel.height = 28
        chipLabel.horizAlign = "center"
        chipLabel.vertAlign = "center"
        chipLabel.font = "font:SmallBoldSystemFont"
        chipLabel.color = chipColor
        chipLabel.text = chipText
        chipGroup.appendChild(chipLabel)
        group.appendChild(chipGroup)
    end if
    ring = buildBorder(197, 294, "0xFFFFFFFF", 4)
    ring.visible = false
    group.appendChild(ring)
    return { group: group, ring: ring, card: card }
end function

function buildBorder(w as integer, h as integer, color as string, t as integer) as object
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

' ------------------------------------------------------------ library mode

' The LIBRARY mode: the clear-selection pill (when a genre
' or group is picked), the SmartFilter pills, the filtered
' count, and the poster grid (7 columns of the fixed
' 197x294 tile + a title caption).
sub buildLibrary()
    m.gridCards = []
    sorted = vdFilterSortables(m.sortables, m.selectedGenre, m.selectedGroup, m.filter)
    for each s in sorted
        m.gridCards.Push(s.card)
    end for
    if m.gridIdx >= m.gridCards.Count() then m.gridIdx = m.gridCards.Count() - 1
    if m.gridIdx < 0 then m.gridIdx = 0

    bar = CreateObject("roSGNode", "Group")
    bar.translation = [117, 124]
    m.contentGroup.appendChild(bar)
    m.pillNodes = []
    pills = currentPills()
    x = 0
    for i = 0 to pills.Count() - 1
        p = pills[i]
        w = len(p.label) * 11 + 42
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
        lab.text = p.label
        g.appendChild(lab)
        bar.appendChild(g)
        m.pillNodes.Push({ group: g, bg: bg, label: lab, id: p.id, selected: p.selected })
        x = x + w + 12
    end for
    stylePills()
    countLab = CreateObject("roSGNode", "Label")
    countLab.translation = [x + 10, 6]
    countLab.width = 300
    countLab.height = 26
    countLab.font = "font:SmallSystemFont"
    countLab.color = "0xFFFFFFA6"
    countLab.text = iplIntStr(m.gridCards.Count()) + " titles"
    bar.appendChild(countLab)

    clip = CreateObject("roSGNode", "Group")
    clip.clippingRect = [0, 186, 1620, 894]
    m.contentGroup.appendChild(clip)
    m.gridGroup = CreateObject("roSGNode", "Group")
    clip.appendChild(m.gridGroup)
    m.gridWinFirst = -1
    buildGridWindow()
end sub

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
        focused = (m.focusZone = "pills" and m.pillIdx = i)
        if focused
            pn.bg.color = "0xFFFFFFFF"
            pn.label.color = m.theme.ink
        else if pn.selected
            pn.bg.color = thAlpha(m.theme.accent, "4D")
            pn.label.color = m.theme.accent_light
        else
            pn.bg.color = "0x00000057"
            pn.label.color = "0xFFFFFFFF"
        end if
    end for
end sub

' The grid renders a 5-row window around the focus (a
' library can hold thousands of titles; Android's grid is
' lazy the same way). Rows outside the window are not
' built; the window rebuilds when the focus leaves it.
sub buildGridWindow()
    if m.gridGroup = invalid then return
    focusRow = 0
    if m.gridCards.Count() > 0 then focusRow = m.gridIdx \ 7
    rowCount = (m.gridCards.Count() + 6) \ 7
    first = focusRow - 2
    if first < 0 then first = 0
    if first + 5 > rowCount then first = rowCount - 5
    if first < 0 then first = 0
    if first = m.gridWinFirst and m.gridTiles <> invalid then return
    m.gridWinFirst = first
    while m.gridGroup.getChildCount() > 0
        m.gridGroup.removeChildIndex(0)
    end while
    m.gridTiles = {}
    last = first + 4
    if last > rowCount - 1 then last = rowCount - 1
    for r = first to last
        for c = 0 to 6
            idx = r * 7 + c
            if idx < m.gridCards.Count()
                card = m.gridCards[idx]
                cell = CreateObject("roSGNode", "Group")
                cell.translation = [117 + c * 211, 186 + (r - first) * 356]
                tile = buildBrowseTile(card)
                cell.appendChild(tile.group)
                cap = CreateObject("roSGNode", "Label")
                cap.translation = [0, 303]
                cap.width = 197
                cap.height = 26
                cap.font = "font:SmallBoldSystemFont"
                cap.color = "0xFFFFFFEB"
                cap.text = card.title
                cell.appendChild(cap)
                m.gridGroup.appendChild(cell)
                m.gridTiles[iplIntStr(idx)] = tile
            end if
        end for
    end for
    m.gridGroup.translation = [0, -first * 356]
end sub

' ------------------------------------------------------------ collections + genres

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
    clip.clippingRect = [0, 124, 1620, 956]
    m.contentGroup.appendChild(clip)
    m.rowsGroup = CreateObject("roSGNode", "Group")
    clip.appendChild(m.rowsGroup)
    m.rowNodes = []
    for i = 0 to m.rows.Count() - 1
        row = m.rows[i]
        g = CreateObject("roSGNode", "Group")
        g.translation = [117, 124 + i * 156]
        bg = CreateObject("roSGNode", "Rectangle")
        bg.width = 1461
        bg.height = 138
        bg.color = "0x0000005C"
        g.appendChild(bg)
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
                if kind = "movie" then u = hmMoviePosterW(m.baseUrl, it.id, 500) else u = hmShowPosterW(m.baseUrl, it.id, 500)
                if u <> ""
                    posters.Push(u)
                    taken = taken + 1
                end if
            end for
        end if
        px = 18
        for each u in posters
            p = CreateObject("roSGNode", "Poster")
            p.translation = [px, 18]
            p.width = 69
            p.height = 102
            p.loadDisplayMode = "scaleToFill"
            rkArt(p, u)
            g.appendChild(p)
            px = px + 78
        end for
        textX = px + 12
        t = CreateObject("roSGNode", "Label")
        t.translation = [textX, 30]
        t.width = 1461 - textX - 18
        t.height = 34
        t.font = "font:MediumBoldSystemFont"
        t.color = "0xFFFFFFFF"
        t.text = title
        g.appendChild(t)
        s = CreateObject("roSGNode", "Label")
        s.translation = [textX, 68]
        s.width = 1461 - textX - 18
        s.height = 28
        s.font = "font:SmallSystemFont"
        s.color = "0xFFFFFFA6"
        s.text = subtitle
        g.appendChild(s)
        ring = buildBorder(1461, 138, "0xFFFFFFFF", 4)
        ring.visible = false
        g.appendChild(ring)
        m.rowsGroup.appendChild(g)
        m.rowNodes.Push({ group: g, ring: ring, bg: bg, title: t, row: row })
    end for
end sub

sub buildGenres()
    clip = CreateObject("roSGNode", "Group")
    clip.clippingRect = [0, 124, 1620, 956]
    m.contentGroup.appendChild(clip)
    m.genreGroup = CreateObject("roSGNode", "Group")
    clip.appendChild(m.genreGroup)
    if m.genreIdx >= m.genreCounts.Count() then m.genreIdx = m.genreCounts.Count() - 1
    if m.genreIdx < 0 then m.genreIdx = 0
    m.genreTiles = []
    for i = 0 to m.genreCounts.Count() - 1
        gc = m.genreCounts[i]
        col = i mod 5
        row = i \ 5
        g = CreateObject("roSGNode", "Group")
        g.translation = [117 + col * 296, 124 + row * 141]
        bg = CreateObject("roSGNode", "Rectangle")
        bg.width = 275
        bg.height = 120
        bg.color = "0x00000061"
        g.appendChild(bg)
        name = CreateObject("roSGNode", "Label")
        name.translation = [27, 24]
        name.width = 221
        name.height = 38
        name.font = "font:LargeBoldSystemFont"
        name.color = "0xFFFFFFFF"
        name.text = gc.name
        g.appendChild(name)
        cnt = CreateObject("roSGNode", "Label")
        cnt.translation = [27, 66]
        cnt.width = 221
        cnt.height = 28
        cnt.font = "font:SmallSystemFont"
        cnt.color = "0xFFFFFFA6"
        cnt.text = iplIntStr(gc.count) + " titles"
        g.appendChild(cnt)
        ring = buildBorder(275, 120, "0xFFFFFFFF", 4)
        ring.visible = false
        g.appendChild(ring)
        m.genreGroup.appendChild(g)
        m.genreTiles.Push({ group: g, ring: ring, bg: bg, name: name, gc: gc })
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
    buildTabs()
    if m.mode = "DISCOVER"
        if m.shelvesGroup = invalid then return
        for si = 0 to m.sections.Count() - 1
            sec = m.sections[si]
            for ti = 0 to sec.tiles.Count() - 1
                sec.tiles[ti].ring.visible = (m.focusZone = "content" and si = m.focusSection and ti = sec.focusIdx)
            end for
        end for
        if m.sections.Count() > 0
            sec = m.sections[m.focusSection]
            viewH = 1080 - 440
            top = sec.top
            bottom = sec.top + sec.height
            if top - m.scrollY < 0 then m.scrollY = top
            if bottom - m.scrollY > viewH then m.scrollY = bottom - viewH
            maxScroll = m.shelvesTotalH - viewH
            if maxScroll < 0 then maxScroll = 0
            if m.scrollY > maxScroll then m.scrollY = maxScroll
            if m.scrollY < 0 then m.scrollY = 0
            tileLeft = 117 + sec.focusIdx * (197 + 27)
            tileRight = tileLeft + 197
            if tileLeft + sec.rowTx < 117 then sec.rowTx = 117 - tileLeft
            if tileRight + sec.rowTx > 1620 - 48 then sec.rowTx = 1620 - 48 - tileRight
            if sec.rowTx > 0 then sec.rowTx = 0
            sec.rowGroup.translation = [sec.rowTx, 48]
        end if
        m.shelvesGroup.translation = [0, 440 - m.scrollY]
        updateStage()
    else if m.mode = "LIBRARY"
        stylePills()
        buildGridWindow()
        if m.gridTiles <> invalid
            for each k in m.gridTiles
                m.gridTiles[k].ring.visible = false
            end for
            key = iplIntStr(m.gridIdx)
            if m.focusZone = "grid" and m.gridTiles.DoesExist(key)
                m.gridTiles[key].ring.visible = true
            end if
        end if
    else if m.mode = "COLLECTIONS"
        if m.rowNodes = invalid then return
        for i = 0 to m.rowNodes.Count() - 1
            rn = m.rowNodes[i]
            focused = (m.focusZone = "content" and i = m.rowIdx)
            rn.ring.visible = focused
            if focused
                rn.bg.color = "0xFFFFFFFF"
                rn.title.color = m.theme.ink
            else
                rn.bg.color = "0x0000005C"
                rn.title.color = "0xFFFFFFFF"
            end if
        end for
        if m.rows.Count() > 0
            top = m.rowIdx * 156
            viewH = 956
            if top - m.rowsScrollY < 0 then m.rowsScrollY = top
            if top + 138 - m.rowsScrollY > viewH then m.rowsScrollY = top + 138 - viewH
            if m.rowsScrollY < 0 then m.rowsScrollY = 0
            m.rowsGroup.translation = [0, -m.rowsScrollY]
        end if
    else if m.mode = "GENRES"
        if m.genreTiles = invalid then return
        for i = 0 to m.genreTiles.Count() - 1
            gt = m.genreTiles[i]
            focused = (m.focusZone = "content" and i = m.genreIdx)
            gt.ring.visible = focused
            if focused
                gt.bg.color = "0xFFFFFFFF"
                gt.name.color = m.theme.ink
            else
                gt.bg.color = "0x00000061"
                gt.name.color = "0xFFFFFFFF"
            end if
        end for
        if m.genreCounts.Count() > 0
            row = m.genreIdx \ 5
            top = row * 141
            if top - m.genreScrollY < 0 then m.genreScrollY = top
            if top + 120 - m.genreScrollY > 956 then m.genreScrollY = top + 120 - 956
            if m.genreScrollY < 0 then m.genreScrollY = 0
            m.genreGroup.translation = [0, -m.genreScrollY]
        end if
    end if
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
                buildTabs()
                return true
            end if
            return false
        else if key = "right"
            if m.tabIdx < 3
                m.tabIdx = m.tabIdx + 1
                buildTabs()
            end if
            return true
        else if key = "OK"
            setMode(modes[m.tabIdx])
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
            buildTabs()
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
        if (m.gridIdx mod 7) > 0
            m.gridIdx = m.gridIdx - 1
            applyFocus()
            return true
        end if
        return false
    else if key = "down"
        if m.gridIdx + 7 < m.gridCards.Count()
            m.gridIdx = m.gridIdx + 7
            applyFocus()
        end if
        return true
    else if key = "up"
        if m.gridIdx >= 7
            m.gridIdx = m.gridIdx - 7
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
        if (m.genreIdx mod 5) > 0
            m.genreIdx = m.genreIdx - 1
            applyFocus()
            return true
        end if
        return false
    else if key = "down"
        if m.genreIdx + 5 < m.genreCounts.Count()
            m.genreIdx = m.genreIdx + 5
            applyFocus()
        end if
        return true
    else if key = "up"
        if m.genreIdx >= 5
            m.genreIdx = m.genreIdx - 5
            applyFocus()
            return true
        end if
        m.focusZone = "tabs"
        applyFocus()
        return true
    end if
    return true
end function
