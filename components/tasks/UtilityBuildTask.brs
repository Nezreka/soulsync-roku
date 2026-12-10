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
    else
        runGuideBuild()
    end if
end sub

sub runGuideBuild()
    catalog = m.top.catalogIn
    if m.top.catalogData <> invalid
        catalog = hmDecodeCatalog(m.top.catalogData)
    end if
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
    chans = utFinishChannels(raw, m.top.lineup, m.top.premieres, m.top.commercials, winStart, winEnd, offMin, m.top.base)
    live = utBuildLiveChannels(m.top.liveChannels, m.top.livePrograms, winStart, winEnd, m.top.base)
    all = []
    for each c in live
        all.Push(c)
    end for
    for each c in chans
        all.Push(c)
    end for
    m.top.catalogOut = catalog
    m.top.guideRaw = raw
    m.top.guideChannels = all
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
