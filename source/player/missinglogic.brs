' missinglogic.brs: songs of an album, a playlist or a mix that aren't in the library.
' the server finds one online by its name (POST /api/player/music/missing) and
' it plays like any other, or it's passed over when nobody has it.
'
' one is looked up while the song before it plays, so the queue doesn't wait.
' the server has to let a paired device ask, and to sign the address it answers
' with (stream_url), since the Video node can't send the device's own header.
' mzOpen asks that first: where it doesn't, none of this shows.
'
' pure code, tests/test_missing.brs runs it.

function mzLimits() as object
    return { askMs: 22000, keepMs: 600000& }
end function

' the sound of a song that isn't there: 404 when the device may ask, 403 when
' it may not. ask only a server whose settings know about these songs
function mzOpenPath() as string
    return "/api/player/music/missing/none"
end function

function mzOpen(outcome as string, httpCode as integer) as boolean
    return outcome = "http_error" and httpCode = 404
end function

' can this row of a playlist be looked for? not one the profile hides
function mzCanFind(song as object) as boolean
    if song.trackId >= 0 or song.unplayable = "explicit" then return false
    return hmTrim(song.title) <> "" and hmTrim(song.artist) <> ""
end function

' it as something to play. its id is its name, so it's the same one twice
function mzItem(song as object, coverUrl as string) as object
    return {
        itemType: "track", itemId: "missing:" + lcase(hmTrim(song.artist) + "|" + hmTrim(song.title)),
        title: song.title, subtitle: song.artist, artwork: coverUrl, streamUrl: "",
        resumeMs: 0, durationMs: song.durationMs, parentId: "", missing: true, albumName: song.album
    }
end function

' a song of an album as a playlist would have it, by its own artists: nobody
' finds a compilation's songs under "Various Artists". invalid when it's here
' or has no name to look for
function mzAlbumSong(t as object, album as object) as dynamic
    if muTrackIsOwned(t) or not muTrackHasTitle(t) then return invalid
    artist = t.artistNames
    if artist = "" then artist = hmTrim(album.primaryArtistName)
    if artist = "" then return invalid
    return { trackId: -1, unplayable: "", title: hmTrim(t.title), artist: artist, album: album.title, durationMs: t.duration }
end function

' an album's songs that play, in its order: [{at: its place there, item}].
' missing: with the ones that aren't here
function mzAlbumQueue(base as string, album as object, coverUrl as string, missing as boolean) as object
    out = []
    for i = 0 to album.tracks.Count() - 1
        t = album.tracks[i]
        if muTrackIsOwned(t)
            out.Push({ at: i, item: muAlbumTrackPlayable(base, t, album, coverUrl) })
        else if missing
            song = mzAlbumSong(t, album)
            if song <> invalid then out.Push({ at: i, item: mzItem(song, coverUrl) })
        end if
    end for
    return out
end function

function mzBody(item as object) as string
    q = chr(34)
    out = "{" + q + "title" + q + ":" + vxEscapeJsonString(item.title) + "," + q + "artist" + q + ":" + vxEscapeJsonString(item.subtitle)
    if item.albumName <> "" then out = out + "," + q + "album" + q + ":" + vxEscapeJsonString(item.albumName)
    if item.durationMs > 0& then out = out + "," + q + "duration_ms" + q + ":" + vxLongToStr(item.durationMs)
    return out + "}"
end function

' what the server found: {url, mime, clip, durationMs, image, atMs}. url "" when
' there's nothing this device can play
function mzParse(outcome as string, data as dynamic, nowMs as longinteger) as object
    out = { url: "", mime: "", clip: false, durationMs: 0&, image: "", atMs: nowMs }
    if outcome <> "success" or data = invalid or rkType(data) <> "roAssociativeArray" then return out
    out.url = hmStrOrNull(data.stream_url)
    out.mime = hmStrOrNull(data.mime)
    out.clip = hmBoolOrDef(data.clip, false)
    secs = hmIntOrDef(data.seconds, 0)
    if secs > 0 then out.durationMs = secs * 1000&
    out.image = hmStrOrNull(data.image_url)
    return out
end function

' switched off, or not for this device: nobody asks again
function mzRefused(outcome as string, httpCode as integer) as boolean
    return outcome = "http_error" and (httpCode = 403 or httpCode = 409)
end function

' what's known about it, invalid when it has to be asked (again)
function mzKnown(found as object, item as object, nowMs as longinteger) as dynamic
    ' a song of a playlist you follow (soTheirs) brings its address along
    if item.streamUrl <> "" then return { url: item.streamUrl, mime: "", clip: false, durationMs: item.durationMs, image: "", atMs: nowMs }
    hit = found[item.itemId]
    if hit = invalid or nowMs - hit.atMs > mzLimits().keepMs then return invalid
    return hit
end function

' the next one to look up while a song plays: the first of what follows,
' past the ones nobody has. -1 when the next song is ready
function mzAhead(queue as object, order as object, orderPos as integer, found as object, nowMs as longinteger) as integer
    for i = orderPos + 1 to order.Count() - 1
        p = queue[order[i]]
        if p.missing <> true then return -1
        hit = mzKnown(found, p, nowMs)
        if hit = invalid then return order[i]
        if hit.url <> "" then return -1
    end for
    return -1
end function

' where the queue goes when this one can't be played, dir -1 for a person
' going back. {at, passed, dir}: at -1 when it ends, or when every song was
' passed over since one last played
function mzPass(queue as object, order as object, orderPos as integer, passed as integer, dir as integer, repeatMode as string, off as boolean, found as object, nowMs as longinteger) as object
    at = orderPos
    while true
        passed = passed + 1
        if passed >= order.Count() then exit while
        at = at + dir
        if at < 0
            ' nothing playable before it: on it goes
            at = orderPos + 1
            dir = 1
        end if
        if at >= order.Count()
            if repeatMode <> "all" then exit while
            at = 0
        end if
        p = queue[order[at]]
        if p.missing <> true then return { at: at, passed: passed, dir: dir }
        if not off or p.streamUrl <> ""
            hit = mzKnown(found, p, nowMs)
            if hit = invalid or hit.url <> "" then return { at: at, passed: passed, dir: dir }
        end if
    end while
    return { at: -1, passed: passed, dir: dir }
end function

' the line under its name
function mzLine(item as object) as string
    if item.missing <> true or item.streamUrl <> "" then return item.subtitle
    if item.clip = true then return hmJoinParts([item.subtitle, "30 s clip"], " · ")
    return hmJoinParts([item.subtitle, "Not in your library"], " · ")
end function
