' MainScene — shell of the channel.
' Translation of the Android TV app's PlayerShell
' (PlayerShell.kt, Android main dece11d, 0.8.4) at shell
' scope: the sidebar (components/widgets/Sidebar.brs, fed
' by source/player/sidebarlogic.brs) with a content area to
' the right; until a server is paired, the pairing screen
' takes over the whole scene. Home is the default landing
' screen.
'
' The shell owns what PlayerShell owns: the settings fetch
' (with its backoff retries) that feeds the sidebar's order
' / hidden / server name, the presence fetch behind the
' Watching now badge, the notifications feed behind the
' bell's badge, the downloads meta behind the footer's
' admin gate, the active device profile behind the guest
' flag and the avatar, and the sidebar weather (refetched
' every 15 minutes, as SidebarSkyUpdater loops). The shell
' also owns the profile's theme (PlayerShell's applyAccent
' / applyCanvas LaunchedEffects): every settings landing
' re-derives the theme AA (source/player/theme.brs) and
' re-renders the shell's own surfaces and the sidebar from
' it; Home derives its own from its own settings fetch, as
' it does its layout. Home
' publishes its catalog's own-page libraries
' (HomeWarmCache's mirror), and the sidebar re-derives from
' all of it on every change — a profile switch is a fresh
' derivation (refreshShell, next to HomeScreen.reloadHome).
' Shell fetches carry an epoch (m.shellEpoch): a profile
' switch or a revocation bumps it, and an outcome stamped
' with an older epoch is dropped — the cancellation
' Android's LaunchedEffect(api / profileEpoch) restarts
' give it. Back with the sidebar focused asks before the
' app closes (the exit-confirm dialog, MainScene.xml).
'
' Destinations whose screens are later milestones route to
' StubScreen, so the shell's state — current destination,
' sidebar selection, focus — stays truthful; the stub is
' labelled with the destination's own name and nothing
' more. The profile row opens the same stub: Android opens
' the profile SHEET there (a modal, not a destination —
' the current destination is left untouched), and the
' sheet is its own milestone.
' TODO(milestone: screens): one real screen per destination
' replaces the stub, destination by destination.
'
' Navigation (PlayerShell's back stack, Dec 10, 2026 —
' the video browsing milestone): sidebar selections are
' clearToRoot — they reset the stack to a base screen
' (Home, a stub, or the LibraryScreen serving Movies / TV
' Shows / a per-library page). A content screen's
' navigateRequest PUSHES: MovieDetail / ShowDetail /
' EpisodeDetail open a DetailScreen over the current
' screen; destinations not yet built push a fresh
' StubScreen. Back pops the stack (the screen underneath
' was kept alive hidden, so its focus state is intact —
' Android's TvFocusMemory result), then pops the base to
' Home, then opens the sidebar. DetailScreen consumes
' Back itself while its season view is up.
' TODO(milestone: profile sheet): the profile sheet
' (switch profile / sign out), wired to refreshShell +
' HomeScreen.reloadHome on a switch.
' TODO(milestone: shell): Android scrolls Home to its top
' when Home is chosen from the sidebar while already on
' Home (HomeTop); HomeScreen has no scroll-to-top call yet.

sub init()
    m.background = m.top.findNode("background")
    m.sidebar = m.top.findNode("sidebar")
    m.contentRoot = m.top.findNode("contentRoot")
    m.pairingScreen = m.top.findNode("pairingScreen")
    m.exitGroup = m.top.findNode("exitConfirm")
    m.exitStayBg = m.top.findNode("exitStayBg")
    m.exitStayLabel = m.top.findNode("exitStayLabel")
    m.exitExitBg = m.top.findNode("exitExitBg")
    m.exitExitLabel = m.top.findNode("exitExitLabel")
    m.homeScreen = invalid
    m.stubScreen = invalid
    m.baseLibrary = invalid
    m.baseMusic = invalid
    m.baseUtility = invalid
    m.screenStack = []
    m.baseKind = "home"
    m.activeNode = invalid
    m.focusTarget = ""
    m.currentDest = { dest: "Home", id: "", mediaType: "" }
    m.onStub = false
    m.profileStubOpen = false
    m.profileReturnOnStub = false
    m.profileReturnLabel = ""
    m.exitOpen = false
    m.exitChoice = "stay"
    m.shellEpoch = 0
    m.railHidden = false
    resetShellState()

    m.settingsRetryTimer = CreateObject("roSGNode", "Timer")
    m.settingsRetryTimer.repeat = false
    m.settingsRetryTimer.observeField("fire", "onSettingsRetryTimer")
    m.top.appendChild(m.settingsRetryTimer)

    m.weatherTimer = CreateObject("roSGNode", "Timer")
    m.weatherTimer.duration = 900
    m.weatherTimer.repeat = true
    m.weatherTimer.observeField("fire", "onWeatherTimer")
    m.top.appendChild(m.weatherTimer)

    m.sidebar.observeField("selectedDestination", "onDestinationSelected")
    m.sidebar.observeField("railToggled", "onRailToggled")
    m.pairingScreen.observeField("paired", "onPairingCompleted")

    if isPaired()
        showShell()
    else
        showPairing()
    end if
end sub

function isPaired() as boolean
    sec = CreateObject("roRegistrySection", "soulsync")
    token = sec.read("device_token")
    return token <> invalid and token <> ""
end function

' ------------------------------------------------------------ shell state

' Every profile-scoped shell value at its fresh-profile
' default (Android's: green-accent defaults aside, the
' sidebar starts with "SoulSync", no order, no badges).
sub resetShellState()
    m.shellSettings = hmDefaultSettings()
    m.theme = thDefaultTheme()
    if m.background <> invalid then m.background.color = m.theme.bg
    m.serverPrefs = { name: "", sidebar_order: [], sidebar_hidden: [] }
    m.libraries = []
    m.isAdmin = false
    m.isGuest = false
    m.watchingCount = 0
    m.notifyCount = 0
    m.profileName = ""
    m.profileId = ""
    m.baseUrl = ""
    m.avatarUrl = ""
    m.serverName = "SoulSync"
    m.weather = invalid
    m.weatherLabel = ""
    m.settingsAttempt = 0
    m.profilesTried = false
end sub

sub showPairing()
    m.weatherTimer.control = "stop"
    m.sidebar.visible = false
    m.pairingScreen.visible = true
    m.pairingScreen.setFocus(true)
    m.focusTarget = "pairing"
end sub

sub onPairingCompleted()
    if m.pairingScreen.paired = true then showShell()
end sub

sub showShell()
    m.pairingScreen.visible = false
    m.sidebar.visible = true
    ensureHome()
    if m.homeScreen <> invalid
        m.homeScreen.visible = true
        m.activeNode = m.homeScreen
        m.baseKind = "home"
        m.homeScreen.callFunc("startHome")
    end if
    refreshShellState()
    applySidebarModel()
    m.weatherTimer.control = "start"
    focusContent()
end sub

' The profile-switch epoch reset for the shell: the
' profile sheet's switch flow calls this after the new
' profile is picked (alongside HomeScreen.reloadHome) —
' the shell lands back on Home and re-derives every
' profile-scoped value. Two things are NOT discarded:
' fetches still in flight from the old profile are cut
' off by the epoch bump (their outcomes are dropped),
' and the sidebar's remembered state — settings (the
' order / hidden inside it), the server prefs, the badge
' counts, the server name — keeps its last values until
' the new profile's fetches land, as Android's
' composition-level state does. (Revocation is the full
' clear: onHomeRevoked's resetShellState.)
function refreshShell() as boolean
    m.shellEpoch = m.shellEpoch + 1
    keepSettings = m.shellSettings
    keepPrefs = m.serverPrefs
    keepWatching = m.watchingCount
    keepNotify = m.notifyCount
    keepServerName = m.serverName
    resetShellState()
    m.shellSettings = keepSettings
    m.serverPrefs = keepPrefs
    m.watchingCount = keepWatching
    m.notifyCount = keepNotify
    m.serverName = keepServerName
    m.currentDest = { dest: "Home", id: "", mediaType: "" }
    m.onStub = false
    m.profileStubOpen = false
    clearStack()
    if m.baseLibrary <> invalid
        m.contentRoot.removeChild(m.baseLibrary)
        m.baseLibrary = invalid
    end if
    if m.baseMusic <> invalid
        m.contentRoot.removeChild(m.baseMusic)
        m.baseMusic = invalid
    end if
    if m.baseListening <> invalid
        m.contentRoot.removeChild(m.baseListening)
        m.baseListening = invalid
    end if
    if m.baseUtility <> invalid
        m.contentRoot.removeChild(m.baseUtility)
        m.baseUtility = invalid
    end if
    m.baseKind = "home"
    if m.stubScreen <> invalid then m.stubScreen.visible = false
    if m.homeScreen <> invalid
        m.homeScreen.visible = true
        m.activeNode = m.homeScreen
    end if
    applyShellTheme()
    refreshShellState()
    applySidebarModel()
    return true
end function

' PlayerShell's applyAccent / applyCanvas, shell side: a
' settings landing (or a profile switch's kept settings)
' re-derives the theme and re-renders the shell's own
' surfaces from it — the scene background and the stub
' (the sidebar re-derives from the modelData handed to
' it right after; the exit dialog reads m.theme when it
' styles itself).
sub applyShellTheme()
    m.theme = thThemeFor(m.shellSettings)
    if m.background <> invalid then m.background.color = m.theme.bg
    if m.stubScreen <> invalid then m.stubScreen.themeData = m.theme
    if m.baseLibrary <> invalid then m.baseLibrary.themeData = m.theme
    if m.baseListening <> invalid then m.baseListening.themeData = m.theme
    if m.baseUtility <> invalid then m.baseUtility.themeData = m.theme
    for each entry in m.screenStack
        entry.node.themeData = m.theme
    end for
end sub

' ------------------------------------------------------------ shell fetches

' PlayerShell's launch effects, as ApiTask calls: settings
' (retried on the shell's backoff), presence, the
' notifications feed, the downloads meta, the active
' device profile, and the sidebar weather.
sub refreshShellState()
    record = vaultLoad()
    if record = invalid then return
    m.profileName = record.profile_name
    m.profileId = record.profile_id
    m.baseUrl = record.last_working_base_url
    while right(m.baseUrl, 1) = "/"
        m.baseUrl = left(m.baseUrl, len(m.baseUrl) - 1)
    end while
    m.settingsAttempt = 0
    m.profilesTried = false
    fireShellApi("sbSettings", "/api/player/settings")
    fireShellApi("sbPresence", "/api/player/presence")
    fireShellApi("sbNotify", "/api/player/notifications?limit=50")
    fireShellApi("sbDownloads", "/api/player/downloads")
    fireShellApi("sbMe", "/api/devices/me")
    fireShellApi("sbWeather", "/api/weather")
end sub

sub fireShellApi(tag as string, path as string)
    task = CreateObject("roSGNode", "ApiTask")
    if task = invalid
        onShellApiResult(tag, "unreachable", invalid, m.shellEpoch)
        return
    end if
    m.top.appendChild(task)
    task.observeField("outcome", "onShellApiOutcomeField")
    task.tag = tag
    task.epoch = m.shellEpoch
    task.operation = "get"
    task.path = path
    task.body = ""
    task.control = "RUN"
end sub

sub onShellApiOutcomeField(event as object)
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid then return
    tag = task.tag
    outcome = task.outcome
    data = task.data
    epoch = task.epoch
    m.top.removeChild(task)
    onShellApiResult(tag, outcome, data, epoch)
end sub

sub onShellApiResult(tag as string, outcome as string, data as dynamic, epoch as integer)
    ' An outcome from a superseded epoch (a profile switch
    ' or a revocation landed while the call was in flight)
    ' is dropped whole — Android's effects are cancelled
    ' and restarted on the same events.
    if epoch <> m.shellEpoch then return
    if tag = "sbSettings"
        if outcome = "success"
            m.shellSettings = hmParseSettings(data)
            applyShellTheme()
            m.serverPrefs = sbParseServerPrefs(data)
            if m.serverPrefs.name <> "" then m.serverName = m.serverPrefs.name
            m.settingsAttempt = 0
            applySidebarModel()
        else if outcome <> "unauthorized" and m.settingsAttempt < 4
            ' A busy server can time the settings fetch out
            ' at launch; the shell tries again, backing off
            ' (0, 3 s, 8 s, 20 s, 45 s — the first attempt
            ' already happened). A revocation ends the loop;
            ' unpairing itself is Home's catalog path's call.
            delays = [3, 8, 20, 45]
            m.settingsRetryTimer.duration = delays[m.settingsAttempt]
            m.settingsAttempt = m.settingsAttempt + 1
            m.settingsRetryTimer.control = "start"
        end if
        return
    end if
    if tag = "sbPresence"
        if outcome = "success"
            count = sbParsePresenceCount(data)
            if count <> invalid
                m.watchingCount = count
                applySidebarModel()
            end if
        end if
        return
    end if
    if tag = "sbNotify"
        if outcome = "success"
            unread = sbParseNotifyUnread(data)
            if unread <> invalid
                m.notifyCount = unread
                applySidebarModel()
            end if
        end if
        return
    end if
    if tag = "sbDownloads"
        if outcome = "success"
            admin = sbParseDownloadsAdmin(data)
            if admin <> invalid
                m.isAdmin = admin.isAdmin
                applySidebarModel()
            end if
        end if
        return
    end if
    if tag = "sbMe"
        prof = invalid
        if outcome = "success" then prof = sbParseActiveProfile(data)
        if prof <> invalid and prof.avatarUrl <> ""
            m.isGuest = prof.guest
            applyAvatar(prof.avatarUrl)
            applySidebarModel()
        else if not m.profilesTried
            ' The avatar falls back to the device profiles
            ' list whenever the active profile doesn't carry
            ' one itself — no profile object at all, or a
            ' profile whose avatar_url is null
            ' (activeProf?.avatarUrl ?: the list's match, in
            ' PlayerShell); guest still reads from the
            ' profile object when there is one.
            if prof <> invalid then m.isGuest = prof.guest
            m.profilesTried = true
            fireShellApi("sbProfiles", "/api/devices/me/profiles")
        else
            ' The list was already tried this cycle: the
            ' generated avatar is the end of the chain.
            if prof <> invalid then m.isGuest = prof.guest
            applyAvatar("")
            applySidebarModel()
        end if
        return
    end if
    if tag = "sbProfiles"
        av = ""
        if outcome = "success" then av = sbParseProfileListAvatar(data, m.profileId)
        applyAvatar(av)
        applySidebarModel()
        return
    end if
    if tag = "sbWeather"
        if outcome = "success"
            w = sbParseWeather(data)
            if w <> invalid
                m.weather = w
                m.weatherLabel = sbWeatherLabel(w, CreateObject("roDateTime").AsSeconds())
                applySidebarModel()
            end if
        end if
        return
    end if
end sub

' PlayerShell's avatar resolution: the profile's own
' avatar_url resolved against the server, else the
' server's generated avatar for the profile
' (PlayerArtwork.profileAvatar).
sub applyAvatar(rawUrl as string)
    if rawUrl <> ""
        m.avatarUrl = hmResolveArtwork(m.baseUrl, rawUrl)
    else if m.profileId <> ""
        m.avatarUrl = m.baseUrl + "/api/profiles/" + m.profileId + "/avatar"
    end if
end sub

sub onSettingsRetryTimer()
    fireShellApi("sbSettings", "/api/player/settings")
end sub

sub onWeatherTimer()
    ' SidebarSkyUpdater's loop: the weather (and with it
    ' the holiday on the label) stays fresh while the
    ' player is open; the label is recomputed on each
    ' landing, since the location's date rolls over too.
    if m.weather <> invalid
        m.weatherLabel = sbWeatherLabel(m.weather, CreateObject("roDateTime").AsSeconds())
        applySidebarModel()
    end if
    fireShellApi("sbWeather", "/api/weather")
end sub

' ------------------------------------------------------------ sidebar model

sub applySidebarModel()
    m.sidebar.modelData = {
        settings: m.shellSettings,
        theme: m.theme,
        serverPrefs: m.serverPrefs,
        libraries: m.libraries,
        isAdmin: m.isAdmin,
        isGuest: m.isGuest,
        watchingCount: m.watchingCount,
        notifyCount: m.notifyCount,
        profileName: m.profileName,
        avatarUrl: m.avatarUrl,
        serverName: m.serverName,
        weatherLabel: m.weatherLabel,
        railHidden: m.railHidden,
        current: m.currentDest
    }
end sub

sub onOwnPageLibraries()
    if m.homeScreen = invalid then return
    m.libraries = m.homeScreen.ownPageLibraries
    applySidebarModel()
end sub

' ------------------------------------------------------------ screens

sub ensureHome()
    if m.homeScreen <> invalid then return
    home = CreateObject("roSGNode", "HomeScreen")
    if home = invalid then return
    m.contentRoot.appendChild(home)
    home.observeField("deviceRevoked", "onHomeRevoked")
    home.observeField("navigateRequest", "onNavigateEvent")
    home.observeField("playRequest", "onPlayEvent")
    home.observeField("ownPageLibraries", "onOwnPageLibraries")
    m.homeScreen = home
end sub

sub ensureStub()
    if m.stubScreen <> invalid then return
    stub = CreateObject("roSGNode", "StubScreen")
    if stub = invalid then return
    stub.visible = false
    stub.themeData = m.theme
    m.contentRoot.appendChild(stub)
    m.stubScreen = stub
end sub

' The one visible content screen at a time: the base
' screen or the stack's top. Screens underneath stay alive
' (hidden), which is what makes Back land with focus
' restored.
sub activateNode(node as object)
    if m.activeNode <> invalid and m.activeNode <> node then m.activeNode.visible = false
    if node <> invalid then node.visible = true
    m.activeNode = node
end sub

function activeScreenNode() as object
    if m.screenStack.Count() > 0 then return m.screenStack[m.screenStack.Count() - 1].node
    if m.baseKind = "library" and m.baseLibrary <> invalid then return m.baseLibrary
    if m.baseKind = "music" and m.baseMusic <> invalid then return m.baseMusic
    if m.baseKind = "listening" and m.baseListening <> invalid then return m.baseListening
    if m.baseKind = "utility" and m.baseUtility <> invalid then return m.baseUtility
    if m.baseKind = "stub" and m.stubScreen <> invalid then return m.stubScreen
    return m.homeScreen
end function

sub clearStack()
    while m.screenStack.Count() > 0
        entry = m.screenStack.Pop()
        m.contentRoot.removeChild(entry.node)
    end while
end sub

sub pushScreen(node as object, kind as string)
    m.screenStack.Push({ node: node, kind: kind })
    activateNode(node)
end sub

sub popScreen()
    if m.screenStack.Count() = 0 then return
    entry = m.screenStack.Pop()
    entry.node.visible = false
    m.contentRoot.removeChild(entry.node)
    activateNode(activeScreenNode())
    focusContent()
end sub

sub showHomeScreen()
    ensureHome()
    clearStack()
    if m.baseLibrary <> invalid then m.baseLibrary.visible = false
    if m.baseMusic <> invalid then m.baseMusic.visible = false
    if m.baseListening <> invalid then m.baseListening.visible = false
    if m.baseUtility <> invalid then m.baseUtility.visible = false
    if m.stubScreen <> invalid then m.stubScreen.visible = false
    m.baseKind = "home"
    m.onStub = false
    m.profileStubOpen = false
    if m.homeScreen <> invalid
        activateNode(m.homeScreen)
        m.homeScreen.callFunc("startHome")
    end if
end sub

sub showStub(label as string)
    ensureStub()
    if m.stubScreen = invalid
        showHomeScreen()
        return
    end if
    clearStack()
    if m.baseLibrary <> invalid then m.baseLibrary.visible = false
    if m.baseMusic <> invalid then m.baseMusic.visible = false
    if m.baseListening <> invalid then m.baseListening.visible = false
    if m.baseUtility <> invalid then m.baseUtility.visible = false
    if m.homeScreen <> invalid then m.homeScreen.visible = false
    m.baseKind = "stub"
    m.stubScreen.labelText = label
    activateNode(m.stubScreen)
    m.onStub = true
    m.profileStubOpen = false
end sub

' The LibraryScreen base for Movies / TV Shows / a
' per-library page (clearToRoot, like every sidebar
' selection). One instance is reused; startLibrary
' reloads it for the new page.
sub showLibraryBase(kind as string, libraryId as integer, title as string)
    if m.baseLibrary = invalid
        lib = CreateObject("roSGNode", "LibraryScreen")
        if lib = invalid
            showHomeScreen()
            return
        end if
        lib.visible = false
        m.contentRoot.appendChild(lib)
        lib.observeField("deviceRevoked", "onScreenRevoked")
        lib.observeField("navigateRequest", "onNavigateEvent")
        m.baseLibrary = lib
    end if
    clearStack()
    if m.stubScreen <> invalid then m.stubScreen.visible = false
    if m.baseMusic <> invalid then m.baseMusic.visible = false
    if m.baseListening <> invalid then m.baseListening.visible = false
    if m.baseUtility <> invalid then m.baseUtility.visible = false
    if m.homeScreen <> invalid then m.homeScreen.visible = false
    m.baseKind = "library"
    m.onStub = false
    m.profileStubOpen = false
    m.baseLibrary.kind = kind
    m.baseLibrary.libraryId = libraryId
    m.baseLibrary.pageTitle = title
    m.baseLibrary.themeData = m.theme
    activateNode(m.baseLibrary)
    m.baseLibrary.callFunc("startLibrary")
end sub

' The MusicScreen base for the Music and Playlists
' sidebar destinations (clearToRoot, like every sidebar
' selection). One instance is reused; startMusic reloads
' it — Android routes both destinations to MusicScreen,
' Playlists with startOnPlaylists set.
sub showMusicBase(startOnPlaylists as boolean)
    if m.baseMusic = invalid
        mus = CreateObject("roSGNode", "MusicScreen")
        if mus = invalid
            showHomeScreen()
            return
        end if
        mus.visible = false
        m.contentRoot.appendChild(mus)
        mus.observeField("deviceRevoked", "onScreenRevoked")
        mus.observeField("navigateRequest", "onNavigateEvent")
        mus.observeField("playRequest", "onPlayEvent")
        m.baseMusic = mus
    end if
    clearStack()
    if m.stubScreen <> invalid then m.stubScreen.visible = false
    if m.baseLibrary <> invalid then m.baseLibrary.visible = false
    if m.baseListening <> invalid then m.baseListening.visible = false
    if m.baseUtility <> invalid then m.baseUtility.visible = false
    if m.homeScreen <> invalid then m.homeScreen.visible = false
    m.baseKind = "music"
    m.onStub = false
    m.profileStubOpen = false
    m.baseMusic.startOnPlaylists = startOnPlaylists
    m.baseMusic.themeData = m.theme
    activateNode(m.baseMusic)
    m.baseMusic.callFunc("startMusic")
end sub

' The ListeningScreen base for the YouTube, Podcasts and
' Audiobooks sidebar destinations (clearToRoot, like
' every sidebar selection). One instance is reused across
' the three kinds; startListening reloads it for the kind
' asked for — Android routes the three destinations to
' YouTubeScreen / PodcastsScreen / AudiobooksScreen.
sub showListeningBase(kind as string)
    if m.baseListening = invalid
        lst = CreateObject("roSGNode", "ListeningScreen")
        if lst = invalid
            showHomeScreen()
            return
        end if
        lst.visible = false
        m.contentRoot.appendChild(lst)
        lst.observeField("deviceRevoked", "onScreenRevoked")
        lst.observeField("navigateRequest", "onNavigateEvent")
        lst.observeField("playRequest", "onPlayEvent")
        m.baseListening = lst
    end if
    clearStack()
    if m.stubScreen <> invalid then m.stubScreen.visible = false
    if m.baseLibrary <> invalid then m.baseLibrary.visible = false
    if m.baseMusic <> invalid then m.baseMusic.visible = false
    if m.baseUtility <> invalid then m.baseUtility.visible = false
    if m.homeScreen <> invalid then m.homeScreen.visible = false
    m.baseKind = "listening"
    m.onStub = false
    m.profileStubOpen = false
    m.baseListening.kind = kind
    m.baseListening.guestFlag = m.isGuest
    m.baseListening.themeData = m.theme
    activateNode(m.baseListening)
    m.baseListening.callFunc("startListening")
end sub

' The UtilityScreen base for the Guide, Calendar,
' Watchlist, Watching Now, Notifications and Your
' Ratings sidebar destinations (clearToRoot, like every
' sidebar selection). One instance is reused across the
' six modes; startUtility reloads it for the mode asked
' for — Android routes the six destinations to their
' own screens, all served by this one component.
sub showUtilityBase(mode as string)
    if m.baseUtility = invalid
        utl = CreateObject("roSGNode", "UtilityScreen")
        if utl = invalid
            showHomeScreen()
            return
        end if
        utl.visible = false
        m.contentRoot.appendChild(utl)
        utl.observeField("deviceRevoked", "onScreenRevoked")
        utl.observeField("navigateRequest", "onNavigateEvent")
        utl.observeField("playRequest", "onPlayEvent")
        m.baseUtility = utl
    end if
    clearStack()
    if m.stubScreen <> invalid then m.stubScreen.visible = false
    if m.baseLibrary <> invalid then m.baseLibrary.visible = false
    if m.baseMusic <> invalid then m.baseMusic.visible = false
    if m.baseListening <> invalid then m.baseListening.visible = false
    if m.homeScreen <> invalid then m.homeScreen.visible = false
    m.baseKind = "utility"
    m.onStub = false
    m.profileStubOpen = false
    m.baseUtility.mode = mode
    m.baseUtility.guestFlag = m.isGuest
    m.baseUtility.themeData = m.theme
    activateNode(m.baseUtility)
    m.baseUtility.callFunc("startUtility")
end sub

' A MusicDetailScreen pushed over the current screen
' (artist / album / playlist / discover playlist), with
' the navigation seeds the source screen supplied.
sub pushMusicDetail(kind as string, req as object)
    det = CreateObject("roSGNode", "MusicDetailScreen")
    if det = invalid then return
    det.visible = false
    det.kind = kind
    if req.DoesExist("id") then det.itemId = req.id
    if req.DoesExist("seedTitle") then det.seedTitle = req.seedTitle
    if req.DoesExist("seedArtist") then det.seedArtist = req.seedArtist
    if req.DoesExist("seedArt") then det.seedArt = req.seedArt
    if req.DoesExist("highlightTrackId") then det.highlightTrackId = req.highlightTrackId
    det.themeData = m.theme
    m.contentRoot.appendChild(det)
    det.observeField("deviceRevoked", "onScreenRevoked")
    det.observeField("navigateRequest", "onNavigateEvent")
    det.observeField("playRequest", "onPlayEvent")
    pushScreen(det, "musicdetail")
    det.callFunc("startDetail")
    focusContent()
end sub

' A ListeningDetailScreen pushed over the current screen
' (a YouTube channel, a podcast show, an audiobook). The
' hub screens hand over the whole seed (subData /
' bookData); Home's cards carry only the id, and the
' screen resolves the seed itself from that.
sub pushListeningDetail(kind as string, req as object)
    det = CreateObject("roSGNode", "ListeningDetailScreen")
    if det = invalid then return
    det.visible = false
    det.kind = kind
    if req.DoesExist("id") then det.itemId = req.id
    if kind = "ytchannel"
        if req.DoesExist("id") then det.channelId = req.id
        ttl = ""
        if req.DoesExist("title") then ttl = req.title
        if ttl = "" and req.DoesExist("channelName") then ttl = req.channelName
        det.channelTitle = ttl
        if req.DoesExist("focusVideoId") then det.focusVideoId = req.focusVideoId
    else if kind = "podcast"
        if req.DoesExist("subData") then det.subData = req.subData
    else if kind = "audiobook"
        if req.DoesExist("bookData") then det.bookData = req.bookData
    end if
    det.themeData = m.theme
    det.guestFlag = m.isGuest
    m.contentRoot.appendChild(det)
    det.observeField("deviceRevoked", "onScreenRevoked")
    det.observeField("navigateRequest", "onNavigateEvent")
    det.observeField("playRequest", "onPlayEvent")
    pushScreen(det, "listeningdetail")
    det.callFunc("startDetail")
    focusContent()
end sub

' A DetailScreen pushed over the current screen.
sub pushDetail(kind as string, itemId as string, initialSeason as integer, highlightEpisodeId as integer, highlightEpisodeNumber as integer)
    det = CreateObject("roSGNode", "DetailScreen")
    if det = invalid then return
    det.visible = false
    det.kind = kind
    det.itemId = itemId
    det.initialSeason = initialSeason
    det.highlightEpisodeId = highlightEpisodeId
    det.highlightEpisodeNumber = highlightEpisodeNumber
    det.themeData = m.theme
    det.guestFlag = m.isGuest
    det.episodeBadges = m.shellSettings.show_episode_badges
    m.contentRoot.appendChild(det)
    det.observeField("deviceRevoked", "onScreenRevoked")
    det.observeField("navigateRequest", "onNavigateEvent")
    det.observeField("playRequest", "onPlayEvent")
    pushScreen(det, "detail")
    det.callFunc("startDetail")
    focusContent()
end sub

' A fresh StubScreen pushed for a destination whose
' screen is a later milestone (Person, Collection, ...).
sub pushStubScreen(label as string)
    stub = CreateObject("roSGNode", "StubScreen")
    if stub = invalid then return
    stub.visible = false
    stub.themeData = m.theme
    stub.labelText = label
    m.contentRoot.appendChild(stub)
    pushScreen(stub, "stub")
    focusContent()
end sub

' The profile placeholder borrows the stub screen the
' way Android's profile sheet borrows the page: a modal
' over the current screen. Navigation state — the current
' destination, which screen is underneath — is untouched,
' and closing it restores the page the user was on.
sub openProfileStub()
    ensureStub()
    if m.stubScreen = invalid then return
    if not m.profileStubOpen
        ' the modal borrows the stub over the ACTIVE
        ' screen (base or stack top); the base stub's own
        ' label is restored when the base is the stub
        m.profileReturnOnStub = (m.baseKind = "stub" and m.screenStack.Count() = 0)
        m.profileReturnLabel = ""
        if m.profileReturnOnStub then m.profileReturnLabel = m.stubScreen.labelText
        m.profileStubOpen = true
    end if
    if m.activeNode <> invalid and m.activeNode <> m.stubScreen then m.activeNode.visible = false
    m.stubScreen.labelText = m.profileName
    m.stubScreen.visible = true
end sub

sub closeProfileStub()
    m.profileStubOpen = false
    if m.stubScreen = invalid then return
    if m.profileReturnOnStub
        m.stubScreen.labelText = m.profileReturnLabel
        m.stubScreen.visible = true
    else
        m.stubScreen.visible = false
        if m.activeNode <> invalid then m.activeNode.visible = true
    end if
end sub

sub focusContent()
    m.sidebar.callFunc("collapseSidebar")
    if m.profileStubOpen and m.stubScreen <> invalid
        m.stubScreen.setFocus(true)
    else
        node = activeScreenNode()
        if node <> invalid then node.setFocus(true)
    end if
    m.focusTarget = "content"
end sub

sub focusSidebar()
    m.sidebar.callFunc("expandSidebar")
    m.sidebar.setFocus(true)
    m.focusTarget = "sidebar"
end sub

sub onHomeRevoked()
    if m.homeScreen = invalid then return
    if m.homeScreen.deviceRevoked <> true then return
    unpairToPairing()
end sub

' Is this node a screen the user is actually on — a base
' screen or a live stack entry? A popped screen keeps its
' field observers after removal, so a late revocation
' landing on a detached node must not unpair the device
' out from under the screen that replaced it.
function isLiveScreen(node as object) as boolean
    if node = invalid then return false
    if node = m.homeScreen or node = m.baseLibrary or node = m.baseMusic or node = m.baseListening or node = m.baseUtility or node = m.stubScreen then return true
    for each entry in m.screenStack
        if entry.node = node then return true
    end for
    return false
end function

sub onScreenRevoked(event as object)
    node = invalid
    if event <> invalid then node = event.getRoSGNode()
    if node = invalid then return
    if node.deviceRevoked <> true then return
    if not isLiveScreen(node) then return
    unpairToPairing()
end sub

sub unpairToPairing()
    ' The server revoked this device (or the vault vanished):
    ' clear the pairing record and return to pairing with a
    ' FRESH pairing screen (the old one may hold a spent code).
    ' The home-layout screen id is NOT part of the pairing
    ' record and survives (vaultClear leaves it).
    vaultClear()
    ' the epoch bump drops every shell fetch still in
    ' flight from the revoked session
    m.shellEpoch = m.shellEpoch + 1
    m.weatherTimer.control = "stop"
    clearStack()
    if m.homeScreen <> invalid
        m.contentRoot.removeChild(m.homeScreen)
        m.homeScreen = invalid
    end if
    if m.stubScreen <> invalid
        m.contentRoot.removeChild(m.stubScreen)
        m.stubScreen = invalid
    end if
    if m.baseLibrary <> invalid
        m.contentRoot.removeChild(m.baseLibrary)
        m.baseLibrary = invalid
    end if
    if m.baseMusic <> invalid
        m.contentRoot.removeChild(m.baseMusic)
        m.baseMusic = invalid
    end if
    if m.baseListening <> invalid
        m.contentRoot.removeChild(m.baseListening)
        m.baseListening = invalid
    end if
    if m.baseUtility <> invalid
        m.contentRoot.removeChild(m.baseUtility)
        m.baseUtility = invalid
    end if
    m.baseKind = "home"
    m.activeNode = invalid
    m.onStub = false
    m.profileStubOpen = false
    m.currentDest = { dest: "Home", id: "", mediaType: "" }
    resetShellState()
    m.sidebar.visible = false
    m.top.removeChild(m.pairingScreen)
    fresh = CreateObject("roSGNode", "PairingScreen")
    m.top.appendChild(fresh)
    m.pairingScreen = fresh
    m.pairingScreen.observeField("paired", "onPairingCompleted")
    showPairing()
end sub

' ------------------------------------------------------------ routing

sub onDestinationSelected()
    sel = m.sidebar.selectedDestination
    if sel = invalid or type(sel) <> "roAssociativeArray" then return
    dest = ""
    if sel.DoesExist("dest") then dest = sel.dest
    if dest = "Profile"
        ' Android opens the profile sheet: a modal over the
        ' current page, not a destination — the shell's
        ' current destination (and the sidebar's selection)
        ' stays where it was, and Back from it returns to
        ' the page the user was on.
        ' TODO(milestone: profile sheet): the real sheet.
        openProfileStub()
        focusContent()
        return
    end if
    if dest = "Home"
        m.currentDest = { dest: "Home", id: "", mediaType: "" }
        showHomeScreen()
    else if dest = "Movies"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showLibraryBase("movie", 0, "Movies")
    else if dest = "Tv"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showLibraryBase("show", 0, "TV Shows")
    else if dest = "Music"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showMusicBase(false)
    else if dest = "Playlists"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showMusicBase(true)
    else if dest = "YouTube"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showListeningBase("youtube")
    else if dest = "Podcasts"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showListeningBase("podcasts")
    else if dest = "Audiobooks"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showListeningBase("audiobooks")
    else if dest = "Guide"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showUtilityBase("guide")
    else if dest = "Calendar"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showUtilityBase("calendar")
    else if dest = "Watchlist"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showUtilityBase("watchlist")
    else if dest = "WatchingNow"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showUtilityBase("watching")
    else if dest = "Notifications"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showUtilityBase("notifications")
    else if dest = "YourRatings"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showUtilityBase("ratings")
    else if dest = "Library"
        m.currentDest = { dest: dest, id: sel.id, mediaType: sel.mediaType }
        kind = "movie"
        libId = 0
        title = "Library"
        if sel.DoesExist("label") and sel.label <> "" then title = sel.label
        for each lib in m.libraries
            if lib.idStr = sel.id
                kind = lib.kind
                libId = lib.id
                title = lib.name
            end if
        end for
        showLibraryBase(kind, libId, title)
    else if dest <> ""
        m.currentDest = { dest: dest, id: sel.id, mediaType: sel.mediaType }
        label = dest
        if sel.DoesExist("label") and sel.label <> "" then label = sel.label
        showStub(label)
    end if
    applySidebarModel()
    ' Choosing a place collapses the TV sidebar at once
    ' (PlayerShell's LaunchedEffect on the destination).
    focusContent()
end sub

sub onRailToggled()
    if m.sidebar.railToggled <> true then return
    ' The drawer's toggle hides (or pins back) the rail;
    ' focus returns to the page, as in PlayerShell's
    ' onToggleCollapse.
    m.railHidden = not m.railHidden
    applySidebarModel()
    focusContent()
end sub

' A content screen's card activation (Home, Library and
' Detail all publish the same navigateRequest shape):
' detail destinations push a DetailScreen; everything
' whose screen is a later milestone pushes a stub.
sub onNavigateEvent(event as object)
    node = invalid
    if event <> invalid then node = event.getRoSGNode()
    if node = invalid then return
    ' a popped screen's late request must not navigate:
    ' the same liveness guard as revocation
    if not isLiveScreen(node) then return
    req = node.navigateRequest
    if req = invalid or type(req) <> "roAssociativeArray" then return
    dest = ""
    if req.DoesExist("destination") then dest = req.destination
    idStr = ""
    if req.DoesExist("id") then idStr = req.id
    if dest = "MovieDetail"
        pushDetail("movie", idStr, -1, 0, 0)
    else if dest = "ShowDetail"
        season = -1
        episode = 0
        if req.DoesExist("season") then season = req.season
        if req.DoesExist("episode") then episode = req.episode
        ' the request's episode is a NUMBER within the
        ' season (the New Episodes click's shape); it rides
        ' as the highlight number, and DetailScreen converts
        ' it to an ID the way Android's ShowDetail wrapper
        ' does. pushDetail's last argument is a real ID, so
        ' it stays 0 here.
        pushDetail("show", idStr, season, 0, episode)
    else if dest = "EpisodeDetail"
        episode = 0
        if req.DoesExist("episode") then episode = req.episode
        pushDetail("show", idStr, -1, episode, 0)
    else if dest = "ArtistDetail"
        pushMusicDetail("artist", req)
    else if dest = "AlbumDetail"
        pushMusicDetail("album", req)
    else if dest = "PlaylistDetail"
        pushMusicDetail("playlist", req)
    else if dest = "DiscoverPlaylistDetail"
        pushMusicDetail("discover", req)
    else if dest = "YouTubeChannel"
        pushListeningDetail("ytchannel", req)
    else if dest = "PodcastDetail"
        pushListeningDetail("podcast", req)
    else if dest = "AudiobookDetail"
        pushListeningDetail("audiobook", req)
    else if dest = "Guide" or dest = "Calendar" or dest = "Watchlist" or dest = "WatchingNow" or dest = "Notifications" or dest = "YourRatings"
        ' a base destination named by a notification /
        ' ratings tap (NotificationRoutes): Android's
        ' navigate goes to the destination itself, so the
        ' shell switches the base rather than pushing
        modes = { Guide: "guide", Calendar: "calendar", Watchlist: "watchlist", WatchingNow: "watching", Notifications: "notifications", YourRatings: "ratings" }
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showUtilityBase(modes[dest])
        applySidebarModel()
        focusContent()
    else if dest = "Home"
        m.currentDest = { dest: "Home", id: "", mediaType: "" }
        showHomeScreen()
        applySidebarModel()
        focusContent()
    else if dest = "Movies"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showLibraryBase("movie", 0, "Movies")
        applySidebarModel()
        focusContent()
    else if dest = "Tv"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showLibraryBase("show", 0, "TV Shows")
        applySidebarModel()
        focusContent()
    else if dest = "Music"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showMusicBase(false)
        applySidebarModel()
        focusContent()
    else if dest = "Playlists"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showMusicBase(true)
        applySidebarModel()
        focusContent()
    else if dest = "YouTube"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showListeningBase("youtube")
        applySidebarModel()
        focusContent()
    else if dest = "Podcasts"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showListeningBase("podcasts")
        applySidebarModel()
        focusContent()
    else if dest = "Audiobooks"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showListeningBase("audiobooks")
        applySidebarModel()
        focusContent()
    else if dest <> ""
        pushStubScreen(dest)
    end if
end sub

sub onPlayEvent(event as object)
    node = invalid
    if event <> invalid then node = event.getRoSGNode()
    if node = invalid then return
    ' a popped screen's late request must not play:
    ' the same liveness guard as revocation
    if not isLiveScreen(node) then return
    req = node.playRequest
    if req = invalid then return
    ' TODO(milestone: player): hand the play request to the
    ' playback coordinator (stream URLs are token-bearing
    ' per the player milestone's server spec). The payload
    ' is Android's ActivePlayable, startIntent included.
    intent = ""
    if req.DoesExist("startIntent") then intent = req.startIntent
    queueLen = 0
    if req.DoesExist("queue") and type(req.queue) = "roArray" then queueLen = req.queue.Count()
    print "SoulSync: play "; req.itemType; " "; req.itemId; " intent="; intent; " resumeMs="; req.resumeMs; " queue="; queueLen; " url="; req.streamUrl
end sub

sub handleDeepLink(args as dynamic)
    ' A pairing link delivered with the launch — the Roku
    ' analogue of Android MainActivity.takeLink, which takes a
    ' soulsync://pair ACTION_VIEW intent. The link rides the
    ' standard deep-link slot (contentId) or a "pair" launch
    ' parameter (an ECP launch can carry either).
    raw = ""
    if type(args) = "roAssociativeArray"
        if args.DoesExist("pair") and (type(args.pair) = "String" or type(args.pair) = "roString")
            raw = args.pair
        end if
        if raw = "" and args.DoesExist("contentId") and (type(args.contentId) = "String" or type(args.contentId) = "roString")
            raw = args.contentId
        end if
    end if
    if raw <> "" and plIsPairingLink(raw)
        if isPaired()
            ' Already paired: Android decides (PairingLinkDecision)
            ' and asks — open the player / pair again for the same
            ' server, switch / cancel for another
            ' (PairingLinkPromptDialog); a link that doesn't parse
            ' gets the problem dialog.
            ' DIVERGENCE: this shell has no prompt dialog yet, so
            ' the decision is computed and logged but not acted
            ' on; the current pairing stays, which is the
            ' dialog's dismiss outcome. Nothing is paired over.
            ' TODO(milestone: shell prompts): surface the prompt.
            parsed = plParse(raw)
            if not parsed.ok
                print "SoulSync: pairing link problem: "; parsed.message
            else
                record = vaultLoad()
                pairedFp = ""
                if record <> invalid then pairedFp = record.lookup_id
                print "SoulSync: pairing link decision "; plDecide(parsed.fingerprint, pairedFp); " (shell prompt not built; keeping current pairing)"
            end if
            return
        end if
        ' Not paired (SoulSyncRoot's linkToPair path): the pairing
        ' screen parses the link and takes it from there.
        m.pairingScreen.callFunc("applyPairingLink", raw)
        return
    end if
    ' TODO(milestone: deeplink): route contentId/mediaType like the Android
    ' TV app's deep-link scroll-to handling.
    print "SoulSync: deep link "; args
end sub

' ------------------------------------------------------------ exit confirm

' TvCinemaExitConfirmDialog: Back on the TV sidebar asks
' "Exit SoulSync?" before the app closes — Stay (focused
' first) returns focus to the sidebar, Exit App ends the
' channel (main.brs observes exitApp), and Back dismisses
' to Stay, as the dialog's onDismissRequest = onStay.
sub showExitConfirm()
    m.exitOpen = true
    m.exitChoice = "stay"
    styleExitButtons()
    m.exitGroup.visible = true
    m.exitGroup.setFocus(true)
end sub

sub hideExitConfirm()
    m.exitOpen = false
    m.exitGroup.visible = false
end sub

sub styleExitButtons()
    ' TvCinemaExitConfirmDialog's colors: the focused Stay
    ' label is SoulSyncColors.Ink (the canvas' ink), the
    ' Exit button is the Danger token at 0x28 alpha until
    ' focused fills it; the rest is the dialog's fixed
    ' white / panel literals, as on Android.
    if m.exitChoice = "stay"
        m.exitStayBg.color = "0xFFFFFFFF"
        m.exitStayLabel.color = m.theme.ink
        m.exitExitBg.color = thAlpha(m.theme.danger, "28")
        m.exitExitLabel.color = "0xFFFFFFFF"
    else
        m.exitStayBg.color = "0xFFFFFF24"
        m.exitStayLabel.color = "0xFFFFFFFF"
        m.exitExitBg.color = m.theme.danger
        m.exitExitLabel.color = "0xFFFFFFFF"
    end if
end sub

function onExitKey(key as string) as boolean
    if key = "left" or key = "right"
        if m.exitChoice = "stay" then m.exitChoice = "exit" else m.exitChoice = "stay"
        styleExitButtons()
        return true
    end if
    if key = "OK"
        if m.exitChoice = "exit"
            hideExitConfirm()
            m.top.exitApp = true
        else
            hideExitConfirm()
            focusSidebar()
        end if
        return true
    end if
    if key = "back"
        hideExitConfirm()
        focusSidebar()
        return true
    end if
    ' the dialog is modal: nothing else reaches the page
    return true
end function

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if m.focusTarget = "pairing" then return false
    if m.exitOpen then return onExitKey(key)
    ' Focus shuttle between the sidebar and the page: the
    ' page returns left-at-row-start unhandled, the sidebar
    ' returns right unhandled, and the scene moves focus
    ' across — expanding the drawer on the way in, collapsing
    ' it on the way out, as Android TV's rail does.
    if key = "left" and m.focusTarget = "content"
        focusSidebar()
        return true
    end if
    if key = "right" and m.focusTarget = "sidebar"
        focusContent()
        return true
    end if
    if key = "back"
        if m.profileStubOpen
            ' Back dismisses the profile placeholder like
            ' Android's modal sheet: back to the page
            ' underneath, the current destination untouched,
            ' focus back where it was.
            wasSidebar = m.focusTarget = "sidebar"
            closeProfileStub()
            if wasSidebar then focusSidebar() else focusContent()
            return true
        end if
        if m.focusTarget = "sidebar"
            ' Pressing Back while on the TV sidebar prompts
            ' to verify exiting the app (PlayerShell's
            ' BackHandler, the sidebarHasFocus branch).
            showExitConfirm()
            return true
        end if
        if m.focusTarget = "content"
            if m.screenStack.Count() > 0
                ' Back pops the stack to the screen
                ' underneath (kept alive, focus intact).
                popScreen()
                return true
            end if
            if m.baseKind <> "home"
                ' Back pops the base to Home, as the Android
                ' back stack pops to the root destination.
                m.currentDest = { dest: "Home", id: "", mediaType: "" }
                showHomeScreen()
                applySidebarModel()
                focusContent()
                return true
            end if
            ' Home's Back opens the sidebar the way Left does
            ' (PlayerShell: only Home's Back opens it).
            focusSidebar()
            return true
        end if
    end if
    return false
end function
