' MainScene — shell of the channel.
' Mirrors the Android TV app's PlayerShell: left sidebar navigation with a
' content area to the right. Until a server is paired, the pairing screen
' takes over the whole scene.

sub init()
    m.sidebar = m.top.findNode("sidebar")
    m.contentRoot = m.top.findNode("contentRoot")
    m.pairingScreen = m.top.findNode("pairingScreen")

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
    m.pairingScreen.visible = true
    m.pairingScreen.setFocus(true)
end sub

sub onPairingCompleted()
    if m.pairingScreen.paired = true then showShell()
end sub

sub showShell()
    m.pairingScreen.visible = false
    m.sidebar.visible = true
    m.sidebar.setFocus(true)
end sub

sub onDestinationSelected()
    destination = m.sidebar.selectedDestination
    ' TODO(milestone: screens): swap the screen under contentRoot for the
    ' selected destination (Home, Movies, TV, Music, YouTube, Podcasts,
    ' Audiobooks, Guide, Watchlist, Search, Settings). See PARITY.md.
    print "SoulSync: navigate to "; destination
end sub

sub handleDeepLink(args as dynamic)
    ' TODO(milestone: deeplink): route contentId/mediaType like the Android
    ' TV app's deep-link scroll-to handling.
    print "SoulSync: deep link "; args
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if key = "back"
        if m.pairingScreen.visible then return false ' let the scene close
    end if
    return false
end function
