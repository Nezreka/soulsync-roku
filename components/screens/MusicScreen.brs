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
' Study: docs/pages/music.md (+ playlists.md for the hub).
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
' DIVERGENCE: the track rows' ... context menu (play next /
' add to queue / add to playlist / ...) is its own subsystem
' and is not built; the like heart IS built, as the row's
' second focus stop, per TvTrackRowKeys.
' DIVERGENCE: no playback coordinator exists yet, so the
' rows' "now playing" active state never shows and the
' playlist queue buttons never appear (the rule is ported
' in musiclogic with the input marked false at the call
' site in MusicDetailScreen).
' DIVERGENCE: the page background's radial accent wash is a
' flat accent rect at the same 0.14 alpha (BrightScript has
' no gradient fill); tiles get the white focus ring without
' Android's scale/shadow (the standing treatment).
' DIVERGENCE: artist circles render as square posters (no
' circle mask primitive); the 350 ms enrichment delay is
' not reproduced (the enrichment fires as soon as the stats
' land — it never blocks the primary loads either way).

sub init()
    m.canvasRect = m.top.findNode("canvasRect")
    m.washRect = m.top.findNode("washRect")
    m.rowsClip = m.top.findNode("rowsClip")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.titleLabel = m.top.findNode("titleLabel")
    m.tabsGroup = m.top.findNode("tabsGroup")
    m.utilityGroup = m.top.findNode("utilityGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.clockLabel = m.top.findNode("clockLabel")
    m.theme = thDefaultTheme()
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
    ' rows / focus
    m.rows = []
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
    record = vaultLoad()
    if record = invalid
        m.top.deviceRevoked = true
        return
    end if
    m.baseUrl = record.last_working_base_url
    while right(m.baseUrl, 1) = "/"
        m.baseUrl = left(m.baseUrl, len(m.baseUrl) - 1)
    end while
    if m.top.startOnPlaylists
        m.tab = "playlists"
        m.tabIdx = 4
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
        if outcome = "success" and data <> invalid
            m.playlists = muParsePlaylists(data)
            m.playlistsLoaded = true
        end if
        finishLoad()
        if m.tab = "foryou" or m.tab = "playlists" then rebuildAll()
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
        if outcome = "success" and data <> invalid
            m.channels = muParseMusicChannels(data)
        end if
        if m.tab = "foryou" then rebuildRows()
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
    return [
        { id: "foryou", label: "For you" },
        { id: "artists", label: "Artists" },
        { id: "albums", label: "Albums" },
        { id: "songs", label: "Tracks" },
        { id: "playlists", label: "Playlists" }
    ]
end function

sub buildTabs()
    while m.tabsGroup.getChildCount() > 0
        m.tabsGroup.removeChildIndex(0)
    end while
    m.tabNodes = []
    defs = tabDefs()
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
    if m.tab = "foryou" then return
    x = 0
    ' count label (not a focus stop)
    countTxt = ""
    if m.tab = "albums" then countTxt = muCountLabel("albums", m.albums.Count(), m.albumsHasMore)
    if m.tab = "artists" then countTxt = muCountLabel("artists", m.artists.Count(), m.artistsHasMore)
    if m.tab = "songs" then countTxt = muCountLabel("songs", m.songs.Count(), m.songsHasMore)
    if m.tab = "playlists" then countTxt = muCountLabel("playlists", m.playlists.all.Count() + m.discover.Count(), false)
    if countTxt <> ""
        lab = CreateObject("roSGNode", "Label")
        lab.translation = [0, 4]
        lab.width = 300
        lab.height = 28
        lab.font = "font:SmallSystemFont"
        lab.color = m.theme.text_secondary
        lab.text = countTxt
        m.utilityGroup.appendChild(lab)
        x = len(countTxt) * 8 + 24
    end if
    ' sort pill (albums / artists / songs)
    sortKey = ""
    if m.tab = "albums" then sortKey = m.albumsSort
    if m.tab = "artists" then sortKey = m.artistsSort
    if m.tab = "songs" then sortKey = m.songsSort
    if sortKey <> ""
        options = muSortOptions(m.tab)
        label = muSortLabel(options, sortKey)
        addUtilPill("sort", label, x)
        x = x + len(label) * 11 + 42 + 12
    end if
    ' view toggle (albums / artists)
    if m.tab = "albums" or m.tab = "artists"
        grid = m.gridViewAlbums
        if m.tab = "artists" then grid = m.gridViewArtists
        label = "Grid"
        if not grid then label = "List"
        addUtilPill("view", label, x)
        x = x + len(label) * 11 + 42 + 12
    end if
    ' play / shuffle (songs)
    if m.tab = "songs"
        addUtilPill("play", "Play", x)
        x = x + len("Play") * 11 + 42 + 12
        addUtilPill("shuffle", "Shuffle", x)
        x = x + len("Shuffle") * 11 + 42 + 12
    end if
    m.utilityGroup.visible = true
    styleUtility()
end sub

sub addUtilPill(id as string, label as string, x as integer)
    w = len(label) * 11 + 42
    g = CreateObject("roSGNode", "Group")
    g.translation = [x, 0]
    bg = CreateObject("roSGNode", "Rectangle")
    bg.width = w
    bg.height = 36
    g.appendChild(bg)
    lab = CreateObject("roSGNode", "Label")
    lab.width = w
    lab.height = 36
    lab.horizAlign = "center"
    lab.vertAlign = "center"
    lab.font = "font:SmallBoldSystemFont"
    lab.text = label
    g.appendChild(lab)
    m.utilityGroup.appendChild(g)
    m.utilItems.Push({ id: id, label: label })
    m.utilNodes.Push({ group: g, bg: bg, label: lab })
end sub

sub styleUtility()
    for i = 0 to m.utilNodes.Count() - 1
        n = m.utilNodes[i]
        if m.focusZone = "utility" and m.utilIdx = i
            n.bg.color = "0xFFFFFFFF"
            n.label.color = m.theme.ink
        else
            n.bg.color = "0x00000057"
            n.label.color = "0xFFFFFFFF"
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
    else if id = "play"
        playPlayables(muSongsPlayables(m.baseUrl, m.songs))
    else if id = "shuffle"
        playPlayables(muShuffle(muSongsPlayables(m.baseUrl, m.songs), shuffleSeed()))
    end if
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
    if art = "" and p.coverTiles.Count() > 0 then art = hmResolveArtwork(m.baseUrl, p.coverTiles[0])
    return {
        kind: "playlist", data: p, title: p.name,
        subtitle: muPlaylistCardSubtitle(p), art: art, badge: "", tiles: []
    }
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

function buildSquareCard(item as object, w as integer) as object
    ' SquareMediaCard / AlbumGridTile / ArtistCircleTile:
    ' square art, title under it, subtitle under that, the
    ' incomplete badge on the art's top-right corner.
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
    badgeNode = invalid
    if item.badge <> ""
        badgeNode = CreateObject("roSGNode", "Group")
        badgeNode.translation = [w - 64, 8]
        bb = CreateObject("roSGNode", "Rectangle")
        bb.width = 56
        bb.height = 26
        bb.color = "0x000000B3"
        badgeNode.appendChild(bb)
        bl = CreateObject("roSGNode", "Label")
        bl.width = 56
        bl.height = 26
        bl.horizAlign = "center"
        bl.vertAlign = "center"
        bl.font = "font:SmallestBoldSystemFont"
        bl.color = m.theme.hi_res
        bl.text = item.badge
        badgeNode.appendChild(bl)
        g.appendChild(badgeNode)
    end if
    border = buildMusicBorder(w, w, "0xFFFFFFEB", 3)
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

function buildStationCardNode(item as object) as object
    ' ArtistMixCard: a 268x116dp wide card — mosaic left,
    ' badge + headline + subtitle right, over the first
    ' tile's art at low opacity.
    card = item.card
    w = 402
    h = 174
    g = CreateObject("roSGNode", "Group")
    bgRect = CreateObject("roSGNode", "Rectangle")
    bgRect.width = w
    bgRect.height = h
    bgRect.color = "0x131726FF"
    g.appendChild(bgRect)
    if card.tiles.Count() > 0
        glow = CreateObject("roSGNode", "Poster")
        glow.width = w
        glow.height = h
        glow.loadDisplayMode = "scaleToFit"
        glow.opacity = 0.3
        rkArt(glow, card.tiles[0])
        g.appendChild(glow)
    end if
    ' mosaic: 2x2 when 4 tiles, else the first tile
    if card.tiles.Count() >= 4
        for i = 0 to 3
            p = CreateObject("roSGNode", "Poster")
            p.width = 65
            p.height = 65
            p.loadDisplayMode = "scaleToFit"
            p.translation = [18 + (i mod 2) * 67, 21 + (i \ 2) * 67]
            rkArt(p, card.tiles[i])
            g.appendChild(p)
        end for
    else if card.tiles.Count() > 0
        p = CreateObject("roSGNode", "Poster")
        p.width = 132
        p.height = 132
        p.loadDisplayMode = "scaleToFit"
        p.translation = [18, 21]
        rkArt(p, card.tiles[0])
        g.appendChild(p)
    end if
    badgeBg = CreateObject("roSGNode", "Rectangle")
    badgeBg.translation = [168, 22]
    badgeBg.width = len(card.badge) * 8 + 20
    badgeBg.height = 28
    badgeBg.color = thAlpha(m.theme.accent, "3D")
    g.appendChild(badgeBg)
    badgeLab = CreateObject("roSGNode", "Label")
    badgeLab.translation = [168, 22]
    badgeLab.width = len(card.badge) * 8 + 20
    badgeLab.height = 28
    badgeLab.horizAlign = "center"
    badgeLab.vertAlign = "center"
    badgeLab.font = "font:SmallestBoldSystemFont"
    badgeLab.color = m.theme.accent_light
    badgeLab.text = card.badge
    g.appendChild(badgeLab)
    title = CreateObject("roSGNode", "Label")
    title.translation = [168, 62]
    title.width = 216
    title.height = 30
    title.font = "font:MediumBoldSystemFont"
    title.color = m.theme.text_primary
    title.text = card.headline
    g.appendChild(title)
    subLab = CreateObject("roSGNode", "Label")
    subLab.translation = [168, 100]
    subLab.width = 216
    subLab.height = 24
    subLab.font = "font:SmallSystemFont"
    subLab.color = m.theme.text_secondary
    subLab.text = card.subtitle
    g.appendChild(subLab)
    border = buildMusicBorder(w, h, "0xFFFFFFEB", 3)
    g.appendChild(border)
    return { group: g, border: border, title: title, sub: subLab, w: w, h: h }
end function

function buildHeroNode(item as object) as object
    hero = item.hero
    w = 1428
    h = 174
    g = CreateObject("roSGNode", "Group")
    bgRect = CreateObject("roSGNode", "Rectangle")
    bgRect.width = w
    bgRect.height = h
    bgRect.color = m.theme.panel_solid
    g.appendChild(bgRect)
    art = ""
    if hero.kind = "discover"
        art = hmResolveArtwork(m.baseUrl, hero.item.coverUrl)
    else
        art = hmResolveArtwork(m.baseUrl, hero.item.imageUrl)
        if art = "" and hero.item.coverTiles.Count() > 0 then art = hmResolveArtwork(m.baseUrl, hero.item.coverTiles[0])
    end if
    if art <> ""
        poster = CreateObject("roSGNode", "Poster")
        poster.width = w
        poster.height = h
        poster.loadDisplayMode = "scaleToFit"
        poster.opacity = 0.35
        rkArt(poster, art)
        g.appendChild(poster)
    end if
    badgeLab = CreateObject("roSGNode", "Label")
    badgeLab.translation = [36, 24]
    badgeLab.width = 700
    badgeLab.height = 22
    badgeLab.font = "font:SmallestBoldSystemFont"
    badgeLab.color = m.theme.accent_light
    badgeLab.text = muHeroBadge(hero)
    g.appendChild(badgeLab)
    titleTxt = hero.item.title
    if hero.kind = "playlist" then titleTxt = hero.item.name
    title = CreateObject("roSGNode", "Label")
    title.translation = [36, 50]
    title.width = 1100
    title.height = 40
    title.font = "font:LargeBoldSystemFont"
    title.color = m.theme.text_primary
    title.text = titleTxt
    g.appendChild(title)
    subLab = CreateObject("roSGNode", "Label")
    subLab.translation = [36, 96]
    subLab.width = 1100
    subLab.height = 26
    subLab.font = "font:SmallSystemFont"
    subLab.color = m.theme.text_soft
    subLab.text = muHeroSubtitle(hero)
    g.appendChild(subLab)
    openBg = CreateObject("roSGNode", "Rectangle")
    openBg.translation = [36, 128]
    openBg.width = 110
    openBg.height = 34
    openBg.color = m.theme.accent
    g.appendChild(openBg)
    openLab = CreateObject("roSGNode", "Label")
    openLab.translation = [36, 128]
    openLab.width = 110
    openLab.height = 34
    openLab.horizAlign = "center"
    openLab.vertAlign = "center"
    openLab.font = "font:SmallBoldSystemFont"
    openLab.color = m.theme.on_accent
    openLab.text = "Open"
    g.appendChild(openLab)
    border = buildMusicBorder(w, h, "0xFFFFFFEB", 3)
    g.appendChild(border)
    return { group: g, border: border, title: title, sub: subLab, w: w, h: h }
end function

function buildTrackRowNode(item as object) as object
    ' MusicTrackRow: 48dp art, title + subtitle, duration
    ' right, the like heart as its own focus stop at the
    ' right edge.
    song = item.data
    w = 1428
    h = 84
    g = CreateObject("roSGNode", "Group")
    bgRect = CreateObject("roSGNode", "Rectangle")
    bgRect.width = w
    bgRect.height = h
    bgRect.color = "0x00000000"
    g.appendChild(bgRect)
    poster = CreateObject("roSGNode", "Poster")
    poster.width = 72
    poster.height = 72
    poster.translation = [6, 6]
    poster.loadDisplayMode = "scaleToFit"
    art = ""
    if song.albumId >= 0 then art = hmAlbumArtwork(m.baseUrl, song.albumId)
    if art <> "" then rkArt(poster, art)
    g.appendChild(poster)
    title = CreateObject("roSGNode", "Label")
    title.translation = [96, 12]
    title.width = 880
    title.height = 28
    title.font = "font:MediumSystemFont"
    title.color = m.theme.text_primary
    title.text = song.title
    g.appendChild(title)
    subTxt = hmJoinParts([song.artistName, song.albumTitle], " · ")
    subLab = CreateObject("roSGNode", "Label")
    subLab.translation = [96, 44]
    subLab.width = 880
    subLab.height = 24
    subLab.font = "font:SmallSystemFont"
    subLab.color = m.theme.text_secondary
    subLab.text = subTxt
    g.appendChild(subLab)
    durLab = CreateObject("roSGNode", "Label")
    durLab.translation = [1130, 28]
    durLab.width = 150
    durLab.height = 28
    durLab.horizAlign = "right"
    durLab.font = "font:SmallSystemFont"
    durLab.color = m.theme.text_secondary
    durLab.text = muFormatDuration(song.duration)
    g.appendChild(durLab)
    heartBg = CreateObject("roSGNode", "Rectangle")
    heartBg.translation = [1332, 18]
    heartBg.width = 48
    heartBg.height = 48
    heartBg.color = "0x00000000"
    g.appendChild(heartBg)
    heart = CreateObject("roSGNode", "Label")
    heart.translation = [1332, 18]
    heart.width = 48
    heart.height = 48
    heart.horizAlign = "center"
    heart.vertAlign = "center"
    heart.font = "font:MediumSystemFont"
    if songLiked(song)
        heart.text = "♥"
        heart.color = "0xF43F5EFF"
    else
        heart.text = "♡"
        heart.color = m.theme.text_secondary
    end if
    g.appendChild(heart)
    border = buildMusicBorder(w, h, "0xFFFFFFEB", 3)
    g.appendChild(border)
    heartBorder = buildMusicBorder(48, 48, "0xFFFFFFEB", 3)
    heartBorder.translation = [1332, 18]
    g.appendChild(heartBorder)
    return { group: g, border: border, title: title, sub: subLab, heart: heart, heartBorder: heartBorder, bgRect: bgRect, w: w, h: h }
end function

function buildListRowNode(item as object) as object
    ' AlbumListRow / ArtistListRow: art left, title +
    ' subtitle, the right-side line.
    w = 1428
    h = 96
    g = CreateObject("roSGNode", "Group")
    poster = CreateObject("roSGNode", "Poster")
    poster.width = 84
    poster.height = 84
    poster.translation = [6, 6]
    poster.loadDisplayMode = "scaleToFit"
    if item.art <> "" then rkArt(poster, item.art)
    g.appendChild(poster)
    title = CreateObject("roSGNode", "Label")
    title.translation = [110, 14]
    title.width = 1000
    title.height = 28
    title.font = "font:MediumSystemFont"
    title.color = m.theme.text_primary
    title.text = item.title
    g.appendChild(title)
    subLab = CreateObject("roSGNode", "Label")
    subLab.translation = [110, 48]
    subLab.width = 1000
    subLab.height = 24
    subLab.font = "font:SmallSystemFont"
    subLab.color = m.theme.text_secondary
    subLab.text = item.subtitle
    g.appendChild(subLab)
    rightLab = CreateObject("roSGNode", "Label")
    rightLab.translation = [1150, 34]
    rightLab.width = 240
    rightLab.height = 28
    rightLab.horizAlign = "right"
    rightLab.font = "font:SmallSystemFont"
    rightLab.text = item.rightText
    if item.rightHiRes
        rightLab.color = m.theme.hi_res
    else
        rightLab.color = m.theme.text_secondary
    end if
    g.appendChild(rightLab)
    border = buildMusicBorder(w, h, "0xFFFFFFEB", 3)
    g.appendChild(border)
    return { group: g, border: border, title: title, sub: subLab, w: w, h: h }
end function

function buildPillNode(label as string, selected as boolean) as object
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
    if selected
        bg.color = thAlpha(m.theme.accent, "4D")
        lab.color = m.theme.accent_light
    else
        bg.color = "0x00000057"
        lab.color = "0xFFFFFFFF"
    end if
    return { group: g, bg: bg, label: lab, w: w, h: 38 }
end function

' ------------------------------------------------------------ row assembly

sub rebuildAll()
    buildTabs()
    buildUtility()
    rebuildRows()
end sub

sub rebuildRows()
    while m.rowsGroup.getChildCount() > 0
        m.rowsGroup.removeChildIndex(0)
    end while
    m.rows = []
    if m.tab = "foryou" then buildForYouRows()
    if m.tab = "albums" then buildAlbumsRows()
    if m.tab = "artists" then buildArtistsRows()
    if m.tab = "songs" then buildSongsRows()
    if m.tab = "playlists" then buildPlaylistsRows()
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
    ' skip non-focusable rows (empty labels) when landing
    if m.rows.Count() > 0 and not m.rows[m.rowIdx].focusable
        for i = 0 to m.rows.Count() - 1
            if m.rows[i].focusable
                m.rowIdx = i
                exit for
            end if
        end for
    end if
    applyRowFocus(invalid)
    applyDim()
end sub

function newRowGroup() as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [93, 0]
    return g
end function

sub addRailRow(title as string, actionLabel as string, actionId as string, items as object, cardW as integer)
    ' A MediaRail: header (title + optional action), then
    ' the cards in a horizontally scrolling inner group.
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
    actionNode = invalid
    if actionLabel <> ""
        actionNode = buildPillNode(actionLabel, false)
        actionNode.group.translation = [1428 - actionNode.w, 0]
        g.appendChild(actionNode.group)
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
        x = x + node.w + 24
        cardH = node.h
    end for
    row = {
        kind: "rail", height: 44 + cardH + 8, group: g, inner: inner,
        nodes: nodes, items: items, focusIdx: 0, top: 0, focusable: true,
        actionNode: actionNode, actionId: actionId, actionIdx: -1
    }
    if actionNode <> invalid then row.actionIdx = items.Count()
    m.rows.Push(row)
end sub

sub addGridRows(items as object, cols as integer, cardW as integer)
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
                x = x + cardW + 24
                cardH = node.h
            end if
        end for
        m.rows.Push({
            kind: "grid", height: cardH, group: g, inner: invalid,
            nodes: nodes, items: rowItems, focusIdx: 0, top: 0, focusable: true,
            actionNode: invalid, actionId: "", actionIdx: -1
        })
        i = i + cols
    end while
end sub

sub addListRows(items as object)
    for each item in items
        g = newRowGroup()
        node = buildListRowNode(item)
        g.appendChild(node.group)
        m.rows.Push({
            kind: "list", height: 96, group: g, inner: invalid,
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
        g.appendChild(node.group)
        m.rows.Push({
            kind: "track", height: 84, group: g, inner: invalid,
            nodes: [node], items: [item], focusIdx: 0, top: 0, focusable: true,
            actionNode: invalid, actionId: "", actionIdx: -1
        })
    end for
end sub

sub addLoadMoreRow(label as string, tabId as string)
    g = newRowGroup()
    node = buildPillNode(label, false)
    node.group.translation = [0, 6]
    g.appendChild(node.group)
    m.rows.Push({
        kind: "loadmore", height: 56, group: g, inner: invalid,
        nodes: [node], items: [{ kind: "loadmore", tab: tabId }], focusIdx: 0, top: 0, focusable: true,
        actionNode: invalid, actionId: "", actionIdx: -1
    })
end sub

sub addEmptyRow(text as string)
    g = newRowGroup()
    lab = CreateObject("roSGNode", "Label")
    lab.width = 1428
    lab.height = 40
    lab.font = "font:MediumSystemFont"
    lab.color = m.theme.text_secondary
    lab.text = text
    g.appendChild(lab)
    m.rows.Push({
        kind: "empty", height: 52, group: g, inner: invalid,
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
            if visible.DoesExist("recent") then addRailRow("Recently Played", "", "", recentItems, 222)
        else if piece = "stations"
            items = []
            items.Push({ kind: "shuffle", data: invalid, title: "", subtitle: "", art: "", badge: "", tiles: [], card: { badge: "LIBRARY RADIO", headline: "Library Shuffle", subtitle: "Endless mix from your collection", tiles: muLibraryShuffleTiles(m.albums, m.baseUrl) } })
            for each ch in hmTake(m.channels, 12)
                items.Push({ kind: "station", data: ch, title: "", subtitle: "", art: "", badge: "", tiles: [], card: muStationCard(ch, m.baseUrl) })
            end for
            addRailRow("Stations & Artist Mixes", "", "", items, 222)
        else if piece = "discovery"
            items = []
            for each d in hmTake(m.discover, 24)
                items.Push(discoverCardItem(d))
            end for
            act = ""
            if m.discover.Count() > 0 then act = "All " + iplIntStr(m.discover.Count())
            addRailRow("Made for You · SoulSync Discovery", act, "gotoPlaylists", items, 222)
        else if piece = "top-tracks"
            if visible.DoesExist("top-tracks") then addRailRow("Heavy Rotation · Last 30 Days", "", "", topTrackItems, 222)
        else if piece = "recent-albums"
            items = []
            for each a in hmTake(m.albums, 18)
                items.Push(albumCardItem(a))
            end for
            addRailRow("Recently Added Albums", "All albums", "gotoAlbums", items, 222)
        else if piece = "more-by"
            for each rail in m.moreByRails
                items = []
                for each a in rail.albums
                    items.Push(albumCardItem(a))
                end for
                addRailRow("More by " + rail.name, "", "", items, 222)
            end for
        else if piece = "albums-like"
            if m.albumsLike.Count() > 0
                items = []
                for each a in m.albumsLike
                    items.Push(albumCardItem(a))
                end for
                addRailRow("Albums Like " + m.albumsLikeName, "", "", items, 222)
            end if
        else if piece = "playlists"
            items = []
            for each p in hmTake(m.playlists.all, 14)
                items.Push(playlistCardItem(p))
            end for
            addRailRow("Your Playlists", "", "", items, 222)
        else if piece = "top-albums"
            if visible.DoesExist("top-albums") then addRailRow("Most Played Last Month", "", "", topAlbumItems, 222)
        else if piece = "all-time"
            if visible.DoesExist("all-time") then addRailRow("Most Played · All Time", "", "", allTimeItems, 222)
        end if
    end for
    ' the unarranged rows: genre rails, then the era rail
    for each rail in m.genreRails
        items = []
        for each a in rail.albums
            items.Push(albumCardItem(a))
        end for
        addRailRow("More in " + rail.genre, "", "", items, 222)
    end for
    era = muEraRail(m.albums)
    if era <> invalid
        items = []
        for each a in era.albums
            items.Push(albumCardItem(a))
        end for
        addRailRow(era.title, "", "", items, 222)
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
        addGridRows(items, 5, 264)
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
        addGridRows(items, 6, 216)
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
    ' PlaylistsHubContent buckets the CONCATENATED list
    ' by kind: kind == "mirrored" goes to mirrored, every
    ' other kind to yours (the envelope's own split is not
    ' what the hub reads)
    yours = []
    mirrored = []
    for each p in m.playlists.all
        if p.kind = "mirrored"
            mirrored.Push(p)
        else
            yours.Push(p)
        end if
    end for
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
        addGridRows(cards, 6, 216)
        return
    end if
    hero = muHeroPick(m.discover, yours)
    if hero <> invalid
        g = newRowGroup()
        item = { kind: "hero", hero: hero }
        node = buildHeroNode(item)
        g.appendChild(node.group)
        m.rows.Push({
            kind: "hero", height: 186, group: g, inner: invalid,
            nodes: [node], items: [item], focusIdx: 0, top: 0, focusable: true,
            actionNode: invalid, actionId: "", actionIdx: -1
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
        addRailRow("", "", "", items, 192)
    end if
    chips = muFilterChips(groups, yours, mirrored)
    if chips.Count() > 2 then addChipsRow(chips)
    for each gr in groups
        if gr.items.Count() > 0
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
            addRailRow(gr.label, act, actId, items, 192)
        end if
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
        addRailRow("Your Playlists", act, actId, items, 192)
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
        addRailRow("Mirrored Playlists", act, actId, items, 192)
    end if
end sub

sub addChipsRow(chips as object)
    g = newRowGroup()
    nodes = []
    items = []
    x = 0
    for each chip in chips
        node = buildPillNode(chip.label, chip.id = m.plFilter)
        node.group.translation = [x, 4]
        g.appendChild(node.group)
        nodes.Push(node)
        items.Push({ kind: "chip", data: chip })
        x = x + node.w + 12
    end for
    m.rows.Push({
        kind: "chips", height: 50, group: g, inner: invalid,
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
    if row.kind = "track"
        node = row.nodes[0]
        if focused and row.focusIdx = 1
            node.border.visible = false
            node.heartBorder.visible = true
            node.bgRect.color = "0x00000000"
        else if focused
            node.border.visible = true
            node.heartBorder.visible = false
            node.bgRect.color = m.theme.panel2
        else
            node.border.visible = false
            node.heartBorder.visible = false
            node.bgRect.color = "0x00000000"
        end if
        return
    end if
    for i = 0 to row.nodes.Count() - 1
        node = row.nodes[i]
        on = focused and row.focusIdx = i
        if node.border <> invalid then node.border.visible = on
        if row.kind = "chips" and node.bg <> invalid
            chip = row.items[i].data
            if on
                node.bg.color = "0xFFFFFFFF"
                node.label.color = m.theme.ink
            else if chip.id = m.plFilter
                node.bg.color = thAlpha(m.theme.accent, "4D")
                node.label.color = m.theme.accent_light
            else
                node.bg.color = "0x00000057"
                node.label.color = "0xFFFFFFFF"
            end if
        end if
        if row.kind = "loadmore" and node.bg <> invalid
            if on
                node.bg.color = "0xFFFFFFFF"
                node.label.color = m.theme.ink
            else
                node.bg.color = "0x00000057"
                node.label.color = "0xFFFFFFFF"
            end if
        end if
    end for
    if row.actionNode <> invalid
        on = focused and row.focusIdx = row.actionIdx
        if on
            row.actionNode.bg.color = "0xFFFFFFFF"
            row.actionNode.label.color = m.theme.ink
        else
            row.actionNode.bg.color = "0x00000057"
            row.actionNode.label.color = "0xFFFFFFFF"
        end if
    end if
end sub

function rowMaxFocus(row as object) as integer
    n = row.items.Count() - 1
    if row.actionIdx > n then n = row.actionIdx
    return n
end function

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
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
            if nt > 4 then nt = 4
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
    if key = "left"
        if row.kind = "track" and row.focusIdx = 1
            prev = row
            row.focusIdx = 0
            applyRowFocus(prev)
            return true
        end if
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
            end if
            return true
        end if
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

' ------------------------------------------------------------ activation

sub onRowOK(row as object)
    if row.kind = "track"
        song = row.items[0].data
        if row.focusIdx = 1
            toggleLike(song)
            return
        end if
        ' play from this song to the end of the loaded list
        idx = 0
        for i = 0 to m.songs.Count() - 1
            if m.songs[i].idStr = song.idStr then idx = i
        end for
        playables = []
        for i = idx to m.songs.Count() - 1
            playables.Push(muSongPlayable(m.baseUrl, m.songs[i]))
        end for
        playPlayables(playables)
        return
    end if
    if row.kind = "loadmore"
        tabId = row.items[0].tab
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
        ch = item.data
        playables = []
        for each t in ch.trackItems
            art = ""
            if t.albumId >= 0 then art = hmAlbumArtwork(m.baseUrl, t.albumId)
            playables.Push(muPlayable(m.baseUrl, t.idStr, t.title, t.artist, art, t.albumIdStr, t.durationSec * 1000&))
        end for
        playPlayables(hmTake(muShuffle(playables, shuffleSeed()), 100))
    else if item.kind = "shuffle"
        playPlayables(muShuffle(muSongsPlayables(m.baseUrl, m.songs), shuffleSeed()))
    end if
end sub
