' PersonScreen — a person's page.
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of PersonScreen.kt (PersonScreen,
' PersonBody, PersonHeader, creditArt, CareerCard) +
' PersonPage.kt's rules as the vp* functions in
' source/player/videologic.brs, at Android main dece11d
' (0.8.4). Parsing and rules live in videologic.brs; this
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

sub init()
    m.canvasRect = m.top.findNode("canvasRect")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.viewerGroup = m.top.findNode("viewerGroup")
    m.followNoteGroup = m.top.findNode("followNoteGroup")
    m.followNoteLabel = m.top.findNode("followNoteLabel")
    m.clockLabel = m.top.findNode("clockLabel")
    m.theme = thDefaultTheme()
    m.clockTimer = CreateObject("roSGNode", "Timer")
    m.clockTimer.duration = 15
    m.clockTimer.repeat = true
    m.clockTimer.observeField("fire", "onClockTimer")
    m.top.appendChild(m.clockTimer)
    resetPersonState()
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
    m.rowsBaseY = 64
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
    m.baseUrl = record.last_working_base_url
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
    y = y + row.height + 18
    upNext = vpUpNextOf(m.person, m.library)
    if upNext.Count() > 0
        row = buildUpNextRow(y, upNext)
        m.rows.Push(row)
        y = y + row.height + 18
    end if
    if credits.Count() > 0
        row = buildCreditRail(y, "knownfor", "Known for", hmTake(credits, 14), "")
        m.rows.Push(row)
        y = y + row.height + 18
    end if
    if m.person <> invalid and m.person.photos.Count() > 1
        row = buildImageRail(y, "photos", "Photos", m.person.photos)
        m.rows.Push(row)
        y = y + row.height + 18
    end if
    scenes = vpScenes(m.person, credits, m.baseUrl)
    if scenes.Count() > 0
        row = buildImageRail(y, "stills", "Scenes & stills", scenes)
        m.rows.Push(row)
        y = y + row.height + 18
    end if
    if credits.Count() > 0 or m.person = invalid
        for each frow in buildFilmRows(y, credits)
            m.rows.Push(frow)
            y = frow.top + frow.height + 18
        end for
    end if
    if m.library <> invalid and m.library.collaborators.Count() > 0
        row = buildCollabRow(y, m.library.collaborators)
        m.rows.Push(row)
        y = y + row.height + 18
    end if
    facts = vpCareerFacts(m.person, m.library, credits, todayParts()[0], todayParts()[1], todayParts()[2])
    if facts.Count() > 0
        row = buildCareerRow(y, facts)
        m.rows.Push(row)
        y = y + row.height + 18
    end if
    m.rowsTotalH = y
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

function psLabel(text as string, x as integer, y as integer, w as integer, h as integer, font as string, color as string) as object
    lab = CreateObject("roSGNode", "Label")
    lab.translation = [x, y]
    lab.width = w
    lab.height = h
    lab.font = font
    lab.color = color
    lab.text = text
    return lab
end function

function psPill(x as integer, y as integer, text as string) as object
    w = len(text) * 11 + 36
    g = CreateObject("roSGNode", "Group")
    g.translation = [x, y]
    bg = CreateObject("roSGNode", "Rectangle")
    bg.width = w
    bg.height = 38
    g.appendChild(bg)
    lab = CreateObject("roSGNode", "Label")
    lab.width = w
    lab.height = 38
    lab.horizAlign = "center"
    lab.vertAlign = "center"
    lab.font = "font:SmallBoldSystemFont"
    lab.text = text
    g.appendChild(lab)
    return { group: g, bg: bg, label: lab, x: x, w: w }
end function

function buildPersonBorder(w as integer, h as integer, color as string, t as integer) as object
    g = CreateObject("roSGNode", "Group")
    ww = w + (t * 2)
    hh = h + (t * 2)
    topR = CreateObject("roSGNode", "Rectangle")
    topR.width = ww
    topR.height = t
    topR.color = color
    g.appendChild(topR)
    bottomR = CreateObject("roSGNode", "Rectangle")
    bottomR.translation = [0, hh - t]
    bottomR.width = ww
    bottomR.height = t
    bottomR.color = color
    g.appendChild(bottomR)
    leftR = CreateObject("roSGNode", "Rectangle")
    leftR.width = t
    leftR.height = hh
    leftR.color = color
    g.appendChild(leftR)
    rightR = CreateObject("roSGNode", "Rectangle")
    rightR.translation = [ww - t, 0]
    rightR.width = t
    rightR.height = hh
    rightR.color = color
    g.appendChild(rightR)
    g.translation = [-t, -t]
    return g
end function

' ------------------------------------------------------------ row builders

function buildHeaderRow(topY as integer) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, topY]
    m.rowsGroup.appendChild(g)
    name = vpHeaderName(m.person, m.library, m.top.personName)
    photo = vpHeaderPhoto(m.person, m.library)
    credits = personCredits()
    ' the photo: a resolved image, else the initial disc
    disc = CreateObject("roSGNode", "Rectangle")
    disc.translation = [117, 0]
    disc.width = 168
    disc.height = 168
    disc.color = "0xFFFFFF14"
    g.appendChild(disc)
    photoUrl = hmResolveArtwork(m.baseUrl, photo)
    if photoUrl <> ""
        p = CreateObject("roSGNode", "Poster")
        p.translation = [117, 0]
        p.width = 168
        p.height = 168
        p.loadDisplayMode = "scaleToFill"
        rkArt(p, photoUrl)
        g.appendChild(p)
    else if name <> ""
        ini = psLabel(ucase(left(name, 1)), 117, 0, 168, 168, "font:LargeBoldSystemFont", m.theme.text_secondary)
        ini.horizAlign = "center"
        ini.vertAlign = "center"
        g.appendChild(ini)
    end if
    g.appendChild(psLabel(name, 320, 6, 1180, 52, "font:LargeBoldSystemFont", "0xFFFFFFFF"))
    meta = vpHeaderMeta(m.person, m.library, credits, todayParts()[0])
    g.appendChild(psLabel(meta, 320, 66, 1180, 34, "font:MediumSystemFont", "0xFFFFFF9E"))
    bio = ""
    if m.person <> invalid then bio = m.person.biography
    bioH = 0
    if bio <> ""
        lines = (len(bio) \ 92) + 1
        shown = lines
        if not m.bioExpanded and shown > 3 then shown = 3
        bioH = shown * 30
        bioLab = psLabel(bio, 320, 108, 1150, bioH, "font:MediumSystemFont", "0xFFFFFFCC")
        bioLab.wrap = true
        bioLab.maxLines = shown
        g.appendChild(bioLab)
    end if
    textH = 108 + bioH
    if textH < 168 then textH = 168
    ' the buttons row under the text: follow (when the
    ' library says this person can be followed) and the
    ' bio toggle (only a long bio earns one)
    nodes = []
    bx = 320
    by = textH + 16
    if m.library <> invalid and m.library.canFollow
        label = "Follow"
        if m.following then label = "Following"
        pill = psPill(bx, by, label)
        g.appendChild(pill.group)
        pill.def = { id: "follow" }
        nodes.Push(pill)
        bx = bx + pill.w + 12
    end if
    if len(bio) > 160
        label = "Read more"
        if m.bioExpanded then label = "Show less"
        pill = psPill(bx, by, label)
        g.appendChild(pill.group)
        pill.def = { id: "bio" }
        nodes.Push(pill)
    end if
    height = textH
    if nodes.Count() > 0 then height = by + 38
    ' inner is invalid: the header's pills sit at absolute
    ' positions inside the row group, so the chip rows'
    ' horizontal-shift machinery must not translate it
    return { id: "header", kind: "pills", height: height, group: g, inner: invalid, nodes: nodes, items: [], focusIdx: 0, top: topY, cellW: 0 }
end function

function buildPosterCell(item as object, x as integer, w as integer, h as integer, artUrl as string, titleText as string, subText as string, progress as float, owned as boolean) as object
    cell = CreateObject("roSGNode", "Group")
    cell.translation = [x, 0]
    bg = CreateObject("roSGNode", "Rectangle")
    bg.width = w
    bg.height = h
    bg.color = "0xFFFFFF14"
    cell.appendChild(bg)
    if artUrl <> ""
        p = CreateObject("roSGNode", "Poster")
        p.width = w
        p.height = h
        p.loadDisplayMode = "scaleToFill"
        rkArt(p, artUrl)
        cell.appendChild(p)
    end if
    if owned
        tick = CreateObject("roSGNode", "Rectangle")
        tick.translation = [w - 22, 6]
        tick.width = 16
        tick.height = 16
        tick.color = m.theme.accent
        cell.appendChild(tick)
    end if
    if progress >= 0
        track = CreateObject("roSGNode", "Rectangle")
        track.translation = [0, h - 6]
        track.width = w
        track.height = 6
        track.color = "0x00000099"
        cell.appendChild(track)
        fill = CreateObject("roSGNode", "Rectangle")
        fill.translation = [0, h - 6]
        fill.width = int(w * progress)
        fill.height = 6
        fill.color = m.theme.accent
        cell.appendChild(fill)
    end if
    ring = buildPersonBorder(w, h, "0xFFFFFFFF", 4)
    ring.visible = false
    cell.appendChild(ring)
    t = psLabel(titleText, 0, h + 8, w + 21, 26, "font:SmallBoldSystemFont", "0xFFFFFFFF")
    cell.appendChild(t)
    s = psLabel(subText, 0, h + 34, w + 21, 24, "font:SmallSystemFont", "0xFFFFFF9E")
    cell.appendChild(s)
    return { group: cell, ring: ring, x: x, item: item }
end function

function railShell(topY as integer, headingText as string, cardH as integer) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, topY]
    m.rowsGroup.appendChild(g)
    g.appendChild(psLabel(headingText, 117, 0, 1100, 36, "font:MediumBoldSystemFont", "0xFFFFFFFF"))
    clip = CreateObject("roSGNode", "Group")
    clip.translation = [0, 48]
    clip.clippingRect = [0, 0, 1620, cardH]
    g.appendChild(clip)
    inner = CreateObject("roSGNode", "Group")
    clip.appendChild(inner)
    return { group: g, inner: inner }
end function

function buildUpNextRow(topY as integer, titles as object) as object
    shell = railShell(topY, "Up next for you", 292)
    nodes = []
    x = 117
    for each t in titles
        art = ""
        if t.kind = "show" then art = hmShowPoster(m.baseUrl, t.libraryId) else art = hmMoviePoster(m.baseUrl, t.libraryId)
        prog = -1.0
        if t.watch <> invalid and t.watch.state = "started" then prog = t.watch.progress
        nd = buildPosterCell(t, x, 156, 234, art, t.title, vpUpNextLine(t), prog, false)
        shell.inner.appendChild(nd.group)
        nodes.Push(nd)
        x = x + 156 + 21
    end for
    return { id: "upnext", kind: "cards", height: 48 + 292, group: shell.group, inner: shell.inner, nodes: nodes, items: titles, focusIdx: 0, top: topY, cellW: 156 }
end function

function buildCreditRail(topY as integer, rowId as string, headingText as string, credits as object, department as string) as object
    shell = railShell(topY, headingText, 292)
    nodes = []
    x = 117
    for each c in credits
        prog = -1.0
        if c.watch <> invalid and c.watch.state = "started" then prog = c.watch.progress
        nd = buildPosterCell(c, x, 156, 234, vpCreditArt(c, m.baseUrl), c.title, vpSubtitle(c, department), prog, c.libraryId >= 0)
        shell.inner.appendChild(nd.group)
        nodes.Push(nd)
        x = x + 156 + 21
    end for
    return { id: rowId, kind: "cards", height: 48 + 292, group: shell.group, inner: shell.inner, nodes: nodes, items: credits, focusIdx: 0, top: topY, cellW: 156 }
end function

function buildImageRail(topY as integer, rowId as string, headingText as string, images as object) as object
    shell = railShell(topY, headingText, 234)
    nodes = []
    x = 117
    for each im in images
        nd = buildPosterCell(im, x, 312, 176, hmResolveArtwork(m.baseUrl, im.thumb), im.title, "", -1.0, false)
        shell.inner.appendChild(nd.group)
        nodes.Push(nd)
        x = x + 312 + 21
    end for
    return { id: rowId, kind: "cards", height: 48 + 234, group: shell.group, inner: shell.inner, nodes: nodes, items: images, focusIdx: 0, top: topY, cellW: 312 }
end function

function buildFilmRows(topY as integer, credits as object) as object
    rows = []
    y = topY
    if m.person = invalid and not m.personDone
        g = CreateObject("roSGNode", "Group")
        g.translation = [0, y]
        m.rowsGroup.appendChild(g)
        g.appendChild(psLabel("Loading their filmography…", 117, 0, 900, 34, "font:MediumSystemFont", "0xFFFFFF9E"))
        rows.Push({ id: "filmloading", kind: "none", height: 40, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
        return rows
    end if
    ' the heading
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    g.appendChild(psLabel("Filmography", 117, 0, 900, 36, "font:MediumBoldSystemFont", "0xFFFFFFFF"))
    rows.Push({ id: "filmhead", kind: "none", height: 40, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 40 + 10
    tabs = vpTabs(credits)
    if tabs.Count() > 1
        nodes = []
        cg = CreateObject("roSGNode", "Group")
        cg.translation = [0, y]
        m.rowsGroup.appendChild(cg)
        inner = CreateObject("roSGNode", "Group")
        cg.appendChild(inner)
        x = 117
        defs = [{ department: "", label: "All " + iplIntStr(credits.Count()) }]
        for each t in tabs
            defs.Push({ department: t.department, label: t.department + " " + iplIntStr(t.count) })
        end for
        focusIdx = 0
        for i = 0 to defs.Count() - 1
            pill = psPill(x, 0, defs[i].label)
            inner.appendChild(pill.group)
            pill.x = x
            pill.def = { id: "dept", department: defs[i].department }
            pill.sel = (defs[i].department = m.dept)
            nodes.Push(pill)
            if defs[i].department = m.dept then focusIdx = i
            x = x + pill.w + 8
        end for
        rows.Push({ id: "deptchips", kind: "pills", height: 44, group: cg, inner: inner, nodes: nodes, items: defs, focusIdx: focusIdx, top: y, cellW: 0 })
        y = y + 44 + 10
    end if
    options = vpShowOptions(credits, m.dept)
    if options.Count() > 1
        nodes = []
        cg = CreateObject("roSGNode", "Group")
        cg.translation = [0, y]
        m.rowsGroup.appendChild(cg)
        inner = CreateObject("roSGNode", "Group")
        cg.appendChild(inner)
        x = 117
        focusIdx = 0
        for i = 0 to options.Count() - 1
            pill = psPill(x, 0, options[i].label)
            inner.appendChild(pill.group)
            pill.x = x
            pill.def = { id: "show", key: options[i].key }
            pill.sel = (options[i].key = m.showKey)
            nodes.Push(pill)
            if options[i].key = m.showKey then focusIdx = i
            x = x + pill.w + 8
        end for
        rows.Push({ id: "showchips", kind: "pills", height: 44, group: cg, inner: inner, nodes: nodes, items: options, focusIdx: focusIdx, top: y, cellW: 0 })
        y = y + 44 + 10
    end if
    ' the sort row + the grid/list switch
    nodes = []
    cg = CreateObject("roSGNode", "Group")
    cg.translation = [0, y]
    m.rowsGroup.appendChild(cg)
    inner = CreateObject("roSGNode", "Group")
    cg.appendChild(inner)
    x = 117
    sortDefs = [{ key: "newest", label: "Newest" }, { key: "oldest", label: "Oldest" }, { key: "popular", label: "Most popular" }, { key: "rated", label: "Best rated" }]
    focusIdx = 0
    for i = 0 to sortDefs.Count() - 1
        pill = psPill(x, 0, sortDefs[i].label)
        inner.appendChild(pill.group)
        pill.x = x
        pill.def = { id: "sort", key: sortDefs[i].key }
        pill.sel = (sortDefs[i].key = m.sortKey)
        nodes.Push(pill)
        if sortDefs[i].key = m.sortKey then focusIdx = i
        x = x + pill.w + 8
    end for
    viewLabel = "List"
    if not m.gridView then viewLabel = "Grid"
    pill = psPill(x + 24, 0, viewLabel)
    inner.appendChild(pill.group)
    pill.x = x + 24
    pill.def = { id: "view" }
    pill.sel = false
    nodes.Push(pill)
    rows.Push({ id: "sortchips", kind: "pills", height: 44, group: cg, inner: inner, nodes: nodes, items: sortDefs, focusIdx: focusIdx, top: y, cellW: 0 })
    y = y + 44 + 14
    ' the credits themselves
    shown = vpSort(vpFilter(credits, m.dept, m.showKey), m.sortKey)
    if m.gridView
        per = 7
        i = 0
        while i < shown.Count()
            slice = []
            j = i
            while j < shown.Count() and j < i + per
                slice.Push(shown[j])
                j = j + 1
            end while
            row = buildCreditRail(y, "filmgrid", "", slice, m.dept)
            ' a grid row carries no heading: shift its
            ' cards up over the heading space
            row.group.translation = [0, y - 48]
            row.height = 292
            row.top = y - 48
            rows.Push(row)
            y = y + 292 + 14
            i = i + per
        end while
    else
        for each c in shown
            row = buildFilmListRow(y, c)
            rows.Push(row)
            y = y + row.height + 10
        end for
    end if
    return rows
end function

function buildFilmListRow(topY as integer, c as object) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, topY]
    m.rowsGroup.appendChild(g)
    ring = buildPersonBorder(1386, 118, "0xFFFFFFFF", 4)
    ring.translation = [117 - 4, -4]
    ring.visible = false
    g.appendChild(ring)
    cell = CreateObject("roSGNode", "Group")
    cell.translation = [117, 0]
    g.appendChild(cell)
    bg = CreateObject("roSGNode", "Rectangle")
    bg.width = 72
    bg.height = 108
    bg.color = "0xFFFFFF14"
    cell.appendChild(bg)
    art = vpCreditArt(c, m.baseUrl)
    if art <> ""
        p = CreateObject("roSGNode", "Poster")
        p.width = 72
        p.height = 108
        p.loadDisplayMode = "scaleToFill"
        rkArt(p, art)
        cell.appendChild(p)
    end if
    cell.appendChild(psLabel(c.title, 96, 10, 1100, 34, "font:MediumBoldSystemFont", "0xFFFFFFFF"))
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
    cell.appendChild(psLabel(hmJoinParts(parts, " · "), 96, 52, 1100, 28, "font:SmallSystemFont", "0xFFFFFF9E"))
    nd = { group: cell, ring: ring, x: 117, item: c }
    return { id: "filmlist", kind: "cards", height: 118, group: g, inner: g, nodes: [nd], items: [c], focusIdx: 0, top: topY, cellW: 1386 }
end function

function buildCollabRow(topY as integer, collabs as object) as object
    shell = railShell(topY, "Frequent collaborators", 248)
    nodes = []
    x = 117
    for each p in collabs
        cell = CreateObject("roSGNode", "Group")
        cell.translation = [x, 0]
        bg = CreateObject("roSGNode", "Rectangle")
        bg.translation = [13, 0]
        bg.width = 129
        bg.height = 129
        bg.color = "0xFFFFFF14"
        cell.appendChild(bg)
        photoUrl = hmResolveArtwork(m.baseUrl, p.photo)
        if photoUrl <> ""
            poster = CreateObject("roSGNode", "Poster")
            poster.translation = [13, 0]
            poster.width = 129
            poster.height = 129
            poster.loadDisplayMode = "scaleToFill"
            rkArt(poster, photoUrl)
            cell.appendChild(poster)
        else
            ini = psLabel(ucase(left(p.name, 1)), 13, 0, 129, 129, "font:LargeBoldSystemFont", m.theme.text_secondary)
            ini.horizAlign = "center"
            ini.vertAlign = "center"
            cell.appendChild(ini)
        end if
        ring = buildPersonBorder(129, 129, "0xFFFFFFFF", 4)
        ring.translation = [13 - 4, -4]
        ring.visible = false
        cell.appendChild(ring)
        cell.appendChild(psLabel(p.name, 0, 135, 156, 26, "font:SmallBoldSystemFont", "0xFFFFFFFF"))
        line = hmJoinParts([p.job, iplIntStr(p.shared) + " together"], " · ")
        cell.appendChild(psLabel(line, 0, 161, 156, 24, "font:SmallSystemFont", "0xFFFFFF9E"))
        shell.inner.appendChild(cell)
        nodes.Push({ group: cell, ring: ring, x: x, item: p })
        x = x + 156 + 21
    end for
    return { id: "collab", kind: "cards", height: 48 + 248, group: shell.group, inner: shell.inner, nodes: nodes, items: collabs, focusIdx: 0, top: topY, cellW: 156 }
end function

function buildCareerRow(topY as integer, facts as object) as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, topY]
    m.rowsGroup.appendChild(g)
    g.appendChild(psLabel("Career", 117, 0, 900, 36, "font:MediumBoldSystemFont", "0xFFFFFFFF"))
    y = 48
    for each f in facts
        g.appendChild(psLabel(f.label, 117, y, 300, 30, "font:MediumSystemFont", "0xFFFFFF9E"))
        g.appendChild(psLabel(f.value, 440, y, 1000, 30, "font:MediumSystemFont", "0xFFFFFFFF"))
        y = y + 36
    end for
    return { id: "career", kind: "none", height: y, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: topY, cellW: 0 }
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
                if focused and ni = row.focusIdx
                    nd.bg.color = "0xFFFFFFFF"
                    nd.label.color = m.theme.ink
                else if nd.DoesExist("sel") and nd.sel
                    nd.bg.color = "0xFFFFFF29"
                    nd.label.color = "0xFFFFFFFF"
                else if row.id = "header" and nd.def.id = "follow" and m.following
                    nd.bg.color = thAlpha(m.theme.accent, "52")
                    nd.label.color = m.theme.accent_light
                else
                    nd.bg.color = "0xFFFFFF1F"
                    nd.label.color = "0xFFFFFFFF"
                end if
                if ni = row.focusIdx
                    if nd.x + nd.w + tx > 1620 - 48 then tx = 1620 - 48 - (nd.x + nd.w)
                    if nd.x + tx < 117 then tx = 117 - nd.x
                    if tx > 0 then tx = 0
                end if
            end for
            if row.inner <> invalid then row.inner.translation = [tx, 0]
        else if row.kind = "cards"
            tx = 0
            for ni = 0 to row.nodes.Count() - 1
                nd = row.nodes[ni]
                if nd.DoesExist("ring") and nd.ring <> invalid then nd.ring.visible = (focused and ni = row.focusIdx)
                if ni = row.focusIdx
                    if nd.x + tx < 117 then tx = 117 - nd.x
                    if nd.x + row.cellW + tx > 1620 - 48 then tx = 1620 - 48 - (nd.x + row.cellW)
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

sub renderViewer()
    if m.viewer = invalid then return
    while m.viewerGroup.getChildCount() > 0
        m.viewerGroup.removeChildIndex(0)
    end while
    bg = CreateObject("roSGNode", "Rectangle")
    bg.width = 1620
    bg.height = 1080
    bg.color = "0x000000F2"
    m.viewerGroup.appendChild(bg)
    im = m.viewer.images[m.viewer.index]
    url = hmResolveArtwork(m.baseUrl, im.full)
    if url <> ""
        p = CreateObject("roSGNode", "Poster")
        p.translation = [210, 60]
        p.width = 1200
        p.height = 860
        p.loadDisplayMode = "scaleToFit"
        rkArt(p, url)
        m.viewerGroup.appendChild(p)
    end if
    caption = im.title
    countText = iplIntStr(m.viewer.index + 1) + " / " + iplIntStr(m.viewer.images.Count())
    if caption <> "" then caption = caption + "   " + countText else caption = countText
    lab = psLabel(caption, 210, 950, 1200, 40, "font:MediumSystemFont", "0xFFFFFFFF")
    lab.horizAlign = "center"
    m.viewerGroup.appendChild(lab)
    m.viewerGroup.visible = true
end sub

' ------------------------------------------------------------ keys

function onKeyEvent(key as string, press as boolean) as boolean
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
