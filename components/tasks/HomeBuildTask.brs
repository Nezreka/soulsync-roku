' HomeBuildTask.brs — see HomeBuildTask.xml for the contract.
' Runs the catalog decode, the copies grouping and the shelf
' build on a Task thread so a large library cannot trip the
' render thread's watchdog while Home loads.

sub init()
    m.top.functionName = "runTask"
end sub

sub runTask()
    ' Every read of an assocarray field is a full deep copy, and a
    ' real catalog is tens of MB: read each big field ONCE, and only
    ' the one this build needs (two reads per field plus the unused
    ' catalogIn put Home over the channel memory limit on a real
    ' library, EXIT_CHANNEL_MEM_LIMIT_FG, Dec 11 2026).
    decoded = false
    clock = CreateObject("roTimespan")
    data = m.top.catalogData
    print "[home] task read catalog field "; clock.TotalMilliseconds(); "ms"
    if data <> invalid and data.Count() > 0
        ' The catalog changed: decode and group it here, once.
        ' (HomeScreen used to decode on the render thread in
        ' onApiResult AND again in finishLoad.)
        clock.Mark()
        catalog = hmDecodeCatalog(data)
        print "[home] task decode "; clock.TotalMilliseconds(); "ms"
        data = invalid
        m.top.catalogData = {}
        clock.Mark()
        copies = hmBuildCopies(catalog)
        print "[home] task copies "; clock.TotalMilliseconds(); "ms"
        decoded = true
    else
        data = invalid
        catalog = m.top.catalogIn
        copies = m.top.copiesIn
    end if
    ctx = {
        base: m.top.base, catalog: catalog, copies: copies,
        continueItems: m.top.continueItems, watchlist: m.top.watchlist,
        albums: m.top.albums, podcasts: m.top.podcasts, books: m.top.books,
        collections: m.top.collections, discover: m.top.discover,
        month0: m.top.month0, dayOfMonth: m.top.dayOfMonth
    }
    clock.Mark()
    shelves = hmBuildShelves(m.top.layout, ctx)
    print "[home] task shelves "; clock.TotalMilliseconds(); "ms "; shelves.Count(); " rows"
    clock.Mark()
    ' hand the catalog back only when this build decoded it: the
    ' screen already holds the one it passed in
    if decoded
        ctx = invalid
        m.top.catalogOut = catalog
        catalog = invalid
        m.top.copiesOut = copies
        copies = invalid
    end if
    m.top.shelves = shelves
    print "[home] task publish "; clock.TotalMilliseconds(); "ms"
    m.top.done = true
end sub
