' test_utility.brs — desktop-harness tests for the
' utility milestone's pure logic
' (source/player/utilitylogic.brs): the seeded guide
' math (FNV-1a / mulberry32 / shuffle / drawer), the
' guide channel build + scheduler, the spec pool, the
' watchlist / presence / party models, the notification
' feed + routes, the ratings page, and the calendar
' parse / merge / cards / request gating. The seeded
' vectors were computed independently (a reference
' mulberry32/FNV implementation) and pinned here.
'
' Run from the harness directory:
'   ./run.sh ~/workspace/soulsync-roku/source/connect/codecs.brs \
'            ~/workspace/soulsync-roku/source/player/nodeutil.brs \
'            ~/workspace/soulsync-roku/source/connect/x25519.brs \
'            ~/workspace/soulsync-roku/source/connect/chacha.brs \
'            ~/workspace/soulsync-roku/source/connect/hpke.brs \
'            ~/workspace/soulsync-roku/source/connect/ed25519.brs \
'            ~/workspace/soulsync-roku/source/connect/iplabel.brs \
'            ~/workspace/soulsync-roku/source/connect/verifier.brs \
'            ~/workspace/soulsync-roku/source/connect/vault.brs \
'            ~/workspace/soulsync-roku/source/player/homelogic.brs \
'            ~/workspace/soulsync-roku/source/player/videologic.brs \
'            ~/workspace/soulsync-roku/source/player/musiclogic.brs \
'            ~/workspace/soulsync-roku/source/player/listeninglogic.brs \
'            ~/workspace/soulsync-roku/source/player/sidebarlogic.brs \
'            ~/workspace/soulsync-roku/source/player/theme.brs \
'            ~/workspace/soulsync-roku/source/player/utilitylogic.brs \
'            ~/workspace/soulsync-roku/tests/test_utility.brs
' All files share one scope; this file's main() is the entry point.

function tuState() as object
    if m.tu = invalid then m.tu = { passed: 0, failed: 0 }
    return m.tu
end function

sub tuCheck(name as string, cond as boolean)
    st = tuState()
    if cond
        st.passed = st.passed + 1
        print "PASS "; name
    else
        st.failed = st.failed + 1
        print "FAIL "; name
    end if
end sub

sub tuEq(name as string, got as dynamic, want as dynamic)
    tuCheck(name + " [got=" + tuStr(got) + " want=" + tuStr(want) + "]", got = want)
end sub

function tuStr(v as dynamic) as string
    if v = invalid then return "invalid"
    t = type(v)
    if t = "String" or t = "roString" then return v
    if t = "Boolean"
        if v then return "true"
        return "false"
    end if
    if t = "LongInteger" then return vxLongToStr(v)
    if t = "Integer" then return iplIntStr(v)
    if t = "Float" or t = "Double" then return Str(v).Trim()
    return t
end function

function tuMovie(id as integer, title as string, genres as object, runtimeSec as integer) as object
    return {
        id: id, idStr: iplIntStr(id), title: title, year: 2020,
        genres: genres, contentRating: "PG-13", rating: 8.0,
        studio: "A24", network: "", collection: "", addedAt: "",
        runtimeSeconds: runtimeSec, hasPoster: true, hasBackdrop: true
    }
end function

function tuCatalog() as object
    movies = [
        tuMovie(1, "Alpha", ["Action"], 3600),
        tuMovie(2, "Bravo", ["Action"], 3600),
        tuMovie(3, "Charlie", ["Action"], 3600),
        tuMovie(4, "Delta", ["Comedy"], 3600),
        tuMovie(5, "Echo", ["Comedy"], 3600),
        tuMovie(6, "Foxtrot", ["Comedy"], 3600)
    ]
    show = {
        id: 7, idStr: "7", title: "Series One", year: 2021,
        genres: ["Drama"], contentRating: "TV-14", rating: 8.5,
        studio: "", network: "HBO", collection: "", addedAt: "",
        hasPoster: true, hasBackdrop: true,
        episodes: [[101, 1, 1, 1800, "Pilot"], [102, 1, 2, 1800, "Second"], [103, 1, 3, 1800, "Third"], [104, 1, 4, 1800, "Fourth"]]
    }
    return { movies: movies, shows: [show], youtube: [], home: [] }
end function

sub main()
    ' the harness can't NOT a LongInteger: keep utilitylogic's software bit ops
    m.utSoftBits = true
    ' -------------------------------- seeded math
    tuEq("fnv empty", utFnv1a(""), 2166136261&)
    tuEq("fnv a", utFnv1a("a"), 3826002220&)
    tuEq("fnv channel day", utFnv1a("type-movies|2026-12-10"), 1615248179&)
    st = utMbState(42&)
    tuCheck("mulberry42 first", Abs(utMbNext(st) - 0.6011037519) < 0.000001)
    tuCheck("mulberry42 second", Abs(utMbNext(st) - 0.4482905590) < 0.000001)
    tuCheck("mulberry42 third", Abs(utMbNext(st) - 0.8524657935) < 0.000001)
    st0 = utMbState(0&)
    tuCheck("mulberry0 first", Abs(utMbNext(st0) - 0.2664292087) < 0.000001)
    sh = utSeededShuffle([1, 2, 3, 4, 5, 6, 7, 8], 12345&)
    tuEq("shuffle pinned", FormatJSON(sh), "[4,1,2,6,5,7,3,8]")
    sh2 = utSeededShuffle(["a", "b", "c", "d", "e"], 7&)
    tuEq("shuffle pinned 2", FormatJSON(sh2), "[""d"",""b"",""c"",""e"",""a""]")
    dr = utDrawerNew(["a", "b", "c", "d"], 99&, 1&)
    seen = {}
    for i = 1 to 4
        seen[utDrawerNext(dr)] = true
    end for
    tuEq("drawer covers pool per lap", seen.Count(), 4)
    tuEq("xor32", utXor32(2166136261&, 97&), 2166136228&)
    tuEq("mul32", utMul32(2166136228&, 16777619&), 3826002220&)
    tuEq("shr32", utShr32(2147483648&, 15), 65536&)
    tuEq("and32", utAnd32(12&, 10&), 8&)
    tuEq("or32", utOr32(12&, 10&), 14&)
    tuEq("slug plus", utSlug("Disney+"), "disney")
    tuEq("slug words", utSlug("Sci-Fi & Fantasy"), "sci-fi-fantasy")
    tuEq("decade", utDecadeOf(1994), 1990)
    tuEq("decade none", utDecadeOf(1899), -1)
    tuEq("decade label", utDecadeLabel(1990), "90s")

    ' -------------------------------- guide DTOs
    clk = utParseGuideClock({ clock: { tz: "UTC", offset_minutes: -480 } })
    tuCheck("clock parsed", clk.has and clk.offsetMin = -480)
    clk2 = utParseGuideClock({})
    tuCheck("clock absent", not clk2.has and clk2.offsetMin = invalid)
    saved = utParseSavedChannels({ server: [{ id: "a", spec: { kinds: ["movies"] } }, { spec: {} }, { id: "b", spec: "junk" }], mine: [{ id: "c", spec: {} }] })
    tuEq("saved channels skip bad", saved.Count(), 2)
    tuEq("saved scope default", saved[1].scope, "mine")
    tuEq("yours to change: not everyone's", utEditableChannels(saved, false).Count(), 1)
    tuEq("yours to change: an admin's too", utEditableChannels(saved, true).Count(), 2)
    tuCheck("can edit everyone's: only when it says so", utCanEditServer({ can_edit_server: true }) and not utCanEditServer({}) and not utCanEditServer(invalid))
    comm = utParseCommercials({ enabled: true, clips: [{ title: "No id" }] })
    tuCheck("commercials bad clip disables", comm.enabled = false and comm.clips.Count() = 0)
    comm2 = utParseCommercials({ enabled: true, clips: [{ id: "c1", duration_seconds: 45 }] })
    tuCheck("commercials clip ok", comm2.enabled and comm2.clips.Count() = 1 and comm2.clips[0].durationSeconds = 45)
    mc = utParseMusicChannel({ id: "mc1", name: "Mix", tracks: [[11, "Song A", "Artist A", 300, 5], 12, []] })
    tuCheck("music channel tracks", mc <> invalid and mc.trackItems.Count() = 1 and mc.count = 2)
    tuEq("music track title", mc.trackItems[0].title, "Song A")

    ' -------------------------------- spec pool
    cat = tuCatalog()
    epsByShow = {}
    epsByShow["7"] = utShowEpisodePoolItems(cat.shows[0], "http://x")
    spec = utParseGuideSpec({ kinds: ["movies"], genres: ["Action"] })
    pool = utSpecPool(spec, cat, epsByShow, [], 0&, "http://x")
    tuEq("spec pool action only", pool.Count(), 3)
    spec2 = utParseGuideSpec({ kinds: ["movies"], studios: ["a24"] })
    pool2 = utSpecPool(spec2, cat, epsByShow, [], 0&, "http://x")
    tuEq("spec pool studio case-insensitive", pool2.Count(), 6)
    spec3 = utParseGuideSpec({ kinds: ["movies"], networks: ["HBO"] })
    pool3 = utSpecPool(spec3, cat, epsByShow, [], 0&, "http://x")
    tuEq("spec pool networks exclude movies", pool3.Count(), 0)
    spec4 = utParseGuideSpec({ kinds: ["tv"] })
    pool4 = utSpecPool(spec4, cat, epsByShow, [], 0&, "http://x")
    tuEq("spec pool tv episodes", pool4.Count(), 4)
    tuCheck("has enough pool", utHasEnoughPool(pool))
    tuCheck("playable pool drops short", utPlayablePool([{ key: "a", seconds: 30 }, { key: "b", seconds: 90 }]).Count() = 1)

    ' -------------------------------- channel build + schedule
    dayStart = lnEpochDays(2026, 12, 10) * 86400000&
    winStart = dayStart \ 1000&
    winEnd = winStart + 21600&
    raw = utBuildRawChannels(cat, [], [], [], [], [], [], "http://x", dayStart + 3600000&)
    tuCheck("raw channels built", raw.Count() >= 2)
    chans = utFinishChannels(raw, [], [], invalid, winStart, winEnd, 0, "http://x")
    tuCheck("channels numbered from 101", chans.Count() > 0 and chans[0].number = 101)
    numsOk = true
    for i = 1 to chans.Count() - 1
        if chans[i].number <> chans[i - 1].number + 1 then numsOk = false
    end for
    tuCheck("channel numbers sequential", numsOk)
    movieChan = invalid
    for each c in chans
        if c.id = "type-movies" then movieChan = c
    end for
    tuCheck("type-movies channel exists", movieChan <> invalid)
    if movieChan <> invalid
        tuCheck("movies channel has programs", movieChan.programs.Count() > 0)
        firstTitle = movieChan.programs[0].title
        tuCheck("first program is a movie", firstTitle = "Alpha" or firstTitle = "Bravo" or firstTitle = "Charlie" or firstTitle = "Delta" or firstTitle = "Echo" or firstTitle = "Foxtrot")
        chans2 = utFinishChannels(utBuildRawChannels(cat, [], [], [], [], [], [], "http://x", dayStart + 3600000&), [], [], invalid, winStart, winEnd, 0, "http://x")
        for each c in chans2
            if c.id = "type-movies" then tuEq("schedule deterministic", c.programs[0].title, firstTitle)
        end for
    end if
    ' music block merging: 600s tracks merge into blocks
    ' of at least 1800s (3 tracks), then a new block opens
    songItems = []
    for i = 1 to 4
        songItems.Push({ key: "track:" + iplIntStr(i), itemType: "track", itemId: iplIntStr(i), detailId: -1, title: "Song " + iplIntStr(i), subtitle: "Artist", seconds: 600, posterUrl: "", backdropUrl: "", year: 0, rating: 0.0 })
    end for
    musicChan = { id: "music-test", name: "Test Mix", blurb: "", pool: songItems }
    blocks = utScheduleMusicBlocks(musicChan, winStart, winEnd, 0)
    tuCheck("music blocks merged", blocks.Count() > 1)
    if blocks.Count() > 0 then tuEq("music first block seconds", blocks[0].endSec - blocks[0].startSec, 1800&)
    ' premiere cut-in
    prem = utParsePremiere({ key: "movie:2", kind: "movie", id: 2, title: "Bravo", at: (dayStart + 3600000&) * 1.0, seconds: 3600, has_poster: true, homes: ["type-movies"] })
    tuCheck("premiere parsed", prem <> invalid)
    if prem <> invalid
        chansP = utFinishChannels(raw, [], [prem], invalid, winStart, winEnd, 0, "http://x")
        foundPrem = false
        for each c in chansP
            if c.id = "type-movies"
                for each p in c.programs
                    if p.premiere then foundPrem = true
                end for
            end if
        end for
        tuCheck("premiere cut into schedule", foundPrem)
    end if

    ' -------------------------------- watchlist
    wl = utParseWatchlist({ items: [
        { item_type: "movie", item_id: "5", meta: { title: "Heat" } },
        { item_type: "show", item_id: "9" },
        { item_type: "youtube", item_id: "abc" },
        { item_type: "movie", item_id: "12", meta: { title: "The Matrix" } }
    ] })
    tuCheck("watchlist parsed", wl <> invalid and wl.Count() = 4)
    tabs = utWatchlistTabs(wl)
    tuEq("watchlist tabs", tabs.Count(), 4)
    tuEq("watchlist title from meta", utWatchlistTitle(wl[0], {}, {}), "Heat")
    catTitles = {}
    catTitles["9"] = "Catalog Show"
    tuEq("watchlist title from catalog", utWatchlistTitle(wl[1], {}, catTitles), "Catalog Show")
    tuEq("watchlist title fallback raw id", utWatchlistTitle(wl[2], {}, {}), "abc")
    tuEq("watchlist subtitle youtube spelling", utWatchlistSubtitle(wl[2].itemType), "Youtube")
    vis = utWatchlistVisible(wl, "all", true, {}, catTitles)
    tuEq("watchlist az first", utWatchlistTitle(vis[0], {}, catTitles), "abc")
    tuEq("watchlist az last", utWatchlistTitle(vis[vis.Count() - 1], {}, catTitles), "The Matrix")
    nav = utWatchlistNav(wl[0])
    tuCheck("watchlist nav movie", nav <> invalid and nav.destination = "MovieDetail" and nav.id = "5")
    tuCheck("watchlist nav youtube inert", utWatchlistNav(wl[2]) = invalid)
    tuCheck("watchlist bad item fails whole", utParseWatchlist({ items: [{ item_id: "5" }] }) = invalid)
    ' a title not in the library, saved by its TMDB id (#2845)
    un = utParseWatchlist({ items: [
        { item_type: "show", item_id: "tmdb:1399", meta: { title: "Game of Thrones", subtitle: "2011", artwork: "/api/video/img?u=x" } },
        { item_type: "movie", item_id: "tmdb:603" },
        { item_type: "youtube", item_id: "tmdb:5" }
    ] })
    tuCheck("unowned parsed", un <> invalid and un.Count() = 3)
    tuEq("unowned tmdb id", utWatchlistTmdb(un[0]), 1399)
    tuCheck("library title has no tmdb id", utWatchlistTmdb(wl[0]) = invalid)
    tuCheck("youtube is never unowned", utWatchlistTmdb(un[2]) = invalid)
    tuEq("unowned subtitle", utWatchlistSubtitleOf(un[0]), "Not in your library")
    tuEq("library subtitle unchanged", utWatchlistSubtitleOf(wl[0]), "Movie")
    tuEq("unowned art is its saved poster", utWatchlistArt(un[0], "http://srv:8008"), "http://srv:8008/api/video/img?u=x")
    tuEq("unowned without a poster builds no library url", utWatchlistArt(un[1], "http://srv:8008"), "")
    un0 = utWatchlistNav(un[0], "http://srv:8008")
    tuCheck("unowned opens the title page", un0 <> invalid and un0.destination = "UnownedTitle" and un0.id = "1399" and un0.kind = "show")
    tuCheck("unowned nav carries title, year and poster", un0 <> invalid and un0.title = "Game of Thrones" and un0.year = "2011" and un0.poster = "http://srv:8008/api/video/img?u=x")

    ' -------------------------------- presence / parties
    pres = utParsePresence({ sessions: [
        { profile_name: "Dad", profile_id: 1, you: false, item_type: "movie", item_id: "5", title: "Heat", position_seconds: 65.0, duration_seconds: 130.0, paused: true, started_at: 100.0, device: "TV" }
    ] })
    tuCheck("presence parsed", pres <> invalid and pres.sessions.Count() = 1)
    s0 = pres.sessions[0]
    tuEq("session resolved name", s0.resolvedName, "Dad")
    tuCheck("session progress", Abs(s0.resolvedPosition / s0.resolvedDuration - 0.5) < 0.001)
    tuEq("watch clock", utWatchClock(65.0), "1:05")
    tuEq("watch clock hours", utWatchClock(3661.0), "1:01:01")
    tuEq("watch summary", utWatchSummary(pres.sessions, [], true), "1 screen playing")
    tuEq("session timeline", utWatchTimeLine(65.0, true, 130.0), "1:05 of 2:10 · 1 min left")
    tuCheck("watch start point none", utWatchStartPoint(false, 100.0, false) = -1#)
    tuCheck("watch start point finished", utWatchStartPoint(true, 100.0, true) = -1#)
    tuCheck("watch start point early", utWatchStartPoint(true, 29.9, false) = -1#)
    tuCheck("watch start point at 30", Abs(utWatchStartPoint(true, 30.0, false) - 30.0) < 0.001)
    tuCheck("watch start point mid", Abs(utWatchStartPoint(true, 125.5, false) - 125.5) < 0.001)
    tuEq("session status paused", utWatchStatus(s0), "Dad paused")
    party = utParseParty({ id: "3", title: "Friday", status: "playing", member_count: 2, item_type: "movie", item_id: "5", live_position: 125.0 })
    tuCheck("party parsed", party <> invalid)
    tuEq("party status live", utPartyStatus(party, 1000.0), "Live · 2:05")
    party2 = utParseParty({ id: "4", status: "scheduled", scheduled_for: 4600.0 })
    tuEq("party status scheduled", utPartyStatus(party2, 1000.0), "Starts in 1 h 0 min")
    tuEq("party default title", party2.title, "Watch Party")
    det = utWatchingDetails(s0)
    tuCheck("watching details movie", det <> invalid and det.destination = "MovieDetail" and det.id = "5")

    ' -------------------------------- notifications
    feed = utParseNotifyFeed({ notifications: [
        { id: 9, kind: "new_episode", title: "New ep", created_at: "1000" },
        { id: 12, title: "No kind", created_at: "2000", read_at: "2026-12-10T00:00:00Z" },
        { kind: "new_episode", title: "No id" },
        { id: 5, kind: "digest", created_at: "500", read: true }
    ] })
    tuEq("notify items drop no-id", feed.items.Count(), 3)
    tuEq("notify unread fallback count", feed.unread, 1)
    tuEq("notify latest fallback max", feed.latestId, 12&)
    sorted = utNotifySortDesc(feed.items)
    tuEq("notify sorted desc", sorted[0].id, 12&)
    tuEq("notify kind default", sorted[0].kind, "admin_message")
    tuCheck("notify read_at fallback", sorted[0].read)
    tuEq("notify kind label known", utNotifyKindLabel("new_episode"), "New episodes")
    tuEq("notify kind label unknown", utNotifyKindLabel("big_news"), "Big news")
    tuEq("notify kind label blank", utNotifyKindLabel(""), "SoulSync")
    tuEq("notify ago hour", utNotifyAgo("1000", 4600&), "1h")
    tuEq("notify ago just now", utNotifyAgo("1000", 1030&), "just now")
    tuEq("notify ago bad", utNotifyAgo("junk", 4600&), "")
    tuEq("mark read body", utMarkReadBody([3&, 3&, 5&]), "{""ids"":[3,5]}")
    badFeed = utParseNotifyFeed("junk")
    tuEq("notify non-object feed empty", badFeed.items.Count(), 0)

    ' -------------------------------- routes
    r1 = utRouteFor("/player")
    tuEq("route root", r1.destination, "Home")
    r2 = utRouteFor("https://example.com/player/tv/12/episode/34")
    tuCheck("route episode", r2.destination = "EpisodeDetail" and r2.id = "12" and r2.episode = 34)
    r3 = utRouteFor("/player/music/album/7?track=3")
    tuCheck("route album track", r3.destination = "AlbumDetail" and r3.track = 3)
    r4 = utRouteFor("/player/person/5?name=Bob")
    tuCheck("route person", r4.destination = "PersonDetail" and r4.name = "Bob")
    tuCheck("route person no id null", utRouteFor("/player/person/") = invalid)
    r6 = utRouteFor("/player/shares/abc")
    tuEq("route bad share home", r6.destination, "Home")
    r7 = utRouteFor("/player/youtube/chanX?video=v1")
    tuCheck("route youtube channel", r7.destination = "YouTubeChannel" and r7.name = "Channel" and r7.video = "v1")
    tuCheck("route title other null", utRouteFor("/player/title/book") = invalid)
    r9 = utRouteFor("/player/settings/notifications")
    tuCheck("route settings notify section", r9.destination = "Settings" and r9.opensNotifySettings)
    r10 = utRouteFor("/player/movies")
    tuEq("route movies hub", r10.destination, "Movies")
    r11 = utRouteFor("/player/movies/42")
    tuCheck("route movie detail", r11.destination = "MovieDetail" and r11.id = "42")
    r12 = utRouteFor("/player/watching?review=17")
    tuCheck("route review side channel", r12.destination = "WatchingNow" and r12.reviewId = 17)
    tuCheck("route non-player null", utRouteFor("/other/tv/1") = invalid)

    ' -------------------------------- ratings
    page = utParseRatingsPage({ total: 2, counts: { movie: 2 }, ratings: [
        { item_type: "movie", item_id: "5", rating: 4.5, rated_at: 10000.0, title: "Heat", href: "/player/movies/5" },
        { item_type: "youtube", item_id: "vid9", rating: 5.0, rated_at: 0.0, title: "Clip", parent_id: "chan1", href: "" }
    ] })
    tuEq("ratings total", page.total, 2)
    tuEq("ratings rows", page.ratings.Count(), 2)
    pills = utRatingPills(page.counts)
    tuEq("ratings pills", pills.Count(), 2)
    tuEq("ratings pill label", pills[1].label, "Movies · 2")
    tuCheck("stars fill half", Abs(utStarsFill(4.5, 4) - 0.5) < 0.0001)
    tuCheck("stars fill clamp", utStarsFill(4.5, 0) = 1.0 and utStarsFill(4.5, 9) = 0.0)
    tuEq("rating age", utRatingAge(10000.0, 17200&), "2h ago")
    tuEq("rating age zero", utRatingAge(0.0, 17200&), "")
    tuEq("href youtube rebuild", utHrefFor(page.ratings[1]), "/player/youtube/chan1?video=vid9")
    tuEq("href plain", utHrefFor(page.ratings[0]), "/player/movies/5")
    tuEq("ratings path", utRatingPath("movie", "recent"), "/api/player/ratings?sort=recent&limit=500&offset=0&kind=movie")
    tuEq("ratings path unfiltered", utRatingPath("", "rating"), "/api/player/ratings?sort=rating&limit=500&offset=0")
    tuEq("rating subtitle", utRatingSubtitle(page.ratings[0]), "Movies")

    ' -------------------------------- calendar
    calData = {
        today: "2026-12-10",
        episodes: [
            { show_id: 7, show_title: "Series One", show_tmdb_id: 100, season_number: 1, episode_number: 1, title: "Pilot", air_date: "2026-12-10", airs_time: "21:00", acq: "missing" }
        ],
        movies: [
            { tmdb_id: 55, title: "Film Day", date: "2026-12-10", type: "digital", acq: "owned" }
        ]
    }
    cal = utParseCalendar(calData)
    tuCheck("calendar parsed", cal <> invalid and cal.episodes.Count() = 1 and cal.movies.Count() = 1)
    fol = utParseCalendarFollowed({ episodes: [
        { show_id: 7, show_title: "Series One", show_tmdb_id: 100, season_number: 1, episode_number: 1, title: "Pilot (followed copy)", air_date: "2026-12-10", acq: "missing" },
        { show_id: 8, show_title: "Other Show", show_tmdb_id: 101, season_number: 2, episode_number: 3, air_date: "2026-12-11", acq: "upcoming" }
    ] })
    merged = utMergeCalendarEpisodes(cal.episodes, fol)
    tuEq("calendar merge dedupe", merged.Count(), 2)
    tuEq("calendar copy wins", merged[0].title, "Pilot")
    entries = utCalEntries(merged, cal.movies)
    counts = utCalCounts(entries)
    tuCheck("calendar counts", counts.all = 3 and counts.missing = 1 and counts.owned = 1 and counts.upcoming = 1)
    cards = utCalTvCards(entries, "http://x")
    tuEq("calendar cards count", cards.Count(), 3)
    tuEq("calendar card ep first same day", cards[0].isMovie, false)
    tuEq("calendar card time label", cards[0].timeLabel, "9 PM")
    tuEq("calendar card subtitle", cards[0].subtitle, "S1 • E1 · Pilot")
    tuEq("calendar movie release label", utCalMovieReleaseLabel("digital"), "Digital Release")
    tuEq("calendar status owned tv", utCalStatusLabel("owned", false, 0.0, true), "In Library")
    tuEq("calendar status downloading", utCalStatusLabel("downloading", true, 42.9, true), "Downloading 42%")
    tuEq("calendar date label today", utCalDateLabel("2026-12-10", "2026-12-10"), "Today")
    tuEq("calendar range label", utCalRangeLabel("2026-12-07"), "Dec 7 – Dec 13")
    ep0 = merged[0]
    tuCheck("calendar can request", utCalCanRequest("download", ep0.acq, ep0.airDate, "2026-12-10", ep0.hasResolvedTmdb))
    tuCheck("calendar cannot request upcoming", not utCalCanRequest("download", "upcoming", "2026-12-09", "2026-12-10", true))
    tuCheck("calendar cannot request no mode", not utCalCanRequest("none", "missing", "2026-12-09", "2026-12-10", true))
    body = utCalRequestBody("episode", 100, "Series One · S1E1", "", 1, 1, true)
    tuEq("calendar request body", body, "{""kind"":""episode"",""tmdb_id"":100,""title"":""Series One \u00b7 S1E1"",""year"":null,""poster_url"":null,""season"":1,""episode"":1,""get"":true}")
    mbody = utCalRequestBody("movie", 55, "Film Day", "2026", -1, -1, false)
    tuEq("calendar movie body nulls", mbody, "{""kind"":""movie"",""tmdb_id"":55,""title"":""Film Day"",""year"":""2026"",""poster_url"":null,""season"":null,""episode"":null,""get"":false}")
    tuEq("request mode show wins", utCalRequestMode({ show: "ask", movie: "download", youtube: "none" }), "ask")
    tuEq("request mode movie fallback", utCalRequestMode({ show: "none", movie: "download", youtube: "none" }), "download")
    tuCheck("calendar bad element fails", utParseCalendar({ episodes: [{ season_number: "one" }] }) = invalid)
    ' day pill dots: distinct status colours per day,
    ' first-appearance order, capped at 3
    dotCards = [
        { dateKey: "2026-12-10", acq: "missing" },
        { dateKey: "2026-12-10", acq: "owned" },
        { dateKey: "2026-12-10", acq: "missing" },
        { dateKey: "2026-12-10", acq: "wishlist" },
        { dateKey: "2026-12-10", acq: "upcoming" },
        { dateKey: "2026-12-11", acq: "downloading" }
    ]
    dots = utCalDayDots(dotCards)
    tuEq("calendar day dots capped distinct", dots["2026-12-10"].Count(), 3)
    tuEq("calendar day dots order", dots["2026-12-10"][0] + "," + dots["2026-12-10"][1] + "," + dots["2026-12-10"][2], "0xF59E0BFF,0x22C55EFF,0x818CF8FF")
    tuEq("calendar day dots other day", dots["2026-12-11"][0], "0x38BDF8FF")
    ' logo batches: chunks of 30 keys, each call capped
    ' at its first 12 items (fetchLogos' take(12))
    logoKeys = []
    for li = 1 to 35
        logoKeys.Push("show:" + iplIntStr(li))
    end for
    batches = utCalLogoBatches(logoKeys)
    tuEq("calendar logo batch count", batches.Count(), 2)
    tuEq("calendar logo batch one size", batches[0].Split(",").Count(), 12)
    tuEq("calendar logo batch two items", batches[1], "show:31,show:32,show:33,show:34,show:35")
    tuEq("calendar logo batches empty", utCalLogoBatches([]).Count(), 0)
    ' logos answer: only non-blank primitive values land
    logoMap = utParseCalLogos({ logos: { "show:1": "http://x/l1.png", "show:2": "", "movie:3": "http://x/l3.png" } })
    tuEq("calendar logos parsed", logoMap.Count(), 2)
    tuEq("calendar logos value", logoMap["movie:3"], "http://x/l3.png")
    tuEq("calendar logos bad shape", utParseCalLogos({ nope: 1 }).Count(), 0)
    tuEq("calendar logos invalid", utParseCalLogos(invalid).Count(), 0)

    ' -------------------------------- review fixes
    ' guide window: 240 minutes end to end
    tuEq("guide window is 240 minutes", utGuideWindowEndSec(100000&), 114400&)
    ' TV face: the sharing-off notice is a suffix on
    ' the summary line (TvWatchingNow.kt), not a card
    tuEq("watch summary sharing suffix", utWatchSummary(pres.sessions, [], false), "1 screen playing · your activity sharing is off, so nobody sees yours")
    tuEq("watch summary sharing suffix empty", utWatchSummary([], [], false), "Nothing playing right now · your activity sharing is off, so nobody sees yours")
    ' favorites: one non-string element fails the
    ' whole decode (the caller reads it as empty)
    tuEq("favorites plain", utParseFavoritesList({ channels: ["a", "b"] }).Count(), 2)
    tuEq("favorites non-string fails whole", utParseFavoritesList({ channels: ["a", 5] }).Count(), 0)
    ' ratings decode is all-or-nothing
    tuCheck("ratings non-object page fails", utParseRatingsPage("junk") = invalid)
    tuCheck("ratings non-object element fails", utParseRatingsPage({ total: 1, counts: {}, ratings: ["junk"] }) = invalid)
    tuCheck("ratings non-numeric rating fails", utParseRatingsPage({ ratings: [{ item_type: "movie", rating: "high" }] }) = invalid)
    tuCheck("ratings fractional count fails", utParseRatingsPage({ counts: { movie: 2.5 }, ratings: [] }) = invalid)
    tuCheck("ratings fractional total fails", utParseRatingsPage({ total: 1.5, ratings: [] }) = invalid)
    tuCheck("ratings numeric text rating ok", utParseRatingsPage({ ratings: [{ item_type: "movie", rating: "4.5" }] }) <> invalid)
    ' premiere programmes fall back to the poster
    premDayStart = lnEpochDays(2026, 12, 10) * 86400000&
    premItem = { key: "movie:9", itemType: "movie", itemId: "9", detailId: 9, title: "Premiere Film", subtitle: "", seconds: 3600, posterUrl: "http://x/poster.jpg", backdropUrl: "", year: 0, rating: 0.0 }
    premSt = { dayPremieres: [{ atMs: premDayStart * 1.0, item: premItem }], nextPremiere: 0, cursor: premDayStart, out: [] }
    utPremiereNow(premSt)
    tuCheck("premiere placed", premSt.out.Count() = 1)
    if premSt.out.Count() = 1 then tuEq("premiere artwork falls to poster", premSt.out[0].artworkUrl, "http://x/poster.jpg")
    ' commercial breaks: an over-budget clip is
    ' skipped, not the end of the break — a later
    ' shorter clip still fits. The clip order is the
    ' seeded order for this channel / day / cursor
    ' (FNV + mulberry32, replicated independently):
    ' [95s, 95s, 20s] against the 120s cable budget,
    ' so continue gives two clips (95 + 20) where a
    ' stop-at-first-over-budget gives one.
    commCfg = utParseCommercials({ enabled: true, era: "mix", mode: "cable", clips: [
        { id: "L1", duration_seconds: 95, era: "mix" },
        { id: "L2", duration_seconds: 95, era: "mix" },
        { id: "S", duration_seconds: 20, era: "mix" }
    ] })
    tuCheck("commercial cfg parsed", commCfg.enabled and commCfg.clips.Count() = 3)
    brkSt = {
        channelId: "test-chan-10", dayStamp: utGuideDayKey(premDayStart, 0),
        dayEndMs: premDayStart + 86400000&, cursor: premDayStart + 3600000&,
        out: [], commercials: commCfg, lastBreakIds: {}
    }
    utPlaceCommercialBreak(brkSt, { title: "Some Film", subtitle: "" })
    tuEq("commercial break skips over-budget", brkSt.out.Count(), 2)
    if brkSt.out.Count() = 2
        tuEq("commercial break total", brkSt.out[1].endSec - brkSt.out[0].startSec, 115&)
        tuEq("commercial break short clip airs", brkSt.out[1].itemId, "S")
    end if
    ' routes: the Android NotificationRoutesTest
    ' vectors and the segment / decode edges
    tuCheck("route movie extra segs", utRouteFor("/player/movies/42/extra").destination = "MovieDetail")
    tuCheck("route movies collection hub", utRouteFor("/player/movies/collection/10").destination = "Movies")
    tuCheck("route tv network hub", utRouteFor("/player/tv/network/HBO").destination = "Tv")
    rBadEp = utRouteFor("/player/tv/12/episode/abc")
    tuCheck("route tv bad episode is show", rBadEp.destination = "ShowDetail" and rBadEp.id = "12")
    rSeason = utRouteFor("/player/tv/7/season/2?episode=5")
    tuCheck("route tv season seg + episode query", rSeason.destination = "ShowDetail" and rSeason.season = 2 and rSeason.episode = 5)
    rSeasonQ = utRouteFor("/player/tv/7/season?season=4")
    tuCheck("route tv season missing seg falls to query", rSeasonQ.season = 4)
    rSeasonBad = utRouteFor("/player/tv/7/season/abc?season=4")
    tuCheck("route tv season bad seg blocks query", rSeasonBad.season = -1)
    tuCheck("route empty segments drop", utRouteFor("/player//movies/42").destination = "MovieDetail")
    tuCheck("route trailing slashes", utRouteFor("/player/movies/42///").destination = "MovieDetail")
    tuCheck("route fragment after slash", utRouteFor("/player/movies/42/#cast").destination = "MovieDetail")
    rUtf = utRouteFor("/player/person/5?name=Caf%C3%A9")
    tuEq("route utf8 decode", rUtf.name, "Café")
    rPlus = utRouteFor("/player/search?q=blade+runner")
    tuEq("route query plus is space", rPlus.query, "blade runner")
    rSegPlus = utRouteFor("/player/youtube/a+b")
    tuEq("route segment plus is space", rSegPlus.id, "a b")
    rRaw = utRouteFor("/player/person/5?name=%zz")
    tuEq("route bad escape stays raw", rRaw.name, "%zz")
    tuCheck("route settings plain no notify", not utRouteFor("/player/settings").opensNotifySettings)
    tuCheck("route settings path notify", utRouteFor("/player/settings/notifications").opensNotifySettings)
    tuCheck("route movies section no notify", not utRouteFor("/player/movies/1?section=notifications").opensNotifySettings)
    ' guide tune + hand-offs
    tune = utParseTuneSession({ session: { playlist_url: "/live/abc.m3u8" } })
    tuCheck("tune session ok", tune.ok and tune.playlistUrl = "/live/abc.m3u8")
    tuCheck("tune session missing fails", not utParseTuneSession({ message: "no" }).ok)
    tuCheck("tune session null fails", not utParseTuneSession({ session: invalid }).ok)
    tuEq("resolve server path joins", utResolveServerPath("http://x", "live/a.m3u8"), "http://x/live/a.m3u8")
    tuEq("resolve server path slash", utResolveServerPath("http://x", "/live/a.m3u8"), "http://x/live/a.m3u8")
    tuEq("resolve server path absolute", utResolveServerPath("http://x", "https://cdn/a.m3u8"), "https://cdn/a.m3u8")
    liveCh = { id: "livetv:9", number: 105, name: "News", liveTvChannelId: "9", mosaic: ["http://x/logo.png"] }
    lp = utGuideLivePlayable(liveCh, "News at Six", "http://x/live/9.m3u8")
    tuCheck("live playable shape", lp.itemType = "live_tv" and lp.itemId = "9" and lp.subtitle = "LIVE · CH 105 News" and lp.channelId = "livetv:9" and lp.channelNumber = 105 and lp.isLiveGuide)
    mpool = []
    for i = 1 to 5
        mpool.Push({ key: "track:" + iplIntStr(i), itemType: "track", itemId: iplIntStr(i), detailId: i, title: "Song " + iplIntStr(i), subtitle: "Artist " + iplIntStr(i), seconds: 200, posterUrl: "http://x/a.jpg", backdropUrl: "", year: 0, rating: 0.0 })
    end for
    mchan = { id: "music-test", number: 120, name: "Mix", isMusic: true, musicPool: mpool, programs: [] }
    mq = utGuideMusicPlayables("http://x", mchan, "3")
    tuEq("music queue count", mq.Count(), 5)
    tuEq("music queue rotates to active", mq[0].itemId, "3")
    tuEq("music queue wraps", mq[3].itemId, "1")
    tuEq("music queue subtitle", mq[0].subtitle, "Artist 3 · CH 120 Mix")
    tuCheck("music queue guide fields", mq[0].isLiveGuide and mq[0].channelId = "music-test" and mq[0].streamUrl = "http://x/api/player/stream/track/3")
    vprogs = [
        { itemType: "movie", itemId: "1", detailId: 1, title: "First", subtitle: "", artworkUrl: "", startSec: 1000&, endSec: 2000&, premiere: false },
        { itemType: "commercial", itemId: "c1", detailId: -1, title: "Ad", subtitle: "", artworkUrl: "", startSec: 2000&, endSec: 2060&, premiere: false },
        { itemType: "movie", itemId: "2", detailId: 2, title: "Second", subtitle: "", artworkUrl: "", startSec: 2060&, endSec: 3000&, premiere: false }
    ]
    vchan = { id: "type-movies", number: 101, name: "Movies", isMusic: false, musicPool: [], programs: vprogs }
    hand = utGuideVideoHandOff("http://x", vchan, vprogs[0], 1500&)
    tuEq("video hand-off resume offset", hand.primary.resumeMs, 500000&)
    tuEq("video hand-off queue count", hand.queue.Count(), 2)
    tuEq("video hand-off primary subtitle", hand.primary.subtitle, "CH 101 · Movies")
    tuEq("video hand-off commercial subtitle", hand.queue[0].subtitle, "Commercial Break · CH 101 Movies")
    tuCheck("video hand-off guide fields", hand.primary.isLiveGuide and hand.queue[1].channelNumber = 101)
    hand2 = utGuideVideoHandOff("http://x", vchan, vprogs[0], 500&)
    tuEq("video hand-off before start no resume", hand2.primary.resumeMs, 0&)

    ' the guide gutter (PlayerShell's tvContentStartPadding):
    ' the rail showing reserves 68dp = 136px so the collapsed
    ' pill never covers the channel column; hidden reserves 0
    tuEq("guide gutter rail shown", utGuideGutter(false), 136)
    tuEq("guide gutter rail hidden", utGuideGutter(true), 0)
    ' guide delivery: warm cache freshness (GuidePreload)
    tuEq("guide fresh window", utGuideFreshSec(), 600&)
    tuCheck("guide cache fresh", utGuideCacheFresh(1000&, 1005&, 12, "http://a", "http://a", 1599&))
    tuCheck("guide cache stale at boundary", not utGuideCacheFresh(1000&, 1005&, 12, "http://a", "http://a", 1600&))
    tuCheck("guide cache wrong base", not utGuideCacheFresh(1000&, 1005&, 12, "http://a", "http://b", 1100&))
    tuCheck("guide cache no base", not utGuideCacheFresh(1000&, 1005&, 12, "", "http://a", 1100&))
    tuCheck("guide cache never fetched", not utGuideCacheFresh(0&, 0&, 12, "http://a", "http://a", 1100&))
    tuCheck("guide cache empty build", not utGuideCacheFresh(1000&, 1005&, 0, "http://a", "http://a", 1100&))
    ' the completion witness: sources are stamped when a
    ' cycle settles, before its build runs — a build that
    ' never completed (or belongs to an older cycle) must
    ' not certify the lineup fresh
    tuCheck("guide cache build never completed", not utGuideCacheFresh(1000&, 0&, 12, "http://a", "http://a", 1100&))
    tuCheck("guide cache build predates sources", not utGuideCacheFresh(1000&, 999&, 12, "http://a", "http://a", 1100&))
    tuCheck("guide cache build at sources stamp", utGuideCacheFresh(1000&, 1000&, 12, "http://a", "http://a", 1100&))
    ' guide delivery: fetch waves (quick settles build #1, slow joins #2)
    tuEq("guide wave catalog quick", utGuideTagWave("gcat"), 1)
    tuEq("guide wave premieres quick", utGuideTagWave("gprem"), 1)
    tuEq("guide wave music slow", utGuideTagWave("gmusic"), 2)
    tuEq("guide wave songs slow", utGuideTagWave("gsongs"), 2)
    tuEq("guide wave playlists slow", utGuideTagWave("gplaylists"), 2)
    tuEq("guide wave detail slow", utGuideTagWave("gpldetail42"), 2)
    tuEq("guide wave live slow", utGuideTagWave("gliveepg"), 2)
    tuCheck("guide load tag set", utGuideIsLoadTag("gcat") and utGuideIsLoadTag("gpldetail7") and not utGuideIsLoadTag("gfavput") and not utGuideIsLoadTag("gtune") and not utGuideIsLoadTag("gmake"))
    pendQ = { gcat: true, gmusic: true }
    tuCheck("guide wave1 blocked by quick", not utGuideWaveSettled(pendQ, 1))
    tuCheck("guide wave2 blocked by slow", not utGuideWaveSettled(pendQ, 2))
    pendS = { gmusic: true, gpldetail3: true }
    tuCheck("guide wave1 settled over slow", utGuideWaveSettled(pendS, 1))
    tuCheck("guide wave2 outstanding", utGuideWaveOutstanding(pendS, 2))
    tuCheck("guide waves settled empty", utGuideWaveSettled({}, 1) and utGuideWaveSettled({}, 2))
    tuCheck("guide wave ignores session tags", utGuideWaveSettled({ gfavput: true }, 1))
    ' guide delivery: publish chunks (first 8, then every 24, rest at the end)
    tuCheck("chunk none yet", not utGuideChunkDue(0, 0, 100))
    tuCheck("chunk first screenful", utGuideChunkDue(8, 0, 100))
    tuCheck("chunk before screenful", not utGuideChunkDue(7, 0, 100))
    tuCheck("chunk next at +24", utGuideChunkDue(32, 8, 100))
    tuCheck("chunk waits under +24", not utGuideChunkDue(31, 8, 100))
    tuCheck("chunk remainder at end", utGuideChunkDue(100, 80, 100))
    tuCheck("chunk small lineup at end", utGuideChunkDue(5, 0, 5))
    tuCheck("chunk empty lineup", not utGuideChunkDue(0, 0, 0))
    tuCheck("chunk single none yet", not utGuideChunkDue(0, 0, 1))
    tuCheck("chunk single at end", utGuideChunkDue(1, 0, 1))
    tuCheck("chunk nine before screenful", not utGuideChunkDue(7, 0, 9))
    tuCheck("chunk nine first screenful", utGuideChunkDue(8, 0, 9))
    tuCheck("chunk nine remainder at end", utGuideChunkDue(9, 8, 9))

    st = tuState()
    print "UTILITY TESTS: "; st.passed; " passed, "; st.failed; " failed"
end sub
