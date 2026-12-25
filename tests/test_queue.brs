' test_queue.brs: desktop-harness tests for source/player/queuelogic.brs,
' changing what's next in the music queue: adding, moving, removing,
' clearing, ordering by sound, and taking the last change back.
'
' Run from the harness directory:
'   ./run.sh ~/workspace/soulsync-roku/source/connect/codecs.brs \
'            ~/workspace/soulsync-roku/source/player/nodeutil.brs \
'            ~/workspace/soulsync-roku/source/connect/iplabel.brs \
'            ~/workspace/soulsync-roku/source/player/homelogic.brs \
'            ~/workspace/soulsync-roku/source/player/musiclogic.brs \
'            ~/workspace/soulsync-roku/source/player/radiologic.brs \
'            ~/workspace/soulsync-roku/source/player/queuelogic.brs \
'            ~/workspace/soulsync-roku/tests/test_queue.brs
' All files share one scope; this file's main() is the entry point.

function tqState() as object
    if m.tq = invalid then m.tq = { passed: 0, failed: 0 }
    return m.tq
end function

sub tqCheck(name as string, cond as boolean)
    st = tqState()
    if cond
        st.passed = st.passed + 1
        print "PASS "; name
    else
        st.failed = st.failed + 1
        print "FAIL "; name
    end if
end sub

sub tqEq(name as string, got as dynamic, want as dynamic)
    ok = false
    if got <> invalid and want <> invalid then ok = (got = want)
    if got = invalid and want = invalid then ok = true
    tqCheck(name, ok)
    if not ok
        print "   got:  "; got
        print "   want: "; want
    end if
end sub

function tqSongs(names as string) as object
    out = []
    if names = "" then return out
    for each n in names.Split(",")
        p = { itemType: "track", itemId: n, title: "s" + n, subtitle: "a", partyId: "", radio: false, similar: false, missing: false }
        if left(n, 1) = "~"
            p.itemId = mid(n, 2)
            p.similar = true
        else if left(n, 1) = "?"
            p.itemId = "missing:" + mid(n, 2)
            p.missing = true
        end if
        out.Push(p)
    end for
    return out
end function

' a queue: ~5 is a song the player found, ?a one that isn't in the library.
' playing is a place in the order. order "" is unshuffled
function tqQueue(names as string, playing as integer, order as string) as object
    st = { queue: tqSongs(names), order: [], orderPos: playing, shuffle: order <> "" }
    if order = ""
        for i = 0 to st.queue.Count() - 1
            st.order.Push(i)
        end for
    else
        for each o in order.Split(",")
            st.order.Push(int(val(o)))
        end for
    end if
    quStamp(st.queue, 1)
    return st
end function

' as it plays, the song that plays in brackets
function tqPlays(st as dynamic) as string
    if st = invalid then return "none"
    out = ""
    for at = 0 to st.order.Count() - 1
        if out <> "" then out = out + ","
        name = st.queue[st.order[at]].itemId
        if at = st.orderPos then name = "[" + name + "]"
        out = out + name
    end for
    return out
end function

' as it stands with shuffle off
function tqStands(st as dynamic) as string
    if st = invalid then return "none"
    out = ""
    for each p in st.queue
        if out <> "" then out = out + ","
        out = out + p.itemId
    end for
    return out
end function

' "" when the queue is whole: every row once, the played ones and the one
' playing where they were. gone and came: how many rows went and were added
function tqWhole(before as object, after as object, gone as integer, came as integer) as string
    n = after.queue.Count()
    if after.order.Count() <> n then return "the order isn't as long as the queue"
    if n <> before.queue.Count() - gone + came then return "wrong number of rows"
    if after.orderPos <> before.orderPos then return "another place"
    seen = {}
    for each i in after.order
        if i < 0 or i >= n then return "a place that isn't there"
        if seen.DoesExist(iplIntStr(i)) then return "a place twice"
        seen[iplIntStr(i)] = true
    end for
    for at = 0 to before.orderPos
        if after.queue[after.order[at]].qid <> before.queue[before.order[at]].qid then return "what played has changed"
    end for
    had = {}
    for each p in before.queue
        had[iplIntStr(p.qid)] = true
    end for
    kept = 0
    ids = {}
    for each p in after.queue
        if p.qid <> invalid
            k = iplIntStr(p.qid)
            if ids.DoesExist(k) then return "a row twice"
            ids[k] = true
            if had.DoesExist(k) then kept = kept + 1
        end if
    end for
    if kept <> before.queue.Count() - gone then return "a row is gone"
    if not after.shuffle
        for at = 0 to n - 1
            if after.order[at] <> at then return "not in its own order any more"
        end for
    end if
    return ""
end function

sub main()
    tqTestAdd()
    tqTestMove()
    tqTestRemove()
    tqTestMarks()
    tqTestFlowAsk()
    tqTestFlow()
    tqTestUndo()
    tqTestWords()
    tqTestMenu()
    tqTestAnything()
    st = tqState()
    print "QUEUE: "; st.passed; " passed, "; st.failed; " failed"
end sub

sub tqTestAdd()
    st = tqQueue("1,2,3,4", 1, "")
    got = quAddNext(st, tqSongs("8,9"))
    tqEq("next: right after the one playing, in their order", tqPlays(got), "1,[2],8,9,3,4")
    tqEq("next: whole", tqWhole(st, got, 0, 2), "")
    tqEq("next: the old queue is as it was", tqPlays(st), "1,[2],3,4")
    got = quAddEnd(st, tqSongs("8,9"))
    tqEq("end: after everything", tqPlays(got), "1,[2],3,4,8,9")
    tqEq("next: on the last song", tqPlays(quAddNext(tqQueue("1,2", 1, ""), tqSongs("8"))), "1,[2],8")
    tqEq("next: a song that's in there already comes twice", tqPlays(quAddNext(st, tqSongs("4"))), "1,[2],4,3,4")
    tqEq("next: even the one that plays", tqPlays(quAddNext(st, tqSongs("2"))), "1,[2],2,3,4")
    tqEq("next: one that isn't in the library", tqPlays(quAddNext(st, tqSongs("?x"))), "1,[2],missing:x,3,4")
    tqCheck("nothing to add changes nothing", quAddNext(st, []) = invalid and quAddEnd(st, []) = invalid)
    tqCheck("no queue, nothing to add to", quAddNext({ queue: [], order: [], orderPos: 0, shuffle: false }, tqSongs("1")) = invalid)

    ' shuffled: it plays 4,2,1,3 and stands as 1,2,3,4
    st = tqQueue("1,2,3,4", 1, "3,1,0,2")
    tqEq("shuffled as it plays", tqPlays(st), "4,[2],1,3")
    got = quAddNext(st, tqSongs("8,9"))
    tqEq("shuffled next: plays next", tqPlays(got), "4,[2],8,9,1,3")
    tqEq("shuffled next: and stands after it with shuffle off", tqStands(got), "1,2,8,9,3,4")
    tqEq("shuffled next: whole", tqWhole(st, got, 0, 2), "")
    got = quAddEnd(st, tqSongs("8,9"))
    tqEq("shuffled end: plays last", tqPlays(got), "4,[2],1,3,8,9")
    tqEq("shuffled end: stands last", tqStands(got), "1,2,3,4,8,9")
    ' twice in a row: the later one is in front, like everywhere
    got = quAddNext(quAddNext(st, tqSongs("8")), tqSongs("9"))
    tqEq("next twice", tqPlays(got), "4,[2],9,8,1,3")
end sub

sub tqTestMove()
    st = tqQueue("1,2,3,4,5", 1, "")
    tqEq("down", tqPlays(quMove(st, 0, 1)), "1,[2],4,3,5")
    tqEq("up", tqPlays(quMove(st, 2, 1)), "1,[2],3,5,4")
    tqEq("to the front", tqPlays(quMove(st, 2, 0)), "1,[2],5,3,4")
    tqEq("to the end", tqPlays(quMove(st, 0, 2)), "1,[2],4,5,3")
    tqEq("whole", tqWhole(st, quMove(st, 2, 0), 0, 0), "")
    tqCheck("the first can't go up", quMove(st, 0, -1) = invalid)
    tqCheck("the last can't go down", quMove(st, 2, 3) = invalid)
    tqCheck("where it is already", quMove(st, 1, 1) = invalid)
    st = tqQueue("1,2,3,4,5", 1, "3,1,0,2,4")
    got = quMove(st, 0, 2)
    tqEq("shuffled: the order it plays in", tqPlays(got), "4,[2],3,5,1")
    tqEq("shuffled: it stands as before", tqStands(got), "1,2,3,4,5")
    tqEq("shuffled: whole", tqWhole(st, got, 0, 0), "")
end sub

sub tqTestRemove()
    st = tqQueue("1,2,3,4,5", 1, "")
    got = quRemove(st, 1)
    tqEq("remove", tqPlays(got), "1,[2],3,5")
    tqEq("remove: whole", tqWhole(st, got, 1, 0), "")
    tqCheck("remove: nothing there", quRemove(st, 3) = invalid and quRemove(st, -1) = invalid)
    tqEq("clear", tqPlays(quClear(st)), "1,[2]")
    tqCheck("clear: nothing next", quClear(tqQueue("1,2", 1, "")) = invalid)
    st = tqQueue("1,2,3,4,5", 1, "3,1,0,2,4")
    got = quRemove(st, 0)
    tqEq("shuffled remove", tqPlays(got), "4,[2],3,5")
    tqEq("shuffled remove: gone with shuffle off too", tqStands(got), "2,3,4,5")
    tqEq("shuffled remove: whole", tqWhole(st, got, 1, 0), "")
    got = quClear(st)
    tqEq("shuffled clear", tqPlays(got), "4,[2]")
    tqEq("shuffled clear: whole", tqWhole(st, got, 3, 0), "")
    ' the same song twice: the row, not the song
    st = tqQueue("1,7,3,7", 0, "")
    tqEq("remove: a song that's in there twice", tqPlays(quRemove(st, 2)), "[1],7,3")
    tqEq("its place: by row", quPlaceOf(st, st.queue[3].qid), 2)
    tqEq("its place: the one playing isn't next", quPlaceOf(st, st.queue[0].qid), -1)
    tqEq("its place: gone", quPlaceOf(quRemove(st, 2), st.queue[3].qid), -1)
end sub

' songs the player found, a radio, songs nobody has here
sub tqTestMarks()
    st = tqQueue("1,2,3,~4,~5", 0, "")
    got = quAddEnd(st, tqSongs("8"))
    tqEq("end: before the found ones", tqPlays(got), "[1],2,3,8,4,5")
    tqEq("and the list says so", rdQueueHead(rdNextCounts(got.queue, got.order, got.orderPos)), "Up next · 3")
    st = tqQueue("1,2,~3,~4", 2, "")
    tqEq("end: only found ones left, it's next", tqPlays(quAddEnd(st, tqSongs("8"))), "1,2,[3],8,4")
    st = tqQueue("1,2,3,~4,~5", 1, "2,0,3,1,4")
    got = quAddEnd(st, tqSongs("8"))
    tqEq("shuffled end: before the found ones at the end", tqPlays(got), "3,[1],4,2,8,5")
    tqEq("shuffled end: with shuffle off too", tqStands(got), "1,2,3,8,4,5")
    ' a found one is playing: it stands after that one, not before it
    got = quAddEnd(tqQueue("1,2,~3,~4", 2, "1,0,2,3"), tqSongs("8"))
    tqCheck("shuffled end: after a found one that plays", tqPlays(got) = "2,1,[3],8,4" and tqStands(got) = "1,2,3,8,4")
    ' a found song somebody puts among their own is picked
    st = tqQueue("1,2,~3,~4", 0, "")
    got = quMove(st, 1, 0)
    tqCheck("a found song put in front is picked", tqPlays(got) = "[1],3,2,4" and got.queue[1].similar = false and got.queue[3].similar)
    tqCheck("the old queue keeps its mark", st.queue[2].similar)
    got = quMove(st, 2, 1)
    tqCheck("among the found ones it stays one", tqPlays(got) = "[1],2,4,3" and got.queue[2].similar)
    ' a radio goes on after a song that was put in it
    st = tqQueue("1,2,3", 0, "")
    rdMark(st.queue, "radio")
    got = quAddNext(st, tqSongs("8"))
    tqCheck("a song put in a radio is part of it", got.queue[1].itemId = "8" and got.queue[1].radio = true)
    last = quAddEnd(tqQueue("1", 0, ""), tqSongs("8"))
    tqCheck("elsewhere it isn't", last.queue[1].radio = false and last.queue[1].similar = false)
    ' the songs that follow by themselves land behind an edited queue
    for each order in ["", "2,0,1"]
        st = tqQueue("1,2,3", 0, order)
        got = quRemove(quAddNext(st, tqSongs("8")), 1)
        rdAppend(got.queue, got.order, tqSongs("~20,~21"))
        tail = tqPlays(got)
        tqEq("more songs follow an edited queue " + order, right(tail, 5), "20,21")
        quStamp(got.queue, 50)
        tqEq("and it can be changed again " + order, tqWhole(got, quMove(got, 0, 2), 0, 0), "")
    end for
end sub

sub tqTestFlowAsk()
    st = tqQueue("1,2,3,4", 1, "")
    ask = quFlowAsk(st)
    tqEq("flow: the one playing and what's next", quFlowBody(ask), "{""track_ids"":[2,3,4],""seed_track_id"":2}")
    tqEq("flow: the order it plays in", hmJoinParts(quFlowAsk(tqQueue("1,2,3,4", 0, "2,3,0,1")).ids, ","), "3,4,1,2")
    tqCheck("flow: one song next has no order", quFlowAsk(tqQueue("1,2,3", 1, "")) = invalid)
    tqCheck("flow: nothing next", quFlowAsk(tqQueue("1,2", 1, "")) = invalid)
    tqCheck("flow: no order from a song that isn't here", quFlowAsk(tqQueue("?x,2,3", 0, "")) = invalid)
    tqEq("flow: songs that aren't here aren't asked for", hmJoinParts(quFlowAsk(tqQueue("1,?x,3,4", 0, "")).ids, ","), "1,3,4")
    tqEq("flow: what somebody picked, not what was found", hmJoinParts(quFlowAsk(tqQueue("1,2,3,~4,~5", 0, "")).ids, ","), "1,2,3")
    tqEq("flow: with nothing picked, what was found", hmJoinParts(quFlowAsk(tqQueue("1,~4,~5", 0, "")).ids, ","), "1,4,5")
    names = "1"
    for i = 2 to 260
        names = names + "," + iplIntStr(i)
    end for
    long = quFlowAsk(tqQueue(names, 0, ""))
    tqCheck("flow: at most 200", long.ids.Count() = 200 and long.ids[199] = "200" and long.rows.Count() = 259)
    tqEq("flow: the answer", hmJoinParts(quFlowIds(ParseJson("{""success"":true,""track_ids"":[2,4,3]}")), ","), "2,4,3")
    tqCheck("flow: no answer", quFlowIds(invalid).Count() = 0 and quFlowIds({}).Count() = 0 and quFlowIds({ track_ids: "x" }).Count() = 0)
    tqCheck("flow: songs nobody listened to", not quFlowKnows(ParseJson("{""metrics"":{""total_count"":5,""analyzed_count"":0}}")))
    tqCheck("flow: songs somebody did", quFlowKnows(ParseJson("{""metrics"":{""total_count"":5,""analyzed_count"":4}}")) and quFlowKnows(ParseJson("{""track_ids"":[1]}")))
end sub

function tqIds(names as string) as object
    return names.Split(",")
end function

sub tqTestFlow()
    st = tqQueue("1,2,3,4,5", 0, "")
    ask = quFlowAsk(st)
    got = quFlowMerge(st, ask, tqIds("1,5,3,2,4"))
    tqEq("flow: in the answer's order", tqPlays(got), "[1],5,3,2,4")
    tqEq("flow: whole", tqWhole(st, got, 0, 0), "")
    ' while the answer was on its way
    late = quAddNext(st, tqSongs("8"))
    quStamp(late.queue, 60)
    tqEq("flow: a play next from meanwhile stays next", tqPlays(quFlowMerge(late, ask, tqIds("1,5,3,2,4"))), "[1],8,5,3,2,4")
    late = quAddEnd(st, tqSongs("8"))
    quStamp(late.queue, 60)
    tqEq("flow: one added at the end stays at the end", tqPlays(quFlowMerge(late, ask, tqIds("1,5,3,2,4"))), "[1],5,3,2,4,8")
    tqEq("flow: one removed meanwhile stays gone", tqPlays(quFlowMerge(quRemove(st, 1), ask, tqIds("1,5,3,2,4"))), "[1],5,2,4")
    late = quAddEnd(quRemove(st, 1), tqSongs("3"))
    quStamp(late.queue, 60)
    tqEq("flow: one taken out and added again at the end stays there", tqPlays(quFlowMerge(late, ask, tqIds("1,5,3,2,4"))), "[1],5,2,4,3")
    on2 = tqQueue("1,2,3,4,5", 1, "")
    tqEq("flow: the next song plays already", tqPlays(quFlowMerge(on2, ask, tqIds("1,5,3,2,4"))), "1,[2],5,3,4")
    ' a song that's in there twice keeps both rows
    st = tqQueue("1,2,3,2,4", 0, "")
    got = quFlowMerge(st, quFlowAsk(st), tqIds("1,4,2,3"))
    tqEq("flow: twice in the queue is two rows", tqPlays(got), "[1],4,2,3,2")
    tqEq("flow: twice, whole", tqWhole(st, got, 0, 0), "")
    st = tqQueue("1,2,1,3", 0, "")
    tqEq("flow: the song playing, queued again", tqPlays(quFlowMerge(st, quFlowAsk(st), tqIds("1,3,2"))), "[1],3,2,1")
    ' what the server couldn't place goes after, as it stood
    st = tqQueue("1,2,?x,3,4", 0, "")
    tqEq("flow: songs it didn't place go after", tqPlays(quFlowMerge(st, quFlowAsk(st), tqIds("1,4,2"))), "[1],4,2,missing:x,3")
    st = tqQueue("1,2,3,~4,~5", 0, "")
    tqEq("flow: the found ones stay after", tqPlays(quFlowMerge(st, quFlowAsk(st), tqIds("1,3,2"))), "[1],3,2,4,5")
    ' another queue altogether
    other = tqQueue("1,2,3,4,5", 0, "")
    for each p in other.queue
        p.qid = p.qid + 100
    end for
    tqCheck("flow: another queue is left alone", quFlowMerge(other, ask, tqIds("1,5,3,2,4")) = invalid)
    tqCheck("flow: no order, no change", quFlowMerge(st, ask, []) = invalid)
    st = tqQueue("1,2,3,4", 1, "3,1,0,2")
    got = quFlowMerge(st, quFlowAsk(st), tqIds("2,3,1"))
    tqEq("shuffled flow: the order it plays in", tqPlays(got), "4,[2],3,1")
    tqEq("shuffled flow: it stands as before", tqStands(got), "1,2,3,4")
end sub

sub tqTestUndo()
    st = tqQueue("1,2,3,4", 1, "")
    playing = st.queue[1].qid
    after = quClear(st)
    tqEq("undo: as it was", tqPlays(quBack(st, playing)), "1,[2],3,4")
    ' the music went on since: it plays on from there
    after = quRemove(st, 1)
    after.orderPos = 2
    tqEq("undo: the song that plays now plays on", tqPlays(quBack(st, after.queue[2].qid)), "1,2,[3],4")
    tqCheck("undo: not from a song that wasn't there", quBack(st, 99) = invalid and quBack(invalid, playing) = invalid)
end sub

sub tqTestWords()
    one = tqSongs("1")
    many = tqSongs("1,2,3")
    tqEq("words: next", quAddWords("next", one, false), "“s1” plays next")
    tqEq("words: next, repeating one song", quAddWords("next", one, true), "“s1” plays next, once repeat is off")
    tqEq("words: end", quAddWords("end", one, false), "“s1” is in the queue")
    tqEq("words: a set next", quAddWords("next", many, false), "3 songs play next")
    tqEq("words: a set at the end", quAddWords("end", many, false), "3 songs are in the queue")
    tqEq("words: nothing", quAddWords("end", [], false), "No songs here to add")
end sub

function tqRows(rows as object) as string
    out = ""
    for each r in rows
        if out <> "" then out = out + ","
        out = out + r.id
    end for
    return out
end function

sub tqTestMenu()
    st = tqQueue("1,2,3,4", 0, "")
    tqEq("menu: the first row", tqRows(quMenuRows(st, 0, "", false)), "down,remove,flow,clear")
    tqEq("menu: one in the middle", tqRows(quMenuRows(st, 1, "", false)), "tonext,up,down,remove,flow,clear")
    tqEq("menu: the last one", tqRows(quMenuRows(st, 2, "", false)), "tonext,up,remove,flow,clear")
    tqEq("menu: the whole queue", tqRows(quMenuRows(st, -1, "Removed “x”", false)), "flow,clear,undo")
    tqEq("menu: at a friend's there's no order", tqRows(quMenuRows(st, -1, "", true)), "clear")
    tqEq("menu: nothing next", tqRows(quMenuRows(tqQueue("1", 0, ""), -1, "", false)), "")
    tqEq("menu: nothing next, but it can come back", tqRows(quMenuRows(tqQueue("1", 0, ""), -1, "Cleared 3 songs", false)), "undo")
end sub

function tqRnd(state as object, n as integer) as integer
    state.x = (state.x * 7 + 11) mod 10007
    return state.x mod n
end function

' hundreds of changes in a row, shuffled and not, found songs and songs that
' aren't here among them: no row is ever lost or doubled, and the song that
' plays is the same after each
sub tqTestAnything()
    for each order in ["", "4,2,0,1,3,5"]
        st = tqQueue("1,2,?x,3,~4,~5", 1, order)
        ids = 100
        rnd = { x: 17 }
        bad = ""
        for turn = 1 to 300
            n = st.order.Count() - 1 - st.orderPos
            what = tqRnd(rnd, 7)
            gone = 0
            came = 0
            got = invalid
            if what = 0 or n = 0
                got = quAddNext(st, tqSongs("8,?y"))
                came = 2
            else if what = 1
                got = quAddEnd(st, tqSongs("9"))
                came = 1
            else if what = 2 or what = 3
                got = quMove(st, tqRnd(rnd, n), tqRnd(rnd, n))
            else if what = 4
                got = quRemove(st, tqRnd(rnd, n))
                gone = 1
            else if what = 5
                ask = quFlowAsk(st)
                if ask <> invalid
                    back = []
                    for i = ask.ids.Count() - 1 to 0 step -1
                        back.Push(ask.ids[i])
                    end for
                    got = quFlowMerge(st, ask, back)
                end if
            else if n > 12
                got = quClear(st)
                gone = n
            end if
            if got <> invalid
                ids = quStamp(got.queue, ids)
                why = tqWhole(st, got, gone, came)
                if why <> "" and bad = "" then bad = "turn " + iplIntStr(turn) + ", change " + iplIntStr(what) + ": " + why
                st = got
            end if
            ' the music goes on now and then
            if turn mod 9 = 0 and st.orderPos < st.order.Count() - 1 then st.orderPos = st.orderPos + 1
        end for
        tqEq("anything goes, nothing is lost: " + order, bad, "")
    end for
end sub
