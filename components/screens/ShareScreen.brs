' ShareScreen — the shared item's landing card.
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of SocialScreens.kt's
' ShareDetailScreen + playShare / sharePage and
' Social.kt's ReactionTray words, at Android main
' dece11d (0.8.4). Parsing and rules live in
' source/player/sharelogic.brs; this file owns load
' orchestration, rendering and focus.
'
' Endpoints (PlayerApiClient): GET /api/player/social/
' share/{id}; GET /api/player/social (the hub's enabled
' gate); POST /api/player/social/share/{id}/reply;
' DELETE /api/player/social/share/{id}.
'
' DIVERGENCE: Android blurs the backdrop artwork; the
' port draws it full-bleed under the usual dark overlay
' (no blur exists on Roku — DetailScreen's precedent).
' DIVERGENCE: the sender's reaction and the tray's
' glyphs are Android's animated Noto emoji assets; the
' port renders the same emojis' unicode characters as
' text (device font coverage varies).
' DIVERGENCE: the back-arrow card Android draws at the
' top-left is not a focus stop here; the remote's Back
' pops the screen, as everywhere in this port.
' NOTE: Android also refreshes the shares inbox on open
' (ShareInbox.refresh) — that only feeds Home's "Sent
' to you" row and badge, neither built yet; the port
' doesn't fire it (see the study).

sub init()
    m.canvasRect = m.top.findNode("canvasRect")
    m.bgGroup = m.top.findNode("bgGroup")
    m.cardGroup = m.top.findNode("cardGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.errorGroup = m.top.findNode("errorGroup")
    m.errorLabel = m.top.findNode("errorLabel")
    m.clockLabel = m.top.findNode("clockLabel")
    m.theme = thDefaultTheme()
    m.clockTimer = CreateObject("roSGNode", "Timer")
    m.clockTimer.duration = 15
    m.clockTimer.repeat = true
    m.clockTimer.observeField("fire", "onClockTimer")
    m.top.appendChild(m.clockTimer)
    resetShareState()
    updateClock()
    m.clockTimer.control = "start"
end sub

sub onThemeData()
    td = m.top.themeData
    if td <> invalid and rkType(td) = "roAssociativeArray" and td.Count() > 0
        m.theme = td
        if m.canvasRect <> invalid then m.canvasRect.color = m.theme.bg
    end if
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

sub resetShareState()
    m.loaded = false
    m.revoked = false
    m.baseUrl = ""
    m.share = invalid
    m.mine = false
    m.socialEnabled = false
    m.socialDone = false
    m.trayExpanded = false
    m.replyBackup = ""
    m.rows = []
    m.focusRowIdx = 0
    m.attempt = 0
end sub

' ------------------------------------------------------------ load

sub startShare()
    m.attempt = m.attempt + 1
    keepAttempt = m.attempt
    resetShareState()
    m.attempt = keepAttempt
    record = vaultLoad()
    if record = invalid
        m.top.deviceRevoked = true
        return
    end if
    m.baseUrl = record.last_working_base_url
    while right(m.baseUrl, 1) = "/"
        m.baseUrl = left(m.baseUrl, len(m.baseUrl) - 1)
    end while
    m.loadingGroup.visible = true
    m.errorGroup.visible = false
    fireApi("share", "get", "/api/player/social/share/" + m.top.shareId, "")
    fireApi("social", "get", "/api/player/social", "")
end sub

sub fireApi(tag as string, operation as string, path as string, body as string)
    task = CreateObject("roSGNode", "ApiTask")
    if task = invalid
        onApiResult(tag, "unreachable", invalid)
        return
    end if
    m.top.appendChild(task)
    task.observeField("outcome", "onApiOutcomeField")
    task.tag = tag
    task.epoch = m.attempt
    task.operation = operation
    task.path = path
    task.body = body
    task.control = "RUN"
end sub

sub onApiOutcomeField(event as object)
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid then return
    tag = task.tag
    outcome = task.outcome
    data = task.data
    attempt = task.epoch
    m.top.removeChild(task)
    if attempt <> m.attempt then return
    onApiResult(tag, outcome, data)
end sub

sub onApiResult(tag as string, outcome as string, data as dynamic)
    if outcome = "unauthorized"
        if not m.revoked
            m.revoked = true
            m.top.deviceRevoked = true
        end if
        return
    end if
    if tag = "social"
        m.socialDone = true
        if outcome = "success" then m.socialEnabled = shParseSocialEnabled(data)
        if m.loaded then buildCard()
        return
    end if
    if tag = "reply"
        if outcome = "success"
            env = shParseShareEnvelope(data)
            if env <> invalid and m.share <> invalid
                keepFrom = m.share.fromP
                keepTo = m.share.toP
                m.share = env.share
                m.share.fromP = keepFrom
                m.share.toP = keepTo
            end if
        else if m.share <> invalid
            ' a failed reply undoes the optimistic flip
            m.share.replyEmoji = m.replyBackup
        end if
        buildCard()
        return
    end if
    if tag = "hide"
        ' Android calls hideShare, refreshes the inbox
        ' and goes Back WITHOUT checking the result
        ' (SocialScreens.kt's hide row): the pop happens
        ' whatever came back. (The inbox refresh stays
        ' unported — it only feeds Home's "Sent to you"
        ' row; see the header note.)
        m.top.closeRequest = true
        return
    end if
    ' the share itself
    if outcome = "success"
        env = shParseShareEnvelope(data)
        if env = invalid
            showShareError("This isn't here any more.")
            return
        end if
        m.share = env.share
        m.mine = env.mine
        m.loaded = true
        m.loadingGroup.visible = false
        buildCard()
    else if outcome = "http_error"
        showShareError("This isn't here any more.")
    else
        showShareError("Couldn't open it.")
    end if
end sub

sub showShareError(text as string)
    m.loadingGroup.visible = false
    m.errorLabel.text = text
    m.errorGroup.visible = true
end sub

' ------------------------------------------------------------ card

function shLabel(text as string, x as integer, y as integer, w as integer, h as integer, font as string, color as string) as object
    lab = CreateObject("roSGNode", "Label")
    lab.translation = [x, y]
    lab.width = w
    lab.height = h
    lab.font = font
    lab.color = color
    lab.text = text
    return lab
end function

function shPill(x as integer, y as integer, text as string, h as integer) as object
    w = len(text) * 11 + 40
    g = CreateObject("roSGNode", "Group")
    g.translation = [x, y]
    bg = CreateObject("roSGNode", "Rectangle")
    bg.width = w
    bg.height = h
    g.appendChild(bg)
    lab = CreateObject("roSGNode", "Label")
    lab.width = w
    lab.height = h
    lab.horizAlign = "center"
    lab.vertAlign = "center"
    lab.font = "font:MediumBoldSystemFont"
    lab.text = text
    g.appendChild(lab)
    return { group: g, bg: bg, label: lab, x: x, w: w }
end function

sub buildBackdrop()
    while m.bgGroup.getChildCount() > 0
        m.bgGroup.removeChildIndex(0)
    end while
    url = shBackdropUrl(m.share, m.baseUrl)
    if url <> ""
        p = CreateObject("roSGNode", "Poster")
        p.width = 1620
        p.height = 1080
        p.loadDisplayMode = "scaleToFill"
        rkArt(p, url)
        m.bgGroup.appendChild(p)
    end if
    shade = CreateObject("roSGNode", "Rectangle")
    shade.width = 1620
    shade.height = 1080
    shade.color = "0x000000B8"
    m.bgGroup.appendChild(shade)
end sub

sub buildCard()
    if m.share = invalid then return
    buildBackdrop()
    while m.cardGroup.getChildCount() > 0
        m.cardGroup.removeChildIndex(0)
    end while
    m.rows = []
    s = m.share
    g = CreateObject("roSGNode", "Group")
    m.cardGroup.appendChild(g)
    cx = 320
    y = 64
    ' who row: avatar disc + the who line + the age
    who = shWho(s, m.mine)
    disc = CreateObject("roSGNode", "Rectangle")
    disc.translation = [cx, y]
    disc.width = 56
    disc.height = 56
    disc.color = shPersonColor(who.person.avatarColor, who.profileId)
    g.appendChild(disc)
    avatarUrl = hmResolveArtwork(m.baseUrl, who.person.avatarUrl)
    if avatarUrl <> ""
        av = CreateObject("roSGNode", "Poster")
        av.translation = [cx, y]
        av.width = 56
        av.height = 56
        av.loadDisplayMode = "scaleToFill"
        rkArt(av, avatarUrl)
        g.appendChild(av)
    else if who.person.name <> ""
        ini = shLabel(ucase(left(who.person.name, 1)), cx, y, 56, 56, "font:MediumBoldSystemFont", "0xFFFFFFFF")
        ini.horizAlign = "center"
        ini.vertAlign = "center"
        g.appendChild(ini)
    end if
    g.appendChild(shLabel(shWhoLine(s, m.mine), cx + 72, y + 2, 800, 30, "font:MediumBoldSystemFont", "0xFFFFFFFF"))
    dt = CreateObject("roDateTime")
    dt.FromSeconds(int(s.createdAt))
    dt.ToLocalTime()
    months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    createdLabel = months[dt.GetMonth() - 1] + " " + iplIntStr(dt.GetDayOfMonth())
    nowDt = CreateObject("roDateTime")
    ageText = shAgeOf(s.createdAt, nowDt.AsSeconds() * 1.0, createdLabel)
    g.appendChild(shLabel(ageText, cx + 72, y + 32, 800, 24, "font:SmallSystemFont", "0xFFFFFF9E"))
    y = y + 72
    ' the picture: 16:9, at most 520 wide on the TV face
    artUrl = shBackdropUrl(s, m.baseUrl)
    picG = CreateObject("roSGNode", "Group")
    picG.translation = [cx, y]
    g.appendChild(picG)
    picBg = CreateObject("roSGNode", "Rectangle")
    picBg.width = 520
    picBg.height = 293
    picBg.color = "0xFFFFFF14"
    picG.appendChild(picBg)
    if artUrl <> ""
        pic = CreateObject("roSGNode", "Poster")
        pic.width = 520
        pic.height = 293
        pic.loadDisplayMode = "scaleToFill"
        rkArt(pic, artUrl)
        picG.appendChild(pic)
    end if
    if s.hasAt
        chip = CreateObject("roSGNode", "Rectangle")
        chip.translation = [12, 293 - 40]
        chip.width = 110
        chip.height = 28
        chip.color = "0x00000099"
        picG.appendChild(chip)
        picG.appendChild(shLabel(shFormatMoment(s.at), 12, 293 - 40, 110, 28, "font:SmallBoldSystemFont", "0xFFFFFFFF"))
    end if
    emojiChar = shEmojiChar(s.emoji)
    if emojiChar <> ""
        eg = shLabel(emojiChar, cx + 520 - 84, y - 18, 72, 72, "font:LargeBoldSystemFont", "0xFFFFFFFF")
        g.appendChild(eg)
    end if
    y = y + 293 + 20
    ' title, subtitle, the note
    titleLab = shLabel(s.title, cx, y, 980, 48, "font:LargeBoldSystemFont", "0xFFFFFFFF")
    g.appendChild(titleLab)
    y = y + 52
    if s.subtitle <> ""
        g.appendChild(shLabel(s.subtitle, cx, y, 980, 30, "font:MediumSystemFont", "0xFFFFFFCC"))
        y = y + 38
    end if
    if s.message <> ""
        bubble = CreateObject("roSGNode", "Rectangle")
        bubble.translation = [cx, y]
        bubble.width = 700
        bubble.height = 56
        bubble.color = "0xFFFFFF14"
        g.appendChild(bubble)
        g.appendChild(shLabel("“" + s.message + "”", cx + 16, y + 8, 668, 40, "font:MediumSystemFont", "0xFFFFFFFF"))
        y = y + 72
    end if
    ' the buttons row
    btns = []
    bx = cx
    primary = { id: "primary", label: shPrimaryLabel(s) }
    btns.Push(primary)
    if s.hasAt then btns.Push({ id: "start", label: "From the start" })
    page = shSharePage(s)
    if page <> invalid and s.itemType <> "show" and s.itemType <> "album"
        btns.Push({ id: "details", label: "Details" })
    end if
    nodes = []
    for each b in btns
        pill = shPill(bx, y, b.label, 51)
        g.appendChild(pill.group)
        pill.def = b
        pill.primary = (b.id = "primary")
        nodes.Push(pill)
        bx = bx + pill.w + 12
    end for
    m.rows.Push({ id: "buttons", nodes: nodes, focusIdx: 0 })
    y = y + 51 + 22
    if m.mine
        line = shStateLine(s)
        g.appendChild(shLabel(line, cx, y, 900, 30, "font:MediumSystemFont", "0xFFFFFFCC"))
        y = y + 38
        if s.replyEmoji <> ""
            g.appendChild(shLabel("They reacted " + shEmojiChar(s.replyEmoji), cx, y, 900, 30, "font:MediumSystemFont", "0xFFFFFFFF"))
            y = y + 38
        end if
    else if m.socialEnabled
        g.appendChild(shLabel("Send something back", cx, y, 900, 30, "font:MediumBoldSystemFont", "0xFFFFFFFF"))
        y = y + 42
        ' the reaction tray: the quick six, or all 18
        ' once expanded; the expansion stop rides last
        emojis = shQuickEmojis()
        if m.trayExpanded then emojis = shEmojis()
        nodes = []
        ex = cx
        for each e in emojis
            pill = shPill(ex, y, e.char, 51)
            g.appendChild(pill.group)
            pill.def = { id: "emoji", emoji: e }
            pill.sel = (s.replyEmoji = e.id)
            nodes.Push(pill)
            ex = ex + pill.w + 10
        end for
        if not m.trayExpanded
            pill = shPill(ex, y, "More", 51)
            g.appendChild(pill.group)
            pill.def = { id: "more" }
            pill.sel = false
            nodes.Push(pill)
        end if
        m.rows.Push({ id: "tray", nodes: nodes, focusIdx: 0 })
        y = y + 51 + 18
        nodes = []
        pill = shPill(cx, y, "Take it off my list", 51)
        g.appendChild(pill.group)
        pill.def = { id: "hide" }
        pill.sel = false
        nodes.Push(pill)
        m.rows.Push({ id: "hide", nodes: nodes, focusIdx: 0 })
        y = y + 51
    end if
    if m.focusRowIdx >= m.rows.Count() then m.focusRowIdx = 0
    applyShareFocus()
end sub

sub applyShareFocus()
    for ri = 0 to m.rows.Count() - 1
        row = m.rows[ri]
        focused = (ri = m.focusRowIdx)
        for ni = 0 to row.nodes.Count() - 1
            nd = row.nodes[ni]
            if focused and ni = row.focusIdx
                nd.bg.color = "0xFFFFFFFF"
                nd.label.color = m.theme.ink
            else if nd.DoesExist("sel") and nd.sel
                nd.bg.color = thAlpha(m.theme.accent, "52")
                nd.label.color = "0xFFFFFFFF"
            else if nd.DoesExist("primary") and nd.primary
                nd.bg.color = m.theme.accent
                nd.label.color = "0xFFFFFFFF"
            else
                nd.bg.color = "0xFFFFFF1F"
                nd.label.color = "0xFFFFFFFF"
            end if
        end for
    end for
end sub

' ------------------------------------------------------------ actions

sub pressShareStop(row as object)
    nd = row.nodes[row.focusIdx]
    def = nd.def
    if row.id = "buttons"
        if def.id = "primary" then activateShare(true)
        if def.id = "start" then activateShare(false)
        if def.id = "details"
            page = shSharePage(m.share)
            if page <> invalid then emitShareNavigate(page)
        end if
        return
    end if
    if row.id = "tray"
        if def.id = "more"
            m.trayExpanded = true
            buildCard()
            return
        end if
        if def.id = "emoji" then pickEmoji(def.emoji.id)
        return
    end if
    if row.id = "hide"
        fireApi("hide", "delete", "/api/player/social/share/" + m.top.shareId, "")
        return
    end if
end sub

sub activateShare(fromMoment as boolean)
    tgt = shPlayTarget(m.share, fromMoment, m.baseUrl)
    if tgt = invalid then return
    if tgt.mode = "page"
        emitShareNavigate(tgt.nav)
    else
        m.top.playRequest = tgt.playable
    end if
end sub

sub emitShareNavigate(page as object)
    out = { destination: page.destination, id: "", season: -1, episode: -1, highlightTrackId: "", channelName: "", name: "" }
    if page.DoesExist("id") then out.id = page.id
    if page.DoesExist("episode") then out.episode = page.episode
    if page.DoesExist("highlightTrackId") then out.highlightTrackId = page.highlightTrackId
    m.top.navigateRequest = out
end sub

sub pickEmoji(emojiId as string)
    if m.share = invalid then return
    m.replyBackup = m.share.replyEmoji
    if m.share.replyEmoji = emojiId
        m.share.replyEmoji = ""
    else
        m.share.replyEmoji = emojiId
    end if
    fireApi("reply", "post", "/api/player/social/share/" + m.top.shareId + "/reply", shReplyBody(emojiId))
    buildCard()
end sub

' ------------------------------------------------------------ keys

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return true
    if m.errorGroup.visible
        if key = "back" then return false
        return true
    end if
    if not m.loaded
        if key = "back" then return false
        return true
    end if
    if key = "back" then return false
    if key = "options" then return true
    if m.rows.Count() = 0 then return true
    row = m.rows[m.focusRowIdx]
    if key = "right"
        if row.focusIdx < row.nodes.Count() - 1
            row.focusIdx = row.focusIdx + 1
            applyShareFocus()
        end if
        return true
    else if key = "left"
        if row.focusIdx > 0
            row.focusIdx = row.focusIdx - 1
            applyShareFocus()
            return true
        end if
        return false
    else if key = "down"
        if m.focusRowIdx < m.rows.Count() - 1
            m.focusRowIdx = m.focusRowIdx + 1
            applyShareFocus()
        end if
        return true
    else if key = "up"
        if m.focusRowIdx > 0
            m.focusRowIdx = m.focusRowIdx - 1
            applyShareFocus()
            return true
        end if
        return false
    else if key = "OK"
        pressShareStop(row)
        return true
    end if
    return true
end function
