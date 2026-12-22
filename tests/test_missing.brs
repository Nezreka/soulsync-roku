' test_missing.brs: desktop-harness tests for source/player/missinglogic.brs,
' songs of a playlist or a mix that aren't in the library.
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
'            ~/workspace/soulsync-roku/source/player/homelogic.brs \
'            ~/workspace/soulsync-roku/source/player/videologic.brs \
'            ~/workspace/soulsync-roku/source/player/musiclogic.brs \
'            ~/workspace/soulsync-roku/source/player/radiologic.brs \
'            ~/workspace/soulsync-roku/source/player/playerlogic.brs \
'            ~/workspace/soulsync-roku/source/player/missinglogic.brs \
'            ~/workspace/soulsync-roku/tests/test_missing.brs
' All files share one scope; this file's main() is the entry point.

function tzState() as object
    if m.tz = invalid then m.tz = { passed: 0, failed: 0 }
    return m.tz
end function

sub tzCheck(name as string, cond as boolean)
    st = tzState()
    if cond
        st.passed = st.passed + 1
        print "PASS "; name
    else
        st.failed = st.failed + 1
        print "FAIL "; name
    end if
end sub

sub tzEq(name as string, got as dynamic, want as dynamic)
    ok = false
    if got <> invalid and want <> invalid then ok = (got = want)
    if got = invalid and want = invalid then ok = true
    tzCheck(name, ok)
    if not ok
        print "   got:  "; got
        print "   want: "; want
    end if
end sub

' "1" is in the library, "-a" isn't
function tzQueue(names as object) as object
    out = []
    for each n in names
        if left(n, 1) = "-"
            out.Push(pbNormalizePlayable(mzItem({ title: n, artist: "x", album: "", durationMs: 0& }, "")))
        else
            out.Push(pbNormalizePlayable({ itemType: "track", itemId: n, title: n, subtitle: "x" }))
        end if
    end for
    return out
end function

function tzOrder(n as integer) as object
    out = []
    for i = 0 to n - 1
        out.Push(i)
    end for
    return out
end function

function tzHit(url as string, atMs as longinteger) as object
    return { url: url, clip: false, durationMs: 0&, image: "", atMs: atMs }
end function

sub main()
    tzTestAsk()
    tzTestAnswer()
    tzTestAhead()
    tzTestPass()
    st = tzState()
    print "MISSING: "; st.passed; " passed, "; st.failed; " failed"
end sub

sub tzTestAsk()
    tzCheck("the device may ask", mzOpen("http_error", 404))
    tzCheck("it may not", not mzOpen("http_error", 403))
    tzCheck("no answer is a no", not mzOpen("unreachable", 0) and not mzOpen("success", 200))
    songs = muParsePlaylistDetail(ParseJson("{""playlist"":{""id"":1,""name"":""P"",""songs"":[{""title"":""Here"",""artist"":""A"",""track_id"":5},{""title"":""Gone \""x\"""",""artist"":""Her"",""album"":""LP"",""duration_ms"":201000,""track_id"":null,""unplayable"":""missing""},{""title"":""Loud"",""artist"":""A"",""track_id"":null,""unplayable"":""explicit""},{""title"":"""",""artist"":""A"",""track_id"":null}]}}")).songs
    tzCheck("one that's here isn't looked for", not mzCanFind(songs[0]))
    tzCheck("one that isn't is", mzCanFind(songs[1]))
    tzCheck("not one the profile hides", not mzCanFind(songs[2]))
    tzCheck("nor one with no name", not mzCanFind(songs[3]))
    old = muParsePlaylistDetail(ParseJson("{""playlist"":{""id"":1,""name"":""P"",""songs"":[{""title"":""Gone"",""artist"":""Her"",""track_id"":null}]}}")).songs[0]
    tzCheck("an older server doesn't say why", old.unplayable = "" and mzCanFind(old))
    p = pbNormalizePlayable(mzItem(songs[1], "http://s/c.jpg"))
    tzCheck("it stands in the queue as a song", p.itemType = "track" and p.missing and not p.isVideo and p.artwork = "http://s/c.jpg")
    tzEq("known by its name", p.itemId, "missing:her|gone " + chr(34) + "x" + chr(34))
    tzEq("what's asked", mzBody(p), "{""title"":""Gone \""x\"""",""artist"":""Her"",""album"":""LP"",""duration_ms"":201000}")
    body = pbLogPlayBody(p, 1000&)
    tzCheck("a listen goes by its name", instr(1, body, """id"":""""") > 0 and instr(1, body, "lib2_track_id") = 0)
end sub

sub tzTestAnswer()
    hit = mzParse("success", ParseJson("{""success"":true,""key"":""k"",""url"":""/api/player/music/missing/k"",""stream_url"":""/api/player/music/missing/k?ct=1"",""clip"":true,""seconds"":30,""mime"":""audio/mpeg"",""image_url"":""http://i""}"), 10&)
    tzCheck("found", hit.url = "/api/player/music/missing/k?ct=1" and hit.mime = "audio/mpeg" and hit.clip and hit.durationMs = 30000& and hit.image = "http://i")
    hit = mzParse("success", ParseJson("{""success"":true,""url"":""/api/player/music/missing/k"",""clip"":false,""seconds"":200}"), 10&)
    tzEq("an address without a signature can't be played here", hit.url, "")
    tzEq("nobody has it", mzParse("http_error", invalid, 10&).url, "")
    tzCheck("switched off, or not for this device", mzRefused("http_error", 409) and mzRefused("http_error", 403) and not mzRefused("http_error", 404) and not mzRefused("unreachable", 0))
    q = tzQueue(["-a", "1"])
    found = {}
    tzCheck("nothing is known at first", mzKnown(found, q[0], 5&) = invalid)
    found[q[0].itemId] = tzHit("u", 5&)
    tzEq("then it is", mzKnown(found, q[0], 600000&).url, "u")
    tzCheck("for ten minutes", mzKnown(found, q[0], 600006&) = invalid)
    tzEq("its line", mzLine(q[0]), "x · Not in your library")
    q[0].clip = true
    tzEq("a clip's line", mzLine(q[0]), "x · 30 s clip")
    tzEq("any other song's", mzLine(q[1]), "x")
end sub

sub tzTestAhead()
    q = tzQueue(["1", "-a", "-b", "2"])
    found = {}
    tzEq("the next one is looked up", mzAhead(q, tzOrder(4), 0, found, 1&), 1)
    found[q[1].itemId] = tzHit("", 1&)
    tzEq("nobody has it: the one after", mzAhead(q, tzOrder(4), 0, found, 1&), 2)
    found[q[2].itemId] = tzHit("", 1&)
    tzEq("then a song that's here", mzAhead(q, tzOrder(4), 0, found, 1&), -1)
    found[q[1].itemId] = tzHit("u", 1&)
    found.Delete(q[2].itemId)
    tzEq("found: the rest can wait", mzAhead(q, tzOrder(4), 0, found, 1&), -1)
    tzEq("in the order it plays", mzAhead(q, [0, 3, 2, 1], 1, found, 1&), 2)
    tzEq("nothing left", mzAhead(q, tzOrder(4), 3, found, 1&), -1)
end sub

function tzAt(names as object, orderPos as integer, passed as integer, dir as integer, repeatMode as string, off as boolean, known as object) as string
    q = tzQueue(names)
    found = {}
    for i = 0 to known.Count() - 1
        found["missing:x|" + known[i]] = tzHit("", 1&)
    end for
    r = mzPass(q, tzOrder(q.Count()), orderPos, passed, dir, repeatMode, off, found, 1&)
    return r.at.toStr() + " " + r.passed.toStr() + " " + r.dir.toStr()
end function

sub tzTestPass()
    tzEq("on to the next", tzAt(["1", "-a", "2"], 1, 0, 1, "off", false, []), "2 1 1")
    tzEq("the next missing one gets its turn", tzAt(["-a", "-b", "2"], 0, 0, 1, "off", false, []), "1 1 1")
    tzEq("unless nobody has it either", tzAt(["-a", "-b", "2"], 0, 0, 1, "off", false, ["-b"]), "2 2 1")
    tzEq("switched off: past all of them at once", tzAt(["-a", "-b", "-c", "2"], 0, 0, 1, "off", true, []), "3 3 1")
    tzEq("the queue ends", tzAt(["1", "-a"], 1, 0, 1, "off", false, []), "-1 1 1")
    tzEq("or starts over", tzAt(["1", "-a"], 1, 0, 1, "all", false, []), "0 1 1")
    tzEq("none of them can be had: it stops", tzAt(["-a", "-b"], 1, 1, 1, "all", false, []), "-1 2 1")
    tzEq("off, and only missing ones: it stops", tzAt(["-a", "-b", "-c"], 0, 0, 1, "all", true, []), "-1 3 1")
    tzEq("going back it goes further back", tzAt(["1", "-a", "2"], 1, 0, -1, "off", false, []), "0 1 -1")
    tzEq("nothing before it: on it goes", tzAt(["-a", "1"], 0, 0, -1, "off", false, []), "1 1 1")
    tzEq("a queue of one", tzAt(["-a"], 0, 0, 1, "off", false, []), "-1 1 1")
end sub
