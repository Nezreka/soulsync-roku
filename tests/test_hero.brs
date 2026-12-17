' test_hero.brs — desktop-harness tests for the hero preview's
' pure logic (source/player/herologic.brs): which clip for which
' state (the server's plan, parsed), what the video node loads
' (direct only, never a conversion), where Play starts (the
' moment shown), the rest delay and stopping (the gate), and the
' card -> target mapping. Android's HeroPreviewTest.kt.
'
' Run from the harness directory:
'   ./run.sh ~/workspace/soulsync-roku/source/player/nodeutil.brs \
'            ~/workspace/soulsync-roku/source/connect/iplabel.brs \
'            ~/workspace/soulsync-roku/source/player/homelogic.brs \
'            ~/workspace/soulsync-roku/source/player/herologic.brs \
'            ~/workspace/soulsync-roku/tests/test_hero.brs
' All files share one scope; this file's main() is the entry point.

function hpState() as object
    if m.hp = invalid then m.hp = { passed: 0, failed: 0 }
    return m.hp
end function

sub hpCheck(name as string, cond as boolean)
    st = hpState()
    if cond
        st.passed = st.passed + 1
        print "PASS "; name
    else
        st.failed = st.failed + 1
        print "FAIL "; name
    end if
end sub

function hpResume() as object
    return heroParsePlan(ParseJSON("{""success"":true,""preview"":{""mode"":""resume"",""label"":null,""clip"":{""item_type"":""movie"",""item_id"":""7"",""start"":1170.0,""end"":1200.0},""trailer"":null,""play"":{""item_type"":""movie"",""item_id"":""7"",""start"":1200.0}}}"))
end function

function hpPreviously() as object
    return heroParsePlan(ParseJSON("{""preview"":{""mode"":""previously"",""label"":""Previously"",""clip"":{""item_type"":""episode"",""item_id"":""41"",""start"":2870.0,""end"":2900.0},""trailer"":null,""play"":{""item_type"":""episode"",""item_id"":""42"",""start"":0}}}"))
end function

function hpTrailer() as object
    return heroParsePlan(ParseJSON("{""preview"":{""mode"":""trailer"",""label"":null,""clip"":null,""trailer"":{""key"":""abc"",""url"":""/api/player/trailer/abc/stream"",""stream_url"":""/api/player/token-trailer/abc/stream?ct=x""},""play"":{""item_type"":""movie"",""item_id"":""7"",""start"":0}}}"))
end function

sub testWhichClip()
    r = hpResume()
    hpCheck("resume mode", r.mode = "resume")
    hpCheck("resume clip window", r.clip.startMs = 1170000& and r.clip.endMs = 1200000&)
    hpCheck("resume play at the point", r.play.startMs = 1200000&)
    p = hpPreviously()
    hpCheck("previously mode + label", p.mode = "previously" and p.label = "Previously")
    hpCheck("previously clip is the last episode", p.clip.itemId = "41")
    hpCheck("previously plays the next from the top", p.play.itemId = "42" and p.play.startMs = 0&)
    t = hpTrailer()
    hpCheck("trailer mode", t.mode = "trailer" and t.trailer.key = "abc")
    hpCheck("trailer signed address", t.trailer.streamUrl = "/api/player/token-trailer/abc/stream?ct=x")
    n = heroParsePlan(ParseJSON("{""preview"":{""mode"":""none"",""clip"":null,""trailer"":null,""play"":null}}"))
    hpCheck("none keeps the art", n.mode = "none" and n.play = invalid)
    b = heroParsePlan(ParseJSON("{""preview"":{""mode"":""trailer"",""trailer"":null}}"))
    hpCheck("a trailer mode with no trailer is none", b.mode = "none")
    hpCheck("junk is none", heroParsePlan(invalid).mode = "none")
end sub

sub testSource()
    base = "http://h:8008"
    direct = ParseJSON("{""url"":""/api/player/stream/movie/7"",""stream_url"":""/api/player/token-stream/movie/7?ct=t"",""mime"":""video/x-matroska""}")
    s = heroSource(hpResume(), base, direct)
    hpCheck("direct clip plays", s <> invalid)
    if s <> invalid
        hpCheck("direct clip is the token address, asked as a preview", s.url = "http://h:8008/api/player/token-stream/movie/7?ct=t&preview=1")
        hpCheck("direct clip window", s.startMs = 1170000& and s.endMs = 1200000& and not s.isTrailer)
    end if
    conv = ParseJSON("{""url"":""/api/player/transcode/movie/7"",""stream_url"":""/api/player/token-transcode/movie/7?ct=t"",""transcode"":{""video"":""h264""}}")
    hpCheck("a clip that needs converting is skipped", heroSource(hpResume(), base, conv) = invalid)
    ' the answer's transcode block alone skips it (a converted answer whose address looks direct)
    convDirect = ParseJSON("{""stream_url"":""/api/player/token-stream/movie/7?ct=t"",""transcode"":{""video"":""h264""}}")
    hpCheck("a transcode answer is skipped even with a direct-looking address", heroSource(hpResume(), base, convDirect) = invalid)
    sneaky = ParseJSON("{""stream_url"":""/api/player/token-transcode/movie/7?ct=t""}")
    hpCheck("a converter address is skipped whatever the answer says", heroSource(hpResume(), base, sneaky) = invalid)
    hpCheck("no answer is no clip", heroSource(hpResume(), base, invalid) = invalid)
    hpCheck("no token address is no clip (no headers on the node)", heroSource(hpResume(), base, ParseJSON("{""url"":""/api/player/stream/movie/7""}")) = invalid)
    ts = heroSource(hpTrailer(), base, invalid)
    hpCheck("trailer plays its signed address", ts <> invalid and ts.url = "http://h:8008/api/player/token-trailer/abc/stream?ct=x" and ts.isTrailer)
    unsigned = heroParsePlan(ParseJSON("{""preview"":{""mode"":""trailer"",""trailer"":{""key"":""k"",""url"":""/api/player/trailer/k/stream""}}}"))
    hpCheck("an unsigned trailer can't play on the node", heroSource(unsigned, base, invalid) = invalid)
    hpCheck("format mkv", heroStreamFormat("video/x-matroska") = "mkv")
    hpCheck("format mp4", heroStreamFormat("video/mp4") = "mp4")
    hpCheck("preview url once", heroPreviewUrl("http://a/x?preview=1") = "http://a/x?preview=1")
    hpCheck("preview url bare", heroPreviewUrl("http://a/x") = "http://a/x?preview=1")
    hpCheck("playable path asks original with caps", heroPlayablePath(hpResume().clip, "&codecs=h264") = "/api/player/playable/movie/7?q=original&codecs=h264")
end sub

sub testHandoff()
    r = hpResume()
    hpCheck("play carries on from the moment shown", heroPlayStartMs(r, 1185000&) = 1185000&)
    hpCheck("nothing shown: the resume point", heroPlayStartMs(r, -1&) = 1200000&)
    hpCheck("never past the resume point", heroPlayStartMs(r, 1260000&) = 1200000&)
    hpCheck("never before the clip", heroPlayStartMs(r, 5000&) = 1170000&)
    p = hpPreviously()
    hpCheck("previously: the next one from the top", heroPlayStartMs(p, 2885000&) = 0&)
    hpCheck("trailer: from the top", heroPlayStartMs(hpTrailer(), 40000&) = 0&)
    card = { title: "Dune", subtitle: "Legendary", posterUrl: "http://h/p.jpg" }
    req = heroPlayRequest(r, 1185000&, card, "http://h")
    hpCheck("play request: a hand-off plays as given", req.startIntent = "AUTO" and req.resumeMs = 1185000& and req.isVideo)
    hpCheck("play request: the title", req.itemType = "movie" and req.itemId = "7" and req.title = "Dune")
    req2 = heroPlayRequest(p, 0&, card, "http://h")
    hpCheck("play request: from the top is start over", req2.startIntent = "START_OVER" and req2.itemId = "42")
end sub

sub testGate()
    g = heroGateNew()
    heroGateFocus(g, "movie:7", 0&)
    hpCheck("rest: not yet at 1 s", heroGateWaitMs(g, 1000&) = 500&)
    hpCheck("rest: due at 1.5 s", heroGateWaitMs(g, 1500&) = 0&)
    ' scrolling along a row never starts one
    g = heroGateNew()
    t = 0&
    ok = true
    for each k in ["a", "b", "c", "d", "e"]
        heroGateFocus(g, k, t)
        t = t + 400&
        if heroGateWaitMs(g, t) = 0 then ok = false
    end for
    hpCheck("scrolling a row never starts one", ok)
    hpCheck("the card it stops on does", heroGateWaitMs(g, t + 1100&) = 0&)
    ' a move stops what plays
    g = heroGateNew()
    heroGateFocus(g, "a", 0&)
    heroGateStarted(g)
    hpCheck("running: nothing to arm", heroGateWaitMs(g, 5000&) = -1&)
    heroGateFocus(g, "b", 2000&)
    hpCheck("a focus move stops it", not g.running)
    ' leaving
    heroGateStarted(g)
    heroGateLeave(g)
    hpCheck("leave stops it", not g.running and heroGateWaitMs(g, 99999&) = -1&)
    heroGateBack(g, 20000&)
    hpCheck("back rests again", heroGateWaitMs(g, 20500&) = 1000&)
    ' a row moving
    heroGateStarted(g)
    heroGateMoved(g, 30000&)
    hpCheck("a row moving stops it and rests again", not g.running and heroGateWaitMs(g, 31000&) = 500&)
    ' played out
    heroGateStarted(g)
    heroGateEnded(g)
    hpCheck("played out: not again", heroGateWaitMs(g, 90000&) = -1&)
    heroGateFocus(g, "b", 91000&)
    hpCheck("played out: same card stays done", heroGateWaitMs(g, 95000&) = -1&)
    heroGateFocus(g, "c", 96000&)
    hpCheck("another card rests again", heroGateWaitMs(g, 97500&) = 0&)
    g2 = heroGateNew()
    heroGateFocus(g2, "", 0&)
    hpCheck("a card with no preview never starts", heroGateWaitMs(g2, 9999&) = -1&)
end sub

sub testTarget()
    hpCheck("movie card", heroKey(heroTarget({ detailKind: "movie", detailId: 7 })) = "movie:7")
    hpCheck("show card", heroKey(heroTarget({ detailKind: "show", detailId: 3, previewEpisodeId: 0 })) = "show:3")
    hpCheck("continue episode card previews the episode", heroKey(heroTarget({ detailKind: "show", detailId: 3, previewEpisodeId: 41 })) = "episode:41")
    ' a snapshot read back through ParseJSON on a device: ints come back as floats
    hpCheck("float ids from a snapshot", heroKey(heroTarget({ detailKind: "movie", detailId: 7.0 })) = "movie:7")
    hpCheck("a card with no kind has none", heroTarget({ detailKind: "", detailId: 0, previewYoutubeId: "" }) = invalid)
    hpCheck("invalid card has none", heroTarget(invalid) = invalid)
    hpCheck("preview path", heroPreviewPath(heroTarget({ detailKind: "show", detailId: 3 })) = "/api/player/preview/show/3")
    ' a youtube card previews its video, by its youtube id
    yt = heroTarget({ detailKind: "", detailId: 0, previewYoutubeId: "dQw4w9WgXcQ" })
    hpCheck("youtube card previews its video", heroKey(yt) = "youtube:dQw4w9WgXcQ")
    hpCheck("youtube preview path", heroPreviewPath(yt) = "/api/player/preview/youtube/dQw4w9WgXcQ")
end sub

function hpYtStart() as object
    return heroParsePlan(ParseJSON("{""preview"":{""mode"":""start"",""label"":null,""clip"":{""item_type"":""youtube"",""item_id"":""dQw4w9WgXcQ"",""start"":0.0,""end"":30.0},""trailer"":null,""play"":{""item_type"":""youtube"",""item_id"":""dQw4w9WgXcQ"",""start"":0.0}}}"))
end function

sub testYoutube()
    base = "http://h:8008"
    s = hpYtStart()
    hpCheck("youtube start mode", s.mode = "start" and s.clip.startMs = 0& and s.clip.endMs = 30000&)
    hpCheck("a start mode with no clip is none", heroParsePlan(ParseJSON("{""preview"":{""mode"":""start"",""clip"":null}}")).mode = "none")
    direct = ParseJSON("{""url"":""/api/player/stream/youtube/dQw4w9WgXcQ"",""stream_url"":""/api/player/token-stream/youtube/dQw4w9WgXcQ?ct=t"",""mime"":""video/webm""}")
    src = heroSource(s, base, direct)
    hpCheck("youtube opening plays direct", src <> invalid)
    if src <> invalid
        hpCheck("youtube opening is a preview from 0 to 30 s", src.url = "http://h:8008/api/player/token-stream/youtube/dQw4w9WgXcQ?ct=t&preview=1" and src.startMs = 0& and src.endMs = 30000&)
    end if
    ' av1 / vp9 on a roku that doesn't decode it: playable converts, the preview skips
    conv = ParseJSON("{""stream_url"":""/api/player/token-transcode/youtube/dQw4w9WgXcQ?ct=t"",""transcode"":{""video"":""h264""}}")
    hpCheck("a youtube clip that needs converting keeps the art", heroSource(s, base, conv) = invalid)
    hpCheck("youtube playable path", heroPlayablePath(s.clip, "") = "/api/player/playable/youtube/dQw4w9WgXcQ?q=original")
    ' the opening isn't where they are: Play starts at the top
    hpCheck("youtube start: play from the top", heroPlayStartMs(s, 12000&) = 0&)
    req = heroPlayRequest(s, 0&, { title: "Clip" }, base)
    hpCheck("youtube start: play request starts over", req.itemType = "youtube" and req.itemId = "dQw4w9WgXcQ" and req.startIntent = "START_OVER")
    r = heroParsePlan(ParseJSON("{""preview"":{""mode"":""resume"",""clip"":{""item_type"":""youtube"",""item_id"":""dQw4w9WgXcQ"",""start"":270.0,""end"":300.0},""play"":{""item_type"":""youtube"",""item_id"":""dQw4w9WgXcQ"",""start"":300.0}}}"))
    hpCheck("youtube part way: carries on from the moment shown", heroPlayStartMs(r, 285000&) = 285000&)
end sub

' Continue Watching converts (Dec 16): a clip whose file the roku
' can't play as it is (4K AV1) is converted at 720p there, and only
' there
function hpYtResume() as object
    return heroParsePlan(ParseJSON("{""preview"":{""mode"":""resume"",""label"":null,""clip"":{""item_type"":""youtube"",""item_id"":""dQw4w9WgXcQ"",""start"":270.0,""end"":300.0},""trailer"":null,""play"":{""item_type"":""youtube"",""item_id"":""dQw4w9WgXcQ"",""start"":300.0}}}"))
end function

sub testConvert()
    base = "http://h:8008"
    r = hpYtResume()
    conv = ParseJSON("{""url"":""/api/player/transcode/youtube/dQw4w9WgXcQ?q=original"",""stream_url"":""/api/player/token-transcode/youtube/dQw4w9WgXcQ?q=original&ct=t"",""transcode"":{""video"":""h264""},""token_transcode_hls"":true}")
    at720 = ParseJSON("{""url"":""/api/player/transcode/youtube/dQw4w9WgXcQ?q=720p"",""stream_url"":""/api/player/token-transcode/youtube/dQw4w9WgXcQ?q=720p&containers=mkv&ct=t"",""transcode"":{""video"":""h264""},""token_transcode_hls"":true}")
    ' the first answer converts: the direct rule still says art
    hpCheck("convert: the direct source is still skipped", heroSource(r, base, conv) = invalid)
    hpCheck("convert: continue watching may convert", heroMayConvert(r, "continue"))
    ok = true
    for each row in ["", "recent", "trailers", "lc3", "youtube", "watchlist"]
        if heroMayConvert(r, row) then ok = false
    end for
    hpCheck("convert: no other row may", ok)
    hpCheck("convert: a trailer never converts", not heroMayConvert(hpTrailer(), "continue"))
    hpCheck("convert: the second ask is 720p with caps", heroConvertPlayablePath(r.clip, "&codecs=h264") = "/api/player/playable/youtube/dQw4w9WgXcQ?q=720p&codecs=h264")
    s = heroConvertedSource(r, base, at720)
    hpCheck("convert: a 720p converted clip plays", s <> invalid)
    if s <> invalid
        hpCheck("convert: the converter's HLS, 720p, a preview that ends with the clip", s.url = "http://h:8008/api/player/token-transcode/youtube/dQw4w9WgXcQ/index.m3u8?containers=mkv&ct=t&q=720p&end=300.000&preview=1")
        hpCheck("convert: from the clip's start (the node seeks the VOD playlist)", s.startMs = 270000& and s.endMs = 300000&)
        hpCheck("convert: hls, not a trailer", s.format = "hls" and s.converted and not s.isTrailer)
    end if
    ' Play hands off from the moment shown, at the player's own quality
    hpCheck("convert: play carries on from the moment shown", heroPlayStartMs(r, 285000&) = 285000&)
    req = heroPlayRequest(r, 285000&, { title: "Video" }, base)
    hpCheck("convert: play starts the plain stream, not the 720p preview", req.streamUrl = "http://h:8008/api/player/stream/youtube/dQw4w9WgXcQ" and req.resumeMs = 285000&)
    ' no HLS converter on the server, or no converter address: the art
    noHls = ParseJSON("{""stream_url"":""/api/player/token-transcode/youtube/dQw4w9WgXcQ?q=720p&ct=t"",""transcode"":{}}")
    hpCheck("convert: a server without the HLS converter keeps the art", heroConvertedSource(r, base, noHls) = invalid)
    raw = ParseJSON("{""stream_url"":""/api/player/token-stream/youtube/dQw4w9WgXcQ?ct=t"",""token_transcode_hls"":true}")
    hpCheck("convert: no converter address keeps the art", heroConvertedSource(r, base, raw) = invalid)
    hpCheck("convert: no answer keeps the art", heroConvertedSource(r, base, invalid) = invalid)
    hpCheck("convert: a trailer plan has no converted clip", heroConvertedSource(hpTrailer(), base, at720) = invalid)
    hpCheck("secs", heroSecs(1200005&) = "1200.005" and heroSecs(0&) = "0.000")
end sub

sub main()
    testWhichClip()
    testSource()
    testHandoff()
    testGate()
    testTarget()
    testYoutube()
    testConvert()
    st = hpState()
    print "HERO TESTS: "; st.passed; " passed, "; st.failed; " failed"
end sub
