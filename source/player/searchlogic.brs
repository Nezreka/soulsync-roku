' searchlogic.brs — pure logic for the Search screen:
' the local search over the nine sources, the ranking,
' the tabs and top result, the not-in-your-library
' shaping, the pasted-link detection and card words, and
' the recent-searches history. No SceneGraph, no network.
'
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of the Android code at main
' dece11dcae117ae8aa5eea50adb793068583615a (0.8.4):
'   android/app/.../player/SearchEngine.kt (LocalSearch,
'     UnownedSearch, SearchSources shaping)
'   android/core/player/.../SearchRank.kt (score,
'     topScore, rank)
'   android/app/.../player/GuideWatchlistWatchingScreens.kt
'     (SearchScreen: tabs, top result, rails) and
'     SearchParts.kt (the rows' words)
'   android/app/.../player/PastedLinks.kt (MusicLinks,
'     LinkCopy) and PlayerModels.kt (ResolvedLink,
'     LinkLibrary, LinkActions, ExtraTitle)
' The page study (docs/pages/search.md) is orientation;
' where it and the code disagree, the code wins.
' Divergences are marked DIVERGENCE at the site.
'
' AA conventions match homelogic.brs: absent numbers ride
' sentinels (id -1 for a link's nullable ids, tmdbId 0),
' absent strings "", absent objects invalid. Watch out:
' no comment lines inside AA literals in this file.

' ------------------------------------------------------------ video playlists (SearchSources)

function seParseVideoPlaylists(data as dynamic) as object
    ' VideoPlaylistSummary: id is a required Int, the
    ' rest defaulted; a bad element fails the decode and
    ' the source reads empty (the screen's runCatching).
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("playlists") or rkType(data.playlists) <> "roArray" then return out
    for each raw in data.playlists
        if rkType(raw) <> "roAssociativeArray" then return []
        idF = lnIntField(raw, "id")
        if not idF.ok or not idF.present then return []
        item = { id: idF.value, idStr: iplIntStr(idF.value), name: "", description: "", itemCount: 0, totalDurationS: 0, coverArtwork: "", updatedAt: "" }
        nm = lnStrField(raw, "name")
        if not nm.ok then return []
        if nm.present then item.name = nm.value
        de = lnStrField(raw, "description")
        if not de.ok then return []
        if de.present then item.description = de.value
        ic = lnIntField(raw, "item_count")
        if not ic.ok then return []
        if ic.present then item.itemCount = ic.value
        td = lnIntField(raw, "total_duration_s")
        if not td.ok then return []
        if td.present then item.totalDurationS = td.value
        ca = lnStrField(raw, "cover_artwork")
        if not ca.ok then return []
        if ca.present then item.coverArtwork = ca.value
        ua = lnStrField(raw, "updated_at")
        if not ua.ok then return []
        if ua.present then item.updatedAt = ua.value
        out.Push(item)
    end for
    return out
end function

' ------------------------------------------------------------ SearchRank

function seStripBracket(title as string) as string
    ' TRAILING_BRACKET: one trailing " (...)" group,
    ' with any spaces around it, is not part of the title
    t = hmTrim(title)
    if right(t, 1) <> ")" then return t
    openIdx = 0
    for i = len(t) - 1 to 1 step -1
        if mid(t, i, 1) = "("
            openIdx = i
            exit for
        end if
    end for
    if openIdx = 0 then return t
    ' the group must hold no ")" of its own (the regex's
    ' [^)]*), so a nested "(Part (2))" never strips
    inner = mid(t, openIdx + 1, len(t) - openIdx - 1)
    if instr(1, inner, ")") > 0 then return t
    return hmTrim(left(t, openIdx - 1))
end function

function seRankScore(title as string, query as string) as integer
    q = lcase(hmTrim(query))
    if q = "" or hmTrim(title) = "" then return 0
    low = lcase(seStripBracket(title))
    if low = q then return 100
    if left(low, len(q)) = q then return 85
    for each word in low.Split(" ")
        if left(word, len(q)) = q then return 70
    end for
    if instr(1, low, q) > 0 then return 50
    return 0
end function

function seRankTopScore(title as string, query as string) as integer
    ' an exact title for a query of up to four letters
    ' only counts as a start (SearchRank.topScore)
    s = seRankScore(title, query)
    if s = 100 and len(hmTrim(query)) <= 4 then return 85
    return s
end function

function seRank(items as object, query as string, titleField as string) as object
    ' best match first; equal scores keep shorter titles
    ' first, then the original order (SearchRank.rank)
    deco = []
    for each it in items
        title = ""
        if it.DoesExist(titleField) then title = it[titleField]
        deco.Push({ item: it, idx: deco.Count(), score: seRankScore(title, query), tlen: len(title) })
    end for
    sorted = seMergeSort(deco, "rank")
    out = []
    for each d in sorted
        out.Push(d.item)
    end for
    return out
end function

function seMergeSort(items as object, mode as string) as object
    n = items.Count()
    if n <= 1 then return items
    mid = n \ 2
    left = []
    right = []
    for i = 0 to n - 1
        if i < mid then left.Push(items[i]) else right.Push(items[i])
    end for
    left = seMergeSort(left, mode)
    right = seMergeSort(right, mode)
    out = []
    li = 0
    ri = 0
    while li < left.Count() and ri < right.Count()
        if seCmp(left[li], right[ri], mode) <= 0
            out.Push(left[li])
            li = li + 1
        else
            out.Push(right[ri])
            ri = ri + 1
        end if
    end while
    while li < left.Count()
        out.Push(left[li])
        li = li + 1
    end while
    while ri < right.Count()
        out.Push(right[ri])
        ri = ri + 1
    end while
    return out
end function

function seCmp(a as object, b as object, mode as string) as integer
    if mode = "rank"
        if a.score <> b.score
            if a.score > b.score then return -1
            return 1
        end if
        if a.tlen <> b.tlen
            if a.tlen < b.tlen then return -1
            return 1
        end if
        if a.idx < b.idx then return -1
        if a.idx > b.idx then return 1
        return 0
    end if
    return 0
end function

' ------------------------------------------------------------ LocalSearch

function seTokens(q as string) as object
    out = []
    for each t in q.Split(" ")
        if hmTrim(t) <> "" then out.Push(t)
    end for
    ' tabs and friends: the Android split is on \s+; the
    ' port's queries come from the on-screen keyboard,
    ' which produces spaces only
    return out
end function

function seCombinedText(fields as object) as string
    ' the one combined, lowercased string a query's
    ' tokens are tested against (LocalSearch.matches)
    return lcase(hmJoinParts(fields, " "))
end function

function seMatchesText(tokens as object, text as string) as boolean
    ' every token appears somewhere in the combined text
    if tokens.Count() = 0 then return false
    for each t in tokens
        if instr(1, text, t) = 0 then return false
    end for
    return true
end function

function seMatches(tokens as object, fields as object) as boolean
    ' every token appears somewhere in the combined,
    ' lowercased fields (LocalSearch.matches)
    return seMatchesText(tokens, seCombinedText(fields))
end function

' ------------------------------------------------------------ prebuilt search text

' Each item kind's combined search text, from exactly
' the fields the search used to join per query. The
' catalog kinds are built ONCE when the catalog is
' decoded (seBuildSearchIndex, run by the
' SearchBuildTask) and ridden on the item as
' searchText; a query is then an instr per token over
' a ready string instead of a rebuild per item per
' query. seLocalSearch falls back to these same
' builders for items that carry no stamp (the other
' sources, tests), so the two paths cannot drift.

function seMovieSearchText(mv as object) as string
    fields = [mv.title, mv.studio]
    if mv.year > 0 then fields.Push(iplIntStr(mv.year))
    fields.Push(hmJoinParts(mv.genres, " "))
    return seCombinedText(fields)
end function

function seShowSearchText(sh as object) as string
    fields = [sh.title, sh.network]
    if sh.year > 0 then fields.Push(iplIntStr(sh.year))
    fields.Push(hmJoinParts(sh.genres, " "))
    return seCombinedText(fields)
end function

function seYoutubeSearchText(v as object) as string
    return seCombinedText([v.title, v.channelTitle])
end function

function seChannelSearchText(ch as object) as string
    return seCombinedText([ch.name, "ch " + iplIntStr(ch.number), iplIntStr(ch.number), ch.programTitle])
end function

function seVideoPlaylistSearchText(p as object) as string
    return seCombinedText([p.name, p.description, "video playlist"])
end function

function seMusicPlaylistSearchText(p as object) as string
    return seCombinedText([p.name, "music playlist"])
end function

function sePodcastSearchText(p as object) as string
    return seCombinedText([p.title, p.author])
end function

function seBookSearchText(b as object) as string
    return seCombinedText([b.title, b.author])
end function

function seKindSearchText(it as object, kind as string) as string
    if kind = "movie" then return seMovieSearchText(it)
    if kind = "show" then return seShowSearchText(it)
    if kind = "channel" then return seChannelSearchText(it)
    if kind = "videoPlaylist" then return seVideoPlaylistSearchText(it)
    if kind = "musicPlaylist" then return seMusicPlaylistSearchText(it)
    if kind = "youtube" then return seYoutubeSearchText(it)
    if kind = "podcast" then return sePodcastSearchText(it)
    if kind = "book" then return seBookSearchText(it)
    return ""
end function

sub seBuildSearchIndex(catalog as object)
    ' stamp the decoded catalog's movies, shows and
    ' youtube items with their search text
    if catalog = invalid then return
    for each mv in catalog.movies
        mv.searchText = seMovieSearchText(mv)
    end for
    for each sh in catalog.shows
        sh.searchText = seShowSearchText(sh)
    end for
    for each v in catalog.youtube
        v.searchText = seYoutubeSearchText(v)
    end for
end sub

sub seStampChannelText(cands as object)
    ' stamp the guide-channel candidates (built with
    ' the catalog, in the SearchBuildTask)
    for each ch in cands
        ch.searchText = seChannelSearchText(ch)
    end for
end sub

function seDedupByTmdb(items as object) as object
    ' a film in two libraries is one result: distinctBy
    ' tmdbId, with the negative library id standing in
    ' when there is no tmdb id
    seen = {}
    out = []
    for each it in items
        key = it.tmdbId
        if key = 0 then key = -it.id
        ks = iplIntStr(key)
        if not seen.DoesExist(ks)
            seen[ks] = true
            out.Push(it)
        end if
    end for
    return out
end function

function seTake(items as object, n as integer) as object
    out = []
    for each it in items
        if out.Count() >= n then exit for
        out.Push(it)
    end for
    return out
end function

sub seTopKInsert(best as object, entry as object)
    ' insert keeping seRank's order (seCmp "rank":
    ' score desc, title length asc, scan order asc)
    insPos = best.Count()
    while insPos > 0 and seCmp(entry, best[insPos - 1], "rank") < 0
        insPos = insPos - 1
    end while
    best.Push(entry)
    for i = best.Count() - 1 to insPos + 1 step -1
        best[i] = best[i - 1]
    end for
    best[insPos] = entry
end sub

sub seTopKConsider(best as object, entry as object, dedup as boolean, cap as integer)
    ' Fold one hit into the running top-cap selection
    ' (best: decorated entries {item, idx, score, tlen,
    ' key} in seRank order). This replaces seRank's
    ' sort-everything-then-take: the comparator is a
    ' total order (idx breaks every tie), the cut only
    ' ever tightens as hits arrive, and an entry outside
    ' the cut can never re-enter — so the selection is
    ' exactly seTake(seRank(hits)) without the sort.
    ' With dedup (movies/shows), one slot per tmdb key
    ' is held by the better-ranked twin, replicating
    ' seDedupByTmdb AFTER the rank: a deduped twin
    ' never eats a slot a later hit should have had,
    ' and a better twin arriving later takes the slot
    ' over (the worse one could not have survived the
    ' dedupe anywhere in the final list).
    if dedup
        for i = 0 to best.Count() - 1
            if best[i].key = entry.key
                if seCmp(entry, best[i], "rank") < 0
                    best.Delete(i)
                    seTopKInsert(best, entry)
                end if
                return
            end if
        end for
    end if
    if best.Count() < cap
        seTopKInsert(best, entry)
        return
    end if
    if seCmp(entry, best[best.Count() - 1], "rank") < 0
        best.Delete(best.Count() - 1)
        seTopKInsert(best, entry)
    end if
end sub

function seScanKind(items as object, tokens as object, q as string, titleField as string, kind as string, cap as integer, dedup as boolean) as object
    ' one source's scan: match over the item's prebuilt
    ' searchText (built from the same fields when the
    ' item carries no stamp), rank-folding each hit
    ' into the bounded selection as it is found. idx
    ' counts hits only, in scan order — seRank's idx.
    best = []
    idx = 0
    for each it in items
        text = ""
        if it.DoesExist("searchText")
            text = it.searchText
        else
            text = seKindSearchText(it, kind)
        end if
        if seMatchesText(tokens, text)
            title = ""
            if it.DoesExist(titleField) then title = it[titleField]
            key = 0
            if dedup
                key = it.tmdbId
                if key = 0 then key = -it.id
            end if
            seTopKConsider(best, { item: it, idx: idx, score: seRankScore(title, q), tlen: len(title), key: key }, dedup, cap)
            idx = idx + 1
        end if
    end for
    out = []
    for each d in best
        out.Push(d.item)
    end for
    return out
end function

function seLocalSearch(sources as object, query as string) as object
    ' sources: {channels, videoPlaylists, musicPlaylists,
    ' movies, shows, youtube, podcasts, books} in the
    ' shapes the screen assembles (catalog entries from
    ' hmDecodeCatalog, channel hits from
    ' seChannelCandidates, playlist/sub/book AAs).
    q = lcase(hmTrim(query))
    out = { query: q, channels: [], videoPlaylists: [], musicPlaylists: [], movies: [], shows: [], youtube: [], podcasts: [], books: [] }
    if q = "" then return out
    tokens = seTokens(q)
    out.channels = seScanKind(sources.channels, tokens, q, "name", "channel", 24, false)
    out.videoPlaylists = seScanKind(sources.videoPlaylists, tokens, q, "name", "videoPlaylist", 16, false)
    out.musicPlaylists = seScanKind(sources.musicPlaylists, tokens, q, "name", "musicPlaylist", 16, false)
    out.movies = seScanKind(sources.movies, tokens, q, "title", "movie", 24, true)
    out.shows = seScanKind(sources.shows, tokens, q, "title", "show", 24, true)
    out.youtube = seScanKind(sources.youtube, tokens, q, "title", "youtube", 20, false)
    out.podcasts = seScanKind(sources.podcasts, tokens, q, "title", "podcast", 12, false)
    out.books = seScanKind(sources.books, tokens, q, "title", "book", 12, false)
    return out
end function

function seChannelCandidates(channels as object, nowSec as longinteger) as object
    ' the live-channel search candidates from the
    ' finished guide channels: a channel with nothing
    ' on never appears; the airing programme is the one
    ' containing now, else the first; progress through
    ' it is clamped so a nearly-done programme still
    ' shows a sliver (SearchScreen's channel hits)
    out = []
    for each ch in channels
        if ch.programs.Count() = 0
            ' no programmes: not a candidate
        else
            airing = utGuideCurrentProgram(ch, nowSec)
            if airing = invalid then airing = ch.programs[0]
            frac = 0.0
            span = airing.endSec - airing.startSec
            if span > 0
                ' through Double: LongInteger / corrupts
                frac = ((nowSec - airing.startSec) * 1.0) / span
                if frac < 0.03 then frac = 0.03
                if frac > 0.99 then frac = 0.99
            end if
            art = airing.artworkUrl
            if art = "" and ch.mosaic.Count() > 0 then art = ch.mosaic[0]
            out.Push({ name: ch.name, number: ch.number, programTitle: airing.title, channel: ch, airing: airing, progress: frac, artwork: art })
        end if
    end for
    return out
end function

function seChannelHandOff(base as string, channel as object, active as object, nowSec as longinteger) as object
    ' the search tune: utGuideVideoHandOff's shape with
    ' the search screen's queue of the next 10 (the
    ' guide's own tune takes 18)
    offsetMs = 0&
    if nowSec >= active.startSec and nowSec < active.endSec then offsetMs = (nowSec - active.startSec) * 1000&
    queue = []
    for each p in channel.programs
        if p.startSec >= active.endSec
            queue.Push(utGuideProgramPlayable(base, channel, p, 0&))
            if queue.Count() >= 10 then exit for
        end if
    end for
    return { primary: utGuideProgramPlayable(base, channel, active, offsetMs), queue: queue }
end function

' ------------------------------------------------------------ counts, tabs, top result

function seCounts(local as object, music as object, missing as object) as object
    mCount = 0
    if music <> invalid then mCount = music.artists.Count() + music.albums.Count() + music.songs.Count()
    total = local.channels.Count() + local.videoPlaylists.Count() + local.musicPlaylists.Count() + local.movies.Count() + local.shows.Count() + mCount + local.youtube.Count() + local.podcasts.Count() + local.books.Count() + missing.Count()
    return {
        channels: local.channels.Count(),
        playlists: local.videoPlaylists.Count() + local.musicPlaylists.Count(),
        movies: local.movies.Count(),
        shows: local.shows.Count(),
        music: mCount,
        youtube: local.youtube.Count(),
        podcasts: local.podcasts.Count(),
        books: local.books.Count(),
        request: missing.Count(),
        total: total
    }
end function

function seTabs(counts as object) as object
    ' the filter tabs, in SearchScreen's order, each
    ' present only with hits; the labels carry counts
    defs = [
        { key: "all", label: "All", count: counts.total },
        { key: "channels", label: "Live Channels", count: counts.channels },
        { key: "playlists", label: "Playlists", count: counts.playlists },
        { key: "movies", label: "Movies", count: counts.movies },
        { key: "tv", label: "TV", count: counts.shows },
        { key: "music", label: "Music", count: counts.music },
        { key: "youtube", label: "YouTube", count: counts.youtube },
        { key: "podcasts", label: "Podcasts", count: counts.podcasts },
        { key: "audiobooks", label: "Audiobooks", count: counts.books },
        { key: "request", label: "Request", count: counts.request }
    ]
    out = []
    for each d in defs
        if d.count > 0 then out.Push({ key: d.key, label: d.label + " " + iplIntStr(d.count), count: d.count })
    end for
    return out
end function

function seTopResult(local as object, music as object, query as string) as object
    ' the first hit of each row is a candidate; video
    ' gets +3, a song -3; the winner needs 50 (the
    ' screen locks it per query once focused — the lock
    ' is the screen's, the pick is this rule)
    cands = []
    if local.channels.Count() > 0
        ch = local.channels[0]
        cands.Push({ kind: "channel", label: "LIVE CHANNEL", title: ch.name, subtitle: "CH " + iplIntStr(ch.number) + " · On now: " + ch.programTitle, item: ch, score: seRankTopScore(ch.name, query) })
    end if
    if local.videoPlaylists.Count() > 0
        p = local.videoPlaylists[0]
        cands.Push({ kind: "videoPlaylist", label: "VIDEO PLAYLIST", title: p.name, subtitle: iplIntStr(p.itemCount) + " videos", item: p, score: seRankTopScore(p.name, query) })
    end if
    if local.musicPlaylists.Count() > 0
        p = local.musicPlaylists[0]
        cands.Push({ kind: "musicPlaylist", label: "MUSIC PLAYLIST", title: p.name, subtitle: iplIntStr(p.trackCount) + " tracks", item: p, score: seRankTopScore(p.name, query) })
    end if
    if local.movies.Count() > 0
        mv = local.movies[0]
        parts = []
        if mv.year > 0 then parts.Push(iplIntStr(mv.year))
        if mv.contentRating <> "" then parts.Push(mv.contentRating)
        if mv.rating >= 0 then parts.Push("★ " + hmFormatRating1(mv.rating))
        cands.Push({ kind: "movie", label: "MOVIE", title: mv.title, subtitle: hmJoinParts(parts, " · "), item: mv, score: seRankTopScore(mv.title, query) + 3 })
    end if
    if local.shows.Count() > 0
        sh = local.shows[0]
        parts = []
        if sh.year > 0 then parts.Push(iplIntStr(sh.year))
        if sh.episodeCount > 0 then parts.Push(iplIntStr(sh.episodeCount) + " episodes")
        if sh.network <> "" then parts.Push(sh.network)
        cands.Push({ kind: "show", label: "TV SHOW", title: sh.title, subtitle: hmJoinParts(parts, " · "), item: sh, score: seRankTopScore(sh.title, query) + 3 })
    end if
    if music <> invalid
        if music.artists.Count() > 0
            a = music.artists[0]
            cands.Push({ kind: "artist", label: "ARTIST", title: a.name, subtitle: iplIntStr(a.albumCount) + " albums", item: a, score: seRankTopScore(a.name, query) })
        end if
        if music.albums.Count() > 0
            a = music.albums[0]
            parts = []
            if a.artistName <> "" then parts.Push(a.artistName)
            if a.year > 0 then parts.Push(iplIntStr(a.year))
            cands.Push({ kind: "album", label: "ALBUM", title: a.title, subtitle: hmJoinParts(parts, " · "), item: a, score: seRankTopScore(a.title, query) })
        end if
        if music.songs.Count() > 0
            s = music.songs[0]
            parts = []
            if s.hasArtist then parts.Push(s.artistName)
            if s.hasAlbum then parts.Push(s.albumTitle)
            cands.Push({ kind: "song", label: "SONG", title: s.title, subtitle: hmJoinParts(parts, " · "), item: s, score: seRankTopScore(s.title, query) - 3 })
        end if
    end if
    best = invalid
    for each c in cands
        if best = invalid or c.score > best.score then best = c
    end for
    if best = invalid or best.score < 50 then return invalid
    return best
end function

function seSongPlayable(base as string, song as object) as object
    ' a search song row's tap: the song with the search
    ' screen's duration rule (a duration that reads as
    ' seconds becomes ms; anything else rides as-is)
    d = song.duration
    durMs = d
    if d >= 1& and d <= 9999& then durMs = d * 1000&
    art = ""
    if song.albumId >= 0 then art = hmAlbumArtwork(base, song.albumId)
    subTxt = "Unknown Artist"
    if song.hasArtist then subTxt = song.artistName
    parent = ""
    if song.albumId >= 0 then parent = iplIntStr(song.albumId)
    return muPlayable(base, song.idStr, song.title, subTxt, art, parent, durMs)
end function

' ------------------------------------------------------------ not in your library (UnownedSearch)

function seParseExtraTitle(raw as dynamic) as object
    ' ExtraTitle: title is required; a bad element fails
    ' the whole results decode (the screen's caller
    ' reads that as no missing results)
    if rkType(raw) <> "roAssociativeArray" then return invalid
    t = lnStrField(raw, "title")
    if not t.ok or not t.present then return invalid
    out = { title: t.value, tmdbId: 0, kind: "movie", poster: "", yearText: "", libraryId: -1 }
    ti = lnIntField(raw, "tmdb_id")
    if not ti.ok then return invalid
    if ti.present then out.tmdbId = ti.value
    k = lnStrField(raw, "kind")
    if not k.ok then return invalid
    if k.present then out.kind = k.value
    po = lnStrField(raw, "poster")
    if not po.ok then return invalid
    if po.present then out.poster = po.value
    out.yearText = vpYearText(raw, "year")
    li = lnIntField(raw, "library_id")
    if not li.ok then return invalid
    if li.present then out.libraryId = li.value
    return out
end function

function seParseMissing(data as dynamic) as object
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("results") or rkType(data.results) <> "roArray" then return out
    for each raw in data.results
        e = seParseExtraTitle(raw)
        if e = invalid then return []
        out.Push(e)
    end for
    return out
end function

function seMissingFilter(extras as object, ownedMovieTmdb as object, ownedShowTmdb as object) as object
    ' UnownedSearch.missing + notAlreadyFound: TMDB
    ' movies and shows the library doesn't have, first
    ' of each kind:id, minus anything the local hits
    ' already surfaced as owned
    seen = {}
    out = []
    for each e in extras
        if (e.kind = "movie" or e.kind = "show") and e.libraryId < 0 and e.tmdbId > 0 and hmTrim(e.title) <> ""
            key = e.kind + ":" + iplIntStr(e.tmdbId)
            if not seen.DoesExist(key)
                seen[key] = true
                owned = false
                if e.kind = "movie" and ownedMovieTmdb.DoesExist(iplIntStr(e.tmdbId)) then owned = true
                if e.kind = "show" and ownedShowTmdb.DoesExist(iplIntStr(e.tmdbId)) then owned = true
                if not owned then out.Push(e)
            end if
        end if
    end for
    return out
end function

' ------------------------------------------------------------ pasted links (MusicLinks + LinkCopy)

function seTrimLinkEnd(s as string) as string
    out = s
    while len(out) > 0
        last = right(out, 1)
        if last = "." or last = "," or last = ")" or last = "]" or last = "!" or last = "?" or last = ";" or last = ":"
            out = left(out, len(out) - 1)
        else
            exit while
        end if
    end while
    return out
end function

function seIsMusicHost(url as string) as boolean
    rest = url
    idx = instr(1, rest, "://")
    if idx > 0 then rest = mid(rest, idx + 3)
    host = rest
    for i = 1 to len(rest)
        ch = mid(rest, i, 1)
        if ch = "/" or ch = "?" or ch = ":"
            host = left(rest, i - 1)
            exit for
        end if
    end for
    host = lcase(host)
    hosts = ["spotify.com", "spotify.link", "music.apple.com", "itunes.apple.com", "tidal.com", "qobuz.com", "deezer.com", "deezer.page.link", "dzr.page.link", "youtube.com", "youtu.be", "music.youtube.com", "soundcloud.com", "bandcamp.com", "musicbrainz.org", "discogs.com", "song.link", "album.link", "odesli.co", "lnk.to"]
    for each h in hosts
        if host = h then return true
        if len(host) > len(h) and right(host, len(h) + 1) = "." + h then return true
    end for
    return false
end function

function seFindLink(text as string) as string
    ' MusicLinks.find: a spotify: URI first, then the
    ' first http(s) URL on a music host, its trailing
    ' sentence punctuation trimmed
    if hmTrim(text) = "" then return ""
    re = CreateObject("roRegex", "spotify:(track|album|artist|playlist):[A-Za-z0-9]+", "")
    hit = re.Match(text)
    if hit <> invalid and hit.Count() > 0 then return hit[0]
    low = lcase(text)
    scanPos = 1
    while scanPos <= len(text)
        i1 = instr(scanPos, low, "http://")
        i2 = instr(scanPos, low, "https://")
        start = 0
        if i1 > 0 and (i2 = 0 or i1 < i2) then start = i1
        if i2 > 0 and (i1 = 0 or i2 < i1) then start = i2
        if start = 0 then return ""
        ' the URL runs to the first space or <>"' char
        e = start
        while e <= len(text)
            ch = mid(text, e, 1)
            if ch = " " or ch = chr(9) or ch = chr(10) or ch = "<" or ch = ">" or ch = chr(34) or ch = "'"
                exit while
            end if
            e = e + 1
        end while
        url = seTrimLinkEnd(mid(text, start, e - start))
        if seIsMusicHost(url) then return url
        scanPos = e
    end while
    return ""
end function

function seIsLinkQuery(query as string) as boolean
    ' the whole query is a link: no whitespace anywhere,
    ' and find() hands the query itself back (modulo the
    ' trailing punctuation find trims)
    q = hmTrim(query)
    if q = "" then return false
    for i = 1 to len(q)
        ch = mid(q, i, 1)
        if ch = " " or ch = chr(9) or ch = chr(10) or ch = chr(13) then return false
    end for
    found = seFindLink(q)
    if found = q then return true
    return found = seTrimLinkEnd(q)
end function

function seLinkServiceName(raw as string) as string
    ' MusicLinks.serviceName: the part before any ":",
    ' trimmed and lowercased, mapped; anything else is
    ' itself with its first letter uppercased
    if raw = "" then return ""
    src = raw
    ci = instr(1, src, ":")
    if ci > 0 then src = left(src, ci - 1)
    src = lcase(hmTrim(src))
    if src = "" then return ""
    if src = "spotify" then return "Spotify"
    if src = "apple" or src = "applemusic" or src = "apple_music" or src = "itunes" then return "Apple Music"
    if src = "tidal" then return "Tidal"
    if src = "qobuz" then return "Qobuz"
    if src = "deezer" then return "Deezer"
    if src = "youtube" or src = "youtube_music" or src = "ytmusic" then return "YouTube"
    if src = "soundcloud" then return "SoundCloud"
    if src = "bandcamp" then return "Bandcamp"
    if src = "musicbrainz" then return "MusicBrainz"
    if src = "discogs" then return "Discogs"
    if src = "songlink" then return "song.link"
    return ucase(left(src, 1)) + mid(src, 2)
end function

function seLinkKindLabel(kind as string) as string
    if kind = "track" then return "Song"
    if kind = "album" then return "Album"
    if kind = "artist" then return "Artist"
    if kind = "playlist" then return "Playlist"
    return "Link"
end function

function seParseResolvedLink(data as dynamic) as object
    ' ResolvedLink: everything defaulted; the nested
    ' library/actions likewise. Nullable strings ride
    ' "", the nullable ids -1.
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    out = { available: false, error: "", kind: "", source: "", resolvedVia: "", title: "", artist: "", album: "", imageUrl: "", releaseDate: "", totalTracks: 0, library: { inLibrary: false, playable: false, trackId: -1, albumId: -1, artistId: -1, ownedTracks: 0, totalTracks: 0 }, actions: { playNow: false, openAlbum: false, openArtist: false, wishlist: false, downloadNow: false } }
    out.available = hmBoolOrDef(data.available, false)
    out.error = hmStrOrNull(data.error)
    out.kind = hmStrOrNull(data.kind)
    out.source = hmStrOrNull(data.source)
    out.resolvedVia = hmStrOrNull(data.resolved_via)
    out.title = hmPrimStr(data.title)
    out.artist = hmPrimStr(data.artist)
    out.album = hmPrimStr(data.album)
    out.imageUrl = hmStrOrNull(data.image_url)
    out.releaseDate = hmStrOrNull(data.release_date)
    out.totalTracks = hmIntOrDef(data.total_tracks, 0)
    if rkType(data.library) = "roAssociativeArray"
        lib = data.library
        out.library.inLibrary = hmBoolOrDef(lib.in_library, false)
        out.library.playable = hmBoolOrDef(lib.playable, false)
        out.library.trackId = hmIntOrDef(lib.track_id, -1)
        out.library.albumId = hmIntOrDef(lib.album_id, -1)
        out.library.artistId = hmIntOrDef(lib.artist_id, -1)
        out.library.ownedTracks = hmIntOrDef(lib.owned_tracks, 0)
        out.library.totalTracks = hmIntOrDef(lib.total_tracks, 0)
    end if
    if rkType(data.actions) = "roAssociativeArray"
        act = data.actions
        out.actions.playNow = hmBoolOrDef(act.play_now, false)
        out.actions.openAlbum = hmBoolOrDef(act.open_album, false)
        out.actions.openArtist = hmBoolOrDef(act.open_artist, false)
        out.actions.wishlist = hmBoolOrDef(act.wishlist, false)
        out.actions.downloadNow = hmBoolOrDef(act.download_now, false)
    end if
    return out
end function

function seLinkOwnership(link as object) as string
    lib = link.library
    if link.kind = "album" and lib.inLibrary and lib.totalTracks > lib.ownedTracks
        return iplIntStr(lib.ownedTracks) + " of " + iplIntStr(lib.totalTracks) + " songs here"
    end if
    if lib.inLibrary then return "In your library"
    return "Not in your library"
end function

function seLinkPlaysAlbum(link as object) as boolean
    return link.actions.playNow and link.library.trackId < 0 and link.library.albumId >= 0
end function

function seLinkArt(link as object, base as string) as string
    ' the card's art: the album's artwork when the link
    ' knows its album, else the link's own image
    if link.library.albumId >= 0 then return hmAlbumArtwork(base, link.library.albumId)
    return hmResolveArtwork(base, link.imageUrl)
end function

function seLinkEyebrow(link as object) as string
    ' "<Kind> from <Service>", the service half dropped
    ' when neither resolved_via nor source names one
    parts = [seLinkKindLabel(link.kind)]
    raw = link.resolvedVia
    if raw = "" then raw = link.source
    svc = seLinkServiceName(raw)
    if svc <> "" then parts.Push("from " + svc)
    return hmJoinParts(parts, " ")
end function

function seResolveBody(url as string) as string
    return "{""url"":" + vxEscapeJsonString(url) + "}"
end function

function seLinkActionBody(action as string, url as string) as string
    return "{""action"":" + vxEscapeJsonString(action) + ",""url"":" + vxEscapeJsonString(url) + "}"
end function

function seParseLinkActionResult(data as dynamic) as object
    out = { success: false, added: 0, updated: 0, total: 0 }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    out.success = hmBoolOrDef(data.success, false)
    out.added = hmIntOrDef(data.added, 0)
    out.updated = hmIntOrDef(data.updated, 0)
    out.total = hmIntOrDef(data.total, 0)
    return out
end function

function seLinkQueued(action as string, added as integer, updated as integer, total as integer) as string
    ' LinkCopy.queued: the words after an add or a
    ' download
    songs = "the song"
    if total <> 1 then songs = iplIntStr(total) + " songs"
    if action = "download" and added + updated > 0 then return "Downloading " + songs + " now"
    if action = "download" then return "Already on its way"
    if added > 0 and added = total then return "Added " + songs + " to your wishlist"
    if added > 0 then return "Added " + iplIntStr(added) + " of " + iplIntStr(total) + " to your wishlist"
    return "Already on your wishlist"
end function

' ------------------------------------------------------------ recent searches

function seHistoryAdd(history as object, query as string) as object
    ' newest first, case-insensitive dedupe, capped at
    ' 8; a query under 2 chars is never remembered
    q = hmTrim(query)
    out = []
    if len(q) >= 2 then out.Push(q)
    ' "bl", "blu", "blue", "bluey" is one search, looked at on the way: the
    ' ones just before that this one starts with make room for it
    onTheWay = true
    for each h in history
        if onTheWay then onTheWay = len(q) >= len(h) and lcase(left(q, len(h))) = lcase(h)
        if not onTheWay and lcase(h) <> lcase(q) then out.Push(h)
        if out.Count() >= 8 then exit for
    end for
    return out
end function

function seHistorySerialize(history as object) as string
    return hmJoinParts(history, chr(10))
end function

function seHistoryParse(raw as string) as object
    out = []
    if raw = "" then return out
    for each line in raw.Split(chr(10))
        if hmTrim(line) <> "" then out.Push(line)
    end for
    return out
end function

' ------------------------------------------------------------ http error words (PlayerApiClient)

function seHttpErrorText(httpCode as integer, responseBody as string) as string
    ' executeSaying(useErrorField = true): the body's
    ' error text when the server sent one, else
    ' "Server returned HTTP <code>"
    if left(responseBody, 1) = "{"
        parsed = ParseJson(responseBody)
        if parsed <> invalid and rkType(parsed) = "roAssociativeArray"
            e = parsed.error
            if rkType(e) = "String" or rkType(e) = "roString"
                ' "device_not_allowed" is a name for a machine
                if e <> "" and instr(1, e, "_") = 0 then return e
            else if rkType(e) = "roAssociativeArray"
                if rkType(e.message) = "String" or rkType(e.message) = "roString"
                    if e.message <> "" then return e.message
                end if
            end if
            if rkType(parsed.message) = "String" or rkType(parsed.message) = "roString"
                if parsed.message <> "" then return parsed.message
            end if
        end if
    end if
    return "Server returned HTTP " + iplIntStr(httpCode)
end function

function seLinksMissing(httpCode as integer, errorText as string) as boolean
    ' linksMissing: a server from before links answers
    ' 404 / 405, or the device gate refuses the route
    if httpCode = 404 or httpCode = 405 then return true
    if instr(1, lcase(errorText), "paired devices can't use this") > 0 then return true
    return false
end function

function seTextChanged(query as string, text as string) as object
    ' SearchField.onValueChange (GuideWatchlistWatching
    ' Screens.kt): EVERY text change sets the query AND
    ' resets the filter to "all" — typing out of a
    ' filtered view lands back on the full results.
    ' Answers invalid when the text didn't change.
    if text = query then return invalid
    return { query: text, filter: "all" }
end function

function seFallbackStart() as object
    ' the quick-search failure fallback's landing sheet:
    ' one flag per page fetch (artists / albums / songs)
    return { artists: false, albums: false, songs: false }
end function

function seFallbackLanded(state as object, base as string) as boolean
    ' Marks one fallback page as landed (success OR
    ' failure — Android's await lands either way) and
    ' answers whether all three are in. The fallback
    ' emits ONE combined result at that moment
    ' (GuideWatchlistWatchingScreens.kt: the three page
    ' fetches run as asyncs in one coroutineScope and
    ' the copy lands whole), never a partial rebuild.
    if state = invalid then return false
    if base = "musica" then state.artists = true
    if base = "musicb" then state.albums = true
    if base = "musicc" then state.songs = true
    return state.artists and state.albums and state.songs
end function
