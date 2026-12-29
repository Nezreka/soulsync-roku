' ShareScreen — the shared item's landing card.
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of SocialScreens.kt's
' ShareDetailScreen + playShare / sharePage and
' Social.kt's ReactionTray words, at Android main
' ee39d5e6 (0.8.5). Parsing and rules live in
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
' DIVERGENCE: Android's card column scrolls (a full
' share is taller than the frame at TV scale); the
' port keeps its stops in one card group and follows
' the focused stop with the group's offset — the same
' scroll, ridden by focus instead of a scroll state.
' DIVERGENCE: the note bubble's small top-left corner
' (4 dp against 20 dp elsewhere) has no stand-in in
' the port's uniform-radius assets; the bubble draws
' at a uniform 20 dp radius.
' NOTE: Android also refreshes the shares inbox on open
' (ShareInbox.refresh) — that only feeds Home's "Sent
' to you" row and badge, neither built yet; the port
' doesn't fire it (see the study).

sub init()
    m.canvasRect = m.top.findNode("canvasRect")
    m.bgGroup = m.top.findNode("bgGroup")
    m.cardGroup = m.top.findNode("cardGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.loadingLabel = m.top.findNode("loadingLabel")
    m.errorGroup = m.top.findNode("errorGroup")
    m.errorLabel = m.top.findNode("errorLabel")
    m.clockGroup = m.top.findNode("clockGroup")
    m.theme = thDefaultTheme()
    if m.loadingLabel <> invalid
        m.loadingLabel.font = uiFont(14, "regular")
        m.loadingLabel.color = m.theme.text_soft
    end if
    if m.errorLabel <> invalid
        m.errorLabel.font = uiFont(16, "regular")
        m.errorLabel.color = m.theme.text_soft
    end if
    m.clockTimer = CreateObject("roSGNode", "Timer")
    m.clockTimer.duration = 15
    m.clockTimer.repeat = true
    m.clockTimer.observeField("fire", "onClockTimer")
    m.top.appendChild(m.clockTimer)
    resetShareState()
    shBuildClock()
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

' The clock pill (TvDetailTopRightHud, DetailScreen's
' dtBuildClock): top-right, black 36%, a 1 dp white-12%
' ring, 13 sp SemiBold.
sub shBuildClock()
    while m.clockGroup.getChildCount() > 0
        m.clockGroup.removeChildIndex(0)
    end while
    m.clockLabel = uiLabel("", 0, 0, 10, 34, 13, "semibold", "0xFFFFFFFF", "center")
    w = uiTextWidth("12:00 AM", 13, "semibold") + 48
    g = uiGroup(1920 - 48 - w, 32)
    g.appendChild(uiRound(0, 0, w, 44, 22, "0x0000005C"))
    g.appendChild(uiRing(0, 0, w, 44, 22, 2, "0xFFFFFF1F"))
    m.clockLabel.translation = [0, 5]
    m.clockLabel.width = w
    g.appendChild(m.clockLabel)
    m.clockGroup.appendChild(g)
    m.clockPill = g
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
    m.rowYs = {}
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

function shText(text as string, x as integer, y as integer, w as integer, h as integer, sp as float, weight as string, color as string, align as string) as object
    return uiLabel(text, x, y, w, h, sp, weight, color, align)
end function

' Greedy word-wrap line count at a uiTextWidth measure
' (DetailScreen's dtWrapCount).
function shWrapCount(text as string, sp as float, weight as string, w as integer) as integer
    if text = "" then return 0
    words = text.Split(" ")
    lines = 1
    cur = 0
    spaceW = uiTextWidth(" ", sp, weight)
    for each word in words
        ww = uiTextWidth(word, sp, weight)
        if cur = 0
            cur = ww
        else if cur + spaceW + ww <= w
            cur = cur + spaceW + ww
        else
            lines = lines + 1
            cur = ww
        end if
    end for
    return lines
end function

' The backdrop: the picture full-bleed, dimmed under
' the theme's bg, with the bg taking over down the
' frame (Android's vertical gradient: black-35% at
' the top into solid BgPrimary; the blur itself is
' the header divergence).
sub buildBackdrop()
    while m.bgGroup.getChildCount() > 0
        m.bgGroup.removeChildIndex(0)
    end while
    url = shBackdropUrl(m.share, m.baseUrl)
    if url <> ""
        p = CreateObject("roSGNode", "Poster")
        p.width = 1920
        p.height = 1080
        p.loadDisplayMode = "scaleToFill"
        rkArt(p, url)
        m.bgGroup.appendChild(p)
    end if
    shade = CreateObject("roSGNode", "Rectangle")
    shade.width = 1920
    shade.height = 1080
    shade.color = thAlpha(m.theme.bg, "8C")
    m.bgGroup.appendChild(shade)
    m.bgGroup.appendChild(uiGradient("grad_v", 0, 540, 1920, 540, m.theme.bg))
    m.bgGroup.appendChild(uiGradient("grad_vignette", 0, 0, 1920, 486, "0x000000FF"))
end sub

' A BigButton (SocialScreens.kt): 50 dp tall, a full
' pill; primary rides the Accent→AccentLight
' gradient (the port's flat Accent stand-in) with
' OnAccent words, the plain one a white-12%→8%
' gradient (flat white-10%) with white words; a
' 24 dp icon with a 6 dp gap when there is one, the
' label 15 sp Bold, padding h 20 dp. Focus is the
' TV control look: white fill, ink words.
function shBigButton(x as integer, y as integer, text as string, iconName as string, primary as boolean) as object
    tw = uiTextWidth(text, 15, "bold")
    iconW = 0
    if iconName <> "" then iconW = 60
    w = 40 + iconW + tw + 40
    g = uiGroup(x, y)
    bgRest = "0xFFFFFF1A"
    fgRest = "0xFFFFFFFF"
    if primary
        bgRest = m.theme.accent
        fgRest = m.theme.on_accent
    end if
    bg = uiRound(0, 0, w, 100, 50, bgRest)
    g.appendChild(bg)
    icon = invalid
    tx = 40
    if iconName <> ""
        icon = uiIcon(iconName, 40, 26, 48, fgRest)
        g.appendChild(icon)
        tx = 40 + 60
    end if
    lab = uiLabel(text, tx, 0, w - tx - 20, 100, 15, "bold", fgRest, "left")
    g.appendChild(lab)
    return { group: g, bg: bg, icon: icon, label: lab, x: x, w: w, bgRest: bgRest, fgRest: fgRest, primary: primary }
end function

' One ReactionChoice (Social.kt): a 58 dp circle —
' the glyph at 44 dp centred; selected rides an
' Accent-28% fill with a 2 dp AccentLight ring,
' focused a white-16% fill, and the glyph itself
' lifts (1.28 focused, 1.12 selected).
function shEmojiChoice(x as integer, y as integer, char as string, selected as boolean) as object
    g = uiGroup(x, y)
    bgRest = "0x00000000"
    if selected then bgRest = thAlpha(m.theme.accent, "47")
    bg = uiRound(0, 0, 116, 116, 58, bgRest)
    g.appendChild(bg)
    ring = uiRing(0, 0, 116, 116, 58, 4, m.theme.accent_light)
    ring.visible = selected
    g.appendChild(ring)
    lab = CreateObject("roSGNode", "Label")
    lab.translation = [0, 0]
    lab.width = 116
    lab.height = 116
    lab.horizAlign = "center"
    lab.vertAlign = "center"
    lab.font = "font:LargeBoldSystemFont"
    lab.color = "0xFFFFFFFF"
    lab.text = char
    g.appendChild(lab)
    return { group: g, bg: bg, ring: ring, label: lab, x: x, w: 116, sel: selected }
end function

sub buildCard()
    if m.share = invalid then return
    buildBackdrop()
    while m.cardGroup.getChildCount() > 0
        m.cardGroup.removeChildIndex(0)
    end while
    m.cardGroup.translation = [0, 0]
    m.rows = []
    m.rowYs = {}
    s = m.share
    g = CreateObject("roSGNode", "Group")
    m.cardGroup.appendChild(g)
    y = 128
    ' who sent it: a 40 dp avatar, then the who line
    ' 15 sp Bold over the age 12 sp TextSecondary; the
    ' row centres as a block (the column's alignment)
    who = shWho(s, m.mine)
    whoLine = shWhoLine(s, m.mine)
    dt = CreateObject("roDateTime")
    dt.FromSeconds(int(s.createdAt))
    dt.ToLocalTime()
    months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    createdLabel = months[dt.GetMonth() - 1] + " " + iplIntStr(dt.GetDayOfMonth())
    nowDt = CreateObject("roDateTime")
    ageText = shAgeOf(s.createdAt, nowDt.AsSeconds() * 1.0, createdLabel)
    nameW = uiTextWidth(whoLine, 15, "bold")
    ageW = uiTextWidth(ageText, 12, "regular")
    textW = nameW
    if ageW > textW then textW = ageW
    rowW = 80 + 20 + textW
    ax = int(960 - rowW / 2)
    avatarUrl = hmResolveArtwork(m.baseUrl, who.person.avatarUrl)
    art = uiArt(avatarUrl, ax, y, 80, 80, 40, shPersonColor(who.person.avatarColor, who.profileId))
    g.appendChild(art.group)
    if avatarUrl = "" and who.person.name <> ""
        ini = shText(ucase(left(who.person.name, 1)), ax, y, 80, 80, 17, "semibold", "0xFFFFFFFF", "center")
        g.appendChild(ini)
    end if
    g.appendChild(shText(whoLine, ax + 100, y + 6, textW + 4, 36, 15, "bold", "0xFFFFFFFF", "left"))
    g.appendChild(shText(ageText, ax + 100, y + 44, textW + 4, 29, 12, "regular", m.theme.text_secondary, "left"))
    y = y + 80 + 36
    ' the picture: up to 520 dp wide at 16:9, r 20 dp,
    ' a white-5% fill and a 1 dp white-10% ring; the
    ' moment chip rides its bottom-left, the sender's
    ' reaction its top-right corner
    artUrl = shBackdropUrl(s, m.baseUrl)
    g.appendChild(uiRound(440, y, 1040, 585, 40, "0xFFFFFF0D"))
    if artUrl <> ""
        pic = uiArt(artUrl, 440, y, 1040, 585, 40, "")
        g.appendChild(pic.group)
    end if
    g.appendChild(uiRing(440, y, 1040, 585, 40, 2, "0xFFFFFF1A"))
    if s.hasAt
        moment = shFormatMoment(s.at)
        chipW = 20 + 28 + 10 + uiTextWidth(moment, 13, "bold") + 20
        chipX = 440 + 24
        chipY = y + 585 - 24 - 48
        g.appendChild(uiRound(chipX, chipY, chipW, 48, 24, "0x00000099"))
        g.appendChild(uiIcon("schedule", chipX + 20, chipY + 10, 28, "0xFFFFFFFF"))
        g.appendChild(shText(moment, chipX + 58, chipY, chipW - 58, 48, 13, "bold", "0xFFFFFFFF", "left"))
    end if
    emojiChar = shEmojiChar(s.emoji)
    if emojiChar <> ""
        eg = CreateObject("roSGNode", "Label")
        eg.translation = [1372, y - 44]
        eg.width = 144
        eg.height = 144
        eg.horizAlign = "center"
        eg.vertAlign = "center"
        eg.font = "font:LargeBoldSystemFont"
        eg.color = "0xFFFFFFFF"
        eg.text = emojiChar
        g.appendChild(eg)
    end if
    y = y + 585 + 36
    ' the title 34 sp ExtraBold (up to 2 lines), the
    ' subtitle 15 sp TextSoft under it, both centred
    titleLines = shWrapCount(s.title, 34, "extrabold", 1600)
    if titleLines > 2 then titleLines = 2
    if titleLines < 1 then titleLines = 1
    tp = uiParagraph(s.title, 160, y, 1600, 34, 41, 2, "extrabold", "0xFFFFFFFF")
    tp.horizAlign = "center"
    g.appendChild(tp)
    y = y + titleLines * 82 + 4
    if s.subtitle <> ""
        g.appendChild(shText(s.subtitle, 160, y, 1600, 36, 15, "regular", m.theme.text_soft, "center"))
        y = y + 36 + 4
    end if
    if s.message <> ""
        y = y + 32
        noteText = "“" + s.message + "”"
        bw = uiTextWidth(noteText, 16, "regular") + 64
        lines = 1
        if bw > 1264
            bw = 1264
            lines = shWrapCount(noteText, 16, "regular", 1200)
        end if
        bh = lines * 44 + 48
        bx = int(960 - bw / 2)
        g.appendChild(uiRound(bx, y, bw, bh, 40, "0xFFFFFF17"))
        g.appendChild(uiRing(bx, y, bw, bh, 40, 2, "0xFFFFFF1A"))
        g.appendChild(uiParagraph(noteText, bx + 32, y + 24, bw - 64, 16, 22, lines, "regular", "0xFFFFFFFF"))
        y = y + bh
    end if
    y = y + 44
    ' the buttons row (BigButtons, 10 dp apart)
    btns = []
    primary = { id: "primary", label: shPrimaryLabel(s), icon: "play_arrow", primary: true }
    btns.Push(primary)
    if s.hasAt then btns.Push({ id: "start", label: "From the start", icon: "", primary: false })
    page = shSharePage(s)
    if page <> invalid and s.itemType <> "show" and s.itemType <> "album"
        btns.Push({ id: "details", label: "Details", icon: "info_outlined", primary: false })
    end if
    totalW = 0
    for each b in btns
        b.w = 40 + uiTextWidth(b.label, 15, "bold") + 40
        if b.icon <> "" then b.w = b.w + 60
        totalW = totalW + b.w
    end for
    totalW = totalW + 20 * (btns.Count() - 1)
    bx = int(960 - totalW / 2)
    nodes = []
    for each b in btns
        pill = shBigButton(bx, y, b.label, b.icon, b.primary)
        g.appendChild(pill.group)
        pill.def = b
        nodes.Push(pill)
        bx = bx + pill.w + 20
    end for
    m.rows.Push({ id: "buttons", nodes: nodes, focusIdx: 0 })
    m.rowYs["buttons"] = y
    y = y + 100 + 52
    if m.mine
        line = shStateLine(s)
        stateW = uiTextWidth(line, 14, "regular")
        reactW = 0
        if s.replyEmoji <> "" then reactW = 16 + uiTextWidth("They reacted", 14, "regular") + 8 + 56
        lineW = stateW + reactW
        lx = int(960 - lineW / 2)
        g.appendChild(shText(line, lx, y, stateW + 4, 34, 14, "regular", m.theme.text_soft, "left"))
        if s.replyEmoji <> ""
            rx = lx + stateW + 16
            g.appendChild(shText("They reacted", rx, y, uiTextWidth("They reacted", 14, "regular") + 4, 34, 14, "regular", m.theme.text_soft, "left"))
            rl = CreateObject("roSGNode", "Label")
            rl.translation = [rx + uiTextWidth("They reacted", 14, "regular") + 8, y - 11]
            rl.width = 56
            rl.height = 56
            rl.horizAlign = "center"
            rl.vertAlign = "center"
            rl.font = "font:LargeBoldSystemFont"
            rl.color = "0xFFFFFFFF"
            rl.text = shEmojiChar(s.replyEmoji)
            g.appendChild(rl)
        end if
        y = y + 34
    else if m.socialEnabled
        g.appendChild(shText("Send something back", 160, y, 1600, 29, 12, "semibold", m.theme.text_secondary, "center"))
        y = y + 29 + 16
        ' the reaction tray (Social.kt's ReactionTray):
        ' a glass capsule, r 28 dp, white-14% ring —
        ' the quick six at 44 dp in 58 dp circles, the
        ' more toggle a 35 dp circle after them; opened,
        ' the rest wrap six to a row under the first
        emojis = shQuickEmojis()
        if m.trayExpanded then emojis = shEmojis()
        capW = 834
        capH = 132
        if m.trayExpanded then capH = 372
        capX = int(960 - capW / 2)
        g.appendChild(uiRound(capX, y, capW, capH, 56, thAlpha(m.theme.panel_solid, "EB")))
        g.appendChild(uiRing(capX, y, capW, capH, 56, 2, "0xFFFFFF24"))
        nodes = []
        quick = shQuickEmojis()
        for i = 0 to quick.Count() - 1
            e = quick[i]
            pill = shEmojiChoice(capX + 20 + i * 120, y + 8, e.char, s.replyEmoji = e.id)
            g.appendChild(pill.group)
            pill.def = { id: "emoji", emoji: e }
            nodes.Push(pill)
        end for
        if m.trayExpanded
            rest = []
            for i = 6 to emojis.Count() - 1
                rest.Push(emojis[i])
            end for
            for i = 0 to rest.Count() - 1
                e = rest[i]
                rowI = i \ 6
                colI = i mod 6
                pill = shEmojiChoice(capX + 69 + colI * 120, y + 132 + rowI * 116, e.char, s.replyEmoji = e.id)
                g.appendChild(pill.group)
                pill.def = { id: "emoji", emoji: e }
                nodes.Push(pill)
            end for
        else
            tg = uiGroup(capX + 744, y + 31)
            tbg = uiRound(0, 0, 70, 70, 35, "0xFFFFFF1A")
            tg.appendChild(tbg)
            ticon = uiIcon("add", 19, 19, 32, "0xFFFFFFFF")
            tg.appendChild(ticon)
            moreNode = { group: tg, bg: tbg, icon: ticon, x: capX + 744, w: 70 }
            moreNode.def = { id: "more" }
            moreNode.sel = false
            g.appendChild(tg)
            nodes.Push(moreNode)
        end if
        m.rows.Push({ id: "tray", nodes: nodes, focusIdx: 0 })
        m.rowYs["tray"] = y
        y = y + capH + 36
        nodes = []
        hideText = "Take it off my list"
        hideW = 24 + 32 + 12 + uiTextWidth(hideText, 13, "regular") + 24
        hx = int(960 - hideW / 2)
        hg = uiGroup(hx, y)
        hbg = uiRound(0, 0, hideW, 64, 32, "0x00000000")
        hg.appendChild(hbg)
        hicon = uiIcon("visibility_off_outlined", 24, 16, 32, m.theme.text_secondary)
        hg.appendChild(hicon)
        hlab = uiLabel(hideText, 68, 0, hideW - 68 - 12, 64, 13, "regular", m.theme.text_secondary, "left")
        hg.appendChild(hlab)
        hideNode = { group: hg, bg: hbg, icon: hicon, label: hlab, x: hx, w: hideW }
        hideNode.def = { id: "hide" }
        hideNode.sel = false
        g.appendChild(hg)
        nodes.Push(hideNode)
        m.rows.Push({ id: "hide", nodes: nodes, focusIdx: 0 })
        m.rowYs["hide"] = y
        y = y + 64
    end if
    if m.focusRowIdx >= m.rows.Count() then m.focusRowIdx = 0
    applyShareFocus()
end sub

' The focused stop stays in frame (see the header
' divergence): the card group rides up just enough
' that the focused row's foot clears the frame's
' bottom, and settles back as focus climbs.
sub shFollowFocus()
    if m.rows.Count() = 0 then return
    row = m.rows[m.focusRowIdx]
    if not m.rowYs.DoesExist(row.id) then return
    ry = m.rowYs[row.id]
    rh = 100
    if row.id = "tray"
        rh = 132
        if m.trayExpanded then rh = 372
    else if row.id = "hide"
        rh = 64
    end if
    off = 0
    if ry + rh > 1040 then off = 1040 - (ry + rh)
    if ry + off < 64 then off = 64 - ry
    if off > 0 then off = 0
    m.cardGroup.translation = [0, off]
end sub

sub applyShareFocus()
    for ri = 0 to m.rows.Count() - 1
        row = m.rows[ri]
        focused = (ri = m.focusRowIdx)
        for ni = 0 to row.nodes.Count() - 1
            nd = row.nodes[ni]
            isFocus = focused and ni = row.focusIdx
            if row.id = "buttons"
                if isFocus
                    uiTint(nd.bg, "0xFFFFFFFF")
                    nd.label.color = m.theme.ink
                    if nd.icon <> invalid then uiTint(nd.icon, m.theme.ink)
                else
                    uiTint(nd.bg, nd.bgRest)
                    nd.label.color = nd.fgRest
                    if nd.icon <> invalid then uiTint(nd.icon, nd.fgRest)
                end if
            else if row.id = "tray"
                if nd.def.id = "more"
                    if isFocus
                        uiTint(nd.bg, "0xFFFFFFFF")
                        uiTint(nd.icon, m.theme.ink)
                    else
                        uiTint(nd.bg, "0xFFFFFF1A")
                        uiTint(nd.icon, "0xFFFFFFFF")
                    end if
                else
                    if nd.sel
                        uiTint(nd.bg, thAlpha(m.theme.accent, "47"))
                        nd.ring.visible = true
                    else if isFocus
                        uiTint(nd.bg, "0xFFFFFF29")
                        nd.ring.visible = false
                    else
                        uiTint(nd.bg, "0x00000000")
                        nd.ring.visible = false
                    end if
                    if isFocus
                        nd.label.scale = 1.28
                    else if nd.sel
                        nd.label.scale = 1.12
                    else
                        nd.label.scale = 1.0
                    end if
                    nd.label.scaleRotateCenter = [58, 58]
                end if
            else if row.id = "hide"
                if isFocus
                    uiTint(nd.bg, "0xFFFFFFFF")
                    nd.label.color = m.theme.ink
                    uiTint(nd.icon, m.theme.ink)
                else
                    uiTint(nd.bg, "0x00000000")
                    nd.label.color = m.theme.text_secondary
                    uiTint(nd.icon, m.theme.text_secondary)
                end if
            end if
        end for
    end for
    shFollowFocus()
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
    rkPageKey(key, press)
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
