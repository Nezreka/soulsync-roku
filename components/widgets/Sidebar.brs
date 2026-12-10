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

function sbDrawerW() as integer
    return 396
end function

function sbColX() as integer
    return 33
end function

function sbColW() as integer
    return 372
end function

function sbRowH() as integer
    return 50
end function

function sbSectionH() as integer
    return 44
end function

function sbDividerH() as integer
    return 25
end function

function sbListTop(hasProfile as boolean) as integer
    if hasProfile then return 189
    return 126
end function

function sbListBottom() as integer
    return 1047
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
    if input = invalid or type(input) <> "roAssociativeArray" then return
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
    if input.DoesExist("settings") and type(input.settings) = "roAssociativeArray" then settings = input.settings
    if input.DoesExist("theme") and type(input.theme) = "roAssociativeArray" then m.theme = input.theme
    if input.DoesExist("serverPrefs") and type(input.serverPrefs) = "roAssociativeArray" then serverPrefs = input.serverPrefs
    if input.DoesExist("libraries") and type(input.libraries) = "roArray" then libraries = input.libraries
    if input.DoesExist("isAdmin") then isAdmin = input.isAdmin = true
    if input.DoesExist("isGuest") then isGuest = input.isGuest = true
    if input.DoesExist("watchingCount") then watchingCount = input.watchingCount
    if input.DoesExist("notifyCount") then notifyCount = input.notifyCount
    if input.DoesExist("profileName") then m.profileName = hmPrimStr(input.profileName)
    if input.DoesExist("avatarUrl") then m.avatarUrl = hmPrimStr(input.avatarUrl)
    if input.DoesExist("serverName") and hmPrimStr(input.serverName) <> "" then m.serverName = hmPrimStr(input.serverName)
    if input.DoesExist("weatherLabel") then m.weatherLabel = hmPrimStr(input.weatherLabel)
    if input.DoesExist("railHidden") then m.railHidden = input.railHidden = true
    if input.DoesExist("current") and type(input.current) = "roAssociativeArray" then current = input.current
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
    brand = CreateObject("roSGNode", "Poster")
    brand.translation = [42, 36]
    brand.width = 42
    brand.height = 42
    brand.loadWidth = 84
    brand.loadHeight = 84
    brand.loadDisplayMode = "scaleToFit"
    brand.uri = "pkg:/images/icon_side_hd.png"
    m.headerGroup.appendChild(brand)
    name = makeLabel(96, 34, 230, 38, m.serverName, "font:MediumBoldSystemFont", "0xFFFFFFFF")
    m.headerGroup.appendChild(name)
    bar = makeRect(96, 76, 66, 3, m.theme.accent_light)
    m.headerGroup.appendChild(bar)
    if m.weatherLabel <> ""
        weather = makeLabel(187, 36, 210, 24, m.weatherLabel, "font:SmallSystemFont", "0xFFFFFF9E")
        weather.horizAlign = "right"
        m.headerGroup.appendChild(weather)
    end if
end sub

sub buildProfileRow()
    clearGroup(m.profileGroup)
    m.profileNodes = invalid
    if not m.hasProfile then return
    g = CreateObject("roSGNode", "Group")
    g.translation = [sbColX(), 120]
    bg = makeRect(0, 0, sbColW(), 60, "0xFFFFFF0D")
    g.appendChild(bg)
    avatarBg = makeRect(15, 11, 39, 39, m.avatarColor)
    g.appendChild(avatarBg)
    initial = makeLabel(15, 11, 39, 39, profileInitial(m.profileName), "font:MediumBoldSystemFont", "0x000000FF")
    initial.horizAlign = "center"
    initial.vertAlign = "center"
    g.appendChild(initial)
    poster = CreateObject("roSGNode", "Poster")
    poster.translation = [15, 11]
    poster.width = 39
    poster.height = 39
    poster.loadWidth = 78
    poster.loadHeight = 78
    poster.loadDisplayMode = "scaleToFill"
    poster.uri = m.avatarUrl
    poster.visible = m.avatarUrl <> ""
    g.appendChild(poster)
    name = makeLabel(69, 0, 240, 60, m.profileName, "font:SmallBoldSystemFont", "0xFFFFFFFF")
    name.vertAlign = "center"
    g.appendChild(name)
    chevron = makeLabel(330, 0, 30, 60, "›", "font:MediumSystemFont", m.theme.text_secondary)
    chevron.horizAlign = "center"
    chevron.vertAlign = "center"
    g.appendChild(chevron)
    m.profileGroup.appendChild(g)
    m.profileNodes = { bg: bg, name: name, chevron: chevron }
end sub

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

function buildRow(row as object, y as integer) as dynamic
    g = CreateObject("roSGNode", "Group")
    g.translation = [sbColX(), y]
    m.listGroup.appendChild(g)
    if row.kind = "section"
        lbl = makeLabel(18, 16, 340, 22, row.label, "font:SmallBoldSystemFont", thAlpha(m.theme.text_secondary, "C7"))
        g.appendChild(lbl)
        return { }
    end if
    if row.kind = "divider"
        g.appendChild(makeRect(6, 12, 360, 2, m.theme.line))
        return { }
    end if
    bg = makeRect(0, 0, sbColW(), sbRowH(), "0x00000000")
    g.appendChild(bg)
    bar = makeRect(12, 11, 5, 27, "0x00000000")
    g.appendChild(bar)
    glyph = makeLabel(31, 0, 30, sbRowH(), row.glyph, "font:MediumSystemFont", m.theme.text_soft)
    glyph.horizAlign = "center"
    glyph.vertAlign = "center"
    g.appendChild(glyph)
    lbl = makeLabel(79, 0, 275, sbRowH(), row.label, "font:SmallSystemFont", m.theme.text_soft)
    lbl.vertAlign = "center"
    g.appendChild(lbl)
    badgeBg = invalid
    badgeLbl = invalid
    if row.badge > 0
        text = iplIntStr(row.badge)
        bw = 24 + 11 * len(text)
        badgeBg = makeRect(sbColW() - 18 - bw, 12, bw, 26, "0x10B98138")
        g.appendChild(badgeBg)
        badgeLbl = makeLabel(sbColW() - 18 - bw, 12, bw, 26, text, "font:SmallBoldSystemFont", "0x6EE7B7FF")
        badgeLbl.horizAlign = "center"
        badgeLbl.vertAlign = "center"
        g.appendChild(badgeLbl)
    end if
    return { group: g, bg: bg, bar: bar, glyph: glyph, label: lbl, y: y, h: sbRowH() }
end function

sub buildPill()
    clearGroup(m.pillGroup)
    hasAvatar = m.hasProfile
    height = 234
    if hasAvatar then height = 294
    y0 = (1080 - height) \ 2
    m.pillGroup.appendChild(makeRectAt(18, y0, 71, height, "0xFFFFFF24"))
    m.pillGroup.appendChild(makeRectAt(19, y0 + 1, 69, height - 2, "0x0A0C16C4"))
    y = y0 + 18
    brand = CreateObject("roSGNode", "Poster")
    brand.translation = [35, y]
    brand.width = 36
    brand.height = 36
    brand.loadWidth = 72
    brand.loadHeight = 72
    brand.loadDisplayMode = "scaleToFit"
    brand.uri = "pkg:/images/icon_side_hd.png"
    m.pillGroup.appendChild(brand)
    y = y + 36 + 21
    if hasAvatar
        m.pillGroup.appendChild(makeRectAt(34, y, 39, 39, m.avatarColor))
        initial = makeLabel(34, y, 39, 39, profileInitial(m.profileName), "font:MediumBoldSystemFont", "0x000000FF")
        initial.horizAlign = "center"
        initial.vertAlign = "center"
        m.pillGroup.appendChild(initial)
        poster = CreateObject("roSGNode", "Poster")
        poster.translation = [34, y]
        poster.width = 39
        poster.height = 39
        poster.loadWidth = 78
        poster.loadHeight = 78
        poster.loadDisplayMode = "scaleToFill"
        poster.uri = m.avatarUrl
        poster.visible = m.avatarUrl <> ""
        m.pillGroup.appendChild(poster)
        y = y + 39 + 21
    end if
    searchTint = "0xFFFFFFC7"
    homeTint = "0xFFFFFFC7"
    cur = { dest: "", id: "", mediaType: "" }
    if m.top.modelData <> invalid and m.top.modelData.DoesExist("current") then cur = m.top.modelData.current
    if sbIsSelected("search", "", cur, false) then searchTint = m.theme.accent_light
    if sbIsSelected("/player", "", cur, false) then homeTint = m.theme.accent_light
    search = makeLabel(19, y, 69, 27, "⌕", "font:MediumSystemFont", searchTint)
    search.horizAlign = "center"
    search.vertAlign = "center"
    m.pillGroup.appendChild(search)
    y = y + 27 + 21
    home = makeLabel(19, y, 69, 27, "⌂", "font:MediumSystemFont", homeTint)
    home.horizAlign = "center"
    home.vertAlign = "center"
    m.pillGroup.appendChild(home)
    y = y + 27 + 21
    menu = makeLabel(19, y, 69, 27, "≡", "font:MediumSystemFont", "0xFFFFFFB8")
    menu.horizAlign = "center"
    menu.vertAlign = "center"
    m.pillGroup.appendChild(menu)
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
            m.profileNodes.bg.color = "0xFFFFFFFF"
            m.profileNodes.name.color = m.theme.ink
            m.profileNodes.chevron.color = m.theme.ink
        else
            m.profileNodes.bg.color = "0xFFFFFF0D"
            m.profileNodes.name.color = "0xFFFFFFFF"
            m.profileNodes.chevron.color = m.theme.text_secondary
        end if
    end if
    for i = 0 to m.listRows.Count() - 1
        nodes = m.rowNodes[i]
        if nodes <> invalid and nodes.DoesExist("bg")
            row = m.listRows[i]
            if i = focusedRow
                nodes.bg.color = "0xFFFFFFFF"
                nodes.label.color = m.theme.ink
                nodes.glyph.color = m.theme.ink
                nodes.label.font = "font:SmallBoldSystemFont"
            else if row.selected
                ' Android's selected wash is an accent
                ' gradient (0.24 -> 0.06); the flat stand-in
                ' uses the gradient's mean alpha, 0x26, over
                ' the theme accent; the label is Android's
                ' pure Color.White, not the theme text color
                nodes.bg.color = thAlpha(m.theme.accent, "26")
                nodes.label.color = "0xFFFFFFFF"
                nodes.glyph.color = m.theme.accent_light
                nodes.label.font = "font:SmallBoldSystemFont"
            else
                nodes.bg.color = "0x00000000"
                nodes.label.color = m.theme.text_soft
                nodes.glyph.color = m.theme.text_soft
                nodes.label.font = "font:SmallSystemFont"
            end if
            if row.selected
                nodes.bar.color = m.theme.accent_light
            else
                nodes.bar.color = "0x00000000"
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
    m.listGroup.clippingRect = [0, m.scrollOffset, 440, viewportH]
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
