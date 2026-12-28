' listeninglogic.brs — pure logic for the listening milestone:
' YouTube, podcasts and audiobooks. Parsers for the listening
' envelopes, the book / podcast shelf derivations, the YouTube
' page shelves and channel seasons, the request wire, and the
' play payloads. No SceneGraph, no network, no clock of its own:
' screens hand it parsed JSON, base URLs and timestamps, it
' hands back plain data (tests/test_listening.brs).
'
' TRANSLATION (method rule, Dec 10, 2026): a function-by-function
' translation of the Android code at main
' dece11dcae117ae8aa5eea50adb793068583615a (0.8.4):
'   android/core/player/.../PlayerModels.kt (YtChannel, YtVideo,
'     YtOverviewResponse, YtChannelDetailResponse, PodcastSub,
'     PodcastEpisode, PodcastShow, OwnedBook, BookAbout /
'     BookStory / BookListenerRating, VideoChapter, ytProgress,
'     ytMarkWords, ProgressRow)
'   android/core/player/.../ListeningShelf.kt (BookShelf,
'     PodcastShelf)
'   android/core/player/.../PageShelves.kt (youtube(),
'     publishedMs, SHELF_SIZE = 24)
'   android/core/player/.../PlayerApiClient.kt (fetchBookChapters'
'     parseChapters, fetchVideoRequestOptions, requestYoutubeVideo
'     + postVideoRequest, podcastAudioUrl, streamUrl,
'     fetchWatchedIds, fetchPodcastSubs, fetchAudiobooks,
'     fetchPodcastShow)
'   android/app/.../player/YouTubePodcastAudiobookScreens.kt
'     (YouTubeScreen: videos list, byChannel, categories, thumbOf)
'   android/app/.../player/ListeningScreens.kt (bookLine,
'     compactCount, PodcastText, episodePlayable, bookPlayable,
'     the AudiobooksScreen sort orders, AudiobookDetailScreen's
'     currentChapter)
'   android/app/.../player/YoutubeChannelParts.kt
'     (ytChannelSeasons, ytSeason, ytInitialResult, ytWantedAfter,
'     ytRequestLabel, ytRequestDone)
'   android/app/.../player/YoutubeWatchedParts.kt (ytChannelLine,
'     ytUnwatchedIds)
'   android/app/.../player/TvYoutubeChannelDetail.kt
'     (nextYtVideo, ytClock, ytViews)
'   android/app/.../player/ResumeControls.kt (resumeAt,
'     startOverFrom)
' Divergences from the Kotlin are marked DIVERGENCE at the site.
'
' AA conventions match homelogic.brs: absent strings "", absent
' numerics -1 / -1.0 (a nullable progress bar is -1.0), absent
' objects invalid. A required field missing or mistyped drops
' the item (or fails the envelope where Android's decode would
' throw). Watch out: no comment lines inside AA literals in
' this file (the desktop brs interpreter silently corrupts a
' literal that contains one).

' ------------------------------------------------------------ small helpers

function lnIntStr(v as integer) as string
    ' iplIntStr for possibly-negative values.
    if v < 0 then return "-" + iplIntStr(-v)
    return iplIntStr(v)
end function

function lnOneDecimal(x as float) as string
    ' Kotlin "%.1f" (Formatter rounds half-up) for the
    ' non-negative magnitudes ytViews / compactCount format,
    ' with a trailing ".0" stripped (their .replace call).
    scaled = int(x * 10.0 + 0.5)
    whole = scaled \ 10
    frac = scaled mod 10
    if frac = 0 then return iplIntStr(whole)
    return iplIntStr(whole) + "." + iplIntStr(frac)
end function

function lnIsStr(v as dynamic) as boolean
    if v = invalid then return false
    t = rkType(v)
    return t = "String" or t = "roString"
end function

function lnStrictInt(v as dynamic) as dynamic
    ' A plain kotlinx Int read: a JSON number with no
    ' fraction. Numeric text fails, a fractional number
    ' fails instead of truncating (muStrictInt's shape,
    ' minus its numeric-text pass).
    if v = invalid then return invalid
    t = rkType(v)
    if t = "Integer" then return v
    if t = "LongInteger" then return int(v)
    if t = "Float" or t = "Double"
        if v = int(v) then return int(v)
        return invalid
    end if
    return invalid
end function

function lnStrictDouble(v as dynamic) as dynamic
    ' A plain kotlinx Double / Long read: JSON numbers
    ' only; numeric text and booleans fail.
    if v = invalid then return invalid
    t = rkType(v)
    if t = "Integer" or t = "LongInteger" then return v * 1.0
    if t = "Float" or t = "Double" then return v
    return invalid
end function

' lnStrField, but a number is read as its json text (kotlinx isLenient)
function lnLenientStrField(raw as object, key as string) as object
    out = lnStrField(raw, key)
    if out.ok then return out
    v = raw[key]
    t = rkType(v)
    if t = "Integer" or t = "LongInteger" or t = "Float" or t = "Double"
        return { ok: true, present: true, value: FormatJSON(v) }
    end if
    return out
end function

function lnStrField(raw as object, key as string) as object
    ' {ok, present, value} for a kotlinx String field:
    ' absent or null is not present; a present value must
    ' be a real string — present-but-empty IS a value
    ' (a required string survives it, a ?: chain keeps it).
    out = { ok: true, present: false, value: "" }
    if not raw.DoesExist(key) then return out
    v = raw[key]
    if v = invalid then return out
    if lnIsStr(v)
        out.present = true
        out.value = v
        return out
    end if
    out.ok = false
    return out
end function

function lnIntField(raw as object, key as string) as object
    ' {ok, present, value} for a kotlinx Int field.
    out = { ok: true, present: false, value: 0 }
    if not raw.DoesExist(key) then return out
    v = raw[key]
    if v = invalid then return out
    r = lnStrictInt(v)
    if r = invalid
        out.ok = false
        return out
    end if
    out.present = true
    out.value = r
    return out
end function

function lnDoubleField(raw as object, key as string) as object
    ' {ok, present, value} for a kotlinx Double / Long
    ' field (the value rides as a Double).
    out = { ok: true, present: false, value: 0.0 }
    if not raw.DoesExist(key) then return out
    v = raw[key]
    if v = invalid then return out
    r = lnStrictDouble(v)
    if r = invalid
        out.ok = false
        return out
    end if
    out.present = true
    out.value = r
    return out
end function

function lnBoolField(raw as object, key as string) as object
    ' {ok, present, value} for a kotlinx Boolean field:
    ' only a JSON boolean reads; a 1 or "true" text fails
    ' the decode, as it does in kotlinx.
    out = { ok: true, present: false, value: false }
    if not raw.DoesExist(key) then return out
    v = raw[key]
    if v = invalid then return out
    if rkType(v) = "Boolean"
        out.present = true
        out.value = v
        return out
    end if
    out.ok = false
    return out
end function

function lnLenientDouble(v as dynamic) as dynamic
    ' LenientDoubleSerializer (FlexibleNumbers.kt): a number,
    ' or a string whose whole text is a number, else whose
    ' leading number reads. Returns a Double or invalid.
    if v = invalid then return invalid
    t = rkType(v)
    if t = "Integer" or t = "LongInteger" then return v * 1.0
    if t = "Float" or t = "Double" then return v
    if t = "Boolean" then return invalid
    if t = "String" or t = "roString"
        s = hmTrim(v)
        if s = "" then return invalid
        dv = muKotlinDouble(s)
        if dv <> invalid then return dv
        ' the leading number: optional '-', a digit, then
        ' digits and commas, then an optional fraction
        i = 1
        if left(s, 1) = "-" then i = 2
        if i > len(s) then return invalid
        c = mid(s, i, 1)
        if c < "0" or c > "9" then return invalid
        num = ""
        if i = 2 then num = "-"
        seenDot = false
        while i <= len(s)
            c = mid(s, i, 1)
            if c >= "0" and c <= "9"
                num = num + c
            else if c = ","
                ' stripped, part of the number run
            else if c = "." and not seenDot
                nxt = mid(s, i + 1, 1)
                if nxt < "0" or nxt > "9" then exit while
                seenDot = true
                num = num + c
            else
                exit while
            end if
            i = i + 1
        end while
        if num = "" or num = "-" then return invalid
        return val(num)
    end if
    return invalid
end function

function lnDoubleOrInvalid(v as dynamic) as dynamic
    ' JsonPrimitive.content.toDoubleOrNull() (parseChapters'
    ' start / end read): a number, or numeric text in Kotlin's
    ' full Double grammar. Returns a Double or invalid.
    if v = invalid then return invalid
    t = rkType(v)
    if t = "Integer" or t = "LongInteger" then return v * 1.0
    if t = "Float" or t = "Double" then return v
    if t = "String" or t = "roString" then return muKotlinDouble(hmTrim(v))
    return invalid
end function

function lnMsFromSeconds(x as float) as longinteger
    ' (seconds * 1000).toLong(): truncation toward zero.
    ' Converted through int() rather than muToLong: the
    ' desktop harness's interpreter rejects muToLong's
    ' Double return conversion (real firmware accepts it),
    ' and a chapter start past 2^31 ms is 24 days in.
    return int(x * 1000.0) * 1&
end function

function lnDistinctById(videos as object) as object
    seen = {}
    out = []
    for each v in videos
        if not seen.DoesExist(v.id)
            seen[v.id] = true
            out.Push(v)
        end if
    end for
    return out
end function

' ------------------------------------------------------------ a stable merge sort
' lnStableSort wraps each item with its input index and merge
' sorts the wrappers; lnCmpW compares by mode, the index breaks
' ties (Kotlin's sorted* are stable).

sub lnSortRange(items as object, lo as integer, hi as integer, mode as string)
    if hi - lo < 1 then return
    midIdx = (lo + hi) \ 2
    lnSortRange(items, lo, midIdx, mode)
    lnSortRange(items, midIdx + 1, hi, mode)
    leftHalf = []
    for i = lo to midIdx
        leftHalf.Push(items[i])
    end for
    rightHalf = []
    for i = midIdx + 1 to hi
        rightHalf.Push(items[i])
    end for
    li = 0
    ri = 0
    k = lo
    while li < leftHalf.Count() and ri < rightHalf.Count()
        if lnCmpW(leftHalf[li], rightHalf[ri], mode) <= 0
            items[k] = leftHalf[li]
            li = li + 1
        else
            items[k] = rightHalf[ri]
            ri = ri + 1
        end if
        k = k + 1
    end while
    while li < leftHalf.Count()
        items[k] = leftHalf[li]
        li = li + 1
        k = k + 1
    end while
    while ri < rightHalf.Count()
        items[k] = rightHalf[ri]
        ri = ri + 1
        k = k + 1
    end while
end sub

function lnStableSort(items as object, mode as string) as object
    wrapped = []
    for i = 0 to items.Count() - 1
        wrapped.Push({ v: items[i], idx: i, k: "" })
    end for
    if wrapped.Count() > 1 then lnSortRange(wrapped, 0, wrapped.Count() - 1, mode)
    out = []
    for each w in wrapped
        out.Push(w.v)
    end for
    return out
end function

function lnCmpW(a as object, b as object, mode as string) as integer
    c = 0
    va = a.v
    vb = b.v
    if mode = "chapterStart"
        if va.startMs < vb.startMs then c = -1 else if va.startMs > vb.startMs then c = 1
    else if mode = "epochDesc"
        if va.epochSec > vb.epochSec then c = -1 else if va.epochSec < vb.epochSec then c = 1
    else if mode = "viewsDesc"
        if va.views > vb.views then c = -1 else if va.views < vb.views then c = 1
    else if mode = "addedDesc"
        c = -vxStrCodePointCompare(va.importedAt, vb.importedAt)
    else if mode = "pubAsc"
        c = vxStrCodePointCompare(va.publishedAt, vb.publishedAt)
    else if mode = "pubDesc"
        c = -vxStrCodePointCompare(va.publishedAt, vb.publishedAt)
    else if mode = "reading"
        c = lnReadingCmp(va, vb)
    else if mode = "titleSort"
        c = vxStrCodePointCompare(lnBookTitleKey(va), lnBookTitleKey(vb))
    else if mode = "authorSort"
        c = vxStrCodePointCompare(lcase(va.author), lcase(vb.author))
        if c = 0 then c = vxStrCodePointCompare(lcase(va.title), lcase(vb.title))
    else if mode = "seriesMax"
        ' the wrapper key carries the series' newest importedAt
        c = -vxStrCodePointCompare(a.k, b.k)
    end if
    if c <> 0 then return c
    if a.idx < b.idx then return -1
    if a.idx > b.idx then return 1
    return 0
end function

function lnReadingCmp(a as object, b as object) as integer
    ' BookShelf's READING order: unnumbered last, then the
    ' sequence number, then the lowercase title.
    na = lnSequenceNumber(a.seriesSequence)
    nb = lnSequenceNumber(b.seriesSequence)
    aNone = 0
    bNone = 0
    if not na.has then aNone = 1
    if not nb.has then bNone = 1
    if aNone <> bNone
        if aNone < bNone then return -1
        return 1
    end if
    av = 0.0
    bv = 0.0
    if na.has then av = na.value
    if nb.has then bv = nb.value
    if av < bv then return -1
    if av > bv then return 1
    return vxStrCodePointCompare(lcase(a.title), lcase(b.title))
end function

function lnBookTitleKey(book as object) as string
    ' the "title" sort's key: lowercase, a leading "the " gone.
    t = lcase(book.title)
    if left(t, 4) = "the " then t = mid(t, 5)
    return t
end function

' ------------------------------------------------------------ YouTube parsers (PlayerModels.kt)

function lnParseYtChannel(raw as dynamic) as object
    ' YtChannel: id and title are required Strings (a
    ' present-but-empty one survives; absent / null /
    ' wrong-typed fails, as kotlinx's decode does). The
    ' typed fields read strictly (lnIntField / lnBoolField).
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    idF = lnStrField(raw, "id")
    titleF = lnStrField(raw, "title")
    if not idF.ok or not idF.present or not titleF.ok or not titleF.present then return invalid
    handleF = lnStrField(raw, "handle")
    avatarF = lnStrField(raw, "avatar")
    bannerF = lnStrField(raw, "banner")
    descF = lnStrField(raw, "description")
    if not handleF.ok or not avatarF.ok or not bannerF.ok or not descF.ok then return invalid
    followedF = lnBoolField(raw, "followed")
    dlF = lnIntField(raw, "downloaded_count")
    vcF = lnIntField(raw, "video_count")
    unwF = lnIntField(raw, "unwatched_count")
    if not followedF.ok or not dlF.ok or not vcF.ok or not unwF.ok then return invalid
    unwVal = -1
    if unwF.present then unwVal = unwF.value
    return {
        id: idF.value,
        title: titleF.value,
        handle: handleF.value,
        avatar: avatarF.value,
        banner: bannerF.value,
        description: descF.value,
        followed: followedF.value,
        downloadedCount: dlF.value,
        videoCount: vcF.value,
        unwatchedCount: unwVal,
        hasUnwatched: unwF.present
    }
end function

function lnYtChannelBadge(ch as object) as string
    ' YtChannel.unwatchedBadge: nothing when the count is
    ' absent or spent, "999+" past three digits.
    if not ch.hasUnwatched then return ""
    if ch.unwatchedCount <= 0 then return ""
    if ch.unwatchedCount > 999 then return "999+"
    return iplIntStr(ch.unwatchedCount)
end function

function lnYtChannelAllWatched(ch as object) as boolean
    ' YtChannel.allWatched.
    if not ch.hasUnwatched then return false
    return ch.unwatchedCount = 0 and (ch.videoCount > 0 or ch.downloadedCount > 0)
end function

function lnParseYtVideo(raw as dynamic) as object
    ' YtVideo: id and title are required Strings (present-
    ' but-empty survives). views is a Long? on the wire; it
    ' rides as a Double here (the port's one numeric shape
    ' for it, as in hmDecodeYoutube). Typed fields read
    ' strictly. channel_id also carries hasChannelId: a
    ' present-but-empty id is a value Kotlin's ?: keeps,
    ' an absent one is null (the video-request wire reads
    ' the distinction).
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    idF = lnStrField(raw, "id")
    titleF = lnStrField(raw, "title")
    if not idF.ok or not idF.present or not titleF.ok or not titleF.present then return invalid
    chIdF = lnStrField(raw, "channel_id")
    chTitleF = lnStrField(raw, "channel_title")
    thumbF = lnStrField(raw, "thumbnail")
    pubF = lnStrField(raw, "published_at")
    wantedF = lnStrField(raw, "wanted")
    if not chIdF.ok or not chTitleF.ok or not thumbF.ok or not pubF.ok or not wantedF.ok then return invalid
    durF = lnIntField(raw, "duration_seconds")
    viewsF = lnDoubleField(raw, "views")
    posF = lnDoubleField(raw, "position_seconds")
    dlF = lnBoolField(raw, "downloaded")
    watchedF = lnBoolField(raw, "watched")
    if not durF.ok or not viewsF.ok or not posF.ok or not dlF.ok or not watchedF.ok then return invalid
    durVal = -1
    if durF.present then durVal = durF.value
    viewsVal = -1.0
    if viewsF.present then viewsVal = viewsF.value
    posVal = 0.0
    if posF.present then posVal = posF.value
    return {
        id: idF.value,
        title: titleF.value,
        channelId: chIdF.value,
        hasChannelId: chIdF.present,
        channelTitle: chTitleF.value,
        thumbnail: thumbF.value,
        durationSeconds: durVal,
        publishedAt: pubF.value,
        downloaded: dlF.value,
        views: viewsVal,
        wanted: wantedF.value,
        positionSeconds: posVal,
        watched: watchedF.value,
        progress: lnYtProgress(posVal, durVal, watchedF.value)
    }
end function

function lnParseYtVideoList(raw as dynamic) as object
    ' A List<YtVideo> decode is all-or-nothing, like
    ' kotlinx's decodeFromString: one malformed item
    ' fails the whole list (invalid). An absent list is
    ' the model's empty default.
    out = []
    if raw = invalid then return out
    if rkType(raw) <> "roArray" then return invalid
    for each el in raw
        v = lnParseYtVideo(el)
        if v = invalid then return invalid
        out.Push(v)
    end for
    return out
end function

function lnParseYtOverview(data as dynamic) as object
    ' YtOverviewResponse + YouTubeScreen's own list:
    ' downloadedVideos falls back downloads -> the legacy
    ' list's downloaded -> the legacy list whole; the screen's
    ' videos are (downloadedVideos + latest) by id.
    out = { channels: [], downloads: [], latest: [], legacy: [], downloadedVideos: [], allVideos: [], videos: [] }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    ' every list in the response decodes all-or-nothing:
    ' one malformed channel or video fails the whole
    ' overview (invalid), as decodeFromString would
    if data.DoesExist("channels") and data.channels <> invalid
        if rkType(data.channels) <> "roArray" then return invalid
        for each raw in data.channels
            ch = lnParseYtChannel(raw)
            if ch = invalid then return invalid
            out.channels.Push(ch)
        end for
    end if
    out.downloads = lnParseYtVideoList(data.downloads)
    if out.downloads = invalid then return invalid
    out.latest = lnParseYtVideoList(data.latest)
    if out.latest = invalid then return invalid
    out.legacy = lnParseYtVideoList(data.videos)
    if out.legacy = invalid then return invalid
    dl = out.downloads
    if dl.Count() = 0
        legacyDl = []
        for each v in out.legacy
            if v.downloaded then legacyDl.Push(v)
        end for
        if legacyDl.Count() > 0 then dl = legacyDl else dl = out.legacy
    end if
    out.downloadedVideos = dl
    all = []
    for each v in out.downloads
        all.Push(v)
    end for
    for each v in out.latest
        all.Push(v)
    end for
    for each v in out.legacy
        all.Push(v)
    end for
    out.allVideos = lnDistinctById(all)
    scr = []
    for each v in dl
        scr.Push(v)
    end for
    for each v in out.latest
        scr.Push(v)
    end for
    out.videos = lnDistinctById(scr)
    return out
end function

function lnParseYtChannelPage(data as dynamic) as object
    ' YtChannelDetailResponse: the channel may be absent
    ' (invalid here); the videos decode on their own.
    out = { channel: invalid, videos: [] }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    ' a present channel that fails its decode, or one
    ' malformed video, fails the whole response (invalid)
    if data.DoesExist("channel") and data.channel <> invalid
        out.channel = lnParseYtChannel(data.channel)
        if out.channel = invalid then return invalid
    end if
    out.videos = lnParseYtVideoList(data.videos)
    if out.videos = invalid then return invalid
    return out
end function

' ------------------------------------------------------------ podcast parsers

function lnParsePodcastSub(raw as dynamic) as object
    ' PodcastSub: id, feed_url and title are required
    ' (present-but-empty strings survive; the id reads
    ' strictly). author carries hasAuthor: the detail
    ' hero's (sub.author ?: show.author) chain reads the
    ' distinction.
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    idF = lnIntField(raw, "id")
    if not idF.ok or not idF.present then return invalid
    feedF = lnStrField(raw, "feed_url")
    titleF = lnStrField(raw, "title")
    if not feedF.ok or not feedF.present or not titleF.ok or not titleF.present then return invalid
    authorF = lnStrField(raw, "author")
    artF = lnStrField(raw, "artwork_url")
    descF = lnStrField(raw, "description")
    if not authorF.ok or not artF.ok or not descF.ok then return invalid
    countF = lnIntField(raw, "episode_count")
    if not countF.ok then return invalid
    countVal = -1
    if countF.present then countVal = countF.value
    return {
        id: idF.value,
        idStr: hmIdStr(idF.value),
        feedUrl: feedF.value,
        title: titleF.value,
        author: authorF.value,
        hasAuthor: authorF.present,
        artworkUrl: artF.value,
        episodeCount: countVal,
        description: descF.value
    }
end function

function lnParsePodcastSubs(data as dynamic) as object
    ' fetchPodcastSubs' envelope: {podcasts: [...]}. The
    ' list decodes all-or-nothing: one malformed sub
    ' fails the whole fetch (invalid).
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    if not data.DoesExist("podcasts") or data.podcasts = invalid then return out
    if rkType(data.podcasts) <> "roArray" then return invalid
    for each raw in data.podcasts
        s = lnParsePodcastSub(raw)
        if s = invalid then return invalid
        out.Push(s)
    end for
    return out
end function

function lnParsePodcastEpisode(raw as dynamic) as object
    ' PodcastEpisode: title is the only required field. guid
    ' and enclosureUrl also carry has* flags: Kotlin's ?:
    ' chain in episodeKey falls through only on null, and a
    ' present-but-empty guid IS the key, so the port must
    ' remember the distinction (artworkUrl rides the same
    ' way for episodePlayable's ?:).
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    titleF = lnStrField(raw, "title")
    if not titleF.ok or not titleF.present then return invalid
    guidF = lnStrField(raw, "guid")
    encF = lnStrField(raw, "enclosure_url")
    pubF = lnStrField(raw, "pub_date")
    descF = lnStrField(raw, "description")
    artF = lnStrField(raw, "artwork_url")
    if not guidF.ok or not encF.ok or not pubF.ok or not descF.ok or not artF.ok then return invalid
    durF = lnIntField(raw, "duration_seconds")
    dlF = lnBoolField(raw, "downloaded")
    if not durF.ok or not dlF.ok then return invalid
    durVal = -1
    if durF.present then durVal = durF.value
    return {
        guid: guidF.value,
        hasGuid: guidF.present,
        title: titleF.value,
        enclosureUrl: encF.value,
        hasEnclosure: encF.present,
        pubDate: pubF.value,
        durationSeconds: durVal,
        description: descF.value,
        artworkUrl: artF.value,
        hasArtwork: artF.present,
        downloaded: dlF.value
    }
end function

function lnParsePodcastShow(data as dynamic) as object
    ' fetchPodcastShow's envelope: {show: {...}}. A missing
    ' show is an error on Android (it throws), so invalid.
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    if not data.DoesExist("show") or rkType(data.show) <> "roAssociativeArray" then return invalid
    raw = data.show
    ' PodcastShow's fields read strictly; author /
    ' description / artworkUrl also carry has* flags —
    ' the detail hero chains on presence (?:), not on
    ' emptiness. The episodes list is all-or-nothing.
    titleF = lnStrField(raw, "title")
    authorF = lnStrField(raw, "author")
    descF = lnStrField(raw, "description")
    artF = lnStrField(raw, "artwork_url")
    feedF = lnStrField(raw, "feed_url")
    if not titleF.ok or not authorF.ok or not descF.ok or not artF.ok or not feedF.ok then return invalid
    eps = []
    if raw.DoesExist("episodes") and raw.episodes <> invalid
        if rkType(raw.episodes) <> "roArray" then return invalid
        for each el in raw.episodes
            ep = lnParsePodcastEpisode(el)
            if ep = invalid then return invalid
            eps.Push(ep)
        end for
    end if
    return {
        title: titleF.value,
        author: authorF.value,
        hasAuthor: authorF.present,
        description: descF.value,
        hasDescription: descF.present,
        artworkUrl: artF.value,
        hasArtwork: artF.present,
        feedUrl: feedF.value,
        episodes: eps
    }
end function

' ------------------------------------------------------------ audiobook parsers

function lnParseBook(raw as dynamic) as object
    ' OwnedBook: asin and title are required.
    ' runtime_minutes is a LenientInt on the wire.
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    asinF = lnStrField(raw, "asin")
    titleF = lnStrField(raw, "title")
    if not asinF.ok or not asinF.present or not titleF.ok or not titleF.present then return invalid
    authorF = lnStrField(raw, "author")
    narratorF = lnStrField(raw, "narrator")
    seriesF = lnStrField(raw, "series_title")
    coverF = lnStrField(raw, "cover_url")
    ' lenient, as Android's Json reads them: the server sends imported_at
    ' as a number (a REAL column), which the strict read refused, and one
    ' refused field fails the whole list: the Audiobooks page said
    ' "Couldn't load your audiobooks" over a good answer (Dec 12 2026)
    seqF = lnLenientStrField(raw, "series_sequence")
    importedF = lnLenientStrField(raw, "imported_at")
    if not authorF.ok or not narratorF.ok or not seriesF.ok or not coverF.ok or not seqF.ok or not importedF.ok then return invalid
    asin = asinF.value
    title = titleF.value
    ' The lenient read truncates toward zero, so a numeric
    ' wire value is pre-truncated to an Integer before
    ' muLenientLong sees it: identical results, and the
    ' desktop harness's muToLong (whose Double return
    ' conversion it rejects) stays out of the path.
    rtRaw = raw.runtime_minutes
    rtDbl = lnLenientDouble(rtRaw)
    if rtDbl <> invalid
        if rtDbl > 2147483647.0 then rtDbl = 2147483647.0
        if rtDbl < -2147483648.0 then rtDbl = -2147483648.0
        rtRaw = int(rtDbl)
    end if
    runtime = muLenientLong(rtRaw)
    runtimeVal = -1
    if runtime <> invalid then runtimeVal = int(runtime)
    return {
        asin: asin,
        title: title,
        author: authorF.value,
        narrator: narratorF.value,
        seriesTitle: seriesF.value,
        runtimeMinutes: runtimeVal,
        coverUrl: coverF.value,
        seriesSequence: seqF.value,
        importedAt: importedF.value
    }
end function

function lnParseBookList(raw as dynamic) as object
    ' A List<OwnedBook> decode is all-or-nothing: one
    ' malformed book fails the whole list (invalid). An
    ' absent list is the model's empty default.
    out = []
    if raw = invalid then return out
    if rkType(raw) <> "roArray" then return invalid
    for each el in raw
        b = lnParseBook(el)
        if b = invalid then return invalid
        out.Push(b)
    end for
    return out
end function

function lnParseBooks(data as dynamic) as object
    ' fetchAudiobooks' envelope: {books: [...]}.
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    return lnParseBookList(data.books)
end function

function lnParseBookAbout(data as dynamic) as object
    ' BookAbout{book, about = BookStory(), series, by_author}.
    ' rating rides BookListenerRating: average is a
    ' LenientDouble (-1.0 absent), count a plain Int (0).
    out = {
        book: invalid,
        about: {
            summary: "", subtitle: "", publisher: "", releaseDate: "", language: "",
            genres: [], ratingAvg: -1.0, ratingCount: 0
        },
        series: [],
        byAuthor: []
    }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    ' a present book / story / list that fails its own
    ' decode fails the whole BookAbout (invalid), as
    ' decodeFromString would; absent pieces keep their
    ' model defaults. rating.average stays a
    ' LenientDouble (its serializer), count a strict Int.
    if data.DoesExist("book") and data.book <> invalid
        out.book = lnParseBook(data.book)
        if out.book = invalid then return invalid
    end if
    if data.DoesExist("about") and data.about <> invalid
        if rkType(data.about) <> "roAssociativeArray" then return invalid
        a = data.about
        sumF = lnStrField(a, "summary")
        subF = lnStrField(a, "subtitle")
        pubF = lnStrField(a, "publisher")
        relF = lnStrField(a, "release_date")
        langF = lnStrField(a, "language")
        if not sumF.ok or not subF.ok or not pubF.ok or not relF.ok or not langF.ok then return invalid
        out.about.summary = sumF.value
        out.about.subtitle = subF.value
        out.about.publisher = pubF.value
        out.about.releaseDate = relF.value
        out.about.language = langF.value
        if a.DoesExist("genres") and a.genres <> invalid
            if rkType(a.genres) <> "roArray" then return invalid
            genres = []
            for each g in a.genres
                if not lnIsStr(g) then return invalid
                genres.Push(g)
            end for
            out.about.genres = genres
        end if
        if a.DoesExist("rating") and a.rating <> invalid
            if rkType(a.rating) <> "roAssociativeArray" then return invalid
            avg = lnLenientDouble(a.rating.average)
            if avg <> invalid then out.about.ratingAvg = avg
            countF = lnIntField(a.rating, "count")
            if not countF.ok then return invalid
            out.about.ratingCount = countF.value
        end if
    end if
    out.series = lnParseBookList(data.series)
    if out.series = invalid then return invalid
    out.byAuthor = lnParseBookList(data.by_author)
    if out.byAuthor = invalid then return invalid
    return out
end function

function lnParseBookChapters(base as string, data as dynamic) as object
    ' PlayerApiClient.parseChapters (shared by the book and
    ' video chapter routes): an item needs a readable start;
    ' its title defaults from its SOURCE index; thumbs are
    ' resolved like Android's artwork.resolve. Sorted by
    ' startMs, stable. endMs is -1 when absent (Android's
    ' null); a present end is NOT clamped, Android's isn't.
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("chapters") or rkType(data.chapters) <> "roArray" then return out
    src = data.chapters
    for i = 0 to src.Count() - 1
        el = src[i]
        if rkType(el) = "roAssociativeArray"
            start = lnDoubleOrInvalid(el.start)
            if start <> invalid
                startMs = lnMsFromSeconds(start)
                if startMs < 0& then startMs = 0&
                endMs = -1&
                endVal = lnDoubleOrInvalid(el.end)
                if endVal <> invalid then endMs = lnMsFromSeconds(endVal)
                title = hmPrimStr(el.title)
                if hmTrim(title) = "" then title = "Chapter " + iplIntStr(i + 1)
                out.Push({
                    startMs: startMs,
                    endMs: endMs,
                    title: title,
                    thumb: hmResolveArtwork(base, hmPrimStr(el.thumb))
                })
            end if
        end if
    end for
    return lnStableSort(out, "chapterStart")
end function

' ------------------------------------------------------------ request wire (PlayerApiClient)

function lnParseWatchedSet(data as dynamic) as object
    ' fetchWatchedIds: {ids: [...]} as a set AA.
    out = {}
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("ids") or rkType(data.ids) <> "roArray" then return out
    for each el in data.ids
        t = rkType(el)
        if t = "String" or t = "roString" or t = "Integer" or t = "LongInteger" or t = "Float" or t = "Double" or t = "Boolean"
            out[hmPrimStr(el)] = true
        end if
    end for
    return out
end function

function lnModeValue(modes as dynamic, key as string) as string
    ' fetchVideoRequestOptions' per-mode read: a primitive's
    ' content, else "none".
    if modes = invalid or rkType(modes) <> "roAssociativeArray" then return "none"
    if not modes.DoesExist(key) then return "none"
    v = modes[key]
    if v = invalid then return "none"
    t = rkType(v)
    if t = "roAssociativeArray" or t = "roArray" then return "none"
    return hmPrimStr(v)
end function

function lnParseRequestModes(data as dynamic) as object
    modes = invalid
    if data <> invalid and rkType(data) = "roAssociativeArray" then modes = data.modes
    return {
        movie: lnModeValue(modes, "movie"),
        show: lnModeValue(modes, "show"),
        youtube: lnModeValue(modes, "youtube")
    }
end function

function lnParseVideoRequestResult(data as dynamic, httpCode as integer) as object
    ' postVideoRequest's mapping of VideoRequestResult. The
    ' booleans read the way the Kotlin does: the primitive's
    ' content through toBooleanStrictOrNull, so a JSON true
    ' and a "true" string count, a 1 does not (hmBoolStrict).
    success = false
    got = false
    already = false
    onTheWay = false
    hasError = false
    hasMessage = false
    errorText = ""
    messageText = ""
    if data <> invalid and rkType(data) = "roAssociativeArray"
        success = hmBoolStrict(data.success)
        got = hmBoolStrict(data.got)
        already = hmBoolStrict(data.already)
        onTheWay = hmBoolStrict(data.on_the_way)
        if data.DoesExist("error") and data.error <> invalid
            hasError = true
            errorText = hmPrimStr(data.error)
        end if
        if data.DoesExist("message") and data.message <> invalid
            hasMessage = true
            messageText = hmPrimStr(data.message)
        end if
    end if
    if success and got then return { kind: "got", already: false, message: "" }
    if success then return { kind: "asked", already: already, message: "" }
    if onTheWay then return { kind: "ontheway", already: false, message: "" }
    if hasError and instr(1, lcase(errorText), "already in the library") > 0 then return { kind: "owned", already: false, message: "" }
    msg = ""
    if hasMessage
        msg = messageText
    else if hasError
        msg = errorText
    else
        msg = "Could not request title (HTTP " + iplIntStr(httpCode) + ")"
    end if
    return { kind: "error", already: false, message: msg }
end function

function lnYtRequestBody(video as object, channelId as string, channelTitle as string, getFlag as boolean) as string
    ' requestYoutubeVideo's body: the channel rides only when
    ' its id is non-blank, its title defaulting "".
    getJson = "false"
    if getFlag then getJson = "true"
    body = "{""kind"":""youtube"",""youtube_id"":" + vxEscapeJsonString(video.id) + ",""title"":" + vxEscapeJsonString(video.title) + ",""get"":" + getJson
    if hmTrim(channelId) <> ""
        body = body + ",""channel"":{""youtube_id"":" + vxEscapeJsonString(channelId) + ",""title"":" + vxEscapeJsonString(channelTitle) + "}"
    end if
    return body + "}"
end function

function lnParsePageLayoutResponse(data as dynamic) as object
    ' The page-layout response for a browse page
    ' (PageRows.kt's take): {ok, rows, hasRows}. Unlike
    ' hmParseHomeLayoutResponse — whose absent-rows case
    ' substitutes the HOME layout's default rows — an
    ' absent rows key here yields hasRows = false and no
    ' rows at all, so the caller keeps the PAGE's own
    ' defaults (PageShelves.DEFAULT_ROWS[page]); a present
    ' rows list (even an empty one) is the server's word,
    ' and PageRows.take replaces the page's rows only
    ' when it is non-empty.
    fail = { ok: false, rows: [], hasRows: false }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return fail
    if not data.DoesExist("layout") or rkType(data.layout) <> "roAssociativeArray" then return fail
    rawLayout = data.layout
    if not rawLayout.DoesExist("rows") or rawLayout.rows = invalid then return { ok: true, rows: [], hasRows: false }
    if rkType(rawLayout.rows) <> "roArray" then return fail
    rows = []
    for each rawRow in rawLayout.rows
        row = hmParseLayoutRow(rawRow)
        if row = invalid then return fail
        rows.Push(row)
    end for
    return { ok: true, rows: rows, hasRows: true }
end function

' ------------------------------------------------------------ dates
' Pure civil math (no roDateTime): Howard Hinnant's
' days-from-civil and its inverse, so the harness can pin
' every label. Kotlin's parsers are java.time: OffsetDateTime,
' RFC_1123_DATE_TIME and LocalDate, in that order for podcast
' dates; Instant / OffsetDateTime / LocalDate for publishedMs.

function lnEpochDays(yr as integer, mo as integer, dy as integer) as longinteger
    ' (the parameters are not named y/m/d: a bare `m` in
    ' BrightScript is always the global m, never a local)
    yy = yr
    if mo <= 2 then yy = yy - 1
    era = 0
    if yy >= 0 then era = yy \ 400 else era = (yy - 399) \ 400
    yoe = yy - era * 400
    mp = (mo + 9) mod 12
    doy = (153 * mp + 2) \ 5 + dy - 1
    doe = yoe * 365 + yoe \ 4 - yoe \ 100 + doy
    return era * 146097& + doe - 719468&
end function

function lnCivilFromDays(z as longinteger) as object
    zz = z + 719468&
    era = 0&
    if zz >= 0& then era = zz \ 146097& else era = (zz - 146096&) \ 146097&
    doe = zz - era * 146097&
    yoe = (doe - doe \ 1460& + doe \ 36524& - doe \ 146096&) \ 365&
    y = yoe + era * 400&
    doy = doe - (365& * yoe + yoe \ 4& - yoe \ 100&)
    mp = (5& * doy + 2&) \ 153&
    d = doy - (153& * mp + 2&) \ 5& + 1&
    mo = mp - 9&
    if mp < 10& then mo = mp + 3&
    if mo <= 2& then y = y + 1&
    return { y: int(y), m: int(mo), d: int(d) }
end function

function lnFloorDiv(a as longinteger, b as longinteger) as longinteger
    q = a \ b
    r = a mod b
    if r <> 0& and ((a < 0&) <> (b < 0&)) then q = q - 1&
    return q
end function

function lnDaysInMonth(yr as integer, mo as integer) as integer
    monthDays = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
    if mo < 1 or mo > 12 then return 0
    maxDay = monthDays[mo - 1]
    if mo = 2 and ((yr mod 4 = 0 and yr mod 100 <> 0) or yr mod 400 = 0) then maxDay = 29
    return maxDay
end function

function lnValidDate(yr as integer, mo as integer, dy as integer) as boolean
    if mo < 1 or mo > 12 then return false
    return dy >= 1 and dy <= lnDaysInMonth(yr, mo)
end function

function lnDigitsAt(s as string, startAt as integer, count as integer) as boolean
    if startAt + count - 1 > len(s) then return false
    for i = startAt to startAt + count - 1
        c = mid(s, i, 1)
        if c < "0" or c > "9" then return false
    end for
    return true
end function

function lnIsoDateTime(raw as string) as object
    ' An ISO offset date-time: yyyy-mm-dd[Tt]hh:mm[:ss[.fff]]
    ' with a Z or ±hh:mm[:ss] offset — java.time's
    ' OffsetDateTime / Instant shapes. {has, sec, fracMs}.
    fail = { has: false, sec: 0&, fracMs: 0 }
    t = hmTrim(raw)
    if len(t) < 17 then return fail
    dt = vdParseIsoDate(left(t, 10))
    if dt = invalid then return fail
    tc = mid(t, 11, 1)
    if tc <> "T" and tc <> "t" then return fail
    if not lnDigitsAt(t, 12, 2) then return fail
    if mid(t, 14, 1) <> ":" then return fail
    if not lnDigitsAt(t, 15, 2) then return fail
    hh = int(val(mid(t, 12, 2)))
    mm = int(val(mid(t, 15, 2)))
    ss = 0
    idx = 17
    if mid(t, 17, 1) = ":"
        if not lnDigitsAt(t, 18, 2) then return fail
        ss = int(val(mid(t, 18, 2)))
        idx = 20
    end if
    fracMs = 0
    if mid(t, idx, 1) = "."
        idx = idx + 1
        digits = ""
        while idx <= len(t)
            c = mid(t, idx, 1)
            if c < "0" or c > "9" then exit while
            digits = digits + c
            idx = idx + 1
        end while
        if digits = "" then return fail
        frac = left(digits + "000", 3)
        fracMs = int(val(frac))
    end if
    if hh > 23 or mm > 59 or ss > 59 then return fail
    off = mid(t, idx)
    offSec = 0
    if off = "Z" or off = "z"
        offSec = 0
    else if left(off, 1) = "+" or left(off, 1) = "-"
        sign = 1
        if left(off, 1) = "-" then sign = -1
        ob = mid(off, 2)
        oh = -1
        om = 0
        osec = 0
        if len(ob) = 2 and lnDigitsAt(ob, 1, 2)
            oh = int(val(ob))
        else if len(ob) = 5 and mid(ob, 3, 1) = ":" and lnDigitsAt(ob, 1, 2) and lnDigitsAt(ob, 4, 2)
            oh = int(val(left(ob, 2)))
            om = int(val(mid(ob, 4, 2)))
        else if len(ob) = 8 and mid(ob, 3, 1) = ":" and mid(ob, 6, 1) = ":" and lnDigitsAt(ob, 1, 2) and lnDigitsAt(ob, 4, 2) and lnDigitsAt(ob, 7, 2)
            oh = int(val(left(ob, 2)))
            om = int(val(mid(ob, 4, 2)))
            osec = int(val(mid(ob, 7, 2)))
        end if
        if oh < 0 or oh > 18 or om > 59 or osec > 59 then return fail
        offSec = sign * (oh * 3600 + om * 60 + osec)
    else
        return fail
    end if
    sec = lnEpochDays(dt.y, dt.m, dt.d) * 86400& + (hh * 3600 + mm * 60 + ss) * 1& - offSec * 1&
    return { has: true, sec: sec, fracMs: fracMs }
end function

function lnSplitTokens(s as string) as object
    out = []
    cur = ""
    for i = 1 to len(s)
        c = mid(s, i, 1)
        if c = " " or c = chr(9)
            if cur <> ""
                out.Push(cur)
                cur = ""
            end if
        else
            cur = cur + c
        end if
    end for
    if cur <> "" then out.Push(cur)
    return out
end function

function lnAllDigits(s as string) as boolean
    if s = "" then return false
    for i = 1 to len(s)
        c = mid(s, i, 1)
        if c < "0" or c > "9" then return false
    end for
    return true
end function

function lnMonthNumber(name as string) as integer
    months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    n = lcase(name)
    for i = 0 to 11
        if months[i] = n then return i + 1
    end for
    return 0
end function

function lnRfcDateTime(raw as string) as object
    ' RFC 1123: "Wed, 03 Dec 2025 08:00:00 +0000" (or GMT).
    ' The weekday name is not checked against the date (nor
    ' does java.time's SMART resolver fail on one). Named US
    ' zones ride java.time's RFC 1123 zone map.
    fail = { has: false, sec: 0& }
    t = hmTrim(raw)
    comma = instr(1, t, ",")
    if comma > 1 and comma <= 5
        prefix = left(t, comma - 1)
        allAlpha = prefix <> ""
        for i = 1 to len(prefix)
            c = mid(prefix, i, 1)
            if not ((c >= "a" and c <= "z") or (c >= "A" and c <= "Z")) then allAlpha = false
        end for
        if allAlpha then t = hmTrim(mid(t, comma + 1))
    end if
    toks = lnSplitTokens(t)
    if toks.Count() < 5 then return fail
    dayTok = toks[0]
    if len(dayTok) > 2 or not lnAllDigits(dayTok) then return fail
    d = int(val(dayTok))
    mo = lnMonthNumber(toks[1])
    if mo = 0 then return fail
    yearTok = toks[2]
    if len(yearTok) <> 4 or not lnAllDigits(yearTok) then return fail
    y = int(val(yearTok))
    if not lnValidDate(y, mo, d) then return fail
    timeParts = lnSplitOn(toks[3], ":")
    if timeParts.Count() < 2 or timeParts.Count() > 3 then return fail
    for each p in timeParts
        if not lnAllDigits(p) then return fail
    end for
    hh = int(val(timeParts[0]))
    mm = int(val(timeParts[1]))
    ss = 0
    if timeParts.Count() = 3 then ss = int(val(timeParts[2]))
    if hh > 23 or mm > 59 or ss > 59 then return fail
    zone = ucase(toks[4])
    offSec = 0
    if zone = "GMT" or zone = "UT" or zone = "UTC" or zone = "Z"
        offSec = 0
    else if (left(zone, 1) = "+" or left(zone, 1) = "-") and len(zone) = 5 and lnAllDigits(mid(zone, 2))
        sign = 1
        if left(zone, 1) = "-" then sign = -1
        oh = int(val(mid(zone, 2, 2)))
        om = int(val(mid(zone, 4, 2)))
        if oh > 23 or om > 59 then return fail
        offSec = sign * (oh * 3600 + om * 60)
    else if zone = "EST"
        offSec = -5 * 3600
    else if zone = "EDT"
        offSec = -4 * 3600
    else if zone = "CST"
        offSec = -6 * 3600
    else if zone = "CDT"
        offSec = -5 * 3600
    else if zone = "MST"
        offSec = -7 * 3600
    else if zone = "MDT"
        offSec = -6 * 3600
    else if zone = "PST"
        offSec = -8 * 3600
    else if zone = "PDT"
        offSec = -7 * 3600
    else
        return fail
    end if
    sec = lnEpochDays(y, mo, d) * 86400& + (hh * 3600 + mm * 60 + ss) * 1& - offSec * 1&
    return { has: true, sec: sec }
end function

function lnSplitOn(s as string, sep as string) as object
    out = []
    cur = ""
    for i = 1 to len(s)
        c = mid(s, i, 1)
        if c = sep
            out.Push(cur)
            cur = ""
        else
            cur = cur + c
        end if
    end for
    out.Push(cur)
    return out
end function

function lnPubEpoch(raw as string) as object
    ' PodcastShelf.pubEpoch's three attempts, in order: an
    ' ISO offset date-time, RFC 1123, then a bare date (the
    ' first 10 chars) at UTC midnight. {has, sec}.
    fail = { has: false, sec: 0& }
    s = hmTrim(raw)
    if s = "" then return fail
    iso = lnIsoDateTime(s)
    if iso.has then return { has: true, sec: iso.sec }
    rfc = lnRfcDateTime(s)
    if rfc.has then return { has: true, sec: rfc.sec }
    dt = vdParseIsoDate(s)
    if dt = invalid then return fail
    return { has: true, sec: lnEpochDays(dt.y, dt.m, dt.d) * 86400& }
end function

function lnPublishedMs(raw as string) as object
    ' PageShelves.publishedMs: Instant, then OffsetDateTime,
    ' then the bare date at UTC midnight; a text under 10
    ' chars has no value. {has, ms}.
    fail = { has: false, ms: 0& }
    t = hmTrim(raw)
    if len(t) < 10 then return fail
    iso = lnIsoDateTime(t)
    if iso.has then return { has: true, ms: iso.sec * 1000& + iso.fracMs }
    dt = vdParseIsoDate(t)
    if dt = invalid then return fail
    return { has: true, ms: lnEpochDays(dt.y, dt.m, dt.d) * 86400000& }
end function

function lnAge(sec as longinteger, nowSec as longinteger, tzOffsetSec as longinteger) as string
    ' PodcastShelf.age, computed on tz-shifted civil dates
    ' (the caller passes its zone's offset; Android uses the
    ' system zone). "" for an invalid epoch (sec = -1).
    if sec < 0& then return ""
    dayZ = lnFloorDiv(sec + tzOffsetSec, 86400&)
    todayZ = lnFloorDiv(nowSec + tzOffsetSec, 86400&)
    days = todayZ - dayZ
    if days <= 0& then return "Today"
    if days = 1& then return "Yesterday"
    dayCivil = lnCivilFromDays(dayZ)
    if days < 7&
        wd = dayZ - lnFloorDiv(dayZ, 7&) * 7&
        weekdays = ["Thu", "Fri", "Sat", "Sun", "Mon", "Tue", "Wed"]
        return weekdays[int(wd)]
    end if
    months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    todayCivil = lnCivilFromDays(todayZ)
    label = months[dayCivil.m - 1] + " " + iplIntStr(dayCivil.d)
    if dayCivil.y <> todayCivil.y then label = label + ", " + iplIntStr(dayCivil.y)
    return label
end function

' ------------------------------------------------------------ BookShelf (ListeningShelf.kt)

function lnSequenceNumber(raw as string) as object
    ' BookShelf.sequenceNumber: the first \d+(\.\d+)? in the
    ' text. {has, value}.
    fail = { has: false, value: 0.0 }
    startAt = 0
    for i = 1 to len(raw)
        c = mid(raw, i, 1)
        if c >= "0" and c <= "9"
            startAt = i
            exit for
        end if
    end for
    if startAt = 0 then return fail
    num = ""
    i = startAt
    while i <= len(raw)
        c = mid(raw, i, 1)
        if c < "0" or c > "9" then exit while
        num = num + c
        i = i + 1
    end while
    if i <= len(raw) and mid(raw, i, 1) = "."
        nxt = mid(raw, i + 1, 1)
        if nxt >= "0" and nxt <= "9"
            num = num + "."
            i = i + 1
            while i <= len(raw)
                c = mid(raw, i, 1)
                if c < "0" or c > "9" then exit while
                num = num + c
                i = i + 1
            end while
        end if
    end if
    return { has: true, value: val(num) * 1.0 }
end function

function lnFmtSeqNum(value as float) as string
    ' A sequence number the way Kotlin prints the Double:
    ' whole values without a fraction ("6"), else the
    ' decimal ("6.5"). Formatted to milli precision, which
    ' covers every real sequence number.
    whole = int(value)
    if value = whole * 1.0 then return lnIntStr(whole)
    scaled = int(value * 1000.0 + 0.5)
    w = scaled \ 1000
    frac = scaled mod 1000
    fracTxt = iplIntStr(frac)
    while len(fracTxt) < 3
        fracTxt = "0" + fracTxt
    end while
    while right(fracTxt, 1) = "0"
        fracTxt = left(fracTxt, len(fracTxt) - 1)
    end while
    return lnIntStr(w) + "." + fracTxt
end function

function lnBookLine(book as object) as string
    ' ListeningScreens.bookLine: "Book {n}" from the series
    ' sequence, else the author.
    n = lnSequenceNumber(book.seriesSequence)
    if n.has then return "Book " + lnFmtSeqNum(n.value)
    return book.author
end function

function lnSeriesLine(book as object) as string
    ' BookShelf.seriesLine.
    title = hmTrim(book.seriesTitle)
    if title = "" then return ""
    n = lnSequenceNumber(book.seriesSequence)
    if not n.has then return title
    return "Book " + lnFmtSeqNum(n.value) + " of " + title
end function

function lnBookRuntime(minutes as integer) as string
    ' BookShelf.runtime: "" at <= 0 (Android's null).
    if minutes <= 0 then return ""
    if minutes < 60 then return iplIntStr(minutes) + "m"
    return iplIntStr(minutes \ 60) + "h " + iplIntStr(minutes mod 60) + "m"
end function

function lnTimeLeft(positionSec as float, durationSec as float) as string
    ' BookShelf.timeLeft: "" without a duration (Android's
    ' null); the minutes left truncate toward zero.
    if durationSec <= 0.0 then return ""
    leftMin = int((durationSec - positionSec) / 60.0)
    if leftMin <= 1 then return "Almost done"
    if leftMin < 60 then return iplIntStr(leftMin) + "m left"
    return iplIntStr(leftMin \ 60) + "h " + iplIntStr(leftMin mod 60) + "m left"
end function

function lnChapterName(title as string, index as integer) as string
    ' BookShelf.chapterName: a bare number, or "Track /
    ' Part / Chapter N", says nothing a list doesn't.
    t = hmTrim(title)
    if t = "" then return "Chapter " + iplIntStr(index + 1)
    rest = lcase(t)
    for each prefix in ["chapter", "track", "part"]
        if left(rest, len(prefix)) = prefix
            rest = mid(rest, len(prefix) + 1)
            exit for
        end if
    end for
    i = 1
    while i <= len(rest) and (mid(rest, i, 1) = " " or mid(rest, i, 1) = chr(9))
        i = i + 1
    end while
    digits = mid(rest, i)
    if digits <> "" and lnAllDigits(digits) then return "Chapter " + iplIntStr(index + 1)
    return t
end function

function lnBookListening(books as object, rows as object) as object
    ' BookShelf.listening: the continue rows that are books
    ' in progress, in server order, one per book. rows are
    ' hmParseContinueItems' output.
    byAsin = {}
    for each b in books
        byAsin[b.asin] = b
    end for
    out = []
    seen = {}
    for each row in rows
        if row.itemType = "audiobook" and not row.finished and row.positionSeconds > 0.0
            if byAsin.DoesExist(row.itemId) and not seen.DoesExist(row.itemId)
                seen[row.itemId] = true
                book = byAsin[row.itemId]
                out.Push({
                    book: book,
                    positionSec: row.positionSeconds,
                    durationSec: row.durationSeconds,
                    fraction: hmProgressFraction(row.positionSeconds, row.durationSeconds),
                    left: lnTimeLeft(row.positionSeconds, row.durationSeconds)
                })
            end if
        end if
    end for
    return out
end function

function lnBookSeries(books as object) as object
    ' BookShelf.series: series of two or more, grouped by
    ' the trimmed lowercase series title, books in reading
    ' order, series by their newest book first.
    ' DIVERGENCE: Kotlin's lowercase() is Unicode-aware;
    ' BrightScript's lcase folds ASCII only, so a series
    ' title differing only in a non-ASCII case fold groups
    ' apart here where Android groups it together (the same
    ' caveat applies to the reading order's title key).
    groups = []
    index = {}
    for each b in books
        key = lcase(hmTrim(b.seriesTitle))
        if key <> ""
            if not index.DoesExist(key)
                index[key] = groups.Count()
                groups.Push([])
            end if
            groups[index[key]].Push(b)
        end if
    end for
    seriesList = []
    for each g in groups
        if g.Count() >= 2
            maxImported = ""
            for each b in g
                if vxStrCodePointCompare(b.importedAt, maxImported) > 0 then maxImported = b.importedAt
            end for
            s = {
                title: hmTrim(g[0].seriesTitle),
                books: lnStableSort(g, "reading"),
                count: g.Count()
            }
            seriesList.Push({ s: s, maxImported: maxImported })
        end if
    end for
    wrapped = []
    for i = 0 to seriesList.Count() - 1
        wrapped.Push({ v: seriesList[i].s, idx: i, k: seriesList[i].maxImported })
    end for
    if wrapped.Count() > 1 then lnSortRange(wrapped, 0, wrapped.Count() - 1, "seriesMax")
    out = []
    for each w in wrapped
        out.Push(w.v)
    end for
    return out
end function

function lnUpNext(series as object, finishedSet as object) as object
    ' BookShelf.upNext: the first book of the series whose
    ' asin is not in the finished set, else invalid.
    for each b in series.books
        if not finishedSet.DoesExist(b.asin) then return b
    end for
    return invalid
end function

function lnRecentlyAddedBooks(books as object) as object
    ' BookShelf.recentlyAdded: importedAt descending, ""
    ' (unknown) last, stable.
    return lnStableSort(books, "addedDesc")
end function

function lnSortBooks(books as object, key as string) as object
    ' The AudiobooksScreen grid orders: "title" and "author"
    ' as the screen writes them; anything else is recently
    ' added (the screen's else branch, its "added" default).
    if key = "title" then return lnStableSort(books, "titleSort")
    if key = "author" then return lnStableSort(books, "authorSort")
    return lnRecentlyAddedBooks(books)
end function

function lnCurrentChapter(chapters as object, resumeMs as longinteger) as integer
    ' AudiobookDetailScreen's current chapter: the last
    ' chapter started at or before the resume point, and
    ' only when there is one (resumeMs > 0 gates it).
    if resumeMs <= 0& then return -1
    idx = -1
    for i = 0 to chapters.Count() - 1
        if chapters[i].startMs <= resumeMs then idx = i
    end for
    return idx
end function

' ------------------------------------------------------------ PodcastShelf (ListeningShelf.kt)

function lnEpisodeKey(ep as object) as string
    ' PodcastShelf.episodeKey: (guid ?: enclosureUrl ?:
    ' title).take(200). The ?: falls through only on null,
    ' so the has* flags decide, exactly as Kotlin's do.
    key = ep.title
    if ep.hasEnclosure then key = ep.enclosureUrl
    if ep.hasGuid then key = ep.guid
    if len(key) > 200 then key = left(key, 200)
    return key
end function

function lnPodcastLength(seconds as integer) as string
    ' PodcastShelf.length: "" at <= 0 (Android's null); the
    ' minutes round to nearest ((s + 30) / 60).
    if seconds <= 0 then return ""
    mins = (seconds + 30) \ 60
    if mins < 60 then return iplIntStr(mins) + "m"
    return iplIntStr(mins \ 60) + "h " + iplIntStr(mins mod 60) + "m"
end function

function lnEpisodeState(ep as object, playedSet as object, inProgressSet as object, nowSec as longinteger) as string
    ' PodcastShelf.state: played beats in-progress beats
    ' new (out within the last week); else NONE.
    key = lnEpisodeKey(ep)
    if playedSet.DoesExist(key) then return "PLAYED"
    if inProgressSet.DoesExist(key) then return "IN_PROGRESS"
    pub = lnPubEpoch(ep.pubDate)
    if pub.has and (nowSec - pub.sec) < 604800& then return "NEW"
    return "NONE"
end function

function lnLatestEpisodes(pairs as object, limit as integer) as object
    ' PodcastShelf.latest: per show the FIRST 6 episodes
    ' that have an enclosure (feed order), kept when they
    ' have a readable date; newest first across shows.
    if limit < 0 then limit = 24
    flat = []
    for each pair in pairs
        taken = 0
        for each ep in pair.show.episodes
            if taken >= 6 then exit for
            if ep.hasEnclosure
                taken = taken + 1
                pub = lnPubEpoch(ep.pubDate)
                if pub.has then flat.Push({ sub: pair.sub, episode: ep, epochSec: pub.sec })
            end if
        end for
    end for
    sorted = lnStableSort(flat, "epochDesc")
    return hmTake(sorted, limit)
end function

' ------------------------------------------------------------ PodcastText (ListeningScreens.kt)

function lnReplaceParaBreaks(raw as string) as string
    ' PodcastText's pre-pass: </p> and <br> variants become
    ' newlines BEFORE any HTML handling, exactly Android's
    ' Regex("(?i)</p>|<br\s*/?>").
    out = ""
    i = 1
    n = len(raw)
    while i <= n
        if mid(raw, i, 1) = "<"
            rest = lcase(mid(raw, i))
            if left(rest, 4) = "</p>"
                out = out + chr(10)
                i = i + 4
            else if left(rest, 3) = "<br"
                j = i + 3
                while j <= n and hmIsSpace(mid(raw, j, 1))
                    j = j + 1
                end while
                if j <= n and mid(raw, j, 1) = "/" then j = j + 1
                if j <= n and mid(raw, j, 1) = ">"
                    out = out + chr(10)
                    i = j + 1
                else
                    out = out + "<"
                    i = i + 1
                end if
            else
                out = out + "<"
                i = i + 1
            end if
        else
            out = out + mid(raw, i, 1)
            i = i + 1
        end if
    end while
    return out
end function

function lnDecodeEntities(s as string) as string
    ' The entities Html.fromHtml decodes that a feed's text
    ' carries: the named set below plus decimal and hex
    ' numeric references. Unknown entities pass through.
    out = ""
    i = 1
    n = len(s)
    while i <= n
        c = mid(s, i, 1)
        if c = "&"
            semi = 0
            j = i + 1
            while j <= n and j <= i + 10
                if mid(s, j, 1) = ";"
                    semi = j
                    exit while
                end if
                j = j + 1
            end while
            decoded = ""
            if semi > 0
                name = mid(s, i + 1, semi - i - 1)
                decoded = lnEntityValue(name)
            end if
            if decoded <> ""
                out = out + decoded
                i = semi + 1
            else
                out = out + c
                i = i + 1
            end if
        else
            out = out + c
            i = i + 1
        end if
    end while
    return out
end function

function lnEntityValue(name as string) as string
    ' "" for an entity this port does not decode.
    if name = "amp" then return "&"
    if name = "lt" then return "<"
    if name = "gt" then return ">"
    if name = "quot" then return chr(34)
    if name = "apos" then return "'"
    if name = "nbsp" then return " "
    if left(name, 1) = "#"
        body = mid(name, 2)
        cp = -1
        if left(body, 1) = "x" or left(body, 1) = "X"
            hex = mid(body, 2)
            if hex <> ""
                ok = true
                v = 0
                for i = 1 to len(hex)
                    hc = lcase(mid(hex, i, 1))
                    dpos = instr(1, "0123456789abcdef", hc)
                    if dpos = 0
                        ok = false
                        exit for
                    end if
                    v = v * 16 + (dpos - 1)
                end for
                if ok then cp = v
            end if
        else if lnAllDigits(body)
            cp = int(val(body))
        end if
        if cp > 0 and cp <= 65535 then return chr(cp)
    end if
    return ""
end function

function lnStripTags(s as string) as string
    ' Regex("<[^>]+>"): a "<", at least one non-">", a ">".
    out = ""
    i = 1
    n = len(s)
    while i <= n
        c = mid(s, i, 1)
        if c = "<"
            j = i + 1
            found = false
            while j <= n
                if mid(s, j, 1) = ">"
                    found = j > i + 1
                    exit while
                end if
                j = j + 1
            end while
            if found
                i = j + 1
            else
                out = out + c
                i = i + 1
            end if
        else
            out = out + c
            i = i + 1
        end if
    end while
    return out
end function

function lnPodcastTextPlain(raw as string) as string
    ' PodcastText.plain.
    ' DIVERGENCE: Android runs the text through
    ' Html.fromHtml (FROM_HTML_MODE_LEGACY) before its tag
    ' strip; full Html.fromHtml semantics — list bullets,
    ' block-element spacing beyond the </p>/<br> pre-pass,
    ' the full named-entity table — are not reproduced.
    ' This port decodes the common entities and strips
    ' tags, which is what feed descriptions need.
    s = lnReplaceParaBreaks(raw)
    s = lnDecodeEntities(s)
    s = lnStripTags(s)
    lines = lnSplitOn(s, chr(10))
    cleaned = []
    for each line in lines
        outLine = ""
        prevSpace = false
        for i = 1 to len(line)
            c = mid(line, i, 1)
            if c = " " or c = chr(9)
                if not prevSpace then outLine = outLine + " "
                prevSpace = true
            else
                outLine = outLine + c
                prevSpace = false
            end if
        end for
        cleaned.Push(hmTrim(outLine))
    end for
    joined = ""
    for i = 0 to cleaned.Count() - 1
        if i > 0 then joined = joined + chr(10)
        joined = joined + cleaned[i]
    end for
    ' runs of 3+ newlines collapse to 2
    out = ""
    runLen = 0
    for i = 1 to len(joined)
        c = mid(joined, i, 1)
        if c = chr(10)
            runLen = runLen + 1
            if runLen <= 2 then out = out + c
        else
            runLen = 0
            out = out + c
        end if
    end for
    return hmTrim(out)
end function

' ------------------------------------------------------------ YouTube derivations

function lnYtProgress(positionSeconds as float, durationSeconds as integer, watchedFlag as boolean) as float
    ' PlayerModels.ytProgress: -1.0 for Android's null (a
    ' watched, unstarted, or length-less video has no bar).
    if watchedFlag then return -1.0
    if positionSeconds <= 0.0 then return -1.0
    if durationSeconds <= 0 then return -1.0
    f = positionSeconds / durationSeconds
    if f > 1.0 then f = 1.0
    if f < 0.0 then f = 0.0
    return f
end function

function lnYtChannelLine(unwatched as integer, rest as string) as string
    ' YoutubeWatchedParts.ytChannelLine: -1 is the older
    ' server's null.
    if unwatched > 0 then return iplIntStr(unwatched) + " unwatched · " + rest
    return rest
end function

function lnYtMarkWords(what as string, unwatched as integer, total as integer) as object
    ' PlayerModels.ytMarkWords, word for word.
    if total > 0 and unwatched = 0
        goesWord = "videos go"
        if total = 1 then goesWord = "video goes"
        return {
            markWatched: false,
            label: "Mark " + what + " unwatched",
            title: "Mark " + what + " unwatched?",
            body: "All " + iplIntStr(total) + " " + goesWord + " back to unwatched, and where you were in each is forgotten."
        }
    end if
    getsWord = "videos get"
    if unwatched = 1 then getsWord = "video gets"
    return {
        markWatched: true,
        label: "Mark " + what + " watched",
        title: "Mark " + what + " watched?",
        body: iplIntStr(unwatched) + " unwatched " + getsWord + " a check."
    }
end function

function lnYtByChannel(channels as object, videos as object) as object
    ' YouTubeScreen's byChannel: a video belongs to a
    ' channel by id OR by title; non-empty groups only,
    ' at most 10 channels.
    out = []
    for each ch in channels
        chVids = []
        for each v in videos
            if v.channelId = ch.id or v.channelTitle = ch.title then chVids.Push(v)
        end for
        if chVids.Count() > 0 then out.Push({ channel: ch, videos: chVids })
        if out.Count() >= 10 then exit for
    end for
    return out
end function

function lnYtCategories(videos as object) as object
    ' The Categories tab's buckets; an absent duration
    ' counts 0 and lands in none of them.
    quick = []
    sitDown = []
    longVids = []
    for each v in videos
        d = v.durationSeconds
        if d < 0 then d = 0
        if d >= 1 and d <= 599
            quick.Push(v)
        else if d >= 600 and d <= 1799
            sitDown.Push(v)
        else if d >= 1800
            longVids.Push(v)
        end if
    end for
    return { quick: quick, sitDown: sitDown, long: longVids }
end function

function lnPageShelfYoutube(rowId as string, videos as object, nowMs as longinteger) as object
    ' PageShelves.youtube: {key, title, items} or invalid
    ' for a row that isn't cut from the videos. Items are
    ' capped at SHELF_SIZE (24); an empty shelf still
    ' returns (Android's Shelf does).
    unique = lnDistinctById(videos)
    title = ""
    items = []
    if rowId = "this-week"
        title = "This week"
        cutoff = nowMs - 604800000&
        for each v in unique
            pm = lnPublishedMs(v.publishedAt)
            if pm.has and pm.ms >= cutoff then items.Push(v)
        end for
    else if rowId = "quick"
        title = "Quick watches · under 10 minutes"
        for each v in unique
            d = v.durationSeconds
            if d < 0 then d = 0
            if d >= 1 and d <= 599 then items.Push(v)
        end for
    else if rowId = "sit-down"
        title = "Sit-down watches · 10 to 30 minutes"
        for each v in unique
            d = v.durationSeconds
            if d < 0 then d = 0
            if d >= 600 and d <= 1799 then items.Push(v)
        end for
    else if rowId = "long"
        title = "Long watches · 30 minutes or more"
        for each v in unique
            d = v.durationSeconds
            if d < 0 then d = 0
            if d >= 1800 then items.Push(v)
        end for
    else if rowId = "most-viewed"
        title = "Most viewed"
        viewed = []
        for each v in unique
            if v.views > 0.0 then viewed.Push(v)
        end for
        items = lnStableSort(viewed, "viewsDesc")
    else
        return invalid
    end if
    return { key: rowId, title: title, items: hmTake(items, 24) }
end function

function lnYtSeasons(shownVideos as object, intIdOf as object) as object
    ' YoutubeChannelParts.ytChannelSeasons: a year is a
    ' season (newest first), its videos episodes numbered
    ' oldest first. Each video AA carries the screen's
    ' effective state: watchedEff (boolean) and wantedEff
    ' (string, "" = none); an optional watchedLambda
    ' (boolean) carries the narrower watched lambda the
    ' channel page hands ytChannelSeasons for the
    ' progress gate. intIdOf maps a video id to its
    ' 1-based index in the channel's FULL list (Android's
    ' getValue throws without one; the port reads 0).
    byYear = {}
    years = []
    for each v in shownVideos
        year = 0
        yv = hmIntOrInvalid(left(v.publishedAt, 4))
        if yv <> invalid then year = yv
        key = lnIntStr(year)
        if not byYear.DoesExist(key)
            byYear[key] = []
            years.Push(year)
        end if
        byYear[key].Push(v)
    end for
    ' years descending (a plain integer sort; few years)
    for i = 1 to years.Count() - 1
        j = i
        while j > 0 and years[j - 1] < years[j]
            tmp = years[j - 1]
            years[j - 1] = years[j]
            years[j] = tmp
            j = j - 1
        end while
    end for
    seasons = []
    for each year in years
        vids = lnStableSort(byYear[lnIntStr(year)], "pubAsc")
        eps = []
        ownedCount = 0
        for i = 0 to vids.Count() - 1
            v = vids[i]
            watchedEff = false
            if v.DoesExist("watchedEff") then watchedEff = v.watchedEff
            wantedEff = ""
            if v.DoesExist("wantedEff") then wantedEff = v.wantedEff
            wanted = wantedEff
            if v.downloaded then wanted = ""
            if v.downloaded then ownedCount = ownedCount + 1
            prog = -1.0
            ' the progress gate reads the seasons lambda
            ' the channel page passes ytChannelSeasons —
            ' payload watched || watchedIds, WITHOUT the
            ' screen's watchedOverrides (which do feed the
            ' episode's watched flag above); a video that
            ' carries no watchedLambda falls back to its
            ' effective flag
            gateWatched = watchedEff
            if v.DoesExist("watchedLambda") then gateWatched = v.watchedLambda
            if not gateWatched then prog = lnYtProgress(v.positionSeconds, v.durationSeconds, v.watched)
            intId = 0
            if intIdOf.DoesExist(v.id) then intId = intIdOf[v.id]
            eps.Push({
                intId: intId,
                episodeNumber: i + 1,
                video: v,
                owned: v.downloaded,
                wanted: wanted,
                watched: watchedEff,
                progress: prog
            })
        end for
        seasonTitle = lnIntStr(year)
        if year = 0 then seasonTitle = "Undated"
        seasons.Push({
            seasonNumber: year,
            title: seasonTitle,
            episodeTotal: vids.Count(),
            episodeOwned: ownedCount,
            episodes: eps
        })
    end for
    return seasons
end function

function lnYtUnwatchedIds(videos as object) as object
    ' YoutubeWatchedParts.ytUnwatchedIds over the videos'
    ' watchedEff flags.
    out = {}
    for each v in videos
        w = false
        if v.DoesExist("watchedEff") then w = v.watchedEff
        if not w then out[v.id] = true
    end for
    return out
end function

function lnNextYtVideo(videos as object) as object
    ' TvYoutubeChannelDetail.nextYtVideo: downloaded only,
    ' newest first; the first unwatched, else the first.
    have = []
    for each v in videos
        if v.downloaded then have.Push(v)
    end for
    if have.Count() = 0 then return invalid
    sorted = lnStableSort(have, "pubDesc")
    for each v in sorted
        w = false
        if v.DoesExist("watchedEff") then w = v.watchedEff
        if not w then return v
    end for
    return sorted[0]
end function

function lnYtInitialResult(wanted as string) as object
    ' YoutubeChannelParts.ytInitialResult: "" is the port's
    ' null. "requested" starts as Asked(already = true);
    ' anything else asked-for starts as Got.
    if wanted = "" or wanted = "failed" then return invalid
    if wanted = "requested" then return { kind: "asked", already: true, message: "" }
    return { kind: "got", already: false, message: "" }
end function

function lnYtWantedAfter(kind as string) as string
    ' YoutubeChannelParts.ytWantedAfter: "" for Android's
    ' null (an error leaves the tag alone).
    if kind = "got" then return "wanted"
    if kind = "asked" then return "requested"
    if kind = "ontheway" then return "downloading"
    return ""
end function

function lnYtRequestLabel(result as object, busy as boolean, mode as string) as string
    ' YoutubeChannelParts.ytRequestLabel, word for word.
    if result <> invalid
        if result.kind = "got" then return "Added to wishlist"
        if result.kind = "asked"
            if result.already then return "Already requested"
            return "Requested"
        end if
        if result.kind = "ontheway" then return "On the way"
        if result.kind = "owned" then return "In library"
        if result.kind = "error" then return result.message
    end if
    if mode <> "download" and mode <> "ask" then return "Not available"
    if busy then return "Requesting…"
    if mode = "download" then return "Get video"
    return "Request video"
end function

function lnYtRequestDone(result as object) as boolean
    ' YoutubeChannelParts.ytRequestDone.
    if result = invalid then return false
    return result.kind = "got" or result.kind = "asked" or result.kind = "ontheway" or result.kind = "owned"
end function

function lnYtClock(seconds as integer) as string
    ' TvYoutubeChannelDetail.ytClock: "1:02:03" / "14:05".
    h = seconds \ 3600
    mins = (seconds mod 3600) \ 60
    s = seconds mod 60
    ss = iplIntStr(s)
    if len(ss) < 2 then ss = "0" + ss
    if h > 0
        mm = iplIntStr(mins)
        if len(mm) < 2 then mm = "0" + mm
        return iplIntStr(h) + ":" + mm + ":" + ss
    end if
    return iplIntStr(mins) + ":" + ss
end function

function lnYtViews(n as float) as string
    ' TvYoutubeChannelDetail.ytViews: "194K views" style.
    ' n is the parser's Double; Android's is a Long, so a
    ' fractional n under 1000 (impossible on the wire)
    ' prints truncated here where Android prints it whole.
    if n >= 1000000.0 then return lnOneDecimal(n / 1000000.0) + "M views"
    if n >= 1000.0 then return lnOneDecimal(n / 1000.0) + "K views"
    return lnIntStr(int(n)) + " views"
end function

function lnCompactCount(n as integer) as string
    ' ListeningScreens.compactCount.
    if n >= 1000000 then return lnOneDecimal(n / 1000000.0) + "M"
    if n >= 1000 then return iplIntStr(n \ 1000) + "K"
    return lnIntStr(n)
end function

' ------------------------------------------------------------ playables
' vdPlayPayload-shaped payloads. resumeAt's semantics
' (ResumeControls.kt): a resumeMs > 0 rides as RESUME with
' the point as given; anything else is AUTO with 0.

function lnResumeIntent(resumeMs as longinteger) as string
    if resumeMs > 0& then return "RESUME"
    return "AUTO"
end function

function lnResumeMsOrZero(resumeMs as longinteger) as longinteger
    if resumeMs > 0& then return resumeMs
    return 0&
end function

' is a card in sight, or a row and a card away from it? top and
' left are where it stands on the page as it's scrolled now
function lnArtNear(top as integer, height as integer, left_ as integer) as boolean
    return top + height > -320 and top < 1320 and left_ > -640 and left_ < 2200
end function

function lnYtThumb(base as string, video as object) as string
    ' YouTubeScreen.thumbOf: the resolved thumbnail, else
    ' the guaranteed YouTube fallback art.
    r = hmResolveArtwork(base, video.thumbnail)
    if r <> "" then return r
    return hmArtworkForItem(base, "youtube", video.id, false, "")
end function

function lnYtPlayable(base as string, video as object, resumeMs as longinteger) as object
    ' YouTubeScreen.playYt's inline ActivePlayable: it
    ' leaves durationMs at the default 0 (the channel
    ' page's playAt is a different construction and sets
    ' its duration — ListeningDetailScreen builds that
    ' payload itself).
    return vdPlayPayload("youtube", video.id, video.title, video.channelTitle, lnYtThumb(base, video), hmStreamUrl(base, "youtube", video.id), lnResumeMsOrZero(resumeMs), 0&, video.channelId, lnResumeIntent(resumeMs))
end function

function lnBookPlayable(base as string, book as object, resumeMs as longinteger) as object
    ' ListeningScreens.bookPlayable: the cover resolves
    ' only — no forItem fallback behind it.
    return vdPlayPayload("audiobook", book.asin, book.title, book.author, hmResolveArtwork(base, book.coverUrl), hmStreamUrl(base, "audiobook", book.asin), lnResumeMsOrZero(resumeMs), 0&, "", lnResumeIntent(resumeMs))
end function

function lnEpisodePlayable(base as string, podSub as object, ep as object, resumeMs as longinteger) as object
    ' ListeningScreens.episodePlayable: the artwork is the
    ' episode's own when it carries one, else the show's
    ' (Kotlin's ?: — a present-but-empty episode artwork
    ' does NOT fall through); no enclosure, no stream.
    ' (The brief's `sub` parameter is podSub here: `sub` is
    ' a BrightScript keyword and cannot name a variable.)
    artRaw = podSub.artworkUrl
    if ep.hasArtwork then artRaw = ep.artworkUrl
    stream = ""
    if ep.hasEnclosure then stream = lnPodcastAudioUrl(base, ep.enclosureUrl)
    return vdPlayPayload("podcast_episode", lnEpisodeKey(ep), ep.title, podSub.title, hmResolveArtwork(base, artRaw), stream, lnResumeMsOrZero(resumeMs), 0&, "", lnResumeIntent(resumeMs))
end function

function lnStartOver(playable as object, currentMs as longinteger) as object
    ' ResumeControls.startOverFrom: the same playable with
    ' START_OVER, holding the old spot in resumeMs.
    out = {}
    for each k in playable
        out[k] = playable[k]
    end for
    out.startIntent = "START_OVER"
    out.resumeMs = currentMs
    return out
end function

function lnPodcastAudioUrl(base as string, enclosureUrl as string) as string
    ' PlayerApiClient.podcastAudioUrl: the enclosure rides
    ' form-encoded (java.net.URLEncoder), NOT hmUrlEncode's
    ' RFC 3986: a space is "+", and "*", ".", "-", "_" stay.
    return base + "/api/podcasts/audio-proxy?url=" + lnFormEncode(enclosureUrl)
end function

function lnFormEncode(s as string) as string
    out = ""
    for i = 1 to len(s)
        c = mid(s, i, 1)
        cp = asc(c)
        if (c >= "A" and c <= "Z") or (c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c = "." or c = "-" or c = "*" or c = "_"
            out = out + c
        else if c = " "
            out = out + "+"
        else
            for each b in lnUtf8Bytes(cp)
                out = out + "%" + lnHex2(b)
            end for
        end if
    end for
    return out
end function

function lnUtf8Bytes(cp as integer) as object
    ' The UTF-8 bytes of one code point.
    if cp < 128 then return [cp]
    if cp < 2048 then return [192 + cp \ 64, 128 + cp mod 64]
    if cp < 65536 then return [224 + cp \ 4096, 128 + (cp \ 64) mod 64, 128 + cp mod 64]
    return [240 + cp \ 262144, 128 + (cp \ 4096) mod 64, 128 + (cp \ 64) mod 64, 128 + cp mod 64]
end function

function lnHex2(b as integer) as string
    hex = "0123456789ABCDEF"
    return mid(hex, (b \ 16) + 1, 1) + mid(hex, (b mod 16) + 1, 1)
end function

' ------------------------------------------------------------ progress helpers

function lnEpisodeByKey(pairs as object) as object
    ' PodcastsScreen's byKey: episodeKey -> {sub, episode}
    ' over every loaded show, built with .toMap()
    ' semantics — a later duplicate key overwrites the
    ' earlier entry, episode and all.
    out = {}
    for each pair in pairs
        for each ep in pair.show.episodes
            out[lnEpisodeKey(ep)] = { sub: pair.sub, episode: ep }
        end for
    end for
    return out
end function

function lnProgressMap(rows as object) as object
    ' itemId -> row; a later row wins (associateBy).
    out = {}
    for each row in rows
        out[row.itemId] = row
    end for
    return out
end function

function lnInProgressKeys(rows as object) as object
    ' The keys PodcastShelf.state reads as in-progress:
    ' started and not finished.
    out = {}
    for each row in rows
        if not row.finished and row.positionSeconds > 0.0 then out[row.itemId] = true
    end for
    return out
end function

function lnRowsForType(rows as object, itemType as string) as object
    out = []
    for each row in rows
        if row.itemType = itemType then out.Push(row)
    end for
    return out
end function

' ------------------------------------------------------------ watched marks reset the place
' A watched mark, either way, starts the items over (the
' server finished or dropped their rows). These drop what
' the page still holds of the old place.

' the progress rows minus the ones whose itemId is in ids
function lnDropProgressRows(rows as object, ids as object) as object
    drop = {}
    for each i in ids
        drop[i] = true
    end for
    out = []
    for each row in rows
        if not drop.DoesExist(row.itemId) then out.Push(row)
    end for
    return out
end function

' the page's resume cache ("type:id" -> ms): each id reads
' 0 now, and its tag map loses the fetch that may still be
' in flight (an answer from before the mark would bring the
' old place back)
sub lnForgetResume(cache as object, tagKeys as object, itemType as string, ids as object)
    for each i in ids
        key = itemType + ":" + i
        cache[key] = 0&
        if tagKeys <> invalid then tagKeys.Delete("progress:" + key)
    end for
end sub

' a channel's videos: the ids named lose their saved place
' (the card's bar)
sub lnResetVideoPlaces(videos as object, ids as object)
    want = {}
    for each i in ids
        want[i] = true
    end for
    for each v in videos
        if want.DoesExist(v.id) then v.positionSeconds = 0.0
    end for
end sub

' which of count rows (each high px, the first at first) are on the screen
' or a bit past it when the page is scrolled to scrolled: [from, to]
function lnRowsNear(scrolled as integer, first as integer, high as integer, count as integer) as object
    a = int((scrolled - 700 - first) / high)
    b = int((scrolled + 1080 + 700 - first) / high)
    if a < 0 then a = 0
    if b > count - 1 then b = count - 1
    return [a, b]
end function

' how many lines a text takes: wide px long when it's one line, room px to
' write in, its own line breaks count too, at most most
function lnTextLines(text as string, wide as integer, room as integer, most as integer) as integer
    n = int(wide / room) + 1
    at = instr(1, text, chr(10))
    while at > 0 and n < most
        n = n + 1
        at = instr(at + 1, text, chr(10))
    end while
    if n > most then n = most
    return n
end function
