' LibraryBuildTask.brs — see LibraryBuildTask.xml for the
' contract. The derivation below is LibraryScreen's old
' rebuildData() body, moved verbatim onto a Task thread.

sub init()
    m.top.functionName = "runTask"
end sub

sub runTask()
    catalog = m.top.catalogIn
    if m.top.catalogData <> invalid
        catalog = hmDecodeCatalog(m.top.catalogData)
    end if
    if catalog = invalid
        ' No catalog at all: still hand back a complete,
        ' empty result set — the screen applies the outputs
        ' unconditionally and draws the empty page.
        m.top.pageItems = []
        m.top.rowItems = []
        m.top.sortables = []
        m.top.decades = []
        m.top.knowsWatch = false
        m.top.shelves = []
        m.top.genreCounts = []
        m.top.namedGroups = []
        m.top.pageCount = 0
        m.top.done = true
        return
    end if
    kind = m.top.kind
    pageItems = vdPageItems(catalog, kind, m.top.libraryId)
    copies = hmBuildCopies(catalog)
    if kind = "movie"
        rowItems = hmCopiesMovies(copies, pageItems)
    else
        rowItems = hmCopiesShows(copies, pageItems)
    end if
    sortables = vdBuildSortables(m.top.base, pageItems, kind)
    decades = vdLibraryDecades(sortables)
    knowsWatch = vdKnowsWatch(sortables)
    hubCols = vdHubCollections(m.top.collections, kind)
    shelves = []
    genreCounts = []
    namedGroups = []
    if kind = "movie"
        shelves = vdMovieShelves(m.top.base, rowItems, pageItems, hubCols, m.top.year)
        genreCounts = vdGenreCounts(rowItems)
        namedGroups = vdNamedGroups(rowItems)
    else
        recentEps = vdPageRecentEpisodes(catalog, pageItems)
        shelves = vdShowShelves(m.top.base, rowItems, pageItems, recentEps, hubCols)
        genreCounts = vdGenreCounts(pageItems)
        nets = vdNetworks(pageItems)
        for each n in nets
            namedGroups.Push({ name: n.name, items: n.shows })
        end for
    end if
    m.top.catalogOut = catalog
    m.top.pageItems = pageItems
    m.top.rowItems = rowItems
    m.top.sortables = sortables
    m.top.decades = decades
    m.top.knowsWatch = knowsWatch
    m.top.shelves = shelves
    m.top.genreCounts = genreCounts
    m.top.namedGroups = namedGroups
    m.top.pageCount = pageItems.Count()
    m.top.done = true
end sub
