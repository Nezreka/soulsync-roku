' test_demo.brs: "Try the demo", the small server inside the app: its
' library, what it answers, and what it remembers while somebody looks round.
'
' Run from the harness directory with the same files as
' test_utility.brs, player/sociallogic.brs, the three in source/demo, this file last.

function tdState() as object
    if m.td = invalid then m.td = { pass: 0, fail: 0 }
    return m.td
end function

sub tdEq(name as string, got as dynamic, want as dynamic)
    st = tdState()
    if got = want
        st.pass = st.pass + 1
        print "PASS  "; name
    else
        st.fail = st.fail + 1
        print "FAIL  "; name; "  got "; got; "  want "; want
    end if
end sub

function tdCatalog() as string
    s = ""
    s = s + "{""name"": ""t"", ""version"": 1, ""movies"": [{""id"": ""sintel"", ""title"": ""Sintel"", ""year"": 2010, ""runtime_min"": 15, ""synopsis"": ""A girl and her dragon."", ""poster"": ""poster"
    s = s + "s/sintel.jpg"", ""stream"": ""https://a.example/s.mp4"", ""license"": ""CC BY 3.0""}, {""id"": ""mine"", ""title"": ""Café Noir"", ""year"": 1950, ""runtime_min"": 2, ""poster"": ""https://b"
    s = s + ".example/c.jpg"", ""backdrop"": ""wide/c.jpg"", ""stream"": ""https://a.example/c.mp4"", ""license"": ""Public domain""}, {""id"": ""broken"", ""title"": ""No stream""}], ""music"": [{""arti"
    s = s + "st"": ""Frederic Chopin"", ""album"": ""Nocturnes"", ""year"": 2015, ""cover"": ""covers/n.jpg"", ""tracks"": [{""n"": 1, ""title"": ""Nocturne No. 1"", ""duration_sec"": 100, ""stream"": "
    s = s + """https://a.example/1.mp3""}, {""n"": 2, ""title"": ""Nocturne No. 2"", ""duration_sec"": 200, ""stream"": ""https://a.example/2.mp3""}]}, {""artist"": ""Frederic Chopin"", ""album"": ""Mazu"
    s = s + "rkas"", ""year"": 2015, ""cover"": ""covers/m.jpg"", ""tracks"": [{""n"": 1, ""title"": ""Mazurka"", ""duration_sec"": 50, ""stream"": ""https://a.example/3.mp3""}]}]}"
    return s
end function

function tdAsk(state as object, method as string, where as string, body = "" as string) as object
    nl = chr(13) + chr(10)
    return dsAnswer(state, dsParse(method + " " + where + " HTTP/1.1" + nl + "Host: x" + nl + "Content-Length: " + cxBytesFromAscii(body).Count().toStr() + nl + nl + body))
end function

sub main()
    tdEq("nothing to read is no library", dcRead("") = invalid, true)
    tdEq("a page that isn't a catalog is no library", dcRead("<html>") = invalid, true)
    tdEq("a catalog with no films is no library", dcRead("{""movies"": []}") = invalid, true)
    lib = dcRead(tdCatalog())
    tdEq("a film with nothing to play is left out", lib.films.Count(), 2)
    tdEq("films are numbered from 1", lib.films[1].id, 2)
    tdEq("a picture's own address is complete", lib.films[0].art, dcAddress() + "posters/sintel.jpg")
    tdEq("a complete address stays", lib.films[1].art, "https://b.example/c.jpg")
    tdEq("how long the file really plays", lib.films[0].seconds, 889)
    tdEq("a film we don't know: the catalog's minutes", lib.films[1].seconds, 120)
    tdEq("one artist, two albums", lib.artists.Count().toStr() + " " + lib.albums.Count().toStr(), "1 2")

    nl = chr(13) + chr(10)
    tdEq("half a request waits", dsParse("GET /api/x HTTP/1.1" + nl) = invalid, true)
    tdEq("a body still on its way waits", dsParse("POST /api/x HTTP/1.1" + nl + "Content-Length: 9" + nl + nl + "{") = invalid, true)
    ask = dsParse("get /api/x?q=caf%C3%A9%20noir&n=2 HTTP/1.1" + nl + nl)
    tdEq("the path without what's asked", ask.path, "/api/x")
    tdEq("the method in capitals", ask.method, "GET")
    tdEq("words come decoded", ask.query.q, "café noir")

    state = dsFresh(lib)
    tdEq("what it doesn't know is a 404", tdAsk(state, "GET", "/api/weather").code, 404)
    films = hmDecodeCatalog(tdAsk(state, "GET", "/api/player/video-catalog").data)
    tdEq("the app reads the catalog", films.movies.Count(), 2)
    tdEq("a film's page", tdAsk(state, "GET", "/api/video/detail/movie/1").data.title, "Sintel")
    tdEq("no such film", tdAsk(state, "GET", "/api/video/detail/movie/9").code, 404)
    tdEq("its poster", tdAsk(state, "GET", "/api/video/poster/movie/1?w=342").picture, dcAddress() + "posters/sintel.jpg")
    tdEq("no wide picture is a 404, not a stretched poster", tdAsk(state, "GET", "/api/video/backdrop/movie/1").code, 404)
    tdEq("a wide picture", tdAsk(state, "GET", "/api/video/backdrop/movie/2").picture, dcAddress() + "wide/c.jpg")
    tdEq("a film plays from where it's kept", tdAsk(state, "GET", "/api/player/playable/movie/1").data.url, "https://a.example/s.mp4")
    tdEq("a song too", tdAsk(state, "GET", "/api/player/playable/track/10102").data.url, "https://a.example/2.mp3")

    found = tdAsk(state, "GET", "/api/library/v2/quick-search?q=NOCT&artists=12").data
    tdEq("search finds albums", found.albums.Count(), 1)
    tdEq("and songs", found.songs.Count(), 2)
    tdEq("and leaves the rest out", found.artists.Count(), 0)
    tdEq("an artist by name", tdAsk(state, "GET", "/api/library/v2/artists?search=chop").data.artists.Count(), 1)
    dj = tdAsk(state, "GET", "/api/player/music/dj").data.modes
    tdEq("the DJ's ways", dj.Count(), 7)
    dj = tdAsk(state, "GET", "/api/player/music/dj/twin?queue=10101,10102&last=1").data
    tdEq("a song it picks is another album's", dj.picks.Count() > 0 and dj.picks[0].track.album_id <> 101, true)
    tdEq("and both had their turn", dj.planned, 2)
    dj = tdAsk(state, "GET", "/api/player/music/dj/artist?queue=10101&start=10101&count=5&exclude=10102").data
    tdEq("never one that's told not to", dj.picks.Count(), 1)
    dj = tdAsk(state, "GET", "/api/player/music/dj/bridge?queue=10101&last=1").data
    tdEq("a bridge needs two", dj.planned.toStr() + " " + dj.message, "0 Nothing else in the demo fits right now.")
    tdEq("a way it doesn't know", tdAsk(state, "GET", "/api/player/music/dj/nope?queue=10101").code, 404)
    tdEq("no word, everything", tdAsk(state, "GET", "/api/library/v2/songs").data.songs.Count(), 3)
    tdEq("an album's songs", tdAsk(state, "GET", "/api/library/v2/albums/101").data.album.tracks.Count(), 2)
    ' genres, a label's page and the folders
    stations = tdAsk(state, "GET", "/api/player/music-channels").data.channels
    genre = stations[1]
    tdEq("a mood comes first", stations[0].kind, "vibe")
    tdEq("a genre has its songs", genre.kind + " " + (genre.count = genre.tracks.Count()).toStr(), "genre true")
    tdEq("a genre's albums", tdAsk(state, "GET", "/api/library/v2/albums?page=1&genre=" + genre.name).data.pagination.total_count > 0, true)
    tdEq("no albums of another genre", tdAsk(state, "GET", "/api/library/v2/albums?genre=Polka").data.albums.Count(), 0)
    old = tdAsk(state, "GET", "/api/library/v2/albums?sort=year_asc").data.albums
    young = tdAsk(state, "GET", "/api/library/v2/albums?sort=year_desc").data.albums
    tdEq("the oldest album first, or the newest", old[0].year <= old[1].year and young[0].year >= young[1].year, true)
    abc = tdAsk(state, "GET", "/api/library/v2/songs?sort=title").data.songs
    tdEq("songs from a to z", lcase(abc[0].title) <= lcase(abc[1].title), true)
    tdEq("a label's albums", tdAsk(state, "GET", "/api/library/v2/albums?label=SoulSync%20Demo").data.albums.Count(), 2)
    top = tdAsk(state, "GET", "/api/library/v2/folders?path=&page=1").data
    tdEq("the top folder", top.name + " " + top.folders.Count().toStr(), "Music 1")
    artist = tdAsk(state, "GET", "/api/library/v2/folders?path=" + hmUrlEncode(top.folders[0].path)).data
    album = tdAsk(state, "GET", "/api/library/v2/folders?path=" + hmUrlEncode(artist.folders[0].path)).data
    tdEq("an album's folder", album.up.Count().toStr() + " " + album.songs.Count().toStr(), "2 2")
    tdEq("everything below a folder", tdAsk(state, "GET", "/api/library/v2/folders/songs?path=music&count=500").data.songs.Count() > 2, true)
    tdEq("a folder that isn't there", tdAsk(state, "GET", "/api/library/v2/folders?path=music/Nobody").code, 404)

    ' the guide: 1797197400 is the half hour before
    guide = tdAsk(state, "GET", "/api/player/guide/schedule?from=1797197400000&to=1797211800000&offset=0&limit=24").data
    tdEq("times start at the window", guide.base_s, "1797197400")
    first = guide.channels[0]
    tdEq("every film is on the first channel", first.id, "all")
    tdEq("something is on when it starts", first.programs[0][0] <= 0 and first.programs[0][1] > 0, true)
    last = first.programs[first.programs.Count() - 1]
    tdEq("and until it ends", last[0] < 14400 and last[1] >= 14400, true)
    gaps = 0
    for i = 1 to first.programs.Count() - 1
        if first.programs[i][0] <> first.programs[i - 1][1] then gaps = gaps + 1
    end for
    tdEq("one after the other, no gaps", gaps, 0)
    later = tdAsk(state, "GET", "/api/player/guide/schedule?from=1797199200000&to=1797211800000").data
    tdEq("half an hour later the same film is on", later.channels[0].programs[0][0] + 1800, tdOn(first.programs, 1800)[0])
    radio = guide.channels[guide.channels.Count() - 1]
    tdEq("the music has a channel", radio.music, true)
    ch = utServerChannel(first, utServerBaseSec(guide), "http://127.0.0.1:1")
    tdEq("the app reads a channel", ch.programs.Count(), first.programs.Count())
    tdEq("one page at a time", tdAsk(state, "GET", "/api/player/guide/schedule?from=1797197400000&to=1797211800000&offset=1&limit=1").data.channels.Count(), 1)
    tdEq("only the ones asked for", tdAsk(state, "GET", "/api/player/guide/schedule?from=1797197400000&to=1797211800000&ids=music").data.channels[0].id, "music")

    where = "/api/player/progress"
    tdAsk(state, "POST", where, "{""item_type"": ""movie"", ""item_id"": 1, ""position_seconds"": 300, ""duration_seconds"": 889}")
    tdAsk(state, "POST", where, "{""item_type"": ""movie"", ""item_id"": 2, ""position_seconds"": 60, ""duration_seconds"": 120}")
    tdEq("where a film was left", tdAsk(state, "GET", where + "?item_type=movie&item_id=1").data.progress.position_seconds, 300)
    going = tdAsk(state, "GET", "/api/player/continue").data.items
    tdEq("both to go on with, the last one first", going.Count().toStr() + " " + going[0].item_id.toStr(), "2 2")
    tdAsk(state, "POST", "/api/player/watched", "{""item_type"": ""movie"", ""item_id"": 2, ""watched"": true}")
    tdEq("a watched film isn't left half way", tdAsk(state, "GET", "/api/player/continue").data.items.Count(), 1)
    tdEq("and its page says so", tdAsk(state, "GET", "/api/video/detail/movie/2").data.watched, true)
    tdAsk(state, "POST", "/api/player/watchlist", "{""item_type"": ""movie"", ""item_id"": 1}")
    tdEq("on the watchlist", tdAsk(state, "GET", "/api/player/watchlist").data.items.Count(), 1)
    tdAsk(state, "DELETE", "/api/player/watchlist?item_type=movie&item_id=1")
    tdEq("and off it", tdAsk(state, "GET", "/api/player/watchlist").data.items.Count(), 0)

    ' the show
    films = hmDecodeCatalog(tdAsk(state, "GET", "/api/player/video-catalog").data)
    tdEq("a show with its episodes", films.shows.Count().toStr() + " " + films.shows[0].title + " " + films.shows[0].episodes.Count().toStr(), "1 Caminandes 3")
    tdEq("and what's new", films.recentEpisodes.Count(), 3)
    show = vdParseShowDetail(tdAsk(state, "GET", "/api/video/detail/show/1").data)
    tdEq("its page: a season, an episode", show.seasons.Count().toStr() + " " + show.seasons[0].episodes[1].title, "1 Gran Dillama")
    tdEq("nothing begun yet", show.nextUp = invalid, true)
    tdEq("no such show", tdAsk(state, "GET", "/api/video/detail/show/2").code, 404)
    for each where in ["poster/show/1?w=342", "poster/season/1", "backdrop/show/1", "poster/episode/3"]
        tdEq("a picture from the app: " + where, left(tdAsk(state, "GET", "/api/video/" + where).picture, 17), "pkg:/images/demo/")
    end for
    tdEq("an episode plays", right(tdAsk(state, "GET", "/api/player/playable/episode/2").data.url, 25), "02_gran_dillama_1080p.mp4")
    tdEq("and no other", tdAsk(state, "GET", "/api/player/playable/episode/9").code, 404)
    tdAsk(state, "POST", "/api/player/progress", "{""item_type"": ""episode"", ""item_id"": ""1"", ""position_seconds"": 88, ""duration_seconds"": 90, ""finished"": true}")
    tdAsk(state, "POST", "/api/player/progress", "{""item_type"": ""episode"", ""item_id"": ""2"", ""position_seconds"": 40.5, ""duration_seconds"": 146}")
    show = vdParseShowDetail(tdAsk(state, "GET", "/api/video/detail/show/1").data)
    tdEq("on to the next one, where it was left", show.nextUp.episodeId.toStr() + " " + show.nextUp.viewOffsetMs.toStr(), "2 40000")
    tdEq("the first is seen", show.seasons[0].episodes[0].watched and not show.seasons[0].episodes[1].watched, true)
    place = lkPlace({ contentId: "1-s1-e2", mediaType: "episode" })
    tdEq("a link to an episode names it", place.id + " " + place.season.toStr() + " " + place.episode.toStr(), "1 1 2")
    guide = tdAsk(state, "GET", "/api/player/guide/schedule?from=1797197400000&to=1797211800000&ids=show-1").data
    ch = utServerChannel(guide.channels[0], utServerBaseSec(guide), "http://127.0.0.1:1")
    tdEq("a channel of its own", ch.programs.Count() = guide.channels[0].programs.Count() and ch.programs.Count() > 100, true)

    ' made-up friends, as the page for them reads them
    now = CreateObject("roDateTime").AsSeconds() * 1&
    tdEq("the page is there", soOpen(tdAsk(state, "GET", "/api/player/settings").data), true)
    ov = soOverview(tdAsk(state, "GET", "/api/social/overview").data, now)
    tdEq("friends, a request and your own page", ov.friends.Count().toStr() + " " + ov.asks.Count().toStr() + " " + ov.me.handle, "4 1 you")
    tdEq("somebody plays a song that can be played", ov.friends[0].on.song.trackId > 0 and tdAsk(state, "GET", "/api/player/playable/track/" + ov.friends[0].on.song.trackId.toStr()).code = 200, true)
    readable = ""
    for each p in dpPeople()
        page = soPage(tdAsk(state, "GET", "/api/social/view/" + p.handle).data, now)
        if page = invalid or page.plays = (p.quiet = true) then readable = readable + p.handle + " "
    end for
    tdEq("everybody's page opens", readable, "")
    mara = soPage(tdAsk(state, "GET", "/api/social/view/mara").data, now)
    tdEq("with songs, artists and a playlist", mara.spans.Count() = 2 and mara.spans[0].songs.Count() > 0 and mara.shared.Count() > 0 and mara.playlists.Count() = 1, true)
    found = soPeople(tdAsk(state, "GET", "/api/social/search?q=vale").data.results, now)
    tdEq("somebody found by name", found.Count(), 1)
    tdEq("and it's them", found[0].handle, "junovale")
    tdEq("nobody by that name", tdAsk(state, "GET", "/api/social/view/zoe").code, 404)
    found = soEntries(tdAsk(state, "GET", "/api/playlist-catalog/search?q=train&limit=48&offset=0").data.results)
    tdEq("a song by its name and who plays it", tdAsk(state, "GET", "/api/library/v2/songs?q=mazurka%20chopin").data.songs.Count(), 1)
    tdEq("a playlist by its name", found.Count().toStr() + " " + found[0].name, "1 Night train")
    tdEq("and by its genre", soEntries(tdAsk(state, "GET", "/api/playlist-catalog/search?genre=Jazz").data.results).Count(), 1)
    tdEq("all of it", soWhole(tdAsk(state, "GET", "/api/playlist-catalog/entries/demo-1").data).haveCount, 2)
    tdAsk(state, "POST", "/api/social/friends/respond", "{""friendship_id"": ""ida"", ""action"": ""accept""}")
    ov = soOverview(tdAsk(state, "GET", "/api/social/overview").data, now)
    tdEq("a request is answered", ov.friends.Count().toStr() + " " + ov.asks.Count().toStr(), "5 0")
    ' your own page can be changed, and goes by its new name
    tdEq("your page has its switches", ov.own.playing and ov.own.visibility = "code_only" and not ov.own.isNew, true)
    ov.own.handle = "robin"
    ov.own.look = "paper"
    ov.own.enabled = false
    no = tdAsk(state, "POST", "/api/social/profile/save", FormatJson(soOwnBody(ov.own, ov.own)))
    tdEq("the rules come before the first thing that's shared", soRulesFirst(no.code, FormatJson(no.data)), true)
    rules = soRules(tdAsk(state, "GET", "/api/social/rules").data)
    tdEq("four rules and nine reasons", rules.rules.Count() * 10 + rules.reasons.Count(), 49)
    tdAsk(state, "POST", "/api/social/rules/accept", "{""version"": 1}")
    tdAsk(state, "POST", "/api/social/friends/block", "{""target_handle"": ""noor""}")
    tdEq("somebody blocked", soTie(soOverview(tdAsk(state, "GET", "/api/social/overview").data, now), "noor"), "blocked")
    tdAsk(state, "POST", "/api/social/friends/remove", "{""friendship_id"": ""noor""}")
    tdEq("and let back", soTie(soOverview(tdAsk(state, "GET", "/api/social/overview").data, now), "noor"), "none")
    tdEq("a report is taken", tdAsk(state, "POST", "/api/social/report", "{""target_handle"": ""noor"", ""reason"": ""spam""}").code, 200)
    tdEq("a playlist's too", tdAsk(state, "POST", "/api/playlist-catalog/report", "{""catalog_id"": ""pl_demo-1"", ""reason"": ""spam""}").code, 200)
    said = tdAsk(state, "POST", "/api/social/profile/save", FormatJson(soOwnBody(ov.own, ov.own)))
    tdEq("saved", soSaved(said.data, false), "Saved. Nothing is shared any more.")
    ov = soOverview(tdAsk(state, "GET", "/api/social/overview").data, now)
    tdEq("and there the next time", ov.own.handle + " " + ov.own.look, "robin paper")
    tdEq("switched off", ov.mine, false)
    tdEq("the page by its new name", soPage(tdAsk(state, "GET", "/api/social/view/robin").data, now).own, true)
    tdAsk(state, "POST", "/api/social/profile/rotate-code", "{}")
    tdEq("another code", soOverview(tdAsk(state, "GET", "/api/social/overview").data, now).code <> ov.code, true)
    ' deleted, in a demo of its own: nothing of you is left, and a new page can be made
    other = dsFresh(state.lib)
    tdEq("deleted", tdAsk(other, "POST", "/api/social/profile/delete", "{}").code, 200)
    bare = soOverview(tdAsk(other, "GET", "/api/social/overview").data, now)
    tdEq("no page", bare.own.isNew and not bare.mine and bare.code = "", true)
    tdEq("and no friends", bare.friends.Count() + bare.asks.Count() + bare.asked.Count() + bare.blocked.Count(), 0)
    none = soTalks(tdAsk(other, "GET", "/api/social/messages").data, now)
    tdEq("nor messages", none.talks.Count() + none.friends.Count() + none.unread, 0)
    tdAsk(other, "POST", "/api/social/rules/accept", "{""version"": 1}")
    bare.own.handle = "wren"
    tdAsk(other, "POST", "/api/social/profile/save", FormatJson(soOwnBody(bare.own, bare.own)))
    bare = soOverview(tdAsk(other, "GET", "/api/social/overview").data, now)
    tdEq("a new one", bare.own.handle + " " + bare.mine.toStr() + " " + bare.friends.Count().toStr(), "wren true 0")
    tdEq("the other demo is as it was", soOverview(tdAsk(state, "GET", "/api/social/overview").data, now).friends.Count(), 5)
    ' messages
    ts = soTalks(tdAsk(state, "GET", "/api/social/messages").data, now)
    tdEq("who was written with last is first", ts.talks[0].person.handle + " " + ts.talks[1].person.handle, "mara theo")
    tdEq("and who else there is", ts.friends.Count(), 2)
    tdEq("one is new", tdAsk(state, "GET", "/api/social/messages/unread").data.unread, 1)
    tdAsk(state, "POST", "/api/social/messages/read", "{""handle"": ""mara"", ""n"": 4}")
    tdEq("until it's read", tdAsk(state, "GET", "/api/social/messages/unread").data.unread, 0)
    said = tdAsk(state, "POST", "/api/social/messages/send", "{""handle"": ""kitsune"", ""text"": ""hello"", ""id"": ""u1""}")
    tdEq("written", soState(soMsg(said.data.message)), "Sent")
    ts = soTalks(tdAsk(state, "GET", "/api/social/messages").data, now)
    tdEq("now that's the first one", soUnder(ts.talks[0]), "You: hello")
    tdAsk(state, "POST", "/api/social/messages/clear", "{""handle"": ""kitsune""}")
    tdEq("your copy goes", soTalk(tdAsk(state, "GET", "/api/social/messages/with/kitsune").data, now).messages.Count(), 0)
    tdAsk(state, "POST", "/api/social/messages/settings", "{""on"": false}")
    tk = soTalk(tdAsk(state, "GET", "/api/social/messages/with/mara").data, now)
    tdEq("off says why", tk.why, "Messages are off for you.")
    tdEq("nobody by that name to write with", tdAsk(state, "GET", "/api/social/messages/with/zoe").code, 404)
    no = tdAsk(state, "POST", "/api/social/blend", "{""target_handle"": ""mara""}")
    tdEq("what needs a real server says so", no.code = 409 and instr(1, soWhy("http_error", FormatJson(no.data)), "server of your own") > 0, true)

    ' pages that said "loading" or "couldn't load" for good
    for each path in ["/api/player/notifications", "/api/player/notifications/prefs", "/api/player/commercials/config", "/api/player/issues"]
        tdEq("an answer for " + path, tdAsk(state, "GET", path).code, 200)
    end for

    for each place in dsHidden()
        tdEq("nothing to see at " + place, left(place, 8), "/player/")
    end for
    st = tdState()
    print "DEMO: "; st.pass; " passed, "; st.fail; " failed"
end sub

' what's on that many seconds after the start
function tdOn(programs as object, at as integer) as object
    for each p in programs
        if p[0] <= at and p[1] > at then return p
    end for
    return [-1]
end function
