' test_game_watch.brs — a roku only watches a live game:
' the live sessions list parses, a bad row is skipped,
' and the watch play request is the session's HLS
' stream as a live game_watch item.
sub main()
    data = { sessions: [
        { id: "abc", game_name: "Super Metroid", system_code: "snes", viewer_count: 2, boxart_url: "/api/games/art/x", hls_url: "/api/games/sessions/abc/hls/index.m3u8" },
        { game_name: "no id" },
        invalid,
        { id: "def", game_name: "Zelda", system_code: "gc", hls_url: "/api/games/sessions/def/hls/index.m3u8" }
    ] }
    games = utParseGameSessions(data)
    check("two sessions", games.Count() = 2)
    check("viewers", games[0].viewers = 2)
    check("no viewers reads 0", games[1].viewers = 0)
    req = utGameWatchPlayable("http://srv:8008", games[0])
    check("item type", req.itemType = "game_watch")
    check("stream url", req.streamUrl = "http://srv:8008/api/games/sessions/abc/hls/index.m3u8")
    check("art", req.artwork = "http://srv:8008/api/games/art/x")
    check("no art stays empty", utGameWatchPlayable("http://srv:8008", games[1]).artwork = "")
    check("a game watch is a video", pbIsVideoType("game_watch"))
    check("nothing saved", not pbSaveAllowed({}, req, 60000&, false))
    check("garbage reads empty", utParseGameSessions(invalid).Count() = 0 and utParseGameSessions({ sessions: "x" }).Count() = 0)
    check("retry first segment", pbGameRetryDelay(req.itemType, 0) = 1000)
    check("retry backs off", pbGameRetryDelay(req.itemType, 1) = 2500)
    check("bounded retry", pbGameRetryDelay(req.itemType, 2) = 0)
    check("ordinary video untouched", pbGameRetryDelay("movie", 0) = 0)
    print "DONE"
end sub

sub check(name as string, ok as boolean)
    if ok then print "ok   "; name else print "FAIL "; name
end sub
