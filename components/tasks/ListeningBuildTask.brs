' ListeningBuildTask.brs — see ListeningBuildTask.xml
' for the contract. Each mode below is the corresponding
' screen derivation moved verbatim onto a Task thread;
' the screens keep only node building.

sub init()
    m.top.functionName = "runTask"
end sub

sub runTask()
    mode = m.top.mode
    if mode = "youtube"
        runYt()
    else if mode = "podcasts"
        runPod()
    else if mode = "audiobooks"
        runBook()
    else if mode = "ytchannel"
        runYtChannel()
    else if mode = "poddetail"
        runPodDetail()
    else if mode = "bookresolve"
        runBookResolve()
    end if
    m.top.done = true
end sub

' ------------------------------------------------------------ hub: youtube

sub runYt()
    ov = m.top.ovIn
    if m.top.ovData <> invalid
        ' a malformed list fails the whole decode on
        ' Android (an Error): the hub keeps what it holds,
        ' so a failed parse leaves ovIn standing
        parsed = lnParseYtOverview(m.top.ovData)
        if parsed <> invalid then ov = parsed
    end if
    m.top.ovOut = ov
    byChannel = []
    categories = { quick: [], sitDown: [], long: [] }
    shelves = {}
    if ov <> invalid
        byChannel = lnYtByChannel(ov.channels, ov.videos)
        categories = lnYtCategories(ov.videos)
        ' the shelves cut from the videos themselves, for
        ' every layout row the screen's else branch would
        ' ask lnPageShelfYoutube about (the four built-in
        ' rows are drawn from the overview lists directly)
        nowMs = lbParseMs(m.top.nowMsText)
        rows = m.top.pageRows
        if rows = invalid then rows = []
        for each rowAA in rows
            rid = rowAA.id
            if rid <> "downloaded" and rid <> "latest" and rid <> "channels" and rid <> "by-channel"
                shelf = lnPageShelfYoutube(rid, ov.videos, nowMs)
                if shelf <> invalid then shelves[rid] = shelf
            end if
        end for
    end if
    m.top.ytByChannel = byChannel
    m.top.ytCategories = categories
    m.top.ytShelves = shelves
end sub

' ------------------------------------------------------------ hub: podcasts

sub runPod()
    shows = m.top.showsIn
    if shows = invalid then shows = []
    if m.top.showsRaw <> invalid
        ' the settled feeds, in subs order: parse each
        ' body; a show whose parse fails is simply absent
        ' from the shelves, as it was when the hub parsed
        ' on its own thread
        shows = []
        for each entry in m.top.showsRaw
            show = lnParsePodcastShow(entry.data)
            if show <> invalid then shows.Push({ sub: entry.sub, show: show })
        end for
    end if
    playedSet = m.top.playedSet
    if playedSet = invalid then playedSet = {}
    m.top.showsOut = shows
    m.top.podLatest = lnLatestEpisodes(shows, 24)
    m.top.podByKey = lnEpisodeByKey(shows)
    ' the "Your shows" NEW counts: an EMPTY in-progress
    ' set on the hub (Android's own call there)
    newCount = {}
    emptySet = {}
    nowSec = m.top.nowSec * 1&
    for each pair in shows
        cnt = 0
        for each ep in pair.show.episodes
            if lnEpisodeState(ep, playedSet, emptySet, nowSec) = "NEW" then cnt = cnt + 1
        end for
        newCount[pair.sub.idStr] = cnt
    end for
    m.top.podNewCount = newCount
end sub

' ------------------------------------------------------------ hub: audiobooks

sub runBook()
    books = m.top.booksIn
    failed = false
    if m.top.booksData <> invalid
        parsed = lnParseBooks(m.top.booksData)
        if parsed <> invalid
            books = parsed
        else if books = invalid or books.Count() = 0
            ' the parse failed with nothing held
            failed = true
        end if
        ' a failed parse with a library held falls
        ' through with books = the held library: the
        ' derivations below run over it, exactly as
        ' the hub's inline fallback computes them
    end if
    if failed or books = invalid
        ' booksOut stays invalid (the hub reads that
        ' as its booksFailed signal) and the
        ' derivations come back empty
        m.top.booksOut = invalid
        m.top.bookListening = []
        m.top.bookSeries = []
        m.top.bookRecent = []
        m.top.bookSorted = []
        return
    end if
    rows = m.top.continueAll
    if rows = invalid then rows = []
    m.top.booksOut = books
    m.top.bookListening = lnBookListening(books, rows)
    m.top.bookSeries = lnBookSeries(books)
    m.top.bookRecent = lnRecentlyAddedBooks(books)
    m.top.bookSorted = lnSortBooks(books, m.top.bookSort)
end sub

' ------------------------------------------------------------ detail: ytchannel

sub runYtChannel()
    channel = invalid
    videos = m.top.videosIn
    if videos = invalid then videos = []
    if m.top.pageData <> invalid
        page = lnParseYtChannelPage(m.top.pageData)
        if page <> invalid
            channel = page.channel
            videos = page.videos
        else
            ' a malformed item fails the whole decode —
            ' the same swallowed Error as any other
            ' failure: fallback title, no videos
            videos = []
        end if
    end if
    intIdOf = {}
    for i = 0 to videos.Count() - 1
        intIdOf[videos[i].id] = i + 1
    end for
    watchedIds = m.top.watchedIds
    if watchedIds = invalid then watchedIds = {}
    watchedOverrides = m.top.watchedOverrides
    if watchedOverrides = invalid then watchedOverrides = {}
    wantedOverrides = m.top.wantedOverrides
    if wantedOverrides = invalid then wantedOverrides = {}
    eff = lbEffectiveVideos(videos, watchedIds, watchedOverrides, wantedOverrides)
    shown = eff
    if m.top.unwatchedOnly <> invalid
        shown = []
        for each v in eff
            if m.top.unwatchedOnly.DoesExist(v.id) then shown.Push(v)
        end for
    end if
    allW = false
    if videos.Count() > 0
        allW = true
        for each v in eff
            if not v.watchedEff then allW = false
        end for
    end if
    m.top.channelOut = channel
    m.top.videosOut = videos
    m.top.intIdOfOut = intIdOf
    m.top.effVideos = eff
    m.top.seasons = lnYtSeasons(shown, intIdOf)
    m.top.nextVideo = lnNextYtVideo(eff)
    m.top.allWatched = allW
end sub

' The detail screen's effective videos, mirrored with
' explicit inputs (the screen's ytEffectiveVideosCalc is
' the same code over its own state): shallow copies
' carrying watchedEff / wantedEff — the parsed originals
' are never mutated — plus watchedLambda, the narrower
' watched lambda the seasons' progress gate reads.
function lbEffectiveVideos(videos as object, watchedIds as object, watchedOverrides as object, wantedOverrides as object) as object
    out = []
    for each v in videos
        c = {}
        for each k in v
            c[k] = v[k]
        end for
        w = v.watched
        if watchedIds.DoesExist(v.id) then w = true
        if watchedOverrides.DoesExist(v.id) then w = watchedOverrides[v.id]
        c.watchedEff = w
        c.watchedLambda = v.watched or watchedIds.DoesExist(v.id)
        we = v.wanted
        if wantedOverrides.DoesExist(v.id) then we = wantedOverrides[v.id]
        c.wantedEff = we
        out.Push(c)
    end for
    return out
end function

' ------------------------------------------------------------ detail: podcast

sub runPodDetail()
    show = m.top.showIn
    if m.top.showData <> invalid
        ' a failed parse leaves the held show standing
        ' (the screen's onShowResult only replaces
        ' m.show with a successful parse): showOut is
        ' the show the aggregates below describe, and
        ' is invalid only when there is no show at all
        parsed = lnParsePodcastShow(m.top.showData)
        if parsed <> invalid then show = parsed
    end if
    m.top.showOut = show
    keys = []
    unplayed = 0
    allPlayed = false
    nextEp = invalid
    nextPos = invalid
    if show <> invalid
        playedSet = m.top.playedSet
        if playedSet = invalid then playedSet = {}
        progressMap = m.top.progressMap
        if progressMap = invalid then progressMap = {}
        eps = show.episodes
        ' the hero aggregates, computed once here (the
        ' screen's podKeys / podUnplayedCount /
        ' podAllPlayed / podNextEp / podNextPos walks,
        ' verbatim over the snapshot inputs)
        for each ep in eps
            keys.Push(lnEpisodeKey(ep))
        end for
        if keys.Count() > 0
            allPlayed = true
            for each k in keys
                if not playedSet.DoesExist(k)
                    unplayed = unplayed + 1
                    allPlayed = false
                end if
            end for
        end if
        for each ep in eps
            row = invalid
            k = lnEpisodeKey(ep)
            if progressMap.DoesExist(k) then row = progressMap[k]
            if row <> invalid and not row.finished and row.positionSeconds > 0
                nextEp = ep
                exit for
            end if
        end for
        if nextEp = invalid
            for each ep in eps
                if ep.hasEnclosure and not playedSet.DoesExist(lnEpisodeKey(ep))
                    nextEp = ep
                    exit for
                end if
            end for
        end if
        if nextEp = invalid
            for each ep in eps
                if ep.hasEnclosure
                    nextEp = ep
                    exit for
                end if
            end for
        end if
        for each ep in eps
            k = lnEpisodeKey(ep)
            if progressMap.DoesExist(k)
                row = progressMap[k]
                if not row.finished and row.positionSeconds > 0
                    nextPos = row
                    exit for
                end if
            end if
        end for
    end if
    m.top.podKeys = keys
    m.top.podUnplayed = unplayed
    m.top.podAllPlayed = allPlayed
    m.top.podNextEp = nextEp
    m.top.podNextPos = nextPos
end sub

' ------------------------------------------------------------ detail: book resolve

sub runBookResolve()
    ' the id-only push's library parse; booksOut carries
    ' lnParseBooks' verdict verbatim (invalid = the
    ' resolve failed, the screen stubs the book)
    m.top.booksOut = lnParseBooks(m.top.booksData)
end sub

' ------------------------------------------------------------ helpers

' nowMs rides the interface as text (see the XML): parse
' the decimal digits back into a LongInteger. Epoch
' milliseconds are non-negative and far inside int64.
function lbParseMs(text as string) as longinteger
    v = 0&
    for i = 1 to len(text)
        ch = mid(text, i, 1)
        if ch >= "0" and ch <= "9"
            v = v * 10& + (asc(ch) - 48) * 1&
        end if
    end for
    return v
end function
