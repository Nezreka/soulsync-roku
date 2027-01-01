' djlogic.brs: the DJ, which picks what plays next. the server picks the
' songs (/api/player/music/dj), this says which songs of the queue to ask
' about, where the picks go and which of them go out again. the same rules as
' the phone's (Dj.kt) and the web player's (dj-book.ts). pure: PlayerScreen
' asks and changes its queue (the dj... subs there).
'
' it only ever takes out songs it put in itself and that haven't played. the
' queue is looked at after every change (djLook), so it doesn't matter who
' made it: a song moved by hand, a shuffle and a radio that goes on all come
' down to the same few rules.
'
' a way to pick is a mode { id, name, about, holds }, from the server. one
' that holds stays with the song it was switched on with: its songs play
' first and the queue waits. the others put theirs in between.
'
' a row is known by its qid (queuelogic), as a text here.

function djLimits() as object
    ' atOnce: songs it plans for at a time, what comes later can still change.
    ' near: it asks again once one this near has nothing planned. held: songs
    ' of a mode that holds, heldAhead: how many are left when it's time for
    ' more. recent, exclude: the most a question says (core/player/dj.py)
    return { atOnce: 4, near: 2, held: 5, heldAhead: 2, recent: 20, exclude: 250 }
end function

' picked for the song after it too
function djPairs(modeId as string) as boolean
    return modeId = "bridge" or modeId = "double"
end function

' start: the song a mode that holds goes by. over: the server has no more for
' it. gaps: by the queue's own rows, what was put after each ({ next, picks }),
' next the row it was picked for besides. kept: the DJ's songs that are the
' person's now. refused: songs taken out by hand, they don't come again. gone:
' where those stood, one that's back was brought back. coming: its songs still
' to come when it last looked. swapped: sent away for others, they come back
' when there are none, and noOthers says that just happened
function djBook() as object
    return { mode: invalid, start: "", over: false, gaps: {}, kept: {}, refused: [], gone: {}, coming: {}, asked: "", shuffled: invalid, swapped: {}, noOthers: false }
end function

' the queue in the order it plays, as the DJ looks at it
function djRows(st as object) as object
    out = []
    for each i in st.order
        p = st.queue[i]
        song = ""
        if quInLibrary(p) then song = p.itemId
        out.Push({ row: iplIntStr(p.qid), song: song, pick: hmPrimStr(p.dj) <> "", nextUp: hmBoolOrDef(p.nextUp, false) })
    end for
    return out
end function

function djMine(b as object, r as object) as boolean
    return r.pick and not b.kept.DoesExist(r.row)
end function

sub djClean(b as object)
    b.over = false
    b.asked = ""
    b.gaps = {}
    b.coming = {}
end sub

sub djRefuse(b as object, song as string)
    if song = "" then return
    for each s in b.refused
        if s = song then return
    end for
    b.refused.Push(song)
end sub

' the picks still to come, as a set of rows
function djWaiting(b as object, rows as object, at as integer) as object
    out = {}
    for i = at + 1 to rows.Count() - 1
        if djMine(b, rows[i]) then out[rows[i].row] = true
    end for
    return out
end function

' something else, or (invalid) nothing at all. gives the rows that go
function djChooseMode(b as object, mode as dynamic, rows as object, at as integer) as object
    out = djWaiting(b, rows, at)
    now = invalid
    if at >= 0 and at < rows.Count() then now = rows[at]
    ' the one playing stays, and counts as one of theirs
    if now <> invalid and now.pick then b.kept[now.row] = true
    b.mode = mode
    b.start = ""
    if mode <> invalid and now <> invalid and mode.holds then b.start = now.song
    b.shuffled = invalid
    b.swapped = {}
    b.noOthers = false
    djClean(b)
    return out
end function

' the same again with other songs: the ones waiting go and don't come back
function djOtherSongs(b as object, rows as object, at as integer) as object
    out = djWaiting(b, rows, at)
    b.swapped = {}
    b.noOthers = false
    for each r in rows
        if out.DoesExist(r.row) and r.song <> ""
            b.swapped[r.song] = true
            djRefuse(b, r.song)
        end if
    end for
    djClean(b)
    return out
end function

' can it start here? one that holds needs the song playing, the others any
' song of the library that's still to come
function djCan(mode as object, rows as object, at as integer) as boolean
    if at < 0 or at >= rows.Count() then return false
    if mode.holds then return rows[at].song <> ""
    for i = at to rows.Count() - 1
        if rows[i].song <> "" then return true
    end for
    return false
end function

' the queue as it is now, at the place of the song playing: out, the rows to
' take out first (nOut of them), or else ask, the question to ask, or else
' done, when the last of its songs is on and there are no more
function djLook(b as object, rows as object, at as integer, mixed as boolean) as object
    todo = { out: {}, nOut: 0, ask: invalid, done: false }
    m2 = b.mode
    if m2 = invalid or at < 0 or at >= rows.Count() then return todo
    there = {}
    for each r in rows
        there[r.row] = true
    end for
    for each k in b.coming.Keys()
        if not there.DoesExist(k)
            djRefuse(b, b.coming[k])
            b.gone[k] = true
        end if
    end for
    turned = false
    if b.shuffled <> invalid then turned = b.shuffled <> mixed
    b.shuffled = mixed

    out = {}
    if not m2.holds
        out = djAstray(b, rows, at, m2)
    else if turned
        ' shuffled, they'd be anywhere in the queue
        out = djWaiting(b, rows, at)
    end if
    b.coming = {}
    nMine = 0
    for i = at + 1 to rows.Count() - 1
        r = rows[i]
        if djMine(b, r)
            nMine = nMine + 1
            if r.song <> "" and not out.DoesExist(r.row) then b.coming[r.row] = r.song
        end if
    end for
    if out.Count() > 0
        b.asked = ""
        todo.out = out
        todo.nOut = out.Count()
        return todo
    end if
    if b.over and nMine = 0
        todo.done = true
        return todo
    end if
    if m2.holds then ask = djMore(b, rows, at, m2, nMine) else ask = djBetween(b, rows, at, m2)
    if ask = invalid then return todo
    ' once for each song that plays, or it would ask a server that has nothing
    ' over and over
    asking = rows[at].row + "|" + m2.id + "|" + hmJoinParts(ask.rows, ",") + "|" + hmJoinParts(ask.nexts, ",") + "|" + iplIntStr(b.refused.Count())
    if ask.last then asking = asking + "|last"
    if asking = b.asked then return todo
    b.asked = asking
    todo.ask = ask
    return todo
end function

' picks that don't stand where they were put: the song before them is another
' one, or the one they lead to is
function djAstray(b as object, rows as object, at as integer, mode as object) as object
    own = ""
    for i = at to 0 step -1
        if own = "" and not djMine(b, rows[i]) then own = rows[i].row
    end for
    if djPairs(mode.id)
        line = []
        if own <> "" then line.Push(own)
        for i = at + 1 to rows.Count() - 1
            if not djMine(b, rows[i]) then line.Push(rows[i].row)
        end for
        for i = 0 to line.Count() - 1
            gap = b.gaps[line[i]]
            if gap <> invalid
                after = ""
                if i + 1 < line.Count() then after = line[i + 1]
                if gap.leadsTo <> "" and gap.leadsTo <> after then b.gaps.Delete(line[i])
            end if
        end for
    end if
    out = {}
    before = own
    for i = at + 1 to rows.Count() - 1
        r = rows[i]
        if not djMine(b, r)
            before = r.row
        else
            stands = false
            if before <> ""
                gap = b.gaps[before]
                if gap <> invalid then stands = gap.picks.DoesExist(r.row)
            end if
            if not stands
                if b.gone.DoesExist(r.row)
                    ' an undo put it somewhere else, as the queue had moved on:
                    ' it's theirs now
                    b.kept[r.row] = true
                    before = r.row
                else
                    out[r.row] = true
                end if
            end if
        end if
    end for
    ' the songs they were for get another
    for each k in b.gaps.Keys()
        lost = false
        for each p in b.gaps[k].picks
            if out.DoesExist(p) then lost = true
        end for
        if lost then b.gaps.Delete(k)
    end for
    return out
end function

' the queue's own songs from the one playing on
function djOwn(b as object, rows as object, at as integer) as object
    out = []
    for i = at to rows.Count() - 1
        if not djMine(b, rows[i]) then out.Push(rows[i])
    end for
    return out
end function

function djOpen(b as object, r as object) as boolean
    return r.song <> "" and not b.gaps.DoesExist(r.row)
end function

function djBetween(b as object, rows as object, at as integer, mode as object) as dynamic
    lim = djLimits()
    own = djOwn(b, rows, at)
    first = -1
    for i = 0 to own.Count() - 1
        if first < 0 and djOpen(b, own[i]) then first = i
        if first >= 0 or i >= lim.near then exit for
    end for
    if first < 0 then return invalid
    ask = { mode: mode.id, queue: [], last: false, start: "", count: 0, recent: [], exclude: [], rows: [], nexts: [] }
    i = first
    while i < own.Count() and ask.rows.Count() < lim.atOnce
        if not djOpen(b, own[i]) then exit while
        ask.rows.Push(own[i].row)
        ask.queue.Push(own[i].song)
        i = i + 1
    end while
    ' the one after them is only told, so that the last of them knows where it
    ' leads
    ask.last = true
    if i < own.Count()
        if own[i].song <> ""
            ask.queue.Push(own[i].song)
            ask.last = false
        end if
    end if
    if mode.id = "bridge" and ask.queue.Count() < 2 then return invalid
    for k = 0 to ask.rows.Count() - 1
        after = ""
        if first + k + 1 < own.Count() then after = own[first + k + 1].row
        ask.nexts.Push(after)
    end for
    here = 0
    for k = 0 to rows.Count() - 1
        if rows[k].row = ask.rows[0] then here = k
    end for
    ask.recent = djRecent(rows, here)
    ask.exclude = djNot(b, rows, at, ask.queue)
    return ask
end function

function djMore(b as object, rows as object, at as integer, mode as object, nMine as integer) as dynamic
    lim = djLimits()
    if b.over or b.start = "" or nMine >= lim.heldAhead then return invalid
    ask = { mode: mode.id, queue: [], last: false, start: b.start, count: lim.held, recent: djRecent(rows, at), exclude: [], rows: [rows[at].row], nexts: [] }
    if rows[at].song <> "" then ask.queue.Push(rows[at].song)
    ask.exclude = djNot(b, rows, at, ask.queue)
    return ask
end function

' the songs before this place, the newest first
function djRecent(rows as object, here as integer) as object
    out = []
    seen = {}
    k = here - 1
    while k >= 0 and out.Count() < djLimits().recent
        s = rows[k].song
        if s <> "" and not seen.DoesExist(s)
            seen[s] = true
            out.Push(s)
        end if
        k = k - 1
    end while
    return out
end function

' what it isn't to pick: what was taken out, the last ones first, and what's
' in the queue, the nearest first
function djNot(b as object, rows as object, at as integer, queue as object) as object
    most = djLimits().exclude
    seen = {}
    for each s in queue
        seen[s] = true
    end for
    out = []
    k = b.refused.Count() - 1
    while k >= 0 and out.Count() < most \ 2
        s = b.refused[k]
        if not seen.DoesExist(s)
            seen[s] = true
            out.Push(s)
        end if
        k = k - 1
    end while
    far = 0
    while out.Count() < most and (at - far >= 0 or at + far < rows.Count())
        for each k in [at - far, at + far]
            if k >= 0 and k < rows.Count() and out.Count() < most
                s = rows[k].song
                if s <> "" and not seen.DoesExist(s)
                    seen[s] = true
                    out.Push(s)
                end if
            end if
        end for
        far = far + 1
    end while
    return out
end function

function djModesPath() as string
    return "/api/player/music/dj"
end function

function djPath(ask as object) as string
    p = djModesPath() + "/" + ask.mode + "?queue=" + hmJoinParts(ask.queue, ",")
    if ask.last then p = p + "&last=1"
    if ask.start <> "" then p = p + "&start=" + ask.start
    if ask.count > 0 then p = p + "&count=" + iplIntStr(ask.count)
    if ask.recent.Count() > 0 then p = p + "&recent=" + hmJoinParts(ask.recent, ",")
    if ask.exclude.Count() > 0 then p = p + "&exclude=" + hmJoinParts(ask.exclude, ",")
    return p
end function

function djParseModes(data as dynamic) as object
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" or rkType(data.modes) <> "roArray" then return out
    for each raw in data.modes
        if rkType(raw) = "roAssociativeArray"
            one = { id: hmPrimStr(raw.id), name: hmPrimStr(raw.name), about: hmPrimStr(raw.about), holds: hmBoolOrDef(raw.holds, false) }
            if one.id <> "" and one.name <> "" then out.Push(one)
        end if
    end for
    return out
end function

' the answer: picks { at, mode, song, item }, at the song of the question it
' goes after; planned, how many of those had their turn, with a song or
' without; and the server's words when there are none
function djParse(base as string, data as dynamic, mode as string) as object
    out = { picks: [], planned: 0, message: "" }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    out.planned = hmIntOrDef(data.planned, 0)
    out.message = hmPrimStr(data.message)
    if rkType(data.picks) <> "roArray" then return out
    for each raw in data.picks
        if rkType(raw) = "roAssociativeArray"
            tracks = muParseTopTracks({ tracks: [raw.track] })
            if tracks.Count() = 1
                item = pbNormalizePlayable(muTopTrackPlayable(base, tracks[0], "", ""))
                way = hmPrimStr(raw.mode)
                if way = "" then way = mode
                if quInLibrary(item) then out.picks.Push({ at: hmIntOrDef(raw.at, 0), mode: way, song: item.itemId, item: item })
            end if
        end if
    end for
    return out
end function

' the answer put into the queue as it is by now: a song that played or went
' meanwhile gets nothing, nor one that leads somewhere else. gives { after,
' qid, pick } for each, the qids from nextQid on
function djTake(b as object, ask as object, got as object, rows as object, at as integer, nextQid as integer) as object
    puts = []
    if b.mode = invalid or at < 0 or at >= rows.Count() then return puts
    if b.mode.id <> ask.mode then return puts
    there = {}
    songs = {}
    for each r in rows
        there[r.row] = true
        if r.song <> "" then songs[r.song] = true
    end for
    ' another queue by now
    known = false
    for each r in ask.rows
        if there.DoesExist(r) then known = true
    end for
    if not known then return puts
    b.noOthers = got.picks.Count() = 0 and b.swapped.Count() > 0
    if b.noOthers
        stay = []
        for each s in b.refused
            if not b.swapped.DoesExist(s) then stay.Push(s)
        end for
        b.refused = stay
        b.swapped = {}
        return puts
    end if
    b.swapped = {}
    fresh = []
    for each p in got.picks
        if not songs.DoesExist(p.song)
            songs[p.song] = true
            fresh.Push(p)
        end if
    end for

    if b.mode.holds
        b.over = got.picks.Count() = 0
        ' behind its own songs, or else behind what somebody wants next
        after = rows[at].row
        mine = false
        for i = at + 1 to rows.Count() - 1
            if djMine(b, rows[i])
                mine = true
                after = rows[i].row
            end if
        end for
        i = at + 1
        while not mine and i < rows.Count()
            if not rows[i].nextUp then exit while
            after = rows[i].row
            i = i + 1
        end while
        for each p in fresh
            puts.Push({ after: after, qid: nextQid, pick: p })
            after = iplIntStr(nextQid)
            nextQid = nextQid + 1
        end for
        return puts
    end if

    own = djOwn(b, rows, at)
    for n = 0 to ask.rows.Count() - 1
        place = -1
        for i = 0 to own.Count() - 1
            if own[i].row = ask.rows[n] then place = i
        end for
        fits = n < got.planned and place >= 0 and not b.gaps.DoesExist(ask.rows[n])
        if fits
            leadsTo = ""
            if place + 1 < own.Count() then leadsTo = own[place + 1].row
            fits = leadsTo = ask.nexts[n]
        end if
        if fits
            after = ask.rows[n]
            gap = { leadsTo: ask.nexts[n], picks: {} }
            for each p in fresh
                if p.at = n
                    puts.Push({ after: after, qid: nextQid, pick: p })
                    after = iplIntStr(nextQid)
                    gap.picks[after] = true
                    nextQid = nextQid + 1
                end if
            end for
            b.gaps[ask.rows[n]] = gap
        end if
    end for
    return puts
end function

' the queue without the rows in out and with the puts behind the rows they go
' after, in the order it plays and in the one shuffle would go back to. the
' song playing never goes
function djPutIn(st as object, out as object, puts as object) as object
    playing = iplIntStr(st.queue[st.order[st.orderPos]].qid)
    follows = {}
    for each p in puts
        follows[p.after] = p
    end for
    queue = []
    place = {}
    for each p in st.queue
        row = iplIntStr(p.qid)
        if row = playing or not out.DoesExist(row)
            place[row] = queue.Count()
            queue.Push(p)
            from = p
            put = follows[row]
            while put <> invalid
                item = put.pick.item
                item.qid = put.qid
                item.dj = put.pick.mode
                ' in a radio it's part of that, and the radio goes on after it
                item.radio = from.radio = true
                item.similar = from.similar = true
                row = iplIntStr(put.qid)
                place[row] = queue.Count()
                queue.Push(item)
                put = follows[row]
            end while
        end if
    end for
    order = []
    orderPos = 0
    for i = 0 to st.order.Count() - 1
        row = iplIntStr(st.queue[st.order[i]].qid)
        if place.DoesExist(row)
            if i = st.orderPos then orderPos = order.Count()
            order.Push(place[row])
            put = follows[row]
            while put <> invalid
                row = iplIntStr(put.qid)
                order.Push(place[row])
                put = follows[row]
            end while
        end if
    end for
    return { queue: queue, order: order, orderPos: orderPos, shuffle: st.shuffle }
end function

' the queue before the last change (quBack). when the song playing came in
' since, it stands behind the last one before it that was there already
function djBack(before as object, st as object) as dynamic
    playing = st.queue[st.order[st.orderPos]]
    back = quBack(before, playing.qid)
    if back <> invalid or hmPrimStr(playing.dj) = "" then return back
    k = st.orderPos - 1
    while k >= 0
        back = quBack(before, st.queue[st.order[k]].qid)
        if back <> invalid
            back = djPutIn(back, {}, [{ after: iplIntStr(st.queue[st.order[k]].qid), qid: playing.qid, pick: { item: playing, mode: playing.dj } }])
            back.orderPos = back.orderPos + 1
            return back
        end if
        k = k - 1
    end while
    return invalid
end function

' ------------------------------------------------------------ words

function djWhat() as string
    return "Picks what plays next from your library, by how the songs sound. Your own queue stays."
end function

function djNeedsSong() as string
    return "The DJ needs a song from your library."
end function

function djNoMore() as string
    return "The DJ has nothing more to play here."
end function

' a refusal that ends it: this profile isn't allowed to, or the server is
' older. "" for any other, which is asked again with the next song
function djRefusal(httpCode as integer) as string
    if httpCode = 403 then return "This profile can't use the DJ."
    if httpCode = 404 then return "Your server doesn't know the DJ yet. Update it to use this."
    return ""
end function

' what it says about itself. dj: { mode, busy, line }, ahead its songs still
' to come
function djLine(dj as object, ahead as integer) as string
    if dj.line <> "" then return dj.line
    if dj.mode = invalid then return djWhat()
    if dj.busy then return "Looking for songs…"
    if ahead = 0 then return "Nothing of its is next. It looks again with every song."
    if ahead = 1 then return "One of its songs is coming up, marked in your queue."
    return iplIntStr(ahead) + " of its songs are coming up, marked in your queue."
end function

' the way a song of its was picked, "" for any other song
function djWay(item as object, modes as dynamic) as string
    id = hmPrimStr(item.dj)
    if id = "" then return ""
    if modes <> invalid
        for each one in modes
            if one.id = id then return one.name
        end for
    end if
    return "DJ"
end function

function djIcon(modeId as string) as string
    if modeId = "bridge" then return "swap_vert"
    if modeId = "twin" then return "graphic_eq"
    if modeId = "double" then return "repeat_one"
    if modeId = "mood" then return "favorite_border"
    if modeId = "artist" then return "person"
    if modeId = "era" then return "calendar_month"
    if modeId = "surprise" then return "auto_awesome"
    return "headphones"
end function

' the sheet's rows: { id, label, detail, icon, sel }. id "off", "others" or
' "way:" and the mode's
function djMenuRows(modes as dynamic, mode as dynamic) as object
    out = []
    list = modes
    if list = invalid
        list = []
        if mode <> invalid then list.Push(mode)
    end if
    if list.Count() = 0 then return out
    out.Push({ id: "off", label: "Off", detail: "Only what you queue.", icon: "stop", sel: mode = invalid })
    for each one in list
        sel = false
        if mode <> invalid then sel = mode.id = one.id
        out.Push({ id: "way:" + one.id, label: one.name, detail: one.about, icon: djIcon(one.id), sel: sel })
    end for
    if mode <> invalid then out.Push({ id: "others", label: "Pick other songs", detail: "None of the ones waiting now.", icon: "refresh", sel: false })
    return out
end function
