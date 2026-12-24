' HomeBuildTask.brs — see HomeBuildTask.xml for the contract.
' Runs the catalog decode, the copies grouping and the shelf
' build on a Task thread so a large library cannot trip the
' render thread's watchdog while Home loads.
'
' The task stays alive and KEEPS the decoded catalog + copies
' on its own thread: every assocarray field crossing is a full
' deep copy, and shipping the decoded catalog back and forth on
' each rebuild cost ~100 MB on a 9016-movie library, which put
' Home past the channel memory limit on its first refresh
' (EXIT_CHANNEL_MEM_LIMIT_FG, Dec 11 2026). The screen gets a
' small summary instead.

sub init()
    m.top.functionName = "runTask"
end sub

sub runTask()
    port = CreateObject("roMessagePort")
    m.top.observeField("request", port)
    m.catalog = invalid
    m.copies = invalid
    m.summary = hmCatalogSummary(invalid)
    ' the first request's inputs were set before RUN
    buildOnce()
    while true
        msg = wait(0, port)
        if type(msg) = "roSGNodeEvent" and msg.getField() = "request" then buildOnce()
    end while
end sub

sub buildOnce()
    clock = CreateObject("roTimespan")
    data = m.top.catalogData
    print "[home] task read catalog field "; clock.TotalMilliseconds(); "ms"
    decoded = false
    if data <> invalid and data.Count() > 0
        clock.Mark()
        m.catalog = invalid
        m.copies = invalid
        m.catalog = hmDecodeCatalog(data)
        print "[home] task decode "; clock.TotalMilliseconds(); "ms"
        data = invalid
        m.top.catalogData = {}
        clock.Mark()
        m.copies = hmBuildCopies(m.catalog)
        print "[home] task copies "; clock.TotalMilliseconds(); "ms"
        m.summary = hmCatalogSummary(m.catalog)
        decoded = true
    end if
    data = invalid
    if m.catalog = invalid
        m.catalog = hmDecodeCatalog(invalid)
        m.copies = hmBuildCopies(m.catalog)
    end if
    if decoded then m.hadCatalog = true
    ctx = {
        base: m.top.base, catalog: m.catalog, copies: m.copies,
        continueItems: m.top.continueItems, watchlist: m.top.watchlist,
        albums: m.top.albums, podcasts: m.top.podcasts, books: m.top.books,
        collections: m.top.collections, discover: m.top.discover, favChannels: m.top.favChannels,
        month0: m.top.month0, dayOfMonth: m.top.dayOfMonth
    }
    clock.Mark()
    shelves = hmBuildShelves(m.top.layout, ctx)
    ctx = invalid
    print "[home] task shelves "; clock.TotalMilliseconds(); "ms "; shelves.Count(); " rows"
    clock.Mark()
    if decoded then m.top.summary = m.summary
    ' the same rows as on screen: say so and skip the copy + redraw
    ' (every 60 s refresh and every return to Home rebuilt and redrew
    ' hundreds of nodes for nothing, a hitch mid-browse)
    sig = FormatJSON(shelves)
    if sig <> "" and sig = m.top.lastSig
        m.top.unchanged = true
        print "[home] task unchanged "; clock.TotalMilliseconds(); "ms"
    else
        m.top.unchanged = false
        m.top.shelvesSig = sig
        m.top.shelves = shelves
        path = m.top.snapPath
        ' built without a catalog: never saved as the next launch's Home
        if path <> "" and sig <> "" and m.hadCatalog = true then WriteAsciiFile(path, sig)
        print "[home] task publish "; clock.TotalMilliseconds(); "ms "; len(sig); "b"
    end if
    sig = ""
    shelves = invalid
    m.top.done = true
end sub
