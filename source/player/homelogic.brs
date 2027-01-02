' homelogic.brs — pure Home data logic: JSON -> AA conversion
' with Android-identical defaults, the compact video-catalog
' decoder, artwork URL builders, and the TV Home feed
' construction. No I/O, no SceneGraph, no registry: every
' function here is exercised by tests/test_home.brs on the
' desktop harness.
'
' TRANSLATION (method rule, Dec 10, 2026): this file is a
' function-by-function translation of the Android sources at
' main dece11d (0.8.4) — NOT of the page study, which described
' the phone app and a stale alpha:
'   PlayerModels.kt    (models + VideoCatalogDecoder, the
'                       watched overlay + movie places map)
'   PlayerArtwork.kt   (URL builders + resolve + forItem)
'   PlayerApiClient.kt (streamUrl; home-layout, collections
'                       and discover-playlists wire shapes)
'   HomeLibraries.kt   (library rows + TitleCopies)
'   RecentEpisodeGroups.kt (new-episodes grouping)
'   CollectionShelves.kt   (collections shelves)
'   TvSpotlightHome.kt (the TV shelf builder + card builders)
'   HomeScreen.kt      (load model, seasonal/because inputs)
'   HomeEditorSheet.kt (editor labels/hints/styles/moves)
'   core/player/home_layout.py (server dev a6468c71: the row
'                       catalog + default layout)
' Divergences from the Kotlin are marked DIVERGENCE at the site.
'
' Conventions for normalized AAs (BrightScript has no null):
'   - absent string  -> ""
'   - absent int     -> 0 (years, tmdb ids, episode counts)
'   - absent rating  -> -1.0
'   - absent duration-> -1.0
'   - absent meta    -> invalid
' Wire values are coerced, never trusted: a mistyped field degrades
' to the Android decode default, it never throws.

' ------------------------------------------------------------ coercions

function hmPrimStr(v as dynamic) as string
    ' JsonPrimitive.content parity: strings pass through, numbers
    ' render as their literal text, booleans as "true"/"false".
    if v = invalid then return ""
    t = rkType(v)
    if t = "String" or t = "roString" then return v
    if t = "Integer" or t = "LongInteger" then return hmIdStr(v)
    if t = "Float" or t = "Double"
        if v = int(v) then return hmIdStr(int(v))
        return str(v)
    end if
    if t = "Boolean"
        if v then return "true"
        return "false"
    end if
    return ""
end function

function hmStrOrNull(v as dynamic) as string
    ' Kotlin strOrNull(): primitive content, with "" collapsed to
    ' null (absent). Returns "" for absent.
    s = hmPrimStr(v)
    if s = "" then return ""
    return s
end function

function hmIntOrInvalid(v as dynamic) as dynamic
    ' Kotlin intOrNullSafe(): intOrNull, else doubleOrNull -> Int.
    if v = invalid then return invalid
    t = rkType(v)
    if t = "Integer" or t = "LongInteger" then return int(v)
    if t = "Float" or t = "Double" then return int(v)
    if t = "String" or t = "roString"
        if hmIsIntText(v) then return int(val(v))
    end if
    return invalid
end function

function hmIdStr(v as dynamic) as string
    ' An id as a string, whichever numeric type the wire carried.
    ' (vxLongToStr is typed LongInteger only; the brs interpreter
    ' yields invalid when handed a plain Integer, so ids are
    ' formatted here instead.)
    if v = invalid then return ""
    t = rkType(v)
    if t = "LongInteger" then return vxLongToStr(v)
    if t = "Integer" then return iplIntStr(v)
    if t = "String" or t = "roString" then return v
    return ""
end function

function hmIntOrDef(v as dynamic, def as integer) as integer
    r = hmIntOrInvalid(v)
    if r = invalid then return def
    return int(r)
end function

function hmFloatOrInvalid(v as dynamic) as dynamic
    ' Kotlin doubleOrNullSafe().
    if v = invalid then return invalid
    t = rkType(v)
    if t = "Integer" or t = "LongInteger" then return v * 1.0
    if t = "Float" or t = "Double" then return v
    if t = "String" or t = "roString"
        if hmIsNumberText(v) then return val(v)
    end if
    return invalid
end function

function hmBoolOrInvalid(v as dynamic) as dynamic
    ' Kotlin boolOrNull(): toBooleanStrictOrNull, else int != 0.
    if v = invalid then return invalid
    t = rkType(v)
    if t = "Boolean" then return v
    if t = "Integer" or t = "LongInteger" then return v <> 0
    if t = "Float" or t = "Double" then return v <> 0.0
    if t = "String" or t = "roString"
        if v = "true" then return true
        if v = "false" then return false
    end if
    return invalid
end function

function hmBoolOrDef(v as dynamic, def as boolean) as boolean
    r = hmBoolOrInvalid(v)
    if r = invalid then return def
    return r
end function

function hmBoolStrict(v as dynamic) as boolean
    ' The recent-episodes has_still read: content.toBooleanStrict-
    ' OrNull() ?: false — a JSON number 1 reads as content "1",
    ' which is not strict boolean text, so it is false.
    if v = invalid then return false
    t = rkType(v)
    if t = "Boolean" then return v
    if t = "String" or t = "roString" then return v = "true"
    return false
end function

function hmIsIntText(s as string) as boolean
    if len(s) = 0 then return false
    startAt = 1
    if left(s, 1) = "-" then startAt = 2
    if startAt > len(s) then return false
    for i = startAt to len(s)
        c = mid(s, i, 1)
        if c < "0" or c > "9" then return false
    end for
    return true
end function

function hmIsNumberText(s as string) as boolean
    if len(s) = 0 then return false
    seenDot = false
    seenDigit = false
    startAt = 1
    if left(s, 1) = "-" then startAt = 2
    for i = startAt to len(s)
        c = mid(s, i, 1)
        if c = "."
            if seenDot then return false
            seenDot = true
        else if c >= "0" and c <= "9"
            seenDigit = true
        else
            return false
        end if
    end for
    return seenDigit
end function

' ------------------------------------------------------------ strings

function hmTrim(s as string) as string
    lo = 1
    hi = len(s)
    while lo <= hi and hmIsSpace(mid(s, lo, 1))
        lo = lo + 1
    end while
    while hi >= lo and hmIsSpace(mid(s, hi, 1))
        hi = hi - 1
    end while
    if hi < lo then return ""
    return mid(s, lo, hi - lo + 1)
end function

function hmIsSpace(c as string) as boolean
    return c = " " or c = chr(9) or c = chr(10) or c = chr(13)
end function

function hmCapitalizeFirst(s as string) as string
    ' Kotlin replaceFirstChar { it.uppercase() } for the ASCII item
    ' types it is applied to ("movie" -> "Movie", ...).
    if s = "" then return ""
    return ucase(left(s, 1)) + mid(s, 2)
end function

function hmFormatRating1(x as float) as string
    ' Kotlin "%.1f" (Formatter rounds half-up) for the non-negative
    ' ratings this formats.
    scaled = int(x * 10 + 0.5)
    return iplIntStr(scaled \ 10) + "." + iplIntStr(scaled mod 10)
end function

function hmJoinParts(parts as object, sep as string) as string
    out = ""
    for each p in parts
        if p <> ""
            if out <> "" then out = out + sep
            out = out + p
        end if
    end for
    return out
end function

function hmUrlEncode(s as string) as string
    ' Percent-encode everything outside the RFC 3986 unreserved
    ' set, for query parameter values (OkHttp addQueryParameter
    ' parity for the ids DELETE calls carry). a letter past ascii goes as its
    ' utf-8 bytes: "é" went as %E9, and "Beyoncé" was found nowhere.
    out = ""
    i = 1
    while i <= len(s)
        c = mid(s, i, 1)
        code = asc(c)
        if (code >= 65 and code <= 90) or (code >= 97 and code <= 122) or (code >= 48 and code <= 57) or c = "-" or c = "_" or c = "." or c = "~"
            out = out + c
        else
            ' half of an emoji: the other half is the next one
            if code >= 55296 and code <= 56319 and i < len(s)
                low = asc(mid(s, i + 1, 1))
                if low >= 56320 and low <= 57343
                    code = 65536 + (code - 55296) * 1024 + (low - 56320)
                    i = i + 1
                end if
            end if
            for each b in hmUtf8(code)
                out = out + "%" + mid("0123456789ABCDEF", (b \ 16) + 1, 1) + mid("0123456789ABCDEF", (b mod 16) + 1, 1)
            end for
        end if
        i = i + 1
    end while
    return out
end function

function hmUtf8(code as integer) as object
    if code < 128 then return [code]
    if code < 2048 then return [192 + code \ 64, 128 + code mod 64]
    if code < 65536 then return [224 + code \ 4096, 128 + (code \ 64) mod 64, 128 + code mod 64]
    return [240 + code \ 262144, 128 + (code \ 4096) mod 64, 128 + (code \ 64) mod 64, 128 + code mod 64]
end function

function hmTake(items as object, n as integer) as object
    out = []
    for each it in items
        if out.Count() >= n then exit for
        out.Push(it)
    end for
    return out
end function

' Stable merge sorts (Kotlin sortedByDescending is stable; the
' catalog can be large, so no quadratic sort).
function hmSortAddedDesc(items as object) as object
    return hmMergeSort(items, "added")
end function

' The newest k items by addedAt, in exactly the order
' hmSortAddedDesc gives them (descending, ties keep their input
' order). A full sort of a real library (9016 movies on
' Boulder's TV) cost 7.7 s of Home's build, Dec 11 2026, all to
' show 50 cards: this keeps a small sorted window instead, and
' walks the list newest-end first (catalogs come oldest first)
' so nearly every item is turned away with one compare.
function hmTopAddedDesc(items as object, k as integer) as object
    n = items.Count()
    if k <= 0 or n = 0 then return []
    top = [] ' entries { it, idx }, best first
    for i = n - 1 to 0 step -1
        it = items[i]
        keep = true
        if top.Count() >= k
            last = top[top.Count() - 1]
            c = vxStrCodePointCompare(it.addedAt, last.it.addedAt)
            ' worse, or tied with a smaller-index (earlier) item: out
            if c < 0 or (c = 0 and i > last.idx) then keep = false
        end if
        if keep
            ' the slot: after every entry that ranks before it
            slot = top.Count()
            while slot > 0
                prev = top[slot - 1]
                c = vxStrCodePointCompare(it.addedAt, prev.it.addedAt)
                if c < 0 or (c = 0 and i > prev.idx) then exit while
                slot = slot - 1
            end while
            top.Push(invalid)
            j = top.Count() - 1
            while j > slot
                top[j] = top[j - 1]
                j = j - 1
            end while
            top[slot] = { it: it, idx: i }
            if top.Count() > k then top.Pop()
        end if
    end for
    out = []
    for each e in top
        out.Push(e.it)
    end for
    return out
end function

' The first `want` of hmCopiesMovies / hmCopiesShows over the
' newest-first list, without sorting the whole list: a window a
' little larger than `want`, widened when copies collapse it.
function hmTopAddedCopies(copies as object, items as object, want as integer, isMovie as boolean) as object
    k = want + 10
    while true
        top = hmTopAddedDesc(items, k)
        if isMovie then deduped = hmCopiesMovies(copies, top) else deduped = hmCopiesShows(copies, top)
        if deduped.Count() >= want or top.Count() >= items.Count() then return hmTake(deduped, want)
        k = k * 2
    end while
    return []
end function

function hmSortRatingDesc(items as object) as object
    return hmMergeSort(items, "rating")
end function

function hmMergeSort(items as object, mode as string) as object
    n = items.Count()
    if n <= 1 then return items
    midIdx = n \ 2
    leftPart = []
    rightPart = []
    for i = 0 to n - 1
        if i < midIdx
            leftPart.Push(items[i])
        else
            rightPart.Push(items[i])
        end if
    end for
    leftSorted = hmMergeSort(leftPart, mode)
    rightSorted = hmMergeSort(rightPart, mode)
    out = []
    li = 0
    ri = 0
    while li < leftSorted.Count() and ri < rightSorted.Count()
        ' ">=" keeps the left (earlier) element first on ties:
        ' descending + stable.
        if hmSortKeyCompare(leftSorted[li], rightSorted[ri], mode) >= 0
            out.Push(leftSorted[li])
            li = li + 1
        else
            out.Push(rightSorted[ri])
            ri = ri + 1
        end if
    end while
    while li < leftSorted.Count()
        out.Push(leftSorted[li])
        li = li + 1
    end while
    while ri < rightSorted.Count()
        out.Push(rightSorted[ri])
        ri = ri + 1
    end while
    return out
end function

function hmSortKeyCompare(a as object, b as object, mode as string) as integer
    if mode = "rating"
        if a.rating > b.rating then return 1
        if a.rating < b.rating then return -1
        return 0
    end if
    ' "added": ISO timestamp strings, code-point compare (the
    ' verifier's comparator — BrightScript's < on strings is
    ' case-insensitive, timestamps must compare exactly).
    return vxStrCodePointCompare(a.addedAt, b.addedAt)
end function

' ------------------------------------------------------------ artwork
' PlayerArtwork.kt, value for value. `base` is the active base URL
' with no trailing slash (callers trim; builders assume it).

function hmStreamUrl(base as string, itemType as string, itemId as string) as string
    return base + "/api/player/stream/" + itemType + "/" + itemId
end function

function hmMoviePoster(base as string, id as integer) as string
    return base + "/api/video/poster/movie/" + iplIntStr(id) + "?w=342"
end function

function hmShowPoster(base as string, id as integer) as string
    return base + "/api/video/poster/show/" + iplIntStr(id) + "?w=342"
end function

function hmEpisodeStill(base as string, id as integer) as string
    return base + "/api/video/poster/episode/" + iplIntStr(id) + "?w=500"
end function

function hmMovieBackdrop(base as string, id as integer) as string
    return base + "/api/video/backdrop/movie/" + iplIntStr(id) + "?w=1280"
end function

function hmShowBackdrop(base as string, id as integer) as string
    return base + "/api/video/backdrop/show/" + iplIntStr(id) + "?w=1280"
end function

function hmAlbumArtwork(base as string, id as integer) as string
    return base + "/api/library/v2/artwork/album/" + iplIntStr(id) + "?size=thumb"
end function

function hmAudiobookCover(base as string, asin as string) as string
    return base + "/api/audiobooks/library/" + asin + "/cover"
end function

function hmResolveArtwork(base as string, url as string) as string
    ' PlayerArtwork.resolve(): "" for blank; absolute URLs pass;
    ' "//" gains https:; bare TMDB image paths go to the TMDB CDN;
    ' library artwork paths gain size=thumb when they lack a size;
    ' everything else is prefixed with the base.
    ' DIVERGENCE: Android's resolve first normalizes YouTube
    ' thumbnails (an i.ytimg.com URL carrying "_custom_" or
    ' "?sqp=" becomes the permanent hqdefault.jpg; a yt3 URL
    ' ending "=s0" becomes "=s512") and passes file:// and
    ' content:// URIs through untouched. Neither is ported: the
    ' server hands this client already-normalized thumbnail URLs,
    ' and Roku has no local-file artwork (the card builders
    ' blank file:// art themselves, as Android's TV cards do).
    if url = "" then return ""
    t = hmTrim(url)
    if t = "" then return ""
    if lcase(left(t, 7)) = "http://" or lcase(left(t, 8)) = "https://" then return t
    if left(t, 2) = "//" then return "https:" + t
    normalized = t
    if left(normalized, 1) <> "/" then normalized = "/" + normalized
    low = lcase(normalized)
    isImagePath = right(low, 4) = ".jpg" or right(low, 4) = ".png" or right(low, 5) = ".webp"
    if left(normalized, 5) <> "/api/" and left(normalized, 8) <> "/static/" and isImagePath
        return "https://image.tmdb.org/t/p/w342" + normalized
    end if
    if left(normalized, len("/api/library/v2/artwork/")) = "/api/library/v2/artwork/" and instr(1, normalized, "size=") = 0
        joiner = "?"
        if instr(1, normalized, "?") > 0 then joiner = "&"
        return base + normalized + joiner + "size=thumb"
    end if
    return base + normalized
end function

function hmArtworkForItem(base as string, itemType as string, itemId as string, preferBackdrop as boolean, parentId as string) as string
    ' PlayerArtwork.forItem(): the guaranteed fallback resolver.
    ' DIVERGENCE: the fallback widths are fixed (poster 342,
    ' backdrop 1280) where PlayerArtwork scales its defaults on
    ' TV (poster 342, backdrop 780, each x1.5 by its width
    ' scaler); the TV card builders ask their own widths
    ' explicitly, so only these last-resort fallbacks differ.
    intId = hmIntOrInvalid(itemId)
    if itemType = "movie"
        if intId = invalid then return ""
        if preferBackdrop then return hmMovieBackdrop(base, intId)
        return hmMoviePoster(base, intId)
    else if itemType = "show"
        if intId = invalid then return ""
        if preferBackdrop then return hmShowBackdrop(base, intId)
        return hmShowPoster(base, intId)
    else if itemType = "episode"
        if intId <> invalid then return hmEpisodeStill(base, intId)
        parentInt = hmIntOrInvalid(parentId)
        if parentInt = invalid then return ""
        if preferBackdrop then return hmShowBackdrop(base, parentInt)
        return hmShowPoster(base, parentInt)
    else if itemType = "audiobook"
        return hmAudiobookCover(base, itemId)
    else if itemType = "track"
        parentInt = hmIntOrInvalid(parentId)
        if parentInt = invalid then return ""
        return hmAlbumArtwork(base, parentInt)
    else if itemType = "youtube"
        return "https://i.ytimg.com/vi/" + itemId + "/mqdefault.jpg"
    end if
    return ""
end function

' ------------------------------------------------------------ catalog
' VideoCatalogDecoder (PlayerModels.kt): handles BOTH the compact
' positional wire format (rows are arrays indexed by
' fields.movie / fields.show, genre cells are ids into the genres
' dictionary) AND plain object lists. recent_episodes and youtube
' are always object lists.
'
' One unavoidable divergence, recorded: BrightScript ParseJSON
' maps JSON null and a missing key to the same invalid, so the
' decoder cannot distinguish "genre_ids present but null" from
' "genre_ids absent" (Kotlin's ?: falls through only on absent).
' The field preference order itself is reproduced exactly:
' positional rows try genre_ids then genres; object rows try
' genres then genre_ids (the Kotlin code really does differ).

function hmFieldIndexMap(list as dynamic) as object
    out = {}
    if list = invalid or rkType(list) <> "roArray" then return out
    for i = 0 to list.Count() - 1
        name = hmStrOrNull(list[i])
        if name <> "" then out[name] = i
    end for
    return out
end function

function hmCell(row as object, fields as object, name as string) as dynamic
    if rkType(row) = "roArray"
        if fields = invalid or not fields.DoesExist(name) then return invalid
        idx = fields[name]
        if idx < 0 or idx >= row.Count() then return invalid
        return row[idx]
    else if rkType(row) = "roAssociativeArray"
        if row.DoesExist(name) then return row[name]
    end if
    return invalid
end function

function hmGenreNames(cell as dynamic, genreMap as object) as object
    ' parseGenreIds(): each cell is an id into the genres dict;
    ' an unmapped cell survives only when it is not itself an
    ' integer (a literal genre name riding in the id slot).
    out = []
    if cell = invalid or rkType(cell) <> "roArray" then return out
    for each g in cell
        key = hmPrimStr(g)
        if key <> ""
            if genreMap.DoesExist(key)
                out.Push(genreMap[key])
            else if hmIntOrInvalid(key) = invalid
                out.Push(key)
            end if
        end if
    end for
    return out
end function

function hmGenresForRow(row as object, fields as object, genreMap as object) as object
    ' Field preference differs by row shape in the Kotlin decoder
    ' (see the header note): positional rows read genre_ids
    ' first, object rows read genres first.
    if rkType(row) = "roArray"
        cell = hmCell(row, fields, "genre_ids")
        if cell = invalid then cell = hmCell(row, fields, "genres")
    else
        cell = hmCell(row, fields, "genres")
        if cell = invalid then cell = hmCell(row, fields, "genre_ids")
    end if
    return hmGenreNames(cell, genreMap)
end function

function hmDecodeMovie(row as object, fields as object, genreMap as object) as object
    ' positionSeconds / durationSeconds / placeWatched start
    ' empty: the catalog's root progress map fills them in
    ' hmDecodeCatalog (withMoviePlaces). NOTE: no comment lines
    ' inside the AA literals in this file — the desktop brs
    ' interpreter silently corrupts a literal that contains one.
    id = hmIntOrInvalid(hmCell(row, fields, "id"))
    if id = invalid then return invalid
    title = hmStrOrNull(hmCell(row, fields, "title"))
    if title = "" then return invalid
    rating = hmFloatOrInvalid(hmCell(row, fields, "rating"))
    ratingVal = -1.0
    if rating <> invalid then ratingVal = rating
    return {
        id: id,
        idStr: hmIdStr(id),
        title: title,
        year: hmIntOrDef(hmCell(row, fields, "year"), 0),
        contentRating: hmStrOrNull(hmCell(row, fields, "content_rating")),
        rating: ratingVal,
        genres: hmGenresForRow(row, fields, genreMap),
        addedAt: hmStrOrNull(hmCell(row, fields, "added_at")),
        hasPoster: hmBoolOrDef(hmCell(row, fields, "has_poster"), true),
        hasBackdrop: hmBoolOrDef(hmCell(row, fields, "has_backdrop"), false),
        tmdbId: hmIntOrDef(hmCell(row, fields, "tmdb_id"), 0),
        runtimeSeconds: hmIntOrDef(hmCell(row, fields, "runtime_seconds"), -1),
        studio: hmStrOrNull(hmCell(row, fields, "studio")),
        collection: hmStrOrNull(hmCell(row, fields, "collection")),
        libraryId: hmIntOrDef(hmCell(row, fields, "library_id"), 0),
        positionSeconds: 0.0,
        durationSeconds: -1,
        placeWatched: false,
        progress: -1.0
    }
end function

function hmDecodeShow(row as object, fields as object, genreMap as object) as object
    id = hmIntOrInvalid(hmCell(row, fields, "id"))
    if id = invalid then return invalid
    title = hmStrOrNull(hmCell(row, fields, "title"))
    if title = "" then return invalid
    rating = hmFloatOrInvalid(hmCell(row, fields, "rating"))
    ratingVal = -1.0
    if rating <> invalid then ratingVal = rating
    rawEps = []
    epsCell = hmCell(row, fields, "episodes")
    if epsCell <> invalid and rkType(epsCell) = "roArray"
        for each e in epsCell
            if rkType(e) = "roArray" then rawEps.Push(e)
        end for
    end if
    epCount = hmIntOrInvalid(hmCell(row, fields, "episode_count"))
    if epCount = invalid then epCount = rawEps.Count()
    firstEpId = ""
    if rawEps.Count() > 0 and rawEps[0].Count() > 0
        firstEpId = hmPrimStr(rawEps[0][0])
    end if
    return {
        id: id,
        idStr: hmIdStr(id),
        title: title,
        year: hmIntOrDef(hmCell(row, fields, "year"), 0),
        contentRating: hmStrOrNull(hmCell(row, fields, "content_rating")),
        rating: ratingVal,
        genres: hmGenresForRow(row, fields, genreMap),
        addedAt: hmStrOrNull(hmCell(row, fields, "added_at")),
        hasPoster: hmBoolOrDef(hmCell(row, fields, "has_poster"), true),
        hasBackdrop: hmBoolOrDef(hmCell(row, fields, "has_backdrop"), false),
        tmdbId: hmIntOrDef(hmCell(row, fields, "tmdb_id"), 0),
        episodeCount: epCount,
        firstEpisodeId: firstEpId,
        episodes: rawEps,
        network: hmStrOrNull(hmCell(row, fields, "network")),
        libraryId: hmIntOrDef(hmCell(row, fields, "library_id"), 0)
    }
end function

' ------------------------------------------------- fast row decode
' The catalog's movies and shows arrive as positional rows (the
' fields block names the columns). Decoding them through hmCell and
' the generic coercions cost ~4 calls per field, ~0.75 ms a title on
' a Streaming Stick: 9+ s for a 12k-title library before Home could
' draw (Dec 16 2026). These read each column by its index once and
' take the common wire types inline; anything unusual goes through
' the same coercions as before, so the result is identical.

function hmColIndex(fields as object, name as string) as integer
    if fields <> invalid and fields.DoesExist(name) then return fields[name]
    return -1
end function

function hmMovieCols(fields as object) as object
    return {
        id: hmColIndex(fields, "id"), title: hmColIndex(fields, "title"),
        rating: hmColIndex(fields, "rating"), year: hmColIndex(fields, "year"),
        contentRating: hmColIndex(fields, "content_rating"),
        genreIds: hmColIndex(fields, "genre_ids"), genres: hmColIndex(fields, "genres"),
        addedAt: hmColIndex(fields, "added_at"), hasPoster: hmColIndex(fields, "has_poster"),
        hasBackdrop: hmColIndex(fields, "has_backdrop"), tmdbId: hmColIndex(fields, "tmdb_id"),
        runtime: hmColIndex(fields, "runtime_seconds"), studio: hmColIndex(fields, "studio"),
        collection: hmColIndex(fields, "collection"), libraryId: hmColIndex(fields, "library_id"),
        episodes: hmColIndex(fields, "episodes"), episodeCount: hmColIndex(fields, "episode_count"),
        network: hmColIndex(fields, "network")
    }
end function

function hmColAt(row as object, n as integer, i as integer) as dynamic
    if i < 0 or i >= n then return invalid
    return row[i]
end function

function hmFastStr(v as dynamic) as string
    t = type(v)
    if t = "roString" or t = "String" then return v
    return hmPrimStr(v)
end function

function hmFastInt(v as dynamic, def as integer) as integer
    t = type(v)
    if t = "roInt" or t = "roInteger" or t = "Integer" then return v
    return hmIntOrDef(v, def)
end function

function hmFastGenres(row as object, n as integer, cols as object, genreMap as object) as object
    cell = hmColAt(row, n, cols.genreIds)
    if cell = invalid then cell = hmColAt(row, n, cols.genres)
    out = []
    if type(cell) <> "roArray" then return out
    for each g in cell
        t = type(g)
        key = ""
        if t = "roString" or t = "String" then key = g else key = hmPrimStr(g)
        if key <> ""
            name = genreMap[key]
            if name <> invalid
                out.Push(name)
            else if hmIntOrInvalid(key) = invalid
                out.Push(key)
            end if
        end if
    end for
    return out
end function

function hmDecodeMovieRow(row as object, cols as object, genreMap as object) as object
    n = row.Count()
    id = hmIntOrInvalid(hmColAt(row, n, cols.id))
    if id = invalid then return invalid
    title = hmFastStr(hmColAt(row, n, cols.title))
    if title = "" then return invalid
    rating = hmFloatOrInvalid(hmColAt(row, n, cols.rating))
    ratingVal = -1.0
    if rating <> invalid then ratingVal = rating
    return {
        id: id,
        idStr: hmIdStr(id),
        title: title,
        year: hmFastInt(hmColAt(row, n, cols.year), 0),
        contentRating: hmFastStr(hmColAt(row, n, cols.contentRating)),
        rating: ratingVal,
        genres: hmFastGenres(row, n, cols, genreMap),
        addedAt: hmFastStr(hmColAt(row, n, cols.addedAt)),
        hasPoster: hmBoolOrDef(hmColAt(row, n, cols.hasPoster), true),
        hasBackdrop: hmBoolOrDef(hmColAt(row, n, cols.hasBackdrop), false),
        tmdbId: hmFastInt(hmColAt(row, n, cols.tmdbId), 0),
        runtimeSeconds: hmFastInt(hmColAt(row, n, cols.runtime), -1),
        studio: hmFastStr(hmColAt(row, n, cols.studio)),
        collection: hmFastStr(hmColAt(row, n, cols.collection)),
        libraryId: hmFastInt(hmColAt(row, n, cols.libraryId), 0),
        positionSeconds: 0.0,
        durationSeconds: -1,
        placeWatched: false,
        progress: -1.0
    }
end function

function hmDecodeShowRow(row as object, cols as object, genreMap as object) as object
    n = row.Count()
    id = hmIntOrInvalid(hmColAt(row, n, cols.id))
    if id = invalid then return invalid
    title = hmFastStr(hmColAt(row, n, cols.title))
    if title = "" then return invalid
    rating = hmFloatOrInvalid(hmColAt(row, n, cols.rating))
    ratingVal = -1.0
    if rating <> invalid then ratingVal = rating
    rawEps = []
    epsCell = hmColAt(row, n, cols.episodes)
    if type(epsCell) = "roArray"
        for each e in epsCell
            if type(e) = "roArray" then rawEps.Push(e)
        end for
    end if
    epCount = hmIntOrInvalid(hmColAt(row, n, cols.episodeCount))
    if epCount = invalid then epCount = rawEps.Count()
    firstEpId = ""
    if rawEps.Count() > 0 and rawEps[0].Count() > 0
        firstEpId = hmPrimStr(rawEps[0][0])
    end if
    return {
        id: id,
        idStr: hmIdStr(id),
        title: title,
        year: hmFastInt(hmColAt(row, n, cols.year), 0),
        contentRating: hmFastStr(hmColAt(row, n, cols.contentRating)),
        rating: ratingVal,
        genres: hmFastGenres(row, n, cols, genreMap),
        addedAt: hmFastStr(hmColAt(row, n, cols.addedAt)),
        hasPoster: hmBoolOrDef(hmColAt(row, n, cols.hasPoster), true),
        hasBackdrop: hmBoolOrDef(hmColAt(row, n, cols.hasBackdrop), false),
        tmdbId: hmFastInt(hmColAt(row, n, cols.tmdbId), 0),
        episodeCount: epCount,
        firstEpisodeId: firstEpId,
        episodes: rawEps,
        network: hmFastStr(hmColAt(row, n, cols.network)),
        libraryId: hmFastInt(hmColAt(row, n, cols.libraryId), 0)
    }
end function

' The catalog's change fingerprint for revalidation. Android's
' is CatalogPrint (core/player/CatalogPrint.kt): a SHA-256 over
' the raw body, compared by PlayerApiClient so an unchanged
' catalog comes back as the SAME object and Home skips every
' downstream rebuild. DIVERGENCE: Android hashes the body's
' UTF-16 chars; this hashes the body's ASCII-folded bytes
' (cxBytesFromAscii) plus its character length. The identity
' semantics are the point — same body, same fingerprint; a body
' changed only in non-ASCII characters at identical length and
' ASCII skeleton would read as unchanged, which for a catalog
' (ids, counts and structure all ASCII) cannot occur in
' practice. "" for an empty body (never a match).
function hmCatalogBodyHash(body as string) as string
    if body = "" then return ""
    return cxSha256HexOfAscii(body) + "-" + iplIntStr(len(body))
end function

function hmDecodeCatalog(root as dynamic) as object
    empty = {
        movies: [], shows: [], recentEpisodes: [], youtube: [],
        kinds: { movies: false, shows: false, youtube: false },
        libraries: [], watched: { movie: {}, episode: {}, youtube: {} }
    }
    if root = invalid or rkType(root) <> "roAssociativeArray" then return empty

    movieFields = {}
    showFields = {}
    if root.DoesExist("fields") and rkType(root.fields) = "roAssociativeArray"
        movieFields = hmFieldIndexMap(root.fields.movie)
        showFields = hmFieldIndexMap(root.fields.show)
    end if
    genreMap = {}
    if root.DoesExist("genres") and rkType(root.genres) = "roAssociativeArray"
        for each k in root.genres
            genreMap[k] = hmPrimStr(root.genres[k])
        end for
    end if

    movies = []
    if root.DoesExist("movies") and rkType(root.movies) = "roArray"
        mcols = hmMovieCols(movieFields)
        for each row in root.movies
            if type(row) = "roArray"
                mv = hmDecodeMovieRow(row, mcols, genreMap)
            else
                mv = hmDecodeMovie(row, movieFields, genreMap)
            end if
            if mv <> invalid then movies.Push(mv)
        end for
    end if
    shows = []
    if root.DoesExist("shows") and rkType(root.shows) = "roArray"
        scols = hmMovieCols(showFields)
        for each row in root.shows
            if type(row) = "roArray"
                s = hmDecodeShowRow(row, scols, genreMap)
            else
                s = hmDecodeShow(row, showFields, genreMap)
            end if
            if s <> invalid then shows.Push(s)
        end for
    end if
    recent = []
    if root.DoesExist("recent_episodes") and rkType(root.recent_episodes) = "roArray"
        for each item in root.recent_episodes
            ep = hmDecodeRecentEpisode(item)
            if ep <> invalid then recent.Push(ep)
        end for
    end if
    yt = []
    if root.DoesExist("youtube") and rkType(root.youtube) = "roArray"
        for each item in root.youtube
            v = hmDecodeYoutube(item)
            if v <> invalid then yt.Push(v)
        end for
    end if
    kinds = { movies: movies.Count() > 0, shows: shows.Count() > 0, youtube: yt.Count() > 0 }
    if root.DoesExist("kinds") and rkType(root.kinds) = "roAssociativeArray"
        kinds.movies = hmBoolOrDef(root.kinds.movies, kinds.movies)
        kinds.shows = hmBoolOrDef(root.kinds.shows, kinds.shows)
        kinds.youtube = hmBoolOrDef(root.kinds.youtube, kinds.youtube)
    end if
    ' libraries (PlayerLibrary): id required; kind defaults "movie"
    libraries = []
    if root.DoesExist("libraries") and rkType(root.libraries) = "roArray"
        for each el in root.libraries
            if rkType(el) = "roAssociativeArray"
                lid = hmIntOrInvalid(el.id)
                if lid <> invalid
                    kind = hmPrimStr(el.kind)
                    if kind = "" then kind = "movie"
                    inGuide = hmBoolOrInvalid(el.in_guide)
                    inGuideVal = (kind <> "home")
                    if inGuide <> invalid then inGuideVal = inGuide
                    uhd = hmBoolOrInvalid(el.uhd)
                    uhdVal = -1
                    if uhd <> invalid
                        if uhd then uhdVal = 1 else uhdVal = 0
                    end if
                    libraries.Push({
                        id: lid, idStr: hmIdStr(lid), kind: kind,
                        name: hmPrimStr(el.name),
                        ownPage: hmBoolStrict(el.own_page),
                        isMain: hmBoolStrict(el.main),
                        inGuide: inGuideVal, uhd: uhdVal
                    })
                end if
            end if
        end for
    end if
    ' the profile's place in each movie rides a root progress map
    ' (withMoviePlaces): {progress: {movie: {"<id>": {position_seconds,
    ' duration_seconds, watched}}}}
    if root.DoesExist("progress") and rkType(root.progress) = "roAssociativeArray"
        if root.progress.DoesExist("movie") and rkType(root.progress.movie) = "roAssociativeArray"
            movies = hmApplyMoviePlaces(movies, root.progress.movie)
        end if
    end if
    ' what this profile has watched, for the cards' check marks
    watched = { movie: {}, episode: {}, youtube: {} }
    if root.DoesExist("watched") and rkType(root.watched) = "roAssociativeArray"
        for each kindKey in ["movie", "episode", "youtube"]
            if root.watched.DoesExist(kindKey) and rkType(root.watched[kindKey]) = "roArray"
                set = {}
                for each wid in root.watched[kindKey]
                    s = hmPrimStr(wid)
                    if s <> "" then set[s] = true
                end for
                watched[kindKey] = set
            end if
        end for
    end if
    return { movies: movies, shows: shows, recentEpisodes: recent, youtube: yt, kinds: kinds, libraries: libraries, watched: watched }
end function

' withMoviePlaces (PlayerModels.kt): a place entry REPLACES the
' movie's place wholesale — position = the entry's
' position_seconds or 0.0, duration = its duration_seconds or
' none, watched = its "watched" or FALSE. A field the entry
' lacks RESETS; it never keeps a value from anywhere else.
function hmApplyMoviePlaces(movies as object, places as dynamic) as object
    if places = invalid or rkType(places) <> "roAssociativeArray" then return movies
    for each mv in movies
        if places.DoesExist(mv.idStr)
            place = places[mv.idStr]
            if rkType(place) = "roAssociativeArray"
                pPos = hmFloatOrInvalid(place.position_seconds)
                if pPos = invalid then pPos = 0.0
                mv.positionSeconds = pPos
                pDur = hmIntOrInvalid(place.duration_seconds)
                if pDur = invalid then pDur = -1
                mv.durationSeconds = pDur
                mv.placeWatched = hmBoolStrict(place.watched)
                mv.progress = hmYtProgress(mv.positionSeconds, mv.durationSeconds, mv.placeWatched)
            end if
        end if
    end for
    return movies
end function

' ytProgress (PlayerModels.kt): a part-watched bar only. Watched,
' unstarted, or no duration -> -1 (no bar; a finished title gets
' the watched check instead).
function hmYtProgress(positionSeconds as float, durationSeconds as integer, watchedFlag as boolean) as float
    if watchedFlag then return -1.0
    if positionSeconds <= 0.0 then return -1.0
    if durationSeconds <= 0 then return -1.0
    f = positionSeconds / durationSeconds
    if f > 1.0 then f = 1.0
    if f < 0.0 then f = 0.0
    return f
end function

function hmDecodeRecentEpisode(item as dynamic) as object
    if item = invalid or rkType(item) <> "roAssociativeArray" then return invalid
    id = hmIntOrInvalid(item.id)
    if id = invalid then return invalid
    posS = hmFloatOrInvalid(item.position_seconds)
    posVal = 0.0
    if posS <> invalid then posVal = posS
    durVal = hmIntOrDef(item.duration_seconds, -1)
    watchedFlag = hmBoolStrict(item.watched)
    return {
        id: id,
        idStr: hmIdStr(id),
        showId: hmIntOrDef(item.show_id, 0),
        showTitle: hmPrimStr(item.show_title),
        seasonNumber: hmIntOrDef(item.season_number, 1),
        episodeNumber: hmIntOrDef(item.episode_number, 1),
        title: hmPrimStr(item.title),
        hasStill: hmBoolStrict(item.has_still),
        addedAt: hmPrimStr(item.added_at),
        seasonId: hmIntOrDef(item.season_id, 0),
        hasSeasonPoster: hmBoolStrict(item.has_season_poster),
        airDate: hmPrimStr(item.air_date),
        runtimeSeconds: hmIntOrDef(item.runtime_seconds, -1),
        overview: hmPrimStr(item.overview),
        newInShow: hmIntOrDef(item.new_in_show, 0),
        progress: hmYtProgress(posVal, durVal, watchedFlag),
        landscapeUrl: hmPrimStr(item.landscape_url),
        posterPick: hmPrimStr(item.poster_url)
    }
end function

function hmDecodeYoutube(item as dynamic) as object
    if item = invalid or rkType(item) <> "roAssociativeArray" then return invalid
    id = hmPrimStr(item.id)
    if id = "" then id = hmPrimStr(item.youtube_id)
    if id = "" then return invalid
    ytId = hmPrimStr(item.youtube_id)
    if ytId = "" then ytId = id
    posS = hmFloatOrInvalid(item.position_seconds)
    posVal = 0.0
    if posS <> invalid then posVal = posS
    durVal = hmIntOrDef(item.duration_seconds, -1)
    watchedFlag = hmBoolStrict(item.watched)
    views = hmFloatOrInvalid(item.view_count)
    viewsVal = -1.0
    if views <> invalid then viewsVal = views
    return {
        id: id,
        youtubeId: ytId,
        title: hmPrimStr(item.title),
        thumbnailUrl: hmPrimStr(item.thumbnail_url),
        channelId: hmPrimStr(item.channel_id),
        channelTitle: hmPrimStr(item.channel_title),
        addedAt: hmPrimStr(item.added_at),
        durationSeconds: durVal,
        publishedAt: hmPrimStr(item.published_at),
        channelAvatar: hmPrimStr(item.channel_avatar),
        seasonPoster: hmPrimStr(item.season_poster),
        viewCount: viewsVal,
        quality: hmPrimStr(item.quality),
        watchedFlag: watchedFlag,
        progress: hmYtProgress(posVal, durVal, watchedFlag)
    }
end function

function hmCatalogIndexById(items as object) as object
    out = {}
    for each it in items
        out[it.idStr] = it
    end for
    return out
end function

' ------------------------------------------------------------ responses
' Envelope decoders for the Home load calls, with the Kotlin
' models' defaults (PlayerModels.kt). A malformed ITEM degrades
' the way kotlinx + coerceInputValues would: required fields
' missing -> the item is dropped; defaulted fields -> defaults.

function hmParseMeta(raw as dynamic) as object
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    ' backdropPresent / artworkPresent record "key present with a
    ' non-null value": Kotlin's backdrop ?: artwork falls through
    ' on null but NOT on "", and the continue card's art choice
    ' depends on the difference (study 3.3).
    return {
        title: hmPrimStr(raw.title),
        subtitle: hmPrimStr(raw.subtitle),
        artwork: hmPrimStr(raw.artwork),
        backdrop: hmPrimStr(raw.backdrop),
        href: hmPrimStr(raw.href),
        parentId: hmPrimStr(raw.parent_id),
        parentTitle: hmPrimStr(raw.parent_title),
        backdropPresent: raw.DoesExist("backdrop") and raw.backdrop <> invalid,
        artworkPresent: raw.DoesExist("artwork") and raw.artwork <> invalid
    }
end function

function hmProgressFraction(positionSeconds as float, durationSeconds as float) as float
    ' ProgressRow.progressFraction: 0 when duration is absent or
    ' <= 0, else position/duration clamped to [0, 1].
    if durationSeconds <= 0 then return 0.0
    f = positionSeconds / durationSeconds
    if f < 0 then return 0.0
    if f > 1 then return 1.0
    return f
end function

function hmParseContinueItems(data as dynamic) as object
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("items") or rkType(data.items) <> "roArray" then return out
    for each raw in data.items
        if rkType(raw) = "roAssociativeArray"
            itemType = hmPrimStr(raw.item_type)
            itemId = hmPrimStr(raw.item_id)
            if itemType <> "" and itemId <> ""
                posRaw = hmFloatOrInvalid(raw.position_seconds)
                posVal = 0.0
                if posRaw <> invalid then posVal = posRaw
                dur = hmFloatOrInvalid(raw.duration_seconds)
                durVal = -1.0
                if dur <> invalid then durVal = dur
                out.Push({
                    itemType: itemType,
                    itemId: itemId,
                    positionSeconds: posVal,
                    durationSeconds: durVal,
                    finished: hmBoolOrDef(raw.finished, false),
                    meta: hmParseMeta(raw.meta),
                    updatedAt: hmPrimStr(raw.updated_at),
                    ' the server's pick by card shape (#2819): an
                    ' episode's show banner (else its still) / a
                    ' movie's backdrop, else a poster
                    landscapeUrl: hmPrimStr(raw.landscape_url),
                    posterPick: hmPrimStr(raw.poster_url),
                    friend: hmParseRowFriend(raw.friend)
                })
            end if
        end if
    end for
    return out
end function

' where a continue row is, when it's a friend's title: {id, name}, else invalid
function hmParseRowFriend(raw as dynamic) as dynamic
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    id = hmIntOrInvalid(raw.id)
    if id = invalid or id <= 0 then return invalid
    return { id: id, name: hmPrimStr(raw.name) }
end function

function hmMetaArt(meta as dynamic, which as string) as string
    if meta = invalid then return ""
    return hmPrimStr(meta[which])
end function

' a friend's title on your own Continue Watching: drawn from what was kept
' with its place, opened at theirs
function hmFriendContinueCard(base as string, item as object, prefix as string, frac as float) as object
    card = hmSpotCard()
    card.key = prefix + "-friend-" + item.itemType + "-" + item.itemId
    card.title = "At " + item.friend.name
    href = ""
    if item.meta <> invalid
        if item.meta.title <> "" then card.title = item.meta.title
        card.subtitle = item.meta.subtitle
        card.posterUrl = hmResolveArtwork(base, item.meta.artwork)
        card.backdropUrl = hmResolveArtwork(base, item.meta.backdrop)
        if card.backdropUrl = "" then card.backdropUrl = card.posterUrl
        if card.posterUrl = "" then card.posterUrl = card.backdropUrl
        href = item.meta.href
    end if
    card.progress = frac
    card.action = { kind: "friend", friend: item.friend, href: href }
    return card
end function

function hmParseWatchlistItems(data as dynamic) as object
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("items") or rkType(data.items) <> "roArray" then return out
    for each raw in data.items
        if rkType(raw) = "roAssociativeArray"
            itemType = hmPrimStr(raw.item_type)
            itemId = hmPrimStr(raw.item_id)
            if itemType <> "" and itemId <> ""
                out.Push({
                    itemType: itemType,
                    itemId: itemId,
                    meta: hmParseMeta(raw.meta),
                    addedAt: hmPrimStr(raw.added_at)
                })
            end if
        end if
    end for
    return out
end function

function hmParseAlbums(data as dynamic) as object
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("albums") or rkType(data.albums) <> "roArray" then return out
    for each raw in data.albums
        if rkType(raw) = "roAssociativeArray"
            id = hmIntOrInvalid(raw.id)
            title = hmPrimStr(raw.title)
            if id <> invalid and title <> ""
                out.Push({
                    id: id,
                    idStr: hmIdStr(id),
                    title: title,
                    imageUrl: hmPrimStr(raw.image_url),
                    artistName: hmPrimStr(raw.artist_name),
                    year: hmIntOrDef(raw.year, 0),
                    trackCount: hmIntOrDef(raw.track_count, 0)
                })
            end if
        end if
    end for
    return out
end function

function hmParsePodcasts(data as dynamic) as object
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("podcasts") or rkType(data.podcasts) <> "roArray" then return out
    for each raw in data.podcasts
        if rkType(raw) = "roAssociativeArray"
            id = hmIntOrInvalid(raw.id)
            feedUrl = hmPrimStr(raw.feed_url)
            title = hmPrimStr(raw.title)
            if id <> invalid and feedUrl <> "" and title <> ""
                out.Push({
                    id: id,
                    idStr: hmIdStr(id),
                    title: title,
                    author: hmPrimStr(raw.author),
                    artworkUrl: hmPrimStr(raw.artwork_url),
                    description: hmPrimStr(raw.description)
                })
            end if
        end if
    end for
    return out
end function

function hmParseBooks(data as dynamic) as object
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("books") or rkType(data.books) <> "roArray" then return out
    for each raw in data.books
        if rkType(raw) = "roAssociativeArray"
            asin = hmPrimStr(raw.asin)
            title = hmPrimStr(raw.title)
            if asin <> "" and title <> ""
                runtimeMin = hmIntOrInvalid(raw.runtime_minutes)
                runtimeVal = -1
                if runtimeMin <> invalid then runtimeVal = runtimeMin
                out.Push({
                    asin: asin,
                    title: title,
                    author: hmPrimStr(raw.author),
                    coverUrl: hmPrimStr(raw.cover_url),
                    seriesTitle: hmPrimStr(raw.series_title),
                    runtimeMinutes: runtimeVal
                })
            end if
        end if
    end for
    return out
end function

function hmDefaultSettings() as object
    ' PlayerSettings decode defaults (PlayerModels.kt). Keys keep
    ' their wire (snake_case) names: this AA is also the body the
    ' Settings screen will PUT back whole (how-it-works 2.1).
    return {
        share_activity: true,
        autoplay_next: true,
        still_watching_after: 3,
        show_movie_ratings: false,
        show_tv_episode_count: true,
        show_year_on_cards: true,
        show_episode_badges: false,
        sidebar_order: [],
        sidebar_hidden: []
    }
end function

function hmParseSettings(data as dynamic) as object
    out = hmDefaultSettings()
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    s = data
    if data.DoesExist("settings") and rkType(data.settings) = "roAssociativeArray" then s = data.settings
    out.share_activity = hmBoolOrDef(s.share_activity, true)
    out.autoplay_next = hmBoolOrDef(s.autoplay_next, true)
    out.still_watching_after = hmIntOrDef(s.still_watching_after, 3)
    out.show_movie_ratings = hmBoolOrDef(s.show_movie_ratings, false)
    out.show_tv_episode_count = hmBoolOrDef(s.show_tv_episode_count, true)
    out.show_year_on_cards = hmBoolOrDef(s.show_year_on_cards, true)
    out.show_episode_badges = hmBoolOrDef(s.show_episode_badges, false)
    ' per-profile theme (current main): the shell swaps accent and
    ' canvas from these; Home reads the accent for its own marks
    out.accent_color = hmPrimStr(s.accent_color)
    out.canvas_theme = hmPrimStr(s.canvas_theme)
    if s.subtitle_language <> invalid then out.subtitle_language = hmPrimStr(s.subtitle_language)
    ' only from a server that has the setting: without a switch to turn it
    ' off, a queue ends where it always did
    if s.play_missing_songs <> invalid then out.play_missing_songs = hmBoolOrDef(s.play_missing_songs, true)
    if s.keep_music_going <> invalid then out.keep_music_going = hmBoolOrDef(s.keep_music_going, true)
    if s.video_loudness <> invalid then out.video_loudness = hmBoolOrDef(s.video_loudness, false)
    ' the sidebar's places in this profile's own order / left out
    ' (PlayerSettings.sidebarOrder / sidebarHidden); the shell
    ' combines them with the server's in sidebarlogic.brs
    ' (effectiveSidebarOrder / effectiveSidebarHidden). Lenient
    ' per element, like the rest of this parse: a non-string
    ' entry is skipped, never a failed decode.
    out.sidebar_order = hmStringList(s.sidebar_order)
    out.sidebar_hidden = hmStringList(s.sidebar_hidden)
    return out
end function

' A JSON array read as a list of strings: non-array -> empty,
' non-string elements skipped (the manual-parse house style;
' kotlinx would fail the whole list on a mistyped element).
function hmStringList(v as dynamic) as object
    out = []
    if v = invalid or rkType(v) <> "roArray" then return out
    for each el in v
        t = rkType(el)
        if t = "String" or t = "roString" then out.Push(el)
    end for
    return out
end function

' The six accent swatches (SoulSyncTheme.kt
' SOULSYNC_ACCENT_SWATCHES): name -> accent, accent light, as
' RRGGBBAA integers. Unknown/empty = the emerald default.
function hmAccentFor(settings as object) as object
    name = ""
    if settings <> invalid then name = lcase(hmPrimStr(settings.accent_color))
    if name = "violet" then return { accent: &hA855F7FF, accentLight: &hC084FCFF }
    if name = "ocean" then return { accent: &h38BDF8FF, accentLight: &h7DD3FCFF }
    if name = "amber" then return { accent: &hF59E0BFF, accentLight: &hFBBF24FF }
    if name = "rose" then return { accent: &hF43F5EFF, accentLight: &hFB7185FF }
    if name = "crimson" then return { accent: &hE50914FF, accentLight: &hF83842FF }
    return { accent: &h1DB954FF, accentLight: &h1ED760FF }
end function

' the accent as a SceneGraph color string (RRGGBBAA)
function hmAccentHex(settings as object) as string
    name = ""
    if settings <> invalid then name = lcase(hmPrimStr(settings.accent_color))
    if name = "violet" then return "0xA855F7FF"
    if name = "ocean" then return "0x38BDF8FF"
    if name = "amber" then return "0xF59E0BFF"
    if name = "rose" then return "0xF43F5EFF"
    if name = "crimson" then return "0xE50914FF"
    return "0x1DB954FF"
end function

' the accent light as a SceneGraph color string (RRGGBBAA)
function hmAccentLightHex(settings as object) as string
    name = ""
    if settings <> invalid then name = lcase(hmPrimStr(settings.accent_color))
    if name = "violet" then return "0xC084FCFF"
    if name = "ocean" then return "0x7DD3FCFF"
    if name = "amber" then return "0xFBBF24FF"
    if name = "rose" then return "0xFB7185FF"
    if name = "crimson" then return "0xF83842FF"
    return "0x1ED760FF"
end function

' ------------------------------------------------------------ layout
' HomeLayout / HomeLayoutResponse (PlayerModels.kt) plus the
' server contract from docs/pages/home.md section 5.4: the fetch
' response is {success, layout, scope, catalog} — scope, NOT the
' "shared" boolean Android's model declares (the server never
' sends "shared"; Android's switch silently defaults to true).

function hmDefaultLayoutRows() as object
    ' PlayerModels.HomeLayout.defaultRows() (PlayerModels.kt),
    ' row for row — the ANDROID CLIENT's own default, what a
    ' profile sees before it arranges anything and what Home
    ' shows before the first fetch lands. (Not the server's
    ' default_layout() in core/player/home_layout.py; the two
    ' are separate defaults and this one is the client's.)
    return [
        { id: "continue", style: "wide", on: true },
        { id: "recent-movies", style: "standard", on: true },
        { id: "new-episodes", style: "wide", on: true },
        { id: "recent-music", style: "standard", on: true },
        { id: "youtube", style: "wide", on: true },
        { id: "live-guide", style: "wide", on: true },
        { id: "premieres", style: "wide", on: true },
        { id: "discovery-playlists", style: "standard", on: true },
        { id: "top-movies", style: "ranked", on: true },
        { id: "top-shows", style: "ranked", on: true },
        { id: "collections", style: "standard", on: true },
        { id: "because", style: "standard", on: true },
        { id: "seasonal", style: "standard", on: true },
        { id: "audiobooks", style: "standard", on: true },
        { id: "podcasts", style: "standard", on: true }
    ]
end function

function hmDefaultLayout() as object
    return { version: 1, billboard: true, rows: hmDefaultLayoutRows() }
end function

function hmParseLayoutRow(raw as dynamic) as object
    ' LayoutRow{id, style = "standard", on = true}. id has no
    ' Kotlin default: a row without one fails the whole decode,
    ' so the caller treats invalid here as a failed response.
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    id = hmPrimStr(raw.id)
    if id = "" then return invalid
    style = hmPrimStr(raw.style)
    if style = "" then style = "standard"
    return { id: id, style: style, on: hmBoolOrDef(raw.on, true) }
end function

function hmParseHomeLayoutResponse(data as dynamic) as object
    ' Returns {ok, layout, catalog, scope}. ok=false mirrors a
    ' kotlinx decode failure: Home keeps its current/default
    ' layout and the initial shared flag.
    fail = { ok: false, layout: hmDefaultLayout(), catalog: { version: 1, rows: [] }, scope: "" }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return fail
    if not data.DoesExist("layout") or rkType(data.layout) <> "roAssociativeArray" then return fail
    rawLayout = data.layout
    layout = {
        version: hmIntOrDef(rawLayout.version, 1),
        billboard: hmBoolOrDef(rawLayout.billboard, true),
        rows: hmDefaultLayoutRows()
    }
    if rawLayout.DoesExist("rows")
        if rkType(rawLayout.rows) <> "roArray" then return fail
        rows = []
        for each rawRow in rawLayout.rows
            row = hmParseLayoutRow(rawRow)
            if row = invalid then return fail
            rows.Push(row)
        end for
        layout.rows = rows
    end if
    catalog = { version: 1, rows: [] }
    if data.DoesExist("catalog") and rkType(data.catalog) = "roAssociativeArray"
        catalog.version = hmIntOrDef(data.catalog.version, 1)
        if data.catalog.DoesExist("rows")
            if rkType(data.catalog.rows) <> "roArray" then return fail
            for each rawDef in data.catalog.rows
                def = hmParseRowDef(rawDef)
                if def = invalid then return fail
                catalog.rows.Push(def)
            end for
        end if
    end if
    scope = ""
    if data.DoesExist("scope") then scope = hmPrimStr(data.scope)
    return { ok: true, layout: layout, catalog: catalog, scope: scope }
end function

function hmParseRowDef(raw as dynamic) as object
    ' RowDef{id, label, hint = "", styles = all four,
    ' style = "standard", on = true}. id and label have no Kotlin
    ' defaults.
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    id = hmPrimStr(raw.id)
    label = hmPrimStr(raw.label)
    if id = "" or label = "" then return invalid
    styles = ["standard", "large", "wide", "ranked"]
    if raw.DoesExist("styles") and rkType(raw.styles) = "roArray"
        styles = []
        for each s in raw.styles
            styles.Push(hmPrimStr(s))
        end for
    end if
    style = hmPrimStr(raw.style)
    if style = "" then style = "standard"
    return {
        id: id, label: label, hint: hmPrimStr(raw.hint),
        styles: styles, style: style, on: hmBoolOrDef(raw.on, true)
    }
end function

function hmLayoutJson(layout as object) as string
    rowsJson = ""
    for each row in layout.rows
        if rowsJson <> "" then rowsJson = rowsJson + ","
        onJson = "false"
        if row.on then onJson = "true"
        rowsJson = rowsJson + "{""id"":" + vxEscapeJsonString(row.id) + ",""style"":" + vxEscapeJsonString(row.style) + ",""on"":" + onJson + "}"
    end for
    billboardJson = "false"
    if layout.billboard then billboardJson = "true"
    return "{""version"":" + iplIntStr(layout.version) + ",""billboard"":" + billboardJson + ",""rows"":[" + rowsJson + "]}"
end function

function hmBuildLayoutPutBody(layout as object, sharedFlag as boolean, screenId as string) as string
    ' The settled Roku wire mapping (study 5.4): a shared save
    ' publishes under device "*" AND carries from_device = this
    ' screen's id, so the server clears this screen's private row
    ' (home_layout.put's side effect) and the screen stops
    ' shadowing the shared layout it just published. A per-device
    ' save carries only device = the screen id. The "shared" field
    ' Android sends is ignored by the server and is not sent.
    layoutJson = hmLayoutJson(layout)
    if sharedFlag
        return "{""layout"":" + layoutJson + ",""device"":""*""" + ",""from_device"":" + vxEscapeJsonString(screenId) + "}"
    end if
    return "{""layout"":" + layoutJson + ",""device"":" + vxEscapeJsonString(screenId) + "}"
end function

function hmBuildWatchlistPutBody(itemType as string, itemId as string) as string
    ' WatchlistPutRequest with meta = null, serialized explicitly
    ' (the client Json uses encodeDefaults + explicit nulls).
    return "{""item_type"":" + vxEscapeJsonString(itemType) + ",""item_id"":" + vxEscapeJsonString(itemId) + ",""meta"":null}"
end function

function hmCopyLayout(layout as object) as object
    rows = []
    for each row in layout.rows
        rows.Push({ id: row.id, style: row.style, on: row.on })
    end for
    return { version: layout.version, billboard: layout.billboard, rows: rows }
end function

function hmLabelForRowId(id as string) as string
    ' HomeEditorSheet.labelForRowId(): a hardcoded map, NOT the
    ' server catalog, with a prettified-id fallback.
    if id = "continue" then return "Continue Watching"
    if id = "watchlist" then return "Watchlist"
    if id = "top-rated" then return "Top 10 in Your Library"
    if id = "recent-movies" then return "Recently Added Movies"
    if id = "recent-shows" then return "TV Shows"
    if id = "recent-music" then return "Recent Music"
    if id = "youtube" then return "YouTube"
    if id = "podcasts" then return "Podcasts"
    if id = "audiobooks" then return "Audiobooks"
    if id = "favorite-channels" then return "Favorite Channels"
    if left(id, 12) = "genre:movie:" then return mid(id, 13) + " Movies"
    if left(id, 11) = "genre:show:" then return mid(id, 12) + " Shows"
    return hmCapitalizeFirst(replaceDashes(id))
end function

function replaceDashes(s as string) as string
    out = ""
    for i = 1 to len(s)
        c = mid(s, i, 1)
        if c = "-" then c = " "
        out = out + c
    end for
    return out
end function

' What Home's render thread needs from the catalog, small
' enough to cross a field cheaply: the libraries (sidebar), the
' genre lists (layout editor) and the counts (freshness).
function hmCatalogSummary(catalog as dynamic) as object
    out = { libraries: [], movieGenres: [], showGenres: [], movies: 0, shows: 0 }
    if catalog = invalid then return out
    out.libraries = catalog.libraries
    out.movieGenres = hmDistinctSortedGenres(catalog.movies)
    out.showGenres = hmDistinctSortedShowGenres(catalog.shows)
    out.movies = catalog.movies.Count()
    out.shows = catalog.shows.Count()
    return out
end function

function hmDistinctSortedGenres(movies as object) as object
    seen = {}
    out = []
    for each mv in movies
        for each g in mv.genres
            if not seen.DoesExist(g)
                seen[g] = true
                out.Push(g)
            end if
        end for
    end for
    ' Ascending code-point order (Kotlin sorted() on strings).
    for i = 1 to out.Count() - 1
        j = i
        while j > 0 and vxStrCodePointCompare(out[j - 1], out[j]) > 0
            tmp = out[j - 1]
            out[j - 1] = out[j]
            out[j] = tmp
            j = j - 1
        end while
    end for
    return out
end function


' ------------------------------------------------------------ TV home
' RE-BASED Dec 10, 2026 on current Android main (0.8.4, dece11d):
' the TV home is TvSpotlightHome.kt, NOT the phone HomeScreen —
' a focus-driven spotlight stage over shelves. There is no
' billboard, no rotation, no QuickJump strip and no Customize
' footer on TV. Everything below implements the TV shelf builder
' and the current editor (HomeEditorSheet.kt on main).

' ------------------------------------------------------------ actions
' The screen turns these into navigateRequest / playRequest
' fields for the shell. navigate: {kind, destination, id, season,
' episode, highlightTrackId, channelName}. play: {kind, itemType,
' itemId, title, subtitle, artwork, streamUrl, resumeMs,
' durationMs, parentId}. durationMs is ActivePlayable.durationMs
' (PlaybackCoordinator.kt): the item's full length when the
' caller knows it, 0 when it doesn't — data only for now; the
' player milestone is the consumer.

function hmNavAction(destination as string, id as string) as object
    return { kind: "navigate", destination: destination, id: id, season: -1, episode: -1, highlightTrackId: "", channelName: "" }
end function

function hmPlayAction(itemType as string, itemId as string, title as string, subtitle as string, artwork as string, streamUrl as string, resumeMs as longinteger, durationMs as longinteger, parentId as string) as object
    return { kind: "play", itemType: itemType, itemId: itemId, title: title, subtitle: subtitle, artwork: artwork, streamUrl: streamUrl, resumeMs: resumeMs, durationMs: durationMs, parentId: parentId }
end function

' ------------------------------------------------- artwork (TV widths)
' TvSpotlightHome asks artwork at width 500 for posters and 1280
' for backdrops (PlayerArtwork's width parameter).

function hmMoviePosterW(base as string, id as integer, w as integer) as string
    return base + "/api/video/poster/movie/" + iplIntStr(id) + "?w=" + iplIntStr(w)
end function

function hmShowPosterW(base as string, id as integer, w as integer) as string
    return base + "/api/video/poster/show/" + iplIntStr(id) + "?w=" + iplIntStr(w)
end function

function hmMovieBackdropW(base as string, id as integer, w as integer) as string
    return base + "/api/video/backdrop/movie/" + iplIntStr(id) + "?w=" + iplIntStr(w)
end function

function hmShowBackdropW(base as string, id as integer, w as integer) as string
    return base + "/api/video/backdrop/show/" + iplIntStr(id) + "?w=" + iplIntStr(w)
end function

function hmSeasonPosterW(base as string, id as integer, w as integer) as string
    return base + "/api/video/poster/season/" + iplIntStr(id) + "?w=" + iplIntStr(w)
end function

function hmEpisodeStillW(base as string, id as integer, w as integer) as string
    return base + "/api/video/poster/episode/" + iplIntStr(id) + "?w=" + iplIntStr(w)
end function

' ------------------------------------------------------------ formatters
' TvSpotlightHome's formatRuntime / formatPrettyDate /
' formatViewCount.

function hmFormatRuntime(seconds as integer) as string
    if seconds <= 60 then return ""
    mins = seconds \ 60
    h = mins \ 60
    mv = mins mod 60
    if h > 0 then return iplIntStr(h) + "h " + iplIntStr(mv) + "m"
    return iplIntStr(mv) + "m"
end function

function hmFormatPrettyDate(raw as string) as string
    if len(raw) < 10 then return ""
    d = left(raw, 10)
    if mid(d, 5, 1) <> "-" or mid(d, 8, 1) <> "-" then return ""
    y = mid(d, 1, 4)
    moText = mid(d, 6, 2)
    dayText = mid(d, 9, 2)
    if not hmIsIntText(y) or not hmIsIntText(moText) or not hmIsIntText(dayText) then return ""
    mo = val(moText)
    months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    if mo < 1 or mo > 12 then return ""
    return months[mo - 1] + " " + iplIntStr(val(dayText)) + ", " + y
end function

function hmFormatViewCount(views as float) as string
    if views <= 0 then return ""
    if views >= 1000000.0 then return hmFormatRating1(views / 1000000.0) + "M views"
    if views >= 1000.0 then return hmFormatRating1(views / 1000.0) + "K views"
    return iplIntStr(int(views)) + " views"
end function

' ------------------------------------------------------------ new feeds
' Studio collections (GET /api/player/collections, envelope
' {collections: [...]}) and Discover playlists
' (GET /api/player/discover-playlists, {sections: [{label,
' playlists: [...]}]} or a flat {playlists: [...]}).

function hmParseCollections(data as dynamic) as object
    out = []
    list = invalid
    if data <> invalid and rkType(data) = "roAssociativeArray"
        if data.DoesExist("collections") and rkType(data.collections) = "roArray" then list = data.collections
    else if data <> invalid and rkType(data) = "roArray"
        list = data
    end if
    if list = invalid then return out
    for each el in list
        if rkType(el) = "roAssociativeArray"
            cid = hmIntOrInvalid(el.id)
            name = hmPrimStr(el.name)
            if cid <> invalid and name <> ""
                members = []
                if el.DoesExist("members") and rkType(el.members) = "roArray"
                    for each mid_ in el.members
                        mv = hmIntOrInvalid(mid_)
                        if mv <> invalid then members.Push(mv)
                    end for
                end if
                posters = []
                if el.DoesExist("member_posters") and rkType(el.member_posters) = "roArray"
                    for each p in el.member_posters
                        ps = hmPrimStr(p)
                        if ps <> "" then posters.Push(ps)
                    end for
                end if
                mediaType = hmPrimStr(el.media_type)
                if mediaType = "" then mediaType = "movie"
                out.Push({
                    id: cid, idStr: hmIdStr(cid), name: name,
                    mediaType: mediaType, summary: hmPrimStr(el.summary),
                    poster: hmPrimStr(el.poster), memberPosters: posters,
                    pinned: hmBoolStrict(el.pinned), members: members,
                    home: hmBoolStrict(el.home),
                    group: hmPrimStr(el.group), homeTitle: hmPrimStr(el.home_title)
                })
            end if
        end if
    end for
    return out
end function

function hmParseDiscoverItem(el as dynamic, sectionLabel as string) as object
    if el = invalid or rkType(el) <> "roAssociativeArray" then return invalid
    key = hmPrimStr(el.key)
    if key = "" then return invalid
    title = hmPrimStr(el.name)
    if title = "" then title = hmPrimStr(el.title)
    if title = "" then return invalid
    subtitle = hmPrimStr(el.blurb)
    if subtitle = "" then subtitle = hmPrimStr(el.subtitle)
    tiles = []
    if el.DoesExist("cover_tiles") and rkType(el.cover_tiles) = "roArray"
        for each t in el.cover_tiles
            ts = hmPrimStr(t)
            if ts <> "" and ts <> "null" then tiles.Push(ts)
        end for
    end if
    cover = hmPrimStr(el.cover_url)
    if cover = "" and tiles.Count() > 0 then cover = tiles[0]
    return {
        key: key, title: title, subtitle: subtitle,
        trackCount: hmIntOrDef(el.track_count, 0),
        coverUrl: cover, coverTiles: tiles, sectionLabel: sectionLabel
    }
end function

function hmParseDiscoverPlaylists(data as dynamic) as object
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if data.DoesExist("sections") and rkType(data.sections) = "roArray"
        for each sec in data.sections
            if rkType(sec) = "roAssociativeArray"
                secLabel = hmPrimStr(sec.label)
                if sec.DoesExist("playlists") and rkType(sec.playlists) = "roArray"
                    for each p in sec.playlists
                        item = hmParseDiscoverItem(p, secLabel)
                        if item <> invalid then out.Push(item)
                    end for
                end if
            end if
        end for
    else if data.DoesExist("playlists") and rkType(data.playlists) = "roArray"
        for each p in data.playlists
            item = hmParseDiscoverItem(p, "")
            if item <> invalid then out.Push(item)
        end for
    end if
    return out
end function

' ------------------------------------------------------------ libraries
' HomeLibraries.kt: rows lib-recent:<id> / lib-continue:<id> and
' home-memories draw from one of the catalog's libraries.

function hmLibParse(id as string) as object
    if id = "home-memories" then return { kind: "memories", libraryId: 0 }
    kind = ""
    numPart = ""
    if left(id, 11) = "lib-recent:"
        kind = "recent"
        numPart = mid(id, 12)
    else if left(id, 13) = "lib-continue:"
        kind = "continue"
        numPart = mid(id, 14)
    else
        return invalid
    end if
    if numPart = "" or len(numPart) > 9 then return invalid
    if not hmIsIntText(numPart) then return invalid
    return { kind: kind, libraryId: val(numPart) }
end function

function hmCollectionRowParse(id as string) as integer
    if left(id, 11) <> "collection:" then return 0
    numPart = mid(id, 12)
    if numPart = "" or len(numPart) > 9 then return 0
    if not hmIsIntText(numPart) then return 0
    return val(numPart)
end function

function hmLibraryById(libraries as object, libraryId as integer) as object
    for each lib in libraries
        if lib.id = libraryId then return lib
    end for
    return invalid
end function

' the movie/show library a library row draws from; invalid when
' this profile can't see it (hidden or removed)
function hmLibForRow(parsed as object, libraries as object) as object
    if parsed = invalid then return invalid
    if parsed.kind = "memories" then return invalid
    lib = hmLibraryById(libraries, parsed.libraryId)
    if lib = invalid then return invalid
    if lib.kind <> "movie" and lib.kind <> "show" then return invalid
    return lib
end function

function hmHasHomeLibrary(libraries as object) as boolean
    for each lib in libraries
        if lib.kind = "home" then return true
    end for
    return false
end function

function hmLibVisible(id as string, libraries as object) as boolean
    parsed = hmLibParse(id)
    if parsed = invalid then return true
    if parsed.kind = "memories" then return hmHasHomeLibrary(libraries)
    return hmLibForRow(parsed, libraries) <> invalid
end function

function hmLibTitle(id as string, libraries as object) as string
    parsed = hmLibParse(id)
    if parsed = invalid then return ""
    if parsed.kind = "memories"
        if hmHasHomeLibrary(libraries) then return "On this day"
        return ""
    end if
    lib = hmLibForRow(parsed, libraries)
    if lib = invalid then return ""
    if parsed.kind = "recent" then return "Recently added in " + lib.name
    return "Continue in " + lib.name
end function

function hmLibHint(id as string, libraries as object) as string
    parsed = hmLibParse(id)
    if parsed = invalid then return ""
    if parsed.kind = "memories" then return "Home videos filmed on this day in years past"
    lib = hmLibForRow(parsed, libraries)
    if lib = invalid then return ""
    if parsed.kind = "recent" then return "The newest in " + lib.name + " first"
    return "What you started in " + lib.name
end function

function hmLibStyles(id as string) as object
    parsed = hmLibParse(id)
    if parsed = invalid then return []
    if parsed.kind = "recent" then return ["standard", "large", "wide", "ranked"]
    return ["wide", "large"]
end function

function hmLibDefaultStyle(id as string) as string
    parsed = hmLibParse(id)
    if parsed <> invalid and parsed.kind = "recent" then return "standard"
    return "wide"
end function

' every library row this profile could have, for the editor
function hmLibOffered(libraries as object) as object
    out = []
    if hmHasHomeLibrary(libraries) then out.Push("home-memories")
    for each lib in libraries
        if lib.kind = "movie" or lib.kind = "show"
            out.Push("lib-recent:" + lib.idStr)
            out.Push("lib-continue:" + lib.idStr)
        end if
    end for
    return out
end function

function hmMainLibraryId(kind as string, libraries as object) as integer
    for each lib in libraries
        if lib.kind = kind and lib.isMain then return lib.id
    end for
    return 0
end function

' the library a title counts as in: its own, else the main one
function hmLibraryOf(libraryId as integer, kind as string, libraries as object) as integer
    if libraryId <> 0 then return libraryId
    return hmMainLibraryId(kind, libraries)
end function

function hmLibRecentMovies(libraryId as integer, movies as object, libraries as object) as object
    out = []
    for each mv in movies
        if hmLibraryOf(mv.libraryId, "movie", libraries) = libraryId then out.Push(mv)
    end for
    return hmSortAddedDesc(out)
end function

function hmLibRecentShows(libraryId as integer, shows as object, libraries as object) as object
    out = []
    for each s in shows
        if hmLibraryOf(s.libraryId, "show", libraries) = libraryId then out.Push(s)
    end for
    return hmSortAddedDesc(out)
end function

' the continue items whose title is in this library: a movie by
' its id, an episode by its show, a show by its id
function hmLibContinueItems(lib as object, items as object, movies as object, shows as object, libraries as object) as object
    mine = {}
    if lib.kind = "movie"
        for each mv in movies
            if hmLibraryOf(mv.libraryId, "movie", libraries) = lib.id then mine[mv.idStr] = true
        end for
    else
        for each s in shows
            if hmLibraryOf(s.libraryId, "show", libraries) = lib.id then mine[s.idStr] = true
        end for
    end if
    out = []
    for each item in items
        if lib.kind = "movie"
            if item.itemType = "movie" and mine.DoesExist(item.itemId) then out.Push(item)
        else
            if item.itemType = "show" and mine.DoesExist(item.itemId)
                out.Push(item)
            else if item.itemType = "episode" and item.meta <> invalid and mine.DoesExist(item.meta.parentId)
                out.Push(item)
            end if
        end if
    end for
    return out
end function

' ------------------------------------------------------------ title copies
' TitleCopies.kt: one card per title across libraries on the
' catalog-wide rows. Two rows are the same title by tmdb id, else
' by title + year. A card opens the copy in the main library (else
' the first non-4K copy, else the first), and carries a 4K badge
' when another copy is 4K. A library is 4K when the server says
' (uhd), or an older one's name says so.

function hmIs4kLibrary(lib as object) as boolean
    if lib.kind = "home" then return false
    if lib.uhd = 1 then return true
    if lib.uhd = 0 then return false
    ' name match: a 4k / 2160 / 2160p / uhd token bounded by
    ' non-alphanumerics (the FOUR_K regex, hand-rolled)
    name = lcase(lib.name)
    tokens = ["4k", "2160p", "2160", "uhd"]
    for each tok in tokens
        scanPos = 1
        while scanPos <= len(name)
            at = instr(scanPos, name, tok)
            if at = 0 then exit while
            beforeOk = true
            if at > 1
                c = mid(name, at - 1, 1)
                if (c >= "a" and c <= "z") or (c >= "0" and c <= "9") then beforeOk = false
            end if
            afterOk = true
            endAt = at + len(tok)
            if endAt <= len(name)
                c2 = mid(name, endAt, 1)
                if (c2 >= "a" and c2 <= "z") or (c2 >= "0" and c2 <= "9") then afterOk = false
            end if
            if beforeOk and afterOk then return true
            scanPos = at + 1
        end while
    end for
    return false
end function

function hmTitleKey(tmdbId as integer, title as string, year as integer) as string
    if tmdbId > 0 then return "t:" + iplIntStr(tmdbId)
    if year > 0 then return "n:" + lcase(hmTrim(title)) + "|" + iplIntStr(year)
    return ""
end function

function hmCopiesGroup(items as object, kind as string, libraries as object, fourK as object) as object
    mainId = hmMainLibraryId(kind, libraries)
    groups = {}
    order = []
    for each it in items
        key = hmTitleKey(it.tmdbId, it.title, it.year)
        if key <> ""
            if not groups.DoesExist(key)
                groups[key] = []
                order.Push(key)
            end if
            groups[key].Push(it)
        end if
    end for
    mainOf = {}
    with4k = {}
    byId = {}
    for each it in items
        byId[it.idStr] = it
    end for
    for each key in order
        copiesList = groups[key]
        if copiesList.Count() >= 2
            ' TitleCopies.group (HomeLibraries.kt): the pick is
            ' the first copy in the MAIN library (libraryOf, with
            ' its fallback), else the first NON-4K copy, else the
            ' first copy. is4k reads the copy's RAW libraryId —
            ' no libraryOf fallback — and the group earns its 4K
            ' mark only when a copy OTHER than the pick is 4K.
            pickIdx = -1
            for i = 0 to copiesList.Count() - 1
                if mainId <> 0 and hmLibraryOf(copiesList[i].libraryId, kind, libraries) = mainId
                    pickIdx = i
                    exit for
                end if
            end for
            if pickIdx < 0
                for i = 0 to copiesList.Count() - 1
                    if not fourK.DoesExist(iplIntStr(copiesList[i].libraryId))
                        pickIdx = i
                        exit for
                    end if
                end for
            end if
            if pickIdx < 0 then pickIdx = 0
            pick = copiesList[pickIdx]
            for i = 0 to copiesList.Count() - 1
                mainOf[copiesList[i].idStr] = pick.id
                if i <> pickIdx and fourK.DoesExist(iplIntStr(copiesList[i].libraryId)) then with4k[pick.idStr] = true
            end for
        end if
    end for
    return { mainOf: mainOf, with4k: with4k, byId: byId }
end function

function hmBuildCopies(catalog as object) as object
    fourK = {}
    for each lib in catalog.libraries
        if hmIs4kLibrary(lib) then fourK[lib.idStr] = true
    end for
    mg = hmCopiesGroup(catalog.movies, "movie", catalog.libraries, fourK)
    sg = hmCopiesGroup(catalog.shows, "show", catalog.libraries, fourK)
    ' Episode id -> owning show, and title -> show, built
    ' ONCE here. hmTvContinueCard used to find an episode's
    ' show by scanning every show and every episode array
    ' per card (converting each episode id to text as it
    ' went); on a real library that blew the Roku
    ' component-thread watchdog while the home shelves
    ' built (device execution timeout &h23, Dec 11 2026).
    ' First show in catalog order wins an episode id,
    ' matching the old scan; the title map keeps the old
    ' per-card build's last-wins assignment.
    byEpisode = {}
    byTitle = {}
    for each s in catalog.shows
        for each arr in s.episodes
            if arr.Count() > 0
                epKey = hmPrimStr(arr[0])
                if epKey <> "" and not byEpisode.DoesExist(epKey) then byEpisode[epKey] = s
            end if
        end for
        byTitle[lcase(hmTrim(s.title))] = s
    end for
    return {
        movieMain: mg.mainOf, showMain: sg.mainOf,
        movie4k: mg.with4k, show4k: sg.with4k,
        moviesById: mg.byId, showsById: sg.byId,
        showsByEpisodeId: byEpisode, showsByTitle: byTitle
    }
end function

function hmCopiesMainId(mainOf as object, idStr as string, id as integer) as integer
    if mainOf.DoesExist(idStr) then return mainOf[idStr]
    return id
end function

function hmCopiesMovies(copies as object, list as object) as object
    if copies.movieMain.Count() = 0 then return list
    seen = {}
    out = []
    for each mv in list
        mainId = hmCopiesMainId(copies.movieMain, mv.idStr, mv.id)
        mainStr = iplIntStr(mainId)
        if not seen.DoesExist(mainStr)
            seen[mainStr] = true
            if copies.moviesById.DoesExist(mainStr) then out.Push(copies.moviesById[mainStr]) else out.Push(mv)
        end if
    end for
    return out
end function

function hmCopiesShows(copies as object, list as object) as object
    if copies.showMain.Count() = 0 then return list
    seen = {}
    out = []
    for each s in list
        mainId = hmCopiesMainId(copies.showMain, s.idStr, s.id)
        mainStr = iplIntStr(mainId)
        if not seen.DoesExist(mainStr)
            seen[mainStr] = true
            if copies.showsById.DoesExist(mainStr) then out.Push(copies.showsById[mainStr]) else out.Push(s)
        end if
    end for
    return out
end function

function hmMovieHas4k(copies as object, id as integer, idStr as string) as boolean
    mainId = hmCopiesMainId(copies.movieMain, idStr, id)
    return copies.movie4k.DoesExist(iplIntStr(mainId))
end function

function hmShowHas4k(copies as object, id as integer, idStr as string) as boolean
    mainId = hmCopiesMainId(copies.showMain, idStr, id)
    return copies.show4k.DoesExist(iplIntStr(mainId))
end function

' ------------------------------------------------------------ TV cards
' TvSpotlightCard equivalents. progress is a float fraction,
' -1 = no bar. badge "" = none. detailKind/detailId/tmdbId feed
' the spotlight stage's enrichment (logos, overview, cast).

' a card on a wide shelf: the tile draws posterUrl, so it takes the
' landscape picture the server picked (#2819). nothing wide: the
' poster, shown whole (fitWhole). an older server sent neither:
' the card's own backdrop stands in
sub hmWideArt(base as string, card as object, landscape as string, posterPick as string, picks as boolean)
    if picks and landscape <> ""
        card.posterUrl = hmResolveArtwork(base, landscape)
    else if picks and posterPick <> ""
        card.posterUrl = hmResolveArtwork(base, posterPick)
        card.fitWhole = true
    else if card.backdropUrl <> ""
        card.posterUrl = card.backdropUrl
    end if
end sub

function hmSpotCard() as object
    return {
        key: "", title: "", subtitle: "", chips: [],
        ratingText: "", contentRating: "", overview: "",
        posterUrl: "", backdropUrl: "", progress: -1.0,
        badge: "", watched: false, form: "poster", rank: 0,
        detailKind: "", detailId: 0, tmdbId: 0,
        previewEpisodeId: 0, previewYoutubeId: "",
        captionShow: "", captionTitle: "", fitWhole: false,
        action: { kind: "none" }
    }
end function

function hmRatingText(rating as float) as string
    if rating <= 0 then return ""
    return "★ " + hmFormatRating1(rating)
end function

function hmMovieSpotCard(base as string, copies as object, watched as object, prefix as string, mv as object, progress as float, badge as string) as object
    card = hmSpotCard()
    card.key = prefix + "-movie-" + mv.idStr
    card.title = mv.title
    card.subtitle = mv.studio
    chips = []
    if mv.year > 0 then chips.Push(iplIntStr(mv.year))
    if mv.runtimeSeconds > 0
        rt = hmFormatRuntime(mv.runtimeSeconds)
        if rt <> "" then chips.Push(rt)
    end if
    if mv.genres.Count() > 0 then chips.Push(hmJoinParts(hmTake(mv.genres, 3), ", "))
    card.chips = chips
    card.ratingText = hmRatingText(mv.rating)
    card.contentRating = mv.contentRating
    card.posterUrl = hmMoviePosterW(base, mv.id, 500)
    if mv.hasBackdrop then card.backdropUrl = hmMovieBackdropW(base, mv.id, 1280) else card.backdropUrl = hmMoviePosterW(base, mv.id, 780)
    card.progress = progress
    card.badge = badge
    ' a part-watched card shows its bar instead of the check
    card.watched = (progress < 0) and (mv.progress < 0) and watched.movie.DoesExist(mv.idStr)
    card.detailKind = "movie"
    card.detailId = mv.id
    card.tmdbId = mv.tmdbId
    card.action = hmNavAction("MovieDetail", mv.idStr)
    return card
end function

function hmShowSpotCard(base as string, prefix as string, s as object, subtitleOverride as string, progress as float, badge as string) as object
    card = hmSpotCard()
    card.key = prefix + "-show-" + s.idStr
    card.title = s.title
    if subtitleOverride <> "" then card.subtitle = subtitleOverride else card.subtitle = s.network
    chips = []
    if s.year > 0 then chips.Push(iplIntStr(s.year))
    if s.episodeCount > 0 then chips.Push(iplIntStr(s.episodeCount) + " eps")
    if s.genres.Count() > 0 then chips.Push(hmJoinParts(hmTake(s.genres, 2), ", "))
    card.chips = chips
    card.ratingText = hmRatingText(s.rating)
    card.contentRating = s.contentRating
    card.posterUrl = hmShowPosterW(base, s.id, 500)
    if s.hasBackdrop then card.backdropUrl = hmShowBackdropW(base, s.id, 1280) else card.backdropUrl = hmShowPosterW(base, s.id, 780)
    card.progress = progress
    card.badge = badge
    card.detailKind = "show"
    card.detailId = s.id
    card.tmdbId = s.tmdbId
    card.action = hmNavAction("ShowDetail", s.idStr)
    return card
end function

' the chips a YouTube card carries (continue row and youtube row
' build the same list)
function hmYtChips(publishedAt as string, addedAt as string, durationSeconds as integer, viewCount as float, quality as string) as object
    chips = []
    dateRaw = publishedAt
    if dateRaw = "" then dateRaw = addedAt
    d = hmFormatPrettyDate(dateRaw)
    if d <> "" then chips.Push(d)
    if durationSeconds > 0
        rt = hmFormatRuntime(durationSeconds)
        if rt <> "" then chips.Push(rt)
    end if
    vc = hmFormatViewCount(viewCount)
    if vc <> "" then chips.Push(vc)
    if quality <> "" then chips.Push(quality)
    chips.Push("YouTube")
    return chips
end function

' the first candidate (in order) whose trimmed lowercase form is
' a key of indexByTitle; "" when none matches
function hmMatchTitleKey(candidates as object, indexByTitle as object) as string
    for each cand in candidates
        k = lcase(hmTrim(cand))
        if k <> "" and indexByTitle.DoesExist(k) then return k
    end for
    return ""
end function

' ------------------------------------------------- continue watching
' TvSpotlightHome.continueCard: only movie / episode / youtube /
' home items become cards on TV; anything else (track, audiobook,
' podcast, show) returns invalid and the row drops it.

' the card knows what it stands for, so `*` can take it off
' the row. a friend's has no menu: it's their place, not
' one here
function hmHeld(card as object, item as object) as object
    if item.DoesExist("friend") and item.friend <> invalid then return card
    card.cont = { itemType: item.itemType, itemId: item.itemId }
    return card
end function

' `*` on a continue watching card (the sheet's spec, see
' MusicSheet.xml), or invalid for any other card
function hmContinueSpec(card as dynamic) as dynamic
    if card = invalid or not card.DoesExist("cont") or card.cont = invalid then return invalid
    rows = [
        { id: "cwdrop", label: "Remove from Continue Watching", detail: "", icon: "delete_outline" },
        { id: "cwwatched", label: "Mark watched", detail: "", icon: "check_circle" }
    ]
    return { kind: "continue", id: card.key, title: card.title, subtitle: card.subtitle, rows: rows, adding: false, cont: card.cont }
end function

' dismiss: it stays off the row when the media server still
' has a place for it
function hmContinueDropPath(cont as object) as string
    return "/api/player/progress?item_type=" + hmUrlEncode(cont.itemType) + "&item_id=" + hmUrlEncode(cont.itemId) + "&dismiss=1"
end function

' the rows and the server's list without this title.
' standKey: the card the remote goes to when it stood on
' onKey: the one after it, or the one before the last
function hmDropContinue(shelves as object, items as object, cont as object, onKey as string) as object
    kept = []
    for each item in items
        if item.itemType <> cont.itemType or item.itemId <> cont.itemId then kept.Push(item)
    end for
    out = []
    standKey = ""
    for each shelf in shelves
        cards = []
        stood = -1
        for each card in shelf.cards
            gone = false
            if card.DoesExist("cont") and card.cont <> invalid then gone = (card.cont.itemType = cont.itemType and card.cont.itemId = cont.itemId)
            if not gone
                cards.Push(card)
            else if card.key = onKey
                stood = cards.Count()
            end if
        end for
        if stood >= 0 and cards.Count() > 0
            if stood >= cards.Count() then stood = cards.Count() - 1
            standKey = cards[stood].key
        end if
        if cards.Count() < shelf.cards.Count() then shelf.cards = cards
        if cards.Count() > 0 then out.Push(shelf)
    end for
    return { shelves: out, items: kept, standKey: standKey }
end function

function hmTvContinueCard(base as string, catalog as object, copies as object, item as object, prefix as string) as object
    frac = hmProgressFraction(item.positionSeconds, item.durationSeconds)
    if frac <= 0.01 then frac = -1.0
    if item.DoesExist("friend") and item.friend <> invalid then return hmFriendContinueCard(base, item, prefix, frac)
    meta = item.meta
    metaTitle = ""
    metaSubtitle = ""
    metaParentId = ""
    metaParentTitle = ""
    metaArtwork = ""
    metaBackdrop = ""
    if meta <> invalid
        metaTitle = meta.title
        metaSubtitle = meta.subtitle
        metaParentId = meta.parentId
        metaParentTitle = meta.parentTitle
        metaArtwork = meta.artwork
        metaBackdrop = meta.backdrop
    end if

    if item.itemType = "movie"
        idInt = 0
        if hmIsIntText(item.itemId) then idInt = val(item.itemId)
        mv = invalid
        if idInt <> 0 and copies.moviesById.DoesExist(item.itemId) then mv = copies.moviesById[item.itemId]
        if mv <> invalid
            return hmMovieSpotCard(base, copies, catalog.watched, prefix, mv, frac, "")
        end if
        card = hmSpotCard()
        card.key = prefix + "-m-" + item.itemId
        if metaTitle <> "" then card.title = metaTitle else card.title = "Movie"
        card.subtitle = metaSubtitle
        card.posterUrl = hmArtworkForItem(base, "movie", item.itemId, false, "")
        card.backdropUrl = hmArtworkForItem(base, "movie", item.itemId, true, "")
        card.progress = frac
        if idInt <> 0 then card.action = hmNavAction("MovieDetail", item.itemId)
        return card
    end if

    if item.itemType = "episode"
        epId = 0
        if hmIsIntText(item.itemId) then epId = val(item.itemId)
        recentEp = invalid
        show = invalid
        parentId = 0
        if metaParentId <> "" and hmIsIntText(metaParentId) then parentId = val(metaParentId)
        for each ep in catalog.recentEpisodes
            if ep.id = epId and epId <> 0 then recentEp = ep
        end for
        if parentId = 0 and recentEp <> invalid then parentId = recentEp.showId
        if parentId <> 0 and copies.showsById.DoesExist(iplIntStr(parentId)) then show = copies.showsById[iplIntStr(parentId)]
        if show = invalid and epId <> 0
            ' the show whose episode list contains this
            ' episode, via the map hmBuildCopies built once
            if copies.showsByEpisodeId.DoesExist(item.itemId) then show = copies.showsByEpisodeId[item.itemId]
        end if
        if show = invalid
            byTitle = copies.showsByTitle
            cands = []
            if metaParentTitle <> "" then cands.Push(metaParentTitle)
            if metaSubtitle <> "" then cands.Push(hmSplitFirst(metaSubtitle))
            if metaTitle <> "" then cands.Push(hmSplitFirst(metaTitle))
            hitKey = hmMatchTitleKey(cands, byTitle)
            if hitKey <> "" then show = byTitle[hitKey]
        end if
        showId = parentId
        if show <> invalid then showId = show.id
        ' the episode line: meta subtitle, plus the meta title when
        ' it isn't the show's own name
        epLineParts = []
        if metaSubtitle <> "" then epLineParts.Push(metaSubtitle)
        if metaTitle <> "" and (show = invalid or metaTitle <> show.title) then epLineParts.Push(metaTitle)
        epLine = hmJoinParts(epLineParts, " · ")
        ' the season poster stands for the episode when there is one
        poster = ""
        if recentEp <> invalid and recentEp.hasSeasonPoster and recentEp.seasonId <> 0
            poster = hmSeasonPosterW(base, recentEp.seasonId, 500)
        else if showId <> 0
            poster = hmShowPosterW(base, showId, 500)
        else
            rawArt = metaArtwork
            if rkElsewhere(rawArt) then rawArt = ""
            if rawArt <> "" then poster = hmResolveArtwork(base, rawArt)
            if poster = "" then poster = hmArtworkForItem(base, "episode", item.itemId, false, metaParentId)
        end if
        if show <> invalid
            epSub = epLine
            if epSub = "" then epSub = metaSubtitle
            card = hmShowSpotCard(base, prefix + "-ep-" + item.itemId, show, epSub, frac, "")
            card.posterUrl = poster
            ' the hero previews this episode, not its show (herologic.brs)
            card.previewEpisodeId = epId
            if epId <> 0
                act = hmNavAction("EpisodeDetail", show.idStr)
                act.episode = epId
                card.action = act
            end if
            return card
        end if
        card = hmSpotCard()
        card.key = prefix + "-ep-" + item.itemId
        t = metaParentTitle
        if t = "" then t = hmSplitFirst(metaSubtitle)
        if t = "" then t = metaTitle
        if t = "" then t = "Episode"
        card.title = t
        if epLine <> "" then card.subtitle = epLine else card.subtitle = metaSubtitle
        card.posterUrl = poster
        card.previewEpisodeId = epId
        if showId <> 0
            card.backdropUrl = hmShowBackdropW(base, showId, 1280)
        else
            rawBd = metaBackdrop
            if rkElsewhere(rawBd) then rawBd = ""
            if rawBd <> "" then card.backdropUrl = hmResolveArtwork(base, rawBd)
            if card.backdropUrl = "" then card.backdropUrl = hmArtworkForItem(base, "episode", item.itemId, true, metaParentId)
        end if
        card.progress = frac
        if showId <> 0 and epId <> 0
            act = hmNavAction("EpisodeDetail", iplIntStr(showId))
            act.episode = epId
            card.action = act
        else if showId <> 0
            card.action = hmNavAction("ShowDetail", iplIntStr(showId))
        else
            resumeMs = 0&
            if item.positionSeconds > 0 then resumeMs = int(item.positionSeconds * 1000) * 1&
            ' ActivePlayable.durationMs for the episode fallback:
            ' ((item.durationSeconds ?: 0.0) * 1000).toLong()
            durMs = 0&
            if item.durationSeconds >= 0 then durMs = int(item.durationSeconds * 1000) * 1&
            card.action = hmPlayAction("episode", item.itemId, card.title, metaSubtitle, poster, hmStreamUrl(base, "episode", item.itemId), resumeMs, durMs, metaParentId)
        end if
        return card
    end if

    if item.itemType = "youtube"
        yt = invalid
        avatarByChannel = {}
        for each v in catalog.youtube
            if v.id = item.itemId or v.youtubeId = item.itemId then yt = v
            chKey = lcase(hmTrim(v.channelTitle))
            if chKey <> "" and v.channelAvatar <> "" and not avatarByChannel.DoesExist(chKey)
                avatarByChannel[chKey] = v.channelAvatar
            end if
        end for
        channelName = metaSubtitle
        ytChannelId = ""
        ytThumb = ""
        ytAvatar = ""
        ytSeasonPoster = ""
        ytPublished = ""
        ytAdded = ""
        ytDuration = -1
        ytViews = -1.0
        ytQuality = ""
        ytTitle = ""
        if yt <> invalid
            if yt.channelTitle <> "" then channelName = yt.channelTitle
            ytChannelId = yt.channelId
            ytThumb = yt.thumbnailUrl
            ytAvatar = yt.channelAvatar
            ytSeasonPoster = yt.seasonPoster
            ytPublished = yt.publishedAt
            ytAdded = yt.addedAt
            ytDuration = yt.durationSeconds
            ytViews = yt.viewCount
            ytQuality = yt.quality
            ytTitle = yt.title
        end if
        if ytThumb = "" then ytThumb = metaBackdrop
        if ytThumb = "" then ytThumb = metaArtwork
        videoThumb = hmResolveArtwork(base, ytThumb)
        if videoThumb = "" then videoThumb = hmArtworkForItem(base, "youtube", item.itemId, true, "")
        ' the channel's own picture stands for the video, the way a
        ' show's poster stands for its episode
        coverRaw = ytAvatar
        if coverRaw = "" and channelName <> ""
            chKey = lcase(hmTrim(channelName))
            if avatarByChannel.DoesExist(chKey) then coverRaw = avatarByChannel[chKey]
        end if
        if coverRaw = "" then coverRaw = ytSeasonPoster
        channelCover = hmResolveArtwork(base, coverRaw)
        if channelCover = "" then channelCover = videoThumb
        durForChips = ytDuration
        if durForChips <= 0 and item.durationSeconds > 0 then durForChips = int(item.durationSeconds)
        card = hmSpotCard()
        card.key = prefix + "-yt-" + item.itemId
        if metaTitle <> "" then card.title = metaTitle else if ytTitle <> "" then card.title = ytTitle else card.title = "YouTube Video"
        if channelName <> "" then card.subtitle = channelName else card.subtitle = "YouTube"
        card.captionShow = card.subtitle
        card.captionTitle = card.title
        card.chips = hmYtChips(ytPublished, ytAdded, durForChips, ytViews, ytQuality)
        card.posterUrl = channelCover
        card.backdropUrl = videoThumb
        card.progress = frac
        card.previewYoutubeId = item.itemId
        channel = ytChannelId
        if channel = "" then channel = metaParentId
        if channel <> ""
            act = hmNavAction("YouTubeChannel", channel)
            act.highlightTrackId = item.itemId
            act.channelName = card.subtitle
            card.action = act
        else
            resumeMs = 0&
            if item.positionSeconds > 0 then resumeMs = int(item.positionSeconds * 1000) * 1&
            ' ActivePlayable.durationMs for the YouTube fallback:
            ' ((item.durationSeconds ?: the catalog video's
            ' durationSeconds ?: 0.0) * 1000).toLong()
            durMs = 0&
            if item.durationSeconds >= 0
                durMs = int(item.durationSeconds * 1000) * 1&
            else if ytDuration > 0
                durMs = ytDuration * 1000&
            end if
            card.action = hmPlayAction("youtube", item.itemId, card.title, card.subtitle, channelCover, hmStreamUrl(base, "youtube", item.itemId), resumeMs, durMs, channel)
        end if
        return card
    end if

    if item.itemType = "home"
        art = hmResolveArtwork(base, metaBackdrop)
        if art = "" then art = hmResolveArtwork(base, metaArtwork)
        if art = "" then art = hmArtworkForItem(base, "home", item.itemId, false, "")
        card = hmSpotCard()
        card.key = prefix + "-home-" + item.itemId
        if metaTitle <> "" then card.title = metaTitle else card.title = "Home video"
        if metaSubtitle <> "" then card.subtitle = metaSubtitle else card.subtitle = "Home video"
        card.posterUrl = art
        card.backdropUrl = art
        card.progress = frac
        resumeMs = 0&
        if not item.finished and item.positionSeconds > 0 then resumeMs = int(item.positionSeconds * 1000) * 1&
        ' the home-video fallback sets no durationMs in Android
        ' (ActivePlayable's default 0 stands)
        card.action = hmPlayAction("home", item.itemId, card.title, metaSubtitle, art, hmStreamUrl(base, "home", item.itemId), resumeMs, 0&, "")
        return card
    end if

    return invalid
end function

' the part before the first "•", then before the first "·"
' (Kotlin's substringBefore("•").substringBefore("·") chain in
' TvSpotlightHome: UNSPACED separators, applied in that order,
' no trim here — callers that trim do it themselves)
function hmSplitFirst(s as string) as string
    p = instr(1, s, "•")
    if p > 0 then s = left(s, p - 1)
    p = instr(1, s, "·")
    if p > 0 then s = left(s, p - 1)
    return s
end function

' ------------------------------------------------- new episodes groups
' RecentEpisodeGroups.kt: one card a show, in the server's order,
' at most 50 groups. A group's count is the larger of its episode
' count and the NEWEST episode's new_in_show (Group.count =
' maxOf(episodes.size, newest.newInShow ?: 0)) — not the largest
' new_in_show anywhere in the group.

function hmGroupRecentEpisodes(recent as object) as object
    groups = []
    byShow = {}
    for each ep in recent
        key = iplIntStr(ep.showId)
        if not byShow.DoesExist(key)
            g = { episodes: [], newest: ep, count: 0, earliest: ep }
            byShow[key] = g
            groups.Push(g)
        end if
        g = byShow[key]
        g.episodes.Push(ep)
        e = g.earliest
        if ep.seasonNumber < e.seasonNumber or (ep.seasonNumber = e.seasonNumber and ep.episodeNumber < e.episodeNumber)
            g.earliest = ep
        end if
    end for
    for each g in groups
        g.count = g.episodes.Count()
        if g.newest.newInShow > g.count then g.count = g.newest.newInShow
    end for
    return hmTake(groups, 50)
end function

function hmNewEpisodeCard(base as string, copies as object, watched as object, g as object) as object
    ep = g.newest
    more = g.count
    show = invalid
    if copies.showsById.DoesExist(iplIntStr(ep.showId)) then show = copies.showsById[iplIntStr(ep.showId)]
    card = hmSpotCard()
    card.key = "ep-" + ep.idStr
    if ep.showTitle <> "" then card.title = ep.showTitle else if show <> invalid then card.title = show.title else card.title = "Episode"
    se = "S" + iplIntStr(ep.seasonNumber) + " • E" + iplIntStr(ep.episodeNumber)
    if more > 1
        card.badge = iplIntStr(more) + " new"
        card.subtitle = iplIntStr(more) + " new episodes · latest S" + iplIntStr(ep.seasonNumber) + " • E" + iplIntStr(ep.episodeNumber)
    else
        card.badge = "S" + iplIntStr(ep.seasonNumber) + "·E" + iplIntStr(ep.episodeNumber)
        subParts = [se]
        if ep.title <> "" then subParts.Push(ep.title)
        card.subtitle = hmJoinParts(subParts, " · ")
    end if
    chips = []
    d = hmFormatPrettyDate(ep.airDate)
    if d <> "" then chips.Push(d) else if show <> invalid and show.year > 0 then chips.Push(iplIntStr(show.year))
    if ep.runtimeSeconds > 0
        rt = hmFormatRuntime(ep.runtimeSeconds)
        if rt <> "" then chips.Push(rt)
    end if
    if show <> invalid and show.network <> "" then chips.Push(show.network)
    card.chips = chips
    card.overview = ep.overview
    if show <> invalid
        card.ratingText = hmRatingText(show.rating)
        card.contentRating = show.contentRating
        card.detailKind = "show"
        card.detailId = show.id
        card.tmdbId = show.tmdbId
    end if
    if ep.hasSeasonPoster and ep.seasonId <> 0
        card.posterUrl = hmSeasonPosterW(base, ep.seasonId, 500)
    else
        card.posterUrl = hmShowPosterW(base, ep.showId, 500)
    end if
    ' the server's wide pick (the show's banner, its logo on a
    ' clean backdrop, as the web draws it); an older server sends
    ' none and the still / backdrop stand in
    if ep.landscapeUrl <> invalid and ep.landscapeUrl <> ""
        card.backdropUrl = hmResolveArtwork(base, ep.landscapeUrl)
    else if ep.hasStill
        card.backdropUrl = hmEpisodeStillW(base, ep.id, 1280)
    else
        card.backdropUrl = hmShowBackdropW(base, ep.showId, 1280)
    end if
    card.progress = ep.progress
    card.watched = (ep.progress < 0) and watched.episode.DoesExist(ep.idStr)
    act = hmNavAction("ShowDetail", iplIntStr(ep.showId))
    act.season = g.earliest.seasonNumber
    act.episode = g.earliest.episodeNumber
    card.action = act
    return card
end function

' ------------------------------------------------------------ seasonal
' TvSpotlightHome's seasonal shelf: month windows with title
' keywords and genre sets, scored keyword 100 + rating*2, at
' least 4 cards or no shelf. month0: 0 = January.

function hmSeasonalSpec(month0 as integer, dayOfMonth as integer) as object
    isHoliday = (month0 = 10 and dayOfMonth >= 15) or month0 = 11
    if isHoliday
        return { title: "Holiday & Christmas Cinema", keywords: ["christmas", "holiday", "santa", "elf", "grinch", "scrooge", "nutcracker", "north pole", "home alone", "polar express", "krampus", "snow", "winter", "reindeer", "miracle on 34"], genres: { "family": true, "fantasy": true, "animation": true } }
    end if
    if month0 = 9
        return { title: "October Chills & Halloween", keywords: ["halloween", "haunted", "ghost", "vampire", "zombie", "witch", "monster", "scream", "nightmare", "conjuring", "exorcist", "dracula", "frankenstein", "pumpkin"], genres: { "horror": true, "thriller": true, "mystery": true } }
    end if
    if month0 = 1 and dayOfMonth <= 16
        return { title: "Valentine's & Date Night", keywords: ["valentine", "love", "romance", "wedding", "heart", "kiss"], genres: { "romance": true, "drama": true, "comedy": true } }
    end if
    if month0 >= 5 and month0 <= 7
        return { title: "Summer Blockbusters", keywords: ["summer", "beach", "island", "vacation", "shark", "camp"], genres: { "action": true, "adventure": true, "sci-fi": true, "science fiction": true } }
    end if
    title = "Cozy Autumn Nights"
    genres = { "drama": true, "family": true, "comedy": true, "fantasy": true }
    if month0 = 0
        title = "Winter Escape"
        genres = { "adventure": true, "sci-fi": true, "science fiction": true, "fantasy": true }
    else if month0 = 1
        title = "Date Night & Romance"
        genres = { "romance": true, "drama": true, "comedy": true }
    else if month0 = 2
        title = "Spring Awakening"
        genres = { "comedy": true, "adventure": true, "family": true }
    else if month0 = 3
        title = "Mind-Bending Thrillers"
        genres = { "thriller": true, "mystery": true, "sci-fi": true, "science fiction": true }
    else if month0 = 4
        title = "Action Blockbuster Season"
        genres = { "action": true, "adventure": true, "sci-fi": true, "science fiction": true }
    else if month0 = 8
        title = "Back-to-School & Drama"
        genres = { "drama": true, "documentary": true, "biography": true, "history": true }
    end if
    return { title: title, keywords: [], genres: genres }
end function

function hmKwMatch(title as string, extra as string, keywords as object) as boolean
    if keywords.Count() = 0 then return false
    hay = lcase(title) + " " + lcase(extra)
    for each kw in keywords
        if instr(1, hay, kw) > 0 then return true
    end for
    return false
end function

function hmGenreHit(genres as object, set as object) as boolean
    for each g in genres
        if set.DoesExist(lcase(g)) then return true
    end for
    return false
end function

' Kotlin's (rating ?: 0.0) at every scoring site: the decoder's
' -1.0 sentinel means "the server sent no rating", and a score
' must treat it as 0.0, never let the sentinel drag it negative.
function hmRatingOrZero(r as float) as float
    if r < 0 then return 0.0
    return r
end function

function hmSeasonalShelf(base as string, catalog as object, copies as object, month0 as integer, dayOfMonth as integer) as object
    spec = hmSeasonalSpec(month0, dayOfMonth)
    scored = []
    for each mv in hmCopiesMovies(copies, catalog.movies)
        kw = hmKwMatch(mv.title, mv.collection, spec.keywords)
        gm = hmGenreHit(mv.genres, spec.genres)
        if kw or gm
            score = hmRatingOrZero(mv.rating) * 2.0
            if kw then score = score + 100.0
            scored.Push({ score: score, mv: mv })
        end if
    end for
    for each s in hmCopiesShows(copies, catalog.shows)
        kw = hmKwMatch(s.title, "", spec.keywords)
        gm = hmGenreHit(s.genres, spec.genres)
        if kw or gm
            score = hmRatingOrZero(s.rating) * 2.0
            if kw then score = score + 100.0
            scored.Push({ score: score, s: s })
        end if
    end for
    if scored.Count() < 4 then return invalid
    scored = hmSortScoredDesc(scored)
    ' cards for the 50 that show only: building one for every match
    ' (most of a family library in the holiday season) was most of
    ' this row's 0.75 s on a stick
    cards = []
    for each entry in hmTake(scored, 50)
        if entry.mv <> invalid
            mv = entry.mv
            badge = ""
            if hmMovieHas4k(copies, mv.id, mv.idStr) then badge = "4K"
            cards.Push(hmMovieSpotCard(base, copies, catalog.watched, "season-m", mv, mv.progress, badge))
        else
            s = entry.s
            badge = ""
            if hmShowHas4k(copies, s.id, s.idStr) then badge = "4K"
            cards.Push(hmShowSpotCard(base, "season-s", s, "", -1.0, badge))
        end if
    end for
    return { id: "seasonal", title: spec.title, subtitle: "", form: "poster", cards: cards }
end function

function hmSortScoredDesc(items as object) as object
    out = []
    for each it in items
        out.Push(it)
    end for
    n = out.Count()
    if n < 2 then return out
    ' bottom-up merge sort, highest score first, ties keep their
    ' input order. the old insertion sort was n^2 and ran for tens
    ' of seconds on a real library after the catalog landed (Dec 11
    ' 2026). not SortBy: the brs harness's SortBy is not stable, so
    ' the tests and the device would disagree on ties.
    buf = []
    for i = 0 to n - 1
        buf.Push(invalid)
    end for
    width = 1
    while width < n
        lo = 0
        while lo < n
            midIdx = lo + width
            if midIdx > n then midIdx = n
            hi = lo + 2 * width
            if hi > n then hi = n
            a = lo
            b = midIdx
            k = lo
            while a < midIdx and b < hi
                if out[b].score > out[a].score
                    buf[k] = out[b]
                    b = b + 1
                else
                    buf[k] = out[a]
                    a = a + 1
                end if
                k = k + 1
            end while
            while a < midIdx
                buf[k] = out[a]
                a = a + 1
                k = k + 1
            end while
            while b < hi
                buf[k] = out[b]
                b = b + 1
                k = k + 1
            end while
            lo = hi
        end while
        tmp = out
        out = buf
        buf = tmp
        width = width * 2
    end while
    return out
end function

' ------------------------------------------------- because you watched
' TvSpotlightHome appends up to 2 of these after the layout
' shelves, seeded by Continue Watching (a movie seed matches
' movies, an episode seed matches shows), scored genre overlap
' *2 + same studio/network 1.5 + rating *0.25, 18 cards, at
' least 4 matches or the seed is skipped.

function hmBecauseShelves(base as string, catalog as object, copies as object, continueItems as object) as object
    shelves = []
    seeds = {}
    for each item in continueItems
        if shelves.Count() >= 2 then exit for
        if item.itemType = "movie"
            mv = invalid
            if copies.moviesById.DoesExist(item.itemId) then mv = copies.moviesById[item.itemId]
            if mv <> invalid and mv.genres.Count() > 0 and not seeds.DoesExist("m-" + mv.idStr)
                seedGenres = {}
                for each g in mv.genres
                    seedGenres[lcase(g)] = true
                end for
                scored = []
                mMain = hmCopiesMainId(copies.movieMain, mv.idStr, mv.id)
                for each cand in hmCopiesMovies(copies, catalog.movies)
                    if hmCopiesMainId(copies.movieMain, cand.idStr, cand.id) <> mMain
                        overlap = 0
                        for each g in cand.genres
                            if seedGenres.DoesExist(lcase(g)) then overlap = overlap + 1
                        end for
                        if overlap > 0
                            score = overlap * 2.0 + hmRatingOrZero(cand.rating) * 0.25
                            if mv.studio <> "" and cand.studio = mv.studio then score = score + 1.5
                            scored.Push({ score: score, item: cand })
                        end if
                    end if
                end for
                if scored.Count() >= 4
                    seeds["m-" + mv.idStr] = true
                    cards = []
                    for each entry in hmTake(hmSortScoredDesc(scored), 18)
                        cand = entry.item
                        badge = ""
                        if hmMovieHas4k(copies, cand.id, cand.idStr) then badge = "4K"
                        cards.Push(hmMovieSpotCard(base, copies, catalog.watched, "byw-" + mv.idStr, cand, cand.progress, badge))
                    end for
                    shelves.Push({ id: "because-m-" + mv.idStr, title: "Because you watched " + mv.title, subtitle: "", form: "poster", cards: cards })
                end if
            end if
        else if item.itemType = "episode"
            parentId = ""
            if item.meta <> invalid then parentId = item.meta.parentId
            s = invalid
            if parentId <> "" and copies.showsById.DoesExist(parentId) then s = copies.showsById[parentId]
            if s <> invalid and s.genres.Count() > 0 and not seeds.DoesExist("s-" + s.idStr)
                seedGenres = {}
                for each g in s.genres
                    seedGenres[lcase(g)] = true
                end for
                scored = []
                sMain = hmCopiesMainId(copies.showMain, s.idStr, s.id)
                for each cand in hmCopiesShows(copies, catalog.shows)
                    if hmCopiesMainId(copies.showMain, cand.idStr, cand.id) <> sMain
                        overlap = 0
                        for each g in cand.genres
                            if seedGenres.DoesExist(lcase(g)) then overlap = overlap + 1
                        end for
                        if overlap > 0
                            score = overlap * 2.0 + hmRatingOrZero(cand.rating) * 0.25
                            if s.network <> "" and cand.network = s.network then score = score + 1.5
                            scored.Push({ score: score, item: cand })
                        end if
                    end if
                end for
                if scored.Count() >= 4
                    seeds["s-" + s.idStr] = true
                    cards = []
                    for each entry in hmTake(hmSortScoredDesc(scored), 18)
                        cand = entry.item
                        badge = ""
                        if hmShowHas4k(copies, cand.id, cand.idStr) then badge = "4K"
                        cards.Push(hmShowSpotCard(base, "byw-" + s.idStr, cand, "", -1.0, badge))
                    end for
                    shelves.Push({ id: "because-s-" + s.idStr, title: "Because you watched " + s.title, subtitle: "", form: "poster", cards: cards })
                end if
            end if
        end if
    end for
    return shelves
end function

' ------------------------------------------------------------ shelves
' TvSpotlightHome's shelf builder: layout rows in order, on
' only, one shelf per row with cards, empty shelves dropped.
' ctx = {base, catalog, copies, continueItems, watchlist,
' albums, podcasts, books, collections, discover, month0,
' dayOfMonth}. Shelves: {id, title, subtitle, form, cards} with
' form "poster" | "wide" | "square" (TvCardStyle).
'
' TODO(unknown): the live-guide shelf needs the Guide's
' now-playing highlights (buildHomeLiveGuideHighlights +
' premieres), a subsystem of the Guide milestone; the layout's
' live-guide row renders nothing here yet. The home-memories
' shelf needs the HomeVideosApiClient (/api/player/home family),
' also a later milestone. The always-on SentToYou (shares) and
' ReviewedOnServer (ratings) rows belong to the social/ratings
' milestones; with no shares/reviews data on this build they
' would render nothing, exactly as Android renders nothing when
' those lists are empty.

function hmShelf(id as string, title as string, form as string, cards as object) as object
    return { id: id, title: title, subtitle: "", form: form, cards: cards }
end function

' the row cache key for a row built from the catalog alone (its
' cards, watched checks and bars all come from the catalog), ""
' for a row that reads anything else (continue, watchlist, music,
' collections...). seasonal turns with the day; youtube's style
' picks its card shape.
function hmRowCacheKey(row as object, parsed as dynamic, ctx as object) as string
    id = row.id
    tail = "|" + hmPrimStr(row.style) + "|" + hmPrimStr(ctx.base)
    if id = "recent-movies" or id = "recent-shows" or id = "new-episodes" or id = "youtube" then return id + tail
    if id = "seasonal" then return id + tail + "|" + hmPrimStr(ctx.month0) + "/" + hmPrimStr(ctx.dayOfMonth)
    if parsed <> invalid and parsed.kind = "recent" then return id + tail
    return ""
end function

function hmBuildShelves(layout as object, ctx as object) as object
    base = ctx.base
    catalog = ctx.catalog
    copies = ctx.copies
    watched = catalog.watched
    libraries = catalog.libraries
    out = []

    movieIds = {}
    for each mv in catalog.movies
        movieIds[mv.idStr] = true
    end for
    showIds = {}
    for each s in catalog.shows
        showIds[s.idStr] = true
    end for

    ' rows built from the catalog alone, kept by the catalog store
    ' between builds (it empties this when the catalog changes): the
    ' 60 s refresh and every secondary landing rebuilt them all
    rowCache = invalid
    if ctx.DoesExist("rowCache") and type(ctx.rowCache) = "roAssociativeArray" then rowCache = ctx.rowCache

    ' TIMING PROBE (Dec 11 2026): per-row cost on the debug console
    rowClock = CreateObject("roTimespan")
    print "[home] catalog movies "; catalog.movies.Count(); " shows "; catalog.shows.Count(); " recentEps "; catalog.recentEpisodes.Count()
    for each row in layout.rows
        if rowClock <> invalid then rowClock.Mark()
        if row.on
        rowId = row.id
        parsed = hmLibParse(rowId)
        colId = hmCollectionRowParse(rowId)

        cacheKey = ""
        if rowCache <> invalid then cacheKey = hmRowCacheKey(row, parsed, ctx)
        shelvesBefore = out.Count()
        if cacheKey <> "" and rowCache.DoesExist(cacheKey)
            ' built from the catalog alone, and the catalog hasn't changed
            hit = rowCache[cacheKey]
            if type(hit) = "roAssociativeArray" then out.Push(hit)
        else if not hmLibVisible(rowId, libraries)
            ' a library row for a library this profile can't see
        else if parsed <> invalid and parsed.kind = "memories"
            ' TODO(unknown): On this day — HomeVideosApiClient not
            ' built yet (see the shelf-builder note above)
        else if parsed <> invalid and parsed.kind = "continue"
            lib = hmLibForRow(parsed, libraries)
            if lib <> invalid
                items = hmLibContinueItems(lib, ctx.continueItems, catalog.movies, catalog.shows, libraries)
                cards = []
                for each item in hmTake(items, 50)
                    card = hmTvContinueCard(base, catalog, copies, item, "lc" + lib.idStr)
                    if card <> invalid then cards.Push(hmHeld(card, item))
                end for
                if cards.Count() > 0 then out.Push(hmShelf(rowId, hmLibTitle(rowId, libraries), "poster", cards))
            end if
        else if parsed <> invalid and parsed.kind = "recent"
            lib = hmLibForRow(parsed, libraries)
            if lib <> invalid
                cards = []
                if lib.kind = "movie"
                    for each mv in hmTake(hmLibRecentMovies(lib.id, catalog.movies, libraries), 50)
                        cards.Push(hmMovieSpotCard(base, copies, watched, "lr" + lib.idStr, mv, mv.progress, ""))
                    end for
                else
                    for each s in hmTake(hmLibRecentShows(lib.id, catalog.shows, libraries), 50)
                        cards.Push(hmShowSpotCard(base, "lr" + lib.idStr, s, "", -1.0, ""))
                    end for
                end if
                if cards.Count() > 0 then out.Push(hmShelf(rowId, hmLibTitle(rowId, libraries), "poster", cards))
            end if
        else if rowId = "continue"
            ' a wide row (the default) draws each episode's own still
            ' and each movie's backdrop, as the server picked (#2819)
            cwWide = (row.style <> "standard")
            cards = []
            for each item in hmTake(ctx.continueItems, 50)
                card = hmTvContinueCard(base, catalog, copies, item, "cw")
                if card <> invalid
                    if cwWide
                        if card.action <> invalid and card.action.kind = "friend"
                            hmWideArt(base, card, hmMetaArt(item.meta, "backdrop"), hmMetaArt(item.meta, "artwork"), true)
                        else
                            hmWideArt(base, card, item.landscapeUrl, item.posterPick, item.itemType = "movie" or item.itemType = "episode")
                        end if
                    end if
                    cards.Push(hmHeld(card, item))
                end if
            end for
            cwForm = "poster"
            if cwWide then cwForm = "wide"
            if cards.Count() > 0 then out.Push(hmShelf("continue", "Continue Watching", cwForm, cards))
        else if rowId = "recent-movies"
            sorted = hmTopAddedCopies(copies, catalog.movies, 50, true)
            cards = []
            for each mv in sorted
                badge = ""
                if hmMovieHas4k(copies, mv.id, mv.idStr) then badge = "4K"
                cards.Push(hmMovieSpotCard(base, copies, watched, "recent-m", mv, mv.progress, badge))
            end for
            if cards.Count() > 0 then out.Push(hmShelf("recent-movies", "Recently Added in Movies", "poster", cards))
        else if rowId = "recent-shows"
            sorted = hmTopAddedCopies(copies, catalog.shows, 50, false)
            cards = []
            for each s in sorted
                badge = ""
                if hmShowHas4k(copies, s.id, s.idStr) then badge = "4K"
                cards.Push(hmShowSpotCard(base, "recent-s", s, "", -1.0, badge))
            end for
            if cards.Count() > 0 then out.Push(hmShelf("recent-shows", "Recently Added in TV Shows", "poster", cards))
        else if rowId = "new-episodes"
            cards = []
            neWide = (row.style <> "standard")
            for each g in hmGroupRecentEpisodes(catalog.recentEpisodes)
                card = hmNewEpisodeCard(base, copies, watched, g)
                if neWide then hmWideArt(base, card, g.newest.landscapeUrl, g.newest.posterPick, true)
                cards.Push(card)
            end for
            neForm = "poster"
            if neWide then neForm = "wide"
            if cards.Count() > 0 then out.Push(hmShelf("new-episodes", "Recently Added Episodes", neForm, cards))
        else if rowId = "favorite-channels"
            cards = []
            favs = invalid
            if ctx.DoesExist("favChannels") then favs = ctx.favChannels
            if favs <> invalid and type(favs) = "roArray"
                for each f in favs
                    cards.Push(hmFavChannelCard(f))
                end for
            end if
            if cards.Count() > 0 then out.Push(hmShelf("favorite-channels", "Favorite Channels", "wide", cards))
        else if rowId = "live-guide"
            ' TODO(unknown): On Live TV Right Now — guide highlights
            ' subsystem not built yet (see note above)
        else if colId <> 0
            col = invalid
            for each c in ctx.collections
                if c.id = colId then col = c
            end for
            ' CollectionShelves.collectionRow: a collection:<id>
            ' row renders only for a collection flagged for Home
            ' (c.home == true); anything else is no row at all.
            if col <> invalid and col.home
                cards = []
                for each memberId in col.members
                    memberStr = iplIntStr(memberId)
                    if col.mediaType = "movie"
                        if copies.moviesById.DoesExist(memberStr)
                            mm = copies.moviesById[memberStr]
                            badge = ""
                            if hmMovieHas4k(copies, mm.id, mm.idStr) then badge = "4K"
                            cards.Push(hmMovieSpotCard(base, copies, watched, "colrow-" + col.idStr, mm, mm.progress, badge))
                        end if
                    else
                        if copies.showsById.DoesExist(memberStr)
                            ss = copies.showsById[memberStr]
                            badge = ""
                            if hmShowHas4k(copies, ss.id, ss.idStr) then badge = "4K"
                            cards.Push(hmShowSpotCard(base, "colrow-" + col.idStr, ss, "", -1.0, badge))
                        end if
                    end if
                    if cards.Count() >= 50 then exit for
                end for
                if cards.Count() >= 3
                    seeAll = hmSpotCard()
                    seeAll.key = "colrow-" + col.idStr + "-all"
                    seeAll.title = "See all"
                    seeAll.action = hmNavAction("CollectionDetail", col.idStr)
                    cards.Push(seeAll)
                    title = col.homeTitle
                    if title = "" then title = col.name
                    out.Push(hmShelf(rowId, title, "poster", cards))
                end if
            end if
        else if rowId = "collections"
            cards = []
            shown = 0
            for each c in ctx.collections
                if shown >= 30 then exit for
                owned = []
                for each memberId in c.members
                    memberStr = iplIntStr(memberId)
                    if c.mediaType = "movie"
                        if movieIds.DoesExist(memberStr) then owned.Push(memberId)
                    else
                        if showIds.DoesExist(memberStr) then owned.Push(memberId)
                    end if
                end for
                if owned.Count() > 0
                    shown = shown + 1
                    firstStr = iplIntStr(owned[0])
                    kind = "show"
                    if c.mediaType = "movie" then kind = "movie"
                    art = ""
                    if c.poster <> "" and left(c.poster, len("/api/video/collections/")) <> "/api/video/collections/"
                        art = hmResolveArtwork(base, c.poster)
                    end if
                    if art = "" and c.memberPosters.Count() > 0 then art = hmResolveArtwork(base, c.memberPosters[0])
                    if art = "" then art = hmArtworkForItem(base, kind, firstStr, false, "")
                    backdrop = hmArtworkForItem(base, kind, firstStr, true, "")
                    if backdrop = "" then backdrop = art
                    card = hmSpotCard()
                    card.key = "col-" + c.idStr
                    card.title = c.name
                    noun = "titles"
                    if owned.Count() = 1 then noun = "title"
                    card.subtitle = iplIntStr(owned.Count()) + " " + noun + " · SoulSync Collection"
                    card.overview = c.summary
                    card.posterUrl = art
                    card.backdropUrl = backdrop
                    if c.pinned then card.badge = "★"
                    card.action = hmNavAction("CollectionDetail", c.idStr)
                    cards.Push(card)
                end if
            end for
            if cards.Count() > 0
                seeAll = hmSpotCard()
                seeAll.key = "col-all"
                seeAll.title = "See all"
                seeAll.action = hmNavAction("Collections", "")
                cards.Push(seeAll)
                out.Push(hmShelf("collections", "Collections", "poster", cards))
            end if
        else if rowId = "watchlist"
            cards = []
            for each w in hmTake(ctx.watchlist, 50)
                card = invalid
                if w.itemType = "movie" and copies.moviesById.DoesExist(w.itemId)
                    card = hmMovieSpotCard(base, copies, watched, "wl", copies.moviesById[w.itemId], copies.moviesById[w.itemId].progress, "")
                else if w.itemType = "show" and copies.showsById.DoesExist(w.itemId)
                    card = hmShowSpotCard(base, "wl", copies.showsById[w.itemId], "", -1.0, "")
                else
                    card = hmSpotCard()
                    card.key = "wl-" + w.itemType + "-" + w.itemId
                    if w.meta <> invalid and w.meta.title <> "" then card.title = w.meta.title else card.title = "Saved Title"
                    card.subtitle = hmCapitalizeFirst(w.itemType)
                    card.posterUrl = hmArtworkForItem(base, w.itemType, w.itemId, false, "")
                    card.backdropUrl = hmArtworkForItem(base, w.itemType, w.itemId, true, "")
                    if hmIsIntText(w.itemId)
                        if w.itemType = "movie" then card.action = hmNavAction("MovieDetail", w.itemId) else card.action = hmNavAction("ShowDetail", w.itemId)
                    end if
                end if
                if card <> invalid then cards.Push(card)
            end for
            if cards.Count() > 0 then out.Push(hmShelf("watchlist", "Your Watchlist", "poster", cards))
        else if rowId = "youtube"
            ytWide = (row.style <> "standard")
            cards = []
            for each v in hmTake(catalog.youtube, 50)
                thumb = hmResolveArtwork(base, v.thumbnailUrl)
                if thumb = "" then thumb = hmArtworkForItem(base, "youtube", v.id, true, "")
                coverRaw = v.channelAvatar
                if coverRaw = "" and v.channelTitle <> ""
                    for each other in catalog.youtube
                        if lcase(hmTrim(other.channelTitle)) = lcase(hmTrim(v.channelTitle)) and other.channelAvatar <> ""
                            coverRaw = other.channelAvatar
                            exit for
                        end if
                    end for
                end if
                if coverRaw = "" then coverRaw = v.seasonPoster
                channelCover = hmResolveArtwork(base, coverRaw)
                if channelCover = "" then channelCover = thumb
                card = hmSpotCard()
                card.key = "yt-" + v.id
                card.title = v.title
                if v.channelTitle <> "" then card.subtitle = v.channelTitle else card.subtitle = "YouTube"
                card.captionShow = card.subtitle
                card.captionTitle = v.title
                card.chips = hmYtChips(v.publishedAt, v.addedAt, v.durationSeconds, v.viewCount, v.quality)
                if ytWide then card.posterUrl = thumb else card.posterUrl = channelCover
                card.backdropUrl = thumb
                card.progress = v.progress
                card.previewYoutubeId = v.id
                card.watched = (v.progress < 0) and (v.watchedFlag or watched.youtube.DoesExist(v.id))
                if v.channelId <> ""
                    act = hmNavAction("YouTubeChannel", v.channelId)
                    act.highlightTrackId = v.id
                    act.channelName = card.subtitle
                    card.action = act
                else
                    durMs = 0&
                    if v.durationSeconds > 0 then durMs = v.durationSeconds * 1000&
                    card.action = hmPlayAction("youtube", v.id, v.title, card.subtitle, channelCover, hmStreamUrl(base, "youtube", v.id), 0&, durMs, "")
                end if
                cards.Push(card)
            end for
            form = "poster"
            if ytWide then form = "wide"
            if cards.Count() > 0 then out.Push(hmShelf("youtube", "Recently Added YouTube", form, cards))
        else if rowId = "recent-music"
            cards = []
            for each alb in hmTake(ctx.albums, 50)
                art = hmResolveArtwork(base, alb.imageUrl)
                if art = "" then art = hmAlbumArtwork(base, alb.id)
                card = hmSpotCard()
                card.key = "alb-" + alb.idStr
                card.title = alb.title
                card.subtitle = alb.artistName
                chips = []
                if alb.year > 0 then chips.Push(iplIntStr(alb.year))
                chips.Push(iplIntStr(alb.trackCount) + " tracks")
                card.chips = chips
                card.posterUrl = art
                card.backdropUrl = art
                card.form = "square"
                card.action = hmNavAction("AlbumDetail", alb.idStr)
                cards.Push(card)
            end for
            if cards.Count() > 0 then out.Push(hmShelf("recent-music", "Recently Added Music", "square", cards))
        else if rowId = "discovery-playlists"
            cards = []
            for each pl in hmTake(ctx.discover, 50)
                art = hmResolveArtwork(base, pl.coverUrl)
                if art = "" and pl.coverTiles.Count() > 0 then art = hmResolveArtwork(base, pl.coverTiles[0])
                card = hmSpotCard()
                card.key = "disc-" + pl.key
                card.title = pl.title
                if pl.subtitle <> "" then card.subtitle = pl.subtitle else card.subtitle = iplIntStr(pl.trackCount) + " tracks · SoulSync Discovery"
                chips = []
                if pl.sectionLabel <> "" then chips.Push(pl.sectionLabel)
                chips.Push(iplIntStr(pl.trackCount) + " tracks")
                card.chips = chips
                card.posterUrl = art
                card.backdropUrl = art
                card.form = "square"
                card.action = hmNavAction("DiscoverPlaylistDetail", pl.key)
                cards.Push(card)
            end for
            if cards.Count() > 0 then out.Push(hmShelf("discovery-playlists", "SoulSync Discovery Playlists", "square", cards))
        else if rowId = "podcasts"
            cards = []
            for each pod in hmTake(ctx.podcasts, 50)
                art = hmResolveArtwork(base, pod.artworkUrl)
                card = hmSpotCard()
                card.key = "pod-" + pod.idStr
                card.title = pod.title
                card.subtitle = pod.author
                card.overview = pod.description
                card.posterUrl = art
                card.backdropUrl = art
                card.form = "square"
                card.action = hmNavAction("PodcastDetail", pod.idStr)
                cards.Push(card)
            end for
            if cards.Count() > 0 then out.Push(hmShelf("podcasts", "Podcasts", "square", cards))
        else if rowId = "seasonal"
            shelf = hmSeasonalShelf(base, catalog, copies, ctx.month0, ctx.dayOfMonth)
            if shelf <> invalid then out.Push(shelf)
        else if rowId = "audiobooks"
            cards = []
            for each book in hmTake(ctx.books, 50)
                art = hmResolveArtwork(base, book.coverUrl)
                if art = "" then art = hmAudiobookCover(base, book.asin)
                card = hmSpotCard()
                card.key = "book-" + book.asin
                card.title = book.title
                card.subtitle = book.author
                chips = []
                if book.seriesTitle <> "" then chips.Push(book.seriesTitle)
                if book.runtimeMinutes > 0 then chips.Push(iplIntStr(book.runtimeMinutes \ 60) + "h " + iplIntStr(book.runtimeMinutes mod 60) + "m")
                card.chips = chips
                card.posterUrl = art
                card.backdropUrl = art
                card.form = "square"
                card.action = hmNavAction("AudiobookDetail", book.asin)
                cards.Push(card)
            end for
            if cards.Count() > 0 then out.Push(hmShelf("audiobooks", "Audiobooks", "square", cards))
        else
            ' genre:* rows are skipped on TV ("raw genre spam rows
            ' omitted on Cinema Home"); because / genre-picks /
            ' rediscover / top-movies / top-shows / top-rated /
            ' premieres have no TV branch either — the shelves
            ' below replace "because" on TV.
        end if
        if cacheKey <> "" and not rowCache.DoesExist(cacheKey)
            if out.Count() > shelvesBefore then rowCache[cacheKey] = out[out.Count() - 1] else rowCache[cacheKey] = false
        end if
        end if
        if rowClock <> invalid and row.on then print "[home] row "; row.id; " "; rowClock.TotalMilliseconds(); "ms"
    end for

    if rowClock <> invalid then rowClock.Mark()
    for each shelf in hmBecauseShelves(base, catalog, copies, ctx.continueItems)
        out.Push(shelf)
    end for
    if rowClock <> invalid then print "[home] row because "; rowClock.TotalMilliseconds(); "ms"
    return out
end function

' ------------------------------------------------------------ editor
' HomeEditorSheet.kt on current main: the server's catalog
' (from the layout response) names each row, hints it, and says
' the styles it can take. Fallbacks: HomeLibraries for library
' rows, then the hardcoded labelForRowId map.

function hmDefsById(catalog as object) as object
    defs = {}
    if catalog <> invalid and catalog.DoesExist("rows")
        for each def in catalog.rows
            defs[def.id] = def
        end for
    end if
    return defs
end function

function hmEditorRowLabel(id as string, defs as object, libraries as object) as string
    if defs.DoesExist(id) then return defs[id].label
    libTitle = hmLibTitle(id, libraries)
    if libTitle <> "" then return libTitle
    return hmLabelForRowId(id)
end function

function hmEditorRowHint(id as string, defs as object, libraries as object) as string
    if defs.DoesExist(id) then return defs[id].hint
    return hmLibHint(id, libraries)
end function

' only the styles this row can take (the server puts any other
' back): catalog def, else the library-row styles, else all four
' for genre rows / an empty catalog, else just the current style
function hmEditorRowStyles(id as string, currentStyle as string, defs as object) as object
    if defs.DoesExist(id) and defs[id].styles.Count() > 0 then return defs[id].styles
    libStyles = hmLibStyles(id)
    if libStyles.Count() > 0 then return libStyles
    if left(id, 6) = "genre:" or defs.Count() = 0 then return ["standard", "large", "wide", "ranked"]
    return [currentStyle]
end function

' a style's name, the same words the web editor uses
function hmStyleLabel(style as string) as string
    if style = "standard" then return "Cards"
    if style = "large" then return "Large cards"
    if style = "wide" then return "Wide stills"
    if style = "ranked" then return "Top 10"
    return hmCapitalizeFirst(style)
end function

' the draft indices the editor shows: a saved row for a library
' this profile can't see stays saved, but isn't shown
function hmEditorShownIndices(rows as object, libraries as object) as object
    out = []
    for i = 0 to rows.Count() - 1
        if hmLibVisible(rows[i].id, libraries) then out.Push(i)
    end for
    return out
end function

' HomeLibraries.move: swap the row at idx with the next SHOWN
' row in the move direction; hidden rows stay where they are
function hmMoveShownRow(rows as object, idx as integer, up as boolean, libraries as object) as object
    out = []
    for each r in rows
        out.Push({ id: r.id, style: r.style, on: r.on })
    end for
    if idx < 0 or idx >= out.Count() then return out
    stepDir = 1
    if up then stepDir = -1
    j = idx + stepDir
    while j >= 0 and j < out.Count() and not hmLibVisible(out[j].id, libraries)
        j = j + stepDir
    end while
    if j < 0 or j >= out.Count() then return out
    tmp = out[idx]
    out[idx] = out[j]
    out[j] = tmp
    return out
end function

' genre rows on offer: every genre the library has, movies then
' shows, that isn't a row already (no cap on current main). A
' picked genre row goes at the TOP of the draft.
function hmAddableGenreRows(movieGenres as object, showGenres as object, draftRows as object) as object
    existing = {}
    for each row in draftRows
        existing[row.id] = true
    end for
    out = []
    for each g in movieGenres
        rid = "genre:movie:" + g
        if not existing.DoesExist(rid) then out.Push({ id: rid, label: g + " movies" })
    end for
    for each g in showGenres
        rid = "genre:show:" + g
        if not existing.DoesExist(rid) then out.Push({ id: rid, label: g + " shows" })
    end for
    return out
end function

' library rows on offer: the server catalog's library rows plus
' every visible library's rows, deduped, minus the draft's
function hmAddableLibraryRows(defs as object, libraries as object, draftRows as object) as object
    existing = {}
    for each row in draftRows
        existing[row.id] = true
    end for
    seen = {}
    out = []
    candidates = []
    for each id in defs
        if hmLibParse(id) <> invalid then candidates.Push(id)
    end for
    for each id in hmLibOffered(libraries)
        candidates.Push(id)
    end for
    for each id in candidates
        if not seen.DoesExist(id) and not existing.DoesExist(id) and hmLibVisible(id, libraries)
            seen[id] = true
            style = hmLibDefaultStyle(id)
            if defs.DoesExist(id) then style = defs[id].style
            out.Push({ id: id, label: hmEditorRowLabel(id, defs, libraries), style: style })
        end if
    end for
    return out
end function

' genre rows and library rows can be removed from the draft
function hmRowRemovable(id as string) as boolean
    if left(id, 6) = "genre:" then return true
    return hmLibParse(id) <> invalid
end function

function hmDistinctSortedShowGenres(shows as object) as object
    seen = {}
    for each s in shows
        for each g in s.genres
            seen[g] = true
        end for
    end for
    out = []
    for each g in seen
        out.Push(g)
    end for
    return hmSortStringsAsc(out)
end function

function hmSortStringsAsc(items as object) as object
    out = []
    for each it in items
        out.Push(it)
    end for
    n = out.Count()
    if n < 2 then return out
    for i = 1 to n - 1
        tmp = out[i]
        j = i
        while j > 0 and vxStrCodePointCompare(out[j - 1], tmp) > 0
            out[j] = out[j - 1]
            j = j - 1
        end while
        out[j] = tmp
    end for
    return out
end function

' where Home saves the rows this profile last saw (HomeBuildTask writes
' it, Home draws it at once on the next launch, the profile gate takes
' its backdrop from it). cachefs: survives a relaunch while the device
' has room; "" when the record has no profile
function hmSnapPath(record as object, baseUrl as string) as string
    if record = invalid then return ""
    pid = ""
    if record.DoesExist("profile_id") and record.profile_id <> invalid then pid = record.profile_id + ""
    if pid = "" then return ""
    safe = ""
    for i = 1 to len(pid)
        c = mid(pid, i, 1)
        if (c >= "0" and c <= "9") or (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or c = "-" or c = "_" then safe = safe + c
    end for
    b = baseUrl
    while right(b, 1) = "/"
        b = left(b, len(b) - 1)
    end while
    ba = CreateObject("roByteArray")
    ba.FromAsciiString(b)
    dig = CreateObject("roEVPDigest")
    dig.Setup("md5")
    return "cachefs:/home_v1_" + safe + "_" + left(dig.Process(ba), 10) + ".json"
end function

' the profile gate's backdrop from the saved Home rows: the first card
' with a family rating and a backdrop (what pfPickerBackdropUrl picks
' from the catalog, without fetching and decoding the whole catalog on
' the render thread at launch: 3 MB and seconds on a big library)
function hmSnapFamilyBackdrop(path as string) as string
    if path = "" then return ""
    raw = ReadAsciiFile(path)
    if raw = "" then return ""
    shelves = ParseJSON(raw)
    raw = ""
    if shelves = invalid or rkType(shelves) <> "roArray" then return ""
    family = { "G": true, "PG": true, "TV-G": true, "TV-Y": true, "TV-Y7": true, "TV-PG": true }
    for each shelf in shelves
        if rkType(shelf) = "roAssociativeArray" and shelf.DoesExist("cards") and rkType(shelf.cards) = "roArray"
            for each card in shelf.cards
                if rkType(card) = "roAssociativeArray"
                    r = ""
                    if rkType(card.contentRating) = "String" then r = hmTrim(card.contentRating)
                    u = ""
                    if rkType(card.backdropUrl) = "String" then u = card.backdropUrl
                    if u <> "" and family.DoesExist(r) and instr(1, u, "/backdrop/") > 0 then return u
                end if
            end for
        end if
    end for
    return ""
end function

' ------------------------------------------------------------ favorite channels
' GET /api/player/guide/favorites/now?hours=3: the profile's favourite
' guide channels in its order, each with the window's programmes (the
' /guide/schedule row shape, start/end in seconds after base_s) and
' `now`, the index of the one on air. Home's row shows what's on each.

' how long Home waits before it asks again when its catalog didn't
' come: soon at first, then no more often than its own refresh
function hmSoonSecs(tries as integer) as integer
    waits = [5, 10, 20, 40]
    if tries < 0 then return waits[0]
    if tries >= waits.Count() then return 60
    return waits[tries]
end function

function hmFavNowPath() as string
    return "/api/player/guide/favorites/now?hours=3"
end function

' base_s: whole seconds, sent as text (a Roku parses JSON numbers as
' 32-bit floats). 0 when missing or not all digits.
function hmBaseSec(v as dynamic) as longinteger
    t = hmPrimStr(v)
    if t = "" then return 0&
    out = 0&
    for i = 1 to len(t)
        c = mid(t, i, 1)
        if c < "0" or c > "9" then return 0&
        out = out * 10& + (asc(c) - 48)
    end for
    return out
end function

' the row's entries, one per channel that has something on now:
' {id, number, name, title, subtitle, art, progress}. A channel with
' now = -1 (nothing on air), no programmes or a bad now is skipped.
function hmParseFavChannelsNow(data as dynamic, base as string, nowSec as longinteger) as object
    out = []
    if data = invalid or type(data) <> "roAssociativeArray" then return out
    if data.channels = invalid or type(data.channels) <> "roArray" then return out
    baseSec = hmBaseSec(data.base_s)
    for each c in data.channels
        if type(c) = "roAssociativeArray"
            id = hmPrimStr(c.id)
            idx = hmIntOrDef(c.now, -1)
            progs = c.programs
            if id <> "" and idx >= 0 and type(progs) = "roArray" and idx < progs.Count() and type(progs[idx]) = "roArray" and progs[idx].Count() >= 7
                p = progs[idx]
                startSec = baseSec + hmIntOrDef(p[0], 0)
                endSec = baseSec + hmIntOrDef(p[1], 0)
                art = ""
                if p.Count() > 7 then art = hmResolveArtwork(base, hmPrimStr(p[7]))
                if art = "" and type(c.art) = "roArray" and c.art.Count() > 0 then art = hmResolveArtwork(base, hmPrimStr(c.art[0]))
                progress = -1.0
                if endSec > startSec
                    progress = (nowSec - startSec) / ((endSec - startSec) * 1.0)
                    if progress < 0 then progress = 0.0
                    if progress > 1 then progress = 1.0
                end if
                name = hmPrimStr(c.name)
                title = hmPrimStr(p[5])
                if title = "" then title = name
                out.Push({
                    id: id, number: hmIntOrDef(c.number, 0), name: name,
                    title: title, subtitle: hmPrimStr(p[6]), art: art, progress: progress
                })
            end if
        end if
    end for
    return out
end function

' a channel's card: what's on, its art, how far in; OK tunes the
' channel (HomeScreen.activateCard, the guide's tune)
function hmFavChannelCard(f as object) as object
    card = hmSpotCard()
    card.key = "fav-" + f.id
    card.title = f.title
    chLine = "CH " + iplIntStr(f.number) + " · " + f.name
    card.subtitle = chLine
    card.captionShow = chLine
    card.captionTitle = f.title
    chips = ["LIVE"]
    if f.subtitle <> "" then chips.Push(f.subtitle)
    card.chips = chips
    card.posterUrl = f.art
    card.backdropUrl = f.art
    card.progress = f.progress
    card.form = "wide"
    card.action = { kind: "tune", channelId: f.id }
    return card
end function
