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
    m.guideWarmTimer = invalid
    m.guideWarmPending = false
    m.launchTold = false
    m.launchAsking = false
    m.linkPlace = invalid
    ' the session's one video catalog (CatalogStoreTask.xml): Home and
    ' the library pages ask it instead of fetching + decoding their own
    m.catalogStore = CreateObject("roSGNode", "CatalogStoreTask")
    if m.catalogStore <> invalid
        m.top.appendChild(m.catalogStore)
        m.catalogStore.control = "RUN"
        if not m.global.hasField("catalogStore") then m.global.addFields({ catalogStore: m.catalogStore })
        m.global.catalogStore = m.catalogStore
    end if
    ' a video is playing or filling its buffer: the guide's
    ' background build waits for it (UtilityBuildTask)
    if not m.global.hasField("leftRun") then m.global.addFields({ leftRun: { at: 0&, running: false } })
    if not m.global.hasField("videoBusy") then m.global.addFields({ videoBusy: false })
    ' the sides off for the server (soulsync #2783): screens read it to
    ' skip calls into a side that's off (sdGlobalOff)
    if not m.global.hasField("sidesOff") then m.global.addFields({ sidesOff: {} })
    ' the friend's place being visited (vaultPlaceBase); id 0 is home. never
    ' saved: the channel always starts on your own server
    if not m.global.hasField("visit") then m.global.addFields({ visit: { id: 0, name: "" } })
    m.visit = invalid
    m.friends = []
    m.sidebar = m.top.findNode("sidebar")
    m.contentRoot = m.top.findNode("contentRoot")
    m.sessionHost = m.top.findNode("sessionHost")
    m.miniGroup = m.top.findNode("miniGroup")
    ' the parked-session (mini player) state: playerParked
    ' while a PlayerScreen lives under sessionHost with its
    ' session running; miniInfo is its last published
    ' sessionInfo snapshot; the bar's focus model mirrors
    ' the exit confirm's (real focus on the stop groups,
    ' miniIdx tracked through the card's focusedChild)
    m.playerParked = false
    m.miniInfo = invalid
    m.musicOn = false ' music plays that songs can be added to (tellMusicPlaying)
    m.miniCard = invalid
    m.miniStops = []
    m.miniIdx = 0
    m.miniFocused = false
    m.miniFocusSrc = ""
    ' the mini bar's persistent nodes (built once by
    ' buildMiniBar, repainted in place by paintMiniBar):
    ' the card's structure never wipes, so a repaint can
    ' never destroy the stop that holds focus
    m.miniBgNode = invalid
    m.miniRingNode = invalid
    m.miniCoverGroup = invalid
    m.miniCoverFill = invalid
    m.miniCoverRing = invalid
    m.miniCoverPoster = invalid
    m.miniTitleLbl = invalid
    m.miniSubLbl = invalid
    m.miniToggleGroup = invalid
    m.miniToggleBg = invalid
    m.miniToggleIcon = invalid
    m.miniNextGroup = invalid
    m.miniNextBg = invalid
    m.miniNextIcon = invalid
    m.miniStopGroup = invalid
    m.miniStopBg = invalid
    m.miniStopIcon = invalid
    m.miniProgTrack = invalid
    m.miniProgFill = invalid
    m.miniArtUri = ""
    m.pairingScreen = m.top.findNode("pairingScreen")
    m.exitGroup = m.top.findNode("exitConfirm")
    m.exitBody = m.top.findNode("exitBody")
    m.exitBuilt = false
    m.exitStayBtn = invalid
    m.exitExitBtn = invalid
    m.exitStayBg = invalid
    m.exitStayLabel = invalid
    m.exitExitBg = invalid
    m.exitExitLabel = invalid
    m.exitStayRing = invalid
    m.exitExitRing = invalid
    m.sheetGroup = m.top.findNode("profileSheet")
    m.sheetPanel = m.top.findNode("sheetPanel")
    m.sheetRows = m.top.findNode("sheetRows")
    m.gateGroup = m.top.findNode("profileGate")
    m.gateBg = m.top.findNode("gateBg")
    m.gateRows = m.top.findNode("gateRows")
    m.gateBackdropGroup = m.top.findNode("gateBackdrop")
    m.credGroup = m.top.findNode("credOverlay")
    m.credBody = m.top.findNode("credBody")
    m.credHeading = invalid
    m.credErrorLabel = invalid
    m.credKeyboard = m.top.findNode("credKeyboard")
    m.credBox = msTextBox(m.credKeyboard)
    if m.credBox <> invalid then m.credBox.secureMode = true
    m.credSubmitBtn = invalid
    m.credSubmitBg = invalid
    m.credSubmitRing = invalid
    m.credSubmitLabel = invalid
    m.homeScreen = invalid
    m.stubScreen = invalid
    m.guideWarmKicked = false
    m.baseLibrary = invalid
    m.baseMusic = invalid
    m.baseUtility = invalid
    m.baseDownloads = invalid
    m.baseSettings = invalid
    m.baseVideoPlaylists = invalid
    m.baseSocial = invalid
    ' PartyStartPoints (WatchPartyText.kt): this
    ' device's remembered start point per party, held by
    ' the shell the way Android's object holds it
    m.partyStartPoints = {}
    m.screenStack = []
    ' how often something was played over the pages (msCatchUp)
    m.playedCount = 0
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
    m.sheetNodes = []
    m.sheetIdx = 0
    m.sheetCredFor = invalid
    m.sheetPin = ""
    m.sheetServerName = ""
    m.sheetLookupId = ""
    m.gateOpen = false
    m.gatePicked = false
    m.gateMode = "loading"
    m.gateProfiles = []
    m.gateIdx = 0
    m.gateTiles = []
    m.gateTileParts = []
    m.gateRowGroup = invalid
    m.gateRowShift = 0
    m.gatePinKeys = []
    m.gatePinParts = []
    m.gatePinIdx = 0
    m.gatePinPill = invalid
    m.gatePinPillParts = invalid
    m.gatePinOnPill = false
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

    ' the motion engine (animlogic.brs, docs/motion-study.md)
    anInit()
    m.anTimer.observeField("fire", "anTimerFired")
    m.navOutNode = invalid
    m.gateTitleEntered = false
    m.gateTilesEntered = false
    m.gatePinLenSeen = 0
    m.gatePinErrSeen = ""
    m.gatePinSlots = invalid
    m.gatePinDiscs = []

    m.sidebar.observeField("selectedDestination", "onDestinationSelected")
    m.sidebar.observeField("railToggled", "onRailToggled")
    m.pairingScreen.observeField("paired", "onPairingCompleted")
    saverInit()

    m.pairingScreen.observeField("demoAsked", "startDemo")
    if isPaired()
        showShell()
    else if vaultDemoKept()
        startDemo()
    else
        showPairing()
    end if
end sub

function isPaired() as boolean
    if vaultDemoOn() then return true
    sec = CreateObject("roRegistrySection", "soulsync")
    token = sec.read("device_token")
    return token <> invalid and token <> ""
end function

' ------------------------------------------------------------ shell state

' Every profile-scoped shell value at its fresh-profile
' default (Android's: green-accent defaults aside, the
' sidebar starts with "SoulSync", no order, no badges).
sub resetShellState()
    m.guideWarmKicked = false
    m.shellSettings = hmDefaultSettings()
    m.theme = thDefaultTheme()
    if m.background <> invalid then m.background.color = m.theme.bg
    m.serverPrefs = { name: "", sidebar_order: [], sidebar_hidden: [] }
    m.libraries = []
    m.isAdmin = false
    m.isGuest = false
    m.watchingCount = 0
    m.notifyCount = 0
    ' friends and the playlist catalog: the server says so with the settings
    m.socialOn = false
    m.asksCount = 0
    m.profileName = ""
    m.profileId = ""
    m.baseUrl = ""
    m.avatarUrl = ""
    m.serverName = "SoulSync"
    m.weather = invalid
    m.weatherLabel = ""
    m.settingsAttempt = 0
    m.profilesTried = false
    publishSidesOff({})
end sub

' the shell's off sides, for the sidebar (modelData) and the screens
' (m.global.sidesOff)
sub publishSidesOff(off as object)
    m.sidesOff = off
    if m.global.hasField("sidesOff") then m.global.sidesOff = off
end sub

sub showPairing()
    launchAsks()
    m.weatherTimer.control = "stop"
    m.sidebar.visible = false
    m.pairingScreen.visible = true
    m.pairingScreen.setFocus(true)
    m.focusTarget = "pairing"
end sub

sub onPairingCompleted()
    ' the profile was just picked while pairing: who's watching
    ' asking again straight after read as a second sign-in
    ' (android MainActivity onPaired sets pickedThisLaunch the same way)
    if m.pairingScreen.paired = true
        m.gatePicked = true
        showShell()
    end if
end sub

sub showShell()
    m.pairingScreen.visible = false
    ' The "Who's watching?" gate (ProfileGate.shouldShow):
    ' until a profile is picked this launch, a paired
    ' device stands at the gate instead of the shell,
    ' unless Settings' "Sign in automatically" is on.
    record = vaultLoad()
    if record <> invalid
        lid = record.lookup_id
        how = pfLaunch(m.gatePicked, dpAutoSignIn(lid), record.profile_id, dpPinSkippedFor(lid), dpOpenProfile(lid))
        if how <> "in"
            m.gateLast = ""
            if how = "last" then m.gateLast = record.profile_id
            beginGate(record)
            return
        end if
    end if
    proceedShell()
end sub

' main.brs, once the scene is on screen. A focus call made in
' init() does not survive that on a real Roku: a launch that
' went straight to Home left the remote dead.
sub shown()
    if m.focusTarget = "content" then focusContent()
end sub

sub proceedShell()
    m.pairingScreen.visible = false
    m.sidebar.visible = true
    ' before home: it draws its saved rows at once, and their pictures want
    ' the sign-in. it came after, so they stayed black until the whole
    ' library was in, 15 seconds on a big one
    record = vaultLoad()
    if record <> invalid
        base = record.last_working_base_url
        while right(base, 1) = "/"
            base = left(base, len(base) - 1)
        end while
        rkPublishArtAccess(base, record.device_token)
        kept = thKeptColours(record.profile_id)
        if kept <> invalid
            m.shellSettings.accent_color = kept.accent_color
            m.shellSettings.canvas_theme = kept.canvas_theme
            applyShellTheme()
        end if
    end if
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
    openLinked()
end sub

' roku measures how long a launch takes: from the start until home's rows are
' on screen, without the time somebody spends pairing or picking a profile
sub launchAsks()
    if m.launchTold or m.launchAsking then return
    m.launchAsking = true
    m.top.signalBeacon("AppDialogInitiate")
end sub

sub launchDone()
    if m.launchTold then return
    if m.launchAsking then m.top.signalBeacon("AppDialogComplete")
    m.launchTold = true
    m.launchAsking = false
    m.top.signalBeacon("AppLaunchComplete")
end sub

' the title a link from Roku asked for (linklogic.brs), once there's a shell to
' open it in: before that it waits for the pairing or the profile
sub openLinked()
    place = m.linkPlace
    if place = invalid or m.homeScreen = invalid or m.gateOpen = true or not isPaired() then return
    m.linkPlace = invalid
    if m.saverOpen = true then closeSaver()
    teardownPlayer()
    if m.baseKind <> "home" or m.screenStack.Count() > 0
        m.currentDest = { dest: "Home", id: "", mediaType: "" }
        showHomeScreen()
        applySidebarModel()
    end if
    pushDetail(place.kind, place.id, place.season, 0, place.episode, place.play)
end sub

' no such title: home is what's left
sub onLinkNotHere(event as object)
    n = m.screenStack.Count()
    if n > 0 and rkSameNode(m.screenStack[n - 1].node, event.getRoSGNode()) then popScreen()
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
    ' the parked session dies with the profile (no audio
    ' leaks across profiles); an on-stack player is dropped
    ' by clearStack below, as before
    teardownPlayer()
    m.shellEpoch = m.shellEpoch + 1
    keepSettings = m.shellSettings
    keepPrefs = m.serverPrefs
    keepWatching = m.watchingCount
    keepNotify = m.notifyCount
    keepServerName = m.serverName
    keepSidesOff = m.sidesOff
    resetShellState()
    publishSidesOff(keepSidesOff)
    m.shellSettings = keepSettings
    m.serverPrefs = keepPrefs
    m.watchingCount = keepWatching
    m.notifyCount = keepNotify
    m.serverName = keepServerName
    m.currentDest = { dest: "Home", id: "", mediaType: "" }
    m.onStub = false
    clearStack()
    dropKeptPages("")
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
    if m.baseSocial <> invalid then m.baseSocial.themeData = m.theme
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
    fireShellApi("sbFriends", "/api/friends")
    if m.visit <> invalid
        fireShellApi("sbShared", "/api/friends/" + m.visit.id.toStr() + "/api/player/shared")
        fireShellApi("sbCopies" + m.visit.id.toStr(), vtCopyPath(m.visit.id))
    end if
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
    fireShellApi("sbSides", "/api/sides")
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
    task.home = true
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
    code = task.httpCode
    m.top.removeChild(task)
    if tag = "sbSides"
        onSidesResult(outcome, code, data, epoch)
        return
    end if
    m.shellCode = code
    onShellApiResult(tag, outcome, data, epoch)
end sub

' GET /api/sides landed: a side off for the server leaves the sidebar.
' an old server or a failed call never hides anything (sdOffAfter)
sub onSidesResult(outcome as string, code as integer, data as dynamic, epoch as integer)
    if epoch <> m.shellEpoch then return
    off = sdOffAfter(m.sidesOff, outcome, code, data)
    if sdSameOff(off, m.sidesOff) then return
    publishSidesOff(off)
    applySidebarModel()
end sub

sub onShellApiResult(tag as string, outcome as string, data as dynamic, epoch as integer)
    ' An outcome from a superseded epoch (a profile switch
    ' or a revocation landed while the call was in flight)
    ' is dropped whole — Android's effects are cancelled
    ' and restarted on the same events.
    if epoch <> m.shellEpoch then return
    if tag = "cityBoards"
        if outcome = "success" and m.saverOpen
            cards = []
            seen = {}
            for each row in hmParseContinueItems(data)
                if not row.finished and row.meta <> invalid
                    title = row.meta.parentTitle
                    if title = "" then title = row.meta.title
                    url = hmResolveArtwork(m.baseUrl,row.meta.backdrop)
                    if url = "" then url = hmResolveArtwork(m.baseUrl,row.meta.artwork)
                    if title <> "" and url <> "" and seen[title] = invalid
                        cards.Push({title:title,url:url})
                        seen[title] = true
                    end if
                end if
                if cards.Count() = 6 then exit for
            end for
            m.saver.boards = cards
        end if
        return
    end if
    if tag = "sbSettings"
        if outcome = "success"
            m.shellSettings = hmParseSettings(data)
            thKeepColours(m.profileId, m.shellSettings)
            applyShellTheme()
            m.socialOn = soOpen(data)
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
    if tag = "sbFriends"
        if outcome = "success"
            m.friends = sbParseFriends(data)
            ' no longer linked, or not yours to visit any more
            if m.visit <> invalid and friendById(m.visit.id) = invalid
                visitPlace(invalid, invalid)
                return
            end if
            if m.sheetOpen and m.sheetLoaded and m.sheetCredFor = invalid then renderSheet()
        end if
        return
    end if
    ' what this friend lets an admin copy: only for the visit that asked
    if left(tag, 8) = "sbCopies"
        if m.visit = invalid or tag <> "sbCopies" + m.visit.id.toStr() then return
        if outcome = "success" then m.global.visit = { id: m.visit.id, name: m.visit.name, copies: vtCopyKinds(data) }
        return
    end if
    if tag = "sbShared"
        if m.visit = invalid then return
        if outcome = "success"
            m.visit = sbVisitWith(m.visit, data)
            applySidebarModel()
            if m.visit.movies or m.visit.tv or m.visit.music then return
            showVisitProblem(m.visit.name + " isn't sharing anything with you right now.")
        else if outcome = "http_error" and (m.shellCode = 404 or m.shellCode = 403)
            ' they answered: nothing is shared with this server or this profile
            showVisitProblem(m.visit.name + " isn't sharing anything with you right now.")
        else
            showVisitProblem(m.visit.name + " isn't answering right now.")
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
                if m.saverOpen then cityWeather()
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
    if m.saverOpen then fireShellApi("cityBoards","/api/player/continue?limit=30")
    ' SidebarSkyUpdater's loop: the weather (and with it
    ' the holiday on the label) stays fresh while the
    ' player is open; the label is recomputed on each
    ' landing, since the location's date rolls over too.
    if m.weather <> invalid
        m.weatherLabel = sbWeatherLabel(m.weather, CreateObject("roDateTime").AsSeconds())
        applySidebarModel()
    end if
    fireShellApi("sbWeather", "/api/weather")
    ' an admin may turn a side off or on while the channel is open
    fireShellApi("sbSides", "/api/sides")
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
        visit: sidebarVisit(),
        watchingCount: m.watchingCount,
        notifyCount: m.notifyCount,
        social: m.socialOn,
        asksCount: m.asksCount,
        profileName: m.profileName,
        avatarUrl: m.avatarUrl,
        serverName: placeName(),
        weatherLabel: m.weatherLabel,
        weather: m.weather,
        railHidden: m.railHidden,
        current: m.currentDest,
        sidesOff: m.sidesOff,
        demo: vaultDemoOn()
    }
    ' the guide reserves the rail's gutter itself
    ' (PlayerShell's content padding): push the same
    ' state to the utility screen, base or stacked
    if m.baseUtility <> invalid then m.baseUtility.railHidden = m.railHidden
    for each entry in m.screenStack
        if entry.node.subtype() = "UtilityScreen" then entry.node.railHidden = m.railHidden
    end for
end sub

' ------------------------------------------------------------ friends' places

function friendById(id as integer) as dynamic
    for each f in m.friends
        if f.id = id then return f
    end for
    return invalid
end function

function placeName() as string
    if m.visit <> invalid then return m.visit.name
    return m.serverName
end function

function sidebarVisit() as dynamic
    if m.visit = invalid then return invalid
    return { name: m.visit.name, home: m.serverName, movies: m.visit.movies, tv: m.visit.tv, music: m.visit.music }
end function

' nothing at a friend's can be kept, rated, sent or asked for: their pages
' show what a guest's do
function personalOff() as boolean
    return m.isGuest or m.visit <> invalid
end function

' go to a friend's place ({id, name}), or home (invalid). what's playing
' ends first, so its place is saved where it came from; then every page
' starts over at the new address, as on a profile switch. page: a title to
' open there ({destination, id}), or invalid
sub visitPlace(friend as dynamic, page as dynamic)
    teardownPlayer()
    clearStack()
    if friend = invalid
        m.visit = invalid
        m.global.visit = { id: 0, name: "" }
    else
        m.visit = { id: friend.id, name: friend.name, movies: false, tv: false, music: false }
        m.global.visit = { id: friend.id, name: friend.name }
    end if
    refreshShell()
    ensureHome()
    if m.homeScreen <> invalid then m.homeScreen.callFunc("reloadHome")
    if page <> invalid
        if page.destination = "MovieDetail"
            pushDetail("movie", page.id, -1, 0, 0)
        else
            pushDetail("show", page.id, -1, 0, 0)
        end if
    end if
    focusContent()
end sub

' the friend didn't answer, or shares nothing with you: said, with a way on
sub showVisitProblem(text as string)
    if m.top.dialog <> invalid then return
    dlg = CreateObject("roSGNode", "StandardMessageDialog")
    if dlg = invalid then return
    dlg.title = m.visit.name
    dlg.message = [text]
    dlg.buttons = ["Try again", "Back to " + m.serverName]
    dlg.observeField("buttonSelected", "onVisitProblemButton")
    dlg.observeField("wasClosed", "onVisitProblemClosed")
    m.top.dialog = dlg
end sub

sub onVisitProblemButton()
    dlg = m.top.dialog
    if dlg = invalid then return
    picked = dlg.buttonSelected
    dlg.close = true
    if picked = 1 or m.visit = invalid
        visitPlace(invalid, invalid)
    else
        visitPlace({ id: m.visit.id, name: m.visit.name }, invalid)
    end if
end sub

sub onVisitProblemClosed()
    focusContent()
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
    home.observeField("miniAction", "onHomeMiniAction")
    home.observeField("drawn", "launchDone")
    m.homeScreen = home
    ' a session parked before Home existed (a play straight
    ' from a cold start's first screen) reserves its HUD room
    applyMiniHome()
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
'
' Page transition (PlayerShell.kt:815-820, the shell's
' AnimatedContent): the incoming page fades in over
' 220 ms while swelling from 0.985 of itself over 240 ms;
' the outgoing page fades out over 140 ms and only then
' hides. The incoming page is visible — and focusable —
' from the first frame; focus never waits on the motion.
sub activateNode(node as object)
    prev = m.activeNode
    sameNode = false
    if prev <> invalid and node <> invalid then sameNode = prev.isSameNode(node)
    if prev <> invalid and node <> invalid and not sameNode
        ' an earlier page still fading out is done hiding NOW
        if m.navOutNode <> invalid and not m.navOutNode.isSameNode(prev)
            anSnap(m.navOutNode, "opacity", 1.0)
            m.navOutNode.visible = false
            m.navOutNode = invalid
        end if
        m.navOutNode = prev
        anFade(prev, 0.0, 140.0, "navout")
        node.scaleRotateCenter = [960, 540]
        node.opacity = 0.0
        node.scale = [0.985, 0.985]
        node.visible = true
        anFade(node, 1.0, 220.0)
        anAdd({ node: node, field: "scale", from: [0.985, 0.985], to: [1.0, 1.0], dur: 240.0, delay: 0.0, ease: "fosi", tag: "", mode: "tween" })
    else
        if prev <> invalid and not sameNode then prev.visible = false
        if node <> invalid then node.visible = true
    end if
    m.activeNode = node
    ' the guide's warm trigger hangs off Home's hide —
    ' the one funnel every navigation away passes
    if prev <> invalid and node <> invalid and m.homeScreen <> invalid and prev.isSameNode(m.homeScreen) and not node.isSameNode(m.homeScreen) then scheduleGuideWarm()
    ' any page change pushes a pending warm back: it waits for a quiet
    ' moment instead of landing on the page just opened
    if m.guideWarmPending then scheduleGuideWarm()
end sub

' the warm is seconds of fetching and scheduling (934 channels on
' Boulder's server): fired on the first Home hide it ran alongside
' whatever page was opening (a movie, Movies, a show) and made that
' page the slow one. it now waits for 12 s with no page change, and
' never runs under playback (Dec 12 2026)
sub scheduleGuideWarm()
    if m.guideWarmKicked then return
    if m.guideWarmTimer = invalid
        m.guideWarmTimer = CreateObject("roSGNode", "Timer")
        m.guideWarmTimer.duration = 12
        m.guideWarmTimer.repeat = false
        m.guideWarmTimer.observeField("fire", "onGuideWarmTimer")
        m.top.appendChild(m.guideWarmTimer)
    end if
    m.guideWarmPending = true
    m.guideWarmTimer.control = "stop"
    m.guideWarmTimer.control = "start"
end sub

sub onGuideWarmTimer()
    if not m.guideWarmPending or m.guideWarmKicked then return
    node = m.activeNode
    ' Search already schedules channels for live matches.
    if node <> invalid and (node.subtype() = "PlayerScreen" or node.subtype() = "SearchScreen")
        m.guideWarmTimer.control = "start"
        return
    end if
    if m.playerParked
        m.guideWarmTimer.control = "start"
        return
    end if
    m.guideWarmPending = false
    kickGuideWarm()
end sub

' activateNode without the page transition: the incoming
' node becomes the active node at its rest state — no
' fade-in, no scale swell, no fade-out flight on the
' outgoing node. For the changes of the active page that
' are not navigations: the parked player handing its stage
' back (parkPlayer) — the page beneath never hid, the
' player only covered it, so there is nothing to "enter",
' and Android's sheet dismissal does not re-animate the
' page under it. A flight still running ON the incoming
' node is ended at its rest values first: it may be the
' nav-out node of the player's own entrance (parked within
' 140 ms of the player opening), and an un-snapped fade
' would land it at opacity 0 with the navout handler
' refusing to restore it (it IS the active node by then).
sub activateNodeSilent(node as object)
    if node = invalid then return
    if m.navOutNode <> invalid and m.navOutNode.isSameNode(node)
        anSnap(m.navOutNode, "opacity", 1.0)
        m.navOutNode = invalid
    end if
    anSnap(node, "opacity", 1.0)
    anSnap(node, "scale", [1.0, 1.0])
    node.visible = true
    m.activeNode = node
end sub

sub anTimerFired()
    tags = anStep()
    for each t in tags
        anHandleDone(t)
    end for
end sub

' Tween completions the shell acts on: a faded-out surface
' hides only when its flight lands (a reopen cancels the
' tween, so a stale tag can never hide a live surface).
sub anHandleDone(tag as string)
    if tag = "navout"
        if m.navOutNode <> invalid
            if m.activeNode = invalid or not m.navOutNode.isSameNode(m.activeNode)
                m.navOutNode.visible = false
                m.navOutNode.opacity = 1.0
            end if
            m.navOutNode = invalid
        end if
    else if tag = "sheetout"
        if not m.sheetOpen and m.sheetGroup <> invalid then m.sheetGroup.visible = false
    else if tag = "credout"
        if not m.credOpen and m.credGroup <> invalid
            m.credGroup.visible = false
            m.credGroup.opacity = 1.0
        end if
    else if tag = "exitout"
        if not m.exitOpen and m.exitGroup <> invalid
            m.exitGroup.visible = false
            m.exitGroup.opacity = 1.0
        end if
    end if
end sub

' GuidePreload.warm's trigger, ported: Android warms the
' guide from the shell once Home has loaded, with Home on
' screen. DIVERGENCE (forced, memory): the port's Home
' keeps its decoded catalog resident on its own task
' thread while visible, and a guide build peaks ~247 MB —
' the two together were measured at the 276 MB channel
' limit (EXIT_CHANNEL_MEM_LIMIT_FG, Dec 11 2026), and a
' decoded catalog cannot cross task threads without a
' deep copy, so the catalogs can never be shared the way
' Android's HomeWarmCache/GuideWarmCache share one. The
' warm therefore fires on the FIRST Home-hide instead —
' the moment Home releases its catalog, which is exactly
' the memory shape a guide open has today. Once per
' shell (a profile switch resets the latch with the
' shell state; the utility component it warms dies with
' the switch, so the new profile warms its own).
sub kickGuideWarm()
    if m.guideWarmKicked then return
    ' heading into the utility screen for another mode
    ' doesn't count: that visit's own reset would cancel
    ' the warm's fetches anyway — leave the latch for a
    ' later hide
    if m.baseUtility <> invalid and m.activeNode <> invalid and m.activeNode.isSameNode(m.baseUtility) and m.baseUtility.mode <> "guide" then return
    m.guideWarmKicked = true
    ensureUtilityBase()
    if m.baseUtility = invalid then return
    m.baseUtility.callFunc("warmGuide")
end sub

' the pages that stay alive behind the others, by what m.baseKind
' calls them
function keptPages() as object
    return {
        library: "baseLibrary", music: "baseMusic", listening: "baseListening",
        utility: "baseUtility", downloads: "baseDownloads", settings: "baseSettings",
        search: "baseSearch", videoplaylists: "baseVideoPlaylists", social: "baseSocial"
    }
end function

' lets them go, all but one. each is made again when it's opened
function dropKeptPages(keep as string) as integer
    gone = 0
    pages = keptPages()
    for each kind in pages
        page = m[pages[kind]]
        if kind <> keep and page <> invalid
            m.contentRoot.removeChild(page)
            m[pages[kind]] = invalid
            gone = gone + 1
        end if
    end for
    return gone
end function

' main.brs passes on roku's word that the memory runs full. the page
' somebody is on and what plays are never touched
function memoryTight(percent as integer) as boolean
    todo = mlStep(percent, m.memoryAt)
    m.memoryAt = percent
    if not todo.pages and not todo.catalog then return false
    gone = 0
    if todo.pages then gone = dropKeptPages(m.baseKind)
    if todo.catalog and m.catalogStore <> invalid then m.catalogStore.request = { id: "memory", op: "release" }
    print "[memory] "; percent; "% full, let go of "; gone; " pages, catalog "; todo.catalog
    return true
end function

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
    if m.baseKind = "social" and m.baseSocial <> invalid then return m.baseSocial
    if m.baseKind = "stub" and m.stubScreen <> invalid then return m.stubScreen
    return m.homeScreen
end function

sub clearStack()
    while m.screenStack.Count() > 0
        entry = m.screenStack.Pop()
        m.contentRoot.removeChild(entry.node)
        if entry.kind = "player"
            m.playerScreen = invalid
            tellMusicPlaying()
            if m.sidebar <> invalid then m.sidebar.visible = true
        end if
        if entry.kind = "share" then m.shareScreen = invalid
    end while
end sub

sub pushScreen(node as object, kind as string)
    if not node.hasField("playedSeen") then node.addField("playedSeen", "integer", false)
    node.playedSeen = m.playedCount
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
        tellMusicPlaying()
        if m.sidebar <> invalid then m.sidebar.visible = true
    end if
    if entry.kind = "share" then m.shareScreen = invalid
    activateNode(activeScreenNode())
    msCatchUp()
    focusContent()
end sub

' Something was played: every title page open under the
' player is out of date from here on.
sub msPlayed()
    m.playedCount = m.playedCount + 1
end sub

' The page that's back in sight asks the server again when
' something was played since it opened or last asked.
sub msCatchUp()
    node = activeScreenNode()
    if node = invalid then return
    kind = node.subtype()
    if kind <> "DetailScreen" and kind <> "ListeningDetailScreen" then return
    if not node.hasField("playedSeen") or node.playedSeen = m.playedCount then return
    node.playedSeen = m.playedCount
    node.callFunc("playedSince")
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
    if m.baseSocial <> invalid then m.baseSocial.visible = false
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
    if m.baseSocial <> invalid then m.baseSocial.visible = false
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
    if m.baseSocial <> invalid then m.baseSocial.visible = false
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
        mus.musicPlaying = m.musicOn
        m.baseMusic = mus
        applyMiniHome()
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
    if m.baseSocial <> invalid then m.baseSocial.visible = false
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
    if m.baseSocial <> invalid then m.baseSocial.visible = false
    if m.homeScreen <> invalid then m.homeScreen.visible = false
    m.baseKind = "listening"
    m.onStub = false
    m.baseListening.kind = kind
    m.baseListening.guestFlag = personalOff()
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
' The one UtilityScreen instance, created on first use
' (a sidebar destination or the guide warm kick). The
' guide's warm cache lives inside it, so it is created
' once per shell and reused.
sub ensureUtilityBase()
    if m.baseUtility <> invalid then return
    utl = CreateObject("roSGNode", "UtilityScreen")
    if utl = invalid then return
    utl.visible = false
    msPlaceScreen(utl)
    m.contentRoot.appendChild(utl)
    utl.observeField("deviceRevoked", "onScreenRevoked")
    utl.observeField("navigateRequest", "onNavigateEvent")
    utl.observeField("playRequest", "onPlayEvent")
    utl.observeField("overlayOpen", "onUtilityOverlay")
    m.baseUtility = utl
    applyMiniHome()
end sub

sub onUtilityOverlay(ev as object)
    open = ev.getData()
    if m.sidebar <> invalid then m.sidebar.visible = not open
    if m.clockGroup <> invalid then m.clockGroup.visible = not open
end sub

sub showUtilityBase(mode as string)
    ensureUtilityBase()
    if m.baseUtility = invalid
        showHomeScreen()
        return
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
    if m.baseSocial <> invalid then m.baseSocial.visible = false
    if m.homeScreen <> invalid then m.homeScreen.visible = false
    m.baseKind = "utility"
    m.onStub = false
    m.baseUtility.mode = mode
    m.baseUtility.guestFlag = personalOff()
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
    if m.baseSocial <> invalid then m.baseSocial.visible = false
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
        st.observeField("prefsChanged", "onSettingsPrefs")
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
    if m.playerScreen <> invalid then m.playerScreen.settingsData = changed
    applyShellTheme()
    applySidebarModel()
end sub

' what's kept on this roku (the equalizer, what now playing shows) can
' be changed on the settings page and in the player: the other one hears
sub onSettingsPrefs()
    if m.playerScreen <> invalid then m.playerScreen.callFunc("readDevicePrefs")
end sub

sub onPlayerPrefs()
    if m.baseKind = "settings" and m.baseSettings <> invalid then m.baseSettings.callFunc("readDevicePrefs")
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
    if m.shellSettings <> invalid and m.shellSettings.play_missing_songs = true then det.playMissing = true
    det.themeData = m.theme
    msPlaceScreen(det)
    m.contentRoot.appendChild(det)
    det.observeField("deviceRevoked", "onScreenRevoked")
    det.observeField("navigateRequest", "onNavigateEvent")
    det.observeField("playRequest", "onPlayEvent")
    det.observeField("playlistChanged", "onPlaylistChanged")
    det.musicPlaying = m.musicOn
    pushScreen(det, "musicdetail")
    det.callFunc("startDetail")
    focusContent()
end sub

' everything of one genre, mood or label: a MusicScreen of its own, which has
' the rows and cards for it (MusicShelf.brs)
sub pushMusicShelf(req as object)
    page = CreateObject("roSGNode", "MusicScreen")
    if page = invalid then return
    page.visible = false
    page.shelf = req
    page.themeData = m.theme
    msPlaceScreen(page)
    m.contentRoot.appendChild(page)
    page.observeField("deviceRevoked", "onScreenRevoked")
    page.observeField("navigateRequest", "onNavigateEvent")
    page.observeField("playRequest", "onPlayEvent")
    page.musicPlaying = m.musicOn
    pushScreen(page, "musicdetail")
    page.callFunc("startShelf")
    focusContent()
end sub

' one was pinned on its own page: the playlists behind it show it
sub onPlaylistChanged()
    if m.baseMusic <> invalid and m.baseKind = "music" then m.baseMusic.callFunc("refreshPlaylists")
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
    det.guestFlag = personalOff()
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
sub pushDetail(kind as string, itemId as string, initialSeason as integer, highlightEpisodeId as integer, highlightEpisodeNumber as integer, plays = false as boolean)
    det = CreateObject("roSGNode", "DetailScreen")
    if det = invalid then return
    det.visible = false
    det.kind = kind
    det.itemId = itemId
    det.initialSeason = initialSeason
    det.highlightEpisodeId = highlightEpisodeId
    det.highlightEpisodeNumber = highlightEpisodeNumber
    det.themeData = m.theme
    det.guestFlag = personalOff()
    det.episodeBadges = m.shellSettings.show_episode_badges
    det.playWhenReady = plays
    det.observeField("notHere", "onLinkNotHere")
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
    if m.baseSocial <> invalid then m.baseSocial.visible = false
    m.baseKind = "videoplaylists"
    m.onStub = false
    m.baseVideoPlaylists.themeData = m.theme
    activateNode(m.baseVideoPlaylists)
    m.baseVideoPlaylists.callFunc("startVideoPlaylists")
end sub

' Social: friends, the playlist catalog and what comes from other
' servers. one instance, like the video playlists. the others are
' pushed over it: a person's page, your own to change, a conversation, a
' published playlist and one that plays from its owner's server
sub showSocialBase()
    if m.baseSocial = invalid
        scr = CreateObject("roSGNode", "SocialScreen")
        if scr = invalid
            showHomeScreen()
            return
        end if
        scr.visible = false
        msPlaceScreen(scr)
        m.contentRoot.appendChild(scr)
        watchSocial(scr)
        m.baseSocial = scr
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
    if m.baseVideoPlaylists <> invalid then m.baseVideoPlaylists.visible = false
    if m.homeScreen <> invalid then m.homeScreen.visible = false
    m.baseKind = "social"
    m.onStub = false
    m.baseSocial.themeData = m.theme
    activateNode(m.baseSocial)
    m.baseSocial.callFunc("startSocial")
end sub

sub watchSocial(scr as object)
    scr.observeField("deviceRevoked", "onScreenRevoked")
    scr.observeField("navigateRequest", "onNavigateEvent")
    scr.observeField("playRequest", "onPlayEvent")
    scr.observeField("asksCount", "onAsksCount")
end sub

' answered on the page: the sidebar's number goes with it
sub onAsksCount(event as object)
    m.asksCount = event.getData()
    applySidebarModel()
end sub

sub pushSocial(page as string, req as object)
    scr = CreateObject("roSGNode", "SocialScreen")
    if scr = invalid then return
    scr.visible = false
    scr.page = page
    if req.DoesExist("id") then scr.handle = req.id
    if req.DoesExist("seed") and req.seed <> invalid then scr.seed = req.seed
    if m.shellSettings <> invalid and m.shellSettings.play_missing_songs = true then scr.playMissing = true
    scr.themeData = m.theme
    msPlaceScreen(scr)
    m.contentRoot.appendChild(scr)
    watchSocial(scr)
    pushScreen(scr, "social")
    scr.callFunc("startSocial")
    focusContent()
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
    m.baseSearch.playMissing = (m.shellSettings <> invalid and m.shellSettings.play_missing_songs = true)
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
    task.home = true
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
    if tag = "pfBackdrop" then settleGateBackdrop(outcome, data)
    if tag = "pfSheetList" then settleSheetList(outcome, data)
    if tag = "pfSwitch" then settleSwitch(outcome, data, code)
end sub

' ------------------------------------------------------------ the gate

sub beginGate(record as object)
    launchAsks()
    m.gateOpen = true
    m.gateMode = "loading"
    m.gateProfiles = []
    m.gateError = ""
    m.gateRetries = 0
    if m.gateLast = invalid then m.gateLast = ""
    m.gateTarget = invalid
    m.gatePin = ""
    m.gatePinIdx = 0
    m.gatePinOnPill = false
    m.gateRowShift = 0
    m.gateTitleEntered = false
    m.gateTilesEntered = false
    m.gatePinLenSeen = 0
    m.gatePinErrSeen = ""
    m.sidebar.visible = false
    if m.homeScreen <> invalid then m.homeScreen.visible = false
    m.gateBg.color = m.theme.bg
    ' The gate's tiles draw the profiles' real artwork:
    ' publish the art access now (refreshShellState does
    ' it again when the shell proceeds — the gate stands
    ' in front of the shell, so it cannot wait for it).
    base = record.last_working_base_url
    while right(base, 1) = "/"
        base = left(base, len(base) - 1)
    end while
    m.baseUrl = base
    rkPublishArtAccess(base, record.device_token)
    m.gateBackdropGroup.removeChildrenIndex(m.gateBackdropGroup.getChildCount(), 0)
    m.gateGroup.visible = true
    renderGate()
    fireProfileTask("pfGateList", "get", "/api/devices/me/switch-profiles", "")
    ' The PickerBackdrop's catalog (ProfilePicker.kt:
    ' HomeWarmCache else the video-catalog fetch). The port
    ' has no shared warm cache (Home keeps its own catalog),
    ' so the gate fires its own fetch under its own tag; the
    ' backdrop lands when it lands and the picker never
    ' waits on it.
    ' the saved Home rows give it for free; only a device that has
    ' never drawn Home fetches the catalog for it
    snapArt = hmSnapFamilyBackdrop(hmSnapPath(record, base))
    if snapArt <> ""
        showGateBackdrop(snapArt)
    else
        fireProfileTask("pfBackdrop", "get", "/api/player/video-catalog", "")
    end if
    ' No setFocus here: the loading state has nothing
    ' focusable, and a focus call inside init() (the
    ' paired-launch path runs beginGate from init) does
    ' not survive the scene's first display on a real
    ' Roku — the old gate parked focus on this plain
    ' group and the remote went dead. The tiles take
    ' REAL focus when they render (settleGateList ->
    ' renderGate -> focusGateTile), the way every
    ' working surface in this port does it.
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

' The backdrop's settle (PickerBackdrop, ProfilePicker.kt):
' on success the first family movie's backdrop goes up
' behind the picker at Android's 0.55 alpha with the two
' vignettes over it — the END STATE of Android's crossfade
' (the fade itself and the zoom drift are motion, not
' ported). A failure or an empty pick leaves the flat gate
' background, as Android's does when its picks are empty.
sub settleGateBackdrop(outcome as string, data as dynamic)
    if not m.gateOpen then return
    if outcome <> "success" then return
    url = pfPickerBackdropUrl(data, m.baseUrl)
    if url = "" then return
    showGateBackdrop(url)
end sub

sub showGateBackdrop(url as string)
    if not m.gateOpen then return
    grp = CreateObject("roSGNode", "Group")
    art = uiArt(url, 0, 0, 1920, 1080, 0, "")
    art.poster.opacity = 0.55
    grp.appendChild(art.group)
    grp.appendChild(uiGradient("grad_picker_radial", 0, 0, 1920, 1080, "0x07080DFF"))
    grp.appendChild(uiGradient("grad_picker_v", 0, 0, 1920, 1080, "0x07080DFF"))
    m.gateBackdropGroup.appendChild(grp)
    ' the backdrop crossfades in over 1600 ms
    ' (ProfilePicker.kt:389). DIVERGENCE (forced): Android
    ' cycles a list of backdrops every 9 s under a slow
    ' 1.08 -> 1.18 zoom; the port fetches one backdrop
    ' (the gate build's standing divergence), so only the
    ' crossfade's first half exists here — and zooming a
    ' masked full-bleed poster risks the MaskGroup
    ' scale landmine, so the zoom stays unported.
    grp.opacity = 0.0
    anFade(grp, 1.0, 1600.0)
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
        ' signing in automatically: the last profile, its PIN pad
        ' first when it has one (Back from there is everyone)
        last = pfProfileById(profiles, m.gateLast)
        if last <> invalid
            if pfNeedsCredential(last)
                m.gateLast = ""
                if pfCredentialKind(last) <> "pin" then renderGate()
            else
                m.gateMode = "loading"
            end if
            gateChoose(last)
            return
        end if
        m.gateLast = ""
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

' ------------------------------------------------------------ gate rendering
' The gate's tiles and PIN keys are REAL focusable nodes
' (a Group per tile / key, focusedChild observed), the
' PairingScreen pattern: focus is set on the actual tile
' once the list has landed and the scene is on screen —
' never on a plain container, never during init — and
' left / right move that focus from node to node. (The
' first build faked all of it: a hand-indexed stop list,
' a focus rectangle painted at 0x3A alpha, and a
' setFocus on the gate's plain group inside init(); on
' a real Roku the remote did nothing at all.)
'
' DIVERGENCE (marked): Android animates these focus
' changes (220 ms tweens for the tile scale, ring and
' glow; a staggered rise-and-fade as the tiles enter).
' SceneGraph gets the same end states, snapped — no
' motion anywhere in this port yet (the sidebar's
' standing note). The PickerBackdrop IS ported as its
' end state (settleGateBackdrop: the first family
' backdrop at 0.55 under the two vignettes); only its
' crossfade and zoom drift — motion — are not.

sub renderGate()
    m.gateRows.removeChildrenIndex(m.gateRows.getChildCount(), 0)
    m.gateTiles = []
    m.gateTileParts = []
    m.gateRowGroup = invalid
    m.gatePinKeys = []
    m.gatePinParts = []
    m.gatePinPill = invalid
    m.gatePinPillParts = invalid
    ' the PIN pad replaces the picker wholesale (its
    ' own "Enter X's PIN" heading) — the "Who's
    ' watching?" title is NOT drawn in pin mode. It
    ' was, and the pad's avatar and first key row
    ' rendered on top of it (Boulder's TV, Dec 11).
    if m.gateMode <> "pin" and not (m.gateMode = "loading" and m.gateLast <> "")
        title = uiLabel("Who's watching?", 0, 210, 1920, 96, 40, "extrabold", "0xFFFFFFFF", "center")
        m.gateRows.appendChild(title)
        if not m.gateTitleEntered
            ' the picker's title fades in over 520 ms with
            ' an 18 px lift (ProfilePicker.kt:196-197)
            m.gateTitleEntered = true
            title.opacity = 0.0
            title.translation = [0, 228]
            anFade(title, 1.0, 520.0)
            anSlideY(title, 210, 520.0)
        end if
    else
        ' the pad replaces the picker wholesale; when the
        ' tiles come back they enter again, as Android's
        ' tiles recompose (ProfilePicker.kt:264-281)
        m.gateTitleEntered = false
        m.gateTilesEntered = false
    end if
    if m.gateMode = "loading"
        sub1 = uiLabel("Loading…", 0, 322, 1920, 36, 15, "regular", "0xFFFFFF8C", "center")
        m.gateRows.appendChild(sub1)
        return
    end if
    if m.gateMode = "pin"
        renderGatePinPad()
        if m.gatePinOnPill
            focusGatePinPill()
        else
            focusGatePinKey(m.gatePinIdx)
        end if
        return
    end if
    sub2 = uiLabel("Pick your profile", 0, 322, 1920, 36, 15, "regular", "0xFFFFFF8C", "center")
    m.gateRows.appendChild(sub2)
    profiles = m.gateProfiles
    rowGroup = uiGroup(m.gateRowShift, 420)
    m.gateRowGroup = rowGroup
    tilesEnter = not m.gateTilesEntered
    if tilesEnter then m.gateTilesEntered = true
    for i = 0 to profiles.count() - 1
        tile = buildGateTile(profiles[i], i)
        if tilesEnter
            ' the tiles enter one after another, a beat
            ' apart (ProfilePicker.kt:264-281): tile i waits
            ' 120 + i*70 ms, then a 460 ms flight fades it
            ' in while it rises 40 px. The flight rides a
            ' wrapper so styleGateTiles' own writes to the
            ' tile never fight it.
            wrap = CreateObject("roSGNode", "Group")
            wrap.opacity = 0.0
            wrap.translation = [0, 40]
            wrap.appendChild(tile)
            rowGroup.appendChild(wrap)
            delay = 120.0 + i * 70.0
            anAdd({ node: wrap, field: "opacity", from: 0.0, to: 1.0, dur: 460.0, delay: delay, ease: "fosi", tag: "", mode: "tween" })
            anAdd({ node: wrap, field: "translation", from: [0, 40], to: [0, 0], dur: 460.0, delay: delay, ease: "fosi", tag: "", mode: "tween" })
        else
            rowGroup.appendChild(tile)
        end if
    end for
    m.gateRows.appendChild(rowGroup)
    if m.gateError <> ""
        err = uiLabel(m.gateError, 0, 896, 1920, 34, 14, "regular", "0xFFFCA5A5FF", "center")
        m.gateRows.appendChild(err)
    end if
    focusGateTile(m.gateIdx)
end sub

' A filled circle: a MaskGroup clipping a plain rect to
' the generated disc mask for its size (the gate's
' circles in tools/make_assets.py's MASKS).
function msDisc(x as integer, y as integer, size as integer, color as string) as object
    g = CreateObject("roSGNode", "MaskGroup")
    g.maskUri = "pkg:/images/ui/mask_" + size.toStr() + "x" + size.toStr() + "_r" + (size \ 2).toStr() + ".png"
    ' maskSize in the device's ui pixels (uiMaskDim, ui.brs): a mask
    ' smaller than its art repeats its edge rows as bars
    g.maskSize = [uiMaskDim(size), uiMaskDim(size)]
    g.translation = [x, y]
    g.appendChild(msRect(0, 0, size, size, color))
    return g
end function

' ProfileAvatarCircle: the accent disc with the
' profile's initial (extrabold, black) under the real
' artwork, clipped round. A guest with no artwork of
' its own gets the person figure instead (ProfileTile's
' guest branch); the PIN pad's avatar is always the
' circle (PinPad calls ProfileAvatarCircle directly),
' so the guest-disc choice is the caller's.
' DIVERGENCE (marked): Android's guest disc is a
' vertical gradient (3A4152 -> 1C212C) with a 1 dp
' white-14 border; SceneGraph gets the flat mid-tone.
function buildGateAvatar(p as object, x as integer, y as integer, size as integer, fontSp as float, guestDisc as boolean) as object
    g = uiGroup(x, y)
    if guestDisc
        g.appendChild(msDisc(0, 0, size, "0x2B3242FF"))
        iconSize = size \ 2
        g.appendChild(uiIcon("person", (size - iconSize) \ 2, (size - iconSize) \ 2, iconSize, "0xFFFFFFBF"))
        return g
    end if
    url = pfGateAvatarUrl(m.baseUrl, p)
    if url <> ""
        ' artwork only — do NOT stack the initial disc
        ' under the photo. On Boulder's TV the stacked
        ' MaskGroups miscomposited: the letter ghosted
        ' through unfocused photos and the stack painted
        ' a black bounding square on the direct render
        ' path (gate PIN avatar, Dec 11 2026). A single
        ' MaskGroup renders cleanly (see the PIN keys).
        art = uiArt(url, 0, 0, size, size, size \ 2, "")
        g.appendChild(art.group)
        return g
    end if
    g.appendChild(msDisc(0, 0, size, m.theme.accent))
    iniText = msInitial(p.name)
    if iniText = "" then iniText = "S"
    g.appendChild(uiLabel(iniText, 0, 0, size, size, fontSp, "extrabold", "0x000000FF", "center"))
    return g
end function

' One ProfileTile: a 190 dp column — the 164 dp avatar
' stack (glow, ring, the 138 dp circle), the name at
' 17 sp with the lock beside it, then the guest /
' last-here caption. The tile group itself is the
' focusable node.
' DIVERGENCE (marked): Android's focus ring is a sweep
' gradient (AccentLight -> White -> Accent ->
' AccentLight) around the circle; SceneGraph gets a
' flat AccentLight disc rim of the same 4 dp width.
function buildGateTile(p as object, i as integer) as object
    tile = uiGroup(i * 448, 0)
    tile.scaleRotateCenter = [190, 227]
    ' The focused tile's glow (ProfileTile: a 164 dp
    ' radial disc in AccentLight behind the ring, its
    ' alpha the focus amount): grad_radial was baked for
    ' exactly this (make_assets.py: "ProfilePicker's
    ' focused-tile glow"). It rides INSIDE the tile group,
    ' which styleGateTiles holds at 0.99 (the buffered
    ' path) when focused — the black-square failure the
    ' earlier note feared came from the DIRECT path; the
    ' ring disc in this same group already renders fine
    ' through the buffer. styleGateTiles sets its opacity
    ' (0.55 focused / 0 otherwise, Android's peak).
    glow = uiGradient("grad_radial", 26, 0, 328, 328, m.theme.accent_light)
    glow.opacity = 0.0
    tile.appendChild(glow)
    ring = msDisc(44, 18, 292, m.theme.accent_light)
    ring.opacity = 0.0
    tile.appendChild(ring)
    guestDisc = p.guest and p.avatarUrl = ""
    tile.appendChild(buildGateAvatar(p, 52, 26, 276, 50, guestDisc))
    hasLock = p.needs <> "" or p.isAdmin
    nameW = uiTextWidth(p.name, 17, "bold")
    if nameW > 336 then nameW = 336
    totalW = nameW
    if hasLock then totalW = totalW + 40
    nameX = (380 - totalW) \ 2
    nameLbl = uiLabel(p.name, nameX, 356, nameW + 12, 41, 17, "semibold", "0xFFFFFFFF", "center")
    tile.appendChild(nameLbl)
    if hasLock
        tile.appendChild(uiIcon("lock", nameX + nameW + 12, 362, 28, "0xFFFFFF8C"))
    end if
    if p.guest
        tile.appendChild(uiLabel("Watch and listen", 0, 425, 380, 29, 12, "regular", "0xFFFFFF80", "center"))
    else if p.active
        tile.appendChild(uiLabel("Last here", 0, 425, 380, 29, 12, "semibold", thAlpha(m.theme.accent_light, "D9"), "center"))
    end if
    tile.observeField("focusedChild", "onGateTileFocus")
    m.gateTiles.Push(tile)
    m.gateTileParts.Push({ group: tile, glow: glow, ring: ring, nameLbl: nameLbl })
    return tile
end function

sub focusGateTile(idx as integer)
    if m.gateTiles.count() = 0 then return
    if idx < 0 then idx = 0
    if idx > m.gateTiles.count() - 1 then idx = m.gateTiles.count() - 1
    m.gateIdx = idx
    m.gateRowShift = pfGateRowShift(idx, m.gateTiles.count(), m.gateRowShift)
    if m.gateRowGroup <> invalid then m.gateRowGroup.translation = [m.gateRowShift, 420]
    m.gateTiles[idx].setFocus(true)
    styleGateTiles()
end sub

sub onGateTileFocus()
    ' Focus landed on (or moved between) tiles without
    ' focusGateTile driving — the credential overlay
    ' handing focus back above all: sync the tracked
    ' index, the row shift and the styles to the node
    ' that actually holds it.
    for i = 0 to m.gateTiles.count() - 1
        if m.gateTiles[i].hasFocus()
            m.gateIdx = i
            m.gateRowShift = pfGateRowShift(i, m.gateTiles.count(), m.gateRowShift)
            if m.gateRowGroup <> invalid then m.gateRowGroup.translation = [m.gateRowShift, 420]
            styleGateTiles()
            return
        end if
    end for
end sub

' ProfileTile's focus states, as end values: the
' focused tile at full strength, scaled 1.12, ring and
' glow up, name bold; every other tile dimmed to 0.62.
' The amounts ANIMATE (ProfilePicker.kt:271-272: scale
' and the ring fraction both tween 220) — the writes
' below route through the motion engine and land on
' exactly these end values.
sub styleGateTiles()
    for i = 0 to m.gateTileParts.count() - 1
        parts = m.gateTileParts[i]
        if i = m.gateIdx
            ' 0.99, not 1.0: a group at exactly 1.0 is
            ' composited directly, below 1.0 it renders
            ' through a buffer — and the gate's masked
            ' discs misrendered (black bounding square
            ' over the ring) on the direct path on
            ' Boulder's TV. 0.99 is visually identical.
            anFade(parts.group, 0.99, 220.0)
            anScaleTo(parts.group, 1.12, 220.0)
            anFade(parts.ring, 1.0, 220.0)
            anFade(parts.glow, 0.55, 220.0)
            parts.nameLbl.font = uiFont(17, "bold")
        else
            anFade(parts.group, 0.62, 220.0)
            anScaleTo(parts.group, 1.0, 220.0)
            anFade(parts.ring, 0.0, 220.0)
            anFade(parts.glow, 0.0, 220.0)
            parts.nameLbl.font = uiFont(17, "semibold")
        end if
    end for
end sub

' ------------------------------------------------------------ the gate's PIN pad
' WhoIsWatching's PinPad, the wide layout: the profile
' column (the 150 dp avatar, the heading, the slots,
' the error, the other-profiles pill) beside the pad.
' Every key is a real focusable node (a 68 dp circle),
' and so is the pill. The sheet's pad below
' (renderPinPad) follows the same real-focus model.

sub renderGatePinPad()
    p = m.gateTarget
    if p = invalid then return
    ' the profile column: x 360, width 516, centered
    m.gateRows.appendChild(buildGateAvatar(p, 468, 215, 300, 54, false))
    ' Android's heading is 22 sp bold, but a long
    ' profile name overflows the 516 px column at
    ' that size and the label truncates with an
    ' ellipsis ("Enter BoulderBadgeDad's…"). Step
    ' the size down until the full heading fits.
    hdText = "Enter " + p.name + "'s PIN"
    hdSp = 22
    while hdSp > 14 and uiTextWidth(hdText, hdSp, "bold") > 500
        hdSp = hdSp - 1
    end while
    hd = uiLabel(hdText, 360, 545, 516, 53, hdSp, "bold", "0xFFFFFFFF", "center")
    m.gateRows.appendChild(hd)
    slots = len(m.gatePin)
    if slots < 4 then slots = 4
    ' the slot row must stay inside the 516 px profile
    ' column: past 4 digits the boxes and gaps shrink
    ' proportionally (an 8-digit PIN at full size ran
    ' 1060 px wide and slid under the pad's left column)
    boxW = 108
    gapW = 28
    slotW = slots * boxW + (slots - 1) * gapW
    if slotW > 516
        boxW = (108 * 516) \ slotW
        gapW = (28 * 516) \ slotW
        slotW = slots * boxW + (slots - 1) * gapW
    end if
    slotR = 28
    if boxW < 56 then slotR = boxW \ 2
    sx = 360 + (516 - slotW) \ 2
    ' the slots ride one group so a wrong PIN can shake
    ' the row (ProfilePicker.kt:473)
    slotsGroup = uiGroup(sx, 628)
    m.gateRows.appendChild(slotsGroup)
    m.gatePinSlots = slotsGroup
    m.gatePinDiscs = []
    for j = 0 to slots - 1
        kx = j * (boxW + gapW)
        border = "0xFFFFFF2E"
        if m.gateError <> ""
            border = "0xFFFCA5A5FF"
        else if j = len(m.gatePin)
            border = "0xFFFFFFCC"
        end if
        slotsGroup.appendChild(uiRound(kx, 0, boxW, 124, slotR, "0xFFFFFF12"))
        slotsGroup.appendChild(uiRing(kx, 0, boxW, 124, slotR, 3, border))
        if j < len(m.gatePin)
            disc = uiRound(kx + (boxW - 32) \ 2, 46, 32, 32, 16, "0xFFFFFFFF")
            slotsGroup.appendChild(disc)
            m.gatePinDiscs.Push(disc)
        end if
    end for
    ' the disc a new digit just filled pops in — scale
    ' and alpha 0 -> 1 over 160 ms (ProfilePicker.kt:482)
    pinLen = len(m.gatePin)
    if pinLen > m.gatePinLenSeen and pinLen > 0 and m.gatePinDiscs.Count() >= pinLen
        disc = m.gatePinDiscs[pinLen - 1]
        disc.scaleRotateCenter = [16, 16]
        disc.scale = [0.0, 0.0]
        disc.opacity = 0.0
        anScaleTo(disc, 1.0, 160.0)
        anFade(disc, 1.0, 160.0)
    end if
    m.gatePinLenSeen = pinLen
    ' a fresh error shakes the slot row: the offsets
    ' 22, -18, 14, -10, 6, 0, one eased 55 ms step each
    ' (ProfilePicker.kt:473)
    if m.gateError <> "" and m.gateError <> m.gatePinErrSeen
        shakeKeys = []
        for each off in [0, 22, -18, 14, -10, 6, 0]
            shakeKeys.Push([sx + off, 628])
        end for
        anAdd({ node: slotsGroup, field: "translation", mode: "keys", keys: shakeKeys, segMs: 55.0, delay: 0.0, ease: "fosi", tag: "", from: [sx, 628] })
    end if
    m.gatePinErrSeen = m.gateError
    if m.gateError <> ""
        er = uiLabel(m.gateError, 360, 768, 516, 34, 14, "regular", "0xFFFCA5A5FF", "center")
        m.gateRows.appendChild(er)
    end if
    ' the other-profiles pill (PinPad's back affordance)
    pillText = "‹  Other profiles"
    pillW = uiTextWidth(pillText, 14, "semibold") + 56
    pillX = 360 + (516 - pillW) \ 2
    pill = uiGroup(pillX, 826)
    pillBg = uiRound(0, 0, pillW, 56, 28, "0xFFFFFF0D")
    pill.appendChild(pillBg)
    pillLbl = uiLabel(pillText, 0, 0, pillW, 56, 14, "semibold", "0xFFFFFF99", "center")
    pill.appendChild(pillLbl)
    pill.observeField("focusedChild", "onGatePinFocus")
    m.gateRows.appendChild(pill)
    m.gatePinPill = pill
    m.gatePinPillParts = { group: pill, bg: pillBg, lbl: pillLbl }
    ' the pad: 68 dp keys on a 164 px pitch from (1096, 226)
    keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "del", "0", "ok"]
    for i = 0 to keys.count() - 1
        col = i mod 3
        rowI = i \ 3
        m.gateRows.appendChild(buildGatePinKey(keys[i], 1096 + col * 164, 226 + rowI * 164))
    end for
end sub

function buildGatePinKey(k as string, x as integer, y as integer) as object
    g = uiGroup(x, y)
    g.scaleRotateCenter = [68, 68]
    ' 0.99 for the same reason as the focused gate
    ' tile: the focused key scales to 1.08, and a
    ' MaskGroup inside a scaled, directly-composited
    ' group paints its bounding box on Boulder's TV
    ' (the black box behind the focused key). The
    ' buffered path (any opacity below 1.0) renders
    ' the mask cleanly.
    g.opacity = 0.99
    fill = msDisc(0, 0, 136, "0xFFFFFF17")
    g.appendChild(fill)
    ring = uiRing(0, 0, 136, 136, 68, 2, "0xFFFFFF1F")
    g.appendChild(ring)
    lbl = invalid
    icon = invalid
    if k = "del"
        icon = uiIcon("backspace", 48, 48, 40, "0xFFFFFFFF")
        g.appendChild(icon)
    else if k = "ok"
        lbl = uiLabel("OK", 0, 0, 136, 136, 16, "bold", "0xFFFFFFFF", "center")
        g.appendChild(lbl)
    else
        lbl = uiLabel(k, 0, 0, 136, 136, 24, "semibold", "0xFFFFFFFF", "center")
        g.appendChild(lbl)
    end if
    g.observeField("focusedChild", "onGatePinFocus")
    m.gatePinKeys.Push(g)
    m.gatePinParts.Push({ group: g, fillRect: fill.getChild(0), ring: ring, lbl: lbl, icon: icon, kind: k })
    return g
end function

sub focusGatePinKey(idx as integer)
    if m.gatePinKeys.count() = 0 then return
    if idx < 0 then idx = 0
    if idx > m.gatePinKeys.count() - 1 then idx = m.gatePinKeys.count() - 1
    m.gatePinIdx = idx
    m.gatePinOnPill = false
    m.gatePinKeys[idx].setFocus(true)
    styleGatePinKeys()
end sub

sub focusGatePinPill()
    if m.gatePinPill = invalid then return
    m.gatePinOnPill = true
    m.gatePinPill.setFocus(true)
    styleGatePinKeys()
end sub

sub onGatePinFocus()
    for i = 0 to m.gatePinKeys.count() - 1
        if m.gatePinKeys[i].hasFocus()
            m.gatePinIdx = i
            m.gatePinOnPill = false
            styleGatePinKeys()
            return
        end if
    end for
    if m.gatePinPill <> invalid and m.gatePinPill.hasFocus()
        m.gatePinOnPill = true
        styleGatePinKeys()
    end if
end sub

' PadKey's states: focused is a white circle with ink
' content, scaled 1.08 and no border; at rest ok sits
' in accent at 0.7 and the rest in white at 0.09, all
' with the white-12 border the focused state drops.
' The pill follows the port's pill rule (white fill,
' ink text) when focused.
sub styleGatePinKeys()
    for i = 0 to m.gatePinParts.count() - 1
        parts = m.gatePinParts[i]
        focused = (i = m.gatePinIdx) and not m.gatePinOnPill
        content = "0xFFFFFFFF"
        if focused
            parts.fillRect.color = "0xFFFFFFFF"
            parts.ring.visible = false
            anScaleTo(parts.group, 1.08, 150.0)
            content = m.theme.ink
        else
            if parts.kind = "ok"
                parts.fillRect.color = thAlpha(m.theme.accent, "B3")
            else
                parts.fillRect.color = "0xFFFFFF17"
            end if
            parts.ring.visible = true
            anScaleTo(parts.group, 1.0, 150.0)
        end if
        if parts.lbl <> invalid then parts.lbl.color = content
        if parts.icon <> invalid then uiTint(parts.icon, content)
    end for
    if m.gatePinPillParts <> invalid
        pp = m.gatePinPillParts
        if m.gatePinOnPill
            uiTint(pp.bg, "0xFFFFFFFF")
            pp.lbl.color = m.theme.ink
        else
            uiTint(pp.bg, "0xFFFFFF0D")
            pp.lbl.color = "0xFFFFFF99"
        end if
    end if
end sub

function gatePinKey(key as string) as boolean
    if m.gatePinOnPill
        if key = "OK"
            gatePinBackToTiles()
        else if key = "right" or key = "up" or key = "down"
            focusGatePinKey(m.gatePinIdx)
        end if
        return true
    end if
    idx = m.gatePinIdx
    ' trust the node that actually holds focus over the
    ' tracked index (PairingScreen's OK rule)
    for i = 0 to m.gatePinKeys.count() - 1
        if m.gatePinKeys[i].hasFocus()
            idx = i
            exit for
        end if
    end for
    col = idx mod 3
    rowI = idx \ 3
    if key = "left"
        if col > 0
            focusGatePinKey(idx - 1)
        else
            focusGatePinPill()
        end if
        return true
    end if
    if key = "right"
        if col < 2 then focusGatePinKey(idx + 1)
        return true
    end if
    if key = "up"
        if rowI > 0 then focusGatePinKey(idx - 3)
        return true
    end if
    if key = "down"
        if rowI < 3 then focusGatePinKey(idx + 3)
        return true
    end if
    if key = "OK"
        keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "del", "0", "ok"]
        k = keys[idx]
        pin = m.gatePin
        if k = "del"
            if len(pin) > 0 then pin = left(pin, len(pin) - 1)
        else if k = "ok"
            if pin <> "" and not m.switchBusy
                fireSwitch("gate", m.gateTarget, pin, "")
            end if
            return true
        else
            if len(pin) < 8 then pin = pin + k
            ' Android's onDigit clears the error as typing
            ' resumes (onDelete does not)
            m.gateError = ""
        end if
        m.gatePin = pin
        m.gatePinIdx = idx
        renderGate()
        return true
    end if
    return true
end function

sub gatePinBackToTiles()
    m.gateMode = "tiles"
    m.gatePin = ""
    m.gateError = ""
    m.gateIdx = pfPickerTarget(m.gateProfiles)
    if m.gateTarget <> invalid
        for i = 0 to m.gateProfiles.count() - 1
            if m.gateProfiles[i].idStr = m.gateTarget.idStr
                m.gateIdx = i
                exit for
            end if
        end for
    end if
    renderGate()
end sub

' Hand focus back to the gate's live control after an
' overlay closes over it: the focused tile in tiles
' mode, the focused key (or pill) in pin mode; the
' loading state has nothing to give it to.
sub refocusGate()
    if not m.gateOpen then return
    if m.gateMode = "tiles"
        focusGateTile(m.gateIdx)
    else if m.gateMode = "pin"
        if m.gatePinOnPill
            focusGatePinPill()
        else
            focusGatePinKey(m.gatePinIdx)
        end if
    end if
end sub

' ------------------------------------------------------------ the sheet's focus model
' The sheet's rows and PIN keys are REAL focusable
' nodes, the gate's model above: a Group per row / key
' (focusedChild observed), focus set on the actual row
' once the content has rendered — never on the plain
' sheetGroup, never before the rows exist. (The first
' build faked all of it exactly the way the first gate
' did: a hand-indexed stop list, a focus rectangle
' painted at 0x3A alpha, and a setFocus on the sheet's
' plain group; on a real Roku the remote did nothing
' at all and profiles could not be switched.) Each
' entry in m.sheetNodes is { node, bg, ring, lbl, lead,
' trail, kind, action, data } in visual order; the
' row's look is Android's (ProfileMenuSheet, Android
' main ee39d5e6): a rounded fill and 1 dp ring per row,
' restyled by styleSheetNodes as focus moves — the
' focused row fills solid white and its text and icons
' go ink, exactly Android's focus treatment; there is
' no painted wash anymore. Keys still
' route through the scene's onKeyEvent -> sheetKey —
' the row nodes have no onKeyEvent of their own, so
' keys bubble up exactly like the gate's tiles — and
' up / down move REAL focus from node to node; OK
' activates the node that actually holds focus,
' identified by node identity (hasFocus), never by
' comparing nodes.

' Begin one focusable sheet row: a group at (x, y)
' holding the row's rounded fill and 1 dp ring in
' Android's idle tints for its kind (a switch row rests
' at white 0.05 / 0.10, an action row at 0.04 / 0.08,
' radius 14 dp — the PIN keys 0.05 / 0.10 at 10 dp);
' the caller appends the row's content to the returned
' entry's node, records the styleable parts on the
' entry (lbl, lead, trail), then finishes with
' sheetRowEnd. styleSheetNodes repaints the parts as
' focus moves.
function sheetRowBegin(x as integer, y as integer, w as integer, h as integer, action as string, data as dynamic, kind as string) as object
    g = uiGroup(x, y)
    radius = 28
    bgC = "0xFFFFFF0D"
    ringC = "0xFFFFFF1A"
    if kind = "action" or kind = "credback"
        bgC = "0xFFFFFF0A"
        ringC = "0xFFFFFF14"
    else if kind = "pinkey"
        radius = 20
    end if
    bg = uiRound(0, 0, w, h, radius, bgC)
    g.appendChild(bg)
    ring = uiRing(0, 0, w, h, radius, 2, ringC)
    g.appendChild(ring)
    entry = { node: g, bg: bg, ring: ring, lbl: invalid, lead: invalid, trail: invalid, kind: kind, action: action, data: data, y: y, h: h }
    g.observeField("focusedChild", "onSheetFocus")
    return entry
end function

sub sheetRowEnd(entry as object)
    m.sheetRows.appendChild(entry.node)
    m.sheetNodes.Push(entry)
end sub

' Android's letter-spaced caps (the ACTIVE chip at
' 0.7 sp, the SWITCH PROFILE header at 1.1 sp): hair
' spaces between the letters, the sidebar's sbTracked
' trick — scenegraph labels have no letterSpacing.
function msTracked(text as string) as string
    out = ""
    for i = 1 to len(text)
        if i > 1 then out = out + chr(8202)
        out = out + mid(text, i, 1)
    end for
    return out
end function

' ProfileAvatarCircle: the real artwork clipped round
' when there is a URL (a single MaskGroup — the gate's
' device lesson: never stack the initial disc under a
' photo), else the initial on its container disc,
' extrabold. discC / iniC / fontSp are the caller's
' (hero: the accent disc, black initial, 19 sp; switch
' row: white 0.14, white initial, 15 sp).
function sheetAvatar(url as string, name as string, size as integer, discC as string, iniC as string, fontSp as float) as object
    g = uiGroup(0, 0)
    if url <> ""
        art = uiArt(url, 0, 0, size, size, size \ 2, "")
        g.appendChild(art.group)
        return g
    end if
    disc = msDisc(0, 0, size, discC)
    disc.opacity = 0.99
    g.appendChild(disc)
    iniText = msInitial(name)
    if iniText = "" then iniText = "S"
    g.appendChild(uiLabel(iniText, 0, 0, size, size, fontSp, "extrabold", iniC, "center"))
    return g
end function

sub focusSheetNode(idx as integer)
    if m.sheetNodes.count() = 0 then return
    if idx < 0 then idx = 0
    if idx > m.sheetNodes.count() - 1 then idx = m.sheetNodes.count() - 1
    m.sheetIdx = idx
    m.sheetNodes[idx].node.setFocus(true)
    sheetScrollTo(m.sheetNodes[idx], idx = 0)
    styleSheetNodes()
end sub

' profiles and servers together can run past the screen: the column moves so
' the focused row is on it, and back to the top for the first one
sub sheetScrollTo(entry as object, first as boolean)
    if not entry.DoesExist("y") then return
    want = m.sheetScroll
    bottom = entry.y + entry.h + 56
    if first
        want = 0
    else if bottom - want > 1080 - 56
        want = bottom - (1080 - 56)
    else if entry.y - 40 < want
        want = entry.y - 40
        if want < 0 then want = 0
    end if
    if want = m.sheetScroll then return
    m.sheetScroll = want
    m.sheetRows.translation = [1104, 56 - want]
    m.sheetRows.clippingRect = { x: -64, y: want - 56, width: 880, height: 1080 }
end sub

sub onSheetFocus()
    ' Focus landed on (or moved between) rows without
    ' focusSheetNode driving — the credential overlay
    ' handing focus back above all: sync the tracked
    ' index and the styles to the node that holds it.
    for i = 0 to m.sheetNodes.count() - 1
        if m.sheetNodes[i].node.hasFocus()
            m.sheetIdx = i
            styleSheetNodes()
            return
        end if
    end for
end sub

' Android's focus treatment, per row kind: the focused
' row's fill and ring go solid white and its label and
' icons go ink (the switch row's lock and the action
' row's chevron go 0xFF475569, Android's focused tint
' for them); idle rows fall back to their kind's rest
' tints. The loading entry (kind "") has no parts and
' is skipped.
sub styleSheetNodes()
    for i = 0 to m.sheetNodes.count() - 1
        entry = m.sheetNodes[i]
        focused = (i = m.sheetIdx)
        if entry.kind = "switch"
            if focused
                uiTint(entry.bg, "0xFFFFFFFF")
                uiTint(entry.ring, "0xFFFFFFFF")
                if entry.lbl <> invalid then entry.lbl.color = m.theme.ink
                if entry.trail <> invalid then uiTint(entry.trail, "0x475569FF")
            else
                uiTint(entry.bg, "0xFFFFFF0D")
                uiTint(entry.ring, "0xFFFFFF1A")
                if entry.lbl <> invalid then entry.lbl.color = "0xFFFFFFFF"
                if entry.trail <> invalid then uiTint(entry.trail, "0xFFFFFF94")
            end if
        else if entry.kind = "action"
            if focused
                uiTint(entry.bg, "0xFFFFFFFF")
                uiTint(entry.ring, "0xFFFFFFFF")
                if entry.lbl <> invalid then entry.lbl.color = m.theme.ink
                if entry.lead <> invalid then uiTint(entry.lead, m.theme.ink)
                if entry.trail <> invalid then uiTint(entry.trail, "0x475569FF")
                if entry.DoesExist("word") then entry.word.color = "0x475569FF"
            else
                uiTint(entry.bg, "0xFFFFFF0A")
                uiTint(entry.ring, "0xFFFFFF14")
                if entry.lbl <> invalid then entry.lbl.color = "0xFFFFFFFF"
                if entry.lead <> invalid then uiTint(entry.lead, "0xFFFFFFCC")
                if entry.trail <> invalid then uiTint(entry.trail, "0xFFFFFF73")
                if entry.DoesExist("word") then entry.word.color = "0xFFFFFFA6"
            end if
        else if entry.kind = "pinkey" or entry.kind = "credback"
            if focused
                uiTint(entry.bg, "0xFFFFFFFF")
                uiTint(entry.ring, "0xFFFFFFFF")
                if entry.lbl <> invalid then entry.lbl.color = m.theme.ink
            else if entry.kind = "pinkey"
                uiTint(entry.bg, "0xFFFFFF0D")
                uiTint(entry.ring, "0xFFFFFF1A")
                if entry.lbl <> invalid then entry.lbl.color = "0xFFFFFFFF"
            else
                uiTint(entry.bg, "0xFFFFFF0A")
                uiTint(entry.ring, "0xFFFFFF14")
                if entry.lbl <> invalid then entry.lbl.color = "0xFFFFFFFF"
            end if
        end if
    end for
end sub

' The sheet entry that actually holds focus (the
' gate's OK rule); invalid when focus sits nowhere,
' in which case callers fall back to m.sheetIdx.
function focusedSheetEntry() as dynamic
    for i = 0 to m.sheetNodes.count() - 1
        if m.sheetNodes[i].node.hasFocus() then return m.sheetNodes[i]
    end for
    return invalid
end function

function focusedSheetIndex() as integer
    for i = 0 to m.sheetNodes.count() - 1
        if m.sheetNodes[i].node.hasFocus() then return i
    end for
    return m.sheetIdx
end function

' Hand focus back to the sheet's live row after an
' overlay closes over it (the credential overlay
' above all): the row at the tracked index. While the
' list is still loading that row is the loading node
' (renderSheet) — a real focusable node, so the
' remote stays alive in every sheet state.
sub refocusSheet()
    if not m.sheetOpen then return
    focusSheetNode(m.sheetIdx)
end sub

' The SHEET's PIN pad (the gate's pad above is the
' wide one; this is the panel-sized builder):
' slots of max(4, len) dots, the 1-9 / del / 0 / ok
' grid — every key a real focusable node registered
' into m.sheetNodes in panel space. The pad sits in
' Android's credential panel (ProfileMenuSheet: r 16
' dp, white 0.06 fill, white 0.28 ring, 14 dp padding,
' the "Enter PIN for X" title at 13.5 sp, the error in
' 0xFFFF6B6B under it) and the ok key carries
' Android's verb ("Switch", from its "Switch to X"
' button). Returns the panel's bottom edge.
' DIVERGENCE (marked): the SHEET's PIN entry on Android
' is an inline masked text field (ProfileMenuSheet's
' OutlinedTextField with PasswordVisualTransformation
' and a NumberPassword keyboard) — the port answers it
' with this pad instead. The contract is equivalent
' (digits in, the same switch call out); the form is
' not Android's. Same family as the password
' MiniKeyboard divergence in openCred.
function renderPinPad(rows as object, x0 as integer, y0 as integer, profile as object, pin as string, errText as string) as integer
    rows.appendChild(uiRound(x0, y0, 752, 500, 32, "0xFFFFFF0F"))
    rows.appendChild(uiRing(x0, y0, 752, 500, 32, 2, "0xFFFFFF47"))
    hd = uiLabel("Enter PIN for " + profile.name, x0 + 28, y0 + 28, 696, 33, 13.5, "bold", "0xFFFFFFFF", "left")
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
    dt = msLabel(hmTrim(dots), x0 + 28, y0 + 76, 696, 26, "0xFFFFFFFF", true, "left")
    rows.appendChild(dt)
    if errText <> ""
        er = uiLabel(errText, x0 + 28, y0 + 120, 696, 29, 12, "regular", "0xFF6B6BFF", "left")
        rows.appendChild(er)
    end if
    keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "del", "0", "ok"]
    gridW = 3 * 110 + 2 * 14
    gx = x0 + (752 - gridW) \ 2
    gy = y0 + 150
    for i = 0 to keys.count() - 1
        col = i mod 3
        rowI = i \ 3
        kx = gx + col * 124
        ky = gy + rowI * 84
        entry = sheetRowBegin(kx, ky, 110, 70, "pinkey", keys[i], "pinkey")
        kLabel = keys[i]
        kSp = 16.0
        if kLabel = "del" then kLabel = "Del"
        if kLabel = "ok"
            kLabel = "Switch"
            kSp = 13.0
        end if
        kl = uiLabel(kLabel, 0, 0, 110, 70, kSp, "bold", "0xFFFFFFFF", "center")
        entry.node.appendChild(kl)
        entry.lbl = kl
        sheetRowEnd(entry)
    end for
    return y0 + 500
end function

function gateKey(key as string) as boolean
    if m.gateMode = "pin"
        if key = "back"
            gatePinBackToTiles()
            return true
        end if
        return gatePinKey(key)
    end if
    if m.gateMode = "tiles"
        if key = "left"
            if m.gateIdx > 0 then focusGateTile(m.gateIdx - 1)
            return true
        end if
        if key = "right"
            if m.gateIdx < m.gateTiles.count() - 1 then focusGateTile(m.gateIdx + 1)
            return true
        end if
        if key = "OK"
            if not m.switchBusy and m.gateProfiles.count() > 0
                idx = m.gateIdx
                ' the focused tile decides (PairingScreen's
                ' OK rule); the tracked index is the
                ' fallback if focus sits nowhere
                for i = 0 to m.gateTiles.count() - 1
                    if m.gateTiles[i].hasFocus()
                        idx = i
                        exit for
                    end if
                end for
                gateChoose(m.gateProfiles[idx])
            end if
            return true
        end if
        ' the gate is modal: nothing else reaches the shell
        return true
    end if
    return true
end function

' Grid navigation + entry over the SHEET's rendered
' PIN pad (its real-focus builder above; the gate's
' pad is gatePinKey). The keys are m.sheetNodes
' 0..11; the Back row below them is index 12 and is
' sheetKey's, not this function's.
function sheetPinKey(key as string) as boolean
    ' trust the node that actually holds focus over the
    ' tracked index (the gate's OK rule)
    idx = focusedSheetIndex()
    pin = m.sheetPin
    if key = "left" or key = "right" or key = "up" or key = "down"
        col = idx mod 3
        rowI = idx \ 3
        if key = "left" and col > 0 then col = col - 1
        if key = "right" and col < 2 then col = col + 1
        if key = "up" and rowI > 0 then rowI = rowI - 1
        if key = "down" and rowI < 3 then rowI = rowI + 1
        focusSheetNode(rowI * 3 + col)
        return true
    end if
    if key = "OK"
        if idx < 0 or idx >= m.sheetNodes.count() then return true
        k = m.sheetNodes[idx].data
        if k = "del"
            if len(pin) > 0 then pin = left(pin, len(pin) - 1)
        else if k = "ok"
            if pin <> "" and not m.switchBusy
                fireSwitch("sheet", m.sheetCredFor, pin, "")
            end if
            return true
        else
            if len(pin) < 8 then pin = pin + k
        end if
        m.sheetPin = pin
        m.sheetIdx = idx
        renderSheet()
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
            m.gatePinIdx = 0
            m.gatePinOnPill = false
            renderGate()
        else
            openCred("gate", p)
        end if
    else
        fireSwitch("gate", p, "", "")
    end if
end sub

' ------------------------------------------------------------ the sheet
' ProfileMenuSheet in an AdaptiveTvSheet (Android main
' ee39d5e6): a 440 dp panel docked to the right edge of
' the frame over a black 0.56 scrim, its fill a baked
' sprite (MainScene.xml); the content is renderSheet's.
' DIVERGENCE (marked): Android glides the panel in
' (fade 200 ms + slide 240 ms); the port snaps it, the
' standing no-motion note. Android's switch list also
' stays on screen while its credential step is open
' (the tapped row takes the pending tint); the port's
' established flow replaces the list with the pad, so
' the pending tint has no surface here.

sub openProfileSheet()
    record = vaultLoad()
    if record = invalid then return
    ' server_name is optional: a server that sends none leaves it off the
    ' saved pairing (vault.brs), and invalid + " · " froze the sheet
    m.sheetServerName = "SoulSync"
    if record.DoesExist("server_name") and record.server_name <> invalid and record.server_name <> "" then m.sheetServerName = record.server_name
    m.sheetLookupId = record.lookup_id
    m.sheetOpen = true
    m.sheetProfiles = []
    m.sheetLoaded = false
    m.sheetError = ""
    m.sheetCredFor = invalid
    m.sheetPin = ""
    m.sheetIdx = 0
    ' no panel color to set: the panel is the baked
    ' sheet_panel.png sprite (see MainScene.xml)
    m.sheetGroup.visible = true
    ' sheet entrance (AdaptiveTvSheet, PlayerComponents.kt:
    ' 1018-1030): the scrim is static; the panel fades in
    ' over 200 ms while sliding in from half its width over
    ' 240 ms. The rows ride the same flight on their own
    ' group (they are the panel's content, offset by the
    ' panel's frame padding).
    m.sheetScroll = 0
    m.sheetFresh = true
    m.sheetRows.clippingRect = { x: -64, y: -56, width: 880, height: 1080 }
    m.sheetPanel.translation = [1480, 0]
    m.sheetPanel.opacity = 0.0
    m.sheetRows.translation = [1544, 56]
    m.sheetRows.opacity = 0.0
    anSlideX(m.sheetPanel, 1040, 240.0)
    anFade(m.sheetPanel, 1.0, 200.0)
    anSlideX(m.sheetRows, 1104, 240.0)
    anFade(m.sheetRows, 1.0, 200.0)
    renderSheet()
    fireProfileTask("pfSheetList", "get", "/api/devices/me/switch-profiles", "")
    ' No setFocus on the sheet's plain group: the
    ' loading render's focusable node holds focus until
    ' the list lands, and renderSheet moves real focus
    ' to the first row when it does (the gate's rule).
end sub

sub closeProfileSheet()
    m.sheetOpen = false
    m.sheetCredFor = invalid
    if m.sheetGroup <> invalid
        ' AdaptiveTvSheet's exit is a fade alone (160 ms);
        ' the group hides when the flight lands (anHandleDone
        ' "sheetout") — a reopen before then cancels the
        ' fade and the sheet simply stays.
        anFade(m.sheetPanel, 0.0, 160.0, "sheetout")
        anFade(m.sheetRows, 0.0, 160.0)
    end if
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

' The sheet's content column (ProfileMenuSheet's
' Column, Android main ee39d5e6): the hero card, the
' switch list or the credential pad, a divider, the
' two action rows — Android's 14 dp (28 px) gaps
' throughout. The column is 376 dp wide (the 440 dp
' panel minus its 8 dp frame padding and the column's
' 24 dp side padding) = 752 px at sheetRows' origin,
' over the column's radial accent glow (sheetAddGlow).
sub renderSheet()
    m.sheetRows.removeChildrenIndex(m.sheetRows.getChildCount(), 0)
    m.sheetNodes = []
    ' hero card: r 18 dp, white 0.06 fill, 1 dp white
    ' 0.12 ring, 14 dp padding
    m.sheetRows.appendChild(uiRound(0, 0, 752, 164, 36, "0xFFFFFF0F"))
    m.sheetRows.appendChild(uiRing(0, 0, 752, 164, 36, 2, "0xFFFFFF1F"))
    ' the avatar: a 54 dp box ringed 2 dp white 0.65,
    ' the 50 dp circle inside it (ProfileAvatarCircle:
    ' the accent disc and black initial under the real
    ' artwork, the shell's resolved URL first, the
    ' server's generated avatar behind it)
    ringG = uiGroup(28, 28)
    ringG.appendChild(uiRing(0, 0, 108, 108, 54, 4, "0xFFFFFFA6"))
    heroUrl = m.avatarUrl
    if heroUrl = "" and m.profileId <> "" then heroUrl = m.baseUrl + "/api/profiles/" + m.profileId + "/avatar"
    hav = sheetAvatar(heroUrl, m.profileName, 100, m.theme.accent, "0x000000FF", 19)
    hav.translation = [4, 4]
    ringG.appendChild(hav)
    m.sheetRows.appendChild(ringG)
    ' the name (19 sp extrabold) with the ACTIVE chip
    ' beside it (mint on mint: 0x2E34D399 fill, 0x66
    ' ring, 0xFF6EE7B7 caps), server · fingerprint
    ' under it at white 0.58
    chipText = msTracked("ACTIVE")
    chipW = uiTextWidth(chipText, 9, "extrabold") + 28
    nameW = uiTextWidth(m.profileName, 19, "extrabold")
    maxNameW = 560 - chipW - 16
    if nameW > maxNameW then nameW = maxNameW
    nm = uiLabel(m.profileName, 164, 41, nameW + 12, 46, 19, "extrabold", "0xFFFFFFFF", "left")
    m.sheetRows.appendChild(nm)
    chipX = 164 + nameW + 16
    m.sheetRows.appendChild(uiRound(chipX, 50, chipW, 28, 14, "0x34D3992E"))
    m.sheetRows.appendChild(uiRing(chipX, 50, chipW, 28, 14, 2, "0x34D39966"))
    m.sheetRows.appendChild(uiLabel(chipText, chipX, 50, chipW, 28, 9, "extrabold", "0x6EE7B7FF", "center"))
    meta = uiLabel(m.sheetServerName + " · " + plFormatFingerprint(left(m.sheetLookupId, 12)), 164, 93, 560, 29, 12, "regular", "0xFFFFFF94", "left")
    m.sheetRows.appendChild(meta)
    y = 164
    if m.sheetCredFor <> invalid
        panelBottom = renderPinPad(m.sheetRows, 0, y + 28, m.sheetCredFor, m.sheetPin, m.sheetError)
        backY = panelBottom + 20
        entry = sheetRowBegin(0, backY, 752, 92, "credback", invalid, "credback")
        bl = uiLabel("Back", 0, 0, 752, 92, 15, "bold", "0xFFFFFFFF", "center")
        entry.node.appendChild(bl)
        entry.lbl = bl
        sheetRowEnd(entry)
        sheetAddGlow(backY + 92)
        focusSheetNode(m.sheetIdx)
        return
    end if
    if not m.sheetLoaded
        ' the loading state has no rows, but focus
        ' still needs a real node to rest on: a lone
        ' focusable group holding the label (action "",
        ' so OK on it does nothing), replaced by the
        ' first row's focus when the list lands.
        lg = uiGroup(0, y + 28)
        ld = uiLabel("Loading…", 0, 0, 752, 29, 12, "regular", "0xFFFFFF8A", "left")
        lg.appendChild(ld)
        lg.observeField("focusedChild", "onSheetFocus")
        m.sheetRows.appendChild(lg)
        m.sheetNodes.Push({ node: lg, bg: invalid, ring: invalid, lbl: invalid, lead: invalid, trail: invalid, kind: "", action: "", data: invalid })
        sheetAddGlow(y + 28 + 29)
        focusSheetNode(0)
        return
    end if
    ' your server and your friends' (nothing with no friends to visit).
    ' above the profiles: a long list of those would bury them
    if m.friends.count() > 0 or m.visit <> invalid
        y = y + 28
        m.sheetRows.appendChild(uiLabel(msTracked("SERVERS"), 0, y, 752, 26, 10.5, "extrabold", "0xFFFFFF85", "left"))
        y = y + 26 + 28
        sheetServerRow(y, m.serverName, "Your server", invalid, m.visit = invalid)
        for each f in m.friends
            y = y + 92 + 20
            word = "Offline"
            if f.online then word = "Online"
            sheetServerRow(y, f.name, word, f, m.visit <> invalid and m.visit.id = f.id)
        end for
        y = y + 92
    end if
    ' the highlight still starts on the first profile
    if m.sheetFresh then m.sheetIdx = m.sheetNodes.count()
    m.sheetFresh = false
    others = pfOthers(m.sheetProfiles, m.profileId)
    if others.count() > 0
        y = y + 28
        sec = uiLabel(msTracked("SWITCH PROFILE"), 0, y, 752, 26, 10.5, "extrabold", "0xFFFFFF85", "left")
        m.sheetRows.appendChild(sec)
        y = y + 26
        for each p in others
            y = y + 28
            entry = sheetRowBegin(0, y, 752, 120, "switch", p, "switch")
            pav = sheetAvatar(pfGateAvatarUrl(m.baseUrl, p), p.name, 76, "0xFFFFFF24", "0xFFFFFFFF", 15)
            pav.translation = [28, 22]
            entry.node.appendChild(pav)
            nm2 = uiLabel(p.name, 128, 0, 520, 120, 15.5, "bold", "0xFFFFFFFF", "left")
            entry.node.appendChild(nm2)
            entry.lbl = nm2
            if p.needs <> "" or p.isAdmin
                lk = uiIcon("lock", 692, 44, 32, "0xFFFFFF94")
                entry.node.appendChild(lk)
                entry.trail = lk
            end if
            sheetRowEnd(entry)
            y = y + 120
        end for
    else if m.sheetProfiles.count() <= 1
        y = y + 28
        only = uiLabel("Signed in as the only profile available on this device.", 0, y, 752, 29, 12, "regular", "0xFFFFFF8A", "left")
        m.sheetRows.appendChild(only)
        y = y + 29
    end if
    if m.sheetError <> ""
        y = y + 28
        er = uiLabel(m.sheetError, 0, y, 752, 29, 12, "regular", "0xFF6B6BFF", "left")
        m.sheetRows.appendChild(er)
        y = y + 29
    end if
    y = y + 28
    m.sheetRows.appendChild(uiRect(0, y, 752, 2, "0xFFFFFF1A"))
    y = y + 2
    acts = [
        { label: "Customize Home", action: "customize", icon: "tune" },
        { label: "Player Settings", action: "settings", icon: "settings" }
    ]
    for each a in acts
        y = y + 28
        entry = sheetRowBegin(0, y, 752, 92, a.action, invalid, "action")
        ic = uiIcon(a.icon, 28, 26, 40, "0xFFFFFFCC")
        entry.node.appendChild(ic)
        entry.lead = ic
        al = uiLabel(a.label, 96, 0, 500, 92, 15, "bold", "0xFFFFFFFF", "left")
        entry.node.appendChild(al)
        entry.lbl = al
        ch = uiIcon("chevron_right", 688, 28, 36, "0xFFFFFF73")
        entry.node.appendChild(ch)
        entry.trail = ch
        sheetRowEnd(entry)
        y = y + 92
    end for
    sheetAddGlow(y)
    focusSheetNode(m.sheetIdx)
end sub

' one server to be at: yours (friend invalid) or a friend's
sub sheetServerRow(y as integer, name as string, word as string, friend as dynamic, here as boolean)
    entry = sheetRowBegin(0, y, 752, 92, "server", friend, "action")
    lb = uiLabel(name, 28, 0, 460, 92, 15, "bold", "0xFFFFFFFF", "left")
    entry.node.appendChild(lb)
    entry.lbl = lb
    if here then word = "Here now"
    if friend <> invalid
        dot = "0xFFFFFF4D"
        if friend.online then dot = "0x34D399FF"
        entry.node.appendChild(uiRound(696, 38, 16, 16, 8, dot))
    end if
    entry.word = uiLabel(word, 500, 0, 176, 92, 12, "regular", "0xFFFFFFA6", "right")
    entry.node.appendChild(entry.word)
    entry.here = here
    sheetRowEnd(entry)
end sub

' The column's radial accent glow (Android's
' radialGradient: the accent at 0.14 falling to clear
' at a 650 px radius, centered on the column): the
' grad_radial sprite tinted with the theme accent,
' inserted under everything built so far; sheetRows'
' clippingRect keeps it inside the panel. The caller
' passes the bottom edge of the column's last element;
' the column's 28 dp bottom padding completes its
' height for the centering.
sub sheetAddGlow(contentBottom as integer)
    glow = uiGradient("grad_radial", -274, (contentBottom + 56) \ 2 - 650, 1300, 1300, thAlpha(m.theme.accent, "24"))
    m.sheetRows.insertChild(glow, 0)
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
        idx = focusedSheetIndex()
        if key = "down" and idx >= 9 and idx <= 11
            ' the pad's bottom row steps down to Back
            focusSheetNode(12)
            return true
        end if
        if idx < m.sheetNodes.count() and m.sheetNodes[idx].action = "credback"
            if key = "up"
                focusSheetNode(8)
            else if key = "OK"
                m.sheetCredFor = invalid
                m.sheetPin = ""
                m.sheetError = ""
                m.sheetIdx = 0
                renderSheet()
            end if
            return true
        end if
        return sheetPinKey(key)
    end if
    if key = "up"
        idx = focusedSheetIndex()
        if idx > 0 then focusSheetNode(idx - 1)
        return true
    end if
    if key = "down"
        idx = focusedSheetIndex()
        if idx < m.sheetNodes.count() - 1 then focusSheetNode(idx + 1)
        return true
    end if
    if key = "OK"
        entry = focusedSheetEntry()
        if entry = invalid and m.sheetNodes.count() > 0 then entry = m.sheetNodes[m.sheetIdx]
        if entry <> invalid and entry.action <> "" and not m.switchBusy
            activateSheetStop(entry)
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
    else if a = "server"
        closeProfileSheet()
        if stp.here
            restoreFocusAfterSheet()
        else
            visitPlace(stp.data, invalid)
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

' ------------------------------------------------------------ credential overlay
' The overlay's FORM is PasswordEntry's (ProfilePicker.kt):
' a bare centered column — the "<name>'s password" heading
' (20 sp bold), the field, the error (13 sp, #FCA5A5), and
' the PadKey-style OK circle below, enabled only with a
' value in and no switch running. There is no panel and no
' Cancel button: Back dismisses (Android's onBack).
' DIVERGENCE (marked): Android's field is an
' OutlinedTextField; the port's field is Roku's
' MiniKeyboard with its secure text box (PairingScreen's
' established text-entry surface) — the credential
' contract is Android's, the widget is Roku's.

sub buildCredBody()
    ' Built once, lazily (m.theme exists by the first open):
    ' heading and error labels plus the OK circle, all in
    ' the 420 dp (840 px) column PasswordEntry centers.
    m.credHeading = uiLabel("", 540, 240, 840, 48, 20, "bold", "0xFFFFFFFF", "center")
    m.credBody.appendChild(m.credHeading)
    m.credErrorLabel = uiLabel("", 540, 700, 840, 32, 13, "regular", "0xFCA5A5FF", "center")
    m.credBody.appendChild(m.credErrorLabel)
    btn = CreateObject("roSGNode", "Group")
    btn.translation = [892, 752]
    btn.focusable = true
    m.credSubmitBg = msDisc(0, 0, 136, thAlpha(m.theme.accent, "B3"))
    btn.appendChild(m.credSubmitBg)
    m.credSubmitRing = uiRing(0, 0, 136, 136, 68, 3, "0xFFFFFF1F")
    btn.appendChild(m.credSubmitRing)
    m.credSubmitLabel = uiLabel("OK", 0, 44, 136, 48, 16, "bold", "0xFFFFFFFF", "center")
    btn.appendChild(m.credSubmitLabel)
    btn.observeField("focusedChild", "onCredFocusChanged")
    m.credBody.appendChild(btn)
    m.credSubmitBtn = btn
end sub

sub openCred(context as string, p as object)
    m.credOpen = true
    m.credContext = context
    m.credProfile = p
    if m.credSubmitBtn = invalid then buildCredBody()
    m.credHeading.text = p.name + "'s password"
    m.credErrorLabel.text = ""
    if m.credBox <> invalid then m.credBox.text = ""
    m.credGroup.visible = true
    ' dialog entrance (the shell overlay spec, PlayerShell
    ' .kt:1153-1156 — Android's PasswordEntry rides a plain
    ' Dialog with no spec of its own): the overlay fades in
    ' over 240 ms, the column swells from 0.97 over 260 ms.
    ' The keyboard is the overlay's sibling and pops with
    ' the fade. Focus lands on it immediately, as before.
    m.credGroup.opacity = 0.0
    anFade(m.credGroup, 1.0, 240.0)
    m.credBody.scaleRotateCenter = [960, 564]
    m.credBody.scale = [0.97, 0.97]
    anAdd({ node: m.credBody, field: "scale", from: [0.97, 0.97], to: [1.0, 1.0], dur: 260.0, delay: 0.0, ease: "fosi", tag: "", mode: "tween" })
    styleCredButtons()
    m.credKeyboard.setFocus(true)
end sub

sub closeCred()
    m.credOpen = false
    m.credProfile = invalid
    if m.credGroup <> invalid then anFade(m.credGroup, 0.0, 180.0, "credout")
end sub

sub onCredFocusChanged()
    styleCredButtons()
end sub

' PadKey's states (ProfilePicker.kt): the border is
' white@0.12 at rest and alpha 0 when focused; the
' focused button also fills white with an ink label,
' and at rest the fill is the accent at 0.7 with a
' white label.
sub styleCredButtons()
    if m.credSubmitBtn = invalid then return
    if m.credSubmitBtn.hasFocus()
        m.credSubmitBg.getChild(0).color = "0xFFFFFFFF"
        uiTint(m.credSubmitRing, "0x00000000")
        m.credSubmitLabel.color = m.theme.ink
    else
        m.credSubmitBg.getChild(0).color = thAlpha(m.theme.accent, "B3")
        uiTint(m.credSubmitRing, "0xFFFFFF1F")
        m.credSubmitLabel.color = "0xFFFFFFFF"
    end if
end sub

sub refocusCredContext()
    if m.credContext = "gate"
        refocusGate()
    else
        refocusSheet()
    end if
end sub

function credKey(key as string) as boolean
    if key = "back"
        closeCred()
        refocusCredContext()
        return true
    end if
    if key = "OK"
        if m.credSubmitBtn <> invalid and m.credSubmitBtn.hasFocus()
            submitCred()
            return true
        end if
        return false
    end if
    if key = "down"
        ' the keyboard's own down stops at its last row;
        ' the OK circle sits below it (PasswordEntry's
        ' column order), so down from the keyboard lands
        ' on the circle.
        if m.credKeyboard.hasFocus() and m.credSubmitBtn <> invalid
            m.credSubmitBtn.setFocus(true)
            return true
        end if
        return false
    end if
    if key = "up"
        if m.credSubmitBtn <> invalid and m.credSubmitBtn.hasFocus()
            m.credKeyboard.setFocus(true)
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
    ' what it took to get in: the server asks on every pick,
    ' so none means the profile has none
    m.switchAsked = ""
    if hmTrim(pin) <> "" then m.switchAsked = "pin"
    if hmTrim(password) <> "" then m.switchAsked = "password"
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
        prof.needs = m.switchAsked
        applyProfile(prof, ctx)
        return
    end if
    ' an automatic sign-in that did not work: everyone, with the reason
    if ctx = "gate" and m.gateMode = "loading"
        m.gateMode = "tiles"
        m.gateLast = ""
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
    openId = ""
    if prof.needs = "" then openId = prof.idStr
    dpSetOpenProfile(record.lookup_id, openId)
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
        ' the new profile starts at home, wherever the last one was
        teardownPlayer()
        m.visit = invalid
        m.friends = []
        m.global.visit = { id: 0, name: "" }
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
        refocusGate()
    else if m.sheetOpen
        refocusSheet()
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
    ' the parked player is live too: its late events (a play
    ' hand-off it surfaces, a navigation ask) still count
    if m.playerParked and m.playerScreen <> invalid and rkSameNode(node, m.playerScreen) then return true
    if rkSameNode(node, m.homeScreen) or rkSameNode(node, m.baseLibrary) or rkSameNode(node, m.baseMusic) or rkSameNode(node, m.baseListening) or rkSameNode(node, m.baseUtility) or rkSameNode(node, m.baseDownloads) or rkSameNode(node, m.baseSettings) or rkSameNode(node, m.baseSearch) or rkSameNode(node, m.baseVideoPlaylists) or rkSameNode(node, m.baseSocial) or rkSameNode(node, m.stubScreen) then return true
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
    teardownPlayer()
    m.visit = invalid
    m.friends = []
    m.global.visit = { id: 0, name: "" }
    ' the demo is over, and a real pairing under it stays as it was
    demo = vaultDemoOn()
    if demo
        m.global.demo = false
        vaultKeepDemo(false)
    else
        vaultClear()
    end if
    backToPairing()
    ' back home: asking for a code here read as signed out
    if demo and isPaired() then showShell()
end sub

sub backToPairing()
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
    dropKeptPages("")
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
    m.pairingScreen.observeField("demoAsked", "startDemo")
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
    if dest = "LeaveDemo"
        unpairToPairing()
        return
    end if
    if dest = "LeaveVisit"
        visitPlace(invalid, invalid)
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
    else if dest = "Social"
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showSocialBase()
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
    if m.playerScreen <> invalid and rkSameNode(node, m.playerScreen) and not m.playerParked
        ' an in-player navigation ask (Android's onOpenPage /
        ' onOpenChannel): the session parks first — a video
        ' minimizes into the PiP, the audio sheet dismisses —
        ' and plays on under the destination. The park runs
        ' synchronously here (parkPlayer ahead of the push
        ' below); the parkState observer's later fire finds
        ' the session already parked and no-ops
        m.playerScreen.callFunc("parkSession")
        if m.playerScreen.parkState = true and not m.playerParked then parkPlayer()
    end if
    req = node.navigateRequest
    if req = invalid or rkType(req) <> "roAssociativeArray" then return
    dest = ""
    if req.DoesExist("destination") then dest = req.destination
    ' Settings' "Start screensaver" (android's Screensaver.open = true)
    if dest = "Screensaver"
        openSaver()
        return
    end if
    ' who's in it is a page of your own server: a friend's has none to open
    if dest = "PersonDetail" and vaultVisitId() > 0 then return
    ' a friend's title on your own Continue Watching: opened at their place
    if dest = "FriendTitle"
        visitPlace(req.friend, req.page)
        return
    end if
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
    else if dest = "MusicShelf"
        pushMusicShelf(req)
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
    else if dest = "Social"
        ' your page is deleted: what stood on the way there is about nobody
        ' now, so social starts over
        m.currentDest = { dest: dest, id: "", mediaType: "" }
        showSocialBase()
        applySidebarModel()
        focusContent()
    else if dest = "SocialProfile"
        pushSocial("profile", req)
    else if dest = "SocialEdit"
        pushSocial("edit", req)
    else if dest = "SocialTalk"
        pushSocial("talk", req)
    else if dest = "CatalogPlaylist"
        pushSocial("entry", req)
    else if dest = "CatalogBy"
        pushSocial("by", req)
    else if dest = "FollowedPlaylist"
        pushSocial("followed", req)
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
    '
    ' Songs to add ("Play next", "Add to queue") go to the
    ' queue of what plays. If the music has ended meanwhile
    ' they just play.
    if hmPrimStr(req.addTo) <> "" and musicPlays()
        said = m.playerScreen.callFunc("addToQueue", req)
        if said <> invalid and said <> ""
            if node.hasField("queueSaid") then node.queueSaid = said
            return
        end if
    end if
    pushPlayer(req)
end sub

' music that songs can be added to: in the small bar or in the full player
function musicPlays() as boolean
    if m.playerScreen = invalid or m.miniInfo = invalid then return false
    return m.miniInfo.active and m.miniInfo.music = true
end function

' the music pages hear whether music plays: they offer "Play next" and
' "Add to queue" then
sub tellMusicPlaying()
    on = musicPlays()
    if on = m.musicOn then return
    m.musicOn = on
    if m.baseMusic <> invalid then m.baseMusic.musicPlaying = on
    for each entry in m.screenStack
        if entry.kind = "musicdetail" then entry.node.musicPlaying = on
    end for
end sub

' The PlayerScreen for a play request. One instance lives
' on the stack at a time; a request that arrives while it
' is already the top screen (a hand-off the open player
' itself surfaces) restarts it with the new request. The
' sidebar hides while the player is up — Android's video
' overlay and now-playing surface cover the rail too.
sub pushPlayer(req as object)
    if m.playerParked and m.playerScreen <> invalid and isLiveScreen(m.playerScreen)
        ' a play request while the session is parked under
        ' browsing (Android: the coordinator just plays it):
        ' an audio pick restarts the parked player in place
        ' and the bar retitles; a video pick first returns
        ' the player to the full screen, then restarts it
        built = pbQueueFromRequest(req)
        if built <> invalid and built.first <> invalid and built.first.isVideo
            unparkPlayer()
        end if
        m.playerScreen.playRequest = req
        return
    end if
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
    ply.observeField("parkState", "onParkState")
    ply.observeField("sessionInfo", "onSessionInfo")
    ply.observeField("miniAction", "onMiniAction")
    ply.observeField("pipFocus", "onPipFocus")
    ply.observeField("navigateRequest", "onNavigateEvent")
    ply.observeField("prefsChanged", "onPlayerPrefs")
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
    if m.playerParked
        ' the parked player closed itself (a server stop
        ' order lands here): the session is over
        destroyParkedPlayer()
        return
    end if
    msPlayed()
    ' an ended video's page (pbEndReturn), read before the
    ' pop and cleared so a later close doesn't reuse it
    ret = node.endReturn
    if ret <> invalid and rkType(ret) = "roAssociativeArray" and ret.Count() > 0 then node.endReturn = {} else ret = invalid
    if m.screenStack.Count() > 0 and rkSameNode(m.screenStack[m.screenStack.Count() - 1].node, node)
        popScreen()
    end if
    if ret <> invalid then endReturnTo(ret)
end sub

' The player closed at the end of a video with nothing
' next: its page goes over the screen it was played from,
' so Back lands there (the player is gone, nothing to
' bounce into). Played from that same page, the page is
' swapped for one on the episode instead.
sub endReturnTo(req as object)
    n = m.screenStack.Count()
    if n > 0
        top = m.screenStack[n - 1]
        pageId = ""
        pageKind = ""
        if top.kind = "detail" or top.kind = "listeningdetail"
            pageKind = top.node.kind
            pageId = top.node.itemId
            if pageKind = "ytchannel" then pageId = top.node.channelId
        end if
        if pbSameEndPage(top.kind, pageKind, pageId, req) then popScreen()
    end if
    dest = req.destination
    idStr = req.id
    if dest = "MovieDetail"
        pushDetail("movie", idStr, -1, 0, 0)
    else if dest = "ShowDetail"
        season = -1
        episode = 0
        if req.DoesExist("season") then season = req.season
        if req.DoesExist("episode") then episode = req.episode
        pushDetail("show", idStr, season, 0, episode)
    else if dest = "YouTubeChannel"
        pushListeningDetail("ytchannel", req)
    end if
end sub

' ------------------------------------------------------------ the parked session (mini player)
'
' Android's PlayerShell keeps the PlaybackCoordinator alive
' under browsing and draws TvTopRightMiniPlayer (audio) /
' TvMiniVideo (video) over the pages. The port's session is
' the PlayerScreen itself: parking reparents it from
' contentRoot to sessionHost — the Video node's own parent
' never changes, only its ancestor — and the shell renders
' the audio bar from the player's published sessionInfo.

sub onParkState(event as object)
    node = invalid
    if event <> invalid then node = event.getRoSGNode()
    if node = invalid or not rkSameNode(node, m.playerScreen) then return
    if node.parkState = true and not m.playerParked then parkPlayer()
end sub

sub onSessionInfo(event as object)
    node = invalid
    if event <> invalid then node = event.getRoSGNode()
    if node = invalid or not rkSameNode(node, m.playerScreen) then return
    info = node.sessionInfo
    if info = invalid then return
    if not info.active
        m.miniInfo = invalid
        tellMusicPlaying()
        if m.playerParked then destroyParkedPlayer()
        return
    end if
    m.miniInfo = info
    tellMusicPlaying()
    if m.playerParked
        paintMiniBar()
        applyMiniHome()
    end if
end sub

sub onMiniAction(event as object)
    node = invalid
    if event <> invalid then node = event.getRoSGNode()
    if node = invalid or not rkSameNode(node, m.playerScreen) then return
    if node.miniAction = "expand" and m.playerParked then unparkPlayer()
end sub

sub onPipFocus(event as object)
    node = invalid
    if event <> invalid then node = event.getRoSGNode()
    if node = invalid or not rkSameNode(node, m.playerScreen) then return
    if node.pipFocus = true
        m.miniFocusSrc = "pip"
    else if m.miniFocusSrc = "pip"
        m.miniFocusSrc = ""
    end if
end sub

sub onHomeMiniAction(event as object)
    node = invalid
    if event <> invalid then node = event.getRoSGNode()
    if node = invalid or m.homeScreen = invalid or not rkSameNode(node, m.homeScreen) then return
    if node.miniAction = "focus" then focusMini()
end sub

' The player parked itself: lift it out of the stack into the
' session host and give the page beneath the stage back.
sub parkPlayer()
    ply = m.playerScreen
    if ply = invalid then return
    if m.screenStack.Count() > 0 and rkSameNode(m.screenStack[m.screenStack.Count() - 1].node, ply)
        m.screenStack.Pop()
    end if
    m.contentRoot.removeChild(ply)
    m.sessionHost.appendChild(ply)
    m.playerParked = true
    if m.sidebar <> invalid then m.sidebar.visible = true
    ' NOT activateNode: its transition would fade the
    ' outgoing node — the parked player — out and replay
    ' the page's enter fade/scale under it. The silent
    ' variant makes the page beneath the active node at
    ' its rest state (it never hid; the player covered
    ' it), which is Android's sheet dismissal: the page
    ' simply is there again, unanimated.
    activateNodeSilent(activeScreenNode())
    msPlayed()
    msCatchUp()
    paintMiniBar()
    applyMiniHome()
    focusContent()
end sub

' Re-enter the full player (the bar's cover, the PiP's OK, a
' video pick, a sheet or error that needs the screen).
sub unparkPlayer()
    if not m.playerParked or m.playerScreen = invalid then return
    ply = m.playerScreen
    m.sessionHost.removeChild(ply)
    m.contentRoot.appendChild(ply)
    m.playerParked = false
    hideMiniBar()
    applyMiniHome()
    if m.sidebar <> invalid then m.sidebar.visible = false
    pushScreen(ply, "player")
    ply.callFunc("unparkPlayer")
    focusContent()
end sub

' The parked session ended (its Stop, its own close): drop
' the node and every trace of the bar.
sub destroyParkedPlayer()
    hadFocus = m.miniFocused or m.miniFocusSrc <> ""
    if m.playerScreen <> invalid
        m.sessionHost.removeChild(m.playerScreen)
        m.playerScreen = invalid
    end if
    m.playerParked = false
    m.miniInfo = invalid
    m.miniFocused = false
    m.miniFocusSrc = ""
    hideMiniBar()
    applyMiniHome()
    tellMusicPlaying()
    msPlayed()
    msCatchUp()
    if hadFocus then focusContent()
end sub

' Profile switches and unpairing tear the session down
' (called at the top of refreshShell and unpairToPairing,
' before the stack and base screens are rebuilt): no audio
' may leak across profiles. A player on the stack keeps the
' shell's existing destruction (clearStack removes it); a
' parked one is stopped with Android's stopPlayback
' semantics and removed from the host.
sub teardownPlayer()
    if not m.playerParked or m.playerScreen = invalid then return
    ply = m.playerScreen
    ply.callFunc("stopSession")
    m.sessionHost.removeChild(ply)
    m.playerScreen = invalid
    m.playerParked = false
    m.miniInfo = invalid
    m.miniFocused = false
    m.miniFocusSrc = ""
    hideMiniBar()
    applyMiniHome()
    tellMusicPlaying()
end sub

' Home's top-right HUD makes room for the bar while an audio
' session is parked (Android's Home draws the mini player in
' its own HUD row and the row shifts): the shell hands Home
' the snapshot, Home reserves the width in drawHud. The
' bar's expansion rides along (miniExpanded): the focused
' bar is wider than the rest bar, and Home's reserve grows
' with it instead of the expanded bar covering the clock
' strip. Called on every park-state and bar-focus change
' (onMiniCardFocus syncs it), so the reserve always matches
' the bar's current width.
sub applyMiniHome()
    shows = m.playerParked and m.miniInfo <> invalid and m.miniInfo.active and not m.miniInfo.isVideo
    if m.baseUtility <> invalid then m.baseUtility.miniRoom = shows
    if m.baseMusic <> invalid then m.baseMusic.miniRoom = shows
    if m.homeScreen = invalid then return
    if m.playerParked and m.miniInfo <> invalid and m.miniInfo.active and not m.miniInfo.isVideo
        m.homeScreen.miniSession = m.miniInfo
        m.homeScreen.miniExpanded = m.miniFocused
    else
        m.homeScreen.miniSession = invalid
        m.homeScreen.miniExpanded = false
    end if
end sub

sub hideMiniBar()
    m.miniGroup.visible = false
end sub

' TvTopRightMiniPlayer (PlayerShell.kt:2828): a 52 dp card
' (280 dp wide, 396 dp with focus within), the cover and
' titles as one focus stop, the play/pause button always,
' Next and Stop revealed by focus within, and the 2 dp
' progress line at the card's foot. Android tweens the
' width 180 ms between the two states; the port snaps
' between the end states.
'
' The card's structure is built ONCE (buildMiniBar) and
' paintMiniBar updates the contents in place — the pattern
' PlayerScreen's paintPip uses for its hit target. The
' session publishes about once a second while parked, and
' the old wipe-and-rebuild paint destroyed the focused
' stop node mid-paint on every publish (the card's
' focusedChild went invalid inside the repaint, which the
' collapse path then answered with a second repaint) and
' re-created the cover Poster every second, re-decoding
' the same artwork. Persistent nodes end both: a repaint
' never removes a node from the card.
sub buildMiniBar()
    card = CreateObject("roSGNode", "Group")
    card.focusable = false
    h = mnBarHeight()
    m.miniBgNode = uiRound(0, 0, 560, h, 28, "0x121420F2")
    card.appendChild(m.miniBgNode)
    m.miniRingNode = uiRing(0, 0, 560, h, 28, 2, "0xFFFFFF1A")
    card.appendChild(m.miniRingNode)
    ' the cover stop: artwork + the two text lines (its click
    ' opens the full player, Android's cover/words onClick)
    cover = uiGroup(0, 0)
    cover.focusable = true
    m.miniCoverFill = uiRound(4, 4, 100, h - 8, 24, "0xFFFFFF14")
    m.miniCoverFill.visible = false
    cover.appendChild(m.miniCoverFill)
    m.miniCoverRing = uiRing(4, 4, 100, h - 8, 24, 4, "0xFFFFFFFF")
    m.miniCoverRing.visible = false
    cover.appendChild(m.miniCoverRing)
    art = uiArt("", 14, 14, 76, 76, 16, "0xFFFFFF14")
    m.miniCoverPoster = art.poster
    cover.appendChild(art.group)
    m.miniTitleLbl = uiLabel("", 106, 22, 100, 30, 13, "semibold", "0xFFFFFFFF", "left")
    cover.appendChild(m.miniTitleLbl)
    m.miniSubLbl = uiLabel("", 106, 56, 100, 24, 10.5, "regular", m.theme.text_secondary, "left")
    cover.appendChild(m.miniSubLbl)
    card.appendChild(cover)
    m.miniCoverGroup = cover
    ' play / pause
    toggle = uiGroup(0, 16)
    toggle.focusable = true
    m.miniToggleBg = uiRound(0, 0, 72, 72, 36, "0xFFFFFF24")
    toggle.appendChild(m.miniToggleBg)
    m.miniToggleIcon = uiIcon("play_arrow", 16, 16, 40, "0xFFFFFFFF")
    toggle.appendChild(m.miniToggleIcon)
    card.appendChild(toggle)
    m.miniToggleGroup = toggle
    ' Next and Stop: in the card from the start, hidden and
    ' unfocusable until focus within reveals them
    nextBtn = uiGroup(0, 16)
    nextBtn.focusable = false
    nextBtn.visible = false
    m.miniNextBg = uiRound(0, 0, 72, 72, 36, "0xFFFFFFFF")
    m.miniNextBg.visible = false
    nextBtn.appendChild(m.miniNextBg)
    m.miniNextIcon = uiIcon("skip_next", 18, 18, 36, "0xFFFFFFFF")
    nextBtn.appendChild(m.miniNextIcon)
    card.appendChild(nextBtn)
    m.miniNextGroup = nextBtn
    stopBtn = uiGroup(0, 16)
    stopBtn.focusable = false
    stopBtn.visible = false
    m.miniStopBg = uiRound(0, 0, 72, 72, 36, "0xFFFFFFFF")
    m.miniStopBg.visible = false
    stopBtn.appendChild(m.miniStopBg)
    m.miniStopIcon = uiIcon("stop", 18, 18, 36, m.theme.text_soft)
    stopBtn.appendChild(m.miniStopIcon)
    card.appendChild(stopBtn)
    m.miniStopGroup = stopBtn
    ' the progress line at the card's foot
    m.miniProgTrack = uiRect(14, h - 4, 100, 4, "0xFFFFFF14")
    card.appendChild(m.miniProgTrack)
    m.miniProgFill = uiRect(14, h - 4, 0, 4, m.theme.accent_light)
    m.miniProgFill.visible = false
    card.appendChild(m.miniProgFill)
    m.miniGroup.appendChild(card)
    m.miniCard = card
    card.observeField("focusedChild", "onMiniCardFocus")
end sub

sub paintMiniBar()
    info = m.miniInfo
    if not m.playerParked or info = invalid or not info.active or info.isVideo
        hideMiniBar()
        return
    end if
    if m.miniCard = invalid then buildMiniBar()
    card = m.miniCard
    focused = m.miniFocused
    active = activeScreenNode()
    isHome = m.homeScreen <> invalid and rkSameNode(active, m.homeScreen)
    ' these have no clock in the corner either
    if active <> invalid and active.subtype() = "SocialScreen" then isHome = true
    if active <> invalid and active.subtype() = "UtilityScreen" and active.mode = "guide" then isHome = true
    w = mnBarWidth(focused)
    h = mnBarHeight()
    x = mnBarX(focused, isHome)
    y = mnBarTop(isHome)
    ' the right edge stays pinned in both states (Android
    ' tweens the width itself over 180 ms; the port snaps
    ' between the two end states — a slide would overshoot
    ' the pinned edge mid-flight)
    card.translation = [x, y]
    m.miniBgNode.width = w
    m.miniBgNode.height = h
    m.miniRingNode.width = w
    m.miniRingNode.height = h
    stops = mnBarStops(focused)
    ' the one that's picked, by its name
    on_ = ""
    if focused and m.miniIdx < stops.Count() then on_ = stops[m.miniIdx]
    ' button geometry from the right edge: 12 px end padding,
    ' 72 px circles, 4 px gaps; at rest the toggle sits alone
    toggleX = w - 12 - 72
    nextX = toggleX - 76
    stopX = nextX - 76
    ' the cover stop: artwork + the two text lines (its click
    ' opens the full player, Android's cover/words onClick)
    coverW = toggleX - 8
    if focused then coverW = stopX - 8
    m.miniCoverFill.visible = (on_ = "cover")
    m.miniCoverFill.width = coverW - 4
    m.miniCoverFill.height = h - 8
    ' the page under it keeps its own highlight, so this one has the same
    ' white ring to say where the remote is
    m.miniCoverRing.visible = (on_ = "cover")
    m.miniCoverRing.width = coverW - 4
    m.miniCoverRing.height = h - 8
    ' the cover's poster swaps only when the artwork itself
    ' changes — the same uri re-set every publish would
    ' re-decode the image every second
    if info.artwork <> m.miniArtUri
        m.miniArtUri = info.artwork
        rkArt(m.miniCoverPoster, info.artwork)
    end if
    m.miniTitleLbl.text = info.title
    m.miniTitleLbl.width = coverW - 114
    m.miniSubLbl.text = mnSubLine(info.subtitle, info.posMs, info.durMs)
    m.miniSubLbl.width = coverW - 114
    m.miniSubLbl.color = m.theme.text_secondary
    ' play / pause: white at 0.14 under a white glyph at rest,
    ' the port's focused treatment (white fill, dark glyph)
    m.miniToggleGroup.translation = [toggleX, 16]
    iconName = "play_arrow"
    if info.playing then iconName = "pause"
    iconUri = "pkg:/images/icons/" + iconName + ".png"
    if m.miniToggleIcon.uri <> iconUri then m.miniToggleIcon.uri = iconUri
    if on_ = "toggle"
        uiTint(m.miniToggleBg, "0xFFFFFFFF")
        uiTint(m.miniToggleIcon, "0x14141CFF")
    else
        uiTint(m.miniToggleBg, "0xFFFFFF24")
        uiTint(m.miniToggleIcon, "0xFFFFFFFF")
    end if
    ' Next and Stop join the stop walk only while focus is
    ' within the card (Android composes them only then);
    ' their groups stay in the card either way — hidden and
    ' unfocusable at rest — so revealing them destroys
    ' nothing
    m.miniNextGroup.translation = [nextX, 16]
    m.miniNextGroup.visible = focused
    m.miniNextGroup.focusable = focused
    m.miniNextBg.visible = (on_ = "next")
    if on_ = "next"
        uiTint(m.miniNextIcon, "0x14141CFF")
    else
        uiTint(m.miniNextIcon, "0xFFFFFFFF")
    end if
    m.miniStopGroup.translation = [stopX, 16]
    m.miniStopGroup.visible = focused
    m.miniStopGroup.focusable = focused
    m.miniStopBg.visible = (on_ = "stop")
    if on_ = "stop"
        uiTint(m.miniStopIcon, "0x14141CFF")
    else
        uiTint(m.miniStopIcon, m.theme.text_soft)
    end if
    groups = {}
    groups["cover"] = m.miniCoverGroup
    groups["toggle"] = m.miniToggleGroup
    groups["next"] = m.miniNextGroup
    groups["stop"] = m.miniStopGroup
    m.miniStops = []
    for each id in stops
        m.miniStops.Push({ id: id, node: groups[id] })
    end for
    ' the progress line at the card's foot (inset, not
    ' full-bleed: the card is a plain group and does not
    ' clip its children, so a full-width line's square
    ' corners would poke outside the rounded card —
    ' Android clips its line to the card's shape)
    frac = mnFraction(info.posMs, info.durMs)
    m.miniProgTrack.width = w - 28
    m.miniProgFill.color = m.theme.accent_light
    fillW = int((w - 28) * frac)
    if frac > 0.0 and fillW > 0
        m.miniProgFill.width = fillW
        m.miniProgFill.visible = true
    else
        m.miniProgFill.visible = false
    end if
    m.miniGroup.visible = true
    ' a repaint while the bar holds focus must not strand
    ' the focus: the stop nodes persist across paints, so
    ' the focused stop is still in the tree — re-assert it
    if focused and m.miniIdx < m.miniStops.Count()
        m.miniStops[m.miniIdx].node.setFocus(true)
    end if
    ' keep the tracked stop inside the visible set
    if m.miniIdx >= stops.Count() then m.miniIdx = stops.Count() - 1
end sub

' The card's focus sync (the exit confirm's pattern): the
' tracked stop follows the card's focused child; focus
' entering expands the card, focus leaving collapses it.
sub onMiniCardFocus(event as object)
    node = invalid
    if event <> invalid then node = event.getRoSGNode()
    if node = invalid or m.miniCard = invalid or not rkSameNode(node, m.miniCard) then return
    fc = node.focusedChild
    if fc = invalid
        if m.miniFocused
            m.miniFocused = false
            if m.miniFocusSrc = "bar" then m.miniFocusSrc = ""
            paintMiniBar()
            applyMiniHome()
        end if
        return
    end if
    idx = -1
    for i = 0 to m.miniStops.Count() - 1
        if rkSameNode(fc, m.miniStops[i].node)
            idx = i
            exit for
        end if
    end for
    if idx < 0 then return
    ' repaint only on a real change (gaining focus, or the
    ' stop moving): paintMiniBar's own focus restore lands
    ' here too and must not loop
    changed = false
    if not m.miniFocused
        m.miniFocused = true
        m.miniFocusSrc = "bar"
        changed = true
    end if
    if idx <> m.miniIdx
        m.miniIdx = idx
        changed = true
    end if
    if changed
        paintMiniBar()
        applyMiniHome()
    end if
end sub

' Up from a browse page's top (or Home's HUD ask): focus the
' parked session's surface — the bar's cover, or the PiP.
sub focusMini()
    if not m.playerParked or m.playerScreen = invalid then return
    info = m.miniInfo
    if info <> invalid and info.active and info.isVideo
        m.playerScreen.callFunc("focusPip")
        ' the focus source is published NOW, synchronously:
        ' the player's own word (pipFocus, flipped by
        ' paintPip's hasFocus poll) lands up to a tick later,
        ' and a Down/Left/Right pressed in between would be
        ' routed as a page key while focus already sits on
        ' the PiP. The poll stays as the backstop — it
        ' clears the source when the PiP's focus goes away
        ' (onPipFocus) and re-asserts it if it ever drifts.
        m.miniFocusSrc = "pip"
        return
    end if
    if m.miniCard = invalid then paintMiniBar()
    if m.miniStops.Count() > 0
        m.miniIdx = 0
        m.miniStops[0].node.setFocus(true)
    end if
end sub

sub activateMiniStop()
    if m.playerScreen = invalid then return
    stopId = ""
    if m.miniIdx < m.miniStops.Count() then stopId = m.miniStops[m.miniIdx].id
    if stopId = "cover"
        unparkPlayer()
    else if stopId = "toggle"
        m.playerScreen.callFunc("miniToggle")
    else if stopId = "next"
        m.playerScreen.callFunc("miniNext")
    else if stopId = "stop"
        ' stopSession publishes an inactive sessionInfo; the
        ' shell destroys the parked node as it lands
        m.playerScreen.callFunc("stopSession")
    end if
end sub

' Keys while the mini bar holds focus (the scene routes them
' here before its own back/shuttle logic): Left walks the
' stops and leaves to the sidebar at the cover, Right leaves
' to the page at the last stop, Down and Back return to the
' page, OK activates.
function miniBarKey(key as string) as boolean
    rkPageKey(key, true)
    if key = "left"
        if m.miniIdx > 0
            m.miniStops[m.miniIdx - 1].node.setFocus(true)
        else if not rkLeftStays()
            focusSidebar()
        end if
        return true
    end if
    if key = "right"
        if m.miniIdx < m.miniStops.Count() - 1
            m.miniStops[m.miniIdx + 1].node.setFocus(true)
        else
            focusContent()
        end if
        return true
    end if
    if key = "down" or key = "back"
        focusContent()
        return true
    end if
    if key = "OK"
        activateMiniStop()
        return true
    end if
    if key = "play" or key = "fastforward" or key = "rewind"
        if m.playerScreen <> invalid then m.playerScreen.callFunc("miniMediaKey", key)
        return true
    end if
    return true
end function

' "Try the demo" on the pairing page: the same app, paired with the server
' inside it (components/tasks/DemoServerTask.brs)
sub startDemo()
    if vaultDemoOn() then return
    ' it has been open since the last time somebody tried it
    if m.demoTask <> invalid and m.demoTask.open
        onDemoOpen()
        return
    end if
    if m.demoTask <> invalid then return
    m.pairingScreen.demoState = "opening"
    m.demoTask = CreateObject("roSGNode", "DemoServerTask")
    m.demoTask.door = vaultDemoPort()
    m.demoTask.observeField("open", "onDemoOpen")
    m.demoTask.observeField("failed", "onDemoFailed")
    m.demoTask.control = "run"
end sub

sub onDemoOpen()
    if isPaired()
        ' only a launch with ?demo= gets here: the real place gives way
        teardownPlayer()
        backToPairing()
    end if
    if not m.global.hasField("demo") then m.global.addFields({ demo: false })
    m.global.demo = true
    if not vaultHasRecord() then vaultKeepDemo(true)
    m.gatePicked = true
    showShell()
end sub

sub onDemoFailed()
    m.demoTask = invalid
    vaultKeepDemo(false)
    if isPaired() then return
    showPairing()
    m.pairingScreen.demoState = "failed"
end sub

sub handleDeepLink(args as dynamic)
    if rkType(args) = "roAssociativeArray" and args.demo <> invalid
        m.linkPlace = lkPlace(args)
        startDemo()
        return
    end if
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
        ' a real server to pair with: the demo steps aside
        if vaultDemoOn() then unpairToPairing()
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
    place = lkPlace(args)
    if place <> invalid
        m.linkPlace = place
        ' no server yet, roku's own test starts like that: the demo has something to open
        if isPaired() then openLinked() else startDemo()
        return
    end if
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
' TvCinemaExitConfirmDialog (PlayerShell.kt): Back on the
' TV sidebar asks "Exit SoulSync?" before the app closes —
' Stay (focused first) returns focus to the sidebar, Exit
' App ends the channel (main.brs observes exitApp), and
' Back dismisses to Stay, as the dialog's
' onDismissRequest = onStay. The dialog is built in code
' with REAL focus on its two pill buttons (the gate /
' profile-sheet pattern), not a painted index.
sub buildExitConfirm()
    ' Built once, lazily (m.theme exists by the first
    ' show): the panel is Android's two-stop vertical
    ' gradient (#FA141828 over #FA0B0E18), baked at the
    ' panel's exact frame by make_assets.py (exit_panel
    ' .png — a two-color ramp cannot be tinted in-scene),
    ' with the 1 dp white@0.16 border as a ring over it.
    panel = CreateObject("roSGNode", "Poster")
    panel.uri = "pkg:/images/ui/exit_panel.png"
    panel.width = 840
    panel.height = 480
    panel.loadWidth = 840
    panel.loadHeight = 480
    panel.loadDisplayMode = "scaleToFit"
    m.exitBody.appendChild(panel)
    ring = uiRing(0, 0, 840, 480, 48, 2, "0xFFFFFF29")
    m.exitBody.appendChild(ring)
    brand = CreateObject("roSGNode", "Poster")
    brand.uri = "pkg:/images/logo_mark.png"
    brand.translation = [374, 52]
    brand.width = 92
    brand.height = 92
    brand.loadWidth = 184
    brand.loadHeight = 184
    brand.loadDisplayMode = "scaleToFit"
    m.exitBody.appendChild(brand)
    ttl = uiLabel("Exit SoulSync?", 56, 168, 728, 56, 22, "extrabold", "0xFFFFFFFF", "center")
    m.exitBody.appendChild(ttl)
    sub2 = uiLabel("Are you sure you want to close the app?", 56, 248, 728, 34, 13.5, "regular", "0xFFFFFFAD", "center")
    m.exitBody.appendChild(sub2)
    m.exitStayBtn = buildExitButton(56, 318, "Stay")
    m.exitStayBg = m.exitStayBtn.getChild(0)
    m.exitStayRing = m.exitStayBtn.getChild(1)
    m.exitStayLabel = m.exitStayBtn.getChild(2)
    m.exitStayBtn.observeField("focusedChild", "onExitFocus")
    m.exitBody.appendChild(m.exitStayBtn)
    m.exitExitBtn = buildExitButton(432, 318, "Exit App")
    m.exitExitBg = m.exitExitBtn.getChild(0)
    m.exitExitRing = m.exitExitBtn.getChild(1)
    m.exitExitLabel = m.exitExitBtn.getChild(2)
    m.exitExitBtn.observeField("focusedChild", "onExitFocus")
    m.exitBody.appendChild(m.exitExitBtn)
    m.exitBuilt = true
end sub

' One of the dialog's weight-1 pill buttons (CircleShape):
' a focusable group holding fill, border ring and label,
' 352 wide, ~88 tall (12 dp vertical padding around the
' 14 sp line).
function buildExitButton(x as integer, y as integer, text as string) as object
    btn = CreateObject("roSGNode", "Group")
    btn.translation = [x, y]
    btn.focusable = true
    bg = uiRound(0, 0, 352, 88, 44, "0xFFFFFF24")
    btn.appendChild(bg)
    ring = uiRing(0, 0, 352, 88, 44, 2, "0xFFFFFF47")
    btn.appendChild(ring)
    lbl = uiLabel(text, 0, 22, 352, 44, 14, "extrabold", "0xFFFFFFFF", "center")
    btn.appendChild(lbl)
    return btn
end function

sub showExitConfirm()
    m.exitOpen = true
    m.exitChoice = "stay"
    if not m.exitBuilt then buildExitConfirm()
    styleExitButtons()
    m.exitGroup.visible = true
    ' dialog entrance (the shell overlay spec — the Android
    ' dialog names none of its own): fade 240, the panel
    ' swells from 0.97 over 260 around its own centre.
    m.exitGroup.opacity = 0.0
    anFade(m.exitGroup, 1.0, 240.0)
    m.exitBody.scaleRotateCenter = [420, 240]
    m.exitBody.scale = [0.97, 0.97]
    anAdd({ node: m.exitBody, field: "scale", from: [0.97, 0.97], to: [1.0, 1.0], dur: 260.0, delay: 0.0, ease: "fosi", tag: "", mode: "tween" })
    ' REAL focus on Stay (Android: Stay's requester wins
    ' the dialog's initial focus).
    m.exitStayBtn.setFocus(true)
end sub

sub hideExitConfirm()
    m.exitOpen = false
    if m.exitGroup <> invalid then anFade(m.exitGroup, 0.0, 180.0, "exitout")
end sub

sub onExitFocus()
    ' Focus moved between the buttons: keep the tracked
    ' choice in step with the node that actually holds it
    ' (the gate's OK rule).
    if m.exitExitBtn <> invalid and m.exitExitBtn.hasFocus()
        m.exitChoice = "exit"
    else if m.exitStayBtn <> invalid and m.exitStayBtn.hasFocus()
        m.exitChoice = "stay"
    end if
    styleExitButtons()
end sub

sub styleExitButtons()
    ' TvCinemaExitConfirmDialog's colors: Stay rests at
    ' white@0.14 with a white@0.28 border and fills white
    ' (ink label) when focused; Exit App rests at Danger
    ' 0x28 with a Danger 0x66 border and fills Danger
    ' (border #FCA5A5) when focused.
    if m.exitStayBg = invalid then return
    if m.exitChoice = "stay"
        uiTint(m.exitStayBg, "0xFFFFFFFF")
        uiTint(m.exitStayRing, "0xFFFFFFFF")
        m.exitStayLabel.color = m.theme.ink
        uiTint(m.exitExitBg, thAlpha(m.theme.danger, "28"))
        uiTint(m.exitExitRing, thAlpha(m.theme.danger, "66"))
        m.exitExitLabel.color = "0xFFFFFFFF"
    else
        uiTint(m.exitStayBg, "0xFFFFFF24")
        uiTint(m.exitStayRing, "0xFFFFFF47")
        m.exitStayLabel.color = "0xFFFFFFFF"
        uiTint(m.exitExitBg, m.theme.danger)
        uiTint(m.exitExitRing, "0xFCA5A5FF")
        m.exitExitLabel.color = "0xFFFFFFFF"
    end if
end sub

function onExitKey(key as string) as boolean
    if key = "left" or key = "right"
        if m.exitChoice = "stay"
            m.exitChoice = "exit"
            if m.exitExitBtn <> invalid then m.exitExitBtn.setFocus(true)
        else
            m.exitChoice = "stay"
            if m.exitStayBtn <> invalid then m.exitStayBtn.setFocus(true)
        end if
        styleExitButtons()
        return true
    end if
    if key = "OK"
        ' the node holding focus decides (the gate's OK
        ' rule); the tracked choice is the fallback.
        choice = m.exitChoice
        if m.exitExitBtn <> invalid and m.exitExitBtn.hasFocus() then choice = "exit"
        if m.exitStayBtn <> invalid and m.exitStayBtn.hasFocus() then choice = "stay"
        if choice = "exit"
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
    ' a key that still reaches the scene while the saver is up wakes it too
    if m.saverOpen
        closeSaver()
        return true
    end if
    ' The parked session's surfaces: the mini bar's keys are
    ' its own while it holds focus; the PiP releases focus
    ' back to the page on Down/Left/Right (its OK is the
    ' player's, its Back is the page's own Back below)
    if m.miniFocusSrc = "bar" then return miniBarKey(key)
    if m.miniFocusSrc = "pip"
        if key = "down" or key = "left" or key = "right"
            focusContent()
            return true
        end if
    end if
    ' Media keys reach the parked session when the page
    ' leaves them unhandled (Android's media session drives
    ' the coordinator from anywhere)
    if m.playerParked and (key = "play" or key = "fastforward" or key = "rewind")
        if m.playerScreen <> invalid then m.playerScreen.callFunc("miniMediaKey", key)
        return true
    end if
    ' Up at a page's top edge, left unhandled by the page,
    ' lands on the parked session's surface (the bar, or
    ' the PiP) — Android's floating header takes focus the
    ' same way
    if key = "up" and m.playerParked and m.miniFocusSrc = "" and m.focusTarget = "content"
        focusMini()
        return true
    end if
    ' Focus shuttle between the sidebar and the page: the
    ' page returns left-at-row-start unhandled, the sidebar
    ' returns right unhandled, and the scene moves focus
    ' across — expanding the drawer on the way in, collapsing
    ' it on the way out, as Android TV's rail does.
    if key = "left" and m.focusTarget = "content"
        ' clicked fast along a row: it ends at the first card
        if not rkLeftStays() then focusSidebar()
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
    full = { HomeScreen: true, DetailScreen: true, LibraryScreen: true, PersonScreen: true, UnownedScreen: true, CollectionScreen: true, VideoPlaylistsScreen: true, SocialScreen: true, ShareScreen: true, SearchScreen: true, PartyStartScreen: true, PartyRoomScreen: true, MusicScreen: true, MusicDetailScreen: true, DownloadsScreen: true, SettingsScreen: true, ListeningScreen: true }
    if full.DoesExist(node.subtype())
        node.translation = [0, 0]
    else
        node.translation = [300, 0]
    end if
end sub

' ------------------------------------------------------------ the screensaver
'
' android's ScreensaverHost: soul city starts itself after the quiet
' while this roku's Settings ask for (5 min unless changed; Off never),
' never over a video, and a video that starts takes the screen back. any
' key wakes it and does nothing else; focus goes back exactly where it
' was. while ours is due the roku's own screensaver is held off (android
' keeps the screen on the same way), and let go after ours has shown two
' hours, so the tv still sleeps by its own settings. the rules are
' citylogic.brs's (cyShouldStart, cyKeepAwake, cyTrackInput, cyBlocked).

sub saverInit()
    m.saver = m.top.findNode("soulCity")
    m.saverOpen = false
    ' roku's store allows no screensaver inside an app: that package comes
    ' without the city, and the roku's own one shows
    if m.saver = invalid then return
    m.saverOpenedAt = 0.0
    m.saverFocus = invalid
    m.saverClock = CreateObject("roTimespan")
    m.saverDev = CreateObject("roDeviceInfo")
    m.saverInput = { lastInput: 0.0, lastPoke: -99.0 }
    ' the app's own pages stay loaded underneath (62 MB of textures on the
    ' kids' home, measured with r2d2_bitmaps on a streaming stick 4k whose
    ' ceiling is 100 MB), so over the app the city takes the 2/3 art: 15 MB
    ' instead of 31 (RunScreenSaver, with nothing underneath, keeps 1:1)
    m.saver.art = "hd"
    m.saver.observeField("wake", "onSaverWake")
    m.saverTimer = CreateObject("roSGNode", "Timer")
    m.saverTimer.duration = 10
    m.saverTimer.repeat = true
    m.saverTimer.observeField("fire", "onSaverTimer")
    m.top.appendChild(m.saverTimer)
    m.saverTimer.control = "start"
end sub

function saverNow() as float
    return m.saverClock.TotalMilliseconds() / 1000.0
end function

' a pairing screen, the who's-watching gate or a video keeps it off
function saverBlocked() as boolean
    if m.focusTarget = "pairing" or m.gateOpen then return true
    return cyBlocked(m.miniInfo, false)
end function

sub onSaverTimer()
    now = saverNow()
    m.saverInput = cyTrackInput(m.saverInput, now, m.saverDev.TimeSinceLastKeypress())
    idle = now - m.saverInput.lastInput
    prefs = dpLoad()
    minutes = prefs.saver_idle
    blocked = saverBlocked()
    if m.saverOpen
        if blocked
            closeSaver()
        else
            m.saver.marquee = cyMarquee(m.miniInfo)
            m.saver.ambient = cyAmbient(prefs.saver_audio, m.miniInfo)
        end if
    else if cyShouldStart(idle, minutes, m.saverOpen, blocked)
        openSaver()
    end if
    if cyKeepAwake(minutes, m.saverOpen, now - m.saverOpenedAt, idle)
        m.top.saverPoke = true
        m.saverInput.lastPoke = now
    end if
end sub

' the node that holds focus now, deepest first
function saverFocusLeaf() as dynamic
    node = m.top
    while node <> invalid
        nxt = node.focusedChild
        if nxt = invalid or rkSameNode(nxt, node) then exit while
        node = nxt
    end while
    return node
end function

sub cityWeather()
    if m.weather = invalid
        m.saver.forecast = invalid
        return
    end if
    label = sbWeatherTempLabel(m.weather)
    if m.weather.condition <> invalid then label = label + "  " + m.weather.condition
    clouds = 0.28
    if m.weather.cloudCover <> invalid then clouds = m.weather.cloudCover / 100.0
    m.saver.forecast = {label:label,scene:m.weather.scene,clouds:clouds}
end sub

sub openSaver()
    if m.saver = invalid or m.saverOpen or saverBlocked() then return
    m.saverFocus = saverFocusLeaf()
    m.saverOpen = true
    cityWeather()
    fireShellApi("cityBoards","/api/player/continue?limit=30")
    m.saverOpenedAt = saverNow()
    prefs = dpLoad()
    m.saver.marquee = cyMarquee(m.miniInfo)
    m.saver.visible = true
    m.saver.running = true
    ' the remote's keys go to the saver, so any key (back included) wakes it;
    ' left on the page underneath they moved focus there unseen and the saver
    ' never heard them (closeSaver puts focus back where it was)
    m.saver.setFocus(true)
    if m.homeScreen <> invalid then m.homeScreen.saverUp = true
    m.saver.ambient = cyAmbient(prefs.saver_audio, m.miniInfo)
end sub

sub onSaverWake()
    if m.saverOpen then closeSaver()
end sub

sub closeSaver()
    if not m.saverOpen then return
    m.saverOpen = false
    m.saver.ambient = false
    m.saver.running = false
    m.saver.boards = []
    m.saver.forecast = invalid
    m.saver.visible = false
    m.saverInput.lastInput = saverNow()
    if m.homeScreen <> invalid then m.homeScreen.saverUp = false
    back = m.saverFocus
    m.saverFocus = invalid
    ' the page it covered, exactly where it was (a node that left the
    ' tree meanwhile gives way to the content column)
    if back <> invalid and not rkSameNode(back, m.top) and back.getParent() <> invalid
        back.setFocus(true)
    else
        focusContent()
    end if
end sub
