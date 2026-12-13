' UtilityBuildTask.brs — see UtilityBuildTask.xml for the
' contract. The guide branch is UtilityScreen's old
' buildGuideChannels() body, moved verbatim onto a Task
' thread; the watchlist branch is the old "wcat" decode +
' title-map build from onWatchlistResult.

sub init()
    m.top.functionName = "runTask"
end sub

sub runTask()
    if m.top.mode = "watchlist"
        runWatchlistBuild()
        return
    end if
    ' the guide task stays alive and KEEPS the decoded catalog:
    ' each assocarray field crossing is a full deep copy, and
    ' shipping it back to the screen put the guide over the
    ' channel memory limit on a 9016-movie library
    ' (EXIT_CHANNEL_MEM_LIMIT_FG, Dec 11 2026). Rebuilds flip
    ' `request`; the screen gets catalogSummary instead.
    port = CreateObject("roMessagePort")
    m.top.observeField("request", port)
    m.top.observeField("tuneRequest", port)
    m.catalog = invalid
    m.musicPools = {}
    guideBitsSelfCheck()
    runGuideBuild()
    while true
        msg = wait(0, port)
        if type(msg) = "roSGNodeEvent"
            if msg.getField() = "request" then runGuideBuild()
            if msg.getField() = "tuneRequest" then runGuideTune()
        end if
    end while
end sub

' Music channels' song pools stay on this thread (shipping every
' pool with the guide pushed the app over the memory limit as it
' landed, Dec 11 2026); a tune asks for its 60-track queue here.
sub stripMusicPools(chans as object)
    for each ch in chans
        if ch.isMusic and ch.musicPool <> invalid and ch.musicPool.Count() > 0
            m.musicPools[ch.id] = ch.musicPool
            ch.musicPoolCount = ch.musicPool.Count()
            ch.musicPool = []
        end if
    end for
end sub

sub runGuideTune()
    req = m.top.tuneRequest
    if req = invalid or not req.DoesExist("channel") then return
    pool = m.musicPools[req.channel.id]
    out = []
    if pool <> invalid
        ch = { id: req.channel.id, number: req.channel.number, name: req.channel.name, musicPool: pool }
        out = utGuideMusicPlayables(req.base, ch, req.itemId)
    end if
    m.top.tuneResult = { seq: req.seq, playables: out }
end sub

sub runGuideBuild()
    gclk = CreateObject("roTimespan")
    data = m.top.catalogData
    if data <> invalid and data.Count() > 0
        m.catalog = invalid
        m.catalog = hmDecodeCatalog(data)
        data = invalid
        m.top.catalogData = {}
        m.top.catalogSummary = {
            genreOptions: utMakeChannelGenres(m.catalog),
            ytOptions: utMakeChannelYoutubeChannels(m.catalog)
        }
    end if
    data = invalid
    catalog = m.catalog
    if catalog = invalid
        ' No catalog at all: hand back a complete, empty
        ' result set — the screen applies the outputs
        ' unconditionally.
        m.top.guideRaw = []
        m.top.guideChannels = []
        m.top.guideTotal = 0
        m.top.guideWinStart = 0&
        m.top.guideWinEnd = 0&
        m.top.guideDayStartMs = 0&
        m.top.done = true
        return
    end if
    offMin = invalid
    if m.top.clock <> invalid then offMin = m.top.clock.offsetMin
    ns = CreateObject("roDateTime").AsSeconds() * 1&
    dayStartMs = utGuideDayStartMs(ns * 1000&, offMin)
    print "[guide] decode "; gclk.TotalMilliseconds(); "ms"
    gclk.Mark()
    raw = utBuildRawChannels(catalog, m.top.homeItems, m.top.songs, m.top.playlistDetails, m.top.musicChannels, m.top.collections, m.top.saved, m.top.base, ns * 1000&)
    winStart = utGuideWindowStartSec(ns, m.top.offsetHours)
    winEnd = utGuideWindowEndSec(winStart)
    live = utBuildLiveChannels(m.top.liveChannels, m.top.livePrograms, winStart, winEnd, m.top.base)
    ' Channels schedule in display order and cross to the
    ' screen in chunks as they finish (guideDelta): the
    ' first screenful at 8, then every 24, the remainder
    ' with the last one (utGuideChunkDue). A big library
    ' takes minutes to schedule on a Roku (every channel
    ' replays its day from guide-midnight, commercial
    ' breaks and all), so the screen fills in while the
    ' rest schedule — and each channel crosses exactly
    ' once, where the old full-list field set copied the
    ' whole lineup again at the end. Each delta carries a
    ' sequence number: field observers read the value at
    ' handling time, so a set the screen never saw shows
    ' up screen-side as a gap in the sequence (and a
    ' re-read as a duplicate) — the screen taints such a
    ' build and rebuilds clean rather than show a lineup
    ' with a hole in it.
    print "[guide] raw channels "; gclk.TotalMilliseconds(); "ms "; raw.Count()
    gclk.Mark()
    prep = utFinishPrep(raw, m.top.lineup, m.top.premieres, m.top.base)
    print "[guide] prep "; gclk.TotalMilliseconds(); "ms"
    gclk.Mark()
    commercials = m.top.commercials
    m.musicPools = {}
    chans = []
    n = prep.numbered.Count()
    m.top.guideTotal = live.Count() + n
    published = 0
    deltaSeq = 0
    ' favourites schedule first, so the Favorites row is
    ' whole in seconds: a saved channel numbers last and
    ' was the last to schedule, minutes in. the screen
    ' keeps the lineup in number order as they land.
    order = utFavoritesFirst(prep.numbered, m.top.favorites)
    for each i in order
        ' a video playing over the guide comes first: the
        ' build waits (checked every few channels; a global
        ' field read is a rendezvous)
        if chans.Count() mod 4 = 0 then waitWhileVideoBusy()
        chans.Push(utFinishOne(prep, i, commercials, winStart, winEnd, offMin))
        if utGuideChunkDue(chans.Count(), published, n)
            chunk = []
            if published = 0
                for each c in live
                    chunk.Push(c)
                end for
            end if
            for j = published to chans.Count() - 1
                chunk.Push(chans[j])
            end for
            stripMusicPools(chunk)
            m.top.guideWinStart = winStart
            m.top.guideWinEnd = winEnd
            m.top.guideDayStartMs = dayStartMs
            deltaSeq = deltaSeq + 1
            m.top.guideDelta = { seq: deltaSeq, channels: chunk }
            chunk = invalid
            published = chans.Count()
            print "[guide] "; published; " channels at "; gclk.TotalMilliseconds(); "ms"
        end if
    end for
    if published = 0 and live.Count() > 0
        ' no numbered channels at all: the live lineup is
        ' the whole guide and still has to cross
        chunk = []
        for each c in live
            chunk.Push(c)
        end for
        stripMusicPools(chunk)
        m.top.guideWinStart = winStart
        m.top.guideWinEnd = winEnd
        m.top.guideDayStartMs = dayStartMs
        deltaSeq = deltaSeq + 1
        m.top.guideDelta = { seq: deltaSeq, channels: chunk }
        chunk = invalid
    end if
    prep = invalid
    catalog = invalid
    ' guideRaw stays on this thread: every channel's whole pool,
    ' and copying it to the screen (which never reads it) pushed
    ' the app over the memory limit as the guide landed
    raw = invalid
    chans = invalid
    live = invalid
    m.top.guideWinStart = winStart
    m.top.guideWinEnd = winEnd
    m.top.guideDayStartMs = dayStartMs
    m.top.done = true
end sub

sub runWatchlistBuild()
    movieTitles = {}
    showTitles = {}
    catalog = invalid
    if m.top.catalogData <> invalid
        catalog = hmDecodeCatalog(m.top.catalogData)
    end if
    if catalog <> invalid
        for each mv in catalog.movies
            movieTitles[mv.idStr] = mv.title
        end for
        for each sh in catalog.shows
            showTitles[sh.idStr] = sh.title
        end for
    end if
    m.top.movieTitles = movieTitles
    m.top.showTitles = showTitles
    m.top.done = true
end sub

' The guide's seeded math runs on native bit ops on the device
' (utilitylogic.brs); the desktop harness can only test the
' software path. Compare the two here, once per guide task, and
' keep the software path if they ever disagree (the schedule
' must match every other device's).
sub guideBitsSelfCheck()
    ok = true
    for each seed in [0&, 1&, 12345&, 65535&, 65536&, 2147483647&, 2147483648&, 4294967295&, 2166136261&, 1831565813&, 3735928559&]
        stN = { a: seed }
        stS = { a: seed }
        for k = 0 to 63
            n = utMbNextNative(stN)
            m.utSoftBits = true
            s = utMbNext(stS)
            m.utSoftBits = invalid
            if n <> s or stN.a <> stS.a then ok = false
        end for
    end for
    for each w in ["abc", "netflix|2026-12-11|brk|1797026090733", "", "zzzzzzzzzzzzzzzzzzzzzzzzzzzzzz~~~~", "101|2026-12-12"]
        hn = utFnv1a(w)
        m.utSoftBits = true
        hs = utFnv1a(w)
        m.utSoftBits = invalid
        if hn <> hs then ok = false
    end for
    if ok
        print "[guide] native bit math matches the software path"
    else
        print "[guide] native bit math MISMATCH: using the software path"
        m.utSoftBits = true
    end if
end sub

' Waits while a video plays (m.global.videoBusy, set by the
' player), at most ten minutes at a time, so a schedule
' never fights the player for a stick's processor.
sub waitWhileVideoBusy()
    if not m.global.hasField("videoBusy") then return
    waited = 0
    while m.global.videoBusy and waited < 600000
        sleep(500)
        waited = waited + 500
    end while
end sub
