' radiologic.brs: what plays when nobody picked the next song. a radio from
' a song, an album, an artist or a playlist, and the songs that follow when
' the queue runs low. pure: MusicSheet starts a radio, PlayerScreen keeps the
' queue going.

' ahead: songs left when the next ones are asked for. more: how many at a
' time. seeds and known: what a request says was just heard and is in the
' queue already. kept: played songs a long queue holds on to
function rdLimits() as object
    return { ahead: 2, more: 10, seeds: 5, known: 250, radio: 50, kept: 50, trimAt: 150, first: 100, batch: 50, apart: 20 }
end function

' ------------------------------------------------------------ asking for a radio

function rdSongPath(idStr as string, count as integer, recent as object, known as object) as string
    p = "/api/player/music/radio/" + idStr + "?count=" + iplIntStr(count)
    if recent.Count() > 0 then p = p + "&recent=" + hmJoinParts(recent, ",")
    if known.Count() > 0 then p = p + "&exclude=" + hmJoinParts(known, ",")
    return p
end function

' an album, an artist or a playlist. "" for anything else
function rdSetPath(kind as string, idStr as string, count as integer) as string
    if kind <> "album" and kind <> "artist" and kind <> "playlist" then return ""
    if not hmIsIntText(idStr) then return ""
    return "/api/player/music/radio/" + kind + "/" + idStr + "?count=" + iplIntStr(count)
end function

' an older server has a radio from one song only: where the songs of a set
' come from, to start from one of them
function rdSetSongsPath(kind as string, idStr as string) as string
    if kind = "album" then return "/api/library/v2/albums/" + idStr
    if kind = "artist" then return "/api/player/music/artist/" + idStr + "/top"
    if kind = "playlist" then return "/api/player/playlists/" + idStr
    if kind = "mix" then return "/api/player/discover-playlists/" + hmUrlEncode(idStr)
    return ""
end function

' the songs in that answer that are here, ready to play. spec is the sheet's
function rdSetPlayables(base as string, spec as object, data as dynamic) as object
    out = []
    if spec.kind = "album"
        d = muParseAlbumDetail(data)
        if d <> invalid then out = muPlayableTracks(base, d, muAlbumCoverUrl(base, d))
    else if spec.kind = "artist"
        for each t in muParseTopTracks(data)
            out.Push(muTopTrackPlayable(base, t, spec.title, ""))
        end for
    else if spec.kind = "playlist" or spec.kind = "mix"
        if spec.kind = "mix" then d = muParseDiscoverDetail(data) else d = muParsePlaylistDetail(data)
        if d = invalid then return out
        cover = ""
        if spec.kind = "playlist" then cover = hmResolveArtwork(base, d.imageUrl)
        for each s in d.songs
            if s.trackId >= 0
                p = muPlaylistItemPlayable(base, s, muSongCover(base, s, cover))
                ' a list set to "don't count plays" is known by its number
                if spec.kind = "mix" then p.mixKey = spec.id else p.playlistId = spec.id
                out.Push(p)
            end if
        end for
    end if
    return out
end function

' the library ids in that answer
function rdSetSongIds(kind as string, data as dynamic) as object
    out = []
    if kind = "album"
        d = muParseAlbumDetail(data)
        if d = invalid then return out
        for each t in d.tracks
            if muTrackIsOwned(t) then out.Push(t.idStr)
        end for
    else if kind = "artist"
        for each t in muParseTopTracks(data)
            out.Push(t.idStr)
        end for
    else if kind = "playlist"
        d = muParsePlaylistDetail(data)
        if d = invalid then return out
        for each s in d.songs
            if s.trackId > 0 then out.Push(s.trackIdStr)
        end for
    end if
    return out
end function

' {kind: "sonic" | "artist" | "none", seed, tracks}
function rdParseRadio(data as dynamic) as object
    out = { kind: "none", seed: invalid, tracks: muParseTopTracks(data) }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    k = hmPrimStr(data.kind)
    if k <> "" then out.kind = k
    seeds = muParseTopTracks({ tracks: [data.seed] })
    if seeds.Count() > 0 then out.seed = seeds[0]
    return out
end function

function rdPlayables(base as string, tracks as object) as object
    out = []
    for each t in tracks
        out.Push(muTopTrackPlayable(base, t, "", ""))
    end for
    return out
end function

' the queue a radio plays: the song it starts from first and never twice.
' marked, so the player keeps it going
function rdRadioQueue(base as string, first as dynamic, radio as object) as object
    lead = first
    if lead = invalid and radio.seed <> invalid then lead = muTopTrackPlayable(base, radio.seed, "", "")
    out = []
    leadId = ""
    if lead <> invalid
        out.Push(lead)
        leadId = lead.itemId
    end if
    for each p in rdPlayables(base, radio.tracks)
        if p.itemId <> leadId then out.Push(p)
    end for
    return rdMark(out, "radio")
end function

function rdMark(items as object, mark as string) as object
    for each p in items
        p[mark] = true
    end for
    return items
end function

' the line a radio starts with
function rdRadioWords(kind as string, radioKind as string, title as string) as string
    name = "this song"
    if kind <> "song" then name = "this " + kind
    if hmTrim(title) <> "" then name = "“" + title + "”"
    if radioKind <> "sonic" and radioKind <> "artist" then return "No songs to make a radio from " + name
    if kind <> "song" then return "Radio from " + name
    if radioKind = "sonic" then return "Sonic radio from " + name
    return "Artist radio from " + name
end function

function rdRadioFailed(title as string) as string
    if hmTrim(title) = "" then return "Couldn't start a radio from this song"
    return "Couldn't start a radio from “" + title + "”"
end function

' ------------------------------------------------------------ a queue running low

' what's still to come: how many, and whether it's all songs
function rdAhead(queue as object, order as object, orderPos as integer) as object
    out = { n: 0, songs: true }
    for i = orderPos + 1 to order.Count() - 1
        qi = order[i]
        if qi >= 0 and qi < queue.Count()
            out.n = out.n + 1
            if queue[qi].itemType <> "track" then out.songs = false
        end if
    end for
    return out
end function

' does the queue want more songs now? st: item (the one playing), ahead
' (rdAhead's), repeatMode, keepGoing (the profile's setting), source (it's a
' shuffle over everything). "batch": the shuffle's next ones, "more": songs
' like the last ones, "": no. a radio goes on by itself
function rdWants(st as object) as string
    item = st.item
    if item = invalid or item.itemType <> "track" or item.partyId <> "" then return ""
    if st.ahead.n > rdLimits().ahead or not st.ahead.songs then return ""
    if st.source and st.repeatMode <> "one" then return "batch"
    if st.repeatMode <> "off" then return ""
    if item.radio = true or st.keepGoing then return "more"
    return ""
end function

' what the songs that follow are marked with: a radio's stay a radio, the
' ones after a queue somebody made say so in the list
function rdMoreMark(item as object) as string
    if item.radio = true then return "radio"
    return "similar"
end function

' they go on from a playlist, so they count as its plays would
function rdCarry(items as object, item as object) as object
    for each p in items
        p.playlistId = item.playlistId
        p.mixKey = item.mixKey
    end for
    return items
end function

' what's next, by who picked it: {own, similar}
function rdNextCounts(queue as object, order as object, orderPos as integer) as object
    out = { own: 0, similar: 0 }
    for i = orderPos + 1 to order.Count() - 1
        if queue[order[i]].similar = true then out.similar = out.similar + 1 else out.own = out.own + 1
    end for
    return out
end function

' where the song is in the queue somebody made. "" past its end and in a
' radio, which has none
function rdTrackOf(queue as object, qIndex as integer) as string
    if qIndex < 0 or qIndex >= queue.Count() or queue.Count() < 2 then return ""
    if queue[qIndex].similar = true or queue[qIndex].radio = true then return ""
    ' the DJ's songs in between aren't somebody's either
    if hmPrimStr(queue[qIndex].dj) <> "" then return ""
    n = 0
    at = 0
    for i = 0 to queue.Count() - 1
        if queue[i].similar <> true and hmPrimStr(queue[i].dj) = "" then n = n + 1
        if i = qIndex then at = n
    end for
    return "Track " + iplIntStr(at) + " of " + iplIntStr(n)
end function

function rdQueueHead(counts as object) as string
    if counts.own = 0 and counts.similar > 0 then return "More like this"
    return "Up next · " + iplIntStr(counts.own)
end function

' the first song nobody picked, by its place in the list of what's next. -1:
' there's none, or the head says it already
function rdSimilarAt(queue as object, order as object, orderPos as integer) as integer
    for i = orderPos + 1 to order.Count() - 1
        if queue[order[i]].similar = true
            if i = orderPos + 1 then return -1
            return i - orderPos - 1
        end if
    end for
    return -1
end function

' the songs heard last, newest first, the one playing included
function rdHeard(queue as object, order as object, orderPos as integer, most as integer) as object
    out = []
    seen = {}
    i = orderPos
    while i >= 0 and out.Count() < most
        if i < order.Count()
            qi = order[i]
            if qi >= 0 and qi < queue.Count()
                p = queue[qi]
                if p.itemType = "track" and hmIsIntText(p.itemId) and not seen.DoesExist(p.itemId)
                    seen[p.itemId] = true
                    out.Push(p.itemId)
                end if
            end if
        end if
        i = i - 1
    end while
    return out
end function

' the library songs already in the queue, the last ones of a long one
function rdKnown(queue as object, most as integer) as object
    out = []
    i = queue.Count() - 1
    while i >= 0 and out.Count() < most
        p = queue[i]
        if p.itemType = "track" and hmIsIntText(p.itemId) then out.Push(p.itemId)
        i = i - 1
    end while
    return out
end function

' where the next songs come from: "" when nothing in the queue can lead there
function rdMorePath(queue as object, order as object, orderPos as integer) as string
    lim = rdLimits()
    heard = rdHeard(queue, order, orderPos, lim.seeds)
    if heard.Count() = 0 then return ""
    from = heard.Shift()
    return rdSongPath(from, lim.more, heard, rdKnown(queue, lim.known))
end function

' the ones not in the queue yet. an older server doesn't know what is
function rdFresh(queue as object, items as object) as object
    have = {}
    for each p in queue
        have[p.itemType + ":" + p.itemId] = true
    end for
    out = []
    for each p in items
        k = p.itemType + ":" + p.itemId
        if not have.DoesExist(k)
            have[k] = true
            out.Push(p)
        end if
    end for
    return out
end function

' after everything that's in the queue, whatever order it plays in
sub rdAppend(queue as object, order as object, items as object)
    for each p in items
        order.Push(queue.Count())
        queue.Push(p)
    end for
end sub

' a queue that never ends lets go of what played long ago: {queue, order,
' orderPos}, or invalid while it's short enough
function rdTrimPlayed(queue as object, order as object, orderPos as integer) as dynamic
    lim = rdLimits()
    cut = orderPos - lim.kept
    if queue.Count() <= lim.trimAt or cut <= 0 then return invalid
    gone = {}
    for i = 0 to cut - 1
        gone[iplIntStr(order[i])] = true
    end for
    outQueue = []
    moved = {}
    for i = 0 to queue.Count() - 1
        k = iplIntStr(i)
        if not gone.DoesExist(k)
            moved[k] = outQueue.Count()
            outQueue.Push(queue[i])
        end if
    end for
    outOrder = []
    for i = cut to order.Count() - 1
        outOrder.Push(moved[iplIntStr(order[i])])
    end for
    return { queue: outQueue, order: outOrder, orderPos: orderPos - cut }
end function

' ------------------------------------------------------------ a shuffle over everything
'
' the whole library, or all an artist has, in an order the server makes and
' hands out a batch at a time. source: {artist, seed, after}. every song
' comes once, then another round starts ("0"). an older server gives some
' songs at random each time, which goes on just as well.

function rdShuffleSource(artistId as string) as object
    return { artist: artistId, seed: "", after: "0" }
end function

function rdShufflePath(source as object, count as integer) as string
    p = "/api/library/v2/songs/shuffle?after=" + hmUrlEncode(source.after) + "&count=" + iplIntStr(count)
    if source.seed <> "" then p = p + "&seed=" + hmUrlEncode(source.seed)
    if source.artist <> "" then p = p + "&artist=" + source.artist
    return p
end function

' {items, source}: a batch and where the next one starts. invalid when it
' isn't one: an older server doesn't know the artist and shuffles everybody
function rdParseShuffle(base as string, data as dynamic, source as object) as dynamic
    if data = invalid or rkType(data) <> "roAssociativeArray" or rkType(data.songs) <> "roArray" then return invalid
    paged = data.DoesExist("next")
    if not paged and source.artist <> "" then return invalid
    out = { items: muSongsPlayables(base, muParseSongsPage(data).items), source: rdShuffleSource(source.artist) }
    if paged and hmPrimStr(data["next"]) <> ""
        out.source.after = hmPrimStr(data["next"])
        out.source.seed = hmPrimStr(data.seed)
    end if
    return out
end function

' a new round may open with what was just heard: those go to its end
function rdNewRound(queue as object, order as object, orderPos as integer, items as object) as object
    near = {}
    from = orderPos - rdLimits().apart + 1
    if from < 0 then from = 0
    for i = from to order.Count() - 1
        near[queue[order[i]].itemId] = true
    end for
    out = []
    late = []
    for each p in items
        if near.DoesExist(p.itemId) then late.Push(p) else out.Push(p)
    end for
    for each p in late
        out.Push(p)
    end for
    return out
end function

' ------------------------------------------------------------ a sonic adventure

' PlayerApiClient.parseSonicAdventure: {kind (default
' "none"), reason, tracks}, both ends included.
function rdParseAdventure(data as dynamic) as object
    out = { kind: "none", reason: "", tracks: [] }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    k = hmPrimStr(data.kind)
    if k <> "" then out.kind = k
    out.reason = hmStrOrNull(data.reason)
    out.tracks = muParseTopTracks(data)
    return out
end function

' how many songs a journey can have
function rdAdventureSteps() as object
    return [8, 12, 20, 30]
end function

function rdNextSteps(steps as integer) as integer
    all = rdAdventureSteps()
    for i = 0 to all.Count() - 2
        if all[i] = steps then return all[i + 1]
    end for
    return all[0]
end function

function rdAdventurePath(fromId as string, toId as string, steps as integer, avoid as object) as string
    p = "/api/player/music/adventure?from=" + fromId + "&to=" + toId + "&steps=" + iplIntStr(steps)
    if avoid.Count() > 0 then p = p + "&avoid=" + hmJoinParts(avoid, ",")
    return p
end function

' another way: around the songs in between of the ways seen so far, the last
' two hundred of them
function rdAvoid(avoid as object, tracks as object) as object
    all = []
    for each id in avoid
        all.Push(id)
    end for
    for i = 1 to tracks.Count() - 2
        all.Push(tracks[i].idStr)
    end for
    out = []
    from = all.Count() - 200
    if from < 0 then from = 0
    for i = from to all.Count() - 1
        out.Push(all[i])
    end for
    return out
end function

' a server that doesn't know what to go around gives the same way again
function rdSameWay(a as object, b as object) as boolean
    if a.Count() <> b.Count() then return false
    for i = 0 to a.Count() - 1
        if a[i].idStr <> b[i].idStr then return false
    end for
    return true
end function

' the sheet's rows. st: from, dest ({id, title}, dest invalid while it's being
' picked), query, songs, steps, tracks, busy, note
function rdAdventureRows(st as object) as object
    rows = []
    if st.dest = invalid
        words = st.query
        if words = "" then words = "Find the song to end on"
        rows.Push(rdRow("find", words, "", "search"))
        if st.busy then rows.Push(rdNote("Searching…"))
        if st.note <> "" then rows.Push(rdNote(st.note))
        for i = 0 to st.songs.Count() - 1
            s = st.songs[i]
            row = rdRow("dest", s.title, rdAdventureSongSub(s), "music_note")
            row.n = i
            rows.Push(row)
        end for
        return rows
    end if
    if st.busy
        rows.Push(rdNote("Planning the journey…"))
    else if st.note <> ""
        rows.Push(rdNote(st.note))
    end if
    if st.tracks.Count() >= 2
        rows.Push(rdRow("play", "Play", rdSongsAndTime(st.tracks), "play_arrow"))
        rows.Push(rdRow("other", "Another way", "The same two songs, around these", "shuffle"))
    end if
    if st.tracks.Count() >= 2 or st.busy then rows.Push(rdRow("steps", "Length", iplIntStr(st.steps) + " songs", "tune"))
    rows.Push(rdRow("again", "Another song", "", "search"))
    for i = 0 to st.tracks.Count() - 1
        t = st.tracks[i]
        row = rdRow("song", t.title, t.artist, "music_note")
        row.n = i
        rows.Push(row)
    end for
    return rows
end function

' a line between the rows, the focus goes past it
function rdNote(words as string) as object
    row = rdRow("", words, "", "")
    row.note = true
    return row
end function

function rdSongsAndTime(tracks as object) as string
    total = 0&
    for each t in tracks
        if t.durationMs > 0& then total = total + t.durationMs
    end for
    out = muPlural(tracks.Count(), "song")
    if total > 0& then out = out + " · " + iplIntStr(int(total / 60000&)) + " min"
    return out
end function

' SonicAdventureText.result: the journey's answer, in
' its words. A failed fetch (adv invalid) reads as the
' couldn't-plan line.
function rdAdventureText(adv as dynamic, toTitle as string) as string
    if adv = invalid then return "Couldn't plan that journey"
    if adv.tracks.Count() >= 2 then return "A journey of " + iplIntStr(adv.tracks.Count()) + " songs to “" + toTitle + "”"
    if adv.reason = "not_analysed" then return "The sound analysis hasn't reached one of these songs yet. Try another."
    if adv.reason = "not_playable" then return "That song isn't one this profile can play"
    return "No journey between these two yet"
end function

' SonicAdventureText.playable: at least the two ends.
function rdAdventurePlayable(adv as dynamic) as boolean
    if adv = invalid then return false
    return adv.tracks.Count() >= 2
end function

' The adventure sheet's search (quickSearchMusic with
' artists = 0, albums = 0, songs = 15): the songs of a
' MusicQuickSearch answer, LibSong-shaped, with the
' sheet's own filter (the journey's start is not a
' destination).
function rdAdventureSearch(data as dynamic, fromId as integer) as object
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    songs = data.songs
    if songs = invalid or rkType(songs) <> "roArray" then return out
    for each raw in songs
        if rkType(raw) = "roAssociativeArray"
            idv = hmIntOrInvalid(raw.id)
            if idv <> invalid and idv <> fromId
                out.Push({
                    id: idv, idStr: iplIntStr(idv),
                    title: hmPrimStr(raw.title),
                    artistName: hmStrOrNull(raw.artist_name),
                    albumTitle: hmStrOrNull(raw.album_title)
                })
            end if
        end if
    end for
    return out
end function

' A search song's second line (SonicAdventureUi): the
' artist and album that exist, joined " · ".
function rdAdventureSongSub(song as object) as string
    parts = []
    if song.artistName <> "" then parts.Push(song.artistName)
    if song.albumTitle <> "" then parts.Push(song.albumTitle)
    return hmJoinParts(parts, " · ")
end function

' ------------------------------------------------------------ the sheet's menu

' what the sheet offers: {id, label, detail, icon}. spec.rows are the page's
' own, first. a friend's music stays theirs: no radio from it here
function rdMenuRows(spec as object, visiting as boolean) as object
    out = []
    if spec.rows <> invalid
        for each r in spec.rows
            out.Push(r)
        end for
    end if
    ' music plays: this can go in its queue
    if spec.adding = true
        out.Push(rdRow("playnext", "Play next", "Right after the song that's playing", "playlist_play"))
        out.Push(rdRow("queue", "Add to queue", "After the songs you picked", "queue_music"))
    end if
    if visiting then return out
    song = (spec.kind = "song" and hmIsIntText(spec.id))
    if song or rdSetPath(spec.kind, spec.id, 1) <> ""
        detail = "Songs that go with it, and it never ends"
        if song then detail = "Songs like this one, and it never ends"
        out.Push(rdRow("radio", "Start radio", detail, "radio"))
    end if
    if song then out.Push(rdRow("adventure", "Sonic adventure", "A path from this song to another", "explore"))
    if spec.links <> invalid
        for each r in spec.links
            out.Push(r)
        end for
    end if
    return out
end function

' an album's or an artist's genres and its label: each has a page
function rdShelfLinks(genres as object, label as string) as object
    out = []
    for each g in hmTake(genres, 4)
        if hmTrim(g) <> "" then out.Push(rdRow("genre:" + g, g, "Everything here of this genre", "music_note"))
    end for
    if hmTrim(label) <> "" then out.Push(rdRow("label:" + label, label, "Everything here from this label", "label"))
    return out
end function

function rdRow(id as string, label as string, detail as string, icon as string) as object
    return { id: id, label: label, detail: detail, icon: icon }
end function

' a card on the music pages as the sheet's spec, or invalid
function rdCardSpec(item as object) as dynamic
    d = item.data
    if d = invalid then return invalid
    if item.kind = "album" or item.kind = "albumSim" or item.kind = "fansAlbum" then return { kind: "album", id: d.idStr, title: d.title, subtitle: d.artistName }
    if item.kind = "artist" then return { kind: "artist", id: d.idStr, title: d.name, subtitle: "" }
    if item.kind = "playlist" or item.kind = "featuredPl" then return { kind: "playlist", id: d.idStr, title: d.name, subtitle: "" }
    if item.kind = "discover" then return { kind: "mix", id: d.key, title: d.title, subtitle: "" }
    return invalid
end function
