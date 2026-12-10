' MainScene — shell of the channel.
' Translation of the Android TV app's PlayerShell (PlayerShell.kt,
' Android main dece11d) at shell scope: left sidebar navigation
' with a content area to the right; until a server is paired, the
' pairing screen takes over the whole scene. Home is the default
' landing screen; the other destinations are later milestones.
'
' DIVERGENCE (audit A6): the shipped Sidebar scaffold's
' destinations/order/labels predate the current TV sidebar
' (Search first, "Live Guide", per-profile order/hiding). The
' sidebar is its own milestone; this shell routes what exists.

sub init()
    m.sidebar = m.top.findNode("sidebar")
    m.contentRoot = m.top.findNode("contentRoot")
    m.pairingScreen = m.top.findNode("pairingScreen")
    m.homeScreen = invalid
    m.focusTarget = ""

    m.sidebar.observeField("selectedDestination", "onDestinationSelected")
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

sub showPairing()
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
        focusHome()
    end if
end sub

sub ensureHome()
    if m.homeScreen <> invalid then return
    home = CreateObject("roSGNode", "HomeScreen")
    if home = invalid then return
    m.contentRoot.appendChild(home)
    home.observeField("deviceRevoked", "onHomeRevoked")
    home.observeField("navigateRequest", "onHomeNavigate")
    home.observeField("playRequest", "onHomePlay")
    m.homeScreen = home
end sub

sub focusHome()
    if m.homeScreen = invalid then return
    m.homeScreen.setFocus(true)
    m.focusTarget = "home"
end sub

sub focusSidebar()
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
    m.contentRoot.removeChild(m.homeScreen)
    m.homeScreen = invalid
    m.sidebar.visible = false
    m.top.removeChild(m.pairingScreen)
    fresh = CreateObject("roSGNode", "PairingScreen")
    m.top.appendChild(fresh)
    m.pairingScreen = fresh
    m.pairingScreen.observeField("paired", "onPairingCompleted")
    showPairing()
end sub

sub onDestinationSelected()
    destination = m.sidebar.selectedDestination
    if destination = "Home"
        showShell()
        return
    end if
    ' TODO(milestone: screens): swap the screen under contentRoot for
    ' the selected destination. See PARITY.md.
    print "SoulSync: navigate to "; destination
    ' the tap was on the sidebar; focus returns to Home, the only
    ' built destination, so the shell never strands focus
    if m.homeScreen <> invalid then focusHome()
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
    ' TODO(milestone: deeplink): route contentId/mediaType like the Android
    ' TV app's deep-link scroll-to handling.
    print "SoulSync: deep link "; args
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    ' Focus shuttle between the sidebar and Home: Home returns
    ' left-at-row-start unhandled, the sidebar returns
    ' everything unhandled, and the scene moves focus across.
    if key = "left" and m.focusTarget = "home"
        focusSidebar()
        return true
    end if
    if key = "right" and m.focusTarget = "sidebar"
        focusHome()
        return true
    end if
    if key = "back"
        if m.pairingScreen.visible then return false ' let the scene close
        if m.focusTarget = "sidebar"
            focusHome()
            return true
        end if
    end if
    return false
end function
