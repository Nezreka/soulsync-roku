' DownloadsScreen.brs — the Downloads destinations.
'
' TRANSLATION (method rule, Dec 10, 2026): a direct
' translation of the Android sources at Android main
' ee39d5e6d12adc3a04ca66652ed777e64b16de95 (0.8.5):
'   - app/player OfflineDownloadsScreen.kt: the
'     DownloadsScreen TV branch (TvDeviceDownloads) and
'     RemoteDeviceCard — the remote manager for the
'     profile's phones/tablets — plus the shared
'     primitives it renders with (DeviceChip, KindHeader,
'     SectionLabel, PillButton, FilterChipPill,
'     shelfColor).
'   - app/player OfflineDownloadsUi.kt: the
'     DownloadSheet (send mode) on AdaptiveTvSheet, with
'     SheetToggle / SheetButton / DlTag and DlColors.
'   - app/player DownloadsAndAdminScreens.kt:
'     AdminUsersScreen (mode "admin"), whose My
'     Downloads tab is the device manager above; its
'     header tabs are TvCinemaPillTab
'     (TvCinemaVideoBrowse.kt).
'   - feature/pairing SoulSyncTheme.kt: SoulSyncColors;
'     the DlColors set is a fixed table in Android and is
'     one here (the c* fields in init), every constant
'     reordered from Android's AARRGGBB to Roku's
'     RRGGBBAA. The accent set and the canvas tokens come
'     from the profile theme (theme.brs) as before.
' The data layer is source/player/downloadlogic.brs; the
' downloads view prefs live in source/player/deviceprefs.brs.
' Study: docs/pages/downloads.md.
'
' Geometry: Android TV dp/sp x 2 on the 1920x1080 frame
' (ui.brs' rule). The TV faces pad start 78 dp / end
' 32 dp (TvDeviceDownloads' contentPadding, AdminUsers'
' sidePadStart/End): content x = 156, width 1700.
'
' DIVERGENCE (marked): the phone face's local downloads
' list is not ported — this box has no local media store,
' and Android's TV face is exactly this remote manager.
' DIVERGENCE (marked): the sheet panel is the port's
' sheet idiom (DetailScreen's): a flat theme.card panel
' docked right at Android's 480 dp width over the 56%
' scrim. Android's panel also carries a one-sided
' 24 dp rounding and a two-stop vertical gradient;
' SceneGraph rounds uniformly and the port's sheets
' stand flat (the profile sheet bakes its own sprite;
' this one follows Detail).
' DIVERGENCE (marked): the two headers stay fixed while
' the list scrolls under them (the port's screen frame;
' Android scrolls the devices header and the admin
' subtitle with the list, and pins the admin tabs in
' its fixed header — here the tabs ride as the list's
' first line so the focus model is one list, as in
' every other port screen).
' DIVERGENCE (marked): Android's loading state is a
' spinner (CircularProgressIndicator / LoadingBox);
' the port draws its "Loading…" line, as before.
' DIVERGENCE (marked): the sheet's Close button is the
' port's own (Android dismisses with Back, which also
' works here); it is drawn as Android's SheetButton in
' its non-primary form so the remote always has a way
' out of the sheet.

sub init()
    m.canvas = m.top.findNode("canvas")
    m.wash = m.top.findNode("wash")
    m.rowsClip = m.top.findNode("rowsClip")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.headerGroup = m.top.findNode("headerGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.loadingLabel = m.top.findNode("loadingLabel")
    m.clockGroup = m.top.findNode("clockGroup")
    m.modalGroup = m.top.findNode("modalGroup")
    m.modalPanel = m.top.findNode("modalPanel")
    m.modalClip = m.top.findNode("modalClip")
    m.modalRows = m.top.findNode("modalRows")
    m.loadingLabel.font = uiFont(14, "regular")
    m.theme = thDefaultTheme()
    m.mode = "devices"
    m.baseUrl = ""
    m.visitGen = 0
    m.visitBase = 0
    m.tasks = []
    m.loading = false
    m.focusIdx = 0
    m.focusStop = invalid
    m.lines = []
    m.stops = []
    m.viewH = 876
    ' frame geometry (Android TV dp x 2): the faces'
    ' 78 dp start / 32 dp end padding, the device card's
    ' 16 dp inner padding, the admin list's extra 16 dp.
    m.X0 = 156
    m.CW = 1700
    m.CX = 188
    m.CW2 = 1636
    m.AX = 188
    m.AW = 1636
    ' DlColors (OfflineDownloadsUi.kt), fixed in Android:
    ' Raise / Raise2 / Line / Line2 / Muted / Warn /
    ' Smart / SmartBg / Bad / Done, RRGGBBAA.
    m.cRaise = "0x14141CFF"
    m.cRaise2 = "0x1C1C27FF"
    m.cLine = "0xFFFFFF12"
    m.cLine2 = "0xFFFFFF24"
    m.cMuted = "0x8F92A3FF"
    m.cWarn = "0xFFB547FF"
    m.cSmart = "0x9DB3FFFF"
    m.cSmartBg = "0x7C9CFF29"
    m.cBad = "0xFDA4AFFF"
    m.cDone = "0x6EE7B7FF"
    m.cWhite = "0xFFFFFFFF"
    ' devices view state
    m.devices = []
    m.devicesLoaded = false
    m.devicesError = ""
    m.notes = {}
    m.folded = {}
    m.pendingNoteDevice = ""
    ' admin state
    m.adminTab = "users"
    m.adminOverview = invalid
    m.adminError = ""
    m.adminProfileFilter = 0
    m.adminStatus = ""
    ' sheet state
    m.sheet = invalid
    m.sheetStops = []
    m.sheetIdx = 0
    m.sheetFocusStop = invalid
    m.sheetQualityMemory = ""
    ' the clock pill (TvDetailTopRightHud, DetailScreen's
    ' build): a 15 s timer keeps it current.
    m.clockTimer = CreateObject("roSGNode", "Timer")
    m.clockTimer.duration = 15
    m.clockTimer.repeat = true
    m.clockTimer.observeField("fire", "onClockTimer")
    ' the motion engine (animlogic.brs, docs/motion-study.md)
    anInit()
    m.anTimer.observeField("fire", "anTimerFired")
    m.top.appendChild(m.clockTimer)
    buildClock()
    updateClock()
    m.clockTimer.control = "start"
    m.top.observeField("focusedChild", "onFocusedChild")
end sub

sub anTimerFired()
    tags = anStep()
    for each t in tags
        anHandleDone(t)
    end for
end sub

sub anHandleDone(tag as string)
    if tag = "sheetout"
        if m.sheet = invalid then m.modalGroup.visible = false
    end if
end sub

sub onThemeData()
    applyTheme()
    if m.top.visible
        buildHeader()
        rebuildLines()
    end if
end sub

sub onFocusedChild()
    if m.top.hasFocus() and m.sheet = invalid and m.stops.count() > 0
        paintFocus()
    end if
end sub

' ------------------------------------------------------------ theme + chrome

sub applyTheme()
    td = m.top.themeData
    if td <> invalid and td.count() > 0 then m.theme = td
    m.canvas.color = m.theme.ink
    ' the faces' backdrop: a radial gradient from the
    ' accent at 0.10 (admin 0.12) to the canvas ink.
    aa = "1A"
    if m.mode = "admin" then aa = "1F"
    uiTint(m.wash, thAlpha(m.theme.accent, aa))
    m.modalPanel.color = m.theme.card
end sub

' The fixed header (see the frame divergence note):
' devices — the 28 sp ExtraBold title and the 13 sp
' subtitle; admin — the AdminPanelSettings icon and
' the 24 sp ExtraBold title (its subtitle is the admin
' list's first item, as in Android).
sub buildHeader()
    m.headerGroup.removeChildrenIndex(m.headerGroup.getChildCount(), 0)
    if m.mode = "admin"
        m.headerGroup.appendChild(uiIcon("admin_panel_settings", 156, 47, 44, m.theme.accent_light))
        m.headerGroup.appendChild(uiLabel("Users & Downloads", 220, 40, 1100, 58, 24, "extrabold", m.cWhite, "left"))
        m.rowsClip.translation = [0, 128]
        m.rowsClip.clippingRect = [0, 0, 1920, 952]
        m.viewH = 952
    else
        m.headerGroup.appendChild(uiLabel("Downloads", 156, 40, 900, 68, 28, "extrabold", m.cWhite, "left"))
        m.headerGroup.appendChild(uiParagraph("Your phones and tablets keep the downloads. Send a movie or a season to one from its page, and manage what's on each here.", 156, 116, 1700, 13, 16.5, 2, "regular", m.cMuted))
        m.rowsClip.translation = [0, 204]
        m.rowsClip.clippingRect = [0, 0, 1920, 876]
        m.viewH = 876
    end if
end sub

' The clock pill (TvDetailTopRightHud): top-right, black
' 36%, a 1 dp white-12% ring, 13 sp SemiBold.
sub buildClock()
    m.clockLabel = uiLabel("", 0, 0, 10, 34, 13, "semibold", "0xFFFFFFFF", "center")
    w = uiTextWidth("12:00 AM", 13, "semibold") + 48
    g = uiGroup(1920 - 48 - w, 32)
    g.appendChild(uiRound(0, 0, w, 44, 22, "0x0000005C"))
    g.appendChild(uiRing(0, 0, w, 44, 22, 2, "0xFFFFFF1F"))
    m.clockLabel.translation = [0, 5]
    m.clockLabel.width = w
    g.appendChild(m.clockLabel)
    m.clockGroup.appendChild(g)
end sub

sub updateClock()
    dt = CreateObject("roDateTime")
    dt.ToLocalTime()
    h = dt.GetHours()
    ap = "AM"
    if h >= 12 then ap = "PM"
    h12 = h mod 12
    if h12 = 0 then h12 = 12
    mins = dt.GetMinutes()
    ms = iplIntStr(mins)
    if mins < 10 then ms = "0" + ms
    if m.clockLabel <> invalid then m.clockLabel.text = iplIntStr(h12) + ":" + ms + " " + ap
end sub

sub onClockTimer()
    updateClock()
end sub

' ------------------------------------------------------------ task plumbing

sub startDownloads()
    m.visitGen = m.visitGen + 1
    m.visitBase = m.visitGen * 1000000
    record = vaultLoad()
    if record = invalid
        m.top.deviceRevoked = true
        return
    end if
    m.baseUrl = record.last_working_base_url
    while right(m.baseUrl, 1) = "/"
        m.baseUrl = left(m.baseUrl, len(m.baseUrl) - 1)
    end while
    m.mode = m.top.mode
    m.sheet = invalid
    m.modalGroup.visible = false
    m.notes = {}
    m.folded = dpDownloadsFolded()
    applyTheme()
    buildHeader()
    if m.mode = "admin"
        m.adminTab = "users"
        m.adminProfileFilter = 0
        m.adminStatus = ""
        m.loading = true
        fireApi("admin", "get", adminPath(), "")
    else
        m.loading = true
        fireApi("devices", "get", "/api/player/offline/devices", "")
    end if
    m.loadingGroup.visible = m.loading
    m.rowsClip.visible = not m.loading
    rebuildLines()
end sub

function adminPath() as string
    p = "/api/player/admin/users"
    q = []
    if m.adminProfileFilter > 0 then q.Push("profile_id=" + iplIntStr(m.adminProfileFilter))
    if m.adminStatus <> "" then q.Push("status=" + m.adminStatus)
    if q.count() > 0 then p = p + "?" + vxJoin(q, "&")
    return p
end function

sub fireApi(tag as string, op as string, path as string, body as string)
    for each t in m.tasks
        if t.tag = tag
            t.epoch = -1
            t.control = "stop"
        end if
    end for
    task = CreateObject("roSGNode", "ApiTask")
    if task = invalid then return
    epoch = m.visitBase + m.tasks.count() + 1
    task.epoch = epoch
    task.tag = tag
    task.operation = op
    task.path = path
    task.body = body
    task.observeField("outcome", "onTaskState")
    m.tasks.Push(task)
    task.control = "RUN"
end sub

sub onTaskState(event as object)
    task = event.getRoSGNode()
    if task.outcome = "" then return
    settleTask(task)
end sub

sub settleTask(task as object)
    if task.epoch < m.visitBase or task.epoch = -1 then return
    tag = task.tag
    if tag = "devices"
        settleDevices(task)
    else if tag = "admin"
        settleAdmin(task)
    else if tag = "adminperm"
        settleAdminPerm(task)
    else if tag = "plan"
        settlePlan(task)
    else if tag = "rulesave"
        settleRuleSave(task)
    else if tag = "ruledelete"
        settleRuleDelete(task)
    else if tag = "sheetwish"
        settleSheetWish(task)
    else if left(tag, 4) = "wish"
        settleWish(task)
    end if
end sub

sub settleDevices(task as object)
    m.loading = false
    m.loadingGroup.visible = false
    m.rowsClip.visible = true
    if task.outcome = "unauthorized"
        m.top.deviceRevoked = true
        return
    end if
    if task.outcome = "success"
        m.devices = dlParseDevices(task.data)
        m.devicesLoaded = true
        m.devicesError = ""
    else
        ' TvDeviceDownloads: the error only replaces the
        ' list when nothing has loaded yet — a failed
        ' refetch keeps the list on screen. The words are
        ' the server's, verbatim.
        m.devicesError = taskErrorText(task)
    end if
    rebuildLines()
end sub

' The words for a failed call: the server's message for
' an HTTP failure; a transport failure is Android's
' caught-exception "Network error".
function taskErrorText(task as object) as string
    if task.outcome = "unreachable" then return "Network error"
    return dlServerMessage(task.httpCode, task.data, task.response)
end function

sub settleWish(task as object)
    if task.outcome = "unauthorized"
        m.top.deviceRevoked = true
        return
    end if
    devId = m.pendingNoteDevice
    if task.outcome = "success"
        if devId <> "" then m.notes[devId] = dlWishDoneNote(deviceNameFor(devId))
    else
        if devId <> "" then m.notes[devId] = "Didn't change: " + taskErrorText(task)
    end if
    ' wishRemove calls onChanged() on BOTH paths — the
    ' device list refetches either way.
    fireApi("devices", "get", "/api/player/offline/devices", "")
    rebuildLines()
end sub

' A device's display name for notes and labels: the
' server name, or "the phone" when it has none.
function deviceNameFor(deviceId as string) as string
    for each d in m.devices
        if d.deviceId = deviceId
            if d.deviceName <> "" then return d.deviceName
            return "the phone"
        end if
    end for
    return "the phone"
end function

function deviceFor(deviceId as string) as object
    for each d in m.devices
        if d.deviceId = deviceId then return d
    end for
    return invalid
end function

sub settleAdmin(task as object)
    m.loading = false
    m.loadingGroup.visible = false
    m.rowsClip.visible = true
    if task.outcome = "unauthorized"
        m.top.deviceRevoked = true
        return
    end if
    if task.outcome = "success"
        m.adminOverview = dlParseAdminOverview(task.data)
        m.adminError = ""
    else
        ' Same rule as the device list: the error shows
        ' only when no overview has loaded; a failed
        ' refetch keeps the loaded overview.
        m.adminError = taskErrorText(task)
    end if
    rebuildLines()
end sub

sub settleAdminPerm(task as object)
    if task.outcome = "unauthorized"
        m.top.deviceRevoked = true
        return
    end if
    ' The perm toggle is fire-and-forget (the switch's
    ' launch calls the PUT, then bumps the refresh tick
    ' unconditionally): no busy gate, no error surface —
    ' the refetch shows whatever the server now says.
    fireApi("admin", "get", adminPath(), "")
    rebuildLines()
end sub

' ------------------------------------------------------------ line engine
' Lines stack from y = 0 in rowsGroup; each stop is a
' focusable rect on a line. A stop carries an fx record
' describing its Android focus treatment, applied by
' paintFocus / applySheetFocus:
'   dpadFocusable (Android's Modifier.dpadFocusable):
'     an AccentLight 0.14 wash + a white 0.88 rim light
'     over the control (wash/rim nodes, toggled).
'   tvFocusFill (TvCinemaPillTab, SheetButton): the
'     fill turns white and the content ink while
'     focused (bg/ring nodes recolored, labels inked).

function dsLH(sp as float) as integer
    return int(sp * 2 * 1.2 + 0.5)
end function

function dsCurY() as integer
    if m.lines.count() = 0 then return 0
    last = m.lines[m.lines.count() - 1]
    return last.y + last.h
end function

sub dsLine(h as integer)
    m.lines.Push({ y: dsCurY(), h: h, stops: [] })
end sub

function dsLineY() as integer
    return m.lines[m.lines.count() - 1].y
end function

' a label on the current line (uiLabel: Roboto at the
' Android sp size); returns the node.
function dsLbl(text as string, x as integer, yOff as integer, w as integer, sp as float, weight as string, color as string, align as string) as object
    lbl = uiLabel(text, x, dsLineY() + yOff, w, dsLH(sp), sp, weight, color, align)
    m.rowsGroup.appendChild(lbl)
    return lbl
end function

function dsRound(x as integer, yOff as integer, w as integer, h as integer, radius as integer, color as string) as object
    n = uiRound(x, dsLineY() + yOff, w, h, radius, color)
    m.rowsGroup.appendChild(n)
    return n
end function

function dsRing(x as integer, yOff as integer, w as integer, h as integer, radius as integer, t as integer, color as string) as object
    n = uiRing(x, dsLineY() + yOff, w, h, radius, t, color)
    m.rowsGroup.appendChild(n)
    return n
end function

function dsIco(name as string, x as integer, yOff as integer, size as integer, color as string) as object
    n = uiIcon(name, x, dsLineY() + yOff, size, color)
    m.rowsGroup.appendChild(n)
    return n
end function

' artwork with Android's corner radius (uiArt's
' MaskGroup path), the server path resolved first.
sub dsPic(url as string, x as integer, yOff as integer, w as integer, h as integer, radius as integer)
    art = uiArt(hmResolveArtwork(m.baseUrl, url), x, dsLineY() + yOff, w, h, radius, m.cRaise2)
    m.rowsGroup.appendChild(art.group)
end sub

' "WAITING FOR …" with Android's letterSpacing: hair
' spaces between the letters (the sidebar's idiom).
function dsTracked(text as string) as string
    out = ""
    for i = 1 to len(text)
        if i > 1 then out = out + chr(8202)
        out = out + mid(text, i, 1)
    end for
    return out
end function

' shelfColor (OfflineDownloadsScreen.kt): the kind
' dot's colour, per shelf.
function dsShelfColor(shelf as string) as string
    if shelf = "TV" then return "0x7C9CFFFF"
    if shelf = "Movies" then return "0x2FD59AFF"
    if shelf = "Music" then return "0xF472B6FF"
    if shelf = "Books" then return "0xFFB547FF"
    if shelf = "Podcasts" then return "0xA78BFAFF"
    if shelf = "YouTube" then return "0xF87171FF"
    return "0xFFB46BFF"
end function

sub dsSetColor(node as object, color as string)
    if node = invalid then return
    if node.subtype() = "Poster"
        uiTint(node, color)
    else
        node.color = color
    end if
end sub

' ------------------------------------------------------------ focus effects

' give a stop the dpadFocusable treatment: Android's
' three layers in order — AccentLight @0.14 wash, white
' @0.10 over it, then the rim (drawn now, lit by paintFocus).
sub fxWash(stp as object, parent as object, x as integer, y as integer, w as integer, h as integer, radius as integer)
    wash = uiRound(x, y, w, h, radius, thAlpha(m.theme.accent_light, "24"))
    wash.visible = false
    parent.appendChild(wash)
    wash2 = uiRound(x, y, w, h, radius, "0xFFFFFF1A")
    wash2.visible = false
    parent.appendChild(wash2)
    rim = uiRing(x, y, w, h, radius, 3, "0xFFFFFFE0")
    rim.visible = false
    parent.appendChild(rim)
    stp.fx = { wash: wash, wash2: wash2, rim: rim, bg: invalid, bgRest: "", ring: invalid, ringRest: "", labels: [], icons: [] }
end sub

' give a stop the tvFocusFill treatment: its bg (and
' ring, when it has one) turn white on focus.
sub fxFill(stp as object, bg as object, bgRest as string, ring as object, ringRest as string)
    stp.fx = { wash: invalid, wash2: invalid, rim: invalid, bg: bg, bgRest: bgRest, ring: ring, ringRest: ringRest, labels: [], icons: [] }
end sub

' register a label/icon whose rest colour is `rest`;
' tvFocusFill draws it in the theme ink while focused.
sub fxLabel(stp as object, node as object, rest as string)
    if stp.fx = invalid then return
    stp.fx.labels.Push({ n: node, rest: rest })
end sub

sub fxIcon(stp as object, node as object, rest as string)
    if stp.fx = invalid then return
    stp.fx.icons.Push({ n: node, rest: rest })
end sub

sub fxApply(stp as object)
    fx = stp.fx
    if fx = invalid then return
    if fx.wash <> invalid then fx.wash.visible = true
    if fx.wash2 <> invalid then fx.wash2.visible = true
    if fx.rim <> invalid then fx.rim.visible = true
    if fx.bg <> invalid then dsSetColor(fx.bg, "0xFFFFFFFF")
    if fx.ring <> invalid then dsSetColor(fx.ring, "0xFFFFFFFF")
    for each L in fx.labels
        L.n.color = m.theme.ink
    end for
    for each I in fx.icons
        dsSetColor(I.n, m.theme.ink)
    end for
end sub

sub fxClear(stp as object)
    fx = stp.fx
    if fx = invalid then return
    if fx.wash <> invalid then fx.wash.visible = false
    if fx.wash2 <> invalid then fx.wash2.visible = false
    if fx.rim <> invalid then fx.rim.visible = false
    if fx.bg <> invalid then dsSetColor(fx.bg, fx.bgRest)
    if fx.ring <> invalid then dsSetColor(fx.ring, fx.ringRest)
    for each L in fx.labels
        L.n.color = L.rest
    end for
    for each I in fx.icons
        dsSetColor(I.n, I.rest)
    end for
end sub

' ------------------------------------------------------------ stops

function dsStop(x as integer, yOff as integer, w as integer, h as integer, action as string, data as dynamic) as object
    line = m.lines[m.lines.count() - 1]
    stp = { x: x, y: line.y + yOff, w: w, h: h, action: action, data: data, lineIdx: m.lines.count() - 1, fx: invalid }
    line.stops.Push(stp)
    m.stops.Push(stp)
    return stp
end function

' dsWash: the dpadFocusable focus for a main-list stop.
sub dsWash(stp as object, x as integer, yOff as integer, w as integer, h as integer, radius as integer)
    fxWash(stp, m.rowsGroup, x, dsLineY() + yOff, w, h, radius)
end sub

sub rebuildLines()
    m.rowsGroup.removeChildrenIndex(m.rowsGroup.getChildCount(), 0)
    m.lines = []
    m.stops = []
    m.focusStop = invalid
    if m.loading
        ' the loading group carries the state
    else if m.mode = "admin"
        ' AdminUsersScreen: BOTH tabs live in the admin
        ' builder — the tab pills stay on screen and "My
        ' Downloads" renders the device manager inside it.
        buildAdminLines()
    else
        buildDevicesLines()
    end if
    if m.focusIdx >= m.stops.count() then m.focusIdx = m.stops.count() - 1
    if m.focusIdx < 0 then m.focusIdx = 0
    applyFocus()
end sub

sub applyFocus()
    if m.focusStop <> invalid
        fxClear(m.focusStop)
        m.focusStop = invalid
    end if
    if m.stops.count() = 0
        m.rowsGroup.translation = [0, 0]
        return
    end if
    stp = m.stops[m.focusIdx]
    viewH = m.viewH
    top = -m.rowsGroup.translation[1]
    if stp.y < top + 40
        top = stp.y - 40
    else if stp.y + stp.h > top + viewH - 40
        top = stp.y + stp.h - viewH + 40
    end if
    if top < 0 then top = 0
    m.rowsGroup.translation = [0, -top]
    paintFocus()
end sub

sub paintFocus()
    if m.focusStop <> invalid
        fxClear(m.focusStop)
        m.focusStop = invalid
    end if
    if m.stops.count() = 0 then return
    stp = m.stops[m.focusIdx]
    fxApply(stp)
    m.focusStop = stp
end sub

' ------------------------------------------------------------ shared pieces

function dsNowSec() as longinteger
    dt = CreateObject("roDateTime")
    return dt.AsSeconds() * 1&
end function

' A Material switch (SheetToggle's colours): the
' accent track with the on-accent thumb when on; the
' Raise2 track, Line2 border and Muted thumb when off.
' 52 x 32 dp.
sub dsSwitch(x as integer, yOff as integer, on as boolean)
    if on
        dsRound(x, yOff, 104, 64, 32, m.theme.accent)
        dsRound(x + 48, yOff + 8, 48, 48, 24, m.theme.on_accent)
    else
        dsRound(x, yOff, 104, 64, 32, m.cRaise2)
        dsRing(x, yOff, 104, 64, 32, 2, m.cLine2)
        dsRound(x + 16, yOff + 16, 32, 32, 16, m.cMuted)
    end if
end sub

' A PillButton (OfflineDownloadsScreen.kt): a pill
' outline in Line2, a 12 sp SemiBold white label, the
' dpadFocusable focus on the pill itself. Drawn at x
' on the current line; returns the stop (its w is the
' pill's measured width, for laying out a row of them).
function dsPillAt(label as string, x as integer, yOff as integer, action as string, data as dynamic) as object
    pw = uiTextWidth(label, 12, "semibold") + 44
    dsRing(x, yOff, pw, 48, 24, 2, m.cLine2)
    stp = dsStop(x, yOff, pw, 48, action, data)
    dsWash(stp, x, yOff, pw, 48, 24)
    dsLbl(label, x, yOff + 9, pw, 12, "semibold", m.cWhite, "center")
    return stp
end function

' A PillButton right-aligned to rightX (the Cancel /
' Remove at a row's end).
function dsPill(label as string, rightX as integer, yOff as integer, action as string, data as dynamic) as object
    pw = uiTextWidth(label, 12, "semibold") + 44
    return dsPillAt(label, rightX - pw, yOff, action, data)
end function

' ------------------------------------------------------------ devices builders

sub buildDevicesLines()
    ' TvDeviceDownloads: the error text replaces the list
    ' only when nothing has loaded yet; after that a
    ' failed refetch keeps the list (and no error shows).
    if not m.devicesLoaded and m.devicesError <> ""
        dsLine(48)
        dsLbl(m.devicesError, m.X0, 0, m.CW, 14, "regular", m.cBad, "left")
        return
    end if
    if m.devices.count() = 0
        dsLine(48)
        dsLbl("No phones yet. Open SoulSync on a phone or tablet signed in to this profile.", m.X0, 0, m.CW, 14, "regular", m.cMuted, "left")
        return
    end if
    sort = dpDownloadsSort()
    firstCard = true
    for each device in m.devices
        if not firstCard then dsLine(28)
        firstCard = false
        buildDeviceCard(device, sort)
    end for
    ' the list's 60 dp bottom padding
    dsLine(120)
end sub

' RemoteDeviceCard: a Raise card (r 16 dp, Line border,
' 16 dp padding, 10 dp between its children) holding
' the header, the storage bar, the note, the waiting
' wishes, the kind sections and the footer line. The
' card's background is inserted behind its content
' once the height is known.
sub buildDeviceCard(device as object, sort as string)
    ' header: name (card fallback "Phone") + the one-line
    ' meta; the section/footer name falls back to
    ' "the phone".
    name = device.deviceName
    if name = "" then name = "the phone"
    cardName = device.deviceName
    if cardName = "" then cardName = "Phone"
    childMark = m.rowsGroup.getChildCount()
    yStart = dsCurY()
    dsLine(32)
    dsLine(76)
    dsIco("phone_android", m.CX, 14, 48, m.theme.accent_light)
    dsLbl(cardName, m.CX + 68, 0, m.CW2 - 68, 17, "bold", m.cWhite, "left")
    dsLbl(dlDeviceMeta(device, dsNowSec()), m.CX + 68, 45, m.CW2 - 68, 12.5, "regular", m.cMuted, "left")
    ' storage bar: a 6 dp pill, the accent fill against
    ' the limit, or against used + free with no limit
    dsLine(20)
    dsLine(12)
    dsRound(m.CX, 0, m.CW2, 12, 6, m.cRaise2)
    if device.usedBytes > 0&
        frac = (device.usedBytes * 1.0) / (dlStorageScale(device) * 1.0)
        if frac > 1.0 then frac = 1.0
        if frac < 0.0 then frac = 0.0
        fw = int(m.CW2 * frac)
        if fw > 0 then dsRound(m.CX, 0, fw, 12, 6, m.theme.accent)
    end if
    ' transient note
    note = m.notes[device.deviceId]
    if note <> invalid and note <> ""
        dsLine(20)
        dsLine(30)
        dsLbl(note, m.CX, 0, m.CW2, 12.5, "regular", m.theme.accent_light, "left")
    end if
    ' waiting wishes (adds only)
    waiting = []
    for each w in device.wishes
        if w.action = "add" then waiting.Push(w)
    end for
    if waiting.count() > 0
        dsLine(20)
        dsLine(30)
        dsLbl(dsTracked(ucase("Waiting for " + name)), m.CX, 0, m.CW2, 12, "bold", m.cMuted, "left")
        for each w in waiting
            dsLine(20)
            dsLine(80)
            dsPic(w.artwork, m.CX, 0, 80, 80, 16)
            wTitle = w.title
            if wTitle = "" then wTitle = w.id
            dsLbl(wTitle, m.CX + 100, 6, 1100, 14, "semibold", m.cWhite, "left")
            wParts = []
            if w.subtitle <> "" then wParts.Push(w.subtitle)
            wParts.Push(dlQualityTag(w.quality))
            wParts.Push("next time it's online")
            dsLbl(vxJoin(wParts, " · "), m.CX + 100, 44, 1100, 12, "regular", m.cMuted, "left")
            dsPill("Cancel", m.CX + m.CW2, 16, "wishcancel", { device: device, wish: w })
        end for
    end if
    if device.items.count() = 0 and waiting.count() = 0
        dsLine(20)
        dsLine(32)
        dsLbl("Nothing on it yet.", m.CX, 0, m.CW2, 13, "regular", m.cMuted, "left")
    end if
    ' grouped items by kind section; the header sub is
    ' "<kind count> · <bytes>" over the whole section
    sections = dlRemoteGroups(device.items, sort)
    for each section in sections
        dsLine(20)
        ' KindHeader: Raise on the card, a Line border,
        ' r 12 dp, its own 6 dp top padding inside
        dsLine(92)
        folded = m.folded[section.shelf] = true
        dsRound(m.CX, 12, m.CW2, 80, 24, m.cRaise)
        dsRing(m.CX, 12, m.CW2, 80, 24, 2, m.cLine)
        kstp = dsStop(m.CX, 12, m.CW2, 80, "fold", { shelf: section.shelf })
        dsWash(kstp, m.CX, 12, m.CW2, 80, 24)
        dsRound(m.CX + 24, 42, 20, 20, 10, dsShelfColor(section.shelf))
        dsLbl(section.label, m.CX + 64, 34, 500, 15, "bold", m.cWhite, "left")
        subLine = dlKindCount(section.shelf, sectionItemCount(section)) + " · " + dlBytes(sectionBytes(section))
        subX = m.CX + 64 + uiTextWidth(section.label, 15, "bold") + 20
        dsLbl(subLine, subX, 37, m.CX + m.CW2 - subX - 84, 12, "regular", m.cMuted, "left")
        chev = "keyboard_arrow_down"
        if folded then chev = "keyboard_arrow_right"
        dsIco(chev, m.CX + m.CW2 - 64, 32, 40, m.cMuted)
        if not folded
            for each g in section.groups
                buildGroupLines(device, g, name)
            end for
        end if
    end for
    dsLine(20)
    dsLine(29)
    dsLbl("Changes reach " + name + " the next time it's online.", m.CX, 0, m.CW2, 12, "regular", m.cMuted, "left")
    dsLine(32)
    ' the card itself, behind everything built above
    totalH = dsCurY() - yStart
    bg = uiRound(m.X0, yStart, m.CW, totalH, 32, m.cRaise)
    m.rowsGroup.insertChild(bg, childMark)
    ring = uiRing(m.X0, yStart, m.CW, totalH, 32, 2, m.cLine)
    m.rowsGroup.insertChild(ring, childMark + 1)
end sub

function sectionItemCount(section as object) as integer
    n = 0
    for each g in section.groups
        n = n + g.items.count()
    end for
    return n
end function

function sectionBytes(section as object) as longinteger
    n = 0&
    for each g in section.groups
        n = n + g.totalBytes
    end for
    return n
end function

' One group inside a kind section: its artwork header
' (40 x 56 dp art, the title with its season suffix,
' "<n> on <name> · <bytes>", the smart rule's DlTag),
' the action pills for a non-single, and the item
' rows (indented 12 dp unless the group is a single).
sub buildGroupLines(device as object, g as object, name as string)
    single = dlGroupIsSingle(g)
    dsLine(12)
    dsLine(112)
    dsPic(g.artwork, m.CX, 0, 80, 112, 16)
    dsLbl(dlGroupDisplayTitle(g), m.CX + 100, 0, 1400, 15, "bold", m.cWhite, "left")
    dsLbl(iplIntStr(g.items.count()) + " on " + name + " · " + dlBytes(g.totalBytes), m.CX + 100, 38, 1400, 12, "regular", m.cMuted, "left")
    rule = dlRuleFor(g.groupType, g.groupId, device.rules)
    if rule <> invalid
        tagText = dlRuleTag(rule)
        tagW = uiTextWidth(tagText, 10.5, "bold") + 28
        dsRound(m.CX + 100, 74, tagW, 29, 12, m.cSmartBg)
        dsLbl(tagText, m.CX + 100, 76, tagW, 10.5, "bold", m.cSmart, "center")
    end if
    if not single
        ' the group's pills ride a FlowRow under the
        ' header (it opens the sheet with the GROUP
        ' target; the sheet works out what is missing).
        dsLine(12)
        dsLine(48)
        px = m.CX
        pstp = dsPillAt("Add the rest", px, 0, "addrest", { device: device, group: g })
        px = px + pstp.w + 12
        if dlGroupHasSmart(g)
            pstp = dsPillAt("Smart settings", px, 0, "smart", { device: device, group: g })
            px = px + pstp.w + 12
        end if
        dsPillAt("Remove all", px, 0, "removeall", { device: device, group: g })
    end if
    indent = 0
    if not single then indent = 24
    for each item in g.items
        dsLine(12)
        dsLine(68)
        iTitle = item.title
        if iTitle = "" then iTitle = item.itemId
        iColor = m.cWhite
        if item.watched then iColor = m.cMuted
        dsLbl(iTitle, m.CX + indent, 4, 1150, 13.5, "regular", iColor, "left")
        subParts = [dlQualityTag(item.quality)]
        if item.sizeBytes > 0& then subParts.Push(dlBytes(item.sizeBytes))
        subParts.Push(dlItemStateWord(item))
        mColor = m.cMuted
        if item.state = "downloaded" and not item.watched then mColor = m.cDone
        dsLbl(vxJoin(subParts, " · "), m.CX + indent, 38, 1150, 12, "regular", mColor, "left")
        dsPill(dlItemActionLabel(item), m.CX + m.CW2, 10, "itemremove", { device: device, item: item })
    end for
end sub

' ------------------------------------------------------------ admin builders

sub buildAdminLines()
    ' the header tabs (TvCinemaPillTab): white is focus;
    ' the tab you're on rests in the accent at 0.30 with
    ' an accent border, the other in black at 0.34 with
    ' a white 0.14 border. Min width 120 dp.
    dsLine(56)
    tx = m.AX
    tabs = [
        { label: "Users & Devices", data: "users" },
        { label: "My Downloads", data: "mine" }
    ]
    for each t in tabs
        sel = (m.adminTab = t.data)
        tw = uiTextWidth(t.label, 12.5, "bold") + 56
        if tw < 240 then tw = 240
        bgC = "0x00000057"
        ringC = "0xFFFFFF24"
        if sel
            bgC = thAlpha(m.theme.accent, "4D")
            ringC = m.theme.accent
        end if
        tbg = dsRound(tx, 0, tw, 56, 28, bgC)
        tring = dsRing(tx, 0, tw, 56, 28, 2, ringC)
        tstp = dsStop(tx, 0, tw, 56, "tab", t.data)
        fxFill(tstp, tbg, bgC, tring, ringC)
        tlbl = dsLbl(t.label, tx, 13, tw, 12.5, "bold", m.cWhite, "center")
        fxLabel(tstp, tlbl, m.cWhite)
        tx = tx + tw + 20
    end for
    if m.adminTab = "mine"
        dsLine(28)
        buildDevicesLines()
        return
    end if
    if m.adminOverview = invalid
        ' A refused first load shows the server's words
        ' and nothing else; once an overview exists, a
        ' failed refetch keeps it on screen.
        if m.adminError <> ""
            dsLine(28)
            dsLine(40)
            dsLbl(m.adminError, m.AX, 0, m.AW, 14, "regular", m.cBad, "left")
        end if
        return
    end if
    ov = m.adminOverview
    if not ov.present then return
    ' the subtitle line (the list's first item, at the
    ' face's own inset — the items below carry the
    ' extra 16 dp)
    dsLine(28)
    dsLine(30)
    dsLbl("Manage household download permissions and monitor offline storage across paired devices.", m.X0, 0, m.CW, 12.5, "regular", m.theme.text_secondary, "left")
    ' summary stat cards: white at 0.045 with a Line
    ' border, r 14 dp, 126 dp wide — the label OVER the
    ' value (11 sp secondary, 20 sp ExtraBold).
    dsLine(28)
    dsLine(130)
    stats = [
        { v: iplIntStr(ov.users.count()), l: "Users" },
        { v: iplIntStr(ov.totalActive), l: "On devices" },
        { v: dlAdminBytes(ov.totalBytes), l: "Storage" },
        { v: iplIntStr(ov.totalRemoved), l: "Removed" }
    ]
    sx = m.AX
    for each s in stats
        dsRound(sx, 0, 252, 130, 28, "0xFFFFFF0B")
        dsRing(sx, 0, 252, 130, 28, 2, m.theme.line)
        dsLbl(s.l, sx + 24, 24, 204, 11, "regular", m.theme.text_secondary, "left")
        dsLbl(s.v, sx + 24, 58, 204, 20, "extrabold", m.cWhite, "left")
        sx = sx + 272
    end for
    ' profiles
    dsLine(28)
    dsLine(40)
    dsLbl("Profiles", m.AX, 2, 600, 16, "bold", m.cWhite, "left")
    for each u in ov.users
        dsLine(28)
        dsLine(124)
        sel = (m.adminProfileFilter = u.id)
        bgC = "0xFFFFFF0A"
        ringC = m.theme.line
        if sel
            bgC = thAlpha(m.theme.accent, "24")
            ringC = m.theme.accent
        end if
        dsRound(m.AX, 0, m.AW, 124, 28, bgC)
        dsRing(m.AX, 0, m.AW, 124, 28, 2, ringC)
        ustp = dsStop(m.AX, 0, 1450, 124, "userfilter", u)
        dsWash(ustp, m.AX, 0, 1450, 124, 28)
        ' the initial avatar: a 38 dp accent disc
        dsRound(m.AX + 24, 24, 76, 76, 38, thAlpha(m.theme.accent, "4D"))
        initial = ""
        if u.name <> "" then initial = ucase(left(u.name, 1))
        dsLbl(initial, m.AX + 24, 44, 76, 15, "extrabold", m.cWhite, "center")
        nx = m.AX + 124
        dsLbl(u.name, nx, 26, 700, 14.5, "bold", m.cWhite, "left")
        if u.isAdmin
            ' "ADMIN" rides as its own pill beside the
            ' name, not as a name suffix.
            chipX = nx + uiTextWidth(u.name, 14.5, "bold") + 12
            chipW = uiTextWidth("ADMIN", 9, "extrabold") + 24
            dsRound(chipX, 29, chipW, 29, 14, thAlpha(m.theme.accent, "3D"))
            dsLbl("ADMIN", chipX, 32, chipW, 9, "extrabold", m.theme.accent_light, "center")
        end if
        dsLbl(dlAdminUserMeta(u), nx, 65, 900, 11.5, "regular", m.theme.text_secondary, "left")
        if not u.isAdmin
            ' a real switch, not words: the row's second
            ' stop, at the row's right edge.
            swX = m.AX + m.AW - 24 - 104
            dsSwitch(swX, 30, u.allowDownloads)
            sstp = dsStop(swX - 8, 22, 120, 80, "userperm", u)
            dsWash(sstp, swX - 8, 22, 120, 80, 24)
        end if
    end for
    ' download activity + its filter pills
    dsLine(28)
    dsLine(40)
    dsLbl("Download Activity", m.AX, 2, 500, 16, "bold", m.cWhite, "left")
    pills = [
        { label: "All", data: "" },
        { label: "On device", data: "downloaded" },
        { label: "Removed", data: "removed" }
    ]
    widths = []
    totalW = 0
    for each p in pills
        w = uiTextWidth(p.label, 11, "bold") + 40
        widths.Push(w)
        totalW = totalW + w
    end for
    totalW = totalW + 12 * (pills.count() - 1)
    px = m.AX + m.AW - totalW
    for i = 0 to pills.count() - 1
        p = pills[i]
        on = (m.adminStatus = p.data)
        bgC = "0xFFFFFF0F"
        tc = m.theme.text_soft
        if on
            bgC = thAlpha(m.theme.accent, "47")
            tc = m.cWhite
        end if
        dsRound(px, 3, widths[i], 34, 17, bgC)
        pstp = dsStop(px, 3, widths[i], 34, "astatus", p.data)
        dsWash(pstp, px, 3, widths[i], 34, 17)
        dsLbl(p.label, px, 7, widths[i], 11, "bold", tc, "center")
        px = px + widths[i] + 12
    end for
    for each d in ov.downloads
        dsLine(28)
        dsLine(112)
        dsRound(m.AX, 0, m.AW, 112, 24, "0xFFFFFF09")
        dsRing(m.AX, 0, m.AW, 112, 24, 2, m.theme.line)
        dsLbl(dlAdminDownloadTitle(d), m.AX + 24, 24, 1150, 13.5, "bold", m.cWhite, "left")
        dsLbl(dlAdminDownloadMeta(d), m.AX + 24, 60, 1150, 11.5, "regular", m.theme.text_secondary, "left")
        chip = "On device"
        chipFg = m.cDone
        chipBg = "0x10B9812E"
        if d.status = "removed"
            chip = "Removed"
            chipFg = m.cBad
            chipBg = "0xF43F5E2E"
        end if
        chipW = uiTextWidth(chip, 10.5, "bold") + 32
        chipX = m.AX + m.AW - 24 - chipW
        dsRound(chipX, 37, chipW, 37, 18, chipBg)
        dsLbl(chip, chipX, 43, chipW, 10.5, "bold", chipFg, "center")
    end for
    ' the list's 110 dp bottom padding
    dsLine(220)
end sub

' ------------------------------------------------------------ actions

sub activateStop(stp as object)
    a = stp.action
    if a = "fold"
        shelf = stp.data.shelf
        if m.folded[shelf] = true
            m.folded.Delete(shelf)
        else
            m.folded[shelf] = true
        end if
        dpSetDownloadsFolded(m.folded)
        rebuildLines()
    else if a = "itemremove"
        item = stp.data.item
        device = stp.data.device
        m.pendingNoteDevice = device.deviceId
        fireApi("wish" + iplIntStr(m.visitBase + m.tasks.count() + 1), "post", "/api/player/offline/wishes", dlWishBody(device.deviceId, "remove", item.itemType, item.itemId, item.quality))
    else if a = "wishcancel"
        w = stp.data.wish
        device = stp.data.device
        m.pendingNoteDevice = device.deviceId
        fireApi("wish" + iplIntStr(m.visitBase + m.tasks.count() + 1), "post", "/api/player/offline/wishes", dlWishBody(device.deviceId, "remove", w.type, w.id, w.quality))
    else if a = "addrest"
        ' "Add the rest" opens the sheet with the GROUP
        ' target; the send posts ONE wish for the group
        ' at the chosen quality.
        openSheet(stp.data.group.groupType, stp.data.group.groupId, stp.data.device, stp.data.group.title, stp.data.group.artwork)
    else if a = "removeall"
        ' ONE remove wish for the group target itself.
        device = stp.data.device
        m.pendingNoteDevice = device.deviceId
        g = stp.data.group
        fireApi("wish" + iplIntStr(m.visitBase + m.tasks.count() + 1), "post", "/api/player/offline/wishes", dlWishBody(device.deviceId, "remove", g.groupType, g.groupId, "original"))
    else if a = "smart"
        ' "Smart settings" retargets a season to its
        ' show (id before the ':') BEFORE the plan is
        ' fetched — plan and rule both use the retarget.
        g = stp.data.group
        tType = g.groupType
        tId = g.groupId
        if tType = "season"
            tType = "show"
            tId = dlRuleIdFor("season", g.groupId)
        end if
        openSheet(tType, tId, stp.data.device, g.title, g.artwork)
    else if a = "tab"
        m.adminTab = stp.data
        if m.adminTab = "mine" and not m.devicesLoaded
            m.loading = true
            m.loadingGroup.visible = true
            m.rowsClip.visible = false
            fireApi("devices", "get", "/api/player/offline/devices", "")
        end if
        rebuildLines()
    else if a = "userfilter"
        u = stp.data
        if m.adminProfileFilter = u.id
            m.adminProfileFilter = 0
        else
            m.adminProfileFilter = u.id
        end if
        fireApi("admin", "get", adminPath(), "")
        rebuildLines()
    else if a = "userperm"
        ' Fire-and-forget: the PUT goes out and the
        ' settle refetches unconditionally (no busy gate,
        ' no error surface).
        u = stp.data
        fireApi("adminperm", "put", "/api/player/admin/users/" + iplIntStr(u.id) + "/downloads", dlAdminPermBody(not u.allowDownloads))
    else if a = "astatus"
        m.adminStatus = stp.data
        fireApi("admin", "get", adminPath(), "")
        rebuildLines()
    end if
end sub

' ------------------------------------------------------------ keys

function onKeyEvent(key as string, press as boolean) as boolean
    rkPageKey(key, press)
    if not press then return false
    if m.sheet <> invalid then return sheetKey(key)
    if m.stops.count() = 0 then return false
    if key = "down"
        if m.focusIdx < m.stops.count() - 1
            m.focusIdx = m.focusIdx + 1
            applyFocus()
        end if
        return true
    end if
    if key = "up"
        if m.focusIdx > 0
            m.focusIdx = m.focusIdx - 1
            applyFocus()
        end if
        return true
    end if
    if key = "right" or key = "left"
        cur = m.stops[m.focusIdx]
        dir = 1
        if key = "left" then dir = -1
        nxt = m.focusIdx + dir
        if nxt >= 0 and nxt < m.stops.count() and m.stops[nxt].lineIdx = cur.lineIdx
            m.focusIdx = nxt
            applyFocus()
            return true
        end if
        ' at the row's edge the key bubbles to the scene
        ' (its sidebar shuttle), as in the other screens
        return false
    end if
    if key = "OK"
        activateStop(m.stops[m.focusIdx])
        return true
    end if
    return false
end function

' ------------------------------------------------------------ the Send sheet
' DownloadSheet (send mode) on the right-docked panel:
' the SEND TO device picker, the plan's qualities with
' real sizes, the fit line, the podcast count, and the
' smart downloads block. Send saves/deletes the smart
' rule first (only when it changed), then posts ONE
' add wish for the target at the chosen quality.

sub openSheet(targetType as string, targetId as string, device as object, targetTitle as string, targetArtwork as string)
    m.sheet = {
        targetType: targetType, targetId: targetId,
        targetTitle: targetTitle, targetArtwork: targetArtwork,
        deviceId: device.deviceId,
        plan: invalid, loadError: "",
        quality: "", podcastCount: 5,
        existingRule: invalid,
        keepOn: false, keepNext: 3, deleteWatched: false, follow: false,
        busy: false, done: "", ruleNote: "", pendingWish: false
    }
    m.sheetIdx = 0
    m.modalGroup.visible = true
    firePlan()
    renderSheet()
    ' sheet entrance (AdaptiveTvSheet — the shell's
    ' sheet spec): the scrim is static, the panel fades
    ' in over 200 ms while sliding in from half its
    ' width over 240 ms
    for each g in [m.modalPanel, m.modalClip]
        g.translation = [1440, 0]
        g.opacity = 0.0
        anSlideX(g, 960, 240.0)
        anFade(g, 1.0, 200.0)
    end for
end sub

sub closeSheet()
    m.sheet = invalid
    ' sheet exit: a lone 160 ms fade; the group hides
    ' when the flight lands (anHandleDone "sheetout")
    anFade(m.modalPanel, 0.0, 160.0, "sheetout")
    anFade(m.modalClip, 0.0, 160.0)
    m.sheetFocusStop = invalid
    ' the card's onDismiss is its onChanged: the device
    ' list refetches when the sheet goes away.
    fireApi("devices", "get", "/api/player/offline/devices", "")
    rebuildLines()
end sub

sub firePlan()
    sh = m.sheet
    p = "/api/player/offline/plan?type=" + hmUrlEncode(sh.targetType) + "&id=" + hmUrlEncode(sh.targetId) + "&device=" + hmUrlEncode(sh.deviceId)
    if sh.targetType = "podcast"
        p = p + "&count=" + iplIntStr(sh.podcastCount)
    end if
    fireApi("plan", "get", p, "")
end sub

sub settlePlan(task as object)
    sh = m.sheet
    if sh = invalid then return
    if task.outcome = "unauthorized"
        m.top.deviceRevoked = true
        closeSheet()
        return
    end if
    if task.outcome = "success"
        sh.plan = dlParsePlan(task.data)
        sh.loadError = ""
        seedSheetFromPlan()
    else
        ' the sheet shows the server's message verbatim
        sh.plan = invalid
        sh.loadError = taskErrorText(task)
    end if
    renderSheet()
end sub

' The plan landing seeds the sheet (DownloadSheet's
' remember(existingRule) state + the quality default):
' the existing rule resolved for the SELECTED device,
' the keep/delete/follow toggles from it, and the
' default quality.
sub seedSheetFromPlan()
    sh = m.sheet
    rt = dlRuleTypeFor(sh.targetType)
    ruleId = dlRuleIdFor(sh.targetType, sh.targetId)
    dev = deviceFor(sh.deviceId)
    devRules = invalid
    if dev <> invalid then devRules = dev.rules
    er = dlSheetExistingRule(sh.plan, rt, ruleId, devRules)
    sh.existingRule = er
    sh.keepOn = dlRuleKeep(er) > 0
    if er <> invalid and er.keepNext > 0
        sh.keepNext = er.keepNext
    else if rt = "podcast"
        sh.keepNext = 5
    else
        sh.keepNext = 3
    end if
    sh.deleteWatched = false
    sh.follow = false
    if er <> invalid
        sh.deleteWatched = er.deleteWatched
        sh.follow = er.follow
    end if
    sh.quality = dlDefaultQuality(sh.plan, er, m.sheetQualityMemory)
end sub

' ------------------------------------------------------------ sheet drawing
' Panel-relative coordinates: the panel is 480 dp wide
' docked right; Android's two paddings (the sheet's
' 8 dp + the content's 18 dp) put the content at
' x = 52 with width 856, starting 30 dp down. Sections
' stack with the column's 12 dp spacing.

function shSX() as integer
    return 52
end function

function shSW() as integer
    return 856
end function

function shLbl(text as string, x as integer, y as integer, w as integer, sp as float, weight as string, color as string, align as string) as object
    lbl = uiLabel(text, x, y, w, dsLH(sp), sp, weight, color, align)
    m.modalRows.appendChild(lbl)
    return lbl
end function

sub shPara(text as string, x as integer, y as integer, w as integer, sp as float, lineHeightSp as float, maxLines as integer, weight as string, color as string)
    lbl = uiParagraph(text, x, y, w, sp, lineHeightSp, maxLines, weight, color)
    m.modalRows.appendChild(lbl)
end sub

function shRound(x as integer, y as integer, w as integer, h as integer, radius as integer, color as string) as object
    n = uiRound(x, y, w, h, radius, color)
    m.modalRows.appendChild(n)
    return n
end function

function shRing(x as integer, y as integer, w as integer, h as integer, radius as integer, t as integer, color as string) as object
    n = uiRing(x, y, w, h, radius, t, color)
    m.modalRows.appendChild(n)
    return n
end function

function shIco(name as string, x as integer, y as integer, size as integer, color as string) as object
    n = uiIcon(name, x, y, size, color)
    m.modalRows.appendChild(n)
    return n
end function

sub shPic(url as string, x as integer, y as integer, w as integer, h as integer, radius as integer)
    art = uiArt(hmResolveArtwork(m.baseUrl, url), x, y, w, h, radius, m.cRaise2)
    m.modalRows.appendChild(art.group)
end sub

function shStop(x as integer, y as integer, w as integer, h as integer, action as string, data as dynamic) as object
    stp = { x: x, y: y, w: w, h: h, action: action, data: data, fx: invalid }
    m.sheetStops.Push(stp)
    return stp
end function

sub shWash(stp as object, x as integer, y as integer, w as integer, h as integer, radius as integer)
    fxWash(stp, m.modalRows, x, y, w, h, radius)
end sub

' The Material switch, sheet coordinates (dsSwitch is
' the same drawing on a list line).
sub shSwitch(x as integer, y as integer, on as boolean)
    if on
        shRound(x, y, 104, 64, 32, m.theme.accent)
        shRound(x + 48, y + 8, 48, 48, 24, m.theme.on_accent)
    else
        shRound(x, y, 104, 64, 32, m.cRaise2)
        shRing(x, y, 104, 64, 32, 2, m.cLine2)
        shRound(x + 16, y + 16, 32, 32, 16, m.cMuted)
    end if
end sub

' A SheetButton: 48 dp tall, r 14 dp. Primary rests in
' the accent with on-accent words (Raise2 + Muted when
' disabled); non-primary is transparent with a Line2
' border and white words. Focus is tvFocusFill: white
' with ink words. Returns the y below the button.
function shButton(label as string, primary as boolean, enabled as boolean, y as integer, action as string) as integer
    SX = shSX()
    SW = shSW()
    if primary
        bgC = m.theme.accent
        fgC = m.theme.on_accent
        if not enabled
            bgC = m.cRaise2
            fgC = m.cMuted
        end if
        bg = shRound(SX, y, SW, 96, 28, bgC)
        stp = shStop(SX, y, SW, 96, action, invalid)
        fxFill(stp, bg, bgC, invalid, "")
        lbl = shLbl(label, SX, y + 30, SW, 14.5, "bold", fgC, "center")
        fxLabel(stp, lbl, fgC)
    else
        bg = shRound(SX, y, SW, 96, 28, "0x00000000")
        ring = shRing(SX, y, SW, 96, 28, 2, m.cLine2)
        stp = shStop(SX, y, SW, 96, action, invalid)
        fxFill(stp, bg, "0x00000000", ring, m.cLine2)
        lbl = shLbl(label, SX, y + 30, SW, 14.5, "bold", m.cWhite, "center")
        fxLabel(stp, lbl, m.cWhite)
    end if
    return y + 96
end function

' A FilterChipPill-style count pill (the podcast
' NEWEST EPISODES row, the keep-next row): accent at
' 0.15 with AccentLight words when on, Raise2 with
' Muted words when off. Returns the pill's width.
function shCountPill(x as integer, y as integer, label as string, on as boolean, action as string, data as dynamic) as integer
    pw = uiTextWidth(label, 12, "semibold") + 48
    bgC = m.cRaise2
    tc = m.cMuted
    if on
        bgC = thAlpha(m.theme.accent, "26")
        tc = m.theme.accent_light
    end if
    shRound(x, y, pw, 48, 24, bgC)
    stp = shStop(x, y, pw, 48, action, data)
    shWash(stp, x, y, pw, 48, 24)
    shLbl(label, x, y + 9, pw, 12, "semibold", tc, "center")
    return pw
end function

sub renderSheet()
    sh = m.sheet
    m.modalRows.removeChildrenIndex(m.modalRows.getChildCount(), 0)
    m.sheetStops = []
    m.sheetFocusStop = invalid
    if sh = invalid then return
    SX = shSX()
    SW = shSW()
    RX = SX + SW
    plan = sh.plan
    planOk = false
    if plan <> invalid then planOk = plan.present
    missing = []
    if planOk then missing = dlPlanMissing(plan)
    ' the header's video call: the plan's kind when it
    ' has landed, else the target kind's own set
    video = false
    if planOk
        video = plan.kind = "video"
    else if sh.targetType = "movie" or sh.targetType = "episode" or sh.targetType = "youtube" or sh.targetType = "home" or sh.targetType = "season" or sh.targetType = "show" or sh.targetType = "home_album"
        video = true
    end if
    y = 60
    ' header: the artwork (56 dp square, 46 dp wide for
    ' video, r 10 dp), the heading, and the title line
    ' (the plan's title over the target's, joined with
    ' the subtitle), then the count line.
    artUrl = sh.targetArtwork
    if planOk
        if plan.artwork <> "" then artUrl = plan.artwork
    end if
    artW = 112
    if video then artW = 92
    shPic(artUrl, SX, y, artW, 112, 20)
    tx = SX + artW + 24
    tw = RX - tx
    shLbl(dlSheetHeading(sh.targetType, true), tx, y + 2, tw, 17, "bold", m.cWhite, "left")
    title = sh.targetTitle
    if planOk and plan.title <> "" then title = plan.title
    sub1 = ""
    if planOk then sub1 = plan.subtitle
    if sub1 <> "" then title = title + " · " + sub1
    shLbl(title, tx, y + 45, tw, 12.5, "regular", m.cMuted, "left")
    if planOk
        hdrSub = dlSheetHeaderSub(plan, sh.targetType, missing.count(), video)
        if hdrSub <> "" then shLbl(hdrSub, tx, y + 77, tw, 12, "regular", m.cMuted, "left")
    end if
    y = y + 112 + 24
    if sh.done <> ""
        ' the done banner: the accent at 0.12 with its
        ' 0.35 border, the check, the message; then the
        ' primary Done button.
        shRound(SX, y, SW, 76, 24, thAlpha(m.theme.accent, "1F"))
        shRing(SX, y, SW, 76, 24, 2, thAlpha(m.theme.accent, "59"))
        shIco("check_circle", SX + 24, y + 18, 40, m.theme.accent_light)
        shPara(sh.done, SX + 84, y + 14, SW - 108, 13, 16.5, 2, "regular", m.cWhite)
        y = y + 76 + 24
        shButton("Done", true, true, y, "close")
        applySheetFocus()
        return
    end if
    ' SEND TO: every phone/tablet of the profile (the
    ' devices list is already the platform != "web" set;
    ' this box is never one of them).
    if m.devices.count() > 0
        shLbl(dsTracked("SEND TO"), SX, y, SW, 11, "bold", m.cMuted, "left")
        y = y + 27 + 24
        for each d in m.devices
            on = (d.deviceId = sh.deviceId)
            if on then shRound(SX, y, SW, 100, 24, thAlpha(m.theme.accent, "12"))
            ringC = m.cLine
            if on then ringC = m.theme.accent
            shRing(SX, y, SW, 100, 24, 2, ringC)
            dstp = shStop(SX, y, SW, 100, "device", d.deviceId)
            shWash(dstp, SX, y, SW, 100, 24)
            icoC = m.cMuted
            if on then icoC = m.theme.accent_light
            shIco("phone_android", SX + 20, y + 26, 48, icoC)
            dName = d.deviceName
            if dName = "" then dName = "Phone"
            shLbl(dName, SX + 88, y + 20, 560, 14, "semibold", m.cWhite, "left")
            dMeta = ""
            if d.limitBytes > 0&
                dMeta = dlBytes(d.usedBytes) + " of " + dlBytes(d.limitBytes)
            else
                dMeta = dlBytes(d.usedBytes) + " used"
            end if
            if d.lastSeen <> "" then dMeta = dMeta + " · seen " + dlSeenAgo(d.lastSeen, dsNowSec())
            shLbl(dMeta, SX + 88, y + 56, 700, 12, "regular", m.cMuted, "left")
            y = y + 100 + 24
        end for
    end if
    if sh.plan = invalid
        if sh.loadError <> ""
            shLbl(sh.loadError, SX, y, SW, 13, "regular", m.cBad, "left")
        else
            shLbl("Loading…", SX, y, SW, 13, "regular", m.cMuted, "left")
        end if
        y = y + 33 + 24
        shButton("Close", false, true, y, "close")
        applySheetFocus()
        return
    end if
    if not planOk or plan.items.count() = 0
        shPara("Nothing here can be downloaded yet: the server has no file for it.", SX, y, SW, 13, 16.5, 2, "regular", m.cMuted)
        y = y + 66 + 24
        shButton("Close", false, true, y, "close")
        applySheetFocus()
        return
    end if
    ' quality rows: the radio, the server's label (the
    ' quality tag when it has none), its sub line, and
    ' this quality's bytes for the missing set
    for each q in plan.qualities
        on = (q.id = sh.quality)
        if on then shRound(SX, y, SW, 104, 24, thAlpha(m.theme.accent, "12"))
        ringC = m.cLine
        if on then ringC = m.theme.accent
        shRing(SX, y, SW, 104, 24, 2, ringC)
        qstp = shStop(SX, y, SW, 104, "quality", q.id)
        shWash(qstp, SX, y, SW, 104, 24)
        if on
            shRound(SX + 20, y + 34, 36, 36, 18, m.theme.accent)
            shRound(SX + 30, y + 44, 16, 16, 8, m.theme.card)
        else
            shRing(SX + 20, y + 34, 36, 36, 18, 4, m.cLine2)
        end if
        qLabel = q.label
        if qLabel = "" then qLabel = dlQualityTag(q.id)
        shLbl(qLabel, SX + 76, y + 20, 460, 14, "semibold", m.cWhite, "left")
        if q.sub <> "" then shLbl(q.sub, SX + 76, y + 56, 460, 12, "regular", m.cMuted, "left")
        if missing.count() > 0
            qb = dlPlanBytesFor(plan, q.id, missing)
            if qb > 0& then shLbl(dlBytes(qb), RX - 320, y + 36, 300, 12.5, "regular", m.cMuted, "right")
        end if
        y = y + 104 + 24
    end for
    if plan.conversionOff
        shLbl("Only the original is offered: smaller copies are turned off for this profile.", SX, y, SW, 12, "regular", m.cMuted, "left")
        y = y + 29 + 24
    end if
    if sh.targetType = "podcast"
        shLbl(dsTracked("NEWEST EPISODES"), SX, y, SW, 11, "bold", m.cMuted, "left")
        y = y + 27 + 24
        x = SX
        for each n in [1, 3, 5, 10, 25]
            pw = shCountPill(x, y, iplIntStr(n), n = sh.podcastCount, "pcount", n)
            x = x + pw + 12
        end for
        y = y + 48 + 24
    end if
    ' smart downloads block
    rt = dlRuleTypeFor(sh.targetType)
    if rt <> ""
        shLbl(dsTracked("SMART DOWNLOAD"), SX, y, SW, 11, "bold", m.cMuted, "left")
        y = y + 27 + 24
        if rt = "show" or rt = "podcast"
            kLabel = "Keep the next " + iplIntStr(sh.keepNext) + " unwatched ready"
            kHint = "As you watch, the next ones download on their own."
            if rt = "podcast"
                kLabel = "Keep the newest " + iplIntStr(sh.keepNext) + " episodes ready"
                kHint = "New episodes download on their own."
            end if
            kstp = shStop(SX, y, SW, 80, "keeptoggle", invalid)
            shWash(kstp, SX, y, SW, 80, 20)
            shLbl(kLabel, SX + 4, y + 12, 630, 13.5, "regular", m.cWhite, "left")
            shLbl(kHint, SX + 4, y + 46, 630, 11.5, "regular", m.cMuted, "left")
            shSwitch(SX + SW - 108, y + 8, sh.keepOn)
            y = y + 80 + 24
            if sh.keepOn
                x = SX + 4
                for each n in [1, 3, 5]
                    pw = shCountPill(x, y, iplIntStr(n), n = sh.keepNext, "keepn", n)
                    x = x + pw + 12
                end for
                y = y + 48 + 24
            end if
            ' delete-watched stands on its own (it is not
            ' nested under the keep toggle)
            dLabel = "Delete an episode once it's watched"
            if rt = "podcast" then dLabel = "Delete an episode once it's played"
            dstp = shStop(SX, y, SW, 80, "delwatch", invalid)
            shWash(dstp, SX, y, SW, 80, 20)
            shLbl(dLabel, SX + 4, y + 24, 630, 13.5, "regular", m.cWhite, "left")
            shSwitch(SX + SW - 108, y + 8, sh.deleteWatched)
            y = y + 80 + 24
        else if rt = "playlist"
            fstp = shStop(SX, y, SW, 80, "follow", invalid)
            shWash(fstp, SX, y, SW, 80, 20)
            shLbl("Keep in step as the playlist changes", SX + 4, y + 24, 630, 13.5, "regular", m.cWhite, "left")
            shSwitch(SX + SW - 108, y + 8, sh.follow)
            y = y + 80 + 24
        end if
    end if
    if video
        shIco("subtitles", SX, y, 32, m.cMuted)
        shLbl("Subtitles and chapter marks come along", SX + 40, y + 2, 700, 12.5, "regular", m.cMuted, "left")
        y = y + 32 + 24
    end if
    ' the fit line: whenever something is missing and a
    ' quality is picked, for any kind. Muted when it
    ' fits, Warn when it doesn't.
    need = 0&
    if missing.count() > 0 and dlPlanQuality(plan, sh.quality) <> invalid
        need = dlPlanBytesFor(plan, sh.quality, missing)
        inputs = dlFitInputs(plan, deviceFor(sh.deviceId))
        fit = dlFitCheck(need, inputs.used, inputs.limit, inputs.free)
        fitColor = m.cMuted
        if not fit.fits then fitColor = m.cWarn
        shPara(dlFitLine(fit, need, inputs.limit), SX, y, SW, 12.5, 16, 3, "regular", fitColor)
        y = y + 92 + 24
    end if
    ' primary + close
    pLabel = sheetPrimaryLabel(missing.count(), need, video)
    y = shButton(pLabel, true, sheetPrimaryEnabled(missing.count()), y, "send")
    y = y + 24
    shButton("Close", false, true, y, "close")
    applySheetFocus()
end sub

' DownloadSheet's primary button, send side: a
' rule-only save when nothing is missing but the rule
' changed; "Already on the phone" when neither; else
' the send with its count and size.
function sheetPrimaryLabel(missingCount as integer, need as longinteger, video as boolean) as string
    sh = m.sheet
    rt = dlRuleTypeFor(sh.targetType)
    wanted = dlRuleWanted(rt, sh.keepOn, sh.deleteWatched, sh.follow)
    changed = dlRuleChanged(sh.existingRule, rt, wanted, sh.quality, sh.keepOn, sh.keepNext, sh.deleteWatched, sh.follow)
    if missingCount = 0 and changed
        if wanted then return "Save smart downloads"
        return "Turn off smart downloads"
    end if
    if missingCount = 0 then return "Already on the phone"
    out = "Send it"
    if missingCount > 1
        out = "Send " + iplIntStr(missingCount) + " " + dlGroupNoun(sh.targetType, missingCount, video)
    end if
    if need > 0& then out = out + " · " + dlBytes(need)
    return out
end function

function sheetPrimaryEnabled(missingCount as integer) as boolean
    sh = m.sheet
    if sh.busy then return false
    if missingCount > 0 then return true
    rt = dlRuleTypeFor(sh.targetType)
    wanted = dlRuleWanted(rt, sh.keepOn, sh.deleteWatched, sh.follow)
    return dlRuleChanged(sh.existingRule, rt, wanted, sh.quality, sh.keepOn, sh.keepNext, sh.deleteWatched, sh.follow)
end function

sub applySheetFocus()
    if m.sheetFocusStop <> invalid
        fxClear(m.sheetFocusStop)
        m.sheetFocusStop = invalid
    end if
    if m.sheetStops.count() = 0
        m.modalRows.translation = [0, 0]
        return
    end if
    if m.sheetIdx >= m.sheetStops.count() then m.sheetIdx = m.sheetStops.count() - 1
    if m.sheetIdx < 0 then m.sheetIdx = 0
    stp = m.sheetStops[m.sheetIdx]
    viewH = 1080
    top = -m.modalRows.translation[1]
    if stp.y < top + 40
        top = stp.y - 40
    else if stp.y + stp.h > top + viewH - 40
        top = stp.y + stp.h - viewH + 40
    end if
    if top < 0 then top = 0
    m.modalRows.translation = [0, -top]
    fxApply(stp)
    m.sheetFocusStop = stp
end sub

function sheetKey(key as string) as boolean
    if key = "back"
        closeSheet()
        return true
    end if
    if m.sheetStops.count() = 0 then return true
    if key = "down"
        if m.sheetIdx < m.sheetStops.count() - 1
            m.sheetIdx = m.sheetIdx + 1
            applySheetFocus()
        end if
        return true
    end if
    if key = "up"
        if m.sheetIdx > 0
            m.sheetIdx = m.sheetIdx - 1
            applySheetFocus()
        end if
        return true
    end if
    if key = "right" or key = "left"
        cur = m.sheetStops[m.sheetIdx]
        dir = 1
        if key = "left" then dir = -1
        nxt = m.sheetIdx + dir
        if nxt >= 0 and nxt < m.sheetStops.count() and m.sheetStops[nxt].y = cur.y
            m.sheetIdx = nxt
            applySheetFocus()
        end if
        return true
    end if
    if key = "OK"
        activateSheetStop(m.sheetStops[m.sheetIdx])
        return true
    end if
    return true
end function

sub activateSheetStop(stp as object)
    sh = m.sheet
    if sh = invalid then return
    a = stp.action
    if a = "close"
        closeSheet()
    else if a = "device"
        if stp.data <> sh.deviceId
            sh.deviceId = stp.data
            sh.plan = invalid
            sh.loadError = ""
            firePlan()
        end if
        renderSheet()
    else if a = "quality"
        sh.quality = stp.data
        m.sheetQualityMemory = stp.data
        renderSheet()
    else if a = "pcount"
        sh.podcastCount = stp.data
        sh.plan = invalid
        firePlan()
        renderSheet()
    else if a = "keeptoggle"
        sh.keepOn = not sh.keepOn
        renderSheet()
    else if a = "keepn"
        sh.keepNext = stp.data
        renderSheet()
    else if a = "delwatch"
        sh.deleteWatched = not sh.deleteWatched
        renderSheet()
    else if a = "follow"
        sh.follow = not sh.follow
        renderSheet()
    else if a = "send"
        sheetSend()
    end if
end sub

' The primary action (DownloadSheet's SheetButton):
' save/delete the rule first when it changed, then the
' wish when anything is missing; the done message joins
' the send sentence and the rule note.
sub sheetSend()
    sh = m.sheet
    if sh.busy or sh.plan = invalid then return
    missing = dlPlanMissing(sh.plan)
    rt = dlRuleTypeFor(sh.targetType)
    wanted = dlRuleWanted(rt, sh.keepOn, sh.deleteWatched, sh.follow)
    changed = dlRuleChanged(sh.existingRule, rt, wanted, sh.quality, sh.keepOn, sh.keepNext, sh.deleteWatched, sh.follow)
    if missing.count() = 0 and not changed then return
    sh.busy = true
    sh.ruleNote = ""
    sh.pendingWish = missing.count() > 0
    if changed and not wanted
        rid = ""
        if sh.existingRule <> invalid then rid = sh.existingRule.ruleId
        if rid <> ""
            fireApi("ruledelete", "delete", "/api/player/offline/rules/" + rid, "")
            renderSheet()
            return
        end if
        ' a rule with no id deletes nothing (saveRule
        ' returns no note) — fall through to the wish
    else if changed
        keep = 0
        if (rt = "show" or rt = "podcast") and sh.keepOn then keep = sh.keepNext
        fireApi("rulesave", "post", "/api/player/offline/rules", dlRuleBody(sh.deviceId, rt, dlRuleIdFor(sh.targetType, sh.targetId), sh.quality, keep, sh.deleteWatched, sh.follow))
        renderSheet()
        return
    end if
    if sh.pendingWish
        fireSheetWish()
    else
        finishSheetSend()
    end if
    renderSheet()
end sub

sub settleRuleSave(task as object)
    sh = m.sheet
    if sh = invalid then return
    if task.outcome = "unauthorized"
        m.top.deviceRevoked = true
        closeSheet()
        return
    end if
    ' a failed save surfaces in the done message; the
    ' send still goes ahead
    if task.outcome = "success"
        sh.ruleNote = "Smart downloads on"
    else
        sh.ruleNote = "Smart downloads didn't save: " + taskErrorText(task)
    end if
    proceedSheetSend()
end sub

sub settleRuleDelete(task as object)
    sh = m.sheet
    if sh = invalid then return
    if task.outcome = "unauthorized"
        m.top.deviceRevoked = true
        closeSheet()
        return
    end if
    ' saveRule's delete path answers "Smart downloads
    ' off" whether the delete landed or not
    sh.ruleNote = "Smart downloads off"
    proceedSheetSend()
end sub

sub proceedSheetSend()
    sh = m.sheet
    if sh.pendingWish
        fireSheetWish()
    else
        finishSheetSend()
    end if
    renderSheet()
end sub

sub finishSheetSend()
    sh = m.sheet
    sh.busy = false
    sh.done = sh.ruleNote
end sub

sub fireSheetWish()
    sh = m.sheet
    fireApi("sheetwish", "post", "/api/player/offline/wishes", dlWishBody(sh.deviceId, "add", sh.targetType, sh.targetId, sh.quality))
end sub

sub settleSheetWish(task as object)
    sh = m.sheet
    if sh = invalid then return
    sh.busy = false
    if task.outcome = "unauthorized"
        m.top.deviceRevoked = true
        closeSheet()
        return
    end if
    if task.outcome = "success"
        parts = [dlSheetDoneNote(deviceNameFor(sh.deviceId))]
        if sh.ruleNote <> "" then parts.Push(sh.ruleNote)
        sh.done = vxJoin(parts, " ")
    else
        sh.done = "Didn't send: " + taskErrorText(task)
    end if
    renderSheet()
end sub
