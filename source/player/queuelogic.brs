' queuelogic.brs: changing what's next in the music queue.
'
' The queue is three things (PlayerScreen): queue, the songs; order, the
' places in it in the order they play; orderPos, where the one playing is
' in that order. With shuffle off the order is 0, 1, 2 and so on. With
' shuffle on, queue keeps the order the songs came in, so turning shuffle
' off finds it again.
'
' Every change here takes a state { queue, order, orderPos, shuffle } and
' gives back a new one, or invalid when there is nothing to change. The
' old one stays as it was (that's the undo). All of them go through
' quBuild, which takes the whole list of what's next: nothing gets lost or
' doubled on the way, and the song that plays is never touched.
'
' A row is known by its qid (quStamp), never by its song: the same song can
' be in the queue twice, and rows move while an answer is on its way.

' every row its own number. next is the first free one, returns the next
' free one after
function quStamp(queue as object, nextId as integer) as integer
    n = nextId
    for each p in queue
        if p.qid = invalid
            p.qid = n
            n = n + 1
        end if
    end for
    return n
end function

' what's next, as rows: { i, item }, i the place in the queue, -1 for a
' song that isn't in it yet
function quAhead(st as object) as object
    out = []
    for at = st.orderPos + 1 to st.order.Count() - 1
        i = st.order[at]
        out.Push({ i: i, item: st.queue[i] })
    end for
    return out
end function

function quOpen(st as object) as boolean
    return st.queue.Count() > 0 and st.orderPos >= 0 and st.orderPos < st.order.Count()
end function

' the queue with these rows after the one playing. shuffled, songs that are
' new go into the unshuffled queue at place newAt
function quBuild(st as object, ahead as object, newAt as integer) as object
    plain = not st.shuffle
    if plain
        for at = 0 to st.order.Count() - 1
            if st.order[at] <> at then plain = false
        end for
    end if
    queue = []
    order = []
    if plain
        for at = 0 to st.orderPos
            order.Push(at)
            queue.Push(st.queue[at])
        end for
        for each r in ahead
            order.Push(queue.Count())
            queue.Push(r.item)
        end for
        return { queue: queue, order: order, orderPos: st.orderPos, shuffle: st.shuffle }
    end if

    ' who stays, and where each one goes
    n = st.queue.Count()
    stays = []
    place = []
    for i = 0 to n - 1
        stays.Push(invalid)
        place.Push(-1)
    end for
    for at = 0 to st.orderPos
        stays[st.order[at]] = st.queue[st.order[at]]
    end for
    fresh = []
    for each r in ahead
        if r.i >= 0 then stays[r.i] = r.item else fresh.Push(r)
    end for
    for i = 0 to n
        if i = newAt or (i = n and newAt > n)
            for each r in fresh
                r.at = queue.Count()
                queue.Push(r.item)
            end for
        end if
        if i < n
            if stays[i] <> invalid
                place[i] = queue.Count()
                queue.Push(stays[i])
            end if
        end if
    end for
    for at = 0 to st.orderPos
        order.Push(place[st.order[at]])
    end for
    for each r in ahead
        if r.i >= 0 then order.Push(place[r.i]) else order.Push(r.at)
    end for
    return { queue: queue, order: order, orderPos: st.orderPos, shuffle: st.shuffle }
end function

' ------------------------------------------------------------ adding

' somebody picked these: they aren't "more like this". in a radio they are
' part of it, so it goes on after them
function quPicked(st as object, items as object) as object
    radio = st.queue[st.order[st.orderPos]].radio = true
    rows = []
    for each p in items
        p.similar = false
        p.radio = radio
        rows.Push({ i: -1, item: p })
    end for
    return rows
end function

' right after the song that plays
function quAddNext(st as object, items as object) as dynamic
    if not quOpen(st) or items.Count() = 0 then return invalid
    rows = quPicked(st, items)
    ' they stay in front of what the DJ finds
    for each r in rows
        r.item.nextUp = true
    end for
    rows.Append(quAhead(st))
    return quBuild(st, rows, st.order[st.orderPos] + 1)
end function

' after everything somebody picked, before the ones the player found by
' itself to keep the music going
function quAddEnd(st as object, items as object) as dynamic
    if not quOpen(st) or items.Count() = 0 then return invalid
    ahead = quAhead(st)
    cut = ahead.Count()
    while cut > 0 and ahead[cut - 1].item.similar = true
        cut = cut - 1
    end while
    rows = []
    for k = 0 to cut - 1
        rows.Push(ahead[k])
    end for
    rows.Append(quPicked(st, items))
    for k = cut to ahead.Count() - 1
        rows.Push(ahead[k])
    end for
    ' in the unshuffled queue: before the found ones at its end too
    newAt = st.queue.Count()
    while newAt > 0 and st.queue[newAt - 1].similar = true
        newAt = newAt - 1
    end while
    playing = st.order[st.orderPos]
    if newAt <= playing then newAt = playing + 1
    return quBuild(st, rows, newAt)
end function

' ------------------------------------------------------------ one row

' where a row is in what's next, -1 when it isn't there any more
function quPlaceOf(st as object, qid as dynamic) as integer
    if qid = invalid or not quOpen(st) then return -1
    for at = st.orderPos + 1 to st.order.Count() - 1
        if st.queue[st.order[at]].qid = qid then return at - st.orderPos - 1
    end for
    return -1
end function

' a row to another place in what's next
function quMove(st as object, fromAt as integer, toAt as integer) as dynamic
    if not quOpen(st) then return invalid
    ahead = quAhead(st)
    n = ahead.Count()
    if fromAt = toAt or fromAt < 0 or toAt < 0 or fromAt >= n or toAt >= n then return invalid
    moved = ahead[fromAt]
    rows = []
    for k = 0 to n - 1
        if k <> fromAt then rows.Push(ahead[k])
    end for
    out = []
    for k = 0 to rows.Count()
        if k = toAt then out.Push(moved)
        if k < rows.Count() then out.Push(rows[k])
    end for
    ' one of the DJ's put somewhere by hand is theirs now
    if hmPrimStr(moved.item.dj) <> ""
        copy = {}
        copy.Append(moved.item)
        copy.dj = ""
        moved.item = copy
    end if
    ' a found song put in front of a picked one is picked now
    if moved.item.similar = true and toAt + 1 < n
        if out[toAt + 1].item.similar <> true
            copy = {}
            copy.Append(moved.item)
            copy.similar = false
            moved.item = copy
        end if
    end if
    return quBuild(st, out, st.queue.Count())
end function

function quRemove(st as object, at as integer) as dynamic
    if not quOpen(st) then return invalid
    ahead = quAhead(st)
    if at < 0 or at >= ahead.Count() then return invalid
    ahead.Delete(at)
    return quBuild(st, ahead, st.queue.Count())
end function

' nothing after the song that plays
function quClear(st as object) as dynamic
    if not quOpen(st) then return invalid
    if st.orderPos >= st.order.Count() - 1 then return invalid
    return quBuild(st, [], st.queue.Count())
end function

' ------------------------------------------------------------ order by sound

function quFlowPath() as string
    return "/api/analysis/automix/flow"
end function

function quInLibrary(p as object) as boolean
    return p.itemType = "track" and p.missing <> true and hmIsIntText(p.itemId)
end function

' what to ask: { ids, seed, rows }, ids the song playing and the ones after
' it, at most 200, rows the qids that were next then. what somebody picked is
' ordered, and what the player found stays after it; with nothing picked left,
' the found ones are. invalid when there's nothing to put in order
function quFlowAsk(st as object) as dynamic
    if not quOpen(st) then return invalid
    playing = st.queue[st.order[st.orderPos]]
    if not quInLibrary(playing) then return invalid
    ahead = quAhead(st)
    picked = false
    for each r in ahead
        if r.item.similar <> true then picked = true
    end for
    out = { ids: [playing.itemId], seed: playing.itemId, rows: {} }
    for each r in ahead
        if not picked or r.item.similar <> true
            out.rows[iplIntStr(r.item.qid)] = true
            if quInLibrary(r.item) and out.ids.Count() < 200 then out.ids.Push(r.item.itemId)
        end if
    end for
    if out.ids.Count() < 3 then return invalid
    return out
end function

function quFlowBody(ask as object) as string
    return "{""track_ids"":[" + hmJoinParts(ask.ids, ",") + "],""seed_track_id"":" + ask.seed + "}"
end function

' the order in the answer, as texts. [] when there's none
function quFlowIds(data as dynamic) as object
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" or rkType(data.track_ids) <> "roArray" then return out
    for each v in data.track_ids
        id = hmIntOrInvalid(v)
        if id <> invalid then out.Push(iplIntStr(id))
    end for
    return out
end function

' has anybody listened to these songs? without that the order says nothing
function quFlowKnows(data as dynamic) as boolean
    if data = invalid or rkType(data) <> "roAssociativeArray" or rkType(data.metrics) <> "roAssociativeArray" then return true
    return hmIntOrDef(data.metrics.total_count, 0) < 3 or hmIntOrDef(data.metrics.analyzed_count, 2) >= 2
end function

' the answer, put on the queue as it is by now: songs came, went and played
' while it was on its way. what was put in front meanwhile stays in front, a
' song that's in there twice keeps both rows, and what the answer doesn't
' name goes after, as it stood. invalid for another queue altogether
function quFlowMerge(st as object, ask as object, ids as object) as dynamic
    if not quOpen(st) or ids.Count() < 2 then return invalid
    ahead = quAhead(st)
    first = -1
    for k = 0 to ahead.Count() - 1
        if first < 0 and quAsked(ask, ahead[k].item) then first = k
    end for
    if first < 0 then return invalid
    places = {}
    for k = first to ahead.Count() - 1
        p = ahead[k].item
        if quInLibrary(p) and quAsked(ask, p)
            if not places.DoesExist(p.itemId) then places[p.itemId] = []
            places[p.itemId].Push(k)
        end if
    end for
    rows = []
    for k = 0 to first - 1
        rows.Push(ahead[k])
    end for
    placed = {}
    for each id in ids
        if id <> ask.seed and places.DoesExist(id)
            if places[id].Count() > 0
                k = places[id].Shift()
                placed[iplIntStr(k)] = true
                rows.Push(ahead[k])
            end if
        end if
    end for
    for k = first to ahead.Count() - 1
        if not placed.DoesExist(iplIntStr(k)) then rows.Push(ahead[k])
    end for
    return quBuild(st, rows, st.queue.Count())
end function

function quAsked(ask as object, p as object) as boolean
    if p.qid = invalid then return false
    return ask.rows.DoesExist(iplIntStr(p.qid))
end function

' ------------------------------------------------------------ undo

' the queue before the last change, with the song that plays now playing on.
' invalid when that one wasn't in it
function quBack(before as object, qid as dynamic) as dynamic
    if before = invalid or qid = invalid then return invalid
    for at = 0 to before.order.Count() - 1
        if before.queue[before.order[at]].qid = qid
            return { queue: before.queue, order: before.order, orderPos: at, shuffle: before.shuffle }
        end if
    end for
    return invalid
end function

' ------------------------------------------------------------ words

function quAddWords(where as string, items as object, repeatOne as boolean) as string
    n = items.Count()
    if n = 0 then return "No songs here to add"
    if n = 1
        what = "“" + items[0].title + "”"
        if where <> "next" then return what + " is in the queue"
        if repeatOne then return what + " plays next, once repeat is off"
        return what + " plays next"
    end if
    what = iplIntStr(n) + " songs"
    if where <> "next" then return what + " are in the queue"
    if repeatOne then return what + " play next, once repeat is off"
    return what + " play next"
end function

' the queue's menu: { id, label, detail, icon }. at is the row it was opened
' on, -1 for the whole queue. undo is what the last change was, "" for none
function quMenuRows(st as object, at as integer, undo as string, visiting as boolean) as object
    n = 0
    if quOpen(st) then n = st.order.Count() - 1 - st.orderPos
    out = []
    if at >= 0 and at < n
        if at > 0
            out.Push(quRow("tonext", "Play next", "Right after this song", "playlist_play"))
            out.Push(quRow("up", "Move up", "", "arrow_upward"))
        end if
        if at < n - 1 then out.Push(quRow("down", "Move down", "", "arrow_downward"))
        out.Push(quRow("remove", "Remove", "", "close"))
    end if
    if not visiting and quFlowAsk(st) <> invalid then out.Push(quRow("flow", "Order by sound", "Songs that go well together follow each other", "graphic_eq"))
    if n > 0 then out.Push(quRow("clear", "Clear what's next", muPlural(n, "song"), "delete_outline"))
    if undo <> "" then out.Push(quRow("undo", "Undo", undo, "undo"))
    return out
end function

function quRow(id as string, label as string, detail as string, icon as string) as object
    return { id: id, label: label, detail: detail, icon: icon }
end function
