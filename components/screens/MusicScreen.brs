' MusicScreen — the Music page (and, with startOnPlaylists,
' the Playlists page: the sidebar's Playlists destination is
' this same screen with the Playlists tab selected).
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of MusicScreens.kt (MusicScreen,
' PlaylistsHubContent, PlaylistFilterBar, AlbumGridTile,
' AlbumListRow, ArtistCircleTile, ArtistListRow,
' MusicTrackRow, LoadMorePill, ViewModeTogglePill,
' MiniActionPill, ArtistMixCard) + MusicSorts.kt +
' MusicTrackActions.kt (LikedTracksState, the heart) at
' Android main dece11d (0.8.4). All data shaping lives in
' source/player/musiclogic.brs as pure functions; this file
' owns load orchestration, rendering and the focus model.
' Study: docs/pages/music.md (+ playlists.md for the hub). the order your
' playlists stand in is source/player/shelflogic.brs.
'
' DIVERGENCE (marked): the warm cache (HomeWarmCache) has no
' Roku counterpart — the shell keeps no cross-screen cache,
' so this page always loads its own data (Home on Roku
' behaves the same way).
' DIVERGENCE: the For You "Customize this page" button is
' not drawn — it opens the page-rows arrangement editor, a
' subsystem deferred with Home's page rows (LibraryScreen
' carries the same note). The rows still arrange by the
' page-layout contract (default rows until the fetch lands).
' the track rows' ... menu is MusicSheet: the row's third
' focus stop after the like heart (TvTrackRowKeys), and the
' options key on any song or card. play next / add to queue
' aren't in it.
' DIVERGENCE: no playback coordinator exists yet, so the
' rows' "now playing" active state never shows and the
' playlist queue buttons never appear (the rule is ported
' in musiclogic with the input marked false at the call
' site in MusicDetailScreen).
' DIVERGENCE: the page background's radial accent wash is
' a grad_radial Poster tinted with the accent at 0.14 alpha
' (applyTheme) — the PNG carries the falloff, since
' BrightScript has no gradient fill; tiles get the white
' focus ring and Android's focus scale (1.06; the hub hero
' 1.02) but not Android's focus shadow (the kit has no
' drop shadows).
' DIVERGENCE: artist tiles stay square (see the design
' spec); the 350 ms enrichment delay is
' not reproduced (the enrichment fires as soon as the stats
' land — it never blocks the primary loads either way).

sub init()
    m.canvasRect = m.top.findNode("canvasRect")
    m.washRect = m.top.findNode("washRect")
    m.rowsClip = m.top.findNode("rowsClip")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.headerGroup = m.top.findNode("headerGroup")
    m.tabsGroup = m.top.findNode("tabsGroup")
    m.utilityGroup = m.top.findNode("utilityGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.loadSpinner = m.top.findNode("loadSpinner")
    ' a BusySpinner draws nothing until its poster has an
    ' image (the LibraryScreen idiom)
    if m.loadSpinner <> invalid then m.loadSpinner.poster.uri = "pkg:/images/spinner.png"
    m.clockGroup = m.top.findNode("clockGroup")
    m.theme = thDefaultTheme()
    m.titleLabel = uiLabel("", 156, 36, 620, 58, 24, "extrabold", "0xFFFFFFFF", "left")
    m.headerGroup.appendChild(m.titleLabel)
    buildClock()
    ' visit generation (cross-visit staleness): startMusic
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
    resetMusicState()
    applyTheme()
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
    if m.washRect <> invalid
        if m.shelf <> invalid
            uiTint(m.washRect, thAlpha(muShelfColour(m.shelf.name), "8C"))
        else
            uiTint(m.washRect, thAlpha(m.theme.accent, "24"))
        end if
    end if
    if m.loaded then rebuildAll()
end sub

' The clock pill (the DetailScreen / LibraryScreen idiom):
' full-round, black 36%, a white 12% ring, 13 sp SemiBold.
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

sub resetMusicState()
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
    ' what it knows is the last visit's, or another profile's
    if m.sheet <> invalid then m.top.removeChild(m.sheet)
    m.sheet = invalid
    m.loaded = false
    m.loading = false
    m.revoked = false
    m.baseUrl = ""
    m.attempt = 0
    m.tagEpoch = {}
    m.liveCtxs = {}
    m.resolveCtx = invalid
    m.enrichPendingAll = false
    m.tab = "foryou"
    m.tabIdx = 0
    m.focusZone = "tabs"
    ' browse data
    m.albums = []
    m.albumsPage = 0
    m.albumsHasMore = false
    m.albumsSort = "added"
    m.albumsSortedBy = ""
    m.albumsLoaded = false
    m.artists = []
    m.artistsPage = 0
    m.artistsHasMore = false
    m.artistsSort = "name"
    m.artistsSortedBy = ""
    m.artistsLoaded = false
    m.songs = []
    m.songsPage = 0
    m.songsHasMore = false
    m.songsSort = "title"
    m.songsSortedBy = ""
    m.songsLoaded = false
    m.gridViewAlbums = true
    m.gridViewArtists = true
    ' for you data
    m.stats30 = invalid
    m.statsAll = invalid
    m.recentTracks = []
    m.continueTracks = []
    m.channels = []
    m.moreByRails = []
    m.albumsLike = []
    m.albumsLikeName = ""
    m.genreRails = []
    m.pageRows = muMusicDefaultRows()
    m.settledHeld = invalid
    ' playlists
    m.playlists = { yours: [], mirrored: [], all: [] }
    m.pinSaves = {}
    m.orderSaving = false
    m.orderStale = false
    m.orderNext = invalid
    m.playlistsLoaded = false
    m.discover = []
    m.discoverLoaded = false
    m.plFilter = "all"
    ' likes
    m.likedState = { ids: {}, keys: {} }
    m.likedLoaded = false
    m.likedLoading = false
    m.likePendings = {}
    ' enrichment state machine
    m.enrich = invalid
    ' genres, folders and a page of one genre (MusicShelf.brs)
    if m.channelTimer <> invalid then m.channelTimer.control = "stop"
    m.shelf = invalid
    m.channelsAre = "asked"
    m.channelTries = 0
    m.genresShown = 60
    m.folder = invalid
    m.folderTrail = []
    m.folderAsk = invalid
    m.folderSaid = ""
    m.foldersShown = 60
    m.folderSongsShown = 60
    ' rows / focus
    m.rows = []
    m.rowsTab = ""
    m.rowIdx = 0
    m.rowsScrollY = 0
    m.utilItems = []
    m.utilIdx = 0
    m.utilNodes = []
end sub

' ------------------------------------------------------------ load orchestration

sub startMusic()
    resetMusicState()
    ' a new visit: stamps from here out carry this visit's
    ' generation (see fireApi / onApiOutcomeField)
    m.visitGen = m.visitGen + 1
    m.visitBase = m.visitGen * 1000000
    if not msReadBase() then return
    if m.top.startOnPlaylists
        m.tab = "playlists"
        defs = tabDefs()
        for i = 0 to defs.Count() - 1
            if defs[i].id = "playlists" then m.tabIdx = i
        end for
        m.titleLabel.text = "Playlists"
    else
        m.titleLabel.text = "Music"
    end if
    m.loading = true
    m.loadingGroup.visible = true
    m.rowsClip.visible = false
    applyTheme()
    buildTabs()
    buildUtility()
    ' MusicScreen's init block: everything in parallel.
    fireApi("layout", "get", "/api/player/page-layout/music?device=" + hmUrlEncode(vaultScreenId()), "")
    fireApi("albums", "get", albumsPath(1, m.albumsSort, ""), "")
    fireApi("artists", "get", artistsPath(1, m.artistsSort), "")
    fireApi("stats30", "get", "/api/stats/cached?range=30d", "")
    fireApi("statsAll", "get", "/api/stats/cached?range=all", "")
    fireApi("recent", "get", "/api/stats/recent?limit=24", "")
    fireApi("playlists", "get", "/api/player/playlists", "")
    fireApi("discover", "get", "/api/player/discover-playlists", "")
    fireApi("songs", "get", songsPath(1, m.songsSort), "")
    fireApi("continue", "get", "/api/player/continue?limit=50", "")
    fireApi("channels", "get", "/api/player/music-channels", "")
    ensureLikedLoaded()
end sub

' where the server is. false: this Roku isn't paired any more
function msReadBase() as boolean
    record = vaultLoad()
    if record = invalid
        m.top.deviceRevoked = true
        return false
    end if
    m.baseUrl = vaultPlaceBase(record)
    while right(m.baseUrl, 1) = "/"
        m.baseUrl = left(m.baseUrl, len(m.baseUrl) - 1)
    end while
    return true
end function

function albumsPath(page as integer, sortKey as string, genre as string) as string
    return albumsPathLimit(page, sortKey, genre, 40)
end function

function albumsPathLimit(page as integer, sortKey as string, genre as string, limit as integer) as string
    p = "/api/library/v2/albums?page=" + iplIntStr(page) + "&limit=" + iplIntStr(limit) + "&sort=" + hmUrlEncode(sortKey)
    if genre <> "" then p = p + "&genre=" + hmUrlEncode(genre)
    return p
end function

function artistsPath(page as integer, sortKey as string) as string
    return "/api/library/v2/artists?page=" + iplIntStr(page) + "&limit=40&sort=" + hmUrlEncode(sortKey)
end function

function songsPath(page as integer, sortKey as string) as string
    return "/api/library/v2/songs?page=" + iplIntStr(page) + "&limit=50&sort=" + hmUrlEncode(sortKey)
end function

sub fireApi(tag as string, operation as string, path as string, body as string)
    m.attempt = m.attempt + 1
    if m.tagEpoch = invalid then m.tagEpoch = {}
    ' the stamp carries the visit generation: within a
    ' visit it orders same-tag calls, across visits it
    ' marks the task as belonging to its own visit only
    stamp = m.visitBase + m.attempt
    m.tagEpoch[tag] = stamp
    ' a fresh page-1 load also invalidates the matching
    ' load-more tag: a page from the old order must never
    ' append onto the new list
    if tag = "albums" then m.tagEpoch["albumsMore"] = stamp
    if tag = "artists" then m.tagEpoch["artistsMore"] = stamp
    if tag = "songs" then m.tagEpoch["songsMore"] = stamp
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
    m.lastCode = task.httpCode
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
    ' (a re-sort overtaking the load it replaced)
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
    if tag = "layout"
        if outcome = "success" and data <> invalid
            parsed = hmParseHomeLayoutResponse(data)
            if parsed.ok then m.pageRows = parsed.layout.rows
        end if
        if m.tab = "foryou" then rebuildRows()
        return
    end if
    if tag = "albums" or tag = "albumsMore"
        if outcome = "success" and data <> invalid
            page = muParseAlbumsPage(data)
            if tag = "albums"
                m.albums = page.items
                m.albumsPage = 1
                m.albumsSortedBy = m.albumsSort
            else
                m.albums = appendDistinctAlbums(m.albums, page.items)
                m.albumsPage = m.albumsPage + 1
            end if
            m.albumsHasMore = muPageHasNext(page, 40)
            m.albumsLoaded = true
        else if tag = "albums"
            ' a failed re-sort reverts the pill to the order
            ' on screen (MusicScreen's Error branch)
            m.albumsSort = m.albumsSortedBy
            if m.albumsSort = "" then m.albumsSort = "added"
            buildUtility()
        end if
        finishLoad()
        if m.tab = "foryou" or m.tab = "albums" then rebuildAll()
        return
    end if
    if tag = "artists" or tag = "artistsMore"
        if outcome = "success" and data <> invalid
            page = muParseArtistsPage(data)
            if tag = "artists"
                m.artists = page.items
                m.artistsPage = 1
                m.artistsSortedBy = m.artistsSort
            else
                m.artists = appendDistinctArtists(m.artists, page.items)
                m.artistsPage = m.artistsPage + 1
            end if
            m.artistsHasMore = muPageHasNext(page, 40)
            m.artistsLoaded = true
        else if tag = "artists"
            m.artistsSort = m.artistsSortedBy
            if m.artistsSort = "" then m.artistsSort = "name"
            buildUtility()
        end if
        finishLoad()
        if m.tab = "foryou" or m.tab = "artists" then rebuildAll()
        return
    end if
    if tag = "songs" or tag = "songsMore"
        if outcome = "success" and data <> invalid
            page = muParseSongsPage(data)
            if tag = "songs"
                m.songs = page.items
                m.songsPage = 1
                m.songsSortedBy = m.songsSort
            else
                m.songs = appendDistinctSongs(m.songs, page.items)
                m.songsPage = m.songsPage + 1
            end if
            m.songsHasMore = muPageHasNext(page, 50)
            m.songsLoaded = true
        else if tag = "songs"
            m.songsSort = m.songsSortedBy
            if m.songsSort = "" then m.songsSort = "title"
            buildUtility()
        end if
        finishLoad()
        if m.tab = "songs" or m.tab = "foryou" then rebuildRows()
        return
    end if
    if tag = "stats30" or tag = "statsAll"
        if outcome = "success" and data <> invalid
            cached = muParseStatsCached(data)
            if muStatsNeedsLive(cached)
                startLiveFallback(tag, cached)
            else
                applyStats(tag, cached)
            end if
        else
            ' a FAILED cached fetch falls back to live too
            ' (fetchListeningStats: cached null -> live,
            ' merged over an empty cached answer)
            startLiveFallback(tag, muEmptyStats())
        end if
        finishLoad()
        return
    end if
    if left(tag, 4) = "live"
        onLiveResult(tag, outcome, data)
        return
    end if
    if tag = "recent"
        if outcome = "success" and data <> invalid
            ' /api/stats/recent replaces the list only
            ' when its own answer is non-empty
            m.recentTracks = muRecentFromStats(m.recentTracks, muParseRecentTracks(data), false)
        end if
        if m.tab = "foryou" then rebuildRows()
        return
    end if
    if tag = "playlists"
        ' an answer from before the move that's being saved
        if m.orderSaving
            m.orderStale = true
            return
        end if
        if outcome = "success" and data <> invalid
            m.playlists = poShelves(muParsePlaylists(data).all)
            m.playlistsLoaded = true
        end if
        finishLoad()
        if m.tab = "foryou" or m.tab = "playlists" then rebuildKeepingCard()
        return
    end if
    if left(tag, 4) = "pin:"
        onPinned(mid(tag, 5), outcome, data)
        return
    end if
    if tag = "plorder"
        onOrderSaved(outcome)
        return
    end if
    if tag = "discover"
        if outcome = "success" and data <> invalid
            m.discover = muParseDiscoverPlaylists(data)
            m.discoverLoaded = true
        end if
        finishLoad()
        if m.tab = "foryou" or m.tab = "playlists" then rebuildAll()
        return
    end if
    if tag = "continue"
        if outcome = "success" and data <> invalid
            rows = hmParseContinueItems(data)
            m.continueTracks = []
            for each r in rows
                if r.itemType = "track" then m.continueTracks.Push(r)
            end for
        end if
        if m.tab = "foryou" then rebuildRows()
        return
    end if
    if tag = "channels"
        onChannels(outcome, data)
        return
    end if
    if left(tag, 5) = "shelf"
        onShelfResult(tag, outcome, data)
        return
    end if
    if left(tag, 6) = "folder"
        onFolderResult(tag, outcome, data)
        return
    end if
    if tag = "enrichArtist" or tag = "enrichGenre"
        onEnrichResult(tag, outcome, data)
        return
    end if
    if tag = "resolve"
        onResolveResult(outcome, data)
        return
    end if
    if tag = "likedPlaylists"
        onLikedPlaylists(outcome, data)
        return
    end if
    if tag = "likedDetail"
        if outcome = "success" and data <> invalid
            detail = muParsePlaylistDetail(data)
            if detail <> invalid then m.likedState = muLikedSeed(detail)
        end if
        m.likedLoaded = true
        m.likedLoading = false
        if m.tab = "songs" then rebuildRows()
        return
    end if
    if left(tag, 5) = "like:" or left(tag, 7) = "unlike:"
        ' the like key rides after the prefix
        key = ""
        if left(tag, 5) = "like:" then key = mid(tag, 6)
        if left(tag, 7) = "unlike:" then key = mid(tag, 8)
        onLikeResult(outcome, key)
        return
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

function appendDistinctAlbums(base as object, more as object) as object
    seen = {}
    for each a in base
        seen[a.idStr] = true
    end for
    out = []
    for each a in base
        out.Push(a)
    end for
    for each a in more
        if not seen.DoesExist(a.idStr)
            seen[a.idStr] = true
            out.Push(a)
        end if
    end for
    return out
end function

function appendDistinctArtists(base as object, more as object) as object
    seen = {}
    for each a in base
        seen[a.idStr] = true
    end for
    out = []
    for each a in base
        out.Push(a)
    end for
    for each a in more
        if not seen.DoesExist(a.idStr)
            seen[a.idStr] = true
            out.Push(a)
        end if
    end for
    return out
end function

function appendDistinctSongs(base as object, more as object) as object
    seen = {}
    for each s in base
        seen[s.idStr] = true
    end for
    out = []
    for each s in base
        out.Push(s)
    end for
    for each s in more
        if not seen.DoesExist(s.idStr)
            seen[s.idStr] = true
            out.Push(s)
        end if
    end for
    return out
end function

' ------------------------------------------------------------ stats + live fallback

sub startLiveFallback(tag as string, cached as object)
    ' fetchListeningStats' live fallback: the four live
    ' lists, merged over the cached answer when all four
    ' have answered (an errored list counts as answered and
    ' empty, so the cached list stands for it). The range
    ' string is the same one the cached fetch used —
    ' "30d" or "all" — and each range gets its own context
    ' and its own task tags, so the two ranges' live
    ' answers can't clobber each other.
    rangeKey = "30d"
    suffix = "30"
    if tag = "statsAll"
        rangeKey = "all"
        suffix = "All"
    end if
    if m.liveCtxs = invalid then m.liveCtxs = {}
    m.liveCtxs[tag] = {
        forTag: tag, range: rangeKey, cached: cached, pending: 4,
        artists: [], albums: [], tracks: [], genres: []
    }
    fireApi("liveArtists" + suffix, "get", "/api/stats/top-artists?range=" + rangeKey + "&limit=14", "")
    fireApi("liveAlbums" + suffix, "get", "/api/stats/top-albums?range=" + rangeKey + "&limit=20", "")
    fireApi("liveTracks" + suffix, "get", "/api/stats/top-tracks?range=" + rangeKey + "&limit=20", "")
    fireApi("liveGenres" + suffix, "get", "/api/stats/genres?range=" + rangeKey, "")
end sub

sub onLiveResult(tag as string, outcome as string, data as dynamic)
    if m.liveCtxs = invalid then return
    forTag = "stats30"
    base = tag
    if right(tag, 3) = "All"
        forTag = "statsAll"
        base = left(tag, len(tag) - 3)
    else if right(tag, 2) = "30"
        base = left(tag, len(tag) - 2)
    end if
    if not m.liveCtxs.DoesExist(forTag) then return
    ctx = m.liveCtxs[forTag]
    if outcome = "success" and data <> invalid
        if base = "liveArtists" then ctx.artists = muParseStatsLive(data, "artists", "artist")
        if base = "liveAlbums" then ctx.albums = muParseStatsLive(data, "albums", "album")
        if base = "liveTracks" then ctx.tracks = muParseStatsLive(data, "tracks", "track")
        if base = "liveGenres" then ctx.genres = muParseStatsLive(data, "genres", "genre")
    end if
    ctx.pending = ctx.pending - 1
    m.liveCtxs[forTag] = ctx
    if ctx.pending <= 0
        merged = muStatsMerge(ctx.cached, ctx.artists, ctx.albums, ctx.tracks, ctx.genres)
        m.liveCtxs.Delete(forTag)
        applyStats(forTag, merged)
        finishLoad()
    end if
end sub

sub applyStats(tag as string, st as object)
    if tag = "stats30"
        m.stats30 = st
        m.recentTracks = muRecentFromStats(m.recentTracks, st.recent, false)
        startEnrichment(st, "30d")
    else
        m.statsAll = st
        m.recentTracks = muRecentFromStats(m.recentTracks, st.recent, true)
        if m.enrich <> invalid
            ' the all-time pass runs when the 30-day pass
            ' finishes, filling whatever it left empty
            m.enrichPendingAll = true
        else
            startEnrichment(st, "all")
        end if
    end if
    if m.tab = "foryou" then rebuildRows()
end sub

' ------------------------------------------------------------ enrichment

sub startEnrichment(st as object, rangeKey as string)
    ' The deferred enrichment (music.md): "More by" rails
    ' from the stats' top artists, "Albums Like" off the
    ' first detailed artist's genre, genre rails off the
    ' top genres — each piece only where an earlier pass
    ' left it empty (the all-time pass is the fallback).
    if m.enrich <> invalid then return
    steps = []
    if m.moreByRails.Count() = 0
        taken = 0
        for each ta in st.topArtists
            if ta.id >= 0 and taken < 4
                steps.Push({ type: "artist", id: ta.id, name: ta.name })
                taken = taken + 1
            end if
        end for
    end if
    steps.Push({ type: "like" })
    if m.genreRails.Count() = 0
        for each g in muTopGenres(st, 2)
            steps.Push({ type: "genre", genre: g })
        end for
    end if
    if steps.Count() = 0 then return
    m.enrich = { steps: steps, idx: 0, rails: [], firstDetail: invalid, range: rangeKey }
    enrichNext()
end sub

sub enrichNext()
    e = m.enrich
    if e = invalid then return
    while e.idx < e.steps.Count()
        stp = e.steps[e.idx]
        if stp.type = "artist"
            ' MusicScreens caps the "More by" rails at 2:
            ' once two are built, no more artist detail
            ' fetches are queued
            if e.rails.Count() >= 2
                e.idx = e.idx + 1
                m.enrich = e
            else
                fireApi("enrichArtist", "get", "/api/library/v2/artists/" + iplIntStr(stp.id), "")
                return
            end if
        end if
        if stp.type = "like"
            if e.firstDetail <> invalid and m.albumsLike.Count() = 0
                genre = muGenreSeed(e.firstDetail)
                if genre <> ""
                    e.likeGenre = genre
                    fireApi("enrichGenre", "get", albumsPathLimit(1, "added", genre, 28), "")
                    return
                end if
            end if
            e.idx = e.idx + 1
        end if
        if stp.type = "genre"
            e.genreName = stp.genre
            fireApi("enrichGenre", "get", albumsPathLimit(1, "added", stp.genre, 20), "")
            return
        end if
    end while
    ' the pass is done: publish what it built, but only into
    ' slots an earlier pass left empty
    if m.moreByRails.Count() = 0 then m.moreByRails = e.rails
    m.enrich = invalid
    if m.enrichPendingAll = true
        m.enrichPendingAll = false
        if m.statsAll <> invalid then startEnrichment(m.statsAll, "all")
    end if
    if m.tab = "foryou" then rebuildRows()
end sub

sub onEnrichResult(tag as string, outcome as string, data as dynamic)
    e = m.enrich
    if e = invalid then return
    stp = e.steps[e.idx]
    if tag = "enrichArtist"
        if outcome = "success" and data <> invalid
            detail = muParseArtistDetail(data)
            if detail <> invalid
                if e.firstDetail = invalid then e.firstDetail = detail
                owned = muMoreByOwned(detail)
                if owned.Count() >= 2
                    e.rails.Push({ name: detail.name, albums: owned })
                end if
            end if
        end if
        e.idx = e.idx + 1
        m.enrich = e
        enrichNext()
        return
    end if
    ' enrichGenre serves both the "like" step and the genre
    ' steps; the step type says which (the local is named
    ' stp — "step" is a reserved word in BrightScript)
    if stp.type = "like"
        if outcome = "success" and data <> invalid and e.firstDetail <> invalid
            page = muParseAlbumsPage(data)
            like = muAlbumsLikeFilter(page.items, e.firstDetail)
            if like.Count() >= 3
                m.albumsLike = like
                m.albumsLikeName = e.firstDetail.name
            end if
        end if
    else
        if outcome = "success" and data <> invalid
            page = muParseAlbumsPage(data)
            if page.items.Count() >= 3
                m.genreRails.Push({ genre: stp.genre, albums: hmTake(page.items, 20) })
            end if
        end if
    end if
    e.idx = e.idx + 1
    m.enrich = e
    enrichNext()
    if m.tab = "foryou" then rebuildRows()
end sub

' ------------------------------------------------------------ likes

sub ensureLikedLoaded()
    ' LikedTracksState.ensureLoaded: find the "Liked Songs"
    ' playlist, then seed from its detail. Runs once.
    if m.likedLoaded or m.likedLoading then return
    m.likedLoading = true
    fireApi("likedPlaylists", "get", "/api/player/playlists", "")
end sub

sub onLikedPlaylists(outcome as string, data as dynamic)
    if outcome = "success" and data <> invalid
        pls = muParsePlaylists(data)
        for each p in pls.all
            if lcase(p.name) = "liked songs"
                if hmIsIntText(p.idStr)
                    fireApi("likedDetail", "get", "/api/player/playlists/" + p.idStr, "")
                    return
                end if
            end if
        end for
    end if
    m.likedLoaded = true
    m.likedLoading = false
end sub

function songArtist(song as object) as string
    ' The SongRefPayload artist: artistName ?: "Unknown
    ' Artist" — the substitution is for an ABSENT name
    ' only; a present-but-empty name stays empty.
    if song.hasArtist then return song.artistName
    return "Unknown Artist"
end function

function likeKeyFor(libId as string, artist as string, title as string) as string
    ' LikedTracksState's per-track key: the library id
    ' when the track has one, else the artist|title key.
    if libId <> "" then return "id:" + libId
    return "key:" + muLikedKey(artist, title)
end function

sub toggleLike(song as object)
    ' LikedTracksState.toggle: flip at once, POST, roll
    ' back on error. Each track's pending flip is kept
    ' separately (keyed by the track's like key), so two
    ' in-flight toggles roll back independently; the key
    ' rides in the task tag so the result finds its own
    ' entry.
    libId = song.idStr
    artist = songArtist(song)
    was = muIsLiked(m.likedState, libId, artist, song.title)
    nowLiked = not was
    muLikedSet(m.likedState, libId, artist, song.title, nowLiked)
    key = likeKeyFor(libId, artist, song.title)
    if m.likePendings = invalid then m.likePendings = {}
    m.likePendings[key] = { libId: libId, artist: artist, title: song.title, was: was }
    body = muSongRefBody(song.title, artist, song.albumTitle, song.hasAlbum, song.duration, song.duration >= 0&, libId, true)
    if nowLiked
        fireApi("like:" + key, "post", "/api/user-playlists/liked", body)
    else
        fireApi("unlike:" + key, "post", "/api/user-playlists/liked/remove", body)
    end if
    rebuildRows()
end sub

sub onLikeResult(outcome as string, key as string)
    if m.likePendings = invalid then return
    if not m.likePendings.DoesExist(key) then return
    p = m.likePendings[key]
    if outcome <> "success"
        muLikedSet(m.likedState, p.libId, p.artist, p.title, p.was)
        rebuildRows()
    end if
    m.likePendings.Delete(key)
end sub

function songLiked(song as object) as boolean
    return muIsLiked(m.likedState, song.idStr, songArtist(song), song.title)
end function

' ------------------------------------------------------------ resolve + play

sub resolveAndPlay(track as object, mode as string, artistDbIdStr as string, cardArt as string)
    ' A stats track without a library id resolves first
    ' (POST /api/stats/resolve-track), then plays. The
    ' clicked card's own art rides along: it is the final
    ' artwork fallback for the resolved playable.
    m.resolveCtx = { mode: mode, title: track.name, artist: track.artist, artistDbIdStr: artistDbIdStr, cardArt: cardArt }
    body = "{""title"":" + vxEscapeJsonString(track.name) + ",""artist"":" + vxEscapeJsonString(track.artist) + "}"
    fireApi("resolve", "post", "/api/stats/resolve-track", body)
end sub

sub onResolveResult(outcome as string, data as dynamic)
    ctx = m.resolveCtx
    m.resolveCtx = invalid
    if ctx = invalid then return
    res = invalid
    if outcome = "success" and data <> invalid
        res = muParseResolveTrack(data, ctx.title, ctx.artist)
    end if
    if res = invalid
        ' an unresolved recent track with an artist id opens
        ' the artist instead (MusicScreen's fallback); a
        ' heavy-rotation track just does not play
        if ctx.mode = "recent" and ctx.artistDbIdStr <> ""
            m.top.navigateRequest = { destination: "ArtistDetail", id: ctx.artistDbIdStr, season: -1, episode: -1, highlightTrackId: -1, channelName: "", seedTitle: ctx.artist, seedArtist: "", seedArt: "" }
        end if
        return
    end if
    art = hmResolveArtwork(m.baseUrl, res.imageUrl)
    if art = "" and res.albumId >= 0 then art = hmAlbumArtwork(m.baseUrl, res.albumId)
    if art = "" then art = ctx.cardArt
    parent = ""
    if res.albumId >= 0 then parent = iplIntStr(res.albumId)
    p = muPlayable(m.baseUrl, res.idStr, res.title, res.artist, art, parent, -1&)
    emitPlay(p, [])
end sub

sub emitPlay(first as object, rest as object)
    if m.sheet <> invalid then m.sheet.callFunc("dropRadio")
    m.top.playRequest = muPlayRequest(first, rest, "AUTO")
end sub

sub playPlayables(playables as object)
    if playables.Count() = 0 then return
    rest = []
    for i = 1 to playables.Count() - 1
        rest.Push(playables[i])
    end for
    emitPlay(playables[0], rest)
end sub

' ------------------------------------------------------------ tabs + utility bar

function tabDefs() as object
    ' a friend's playlists are theirs alone
    if vaultVisitId() > 0
        return [
            { id: "foryou", label: "Music" },
            { id: "artists", label: "Artists" },
            { id: "albums", label: "Albums" },
            { id: "songs", label: "Tracks" }
        ]
    end if
    return [
        { id: "foryou", label: "For you" },
        { id: "artists", label: "Artists" },
        { id: "albums", label: "Albums" },
        { id: "songs", label: "Tracks" },
        { id: "genres", label: "Genres" },
        { id: "playlists", label: "Playlists" },
        { id: "folders", label: "Folders" }
    ]
end function

sub buildTabs()
    while m.tabsGroup.getChildCount() > 0
        m.tabsGroup.removeChildIndex(0)
    end while
    m.tabNodes = []
    if m.shelf <> invalid then return
    ' the small player takes the right of this line: the page's name goes, and
    ' the tabs stand closer
    tight = m.top.miniRoom
    m.titleLabel.visible = not tight
    pad = 56
    gap = 16
    if tight
        pad = 36
        gap = 6
        m.tabsGroup.translation = [156, 40]
    else
        titleW = uiTextWidth(m.titleLabel.text, 24, "extrabold")
        m.tabsGroup.translation = [156 + titleW + 24, 40]
    end if
    defs = tabDefs()
    x = 0
    for i = 0 to defs.Count() - 1
        w = uiTextWidth(defs[i].label, 12.5, "bold") + pad
        g = CreateObject("roSGNode", "Group")
        g.translation = [x, 0]
        focused = (m.focusZone = "tabs" and m.tabIdx = i)
        selected = (m.tab = defs[i].id)
        bgColor = "0x00000057"
        ringColor = "0xFFFFFF24"
        labColor = "0xFFFFFFFF"
        if focused
            bgColor = "0xFFFFFFFF"
            ringColor = m.theme.accent_light
            labColor = m.theme.ink
        else if selected
            bgColor = thAlpha(m.theme.accent, "4D")
            ringColor = m.theme.accent
            labColor = m.theme.accent_light
        end if
        bg = uiRound(0, 0, w, 52, 26, bgColor)
        g.appendChild(bg)
        ring = uiRing(0, 0, w, 52, 26, 2, ringColor)
        g.appendChild(ring)
        lab = uiLabel(defs[i].label, 0, 10, w, 32, 12.5, "bold", labColor, "center")
        g.appendChild(lab)
        m.tabsGroup.appendChild(g)
        m.tabNodes.Push({ group: g, bg: bg, ring: ring, label: lab, w: w })
        x = x + w + gap
    end for
end sub

sub setTab(tabId as string, focusContent as boolean)
    defs = tabDefs()
    for i = 0 to defs.Count() - 1
        if defs[i].id = tabId then m.tabIdx = i
    end for
    m.tab = tabId
    if tabId = "albums" and (not m.albumsLoaded) and m.albumsSortedBy = ""
        fireApi("albums", "get", albumsPath(1, m.albumsSort, ""), "")
    end if
    if tabId = "artists" and (not m.artistsLoaded) and m.artistsSortedBy = ""
        fireApi("artists", "get", artistsPath(1, m.artistsSort), "")
    end if
    if tabId = "songs" and (not m.songsLoaded) and m.songsSortedBy = ""
        fireApi("songs", "get", songsPath(1, m.songsSort), "")
    end if
    if tabId = "playlists" and not m.playlistsLoaded
        fireApi("playlists", "get", "/api/player/playlists", "")
    end if
    if tabId = "playlists" and not m.discoverLoaded
        fireApi("discover", "get", "/api/player/discover-playlists", "")
    end if
    if tabId = "genres" and m.channelsAre = "failed" then askChannels()
    if tabId = "folders" and m.folder = invalid and m.folderAsk = invalid then askFolder("", false)
    m.rowIdx = 0
    m.rowsScrollY = 0
    buildTabs()
    buildUtility()
    rebuildRows()
    if focusContent
        if m.utilItems.Count() > 0
            m.focusZone = "utility"
            m.utilIdx = 0
        else if m.rows.Count() > 0
            m.focusZone = "rows"
        end if
        styleUtility()
        applyRowFocus(invalid)
    end if
end sub

sub buildUtility()
    while m.utilityGroup.getChildCount() > 0
        m.utilityGroup.removeChildIndex(0)
    end while
    m.utilItems = []
    m.utilNodes = []
    m.utilityGroup.visible = false
    if m.shelf <> invalid then return
    ' the small player reaches a little into this line
    low = 0
    if m.top.miniRoom then low = 28
    m.utilityGroup.translation = [0, low]
    if m.tab = "foryou" or m.tab = "genres" then low = 0
    m.rowsClip.translation = [0, 176 + low]
    ' a little over its top: the white frame of a card up there was cut off
    m.rowsClip.clippingRect = [0, -14, 1920, 918 - low]
    if m.tab = "foryou" or m.tab = "genres" then return
    if m.tab = "folders"
        buildFolderLine()
        return
    end if
    ' count label (not a focus stop): 11 sp SemiBold,
    ' uppercase, at the utility row's 18 dp inset
    countTxt = ""
    if m.tab = "albums" then countTxt = muCountLabel("albums", m.albums.Count(), m.albumsHasMore)
    if m.tab = "artists" then countTxt = muCountLabel("artists", m.artists.Count(), m.artistsHasMore)
    if m.tab = "songs" then countTxt = muCountLabel("songs", m.songs.Count(), m.songsHasMore)
    if m.tab = "playlists" then countTxt = muCountLabel("playlists", m.playlists.all.Count() + m.discover.Count(), false)
    x = 160
    if countTxt <> ""
        countTxt = ucase(countTxt)
        lab = uiLabel(countTxt, x, 126, 420, 30, 11, "semibold", m.theme.text_secondary, "left")
        m.utilityGroup.appendChild(lab)
        x = x + uiTextWidth(countTxt, 11, "semibold") + 24
    end if
    ' sort pill (albums / artists / songs), a MiniActionPill
    sortKey = ""
    if m.tab = "albums" then sortKey = m.albumsSort
    if m.tab = "artists" then sortKey = m.artistsSort
    if m.tab = "songs" then sortKey = m.songsSort
    if sortKey <> ""
        options = muSortOptions(m.tab)
        label = muSortLabel(options, sortKey)
        addUtilPill("sort", label, x, false, "swap_vert")
    end if
    ' the right-aligned cluster (the Android row is
    ' SpaceBetween): the view toggle, or Play / Shuffle
    if m.tab = "albums" or m.tab = "artists"
        grid = m.gridViewAlbums
        if m.tab = "artists" then grid = m.gridViewArtists
        addViewToggle(grid)
    end if
    if m.tab = "songs" then addPlayPills()
    m.utilityGroup.visible = true
    styleUtility()
end sub

' Play and Shuffle at the right edge
sub addPlayPills()
    shuffleX = 1888 - miniPillWidth("Shuffle")
    addUtilPill("play", "Play", shuffleX - 12 - miniPillWidth("Play"), true, "play_arrow")
    addUtilPill("shuffle", "Shuffle", shuffleX, false, "shuffle")
end sub

function miniPillWidth(label as string) as integer
    return 48 + 28 + 8 + uiTextWidth(label, 12, "semibold")
end function

sub addUtilPill(id as string, label as string, x as integer, primary as boolean, iconName as string)
    node = buildMiniPill(label, x, 118, primary, iconName)
    m.utilityGroup.appendChild(node.group)
    m.utilItems.Push({ id: id, label: label })
    m.utilNodes.Push(node)
end sub

function buildMiniPill(label as string, x as integer, y as integer, primary as boolean, iconName as string) as object
    w = miniPillWidth(label)
    g = uiGroup(x, y)
    bgColor = m.theme.card
    ringColor = m.theme.line_strong
    fgColor = "0xFFFFFFFF"
    if primary
        bgColor = m.theme.accent
        ringColor = thAlpha(m.theme.accent_light, "8C")
        fgColor = m.theme.on_accent
    end if
    bg = uiRound(0, 0, w, 46, 23, bgColor)
    g.appendChild(bg)
    ring = uiRing(0, 0, w, 46, 23, 2, ringColor)
    g.appendChild(ring)
    icon = uiIcon(iconName, 24, 9, 28, fgColor)
    g.appendChild(icon)
    lab = uiLabel(label, 60, 8, w - 72, 30, 12, "semibold", fgColor, "left")
    g.appendChild(lab)
    return { group: g, bg: bg, ring: ring, icon: icon, label: lab, primary: primary, w: w, h: 46 }
end function

sub styleMiniPill(n as object, focused as boolean)
    if focused
        uiTint(n.bg, "0xFFFFFFFF")
        uiTint(n.ring, m.theme.accent_light)
        uiTint(n.icon, m.theme.ink)
        n.label.color = m.theme.ink
    else if n.primary
        uiTint(n.bg, m.theme.accent)
        uiTint(n.ring, thAlpha(m.theme.accent_light, "8C"))
        uiTint(n.icon, m.theme.on_accent)
        n.label.color = m.theme.on_accent
    else
        uiTint(n.bg, m.theme.card)
        uiTint(n.ring, m.theme.line_strong)
        uiTint(n.icon, "0xFFFFFFFF")
        n.label.color = "0xFFFFFFFF"
    end if
end sub

sub addViewToggle(grid as boolean)
    g = uiGroup(1772, 118)
    bg = uiRound(0, 0, 116, 46, 23, m.theme.card)
    g.appendChild(bg)
    ring = uiRing(0, 0, 116, 46, 23, 2, m.theme.line_strong)
    g.appendChild(ring)
    gridBg = uiRound(4, 4, 52, 38, 19, "0x00000000")
    g.appendChild(gridBg)
    gridIcon = uiIcon("grid_view", 14, 7, 32, m.theme.text_secondary)
    g.appendChild(gridIcon)
    listBg = uiRound(60, 4, 52, 38, 19, "0x00000000")
    g.appendChild(listBg)
    listIcon = uiIcon("view_list", 70, 7, 32, m.theme.text_secondary)
    g.appendChild(listIcon)
    m.utilityGroup.appendChild(g)
    m.utilItems.Push({ id: "view", label: "Grid" })
    m.utilNodes.Push({ group: g, bg: bg, ring: ring, icon: invalid, label: invalid, primary: false, viewGridBg: gridBg, viewListBg: listBg, viewGridIcon: gridIcon, viewListIcon: listIcon, isGrid: grid })
end sub

sub styleUtility()
    for i = 0 to m.utilNodes.Count() - 1
        n = m.utilNodes[i]
        focused = (m.focusZone = "utility" and m.utilIdx = i)
        if n.DoesExist("viewGridBg")
            if focused
                uiTint(n.bg, "0xFFFFFFFF")
                uiTint(n.ring, m.theme.accent_light)
            else
                uiTint(n.bg, m.theme.card)
                uiTint(n.ring, m.theme.line_strong)
            end if
            if n.isGrid
                uiTint(n.viewGridBg, thAlpha(m.theme.accent, "38"))
                uiTint(n.viewListBg, "0x00000000")
                if focused
                    uiTint(n.viewGridIcon, m.theme.accent)
                    uiTint(n.viewListIcon, m.theme.ink)
                else
                    uiTint(n.viewGridIcon, m.theme.accent_light)
                    uiTint(n.viewListIcon, m.theme.text_secondary)
                end if
            else
                uiTint(n.viewGridBg, "0x00000000")
                uiTint(n.viewListBg, thAlpha(m.theme.accent, "38"))
                if focused
                    uiTint(n.viewGridIcon, m.theme.ink)
                    uiTint(n.viewListIcon, m.theme.accent)
                else
                    uiTint(n.viewGridIcon, m.theme.text_secondary)
                    uiTint(n.viewListIcon, m.theme.accent_light)
                end if
            end if
        else
            styleMiniPill(n, focused)
        end if
    end for
end sub

sub onUtilityOK()
    if m.utilIdx < 0 or m.utilIdx >= m.utilItems.Count() then return
    id = m.utilItems[m.utilIdx].id
    if id = "sort"
        if m.tab = "albums"
            m.albumsSort = muSortNextKey(muSortOptions("albums"), m.albumsSort)
            fireApi("albums", "get", albumsPath(1, m.albumsSort, ""), "")
        else if m.tab = "artists"
            m.artistsSort = muSortNextKey(muSortOptions("artists"), m.artistsSort)
            fireApi("artists", "get", artistsPath(1, m.artistsSort), "")
        else if m.tab = "songs"
            m.songsSort = muSortNextKey(muSortOptions("songs"), m.songsSort)
            fireApi("songs", "get", songsPath(1, m.songsSort), "")
        end if
        buildUtility()
        applyDim()
    else if id = "view"
        if m.tab = "albums" then m.gridViewAlbums = not m.gridViewAlbums
        if m.tab = "artists" then m.gridViewArtists = not m.gridViewArtists
        buildUtility()
        rebuildRows()
    else if m.tab = "folders"
        playFolder(id = "shuffle")
    else if id = "play"
        playPlayables(muSongsPlayables(m.baseUrl, m.songs))
    else if id = "shuffle"
        shuffleLibrary()
    end if
end sub

' every song there is, not only the ones this page has read
sub shuffleLibrary()
    if vaultVisitId() > 0
        shuffleLoaded()
    else
        ensureSheet().callFunc("startShuffle", { kind: "library", id: "", title: "" })
    end if
end sub

sub shuffleLoaded()
    playPlayables(muShuffle(muSongsPlayables(m.baseUrl, m.songs), shuffleSeed()))
end sub

function shuffleSeed() as longinteger
    dt = CreateObject("roDateTime")
    return dt.AsSeconds() * 1000& + dt.GetMilliseconds()
end function

sub applyDim()
    ' While a re-sort is in flight the list dims to 0.35,
    ' as Android's alpha animation does.
    dimmed = false
    if m.tab = "albums" and m.albumsSortedBy <> "" and m.albumsSortedBy <> m.albumsSort then dimmed = true
    if m.tab = "artists" and m.artistsSortedBy <> "" and m.artistsSortedBy <> m.artistsSort then dimmed = true
    if m.tab = "songs" and m.songsSortedBy <> "" and m.songsSortedBy <> m.songsSort then dimmed = true
    if m.tab = "folders" and m.folder <> invalid and m.folderAsk <> invalid then dimmed = true
    if m.shelf <> invalid and m.shelf.sortedBy <> "" and m.shelf.sortedBy <> m.shelf.sort then dimmed = true
    if dimmed
        m.rowsGroup.opacity = 0.35
    else
        m.rowsGroup.opacity = 1.0
    end if
end sub

' ------------------------------------------------------------ card items

function incompleteBadge(a as object) as string
    if a.trackCount > 0 and a.tracksPresent >= 1 and a.tracksPresent < a.trackCount
        return iplIntStr(a.tracksPresent) + "/" + iplIntStr(a.trackCount)
    end if
    return ""
end function

function albumCardItem(a as object) as object
    parts = []
    if a.artistName <> "" then parts.Push(a.artistName)
    if a.year > 0 then parts.Push(iplIntStr(a.year))
    return {
        kind: "album", data: a, title: a.title,
        subtitle: hmJoinParts(parts, " · "),
        art: muAlbumCoverUrl(m.baseUrl, a), badge: incompleteBadge(a), tiles: []
    }
end function

function artistCardItem(a as object) as object
    img = a.imageUrl
    if img = "" then img = a.remoteImageUrl
    return {
        kind: "artist", data: a, title: a.name,
        subtitle: muFormatArtistMeta(a.albumCount, a.trackCount),
        art: hmResolveArtwork(m.baseUrl, img), badge: "", tiles: []
    }
end function

function playlistCardItem(p as object) as object
    art = hmResolveArtwork(m.baseUrl, p.imageUrl)
    tiles = []
    for each t in p.coverTiles
        tiles.Push(hmResolveArtwork(m.baseUrl, t))
    end for
    if art = "" and tiles.Count() > 0 then art = tiles[0]
    return {
        kind: "playlist", data: p, title: p.name,
        subtitle: muPlaylistCardSubtitle(p), art: art, badge: pinBadge(p), tiles: tiles, liked: p.liked
    }
end function

function pinBadge(p as object) as string
    if p.pinned then return "Pinned"
    return ""
end function

function discoverCardItem(d as object) as object
    return {
        kind: "discover", data: d, title: d.title,
        subtitle: muDiscoverCardSubtitle(d),
        art: hmResolveArtwork(m.baseUrl, d.coverUrl), badge: "", tiles: []
    }
end function

' ------------------------------------------------------------ node builders

function buildMusicBorder(w as integer, h as integer, color as string, t as integer) as object
    ' Kept for the row builders that still want a plain
    ' rectangular outline node with a visible flag.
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

sub msSetPill(node as object, focused as boolean, selected as boolean)
    ' The shared pill state paint for chips, rail actions
    ' and the load-more pill: white fill + ink words on
    ' focus, the accent tint on the selected rest state.
    if node = invalid or node.bg = invalid then return
    if focused
        uiTint(node.bg, "0xFFFFFFFF")
        if node.DoesExist("ring") and node.ring <> invalid then uiTint(node.ring, m.theme.accent_light)
        node.label.color = m.theme.ink
    else if selected
        uiTint(node.bg, thAlpha(m.theme.accent, "4D"))
        if node.DoesExist("ring") and node.ring <> invalid then uiTint(node.ring, m.theme.accent)
        node.label.color = m.theme.accent_light
    else
        uiTint(node.bg, "0x00000057")
        if node.DoesExist("ring") and node.ring <> invalid then uiTint(node.ring, "0xFFFFFF24")
        node.label.color = "0xFFFFFFFF"
    end if
end sub

function buildSquareCard(item as object, w as integer) as object
    ' AlbumGridTile: masked square art (12 dp corners), a
    ' resting white 9% ring, the white focus ring + scale,
    ' 14 sp SemiBold title and 12 sp subtitle under the art,
    ' and the incomplete badge at the art's bottom-right.
    g = CreateObject("roSGNode", "Group")
    g.scaleRotateCenter = [w / 2, w / 2]
    g.opacity = 0.99
    art = uiArt(item.art, 0, 0, w, w, 24, m.theme.panel_solid)
    g.appendChild(art.group)
    restRing = uiRing(0, 0, w, w, 24, 2, "0xFFFFFF17")
    g.appendChild(restRing)
    badgeNode = invalid
    if item.badge <> ""
        bw = uiTextWidth(item.badge, 10, "bold") + 24
        badgeNode = uiGroup(w - bw - 14, w - 42)
        badgeNode.appendChild(uiRound(0, 0, bw, 28, 12, "0x000000B8"))
        badgeNode.appendChild(uiLabel(item.badge, 0, 4, bw, 22, 10, "bold", m.theme.hi_res, "center"))
        g.appendChild(badgeNode)
    end if
    border = uiRing(0, 0, w, w, 24, 5, "0xFFFFFFFF")
    border.visible = false
    g.appendChild(border)
    title = uiLabel(item.title, 0, w + 16, w, 34, 14, "semibold", m.theme.text_primary, "left")
    g.appendChild(title)
    subLab = uiLabel(item.subtitle, 0, w + 52, w, 30, 12, "regular", m.theme.text_secondary, "left")
    g.appendChild(subLab)
    return { group: g, border: border, restRing: restRing, title: title, sub: subLab, w: w, h: w + 86 }
end function

function buildStationCardNode(item as object) as object
    ' ArtistMixCard: 268x116 dp — the artwork under the
    ' horizontal veil, the 88 dp mosaic box (white 0.14
    ' border, the play badge inset at its bottom end),
    ' then badge / headline / subtitle at the right.
    card = item.card
    w = 536
    h = 232
    g = CreateObject("roSGNode", "Group")
    g.scaleRotateCenter = [268, 116]
    g.opacity = 0.99
    g.appendChild(uiRound(0, 0, w, h, 36, "0x131726FF"))
    if card.tiles.Count() > 0
        wash = uiArt(card.tiles[0], 0, 0, w, h, 36, "")
        g.appendChild(wash.group)
        ' DIVERGENCE: Android's backdrop is one horizontal
        ' brush over the full-opacity art — 0xEB0E111D ->
        ' 0xDC131728 -> accent at 0.22. The kit has no
        ' multi-stop brush, so the veil is a uniform dark
        ' round at the stops' average weight plus a grad_h
        ' accent ramp rising to 0.22 at the right edge.
        ' both inside the picture's mask: laid over it, the ramp
        ' made the card's right corners square
        wash.group.appendChild(uiRect(0, 0, w, h, "0x0E111DE3"))
        wash.group.appendChild(uiGradient("grad_h", 268, 0, 268, h, thAlpha(m.theme.accent, "38")))
    end if
    ' the mosaic box: CardRaised fill under the tiles, then
    ' Android's 1 dp white 0.14 border (r12 dp) on top
    g.appendChild(uiRound(24, 28, 176, 176, 24, m.theme.panel_solid))
    if card.tiles.Count() >= 4
        for i = 0 to 3
            tile = uiArt(card.tiles[i], 24 + (i mod 2) * 88, 28 + (i \ 2) * 88, 86, 86, 12, m.theme.panel_solid)
            g.appendChild(tile.group)
        end for
    else if card.tiles.Count() > 0
        tile = uiArt(card.tiles[0], 24, 28, 176, 176, 16, m.theme.panel_solid)
        g.appendChild(tile.group)
    end if
    g.appendChild(uiRing(24, 28, 176, 176, 24, 2, "0xFFFFFF24"))
    ' the play badge: a 26 dp disc INSET inside the mosaic
    ' box at its bottom end (5 dp padding), black 0.78 with
    ' a 1 dp white 0.30 border and the 15 dp arrow centred
    g.appendChild(uiRound(138, 142, 52, 52, 26, "0x000000C7"))
    g.appendChild(uiRing(138, 142, 52, 52, 26, 2, "0xFFFFFF4D"))
    g.appendChild(uiIcon("play_arrow", 149, 153, 30, "0xFFFFFFFF"))
    badgeW = uiTextWidth(card.badge, 9, "extrabold") + 32
    g.appendChild(uiRound(224, 40, badgeW, 32, 16, thAlpha(m.theme.accent, "3D")))
    badgeLab = uiLabel(card.badge, 224, 45, badgeW, 24, 9, "extrabold", m.theme.accent_light, "center")
    g.appendChild(badgeLab)
    title = uiLabel(card.headline, 224, 82, 288, 34, 14, "extrabold", m.theme.text_primary, "left")
    g.appendChild(title)
    subLab = uiLabel(card.subtitle, 224, 124, 288, 30, 11.5, "regular", "0xFFFFFFA6", "left")
    g.appendChild(subLab)
    border = uiRing(0, 0, w, h, 36, 5, "0xFFFFFFFF")
    border.visible = false
    g.appendChild(border)
    return { group: g, border: border, title: title, sub: subLab, w: w, h: h }
end function

function buildHeroNode(item as object) as object
    ' The playlists hub hero banner (108 dp): a horizontal
    ' accent-to-ink gradient card, the 78 dp art box, the
    ' badge / title / subtitle stack, and the circular
    ' Open pill at the right (accent at rest, white on focus).
    hero = item.hero
    w = 1732
    h = 216
    g = CreateObject("roSGNode", "Group")
    g.scaleRotateCenter = [866, 108]
    g.opacity = 0.99
    ' green on the left, running out to the right: grad_h
    ' only fades in, so the ink fades in over a green card
    ' (the green itself, fading in, ended in a hard edge)
    ink = "0x111320FF"
    g.appendChild(uiRound(0, 0, w, h, 36, ink))
    g.appendChild(uiRound(0, 0, w, h, 36, thAlpha(m.theme.accent, "47")))
    g.appendChild(uiGradient("grad_h", 0, 0, 1150, h, ink))
    g.appendChild(uiRect(1150, 0, w - 1150 - 36, h, ink))
    g.appendChild(uiRound(w - 90, 0, 90, h, 36, ink))
    border = uiRing(0, 0, w, h, 36, 2, thAlpha(m.theme.accent, "59"))
    g.appendChild(border)
    art = ""
    if hero.kind = "discover"
        art = hmResolveArtwork(m.baseUrl, hero.item.coverUrl)
    else
        art = hmResolveArtwork(m.baseUrl, hero.item.imageUrl)
        if art = "" and hero.item.coverTiles.Count() > 0 then art = hmResolveArtwork(m.baseUrl, hero.item.coverTiles[0])
    end if
    artNode = uiArt(art, 32, 30, 156, 156, 24, m.theme.panel_solid)
    g.appendChild(artNode.group)
    badgeLab = uiLabel(muHeroBadge(hero), 220, 44, 1000, 26, 10.5, "extrabold", m.theme.accent_light, "left")
    g.appendChild(badgeLab)
    titleTxt = hero.item.title
    if hero.kind = "playlist" then titleTxt = hero.item.name
    title = uiLabel(titleTxt, 220, 74, 1250, 50, 21, "extrabold", m.theme.text_primary, "left")
    g.appendChild(title)
    subLab = uiLabel(muHeroSubtitle(hero), 220, 130, 1250, 32, 12.5, "regular", "0xFFFFFFB8", "left")
    g.appendChild(subLab)
    openW = 56 + 32 + 8 + uiTextWidth("Open", 12.5, "bold")
    openBg = uiRound(w - 32 - openW, 76, openW, 64, 32, m.theme.accent)
    g.appendChild(openBg)
    openIcon = uiIcon("play_arrow", w - 32 - openW + 28, 92, 32, m.theme.ink)
    g.appendChild(openIcon)
    openLab = uiLabel("Open", w - 32 - openW + 68, 92, openW - 84, 32, 12.5, "bold", m.theme.ink, "left")
    g.appendChild(openLab)
    focusRing = uiRing(0, 0, w, h, 36, 5, "0xFFFFFFFF")
    focusRing.visible = false
    g.appendChild(focusRing)
    return { group: g, border: focusRing, restRing: border, title: title, sub: subLab, openBg: openBg, openIcon: openIcon, openLabel: openLab, w: w, h: h }
end function

function buildTrackRowNode(item as object) as object
    ' MusicTrackRow: the row's background fills the content
    ' column (the .brs places this node at x=124); 48 dp
    ' art, title + subtitle, the duration, and the like
    ' heart as its own focus stop at the right edge.
    song = item.data
    w = 1796
    h = 132
    g = CreateObject("roSGNode", "Group")
    bgRect = uiRect(0, 0, w, h, "0x00000000")
    g.appendChild(bgRect)
    art = ""
    if song.albumId >= 0 then art = hmAlbumArtwork(m.baseUrl, song.albumId)
    artNode = uiArt(art, 32, 18, 96, 96, 16, m.theme.panel_solid)
    g.appendChild(artNode.group)
    title = uiLabel(song.title, 152, 30, 1050, 36, 15, "medium", m.theme.text_primary, "left")
    g.appendChild(title)
    subTxt = hmJoinParts([song.artistName, song.albumTitle], " · ")
    subLab = uiLabel(subTxt, 152, 68, 1050, 30, 12.5, "regular", m.theme.text_secondary, "left")
    g.appendChild(subLab)
    durLab = uiLabel(muFormatDuration(song.duration), 1390, 51, 220, 30, 12, "regular", m.theme.text_secondary, "right")
    g.appendChild(durLab)
    liked = songLiked(song)
    heartBg = uiRound(1658, 42, 48, 48, 24, "0x00000000")
    g.appendChild(heartBg)
    heartName = "favorite_border"
    heartColor = m.theme.text_secondary
    if liked
        heartName = "favorite"
        heartColor = "0xF43F5EFF"
    end if
    heart = uiIcon(heartName, 1666, 50, 32, heartColor)
    ' likes are kept by song number, and this one is the friend's
    heart.visible = (vaultVisitId() = 0)
    heartBg.visible = heart.visible
    g.appendChild(heart)
    dots = invalid
    if vaultVisitId() = 0 then dots = uiDots(g, 1718, 42, m.theme.text_secondary)
    g.appendChild(uiRect(228, 130, 1536, 2, "0xFFFFFF14"))
    return { group: g, border: invalid, title: title, sub: subLab, dur: durLab, dots: dots, heart: heart, heartIcon: heart, heartBg: heartBg, heartBorder: invalid, bgRect: bgRect, liked: liked, w: w, h: h }
end function

function buildListRowNode(item as object) as object
    ' AlbumListRow / ArtistListRow: 56 dp art, title +
    ' meta, the right-side line and the chevron.
    w = 1796
    h = 152
    g = CreateObject("roSGNode", "Group")
    bgRect = uiRect(0, 0, w, h, "0x00000000")
    g.appendChild(bgRect)
    artNode = uiArt(item.art, 32, 20, 112, 112, 20, m.theme.panel_solid)
    g.appendChild(artNode.group)
    title = uiLabel(item.title, 168, 34, 1050, 36, 15, "semibold", m.theme.text_primary, "left")
    g.appendChild(title)
    subLab = uiLabel(item.subtitle, 168, 74, 1050, 32, 13, "regular", m.theme.text_secondary, "left")
    g.appendChild(subLab)
    rightColor = m.theme.text_secondary
    if item.rightHiRes then rightColor = m.theme.hi_res
    rightLab = uiLabel(item.rightText, 1390, 62, 300, 28, 11, "semibold", rightColor, "right")
    g.appendChild(rightLab)
    chevron = uiIcon("chevron_right", 1728, 58, 36, m.theme.text_secondary)
    g.appendChild(chevron)
    g.appendChild(uiRect(172, 150, 1592, 2, "0xFFFFFF14"))
    return { group: g, border: invalid, title: title, sub: subLab, right: rightLab, chevron: chevron, bgRect: bgRect, w: w, h: h }
end function

function buildPillNode(label as string, selected as boolean) as object
    ' The PlaylistFilterBar chip: the tab pill's shape at
    ' the measured label width.
    w = uiTextWidth(label, 12.5, "bold") + 56
    g = CreateObject("roSGNode", "Group")
    bg = uiRound(0, 0, w, 52, 26, "0x00000057")
    g.appendChild(bg)
    ring = uiRing(0, 0, w, 52, 26, 2, "0xFFFFFF24")
    g.appendChild(ring)
    lab = uiLabel(label, 0, 10, w, 32, 12.5, "bold", "0xFFFFFFFF", "center")
    g.appendChild(lab)
    node = { group: g, bg: bg, ring: ring, label: lab, w: w, h: 52 }
    msSetPill(node, false, selected)
    return node
end function

function buildLoadMoreNode(label as string) as object
    ' LoadMorePill: a full-width outlined pill, 13 sp
    ' Medium secondary words at rest.
    w = 1732
    g = CreateObject("roSGNode", "Group")
    bg = uiRound(0, 0, w, 76, 38, "0x00000000")
    g.appendChild(bg)
    ring = uiRing(0, 0, w, 76, 38, 2, m.theme.line_strong)
    g.appendChild(ring)
    lab = uiLabel(label, 0, 22, w, 32, 13, "medium", m.theme.text_secondary, "center")
    g.appendChild(lab)
    return { group: g, bg: bg, ring: ring, label: lab, w: w, h: 76 }
end function

function buildShortcutNode(item as object, w as integer) as object
    ' A playlists-hub shortcut: one of up to four equal
    ' pills (54 dp tall) — art flush left, name + count.
    g = CreateObject("roSGNode", "Group")
    g.scaleRotateCenter = [w / 2, 54]
    g.opacity = 0.99
    bgColor = "0xFFFFFF0F"
    ringColor = "0xFFFFFF17"
    if item.DoesExist("liked") and item.liked
        bgColor = thAlpha(m.theme.accent, "2E")
        ringColor = thAlpha(m.theme.accent, "59")
    end if
    bg = uiRound(0, 0, w, 108, 24, bgColor)
    g.appendChild(bg)
    ring = uiRing(0, 0, w, 108, 24, 2, ringColor)
    g.appendChild(ring)
    if item.tiles.Count() >= 4
        ' the 2x2 mosaic rides in a MaskGroup on the
        ' 108x108 r24 mask (the uiArt idiom, applied to the
        ' four posters as one group) so its corners round
        ' with the pill's left edge instead of poking past
        ' it as bare squares — Android clips the mosaic box
        ' with RoundedCornerShape(topStart 12 dp,
        ' bottomStart 12 dp); the mask rounds all four
        ' corners, as the single-art path below already does
        mg = CreateObject("roSGNode", "MaskGroup")
        mg.maskUri = "pkg:/images/ui/mask_108x108_r24.png"
        mg.maskSize = [uiMaskDim(108), uiMaskDim(108)]
        mg.opacity = 0.99
        for i = 0 to 3
            tile = CreateObject("roSGNode", "Poster")
            tile.width = 54
            tile.height = 54
            tile.loadDisplayMode = "scaleToZoom"
            tile.translation = [(i mod 2) * 54, (i \ 2) * 54]
            rkArt(tile, item.tiles[i])
            mg.appendChild(tile)
        end for
        g.appendChild(mg)
    else
        artNode = uiArt(item.art, 0, 0, 108, 108, 24, m.theme.panel_solid)
        g.appendChild(artNode.group)
    end if
    title = uiLabel(item.title, 128, 26, w - 148, 32, 13, "bold", m.theme.text_primary, "left")
    g.appendChild(title)
    subLab = uiLabel(item.subtitle, 128, 62, w - 148, 28, 11, "regular", m.theme.text_secondary, "left")
    g.appendChild(subLab)
    border = uiRing(0, 0, w, 108, 24, 5, "0xFFFFFFFF")
    border.visible = false
    g.appendChild(border)
    return { group: g, border: border, restRing: ring, bg: bg, title: title, sub: subLab, w: w, h: 108 }
end function

' ------------------------------------------------------------ row assembly

sub rebuildAll()
    buildTabs()
    buildUtility()
    rebuildRows()
end sub

sub rebuildRows()
    ' the same line drawn again (a heart, more of the list, another order)
    ' keeps the place in it
    was = invalid
    if m.rowsTab = m.tab and m.rowIdx < m.rows.Count() then was = { kind: m.rows[m.rowIdx].kind, at: m.rows[m.rowIdx].focusIdx }
    m.rowsTab = m.tab
    while m.rowsGroup.getChildCount() > 0
        m.rowsGroup.removeChildIndex(0)
    end while
    m.rows = []
    if m.tab = "foryou" then buildForYouRows()
    if m.tab = "albums" then buildAlbumsRows()
    if m.tab = "artists" then buildArtistsRows()
    if m.tab = "songs" then buildSongsRows()
    if m.tab = "playlists" then buildPlaylistsRows()
    if m.tab = "genres" then buildGenreRows()
    if m.tab = "folders" then buildFolderRows()
    if m.tab = "shelf" then buildShelfRows()
    paintWait()
    ' lay out across the full-bleed frame: each row builder
    ' places its content at the Android edge; tops accumulate
    ' with the row's own gap
    y = 0
    for each row in m.rows
        row.top = y
        row.group.translation = [0, y]
        m.rowsGroup.appendChild(row.group)
        gap = 12
        if row.DoesExist("gapAfter") then gap = row.gapAfter
        y = y + row.height + gap
    end for
    if m.rowIdx >= m.rows.Count() then m.rowIdx = m.rows.Count() - 1
    if m.rowIdx < 0 then m.rowIdx = 0
    ' skip non-focusable rows (empty labels) when landing
    if m.rows.Count() > 0 and not m.rows[m.rowIdx].focusable
        for i = 0 to m.rows.Count() - 1
            if m.rows[i].focusable
                m.rowIdx = i
                exit for
            end if
        end for
    end if
    if was <> invalid and m.rowIdx < m.rows.Count()
        row = m.rows[m.rowIdx]
        if row.kind = was.kind and (was.kind = "track" or was.kind = "head" or was.kind = "grid" or was.kind = "chips")
            row.focusIdx = was.at
            if row.focusIdx > rowMaxFocus(row) then row.focusIdx = rowMaxFocus(row)
        end if
    end if
    applyRowFocus(invalid)
    applyDim()
end sub

function newRowGroup() as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, 0]
    return g
end function

sub addRailRow(title as string, actionLabel as string, actionId as string, items as object, cardW as integer)
    ' A MediaRail: the 17 sp Bold header at the rail edge
    ' (its action is a plain accent-light text button),
    ' then the cards in a horizontally scrolling inner
    ' group, 16 dp apart.
    if items.Count() = 0 then return
    g = newRowGroup()
    inner = CreateObject("roSGNode", "Group")
    inner.translation = [172, 96]
    g.appendChild(inner)
    if title <> ""
        titleLab = uiLabel(title, 172, 16, 1200, 44, 17, "bold", m.theme.text_primary, "left")
        g.appendChild(titleLab)
    end if
    actionNode = invalid
    if actionLabel <> ""
        aw = uiTextWidth(actionLabel, 13, "semibold") + 24
        ag = uiGroup(1888 - aw, 22)
        abg = uiRound(0, 0, aw, 40, 20, "0x00000000")
        ag.appendChild(abg)
        alab = uiLabel(actionLabel, 0, 5, aw, 30, 13, "semibold", m.theme.accent_light, "center")
        ag.appendChild(alab)
        g.appendChild(ag)
        actionNode = { group: ag, bg: abg, ring: invalid, label: alab, w: aw, h: 40 }
    end if
    nodes = []
    x = 0
    cardH = 0
    for each item in items
        node = invalid
        if item.kind = "station" or item.kind = "shuffle"
            node = buildStationCardNode(item)
        else
            node = buildSquareCard(item, cardW)
        end if
        node.group.translation = [x, 0]
        inner.appendChild(node.group)
        nodes.Push(node)
        x = x + node.w + 32
        if node.h > cardH then cardH = node.h
    end for
    row = {
        kind: "rail", height: 96 + cardH + 24, group: g, inner: inner,
        nodes: nodes, items: items, focusIdx: 0, top: 0, focusable: true,
        actionNode: actionNode, actionId: actionId, actionIdx: -1
    }
    if actionNode <> invalid then row.actionIdx = items.Count()
    m.rows.Push(row)
end sub

sub addShortcutsRow(items as object)
    ' The hub's shortcut row: up to four equal-weight pills
    ' across the content width (PlaylistsHubContent).
    if items.Count() = 0 then return
    g = newRowGroup()
    n = items.Count()
    gap = 20
    w = (1732 - (n - 1) * gap) \ n
    nodes = []
    x = 156
    for each item in items
        node = buildShortcutNode(item, w)
        node.group.translation = [x, 0]
        g.appendChild(node.group)
        nodes.Push(node)
        x = x + w + gap
    end for
    m.rows.Push({
        kind: "rail", height: 108, group: g, inner: invalid,
        nodes: nodes, items: items, focusIdx: 0, top: 0, focusable: true,
        actionNode: invalid, actionId: "", actionIdx: -1, gapAfter: 20
    })
end sub

sub addGridRows(items as object, cols as integer, cardW as integer, gapX as integer, gapAfter as integer)
    i = 0
    while i < items.Count()
        g = newRowGroup()
        nodes = []
        rowItems = []
        x = 156
        cardH = 0
        for c = 0 to cols - 1
            if i + c < items.Count()
                item = items[i + c]
                if item.kind = "genre"
                    node = buildGenreTile(item, cardW)
                else
                    node = buildSquareCard(item, cardW)
                end if
                node.group.translation = [x, 0]
                g.appendChild(node.group)
                nodes.Push(node)
                rowItems.Push(item)
                x = x + cardW + gapX
                cardH = node.h
            end if
        end for
        m.rows.Push({
            kind: "grid", height: cardH, group: g, inner: invalid,
            nodes: nodes, items: rowItems, focusIdx: 0, top: 0, focusable: true,
            actionNode: invalid, actionId: "", actionIdx: -1, gapAfter: gapAfter
        })
        i = i + cols
    end while
end sub

sub addListRows(items as object)
    for each item in items
        g = newRowGroup()
        node = buildListRowNode(item)
        node.group.translation = [124, 0]
        g.appendChild(node.group)
        m.rows.Push({
            kind: "list", height: 152, group: g, inner: invalid,
            nodes: [node], items: [item], focusIdx: 0, top: 0, focusable: true,
            actionNode: invalid, actionId: "", actionIdx: -1
        })
    end for
end sub

sub addTrackRows(songs as object)
    for each song in songs
        item = { kind: "song", data: song }
        g = newRowGroup()
        node = buildTrackRowNode(item)
        node.group.translation = [124, 0]
        g.appendChild(node.group)
        m.rows.Push({
            kind: "track", height: 132, group: g, inner: invalid,
            nodes: [node], items: [item], focusIdx: 0, top: 0, focusable: true,
            actionNode: invalid, actionId: "", actionIdx: -1
        })
    end for
end sub

sub addLoadMoreRow(label as string, tabId as string)
    g = newRowGroup()
    node = buildLoadMoreNode(label)
    node.group.translation = [156, 4]
    g.appendChild(node.group)
    m.rows.Push({
        kind: "loadmore", height: 84, group: g, inner: invalid,
        nodes: [node], items: [{ kind: "loadmore", tab: tabId }], focusIdx: 0, top: 0, focusable: true,
        actionNode: invalid, actionId: "", actionIdx: -1
    })
end sub

sub addEmptyRow(text as string)
    g = newRowGroup()
    lab = uiLabel(text, 156, 8, 1700, 40, 15, "medium", m.theme.text_secondary, "left")
    g.appendChild(lab)
    m.rows.Push({
        kind: "empty", height: 56, group: g, inner: invalid,
        nodes: [], items: [], focusIdx: 0, top: 0, focusable: false,
        actionNode: invalid, actionId: "", actionIdx: -1
    })
end sub

' ------------------------------------------------------------ the tabs' rows

sub buildForYouRows()
    ' the settled set present right now
    settledIds = []
    recentItems = []
    deduped = muDedupRecent(m.recentTracks)
    if deduped.Count() > 0
        for each t in deduped
            parts = []
            if t.artist <> "" then parts.Push(t.artist)
            if t.album <> "" then parts.Push(t.album)
            recentItems.Push({ kind: "recentTrack", data: t, title: t.title, subtitle: hmJoinParts(parts, " · "), art: hmResolveArtwork(m.baseUrl, t.imageUrl), badge: "", tiles: [] })
        end for
    else if m.continueTracks.Count() > 0
        for each r in hmTake(m.continueTracks, 18)
            ttl = "Track #" + r.itemId
            subTxt = ""
            if r.meta <> invalid
                if r.meta.title <> "" then ttl = r.meta.title
                subTxt = r.meta.subtitle
            end if
            art = ""
            if r.meta <> invalid then art = hmResolveArtwork(m.baseUrl, r.meta.artwork)
            recentItems.Push({ kind: "continueTrack", data: r, title: ttl, subtitle: subTxt, art: art, badge: "", tiles: [] })
        end for
    end if
    if recentItems.Count() > 0 then settledIds.Push("recent")
    topAlbumItems = []
    if m.stats30 <> invalid
        for each sa in hmTake(m.stats30.topAlbums, 18)
            parts = []
            if sa.artist <> "" then parts.Push(sa.artist)
            if sa.playCount > 0 then parts.Push(iplIntStr(sa.playCount) + " plays")
            topAlbumItems.Push({ kind: "statAlbum", data: sa, title: sa.name, subtitle: hmJoinParts(parts, " · "), art: hmResolveArtwork(m.baseUrl, sa.imageUrl), badge: "", tiles: [] })
        end for
    end if
    if topAlbumItems.Count() > 0 then settledIds.Push("top-albums")
    topTrackItems = []
    if m.stats30 <> invalid
        for each st in hmTake(m.stats30.topTracks, 20)
            ' Heavy Rotation's subtitle (MusicScreens'
            ' topTracksRows): the artist and the play
            ' count — no album
            parts = []
            if hmTrim(st.artist) <> "" then parts.Push(st.artist)
            if st.playCount > 0 then parts.Push(iplIntStr(st.playCount) + " plays")
            topTrackItems.Push({ kind: "statTrack", data: st, title: st.name, subtitle: hmJoinParts(parts, " · "), art: hmResolveArtwork(m.baseUrl, st.imageUrl), badge: "", tiles: [] })
        end for
    end if
    if topTrackItems.Count() > 0 then settledIds.Push("top-tracks")
    allTimeItems = []
    if m.statsAll <> invalid and m.stats30 <> invalid
        for each sa in muAllTimeAlbums(m.statsAll, m.stats30.topAlbums)
            parts = []
            if sa.artist <> "" then parts.Push(sa.artist)
            if sa.playCount > 0 then parts.Push(iplIntStr(sa.playCount) + " plays")
            allTimeItems.Push({ kind: "statAlbum", data: sa, title: sa.name, subtitle: hmJoinParts(parts, " · "), art: hmResolveArtwork(m.baseUrl, sa.imageUrl), badge: "", tiles: [] })
        end for
    end if
    if allTimeItems.Count() > 0 then settledIds.Push("all-time")
    visible = {}
    for each id in muSettledVisible(m.settledHeld, settledIds)
        visible[id] = true
    end for
    for each piece in muMusicOrderedPieces(m.pageRows)
        if piece = "recent"
            if visible.DoesExist("recent") then addRailRow("Recently Played", "", "", recentItems, 296)
        else if piece = "stations"
            items = []
            items.Push({ kind: "shuffle", data: invalid, title: "", subtitle: "", art: "", badge: "", tiles: [], card: { badge: "LIBRARY RADIO", headline: "Library Shuffle", subtitle: "Endless mix from your collection", tiles: muLibraryShuffleTiles(m.albums, m.baseUrl) } })
            for each ch in hmTake(m.channels, 12)
                items.Push({ kind: "station", data: ch, title: "", subtitle: "", art: "", badge: "", tiles: [], card: muStationCard(ch, m.baseUrl) })
            end for
            addRailRow("Stations & Artist Mixes", "", "", items, 296)
        else if piece = "discovery"
            items = []
            for each d in hmTake(m.discover, 24)
                items.Push(discoverCardItem(d))
            end for
            act = ""
            if m.discover.Count() > 0 then act = "All " + iplIntStr(m.discover.Count())
            addRailRow("Made for You · SoulSync Discovery", act, "gotoPlaylists", items, 296)
        else if piece = "top-tracks"
            if visible.DoesExist("top-tracks") then addRailRow("Heavy Rotation · Last 30 Days", "", "", topTrackItems, 296)
        else if piece = "recent-albums"
            items = []
            for each a in hmTake(m.albums, 18)
                items.Push(albumCardItem(a))
            end for
            addRailRow("Recently Added Albums", "All albums", "gotoAlbums", items, 296)
        else if piece = "more-by"
            for each rail in m.moreByRails
                items = []
                for each a in rail.albums
                    items.Push(albumCardItem(a))
                end for
                addRailRow("More by " + rail.name, "", "", items, 296)
            end for
        else if piece = "albums-like"
            if m.albumsLike.Count() > 0
                items = []
                for each a in m.albumsLike
                    items.Push(albumCardItem(a))
                end for
                addRailRow("Albums Like " + m.albumsLikeName, "", "", items, 296)
            end if
        else if piece = "playlists"
            items = []
            for each p in hmTake(m.playlists.all, 14)
                items.Push(playlistCardItem(p))
            end for
            addRailRow("Your Playlists", "", "", items, 296)
        else if piece = "top-albums"
            if visible.DoesExist("top-albums") then addRailRow("Most Played Last Month", "", "", topAlbumItems, 296)
        else if piece = "all-time"
            if visible.DoesExist("all-time") then addRailRow("Most Played · All Time", "", "", allTimeItems, 296)
        end if
    end for
    ' the unarranged rows: genre rails, then the era rail
    for each rail in m.genreRails
        items = []
        for each a in rail.albums
            items.Push(albumCardItem(a))
        end for
        addRailRow("More in " + rail.genre, "See all", "genre:" + rail.genre, items, 296)
    end for
    era = muEraRail(m.albums)
    if era <> invalid
        items = []
        for each a in era.albums
            items.Push(albumCardItem(a))
        end for
        addRailRow(era.title, "", "", items, 296)
    end if
end sub

sub buildAlbumsRows()
    if m.albums.Count() = 0
        if m.albumsLoaded then addEmptyRow("No albums found.")
        return
    end if
    if m.gridViewAlbums
        items = []
        for each a in m.albums
            items.Push(albumCardItem(a))
        end for
        cols = muGridCols(866, 176, 14)
        addGridRows(items, cols, muGridCellW(1732, cols, 28), 28, 36)
    else
        items = []
        for each a in m.albums
            badge = incompleteBadge(a)
            rt = badge
            hi = badge <> ""
            if not hi and a.trackCount > 0 then rt = muPlural(a.trackCount, "track")
            items.Push({ kind: "album", data: a, title: a.title, subtitle: hmJoinParts([a.artistName], " · "), art: muAlbumCoverUrl(m.baseUrl, a), badge: badge, tiles: [], rightText: rt, rightHiRes: hi })
        end for
        addListRows(items)
    end if
    if m.albumsHasMore then addLoadMoreRow("Load more albums", "albums")
end sub

sub buildArtistsRows()
    if m.artists.Count() = 0
        if m.artistsLoaded then addEmptyRow("No artists found.")
        return
    end if
    if m.gridViewArtists
        items = []
        for each a in m.artists
            items.Push(artistCardItem(a))
        end for
        cols = muGridCols(866, 144, 14)
        addGridRows(items, cols, muGridCellW(1732, cols, 28), 28, 36)
    else
        items = []
        for each a in m.artists
            subTxt = muFormatArtistMeta(a.albumCount, a.trackCount)
            if a.genres.Count() > 0 then subTxt = subTxt + " · " + a.genres[0]
            items.Push({ kind: "artist", data: a, title: a.name, subtitle: subTxt, art: hmResolveArtwork(m.baseUrl, artistImg(a)), badge: "", tiles: [], rightText: "", rightHiRes: false })
        end for
        addListRows(items)
    end if
    if m.artistsHasMore then addLoadMoreRow("Load more artists", "artists")
end sub

function artistImg(a as object) as string
    if a.imageUrl <> "" then return a.imageUrl
    return a.remoteImageUrl
end function

sub buildSongsRows()
    if m.songs.Count() = 0
        if m.songsLoaded then addEmptyRow("No tracks found.")
        return
    end if
    addTrackRows(m.songs)
    if m.songsHasMore then addLoadMoreRow("Load more tracks", "songs")
end sub

sub buildPlaylistsRows()
    groups = muGroupDiscover(m.discover)
    ' by what they are, not by the list the server had them
    ' in, and in the order you gave them (poShelves)
    yours = m.playlists.yours
    mirrored = m.playlists.mirrored
    if m.plFilter <> "all"
        chips = muFilterChips(groups, yours, mirrored)
        addChipsRow(chips)
        items = muFilterItems(m.plFilter, groups, yours, mirrored)
        cards = []
        for each e in items
            if e.kind = "discover"
                cards.Push(discoverCardItem(e.item))
            else
                cards.Push(playlistCardItem(e.item))
            end if
        end for
        cols = muGridCols(866, 128, 12)
        addGridRows(cards, cols, muGridCellW(1732, cols, 24), 24, 32)
        return
    end if
    hero = muHeroPick(m.discover, yours)
    if hero <> invalid
        g = newRowGroup()
        item = { kind: "hero", hero: hero }
        node = buildHeroNode(item)
        node.group.translation = [156, 0]
        g.appendChild(node.group)
        m.rows.Push({
            kind: "hero", height: 216, group: g, inner: invalid,
            nodes: [node], items: [item], focusIdx: 0, top: 0, focusable: true,
            actionNode: invalid, actionId: "", actionIdx: -1, gapAfter: 20
        })
    end if
    shortcuts = []
    for each p in m.playlists.all
        shortcuts.Push(p)
        if shortcuts.Count() >= 4 then exit for
    end for
    if shortcuts.Count() > 0
        items = []
        for each p in shortcuts
            items.Push(playlistCardItem(p))
        end for
        addShortcutsRow(items)
    end if
    chips = muFilterChips(groups, yours, mirrored)
    if chips.Count() > 2 then addChipsRow(chips)
    for each gr in groups
        if gr.section <> "listenbrainz" then addDiscoverRail(gr)
    end for
    if yours.Count() > 0
        items = []
        for each p in yours
            items.Push(playlistCardItem(p))
        end for
        act = ""
        actId = ""
        if yours.Count() > 6
            act = "See all (" + iplIntStr(yours.Count()) + ")"
            actId = "filter:yours"
        end if
        addRailRow("Your Playlists", act, actId, items, 256)
    end if
    if mirrored.Count() > 0
        items = []
        for each p in hmTake(mirrored, 24)
            items.Push(playlistCardItem(p))
        end for
        act = ""
        actId = ""
        if mirrored.Count() > 6
            act = "See all (" + iplIntStr(mirrored.Count()) + ")"
            actId = "filter:mirrored"
        end if
        addRailRow("Mirrored Playlists", act, actId, items, 256)
    end if
    ' another service's own picks come last
    for each gr in groups
        if gr.section = "listenbrainz" then addDiscoverRail(gr)
    end for
end sub

sub addDiscoverRail(gr as object)
    if gr.items.Count() = 0 then return
    items = []
    for each d in gr.items
        items.Push(discoverCardItem(d))
    end for
    act = ""
    actId = ""
    if gr.items.Count() > 6
        act = "See all (" + iplIntStr(gr.items.Count()) + ")"
        actId = "filter:disc:" + gr.label
    end if
    addRailRow(gr.label, act, actId, items, 256)
end sub

sub addChipsRow(chips as object)
    g = newRowGroup()
    nodes = []
    items = []
    x = 156
    for each chip in chips
        node = buildPillNode(chip.label, chip.id = m.plFilter)
        node.group.translation = [x, 4]
        g.appendChild(node.group)
        nodes.Push(node)
        items.Push({ kind: "chip", data: chip })
        x = x + node.w + 16
    end for
    m.rows.Push({
        kind: "chips", height: 60, group: g, inner: invalid,
        nodes: nodes, items: items, focusIdx: 0, top: 0, focusable: true,
        actionNode: invalid, actionId: "", actionIdx: -1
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
    winH = 1080 - m.rowsClip.translation[1]
    bottom = row.top + row.height
    ' with the heading over it
    lead = m.rowIdx
    while lead > 0 and not m.rows[lead - 1].focusable
        lead = lead - 1
    end while
    top = m.rows[lead].top
    if top - m.rowsScrollY < 0
        m.rowsScrollY = top
    else if bottom - m.rowsScrollY > winH
        m.rowsScrollY = bottom - winH
    end if
    if m.rowsScrollY < 0 then m.rowsScrollY = 0
    m.rowsGroup.translation = [0, -m.rowsScrollY]
    ' horizontal scroll inside a rail: keep the focused
    ' card in the window (cards start at the rail edge and
    ' the window runs to the frame's right padding)
    if row.inner <> invalid and row.focusIdx < row.nodes.Count()
        node = row.nodes[row.focusIdx]
        x = node.group.translation[0]
        w = node.w
        shift = 0
        if row.inner.translation <> invalid then shift = 172 - row.inner.translation[0]
        if x - shift < 0
            shift = x
        else if x + w - shift > 1700
            shift = x + w - 1700
        end if
        row.inner.translation = [172 - shift, 96]
    end if
end sub

sub msStyleHeart(node as object, mode as integer)
    ' mode 0 rest, 1 the row itself is lit, 2 the heart
    ' stop is focused (the row tints, the heart goes white)
    if node.heartBg <> invalid
        if mode = 2
            uiTint(node.heartBg, "0xFFFFFFFF")
        else
            uiTint(node.heartBg, "0x00000000")
        end if
    end if
    if node.heartIcon <> invalid
        if mode = 0
            if node.liked
                node.heartIcon.uri = "pkg:/images/icons/favorite.png"
                uiTint(node.heartIcon, "0xF43F5EFF")
            else
                node.heartIcon.uri = "pkg:/images/icons/favorite_border.png"
                uiTint(node.heartIcon, m.theme.text_secondary)
            end if
        else
            if node.liked
                node.heartIcon.uri = "pkg:/images/icons/favorite.png"
            else
                node.heartIcon.uri = "pkg:/images/icons/favorite_border.png"
            end if
            uiTint(node.heartIcon, m.theme.ink)
        end if
    end if
end sub

sub styleRowFocus(row as object, focused as boolean)
    if row.kind = "track"
        node = row.nodes[0]
        uiDotsStyle(node.dots, focused and row.focusIdx = 0, focused and row.focusIdx = 2, m.theme.ink)
        if focused and row.focusIdx > 0
            node.bgRect.color = "0xFFFFFF1A"
            node.title.color = m.theme.text_primary
            node.sub.color = m.theme.text_secondary
            node.dur.color = m.theme.text_secondary
            if row.focusIdx = 1 then msStyleHeart(node, 2) else msStyleHeart(node, 0)
        else if focused
            node.bgRect.color = "0xFFFFFFFF"
            node.title.color = m.theme.ink
            node.sub.color = m.theme.ink
            node.dur.color = m.theme.ink
            msStyleHeart(node, 1)
        else
            node.bgRect.color = "0x00000000"
            node.title.color = m.theme.text_primary
            node.sub.color = m.theme.text_secondary
            node.dur.color = m.theme.text_secondary
            msStyleHeart(node, 0)
        end if
        return
    end if
    if row.kind = "list"
        node = row.nodes[0]
        if focused
            node.bgRect.color = "0xFFFFFFFF"
            node.title.color = m.theme.ink
            node.sub.color = m.theme.ink
            node.right.color = m.theme.ink
            uiTint(node.chevron, m.theme.ink)
            if node.DoesExist("icon") then uiTint(node.icon, m.theme.ink)
        else
            node.bgRect.color = "0x00000000"
            node.title.color = m.theme.text_primary
            node.sub.color = m.theme.text_secondary
            if row.items[0].rightHiRes
                node.right.color = m.theme.hi_res
            else
                node.right.color = m.theme.text_secondary
            end if
            uiTint(node.chevron, m.theme.text_secondary)
            if node.DoesExist("icon") then uiTint(node.icon, m.theme.accent_light)
        end if
        return
    end if
    if row.kind = "head"
        for i = 0 to row.nodes.Count() - 1
            styleMiniPill(row.nodes[i], focused and row.focusIdx = i)
        end for
        return
    end if
    if row.kind = "hero"
        node = row.nodes[0]
        if node.border <> invalid then node.border.visible = focused
        if node.openBg <> invalid
            if focused
                uiTint(node.openBg, "0xFFFFFFFF")
            else
                uiTint(node.openBg, m.theme.accent)
            end if
        end if
        if focused
            node.group.scale = [1.02, 1.02]
        else
            node.group.scale = [1.0, 1.0]
        end if
        return
    end if
    for i = 0 to row.nodes.Count() - 1
        node = row.nodes[i]
        on = focused and row.focusIdx = i
        if node.DoesExist("border") and node.border <> invalid then node.border.visible = on
        if on
            node.group.scale = [1.06, 1.06]
        else
            node.group.scale = [1.0, 1.0]
        end if
        if row.kind = "chips" and node.bg <> invalid
            chip = row.items[i].data
            msSetPill(node, on, chip.id = m.plFilter)
        end if
        if row.kind = "loadmore" and node.bg <> invalid
            if on
                uiTint(node.bg, "0xFFFFFFFF")
                uiTint(node.ring, m.theme.accent_light)
                node.label.color = m.theme.ink
            else
                uiTint(node.bg, "0x00000000")
                uiTint(node.ring, m.theme.line_strong)
                node.label.color = m.theme.text_secondary
            end if
        end if
    end for
    if row.actionNode <> invalid
        on = focused and row.focusIdx = row.actionIdx
        if on
            uiTint(row.actionNode.bg, "0xFFFFFFFF")
            row.actionNode.label.color = m.theme.ink
        else
            uiTint(row.actionNode.bg, "0x00000000")
            row.actionNode.label.color = m.theme.accent_light
        end if
    end if
end sub

function rowMaxFocus(row as object) as integer
    n = row.items.Count() - 1
    ' a friend's song has no heart to step onto
    if row.kind = "track"
        if vaultVisitId() > 0 then return 0
        return 2
    end if
    if row.actionIdx > n then n = row.actionIdx
    return n
end function

function onKeyEvent(key as string, press as boolean) as boolean
    rkPageKey(key, press)
    if not press then return false
    if key = "back" and m.tab = "folders" and m.focusZone <> "tabs" and folderBack() then return true
    ' SettledRows: the first key press on the page freezes
    ' the late rows at the set present right now
    if m.settledHeld = invalid and m.tab = "foryou"
        ids = []
        ' recompute the present settled ids from the data
        if m.recentTracks.Count() > 0 or m.continueTracks.Count() > 0 then ids.Push("recent")
        if m.stats30 <> invalid and m.stats30.topAlbums.Count() > 0 then ids.Push("top-albums")
        if m.stats30 <> invalid and m.stats30.topTracks.Count() > 0 then ids.Push("top-tracks")
        if m.statsAll <> invalid and m.stats30 <> invalid and muAllTimeAlbums(m.statsAll, m.stats30.topAlbums).Count() > 0 then ids.Push("all-time")
        m.settledHeld = muSettledHold(ids)
    end if
    if m.focusZone = "tabs"
        if key = "left" and m.tabIdx = 0 then return false
        if key = "left" or key = "right"
            d = 1
            if key = "left" then d = -1
            nt = m.tabIdx + d
            if nt < 0 then nt = 0
            if nt > tabDefs().Count() - 1 then nt = tabDefs().Count() - 1
            if nt <> m.tabIdx
                m.tabIdx = nt
                setTab(tabDefs()[nt].id, false)
                m.focusZone = "tabs"
                buildTabs()
            end if
            return true
        end if
        if key = "OK"
            setTab(tabDefs()[m.tabIdx].id, false)
            m.focusZone = "tabs"
            buildTabs()
            return true
        end if
        if key = "down"
            if m.utilItems.Count() > 0
                m.focusZone = "utility"
                m.utilIdx = 0
                buildTabs()
                styleUtility()
            else if m.rows.Count() > 0
                m.focusZone = "rows"
                buildTabs()
                applyRowFocus(invalid)
            end if
            return true
        end if
        if key = "left" then return false
        return false
    end if
    if m.focusZone = "utility"
        if key = "left" or key = "right"
            d = 1
            if key = "left" then d = -1
            ni = m.utilIdx + d
            if ni < 0 then return false
            if ni >= m.utilItems.Count() then ni = m.utilItems.Count() - 1
            m.utilIdx = ni
            styleUtility()
            return true
        end if
        if key = "up"
            m.focusZone = "tabs"
            styleUtility()
            buildTabs()
            return true
        end if
        if key = "down"
            if m.rows.Count() > 0
                m.focusZone = "rows"
                styleUtility()
                applyRowFocus(invalid)
            end if
            return true
        end if
        if key = "OK"
            onUtilityOK()
            return true
        end if
        return true
    end if
    ' rows zone
    if m.rows.Count() = 0 then return false
    row = m.rows[m.rowIdx]
    if key = "options"
        openMusicMenu(rowSpec(row))
        return true
    end if
    if key = "left"
        if row.focusIdx > 0
            prev = row
            row.focusIdx = row.focusIdx - 1
            applyRowFocus(prev)
            return true
        end if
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
        ' a page of one genre has nothing above its own buttons
        if m.shelf <> invalid then return true
        if m.utilItems.Count() > 0
            m.focusZone = "utility"
            applyRowFocus(row)
            styleUtility()
        else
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

' ------------------------------------------------------------ the menu

' made the first time a menu is opened
function ensureSheet() as object
    if m.sheet = invalid
        m.sheet = CreateObject("roSGNode", "MusicSheet")
        m.sheet.observeField("playRequest", "onSheetPlay")
        m.sheet.observeField("picked", "onSheetPicked")
        m.sheet.observeField("closed", "onSheetClosed")
        m.sheet.observeField("deviceRevoked", "onSheetRevoked")
        m.top.appendChild(m.sheet)
    end if
    m.sheet.themeData = m.theme
    m.sheet.baseUrl = m.baseUrl
    m.sheet.musicPlaying = m.top.musicPlaying
    return m.sheet
end function

sub onQueueSaid()
    if m.top.queueSaid <> "" then ensureSheet().callFunc("say", m.top.queueSaid)
end sub

sub openMusicMenu(spec as dynamic)
    if spec = invalid then return
    ensureSheet().callFunc("openMenu", spec)
end sub

sub onSheetClosed()
    m.top.setFocus(true)
end sub

sub onSheetPlay()
    m.top.playRequest = m.sheet.playRequest
end sub

sub onSheetRevoked()
    m.top.deviceRevoked = true
end sub

sub onSheetPicked()
    picked = m.sheet.picked
    id = picked.id
    if id = "shufflelocal" then shuffleLoaded()
    if id = "pin" or id = "unpin" then pinPlaylist(picked.spec, id = "pin")
    if id = "earlier" then movePlaylist(picked.spec, -1)
    if id = "later" then movePlaylist(picked.spec, 1)
end sub

' the song or the card a row's focus is on, or invalid
function rowSpec(row as object) as dynamic
    if row.focusIdx < 0 or row.focusIdx >= row.items.Count()
        if row.kind <> "track" then return invalid
    end if
    if row.kind = "track"
        p = muSongPlayable(m.baseUrl, row.items[0].data)
        return { kind: "song", id: p.itemId, title: p.title, subtitle: p.subtitle, playable: p }
    end if
    item = row.items[row.focusIdx]
    spec = rdCardSpec(item)
    if spec <> invalid and item.kind = "playlist" then spec.rows = poMenuRows(item.data, poListOf(m.playlists, item.data.idStr))
    return spec
end function

' ------------------------------------------------------------ your own order
'
' a playlist moves on the page at once and is saved behind it. when that
' fails the page shows the server's order again and says so.

sub pinPlaylist(spec as object, pinned as boolean)
    p = poFind(m.playlists.all, spec.id)
    if p = invalid then return
    m.pinSaves[p.idStr] = { name: p.name, pinned: pinned }
    poPin(m.playlists.all, p.idStr, pinned)
    m.playlists = poShelves(m.playlists.all)
    rebuildKeepingCard()
    fireApi("pin:" + p.idStr, "post", poPinPath(p.idStr), poPinBody(pinned))
end sub

sub onPinned(idStr as string, outcome as string, data as dynamic)
    saved = m.pinSaves[idStr]
    if saved = invalid then return
    m.pinSaves.Delete(idStr)
    ok = (outcome = "success")
    ensureSheet().callFunc("say", poPinWords(saved.name, saved.pinned, ok))
    ' where it stands now is the server's to say: it kept its place
    refreshPlaylists()
end sub

sub movePlaylist(spec as object, dir as integer)
    ids = poStepped(poListOf(m.playlists, spec.id), spec.id, dir)
    if ids = invalid then return
    poPlace(m.playlists.all, ids)
    m.playlists = poShelves(m.playlists.all)
    rebuildKeepingCard()
    ' one at a time, so an older order never lands last
    m.orderNext = ids
    saveOrder()
end sub

sub saveOrder()
    if m.orderSaving or m.orderNext = invalid then return
    m.orderSaving = true
    body = poOrderBody(m.orderNext)
    m.orderNext = invalid
    fireApi("plorder", "put", "/api/player/playlists/order", body)
end sub

sub onOrderSaved(outcome as string)
    m.orderSaving = false
    if outcome = "success"
        saveOrder()
        if m.orderStale and not m.orderSaving then refreshPlaylists()
        return
    end if
    m.orderNext = invalid
    ensureSheet().callFunc("say", "Couldn't save that order. Try again.")
    refreshPlaylists()
end sub

sub refreshPlaylists()
    m.orderStale = false
    if m.playlistsLoaded then fireApi("playlists", "get", "/api/player/playlists", "")
end sub

' the rows again, on the card that had the focus wherever it went
sub rebuildKeepingCard()
    kind = ""
    held = invalid
    inRail = false
    if m.focusZone = "rows" and m.rowIdx >= 0 and m.rowIdx < m.rows.Count()
        row = m.rows[m.rowIdx]
        if row.focusIdx >= 0 and row.focusIdx < row.items.Count() and row.items[row.focusIdx].kind = "playlist"
            kind = row.kind
            held = row.items[row.focusIdx].data.idStr
            inRail = row.inner <> invalid
        end if
    end if
    rebuildAll()
    if held = invalid then return
    for r = 0 to m.rows.Count() - 1
        row = m.rows[r]
        if row.kind = kind and (row.inner <> invalid) = inRail
            for i = 0 to row.items.Count() - 1
                if row.items[i].kind = "playlist" and row.items[i].data.idStr = held
                    was = m.rows[m.rowIdx]
                    styleRowFocus(was, false)
                    m.rowIdx = r
                    row.focusIdx = i
                    applyRowFocus(invalid)
                    return
                end if
            end for
        end if
    end for
end sub

' ------------------------------------------------------------ activation

sub onRowOK(row as object)
    if row.kind = "track"
        song = row.items[0].data
        if row.focusIdx = 1
            toggleLike(song)
            return
        end if
        if row.focusIdx = 2
            openMusicMenu(rowSpec(row))
            return
        end if
        ' play from this song to the end of the loaded list
        songs = m.songs
        if m.tab = "folders" then songs = m.folder.songs
        if m.shelf <> invalid then songs = m.shelf.songs
        idx = 0
        for i = 0 to songs.Count() - 1
            if songs[i].idStr = song.idStr then idx = i
        end for
        playables = []
        for i = idx to songs.Count() - 1
            playables.Push(muSongPlayable(m.baseUrl, songs[i]))
        end for
        playPlayables(playables)
        return
    end if
    if row.kind = "head"
        onShelfButton(row.items[row.focusIdx].id)
        return
    end if
    if row.kind = "loadmore"
        tabId = row.items[0].tab
        if left(tabId, 5) = "more:"
            showMore(mid(tabId, 6))
            return
        end if
        if tabId = "albums" then fireApi("albumsMore", "get", albumsPath(m.albumsPage + 1, m.albumsSortedBy, ""), "")
        if tabId = "artists" then fireApi("artistsMore", "get", artistsPath(m.artistsPage + 1, m.artistsSortedBy), "")
        if tabId = "songs" then fireApi("songsMore", "get", songsPath(m.songsPage + 1, m.songsSortedBy), "")
        return
    end if
    if row.kind = "chips"
        chip = row.items[row.focusIdx].data
        m.plFilter = chip.id
        m.rowIdx = 0
        rebuildRows()
        return
    end if
    if row.actionIdx >= 0 and row.focusIdx = row.actionIdx
        if row.actionId = "gotoAlbums" then setTab("albums", true)
        if row.actionId = "gotoPlaylists" then setTab("playlists", true)
        if left(row.actionId, 6) = "genre:"
            name = mid(row.actionId, 7)
            openShelf("genre", name, muShelfChannel(m.channels, name))
        end if
        if left(row.actionId, 7) = "filter:"
            m.plFilter = mid(row.actionId, 8)
            m.rowIdx = 0
            rebuildRows()
        end if
        return
    end if
    if row.focusIdx < 0 or row.focusIdx >= row.items.Count() then return
    item = row.items[row.focusIdx]
    activateItem(item, row)
end sub

sub activateItem(item as object, row as object)
    if item.kind = "album"
        a = item.data
        m.top.navigateRequest = { destination: "AlbumDetail", id: a.idStr, season: -1, episode: -1, highlightTrackId: -1, channelName: "", seedTitle: a.title, seedArtist: a.artistName, seedArt: muAlbumCoverUrl(m.baseUrl, a) }
    else if item.kind = "artist"
        a = item.data
        m.top.navigateRequest = { destination: "ArtistDetail", id: a.idStr, season: -1, episode: -1, highlightTrackId: -1, channelName: "", seedTitle: a.name, seedArtist: "", seedArt: hmResolveArtwork(m.baseUrl, artistImg(a)) }
    else if item.kind = "playlist"
        p = item.data
        ' a non-numeric playlist id does not navigate
        ' (Android's toIntOrNull gate)
        if hmIsIntText(p.idStr)
            m.top.navigateRequest = { destination: "PlaylistDetail", id: p.idStr, season: -1, episode: -1, highlightTrackId: -1, channelName: "", seedTitle: p.name, seedArtist: "", seedArt: "" }
        end if
    else if item.kind = "discover"
        d = item.data
        m.top.navigateRequest = { destination: "DiscoverPlaylistDetail", id: d.key, season: -1, episode: -1, highlightTrackId: -1, channelName: "", seedTitle: d.title, seedArtist: "", seedArt: "" }
    else if item.kind = "hero"
        hero = item.hero
        if hero.kind = "discover"
            activateItem({ kind: "discover", data: hero.item }, row)
        else
            activateItem({ kind: "playlist", data: hero.item }, row)
        end if
    else if item.kind = "recentTrack"
        t = item.data
        resolveAndPlay({ name: t.title, artist: t.artist }, "recent", t.artistDbIdStr, hmResolveArtwork(m.baseUrl, t.imageUrl))
    else if item.kind = "continueTrack"
        r = item.data
        ttl = "Track #" + r.itemId
        subTxt = ""
        art = ""
        parent = ""
        if r.meta <> invalid
            if r.meta.title <> "" then ttl = r.meta.title
            subTxt = r.meta.subtitle
            art = hmResolveArtwork(m.baseUrl, r.meta.artwork)
            parent = r.meta.parentId
        end if
        p = muPlayable(m.baseUrl, r.itemId, ttl, subTxt, art, parent, -1&)
        emitPlay(p, [])
    else if item.kind = "statAlbum"
        sa = item.data
        if sa.idStr <> ""
            m.top.navigateRequest = { destination: "AlbumDetail", id: sa.idStr, season: -1, episode: -1, highlightTrackId: -1, channelName: "", seedTitle: sa.name, seedArtist: sa.artist, seedArt: hmResolveArtwork(m.baseUrl, sa.imageUrl) }
        else if sa.artistIdStr <> ""
            m.top.navigateRequest = { destination: "ArtistDetail", id: sa.artistIdStr, season: -1, episode: -1, highlightTrackId: -1, channelName: "", seedTitle: sa.artist, seedArtist: "", seedArt: "" }
        end if
    else if item.kind = "statTrack"
        st = item.data
        if st.idStr <> ""
            ' play it with the rest of the rail queued after
            playables = []
            started = false
            for each t2 in hmTake(m.stats30.topTracks, 20)
                if t2.idStr = st.idStr then started = true
                if started and t2.idStr <> ""
                    playables.Push(muPlayable(m.baseUrl, t2.idStr, t2.name, t2.artist, hmResolveArtwork(m.baseUrl, t2.imageUrl), "", -1&))
                end if
            end for
            playPlayables(playables)
        else
            resolveAndPlay(st, "toptrack", "", hmResolveArtwork(m.baseUrl, st.imageUrl))
        end if
    else if item.kind = "station"
        shuffleChannel(item.data)
    else if item.kind = "genre"
        openShelf(item.shelf, item.data.name, item.data)
    else if item.kind = "folder"
        askFolder(item.data.path, true)
    else if item.kind = "shuffle"
        shuffleLibrary()
    end if
end sub
