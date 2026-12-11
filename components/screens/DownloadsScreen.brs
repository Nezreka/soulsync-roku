' DownloadsScreen.brs — the Downloads destinations.
'
' TRANSLATION (method rule, Dec 10, 2026): a direct
' translation of the Android sources at Android main
' dece11dcae117ae8aa5eea50adb793068583615a (0.8.4):
'   - app/player OfflineDownloadsScreen.kt: the
'     DownloadsScreen TV branch (TvDeviceDownloads) and
'     RemoteDeviceCard — the remote manager for the
'     profile's phones/tablets.
'   - app/player DownloadSheet.kt: the Send-to-a-phone
'     sheet (send mode), rendered here as a modal.
'   - app/player AdminUsersScreen.kt: the Users &
'     Downloads overview (mode "admin"), whose My
'     Downloads tab is the device manager above.
' The data layer is source/player/downloadlogic.brs; the
' downloads view prefs live in source/player/deviceprefs.brs.
' Study: docs/pages/downloads.md.
'
' DIVERGENCE (marked): the phone face's local downloads
' list is not ported — this box has no local media store,
' and Android's TV face is exactly this remote manager.
' DIVERGENCE (marked): Android draws item artwork
' thumbnails and a real storage progress bar; the port
' draws the storage bar as rectangles but renders rows
' text-first without artwork (the port-wide poster
' divergence, PARITY.md).

sub init()
    m.canvas = m.top.findNode("canvas")
    m.wash = m.top.findNode("wash")
    m.titleLabel = m.top.findNode("titleLabel")
    m.metaLabel = m.top.findNode("metaLabel")
    m.rowsClip = m.top.findNode("rowsClip")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.modalGroup = m.top.findNode("modalGroup")
    m.modalPanel = m.top.findNode("modalPanel")
    m.modalRows = m.top.findNode("modalRows")
    m.theme = thDefaultTheme()
    m.mode = "devices"
    m.baseUrl = ""
    m.visitGen = 0
    m.visitBase = 0
    m.tasks = []
    m.loading = false
    m.focusIdx = 0
    m.focusRect = invalid
    m.lines = []
    m.stops = []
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
    m.sheetFocusRect = invalid
    m.sheetQualityMemory = ""
    m.top.observeField("focusedChild", "onFocusedChild")
end sub

sub onThemeData()
    applyTheme()
    if m.top.visible then rebuildLines()
end sub

sub onFocusedChild()
    if m.top.hasFocus() and m.sheet = invalid and m.stops.count() > 0
        paintFocus()
    end if
end sub

' ------------------------------------------------------------ fonts + theme

function dsFontFor(size as integer, bold as boolean) as string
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

sub applyTheme()
    td = m.top.themeData
    if td <> invalid and td.count() > 0 then m.theme = td
    m.canvas.color = m.theme.bg
    m.wash.color = thAlpha(m.theme.accent, "24")
    m.titleLabel.color = m.theme.text_primary
    m.metaLabel.color = m.theme.text_secondary
    m.modalPanel.color = m.theme.panel_solid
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
    if m.mode = "admin"
        m.titleLabel.text = "Users & Downloads"
        m.metaLabel.text = "Manage household download permissions and monitor offline storage across paired devices."
        m.adminTab = "users"
        m.adminProfileFilter = 0
        m.adminStatus = ""
        m.loading = true
        fireApi("admin", "get", adminPath(), "")
    else
        m.titleLabel.text = "Downloads"
        m.metaLabel.text = "Your phones and tablets keep the downloads. Send a movie or a season to one from its page, and manage what's on each here."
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

function dsLabel(text as string, x as integer, y as integer, w as integer, size as integer, color as string, bold as boolean, align as string) as object
    lbl = CreateObject("roSGNode", "Label")
    lbl.text = text
    lbl.translation = [x, y]
    lbl.width = w
    lbl.font = dsFontFor(size, bold)
    ' the box from the font roku actually draws: shorter than its line,
    ' a label draws nothing
    lbl.height = size + 10
    if lbl.font <> invalid and lbl.font.size > size then lbl.height = lbl.font.size + 10
    lbl.color = color
    lbl.horizAlign = align
    lbl.vertAlign = "center"
    lbl.wrap = true
    lbl.lineSpacing = 2
    return lbl
end function

function dsRect(x as integer, y as integer, w as integer, h as integer, color as string) as object
    r = CreateObject("roSGNode", "Rectangle")
    r.translation = [x, y]
    r.width = w
    r.height = h
    r.color = color
    return r
end function

sub dsLine(h as integer)
    y = 0
    if m.lines.count() > 0
        last = m.lines[m.lines.count() - 1]
        y = last.y + last.h
    end if
    m.lines.Push({ y: y, h: h, stops: [] })
end sub

sub dsText(text as string, x as integer, w as integer, size as integer, color as string, bold as boolean, align as string)
    line = m.lines[m.lines.count() - 1]
    lbl = dsLabel(text, x, line.y + (line.h - (size + 10)) \ 2, w, size, color, bold, align)
    m.rowsGroup.appendChild(lbl)
end sub

sub dsTextAt(text as string, x as integer, w as integer, size as integer, color as string, bold as boolean, align as string, yOff as integer)
    line = m.lines[m.lines.count() - 1]
    lbl = dsLabel(text, x, line.y + yOff, w, size, color, bold, align)
    m.rowsGroup.appendChild(lbl)
end sub

sub dsDrawRect(x as integer, w as integer, h as integer, color as string, yOff as integer)
    line = m.lines[m.lines.count() - 1]
    r = dsRect(x, line.y + yOff, w, h, color)
    m.rowsGroup.appendChild(r)
end sub

sub dsStop(x as integer, w as integer, action as string, data as dynamic, bg as string)
    line = m.lines[m.lines.count() - 1]
    stp = { x: x, y: line.y, w: w, h: line.h, action: action, data: data, bg: bg, lineIdx: m.lines.count() - 1 }
    line.stops.Push(stp)
    m.stops.Push(stp)
    if bg <> ""
        r = dsRect(x, line.y + 3, w, line.h - 6, bg)
        m.rowsGroup.appendChild(r)
        stp.bgNode = r
    end if
end sub

sub rebuildLines()
    m.rowsGroup.removeChildrenIndex(m.rowsGroup.getChildCount(), 0)
    m.lines = []
    m.stops = []
    if m.loading
        ' the loading group carries the state
    else if m.mode = "admin"
        ' AdminUsersScreen: BOTH tabs live in the admin
        ' builder — the tab chips stay on screen and "My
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
    if m.focusRect <> invalid
        if m.focusRect.getParent() <> invalid then m.focusRect.getParent().removeChild(m.focusRect)
        m.focusRect = invalid
    end if
    if m.stops.count() = 0
        m.rowsGroup.translation = [93, 0]
        return
    end if
    stp = m.stops[m.focusIdx]
    viewH = 930
    top = -m.rowsGroup.translation[1]
    if stp.y < top + 40
        top = stp.y - 40
    else if stp.y + stp.h > top + viewH - 40
        top = stp.y + stp.h - viewH + 40
    end if
    if top < 0 then top = 0
    m.rowsGroup.translation = [93, -top]
    paintFocus()
end sub

sub paintFocus()
    if m.focusRect <> invalid
        if m.focusRect.getParent() <> invalid then m.focusRect.getParent().removeChild(m.focusRect)
        m.focusRect = invalid
    end if
    if m.stops.count() = 0 then return
    stp = m.stops[m.focusIdx]
    fr = dsRect(stp.x - 5, stp.y - 2, stp.w + 10, stp.h + 4, thAlpha(m.theme.accent, "3A"))
    m.rowsGroup.appendChild(fr)
    ring = dsRect(stp.x - 5, stp.y - 2, stp.w + 10, 3, m.theme.accent)
    m.rowsGroup.appendChild(ring)
    m.focusRect = fr
end sub

' ------------------------------------------------------------ builders

function dsNowSec() as longinteger
    dt = CreateObject("roDateTime")
    return dt.AsSeconds() * 1&
end function

sub dsSectionLabel(text as string)
    dsLine(38)
    dsText(text, 0, 1428, 17, m.theme.text_secondary, true, "left")
end sub

sub dsChips(entries as object)
    ' entries: [{label, action, data, active}] on one line.
    dsLine(48)
    x = 0
    for each e in entries
        w = 26 + len(e.label) * 11
        if w < 90 then w = 90
        bg = m.theme.panel_solid
        if e.active then bg = thAlpha(m.theme.accent, "55")
        dsStop(x, w, e.action, e.data, bg)
        tc = m.theme.text_primary
        if e.active then tc = m.theme.accent_light
        dsText(e.label, x, w, 16, tc, e.active, "center")
        x = x + w + 12
    end for
end sub

sub buildDevicesLines()
    ' TvDeviceDownloads: the error text replaces the list
    ' only when nothing has loaded yet; after that a
    ' failed refetch keeps the list (and no error shows).
    if not m.devicesLoaded and m.devicesError <> ""
        dsLine(60)
        dsText(m.devicesError, 0, 1428, 20, m.theme.text_primary, false, "left")
        return
    end if
    if m.devices.count() = 0
        dsLine(60)
        dsText("No phones yet. Open SoulSync on a phone or tablet signed in to this profile.", 0, 1428, 20, m.theme.text_secondary, false, "left")
        return
    end if
    sort = dpDownloadsSort()
    for each device in m.devices
        buildDeviceCard(device, sort)
    end for
end sub

sub buildDeviceCard(device as object, sort as string)
    ' header: name (card fallback "Phone") + the one-line
    ' meta; the section/footer name falls back to
    ' "the phone".
    name = device.deviceName
    if name = "" then name = "the phone"
    dsLine(64)
    cardName = device.deviceName
    if cardName = "" then cardName = "Phone"
    dsTextAt(cardName, 0, 1428, 26, m.theme.text_primary, true, "left", 2)
    dsTextAt(dlDeviceMeta(device, dsNowSec()), 0, 1428, 16, m.theme.text_secondary, false, "left", 36)
    ' storage bar: filled against the limit, or against
    ' used + free when there is no limit
    dsLine(20)
    dsDrawRect(0, 1428, 10, m.theme.panel_solid, 4)
    if device.usedBytes > 0&
        frac = (device.usedBytes * 1.0) / (dlStorageScale(device) * 1.0)
        if frac > 1.0 then frac = 1.0
        if frac < 0.0 then frac = 0.0
        dsDrawRect(0, int(1428 * frac), 10, m.theme.accent, 4)
    end if
    ' transient note
    note = m.notes[device.deviceId]
    if note <> invalid and note <> ""
        dsLine(32)
        dsText(note, 0, 1428, 16, m.theme.accent_light, false, "left")
    end if
    ' waiting wishes (adds only)
    waiting = []
    for each w in device.wishes
        if w.action = "add" then waiting.Push(w)
    end for
    if waiting.count() > 0
        dsSectionLabel("Waiting for " + name)
        for each w in waiting
            dsLine(66)
            dsStop(0, 1428, "wishcancel", { device: device, wish: w }, m.theme.panel_solid)
            wTitle = w.title
            if wTitle = "" then wTitle = w.id
            dsTextAt(wTitle, 24, 950, 19, m.theme.text_primary, true, "left", 6)
            wParts = []
            if w.subtitle <> "" then wParts.Push(w.subtitle)
            wParts.Push(dlQualityTag(w.quality))
            wParts.Push("next time it's online")
            dsTextAt(vxJoin(wParts, " · "), 24, 950, 14, m.theme.text_secondary, false, "left", 38)
            dsText("Cancel", 1280, 130, 16, m.theme.accent_light, true, "center")
        end for
    end if
    if device.items.count() = 0 and waiting.count() = 0
        dsLine(36)
        dsText("Nothing on it yet.", 0, 1428, 17, m.theme.text_secondary, false, "left")
    end if
    ' grouped items by kind section; the header sub is
    ' "<kind count> · <bytes>" over the whole section
    sections = dlRemoteGroups(device.items, sort)
    for each section in sections
        dsLine(40)
        folded = m.folded[section.shelf] = true
        dsStop(0, 1428, "fold", { shelf: section.shelf }, "")
        chev = "▾"
        if folded then chev = "▸"
        subLine = dlKindCount(section.shelf, sectionItemCount(section)) + " · " + dlBytes(sectionBytes(section))
        dsText(section.label + "  ·  " + subLine, 0, 1200, 18, m.theme.text_primary, true, "left")
        dsText(chev, 1360, 60, 20, m.theme.text_secondary, true, "center")
        if not folded
            for each g in section.groups
                buildGroupLines(device, g, name)
            end for
        end if
    end for
    dsLine(36)
    dsText("Changes reach " + name + " the next time it's online.", 0, 1428, 15, m.theme.text_secondary, false, "left")
    dsLine(26)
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

sub buildGroupLines(device as object, g as object, name as string)
    dsLine(58)
    dsTextAt(dlGroupDisplayTitle(g), 0, 1100, 19, m.theme.text_primary, true, "left", 2)
    dsTextAt(iplIntStr(g.items.count()) + " on " + name + " · " + dlBytes(g.totalBytes), 0, 1100, 14, m.theme.text_secondary, false, "left", 30)
    rule = dlRuleFor(g.groupType, g.groupId, device.rules)
    if rule <> invalid
        dsLine(30)
        dsText(dlRuleTag(rule), 0, 1100, 14, m.theme.accent_light, true, "left")
    end if
    if not dlGroupIsSingle(g)
        ' "Add the rest" rides on every non-single group
        ' (it opens the sheet with the GROUP target; the
        ' sheet itself works out what is missing).
        entries = []
        entries.Push({ label: "Add the rest", action: "addrest", data: { device: device, group: g }, active: false })
        if dlGroupHasSmart(g)
            entries.Push({ label: "Smart settings", action: "smart", data: { device: device, group: g }, active: false })
        end if
        entries.Push({ label: "Remove all", action: "removeall", data: { device: device, group: g }, active: false })
        dsChips(entries)
    end if
    for each item in g.items
        dsLine(66)
        dsStop(0, 1428, "itemremove", { device: device, item: item }, m.theme.panel_solid)
        iTitle = item.title
        if iTitle = "" then iTitle = item.itemId
        iColor = m.theme.text_primary
        if item.watched then iColor = m.theme.text_secondary
        dsTextAt(iTitle, 24, 950, 19, iColor, true, "left", 6)
        subParts = [dlQualityTag(item.quality)]
        if item.sizeBytes > 0& then subParts.Push(dlBytes(item.sizeBytes))
        subParts.Push(dlItemStateWord(item))
        dsTextAt(vxJoin(subParts, " · "), 24, 950, 14, m.theme.text_secondary, false, "left", 38)
        dsDrawRect(1210, 190, 22, thAlpha(m.theme.accent, "33"), 22)
        dsText(dlItemActionLabel(item), 1210, 190, 16, m.theme.accent_light, true, "center")
    end for
end sub

' ------------------------------------------------------------ admin builders

sub buildAdminLines()
    ' tabs
    dsChips([
        { label: "Users & Devices", action: "tab", data: "users", active: m.adminTab = "users" },
        { label: "My Downloads", action: "tab", data: "mine", active: m.adminTab = "mine" }
    ])
    if m.adminTab = "mine"
        buildDevicesLines()
        return
    end if
    if m.adminOverview = invalid
        ' A refused first load shows the server's words
        ' and nothing else; once an overview exists, a
        ' failed refetch keeps it on screen.
        if m.adminError <> ""
            dsLine(60)
            dsText(m.adminError, 0, 1428, 20, m.theme.text_primary, false, "left")
        end if
        return
    end if
    ov = m.adminOverview
    if not ov.present then return
    ' summary stat boxes
    dsLine(76)
    stats = [
        { v: iplIntStr(ov.users.count()), l: "Users" },
        { v: iplIntStr(ov.totalActive), l: "On devices" },
        { v: dlAdminBytes(ov.totalBytes), l: "Storage" },
        { v: iplIntStr(ov.totalRemoved), l: "Removed" }
    ]
    sx = 0
    for each s in stats
        dsDrawRect(sx, 330, 64, m.theme.panel_solid, 6)
        line = m.lines[m.lines.count() - 1]
        vLbl = dsLabel(s.v, sx + 20, line.y + 8, 380, 24, m.theme.text_primary, true, "left")
        m.rowsGroup.appendChild(vLbl)
        cLbl = dsLabel(s.l, sx + 20, line.y + 42, 380, 14, m.theme.text_secondary, false, "left")
        m.rowsGroup.appendChild(cLbl)
        sx = sx + 366
    end for
    dsSectionLabel("Profiles")
    for each u in ov.users
        dsLine(74)
        dsStop(0, 950, "userfilter", u, m.theme.panel_solid)
        dsDrawRect(20, 48, 48, thAlpha(m.theme.accent, "66"), 13)
        initial = ""
        if u.name <> "" then initial = ucase(left(u.name, 1))
        dsText(initial, 20, 48, 22, m.theme.text_primary, true, "center")
        dsTextAt(u.name, 88, 560, 20, m.theme.text_primary, true, "left", 8)
        if u.isAdmin
            ' "ADMIN" rides as its own chip beside the
            ' name, not as a name suffix.
            dsDrawRect(664, 150, 26, thAlpha(m.theme.accent, "3D"), 10)
            dsTextAt("ADMIN", 664, 150, 13, m.theme.accent_light, true, "center", 14)
        end if
        dsTextAt(dlAdminUserMeta(u), 88, 700, 14, m.theme.text_secondary, false, "left", 42)
        if not u.isAdmin
            permLabel = "Downloads: Off"
            if u.allowDownloads then permLabel = "Downloads: On"
            dsStop(990, 438, "userperm", u, m.theme.panel_solid)
            dsText(permLabel, 990, 438, 16, m.theme.text_primary, true, "center")
        end if
    end for
    dsSectionLabel("Download Activity")
    dsChips([
        { label: "All", action: "astatus", data: "", active: m.adminStatus = "" },
        { label: "On device", action: "astatus", data: "downloaded", active: m.adminStatus = "downloaded" },
        { label: "Removed", action: "astatus", data: "removed", active: m.adminStatus = "removed" }
    ])
    for each d in ov.downloads
        dsLine(66)
        dsTextAt(dlAdminDownloadTitle(d), 24, 1050, 19, m.theme.text_primary, true, "left", 6)
        dsTextAt(dlAdminDownloadMeta(d), 24, 1050, 14, m.theme.text_secondary, false, "left", 38)
        chip = "On device"
        chipColor = m.theme.accent_light
        if d.status = "removed"
            chip = "Removed"
            chipColor = "0xFB7185FF"
        end if
        dsText(chip, 1240, 180, 15, chipColor, true, "center")
    end for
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
        openSheet(stp.data.group.groupType, stp.data.group.groupId, stp.data.device, stp.data.group.title)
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
        openSheet(tType, tId, stp.data.device, g.title)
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
' DownloadSheet (send mode) as a modal: the SEND TO
' device picker, the plan's qualities with real sizes,
' the fit line, the podcast count, and the smart
' downloads block. Send saves/deletes the smart rule
' first (only when it changed), then posts ONE add wish
' for the target at the chosen quality.

sub openSheet(targetType as string, targetId as string, device as object, targetTitle as string)
    m.sheet = {
        targetType: targetType, targetId: targetId,
        targetTitle: targetTitle,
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
end sub

sub closeSheet()
    m.sheet = invalid
    m.modalGroup.visible = false
    if m.sheetFocusRect <> invalid
        m.sheetFocusRect = invalid
    end if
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

sub sheetAddStop(x as integer, y as integer, w as integer, h as integer, action as string, data as dynamic, bg as string)
    stp = { x: x, y: y, w: w, h: h, action: action, data: data, bg: bg }
    m.sheetStops.Push(stp)
    if bg <> ""
        r = dsRect(x, y, w, h, bg)
        m.modalRows.appendChild(r)
    end if
end sub

sub sheetText(text as string, x as integer, y as integer, w as integer, size as integer, color as string, bold as boolean, align as string)
    lbl = dsLabel(text, x, y, w, size, color, bold, align)
    m.modalRows.appendChild(lbl)
end sub

sub renderSheet()
    sh = m.sheet
    m.modalRows.removeChildrenIndex(m.modalRows.getChildCount(), 0)
    m.sheetStops = []
    if sh = invalid then return
    y = 30
    sheetText(dlSheetHeading(sh.targetType, true), 36, y, 988, 26, m.theme.text_primary, true, "left")
    y = y + 44
    title = sh.targetTitle
    if sh.plan <> invalid and sh.plan.present and sh.plan.title <> "" then title = sh.plan.title
    sheetText(title, 36, y, 988, 20, m.theme.text_primary, true, "left")
    y = y + 32
    if sh.plan <> invalid and sh.plan.present and sh.plan.subtitle <> ""
        sheetText(sh.plan.subtitle, 36, y, 988, 16, m.theme.text_secondary, false, "left")
        y = y + 28
    end if
    if sh.done <> ""
        sheetText(sh.done, 36, y, 988, 18, m.theme.text_primary, false, "left")
        y = y + 48
        sheetAddStop(36, y, 988, 54, "close", invalid, m.theme.panel_solid)
        sheetText("Done", 36, y + 8, 988, 18, m.theme.text_primary, true, "center")
        applySheetFocus()
        return
    end if
    ' SEND TO: every phone/tablet of the profile (the
    ' devices list is already the platform != "web" set;
    ' this box is never one of them).
    if m.devices.count() > 0
        sheetText("SEND TO", 36, y, 988, 15, m.theme.text_secondary, true, "left")
        y = y + 28
        for each d in m.devices
            bg = m.theme.panel_solid
            if d.deviceId = sh.deviceId then bg = thAlpha(m.theme.accent, "38")
            sheetAddStop(36, y, 988, 50, "device", d.deviceId, bg)
            dName = d.deviceName
            if dName = "" then dName = "Phone"
            sheetText(dName, 56, y + 4, 500, 17, m.theme.text_primary, true, "left")
            dMeta = ""
            if d.limitBytes > 0&
                dMeta = dlBytes(d.usedBytes) + " of " + dlBytes(d.limitBytes)
            else
                dMeta = dlBytes(d.usedBytes) + " used"
            end if
            if d.lastSeen <> "" then dMeta = dMeta + " · seen " + dlSeenAgo(d.lastSeen, dsNowSec())
            sheetText(dMeta, 56, y + 26, 700, 13, m.theme.text_secondary, false, "left")
            y = y + 56
        end for
    end if
    if sh.plan = invalid
        if sh.loadError <> ""
            sheetText(sh.loadError, 36, y, 988, 18, m.theme.text_primary, false, "left")
        else
            sheetText("Loading…", 36, y, 988, 18, m.theme.text_secondary, false, "left")
        end if
        y = y + 48
        sheetAddStop(36, y, 988, 54, "close", invalid, m.theme.panel_solid)
        sheetText("Close", 36, y + 8, 988, 18, m.theme.text_primary, true, "center")
        applySheetFocus()
        return
    end if
    plan = sh.plan
    missing = dlPlanMissing(plan)
    video = plan.kind = "video"
    hdrSub = dlSheetHeaderSub(plan, sh.targetType, missing.count(), video)
    if hdrSub <> ""
        sheetText(hdrSub, 36, y, 988, 15, m.theme.text_secondary, false, "left")
        y = y + 28
    end if
    if plan.items.count() = 0
        sheetText("Nothing here can be downloaded yet: the server has no file for it.", 36, y, 988, 16, m.theme.text_secondary, false, "left")
        y = y + 48
        sheetAddStop(36, y, 988, 54, "close", invalid, m.theme.panel_solid)
        sheetText("Close", 36, y + 8, 988, 18, m.theme.text_primary, true, "center")
        applySheetFocus()
        return
    end if
    ' quality rows: the server's label (the quality tag
    ' when it has none), its sub line, and this quality's
    ' bytes for the missing set
    for each q in plan.qualities
        bg = m.theme.panel_solid
        if q.id = sh.quality then bg = thAlpha(m.theme.accent, "38")
        sheetAddStop(36, y, 988, 56, "quality", q.id, bg)
        qLabel = q.label
        if qLabel = "" then qLabel = dlQualityTag(q.id)
        sheetText(qLabel, 56, y + 6, 500, 18, m.theme.text_primary, true, "left")
        if q.sub <> "" then sheetText(q.sub, 56, y + 30, 500, 13, m.theme.text_secondary, false, "left")
        if missing.count() > 0
            qb = dlPlanBytesFor(plan, q.id, missing)
            if qb > 0& then sheetText(dlBytes(qb), 700, y + 8, 300, 15, m.theme.text_secondary, false, "right")
        end if
        y = y + 62
    end for
    if plan.conversionOff
        sheetText("Only the original is offered: smaller copies are turned off for this profile.", 36, y, 988, 15, m.theme.text_secondary, false, "left")
        y = y + 30
    end if
    if sh.targetType = "podcast"
        sheetText("NEWEST EPISODES", 36, y, 988, 15, m.theme.text_secondary, true, "left")
        y = y + 28
        x = 36
        for each n in [1, 3, 5, 10, 25]
            bg = m.theme.panel_solid
            if n = sh.podcastCount then bg = thAlpha(m.theme.accent, "55")
            sheetAddStop(x, y, 76, 44, "pcount", n, bg)
            sheetText(iplIntStr(n), x, y + 6, 76, 16, m.theme.text_primary, true, "center")
            x = x + 88
        end for
        y = y + 56
    end if
    ' smart downloads block
    rt = dlRuleTypeFor(sh.targetType)
    if rt <> ""
        sheetText("SMART DOWNLOAD", 36, y, 988, 15, m.theme.text_secondary, true, "left")
        y = y + 28
        if rt = "show" or rt = "podcast"
            sheetAddStop(36, y, 988, 50, "keeptoggle", invalid, "")
            kLabel = "Keep the next " + iplIntStr(sh.keepNext) + " unwatched ready"
            kHint = "As you watch, the next ones download on their own."
            if rt = "podcast"
                kLabel = "Keep the newest " + iplIntStr(sh.keepNext) + " episodes ready"
                kHint = "New episodes download on their own."
            end if
            sheetText(kLabel, 56, y + 2, 700, 17, m.theme.text_primary, false, "left")
            sheetText(kHint, 56, y + 26, 700, 13, m.theme.text_secondary, false, "left")
            onOff = "Off"
            if sh.keepOn then onOff = "On"
            sheetText(onOff, 824, y + 8, 180, 17, m.theme.accent_light, true, "right")
            y = y + 56
            if sh.keepOn
                x = 36
                for each n in [1, 3, 5]
                    bg = m.theme.panel_solid
                    if n = sh.keepNext then bg = thAlpha(m.theme.accent, "55")
                    sheetAddStop(x, y, 76, 44, "keepn", n, bg)
                    sheetText(iplIntStr(n), x, y + 6, 76, 16, m.theme.text_primary, true, "center")
                    x = x + 88
                end for
                y = y + 54
            end if
            ' delete-watched stands on its own (it is not
            ' nested under the keep toggle)
            sheetAddStop(36, y, 988, 50, "delwatch", invalid, "")
            dLabel = "Delete an episode once it's watched"
            if rt = "podcast" then dLabel = "Delete an episode once it's played"
            sheetText(dLabel, 56, y + 8, 700, 17, m.theme.text_primary, false, "left")
            dw = "Off"
            if sh.deleteWatched then dw = "On"
            sheetText(dw, 824, y + 8, 180, 17, m.theme.accent_light, true, "right")
            y = y + 56
        else if rt = "playlist"
            sheetAddStop(36, y, 988, 50, "follow", invalid, "")
            sheetText("Keep in step as the playlist changes", 56, y + 8, 700, 17, m.theme.text_primary, false, "left")
            fw = "Off"
            if sh.follow then fw = "On"
            sheetText(fw, 824, y + 8, 180, 17, m.theme.accent_light, true, "right")
            y = y + 56
        end if
    end if
    if video
        sheetText("Subtitles and chapter marks come along", 36, y, 988, 15, m.theme.text_secondary, false, "left")
        y = y + 30
    end if
    ' the fit line: whenever something is missing and a
    ' quality is picked, for any kind
    need = 0&
    if missing.count() > 0 and dlPlanQuality(plan, sh.quality) <> invalid
        need = dlPlanBytesFor(plan, sh.quality, missing)
        inputs = dlFitInputs(plan, deviceFor(sh.deviceId))
        fit = dlFitCheck(need, inputs.used, inputs.limit, inputs.free)
        sheetText(dlFitLine(fit, need, inputs.limit), 36, y, 988, 15, m.theme.text_secondary, false, "left")
        y = y + 30
    end if
    ' primary + close
    pLabel = sheetPrimaryLabel(missing.count(), need, video)
    pBg = m.theme.panel_solid
    if sheetPrimaryEnabled(missing.count()) then pBg = m.theme.accent
    sheetAddStop(36, y, 988, 56, "send", invalid, pBg)
    pColor = m.theme.text_primary
    if pBg = m.theme.accent then pColor = m.theme.on_accent
    sheetText(pLabel, 36, y + 10, 988, 19, pColor, true, "center")
    y = y + 66
    sheetAddStop(36, y, 988, 54, "close", invalid, m.theme.panel_solid)
    sheetText("Close", 36, y + 8, 988, 18, m.theme.text_primary, true, "center")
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
    if m.sheetFocusRect <> invalid
        if m.sheetFocusRect.getParent() <> invalid then m.sheetFocusRect.getParent().removeChild(m.sheetFocusRect)
        m.sheetFocusRect = invalid
    end if
    if m.sheetStops.count() = 0
        m.modalRows.translation = [0, 0]
        return
    end if
    if m.sheetIdx >= m.sheetStops.count() then m.sheetIdx = m.sheetStops.count() - 1
    if m.sheetIdx < 0 then m.sheetIdx = 0
    stp = m.sheetStops[m.sheetIdx]
    viewH = 940
    top = -m.modalRows.translation[1]
    if stp.y < top + 30
        top = stp.y - 30
    else if stp.y + stp.h > top + viewH - 30
        top = stp.y + stp.h - viewH + 30
    end if
    if top < 0 then top = 0
    m.modalRows.translation = [0, -top]
    fr = dsRect(stp.x - 5, stp.y - 3, stp.w + 10, stp.h + 6, thAlpha(m.theme.accent, "3A"))
    m.modalRows.appendChild(fr)
    m.sheetFocusRect = fr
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
