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
' DIVERGENCE: the animated sky and holiday props behind
' the header (SidebarSky / SidebarHolidayProps) are not
' drawn; the header carries the weather label the sky's
' data produces (see sidebarlogic.brs).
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
'   railHidden:  the shell's tvSidebarHidden
'   current:     {dest, id, mediaType} — where the shell is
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
    if input.DoesExist("settings") and rkType(input.settings) = "roAssociativeArray" then settings = input.settings
    if input.DoesExist("theme") and rkType(input.theme) = "roAssociativeArray" then m.theme = input.theme
    if input.DoesExist("serverPrefs") and rkType(input.serverPrefs) = "roAssociativeArray" then serverPrefs = input.serverPrefs
    if input.DoesExist("libraries") and rkType(input.libraries) = "roArray" then libraries = input.libraries
    if input.DoesExist("isAdmin") then isAdmin = input.isAdmin = true
    if input.DoesExist("isGuest") then isGuest = input.isGuest = true
    if input.DoesExist("watchingCount") then watchingCount = input.watchingCount
    if input.DoesExist("notifyCount") then notifyCount = input.notifyCount
    if input.DoesExist("profileName") then m.profileName = hmPrimStr(input.profileName)
    if input.DoesExist("avatarUrl") then m.avatarUrl = hmPrimStr(input.avatarUrl)
    if input.DoesExist("serverName") and hmPrimStr(input.serverName) <> "" then m.serverName = hmPrimStr(input.serverName)
    if input.DoesExist("weatherLabel") then m.weatherLabel = hmPrimStr(input.weatherLabel)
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
        railHidden: m.railHidden, current: current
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
    m.headerGroup.appendChild(uiLabel(m.serverName, nameX, 44 + 14, 300, 44, 18, "extrabold", "0xFFFFFFFF", "left"))
    bar = CreateObject("roSGNode", "Group")
    bar.translation = [nameX, 44 + 14 + 44 + 6]
    bar.appendChild(uiRound(0, 0, 30, 4, 2, "0xF43F5EFF"))
    bar.appendChild(uiRound(29, 0, 30, 4, 0, m.theme.accent_light))
    bar.appendChild(uiRound(58, 0, 30, 4, 2, "0x38BDF8FF"))
    m.headerGroup.appendChild(bar)
    if m.weatherLabel <> ""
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
    for i = 0 to m.listRows.Count() - 1
        if i = dividerIdx then y = y + gap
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
    focusModelTarget()
    return true
end function

function collapseSidebar() as boolean
    if not m.expanded then return true
    m.expanded = false
    m.scrim.visible = false
    m.drawerGroup.visible = false
    m.pillGroup.visible = not m.railHidden
    return true
end function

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
