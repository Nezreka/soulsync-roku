' sidebarlogic.brs — the TV sidebar's data model as pure logic:
' which places exist, in what order, with what labels, badges
' and selection, plus the wire parses that feed it.
'
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of the Android TV sidebar at Android
' main dece11d (0.8.4):
'   - PlayerShell.kt: PlayerSidebar's place construction (the
'     fixed places, the WATCH / LISTEN sections, the footer),
'     its is*Sel selection mapping, PlayerNavPrefs, and the
'     shell's badge sources (fetchPresence / NotificationCenter
'     / fetchMyDownloads / fetchActiveDeviceProfile).
'   - core/player NavOrder.kt: arrange() and shown(), ported
'     as sbNavArrange / sbNavShown.
'   - core/player PlayerModels.kt: PlayerSettings'
'     effectiveSidebarOrder / effectiveSidebarHidden,
'     ServerPrefs, PlayerLibrary.hasOwnPage, WatchingSession,
'     MyDownloadsResponse, DeviceProfileInfo.
'   - core/player PlayerNotifications.kt: NotificationsJson
'     .parseFeed's unread read.
'   - core/player SidebarWeather.kt: SidebarWeather.parse,
'     tempLabel, Holidays.on / localDate (for the header's
'     weather label, SidebarSky.kt's SidebarWeatherLabel).
' The component (components/widgets/Sidebar.brs) renders the
' model built here; MainScene owns the fetches.
'
' Material icons by name (sbGlyphFor), as android draws them —
' the port's standing treatment (HomeScreen's header note);
' the label text is Android's everywhere.
' The sky itself (SidebarSky / WeatherScene / HolidayScene /
' SidebarHolidayProps) is drawn by the Sidebar component from
' the conditions AA built here (sbSceneConditions /
' sbHolidayMoment): a sprite-and-timer reconstruction, since
' SceneGraph has no canvas. DIVERGENCE (platform): no
' additive blending and no blur on Roku, so Android's glows
' and fireworks read flatter — plain alpha sprites, baked
' offline by tools/make_assets.py. The parse below keeps the
' full snapshot the scene reads, exactly as SidebarWeather
' .parse does.

' ------------------------------------------------------------ NavOrder

' NavOrder.HOME: the one place hiding can never remove.
function sbHomePlaceId() as string
    return "/player"
end function

' NavOrder.arrange(ids, order, hidden): the saved places
' first, in their order; a place the order doesn't name keeps
' its usual spot after them; a saved place the player doesn't
' have is skipped; a hidden place is left out, but never Home.
' hiddenSet is a set AA ({id: true}). Kotlin's associate keeps
' the LAST rank for a duplicated id in order; the sort is
' stable (sortedWith), mirrored by the insertion sort here.
function sbNavArrange(ids as object, order as object, hiddenSet as object) as object
    rank = {}
    if order <> invalid
        for i = 0 to order.Count() - 1
            rank[order[i]] = i
        end for
    end if
    deco = []
    if ids <> invalid
        for i = 0 to ids.Count() - 1
            id = ids[i]
            gone = id <> sbHomePlaceId() and hiddenSet <> invalid and hiddenSet.DoesExist(id)
            if not gone
                entry = { id: id, idx: i, grouped: 1, key: i }
                if rank.DoesExist(id)
                    entry.grouped = 0
                    entry.key = rank[id]
                end if
                deco.Push(entry)
            end if
        end for
    end if
    ' stable insertion sort by (grouped, key)
    for i = 1 to deco.Count() - 1
        cur = deco[i]
        j = i - 1
        while j >= 0 and sbDecoAfter(deco[j], cur)
            deco[j + 1] = deco[j]
            j = j - 1
        end while
        deco[j + 1] = cur
    end for
    out = []
    for each entry in deco
        out.Push(entry.id)
    end for
    return out
end function

function sbDecoAfter(a as object, b as object) as boolean
    if a.grouped <> b.grouped then return a.grouped > b.grouped
    return a.key > b.key
end function

' NavOrder.shown(id, hidden)
function sbNavShown(id as string, hiddenSet as object) as boolean
    if id = sbHomePlaceId() then return true
    if hiddenSet = invalid then return true
    return not hiddenSet.DoesExist(id)
end function

' -------------------------------------------------- effective sidebar state

' PlayerSettingsEnvelope.server (PlayerModels.kt): what the
' admin set for everyone in player setup. data is the whole
' settings response AA ({settings, server}).
function sbParseServerPrefs(data as dynamic) as object
    out = { name: "", sidebar_order: [], sidebar_hidden: [] }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    srv = data.server
    if srv = invalid or rkType(srv) <> "roAssociativeArray" then return out
    out.name = hmPrimStr(srv.name)
    out.sidebar_order = hmStringList(srv.sidebar_order)
    out.sidebar_hidden = hmStringList(srv.sidebar_hidden)
    return out
end function

' PlayerSettings.effectiveSidebarOrder: this profile's own
' order, else the server's. settings is hmParseSettings' AA.
function sbEffectiveOrder(settings as object, serverPrefs as object) as object
    if settings <> invalid and settings.DoesExist("sidebar_order") and rkType(settings.sidebar_order) = "roArray" and settings.sidebar_order.Count() > 0
        return settings.sidebar_order
    end if
    if serverPrefs <> invalid and serverPrefs.DoesExist("sidebar_order") then return serverPrefs.sidebar_order
    return []
end function

' PlayerSettings.effectiveSidebarHidden: what the server
' hides for everyone, plus what this profile hid, as a set AA.
function sbEffectiveHiddenSet(settings as object, serverPrefs as object) as object
    set = {}
    if serverPrefs <> invalid and serverPrefs.DoesExist("sidebar_hidden") and rkType(serverPrefs.sidebar_hidden) = "roArray"
        for each id in serverPrefs.sidebar_hidden
            set[id] = true
        end for
    end if
    if settings <> invalid and settings.DoesExist("sidebar_hidden") and rkType(settings.sidebar_hidden) = "roArray"
        for each id in settings.sidebar_hidden
            set[id] = true
        end for
    end if
    return set
end function

' ------------------------------------------------------------ libraries

' PlayerLibrary.hasOwnPage: own_page, or a home videos
' library (it is never part of Movies or TV Shows). libraries
' are hmDecodeCatalog's library AAs.
function sbHasOwnPage(lib as object) as boolean
    if lib = invalid then return false
    if lib.DoesExist("ownPage") and lib.ownPage = true then return true
    return lib.DoesExist("kind") and lib.kind = "home"
end function

' HomeWarmCache's ownPageLibraries: the catalog's libraries
' with a page of their own, in catalog order.
function sbOwnPageLibraries(libraries as object) as object
    out = []
    if libraries = invalid then return out
    for each lib in libraries
        if sbHasOwnPage(lib) then out.Push(lib)
    end for
    return out
end function

' PlayerSidebar's libraryPlaces(kind): one place per own-page
' library of the kind, in catalog order. A movie/show library
' is labelled with its name as-is; a home videos library
' falls back to "Home videos" when its name is blank
' (lib.name.ifBlank { "Home videos" }).
function sbLibraryPlaces(libraries as object, kind as string) as object
    out = []
    for each lib in sbOwnPageLibraries(libraries)
        if lib.kind = kind
            place = { id: "lib:" + lib.idStr, label: lib.name, dest: "Library", destId: lib.idStr, placeKind: kind, mediaType: "" }
            if kind = "home"
                if place.label = "" then place.label = "Home videos"
                place.dest = "HomeVideos"
            end if
            out.Push(place)
        end if
    end for
    return out
end function

' ------------------------------------------------------------ places

' The fixed places and the two sections' places, exactly as
' PlayerSidebar builds them (ids are the web player's place
' ids; the fixed top places are SidebarItems, not places, and
' carry Roku destination ids of their own: "search",
' "profile", and the footer's "admin" / "downloads" /
' "notifications" / "settings" / "collapse").
function sbFixedPlace(id as string, label as string, dest as string) as object
    return { id: id, label: label, dest: dest, destId: "", placeKind: "", mediaType: "" }
end function

' PlayerSidebar's watchPlaces: Movies, the movie libraries,
' TV Shows, the show libraries, YouTube, Video playlists,
' the home videos libraries.
function sbWatchPlaces(libraries as object) as object
    out = [sbFixedPlace("/player/movies", "Movies", "Movies")]
    for each p in sbLibraryPlaces(libraries, "movie")
        out.Push(p)
    end for
    out.Push(sbFixedPlace("/player/tv", "TV Shows", "Tv"))
    for each p in sbLibraryPlaces(libraries, "show")
        out.Push(p)
    end for
    out.Push(sbFixedPlace("/player/youtube", "YouTube", "YouTube"))
    out.Push(sbFixedPlace("/player/video-playlists", "Video playlists", "VideoPlaylists"))
    for each p in sbLibraryPlaces(libraries, "home")
        out.Push(p)
    end for
    return out
end function

' PlayerSidebar's listenPlaces.
function sbListenPlaces() as object
    return [
        sbFixedPlace("/player/music", "Music", "Music"),
        sbFixedPlace("/player/music/playlists", "Playlists", "Playlists"),
        sbFixedPlace("/player/podcasts", "Podcasts", "Podcasts"),
        sbFixedPlace("/player/audiobooks", "Audiobooks", "Audiobooks")
    ]
end function

' ------------------------------------------------------------ selection

' PlayerSidebar's is*Sel mapping, over the shell's current
' destination AA {dest, id, mediaType} (dest is the Roku
' destination kind: "Home", "MovieDetail", "Library", ... —
' the PlayerDestination kinds by name). placeKind is the
' library kind for lib: places ("" for the rest).
function sbIsSelected(placeId as string, placeKind as string, current as object, isAdmin as boolean) as boolean
    dest = ""
    curId = ""
    mediaType = ""
    if current <> invalid
        if current.DoesExist("dest") then dest = current.dest
        if current.DoesExist("id") then curId = current.id
        if current.DoesExist("mediaType") then mediaType = current.mediaType
    end if
    if placeId = "search" then return dest = "Search" or dest = "SearchQuery"
    if placeId = "/player" then return dest = "Home"
    if placeId = "/player/guide" then return dest = "Guide"
    if placeId = "/player/calendar" then return dest = "Calendar"
    if placeId = "/player/watchlist" then return dest = "Watchlist"
    if placeId = "/player/ratings" then return dest = "YourRatings"
    if placeId = "/player/watching" then return dest = "WatchingNow"
    if placeId = "/player/social" then return dest = "Social"
    if placeId = "/player/movies"
        return dest = "Movies" or dest = "MovieDetail" or (dest = "CollectionDetail" and mediaType = "movie")
    end if
    if placeId = "/player/tv"
        return dest = "Tv" or dest = "ShowDetail" or dest = "EpisodeDetail" or (dest = "CollectionDetail" and mediaType <> "movie")
    end if
    if placeId = "/player/youtube" then return dest = "YouTube" or dest = "YouTubeChannel"
    if placeId = "/player/video-playlists" then return dest = "VideoPlaylists"
    if placeId = "/player/music"
        return dest = "Music" or dest = "AlbumDetail" or dest = "ArtistDetail"
    end if
    if placeId = "/player/music/playlists"
        return dest = "Playlists" or dest = "PlaylistDetail" or dest = "DiscoverPlaylistDetail"
    end if
    if placeId = "/player/podcasts" then return dest = "Podcasts" or dest = "PodcastDetail"
    if placeId = "/player/audiobooks" then return dest = "Audiobooks" or dest = "AudiobookDetail"
    if left(placeId, 4) = "lib:"
        libId = mid(placeId, 5)
        if placeKind = "home"
            return (dest = "HomeVideos" or dest = "HomeVideoAlbum") and curId = libId
        end if
        return dest = "Library" and curId = libId
    end if
    if placeId = "admin"
        return isAdmin and (dest = "AdminUsers" or dest = "Downloads")
    end if
    if placeId = "downloads"
        return (not isAdmin) and dest = "Downloads"
    end if
    if placeId = "notifications" then return dest = "Notifications"
    if placeId = "settings" then return dest = "Settings"
    return false
end function

' ------------------------------------------------------------ glyphs

' the material icon android draws for each place (SidebarPlace.icon and
' the fixed items' Icons.Default.*), by its pkg:/images/icons name
function sbGlyphFor(placeId as string, placeKind as string) as string
    if placeId = "search" then return "search"
    if placeId = "leavevisit" or placeId = "leavedemo" then return "arrow_back"
    if placeId = "/player" then return "home"
    if placeId = "/player/guide" then return "live_tv"
    if placeId = "/player/calendar" then return "calendar_month"
    if placeId = "/player/watchlist" then return "bookmark"
    if placeId = "/player/ratings" then return "star_border"
    if placeId = "/player/watching" then return "group"
    if placeId = "/player/social" then return "diversity_3"
    if placeId = "/player/movies" then return "movie"
    if placeId = "/player/tv" then return "tv"
    if placeId = "/player/youtube" then return "smart_display"
    if placeId = "/player/video-playlists" then return "queue_music"
    if placeId = "/player/music" then return "music_note"
    if placeId = "/player/music/playlists" then return "queue_music"
    if placeId = "/player/podcasts" then return "podcasts"
    if placeId = "/player/audiobooks" then return "headphones"
    if left(placeId, 4) = "lib:"
        if placeKind = "home" then return "video_library"
        if placeKind = "show" then return "tv"
        return "movie"
    end if
    if placeId = "admin" then return "admin_panel_settings"
    if placeId = "downloads" then return "download"
    if placeId = "notifications" then return "notifications"
    if placeId = "settings" then return "settings"
    return ""
end function

' ------------------------------------------------------------ the model

' sbBuildModel(input) -> {rows, focusIndex, anySelected}
'
' input (all keys optional; defaults are the fresh-profile
' state Android starts from):
'   order:        effective sidebar order (sbEffectiveOrder)
'   hiddenSet:    effective hidden set AA (sbEffectiveHiddenSet)
'   libraries:    the catalog's library AAs (hmDecodeCatalog)
'   isAdmin:      MyDownloadsResponse.is_admin
'   isGuest:      the active profile's guest flag
'   watchingCount: presence sessions that aren't this profile
'   notifyCount:  the notifications feed's unread
'   hasProfile:   a profile row exists (Android TV: a profile
'                 name and a profile click; the Search row
'                 shares the gate)
'   profileName:  the pairing record's profile name
'   railHidden:   the rail is hidden (the toggle's label)
'   current:      {dest, id, mediaType} — where the shell is
'   sidesOff:     the sides off for the server (sdOffAfter's set):
'                 their places are left out (soulsync #2783)
'   visit:        a friend's place you're in, {name, home, movies, tv,
'                 music}: only what they share is listed, with the way
'                 back on top (invalid at home)
'
' A row: {kind: "profile" | "item" | "section" | "divider" |
' "toggle", id, label, glyph, badge, selected, focusable,
' dest, destId, mediaType}. Section and divider rows are
' never focusable; the toggle row is the collapse control.
function sbBuildModel(input as object) as object
    order = []
    hiddenSet = {}
    libraries = []
    isAdmin = false
    isGuest = false
    watchingCount = 0
    notifyCount = 0
    social = false
    asksCount = 0
    hasProfile = false
    profileName = ""
    railHidden = false
    current = { dest: "", id: "", mediaType: "" }
    sidesOff = {}
    visit = invalid
    demo = false
    if input <> invalid
        if input.DoesExist("demo") then demo = input.demo = true
        if input.DoesExist("visit") and rkType(input.visit) = "roAssociativeArray" then visit = input.visit
        if input.DoesExist("sidesOff") and rkType(input.sidesOff) = "roAssociativeArray" then sidesOff = input.sidesOff
        if input.DoesExist("order") and rkType(input.order) = "roArray" then order = input.order
        if input.DoesExist("hiddenSet") and rkType(input.hiddenSet) = "roAssociativeArray" then hiddenSet = input.hiddenSet
        if input.DoesExist("libraries") and rkType(input.libraries) = "roArray" then libraries = input.libraries
        if input.DoesExist("isAdmin") then isAdmin = input.isAdmin = true
        if input.DoesExist("isGuest") then isGuest = input.isGuest = true
        if input.DoesExist("watchingCount") then watchingCount = input.watchingCount
        if input.DoesExist("notifyCount") then notifyCount = input.notifyCount
        if input.DoesExist("social") then social = input.social = true
        if input.DoesExist("asksCount") then asksCount = input.asksCount
        if input.DoesExist("hasProfile") then hasProfile = input.hasProfile = true
        if input.DoesExist("profileName") then profileName = hmPrimStr(input.profileName)
        if input.DoesExist("railHidden") then railHidden = input.railHidden = true
        if input.DoesExist("current") and rkType(input.current) = "roAssociativeArray" then current = input.current
    end if

    if visit <> invalid
        hiddenSet = sbVisitHidden(hiddenSet, visit)
        watchingCount = 0
    end if

    rows = []
    ' the profile row (TV, expanded): avatar + name + chevron,
    ' opening the profile sheet. The Search row shares its
    ' gate in PlayerSidebar (isTv && !collapsed && profileName
    ' != null && onProfileClick != null).
    if hasProfile
        rows.Push({ kind: "profile", id: "profile", label: profileName, glyph: "", badge: 0, selected: false, focusable: true, dest: "Profile", destId: "", mediaType: "" })
        rows.Push(sbItemRow(sbFixedPlace("search", "Search", "Search"), current, isAdmin, 0))
    end if
    if visit <> invalid then rows.Push(sbItemRow(sbFixedPlace("leavevisit", "Back to " + hmPrimStr(visit.home), "LeaveVisit"), current, isAdmin, 0))
    if demo then rows.Push(sbItemRow(sbFixedPlace("leavedemo", "Leave the demo", "LeaveDemo"), current, isAdmin, 0))
    rows.Push(sbItemRow(sbFixedPlace("/player", "Home", "Home"), current, isAdmin, 0))
    if sbNavShown("/player/guide", hiddenSet) and sdPlaceShown(sidesOff, "/player/guide")
        rows.Push(sbItemRow(sbFixedPlace("/player/guide", "Live Guide", "Guide"), current, isAdmin, 0))
    end if
    if sbNavShown("/player/calendar", hiddenSet) and sdPlaceShown(sidesOff, "/player/calendar")
        rows.Push(sbItemRow(sbFixedPlace("/player/calendar", "Calendar", "Calendar"), current, isAdmin, 0))
    end if
    if sbNavShown("/player/watchlist", hiddenSet) and not isGuest and sdPlaceShown(sidesOff, "/player/watchlist")
        rows.Push(sbItemRow(sbFixedPlace("/player/watchlist", "Watchlist", "Watchlist"), current, isAdmin, 0))
    end if
    if sbNavShown("/player/watching", hiddenSet)
        rows.Push(sbItemRow(sbFixedPlace("/player/watching", "Watching now", "WatchingNow"), current, isAdmin, watchingCount))
    end if
    if sbNavShown("/player/social", hiddenSet) and social and not isGuest and visit = invalid and not sdIsOff(sidesOff, "music")
        rows.Push(sbItemRow(sbFixedPlace("/player/social", "Social", "Social"), current, isAdmin, asksCount))
    end if

    ' the two sections, drawn in the profile's own order with
    ' the places it left out gone; a section with nothing
    ' shown is not drawn at all
    sections = [
        { title: "WATCH", places: sbWatchPlaces(libraries) },
        { title: "LISTEN", places: sbListenPlaces() }
    ]
    for each section in sections
        byId = {}
        ids = []
        for each place in section.places
            if sdPlaceShown(sidesOff, place.id)
                byId[place.id] = place
                ids.Push(place.id)
            end if
        end for
        shownIds = sbNavArrange(ids, order, hiddenSet)
        if shownIds.Count() > 0
            rows.Push({ kind: "section", id: "", label: section.title, glyph: "", badge: 0, selected: false, focusable: false, dest: "", destId: "", mediaType: "" })
            for each pid in shownIds
                rows.Push(sbItemRow(byId[pid], current, isAdmin, 0))
            end for
        end if
    end for

    rows.Push({ kind: "divider", id: "", label: "", glyph: "", badge: 0, selected: false, focusable: false, dest: "", destId: "", mediaType: "" })
    ' your ratings sits down here with Users & Downloads (Boulder, Dec 16)
    if sbNavShown("/player/ratings", hiddenSet) and not isGuest
        rows.Push(sbItemRow(sbFixedPlace("/player/ratings", "Your ratings", "YourRatings"), current, isAdmin, 0))
    end if
    ' at a friend's, these belong to the server you came from
    if visit <> invalid or demo
        ' nothing of theirs to manage or save, and the demo has nothing
    else if isAdmin
        rows.Push(sbItemRow(sbFixedPlace("admin", "Users & Downloads", "AdminUsers"), current, isAdmin, 0))
    else
        rows.Push(sbItemRow(sbFixedPlace("downloads", "Downloads", "Downloads"), current, isAdmin, 0))
    end if
    if visit = invalid and not demo then rows.Push(sbItemRow(sbFixedPlace("notifications", "Notifications", "Notifications"), current, isAdmin, notifyCount))
    rows.Push(sbItemRow(sbFixedPlace("settings", "Player Settings", "Settings"), current, isAdmin, 0))
    toggleLabel = "Hide Sidebar"
    if railHidden then toggleLabel = "Pin Sidebar Rail"
    rows.Push({ kind: "toggle", id: "collapse", label: toggleLabel, glyph: "chevron_left", badge: 0, selected: false, focusable: true, dest: "", destId: "", mediaType: "" })

    ' where focus lands when the drawer opens: the active
    ' item's row (Android's activeItemFocusRequester rides the
    ' selected places); when nothing is selected, Home's row
    ' carries it (activeMod(isHomeSel || !anySidebarSelected)).
    ' anySelected also counts a Library / HomeVideos /
    ' HomeVideoAlbum destination with no row to show (its
    ' place hidden), exactly as anySidebarSelected does.
    anySelected = false
    focusIndex = -1
    homeIndex = -1
    for i = 0 to rows.Count() - 1
        if rows[i].selected
            anySelected = true
            if focusIndex < 0 then focusIndex = i
        end if
        if rows[i].id = "/player" then homeIndex = i
    end for
    curDest = ""
    if current.DoesExist("dest") then curDest = current.dest
    if curDest = "Library" or curDest = "HomeVideos" or curDest = "HomeVideoAlbum" then anySelected = true
    if focusIndex < 0 and not anySelected then focusIndex = homeIndex
    if focusIndex < 0 then focusIndex = homeIndex
    return { rows: rows, focusIndex: focusIndex, anySelected: anySelected }
end function

' the places a friend has none of, with what this profile hides anyway
function sbVisitHidden(mine as object, visit as object) as object
    out = {}
    out.Append(mine)
    for each id in ["/player/guide", "/player/calendar", "/player/watchlist", "/player/watching", "/player/youtube", "/player/video-playlists", "/player/music/playlists", "/player/podcasts", "/player/audiobooks", "/player/ratings"]
        out[id] = true
    end for
    if not hmBoolStrict(visit.movies) then out["/player/movies"] = true
    if not hmBoolStrict(visit.tv) then out["/player/tv"] = true
    if not hmBoolStrict(visit.music) then out["/player/music"] = true
    return out
end function

' GET /api/friends -> [{id, name, online}]: the friends' servers this
' profile may visit. an older server has no such route: none
function sbParseFriends(data as dynamic) as object
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if rkType(data.friends) <> "roArray" then return out
    for each f in data.friends
        if rkType(f) = "roAssociativeArray"
            id = hmIntOrInvalid(f.id)
            if id <> invalid and id > 0 then out.Push({ id: id, name: hmPrimStr(f.name), online: hmBoolStrict(f.online) })
        end if
    end for
    return out
end function

' what a friend shares with you (GET /api/player/shared, asked of them)
function sbVisitWith(visit as object, data as dynamic) as object
    out = { id: visit.id, name: visit.name, movies: false, tv: false, music: false }
    if data <> invalid and rkType(data) = "roAssociativeArray"
        out.movies = hmBoolStrict(data.movies)
        out.tv = hmBoolStrict(data.tv)
        out.music = hmBoolStrict(data.music)
    end if
    return out
end function

' the page a friend's continue card opens, from its link
' (/player?visit=3&to=%2Fplayer%2Fmovie%2F12): {destination, id} for the
' detail pages, invalid for anything else (their home)
function sbFriendPage(href as string) as dynamic
    at = instr(1, href, "to=")
    if at = 0 then return invalid
    toPath = mid(href, at + 3)
    amp = instr(1, toPath, "&")
    if amp > 0 then toPath = left(toPath, amp - 1)
    toPath = sbReplaceAll(sbReplaceAll(toPath, "%2F", "/"), "%2f", "/")
    for each cut in ["%3F", "%3f", "?"]
        q = instr(1, toPath, cut)
        if q > 0 then toPath = left(toPath, q - 1)
    end for
    kinds = [["/player/movies/", "MovieDetail"], ["/player/tv/", "ShowDetail"]]
    for each k in kinds
        if left(toPath, len(k[0])) = k[0]
            id = mid(toPath, len(k[0]) + 1)
            slash = instr(1, id, "/")
            if slash > 0 then id = left(id, slash - 1)
            if hmIsIntText(id) then return { destination: k[1], id: id }
        end if
    end for
    return invalid
end function

function sbReplaceAll(text as string, find as string, put as string) as string
    out = ""
    rest = text
    at = instr(1, rest, find)
    while at > 0
        out = out + left(rest, at - 1) + put
        rest = mid(rest, at + len(find))
        at = instr(1, rest, find)
    end while
    return out + rest
end function

function sbItemRow(place as object, current as object, isAdmin as boolean, badge as integer) as object
    return {
        kind: "item", id: place.id, label: place.label,
        glyph: sbGlyphFor(place.id, place.placeKind),
        badge: badge,
        selected: sbIsSelected(place.id, place.placeKind, current, isAdmin),
        focusable: true,
        dest: place.dest, destId: place.destId, mediaType: place.mediaType
    }
end function

' ------------------------------------------------------------ sides

' a whole side the admin turned off for the server (soulsync #2783,
' GET /api/sides): its places leave the sidebar and its background
' calls stop. an old server without the route, a refusal or a body
' that doesn't read hides nothing.

' the sides an admin can turn off. music too, on newer servers (#3051)
function sdSides() as object
    return ["music", "video", "audiobooks", "podcasts", "games"]
end function

' GET /api/sides -> the off set ({video: true}), or invalid when the
' body isn't the sides answer. only an explicit on: false is off
function sdParseSides(data as dynamic) as dynamic
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    if rkType(data.success) = "Boolean" and data.success = false then return invalid
    sides = data.sides
    if sides = invalid or rkType(sides) <> "roAssociativeArray" then return invalid
    off = {}
    for each side in sdSides()
        entry = sides[side]
        if entry <> invalid and rkType(entry) = "roAssociativeArray"
            if rkType(entry.on) = "Boolean" and entry.on = false then off[side] = true
        end if
    end for
    return off
end function

' the off set after a /api/sides call. a body that reads wins; an old
' server (404) or a refusal (4xx) hides nothing; a busy server, a
' timeout or no network keeps what the last answer said
function sdOffAfter(prev as dynamic, outcome as string, httpCode as integer, data as dynamic) as object
    keep = {}
    if prev <> invalid and rkType(prev) = "roAssociativeArray" then keep = prev
    if outcome = "success"
        parsed = sdParseSides(data)
        if parsed = invalid then return {}
        return parsed
    end if
    if outcome = "http_error" and httpCode >= 400 and httpCode < 500 then return {}
    if outcome = "unauthorized" then return {}
    return keep
end function

' two off sets name the same sides (an unchanged answer redraws nothing)
function sdSameOff(a as dynamic, b as dynamic) as boolean
    for each side in sdSides()
        if sdIsOff(a, side) <> sdIsOff(b, side) then return false
    end for
    return true
end function

function sdIsOff(off as dynamic, side as string) as boolean
    if off = invalid or rkType(off) <> "roAssociativeArray" then return false
    return off.DoesExist(side) and off[side] = true
end function

' the side a sidebar place belongs to ("" for the ones every side
' shares). as the web player's nav: ratings and watching now stay
function sdPlaceSide(placeId as string) as string
    if left(placeId, 4) = "lib:" then return "video"
    video = ["/player/movies", "/player/tv", "/player/youtube", "/player/video-playlists", "/player/calendar", "/player/watchlist"]
    for each id in video
        if placeId = id then return "video"
    end for
    if placeId = "/player/music" or placeId = "/player/music/playlists" then return "music"
    if placeId = "/player/podcasts" then return "podcasts"
    if placeId = "/player/audiobooks" then return "audiobooks"
    return ""
end function

function sdPlaceShown(off as dynamic, placeId as string) as boolean
    ' a channel is made of videos or of music
    if placeId = "/player/guide" then return not (sdIsOff(off, "video") and sdIsOff(off, "music"))
    side = sdPlaceSide(placeId)
    if side = "" then return true
    return not sdIsOff(off, side)
end function

' what watching now fetches on open and every poll. the games
' sessions call goes while games is off
function sdWatchingCalls(off as dynamic) as object
    calls = [
        { tag: "ppresence", path: "/api/player/presence" },
        { tag: "pparties", path: "/api/player/parties" },
        { tag: "ptogether", path: "/api/player/presence/together" }
    ]
    if not sdIsOff(off, "games") then calls.Push({ tag: "pgames", path: "/api/games/sessions" })
    return calls
end function

' the shell's off set, shared through m.global (MainScene sets it).
' none when there is no global or the field isn't there yet
function sdGlobalOff() as object
    g = m.global
    if g = invalid or rkType(g) <> "roSGNode" then return {}
    if not g.hasField("sidesOff") then return {}
    off = g.sidesOff
    if off = invalid or rkType(off) <> "roAssociativeArray" then return {}
    return off
end function

' ------------------------------------------------------------ wire parses

' PlayerApiClient decodes the shell's bodies with one Json
' (ignoreUnknownKeys = true, coerceInputValues = true,
' isLenient = true) into @Serializable models: a field that
' doesn't decode fails the WHOLE body — the fetch fails and
' the shell keeps its last value. The sbDec* checks mirror
' that decode field by field (unknown keys are ignored, a
' JSON null — invalid here — coerces to the field's
' default). What decodes, per field kind:
'   Boolean: a JSON boolean, or the quoted literals
'     "true"/"false" (isLenient's quoted-literal rule);
'     anything else ("yes", 1, "True") fails.
'   Int/Long: a JSON integer, or quoted integer text; a
'     fractional form (4.0, "4.0") fails — its text isn't
'     integer text.
'   Double: any JSON number, or quoted number text.
'   String: any JSON primitive (its content); an object or
'     array fails.
function sbDecBool(v as dynamic) as boolean
    if v = invalid then return true
    t = rkType(v)
    if t = "Boolean" then return true
    if t = "String" or t = "roString" then return v = "true" or v = "false"
    return false
end function

' The decoded value of a Boolean field sbDecBool passed
' (absent / null read as the model's default, false).
function sbBoolValue(v as dynamic) as boolean
    if rkType(v) = "Boolean" then return v
    if rkType(v) = "String" or rkType(v) = "roString" then return v = "true"
    return false
end function

function sbDecInt(v as dynamic) as boolean
    if v = invalid then return true
    t = rkType(v)
    if t = "Integer" or t = "LongInteger" then return true
    if t = "String" or t = "roString" then return hmIsIntText(v)
    return false
end function

function sbDecDouble(v as dynamic) as boolean
    if v = invalid then return true
    t = rkType(v)
    if t = "Integer" or t = "LongInteger" or t = "Float" or t = "Double" then return true
    if t = "String" or t = "roString" then return hmIsNumberText(v)
    return false
end function

function sbDecString(v as dynamic) as boolean
    if v = invalid then return true
    t = rkType(v)
    if t = "roAssociativeArray" or t = "roArray" then return false
    return true
end function

' WatchingSession's decode (PlayerModels.kt): every typed
' field, nested models included — one mistype anywhere
' fails the session, and with it the whole response.
function sbDecSession(s as dynamic) as boolean
    if rkType(s) <> "roAssociativeArray" then return false
    if not sbDecInt(s.profile_id) then return false
    if not sbDecString(s.profile_name) then return false
    if not sbDecString(s.avatar_color) then return false
    if not sbDecBool(s.you) then return false
    if not sbDecString(s.item_type) then return false
    if not sbDecString(s.item_id) then return false
    if not sbDecString(s.title) then return false
    if not sbDecString(s.subtitle) then return false
    if not sbDecString(s.artwork) then return false
    if not sbDecBool(s.playing) then return false
    if not sbDecBool(s.paused) then return false
    if not sbDecBool(s.live) then return false
    if not sbDecDouble(s.position) then return false
    if not sbDecDouble(s.duration) then return false
    if not sbDecDouble(s.position_seconds) then return false
    if not sbDecDouble(s.duration_seconds) then return false
    prof = s.profile
    if prof <> invalid
        ' SocialProfileRef?
        if rkType(prof) <> "roAssociativeArray" then return false
        if not sbDecString(prof.name) then return false
        if not sbDecString(prof.avatar_color) then return false
        if not sbDecString(prof.avatar_url) then return false
    end if
    meta = s.meta
    if meta <> invalid
        ' ProgressMeta?
        if rkType(meta) <> "roAssociativeArray" then return false
        for each k in ["title", "subtitle", "artwork", "backdrop", "href", "parent_id", "parent_title"]
            if not sbDecString(meta[k]) then return false
        end for
        if not sbDecDouble(meta.start_at) then return false
    end if
    ch = s.channel
    if ch <> invalid
        ' PresenceChannelRef?
        if rkType(ch) <> "roAssociativeArray" then return false
        if not sbDecString(ch.id) then return false
        if not sbDecString(ch.name) then return false
        if not sbDecInt(ch.number) then return false
    end if
    return true
end function

' The Watching now badge: PlayerShell's watchingOthersCount
' = fetchPresence().sessions.count { !it.you }
' (GET /api/player/presence, PresenceResponse). The decode
' is whole-body: sessions that isn't an array, a mistyped
' sharing, or any session that fails sbDecSession makes
' the fetch fail — invalid here, and the shell keeps its
' last count.
function sbParsePresenceCount(data as dynamic) as dynamic
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    if not sbDecBool(data.sharing) then return invalid
    count = 0
    sessions = data.sessions
    if sessions <> invalid
        if rkType(sessions) <> "roArray" then return invalid
        for each s in sessions
            if not sbDecSession(s) then return invalid
            if not sbBoolValue(s.you) then count = count + 1
        end for
    end if
    return count
end function

' The Notifications badge: NotificationCenter's unread,
' from PlayerNotifications.parseFeed (GET
' /api/player/notifications?limit=50): the feed's "unread"
' read with the file's long() helper, or — when it doesn't
' read — the count of items not read; never below zero.
' A body that isn't an object is an empty feed (0).
function sbParseNotifyUnread(data as dynamic) as dynamic
    ' PlayerNotifications.parseFeed: a body that isn't a
    ' JSON object is an empty feed (unread 0), not an error.
    if data = invalid or rkType(data) <> "roAssociativeArray" then return 0
    if data.DoesExist("unread")
        n = sbNotifyLong(data.unread)
        if n <> invalid
            if n < 0 then n = 0
            return n
        end if
    end if
    count = 0
    if data.DoesExist("notifications") and rkType(data.notifications) = "roArray"
        for each item in data.notifications
            if rkType(item) = "roAssociativeArray"
                ' parseFeed maps parseNotification over the
                ' items first: an item whose id doesn't read
                ' via long() is DROPPED before any counting,
                ' read or not.
                if sbNotifyLong(item.id) <> invalid
                    if not sbNotifyItemRead(item) then count = count + 1
                end if
            end if
        end for
    end if
    return count
end function

' PlayerNotifications' JsonElement.long(): longOrNull,
' else the content read as a double and truncated — so a
' fractional number, or a numeric string, still reads.
function sbNotifyLong(v as dynamic) as dynamic
    if v = invalid then return invalid
    t = rkType(v)
    if t = "Integer" or t = "LongInteger" then return int(v)
    if t = "Float" or t = "Double" then return int(v)
    if t = "String" or t = "roString"
        f = hmFloatOrInvalid(v)
        if f <> invalid then return int(f)
    end if
    return invalid
end function

' One feed item's read flag, as parseNotification reads
' it: read = bool(read) ?: (read_at is a non-blank string).
function sbNotifyItemRead(item as object) as boolean
    b = sbNotifyBool(item.read)
    if b <> invalid then return b
    ra = item.read_at
    if (rkType(ra) = "String" or rkType(ra) = "roString") and ra.Trim() <> "" then return true
    return false
end function

' PlayerNotifications' JsonElement.bool(): a JSON boolean,
' else the content read leniently ("1"/"true"/"yes"/"on",
' "0"/"false"/"no"/"off", case-insensitive); invalid when
' neither reads.
function sbNotifyBool(v as dynamic) as dynamic
    if v = invalid then return invalid
    t = rkType(v)
    if t = "Boolean" then return v
    s = ""
    if t = "String" or t = "roString"
        s = v
    else if t = "Integer" or t = "LongInteger"
        s = iplIntStr(v)
    else
        return invalid
    end if
    s = LCase(s)
    if s = "1" or s = "true" or s = "yes" or s = "on" then return true
    if s = "0" or s = "false" or s = "no" or s = "off" then return false
    return invalid
end function

' One downloads row's decode (PlayerDownloadRow): every
' typed field; a mistype anywhere fails the whole body.
function sbDecDownloadRow(r as dynamic) as boolean
    if rkType(r) <> "roAssociativeArray" then return false
    if not sbDecInt(r.id) then return false
    if not sbDecInt(r.profile_id) then return false
    if not sbDecString(r.profile_name) then return false
    if not sbDecString(r.device_id) then return false
    if not sbDecString(r.device_name) then return false
    if not sbDecString(r.item_type) then return false
    if not sbDecString(r.item_id) then return false
    if not sbDecString(r.title) then return false
    if not sbDecString(r.subtitle) then return false
    if not sbDecString(r.artwork) then return false
    if not sbDecString(r.quality) then return false
    if not sbDecInt(r.size_bytes) then return false
    if not sbDecString(r.status) then return false
    if not sbDecString(r.downloaded_at) then return false
    if not sbDecString(r.removed_at) then return false
    return true
end function

' The footer's admin gate: fetchMyDownloads'
' MyDownloadsResponse.is_admin (GET /api/player/downloads).
' The decode is whole-body, like presence: success,
' allow_downloads, max_items, is_admin and every downloads
' row must decode, or the fetch fails — invalid here, and
' the shell's isAdmin stays as it was.
function sbParseDownloadsAdmin(data as dynamic) as dynamic
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    if not sbDecBool(data.success) then return invalid
    if not sbDecBool(data.allow_downloads) then return invalid
    if not sbDecInt(data.max_items) then return invalid
    if not sbDecBool(data.is_admin) then return invalid
    dls = data.downloads
    if dls <> invalid
        if rkType(dls) <> "roArray" then return invalid
        for each r in dls
            if not sbDecDownloadRow(r) then return invalid
        end for
    end if
    return { isAdmin: sbBoolValue(data.is_admin) }
end function

' fetchActiveDeviceProfile (GET /api/devices/me): the
' profile object, or invalid when there is none / it doesn't
' decode (Android returns null then, and the shell falls back
' to the device profiles list for the avatar and reads guest
' as false). guest is a strict boolean read
' (toBooleanStrictOrNull ?: false), as in the Kotlin.
function sbParseActiveProfile(data as dynamic) as dynamic
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    prof = data.profile
    if prof = invalid or rkType(prof) <> "roAssociativeArray" then return invalid
    idVal = hmIntOrInvalid(prof.id)
    if idVal = invalid then return invalid
    ' Android reads the id through JsonPrimitive.content ->
    ' toIntOrNull: a number written with a decimal point
    ' ("5.5", and even "5.0") doesn't parse, where a
    ' truncating read would succeed — so any float-typed id
    ' fails outright, exactly as the content read does.
    if rkType(prof.id) = "Float" or rkType(prof.id) = "Double" then return invalid
    return {
        id: hmIdStr(idVal),
        name: hmPrimStr(prof.name),
        avatarColor: hmPrimStr(prof.avatar_color),
        avatarUrl: hmPrimStr(prof.avatar_url),
        guest: hmBoolStrict(prof.guest)
    }
end function

' fetchDeviceProfiles (GET /api/devices/me/profiles), read
' the way PlayerShell's avatar fallback reads it: the
' avatar_url of the profile whose id matches, else "".
' The list itself is built with mapNotNull strictness: an
' entry whose id doesn't read via content.toIntOrNull, or
' whose name isn't a readable primitive, is SKIPPED — it
' can't be the match. (The list's guest flags are NOT read
' here: Android takes guest only from fetchActiveDeviceProfile.)
function sbParseProfileListAvatar(data as dynamic, profileId as string) as string
    if data = invalid or rkType(data) <> "roAssociativeArray" then return ""
    if not data.DoesExist("profiles") or rkType(data.profiles) <> "roArray" then return ""
    for each p in data.profiles
        if rkType(p) = "roAssociativeArray"
            pid = sbProfileListId(p.id)
            if pid <> invalid and pid = profileId and sbProfileListNameOk(p)
                return hmPrimStr(p.avatar_url)
            end if
        end if
    end for
    return ""
end function

' content.toIntOrNull for a list entry's id, as a string:
' an integer, or integer text; a float-typed id never
' reads (its text is "4.0", not integer text).
function sbProfileListId(v as dynamic) as dynamic
    if v = invalid then return invalid
    t = rkType(v)
    if t = "Integer" or t = "LongInteger" then return hmIdStr(v)
    if t = "String" or t = "roString"
        if hmIsIntText(v) then return hmIdStr(int(val(v)))
    end if
    return invalid
end function

' fetchDeviceProfiles requires a readable name: the
' entry's name must be a JSON primitive (its content is
' the name); an absent name, an object or an array skips
' the entry.
function sbProfileListNameOk(p as object) as boolean
    if not p.DoesExist("name") then return false
    t = rkType(p.name)
    return t = "String" or t = "roString" or t = "Integer" or t = "LongInteger" or t = "Float" or t = "Double" or t = "Boolean"
end function

' ------------------------------------------------------------ weather

' JsonPrimitive.booleanOrNull (SidebarWeather.parse's
' holidays read): a JSON boolean or nothing — the string
' "true" and the number 1 are NOT booleans here, so they
' read as the ?: false default.
function sbBooleanOrNull(v as dynamic) as boolean
    if rkType(v) = "Boolean" then return v
    return false
end function

' JsonPrimitive.intOrNull (SidebarWeather.parse's utc
' offset read): integer text only — 3600.7 (and "3600.7")
' read as null, never truncated.
function sbIntOrNull(v as dynamic) as dynamic
    if v = invalid then return invalid
    t = rkType(v)
    if t = "Integer" or t = "LongInteger" then return v
    if t = "String" or t = "roString"
        if hmIsIntText(v) then return int(val(v))
    end if
    return invalid
end function

' JsonPrimitive.content (SidebarWeather.parse's units
' read): the primitive's own text, whatever its kind —
' a string as-is, a boolean as "true" / "false", a
' number as its digits. invalid for non-primitives
' (objects, arrays), where the Kotlin's cast fails and
' the caller's default stands. (A JSON null parses to
' invalid here and reads as absent; the Kotlin would
' read JsonNull's content, "null" — a parse-level
' divergence in the platform, not this helper.)
function sbPrimitiveContent(v as dynamic) as dynamic
    if v = invalid then return invalid
    t = rkType(v)
    if t = "String" or t = "roString" then return v
    if t = "Boolean"
        if v then return "true"
        return "false"
    end if
    if t = "Integer" or t = "LongInteger" then return iplIntStr(v)
    if t = "Float" or t = "Double" then return Str(v).Trim()
    return invalid
end function

' SidebarWeather.parse (GET /api/weather): null when
' weather is off, not set up, or unreadable — the header
' then shows no label and there's no sky. The full snapshot
' is kept, with the Kotlin's strictness and defaults: scene
' and snapshot.current must be there, scene a string;
' condition / sunrise / sunset stay invalid (the Kotlin's
' null) when they aren't strings; is_day reads
' booleanOrNull, else intOrNull == 1, and stays unprovided
' (isDayProvided false, isDay defaulting true) when the
' snapshot omits it, so sunrise/sunset or the clock decides
' in sbSceneConditions, as toSceneWeatherInput arranges.
function sbParseWeather(data as dynamic) as dynamic
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    scene = data.scene
    if scene = invalid or (rkType(scene) <> "String" and rkType(scene) <> "roString") then return invalid
    snap = data.snapshot
    if snap = invalid or rkType(snap) <> "roAssociativeArray" then return invalid
    cur = snap.current
    if cur = invalid or rkType(cur) <> "roAssociativeArray" then return invalid
    out = {
        scene: scene,
        temp: hmFloatOrInvalid(cur.temp),
        condition: invalid,
        holidaysOn: false,
        utcOffsetSeconds: 0,
        countryCode: "",
        isDay: true,
        isDayProvided: false,
        units: "fahrenheit",
        weatherCode: invalid,
        cloudCover: invalid,
        windSpeed: invalid,
        windGusts: invalid,
        windDirection: invalid,
        precipitation: invalid,
        sunrise: invalid,
        sunset: invalid,
        latitude: 0.0
    }
    if cur.DoesExist("condition") and (rkType(cur.condition) = "String" or rkType(cur.condition) = "roString")
        out.condition = cur.condition
    end if
    if data.DoesExist("holidays") then out.holidaysOn = sbBooleanOrNull(data.holidays)
    off = sbIntOrNull(snap.utc_offset_seconds)
    if off <> invalid then out.utcOffsetSeconds = int(off)
    if cur.DoesExist("is_day")
        dv = cur.is_day
        if rkType(dv) = "Boolean"
            out.isDay = dv
            out.isDayProvided = true
        else
            iv = sbIntOrNull(dv)
            if iv <> invalid
                out.isDay = int(iv) = 1
                out.isDayProvided = true
            end if
        end if
    end if
    if data.DoesExist("units")
        uc = sbPrimitiveContent(data.units)
        if uc <> invalid then out.units = uc
    end if
    wc = sbIntOrNull(cur.weather_code)
    if wc <> invalid then out.weatherCode = int(wc)
    cc = sbIntOrNull(cur.cloud_cover)
    if cc <> invalid then out.cloudCover = int(cc)
    out.windSpeed = hmFloatOrInvalid(cur.wind_speed)
    out.windGusts = hmFloatOrInvalid(cur.wind_gusts)
    out.windDirection = hmFloatOrInvalid(cur.wind_direction)
    out.precipitation = hmFloatOrInvalid(cur.precipitation)
    daily = snap.daily
    if daily <> invalid and rkType(daily) = "roArray" and daily.Count() > 0
        day0 = daily[0]
        if day0 <> invalid and rkType(day0) = "roAssociativeArray"
            if day0.DoesExist("sunrise") and (rkType(day0.sunrise) = "String" or rkType(day0.sunrise) = "roString")
                out.sunrise = day0.sunrise
            end if
            if day0.DoesExist("sunset") and (rkType(day0.sunset) = "String" or rkType(day0.sunset) = "roString")
                out.sunset = day0.sunset
            end if
        end if
    end if
    loc = data.location
    if loc <> invalid and rkType(loc) = "roAssociativeArray"
        if loc.DoesExist("country_code") and (rkType(loc.country_code) = "String" or rkType(loc.country_code) = "roString")
            out.countryCode = loc.country_code
        end if
        lat = hmFloatOrInvalid(loc.latitude)
        if lat <> invalid then out.latitude = lat
    end if
    return out
end function

' Math.round (the JVM's): floor(x + 0.5). Written so it
' holds whether Int() truncates or floors on the runtime:
' the result must never sit above t.
function sbRoundJava(x as double) as integer
    t = x + 0.5
    f = int(t)
    if f > t then f = f - 1
    return f
end function

' SidebarWeather.tempLabel: the rounded temp and a degree
' sign; "" when the snapshot carries no temp.
function sbWeatherTempLabel(weather as object) as string
    if weather = invalid or weather.temp = invalid then return ""
    return iplIntStr(sbRoundJava(weather.temp)) + "°"
end function

' SidebarWeatherLabel's text:
' listOfNotNull(tempLabel, holiday?.label ?: condition)
' joined with " · " — an empty-string condition is NOT
' null, so it joins too, leaving a trailing separator.
' nowSec is the current Unix time (seconds); the holiday
' is read on the LOCATION's date (the server's utc
' offset), as Holidays.localDate does.
function sbWeatherLabel(weather as object, nowSec as longinteger) as string
    if weather = invalid then return ""
    parts = []
    tempLabel = sbWeatherTempLabel(weather)
    if tempLabel <> "" then parts.Push(tempLabel)
    holiday = sbWeatherHoliday(weather, nowSec)
    if holiday <> invalid
        parts.Push(holiday.label)
    else if weather.condition <> invalid
        parts.Push(weather.condition)
    end if
    out = ""
    for i = 0 to parts.Count() - 1
        if i > 0 then out = out + " · "
        out = out + parts[i]
    end for
    return out
end function

' SidebarWeather.holiday(): the holiday on the location's
' local date, when decorations are on; invalid otherwise.
function sbWeatherHoliday(weather as object, nowSec as longinteger) as dynamic
    if weather = invalid then return invalid
    if not weather.holidaysOn then return invalid
    d = sbLocalDate(weather.utcOffsetSeconds, nowSec)
    return sbHolidayOn(d.y, d.m, d.d, weather.countryCode)
end function

' ------------------------------------------------------------ holidays

' Holidays.dayNumber: days since 1970-01-01 for a civil
' date (java.time.LocalDate.toEpochDay), via the
' days-from-civil algorithm (Howard Hinnant's, public
' domain math).
function sbDayNumber(y as integer, mo as integer, d as integer) as longinteger
    yy = y
    if mo <= 2 then yy = yy - 1
    era = sbFloorDiv(yy, 400)
    yoe = yy - era * 400
    mp = mo + 9
    if mo > 2 then mp = mo - 3
    doy = (153 * mp + 2) \ 5 + d - 1
    doe = yoe * 365 + yoe \ 4 - yoe \ 100 + doy
    return era * 146097& + doe - 719468&
end function

' The civil date for a day number (civil-from-days).
function sbCivilFromDays(z as longinteger) as object
    zz = z + 719468&
    era = sbFloorDivL(zz, 146097&)
    doe = zz - era * 146097&
    yoe = (doe - doe \ 1460& + doe \ 36524& - doe \ 146096&) \ 365&
    y = yoe + era * 400&
    doy = doe - (365& * yoe + yoe \ 4& - yoe \ 100&)
    mp = (5& * doy + 2&) \ 153&
    d = doy - (153& * mp + 2&) \ 5& + 1&
    mm = mp + 3&
    if mp >= 10& then mm = mp - 9&
    if mm <= 2& then y = y + 1&
    return { y: int(y), m: int(mm), d: int(d) }
end function

function sbFloorDiv(a as integer, b as integer) as integer
    q = a \ b
    if (a mod b) <> 0 and ((a < 0) <> (b < 0)) then q = q - 1
    return q
end function

function sbFloorDivL(a as longinteger, b as longinteger) as longinteger
    q = a \ b
    if (a mod b) <> 0& and ((a < 0&) <> (b < 0&)) then q = q - 1&
    return q
end function

' Holidays.localDate: the location's calendar date from
' the server's utc offset.
function sbLocalDate(utcOffsetSeconds as integer, nowSec as longinteger) as object
    days = sbFloorDivL(nowSec + utcOffsetSeconds, 86400&)
    return sbCivilFromDays(days)
end function

' The Java DayOfWeek value (Monday = 1 .. Sunday = 7) of a
' day number: day 0 (1970-01-01) was a Thursday (4).
function sbDayOfWeek(dayNum as longinteger) as integer
    r = (dayNum + 3&) mod 7&
    if r < 0& then r = r + 7&
    return int(r) + 1
end function

' Holidays.nthWeekday: the day-of-month of the nth given
' weekday (Java DayOfWeek value) of a month, 1-based n.
function sbNthWeekday(y as integer, mo as integer, dayOfWeek as integer, n as integer) as integer
    firstDow = sbDayOfWeek(sbDayNumber(y, mo, 1))
    shift = (dayOfWeek - firstDow + 7) mod 7
    return 1 + shift + (n - 1) * 7
end function

' Holidays.thanksgiving: US — the fourth Thursday of
' November; CA — the second Monday of October; anywhere
' else, none.
function sbThanksgiving(y as integer, countryCode as string) as dynamic
    cc = ucase(countryCode)
    if cc = "US" then return { m: 11, d: sbNthWeekday(y, 11, 4, 4) }
    if cc = "CA" then return { m: 10, d: sbNthWeekday(y, 10, 1, 2) }
    return invalid
end function

' Holidays.on(y, m, d, countryCode): the holiday showing on
' a date, as {id, label, isDay} — isDay is the day itself
' (or its eve, where the eve is the big night) — or invalid.
function sbHolidayOn(y as integer, mo as integer, d as integer, countryCode as string) as dynamic
    today = sbDayNumber(y, mo, d)
    halloween = sbDayNumber(y, 10, 31)
    if today >= halloween - 7& and today <= halloween
        return { id: "halloween", label: "Halloween", isDay: today = halloween }
    end if
    tg = sbThanksgiving(y, countryCode)
    if tg <> invalid
        day = sbDayNumber(y, tg.m, tg.d)
        if today >= day - 3& and today <= day + 1&
            return { id: "thanksgiving", label: "Thanksgiving", isDay: today = day }
        end if
    end if
    if mo = 12 and d >= 18 and d <= 26
        return { id: "christmas", label: "Christmas", isDay: d = 24 or d = 25 }
    end if
    if (mo = 12 and d = 31) or (mo = 1 and d = 1)
        return { id: "new_year", label: "New Year's", isDay: mo = 12 }
    end if
    lunar = sbLunarNewYear(y)
    if lunar <> invalid
        day = sbDayNumber(y, lunar.m, lunar.d)
        if today >= day - 1& and today <= day + 4&
            return { id: "lunar_new_year", label: "Lunar New Year", isDay: today = day - 1& or today = day }
        end if
    end if
    return invalid
end function

' Holidays' LUNAR_NEW_YEAR table, 2026-2040.
function sbLunarNewYear(y as integer) as dynamic
    table = {
        "2026": { m: 2, d: 17 }, "2027": { m: 2, d: 6 }, "2028": { m: 1, d: 26 },
        "2029": { m: 2, d: 13 }, "2030": { m: 2, d: 3 }, "2031": { m: 1, d: 23 },
        "2032": { m: 2, d: 11 }, "2033": { m: 1, d: 31 }, "2034": { m: 2, d: 19 },
        "2035": { m: 2, d: 8 }, "2036": { m: 1, d: 28 }, "2037": { m: 2, d: 15 },
        "2038": { m: 2, d: 4 }, "2039": { m: 1, d: 24 }, "2040": { m: 2, d: 12 }
    }
    key = iplIntStr(y)
    if table.DoesExist(key) then return table[key]
    return invalid
end function

' ------------------------------------------------------------ scene conditions
' WeatherScene.kt's reading of the snapshot (conditionsFrom
' Weather :137-249, windSide / windStrength / gustEnvelope,
' seasonForMonth) and SidebarWeather's holidayMoment /
' sceneConditions christmas-day override. Pure math on the
' parsed weather AA; the Sidebar component paints from the
' AA these return. SceneCanvas' clamp / lerp / smoothstep
' first (SceneCanvas.kt:118-127).

function sbClampD(v as double, lo as double, hi as double) as double
    if v < lo then return lo
    if v > hi then return hi
    return v
end function

function sbLerpD(a as double, b as double, k as double) as double
    return a + (b - a) * k
end function

function sbSmoothstepD(a as double, b as double, v as double) as double
    k = sbClampD((v - a) / (b - a), 0.0, 1.0)
    return k * k * (3.0 - 2.0 * k)
end function

function sbPi() as double
    return 3.141592653589793#
end function

' Holidays.localMinutes: minutes since midnight in the
' location's time (the server's utc offset).
function sbLocalMinutes(utcOffsetSeconds as integer, nowSec as longinteger) as integer
    total = nowSec + utcOffsetSeconds
    daySec = total - sbFloorDivL(total, 86400&) * 86400&
    return int(daySec \ 60&)
end function

' WeatherScene.parseLocalMinutes: "2026-10-06T07:14"
' (location-local, no offset) -> minutes since midnight,
' via the T(\d{2}):(\d{2}) pattern; invalid when the text
' doesn't carry it.
function sbParseLocalMinutes(iso as dynamic) as dynamic
    if iso = invalid then return invalid
    s = hmPrimStr(iso)
    t = Instr(1, s, "T")
    if t = 0 or Len(s) < t + 5 then return invalid
    hh = Mid(s, t + 1, 2)
    mm = Mid(s, t + 4, 2)
    if Mid(s, t + 3, 1) <> ":" then return invalid
    if not hmIsIntText(hh) or not hmIsIntText(mm) then return invalid
    return int(val(hh)) * 60 + int(val(mm))
end function

' seasonForMonth: 0-based month to season, flipped in the
' southern hemisphere.
function sbSeasonForMonth(month0 as integer, southern as boolean) as string
    mm = month0
    if southern then mm = (month0 + 6) mod 12
    if mm >= 2 and mm <= 4 then return "spring"
    if mm >= 5 and mm <= 7 then return "summer"
    if mm >= 8 and mm <= 10 then return "autumn"
    return "winter"
end function

' windSide: the sidebar is a side view, so only the wind's
' east-west part moves things across. +1 blows left to
' right; a north or south wind still drifts (never a
' dead-still sideways 0). fromDeg invalid (the Kotlin's
' null) reads +1.
function sbWindSide(fromDeg as dynamic) as double
    if fromDeg = invalid then return 1#
    toward = ((fromDeg + 180.0) * sbPi()) / 180.0
    east = Sin(toward)
    s = 1.0
    if east < 0.0 then s = -1.0
    return s * sbLerpD(0.45, 1.0, Abs(east))
end function

' windStrength: 0..1, how much the wind should show. Calm
' under ~8 mph.
function sbWindStrength(windMph as double, gustMph as double) as double
    g = gustMph * 0.7
    top = windMph
    if g > top then top = g
    return sbClampD((top - 8.0) / 28.0, 0.0, 1.0)
end function

' gustEnvelope: slow swells between the steady wind and
' the gust speed, with calm stretches between. 0..1, two
' incommensurate waves so it never looks periodic.
function sbGustEnvelope(t as double) as double
    raw = 0.5 + 0.5 * (0.62 * Sin(t * 0.37) + 0.38 * Sin(t * 0.83 + 1.3))
    return sbSmoothstepD(0.38, 1.0, raw) ^ 1.3#
end function

' RAIN_INTENSITY / SNOW_INTENSITY (WeatherScene.kt:82-107):
' the open-meteo code's share of a full sky. invalid when
' the code isn't in the table. Branch chains, not AA
' literals: sbSceneConditions runs these on the sky's
' frame tick, and rebuilding the tables per call was
' pure allocation churn — the values are the Kotlin's,
' unchanged.
function sbRainIntensity(code as integer) as dynamic
    if code = 51 then return 0.2
    if code = 53 then return 0.3
    if code = 55 then return 0.42
    if code = 56 then return 0.25
    if code = 57 then return 0.42
    if code = 61 then return 0.4
    if code = 63 then return 0.65
    if code = 65 then return 0.95
    if code = 66 then return 0.45
    if code = 67 then return 0.8
    if code = 80 then return 0.45
    if code = 81 then return 0.72
    if code = 82 then return 1.0
    if code = 95 then return 0.75
    if code = 96 then return 0.85
    if code = 99 then return 1.0
    return invalid
end function

function sbSnowIntensity(code as integer) as dynamic
    if code = 71 then return 0.3
    if code = 73 then return 0.58
    if code = 75 then return 0.92
    if code = 77 then return 0.25
    if code = 85 then return 0.5
    if code = 86 then return 0.9
    return invalid
end function

function sbIsThunderCode(code as integer) as boolean
    return code = 95 or code = 96 or code = 99
end function

' Holidays.fireworksLevel: a few rockets through the
' evening and early hours, the full midnight show from
' 23:30 to 00:30. minutes is minutes since midnight in
' the location's time.
function sbFireworksLevel(mo as integer, d as integer, minutes as integer) as double
    if mo = 12 and d = 31
        if minutes >= 23 * 60 + 30 then return 1#
        return 0.35#
    end if
    if mo = 1 and d = 1
        if minutes < 30 then return 1#
        return 0.35#
    end if
    return 0#
end function

' SidebarWeather.holidayMoment: the holiday showing now
' and what its moment calls for — {id, moment, snow,
' fireworks, isDay}, or invalid when no holiday is on (or
' decorations are off: sbWeatherHoliday already gates on
' the payload's holidays switch).
function sbHolidayMoment(weather as object, nowSec as longinteger) as dynamic
    if weather = invalid then return invalid
    h = sbWeatherHoliday(weather, nowSec)
    if h = invalid then return invalid
    d = sbLocalDate(weather.utcOffsetSeconds, nowSec)
    minutes = sbLocalMinutes(weather.utcOffsetSeconds, nowSec)
    moment = 0.0
    if h.isDay then moment = 1.0
    fireworks = 0.0
    if h.id = "new_year"
        fireworks = sbFireworksLevel(d.m, d.d, minutes)
    else if h.id = "lunar_new_year" and h.isDay
        fireworks = 0.45
    end if
    return {
        id: h.id,
        moment: moment,
        snow: h.id = "christmas" and d.m = 12 and d.d = 25,
        fireworks: fireworks,
        isDay: h.isDay
    }
end function

' conditionsFromWeather + sceneConditions' christmas-day
' override: the snapshot -> what to paint. Older cached
' snapshots don't carry the scene fields; every one of
' them has a sane fallback, as in the Kotlin. Returns:
' { sky: clear|partly|cloudy|overcast|fog,
'   precip: none|rain|snow, intensity, thunder, isDay,
'   cloudCover (0..1), cloudy (SidebarWeather.cloudy),
'   windMph, gustMph, windFromDeg (invalid or double),
'   dayPhase (invalid or 0..1), twilight, season,
'   nowMin, windSide, windStrength, gustRatio,
'   holidayMoment (sbHolidayMoment's AA or invalid) }
function sbSceneConditions(weather as object, nowSec as longinteger) as dynamic
    if weather = invalid then return invalid
    code = 0
    if weather.weatherCode <> invalid then code = weather.weatherCode
    nowMin = sbLocalMinutes(weather.utcOffsetSeconds, nowSec)
    d = sbLocalDate(weather.utcOffsetSeconds, nowSec)

    precip = "none"
    intensity = 0.0
    rainInt = sbRainIntensity(code)
    snowInt = sbSnowIntensity(code)
    if rainInt <> invalid
        precip = "rain"
        intensity = rainInt
    else if snowInt <> invalid
        precip = "snow"
        intensity = snowInt
    end if
    ' the measured amount sharpens the code's guess (mm in
    ' the last 15 min)
    if precip <> "none" and weather.precipitation <> invalid and weather.precipitation > 0.0
        intensity = sbClampD(sbLerpD(intensity, weather.precipitation / 4.0, 0.4), 0.15, 1.0)
    end if

    sky = "clear"
    if code = 45 or code = 48
        sky = "fog"
    else if precip <> "none" or code = 3
        sky = "overcast"
    else if code = 2
        sky = "partly"
    end if

    coverFallback = 0.04
    if sky = "partly"
        coverFallback = 0.5
    else if sky = "overcast"
        coverFallback = 0.92
    else if sky = "fog"
        coverFallback = 0.7
    else if code = 1
        coverFallback = 0.18
    end if
    cloudCover = coverFallback
    if weather.cloudCover <> invalid then cloudCover = sbClampD(weather.cloudCover / 100.0, 0.0, 1.0)
    if sky = "partly" and cloudCover > 0.75 then sky = "cloudy"

    sunrise = sbParseLocalMinutes(weather.sunrise)
    sunset = sbParseLocalMinutes(weather.sunset)
    isDay = false
    if weather.isDayProvided
        isDay = weather.isDay
    else if sunrise <> invalid and sunset <> invalid
        isDay = nowMin >= sunrise and nowMin < sunset
    else
        isDay = nowMin >= 6 * 60 and nowMin < 19 * 60
    end if

    dayPhase = invalid
    twilight = 0.0
    if sunrise <> invalid and sunset <> invalid and sunset > sunrise
        dayPhase = sbClampD((nowMin - sunrise) / (sunset - sunrise), 0.0, 1.0)
        nearest = Abs(nowMin - sunrise)
        other = Abs(nowMin - sunset)
        if other < nearest then nearest = other
        twilight = 1.0 - sbSmoothstepD(0.0, 60.0, nearest)
    end if
    if precip <> "none" and cloudCover < 0.8 then cloudCover = 0.8

    windMph = 0.0
    if weather.windSpeed <> invalid and weather.windSpeed > 0.0 then windMph = weather.windSpeed
    ' WeatherScene.kt:213: max(gusts ?: 0, speed ?: 0) —
    ' no floor of its own (windMph above carries the
    ' max(0, ...) the Kotlin gives it, gustMph doesn't)
    gustMph = 0.0
    if weather.windGusts <> invalid then gustMph = weather.windGusts
    spd0 = 0.0
    if weather.windSpeed <> invalid then spd0 = weather.windSpeed
    if spd0 > gustMph then gustMph = spd0

    coverInt = 0
    if weather.cloudCover <> invalid then coverInt = weather.cloudCover
    cloudy = weather.scene = "clear" and (code = 2 or code = 3 or code = 45 or code = 48 or coverInt >= 70)

    cond = {
        sky: sky,
        precip: precip,
        intensity: intensity,
        thunder: sbIsThunderCode(code),
        isDay: isDay,
        cloudCover: cloudCover,
        cloudy: cloudy,
        windMph: windMph,
        gustMph: gustMph,
        windFromDeg: weather.windDirection,
        dayPhase: dayPhase,
        twilight: twilight,
        season: sbSeasonForMonth(d.m - 1, weather.latitude < 0.0),
        nowMin: nowMin,
        windSide: sbWindSide(weather.windDirection),
        windStrength: sbWindStrength(windMph, gustMph),
        gustRatio: sbClampD(gustMph / sbMaxD(windMph, 1.0), 1.0, 2.4),
        holidayMoment: sbHolidayMoment(weather, nowSec)
    }
    ' christmas day snows, it's christmas. real snow keeps
    ' its own weight (sceneConditions' override)
    hm = cond.holidayMoment
    if hm <> invalid and hm.snow and cond.precip <> "snow"
        cond.precip = "snow"
        cond.intensity = 0.38
        if cond.sky <> "fog" then cond.sky = "overcast"
        if cond.cloudCover < 0.75 then cond.cloudCover = 0.75
        cond.thunder = false
    end if
    return cond
end function

function sbMaxD(a as double, b as double) as double
    if a > b then return a
    return b
end function
