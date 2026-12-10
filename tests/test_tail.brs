' test_tail.brs — desktop-harness tests for the tail
' milestone 1's pure logic: the person page rules
' (source/player/videologic.brs vp*), the search rules
' (source/player/searchlogic.brs se*), and the share
' detail rules (source/player/sharelogic.brs sh*).
'
' Run from the harness directory:
'   ./run.sh ~/workspace/soulsync-roku/source/connect/codecs.brs \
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
'            ~/workspace/soulsync-roku/source/player/searchlogic.brs \
'            ~/workspace/soulsync-roku/source/player/sharelogic.brs \
'            ~/workspace/soulsync-roku/tests/test_tail.brs
' All files share one scope; this file's main() is the entry point.

function ttState() as object
    if m.tt = invalid then m.tt = { passed: 0, failed: 0 }
    return m.tt
end function

sub ttCheck(name as string, cond as boolean)
    st = ttState()
    if cond
        st.passed = st.passed + 1
        print "PASS "; name
    else
        st.failed = st.failed + 1
        print "FAIL "; name
    end if
end sub

sub ttEq(name as string, got as dynamic, want as dynamic)
    ttCheck(name + " [got=" + ttStr(got) + " want=" + ttStr(want) + "]", got = want)
end sub

function ttStr(v as dynamic) as string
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

function ttCredit(kind as string, tmdbId as integer, title as string) as object
    return { kind: kind, tmdbId: tmdbId, title: title, role: "", department: "", jobs: [], yearText: "", date: "", poster: "", popularity: 0.0, rating: -1.0, votes: 0, upcoming: false, libraryId: -1, watch: invalid }
end function

sub testPersonParse()
    raw = {
        name: "Jane Actor",
        biography: "Born to act.",
        birthday: "1980-05-04",
        known_for: "Acting",
        photo: "https://img/p.jpg",
        credits: [
            { kind: "movie", tmdb_id: 11, title: "First Film", year: 1999, library_id: 5, popularity: 9.5 },
            { kind: "show", tmdb_id: 22, title: "Second Show", year: "2001" }
        ],
        up_next: [
            { kind: "show", library_id: 7, title: "Second Show" }
        ]
    }
    p = vpParsePerson(raw)
    ttCheck("person parse lands", p <> invalid)
    ttEq("person name", p.name, "Jane Actor")
    ttEq("person credits", p.credits.Count(), 2)
    ttEq("credit year number primitive", p.credits[0].yearText, "1999")
    ttEq("credit year text primitive", p.credits[1].yearText, "2001")
    ttEq("credit library id", p.credits[0].libraryId, 5)
    ttEq("credit no library id", p.credits[1].libraryId, -1)
    ttEq("person up next", p.upNext.Count(), 1)
    ttEq("title library id", p.upNext[0].libraryId, 7)
    ' name is required: without it the whole decode fails
    ttCheck("person without name fails", vpParsePerson({ biography: "x" }) = invalid)
    ' a fractional Int field fails the decode (kotlinx)
    bad = { name: "X", credits: [{ kind: "movie", tmdb_id: 1, votes: 4.5 }] }
    ttCheck("person fractional votes fails", vpParsePerson(bad) = invalid)
    ' the year primitive "null" reads as no year
    p2 = vpParsePerson({ name: "Y", credits: [{ kind: "movie", tmdb_id: 3, year: "null" }] })
    ttEq("year null text", p2.credits[0].yearText, "")
    ' library: a title without its required library_id
    ' fails the whole library half
    ttCheck("library bad title fails", vpParsePersonLibrary({ titles: [{ kind: "movie", title: "T" }] }) = invalid)
    lib = vpParsePersonLibrary({ name: "Jane Actor", can_follow: true, following: true, collaborators: [{ tmdb_id: 9, name: "Bob", shared: 4, job: "Director" }] })
    ttCheck("library parse lands", lib <> invalid)
    ttEq("library can follow", lib.canFollow, true)
    ttEq("library collaborator", lib.collaborators[0].name, "Bob")
    ttCheck("collaborator without name fails", vpParsePersonLibrary({ collaborators: [{ tmdb_id: 9 }] }) = invalid)
end sub

sub testPersonRules()
    c1 = ttCredit("movie", 11, "Alpha")
    c1.jobs = [{ department: "Acting", role: "Hero" }, { department: "Directing", role: "Director" }, { department: "Acting", role: "Cameo" }]
    c1.role = "Hero"
    c1.department = "Acting"
    ttEq("departments distinct", vpDepartmentsOf(c1).Count(), 2)
    ttEq("rolein null dept", vpRoleIn(c1, ""), "Hero")
    ttEq("rolein acting jobs", vpRoleIn(c1, "Acting"), "Hero, Cameo")
    ttEq("rolein directing", vpRoleIn(c1, "Directing"), "Director")
    ttEq("rolein missing dept", vpRoleIn(c1, "Writing"), "")
    c2 = ttCredit("movie", 12, "Beta")
    ttEq("departments fallback acting", vpDepartmentsOf(c2)[0], "Acting")
    ' dedupe: first of a kind:id wins, kinds split
    d = vpCreditsDedup([c1, c1, ttCredit("show", 11, "Alpha Series")])
    ttEq("dedup count", d.Count(), 2)
    ttEq("dedup keeps show twin", d[1].title, "Alpha Series")
    ' tabs: Acting first, then count desc, then name
    a1 = ttCredit("movie", 1, "A")
    a1.jobs = [{ department: "Acting", role: "x" }]
    a2 = ttCredit("movie", 2, "B")
    a2.jobs = [{ department: "Acting", role: "x" }]
    d1 = ttCredit("movie", 3, "C")
    d1.jobs = [{ department: "Directing", role: "x" }]
    d2 = ttCredit("movie", 4, "D")
    d2.jobs = [{ department: "Directing", role: "x" }]
    d3 = ttCredit("movie", 5, "E")
    d3.jobs = [{ department: "Directing", role: "x" }]
    tabs = vpTabs([a1, a2, d1, d2, d3])
    ttEq("tabs acting first", tabs[0].department, "Acting")
    ttEq("tabs directing count", tabs[1].count, 3)
    ' filter
    own = ttCredit("movie", 6, "Owned")
    own.libraryId = 42
    sh1 = ttCredit("show", 7, "Show")
    ttEq("filter owned", vpFilter([own, sh1], "", "owned").Count(), 1)
    ttEq("filter missing", vpFilter([own, sh1], "", "missing").Count(), 1)
    ttEq("filter show", vpFilter([own, sh1], "", "show").Count(), 1)
    ttEq("filter movie", vpFilter([own, sh1], "", "movie").Count(), 1)
    ttEq("filter dept acting", vpFilter([a1, d1], "Acting", "all").Count(), 1)
    ' show options: ALL always; a filter covering
    ' everything or nothing drops out
    opts = vpShowOptions([own, sh1], "")
    ttEq("show options all first", opts[0].key, "all")
    hasOwned = false
    hasMovie = false
    for each o in opts
        if o.key = "owned" then hasOwned = true
        if o.key = "movie" then hasMovie = true
    end for
    ttCheck("show options owned kept", hasOwned)
    ttCheck("show options movie kept", hasMovie)
    opts2 = vpShowOptions([own], "")
    ttEq("show options single owned only all", opts2.Count(), 1)
    ' sort: newest puts the dateless first, rated gates
    ' on 50 votes
    n1 = ttCredit("movie", 1, "Old")
    n1.date = "2001-01-01"
    n1.yearText = "2001"
    n2 = ttCredit("movie", 2, "New")
    n2.date = "2020-01-01"
    n2.yearText = "2020"
    n3 = ttCredit("movie", 3, "Dateless")
    sorted = vpSort([n1, n2, n3], "newest")
    ttEq("sort newest dateless first", sorted[0].title, "Dateless")
    ttEq("sort newest then new", sorted[1].title, "New")
    sorted = vpSort([n1, n2, n3], "oldest")
    ttEq("sort oldest first", sorted[0].title, "Old")
    r1 = ttCredit("movie", 4, "Loved By Few")
    r1.rating = 9.9
    r1.votes = 10
    r2 = ttCredit("movie", 5, "Solid")
    r2.rating = 8.0
    r2.votes = 500
    sorted = vpSort([r1, r2], "rated")
    ttEq("sort rated votes gate", sorted[0].title, "Solid")
    ' career
    k1 = ttCredit("movie", 1, "Early")
    k1.yearText = "1994"
    k1.rating = 8.4
    k1.votes = 900
    k2 = ttCredit("show", 2, "Late")
    k2.yearText = "2020"
    k3 = ttCredit("movie", 3, "Soon")
    k3.upcoming = true
    k3.yearText = "2027"
    car = vpCareer([k1, k2, k3])
    ttEq("career first", car.first, 1994)
    ttEq("career last skips upcoming", car.last, 2020)
    ttEq("career movies", car.movies, 2)
    ttEq("career shows", car.shows, 1)
    ttEq("career upcoming", car.upcoming, 1)
    ttEq("career best", car.best.title, "Early")
    ' age + years active
    ttEq("age plain", vpAge("1980-05-04", "", 2026, 12, 10), 46)
    ttEq("age before birthday", vpAge("1980-12-25", "", 2026, 12, 10), 45)
    ttEq("age at death", vpAge("1980-05-04", "2020-05-03", 2026, 12, 10), 39)
    ttEq("age bad date", vpAge("1980", "", 2026, 12, 10), -1)
    ttEq("years active now", vpYearsActive(1994, 2026, true, 2026), "1994–now")
    ttEq("years active range", vpYearsActive(1994, 2020, false, 2026), "1994–2020")
    ttEq("years active single", vpYearsActive(2001, 2001, true, 2026), "2001")
    ttEq("years active none", vpYearsActive(0, 0, true, 2026), "")
    ' subtitle + monthYear + up next line
    up = ttCredit("movie", 9, "Future")
    up.upcoming = true
    up.date = "2027-03-14"
    up.role = "Lead"
    ttEq("subtitle upcoming", vpSubtitle(up, ""), "Coming Mar 2027 · Lead")
    ttEq("monthYear bad month", vpMonthYear("2027-13-01"), "2027")
    ttEq("monthYear short year", vpMonthYear("27-03-01"), "")
    plain = ttCredit("movie", 10, "Plain")
    plain.yearText = "1999"
    ttEq("subtitle plain", vpSubtitle(plain, ""), "1999")
    ttEq("subtitle dateless", vpSubtitle(ttCredit("movie", 11, "None"), ""), "Date to come")
    t1 = { kind: "show", libraryId: 7, title: "S", yearText: "2024", rating: -1.0, poster: "", roles: [], watch: { state: "started", progress: 0.5, playable: true, episodes: 10, episodesWatched: 3 } }
    ttEq("upnext started show", vpUpNextLine(t1), "2024 · 3 of 10 episodes")
    t2 = { kind: "movie", libraryId: 8, title: "M", yearText: "", rating: -1.0, poster: "", roles: [], watch: { state: "started", progress: 0.5, playable: true, episodes: -1, episodesWatched: -1 } }
    ttEq("upnext started movie", vpUpNextLine(t2), "Keep watching")
    t3 = { kind: "show", libraryId: 9, title: "S2", yearText: "", rating: -1.0, poster: "", roles: [], watch: invalid }
    t3.watch = { state: "new", progress: 0.0, playable: false, episodes: 8, episodesWatched: -1 }
    ttEq("upnext fresh show", vpUpNextLine(t3), "8 episodes")
    ' targets (the unowned poster is artwork-resolved,
    ' Android's api.artwork.resolve(c.poster) in open())
    ttEq("target owned movie", vpCreditTarget(own, "https://srv").destination, "MovieDetail")
    un = ttCredit("show", 55, "Unowned Show")
    un.poster = "/abc.jpg"
    tg = vpCreditTarget(un, "https://srv")
    ttEq("target unowned dest", tg.destination, "UnownedTitle")
    ttEq("target unowned kind", tg.kind, "show")
    ttEq("target unowned poster resolved", tg.poster, "https://image.tmdb.org/t/p/w342/abc.jpg")
    unAbs = ttCredit("movie", 56, "Unowned Film")
    unAbs.poster = "https://img/x.jpg"
    ttEq("target unowned poster absolute", vpCreditTarget(unAbs, "https://srv").poster, "https://img/x.jpg")
    unBlank = ttCredit("movie", 57, "Unowned Blank")
    ttEq("target unowned poster blank", vpCreditTarget(unBlank, "https://srv").poster, "")
    ttCheck("target none", vpCreditTarget(ttCredit("movie", 0, "Ghost"), "https://srv") = invalid)
    ' header meta + facts + follow
    person = vpParsePerson({ name: "Jane", credits: [{ kind: "movie", tmdb_id: 1, title: "Early", year: 1994, rating: 8.4, votes: 900, library_id: 3 }] })
    ttEq("header meta", vpHeaderMeta(person, invalid, vpCreditsDedup(person.credits), 2026), "1994 · 1 titles · 1 in your library")
    facts = vpCareerFacts(person, invalid, vpCreditsDedup(person.credits), 2026, 12, 10)
    ttEq("facts count", facts.Count(), 4)
    ttEq("facts best rated", facts[2].value, "Early (8.4)")
    ttEq("follow body photo", vpFollowBody("Jane", "https://img/p.jpg"), "{""name"":""Jane"",""photo"":""https://img/p.jpg""}")
    ttEq("follow body null photo", vpFollowBody("Jane", ""), "{""name"":""Jane"",""photo"":null}")
    ttEq("follow result strict", vpParseFollowResult({ following: true }, false), true)
    ttEq("follow result fallback", vpParseFollowResult({ following: 1 }, true), true)
    ttEq("follow result absent", vpParseFollowResult(invalid, false), false)
end sub

function ttMovie(id as integer, tmdbId as integer, title as string) as object
    return { id: id, idStr: iplIntStr(id), title: title, year: 2021, contentRating: "PG-13", rating: 7.5, genres: ["Drama"], studio: "A24", network: "", episodeCount: 0, tmdbId: tmdbId }
end function

sub testSearch()
    ' rank scores
    ttEq("score exact", seRankScore("Dune", "dune"), 100)
    ttEq("score exact bracket", seRankScore("Dune (2021)", "dune"), 100)
    ttEq("score starts", seRankScore("Dune: Part Two", "dune"), 85)
    ttEq("score word starts", seRankScore("The Dune Story", "dune"), 70)
    ttEq("score contains", seRankScore("Sandunes", "dune"), 50)
    ttEq("score none", seRankScore("Arrakis", "dune"), 0)
    ttEq("score blank title", seRankScore("", "dune"), 0)
    ttEq("topscore short exact", seRankTopScore("Toy", "toy"), 85)
    ttEq("topscore four exact", seRankTopScore("Dune", "dune"), 85)
    ttEq("topscore five exact", seRankTopScore("Dunes", "dunes"), 100)
    ' rank ordering: score, then shorter title, then order
    items = [{ title: "The Animatrix" }, { title: "The Matrix" }, { title: "Matrix" }]
    ranked = seRank(items, "matrix", "title")
    ttEq("rank exact first", ranked[0].title, "Matrix")
    ttEq("rank starts second", ranked[1].title, "The Matrix")
    ' local search: tokens across fields, tmdb dedupe
    sources = {
        channels: [],
        videoPlaylists: [],
        musicPlaylists: [],
        movies: [ttMovie(1, 100, "The Matrix"), ttMovie(2, 100, "The Matrix"), ttMovie(3, 0, "Matrix Reloaded")],
        shows: [],
        youtube: [],
        podcasts: [],
        books: []
    }
    res = seLocalSearch(sources, "matrix a24")
    ttEq("local token match", res.movies.Count(), 2)
    ttEq("local dedupe winner", res.movies[0].id, 1)
    res2 = seLocalSearch(sources, "matrix warner")
    ttEq("local token miss", res2.movies.Count(), 0)
    ' channels: airing pick + progress clamp + empty drop
    progA = { itemType: "movie", itemId: "1", detailId: 1, title: "Early Show", subtitle: "", artworkUrl: "", startSec: 1000&, endSec: 2000&, premiere: false }
    progB = { itemType: "movie", itemId: "2", detailId: 2, title: "Now Show", subtitle: "", artworkUrl: "https://img/n.jpg", startSec: 2000&, endSec: 3000&, premiere: false }
    chFull = { id: "c1", number: 101, name: "Movies", kind: "movie", kindLabel: "", blurb: "", isMusic: false, ordered: false, mosaic: [], programs: [progA, progB], musicPool: [], liveTvChannelId: "" }
    chEmpty = { id: "c2", number: 102, name: "Empty", kind: "movie", kindLabel: "", blurb: "", isMusic: false, ordered: false, mosaic: [], programs: [], musicPool: [], liveTvChannelId: "" }
    cands = seChannelCandidates([chFull, chEmpty], 2100&)
    ttEq("channel candidates drop empty", cands.Count(), 1)
    ttEq("channel airing", cands[0].programTitle, "Now Show")
    ttCheck("channel progress mid", cands[0].progress > 0.09 and cands[0].progress < 0.11)
    ' counts + tabs
    local = { channels: cands, videoPlaylists: [], musicPlaylists: [], movies: res.movies, shows: [], youtube: [], podcasts: [], books: [] }
    counts = seCounts(local, invalid, [])
    ttEq("counts total", counts.total, 3)
    tabs = seTabs(counts)
    ttEq("tabs count", tabs.Count(), 3)
    ttEq("tabs all label", tabs[0].label, "All 3")
    ttEq("tabs movies label", tabs[2].label, "Movies 2")
    ' top result: the movie's +3 beats the channel's
    ' exact name; a weak field yields none
    top = seTopResult(local, invalid, "matrix")
    ttCheck("top result lands", top <> invalid)
    ttEq("top result kind", top.kind, "movie")
    ttEq("top result label", top.label, "MOVIE")
    weak = { channels: [], videoPlaylists: [], musicPlaylists: [], movies: [ttMovie(9, 0, "Sandunes")], shows: [], youtube: [], podcasts: [], books: [] }
    ttCheck("top result contains wins", seTopResult(weak, invalid, "dune") <> invalid)
    ttCheck("top result miss none", seTopResult(weak, invalid, "zzzz") = invalid)
    ' missing: parse + filter
    extras = seParseMissing({ results: [
        { title: "Missing Film", tmdb_id: 500, kind: "movie" },
        { title: "Owned Film", tmdb_id: 100, kind: "movie" },
        { title: "Have It", tmdb_id: 600, kind: "show", library_id: 4 },
        { title: "Missing Film", tmdb_id: 500, kind: "movie" }
    ] })
    ttEq("extras parsed", extras.Count(), 4)
    miss = seMissingFilter(extras, { "100": true }, {})
    ttEq("missing filtered", miss.Count(), 1)
    ttEq("missing kept", miss[0].title, "Missing Film")
    ttCheck("missing bad element empties", seParseMissing({ results: [{ tmdb_id: 1 }] }).Count() = 0)
    ' video playlists parse
    vps = seParseVideoPlaylists({ playlists: [{ id: 7, name: "Mix", item_count: 3 }] })
    ttEq("video playlists parsed", vps.Count(), 1)
    ttEq("video playlist count", vps[0].itemCount, 3)
    ttEq("video playlists bad id", seParseVideoPlaylists({ playlists: [{ name: "No id" }] }).Count(), 0)
end sub

sub testLinks()
    ttEq("find spotify uri", seFindLink("check spotify:track:4uLU6hMCjMI75M1A2tKUQC out"), "spotify:track:4uLU6hMCjMI75M1A2tKUQC")
    ttEq("find url trailing dot", seFindLink("here: https://open.spotify.com/track/abc123."), "https://open.spotify.com/track/abc123")
    ttEq("find skips foreign host", seFindLink("https://example.com/x then https://youtu.be/abc"), "https://youtu.be/abc")
    ttEq("find subdomain", seFindLink("https://music.youtube.com/watch?v=1"), "https://music.youtube.com/watch?v=1")
    ttEq("find none", seFindLink("just some words"), "")
    ttEq("is link query", seIsLinkQuery("https://open.spotify.com/track/abc"), true)
    ttEq("is link query trailing punct", seIsLinkQuery("https://open.spotify.com/track/abc."), true)
    ttEq("is link query words around", seIsLinkQuery("play https://open.spotify.com/track/abc please"), false)
    ttEq("service spotify", seLinkServiceName("spotify"), "Spotify")
    ttEq("service apple music", seLinkServiceName("apple_music"), "Apple Music")
    ttEq("service colon split", seLinkServiceName("tidal:xyz"), "Tidal")
    ttEq("service fallback cap", seLinkServiceName("audius"), "Audius")
    ttEq("service empty", seLinkServiceName(""), "")
    ttEq("kind label track", seLinkKindLabel("track"), "Song")
    ttEq("kind label other", seLinkKindLabel("episode"), "Link")
    ttEq("queued download one", seLinkQueued("download", 1, 0, 1), "Downloading the song now")
    ttEq("queued download many none", seLinkQueued("download", 0, 0, 5), "Already on its way")
    ttEq("queued wishlist all", seLinkQueued("wishlist", 3, 0, 3), "Added 3 songs to your wishlist")
    ttEq("queued wishlist part", seLinkQueued("wishlist", 1, 0, 3), "Added 1 of 3 to your wishlist")
    ttEq("queued wishlist none", seLinkQueued("wishlist", 0, 0, 3), "Already on your wishlist")
    link = seParseResolvedLink({ available: true, kind: "album", title: "Al", library: { in_library: true, owned_tracks: 3, total_tracks: 12, album_id: 44 }, actions: { play_now: true } })
    ttEq("ownership partial album", seLinkOwnership(link), "3 of 12 songs here")
    ttEq("plays album", seLinkPlaysAlbum(link), true)
    ttEq("link eyebrow", seLinkEyebrow({ available: true, error: "", kind: "track", source: "spotify", resolvedVia: "", title: "", artist: "", album: "", imageUrl: "", releaseDate: "", totalTracks: 0, library: { inLibrary: false, playable: false, trackId: -1, albumId: -1, artistId: -1, ownedTracks: 0, totalTracks: 0 }, actions: { playNow: false, openAlbum: false, openArtist: false, wishlist: false, downloadNow: false } }), "Song from Spotify")
    ' http error words + the links-missing gate
    ttEq("http error field", seHttpErrorText(500, "{""error"":""Boom happened""}"), "Boom happened")
    ttEq("http error nested", seHttpErrorText(500, "{""error"":{""message"":""Nested boom""}}"), "Nested boom")
    ttEq("http error fallback", seHttpErrorText(503, ""), "Server returned HTTP 503")
    ttEq("http error junk body", seHttpErrorText(400, "not json"), "Server returned HTTP 400")
    ttEq("links missing 404", seLinksMissing(404, ""), true)
    ttEq("links missing 405", seLinksMissing(405, ""), true)
    ttEq("links missing gate text", seLinksMissing(403, "Paired devices can't use this route"), true)
    ttEq("links present 500", seLinksMissing(500, "Boom"), false)
    ' text change rule: every change resets the filter
    ' to "all" (SearchField.onValueChange); no change,
    ' no-op
    chg = seTextChanged("dune", "dune part")
    ttCheck("text change lands", chg <> invalid)
    ttEq("text change query", chg.query, "dune part")
    ttEq("text change filter reset", chg.filter, "all")
    ttCheck("text same no change", seTextChanged("dune", "dune") = invalid)
    ttEq("text clear resets", seTextChanged("dune", "").filter, "all")
    ' quick-search fallback settle: rows build only
    ' when all three pages have landed (or failed), in
    ' any order
    fb = seFallbackStart()
    ttEq("fallback none landed", seFallbackLanded(fb, "musica"), false)
    ttEq("fallback two landed", seFallbackLanded(fb, "musicc"), false)
    ttEq("fallback all landed", seFallbackLanded(fb, "musicb"), true)
    fb2 = seFallbackStart()
    seFallbackLanded(fb2, "musicb")
    seFallbackLanded(fb2, "musica")
    ttEq("fallback other order", seFallbackLanded(fb2, "musicc"), true)
    ttEq("fallback invalid state", seFallbackLanded(invalid, "musica"), false)
    ' history
    h = seHistoryAdd(["Dune", "alien"], "dune")
    ttEq("history dedupe case", h.Count(), 2)
    ttEq("history newest first", h[0], "dune")
    ttEq("history short skipped", seHistoryAdd(["Dune"], "x").Count(), 1)
    big = []
    for i = 1 to 9
        big.Push("q" + iplIntStr(i))
    end for
    ttEq("history cap", seHistoryAdd(big, "new one").Count(), 8)
    ttEq("history roundtrip", seHistoryParse(seHistorySerialize(["a b", "c"]))[0], "a b")
end sub

function ttShareRaw() as object
    raw = {
        id: 12,
        from_profile: 3,
        to_profile: 4,
        item_type: "movie",
        item_id: "77",
        title: "The Film",
        subtitle: "2021",
        at: 187.9,
        created_at: 1000000.0,
        seen: true,
        opened: true
    }
    raw["from"] = { name: "Mags", avatar_color: "#8b5cf6" }
    raw["to"] = { name: "Boulder" }
    return raw
end function

sub testShare()
    env = shParseShareEnvelope({ share: ttShareRaw(), mine: false })
    ttCheck("share envelope lands", env <> invalid)
    s = env.share
    ttEq("share title", s.title, "The Film")
    ttEq("share has at", s.hasAt, true)
    ttEq("share from name", s.fromP.name, "Mags")
    ttEq("share mine", env.mine, false)
    ttCheck("share without id fails", shParseShare({ title: "x" }) = invalid)
    ttEq("who line sender", shWhoLine(s, false), "Mags sent you")
    ttEq("who line mine", shWhoLine(s, true), "You sent Boulder")
    anon = shParseShare({ id: 1, item_type: "movie", item_id: "5" })
    ttEq("who line anon", shWhoLine(anon, false), "Someone sent you")
    ttEq("who line mine anon", shWhoLine(anon, true), "You sent them")
    ' age: created 1000000; now offsets
    ttEq("age just now", shAgeOf(1000000.0, 1000030.0, "Jan 12"), "just now")
    ttEq("age minutes", shAgeOf(1000000.0, 1000300.0, "Jan 12"), "5m ago")
    ttEq("age hours", shAgeOf(1000000.0, 1010800.0, "Jan 12"), "3h ago")
    ttEq("age days", shAgeOf(1000000.0, 1172800.0, "Jan 12"), "2d ago")
    ttEq("age date", shAgeOf(1000000.0, 1900000.0, "Jan 12"), "Jan 12")
    ttEq("age skew", shAgeOf(1000000.0, 999000.0, "Jan 12"), "just now")
    ' moments
    ttEq("moment mss", shFormatMoment(187.9), "3:07")
    ttEq("moment hms", shFormatMoment(3723.0), "1:02:03")
    ttEq("moment negative", shFormatMoment(-5.0), "0:00")
    ttEq("moment pad", shFormatMoment(65.0), "1:05")
    ' colors
    ttEq("color hex", shPersonColor("#8b5cf6", 0), "0x8B5CF6FF")
    ttEq("color bare hex", shPersonColor("ec4899", 0), "0xEC4899FF")
    ttEq("color palette", shPersonColor("blue", 8), "0xEC4899FF")
    ttEq("color palette neg seed", shPersonColor("", -6), "0x6366F1FF")
    ' state + primary label
    ttEq("state line", shStateLine(s), "Seen · Started")
    ttEq("state unseen", shStateLine(anon), "Not seen yet")
    ttEq("primary from moment", shPrimaryLabel(s), "Play from 3:07")
    showShare = shParseShare({ id: 2, item_type: "show", item_id: "9", at: 30.0 })
    ttEq("primary show open", shPrimaryLabel(showShare), "Open")
    ttEq("primary plain play", shPrimaryLabel(anon), "Play")
    ' pages
    ttEq("page movie", shSharePage(s).destination, "MovieDetail")
    ep = shParseShare({ id: 3, item_type: "episode", item_id: "555", parent_id: "42" })
    pg = shSharePage(ep)
    ttEq("page episode dest", pg.destination, "EpisodeDetail")
    ttEq("page episode show", pg.id, "42")
    ttEq("page episode num", pg.episode, 555)
    tr = shParseShare({ id: 4, item_type: "track", item_id: "88", parent_id: "12" })
    ttEq("page track album", shSharePage(tr).id, "12")
    ttEq("page track highlight", shSharePage(tr).highlightTrackId, "88")
    ttCheck("page bad movie id", shSharePage(shParseShare({ id: 5, item_type: "movie", item_id: "abc" })) = invalid)
    ' play targets
    tgt = shPlayTarget(s, true, "https://srv")
    ttEq("play movie mode", tgt.mode, "play")
    ttEq("play movie resume", tgt.playable.resumeMs, 187900&)
    ttEq("play movie intent", tgt.playable.startIntent, "RESUME")
    tgt2 = shPlayTarget(s, false, "https://srv")
    ttEq("play from start resume", tgt2.playable.resumeMs, 0&)
    ttEq("play show mode", shPlayTarget(showShare, true, "https://srv").mode, "page")
    tgt3 = shPlayTarget(tr, true, "https://srv")
    ttEq("play track mode", tgt3.mode, "play")
    ttEq("play track art", tgt3.playable.artwork, "https://srv/api/library/v2/artwork/album/12?size=thumb")
    ' emojis + reply body + social gate
    ttEq("emoji fire", shEmojiChar("fire"), "🔥")
    ttEq("emoji unknown", shEmojiChar("nope"), "")
    ttEq("emoji quick count", shQuickEmojis().Count(), 6)
    ttEq("reply body", shReplyBody("fire"), "{""emoji"":""fire""}")
    ttEq("social enabled", shParseSocialEnabled({ enabled: true }), true)
    ttEq("social disabled absent", shParseSocialEnabled({}), false)
    ttEq("social invalid", shParseSocialEnabled(invalid), false)
end sub

sub main()
    testPersonParse()
    testPersonRules()
    testSearch()
    testLinks()
    testShare()
    st = ttState()
    print "TAIL TESTS: "; st.passed; " passed, "; st.failed; " failed"
end sub
