' test_home.brs — desktop-harness tests for the TV Home pure
' logic (source/player/homelogic.brs): the catalog decoder,
' TitleCopies, the TvSpotlightHome shelf builder, the layout
' wire mapping, the editor helpers, and the screen id.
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
'            ~/workspace/soulsync-roku/source/player/animlogic.brs \
'            ~/workspace/soulsync-roku/components/tasks/ApiTask.brs \
'            ~/workspace/soulsync-roku/tests/test_home.brs
' All files share one scope; this file's main() is the entry point.
'
' The harness has no registry, so vaultScreenId() mints a fresh
' id per call there; only its FORMAT is asserted (on device the
' stored id round-trips, which the harness cannot emulate).

function tpState() as object
    if m.tp = invalid then m.tp = { passed: 0, failed: 0 }
    return m.tp
end function

sub tpCheck(name as string, cond as boolean)
    st = tpState()
    if cond
        st.passed = st.passed + 1
        print "PASS "; name
    else
        st.failed = st.failed + 1
        print "FAIL "; name
    end if
end sub

sub main()
    print "== screen id =="
    tpTestScreenId()
    print "== wide card art (#2819) =="
    tpTestWideArt()
    print "== boxed json types =="
    tpTestBoxedTypes()
    print "== catalog decoder =="
    fixture = tpCatalogFixture()
    tpTestDecoder(fixture)
    print "== title copies =="
    tpTestSoon()
    tpTestCopies(fixture)
    print "== layout wire =="
    tpTestLayoutWire()
    print "== shelves =="
    tpTestShelves(fixture)
    print "== editor helpers =="
    tpTestEditor(fixture)
    print "== progress =="
    tpTestProgress()
    print "== artwork resolve =="
    tpTestArtwork()
    print "== revocation markers =="
    tpTestRevocation()
    print "== rating scoring =="
    tpTestRatingScoring()
    print "== episode group badge =="
    tpTestEpisodeBadge()
    print "== copies 4k rules =="
    tpTestCopies4k()
    print "== collections =="
    tpTestCollections(fixture)
    print "== text + places + hash =="
    tpTestTextPlacesHash()
    print "== play action durations =="
    tpTestPlayDurations(fixture)
    print "== shelf branches =="
    tpTestShelfBranches(fixture)
    print "== motion engine =="
    tpTestAnim()
    print "== speed pass (fast rows, row cache, seasonal) =="
    tpTestSpeedPass(fixture)
    st = tpState()
    print ""
    print "HOME TESTS: "; st.passed; " passed, "; st.failed; " failed"
    if st.failed = 0 then print "ALL PASS"
end sub

' ------------------------------------------------------------ fixtures

function tpCatalogFixture() as object
    ' a video-catalog body in the wire's positional shape for
    ' movies/shows, object shape for episodes/youtube
    root = {
        fields: {
            movie: ["id", "title", "year", "content_rating", "rating", "genre_ids", "added_at", "has_poster", "has_backdrop", "tmdb_id", "library_id", "runtime_seconds", "studio"],
            show: ["id", "title", "year", "content_rating", "rating", "genre_ids", "added_at", "has_poster", "has_backdrop", "tmdb_id", "episode_count", "episodes", "network", "library_id"]
        },
        genres: { "1": "Drama", "2": "Action", "3": "Comedy" },
        movies: [
            [11, "Alpha", 2001, "PG-13", 7.5, [1, 2], "2026-12-01T00:00:00", true, true, 101, 1, 5400, "Studio A"],
            [12, "Alpha", 2001, "PG-13", 7.5, [1, 2], "2026-12-02T00:00:00", true, false, 101, 2, 5400, "Studio A"],
            [13, "Beta", 1999, "R", 8.25, [1], "2026-11-01T00:00:00", invalid, invalid, 102, 1, 3600, ""],
            [14, "Gamma", 2020, "", 0.0, [1, 3], "2026-10-01T00:00:00", true, false, 103, 1, 3000, ""],
            [15, "Delta", 2021, "", 6.0, [1], "2026-09-01T00:00:00", true, false, 104, 1, 3000, ""],
            [16, "Epsilon", 2022, "", 6.5, [1, 3], "2026-08-01T00:00:00", true, false, 105, 1, 3000, ""]
        ],
        shows: [
            [21, "Show One", 2010, "TV-MA", 9.0, [1], "2026-12-03T00:00:00", true, true, 201, 12, [[311, 1, 1, 60], [312, 1, 2, 60]], "HBO", 1]
        ],
        recent_episodes: [
            { id: 311, show_id: 21, show_title: "Show One", season_number: 1, episode_number: 1, title: "Pilot", has_still: true, added_at: "2026-12-05T00:00:00", season_id: 41, has_season_poster: true, air_date: "2026-12-01", runtime_seconds: 1800, overview: "The first.", new_in_show: 2, position_seconds: 900.0, duration_seconds: 1800, watched: false },
            { id: 312, show_id: 21, show_title: "Show One", season_number: 1, episode_number: 2, title: "Second", has_still: false, added_at: "2026-12-04T00:00:00", season_id: 41, has_season_poster: true, air_date: "2026-12-02", runtime_seconds: 1800, overview: "", new_in_show: 2 }
        ],
        youtube: [
            { id: "yt1", youtube_id: "yt1", title: "Video One", thumbnail_url: "https://i.ytimg.com/vi/yt1/hq.jpg", channel_id: "chan1", channel_title: "Chan", channel_avatar: "", added_at: "2026-12-01T00:00:00", duration_seconds: 600, view_count: 1500, quality: "1080p" }
        ],
        libraries: [
            { id: 1, kind: "movie", name: "Movies", main: true },
            { id: 2, kind: "movie", name: "Movies 4K", main: false, uhd: true },
            { id: 3, kind: "show", name: "TV", main: true }
        ],
        watched: { movie: ["13"], episode: [], youtube: [] },
        progress: { movie: { "14": { position_seconds: 1500.0, duration_seconds: 3000, watched: false } } }
    }
    return hmDecodeCatalog(root)
end function

' ------------------------------------------------------------ screen id

' a real roku hands values out of parsed json boxed: rkType folds those onto
' the names every decoder checks (the catalog decoded to nothing without it)
sub tpTestBoxedTypes()
    i = CreateObject("roInt")
    i.SetInt(7)
    f = CreateObject("roFloat")
    f.SetFloat(2.5)
    bo = CreateObject("roBoolean")
    bo.SetBoolean(true)
    tpCheck("boxed int is Integer", rkType(i) = "Integer")
    tpCheck("boxed float is Float", rkType(f) = "Float")
    tpCheck("boxed boolean is Boolean", rkType(bo) = "Boolean")
    tpCheck("plain int stays Integer", rkType(3) = "Integer")
    tpCheck("an array stays roArray", rkType([]) = "roArray")
    tpCheck("a string stays String", rkType("x") = "String")
end sub

sub tpTestWideArt()
    b = "http://srv"
    c = hmSpotCard()
    c.posterUrl = b + "/api/video/poster/season/3?w=500"
    c.backdropUrl = b + "/api/video/backdrop/show/2?w=1280"
    hmWideArt(b, c, "/api/video/poster/episode/7?w=500", "/api/video/poster/season/3?w=342", true)
    tpCheck("wide card takes the episode's still", c.posterUrl = b + "/api/video/poster/episode/7?w=500" and not c.fitWhole)
    c = hmSpotCard()
    hmWideArt(b, c, "", "/api/video/poster/show/2?w=342", true)
    tpCheck("nothing wide: the poster, shown whole", c.posterUrl = b + "/api/video/poster/show/2?w=342" and c.fitWhole)
    c = hmSpotCard()
    c.posterUrl = "p"
    c.backdropUrl = "bd"
    hmWideArt(b, c, "", "", true)
    tpCheck("older server: the card's backdrop", c.posterUrl = "bd" and not c.fitWhole)
    c = hmSpotCard()
    c.posterUrl = "p"
    c.backdropUrl = "bd"
    hmWideArt(b, c, "/x.jpg", "", false)
    tpCheck("youtube keeps its own pick", c.posterUrl = "bd")
end sub

sub tpTestScreenId()
    id = vaultScreenId()
    tpCheck("screen id format (roku- + 16 hex, len 21)", vaultIsScreenId(id))
    tpCheck("screen id prefix", left(id, 5) = "roku-")
    tpCheck("legacy 'phone' is not a screen id", not vaultIsScreenId("phone"))
    tpCheck("android id is not a roku screen id", not vaultIsScreenId("android-tv-abcdef012345"))
    tpCheck("empty is not a screen id", not vaultIsScreenId(""))
    tpCheck("uppercase hex rejected", not vaultIsScreenId("roku-ABCDEF0123456789"))
end sub

' ------------------------------------------------------------ decoder

sub tpTestDecoder(cat as object)
    tpCheck("6 movies decoded", cat.movies.Count() = 6)
    m1 = cat.movies[0]
    tpCheck("movie genre ids resolve via dictionary", m1.genres.Count() = 2 and m1.genres[0] = "Drama" and m1.genres[1] = "Action")
    tpCheck("movie fields (year/rating/studio/library)", m1.year = 2001 and m1.rating = 7.5 and m1.studio = "Studio A" and m1.libraryId = 1)
    m3 = cat.movies[2]
    tpCheck("has_poster defaults true, has_backdrop false", m3.hasPoster and not m3.hasBackdrop)
    tpCheck("movie place applied from root progress map", cat.movies[3].progress = 0.5)
    tpCheck("watched set parsed", cat.watched.movie.DoesExist("13"))
    tpCheck("libraries parsed with uhd flag", cat.libraries.Count() = 3 and cat.libraries[1].uhd = 1)
    s1 = cat.shows[0]
    tpCheck("show fields (network/episodes/count)", s1.network = "HBO" and s1.episodeCount = 12 and s1.firstEpisodeId = "311")
    ep = cat.recentEpisodes[0]
    tpCheck("episode progress from row fields", ep.progress = 0.5 and ep.newInShow = 2 and ep.hasSeasonPoster)
    yt = cat.youtube[0]
    tpCheck("youtube fields", yt.channelId = "chan1" and yt.durationSeconds = 600 and yt.viewCount = 1500.0)
    empty = hmDecodeCatalog(invalid)
    tpCheck("invalid catalog decodes empty", empty.movies.Count() = 0 and empty.libraries.Count() = 0)
end sub

' ------------------------------------------------------------ copies

sub tpTestSoon()
    tpCheck("a Home without its catalog asks again in 5 s", hmSoonSecs(0) = 5)
    tpCheck("then less often", hmSoonSecs(1) = 10 and hmSoonSecs(3) = 40)
    tpCheck("in the end once a minute", hmSoonSecs(4) = 60 and hmSoonSecs(400) = 60)
end sub

sub tpTestCopies(cat as object)
    copies = hmBuildCopies(cat)
    tpCheck("duplicate title folds to the main-library copy", hmCopiesMainId(copies.movieMain, "12", 12) = 11)
    tpCheck("4k badge when another copy is 4K", hmMovieHas4k(copies, 11, "11"))
    deduped = hmCopiesMovies(copies, cat.movies)
    tpCheck("copies list has each title once", deduped.Count() = 5)
    tpCheck("first copy kept is the main one", deduped[0].id = 11)
end sub

' ------------------------------------------------------------ layout wire

sub tpTestLayoutWire()
    layout = { version: 1, billboard: true, rows: [{ id: "continue", style: "wide", on: true }] }
    sharedBody = hmBuildLayoutPutBody(layout, true, "roku-0123456789abcdef")
    tpCheck("shared save carries device *", instr(1, sharedBody, """device"":""*""") > 0)
    tpCheck("shared save carries from_device", instr(1, sharedBody, """from_device"":""roku-0123456789abcdef""") > 0)
    ownBody = hmBuildLayoutPutBody(layout, false, "roku-0123456789abcdef")
    tpCheck("per-device save carries the screen id", instr(1, ownBody, """device"":""roku-0123456789abcdef""") > 0)
    tpCheck("per-device save has no from_device", instr(1, ownBody, "from_device") = 0)

    resp = ParseJSON("{""layout"":{""version"":1,""billboard"":false,""rows"":[{""id"":""continue"",""style"":""wide"",""on"":true}]},""catalog"":{""version"":1,""rows"":[{""id"":""continue"",""label"":""Continue watching"",""hint"":""h"",""styles"":[""wide"",""large""],""style"":""wide"",""on"":true}]},""scope"":""device""}")
    parsed = hmParseHomeLayoutResponse(resp)
    tpCheck("layout response parses", parsed.ok and parsed.layout.rows.Count() = 1)
    tpCheck("scope read from the response (device)", parsed.scope = "device")
    tpCheck("catalog defs parse with styles", parsed.catalog.rows.Count() = 1 and parsed.catalog.rows[0].styles.Count() = 2)

    def = hmDefaultLayout()
    hasWatchlist = false
    for each row in def.rows
        if row.id = "watchlist" then hasWatchlist = true
    end for
    tpCheck("default layout has the 15 client default rows (PlayerModels.defaultRows())", def.rows.Count() = 15)
    tpCheck("default layout has NO watchlist row (server removed it)", not hasWatchlist)
    tpCheck("default layout starts with continue", def.rows[0].id = "continue")
end sub

' ------------------------------------------------------------ shelves

sub tpTestShelves(cat as object)
    copies = hmBuildCopies(cat)
    continueData = ParseJSON("{""items"":[{""item_type"":""movie"",""item_id"":""13"",""position_seconds"":450,""duration_seconds"":3600,""finished"":false,""meta"":{""title"":""Beta"",""subtitle"":""1999""}},{""item_type"":""episode"",""item_id"":""311"",""position_seconds"":900,""duration_seconds"":1800,""finished"":false,""meta"":{""parent_id"":""21"",""subtitle"":""S1 E1"",""title"":""Pilot""}},{""item_type"":""track"",""item_id"":""99"",""position_seconds"":10,""duration_seconds"":100,""finished"":false,""meta"":{""title"":""Song""}}]}")
    continueItems = hmParseContinueItems(continueData)
    tpCheck("3 continue items parse", continueItems.Count() = 3)

    layout = { version: 1, billboard: true, rows: [
        { id: "continue", style: "wide", on: true },
        { id: "recent-movies", style: "standard", on: true },
        { id: "new-episodes", style: "wide", on: true },
        { id: "genre:movie:Drama", style: "standard", on: true },
        { id: "top-movies", style: "ranked", on: true },
        { id: "watchlist", style: "standard", on: false },
        { id: "youtube", style: "wide", on: true }
    ] }
    ctx = {
        base: "http://server:8008", catalog: cat, copies: copies,
        continueItems: continueItems, watchlist: [], albums: [],
        podcasts: [], books: [], collections: [], discover: [],
        month0: 0, dayOfMonth: 10
    }
    shelves = hmBuildShelves(layout, ctx)
    ids = []
    for each shelf in shelves
        ids.Push(shelf.id)
    end for
    tpCheck("shelves: continue, recent-movies, new-episodes, youtube (+because)", ids.Count() = 5)
    tpCheck("shelf order follows the layout", ids[0] = "continue" and ids[1] = "recent-movies" and ids[2] = "new-episodes" and ids[3] = "youtube")
    tpCheck("genre: rows skipped on TV", not tpHas(ids, "genre:movie:Drama"))
    tpCheck("top-movies has no TV branch", not tpHas(ids, "top-movies"))
    tpCheck("off rows skipped", not tpHas(ids, "watchlist"))
    ' the hero previews a youtube card by its video id (herologic heroTarget)
    tpCheck("youtube row card carries its preview id", shelves[3].cards[0].previewYoutubeId = "yt1")
    tpCheck("a movie card has no youtube preview id", shelves[1].cards[0].previewYoutubeId = "")

    cw = shelves[0]
    tpCheck("continue shelf drops the track item (TV renders 4 types)", cw.cards.Count() = 2)
    tpCheck("continue movie card carries progress", cw.cards[0].progress = 0.125)
    tpCheck("continue episode card opens EpisodeDetail", cw.cards[1].action.destination = "EpisodeDetail" and cw.cards[1].action.episode = 311)

    rm = shelves[1]
    tpCheck("recent-movies dedupes copies (5 cards)", rm.cards.Count() = 5)
    tpCheck("recent-movies first card is the newest main copy", rm.cards[0].title = "Alpha")
    tpCheck("4K badge on the folded title", rm.cards[0].badge = "4K")
    tpCheck("watched check on the watched movie", tpCardWatched(rm.cards, "Beta"))
    tpCheck("part-watched movie shows its bar, not the check", tpCardProgress(rm.cards, "Gamma") = 0.5)

    ne = shelves[2]
    tpCheck("new-episodes groups to one card per show", ne.cards.Count() = 1)
    tpCheck("grouped badge counts the new episodes", ne.cards[0].badge = "2 new")
    tpCheck("grouped card opens the show at the earliest episode", ne.cards[0].action.season = 1 and ne.cards[0].action.episode = 1)

    tpCheck("a because shelf is appended from the continue seed", ids[4] = "because-m-13")
    ' `*` on a continue card: off the row, and where the remote goes
    spec = hmContinueSpec(cw.cards[0])
    tpCheck("a continue card has a menu, with nothing of the music's", spec <> invalid and spec.rows[0].id = "cwdrop" and spec.rows[1].id = "cwwatched" and not spec.adding)
    tpCheck("another card has none", hmContinueSpec(shelves[1].cards[0]) = invalid and hmContinueSpec(invalid) = invalid)
    tpCheck("removed for good, not just forgotten", hmContinueDropPath(spec.cont) = "/api/player/progress?item_type=movie&item_id=13&dismiss=1")
    lone = hmHeld(hmSpotCard(), { itemType: "movie", itemId: "13", friend: { id: "f" } })
    tpCheck("a friend's title has no menu here", hmContinueSpec(lone) = invalid)
    lastKey = cw.cards[1].key
    firstKey = cw.cards[0].key
    cut = hmDropContinue(shelves, continueItems, spec.cont, firstKey)
    tpCheck("the movie is off the row and the list", cut.shelves[0].cards.Count() = 1 and cut.items.Count() = 2 and cut.shelves.Count() = 5)
    tpCheck("the remote goes to the next card", cut.standKey = lastKey)
    cut = hmDropContinue(cut.shelves, cut.items, { itemType: "episode", itemId: "311" }, lastKey)
    tpCheck("the last one takes its row with it", cut.shelves.Count() = 4 and cut.shelves[0].id = "recent-movies" and cut.standKey = "")
    because = shelves[4]
    tpCheck("because shelf has the genre matches", because.cards.Count() = 4)
    tpCheck("because title names the seed", because.title = "Because you watched Beta")
end sub

function tpHas(list as object, value as string) as boolean
    for each v in list
        if v = value then return true
    end for
    return false
end function

function tpCardWatched(cards as object, title as string) as boolean
    for each c in cards
        if c.title = title then return c.watched
    end for
    return false
end function

function tpCardProgress(cards as object, title as string) as float
    for each c in cards
        if c.title = title then return c.progress
    end for
    return -99.0
end function

' ------------------------------------------------------------ editor

sub tpTestEditor(cat as object)
    tpCheck("lib parse recent", hmLibParse("lib-recent:7").kind = "recent" and hmLibParse("lib-recent:7").libraryId = 7)
    tpCheck("lib parse memories", hmLibParse("home-memories").kind = "memories")
    tpCheck("lib parse rejects junk", hmLibParse("lib-recent:abc") = invalid and hmLibParse("continue") = invalid)
    tpCheck("collection row parse", hmCollectionRowParse("collection:42") = 42 and hmCollectionRowParse("collections") = 0)

    defs = {}
    defs["continue"] = { id: "continue", label: "Continue watching", hint: "h", styles: ["wide", "large"], style: "wide", on: true }
    styles = hmEditorRowStyles("continue", "wide", defs)
    tpCheck("editor styles come from the catalog def", styles.Count() = 2 and styles[0] = "wide")
    gStyles = hmEditorRowStyles("genre:movie:Drama", "standard", defs)
    tpCheck("genre rows fall back to all four styles", gStyles.Count() = 4)
    tpCheck("style labels are the web editor's words", hmStyleLabel("standard") = "Cards" and hmStyleLabel("wide") = "Wide stills" and hmStyleLabel("ranked") = "Top 10")

    libs = cat.libraries
    tpCheck("library title uses the library's current name", hmLibTitle("lib-recent:2", libs) = "Recently added in Movies 4K")
    tpCheck("hidden library rows are not visible", not hmLibVisible("lib-recent:99", libs))
    tpCheck("memories hidden without a home library", not hmLibVisible("home-memories", libs))

    rows = [
        { id: "continue", style: "wide", on: true },
        { id: "lib-recent:99", style: "standard", on: true },
        { id: "recent-movies", style: "standard", on: true }
    ]
    moved = hmMoveShownRow(rows, 0, false, libs)
    tpCheck("move swaps past the hidden row", moved[0].id = "recent-movies" and moved[1].id = "lib-recent:99" and moved[2].id = "continue")
    shown = hmEditorShownIndices(rows, libs)
    tpCheck("shown indices skip the hidden row", shown.Count() = 2 and shown[0] = 0 and shown[1] = 2)

    addable = hmAddableGenreRows(["Action", "Drama"], ["Drama"], [{ id: "genre:movie:Drama", style: "standard", on: true }])
    tpCheck("addable genres: movies then shows, minus existing", addable.Count() = 2 and addable[0].id = "genre:movie:Action" and addable[1].id = "genre:show:Drama")
    tpCheck("genre + library rows are removable, fixed rows are not", hmRowRemovable("genre:movie:X") and hmRowRemovable("lib-recent:1") and not hmRowRemovable("continue"))
end sub

' ------------------------------------------------------------ progress

sub tpTestProgress()
    tpCheck("ytProgress: half", hmYtProgress(30.0, 60, false) = 0.5)
    tpCheck("ytProgress: watched has no bar", hmYtProgress(30.0, 60, true) < 0)
    tpCheck("ytProgress: unstarted has no bar", hmYtProgress(0.0, 60, false) < 0)
    tpCheck("ytProgress: no duration has no bar", hmYtProgress(30.0, 0, false) < 0)
    tpCheck("progress fraction clamps", hmProgressFraction(120.0, 60.0) = 1.0)
    tpCheck("runtime format", hmFormatRuntime(5400) = "1h 30m" and hmFormatRuntime(1500) = "25m" and hmFormatRuntime(30) = "")
    tpCheck("pretty date", hmFormatPrettyDate("2026-12-05T00:00:00") = "Dec 5, 2026")
    tpCheck("view count", hmFormatViewCount(1500.0) = "1.5K views" and hmFormatViewCount(0.0) = "")
    tpCheck("id string from Integer", hmIdStr(11) = "11")
    tpCheck("id string from LongInteger", hmIdStr(11&) = "11")
end sub

' ------------------------------------------------------------ artwork

sub tpTestArtwork()
    base = "http://server:8008"
    tpCheck("library artwork gains size=thumb", hmResolveArtwork(base, "/api/library/v2/artwork/album/7") = base + "/api/library/v2/artwork/album/7?size=thumb")
    tpCheck("library artwork keeps an existing size", hmResolveArtwork(base, "/api/library/v2/artwork/album/7?size=full") = base + "/api/library/v2/artwork/album/7?size=full")
    tpCheck("library artwork appends with & when a query exists", hmResolveArtwork(base, "/api/library/v2/artwork/album/7?x=1") = base + "/api/library/v2/artwork/album/7?x=1&size=thumb")
    tpCheck("non-library artwork untouched", hmResolveArtwork(base, "/api/video/poster/movie/11?w=500") = base + "/api/video/poster/movie/11?w=500")
end sub

' ------------------------------------------------------------ revocation

sub tpTestRevocation()
    tpCheck("revocation: quoted token", apiIsRevocation("{""error"":""device_token_invalid""}"))
    tpCheck("revocation: quoted pick token", apiIsRevocation("{""error"":""device_pick_expired""}"))
    tpCheck("revocation: bare word is not enough", not apiIsRevocation("device_token_invalid"))
    tpCheck("revocation: a mention is not a token", not apiIsRevocation("{""error"":""the device_token_invalid thing""}"))
    tpCheck("revocation: unrelated body", not apiIsRevocation("{""error"":""nope""}"))
end sub

' ------------------------------------------------------------ rating scoring

function tpMovieOnlyCatalog(movies as object, genreName as string) as object
    root = {
        fields: {
            movie: ["id", "title", "year", "content_rating", "rating", "genre_ids", "added_at", "has_poster", "has_backdrop", "tmdb_id", "library_id", "runtime_seconds", "studio"],
            show: ["id", "title", "year", "content_rating", "rating", "genre_ids", "added_at", "has_poster", "has_backdrop", "tmdb_id", "episode_count", "episodes", "network", "library_id"]
        },
        genres: { "1": genreName },
        movies: movies, shows: [], recent_episodes: [], youtube: [],
        libraries: [{ id: 1, kind: "movie", name: "Movies", main: true }],
        watched: { movie: [], episode: [], youtube: [] }
    }
    return hmDecodeCatalog(root)
end function

sub tpTestRatingScoring()
    tpCheck("rating sentinel reads as zero", hmRatingOrZero(-1.0) = 0.0 and hmRatingOrZero(0.0) = 0.0 and hmRatingOrZero(7.5) = 7.5)

    ' seasonal (April = Thriller month): an unrated title scores
    ' (rating ?: 0.0) = 0, tying with a 0.0-rated title; the tie
    ' keeps catalog order. With the -1.0 sentinel leaking, the
    ' unrated title would score -2 and fall behind the 0.0 one.
    sCat = tpMovieOnlyCatalog([
        [31, "Unrated Tale", 2001, "", invalid, [1], "2026-12-01T00:00:00", true, false, 301, 1, 3000, ""],
        [32, "Zero Tale", 2002, "", 0.0, [1], "2026-12-01T00:00:00", true, false, 302, 1, 3000, ""],
        [33, "Peak Tale", 2003, "", 9.0, [1], "2026-12-01T00:00:00", true, false, 303, 1, 3000, ""],
        [34, "Quality Tale", 2004, "", 8.0, [1], "2026-12-01T00:00:00", true, false, 304, 1, 3000, ""],
        [35, "Regular Tale", 2005, "", 7.0, [1], "2026-12-01T00:00:00", true, false, 305, 1, 3000, ""]
    ], "Thriller")
    tpCheck("absent rating decodes as the -1 sentinel", sCat.movies[0].rating = -1.0)
    shelf = hmSeasonalShelf("http://server:8008", sCat, hmBuildCopies(sCat), 3, 10)
    tpCheck("seasonal shelf builds", shelf <> invalid and shelf.cards.Count() = 5)
    if shelf <> invalid and shelf.cards.Count() = 5
        tpCheck("seasonal order: rated first, unrated ties at zero", shelf.cards[0].title = "Peak Tale" and shelf.cards[3].title = "Unrated Tale" and shelf.cards[4].title = "Zero Tale")
    end if

    ' because-you-watched: same tie at the tail of the scores
    bCat = tpMovieOnlyCatalog([
        [41, "Seed Film", 2000, "", 5.0, [1], "2026-12-01T00:00:00", true, false, 401, 1, 3000, ""],
        [42, "Unrated Kin", 2001, "", invalid, [1], "2026-12-01T00:00:00", true, false, 402, 1, 3000, ""],
        [43, "Zero Kin", 2002, "", 0.0, [1], "2026-12-01T00:00:00", true, false, 403, 1, 3000, ""],
        [44, "Prime Kin", 2003, "", 7.0, [1], "2026-12-01T00:00:00", true, false, 404, 1, 3000, ""],
        [45, "Quality Kin", 2004, "", 6.0, [1], "2026-12-01T00:00:00", true, false, 405, 1, 3000, ""]
    ], "Drama")
    seeds = [{ itemType: "movie", itemId: "41", meta: invalid }]
    bShelves = hmBecauseShelves("http://server:8008", bCat, hmBuildCopies(bCat), seeds)
    tpCheck("because shelf builds from the seed", bShelves.Count() = 1 and bShelves[0].cards.Count() = 4)
    if bShelves.Count() = 1 and bShelves[0].cards.Count() = 4
        tpCheck("because order: unrated ties at zero", bShelves[0].cards[2].title = "Unrated Kin" and bShelves[0].cards[3].title = "Zero Kin")
    end if
end sub

' ------------------------------------------------------------ episode badge

sub tpTestEpisodeBadge()
    root = {
        fields: {
            movie: ["id", "title", "year", "content_rating", "rating", "genre_ids", "added_at", "has_poster", "has_backdrop", "tmdb_id", "library_id", "runtime_seconds", "studio"],
            show: ["id", "title", "year", "content_rating", "rating", "genre_ids", "added_at", "has_poster", "has_backdrop", "tmdb_id", "episode_count", "episodes", "network", "library_id"]
        },
        genres: { "1": "Drama" },
        movies: [],
        shows: [
            [21, "Show One", 2010, "TV-MA", 9.0, [1], "2026-12-03T00:00:00", true, true, 201, 12, [[311, 1, 1, 60], [312, 1, 2, 60], [313, 1, 3, 60]], "HBO", 3]
        ],
        recent_episodes: [
            { id: 313, show_id: 21, show_title: "Show One", season_number: 1, episode_number: 3, title: "Third", has_still: true, added_at: "2026-12-05T00:00:00", season_id: 41, has_season_poster: true, air_date: "2026-12-03", runtime_seconds: 1800, overview: "", new_in_show: 2 },
            { id: 312, show_id: 21, show_title: "Show One", season_number: 1, episode_number: 2, title: "Second", has_still: true, added_at: "2026-12-04T00:00:00", season_id: 41, has_season_poster: true, air_date: "2026-12-02", runtime_seconds: 1800, overview: "", new_in_show: 5 },
            { id: 311, show_id: 21, show_title: "Show One", season_number: 1, episode_number: 1, title: "Pilot", has_still: true, added_at: "2026-12-03T00:00:00", season_id: 41, has_season_poster: true, air_date: "2026-12-01", runtime_seconds: 1800, overview: "", new_in_show: 1 }
        ],
        youtube: [],
        libraries: [{ id: 3, kind: "show", name: "TV", main: true }],
        watched: { movie: [], episode: [], youtube: [] }
    }
    cat = hmDecodeCatalog(root)
    groups = hmGroupRecentEpisodes(cat.recentEpisodes)
    ' count = max(group size 3, NEWEST episode's new_in_show 2);
    ' the older episode's 5 must not win
    tpCheck("group count uses the newest episode's new_in_show", groups.Count() = 1 and groups[0].count = 3)
    card = hmNewEpisodeCard("http://server:8008", hmBuildCopies(cat), cat.watched, groups[0])
    tpCheck("badge reads 3 new", card.badge = "3 new")
    ' the server's wide pick (the show's banner) wins over the still
    groups[0].newest.landscapeUrl = "/api/video/banner/show/7?w=1280"
    card = hmNewEpisodeCard("http://server:8008", hmBuildCopies(cat), cat.watched, groups[0])
    tpCheck("new episode card draws the show's banner", card.backdropUrl = "http://server:8008/api/video/banner/show/7?w=1280")
    groups[0].newest.landscapeUrl = ""
    card = hmNewEpisodeCard("http://server:8008", hmBuildCopies(cat), cat.watched, groups[0])
    tpCheck("an older server's card keeps its still or backdrop", instr(1, card.backdropUrl, "/banner/") = 0 and card.backdropUrl <> "")
end sub

' ------------------------------------------------------------ copies 4k

sub tpTestCopies4k()
    ' only the PICK is 4K (it sits in the 4K main library): no badge
    aCat = tpMovieOnlyCatalog([
        [51, "Solo Peak", 2001, "", 7.0, [1], "2026-12-01T00:00:00", true, false, 501, 1, 3000, ""],
        [52, "Solo Peak", 2001, "", 7.0, [1], "2026-12-01T00:00:00", true, false, 501, 2, 3000, ""]
    ], "Drama")
    aCat.libraries = [
        { id: 1, idStr: "1", kind: "movie", name: "Movies", ownPage: false, isMain: true, inGuide: true, uhd: 1 },
        { id: 2, idStr: "2", kind: "movie", name: "Plain Movies", ownPage: false, isMain: false, inGuide: true, uhd: 0 }
    ]
    aCopies = hmBuildCopies(aCat)
    tpCheck("pick is the main-library copy", hmCopiesMainId(aCopies.movieMain, "52", 52) = 51)
    tpCheck("no 4K badge when only the pick is 4K", not hmMovieHas4k(aCopies, 51, "51"))

    ' is4k reads the RAW libraryId: a copy with no library rides
    ' the main library for the PICK (libraryOf fallback) but is
    ' not itself 4K, and the plain-library copy is not either
    bCat = tpMovieOnlyCatalog([
        [53, "Raw Deal", 2001, "", 7.0, [1], "2026-12-01T00:00:00", true, false, 502, 2, 3000, ""],
        [54, "Raw Deal", 2001, "", 7.0, [1], "2026-12-01T00:00:00", true, false, 502, invalid, 3000, ""]
    ], "Drama")
    bCat.libraries = [
        { id: 1, idStr: "1", kind: "movie", name: "Movies", ownPage: false, isMain: true, inGuide: true, uhd: 1 },
        { id: 2, idStr: "2", kind: "movie", name: "Plain Movies", ownPage: false, isMain: false, inGuide: true, uhd: 0 }
    ]
    bCopies = hmBuildCopies(bCat)
    tpCheck("library-less copy is the pick via the fallback", hmCopiesMainId(bCopies.movieMain, "53", 53) = 54)
    tpCheck("no 4K badge from a raw-libraryId read", not hmMovieHas4k(bCopies, 54, "54"))
end sub

' ------------------------------------------------------------ collections

sub tpTestCollections(cat as object)
    parsed = hmParseCollections({ collections: [
        { id: 7, name: "Hidden Coll", media_type: "movie", home: false, members: [11, 13, 14] },
        { id: 8, name: "Shown Coll", media_type: "movie", home: true, members: [11, 13, 14] },
        { id: 9, name: "Unflagged Coll", media_type: "movie", members: [11, 13, 14] }
    ] })
    tpCheck("collection home flag parses", parsed.Count() = 3 and parsed[0].home = false and parsed[1].home = true and parsed[2].home = false)

    copies = hmBuildCopies(cat)
    layout = { version: 1, billboard: true, rows: [
        { id: "collection:7", style: "standard", on: true },
        { id: "collection:8", style: "standard", on: true },
        { id: "collection:9", style: "standard", on: true }
    ] }
    ctx = {
        base: "http://server:8008", catalog: cat, copies: copies,
        continueItems: [], watchlist: [], albums: [],
        podcasts: [], books: [], collections: parsed, discover: [],
        month0: 0, dayOfMonth: 10
    }
    shelves = hmBuildShelves(layout, ctx)
    tpCheck("only the home-flagged collection row renders", shelves.Count() = 1 and shelves[0].id = "collection:8")
    if shelves.Count() = 1
        tpCheck("collection row carries members + See all", shelves[0].cards.Count() = 4)
    end if

    ' the collections shelf: a poster served from the collections
    ' endpoint is a placeholder, never card art — the member
    ' poster stands instead; a real poster path is used as-is
    parsed2 = hmParseCollections({ collections: [
        { id: 5, name: "Poster Coll", media_type: "movie", poster: "/api/video/collections/5/poster.jpg", member_posters: ["/api/video/poster/movie/11?w=342"], members: [11, 13] },
        { id: 6, name: "Own Poster Coll", media_type: "movie", poster: "/api/video/poster/movie/13?w=342", member_posters: [], members: [13] }
    ] })
    layout2 = { version: 1, billboard: true, rows: [{ id: "collections", style: "standard", on: true }] }
    ctx2 = {
        base: "http://server:8008", catalog: cat, copies: copies,
        continueItems: [], watchlist: [], albums: [],
        podcasts: [], books: [], collections: parsed2, discover: [],
        month0: 0, dayOfMonth: 10
    }
    shelves2 = hmBuildShelves(layout2, ctx2)
    tpCheck("collections shelf builds (2 collections + See all)", shelves2.Count() = 1 and shelves2[0].cards.Count() = 3)
    if shelves2.Count() = 1 and shelves2[0].cards.Count() = 3
        tpCheck("collections-endpoint poster rejected for member poster", shelves2[0].cards[0].posterUrl = "http://server:8008/api/video/poster/movie/11?w=342")
        tpCheck("a real collection poster is used", shelves2[0].cards[1].posterUrl = "http://server:8008/api/video/poster/movie/13?w=342")
    end if
end sub

' ------------------------------------------------------------ text / places / hash

sub tpTestTextPlacesHash()
    tpCheck("split at an unspaced bullet", hmSplitFirst("Show Name•S1 E1") = "Show Name")
    tpCheck("split at an unspaced middot", hmSplitFirst("Show Name·S1 E1") = "Show Name")
    tpCheck("split chain is sequential and untrimmed", hmSplitFirst("A · B • C") = "A ")
    tpCheck("split with no separator keeps the string", hmSplitFirst("Plain") = "Plain")

    movies = [
        { idStr: "1", placeWatched: true, positionSeconds: 50.0, durationSeconds: 100, progress: 0.5 },
        { idStr: "2", placeWatched: false, positionSeconds: 0.0, durationSeconds: -1, progress: -1.0 },
        { idStr: "3", placeWatched: true, positionSeconds: 25.0, durationSeconds: 50, progress: 0.5 }
    ]
    places = {
        "1": { position_seconds: 10.0, duration_seconds: 200 },
        "2": { watched: true, position_seconds: 5.0, duration_seconds: 50 },
        "3": { watched: false }
    }
    out = hmApplyMoviePlaces(movies, places)
    tpCheck("a place without watched resets the flag", out[0].placeWatched = false)
    tpCheck("a place's position and duration apply", out[0].positionSeconds = 10.0 and out[0].durationSeconds = 200)
    tpCheck("place progress recomputed", out[0].progress = 0.05)
    tpCheck("a place with watched sets the flag", out[1].placeWatched = true and out[1].progress < 0)
    tpCheck("a place without position resets it", out[2].positionSeconds = 0.0 and out[2].durationSeconds = -1)

    tpCheck("catalog hash is stable for the same body", hmCatalogBodyHash("{""a"":1}") = hmCatalogBodyHash("{""a"":1}"))
    tpCheck("catalog hash changes with the body", hmCatalogBodyHash("{""a"":1}") <> hmCatalogBodyHash("{""a"":2}"))
    tpCheck("catalog hash of an empty body never matches", hmCatalogBodyHash("") = "")
end sub

' ------------------------------------------------------------ play durations

sub tpTestPlayDurations(cat as object)
    copies = hmBuildCopies(cat)

    ytRoot = {
        fields: { movie: [], show: [] }, genres: {},
        movies: [], shows: [], recent_episodes: [],
        youtube: [
            { id: "yt9", youtube_id: "yt9", title: "Clip", thumbnail_url: "", channel_id: "", channel_title: "Chan", channel_avatar: "", added_at: "2026-12-01T00:00:00", duration_seconds: 245, view_count: 10, quality: "" }
        ],
        libraries: [], watched: { movie: [], episode: [], youtube: [] }
    }
    ytCatalog = hmDecodeCatalog(ytRoot)
    ytItems = hmParseContinueItems(ParseJSON("{""items"":[{""item_type"":""youtube"",""item_id"":""yt9"",""position_seconds"":30,""meta"":{""title"":""Clip"",""subtitle"":""Chan""}}]}"))
    ytCard = hmTvContinueCard("http://server:8008", ytCatalog, hmBuildCopies(ytCatalog), ytItems[0], "cc")
    tpCheck("youtube continue fallback plays", ytCard.action.kind = "play")
    tpCheck("youtube durationMs falls back to the catalog video", ytCard.action.durationMs = 245000&)
    tpCheck("youtube resumeMs rides along", ytCard.action.resumeMs = 30000&)
    tpCheck("youtube continue card carries its preview id", ytCard.previewYoutubeId = "yt9")

    ' (built as a literal, not ParseJSON: the brs lexer rejects
    ' a bullet inside a string that also carries "" escapes)
    epMeta = { title: "Orphan", subtitle: "Some Show • S1 E1", artwork: "", backdrop: "", href: "", parentId: "", parentTitle: "", backdropPresent: false, artworkPresent: false }
    epItems = [{ itemType: "episode", itemId: "999", positionSeconds: 12.0, durationSeconds: 42.0, finished: false, meta: epMeta, updatedAt: "" }]
    epCard = hmTvContinueCard("http://server:8008", cat, copies, epItems[0], "cc")
    tpCheck("episode continue fallback plays", epCard.action.kind = "play")
    tpCheck("episode durationMs from the item", epCard.action.durationMs = 42000&)

    homeItems = hmParseContinueItems(ParseJSON("{""items"":[{""item_type"":""home"",""item_id"":""h1"",""position_seconds"":5,""duration_seconds"":90,""meta"":{""title"":""Home Clip""}}]}"))
    homeCard = hmTvContinueCard("http://server:8008", cat, copies, homeItems[0], "cc")
    tpCheck("home fallback carries no durationMs", homeCard.action.kind = "play" and homeCard.action.durationMs = 0&)
end sub

' ------------------------------------------------------------ shelf branches

sub tpTestShelfBranches(cat as object)
    copies = hmBuildCopies(cat)
    watchlist = hmParseWatchlistItems(ParseJSON("{""items"":[{""item_type"":""movie"",""item_id"":""13""},{""item_type"":""show"",""item_id"":""21""}]}"))
    albums = hmParseAlbums(ParseJSON("{""albums"":[{""id"":71,""title"":""Album One"",""image_url"":"""",""artist_name"":""Artist"",""year"":2020,""track_count"":9}]}"))
    podcasts = hmParsePodcasts(ParseJSON("{""podcasts"":[{""id"":81,""feed_url"":""http://feed"",""title"":""Pod One"",""author"":""Host"",""artwork_url"":""/api/podcasts/81/art.jpg"",""description"":""d""}]}"))
    layout = { version: 1, billboard: true, rows: [
        { id: "watchlist", style: "standard", on: true },
        { id: "recent-music", style: "standard", on: true },
        { id: "podcasts", style: "standard", on: true }
    ] }
    ctx = {
        base: "http://server:8008", catalog: cat, copies: copies,
        continueItems: [], watchlist: watchlist, albums: albums,
        podcasts: podcasts, books: [], collections: [], discover: [],
        month0: 0, dayOfMonth: 10
    }
    shelves = hmBuildShelves(layout, ctx)
    ids = []
    for each shelf in shelves
        ids.Push(shelf.id)
    end for
    tpCheck("watchlist, recent-music and podcasts shelves build", tpHas(ids, "watchlist") and tpHas(ids, "recent-music") and tpHas(ids, "podcasts"))
    for each shelf in shelves
        if shelf.id = "watchlist"
            tpCheck("watchlist shelf resolves movie and show cards", shelf.cards.Count() = 2 and shelf.cards[0].title = "Beta" and shelf.cards[1].title = "Show One")
        else if shelf.id = "recent-music"
            tpCheck("recent-music shelf is square album cards", shelf.form = "square" and shelf.cards.Count() = 1 and shelf.cards[0].title = "Album One")
        else if shelf.id = "podcasts"
            tpCheck("podcasts shelf carries the show", shelf.cards.Count() = 1 and shelf.cards[0].title = "Pod One" and shelf.cards[0].subtitle = "Host")
        end if
    end for
end sub

sub tpNear(name as string, got as float, want as float, eps as float)
    d = got - want
    if d < 0 then d = -d
    tpCheck(name, d <= eps)
end sub

sub tpTestAnim()
    ' the clamp + easings (animlogic.brs, docs/motion-study.md)
    tpCheck("clamp below", anClamp01(-0.5) = 0.0)
    tpCheck("clamp above", anClamp01(1.5) = 1.0)
    tpCheck("clamp inside", anClamp01(0.25) = 0.25)
    tpCheck("linear is identity", anEaseLinear(0.3) = 0.3)
    tpCheck("fosi starts at 0", anEaseFastOutSlowIn(0.0) = 0.0)
    tpCheck("fosi ends at 1", anEaseFastOutSlowIn(1.0) = 1.0)
    e25 = anEaseFastOutSlowIn(0.25)
    e50 = anEaseFastOutSlowIn(0.5)
    e75 = anEaseFastOutSlowIn(0.75)
    tpCheck("fosi quarter in range", e25 > 0.15 and e25 < 0.35)
    tpCheck("fosi mid runs fast", e50 > 0.7 and e50 < 0.85)
    tpCheck("fosi three-quarter in range", e75 > 0.9 and e75 < 0.99)
    tpCheck("fosi is monotonic", anEaseFastOutSlowIn(0.1) < anEaseFastOutSlowIn(0.3) and anEaseFastOutSlowIn(0.3) < anEaseFastOutSlowIn(0.6) and anEaseFastOutSlowIn(0.6) < anEaseFastOutSlowIn(0.9))
    tpNear("diagonal bezier is identity", anBezierY(0.3, 0.0, 0.0, 1.0, 1.0), 0.3, 0.001)
    tpNear("lerp midpoint", anLerpF(10.0, 20.0, 0.5), 15.0, 0.0001)
    pair = anValueAt([0.0, 100.0], [50.0, 200.0], 0.5)
    tpCheck("pair value lerps both axes", pair[0] = 25.0 and pair[1] = 150.0)

    ' a plain tween: delay holds the from value, the end lands exact
    tw = { from: 0.0, to: 1.0, dur: 220.0, delay: 100.0, ease: "fosi" }
    ev = anTweenEval(tw, 50.0)
    tpCheck("tween waits out its delay", not ev.done and ev.value = 0.0)
    ev = anTweenEval(tw, 210.0)
    tpCheck("tween mid-flight is partial", not ev.done and ev.value > 0.5 and ev.value < 1.0)
    ev = anTweenEval(tw, 320.0)
    tpCheck("tween lands exactly on to", ev.done and ev.value = 1.0)
    ev = anTweenEval(tw, 900.0)
    tpCheck("tween stays landed", ev.done and ev.value = 1.0)
    tw0 = { from: 3.0, to: 7.0, dur: 0.0, delay: 0.0, ease: "fosi" }
    ev = anTweenEval(tw0, 0.0)
    tpCheck("zero-duration tween is instant", ev.done and ev.value = 7.0)
    twp = { from: [100.0, 200.0], to: [300.0, 400.0], dur: 100.0, delay: 0.0, ease: "linear" }
    ev = anTweenEval(twp, 50.0)
    tpCheck("pair tween halves both axes", ev.value[0] = 200.0 and ev.value[1] = 300.0)

    ' the PIN shake keyframes (ProfilePicker.kt:473): one eased
    ' 55 ms step per offset, resting back at 0
    shake = { keys: [0.0, 22.0, -18.0, 14.0, -10.0, 6.0, 0.0], segMs: 55.0, delay: 0.0, ease: "fosi" }
    ev = anKeysEval(shake, 0.0)
    tpCheck("shake starts at rest", not ev.done and ev.value = 0.0)
    ev = anKeysEval(shake, 55.0)
    tpCheck("shake hits the first offset", not ev.done and ev.value = 22.0)
    ev = anKeysEval(shake, 27.5)
    tpCheck("shake eases toward the offset", not ev.done and ev.value > 11.0 and ev.value < 22.0)
    ev = anKeysEval(shake, 110.0)
    tpCheck("shake hits the second offset", not ev.done and ev.value = -18.0)
    ev = anKeysEval(shake, 330.0)
    tpCheck("shake rests at the end", ev.done and ev.value = 0.0)
    ev = anKeysEval(shake, 800.0)
    tpCheck("shake stays rested", ev.done and ev.value = 0.0)

    ' the guards: a non-positive keyframe step would divide
    ' by zero — it is instant-complete on the last key
    ' instead (and still waits out its delay first)
    shake0 = { keys: [0.0, 22.0, -18.0, 5.0], segMs: 0.0, delay: 0.0, ease: "fosi" }
    ev = anKeysEval(shake0, 0.0)
    tpCheck("zero segMs lands on the last key", ev.done and ev.value = 5.0)
    ev = anKeysEval(shake0, 400.0)
    tpCheck("zero segMs stays landed", ev.done and ev.value = 5.0)
    shake0d = { keys: [0.0, 22.0, 5.0], segMs: 0.0, delay: 100.0, ease: "fosi" }
    ev = anKeysEval(shake0d, 50.0)
    tpCheck("zero segMs waits out its delay", not ev.done and ev.value = 0.0)

    ' a shape-mismatched pair (pair on one side, scalar on
    ' the other) cannot lerp — it evaluates straight to
    ' `to` rather than indexing into a scalar
    mm = anValueAt([0.0, 100.0], 42.0, 0.5)
    tpCheck("pair-from scalar-to evaluates to to", mm = 42.0)
    mm = anValueAt(7.0, [10.0, 20.0], 0.5)
    tpCheck("scalar-from pair-to evaluates to to", mm[0] = 10.0 and mm[1] = 20.0)
end sub

' the Dec 16 speed pass: positional rows decode through the index
' path exactly as through hmCell; the row cache hands back the same
' rows; the seasonal row's top 50 equal the old build-every-card way
sub tpTestSpeedPass(cat as object)
    genreMap = { "1": "Drama", "2": "Action" }
    mf = hmFieldIndexMap(["id", "title", "year", "content_rating", "rating", "genre_ids", "added_at", "has_poster", "has_backdrop", "tmdb_id", "library_id", "runtime_seconds", "studio", "collection"])
    rows = [
        [11, "Alpha", 2001, "PG-13", 7.5, [1, 2, "Noir", 9], "2026-12-01", true, true, 101, 1, 5400, "Studio A", "Saga"],
        ["12", "Beta", "1999", invalid, "8.5", invalid, invalid, invalid, 1, invalid, invalid, invalid],
        [13, "", 2001],
        [invalid, "No id"],
        [14, "Short"]
    ]
    mcols = hmMovieCols(mf)
    for i = 0 to rows.Count() - 1
        a = hmDecodeMovie(rows[i], mf, genreMap)
        b = hmDecodeMovieRow(rows[i], mcols, genreMap)
        same = false
        if a = invalid and b = invalid then same = true
        if a <> invalid and b <> invalid then same = FormatJSON(a) = FormatJSON(b)
        tpCheck("fast movie row " + i.toStr() + " decodes the same", same)
    end for
    sf = hmFieldIndexMap(["id", "title", "year", "content_rating", "rating", "genres", "added_at", "has_poster", "has_backdrop", "tmdb_id", "episode_count", "episodes", "network", "library_id"])
    srows = [
        [21, "Show One", 2010, "TV-MA", 9.0, ["1", "Drama"], "2026-12-03", true, true, 201, 12, [[311, 1, 1, 60], "junk"], "HBO", 1],
        [22, "Show Two", 2011, "", invalid, invalid, "", invalid, invalid, invalid, invalid, invalid, invalid, invalid]
    ]
    scols = hmMovieCols(sf)
    for i = 0 to srows.Count() - 1
        a = hmDecodeShow(srows[i], sf, genreMap)
        b = hmDecodeShowRow(srows[i], scols, genreMap)
        tpCheck("fast show row " + i.toStr() + " decodes the same", FormatJSON(a) = FormatJSON(b))
    end for

    copies = hmBuildCopies(cat)
    layout = { version: 1, billboard: true, rows: [
        { id: "recent-movies", style: "standard", on: true },
        { id: "new-episodes", style: "wide", on: true },
        { id: "youtube", style: "wide", on: true },
        { id: "seasonal", style: "standard", on: true },
        { id: "recent-shows", style: "standard", on: true }
    ] }
    ctx = {
        base: "http://server:8008", catalog: cat, copies: copies,
        continueItems: [], watchlist: [], albums: [],
        podcasts: [], books: [], collections: [], discover: [],
        month0: 11, dayOfMonth: 16
    }
    plain = FormatJSON(hmBuildShelves(layout, ctx))
    ctx.rowCache = {}
    first = FormatJSON(hmBuildShelves(layout, ctx))
    tpCheck("row cache filled", ctx.rowCache.Count() = 5)
    second = FormatJSON(hmBuildShelves(layout, ctx))
    tpCheck("first cached build = uncached build", first = plain)
    tpCheck("cache hit build = uncached build", second = plain)
    ctx.dayOfMonth = 17
    hmBuildShelves(layout, ctx)
    tpCheck("seasonal keyed by day", ctx.rowCache.Count() = 6)

    ' seasonal: build every matching card, sort, take 50 (the old way)
    movies = []
    for i = 1 to 70
        movies.Push([1000 + i, "Film " + i.toStr(), 2000, "PG", (i mod 9) * 1.0, [1], "2026-01-01", true, false, 0, 1, 3000, ""])
    end for
    movies.Push([2000, "A Christmas Story", 1983, "PG", 7.0, [2], "2026-01-01", true, false, 0, 1, 3000, ""])
    big = hmDecodeCatalog({
        fields: { movie: ["id", "title", "year", "content_rating", "rating", "genre_ids", "added_at", "has_poster", "has_backdrop", "tmdb_id", "library_id", "runtime_seconds", "studio"], show: [] },
        genres: { "1": "Family", "2": "Comedy" }, movies: movies, shows: []
    })
    bigCopies = hmBuildCopies(big)
    shelf = hmSeasonalShelf("http://s", big, bigCopies, 11, 16)
    spec = hmSeasonalSpec(11, 16)
    scored = []
    for each mv in hmCopiesMovies(bigCopies, big.movies)
        kw = hmKwMatch(mv.title, mv.collection, spec.keywords)
        gm = hmGenreHit(mv.genres, spec.genres)
        if kw or gm
            score = hmRatingOrZero(mv.rating) * 2.0
            if kw then score = score + 100.0
            scored.Push({ score: score, card: hmMovieSpotCard("http://s", bigCopies, big.watched, "season-m", mv, mv.progress, "") })
        end if
    end for
    want = []
    for each e in hmTake(hmSortScoredDesc(scored), 50)
        want.Push(e.card)
    end for
    tpCheck("seasonal top 50 as before", shelf <> invalid and FormatJSON(shelf.cards) = FormatJSON(want))
    tpCheck("seasonal keyword title leads", shelf <> invalid and shelf.cards[0].title = "A Christmas Story")
end sub
