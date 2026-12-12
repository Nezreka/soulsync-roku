' SettingsScreen.brs — the Player Settings destination.
'
' TRANSLATION (method rule, Dec 10, 2026): a direct
' translation of the Android sources at Android main
' dece11dcae117ae8aa5eea50adb793068583615a (0.8.4):
'   - app/player PlayerSettingsScreen.kt: the TV face
'     (TvSettingsScreen + TvSettingsRail + the six
'     category contents), the save paths (saveProfile's
'     optimistic whole-object PUT, updateCommercials'
'     partial writes, the notification changesFrom
'     saves, the social single-key saves), and the
'     device-pref rows (DevicePrefsCard / SubtitlesCard /
'     CommercialsCard / IssuesCard / SocialSettingsCard).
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
' DIVERGENCE (marked): the subtitle preview is a flat
' panel with the sample line at the size's text size;
' Android tints it with the Home backdrop's ambient
' gradient, which the port does not extract (the
' port-wide artwork divergence, PARITY.md).

sub init()
    m.canvas = m.top.findNode("canvas")
    m.wash = m.top.findNode("wash")
    m.railProfile = m.top.findNode("railProfile")
    m.savedBadge = m.top.findNode("savedBadge")
    m.railRows = m.top.findNode("railRows")
    m.rowsClip = m.top.findNode("rowsClip")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.modalGroup = m.top.findNode("modalGroup")
    m.modalPanel = m.top.findNode("modalPanel")
    m.modalRows = m.top.findNode("modalRows")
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
    m.railFocusRect = invalid
    m.focusIdx = 0
    m.focusRect = invalid
    m.lines = []
    m.stops = []
    m.category = "playback"
    ' profile settings
    m.settings = stDefaultSettings()
    m.settingsLoaded = false
    m.saveError = ""
    ' identity (from the vault record)
    m.profileName = ""
    m.profileId = ""
    m.lookupId = ""
    m.serverName = ""
    ' device prefs
    m.devicePrefs = dpDefaults()
    ' commercials + issues
    m.commercials = invalid
    m.commError = ""
    m.commNote = ""
    m.commSaving = false
    m.commWarming = false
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
    m.modalFocusRect = invalid
    m.badgeTimer.observeField("fire", "onBadgeTimer")
    m.commTimer.observeField("fire", "onCommTimer")
    m.top.observeField("focusedChild", "onFocusedChild")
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
    m.savedBadge.visible = false
end sub

sub pulseSaved()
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
    m.modalPanel.color = m.theme.panel_solid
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
    m.commError = ""
    m.commNote = ""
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
        m.settingsLoaded = true
        m.top.settingsChanged = m.settings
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
    m.devicePrefs[key] = value
    dpSave(m.devicePrefs)
    pulseSaved()
    rebuildLines()
end sub

' ------------------------------------------------------------ line engine

function ssFontFor(size as integer, bold as boolean) as string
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

function ssLabel(text as string, x as integer, y as integer, w as integer, size as integer, color as string, bold as boolean, align as string) as object
    lbl = CreateObject("roSGNode", "Label")
    lbl.text = text
    lbl.translation = [x, y]
    lbl.width = w
    lbl.font = ssFontFor(size, bold)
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

function ssRect(x as integer, y as integer, w as integer, h as integer, color as string) as object
    r = CreateObject("roSGNode", "Rectangle")
    r.translation = [x, y]
    r.width = w
    r.height = h
    r.color = color
    return r
end function

sub ssLine(h as integer)
    y = 0
    if m.lines.count() > 0
        last = m.lines[m.lines.count() - 1]
        y = last.y + last.h
    end if
    m.lines.Push({ y: y, h: h, stops: [] })
end sub

sub ssText(text as string, x as integer, w as integer, size as integer, color as string, bold as boolean, align as string)
    line = m.lines[m.lines.count() - 1]
    lbl = ssLabel(text, x, line.y + (line.h - (size + 10)) \ 2, w, size, color, bold, align)
    m.rowsGroup.appendChild(lbl)
end sub

sub ssTextAt(text as string, x as integer, w as integer, size as integer, color as string, bold as boolean, align as string, yOff as integer)
    line = m.lines[m.lines.count() - 1]
    lbl = ssLabel(text, x, line.y + yOff, w, size, color, bold, align)
    m.rowsGroup.appendChild(lbl)
end sub

sub ssDrawRect(x as integer, w as integer, h as integer, color as string, yOff as integer)
    line = m.lines[m.lines.count() - 1]
    r = ssRect(x, line.y + yOff, w, h, color)
    m.rowsGroup.appendChild(r)
end sub

sub ssStop(x as integer, w as integer, action as string, data as dynamic, bg as string)
    line = m.lines[m.lines.count() - 1]
    stp = { x: x, y: line.y, w: w, h: line.h, action: action, data: data, bg: bg, lineIdx: m.lines.count() - 1 }
    line.stops.Push(stp)
    m.stops.Push(stp)
    if bg <> ""
        r = ssRect(x, line.y + 3, w, line.h - 6, bg)
        m.rowsGroup.appendChild(r)
        stp.bgNode = r
    end if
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
    if m.focusIdx >= m.stops.count() then m.focusIdx = m.stops.count() - 1
    if m.focusIdx < 0 then m.focusIdx = 0
    applyFocus()
end sub

sub applyFocus()
    if m.zone = "rail"
        if m.focusRect <> invalid
            if m.focusRect.getParent() <> invalid then m.focusRect.getParent().removeChild(m.focusRect)
            m.focusRect = invalid
        end if
        return
    end if
    if m.stops.count() = 0
        m.rowsGroup.translation = [0, 0]
        return
    end if
    stp = m.stops[m.focusIdx]
    viewH = 1000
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
    if m.focusRect <> invalid
        if m.focusRect.getParent() <> invalid then m.focusRect.getParent().removeChild(m.focusRect)
        m.focusRect = invalid
    end if
    if m.zone <> "content" or m.stops.count() = 0 then return
    stp = m.stops[m.focusIdx]
    fr = ssRect(stp.x - 5, stp.y - 2, stp.w + 10, stp.h + 4, thAlpha(m.theme.accent, "3A"))
    m.rowsGroup.appendChild(fr)
    ring = ssRect(stp.x - 5, stp.y - 2, stp.w + 10, 3, m.theme.accent)
    m.rowsGroup.appendChild(ring)
    m.focusRect = fr
end sub

' ------------------------------------------------------------ rail

sub buildRail()
    m.railRows.removeChildrenIndex(m.railRows.getChildCount(), 0)
    cats = stCategories()
    y = 0
    for i = 0 to cats.count() - 1
        c = cats[i]
        if c.id = m.category
            bg = ssRect(-12, y, 272, 64, thAlpha(m.theme.accent, "38"))
            m.railRows.appendChild(bg)
        end if
        lbl = ssLabel(c.label, 0, y + 4, 248, 18, m.theme.text_primary, true, "left")
        m.railRows.appendChild(lbl)
        det = ssLabel(c.detail, 0, y + 32, 248, 13, m.theme.text_secondary, false, "left")
        m.railRows.appendChild(det)
        y = y + 72
    end for
    paintRailFocus()
end sub

sub paintRailFocus()
    if m.railFocusRect <> invalid
        if m.railFocusRect.getParent() <> invalid then m.railFocusRect.getParent().removeChild(m.railFocusRect)
        m.railFocusRect = invalid
    end if
    if m.zone <> "rail" then return
    y = m.railIdx * 72
    fr = ssRect(-16, y - 3, 280, 70, thAlpha(m.theme.accent, "3A"))
    m.railRows.appendChild(fr)
    m.railFocusRect = fr
end sub

' ------------------------------------------------------------ row helpers

sub ssCardHeader(title as string, badge as string, subtitle as string)
    ssLine(36)
    ssText(title, 0, 800, 20, m.theme.text_primary, true, "left")
    if badge <> ""
        ssText(badge, 925, 300, 13, m.theme.accent_light, true, "right")
    end if
    if subtitle <> ""
        ssLine(26)
        ssText(subtitle, 0, 1100, 14, m.theme.text_secondary, false, "left")
    end if
end sub

sub ssToggleRow(label as string, help as string, on as boolean, action as string, data as dynamic, enabled as boolean)
    h = 60
    if help <> "" then h = 78
    ssLine(h)
    bg = ""
    if enabled then bg = m.theme.panel_solid
    ssStop(0, 1225, action, data, bg)
    if help <> ""
        ssTextAt(label, 24, 950, 18, m.theme.text_primary, true, "left", 8)
        ssTextAt(help, 24, 950, 14, m.theme.text_secondary, false, "left", 42)
    else
        ssText(label, 24, 950, 18, m.theme.text_primary, true, "left")
    end if
    stateText = "Off"
    stateColor = m.theme.text_secondary
    if on
        stateText = "On"
        stateColor = m.theme.accent_light
    end if
    if not enabled then stateColor = m.theme.text_secondary
    ssText(stateText, 1085, 110, 17, stateColor, true, "right")
    if not enabled
        ' a disabled row is not a stop: drop the stop just
        ' added (Android's rows are disabled, not hidden)
        m.stops.Pop()
        line = m.lines[m.lines.count() - 1]
        line.stops.Pop()
    end if
end sub

sub ssChips(entries as object)
    ssLine(48)
    x = 0
    for each e in entries
        w = 26 + len(e.label) * 11
        if w < 90 then w = 90
        bg = m.theme.panel_solid
        if e.active then bg = thAlpha(m.theme.accent, "55")
        ssStop(x, w, e.action, e.data, bg)
        tc = m.theme.text_primary
        if e.active then tc = m.theme.accent_light
        ssText(e.label, x, w, 16, tc, e.active, "center")
        x = x + w + 12
    end for
end sub

sub ssLabelLine(text as string)
    ssLine(32)
    ssText(text, 0, 1100, 16, m.theme.text_secondary, true, "left")
end sub

sub ssTextLine(text as string, size as integer, color as string)
    ssLine(size + 16)
    ssText(text, 0, 1200, size, color, false, "left")
end sub

sub ssErrorLine(text as string)
    ssLine(34)
    ssText(text, 0, 1200, 15, m.theme.danger, false, "left")
end sub

' ------------------------------------------------------------ PLAYBACK

sub buildPlayback()
    s = m.settings
    if m.saveError <> "" then ssErrorLine(m.saveError)
    ssCardHeader("Playback & profile", "ALL SCREENS", "Synced with your SoulSync profile.")
    ssLabelLine("Accent color")
    entries = []
    for each sw in thAccentSwatches()
        entries.Push({ label: sw.label, action: "accent", data: sw.id, active: lcase(s.accent_color) = sw.id })
    end for
    ssChips(entries)
    if s.canvas_theme <> invalid
        ssLabelLine("Background")
        entries = []
        for each cv in thCanvases()
            entries.Push({ label: cv.label, action: "canvas", data: cv.id, active: lcase(s.canvas_theme) = cv.id })
        end for
        ssChips(entries)
    end if
    ssToggleRow("Share what I'm playing", "Other profiles see what you're watching in Watching Now.", s.share_activity, "profiletoggle", "share_activity", true)
    ssToggleRow("Autoplay next episode", "Start the next episode when one ends.", s.autoplay_next, "profiletoggle", "autoplay_next", true)
    if s.ask_resume <> invalid
        ssToggleRow("Ask to resume or start over", "When you come back to something part-way through.", s.ask_resume, "profiletoggle", "ask_resume", true)
    end if
    ssLabelLine("Intros, recaps and credits")
    ssTextLine("Skip intro", 16, m.theme.text_primary)
    ssChips(skipEntries(s.skip_intro, "skip_intro"))
    ssTextLine("Skip credits", 16, m.theme.text_primary)
    ssChips(skipEntries(s.skip_credits, "skip_credits"))
    ssTextLine("Skip recap", 16, m.theme.text_primary)
    ssChips(skipEntries(s.skip_recap, "skip_recap"))
    ssLabelLine("Still watching check")
    ssTextLine("Ask if you're still there after a run of episodes in a row.", 14, m.theme.text_secondary)
    entries = []
    for each n in stAskAfterOptions()
        entries.Push({ label: stAskAfterLabel(n), action: "askafter", data: n, active: s.still_watching_after = n })
    end for
    ssChips(entries)
    ssLine(20)
    ssCardHeader("Video & display", "THIS SCREEN", "")
    ssLabelLine("Video quality")
    for each q in dpQualities()
        ssLine(58)
        bg = ""
        if m.devicePrefs.video_quality = q.id then bg = thAlpha(m.theme.accent, "38")
        ssStop(0, 1225, "vquality", q.id, bg)
        ssTextAt(q.label, 24, 700, 18, m.theme.text_primary, true, "left", 4)
        ssTextAt(q.detail, 24, 900, 14, m.theme.text_secondary, false, "left", 32)
        if m.devicePrefs.video_quality = q.id
            ssText("Selected", 1025, 170, 15, m.theme.accent_light, true, "right")
        end if
    end for
    ssLabelLine("Picture shape")
    entries = []
    for each f in dpFits()
        entries.Push({ label: f.label, action: "fit", data: f.id, active: m.devicePrefs.picture_fit = f.id })
    end for
    ssChips(entries)
    ssTextLine(dpFitDetail(m.devicePrefs.picture_fit), 14, m.theme.text_secondary)
    ssLabelLine("Screen brightness")
    entries = []
    current = dpBrightnessStepFor(m.devicePrefs.brightness)
    for each stp in dpBrightnessSteps()
        entries.Push({ label: dpBrightnessLabel(stp), action: "brightness", data: stp, active: stp = current })
    end for
    ssChips(entries)
    ssToggleRow("Background trailers", "Play a trailer behind a title's page while you browse.", m.devicePrefs.background_trailers, "devicetoggle", "background_trailers", true)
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
    if m.saveError <> "" then ssErrorLine(m.saveError)
    ssCardHeader("Poster cards", "", "")
    ssToggleRow("Movie ratings", "", s.show_movie_ratings, "profiletoggle", "show_movie_ratings", true)
    ssToggleRow("Episode counts on shows", "", s.show_tv_episode_count, "profiletoggle", "show_tv_episode_count", true)
    ssToggleRow("Year on cards", "", s.show_year_on_cards, "profiletoggle", "show_year_on_cards", true)
    ssToggleRow("Episode badges", "", s.show_episode_badges, "profiletoggle", "show_episode_badges", true)
    if s.show_youtube_titles <> invalid
        ssToggleRow("YouTube titles", "", s.show_youtube_titles, "profiletoggle", "show_youtube_titles", true)
    end if
    ssLine(20)
    ssCardHeader("Music & home", "", "")
    ssLabelLine("Crossfade")
    entries = []
    for each n in dpCrossfadeOptions()
        lbl = "Off"
        if n > 0 then lbl = iplIntStr(n) + "s"
        entries.Push({ label: lbl, action: "crossfade", data: n, active: m.devicePrefs.crossfade_seconds = n })
    end for
    ssChips(entries)
    ' Equalizer: the row opens the sheet (see header).
    ssLine(60)
    ssStop(0, 1195, "eqopen", invalid, "")
    ssText("Equalizer", 24, 800, 18, m.theme.text_primary, true, "left")
    ssText(pbEqLabel(m.devicePrefs), 1025, 170, 16, m.theme.text_secondary, true, "right")
    ssToggleRow("Smart album gapless", "", m.devicePrefs.smart_album_gapless, "devicetoggle", "smart_album_gapless", true)
    ssLabelLine("Pre-cache upcoming songs")
    entries = []
    for each n in dpPrefetchOptions()
        lbl = "Off"
        if n > 0 then lbl = "Next " + iplIntStr(n)
        entries.Push({ label: lbl, action: "prefetch", data: n, active: m.devicePrefs.prefetch_count = n })
    end for
    ssChips(entries)
    ssLabelLine("Music visuals")
    entries = []
    for each v in dpMusicVisuals()
        entries.Push({ label: v.label, action: "visual", data: v.id, active: m.devicePrefs.music_visual = v.id })
    end for
    ssChips(entries)
    ssLabelLine("Home dashboard layout")
    ssTextLine("Reorder and hide the shelves on this screen's home page.", 14, m.theme.text_secondary)
    ssLine(54)
    ssStop(0, 260, "customize", invalid, m.theme.panel_solid)
    ssText("Customize", 0, 260, 17, m.theme.text_primary, true, "center")
end sub

' ------------------------------------------------------------ SUBTITLES

sub buildSubtitles()
    ssCardHeader("Subtitles", "", "")
    ' live preview (flat panel — see the header divergence)
    ssLine(120)
    ssDrawRect(0, 1225, 110, m.theme.panel_solid, 5)
    previewSize = 19
    if m.devicePrefs.subtitle_size = "small" then previewSize = 15
    if m.devicePrefs.subtitle_size = "large" then previewSize = 24
    if m.devicePrefs.subtitle_box
        ssDrawRect(180, 865, 44, "0x000000BF", 33)
    end if
    ssText("The night is darkest just before the dawn.", 100, 1025, previewSize, m.theme.text_primary, true, "center")
    ssLabelLine("Subtitle size")
    entries = []
    for each sz in dpSubtitleSizes()
        entries.Push({ label: sz.label, action: "subsize", data: sz.id, active: m.devicePrefs.subtitle_size = sz.id })
    end for
    ssChips(entries)
    ssToggleRow("Dark backing box", "A dark box behind subtitles so they read over bright scenes.", m.devicePrefs.subtitle_box, "devicetoggle", "subtitle_box", true)
end sub

' ------------------------------------------------------------ LIVE TV

sub buildLiveTv()
    ssCardHeader("Live TV commercials", commBadge(), "")
    cfg = m.commercials
    if cfg = invalid
        ssTextLine("Loading…", 16, m.theme.text_secondary)
    else
        isAdmin = cfg.canEdit
        ' the toggle's help IS the status hint (the card
        ' shows it once, under the toggle's label)
        hint = stCommercialsHint(m.commNote, cfg.status, isAdmin, m.commWarming)
        ssToggleRow("Include retro commercials in Live Guide", hint, cfg.enabled, "commtoggle", invalid, isAdmin and not m.commSaving)
        ssLabelLine("Era")
        if isAdmin
            entries = []
            for each e in stEraOptions()
                entries.Push({ label: e.label, action: "commera", data: e.id, active: cfg.era = e.id })
            end for
            ssChips(entries)
            ssLabelLine("Break style")
            entries = []
            for each mo in stModeOptions()
                entries.Push({ label: mo.label, action: "commmode", data: mo.id, active: cfg.mode = mo.id })
            end for
            ssChips(entries)
        else
            ssTextLine(eraLabel(cfg.era) + " · " + modeLabel(cfg.mode), 16, m.theme.text_primary)
        end if
        if m.commError <> "" then ssErrorLine(m.commError)
        if isAdmin
            ssLine(54)
            x = 0
            if not cfg.status.warming
                ssStop(0, 280, "commwarm", invalid, m.theme.panel_solid)
                ssText("Fetch spots now", 0, 280, 17, m.theme.text_primary, true, "center")
                x = 296
            end if
            if cfg.status.cachedCount > 0
                ssStop(x, 240, "commclear", invalid, m.theme.panel_solid)
                ssText("Clear cache", x, 240, 17, m.theme.text_primary, true, "center")
            end if
        end if
    end if
    ssLine(20)
    ssCardHeader("Reported media issues", issuesBadge(), "")
    iss = m.issues
    if iss = invalid
        ssTextLine("Loading…", 16, m.theme.text_secondary)
    else if iss.issues.count() = 0
        ssTextLine("No reported media issues yet. Tap the flag icon on any movie, episode, YouTube video, track, podcast, or audiobook to report a broken file.", 15, m.theme.text_secondary)
    else
        shown = 0
        for each issue in iss.issues
            if shown >= 20 then exit for
            shown = shown + 1
            ssLine(64)
            ssTextAt(issue.title, 24, 800, 18, m.theme.text_primary, true, "left", 6)
            ssTextAt(stIssueMeta(issue), 24, 800, 14, m.theme.text_secondary, false, "left", 36)
            ' the status is an uppercase chip on EVERY
            ' row, not just the ones without buttons
            chipColor = m.theme.accent_light
            if issue.status = "open" then chipColor = "0xFFD180FF"
            ssText(ucase(issue.status), 1025, 180, 14, chipColor, true, "right")
            if issue.note <> ""
                ssLine(30)
                ssTextAt(issue.note, 24, 1180, 15, m.theme.text_primary, false, "left", 2)
            end if
            if issue.filePath <> ""
                ssLine(28)
                ssTextAt(issue.filePath, 24, 1180, 13, m.theme.text_secondary, false, "left", 2)
            end if
            if iss.canManage and issue.status = "open"
                ssLine(54)
                ssStop(24, 180, "issueresolve", issue, m.theme.panel_solid)
                ssText("Resolve", 24, 180, 15, m.theme.text_primary, true, "center")
                ssStop(216, 180, "issuedismiss", issue, m.theme.panel_solid)
                ssText("Dismiss", 216, 180, 15, m.theme.text_primary, true, "center")
            end if
        end for
    end if
end sub

function commBadge() as string
    ' the card's scope badge is "SERVER-WIDE" for
    ' everyone, admin or not
    return "SERVER-WIDE"
end function

function eraLabel(id as string) as string
    for each e in stEraOptions()
        if e.id = id then return e.label
    end for
    return id
end function

function modeLabel(id as string) as string
    for each mo in stModeOptions()
        if mo.id = id then return mo.label
    end for
    return id
end function

function issuesBadge() as string
    iss = m.issues
    if iss = invalid then return ""
    if iss.openCount > 0 then return iplIntStr(iss.openCount) + " OPEN"
    if iss.canManage then return "ADMIN QUEUE"
    return "MY REPORTS"
end function

' ------------------------------------------------------------ NOTIFICATIONS

sub buildNotifications()
    if m.notifFailed
        ssTextLine("Couldn't load notification settings. Check the connection and try again.", 16, m.theme.text_primary)
        ssLine(54)
        ssStop(0, 200, "notifretry", invalid, m.theme.panel_solid)
        ssText("Try again", 0, 200, 17, m.theme.text_primary, true, "center")
        return
    end if
    prefs = m.notifPrefs
    if prefs = invalid
        ssTextLine("Loading…", 16, m.theme.text_secondary)
        return
    end if
    if m.notifError <> "" then ssErrorLine(m.notifError)
    ssCardHeader("What to tell you", "PROFILE", "Shared with every screen of " + m.profileName + ".")
    kindById = {}
    for each k in m.notifKinds
        kindById[k.id] = k
    end for
    for each k in m.notifKinds
        help = k.help
        if k.locked
            if help = "" then help = "From your admin"
            help = help + " · always on"
        end if
        ssToggleRow(k.label, help, stKindOn(prefs, k), "kindtoggle", k, not k.locked)
    end for
    featured = kindById["featured_movie"]
    if featured <> invalid and stKindOn(prefs, featured)
        ssToggleRow("Also films not in your library", "", prefs.featured_not_in_library, "notiftoggle", "featured_not_in_library", true)
    end if
    memories = kindById["home_memories"]
    if memories <> invalid and stKindOn(prefs, memories)
        ssLabelLine("Time of day")
        entries = []
        for each t in stWithCurrent(stDayTimes(), prefs.memories_time)
            entries.Push({ label: t, action: "notiftime", data: { key: "memories_time", value: t }, active: prefs.memories_time = t })
        end for
        ssChips(entries)
    end if
    ssLine(20)
    ssCardHeader("When", "", "")
    ssToggleRow("Quiet hours", "Silence notifications overnight.", prefs.quiet_hours, "notiftoggle", "quiet_hours", true)
    if prefs.quiet_hours
        ssLabelLine("From")
        entries = []
        for each t in stWithCurrent(stQuietStarts(), prefs.quiet_start)
            entries.Push({ label: t, action: "notiftime", data: { key: "quiet_start", value: t }, active: prefs.quiet_start = t })
        end for
        ssChips(entries)
        ssLabelLine("Until")
        entries = []
        for each t in stWithCurrent(stQuietEnds(), prefs.quiet_end)
            entries.Push({ label: t, action: "notiftime", data: { key: "quiet_end", value: t }, active: prefs.quiet_end = t })
        end for
        ssChips(entries)
    end if
    ssToggleRow("Daily digest", "One round-up a day instead of a drip of pings.", prefs.digest, "notiftoggle", "digest", true)
    if prefs.digest
        ssLabelLine("Time of day")
        entries = []
        for each t in stWithCurrent(stDayTimes(), prefs.digest_time)
            entries.Push({ label: t, action: "notiftime", data: { key: "digest_time", value: t }, active: prefs.digest_time = t })
        end for
        ssChips(entries)
    end if
    ssLine(54)
    ssStop(0, 240, "notiftest", invalid, m.theme.panel_solid)
    ssText("Send a test", 0, 240, 17, m.theme.text_primary, true, "center")
    if m.notifNote <> ""
        ssTextLine(m.notifNote, 15, m.theme.accent_light)
    end if
    soc = m.social
    if soc <> invalid and soc.enabled
        ssLine(20)
        ssCardHeader("Reactions and sharing", "", "")
        ssLabelLine("Reactions while watching")
        entries = []
        for each o in stSeeOptions()
            entries.Push({ label: o.label, action: "socialsee", data: o.id, active: soc.prefs.see = o.id })
        end for
        ssChips(entries)
        ssToggleRow("Let people know when I've watched what they sent", "", soc.prefs.tell_sender, "socialtoggle", "tell_sender", true)
        ssToggleRow("Ask me to rate what I finish", "", soc.prefs.rate_prompt, "socialtoggle", "rate_prompt", true)
        ssTextLine("Animated emoji: Noto Animated Emoji by Google, CC BY 4.0", 13, m.theme.text_secondary)
    end if
end sub

' ------------------------------------------------------------ SERVER

sub buildServer()
    ssCardHeader("Connected server", "CERT-PINNED", "Direct HTTPS · zero cloud media relay.")
    ssMetaRow("Server", m.serverName)
    ssMetaRow("Profile", m.profileName)
    ssMetaRow("Fingerprint", plFormatFingerprint(left(m.lookupId, 12)))
    autoOn = dpAutoSignInProfile(m.lookupId) = m.profileId and m.profileId <> ""
    ssToggleRow("Sign in automatically as " + m.profileName, "Opens straight into this profile instead of asking who's watching. Off, the app shows every profile when it starts and asks for the PIN on one that has it.", autoOn, "autosignin", invalid, true)
    ssLine(54)
    ssStop(0, 320, "unpair", invalid, m.theme.panel_solid)
    ssText("Unpair This Device", 0, 320, 17, m.theme.danger, true, "center")
end sub

sub ssMetaRow(label as string, value as string)
    ssLine(52)
    ssText(label, 24, 400, 17, m.theme.text_secondary, false, "left")
    ssText(value, 500, 700, 17, m.theme.text_primary, true, "right")
end sub

' ------------------------------------------------------------ commercials settles

sub settleCommercials(task as object)
    if task.outcome = "unauthorized"
        m.top.deviceRevoked = true
        return
    end if
    if task.outcome = "success"
        m.commercials = stParseCommercialsConfig(task.data)
        if m.commercials.present and m.commercials.status.warming
            m.commTimer.control = "start"
        end if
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
        m.issues = stParseIssues(task.data)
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
    else if a = "askafter"
        saveProfile(stWith(s, "still_watching_after", stp.data))
    else if a = "devicetoggle"
        key = stp.data
        saveDevicePref(key, not m.devicePrefs[key])
    else if a = "vquality"
        saveDevicePref("video_quality", stp.data)
    else if a = "fit"
        saveDevicePref("picture_fit", stp.data)
    else if a = "brightness"
        saveDevicePref("brightness", stp.data)
    else if a = "crossfade"
        saveDevicePref("crossfade_seconds", stp.data)
    else if a = "prefetch"
        saveDevicePref("prefetch_count", stp.data)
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
        m.commNote = ""
        m.commWarming = true
        fireApi("commwarm", "post", "/api/player/commercials/warm", stWarmBody(m.commercials.era))
    else if a = "commclear"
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
        ' the toggle only writes the device pref — the
        ' saved badge does NOT flash for it
        if dpAutoSignInProfile(m.lookupId) = m.profileId
            dpSetAutoSignInProfile(m.lookupId, "")
        else
            dpSetAutoSignInProfile(m.lookupId, m.profileId)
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

sub openUnpairModal()
    m.modalOpen = true
    m.modalIdx = 1
    m.modalGroup.visible = true
    m.modalRows.removeChildrenIndex(m.modalRows.getChildCount(), 0)
    t = ssLabel("Unpair this device?", 36, 30, 828, 24, m.theme.text_primary, true, "left")
    m.modalRows.appendChild(t)
    body = ssLabel("This clears your pinned certificate and device token from Android Keystore. You'll need a new pairing code to reconnect.", 36, 76, 828, 17, m.theme.text_secondary, false, "left")
    body.height = 90
    m.modalRows.appendChild(body)
    ub = ssRect(36, 200, 828, 56, m.theme.panel_solid)
    m.modalRows.appendChild(ub)
    ul = ssLabel("Unpair", 36, 210, 828, 18, m.theme.danger, true, "center")
    m.modalRows.appendChild(ul)
    cb = ssRect(36, 272, 828, 56, m.theme.panel_solid)
    m.modalRows.appendChild(cb)
    cl = ssLabel("Cancel", 36, 282, 828, 18, m.theme.text_primary, true, "center")
    m.modalRows.appendChild(cl)
    paintModalFocus()
end sub

sub closeUnpairModal()
    m.modalOpen = false
    m.modalGroup.visible = false
    if m.modalFocusRect <> invalid
        if m.modalFocusRect.getParent() <> invalid then m.modalFocusRect.getParent().removeChild(m.modalFocusRect)
        m.modalFocusRect = invalid
    end if
end sub

sub paintModalFocus()
    if m.modalFocusRect <> invalid
        if m.modalFocusRect.getParent() <> invalid then m.modalFocusRect.getParent().removeChild(m.modalFocusRect)
        m.modalFocusRect = invalid
    end if
    if not m.modalOpen then return
    y = 197
    if m.modalIdx = 1 then y = 269
    fr = ssRect(31, y, 838, 62, thAlpha(m.theme.accent, "3A"))
    m.modalRows.appendChild(fr)
    m.modalFocusRect = fr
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
' Every change writes the device prefs whole (dpSave),
' the way Android's updateEq writes its prefs.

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
    m.eqRowsData = rows
end sub

sub paintEqSheet()
    buildEqRowsData()
    m.eqRows.removeChildrenIndex(m.eqRows.getChildCount(), 0)
    m.eqFocusRect = invalid
    prefs = m.devicePrefs
    m.eqRows.appendChild(ssLabel("Equalizer", 36, 28, 828, 24, m.theme.text_primary, true, "left"))
    m.eqRows.appendChild(ssLabel("Changes how music sounds on this device.", 36, 66, 828, 15, m.theme.text_secondary, false, "left"))
    m.eqRows.appendChild(ssLabel("PRESET", 36, 190, 400, 14, m.theme.text_secondary, true, "left"))
    m.eqRows.appendChild(ssLabel("BANDS", 36, 534, 400, 14, m.theme.text_secondary, true, "left"))
    gains = pbEqGainsFor(prefs.eq_preset, prefs.eq_custom)
    for i = 0 to m.eqRowsData.Count() - 1
        r = m.eqRowsData[i]
        if i = m.eqIdx
            fr = ssRect(r.x - 5, r.y - 3, r.w + 10, r.h + 6, thAlpha(m.theme.accent, "3A"))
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

sub eqSave()
    dpSave(m.devicePrefs)
    pulseSaved()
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
    m.devicePrefs.eq_enabled = true
    m.devicePrefs.eq_preset = "custom"
    m.devicePrefs.eq_custom = pbEqFormatCustom(gains)
    eqSave()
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
            m.devicePrefs.eq_enabled = not m.devicePrefs.eq_enabled
            eqSave()
        else if r.kind = "preset"
            m.devicePrefs.eq_enabled = true
            m.devicePrefs.eq_preset = r.key
            eqSave()
        end if
        return true
    end if
    return true
end function
