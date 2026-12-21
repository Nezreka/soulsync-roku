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
    m.top.observeField("summaryRequest", port)
    m.catalog = invalid
    m.musicPools = {}
    guideBitsSelfCheck()
    runGuideBuild()
    while true
        msg = wait(0, port)
        if type(msg) = "roSGNodeEvent"
            if msg.getField() = "request" then runGuideBuild()
            if msg.getField() = "tuneRequest" then runGuideTune()
            if msg.getField() = "summaryRequest" then runGuideSummary()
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

' the channel builder's pickers (genres, youtube channels) from the
' catalog, when the guide came from the server: the screen asks for
' the catalog only after the lineup is up, and this decodes it
' without scheduling anything
sub runGuideSummary()
    gclk = CreateObject("roTimespan")
    data = m.top.catalogData
    if data <> invalid and data.Count() > 0
        m.catalog = invalid
        m.catalog = hmDecodeCatalog(data)
        data = invalid
        m.top.catalogData = {}
        m.top.catalogSummary = {
            genreOptions: utMakeChannelGenres(m.catalog),
            ytOptions: utMakeChannelYoutubeChannels(m.catalog),
            pickables: utMakePickables(m.catalog)
        }
        print "[guide] pickers from the catalog "; gclk.TotalMilliseconds(); "ms"
    end if
    m.top.summaryDone = true
end sub

sub runGuideBuild()
    m.top.serverFailed = false
    if m.top.serverFirst and not m.serverOff = true
        if runServerGuideBuild() then return
        data = m.top.catalogData
        if m.catalog = invalid and (data = invalid or data.Count() = 0)
            ' the screen asked the server first and fetched nothing
            ' else: it loads the sources and asks again
            m.top.serverFailed = true
            m.top.done = true
            return
        end if
    end if
    gclk = CreateObject("roTimespan")
    data = m.top.catalogData
    if data <> invalid and data.Count() > 0
        m.catalog = invalid
        m.catalog = hmDecodeCatalog(data)
        data = invalid
        m.top.catalogData = {}
        m.top.catalogSummary = {
            genreOptions: utMakeChannelGenres(m.catalog),
            ytOptions: utMakeChannelYoutubeChannels(m.catalog),
            pickables: utMakePickables(m.catalog)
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

' ------------------------------------------------------------ the server's schedule
'
' The guide scheduled on the server (core/player/guide, the
' web guide's own schedule): this thread only maps rows,
' where building and scheduling every channel took about two
' minutes on a stick and starved playback. Published in
' runGuideBuild's chunks and order (live tv and favourites
' first), so the screen can't tell the difference. False when
' the server can't (an older one, a timeout) before anything
' was published: runGuideBuild carries on and builds here.
function runServerGuideBuild() as boolean
    gclk = CreateObject("roTimespan")
    record = vaultLoad()
    if record = invalid then return false
    origin = record.last_working_base_url
    while right(origin, 1) = "/"
        origin = left(origin, len(origin) - 1)
    end while
    token = record.device_token
    base = m.top.base
    offMin = invalid
    if m.top.clock <> invalid then offMin = m.top.clock.offsetMin
    ns = CreateObject("roDateTime").AsSeconds() * 1&
    dayStartMs = utGuideDayStartMs(ns * 1000&, offMin)
    winStart = utGuideWindowStartSec(ns, m.top.offsetHours)
    winEnd = utGuideWindowEndSec(winStart)
    live = utBuildLiveChannels(m.top.liveChannels, m.top.livePrograms, winStart, winEnd, m.top.base)
    favorites = m.top.favorites
    if favorites = invalid then favorites = []
    published = 0
    deltaSeq = 0
    sent = {}
    offset = 0
    total = -1
    first = true
    while true
        ids = invalid
        if first and favorites.Count() > 0 then ids = favorites
        ' a small first page paints a screenful soonest; bigger pages
        ' after it (each page is a round trip and a parse here)
        pageSize = 80
        if offset = 0 then pageSize = 24
        path = utServerSchedulePath(winStart, winEnd, offset, pageSize, ids)
        ' a channel just changed: the server builds its guide afresh
        if first and m.top.refreshServer then path = path + "&refresh=1"
        answer = guideServerGet(origin, token, path)
        if answer = invalid
            if published = 0
                print "[guide] the server's schedule isn't there: building here"
                m.serverOff = true
                return false
            end if
            exit while
        end if
        baseSec = utServerBaseSec(answer)
        if published = 0
            ' the server's clock: the screen's day label without
            ' waiting for the catalog (which used to carry it)
            clk = utParseGuideClock(answer)
            if clk.has then m.top.serverClock = clk
        end if
        if ids = invalid and total < 0
            total = hmIntOrDef(answer.total, 0)
            m.top.guideTotal = live.Count() + total
        end if
        chunk = []
        if published = 0
            for each c in live
                chunk.Push(c)
            end for
        end if
        rows = answer.channels
        if rows = invalid then rows = []
        for each c in rows
            ch = utServerChannel(c, baseSec, base)
            if ch.id <> "" and not sent.DoesExist(ch.id)
                sent[ch.id] = true
                chunk.Push(ch)
            end if
        end for
        if ids = invalid then offset = offset + rows.Count()
        first = false
        if chunk.Count() > 0
            stripMusicPools(chunk)
            m.top.guideWinStart = winStart
            m.top.guideWinEnd = winEnd
            m.top.guideDayStartMs = dayStartMs
            deltaSeq = deltaSeq + 1
            m.top.guideDelta = { seq: deltaSeq, channels: chunk }
            published = published + chunk.Count()
            print "[guide] server "; published; " channels at "; gclk.TotalMilliseconds(); "ms"
        end if
        chunk = invalid
        ' the favourites' page is followed by the numbered pages
        if ids = invalid and (rows.Count() = 0 or (total >= 0 and offset >= total)) then exit while
    end while
    if total < 0 then m.top.guideTotal = published
    ' the channel builder's pickers (genres, youtube channels) still
    ' come from the catalog: decoded last, after the guide is up
    data = m.top.catalogData
    if data <> invalid and data.Count() > 0
        m.catalog = invalid
        m.catalog = hmDecodeCatalog(data)
        data = invalid
        m.top.catalogData = {}
        m.top.catalogSummary = {
            genreOptions: utMakeChannelGenres(m.catalog),
            ytOptions: utMakeChannelYoutubeChannels(m.catalog),
            pickables: utMakePickables(m.catalog)
        }
    end if
    m.top.guideWinStart = winStart
    m.top.guideWinEnd = winEnd
    m.top.guideDayStartMs = dayStartMs
    m.top.done = true
    return true
end function

' A GET of the server's schedule with this device's token:
' the answer's JSON, or invalid for anything but a success
' (404 on a server from before it, a failure, no answer).
' 202 means the day's schedule is still being made: asked
' again shortly, for up to a minute.
function guideServerGet(origin as string, token as string, path as string) as dynamic
    tries = 0
    busy = 0
    while tries < 30
        tries = tries + 1
        port = CreateObject("roMessagePort")
        xfer = CreateObject("roUrlTransfer")
        xfer.SetMessagePort(port)
        xfer.SetUrl(origin + path)
        if lcase(left(origin, 8)) = "https://"
            xfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
            xfer.EnablePeerVerification(true)
            xfer.EnableHostVerification(false)
        end if
        if token <> "" then xfer.AddHeader("Authorization", "Bearer " + token)
        if not xfer.AsyncGetToString() then return invalid
        code = 0
        body = ""
        span = CreateObject("roTimespan")
        while span.TotalMilliseconds() < 25000
            msg = wait(200, port)
            if msg <> invalid and rkType(msg) = "roUrlEvent"
                code = msg.GetResponseCode()
                body = msg.GetString()
                exit while
            end if
        end while
        if code = 202
            sleep(2000)
        else if code = 503 and busy < 3
            ' the server's request watchdog turning calls away for a
            ' moment (every thread busy): wait it out, don't give the
            ' server's schedule up for the session over it. a guide the
            ' server can't build answers 500
            busy = busy + 1
            print "[guide] the server is busy: asking again"
            sleep(1500 * busy)
        else if code >= 200 and code < 300
            parsed = ParseJSON(body)
            if parsed <> invalid and rkType(parsed) = "roAssociativeArray" and parsed.channels <> invalid then return parsed
            return invalid
        else
            return invalid
        end if
    end while
    return invalid
end function
