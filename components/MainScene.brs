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
    if m.stubScreen <> invalid then m.stubScreen.visible = false
    if m.homeScreen <> invalid then m.homeScreen.visible = true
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
    home.observeField("navigateRequest", "onHomeNavigate")
    home.observeField("playRequest", "onHomePlay")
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

sub showHomeScreen()
    ensureHome()
    if m.stubScreen <> invalid then m.stubScreen.visible = false
    m.onStub = false
    m.profileStubOpen = false
    if m.homeScreen <> invalid
        m.homeScreen.visible = true
        m.homeScreen.callFunc("startHome")
    end if
end sub

sub showStub(label as string)
    ensureStub()
    if m.stubScreen = invalid
        showHomeScreen()
        return
    end if
    if m.homeScreen <> invalid then m.homeScreen.visible = false
    m.stubScreen.labelText = label
    m.stubScreen.visible = true
    m.onStub = true
    m.profileStubOpen = false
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
        m.profileReturnOnStub = m.onStub
        m.profileReturnLabel = ""
        if m.onStub then m.profileReturnLabel = m.stubScreen.labelText
        m.profileStubOpen = true
    end if
    if m.homeScreen <> invalid then m.homeScreen.visible = false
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
        if m.homeScreen <> invalid then m.homeScreen.visible = true
    end if
end sub

sub focusContent()
    m.sidebar.callFunc("collapseSidebar")
    if (m.onStub or m.profileStubOpen) and m.stubScreen <> invalid
        m.stubScreen.setFocus(true)
    else if m.homeScreen <> invalid
        m.homeScreen.setFocus(true)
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
    m.contentRoot.removeChild(m.homeScreen)
    m.homeScreen = invalid
    if m.stubScreen <> invalid
        m.contentRoot.removeChild(m.stubScreen)
        m.stubScreen = invalid
    end if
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

sub onHomeNavigate()
    req = m.homeScreen.navigateRequest
    ' TODO(milestone: screens): route to the destination screen
    ' (MovieDetail, ShowDetail, EpisodeDetail, AlbumDetail, ...).
    print "SoulSync: home navigate "; req.destination; " "; req.id
end sub

sub onHomePlay()
    req = m.homeScreen.playRequest
    ' TODO(milestone: player): hand the play request to the
    ' playback coordinator (stream URLs are token-bearing per
    ' the player milestone's server spec).
    print "SoulSync: home play "; req.itemType; " "; req.itemId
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
            if m.onStub
                ' Back pops to Home, as the Android back stack
                ' pops to the root destination.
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
