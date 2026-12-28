' test_visit.brs: a friend's place (vault.brs vt*, sidebarlogic.brs sbVisit*,
' homelogic.brs friend cards) and when a song counts (playerlogic.brs pbListen).
'
' Run from the harness directory:
'   ./run.sh ~/workspace/soulsync-roku/source/connect/codecs.brs \
'            ~/workspace/soulsync-roku/source/connect/iplabel.brs \
'            ~/workspace/soulsync-roku/source/connect/vault.brs \
'            ~/workspace/soulsync-roku/source/connect/verifier.brs \
'            ~/workspace/soulsync-roku/source/player/nodeutil.brs \
'            ~/workspace/soulsync-roku/source/player/homelogic.brs \
'            ~/workspace/soulsync-roku/source/player/sidebarlogic.brs \
'            ~/workspace/soulsync-roku/source/player/playerlogic.brs \
'            ~/workspace/soulsync-roku/source/player/spotlogic.brs \
'            ~/workspace/soulsync-roku/tests/test_visit.brs

sub tvCheck(st as object, name as string, ok as boolean)
    if ok
        st.pass = st.pass + 1
        print "PASS  "; name
    else
        st.fail = st.fail + 1
        print "FAIL  "; name
    end if
end sub

function tvIds(rows as object) as string
    out = ""
    for each r in rows
        if r.id <> "" then out = out + r.id + " "
    end for
    return out
end function

sub main()
    st = { pass: 0, fail: 0 }
    home = "https://h:8443"
    there = vtBase(home, 3)
    tvCheck(st, "a visit has an address of its own", there = "https://h:8443/api/friends/3")
    tvCheck(st, "no visit is home", vtBase(home, 0) = home)
    tvCheck(st, "the server behind a visit", vtHomeOf(there) = home and vtHomeOf(home) = home)
    for each p in ["/api/player/video-catalog", "/api/library/v2/albums?page=1", "/api/library/log-play", "/api/player/progress"]
        tvCheck(st, "theirs: " + p, vtBaseFor(there, p) = there)
    end for
    for each p in ["/api/player/settings", "/api/player/home-layout?device=a", "/api/devices/me", "/api/weather", "/api/library/log-play/eligible", "/api/player/notifications/read"]
        tvCheck(st, "yours: " + p, vtBaseFor(there, p) = home)
    end for
    ' not answered with your own, or their page would play the wrong songs
    for each p in ["/api/stats/cached?range=30d", "/api/podcasts/watchlist", "/api/audiobooks/library"]
        tvCheck(st, "never yours as theirs: " + p, vtBaseFor(there, p) = there)
    end for
    tvCheck(st, "at home nothing changes", vtBaseFor(home, "/api/player/settings") = home and vtBaseFor(home, "/api/stats/cached") = home)

    model = sbBuildModel({ hasProfile: true, profileName: "Ada", isAdmin: true, isGuest: true, visit: { name: "Bo", home: "Mine", movies: true, tv: false, music: false } })
    ids = tvIds(model.rows)
    tvCheck(st, "only what they share", ids = "profile search leavevisit /player /player/movies settings collapse ")
    tvCheck(st, "the way back is named", model.rows[2].label = "Back to Mine")
    tvCheck(st, "at home no way back", instr(1, tvIds(sbBuildModel({ hasProfile: true }).rows), "leavevisit") = 0)

    fs = sbParseFriends({ friends: [{ id: 3, name: "Bo", online: true }, { name: "x" }, { id: 0 }] })
    tvCheck(st, "friends parsed", fs.Count() = 1 and fs[0].id = 3 and fs[0].name = "Bo" and fs[0].online)
    tvCheck(st, "an older server has none", sbParseFriends(invalid).Count() = 0)

    ' copying home: asked of your own server
    tvCheck(st, "copies are asked at home", vtBaseFor(there, vtCopyPath(3)) = home and vtCopyPath(3) = "/api/friend-servers/3/copies")
    kinds = vtCopyKinds({ success: true, copies: "ask", kinds: ["movie", "episode"] })
    tvCheck(st, "a show comes as episodes", vtCopyOffers(kinds, "movie") and vtCopyOffers(kinds, "show") and vtCopyOffers(kinds, "episode"))
    tvCheck(st, "nothing they don't share", not vtCopyOffers(kinds, "album") and not vtCopyOffers(invalid, "movie"))
    tvCheck(st, "off is off, and so is no answer", vtCopyKinds({ copies: "off", kinds: ["movie"] }).Count() = 0 and vtCopyKinds(invalid).Count() = 0)
    q = chr(34)
    tvCheck(st, "a season in the body", vtCopyBody("show", "7", 1) = "{" + q + "kind" + q + ":" + q + "show" + q + "," + q + "id" + q + ":" + q + "7" + q + "," + q + "season" + q + ":1}")
    tvCheck(st, "no season, none sent", instr(1, vtCopyBody("movie", "7", -1), "season") = 0)
    words = {}
    p = vtCopyPress(words, "show", "7", -1)
    tvCheck(st, "a whole show asks twice", p.state = "sure" and not p.send)
    words[vtCopyKey("show", "7", -1)] = p.state
    tvCheck(st, "it says so", vtCopyDef(words, "show", "7", -1, "Copy").label = "Copy every episode?")
    p = vtCopyPress(words, "show", "7", -1)
    tvCheck(st, "the second press asks", p.state = "asking" and p.send)
    tvCheck(st, "a season or movie asks at once", vtCopyPress(words, "show", "7", 1).send and vtCopyPress(words, "movie", "2", -1).send)
    words[vtCopyKey("movie", "2", -1)] = vtCopyWord("success", { asked: 1, started: 0, refused: 0, have: 0 }, "Bo")
    d = vtCopyDef(words, "movie", "2", -1, "Copy")
    tvCheck(st, "asked, and not twice", d.label = "Asked Bo" and d.active and not vtCopyPress(words, "movie", "2", -1).send)
    words[vtCopyKey("movie", "2", -1)] = vtCopyWord("unreachable", invalid, "Bo")
    tvCheck(st, "a failed ask can be pressed again", vtCopyPress(words, "movie", "2", -1).send)
    tvCheck(st, "here already", vtCopyWord("success", { asked: 0, started: 0, refused: 0, have: 1 }, "Bo") = "On your server already")
    sh = sbVisitWith({ id: 3, name: "Bo" }, { movies: true, tv: false, music: "yes" })
    tvCheck(st, "shared", sh.movies and not sh.tv and not sh.music and sh.id = 3)

    pg = sbFriendPage("/player?visit=3&to=%2Fplayer%2Fmovies%2F12")
    tvCheck(st, "movie page", pg <> invalid and pg.destination = "MovieDetail" and pg.id = "12")
    pg = sbFriendPage("/player?visit=3&to=%2Fplayer%2Ftv%2F5%3Fseason%3D1")
    tvCheck(st, "show page", pg <> invalid and pg.destination = "ShowDetail" and pg.id = "5")
    tvCheck(st, "anything else is their home", sbFriendPage("/player?visit=3") = invalid and sbFriendPage("/player?visit=3&to=%2Fplayer%2Ftv") = invalid)

    items = hmParseContinueItems({ items: [{ item_type: "f3_movie", item_id: "12", position_seconds: 60, duration_seconds: 120, friend: { id: 3, name: "Bo" }, meta: { title: "Heat", subtitle: "at Bo", backdrop: "/api/friends/3/api/video/backdrop/movie/12", href: "/player?visit=3&to=%2Fplayer%2Fmovies%2F12" } }] })
    card = hmTvContinueCard(home, {}, {}, items[0], "cw")
    tvCheck(st, "a friend's card", card <> invalid and card.title = "Heat" and card.action.kind = "friend" and card.action.friend.id = 3)
    tvCheck(st, "with the friend's picture", card.backdropUrl = home + "/api/friends/3/api/video/backdrop/movie/12")

    li = pbListenNew(1)
    marks = ""
    for i = 1 to 200
        if i = 12 then li.playId = 7
        got = pbListenHear(li, 1000&, 200000&)
        if got <> "" then marks = marks + got + i.toStr() + " "
    end for
    tvCheck(st, "a song's two marks", marks = "log10 count100 ")
    li = pbListenNew(1)
    marks = ""
    for i = 1 to 300
        marks = marks + pbListenHear(li, 1000&, 200000&)
    end for
    tvCheck(st, "a play that wasn't kept is never counted", marks = "log")
    li = pbListenNew(1)
    tvCheck(st, "a stall isn't listening", pbListenHear(li, 90000&, 200000&) = "" and li.heardMs = 5000&)
    it = pbNormalizePlayable({ itemType: "track", itemId: "12", title: "A " + chr(34) + "B" + chr(34), subtitle: "Bo · Album", playlistId: "4" })
    body = ParseJson(pbLogPlayBody(it, 200000&))
    tvCheck(st, "the play's body", body <> invalid and body.track.artist = "Bo" and body.track.lib2_track_id = 12 and body.context.id = 4 and body.duration_ms = 200000)
    print "visit: "; st.pass; " passed, "; st.fail; " failed"
end sub
