' CatalogStoreTask.brs: see CatalogStoreTask.xml for the contract.

sub init()
    m.top.functionName = "runTask"
end sub

sub runTask()
    port = CreateObject("roMessagePort")
    m.top.observeField("request", port)
    storeDrop()
    while true
        msg = wait(0, port)
        if type(msg) = "roSGNodeEvent" and msg.getField() = "request"
            req = msg.getData()
            if req <> invalid and rkType(req) = "roAssociativeArray" then storeHandle(req)
        end if
    end while
end sub

sub storeDrop()
    m.catalog = invalid
    m.copies = invalid
    m.summary = invalid
    m.summarySig = ""
    m.hash = ""
    m.fetchedAt = -100000
    m.key = ""
    m.rowCache = {}
end sub

sub storeHandle(req as object)
    op = hmPrimStr(req.op)
    if op = "release"
        storeDrop()
        print "[store] released"
        return
    end if
    maxAge = 120
    if req.DoesExist("maxAge") and req.maxAge <> invalid then maxAge = int(req.maxAge)
    got = storeEnsure(maxAge)
    ' prefetch: Home asks for the catalog the moment it starts loading,
    ' so the fetch + decode run while Continue Watching and the layout
    ' are still on their way (the build used to start only after them)
    if op = "home"
        storeHome(req, got)
    else if op = "library"
        storeLibrary(req, got)
    end if
end sub

' the catalog for the vault's profile + server, fetched when older
' than maxAge seconds (or never fetched, or another profile's).
' an unchanged body keeps the decoded catalog as it is.
' returns { outcome, changed }
function storeEnsure(maxAge as integer) as object
    record = vaultLoad()
    if record = invalid then return { outcome: "unreachable", changed: false }
    base = vaultPlaceBase(record)
    while right(base, 1) = "/"
        base = left(base, len(base) - 1)
    end while
    key = base + "|" + record.profile_id
    if key <> m.key then storeDrop()
    now = CreateObject("roDateTime").AsSeconds()
    if m.catalog <> invalid and (now - m.fetchedAt) < maxAge then return { outcome: "success", changed: false }
    clock = CreateObject("roTimespan")
    res = slHttpGet(base + "/api/player/video-catalog", record.device_token)
    fetchMs = clock.TotalMilliseconds()
    if res = invalid
        print "[store] catalog -> no answer"
        return { outcome: "unreachable", changed: false }
    end if
    print "[store] catalog -> "; res.code; " "; fetchMs; "ms "; len(res.body); "b"
    if res.code = 401 and slIsRevocation(res.body) then return { outcome: "unauthorized", changed: false }
    if res.code < 200 or res.code >= 300 then return { outcome: "http_error", changed: false }
    m.key = key
    m.fetchedAt = now
    h = slBodyHash(res.body)
    if h = m.hash and m.catalog <> invalid
        print "[store] catalog unchanged"
        return { outcome: "success", changed: false }
    end if
    clock.Mark()
    parsed = ParseJSON(res.body)
    res = invalid
    parseMs = clock.TotalMilliseconds()
    m.catalog = invalid
    m.copies = invalid
    m.rowCache = {}
    m.catalog = hmDecodeCatalog(parsed)
    parsed = invalid
    decodeMs = clock.TotalMilliseconds()
    m.copies = hmBuildCopies(m.catalog)
    copiesMs = clock.TotalMilliseconds()
    m.summary = hmCatalogSummary(m.catalog)
    m.summarySig = FormatJSON(m.summary)
    m.hash = h
    print "[store] decoded "; clock.TotalMilliseconds(); "ms (parse "; parseMs; " decode "; decodeMs - parseMs; " copies "; copiesMs - decodeMs; ")  movies "; m.catalog.movies.Count(); " shows "; m.catalog.shows.Count()
    return { outcome: "success", changed: true }
end function

sub storeHome(req as object, got as object)
    ' partial: built without a catalog (it didn't come), so short of most
    ' rows. never saved as the next launch's Home
    out = { id: req.id, outcome: got.outcome, partial: false, unchanged: false, shelves: [], shelvesSig: "", summary: invalid, summarySig: "" }
    if got.outcome = "unauthorized"
        m.top.homeOut = out
        return
    end if
    catalog = m.catalog
    copies = m.copies
    if catalog = invalid
        ' no catalog (unreachable): Home still builds what it has
        catalog = hmDecodeCatalog(invalid)
        copies = hmBuildCopies(catalog)
        out.partial = true
    end if
    clock = CreateObject("roTimespan")
    ctx = {
        base: req.base, catalog: catalog, copies: copies,
        continueItems: req.continueItems, watchlist: req.watchlist,
        albums: req.albums, podcasts: req.podcasts, books: req.books,
        collections: req.collections, discover: req.discover, favChannels: req.favChannels,
        month0: req.month0, dayOfMonth: req.dayOfMonth
    }
    if m.catalog <> invalid then ctx.rowCache = m.rowCache
    shelves = hmBuildShelves(req.layout, ctx)
    ctx = invalid
    catalog = invalid
    copies = invalid
    sig = FormatJSON(shelves)
    if m.summary <> invalid
        out.summary = m.summary
        out.summarySig = m.summarySig
    end if
    if sig <> "" and sig = hmPrimStr(req.lastSig)
        out.unchanged = true
        print "[store] home unchanged "; clock.TotalMilliseconds(); "ms"
    else
        out.shelves = shelves
        out.shelvesSig = sig
        path = hmPrimStr(req.snapPath)
        if path <> "" and sig <> "" and not out.partial then WriteAsciiFile(path, sig)
        print "[store] home built "; clock.TotalMilliseconds(); "ms "; shelves.Count(); " rows "; len(sig); "b"
    end if
    m.top.homeOut = out
end sub

sub storeLibrary(req as object, got as object)
    clock = CreateObject("roTimespan")
    out = invalid
    if got.outcome = "unauthorized"
        out = { outcome: "unauthorized" }
    else if m.catalog = invalid
        out = slEmptyLibrary()
        out.outcome = got.outcome
    else
        out = slDeriveLibrary(m.catalog, m.copies, req.kind, req.libraryId, req.base, req.collections, req.year)
        out.outcome = "success"
    end if
    out.id = req.id
    print "[store] library "; hmPrimStr(req.kind); " "; clock.TotalMilliseconds(); "ms"
    m.top.libraryOut = out
end sub
