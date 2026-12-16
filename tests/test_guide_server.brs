' test_guide_server.brs — the guide the server schedules
' (GET /api/player/guide/schedule, core/player/guide), read into
' the same channel shape utFinishOne builds here. The sample is a
' real answer of the server's code for its test fixture.
'
' Run from the harness directory with the same files as
' test_utility.brs, this file last.

function tgState() as object
    if m.tg = invalid then m.tg = { pass: 0, fail: 0 }
    return m.tg
end function

sub tgEq(name as string, got as dynamic, want as dynamic)
    st = tgState()
    ok = (got = want)
    if ok
        st.pass = st.pass + 1
        print "PASS  "; name
    else
        st.fail = st.fail + 1
        print "FAIL  "; name; "  got "; got; "  want "; want
    end if
end sub

function tgSample() as object
    s = ""
    s = s + "{""success"": true, ""version"": 1, ""from"": 1797197400000, ""to"": 1797204600000, ""total"": 3, ""base_s"": ""1797197400"", ""offset"": 0, ""clock"": {""tz"": ""America/Los_Angeles"", ""offset_minutes"""
    s = s + ": -480, ""day"": ""2026-12-13""}, ""fields"": [""start"", ""end"", ""type"", ""id"", ""detail_id"", ""title"", ""subtitle"", ""art"", ""premiere""], ""channels"": [{""id"": ""made-c-yt"", ""number"": 112, ""name"":"
    s = s + " ""Mythical Forever"", ""kind"": ""server"", ""blurb"": ""YouTube \u00b7 Good Mythical Morning, Mythical Kitchen"", ""music"": false, ""ordered"": false, ""art"": [""/api/video/img?u=https%3A%2F%2F"
    s = s + "i.ytimg.com%2Fvi%2Fyt002%2Fmqdefault.jpg"", ""/api/video/img?u=https%3A%2F%2Fi.ytimg.com%2Fvi%2Fyt004%2Fmqdefault.jpg"", ""/api/video/img?u=https%3A%2F%2Fi.ytimg.com%2Fvi%2Fyt006%2Fmqd"
    s = s + "efault.jpg"", ""/api/video/img?u=https%3A%2F%2Fi.ytimg.com%2Fvi%2Fyt008%2Fmqdefault.jpg""], ""programs"": [[-20, 1939, ""youtube"", ""yt023"", null, ""Clip 23"", ""Mythical Kitchen"", ""/api/vid"
    s = s + "eo/img?u=https%3A%2F%2Fi.ytimg.com%2Fvi%2Fyt023%2Fmqdefault.jpg"", 0], [1939, 2034, ""commercial"", ""arc-0006"", null, ""2009 Ad 6"", ""Commercial Break"", null, 0], [2034, 2049, ""commerci"
    s = s + "al"", ""arc-0005"", null, ""2003 Ad 5"", ""Commercial Break"", null, 0], [2049, 2059, ""commercial"", ""arc-0002"", null, ""1987 Ad 2"", ""Commercial Break"", null, 0], [2059, 3259, ""youtube"", ""y"
    s = s + "t014"", null, ""Clip 14"", ""Mythical Kitchen"", ""/api/video/img?u=https%3A%2F%2Fi.ytimg.com%2Fvi%2Fyt014%2Fmqdefault.jpg"", 0], [3259, 3319, ""commercial"", ""arc-0001"", null, ""1985 Ad 1"","
    s = s + " ""Commercial Break"", null, 0]]}, {""id"": ""type-movies"", ""number"": 117, ""name"": ""Movies"", ""kind"": ""type"", ""blurb"": ""every film you own"", ""music"": false, ""ordered"": false, ""art"": [""/a"
    s = s + "pi/video/poster/movie/1?w=342"", ""/api/video/poster/movie/5?w=342"", ""/api/video/poster/movie/6?w=342"", ""/api/video/poster/movie/7?w=342""], ""programs"": [[-4860, 4140, ""movie"", ""118"","
    s = s + " 118, ""Film 118"", ""1955"", ""/api/video/poster/movie/118?w=342"", 0], [4140, 4155, ""commercial"", ""arc-0005"", null, ""2003 Ad 5"", ""Commercial Break"", null, 0], [4155, 4185, ""commercial"""
    s = s + ", ""arc-0000"", null, ""1977 Ad 0"", ""Commercial Break"", null, 0], [4185, 4195, ""commercial"", ""arc-0002"", null, ""1987 Ad 2"", ""Commercial Break"", null, 0], [4195, 19800, ""movie"", ""10"", "
    s = s + "10, ""Film 10"", ""1984"", ""/api/video/poster/movie/10?w=342"", 0]]}, {""id"": ""music-vibe-chill"", ""number"": 155, ""name"": ""Chill"", ""kind"": ""vibe"", ""blurb"": ""1,200 songs \u00b7 by mood"", """
    s = s + "music"": true, ""ordered"": false, ""art"": [""/api/library/v2/artwork/album/7?size=thumb""], ""programs"": [[0, 200, ""track"", ""6008"", 7, ""Chill 8"", ""Calm"", ""/api/library/v2/artwork/album/7"
    s = s + "?size=thumb"", 0], [200, 400, ""track"", ""6005"", 7, ""Chill 5"", ""Calm"", ""/api/library/v2/artwork/album/7?size=thumb"", 0], [400, 600, ""track"", ""6002"", 7, ""Chill 2"", ""Calm"", ""/api/librar"
    s = s + "y/v2/artwork/album/7?size=thumb"", 0], [600, 800, ""track"", ""6007"", 7, ""Chill 7"", ""Calm"", ""/api/library/v2/artwork/album/7?size=thumb"", 0], [800, 1000, ""track"", ""6011"", 7, ""Chill 11"""
    s = s + ", ""Calm"", ""/api/library/v2/artwork/album/7?size=thumb"", 0], [1000, 1200, ""track"", ""6009"", 7, ""Chill 9"", ""Calm"", ""/api/library/v2/artwork/album/7?size=thumb"", 0]]}]}"
    return ParseJSON(s)
end function

sub main()
    m.utSoftBits = true
    answer = tgSample()
    base = utServerBaseSec(answer)
    tgEq("base_s read as a long", base, 1797197400&)
    byId = {}
    for each c in answer.channels
        ch = utServerChannel(c, base, "http://srv:8008")
        byId[ch.id] = ch
    end for
    mv = byId["type-movies"]
    tgEq("movies number", mv.number, 117)
    tgEq("movies name", mv.name, "Movies")
    tgEq("movies kind label", mv.kindLabel, "Everything")
    tgEq("movies programs", mv.programs.Count(), 5)
    p0 = mv.programs[0]
    tgEq("first start", p0.startSec, 1797192540&)
    tgEq("first end", p0.endSec, 1797201540&)
    tgEq("first type", p0.itemType, "movie")
    tgEq("first id", p0.itemId, "118")
    tgEq("first title", p0.title, "Film 118")
    tgEq("not music", mv.isMusic, false)
    ch = byId["music-vibe-chill"]
    tgEq("music is music", ch.isMusic, true)
    tgEq("music pool is the window's tracks", ch.musicPool.Count(), 6)
    tgEq("music pool first id", ch.musicPool[0].itemId, "6008")
    tgEq("music blocks merged", ch.programs.Count() < 6, true)
    tgEq("music block title is the channel", ch.programs[0].title, "Chill")
    path = utServerSchedulePath(1797197400&, 1797211800&, 60, 60, invalid)
    tgEq("page path", path, "/api/player/guide/schedule?from=1797197400000&to=1797211800000&offset=60&limit=60")
    path = utServerSchedulePath(1797197400&, 1797211800&, 0, 60, ["kids", "made-c-yt", "bad id"])
    tgEq("ids path", path, "/api/player/guide/schedule?from=1797197400000&to=1797211800000&ids=kids,made-c-yt")
    tgFavorites()
    st = tgState()
    print "GUIDE-SERVER: "; st.pass; " passed, "; st.fail; " failed"
end sub

' GET /api/player/guide/favorites/now: the same channel shape plus `now`,
' the index of the programme on air (-1 = nothing). Home's Favorite
' Channels row reads it (homelogic) and tunes it (utilitylogic).
function tgFavAnswer() as object
    a = tgSample()
    a.channels[0].now = 0
    a.channels[1].now = 0
    a.channels[2].now = 0
    a.channels.Push({ id: "off-air", number: 120, name: "Off Air", kind: "server", music: false, art: [], programs: [], now: -1 })
    ad = ParseJSON(FormatJSON(a.channels[0]))
    ad.id = "in-a-break"
    ad.number = 121
    ad.now = 1
    a.channels.Push(ad)
    return a
end function

sub tgFavorites()
    a = tgFavAnswer()
    baseSec = 1797197400&
    nowSec = baseSec + 100&
    srv = "http://srv:8008"
    favs = hmParseFavChannelsNow(a, srv, nowSec)
    tgEq("fav: off-air channel skipped", favs.Count(), 4)
    tgEq("fav: favourite order kept", favs[0].id + "," + favs[1].id + "," + favs[2].id + "," + favs[3].id, "made-c-yt,type-movies,music-vibe-chill,in-a-break")
    tgEq("fav: title is what's on", favs[1].title, "Film 118")
    tgEq("fav: number", favs[1].number, 117)
    tgEq("fav: programme art", favs[1].art, srv + "/api/video/poster/movie/118?w=342")
    tgEq("fav: no programme art falls back to the channel's", left(favs[3].art, len(srv + "/api/video/img")), srv + "/api/video/img")
    tgEq("fav: progress", int(favs[0].progress * 1000), int(120 / 1959.0 * 1000))
    tgEq("fav: bad answer, no entries", hmParseFavChannelsNow({ building: true }, srv, nowSec).Count(), 0)
    tgEq("fav: now past the list skipped", hmParseFavChannelsNow({ base_s: "1", channels: [{ id: "x", now: 3, programs: [] }] }, srv, nowSec).Count(), 0)

    layout = { version: 1, billboard: true, rows: [{ id: "live-guide", style: "wide", on: true }, { id: "favorite-channels", style: "wide", on: true }] }
    empty = hmDecodeCatalog(invalid)
    ctx = { base: srv, catalog: empty, copies: hmBuildCopies(empty), continueItems: [], watchlist: [], albums: [], podcasts: [], books: [], collections: [], discover: [], favChannels: favs, month0: 0, dayOfMonth: 1 }
    shelves = hmBuildShelves(layout, ctx)
    tgEq("fav row drawn", shelves.Count(), 1)
    tgEq("fav row id", shelves[0].id, "favorite-channels")
    tgEq("fav row is wide", shelves[0].form, "wide")
    tgEq("fav row cards", shelves[0].cards.Count(), 4)
    tgEq("fav card tunes the channel", shelves[0].cards[1].action.kind + ":" + shelves[0].cards[1].action.channelId, "tune:type-movies")
    tgEq("fav card subtitle", shelves[0].cards[1].subtitle, "CH 117 · Movies")
    ctx.favChannels = []
    tgEq("fav row skipped when empty", hmBuildShelves(layout, ctx).Count(), 0)
    ctx.Delete("favChannels")
    tgEq("fav row skipped without data", hmBuildShelves(layout, ctx).Count(), 0)

    req = utFavTuneRequest(srv, a.channels[1], baseSec, nowSec)
    tgEq("tune video: programme on now", req.itemType + ":" + req.itemId, "movie:118")
    tgEq("tune video: at its offset", req.resumeMs, 4960000&)
    tgEq("tune video: later programmes queue", req.queue.Count(), 4)
    tgEq("tune video: guide playback", req.isLiveGuide, true)
    tgEq("tune video: channel id", req.channelId, "type-movies")
    req = utFavTuneRequest(srv, a.channels[2], baseSec, baseSec + 250&)
    tgEq("tune music: the track on now first", req.itemId, "6005")
    tgEq("tune music: the rest queue", req.queue.Count(), 5)
    tgEq("tune: nothing on, nothing", utFavTuneRequest(srv, a.channels[2], baseSec, baseSec + 5000&) = invalid, true)

    surf = { base_s: "1797197400", channels: a.channels }
    hop = utFavSurf(srv, surf, "made-c-yt", 1, nowSec)
    tgEq("CH+ goes to the next", hop.raw.id, "type-movies")
    hop = utFavSurf(srv, surf, "made-c-yt", -1, nowSec)
    tgEq("CH- wraps, skipping off-air", hop.raw.id, "in-a-break")
    hop = utFavSurf(srv, surf, "type-movies", 1, baseSec + 1500&)
    tgEq("CH+ skips a channel with nothing on now", hop.raw.id, "in-a-break")
    tgEq("one channel: no surf", utFavSurf(srv, { base_s: "1", channels: [a.channels[0]] }, "made-c-yt", 1, nowSec) = invalid, true)
end sub
