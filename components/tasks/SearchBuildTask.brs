' SearchBuildTask.brs — see SearchBuildTask.xml for the
' contract. Runs the catalog decode, the guide parses,
' the search-text stamping and the guide channel build
' on a Task thread so a large library cannot trip the
' render thread's watchdog while Search loads.

sub init()
    m.top.functionName = "runTask"
end sub

sub runTask()
    catalog = m.top.catalogIn
    clock = m.top.clockIn
    homeItems = m.top.homeItemsIn
    if m.top.catalogData <> invalid
        ' The catalog changed: decode and parse it here,
        ' once. (SearchScreen used to decode on the
        ' render thread in onApiResult.)
        catalog = hmDecodeCatalog(m.top.catalogData)
        clock = utParseGuideClock(m.top.catalogData)
        homeItems = utParseGuideHome(m.top.catalogData)
        ' the per-item search text rides the decoded
        ' catalog: built once here, a query later is an
        ' instr per token over the ready string
        seBuildSearchIndex(catalog)
    end if
    cands = []
    if catalog <> invalid
        ' the channel build, verbatim from the screen's
        ' old rebuildChannels: the empty song / playlist-
        ' detail pools are the screen's documented
        ' DIVERGENCE (cold guide cache parity)
        nowSec = m.top.nowSec
        offsetMin = invalid
        if clock <> invalid then offsetMin = clock.offsetMin
        raw = utBuildRawChannels(catalog, homeItems, [], [], m.top.musicChannels, m.top.collections, m.top.saved, m.top.base, nowSec * 1000&)
        finished = utFinishChannels(raw, m.top.lineup, [], invalid, nowSec - 1800, nowSec + 14400, offsetMin, m.top.base)
        cands = seChannelCandidates(finished, nowSec)
        seStampChannelText(cands)
    end if
    m.top.catalogOut = catalog
    m.top.clockOut = clock
    m.top.homeItemsOut = homeItems
    m.top.channelCands = cands
    m.top.done = true
end sub
