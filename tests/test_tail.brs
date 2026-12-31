' test_tail.brs — desktop-harness tests for the tail
' milestones' pure logic: milestone 1's person page
' rules (source/player/videologic.brs vp*), the search
' rules (source/player/searchlogic.brs se*), and the
' share detail rules (source/player/sharelogic.brs
' sh*); milestone 2's video playlist rules (vl*),
' collection resolution, the watch party rules
' (source/player/partylogic.brs wp*), the guide's
' Make-a-Channel rules (utilitylogic.brs utMake*) and
' the unowned title rules (source/player/
' unownedlogic.brs uo*).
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
'            ~/workspace/soulsync-roku/source/player/searchlogic.brs \
'            ~/workspace/soulsync-roku/source/player/sharelogic.brs \
'            ~/workspace/soulsync-roku/source/player/partylogic.brs \
'            ~/workspace/soulsync-roku/source/player/unownedlogic.brs \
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
    ttEq("http error a machine's name", seHttpErrorText(403, "{""error"":""device_not_allowed"",""message"":""Paired devices can't use this.""}"), "Paired devices can't use this.")
    ttEq("http error only a machine's name", seHttpErrorText(403, "{""error"":""device_not_allowed""}"), "Server returned HTTP 403")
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
    way = seHistoryAdd(["Blue", "blu", "bl", "tango", "b"], "bluey")
    ttEq("history: typed on the way isn't its own", hmJoinParts(way, ","), "bluey,tango,b")
    ttEq("history: an old one stays", hmJoinParts(seHistoryAdd(["tango", "blue"], "bluey"), ","), "bluey,tango,blue")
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

' ------------------------------------------------------------ tail 2: video playlists

sub testVideoPlaylists()
    lists = vlParsePlaylists({ playlists: [
        { id: 7, name: "Mix", item_count: 3, total_duration_s: 3661.0 },
        { id: 8, name: "Short" }
    ] })
    ttEq("vl list count", lists.Count(), 2)
    ttEq("vl summary idstr", lists[0].idStr, "7")
    ttEq("vl summary item count", lists[0].itemCount, 3)
    ttEq("vl summary missing count", lists[1].itemCount, 0)
    ttEq("vl count 0", vlCountLabel(0), "0 videos")
    ttEq("vl count 1", vlCountLabel(1), "1 video")
    ttEq("vl count 5", vlCountLabel(5), "5 videos")
    ttEq("vl summary line full", vlSummaryLine(lists[0]), "3 videos · 1:01:01")
    ttEq("vl summary line bare", vlSummaryLine(lists[1]), "0 videos")
    ttEq("vl summary line short dur", vlSummaryLine({ itemCount: 1, totalDurationS: 125.0 }), "1 video · 2:05")
    detail = vlParsePlaylistDetail({ playlist: { id: 7, name: "Mix", items: [
        { id: 11, item_type: "movie", item_id: "5", title: "Film", subtitle: "2001", duration_s: 3600.0 },
        { item_type: "episode", item_id: "9", title: "Ep", subtitle: "S2 E3", parent_id: "4" },
        { item_type: "show", item_id: "3", title: "NoEntryId" }
    ] } })
    ttEq("vl detail name", detail.name, "Mix")
    ttEq("vl detail item count", detail.itemCount, 3)
    ttEq("vl entry movie title", vlEntryTitle(detail.items[0]), "Film")
    ttEq("vl entry movie sub", vlEntrySubtitle(detail.items[0]), "Movie · 2001")
    ttEq("vl entry ep sub", vlEntrySubtitle(detail.items[1]), "Episode · S2 E3")
    ttCheck("vl entry noid hasId", detail.items[2].hasId = false)
    ttCheck("vl entry id hasId", detail.items[0].hasId)
    p0 = vlEntryPlayable(detail.items[0], "https://srv")
    ttEq("vl playable movie type", p0.itemType, "movie")
    ttEq("vl playable movie id", p0.itemId, "5")
    ttEq("vl playable movie dur", p0.durationMs, 3600000&)
    p1 = vlEntryPlayable(detail.items[1], "https://srv")
    ttEq("vl playable ep parent", p1.parentId, "4")
    req = vlPlayRequest(detail.items, 1, "https://srv")
    ttEq("vl play first", req.itemId, "9")
    ttEq("vl play queue", req.queue.Count(), 1)
    req0 = vlPlayRequest(detail.items, 0, "https://srv")
    ttEq("vl play from head first", req0.itemId, "5")
    ttEq("vl play from head queue", req0.queue.Count(), 2)
    ttEq("vl play intent", req0.startIntent, "watch")
    sh = vlShuffled([1, 2, 3, 4, 5])
    ttEq("vl shuffle count", sh.Count(), 5)
    seenSum = 0
    for each v in sh
        seenSum = seenSum + v
    end for
    ttEq("vl shuffle is permutation", seenSum, 15)
    ttEq("vl create body", vlCreateBody("My Mix"), "{""name"":""My Mix"",""description"":"""",""items"":[]}")
    ttEq("vl collection films 1", vdCollectionCountLabel({ mediaType: "movie" }, 1), "1 film")
    ttEq("vl collection films 7", vdCollectionCountLabel({ mediaType: "movie" }, 7), "7 films")
    ttEq("vl collection shows 1", vdCollectionCountLabel({ mediaType: "show" }, 1), "1 show")
    cat = { movies: [{ id: 5, idStr: "5", title: "Film", year: 2001, rating: 7.5 }], shows: [] }
    col = { mediaType: "movie", members: [5, 9, 5] }
    members = vdCollectionMembers(cat, col, "https://srv")
    ttEq("vl collection members", members.Count(), 2)
    ttEq("vl collection member title", members[0].title, "Film")
    ttEq("vl collection member sub", members[0].subtitle, "2001 · ★ 7.5")
    ttEq("vl collection member poster", members[0].poster, "https://srv/api/video/poster/movie/5?w=342")
end sub

' ------------------------------------------------------------ tail 2: watch party

function ttPartyBase() as object
    return {
        id: "p1", title: "Film Night", status: "lobby",
        itemType: "movie", itemId: "5", isHost: false, isMember: true,
        meProfileId: "", memberCount: 3, readyCount: 0,
        controlMode: "host", canControl: false, majorityReady: false, lobbyMusic: true, hasLobbyTrack: false,
        lobbyTrack: invalid, hasScheduledFor: false, scheduledFor: 0.0,
        hasPeeBreak: false, peeProfileId: "", peeCooldownRemaining: 0,
        livePosition: 0.0, hostName: "", hostProfile: invalid,
        meta: { title: "Film", subtitle: "", artwork: "", backdrop: "", href: "", parentId: "", parentTitle: "", hasStartAt: false, startAt: 0.0 },
        members: [], messages: []
    }
end function

sub testPartyRules()
    cat = { movies: [
        { id: 1, idStr: "1", title: "Alpha", year: 2001, hasPoster: true, hasBackdrop: false },
        { id: 2, idStr: "2", title: "beta", year: 0, hasPoster: false, hasBackdrop: false }
    ], shows: [
        { id: 3, idStr: "3", title: "Gamma Show", hasPoster: true, hasBackdrop: false }
    ] }
    cands = wpPartyCandidates(cat, "", "https://srv")
    ttEq("wp cand count", cands.Count(), 3)
    ttEq("wp cand movie sub", cands[0].subtitle, "2001")
    ttEq("wp cand no year sub", cands[1].subtitle, "")
    ttEq("wp cand show sub", cands[2].subtitle, "Show")
    ttEq("wp cand query", wpPartyCandidates(cat, "alp", "https://srv").Count(), 1)
    ttEq("wp when now", wpWhenLabel(false, 0), "Now")
    ttEq("wp when 30", wpWhenLabel(true, 30), "In 30 min")
    ttEq("wp when 60", wpWhenLabel(true, 60), "In 1 hour")
    ttEq("wp when 120", wpWhenLabel(true, 120), "In 2 hours")
    ttEq("wp when 150", wpWhenLabel(true, 150), "In 2 h 30 min")
    ttEq("wp countdown none", wpCountdown(false, 0.0, 1000000.0), "Scheduled")
    ttEq("wp countdown past", wpCountdown(true, 999000.0, 1000000.0), "Starting now")
    ttEq("wp countdown 30", wpCountdown(true, 1001800.0, 1000000.0), "Starts in 30 min")
    ttEq("wp countdown hour", wpCountdown(true, 1003600.0, 1000000.0), "Starts in 1 h 0 min")
    ttEq("wp control host", wpControlLabel("host"), "Host controls")
    ttEq("wp control everyone", wpControlLabel("everyone"), "Anyone controls")
    ttEq("wp create now", wpCreateLabel(false, false), "Open the lobby")
    ttEq("wp create sched", wpCreateLabel(true, false), "Schedule it")
    ttEq("wp create opening", wpCreateLabel(false, true), "Opening…")
    ttEq("wp note now", wpCreateNote(false), "Opens a waiting room now. Anyone in the house can join it from Watching Now.")
    ttEq("wp note sched", wpCreateNote(true), "Everyone who can watch this gets an invite.")
    ttEq("wp from here", wpFromHereLabel(754.0), "Where you left off (12:34)")
    ttEq("wp start point", wpStartPoint(true, 754.0, false), 754.0)
    ttEq("wp start point finished", wpStartPoint(true, 90.0, true), -1.0)
    ttEq("wp start point early", wpStartPoint(true, 29.0, false), -1.0)
    ttEq("wp start point edge", wpStartPoint(true, 30.0, false), 30.0)
    ttEq("wp start point none", wpStartPoint(false, 754.0, false), -1.0)
    base = ttPartyBase()
    ttCheck("wp canstart guest", not wpCanStart(base))
    hostP = ttPartyBase()
    hostP.isHost = true
    ttCheck("wp canstart host", wpCanStart(hostP))
    ctlP = ttPartyBase()
    ctlP.canControl = true
    ttCheck("wp canstart control", wpCanStart(ctlP))
    majP = ttPartyBase()
    majP.readyCount = 2
    ttCheck("wp canstart majority", wpCanStart(majP))
    soloP = ttPartyBase()
    soloP.memberCount = 1
    soloP.readyCount = 1
    ttCheck("wp canstart solo", not wpCanStart(soloP))
    ttCheck("wp islobby", wpIsLobby("scheduled"))
    ttCheck("wp islive", wpIsLive("paused"))
    ttEq("wp primary start", wpPrimary(base, true, false, false), "start")
    ttEq("wp primary ready", wpPrimary(base, false, false, false), "ready")
    ttEq("wp primary unready", wpPrimary(base, false, true, false), "unready")
    sched2 = ttPartyBase()
    sched2.status = "scheduled"
    sched2.hasScheduledFor = true
    sched2.scheduledFor = 1001800.0
    ttEq("wp primary wait", wpPrimary(sched2, true, false, false), "wait_scheduled")
    ttEq("wp primary sched ready", wpPrimary(sched2, false, false, false), "ready")
    live = ttPartyBase()
    live.status = "playing"
    ttEq("wp primary join", wpPrimary(live, false, false, false), "join")
    ttEq("wp primary break", wpPrimary(live, false, false, true), "back_from_break")
    ended = ttPartyBase()
    ended.status = "ended"
    ttEq("wp primary close", wpPrimary(ended, false, false, false), "close")
    ttEq("wp label start point", wpPrimaryLabel("start", true, 754.0, invalid, 0.0), "Start for everyone at 12:34")
    ttEq("wp label start", wpPrimaryLabel("start", false, 0.0, invalid, 0.0), "Start for everyone")
    ttEq("wp label ready", wpPrimaryLabel("ready", false, 0.0, invalid, 0.0), "I'm ready")
    ttEq("wp label join", wpPrimaryLabel("join", false, 0.0, live, 0.0), "Join at 0:00")
    ttEq("wp label back", wpPrimaryLabel("back_from_break", false, 0.0, invalid, 0.0), "I'm back, resume")
    ttEq("wp label wait", wpPrimaryLabel("wait_scheduled", false, 0.0, sched2, 1000000.0), "Starts in 30 min")
    ttEq("wp headline playing", wpRoomHeadline(live, 1000.0, ""), "Playing now at 0:00")
    paused = ttPartyBase()
    paused.status = "paused"
    ttEq("wp headline paused", wpRoomHeadline(paused, 1000.0, ""), "Paused at 0:00")
    ttEq("wp headline break", wpRoomHeadline(paused, 1000.0, "Sam"), "Sam is on a break")
    ttEq("wp headline ended", wpRoomHeadline(ended, 1000.0, ""), "This party has ended")
    soloLobby = ttPartyBase()
    soloLobby.memberCount = 1
    ttEq("wp headline solo", wpRoomHeadline(soloLobby, 1000.0, ""), "Waiting for others to join")
    readyLobby = ttPartyBase()
    readyLobby.readyCount = 2
    ttEq("wp headline ready count", wpRoomHeadline(readyLobby, 1000.0, ""), "2 of 3 ready")
    allReady = ttPartyBase()
    allReady.readyCount = 3
    ttEq("wp headline all ready", wpRoomHeadline(allReady, 1000.0, ""), "Everyone's ready")
    ttEq("wp hint canstart", wpRoomHint(base, true), "Start whenever you like. Everyone here jumps in together.")
    ttEq("wp hint canstart solo", wpRoomHint(soloLobby, true), "Start now, or wait for people to join from Watching Now.")
    ttEq("wp hint waiting", wpRoomHint(base, false), "It starts when the host does, or once most of the room is ready.")
    ttEq("wp hint paused", wpRoomHint(paused, false), "Anyone can pause. Resuming counts everyone down from 5.")
    ttEq("wp hint playing", wpRoomHint(live, false), "")
    ttEq("wp member state ready", wpMemberState(true, "watching", false, false), "Ready")
    ttEq("wp member state host", wpMemberState(false, "", true, false), "Host · Not ready yet")
    ttEq("wp member state break", wpMemberState(false, "", false, true), "On a break")
    ttEq("wp member state coming", wpMemberState(false, "rsvp", false, false), "Coming")
    ttEq("wp member name you", wpMemberName("Sam", true), "Sam (you)")
    ttEq("wp member name blank", wpMemberName("", false), "Someone")
    ttEq("wp break label", wpBreakLabel(0, false), "Take a 5-min break")
    ttEq("wp break label cool", wpBreakLabel(42, false), "Break again in 1 min")
    ttEq("wp break label active", wpBreakLabel(0, true), "Break in progress")
    ttCheck("wp break enabled", wpBreakEnabled(0, false))
    ttCheck("wp break disabled cool", not wpBreakEnabled(5, false))
    pb = wpPauseButton(live, "", false)
    ttEq("wp pause label", pb.label, "Pause for everyone")
    ttCheck("wp pause enabled", pb.enabled)
    hostPaused = ttPartyBase()
    hostPaused.status = "paused"
    hostPaused.isHost = true
    pb2 = wpPauseButton(hostPaused, "", false)
    ttEq("wp pause resume label", pb2.label, "Resume for everyone")
    ttCheck("wp pause resume enabled", pb2.enabled)
    pb3 = wpPauseButton(paused, "Sam", false)
    ttEq("wp pause break label", pb3.label, "Waiting for Sam")
    ttCheck("wp pause break disabled", not pb3.enabled)
    pb4 = wpPauseButton(paused, "", false)
    ttEq("wp pause host label", pb4.label, "The host resumes")
    ttCheck("wp asks first host", not wpStartAsksFirst(true, "lobby", false))
    ttCheck("wp asks first guest", wpStartAsksFirst(false, "lobby", false))
    ttCheck("wp asks first sched", wpStartAsksFirst(true, "lobby", true))
    ' the reaction limiter: five in the window pass, the
    ' sixth starts the cooldown
    lim = { times: [], coolUntil: 0& }
    okCount = 0
    for i = 1 to 5
        res = wpReactionTry(lim, 1000&)
        lim = res.state
        if res.ok then okCount = okCount + 1
    end for
    ttEq("wp limiter five pass", okCount, 5)
    res6 = wpReactionTry(lim, 1000&)
    ttCheck("wp limiter sixth blocked", not res6.ok)
    ttEq("wp limiter cooluntil", res6.state.coolUntil, 3800&)
    res7 = wpReactionTry(res6.state, 5000&)
    ttCheck("wp limiter window slides", res7.ok)
end sub

sub testPartyParseBodies()
    body = {
        party: {
            id: "p1", title: "Film Night", status: "lobby",
            item_type: "movie", item_id: "5", control_mode: "everyone",
            is_host: true, is_member: true, host_profile_id: 3,
            host_profile: { profile_id: 3, name: "Sam" },
            member_count: 1, ready_count: 1,
            live_position: 12.5,
            meta: { title: "Film", subtitle: "2001", artwork: "/a.jpg", start_at: 754.0 },
            members: [{ profile_id: 3, profile: { profile_id: 3, name: "Sam" }, ready: true, is_host: true, you: true, status: "watching" }],
            messages: [{ id: 9, kind: "chat", body: "hi", profile: { profile_id: 3, name: "Sam" } }],
            pee_break: { profile_id: 3, profile: { profile_id: 3, name: "Sam" } }
        }
    }
    p = wpParsePartyEnvelope(body)
    ttCheck("wp parse ok", p <> invalid)
    ttEq("wp parse title", p.title, "Film Night")
    ttEq("wp parse item id", p.itemId, "5")
    ttCheck("wp parse is host", p.isHost)
    ttEq("wp parse ready count", p.readyCount, 1)
    ttEq("wp parse host name", p.hostProfile.name, "Sam")
    ttEq("wp parse meta start", p.meta.startAt, 754.0)
    ttCheck("wp parse meta has start", p.meta.hasStartAt)
    ttEq("wp parse live pos", p.livePosition, 12.5)
    ttCheck("wp parse pee", p.hasPeeBreak)
    ttEq("wp parse pee name", wpBreakName(p), "Sam")
    ttEq("wp parse member you", p.members[0].you, true)
    ttEq("wp parse chat name", wpChatLines(p)[0].name, "Sam")
    ttCheck("wp parse envelope empty", wpParsePartyEnvelope({}) = invalid)
    seed = wpSeed("movie", "5", "Film", "", "", "", false, 0, true, 754.0)
    ttEq("wp create body", wpCreateBody("Party", seed, false, 0&, "host", true, true), "{""title"":""Party"",""item_type"":""movie"",""item_id"":""5"",""meta"":{""title"":""Film"",""subtitle"":null,""artwork"":null,""backdrop"":null,""href"":null,""parent_id"":null,""parent_title"":null,""start_at"":754.0},""control_mode"":""host"",""lobby_music"":true,""start_at"":754.0}")
    ttEq("wp create body no fromhere", wpCreateBody("Party", seed, false, 0&, "host", true, false), "{""title"":""Party"",""item_type"":""movie"",""item_id"":""5"",""meta"":{""title"":""Film"",""subtitle"":null,""artwork"":null,""backdrop"":null,""href"":null,""parent_id"":null,""parent_title"":null,""start_at"":754.0},""control_mode"":""host"",""lobby_music"":true}")
    showSeed = wpSeed("episode", "9", "Show", "S1 E1", "", "", true, 4, false, 0.0)
    ttEq("wp create body show", wpCreateBody("Party", showSeed, true, 1700000000&, "everyone", false, true), "{""title"":""Party"",""item_type"":""episode"",""item_id"":""9"",""meta"":{""title"":""Show"",""subtitle"":""S1 E1"",""artwork"":null,""backdrop"":null,""href"":null,""parent_id"":null,""parent_title"":null,""start_at"":null},""show_id"":4,""scheduled_for"":1700000000,""control_mode"":""everyone"",""lobby_music"":false}")
    ttEq("wp join body ready", wpJoinBody(true, false, true), "{""ready"":false,""rsvp"":true}")
    ttEq("wp join body bare", wpJoinBody(false, false, false), "{""rsvp"":false}")
    ttEq("wp state start", wpStateBody("start", true, 754.0, false), "{""action"":""start"",""position"":754.0}")
    ttEq("wp state start frac", wpStateBody("start", true, 12.5, false), "{""action"":""start"",""position"":12.5}")
    ttEq("wp num whole", wpNumText(754.0), "754.0")
    ttEq("wp num frac", wpNumText(12.5), "12.5")
    ttEq("wp num zero", wpNumText(0.0), "0.0")
    ttEq("wp state pause", wpStateBody("pause", false, 0.0, false), "{""action"":""pause""}")
    ttEq("wp state shuffle", wpStateBody("", false, 0.0, true), "{""shuffle_lobby_music"":true}")
    ttEq("wp chat body", wpChatBody("chat", "hi"), "{""kind"":""chat"",""body"":""hi""}")
    ttEq("wp party path", wpPartyPath("a b"), "/api/player/parties/a+b")
    playable = wpPartyPlayable(p, "https://srv")
    ttEq("wp playable subtitle", playable.subtitle, "Watch Party · Sam")
    ttEq("wp playable resume", playable.resumeMs, 12500&)
    ttEq("wp playable party", playable.partyId, "p1")
    ttCheck("wp playable video", playable.isVideo)
end sub

' ------------------------------------------------------------ tail 2: make-a-channel

sub testMakeChannel()
    cat = { movies: [
        { genres: ["Rock", "Pop"] }, { genres: ["Rock"] }
    ], shows: [
        { genres: ["Jazz", "Rock"] }
    ], youtube: [
        { channelTitle: "Chan A" }, { channelTitle: "" }, { channelTitle: "Chan B" }, { channelTitle: "Chan A" }
    ] }
    genres = utMakeChannelGenres(cat)
    ttEq("mk genres order", genres[0], "Rock")
    ttEq("mk genres tie stable", genres[1], "Pop")
    ttEq("mk genres third", genres[2], "Jazz")
    yt = utMakeChannelYoutubeChannels(cat)
    ttEq("mk yt count", yt.Count(), 2)
    ttEq("mk yt first", yt[0], "Chan A")
    ttEq("mk validate name", utMakeChannelValidate("  ", ["movies"]), "Give the channel a name.")
    ttEq("mk validate kinds", utMakeChannelValidate("X", []), "Pick Movies, TV, YouTube, or any combination.")
    ttEq("mk validate ok", utMakeChannelValidate("X", ["movies"]), "")
    spec = utMakeChannelSpec("My Mix", ["movies", "tv"], ["Rock"], [1990], ["Chan A"], true, "in_order")
    ttEq("mk body", utMakeChannelBody(spec), "{""scope"":""mine"",""spec"":{""name"":""My Mix"",""kinds"":[""movies"",""tv""],""genres"":[""Rock""],""decades"":[1990],""studios"":[],""networks"":[],""youtube_channels"":[""Chan A""],""collection"":null,""min_score"":null,""kids"":true,""added_days"":null,""show"":null,""people"":[],""order"":""in_order""}}")
    ' the channel maker: picks, search, how it airs, the body
    pcat = { shows: [{ id: 1, title: "Seinfeld", year: 1989 }, { id: 2, title: "The Office", year: 0 }], movies: [{ id: 7, title: "Close Encounters", year: 1977 }, { id: 8, title: "Se7en", year: 1995 }], youtube: [{ channelId: "UCa", channelTitle: "Veritasium" }, { channelId: "UCa", channelTitle: "Veritasium" }] }
    all = utMakePickables(pcat)
    ttEq("mk2 pickables", all.Count(), 5)
    ttEq("mk2 youtube once", all[4].detail, "YouTube · 2 videos")
    hits = utMakeSearch(all, "se", "", 8)
    ttEq("mk2 search starts first", hits[0].title, "Seinfeld")
    ttEq("mk2 search library order", hits[1].title, "Se7en")
    ttEq("mk2 search then contains", hits[2].title, "Close Encounters")
    ttEq("mk2 search shows only", utMakeSearch(all, "se", "show", 8).Count(), 1)
    f = utMakeNewForm([], [], all)
    ttEq("mk2 needs something", utMakeValidate({ name: "x", marathon: false, picks: [], rulesOn: false, kinds: [] }), "Add a show, film or YouTube channel, or turn on a rule.")
    f.name = "Mix"
    f.picks = utMakeTogglePick(f.picks, all[0])
    f.picks = utMakeTogglePick(f.picks, all[4])
    ttEq("mk2 picks", f.picks.Count(), 2)
    utMakeSetWeight(f.picks, "show:1", 3)
    utMakeToggleSeason(f.picks, "show:1", 2, [1, 2, 3])
    ttEq("mk2 seasons", f.picks[0].seasons.Count(), 2)
    ttEq("mk2 valid", utMakeValidate(f), "")
    utMakeApplyFlow(f, "shuffle")
    ttEq("mk2 flow shuffle", utMakeFlowOf(f), "shuffle")
    utMakeApplyFlow(f, "turns")
    f.air.blocks = 2
    ttEq("mk2 body", utMakeChannelBody(utMakeFormSpec(f)), "{""scope"":""mine"",""spec"":{""name"":""Mix"",""kinds"":[],""genres"":[],""decades"":[],""studios"":[],""networks"":[],""youtube_channels"":[],""collection"":null,""min_score"":null,""kids"":false,""added_days"":null,""show"":null,""people"":[],""order"":""shuffle"",""picks"":[{""type"":""show"",""id"":1,""seasons"":[1,3],""weight"":3},{""type"":""youtube"",""id"":""UCa"",""weight"":2}],""air"":{""rotate"":true,""blocks"":2,""daypart"":false}}}")
    f.picks = utMakeMovePick(f.picks, "youtube:UCa", -1)
    ttEq("mk2 move", f.picks[0].key, "youtube:UCa")
    ' a channel the web made, read and saved back whole
    webSpec = utParseGuideSpec({ name: "w", kinds: [], picks: [{ type: "movie", id: 7, weight: 3 }], air: { rotate: false, blocks: 1, daypart: true } })
    ttEq("mk2 parse pick", webSpec.picks[0].key, "movie:7")
    ttEq("mk2 parse air", webSpec.air.daypart, true)
    ef = utMakeFormFromSaved({ id: "9", scope: "mine", spec: webSpec }, [], [], all)
    ttEq("mk2 edit body", utEditChannelBody(utMakeFormSpec(ef)), "{""spec"":{""name"":""w"",""kinds"":[],""genres"":[],""decades"":[],""studios"":[],""networks"":[],""youtube_channels"":[],""collection"":null,""min_score"":null,""kids"":false,""added_days"":null,""show"":null,""people"":[],""order"":""shuffle"",""picks"":[{""type"":""movie"",""id"":7,""weight"":3}],""air"":{""rotate"":false,""blocks"":1,""daypart"":true}}}")
    ' an old channel keeps its evening films and its rules
    oldSpec = utParseGuideSpec({ name: "old", kinds: ["movies"], min_score: 7 })
    of = utMakeFormFromSaved({ id: "3", scope: "mine", spec: oldSpec }, [], [], all)
    ttEq("mk2 old air", of.air.daypart, true)
    ttEq("mk2 old rules", of.rulesOn, true)
    ' a starter fills the form
    sf = utMakeNewForm(["Comedy"], [], all)
    utMakeApplyStarter(sf, "comfort")
    ttEq("mk2 starter name", sf.name, "Comfort TV")
    ttEq("mk2 starter blocks", sf.air.blocks, 2)
    utMakeApplyStarter(sf, "show")
    ttEq("mk2 starter show", sf.marathon, true)
    ttEq("mk2 marathon needs show", utMakeValidate({ name: "x", marathon: true, show: 0 }), "Pick the show.")
    ' the fallback pool: picks with their seasons, rules, keep-offs
    eps = { "1": [{ key: "episode:11", season: 1 }, { key: "episode:12", season: 2 }] }
    pcat2 = { movies: [], shows: [], youtube: [{ id: "v1", channelId: "UCa", channelTitle: "V", title: "a", thumbnailUrl: "", durationSeconds: 60 }, { id: "v2", channelId: "UCb", channelTitle: "W", title: "b", thumbnailUrl: "", durationSeconds: 60 }] }
    psp = utParseGuideSpec({ name: "p", kinds: [], picks: [{ type: "show", id: 1, seasons: [2] }, { type: "youtube", id: "UCa" }] })
    pool = utSpecPool(psp, pcat2, eps, [], 0&, "")
    ttEq("mk2 pool count", pool.Count(), 2)
    ttEq("mk2 pool season", pool[0].key, "episode:12")
    ttEq("mk2 pool yt", pool[1].key, "youtube:v1")
    xsp = utParseGuideSpec({ name: "x", kinds: ["youtube"], youtube_channels: ["V", "W"], exclude: [{ type: "youtube", id: "UCb" }] })
    xpool = utSpecPool(xsp, pcat2, eps, [], 0&, "")
    ttEq("mk2 pool kept off", xpool.Count(), 1)
    ttEq("mk2 blurb picks", Left(utSpecBlurb(psp, ""), 7), "2 picks")
    ' the preview's rows
    pv = utParsePreview({ count: 3, hours: 1.5, blurb: "b", base_s: "100", fields: ["start", "end", "type", "id", "detail_id", "title", "subtitle"], programs: [[0, 60, "movie", "7", 7, "Se7en", ""], [60, 90, "episode", "5", 1, "Seinfeld", "S1 E1"]] })
    ttEq("mk2 preview rows", pv.rows.Count(), 2)
    ttEq("mk2 preview start", pv.rows[1].start, 160)
    ttEq("mk2 preview sub", pv.rows[1].subtitle, "S1 E1")
    ' the order chip's cycle: shuffle <-> in_order, the
    ' only two values the server's lineup accepts
    ttEq("mk order next shuffle", utMakeChannelOrderNext("shuffle"), "in_order")
    ttEq("mk order next in order", utMakeChannelOrderNext("in_order"), "shuffle")
    ttEq("mk order round trip", utMakeChannelOrderNext(utMakeChannelOrderNext("shuffle")), "shuffle")
    ttEq("mk order label shuffle", utMakeChannelOrderLabel("shuffle"), "Order: Shuffled")
    ttEq("mk order label in order", utMakeChannelOrderLabel("in_order"), "Order: In Order")
    created = utParseCreatedChannel({ channel: { id: "c1", scope: "mine" } }, spec)
    ttEq("mk created id", created.id, "c1")
    ttEq("mk created spec fallback", created.spec.name, "My Mix")
    ttCheck("mk created no channel", utParseCreatedChannel({}, spec) = invalid)
    ttEq("mk toggle add", utToggleString(["a"], "b").Count(), 2)
    ttEq("mk toggle remove", utToggleString(["a", "b"], "a")[0], "b")
    ttEq("mk toggle int", utToggleInt([1990], 2000).Count(), 2)
end sub

' ------------------------------------------------------------ tail 2: unowned title

sub testUnowned()
    t = uoParseTmdbTitle({
        kind: "movie", tmdb_id: 5, title: "Film", year: "2001",
        runtime_minutes: 125, overview: "Words.", tagline: "Tag.",
        vote_average: 7.5, content_rating: "PG-13",
        poster_url: "/p.jpg", backdrop_url: "/b.jpg",
        genres: ["Action", "Drama", "Sci-Fi", "Extra"],
        cast: [{ name: "Ann", tmdb_id: 11 }, { name: "Bob" }],
        seasons: []
    })
    ttEq("uo title", t.title, "Film")
    ttEq("uo meta movie", uoMetaLine(t), "2001  ·  2h 5m  ·  Action, Drama, Sci-Fi")
    ttEq("uo cast line", uoCastLine(t.cast), "Ann, Bob")
    ttEq("uo backdrop", uoBackdrop(t, "https://srv"), "https://image.tmdb.org/t/p/w342/b.jpg")
    showT = uoParseTmdbTitle({
        kind: "show", tmdb_id: 6, title: "Show", year: "2020",
        network: "HBO", genres: [],
        seasons: [{ season_number: 0, episode_total: 2 }, { season_number: 1, episode_total: 8 }, { season_number: 2, episode_total: 8 }]
    })
    ttEq("uo meta show", uoMetaLine(showT), "2020  ·  2 Seasons  ·  HBO")
    ttEq("uo season specials", uoShelfSeasonTitle(showT.seasons[0]), "Specials")
    ttEq("uo season title", uoSeasonDetailTitle(2), "Season 2")
    modes = uoParseModes({ modes: { movie: "download", show: "ask", youtube: "none" } })
    ttEq("uo mode movie", uoModeFor(modes, "movie"), "download")
    ttEq("uo mode show", uoModeFor(modes, "show"), "ask")
    ttEq("uo mode episode is movie", uoModeFor(modes, "episode"), "download")
    ttEq("uo mode unloaded", uoModeFor(invalid, "movie"), "ask")
    ' one show asked about: the server's answer for it wins (an anime show, tv off)
    oneShow = uoParseModes({ modes: { movie: "ask", show: "none", anime: "download" }, kind: "show", anime: true, mode: "download" })
    ttEq("uo mode of the show asked about", uoModeFor(oneShow, "show"), "download")
    ttEq("uo mode of a movie beside it", uoModeFor(oneShow, "movie"), "ask")
    oneFilm = uoParseModes({ modes: { movie: "ask", show: "none" }, kind: "movie", mode: "ask" })
    ttEq("uo a movie's answer is not a show's", uoModeFor(oneFilm, "show"), "none")
    ttEq("uo options path of a show", uoOptionsPath("1396"), "/api/video/requests/options?kind=show&tmdb_id=1396")
    ttEq("uo options path without one", uoOptionsPath(""), "/api/video/requests/options")
    ttEq("uo options path of an unknown one", uoOptionsPath("0"), "/api/video/requests/options")
    errModes = uoErrorModes()
    ttEq("uo error modes movie", uoModeFor(errModes, "movie"), "ask")
    ttEq("uo error modes yt", errModes.youtube, "none")
    ttEq("uo label unloaded", uoLabel(invalid, false, invalid, "movie"), "Request movie")
    ttEq("uo label off", uoLabel(invalid, false, { movie: "none", show: "ask", youtube: "none" }, "movie"), "Can't request")
    ttEq("uo label download", uoLabel(invalid, false, modes, "movie"), "Get movie")
    ttEq("uo label ask show", uoLabel(invalid, false, modes, "show"), "Request show")
    ttEq("uo label busy", uoLabel(invalid, true, modes, "movie"), "Requesting…")
    ttEq("uo label got", uoLabel(uoResult("got", false, ""), false, modes, "movie"), "Added to wishlist")
    ttEq("uo label asked", uoLabel(uoResult("asked", false, ""), false, modes, "movie"), "Requested")
    ttEq("uo label already", uoLabel(uoResult("asked", true, ""), false, modes, "movie"), "Already requested")
    ttEq("uo label otw", uoLabel(uoResult("on_the_way", false, ""), false, modes, "movie"), "On the way")
    ttEq("uo label owned", uoLabel(uoResult("owned", false, ""), false, modes, "movie"), "In your library")
    ttEq("uo label error", uoLabel(uoResult("error", false, "Nope, sorry"), false, modes, "movie"), "Nope, sorry")
    ttEq("uo ep word get", uoEpisodeWord(invalid, "download"), "Get episode")
    ttEq("uo ep word ask", uoEpisodeWord(invalid, "ask"), "Request episode")
    ttEq("uo ep word asked", uoEpisodeWord(uoResult("asked", false, ""), "download"), "Requested")
    ttEq("uo result got", uoParseRequestResult({ success: true, got: true }, 200).kind, "got")
    ttEq("uo result asked", uoParseRequestResult({ success: true, already: true }, 200).kind, "asked")
    ttEq("uo result otw", uoParseRequestResult({ on_the_way: true }, 200).kind, "on_the_way")
    ttEq("uo result owned", uoParseRequestResult({ success: false, error: "Already in the library!" }, 400).kind, "owned")
    ttEq("uo result err msg", uoParseRequestResult({ error: "nope" }, 500).message, "nope")
    ttEq("uo result err http", uoParseRequestResult({}, 500).message, "Could not request title (HTTP 500)")
    ttEq("uo body whole", uoRequestBody("movie", 5, "Title", true, "2001", true, "/p.jpg", false, 0, false, 0, true), "{""kind"":""movie"",""tmdb_id"":5,""title"":""Title"",""year"":""2001"",""poster_url"":""/p.jpg"",""season"":null,""episode"":null,""get"":true}")
    ttEq("uo body episode", uoRequestBody("episode", 5, "Show", false, "", false, "", true, 2, true, 3, false), "{""kind"":""episode"",""tmdb_id"":5,""title"":""Show"",""year"":null,""poster_url"":null,""season"":2,""episode"":3,""get"":false}")
    ' which seasons (soulsync #3082)
    ttEq("uo follow said", uoParseModes({ modes: { show: "ask" }, follow: true }).follow, true)
    ttEq("uo follow of an older server", uoParseModes({ modes: { show: "ask" } }).follow, false)
    ttEq("uo follow must be a real yes", uoParseModes({ modes: { show: "ask" }, follow: "true" }).follow, false)
    ttEq("uo ask rows", uoAskRows("all", true).Count(), 6)
    ttEq("uo ask rows, older server", uoAskRows("all", false).Count(), 5)
    ttEq("uo ask rows, only new ones", uoAskRows("future", true).Count(), 5)
    ttEq("uo new episodes come along", uoAskFollows("all", ""), true)
    ttEq("uo not when trying a first season", uoAskFollows("first_season", ""), false)
    ttEq("uo what somebody said wins", uoAskFollows("first_season", "yes"), true)
    ttEq("uo body all", uoWithSeasons("{""get"":true}", "all", "", true), "{""get"":true,""monitor"":""all"",""follow"":true}")
    ttEq("uo body first", uoWithSeasons("{""get"":true}", "first_season", "", true), "{""get"":true,""monitor"":""first_season"",""follow"":false}")
    ttEq("uo body only new", uoWithSeasons("{""get"":true}", "future", "no", true), "{""get"":true,""monitor"":""future""}")
    ttEq("uo body, older server", uoWithSeasons("{""get"":true}", "latest_season", "no", false), "{""get"":true,""monitor"":""latest_season""}")
    dest = uoExtraDestination({ hasLibraryId: true, libraryId: 7, kind: "show", tmdbId: 9, title: "X", hasPoster: false, poster: "" }, "https://srv")
    ttEq("uo dest owned show", dest.destination, "ShowDetail")
    ttEq("uo dest owned id", dest.id, "7")
    dest2 = uoExtraDestination({ hasLibraryId: false, libraryId: 0, kind: "movie", tmdbId: 9, title: "X", hasPoster: true, poster: "/p" }, "https://srv")
    ttEq("uo dest unowned", dest2.destination, "UnownedTitle")
    ttEq("uo dest unowned poster", dest2.poster, "https://srv/p")
    merged = uoSimilarMerged({ recommendations: [{ tmdbId: 1 }, { tmdbId: 2 }], similar: [{ tmdbId: 2 }, { tmdbId: 3 }] })
    ttEq("uo similar merged", merged.Count(), 3)
    sd = uoParseTmdbSeasonDetail({ season_number: 1, episodes: [{ episode_number: 1, title: "Pilot", runtime_minutes: 42 }] })
    ttEq("uo season detail eps", sd.episodes.Count(), 1)
    ttEq("uo season detail runtime", sd.episodes[0].runtimeMinutes, 42)
    ttEq("uo season detail ep id", sd.episodes[0].id, 10001)
    ' the owned redirect: the REDIRECT's kind picks the
    ' destination, not the kind that was asked for
    redirShow = uoParseTmdbTitle({
        kind: "movie", tmdb_id: 8, title: "Asked Movie",
        redirect: { id: 7, kind: "show", source: "library" }
    })
    ttEq("uo redirect dest show", uoRedirectDestination(redirShow), "ShowDetail")
    redirMovie = uoParseTmdbTitle({
        kind: "show", tmdb_id: 9, title: "Asked Show",
        redirect: { id: 3, kind: "movie", source: "library" }
    })
    ttEq("uo redirect dest movie", uoRedirectDestination(redirMovie), "MovieDetail")
    ttEq("uo redirect dest none", uoRedirectDestination(t), "")
    ttEq("uo redirect dest invalid", uoRedirectDestination(invalid), "")
end sub

' ------------------------------------------------------------ tail 2 fix pass: row ids + poll guard

sub testRowIdsPoll()
    ' every restorable row family carries unique,
    ' position-keyed ids (focus restore matches by id,
    ' so a repeated id lands focus on the wrong row)
    ttEq("vl playlist row id", vlPlaylistRowId(3), "playlist-3")
    ttEq("vl item row id", vlItemRowId(3), "item-3")
    ttEq("wp tile row id", wpTileRowId(2), "tiles-2")
    ttEq("wp reaction row id 0", wpReactionRowId(0), "reactions-0")
    ttEq("wp reaction row id 1", wpReactionRowId(1), "reactions-1")
    seenIds = {}
    dup = false
    for i = 0 to 11
        for each rid in [vlPlaylistRowId(i), vlItemRowId(i), wpTileRowId(i)]
            if seenIds.DoesExist(rid) then dup = true
            seenIds[rid] = true
        end for
    end for
    ttCheck("row ids unique", not dup)
    ttCheck("reaction halves differ", wpReactionRowId(0) <> wpReactionRowId(1))
    ' the poll guard: only a strictly newer answer absorbs
    ttCheck("poll first accepts", wpAcceptPoll(0, 1))
    ttCheck("poll newer accepts", wpAcceptPoll(3, 4))
    ttCheck("poll same drops", not wpAcceptPoll(3, 3))
    ttCheck("poll older drops", not wpAcceptPoll(3, 2))
end sub

sub main()
    testPersonParse()
    testPersonRules()
    testSearch()
    testLinks()
    testShare()
    testVideoPlaylists()
    testPartyRules()
    testPartyParseBodies()
    testMakeChannel()
    testUnowned()
    testRowIdsPoll()
    testShareSend()
    st = ttState()
    print "TAIL TESTS: "; st.passed; " passed, "; st.failed; " failed"
end sub

' ------------------------------------------------------------ the Send sheet (ShareSheet)

sub testShareSend()
    ' shParsePeople (SocialPerson: id required, the rest nullable)
    people = shParsePeople(ParseJSON("{""people"":[{""id"":2,""name"":""Mags"",""avatar_color"":""#A855F7"",""avatar_url"":""/api/a.jpg"",""last_sent"":123.5},{""id"":3,""name"":null}]}"))
    ttCheck("people parsed", people <> invalid)
    ttEq("people count", people.Count(), 2)
    ttEq("person name", people[0].name, "Mags")
    ttEq("person color", people[0].color, "#A855F7")
    ttCheck("person avatar", people[0].hasAvatar and people[0].avatarUrl = "/api/a.jpg")
    ttCheck("person last sent", people[0].lastSent = 123.5)
    ttEq("person null name", shPersonName(people[1]), "Someone")
    ttCheck("people bad element fails", shParsePeople(ParseJSON("{""people"":[{""name"":""X""}]}")) = invalid)
    ttCheck("people no key fails", shParsePeople(ParseJSON("{}")) = invalid)

    ' shShareArtwork (shareArtwork's base strip + keep rules)
    ttEq("shareart strips base", shShareArtwork("http://h:8008/api/x.jpg", "http://h:8008"), "/api/x.jpg")
    ttEq("shareart relative", shShareArtwork("/api/x.jpg", "http://h:8008"), "/api/x.jpg")
    ttEq("shareart protocol-relative dropped", shShareArtwork("//cdn/x.jpg", "http://h:8008"), "")
    ttEq("shareart https kept", shShareArtwork("https://cdn/x.jpg", "http://h:8008"), "https://cdn/x.jpg")
    ttEq("shareart bare dropped", shShareArtwork("relative/x.jpg", "http://h:8008"), "")
    ' Social.kt:645 trims first, and only a full
    ' "https://" rides — a bare "https:" prefix drops
    ttEq("shareart trims https", shShareArtwork("  https://cdn/x.jpg  ", "http://h:8008"), "https://cdn/x.jpg")
    ttEq("shareart trims then strips", shShareArtwork("  http://h:8008/api/x.jpg ", "http://h:8008"), "/api/x.jpg")
    ttEq("shareart https no slashes dropped", shShareArtwork("https:cdn/x.jpg", "http://h:8008"), "")
    ttEq("shareart blank dropped", shShareArtwork("   ", "http://h:8008"), "")

    ' shSendBody (hand-built body: blanks omitted, note trimmed)
    item = { itemType: "movie", itemId: "5", title: "T", subtitle: "1995", artwork: "/a.jpg", parentId: "" }
    ttEq("send body full", shSendBody([2, 3], item, "  hi  ", "fire"), "{""to"":[2,3],""item"":{""item_type"":""movie"",""item_id"":""5"",""title"":""T"",""subtitle"":""1995"",""artwork"":""/a.jpg""},""message"":""hi"",""emoji"":""fire""}")
    bare = { itemType: "episode", itemId: "9", title: "E", subtitle: "", artwork: "", parentId: "7" }
    ttEq("send body bare", shSendBody([4], bare, "", ""), "{""to"":[4],""item"":{""item_type"":""episode"",""item_id"":""9"",""title"":""E"",""parent_id"":""7""}}")

    ' shSendResult (null names in "to" dropped)
    res = shSendResult(ParseJSON("{""sent"":2,""to"":[""A"",null,""B""],""skipped"":[""C""]}"))
    ttEq("send result sent", res.sent, 2)
    ttEq("send result to", res.to.Count(), 2)
    ttEq("send result skipped", res.skipped.Count(), 1)
    ttEq("send result unreadable", shSendResult(invalid).sent, 0)

    ' shPickedNames (ShareSheet's names: people-list
    ' order, unnamed people dropped — Social.kt:820)
    ppl = [{ id: 2, name: "Mags" }, { id: 3, name: "" }, { id: 4, name: "Zed" }]
    ttEq("picked names people order", shSendButtonLabel(shPickedNames(ppl, [4, 2]), ""), "Send to Mags and Zed")
    ttEq("picked names count", shPickedNames(ppl, [2, 3, 4]).Count(), 2)
    ttEq("picked names unnamed only", shSendButtonLabel(shPickedNames(ppl, [3]), ""), "Pick someone")
    ttEq("picked names none", shPickedNames(ppl, []).Count(), 0)

    ' the button + done words
    ttEq("send label none", shSendButtonLabel([], ""), "Pick someone")
    ttEq("send label one", shSendButtonLabel(["A"], ""), "Send to A")
    ttEq("send label two", shSendButtonLabel(["A", "B"], ""), "Send to A and B")
    ttEq("send label three", shSendButtonLabel(["A", "B", "C"], ""), "Send to 3 people")
    ttEq("send label done wins", shSendButtonLabel(["A"], "Sent"), "Sent")
    ttEq("sent text none", shSentText([]), "Sent")
    ttEq("sent text one", shSentText(["A"]), "Sent to A")
    ttEq("sent text two", shSentText(["A", "B"]), "Sent to 2 people")
    ttEq("skipped none", shSkippedNote([]), "")
    ttEq("skipped two", shSkippedNote(["A", "B"]), "A and B can't watch this one, so it didn't go to them.")
    ttEq("initial", shPersonInitial("Mags"), "M")
    ttEq("initial blank", shPersonInitial(""), "?")
end sub
