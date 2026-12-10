' HomeBuildTask.brs — see HomeBuildTask.xml for the contract.
' Runs the catalog decode, the copies grouping and the shelf
' build on a Task thread so a large library cannot trip the
' render thread's watchdog while Home loads.

sub init()
    m.top.functionName = "runTask"
end sub

sub runTask()
    catalog = m.top.catalogIn
    copies = m.top.copiesIn
    if m.top.catalogData <> invalid
        ' The catalog changed: decode and group it here, once.
        ' (HomeScreen used to decode on the render thread in
        ' onApiResult AND again in finishLoad.)
        catalog = hmDecodeCatalog(m.top.catalogData)
        copies = hmBuildCopies(catalog)
    end if
    ctx = {
        base: m.top.base, catalog: catalog, copies: copies,
        continueItems: m.top.continueItems, watchlist: m.top.watchlist,
        albums: m.top.albums, podcasts: m.top.podcasts, books: m.top.books,
        collections: m.top.collections, discover: m.top.discover,
        month0: m.top.month0, dayOfMonth: m.top.dayOfMonth
    }
    shelves = hmBuildShelves(m.top.layout, ctx)
    m.top.catalogOut = catalog
    m.top.copiesOut = copies
    m.top.shelves = shelves
    m.top.done = true
end sub
