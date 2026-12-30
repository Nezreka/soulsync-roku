' Sidebar — the TV player's navigation, rendering the
' model from source/player/sidebarlogic.brs.
'
' TRANSLATION (method rule, Dec 10, 2026): PlayerSidebar +
' the TV rail/drawer chrome around it (PlayerShell.kt,
' Android main dece11d, 0.8.4), at TV scope:
'   - Collapsed, the sidebar is the floating glass pill on
'     the left edge: brand mark, profile avatar (when a
'     profile is signed in), Search, Home, Menu — in that
'     order, the selected place's mark in the accent light.
'   - Focus landing on it expands the floating drawer:
'     brand header (server name, weather label), the
'     profile row, then the scrolling places — the fixed
'     places, WATCH and LISTEN in the profile's own order,
'     the footer — with focus on the active place's row.
'   - A focused row is Android TV's white pill with ink
'     text; the selected place keeps the accent wash and
'     the accent-light bar. Count badges ride the Watching
'     now and Notifications rows; the TV pill shows none
'     (its marks are brand / avatar / Search / Home / Menu
'     only, as on Android).
' Geometry is Android's dp x 1.5: drawer 264 dp wide with
' 14 dp margins, rows 33 dp tall, the pill 46 dp wide.
'
' DIVERGENCE: no rounded corners, gradients or shadows in
' SceneGraph (the port's standing note): the drawer's
' vertical gradient and pill shape are flat rectangles, the
' header's three-color accent bar is the accent light
' alone, and the brand mark is the channel's icon, static
' (Android's SoulSyncAnimatedBrandMark breathes).
' The ambient sky (SidebarSky / WeatherScene /
' HolidayScene) and the holiday props
' (SidebarHolidayProps) ARE drawn — see the sky section at
' the bottom of this file: a sprite-and-timer
' reconstruction over the conditions AA in sidebarlogic
' .brs, the sprites baked offline by tools/make_assets.py
' (android bakes its own at runtime and blurs them).
' DIVERGENCE (platform): no additive blending and no
' blur in SceneGraph, so glows and fireworks read
' flatter than Android's LIGHTER passes — plain alpha
' sprites, layered. Sun rays are one baked fan poster
' (android strokes seven triangles a frame); the star
' field is one baked poster, so stars share one twinkle
' where android twinkles each; wind ribbons are baked
' streak posters, not stroked trails; the planet rides
' along but the satellite and shooting stars are not
' ported (transient garnish with no sprite equivalent
' worth its nodes).
' DIVERGENCE: when the rail is hidden (the toggle), Android
' brings the drawer back from a menu button in the page
' header; Roku has no shell header, so the shell's Left
' shuttle still opens the drawer — the only way back, and
' the toggle row then offers "Pin Sidebar Rail".
'
' Inputs (modelData, one AA replaced whole by the shell):
'   settings:    hmParseSettings' AA (this profile)
'   theme:       thThemeFor's AA for this profile (source/
'                player/theme.brs) — the accent, ink and
'                text tokens the rows render from; a new
'                theme re-renders the whole sidebar with
'                the model, as Android's recomposition
'                does. The drawer's and pill's grounds are
'                NOT theme tokens: Android draws them from
'                fixed literals (the floating drawer's
'                0xF60A0C15 gradient, the pill's 0xC40A0C16),
'                so they stay literals here too.
'   serverPrefs: sbParseServerPrefs' AA (the envelope's
'                server object)
'   libraries:   HomeScreen's ownPageLibraries
'   isAdmin / isGuest / watchingCount / notifyCount
'   profileName: the pairing record's profile name
'   avatarUrl:   the active profile's resolved avatar URL
'   serverName:  PlayerNavPrefs.serverName ("SoulSync"
'                until the admin names the server)
'   weatherLabel: SidebarWeatherLabel's text ("" for none)
'   weather:     sbParseWeather's AA — the sky's input;
'                only a changed discrete sky kind rebuilds
'                the scene (see skySignature), never a
'                landing on its own
'   railHidden:  the shell's tvSidebarHidden
'   current:     {dest, id, mediaType} — where the shell is
'   sidesOff:    the sides off for the server (soulsync #2783)
' The derivation (effective order/hidden, the model) runs
' here, through sidebarlogic, so a new modelData re-derives
' the whole sidebar — a profile switch is a new modelData.
' A re-derivation is a data landing, though: Android's
' recomposition rebuilds the rows without moving the
' drawer's focus or scroll, so onModelData captures the
' focused row's key and the scroll offset before the
' rebuild and restores them after (falling back to the
' selected row only when the focused row is gone). Focus
' moves on open / close / selection, never on data.
' The avatar circle's ground is SoulSyncColors.Accent —
' the profile's theme accent (ProfileAvatarCircle's
' default containerColor), emerald until a theme lands.

' ------------------------------------------------------------ geometry
' PlayerSidebar's TV form at android's own scale (2 px per dp): the drawer
' floats 14 dp in from the left, top and bottom, 264 dp wide, r 22 dp; its
' column pads 8 dp; rows pad 7 dp around a 19 dp icon and 14 sp label

function sbDrawerX() as integer
    return 28
end function

function sbDrawerW() as integer
    return 528
end function

function sbColX() as integer
    return 44
end function

function sbColW() as integer
    return 496
end function

function sbRowH() as integer
    return 68
end function

function sbSectionH() as integer
    return 62
end function

function sbDividerH() as integer
    return 34
end function

function sbListTop(hasProfile as boolean) as integer
    ' header 76 + 20 spacer below the 44 px column top; the profile row
    ' 80 + 12 under it
    if hasProfile then return 44 + 76 + 20 + 80 + 12
    return 44 + 76 + 20
end function

function sbListBottom() as integer
    return 1080 - 28 - 16
end function

' ------------------------------------------------------------ lifecycle

sub init()
    m.scrim = m.top.findNode("scrim")
    m.pillGroup = m.top.findNode("pillGroup")
    m.drawerGroup = m.top.findNode("drawerGroup")
    m.headerGroup = m.top.findNode("headerGroup")
    m.profileGroup = m.top.findNode("profileGroup")
    m.listGroup = m.top.findNode("listGroup")
    m.skyGroup = m.top.findNode("skyGroup")
    m.dividerPropsGroup = m.top.findNode("dividerPropsGroup")
    m.cardPropsGroup = m.top.findNode("cardPropsGroup")
    ' the sky and the props at the drawer's foot stop at its round corners.
    ' maskSize and 0.99: uiArt's reasons (ui.brs)
    for each id in ["skyMask", "cardPropsMask"]
        mask = m.top.findNode(id)
        mask.maskUri = "pkg:/images/ui/mask_528x1024_r44.png"
        mask.maskSize = [uiMaskDim(528), uiMaskDim(1024)]
        mask.opacity = 0.99
    end for
    skyInitState()
    ' the sky's frame tick (MainScene's timer idiom): runs
    ' only while the drawer is expanded, as Android's
    ' frame loop runs only while the sky is enabled
    m.skyTimer = CreateObject("roSGNode", "Timer")
    m.skyTimer.duration = 0.15
    m.skyTimer.repeat = true
    m.skyTimer.observeField("fire", "onSkyTick")
    m.top.appendChild(m.skyTimer)
    ' the shell can hide the whole sidebar without
    ' collapsing it (MainScene's unpairToPairing): the
    ' sky's timer follows the sidebar's own visibility,
    ' so no hide path leaves the tick running against an
    ' invisible tree (see onSidebarVisible)
    m.top.observeField("visible", "onSidebarVisible")

    m.expanded = false
    m.railHidden = false
    m.hasProfile = false
    m.profileName = ""
    m.avatarUrl = ""
    m.theme = thDefaultTheme()
    m.avatarColor = m.theme.accent
    m.serverName = "SoulSync"
    m.weatherLabel = ""
    m.model = { rows: [], focusIndex: -1, anySelected: false }
    m.listRows = []
    m.rowNodes = []
    m.focusables = []
    m.focusPos = -1
    m.scrollOffset = 0
    m.listTotalH = 0
    m.profileNodes = invalid
    m.focusIsProfile = false
end sub

sub onModelData()
    input = m.top.modelData
    if input = invalid or rkType(input) <> "roAssociativeArray" then return
    ' capture the drawer's focus + scroll before the
    ' rebuild (see the header: a data landing moves
    ' neither); restored at the end of this sub
    prevFocusKey = ""
    if m.expanded then prevFocusKey = focusKeyAt(m.focusPos)
    settings = hmDefaultSettings()
    serverPrefs = { name: "", sidebar_order: [], sidebar_hidden: [] }
    libraries = []
    isAdmin = false
    isGuest = false
    watchingCount = 0
    notifyCount = 0
    current = { dest: "", id: "", mediaType: "" }
    sidesOff = {}
    visit = invalid
    if input.DoesExist("visit") and rkType(input.visit) = "roAssociativeArray" then visit = input.visit
    if input.DoesExist("sidesOff") and rkType(input.sidesOff) = "roAssociativeArray" then sidesOff = input.sidesOff
    if input.DoesExist("settings") and rkType(input.settings) = "roAssociativeArray" then settings = input.settings
    if input.DoesExist("theme") and rkType(input.theme) = "roAssociativeArray" then m.theme = input.theme
    if input.DoesExist("serverPrefs") and rkType(input.serverPrefs) = "roAssociativeArray" then serverPrefs = input.serverPrefs
    if input.DoesExist("libraries") and rkType(input.libraries) = "roArray" then libraries = input.libraries
    if input.DoesExist("isAdmin") then isAdmin = input.isAdmin = true
    if input.DoesExist("isGuest") then isGuest = input.isGuest = true
    if input.DoesExist("watchingCount") then watchingCount = input.watchingCount
    if input.DoesExist("notifyCount") then notifyCount = input.notifyCount
    asksCount = 0
    if input.DoesExist("asksCount") then asksCount = input.asksCount
    if input.DoesExist("profileName") then m.profileName = hmPrimStr(input.profileName)
    if input.DoesExist("avatarUrl") then m.avatarUrl = hmPrimStr(input.avatarUrl)
    if input.DoesExist("serverName") and hmPrimStr(input.serverName) <> "" then m.serverName = hmPrimStr(input.serverName)
    if input.DoesExist("weatherLabel") then m.weatherLabel = hmPrimStr(input.weatherLabel)
    m.weather = invalid
    if input.DoesExist("weather") and rkType(input.weather) = "roAssociativeArray" then m.weather = input.weather
    ' a landed snapshot supersedes the tick's cached
    ' conditions even when it doesn't rebuild the sky
    m.condStamp = ""
    sig = skySignature()
    if sig <> m.skySig
        m.skySig = sig
        rebuildSky()
    end if
    if input.DoesExist("railHidden") then m.railHidden = input.railHidden = true
    if input.DoesExist("current") and rkType(input.current) = "roAssociativeArray" then current = input.current
    m.hasProfile = m.profileName <> ""
    m.avatarColor = m.theme.accent

    modelInput = {
        order: sbEffectiveOrder(settings, serverPrefs),
        hiddenSet: sbEffectiveHiddenSet(settings, serverPrefs),
        libraries: libraries,
        isAdmin: isAdmin, isGuest: isGuest,
        watchingCount: watchingCount, notifyCount: notifyCount,
        hasProfile: m.hasProfile, profileName: m.profileName,
        railHidden: m.railHidden, current: current,
        sidesOff: sidesOff, visit: visit, demo: input.demo = true, social: input.social = true, asksCount: asksCount
    }
    m.model = sbBuildModel(modelInput)
    rebuildAll()
    if m.expanded
        if prevFocusKey = "" or not restoreFocusKey(prevFocusKey)
            focusModelTarget()
        end if
    end if
end sub

' The identity of a focusable stop, stable across a
' rebuild: "profile", or a row's kind + place id.
function focusKeyAt(fpos as integer) as string
    if fpos < 0 or fpos >= m.focusables.Count() then return ""
    f = m.focusables[fpos]
    if f.isProfile then return "profile"
    row = m.listRows[f.row]
    return row.kind + ":" + row.id
end function

' Put focus back on the stop carrying this key after a
' rebuild; false when that stop is gone (the caller falls
' back to the model's target). The scroll offset is the
' preserved one — scrollToFocused only nudges it when the
' stop fell out of view.
function restoreFocusKey(key as string) as boolean
    for i = 0 to m.focusables.Count() - 1
        if focusKeyAt(i) = key
            m.focusPos = i
            applyFocusStyles()
            scrollToFocused()
            return true
        end if
    end for
    return false
end function

' ------------------------------------------------------------ build

sub rebuildAll()
    buildHeader()
    buildProfileRow()
    buildList()
    buildPill()
    m.pillGroup.visible = (not m.expanded) and (not m.railHidden)
    ' focus is NOT set here: onModelData restores the
    ' preserved stop (or the model's target) after a data
    ' landing, and expandSidebar targets the model's row
    ' when the drawer opens
end sub

sub buildHeader()
    clearGroup(m.headerGroup)
    ' SoulSyncAnimatedBrandMark(28 dp) stands still on tv: its picture in a
    ' 4 dp pad, then the server's name (18 sp extrabold) over the 44x2 dp
    ' rose / accent / sky bar
    brand = CreateObject("roSGNode", "Poster")
    brand.translation = [sbColX() + 12 + 8, 44 + 4 + 8]
    brand.width = 56
    brand.height = 56
    brand.loadWidth = 112
    brand.loadHeight = 112
    brand.loadDisplayMode = "scaleToFit"
    brand.uri = "pkg:/images/logo_mark.png"
    m.headerGroup.appendChild(brand)
    nameX = sbColX() + 12 + 72 + 16
    m.headerGroup.appendChild(uiLabel(m.serverName, nameX, 44 + 14, 390, 44, 18, "extrabold", "0xFFFFFFFF", "left"))
    bar = CreateObject("roSGNode", "Group")
    bar.translation = [nameX, 44 + 14 + 44 + 6]
    bar.appendChild(uiRound(0, 0, 30, 4, 2, "0xF43F5EFF"))
    bar.appendChild(uiRound(29, 0, 30, 4, 0, m.theme.accent_light))
    bar.appendChild(uiRound(58, 0, 30, 4, 2, "0x38BDF8FF"))
    m.headerGroup.appendChild(bar)
    ' a long name takes the whole line: the sky still says the weather
    if m.weatherLabel <> "" and uiTextWidth(m.serverName, 18, "extrabold") < 236
        m.headerGroup.appendChild(uiLabel(m.weatherLabel, sbColX() + sbColW() - 12 - 220, 44 + 4, 220, 28, 10.5, "medium", "0xFFFFFF9E", "right"))
    end if
end sub

sub buildProfileRow()
    clearGroup(m.profileGroup)
    m.profileNodes = invalid
    if not m.hasProfile then return
    ' a pill: white 5% (white when focused), 10 dp x 7 dp padding, the
    ' 26 dp avatar, 13.5 sp bold name, a 16 dp chevron
    g = uiGroup(sbColX(), 44 + 76 + 20)
    bg = uiRound(0, 0, sbColW(), 80, 40, "0xFFFFFF0D")
    g.appendChild(bg)
    g.appendChild(sbAvatar(20, 14, 52))
    name = uiLabel(m.profileName, 92, 0, sbColW() - 92 - 60, 80, 13.5, "bold", "0xFFFFFFFF", "left")
    g.appendChild(name)
    chevron = uiIcon("chevron_right", sbColW() - 20 - 32, 24, 32, m.theme.text_secondary)
    g.appendChild(chevron)
    m.profileGroup.appendChild(g)
    m.profileNodes = { bg: bg, name: name, chevron: chevron }
end sub

' ProfileAvatarCircle: the accent circle with the initial (extrabold, ink)
' under the avatar picture, clipped round
function sbAvatar(x as integer, y as integer, size as integer) as object
    g = uiGroup(x, y)
    g.appendChild(uiRound(0, 0, size, size, size \ 2, m.avatarColor))
    sp = 11.0
    if size > 60 then sp = size / 4.5
    g.appendChild(uiLabel(profileInitial(m.profileName), 0, 0, size, size, sp, "extrabold", "0x000000FF", "center"))
    if m.avatarUrl <> ""
        art = uiArt(m.avatarUrl, 0, 0, size, size, size \ 2, "")
        g.appendChild(art.group)
    end if
    return g
end function

function profileInitial(name as string) as string
    n = name
    while left(n, 1) = " "
        n = mid(n, 2)
    end while
    if n = "" then return "S"
    return ucase(left(n, 1))
end function

sub buildList()
    clearGroup(m.listGroup)
    m.listRows = []
    m.rowNodes = []
    m.focusables = []
    rows = m.model.rows
    start = 0
    if m.hasProfile and rows.Count() > 0 and rows[0].kind = "profile" then start = 1
    for i = start to rows.Count() - 1
        m.listRows.Push(rows[i])
    end for

    viewportH = sbListBottom() - sbListTop(m.hasProfile)
    heights = []
    totalH = 0
    dividerIdx = -1
    for i = 0 to m.listRows.Count() - 1
        h = sbRowH()
        if m.listRows[i].kind = "section" then h = sbSectionH()
        if m.listRows[i].kind = "divider"
            h = sbDividerH()
            dividerIdx = i
        end if
        heights.Push(h)
        totalH = totalH + h
    end for
    ' Android's Spacer(weight = 1f) above the divider: a
    ' short list's footer rests at the bottom of the drawer.
    gap = 0
    if totalH < viewportH and dividerIdx >= 0 then gap = viewportH - totalH
    m.listTotalH = totalH + gap

    y = 0
    m.dividerY = -1
    for i = 0 to m.listRows.Count() - 1
        if i = dividerIdx
            y = y + gap
            m.dividerY = y
        end if
        row = m.listRows[i]
        nodes = buildRow(row, y)
        if nodes <> invalid then m.rowNodes.Push(nodes) else m.rowNodes.Push({ })
        if row.focusable
            m.focusables.Push({ isProfile: false, row: i })
        end if
        y = y + heights[i]
    end for
    if m.hasProfile
        prof = { isProfile: true, row: -1 }
        m.focusables.Unshift(prof)
    end if
    ' the scroll offset survives a rebuild — a data landing
    ' never resets it; it only clamps to the new list
    maxOff = m.listTotalH - (sbListBottom() - sbListTop(m.hasProfile))
    if maxOff < 0 then maxOff = 0
    if m.scrollOffset > maxOff then m.scrollOffset = maxOff
    if m.scrollOffset < 0 then m.scrollOffset = 0
    applyScroll()
end sub

' "WATCH" with android's 1.4 sp tracking: hair spaces between the letters
function sbTracked(text as string) as string
    out = ""
    for i = 1 to len(text)
        if i > 1 then out = out + chr(8202)
        out = out + mid(text, i, 1)
    end for
    return out
end function

function buildRow(row as object, y as integer) as dynamic
    g = uiGroup(sbColX(), y)
    m.listGroup.appendChild(g)
    if row.kind = "section"
        ' SidebarSectionBreak: 10 sp extrabold, 14 dp above, 12 dp in
        g.appendChild(uiLabel(sbTracked(row.label), 24, 28, 400, 24, 10, "extrabold", thAlpha(m.theme.text_secondary, "C7"), "left"))
        return { }
    end if
    if row.kind = "divider"
        g.appendChild(uiRect(8, 16, sbColW() - 16, 2, "0xFFFFFF14"))
        return { }
    end if
    bg = uiRound(0, 0, sbColW(), sbRowH(), sbRowH() \ 2, "0xFFFFFFFF")
    bg.visible = false
    g.appendChild(bg)
    ' the selected place's 3x18 dp accent bar, 8 dp in
    bar = uiRound(16, (sbRowH() - 36) \ 2, 6, 36, 3, m.theme.accent_light)
    bar.visible = false
    g.appendChild(bar)
    glyph = invalid
    if row.glyph <> ""
        glyph = uiIcon(row.glyph, 16 + 6 + 18, (sbRowH() - 38) \ 2, 38, m.theme.text_soft)
        g.appendChild(glyph)
    end if
    labelX = 16 + 6 + 18 + 38 + 24
    badgeW = 0
    badgeBg = invalid
    badgeLbl = invalid
    if row.badge > 0
        text = iplIntStr(row.badge)
        badgeW = uiTextWidth(text, 10.5, "extrabold") + 28
        badgeBg = uiRound(sbColW() - 24 - badgeW, (sbRowH() - 34) \ 2, badgeW, 34, 17, "0x10B98138")
        g.appendChild(badgeBg)
        badgeLbl = uiLabel(text, sbColW() - 24 - badgeW, (sbRowH() - 34) \ 2, badgeW, 34, 10.5, "extrabold", "0x6EE7B7FF", "center")
        g.appendChild(badgeLbl)
    end if
    lbl = uiLabel(row.label, labelX, 0, sbColW() - labelX - 24 - badgeW, sbRowH(), 14, "medium", m.theme.text_soft, "left")
    g.appendChild(lbl)
    return { group: g, bg: bg, bar: bar, glyph: glyph, label: lbl, y: y, h: sbRowH(), state: "" }
end function

sub buildPill()
    clearGroup(m.pillGroup)
    ' the collapsed glass pill: 46 dp wide, 12 dp from the edge, centred;
    ' 12 dp padding, 14 dp between the mark (24 dp in a 4 dp pad), the
    ' 26 dp avatar and the three 18 dp icons
    hasAvatar = m.hasProfile
    height = 24 + 64 + 28 + 36 + 28 + 36 + 28 + 36 + 24
    if hasAvatar then height = height + 52 + 28
    y0 = (1080 - height) \ 2
    x0 = 24
    w = 92
    m.pillGroup.appendChild(uiRound(x0, y0, w, height, w \ 2, "0x0A0C16C4"))
    m.pillGroup.appendChild(uiRing(x0, y0, w, height, w \ 2, 2, "0xFFFFFF24"))
    y = y0 + 24
    brand = CreateObject("roSGNode", "Poster")
    brand.translation = [x0 + (w - 48) \ 2, y + 8]
    brand.width = 48
    brand.height = 48
    brand.loadWidth = 96
    brand.loadHeight = 96
    brand.loadDisplayMode = "scaleToFit"
    brand.uri = "pkg:/images/logo_mark.png"
    m.pillGroup.appendChild(brand)
    y = y + 64 + 28
    if hasAvatar
        m.pillGroup.appendChild(sbAvatar(x0 + (w - 52) \ 2, y, 52))
        y = y + 52 + 28
    end if
    searchTint = "0xFFFFFFC7"
    homeTint = "0xFFFFFFC7"
    cur = { dest: "", id: "", mediaType: "" }
    if m.top.modelData <> invalid and m.top.modelData.DoesExist("current") then cur = m.top.modelData.current
    if sbIsSelected("search", "", cur, false) then searchTint = m.theme.accent_light
    if sbIsSelected("/player", "", cur, false) then homeTint = m.theme.accent_light
    ix = x0 + (w - 36) \ 2
    m.pillGroup.appendChild(uiIcon("search", ix, y, 36, searchTint))
    y = y + 36 + 28
    m.pillGroup.appendChild(uiIcon("home", ix, y, 36, homeTint))
    y = y + 36 + 28
    m.pillGroup.appendChild(uiIcon("menu", ix, y, 36, "0xFFFFFFB8"))
end sub

' ------------------------------------------------------------ focus

function expandSidebar() as boolean
    if m.expanded then return true
    m.expanded = true
    m.scrim.visible = true
    m.drawerGroup.visible = true
    m.pillGroup.visible = false
    ' the sky's animations start over on open, as
    ' Android's props compose fresh when the sky enables
    m.skyT = 0.0
    if m.skyActive then m.skyTimer.control = "start"
    focusModelTarget()
    return true
end function

function collapseSidebar() as boolean
    if not m.expanded then return true
    m.expanded = false
    m.scrim.visible = false
    m.drawerGroup.visible = false
    m.pillGroup.visible = not m.railHidden
    m.skyTimer.control = "stop"
    return true
end function

' the sidebar's own visibility changed: the shell hides
' it whole on session teardown (unpairToPairing) without
' a collapse, and shows it again when the shell proceeds.
' Hidden stops the sky tick whatever the drawer state;
' shown resumes it only in the state expandSidebar /
' rebuildSky would have started it in — never on its own.
sub onSidebarVisible()
    if not m.top.visible
        m.skyTimer.control = "stop"
    else if m.expanded and m.skyActive
        m.skyTimer.control = "start"
    end if
end sub

' Focus lands where Android puts it: the active place's
' row (the model's focusIndex), the profile row never
' first.
sub focusModelTarget()
    target = m.model.focusIndex
    fpos = -1
    if target >= 0
        for i = 0 to m.focusables.Count() - 1
            f = m.focusables[i]
            ' the model's rows carry the profile row at 0
            ' when there is one; the focusables split it out
            modelIdx = f.row
            if f.isProfile
                modelIdx = 0
            else if m.hasProfile
                modelIdx = f.row + 1
            end if
            if modelIdx = target
                fpos = i
                exit for
            end if
        end for
    end if
    if fpos < 0 and m.focusables.Count() > 0 then fpos = 0
    setFocusPos(fpos)
end sub

sub setFocusPos(fpos as integer)
    if m.focusables.Count() = 0
        m.focusPos = -1
        return
    end if
    if fpos < 0 then fpos = 0
    if fpos > m.focusables.Count() - 1 then fpos = m.focusables.Count() - 1
    m.focusPos = fpos
    applyFocusStyles()
    scrollToFocused()
end sub

sub applyFocusStyles()
    focusedIsProfile = false
    focusedRow = -1
    if m.focusPos >= 0 and m.focusPos < m.focusables.Count()
        f = m.focusables[m.focusPos]
        if f.isProfile then focusedIsProfile = true else focusedRow = f.row
    end if
    m.focusIsProfile = focusedIsProfile
    if m.profileNodes <> invalid
        if focusedIsProfile
            uiTint(m.profileNodes.bg, "0xFFFFFFFF")
            m.profileNodes.name.color = m.theme.ink
            uiTint(m.profileNodes.chevron, m.theme.ink)
        else
            uiTint(m.profileNodes.bg, "0xFFFFFF0D")
            m.profileNodes.name.color = "0xFFFFFFFF"
            uiTint(m.profileNodes.chevron, m.theme.text_secondary)
        end if
    end if
    for i = 0 to m.listRows.Count() - 1
        nodes = m.rowNodes[i]
        if nodes <> invalid and nodes.DoesExist("bg")
            row = m.listRows[i]
            ' SidebarItem on tv: focused is the white pill with ink; selected
            ' an accent wash (0.24 -> 0.06, its mean here), white label, accent
            ' icon; else soft. bold when selected, medium otherwise
            state = "idle"
            if i = focusedRow
                state = "focus"
            else if row.selected
                state = "selected"
            end if
            if nodes.state <> state
                nodes.state = state
                fg = m.theme.text_soft
                iconTint = m.theme.text_soft
                if state = "focus"
                    nodes.bg.visible = true
                    uiTint(nodes.bg, "0xFFFFFFFF")
                    fg = m.theme.ink
                    iconTint = m.theme.ink
                else if state = "selected"
                    nodes.bg.visible = true
                    uiTint(nodes.bg, thAlpha(m.theme.accent, "26"))
                    fg = "0xFFFFFFFF"
                    iconTint = m.theme.accent_light
                else
                    nodes.bg.visible = false
                end if
                nodes.label.color = fg
                if nodes.glyph <> invalid then uiTint(nodes.glyph, iconTint)
                weight = "medium"
                if row.selected then weight = "bold"
                nodes.label.font = uiFont(14, weight)
                nodes.bar.visible = row.selected
            end if
        end if
    end for
end sub

sub scrollToFocused()
    if m.focusPos < 0 or m.focusPos >= m.focusables.Count() then return
    f = m.focusables[m.focusPos]
    if f.isProfile
        m.scrollOffset = 0
        applyScroll()
        return
    end if
    nodes = m.rowNodes[f.row]
    if nodes = invalid or not nodes.DoesExist("y") then return
    viewportH = sbListBottom() - sbListTop(m.hasProfile)
    top = nodes.y
    bottom = nodes.y + nodes.h
    if top < m.scrollOffset then m.scrollOffset = top
    if bottom > m.scrollOffset + viewportH then m.scrollOffset = bottom - viewportH
    maxOff = m.listTotalH - viewportH
    if maxOff < 0 then maxOff = 0
    if m.scrollOffset > maxOff then m.scrollOffset = maxOff
    if m.scrollOffset < 0 then m.scrollOffset = 0
    applyScroll()
end sub

sub applyScroll()
    top = sbListTop(m.hasProfile)
    viewportH = sbListBottom() - top
    m.listGroup.translation = [0, top - m.scrollOffset]
    m.listGroup.clippingRect = [0, m.scrollOffset, sbDrawerX() + sbDrawerW(), viewportH]
    placeDividerProps()
end sub

' ------------------------------------------------------------ keys

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if not m.expanded then return false
    if key = "up"
        setFocusPos(m.focusPos - 1)
        return true
    end if
    if key = "down"
        setFocusPos(m.focusPos + 1)
        return true
    end if
    if key = "left" then return true
    if key = "OK"
        activateFocused()
        return true
    end if
    return false
end function

sub activateFocused()
    if m.focusPos < 0 or m.focusPos >= m.focusables.Count() then return
    f = m.focusables[m.focusPos]
    if f.isProfile
        m.top.selectedDestination = { dest: "Profile", id: "", mediaType: "", label: m.profileName }
        return
    end if
    row = m.listRows[f.row]
    if row.kind = "toggle"
        m.top.railToggled = true
        return
    end if
    if row.kind = "item"
        m.top.selectedDestination = { dest: row.dest, id: row.destId, mediaType: row.mediaType, label: row.label }
    end if
end sub

' ------------------------------------------------------------ sky
' SidebarSky / WeatherScene / HolidayScene /
' SidebarHolidayProps, reconstructed: Android paints a
' canvas; here the same scene is pooled Poster/Group nodes
' stepped by a 0.15 s timer that runs only while the
' drawer is expanded (Android's enabled gate). The tick
' moves existing nodes and retunes opacities — it never
' rebuilds the tree; a rebuild happens only when the
' weather's sky signature changes (a fetch landing, the
' location's date rolling over). Geometry is the drawer
' box in frame px (28,28, 528x1024); the scene's dp math
' runs at x2 like everything else in the port. Particle
' counts carry Android's areaScale for a 264x512 dp
' sidebar: sqrt((264*512)/(260*900)) = 0.76 (the holiday
' layer's own scale: sqrt((264*512)/(240*650)) = 0.93).

function sbSkyTopY() as integer
    ' skyTopDp: moons, stars and fireworks stay under the
    ' header (the brand block ends at y=120; a margin more)
    return 148
end function

function sbSkyBotY() as integer
    return 1052
end function

function sbSkyK() as double
    return 0.76#
end function

sub skyInitState()
    m.weather = invalid
    m.skySig = ""
    m.skyActive = false
    m.skyT = 0.0
    m.cond = invalid
    m.mood = invalid
    m.condStamp = ""
    m.skyNodes = {}
    m.propNodes = {}
    m.clouds = []
    m.fogBanks = []
    m.drops = []
    m.streams = []
    m.windLeaves = []
    m.hFog = []
    m.drifters = []
    m.risers = []
    m.bats = []
    m.glints = []
    m.sparks = []
    m.flash = 0.0
    m.flashStage = 0
    m.flashStageT = 0.0
    m.nextFlash = 8.0
    m.nextRocket = 1.0
    m.nextBat = 2.0
    m.nextGlint = 1.0
    m.lastKindKey = ""
end sub

function skyRnd(a as double, b as double) as double
    return a + Rnd(0) * (b - a)
end function

function skyHex2(v as integer) as string
    digits = "0123456789ABCDEF"
    return mid(digits, (v \ 16) + 1, 1) + mid(digits, (v mod 16) + 1, 1)
end function

' an "0xRRGGBBAA" colour from parts, for uiTint / color
function skyColor(r as integer, g as integer, b as integer, a as integer) as string
    return "0x" + skyHex2(r) + skyHex2(g) + skyHex2(b) + skyHex2(a)
end function

function skyColorA(rgb as object, a as integer) as string
    return skyColor(rgb[0], rgb[1], rgb[2], a)
end function

sub skySetOp(node as object, o as double)
    if o < 0.0 then o = 0.0
    if o > 1.0 then o = 1.0
    node.opacity = o
end sub

' a sprite poster stretched over w x h, tinted
function skyPoster(uri as string, w as integer, h as integer, color as string) as object
    p = CreateObject("roSGNode", "Poster")
    p.uri = uri
    p.width = w
    p.height = h
    p.loadWidth = w
    p.loadHeight = h
    p.loadDisplayMode = "scaleToFill"
    uiTint(p, color)
    return p
end function

' a group at (x, y) holding one poster centred on the
' point, so rotation / scale pivot there
function skySpriteAt(uri as string, w as integer, h as integer, color as string) as object
    g = CreateObject("roSGNode", "Group")
    p = skyPoster(uri, w, h, color)
    p.translation = [-w \ 2, -h \ 2]
    g.appendChild(p)
    return { grp: g, poster: p }
end function

' what makes the scene rebuild: the DISCRETE kind key
' alone — sky kind, precip class, season, day/night,
' holiday (skyKindKey: the same key the tick reseeds the
' pools on; its holiday term rolls over at the window's
' end, the location's midnight included). Continuous
' fields (wind, gusts, direction, precip amount, cloud
' cover) are NOT in it: a fetch that only moves those
' retunes the standing pools through the tick's fresh
' conditions, it never destroys and recreates the tree.
' Temp is not in it either — the label carries temp on
' its own.
function skySignature() as string
    if m.weather = invalid then return ""
    cond = sbSceneConditions(m.weather, CreateObject("roDateTime").AsSeconds())
    if cond = invalid then return ""
    return skyKindKey(cond)
end function

sub rebuildSky()
    clearGroup(m.skyGroup)
    clearGroup(m.dividerPropsGroup)
    clearGroup(m.cardPropsGroup)
    skyInitPools()
    m.skyActive = false
    if m.weather = invalid
        m.skyTimer.control = "stop"
        return
    end if
    Rnd(0)
    nowSec = CreateObject("roDateTime").AsSeconds()
    cond = sbSceneConditions(m.weather, nowSec)
    m.cond = cond
    m.mood = skyMood(cond)
    m.condStamp = skyCondStamp(nowSec)
    buildSkyLayers(cond)
    m.lastKindKey = skyKindKey(cond)
    m.skyActive = true
    if m.expanded then m.skyTimer.control = "start"
end sub

sub skyInitPools()
    m.skyNodes = {}
    m.propNodes = {}
    m.clouds = []
    m.fogBanks = []
    m.drops = []
    m.streams = []
    m.windLeaves = []
    m.hFog = []
    m.drifters = []
    m.risers = []
    m.bats = []
    m.glints = []
    m.sparks = []
    m.flash = 0.0
    m.flashStage = 0
    m.nextFlash = skyRnd(7.0, 18.0)
    m.nextRocket = skyRnd(0.4, 1.6)
    m.nextBat = skyRnd(1.0, 4.0)
    m.nextGlint = skyRnd(0.5, 2.0)
    m.witchSt = invalid
    m.flockSt = invalid
end sub

' SidebarSky.holidayMood: the props' shared read of the
' moment — which holiday, night or not, the wind's
' strength, and whether it's the big day itself
function skyMood(cond as object) as dynamic
    hm = cond.holidayMoment
    if hm = invalid then return invalid
    return { id: hm.id, night: not cond.isDay, wind: cond.windStrength, moment: hm.moment > 0.5, fireworks: hm.fireworks }
end function

' the pools re-seed when any of these flip (a fetch, a
' sunrise, a season's turn): the tick watches the key
function skyKindKey(cond as object) as string
    key = cond.sky + "|" + cond.precip + "|" + cond.season + "|"
    if cond.isDay then key = key + "day|" else key = key + "night|"
    hm = cond.holidayMoment
    if hm <> invalid then key = key + hm.id else key = key + "none"
    return key
end function

' HolidayScene's LOOKS: the wash colours per holiday
function skyLook(id as string) as object
    if id = "halloween" then return { dayTop: [150, 96, 220], dayTopA: 0.05, dayBottom: [255, 138, 48], dayBottomA: 0.075, night: [255, 128, 40], nightA: 0.075 }
    if id = "thanksgiving" then return { dayTop: [255, 190, 110], dayTopA: 0.06, dayBottom: [196, 98, 52], dayBottomA: 0.08, night: [236, 150, 70], nightA: 0.07 }
    if id = "christmas" then return { dayTop: [206, 224, 255], dayTopA: 0.05, dayBottom: [255, 206, 140], dayBottomA: 0.05, night: [255, 200, 120], nightA: 0.06 }
    if id = "new_year" then return { dayTop: [246, 218, 160], dayTopA: 0.05, dayBottom: [246, 218, 160], dayBottomA: 0.06, night: [246, 214, 150], nightA: 0.06 }
    return { dayTop: [236, 64, 52], dayTopA: 0.045, dayBottom: [255, 170, 80], dayBottomA: 0.07, night: [236, 80, 52], nightA: 0.08 }
end function

' SidebarHolidayProps.holidayTint
function skyTint(id as string) as object
    if id = "halloween" then return { primary: [255, 138, 48], secondary: [150, 96, 220] }
    if id = "thanksgiving" then return { primary: [236, 160, 80], secondary: [196, 98, 52] }
    if id = "christmas" then return { primary: [255, 206, 130], secondary: [214, 72, 72] }
    if id = "new_year" then return { primary: [246, 214, 150], secondary: [214, 222, 240] }
    return { primary: [240, 72, 56], secondary: [255, 196, 90] }
end function

' ------------------------------------------------------------ sky build

sub buildSkyLayers(cond as object)
    g = m.skyGroup
    g.clippingRect = [28, 28, 528, 1024]
    n = {}
    ' the palette backdrop over the drawer ground: a
    ' reversed ramp (strong at the top), retinted by phase
    ' in skyPaintStatics
    n.backdrop = skyPoster("pkg:/images/ui/sky_grad_vr.png", 528, 1024, "0xFFFFFFFF")
    n.backdrop.translation = [28, 28]
    g.appendChild(n.backdrop)
    ' the sun / moonlight glow (grad_radial), positioned
    ' and tinted per frame in skyFrameLights
    n.glow = skyPoster("pkg:/images/ui/grad_radial.png", 1268, 1268, "0xFFFFFFFF")
    g.appendChild(n.glow)
    n.rays = skyPoster("pkg:/images/ui/sky_rays.png", 1056, 800, "0xFFFFFFFF")
    g.appendChild(n.rays)
    n.sunCore = skyPoster("pkg:/images/ui/sky_dot.png", 84, 84, "0xFFFFFFFF")
    g.appendChild(n.sunCore)
    ' the ceiling: a heavy sky pressing down from the top
    n.ceiling = skyPoster("pkg:/images/ui/sky_grad_vr.png", 528, 614, "0xFFFFFFFF")
    n.ceiling.translation = [28, 28]
    g.appendChild(n.ceiling)
    ' stars + a planet (night)
    n.starfield = skyPoster("pkg:/images/ui/sky_starfield.png", 528, 904, "0xFFFFFFFF")
    n.starfield.translation = [28, sbSkyTopY()]
    g.appendChild(n.starfield)
    planetRgb = [[255, 244, 214], [246, 232, 204], [255, 178, 140]][int(Rnd(0) * 3)]
    if planetRgb = invalid then planetRgb = [255, 244, 214]
    pc = skyColorA(planetRgb, 255)
    n.planetGlow = skyPoster("pkg:/images/ui/sky_dot.png", 48, 48, pc)
    n.planet = skyPoster("pkg:/images/ui/sky_dot.png", 13, 13, pc)
    px = 28 + skyRnd(0.18, 0.82) * 528
    py = 28 + skyRnd(0.07, 0.3) * 1024
    n.planetGlow.translation = [int(px - 24), int(py - 24)]
    n.planet.translation = [int(px - 6), int(py - 6)]
    g.appendChild(n.planetGlow)
    g.appendChild(n.planet)
    ' holiday back: the wash, the harvest moon, the star
    hm = cond.holidayMoment
    if hm <> invalid
        look = skyLook(hm.id)
        n.washTop = skyPoster("pkg:/images/ui/sky_grad_vr.png", 528, 497, skyColorA(look.dayTop, 255))
        n.washTop.translation = [28, sbSkyTopY()]
        skySetOp(n.washTop, look.dayTopA)
        g.appendChild(n.washTop)
        n.washBot = skyPoster("pkg:/images/ui/grad_v.png", 528, 407, skyColorA(look.dayBottom, 255))
        n.washBot.translation = [28, 645]
        skySetOp(n.washBot, look.dayBottomA)
        g.appendChild(n.washBot)
        n.washNight = skyPoster("pkg:/images/ui/grad_v.png", 528, 407, skyColorA(look.night, 255))
        n.washNight.translation = [28, 645]
        skySetOp(n.washNight, look.nightA)
        g.appendChild(n.washNight)
        if hm.id = "halloween"
            n.moonHalo1 = skyPoster("pkg:/images/ui/sky_dot.png", 520, 520, skyColor(255, 176, 96, 255))
            n.moonHalo1.translation = [544 - 260, 247 - 260]
            g.appendChild(n.moonHalo1)
            n.moonHalo2 = skyPoster("pkg:/images/ui/sky_dot.png", 229, 229, skyColor(255, 176, 96, 255))
            n.moonHalo2.translation = [544 - 114, 247 - 114]
            g.appendChild(n.moonHalo2)
            n.moon = skyPoster("pkg:/images/ui/sky_moon_harvest.png", 112, 112, "0xFFFFFFFF")
            n.moon.translation = [544 - 56, 247 - 56]
            g.appendChild(n.moon)
        end if
        if hm.id = "christmas"
            n.starGlow = skyPoster("pkg:/images/ui/sky_dot.png", 104, 104, skyColor(255, 176, 96, 255))
            n.starGlow.translation = [468 - 52, 247 - 52]
            g.appendChild(n.starGlow)
            n.star = skyPoster("pkg:/images/ui/sky_star.png", 104, 104, "0xFFFFFFFF")
            n.star.translation = [468 - 52, 247 - 52]
            g.appendChild(n.star)
        end if
    end if
    m.skyNodes = n
    buildClouds(cond)
    buildFogBanks(cond)
    buildDrops(cond)
    buildStreams(cond)
    buildHolidayFront(cond)
    buildFireworks(cond)
    ' lightning washes the whole sky from a flash point
    n.lightning = skyPoster("pkg:/images/ui/grad_radial.png", 1200, 1200, skyColor(196, 210, 255, 255))
    n.lightning.translation = [28 - 600, 79 - 600]
    skySetOp(n.lightning, 0.0)
    g.appendChild(n.lightning)
    ' the scrim android lays over the scene so the nav
    ' text stays crisp (transparent -> black .05 -> .16)
    n.scrim = skyPoster("pkg:/images/ui/sky_scrim.png", 528, 1024, "0x00000029")
    n.scrim.translation = [28, 28]
    g.appendChild(n.scrim)
    buildHeaderProps(cond)
    buildDividerProps(cond)
    buildCardProps(cond)
    skyPaintStatics(cond)
end sub

sub buildClouds(cond as object)
    for i = 0 to 7
        p = skyPoster("pkg:/images/ui/sky_puff.png", 720, 300, "0xFFFFFFFF")
        m.skyGroup.appendChild(p)
        m.clouds.Push({ poster: p, x: 0.0, y: 0.0, scale: 1.0, speed: 0.0, a: 0.0, far: false, stratus: false })
    end for
    seedClouds(cond)
end sub

sub seedClouds(cond as object)
    stratus = cond.sky = "overcast" or cond.sky = "fog" or cond.precip <> "none"
    cover = cond.cloudCover
    count = 0
    if cover >= 0.08 then count = int(sbLerpD(1.0, 8.0, cover) * Sqr(sbSkyK()) + 0.5)
    for i = 0 to m.clouds.Count() - 1
        c = m.clouds[i]
        c.stratus = stratus
        c.poster.uri = "pkg:/images/ui/sky_puff.png"
        bw = 720
        bh = 300
        if stratus
            c.poster.uri = "pkg:/images/ui/sky_stratus.png"
            bw = 840
            bh = 240
        end if
        c.far = (i mod 2 = 1)
        c.scale = skyRnd(0.75, 1.15)
        if c.far then c.scale = skyRnd(0.45, 0.7)
        c.poster.width = int(bw * c.scale)
        c.poster.height = int(bh * c.scale)
        c.poster.loadWidth = c.poster.width
        c.poster.loadHeight = c.poster.height
        c.x = 28 + skyRnd(-0.4, 1.1) * 528
        yFrac = 0.55
        if c.far then yFrac = 0.32
        c.y = 28 + skyRnd(-0.06, yFrac) * 1024
        c.speed = (3.0 + cond.windMph * 0.55) * 2.0
        if c.far then c.speed = c.speed * 0.55
        c.a = skyRnd(0.12, 0.19)
        if c.far then c.a = skyRnd(0.08, 0.12)
        c.a = c.a * sbLerpD(0.75, 1.15, cover)
        c.poster.visible = i < count
        c.poster.translation = [int(c.x), int(c.y)]
        skySetOp(c.poster, c.a)
    end for
    tintClouds(cond)
end sub

sub tintClouds(cond as object)
    rgb = [214, 222, 236]
    if cond.thunder
        rgb = [96, 104, 124]
    else if not cond.isDay
        rgb = [118, 130, 158]
    else if cond.precip <> "none"
        rgb = [150, 160, 178]
    end if
    for each c in m.clouds
        uiTint(c.poster, skyColorA(rgb, 255))
        skySetOp(c.poster, c.a)
    end for
end sub

sub buildFogBanks(cond as object)
    wash = uiRect(28, 28, 528, 1024, "0x00000000")
    wash.visible = false
    m.skyGroup.appendChild(wash)
    m.skyNodes.fogWash = wash
    for i = 0 to 5
        p = skyPoster("pkg:/images/ui/sky_fog.png", 1040, 220, "0xFFFFFFFF")
        m.skyGroup.appendChild(p)
        m.fogBanks.Push({ poster: p, x: 0.0, cy: 0.0, scale: 1.0, a: 0.0, speed: 0.0 })
    end for
    seedFogBanks(cond)
end sub

sub seedFogBanks(cond as object)
    on = cond.sky = "fog"
    m.skyNodes.fogWash.visible = on
    for i = 0 to m.fogBanks.Count() - 1
        f = m.fogBanks[i]
        f.scale = skyRnd(0.8, 1.3)
        f.poster.width = int(1040 * f.scale)
        f.poster.height = int(220 * f.scale)
        f.poster.loadWidth = f.poster.width
        f.poster.loadHeight = f.poster.height
        f.x = 28 + skyRnd(-0.6, 0.6) * 528
        f.cy = 28 + sbLerpD(0.08, 0.98, i / 5.0 + skyRnd(-0.04, 0.04)) * 1024
        f.speed = skyRnd(3.0, 7.0) * 2.0
        if i mod 2 = 0 then f.speed = f.speed * 0.6
        f.a = skyRnd(0.14, 0.22)
        f.poster.visible = on
        f.poster.translation = [int(f.x), int(f.cy - f.poster.height / 2)]
        skySetOp(f.poster, f.a)
    end for
    tintFog(cond)
end sub

sub tintFog(cond as object)
    night = not cond.isDay
    rgb = [205, 210, 220]
    if night then rgb = [150, 160, 180]
    for each f in m.fogBanks
        uiTint(f.poster, skyColorA(rgb, 255))
        skySetOp(f.poster, f.a)
    end for
    wa = 14
    if night then wa = 11
    m.skyNodes.fogWash.color = skyColorA(rgb, wa)
    ' halloween's ground fog rides the same sprite, moodier
    hrgb = [150, 140, 170]
    if night then hrgb = [118, 100, 150]
    for each f in m.hFog
        uiTint(f.poster, skyColorA(hrgb, 255))
        skySetOp(f.poster, f.a)
    end for
end sub

sub buildDrops(cond as object)
    for i = 0 to 83
        s = skySpriteAt("pkg:/images/ui/sky_dot.png", 8, 8, "0xFFFFFFFF")
        m.skyGroup.appendChild(s.grp)
        m.drops.Push({ grp: s.grp, poster: s.poster, x: 0.0, y: 0.0, vx: 0.0, vy: 0.0, len: 0.0, a: 0.0, near: false, ph: 0.0 })
    end for
    seedDrops(cond)
end sub

sub seedDrops(cond as object)
    kind = cond.precip
    count = 0
    if kind = "rain" then count = int(sbLerpD(24.0, 120.0, cond.intensity) * sbSkyK() + 0.5)
    if kind = "snow" then count = int(sbLerpD(26.0, 104.0, cond.intensity) * sbSkyK() + 0.5)
    if count > m.drops.Count() then count = m.drops.Count()
    side = cond.windSide
    for i = 0 to m.drops.Count() - 1
        d = m.drops[i]
        d.grp.visible = i < count
        if i < count
        if kind = "rain"
            d.near = Rnd(0) < 0.4
            fall = skyRnd(420.0, 540.0)
            if d.near then fall = skyRnd(600.0, 780.0)
            d.vy = fall * (0.85 + 0.3 * cond.intensity) * 2.0
            lean = side * sbMinD(cond.windMph * 6.0, 240.0)
            d.vx = lean * skyRnd(0.9, 1.1) * 2.0
            if not d.near then d.vx = d.vx * 0.8
            d.len = skyRnd(10.0, 18.0) + cond.intensity * 8.0
            if d.near then d.len = skyRnd(20.0, 34.0) + cond.intensity * 16.0
            d.len = d.len * 2.0
            d.a = skyRnd(0.08, 0.16)
            if d.near then d.a = skyRnd(0.16, 0.28)
            d.poster.uri = "pkg:/images/ui/sky_streak.png"
            pw = 4
            if d.near then pw = 5
            d.poster.width = pw
            d.poster.height = int(d.len)
            d.poster.loadWidth = pw
            d.poster.loadHeight = int(d.len)
            d.poster.translation = [-pw \ 2, -int(d.len)]
            rgb = [150, 184, 224]
            if d.near then rgb = [186, 212, 242]
            uiTint(d.poster, skyColorA(rgb, 255))
            d.x = 28 + skyRnd(-120.0, 648.0)
            d.y = 28 + skyRnd(-102.0, 1024.0)
        else
            d.near = Rnd(0) < 0.32
            d.vy = skyRnd(12.0, 26.0)
            if d.near then d.vy = skyRnd(26.0, 50.0)
            d.vy = d.vy * 2.0
            drift = side * sbMinD(cond.windMph * 1.8, 80.0)
            d.vx = drift * 0.6 + skyRnd(-6.0, 6.0)
            if d.near then d.vx = drift + skyRnd(-6.0, 6.0)
            d.vx = d.vx * 2.0
            r = skyRnd(0.7, 1.4)
            if d.near then r = skyRnd(1.8, 3.4)
            d.len = r * 2.6 * 2.0
            d.a = skyRnd(0.16, 0.32)
            if d.near then d.a = skyRnd(0.3, 0.55)
            d.ph = skyRnd(0.0, 6.283)
            d.poster.uri = "pkg:/images/ui/sky_dot.png"
            sz = int(d.len)
            if sz < 2 then sz = 2
            d.poster.width = sz
            d.poster.height = sz
            d.poster.loadWidth = sz
            d.poster.loadHeight = sz
            d.poster.translation = [-sz \ 2, -sz \ 2]
            uiTint(d.poster, skyColor(240, 246, 255, 255))
            d.x = 28 + skyRnd(0.0, 528.0)
            d.y = 28 + skyRnd(0.0, 1024.0)
        end if
        skySetOp(d.poster, d.a)
        d.grp.translation = [int(d.x), int(d.y)]
        d.grp.rotation = 0.0
        end if
    end for
end sub

function sbMinD(a as double, b as double) as double
    if a < b then return a
    return b
end function

sub buildStreams(cond as object)
    for i = 0 to 13
        s = skySpriteAt("pkg:/images/ui/sky_stream.png", 320, 24, "0xFFFFFFFF")
        m.skyGroup.appendChild(s.grp)
        m.streams.Push({ grp: s.grp, poster: s.poster, x: 0.0, y: 0.0, speed: 0.0, age: 0.0, life: 6.0, ph: 0.0 })
    end for
    for i = 0 to 4
        s = skySpriteAt("pkg:/images/ui/sky_leaf_a1.png", 40, 24, "0xFFFFFFFF")
        m.skyGroup.appendChild(s.grp)
        m.windLeaves.Push({ grp: s.grp, poster: s.poster, x: 0.0, y: 0.0, vy: 0.0, size: 12.0, rot: 0.0, spin: 0.0, flip: 0.0, flipRate: 3.0, ph: 0.0 })
    end for
    seedStreams(cond)
end sub

sub seedStreams(cond as object)
    strength = cond.windStrength
    count = 0
    if strength > 0.0 and cond.precip = "none" then count = int(sbLerpD(6.0, 18.0, strength) * sbSkyK() + 0.5)
    for i = 0 to m.streams.Count() - 1
        s = m.streams[i]
        s.grp.visible = i < count
        if i < count
        s.x = 28 + skyRnd(0.0, 528.0)
        s.y = sbSkyTopY() + skyRnd(0.0, 0.85 * 904.0)
        s.speed = (28.0 + cond.windMph * 3.1) * 2.0
        s.life = skyRnd(4.0, 9.0)
        s.age = skyRnd(0.0, s.life)
        s.ph = skyRnd(0.0, 6.283)
        w = int(skyRnd(240.0, 440.0))
        s.poster.width = w
        s.poster.loadWidth = w
        s.poster.translation = [-w \ 2, -12]
        s.grp.translation = [int(s.x), int(s.y)]
        end if
    end for
    lcount = 0
    if strength > 0.38 and cond.precip = "none" then lcount = int(sbLerpD(1.0, 5.0, sbSmoothstepD(0.38, 1.0, strength)) * Sqr(sbSkyK()) + 0.5)
    sprites = skySeasonLeaves(cond.season)
    for i = 0 to m.windLeaves.Count() - 1
        l = m.windLeaves[i]
        l.grp.visible = i < lcount
        if i < lcount
        l.poster.uri = sprites[int(Rnd(0) * sprites.Count())]
        l.size = skyRnd(10.0, 15.0)
        pw = int(l.size * 1.75 * 2.0)
        ph2 = int(l.size * 2.0)
        l.poster.width = pw
        l.poster.height = ph2
        l.poster.loadWidth = pw
        l.poster.loadHeight = ph2
        l.poster.translation = [-pw \ 2, -ph2 \ 2]
        l.x = 28 + skyRnd(0.0, 528.0)
        l.y = sbSkyTopY() + skyRnd(0.0, 0.8 * 904.0)
        l.vy = skyRnd(-6.0, 14.0)
        l.rot = skyRnd(0.0, 6.283)
        l.spin = skyRnd(-1.4, 1.4)
        l.flip = skyRnd(0.0, 6.283)
        l.flipRate = skyRnd(2.2, 5.0)
        l.ph = skyRnd(0.0, 6.283)
        l.grp.translation = [int(l.x), int(l.y)]
        end if
    end for
end sub

function skySeasonLeaves(season as string) as object
    if season = "spring" then return ["pkg:/images/ui/sky_leaf_sp1.png", "pkg:/images/ui/sky_leaf_sp2.png"]
    if season = "summer" then return ["pkg:/images/ui/sky_leaf_su1.png", "pkg:/images/ui/sky_leaf_su2.png"]
    if season = "winter" then return ["pkg:/images/ui/sky_leaf_w1.png"]
    return ["pkg:/images/ui/sky_leaf_a1.png", "pkg:/images/ui/sky_leaf_a2.png", "pkg:/images/ui/sky_leaf_a3.png"]
end function

sub buildHolidayFront(cond as object)
    g = m.skyGroup
    hm = cond.holidayMoment
    ' halloween's ground fog banks
    for i = 0 to 5
        p = skyPoster("pkg:/images/ui/sky_fog.png", 1040, 220, "0xFFFFFFFF")
        g.appendChild(p)
        m.hFog.Push({ poster: p, x: 0.0, cy: 0.0, scale: 1.0, a: 0.0, speed: 0.0 })
    end for
    ' thanksgiving's flock: a V of geese in one group
    flockGrp = CreateObject("roSGNode", "Group")
    g.appendChild(flockGrp)
    birds = []
    for i = 0 to 7
        bp = skyPoster("pkg:/images/ui/sky_goose.png", 19, 10, "0xFFFFFFFF")
        flockGrp.appendChild(bp)
        birds.Push({ poster: bp, dx: 0.0, dy: 0.0, ph: 0.0 })
    end for
    m.flockSt = { grp: flockGrp, birds: birds, active: false, x: 0.0, y: 0.0, vx: 0.0, nextIn: skyRnd(4.0, 12.0) }
    flockGrp.visible = false
    ' drifters (leaves / petals / flurries / confetti)
    for i = 0 to 23
        grp = CreateObject("roSGNode", "Group")
        p = skyPoster("pkg:/images/ui/sky_dot.png", 8, 8, "0xFFFFFFFF")
        grp.appendChild(p)
        r = uiRect(0, 0, 6, 12, "0xFFFFFFFF")
        r.visible = false
        grp.appendChild(r)
        g.appendChild(grp)
        m.drifters.Push({ grp: grp, poster: p, rect: r, x: 0.0, y: 0.0, vy: 0.0, sway: 0.0, ph: 0.0, size: 2.0, a: 0.0, rot: 0.0, spin: 0.0, flip: 0.0, flipRate: 2.0, kind: 0 })
    end for
    ' risers (wisps / sky lanterns)
    for i = 0 to 4
        grp = CreateObject("roSGNode", "Group")
        glow = skyPoster("pkg:/images/ui/sky_dot.png", 28, 28, "0xFFFFFFFF")
        glow.translation = [-14, -14]
        grp.appendChild(glow)
        body = skyPoster("pkg:/images/ui/sky_dot.png", 6, 6, "0xFFFFFFFF")
        body.translation = [-3, -3]
        grp.appendChild(body)
        g.appendChild(grp)
        m.risers.Push({ grp: grp, glow: glow, body: body, x: 0.0, y: 0.0, vy: 0.0, ph: 0.0, size: 1.0, age: 0.0, life: 8.0, mode: "" })
    end for
    ' bats
    for i = 0 to 5
        bp = skyPoster("pkg:/images/ui/sky_bat1.png", 40, 30, "0xFFFFFFFF")
        bp.visible = false
        g.appendChild(bp)
        m.bats.Push({ poster: bp, active: false, x: 0.0, y: 0.0, vx: 0.0, baseY: 0.0, ph: 0.0, flapRate: 15.0, size: 9.0, bob: 8.0 })
    end for
    ' the witch
    wp = skyPoster("pkg:/images/ui/sky_witch.png", 88, 52, "0xFFFFFFFF")
    wp.visible = false
    g.appendChild(wp)
    m.witchSt = { poster: wp, active: false, x: 0.0, y: 0.0, age: 0.0, nextIn: skyRnd(6.0, 14.0) }
    ' new year's glints
    for i = 0 to 3
        gp = skyPoster("pkg:/images/ui/sky_glint.png", 28, 28, "0xFFFFFFFF")
        gp.visible = false
        g.appendChild(gp)
        m.glints.Push({ poster: gp, active: false, x: 0.0, y: 0.0, age: 0.0, life: 1.2, size: 7.0 })
    end for
    seedHolidayFront(cond)
end sub

sub seedHolidayFront(cond as object)
    hm = cond.holidayMoment
    night = not cond.isDay
    ' ground fog: halloween only
    banks = 0
    if hm <> invalid and hm.id = "halloween"
        banks = 4
        if hm.moment > 0.5 then banks = 6
    end if
    for i = 0 to m.hFog.Count() - 1
        f = m.hFog[i]
        f.poster.visible = i < banks
        if i < banks
        high = i >= 4
        f.scale = skyRnd(0.85, 1.3)
        f.poster.width = int(1040 * f.scale)
        f.poster.height = int(220 * f.scale)
        f.poster.loadWidth = f.poster.width
        f.poster.loadHeight = f.poster.height
        f.x = 28 + skyRnd(-0.7, 0.4) * 528
        if high
            f.cy = sbLerpD(sbSkyTopY(), sbSkyBotY(), skyRnd(0.5, 0.65))
        else
            f.cy = sbSkyBotY() - skyRnd(0.0, 0.14 * 904.0)
        end if
        f.a = skyRnd(0.16, 0.26)
        if high then f.a = skyRnd(0.08, 0.12)
        if not night then f.a = f.a * 0.75
        f.speed = skyRnd(2.5, 6.0) * 2.0
        if i mod 2 = 0 then f.speed = f.speed * -0.7
        f.poster.translation = [int(f.x), int(f.cy - f.poster.height / 2)]
        skySetOp(f.poster, f.a)
        end if
    end for
    tintFog(cond)
    seedDrifters(cond)
    seedRisers(cond)
end sub

sub seedDrifters(cond as object)
    hm = cond.holidayMoment
    count = 0
    kind = ""
    if hm <> invalid
        more = 1.0 + hm.moment * 0.7
        n = 0
        if hm.id = "thanksgiving" and cond.precip <> "snow" then n = 6
        if hm.id = "halloween" and cond.isDay and cond.precip = "none" then n = 3
        if hm.id = "lunar_new_year" and cond.isDay and cond.precip = "none" then n = 7
        if hm.id = "christmas" and cond.precip = "none" then n = 24
        if hm.id = "new_year" and cond.precip = "none" then n = 15
        count = int(n * more * 0.93 + 0.5)
        kind = hm.id
    end if
    if count > m.drifters.Count() then count = m.drifters.Count()
    confetti = [[246, 214, 150], [255, 240, 206], [214, 222, 240], [244, 176, 170], [255, 200, 110]]
    for i = 0 to m.drifters.Count() - 1
        d = m.drifters[i]
        d.grp.visible = i < count
        if i < count
        d.x = 28 + skyRnd(-20.0, 548.0)
        d.y = skyRnd(sbSkyTopY(), sbSkyBotY())
        d.ph = skyRnd(0.0, 6.283)
        d.rot = skyRnd(0.0, 6.283)
        d.spin = skyRnd(-1.2, 1.2)
        d.flip = skyRnd(0.0, 6.283)
        d.flipRate = skyRnd(1.6, 3.6)
        d.poster.visible = true
        d.rect.visible = false
        d.mode = "leaf"
        if kind = "christmas"
            d.mode = "flake"
            near = Rnd(0) < 0.35
            d.vy = skyRnd(9.0, 16.0)
            d.sway = 7.0
            d.size = skyRnd(0.8, 1.5)
            d.a = skyRnd(0.22, 0.4)
            if near
                d.vy = skyRnd(18.0, 28.0)
                d.sway = 14.0
                d.size = skyRnd(1.8, 2.8)
                d.a = skyRnd(0.45, 0.7)
            end if
            sz = int(d.size * 2.6 * 2.0)
            d.poster.uri = "pkg:/images/ui/sky_dot.png"
            d.poster.width = sz
            d.poster.height = sz
            d.poster.loadWidth = sz
            d.poster.loadHeight = sz
            d.poster.translation = [-sz \ 2, -sz \ 2]
            uiTint(d.poster, skyColor(240, 246, 255, 255))
        else if kind = "new_year"
            d.mode = "confetti"
            d.vy = skyRnd(14.0, 26.0)
            d.sway = skyRnd(8.0, 16.0)
            d.size = skyRnd(2.4, 3.6)
            d.a = skyRnd(0.5, 0.8)
            d.flipRate = skyRnd(3.0, 6.0)
            d.kind = int(Rnd(0) * 5)
            if d.kind > 4 then d.kind = 4
            d.poster.visible = false
            d.rect.visible = true
            rw = int(d.size * 2.0)
            rh = int(d.size * 4.0)
            d.rect.width = rw
            d.rect.height = rh
            d.rect.translation = [-rw \ 2, -rh \ 2]
            rgb = confetti[d.kind]
            d.rect.color = skyColorA(rgb, 255)
        else
            petal = kind = "lunar_new_year"
            d.vy = skyRnd(16.0, 28.0)
            d.sway = skyRnd(16.0, 30.0)
            d.size = skyRnd(9.0, 13.0)
            d.a = skyRnd(0.5, 0.72)
            if petal
                d.vy = skyRnd(10.0, 18.0)
                d.sway = skyRnd(12.0, 22.0)
                d.size = skyRnd(6.0, 8.5)
                d.a = skyRnd(0.5, 0.75)
            end if
            sprites = ["pkg:/images/ui/sky_leaf_a1.png", "pkg:/images/ui/sky_leaf_a2.png", "pkg:/images/ui/sky_leaf_a3.png"]
            if petal then sprites = ["pkg:/images/ui/sky_petal1.png", "pkg:/images/ui/sky_petal2.png"]
            d.poster.uri = sprites[int(Rnd(0) * sprites.Count())]
            pw = int(d.size * 1.75 * 2.0)
            ph2 = int(d.size * 2.0)
            d.poster.width = pw
            d.poster.height = ph2
            d.poster.loadWidth = pw
            d.poster.loadHeight = ph2
            d.poster.translation = [-pw \ 2, -ph2 \ 2]
            uiTint(d.poster, "0xFFFFFFFF")
        end if
        d.vy = d.vy * 2.0
        d.sway = d.sway * 2.0
        skySetOp(d.grp, 1.0)
        skySetOp(d.poster, d.a)
        d.grp.translation = [int(d.x), int(d.y)]
        d.grp.rotation = 0.0
        d.grp.scale = [1.0, 1.0]
        end if
    end for
end sub

sub seedRisers(cond as object)
    hm = cond.holidayMoment
    night = not cond.isDay
    mode = ""
    count = 0
    if hm <> invalid and night
        if hm.id = "halloween"
            mode = "wisp"
            count = int(4 * (1.0 + hm.moment * 0.8) * Sqr(0.93) + 0.5)
        else if hm.id = "lunar_new_year"
            mode = "lantern"
            count = int(5 * (1.0 + hm.moment * 0.8) * Sqr(0.93) + 0.5)
        end if
    end if
    if count > m.risers.Count() then count = m.risers.Count()
    for i = 0 to m.risers.Count() - 1
        r = m.risers[i]
        r.grp.visible = i < count
        if i < count
        r.mode = mode
        r.ph = skyRnd(0.0, 6.0)
        if mode = "lantern"
            r.x = 28 + skyRnd(0.1, 0.9) * 528
            r.y = skyRnd(sbSkyTopY() + 0.2 * 904.0, sbSkyBotY())
            r.vy = -skyRnd(9.0, 15.0) * 2.0
            r.size = skyRnd(0.8, 1.15)
            r.age = skyRnd(0.0, 30.0)
            r.life = 100000.0
            r.glow.width = 72
            r.glow.height = 72
            r.glow.loadWidth = 72
            r.glow.loadHeight = 72
            r.glow.translation = [-36, -36]
            uiTint(r.glow, skyColor(255, 140, 60, 255))
            r.body.uri = "pkg:/images/ui/sky_lantern_paper.png"
            r.body.width = 14
            r.body.height = 18
            r.body.loadWidth = 56
            r.body.loadHeight = 72
            r.body.translation = [-7, -9]
            uiTint(r.body, "0xFFFFFFFF")
        else
            r.x = 28 + skyRnd(0.06, 0.94) * 528
            r.y = sbSkyBotY() - skyRnd(20.0, 0.18 * 904.0)
            r.vy = -skyRnd(6.0, 12.0) * 2.0
            r.size = skyRnd(0.8, 1.2)
            r.age = skyRnd(0.0, 6.0)
            r.life = skyRnd(6.0, 10.0)
            r.glow.width = 28
            r.glow.height = 28
            r.glow.loadWidth = 28
            r.glow.loadHeight = 28
            r.glow.translation = [-14, -14]
            uiTint(r.glow, skyColor(255, 156, 64, 255))
            r.body.uri = "pkg:/images/ui/sky_dot.png"
            r.body.width = 6
            r.body.height = 6
            r.body.loadWidth = 6
            r.body.loadHeight = 6
            r.body.translation = [-3, -3]
            uiTint(r.body, "0xFFFFFFFF")
        end if
        r.grp.translation = [int(r.x), int(r.y)]
        end if
    end for
end sub

sub buildFireworks(cond as object)
    rp = skyPoster("pkg:/images/ui/sky_dot.png", 10, 10, "0xFFFFFFFF")
    rp.visible = false
    m.skyGroup.appendChild(rp)
    m.fwRocket = { poster: rp, active: false, x: 0.0, y: 0.0, vy: 0.0, burstAt: 0.0, rgb: [255, 214, 140] }
    bp = skyPoster("pkg:/images/ui/grad_radial.png", 280, 280, "0xFFFFFFFF")
    bp.visible = false
    m.skyGroup.appendChild(bp)
    m.fwBurst = { poster: bp, active: false, x: 0.0, y: 0.0, age: 0.0, rgb: [255, 214, 140] }
    for i = 0 to 15
        sp = skyPoster("pkg:/images/ui/sky_dot.png", 11, 11, "0xFFFFFFFF")
        sp.visible = false
        m.skyGroup.appendChild(sp)
        m.sparks.Push({ poster: sp, active: false, x: 0.0, y: 0.0, vx: 0.0, vy: 0.0, age: 0.0, life: 1.8, rgb: [255, 214, 140] })
    end for
end sub

function skyFireworkPalette(cond as object) as object
    hm = cond.holidayMoment
    if hm <> invalid and hm.id = "lunar_new_year"
        return [[255, 96, 72], [255, 210, 110], [255, 140, 86], [255, 232, 168]]
    end if
    return [[255, 214, 140], [255, 150, 176], [150, 222, 255], [196, 168, 255], [255, 240, 214], [170, 255, 196]]
end function

' ------------------------------------------------------------ props build
' SidebarHolidayProps: non-focusable posters only, in
' groups the focus model never sees (the sidebar's focus
' is hand-managed, so this is a matter of not registering
' them — none of these nodes is ever in m.focusables).

sub buildHeaderProps(cond as object)
    hm = cond.holidayMoment
    if hm = invalid then return
    tint = skyTint(hm.id)
    g = m.skyGroup
    p = m.propNodes
    ' the header tint glow: two radials behind the brand
    ' row (the header box here: x 28..556, y 44..148)
    t1 = skyPoster("pkg:/images/ui/grad_radial.png", 1162, 1162, skyColorA(tint.primary, 255))
    t1.translation = [81 - 581, 169 - 581]
    g.appendChild(t1)
    p.tint1 = t1
    t2 = skyPoster("pkg:/images/ui/grad_radial.png", 898, 898, skyColorA(tint.secondary, 255))
    t2.translation = [556 - 449, 34 - 449]
    g.appendChild(t2)
    p.tint2 = t2
    if hm.id = "halloween"
        web = skyPoster("pkg:/images/ui/prop_cobweb.png", 92, 92, "0xFFFFFFFF")
        web.translation = [28, 148 - 92]
        g.appendChild(web)
        p.cobweb = web
    end if
    if hm.id = "christmas"
        s = skySpriteAt("pkg:/images/ui/prop_sleigh.png", 132, 52, "0xFFFFFFFF")
        s.grp.visible = false
        g.appendChild(s.grp)
        p.sleighGrp = s.grp
        p.sleighPoster = s.poster
    end if
end sub

' a hanging divider prop: cord + glow + art in a group
' pivoting at the cord's top, so the tick can sway it
function skyHanging(cx as integer, cordH as integer, artW as integer, artH as integer, uri as string, glowRgb as object) as object
    grp = CreateObject("roSGNode", "Group")
    grp.translation = [cx, 0]
    cord = skyPoster("pkg:/images/ui/prop_cord.png", 2, cordH, skyColor(212, 170, 90, 255))
    cord.translation = [-1, 0]
    grp.appendChild(cord)
    gs = int(artW * 2.2)
    glow = skyPoster("pkg:/images/ui/sky_dot.png", gs, gs, skyColorA(glowRgb, 255))
    glow.translation = [-gs \ 2, cordH + artH \ 2 - gs \ 2]
    grp.appendChild(glow)
    art = skyPoster(uri, artW, artH, "0xFFFFFFFF")
    art.translation = [-artW \ 2, cordH]
    skySetOp(art, 0.92)
    grp.appendChild(art)
    return { grp: grp, glow: glow, art: art }
end function

sub buildDividerProps(cond as object)
    hm = cond.holidayMoment
    if hm = invalid then return
    g = m.dividerPropsGroup
    p = m.propNodes
    if hm.id = "halloween"
        silk = skyPoster("pkg:/images/ui/prop_silk.png", 2, 12, skyColor(230, 224, 240, 255))
        silk.translation = [458, 0]
        g.appendChild(silk)
        p.silk = silk
        spider = skyPoster("pkg:/images/ui/prop_spider.png", 26, 26, "0xFFFFFFFF")
        spider.translation = [446, 0]
        g.appendChild(spider)
        p.spider = spider
    else if hm.id = "christmas"
        ' at the row's right end: on the left they hung over its icon and words
        h1 = skyHanging(500, 24, 36, 44, "pkg:/images/ui/prop_ornament_red.png", [255, 236, 200])
        g.appendChild(h1.grp)
        p.hang1 = h1
        h2 = skyHanging(451, 10, 30, 37, "pkg:/images/ui/prop_ornament_blue.png", [255, 236, 200])
        g.appendChild(h2.grp)
        p.hang2 = h2
    else if hm.id = "new_year"
        wire = skyPoster("pkg:/images/ui/prop_garland.png", 416, 28, "0xFFFFFFFF")
        wire.translation = [84, 0]
        g.appendChild(wire)
        p.garlandWire = wire
        colors = [[[255, 217, 140], [255, 206, 110]], [[255, 191, 134], [255, 170, 100]], [[255, 241, 210], [255, 236, 190]]]
        bulbs = []
        for i = 0 to 12
            f = (i + 0.5) / 13.0
            u = f * 3.0 - int(f * 3.0)
            bx = 84 + f * 416.0
            by = (1.0 + 32.0 * u * (1.0 - u)) / 14.0 * 28.0
            pair = colors[i mod 3]
            glow = skyPoster("pkg:/images/ui/sky_dot.png", 24, 24, skyColorA(pair[1], 255))
            glow.translation = [int(bx - 12), int(by + 4 - 12)]
            g.appendChild(glow)
            core = uiRound(int(bx - 4), int(by - 2), 8, 12, 4, skyColorA(pair[0], 255))
            g.appendChild(core)
            bulbs.Push({ glow: glow, core: core })
        end for
        p.bulbs = bulbs
    else if hm.id = "lunar_new_year"
        h1 = skyHanging(412, 18, 44, 75, "pkg:/images/ui/prop_lantern_1.png", [255, 92, 60])
        g.appendChild(h1.grp)
        p.hang1 = h1
        h2 = skyHanging(472, 18, 40, 89, "pkg:/images/ui/prop_lantern_2.png", [255, 92, 60])
        g.appendChild(h2.grp)
        p.hang2 = h2
    end if
    placeDividerProps()
end sub

' the divider props ride the divider row: the group sits
' at the row's bottom edge, wherever the scroll put it,
' and hides when the row is out of view
sub placeDividerProps()
    if m.dividerPropsGroup = invalid then return
    if m.dividerY < 0 or not m.skyActive or m.propNodes.Count() = 0
        m.dividerPropsGroup.visible = false
        return
    end if
    y = sbListTop(m.hasProfile) + m.dividerY + sbDividerH() - m.scrollOffset
    m.dividerPropsGroup.translation = [0, y]
    ' the props hang past the divider, so the group takes
    ' the list viewport's own clip (in the group's local
    ' space): without it they painted up to 60 px past
    ' the viewport, anchored to a divider the clip had
    ' already scrolled out of view
    top = sbListTop(m.hasProfile)
    m.dividerPropsGroup.clippingRect = [0, top - y, sbDrawerX() + sbDrawerW(), sbListBottom() - top]
    m.dividerPropsGroup.visible = y > sbListTop(m.hasProfile) - 60 and y < sbListBottom() + 60
end sub

sub buildCardProps(cond as object)
    hm = cond.holidayMoment
    if hm = invalid then return
    tint = skyTint(hm.id)
    g = m.cardPropsGroup
    g.clippingRect = [28, 930, 528, 122]
    p = m.propNodes
    ' spill light pooling at the bottom edge + the rim
    spill = skyPoster("pkg:/images/ui/grad_radial.png", 612, 612, skyColorA(tint.primary, 255))
    spill.translation = [461 - 306, 1052 - 306]
    g.appendChild(spill)
    p.spill = spill
    rim = skyPoster("pkg:/images/ui/prop_rim.png", 528, 2, skyColorA(tint.primary, 255))
    rim.translation = [28, 1050]
    g.appendChild(rim)
    p.rim = rim
    if hm.id = "halloween"
        plain = skyPoster("pkg:/images/ui/prop_pumpkin_2.png", 52, 49, "0xFFFFFFFF")
        plain.translation = [416, 1052 - 49]
        skySetOp(plain, 0.92)
        g.appendChild(plain)
        p.pumpkinPlain = plain
        carved = skyPoster("pkg:/images/ui/prop_pumpkin_3.png", 88, 76, "0xFFFFFFFF")
        carved.translation = [456, 1052 - 76]
        skySetOp(carved, 0.92)
        g.appendChild(carved)
        p.pumpkinCarved = carved
        candle = skyPoster("pkg:/images/ui/prop_candle.png", 64, 64, "0xFFFFFFFF")
        candle.translation = [500 - 32, 1021 - 32]
        g.appendChild(candle)
        p.candle = candle
    else if hm.id = "thanksgiving"
        grp = CreateObject("roSGNode", "Group")
        pr = skyPoster("pkg:/images/ui/prop_turkey_right.png", 72, 79, "0xFFFFFFFF")
        pr.translation = [-36, -79]
        skySetOp(pr, 0.92)
        grp.appendChild(pr)
        pl = skyPoster("pkg:/images/ui/prop_turkey_left.png", 72, 69, "0xFFFFFFFF")
        pl.translation = [-36, -69]
        skySetOp(pl, 0.92)
        pl.visible = false
        grp.appendChild(pl)
        grp.translation = [28 + 16 + 36, 1052]
        g.appendChild(grp)
        p.turkeyGrp = grp
        p.turkeyR = pr
        p.turkeyL = pl
    else if hm.id = "christmas"
        cap = skyPoster("pkg:/images/ui/prop_snowcap.png", 528, 16, "0xFFFFFFFF")
        cap.translation = [28, 1036]
        g.appendChild(cap)
        p.snowcap = cap
        grp = CreateObject("roSGNode", "Group")
        grp.translation = [460, 1052]
        tree = skyPoster("pkg:/images/ui/prop_tree.png", 76, 112, "0xFFFFFFFF")
        tree.translation = [0, -112]
        skySetOp(tree, 0.92)
        grp.appendChild(tree)
        lights = []
        spots = [[0.5, 0.06, "star"], [0.42, 0.24, "gold"], [0.62, 0.29, "red"], [0.3, 0.4, "blue"], [0.56, 0.44, "gold"], [0.74, 0.5, "red"], [0.38, 0.56, "gold"], [0.24, 0.66, "red"], [0.6, 0.64, "blue"], [0.8, 0.7, "gold"], [0.46, 0.74, "red"]]
        lcolors = { star: [[255, 242, 196], [255, 220, 130]], red: [[255, 138, 122], [255, 110, 90]], blue: [[166, 204, 255], [140, 190, 255]], gold: [[255, 216, 121], [255, 210, 110]] }
        for each spot in spots
            pair = lcolors[spot[2]]
            gs = 16
            if spot[2] = "star" then gs = 32
            glow = skyPoster("pkg:/images/ui/sky_dot.png", gs, gs, skyColorA(pair[1], 255))
            cx = spot[0] * 76.0
            cy = -112 + spot[1] * 112.0
            glow.translation = [int(cx - gs / 2), int(cy - gs / 2)]
            grp.appendChild(glow)
            cs = 8
            if spot[2] = "star" then cs = 14
            core = skyPoster("pkg:/images/ui/sky_dot.png", cs, cs, skyColorA(pair[0], 255))
            core.translation = [int(cx - cs / 2), int(cy - cs / 2)]
            grp.appendChild(core)
            lights.Push({ glow: glow, core: core, star: spot[2] = "star" })
        end for
        g.appendChild(grp)
        p.treeGrp = grp
        p.treePoster = tree
        p.treeLights = lights
    end if
end sub

' ------------------------------------------------------------ sky frame
' the 0.15 s tick: Android's frame loop at a TV gait.
' Everything here moves or retunes nodes built at seed
' time; nothing is created or destroyed on a frame.

' the tick's conditions stamp: the location's absolute
' minute. sbSceneConditions reads the clock only through
' the local date + minute (sbLocalDate / sbLocalMinutes),
' so its result can only change when this stamp does —
' or when a new snapshot lands (onModelData and
' rebuildSky manage the stamp for that).
function skyCondStamp(nowSec as longinteger) as string
    if m.weather = invalid then return ""
    off = m.weather.utcOffsetSeconds
    dayNum = sbFloorDivL(nowSec + off, 86400&)
    return iplIntStr(int(dayNum)) + ":" + iplIntStr(sbLocalMinutes(off, nowSec))
end function

' the tick's conditions, cached on the stamp: the full
' recompute (the holiday calendar walk included) runs
' once a minute and once per landing, not ~7x a second.
function skyConditionsNow(nowSec as longinteger) as object
    stamp = skyCondStamp(nowSec)
    if m.cond <> invalid and stamp <> "" and m.condStamp = stamp then return m.cond
    cond = sbSceneConditions(m.weather, nowSec)
    m.cond = cond
    m.mood = skyMood(cond)
    m.condStamp = stamp
    return cond
end function

sub onSkyTick()
    ' any hide path stops the sky's work, not just the
    ' collapse: if the shell hid the sidebar whole (the
    ' unpair teardown), park the timer and stand down
    if not m.top.visible
        m.skyTimer.control = "stop"
        return
    end if
    if not m.skyActive or m.weather = invalid then return
    dt = 0.15
    m.skyT = m.skyT + dt
    t = m.skyT
    cond = skyConditionsNow(CreateObject("roDateTime").AsSeconds())
    key = skyKindKey(cond)
    if key <> m.lastKindKey
        m.lastKindKey = key
        skyPaintStatics(cond)
        seedClouds(cond)
        seedFogBanks(cond)
        seedDrops(cond)
        seedStreams(cond)
        seedHolidayFront(cond)
    end if
    gust = sbGustEnvelope(t)
    gustSpeed = 1.0 + (cond.gustRatio - 1.0) * gust
    skyFrameLights(cond, t)
    skyFrameClouds(cond, dt, gustSpeed)
    skyFrameFog(cond, dt, t)
    skyFrameDrops(cond, dt, t, gustSpeed)
    skyFrameStreams(cond, dt, t, gustSpeed, gust)
    skyFrameHoliday(cond, dt, t)
    skyFrameFireworks(cond, dt)
    skyFrameLightning(cond, dt)
    skyFrameProps(cond, t)
end sub

function skyFrac(x as double) as double
    return x - int(x)
end function

' a 0..1..0 triangle over period 1 (the reverse tweens)
function skyTri(x as double) as double
    f = skyFrac(x)
    if f < 0.5 then return f * 2.0
    return 2.0 - f * 2.0
end function

' SidebarHolidayProps.twinkleCurve (@keyframes
' holiday-twinkle: 0% 1.0, 45% 0.25, 60% 0.95, 100% 1.0)
function skyTwinkle(ph as double) as double
    if ph < 0.45 then return 1.0 - 0.75 * (ph / 0.45)
    if ph < 0.60 then return 0.25 + 0.70 * ((ph - 0.45) / 0.15)
    return 0.95 + 0.05 * ((ph - 0.60) / 0.40)
end function

sub skyFrameLights(cond as object, t as double)
    n = m.skyNodes
    cover = cond.cloudCover
    night = not cond.isDay
    if not night
        warm = cond.twilight
        phase = 0.5
        if cond.dayPhase <> invalid then phase = cond.dayPhase
        sunX = 28 + sbLerpD(0.12, 0.88, phase) * 528.0
        sunY = -13.0
        sr = 255
        sg = int(sbLerpD(208.0, 150.0, warm))
        sb2 = int(sbLerpD(150.0, 122.0, warm))
        glowA = sbLerpD(0.16, 0.035, sbSmoothstepD(0.1, 0.95, cover)) * (1.0 + warm * 0.5)
        n.glow.width = 1268
        n.glow.height = 1268
        n.glow.translation = [int(sunX - 634), int(sunY - 634)]
        uiTint(n.glow, skyColor(sr, sg, sb2, int(glowA * 255)))
        raysK = 1.0 - sbSmoothstepD(0.25, 0.6, cover)
        n.rays.visible = raysK > 0.01
        if n.rays.visible
            n.rays.translation = [int(sunX - 528), int(sunY)]
            skySetOp(n.rays, 0.06 * raysK * (0.6 + 0.4 * Sin(t * 0.21)) * (1.0 + warm * 0.4))
        end if
        n.sunCore.visible = true
        n.sunCore.translation = [int(sunX - 42), int(sunY + 30 - 42)]
        uiTint(n.sunCore, skyColor(sr, sg, sb2, 255))
        skySetOp(n.sunCore, 0.5 * raysK)
        n.starfield.visible = false
        n.planet.visible = false
        n.planetGlow.visible = false
    else
        n.glow.width = 1003
        n.glow.height = 1003
        n.glow.translation = [155 - 501, 89 - 501]
        uiTint(n.glow, skyColor(176, 196, 240, int(sbLerpD(0.085, 0.03, cover) * 255)))
        n.rays.visible = false
        n.sunCore.visible = false
        clearness = 1.0 - sbSmoothstepD(0.2, 0.95, cover)
        n.starfield.visible = clearness > 0.02
        skySetOp(n.starfield, clearness * (0.85 + 0.15 * Sin(t * 0.7)))
        clear2 = 1.0 - sbSmoothstepD(0.2, 0.6, cover)
        breath = 0.95 + 0.05 * Sin(t * 0.3)
        n.planet.visible = cover < 0.6
        n.planetGlow.visible = cover < 0.6
        skySetOp(n.planet, clear2 * breath)
        skySetOp(n.planetGlow, 0.34 * clear2 * breath)
    end if
    ' the holiday moon + star ride the same clear factor
    clear = 1.0 - 0.55 * sbSmoothstepD(0.35, 1.0, cover)
    if n.DoesExist("moon")
        if night
            breath = 0.94 + 0.06 * Sin(t * 0.35)
            skySetOp(n.moonHalo1, 0.24 * clear * breath)
            skySetOp(n.moonHalo2, 0.18 * clear)
            skySetOp(n.moon, 0.86 * clear)
            n.moonHalo1.visible = true
            n.moonHalo2.visible = true
        else
            n.moonHalo1.visible = false
            n.moonHalo2.visible = false
            skySetOp(n.moon, 0.12 * clear)
        end if
    end if
    if n.DoesExist("star")
        n.star.visible = night
        n.starGlow.visible = night
        if night
            pulse = 0.82 + 0.18 * Sin(t * 0.9)
            skySetOp(n.starGlow, 0.35 * clear * pulse)
            skySetOp(n.star, clear)
        end if
    end if
end sub

sub skyFrameClouds(cond as object, dt as double, gustSpeed as double)
    side = cond.windSide
    for each c in m.clouds
        if c.poster.visible
        c.x = c.x + side * c.speed * gustSpeed * dt
        span = c.poster.width
        if side > 0.0 and c.x > 556 + span * 0.2 then c.x = 28 - span
        if side < 0.0 and c.x < 28 - span then c.x = 556 + span * 0.2
        c.poster.translation = [int(c.x), int(c.y)]
        end if
    end for
end sub

sub skyFrameFog(cond as object, dt as double, t as double)
    side = cond.windSide
    for each f in m.fogBanks
        if f.poster.visible
        f.x = f.x + side * f.speed * dt
        span = f.poster.width
        if f.x > 556 + 80 then f.x = 28 - span + 80
        if f.x < 28 - span - 80 then f.x = 556 - 80
        f.poster.translation = [int(f.x), int(f.cy - f.poster.height / 2)]
        skySetOp(f.poster, f.a * (0.75 + 0.25 * Sin(t * 0.13 + f.cy)))
        end if
    end for
    for each f in m.hFog
        if f.poster.visible
        f.x = f.x + f.speed * dt
        span = f.poster.width
        if f.x > 556 + 80 then f.x = 28 - span + 80
        if f.x < 28 - span - 80 then f.x = 556 - 80
        f.poster.translation = [int(f.x), int(f.cy - f.poster.height / 2)]
        skySetOp(f.poster, f.a * (0.8 + 0.2 * Sin(t * 0.17 + f.cy)))
        end if
    end for
end sub

sub skyFrameDrops(cond as object, dt as double, t as double, gustSpeed as double)
    kind = cond.precip
    if kind = "none" then return
    for each d in m.drops
        if d.grp.visible
        if kind = "rain"
            d.x = d.x + d.vx * gustSpeed * dt
            d.y = d.y + d.vy * dt
            if d.y - d.len > 1052
                d.y = 28 + skyRnd(-120.0, -20.0)
                d.x = 28 + skyRnd(-120.0, 648.0) - d.vx * 0.2
            end if
            d.grp.rotation = -Atn(d.vx * gustSpeed / d.vy)
        else
            swayAmp = 12.0
            swayRate = 0.6
            if d.near
                swayAmp = 24.0
                swayRate = 0.9
            end if
            sway = Sin(t * swayRate + d.ph) * swayAmp
            d.x = d.x + (d.vx * gustSpeed + sway) * dt
            d.y = d.y + d.vy * dt
            if d.y > 1062
                d.y = 28 + skyRnd(-40.0, -8.0)
                d.x = 28 + skyRnd(0.0, 528.0)
            end if
            if d.x < -12 then d.x = 568
            if d.x > 568 then d.x = -12
        end if
        d.grp.translation = [int(d.x), int(d.y)]
        end if
    end for
end sub

sub skyFrameStreams(cond as object, dt as double, t as double, gustSpeed as double, gust as double)
    side = cond.windSide
    strength = cond.windStrength
    base = sbLerpD(0.13, 0.27, strength) * (0.75 + 0.45 * gust)
    for each s in m.streams
        if s.grp.visible
        s.age = s.age + dt
        if s.age > s.life
            s.age = 0.0
            s.life = skyRnd(4.0, 9.0)
            s.x = 28 - 240
            if side < 0.0 then s.x = 556 + 240
            s.y = sbSkyTopY() + skyRnd(0.0, 0.85 * 904.0)
        end if
        s.x = s.x + side * s.speed * gustSpeed * dt
        s.y = s.y + Sin(t * 0.42 + s.ph) * 8.0 * dt
        lifeFade = sbSmoothstepD(0.0, 0.8, s.age) * (1.0 - sbSmoothstepD(s.life - 1.1, s.life, s.age))
        skySetOp(s.poster, base * lifeFade)
        s.grp.translation = [int(s.x), int(s.y)]
        end if
    end for
    for each l in m.windLeaves
        if l.grp.visible
        l.x = l.x + side * (28.0 + cond.windMph * 3.1) * 2.0 * 0.8 * gustSpeed * dt
        l.y = l.y + (l.vy + Sin(t * 0.9 + l.ph) * 10.0) * dt
        l.rot = l.rot + l.spin * dt
        l.flip = l.flip + l.flipRate * dt
        if l.x < -32 or l.x > 588 or l.y < 60 or l.y > 1092
            l.x = 28 - 20
            if side < 0.0 then l.x = 556 + 20
            l.y = sbSkyTopY() + skyRnd(0.0, 0.8 * 904.0)
        end if
        face = Cos(l.flip)
        l.grp.rotation = l.rot
        l.grp.scale = [face, 1.0]
        skySetOp(l.poster, 0.42 + 0.3 * Abs(face))
        l.grp.translation = [int(l.x), int(l.y)]
        end if
    end for
end sub

' the moment's end, caught mid-flight: the front actors
' no seed pass owns (the bats, the witch, the flock, the
' glints) hide where they are, instead of freezing in
' the air until the next rebuild. The seeded pools
' (drifters, risers, ground fog) need no help here —
' the kind key's holiday term flips in the same tick
' and their reseeds stand them down.
sub skyClearHolidayActors()
    for each b in m.bats
        if b.active
            b.active = false
            b.poster.visible = false
        end if
    end for
    w = m.witchSt
    if w <> invalid and w.active
        w.active = false
        w.poster.visible = false
    end if
    fl = m.flockSt
    if fl <> invalid and fl.active
        fl.active = false
        fl.grp.visible = false
    end if
    for each gl in m.glints
        if gl.active
            gl.active = false
            gl.poster.visible = false
        end if
    end for
end sub

sub skyFrameHoliday(cond as object, dt as double, t as double)
    hm = cond.holidayMoment
    if hm = invalid
        skyClearHolidayActors()
        return
    end if
    night = not cond.isDay
    ' drifters
    for each d in m.drifters
        if d.grp.visible
        d.y = d.y + d.vy * dt
        d.x = d.x + Sin(t * 0.8 + d.ph) * d.sway * dt
        d.rot = d.rot + d.spin * dt
        d.flip = d.flip + d.flipRate * dt
        if d.y > 1080
            d.y = sbSkyTopY() - skyRnd(16.0, 80.0)
            d.x = 28 + skyRnd(-20.0, 548.0)
        end if
        if d.mode = "leaf"
            face = Cos(d.flip)
            d.grp.rotation = d.rot
            d.grp.scale = [face, 1.0]
            skySetOp(d.poster, d.a * (0.6 + 0.4 * Abs(face)))
        else if d.mode = "confetti"
            face = Cos(d.flip)
            d.grp.rotation = d.rot
            d.grp.scale = [face, 1.0]
            skySetOp(d.grp, d.a * (0.45 + 0.55 * Abs(face)))
        end if
        d.grp.translation = [int(d.x), int(d.y)]
        end if
    end for
    ' risers
    for each r in m.risers
        if r.grp.visible
        r.age = r.age + dt
        r.y = r.y + r.vy * dt
        r.x = r.x + Sin(t * 0.5 + r.ph) * 10.0 * dt
        if r.mode = "lantern"
            if r.y < sbSkyTopY() - 60
                r.y = sbSkyBotY() + skyRnd(20.0, 80.0)
                r.x = 28 + skyRnd(0.1, 0.9) * 528
            end if
            fade = sbSmoothstepD(sbSkyTopY() - 40.0, sbSkyTopY() + 452.0, r.y)
            far = 1.0 - sbSmoothstepD(sbSkyTopY(), sbSkyBotY(), r.y)
            s = r.size * sbLerpD(1.0, 0.55, far)
            r.grp.scale = [s, s]
            flick = 0.88 + 0.12 * Sin(t * 7.0 + r.ph) * Sin(t * 3.1 + r.ph)
            skySetOp(r.glow, 0.38 * fade * flick)
            skySetOp(r.body, 0.9 * fade)
        else
            if r.age > r.life or r.y < sbSkyTopY() - 60
                r.age = 0.0
                r.life = skyRnd(6.0, 10.0)
                r.x = 28 + skyRnd(0.06, 0.94) * 528
                r.y = sbSkyBotY() - skyRnd(20.0, 0.18 * 904.0)
            end if
            r.grp.scale = [r.size, r.size]
            lifeFrac = r.age / r.life
            if lifeFrac > 1.0 then lifeFrac = 1.0
            a = Sin(3.14159 * lifeFrac) * (0.6 + 0.4 * Sin(t * 9.0 + r.ph) * Sin(t * 4.3 + r.ph))
            skySetOp(r.glow, 0.55 * a)
            skySetOp(r.body, 0.9 * a)
        end if
        r.grp.translation = [int(r.x), int(r.y)]
        end if
    end for
    ' bats (halloween nights)
    if hm.id = "halloween" and night
        most = int(sbLerpD(2.0, 6.0, hm.moment) + 0.5)
        active = 0
        for each b in m.bats
            if b.active then active = active + 1
        end for
        m.nextBat = m.nextBat - dt
        if m.nextBat <= 0.0 and active < most
            skySpawnBat(cond)
            if hm.moment > 0.5 and Rnd(0) < 0.6 then skySpawnBat(cond)
            m.nextBat = sbLerpD(skyRnd(5.0, 14.0), skyRnd(1.5, 5.0), hm.moment)
        end if
    end if
    for each b in m.bats
        if b.active
        b.x = b.x + b.vx * dt
        b.y = b.baseY + Sin(t * 2.3 + b.ph) * b.bob + Sin(t * 5.1 + b.ph * 2.0) * 5.0
        if b.x < 28 - 60 or b.x > 556 + 60
            b.active = false
            b.poster.visible = false
        else
            flap = Sin(t * b.flapRate + b.ph)
            uri = "pkg:/images/ui/sky_bat2.png"
            if flap >= 0.0 then uri = "pkg:/images/ui/sky_bat1.png"
            if b.poster.uri <> uri then b.poster.uri = uri
            edge = sbMinD(b.x - 28 + 32, 556 + 32 - b.x) / 48.0
            skySetOp(b.poster, sbClampD(edge, 0.0, 1.0))
            b.poster.translation = [int(b.x - b.poster.width / 2), int(b.y - b.poster.height * 0.467)]
        end if
        end if
    end for
    ' the witch crosses the moon on the night itself
    w = m.witchSt
    if w <> invalid
        if hm.id = "halloween" and night and hm.moment > 0.5
            if not w.active
                w.nextIn = w.nextIn - dt
                if w.nextIn <= 0.0
                    w.active = true
                    w.age = 0.0
                    w.x = 556 + 60
                    w.vx = -skyRnd(30.0, 38.0) * 2.0
                end if
            end if
        end if
        if w.active
            w.age = w.age + dt
            w.x = w.x + w.vx * dt
            wy = 255 + Sin(1.1 * w.age) * 10.0
            if w.x < 28 - 90
                w.active = false
                w.poster.visible = false
                w.nextIn = skyRnd(30.0, 50.0)
            else
                w.poster.visible = true
                edge = sbMinD(w.x - 28 + 60, 556 + 60 - w.x) / 60.0
                skySetOp(w.poster, sbClampD(edge, 0.0, 1.0))
                w.poster.translation = [int(w.x - 44), int(wy - 40)]
            end if
        end if
    end if
    ' the flock (thanksgiving days, no snow)
    fl = m.flockSt
    if fl <> invalid
        if hm.id = "thanksgiving" and cond.isDay and cond.precip <> "snow"
            if not fl.active
                fl.nextIn = fl.nextIn - dt
                if fl.nextIn <= 0.0 then skySpawnFlock(cond)
            end if
        end if
        if fl.active
            fl.x = fl.x + fl.vx * dt
            if fl.x < 28 - 180 or fl.x > 556 + 180
                fl.active = false
                fl.grp.visible = false
                fl.nextIn = sbLerpD(skyRnd(30.0, 55.0), skyRnd(14.0, 26.0), hm.moment)
            else
                fl.grp.translation = [int(fl.x), int(fl.y)]
                edge = sbMinD(fl.x - 28 + 120, 556 + 120 - fl.x) / 100.0
                skySetOp(fl.grp, sbClampD(edge, 0.0, 1.0))
                for each bird in fl.birds
                    bird.poster.translation = [int(bird.dx - 9), int(bird.dy - 5 + Sin(t * 5.5 + bird.ph) * 3.0)]
                end for
            end if
        end if
    end if
    ' glints (new year's air)
    if hm.id = "new_year"
        m.nextGlint = m.nextGlint - dt
        if m.nextGlint <= 0.0
            for each gl in m.glints
                if not gl.active
                    gl.active = true
                    gl.age = 0.0
                    gl.life = skyRnd(0.9, 1.6)
                    gl.size = skyRnd(5.0, 9.0)
                    gl.x = 28 + skyRnd(0.08, 0.92) * 528
                    gl.y = sbSkyTopY() + skyRnd(0.05, 0.9) * 904.0
                    gs = int(gl.size * 4.0)
                    gl.poster.width = gs
                    gl.poster.height = gs
                    gl.poster.loadWidth = gs
                    gl.poster.loadHeight = gs
                    gl.poster.visible = true
                    exit for
                end if
            end for
            m.nextGlint = sbLerpD(skyRnd(0.8, 2.0), skyRnd(0.3, 0.9), hm.moment)
        end if
    end if
    for each gl in m.glints
        if gl.active
        gl.age = gl.age + dt
        if gl.age > gl.life
            gl.active = false
            gl.poster.visible = false
        else
            k = Sin(3.14159 * (gl.age / gl.life))
            skySetOp(gl.poster, 0.7 * k)
            gl.poster.translation = [int(gl.x - gl.poster.width / 2), int(gl.y - gl.poster.height / 2)]
        end if
        end if
    end for
end sub

sub skySpawnBat(cond as object)
    for each b in m.bats
        if not b.active
            b.active = true
            dir = 1.0
            if Rnd(0) < 0.5 then dir = -1.0
            b.vx = dir * skyRnd(36.0, 58.0) * 2.0
            b.x = 28 - 32
            if dir < 0.0 then b.x = 556 + 32
            byMoon = m.skyNodes.DoesExist("moon") and Rnd(0) < 0.55
            b.baseY = sbSkyTopY() + skyRnd(0.04, 0.5) * 904.0
            if byMoon then b.baseY = 247 + skyRnd(-28.0, 28.0)
            b.y = b.baseY
            b.ph = skyRnd(0.0, 6.0)
            b.flapRate = skyRnd(13.0, 17.0)
            b.size = skyRnd(8.0, 11.0)
            b.bob = skyRnd(5.0, 11.0)
            b.poster.width = int(b.size * 9.09)
            b.poster.height = int(b.size * 6.8)
            b.poster.loadWidth = b.poster.width
            b.poster.loadHeight = b.poster.height
            b.poster.visible = true
            return
        end if
    end for
end sub

sub skySpawnFlock(cond as object)
    fl = m.flockSt
    fl.active = true
    dir = 1.0
    if Rnd(0) < 0.5 then dir = -1.0
    fl.vx = dir * skyRnd(22.0, 30.0) * 2.0
    fl.x = 28 - 120
    if dir < 0.0 then fl.x = 556 + 120
    fl.y = sbSkyTopY() + skyRnd(0.06, 0.3) * 904.0
    fl.grp.scale = [dir, 1.0]
    fl.grp.visible = true
    fl.grp.translation = [int(fl.x), int(fl.y)]
    nb = 5 + int(Rnd(0) * 4.0)
    if nb > 8 then nb = 8
    for i = 0 to fl.birds.Count() - 1
        bird = fl.birds[i]
        bird.poster.visible = i < nb
        if i = 0
            bird.dx = 0.0
            bird.dy = 0.0
        else
            rank = (i + 1) \ 2
            bird.dx = -rank * 18.0
            bird.dy = rank * 11.0
            if i mod 2 = 0 then bird.dy = -rank * 11.0
        end if
        bird.ph = skyRnd(0.0, 6.283)
    end for
end sub

sub skyFrameFireworks(cond as object, dt as double)
    hm = cond.holidayMoment
    level = 0.0
    if hm <> invalid and not cond.isDay then level = hm.fireworks
    rk = m.fwRocket
    bu = m.fwBurst
    if level <= 0.0
        if rk.active
            rk.active = false
            rk.poster.visible = false
        end if
    else
        palette = skyFireworkPalette(cond)
        if not rk.active
            m.nextRocket = m.nextRocket - dt
            if m.nextRocket <= 0.0
                rk.active = true
                rk.rgb = palette[int(Rnd(0) * palette.Count())]
                rk.x = 28 + skyRnd(0.18, 0.82) * 528
                rk.burstAt = sbSkyTopY() + skyRnd(0.08, 0.45) * 904.0
                climb = 1062.0 - rk.burstAt
                rk.vy = -climb * 0.5108 * skyRnd(1.35, 1.6)
                rk.y = 1062.0
                uiTint(rk.poster, skyColorA(rk.rgb, 255))
                skySetOp(rk.poster, 0.9)
                rk.poster.visible = true
                m.nextRocket = sbLerpD(skyRnd(4.0, 9.0), skyRnd(0.7, 1.8), level)
            end if
        end if
        if rk.active
            rk.y = rk.y + rk.vy * dt
            rk.vy = rk.vy * (0.6 ^ dt)
            rk.poster.translation = [int(rk.x - 5), int(rk.y - 5)]
            if rk.y <= rk.burstAt or rk.vy > -80.0
                rk.active = false
                rk.poster.visible = false
                skyBurst(rk.x, rk.y, rk.rgb, palette)
            end if
        end if
    end if
    ' sparks: gravity pulls, the air holds them back
    drag = 0.35 ^ dt
    for each s in m.sparks
        if s.active
        s.age = s.age + dt
        if s.age >= s.life
            s.active = false
            s.poster.visible = false
        else
            s.vx = s.vx * drag
            s.vy = s.vy * drag + 68.0 * dt
            s.x = s.x + s.vx * dt
            s.y = s.y + s.vy * dt
            k = 1.0 - s.age / s.life
            a = (k ^ 1.2) * 0.95
            if k < 0.3 then a = a * (0.45 + 0.55 * Abs(Sin(s.age * 38.0 + s.x)))
            a = a * sbSmoothstepD(0.0, 0.12, s.age)
            skySetOp(s.poster, a)
            s.poster.translation = [int(s.x - 5), int(s.y - 5)]
        end if
        end if
    end for
    if bu.active
        bu.age = bu.age + dt
        if bu.age > 0.5
            bu.active = false
            bu.poster.visible = false
        else
            skySetOp(bu.poster, 0.16 * (1.0 - bu.age / 0.5))
        end if
    end if
end sub

sub skyBurst(x as double, y as double, rgb as object, palette as object)
    bu = m.fwBurst
    bu.active = true
    bu.age = 0.0
    bu.poster.translation = [int(x - 140), int(y - 140)]
    uiTint(bu.poster, skyColorA(rgb, 255))
    skySetOp(bu.poster, 0.16)
    bu.poster.visible = true
    second = rgb
    if Rnd(0) < 0.4 then second = palette[int(Rnd(0) * palette.Count())]
    maxSpeed = skyRnd(120.0, 170.0) * 2.0
    for each s in m.sparks
        if not s.active
            s.active = true
            ang = Rnd(0) * 6.28318
            v = maxSpeed * (0.35 + 0.65 * Sqr(Rnd(0)))
            s.vx = Cos(ang) * v
            s.vy = Sin(ang) * v
            s.x = x
            s.y = y
            s.age = 0.0
            s.life = skyRnd(1.4, 2.4)
            s.rgb = rgb
            if Rnd(0) < 0.3 then s.rgb = second
            uiTint(s.poster, skyColorA(s.rgb, 255))
            s.poster.translation = [int(x - 5), int(y - 5)]
            s.poster.visible = true
        end if
    end for
end sub

sub skyFrameLightning(cond as object, dt as double)
    poster = m.skyNodes.lightning
    if not cond.thunder
        m.flash = 0.0
        m.flashStage = 0
        skySetOp(poster, 0.0)
        return
    end if
    if m.flashStage = 0
        m.nextFlash = m.nextFlash - dt
        if m.nextFlash <= 0.0
            m.flashStage = 1
            m.flashStageT = 0.0
            fx = 28 + skyRnd(0.15, 0.85) * 528
            poster.translation = [int(fx - 600), 79 - 600]
        end if
    else if m.flashStage = 1
        m.flash = 0.55
        m.flashStageT = m.flashStageT + dt
        if m.flashStageT > 0.07
            m.flashStage = 2
            m.flashStageT = 0.0
        end if
    else if m.flashStage = 2
        m.flash = 0.12
        m.flashStageT = m.flashStageT + dt
        if m.flashStageT > 0.06
            m.flashStage = 3
            m.flash = 1.0
        end if
    else
        m.flash = m.flash * Exp(-4.5 * dt)
        if m.flash < 0.02
            m.flash = 0.0
            m.flashStage = 0
            m.nextFlash = skyRnd(7.0, 18.0)
        end if
    end if
    skySetOp(poster, 0.22 * m.flash)
end sub

sub skyFrameProps(cond as object, t as double)
    mood = m.mood
    if mood = invalid then return
    p = m.propNodes
    night = mood.night
    id = mood.id
    ' header tint: breathing, or candle-wavering on
    ' halloween night
    if p.DoesExist("tint1")
        if id = "halloween" and night
            cyc = skyFrac(t / 3.1)
            alphaMul = 0.88
            if cyc < 0.23 then alphaMul = 1.0
            if cyc >= 0.27 and cyc < 0.61 then alphaMul = 0.97
            if cyc >= 0.61 and cyc < 0.66 then alphaMul = 0.90
            if cyc >= 0.66 and cyc < 0.83 then alphaMul = 1.0
            if cyc >= 0.23 and cyc < 0.27 then alphaMul = 0.86
        else
            alphaMul = 0.8 + 0.2 * skyTri(t / 7.0)
        end if
        a1 = 0.20
        a2 = 0.13
        if mood.moment
            a1 = 0.28
            a2 = 0.18
        end if
        skySetOp(p.tint1, a1 * alphaMul)
        skySetOp(p.tint2, a2 * alphaMul)
    end if
    if p.DoesExist("cobweb")
        op = 0.8 + 0.2 * skyTri(t / 6.0)
        if not night then op = op * 0.77
        skySetOp(p.cobweb, op)
    end if
    if p.DoesExist("sleighGrp")
        grp = p.sleighGrp
        if not night
            grp.visible = false
        else
            v = skyFrac(t / 40.0)
            if v >= 0.28
                grp.visible = false
            else
                u = v / 0.28
                grp.visible = true
                cx = 28 + (-0.45 + 1.57 * u) * 528 + 66
                cy = 96 - 16 * Sin(u * 6.28318)
                grp.translation = [int(cx), int(cy)]
                rotDeg = -4.0 + (v / 0.10) * 2.0
                if v >= 0.10 and v < 0.20 then rotDeg = -2.0 - ((v - 0.10) / 0.10) * 3.0
                if v >= 0.20 then rotDeg = -5.0 + ((v - 0.20) / 0.08)
                grp.rotation = rotDeg * 0.0174533
                skySetOp(p.sleighPoster, 0.92)
            end if
        end if
    end if
    ' the spider on its silk (19 s cycle)
    if p.DoesExist("spider")
        cyc = skyFrac(t / 19.0)
        dropF = 0.12
        if cyc >= 0.34 and cyc < 0.48
            dropF = 0.12 + 0.88 * sbSmoothstepD(0.34, 0.48, cyc)
        else if cyc >= 0.48 and cyc < 0.53
            dropF = 1.0 - 0.10 * sbSmoothstepD(0.48, 0.53, cyc)
        else if cyc >= 0.53 and cyc < 0.58
            dropF = 0.90 + 0.10 * sbSmoothstepD(0.53, 0.58, cyc)
        else if cyc >= 0.58 and cyc < 0.66
            dropF = 1.0
        else if cyc >= 0.66 and cyc < 0.84
            dropF = 1.0 - 0.88 * sbSmoothstepD(0.66, 0.84, cyc)
        end if
        silkLen = 92.0 * dropF
        p.silk.height = int(silkLen)
        if p.silk.height < 1 then p.silk.height = 1
        p.silk.loadHeight = p.silk.height
        p.spider.translation = [446, int(silkLen) - 8]
    end if
    ' hanging props sway with the wind
    if p.DoesExist("hang1")
        swayDeg = 2.2 + mood.wind * 8.0
        swaySec = 4.6 - mood.wind * 2.4
        skySway(p.hang1, swayDeg, swaySec, t, 0.0, night, id)
        skySway(p.hang2, swayDeg, swaySec, t, 1.7, night, id)
    end if
    ' the garland's bulbs
    if p.DoesExist("bulbs")
        for i = 0 to p.bulbs.Count() - 1
            bulb = p.bulbs[i]
            a = 0.6
            if night then a = skyTwinkle(skyFrac(t / 2.8 + i * (0.61 / 2.8)))
            skySetOp(bulb.core, a)
            skySetOp(bulb.glow, 0.7 * a)
        end for
    end if
    ' spill light + rim at the bottom card
    if p.DoesExist("spill")
        flicker = 1.0
        if id = "halloween"
            cyc = skyFrac(t / 2.6)
            flicker = 0.82
            if cyc < 0.37 then flicker = 1.0
            if cyc >= 0.41 and cyc < 0.73 then flicker = 1.15
            if cyc >= 0.37 and cyc < 0.41 then flicker = 0.70
        else if id <> "thanksgiving"
            flicker = 0.75 + 0.25 * skyTri(t / 3.4)
        end if
        washBase = 0.55
        if id = "thanksgiving" then washBase = 0.45
        if night then washBase = 1.0
        peak = 0.12
        if mood.moment then peak = 0.17
        skySetOp(p.spill, peak * washBase * flicker)
        rimBase = 0.60
        if id = "thanksgiving" then rimBase = 0.40
        if night then rimBase = 1.0
        skySetOp(p.rim, 0.5 * rimBase * flicker)
    end if
    if p.DoesExist("candle")
        cyc = skyFrac(t / 2.6)
        bright = 0.90
        if cyc < 0.37 then bright = 1.0
        if cyc >= 0.41 and cyc < 0.73 then bright = 1.08
        if cyc >= 0.37 and cyc < 0.41 then bright = 0.82
        op = bright
        if not night then op = bright * 0.5
        skySetOp(p.candle, op)
        soft = 0.96 + 0.08 * skyTri(t / 0.9)
        sz = int(64 * soft)
        p.candle.width = sz
        p.candle.height = sz
        p.candle.translation = [500 - sz \ 2, 1021 - sz \ 2]
        if night
            p.pumpkinPlain.blendColor = "0xC7C7C7FF"
        else
            p.pumpkinPlain.blendColor = "0xFFFFFFFF"
        end if
    end if
    if p.DoesExist("turkeyGrp")
        cyc = skyFrac(t / 28.0)
        frac2 = 0.0
        if cyc >= 0.06 and cyc < 0.38
            frac2 = sbSmoothstepD(0.06, 0.38, cyc)
        else if cyc >= 0.38 and cyc < 0.50
            frac2 = 1.0
        else if cyc >= 0.50 and cyc < 0.82
            frac2 = 1.0 - sbSmoothstepD(0.50, 0.82, cyc)
        end if
        stepV = skyTri(t / 0.55)
        p.turkeyGrp.translation = [int(28 + 16 + 36 + frac2 * 424), 1052 - int(3 * stepV)]
        p.turkeyGrp.rotation = (-1.5 + 3.0 * stepV) * 0.0174533
        faceRight = cyc < 0.44 or cyc >= 0.94
        p.turkeyR.visible = faceRight
        p.turkeyL.visible = not faceRight
        dimC = "0xFFFFFFFF"
        if night then dimC = "0xC7C7C7FF"
        p.turkeyR.blendColor = dimC
        p.turkeyL.blendColor = dimC
    end if
    if p.DoesExist("snowcap")
        if night
            uiTint(p.snowcap, skyColor(196, 210, 232, 217))
        else
            uiTint(p.snowcap, skyColor(242, 247, 255, 230))
        end if
    end if
    if p.DoesExist("treeLights")
        p.treePoster.blendColor = "0xFFFFFFFF"
        if night then p.treePoster.blendColor = "0xD9D9D9FF"
        for i = 0 to p.treeLights.Count() - 1
            lt = p.treeLights[i]
            lt.glow.visible = night
            lt.core.visible = night
            if night
                a = 0.75 + 0.25 * skyTri(t / 3.0)
                if not lt.star then a = skyTwinkle(skyFrac(t / 2.4 + i * (0.73 / 2.4)))
                skySetOp(lt.glow, 0.85 * a)
                skySetOp(lt.core, a)
            end if
        end for
    end if
end sub

sub skySway(h as object, swayDeg as double, swaySec as double, t as double, off as double, night as boolean, id as string)
    ang = -swayDeg * Cos(3.14159 * (t + off) / swaySec)
    h.grp.rotation = ang * 0.0174533
    pulse = 0.75 + 0.25 * skyTri((t + off) / 3.4)
    glowBase = 0.22
    if id = "lunar_new_year" then glowBase = 0.36
    gop = glowBase * 0.35
    if night then gop = glowBase * pulse
    skySetOp(h.glow, gop)
    if id = "christmas"
        if night
            h.art.blendColor = "0xC7C7C7FF"
        else
            h.art.blendColor = "0xFFFFFFFF"
        end if
    end if
end sub

' the per-scene statics: palette, ceiling, sprites and
' tints that follow the conditions but not the frame
sub skyPaintStatics(cond as object)
    n = m.skyNodes
    night = not cond.isDay
    storm = cond.thunder
    if storm
        uiTint(n.backdrop, skyColor(16, 20, 30, 230))
    else if night
        uiTint(n.backdrop, skyColor(8, 10, 20, 128))
    else if cond.sky = "clear"
        uiTint(n.backdrop, skyColor(30, 44, 68, 140))
    else if cond.sky = "partly" or cond.sky = "cloudy"
        uiTint(n.backdrop, skyColor(26, 36, 56, 166))
    else if cond.sky = "fog"
        uiTint(n.backdrop, skyColor(24, 30, 38, 217))
    else
        uiTint(n.backdrop, skyColor(20, 26, 38, 204))
    end if
    cover = cond.cloudCover
    if cover > 0.55
        crgb = [70, 80, 98]
        if storm then crgb = [28, 32, 44]
        if night then crgb = [34, 40, 56]
        ca = (cover - 0.55) * 0.3
        if storm then ca = (cover - 0.55) * 0.5
        uiTint(n.ceiling, skyColorA(crgb, int(ca * 255)))
        n.ceiling.visible = true
    else
        n.ceiling.visible = false
    end if
    ' holiday washes: day shows top + bottom, night the
    ' warm light from below
    if n.DoesExist("washTop")
        n.washTop.visible = not night
        n.washBot.visible = not night
        n.washNight.visible = night
    end if
    tintClouds(cond)
    tintFog(cond)
end sub

' ------------------------------------------------------------ node helpers

sub clearGroup(g as object)
    while g.getChildCount() > 0
        g.removeChild(g.getChild(0))
    end while
end sub

function makeRect(x as integer, y as integer, w as integer, h as integer, color as string) as object
    return makeRectAt(x, y, w, h, color)
end function

function makeRectAt(x as integer, y as integer, w as integer, h as integer, color as string) as object
    r = CreateObject("roSGNode", "Rectangle")
    r.translation = [x, y]
    r.width = w
    r.height = h
    r.color = color
    return r
end function

function makeLabel(x as integer, y as integer, w as integer, h as integer, text as string, font as string, color as string) as object
    lbl = CreateObject("roSGNode", "Label")
    lbl.translation = [x, y]
    lbl.width = w
    lbl.height = h
    lbl.text = text
    lbl.font = font
    lbl.color = color
    return lbl
end function
