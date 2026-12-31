' musiclogic.brs — pure logic for the music milestone: the
' library v2 / stats / playlists decoders, the format helpers,
' the sort orders, the playable builders, the liked-tracks
' state, the request-track wire, and the For You / playlists
' hub derivations. No SceneGraph, no tasks: screens hand it
' parsed JSON and base URLs, it hands back plain data.
'
' Direct translations of the Android code at main
' dece11dcae117ae8aa5eea50adb793068583615a (app 0.8.4):
'   android/core/player/.../PlayerModels.kt (LibArtist,
'     LibAlbum, LibSong, LibTrack + isOwned / displayTitle /
'     isRequestable, LibArtistDetail, LibAlbumDetail,
'     MusicPlaylist, PlaylistDetail, DiscoverPlaylistDetail,
'     DiscoverPlaylistSummary, Stats*, ArtistTopTrack,
'     ArtistListeningStats, AlbumMore)
'   android/core/player/.../MusicModels.kt (MusicChannel,
'     MusicChannelTrack)
'   android/core/player/.../PlayerApiClient.kt (the fetch*
'     decoders: fetchAlbumsPage, fetchArtistsPage,
'     fetchSongsPage, fetchArtistDetail, fetchAlbumDetail,
'     fetchPlaylists, fetchPlaylistDetail,
'     fetchDiscoverPlaylists, fetchDiscoverPlaylistDetail,
'     fetchMusicChannels, fetchListeningStats,
'     fetchRecentStatsTracks, fetchArtistTopTracks,
'     fetchArtistYourPlays, fetchAlbumMore,
'     requestMusicTrack, resolveStatsTrack)
'   android/core/player/.../FlexibleNumbers.kt
'     (LenientLong / LenientInt: a number, a float, or a
'     string whose leading number is read; anything else is
'     absent)
'   android/core/player/.../PageShelves.kt
'     (DEFAULT_ROWS["music"])
'   android/app/.../player/MusicScreens.kt (the page's
'     derivations: rails, era rail, stations, hub hero /
'     chips, formatArtistMeta, formatTrackDuration,
'     formatTotalAlbumDuration)
'   android/app/.../player/CinemaMusicDetailScreens.kt
'     (fmtMusicBytes, fmtMusicDuration, fmtAlbumTotalRuntime,
'     the audio badge, the artist page derivations)
'   android/app/.../player/MusicSorts.kt (the sort orders)
'   android/app/.../player/MusicTrackActions.kt
'     (LikedTracksState)
'   android/app/.../player/AlbumMoreRows.kt
'     (AlbumMoreRules.playlistLine)
'
' Conventions, matching homelogic/videologic: wire values are
' coerced, never trusted; a mistyped field degrades to the
' Android decode default. Nullable longs (durations, ids on
' tracks) ride as a value plus the -1 sentinel for absent —
' durations are the server's raw numbers: the display rules
' treat a raw value > 10000 as milliseconds, else seconds,
' exactly as Android's formatTrackDuration does.

' ------------------------------------------------------------ lenient numbers

function muToLong(v as double) as longinteger
    ' Float/Double -> LongInteger conversion truncates toward
    ' zero, matching Kotlin's Double.toLong().
    return v
end function

function muKotlinDouble(t as string) as dynamic
    ' Kotlin's String.toDoubleOrNull over the whole text:
    ' an optional sign, a mantissa (digits with an optional
    ' fraction, or a bare fraction), and an optional decimal
    ' exponent. Returns the Double, or invalid when the text
    ' is not exactly a number ("+42" and "1e3" parse; junk
    ' anywhere fails the whole read).
    if t = "" then return invalid
    i = 1
    if left(t, 1) = "-" or left(t, 1) = "+" then i = 2
    if i > len(t) then return invalid
    mant = ""
    expPart = ""
    seenDot = false
    seenDigit = false
    seenExp = false
    while i <= len(t)
        c = mid(t, i, 1)
        if seenExp
            expPart = expPart + c
        else if c = "e" or c = "E"
            seenExp = true
        else if c = "."
            if seenDot then return invalid
            seenDot = true
            mant = mant + c
        else if c >= "0" and c <= "9"
            seenDigit = true
            mant = mant + c
        else
            return invalid
        end if
        i = i + 1
    end while
    if not seenDigit then return invalid
    v = val(mant)
    if seenExp
        ' the exponent is its own signed integer
        if expPart = "" then return invalid
        j = 1
        if left(expPart, 1) = "-" or left(expPart, 1) = "+" then j = 2
        if j > len(expPart) then return invalid
        for k = j to len(expPart)
            c = mid(expPart, k, 1)
            if c < "0" or c > "9" then return invalid
        end for
        e = val(expPart)
        if e > 400 then return invalid
        if e < -400 then return 0.0
        v = v * (10.0 ^ e)
    end if
    if left(t, 1) = "-" then v = -v
    return v
end function

function muLenientText(s as string) as dynamic
    ' lenientNumber() over the primitive's text: the whole
    ' trimmed text as a Double (toDoubleOrNull semantics —
    ' sign and exponent forms included), else the leading
    ' number (Regex ^-?\d[\d,]*(\.\d+)?, commas stripped),
    ' else absent.
    t = hmTrim(s)
    if t = "" then return invalid
    dv = muKotlinDouble(t)
    if dv <> invalid then return muToLong(dv)
    ' leading number: optional '-', a digit, then digits and
    ' commas, then an optional fraction
    i = 1
    if left(t, 1) = "-" then i = 2
    if i > len(t) then return invalid
    c = mid(t, i, 1)
    if c < "0" or c > "9" then return invalid
    num = ""
    if i = 2 then num = "-"
    seenDot = false
    while i <= len(t)
        c = mid(t, i, 1)
        if c >= "0" and c <= "9"
            num = num + c
        else if c = ","
            ' stripped, part of the number run
        else if c = "." and not seenDot
            ' the fraction only counts with a digit after it
            nxt = mid(t, i + 1, 1)
            if nxt < "0" or nxt > "9" then exit while
            seenDot = true
            num = num + c
        else
            exit while
        end if
        i = i + 1
    end while
    if num = "" or num = "-" then return invalid
    return muToLong(val(num))
end function

function muLenientLong(v as dynamic) as dynamic
    ' LenientLongSerializer: a LongInteger, or invalid when the
    ' wire value carries no readable number.
    if v = invalid then return invalid
    t = rkType(v)
    if t = "LongInteger" then return v
    if t = "Integer" then return v + 0&
    if t = "Float" or t = "Double" then return muToLong(v)
    if t = "String" or t = "roString" then return muLenientText(v)
    if t = "Boolean" then return muLenientText(hmPrimStr(v))
    return invalid
end function

function muLongOr(v as dynamic, def as longinteger) as longinteger
    r = muLenientLong(v)
    if r = invalid then return def
    return r
end function

function muPlainLong(v as dynamic) as dynamic
    ' A plain (non-lenient) Kotlin Long read, kotlinx-style:
    ' an integral number passes, integral numeric text
    ' parses (the JsonPrimitive content feed), and anything
    ' else — a fractional value above all — fails the read
    ' instead of truncating.
    if v = invalid then return invalid
    t = rkType(v)
    if t = "LongInteger" then return v
    if t = "Integer" then return v + 0&
    if t = "Float" or t = "Double"
        lv = muToLong(v)
        if v = lv then return lv
        return invalid
    end if
    if t = "String" or t = "roString"
        if hmIsIntText(hmTrim(v)) then return muToLong(val(hmTrim(v)))
    end if
    return invalid
end function

function muContentLong(v as dynamic) as dynamic
    ' JsonPrimitive.content.toLongOrNull(): an integer
    ' number or integer text parses; a float's content
    ' always carries a fraction or exponent and fails, as
    ' does any junk text.
    if v = invalid then return invalid
    t = rkType(v)
    if t = "LongInteger" then return v
    if t = "Integer" then return v + 0&
    if t = "String" or t = "roString"
        if hmIsIntText(hmTrim(v)) then return muToLong(val(hmTrim(v)))
    end if
    return invalid
end function

function muStrictInt(v as dynamic) as dynamic
    ' A plain Kotlin Int read (the page-envelope ids):
    ' integral numbers and integral numeric text pass;
    ' fractional values and junk fail.
    lv = muPlainLong(v)
    if lv = invalid then return invalid
    return int(lv)
end function

function muStrList(raw as dynamic) as object
    out = []
    if raw = invalid or rkType(raw) <> "roArray" then return out
    for each e in raw
        out.Push(hmPrimStr(e))
    end for
    return out
end function

' ------------------------------------------------------------ library models

function muParseAlbum(raw as dynamic, untitled as boolean) as object
    ' LibAlbum. id has no Kotlin default: an album without one
    ' cannot be keyed and is dropped by the caller. The id is
    ' a plain Int: a fractional value fails the read.
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    id = muStrictInt(raw.id)
    if id = invalid then return invalid
    title = hmPrimStr(raw.title)
    ' fetchAlbumsPage / fetchAlbumDetail map a blank title to
    ' UNTITLED_ALBUM; albums embedded in an artist detail keep
    ' the raw title (the caller picks via `untitled`).
    if untitled and hmTrim(title) = "" then title = "Untitled album"
    yr = hmIntOrInvalid(raw.year)
    yrVal = -1
    if yr <> invalid then yrVal = yr
    artistId = hmIntOrInvalid(raw.artist_id)
    artistIdVal = -1
    if artistId <> invalid then artistIdVal = artistId
    return {
        id: id,
        idStr: hmIdStr(id),
        title: title,
        albumType: hmPrimStr(raw.album_type),
        year: yrVal,
        imageUrl: hmStrOrNull(raw.image_url),
        remoteImageUrl: hmStrOrNull(raw.remote_image_url),
        artistId: artistIdVal,
        artistName: hmPrimStr(raw.artist_name),
        trackCount: hmIntOrDef(raw.track_count, 0),
        tracksPresent: hmIntOrDef(raw.tracks_present, 0),
        ' "discography": a release its artist has that nobody added here
        isHere: hmPrimStr(raw.origin) <> "discography" or hmIntOrDef(raw.tracks_present, 0) > 0
    }
end function

function muParseAlbumsPage(data as dynamic) as object
    ' AlbumsEnvelope{albums, pagination{has_next}} with the
    ' fetchAlbumsPage fallback: hasNext = pagination.hasNext
    ' ?: (items.size >= limit) — the caller passes its limit
    ' through muAlbumsHasNext.
    out = { items: [], hasNextRaw: invalid }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if data.DoesExist("albums") and rkType(data.albums) = "roArray"
        for each raw in data.albums
            a = muParseAlbum(raw, true)
            if a <> invalid then out.items.Push(a)
        end for
    end if
    if data.DoesExist("pagination") and rkType(data.pagination) = "roAssociativeArray"
        out.hasNextRaw = hmBoolOrInvalid(data.pagination.has_next)
    end if
    return out
end function

function muPageHasNext(parsed as object, limit as integer) as boolean
    if parsed.hasNextRaw <> invalid then return parsed.hasNextRaw
    return parsed.items.Count() >= limit
end function

function muParseArtist(raw as dynamic) as object
    ' LibArtist. id has no Kotlin default, and is a plain
    ' Int (fractional fails).
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    id = muStrictInt(raw.id)
    if id = invalid then return invalid
    return {
        id: id,
        idStr: hmIdStr(id),
        name: hmPrimStr(raw.name),
        imageUrl: hmStrOrNull(raw.image_url),
        remoteImageUrl: hmStrOrNull(raw.remote_image_url),
        genres: muStrList(raw.genres),
        albumCount: hmIntOrDef(raw.album_count, 0),
        trackCount: hmIntOrDef(raw.track_count, 0)
    }
end function

function muParseArtistsPage(data as dynamic) as object
    out = { items: [], hasNextRaw: invalid }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if data.DoesExist("artists") and rkType(data.artists) = "roArray"
        for each raw in data.artists
            a = muParseArtist(raw)
            if a <> invalid then out.items.Push(a)
        end for
    end if
    if data.DoesExist("pagination") and rkType(data.pagination) = "roAssociativeArray"
        out.hasNextRaw = hmBoolOrInvalid(data.pagination.has_next)
    end if
    return out
end function

function muParseSong(raw as dynamic) as object
    ' LibSong. id has no Kotlin default, and is a plain
    ' Int (fractional fails).
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    id = muStrictInt(raw.id)
    if id = invalid then return invalid
    albumId = hmIntOrInvalid(raw.album_id)
    albumIdVal = -1
    if albumId <> invalid then albumIdVal = albumId
    return {
        id: id,
        idStr: hmIdStr(id),
        title: hmPrimStr(raw.title),
        artistName: hmPrimStr(raw.artist_name),
        ' LibSong.artistName is nullable: absent/null is a
        ' different value from a present-but-empty name (the
        ' playable subtitle and the like key both read the
        ' distinction)
        hasArtist: raw.DoesExist("artist_name") and raw.artist_name <> invalid,
        albumTitle: hmPrimStr(raw.album_title),
        ' LibSong.albumTitle is nullable: the SongRefPayload
        ' writes null for an absent album, "" for an empty
        ' one — the distinction rides along
        hasAlbum: raw.DoesExist("album_title") and raw.album_title <> invalid,
        albumId: albumIdVal,
        duration: muLongOr(raw.duration, -1&)
    }
end function

function muParseSongsPage(data as dynamic) as object
    out = { items: [], hasNextRaw: invalid }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if data.DoesExist("songs") and rkType(data.songs) = "roArray"
        for each raw in data.songs
            s = muParseSong(raw)
            if s <> invalid then out.items.Push(s)
        end for
    end if
    if data.DoesExist("pagination") and rkType(data.pagination) = "roAssociativeArray"
        out.hasNextRaw = hmBoolOrInvalid(data.pagination.has_next)
    end if
    return out
end function

' ------------------------------------------------------------ detail models

function muParseTrack(raw as dynamic) as object
    ' LibTrack. Every field has a default except none; the id
    ' itself is nullable.
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    id = hmIntOrInvalid(raw.id)
    idVal = -1
    idStr = ""
    if id <> invalid
        idVal = id
        idStr = hmIdStr(id)
    end if
    tn = hmIntOrInvalid(raw.track_number)
    tnVal = -1
    if tn <> invalid then tnVal = tn
    dn = hmIntOrInvalid(raw.disc_number)
    dnVal = -1
    if dn <> invalid then dnVal = dn
    fileAA = invalid
    if raw.DoesExist("file") and rkType(raw.file) = "roAssociativeArray"
        br = muLenientLong(raw.file.bitrate)
        brVal = -1&
        if br <> invalid then brVal = br
        fileAA = {
            format: hmPrimStr(raw.file.format),
            bitrate: brVal,
            qualityTier: hmPrimStr(raw.file.quality_tier)
        }
    end if
    names = []
    if rkType(raw.artists) = "roArray"
        for each a in raw.artists
            if rkType(a) = "roAssociativeArray" and hmTrim(hmPrimStr(a.name)) <> "" then names.Push(hmTrim(hmPrimStr(a.name)))
        end for
    end if
    return {
        id: idVal,
        idStr: idStr,
        title: hmPrimStr(raw.title),
        trackNumber: tnVal,
        discNumber: dnVal,
        duration: muLongOr(raw.duration, -1&),
        explicit: hmBoolOrDef(raw.explicit, false),
        isMissing: hmBoolOrDef(raw.is_missing, false),
        fileStatus: hmStrOrNull(raw.file_status),
        fileCount: hmIntOrDef(raw.file_count, 0),
        serverTrackId: hmPrimStr(raw.server_track_id),
        artistNames: hmJoinParts(names, ", "),
        file: fileAA
    }
end function

function muTrackIsOwned(t as object) as boolean
    ' LibTrack.isOwned.
    if t.idStr = "" then return false
    if t.isMissing then return false
    if lcase(t.fileStatus) = "missing" then return false
    if t.file <> invalid then return true
    if t.fileCount > 0 then return true
    return hmTrim(t.serverTrackId) <> ""
end function

function muTrackHasTitle(t as object) as boolean
    ' LibTrack.hasTitle: non-blank and not the literal "null".
    if hmTrim(t.title) = "" then return false
    return lcase(hmTrim(t.title)) <> "null"
end function

function muTrackDisplayTitle(t as object, position as integer) as string
    ' LibTrack.displayTitle(position): the title, else
    ' "Track <trackNumber ?: position>".
    if muTrackHasTitle(t) then return t.title
    n = position
    if t.trackNumber >= 0 then n = t.trackNumber
    return "Track " + iplIntStr(n)
end function

function muTrackIsRequestable(t as object) as boolean
    ' LibTrack.isRequestable.
    return (not muTrackIsOwned(t)) and muTrackHasTitle(t)
end function

function muTrackKey(t as object, idx as integer) as string
    ' The request-state key: the track id, else "m-<index>".
    if t.idStr <> "" then return t.idStr
    return "m-" + iplIntStr(idx)
end function

function muParseAlbumList(raw as dynamic) as object
    out = []
    if raw = invalid or rkType(raw) <> "roArray" then return out
    for each e in raw
        a = muParseAlbum(e, false)
        if a <> invalid then out.Push(a)
    end for
    return out
end function

function muParseArtistDetail(data as dynamic) as object
    ' ArtistDetailEnvelope{artist}: a null artist is an error
    ' on Android ("Artist not found"); invalid here.
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    raw = data.artist
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    id = hmIntOrInvalid(raw.id)
    if id = invalid then return invalid
    aboutBio = ""
    aboutTags = []
    if raw.DoesExist("about") and rkType(raw.about) = "roAssociativeArray"
        aboutBio = hmStrOrNull(raw.about.bio)
        aboutTags = muStrList(raw.about.tags)
    end if
    ' total_size_bytes is a plain Long: a present value
    ' that does not read as one fails the whole decode,
    ' as kotlinx fails the envelope.
    sizeVal = 0&
    if raw.DoesExist("total_size_bytes") and raw.total_size_bytes <> invalid
        sizeRaw = muPlainLong(raw.total_size_bytes)
        if sizeRaw = invalid then return invalid
        sizeVal = sizeRaw
    end if
    listing = ""
    if rkType(raw.listing) = "roAssociativeArray" then listing = hmPrimStr(raw.listing.status)
    return {
        id: id,
        idStr: hmIdStr(id),
        name: hmPrimStr(raw.name),
        imageUrl: hmStrOrNull(raw.image_url),
        remoteImageUrl: hmStrOrNull(raw.remote_image_url),
        summary: hmStrOrNull(raw.summary),
        aboutBio: aboutBio,
        aboutTags: aboutTags,
        genres: muStrList(raw.genres),
        style: hmStrOrNull(raw.style),
        mood: hmStrOrNull(raw.mood),
        label: hmStrOrNull(raw.label),
        totalSizeBytes: sizeVal,
        albums: muHereFirst(muParseAlbumList(raw.albums)),
        eps: muHereFirst(muParseAlbumList(raw.eps)),
        singles: muHereFirst(muParseAlbumList(raw.singles)),
        appearsOn: muHereFirst(muParseAlbumList(raw.appears_on)),
        ' the server is looking up what else they released
        listingPending: listing = "pending"
    }
end function

' what's in the library, then what isn't, each in the order it came
function muHereFirst(albums as object) as object
    out = []
    rest = []
    for each a in albums
        if a.isHere then out.Push(a) else rest.Push(a)
    end for
    out.Append(rest)
    return out
end function

function muOnlyHere(albums as object) as object
    out = []
    for each a in albums
        if a.isHere then out.Push(a)
    end for
    return out
end function

' the release an artist's Play starts when they have no top tracks: the first
' with songs here, else (missing) their first at all. invalid when there's none
function muFirstToPlay(d as object, missing as boolean) as dynamic
    first = invalid
    for each group in [d.albums, d.eps, d.singles]
        for each a in group
            if a.tracksPresent > 0 then return a
            if first = invalid then first = a
        end for
    end for
    if missing then return first
    return invalid
end function

' the rails of an artist's page grew: where the row under the remote is now.
' before and after are the rows' keys ("" for one that's no rail), lead: how
' many rows come before the first rail
function muRowAfter(before as object, idx as integer, after as object, lead as integer) as integer
    if idx < lead or idx >= before.Count() then return idx
    if before[idx] <> ""
        for i = 0 to after.Count() - 1
            if after[i] = before[idx] then return i
        end for
        return idx
    end if
    ' below the rails: as far from the end as it was
    return after.Count() - (before.Count() - idx)
end function

function muParseAlbumDetail(data as dynamic) as object
    ' AlbumDetailEnvelope{album}: a null album is an error on
    ' Android ("Album not found"); invalid here. A blank title
    ' becomes UNTITLED_ALBUM.
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    raw = data.album
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    id = hmIntOrInvalid(raw.id)
    if id = invalid then return invalid
    title = hmPrimStr(raw.title)
    if hmTrim(title) = "" then title = "Untitled album"
    yr = hmIntOrInvalid(raw.year)
    yrVal = -1
    if yr <> invalid then yrVal = yr
    paId = -1
    paName = ""
    if raw.DoesExist("primary_artist") and rkType(raw.primary_artist) = "roAssociativeArray"
        pai = hmIntOrInvalid(raw.primary_artist.id)
        if pai <> invalid then paId = pai
        paName = hmStrOrNull(raw.primary_artist.name)
    end if
    tracks = []
    if raw.DoesExist("tracks") and rkType(raw.tracks) = "roArray"
        for each e in raw.tracks
            t = muParseTrack(e)
            if t <> invalid then tracks.Push(t)
        end for
    end if
    syncStatus = ""
    if raw.DoesExist("tracklist_sync") and rkType(raw.tracklist_sync) = "roAssociativeArray"
        syncStatus = hmPrimStr(raw.tracklist_sync.status)
    end if
    ' total_size_bytes is a plain Long: a present value
    ' that does not read as one fails the whole decode.
    sizeVal = 0&
    if raw.DoesExist("total_size_bytes") and raw.total_size_bytes <> invalid
        sizeRaw = muPlainLong(raw.total_size_bytes)
        if sizeRaw = invalid then return invalid
        sizeVal = sizeRaw
    end if
    return {
        id: id,
        idStr: hmIdStr(id),
        title: title,
        albumType: hmPrimStr(raw.album_type),
        year: yrVal,
        releaseDate: hmStrOrNull(raw.release_date),
        imageUrl: hmStrOrNull(raw.image_url),
        genres: muStrList(raw.genres),
        label: hmStrOrNull(raw.label),
        style: hmStrOrNull(raw.style),
        mood: hmStrOrNull(raw.mood),
        totalSizeBytes: sizeVal,
        primaryArtistId: paId,
        primaryArtistName: paName,
        tracks: tracks,
        tracklistPending: lcase(syncStatus) = "pending"
    }
end function

' ------------------------------------------------------------ stats

function muStatChain(raw as object, keys as object) as dynamic
    ' The stats parsers' (o[k1] ?: o[k2] ?: ...) element
    ' chain: the first key PRESENT in the object wins, even
    ' when its value is JSON null (the element is there; its
    ' content reads as ""). Returns invalid when no key is
    ' present at all.
    for each k in keys
        if raw.DoesExist(k)
            if raw[k] = invalid then return ""
            return hmPrimStr(raw[k])
        end if
    end for
    return invalid
end function

function muContentChain(raw as object, keys as object) as dynamic
    ' The contentOrNull chains (discover items, resolve,
    ' top-track images): the first key whose value is an
    ' actual primitive wins — absent keys and JSON nulls
    ' are skipped — and its content is taken as-is, an
    ' empty string included. Returns invalid when no key
    ' carries a value.
    for each k in keys
        if raw.DoesExist(k) and raw[k] <> invalid then return hmPrimStr(raw[k])
    end for
    return invalid
end function

function muStatPlayCount(raw as object) as integer
    pc = hmIntOrInvalid(raw.play_count)
    if pc = invalid then pc = hmIntOrInvalid(raw.plays)
    if pc = invalid then return 0
    return pc
end function

function muStatImage(raw as object) as string
    u = hmStrOrNull(raw.image_url)
    if u <> "" then return u
    return hmStrOrNull(raw.imageUrl)
end function

function muParseStatArtist(raw as dynamic) as object
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    ' parseArtists: the name is o["name"] alone — no album
    ' or title fallback — and a blank name drops the entry.
    name = muStatChain(raw, ["name"])
    if name = invalid or hmTrim(name) = "" then return invalid
    id = hmIntOrInvalid(raw.id)
    idVal = -1
    if id <> invalid then idVal = id
    return {
        id: idVal,
        idStr: muStatIdStr(idVal),
        name: name,
        playCount: muStatPlayCount(raw),
        imageUrl: muStatImage(raw)
    }
end function

function muStatIdStr(idVal as integer) as string
    if idVal < 0 then return ""
    return iplIntStr(idVal)
end function

function muParseStatAlbum(raw as dynamic) as object
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    ' parseAlbums: name ?: album ?: title, blank drops.
    name = muStatChain(raw, ["name", "album", "title"])
    if name = invalid or hmTrim(name) = "" then return invalid
    id = hmIntOrInvalid(raw.id)
    idVal = -1
    if id <> invalid then idVal = id
    artistId = hmIntOrInvalid(raw.artist_id)
    artistIdVal = -1
    if artistId <> invalid then artistIdVal = artistId
    return {
        id: idVal,
        idStr: muStatIdStr(idVal),
        name: name,
        artist: hmPrimStr(raw.artist),
        artistId: artistIdVal,
        artistIdStr: muStatIdStr(artistIdVal),
        playCount: muStatPlayCount(raw),
        imageUrl: muStatImage(raw)
    }
end function

function muParseStatTrack(raw as dynamic) as object
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    ' parseTracks: name ?: title (no album), blank drops.
    name = muStatChain(raw, ["name", "title"])
    if name = invalid or hmTrim(name) = "" then return invalid
    id = hmIntOrInvalid(raw.id)
    idVal = -1
    if id <> invalid then idVal = id
    artistId = hmIntOrInvalid(raw.artist_id)
    artistIdVal = -1
    if artistId <> invalid then artistIdVal = artistId
    return {
        id: idVal,
        idStr: muStatIdStr(idVal),
        name: name,
        artist: hmPrimStr(raw.artist),
        album: hmStrOrNull(raw.album),
        artistId: artistIdVal,
        artistIdStr: muStatIdStr(artistIdVal),
        playCount: muStatPlayCount(raw),
        imageUrl: muStatImage(raw)
    }
end function

function muParseStatRecent(raw as dynamic) as object
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    ' parseRecent: title ?: name, and a blank title drops
    ' the entry like every other stats list.
    title = muStatChain(raw, ["title", "name"])
    if title = invalid or hmTrim(title) = "" then return invalid
    dbId = hmIntOrInvalid(raw.artist_db_id)
    dbIdVal = -1
    if dbId <> invalid then dbIdVal = dbId
    return {
        title: title,
        artist: hmPrimStr(raw.artist),
        album: hmStrOrNull(raw.album),
        playedAt: hmPrimStr(raw.played_at),
        imageUrl: hmStrOrNull(raw.image_url),
        artistDbId: dbIdVal,
        artistDbIdStr: muStatIdStr(dbIdVal)
    }
end function

function muParseStatGenre(raw as dynamic) as object
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    ' parseGenres: genre ?: name, and a blank genre drops
    ' the entry.
    g = muStatChain(raw, ["genre", "name"])
    if g = invalid or hmTrim(g) = "" then return invalid
    cnt = hmIntOrInvalid(raw.count)
    if cnt = invalid then cnt = hmIntOrInvalid(raw.play_count)
    if cnt = invalid then cnt = hmIntOrInvalid(raw.plays)
    cntVal = 0
    if cnt <> invalid then cntVal = cnt
    return { genre: g, count: cntVal }
end function

function muStatList(raw as dynamic, kind as string) as object
    out = []
    if raw = invalid or rkType(raw) <> "roArray" then return out
    for each e in raw
        item = invalid
        if kind = "artist" then item = muParseStatArtist(e)
        if kind = "album" then item = muParseStatAlbum(e)
        if kind = "track" then item = muParseStatTrack(e)
        if kind = "recent" then item = muParseStatRecent(e)
        if kind = "genre" then item = muParseStatGenre(e)
        if item <> invalid then out.Push(item)
    end for
    return out
end function

function muEmptyStats() as object
    return { topArtists: [], topAlbums: [], topTracks: [], recent: [], genres: [] }
end function

function muParseStatsCached(data as dynamic) as object
    ' fetchListeningStats' cached parse: the five lists off
    ' one root object.
    st = muEmptyStats()
    if data = invalid or rkType(data) <> "roAssociativeArray" then return st
    st.topArtists = muStatList(data.top_artists, "artist")
    st.topAlbums = muStatList(data.top_albums, "album")
    st.topTracks = muStatList(data.top_tracks, "track")
    st.recent = muStatList(data.recent, "recent")
    st.genres = muStatList(data.genres, "genre")
    return st
end function

function muStatsNeedsLive(st as object) as boolean
    ' The live fallback fires when the cached answer has no
    ' top albums, tracks, or artists at all.
    return st.topAlbums.Count() = 0 and st.topTracks.Count() = 0 and st.topArtists.Count() = 0
end function

function muParseStatsLive(data as dynamic, rootKey as string, kind as string) as object
    if data = invalid or rkType(data) <> "roAssociativeArray" then return []
    if not data.DoesExist(rootKey) then return []
    return muStatList(data[rootKey], kind)
end function

function muStatsMerge(cached as object, liveArtists as object, liveAlbums as object, liveTracks as object, liveGenres as object) as object
    ' fetchListeningStats' merge: each live list wins when
    ' non-empty, else the cached list stands; recent only
    ' ever comes from the cached answer.
    st = muEmptyStats()
    st.topArtists = cached.topArtists
    if liveArtists.Count() > 0 then st.topArtists = liveArtists
    st.topAlbums = cached.topAlbums
    if liveAlbums.Count() > 0 then st.topAlbums = liveAlbums
    st.topTracks = cached.topTracks
    if liveTracks.Count() > 0 then st.topTracks = liveTracks
    st.genres = cached.genres
    if liveGenres.Count() > 0 then st.genres = liveGenres
    st.recent = cached.recent
    return st
end function

function muParseRecentTracks(data as dynamic) as object
    ' fetchRecentStatsTracks: the root "tracks" list.
    if data = invalid or rkType(data) <> "roAssociativeArray" then return []
    return muStatList(data.tracks, "recent")
end function

function muRecentFromStats(current as object, incoming as object, isAllTime as boolean) as object
    ' MusicScreen's Recently Played precedence, applied as
    ' each answer lands: the /api/stats/recent answer and
    ' the 30-day stats replace the list only when their own
    ' recent is non-empty; the all-time stats set it only
    ' when the current list is still empty and their recent
    ' is non-empty.
    if isAllTime
        if current.Count() = 0 and incoming.Count() > 0 then return incoming
        return current
    end if
    if incoming.Count() = 0 then return current
    ' the stats' list has no covers. the one that does stays,
    ' whichever of them lands last
    if muAnyArt(current) and not muAnyArt(incoming) then return current
    return incoming
end function

function muAnyArt(tracks as object) as boolean
    for each t in tracks
        if t.imageUrl <> invalid and t.imageUrl <> "" then return true
    end for
    return false
end function

function muParseResolveTrack(data as dynamic, qTitle as string, qArtist as string) as object
    ' resolveStatsTrack: the answer's "track" object, else the
    ' root itself; the id is lib2_track_id ?: id and is
    ' required. Returns invalid when there is no track id.
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    o = data
    if data.DoesExist("track") and rkType(data.track) = "roAssociativeArray" then o = data.track
    id = hmIntOrInvalid(o.lib2_track_id)
    if id = invalid then id = hmIntOrInvalid(o.id)
    if id = invalid then return invalid
    ' resolveStatsTrack reads title, artist_name and
    ' album_title (contentOrNull ?: the query value for
    ' title/artist): a present value is taken as-is.
    title = muContentChain(o, ["title"])
    if title = invalid then title = qTitle
    artist = muContentChain(o, ["artist_name"])
    if artist = invalid then artist = qArtist
    albumId = hmIntOrInvalid(o.album_id)
    albumIdVal = -1
    if albumId <> invalid then albumIdVal = albumId
    artistId = hmIntOrInvalid(o.lib2_artist_id)
    if artistId = invalid then artistId = hmIntOrInvalid(o.artist_id)
    artistIdVal = -1
    if artistId <> invalid then artistIdVal = artistId
    albumTitle = muContentChain(o, ["album_title"])
    if albumTitle = invalid then albumTitle = ""
    return {
        id: id,
        idStr: hmIdStr(id),
        title: title,
        artist: artist,
        album: albumTitle,
        albumId: albumIdVal,
        artistId: artistIdVal,
        artistIdStr: muStatIdStr(artistIdVal),
        imageUrl: hmStrOrNull(o.image_url)
    }
end function

' ------------------------------------------------------------ top tracks / your plays / album more

function muParseTopTracks(data as dynamic) as object
    ' fetchArtistTopTracks: the root "tracks" list, each entry
    ' needing an id (track_id ?: id) and a non-blank title
    ' (title ?: name).
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("tracks") or rkType(data.tracks) <> "roArray" then return out
    for each raw in data.tracks
        if rkType(raw) = "roAssociativeArray"
            id = hmIntOrInvalid(raw.track_id)
            if id = invalid then id = hmIntOrInvalid(raw.id)
            ' topTrackFrom: title is (title ?: name) read as
            ' one element — a blank title drops the entry,
            ' it does not fall through to name.
            title = muStatChain(raw, ["title", "name"])
            if title = invalid then title = ""
            if id <> invalid and hmTrim(title) <> ""
                albumId = hmIntOrInvalid(raw.album_id)
                albumIdVal = -1
                if albumId <> invalid then albumIdVal = albumId
                ' durationMs = (duration_ms ?: duration)
                ' .content.toLongOrNull(): the first present
                ' element wins and parses strictly — junk
                ' or fractional text yields no duration, with
                ' NO fallback to the other key.
                dur = -1&
                durRaw = invalid
                durPresent = false
                if raw.DoesExist("duration_ms")
                    durRaw = raw.duration_ms
                    durPresent = true
                else if raw.DoesExist("duration")
                    durRaw = raw.duration
                    durPresent = true
                end if
                if durPresent and durRaw <> invalid
                    dv = muContentLong(durRaw)
                    if dv <> invalid then dur = dv
                end if
                pc = hmIntOrInvalid(raw.play_count)
                if pc = invalid then pc = hmIntOrInvalid(raw.plays)
                pcVal = 0
                if pc <> invalid then pcVal = pc
                ' imageUrl = (image_url ?: artwork ?:
                ' thumb_url).contentOrNull: a present-but-
                ' empty image_url is the value and blocks
                ' the fallbacks.
                img = muContentChain(raw, ["image_url", "artwork", "thumb_url"])
                if img = invalid then img = ""
                out.Push({
                    id: id,
                    idStr: hmIdStr(id),
                    title: title,
                    artist: hmPrimStr(raw.artist),
                    album: hmStrOrNull(raw.album),
                    albumId: albumIdVal,
                    durationMs: dur,
                    playCount: pcVal,
                    imageUrl: img
                })
            end if
        end if
    end for
    return out
end function

function muParseYourPlays(data as dynamic) as object
    ' fetchArtistYourPlays: the root "listening" object;
    ' absent (or not an object) reads as invalid, Android's
    ' null.
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    if not data.DoesExist("listening") or rkType(data.listening) <> "roAssociativeArray" then return invalid
    o = data.listening
    rank = hmIntOrInvalid(o.rank)
    rankVal = -1
    if rank <> invalid then rankVal = rank
    months = []
    if o.DoesExist("months") and rkType(o.months) = "roArray"
        for each mv in o.months
            if rkType(mv) = "roAssociativeArray"
                months.Push({ month: hmPrimStr(mv.month), plays: hmIntOrDef(mv.plays, 0) })
            end if
        end for
    end if
    tops = []
    if o.DoesExist("top_tracks") and rkType(o.top_tracks) = "roArray"
        for each tv in o.top_tracks
            if rkType(tv) = "roAssociativeArray"
                tid = hmIntOrInvalid(tv.track_id)
                tidVal = -1
                if tid <> invalid then tidVal = tid
                aid = hmIntOrInvalid(tv.album_id)
                aidVal = -1
                if aid <> invalid then aidVal = aid
                tops.Push({
                    title: hmPrimStr(tv.title),
                    album: hmStrOrNull(tv.album),
                    playCount: hmIntOrDef(tv.play_count, 0),
                    trackId: tidVal,
                    albumId: aidVal,
                    thumbUrl: hmStrOrNull(tv.thumb_url)
                })
            end if
        end for
    end if
    ' artists_played is nullable in ArtistListeningStats:
    ' absent reads -1 so the rank tile can omit the "/ N"
    ' suffix (and the tile itself is rank-gated).
    ap = hmIntOrInvalid(o.artists_played)
    apVal = -1
    if ap <> invalid then apVal = ap
    return {
        playCount: hmIntOrDef(o.play_count, 0),
        plays30d: hmIntOrDef(o.plays_30d, 0),
        rank: rankVal,
        artistsPlayed: apVal,
        firstPlayed: hmPrimStr(o.first_played),
        lastPlayed: hmPrimStr(o.last_played),
        months: months,
        topTracks: tops
    }
end function

function muParseAlbumMore(data as dynamic) as object
    ' fetchAlbumMore: {featured_on, similar_albums}, both
    ' defaulting to empty.
    out = { featuredOn: [], similarAlbums: [] }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if data.DoesExist("featured_on") and rkType(data.featured_on) = "roArray"
        for each raw in data.featured_on
            if rkType(raw) = "roAssociativeArray"
                id = hmIntOrInvalid(raw.id)
                if id <> invalid
                    out.featuredOn.Push({
                        id: id,
                        idStr: hmIdStr(id),
                        name: hmPrimStr(raw.name),
                        imageUrl: hmStrOrNull(raw.image_url),
                        trackCount: hmIntOrDef(raw.track_count, 0),
                        matchedTracks: hmIntOrDef(raw.matched_tracks, 0)
                    })
                end if
            end if
        end for
    end if
    if data.DoesExist("similar_albums") and rkType(data.similar_albums) = "roArray"
        for each raw in data.similar_albums
            if rkType(raw) = "roAssociativeArray"
                id = hmIntOrInvalid(raw.id)
                if id <> invalid
                    yr = hmIntOrInvalid(raw.year)
                    yrVal = -1
                    if yr <> invalid then yrVal = yr
                    out.similarAlbums.Push({
                        id: id,
                        idStr: hmIdStr(id),
                        title: hmPrimStr(raw.title),
                        artistName: hmPrimStr(raw.artist_name),
                        year: yrVal,
                        imageUrl: hmStrOrNull(raw.image_url),
                        remoteImageUrl: hmStrOrNull(raw.remote_image_url),
                        reason: hmPrimStr(raw.reason)
                    })
                end if
            end if
        end for
    end if
    return out
end function

function muAlbumMorePlaylistLine(f as object) as string
    ' AlbumMoreRules.playlistLine.
    if f.matchedTracks <= 0
        if f.trackCount = 1 then return "1 song"
        return iplIntStr(f.trackCount) + " songs"
    end if
    if f.matchedTracks = 1 then return "1 song from it"
    return iplIntStr(f.matchedTracks) + " songs from it"
end function

function muSimilarAlbumSubtitle(s as object) as string
    ' AlbumMoreRows' similar tile subtitle: "artist · year"
    ' when a positive year exists, else the reason.
    if s.year > 0
        parts = []
        if s.artistName <> "" then parts.Push(s.artistName)
        parts.Push(iplIntStr(s.year))
        return hmJoinParts(parts, " · ")
    end if
    return s.reason
end function

' ------------------------------------------------------------ playlists + discover

function muParsePlaylist(raw as dynamic) as object
    ' MusicPlaylist: the id is a JsonPrimitive whose content
    ' is the id string; name has no default.
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    if not raw.DoesExist("name") or raw.name = invalid then return invalid
    tiles = []
    if raw.DoesExist("cover_tiles") and rkType(raw.cover_tiles) = "roArray"
        for each e in raw.cover_tiles
            tiles.Push(hmPrimStr(e))
        end for
    end if
    kind = hmStrOrNull(raw.kind)
    if kind = "" then kind = "yours"
    return {
        idStr: hmPrimStr(raw.id),
        name: hmPrimStr(raw.name),
        kind: kind,
        liked: hmBoolOrDef(raw.liked, false),
        trackCount: hmIntOrDef(raw.track_count, 0),
        imageUrl: hmStrOrNull(raw.image_url),
        coverTiles: tiles,
        ' newer servers: its place (shelflogic.brs), whether rules fill it,
        ' and why its service won't hand it over any more
        smart: hmBoolOrDef(raw.smart, false),
        canPin: raw.DoesExist("pinned"),
        pinned: hmBoolOrDef(raw.pinned, false),
        position: hmIntOrDef(raw.position, -1),
        problem: muSourceProblem(raw.source_problem)
    }
end function

' {text, detail}, invalid when it reads fine
function muSourceProblem(raw as dynamic) as dynamic
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    text = hmStrOrNull(raw.text)
    if text = "" then return invalid
    return { text: text, detail: hmStrOrNull(raw.detail) }
end function

function muParsePlaylists(data as dynamic) as object
    ' fetchPlaylists (PlayerApiClient): the envelope's yours
    ' then mirrored, concatenated.
    out = { yours: [], mirrored: [], all: [] }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if data.DoesExist("yours") and rkType(data.yours) = "roArray"
        for each raw in data.yours
            p = muParsePlaylist(raw)
            if p <> invalid then out.yours.Push(p)
        end for
    end if
    if data.DoesExist("mirrored") and rkType(data.mirrored) = "roArray"
        for each raw in data.mirrored
            p = muParsePlaylist(raw)
            if p <> invalid then out.mirrored.Push(p)
        end for
    end if
    for each p in out.yours
        out.all.Push(p)
    end for
    for each p in out.mirrored
        out.all.Push(p)
    end for
    return out
end function

function muParsePlaylistTrackItem(raw as dynamic) as object
    ' PlaylistTrackItem: title/artist default "", the rest
    ' nullable.
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    tid = hmIntOrInvalid(raw.track_id)
    tidVal = -1
    if tid <> invalid then tidVal = tid
    aid = hmIntOrInvalid(raw.album_id)
    aidVal = -1
    if aid <> invalid then aidVal = aid
    dur = muPlainLong(raw.duration_ms)
    durVal = -1&
    if dur <> invalid then durVal = dur
    return {
        title: hmPrimStr(raw.title),
        artist: hmPrimStr(raw.artist),
        album: hmStrOrNull(raw.album),
        hasAlbum: raw.DoesExist("album") and raw.album <> invalid,
        trackId: tidVal,
        trackIdStr: muStatIdStr(tidVal),
        albumId: aidVal,
        albumIdStr: muStatIdStr(aidVal),
        durationMs: durVal,
        imageUrl: hmStrOrNull(raw.image_url),
        ' why it can't be played, from newer servers ("missing", "explicit")
        unplayable: hmStrOrNull(raw.unplayable)
    }
end function

function muParsePlaylistSongs(raw as dynamic) as object
    out = []
    if raw = invalid or rkType(raw) <> "roArray" then return out
    for each e in raw
        it = muParsePlaylistTrackItem(e)
        if it <> invalid then out.Push(it)
    end for
    return out
end function

function muParsePlaylistDetail(data as dynamic) as object
    ' PlaylistDetailEnvelope{playlist}: null is an error on
    ' Android ("Playlist not found"); invalid here.
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    raw = data.playlist
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    if not raw.DoesExist("name") or raw.name = invalid then return invalid
    ' PlaylistDetail.id is a required Int: a missing or
    ' non-numeric id fails the decode (PlayerModels.kt).
    pid = muStrictInt(raw.id)
    if pid = invalid then return invalid
    kind = hmStrOrNull(raw.kind)
    if kind = "" then kind = "yours"
    return {
        idStr: iplIntStr(pid),
        name: hmPrimStr(raw.name),
        description: hmStrOrNull(raw.description),
        kind: kind,
        liked: hmBoolOrDef(raw.liked, false),
        imageUrl: hmStrOrNull(raw.image_url),
        smart: hmBoolOrDef(raw.smart, false),
        canPin: raw.DoesExist("pinned"),
        pinned: hmBoolOrDef(raw.pinned, false),
        problem: muSourceProblem(raw.source_problem),
        songs: muParsePlaylistSongs(raw.songs)
    }
end function

function muParseDiscoverDetail(data as dynamic) as object
    ' DiscoverPlaylistDetailEnvelope{playlist}: null is an
    ' error on Android; invalid here.
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    raw = data.playlist
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    return {
        key: hmPrimStr(raw.key),
        name: hmPrimStr(raw.name),
        blurb: hmPrimStr(raw.blurb),
        songs: muParsePlaylistSongs(raw.songs)
    }
end function

function muParseDiscoverItem(raw as dynamic, sectionLabel as string) as object
    ' discoverSummaryFrom: key and a title are required;
    ' the title is name's contentOrNull ?: title's — a
    ' present name is taken as-is, an empty string
    ' included (it blocks the title fallback, and only a
    ' wholly absent name AND title drops the item). The
    ' subtitle is blurb ?: subtitle with the same shape.
    ' The cover falls back to the first tile.
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    key = hmStrOrNull(raw.key)
    if key = "" then return invalid
    title = muContentChain(raw, ["name", "title"])
    if title = invalid then return invalid
    subtitle = muContentChain(raw, ["blurb", "subtitle"])
    if subtitle = invalid then subtitle = ""
    tiles = []
    if raw.DoesExist("cover_tiles") and rkType(raw.cover_tiles) = "roArray"
        for each e in raw.cover_tiles
            s = hmPrimStr(e)
            if hmTrim(s) <> "" and s <> "null" then tiles.Push(s)
        end for
    end if
    cover = hmStrOrNull(raw.cover_url)
    if cover = "" and tiles.Count() > 0 then cover = tiles[0]
    return {
        key: key,
        title: title,
        subtitle: subtitle,
        trackCount: hmIntOrDef(raw.track_count, 0),
        coverUrl: cover,
        coverTiles: tiles,
        section: "",
        sectionLabel: sectionLabel
    }
end function

function muParseDiscoverPlaylists(data as dynamic) as object
    ' fetchDiscoverPlaylists: root "sections" (each with a
    ' label and its playlists) wins; else the flat root
    ' "playlists" with an empty label.
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if data.DoesExist("sections") and rkType(data.sections) = "roArray"
        for each sec in data.sections
            if rkType(sec) = "roAssociativeArray"
                label = hmStrOrNull(sec.label)
                if sec.DoesExist("playlists") and rkType(sec.playlists) = "roArray"
                    for each raw in sec.playlists
                        it = muParseDiscoverItem(raw, label)
                        if it <> invalid
                            it.section = hmStrOrNull(sec.id)
                            out.Push(it)
                        end if
                    end for
                end if
            end if
        end for
        return out
    end if
    if data.DoesExist("playlists") and rkType(data.playlists) = "roArray"
        for each raw in data.playlists
            it = muParseDiscoverItem(raw, "")
            if it <> invalid then out.Push(it)
        end for
    end if
    return out
end function

function muGroupDiscover(list as object) as object
    ' PlaylistsHubContent's grouping: by sectionLabel with a
    ' blank label reading "Made for you", insertion order
    ' kept. Returns [{label, items}].
    groups = []
    index = {}
    for each d in list
        label = d.sectionLabel
        if label = "" then label = "Made for you"
        if not index.DoesExist(label)
            index[label] = groups.Count()
            groups.Push({ label: label, section: d.section, items: [] })
        end if
        groups[index[label]].items.Push(d)
    end for
    return groups
end function

' ------------------------------------------------------------ music channels

function muChannelTrackFromTuple(raw as object) as object
    ' The tuple form: [id, title, artist, seconds, albumId],
    ' read with contentOrNull defaults — title falls back
    ' to "Track" only when the slot is absent or null (a
    ' present empty title stays empty), artist to "",
    ' seconds to 210.
    if raw.Count() < 1 then return invalid
    id = hmIntOrInvalid(raw[0])
    if id = invalid then return invalid
    title = "Track"
    if raw.Count() > 1 and raw[1] <> invalid then title = hmPrimStr(raw[1])
    artist = ""
    if raw.Count() > 2 and raw[2] <> invalid then artist = hmPrimStr(raw[2])
    durSec = 210
    if raw.Count() > 3
        ds = hmIntOrInvalid(raw[3])
        if ds <> invalid then durSec = ds
    end if
    albumIdVal = -1
    if raw.Count() > 4
        aid = hmIntOrInvalid(raw[4])
        if aid <> invalid then albumIdVal = aid
    end if
    return {
        id: id,
        idStr: hmIdStr(id),
        title: title,
        artist: artist,
        durationSec: durSec,
        albumId: albumIdVal,
        albumIdStr: muStatIdStr(albumIdVal)
    }
end function

function muParseMusicChannels(data as dynamic) as object
    ' fetchMusicChannels: the root "channels" list, manually
    ' parsed. Each entry in a channel's tracks is either a
    ' tuple (parsed into trackItems AND the id list) or a
    ' bare id (the id list only — it never becomes a
    ' trackItem). An object-form entry hits Android's
    ' jsonPrimitive read and throws, failing the WHOLE
    ' fetch: the parse returns no channels at all. A
    ' channel needs an id; its count is count ?:
    ' track_count, falling back to the id list's size.
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("channels") or rkType(data.channels) <> "roArray" then return out
    for each raw in data.channels
        if rkType(raw) = "roAssociativeArray"
            cid = hmStrOrNull(raw.id)
            if cid <> ""
                name = hmStrOrNull(raw.name)
                if name = "" then name = cid
                kind = hmStrOrNull(raw.kind)
                if kind = "" then kind = "genre"
                ids = []
                items = []
                if raw.DoesExist("tracks") and rkType(raw.tracks) = "roArray"
                    for each e in raw.tracks
                        if rkType(e) = "roArray"
                            tr = muChannelTrackFromTuple(e)
                            if tr <> invalid
                                ids.Push(tr.id)
                                items.Push(tr)
                            end if
                        else if rkType(e) = "roAssociativeArray"
                            ' the jsonPrimitive path throws:
                            ' the whole fetch fails
                            return []
                        else
                            eid = hmIntOrInvalid(e)
                            if eid <> invalid then ids.Push(eid)
                        end if
                    end for
                end if
                cnt = hmIntOrInvalid(raw.count)
                if cnt = invalid then cnt = hmIntOrInvalid(raw.track_count)
                cntVal = 0
                if cnt <> invalid then cntVal = cnt
                if cntVal <= 0 then cntVal = ids.Count()
                out.Push({
                    id: cid,
                    name: name,
                    kind: kind,
                    count: cntVal,
                    ids: ids,
                    trackItems: items
                })
            end if
        end if
    end for
    return out
end function

' ------------------------------------------------------------ formats

function muGridCols(usableDp as float, minDp as float, gapDp as float) as integer
    ' LazyVerticalGrid's GridCells.Adaptive count: the most
    ' min-sized cells, with one gap between each pair, that
    ' fit in the usable width. Always at least one column.
    cols = int((usableDp + gapDp) / (minDp + gapDp))
    if cols < 1 then cols = 1
    return cols
end function

function muGridCellW(usablePx as integer, cols as integer, gapPx as integer) as integer
    ' The Adaptive cell width after the inter-cell gaps are
    ' removed from the usable width.
    if cols < 1 then cols = 1
    return (usablePx - (cols - 1) * gapPx) \ cols
end function

function muFormatDuration(d as longinteger) as string
    ' formatTrackDuration / fmtMusicDuration (identical in
    ' MusicScreens.kt and CinemaMusicDetailScreens.kt): an
    ' absent or non-positive duration reads as no duration;
    ' a raw value > 10000 is milliseconds, else seconds.
    ' Returns "" where Android returns null.
    if d <= 0& then return ""
    secs = d
    if d > 10000& then secs = d \ 1000&
    mv = int(secs \ 60&)
    sv = int(secs mod 60&)
    sTxt = iplIntStr(sv)
    if sv < 10 then sTxt = "0" + sTxt
    return iplIntStr(mv) + ":" + sTxt
end function

function muFormatTotalRuntime(tracks as object) as string
    ' formatTotalAlbumDuration / fmtAlbumTotalRuntime: the
    ' per-track normalized seconds summed; "" where Android
    ' returns null (total <= 0).
    total = 0&
    for each t in tracks
        d = t.duration
        if d >= 0&
            if d > 10000& then d = d \ 1000&
            total = total + d
        end if
    end for
    if total <= 0& then return ""
    h = int(total \ 3600&)
    mins = int((total mod 3600&) \ 60&)
    if h > 0 then return iplIntStr(h) + "h " + iplIntStr(mins) + "m"
    return iplIntStr(mins) + " min"
end function

function muFormatBytes(b as longinteger) as string
    ' fmtMusicBytes: "" at <= 0; MB under 1024 MB ("%.0f"),
    ' else GB ("%.2f"). Formatter rounds half-up.
    if b <= 0& then return ""
    mb = b / 1048576.0
    if mb >= 1024.0
        gb = mb / 1024.0
        scaled = int(gb * 100.0 + 0.5)
        frac = scaled mod 100
        fracTxt = iplIntStr(frac)
        if frac < 10 then fracTxt = "0" + fracTxt
        return iplIntStr(scaled \ 100) + "." + fracTxt + " GB"
    end if
    return iplIntStr(int(mb + 0.5)) + " MB"
end function

function muPlural(n as integer, word as string) as string
    if n = 1 then return "1 " + word
    return iplIntStr(n) + " " + word + "s"
end function

function muFormatArtistMeta(albumCount as integer, trackCount as integer) as string
    ' formatArtistMeta (MusicScreens.kt): the parts that are
    ' > 0, joined " · ", else "Artist".
    parts = []
    if albumCount > 0 then parts.Push(muPlural(albumCount, "album"))
    if trackCount > 0 then parts.Push(iplIntStr(trackCount) + " tracks")
    if parts.Count() = 0 then return "Artist"
    return hmJoinParts(parts, " · ")
end function

function muCountLabel(kind as string, n as integer, hasMore as boolean) as string
    ' The browse utility bar's count labels.
    plus = ""
    if hasMore then plus = "+"
    if kind = "albums" then return iplIntStr(n) + plus + " albums"
    if kind = "artists" then return iplIntStr(n) + plus + " artists"
    if kind = "songs" then return iplIntStr(n) + plus + " tracks"
    if kind = "playlists" then return iplIntStr(n) + " playlists"
    return ""
end function

' ------------------------------------------------------------ sorts (MusicSorts.kt)

function muSortOptions(kind as string) as object
    if kind = "albums"
        return [
            { key: "added", label: "Recently added" },
            { key: "title", label: "A to Z" },
            { key: "year_desc", label: "Newest first" },
            { key: "year_asc", label: "Oldest first" }
        ]
    end if
    if kind = "artists"
        return [
            { key: "name", label: "A to Z" },
            { key: "added", label: "Recently added" },
            { key: "albums", label: "Most albums" },
            { key: "tracks", label: "Most tracks" }
        ]
    end if
    return [
        { key: "title", label: "A to Z" },
        { key: "recent", label: "Recently added" },
        { key: "artist", label: "By artist" },
        { key: "album", label: "By album" },
        { key: "year", label: "Newest first" }
    ]
end function

function muSortLabel(options as object, key as string) as string
    ' MusicSorts.label: the matching option's label, else the
    ' first option's.
    for each o in options
        if o.key = key then return o.label
    end for
    return options[0].label
end function

function muSortNextKey(options as object, key as string) as string
    ' MusicSorts.next: the following option, wrapping; an
    ' unknown key (indexOfFirst = -1) lands on the first.
    idx = -1
    for i = 0 to options.Count() - 1
        if options[i].key = key then idx = i
    end for
    return options[(idx + 1) mod options.Count()].key
end function

' ------------------------------------------------------------ playables + play requests

function muPlayable(base as string, itemId as string, title as string, subtitle as string, artwork as string, parentId as string, durationMs as longinteger) as object
    ' The Playable shape the video detail's playRequest
    ' carries (DetailScreen's emitPlay payload), for a track:
    ' itemType "track", the stream URL from hmStreamUrl,
    ' resumeMs 0 (music starts at the top).
    return {
        itemType: "track",
        itemId: itemId,
        title: title,
        subtitle: subtitle,
        artwork: artwork,
        streamUrl: hmStreamUrl(base, "track", itemId),
        resumeMs: 0,
        durationMs: durationMs,
        parentId: parentId
    }
end function

function muSongPlayable(base as string, song as object) as object
    ' LibSong.toPlayable (MusicScreens.kt's List<LibSong>
    ' .toPlayables): subtitle = artistName ?: "Unknown
    ' Artist" — the artist alone, no album; a present-but-
    ' empty name stays empty. Art is the album artwork.
    art = ""
    if song.albumId >= 0 then art = hmAlbumArtwork(base, song.albumId)
    subTxt = "Unknown Artist"
    if song.hasArtist then subTxt = song.artistName
    parent = ""
    if song.albumId >= 0 then parent = iplIntStr(song.albumId)
    return muPlayable(base, song.idStr, song.title, subTxt, art, parent, song.duration)
end function

function muSongsPlayables(base as string, songs as object) as object
    out = []
    for each s in songs
        out.Push(muSongPlayable(base, s))
    end for
    return out
end function

function muTopTrackPlayable(base as string, t as object, artistName as string, heroArt as string) as object
    ' ArtistTopTrack.toPlayable (CinemaMusicDetailScreens):
    ' subtitle = the track's artist or the artist's name;
    ' art = resolved track image, else the track's album
    ' art, else the hero art; parent = the album id.
    subTxt = t.artist
    if subTxt = "" then subTxt = artistName
    art = hmResolveArtwork(base, t.imageUrl)
    if art = "" and t.albumId >= 0 then art = hmAlbumArtwork(base, t.albumId)
    if art = "" then art = heroArt
    parent = ""
    if t.albumId >= 0 then parent = iplIntStr(t.albumId)
    return muPlayable(base, t.idStr, t.title, subTxt, art, parent, t.durationMs)
end function

function muAlbumCoverUrl(base as string, album as object) as string
    ' albumCoverUrl(api, id, imageUrl) = resolve(imageUrl)
    ' ?: albumArtwork(id). Works for both the album detail
    ' (id/imageUrl fields) and LibAlbum-shaped seeds.
    art = hmResolveArtwork(base, album.imageUrl)
    if art <> "" then return art
    return hmAlbumArtwork(base, album.id)
end function

function muAlbumTrackPlayable(base as string, t as object, albumDetail as object, coverUrl as string) as object
    ' LibTrack.toPlayable on the album page: subtitle = the
    ' primary artist's name or the album title; art = the
    ' album cover; parent = the album id.
    subTxt = albumDetail.primaryArtistName
    if subTxt = "" then subTxt = albumDetail.title
    return muPlayable(base, t.idStr, muTrackDisplayTitle(t, 0), subTxt, coverUrl, albumDetail.idStr, t.duration)
end function

' a playlist song's own cover: its album here, else the one the playlist
' brought along, else the playlist's
function muSongCover(base as string, song as object, listCover as string) as string
    if song.albumId >= 0 then return hmAlbumArtwork(base, song.albumId)
    art = hmResolveArtwork(base, song.imageUrl)
    if art <> "" then return art
    return listCover
end function

function muPlaylistItemPlayable(base as string, item as object, coverUrl as string) as object
    ' PlaylistTrackItem.toPlayable: parent = the album id.
    return muPlayable(base, item.trackIdStr, item.title, item.artist, coverUrl, item.albumIdStr, item.durationMs)
end function

function muPlayableTracks(base as string, albumDetail as object, coverUrl as string) as object
    ' The album page's playableTracks: the owned tracks, in
    ' server order, as playables.
    out = []
    for each t in albumDetail.tracks
        if muTrackIsOwned(t) then out.Push(muAlbumTrackPlayable(base, t, albumDetail, coverUrl))
    end for
    return out
end function

function muPlayRequest(first as object, rest as object, intent as string) as object
    ' The playRequest the screens set on the shell: the
    ' first playable's fields (the same shape the video
    ' detail emits), the rest of the queue under "queue",
    ' and the start intent. The player is a later milestone;
    ' the shell logs the hand-off.
    out = {}
    for each k in first
        out[k] = first[k]
    end for
    out.queue = rest
    out.startIntent = intent
    return out
end function

function muShuffle(items as object, seed as longinteger) as object
    ' A Fisher-Yates shuffle. Android shuffles with Kotlin's
    ' Random.Default, whose order is not a contract; the
    ' seed only makes the Roku order reproducible for the
    ' harness. A simple LCG drives the swaps.
    out = []
    for each it in items
        out.Push(it)
    end for
    ' A 31-bit LCG (glibc constants): the state stays in
    ' [0, 2^31) and the multiply peaks under 2^61, so no
    ' LongInteger wrap and no shift operators are needed.
    state = seed mod 2147483648&
    if state < 0& then state = state + 2147483648&
    if state = 0& then state = 123456789&
    i = out.Count() - 1
    while i > 0
        state = (state * 1103515245& + 12345&) mod 2147483648&
        j = int(state mod (i + 1))
        tmp = out[i]
        out[i] = out[j]
        out[j] = tmp
        i = i - 1
    end while
    return out
end function

' ------------------------------------------------------------ liked tracks

function muLikedKey(artist as string, title as string) as string
    ' LikedTracksState's key: lowercase trimmed artist|title.
    return lcase(hmTrim(artist)) + "|" + lcase(hmTrim(title))
end function

function muLikedSeed(detail as object) as object
    ' ensureLoaded's seed from the "Liked Songs" playlist
    ' detail: both maps off its tracks.
    state = { ids: {}, keys: {} }
    if detail = invalid then return state
    for each s in detail.songs
        if s.trackIdStr <> "" then state.ids[s.trackIdStr] = true
        state.keys[muLikedKey(s.artist, s.title)] = true
    end for
    return state
end function

function muIsLiked(state as object, libId as string, artist as string, title as string) as boolean
    ' LikedTracksState.isLiked: a known id decides (either
    ' way); else the artist|title key.
    if libId <> "" and state.ids.DoesExist(libId) then return state.ids[libId]
    k = muLikedKey(artist, title)
    if state.keys.DoesExist(k) then return state.keys[k]
    return false
end function

function muLikedSet(state as object, libId as string, artist as string, title as string, liked as boolean) as object
    ' The optimistic flip / rollback write: both maps move
    ' together, as toggle() writes them.
    if libId <> "" then state.ids[libId] = liked
    state.keys[muLikedKey(artist, title)] = liked
    return state
end function

function muSongRefBody(title as string, artist as string, album as string, hasAlbum as boolean, durationMs as longinteger, hasDuration as boolean, libId as string, hasLibId as boolean) as string
    ' PlaylistTracksWriteRequest{tracks: [SongRefPayload]}
    ' with the client's encodeDefaults + explicit nulls:
    ' absent nullable fields serialize as null.
    albumJson = "null"
    if hasAlbum then albumJson = vxEscapeJsonString(album)
    durJson = "null"
    if hasDuration then durJson = vxLongToStr(durationMs)
    libJson = "null"
    if hasLibId then libJson = libId
    return "{""tracks"":[{""title"":" + vxEscapeJsonString(title) + ",""artist"":" + vxEscapeJsonString(artist) + ",""album"":" + albumJson + ",""duration_ms"":" + durJson + ",""lib2_track_id"":" + libJson + "}]}"
end function

' ------------------------------------------------------------ request track

function muRequestTrackBody(t as object, albumDetail as object, position as integer) as string
    ' MusicTrackRequestPayload with encodeDefaults +
    ' explicit nulls. artist = the primary artist's name or
    ' "Unknown Artist"; track_number = trackNumber ?:
    ' position; disc_number = discNumber ?: 1; duration_ms =
    ' the raw duration; the album fields ride along.
    artist = albumDetail.primaryArtistName
    if artist = "" then artist = "Unknown Artist"
    tn = position
    if t.trackNumber >= 0 then tn = t.trackNumber
    dn = 1
    if t.discNumber >= 0 then dn = t.discNumber
    durJson = "null"
    if t.duration >= 0& then durJson = vxLongToStr(t.duration)
    yrJson = "null"
    if albumDetail.year >= 0 then yrJson = iplIntStr(albumDetail.year)
    imgJson = "null"
    if albumDetail.imageUrl <> "" then imgJson = vxEscapeJsonString(albumDetail.imageUrl)
    tidJson = "null"
    if t.idStr <> "" then tidJson = t.idStr
    aidJson = "null"
    if albumDetail.primaryArtistId >= 0 then aidJson = iplIntStr(albumDetail.primaryArtistId)
    return "{""title"":" + vxEscapeJsonString(t.title) + ",""artist"":" + vxEscapeJsonString(artist) + ",""album"":" + vxEscapeJsonString(albumDetail.title) + ",""album_id"":" + albumDetail.idStr + ",""artist_id"":" + aidJson + ",""track_id"":" + tidJson + ",""track_number"":" + iplIntStr(tn) + ",""disc_number"":" + iplIntStr(dn) + ",""duration_ms"":" + durJson + ",""year"":" + yrJson + ",""image_url"":" + imgJson + "}"
end function

function muParseRequestResult(data as dynamic) as object
    ' requestMusicTrack's answer mapping: success + skipped
    ' -> Owned; success -> Requested when mode == "ask" else
    ' Wishlist; else Error with message ?: error.
    out = { state: "error", message: "" }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    success = hmBoolOrDef(data.success, false)
    if success
        if hmBoolOrDef(data.skipped, false)
            out.state = "owned"
        else if hmPrimStr(data.mode) = "ask"
            out.state = "requested"
        else
            out.state = "wishlist"
        end if
        return out
    end if
    msg = hmStrOrNull(data.message)
    if msg = "" then msg = hmStrOrNull(data.error)
    out.message = msg
    return out
end function

' ------------------------------------------------------------ For You derivations

function muDedupRecent(tracks as object) as object
    ' Recently Played: distinctBy lowercase "title|artist",
    ' take 20.
    out = []
    seen = {}
    for each t in tracks
        k = lcase(t.title) + "|" + lcase(t.artist)
        if not seen.DoesExist(k)
            seen[k] = true
            out.Push(t)
            if out.Count() >= 20 then exit for
        end if
    end for
    return out
end function

function muEraRail(albums as object) as object
    ' The era rail: years 1960..2029 grouped by decade,
    ' groups of >= 4, the biggest group wins. Returns
    ' {title, albums} or invalid.
    groups = {}
    order = []
    for each a in albums
        if a.year >= 1960 and a.year <= 2029
            decade = (a.year \ 10) * 10
            key = iplIntStr(decade)
            if not groups.DoesExist(key)
                groups[key] = { decade: decade, albums: [] }
                order.Push(key)
            end if
            groups[key].albums.Push(a)
        end if
    end for
    best = invalid
    for each key in order
        g = groups[key]
        if g.albums.Count() >= 4
            if best = invalid or g.albums.Count() > best.albums.Count() then best = g
        end if
    end for
    if best = invalid then return invalid
    title = ""
    if best.decade >= 2000
        title = "Top Albums of the " + iplIntStr(best.decade) + "s"
    else
        title = "Top Albums of the " + iplIntStr(best.decade mod 100) + "s"
    end if
    return { title: title, albums: hmTake(best.albums, 18) }
end function

function muAllTimeAlbums(statsAll as object, monthAlbums as object) as object
    ' Most Played · All Time: the all-time top albums minus
    ' the month list's ids; if that empties the list, the
    ' unfiltered list stands.
    monthIds = {}
    for each a in monthAlbums
        if a.idStr <> "" then monthIds[a.idStr] = true
    end for
    out = []
    for each a in statsAll.topAlbums
        if a.idStr = "" or not monthIds.DoesExist(a.idStr) then out.Push(a)
    end for
    if out.Count() = 0 then out = statsAll.topAlbums
    return hmTake(out, 18)
end function

function muGenreSeed(detail as object) as string
    ' The first non-blank of genres + about.tags (trimmed).
    for each g in detail.genres
        if hmTrim(g) <> "" then return hmTrim(g)
    end for
    for each g in detail.aboutTags
        if hmTrim(g) <> "" then return hmTrim(g)
    end for
    return ""
end function

function muMoreByOwned(detail as object) as object
    ' A "More by" rail's albums: the artist's own albums
    ' with tracks present (tracksPresent > 0 || trackCount
    ' > 0), take 16.
    out = []
    for each a in detail.albums
        if a.isHere and (a.tracksPresent > 0 or a.trackCount > 0)
            out.Push(a)
            if out.Count() >= 16 then exit for
        end if
    end for
    return out
end function

function muAlbumsLikeFilter(genreAlbums as object, seedDetail as object) as object
    ' "Albums Like": the genre's albums minus the seed
    ' artist's own (by id, and by case-insensitive name),
    ' distinct by id, take 18.
    out = []
    seen = {}
    for each a in genreAlbums
        if a.artistId <> seedDetail.id and lcase(a.artistName) <> lcase(seedDetail.name) and not seen.DoesExist(a.idStr)
            seen[a.idStr] = true
            out.Push(a)
            if out.Count() >= 18 then exit for
        end if
    end for
    return out
end function

function muFansAlsoLikeFilter(genreAlbums as object, detail as object) as object
    ' The artist page's Fans Also Like: other artists'
    ' albums (artistId != id and the name differs,
    ' case-insensitive), distinct by artistId ?: id,
    ' take 14.
    out = []
    seen = {}
    for each a in genreAlbums
        if a.artistId <> detail.id and lcase(a.artistName) <> lcase(detail.name)
            k = a.idStr
            if a.artistId >= 0 then k = iplIntStr(a.artistId)
            if not seen.DoesExist(k)
                seen[k] = true
                out.Push(a)
                if out.Count() >= 14 then exit for
            end if
        end if
    end for
    return out
end function

function muTopGenres(stats as object, n as integer) as object
    ' The genre rails' seeds (MusicScreens.kt): the stats'
    ' genres trimmed, blanks dropped, distinct by the
    ' lowercase of the TRIMMED value, take n — the seeds
    ' themselves are the trimmed values.
    out = []
    seen = {}
    for each g in stats.genres
        gv = hmTrim(g.genre)
        if gv <> ""
            k = lcase(gv)
            if not seen.DoesExist(k)
                seen[k] = true
                out.Push(gv)
                if out.Count() >= n then exit for
            end if
        end if
    end for
    return out
end function

function muStationCard(st as object, base as string) as object
    ' ArtistMixCard's derivations for one channel: the
    ' badge, the headline, the subtitle, the mosaic tiles.
    badge = ""
    if lcase(st.kind) = "vibe"
        badge = ucase(st.name) + " VIBE"
    else
        badge = ucase(st.name) + " RADIO"
    end if
    artists = []
    seen = {}
    for each t in st.trackItems
        if t.artist <> ""
            k = lcase(t.artist)
            if not seen.DoesExist(k)
                seen[k] = true
                artists.Push(t.artist)
            end if
        end if
    end for
    headline = st.name
    if artists.Count() >= 2
        headline = artists[0] + ", " + artists[1] + " & More"
    end if
    tiles = []
    seenAlbums = {}
    for each t in st.trackItems
        if t.albumIdStr <> "" and not seenAlbums.DoesExist(t.albumIdStr)
            seenAlbums[t.albumIdStr] = true
            tiles.Push(hmAlbumArtwork(base, t.albumId))
            if tiles.Count() >= 4 then exit for
        end if
    end for
    return {
        badge: badge,
        headline: headline,
        subtitle: st.name + " · " + iplIntStr(st.count) + " songs",
        tiles: tiles
    }
end function

function muLibraryShuffleTiles(albums as object, base as string) as object
    ' The Library Shuffle card's mosaic: the first 4
    ' albums' artwork.
    out = []
    for each a in albums
        out.Push(muAlbumCoverUrl(base, a))
        if out.Count() >= 4 then exit for
    end for
    return out
end function

' ------------------------------------------------------------ settled rows + page rows

function muSettledVisible(held as dynamic, pieceIds as object) as object
    ' SettledRows: before the first key press every present
    ' piece shows; after it, only the pieces held at that
    ' press show (until the next page visit resets state).
    if held = invalid then return pieceIds
    out = []
    for each id in pieceIds
        if held.DoesExist(id) then out.Push(id)
    end for
    return out
end function

function muSettledHold(pieceIds as object) as object
    held = {}
    for each id in pieceIds
        held[id] = true
    end for
    return held
end function

function muMusicDefaultRows() as object
    ' PageShelves.DEFAULT_ROWS["music"].
    ids = ["recently-played", "stations", "discovery", "heavy-rotation", "recent-albums", "artists", "playlists"]
    out = []
    for each id in ids
        out.Push({ id: id, style: "standard", on: true })
    end for
    return out
end function

function muMusicRowPieces(rowId as string) as object
    ' MusicScreen's sections map: row id -> the pieces it
    ' can draw, in draw order.
    if rowId = "recently-played" then return ["recent"]
    if rowId = "stations" then return ["stations"]
    if rowId = "discovery" then return ["discovery"]
    if rowId = "heavy-rotation" then return ["top-tracks"]
    if rowId = "recent-albums" then return ["recent-albums"]
    if rowId = "artists" then return ["more-by", "albums-like"]
    if rowId = "playlists" then return ["playlists"]
    if rowId = "top-albums" then return ["top-albums"]
    if rowId = "top-tracks" then return ["top-tracks"]
    if rowId = "all-time-artists" then return ["all-time"]
    return []
end function

function muMusicOrderedPieces(rows as object) as object
    ' The arranged draw order: rows in layout order (only
    ' rows that are on), each row's pieces in map order, a
    ' piece shared by two rows drawn once.
    out = []
    seen = {}
    for each row in rows
        if row.on
            for each piece in muMusicRowPieces(row.id)
                if not seen.DoesExist(piece)
                    seen[piece] = true
                    out.Push(piece)
                end if
            end for
        end if
    end for
    return out
end function

' ------------------------------------------------------------ playlists hub

function muHeroPick(discover as object, yours as object) as object
    ' PlaylistsHubContent's hero: the first discover with
    ' key "flow", else "on-repeat", else the first "daily-"
    ' key, else the first discover; else the first liked of
    ' yours, else the first of yours. Returns {kind, item}
    ' or invalid.
    pick = invalid
    for each d in discover
        if d.key = "flow" then pick = d
        if pick <> invalid then exit for
    end for
    if pick = invalid
        for each d in discover
            if d.key = "on-repeat" then pick = d
            if pick <> invalid then exit for
        end for
    end if
    if pick = invalid
        for each d in discover
            if left(d.key, 6) = "daily-" then pick = d
            if pick <> invalid then exit for
        end for
    end if
    if pick = invalid and discover.Count() > 0 then pick = discover[0]
    if pick <> invalid then return { kind: "discover", item: pick }
    for each p in yours
        if p.liked then return { kind: "playlist", item: p }
    end for
    if yours.Count() > 0 then return { kind: "playlist", item: yours[0] }
    return invalid
end function

function muHeroBadge(hero as object) as string
    if hero.kind = "discover" then return "SOULSYNC MIX · MADE FOR YOU"
    return "QUICK PLAY"
end function

function muHeroSubtitle(hero as object) as string
    ' The hero banner's sub-line: a discover's subtitle,
    ' else "N tracks · Curated by SoulSync" when it has
    ' tracks, else "Your library, nonstop"; a playlist's is
    ' its track count line.
    item = hero.item
    if hero.kind = "discover"
        if item.subtitle <> "" then return item.subtitle
        if item.trackCount > 0 then return iplIntStr(item.trackCount) + " tracks · Curated by SoulSync"
        return "Your library, nonstop"
    end if
    ' a playlist hero's line is always "${trackCount}
    ' tracks" — no singular form (PlaylistsHubContent).
    return iplIntStr(item.trackCount) + " tracks"
end function

function muPlaylistCardSubtitle(p as object) as string
    if p.problem <> invalid then return p.problem.text
    if p.smart then return "Smart playlist · " + muPlural(p.trackCount, "track")
    return muPlural(p.trackCount, "track")
end function

function muDiscoverCardSubtitle(d as object) as string
    if d.subtitle <> "" then return d.subtitle
    if d.trackCount > 0 then return iplIntStr(d.trackCount) + " tracks"
    return "SoulSync Mix"
end function

function muFilterChips(groups as object, yours as object, mirrored as object) as object
    ' PlaylistFilterBar's chips: "all", one per non-empty
    ' discover group, "yours", "mirrored" (the last two
    ' only when non-empty). The bar itself shows only when
    ' the chip count is > 2 (the caller checks).
    chips = [{ id: "all", label: "All" }]
    for each g in groups
        if g.items.Count() > 0
            chips.Push({ id: "disc:" + g.label, label: g.label + " (" + iplIntStr(g.items.Count()) + ")" })
        end if
    end for
    if yours.Count() > 0 then chips.Push({ id: "yours", label: "Yours (" + iplIntStr(yours.Count()) + ")" })
    if mirrored.Count() > 0 then chips.Push({ id: "mirrored", label: "Mirrored (" + iplIntStr(mirrored.Count()) + ")" })
    return chips
end function

function muFilterItems(filterId as string, groups as object, yours as object, mirrored as object) as object
    ' The filtered grid's items: {kind, item} pairs.
    out = []
    if left(filterId, 5) = "disc:"
        label = mid(filterId, 6)
        for each g in groups
            if g.label = label
                for each d in g.items
                    out.Push({ kind: "discover", item: d })
                end for
            end if
        end for
        return out
    end if
    if filterId = "yours"
        for each p in yours
            out.Push({ kind: "playlist", item: p })
        end for
    end if
    if filterId = "mirrored"
        for each p in mirrored
            out.Push({ kind: "playlist", item: p })
        end for
    end if
    return out
end function

' ------------------------------------------------------------ detail derivations

function muReleaseSummary(d as object) as string
    ' The artist hero's release line: the non-zero group
    ' counts plus the library size, joined " · ". only
    ' what's in the library.
    parts = []
    nAlbums = muOnlyHere(d.albums).Count()
    nEps = muOnlyHere(d.eps).Count()
    nSingles = muOnlyHere(d.singles).Count()
    if nAlbums > 0 then parts.Push(muPlural(nAlbums, "Album"))
    if nEps > 0 then parts.Push(muPlural(nEps, "EP"))
    if nSingles > 0 then parts.Push(muPlural(nSingles, "Single"))
    sizeTxt = muFormatBytes(d.totalSizeBytes)
    if sizeTxt <> "" then parts.Push(sizeTxt)
    return hmJoinParts(parts, " · ")
end function

function muArtistHeroUrl(base as string, d as object) as string
    ' The artist hero art: the resolved artist image, else
    ' the first release's art, else the artwork endpoint
    ' with the artist's own id (Android passes the artist
    ' id to albumArtworkUrl — ported as written).
    art = ""
    img = d.imageUrl
    if img = "" then img = d.remoteImageUrl
    art = hmResolveArtwork(base, img)
    if art <> "" then return art
    all = []
    for each a in d.albums
        all.Push(a)
    end for
    for each a in d.eps
        all.Push(a)
    end for
    for each a in d.singles
        all.Push(a)
    end for
    for each a in all
        aimg = a.imageUrl
        if aimg = "" then aimg = a.remoteImageUrl
        art = hmResolveArtwork(base, aimg)
        if art <> "" then return art
        if a.idStr <> "" then return hmAlbumArtwork(base, a.id)
    end for
    return hmAlbumArtwork(base, d.id)
end function

function muAboutTags(d as object) as object
    ' The About card's tags: about.tags + [mood, label],
    ' trimmed, non-blank, distinct by lowercase, take 8.
    raw = []
    for each t in d.aboutTags
        raw.Push(t)
    end for
    raw.Push(d.mood)
    raw.Push(d.label)
    out = []
    seen = {}
    for each t in raw
        tt = hmTrim(t)
        if tt <> ""
            k = lcase(tt)
            if not seen.DoesExist(k)
                seen[k] = true
                out.Push(tt)
                if out.Count() >= 8 then exit for
            end if
        end if
    end for
    return out
end function

function muDiscGroups(d as object) as object
    ' The discography rails in order, non-empty only:
    ' [{label, albums}].
    out = []
    if d.albums.Count() > 0 then out.Push({ label: "Albums", albums: d.albums })
    if d.eps.Count() > 0 then out.Push({ label: "EPs", albums: d.eps })
    if d.singles.Count() > 0 then out.Push({ label: "Singles", albums: d.singles })
    if d.appearsOn.Count() > 0 then out.Push({ label: "Appears On", albums: d.appearsOn })
    return out
end function

function muDiscSubtitle(a as object) as string
    ' A discography tile's subtitle: "year · N tracks",
    ' parts dropped when absent.
    parts = []
    if a.year > 0 then parts.Push(iplIntStr(a.year))
    if not a.isHere
        parts.Push("Not in your library")
    else if a.trackCount > 0
        parts.Push(muPlural(a.trackCount, "track"))
    end if
    return hmJoinParts(parts, " · ")
end function

' "album" -> "Album", but an ep is an EP
function muAlbumKind(kind as string) as string
    if lcase(kind) = "ep" then return "EP"
    return hmCapitalizeFirst(kind)
end function

' "Last played today" from two days {y, m, d} on this device's clock, and
' yesterday's. the server's own text is utc: in the evening it's tomorrow
function muLastPlayed(on as object, today as object, before as object) as string
    if on.y = today.y and on.m = today.m and on.d = today.d then return "Last played today"
    if on.y = before.y and on.m = before.m and on.d = before.d then return "Last played yesterday"
    months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    words = "Last played " + months[on.m - 1] + " " + iplIntStr(on.d)
    if on.y <> today.y then words = words + ", " + iplIntStr(on.y)
    return words
end function

function muAlbumRailSubtitle(a as object) as string
    ' The More by / Albums Like tile subtitle: "year ·
    ' AlbumType" (the type capitalized), parts dropped.
    parts = []
    if a.year > 0 then parts.Push(iplIntStr(a.year))
    if a.albumType <> "" then parts.Push(muAlbumKind(a.albumType))
    return hmJoinParts(parts, " · ")
end function

function muAlbumMetaLine(d as object, playableCount as integer) as string
    ' The album hero's meta line: capitalized type, year,
    ' the track count ("playable/total" unless all are
    ' playable), total runtime, total size.
    parts = []
    if d.albumType <> "" then parts.Push(muAlbumKind(d.albumType))
    if d.year > 0 then parts.Push(iplIntStr(d.year))
    total = d.tracks.Count()
    if playableCount = total
        parts.Push(muPlural(total, "track"))
    else
        parts.Push(iplIntStr(playableCount) + "/" + iplIntStr(total) + " tracks")
    end if
    rt = muFormatTotalRuntime(d.tracks)
    if rt <> "" then parts.Push(rt)
    sizeTxt = muFormatBytes(d.totalSizeBytes)
    if sizeTxt <> "" then parts.Push(sizeTxt)
    return hmJoinParts(parts, " · ")
end function

function muAudioBadge(tracks as object) as object
    ' The album page's audio badge: the most common
    ' non-blank file format (uppercase) and the average of
    ' the positive bitrates. Returns {text, lossless} or
    ' invalid when no track carries a format.
    counts = {}
    order = []
    brSum = 0&
    brCount = 0
    for each t in tracks
        if t.file <> invalid
            f = ucase(hmTrim(t.file.format))
            if f <> ""
                if not counts.DoesExist(f)
                    counts[f] = 0
                    order.Push(f)
                end if
                counts[f] = counts[f] + 1
            end if
            if t.file.bitrate > 0&
                brSum = brSum + t.file.bitrate
                brCount = brCount + 1
            end if
        end if
    end for
    if order.Count() = 0 then return invalid
    fmt = order[0]
    for each f in order
        if counts[f] > counts[fmt] then fmt = f
    end for
    ' listOfNotNull(fmt, brLabel): the bitrate part rides
    ' only when a positive bitrate exists to average.
    text = fmt
    if brCount > 0
        avgBr = brSum \ brCount
        brTxt = ""
        if avgBr > 10000&
            brTxt = iplIntStr(int(avgBr \ 1000&)) + " kbps"
        else
            brTxt = vxLongToStr(avgBr) + " kbps"
        end if
        text = fmt + " · " + brTxt
    end if
    lossless = (fmt = "FLAC" or fmt = "ALAC" or fmt = "WAV" or fmt = "AIFF" or fmt = "DSD")
    if lossless then text = "LOSSLESS · " + text
    return { text: text, lossless: lossless }
end function

function muDiscHeaders(tracks as object) as object
    ' The album tracklist's disc headers: shown when the
    ' tracks carry > 1 distinct non-null disc number. Per
    ' CinemaMusicDetailScreens: thisDisc = discNumber ?: 1
    ' is compared against the RAW previous disc value
    ' (null included) — so [1, null] yields no header at
    ' the null (1 == 1), while a null after a different
    ' disc does yield one (1 != null). Index 0 always
    ' heads. Returns {idx: "DISC n"}.
    distinct = {}
    for each t in tracks
        if t.discNumber >= 0 then distinct[iplIntStr(t.discNumber)] = true
    end for
    out = {}
    if distinct.Count() <= 1 then return out
    prev = -2
    for i = 0 to tracks.Count() - 1
        dn = tracks[i].discNumber
        thisDisc = dn
        if thisDisc < 0 then thisDisc = 1
        if i = 0 or thisDisc <> prev
            out[iplIntStr(i)] = "DISC " + iplIntStr(thisDisc)
        end if
        prev = dn
    end for
    return out
end function

function muShowsQueueActions(playableCount as integer, hasActiveItem as boolean, activeIsVideo as boolean) as boolean
    ' AudioQueueEdit.showsPlaylistQueueActions.
    return playableCount > 0 and hasActiveItem and (not activeIsVideo)
end function

' ------------------------------------------------------------ genres, moods, labels (android's GenreShelf)

' one genre however it's spelled ("Rap/Hip Hop", "Hip-Hop/Rap"), the way the
' server puts them together
function muShelfKey(name as string) as string
    words = []
    w = ""
    low = lcase(name)
    for i = 1 to len(low) + 1
        c = mid(low, i, 1)
        if (c >= "a" and c <= "z") or (c >= "0" and c <= "9")
            w = w + c
        else if w <> ""
            at = 0
            while at < words.Count() and words[at] <= w
                at = at + 1
            end while
            before = []
            for j = 0 to words.Count() - 1
                if j = at then before.Push(w)
                before.Push(words[j])
            end for
            if at = words.Count() then before.Push(w)
            words = before
            w = ""
        end if
    end for
    return hmJoinParts(words, " ")
end function

' the channels of one kind that have songs: "genre" or "vibe" (a mood)
function muShelfOf(channels as object, kind as string) as object
    out = []
    for each c in channels
        if c.kind = kind and c.trackItems.Count() > 0 then out.Push(c)
    end for
    return out
end function

' a genre's channel, which has songs of it from all over the library.
' invalid: too few songs for one
function muShelfChannel(channels as object, name as string) as dynamic
    key = muShelfKey(name)
    if key = "" then return invalid
    for each c in muShelfOf(channels, "genre")
        if muShelfKey(c.name) = key then return c
    end for
    return invalid
end function

' the same colour for a name on every screen and every day, and the app's:
' java's hashCode of the key, as a hue
function muShelfHue(name as string) as integer
    h = 0&
    key = muShelfKey(name)
    for i = 1 to len(key)
        h = (h * 31& + asc(mid(key, i, 1))) mod 4294967296&
    end for
    if h >= 2147483648& then h = 4294967296& - h
    return int(h mod 360&)
end function

function muHsv(hue as integer, sat as float, value as float) as string
    part = (hue mod 360) / 60
    c = value * sat
    ' how far between two of the six corners
    off = part - 2 * int(part / 2) - 1
    if off < 0 then off = -off
    x = c * (1 - off)
    low = value - c
    rgb = [[c, x, 0], [x, c, 0], [0, c, x], [0, x, c], [x, 0, c], [c, 0, x]][int(part)]
    out = "0x"
    for each v in rgb
        b = int((v + low) * 255 + 0.5)
        out = out + mid("0123456789ABCDEF", (b \ 16) + 1, 1) + mid("0123456789ABCDEF", (b mod 16) + 1, 1)
    end for
    return out + "FF"
end function

' dark enough for white words
function muShelfColour(name as string) as string
    return muHsv(muShelfHue(name), 0.62, 0.46)
end function

' who made these albums, the ones with the most of them first
function muShelfArtists(albums as object, most as integer) as object
    by = {}
    out = []
    for each a in albums
        if a.artistId >= 0 and hmTrim(a.artistName) <> "" and lcase(a.artistName) <> "various artists"
            id = iplIntStr(a.artistId)
            if not by.DoesExist(id)
                by[id] = { id: a.artistId, idStr: id, name: a.artistName, imageUrl: "/api/library/v2/artwork/artist/" + id, remoteImageUrl: "", albumCount: 0, trackCount: 0, genres: [] }
                out.Push(by[id])
            end if
            by[id].albumCount = by[id].albumCount + 1
        end if
    end for
    ranked = []
    for each one in out
        at = ranked.Count()
        while at > 0 and ranked[at - 1].albumCount < one.albumCount
            at = at - 1
        end while
        kept = []
        for i = 0 to ranked.Count()
            if i = at then kept.Push(one)
            if i < ranked.Count() then kept.Push(ranked[i])
        end for
        ranked = kept
    end for
    return hmTake(ranked, most)
end function

' "412 albums · 96 artists". total: -1 when the server didn't say. every: all
' of them are loaded, so the artists can be counted
function muShelfLine(total as integer, loaded as integer, artists as integer, every as boolean) as string
    n = total
    if n < 0 then n = loaded
    word = muMany(n, "album")
    if total < 0 and not every then word = muThousands(loaded) + "+ albums"
    if every and artists > 1 then return word + " · " + muMany(artists, "artist")
    return word
end function

' some albums to shuffle it from when it has no channel. only what can be played
function muShelfSome(albums as object, most as integer, seed as longinteger) as object
    here = []
    for each a in albums
        if a.tracksPresent > 0 then here.Push(a)
    end for
    return hmTake(muShuffle(here, seed), most)
end function

' how many there are of it altogether, or -1
function muPageTotal(data as dynamic) as integer
    if data = invalid or rkType(data) <> "roAssociativeArray" then return -1
    if rkType(data.pagination) <> "roAssociativeArray" then return -1
    return hmIntOrDef(data.pagination.total_count, -1)
end function

function muShelfPath(kind as string, name as string, page as integer, sortKey as string) as string
    return "/api/library/v2/albums?page=" + iplIntStr(page) + "&limit=40&sort=" + hmUrlEncode(sortKey) + "&" + kind + "=" + hmUrlEncode(name)
end function

' a channel's songs the way a list of songs has them
function muChannelSongs(channel as object) as object
    out = []
    for each t in channel.trackItems
        out.Push({
            id: t.id, idStr: t.idStr, title: t.title,
            artistName: t.artist, hasArtist: t.artist <> "",
            albumTitle: "", hasAlbum: false, albumId: t.albumId,
            duration: t.durationSec * 1000&
        })
    end for
    return out
end function

function muThousands(n as integer) as string
    t = iplIntStr(n)
    out = ""
    while len(t) > 3
        out = "," + right(t, 3) + out
        t = left(t, len(t) - 3)
    end while
    return t + out
end function

function muMany(n as integer, one as string) as string
    if n = 1 then return "1 " + one
    return muThousands(n) + " " + one + "s"
end function

' a name in pieces a line may end after: at a space, a dash and a slash
function muNamePieces(name as string) as object
    out = []
    w = ""
    for i = 1 to len(name)
        c = mid(name, i, 1)
        w = w + c
        if c = " " or c = "-" or c = "/"
            out.Push(w)
            w = ""
        end if
    end for
    if w <> "" then out.Push(w)
    return out
end function

' ------------------------------------------------------------ folders (core/library2/folders.py)

function muFolderPath(path as string, page as integer) as string
    return "/api/library/v2/folders?path=" + hmUrlEncode(path) + "&page=" + iplIntStr(page)
end function

' every song in it and in the folders in it, 500 at the most
function muFolderSongsPath(path as string, mixed as boolean) as string
    p = "/api/library/v2/folders/songs?path=" + hmUrlEncode(path) + "&count=500"
    if mixed then return p + "&shuffle=1"
    return p + "&after=0"
end function

' one folder: the folders in it (a page of them) and the songs right in it.
' path is the server's own name for the place, "" is the list of music folders
function muParseFolder(data as dynamic) as dynamic
    if data = invalid or rkType(data) <> "roAssociativeArray" or rkType(data.folders) <> "roArray" then return invalid
    folders = []
    for each f in data.folders
        if rkType(f) = "roAssociativeArray" and hmPrimStr(f.path) <> ""
            folders.Push({ name: hmPrimStr(f.name), path: hmPrimStr(f.path), songs: hmIntOrDef(f.songs, 0) })
        end if
    end for
    up = []
    if rkType(data.up) = "roArray"
        for each f in data.up
            if rkType(f) = "roAssociativeArray" then up.Push(hmPrimStr(f.name))
        end for
    end if
    songs = muParseSongsPage(data).items
    return {
        name: hmPrimStr(data.name), path: hmPrimStr(data.path), up: up, folders: folders,
        folderCount: hmIntOrDef(data.folder_count, folders.Count()),
        page: hmIntOrDef(data.page, 1), pages: hmIntOrDef(data.pages, 1),
        songs: songs, songCount: hmIntOrDef(data.song_count, songs.Count())
    }
end function

' "12 folders · 1 song here"
function muFolderLine(f as object) as string
    parts = []
    if f.folderCount > 0 then parts.Push(muMany(f.folderCount, "folder"))
    if f.songCount > 0
        word = muMany(f.songCount, "song")
        if f.folderCount > 0 then word = word + " here"
        parts.Push(word)
    end if
    return hmJoinParts(parts, " · ")
end function

' the way there: "Music › Rock › 1999", only its end when it's long
function muFolderTrail(f as object, most as integer) as string
    names = []
    for each n in f.up
        names.Push(n)
    end for
    names.Push(f.name)
    out = hmJoinParts(names, " › ")
    cut = 0
    while len(out) > most and cut < names.Count() - 1
        cut = cut + 1
        rest = ["…"]
        for i = cut to names.Count() - 1
            rest.Push(names[i])
        end for
        out = hmJoinParts(rest, " › ")
    end while
    return out
end function
