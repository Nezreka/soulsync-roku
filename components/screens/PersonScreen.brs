' PersonScreen — a person's page.
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of PersonScreen.kt (PersonScreen,
' PersonBody, PersonHeader, creditArt, CareerCard) +
' PersonPage.kt's rules as the vp* functions in
' source/player/videologic.brs, at Android main ee39d5e6
' (0.8.5). Parsing and rules live in videologic.brs; this
' file owns load orchestration, rendering and focus.
'
' Endpoints (PlayerApiClient): GET /api/video/person/
' {tmdbId} and GET /api/video/person/{tmdbId}/library in
' parallel; POST / DELETE /api/video/person/{tmdbId}/
' follow.
'
' DIVERGENCE: Android's page loads behind a spinner and
' composes once a half lands; the port draws the same
' rows in the shell's pinned-rows shape (DetailScreen's
' rows model) instead of one scrolling column, and the
' header scrolls with the rows rather than pinning.
' DIVERGENCE: a failed follow on Android leaves the
' follow state untouched and TOASTS the server's
' message (PersonScreen.kt's FollowButton, the Error
' branch). Roku has no toast surface, so the port
' shows the same message on a small inline note at
' the foot of the page instead (followNoteGroup);
' the follow state stays unchanged, exactly like
' Android's.
' DIVERGENCE: the photo viewer's caption and paging are
' Android's; Android's TV face has no close button (Back
' closes), and the port's Back does the same.
' DIVERGENCE: Android's eyebrow and the share-style
' eyebrow letter-space their text (1 sp); Roku labels
' have no letter-spacing, so the words render unspaced.
' DIVERGENCE: Android's filmography list row shows the
' credit's overview under the meta line; the port's
' credit AA (vpParseCredit, frozen) carries no overview
' field, so the list row renders title + meta only.

sub init()
    m.canvasRect = m.top.findNode("canvasRect")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.loadingLabel = m.top.findNode("loadingLabel")
    m.viewerGroup = m.top.findNode("viewerGroup")
    m.followNoteGroup = m.top.findNode("followNoteGroup")
    m.followNoteLabel = m.top.findNode("followNoteLabel")
    m.clockGroup = m.top.findNode("clockGroup")
    m.theme = thDefaultTheme()
    if m.loadingLabel <> invalid
        m.loadingLabel.font = uiFont(14, "regular")
        m.loadingLabel.color = m.theme.text_soft
    end if
    if m.followNoteLabel <> invalid
        m.followNoteLabel.font = uiFont(13, "regular")
        m.followNoteLabel.color = "0xFFFFFFFF"
    end if
    m.clockTimer = CreateObject("roSGNode", "Timer")
    m.clockTimer.duration = 15
    m.clockTimer.repeat = true
    m.clockTimer.observeField("fire", "onClockTimer")
    m.top.appendChild(m.clockTimer)
    resetPersonState()
    psBuildClock()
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
sub psBuildClock()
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

sub resetPersonState()
    m.loaded = false
    m.revoked = false
    m.lastHttpCode = 0
    m.lastResponseBody = ""
    m.baseUrl = ""
    m.person = invalid
    m.library = invalid
    m.personDone = false
    m.libraryDone = false
    m.following = false
    m.followTarget = false
    m.dept = ""
    m.showKey = "all"
    m.sortKey = "newest"
    m.gridView = true
    m.bioExpanded = false
    m.viewer = invalid
    m.rows = []
    m.focusRowIdx = 0
    m.rowsScrollY = 0
    m.rowsBaseY = 148
    m.rowsTotalH = 0
    m.attempt = 0
end sub

' ------------------------------------------------------------ load

sub startPerson()
    m.attempt = m.attempt + 1
    keepAttempt = m.attempt
    resetPersonState()
    m.attempt = keepAttempt
    record = vaultLoad()
    if record = invalid
        m.top.deviceRevoked = true
        return
    end if
    m.baseUrl = vaultPlaceBase(record)
    while right(m.baseUrl, 1) = "/"
        m.baseUrl = left(m.baseUrl, len(m.baseUrl) - 1)
    end while
    hideFollowNote()
    m.loadingGroup.visible = true
    idStr = m.top.personId
    fireApi("person", "get", "/api/video/person/" + idStr, "")
    fireApi("library", "get", "/api/video/person/" + idStr + "/library", "")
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
    m.lastHttpCode = task.httpCode
    m.lastResponseBody = task.response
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
    if tag = "person"
        m.personDone = true
        if outcome = "success" then m.person = vpParsePerson(data)
    else if tag = "library"
        m.libraryDone = true
        if outcome = "success"
            lib = vpParsePersonLibrary(data)
            if lib <> invalid
                m.library = lib
                m.following = lib.following
            end if
        end if
    else if tag = "follow"
        if outcome = "success"
            m.following = vpParseFollowResult(data, m.followTarget)
            hideFollowNote()
            buildRows()
        else
            ' Android toasts the server's message and
            ' leaves the state untouched; the port's
            ' inline note carries the same message
            ' (SearchScreen's unreachable copy for the
            ' no-answer case)
            if outcome = "unreachable"
                showFollowNote("Couldn't reach SoulSync.")
            else
                showFollowNote(seHttpErrorText(m.lastHttpCode, m.lastResponseBody))
            end if
        end if
        return
    end if
    maybeBuild()
end sub

sub maybeBuild()
    ' the page draws when either half has something to
    ' show; when both fetches finished empty it draws
    ' the fallback-name header alone (Android composes
    ' nothing and the spinner stops)
    has = false
    if m.person <> invalid then has = true
    if m.library <> invalid and m.library.hasName then has = true
    if has
        m.loaded = true
        m.loadingGroup.visible = false
        buildRows()
    else if m.personDone and m.libraryDone
        m.loaded = true
        m.loadingGroup.visible = false
        buildRows()
    end if
end sub

function personCredits() as object
    if m.person = invalid then return []
    return vpCreditsDedup(m.person.credits)
end function

function todayParts() as object
    dt = CreateObject("roDateTime")
    dt.ToLocalTime()
    return [dt.GetYear(), dt.GetMonth(), dt.GetDayOfMonth()]
end function

' ------------------------------------------------------------ rows

sub buildRows()
    ' remember the focused row so a rebuild (a chip pick,
    ' the follow landing) keeps the user's place
    keepId = ""
    keepIdx = 0
    if m.rows.Count() > 0 and m.focusRowIdx < m.rows.Count()
        keepId = m.rows[m.focusRowIdx].id
        keepIdx = m.rows[m.focusRowIdx].focusIdx
    end if
    while m.rowsGroup.getChildCount() > 0
        m.rowsGroup.removeChildIndex(0)
    end while
    m.rows = []
    credits = personCredits()
    y = 0
    row = buildHeaderRow(y)
    m.rows.Push(row)
    y = y + row.height + 32
    upNext = vpUpNextOf(m.person, m.library)
    if upNext.Count() > 0
        row = buildUpNextRow(y, upNext)
        m.rows.Push(row)
        y = y + row.height + 32
    end if
    if credits.Count() > 0
        row = buildCreditRail(y, "knownfor", "Known for", hmTake(credits, 14), "")
        m.rows.Push(row)
        y = y + row.height + 32
    end if
    if m.person <> invalid and m.person.photos.Count() > 1
        row = buildImageRail(y, "photos", "Photos (" + iplIntStr(m.person.photos.Count()) + ")", m.person.photos, false)
        m.rows.Push(row)
        y = y + row.height + 32
    end if
    scenes = vpScenes(m.person, credits, m.baseUrl)
    if scenes.Count() > 0
        row = buildImageRail(y, "stills", "In their films", scenes, true)
        m.rows.Push(row)
        y = y + row.height + 32
    end if
    if credits.Count() > 0 or m.person = invalid
        filmRows = buildFilmRows(y, credits)
        for each frow in filmRows
            m.rows.Push(frow)
        end for
        if filmRows.Count() > 0
            lastFilm = filmRows[filmRows.Count() - 1]
            y = lastFilm.top + lastFilm.height + 32
        end if
    end if
    if m.library <> invalid and m.library.collaborators.Count() > 0
        row = buildCollabRow(y, m.library.collaborators)
        m.rows.Push(row)
        y = y + row.height + 32
    end if
    facts = vpCareerFacts(m.person, m.library, credits, todayParts()[0], todayParts()[1], todayParts()[2])
    if facts.Count() > 0
        row = buildCareerRow(y, facts)
        m.rows.Push(row)
        y = y + row.height + 32
    end if
    m.rowsTotalH = y + 32
    ' restore focus by row id when the row survived
    m.focusRowIdx = 0
    restored = false
    for ri = 0 to m.rows.Count() - 1
        if m.rows[ri].id = keepId and m.rows[ri].nodes.Count() > 0
            m.focusRowIdx = ri
            if keepIdx < m.rows[ri].nodes.Count() then m.rows[ri].focusIdx = keepIdx
            restored = true
        end if
    end for
    if not restored then m.focusRowIdx = firstFocusableRow()
    applyRowFocus()
end sub

function firstFocusableRow() as integer
    for ri = 0 to m.rows.Count() - 1
        if m.rows[ri].nodes.Count() > 0 then return ri
    end for
    return 0
end function

function psLabel(text as string, x as integer, y as integer, w as integer, h as integer, sp as float, weight as string, color as string) as object
    return uiLabel(text, x, y, w, h, sp, weight, color, "left")
end function

' Greedy word-wrap line count at a uiTextWidth measure
' (DetailScreen's dtWrapCount): the layout heights the
' page reserves before it draws.
function psWrapCount(text as string, sp as float, weight as string, w as integer) as integer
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

' A filmography FilterChip (PersonScreen.kt's
' FilterChip): pill, container Card at rest / Accent
' when selected, 1 dp border (Line / Accent), label
' 12.5 sp Medium in TextSoft / white, a 16 dp check
' before the label when selected; padding h 14 dp,
' v 7 dp. Focus is the TV control look (DpadFocusable:
' white fill, ink content) — applyRowFocus paints it.
function psPill(x as integer, y as integer, text as string, selected as boolean) as object
    slot = 0
    if selected then slot = 40
    w = uiTextWidth(text, 12.5, "medium") + 56 + slot
    g = uiGroup(x, y)
    bg = uiRound(0, 0, w, 54, 27, m.theme.card)
    g.appendChild(bg)
    ring = uiRing(0, 0, w, 54, 27, 2, m.theme.line)
    g.appendChild(ring)
    icon = uiIcon("check", 24, 13, 28, "0xFFFFFFFF")
    icon.visible = selected
    g.appendChild(icon)
    lab = uiLabel(text, slot, 0, w - slot, 54, 12.5, "medium", m.theme.text_soft, "center")
    g.appendChild(lab)
    return { group: g, bg: bg, ring: ring, icon: icon, label: lab, x: x, w: w }
end function

' The header's FollowButton (PersonScreen.kt): pill,
' padding h 16 dp v 8 dp, label 13 sp Bold; following
' = Card fill + LineStrong border + a check, not
' following = Accent fill + OnAccent words. Focus is
' the TV control look — applyRowFocus paints it.
function psFollowPill(x as integer, y as integer) as object
    label = "Follow"
    if m.following then label = "Following"
    tw = uiTextWidth(label, 13, "bold")
    iconW = 0
    if m.following then iconW = 40
    w = 64 + iconW + tw
    g = uiGroup(x, y)
    bg = uiRound(0, 0, w, 54, 27, m.theme.accent)
    g.appendChild(bg)
    ring = uiRing(0, 0, w, 54, 27, 2, m.theme.line_strong)
    ring.visible = false
    g.appendChild(ring)
    icon = uiIcon("check", 32, 13, 28, "0xFFFFFFFF")
    icon.visible = m.following
    g.appendChild(icon)
    lab = uiLabel(label, 32 + iconW, 0, w - 32 - iconW, 54, 13, "bold", m.theme.on_accent, "left")
    g.appendChild(lab)
    return { group: g, bg: bg, ring: ring, icon: icon, label: lab, x: x, w: w }
end function

' The filmography ViewSwitch (PersonScreen.kt): a Card
' pill holding two 32 dp circle buttons (grid / list);
' the live view's circle is Accent with an ink icon,
' the other is bare with a TextSoft icon. One focus
' stop in the port's model (its place in the sort row
' is the port's, kept); focus paints the container
' white with ink icons (DpadFocusable).
function psViewSwitch(x as integer, y as integer) as object
    g = uiGroup(x, y)
    bg = uiRound(0, 0, 140, 72, 36, m.theme.card)
    g.appendChild(bg)
    ring = uiRing(0, 0, 140, 72, 36, 2, m.theme.line)
    g.appendChild(ring)
    circGrid = uiRound(4, 4, 64, 64, 32, m.theme.accent)
    g.appendChild(circGrid)
    iconGrid = uiIcon("grid_view", 20, 20, 32, m.theme.ink)
    g.appendChild(iconGrid)
    circList = uiRound(72, 4, 64, 64, 32, m.theme.accent)
    circList.visible = false
    g.appendChild(circList)
    iconList = uiIcon("view_list", 88, 20, 32, m.theme.text_soft)
    g.appendChild(iconList)
    return { group: g, bg: bg, ring: ring, circGrid: circGrid, iconGrid: iconGrid, circList: circList, iconList: iconList, x: x, w: 140 }
end function

' ------------------------------------------------------------ row builders

function buildHeaderRow(topY as integer) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, topY]
    m.rowsGroup.appendChild(g)
    name = vpHeaderName(m.person, m.library, m.top.personName)
    photo = vpHeaderPhoto(m.person, m.library)
    credits = personCredits()
    ' the avatar: a 96 dp circle, 2 dp LineStrong ring;
    ' the photo, else the Person glyph on Card
    photoUrl = hmResolveArtwork(m.baseUrl, photo)
    art = uiArt(photoUrl, 36, 0, 192, 192, 96, m.theme.card)
    g.appendChild(art.group)
    if photoUrl = ""
        g.appendChild(uiIcon("person", 84, 48, 96, m.theme.text_secondary))
    end if
    g.appendChild(uiRing(36, 0, 192, 192, 96, 4, m.theme.line_strong))
    textX = 260
    textW = 1612
    ty = 0
    knownFor = ""
    if m.person <> invalid then knownFor = m.person.knownFor
    if knownFor <> ""
        g.appendChild(psLabel(ucase(knownFor), textX, ty, textW, 27, 11, "bold", m.theme.text_secondary))
        ty = ty + 35
    end if
    g.appendChild(psLabel(name, textX, ty, textW, 58, 24, "extrabold", "0xFFFFFFFF"))
    ty = ty + 62
    meta = vpHeaderMeta(m.person, m.library, credits, todayParts()[0])
    if meta <> ""
        metaLines = psWrapCount(meta, 13, "regular", textW)
        if metaLines > 2 then metaLines = 2
        if metaLines < 1 then metaLines = 1
        mp = uiParagraph(meta, textX, ty, textW, 13, 16.25, 2, "regular", m.theme.text_soft)
        g.appendChild(mp)
        ty = ty + metaLines * 33
    end if
    nodes = []
    if m.library <> invalid and m.library.canFollow
        pill = psFollowPill(textX, ty + 8)
        g.appendChild(pill.group)
        pill.def = { id: "follow" }
        nodes.Push(pill)
        ty = ty + 8 + 54
    end if
    textH = ty
    if textH < 192 then textH = 192
    height = textH
    ' the bio, in its card (PersonScreen.kt's Bio): Card
    ' fill, 1 dp Line border, r 12 dp, padding 14 dp;
    ' 13/19 sp TextSoft, 3 lines until Read more. The
    ' whole card is the port's bio stop (Android focuses
    ' the card the same way); focus paints it white with
    ' ink words (DpadFocusable).
    bio = ""
    if m.person <> invalid then bio = m.person.biography
    if bio <> ""
        bioY = textH + 24
        totalLines = psWrapCount(bio, 13, "regular", 1780)
        shown = totalLines
        if not m.bioExpanded and shown > 3 then shown = 3
        textLinesH = shown * 38
        hasToggle = len(bio) > 160
        cardH = 28 + textLinesH
        if hasToggle then cardH = cardH + 8 + 32
        cardH = cardH + 28
        cg = uiGroup(36, bioY)
        bg = uiRound(0, 0, 1836, cardH, 24, m.theme.card)
        cg.appendChild(bg)
        ring = uiRing(0, 0, 1836, cardH, 24, 2, m.theme.line)
        cg.appendChild(ring)
        bp = uiParagraph(bio, 28, 28, 1780, 13, 19, shown, "regular", m.theme.text_soft)
        cg.appendChild(bp)
        tgl = invalid
        if hasToggle
            tlabel = "Read more"
            if m.bioExpanded then tlabel = "Show less"
            tgl = uiLabel(tlabel, 28, 28 + textLinesH + 8, 400, 32, 12, "semibold", m.theme.accent_light, "left")
            cg.appendChild(tgl)
        end if
        g.appendChild(cg)
        nd = { group: cg, bg: bg, ring: ring, bioText: bp, toggle: tgl, x: 36, w: 1836 }
        nd.def = { id: "bio" }
        nodes.Push(nd)
        height = bioY + cardH
    end if
    ' inner is invalid: the header's stops sit at absolute
    ' positions inside the row group, so the chip rows'
    ' horizontal-shift machinery must not translate it
    return { id: "header", kind: "pills", height: height, group: g, inner: invalid, nodes: nodes, items: [], focusIdx: 0, top: topY, cellW: 0 }
end function

' The corner badge (LibraryCornerBadge): a 21 dp disc
' at the art's top-right, 6 dp in — green with a white
' check when owned, amber with a dark plus when not;
' a 1.5 dp black-45% ring round it.
sub psCornerBadge(cell as object, artW as integer, owned as boolean)
    bx = artW - 12 - 42
    if owned
        cell.appendChild(uiRound(bx, 12, 42, 42, 21, "0x22C55EFF"))
        cell.appendChild(uiRing(bx, 12, 42, 42, 21, 3, "0x00000073"))
        cell.appendChild(uiIcon("check", bx + 8, 20, 26, "0xFFFFFFFF"))
    else
        cell.appendChild(uiRound(bx, 12, 42, 42, 21, "0xF59E0BFF"))
        cell.appendChild(uiRing(bx, 12, 42, 42, 21, 3, "0x00000073"))
        cell.appendChild(uiIcon("add", bx + 7, 19, 28, "0x14110AFF"))
    end if
end sub

' One CreditPosterCard (MoviesAndTvScreens.kt): art
' 124 dp wide at 2:3, r 12 dp, Card placeholder; the
' border on the art is 1 dp Line (1.5 dp Accent-65%
' when owned) and turns 2.5 dp white-92% with a
' 1.028 lift on focus; unowned art draws at 0.58
' alpha over a black-72% foot vignette; the corner
' badge always shows; a started title gets the 3 dp
' progress bar (white-18% track, Accent fill, 4%
' minimum) along the art's foot. Title 12 sp below
' (SemiBold white owned, Medium TextSoft not), then
' the 11 sp TextSecondary subtitle.
function buildPosterCell(item as object, x as integer, artUrl as string, titleText as string, subText as string, progress as float, owned as boolean) as object
    cell = CreateObject("roSGNode", "Group")
    cell.translation = [x, 0]
    art = uiArt(artUrl, 0, 0, 248, 372, 24, m.theme.card)
    if not owned then art.group.opacity = 0.58
    cell.appendChild(art.group)
    if artUrl = ""
        cell.appendChild(uiIcon("movie", 92, 154, 64, "0xFFFFFF59"))
    end if
    cell.appendChild(uiGradient("grad_v", 0, 284, 248, 88, "0x000000B8"))
    psCornerBadge(cell, 248, owned)
    if progress >= 0
        cell.appendChild(uiRect(0, 366, 248, 6, "0xFFFFFF2E"))
        pw = progress
        if pw < 0.04 then pw = 0.04
        if pw > 1.0 then pw = 1.0
        cell.appendChild(uiRect(0, 366, int(248 * pw), 6, m.theme.accent))
    end if
    ringRest = uiRing(0, 0, 248, 372, 24, 2, m.theme.line)
    if owned then ringRest = uiRing(0, 0, 248, 372, 24, 3, thAlpha(m.theme.accent, "A6"))
    cell.appendChild(ringRest)
    ringFocus = uiRing(0, 0, 248, 372, 24, 5, "0xFFFFFFEB")
    ringFocus.visible = false
    cell.appendChild(ringFocus)
    tw = "medium"
    tc = m.theme.text_soft
    if owned
        tw = "semibold"
        tc = "0xFFFFFFFF"
    end if
    cell.appendChild(psLabel(titleText, 0, 384, 248, 30, 12, tw, tc))
    if subText <> ""
        cell.appendChild(psLabel(subText, 0, 414, 248, 27, 11, "regular", m.theme.text_secondary))
    end if
    return { group: cell, ring: ringFocus, ringRest: ringRest, x: x, item: item, fxScale: 1.028, fxC: [124, 186] }
end function

' One ImageTile (PersonScreen.kt): a photo 110x165 dp
' or a still 220x124 dp, r 12 dp, Card placeholder;
' focus is tvArtFocus — a 3 dp white ring and the
' 1.028 lift, never a fill.
function buildImageCell(item as object, x as integer, w as integer, h as integer, artUrl as string) as object
    cell = CreateObject("roSGNode", "Group")
    cell.translation = [x, 0]
    art = uiArt(artUrl, 0, 0, w, h, 24, m.theme.card)
    cell.appendChild(art.group)
    ring = uiRing(0, 0, w, h, 24, 6, "0xFFFFFFFF")
    ring.visible = false
    cell.appendChild(ring)
    return { group: cell, ring: ring, x: x, item: item, fxScale: 1.028, fxC: [int(w / 2), int(h / 2)] }
end function

' A MediaRail shell (PlayerComponents.kt): the 17 sp
' Bold section title at the TV gutter (24 dp), the
' cards under it with 10 dp of air; the clip gives the
' focused card's ring + lift 12 px of headroom.
function railShell(topY as integer, headingText as string, cardH as integer) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, topY]
    m.rowsGroup.appendChild(g)
    headed = headingText <> ""
    if headed
        g.appendChild(psLabel(headingText, 48, 0, 1400, 41, 17, "bold", "0xFFFFFFFF"))
    end if
    clipY = -12
    if headed then clipY = 56
    clip = CreateObject("roSGNode", "Group")
    clip.translation = [0, clipY]
    clip.clippingRect = [0, 0, 1920, cardH + 24]
    g.appendChild(clip)
    inner = CreateObject("roSGNode", "Group")
    inner.translation = [0, 12]
    clip.appendChild(inner)
    return { group: g, inner: inner }
end function

function buildUpNextRow(topY as integer, titles as object) as object
    shell = railShell(topY, "Up next for you", 438)
    nodes = []
    x = 48
    for each t in titles
        art = ""
        if t.kind = "show" then art = hmShowPoster(m.baseUrl, t.libraryId) else art = hmMoviePoster(m.baseUrl, t.libraryId)
        prog = -1.0
        if t.watch <> invalid and t.watch.state = "started" then prog = t.watch.progress
        nd = buildPosterCell(t, x, art, t.title, vpUpNextLine(t), prog, true)
        shell.inner.appendChild(nd.group)
        nodes.Push(nd)
        x = x + 248 + 32
    end for
    return { id: "upnext", kind: "cards", height: 68 + 438, group: shell.group, inner: shell.inner, nodes: nodes, items: titles, focusIdx: 0, top: topY, cellW: 248 }
end function

function buildCreditRail(topY as integer, rowId as string, headingText as string, credits as object, department as string) as object
    shell = railShell(topY, headingText, 438)
    nodes = []
    x = 48
    for each c in credits
        prog = -1.0
        if c.watch <> invalid and c.watch.state = "started" then prog = c.watch.progress
        nd = buildPosterCell(c, x, vpCreditArt(c, m.baseUrl), c.title, vpSubtitle(c, department), prog, c.libraryId >= 0)
        shell.inner.appendChild(nd.group)
        nodes.Push(nd)
        x = x + 248 + 32
    end for
    hh = 438
    if headingText <> "" then hh = 68 + 438
    return { id: rowId, kind: "cards", height: hh, group: shell.group, inner: shell.inner, nodes: nodes, items: credits, focusIdx: 0, top: topY, cellW: 248 }
end function

function buildImageRail(topY as integer, rowId as string, headingText as string, images as object, wide as boolean) as object
    w = 220
    h = 330
    if wide
        w = 440
        h = 248
    end if
    shell = railShell(topY, headingText, h)
    nodes = []
    x = 48
    for each im in images
        nd = buildImageCell(im, x, w, h, hmResolveArtwork(m.baseUrl, im.thumb))
        shell.inner.appendChild(nd.group)
        nodes.Push(nd)
        x = x + w + 32
    end for
    return { id: rowId, kind: "cards", height: 68 + h, group: shell.group, inner: shell.inner, nodes: nodes, items: images, focusIdx: 0, top: topY, cellW: w }
end function

function buildFilmRows(topY as integer, credits as object) as object
    rows = []
    y = topY
    if m.person = invalid and not m.personDone
        g = CreateObject("roSGNode", "Group")
        g.translation = [0, y]
        m.rowsGroup.appendChild(g)
        g.appendChild(psLabel("Loading their filmography…", 36, 0, 900, 34, 14, "regular", m.theme.text_soft))
        rows.Push({ id: "filmloading", kind: "none", height: 40, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
        return rows
    end if
    ' the heading (FilmographyHead): 19 sp ExtraBold at
    ' the 18 dp page padding
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    g.appendChild(psLabel("Filmography", 36, 0, 900, 46, 19, "extrabold", "0xFFFFFFFF"))
    rows.Push({ id: "filmhead", kind: "none", height: 46, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 46 + 16
    tabs = vpTabs(credits)
    if tabs.Count() > 1
        nodes = []
        cg = CreateObject("roSGNode", "Group")
        cg.translation = [0, y]
        m.rowsGroup.appendChild(cg)
        inner = CreateObject("roSGNode", "Group")
        cg.appendChild(inner)
        x = 36
        defs = [{ department: "", label: "All " + iplIntStr(credits.Count()) }]
        for each t in tabs
            defs.Push({ department: t.department, label: t.department + " " + iplIntStr(t.count) })
        end for
        focusIdx = 0
        for i = 0 to defs.Count() - 1
            pill = psPill(x, 0, defs[i].label, defs[i].department = m.dept)
            inner.appendChild(pill.group)
            pill.def = { id: "dept", department: defs[i].department }
            pill.sel = (defs[i].department = m.dept)
            nodes.Push(pill)
            if defs[i].department = m.dept then focusIdx = i
            x = x + pill.w + 16
        end for
        rows.Push({ id: "deptchips", kind: "pills", height: 54, group: cg, inner: inner, nodes: nodes, items: defs, focusIdx: focusIdx, top: y, cellW: 0 })
        y = y + 54 + 16
    end if
    options = vpShowOptions(credits, m.dept)
    if options.Count() > 1
        nodes = []
        cg = CreateObject("roSGNode", "Group")
        cg.translation = [0, y]
        m.rowsGroup.appendChild(cg)
        inner = CreateObject("roSGNode", "Group")
        cg.appendChild(inner)
        x = 36
        focusIdx = 0
        for i = 0 to options.Count() - 1
            pill = psPill(x, 0, options[i].label, options[i].key = m.showKey)
            inner.appendChild(pill.group)
            pill.def = { id: "show", key: options[i].key }
            pill.sel = (options[i].key = m.showKey)
            nodes.Push(pill)
            if options[i].key = m.showKey then focusIdx = i
            x = x + pill.w + 16
        end for
        rows.Push({ id: "showchips", kind: "pills", height: 54, group: cg, inner: inner, nodes: nodes, items: options, focusIdx: focusIdx, top: y, cellW: 0 })
        y = y + 54 + 16
    end if
    ' the sort chips + the grid/list ViewSwitch
    nodes = []
    cg = CreateObject("roSGNode", "Group")
    cg.translation = [0, y]
    m.rowsGroup.appendChild(cg)
    inner = CreateObject("roSGNode", "Group")
    cg.appendChild(inner)
    x = 36
    sortDefs = [{ key: "newest", label: "Newest" }, { key: "oldest", label: "Oldest" }, { key: "popular", label: "Most popular" }, { key: "rated", label: "Best rated" }]
    focusIdx = 0
    for i = 0 to sortDefs.Count() - 1
        pill = psPill(x, 0, sortDefs[i].label, sortDefs[i].key = m.sortKey)
        inner.appendChild(pill.group)
        pill.def = { id: "sort", key: sortDefs[i].key }
        pill.sel = (sortDefs[i].key = m.sortKey)
        nodes.Push(pill)
        if sortDefs[i].key = m.sortKey then focusIdx = i
        x = x + pill.w + 16
    end for
    vs = psViewSwitch(x + 24, 0)
    ' the switch is 72 tall in a 54 row: centre it on the chips
    vs.group.translation = [x + 24, -9]
    inner.appendChild(vs.group)
    vs.def = { id: "view" }
    vs.sel = false
    nodes.Push(vs)
    rows.Push({ id: "sortchips", kind: "pills", height: 54, group: cg, inner: inner, nodes: nodes, items: sortDefs, focusIdx: focusIdx, top: y, cellW: 0 })
    y = y + 54 + 20
    ' the credits themselves
    shown = vpSort(vpFilter(credits, m.dept, m.showKey), m.sortKey)
    if m.gridView
        per = 6
        i = 0
        while i < shown.Count()
            slice = []
            j = i
            while j < shown.Count() and j < i + per
                slice.Push(shown[j])
                j = j + 1
            end while
            row = buildCreditRail(y, "filmgrid", "", slice, m.dept)
            rows.Push(row)
            y = y + row.height + 28
            i = i + per
        end while
    else
        for each c in shown
            row = buildFilmListRow(y, c)
            rows.Push(row)
            y = y + row.height
        end for
    end if
    return rows
end function

' One filmography list row (PersonScreen.kt's
' FilmItem): a PosterCard 54 dp wide at the row's left,
' the title 14.5 sp SemiBold, the meta line 12.5 sp
' TextSecondary under it; the row's own padding is
' 18 dp across, 6 dp down. The row is one click stop:
' focus is the universal TV indication (TvFocus
' Indication): the AccentLight-14% + white-10% wash
' and the white-88% rim, inset 1 dp.
function buildFilmListRow(topY as integer, c as object) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, topY]
    m.rowsGroup.appendChild(g)
    wash = CreateObject("roSGNode", "Group")
    wash.visible = false
    wash.appendChild(uiRound(36, 0, 1848, 186, 24, thAlpha(m.theme.accent_light, "24")))
    wash.appendChild(uiRound(36, 0, 1848, 186, 24, "0xFFFFFF1A"))
    wash.appendChild(uiRing(38, 2, 1844, 182, 24, 4, "0xFFFFFFE0"))
    g.appendChild(wash)
    cell = CreateObject("roSGNode", "Group")
    g.appendChild(cell)
    art = uiArt(vpCreditArt(c, m.baseUrl), 48, 12, 108, 162, 20, m.theme.panel_solid)
    cell.appendChild(art.group)
    ringRest = uiRing(48, 12, 108, 162, 20, 2, m.theme.line)
    cell.appendChild(ringRest)
    ringFocus = uiRing(48, 12, 108, 162, 20, 5, "0xFFFFFFEB")
    ringFocus.visible = false
    cell.appendChild(ringFocus)
    cell.appendChild(psLabel(c.title, 180, 30, 1500, 36, 14.5, "semibold", "0xFFFFFFFF"))
    parts = []
    if c.upcoming
        ' the list row's year slot is the subtitle's
        ' when-part alone ("Coming Mar 2027")
        my = vpMonthYear(c.date)
        if my = "" then my = c.yearText
        parts.Push("Coming " + my)
    else if c.yearText <> ""
        parts.Push(c.yearText)
    end if
    role = vpRoleIn(c, m.dept)
    if role <> "" then parts.Push(role)
    if vpIsShow(c) then parts.Push("TV") else parts.Push("Movie")
    cell.appendChild(psLabel(hmJoinParts(parts, " · "), 180, 74, 1500, 31, 12.5, "regular", m.theme.text_secondary))
    nd = { group: cell, ring: ringFocus, ringRest: ringRest, wash: wash, x: 36, item: c }
    return { id: "filmlist", kind: "cards", height: 186, group: g, inner: g, nodes: [nd], items: [c], focusIdx: 0, top: topY, cellW: 1848 }
end function

' One collaborator rail (PersonScreen.kt's
' CollaboratorCard under "Works often with"): a
' 104 dp cell with 4 dp padding — an 88 dp circle
' avatar (1 dp LineStrong ring), the name 12 sp
' SemiBold centred, then "<job> · <N> together"
' 11 sp TextSecondary. Focus is tvArtFocus round
' the whole card: a 3 dp white ring and the lift.
function buildCollabRow(topY as integer, collabs as object) as object
    shell = railShell(topY, "Works often with", 267)
    nodes = []
    x = 48
    for each p in collabs
        cell = CreateObject("roSGNode", "Group")
        cell.translation = [x, 0]
        photoUrl = hmResolveArtwork(m.baseUrl, p.photo)
        art = uiArt(photoUrl, 16, 8, 176, 176, 88, m.theme.card)
        cell.appendChild(art.group)
        if photoUrl = ""
            cell.appendChild(uiIcon("person", 56, 48, 96, m.theme.text_secondary))
        end if
        cell.appendChild(uiRing(16, 8, 176, 176, 88, 2, m.theme.line_strong))
        nameLab = psLabel(p.name, 0, 196, 208, 30, 12, "semibold", "0xFFFFFFFF")
        nameLab.horizAlign = "center"
        cell.appendChild(nameLab)
        line = hmJoinParts([p.job, iplIntStr(p.shared) + " together"], " · ")
        subLab = psLabel(line, 0, 232, 208, 27, 11, "regular", m.theme.text_secondary)
        subLab.horizAlign = "center"
        cell.appendChild(subLab)
        ring = uiRing(-8, -8, 224, 283, 24, 6, "0xFFFFFFFF")
        ring.visible = false
        cell.appendChild(ring)
        shell.inner.appendChild(cell)
        nodes.Push({ group: cell, ring: ring, x: x, item: p, fxScale: 1.028, fxC: [104, 133] })
        x = x + 208 + 32
    end for
    return { id: "collab", kind: "cards", height: 68 + 267, group: shell.group, inner: shell.inner, nodes: nodes, items: collabs, focusIdx: 0, top: topY, cellW: 208 }
end function

' The CareerCard (PersonScreen.kt): an r 14 dp Card
' with a 1 dp Line border and 16 dp padding; "Career"
' 17 sp Bold, then the fact lines — the label 118 dp
' wide in TextSecondary, the value in TextPrimary,
' both 13 sp.
function buildCareerRow(topY as integer, facts as object) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, topY]
    m.rowsGroup.appendChild(g)
    cardH = 32 + 41 + 16 + facts.Count() * 43 - 12 + 32
    g.appendChild(uiRound(36, 0, 1848, cardH, 28, m.theme.card))
    g.appendChild(uiRing(36, 0, 1848, cardH, 28, 2, m.theme.line))
    g.appendChild(psLabel("Career", 68, 32, 900, 41, 17, "bold", "0xFFFFFFFF"))
    y = 32 + 41 + 16
    for each f in facts
        g.appendChild(psLabel(f.label, 68, y, 236, 32, 13, "regular", m.theme.text_secondary))
        g.appendChild(psLabel(f.value, 320, y, 1560, 32, 13, "regular", m.theme.text_primary))
        y = y + 43
    end for
    return { id: "career", kind: "none", height: cardH, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: topY, cellW: 0 }
end function

' ------------------------------------------------------------ focus

sub applyRowFocus()
    if m.rows.Count() = 0 then return
    for ri = 0 to m.rows.Count() - 1
        row = m.rows[ri]
        focused = (ri = m.focusRowIdx)
        if row.kind = "pills"
            tx = 0
            for ni = 0 to row.nodes.Count() - 1
                nd = row.nodes[ni]
                isFocus = focused and ni = row.focusIdx
                if nd.def.id = "follow"
                    psPaintFollow(nd, isFocus)
                else if nd.def.id = "bio"
                    psPaintBio(nd, isFocus)
                else if nd.def.id = "view"
                    psPaintView(nd, isFocus)
                else
                    psPaintChip(nd, isFocus)
                end if
                if ni = row.focusIdx
                    if nd.x + nd.w + tx > 1872 then tx = 1872 - (nd.x + nd.w)
                    if nd.x + tx < 30 then tx = 30 - nd.x
                    if tx > 0 then tx = 0
                end if
            end for
            if row.inner <> invalid then row.inner.translation = [tx, 0]
        else if row.kind = "cards"
            tx = 0
            for ni = 0 to row.nodes.Count() - 1
                nd = row.nodes[ni]
                isFocus = focused and ni = row.focusIdx
                if nd.DoesExist("ring") and nd.ring <> invalid then nd.ring.visible = isFocus
                if nd.DoesExist("ringRest") and nd.ringRest <> invalid then nd.ringRest.visible = not isFocus
                if nd.DoesExist("wash") and nd.wash <> invalid then nd.wash.visible = isFocus
                if nd.DoesExist("fxScale")
                    if isFocus
                        nd.group.scale = nd.fxScale
                    else
                        nd.group.scale = 1.0
                    end if
                    nd.group.scaleRotateCenter = nd.fxC
                end if
                if ni = row.focusIdx
                    if nd.x + tx < 42 then tx = 42 - nd.x
                    if nd.x + row.cellW + tx > 1872 then tx = 1872 - (nd.x + row.cellW)
                    if tx > 0 then tx = 0
                end if
            end for
            if row.inner <> invalid and row.id <> "filmlist" then row.inner.translation = [tx, 0]
        end if
    end for
    row = m.rows[m.focusRowIdx]
    viewH = 1080 - m.rowsBaseY
    if row.top - m.rowsScrollY < 0 then m.rowsScrollY = row.top
    if row.top + row.height - m.rowsScrollY > viewH then m.rowsScrollY = row.top + row.height - viewH
    maxScroll = m.rowsTotalH - viewH
    if maxScroll < 0 then maxScroll = 0
    if m.rowsScrollY > maxScroll then m.rowsScrollY = maxScroll
    if m.rowsScrollY < 0 then m.rowsScrollY = 0
    m.rowsGroup.translation = [0, m.rowsBaseY - m.rowsScrollY]
end sub

' A FilterChip's three states (psPill): focused =
' white fill, ink words + check; selected = Accent
' fill, white words, the check showing; rest = Card
' fill, Line ring, TextSoft words.
sub psPaintChip(nd as object, isFocus as boolean)
    if isFocus
        uiTint(nd.bg, "0xFFFFFFFF")
        nd.ring.visible = false
        nd.label.color = m.theme.ink
        if nd.DoesExist("sel") and nd.sel
            nd.icon.visible = true
            uiTint(nd.icon, m.theme.ink)
        else
            nd.icon.visible = false
        end if
    else if nd.DoesExist("sel") and nd.sel
        uiTint(nd.bg, m.theme.accent)
        nd.ring.visible = true
        uiTint(nd.ring, m.theme.accent)
        nd.label.color = "0xFFFFFFFF"
        nd.icon.visible = true
        uiTint(nd.icon, "0xFFFFFFFF")
    else
        uiTint(nd.bg, m.theme.card)
        nd.ring.visible = true
        uiTint(nd.ring, m.theme.line)
        nd.label.color = m.theme.text_soft
        nd.icon.visible = false
    end if
end sub

' The FollowButton's states (psFollowPill): focused =
' white fill, ink words; following = Card fill,
' LineStrong ring, white words + check; not following
' = Accent fill, OnAccent words.
sub psPaintFollow(nd as object, isFocus as boolean)
    if isFocus
        uiTint(nd.bg, "0xFFFFFFFF")
        nd.ring.visible = false
        nd.label.color = m.theme.ink
        uiTint(nd.icon, m.theme.ink)
    else if m.following
        uiTint(nd.bg, m.theme.card)
        nd.ring.visible = true
        nd.label.color = "0xFFFFFFFF"
        uiTint(nd.icon, "0xFFFFFFFF")
    else
        uiTint(nd.bg, m.theme.accent)
        nd.ring.visible = false
        nd.label.color = m.theme.on_accent
    end if
end sub

' The bio card's two states: focused = the whole card
' turns white and its words ink (DpadFocusable on a
' dark surface); rest = Card fill, TextSoft bio,
' AccentLight toggle.
sub psPaintBio(nd as object, isFocus as boolean)
    if isFocus
        uiTint(nd.bg, "0xFFFFFFFF")
        nd.bioText.color = m.theme.ink
        if nd.toggle <> invalid then nd.toggle.color = m.theme.ink
    else
        uiTint(nd.bg, m.theme.card)
        nd.bioText.color = m.theme.text_soft
        if nd.toggle <> invalid then nd.toggle.color = m.theme.accent_light
    end if
end sub

' The ViewSwitch's states: focused = white container,
' ink icons, no accent circle; rest = Card container,
' Line ring, the live view's circle Accent with an
' ink icon, the other icon TextSoft.
sub psPaintView(nd as object, isFocus as boolean)
    if isFocus
        uiTint(nd.bg, "0xFFFFFFFF")
        nd.ring.visible = false
        nd.circGrid.visible = false
        nd.circList.visible = false
        uiTint(nd.iconGrid, m.theme.ink)
        uiTint(nd.iconList, m.theme.ink)
    else
        uiTint(nd.bg, m.theme.card)
        nd.ring.visible = true
        nd.circGrid.visible = m.gridView
        nd.circList.visible = not m.gridView
        if m.gridView
            uiTint(nd.iconGrid, m.theme.ink)
            uiTint(nd.iconList, m.theme.text_soft)
        else
            uiTint(nd.iconGrid, m.theme.text_soft)
            uiTint(nd.iconList, m.theme.ink)
        end if
    end if
end sub

function focusRow() as object
    if m.rows.Count() = 0 then return invalid
    return m.rows[m.focusRowIdx]
end function

function nextFocusable(fromIdx as integer, dir as integer) as integer
    i = fromIdx + dir
    while i >= 0 and i < m.rows.Count()
        if m.rows[i].nodes.Count() > 0 then return i
        i = i + dir
    end while
    return -1
end function

' ------------------------------------------------------------ actions

sub showFollowNote(text as string)
    if m.followNoteLabel <> invalid then m.followNoteLabel.text = text
    if m.followNoteGroup <> invalid then m.followNoteGroup.visible = true
end sub

sub hideFollowNote()
    if m.followNoteGroup <> invalid then m.followNoteGroup.visible = false
end sub

sub toggleFollow()
    hideFollowNote()
    target = not m.following
    m.followTarget = target
    name = vpHeaderName(m.person, m.library, m.top.personName)
    photo = vpHeaderPhoto(m.person, m.library)
    if target
        fireApi("follow", "post", "/api/video/person/" + m.top.personId + "/follow", vpFollowBody(name, photo))
    else
        fireApi("follow", "delete", "/api/video/person/" + m.top.personId + "/follow", "")
    end if
end sub

sub emitNavigate(out as object)
    full = { destination: out.destination, id: out.id, season: -1, episode: -1, highlightTrackId: "", channelName: "", name: "", kind: "", title: "", year: "", subtitle: "", poster: "" }
    for each k in out
        full[k] = out[k]
    end for
    m.top.navigateRequest = full
end sub

sub pressFocused(row as object)
    if row.nodes.Count() = 0 then return
    nd = row.nodes[row.focusIdx]
    if row.id = "header"
        if nd.def.id = "follow" then toggleFollow()
        if nd.def.id = "bio"
            m.bioExpanded = not m.bioExpanded
            buildRows()
        end if
        return
    end if
    if row.id = "upnext"
        target = vpTitleTarget(nd.item)
        if target <> invalid then emitNavigate(target)
        return
    end if
    if row.id = "knownfor" or row.id = "filmgrid" or row.id = "filmlist"
        target = vpCreditTarget(nd.item, m.baseUrl)
        if target <> invalid then emitNavigate(target)
        return
    end if
    if row.id = "photos" or row.id = "stills"
        openViewer(row.items, row.focusIdx)
        return
    end if
    if row.id = "deptchips"
        picked = nd.def.department
        if picked <> m.dept
            m.dept = picked
            m.showKey = "all"
            buildRows()
        end if
        return
    end if
    if row.id = "showchips"
        if nd.def.key <> m.showKey
            m.showKey = nd.def.key
            buildRows()
        end if
        return
    end if
    if row.id = "sortchips"
        if nd.def.id = "sort"
            if nd.def.key <> m.sortKey
                m.sortKey = nd.def.key
                buildRows()
            end if
        else if nd.def.id = "view"
            m.gridView = not m.gridView
            buildRows()
        end if
        return
    end if
    if row.id = "collab"
        emitNavigate({ destination: "PersonDetail", id: iplIntStr(nd.item.tmdbId), name: nd.item.name })
        return
    end if
end sub

' ------------------------------------------------------------ photo viewer

sub openViewer(images as object, index as integer)
    m.viewer = { images: images, index: index }
    renderViewer()
end sub

sub closeViewer()
    m.viewer = invalid
    m.viewerGroup.visible = false
end sub

' Android's PhotoViewer: a full-screen black dialog,
' the photo full-frame, and the caption riding a
' bottom gradient — the title 14 sp SemiBold over
' the "n / of" count 12 sp TextSoft, 20 dp of padding.
sub renderViewer()
    if m.viewer = invalid then return
    while m.viewerGroup.getChildCount() > 0
        m.viewerGroup.removeChildIndex(0)
    end while
    bg = CreateObject("roSGNode", "Rectangle")
    bg.width = 1920
    bg.height = 1080
    bg.color = "0x000000FF"
    m.viewerGroup.appendChild(bg)
    im = m.viewer.images[m.viewer.index]
    url = hmResolveArtwork(m.baseUrl, im.full)
    if url <> ""
        p = CreateObject("roSGNode", "Poster")
        p.width = 1920
        p.height = 1080
        p.loadDisplayMode = "scaleToFit"
        rkArt(p, url)
        m.viewerGroup.appendChild(p)
    end if
    shade = CreateObject("roSGNode", "Rectangle")
    shade.translation = [0, 900]
    shade.width = 1920
    shade.height = 180
    shade.color = "0x000000BF"
    m.viewerGroup.appendChild(shade)
    if im.title <> ""
        t = psLabel(im.title, 40, 966, 1840, 34, 14, "semibold", "0xFFFFFFFF")
        m.viewerGroup.appendChild(t)
    end if
    countText = iplIntStr(m.viewer.index + 1) + " / " + iplIntStr(m.viewer.images.Count())
    c = psLabel(countText, 40, 1004, 1840, 29, 12, "regular", m.theme.text_soft)
    c.opacity = 0.9
    m.viewerGroup.appendChild(c)
    m.viewerGroup.visible = true
end sub

' ------------------------------------------------------------ keys

function onKeyEvent(key as string, press as boolean) as boolean
    rkPageKey(key, press)
    if not press then return true
    if m.viewer <> invalid
        if key = "back"
            closeViewer()
            return true
        end if
        if key = "left"
            if m.viewer.index > 0
                m.viewer.index = m.viewer.index - 1
                renderViewer()
            end if
            return true
        end if
        if key = "right"
            if m.viewer.index < m.viewer.images.Count() - 1
                m.viewer.index = m.viewer.index + 1
                renderViewer()
            end if
            return true
        end if
        return true
    end if
    if not m.loaded
        if key = "back" then return false
        return true
    end if
    if key = "back" then return false
    if key = "options" then return true
    row = focusRow()
    if row = invalid then return true
    if key = "right"
        if row.focusIdx < row.nodes.Count() - 1
            row.focusIdx = row.focusIdx + 1
            applyRowFocus()
        end if
        return true
    else if key = "left"
        if row.focusIdx > 0
            row.focusIdx = row.focusIdx - 1
            applyRowFocus()
            return true
        end if
        return false
    else if key = "down"
        nxt = nextFocusable(m.focusRowIdx, 1)
        if nxt >= 0
            m.focusRowIdx = nxt
            applyRowFocus()
        end if
        return true
    else if key = "up"
        nxt = nextFocusable(m.focusRowIdx, -1)
        if nxt >= 0
            m.focusRowIdx = nxt
            applyRowFocus()
            return true
        end if
        return false
    else if key = "OK"
        pressFocused(row)
        return true
    end if
    return true
end function
