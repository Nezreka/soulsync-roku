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
    m.sheetGroup = m.top.findNode("profileSheet")
    m.sheetPanel = m.top.findNode("sheetPanel")
    m.sheetRows = m.top.findNode("sheetRows")
    m.gateGroup = m.top.findNode("profileGate")
    m.gateBg = m.top.findNode("gateBg")
    m.gateRows = m.top.findNode("gateRows")
    m.credGroup = m.top.findNode("credOverlay")
    m.credPanel = m.top.findNode("credPanel")
    m.credHeading = m.top.findNode("credHeading")
    m.credErrorLabel = m.top.findNode("credError")
    m.credKeyboard = m.top.findNode("credKeyboard")
    m.credBox = msTextBox(m.credKeyboard)
    if m.credBox <> invalid then m.credBox.secureMode = true
    m.credSubmitBtn = m.top.findNode("credSubmitBtn")
    m.credSubmitBg = m.top.findNode("credSubmitBg")
    m.credSubmitLabel = m.top.findNode("credSubmitLabel")
    m.credCancelBtn = m.top.findNode("credCancelBtn")
    m.credCancelBg = m.top.findNode("credCancelBg")
    m.credCancelLabel = m.top.findNode("credCancelLabel")
    m.credSubmitBtn.observeField("focusedChild", "onCredFocusChanged")
    m.credCancelBtn.observeField("focusedChild", "onCredFocusChanged")
    m.homeScreen = invalid
    m.stubScreen = invalid
    m.baseLibrary = invalid
    m.baseMusic = invalid
    m.baseUtility = invalid
    m.baseDownloads = invalid
    m.baseSettings = invalid
    m.baseVideoPlaylists = invalid
    ' PartyStartPoints (WatchPartyText.kt): this
    ' device's remembered start point per party, held by
    ' the shell the way Android's object holds it
    m.partyStartPoints = {}
    m.screenStack = []
    m.playerScreen = invalid
    m.baseKind = "home"
    m.activeNode = invalid
    m.focusTarget = ""
    m.currentDest = { dest: "Home", id: "", mediaType: "" }
    m.onStub = false
    m.exitOpen = false
    m.exitChoice = "stay"
    ' profile sheet + gate state (docs/pages/profiles.md)
    m.sheetOpen = false
    m.sheetProfiles = []
    m.sheetLoaded = false
    m.sheetError = ""
    m.sheetBusy = false
    m.sheetStops = []
    m.sheetIdx = 0
    m.sheetFocusRect = invalid
    m.sheetCredFor = invalid
    m.sheetPin = ""
    m.sheetServerName = ""
    m.sheetLookupId = ""
    m.gateOpen = false
    m.gatePicked = false
    m.gateMode = "loading"
    m.gateProfiles = []
    m.gateStops = []
    m.gateIdx = 0
    m.gateFocusRect = invalid
    m.gateError = ""
    m.gateRetries = 0
    m.gateTarget = invalid
    m.gatePin = ""
    m.switchBusy = false
    m.switchContext = ""
    m.switchProfile = invalid
    m.pfTasks = {}
    m.credOpen = false
    m.credContext = ""
    m.credProfile = invalid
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

    m.gateRetryTimer = CreateObject("roSGNode", "Timer")
    m.gateRetryTimer.duration = 1.2
    m.gateRetryTimer.repeat = false
    m.gateRetryTimer.observeField("fire", "onGateRetryTimer")
    m.top.appendChild(m.gateRetryTimer)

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
    ' The "Who's watching?" gate (ProfileGate.shouldShow):
    ' until a profile is picked this launch, a paired
    ' device whose auto-sign-in pick is not the paired
    ' profile stands at the gate instead of the shell.
    record = vaultLoad()
    if record <> invalid
        autoId = dpAutoSignInProfile(record.lookup_id)
        if pfGateShouldShow(m.gatePicked, autoId, record.profile_id)
            beginGate(record)
            return
        end if
    end if
    proceedShell()
end sub

sub proceedShell()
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
    if m.baseDownloads <> invalid
        m.contentRoot.removeChild(m.baseDownloads)
        m.baseDownloads = invalid
    end if
    if m.baseSettings <> invalid
        m.contentRoot.removeChild(m.baseSettings)
        m.baseSettings = invalid
    end if
    if m.baseSearch <> invalid
        m.contentRoot.removeChild(m.baseSearch)
        m.baseSearch = invalid
    end if
    if m.baseVideoPlaylists <> invalid
        m.contentRoot.removeChild(m.baseVideoPlaylists)
        m.baseVideoPlaylists = invalid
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
    if m.baseDownloads <> invalid then m.baseDownloads.themeData = m.theme
    if m.baseSettings <> invalid then m.baseSettings.themeData = m.theme
    if m.baseSearch <> invalid then m.baseSearch.themeData = m.theme
    if m.baseVideoPlaylists <> invalid then m.baseVideoPlaylists.themeData = m.theme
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
    rkPublishArtAccess(m.baseUrl, record.device_token)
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
                if m.homeScreen <> invalid then m.homeScreen.notifyCount = unread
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
    msPlaceScreen(home)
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
    msPlaceScreen(stub)
    m.contentRoot.appendChild(stub)
    m.stubScreen = stub
end sub

' The one visible content screen at a time: the base
' screen or the stack's top. Screens underneath stay alive
' (hidden), which is what makes Back land with focus
' restored.
sub activateNode(node as object)
    if m.activeNode <> invalid and not m.activeNode.isSameNode(node) then m.activeNode.visible = false
    if node <> invalid then node.visible = true
    m.activeNode = node
end sub

function activeScreenNode() as object
    if m.screenStack.Count() > 0 then return m.screenStack[m.screenStack.Count() - 1].node
    if m.baseKind = "library" and m.baseLibrary <> invalid then return m.baseLibrary
    if m.baseKind = "music" and m.baseMusic <> invalid then return m.baseMusic
    if m.baseKind = "listening" and m.baseListening <> invalid then return m.baseListening
    if m.baseKind = "utility" and m.baseUtility <> invalid then return m.baseUtility
    if m.baseKind = "downloads" and m.baseDownloads <> invalid then return m.baseDownloads
    if m.baseKind = "settings" and m.baseSettings <> invalid then return m.baseSettings
    if m.baseKind = "search" and m.baseSearch <> invalid then return m.baseSearch
    if m.baseKind = "videoplaylists" and m.baseVideoPlaylists <> invalid then return m.baseVideoPlaylists
    if m.baseKind = "stub" and m.stubScreen <> invalid then return m.stubScreen
    return m.homeScreen
end function

sub clearStack()
    while m.screenStack.Count() > 0
        entry = m.screenStack.Pop()
        m.contentRoot.removeChild(entry.node)
        if entry.kind = "player"
            m.playerScreen = invalid
            if m.sidebar <> invalid then m.sidebar.visible = true
        end if
        if entry.kind = "share" then m.shareScreen = invalid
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
    if entry.kind = "player"
        ' the player covered the rail; the page beneath
        ' gets it back
        m.playerScreen = invalid
        if m.sidebar <> invalid then m.sidebar.visible = true
    end if
    if entry.kind = "share" then m.shareScreen = invalid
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
    if m.baseDownloads <> invalid then m.baseDownloads.visible = false
    if m.baseSettings <> invalid then m.baseSettings.visible = false
    if m.baseSearch <> invalid then m.baseSearch.visible = false
    if m.baseVideoPlaylists <> invalid then m.baseVideoPlaylists.visible = false
    if m.stubScreen <> invalid then m.stubScreen.visible = false
    m.baseKind = "home"
    m.onStub = false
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
    if m.baseDownloads <> invalid then m.baseDownloads.visible = false
    if m.baseSettings <> invalid then m.baseSettings.visible = false
    if m.baseSearch <> invalid then m.baseSearch.visible = false
    if m.baseVideoPlaylists <> invalid then m.baseVideoPlaylists.visible = false
    if m.homeScreen <> invalid then m.homeScreen.visible = false
    m.baseKind = "stub"
    m.stubScreen.labelText = label
    activateNode(m.stubScreen)
    m.onStub = true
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
        msPlaceScreen(lib)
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
    if m.baseDownloads <> invalid then m.baseDownloads.visible = false
    if m.baseSettings <> invalid then m.baseSettings.visible = false
    if m.baseSearch <> invalid then m.baseSearch.visible = false
    if m.baseVideoPlaylists <> invalid then m.baseVideoPlaylists.visible = false
    if m.homeScreen <> invalid then m.homeScreen.visible = false
    m.baseKind = "library"
    m.onStub = false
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
        msPlaceScreen(mus)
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
    if m.baseDownloads <> invalid then m.baseDownloads.visible = false
    if m.baseSettings <> invalid then m.baseSettings.visible = false
    if m.baseSearch <> invalid then m.baseSearch.visible = false
    if m.baseVideoPlaylists <> invalid then m.baseVideoPlaylists.visible = false
    if m.homeScreen <> invalid then m.homeScreen.visible = false
    m.baseKind = "music"
    m.onStub = false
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
        msPlaceScreen(lst)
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
    if m.baseDownloads <> invalid then m.baseDownloads.visible = false
    if m.baseSettings <> invalid then m.baseSettings.visible = false
    if m.baseSearch <> invalid then m.baseSearch.visible = false
    if m.baseVideoPlaylists <> invalid then m.baseVideoPlaylists.visible = false
    if m.homeScreen <> invalid then m.homeScreen.visible = false
    m.baseKind = "listening"
    m.onStub = false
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
        msPlaceScreen(utl)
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
    if m.baseDownloads <> invalid then m.baseDownloads.visible = false
    if m.baseSettings <> invalid then m.baseSettings.visible = false
    if m.baseSearch <> invalid then m.baseSearch.visible = false
    if m.baseVideoPlaylists <> invalid then m.baseVideoPlaylists.visible = false
    if m.homeScreen <> invalid then m.homeScreen.visible = false
    m.baseKind = "utility"
    m.onStub = false
    m.baseUtility.mode = mode
    m.baseUtility.guestFlag = m.isGuest
    m.baseUtility.themeData = m.theme
    activateNode(m.baseUtility)
    m.baseUtility.callFunc("startUtility")
end sub

' The DownloadsScreen base for the Downloads and Users &
' Downloads sidebar destinations (clearToRoot, like every
' sidebar selection). One instance serves both modes;
' startDownloads reloads it for the mode asked for.
sub showDownloadsBase(mode as string)
    if m.baseDownloads = invalid
        dl = CreateObject("roSGNode", "DownloadsScreen")
        if dl = invalid
            showHomeScreen()
            return
        end if
        dl.visible = false
        msPlaceScreen(dl)
        m.contentRoot.appendChild(dl)
        dl.observeField("deviceRevoked", "onScreenRevoked")
        dl.observeField("navigateRequest", "onNavigateEvent")
        m.baseDownloads = dl
    end if
    clearStack()
    if m.stubScreen <> invalid then m.stubScreen.visible = false
    if m.baseLibrary <> invalid then m.baseLibrary.visible = false
    if m.baseMusic <> invalid then m.baseMusic.visible = false
    if m.baseListening <> invalid then m.baseListening.visible = false
    if m.baseUtility <> invalid then m.baseUtility.visible = false
    if m.baseSettings <> invalid then m.baseSettings.visible = false
    if m.baseSearch <> invalid then m.baseSearch.visible = false
    if m.baseVideoPlaylists <> invalid then m.baseVideoPlaylists.visible = false
    if m.homeScreen <> invalid then m.homeScreen.visible = false
    m.baseKind = "downloads"
    m.onStub = false
    m.baseDownloads.mode = mode
    m.baseDownloads.guestFlag = m.isGuest
    m.baseDownloads.themeData = m.theme
    activateNode(m.baseDownloads)
    m.baseDownloads.callFunc("startDownloads")
end sub

' The SettingsScreen base for the Player Settings
' destination (clearToRoot). `category` is "" for the
' default entry (Playback, or Notifications when a
' notification route asked for it — the screen reads its
' openCategory field at start).
sub showSettingsBase(category as string)
    if m.baseSettings = invalid
        st = CreateObject("roSGNode", "SettingsScreen")
        if st = invalid
            showHomeScreen()
            return
        end if
        st.visible = false
        msPlaceScreen(st)
        m.contentRoot.appendChild(st)
        st.observeField("deviceRevoked", "onScreenRevoked")
        st.observeField("navigateRequest", "onNavigateEvent")
        st.observeField("settingsChanged", "onSettingsChangedEvent")
        st.observeField("unpairRequest", "onUnpairRequestEvent")
        m.baseSettings = st
    end if
    clearStack()
    if m.stubScreen <> invalid then m.stubScreen.visible = false
    if m.baseLibrary <> invalid then m.baseLibrary.visible = false
    if m.baseMusic <> invalid then m.baseMusic.visible = false
    if m.baseListening <> invalid then m.baseListening.visible = false
    if m.baseUtility <> invalid then m.baseUtility.visible = false
    if m.baseDownloads <> invalid then m.baseDownloads.visible = false
    if m.homeScreen <> invalid then m.homeScreen.visible = false
    m.baseKind = "settings"
    m.onStub = false
    m.baseSettings.openCategory = category
    m.baseSettings.guestFlag = m.isGuest
    m.baseSettings.themeData = m.theme
    activateNode(m.baseSettings)
    m.baseSettings.callFunc("startSettings")
end sub

' The Settings screen's saves land here: the full
' settings object replaces the shell's copy (the sidebar
' order/hidden and the theme re-derive from it), exactly
' as a settings fetch landing does.
sub onSettingsChangedEvent(event as object)
    node = invalid
    if event <> invalid then node = event.getRoSGNode()
    if node = invalid or not rkSameNode(node, m.baseSettings) then return
    changed = node.settingsChanged
    if changed = invalid or rkType(changed) <> "roAssociativeArray" then return
    m.shellSettings = changed
    applyShellTheme()
    applySidebarModel()
end sub

sub onUnpairRequestEvent(event as object)
    node = invalid
    if event <> invalid then node = event.getRoSGNode()
    if node = invalid or not rkSameNode(node, m.baseSettings) then return
    if node.unpairRequest = true then unpairToPairing()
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
    msPlaceScreen(det)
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
    msPlaceScreen(det)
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
    msPlaceScreen(det)
    m.contentRoot.appendChild(det)
    det.observeField("deviceRevoked", "onScreenRevoked")
    det.observeField("navigateRequest", "onNavigateEvent")
    det.observeField("playRequest", "onPlayEvent")
    pushScreen(det, "detail")
    det.callFunc("startDetail")
    focusContent()
end sub

' PersonDetail (PersonScreen.kt via the cast row, a
' collaborator card, or a notification route): the
' person's page, pushed over the current screen.
sub pushPerson(req as object)
    scr = CreateObject("roSGNode", "PersonScreen")
    if scr = invalid then return
    scr.visible = false
    idStr = ""
    if req.DoesExist("id") then idStr = req.id
    nm = ""
    if req.DoesExist("name") then nm = req.name
    scr.personId = idStr
    scr.personName = nm
    scr.themeData = m.theme
    msPlaceScreen(scr)
    m.contentRoot.appendChild(scr)
    scr.observeField("deviceRevoked", "onScreenRevoked")
    scr.observeField("navigateRequest", "onNavigateEvent")
    pushScreen(scr, "person")
    scr.callFunc("startPerson")
    focusContent()
end sub

' ShareDetail (SocialScreens.kt's ShareDetailScreen via
' a notification's shares/<id> route): the shared item's
' landing card, pushed over the current screen.
sub pushShare(req as object)
    scr = CreateObject("roSGNode", "ShareScreen")
    if scr = invalid then return
    scr.visible = false
    idStr = ""
    if req.DoesExist("id") then idStr = req.id
    scr.shareId = idStr
    scr.themeData = m.theme
    msPlaceScreen(scr)
    m.contentRoot.appendChild(scr)
    scr.observeField("deviceRevoked", "onScreenRevoked")
    scr.observeField("navigateRequest", "onNavigateEvent")
    scr.observeField("playRequest", "onPlayEvent")
    scr.observeField("closeRequest", "onShareCloseRequest")
    m.shareScreen = scr
    pushScreen(scr, "share")
    scr.callFunc("startShare")
    focusContent()
end sub

' ShareDetail's hide landed: Android calls Back; the
' port's screen asks the shell to pop it (the
' playerClosed pattern).
sub onShareCloseRequest(event as object)
    node = invalid
    if event <> invalid then node = event.getRoSGNode()
    if node = invalid or not rkSameNode(node, m.shareScreen) then return
    if m.screenStack.Count() > 0 and rkSameNode(m.screenStack[m.screenStack.Count() - 1].node, node)
        popScreen()
    end if
end sub

' The Video Playlists base (VideoPlaylistsScreen): one
' instance reused across visits, holding its list /
' detail view between them, the way Android's shell
' keeps the destination alive.
sub showVideoPlaylistsBase()
    if m.baseVideoPlaylists = invalid
        scr = CreateObject("roSGNode", "VideoPlaylistsScreen")
        if scr = invalid
            showHomeScreen()
            return
        end if
        scr.visible = false
        msPlaceScreen(scr)
        m.contentRoot.appendChild(scr)
        scr.observeField("deviceRevoked", "onScreenRevoked")
        scr.observeField("playRequest", "onPlayEvent")
        m.baseVideoPlaylists = scr
    end if
    clearStack()
    if m.stubScreen <> invalid then m.stubScreen.visible = false
    if m.baseLibrary <> invalid then m.baseLibrary.visible = false
    if m.baseMusic <> invalid then m.baseMusic.visible = false
    if m.baseListening <> invalid then m.baseListening.visible = false
    if m.baseUtility <> invalid then m.baseUtility.visible = false
    if m.baseDownloads <> invalid then m.baseDownloads.visible = false
    if m.baseSettings <> invalid then m.baseSettings.visible = false
    if m.baseSearch <> invalid then m.baseSearch.visible = false
    if m.homeScreen <> invalid then m.homeScreen.visible = false
    m.baseKind = "videoplaylists"
    m.onStub = false
    m.baseVideoPlaylists.themeData = m.theme
    activateNode(m.baseVideoPlaylists)
    m.baseVideoPlaylists.callFunc("startVideoPlaylists")
end sub

' CollectionDetail (LibraryScreen.kt's collection
' rails): the collection's member grid, pushed over the
' current screen.
sub pushCollection(req as object)
    scr = CreateObject("roSGNode", "CollectionScreen")
    if scr = invalid then return
    scr.visible = false
    idStr = ""
    if req.DoesExist("id") then idStr = req.id
    scr.collectionId = idStr
    scr.themeData = m.theme
    msPlaceScreen(scr)
    m.contentRoot.appendChild(scr)
    scr.observeField("deviceRevoked", "onScreenRevoked")
    scr.observeField("navigateRequest", "onNavigateEvent")
    pushScreen(scr, "collection")
    scr.callFunc("startCollection")
    focusContent()
end sub

' WatchPartyCreate (TvPartyStart.kt): the party start
' screen, pushed over the current screen. A seed rides
' in the request when the caller has one (Watching
' Now's rows emit without one today).
sub pushPartyStart(req as object)
    scr = CreateObject("roSGNode", "PartyStartScreen")
    if scr = invalid then return
    scr.visible = false
    if req.DoesExist("seedType")
        scr.hasSeed = true
        scr.seedType = req.seedType
        if req.DoesExist("seedId") then scr.seedId = req.seedId
        if req.DoesExist("seedTitle") then scr.seedTitle = req.seedTitle
        if req.DoesExist("seedSubtitle") then scr.seedSubtitle = req.seedSubtitle
        if req.DoesExist("seedArtwork") then scr.seedArtwork = req.seedArtwork
        if req.DoesExist("seedBackdrop") then scr.seedBackdrop = req.seedBackdrop
        if req.DoesExist("seedShowId") then scr.seedShowId = req.seedShowId
        if req.DoesExist("seedStartAt") then scr.seedStartAt = req.seedStartAt
    end if
    scr.themeData = m.theme
    msPlaceScreen(scr)
    m.contentRoot.appendChild(scr)
    scr.observeField("deviceRevoked", "onScreenRevoked")
    scr.observeField("createdParty", "onPartyCreated")
    scr.observeField("closeRequest", "onPartyCloseRequest")
    pushScreen(scr, "partystart")
    scr.callFunc("startPartyStart")
    focusContent()
end sub

' A party was created: remember its start point
' (PartyStartPoints.remember — a positive point is
' kept, anything else clears), pop the start screen,
' and open the room (Android's onCreated).
sub onPartyCreated(event as object)
    node = invalid
    if event <> invalid then node = event.getRoSGNode()
    if node = invalid then return
    data = node.createdParty
    if data = invalid or rkType(data) <> "roAssociativeArray" then return
    pid = ""
    if data.DoesExist("id") then pid = data.id
    if pid = "" then return
    if data.DoesExist("hasPoint") and data.hasPoint = true and data.DoesExist("pointSec") and data.pointSec > 0
        m.partyStartPoints[pid] = data.pointSec
    else
        m.partyStartPoints.Delete(pid)
    end if
    if m.screenStack.Count() > 0 and rkSameNode(m.screenStack[m.screenStack.Count() - 1].node, node)
        popScreen()
    end if
    pushPartyRoom(pid)
end sub

' WatchPartyRoom (TvPartyRoom.kt): the party room,
' pushed over the current screen, with this device's
' remembered start point for the party.
sub pushPartyRoom(idStr as string)
    scr = CreateObject("roSGNode", "PartyRoomScreen")
    if scr = invalid then return
    scr.visible = false
    scr.partyId = idStr
    if m.partyStartPoints.DoesExist(idStr) then scr.startAtSec = m.partyStartPoints[idStr]
    scr.themeData = m.theme
    msPlaceScreen(scr)
    m.contentRoot.appendChild(scr)
    scr.observeField("deviceRevoked", "onScreenRevoked")
    scr.observeField("launchRequest", "onRoomLaunch")
    scr.observeField("closeRequest", "onPartyCloseRequest")
    scr.observeField("forgetStartPoint", "onPartyForget")
    pushScreen(scr, "partyroom")
    scr.callFunc("startRoom")
    focusContent()
end sub

' The room wants its video: Android plays and dismisses
' the room together — pop the room, then the normal
' player push.
sub onRoomLaunch(event as object)
    node = invalid
    if event <> invalid then node = event.getRoSGNode()
    if node = invalid then return
    if not isLiveScreen(node) then return
    req = node.launchRequest
    if req = invalid then return
    if m.screenStack.Count() > 0 and rkSameNode(m.screenStack[m.screenStack.Count() - 1].node, node)
        popScreen()
    end if
    pushPlayer(req)
end sub

' A party screen asked to close (the start screen's
' Cancel, the room's Leave / End / Close): pop it when
' it is the stack top (the onShareCloseRequest pattern).
sub onPartyCloseRequest(event as object)
    node = invalid
    if event <> invalid then node = event.getRoSGNode()
    if node = invalid then return
    if m.screenStack.Count() > 0 and rkSameNode(m.screenStack[m.screenStack.Count() - 1].node, node)
        popScreen()
    end if
end sub

' The room forgot a start point (PartyStartPoints
' .forget: a non-lobby absorb, a successful start, the
' party's end).
sub onPartyForget(event as object)
    node = invalid
    if event <> invalid then node = event.getRoSGNode()
    if node = invalid then return
    pid = node.forgetStartPoint
    if pid <> "" then m.partyStartPoints.Delete(pid)
end sub

' UnownedTitle (UnownedTitleScreen.kt): a TMDB title
' that is not in the library, pushed over the current
' screen with the handed-over kind / id / title /
' poster.
sub pushUnowned(req as object)
    scr = CreateObject("roSGNode", "UnownedScreen")
    if scr = invalid then return
    scr.visible = false
    if req.DoesExist("kind") then scr.kind = req.kind
    if req.DoesExist("id") then scr.tmdbId = req.id
    if req.DoesExist("title") then scr.title = req.title
    if req.DoesExist("poster") then scr.poster = req.poster
    scr.themeData = m.theme
    msPlaceScreen(scr)
    m.contentRoot.appendChild(scr)
    scr.observeField("deviceRevoked", "onScreenRevoked")
    scr.observeField("navigateRequest", "onNavigateEvent")
    pushScreen(scr, "unowned")
    scr.callFunc("startUnowned")
    focusContent()
end sub

' The Search base (SearchScreen): one instance reused
' across visits, holding the SearchSession (query +
' filter) between them, the way Android's shell does.
' A handed-over query (a notification's SearchQuery
' route) rides INTO startSearch, so the base applies
' it before its first search runs — one run, no flash
' of the session's stale results first.
sub showSearchBase(handedQuery = "" as string)
    if m.baseSearch = invalid
        scr = CreateObject("roSGNode", "SearchScreen")
        if scr = invalid
            showHomeScreen()
            return
        end if
        scr.visible = false
        msPlaceScreen(scr)
        m.contentRoot.appendChild(scr)
        scr.observeField("deviceRevoked", "onScreenRevoked")
        scr.observeField("navigateRequest", "onNavigateEvent")
        scr.observeField("playRequest", "onPlayEvent")
        m.baseSearch = scr
    end if
    clearStack()
    if m.stubScreen <> invalid then m.stubScreen.visible = false
    if m.baseLibrary <> invalid then m.baseLibrary.visible = false
    if m.baseMusic <> invalid then m.baseMusic.visible = false
    if m.baseListening <> invalid then m.baseListening.visible = false
    if m.baseUtility <> invalid then m.baseUtility.visible = false
    if m.baseDownloads <> invalid then m.baseDownloads.visible = false
    if m.baseSettings <> invalid then m.baseSettings.visible = false
    if m.homeScreen <> invalid then m.homeScreen.visible = false
    m.baseKind = "search"
    m.onStub = false
    m.baseSearch.themeData = m.theme
    activateNode(m.baseSearch)
    m.baseSearch.callFunc("startSearch", handedQuery)
end sub

' A fresh StubScreen pushed for a destination with no
' screen of its own (every named destination is built;
' this is the fallback for an unknown one).
sub pushStubScreen(label as string)
    stub = CreateObject("roSGNode", "StubScreen")
    if stub = invalid then return
    stub.visible = false
    stub.themeData = m.theme
    stub.labelText = label
    msPlaceScreen(stub)
    m.contentRoot.appendChild(stub)
    pushScreen(stub, "stub")
    focusContent()
end sub

' ------------------------------------------------------------ profiles
' The profile sheet, the "Who's watching?" gate, and the
' credential steps (docs/pages/profiles.md; the data
' layer is source/player/profilelogic.brs). The sheet is
' a modal over the current page like Android's: the
' destination underneath is untouched, and closing it
' restores the page the user was on.

function msTextBox(keyboard as object) as dynamic
    ' Keyboard-family nodes expose their TextEditBox
    ' through the textEditBox field (PairingScreen's
    ' keyboardTextBox pattern).
    if keyboard = invalid then return invalid
    tbox = keyboard.textEditBox
    if tbox = invalid then tbox = keyboard.findNode("textEditBox")
    return tbox
end function

function msFontFor(size as integer, bold as boolean) as string
    if size <= 14
        if bold then return "font:SmallestBoldSystemFont"
        return "font:SmallestSystemFont"
    end if
    if size <= 19
        if bold then return "font:SmallBoldSystemFont"
        return "font:SmallSystemFont"
    end if
    if size <= 26
        if bold then return "font:MediumBoldSystemFont"
        return "font:MediumSystemFont"
    end if
    if bold then return "font:LargeBoldSystemFont"
    return "font:LargeSystemFont"
end function

function msLabel(text as string, x as integer, y as integer, w as integer, size as integer, color as string, bold as boolean, align as string) as object
    lbl = CreateObject("roSGNode", "Label")
    lbl.text = text
    lbl.translation = [x, y]
    lbl.width = w
    lbl.font = msFontFor(size, bold)
    ' the box from the font roku actually draws (a 20 is a 36pt system
    ' font): a label shorter than its line draws nothing at all
    lbl.height = size + 12
    if lbl.font <> invalid and lbl.font.size > size then lbl.height = lbl.font.size + 12
    lbl.color = color
    lbl.horizAlign = align
    lbl.vertAlign = "center"
    lbl.wrap = true
    lbl.lineSpacing = 2
    return lbl
end function

function msRect(x as integer, y as integer, w as integer, h as integer, color as string) as object
    r = CreateObject("roSGNode", "Rectangle")
    r.translation = [x, y]
    r.width = w
    r.height = h
    r.color = color
    return r
end function

function msInitial(name as string) as string
    if name = "" then return ""
    return ucase(left(name, 1))
end function

' The profile fetches/switch run on their own ApiTasks
' (the shell's fireShellApi is GET-only): outcomes are
' read with the http code + raw body, which the switch
' error mapping needs.
sub fireProfileTask(tag as string, op as string, path as string, body as string)
    ' One live task per tag: a re-fire (the gate's retry
    ' timer above all) stops the previous task first, so
    ' two same-tag fetches can never race their settles.
    prev = m.pfTasks[tag]
    if prev <> invalid
        prev.control = "stop"
        if prev.getParent() <> invalid then m.top.removeChild(prev)
        m.pfTasks.Delete(tag)
    end if
    task = CreateObject("roSGNode", "ApiTask")
    if task = invalid then return
    m.top.appendChild(task)
    task.epoch = m.shellEpoch
    task.tag = tag
    task.operation = op
    task.path = path
    task.body = body
    task.observeField("outcome", "onProfileTaskState")
    m.pfTasks[tag] = task
    task.control = "RUN"
end sub

sub onProfileTaskState(event as object)
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid then return
    if task.outcome = "" then return
    tag = task.tag
    epoch = task.epoch
    outcome = task.outcome
    data = task.data
    code = task.httpCode
    if m.pfTasks[tag] <> invalid and m.pfTasks[tag].isSameNode(task) then m.pfTasks.Delete(tag)
    m.top.removeChild(task)
    if epoch <> m.shellEpoch then return
    if tag = "pfGateList" then settleGateList(outcome, data)
    if tag = "pfSheetList" then settleSheetList(outcome, data)
    if tag = "pfSwitch" then settleSwitch(outcome, data, code)
end sub

' ------------------------------------------------------------ the gate

sub beginGate(record as object)
    m.gateOpen = true
    m.gateMode = "loading"
    m.gateProfiles = []
    m.gateError = ""
    m.gateRetries = 0
    m.gateTarget = invalid
    m.gatePin = ""
    m.sidebar.visible = false
    if m.homeScreen <> invalid then m.homeScreen.visible = false
    m.gateBg.color = m.theme.bg
    m.gateGroup.visible = true
    renderGate()
    fireProfileTask("pfGateList", "get", "/api/devices/me/switch-profiles", "")
    m.gateGroup.setFocus(true)
    m.focusTarget = "gate"
end sub

sub resolveGateSkip()
    ' WhoIsWatching's skip paths (empty list, final
    ' failure): the gate never locks anyone out.
    m.gatePicked = true
    m.gateOpen = false
    m.gateGroup.visible = false
    proceedShell()
end sub

sub onGateRetryTimer()
    if not m.gateOpen then return
    fireProfileTask("pfGateList", "get", "/api/devices/me/switch-profiles", "")
end sub

sub settleGateList(outcome as string, data as dynamic)
    if not m.gateOpen then return
    if outcome = "unauthorized"
        ' WhoIsWatching: a revoked device at the gate
        ' takes the skip path (onSkip), never an unpair —
        ' the gate is a launch convenience, not a lockout.
        resolveGateSkip()
        return
    end if
    if outcome = "success"
        profiles = pfParseSwitchProfiles(data)
        if profiles.count() = 0
            resolveGateSkip()
            return
        end if
        m.gateProfiles = profiles
        m.gateMode = "tiles"
        m.gateIdx = pfPickerTarget(profiles)
        if m.gateIdx < 0 then m.gateIdx = 0
        renderGate()
        return
    end if
    if m.gateRetries < 4
        m.gateRetries = m.gateRetries + 1
        m.gateRetryTimer.control = "start"
    else
        resolveGateSkip()
    end if
end sub

sub renderGate()
    m.gateRows.removeChildrenIndex(m.gateRows.getChildCount(), 0)
    m.gateStops = []
    m.gateFocusRect = invalid
    title = msLabel("Who's watching?", 0, 240, 1920, 40, m.theme.text_primary, true, "center")
    m.gateRows.appendChild(title)
    if m.gateMode = "loading"
        sub1 = msLabel("Loading…", 0, 320, 1920, 20, m.theme.text_secondary, false, "center")
        m.gateRows.appendChild(sub1)
        return
    end if
    if m.gateMode = "pin"
        renderPinPad(m.gateRows, 660, 330, m.gateTarget, m.gatePin, m.gateError, "gate")
        paintGateFocus()
        return
    end if
    sub2 = msLabel("Pick your profile", 0, 306, 1920, 20, m.theme.text_secondary, false, "center")
    m.gateRows.appendChild(sub2)
    if m.gateError <> ""
        err = msLabel(m.gateError, 0, 348, 1920, 17, m.theme.danger, false, "center")
        m.gateRows.appendChild(err)
    end if
    profiles = m.gateProfiles
    tileW = 220
    gap = 28
    totalW = profiles.count() * tileW + (profiles.count() - 1) * gap
    startX = (1920 - totalW) \ 2
    for i = 0 to profiles.count() - 1
        p = profiles[i]
        x = startX + i * (tileW + gap)
        y = 430
        bg = m.theme.panel_solid
        if p.active then bg = thAlpha(m.theme.accent, "38")
        tile = msRect(x, y, tileW, 250, bg)
        m.gateRows.appendChild(tile)
        m.gateStops.Push({ x: x, y: y, w: tileW, h: 250, action: "tile", data: p })
        av = msRect(x + 70, y + 28, 80, 80, thAlpha(m.theme.accent, "66"))
        m.gateRows.appendChild(av)
        ini = msLabel(msInitial(p.name), x + 70, y + 44, 80, 30, m.theme.text_primary, true, "center")
        m.gateRows.appendChild(ini)
        nm = msLabel(p.name, x + 10, y + 126, tileW - 20, 22, m.theme.text_primary, true, "center")
        m.gateRows.appendChild(nm)
        subText = ""
        if p.active
            subText = "Last here"
        else if p.guest
            subText = "Watch and listen"
        end if
        if p.needs <> "" or p.isAdmin
            lockText = "Password"
            if p.needs = "pin" then lockText = "PIN"
            if subText <> "" then subText = subText + " · "
            subText = subText + lockText
        end if
        if subText <> ""
            sb = msLabel(subText, x + 10, y + 168, tileW - 20, 15, m.theme.text_secondary, false, "center")
            m.gateRows.appendChild(sb)
        end if
    end for
    paintGateFocus()
end sub

sub paintGateFocus()
    if m.gateFocusRect <> invalid
        if m.gateFocusRect.getParent() <> invalid then m.gateFocusRect.getParent().removeChild(m.gateFocusRect)
        m.gateFocusRect = invalid
    end if
    if m.gateStops.count() = 0 then return
    if m.gateIdx >= m.gateStops.count() then m.gateIdx = m.gateStops.count() - 1
    if m.gateIdx < 0 then m.gateIdx = 0
    stp = m.gateStops[m.gateIdx]
    fr = msRect(stp.x - 5, stp.y - 5, stp.w + 10, stp.h + 10, thAlpha(m.theme.accent, "3A"))
    m.gateRows.appendChild(fr)
    m.gateFocusRect = fr
end sub

' The PIN pad, shared by the gate and the sheet's inline
' credential card (PinPad): slots of max(4, len) dots,
' the 1-9 / del / 0 / ok grid. Stops go to the caller's
' list (m.gateStops for "gate", m.sheetStops for
' "sheet"); coordinates are the caller's space (the
' gate's rows are scene-space, the sheet's are
' panel-space, and the caller passes the origin).
' DIVERGENCE (marked): the pad below serves both PIN
' contexts. The GATE's pad is Android's own (WhoIs
' Watching's PinPad). The SHEET's PIN entry on Android
' is an inline masked text field (ProfileMenuSheet's
' OutlinedTextField with PasswordVisualTransformation
' and a NumberPassword keyboard) — the port answers it
' with this pad instead. The contract is equivalent
' (digits in, the same switch call out); the form is
' not Android's. Same family as the password
' MiniKeyboard divergence in openCred.
sub renderPinPad(rows as object, x0 as integer, y0 as integer, profile as object, pin as string, errText as string, context as string)
    heading = "Enter " + profile.name + "'s PIN"
    hw = 600
    if context = "sheet" then hw = 828
    hd = msLabel(heading, x0, y0, hw, 24, m.theme.text_primary, true, "center")
    rows.appendChild(hd)
    slots = len(pin)
    if slots < 4 then slots = 4
    dots = ""
    for i = 1 to slots
        if i <= len(pin)
            dots = dots + "● "
        else
            dots = dots + "○ "
        end if
    end for
    dt = msLabel(hmTrim(dots), x0, y0 + 48, hw, 26, m.theme.text_primary, true, "center")
    rows.appendChild(dt)
    ey = y0 + 92
    if errText <> ""
        er = msLabel(errText, x0, ey, hw, 16, m.theme.danger, false, "center")
        rows.appendChild(er)
    end if
    keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "del", "0", "ok"]
    gridW = 3 * 110 + 2 * 14
    gx = x0 + (hw - gridW) \ 2
    gy = ey + 30
    for i = 0 to keys.count() - 1
        col = i mod 3
        rowI = i \ 3
        kx = gx + col * 124
        ky = gy + rowI * 84
        bgRect = msRect(kx, ky, 110, 70, m.theme.panel_solid)
        rows.appendChild(bgRect)
        kLabel = keys[i]
        if kLabel = "del" then kLabel = "Del"
        if kLabel = "ok" then kLabel = "OK"
        kl = msLabel(kLabel, kx, ky + 16, 110, 22, m.theme.text_primary, true, "center")
        rows.appendChild(kl)
        stopRec = { x: kx, y: ky, w: 110, h: 70, action: "pinkey", data: keys[i] }
        if context = "gate"
            m.gateStops.Push(stopRec)
        else
            m.sheetStops.Push(stopRec)
        end if
    end for
end sub

function gateKey(key as string) as boolean
    if m.gateMode = "pin"
        if key = "back"
            m.gateMode = "tiles"
            m.gatePin = ""
            m.gateError = ""
            m.gateIdx = pfPickerTarget(m.gateProfiles)
            if m.gateIdx < 0 then m.gateIdx = 0
            renderGate()
            return true
        end if
        return pinPadKey(key, "gate")
    end if
    if m.gateMode = "tiles"
        if key = "left"
            if m.gateIdx > 0
                m.gateIdx = m.gateIdx - 1
                paintGateFocus()
            end if
            return true
        end if
        if key = "right"
            if m.gateIdx < m.gateStops.count() - 1
                m.gateIdx = m.gateIdx + 1
                paintGateFocus()
            end if
            return true
        end if
        if key = "OK"
            if m.gateStops.count() > 0 and not m.switchBusy
                gateChoose(m.gateStops[m.gateIdx].data)
            end if
            return true
        end if
        ' the gate is modal: nothing else reaches the shell
        return true
    end if
    return true
end function

' Grid navigation + entry over a rendered PIN pad;
' `context` selects whose pin/state the keys edit.
function pinPadKey(key as string, context as string) as boolean
    idx = 0
    pin = ""
    stops = []
    if context = "gate"
        idx = m.gateIdx
        pin = m.gatePin
        stops = m.gateStops
    else
        idx = m.sheetIdx
        pin = m.sheetPin
        stops = m.sheetStops
    end if
    if key = "left" or key = "right" or key = "up" or key = "down"
        col = idx mod 3
        rowI = idx \ 3
        if key = "left" and col > 0 then col = col - 1
        if key = "right" and col < 2 then col = col + 1
        if key = "up" and rowI > 0 then rowI = rowI - 1
        if key = "down" and rowI < 3 then rowI = rowI + 1
        idx = rowI * 3 + col
        if context = "gate"
            m.gateIdx = idx
            paintGateFocus()
        else
            m.sheetIdx = idx
            paintSheetFocus()
        end if
        return true
    end if
    if key = "OK"
        if idx < 0 or idx >= stops.count() then return true
        k = stops[idx].data
        if k = "del"
            if len(pin) > 0 then pin = left(pin, len(pin) - 1)
        else if k = "ok"
            if pin <> "" and not m.switchBusy
                if context = "gate"
                    fireSwitch("gate", m.gateTarget, pin, "")
                else
                    fireSwitch("sheet", m.sheetCredFor, pin, "")
                end if
            end if
            return true
        else
            if len(pin) < 8 then pin = pin + k
        end if
        if context = "gate"
            m.gatePin = pin
            renderGate()
        else
            m.sheetPin = pin
            renderSheet()
        end if
        return true
    end if
    return true
end function

sub gateChoose(p as object)
    if pfNeedsCredential(p)
        if pfCredentialKind(p) = "pin"
            m.gateTarget = p
            m.gatePin = ""
            m.gateError = ""
            m.gateMode = "pin"
            m.gateIdx = 0
            renderGate()
        else
            openCred("gate", p)
        end if
    else
        fireSwitch("gate", p, "", "")
    end if
end sub

' ------------------------------------------------------------ the sheet

sub openProfileSheet()
    record = vaultLoad()
    if record = invalid then return
    m.sheetServerName = record.server_name
    if m.sheetServerName = "" then m.sheetServerName = "SoulSync"
    m.sheetLookupId = record.lookup_id
    m.sheetOpen = true
    m.sheetProfiles = []
    m.sheetLoaded = false
    m.sheetError = ""
    m.sheetCredFor = invalid
    m.sheetPin = ""
    m.sheetIdx = 0
    m.sheetPanel.color = m.theme.panel_solid
    m.sheetGroup.visible = true
    renderSheet()
    fireProfileTask("pfSheetList", "get", "/api/devices/me/switch-profiles", "")
    m.sheetGroup.setFocus(true)
end sub

sub closeProfileSheet()
    m.sheetOpen = false
    m.sheetCredFor = invalid
    if m.sheetGroup <> invalid then m.sheetGroup.visible = false
end sub

sub settleSheetList(outcome as string, data as dynamic)
    if not m.sheetOpen then return
    if outcome = "success"
        m.sheetProfiles = pfParseSwitchProfiles(data)
    end if
    ' ANY failed list — a revocation included — just
    ' leaves the sheet's list empty (the sheet's
    ' failure -> empty rule); it is not an error the
    ' sheet surfaces.
    m.sheetLoaded = true
    renderSheet()
end sub

sub renderSheet()
    m.sheetRows.removeChildrenIndex(m.sheetRows.getChildCount(), 0)
    m.sheetStops = []
    m.sheetFocusRect = invalid
    y = 36
    ' hero: avatar, name, ACTIVE chip, server · fingerprint
    av = msRect(36, y, 72, 72, thAlpha(m.theme.accent, "66"))
    m.sheetRows.appendChild(av)
    ini = msLabel(msInitial(m.profileName), 36, y + 16, 72, 30, m.theme.text_primary, true, "center")
    m.sheetRows.appendChild(ini)
    nm = msLabel(m.profileName, 128, y + 2, 560, 26, m.theme.text_primary, true, "left")
    m.sheetRows.appendChild(nm)
    chip = msLabel("ACTIVE", 128, y + 42, 200, 14, m.theme.accent_light, true, "left")
    m.sheetRows.appendChild(chip)
    meta = msLabel(m.sheetServerName + " · " + plFormatFingerprint(left(m.sheetLookupId, 12)), 500, y + 8, 364, 15, m.theme.text_secondary, false, "right")
    m.sheetRows.appendChild(meta)
    y = y + 104
    if m.sheetCredFor <> invalid
        renderPinPad(m.sheetRows, 36, y, m.sheetCredFor, m.sheetPin, m.sheetError, "sheet")
        backY = y + 92 + 30 + 4 * 84 + 16
        bgRect = msRect(36, backY, 828, 54, m.theme.panel_solid)
        m.sheetRows.appendChild(bgRect)
        bl = msLabel("Back", 36, backY + 10, 828, 17, m.theme.text_primary, true, "center")
        m.sheetRows.appendChild(bl)
        m.sheetStops.Push({ x: 36, y: backY, w: 828, h: 54, action: "credback", data: invalid })
        paintSheetFocus()
        return
    end if
    if not m.sheetLoaded
        ld = msLabel("Loading…", 36, y, 828, 18, m.theme.text_secondary, false, "left")
        m.sheetRows.appendChild(ld)
        return
    end if
    others = pfOthers(m.sheetProfiles, m.profileId)
    if others.count() > 0
        sec = msLabel("SWITCH PROFILE", 36, y, 828, 14, m.theme.text_secondary, true, "left")
        m.sheetRows.appendChild(sec)
        y = y + 34
        for each p in others
            bgRect = msRect(36, y, 828, 64, m.theme.panel_solid)
            m.sheetRows.appendChild(bgRect)
            m.sheetStops.Push({ x: 36, y: y, w: 828, h: 64, action: "switch", data: p })
            av2 = msRect(54, y + 12, 40, 40, thAlpha(m.theme.accent, "66"))
            m.sheetRows.appendChild(av2)
            ini2 = msLabel(msInitial(p.name), 54, y + 18, 40, 20, m.theme.text_primary, true, "center")
            m.sheetRows.appendChild(ini2)
            nm2 = msLabel(p.name, 112, y + 16, 560, 20, m.theme.text_primary, true, "left")
            m.sheetRows.appendChild(nm2)
            if p.needs <> "" or p.isAdmin
                lockText = "Password"
                if p.needs = "pin" then lockText = "PIN"
                lk = msLabel(lockText, 664, y + 20, 180, 15, m.theme.text_secondary, false, "right")
                m.sheetRows.appendChild(lk)
            end if
            y = y + 76
        end for
    else if m.sheetProfiles.count() <= 1
        only = msLabel("Signed in as the only profile available on this device.", 36, y, 828, 16, m.theme.text_secondary, false, "left")
        m.sheetRows.appendChild(only)
        y = y + 40
    end if
    if m.sheetError <> ""
        er = msLabel(m.sheetError, 36, y, 828, 16, m.theme.danger, false, "left")
        m.sheetRows.appendChild(er)
        y = y + 36
    end if
    y = y + 12
    acts = [
        { label: "Customize Home", action: "customize" },
        { label: "Player Settings", action: "settings" }
    ]
    for each a in acts
        bgRect = msRect(36, y, 828, 56, m.theme.panel_solid)
        m.sheetRows.appendChild(bgRect)
        m.sheetStops.Push({ x: 36, y: y, w: 828, h: 56, action: a.action, data: invalid })
        al = msLabel(a.label, 56, y + 12, 700, 18, m.theme.text_primary, true, "left")
        m.sheetRows.appendChild(al)
        y = y + 68
    end for
    paintSheetFocus()
end sub

sub paintSheetFocus()
    if m.sheetFocusRect <> invalid
        if m.sheetFocusRect.getParent() <> invalid then m.sheetFocusRect.getParent().removeChild(m.sheetFocusRect)
        m.sheetFocusRect = invalid
    end if
    if m.sheetStops.count() = 0 then return
    if m.sheetIdx >= m.sheetStops.count() then m.sheetIdx = m.sheetStops.count() - 1
    if m.sheetIdx < 0 then m.sheetIdx = 0
    stp = m.sheetStops[m.sheetIdx]
    fr = msRect(stp.x - 5, stp.y - 5, stp.w + 10, stp.h + 10, thAlpha(m.theme.accent, "3A"))
    m.sheetRows.appendChild(fr)
    m.sheetFocusRect = fr
end sub

function sheetKey(key as string) as boolean
    if key = "back"
        if m.sheetCredFor <> invalid
            m.sheetCredFor = invalid
            m.sheetPin = ""
            m.sheetError = ""
            m.sheetIdx = 0
            renderSheet()
            return true
        end if
        closeProfileSheet()
        restoreFocusAfterSheet()
        return true
    end if
    if m.sheetCredFor <> invalid
        if key = "down" and m.sheetIdx >= 9 and m.sheetIdx <= 11
            ' the pad's bottom row steps down to Back
            m.sheetIdx = 12
            paintSheetFocus()
            return true
        end if
        if m.sheetIdx = 12
            if key = "up"
                m.sheetIdx = 8
                paintSheetFocus()
            else if key = "OK"
                m.sheetCredFor = invalid
                m.sheetPin = ""
                m.sheetError = ""
                m.sheetIdx = 0
                renderSheet()
            end if
            return true
        end if
        return pinPadKey(key, "sheet")
    end if
    if key = "up"
        if m.sheetIdx > 0
            m.sheetIdx = m.sheetIdx - 1
            paintSheetFocus()
        end if
        return true
    end if
    if key = "down"
        if m.sheetIdx < m.sheetStops.count() - 1
            m.sheetIdx = m.sheetIdx + 1
            paintSheetFocus()
        end if
        return true
    end if
    if key = "OK"
        if m.sheetStops.count() > 0 and not m.switchBusy
            activateSheetStop(m.sheetStops[m.sheetIdx])
        end if
        return true
    end if
    return true
end function

sub restoreFocusAfterSheet()
    if m.focusTarget = "sidebar"
        focusSidebar()
    else
        focusContent()
    end if
end sub

sub activateSheetStop(stp as object)
    a = stp.action
    if a = "switch"
        p = stp.data
        if pfNeedsCredential(p)
            if pfCredentialKind(p) = "pin"
                m.sheetCredFor = p
                m.sheetPin = ""
                m.sheetError = ""
                m.sheetIdx = 0
                renderSheet()
            else
                openCred("sheet", p)
            end if
        else
            fireSwitch("sheet", p, "", "")
        end if
    else if a = "customize"
        closeProfileSheet()
        m.currentDest = { dest: "Home", id: "", mediaType: "" }
        ensureHome()
        if m.homeScreen <> invalid then m.homeScreen.openEditorInitially = true
        showHomeScreen()
        applySidebarModel()
        focusContent()
    else if a = "settings"
        closeProfileSheet()
        m.currentDest = { dest: "Settings", id: "", mediaType: "" }
        showSettingsBase("")
        applySidebarModel()
        focusContent()
    end if
end sub

' ------------------------------------------------------------ credential overlay
' DIVERGENCE (marked): Android's password step is a text
' field inside the gate / sheet; the port uses Roku's
' MiniKeyboard overlay (PairingScreen's established
' text-entry surface) — the credential contract is
' Android's, the widget is Roku's.

sub openCred(context as string, p as object)
    m.credOpen = true
    m.credContext = context
    m.credProfile = p
    m.credHeading.text = p.name + "'s password"
    m.credErrorLabel.text = ""
    if m.credBox <> invalid then m.credBox.text = ""
    m.credPanel.color = m.theme.panel_solid
    m.credGroup.visible = true
    styleCredButtons()
    m.credKeyboard.setFocus(true)
end sub

sub closeCred()
    m.credOpen = false
    m.credProfile = invalid
    if m.credGroup <> invalid then m.credGroup.visible = false
end sub

sub onCredFocusChanged()
    styleCredButtons()
end sub

sub styleCredButtons()
    if m.credSubmitBtn.hasFocus()
        m.credSubmitBg.color = m.theme.accent_light
    else
        m.credSubmitBg.color = m.theme.accent
    end if
    if m.credCancelBtn.hasFocus()
        m.credCancelBg.color = "0x2A2A2AFF"
        m.credCancelLabel.color = "0xF4F5F7FF"
    else
        m.credCancelBg.color = "0x1E1E2EFF"
        m.credCancelLabel.color = "0xB3B3B3FF"
    end if
end sub

sub refocusCredContext()
    if m.credContext = "gate"
        m.gateGroup.setFocus(true)
    else
        m.sheetGroup.setFocus(true)
    end if
end sub

function credKey(key as string) as boolean
    if key = "back"
        closeCred()
        refocusCredContext()
        return true
    end if
    if key = "OK"
        if m.credSubmitBtn.hasFocus()
            submitCred()
            return true
        end if
        if m.credCancelBtn.hasFocus()
            closeCred()
            refocusCredContext()
            return true
        end if
        return false
    end if
    return false
end function

sub submitCred()
    if m.switchBusy then return
    pw = ""
    if m.credBox <> invalid then pw = m.credBox.text
    if pw = "" then return
    fireSwitch(m.credContext, m.credProfile, "", pw)
end sub

' ------------------------------------------------------------ the switch itself

sub fireSwitch(context as string, p as object, pin as string, password as string)
    if p = invalid then return
    m.switchBusy = true
    m.switchContext = context
    m.switchProfile = p
    fireProfileTask("pfSwitch", "post", "/api/devices/me/switch-profile", pfSwitchBody(p.id, pin, password))
end sub

sub settleSwitch(outcome as string, data as dynamic, code as integer)
    m.switchBusy = false
    ctx = m.switchContext
    target = m.switchProfile
    if outcome = "unauthorized"
        if ctx = "gate"
            ' the gate's sign-in revocation is also an
            ' onSkip (WhoIsWatching.signIn), not an unpair
            resolveGateSkip()
        else if m.credOpen
            m.credErrorLabel.text = "Device session revoked."
        else
            m.sheetError = "Device session revoked."
            renderSheet()
        end if
        return
    end if
    prof = invalid
    if outcome = "success" and target <> invalid
        prof = pfParseSwitchResult(data, target.id)
    end if
    if prof <> invalid
        applyProfile(prof, ctx)
        return
    end if
    ' failure: the gate's credential steps show their
    ' fixed texts; everything else shows the server's
    ' message (pfSwitchError).
    if ctx = "gate"
        usedCred = target <> invalid and pfNeedsCredential(target)
        if usedCred and pfCredentialKind(target) = "pin"
            m.gateError = "That PIN didn't work"
            m.gatePin = ""
            renderGate()
        else if usedCred
            if m.credOpen then m.credErrorLabel.text = "That password didn't work"
        else
            m.gateError = pfSwitchError(data, code)
            renderGate()
        end if
    else
        msg = pfSwitchError(data, code)
        if m.credOpen
            m.credErrorLabel.text = msg
        else
            m.sheetError = msg
            if m.sheetCredFor <> invalid then m.sheetPin = ""
            renderSheet()
        end if
    end if
end sub

' PlayerShell.applyProfile: the record is rewritten and
' saved; only an id CHANGE resets the shell's profile
' scope (the epoch reset). A same-id pick changes
' nothing else — the credential was still verified.
sub applyProfile(prof as object, ctx as string)
    record = vaultLoad()
    if record = invalid
        unpairToPairing()
        return
    end if
    changed = prof.idStr <> record.profile_id
    record.profile_id = prof.idStr
    record.profile_name = prof.name
    vaultSave(record)
    m.profileName = prof.name
    m.profileId = prof.idStr
    if m.credOpen then closeCred()
    if ctx = "gate"
        m.gatePicked = true
        m.gateOpen = false
        m.gateGroup.visible = false
        ' an id-changing gate pick is the same epoch
        ' reset (a re-pair can reach the gate with Home
        ' already started; startHome would no-op over
        ' the old profile's Home)
        if changed and m.homeScreen <> invalid then m.homeScreen.callFunc("reloadHome")
        proceedShell()
        return
    end if
    closeProfileSheet()
    if changed
        refreshShell()
        ' PlayerShell.applyProfile on an id change also
        ' forgets the Home warm cache and lands Home at
        ' its root (profileEpoch + clearToRoot): the
        ' shell-side reset above re-derives the shell,
        ' and Home itself reloads from scratch — nothing
        ' of the previous profile's Home survives.
        if m.homeScreen <> invalid then m.homeScreen.callFunc("reloadHome")
        focusContent()
    else
        applySidebarModel()
        restoreFocusAfterSheet()
    end if
end sub

sub focusContent()
    m.sidebar.callFunc("collapseSidebar")
    if m.credOpen
        m.credKeyboard.setFocus(true)
    else if m.gateOpen
        m.gateGroup.setFocus(true)
    else if m.sheetOpen
        m.sheetGroup.setFocus(true)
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
    if rkSameNode(node, m.homeScreen) or rkSameNode(node, m.baseLibrary) or rkSameNode(node, m.baseMusic) or rkSameNode(node, m.baseListening) or rkSameNode(node, m.baseUtility) or rkSameNode(node, m.baseDownloads) or rkSameNode(node, m.baseSettings) or rkSameNode(node, m.baseSearch) or rkSameNode(node, m.baseVideoPlaylists) or rkSameNode(node, m.stubScreen) then return true
    for each entry in m.screenStack
        if rkSameNode(entry.node, node) then return true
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
    if m.baseDownloads <> invalid
        m.contentRoot.removeChild(m.baseDownloads)
        m.baseDownloads = invalid
    end if
    if m.baseSettings <> invalid
        m.contentRoot.removeChild(m.baseSettings)
        m.baseSettings = invalid
    end if
    if m.baseSearch <> invalid
        m.contentRoot.removeChild(m.baseSearch)
        m.baseSearch = invalid
    end if
    if m.baseVideoPlaylists <> invalid
        m.contentRoot.removeChild(m.baseVideoPlaylists)
        m.baseVideoPlaylists = invalid
    end if
    m.baseKind = "home"
    m.activeNode = invalid
    m.onStub = false
    m.gateOpen = false
    m.gatePicked = false
    m.gateGroup.visible = false
    closeProfileSheet()
    closeCred()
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
    if sel = invalid or rkType(sel) <> "roAssociativeArray" then return
    dest = ""
    if sel.DoesExist("dest") then dest = sel.dest
    if dest = "Profile"
        ' Android opens the profile sheet: a modal over the
        ' current page, not a destination — the shell's
        ' current destination (and the sidebar's selection)
        ' stays where it was, and Back from it returns to
        ' the page the user was on.
        openProfileSheet()
        return
    end if
    if dest = "Home"
        m.currentDest = { dest: "Home", id: "", mediaType: "" }
        showHomeScreen()
    else if dest = "Search"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showSearchBase()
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
    else if dest = "VideoPlaylists"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showVideoPlaylistsBase()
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
    else if dest = "Downloads"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showDownloadsBase("devices")
    else if dest = "AdminUsers"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showDownloadsBase("admin")
    else if dest = "Settings"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showSettingsBase("")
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
    if req = invalid or rkType(req) <> "roAssociativeArray" then return
    dest = ""
    if req.DoesExist("destination") then dest = req.destination
    idStr = ""
    if req.DoesExist("id") then idStr = req.id
    if req.DoesExist("replaceCurrent") and req.replaceCurrent = true
        ' the emitter asked to be replaced (UnownedTitle's
        ' owned redirect: Android's onReplace): pop it
        ' before the destination pushes
        if m.screenStack.Count() > 0 and rkSameNode(m.screenStack[m.screenStack.Count() - 1].node, node)
            popScreen()
        end if
    end if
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
    else if dest = "PersonDetail"
        pushPerson(req)
    else if dest = "ShareDetail"
        pushShare(req)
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
    else if dest = "Search"
        m.currentDest = { dest: "Search", id: "", mediaType: "" }
        showSearchBase()
        applySidebarModel()
        focusContent()
    else if dest = "SearchQuery"
        ' a notification's search route with its query:
        ' the query rides into the base's start (it wins
        ' over the session and resets the filter), so
        ' the base searches once with it
        q = ""
        if req.DoesExist("query") then q = req.query
        m.currentDest = { dest: "Search", id: "", mediaType: "" }
        showSearchBase(q)
        applySidebarModel()
        focusContent()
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
    else if dest = "Settings"
        ' the notifications gear / a notification-settings
        ' route: the Settings base, on the Notifications
        ' category when the route asked for it
        section = ""
        if req.DoesExist("section") then section = req.section
        m.currentDest = { dest: "Settings", id: "", mediaType: "" }
        showSettingsBase(section)
        applySidebarModel()
        focusContent()
    else if dest = "Downloads"
        m.currentDest = { dest: "Downloads", id: "", mediaType: "" }
        showDownloadsBase("devices")
        applySidebarModel()
        focusContent()
    else if dest = "AdminUsers"
        m.currentDest = { dest: "AdminUsers", id: "", mediaType: "" }
        showDownloadsBase("admin")
        applySidebarModel()
        focusContent()
    else if dest = "CustomizeHome"
        ' Settings' Customize button: Home with the layout
        ' editor open (PlayerSettingsScreen's onCustomizeHome)
        m.currentDest = { dest: "Home", id: "", mediaType: "" }
        ensureHome()
        if m.homeScreen <> invalid then m.homeScreen.openEditorInitially = true
        showHomeScreen()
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
    else if dest = "VideoPlaylists"
        m.currentDest = { dest: "VideoPlaylists", id: "", mediaType: "" }
        showVideoPlaylistsBase()
        applySidebarModel()
        focusContent()
    else if dest = "CollectionDetail"
        pushCollection(req)
    else if dest = "WatchPartyCreate"
        pushPartyStart(req)
    else if dest = "WatchPartyRoom"
        pushPartyRoom(idStr)
    else if dest = "UnownedTitle"
        pushUnowned(req)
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
    ' The payload is Android's ActivePlayable, startIntent
    ' included (docs/pages/player.md): the player milestone
    ' hands it to the PlayerScreen, a normal stack push, so
    ' closing the player returns to this screen with its
    ' focus intact.
    pushPlayer(req)
end sub

' The PlayerScreen for a play request. One instance lives
' on the stack at a time; a request that arrives while it
' is already the top screen (a hand-off the open player
' itself surfaces) restarts it with the new request. The
' sidebar hides while the player is up — Android's video
' overlay and now-playing surface cover the rail too.
sub pushPlayer(req as object)
    if m.playerScreen <> invalid and isLiveScreen(m.playerScreen)
        if m.screenStack.Count() > 0 and rkSameNode(m.screenStack[m.screenStack.Count() - 1].node, m.playerScreen)
            m.playerScreen.playRequest = req
            return
        end if
    end if
    ply = CreateObject("roSGNode", "PlayerScreen")
    if ply = invalid then return
    ply.visible = false
    ply.themeData = m.theme
    ply.settingsData = m.shellSettings
    ply.playRequest = req
    msPlaceScreen(ply)
    m.contentRoot.appendChild(ply)
    ply.observeField("deviceRevoked", "onScreenRevoked")
    ply.observeField("playerClosed", "onPlayerClosed")
    m.playerScreen = ply
    if m.sidebar <> invalid then m.sidebar.visible = false
    pushScreen(ply, "player")
    ply.callFunc("startPlayer")
    focusContent()
end sub

sub onPlayerClosed(event as object)
    node = invalid
    if event <> invalid then node = event.getRoSGNode()
    if node = invalid or not rkSameNode(node, m.playerScreen) then return
    if node.playerClosed <> true then return
    if m.screenStack.Count() > 0 and rkSameNode(m.screenStack[m.screenStack.Count() - 1].node, node)
        popScreen()
    end if
end sub

sub handleDeepLink(args as dynamic)
    ' A pairing link delivered with the launch — the Roku
    ' analogue of Android MainActivity.takeLink, which takes a
    ' soulsync://pair ACTION_VIEW intent. The link rides the
    ' standard deep-link slot (contentId) or a "pair" launch
    ' parameter (an ECP launch can carry either).
    raw = ""
    if rkType(args) = "roAssociativeArray"
        if args.DoesExist("pair") and (rkType(args.pair) = "String" or rkType(args.pair) = "roString")
            raw = args.pair
        end if
        if raw = "" and args.DoesExist("contentId") and (rkType(args.contentId) = "String" or rkType(args.contentId) = "roString")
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
                print "SoulSync: pairing link problem: "; pbScrubCt(parsed.message)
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
    ' The args are logged scrubbed: a launch argument can
    ' carry an address, and a ?ct= value is a credential
    ' (pbScrubCt cuts it) — raw args never reach print.
    print "SoulSync: deep link "; msScrubbedArgs(args)
end sub

' Launch args as a log-safe string: string values only,
' each passed through pbScrubCt (playerlogic) so any
' token an address carries is cut before it prints.
function msScrubbedArgs(args as dynamic) as string
    if rkType(args) <> "roAssociativeArray" then return ""
    out = ""
    for each k in args
        v = args[k]
        if rkType(v) = "String" or rkType(v) = "roString"
            if out <> "" then out = out + " "
            out = out + k + "=" + pbScrubCt(v)
        end if
    end for
    return out
end function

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
    if m.credOpen then return credKey(key)
    if m.gateOpen then return gateKey(key)
    if m.sheetOpen then return sheetKey(key)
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

' every screen's artwork posters read these (rkArt, nodeutil.brs): the
' server whose image routes get the device token, and the token
sub rkPublishArtAccess(base as string, token as string)
    if not m.global.hasField("rkBase") then m.global.addFields({ rkBase: "", rkToken: "" })
    m.global.rkToken = token
    m.global.rkBase = base
end sub

' a screen redrawn at android's own geometry (2 px per dp, full bleed under
' the floating sidebar) sits at the frame's origin; the rest keep the old
' 300 px sidebar zone until their own pass
sub msPlaceScreen(node as object)
    if node = invalid then return
    full = { HomeScreen: true }
    if full.DoesExist(node.subtype())
        node.translation = [0, 0]
    else
        node.translation = [300, 0]
    end if
end sub
