' test_shelf.brs: desktop-harness tests for source/player/shelflogic.brs, the
' order your playlists stand in, and what the playlists page learnt with it:
' smart ones, a source that's gone, the shelves of made for you playlists.
'
' Run from the harness directory:
'   ./run.sh ~/workspace/soulsync-roku/source/connect/codecs.brs \
'            ~/workspace/soulsync-roku/source/player/nodeutil.brs \
'            ~/workspace/soulsync-roku/source/connect/iplabel.brs \
'            ~/workspace/soulsync-roku/source/player/homelogic.brs \
'            ~/workspace/soulsync-roku/source/player/musiclogic.brs \
'            ~/workspace/soulsync-roku/source/player/radiologic.brs \
'            ~/workspace/soulsync-roku/source/player/shelflogic.brs \
'            ~/workspace/soulsync-roku/tests/test_shelf.brs
' All files share one scope; this file's main() is the entry point.

function thState() as object
    if m.th = invalid then m.th = { passed: 0, failed: 0 }
    return m.th
end function

sub thCheck(name as string, cond as boolean)
    st = thState()
    if cond
        st.passed = st.passed + 1
        print "PASS "; name
    else
        st.failed = st.failed + 1
        print "FAIL "; name
    end if
end sub

sub thEq(name as string, got as dynamic, want as dynamic)
    ok = false
    if got <> invalid and want <> invalid then ok = (got = want)
    if got = invalid and want = invalid then ok = true
    thCheck(name, ok)
    if not ok
        print "   got:  "; got
        print "   want: "; want
    end if
end sub

' "id kind pin place", kind being yours, mirrored, smart or liked. "-" is none
function thList(rows as object) as object
    raw = []
    for each r in rows
        f = r.Split(" ")
        o = { id: val(f[0]), name: "P" + f[0], kind: "mirrored", track_count: 3, pinned: f[2] <> "-", position: invalid }
        if f[1] = "yours" or f[1] = "liked" then o.kind = "yours"
        o.liked = (f[1] = "liked")
        o.smart = (f[1] = "smart")
        if f[2] <> "-" then o.position = val(f[2])
        if f[2] = "-" and f[3] <> "-" then o.position = val(f[3])
        raw.Push(o)
    end for
    return muParsePlaylists({ yours: [], mirrored: raw }).all
end function

function thIds(list as object) as string
    out = []
    for each p in list
        out.Push(p.idStr)
    end for
    return hmJoinParts(out, ",")
end function

function thRows(rows as object) as string
    out = []
    for each r in rows
        out.Push(r.id)
    end for
    return hmJoinParts(out, ",")
end function

sub main()
    thTestOrder()
    thTestMoves()
    thTestMenu()
    thTestWords()
    thTestShelves()
    st = thState()
    print "SHELF: "; st.passed; " passed, "; st.failed; " failed"
end sub

sub thTestOrder()
    thEq("nobody arranged anything: as they came", thIds(poArranged(thList(["1 yours - -", "2 yours - -", "3 yours - -"]))), "1,2,3")
    thEq("liked songs lead", thIds(poArranged(thList(["1 yours 0 -", "2 liked - -"]))), "2,1")
    thEq("pins in their order", thIds(poArranged(thList(["1 yours - -", "2 yours 1 -", "3 yours 0 -"]))), "3,2,1")
    thEq("a new one stands right after the pins", thIds(poArranged(thList(["1 yours - 1", "2 yours - -", "3 yours - 0", "4 yours 0 -"]))), "4,2,3,1")
    many = []
    for i = 1 to 12
        many.Push(iplIntStr(i) + " yours - -")
    end for
    many.Push("13 yours - 0")
    thEq("the new ones keep the way they came", thIds(poArranged(thList(many))), "1,2,3,4,5,6,7,8,9,10,11,12,13")
    s = poShelves(thList(["1 yours - -", "2 mirrored 0 -", "3 smart - -", "4 mirrored - -", "5 yours 1 -", "6 liked - -"]))
    thEq("smart ones are yours", thIds(s.yours), "6,5,1,3")
    thEq("the rest are mirrored", thIds(s.mirrored), "2,4")
    thEq("the pins count through both", thIds(s.all), "6,2,5,1,3,4")
    ' an older server: no pins, no places, smart ones weren't told apart
    old = muParsePlaylists(ParseJson("{""yours"":[{""id"":1,""name"":""A"",""kind"":""yours""}],""mirrored"":[{""id"":2,""name"":""B"",""kind"":""mirrored""}]}")).all
    s = poShelves(old)
    thEq("an older server's lists stand as they came", thIds(s.all), "1,2")
    thCheck("with nothing to pin", not old[0].canPin and old[0].position = -1 and not old[0].smart)
    thEq("nor a menu for it", poMenuRows(old[0], s.yours).Count(), 0)
end sub

sub thTestMoves()
    list = poArranged(thList(["1 liked - -", "2 yours 0 -", "3 yours 1 -", "4 yours - -", "5 yours - -", "6 yours - -"]))
    thEq("one later", hmJoinParts(poStepped(list, "4", 1), ","), "5,4,6")
    thEq("one earlier", hmJoinParts(poStepped(list, "6", -1), ","), "4,6,5")
    thCheck("not past the pinned ones", poStepped(list, "4", -1) = invalid)
    thCheck("a pinned one not past its own", poStepped(list, "3", 1) = invalid)
    thEq("among the pinned", hmJoinParts(poStepped(list, "3", -1), ","), "3,2")
    thCheck("liked songs stay", poStepped(list, "1", 1) = invalid)
    thCheck("one that's gone", poStepped(list, "9", 1) = invalid)
    poPlace(list, poStepped(list, "4", 1))
    thEq("it stands there at once", thIds(poArranged(list)), "1,2,3,5,4,6")
    poPin(list, "6", true)
    thEq("a new pin is the last of them", thIds(poArranged(list)), "1,2,3,6,5,4")
    poPin(list, "2", false)
    thEq("unpinned it's among the rest", thIds(poArranged(list)), "1,3,6,2,5,4")
end sub

sub thTestMenu()
    list = poArranged(thList(["1 liked - -", "2 yours 0 -", "4 yours - -", "5 yours - -", "6 yours - -"]))
    thEq("liked songs have none", poMenuRows(list[0], list).Count(), 0)
    thEq("the only pinned one", thRows(poMenuRows(list[1], list)), "unpin")
    thEq("the first of the rest", thRows(poMenuRows(list[2], list)), "pin,later")
    thEq("one in between", thRows(poMenuRows(list[3], list)), "pin,earlier,later")
    thEq("the last", thRows(poMenuRows(list[4], list)), "pin,earlier")
    thEq("what's sent: pin", poPinPath("7") + poPinBody(true) + poPinBody(false), "/api/player/playlists/7/pin{""pinned"":true}{""pinned"":false}")
    thEq("what's sent: the order", poOrderBody(["5", "4"]), "{""ids"":[5,4]}")
    s = poShelves(thList(["1 yours - -", "2 mirrored - -"]))
    thEq("the list one stands in", thIds(poListOf(s, "2")), "2")
end sub

sub thTestWords()
    thEq("pinned", poPinWords("Gym", true, true), "Gym is pinned to the top")
    thEq("unpinned", poPinWords("Gym", false, true), "Gym is unpinned")
    thEq("couldn't pin", poPinWords("Gym", true, false), "Couldn't pin Gym. Try again.")
    thEq("couldn't unpin", poPinWords("Gym", false, false), "Couldn't unpin Gym. Try again.")
    p = muParsePlaylist({ id: 1, name: "A", kind: "mirrored", smart: true, track_count: 40 })
    thEq("a smart one says so", muPlaylistCardSubtitle(p), "Smart playlist · 40 tracks")
    p = muParsePlaylist(ParseJson("{""id"":1,""name"":""A"",""track_count"":40,""source_problem"":{""kind"":""gone"",""text"":""Deleted where it came from"",""detail"":""Your songs stay."",""since"":null}}"))
    thEq("a source that's gone says so", muPlaylistCardSubtitle(p), "Deleted where it came from")
    thEq("and what goes with it", p.problem.detail, "Your songs stay.")
    p = muParsePlaylist(ParseJson("{""id"":1,""name"":""A"",""track_count"":1,""source_problem"":null}"))
    thEq("one that reads fine", muPlaylistCardSubtitle(p), "1 track")
    d = muParsePlaylistDetail(ParseJson("{""playlist"":{""id"":3,""name"":""A"",""pinned"":true,""smart"":true,""source_problem"":{""kind"":""private"",""text"":""Private where it came from"",""detail"":""x""},""songs"":[]}}"))
    thCheck("its own page has all three", d.pinned and d.canPin and d.smart and d.problem.text = "Private where it came from")
    d = muParsePlaylistDetail(ParseJson("{""playlist"":{""id"":3,""name"":""A"",""songs"":[]}}"))
    thCheck("an older server's page has none", not d.pinned and not d.canPin and not d.smart and d.problem = invalid)
end sub

sub thTestShelves()
    list = muParseDiscoverPlaylists(ParseJson("{""sections"":[{""id"":""made"",""label"":""Made for you"",""playlists"":[{""key"":""a"",""name"":""A""}]},{""id"":""listenbrainz"",""label"":""ListenBrainz"",""playlists"":[{""key"":""b"",""name"":""B""}]}]}"))
    groups = muGroupDiscover(list)
    thCheck("each section is a shelf with its label", groups.Count() = 2 and groups[0].label = "Made for you" and groups[1].label = "ListenBrainz")
    thCheck("and is known by its id", groups[0].section = "made" and groups[1].section = "listenbrainz")
    flat = muGroupDiscover(muParseDiscoverPlaylists(ParseJson("{""playlists"":[{""key"":""a"",""name"":""A""}]}")))
    thCheck("an older server's flat list is one shelf", flat.Count() = 1 and flat[0].section = "" and flat[0].label = "Made for you")
end sub
