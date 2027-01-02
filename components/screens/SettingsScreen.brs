' SettingsScreen.brs — the Player Settings destination.
'
' TRANSLATION (method rule, Dec 10, 2026): a direct
' translation of the Android sources at Android main
' ee39d5e6d12adc3a04ca66652ed777e64b16de95 (0.8.5):
'   - app/player SettingsScreen.kt: the TV face (the
'     left category rail of CinemaSettingsCategoryPills,
'     the SettingsCards with their icon chips and scope
'     badges, SettingsToggleRows with Material switches,
'     SegmentedPillRows, the accent/canvas swatch chips,
'     the quality cards, the era/mode pills, the issues
'     mini-cards, the unpair dialog), the save paths
'     (saveProfile's optimistic whole-object PUT,
'     updateCommercials' partial writes, the device-pref
'     rows).
'   - app/player NotificationsUi.kt:
'     NotificationsSettingsSection (the What to tell you
'     and When cards, the send-a-test row).
'   - app/player Social.kt: SocialSettingsCard and
'     MomentChoicePublic (the skip/social choice pills).
'   - feature/pairing ui/DpadFocusable.kt: the TV focus
'     system — a focused control without art paints
'     solid white and its content inks (the rail pill's
'     own focused colors are SettingsScreen.kt's: ink
'     label, 0xFF475569 subtitle). The port's fake-focus
'     stops restyle to exactly that in paintFocus.
'   - app/player PlayerDevicePrefs.kt: the device prefs
'     (ported in source/player/deviceprefs.brs).
' The data layer is source/player/settingslogic.brs.
' Study: docs/pages/player-settings.md.
'
' The Equalizer row opens the equalizer sheet (the
' audio player's sheet, shared with this screen): the
' toggle, presets and bands edit the device prefs
' exactly as Android's do.
' DIVERGENCE (marked): the EQ has no audible effect on
' Roku — BrightScript has no audio DSP hook; the prefs
' are real and shared with the player, the processing
' is not portable (docs/pages/audio-player.md §5).
' DIVERGENCE (marked): a SettingsCard's fill is flat
' white at 0.04 — Android fills it with a two-stop
' vertical gradient (white 0.055 → 0.02), which
' SceneGraph cannot draw inside rounded corners; the
' border is Android's Line either way.
' DIVERGENCE (marked): the subtitle preview is a flat
' panel with the sample line at the size's text size;
' Android tints it with a three-stop gradient, which
' the port's single-tint gradient posters cannot
' reproduce (the port-wide artwork divergence,
' PARITY.md).
' DIVERGENCE (marked): a focused accent/canvas swatch
' chip keeps its color dot — Android's focus filter
' would gray the dot to ink along with the label,
' which defeats the swatch's one job (showing the
' color being picked). The chip's fill and label ink
' exactly as Android's do.
' DIVERGENCE (marked): focus paints instantly — the
' TV focus system's 140–220ms fades and scale lifts
' are motion, and the port's standing rule is no
' motion (PARITY.md).

sub init()
    m.canvas = m.top.findNode("canvas")
    m.wash = m.top.findNode("wash")
    m.railHeader = m.top.findNode("railHeader")
    m.railProfile = invalid
    m.savedBadge = invalid
    m.railRows = m.top.findNode("railRows")
    m.rowsClip = m.top.findNode("rowsClip")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.modalGroup = m.top.findNode("modalGroup")
    m.modalPanel = m.top.findNode("modalPanel")
    m.modalRows = m.top.findNode("modalRows")
    m.modalBtns = []
    m.eqGroup = m.top.findNode("eqGroup")
    m.eqRows = m.top.findNode("eqRows")
    m.eqOpen = false
    m.eqIdx = 0
    m.eqFocusRect = invalid
    m.eqRowsData = []
    m.badgeTimer = m.top.findNode("badgeTimer")
    m.commTimer = m.top.findNode("commTimer")
    m.theme = thDefaultTheme()
    m.baseUrl = ""
    m.visitGen = 0
    m.visitBase = 0
    m.tasks = []
    m.zone = "rail"
    m.railIdx = 0
    m.focusIdx = 0
    m.lines = []
    m.stops = []
    m.cardTop = 0
    m.cardFill = invalid
    m.cardRing = invalid
    m.category = "playback"
    ' profile settings
    m.settings = stDefaultSettings()
    ' the smaller song sizes this server makes: none until it says so
    m.songKbps = []
    m.languages = [] ' what the language settings offer, from the server
    m.langOpen = "" ' the one whose whole list is out
    m.settingsLoaded = false
    m.saveError = ""
    ' identity (from the vault record)
    m.profileName = ""
    ' whether this profile has a PIN or a password to skip ("" = no, or not known yet)
    m.profileNeeds = ""
    m.profileId = ""
    m.lookupId = ""
    m.serverName = ""
    ' device prefs
    m.devicePrefs = dpDefaults()
    ' commercials + issues
    m.commercials = invalid
    m.liveFailed = {} ' the ones that didn't come
    m.commError = ""
    m.commNote = ""
    m.commSaving = false
    m.commWarming = false
    m.commClearing = false
    m.issues = invalid
    m.issueBusy = false
    ' notifications + social
    m.notifPrefs = invalid
    m.notifKinds = []
    m.notifFailed = false
    m.notifError = ""
    m.notifNote = ""
    m.social = invalid
    ' unpair modal
    m.modalOpen = false
    m.modalIdx = 0
    m.badgeTimer.observeField("fire", "onBadgeTimer")
    m.commTimer.observeField("fire", "onCommTimer")
    m.top.observeField("focusedChild", "onFocusedChild")
    buildRailHeader()
end sub

sub onThemeData()
    applyTheme()
    if m.top.visible
        buildRail()
        rebuildLines()
    end if
end sub

sub onFocusedChild()
    if not m.top.hasFocus() then return
    if m.modalOpen
        paintModalFocus()
    else if m.zone = "rail"
        paintRailFocus()
    else
        paintFocus()
    end if
end sub

sub onBadgeTimer()
    if m.savedBadge <> invalid then m.savedBadge.visible = false
end sub

sub pulseSaved()
    if m.savedBadge = invalid then return
    m.savedBadge.visible = true
    m.badgeTimer.control = "stop"
    m.badgeTimer.control = "start"
end sub

' ------------------------------------------------------------ theme

sub applyTheme()
    td = m.top.themeData
    if td <> invalid and td.count() > 0 then m.theme = td
    m.canvas.color = m.theme.bg
    m.wash.color = thAlpha(m.theme.accent, "24")
    uiTint(m.modalPanel, m.theme.surface)
    buildRailHeader()
end sub

' the rail's header (SettingsScreen.kt's TV rail head):
' "Settings" 26sp ExtraBold over the profile name in
' AccentLight, the Saved pill at the right — check icon
' + "Saved" on accent 0.22 with an AccentLight 0.55
' ring. Rebuilt on theme changes; the badge's
' visibility (the Saved pulse) survives a rebuild.
sub buildRailHeader()
    if m.railHeader = invalid then return
    vis = false
    if m.savedBadge <> invalid and m.savedBadge.visible then vis = true
    m.railHeader.removeChildrenIndex(m.railHeader.getChildCount(), 0)
    t = uiLabel("Settings", 0, 0, 300, 62, 26, "extrabold", "0xFFFFFFFF", "left")
    m.railHeader.appendChild(t)
    m.railProfile = uiLabel(m.profileName, 0, 64, 340, 30, 12.5, "semibold", m.theme.accent_light, "left")
    m.railHeader.appendChild(m.railProfile)
    m.railHeader.appendChild(uiLabel("Version " + CreateObject("roAppInfo").GetVersion(), 0, 96, 340, 28, 11.5, "regular", m.theme.text_secondary, "left"))
    bw = 20 + 26 + 8 + uiTextWidth("Saved", 11, "bold") + 20
    bx = 496 - bw
    g = uiGroup(0, 0)
    g.appendChild(uiRound(bx, 24, bw, 44, 22, thAlpha(m.theme.accent, "38")))
    g.appendChild(uiRing(bx, 24, bw, 44, 22, 2, thAlpha(m.theme.accent_light, "8C")))
    g.appendChild(uiIcon("check", bx + 20, 33, 26, m.theme.accent_light))
    g.appendChild(uiLabel("Saved", bx + 54, 24, bw - 54, 44, 11, "bold", m.theme.accent_light, "left"))
    g.visible = vis
    m.railHeader.appendChild(g)
    m.savedBadge = g
end sub

' ------------------------------------------------------------ start + loads

sub startSettings()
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
    m.profileName = record.profile_name
    m.profileId = record.profile_id
    m.lookupId = record.lookup_id
    ' optional on the saved pairing (vault.brs): absent means SoulSync
    m.serverName = "SoulSync"
    if record.DoesExist("server_name") and record.server_name <> invalid and record.server_name <> "" then m.serverName = record.server_name
    m.railProfile.text = m.profileName
    m.devicePrefs = dpLoad()
    m.saveError = ""
    m.missingOpen = false
    m.commError = ""
    m.commNote = ""
    m.commClearing = false
    m.notifError = ""
    m.notifNote = ""
    m.modalOpen = false
    m.modalGroup.visible = false
    m.eqOpen = false
    m.eqGroup.visible = false
    cat = m.top.openCategory
    if cat = "notifications"
        m.category = "notifications"
    else
        m.category = "playback"
    end if
    m.railIdx = stCategoryIndex(m.category)
    m.zone = "rail"
    m.focusIdx = 0
    applyTheme()
    buildRail()
    fireApi("settings", "get", "/api/player/settings", "")
    m.profileNeeds = ""
    fireApi("signinprofiles", "get", "/api/devices/me/switch-profiles", "")
    ensureCategoryLoads()
    rebuildLines()
end sub

sub ensureCategoryLoads()
    if m.category = "livetv"
        if m.commercials = invalid then fireApi("commercials", "get", "/api/player/commercials/config", "")
        if m.issues = invalid then fireApi("issues", "get", "/api/player/issues", "")
    else if m.category = "notifications"
        if m.notifPrefs = invalid and not m.notifFailed then fireApi("notifprefs", "get", "/api/player/notifications/prefs", "")
        if m.social = invalid then fireApi("social", "get", "/api/player/social", "")
    end if
end sub

sub selectCategory(id as string)
    m.category = id
    ensureCategoryLoads()
    buildRail()
    m.focusIdx = 0
    rebuildLines()
end sub

' ------------------------------------------------------------ task plumbing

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
    task.home = true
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
    if task.epoch < m.visitBase or task.epoch = -1 then return
    tag = task.tag
    if tag = "settings" then settleSettings(task)
    if tag = "missingopen"
        m.missingOpen = mzOpen(task.outcome, task.httpCode)
        if m.missingOpen then rebuildLines()
    end if
    if tag = "signinprofiles" then settleSignInProfiles(task)
    if tag = "settingssave" then settleSettingsSave(task)
    if tag = "commercials" then settleCommercials(task)
    if tag = "commsave" then settleCommSave(task)
    if tag = "commwarm" then settleCommWarm(task)
    if tag = "commclear" then settleCommClear(task)
    if tag = "commstatus" then settleCommStatus(task)
    if tag = "issues" then settleIssues(task)
    if tag = "issueupdate" then settleIssueUpdate(task)
    if tag = "notifprefs" then settleNotifPrefs(task)
    if tag = "notifsave" then settleNotifSave(task)
    if tag = "notiftest" then settleNotifTest(task)
    if tag = "social" then settleSocial(task)
    if tag = "socialsave" then settleSocialSave(task)
end sub

sub settleSettings(task as object)
    if task.outcome = "unauthorized"
        m.top.deviceRevoked = true
        return
    end if
    if task.outcome = "success"
        env = stParseSettingsEnvelope(task.data)
        m.settings = env.settings
        m.songKbps = env.songKbps
        m.languages = env.languages
        m.settingsLoaded = true
        m.top.settingsChanged = m.settings
        ' can this device play songs you don't have at all?
        if m.settings.play_missing_songs <> invalid then fireApi("missingopen", "get", mzOpenPath(), "")
    end if
    rebuildLines()
end sub

' saveProfile (PlayerSettingsViewModel): optimistic
' replace + publish, PUT the whole object, success
' replaces the copy from the envelope's settings and
' pulses Saved; failure keeps the optimistic copy and
' sets the error line (no rollback).
sub saveProfile(newSettings as object)
    m.settings = newSettings
    m.top.settingsChanged = newSettings
    m.saveError = ""
    fireApi("settingssave", "put", "/api/player/settings", stSettingsBody(newSettings))
    rebuildLines()
end sub

' a language: only that is sent (stOneSettingBody)
sub saveLanguage(key as string, value as string)
    m.langOpen = ""
    m.settings = stWith(m.settings, key, value)
    m.top.settingsChanged = m.settings
    m.saveError = ""
    fireApi("settingssave", "put", "/api/player/settings", stOneSettingBody(key, value))
    rebuildLines()
    ' the picked chip moves to the front: stay on it
    for i = 0 to m.stops.count() - 1
        stp = m.stops[i]
        if stp.action = "language" and stp.data.key = key and stp.data.value = value then m.focusIdx = i
    end for
    applyFocus()
end sub

sub settleSettingsSave(task as object)
    if task.outcome = "unauthorized"
        m.top.deviceRevoked = true
        return
    end if
    if task.outcome = "success"
        env = stParseSettingsEnvelope(task.data)
        m.settings = env.settings
        m.top.settingsChanged = m.settings
        pulseSaved()
    else
        m.saveError = "Couldn't save that change. Try again in a moment."
    end if
    rebuildLines()
end sub

sub saveDevicePref(key as string, value as dynamic)
    changes = {}
    changes[key] = value
    changeDevicePrefs(changes)
    rebuildLines()
end sub

' kept on this roku, and the music playing on behind this page hears of it
sub changeDevicePrefs(changes as object)
    m.devicePrefs = dpChange(changes)
    pulseSaved()
    m.top.prefsChanged = true
end sub

' the player over this page changed them
sub readDevicePrefs()
    m.devicePrefs = dpLoad()
    if m.eqOpen
        paintEqSheet()
    else if not m.modalOpen
        rebuildLines()
    end if
end sub

' ------------------------------------------------------------ line engine
'
' The content column is a stack of lines; interactive
' elements register as stops on a line. A stop carries
' its own nodes: a fill and a ring whose tints paint
' the rest look, and parts (labels, icons, the switch's
' pieces) with a rest and a focused color each.
' paintFocus restyles the focused stop to the TV focus
' look — white fill and ring, content inked — and
' restores every other stop to its rest look.

function ssInk() as string
    return m.theme.ink
end function

' Android's own focused-secondary color (the rail
' pill's focused subtitle, Color(0xFF475569)): the
' focused row's secondary text.
function ssSlate() as string
    return "0x475569FF"
end function

function ssRect(x as integer, y as integer, w as integer, h as integer, color as string) as object
    r = CreateObject("roSGNode", "Rectangle")
    r.translation = [x, y]
    r.width = w
    r.height = h
    r.color = color
    return r
end function

' a label for the equalizer sheet (the one surface in
' this file still on its own geometry): Roboto at the
' px size the sheet was built with (sp = px / 2).
function ssLabel(text as string, x as integer, y as integer, w as integer, size as integer, color as string, bold as boolean, align as string) as object
    lbl = CreateObject("roSGNode", "Label")
    wgt = "regular"
    if bold then wgt = "bold"
    lbl.font = uiFont(size / 2.0, wgt)
    lbl.text = text
    lbl.translation = [x, y]
    lbl.width = w
    lbl.height = size + 16
    lbl.color = color
    lbl.horizAlign = align
    lbl.vertAlign = "center"
    lbl.wrap = true
    lbl.lineSpacing = 2
    return lbl
end function

sub ssLine(h as integer)
    y = 0
    if m.lines.count() > 0
        last = m.lines[m.lines.count() - 1]
        y = last.y + last.h
    end if
    m.lines.Push({ y: y, h: h, stops: [] })
end sub

function ssCurY() as integer
    if m.lines.count() = 0 then return 0
    last = m.lines[m.lines.count() - 1]
    return last.y + last.h
end function

' a single-line label on the current line, vertically
' centered in it; returns the node (for focus parts)
function ssText(text as string, x as integer, w as integer, sp as float, weight as string, color as string, align as string) as object
    line = m.lines[m.lines.count() - 1]
    lbl = uiLabel(text, x, line.y, w, line.h, sp, weight, color, align)
    m.rowsGroup.appendChild(lbl)
    return lbl
end function

function ssTextAt(text as string, x as integer, w as integer, sp as float, weight as string, color as string, align as string, yOff as integer, h as integer) as object
    line = m.lines[m.lines.count() - 1]
    lbl = uiLabel(text, x, line.y + yOff, w, h, sp, weight, color, align)
    m.rowsGroup.appendChild(lbl)
    return lbl
end function

' a wrapping block on the current line at yOff
function ssPara(text as string, x as integer, w as integer, sp as float, lineSp as float, maxLines as integer, weight as string, color as string, yOff as integer) as object
    line = m.lines[m.lines.count() - 1]
    lbl = uiParagraph(text, x, line.y + yOff, w, sp, lineSp, maxLines, weight, color)
    m.rowsGroup.appendChild(lbl)
    return lbl
end function

sub ssDrawRect(x as integer, w as integer, h as integer, color as string, yOff as integer)
    line = m.lines[m.lines.count() - 1]
    r = ssRect(x, line.y + yOff, w, h, color)
    m.rowsGroup.appendChild(r)
end sub

' how many lines text wraps to at a width (measured,
' never estimated from the character count)
function ssWrapCount(text as string, sp as float, weight as string, availW as integer) as integer
    if text = "" then return 0
    tw = uiTextWidth(text, sp, weight)
    ew = availW - 12
    n = (tw + ew - 1) \ ew
    if n < 1 then n = 1
    return n
end function

sub ssStop(x as integer, w as integer, action as string, data as dynamic)
    line = m.lines[m.lines.count() - 1]
    stp = { x: x, y: line.y, w: w, h: line.h, action: action, data: data, lineIdx: m.lines.count() - 1, fillNode: invalid, fillRest: "", ringNode: invalid, ringRest: "", parts: [] }
    line.stops.Push(stp)
    m.stops.Push(stp)
end sub

' the last stop's background pieces: a fill poster and
' a ring poster (either may be invalid) with the
' colors they wear at rest
sub ssStopLook(fillNode as dynamic, fillRest as string, ringNode as dynamic, ringRest as string)
    stp = m.stops[m.stops.count() - 1]
    stp.fillNode = fillNode
    stp.fillRest = fillRest
    stp.ringNode = ringNode
    stp.ringRest = ringRest
end sub

' one of the last stop's content nodes, with its rest
' and focused colors; mode "color" sets a Label's
' color, "tint" re-tints a Poster
sub ssStopPart(node as object, rest as string, focus as string, mode as string)
    stp = m.stops[m.stops.count() - 1]
    stp.parts.Push({ node: node, rest: rest, focus: focus, mode: mode })
end sub

sub ssPaintStop(stp as object, focused as boolean)
    if stp.fillNode <> invalid
        if focused
            uiTint(stp.fillNode, "0xFFFFFFFF")
        else
            uiTint(stp.fillNode, stp.fillRest)
        end if
    end if
    if stp.ringNode <> invalid
        if focused
            uiTint(stp.ringNode, "0xFFFFFFFF")
        else
            uiTint(stp.ringNode, stp.ringRest)
        end if
    end if
    for each p in stp.parts
        c = p.rest
        if focused then c = p.focus
        if p.mode = "tint"
            uiTint(p.node, c)
        else
            p.node.color = c
        end if
    end for
end sub

sub rebuildLines()
    m.rowsGroup.removeChildrenIndex(m.rowsGroup.getChildCount(), 0)
    m.lines = []
    m.stops = []
    if m.category = "playback"
        buildPlayback()
    else if m.category = "display"
        buildDisplay()
    else if m.category = "subtitles"
        buildSubtitles()
    else if m.category = "livetv"
        buildLiveTv()
    else if m.category = "notifications"
        buildNotifications()
    else if m.category = "server"
        buildServer()
    end if
    ' the LazyColumn's 48dp bottom content padding
    ssLine(96)
    if m.focusIdx >= m.stops.count() then m.focusIdx = m.stops.count() - 1
    if m.focusIdx < 0 then m.focusIdx = 0
    applyFocus()
end sub

sub applyFocus()
    if m.zone = "rail"
        paintFocus()
        return
    end if
    if m.stops.count() = 0
        m.rowsGroup.translation = [0, 0]
        paintFocus()
        return
    end if
    stp = m.stops[m.focusIdx]
    viewH = 1032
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
    focused = (m.zone = "content")
    for i = 0 to m.stops.count() - 1
        ssPaintStop(m.stops[i], focused and i = m.focusIdx)
    end for
end sub

' ------------------------------------------------------------ rail
'
' CinemaSettingsCategoryPill, the TV form: a 248dp
' pill, r14, an icon in a 34dp circle, the label over
' the subtitle. Focused paints white with ink content
' (its own look in SettingsScreen.kt); selected wears
' accent 0.28 with an AccentLight 0.72 ring; idle is
' white 0.04 with a white 0.08 ring.

function ssCatIcon(id as string) as string
    if id = "playback" then return "play_arrow"
    if id = "display" then return "music_note"
    if id = "subtitles" then return "subtitles"
    if id = "livetv" then return "tv"
    if id = "notifications" then return "notifications"
    return "lock"
end function

sub buildRail()
    m.railRows.removeChildrenIndex(m.railRows.getChildCount(), 0)
    cats = stCategories()
    y = 0
    for i = 0 to cats.count() - 1
        c = cats[i]
        isSel = (c.id = m.category)
        isFoc = (m.zone = "rail" and i = m.railIdx)
        fillC = "0xFFFFFF0A"
        ringC = "0xFFFFFF14"
        iconBgC = "0xFFFFFF12"
        iconC = "0xFFFFFFC7"
        labelC = m.theme.text_soft
        subC = m.theme.text_secondary
        wgt = "semibold"
        if isSel
            fillC = thAlpha(m.theme.accent, "47")
            ringC = thAlpha(m.theme.accent_light, "B8")
            iconBgC = thAlpha(m.theme.accent, "59")
            iconC = m.theme.accent_light
            labelC = m.theme.text_primary
            wgt = "bold"
        end if
        if isFoc
            fillC = "0xFFFFFFFF"
            ringC = "0xFFFFFFFF"
            iconBgC = thAlpha(m.theme.ink, "1A")
            iconC = m.theme.ink
            labelC = m.theme.ink
            subC = ssSlate()
            wgt = "bold"
        end if
        m.railRows.appendChild(uiRound(0, y, 496, 116, 28, fillC))
        m.railRows.appendChild(uiRing(0, y, 496, 116, 28, 2, ringC))
        m.railRows.appendChild(uiRound(28, y + 24, 68, 68, 34, iconBgC))
        m.railRows.appendChild(uiIcon(ssCatIcon(c.id), 44, y + 40, 36, iconC))
        m.railRows.appendChild(uiLabel(c.label, 120, y + 24, 348, 36, 14, wgt, labelC, "left"))
        m.railRows.appendChild(uiLabel(c.detail, 120, y + 64, 348, 28, 11, "regular", subC, "left"))
        y = y + 136
    end for
end sub

sub paintRailFocus()
    buildRail()
end sub

' ------------------------------------------------------------ cards + rows

' badge text with Android's 0.6sp letter tracking,
' the port's hair-space idiom (Sidebar's sbTracked)
function ssTracked(text as string) as string
    out = ""
    for i = 1 to len(text)
        if i > 1 then out = out + chr(8202)
        out = out + mid(text, i, 1)
    end for
    return out
end function

' SettingsCard: r16, a Line ring, the header row (a
' 36dp icon chip at accent 0.14 with an accent 0.3
' ring, the 16sp ExtraBold title, the scope badge
' pill at the right, the 12sp subtitle under the
' title), then the header divider in Line. The fill
' is patched to the card's full height at ssCardEnd.
sub ssCardStart(iconName as string, title as string, badge as string, subtitle as string)
    top = ssCurY()
    m.cardTop = top
    m.cardFill = uiRound(0, top, 1188, 120, 32, "0xFFFFFF0A")
    m.rowsGroup.appendChild(m.cardFill)
    m.cardRing = uiRing(0, top, 1188, 120, 32, 2, m.theme.line)
    m.rowsGroup.appendChild(m.cardRing)
    ' a long one goes on in a second line instead of ending in dots
    subLines = 1
    if subtitle <> "" then subLines = ssWrapCount(subtitle, 12, "regular", 1028)
    if subLines > 3 then subLines = 3
    ssLine(128 + (subLines - 1) * 34)
    m.rowsGroup.appendChild(uiRound(32, top + 28, 72, 72, 20, thAlpha(m.theme.accent, "24")))
    m.rowsGroup.appendChild(uiRing(32, top + 28, 72, 72, 20, 2, thAlpha(m.theme.accent, "4D")))
    m.rowsGroup.appendChild(uiIcon(iconName, 50, top + 46, 36, m.theme.accent_light))
    badgeW = 0
    if badge <> ""
        bt = ssTracked(badge)
        badgeW = uiTextWidth(bt, 10, "bold") + 32
        bx = 1188 - 32 - badgeW
        m.rowsGroup.appendChild(uiRound(bx, top + 28, badgeW, 36, 18, "0xFFFFFF0D"))
        m.rowsGroup.appendChild(uiRing(bx, top + 28, badgeW, 36, 18, 2, m.theme.line))
        m.rowsGroup.appendChild(uiLabel(bt, bx, top + 28, badgeW, 36, 10, "bold", m.theme.text_secondary, "center"))
    end if
    titleW = 1188 - 128 - 32
    if badgeW > 0 then titleW = 1188 - 128 - 16 - badgeW - 32
    m.rowsGroup.appendChild(uiLabel(title, 128, top + 26, titleW, 40, 16, "extrabold", m.theme.text_primary, "left"))
    if subtitle <> ""
        if subLines = 1
            m.rowsGroup.appendChild(uiLabel(subtitle, 128, top + 70, 1028, 30, 12, "regular", m.theme.text_secondary, "left"))
        else
            m.rowsGroup.appendChild(uiParagraph(subtitle, 128, top + 70, 1028, 12, 17, subLines, "regular", m.theme.text_secondary))
        end if
    end if
    ' the header's HorizontalDivider (Line)
    ssLine(2)
    ssDrawRect(0, 1188, 2, m.theme.line, 0)
end sub

sub ssCardEnd()
    h = ssCurY() - m.cardTop
    if m.cardFill <> invalid then m.cardFill.height = h
    if m.cardRing <> invalid then m.cardRing.height = h
end sub

' SettingsDivider: white 0.06 across the card
sub ssDivider()
    ssLine(2)
    ssDrawRect(0, 1188, 2, "0xFFFFFF0F", 0)
end sub

' a card section's head: the 15sp SemiBold title and
' its optional 12sp help (17sp line height) under it
sub ssSectionHead(title as string, help as string)
    ssLine(36)
    ssText(title, 32, 1124, 15, "semibold", m.theme.text_primary, "left")
    if help <> ""
        n = ssWrapCount(help, 12, "regular", 1124)
        ssLine(n * 34 + 4)
        ssPara(help, 32, 1124, 12, 17, n, "regular", m.theme.text_secondary, 4)
    end if
end sub

' SettingsToggleRow: the label column (15sp SemiBold,
' the 12sp help at 17sp line height) and a Material
' switch at the right — 52x32dp, the checked track in
' accent with a white 24dp thumb, the unchecked track
' white 0.16 with a white 0.18 ring and a 16dp thumb.
' A disabled row is not a stop (the port's standing
' convention) and its switch draws dimmed, as
' Material's disabled switch does.
sub ssToggleRow(label as string, help as string, on as boolean, action as string, data as dynamic, enabled as boolean)
    helpLines = 0
    if help <> "" then helpLines = ssWrapCount(help, 12, "regular", 996)
    h = 92
    if helpLines > 0 then h = 96 + helpLines * 34
    ssLine(h)
    y = m.lines[m.lines.count() - 1].y
    grp = uiGroup(0, y)
    m.rowsGroup.appendChild(grp)
    fill = uiRound(0, 0, 1188, h, 24, "0x00000000")
    grp.appendChild(fill)
    lbl = uiLabel(label, 32, 28, 996, 36, 15, "semibold", m.theme.text_primary, "left")
    grp.appendChild(lbl)
    para = invalid
    if helpLines > 0
        para = uiParagraph(help, 32, 68, 996, 12, 17, helpLines, "regular", m.theme.text_secondary)
        grp.appendChild(para)
    end if
    swY = (h - 64) \ 2
    trackC = "0xFFFFFF29"
    if on then trackC = m.theme.accent
    track = uiRound(1052, swY, 104, 64, 32, trackC)
    grp.appendChild(track)
    trackRing = invalid
    if not on
        trackRing = uiRing(1052, swY, 104, 64, 32, 2, "0xFFFFFF2E")
        grp.appendChild(trackRing)
    end if
    if on
        thumb = uiRound(1104, swY + 8, 48, 48, 24, "0xFFFFFFFF")
    else
        thumb = uiRound(1068, swY + 16, 32, 32, 16, "0xFFFFFFFF")
    end if
    grp.appendChild(thumb)
    if not enabled
        track.opacity = track.opacity * 0.45
        thumb.opacity = thumb.opacity * 0.45
        if trackRing <> invalid then trackRing.opacity = trackRing.opacity * 0.45
        return
    end if
    ssStop(0, 1188, action, data)
    ssStopLook(fill, "0x00000000", invalid, "")
    ssStopPart(lbl, m.theme.text_primary, ssInk(), "color")
    if para <> invalid then ssStopPart(para, m.theme.text_secondary, ssSlate(), "color")
    focusTrack = thAlpha(m.theme.ink, "47")
    if on then focusTrack = ssInk()
    ssStopPart(track, trackC, focusTrack, "tint")
    if trackRing <> invalid then ssStopPart(trackRing, "0xFFFFFF2E", "0x00000000", "tint")
    thumbFocus = ssInk()
    if on then thumbFocus = "0xFFFFFFFF"
    ssStopPart(thumb, "0xFFFFFFFF", thumbFocus, "tint")
end sub

' flow rows of chip indices: pack widths into rows of
' availW with gap between chips
function ssFlowRows(widths as object, availW as integer, gap as integer) as object
    rows = []
    cur = []
    curW = 0
    for i = 0 to widths.count() - 1
        add = widths[i]
        if cur.count() > 0 then add = add + gap
        if cur.count() > 0 and curW + add > availW
            rows.Push(cur)
            cur = []
            curW = 0
            add = widths[i]
        end if
        cur.Push(i)
        curW = curW + add
    end for
    if cur.count() > 0 then rows.Push(cur)
    return rows
end function

' SegmentedPillRow: a black 0.3 container (r10, a
' white 0.08 ring, 4dp padding) of segments — the
' selected one accent 0.22 with an accent 0.55 ring
' and bold white text, the rest clear with TextSoft.
sub ssChipsSegmented(entries as object)
    widths = []
    for each e in entries
        widths.Push(uiTextWidth(e.label, 12, "semibold") + 48)
    end for
    rows = ssFlowRows(widths, 1108, 8)
    contH = rows.count() * 52 + (rows.count() - 1) * 8 + 16
    ssLine(contH)
    y = m.lines[m.lines.count() - 1].y
    m.rowsGroup.appendChild(uiRound(32, y, 1124, contH, 20, "0x0000004D"))
    m.rowsGroup.appendChild(uiRing(32, y, 1124, contH, 20, 2, "0xFFFFFF14"))
    ry = y + 8
    for each row in rows
        rx = 40
        for each i in row
            e = entries[i]
            fillC = "0x00000000"
            ringC = "0x00000000"
            tc = m.theme.text_soft
            wgt = "semibold"
            if e.active
                fillC = thAlpha(m.theme.accent, "38")
                ringC = thAlpha(m.theme.accent, "8C")
                tc = "0xFFFFFFFF"
                wgt = "bold"
            end if
            fill = uiRound(rx, ry, widths[i], 52, 14, fillC)
            m.rowsGroup.appendChild(fill)
            ring = uiRing(rx, ry, widths[i], 52, 14, 2, ringC)
            m.rowsGroup.appendChild(ring)
            lbl = uiLabel(e.label, rx, ry, widths[i], 52, 12, wgt, tc, "center")
            m.rowsGroup.appendChild(lbl)
            ssStop(rx, widths[i], e.action, e.data)
            ssStopLook(fill, fillC, ring, ringC)
            ssStopPart(lbl, tc, ssInk(), "color")
            rx = rx + widths[i] + 8
        end for
        ry = ry + 60
    end for
end sub

' one row of MomentChoicePublic pills at (x0, y) on
' the current line: r50 pills, the selected one
' accent 0.22 with an AccentLight ring, the rest
' white 0.06 with a white 0.12 ring; 13sp SemiBold
' white text either way
sub ssMomentChipsAt(entries as object, x0 as integer, y as integer)
    rx = x0
    for each e in entries
        w = uiTextWidth(e.label, 13, "semibold") + 56
        fillC = "0xFFFFFF0F"
        ringC = "0xFFFFFF1F"
        if e.active
            fillC = thAlpha(m.theme.accent, "38")
            ringC = m.theme.accent_light
        end if
        fill = uiRound(rx, y, w, 64, 32, fillC)
        m.rowsGroup.appendChild(fill)
        ring = uiRing(rx, y, w, 64, 32, 2, ringC)
        m.rowsGroup.appendChild(ring)
        lbl = uiLabel(e.label, rx, y, w, 64, 13, "semibold", "0xFFFFFFFF", "center")
        m.rowsGroup.appendChild(lbl)
        ssStop(rx, w, e.action, e.data)
        ssStopLook(fill, fillC, ring, ringC)
        ssStopPart(lbl, "0xFFFFFFFF", ssInk(), "color")
        rx = rx + w + 16
    end for
end sub

' MomentChoicePublic pills in flow (the social card)
sub ssChipsMoment(entries as object)
    widths = []
    for each e in entries
        widths.Push(uiTextWidth(e.label, 13, "semibold") + 56)
    end for
    rows = ssFlowRows(widths, 1124, 16)
    for r = 0 to rows.count() - 1
        if r > 0 then ssLine(16)
        ssLine(64)
        y = m.lines[m.lines.count() - 1].y
        rowEntries = []
        for each i in rows[r]
            rowEntries.Push(entries[i])
        end for
        ssMomentChipsAt(rowEntries, 32, y)
    end for
end sub

' the era / break-style pills: the active one solid
' accent with OnAccent text, the rest white 0.08 with
' white text; 12sp Bold. A disabled set (a non-admin,
' or a save in flight) draws without stops, as
' Android's disabled clickables draw.
sub ssChipsEra(entries as object, enabled as boolean)
    widths = []
    for each e in entries
        widths.Push(uiTextWidth(e.label, 12, "bold") + 48)
    end for
    rows = ssFlowRows(widths, 1124, 16)
    for r = 0 to rows.count() - 1
        if r > 0 then ssLine(16)
        ssLine(52)
        y = m.lines[m.lines.count() - 1].y
        rx = 32
        for each i in rows[r]
            e = entries[i]
            fillC = "0xFFFFFF14"
            tc = m.theme.text_primary
            if e.active
                fillC = m.theme.accent
                tc = m.theme.on_accent
            end if
            fill = uiRound(rx, y, widths[i], 52, 26, fillC)
            m.rowsGroup.appendChild(fill)
            lbl = uiLabel(e.label, rx, y, widths[i], 52, 12, "bold", tc, "center")
            m.rowsGroup.appendChild(lbl)
            if enabled
                ssStop(rx, widths[i], e.action, e.data)
                ssStopLook(fill, fillC, invalid, "")
                ssStopPart(lbl, tc, ssInk(), "color")
            end if
            rx = rx + widths[i] + 16
        end for
    end for
end sub

' the music-visual pills:
' the selected one accent 0.28 (visuals 0.18) with an
' accent 0.6 ring and white text, the rest white 0.04
' with a Line ring and TextSoft; 13sp SemiBold
sub ssChipsRound(entries as object, visual as boolean)
    widths = []
    for each e in entries
        widths.Push(uiTextWidth(e.label, 13, "semibold") + 56)
    end for
    rows = ssFlowRows(widths, 1124, 16)
    for r = 0 to rows.count() - 1
        if r > 0 then ssLine(16)
        ssLine(56)
        y = m.lines[m.lines.count() - 1].y
        rx = 32
        for each i in rows[r]
            e = entries[i]
            fillC = "0xFFFFFF0A"
            ringC = m.theme.line
            tc = m.theme.text_soft
            if e.active
                fillC = thAlpha(m.theme.accent, "47")
                if visual then fillC = thAlpha(m.theme.accent, "2E")
                ringC = thAlpha(m.theme.accent, "99")
                tc = "0xFFFFFFFF"
            end if
            fill = uiRound(rx, y, widths[i], 56, 28, fillC)
            m.rowsGroup.appendChild(fill)
            ring = uiRing(rx, y, widths[i], 56, 28, 2, ringC)
            m.rowsGroup.appendChild(ring)
            lbl = uiLabel(e.label, rx, y, widths[i], 56, 13, "semibold", tc, "center")
            m.rowsGroup.appendChild(lbl)
            ssStop(rx, widths[i], e.action, e.data)
            ssStopLook(fill, fillC, ring, ringC)
            ssStopPart(lbl, tc, ssInk(), "color")
            rx = rx + widths[i] + 16
        end for
    end for
end sub

' the accent swatch chips: a pill with the swatch's
' own 16dp dot (a check in OnAccent on it when
' selected) and its label; selected wears the
' swatch's accent at 0.22 with a 1.5dp ring in the
' swatch's light, idle is white 0.05 with a Line ring
sub ssChipsSwatches(entries as object)
    widths = []
    for each e in entries
        wgt = "medium"
        if e.active then wgt = "bold"
        widths.Push(22 + 32 + 14 + uiTextWidth(e.label, 12, wgt) + 22)
    end for
    rows = ssFlowRows(widths, 1124, 20)
    for r = 0 to rows.count() - 1
        if r > 0 then ssLine(20)
        ssLine(60)
        y = m.lines[m.lines.count() - 1].y
        rx = 32
        for each i in rows[r]
            e = entries[i]
            sw = e.sw
            fillC = "0xFFFFFF0D"
            ringC = m.theme.line
            ringT = 2
            tc = m.theme.text_soft
            wgt = "medium"
            if e.active
                fillC = thAlpha(sw.accent, "38")
                ringC = sw.light
                ringT = 3
                tc = "0xFFFFFFFF"
                wgt = "bold"
            end if
            fill = uiRound(rx, y, widths[i], 60, 30, fillC)
            m.rowsGroup.appendChild(fill)
            ring = uiRing(rx, y, widths[i], 60, 30, ringT, ringC)
            m.rowsGroup.appendChild(ring)
            m.rowsGroup.appendChild(uiRound(rx + 22, y + 14, 32, 32, 16, sw.accent))
            if e.active
                m.rowsGroup.appendChild(uiIcon("check", rx + 27, y + 19, 22, sw.onAccent))
            end if
            lbl = uiLabel(e.label, rx + 68, y, widths[i] - 90, 60, 12, wgt, tc, "left")
            m.rowsGroup.appendChild(lbl)
            ssStop(rx, widths[i], e.action, e.data)
            ssStopLook(fill, fillC, ring, ringC)
            ssStopPart(lbl, tc, ssInk(), "color")
            rx = rx + widths[i] + 20
        end for
    end for
end sub

' the canvas chips: the swatch chip's shape with the
' canvas' panelSolid as the dot (a white 0.3 ring on
' it, a white check when selected); selected wears
' white 0.14 with an AccentLight 1.5dp ring
sub ssChipsCanvases(entries as object)
    widths = []
    for each e in entries
        wgt = "medium"
        if e.active then wgt = "semibold"
        widths.Push(22 + 32 + 14 + uiTextWidth(e.label, 13, wgt) + 22)
    end for
    rows = ssFlowRows(widths, 1124, 20)
    for r = 0 to rows.count() - 1
        if r > 0 then ssLine(20)
        ssLine(60)
        y = m.lines[m.lines.count() - 1].y
        rx = 32
        for each i in rows[r]
            e = entries[i]
            cv = e.cv
            fillC = "0xFFFFFF0D"
            ringC = m.theme.line
            ringT = 2
            tc = m.theme.text_soft
            wgt = "medium"
            if e.active
                fillC = "0xFFFFFF24"
                ringC = m.theme.accent_light
                ringT = 3
                tc = "0xFFFFFFFF"
                wgt = "semibold"
            end if
            fill = uiRound(rx, y, widths[i], 60, 30, fillC)
            m.rowsGroup.appendChild(fill)
            ring = uiRing(rx, y, widths[i], 60, 30, ringT, ringC)
            m.rowsGroup.appendChild(ring)
            m.rowsGroup.appendChild(uiRound(rx + 22, y + 14, 32, 32, 16, cv.panelSolid))
            m.rowsGroup.appendChild(uiRing(rx + 22, y + 14, 32, 32, 16, 2, "0xFFFFFF4D"))
            if e.active
                m.rowsGroup.appendChild(uiIcon("check", rx + 27, y + 19, 22, "0xFFFFFFFF"))
            end if
            lbl = uiLabel(e.label, rx + 68, y, widths[i] - 90, 60, 13, wgt, tc, "left")
            m.rowsGroup.appendChild(lbl)
            ssStop(rx, widths[i], e.action, e.data)
            ssStopLook(fill, fillC, ring, ringC)
            ssStopPart(lbl, tc, ssInk(), "color")
            rx = rx + widths[i] + 20
        end for
    end for
end sub

' the video-quality option cards: r10 boxes with the
' 13sp Bold label over the 11sp detail; selected
' wears accent 0.16 with an accent 0.6 ring and its
' detail lifts to TextSoft
sub ssChipsQuality(entries as object)
    widths = []
    for each e in entries
        w = uiTextWidth(e.label, 13, "bold")
        dw = uiTextWidth(e.detail, 11, "regular")
        if dw > w then w = dw
        widths.Push(w + 48)
    end for
    rows = ssFlowRows(widths, 1124, 16)
    for r = 0 to rows.count() - 1
        if r > 0 then ssLine(16)
        ssLine(93)
        y = m.lines[m.lines.count() - 1].y
        rx = 32
        for each i in rows[r]
            e = entries[i]
            fillC = "0xFFFFFF09"
            ringC = m.theme.line
            dc = m.theme.text_secondary
            if e.active
                fillC = thAlpha(m.theme.accent, "29")
                ringC = thAlpha(m.theme.accent, "99")
                dc = m.theme.text_soft
            end if
            fill = uiRound(rx, y, widths[i], 93, 20, fillC)
            m.rowsGroup.appendChild(fill)
            ring = uiRing(rx, y, widths[i], 93, 20, 2, ringC)
            m.rowsGroup.appendChild(ring)
            lbl = uiLabel(e.label, rx + 24, y + 16, widths[i] - 48, 32, 13, "bold", "0xFFFFFFFF", "left")
            m.rowsGroup.appendChild(lbl)
            det = uiLabel(e.detail, rx + 24, y + 50, widths[i] - 48, 28, 11, "regular", dc, "left")
            m.rowsGroup.appendChild(det)
            ssStop(rx, widths[i], e.action, e.data)
            ssStopLook(fill, fillC, ring, ringC)
            ssStopPart(lbl, "0xFFFFFFFF", ssInk(), "color")
            ssStopPart(det, dc, ssSlate(), "color")
            rx = rx + widths[i] + 16
        end for
    end for
end sub

' an Android OutlinedButton: a pill with a LineStrong
' ring and 12sp SemiBold text, on the current line at
' (x, y); returns its measured width. A disabled
' button draws dimmed and takes no stop.
function ssButtonAt(x as integer, y as integer, label as string, action as string, data as dynamic, textRest as string, enabled as boolean) as integer
    w = uiTextWidth(label, 12, "semibold") + 72
    fill = uiRound(x, y, w, 72, 36, "0x00000000")
    m.rowsGroup.appendChild(fill)
    ring = uiRing(x, y, w, 72, 36, 2, m.theme.line_strong)
    m.rowsGroup.appendChild(ring)
    lbl = uiLabel(label, x, y, w, 72, 12, "semibold", textRest, "center")
    m.rowsGroup.appendChild(lbl)
    if enabled
        ssStop(x, w, action, data)
        ssStopLook(fill, "0x00000000", ring, m.theme.line_strong)
        ssStopPart(lbl, textRest, ssInk(), "color")
    else
        ring.opacity = ring.opacity * 0.38
        lbl.opacity = 0.38
    end if
    return w
end function

' ------------------------------------------------------------ PLAYBACK

' SignInSettings.kt: how the app opens on this Roku
sub buildSignIn()
    auto = dpAutoSignIn(m.lookupId)
    noPin = m.profileId <> "" and dpPinSkippedFor(m.lookupId) = m.profileId
    ssCardStart("person", "Opening the app", "THIS SCREEN", "Who the app opens as on this device.")
    ssToggleRow("Sign in automatically", "Opens as the last profile used here instead of asking who's watching. A profile with a PIN still asks for it.", auto, "autosignin", invalid, true)
    if auto and (m.profileNeeds <> "" or noPin)
        code = "PIN"
        if m.profileNeeds = "password" then code = "password"
        ssDivider()
        ssToggleRow("Don't ask for " + m.profileName + "'s " + code + " here", "Anyone who opens the app on this device gets in as " + m.profileName + ".", noPin, "skippin", invalid, true)
    end if
    ssCardEnd()
end sub

sub settleSignInProfiles(task as object)
    if task.outcome <> "success" then return
    me = pfProfileById(pfParseSwitchProfiles(task.data), m.profileId)
    if me = invalid then return
    m.profileNeeds = me.needs
    ' one set or taken off since the last sign-in: the next launch knows
    openId = ""
    if me.needs = "" then openId = me.idStr
    dpSetOpenProfile(m.lookupId, openId)
    if m.category = "playback" and me.needs <> "" then rebuildLines()
end sub

sub buildPlayback()
    s = m.settings
    buildSignIn()
    ssLine(32)
    ssCardStart("play_arrow", "Playback & profile", "ALL SCREENS", "Synced with your SoulSync profile.")
    ' the accent picker (Playback & profile's first
    ' section): the swatches, then the canvases beside
    ' them when the server knows the setting
    ssLine(28)
    ssSectionHead("Accent color", "Personalize your profile's highlight color across all screens.")
    ssLine(20)
    entries = []
    for each sw in thAccentSwatches()
        entries.Push({ label: sw.label, action: "accent", data: sw.id, active: lcase(s.accent_color) = sw.id, sw: sw })
    end for
    ssChipsSwatches(entries)
    if s.canvas_theme <> invalid
        ssLine(12)
        ssSectionHead("Background", "")
        ssLine(20)
        entries = []
        for each cv in thCanvases()
            entries.Push({ label: cv.label, action: "canvas", data: cv.id, active: lcase(s.canvas_theme) = cv.id, cv: cv })
        end for
        ssChipsCanvases(entries)
    end if
    ssLine(28)
    ssDivider()
    ssToggleRow("Share what I'm playing", "Show your live session on Watching now so others can join you.", s.share_activity, "profiletoggle", "share_activity", true)
    ssDivider()
    ssToggleRow("Autoplay next episode", "Start the next episode, or the channel's next YouTube video, by itself when one finishes. Off, the up next card waits for a press.", s.autoplay_next, "profiletoggle", "autoplay_next", true)
    if s.ask_resume <> invalid
        ssDivider()
        ssToggleRow("Ask to resume or start over", "Each time you start something you're partway through, pick Resume or Start over.", s.ask_resume, "profiletoggle", "ask_resume", true)
    end if
    if s.video_loudness <> invalid
        ssDivider()
        ssToggleRow("Level video loudness", "Very quiet films and very loud videos play at one level, once they've been measured. Dolby for a receiver stays as it is.", s.video_loudness, "profiletoggle", "video_loudness", true)
    end if
    if s.keep_music_going <> invalid
        ssDivider()
        ssToggleRow("Keep the music going", "When your queue runs out, go on with songs like the ones you just heard.", s.keep_music_going, "profiletoggle", "keep_music_going", true)
    end if
    if s.play_missing_songs <> invalid and m.missingOpen
        ssDivider()
        ssToggleRow("Play songs you don't have", "Songs of an album, playlist or mix that aren't in your library are found online and played. Some are only a 30 second clip.", s.play_missing_songs, "profiletoggle", "play_missing_songs", true)
    end if
    ssDivider()
    ' intros, recaps and credits: a 15sp title, the
    ' 13sp explainer, and a MomentChoice row per moment
    ' (the moment's name in a 64dp column at the left)
    ssLine(28)
    ssLine(36)
    ssText("Intros, recaps and credits", 32, 1124, 15, "semibold", m.theme.text_primary, "left")
    introBody = "Ask shows a Skip button. Skip does it on its own after three seconds, with a way back. The first intro of a sitting always plays."
    bn = ssWrapCount(introBody, 13, "regular", 1124)
    ssLine(bn * 32 + 24)
    ssPara(introBody, 32, 1124, 13, 16, bn, "regular", m.theme.text_secondary, 24)
    moments = [
        { label: "Intro", entries: skipEntries(s.skip_intro, "skip_intro") },
        { label: "Recap", entries: skipEntries(s.skip_recap, "skip_recap") },
        { label: "Credits", entries: skipEntries(s.skip_credits, "skip_credits") }
    ]
    for each mo in moments
        ssLine(24)
        ssLine(64)
        y = m.lines[m.lines.count() - 1].y
        ssText(mo.label, 32, 128, 14, "regular", m.theme.text_soft, "left")
        ssMomentChipsAt(mo.entries, 160, y)
    end for
    ssLine(28)
    ssDivider()
    ' still watching check
    ssLine(28)
    ssSectionHead("Still watching check", "Pause and ask after consecutive episodes with no activity.")
    ssLine(20)
    entries = []
    for each n in stAskAfterOptions()
        entries.Push({ label: stAskAfterLabel(n), action: "askafter", data: n, active: s.still_watching_after = n })
    end for
    ssChipsSegmented(entries)
    ssLine(28)
    if m.saveError <> ""
        ssDivider()
        ssLine(48)
        ssText(m.saveError, 32, 1124, 12, "semibold", m.theme.danger, "left")
    end if
    ssCardEnd()
    ssLine(32)
    ' Video & display (this screen)
    ssCardStart("tv", "Video & display", "THIS SCREEN", "Tailored for this phone, tablet, or TV.")
    ssLine(28)
    ssSectionHead("Video quality", "Lower plays smoother on slow connections. Original plays directly whenever possible.")
    ssLine(20)
    entries = []
    for each q in dpQualities()
        entries.Push({ label: q.label, detail: q.detail, action: "vquality", data: q.id, active: m.devicePrefs.video_quality = q.id })
    end for
    ssChipsQuality(entries)
    ssLine(28)
    ssDivider()
    ssLine(28)
    ssSectionHead("Picture shape", dpFitDetail(m.devicePrefs.picture_fit))
    ssLine(20)
    entries = []
    for each f in dpFits()
        entries.Push({ label: f.label, action: "fit", data: f.id, active: m.devicePrefs.picture_fit = f.id })
    end for
    ssChipsSegmented(entries)
    ssLine(28)
    ssDivider()
    ssLine(28)
    ssSectionHead("Screen brightness", "Dims the video picture for watching in the dark.")
    ssLine(20)
    entries = []
    current = dpBrightnessStepFor(m.devicePrefs.brightness)
    for each stp in dpBrightnessSteps()
        entries.Push({ label: dpBrightnessLabel(stp), action: "brightness", data: stp, active: stp = current })
    end for
    ssChipsSegmented(entries)
    ssLine(28)
    ssDivider()
    ssLine(28)
    ssSectionHead("Even sound", "Holds loud scenes down and brings quiet ones up while you watch. Night does it harder. Films come in stereo or 5.1 then, without Dolby.")
    ssLine(20)
    entries = []
    for each e in dpEvens()
        entries.Push({ label: e.label, action: "filmeven", data: e.id, active: m.devicePrefs.film_even = e.id })
    end for
    ssChipsSegmented(entries)
    ssLine(28)
    ssDivider()
    ssToggleRow("Clear voices", "Speech up, music and effects down. Helps most with films in surround.", m.devicePrefs.film_voices, "devicetoggle", "film_voices", true)
    ssDivider()
    ssToggleRow("Background trailers", "Automatically play muted trailers behind movie and show detail pages.", m.devicePrefs.background_trailers, "devicetoggle", "background_trailers", true)
    ssDivider()
    ssToggleRow("Home previews", "Rest on a title on Home and a muted clip plays: where you left off, Previously, or the trailer.", m.devicePrefs.home_previews, "devicetoggle", "home_previews", true)
    ssCardEnd()
end sub

function skipEntries(current as string, key as string) as object
    entries = []
    for each o in stSkipOptions()
        entries.Push({ label: o.label, action: "skipchoice", data: { key: key, value: o.id }, active: current = o.id })
    end for
    return entries
end function

' ------------------------------------------------------------ DISPLAY

sub buildDisplay()
    s = m.settings
    ssCardStart("tv", "Poster cards", "ALL SCREENS", "Choose which badges and metadata appear on movie and TV cards.")
    ssToggleRow("Show movie ratings", "Display the star rating pill on movie poster cards.", s.show_movie_ratings, "profiletoggle", "show_movie_ratings", true)
    ssDivider()
    ssToggleRow("Show episode count on TV shows", "Display the episode count on TV show poster cards.", s.show_tv_episode_count, "profiletoggle", "show_tv_episode_count", true)
    ssDivider()
    ssToggleRow("Show release year on cards", "Display the release year beneath movie and TV posters.", s.show_year_on_cards, "profiletoggle", "show_year_on_cards", true)
    ssDivider()
    ssToggleRow("Show badges on episode cards", "Resolution, runtime and rating on episode cards. Off, a card shows only its number.", s.show_episode_badges, "profiletoggle", "show_episode_badges", true)
    if s.show_youtube_titles <> invalid
        ssDivider()
        ssToggleRow("Show titles on YouTube cards", "The channel and the video's title over the bottom of YouTube cards, where the picture alone doesn't say which video it is.", s.show_youtube_titles, "profiletoggle", "show_youtube_titles", true)
    end if
    ssCardEnd()
    ssLine(32)
    ssCardStart("music_note", "Music & home", "THIS SCREEN", "The equalizer, what Now Playing shows, and your home dashboard.")
    ' the equalizer row opens the sheet (see header):
    ' its help carries the state, a chevron at the right
    ssLine(122)
    y = m.lines[m.lines.count() - 1].y
    fill = uiRound(0, y, 1188, 122, 24, "0x00000000")
    m.rowsGroup.appendChild(fill)
    eqLbl = uiLabel("Equalizer", 32, y + 24, 900, 36, 15, "semibold", m.theme.text_primary, "left")
    m.rowsGroup.appendChild(eqLbl)
    eqHelp = "Off. Presets like Bass boost, Vocal and Late night, your own curve, and even loudness."
    if m.devicePrefs.eq_enabled
        t = pbEqLabel(m.devicePrefs)
        p = instr(1, t, "·")
        if p > 0 then t = mid(t, p + 2)
        eqHelp = t + " is on"
        if m.devicePrefs.even_loudness then eqHelp = t + " and even loudness are on"
    else if m.devicePrefs.even_loudness
        eqHelp = "Even loudness is on"
    end if
    eqHlp = uiLabel(eqHelp, 32, y + 64, 900, 34, 12, "regular", m.theme.text_secondary, "left")
    m.rowsGroup.appendChild(eqHlp)
    eqChv = uiIcon("chevron_right", 1112, y + 39, 44, m.theme.text_secondary)
    m.rowsGroup.appendChild(eqChv)
    ssStop(0, 1188, "eqopen", invalid)
    ssStopLook(fill, "0x00000000", invalid, "")
    ssStopPart(eqLbl, m.theme.text_primary, ssInk(), "color")
    ssStopPart(eqHlp, m.theme.text_secondary, ssSlate(), "color")
    ssStopPart(eqChv, m.theme.text_secondary, ssInk(), "tint")
    sizes = dpSongSizes(m.songKbps)
    if sizes.count() > 0
        ssDivider()
        ssLine(28)
        ssSectionHead("Music quality", "A smaller copy is made by your server, for a slow connection or one that counts what you use. From the next song on.")
        ssLine(20)
        entries = []
        for each z in sizes
            entries.Push({ label: z.label, detail: z.detail, action: "songsize", data: z.id, active: m.devicePrefs.song_kbps = z.id })
        end for
        ssChipsQuality(entries)
        ssLine(28)
    end if
    ssDivider()
    ssLine(28)
    ssSectionHead("Music visuals", "What Now Playing shows: the cover, or a picture that moves with the song.")
    ssLine(20)
    entries = []
    for each v in pbMusicVisuals()
        entries.Push({ label: v.label, action: "visual", data: v.id, active: m.devicePrefs.music_visual = v.id })
    end for
    ssChipsRound(entries, true)
    ssLine(28)
    ssDivider()
    ' home dashboard layout: the words at the left, the
    ' Customize pill (accent 0.16, an accent 0.45 ring,
    ' the home icon and a chevron in AccentLight) at
    ' the right — the pill is the stop
    ssLine(130)
    y = m.lines[m.lines.count() - 1].y
    ssTextAt("Home dashboard layout", 32, 760, 15, "semibold", m.theme.text_primary, "left", 28, 36)
    ssTextAt("Show, hide, reorder, and restyle your home rails.", 32, 760, 12, "regular", m.theme.text_secondary, "left", 68, 34)
    pw = 28 + 32 + 8 + uiTextWidth("Customize", 13, "bold") + 8 + 32 + 28
    px = 1188 - 32 - pw
    py = y + 33
    fill = uiRound(px, py, pw, 64, 32, thAlpha(m.theme.accent, "29"))
    m.rowsGroup.appendChild(fill)
    ring = uiRing(px, py, pw, 64, 32, 2, thAlpha(m.theme.accent, "73"))
    m.rowsGroup.appendChild(ring)
    ic1 = uiIcon("home", px + 28, py + 16, 32, m.theme.accent_light)
    m.rowsGroup.appendChild(ic1)
    clbl = uiLabel("Customize", px + 68, py, pw - 128, 64, 13, "bold", m.theme.accent_light, "left")
    m.rowsGroup.appendChild(clbl)
    ic2 = uiIcon("chevron_right", px + pw - 60, py + 16, 32, m.theme.accent_light)
    m.rowsGroup.appendChild(ic2)
    ssStop(px, pw, "customize", invalid)
    ssStopLook(fill, thAlpha(m.theme.accent, "29"), ring, thAlpha(m.theme.accent, "73"))
    ssStopPart(ic1, m.theme.accent_light, ssInk(), "tint")
    ssStopPart(clbl, m.theme.accent_light, ssInk(), "color")
    ssStopPart(ic2, m.theme.accent_light, ssInk(), "tint")
    if cyHere() then buildSaverRows()
    ssCardEnd()
end sub

' the screensaver (android's Settings: Screensaver): how long before
' soul city starts itself, its sound, and a way to start it now
sub buildSaverRows()
    ssDivider()
    ssLine(28)
    ssSectionHead("Screensaver", "Soul City starts after a quiet while, never over a video. Any button wakes it. To see it with the app closed, pick SoulSync in Roku Settings, Theme, Screensavers.")
    ssLine(20)
    entries = []
    for each n in cyIdleChoices()
        lbl = "Off"
        if n > 0 then lbl = iplIntStr(n) + " min"
        entries.Push({ label: lbl, action: "saveridle", data: n, active: m.devicePrefs.saver_idle = n })
    end for
    ssChipsRound(entries, false)
    ssLine(28)
    ssDivider()
    ssToggleRow("Screensaver sound", "Soul City's own quiet music, only while nothing else is playing.", m.devicePrefs.saver_audio, "devicetoggle", "saver_audio", true)
    ssDivider()
    ssLine(20)
    ssLine(76)
    by = m.lines[m.lines.count() - 1].y + 2
    ssButtonAt(32, by, "Start screensaver", "saverstart", invalid, m.theme.text_primary, true)
    ssLine(20)
end sub

' ------------------------------------------------------------ SUBTITLES

sub buildLanguages()
    s = m.settings
    if s.audio_language = invalid or m.languages.Count() = 0 then return
    ssCardStart("subtitles", "Languages", "ALL SCREENS", "Synced with your SoulSync profile.")
    ssLine(28)
    ssSectionHead("Audio language", "Films and shows start in it when the file has it. Pick another track while you watch, and that film or show keeps yours.")
    ssLine(20)
    ssChipsRound(langEntries("audio_language", hmPrimStr(s.audio_language), "As the file has it"), false)
    ssLine(28)
    ssDivider()
    ssLine(28)
    mode = hmPrimStr(s.subtitles)
    ssSectionHead("Subtitles", stSubtitleModeHelp(mode))
    ssLine(20)
    entries = []
    for each o in stSubtitleModes()
        entries.Push({ label: o.label, action: "language", data: { key: "subtitles", value: o.id }, active: mode = o.id })
    end for
    ssChipsSegmented(entries)
    ssLine(28)
    ssDivider()
    ssLine(28)
    ssSectionHead("Subtitle language", "The language you read them in.")
    ssLine(20)
    ssChipsRound(langEntries("subtitle_language", hmPrimStr(s.subtitle_language), ""), false)
    ssLine(28)
    if m.saveError <> ""
        ssDivider()
        ssLine(48)
        ssText(m.saveError, 32, 1124, 12, "semibold", m.theme.danger, "left")
    end if
    ssCardEnd()
    ssLine(32)
end sub

function langEntries(key as string, picked as string, file as string) as object
    entries = []
    for each c in stLangChips(m.languages, picked, m.langOpen = key, file)
        entries.Push({ label: c.label, action: "language", data: { key: key, value: c.data }, active: c.active })
    end for
    return entries
end function

sub buildSubtitles()
    buildLanguages()
    ssCardStart("subtitles", "Subtitles", "THIS SCREEN", "Preview updates live as you adjust.")
    ' the live preview (flat panel — see the header
    ' divergence): the sample line at the size's own
    ' size, on its dark backing box when that's on
    ssLine(256)
    y = m.lines[m.lines.count() - 1].y
    m.rowsGroup.appendChild(uiRound(32, y + 24, 1124, 208, 24, m.theme.panel_solid))
    m.rowsGroup.appendChild(uiRing(32, y + 24, 1124, 208, 24, 2, m.theme.line))
    sp = 16.0
    if m.devicePrefs.subtitle_size = "small" then sp = 13.0
    if m.devicePrefs.subtitle_size = "large" then sp = 19.0
    sample = "The night is darkest just before the dawn."
    tw = uiTextWidth(sample, sp, "semibold")
    lineH = int(sp * 2 * 1.2 + 0.5)
    panelBottom = y + 232
    if m.devicePrefs.subtitle_box
        bw = tw + 40
        bh = lineH + 16
        bx = (1188 - bw) \ 2
        by = panelBottom - 24 - bh
        m.rowsGroup.appendChild(uiRound(bx, by, bw, bh, 12, "0x000000BF"))
        m.rowsGroup.appendChild(uiLabel(sample, bx, by + 8, bw, lineH, sp, "semibold", "0xFFFFFFFF", "center"))
    else
        m.rowsGroup.appendChild(uiLabel(sample, 32, panelBottom - 24 - lineH, 1124, lineH, sp, "semibold", "0xFFFFFFFF", "center"))
    end if
    ssLine(20)
    ssLine(36)
    ssText("Subtitle size", 32, 1124, 15, "semibold", m.theme.text_primary, "left")
    ssLine(20)
    entries = []
    for each sz in dpSubtitleSizes()
        entries.Push({ label: sz.label, action: "subsize", data: sz.id, active: m.devicePrefs.subtitle_size = sz.id })
    end for
    ssChipsSegmented(entries)
    ssLine(20)
    ssDivider()
    ssToggleRow("Dark backing box", "Improves contrast over bright scenes.", m.devicePrefs.subtitle_box, "devicetoggle", "subtitle_box", true)
    ssCardEnd()
end sub

' ------------------------------------------------------------ LIVE TV

sub buildLiveTv()
    ssCardStart("tv", "Retro commercial breaks", "SERVER-WIDE", "Shared broadcast commercial breaks built directly into the Live Guide clock so every viewer stays 100% in sync.")
    cfg = m.commercials
    if cfg = invalid
        ssLine(76)
        ssText(liveWaits("commercials"), 32, 1124, 13, "regular", m.theme.text_secondary, "left")
    else
        isAdmin = cfg.canEdit
        ' the toggle's help IS the status hint (the card
        ' shows it once, under the toggle's label)
        hint = stCommercialsHint(m.commNote, cfg.status, isAdmin, m.commWarming)
        ssToggleRow("Include retro commercials in Live Guide", hint, cfg.enabled, "commtoggle", invalid, isAdmin and not m.commSaving)
        if cfg.enabled
            ssDivider()
            canEdit = isAdmin and not m.commSaving
            ssLine(24)
            ssLine(34)
            ssText("Commercial era", 32, 1124, 14, "semibold", m.theme.text_primary, "left")
            ssLine(20)
            entries = []
            for each e in stEraOptions()
                entries.Push({ label: e.label, action: "commera", data: e.id, active: cfg.era = e.id })
            end for
            ssChipsEra(entries, canEdit)
            ssLine(20)
            ssLine(34)
            ssText("Break style", 32, 1124, 14, "semibold", m.theme.text_primary, "left")
            ssLine(20)
            entries = []
            for each mo in stModeOptions()
                entries.Push({ label: mo.label, action: "commmode", data: mo.id, active: cfg.mode = mo.id })
            end for
            ssChipsEra(entries, canEdit)
            if isAdmin
                ssLine(20)
                ssLine(76)
                by = m.lines[m.lines.count() - 1].y + 2
                fetchLabel = "Fetch spots now"
                if m.commWarming or cfg.status.warming then fetchLabel = "Fetching spots…"
                fw = ssButtonAt(32, by, fetchLabel, "commwarm", invalid, m.theme.text_primary, true)
                clearLabel = "Clear cache"
                if m.commClearing then clearLabel = "Clearing…"
                clearEnabled = (not m.commClearing) and cfg.status.cachedCount > 0
                ssButtonAt(32 + fw + 16, by, clearLabel, "commclear", invalid, m.theme.text_primary, clearEnabled)
            end if
            ssLine(24)
        end if
        if m.commError <> ""
            ssLine(48)
            ssText(m.commError, 32, 1124, 12, "semibold", m.theme.danger, "left")
        end if
    end if
    ssCardEnd()
    ssLine(32)
    ssCardStart("tv", "Reported media issues", issuesBadge(), "Broken files, audio/sync issues, or bad metadata flagged from movies, episodes, YouTube, music, podcasts, and audiobooks.")
    iss = m.issues
    if iss = invalid
        ssLine(76)
        ssText(liveWaits("issues"), 32, 1124, 13, "regular", m.theme.text_secondary, "left")
    else if iss.issues.count() = 0
        emptyText = "No reported media issues yet. A movie, a season and an episode have Report issue in their … menu."
        en = ssWrapCount(emptyText, 13, "regular", 1124)
        ssLine(24 + en * 32 + 24)
        ssPara(emptyText, 32, 1124, 13, 16, en, "regular", m.theme.text_secondary, 24)
    else
        shown = 0
        for each issue in iss.issues
            if shown >= 20 then exit for
            shown = shown + 1
            ssLine(20)
            ssIssueCard(issue, iss.canManage)
        end for
        ssLine(20)
    end if
    ssCardEnd()
end sub

' it loads, or it didn't: then it's asked again on the next visit
function liveWaits(what as string) as string
    if m.liveFailed.DoesExist(what) then return "Your server didn't answer. Come back to this page to ask again."
    return "Loading…"
end function

' one reported issue: a mini-card (white 0.04, a
' white 0.10 ring, r12) — the title with its status
' chip, the meta line in AccentLight, the note, the
' file path, and the admin's Resolve / Dismiss
' buttons on open issues they can manage
sub ssIssueCard(issue as object, canManage as boolean)
    noteLines = 0
    if issue.note <> "" then noteLines = ssWrapCount(issue.note, 12.5, "regular", 1036)
    h = 24 + 34 + 12 + 28
    if noteLines > 0 then h = h + 12 + noteLines * 30
    if issue.filePath <> "" then h = h + 12 + 26
    if canManage and issue.status = "open" then h = h + 20 + 72
    h = h + 24
    ssLine(h)
    y = m.lines[m.lines.count() - 1].y
    m.rowsGroup.appendChild(uiRound(28, y, 1132, h, 24, "0xFFFFFF0A"))
    m.rowsGroup.appendChild(uiRing(28, y, 1132, h, 24, 2, "0xFFFFFF1A"))
    chipText = ucase(issue.status)
    chipW = uiTextWidth(chipText, 10, "bold") + 32
    chipX = 28 + 1132 - 24 - chipW
    chipBg = "0x2ECC7128"
    chipFg = "0x8FF0B3FF"
    if issue.status = "open"
        chipBg = "0xFFA5002E"
        chipFg = "0xFFD180FF"
    end if
    m.rowsGroup.appendChild(uiLabel(issue.title, 52, y + 24, chipX - 16 - 52, 34, 14, "semibold", m.theme.text_primary, "left"))
    m.rowsGroup.appendChild(uiRound(chipX, y + 27, chipW, 28, 14, chipBg))
    m.rowsGroup.appendChild(uiLabel(chipText, chipX, y + 27, chipW, 28, 10, "bold", chipFg, "center"))
    m.rowsGroup.appendChild(uiLabel(stIssueMeta(issue), 52, y + 70, 1084, 28, 11.5, "medium", m.theme.accent_light, "left"))
    cy = y + 98
    if noteLines > 0
        cy = cy + 12
        para = uiParagraph(issue.note, 52, cy, 1036, 12.5, 15.5, noteLines, "regular", "0xD0D6E4FF")
        m.rowsGroup.appendChild(para)
        cy = cy + noteLines * 30
    end if
    if issue.filePath <> ""
        cy = cy + 12
        m.rowsGroup.appendChild(uiLabel(issue.filePath, 52, cy, 1084, 26, 11, "regular", m.theme.text_soft, "left"))
        cy = cy + 26
    end if
    if canManage and issue.status = "open"
        cy = cy + 20
        rw = ssButtonAt(52, cy, "Resolve", "issueresolve", issue, m.theme.text_primary, true)
        ssButtonAt(52 + rw + 16, cy, "Dismiss", "issuedismiss", issue, m.theme.text_secondary, true)
    end if
end sub

function issuesBadge() as string
    iss = m.issues
    if iss = invalid then return ""
    if iss.openCount > 0 then return iplIntStr(iss.openCount) + " OPEN"
    if iss.canManage then return "ADMIN QUEUE"
    return "MY REPORTS"
end function

' ------------------------------------------------------------ NOTIFICATIONS

' a sub-block under a toggle row: the 12sp secondary
' label and its segmented row (NotificationsUi's
' "Time of day" / "From" / "Until" columns)
sub ssNotifSubBlock(labelText as string, entries as object)
    ssLine(30)
    ssText(labelText, 32, 1124, 12, "regular", m.theme.text_secondary, "left")
    ssLine(12)
    ssChipsSegmented(entries)
    ssLine(28)
end sub

function ssTimeEntries(options as object, current as string, key as string) as object
    entries = []
    for each t in stWithCurrent(options, current)
        entries.Push({ label: t, action: "notiftime", data: { key: key, value: t }, active: current = t })
    end for
    return entries
end function

sub buildNotifications()
    if m.notifFailed
        ssCardStart("notifications", "What to tell you", "PROFILE", "Shared with every screen of " + m.profileName + ".")
        ssLine(24)
        ssLine(40)
        ssText("Couldn't load notification settings. Check the connection and try again.", 32, 1124, 13, "regular", "0xFDA4AFFF", "left")
        ssLine(16)
        ssLine(76)
        by = m.lines[m.lines.count() - 1].y + 2
        ssButtonAt(32, by, "Try again", "notifretry", invalid, m.theme.text_primary, true)
        ssLine(24)
        ssCardEnd()
        return
    end if
    prefs = m.notifPrefs
    if prefs = invalid
        ssCardStart("notifications", "What to tell you", "PROFILE", "Shared with every screen of " + m.profileName + ".")
        ssLine(76)
        ssText("Loading…", 32, 1124, 13, "regular", m.theme.text_secondary, "left")
        ssCardEnd()
        return
    end if
    ssCardStart("notifications", "What to tell you", "PROFILE", "Shared with every screen of " + m.profileName + ".")
    first = true
    for each k in m.notifKinds
        if not first then ssDivider()
        first = false
        help = k.help
        if k.locked
            if help = "" then help = "From your admin"
            help = help + " · always on"
        end if
        ssToggleRow(k.label, help, stKindOn(prefs, k), "kindtoggle", k, not k.locked)
        if k.id = "featured_movie" and stKindOn(prefs, k)
            ssToggleRow("Also films not in your library", "Newly released anywhere, not just what's here to watch", prefs.featured_not_in_library, "notiftoggle", "featured_not_in_library", true)
        end if
        if k.id = "home_memories" and stKindOn(prefs, k)
            ssNotifSubBlock("Time of day", ssTimeEntries(stDayTimes(), prefs.memories_time, "memories_time"))
        end if
    end for
    ssCardEnd()
    ssLine(32)
    ssCardStart("notifications_none", "When", "PROFILE", "Quiet hours and the daily digest, on your profile's clock.")
    qHelp = "Off"
    if prefs.quiet_hours then qHelp = "Held from " + prefs.quiet_start + " to " + prefs.quiet_end + ", then sent. Admin messages still come through"
    ssToggleRow("Quiet hours", qHelp, prefs.quiet_hours, "notiftoggle", "quiet_hours", true)
    if prefs.quiet_hours
        ssLine(30)
        ssText("From", 32, 1124, 12, "regular", m.theme.text_secondary, "left")
        ssLine(12)
        ssChipsSegmented(ssTimeEntries(stQuietStarts(), prefs.quiet_start, "quiet_start"))
        ssLine(12)
        ssLine(30)
        ssText("Until", 32, 1124, 12, "regular", m.theme.text_secondary, "left")
        ssLine(12)
        ssChipsSegmented(ssTimeEntries(stQuietEnds(), prefs.quiet_end, "quiet_end"))
        ssLine(28)
    end if
    ssDivider()
    dHelp = "Each one as it happens"
    if prefs.digest then dHelp = "One notification a day at " + prefs.digest_time + ", instead of each one. Invites and admin messages still come right away"
    ssToggleRow("Daily digest", dHelp, prefs.digest, "notiftoggle", "digest", true)
    if prefs.digest
        ssChipsSegmented(ssTimeEntries(stDayTimes(), prefs.digest_time, "digest_time"))
        ssLine(28)
    end if
    ssDivider()
    ' send a test: the words at the left, the accent
    ' PillButton ("Send") at the right; the line under
    ' the title is where the result lands
    ssLine(130)
    y = m.lines[m.lines.count() - 1].y
    ssTextAt("Send a test", 32, 700, 15, "semibold", m.theme.text_primary, "left", 28, 36)
    note = "It lands on the bell"
    if m.notifNote <> "" then note = m.notifNote
    ssTextAt(note, 32, 700, 12, "regular", m.theme.text_secondary, "left", 68, 34)
    bw = uiTextWidth("Send", 13, "bold") + 64
    bx = 1188 - 32 - bw
    by = y + 31
    fill = uiRound(bx, by, bw, 68, 34, thAlpha(m.theme.accent, "38"))
    m.rowsGroup.appendChild(fill)
    ring = uiRing(bx, by, bw, 68, 34, 2, thAlpha(m.theme.accent, "8C"))
    m.rowsGroup.appendChild(ring)
    lbl = uiLabel("Send", bx, by, bw, 68, 13, "bold", "0xFFFFFFFF", "center")
    m.rowsGroup.appendChild(lbl)
    ssStop(bx, bw, "notiftest", invalid)
    ssStopLook(fill, thAlpha(m.theme.accent, "38"), ring, thAlpha(m.theme.accent, "8C"))
    ssStopPart(lbl, "0xFFFFFFFF", ssInk(), "color")
    ssCardEnd()
    soc = m.social
    if soc <> invalid and soc.enabled
        ssLine(32)
        ssCardStart("add_reaction_outlined", "Reactions and sharing", "ALL SCREENS", "What people on this server see of each other.")
        ssLine(28)
        ssLine(36)
        ssText("Reactions while watching", 32, 1124, 15, "semibold", m.theme.text_primary, "left")
        socBody = "Others' reactions float up at the moment they made them, and the busy moments show on the seek bar."
        sn = ssWrapCount(socBody, 13, "regular", 1124)
        ssLine(sn * 32 + 4)
        ssPara(socBody, 32, 1124, 13, 16, sn, "regular", m.theme.text_secondary, 4)
        ssLine(20)
        entries = []
        for each o in stSeeOptions()
            entries.Push({ label: o.label, action: "socialsee", data: o.id, active: soc.prefs.see = o.id })
        end for
        ssChipsMoment(entries)
        ssLine(28)
        ssDivider()
        ssToggleRow("Let people know when I've watched what they sent", "When you play through something someone sent you, they get a note saying so.", soc.prefs.tell_sender, "socialtoggle", "tell_sender", true)
        ssDivider()
        ssToggleRow("Ask me to rate what I finish", "A small card after a film, an episode, a book or an album. Never in the way.", soc.prefs.rate_prompt, "socialtoggle", "rate_prompt", true)
        ssDivider()
        ssLine(76)
        ssText("Animated emoji: Noto Animated Emoji by Google, CC BY 4.0", 32, 1124, 11, "regular", m.theme.text_secondary, "left")
        ssCardEnd()
    end if
    if m.notifError <> ""
        ssLine(48)
        ssText(m.notifError, 0, 1188, 12.5, "regular", "0xFDA4AFFF", "left")
    end if
end sub

' ------------------------------------------------------------ SERVER

sub buildServer()
    ssCardStart("lock", "Connected server", "CERT-PINNED", "Direct HTTPS · zero cloud media relay.")
    ssLine(28)
    ssMetaRow("Server", m.serverName, false)
    ssLine(16)
    ssMetaRow("Profile", m.profileName, false)
    ssLine(16)
    ssMetaRow("Fingerprint", plFormatFingerprint(left(m.lookupId, 12)), true)
    ssLine(16)
    ssMetaRow("App version", CreateObject("roAppInfo").GetVersion(), false)
    ssLine(28)
    ssDivider()
    ' the unpair button: danger at 0.18 with a danger
    ' 0.45 ring, its text in the light danger tint
    ssLine(32)
    ssLine(92)
    y = m.lines[m.lines.count() - 1].y
    fill = uiRound(32, y, 1124, 92, 20, thAlpha(m.theme.danger, "2E"))
    m.rowsGroup.appendChild(fill)
    ring = uiRing(32, y, 1124, 92, 20, 2, thAlpha(m.theme.danger, "73"))
    m.rowsGroup.appendChild(ring)
    lbl = uiLabel("Unpair This Device", 32, y, 1124, 92, 14, "bold", "0xFCA5A5FF", "center")
    m.rowsGroup.appendChild(lbl)
    ssStop(32, 1124, "unpair", invalid)
    ssStopLook(fill, thAlpha(m.theme.danger, "2E"), ring, thAlpha(m.theme.danger, "73"))
    ssStopPart(lbl, "0xFCA5A5FF", ssInk(), "color")
    ssLine(32)
    ssCardEnd()
end sub

sub ssMetaRow(label as string, value as string, accent as boolean)
    ssLine(34)
    ssText(label, 32, 400, 13, "regular", m.theme.text_secondary, "left")
    vc = m.theme.text_primary
    if accent then vc = m.theme.accent_light
    ssText(value, 356, 800, 13, "semibold", vc, "right")
end sub

' ------------------------------------------------------------ commercials settles

sub settleCommercials(task as object)
    if task.outcome = "unauthorized"
        m.top.deviceRevoked = true
        return
    end if
    if task.outcome = "success"
        m.liveFailed.Delete("commercials")
        m.commercials = stParseCommercialsConfig(task.data)
        if m.commercials.present and m.commercials.status.warming
            m.commTimer.control = "start"
        end if
    else
        m.liveFailed.commercials = true
    end if
    rebuildLines()
end sub

sub onCommTimer()
    if m.category <> "livetv" or m.commercials = invalid
        m.commTimer.control = "stop"
        return
    end if
    if m.commercials.status.warming
        fireApi("commstatus", "get", "/api/player/commercials/status", "")
    else
        m.commTimer.control = "stop"
    end if
end sub

sub settleCommStatus(task as object)
    if task.outcome = "success" and m.commercials <> invalid
        m.commercials.status = stParseCommercialsStatus(task.data)
        if not m.commercials.status.warming then m.commTimer.control = "stop"
    end if
    if m.category = "livetv" then rebuildLines()
end sub

' updateCommercials: optimistic local update, a partial
' PUT, the badge on success, a restore + error on failure.
sub commSave(changes as object, newEnabled as dynamic, newEra as string, newMode as string)
    cfg = m.commercials
    if cfg = invalid then return
    m.commPrev = { enabled: cfg.enabled, era: cfg.era, mode: cfg.mode }
    if newEnabled <> invalid then cfg.enabled = newEnabled
    if newEra <> "" then cfg.era = newEra
    if newMode <> "" then cfg.mode = newMode
    m.commError = ""
    m.commSaving = true
    fireApi("commsave", "put", "/api/player/commercials/config", stCommercialsBody(changes))
    rebuildLines()
end sub

sub settleCommSave(task as object)
    m.commSaving = false
    if task.outcome = "unauthorized"
        m.top.deviceRevoked = true
        return
    end if
    if task.outcome = "success"
        pulseSaved()
    else
        if m.commercials <> invalid and m.commPrev <> invalid
            m.commercials.enabled = m.commPrev.enabled
            m.commercials.era = m.commPrev.era
            m.commercials.mode = m.commPrev.mode
        end if
        m.commError = "Couldn't save the commercial settings. Try again in a moment."
    end if
    rebuildLines()
end sub

sub settleCommWarm(task as object)
    m.commWarming = false
    if task.outcome = "unauthorized"
        m.top.deviceRevoked = true
        return
    end if
    if task.outcome = "success" and m.commercials <> invalid
        st = stParseCommercialsStatus(task.data)
        if st.present
            m.commercials.status = st
            if st.hasStarted and not st.started and not st.warming
                m.commNote = "Your commercial space is full: " + iplIntStr(st.totalCount) + " spots. Clear it to fetch a fresh set."
            end if
            if st.warming then m.commTimer.control = "start"
        end if
    else if task.outcome <> "success"
        m.commNote = "Couldn't reach the server. Try again in a moment."
    end if
    rebuildLines()
end sub

sub settleCommClear(task as object)
    m.commClearing = false
    if task.outcome = "unauthorized"
        m.top.deviceRevoked = true
        return
    end if
    if task.outcome = "success"
        m.commercials = invalid
        fireApi("commercials", "get", "/api/player/commercials/config", "")
    end if
    rebuildLines()
end sub

' ------------------------------------------------------------ issues settles

sub settleIssues(task as object)
    if task.outcome = "unauthorized"
        m.top.deviceRevoked = true
        return
    end if
    if task.outcome = "success"
        m.liveFailed.Delete("issues")
        m.issues = stParseIssues(task.data)
    else
        m.liveFailed.issues = true
    end if
    rebuildLines()
end sub

sub settleIssueUpdate(task as object)
    m.issueBusy = false
    if task.outcome = "unauthorized"
        m.top.deviceRevoked = true
        return
    end if
    if task.outcome = "success"
        pulseSaved()
        m.issues = invalid
        fireApi("issues", "get", "/api/player/issues", "")
    end if
    rebuildLines()
end sub

' ------------------------------------------------------------ notification settles

sub settleNotifPrefs(task as object)
    if task.outcome = "unauthorized"
        m.top.deviceRevoked = true
        return
    end if
    if task.outcome = "success"
        env = stParseNotifEnvelope(task.data)
        m.notifPrefs = env.prefs
        m.notifKinds = env.kinds
        m.notifFailed = false
    else
        m.notifFailed = true
    end if
    rebuildLines()
end sub

' saveNotificationPrefs: the timezone side effect joins
' the same save; the body carries only differing keys;
' an empty change set is not sent.
sub saveNotifPrefs(after as object)
    before = m.notifPrefs
    if before = invalid then return
    if (after.quiet_hours or after.digest) and after.timezone = ""
        zone = ""
        di = CreateObject("roDeviceInfo")
        if di <> invalid then zone = di.GetTimeZone()
        if instr(1, zone, "/") > 0 then after.timezone = zone
    end if
    body = stNotifChangesBody(before, after)
    m.notifPrev = before
    m.notifPrefs = after
    m.notifError = ""
    if body = ""
        rebuildLines()
        return
    end if
    fireApi("notifsave", "put", "/api/player/notifications/prefs", body)
    rebuildLines()
end sub

sub settleNotifSave(task as object)
    if task.outcome = "unauthorized"
        m.top.deviceRevoked = true
        return
    end if
    if task.outcome = "success"
        if rkType(task.data) = "roAssociativeArray" and task.data.prefs <> invalid
            env = stParseNotifEnvelope(task.data)
            m.notifPrefs = env.prefs
        end if
        pulseSaved()
    else
        if m.notifPrev <> invalid then m.notifPrefs = m.notifPrev
        m.notifError = "Couldn't save that change. Try again in a moment."
    end if
    rebuildLines()
end sub

sub settleNotifTest(task as object)
    if task.outcome = "unauthorized"
        m.top.deviceRevoked = true
        return
    end if
    if task.outcome = "success"
        m.notifNote = "Sent. Look at the bell"
    end if
    rebuildLines()
end sub

' ------------------------------------------------------------ social settles

sub settleSocial(task as object)
    if task.outcome = "success"
        m.social = stParseSocial(task.data)
    else
        m.social = { present: false, enabled: false, prefs: { see: "everyone", tell_sender: true, rate_prompt: true } }
    end if
    rebuildLines()
end sub

sub saveSocialPref(changes as object, after as object)
    m.socialPrev = m.social
    m.social = after
    fireApi("socialsave", "put", "/api/player/social/prefs", stSocialBody(changes))
    rebuildLines()
end sub

sub settleSocialSave(task as object)
    if task.outcome = "unauthorized"
        m.top.deviceRevoked = true
        return
    end if
    if task.outcome = "success"
        pulseSaved()
    else
        if m.socialPrev <> invalid then m.social = m.socialPrev
    end if
    rebuildLines()
end sub

' ------------------------------------------------------------ actions

sub activateStop(stp as object)
    a = stp.action
    s = m.settings
    if a = "profiletoggle"
        key = stp.data
        saveProfile(stWith(s, key, not s[key]))
    else if a = "accent"
        saveProfile(stWith(s, "accent_color", stp.data))
    else if a = "canvas"
        saveProfile(stWith(s, "canvas_theme", stp.data))
    else if a = "skipchoice"
        saveProfile(stWith(s, stp.data.key, stp.data.value))
    else if a = "language"
        if stp.data.value = "more"
            m.langOpen = stp.data.key
            rebuildLines()
        else
            saveLanguage(stp.data.key, stp.data.value)
        end if
    else if a = "askafter"
        saveProfile(stWith(s, "still_watching_after", stp.data))
    else if a = "devicetoggle"
        key = stp.data
        saveDevicePref(key, not m.devicePrefs[key])
    else if a = "vquality"
        saveDevicePref("video_quality", stp.data)
    else if a = "songsize"
        saveDevicePref("song_kbps", stp.data)
    else if a = "fit"
        saveDevicePref("picture_fit", stp.data)
    else if a = "filmeven"
        saveDevicePref("film_even", stp.data)
    else if a = "brightness"
        saveDevicePref("brightness", stp.data)
    else if a = "saveridle"
        saveDevicePref("saver_idle", stp.data)
    else if a = "saverstart"
        m.top.navigateRequest = { destination: "Screensaver" }
    else if a = "visual"
        saveDevicePref("music_visual", stp.data)
    else if a = "subsize"
        saveDevicePref("subtitle_size", stp.data)
    else if a = "eqopen"
        openEqSheet()
    else if a = "customize"
        m.top.navigateRequest = { destination: "CustomizeHome" }
    else if a = "commtoggle"
        cfg = m.commercials
        if cfg <> invalid and cfg.canEdit and not m.commSaving
            commSave({ enabled: not cfg.enabled }, not cfg.enabled, "", "")
        end if
    else if a = "commera"
        commSave({ era: stp.data }, invalid, stp.data, "")
    else if a = "commmode"
        commSave({ mode: stp.data }, invalid, "", stp.data)
    else if a = "commwarm"
        ' Android's button returns early while a fetch
        ' is already running (its label says so)
        if m.commWarming then return
        m.commNote = ""
        m.commWarming = true
        fireApi("commwarm", "post", "/api/player/commercials/warm", stWarmBody(m.commercials.era))
    else if a = "commclear"
        m.commClearing = true
        fireApi("commclear", "delete", "/api/player/commercials/cache", "")
    else if a = "issueresolve" or a = "issuedismiss"
        if m.issueBusy then return
        m.issueBusy = true
        status = "resolved"
        if a = "issuedismiss" then status = "dismissed"
        fireApi("issueupdate", "put", "/api/player/issues/" + vxLongToStr(stp.data.id), stIssueStatusBody(status))
        rebuildLines()
    else if a = "notifretry"
        m.notifFailed = false
        fireApi("notifprefs", "get", "/api/player/notifications/prefs", "")
        rebuildLines()
    else if a = "kindtoggle"
        k = stp.data
        after = copyNotifPrefs(m.notifPrefs)
        after.kinds[k.id] = not stKindOn(m.notifPrefs, k)
        saveNotifPrefs(after)
    else if a = "notiftoggle"
        key = stp.data
        after = copyNotifPrefs(m.notifPrefs)
        after[key] = not m.notifPrefs[key]
        saveNotifPrefs(after)
    else if a = "notiftime"
        after = copyNotifPrefs(m.notifPrefs)
        after[stp.data.key] = stp.data.value
        saveNotifPrefs(after)
    else if a = "notiftest"
        m.notifNote = ""
        fireApi("notiftest", "post", "/api/player/notifications/test", "{}")
    else if a = "socialsee"
        soc = m.social
        after = { present: true, enabled: true, prefs: { see: stp.data, tell_sender: soc.prefs.tell_sender, rate_prompt: soc.prefs.rate_prompt } }
        saveSocialPref({ see: stp.data }, after)
    else if a = "socialtoggle"
        soc = m.social
        key = stp.data
        newPrefs = { see: soc.prefs.see, tell_sender: soc.prefs.tell_sender, rate_prompt: soc.prefs.rate_prompt }
        newPrefs[key] = not soc.prefs[key]
        changes = {}
        changes[key] = newPrefs[key]
        after = { present: true, enabled: true, prefs: newPrefs }
        saveSocialPref(changes, after)
    else if a = "autosignin"
        dpSetAutoSignIn(m.lookupId, not dpAutoSignIn(m.lookupId))
        rebuildLines()
    else if a = "skippin"
        if dpPinSkippedFor(m.lookupId) = m.profileId
            dpSetPinSkippedFor(m.lookupId, "")
        else
            dpSetPinSkippedFor(m.lookupId, m.profileId)
        end if
        rebuildLines()
    else if a = "unpair"
        openUnpairModal()
    end if
end sub

function copyNotifPrefs(p as object) as object
    out = {}
    for each k in p
        out[k] = p[k]
    end for
    kindsCopy = {}
    for each k in p.kinds
        kindsCopy[k] = p.kinds[k]
    end for
    out.kinds = kindsCopy
    return out
end function

' ------------------------------------------------------------ unpair modal
'
' Android's AlertDialog on the Surface canvas: the
' title, the body, and the two text buttons — the
' port stacks the buttons full-width (its focus model
' walks them with up/down, as it always has); the
' focused one paints white with ink text, the TV
' focus system's look for a text button.

sub openUnpairModal()
    m.modalOpen = true
    m.modalIdx = 1
    m.modalGroup.visible = true
    m.modalRows.removeChildrenIndex(m.modalRows.getChildCount(), 0)
    m.modalBtns = []
    t = uiLabel("Unpair this device?", 48, 36, 864, 58, 22, "bold", m.theme.text_primary, "left")
    m.modalRows.appendChild(t)
    b = uiParagraph("This clears your pinned certificate and device token from Android Keystore. You'll need a new pairing code to reconnect.", 48, 108, 864, 14, 20, 4, "regular", m.theme.text_soft)
    m.modalRows.appendChild(b)
    ssModalButton(262, "Unpair", m.theme.danger)
    ssModalButton(350, "Cancel", m.theme.text_soft)
    paintModalFocus()
end sub

sub ssModalButton(y as integer, label as string, labelColor as string)
    fill = uiRound(48, y, 864, 76, 36, "0x00000000")
    m.modalRows.appendChild(fill)
    ring = uiRing(48, y, 864, 76, 36, 2, m.theme.line_strong)
    m.modalRows.appendChild(ring)
    lbl = uiLabel(label, 48, y, 864, 76, 15, "semibold", labelColor, "center")
    m.modalRows.appendChild(lbl)
    m.modalBtns.Push({ fill: fill, ring: ring, lbl: lbl, lblRest: labelColor })
end sub

sub closeUnpairModal()
    m.modalOpen = false
    m.modalGroup.visible = false
end sub

sub paintModalFocus()
    if not m.modalOpen then return
    for i = 0 to m.modalBtns.count() - 1
        btn = m.modalBtns[i]
        if i = m.modalIdx
            uiTint(btn.fill, "0xFFFFFFFF")
            uiTint(btn.ring, "0xFFFFFFFF")
            btn.lbl.color = m.theme.ink
        else
            uiTint(btn.fill, "0x00000000")
            uiTint(btn.ring, m.theme.line_strong)
            btn.lbl.color = btn.lblRest
        end if
    end for
end sub

function modalKey(key as string) as boolean
    if key = "back"
        closeUnpairModal()
        return true
    end if
    if key = "up" or key = "down"
        m.modalIdx = 1 - m.modalIdx
        paintModalFocus()
        return true
    end if
    if key = "OK"
        if m.modalIdx = 0
            closeUnpairModal()
            m.top.unpairRequest = true
        else
            closeUnpairModal()
        end if
        return true
    end if
    return true
end function

' ------------------------------------------------------------ keys

function onKeyEvent(key as string, press as boolean) as boolean
    rkPageKey(key, press)
    if not press then return false
    if m.eqOpen then return eqKey(key)
    if m.modalOpen then return modalKey(key)
    if m.zone = "rail"
        if key = "down"
            if m.railIdx < stCategories().count() - 1
                m.railIdx = m.railIdx + 1
                buildRail()
            end if
            return true
        end if
        if key = "up"
            if m.railIdx > 0
                m.railIdx = m.railIdx - 1
                buildRail()
            end if
            return true
        end if
        if key = "OK" or key = "right"
            cats = stCategories()
            selectCategory(cats[m.railIdx].id)
            m.zone = "content"
            m.focusIdx = 0
            applyFocus()
            buildRail()
            return true
        end if
        return false
    end if
    ' content zone
    if key = "back"
        m.zone = "rail"
        applyFocus()
        buildRail()
        return true
    end if
    if m.stops.count() = 0
        if key = "left"
            m.zone = "rail"
            buildRail()
            return true
        end if
        return false
    end if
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
        if key = "left"
            m.zone = "rail"
            applyFocus()
            buildRail()
            return true
        end if
        return false
    end if
    if key = "OK"
        activateStop(m.stops[m.focusIdx])
        return true
    end if
    return false
end function

' ------------------------------------------------------------ equalizer sheet
'
' The EqualizerSheet (PlayerShell.kt): master toggle,
' preset chips, five band sliders. The port's bands step
' with Left/Right like the player's panel (Android's
' sliders are continuous drags; TV focus has no drag).
' Every change is kept at once (dpChange).

sub openEqSheet()
    m.eqOpen = true
    m.eqIdx = 0
    m.eqGroup.visible = true
    paintEqSheet()
end sub

sub closeEqSheet()
    m.eqOpen = false
    m.eqGroup.visible = false
    if m.eqFocusRect <> invalid
        if m.eqFocusRect.getParent() <> invalid then m.eqFocusRect.getParent().removeChild(m.eqFocusRect)
        m.eqFocusRect = invalid
    end if
    rebuildLines()
end sub

sub buildEqRowsData()
    rows = []
    rows.Push({ kind: "toggle", x: 24, y: 116, w: 992, h: 56 })
    presets = pbEqPresets()
    all = []
    for each p in presets
        all.Push(p)
    end for
    all.Push({ key: "custom", label: "Custom", gains: [0.0, 0.0, 0.0, 0.0, 0.0] })
    for i = 0 to all.Count() - 1
        col = i mod 3
        row = i \ 3
        rows.Push({ kind: "preset", key: all[i].key, label: all[i].label, x: 36 + col * 326, y: 226 + row * 60, w: 310, h: 48 })
    end for
    labels = pbEqBandLabels()
    for i = 0 to labels.Count() - 1
        rows.Push({ kind: "band", band: i, label: labels[i] + " Hz", x: 24, y: 570 + i * 56, w: 992, h: 50 })
    end for
    rows.Push({ kind: "level", x: 24, y: 866, w: 992, h: 50 })
    m.eqRowsData = rows
end sub

sub paintEqSheet()
    buildEqRowsData()
    m.eqRows.removeChildrenIndex(m.eqRows.getChildCount(), 0)
    m.eqFocusRect = invalid
    prefs = m.devicePrefs
    m.eqRows.appendChild(ssLabel("Equalizer", 36, 28, 828, 24, m.theme.text_primary, true, "left"))
    line = "Changes how music sounds on this device."
    ' the last song played said what this server can (PlayerScreen's
    ' tellMusicSound)
    if m.global.hasField("musicSound")
        if m.global.musicSound = "no" then line = "To use it, update your server."
    end if
    m.eqRows.appendChild(ssLabel(line, 36, 66, 828, 15, m.theme.text_secondary, false, "left"))
    m.eqRows.appendChild(ssLabel("PRESET", 36, 190, 400, 14, m.theme.text_secondary, true, "left"))
    m.eqRows.appendChild(ssLabel("BANDS", 36, 534, 400, 14, m.theme.text_secondary, true, "left"))
    gains = pbEqGainsFor(prefs.eq_preset, prefs.eq_custom)
    for i = 0 to m.eqRowsData.Count() - 1
        r = m.eqRowsData[i]
        if i = m.eqIdx
            fr = uiRing(r.x - 5, r.y - 3, r.w + 10, r.h + 6, 24, 3, "0xFFFFFFFF")
            m.eqRows.appendChild(fr)
            m.eqFocusRect = fr
        end if
        if r.kind = "toggle"
            m.eqRows.appendChild(ssLabel("Equalizer", r.x + 12, r.y, 600, 18, m.theme.text_primary, true, "left"))
            onOff = "Off"
            if prefs.eq_enabled then onOff = "On"
            m.eqRows.appendChild(ssLabel(onOff, r.x + 600, r.y, 380, 18, m.theme.text_secondary, true, "right"))
        else if r.kind = "preset"
            bg = m.theme.panel_solid
            tc = m.theme.text_primary
            if prefs.eq_enabled and prefs.eq_preset = r.key
                bg = thAlpha(m.theme.accent, "55")
                tc = m.theme.accent_light
            end if
            m.eqRows.appendChild(ssRect(r.x, r.y, r.w, r.h, bg))
            m.eqRows.appendChild(ssLabel(r.label, r.x, r.y, r.w, 16, tc, prefs.eq_enabled and prefs.eq_preset = r.key, "center"))
        else if r.kind = "level"
            m.eqRows.appendChild(ssLabel("Even loudness", r.x + 12, r.y, 600, 18, m.theme.text_primary, true, "left"))
            evenly = "Off"
            if prefs.even_loudness then evenly = "On"
            m.eqRows.appendChild(ssLabel(evenly, r.x + 600, r.y, 380, 18, m.theme.text_secondary, true, "right"))
        else if r.kind = "band"
            m.eqRows.appendChild(ssLabel(r.label, r.x + 12, r.y, 400, 18, m.theme.text_primary, false, "left"))
            m.eqRows.appendChild(ssLabel(ssGainText(gains[r.band]), r.x + 592, r.y, 388, 18, m.theme.text_secondary, false, "right"))
        end if
    end for
end sub

function ssGainText(v as float) as string
    sign = ""
    av = v
    if v < 0
        sign = "-"
        av = -v
    end if
    if av = int(av)
        return sign + iplIntStr(int(av)) + ".0 dB"
    end if
    return sign + iplIntStr(int(av)) + ".5 dB"
end function

sub eqSave(changes as object)
    changeDevicePrefs(changes)
    paintEqSheet()
end sub

sub eqBandAdjustSs(delta as integer)
    r = m.eqRowsData[m.eqIdx]
    if r.kind <> "band" then return
    gains = pbEqGainsFor(m.devicePrefs.eq_preset, m.devicePrefs.eq_custom)
    v = gains[r.band] + delta * 1.0
    if v > 12.0 then v = 12.0
    if v < -12.0 then v = -12.0
    gains[r.band] = v
    eqSave({ eq_enabled: true, eq_preset: "custom", eq_custom: pbEqFormatCustom(gains) })
end sub

function eqKey(key as string) as boolean
    n = m.eqRowsData.Count()
    if n = 0 then return true
    if key = "back"
        closeEqSheet()
        return true
    end if
    if key = "left" or key = "right"
        dir = 1
        if key = "left" then dir = -1
        r = m.eqRowsData[m.eqIdx]
        if r.kind = "band"
            eqBandAdjustSs(dir)
        else if r.kind = "preset"
            nxt = m.eqIdx + dir
            if nxt >= 1 and nxt <= 13
                m.eqIdx = nxt
                paintEqSheet()
            end if
        end if
        return true
    end if
    if key = "up" or key = "down"
        dir = 1
        if key = "up" then dir = -1
        idx = m.eqIdx
        nxt = idx
        if idx = 0
            if dir = 1 then nxt = 1
        else if idx >= 1 and idx <= 13
            cand = idx + dir * 3
            if cand >= 1 and cand <= 13
                nxt = cand
            else if dir = 1
                nxt = 14
            else
                nxt = 0
            end if
        else
            cand = idx + dir
            if cand >= 14 and cand < n
                nxt = cand
            else if dir = -1 and idx = 14
                nxt = 13
            end if
        end if
        if nxt <> idx
            m.eqIdx = nxt
            paintEqSheet()
        end if
        return true
    end if
    if key = "OK"
        r = m.eqRowsData[m.eqIdx]
        if r.kind = "toggle"
            eqSave({ eq_enabled: not m.devicePrefs.eq_enabled })
        else if r.kind = "preset"
            eqSave({ eq_enabled: true, eq_preset: r.key })
        else if r.kind = "level"
            eqSave({ even_loudness: not m.devicePrefs.even_loudness })
        end if
        return true
    end if
    return true
end function
