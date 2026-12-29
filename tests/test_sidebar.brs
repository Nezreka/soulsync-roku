' test_sidebar.brs — desktop-harness tests for the sidebar
' pure logic (source/player/sidebarlogic.brs, plus the
' sidebar_order / sidebar_hidden extension to
' source/player/homelogic.brs's settings parse): NavOrder
' arrangement, the profile/server order + hidden merge, the
' sidebar model builder (sections, per-library places,
' guest + admin gating, badges, focus target), the shell's
' wire parses (presence, notifications, downloads, device
' profile), and the sidebar weather + holiday math.
'
' Run from the harness directory:
'   ./run.sh ~/workspace/soulsync-roku/source/connect/codecs.brs \
'            ~/workspace/soulsync-roku/source/player/nodeutil.brs \
'            ~/workspace/soulsync-roku/source/connect/x25519.brs \
'            ~/workspace/soulsync-roku/source/connect/chacha.brs \
'            ~/workspace/soulsync-roku/source/connect/hpke.brs \
'            ~/workspace/soulsync-roku/source/connect/ed25519.brs \
'            ~/workspace/soulsync-roku/source/connect/iplabel.brs \
'            ~/workspace/soulsync-roku/source/connect/verifier.brs \
'            ~/workspace/soulsync-roku/source/connect/vault.brs \
'            ~/workspace/soulsync-roku/source/player/homelogic.brs \
'            ~/workspace/soulsync-roku/source/player/sidebarlogic.brs \
'            ~/workspace/soulsync-roku/tests/test_sidebar.brs
' All files share one scope; this file's main() is the entry point.

function tpState() as object
    if m.tp = invalid then m.tp = { passed: 0, failed: 0 }
    return m.tp
end function

sub tpCheck(name as string, cond as boolean)
    st = tpState()
    if cond
        st.passed = st.passed + 1
        print "PASS "; name
    else
        st.failed = st.failed + 1
        print "FAIL "; name
    end if
end sub

function tpJoin(items as object) as string
    out = ""
    for i = 0 to items.Count() - 1
        if i > 0 then out = out + "|"
        out = out + items[i]
    end for
    return out
end function

function tpLabels(model as object) as string
    labels = []
    for each row in model.rows
        labels.Push(row.label)
    end for
    return tpJoin(labels)
end function

function tpRowById(model as object, id as string) as dynamic
    for each row in model.rows
        if row.id = id then return row
    end for
    return invalid
end function

function tpHasLabel(model as object, label as string) as boolean
    for each row in model.rows
        if row.label = label then return true
    end for
    return false
end function

function tpSbInput() as object
    return {
        order: [],
        hiddenSet: {},
        libraries: [],
        isAdmin: false,
        isGuest: false,
        watchingCount: 0,
        notifyCount: 0,
        hasProfile: true,
        profileName: "Ada",
        railHidden: false,
        current: { dest: "Home", id: "", mediaType: "" }
    }
end function

function tpLib(id as integer, kind as string, name as string, ownPage as boolean) as object
    return { id: id, idStr: iplIntStr(id), kind: kind, name: name, ownPage: ownPage, isMain: false, inGuide: true, uhd: -1 }
end function

' one click at `at`: true when it would open the sidebar on a first card
function tpClickOpens(keys as object, at as longinteger) as boolean
    now = rkLeftRun(keys.v, "left", true, at)
    keys.v = rkLeftRun(now, "left", false, at + 60)
    return not now.running
end function

sub tpTestLeftRun()
    keys = { v: { at: 0&, running: false } }
    t = 1800000000000&
    tpCheck("one left on the first card opens the sidebar", tpClickOpens(keys, t))
    stayed = true
    for n = 1 to 12
        if tpClickOpens(keys, t + n * 220) then stayed = false
    end for
    tpCheck("fast clicks stop at the first card, however many", stayed)
    tpCheck("after a short rest one opens it", tpClickOpens(keys, t + 12 * 220 + 60 + 350))
    tpClickOpens(keys, t + 9000)
    keys.v = rkLeftRun(keys.v, "down", true, t + 9100)
    keys.v = rkLeftRun(keys.v, "down", false, t + 9150)
    tpCheck("a row further down: its first left opens it", tpClickOpens(keys, t + 9200))
    ' the clock was set back in between: no run
    tpCheck("a clock set back is no run", tpClickOpens(keys, t))
end sub

sub main()
    print "== left along a row =="
    tpTestLeftRun()
    print "== nav arrange =="
    tpTestArrange()
    print "== server prefs / effective order+hidden =="
    tpTestPrefs()
    print "== settings parse extension =="
    tpTestSettingsParse()
    print "== model: default =="
    tpTestModelDefault()
    print "== model: gating =="
    tpTestModelGating()
    print "== model: order + sections =="
    tpTestModelOrder()
    print "== model: libraries =="
    tpTestModelLibraries()
    print "== model: badges + focus =="
    tpTestModelBadgesFocus()
    print "== selection =="
    tpTestSelection()
    print "== wire parses =="
    tpTestWire()
    print "== weather + holidays =="
    tpTestWeather()
    print "== scene conditions =="
    tpTestScene()
    print "== sides off (soulsync #2783) =="
    tpTestSides()
    st = tpState()
    print "SIDEBAR TESTS: "; st.passed; " passed, "; st.failed; " failed"
end sub

' ------------------------------------------------------------ arrange

sub tpTestArrange()
    hidden = {}
    tpCheck("arrange: default order kept", tpJoin(sbNavArrange(["a", "b", "c"], [], hidden)) = "a|b|c")
    tpCheck("arrange: profile order applied", tpJoin(sbNavArrange(["a", "b", "c"], ["b", "a"], hidden)) = "b|a|c")
    tpCheck("arrange: hidden dropped", tpJoin(sbNavArrange(["a", "b", "c"], [], { "a": true })) = "b|c")
    tpCheck("arrange: home can never be hidden", tpJoin(sbNavArrange(["/player", "/player/movies"], [], { "/player": true })) = "/player|/player/movies")
    tpCheck("arrange: duplicate order, last wins", tpJoin(sbNavArrange(["a", "b"], ["a", "b", "a"], hidden)) = "b|a")
    tpCheck("arrange: unranked keep relative order", tpJoin(sbNavArrange(["a", "b", "c", "d"], ["c"], hidden)) = "c|a|b|d")
    tpCheck("arrange: ranked but hidden is dropped", tpJoin(sbNavArrange(["a", "b", "c"], ["c", "b"], { "c": true })) = "b|a")
    tpCheck("arrange: order ids not in the list are ignored", tpJoin(sbNavArrange(["a", "b"], ["z", "b"], hidden)) = "b|a")
end sub

' ------------------------------------------------------------ prefs

sub tpTestPrefs()
    env = { server: { name: "Den", sidebar_order: ["/player/tv"], sidebar_hidden: ["/player/calendar"] }, settings: {} }
    prefs = sbParseServerPrefs(env)
    tpCheck("prefs: server name read", prefs.name = "Den")
    tpCheck("prefs: server order read", tpJoin(prefs.sidebar_order) = "/player/tv")
    tpCheck("prefs: server hidden read", tpJoin(prefs.sidebar_hidden) = "/player/calendar")

    bare = sbParseServerPrefs({ settings: {} })
    tpCheck("prefs: no server block -> defaults", bare.name = "" and bare.sidebar_order.Count() = 0 and bare.sidebar_hidden.Count() = 0)
    junk = sbParseServerPrefs({ server: { sidebar_order: [1, "/player/tv", true] } })
    tpCheck("prefs: non-string order entries skipped", tpJoin(junk.sidebar_order) = "/player/tv")

    settings = { sidebar_order: ["/player/music"], sidebar_hidden: ["/player/guide"] }
    tpCheck("effective order: profile wins when non-empty", tpJoin(sbEffectiveOrder(settings, prefs)) = "/player/music")
    emptyProfile = { sidebar_order: [], sidebar_hidden: [] }
    tpCheck("effective order: server fallback when profile empty", tpJoin(sbEffectiveOrder(emptyProfile, prefs)) = "/player/tv")
    hs = sbEffectiveHiddenSet(settings, prefs)
    tpCheck("effective hidden: union of profile + server", hs.DoesExist("/player/guide") and hs.DoesExist("/player/calendar") and hs.Count() = 2)
end sub

sub tpTestSettingsParse()
    d = hmDefaultSettings()
    tpCheck("settings: defaults carry empty sidebar order/hidden", d.sidebar_order.Count() = 0 and d.sidebar_hidden.Count() = 0)
    env = { settings: { sidebar_order: ["/player/podcasts", 7, "/player/music"], sidebar_hidden: ["/player/ratings"] }, server: {} }
    s = hmParseSettings(env)
    tpCheck("settings: sidebar_order parsed, junk skipped", tpJoin(s.sidebar_order) = "/player/podcasts|/player/music")
    tpCheck("settings: sidebar_hidden parsed", tpJoin(s.sidebar_hidden) = "/player/ratings")
end sub

' ------------------------------------------------------------ model

sub tpTestModelDefault()
    model = sbBuildModel(tpSbInput())
    want = "Ada|Search|Home|Live Guide|Calendar|Watchlist|Watching now|WATCH|Movies|TV Shows|YouTube|Video playlists|LISTEN|Music|Playlists|Podcasts|Audiobooks||Your ratings|Downloads|Notifications|Player Settings|Hide Sidebar"
    tpCheck("model: default row sequence + labels", tpLabels(model) = want)
    tpCheck("model: focus lands on Home", model.focusIndex = 2)
    homeRow = tpRowById(model, "/player")
    tpCheck("model: Home selected on Home", homeRow <> invalid and homeRow.selected)
    prof = tpRowById(model, "profile")
    tpCheck("model: profile row present + focusable", prof <> invalid and prof.focusable)

    noProf = tpSbInput()
    noProf.hasProfile = false
    m2 = sbBuildModel(noProf)
    tpCheck("model: no profile -> no profile row, no Search", tpRowById(m2, "profile") = invalid and not tpHasLabel(m2, "Search"))
    tpCheck("model: no profile -> Home first, focus 0", m2.rows[0].id = "/player" and m2.focusIndex = 0)
end sub

sub tpTestModelGating()
    guest = tpSbInput()
    guest.isGuest = true
    gm = sbBuildModel(guest)
    tpCheck("gating: guest loses Watchlist + Your ratings", not tpHasLabel(gm, "Watchlist") and not tpHasLabel(gm, "Your ratings"))
    tpCheck("gating: guest keeps Live Guide + Watching now", tpHasLabel(gm, "Live Guide") and tpHasLabel(gm, "Watching now"))

    admin = tpSbInput()
    admin.isAdmin = true
    am = sbBuildModel(admin)
    tpCheck("gating: admin footer is Users & Downloads", tpHasLabel(am, "Users & Downloads") and not tpHasLabel(am, "Downloads"))
    tpCheck("gating: non-admin footer is Downloads", tpHasLabel(sbBuildModel(tpSbInput()), "Downloads"))

    hid = tpSbInput()
    hid.hiddenSet = { "/player/guide": true, "/player": true }
    hm2 = sbBuildModel(hid)
    tpCheck("gating: hidden Live Guide is gone", not tpHasLabel(hm2, "Live Guide"))
    tpCheck("gating: Home survives the hidden set", tpHasLabel(hm2, "Home"))
end sub

sub tpTestModelOrder()
    inp = tpSbInput()
    inp.order = ["/player/podcasts", "/player/music"]
    m1 = sbBuildModel(inp)
    labels = tpLabels(m1)
    tpCheck("order: LISTEN follows the profile order", labels.Instr("LISTEN|Podcasts|Music|Playlists|Audiobooks") >= 0)

    allListenHidden = tpSbInput()
    allListenHidden.hiddenSet = { "/player/music": true, "/player/music/playlists": true, "/player/podcasts": true, "/player/audiobooks": true }
    m2 = sbBuildModel(allListenHidden)
    tpCheck("order: empty LISTEN section is not drawn", not tpHasLabel(m2, "LISTEN") and tpHasLabel(m2, "WATCH"))

    allWatchHidden = tpSbInput()
    allWatchHidden.hiddenSet = { "/player/movies": true, "/player/tv": true, "/player/youtube": true, "/player/video-playlists": true }
    m3 = sbBuildModel(allWatchHidden)
    tpCheck("order: empty WATCH section is not drawn", not tpHasLabel(m3, "WATCH") and tpHasLabel(m3, "LISTEN"))

    rail = tpSbInput()
    rail.railHidden = true
    tpCheck("order: rail hidden -> Pin Sidebar Rail", tpHasLabel(sbBuildModel(rail), "Pin Sidebar Rail"))
    tpCheck("order: rail shown -> Hide Sidebar", tpHasLabel(sbBuildModel(tpSbInput()), "Hide Sidebar"))
end sub

sub tpTestModelLibraries()
    libs = [
        tpLib(7, "movie", "Films", true),
        tpLib(8, "movie", "No Page", false),
        tpLib(9, "show", "Series", true),
        tpLib(10, "home", "", false),
        tpLib(11, "music", "Tunes", true)
    ]
    own = sbOwnPageLibraries(libs)
    ownIds = []
    for each l in own
        ownIds.Push(l.idStr)
    end for
    tpCheck("libraries: own-page set (own_page or home kind)", tpJoin(ownIds) = "7|9|10|11")

    inp = tpSbInput()
    inp.libraries = libs
    model = sbBuildModel(inp)
    labels = tpLabels(model)
    tpCheck("libraries: WATCH carries per-library rows in place", labels.Instr("WATCH|Movies|Films|TV Shows|Series|YouTube|Video playlists|Home videos|LISTEN") >= 0)
    tpCheck("libraries: no-page library absent", not tpHasLabel(model, "No Page"))
    tpCheck("libraries: music-kind library not in sections", not tpHasLabel(model, "Tunes"))
    libRow = tpRowById(model, "lib:10")
    tpCheck("libraries: blank home library falls back to Home videos", libRow <> invalid and libRow.label = "Home videos" and libRow.dest = "HomeVideos")
end sub

sub tpTestModelBadgesFocus()
    inp = tpSbInput()
    inp.watchingCount = 3
    inp.notifyCount = 5
    model = sbBuildModel(inp)
    w = tpRowById(model, "/player/watching")
    n = tpRowById(model, "notifications")
    tpCheck("badges: watching count rides its row", w <> invalid and w.badge = 3)
    tpCheck("badges: notify count rides its row", n <> invalid and n.badge = 5)
    tpCheck("badges: zero counts ride as 0", tpRowById(sbBuildModel(tpSbInput()), "/player/watching").badge = 0)

    onWatching = tpSbInput()
    onWatching.current = { dest: "WatchingNow", id: "", mediaType: "" }
    mw = sbBuildModel(onWatching)
    tpCheck("focus: WatchingNow current -> focus on its row", mw.focusIndex = 6 and mw.rows[6].selected)

    onLib = tpSbInput()
    onLib.libraries = [tpLib(7, "movie", "Films", true)]
    onLib.current = { dest: "Library", id: "7", mediaType: "" }
    ml = sbBuildModel(onLib)
    libRow = tpRowById(ml, "lib:7")
    tpCheck("focus: Library current selects its lib row", libRow <> invalid and libRow.selected and ml.rows[ml.focusIndex].id = "lib:7")

    nowhere = tpSbInput()
    nowhere.current = { dest: "SentToYou", id: "", mediaType: "" }
    mn = sbBuildModel(nowhere)
    tpCheck("focus: unlisted destination -> focus falls back to Home", mn.focusIndex = 2 and not mn.anySelected)
end sub

sub tpTestSelection()
    cur = { dest: "MovieDetail", id: "", mediaType: "" }
    tpCheck("sel: MovieDetail selects Movies", sbIsSelected("/player/movies", "", cur, false))
    tpCheck("sel: MovieDetail does not select TV", not sbIsSelected("/player/tv", "", cur, false))
    collShow = { dest: "CollectionDetail", id: "", mediaType: "show" }
    tpCheck("sel: show collection selects TV not Movies", sbIsSelected("/player/tv", "", collShow, false) and not sbIsSelected("/player/movies", "", collShow, false))
    collMovie = { dest: "CollectionDetail", id: "", mediaType: "movie" }
    tpCheck("sel: movie collection selects Movies", sbIsSelected("/player/movies", "", collMovie, false))
    tpCheck("sel: PlaylistDetail selects Playlists", sbIsSelected("/player/music/playlists", "", { dest: "PlaylistDetail", id: "", mediaType: "" }, false))
    tpCheck("sel: AlbumDetail selects Music", sbIsSelected("/player/music", "", { dest: "AlbumDetail", id: "", mediaType: "" }, false))
    tpCheck("sel: Library id match", sbIsSelected("lib:7", "movie", { dest: "Library", id: "7", mediaType: "" }, false))
    tpCheck("sel: Library id mismatch", not sbIsSelected("lib:7", "movie", { dest: "Library", id: "9", mediaType: "" }, false))
    tpCheck("sel: HomeVideos matches home lib by id", sbIsSelected("lib:10", "home", { dest: "HomeVideos", id: "10", mediaType: "" }, false))
    tpCheck("sel: admin row selected on AdminUsers for admin", sbIsSelected("admin", "", { dest: "AdminUsers", id: "", mediaType: "" }, true))
    tpCheck("sel: admin row not selected for non-admin", not sbIsSelected("admin", "", { dest: "AdminUsers", id: "", mediaType: "" }, false))
    tpCheck("sel: downloads row selected on Downloads for non-admin", sbIsSelected("downloads", "", { dest: "Downloads", id: "", mediaType: "" }, false))
end sub

' ------------------------------------------------------------ wire parses

sub tpTestWire()
    presence = { sessions: [{ you: true }, { you: false }, {}] }
    tpCheck("wire: presence counts others only", sbParsePresenceCount(presence) = 2)
    tpCheck("wire: presence without sessions -> 0 (field defaults empty)", sbParsePresenceCount({}) = 0)
    tpCheck("wire: presence non-object -> invalid", sbParsePresenceCount(invalid) = invalid)
    tpCheck("wire: presence non-boolean you fails the decode", sbParsePresenceCount({ sessions: [{ you: "yes" }] }) = invalid)
    tpCheck("wire: presence non-array sessions fails the decode", sbParsePresenceCount({ sessions: {} }) = invalid)
    tpCheck("wire: presence string sessions fails the decode", sbParsePresenceCount({ sessions: "x" }) = invalid)
    tpCheck("wire: presence mistyped session field fails the decode", sbParsePresenceCount({ sessions: [{ you: false, profile_id: "abc" }] }) = invalid)
    tpCheck("wire: presence mistyped nested field fails the decode", sbParsePresenceCount({ sessions: [{ you: false, meta: { start_at: "abc" } }] }) = invalid)
    tpCheck("wire: presence object-typed string field fails the decode", sbParsePresenceCount({ sessions: [{ you: false, title: {} }] }) = invalid)
    tpCheck("wire: presence mistyped sharing fails the decode", sbParsePresenceCount({ sharing: "yes", sessions: [] }) = invalid)
    tpCheck("wire: presence quoted boolean you decodes (isLenient)", sbParsePresenceCount({ sessions: [{ you: "true" }, { you: "false" }] }) = 1)
    fullSession = { you: false, profile_id: 3, profile: { name: "Ada" }, meta: { title: "X" }, channel: { id: "1", number: 5 }, position: 12.5 }
    tpCheck("wire: presence full session decodes + counts", sbParsePresenceCount({ sessions: [fullSession] }) = 1)

    tpCheck("wire: notify unread field wins", sbParseNotifyUnread({ unread: 4, notifications: [] }) = 4)
    tpCheck("wire: notify unread clamps at 0", sbParseNotifyUnread({ unread: -2 }) = 0)
    tpCheck("wire: notify falls back to counting unread items", sbParseNotifyUnread({ notifications: [{ id: 1, read: true }, { id: 2, read: false }, { id: 3 }] }) = 2)
    tpCheck("wire: notify fallback drops an item whose id doesn't read", sbParseNotifyUnread({ notifications: [{ id: 1, read: false }, { read: false }] }) = 1)
    tpCheck("wire: notify numeric-string unread reads", sbParseNotifyUnread({ unread: "3" }) = 3)
    tpCheck("wire: notify fractional unread truncates", sbParseNotifyUnread({ unread: 4.7 }) = 4)
    tpCheck("wire: notify junk unread falls back to the count", sbParseNotifyUnread({ unread: "abc", notifications: [{ id: 2, read: false }] }) = 1)
    tpCheck("wire: notify read_at marks an item read", sbParseNotifyUnread({ notifications: [{ id: 5, read_at: "2026-01-01T00:00:00Z" }] }) = 0)
    tpCheck("wire: notify lenient bool read ('yes' is read)", sbParseNotifyUnread({ notifications: [{ id: 7, read: "yes" }] }) = 0)
    tpCheck("wire: notify non-object body is an empty feed", sbParseNotifyUnread(invalid) = 0)

    adm = sbParseDownloadsAdmin({ is_admin: true })
    tpCheck("wire: downloads is_admin true", adm <> invalid and adm.isAdmin)
    tpCheck("wire: downloads is_admin non-boolean -> invalid", sbParseDownloadsAdmin({ is_admin: "yes" }) = invalid)
    noAdm = sbParseDownloadsAdmin({})
    tpCheck("wire: downloads missing is_admin -> false (model default)", noAdm <> invalid and not noAdm.isAdmin)
    tpCheck("wire: downloads mistyped success fails the decode", sbParseDownloadsAdmin({ success: "yes", is_admin: true }) = invalid)
    tpCheck("wire: downloads non-array downloads fails the decode", sbParseDownloadsAdmin({ is_admin: true, downloads: {} }) = invalid)
    tpCheck("wire: downloads mistyped row field fails the decode", sbParseDownloadsAdmin({ is_admin: true, downloads: [{ id: "x" }] }) = invalid)
    tpCheck("wire: downloads fractional size_bytes fails the decode", sbParseDownloadsAdmin({ is_admin: true, downloads: [{ size_bytes: 1.5 }] }) = invalid)
    admFull = sbParseDownloadsAdmin({ success: true, is_admin: true, downloads: [{ id: 1, title: "T", size_bytes: 2048 }] })
    tpCheck("wire: downloads well-formed row decodes", admFull <> invalid and admFull.isAdmin)

    prof = sbParseActiveProfile({ profile: { id: 3, guest: true, avatar_url: "/a.png", name: "Ada" } })
    tpCheck("wire: active profile parsed", prof <> invalid and prof.id = "3" and prof.guest and prof.avatarUrl = "/a.png")
    tpCheck("wire: fractional profile id rejected", sbParseActiveProfile({ profile: { id: 3.5 } }) = invalid)
    tpCheck("wire: whole profile id as 3.0 rejected", sbParseActiveProfile({ profile: { id: 3.0 } }) = invalid)
    tpCheck("wire: string profile id accepted", sbParseActiveProfile({ profile: { id: "3" } }) <> invalid)
    tpCheck("wire: missing profile -> invalid", sbParseActiveProfile({}) = invalid)
    guestJunk = sbParseActiveProfile({ profile: { id: 3, guest: "yes" } })
    tpCheck("wire: non-boolean guest reads false", guestJunk <> invalid and not guestJunk.guest)

    list = { profiles: [{ id: 3, name: "Ada", avatar_url: "/x.png" }, { id: 4, name: "Bo", avatar_url: "/y.png" }] }
    tpCheck("wire: profile list avatar by id", sbParseProfileListAvatar(list, "4") = "/y.png")
    tpCheck("wire: profile list avatar no match", sbParseProfileListAvatar(list, "9") = "")
    tpCheck("wire: profile list entry without a name is skipped", sbParseProfileListAvatar({ profiles: [{ id: 4, avatar_url: "/y.png" }] }, "4") = "")
    tpCheck("wire: profile list float id 4.0 does not match", sbParseProfileListAvatar({ profiles: [{ id: 4.0, name: "Bo", avatar_url: "/y.png" }] }, "4") = "")
    tpCheck("wire: profile list string id reads", sbParseProfileListAvatar({ profiles: [{ id: "4", name: "Bo", avatar_url: "/y.png" }] }, "4") = "/y.png")
end sub

' ------------------------------------------------------------ weather

sub tpTestWeather()
    body = {
        scene: "clear",
        snapshot: { current: { temp: 21.4, condition: "Clear" }, utc_offset_seconds: -28800 },
        holidays: true,
        location: { country_code: "US" }
    }
    w = sbParseWeather(body)
    tpCheck("weather: parse keeps scene/temp/offset/country", w <> invalid and w.scene = "clear" and w.temp = 21.4 and w.utcOffsetSeconds = -28800 and w.countryCode = "US" and w.holidaysOn)
    tpCheck("weather: missing snapshot -> invalid", sbParseWeather({ scene: "clear" }) = invalid)
    tpCheck("weather: missing scene -> invalid", sbParseWeather({ snapshot: { current: {} } }) = invalid)
    tpCheck("weather: missing current -> invalid", sbParseWeather({ scene: "clear", snapshot: {} }) = invalid)
    wStrHol = sbParseWeather({ scene: "clear", snapshot: { current: { temp: 21.4 } }, holidays: "true" })
    tpCheck("weather: string holidays reads false (booleanOrNull)", wStrHol <> invalid and not wStrHol.holidaysOn)
    wNumHol = sbParseWeather({ scene: "clear", snapshot: { current: { temp: 21.4 } }, holidays: 1 })
    tpCheck("weather: numeric holidays reads false (booleanOrNull)", wNumHol <> invalid and not wNumHol.holidaysOn)
    wFloatOff = sbParseWeather({ scene: "clear", snapshot: { current: { temp: 21.4 }, utc_offset_seconds: 3600.7 } })
    tpCheck("weather: float utc offset reads 0 (intOrNull, no truncation)", wFloatOff <> invalid and wFloatOff.utcOffsetSeconds = 0)
    wStrOff = sbParseWeather({ scene: "clear", snapshot: { current: { temp: 21.4 }, utc_offset_seconds: "3600" } })
    tpCheck("weather: string utc offset reads its value (intOrNull)", wStrOff <> invalid and wStrOff.utcOffsetSeconds = 3600)

    tpCheck("round: 21.4 -> 21", sbRoundJava(21.4) = 21)
    tpCheck("round: 21.5 -> 22 (half up)", sbRoundJava(21.5) = 22)
    tpCheck("round: -1.5 -> -1 (JVM)", sbRoundJava(-1.5) = -1)
    tpCheck("round: -1.6 -> -2 (JVM)", sbRoundJava(-1.6) = -2)
    tpCheck("temp label", sbWeatherTempLabel(w) = "21°")
    noTemp = sbParseWeather({ scene: "rain", snapshot: { current: { condition: "Rain" } } })
    tpCheck("temp label empty without temp", sbWeatherTempLabel(noTemp) = "")

    ' 2026-12-25T12:00:00Z, offset 0: Christmas Day at the location
    wUtc = sbParseWeather({ scene: "clear", snapshot: { current: { temp: 21.4, condition: "Clear" }, utc_offset_seconds: 0 }, holidays: true, location: { country_code: "US" } })
    tpCheck("label: christmas day", sbWeatherLabel(wUtc, 1798200000&) = "21° · Christmas")
    ' same instant with decorations off -> the condition shows
    wOff = sbParseWeather({ scene: "clear", snapshot: { current: { temp: 21.4, condition: "Clear" }, utc_offset_seconds: 0 }, holidays: false, location: { country_code: "US" } })
    tpCheck("label: decorations off -> condition", sbWeatherLabel(wOff, 1798200000&) = "21° · Clear")
    ' 2026-11-26T12:00:00Z: US Thanksgiving
    tpCheck("label: us thanksgiving", sbWeatherLabel(wUtc, 1795694400&) = "21° · Thanksgiving")
    ' 2026-02-17T12:00:00Z: Lunar New Year
    tpCheck("label: lunar new year", sbWeatherLabel(wUtc, 1771329600&) = "21° · Lunar New Year")
    ' 2026-12-24T02:00:00Z at UTC-8 is still Dec 23 locally: in the
    ' Christmas window (18..26), so the holiday still labels
    tpCheck("label: offset crossing stays in window", sbWeatherLabel(w, 1798077600&) = "21° · Christmas")
    ' 2026-06-15T12:00:00Z is a plain day: an empty-string
    ' condition is not null, so it joins and leaves the
    ' trailing separator (SidebarWeatherLabel's listOfNotNull)
    wEmptyCond = sbParseWeather({ scene: "clear", snapshot: { current: { temp: 21.4, condition: "" }, utc_offset_seconds: 0 }, holidays: false, location: { country_code: "US" } })
    tpCheck("label: empty-string condition joins (trailing separator)", sbWeatherLabel(wEmptyCond, 1781524800&) = "21° · ")
    wEmptyOnly = sbParseWeather({ scene: "rain", snapshot: { current: { condition: "" } } })
    tpCheck("label: empty condition alone is an empty label", sbWeatherLabel(wEmptyOnly, 1781524800&) = "")
    wNoCond = sbParseWeather({ scene: "clear", snapshot: { current: { temp: 21.4 }, utc_offset_seconds: 0 }, holidays: false })
    tpCheck("label: absent condition -> temp only", sbWeatherLabel(wNoCond, 1781524800&) = "21°")

    xmas = sbHolidayOn(2026, 12, 25, "US")
    tpCheck("holiday: christmas day isDay", xmas <> invalid and xmas.isDay)
    eve = sbHolidayOn(2026, 12, 23, "US")
    tpCheck("holiday: dec 23 in window, not the day", eve <> invalid and not eve.isDay)
    tpCheck("holiday: dec 27 out of window", sbHolidayOn(2026, 12, 27, "US") = invalid)
    hall = sbHolidayOn(2026, 10, 31, "US")
    tpCheck("holiday: halloween isDay", hall <> invalid and hall.isDay)
    tpCheck("holiday: oct 23 before halloween window", sbHolidayOn(2026, 10, 23, "US") = invalid)
    tg = sbHolidayOn(2026, 11, 26, "US")
    tpCheck("holiday: us thanksgiving 2026 is nov 26", tg <> invalid and tg.isDay)
    tpCheck("holiday: nov 22 before thanksgiving window", sbHolidayOn(2026, 11, 22, "US") = invalid)
    tgCa = sbHolidayOn(2026, 10, 12, "CA")
    tpCheck("holiday: ca thanksgiving 2026 is oct 12", tgCa <> invalid and tgCa.isDay)
    ny = sbHolidayOn(2026, 1, 1, "US")
    tpCheck("holiday: jan 1 new year, isDay false (eve is the day)", ny <> invalid and not ny.isDay)
    nyEve = sbHolidayOn(2026, 12, 31, "US")
    tpCheck("holiday: dec 31 new year isDay", nyEve <> invalid and nyEve.isDay)
    lunarEve = sbHolidayOn(2026, 2, 16, "US")
    tpCheck("holiday: lunar eve counts as the day", lunarEve <> invalid and lunarEve.isDay)
    tpCheck("holiday: plain day has none", sbHolidayOn(2026, 6, 15, "US") = invalid)

    d = sbLocalDate(0, 1798200000&)
    tpCheck("localdate: christmas 2026 at utc", d.y = 2026 and d.m = 12 and d.d = 25)
    d2 = sbLocalDate(-28800, 1798077600&)
    tpCheck("localdate: utc-8 pulls back a day", d2.y = 2026 and d2.m = 12 and d2.d = 23)
    ' 2026-12-25 was a Friday; Java DayOfWeek FRIDAY = 5
    tpCheck("dow: 2026-12-25 is friday (5)", sbDayOfWeek(sbDayNumber(2026, 12, 25)) = 5)
    tpCheck("dow: epoch day 0 is thursday (4)", sbDayOfWeek(0&) = 4)
end sub

' ------------------------------------------------------------ scene conditions

function tpNear(a as double, b as double) as boolean
    return Abs(a - b) < 0.0015
end function

function tpSceneWeather(cur as object, extra as object) as object
    body = { scene: "clear", snapshot: { current: cur, utc_offset_seconds: 0 }, holidays: false, location: { country_code: "US" } }
    if extra <> invalid
        for each k in extra
            body[k] = extra[k]
        end for
    end if
    return sbParseWeather(body)
end function

sub tpTestScene()
    ' the widened parse: a full snapshot keeps the scene fields
    full = sbParseWeather({
        scene: "clear", units: "celsius",
        snapshot: {
            current: { temp: 21.4, condition: "Clear", is_day: 1, weather_code: 2, cloud_cover: 50, wind_speed: 20.5, wind_gusts: 40.25, wind_direction: 270, precipitation: 0.4 },
            daily: [{ sunrise: "2026-06-15T06:00", sunset: "2026-06-15T20:00" }],
            utc_offset_seconds: 0
        },
        holidays: true,
        location: { country_code: "US", latitude: 42.3 }
    })
    tpCheck("scene parse: full snapshot fields", full <> invalid and full.isDay and full.isDayProvided and full.units = "celsius" and full.weatherCode = 2 and full.cloudCover = 50 and tpNear(full.windSpeed, 20.5) and tpNear(full.windGusts, 40.25) and tpNear(full.windDirection, 270.0) and tpNear(full.precipitation, 0.4) and full.sunrise = "2026-06-15T06:00" and full.sunset = "2026-06-15T20:00" and tpNear(full.latitude, 42.3))
    sparse = sbParseWeather({ scene: "clear", snapshot: { current: { temp: 21.4 } } })
    tpCheck("scene parse: sparse defaults", sparse <> invalid and sparse.isDay and not sparse.isDayProvided and sparse.units = "fahrenheit" and sparse.weatherCode = invalid and sparse.cloudCover = invalid and sparse.windSpeed = invalid and sparse.sunrise = invalid and sparse.latitude = 0.0)
    dayBool = sbParseWeather({ scene: "clear", snapshot: { current: { is_day: false } } })
    tpCheck("scene parse: is_day boolean false", dayBool <> invalid and not dayBool.isDay and dayBool.isDayProvided)
    dayZero = sbParseWeather({ scene: "clear", snapshot: { current: { is_day: 0 } } })
    tpCheck("scene parse: is_day int 0", dayZero <> invalid and not dayZero.isDay and dayZero.isDayProvided)
    dayText = sbParseWeather({ scene: "clear", snapshot: { current: { is_day: "yes" } } })
    tpCheck("scene parse: is_day text unprovided", dayText <> invalid and dayText.isDay and not dayText.isDayProvided)
    unitNum = sbParseWeather({ scene: "clear", units: 7, snapshot: { current: { temp: 21.4 } } })
    tpCheck("scene parse: units number reads as its content", unitNum <> invalid and unitNum.units = "7")
    unitBool = sbParseWeather({ scene: "clear", units: true, snapshot: { current: { temp: 21.4 } } })
    tpCheck("scene parse: units boolean reads as its content", unitBool <> invalid and unitBool.units = "true")
    unitObj = sbParseWeather({ scene: "clear", units: { x: 1 }, snapshot: { current: { temp: 21.4 } } })
    tpCheck("scene parse: units object keeps the default", unitObj <> invalid and unitObj.units = "fahrenheit")

    tpCheck("localminutes: noon utc", sbLocalMinutes(0, 1798200000&) = 720)
    tpCheck("localminutes: utc-8 evening before", sbLocalMinutes(-28800, 1798077600&) = 1080)
    tpCheck("localminutes: +1h at epoch", sbLocalMinutes(3600, 0&) = 60)
    tpCheck("localminutes: -1h wraps to 23:00", sbLocalMinutes(-3600, 0&) = 1380)

    tpCheck("parselocal: iso sunrise", sbParseLocalMinutes("2026-10-06T07:14") = 434)
    tpCheck("parselocal: no time -> invalid", sbParseLocalMinutes("2026-10-06") = invalid)
    tpCheck("parselocal: empty -> invalid", sbParseLocalMinutes("") = invalid)
    tpCheck("parselocal: invalid -> invalid", sbParseLocalMinutes(invalid) = invalid)
    tpCheck("parselocal: one-digit hour -> invalid", sbParseLocalMinutes("2026-10-06T7:14") = invalid)

    noon = 1781524800&
    c = sbSceneConditions(tpSceneWeather({ weather_code: 0 }, invalid), noon)
    tpCheck("cond: code 0 clear, cover fallback .04", c.sky = "clear" and c.precip = "none" and tpNear(c.cloudCover, 0.04) and not c.cloudy)
    c = sbSceneConditions(tpSceneWeather({ weather_code: 1 }, invalid), noon)
    tpCheck("cond: code 1 cover fallback .18", c.sky = "clear" and tpNear(c.cloudCover, 0.18))
    c = sbSceneConditions(tpSceneWeather({ weather_code: 2, cloud_cover: 50 }, invalid), noon)
    tpCheck("cond: code 2 partly at 50", c.sky = "partly" and tpNear(c.cloudCover, 0.5) and c.cloudy)
    c = sbSceneConditions(tpSceneWeather({ weather_code: 2, cloud_cover: 80 }, invalid), noon)
    tpCheck("cond: code 2 at 80 promotes cloudy", c.sky = "cloudy" and tpNear(c.cloudCover, 0.8))
    c = sbSceneConditions(tpSceneWeather({ weather_code: 3 }, invalid), noon)
    tpCheck("cond: code 3 overcast, fallback .92", c.sky = "overcast" and tpNear(c.cloudCover, 0.92))
    c = sbSceneConditions(tpSceneWeather({ weather_code: 45 }, invalid), noon)
    tpCheck("cond: code 45 fog, fallback .7", c.sky = "fog" and tpNear(c.cloudCover, 0.7))
    c = sbSceneConditions(tpSceneWeather({ weather_code: 63 }, invalid), noon)
    tpCheck("cond: code 63 rain .65, cover floored .8", c.precip = "rain" and tpNear(c.intensity, 0.65) and c.sky = "overcast" and c.cloudCover >= 0.8 and not c.thunder)
    c = sbSceneConditions(tpSceneWeather({ weather_code: 63, precipitation: 2.0 }, invalid), noon)
    tpCheck("cond: precipitation sharpens intensity", c.precip = "rain" and tpNear(c.intensity, 0.59))
    c = sbSceneConditions(tpSceneWeather({ weather_code: 75 }, invalid), noon)
    tpCheck("cond: code 75 snow .92", c.precip = "snow" and tpNear(c.intensity, 0.92))
    c = sbSceneConditions(tpSceneWeather({ weather_code: 95 }, invalid), noon)
    tpCheck("cond: code 95 rain .75 + thunder", c.precip = "rain" and tpNear(c.intensity, 0.75) and c.thunder)
    c = sbSceneConditions(tpSceneWeather({ weather_code: 0, cloud_cover: 70 }, invalid), noon)
    tpCheck("cond: cover 70 under clear reads cloudy", c.cloudy and c.sky = "clear")

    c = sbSceneConditions(tpSceneWeather({ weather_code: 0, is_day: 0 }, invalid), noon)
    tpCheck("cond: provided is_day wins over the clock", not c.isDay)
    sunBody = {
        scene: "clear",
        snapshot: { current: { weather_code: 0 }, daily: [{ sunrise: "2026-06-15T06:00", sunset: "2026-06-15T20:00" }], utc_offset_seconds: 0 },
        holidays: false, location: { country_code: "US" }
    }
    sunW = sbParseWeather(sunBody)
    c = sbSceneConditions(sunW, noon)
    tpCheck("cond: isDay from sunrise/sunset at noon", c.isDay and tpNear(c.dayPhase, 0.4286) and tpNear(c.twilight, 0.0))
    c = sbSceneConditions(sunW, 1781505000&)
    tpCheck("cond: twilight .5 half an hour after sunrise", tpNear(c.twilight, 0.5) and tpNear(c.dayPhase, 0.0357))
    c = sbSceneConditions(sunW, 1781564400&)
    tpCheck("cond: night after sunset", not c.isDay)
    c = sbSceneConditions(tpSceneWeather({ weather_code: 0 }, invalid), 1781499600&)
    tpCheck("cond: clock fallback 05:00 is night", not c.isDay)

    c = sbSceneConditions(tpSceneWeather({ weather_code: 0, wind_speed: 20, wind_gusts: 40, wind_direction: 270 }, invalid), noon)
    tpCheck("cond: wind fields + gust ratio", tpNear(c.windMph, 20.0) and tpNear(c.gustMph, 40.0) and tpNear(c.gustRatio, 2.0) and tpNear(c.windStrength, 0.7143) and tpNear(c.windSide, 1.0))
    c = sbSceneConditions(tpSceneWeather({ weather_code: 0, wind_speed: -3, wind_gusts: -5 }, invalid), noon)
    tpCheck("cond: gust is max(gusts, speed), no floor of its own", tpNear(c.gustMph, -3.0) and tpNear(c.windMph, 0.0))
    c = sbSceneConditions(tpSceneWeather({ weather_code: 0, wind_gusts: -5 }, invalid), noon)
    tpCheck("cond: negative gusts alone read as 0", tpNear(c.gustMph, 0.0))
    tpCheck("windside: no direction -> +1", tpNear(sbWindSide(invalid), 1.0))
    tpCheck("windside: east wind -> -1", tpNear(sbWindSide(90.0), -1.0))
    tpCheck("windside: north wind leans .45", tpNear(Abs(sbWindSide(0.0)), 0.45))
    tpCheck("windstrength: calm under 8mph", tpNear(sbWindStrength(4.0, 6.0), 0.0))
    tpCheck("season: june northern summer", sbSeasonForMonth(5, false) = "summer")
    tpCheck("season: june southern winter", sbSeasonForMonth(5, true) = "winter")
    tpCheck("season: january southern summer", sbSeasonForMonth(0, true) = "summer")
    env = sbGustEnvelope(0.0)
    tpCheck("gust envelope: t=0 in range", env > 0.3 and env < 0.45)
    envOk = true
    for i = 0 to 40
        e = sbGustEnvelope(i * 0.7)
        if e < 0.0 or e > 1.0 then envOk = false
    end for
    tpCheck("gust envelope: stays in 0..1", envOk)

    tpCheck("fireworks: dec 31 23:29 -> .35", tpNear(sbFireworksLevel(12, 31, 1409), 0.35))
    tpCheck("fireworks: dec 31 23:30 -> 1", tpNear(sbFireworksLevel(12, 31, 1410), 1.0))
    tpCheck("fireworks: jan 1 00:29 -> 1", tpNear(sbFireworksLevel(1, 1, 29), 1.0))
    tpCheck("fireworks: jan 1 00:30 -> .35", tpNear(sbFireworksLevel(1, 1, 30), 0.35))
    tpCheck("fireworks: plain day -> 0", tpNear(sbFireworksLevel(6, 15, 1200), 0.0))

    xmasW = sbParseWeather({ scene: "clear", snapshot: { current: { temp: 21.4, weather_code: 95 }, utc_offset_seconds: 0 }, holidays: true, location: { country_code: "US" } })
    hm = sbHolidayMoment(xmasW, 1798200000&)
    tpCheck("moment: christmas day", hm <> invalid and hm.id = "christmas" and tpNear(hm.moment, 1.0) and hm.snow and tpNear(hm.fireworks, 0.0))
    c = sbSceneConditions(xmasW, 1798200000&)
    tpCheck("cond: christmas day snows over a thunder code", c.precip = "snow" and tpNear(c.intensity, 0.38) and c.sky = "overcast" and c.cloudCover >= 0.75 and not c.thunder)
    hm = sbHolidayMoment(xmasW, 1798077600&)
    tpCheck("moment: dec 24 is an eve day (moment 1, no snow)", hm <> invalid and tpNear(hm.moment, 1.0) and not hm.snow)
    dec23 = sbParseWeather({ scene: "clear", snapshot: { current: { temp: 21.4 }, utc_offset_seconds: -28800 }, holidays: true, location: { country_code: "US" } })
    hm = sbHolidayMoment(dec23, 1798077600&)
    tpCheck("moment: local dec 23 in window, moment 0", hm <> invalid and hm.id = "christmas" and tpNear(hm.moment, 0.0) and not hm.snow)
    nyeW = sbParseWeather({ scene: "clear", snapshot: { current: { temp: 21.4 }, utc_offset_seconds: 0 }, holidays: true, location: { country_code: "US" } })
    hm = sbHolidayMoment(nyeW, 1798760700&)
    tpCheck("moment: nye 23:45 fireworks 1", hm <> invalid and hm.id = "new_year" and tpNear(hm.fireworks, 1.0))
    hm = sbHolidayMoment(nyeW, 1798747200&)
    tpCheck("moment: nye 20:00 fireworks .35", hm <> invalid and tpNear(hm.fireworks, 0.35))
    hm = sbHolidayMoment(nyeW, 1798762500&)
    tpCheck("moment: jan 1 00:15 fireworks 1", hm <> invalid and tpNear(hm.fireworks, 1.0))
    hm = sbHolidayMoment(nyeW, 1798768800&)
    tpCheck("moment: jan 1 02:00 fireworks .35", hm <> invalid and tpNear(hm.fireworks, 0.35))
    hm = sbHolidayMoment(nyeW, 1771329600&)
    tpCheck("moment: lunar day fireworks .45", hm <> invalid and hm.id = "lunar_new_year" and tpNear(hm.fireworks, 0.45) and tpNear(hm.moment, 1.0))
    hm = sbHolidayMoment(nyeW, 1795694400&)
    tpCheck("moment: thanksgiving day", hm <> invalid and hm.id = "thanksgiving" and tpNear(hm.moment, 1.0) and not hm.snow)
    offW = sbParseWeather({ scene: "clear", snapshot: { current: { temp: 21.4 }, utc_offset_seconds: 0 }, holidays: false, location: { country_code: "US" } })
    tpCheck("moment: decorations off -> invalid", sbHolidayMoment(offW, 1798200000&) = invalid)
    tpCheck("moment: no weather -> invalid", sbHolidayMoment(invalid, 1798200000&) = invalid)
    tpCheck("cond: no weather -> invalid", sbSceneConditions(invalid, 1798200000&) = invalid)
end sub

' ------------------------------------------------------------ sides off

function tpSidesBody(video as string, books as string, pods as string, games as string) as string
    return "{""success"": true, ""sides"": {""music"": {""label"": ""Music"", ""on"": true}, ""video"": {""label"": ""Movies & TV"", ""on"": " + video + "}, ""audiobooks"": {""label"": ""Audiobooks"", ""on"": " + books + "}, ""podcasts"": {""label"": ""Podcasts"", ""on"": " + pods + "}, ""games"": {""label"": ""Games"", ""on"": " + games + "}}}"
end function

function tpOffKeys(off as dynamic) as string
    if off = invalid then return "invalid"
    keys = []
    for each side in sdSides()
        if sdIsOff(off, side) then keys.Push(side)
    end for
    return tpJoin(keys)
end function

function tpWatchTags(calls as object) as string
    tags = []
    for each c in calls
        tags.Push(c.tag)
    end for
    return tpJoin(tags)
end function

sub tpTestSides()
    ' parsing
    allOn = ParseJSON(tpSidesBody("true", "true", "true", "true"))
    tpCheck("sides: all on -> nothing off", tpOffKeys(sdParseSides(allOn)) = "")
    videoOff = ParseJSON(tpSidesBody("false", "true", "true", "true"))
    tpCheck("sides: video off read", tpOffKeys(sdParseSides(videoOff)) = "video")
    mixed = ParseJSON(tpSidesBody("true", "false", "false", "false"))
    tpCheck("sides: books + podcasts + games off read", tpOffKeys(sdParseSides(mixed)) = "audiobooks|podcasts|games")
    musicOff = ParseJSON("{""success"": true, ""sides"": {""music"": {""on"": false}, ""video"": {""on"": true}}}")
    tpCheck("sides: music off read", tpOffKeys(sdParseSides(musicOff)) = "music")
    tpCheck("sides: music off takes music and playlists", not sdPlaceShown({ music: true }, "/player/music") and not sdPlaceShown({ music: true }, "/player/music/playlists") and sdPlaceShown({ music: true }, "/player/tv"))
    tpCheck("sides: the guide stays while there is video or music", sdPlaceShown({ music: true }, "/player/guide") and sdPlaceShown({ video: true }, "/player/guide") and not sdPlaceShown({ music: true, video: true }, "/player/guide"))
    strOn = ParseJSON("{""success"": true, ""sides"": {""video"": {""on"": ""false""}, ""games"": {""on"": 0}, ""podcasts"": {}}}")
    tpCheck("sides: only a real false is off", tpOffKeys(sdParseSides(strOn)) = "")
    tpCheck("sides: a missing side is on", tpOffKeys(sdParseSides(ParseJSON("{""sides"": {""games"": {""on"": false}}}"))) = "games")
    tpCheck("sides: no sides key -> invalid", sdParseSides(ParseJSON("{""success"": true}")) = invalid)
    tpCheck("sides: sides not an object -> invalid", sdParseSides(ParseJSON("{""sides"": [1, 2]}")) = invalid)
    tpCheck("sides: success false -> invalid", sdParseSides(ParseJSON("{""success"": false, ""sides"": {""video"": {""on"": false}}}")) = invalid)
    tpCheck("sides: no body -> invalid", sdParseSides(invalid) = invalid)
    tpCheck("sides: a string body -> invalid", sdParseSides("nope") = invalid)

    ' old servers and failures never hide anything
    prevVideo = { video: true }
    tpCheck("sides: success reads the answer", tpOffKeys(sdOffAfter({}, "success", 200, videoOff)) = "video")
    tpCheck("sides: success turns a side back on", tpOffKeys(sdOffAfter(prevVideo, "success", 200, allOn)) = "")
    tpCheck("sides: old server 200 non-json -> nothing off", tpOffKeys(sdOffAfter(prevVideo, "success", 200, invalid)) = "")
    tpCheck("sides: old server 404 -> nothing off", tpOffKeys(sdOffAfter(prevVideo, "http_error", 404, invalid)) = "")
    tpCheck("sides: device refusal 403 -> nothing off", tpOffKeys(sdOffAfter(prevVideo, "http_error", 403, invalid)) = "")
    tpCheck("sides: revoked -> nothing off", tpOffKeys(sdOffAfter(prevVideo, "unauthorized", 401, invalid)) = "")
    tpCheck("sides: first call unreachable -> nothing off", tpOffKeys(sdOffAfter(invalid, "unreachable", 0, invalid)) = "")
    tpCheck("sides: first call 500 -> nothing off", tpOffKeys(sdOffAfter({}, "http_error", 500, invalid)) = "")
    tpCheck("sides: unreachable keeps the last answer", tpOffKeys(sdOffAfter(prevVideo, "unreachable", 0, invalid)) = "video")
    tpCheck("sides: busy 503 keeps the last answer", tpOffKeys(sdOffAfter(prevVideo, "http_error", 503, invalid)) = "video")
    tpCheck("sides: same off sets match", sdSameOff({ video: true }, { video: true }) and sdSameOff({}, invalid))
    tpCheck("sides: different off sets differ", not sdSameOff({ video: true }, {}) and not sdSameOff({ games: true }, { podcasts: true }))

    ' which places belong to a side
    tpCheck("sides: movies/tv/youtube/playlists/calendar/watchlist are video", sdPlaceSide("/player/movies") = "video" and sdPlaceSide("/player/tv") = "video" and sdPlaceSide("/player/youtube") = "video" and sdPlaceSide("/player/video-playlists") = "video" and sdPlaceSide("/player/calendar") = "video" and sdPlaceSide("/player/watchlist") = "video")
    tpCheck("sides: library places are video", sdPlaceSide("lib:7") = "video")
    tpCheck("sides: podcasts + audiobooks", sdPlaceSide("/player/podcasts") = "podcasts" and sdPlaceSide("/player/audiobooks") = "audiobooks")
    tpCheck("sides: shared places have no side", sdPlaceSide("/player") = "" and sdPlaceSide("/player/guide") = "" and sdPlaceSide("/player/ratings") = "" and sdPlaceSide("/player/watching") = "")

    ' which tabs hide
    base = tpSbInput()
    base.libraries = [tpLib(1, "movie", "Kids Movies", true), tpLib(2, "show", "Anime", true), tpLib(3, "home", "", true)]
    plain = tpLabels(sbBuildModel(base))
    tpCheck("sides: no sidesOff -> same sidebar as before", plain.Instr("Calendar") >= 0 and plain.Instr("Kids Movies") >= 0 and plain.Instr("Home videos") >= 0)
    noneOff = tpSbInput()
    noneOff.libraries = base.libraries
    noneOff.sidesOff = {}
    tpCheck("sides: nothing off -> identical rows", tpLabels(sbBuildModel(noneOff)) = plain)
    badOff = tpSbInput()
    badOff.libraries = base.libraries
    badOff.sidesOff = "video"
    tpCheck("sides: a sidesOff that isn't a set is ignored", tpLabels(sbBuildModel(badOff)) = plain)
    gamesOff = tpSbInput()
    gamesOff.libraries = base.libraries
    gamesOff.sidesOff = { games: true }
    tpCheck("sides: games off changes no tab", tpLabels(sbBuildModel(gamesOff)) = plain)

    vIn = tpSbInput()
    vIn.libraries = base.libraries
    vIn.sidesOff = { video: true }
    vm = sbBuildModel(vIn)
    tpCheck("sides: video off hides Movies + TV Shows", not tpHasLabel(vm, "Movies") and not tpHasLabel(vm, "TV Shows"))
    tpCheck("sides: video off hides YouTube + Video playlists", not tpHasLabel(vm, "YouTube") and not tpHasLabel(vm, "Video playlists"))
    tpCheck("sides: video off hides Calendar + Watchlist", not tpHasLabel(vm, "Calendar") and not tpHasLabel(vm, "Watchlist"))
    tpCheck("sides: video off hides library + home videos places", not tpHasLabel(vm, "Kids Movies") and not tpHasLabel(vm, "Anime") and not tpHasLabel(vm, "Home videos"))
    tpCheck("sides: video off drops the WATCH heading", not tpHasLabel(vm, "WATCH"))
    tpCheck("sides: video off keeps Home, guide, ratings, watching", tpHasLabel(vm, "Home") and tpHasLabel(vm, "Live Guide") and tpHasLabel(vm, "Your ratings") and tpHasLabel(vm, "Watching now"))
    tpCheck("sides: video off keeps every LISTEN place", tpLabels(vm).Instr("LISTEN|Music|Playlists|Podcasts|Audiobooks") >= 0)

    pIn = tpSbInput()
    pIn.sidesOff = { podcasts: true }
    pm = sbBuildModel(pIn)
    tpCheck("sides: podcasts off hides Podcasts only", not tpHasLabel(pm, "Podcasts") and tpHasLabel(pm, "Audiobooks") and tpHasLabel(pm, "Movies"))
    aIn = tpSbInput()
    aIn.sidesOff = { audiobooks: true }
    am = sbBuildModel(aIn)
    tpCheck("sides: audiobooks off hides Audiobooks only", not tpHasLabel(am, "Audiobooks") and tpHasLabel(am, "Podcasts"))

    onMovies = tpSbInput()
    onMovies.sidesOff = { video: true }
    onMovies.current = { dest: "Movies", id: "", mediaType: "" }
    om = sbBuildModel(onMovies)
    tpCheck("sides: on an off page, focus falls to Home", om.focusIndex >= 0 and om.rows[om.focusIndex].id = "/player")

    ' watching now's poll
    tpCheck("sides: watching polls games when on", tpWatchTags(sdWatchingCalls({})) = "ppresence|pparties|ptogether|pgames")
    tpCheck("sides: watching polls games with no set", tpWatchTags(sdWatchingCalls(invalid)) = "ppresence|pparties|ptogether|pgames")
    tpCheck("sides: games off stops the games poll", tpWatchTags(sdWatchingCalls({ games: true })) = "ppresence|pparties|ptogether")
    tpCheck("sides: video off still polls games", tpWatchTags(sdWatchingCalls({ video: true })) = "ppresence|pparties|ptogether|pgames")
    gp = sdWatchingCalls({})
    tpCheck("sides: games poll path unchanged", gp[3].path = "/api/games/sessions")

    ' screens read the shell's set; none without one
    tpCheck("sides: no global -> nothing off", tpOffKeys(sdGlobalOff()) = "")
    tpCheck("sides: home enrich gate reads video", sdIsOff({ video: true }, "video") and not sdIsOff({ games: true }, "video") and not sdIsOff(invalid, "video"))
end sub
