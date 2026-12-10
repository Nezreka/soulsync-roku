' test_player.brs — desktop-harness tests for the player
' milestone's pure logic (source/player/playerlogic.brs):
' queue building from the screens' playRequest payloads,
' the start-plan rules, holds, shuffle/repeat order rules,
' the save-rule timing/threshold math, presence/progress
' body shapes, the presence session id, stream_url
' resolution, and the EQ model.
'
' The one-retry-on-401 rule itself is PlayerScreen state
' (m.retried, reset per item in startItem()); the suite
' covers the logic pieces it is built from (playable
' parsing + stream_url resolution) and the report says so.
' Session-id STABILITY across player instances is the
' scene field PlayerScreen stores on MainScene; the pure
' shape (same input → same id) is what is tested here.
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
'            ~/workspace/soulsync-roku/source/player/playerlogic.brs \
'            ~/workspace/soulsync-roku/tests/test_player.brs
' All files share one scope; this file's main() is the entry point.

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

sub tpEq(name as string, got as dynamic, want as dynamic)
    ok = false
    if type(got) = type(want)
        ok = (got = want)
    else if tpIsNum(got) and tpIsNum(want)
        ' numeric compare across int/float spellings (brs
        ' is type-strict with = where BrightScript is not)
        ok = (got * 1.0 = want * 1.0)
    end if
    if not ok then print "  got: "; got; " want: "; want
    tpCheck(name, ok)
end sub

function tpIsNum(v as dynamic) as boolean
    t = type(v)
    return t = "Integer" or t = "LongInteger" or t = "Float" or t = "Double"
end function

sub tpHas(name as string, hay as string, needle as string)
    tpCheck(name, instr(1, hay, needle) > 0)
end sub

function tpItem(t as string, id as string) as object
    return pbNormalizePlayable({
        itemType: t, itemId: id, title: "T" + id, subtitle: "",
        artwork: "", streamUrl: "", resumeMs: 0&, durationMs: 3600000&
    })
end function

sub tpTestQueues()
    ' the Music play shape (muPlayRequest): the first
    ' playable at the top level, the rest as `queue`
    req = {
        itemType: "track", itemId: "7", title: "One", subtitle: "A",
        artwork: "", streamUrl: "http://h/s7",
        resumeMs: 0&, durationMs: 200000&, startIntent: "AUTO",
        queue: [
            { itemType: "track", itemId: "8", title: "Two", subtitle: "A", artwork: "", streamUrl: "http://h/s8", resumeMs: 0&, durationMs: 200000& },
            { itemType: "track", itemId: "9", title: "Three", subtitle: "A", artwork: "", streamUrl: "", resumeMs: 0&, durationMs: 200000& }
        ]
    }
    built = pbQueueFromRequest(req)
    tpEq("music queue includes first", built.queue.Count(), 3)
    tpEq("music queue first id", built.first.itemId, "7")
    tpEq("music queue second id", built.queue[1].itemId, "8")
    tpEq("music queue items are audio", built.queue[2].isVideo, false)

    ' a DetailScreen-style single hand (no queue)
    built = pbQueueFromRequest({ itemType: "movie", itemId: "5", title: "M", subtitle: "", artwork: "", streamUrl: "", resumeMs: 0&, durationMs: 5400000&, startIntent: "AUTO" })
    tpEq("single queue count", built.queue.Count(), 1)
    tpEq("movie is video", built.first.isVideo, true)

    ' a UtilityScreen "watch" hand: explicit point, marker intent
    built = pbQueueFromRequest({ itemType: "movie", itemId: "6", title: "W", subtitle: "", artwork: "", streamUrl: "http://h/w", resumeMs: 5000&, durationMs: 5400000&, startIntent: "watch" })
    tpEq("watch intent reads AUTO", built.first.startIntent, "AUTO")
    tpEq("watch keeps its point", built.first.resumeMs, 5000&)

    ' a Guide live hand
    built = pbQueueFromRequest({ itemType: "live_tv", itemId: "ch1", title: "L", subtitle: "", artwork: "", streamUrl: "http://h/live.m3u8", resumeMs: 0&, durationMs: 0&, startIntent: "AUTO", isLiveGuide: true, channelId: "ch1", channelName: "Chan", channelNumber: 3 })
    tpEq("live is video", built.first.isVideo, true)
    tpEq("live channel number", built.first.channelNumber, 3)
    tpEq("live heartbeat path", pbLiveHeartbeatPath(built.first.channelId), "/api/live/heartbeat/ch1")
    tpEq("live leave path", pbLiveLeavePath(built.first.channelId), "/api/live/leave/ch1")

    ' normalization defaults
    bare = pbNormalizePlayable({ itemType: "movie", itemId: "1" })
    tpEq("bare channel number none", bare.channelNumber, -1)
    tpEq("bare part empty", bare.part, "")
    tpEq("bare intent AUTO", bare.startIntent, "AUTO")
end sub

sub tpTestStartModes()
    track = tpItem("track", "7")
    tpEq("track starts given", pbStartMode(track), "given")
    book = tpItem("audiobook", "4")
    tpEq("book fetches", pbStartMode(book), "fetch")
    book.resumeMs = 5000&
    tpEq("book explicit point given", pbStartMode(book), "given")
    book.startIntent = "RESUME"
    tpEq("book resume own", pbStartMode(book), "own")
    movie = tpItem("movie", "5")
    movie.startIntent = "START_OVER"
    tpEq("movie start over own", pbStartMode(movie), "own")
    party = tpItem("movie", "5")
    party.partyId = "p1"
    tpEq("party given", pbStartMode(party), "given")
    live = tpItem("live_tv", "ch1")
    tpEq("live given", pbStartMode(live), "given")
    trailer = tpItem("trailer", "5")
    tpEq("trailer given", pbStartMode(trailer), "given")
    pod = tpItem("podcast_episode", "9")
    tpEq("podcast fetches", pbStartMode(pod), "fetch")
end sub

sub tpTestPlan()
    ' party / live: as given, no chip/ask/hold
    plan = pbPlan("AUTO", 7000&, false, true)
    tpEq("party plan as given", plan.startMs, 7000&)
    tpEq("party plan no ask", plan.ask, false)
    ' START_OVER: hold the capped point
    plan = pbPlan("START_OVER", 300000&, false, false)
    tpEq("start over starts at 0", plan.startMs, 0&)
    tpEq("start over hold caps", plan.holdUntilMs, 120000&)
    plan = pbPlan("START_OVER", 60000&, false, false)
    tpEq("start over hold under cap", plan.holdUntilMs, 60000&)
    ' RESUME (through resumePointMs: <= 15 s is fresh)
    plan = pbPlan("RESUME", 45000&, false, false)
    tpEq("resume at point", plan.startMs, 45000&)
    plan = pbPlan("RESUME", 10000&, false, false)
    tpEq("resume under floor is fresh", plan.startMs, 0&)
    ' AUTO with ask on / off
    plan = pbPlan("AUTO", 45000&, true, false)
    tpEq("auto ask", plan.ask, true)
    tpEq("auto ask at point", plan.startMs, 45000&)
    plan = pbPlan("AUTO", 45000&, false, false)
    tpEq("auto no ask", plan.ask, false)
    tpEq("auto chip from point", plan.chipFromMs, 45000&)
    plan = pbPlan("AUTO", 20000&, false, false)
    tpEq("auto no chip under 30s", plan.chipFromMs, 0&)
    tpEq("auto starts at point", plan.startMs, 20000&)
    plan = pbPlan("AUTO", 0&, true, false)
    tpEq("auto fresh no ask", plan.ask, false)
    ' chip rules
    tpEq("chip label", pbChipLabel(45000&), "Resumed at 0:45")
    tpCheck("chip live at point", pbChipLive(45000&, 45000&))
    tpCheck("chip live a bit before", pbChipLive(45000&, 43500&))
    tpCheck("chip dead at +8s", not pbChipLive(45000&, 53000&))
    tpCheck("chip live just inside", pbChipLive(45000&, 52999&))
    tpCheck("chip dead under 30s point", not pbChipLive(20000&, 21000&))
    tpEq("hold until zero", pbHoldUntilMs(0&), 0&)
    ' the saved-point fetch parse
    tpEq("saved from progress", pbSavedFromProgress({ progress: { position_seconds: 45.5, finished: false } }), 45500&)
    tpEq("saved finished is fresh", pbSavedFromProgress({ progress: { position_seconds: 45.5, finished: true } }), 0&)
    tpEq("saved no row is fresh", pbSavedFromProgress({}), 0&)
    tpEq("saved early is fresh", pbSavedFromProgress({ progress: { position_seconds: 10.0, finished: false } }), 0&)
end sub

sub tpTestHolds()
    holds = {}
    item = tpItem("movie", "5")
    key = pbHoldKey(item)
    tpEq("hold key", key, "movie:5")
    pbHoldSet(holds, key, 40000&)
    tpCheck("hold blocks low save", not pbHoldAllows(holds, key, 30000&, false))
    tpCheck("hold survives blocked save", holds.DoesExist(key))
    tpCheck("hold allows past mark", pbHoldAllows(holds, key, 45000&, false))
    tpCheck("hold cleared at mark", not holds.DoesExist(key))
    pbHoldSet(holds, key, 40000&)
    tpCheck("hold allows finished", pbHoldAllows(holds, key, 30000&, true))
    tpCheck("no hold allows", pbHoldAllows(holds, "movie:6", 1&, false))
    pbHoldSet(holds, key, 40000&)
    pbHoldClear(holds, key)
    tpCheck("cleared hold allows", pbHoldAllows(holds, key, 30000&, false))
    ' the save gate: trailers never, holds apply
    tpCheck("save gate trailer", not pbSaveAllowed(holds, tpItem("trailer", "5"), 999999&, true))
    tpCheck("save gate plain", pbSaveAllowed(holds, item, 30000&, false))
end sub

sub tpTestOrder()
    order = pbShuffledOrder(5, 0, 12345)
    tpEq("shuffle keeps current first", order[0], 0)
    seen = {}
    okAll = true
    for each i in order
        if seen.DoesExist(iplIntStr(i)) then okAll = false
        seen[iplIntStr(i)] = true
    end for
    tpCheck("shuffle is a permutation", okAll and order.Count() = 5)
    order2 = pbShuffledOrder(5, 0, 12345)
    same = true
    for i = 0 to 4
        if order[i] <> order2[i] then same = false
    end for
    tpCheck("shuffle deterministic per seed", same)
    order3 = pbShuffledOrder(5, 2, 999)
    tpEq("shuffle keeps picked first", order3[0], 2)
    nat = pbNaturalOrder(3)
    tpCheck("natural order", nat[0] = 0 and nat[1] = 1 and nat[2] = 2)
    tpEq("repeat cycle", pbRepeatCycle(pbRepeatCycle(pbRepeatCycle("off"))), "off")
    tpEq("auto mid", pbAutoAdvancePos(0, 3, "off"), 1)
    tpEq("auto last off", pbAutoAdvancePos(2, 3, "off"), -1)
    tpEq("auto last all wraps", pbAutoAdvancePos(2, 3, "all"), 0)
    tpEq("auto one stays", pbAutoAdvancePos(1, 3, "one"), 1)
    tpEq("manual one advances", pbManualNextPos(1, 3, "one"), 2)
    tpEq("manual one last stops", pbManualNextPos(2, 3, "one"), -1)
    tpEq("manual all wraps", pbManualNextPos(2, 3, "all"), 0)
    tpEq("audio prev restarts late", pbAudioPrevAction(5001&, 2), "restart")
    tpEq("audio prev goes back early", pbAudioPrevAction(3000&, 2), "prev")
    tpEq("audio prev first restarts", pbAudioPrevAction(100&, 0), "restart")
    tpCheck("restart instead past 5s", pbRestartsInstead(5001&))
    tpCheck("previous under 5s", not pbRestartsInstead(5000&))
end sub

sub tpTestSaves()
    movie = tpItem("movie", "5")
    tpCheck("video save due at 30s", pbVideoSaveDue(movie, true, false, 20000&, 0&, 31000&))
    tpCheck("video save not due at 20s", not pbVideoSaveDue(movie, true, false, 20000&, 0&, 20000&))
    tpCheck("video pause save", pbVideoSaveDue(movie, false, true, 20000&, 0&, 99000&))
    tpCheck("video pause save needs 10s in", not pbVideoSaveDue(movie, false, true, 5000&, 0&, 99000&))
    trailer = tpItem("trailer", "5")
    tpCheck("trailer never saves", not pbVideoSaveDue(trailer, true, false, 20000&, 0&, 99000&))
    guide = tpItem("movie", "5")
    guide.isLiveGuide = true
    tpCheck("guide never saves progress", not pbVideoSaveDue(guide, true, false, 20000&, 0&, 99000&))

    pod = tpItem("podcast_episode", "9")
    tpCheck("audio save due at 15s", pbAudioSaveDue(pod, true, false, 100&, 0&, 16000&))
    tpCheck("audio pause save", pbAudioSaveDue(pod, false, true, 100&, 0&, 99000&))
    tpCheck("audio pause save needs position", not pbAudioSaveDue(pod, false, true, 0&, 0&, 99000&))
    track = tpItem("track", "3")
    tpCheck("tracks never save", not pbAudioSaveDue(track, true, false, 100&, 0&, 99000&))

    tpCheck("credits at 92", pbReachedCredits(920000&, 1000000&))
    tpCheck("no credits at 91.9", not pbReachedCredits(919000&, 1000000&))
    tpCheck("audio finished at 95", pbAudioFinished(950&, 1000&))
    tpCheck("audio not finished at 94", not pbAudioFinished(940&, 1000&))
    tpCheck("mid-play watched movie", pbMarksWatchedMidPlay(movie, 950000&, 1000000&))
    tpCheck("mid-play watched not before", not pbMarksWatchedMidPlay(movie, 500000&, 1000000&))
    tpCheck("mid-play watched guide movie", pbMarksWatchedMidPlay(guide, 950000&, 1000000&))
    guideEp = tpItem("episode", "43")
    guideEp.isLiveGuide = true
    tpCheck("mid-play watched not guide episode", not pbMarksWatchedMidPlay(guideEp, 950000&, 1000000&))
    tpCheck("mid-play watched not audio", not pbMarksWatchedMidPlay(pod, 990000&, 1000000&))

    cs = pbCloseSave(movie, 500000&, 1000000&)
    tpCheck("close mid saves", cs.save and not cs.finished and not cs.markWatched)
    cs = pbCloseSave(movie, 950000&, 1000000&)
    tpCheck("close at credits", cs.save and cs.finished and cs.markWatched)
    cs = pbCloseSave(guide, 950000&, 1000000&)
    tpCheck("close guide marks only", not cs.save and cs.markWatched)
    cs = pbCloseSave(trailer, 950000&, 1000000&)
    tpCheck("close trailer nothing", not cs.save and not cs.markWatched)
    ' the end-of-play hand-off save (playNextVideo's outgoing
    ' item) rides this same decision: at the end it finishes
    ep = tpItem("episode", "43")
    cs = pbCloseSave(ep, 1000000&, 1000000&)
    tpCheck("close episode at exact end finishes", cs.save and cs.finished and cs.markWatched)
    cs = pbCloseSave(ep, 500000&, 1000000&)
    tpCheck("close episode mid saves plain", cs.save and not cs.finished and not cs.markWatched)
    cs = pbCloseSave(tpItem("youtube", "7"), 950000&, 1000000&)
    tpCheck("close youtube at credits", cs.save and cs.finished and cs.markWatched)
    cs = pbCloseSave(tpItem("track", "3"), 950000&, 1000000&)
    tpCheck("close track saves not watched", cs.save and cs.finished and not cs.markWatched)
end sub

sub tpTestBodies()
    item = tpItem("episode", "42")
    item.title = "The Episode"
    item.parentId = "9"
    body = pbProgressBody(item, 12500&, 1800000&, false, "http://h:8008")
    tpHas("progress type", body, """item_type"":""episode""")
    tpHas("progress seconds decimal", body, """position_seconds"":12.5")
    tpHas("progress duration", body, """duration_seconds"":1800")
    tpHas("progress href", body, """href"":""/player/tv/9""")
    tpCheck("progress no parent for episode", instr(1, body, "parent_id") = 0)
    body = pbProgressBody(item, 12000&, 0&, true, "http://h:8008")
    tpHas("progress whole seconds", body, """position_seconds"":12,")
    tpCheck("progress omits zero duration", instr(1, body, "duration_seconds") = 0)
    tpHas("progress finished", body, """finished"":true")
    yt = tpItem("youtube", "7")
    yt.parentId = "chan1"
    body = pbProgressBody(yt, 1000&, 60000&, false, "http://h:8008")
    tpHas("youtube parent sent", body, """parent_id"":""chan1""")
    tpHas("youtube href", body, """href"":""/player/youtube/chan1?video=7""")
    enc = tpItem("youtube", "a/b")
    enc.parentId = "my chan"
    tpEq("youtube href encodes both parts", pbProgressHref(enc), "/player/youtube/my%20chan?video=a%2Fb")
    tpEq("parent id youtube", pbProgressParentId(yt), "chan1")
    tpEq("parent id episode", pbProgressParentId(item), "")
    tpEq("href episode parent", pbProgressHref(item), "/player/tv/9")
    noParent = tpItem("episode", "43")
    tpEq("href episode no parent", pbProgressHref(noParent), "/player/tv")
    tpEq("href movie", pbProgressHref(tpItem("movie", "5")), "/player/movies/5")
    tpEq("href audiobook", pbProgressHref(tpItem("audiobook", "4")), "/player/audiobooks/4")
    tpEq("href podcast", pbProgressHref(tpItem("podcast_episode", "9")), "/player/podcasts")

    pres = pbPresenceBody("roku-abc123", item, 30000&, 1800000&, false, "http://h:8008")
    tpHas("presence session", pres, """session"":""roku-abc123""")
    tpHas("presence position", pres, """position"":30")
    tpHas("presence playing", pres, """playing"":true")
    tpHas("presence live false", pres, """live"":false")
    tpHas("presence no channel", pres, """meta""")
    tpCheck("presence no channel block", instr(1, pres, """channel""") = 0)
    pres = pbPresenceBody("roku-abc123", item, 30000&, 1800000&, true, "http://h:8008")
    tpHas("presence paused", pres, """playing"":false")
    live = tpItem("live_tv", "ch1")
    live.isLiveGuide = true
    live.channelId = "ch1"
    live.channelName = "Chan"
    live.channelNumber = 3
    pres = pbPresenceBody("roku-abc123", live, 0&, 0&, false, "http://h:8008")
    tpHas("presence live true", pres, """live"":true")
    tpHas("presence channel", pres, """channel"":{""id"":""ch1""")
    tpHas("presence channel number", pres, """number"":3")
    tpEq("clear presence path", pbClearPresencePath("roku-abc123"), "/api/player/presence?session=roku-abc123")
    tpEq("session id shape", pbPresenceSessionId("12345678-9abc-def0-1234-56789abcdef0"), "roku-12345678-9ab")
    tpEq("session id stable", pbPresenceSessionId("12345678-9abc-def0-1234-56789abcdef0"), pbPresenceSessionId("12345678-9abc-def0-1234-56789abcdef0"))
    tpEq("seconds text whole", pbSecondsText(12000&), "12")
    tpEq("seconds text half", pbSecondsText(12500&), "12.5")
    tpEq("seconds text sub", pbSecondsText(999&), "0.999")
    tpEq("progress path", pbProgressPath(item), "/api/player/progress?item_type=episode&item_id=42")
end sub

sub tpTestStream()
    item = tpItem("movie", "5")
    tpEq("playable path plain", pbPlayablePath(item), "/api/player/playable/movie/5?q=original")
    item.part = "11"
    tpEq("playable path part", pbPlayablePath(item), "/api/player/playable/movie/5?q=original&part=11")
    parsed = pbParsePlayable({
        url: "/api/player/stream/movie/5",
        stream_url: "/api/player/token-stream/movie/5?part=11&ct=tok",
        transcode: { url: "/api/player/stream/movie/5?convert=1" },
        duration: 100.0, file_id: 3
    })
    tpCheck("playable has", parsed.has)
    tpEq("playable stream url kept raw", parsed.streamUrl, "/api/player/token-stream/movie/5?part=11&ct=tok")
    tpCheck("playable transcode flagged", parsed.needsTranscode)
    tpEq("playable duration", parsed.durationMs, 100000&)
    tpEq("resolve stream url", pbResolveStreamUrl("http://h:8008", parsed.streamUrl), "http://h:8008/api/player/token-stream/movie/5?part=11&ct=tok")
    tpEq("resolve absolute stands", pbResolveStreamUrl("http://h:8008", "http://cdn/x"), "http://cdn/x")
    tpEq("resolve empty stays empty", pbResolveStreamUrl("http://h:8008", ""), "")
    tpEq("absolutize url fallback", pbAbsolutize("http://h:8008", parsed.url), "http://h:8008/api/player/stream/movie/5")
    ' the playable contract's address rule: the plain server
    ' stream (hmStreamUrl's shape) never reaches the node;
    ' direct addresses (the podcast audio proxy) do
    tpCheck("header stream recognized", pbIsHeaderStreamUrl("http://h:8008", "http://h:8008/api/player/stream/track/7"))
    tpCheck("audio proxy is direct", not pbIsHeaderStreamUrl("http://h:8008", "http://h:8008/api/podcasts/audio-proxy?url=http%3A%2F%2Fx"))
    tpCheck("other host stream not header", not pbIsHeaderStreamUrl("http://h:8008", "http://other/api/player/stream/track/7"))
    tpCheck("empty url not header", not pbIsHeaderStreamUrl("http://h:8008", ""))
    tpCheck("hls plain", pbIsHlsUrl("http://h/live/stream.m3u8"))
    tpCheck("hls with query", pbIsHlsUrl("http://h/live/stream.m3u8?tok=1"))
    tpCheck("hls upper case", pbIsHlsUrl("http://h/live/STREAM.M3U8"))
    tpCheck("not hls mp4", not pbIsHlsUrl("http://h/x.mp4"))
    tpCheck("not hls query trick", not pbIsHlsUrl("http://h/x.mp4?f=.m3u8"))
    parsed2 = pbParsePlayable(invalid)
    tpCheck("playable invalid has not", not parsed2.has)
    ' artwork relativizing
    tpEq("artwork same host relativized", pbRelativeArtwork("http://h:8008/api/x.jpg", "http://h:8008"), "/api/x.jpg")
    tpEq("artwork cross host kept", pbRelativeArtwork("http://other/x.jpg", "http://h:8008"), "http://other/x.jpg")
    tpEq("artwork file dropped", pbRelativeArtwork("file:///x.jpg", "http://h:8008"), "")
    tpEq("artwork relative kept", pbRelativeArtwork("/api/x.jpg", "http://h:8008"), "/api/x.jpg")
end sub

sub tpTestUpNext()
    entries = pbParseUpNext({
        items: [
            { itemType: "episode", itemId: "43", title: "Next", duration_s: 1500.0 },
            { itemType: "episode", itemId: "44", title: "", duration_s: 1400.0 }
        ]
    })
    tpEq("up next count", entries.Count(), 2)
    tpEq("up next duration", entries[0].durationMs, 1500000&)
    tpEq("up next blank title", entries[1].title, "Untitled")
    tpCheck("up next entries video", entries[0].isVideo)
    item = tpItem("episode", "42")
    tpCheck("follows lone episode", pbFollowsUpNext(item, 0))
    tpCheck("no follow with queue", not pbFollowsUpNext(item, 1))
    tpCheck("no follow for show", not pbFollowsUpNext(tpItem("show", "9"), 0))
    guide = tpItem("movie", "5")
    guide.isLiveGuide = true
    tpCheck("no follow for guide", not pbFollowsUpNext(guide, 0))
    tpEq("up next path", pbUpNextPath(item), "/api/player/up-next/episode/42?limit=20")
    card = pbUpNextCard(580000&, 600000&, false, true, true, false)
    tpCheck("card shows in last 25s", card.show)
    tpEq("card seconds left", card.secondsLeft, 20)
    card = pbUpNextCard(500000&, 600000&, false, true, true, false)
    tpCheck("card hidden early", not card.show)
    card = pbUpNextCard(580000&, 600000&, false, true, false, false)
    tpCheck("card shows waiting", card.show and card.secondsLeft = -1)
    card = pbUpNextCard(600000&, 600000&, true, true, false, false)
    tpCheck("card shows at end without autoplay", card.show)
    card = pbUpNextCard(600000&, 600000&, true, true, true, false)
    tpCheck("card hidden at end with autoplay", not card.show)
    card = pbUpNextCard(580000&, 600000&, false, false, true, false)
    tpCheck("card hidden without next", not card.show)
    tpCheck("plays on autoplay", pbPlaysOn(true, false, true))
    tpCheck("plays on without next", pbPlaysOn(false, false, false))
    tpCheck("stops without autoplay", not pbPlaysOn(false, false, true))
    tpCheck("still watching at threshold", pbAsksStillWatching(3, 3))
    tpCheck("still watching under", not pbAsksStillWatching(2, 3))
    tpCheck("still watching never at 0", not pbAsksStillWatching(9, 0))
end sub

sub tpTestPrevious()
    detail = vdParseShowDetail({
        id: 9, title: "Show",
        seasons: [
            { season_number: 1, episodes: [
                { id: 101, episode_number: 1, owned: true, title: "One" },
                { id: 102, episode_number: 2, owned: true, title: "Two" },
                { id: 103, episode_number: 3, owned: false, title: "Three" }
            ] },
            { season_number: 2, episodes: [
                { id: 201, episode_number: 1, owned: true, title: "S2 One" }
            ] }
        ]
    })
    tpCheck("show detail parsed", detail <> invalid)
    owned = pbOwnedEpisodes(detail)
    tpEq("owned count skips unowned", owned.Count(), 3)
    prev = pbEpisodeBefore(owned, 1, 3)
    tpCheck("previous owned before", prev <> invalid and prev.id = 102)
    prev = pbEpisodeBefore(owned, 2, 1)
    tpCheck("previous across seasons", prev <> invalid and prev.id = 102)
    prev = pbEpisodeBefore(owned, 1, 1)
    tpCheck("no previous at start", prev = invalid)
    item = tpItem("episode", "103")
    hist = pbPushHistory([], tpItem("movie", "1"))
    tpEq("history keeps video", hist.Count(), 1)
    hist = pbPushHistory(hist, tpItem("movie", "1"))
    tpEq("history replaces same item", hist.Count(), 1)
    hist = pbPushHistory(hist, guideItem())
    tpEq("history skips guide", hist.Count(), 1)
    tpCheck("has previous from history", pbHasPrevious(item, hist))
    tpCheck("episode has previous bare", pbHasPrevious(item, []))
    tpCheck("movie no previous bare", not pbHasPrevious(tpItem("movie", "1"), []))
    tpCheck("guide no previous", not pbHasPrevious(guideItem(), hist))
end sub

function guideItem() as object
    g = tpItem("movie", "5")
    g.isLiveGuide = true
    return g
end function

sub tpTestEq()
    rock = pbEqPreset("rock")
    tpEq("rock gains", rock.gains[0], 4.0)
    tpEq("preset count", pbEqPresets().Count(), 12)
    tpCheck("unknown preset invalid", pbEqPreset("nope") = invalid)
    parsed = pbEqParseCustom("1.5,-2,0,0,13")
    tpEq("custom parse clamps", parsed[4], 12.0)
    tpEq("custom parse keeps values", parsed[0], 1.5)
    junk = pbEqParseCustom("1.5,-2,abc,0,13")
    tpEq("custom parse junk flat", junk[2], 0.0)
    short = pbEqParseCustom("1,2,3")
    tpEq("custom wrong count flat", short[0], 0.0)
    ' Android drops unparseable tokens BEFORE the count:
    ' six tokens with one junk is a readable five
    dropped = pbEqParseCustom("1,2,junk,4,5,6")
    tpEq("custom parse drops junk first", dropped[4], 6.0)
    tpEq("custom parse drops junk keeps order", dropped[2], 4.0)
    dropped = pbEqParseCustom("1,2,3,4,5,junk")
    tpEq("custom parse trailing junk dropped", dropped[4], 5.0)
    dropped = pbEqParseCustom("1,2,junk,4,5")
    tpEq("custom parse four kept is flat", dropped[0], 0.0)
    tpEq("custom format", pbEqFormatCustom([3.25, 0.0, -0.5, 12.0, 1.0]), "3.5,0.0,-0.5,12.0,1.0")
    ' Kotlin roundToInt: halves toward +infinity
    tpEq("custom format negative half", pbEqFormatCustom([-2.25, 0.0, 0.0, 0.0, 0.0]), "-2.0,0.0,0.0,0.0,0.0")
    tpEq("custom format -1.25 to -1.0", pbEqFormatCustom([-1.25, 0.0, 0.0, 0.0, 0.0]), "-1.0,0.0,0.0,0.0,0.0")
    tpEq("custom format -0.25 to 0.0", pbEqFormatCustom([-0.25, 0.0, 0.0, 0.0, 0.0]), "0.0,0.0,0.0,0.0,0.0")
    tpEq("custom format 2.25 to 2.5", pbEqFormatCustom([2.25, 0.0, 0.0, 0.0, 0.0]), "2.5,0.0,0.0,0.0,0.0")
    tpEq("label off", pbEqLabel({ eq_enabled: false, eq_preset: "rock", eq_custom: "" }), "EQ")
    tpEq("label preset", pbEqLabel({ eq_enabled: true, eq_preset: "rock", eq_custom: "" }), "EQ · Rock")
    tpEq("label bass boost", pbEqLabel({ eq_enabled: true, eq_preset: "bass", eq_custom: "" }), "EQ · Bass boost")
    tpEq("label custom", pbEqLabel({ eq_enabled: true, eq_preset: "custom", eq_custom: "0,0,0,0,0" }), "EQ · Custom")
    gains = pbEqGainsFor("custom", "1,2,3,4,5")
    tpEq("gains for custom", gains[3], 4.0)
    gains = pbEqGainsFor("bass", "")
    tpEq("gains for preset", gains[0], 6.0)
    gains = pbEqGainsFor("nope", "")
    tpEq("gains unknown is flat", gains[0], 0.0)
    tpEq("band labels", pbEqBandLabels()[2], "910")
    tpEq("band label 3.6k", pbEqBandLabels()[3], "3.6k")
end sub

sub main()
    print "== queues =="
    tpTestQueues()
    print "== start modes =="
    tpTestStartModes()
    print "== start plan =="
    tpTestPlan()
    print "== holds =="
    tpTestHolds()
    print "== order rules =="
    tpTestOrder()
    print "== save rules =="
    tpTestSaves()
    print "== bodies =="
    tpTestBodies()
    print "== stream resolution =="
    tpTestStream()
    print "== up next =="
    tpTestUpNext()
    print "== previous =="
    tpTestPrevious()
    print "== equalizer =="
    tpTestEq()
    st = tpState()
    print "PLAYER: "; st.passed; " passed, "; st.failed; " failed"
end sub
