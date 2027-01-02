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
' The same goes for the stream contract's screen state
' (transcode seeking, the fallback switch, the long-pause
' re-ask): the suite pins the pure pieces (caps shaping,
' /start URL building + answer parsing, the position map,
' the error decision, the re-ask age rule, the ct=
' scrub) the screen's flow is built from. The alignment
' pass adds pins for the pieces its screen flows are
' built from the same way: the 4K sheet (the default
' pick rule, the button shaping, the get_copy body), the
' server track list's shaping for a conversion's sheet,
' the external-mode parse, the mime -> StreamFormat
' table, the dec_h probe rule inside caps shaping, and
' the conversion duration estimate.
' Session-id STABILITY across player instances is the
' scene field PlayerScreen stores on MainScene; the pure
' shape (same input → same id) is what is tested here.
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
'            ~/workspace/soulsync-roku/source/player/playerlogic.brs \
'            ~/workspace/soulsync-roku/source/player/spotlogic.brs \
'            ~/workspace/soulsync-roku/source/player/subslogic.brs \
'            ~/workspace/soulsync-roku/source/player/minilogic.brs \
'            ~/workspace/soulsync-roku/source/player/volumelogic.brs \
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
    mixed = pbNormalizePlayable({ itemType: "track", itemId: "1", title: "a", subtitle: "b", mixKey: "daily_mix_1" })
    tpCheck("a play says which mix it came from", instr(1, pbLogPlayBody(mixed, 1000&), """context"":{""type"":""mix"",""id"":""daily_mix_1""}") > 0)
    mixed.playlistId = "4"
    tpCheck("or which playlist", instr(1, pbLogPlayBody(mixed, 1000&), """context"":{""type"":""playlist"",""id"":4}") > 0)
    tpCheck("or nothing", instr(1, pbLogPlayBody(pbNormalizePlayable({ itemType: "track", itemId: "1" }), 1000&), "context") = 0)
    tpCheck("a song a radio picked stays marked", pbQueueFromRequest({ itemType: "track", itemId: "1", radio: true, queue: [{ itemType: "track", itemId: "2", radio: true }] }).queue[1].radio)
    plain = pbNormalizePlayable({ itemType: "track", itemId: "1" })
    tpCheck("a plain one isn't", not plain.radio and not plain.similar)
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

    ' the page under the player reads the title again as it closes
    tpCheck("close waits for its last calls to go out", not pbCloseReady(1000&, 1400&, true, 2200&))
    tpCheck("close waits for the watched mark", not pbCloseReady(1500&, 1400&, false, 2200&))
    tpCheck("the mark is in: it closes", pbCloseReady(1500&, 1400&, true, 2200&))
    tpCheck("a server that never answers doesn't hold it", pbCloseReady(2200&, 1400&, false, 2200&))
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
    tpEq("playable path plain", pbPlayablePath(item, ""), "/api/player/playable/movie/5?q=auto&pick=1")
    item.part = "11"
    tpEq("playable path part", pbPlayablePath(item, ""), "/api/player/playable/movie/5?q=auto&part=11&pick=1")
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
    tpCheck("an episode asks who it is", pbNeedsSignIn("http://h:8008", "http://h:8008/api/podcasts/audio-proxy?url=http%3A%2F%2Fx"))
    tpCheck("a signed film doesn't", not pbNeedsSignIn("http://h:8008", "http://h:8008/api/player/token-stream/movie/7?ct=a"))
    tpCheck("someone else's server never", not pbNeedsSignIn("http://h:8008", "http://other/api/podcasts/audio-proxy?url=x"))
    tpCheck("no address, no sign in", not pbNeedsSignIn("http://h:8008", ""))
    conv = "http://h/api/player/token-transcode/movie/5/index.m3u8?ct=x"
    tpCheck("a converted film starts at its spot", pbStartsAtSpot(conv, "direct", false, 216000&))
    tpCheck("from the beginning there is no spot", not pbStartsAtSpot(conv, "direct", false, 0&))
    tpCheck("a file seeks as it did", not pbStartsAtSpot("http://h/api/player/stream/movie/5", "direct", false, 216000&))
    tpCheck("another volume of a file starts there", pbStartsAtSpot("http://h/api/player/stream/movie/5", "direct", true, 216000&))
    tpCheck("a live conversion has its own start", not pbStartsAtSpot("http://h/api/player/token-transcode/movie/5", "transcode", true, 216000&))
    tpCheck("another server's hls seeks as it did", not pbStartsAtSpot("http://h/live/stream.m3u8", "direct", false, 216000&))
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
    tpEq("a phone's own picture dropped", pbRelativeArtwork("content://media/1", "http://h:8008"), "")
    tpEq("an address inside an address stays", rkElsewhere("/api/image?url=https://x/y.jpg"), false)
    tpEq("artwork relative kept", pbRelativeArtwork("/api/x.jpg", "http://h:8008"), "/api/x.jpg")
end sub

sub tpTestContract()
    ' capabilities from device readings (pbCapsFromDevice):
    ' a typical 4K Roku TV — 2160p output, HEVC + AV1 +
    ' Main10 decode, no VP9 probe answer
    caps = pbCapsFromDevice({ videoMode: "2160p60", displayW: 3840, displayH: 2160, displayType: "4K/UHD", canH264: true, canHevc: true, canAv1: true, canVp9: false, canHevcMain10: true })
    tpEq("caps 4k max h", caps.maxH, 2160)
    tpEq("caps 4k dec h", caps.decH, 2160)
    tpEq("caps 4k codecs", caps.codecs, "h264,hevc,av1")
    tpCheck("caps 4k hdr", caps.hdr)
    tpEq("caps 4k query", pbCapsQuery(caps), "&max_h=2160&dec_h=2160&codecs=h264%2Chevc%2Cav1&hdr=1&containers=mp4%2Cmov%2Cts&acodecs=aac%2Cmp3")
    ' dolby vision: said only with a dv panel and a dv decode
    caps = pbCapsFromDevice({ videoMode: "2160p60", displayType: "4K/UHD", canH264: true, canHevc: true, canHevcMain10: true, displayDv: true, canDv: true })
    tpEq("caps dv both", caps.codecs, "h264,hevc,dv")
    caps = pbCapsFromDevice({ videoMode: "2160p60", displayType: "4K/UHD", canH264: true, canHevc: true, canHevcMain10: true, displayDv: true, canDv: false })
    tpEq("caps dv panel only", caps.codecs, "h264,hevc")
    caps = pbCapsFromDevice({ videoMode: "2160p60", displayType: "4K/UHD", canH264: true, canHevc: true, canHevcMain10: true, displayDv: false, canDv: true })
    tpEq("caps dv decode only", caps.codecs, "h264,hevc")
    ' a 1080p set: mode and class agree, no Main10
    caps = pbCapsFromDevice({ videoMode: "1080p60", displayW: 1920, displayH: 1080, displayType: "HDTV", canH264: true, canHevc: true, canAv1: false, canVp9: true, canHevcMain10: false })
    tpEq("caps 1080 max h", caps.maxH, 1080)
    tpEq("caps 1080 dec h", caps.decH, 1080)
    tpEq("caps 1080 codecs", caps.codecs, "h264,hevc,vp9")
    tpCheck("caps 1080 no hdr", not caps.hdr)
    ' a 4K device with its output set to 1080p: the screen
    ' is 1080 but the probes (level 5.1) support 2160, so
    ' the class may raise dec_h to the probe ceiling
    caps = pbCapsFromDevice({ videoMode: "1080p60", displayW: 1920, displayH: 1080, displayType: "4K/UHD", canH264: true, canHevc: false, canAv1: false, canVp9: false, canHevcMain10: false })
    tpEq("caps downscaled max h", caps.maxH, 1080)
    tpEq("caps downscaled dec h", caps.decH, 2160)
    ' decoders that stop at 1080 lines (level 4.x) don't let
    ' the panel's class promise more
    caps = pbCapsFromDevice({ videoMode: "1080p60", displayW: 1920, displayH: 1080, displayType: "4K/UHD", canH264: true, canHevc: true, canAv1: false, canVp9: false, canHevcMain10: true, decodesH: 1080 })
    tpEq("caps hd decoders dec h", caps.decH, 1080)
    tpEq("caps hd decoders codecs", caps.codecs, "h264,hevc")
    caps = pbCapsFromDevice({ videoMode: "1080p60", displayW: 1920, displayH: 1080, displayType: "4K/UHD", canH264: true, canHevc: true, canAv1: false, canVp9: false, canHevcMain10: true, decodesH: 2160 })
    tpEq("caps uhd decoders dec h", caps.decH, 2160)
    ' an 8K-class panel with 1080p output and answering
    ' probes: the class term (4320) is capped at what the
    ' probes support (2160) — the class never raises dec_h
    ' above the probe ceiling
    caps = pbCapsFromDevice({ videoMode: "1080p60", displayW: 1920, displayH: 1080, displayType: "8K/UHD", canH264: true, canHevc: false, canAv1: false, canVp9: false, canHevcMain10: false })
    tpEq("caps 8k class capped dec h", caps.decH, 2160)
    ' no probe answered at all on a 4K-class set: the
    ' class term applies uncapped, the last evidence
    ' standing
    caps = pbCapsFromDevice({ videoMode: "1080p60", displayW: 1920, displayH: 1080, displayType: "4K/UHD", canH264: false, canHevc: false, canAv1: false, canVp9: false, canHevcMain10: false })
    tpEq("caps no probes class fills dec h", caps.decH, 2160)
    tpEq("caps hevc implied by main10", pbCapsFromDevice({ videoMode: "2160p60", displayW: 3840, displayH: 2160, displayType: "4K/UHD", canH264: true, canHevc: false, canAv1: false, canVp9: false, canHevcMain10: true }).codecs, "h264,hevc")
    ' nothing readable: heights omitted, h264 stands
    caps = pbCapsFromDevice({ videoMode: "", displayW: 0, displayH: 0, displayType: "", canH264: false, canHevc: false, canAv1: false, canVp9: false, canHevcMain10: false })
    tpEq("caps unknown max h", caps.maxH, 0)
    tpEq("caps unknown query", pbCapsQuery(caps), "&codecs=h264&hdr=0&containers=mp4%2Cmov%2Cts&acodecs=aac%2Cmp3")
    tpEq("caps invalid raw", pbCapsQuery(pbCapsFromDevice(invalid)), "&codecs=h264&hdr=0&containers=mp4%2Cmov%2Cts&acodecs=aac%2Cmp3")
    ' the device declaration: dolby audio when the probes
    ' say so (the server then plays ac3 as it is; mkv is converted)
    caps = pbCapsFromDevice({ videoMode: "2160p60", displayW: 3840, displayH: 2160, displayType: "4K/UHD", canH264: true, canHevc: true, canAv1: false, canVp9: false, canHevcMain10: true, canAc3: true, canEac3: true })
    tpEq("caps dolby audio", caps.acodecs, "aac,mp3,ac3,eac3")
    tpEq("caps containers", caps.containers, "mp4,mov,ts")
    tpCheck("caps query declares", instr(1, pbCapsQuery(caps), "&containers=mp4%2Cmov%2Cts&acodecs=aac%2Cmp3%2Cac3%2Ceac3") > 0)
    ' the panel's own hdr answer wins over the decode probe:
    ' a Main10 stick on an SDR set gets hdr=0 (the server
    ' tone-maps), and an HDR panel says hdr=1
    sdr = pbCapsFromDevice({ videoMode: "2160p60", displayW: 3840, displayH: 2160, displayType: "4K/UHD", canH264: true, canHevc: true, canAv1: false, canVp9: false, canHevcMain10: true, displayHdr: false })
    tpCheck("caps sdr panel no hdr", not sdr.hdr)
    hdr = pbCapsFromDevice({ videoMode: "2160p60", displayW: 3840, displayH: 2160, displayType: "4K/UHD", canH264: true, canHevc: false, canAv1: false, canVp9: false, canHevcMain10: false, displayHdr: true })
    tpCheck("caps hdr panel", hdr.hdr)

    ' playable paths: video takes q=auto + caps, the rest
    ' keeps q=original; confirm4k rides the re-ask
    movie = tpItem("movie", "5")
    cq = "&max_h=2160&dec_h=2160&codecs=h264%2Chevc&hdr=1"
    tpEq("path auto caps", pbPlayablePath(movie, cq), "/api/player/playable/movie/5?q=auto&max_h=2160&dec_h=2160&codecs=h264%2Chevc&hdr=1&pick=1")
    track = tpItem("track", "7")
    tpEq("path track original", pbPlayablePath(track, cq), "/api/player/playable/track/7?q=original")
    tpEq("path track smaller", pbSongSizePath(pbPlayablePath(track, cq), track, 256), "/api/player/playable/track/7?q=original&kbps=256")
    tpEq("path track as it is", pbSongSizePath(pbPlayablePath(track, cq), track, 0), "/api/player/playable/track/7?q=original")
    tpEq("path only a song is made smaller", pbSongSizePath("/x?q=auto", movie, 256), "/x?q=auto")
    tpEq("path confirm", pbPlayablePathConfirm(movie, "", "original"), "/api/player/playable/movie/5?q=auto&confirm4k=original&pick=1")

    ' the needs_choice default pick (the sheet's opening
    ' button + the autoplay self-answer): "original" only
    ' when offered AND the file plays as it is by the
    ' server's plays_as_is test — codec (the offer itself
    ' proves the codec leg), height vs dec_h, HDR (the
    ' why carries it: "converted for this screen" means
    ' plays_as_is passed; "can't play as it is" with the
    ' codec offered and the height fine can only be HDR)
    caps2160 = { maxH: 2160, decH: 2160, codecs: "h264,hevc", hdr: true }
    caps1080 = { maxH: 1080, decH: 1080, codecs: "h264,hevc", hdr: false }
    tpEq("default original plays as is", pbNeedsChoiceDefault({ options: ["convert", "original"], reason: "converted for this screen", height: 2160 }, caps2160), "original")
    tpEq("default original height slack", pbNeedsChoiceDefault({ options: ["convert", "original"], reason: "converted for this screen", height: 2200 }, caps2160), "original")
    tpEq("default height past dec h converts", pbNeedsChoiceDefault({ options: ["convert", "original"], reason: "converted for this screen", height: 2160 }, caps1080), "convert")
    tpEq("default hdr leg converts", pbNeedsChoiceDefault({ options: ["convert", "original"], reason: "this device can't play this file as it is", height: 2160 }, caps2160), "convert")
    tpEq("default too big converts", pbNeedsChoiceDefault({ options: ["convert", "original"], reason: "too big for this connection", height: 2160 }, caps2160), "convert")
    tpEq("default no dec h known", pbNeedsChoiceDefault({ options: ["convert", "original"], reason: "converted for this screen", height: 2160 }, invalid), "original")
    tpEq("default convert only", pbNeedsChoiceDefault({ options: ["convert"] }, caps2160), "convert")
    tpEq("default copy only is none", pbNeedsChoiceDefault({ options: ["get_copy"] }, caps2160), "")
    tpEq("default invalid is none", pbNeedsChoiceDefault(invalid, caps2160), "")
    tpEq("default no options is none", pbNeedsChoiceDefault({ reason: "x" }, caps2160), "")

    ' the 4K sheet's buttons: the options the server sent,
    ' in Android's order, get_copy gated on the offer
    btns = pbChoiceButtons({ options: ["convert", "original", "get_copy"], quality: "1080p", item_id: 5, copy: { library_id: 3, library: "Movies" } })
    tpEq("buttons full count", btns.Count(), 4)
    tpEq("buttons convert label", btns[0].label, "Convert to 1080p")
    tpEq("buttons original label", btns[1].label, "Play the original")
    tpEq("buttons copy label", btns[2].label, "Get a copy in Movies")
    tpEq("buttons cancel label", btns[3].label, "Not now")
    btns = pbChoiceButtons({ options: ["convert"], quality: "720p" })
    tpEq("buttons convert only count", btns.Count(), 2)
    tpEq("buttons convert only first", btns[0].id, "convert")
    btns = pbChoiceButtons({ options: ["convert", "get_copy"], quality: "1080p", item_id: 5 })
    tpEq("buttons copy needs the offer", btns.Count(), 2)
    tpEq("buttons invalid just cancel", pbChoiceButtons(invalid).Count(), 1)

    ' the get_copy request body (not a confirm value: the
    ' copies endpoint's own shape)
    tpEq("copy body", pbCopyRequestBody({ item_id: 5, copy: { library_id: 3, library: "Movies" } }), "{""media_id"": 5, ""media_source"": ""library"", ""library_id"": 3}")
    tpEq("copy body no offer", pbCopyRequestBody({ item_id: 5 }), "")
    tpEq("copy body no item", pbCopyRequestBody({ copy: { library_id: 3 } }), "")
    tpEq("copy body invalid", pbCopyRequestBody(invalid), "")

    ' the playable parse keeps the signed twins + the ask
    parsed = pbParsePlayable({
        url: "/api/player/transcode/movie/5?q=1080p",
        stream_url: "/api/player/token-transcode/movie/5?q=1080p&ct=tok",
        stream_fallback_url: "/api/player/token-transcode/movie/5?q=720p&ct=tok2",
        stream_transcode_url: "/api/player/token-transcode/movie/5?q=original&ct=tok3",
        mime: "video/mp4", duration: 100.0, file_id: 3
    })
    tpEq("parse fallback twin", parsed.streamFallbackUrl, "/api/player/token-transcode/movie/5?q=720p&ct=tok2")
    tpEq("parse transcode twin", parsed.streamTranscodeUrl, "/api/player/token-transcode/movie/5?q=original&ct=tok3")
    tpEq("parse mime", parsed.mime, "video/mp4")
    tpEq("parse mode unset", parsed.mode, "")
    tpCheck("parse no choice", parsed.needsChoice = invalid)
    ' an external answer: the address rides in url with no
    ' stream_url by design, and the mode says so
    ext = pbParsePlayable({ mode: "external", url: "https://cdn.example/x.mp4", mime: "video/mp4" })
    tpEq("parse external mode", ext.mode, "external")
    tpEq("parse external url", ext.url, "https://cdn.example/x.mp4")
    tpEq("parse external no twin", ext.streamUrl, "")
    asked = pbParsePlayable({ success: true, needs_choice: { options: ["original"], message: "This is a 4K file." } })
    tpCheck("parse choice kept", asked.needsChoice <> invalid)
    tpEq("parse choice message", asked.needsChoice.message, "This is a 4K file.")

    ' transcode detection + the node's format: a
    ' conversion is mp4 and a playlist is hls whatever the
    ' mime says; anything else takes the answer's mime
    tpCheck("transcode url seen", pbIsTokenTranscodeUrl("http://h/api/player/token-transcode/movie/5?q=1080p&ct=t"))
    tpCheck("stream url not transcode", not pbIsTokenTranscodeUrl("http://h/api/player/token-stream/movie/5?ct=t"))
    tpEq("format transcode mp4", pbStreamFormatFor("http://h/api/player/token-transcode/movie/5?ct=t", "video/mp4"), "mp4")
    tpEq("format transcode beats mime", pbStreamFormatFor("http://h/api/player/token-transcode/movie/5?ct=t", "video/x-matroska"), "mp4")
    tpEq("format hls", pbStreamFormatFor("http://h/live/stream.m3u8?ct=t", ""), "hls")
    ' the converter's own HLS (servers that say token_transcode_hls)
    tpCheck("playable says token hls", pbParsePlayable({ mode: "stream", token_transcode_hls: true }).tokenHls)
    tpCheck("older playable no token hls", not pbParsePlayable({ mode: "stream" }).tokenHls)
    tpEq("token hls url", pbTokenHlsUrl("http://h/api/player/token-transcode/movie/5?q=original&audio=1&ct=T"), "http://h/api/player/token-transcode/movie/5/index.m3u8?q=original&audio=1&ct=T")
    tpEq("token hls from start twin", pbTokenHlsUrl("http://h/api/player/token-transcode/movie/5/start?ct=T"), "http://h/api/player/token-transcode/movie/5/index.m3u8?ct=T")
    tpEq("token hls not a converter", pbTokenHlsUrl("http://h/api/player/token-stream/movie/5?ct=T"), "")
    tpCheck("token hls is not the fmp4 converter", not pbIsTokenTranscodeUrl("http://h/api/player/token-transcode/movie/5/index.m3u8?ct=T"))
    tpEq("token hls plays as hls", pbStreamFormatFor("http://h/api/player/token-transcode/movie/5/index.m3u8?ct=T", "video/mp4"), "hls")
    tpCheck("token hls picks ride", instr(1, pbTokenHlsUrl(pbTranscodeTrackUrl("http://h/api/player/token-transcode/movie/5?q=original&ct=T", 2, 1)), "/index.m3u8?") > 0 and instr(1, pbTranscodeTrackUrl("http://h/api/player/token-transcode/movie/5?q=original&ct=T", 2, 1), "audio=2") > 0)
    ' the cast HLS twin of a conversion (the node rejects its fragmented mp4)
    tpEq("cast hls from transcode", pbCastHlsFromTranscode("http://h:8008/api/player/token-transcode/movie/8804?q=original&part=46&codecs=h264&ct=ab%2Bc.d&t=71.6"), "http://h:8008/api/player/cast-hls/movie/8804/index.m3u8?ct=ab%2Bc.d")
    tpEq("cast hls from start twin", pbCastHlsFromTranscode("https://x/api/player/token-transcode/episode/12/start?ct=T"), "https://x/api/player/cast-hls/episode/12/index.m3u8?ct=T")
    tpEq("cast hls needs ct", pbCastHlsFromTranscode("http://h/api/player/token-transcode/movie/5?q=auto"), "")
    tpEq("cast hls not a conversion", pbCastHlsFromTranscode("http://h/api/player/token-stream/movie/5?ct=t"), "")
    tpEq("cast hls plays as hls", pbStreamFormatFor(pbCastHlsFromTranscode("http://h/api/player/token-transcode/movie/5?ct=t"), "video/mp4"), "hls")
    tpEq("format mkv from mime", pbStreamFormatFor("http://h/api/player/token-stream/movie/5?ct=t", "video/x-matroska"), "mkv")
    tpEq("format no mime unset", pbStreamFormatFor("http://h/api/player/token-stream/movie/5?ct=t", ""), "")
    tpEq("mime mp4", pbMimeStreamFormat("video/mp4"), "mp4")
    tpEq("mime quicktime is mp4", pbMimeStreamFormat("video/quicktime"), "mp4")
    tpEq("mime webm", pbMimeStreamFormat("video/webm"), "webm")
    tpEq("mime mp3", pbMimeStreamFormat("audio/mpeg"), "mp3")
    tpEq("mime flac", pbMimeStreamFormat("audio/flac"), "flac")
    tpEq("mime m4a", pbMimeStreamFormat("audio/mp4"), "m4a")
    tpEq("mime ogg", pbMimeStreamFormat("audio/ogg"), "ogg")
    tpEq("mime wav", pbMimeStreamFormat("audio/wav"), "wav")
    tpEq("mime aac", pbMimeStreamFormat("audio/aac"), "aac")
    tpEq("mime wma", pbMimeStreamFormat("audio/x-ms-wma"), "wma")
    tpEq("mime avi unset", pbMimeStreamFormat("video/x-msvideo"), "")
    tpEq("mime octet unset", pbMimeStreamFormat("application/octet-stream"), "")
    tpEq("mime empty unset", pbMimeStreamFormat(""), "")

    ' query arg surgery
    tpEq("strip arg keeps rest", pbStripUrlArg("http://h/x?q=1&audio=2&ct=t", "audio"), "http://h/x?q=1&ct=t")
    tpEq("strip only arg", pbStripUrlArg("http://h/x?audio=2", "audio"), "http://h/x")
    tpEq("strip absent stands", pbStripUrlArg("http://h/x?q=1", "audio"), "http://h/x?q=1")
    tpEq("with arg appends", pbWithUrlArg("http://h/x?ct=t", "t", "600"), "http://h/x?ct=t&t=600")
    tpEq("with arg replaces", pbWithUrlArg("http://h/x?ct=t&t=5", "t", "600"), "http://h/x?ct=t&t=600")
    tpEq("with arg first", pbWithUrlArg("http://h/x", "t", "600"), "http://h/x?t=600")

    ' the /start flow: address, path, answer, position map
    turl = "http://h:8008/api/player/token-transcode/movie/5?q=1080p&ct=tok"
    tpEq("start url", pbStartUrl(turl, "600"), "http://h:8008/api/player/token-transcode/movie/5/start?q=1080p&ct=tok&t=600")
    tpEq("start path", pbStartPath("http://h:8008", turl, "600"), "/api/player/token-transcode/movie/5/start?q=1080p&ct=tok&t=600")
    tpEq("start path outside base", pbStartPath("http://h:8008", "http://other/x?ct=t", "600"), "")
    tpEq("seek load url", pbSeekLoadUrl(turl, "598.5"), "http://h:8008/api/player/token-transcode/movie/5?q=1080p&ct=tok&t=598.5")
    ans = pbParseStartAnswer({ success: true, start: 598.5, seek: 598.5 })
    tpCheck("start answer has", ans.has)
    tpEq("start answer start", ans.startSec, 598.5)
    tpEq("start answer seek", ans.seekSec, 598.5)
    ans = pbParseStartAnswer({ start: 12.0 })
    tpCheck("start answer partial", ans.has and ans.seekSec = 12.0)
    tpCheck("start answer invalid", not pbParseStartAnswer(invalid).has)
    tpCheck("start answer empty", not pbParseStartAnswer({ success: true }).has)
    tpEq("real pos maps", pbRealPosMs(598.5, 2000&), 600500&)
    tpEq("real pos zero start", pbRealPosMs(0.0, 2000&), 2000&)

    ' track picks on a conversion
    tpEq("track url audio", pbTranscodeTrackUrl("http://h/tc/movie/5?q=original&ct=tok", 2, -1), "http://h/tc/movie/5?q=original&ct=tok&audio=2")
    tpEq("track url audio burn", pbTranscodeTrackUrl("http://h/tc/movie/5?q=original&ct=tok", 2, 1), "http://h/tc/movie/5?q=original&ct=tok&audio=2&burn=1")
    tpEq("track url repick", pbTranscodeTrackUrl("http://h/tc/movie/5?q=original&ct=tok&audio=2&burn=1", -1, -1), "http://h/tc/movie/5?q=original&ct=tok")
    tpEq("track url drops t", pbTranscodeTrackUrl("http://h/tc/movie/5?q=original&ct=tok&t=30", 0, -1), "http://h/tc/movie/5?q=original&ct=tok&audio=0")

    ' the server track list (a conversion's sheet): the
    ' route path, and the answer shaped into sheet rows —
    ' audio with its server index (the &audio= value),
    ' subtitles with their burn number (the n in s<n>,
    ' embedded image subs only)
    tpEq("tracks path", pbTracksPath(movie), "/api/player/tracks/movie/5")
    ' of two copies the server picks one: its tracks, not the other's
    plain = pbPlaysOf(movie, invalid)
    tpEq("plays: no answer, what was asked for", plain.itemType + plain.itemId + plain.part, "movie5")
    picked = pbParsePlayable(ParseJSON("{""mode"":""stream"",""auto"":{""file_id"":77,""item_id"":9,""quality"":""original""}}"))
    file = pbPlaysOf(movie, picked)
    tpEq("plays: the copy the server picked", pbTracksPath(file), "/api/player/tracks/movie/9?part=77")
    tpEq("plays: its chapters", pbChaptersPath(file.itemType, file.itemId, file.part), "/api/player/chapters/movie/9?part=77")
    tpEq("plays: its subtitles", pbSubtitlePath(file, "s2"), "/api/player/subtitle/movie/9?sub=s2&part=77")
    older = pbPlaysOf(movie, pbParsePlayable(ParseJSON("{""mode"":""stream"",""auto"":null}")))
    tpEq("plays: an answer that picked nothing", pbTracksPath(older), "/api/player/tracks/movie/5")
    tpCheck("plays: the server picks for a film", pbServerPicksCopy(movie))
    tpCheck("plays: not when a copy was picked", not pbServerPicksCopy({ itemType: "movie", itemId: "5", part: "77" }))
    tpCheck("plays: not for a home video", not pbServerPicksCopy({ itemType: "home_video", itemId: "5", part: "" }))
    tracks = pbParseServerTracks({
        audio: [
            { index: 0, language: "eng", title: "", codec: "aac", channels: 2 },
            { index: 1, language: "jpn", title: "Commentary", codec: "ac3", channels: 6 },
            { language: "", codec: "flac", channels: 1 }
        ],
        subtitles: [
            { id: "s0", language: "eng", kind: "image", codec: "hdmv_pgs_subtitle", external: false },
            { id: "s1", language: "eng", kind: "text", codec: "subrip", forced: true, external: false },
            { id: "x0", language: "spa", kind: "text", external: true },
            { id: "s2", language: "", kind: "image", ai: true, low_confidence: true, external: false }
        ]
    })
    tpCheck("tracks has", tracks.has)
    tpEq("tracks audio count", tracks.audio.Count(), 3)
    tpEq("tracks audio idx", tracks.audio[0].index, 0)
    tpEq("tracks audio label", tracks.audio[0].label, "eng")
    tpEq("tracks audio detail", tracks.audio[0].detail, "Stereo · AAC")
    tpEq("tracks audio titled", tracks.audio[1].label, "jpn · Commentary")
    tpEq("tracks audio 51", tracks.audio[1].detail, "5.1 · AC3")
    tpEq("tracks audio positional idx", tracks.audio[2].index, 2)
    tpEq("tracks audio unnamed", tracks.audio[2].label, "Audio 3")
    tpEq("tracks audio mono", tracks.audio[2].detail, "Mono · FLAC")
    tpEq("tracks subs count", tracks.subs.Count(), 4)
    tpEq("tracks sub image burns", tracks.subs[0].burn, 0)
    tpEq("tracks sub text no burn", tracks.subs[1].burn, -1)
    tpEq("tracks sub forced detail", tracks.subs[1].detail, "Forced")
    tpEq("tracks sub sidecar no burn", tracks.subs[2].burn, -1)
    tpEq("tracks sub sidecar detail", tracks.subs[2].detail, "File")
    tpEq("tracks sub ai burns", tracks.subs[3].burn, 2)
    tpEq("tracks sub ai label", tracks.subs[3].label, "Unknown language (AI)")
    tpEq("tracks sub ai detail", tracks.subs[3].detail, "low confidence")
    tpCheck("tracks invalid has not", not pbParseServerTracks(invalid).has)
    tpCheck("tracks empty has not", not pbParseServerTracks({ success: true }).has)

    ' a conversion's duration estimate when the answer
    ' carried none: the /start offset + the loaded
    ' remainder the node reports
    tpEq("duration estimate", pbTranscodeDurationMs(600.0, 5400000&), 6000000&)
    tpEq("duration estimate snap", pbTranscodeDurationMs(598.5, 2000&), 600500&)
    tpEq("duration estimate none yet", pbTranscodeDurationMs(600.0, 0&), 0&)

    ' the node-error decision matrix, in the order the
    ' tries run: a direct-play error with a fallback on
    ' offer switches FIRST (even on a token address — the
    ' conversion is the answer's own remedy); the re-fetch
    ' (the 401 rule) runs when there is no fallback to try
    ' or the fallback itself failed
    tpEq("error direct token falls back first", pbNodeErrorAction(true, false, false, true, false), "fallback")
    tpEq("error retried falls back", pbNodeErrorAction(true, true, false, true, false), "fallback")
    tpEq("error direct falls back", pbNodeErrorAction(false, false, false, true, false), "fallback")
    tpEq("error token no fallback refetch", pbNodeErrorAction(true, false, false, false, false), "refetch")
    tpEq("error fallback spent refetch", pbNodeErrorAction(true, false, false, true, true), "refetch")
    tpEq("error transcode no fallback", pbNodeErrorAction(true, true, true, true, false), "show")
    tpEq("error transcode first refetch", pbNodeErrorAction(true, false, true, false, false), "refetch")
    tpEq("error transcode fallback field refetch", pbNodeErrorAction(true, false, true, true, false), "refetch")
    tpEq("error fallback spent shows", pbNodeErrorAction(true, true, false, true, true), "show")
    tpEq("error no fallback shows", pbNodeErrorAction(false, false, false, false, false), "show")

    ' the long-pause re-ask rule (5 h against a 6 h TTL)
    tpCheck("reask none in hand", not pbReaskDue(0&, 99999999&))
    tpCheck("reask fresh", not pbReaskDue(10000000&, 10060000&))
    tpCheck("reask at 5h not yet", not pbReaskDue(10000000&, 28000000&))
    tpCheck("reask past 5h", pbReaskDue(10000000&, 28000001&))

    ' the log scrub: ct= is a credential, it never prints
    tpEq("scrub mid", pbScrubCt("http://h/api/player/token-stream/movie/5?ct=SECRET&part=1"), "http://h/api/player/token-stream/movie/5?ct=***&part=1")
    tpEq("scrub at end", pbScrubCt("http://h/x?part=1&ct=SECRET"), "http://h/x?part=1&ct=***")
    tpEq("scrub bare query", pbScrubCt("ct=SECRET&x=1"), "ct=***&x=1")
    tpEq("scrub clean stands", pbScrubCt("http://h/x?part=1"), "http://h/x?part=1")
    tpEq("scrub lookalike stands", pbScrubCt("http://h/x?xct=SECRET"), "http://h/x?xct=SECRET")
    tpEq("scrub empty value", pbScrubCt("http://h/x?ct=&a=1"), "http://h/x?ct=***&a=1")
end sub

' VideoEndReturn: a video that ends with nothing next
' goes back to its page; something queued, the guide, a
' trailer or the PiP stay; no page just closes.
sub tpTestEndReturn()
    tpEq("end return waits 10s", pbEndReturnAfterMs(), 10000)
    ' the end nobody announced: the numbers of the one that stood there all night
    tpCheck("end stuck", pbEndStuck("episode", "playing", 669288&, 669460&, 669000&, 5000&))
    tpCheck("end stuck: not at once", not pbEndStuck("episode", "playing", 669288&, 669460&, 669000&, 4000&))
    tpCheck("end stuck: a pause is a pause", not pbEndStuck("episode", "paused", 669288&, 669460&, 669000&, 900000&))
    tpCheck("end stuck: finished says so itself", not pbEndStuck("episode", "finished", 669288&, 669460&, 669000&, 9000&))
    tpCheck("end stuck: the middle isn't the end", not pbEndStuck("episode", "playing", 400000&, 669460&, 669000&, 60000&))
    tpCheck("end stuck: loading gets more time", not pbEndStuck("episode", "buffering", 669288&, 669460&, 669000&, 9000&) and pbEndStuck("episode", "buffering", 669288&, 669460&, 669000&, 20000&))
    tpCheck("end stuck: a stream still being made", not pbEndStuck("episode", "buffering", 299000&, 300000&, 669000&, 60000&))
    tpCheck("end stuck: the item's length when the node has none", pbEndStuck("movie", "playing", 668000&, 0&, 669000&, 6000&))
    tpCheck("end stuck: no length at all", not pbEndStuck("movie", "playing", 668000&, 0&, 0&, 6000&))
    tpCheck("end stuck: the file is longer than the library thinks", not pbEndStuck("movie", "playing", 640000&, 700000&, 600000&, 6000&))
    tpCheck("end stuck: live has no end", not pbEndStuck("live_tv", "playing", 1000&, 1000&, 0&, 60000&))
    tpCheck("end stuck: a song too", pbEndStuck("track", "playing", 244000&, 244100&, 244000&, 5000&))
    tpCheck("end return when nothing next", pbEndReturns(false, false, "episode", false))
    tpCheck("end return not with a next", not pbEndReturns(true, false, "episode", false))
    tpCheck("end return not the guide", not pbEndReturns(false, true, "movie", false))
    tpCheck("end return not a trailer", not pbEndReturns(false, false, "trailer", false))
    tpCheck("end return not parked", not pbEndReturns(false, false, "movie", true))

    mv = tpItem("movie", "7")
    r = pbEndReturn(mv, invalid)
    tpEq("end movie dest", r.destination, "MovieDetail")
    tpEq("end movie id", r.id, "7")
    live = tpItem("movie", "7")
    live.isLiveGuide = true
    tpCheck("end guide closes", pbEndReturn(live, invalid) = invalid)

    ep = tpItem("episode", "41")
    ep.parentId = "3"
    ' ParseJSON on a device gives Floats
    r = pbEndReturn(ep, { success: true, show_id: 3.0, season_number: 2.0, episode_number: 5.0 })
    tpEq("end episode dest", r.destination, "ShowDetail")
    tpEq("end episode show", r.id, "3")
    tpEq("end episode season", r.season, 2)
    tpEq("end episode number", r.episode, 5)
    r = pbEndReturn(ep, invalid)
    tpEq("end episode no ctx show", r.id, "3")
    tpCheck("end episode no ctx no season", not r.DoesExist("season") and not r.DoesExist("episode"))
    ep.parentId = ""
    tpCheck("end episode no show closes", pbEndReturn(ep, invalid) = invalid)

    yt = tpItem("youtube", "abc")
    yt.parentId = "UC1"
    yt.subtitle = "Chan"
    r = pbEndReturn(yt, invalid)
    tpEq("end youtube dest", r.destination, "YouTubeChannel")
    tpEq("end youtube channel", r.id, "UC1")
    tpEq("end youtube focus", r.focusVideoId, "abc")
    tpEq("end youtube title", r.title, "Chan")
    yt.parentId = ""
    tpCheck("end youtube no channel closes", pbEndReturn(yt, invalid) = invalid)
    tpCheck("end home video closes", pbEndReturn(tpItem("home", "9"), invalid) = invalid)

    show = { destination: "ShowDetail", id: "3" }
    tpCheck("same page show", pbSameEndPage("detail", "show", "3", show))
    tpCheck("other show pushes", not pbSameEndPage("detail", "show", "4", show))
    tpCheck("movie page not a show", not pbSameEndPage("detail", "movie", "3", show))
    tpCheck("home pushes", not pbSameEndPage("home", "", "", show))
    tpCheck("same channel", pbSameEndPage("listeningdetail", "ytchannel", "UC1", { destination: "YouTubeChannel", id: "UC1" }))
    tpCheck("same movie", pbSameEndPage("detail", "movie", "7", { destination: "MovieDetail", id: "7" }))

    ' the countdown over the ended frame, and a key keeps it here
    tpEq("end text start", pbEndReturnText(0&, "Lost", true), "Back to Lost in 10")
    tpEq("end text 3s in", pbEndReturnText(3000&, "Lost", true), "Back to Lost in 7")
    tpEq("end text no name", pbEndReturnText(9500&, "", true), "Back to its page in 1")
    tpEq("end text past", pbEndReturnText(12000&, "Lost", true), "Back to Lost in 0")
    tpEq("end text no page", pbEndReturnText(0&, "", false), "Closing in 10")
    ep2 = tpItem("episode", "41")
    ep2.subtitle = "Lost • S1E2"
    tpEq("end name show", pbEndReturnName(ep2), "Lost")
    ep2.subtitle = "S1 E2"
    tpEq("end name no show", pbEndReturnName(ep2), "")
    tpEq("end name movie", pbEndReturnName(tpItem("movie", "7")), "T7")
    yt2 = tpItem("youtube", "abc")
    yt2.subtitle = "Chan"
    tpEq("end name channel", pbEndReturnName(yt2), "Chan")
    wait = { atMs: 1& }
    tpCheck("a key press keeps it here", pbEndReturnAfterKey(wait, true) = invalid)
    tpCheck("a key release changes nothing", pbEndReturnAfterKey(wait, false) <> invalid)
    tpCheck("same second, no repaint", not pbEndReturnRepaint("Back to Lost in 7", "Back to Lost in 7"))
    tpCheck("next second repaints", pbEndReturnRepaint("Back to Lost in 7", "Back to Lost in 6"))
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
    ' the server's real shape (core/player/video_playlists.py):
    ' snake_case item_type / item_id / parent_id; an entry with
    ' no kind or id is dropped, never played as playable//
    entries = pbParseUpNext({
        items: [
            { item_type: "episode", item_id: "901", title: "Show", subtitle: "S1 E2", artwork: "/api/video/poster/show/7", duration_s: 1320.0, parent_id: "7" },
            { title: "No ids", duration_s: 60.0 }
        ]
    })
    tpEq("up next server count", entries.Count(), 1)
    tpEq("up next server type", entries[0].itemType, "episode")
    tpEq("up next server id", entries[0].itemId, "901")
    tpEq("up next server parent", entries[0].parentId, "7")
    tpEq("up next server path", left(pbPlayablePath(entries[0], ""), 34), "/api/player/playable/episode/901?q")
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

' ------------------------------------------------------------ design pass additions

sub tpTestSkips()
    data = ParseJSON("{""markers"":[{""kind"":""intro"",""start"":60.0,""end"":90.0,""label"":""""},{""kind"":""commercial"",""start"":100.0,""end"":130.0},{""kind"":""credits"",""start"":1500.0,""end"":1560.0,""post_credits"":{""start"":1560.0,""end"":1620.0}}]}")
    mks = pbParseMarkers(data)
    tpEq("markers: count", mks.Count(), 3)
    tpEq("markers: intro start ms", mks[0].startMs, 60000&)
    tpEq("markers: credits post start", mks[2].postStartMs, 1560000&)
    ' inside the intro (with the 0.5 s early window)
    sk = pbSkipAt(mks, 59500&, 1800000&)
    tpCheck("skip: intro offers at start-0.5s", sk <> invalid)
    if sk <> invalid
        tpEq("skip: intro label", sk.label, "Skip intro")
        tpEq("skip: intro lands on end", sk.toMs, 90000&)
        tpEq("skip: key", sk.key, "intro:60")
    end if
    ' a commercial span never offers, and does not decide
    tpCheck("skip: commercial silent", pbSkipAt(mks, 110000&, 1800000&) = invalid)
    ' credits land on the post-credits scene start
    sk = pbSkipAt(mks, 1510000&, 1800000&)
    tpCheck("skip: credits offers", sk <> invalid)
    if sk <> invalid then tpEq("skip: credits lands post", sk.toMs, 1560000&)
    ' a landing within 2 s of the position offers nothing
    tpCheck("skip: too close", pbSkipAt(mks, 88500&, 1800000&) = invalid)
    ' past every span: nothing
    tpCheck("skip: after all", pbSkipAt(mks, 1700000&, 1800000&) = invalid)
    ' the marker's own label wins
    data2 = ParseJSON("{""markers"":[{""kind"":""recap"",""start"":10.0,""end"":40.0,""label"":""Skip the recap, eh""}]}")
    sk = pbSkipAt(pbParseMarkers(data2), 20000&, 100000&)
    tpCheck("skip: custom label offers", sk <> invalid)
    if sk <> invalid then tpEq("skip: custom label", sk.label, "Skip the recap, eh")
    ' modes
    tpEq("skip mode: intro auto", pbSkipMode("intro", "auto", "ask", "never"), "auto")
    tpEq("skip mode: recap never", pbSkipMode("recap", "auto", "ask", "never"), "never")
    tpEq("skip mode: preview asks", pbSkipMode("preview", "auto", "auto", "auto"), "ask")
    tpEq("skip mode: junk asks", pbSkipMode("intro", "junk", "ask", "ask"), "ask")
    tpEq("skip undo: intro", pbSkipUndoLabel("intro"), "Watch the intro")
    tpEq("skip undo: credits", pbSkipUndoLabel("credits"), "Watch it")
    tpEq("markers path", pbMarkersPath("movie", "42"), "/api/player/markers/movie/42")
end sub

sub tpTestChapters()
    data = ParseJSON("{""chapters"":[{""start"":300.0,""end"":600.0,""title"":""Middle""},{""start"":0.0,""end"":300.0},{""end"":900.0,""title"":""No start""},{""start"":600.0,""title"":""End""}]}")
    chs = pbParseChapters(data)
    tpEq("chapters: no-start dropped", chs.Count(), 3)
    tpEq("chapters: sorted first", chs[0].title, "Chapter 2")
    tpEq("chapters: sorted last", chs[2].title, "End")
    tpEq("chapters: index before first", pbChapterIndexAt(chs, -1&), -1)
    tpEq("chapters: index at 0", pbChapterIndexAt(chs, 0&), 0)
    tpEq("chapters: index mid", pbChapterIndexAt(chs, 450000&), 1)
    tpEq("chapters: index late", pbChapterIndexAt(chs, 9999999&), 2)
    ' a single whole-file chapter is discarded
    one = pbParseChapters(ParseJSON("{""chapters"":[{""start"":0.0,""end"":1800.0,""title"":""All""}]}"))
    tpEq("chapters: whole file dropped", pbChaptersUsable(one, 1800000&).Count(), 0)
    tpEq("chapters: real single kept", pbChaptersUsable(one, 3600000&).Count(), 1)
    tpEq("chapters path", pbChaptersPath("movie", "7", ""), "/api/player/chapters/movie/7")
    tpEq("chapters path part", pbChaptersPath("movie", "7", "f9"), "/api/player/chapters/movie/7?part=f9")
end sub

' a copy in another library is an item of its own there
sub tpVersionEntryTests()
    cur = tpItem("movie", "8880")
    cur.part = "11"
    cur.startIntent = "START_OVER"
    tpCheck("a file of this item isn't a new start", pbVersionEntry(cur, "8880", "12", 61000&) = invalid)
    tpCheck("no item named isn't one either", pbVersionEntry(cur, "", "12", 61000&) = invalid)
    ' where to go back to is the way of one start, not of the next
    cur.cameFrom = { itemId: "1" }
    tpCheck("it doesn't take along where this one came from", not pbVersionEntry(cur, "9119", "77", 61000&).DoesExist("cameFrom"))
    cur.Delete("cameFrom")
    e = pbVersionEntry(cur, "9119", "77", 61000&)
    tpEq("the other library's item plays", e.itemId, "9119")
    tpEq("that file of it", e.part, "77")
    tpEq("under the same title", e.title, cur.title)
    tpEq("from here, not from the start", pbStartMode(e), "given")
    tpEq("at this position", e.resumeMs, 61000&)
    tpEq("the one that played stays as it was", cur.itemId + cur.part + cur.startIntent, "888011START_OVER")
end sub

sub tpTestHlsVersions()
    caps = pbParseHlsCaps(ParseJSON("{""qualities"":[{""id"":""original"",""label"":""Original"",""max_height"":2160},{""id"":""1080p"",""label"":""1080p"",""max_height"":1080}],""hdr_tonemap"":true}"))
    tpCheck("hls caps: has", caps.has)
    tpEq("hls caps: count", caps.qualities.Count(), 2)
    tpCheck("hls caps: tonemap", caps.hdrTonemap)
    tpEq("hls label: original", pbHlsQualityLabel(caps.qualities[0]), "Original (HLS)")
    tpEq("hls label: rung", pbHlsQualityLabel(caps.qualities[1]), "1080p")
    body = pbHlsStartBody("movie", "42", "1080p", 65000&, 2, "sess1", true)
    tpHas("hls body: kind", body, """kind"":""movie""")
    tpHas("hls body: numeric id", body, """id"":42")
    tpHas("hls body: start", body, """start_s"":65")
    tpHas("hls body: replace", body, """replace_session_id"":""sess1""")
    tpHas("hls body: hdr", body, """hdr_supported"":true")
    body2 = pbHlsStartBody("episode", "abc", "original", 0&, -1, "", false)
    tpHas("hls body: string id", body2, """id"":""abc""")
    tpHas("hls body: null replace", body2, """replace_session_id"":null")
    st = pbParseHlsStart(ParseJSON("{""success"":true,""session"":{""session_id"":""s9"",""quality"":""1080p"",""start_s"":65.0,""playlist_url"":""/api/player/hls/s9/index.m3u8""}}"))
    tpCheck("hls start: ok", st.ok)
    tpEq("hls start: session", st.sessionId, "s9")
    tpEq("hls start: offset", st.startMs, 65000&)
    bad = pbParseHlsStart(ParseJSON("{""success"":false,""error"":""busy""}"))
    tpCheck("hls start: failed not ok", not bad.ok)
    tpEq("hls start: error", bad.error, "busy")
    tpEq("hls session path", pbHlsSessionPath("s9"), "/api/player/hls/s9")
    ' versions
    vs = pbParseVersions(ParseJSON("{""versions"":[{""item_id"":""42"",""file_id"":""f1"",""height"":2160,""video_codec"":""hevc"",""audio_codec"":""eac3"",""dynamic_range"":""dv"",""audio_channels"":8,""atmos"":true,""edition"":""Director's Cut"",""size_bytes"":21474836480,""library"":""Movies"",""file_name"":""film.mkv""},{""item_id"":""42"",""file_id"":""f2"",""height"":1080,""audio_codec"":""aac"",""dynamic_range"":""sdr"",""audio_channels"":2,""size_bytes"":1500000000,""file_name"":""film-1080.mkv""}]}"))
    tpEq("versions: count", vs.Count(), 2)
    tpEq("versions: headline 4k", vs[0].headline, "4K · Dolby Vision · Atmos 7.1")
    tpEq("versions: detail 4k", vs[0].detail, "Movies · 21.5 GB · Director's Cut")
    tpEq("versions: headline 1080", vs[1].headline, "1080p · AAC Stereo")
    tpEq("versions: detail fallback", vs[1].detail, "1.5 GB")
    tpEq("versions path", pbVersionsPath("movie", "42"), "/api/player/versions/movie/42")
end sub

sub tpTestTrickplayScrub()
    tp = pbParseTrickplay(ParseJSON("{""success"":true,""available"":true,""manifest"":{""tile_width"":320,""tile_height"":180,""cols"":10,""rows"":10,""interval_s"":10,""sprite_count"":3}}"))
    tpCheck("trickplay: available", tp.available)
    tile = pbTrickplayTile(tp, 0&)
    tpEq("trickplay: tile0 sprite", tile.sprite, 0)
    tile = pbTrickplayTile(tp, 65000&)
    tpEq("trickplay: tile6 col", tile.col, 6)
    tpEq("trickplay: tile6 row", tile.row, 0)
    tile = pbTrickplayTile(tp, 1050000&)
    tpEq("trickplay: sprite1", tile.sprite, 1)
    tpEq("trickplay: sprite1 col", tile.col, 5)
    tpEq("trickplay: sprite1 row", tile.row, 0)
    no = pbParseTrickplay(ParseJSON("{""success"":true,""available"":false}"))
    tpCheck("trickplay: unavailable", not no.available)
    tpEq("trickplay path", pbTrickplayPath("movie", "42"), "/api/analysis/video/movie/42/trickplay")
    tpEq("trickplay sprite path", pbTrickplaySpritePath("movie", "42", 2), "/api/analysis/video/movie/42/trickplay/2.jpg")
    ' the step ladder
    tpEq("step: first", pbSeekStepMs(0, 3600000&), 10000&)
    tpEq("step: fifth", pbSeekStepMs(4, 3600000&), 30000&)
    tpEq("step: fifteenth floor", pbSeekStepMs(14, 3600000&), 60000&)
    tpEq("step: fifteenth long", pbSeekStepMs(20, 10800000&), 108000&)
    tpTestWaveAndLyrics()
    tpTestSurf()
    tpTestRateAtEnd()
    tpEq("remaining text", pbRemainingText(125000&), "-2:05")
    tpEq("remaining text zero", pbRemainingText(0&), "-0:00")
    ' the timeline's fraction from LongIntegers (long / long came out 0)
    f = pbFrac(1382000&, 1697184&)
    tpEq("frac longs", f > 0.81 and f < 0.82, true)
    tpEq("frac int over long", pbFrac(500, 1000&) > 0.49, true)
    tpEq("frac zero whole", pbFrac(5&, 0&), 0.0)
    tpEq("frac invalid", pbFrac(invalid, 1000&), 0.0)
    ' a picked quality on the converter's HLS: its own q, the token and the picks kept
    qu = "http://s/api/player/token-transcode/movie/5?q=original&part=9&codecs=h264&ct=a.b"
    tpEq("quality url", pbTokenHlsUrl(pbQualityUrl(pbTranscodeTrackUrl(qu, 2, -1), "720p")), "http://s/api/player/token-transcode/movie/5/index.m3u8?part=9&codecs=h264&ct=a.b&audio=2&q=720p")
    tpEq("quality url: no pick", pbQualityUrl(qu, ""), qu)
    tpEq("quality url: no address", pbQualityUrl("", "720p"), "")
    tpEq("no address: no answer", pbNoAddressText("unreachable"), "SoulSync took too long to answer. Try again in a moment.")
    tpEq("no address: answered without one", pbNoAddressText("success"), "Couldn't play that. The server didn't send a playable address.")
    tpEq("no address: never asked", pbNoAddressText(invalid), "Couldn't play that. The server didn't send a playable address.")
end sub

sub tpTestVmPanel()
    ' the video More panel's data (TvPlayerMorePanel): notes
    ' parsing, the add-a-mark body, the playing-file rule and
    ' the About meta lines
    tpEq("vm notes path", pbNotesPath("episode", "77"), "/api/player/notes/episode/77")
    ns = pbParseNotes(ParseJSON("{""notes"":[{""id"":5,""body"":"""",""at"":754.5,""shared"":false,""profile"":{""name"":""Boulder""},""mine"":true},{""id"":6,""body"":""that scene!"",""profile"":null,""mine"":false}]}"))
    tpEq("vm notes: count", ns.Count(), 2)
    tpEq("vm notes: mark at", ns[0].atSec, 754.5)
    tpEq("vm notes: mark author", ns[0].profileName, "Boulder")
    tpCheck("vm notes: mark mine", ns[0].mine)
    tpEq("vm notes: comment at", ns[1].atSec, -1.0)
    tpEq("vm notes: comment body", ns[1].body, "that scene!")
    tpEq("vm notes: comment author", ns[1].profileName, "")
    tpEq("vm notes: junk", pbParseNotes(ParseJSON("{""notes"":5}")).Count(), 0)
    tpEq("vm notes: empty", pbParseNotes(invalid).Count(), 0)
    tpEq("vm mark body", pbMarkBody(754500&), "{""body"":"""",""at"":754.5,""shared"":false}")
    tpEq("vm mark body whole", pbMarkBody(120000&), "{""body"":"""",""at"":120,""shared"":false}")
    vs = [{ itemId: "42", fileId: "f1" }, { itemId: "43", fileId: "f2" }]
    tpEq("vm playing: part wins", pbVmPlayingFile(vs, "42", "f9"), "f9")
    tpEq("vm playing: item match", pbVmPlayingFile(vs, "43", ""), "f2")
    tpEq("vm playing: none", pbVmPlayingFile(vs, "44", ""), "")
    tpEq("vm movie meta", pbVmMovieMeta({ year: 2024, runtimeMinutes: 125, contentRating: "PG-13" }), "2024  ·  2h 5m  ·  PG-13")
    tpEq("vm movie meta sparse", pbVmMovieMeta({ year: 0, runtimeMinutes: 0, contentRating: "" }), "")
    tpEq("vm episode meta", pbVmEpisodeMeta({ airDate: "2024-03-05", runtimeMinutes: 42 }, 2, 3, "TV-MA"), "S2 E3  ·  Mar 5, 2024  ·  42m  ·  TV-MA")
    tpEq("vm episode meta sparse", pbVmEpisodeMeta({ airDate: "", runtimeMinutes: 0 }, 1, 1, ""), "S1 E1")
    ' the fix round: the playing copy is the accented
    ' version and wears the two-space suffix
    vh = pbVmVersionHeads([{ headline: "4K", fileId: "f1" }, { headline: "1080p", fileId: "f2" }], "f2")
    tpEq("vm heads: count", vh.Count(), 2)
    tpEq("vm heads: unplayed head", vh[0].head, "4K")
    tpCheck("vm heads: unplayed plain", not vh[0].accent and not vh[0].playing)
    tpEq("vm heads: playing head", vh[1].head, "1080p  (playing)")
    tpCheck("vm heads: playing accent", vh[1].accent and vh[1].playing)
    vhNone = pbVmVersionHeads([{ headline: "4K", fileId: "f1" }], "")
    tpCheck("vm heads: no playing file", not vhNone[0].accent and vhNone[0].head = "4K")
    ' the episode title fallback (card, pick, About)
    tpEq("vm ep title: present", pbVmEpTitle({ title: "The One", episodeNumber: 4 }), "The One")
    tpEq("vm ep title: fallback", pbVmEpTitle({ title: "", episodeNumber: 4 }), "Episode 4")
    ' the pick's duration clamp: absent runtime is 0,
    ' never negative
    tpEq("vm runtime: absent", pbVmRuntimeMs(-1), 0&)
    tpEq("vm runtime: zero", pbVmRuntimeMs(0), 0&)
    tpEq("vm runtime: minutes", pbVmRuntimeMs(45), 2700000&)
    ' the panel's chapters filter drops a lone chapter
    tpEq("vm chapters rail: none", pbVmChaptersRail([]).Count(), 0)
    tpEq("vm chapters rail: single dropped", pbVmChaptersRail([{ startMs: 0& }]).Count(), 0)
    tpEq("vm chapters rail: pair kept", pbVmChaptersRail([{ startMs: 0& }, { startMs: 60000& }]).Count(), 2)
    ' notes seeded from a detail payload's embedded list
    emb = pbVmEmbeddedNotes(ParseJSON("{""title"":""X""}"))
    tpCheck("vm embedded: absent", not emb.found and emb.notes.Count() = 0)
    emb2 = pbVmEmbeddedNotes(ParseJSON("{""notes"":[{""id"":9,""body"":"""",""at"":12.5,""profile"":{""name"":""Mag""},""mine"":false},{""id"":10,""body"":""hi"",""at"":null,""profile"":null,""mine"":true}]}"))
    tpCheck("vm embedded: found", emb2.found)
    tpEq("vm embedded: count", emb2.notes.Count(), 2)
    tpEq("vm embedded: mark at", emb2.notes[0].atSec, 12.5)
    tpEq("vm embedded: mark author", emb2.notes[0].profileName, "Mag")
    tpEq("vm embedded: comment at", emb2.notes[1].atSec, -1.0)
    emb3 = pbVmEmbeddedNotes(ParseJSON("{""notes"":5}"))
    tpCheck("vm embedded: junk list", not emb3.found)
    emb4 = pbVmEmbeddedNotes(invalid)
    tpCheck("vm embedded: invalid", not emb4.found)
    ' the episode-context fallback: a failed context
    ' fetch falls back to the playable's parentId
    ' (loadMorePanel's ctx?.showId ?: parentId)
    tpEq("vm fallback: plain id", pbVmFallbackShowId("1234"), 1234)
    tpEq("vm fallback: empty", pbVmFallbackShowId(""), 0)
    tpEq("vm fallback: zero", pbVmFallbackShowId("0"), 0)
    tpEq("vm fallback: negative", pbVmFallbackShowId("-5"), 0)
    tpEq("vm fallback: junk", pbVmFallbackShowId("show-9"), 0)
    tpEq("vm fallback: float text", pbVmFallbackShowId("12.5"), 0)
end sub

' The video More panel's Cast + Related shaping
' (TvPlayerMorePanel.kt's cast item and
' MorePanelRelated): the take-18 cast cards, the
' panel's union lead rule for featured people, the
' crew rewrite that lets the shared rails builder
' reproduce it, the owned-rail cards and the
' More Like This cards.
sub tpTestVmCastRelated()
    print "== video more: cast + related =="
    base = "http://server:8008"
    ' --- cast cards: take 18, photo resolved, ids carried ---
    castIn = []
    for i = 1 to 20
        castIn.Push({ name: "Actor " + iplIntStr(i), character: "Role " + iplIntStr(i), photo: "/p" + iplIntStr(i) + ".jpg", tmdbId: 100 + i })
    end for
    cards = pbVmCastCards(castIn, base)
    tpEq("vm cast: take 18", cards.Count(), 18)
    tpEq("vm cast: kind", cards[0].kind, "person")
    tpEq("vm cast: name", cards[0].name, "Actor 1")
    tpEq("vm cast: character", cards[0].character, "Role 1")
    tpEq("vm cast: photo resolved", cards[0].photo, "https://image.tmdb.org/t/p/w342/p1.jpg")
    tpEq("vm cast: tmdb id", cards[0].tmdbId, 101)
    tpEq("vm cast: last kept", cards[17].name, "Actor 18")
    noPhoto = pbVmCastCards([{ name: "A", character: "", photo: "", tmdbId: 0 }], base)
    tpEq("vm cast: blank photo stays blank", noPhoto[0].photo, "")
    tpEq("vm cast: no tmdb id is 0", noPhoto[0].tmdbId, 0)
    tpEq("vm cast: invalid", pbVmCastCards(invalid, base).Count(), 0)
    tpEq("vm cast: junk", pbVmCastCards(5, base).Count(), 0)
    ' --- featured people: the panel's union lead rule ---
    det = { cast: [{ name: "Star", character: "Lead", photo: "", tmdbId: 501 }, { name: "Second", character: "", photo: "", tmdbId: 502 }, { name: "Third", character: "", photo: "", tmdbId: 503 }, { name: "Fourth", character: "", photo: "", tmdbId: 504 }], crew: [{ name: "Helmer", job: "Director", tmdbId: 601, photo: "" }, { name: "Maker", job: "Creator", tmdbId: 602, photo: "" }], studio: "Studio", network: "", tmdbId: 900 }
    feat = pbVmFeaturedPeople(det)
    tpEq("vm featured: count", feat.Count(), 3)
    tpEq("vm featured: lead is first crew in order", feat[0].tmdbId, 601)
    tpEq("vm featured: lead title", feat[0].railTitle, "More from Helmer")
    tpEq("vm featured: cast fills", feat[1].tmdbId, 501)
    tpEq("vm featured: cast title", feat[1].railTitle, "More with Star")
    tpEq("vm featured: cap 3", feat[2].tmdbId, 502)
    ' a Creator listed before any Director leads the
    ' panel (the union filter) — the detail pages'
    ' single-job rule would pick the Director instead
    det2 = { cast: [], crew: [{ name: "Maker", job: "Creator", tmdbId: 602, photo: "" }, { name: "Helmer", job: "Director", tmdbId: 601, photo: "" }], studio: "", network: "", tmdbId: 900 }
    feat2 = pbVmFeaturedPeople(det2)
    tpEq("vm featured: union lead", feat2[0].tmdbId, 602)
    tpEq("vm featured: union lead title", feat2[0].railTitle, "More from Maker")
    ' no lead crew: cast only; id-less and dup cast skipped
    det3 = { cast: [{ name: "NoId", character: "", photo: "", tmdbId: 0 }, { name: "Star", character: "", photo: "", tmdbId: 501 }, { name: "Star", character: "", photo: "", tmdbId: 501 }], crew: [{ name: "NoIdCrew", job: "Director", tmdbId: 0, photo: "" }], studio: "", network: "", tmdbId: 900 }
    feat3 = pbVmFeaturedPeople(det3)
    tpEq("vm featured: cast only count", feat3.Count(), 1)
    tpEq("vm featured: cast only pick", feat3[0].tmdbId, 501)
    tpEq("vm featured: invalid", pbVmFeaturedPeople(invalid).Count(), 0)
    ' --- the panel detail rewrite: the shared builder
    ' must feature exactly the panel's people ---
    pd = pbVmPanelDetail(det2, "movie")
    tpEq("vm panel detail: crew is the pick", pd.crew.Count(), 1)
    tpEq("vm panel detail: pick wears the job word", pd.crew[0].job, "Director")
    tpEq("vm panel detail: pick id", pd.crew[0].tmdbId, 602)
    tpEq("vm panel detail: studio rides", pd.studio, "")
    built = vdFeaturedPeople(pd, "Director")
    tpEq("vm panel detail: builder lead matches", built[0].tmdbId, feat2[0].tmdbId)
    tpEq("vm panel detail: builder lead title", built[0].railTitle, "More from Maker")
    pdShow = pbVmPanelDetail(det, "show")
    tpEq("vm panel detail: show job word", pdShow.crew[0].job, "Creator")
    tpEq("vm panel detail: show pick is union lead", pdShow.crew[0].tmdbId, 601)
    pdNone = pbVmPanelDetail(det3, "movie")
    tpEq("vm panel detail: no lead empties crew", pdNone.crew.Count(), 0)
    builtNone = vdFeaturedPeople(pdNone, "Director")
    tpEq("vm panel detail: builder cast-only matches", builtNone[0].tmdbId, feat3[0].tmdbId)
    tpCheck("vm panel detail: invalid", pbVmPanelDetail(invalid, "movie") = invalid)
    tpEq("vm panel detail: original untouched", det2.crew.Count(), 2)
    ' --- owned rail cards ---
    rail = { key: "person-501", title: "More with Star", items: [{ key: "movie:1", kind: "movie", libraryId: 11, tmdbId: 901, title: "Owned One", subtitle: "2001", artwork: "http://server:8008/a.jpg" }, { key: "show:2", kind: "show", libraryId: 12, tmdbId: 902, title: "Owned Two", subtitle: "2002", artwork: "http://server:8008/b.jpg" }] }
    rc = pbVmRailCards(rail)
    tpEq("vm rail cards: count", rc.Count(), 2)
    tpEq("vm rail cards: kind", rc[0].kind, "disc")
    tpEq("vm rail cards: dest kind", rc[0].destKind, "movie")
    tpEq("vm rail cards: show dest kind", rc[1].destKind, "show")
    tpEq("vm rail cards: lib id", rc[1].libId, 12)
    tpCheck("vm rail cards: owned, undimmed", rc[0].owned and not rc[0].dim)
    tpEq("vm rail cards: invalid", pbVmRailCards(invalid).Count(), 0)
    ' --- More Like This cards ---
    extras = { recommendations: [{ title: "Owned Rec", tmdbId: 7001, kind: "movie", poster: "/r1.jpg", yearText: "1999", libraryId: 21 }, { title: "Unowned Rec", tmdbId: 7002, kind: "movie", poster: "/r2.jpg", yearText: "2000", libraryId: -1 }], similar: [{ title: "Owned Rec Dupe", tmdbId: 7001, kind: "movie", poster: "/r1.jpg", yearText: "1999", libraryId: 21 }, { title: "Show Sim", tmdbId: 7003, kind: "show", poster: "/r3.jpg", yearText: "2001", libraryId: 22 }] }
    sim = pbVmSimilarCards(extras, "movie", base)
    tpEq("vm similar: deduped", sim.Count(), 3)
    tpEq("vm similar: owned art is movie poster", sim[0].artwork, "http://server:8008/api/video/poster/movie/21?w=500")
    tpCheck("vm similar: owned flags", sim[0].owned and not sim[0].dim)
    tpEq("vm similar: unowned art resolved", sim[1].artwork, "https://image.tmdb.org/t/p/w342/r2.jpg")
    tpCheck("vm similar: unowned dimmed", not sim[1].owned and sim[1].dim)
    tpEq("vm similar: unowned kind rides", sim[1].itemKind, "movie")
    tpEq("vm similar: year rides", sim[1].yearText, "2000")
    ' the shelf kind is the panel item's kind: on a
    ' show panel an owned title wears a SHOW poster
    ' even when the title itself is a movie
    simShow = pbVmSimilarCards(extras, "show", base)
    tpEq("vm similar: show panel art", simShow[0].artwork, "http://server:8008/api/video/poster/show/21?w=500")
    tpEq("vm similar: show title own kind", simShow[2].itemKind, "show")
    tpEq("vm similar: invalid extras", pbVmSimilarCards(invalid, "movie", base).Count(), 0)
end sub

' The mini player session logic (minilogic.brs): Android's clock,
' the bar's second line, the progress fraction, the card geometry
' and the session snapshot the shell renders from.
sub tpTestMini()
    print "== mini player =="
    tpEq("mini clock zero", mnClockText(0&), "0:00")
    tpEq("mini clock pads seconds", mnClockText(187000&), "3:07")
    tpEq("mini clock exact minute", mnClockText(60000&), "1:00")
    tpEq("mini clock folds hours", mnClockText(3723000&), "62:03")
    tpEq("mini clock negative clamps", mnClockText(-5000&), "0:00")
    tpEq("mini clock subsecond floors", mnClockText(61999&), "1:01")
    tpCheck("mini fraction half", mnFraction(30000&, 60000&) > 0.49 and mnFraction(30000&, 60000&) < 0.51)
    tpEq("mini fraction no duration", mnFraction(30000&, 0&), 0.0)
    tpEq("mini fraction at start", mnFraction(0&, 60000&), 0.0)
    tpEq("mini fraction clamps over", mnFraction(90000&, 60000&), 1.0)
    tpEq("mini subline full", mnSubLine("Artist - Album", 187000&, 245000&), "Artist - Album  ·  3:07 / 4:05")
    tpEq("mini subline no duration", mnSubLine("Artist - Album", 187000&, 0&), "Artist - Album")
    tpEq("mini subline no subtitle", mnSubLine("", 187000&, 245000&), "3:07 / 4:05")
    tpEq("mini subline both empty", mnSubLine("", 0&, 0&), "")
    tpEq("mini bar width rest", mnBarWidth(false), 560)
    tpEq("mini bar width focused", mnBarWidth(true), 792)
    tpEq("mini bar height", mnBarHeight(), 104)
    tpEq("mini bar x home rest", mnBarX(false, true), 1312)
    tpEq("mini bar x home focused", mnBarX(true, true), 1080)
    tpEq("mini bar x page rest", mnBarX(false, false), 1108)
    tpEq("mini bar x page focused", mnBarX(true, false), 876)
    tpEq("mini bar top home", mnBarTop(true), 32)
    tpEq("mini bar top page", mnBarTop(false), 32)
    stops = mnBarStops(false)
    tpEq("mini stops rest count", stops.Count(), 2)
    tpEq("mini stops rest first", stops[0], "cover")
    tpEq("mini stops rest last", stops[1], "toggle")
    stopsF = mnBarStops(true)
    tpEq("mini stops focused count", stopsF.Count(), 4)
    tpEq("mini stops in screen order", stopsF[1] + " " + stopsF[2] + " " + stopsF[3], "stop next toggle")
    pip = mnPipRect()
    tpEq("mini pip x", pip.x, 1336)
    tpEq("mini pip y", pip.y, 184)
    tpEq("mini pip w", pip.w, 512)
    tpEq("mini pip h", pip.h, 288)
    none = mnSessionInfo(invalid, false, 0&, 0&)
    tpCheck("mini session none inactive", not none.active)
    tpEq("mini session none key", mnSessionKey(none), "")
    item = { isVideo: false, title: "Song", subtitle: "Artist", artwork: "http://x/a.jpg", itemType: "track", itemId: "42", part: 0 }
    info = mnSessionInfo(item, true, 61000&, 245000&)
    tpCheck("mini session active", info.active)
    tpCheck("mini session audio", not info.isVideo)
    tpEq("mini session title", info.title, "Song")
    tpCheck("mini session is music", info.music)
    tpCheck("mini session: a book isn't", not mnSessionInfo({ isVideo: false, title: "Book", subtitle: "", artwork: "", itemType: "audiobook", itemId: "4", part: 0 }, true, 0&, 1000&).music)
    tpCheck("mini session: a watch party's song has a queue of its own", not mnSessionInfo({ isVideo: false, title: "S", subtitle: "", artwork: "", itemType: "track", itemId: "4", part: 0, partyId: "9" }, true, 0&, 1000&).music)
    tpEq("mini session key item", info.itemKey, "track:42:0")
    k1 = mnSessionKey(info)
    tpEq("mini session gate stable", mnSessionKey(mnSessionInfo(item, true, 61500&, 245000&)), k1)
    tpCheck("mini session gate second ticks", mnSessionKey(mnSessionInfo(item, true, 62000&, 245000&)) <> k1)
    tpCheck("mini session gate pause ticks", mnSessionKey(mnSessionInfo(item, false, 61000&, 245000&)) <> k1)
    vitem = { isVideo: true, title: "Movie", subtitle: "", artwork: "", itemType: "movie", itemId: "7", part: 2 }
    vinfo = mnSessionInfo(vitem, false, 0&, 3600000&)
    tpCheck("mini session video", vinfo.isVideo)
    tpEq("mini session video key", vinfo.itemKey, "movie:7:2")
end sub

sub tpTestSubs()
    print "== server subtitles =="
    ' languages (SubtitleLanguages)
    tpEq("lang normalize iso3", pbSubLangNormalize("eng"), "en")
    tpEq("lang normalize region", pbSubLangNormalize("pt-BR"), "pt")
    tpEq("lang normalize bibliographic", pbSubLangNormalize("ger"), "de")
    tpEq("lang normalize empty", pbSubLangNormalize(""), "")
    tpCheck("lang same en eng", pbSubLangSame("en", "eng"))
    tpCheck("lang same empty never", not pbSubLangSame("", "en"))
    tpEq("lang name eng", pbSubLangName("eng"), "English")
    tpEq("lang name fr", pbSubLangName("fr"), "French")
    tpEq("lang name unknown code", pbSubLangName("xyz"), "XYZ")
    tpEq("lang name empty", pbSubLangName(""), "Unknown language")
    tpEq("lang name und", pbSubLangName("und"), "Unknown language")
    ' the bool rule (a real boolean, or the text "1")
    tpCheck("ssbool true", pbSsBool(true))
    tpCheck("ssbool one", pbSsBool(1))
    tpCheck("ssbool two is false", not pbSsBool(2))
    tpCheck("ssbool text one", pbSsBool("1"))
    tpCheck("ssbool text true is false", not pbSsBool("true"))
    tpCheck("ssbool invalid", not pbSsBool(invalid))
    ' the tracks answer (ServerSubtitlesTest's fixture)
    tracksJson = "{""audio"":[{""index"":0,""language"":""eng"",""title"":""English"",""default"":true}],""subtitles"":[{""id"":""s0"",""language"":""en"",""title"":""Commentary"",""kind"":""text""},{""id"":""s1"",""language"":""en"",""kind"":""image""},{""id"":""x0"",""language"":""eng"",""kind"":""text"",""external"":true,""ai"":true,""low_confidence"":true,""delay_ms"":-1200},{""id"":""x1"",""language"":""fr"",""kind"":""text"",""external"":true,""delay_ms"":99999},{""language"":""de"",""kind"":""text""}]}"
    parsed = pbParseServerSubs(ParseJson(tracksJson))
    tpCheck("subs has", parsed.has)
    tpEq("subs count (no-id dropped)", parsed.subs.Count(), 4)
    tpEq("sub label title", parsed.subs[0].label, "English · Commentary")
    tpEq("sub label ai", parsed.subs[2].label, "English (AI)")
    tpEq("sub detail ai low confidence", parsed.subs[2].detail, "low confidence")
    tpEq("sub detail file", parsed.subs[3].detail, "File")
    tpEq("sub delay kept", parsed.subs[2].delayMs, -1200)
    tpEq("sub delay clamped at parse", parsed.subs[3].delayMs, 30000)
    texts = pbSsTextSubs(parsed.subs)
    tpEq("text subs count", texts.Count(), 3)
    tpEq("text subs first", texts[0].id, "s0")
    tpEq("text subs last", texts[2].id, "x1")
    ' the node's own rows beside server text subs
    rows2 = pbSsNodeSubRows(parsed.subs, 2)
    tpEq("node rows image only count", rows2.Count(), 1)
    tpEq("node rows image only idx", rows2[0], 1)
    rowsAll = pbSsNodeSubRows(parsed.subs, 3)
    tpEq("node rows count mismatch offers all", rowsAll.Count(), 3)
    rowsNone = pbSsNodeSubRows([], 2)
    tpEq("node rows no server subs offers all", rowsNone.Count(), 2)
    ' the saved download + the made AI sub
    saved = pbSsSavedDownload(parsed.subs, "fr")
    tpCheck("saved download found", saved <> invalid)
    if saved <> invalid then tpEq("saved download id", saved.id, "x1")
    tpCheck("saved download none for en", pbSsSavedDownload(parsed.subs, "en") = invalid)
    made = pbAiSubtitleFor(parsed.subs, "en")
    tpCheck("ai sub found", made <> invalid)
    if made <> invalid then tpEq("ai sub id", made.id, "x0")
    ' delay words + body (SubtitleDelay)
    tpEq("delay describe zero", pbSsDelayDescribe(0), "In sync")
    tpEq("delay describe later", pbSsDelayDescribe(1200), "1.2 s later")
    tpEq("delay describe earlier", pbSsDelayDescribe(-300), "0.3 s earlier")
    tpEq("delay describe half up", pbSsDelayDescribe(1250), "1.3 s later")
    ' the tenths come off the seconds as a double, the
    ' way %.1f sees them: 150 ms is 0.14999… s in
    ' binary and reads "0.1", not "0.2"
    tpEq("delay describe 150ms", pbSsDelayDescribe(150), "0.1 s later")
    tpEq("delay describe -150ms", pbSsDelayDescribe(-150), "0.1 s earlier")
    tpEq("delay describe 1050ms", pbSsDelayDescribe(1050), "1.1 s later")
    ' every tie value in the delay's range, against
    ' the %.1f ground truth (the doubles' exact
    ' values, enumerated once with decimal
    ' arithmetic): the ties in this set have their
    ' double below the decimal tie and round down,
    ' the rest round up
    tieBelow = ",150,350,850,950,1150,1450,1650,1950,2050,2150,2550,2650,3050,3150,3550,3650,4050,4350,4550,4850,5050,5350,5550,5850,6050,6350,6550,6850,7050,7350,7550,7850,8350,8450,8850,8950,9350,9450,9850,9950,10350,10450,10850,10950,11350,11450,11850,11950,12350,12450,12850,12950,13350,13450,13850,13950,14350,14450,14850,14950,15350,15450,15850,15950,16150,16450,16650,16950,17150,17450,17650,17950,18150,18450,18650,18950,19150,19450,19650,19950,20150,20450,20650,20950,21150,21450,21650,21950,22150,22450,22650,22950,23150,23450,23650,23950,24150,24450,24650,24950,25150,25450,25650,25950,26150,26450,26650,26950,27150,27450,27650,27950,28150,28450,28650,28950,29150,29450,29650,29950,"
    tieBad = 0
    tieA = 50
    while tieA <= 29950
        tt = (tieA + 50) \ 100
        if InStr(1, tieBelow, "," + iplIntStr(tieA) + ",") > 0 then tt = tt - 1
        wantTie = iplIntStr(tt \ 10) + "." + iplIntStr(tt mod 10) + " s later"
        if pbSsDelayDescribe(tieA) <> wantTie then tieBad = tieBad + 1
        tieA = tieA + 100
    end while
    tpEq("delay describe all ties", tieBad, 0)
    tpEq("delay body clamps", pbSsDelayBody(-45000), "{""delay_ms"":-30000}")
    tpEq("subtitle path", pbSubtitlePath({ itemType: "movie", itemId: "42", part: "" }, "x0"), "/api/player/subtitle/movie/42?sub=x0")
    tpEq("delay path", pbSubtitleDelayPath({ itemType: "movie", itemId: "42", part: "8" }, "x0"), "/api/player/subtitle-delay/movie/42?sub=x0&part=8")
    ' WebVTT (WebVtt's fixture): a BOM, a NOTE block, an
    ' empty cue dropped, tags and entities cleaned
    tpEq("vtt time full", pbVttTime("01:02:03.456"), 3723456&)
    tpEq("vtt time short", pbVttTime("02:03.456"), 123456&)
    tpEq("vtt time comma", pbVttTime("00:01,500"), 1500&)
    tpEq("vtt time bad", pbVttTime("abc"), -1&)
    ' a space-padded component still reads (Android
    ' trims each bit before reading it)
    tpEq("vtt time padded bit", pbVttTime("00: 01.000"), 1000&)
    tpEq("vtt time padded hour", pbVttTime("01:02 :03.500"), 3723500&)
    ' (ServerSubtitlesTest.parsesWebVtt, verbatim: a
    ' BOM, CRLF endings, a NOTE block, a cue identifier,
    ' settings after the end time, a comma decimal, a
    ' backwards cue dropped, the sort by start)
    crlf = chr(13) + chr(10)
    lf = chr(10)
    vtt = chr(65279) + "WEBVTT" + crlf + crlf
    vtt = vtt + "NOTE made by ffmpeg" + crlf + crlf
    vtt = vtt + "1" + crlf + "00:00:01.000 --> 00:00:02.500 align:start" + crlf + "<i>Hello</i> &amp; welcome" + crlf + crlf
    vtt = vtt + "00:03.000 --> 00:04,000" + lf + "Second" + lf + "line two" + lf + lf
    vtt = vtt + "00:00:05.000 --> 00:00:04.000" + lf + "backwards, dropped" + lf + lf
    vtt = vtt + "00:00:02.000 --> 00:00:06.000" + lf + "overlap"
    cues = pbVttParse(vtt)
    tpEq("vtt cue count", cues.Count(), 3)
    tpEq("vtt cue first start", cues[0].startMs, 1000&)
    tpEq("vtt cue first end", cues[0].endMs, 2500&)
    tpEq("vtt cue text cleaned", cues[0].text, "Hello & welcome")
    tpEq("vtt cue sorted last", cues[2].text, "Second" + lf + "line two")
    at2200 = pbVttActiveAt(cues, 2200&)
    tpEq("vtt active at 2200 count", at2200.Count(), 2)
    tpEq("vtt active at 2200 first", at2200[0].text, "Hello & welcome")
    tpEq("vtt active at 2200 second", at2200[1].text, "overlap")
    at3500 = pbVttActiveAt(cues, 3500&)
    tpEq("vtt active at 3500 count", at3500.Count(), 2)
    tpEq("vtt active at 3500 first", at3500[0].text, "overlap")
    tpEq("vtt active at 3500 second", at3500[1].text, "Second" + lf + "line two")
    tpEq("vtt active before first", pbVttActiveAt(cues, 500&).Count(), 0)
    tpEq("vtt active at last end", pbVttActiveAt(cues, 6000&).Count(), 0)
    tpEq("vtt lines at clock", pbSsLinesAt(cues, 4700&, 1200), "overlap" + lf + "Second" + lf + "line two")
    tpEq("vtt lines none", pbSsLinesAt(cues, 9000&, 0), "")
    ' lone-\r endings normalize to \n before the read
    ' (Android replaces them up front)
    crOnly = chr(13)
    vttCr = "WEBVTT" + crOnly + crOnly + "00:00:01.000 --> 00:00:02.000" + crOnly + "Solo CR line" + crOnly + crOnly + "00:00:03.000 --> 00:00:04.000" + crOnly + "Second CR cue"
    cuesCr = pbVttParse(vttCr)
    tpEq("vtt cr-only cue count", cuesCr.Count(), 2)
    tpEq("vtt cr-only first text", cuesCr[0].text, "Solo CR line")
    tpEq("vtt cr-only second text", cuesCr[1].text, "Second CR cue")
    ' Find Subtitles (the search tab's gates + rows)
    tpCheck("subs tab movie", pbCanSubsTab("movie", "42"))
    tpCheck("subs tab episode", pbCanSubsTab("episode", "7"))
    tpCheck("subs tab show no", not pbCanSubsTab("show", "42"))
    tpCheck("subs tab text id no", not pbCanSubsTab("movie", "abc"))
    tpEq("search path", pbSubSearchPath("movie", "42", "en"), "/api/video/subtitles/search/movie/42?lang=en")
    candJson = "{""candidates"":[{""candidate_id"":""c1"",""provider"":""OpenSubtitles"",""title"":"""",""score"":87.6,""hash_match"":true,""download_count"":1200,""language"":""en"",""hi"":true,""forced"":false},{""candidate_id"":""c2"",""provider"":""Podnapisi"",""title"":""Movie.en.srt"",""score"":0,""language"":""en""}]}"
    cands = pbParseSubCandidates(ParseJson(candJson))
    tpCheck("candidates has", cands.has)
    tpEq("candidate head fallback", cands.candidates[0].head, "OpenSubtitles (en)")
    tpEq("candidate meta", cands.candidates[0].meta, "OpenSubtitles · HASH MATCH · HI · 88%")
    tpEq("candidate head title", cands.candidates[1].head, "Movie.en.srt")
    tpEq("candidate meta plain", cands.candidates[1].meta, "Podnapisi")
    tpEq("download body", pbSubDownloadBody("movie", 42, "en", "c1"), "{""kind"":""movie"",""item_id"":42,""lang"":""en"",""candidate_id"":""c1""}")
    ' a readable answer with no candidates list is an
    ' empty result (the envelope's default), which the
    ' caller turns into the "No subtitle matches" line
    noCands = pbParseSubCandidates(ParseJson("{""success"":true}"))
    tpEq("search no candidates key count", noCands.candidates.Count(), 0)
    tpCheck("search no candidates key not has", not noCands.has)
    ' AI jobs (AiSubtitleJob's words)
    tpEq("ai jobs path", pbAiJobsPath("episode", "9"), "/api/video/subtitles/ai/jobs?kind=episode&item_id=9")
    tpEq("ai start body filters lang", pbAiStartBody("movie", 42, "en-US!"), "{""kind"":""movie"",""item_id"":42,""lang"":""en-US"",""origin"":""player""}")
    tpEq("ai cancel path", pbAiCancelPath("17"), "/api/video/subtitles/ai/jobs/17/cancel")
    jobsJson = "{""jobs"":[{""id"":3,""state"":""failed"",""language"":""fr"",""error"":""the model crashed""},{""id"":4,""state"":""queued"",""language"":""en"",""position"":2}],""available"":true}"
    jobs = pbParseAiJobs(ParseJson(jobsJson))
    tpCheck("ai jobs has", jobs.has)
    tpCheck("ai jobs available", jobs.available)
    ' available is booleanOrNull ?: true: only a real
    ' boolean counts — a string leaves the default true
    tpCheck("ai available string is true", pbParseAiJobs(ParseJson("{""jobs"":[],""available"":""false""}")).available)
    tpCheck("ai available real false", not pbParseAiJobs(ParseJson("{""jobs"":[],""available"":false}")).available)
    tpCheck("ai available absent is true", pbParseAiJobs(ParseJson("{""jobs"":[]}")).available)
    ' the poll's by-id look
    byId = pbAiJobById(jobs.jobs, "4")
    tpCheck("ai job by id found", byId <> invalid)
    if byId <> invalid then tpEq("ai job by id state", byId.state, "queued")
    tpCheck("ai job by id missing", pbAiJobById(jobs.jobs, "99") = invalid)
    enJob = pbAiJobForLanguage(jobs.jobs, "en")
    tpCheck("ai job en found", enJob <> invalid)
    if enJob <> invalid then tpEq("ai job queued line", pbAiStatusLine(enJob), "2nd in line")
    frJob = pbAiJobForLanguage(jobs.jobs, "fr")
    if frJob <> invalid then tpEq("ai job problem is error", pbAiProblem(frJob), "the model crashed")
    runJob = pbParseAiJob(ParseJson("{""id"":5,""state"":""running"",""language"":""en"",""progress"":0.42,""eta_seconds"":360}"))
    tpEq("ai running line", pbAiStatusLine(runJob), "Making subtitles · 42% · about 6 min left")
    tpEq("ai percent clamps high", pbAiPercent(1.4), 100)
    tpEq("ai percent clamps low", pbAiPercent(-0.2), 0)
    tpEq("ai eta under a minute", pbAiEtaText(20&), "less than a minute left")
    tpEq("ai eta hours", pbAiEtaText(6000&), "about 1 h 40 min left")
    tpEq("ai eta none", pbAiEtaText(0&), "")
    tpEq("ai ordinal 11th", pbAiOrdinal(11), "11th")
    tpEq("ai ordinal 21st", pbAiOrdinal(21), "21st")
    tpEq("ai ordinal 23rd", pbAiOrdinal(23), "23rd")
    tpEq("ai line next", pbAiStatusLine(pbParseAiJob(ParseJson("{""id"":6,""state"":""queued"",""position"":1}"))), "Next in line")
    tpEq("ai line waiting", pbAiStatusLine(pbParseAiJob(ParseJson("{""id"":6,""state"":""queued""}"))), "Waiting in line")
    tpEq("ai line paused", pbAiStatusLine(pbParseAiJob(ParseJson("{""id"":6,""state"":""paused""}"))), "Waiting while someone else watches")
    tpEq("ai problem failed default", pbAiProblem(pbParseAiJob(ParseJson("{""id"":6,""state"":""failed""}"))), "Making them didn't work.")
    tpEq("ai problem no match", pbAiProblem(pbParseAiJob(ParseJson("{""id"":6,""state"":""no_match""}"))), "The audio isn't in that language.")
    tpEq("ai problem discarded", pbAiProblem(pbParseAiJob(ParseJson("{""id"":6,""state"":""discarded""}"))), "What came out looked made up, so it wasn't kept.")
    tpCheck("ai job no id dropped", pbParseAiJob(ParseJson("{""state"":""queued""}")) = invalid)
    ' the two clients' error words
    tpEq("ss error 401", pbSsErrorMessage(401, invalid), "Not signed in. Pick your profile again.")
    tpEq("ss error 403", pbSsErrorMessage(403, invalid), "This profile can't do that.")
    tpEq("ss error 404", pbSsErrorMessage(404, invalid), "This isn't on the server any more.")
    tpEq("ss error body message wins", pbSsErrorMessage(500, ParseJson("{""message"":""Nope, broken.""}")), "Nope, broken.")
    tpEq("ss error body error sentence", pbSsErrorMessage(500, ParseJson("{""error"":""some sentence here""}")), "some sentence here")
    tpEq("ss error body error code word", pbSsErrorMessage(500, ParseJson("{""error"":""oneword""}")), "The server couldn't do that. Try again.")
    tpEq("player error 401", pbPlayerApiErrorMessage(401), "Not signed in to SoulSync. Pick your profile again.")
    tpEq("player error 500", pbPlayerApiErrorMessage(500), "Server returned HTTP 500")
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
    print "== stream contract =="
    tpTestContract()
    print "== up next =="
    tpTestUpNext()
    tpTestEndReturn()
    print "== previous =="
    tpTestPrevious()
    print "== equalizer =="
    tpTestEq()
    print "== skips =="
    tpTestSkips()
    print "== chapters =="
    tpTestChapters()
    print "== hls + versions =="
    tpTestHlsVersions()
    tpVersionEntryTests()
    print "== trickplay + scrub =="
    tpTestTrickplayScrub()
    print "== video more panel =="
    tpTestVmPanel()
    tpTestVmCastRelated()
    tpTestMini()
    print "== music more rows =="
    tpTestMusicMore()
    print "== subtitles =="
    tpTestSubs()
    print "== quality badges =="
    tpTestQualityBadges()
    tpTestVolume()
    tpTestVolumeWords()
    tpTestSound()
    tpTestSoundWords()
    tpTestFilmSound()
    tpTestNodeTracks()
    st = tpState()
    print "PLAYER: "; st.passed; " passed, "; st.failed; " failed"
end sub

' the loudest of the first n bands
function tpVizTop(st as object, n as integer) as float
    top = 0.0
    for i = 0 to n - 1
        if st.bands[i] > top then top = st.bands[i]
    end for
    return top
end function

function tpVizRun(level as float, frames as integer) as object
    st = pbVizState()
    for i = 1 to frames
        st = pbVizFrame(st, 0.1, true, level)
    end for
    return st
end function

' the visualizer moves with the song: its own 200 levels, at the
' spot that's playing
sub tpTestVizSong()
    tpCheck("viz levels: none", pbVizLevels(invalid) = invalid and pbVizLevels([]) = invalid and pbVizLevels([0, 0]) = invalid)
    lv = pbVizLevels([0, 100, 200, 50])
    tpCheck("viz levels: of its own loudest", lv.Count() = 4 and lv[0] = 0.0 and lv[2] = 1.0 and lv[1] = 0.25)
    ' four stretches of a second each
    tpEq("viz level: the middle of a stretch", pbVizLevelAt(lv, 2500&, 4000&), 1.0)
    tpEq("viz level: halfway to the next", pbVizLevelAt(lv, 2000&, 4000&), 0.625)
    tpEq("viz level: before the first middle", pbVizLevelAt(lv, 0&, 4000&), 0.0)
    tpEq("viz level: at the very end", pbVizLevelAt(lv, 4000&, 4000&), 0.0625)
    tpEq("viz level: past the end", pbVizLevelAt(lv, 9000&, 4000&), 0.0625)
    tpEq("viz level: no levels, no level", pbVizLevelAt(invalid, 0&, 4000&), -1.0)
    tpEq("viz level: no length, no level", pbVizLevelAt(lv, 0&, 0&), -1.0)

    loud = tpVizRun(1.0, 40)
    quiet = tpVizRun(0.1, 40)
    still = tpVizRun(0.0, 40)
    tpCheck("viz song: loud stands high", tpVizTop(loud, 64) > 0.7 and tpVizTop(loud, 64) <= 1.0)
    tpCheck("viz song: quiet stays low", tpVizTop(quiet, 64) <= 0.1)
    tpCheck("viz song: silence lies flat", tpVizTop(still, 64) < 0.001)
    ' a loud spot is there at once, and sinks away
    st = pbVizFrame(tpVizRun(0.05, 20), 0.1, true, 1.0)
    tpCheck("viz song: up at once", tpVizTop(st, 64) > 0.5)
    tpCheck("viz song: a jump is a beat", st.beat > 0.9)
    before = tpVizTop(st, 64)
    st = pbVizFrame(st, 0.1, true, 0.0)
    tpCheck("viz song: down with a tail", tpVizTop(st, 64) < before and tpVizTop(st, 64) > before * 0.3)
    ' it stands still with the song
    held = pbVizState()
    held.Append({ level: 0.4, timeSec: 7.5 })
    held.bands[3] = 0.33
    held = pbVizFrame(held, 0.1, false, 0.9)
    tpCheck("viz song: paused with it", held.bands[3] > 0.32 and held.bands[3] < 0.34 and held.timeSec = 7.5 and held.level < 0.5)
    ' rings go on from where they are when it gets louder
    ring = tpVizRun(0.0, 100)
    was = ring.phase
    ring = pbVizFrame(ring, 0.1, true, 1.0)
    tpCheck("viz song: no jump of the rings", ring.phase > was and ring.phase - was < 0.06)
    ' the node says where it is twice a second
    seen = { posMs: -1&, atMs: 0& }
    tpEq("viz clock: what the node says", pbVizPos(seen, 5000&, 100000&), 5000&)
    tpEq("viz clock: goes on between", pbVizPos(seen, 5000&, 100300&), 5300&)
    tpEq("viz clock: told again", pbVizPos(seen, 5500&, 100500&), 5500&)
    tpEq("viz clock: not far on its own", pbVizPos(seen, 5500&, 190000&), 6500&)
end sub

' The music More rows' pure halves: the info type map and
' the visualizer's idle-synthesis frame math. (the radio
' and the adventure are in test_radio.brs)
sub tpTestMusicMore()
    ' --- info type map ---
    art = "http://h/api/library/v2/artwork/album/"
    tpCheck("a song knows its album", pbSongAlbum({ itemType: "track", parentId: "12", artwork: "" }) = "12")
    tpCheck("or its cover does", pbSongAlbum({ itemType: "track", parentId: "", artwork: art + "34?size=thumb" }) = "34" and pbSongAlbum({ itemType: "track", artwork: art + "34" }) = "34")
    tpCheck("and else there's no page", pbSongAlbum({ itemType: "track", parentId: "", artwork: "http://h/cover.jpg" }) = "" and pbSongAlbum({ itemType: "track", parentId: "x", artwork: invalid }) = "" and pbSongAlbum({ itemType: "track", parentId: "12", artwork: "", missing: true }) = "" and pbSongAlbum({ itemType: "podcast_episode", parentId: "12", artwork: "" }) = "" and pbSongAlbum(invalid) = "")
    tpCheck("info server types", pbInfoServerType("track") = "track" and pbInfoServerType("song") = "track" and pbInfoServerType("podcast") = "podcast_episode" and pbInfoServerType("tv_episode") = "episode" and pbInfoServerType("home_video") = "home" and pbInfoServerType("show") = "" and pbInfoServerType(" Track ") = "track")
    tpCheck("info watched gate", pbInfoCanWatch("audiobook") and pbInfoCanWatch("podcast_episode") and not pbInfoCanWatch("track"))
    ' --- visualizer ---
    tpTestVizSong()
    themes = pbVizThemes()
    tpCheck("viz themes subset in android order", themes.Count() = 3 and themes[0].id = "barscope" and themes[0].label = "Barscope" and themes[1].id = "tunnel" and themes[1].label = "Tunnel" and themes[2].id = "dotplane" and themes[2].label = "Dot Plane")
    shows = pbMusicVisuals()
    tpCheck("now playing shows the cover or a theme", shows.Count() = 4 and shows[0].id = "cover" and shows[1].id = "barscope" and shows[3].id = "dotplane")
    tpEq("its place: a theme", pbMusicVisualIdx("tunnel"), 2)
    tpEq("its place: unknown is the cover", pbMusicVisualIdx("aurora"), 0)
    tpEq("the next one", pbMusicVisualNext("cover"), "barscope")
    tpEq("after the last comes the cover", pbMusicVisualNext("dotplane"), "cover")
    st = pbVizState()
    tpCheck("viz state shape", st.bands.Count() = 64 and st.peaks.Count() = 56 and st.beat = 0.0)
    st = pbVizFrame(st, 0.1, true, -1.0)
    inRange = true
    for each b in st.bands
        if b < 0.0 or b > 0.37 then inRange = false
    end for
    tpCheck("viz frame bands ease into the idle range", inRange and st.bands[2] > 0.0)
    tpCheck("viz frame metrics", st.energy = 0.22 and st.bass = st.bands[2] and st.mid = st.bands[24] and st.treble = st.bands[50])
    tpCheck("viz clock advances", st.timeSec > 0.09 and st.timeSec < 0.11)
    st2 = pbVizFrame(pbVizState(), 5.0, true, -1.0)
    tpCheck("viz dt clamps", st2.timeSec > 0.09 and st2.timeSec < 0.11)
    st3 = pbVizState()
    st3.beat = 1.0
    st3 = pbVizFrame(st3, 0.1, true, -1.0)
    tpCheck("viz beat decays", st3.beat > 0.7 and st3.beat < 0.8)
    st4 = pbVizState()
    for i = 0 to 30
        st4 = pbVizFrame(st4, 0.1, true, -1.0)
    end for
    peaksOk = true
    for i = 0 to 55
        if st4.peaks[i] < st4.bands[(i * 64) \ 56] - 0.001 then peaksOk = false
        if st4.peaks[i] > 0.37 then peaksOk = false
    end for
    tpCheck("viz peaks ride at or above their bands", peaksOk)
end sub

' the scrubber's bars from the song's real levels, and
' the lyrics on the audio face (WaveformBars.kt and
' LyricsLrc.kt's rules)
sub tpTestWaveAndLyrics()
    ph = pbWavePlaceholder(76)
    tpEq("wave placeholder: count", ph.Count(), 76)
    tpEq("wave placeholder: even and quiet", ph[40], 0.3)
    ' a loud stretch in the middle of quiet: the middle bar is the loudest
    levels = []
    for i = 0 to 199
        if i >= 90 and i < 110 then levels.Push(255) else levels.Push(40)
    end for
    bars = pbWaveFromLevels(levels, 76)
    tpEq("wave: count", bars.Count(), 76)
    tpEq("wave: the loud stretch is full height", bars[38], 1.0)
    tpCheck("wave: a quiet stretch is low but visible", bars[2] >= 0.14 and bars[2] < 0.2)
    ' a single loud level inside a bar's stretch still shows (peak, not average)
    spike = []
    for i = 0 to 199
        spike.Push(10)
    end for
    spike[101] = 200
    sb = pbWaveFromLevels(spike, 20)
    tpEq("wave: a beat between quiet shows", sb[10], 1.0)
    tpCheck("wave: silence draws nothing", pbWaveFromLevels([0, 0, 0], 10) = invalid)
    tpCheck("wave: no levels draws nothing", pbWaveFromLevels([], 10) = invalid)
    tpCheck("wave: not an array", pbWaveFromLevels(invalid, 10) = invalid)
    ' the device's ParseJSON gives floats: still read
    lv = pbParseWaveLevels(ParseJSON("{""analysis"":{""waveform"":[1,2.0,255]}}"))
    tpEq("wave levels: read", lv.Count(), 3)
    tpCheck("wave levels: not analysed", pbParseWaveLevels(ParseJSON("{""analysis"":null}")) = invalid)
    tpCheck("wave levels: empty", pbParseWaveLevels(ParseJSON("{""analysis"":{""waveform"":[]}}")) = invalid)
    tpEq("wave path", pbWavePath("42"), "/api/analysis/track/42?now=1")

    tpEq("lyrics path", pbLyricsPath("42"), "/api/player/lyrics/track/42")
    tpEq("lyrics best: enhanced first", pbLyricsBest({ enhanced: "[00:01.00]<00:01.00>a", synced: "[00:01.00]a" }), "[00:01.00]<00:01.00>a")
    tpEq("lyrics best: blank skipped", pbLyricsBest({ enhanced: "  ", synced: "[00:01.00]a" }), "[00:01.00]a")
    tpEq("lyrics best: none", pbLyricsBest({ plain: invalid }), "")

    lrc = "[ti:Song]" + chr(10) + "[00:12.50]First line" + chr(13) + chr(10) + "[00:20.00][01:00.00]The chorus" + chr(10) + "[00:30.00]" + chr(10) + "[00:40.00]Third"
    L = pbParseLrc(lrc)
    tpEq("lrc: tags and pauses dropped, chorus twice", L.Count(), 4)
    tpEq("lrc: first ms", L[0].ms, 12500)
    tpEq("lrc: first text (no CR)", L[0].text, "First line")
    tpEq("lrc: chorus first stamp", L[1].text, "The chorus")
    tpEq("lrc: sorted, chorus again last", L[3].ms, 60000)
    tpEq("lrc: sorted third", L[2].text, "Third")
    ' [offset:+500]: half a second sooner
    O = pbParseLrc("[offset:+500]" + chr(10) + "[00:10.00]a" + chr(10) + "[00:00.20]b")
    tpEq("lrc offset: sooner", O[1].ms, 9500)
    tpEq("lrc offset: never below zero", O[0].ms, 0)
    ' a translation on the same stamp is the line's sub
    T = pbParseLrc("[00:05.00]Hola" + chr(10) + "[00:05.00]Hello" + chr(10) + "[00:09.00]Adios")
    tpEq("lrc sub: one line", T.Count(), 2)
    tpEq("lrc sub: text", T[0].text, "Hola")
    tpEq("lrc sub: translation", T[0].sub, "Hello")
    ' word stamps, duet voices and backing vocals
    W = pbParseLrc("[00:01.00]v2: <00:01.00>Hello <00:01.50>there [bg: <00:02.00>ooh]")
    tpEq("lrc words: plain line", W[0].text, "Hello there")
    tpCheck("lrc words: second voice", W[0].v2)
    tpEq("lrc words: backing vocals", W[0].bg, "ooh")
    ' a byte-order mark doesn't hide the first stamp
    B = pbParseLrc(chr(65279) + "[00:03.00]x")
    tpEq("lrc bom: kept", B.Count(), 1)
    ' no stamps: plain, unsynced
    P = pbParseLrc("Line one" + chr(10) + chr(10) + "Line two")
    tpEq("lrc plain: lines", P.Count(), 2)
    tpEq("lrc plain: no time", P[0].ms, -1)
    tpEq("lrc empty", pbParseLrc("").Count(), 0)

    tpEq("lyric index: before the first", pbLyricIndex(L, 1000), -1)
    tpEq("lyric index: on a stamp", pbLyricIndex(L, 12500), 0)
    tpEq("lyric index: between", pbLyricIndex(L, 25000), 1)
    tpEq("lyric index: past the end", pbLyricIndex(L, 999999), 3)
    tpEq("lyric index: plain lyrics never sing", pbLyricIndex(P, 5000), -1)
    tpEq("lyric window: start", pbLyricWindow(20, 0, 5), 0)
    tpEq("lyric window: centred", pbLyricWindow(20, 10, 5), 8)
    tpEq("lyric window: end", pbLyricWindow(20, 19, 5), 15)
    tpEq("lyric window: short song", pbLyricWindow(3, 2, 5), 0)
end sub

' CH - / CH + inside the player (onSurfChannel)
sub tpTestSurf()
    data = ParseJSON("{""channels"":[{""id"":""a"",""name"":""FOX 2"",""guide_number"":""2.1""},{""id"":""b"",""name"":""KSDK"",""guide_number"":null},{""id"":"""",""name"":""no id""},{""id"":""c"",""name"":""PBS"",""guide_number"":""9""}]}")
    L = pbLiveSurfList(data)
    tpEq("surf list: channels without an id are skipped", L.Count(), 3)
    tpEq("surf list: number up to the dot", L[0].number, 2)
    tpEq("surf list: no number is its place", L[1].number, 2)
    tpEq("surf list: plain number", L[2].number, 9)
    tpEq("surf: next", pbSurfIndex(L, "a", 1), 1)
    tpEq("surf: previous wraps to the last", pbSurfIndex(L, "a", -1), 2)
    tpEq("surf: next wraps to the first", pbSurfIndex(L, "c", 1), 0)
    tpEq("surf: from a channel not listed, + is the first", pbSurfIndex(L, "zz", 1), 0)
    tpEq("surf: from a channel not listed, - is the last", pbSurfIndex(L, "zz", -1), 2)
    tpEq("surf: one channel goes nowhere", pbSurfIndex([L[0]], "a", 1), -1)
    tpEq("surf list: bad answer", pbLiveSurfList(invalid).Count(), 0)
    p = pbSurfPlayable(L[2], "http://s/api/live/stream/c/index.m3u8", "")
    tpEq("surf playable: type", p.itemType, "live_tv")
    tpCheck("surf playable: live guide item", p.isLiveGuide and p.isVideo)
    tpEq("surf playable: the guide's id for it", p.channelId, "livetv:c")
    tpEq("surf playable: subtitle", p.subtitle, "LIVE · CH 9 PBS")
end sub

' "how was it?" at the end (EndRating.kt / StarMath)
sub tpTestRateAtEnd()
    credits = [{ kind: "credits", label: "", startMs: 6000000&, endMs: 6300000&, postStartMs: 6200000&, postEndMs: 6250000& }]
    tpCheck("rate moment: before the credits", not pbRateMoment("movie", false, credits, 5000000&, false))
    tpCheck("rate moment: at the credits", pbRateMoment("movie", false, credits, 6000000&, false))
    tpCheck("rate moment: never over the scene after them", not pbRateMoment("movie", false, credits, 6210000&, false))
    tpCheck("rate moment: at the end", pbRateMoment("episode", false, [], 100&, true))
    tpCheck("rate moment: no marker, not yet the end", not pbRateMoment("movie", false, [], 99999&, false))
    tpCheck("rate moment: never live", not pbRateMoment("movie", true, credits, 6000000&, true))
    tpCheck("rate moment: not a track", not pbRateMoment("track", false, [], 0&, true))

    soc = pbRateSocial(ParseJSON("{""enabled"":true,""prefs"":{""rate_prompt"":true}}"))
    off = pbRateSocial(ParseJSON("{""enabled"":true,""prefs"":{""rate_prompt"":false}}"))
    guest = pbRateSocial(ParseJSON("{""enabled"":false}"))
    unrated = pbParseTitleRating(ParseJSON("{""rating"":null,""can"":{""rate"":true}}"))
    rated = pbParseTitleRating(ParseJSON("{""rating"":4.26,""can"":{""rate"":true}}"))
    kid = pbParseTitleRating(ParseJSON("{""rating"":null,""can"":{""rate"":false}}"))
    tpEq("rating: snapped to halves", rated.stars, 4.5)
    tpEq("show: rated already", pbRateShow(soc, false, rated, invalid), "gave")
    tpEq("show: the server asks", pbRateShow(soc, false, unrated, true), "ask")
    tpEq("show: the server didn't ask", pbRateShow(soc, false, unrated, false), "none")
    tpEq("show: don't ask me", pbRateShow(off, false, rated, true), "none")
    tpEq("show: the guest", pbRateShow(guest, false, unrated, true), "none")
    tpEq("show: a watch party", pbRateShow(soc, true, unrated, true), "none")
    tpEq("show: a profile that can't rate", pbRateShow(soc, false, kid, true), "none")
    tpCheck("ask server: only with no rating yet", pbRateAskServer(soc, false, unrated) and not pbRateAskServer(soc, false, rated))

    tpEq("star key: right from empty", pbStarKey(0.0, true), 0.5)
    tpEq("star key: right stops at 5", pbStarKey(5.0, true), 5.0)
    tpEq("star key: left a half", pbStarKey(3.0, false), 2.5)
    tpEq("star key: left below a half clears", pbStarKey(0.5, false), 0.0)
    tpEq("star key: left on empty isn't ours", pbStarKey(0.0, false), -1.0)
    tpEq("star text: whole", pbStarText(4.0), "4")
    tpEq("star text: half", pbStarText(3.5), "3.5")

    it = { itemType: "movie", itemId: "42", title: "Heat", subtitle: "1995", artwork: "", parentId: "" }
    tpEq("rating path", pbRatingPath("movie", "42"), "/api/player/ratings/movie/42")
    body = ParseJSON(pbRatingBody(3.5, it))
    tpEq("rating body: stars", body.rating, 3.5)
    tpEq("rating body: meta", body.meta.title, "Heat")
    pr = ParseJSON(pbRatePromptBody(it))
    tpCheck("prompt body: at the end", pr.at_end = true and pr.item_type = "movie" and pr.item_id = "42")
    tpCheck("prompt asks", pbRatePromptAsks(ParseJSON("{""ask"":true,""item_type"":""movie"",""item_id"":""42""}")))
    tpCheck("prompt: a yes without a title is a no", not pbRatePromptAsks(ParseJSON("{""ask"":true}")))
end sub

' how loud it plays (volumelogic)
function tpVol(want as integer, most as integer) as object
    v = volState()
    volNewItem(v)
    v.want = want
    if want > 0 then v.kept = want
    v.most = most
    v.known = true
    return v
end function

sub tpTestVolume()
    v = tpVol(100, 150)
    tpEq("volume: left", volNext(v, -1), 95)
    tpEq("volume: right", volNext(v, 1), 105)
    v.want = 150
    tpEq("volume: stops at the top", volNext(v, 1), 150)
    v.want = 5
    tpEq("volume: down to silent", volNext(v, -1), 0)
    v.want = 0
    tpEq("volume: silent is the end", volNext(v, -1), 0)
    tpEq("volume: up from silent", volNext(v, 1), 5)
    v.want = 73
    tpEq("volume: onto the fives, down", volNext(v, -1), 70)
    tpEq("volume: onto the fives, up", volNext(v, 1), 75)
    old = tpVol(80, 0)
    tpEq("volume: only silent, left", volNext(old, -1), 0)
    tpEq("volume: only silent, right does nothing", volNext(old, 1), 80)
    old.want = 0
    tpEq("volume: only silent, back", volNext(old, 1), 80)
    old.known = false
    old.want = 80
    tpEq("volume: not before the address is in", volNext(old, -1), 80)

    tpEq("volume: made at what's asked for", volGain(tpVol(80, 150)), 80)
    tpEq("volume: never above what the server makes", volGain(tpVol(150, 120)), 120)
    tpEq("volume: an older server plays the file", volGain(tpVol(80, 0)), 100)
    v = tpVol(80, 150)
    v.want = 0
    tpEq("volume: silent keeps the stream it comes back to", volGain(v), 80)
    v.failed = true
    tpEq("volume: given up plays the file", volGain(v), 100)

    v = tpVol(80, 150)
    tpCheck("volume: another one is waited for", volWaiting(v))
    v.loaded = 80
    tpCheck("volume: it's there", not volWaiting(v))
    v.busy = true
    tpCheck("volume: still starting", volWaiting(v))
    v.busy = false
    v.want = 0
    v.loaded = 100
    tpCheck("volume: silent waits for nothing", not volWaiting(v))

    v = tpVol(0, 150)
    tpCheck("silent: at 0", volSilent(v))
    v.kept = 80
    v.loaded = 80
    v.want = 60
    v.hush = true
    tpCheck("silent: on the way up to another volume", volSilent(v))
    v.busy = true
    v.loaded = 60
    tpCheck("silent: until that stream plays", volSilent(v))
    v.busy = false
    tpCheck("silent: then it's heard", not volSilent(v))
    v.want = 40
    tpCheck("silent: a later change is heard all the way", not volSilent(v))
    v.hush = true
    v.failed = true
    v.loaded = 100
    tpCheck("silent: never stuck when it can't be made", not volSilent(v))

    v = tpVol(80, 150)
    v.failed = true
    v.only = true
    v.hush = true
    v.busy = true
    v.loaded = 80
    v.triedMs = 5&
    v.dueMs = 5&
    volNewItem(v)
    tpCheck("volume: the next item starts clean", not v.failed and not v.only and not v.hush and not v.busy and not v.known and v.loaded = 100 and v.most = 0 and v.triedMs = 0& and v.dueMs = 0&)
    tpEq("volume: and keeps the volume", v.want, 80)

    tpCheck("error: a fresh address first", not volGivesUp(v, 1000000&))
    v.triedMs = 1000000&
    tpCheck("error: again at once gives up", volGivesUp(v, 1020000&))
    tpCheck("error: an hour later it's asked again", not volGivesUp(v, 4600000&))

    u = "http://h:8008/api/player/token-transcode/movie/42?ct=T"
    tpEq("volume url: 100 is none", volUrl(u, 100), u)
    tpEq("volume url: 80", volUrl(u, 80), u + "&gain=80")
    tpEq("volume url: another", volUrl(u + "&gain=80", 120), u + "&gain=120")
    tpEq("volume url: back to 100", volUrl(u + "&gain=80", 100), u)
    tpEq("volume url: as hls", pbTokenHlsUrl(volUrl(u, 80)), "http://h:8008/api/player/token-transcode/movie/42/index.m3u8?ct=T&gain=80")

    p = pbParsePlayable(ParseJSON("{""mode"":""stream"",""stream_url"":""/a"",""stream_transcode_url"":""/t"",""token_transcode_hls"":true,""gain_max"":150}"))
    tpEq("playable: how loud it goes", p.gainMax, 150)
    p = pbParsePlayable(ParseJSON("{""mode"":""stream"",""stream_url"":""/a"",""stream_transcode_url"":""/t"",""token_transcode_hls"":true}"))
    tpEq("playable: an older server", p.gainMax, 0)
    p = pbParsePlayable(ParseJSON("{""mode"":""stream"",""stream_url"":""/a"",""token_transcode_hls"":true,""gain_max"":150}"))
    tpEq("playable: no converter address, no volume", p.gainMax, 0)
end sub

' a song on a server that makes its sound
function tpSound(eq as string, level as boolean) as object
    v = tpVol(100, 150)
    v.bands = true
    v.levels = true
    v.eq = eq
    v.level = level
    return v
end function

function tpCurve(on as boolean, preset as string, custom as string) as string
    return volEq({ eq_enabled: on, eq_preset: preset, eq_custom: custom })
end function

' the equalizer and the even loudness, made by the server like a volume
sub tpTestSound()
    tpEq("eq: a preset", tpCurve(true, "bass", ""), "6,4,0,0,0")
    tpEq("eq: down and halves", tpCurve(true, "custom", "-2.5,0.5,10.0,-12.0,0.0"), "-2.5,0.5,10,-12,0")
    tpEq("eq: off", tpCurve(false, "bass", ""), "")
    tpEq("eq: flat is none", tpCurve(true, "flat", ""), "")
    tpEq("eq: a flat curve of your own is none", tpCurve(true, "custom", "0.0,0.0,0.0,0.0,0.0"), "")

    v = tpSound("", false)
    tpCheck("sound: nothing asked for, the file plays untouched", not volAside(v) and not volOff(v) and not volMade(v))
    v = tpSound("6,4,0,0,0", false)
    tpEq("sound: a curve", volSound(v), "eq=6,4,0,0,0")
    tpCheck("sound: a curve is made by the server", volAside(v) and volOff(v) and volWaiting(v))
    v.made = "eq=6,4,0,0,0"
    tpCheck("sound: it's there", not volOff(v) and not volWaiting(v) and volMade(v))
    v.eq = "4,2,-1,2,4"
    tpCheck("sound: another curve isn't", volOff(v))
    v.eq = ""
    tpCheck("sound: off again goes back to the file", volOff(v) and not volAside(v))
    v = tpSound("", true)
    tpEq("sound: even loudness", volSound(v), "level=1")
    v = tpSound("1,0,0,0,0", true)
    tpEq("sound: both", volSound(v), "eq=1,0,0,0,0&level=1")
    v.bands = false
    tpEq("sound: only what the server can", volSound(v), "level=1")
    v.levels = false
    tpCheck("sound: an older server gets nothing", volSound(v) = "" and not volAside(v) and not volOff(v))
    v = tpSound("6,4,0,0,0", true)
    v.failed = true
    tpCheck("sound: given up plays the file", not volAside(v) and volSound(v) = "")
    v = tpSound("6,4,0,0,0", true)
    v.made = "eq=6,4,0,0,0&level=1"
    volNewItem(v)
    tpCheck("sound: the next song starts clean and keeps the pick", v.made = "" and not v.bands and not v.levels and v.eq = "6,4,0,0,0" and v.level)
    v = tpVol(80, 150)
    v.loaded = 80
    tpCheck("sound: a volume is made too", volAside(v) and volMade(v) and not volOff(v))
    v.want = 0
    v.eq = "6,4,0,0,0"
    v.bands = true
    tpCheck("sound: muted waits for the sound to come back", not volWaiting(v))

    u = "http://h:8008/api/player/token-transcode/track/42?ct=T"
    v = tpSound("6,4,0,0,0", true)
    tpEq("sound url: both", volStreamUrl(u, v), u + "&eq=6,4,0,0,0&level=1")
    v.want = 80
    v.kept = 80
    tpEq("sound url: with a volume", volStreamUrl(u, v), u + "&gain=80&eq=6,4,0,0,0&level=1")
    tpEq("sound url: another curve in its place", volStreamUrl(u + "&gain=50&eq=1,1,1,1,1&level=1", tpSound("0,0,0,0,3", false)), u + "&eq=0,0,0,0,3")
    tpEq("sound url: nothing left", volStreamUrl(u + "&gain=50&eq=1,1,1,1,1&level=1", tpSound("", false)), u)
    tpEq("sound url: as hls", pbTokenHlsUrl(volStreamUrl(u, tpSound("6,4,0,0,0", false))), "http://h:8008/api/player/token-transcode/track/42/index.m3u8?ct=T&eq=6,4,0,0,0")

    head = "{""mode"":""stream"",""stream_url"":""/a"",""stream_transcode_url"":""/t"",""token_transcode_hls"":true,""gain_max"":150"
    p = pbParsePlayable(ParseJSON(head + ",""eq_bands"":[60,230,910,3600,14000],""levels"":true}"))
    tpCheck("playable: the server makes a song's sound", p.eqBands and p.levels)
    p = pbParsePlayable(ParseJSON(head + "}"))
    tpCheck("playable: an older server doesn't", not p.eqBands and not p.levels)
    p = pbParsePlayable(ParseJSON(head + ",""eq_bands"":[100,1000,10000],""levels"":false}"))
    tpCheck("playable: other bands than ours aren't sent a curve", not p.eqBands and not p.levels)
    p = pbParsePlayable(ParseJSON("{""mode"":""stream"",""stream_url"":""/a"",""eq_bands"":[60,230,910,3600,14000],""levels"":true}"))
    tpCheck("playable: no converter address, no sound", not p.eqBands and not p.levels)
end sub

sub tpTestSoundWords()
    song = tpItem("track", "42")
    song.missing = false
    line = "Changes how music sounds on this device."
    v = tpSound("", false)
    tpEq("sheet: what it does", volSoundNote(v, song, true), line)
    v.known = false
    tpEq("sheet: before the address is in", volSoundNote(v, song, true), line)
    v = tpVol(100, 150)
    v.eq = "6,4,0,0,0"
    tpEq("sheet: an older server", volSoundNote(v, song, true), "To use it, update your server.")
    v = tpSound("6,4,0,0,0", false)
    tpEq("sheet: on its way", volSoundNote(v, song, true), "One moment…")
    tpEq("sheet: paused", volSoundNote(v, song, false), "It changes when you play on.")
    v.made = volSound(v)
    tpEq("sheet: it's there", volSoundNote(v, song, true), line)
    v.failed = true
    tpEq("sheet: couldn't be made", volSoundNote(v, song, true), "This song's sound can't be changed. It plays as it is.")
    pod = tpItem("podcast_episode", "7")
    pod.missing = false
    tpEq("sheet: not a song", volSoundNote(tpVol(100, 150), pod, true), "Only songs in your library can be changed.")
    song.missing = true
    tpEq("sheet: a song from the web", volSoundNote(tpVol(100, 0), song, true), "Only songs in your library can be changed.")
    song.missing = false
    v = tpSound("6,4,0,0,0", true)
    prefs = { eq_enabled: true, eq_preset: "bass", eq_custom: "", even_loudness: true }
    tpEq("chips: only what's heard", volSoundChips(v, prefs).Count(), 0)
    v.made = volSound(v)
    chips = volSoundChips(v, prefs)
    tpCheck("chips: both", chips.Count() = 2 and chips[0] = "EQ · Bass boost" and chips[1] = "Even loudness")
    v.made = "level=1"
    tpCheck("chips: even loudness alone", volSoundChips(v, prefs).Count() = 1 and volSoundChips(v, prefs)[0] = "Even loudness")
    tpEq("menu: both", volSoundMenu(prefs), "On · Even loudness")
    prefs.eq_enabled = false
    tpEq("menu: one", volSoundMenu(prefs), "Even loudness")
    prefs.even_loudness = false
    tpEq("menu: off", volSoundMenu(prefs), "Off")
    tpEq("volume row: with a curve 100 is only the volume", volNote(tpMade(), song, true), "100% is the song's own volume. OK mutes.")
    tpEq("gave up: a volume", volFailWords(tpVol(80, 150)), "Couldn't change this one's volume. It plays at 100%.")
    tpEq("gave up: a curve", volFailWords(tpSound("6,4,0,0,0", false)), "Couldn't change how this one sounds. It plays as it is.")
end sub

' a film whose sound this server makes
function tpFilm(even as string, voices as boolean, level as boolean) as object
    v = tpVol(100, 150)
    v.kind = "video"
    v.films = true
    v.speakers = 6
    v.measured = true
    v.even = even
    v.voices = voices
    v.filmLevel = level
    return v
end function

sub tpTestFilmSound()
    tpEq("film: as it is", volSound(tpFilm("", false, false)), "")
    tpCheck("film: and nothing to do", not volAside(tpFilm("", false, false)) and not volOff(tpFilm("", false, false)))
    tpEq("film: evened", volSound(tpFilm("on", false, false)), "even=on")
    tpEq("film: at night", volSound(tpFilm("night", false, false)), "even=night")
    tpEq("film: voices", volSound(tpFilm("", true, false)), "voices=1")
    tpEq("film: both", volSound(tpFilm("night", true, false)), "even=night&voices=1")
    tpEq("film: one level", volSound(tpFilm("", false, true)), "level=1")
    tpEq("film: one level with voices", volSound(tpFilm("", true, true)), "voices=1&level=1")
    tpEq("film: evened needs no level", volSound(tpFilm("on", false, true)), "even=on")
    v = tpFilm("", false, true)
    v.measured = false
    tpEq("film: never measured, no level", volSound(v), "")
    ' a receiver that decodes the dolby itself
    v = tpFilm("", false, true)
    v.receiver = true
    tpEq("film: a level alone leaves a receiver its dolby", volSound(v), "")
    v.speakers = 0
    tpEq("film: nobody knows the speakers, still its dolby", volSound(v), "")
    v.speakers = 2
    tpEq("film: two speakers have none to lose", volSound(v), "level=1")
    v.speakers = 6
    v.even = "on"
    tpEq("film: asked for by hand it's evened anyway", volSound(v), "even=on")
    v = tpFilm("on", true, true)
    v.films = false
    tpCheck("film: an older server gets nothing", volSound(v) = "" and not volAside(v) and not volOff(v))
    v = tpFilm("on", true, false)
    v.eq = "6,4,0,0,0"
    v.level = true
    v.bands = true
    v.levels = true
    tpEq("film: the music's curve isn't a film's", volSound(v), "even=on&voices=1")
    v = tpSound("6,4,0,0,0", false)
    v.films = true
    v.even = "on"
    v.voices = true
    tpEq("film: and a song isn't evened like a film", volSound(v), "eq=6,4,0,0,0")
    v = tpFilm("on", false, false)
    tpCheck("film: asked for and not there yet", volAside(v) and volOff(v) and volWaiting(v))
    v.made = volSound(v)
    tpCheck("film: there", volMade(v) and not volOff(v))
    v.even = ""
    tpCheck("film: off again goes back to the file", volOff(v) and not volAside(v))
    v = tpFilm("on", true, true)
    v.made = volSound(v)
    volNewItem(v)
    tpCheck("film: the next one starts clean and keeps the picks", v.made = "" and not v.films and not v.measured and v.speakers = 0 and v.even = "on" and v.voices and v.filmLevel)

    ' its address
    v = tpFilm("night", true, false)
    tpEq("film address: asked for", volStreamUrl("http://s/t/1.m3u8?ct=x", v), "http://s/t/1.m3u8?ct=x&even=night&voices=1")
    tpEq("film address: an old ask goes first", volStreamUrl("http://s/t/1.m3u8?ct=x&even=on&voices=1&level=1", v), "http://s/t/1.m3u8?ct=x&even=night&voices=1")
    tpEq("film address: and nothing stays", volStreamUrl("http://s/t/1.m3u8?ct=x&even=on&voices=1&level=1", tpFilm("", false, false)), "http://s/t/1.m3u8?ct=x")

    ' what it says
    film = tpItem("movie", "42")
    film.missing = false
    v = tpFilm("on", true, false)
    tpEq("film words: on its way", volNote(v, film, true), "One moment…")
    v.made = volSound(v)
    tpEq("film words: there", volNote(v, film, true), "100% is the film's own volume. OK mutes.")
    tpEq("film words: gave up", volFailWords(tpFilm("on", false, false)), "Couldn't change how this one sounds. It plays as it is.")
    v2 = tpVol(80, 150)
    v2.kind = "video"
    v2.level = true
    tpEq("film words: gave up on a volume", volFailWords(v2), "Couldn't change this one's volume. It plays at 100%.")
    q = pbParseQuality(ParseJSON("{""quality"":{""resolution"":""4K"",""hdr"":""HDR10"",""audio"":{""codec"":""TrueHD"",""channels"":""7.1"",""atmos"":true},""delivery"":""direct""}}"))
    v.only = true
    tpEq("film badges: no dolby that isn't there", tpBadgeTexts(volBadges(pbQualityBadges(q, false, ""), v)), "4K|HDR10|Even sound|Clear voices")
    v.loaded = 80
    v.want = 80
    tpEq("film badges: with a volume", tpBadgeTexts(volBadges(pbQualityBadges(q, false, ""), v)), "4K|HDR10|Volume 80%|Even sound|Clear voices")

    ' what the server says it can
    head = "{""mode"":""direct"",""stream_url"":""/a"",""stream_transcode_url"":""/t"",""token_transcode_hls"":true,""gain_max"":150"
    p = pbParsePlayable(ParseJSON(head + ",""film_sound"":{""channels"":6},""loudness"":{""lufs"":-27.1,""peak"":-1}}"))
    tpCheck("film playable: what it can", p.films and p.speakers = 6 and p.measured)
    p = pbParsePlayable(ParseJSON(head + ",""film_sound"":{""channels"":null},""loudness"":null}"))
    tpCheck("film playable: a file nobody measured", p.films and p.speakers = 0 and not p.measured)
    p = pbParsePlayable(ParseJSON(head + "}"))
    tpCheck("film playable: an older server", not p.films)
    p = pbParsePlayable(ParseJSON("{""mode"":""direct"",""stream_url"":""/a"",""film_sound"":{""channels"":6}}"))
    tpCheck("film playable: no converter address, no sound", not p.films)
end sub

function tpMade() as object
    v = tpSound("6,4,0,0,0", false)
    v.made = volSound(v)
    return v
end function

sub tpTestVolumeWords()
    film = tpItem("movie", "42")
    film.missing = false
    v = tpVol(100, 150)
    tpEq("row: 100", volLabel(volShown(v)), "100%")
    tpEq("row: words at 100", volNote(v, film, true), "100% is the original sound. OK mutes.")
    tpEq("chip: nothing at 100", volChip(v), "")
    v.want = 80
    tpEq("row: waiting", volNote(v, film, true), "One moment…")
    tpEq("row: waiting while paused", volNote(v, film, false), "It changes when you play on.")
    tpEq("chip: what plays, not what's asked for", volChip(v), "")
    v.loaded = 80
    tpEq("row: quieter", volNote(v, film, true), "Quieter than the original. OK mutes.")
    tpEq("chip: 80", volChip(v), "Volume 80%")
    v.want = 120
    v.loaded = 120
    tpEq("row: louder", volNote(v, film, true), "Louder than the original. OK mutes.")
    v.want = 0
    tpEq("row: silent", volLabel(volShown(v)), "Muted")
    tpEq("row: words when silent", volNote(v, film, true), "Muted. OK brings the sound back.")
    tpEq("chip: silent", volChip(v), "Muted")
    tpEq("small bar: silent", volParked(v, "Justice"), "Muted  ·  Justice")
    tpEq("small bar: silent, nobody's name", volParked(v, ""), "Muted")
    tpEq("small bar: anything else says nothing", volParked(tpVol(80, 150), "Justice"), "Justice")
    v = tpVol(80, 0)
    tpEq("row: shows what's heard", volShown(v), 100)
    tpEq("row: an older server", volNote(v, film, true), "To change the volume, update your server.")
    for each kind in ["live_tv", "podcast_episode", "game_watch", "trailer"]
        it = tpItem(kind, "7")
        it.missing = false
        tpHas("row: only silent, " + kind, volNote(v, it, true), "can only be muted")
    end for
    song = tpItem("track", "missing:x")
    song.missing = true
    tpHas("row: a song from the web", volNote(v, song, true), "can only be muted")
    v.most = 150
    v.failed = true
    tpHas("row: couldn't be made", volNote(v, film, true), "can only be muted")
    v = tpVol(80, 150)
    v.known = false
    tpEq("row: before the address is in", volNote(v, film, true), "One moment…")
    tpEq("row: and shows the kept volume", volShown(v), 80)

    q = pbParseQuality(ParseJSON("{""quality"":{""resolution"":""4K"",""hdr"":""HDR10"",""audio"":{""codec"":""TrueHD"",""channels"":""7.1"",""atmos"":true},""delivery"":""direct""}}"))
    v = tpVol(100, 150)
    tpEq("badges: 100 changes nothing", tpBadgeTexts(volBadges(pbQualityBadges(q, false, ""), v)), "4K|HDR10|Atmos|TrueHD 7.1|Direct")
    v.want = 0
    tpEq("badges: muted", tpBadgeTexts(volBadges(pbQualityBadges(q, false, ""), v)), "4K|HDR10|Atmos|TrueHD 7.1|Direct|Muted")
    v.want = 80
    v.loaded = 80
    v.only = true
    tpEq("badges: only the sound is made", tpBadgeTexts(volBadges(pbQualityBadges(q, false, ""), v)), "4K|HDR10|Volume 80%")
    v.only = false
    tpEq("badges: converted anyway", tpBadgeTexts(volBadges(pbQualityBadges(q, true, ""), v)), "4K|HDR10|Converted|Volume 80%")
end sub

' the node's own tracks: picked by its number, never by place
sub tpTestNodeTracks()
    own = [{ Track: "2", Language: "spa", Name: "#uniq:(1)" }, { Track: "3", Language: "eng", Name: "#uniq:English(2)" }, { Track: "4", Language: "eng", Name: "#uniq:Commentary (cast)(3)" }]
    tpEq("node track: its number", pbNodeTrackId(own[1]), "3")
    tpEq("node track: none", pbNodeTrackId(invalid), "")
    tpEq("node sub: its name", pbNodeSubId({ TrackName: "mkv/6", Language: "eng" }), "mkv/6")
    tpEq("node track: no title", pbNodeTrackLabel(own[0], 0), "Spanish")
    tpEq("node track: the title says the same", pbNodeTrackLabel(own[1], 1), "English")
    tpEq("node track: a title with brackets", pbNodeTrackLabel(own[2], 2), "English · Commentary (cast)")
    tpEq("node track: nothing known", pbNodeTrackLabel({ Track: "9", Language: "und" }, 4), "Track 5")
    tpEq("node sub: described", pbNodeTrackLabel({ TrackName: "mkv/6", Language: "", Description: "Signs" }, 0), "Signs")

    srv = pbParseServerTracks(ParseJSON("{""audio"":[{""index"":0,""language"":""spa"",""channels"":6,""codec"":""ac3""},{""index"":1,""language"":""eng"",""title"":""English"",""channels"":2,""codec"":""aac""},{""index"":2,""language"":""eng"",""title"":""Commentary"",""channels"":2,""codec"":""aac""}]}")).audio
    rows = pbNodeAudioRows(own, srv)
    tpEq("audio rows: the server's words", rows[0].label + "|" + rows[0].detail, "Spanish|5.1 · AC3")
    tpEq("audio rows: once is enough", rows[1].label, "English")
    rows = pbNodeAudioRows([own[1], own[2]], srv)
    tpEq("audio rows: another count, the node's words", rows[1].label + "|" + rows[1].detail, "English · Commentary (cast)|")

    tpEq("to the server: same place", pbServerAudioOf(own, 1, srv), 1)
    short = [own[1], own[2]]
    tpEq("to the server: a list that leaves one out", pbServerAudioOf(short, 0, srv), 1)
    tpEq("to the server: the second of its language", pbServerAudioOf(short, 1, srv), 2)
    tpEq("to the server: nothing picked", pbServerAudioOf(own, -1, srv), -1)
    tpEq("to the server: no list, its place", pbServerAudioOf(own, 2, []), 2)
    tpEq("to the node: the second of its language", pbNodeAudioOf(short, srv, 2), 1)
    tpEq("to the node: a language it doesn't have", pbNodeAudioOf(short, srv, 0), -1)
    tpEq("to the node: same place", pbNodeAudioOf(own, srv, 2), 2)
    tpEq("to the node: no list, its place", pbNodeAudioOf(own, [], 1), 1)
    ' the languages to start in, as the server says them
    tpCheck("pick: an older server has none", pbParsePick(invalid) = invalid and pbParsePlayable({ mode: "stream" }).pick = invalid)
    pick = pbParsePlayable(ParseJSON("{""mode"":""stream"",""pick"":{""audio"":1,""subtitle"":null,""burn"":null,""file_audio"":0,""audio_count"":3,""made"":false,""burned"":false}}")).pick
    tpEq("pick: audio", pick.audio, 1)
    tpCheck("pick: no subtitle", pick.subtitle = "" and pick.burn = -1 and pick.count = 3 and pick.fileAudio = 0)
    subs = pbParseServerSubs(ParseJSON("{""subtitles"":[{""id"":""s0"",""kind"":""image"",""language"":""eng""},{""id"":""s1"",""kind"":""text"",""language"":""eng""},{""id"":""x0"",""kind"":""text"",""external"":true,""language"":""de""}]}")).subs
    pick = pbParsePick(ParseJSON("{""audio"":0,""subtitle"":""x0"",""burn"":null}"))
    tpEq("pick: a subtitle drawn here", pbPickedTextSub(pick, subs).id, "x0")
    pick = pbParsePick(ParseJSON("{""audio"":0,""subtitle"":""s0"",""burn"":0}"))
    tpCheck("pick: a picture isn't", pbPickedTextSub(pick, subs) = invalid and pick.burn = 0)
    tpEq("pick: the node's second is s1", pbSubIdOfNodeSub(subs, 2, 1), "s1")
    tpEq("pick: other lists can't be matched", pbSubIdOfNodeSub(subs, 3, 1), "")
    tpEq("pick: told where", pbTrackPickPath({ itemType: "episode", itemId: "9", part: "12" }), "/api/player/track-pick/episode/9?part=12")
    tpEq("pick: told audio", pbAudioPickBody(2), "{""audio"":2}")
    tpEq("pick: told off", pbSubPickBody(""), "{""subtitle"":null}")
    tpEq("pick: told a subtitle", pbSubPickBody("s1"), "{""subtitle"":""s1""}")
    tpEq("search opens in your language", pbSubLangStart({ subtitle_language: "ger" }), "de")
    tpEq("search: one it doesn't have", pbSubLangStart({ subtitle_language: "is" }), "en")

    subs = pbParseServerSubs(ParseJSON("{""subtitles"":[{""id"":""s0"",""kind"":""text"",""language"":""eng""},{""id"":""s1"",""kind"":""image"",""language"":""eng""},{""id"":""x1"",""kind"":""text"",""external"":true}]}")).subs
    tpEq("burn: the node's second is s1", pbBurnOfNodeSub(subs, 2, 1), 1)
    tpEq("burn: words aren't burned", pbBurnOfNodeSub(subs, 2, 0), -1)
    tpEq("burn: another count can't be told", pbBurnOfNodeSub(subs, 3, 1), -1)
    tpEq("burn: nothing picked", pbBurnOfNodeSub(subs, 2, -1), -1)
end sub

' The quality badges (pbParseQuality + pbQualityBadges):
' the server's block read as it is, a fact it left out
' has no badge, and the converted badge follows what the
' screen really plays.
function tpBadgeTexts(badges as object) as string
    out = ""
    for i = 0 to badges.Count() - 1
        if i > 0 then out = out + "|"
        out = out + badges[i].text
    end for
    return out
end function

sub tpTestQualityBadges()
    full = pbParsePlayable(ParseJSON("{""url"":""/x"",""quality"":{""resolution"":""4K"",""hdr"":""Dolby Vision"",""audio"":{""codec"":""TrueHD"",""channels"":""7.1"",""atmos"":true},""delivery"":""direct""}}"))
    tpEq("badges: the whole block", tpBadgeTexts(pbQualityBadges(full.quality, false, "")), "4K|Dolby Vision|Atmos|TrueHD 7.1|Direct")
    tpEq("badges: hdr tone", pbQualityBadges(full.quality, false, "")[1].tone, "hdr")
    bare = pbParseQuality(ParseJSON("{""quality"":{""delivery"":""direct""}}"))
    tpEq("badges: only what is known", tpBadgeTexts(pbQualityBadges(bare, false, "")), "Direct")
    some = pbParseQuality(ParseJSON("{""quality"":{""resolution"":null,""hdr"":"""",""audio"":{""codec"":""AAC""},""delivery"":""direct""}}"))
    tpEq("badges: nulls and blanks have none", tpBadgeTexts(pbQualityBadges(some, false, "")), "AAC|Direct")
    tpCheck("badges: no block is invalid", pbParseQuality(ParseJSON("{""url"":""/x""}")) = invalid)
    tpEq("badges: older server, direct says nothing", tpBadgeTexts(pbQualityBadges(invalid, false, "")), "")
    tpEq("badges: older server, converting", tpBadgeTexts(pbQualityBadges(invalid, true, "")), "Converted")
    conv = pbParseQuality(ParseJSON("{""quality"":{""resolution"":""4K"",""delivery"":""converted"",""converted_to"":""H.264 · SDR""}}"))
    tpEq("badges: converted to what", tpBadgeTexts(pbQualityBadges(conv, true, "")), "4K|Converted · H.264 · SDR")
    tpEq("badges: a quality session's rung wins", tpBadgeTexts(pbQualityBadges(conv, true, "720p")), "4K|Converted · 720p")
    tpEq("badges: said direct, converting anyway", tpBadgeTexts(pbQualityBadges(bare, true, "")), "Converted")
end sub
