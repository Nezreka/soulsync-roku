' test_dj.brs: desktop-harness tests for source/player/djlogic.brs, the DJ
' that picks what plays next: which songs it asks about, where its songs go,
' and which of them go out again.
'
' Run from the harness directory:
'   ./run.sh ~/workspace/soulsync-roku/source/connect/codecs.brs \
'            ~/workspace/soulsync-roku/source/player/nodeutil.brs \
'            ~/workspace/soulsync-roku/source/connect/iplabel.brs \
'            ~/workspace/soulsync-roku/source/player/homelogic.brs \
'            ~/workspace/soulsync-roku/source/player/musiclogic.brs \
'            ~/workspace/soulsync-roku/source/player/videologic.brs \
'            ~/workspace/soulsync-roku/source/player/playerlogic.brs \
'            ~/workspace/soulsync-roku/source/player/radiologic.brs \
'            ~/workspace/soulsync-roku/source/player/queuelogic.brs \
'            ~/workspace/soulsync-roku/source/player/djlogic.brs \
'            ~/workspace/soulsync-roku/tests/test_dj.brs
' All files share one scope; this file's main() is the entry point.

function tdState() as object
    if m.td = invalid then m.td = { passed: 0, failed: 0 }
    return m.td
end function

sub tdEq(name as string, got as dynamic, want as dynamic)
    st = tdState()
    ok = false
    if got <> invalid and want <> invalid then ok = (got = want)
    if got = invalid and want = invalid then ok = true
    if ok
        st.passed = st.passed + 1
        print "PASS "; name
    else
        st.failed = st.failed + 1
        print "FAIL "; name
        print "   got:  "; got
        print "   want: "; want
    end if
end sub

sub tdCheck(name as string, cond as boolean)
    tdEq(name, cond, true)
end sub

function tdMode(id as string, holds as boolean) as object
    return { id: id, name: id, about: "", holds: holds }
end function

' a player with a queue: "1,2,?a", ?a one that isn't in the library
function tdPlayer(names as string) as object
    queue = tdSongs(names)
    order = []
    for i = 0 to queue.Count() - 1
        order.Push(i)
    end for
    t = { st: { queue: queue, order: order, orderPos: 0, shuffle: false }, n: 1, book: djBook(), song: 1000, asks: [], left: 99, done: false }
    t.n = quStamp(t.st.queue, t.n)
    return t
end function

function tdSongs(names as string) as object
    queue = []
    for each n in names.Split(",")
        p = { itemType: "track", itemId: n, title: "s" + n, subtitle: "", partyId: "", radio: false, similar: false, missing: false }
        if left(n, 1) = "?"
            p.itemId = "missing:" + mid(n, 2)
            p.missing = true
        end if
        queue.Push(p)
    end for
    return queue
end function

' as somebody would write it down: its songs in brackets, the one playing with
' a star
function tdLine(t as object) as string
    out = []
    for at = 0 to t.st.order.Count() - 1
        p = t.st.queue[t.st.order[at]]
        one = p.itemId
        if hmPrimStr(p.dj) <> "" then one = "(" + one + ")"
        if at = t.st.orderPos then one = "*" + one
        out.Push(one)
    end for
    return hmJoinParts(out, " ")
end function

' what the server would say: a new song after each one it was asked about
function tdAnswer(t as object, ask as object) as object
    got = { picks: [], planned: ask.rows.Count(), message: "" }
    if t.shelf <> invalid
        ' all there is to pick from
        taken = "," + hmJoinParts(ask.exclude, ",") + "," + hmJoinParts(ask.queue, ",") + ","
        for each id in t.shelf
            if Instr(1, taken, "," + id + ",") = 0 then got.picks.Push({ at: 0, mode: ask.mode, song: id, item: { itemType: "track", itemId: id, title: "s" + id, subtitle: "", partyId: "", missing: false } })
        end for
        return got
    end if
    n = ask.rows.Count()
    if ask.count > 0 then n = ask.count
    if ask.mode = "bridge" and ask.last
        ' the last one has nothing to lead to yet
        n = n - 1
        got.planned = n
    end if
    for i = 0 to n - 1
        if t.left > 0
            at = i
            if ask.count > 0 then at = 0
            id = iplIntStr(t.song)
            t.song = t.song + 1
            t.left = t.left - 1
            got.picks.Push({ at: at, mode: ask.mode, song: id, item: { itemType: "track", itemId: id, title: "s" + id, subtitle: "", partyId: "", missing: false } })
        end if
    end for
    return got
end function

sub tdPut(t as object, puts as object)
    t.n = t.n + puts.Count()
    t.st = djPutIn(t.st, {}, puts)
end sub

' looks at the queue until there's nothing to do
sub tdSettle(t as object)
    for round = 1 to 40
        rows = djRows(t.st)
        todo = djLook(t.book, rows, t.st.orderPos, t.st.shuffle)
        if todo.nOut > 0
            t.st = djPutIn(t.st, todo.out, [])
        else if todo.done
            t.done = true
            djChooseMode(t.book, invalid, rows, t.st.orderPos)
            return
        else if todo.ask <> invalid
            t.asks.Push(todo.ask)
            tdPut(t, djTake(t.book, todo.ask, tdAnswer(t, todo.ask), rows, t.st.orderPos, t.n))
        else
            return
        end if
    end for
    tdCheck("it settles", false)
end sub

sub tdPick(t as object, mode as dynamic)
    out = djChooseMode(t.book, mode, djRows(t.st), t.st.orderPos)
    t.st = djPutIn(t.st, out, [])
    tdSettle(t)
end sub

sub tdNext(t as object)
    t.st.orderPos = t.st.orderPos + 1
    tdSettle(t)
end sub

' a change somebody makes, as quTake does
sub tdDo(t as object, st as dynamic)
    t.before = t.st
    t.st = st
    t.n = quStamp(t.st.queue, t.n)
    tdSettle(t)
end sub

sub main()
    bridge = tdMode("bridge", false)
    twin = tdMode("twin", false)
    double = tdMode("double", false)
    artist = tdMode("artist", true)

    ' --- in between
    t = tdPlayer("1,2,3,4,5,6,7")
    tdPick(t, twin)
    tdEq("one after each of the next four", tdLine(t), "*1 (1000) 2 (1001) 3 (1002) 4 (1003) 5 6 7")
    tdEq("the fifth is only told", hmJoinParts(t.asks[0].queue, ","), "1,2,3,4,5")
    tdEq("and isn't the last", t.asks[0].last, false)
    for i = 1 to 4
        tdNext(t)
    end for
    tdEq("more come as it plays", tdLine(t), "1 (1000) 2 (1001) *3 (1002) 4 (1003) 5 (1004) 6 (1005) 7 (1006)")
    tdEq("it asked twice", t.asks.Count(), 2)
    tdEq("the newest first", hmJoinParts(t.asks[1].recent, ","), "1003,4,1002,3,1001,2,1000,1")
    tdEq("what's in the queue, the nearest first", hmJoinParts(t.asks[1].exclude, ","), "1001,2,3,1000,1002,1,4,1003")
    tdEq("the end of the queue", t.asks[1].last, true)

    t = tdPlayer("1,2,3")
    tdPick(t, bridge)
    tdEq("a bridge needs something to lead to", tdLine(t), "*1 (1000) 2 (1001) 3")
    tdDo(t, quAddEnd(t.st, tdSongs("4")))
    tdEq("one queued behind them: the last one leads somewhere", tdLine(t), "*1 (1000) 2 (1001) 3 (1002) 4")

    t = tdPlayer("1")
    tdPick(t, bridge)
    tdEq("alone there's nothing to bridge", t.asks.Count(), 0)

    t = tdPlayer("1,2,3")
    tdPick(t, bridge)
    tdDo(t, quRemove(t.st, 1))
    tdEq("a bridge to a song that went is none any more", tdLine(t), "*1 (1002) 3")
    t = tdPlayer("1,2,3")
    tdPick(t, twin)
    tdDo(t, quRemove(t.st, 1))
    tdEq("one that only sounds like the song before it stays", tdLine(t), "*1 (1000) 3 (1002)")

    t = tdPlayer("1,?x,3")
    tdPick(t, twin)
    tdEq("one that isn't in the library is left alone", tdLine(t), "*1 (1000) missing:x 3 (1001)")

    ' --- holding on
    t = tdPlayer("1,2,3")
    tdPick(t, artist)
    tdEq("its songs play first and the queue waits", tdLine(t), "*1 (1000) (1001) (1002) (1003) (1004) 2 3")
    tdEq("by the song it started with", t.asks[0].start, "1")
    for i = 1 to 4
        tdNext(t)
    end for
    tdEq("more when one is left", tdLine(t), "1 (1000) (1001) (1002) *(1003) (1004) (1005) (1006) (1007) (1008) (1009) 2 3")
    tdEq("still by that one", t.asks[1].start + " " + t.asks[1].queue[0], "1 1003")

    t = tdPlayer("1,2")
    tdDo(t, quAddNext(t.st, tdSongs("9")))
    tdPick(t, artist)
    tdEq("behind what somebody wants to hear next", tdLine(t), "*1 9 (1000) (1001) (1002) (1003) (1004) 2")

    t = tdPlayer("1,2")
    t.left = 1
    tdPick(t, artist)
    tdEq("no more of them", tdLine(t), "*1 (1000) 2")
    tdEq("not over while one waits", t.done, false)
    tdNext(t)
    tdEq("over once the last of them is on", t.done, true)
    tdEq("and it takes nothing out", tdLine(t), "1 *(1000) 2")

    ' --- what people do meanwhile
    t = tdPlayer("1,2,3")
    tdPick(t, twin)
    tdDo(t, quRemove(t.st, 0))
    tdEq("one taken out stays out, and nothing takes its place", tdLine(t), "*1 2 (1001) 3 (1002)")
    tdDo(t, quAddEnd(t.st, tdSongs("4,5,6,7")))
    tdNext(t)
    tdCheck("nor is it picked again", instr(1, "," + hmJoinParts(t.asks.Peek().exclude, ",") + ",", ",1000,") > 0)
    t = tdPlayer("1,2,3")
    tdPick(t, twin)
    before = t.st
    tdDo(t, quRemove(t.st, 0))
    tdDo(t, before)
    tdEq("brought back where it was", tdLine(t), "*1 (1000) 2 (1001) 3 (1002)")
    tdPick(t, invalid)
    tdEq("it's still one of its songs", tdLine(t), "*1 2 3")

    t = tdPlayer("1,2,3")
    tdPick(t, twin)
    tdDo(t, quMove(t.st, 0, 3))
    tdEq("one they move is theirs", tdLine(t), "*1 2 (1001) 3 (1003) 1000 (1004)")
    tdPick(t, invalid)
    tdEq("and stays when it's off", tdLine(t), "*1 2 3 1000")

    t = tdPlayer("1,2,3")
    tdPick(t, twin)
    tdNext(t)
    tdPick(t, double)
    tdEq("picked while one of its songs plays: that one is theirs, and gets its own", tdLine(t), "1 *(1000) (1003) 2 (1004) 3 (1005)")
    tdPick(t, invalid)
    tdEq("off takes out what hasn't played, and no more", tdLine(t), "1 *(1000) 2 3")

    t = tdPlayer("1,2")
    tdPick(t, twin)
    t.st = djPutIn(t.st, djOtherSongs(t.book, djRows(t.st), t.st.orderPos), [])
    tdSettle(t)
    tdEq("other songs", tdLine(t), "*1 (1002) 2 (1003)")
    tdEq("none of the ones that waited", hmJoinParts(t.asks[1].exclude, ","), "1001,1000")

    t = tdPlayer("1,2")
    t.shelf = ["50", "51", "52"]
    tdPick(t, artist)
    t.st = djPutIn(t.st, djOtherSongs(t.book, djRows(t.st), t.st.orderPos), [])
    tdSettle(t)
    tdEq("no others: the same ones stay", tdLine(t), "*1 (50) (51) (52) 2")
    tdEq("and it goes on", t.book.mode.id, "artist")
    gone = {}
    for each r in djRows(t.st)
        if r.song = "51" then gone[r.row] = true
    end for
    t.st = djPutIn(t.st, gone, [])
    tdSettle(t)
    t.st = djPutIn(t.st, djOtherSongs(t.book, djRows(t.st), t.st.orderPos), [])
    tdSettle(t)
    tdEq("one taken out by hand doesn't come along", tdLine(t), "*1 (50) (52) 2")

    ' --- shuffled: the songs go behind the one they're for in both orders
    t = tdPlayer("1,2,3,4")
    t.st = { queue: t.st.queue, order: [0, 2, 1, 3], orderPos: 0, shuffle: true }
    tdPick(t, twin)
    tdEq("in the order it plays", tdLine(t), "*1 (1000) 3 (1001) 2 (1002) 4 (1003)")
    t.st = { queue: t.st.queue, order: [0, 1, 2, 3, 4, 5, 6, 7], orderPos: 0, shuffle: false }
    tdSettle(t)
    tdEq("and in the one it goes back to", tdLine(t), "*1 (1000) 2 (1002) 3 (1001) 4 (1003)")
    t = tdPlayer("1,2,3")
    tdPick(t, artist)
    t.st = { queue: t.st.queue, order: [0, 6, 1, 7, 2, 3, 4, 5], orderPos: 0, shuffle: true }
    tdSettle(t)
    tdEq("ones that hold are next again", tdLine(t), "*1 (1005) (1006) (1007) (1008) (1009) 2 3")

    ' --- the server
    t = tdPlayer("1,2,3")
    t.left = 0
    tdPick(t, twin)
    tdSettle(t)
    tdEq("with nothing it's asked once", t.asks.Count(), 1)

    t = tdPlayer("1,2,3")
    rows = djRows(t.st)
    djChooseMode(t.book, twin, rows, 0)
    ask = djLook(t.book, rows, 0, false).ask
    tdEq("asked already", djLook(t.book, rows, 0, false).ask, invalid)
    t.st.orderPos = 1
    tdPut(t, djTake(t.book, ask, tdAnswer(t, ask), djRows(t.st), 1, t.n))
    tdEq("an answer for a song that played meanwhile is left out", tdLine(t), "1 *2 (1001) 3 (1002)")
    t = tdPlayer("1,2,3")
    rows = djRows(t.st)
    djChooseMode(t.book, twin, rows, 0)
    ask = djLook(t.book, rows, 0, false).ask
    got = tdAnswer(t, ask)
    got.picks[0].song = "3"
    got.picks[2].song = got.picks[1].song
    tdPut(t, djTake(t.book, ask, got, rows, 0, t.n))
    tdEq("what's in the queue by now doesn't come twice", tdLine(t), "*1 2 (1001) 3")
    tdEq("an answer for another mode counts for nothing", djTake(t.book, { mode: "double", rows: ask.rows, nexts: ask.nexts }, got, rows, 0, 9).Count(), 0)

    ask = { mode: "twin", queue: ["5", "6"], last: true, start: "", count: 0, recent: ["4", "3"], exclude: ["4"], rows: [], nexts: [] }
    tdEq("the question", djPath(ask), "/api/player/music/dj/twin?queue=5,6&last=1&recent=4,3&exclude=4")
    ask = { mode: "era", queue: ["5"], last: false, start: "2", count: 5, recent: [], exclude: [], rows: [], nexts: [] }
    tdEq("of one that holds", djPath(ask), "/api/player/music/dj/era?queue=5&start=2&count=5")

    got = djParse("http://s", parsejson("{""success"":true,""mode"":""surprise"",""planned"":2,""message"":null,""picks"":[{""at"":1,""mode"":""twin"",""track"":{""track_id"":77,""title"":""Song"",""artist"":""Somebody""}},{""at"":0,""track"":{}},3]}"), "surprise")
    tdEq("one song in the answer", got.picks.Count(), 1)
    tdEq("its place and way", iplIntStr(got.picks[0].at) + got.picks[0].mode + got.picks[0].song, "1twin77")
    tdEq("how many had their turn", got.planned, 2)
    got = djParse("", parsejson("{""picks"":[],""planned"":1,""message"":""Nobody knows when this song came out.""}"), "era")
    tdEq("the server's words", got.message, "Nobody knows when this song came out.")
    tdEq("rubbish", djParse("", "x", "era").picks.Count(), 0)
    modes = djParseModes(parsejson("{""modes"":[{""id"":""bridge"",""name"":""Bridge"",""holds"":false,""about"":""A""},{""id"":""mood"",""name"":""Same mood"",""holds"":true},{""id"":""""}]}"))
    tdEq("the modes", modes.Count(), 2)
    tdEq("one that holds", modes[1].holds, true)
    tdEq("no modes", djParseModes({}).Count(), 0)

    ' --- taking a change back
    t = tdPlayer("1,2,3")
    tdPick(t, twin)
    tdDo(t, quRemove(t.st, 1))
    before = t.before
    tdNext(t)
    back = djBack(before, t.st)
    t.st = back
    tdEq("the song that plays was there", tdLine(t), "1 *(1000) 2 (1001) 3 (1002)")
    t = tdPlayer("1,2")
    before = t.st
    tdPick(t, twin)
    tdNext(t)
    t.st = djBack(before, t.st)
    tdEq("it came in since: it plays on where it stood", tdLine(t), "1 *(1000) 2")

    t = tdPlayer("1,2,3")
    tdPick(t, twin)
    before = t.st
    tdDo(t, quRemove(t.st, 0))
    tdPick(t, double)
    tdDo(t, before)
    tdPick(t, invalid)
    tdEq("brought back while it picks another way: theirs now, and it stays", tdLine(t), "*1 (1000) 2 3")

    ' --- a radio goes on after its songs
    t = tdPlayer("1,2")
    for each p in t.st.queue
        p.radio = true
    end for
    tdPick(t, twin)
    tdEq("part of the radio", t.st.queue[1].radio, true)

    ' --- words
    off = { mode: invalid, busy: false, line: "" }
    tdEq("what it is", djLine(off, 0), djWhat())
    dj = { mode: twin, busy: true, line: "" }
    tdEq("looking", djLine(dj, 0), "Looking for songs…")
    dj.busy = false
    tdEq("none", djLine(dj, 0), "Nothing of its is next. It looks again with every song.")
    tdEq("one", djLine(dj, 1), "One of its songs is coming up, marked in your queue.")
    tdEq("more", djLine(dj, 3), "3 of its songs are coming up, marked in your queue.")
    dj.line = "Oh."
    tdEq("what went wrong first", djLine(dj, 3), "Oh.")
    tdEq("the way", djWay({ dj: "mood" }, modes), "Same mood")
    tdEq("one nobody knows", djWay({ dj: "new" }, modes), "DJ")
    tdEq("no way", djWay({}, modes), "")
    rows = djMenuRows(modes, modes[1])
    ids = []
    for each r in rows
        mark = ""
        if r.sel then mark = "*"
        ids.Push(mark + r.id)
    end for
    tdEq("the sheet", hmJoinParts(ids, " "), "off way:bridge *way:mood others")
    tdEq("off", djMenuRows(modes, invalid)[0].sel, true)
    tdEq("before the server has answered", djMenuRows(invalid, invalid).Count(), 0)
    tdEq("a list wants a song", djCan(artist, djRows(tdPlayer("?a,2").st), 0), false)
    tdEq("any song ahead will do", djCan(twin, djRows(tdPlayer("?a,2").st), 0), true)
    tdEq("nothing of the library", djCan(twin, djRows(tdPlayer("?a,?b").st), 0), false)

    st = tdState()
    print ""
    print "passed: "; st.passed; "  failed: "; st.failed
end sub
