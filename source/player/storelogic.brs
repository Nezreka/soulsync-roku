' storelogic.brs: what CatalogStoreTask derives from the session's one
' decoded catalog (see components/tasks/CatalogStoreTask.xml), and its
' own http get (the store runs no ApiTask: it fetches on its thread so
' the catalog never crosses a field).

' LibraryBuildTask's derivation over a catalog already decoded and
' grouped (the store keeps both between pages)
function slDeriveLibrary(catalog as object, copies as object, kind as string, libraryId as integer, base as string, collections as dynamic, year as integer) as object
    if collections = invalid then collections = []
    pageItems = vdPageItems(catalog, kind, libraryId)
    if kind = "movie"
        rowItems = hmCopiesMovies(copies, pageItems)
    else
        rowItems = hmCopiesShows(copies, pageItems)
    end if
    sortables = vdBuildSortables(base, pageItems, kind)
    hubCols = vdHubCollections(collections, kind)
    shelves = []
    genreCounts = []
    namedGroups = []
    if kind = "movie"
        shelves = vdMovieShelves(base, rowItems, pageItems, hubCols, year)
        genreCounts = vdGenreCounts(rowItems)
        namedGroups = vdNamedGroups(rowItems)
    else
        recentEps = vdPageRecentEpisodes(catalog, pageItems)
        shelves = vdShowShelves(base, rowItems, pageItems, recentEps, hubCols)
        genreCounts = vdGenreCounts(pageItems)
        for each n in vdNetworks(pageItems)
            namedGroups.Push({ name: n.name, items: n.shows })
        end for
    end if
    return {
        pageItems: pageItems, rowItems: rowItems, sortables: sortables,
        decades: vdLibraryDecades(sortables), knowsWatch: vdKnowsWatch(sortables),
        shelves: shelves, genreCounts: genreCounts, namedGroups: namedGroups,
        pageCount: pageItems.Count()
    }
end function

function slEmptyLibrary() as object
    return {
        pageItems: [], rowItems: [], sortables: [], decades: [], knowsWatch: false,
        shelves: [], genreCounts: [], namedGroups: [], pageCount: 0
    }
end function

function slBodyHash(body as string) as string
    if body = "" then return ""
    ba = CreateObject("roByteArray")
    ba.FromAsciiString(body)
    dig = CreateObject("roEVPDigest")
    dig.Setup("md5")
    return dig.Process(ba) + "-" + len(body).toStr()
end function

' ApiTask.apiIsRevocation
function slIsRevocation(body as string) as boolean
    q = chr(34)
    if instr(1, body, q + "device_token_invalid" + q) > 0 then return true
    if instr(1, body, q + "device_pick_expired" + q) > 0 then return true
    return false
end function

' ApiTask.apiHttp's GET: CA bundle + peer verification on https (host
' verification on connect hostnames), 20 s deadline. {code, body} or
' invalid on a transport failure
function slHttpGet(url as string, token as string) as object
    ' failed at once: no network yet (a Roku that just woke), asked again
    ' like ApiTask's reads
    clock = CreateObject("roTimespan")
    for each pause in [500, 1200, 2500, 0]
        clock.Mark()
        got = slHttpOnce(url, token)
        if got <> invalid or pause = 0 or clock.TotalMilliseconds() > 3000 then return got
        sleep(pause)
    end for
    return invalid
end function

function slHttpOnce(url as string, token as string) as object
    port = CreateObject("roMessagePort")
    xfer = CreateObject("roUrlTransfer")
    xfer.SetMessagePort(port)
    xfer.SetUrl(url)
    xfer.RetainBodyOnError(true)
    if lcase(left(url, 8)) = "https://"
        xfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
        xfer.EnablePeerVerification(true)
        rest = mid(url, 9)
        host = rest
        cut = instr(1, rest, "/")
        if cut > 0 then host = left(rest, cut - 1)
        cut = instr(1, host, ":")
        if cut > 0 then host = left(host, cut - 1)
        connect = right(host, len(".connect.ssync.net")) = ".connect.ssync.net"
        xfer.EnableHostVerification(connect)
    end if
    if token <> "" then xfer.AddHeader("Authorization", "Bearer " + token)
    xfer.SetRequest("GET")
    if not xfer.AsyncGetToString() then return invalid
    span = CreateObject("roTimespan")
    while span.TotalMilliseconds() < 20000
        msg = wait(250, port)
        if msg <> invalid and type(msg) = "roUrlEvent"
            if msg.GetResponseCode() < 0 then return invalid
            return { code: msg.GetResponseCode(), body: msg.GetString() }
        end if
    end while
    xfer.AsyncCancel()
    return invalid
end function
