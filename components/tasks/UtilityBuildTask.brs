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
    raw = utBuildRawChannels(catalog, m.top.homeItems, m.top.songs, m.top.playlistDetails, m.top.musicChannels, m.top.collections, m.top.saved, m.top.base, ns * 1000&)
    winStart = utGuideWindowStartSec(ns, m.top.offsetHours)
    winEnd = utGuideWindowEndSec(winStart)
    live = utBuildLiveChannels(m.top.liveChannels, m.top.livePrograms, winStart, winEnd, m.top.base)
    ' channels schedule in display order: hand the first screenful
    ' over as soon as it's ready (partialDone), then the rest. A big
    ' library takes minutes to schedule on a Roku (every channel
    ' replays its day from guide-midnight, commercial breaks and
    ' all), so "Tuning channels" sat for the whole build.
    prep = utFinishPrep(raw, m.top.lineup, m.top.premieres, m.top.base)
    commercials = m.top.commercials
    m.musicPools = {}
    chans = []
    n = prep.numbered.Count()
    for i = 0 to n - 1
        chans.Push(utFinishOne(prep, i, commercials, winStart, winEnd, offMin))
        if i = 7 and n > 8
            stripMusicPools(chans)
            first = []
            for each c in live
                first.Push(c)
            end for
            for each c in chans
                first.Push(c)
            end for
            m.top.guideChannels = first
            first = invalid
            m.top.guideWinStart = winStart
            m.top.guideWinEnd = winEnd
            m.top.guideDayStartMs = dayStartMs
            first = invalid
            m.top.partialDone = true
        end if
    end for
    prep = invalid
    all = []
    for each c in live
        all.Push(c)
    end for
    for each c in chans
        all.Push(c)
    end for
    catalog = invalid
    ' guideRaw stays on this thread: every channel's whole pool,
    ' and copying it to the screen (which never reads it) pushed
    ' the app over the memory limit as the guide landed
    raw = invalid
    stripMusicPools(all)
    m.top.guideChannels = all
    ' the field holds the copy now: drop this thread's before the
    ' screen reads its own (three copies at once went over the
    ' memory limit as the full guide landed)
    all = invalid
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
    for each seed in [0&, 12345&, 4294967295&, 2166136261&, 1831565813&]
        stN = { a: seed }
        stS = { a: seed }
        for k = 0 to 3
            n = utMbNextNative(stN)
            m.utSoftBits = true
            s = utMbNext(stS)
            m.utSoftBits = invalid
            if n <> s or stN.a <> stS.a then ok = false
        end for
    end for
    for each w in ["abc", "netflix|2026-12-11|brk|1797026090733", ""]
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
