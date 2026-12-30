' SocialScreen: friends on other servers, the playlist catalog, and what comes
' from somebody else's server. the shell only opens it when the server says
' it's connected to metasync. the rules are in source/player/sociallogic.brs,
' this file asks, draws and moves the focus.
'
' GET /api/social/overview, /api/social/view/<handle>, /api/social/search;
' POST /api/social/
' friends/request|respond|remove, /api/social/blend; GET /api/playlist-catalog/
' search, /entries/<key>; GET, POST /api/playlist-follows, POST .../copy,
' GET .../<id>/songs, DELETE .../<id>.
'
' a page of your own is made in the web player: there's no typing one here.

sub init()
    m.canvasRect = m.top.findNode("canvasRect")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.saidGroup = m.top.findNode("saidGroup")
    m.theme = thDefaultTheme()
    m.saidTimer = CreateObject("roSGNode", "Timer")
    m.saidTimer.duration = 5
    m.saidTimer.observeField("fire", "onSaidOver")
    m.top.appendChild(m.saidTimer)
    ' who plays what changes by itself
    m.againTimer = CreateObject("roSGNode", "Timer")
    m.againTimer.duration = 45
    m.againTimer.repeat = true
    m.againTimer.observeField("fire", "onAgain")
    m.top.appendChild(m.againTimer)
    m.top.observeField("visible", "onShown")
    ' a page on top that changed something tells the ones below
    if not m.global.hasField("socialTurn") then m.global.addField("socialTurn", "integer", false)
    m.attempt = 0
    soReset()
end sub

sub soReset()
    m.loaded = false
    m.revoked = false
    m.baseUrl = ""
    m.tab = "friends"
    m.ov = invalid
    m.ovWhy = ""
    ' who was looked for by name, and who was found
    m.look = invalid
    m.lookN = 0
    m.cat = { words: "", genre: "", entries: [], more: false, note: "", asked: false, busy: false, n: 0 }
    m.follows = invalid
    m.followsWhy = ""
    m.prof = invalid
    m.span = 0
    m.whole = invalid
    m.their = invalid
    m.why = ""
    m.blend = invalid
    m.busy = ""
    m.sure = false
    m.lookFor = false
    m.shown = 40
    m.rows = []
    m.focusRowIdx = 0
    m.scrollY = 0
    m.y = 0
    m.turn = m.global.socialTurn
end sub

sub onThemeData()
    td = m.top.themeData
    if td <> invalid and rkType(td) = "roAssociativeArray" and td.Count() > 0
        m.theme = td
        soColours()
    end if
end sub

' the page's colours: the app's, or the look a friend picked for theirs
sub soColours()
    m.c = { light: false, page: m.theme.bg, card: "0xFFFFFF0F", ink: "0xFFFFFFFF", soft: "0xFFFFFFC7", faint: m.theme.text_secondary, accent: m.theme.accent, onAccent: m.theme.on_accent, grey: false }
    if m.top.page = "profile"
        look = ""
        accent = ""
        who = soWho()
        if who <> invalid
            look = who.look
            accent = who.accent
        end if
        m.c = soDress(look, accent)
        m.c.grey = m.c.id = "mono"
    end if
    m.canvasRect.color = m.c.page
end sub

function soWho() as dynamic
    if m.prof <> invalid then return m.prof.person
    if m.top.seed <> invalid and m.top.seed.DoesExist("handle") then return m.top.seed
    return invalid
end function

function nowS() as longinteger
    dt = CreateObject("roDateTime")
    return dt.AsSeconds() * 1&
end function

' ------------------------------------------------------------ asking

sub startSocial()
    m.attempt = m.attempt + 1
    soReset()
    soColours()
    record = vaultLoad()
    if record = invalid
        m.top.deviceRevoked = true
        return
    end if
    m.baseUrl = vaultPlaceBase(record)
    while right(m.baseUrl, 1) = "/"
        m.baseUrl = left(m.baseUrl, len(m.baseUrl) - 1)
    end while
    if m.top.page = "social"
        ask("overview", "get", "/api/social/overview", "")
        m.againTimer.control = "start"
    else if m.top.page = "profile"
        ask("overview", "get", "/api/social/overview", "")
        ask("view", "get", "/api/social/view/" + hmUrlEncode(m.top.handle), "")
        if m.top.playMissing then ask("mzopen", "get", mzOpenPath(), "")
    else if m.top.page = "entry"
        ask("whole", "get", "/api/playlist-catalog/entries/" + hmUrlEncode(m.top.seed.key), "")
    else if m.top.page = "by"
        m.cat.words = m.top.handle
        askCatalog(false)
        lookFor(m.top.handle)
    else if m.top.page = "followed"
        ask("songs", "get", "/api/playlist-follows/" + iplIntStr(m.top.seed.id) + "/songs", "")
    end if
    buildRows()
end sub

' behind most of these other servers are asked, one after another
sub ask(tag as string, operation as string, path as string, body as string)
    task = CreateObject("roSGNode", "ApiTask")
    if task = invalid then return
    m.top.appendChild(task)
    task.observeField("outcome", "onAnswer")
    task.tag = tag
    task.epoch = m.attempt
    task.operation = operation
    task.path = path
    task.body = body
    task.deadlineMs = 90000
    task.control = "RUN"
end sub

sub onAnswer(event as object)
    task = event.getRoSGNode()
    if task = invalid then return
    tag = task.tag
    outcome = task.outcome
    data = task.data
    body = task.response
    code = task.httpCode
    epoch = task.epoch
    m.top.removeChild(task)
    if epoch <> m.attempt then return
    if outcome = "unauthorized"
        if not m.revoked
            m.revoked = true
            m.top.deviceRevoked = true
        end if
        return
    end if
    good = outcome = "success"
    if tag = "overview"
        if good
            m.ov = soOverview(data, nowS())
            m.ovWhy = ""
            m.top.asksCount = m.ov.asks.Count()
        else if m.ov = invalid
            m.ovWhy = soWhy(outcome, body)
        end if
        if m.top.page = "social" and m.tab <> "friends" then buildHead() else buildRows()
    else if tag = "view"
        if good then m.prof = soPage(data, nowS())
        if m.prof = invalid
            m.why = soWhy(outcome, body)
            if code = 404 then m.why = "This page isn't there any more."
        end if
        soColours()
        buildRows()
    else if tag = "mzopen"
        m.lookFor = mzOpen(outcome, code)
        buildRows()
    else if left(tag, 7) = "catalog"
        if tag <> "catalog" + iplIntStr(m.cat.n) then return
        m.cat.busy = false
        first = m.cat.entries.Count() = 0
        found = []
        if good then found = soEntries(data.results)
        if first then m.cat.note = soCatalogNote(outcome, data, m.cat.words)
        have = {}
        for each e in m.cat.entries
            have[e.key] = true
        end for
        for each e in found
            if not have.DoesExist(e.key) then m.cat.entries.Push(e)
        end for
        m.cat.more = good and hmBoolOrDef(data.more, false) and found.Count() > 0
        buildRows()
    else if left(tag, 6) = "people"
        if m.look = invalid or tag <> "people" + iplIntStr(m.lookN) then return
        if good then m.look.people = soPeople(data.results, nowS())
        m.look.note = ""
        if not good
            m.look.note = soWhy(outcome, body)
        else if m.look.people.Count() = 0
            m.look.note = "Nobody by that name. People who only go by their code don't show up here."
        end if
        at = ""
        if m.focusRowIdx < m.rows.Count() then at = m.rows[m.focusRowIdx].id
        buildRows()
        ' the remote goes on to who was found, unless it's somewhere else by now
        if m.top.page = "social" and (at = "tabs" or at = "lookend")
            for i = 0 to m.rows.Count() - 1
                if m.rows[i].id = "l0" then m.focusRowIdx = i
            end for
            showFocus()
        end if
    else if tag = "follows"
        if good then m.follows = soFollows(data)
        if m.follows = invalid then m.followsWhy = soWhy(outcome, body)
        buildRows()
    else if tag = "whole"
        if good then m.whole = soWhole(data)
        if m.whole = invalid then m.why = soWhy(outcome, body)
        buildRows()
    else if tag = "songs"
        if good then m.their = soFollowPage(data)
        if m.their = invalid then m.why = soWhy(outcome, body)
        buildRows()
    else
        onDone(tag, good, soWhy(outcome, body), data)
    end if
end sub

' something was asked for, and this is how it went
sub onDone(tag as string, good as boolean, why as string, data as dynamic)
    m.busy = ""
    m.sure = false
    if not good
        say(why)
        buildRows()
        return
    end if
    m.global.socialTurn = m.global.socialTurn + 1
    m.turn = m.global.socialTurn
    if tag = "blend"
        m.blend = { id: hmIntOrDef(data.playlist_id, -1), name: hmStrOrNull(data.name), songs: hmIntOrDef(data.track_count, 0), here: hmIntOrDef(data.owned_count, 0) }
        say(m.blend.name + ": " + muPlural(m.blend.songs, "song") + ", " + m.blend.here.toStr() + " of them in your library. It's with your playlists.")
        buildRows()
    else if tag = "mirror"
        f = soFollow(data.follow)
        if f <> invalid
            e = m.top.seed
            if m.whole <> invalid then e = m.whole.entry
            e.followed = true
            e.mirrors = f.mirrors
            if f.mirrors then e.playlistId = f.playlistId else e.followId = f.id
            if m.whole <> invalid then m.whole.entry = e else m.top.seed = e
            if f.mirrors then say(e.name + " is with your playlists now, and stays in step with theirs.") else say("You follow " + e.name + " now. It plays from their server.")
        end if
        buildRows()
    else if tag = "copy"
        pl = data.playlist
        nm = ""
        if rkType(pl) = "roAssociativeArray"
            m.copied = hmIntOrDef(pl.id, -1)
            nm = hmStrOrNull(pl.name)
        end if
        say(nm + " is with your playlists now. This copy is yours to change.")
        buildRows()
    else if tag = "stop"
        say("You don't follow this one any more.")
        m.their = invalid
        m.why = "You don't follow this one any more."
        buildRows()
    else
        ' a friend: asked, answered or ended
        say(tag)
        ask("overview", "get", "/api/social/overview", "")
        if m.top.page = "profile" then ask("view", "get", "/api/social/view/" + hmUrlEncode(m.top.handle), "")
        buildRows()
    end if
end sub

sub onAgain()
    if not m.top.visible or m.tab <> "friends" then return
    ask("overview", "get", "/api/social/overview", "")
end sub

' back from a page on top: what was changed there shows here
sub onShown()
    if not m.top.visible then return
    if m.baseUrl = "" or m.turn = m.global.socialTurn then return
    m.turn = m.global.socialTurn
    if m.top.page = "followed" or m.top.page = "entry" or m.top.page = "by" then return
    ask("overview", "get", "/api/social/overview", "")
    if m.top.page = "profile"
        ask("view", "get", "/api/social/view/" + hmUrlEncode(m.top.handle), "")
        return
    end if
    m.follows = invalid
    m.followsWhy = ""
    if m.tab = "following"
        ask("follows", "get", "/api/playlist-follows", "")
    else if m.cat.asked
        askCatalog(false)
    end if
end sub

sub askCatalog(more as boolean)
    if not more
        m.cat.entries = []
        m.cat.more = false
        m.cat.note = ""
    end if
    m.cat.asked = true
    m.cat.busy = true
    m.cat.n = m.cat.n + 1
    ask("catalog" + iplIntStr(m.cat.n), "get", soCatalogPath(m.cat.words, m.cat.genre, m.cat.entries.Count()), "")
end sub

sub lookFor(words as string)
    m.lookN = m.lookN + 1
    m.look = { words: words, people: [], note: "One moment." }
    ask("people" + iplIntStr(m.lookN), "get", soPeoplePath(words), "")
end sub

sub send(tag as string, key as string, path as string, what as object)
    if m.busy <> "" then return
    m.busy = key
    ask(tag, "post", path, FormatJson(what))
    buildRows()
end sub

' ------------------------------------------------------------ words at the foot

sub say(text as string)
    while m.saidGroup.getChildCount() > 0
        m.saidGroup.removeChildIndex(0)
    end while
    w = uiTextWidth(text, 15, "medium") + 72
    if w > 1600 then w = 1600
    x = int((1920 - w) / 2)
    m.saidGroup.appendChild(uiRound(x, 980, w, 68, 32, m.theme.card_raised))
    m.saidGroup.appendChild(uiRing(x, 980, w, 68, 32, 2, "0xFFFFFF33"))
    m.saidGroup.appendChild(uiLabel(text, x + 32, 980, w - 64, 68, 15, "medium", "0xFFFFFFFF", "center"))
    m.saidGroup.visible = true
    m.saidTimer.control = "stop"
    m.saidTimer.control = "start"
end sub

sub onSaidOver()
    m.saidGroup.visible = false
end sub

' ------------------------------------------------------------ rows

' a row of the page. lead: how much above it belongs to it (its heading)
function addRow(id as string, h as integer, gap as integer, lead as integer) as object
    g = uiGroup(0, m.y)
    m.rowsGroup.appendChild(g)
    inner = uiGroup(0, 0)
    g.appendChild(inner)
    row = { id: id, group: g, inner: inner, nodes: [], focusIdx: 0, top: m.y, height: h, lead: lead }
    m.rows.Push(row)
    m.y = m.y + h + gap
    return row
end function

sub addHeading(text as string)
    row = addRow("", 48, 16, 0)
    row.group.appendChild(uiLabel(text, 156, 0, 1684, 48, 20, "bold", m.c.ink, "left"))
end sub

' nothing here, and what would put something here
sub addNote(title as string, text as string)
    lines = wrapCount(text, 15, 1540)
    h = 122 + lines * 42
    row = addRow("", h, 32, 0)
    row.group.appendChild(uiRound(156, 0, 1684, h, 28, m.c.card))
    row.group.appendChild(uiLabel(title, 196, 32, 1600, 44, 18, "bold", m.c.ink, "left"))
    row.group.appendChild(uiParagraph(text, 196, 88, 1560, 15, 21, lines + 1, "regular", m.c.soft))
end sub

function wrapCount(text as string, sp as float, w as integer) as integer
    if text = "" then return 0
    lines = 1
    cur = 0
    spaceW = uiTextWidth(" ", sp, "regular")
    for each word in text.Split(" ")
        ww = uiTextWidth(word, sp, "regular")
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

' a button. main: the one that matters most. on: picked. dull: not now
function addPill(row as object, x as integer, y as integer, text as string, icon as string, act as object, main = false as boolean, dull = false as boolean) as integer
    tw = uiTextWidth(text, 14, "semibold")
    tx = 36
    if icon <> "" then tx = 80
    w = tx + tw + 40
    g = uiGroup(x, y)
    row.inner.appendChild(g)
    rest = m.c.ink
    fill = left(m.c.ink, 8) + "1C"
    if main
        rest = m.c.onAccent
        fill = m.c.accent
    end if
    if dull then rest = left(rest, 8) + "73"
    bg = uiRound(0, 0, w, 72, 36, fill)
    g.appendChild(bg)
    ic = invalid
    if icon <> ""
        ic = uiIcon(icon, 32, 19, 34, rest)
        g.appendChild(ic)
    end if
    lab = uiLabel(text, tx, 0, tw + 12, 72, 14, "semibold", rest, "left")
    g.appendChild(lab)
    row.nodes.Push({ kind: "pill", x: x, w: w, group: g, bg: bg, icon: ic, label: lab, fill: fill, rest: rest, act: act, dull: dull })
    return x + w + 20
end function

' something with a picture: the ring goes around all of it
function addCard(row as object, x as integer, y as integer, w as integer, h as integer, radius as integer, act as object) as object
    g = uiGroup(x, y)
    row.inner.appendChild(g)
    colour = "0xFFFFFFFF"
    if m.c.light then colour = m.c.ink
    ring = uiRing(-6, -6, w + 12, h + 12, radius, 6, colour)
    ring.visible = false
    row.nodes.Push({ kind: "card", x: x, w: w, group: g, ring: ring, act: act })
    return { group: g, ring: ring }
end function

' a round face with a ring in their colour, or their first letter
sub addFace(g as object, x as integer, y as integer, size as integer, p as object, ringColour as string)
    file = p.face
    if file <> "" and uiHasMask(size, size, size \ 2)
        art = uiArt("", x, y, size, size, size \ 2, p.color)
        art.poster.uri = file
        g.appendChild(art.group)
    else
        g.appendChild(uiRound(x, y, size, size, size \ 2, p.color))
        letter = p.name
        if left(letter, 1) = "@" then letter = mid(letter, 2)
        g.appendChild(uiLabel(ucase(left(letter, 1)), x, y, size, size, size / 5, "bold", "0xFFFFFFFF", "center"))
    end if
    if ringColour <> ""
        ring = CreateObject("roSGNode", "Poster")
        ring.uri = "pkg:/images/social/ring_" + (size + 12).toStr() + ".png"
        ring.translation = [x - 6, y - 6]
        ring.width = size + 12
        ring.height = size + 12
        uiTint(ring, ringColour)
        g.appendChild(ring)
    end if
end sub

' a cover, or the first letter where there's none
sub addCover(g as object, x as integer, y as integer, size as integer, radius as integer, url as string, name as string)
    shown = hmResolveArtwork(m.baseUrl, url)
    if shown = ""
        g.appendChild(uiRound(x, y, size, size, radius, m.theme.bg_raised2))
        g.appendChild(uiLabel(ucase(left(name, 1)), x, y, size, size, size / 6, "bold", "0xFFFFFFB3", "center"))
        return
    end if
    g.appendChild(uiArt(shown, x, y, size, size, radius, m.theme.bg_raised2).group)
end sub

' what they play, after a small sound picture
sub addPlaying(g as object, x as integer, y as integer, w as integer, on as object, colour as string)
    icon = "graphic_eq"
    if on.paused then icon = "pause"
    g.appendChild(uiIcon(icon, x, y + 2, 28, colour))
    g.appendChild(uiLabel(soPlays(on), x + 38, y, w - 38, 32, 12.5, "medium", colour, "left"))
end sub

sub buildRows()
    keepId = ""
    keepIdx = 0
    if m.focusRowIdx < m.rows.Count()
        keepId = m.rows[m.focusRowIdx].id
        keepIdx = m.rows[m.focusRowIdx].focusIdx
    end if
    while m.rowsGroup.getChildCount() > 0
        m.rowsGroup.removeChildIndex(0)
    end while
    m.rows = []
    m.y = 48
    if m.top.page = "profile"
        buildProfile()
    else if m.top.page = "entry"
        buildEntry()
    else if m.top.page = "followed"
        buildTheirs()
    else if m.top.page = "by"
        buildBy()
    else
        buildSocial()
    end if
    m.loaded = true
    m.focusRowIdx = nextFocusable(-1, 1)
    if m.focusRowIdx < 0 then m.focusRowIdx = 0
    if keepId <> ""
        for i = 0 to m.rows.Count() - 1
            if m.rows[i].id = keepId and m.rows[i].nodes.Count() > 0
                m.focusRowIdx = i
                if keepIdx >= m.rows[i].nodes.Count() then keepIdx = m.rows[i].nodes.Count() - 1
                m.rows[i].focusIdx = keepIdx
                exit for
            end if
        end for
    end if
    showFocus()
end sub

' the answer came while another list is open: only the head changes with it
sub buildHead()
    buildRows()
end sub

' ------------------------------------------------------------ the three lists

sub buildSocial()
    row = addRow("", 60, 28, 0)
    row.group.appendChild(uiLabel("Social", 156, 0, 700, 60, 30, "extrabold", m.c.ink, "left"))
    row = addRow("tabs", 72, 36, 0)
    x = 156
    label = "Friends"
    if m.ov <> invalid and m.ov.asks.Count() > 0 then label = label + " · " + m.ov.asks.Count().toStr() + " new"
    for each t in [["friends", label], ["catalog", "Catalog"], ["following", "Following"]]
        x = addPill(row, x, 0, t[1], "", { do: "tab", id: t[0] }, m.tab = t[0])
    end for
    x = x + 24
    if m.tab = "friends" and m.ov <> invalid and m.ov.mine and m.ov.configured then
        x = addPill(row, x, 0, "Find people", "person_add", { do: "add" })
    end if
    if m.tab = "friends" and m.ov <> invalid and m.ov.me <> invalid and m.ov.me.handle <> "" and m.ov.mine then x = addPill(row, x, 0, "Your page", "", { do: "person", person: m.ov.me })
    ' below the player's little window, which sits in the corner above
    if m.tab = "friends" and m.ov <> invalid and m.ov.code <> "" then row.group.appendChild(uiLabel("Your friend code: " + m.ov.code, 1360, 0, 480, 72, 14, "medium", m.c.faint, "right"))
    if m.tab = "catalog"
        if m.cat.words = ""
            x = addPill(row, x, 0, "Search", "search", { do: "search" })
        else
            x = addPill(row, x, 0, m.cat.words, "close", { do: "nosearch" })
        end if
    end if
    if m.tab = "friends"
        buildFriends()
    else if m.tab = "catalog"
        buildCatalog()
    else
        buildFollowing()
    end if
end sub

sub buildFriends()
    if m.ov = invalid
        if m.ovWhy = ""
            addNote("Your friends", "One moment.")
        else
            addNote("Your friends can't be shown right now", m.ovWhy)
        end if
        return
    end if
    if m.look <> invalid
        addHeading("People called " + chr(34) + m.look.words + chr(34))
        if m.look.people.Count() > 0 then personGrid("l", m.look.people) else addNote("Find people", m.look.note)
        row = addRow("lookend", 72, 32, 0)
        addPill(row, 156, 0, "Look for somebody else", "search", { do: "add" })
        addPill(row, 156 + 20 + row.nodes[0].w, 0, "Close", "close", { do: "nopeople" })
    end if
    if not m.ov.configured
        addNote("Your server isn't connected to MetaSync", "Connect it in SoulSync's settings, and friends on other servers can find you.")
    else if not m.ov.mine
        addNote("Make a page to have friends here", "It's made in the web player, under Friends: you pick a name and what it shows. Then people on other SoulSync servers can find you, and you them.")
    end if
    if m.ov.asks.Count() > 0
        addHeading("Friend requests")
        for each a in m.ov.asks
            waitingRow(a, true)
        end for
        m.y = m.y + 16
    end if
    if m.ov.trouble <> "" then addNote("Your friends can't be shown right now", m.ov.trouble)
    if m.ov.friends.Count() > 0
        addHeading("Friends")
        personGrid("f", m.ov.friends)
    else if m.ov.mine and m.ov.configured and m.ov.trouble = ""
        addNote("No friends yet", "Look for somebody by name, or swap friend codes. You see what they're playing when they share it.")
    end if
    if m.ov.house.Count() > 0
        addHeading("In this house")
        personGrid("h", m.ov.house)
    end if
    if m.ov.asked.Count() > 0
        addHeading("You asked")
        for each a in m.ov.asked
            waitingRow(a, false)
        end for
    end if
end sub

sub waitingRow(a as object, theyAsk as boolean)
    row = addRow("w" + a.id, 104, 16, 0)
    dress = soDress(a.person.look, a.person.accent)
    addFace(row.group, 160, 4, 96, a.person, dress.accent)
    row.group.appendChild(uiLabel(a.person.name, 284, 12, 700, 40, 17, "semibold", m.c.ink, "left"))
    row.group.appendChild(uiLabel("@" + a.person.handle, 284, 54, 700, 32, 13, "regular", m.c.faint, "left"))
    dull = m.busy <> ""
    if theyAsk
        x = addPill(row, 1010, 16, "Accept", "check", { do: "answer", id: a.id, how: "accept", name: a.person.name }, true, dull)
        x = addPill(row, x, 16, "Decline", "", { do: "answer", id: a.id, how: "decline", name: a.person.name }, false, dull)
        x = addPill(row, x, 16, "Their page", "", { do: "person", person: a.person })
    else
        x = addPill(row, 1010, 16, "Take it back", "", { do: "takeback", id: a.id, name: a.person.name }, false, dull)
    end if
end sub

sub personGrid(name as string, people as object)
    for i = 0 to people.Count() - 1 step 3
        lead = 0
        if i = 0 then lead = 64
        row = addRow(name + iplIntStr(i), 196, 26, lead)
        for k = 0 to 2
            if i + k < people.Count() then personCard(row, 156 + k * 570, people[i + k])
        end for
    end for
    m.y = m.y + 12
end sub

sub personCard(row as object, x as integer, p as object)
    dress = soDress(p.look, p.accent)
    card = addCard(row, x, 0, 544, 196, 32, { do: "person", person: p })
    g = card.group
    g.appendChild(uiRound(0, 0, 544, 196, 28, "0x15161FFF"))
    addFace(g, 28, 38, 120, p, dress.accent)
    g.appendChild(uiLabel(p.name, 176, 34, 344, 40, 17, "bold", "0xFFFFFFFF", "left"))
    line = "@" + p.handle
    if p.match >= 0 then line = line + " · " + soMatch(p.match)
    g.appendChild(uiLabel(line, 176, 78, 344, 30, 12.5, "regular", "0xFFFFFFA8", "left"))
    if p.on <> invalid
        addPlaying(g, 176, 118, 344, p.on, m.theme.accent_light)
    else if p.bio <> ""
        g.appendChild(uiLabel(p.bio, 176, 118, 344, 32, 12.5, "regular", "0xFFFFFF99", "left"))
    end if
    g.appendChild(card.ring)
end sub

sub buildCatalog()
    if not m.cat.asked then askCatalog(false)
    genres = soGenres(m.cat.entries, m.cat.genre)
    if genres.Count() > 1 or m.cat.genre <> ""
        row = addRow("genres", 72, 32, 0)
        x = addPill(row, 156, 0, "Everything", "", { do: "genre", name: "" }, m.cat.genre = "")
        for each g in genres
            x = addPill(row, x, 0, g, "", { do: "genre", name: g }, lcase(g) = lcase(m.cat.genre))
        end for
    end if
    if m.cat.entries.Count() = 0
        if m.cat.note <> "" then addNote("Nothing to show", m.cat.note) else addNote("The catalog", "Playlists people on other SoulSync servers have published. One moment.")
        return
    end if
    for i = 0 to m.cat.entries.Count() - 1 step 5
        row = addRow("c" + iplIntStr(i), 416, 28, 0)
        for k = 0 to 4
            if i + k < m.cat.entries.Count() then entryCard(row, 156 + k * 347, m.cat.entries[i + k])
        end for
    end for
end sub

sub entryCard(row as object, x as integer, e as object)
    line = muPlural(e.songs, "song")
    if e.owner <> "" then line = e.owner + " · " + line
    listCard(row, x, e.cover, e.name, line, soFits(e), m.c.faint, soYours(e), { do: "entry", entry: e })
end sub

sub listCard(row as object, x as integer, cover as string, name as string, line as string, more as string, moreColour as string, badge as string, act as object)
    card = addCard(row, x, 0, 296, 296, 28, act)
    g = card.group
    addCover(g, 0, 0, 296, 24, cover, name)
    if badge <> ""
        w = uiTextWidth(badge, 11, "semibold") + 32
        g.appendChild(uiRound(14, 14, w, 40, 20, "0x000000C7"))
        g.appendChild(uiLabel(badge, 14, 14, w, 40, 11, "semibold", "0xFFFFFFFF", "center"))
    end if
    g.appendChild(uiLabel(name, 0, 310, 296, 38, 15, "semibold", m.c.ink, "left"))
    g.appendChild(uiLabel(line, 0, 350, 296, 30, 12, "regular", m.c.soft, "left"))
    if more <> "" then g.appendChild(uiLabel(more, 0, 382, 296, 30, 12, "regular", moreColour, "left"))
    g.appendChild(card.ring)
end sub

sub buildFollowing()
    if m.follows = invalid
        if m.followsWhy <> ""
            addNote("This can't be shown right now", m.followsWhy)
        else
            ask("follows", "get", "/api/playlist-follows", "")
            m.followsWhy = " "
            addNote("From other servers", "One moment.")
        end if
        return
    end if
    if m.follows.Count() = 0
        addNote("Nothing from other servers yet", "Pick a playlist in the catalog. A mirror stays in step with theirs, and one that streams plays from their server.")
        return
    end if
    for i = 0 to m.follows.Count() - 1 step 5
        row = addRow("o" + iplIntStr(i), 416, 28, 0)
        for k = 0 to 4
            if i + k < m.follows.Count()
                f = m.follows[i + k]
                line = soFollowLine(f)
                listCard(row, 156 + k * 347, f.cover, f.name, line, f.host, m.c.faint, "", { do: "follow", follow: f })
                if f.problem <> "" then row.nodes[k].group.getChild(row.nodes[k].group.getChildCount() - 3).color = "0xFBBF24FF"
            end if
        end for
    end for
end sub

' ------------------------------------------------------------ somebody's page

sub buildProfile()
    m.y = 0
    who = soWho()
    if who = invalid then who = soPerson({ handle: m.top.handle }, nowS())
    hero = addRow("", 510, 24, 0)
    g = hero.group
    banner = CreateObject("roSGNode", "Poster")
    banner.width = 1920
    banner.height = 510
    banner.uri = m.c.banner
    g.appendChild(banner)
    addFace(g, 156, 168, 230, who, m.c.accent)
    g.appendChild(uiLabel(who.name, 430, 150, 1000, 84, 36, "extrabold", m.c.over, "left"))
    line = "@" + who.handle
    if who.match >= 0 and (m.prof = invalid or not m.prof.own) then line = line + " · " + soMatch(who.match)
    g.appendChild(uiLabel(line, 430, 240, 1000, 36, 15, "medium", m.c.overSoft, "left"))
    y = 286
    if who.on <> invalid
        addPlaying(g, 430, y, 900, who.on, m.c.over)
        y = y + 44
    end if
    if who.bio <> ""
        g.appendChild(uiParagraph(who.bio, 430, y, 1000, 15, 21, 2, "regular", m.c.over))
        y = y + 42 * lesser(2, wrapCount(who.bio, 15, 1000)) + 8
    end if
    if m.prof <> invalid and m.prof.spans.Count() > 0 then g.appendChild(uiLabel(soNumbers(m.prof.spans[m.span]), 430, y, 1000, 36, 14, "semibold", m.c.overSoft, "left"))
    if m.prof = invalid
        if m.why <> "" then addNote("This page can't be shown", m.why)
        return
    end if

    profileButtons()
    p = m.prof
    if who.on <> invalid and who.on.song <> invalid and not p.own
        play = songPlay(who.on.song)
        if play <> invalid
            addHeading("Now playing")
            songLine("now", who.on.song, play, 64, 0)
            m.y = m.y + 24
        end if
    end if
    if not p.own and p.shared.Count() > 0
        addHeading("You both play " + muPlural(p.shared.Count(), "artist"))
        if p.genres.Count() > 0
            m.y = m.y - 12
            row = addRow("", 34, 18, 0)
            row.group.appendChild(uiLabel(hmJoinParts(hmTake(p.genres, 6), " · "), 156, 0, 1684, 34, 14, "regular", m.c.soft, "left"))
        end if
        row = addRow("shared", 300, 28, 112)
        for i = 0 to p.shared.Count() - 1
            a = p.shared[i]
            artistCard(row, 156 + i * 248, a, "you " + a.mine.toStr() + ", they " + a.theirs.toStr())
        end for
    end if
    if p.spans.Count() = 0
        if p.own
            addNote("No plays to show", "What you play most shows up here, when you let your page show it. That's a switch in the web player, under Friends.")
        else if not p.plays
            addNote("They keep their plays to themselves", "With both of you sharing what you play, this page shows how close your tastes are.")
        end if
    else
        s = p.spans[m.span]
        if p.spans.Count() > 1
            row = addRow("spans", 72, 30, 0)
            x = 156
            for i = 0 to p.spans.Count() - 1
                x = addPill(row, x, 0, p.spans[i].label, "", { do: "span", at: i }, i = m.span)
            end for
        end if
        they = "they"
        if p.own then they = "you"
        addHeading("Artists " + they + " play most")
        row = addRow("artists", 300, 28, 64)
        for i = 0 to s.artists.Count() - 1
            artistCard(row, 156 + i * 248, s.artists[i], muPlural(s.artists[i].plays, "play"))
        end for
        if s.songs.Count() > 0
            addHeading("Songs " + they + " play most")
            for i = 0 to s.songs.Count() - 1
                if i < 10
                    lead = 0
                    if i = 0 then lead = 64
                    songLine("s" + iplIntStr(i), s.songs[i], songPlay(s.songs[i]), lead, i)
                end if
            end for
            m.y = m.y + 24
        end if
        if s.genres.Count() > 0
            addHeading("What " + they + " listen to")
            row = addRow("", 40, 32, 0)
            row.group.appendChild(uiLabel(soGenreLine(s.genres), 156, 0, 1684, 40, 16, "medium", m.c.soft, "left"))
        end if
    end if
    if p.albums.Count() > 0
        addHeading("Albums")
        row = addRow("albums", 390, 24, 64)
        for i = 0 to p.albums.Count() - 1
            a = p.albums[i]
            art = a.imageUrl
            if a.id >= 0 then art = hmAlbumArtwork(m.baseUrl, a.id)
            listCard(row, 156 + i * 347, art, a.title, a.artist, "", "", "", { do: "album", album: a, art: art })
        end for
    end if
    if p.rotation.Count() > 0
        addHeading("They play these, you don't have them")
        row = addRow("rotation", 300, 28, 64)
        for i = 0 to p.rotation.Count() - 1
            artistCard(row, 156 + i * 248, p.rotation[i], "")
        end for
    end if
    if p.playlists.Count() > 0
        if p.own then addHeading("Your playlists in the catalog") else addHeading("Their playlists")
        row = addRow("lists", 416, 28, 64)
        for i = 0 to p.playlists.Count() - 1
            entryCard(row, 156 + i * 347, p.playlists[i])
        end for
    end if
end sub

function lesser(a as integer, b as integer) as integer
    if a < b then return a
    return b
end function

sub profileButtons()
    p = m.prof
    if p.own then return
    dull = m.busy <> ""
    row = addRow("buttons", 72, 32, 510)
    x = 156
    if m.blend <> invalid
        x = addPill(row, x, 0, "Open the blend", "queue_music", { do: "openblend" }, true)
    else if p.plays
        label = "Make a blend"
        if m.busy = "blend" then label = "Blending…"
        x = addPill(row, x, 0, label, "auto_awesome", { do: "blend" }, true, dull)
    end if
    if m.ov <> invalid and m.ov.mine and m.ov.configured
        tie = soTie(m.ov, p.person.handle)
        if tie = "asked"
            x = addPill(row, x, 0, "Asked", "check", { do: "none" }, false, true)
        else if tie = "asks"
            x = addPill(row, x, 0, "Accept as a friend", "person_add", { do: "answer", id: soAskId(m.ov, p.person.handle), how: "accept", name: p.person.name }, true, dull)
        else if tie = "friend"
            label = "Remove friend"
            if m.sure then label = "Really remove?"
            x = addPill(row, x, 0, label, "", { do: "unfriend" }, false, dull)
        else if tie = "none"
            x = addPill(row, x, 0, "Add friend", "person_add", { do: "askfriend" }, true, dull)
        end if
    end if
    ' nothing to press: the page still starts at its top
    if row.nodes.Count() = 0 then m.y = m.y - 104
end sub

' your copy of a song they play, or one to look for, or invalid
function songPlay(s as object) as dynamic
    art = ""
    if s.albumId >= 0 then art = hmAlbumArtwork(m.baseUrl, s.albumId) else art = hmResolveArtwork(m.baseUrl, s.imageUrl)
    if s.trackId >= 0 and s.unplayable = ""
        parent = ""
        if s.albumId >= 0 then parent = iplIntStr(s.albumId)
        return muPlayable(m.baseUrl, iplIntStr(s.trackId), s.title, s.artist, art, parent, s.durationMs)
    end if
    if m.lookFor and mzCanFind(s) then return mzItem(s, art)
    return invalid
end function

sub songLine(id as string, s as object, play as dynamic, lead as integer, at as integer)
    act = { do: "none" }
    if play <> invalid then act = { do: "song", at: at, id: id }
    words = hmJoinParts([s.artist, s.album], " · ")
    if play = invalid then words = hmJoinParts([s.artist, "Not in your library"], " · ")
    right1 = ""
    if s.plays > 0 then right1 = muPlural(s.plays, "play")
    art = ""
    if s.albumId >= 0 then art = hmAlbumArtwork(m.baseUrl, s.albumId) else art = s.imageUrl
    addLine(id, art, "", s.title, words, right1, play <> invalid, lead, act)
end sub

' one song: its cover or its number, two lines of words, and something at the end
sub addLine(id as string, art as string, number as string, title as string, words as string, atEnd as string, can as boolean, lead as integer, act as object)
    row = addRow(id, 96, 6, lead)
    g = uiGroup(156, 0)
    row.inner.appendChild(g)
    bg = uiRound(0, 0, 1684, 96, 20, "0x00000000")
    g.appendChild(bg)
    ink = m.c.ink
    if not can then ink = m.c.faint
    x = 104
    if number <> ""
        g.appendChild(uiLabel(number, 8, 0, 72, 96, 15, "medium", m.c.faint, "center"))
        x = 96
    else
        addCover(g, 12, 12, 72, 14, art, title)
    end if
    a = uiLabel(title, x, 14, 1300, 38, 16, "semibold", ink, "left")
    b = uiLabel(words, x, 52, 1300, 30, 12.5, "regular", m.c.faint, "left")
    c = uiLabel(atEnd, 1420, 0, 236, 96, 13.5, "regular", m.c.faint, "right")
    g.appendChild(a)
    g.appendChild(b)
    g.appendChild(c)
    row.nodes.Push({ kind: "line", x: 156, w: 1684, group: g, bg: bg, labels: [a, b, c], rests: [ink, m.c.faint, m.c.faint], act: act })
end sub

sub artistCard(row as object, x as integer, a as object, line as string)
    card = addCard(row, x, 0, 200, 200, 100, { do: "artist", artist: a })
    g = card.group
    art = hmResolveArtwork(m.baseUrl, a.imageUrl)
    if art <> ""
        g.appendChild(uiArt(art, 0, 0, 200, 200, 100, m.theme.bg_raised2).group)
    else
        g.appendChild(uiRound(0, 0, 200, 200, 100, "0x3B4252FF"))
        g.appendChild(uiLabel(ucase(left(a.name, 1)), 0, 0, 200, 200, 36, "bold", "0xFFFFFFB3", "center"))
    end if
    g.appendChild(uiLabel(a.name, -14, 214, 228, 36, 14, "semibold", m.c.ink, "center"))
    if line <> "" then g.appendChild(uiLabel(line, -14, 252, 228, 30, 12, "regular", m.c.faint, "center"))
    g.appendChild(card.ring)
end sub

' ------------------------------------------------------------ a published playlist

sub listHero(cover as string, name as string, eyebrow as string, line as string, line2 as string, about as string)
    row = addRow("", 360, 36, 0)
    g = row.group
    addCover(g, 156, 0, 360, 24, cover, name)
    y = 20
    if eyebrow <> ""
        g.appendChild(uiLabel(eyebrow, 564, 0, 1276, 36, 14, "semibold", m.c.accent, "left"))
        y = 40
    end if
    lines = lesser(2, wrapCount(name, 34, 1120))
    g.appendChild(uiParagraph(name, 564, y, 1276, 32, 38, 2, "extrabold", m.c.ink))
    y = y + 78 * lines + 6
    g.appendChild(uiLabel(line, 564, y, 1276, 38, 16, "medium", m.c.soft, "left"))
    g.appendChild(uiLabel(line2, 564, y + 42, 1276, 34, 14, "regular", m.c.faint, "left"))
    if about <> "" then g.appendChild(uiParagraph(about, 564, y + 90, 1200, 15, 21, 3 - lines + 1, "regular", m.c.soft))
end sub

function theEntry() as object
    if m.whole <> invalid then return m.whole.entry
    return m.top.seed
end function

sub buildEntry()
    e = theEntry()
    by = e.owner
    if by <> "" then by = "by " + by
    facts = [muPlural(e.songs, "song")]
    if m.whole <> invalid and m.whole.have.Count() > 0 then facts.Push("you have " + m.whole.haveCount.toStr() + " of " + m.whole.have.Count().toStr())
    if e.genres.Count() > 0 then facts.Push(hmJoinParts(hmTake(e.genres, 3), ", "))
    listHero(e.cover, e.name, soYours(e), hmJoinParts([by, e.server], " · "), hmJoinParts(facts, " · "), e.about)
    dull = m.busy <> ""
    row = addRow("buttons", 72, 14, 400)
    x = 156
    hint = ""
    if e.playlistId >= 0 or e.followId >= 0
        x = addPill(row, x, 0, "Open", "queue_music", { do: "openlist" }, true)
        if e.followed and e.mirrors then hint = "You have this one. It stays in step with theirs."
        if e.followed and not e.mirrors then hint = "You follow this one. It plays from their server."
    else if not e.fromHere
        label = "Mirror it"
        if not e.mirrors then label = "Follow it"
        if m.busy = "mirror" then label = "One moment…"
        x = addPill(row, x, 0, label, "sync", { do: "mirror" }, true, dull)
        hint = "A mirror changes when theirs does. A copy is yours to change."
        if not e.mirrors then hint = "It plays from their server, and changes when they change it."
    end if
    if m.copied <> invalid and m.copied >= 0
        x = addPill(row, x, 0, "Open your copy", "queue_music", { do: "opencopy" })
    else if e.mirrors and not e.fromHere
        label = "Copy it"
        if m.busy = "copy" then label = "One moment…"
        x = addPill(row, x, 0, label, "content_copy", { do: "copy" }, false, dull)
    end if
    if e.owner <> "" and e.playlistId < 0 then x = addPill(row, x, 0, "More by " + e.owner, "person", { do: "by", name: e.owner })
    if row.nodes.Count() = 0 then m.y = m.y - 86
    line = addRow("", 40, 20, 0)
    line.group.appendChild(uiLabel(hint, 156, 0, 1684, 40, 13.5, "regular", m.c.faint, "left"))
    if m.whole = invalid
        if m.why <> "" then addNote("Its songs can't be shown right now", m.why)
        return
    end if
    n = m.whole.entry.tracks.Count()
    for i = 0 to lesser(n, m.shown) - 1
        t = m.whole.entry.tracks[i]
        here = i < m.whole.have.Count() and m.whole.have[i]
        atEnd = songLength(t.durationMs)
        if here then atEnd = hmJoinParts(["in your library", atEnd], " · ")
        addLine("t" + iplIntStr(i), "", (i + 1).toStr(), t.title, hmJoinParts([t.artist, t.album], " · "), atEnd, true, 0, { do: "find", song: t })
    end for
    if n <= m.shown and e.songs > n
        row = addRow("", 60, 20, 0)
        row.group.appendChild(uiLabel(muPlural(e.songs - n, "song") + " more on their server.", 156, 0, 1684, 60, 14, "regular", m.c.faint, "left"))
    end if
end sub

' everything somebody published. a playlist only says its owner's name, so
' whoever goes by the same one is shown with it
sub buildBy()
    owner = m.top.handle
    row = addRow("", 66, 8, 0)
    row.group.appendChild(uiLabel(owner, 156, 0, 1150, 66, 30, "extrabold", m.c.ink, "left"))
    row = addRow("", 40, 36, 0)
    row.group.appendChild(uiLabel("Playlists they published", 156, 0, 1150, 40, 15, "regular", m.c.faint, "left"))
    lists = soBy(m.cat.entries, owner)
    if lists.Count() = 0
        if m.cat.busy
            addNote("The catalog", "One moment.")
        else if m.cat.note <> ""
            addNote("Nothing to show", m.cat.note)
        else
            addNote("Nothing to show", "Nothing of theirs is in the catalog right now.")
        end if
    end if
    for i = 0 to lists.Count() - 1 step 5
        row = addRow("c" + iplIntStr(i), 416, 28, 0)
        for k = 0 to 4
            if i + k < lists.Count() then entryCard(row, 156 + k * 347, lists[i + k])
        end for
    end for
    ' the playlists come first, also when the people answered before them: the
    ' remote stands on whatever was there first
    if m.look = invalid or m.cat.busy then return
    people = soNamed(m.look.people, owner)
    if people.Count() > 0
        addHeading("People by this name")
        personGrid("l", people)
    end if
end sub

function songLength(ms as longinteger) as string
    if ms <= 0 then return ""
    s = int(ms / 1000)
    return iplIntStr(s \ 60) + ":" + right("0" + iplIntStr(s mod 60), 2)
end function

' ------------------------------------------------------------ one that plays from their server

sub buildTheirs()
    f = m.top.seed
    about = ""
    if m.their <> invalid
        f = m.their.follow
        about = m.their.about
        if f.cover = "" then f.cover = m.top.seed.cover
    end if
    n = f.songs
    if m.their <> invalid then n = m.their.songs.Count()
    listHero(f.cover, f.name, "Plays from their server", f.host, muPlural(n, "song"), about)
    if m.their = invalid
        if m.why <> "" then addNote("It can't be played right now", m.why)
        return
    end if
    row = addRow("buttons", 72, 28, 400)
    x = 156
    if soTheirsAll(m.baseUrl, m.their, f.cover).Count() > 0
        x = addPill(row, x, 0, "Play", "play_arrow", { do: "playall" }, true)
        x = addPill(row, x, 0, "Shuffle", "shuffle", { do: "shuffle" })
    end if
    label = "Stop following"
    if m.sure then label = "Really stop?"
    x = addPill(row, x, 0, label, "", { do: "stop" }, false, m.busy <> "")
    for i = 0 to lesser(n, m.shown) - 1
        s = m.their.songs[i]
        can = s.id <> ""
        words = hmJoinParts([s.artist, s.album], " · ")
        act = { do: "their", at: i }
        if not can
            words = hmJoinParts([s.artist, "Not on their server any more"], " · ")
            act = { do: "none" }
        end if
        addLine("t" + iplIntStr(i), "", (i + 1).toStr(), s.title, words, songLength(s.durationMs), can, 0, act)
    end for
end sub

' ------------------------------------------------------------ focus

sub paint(nd as object, lit as boolean)
    if nd.kind = "card"
        nd.ring.visible = lit
        return
    end if
    bg = "0xFFFFFFFF"
    fg = m.theme.ink
    ' white is no light on a light page
    if m.c.light
        bg = m.c.ink
        fg = m.c.page
    end if
    if nd.kind = "line"
        if lit then uiTint(nd.bg, bg) else uiTint(nd.bg, "0x00000000")
        for i = 0 to nd.labels.Count() - 1
            if lit then nd.labels[i].color = fg else nd.labels[i].color = nd.rests[i]
        end for
        return
    end if
    if lit and not nd.dull
        uiTint(nd.bg, bg)
        nd.label.color = fg
        if nd.icon <> invalid then uiTint(nd.icon, fg)
    else
        fill = nd.fill
        if lit then fill = left(m.c.ink, 8) + "4D"
        uiTint(nd.bg, fill)
        nd.label.color = nd.rest
        if nd.icon <> invalid then uiTint(nd.icon, nd.rest)
    end if
end sub

sub showFocus()
    for i = 0 to m.rows.Count() - 1
        row = m.rows[i]
        for k = 0 to row.nodes.Count() - 1
            paint(row.nodes[k], i = m.focusRowIdx and k = row.focusIdx)
        end for
        if row.nodes.Count() > 0
            nd = row.nodes[row.focusIdx]
            tx = row.inner.translation[0]
            if nd.x + nd.w + tx > 1840 then tx = 1840 - (nd.x + nd.w)
            if nd.x + tx < 156 then tx = 156 - nd.x
            if tx > 0 then tx = 0
            row.inner.translation = [tx, 0]
        end if
    end for
    if m.focusRowIdx >= m.rows.Count() then return
    row = m.rows[m.focusRowIdx]
    if m.focusRowIdx = nextFocusable(-1, 1)
        m.scrollY = 0
    else
        if row.top - row.lead - 40 < m.scrollY then m.scrollY = row.top - row.lead - 40
        if row.top + row.height + 60 > m.scrollY + 1080 then m.scrollY = row.top + row.height + 60 - 1080
    end if
    most = m.y - 1080 + 40
    if most < 0 then most = 0
    if m.scrollY > most then m.scrollY = most
    if m.scrollY < 0 then m.scrollY = 0
    m.rowsGroup.translation = [0, 0 - m.scrollY]
end sub

function nextFocusable(from as integer, way as integer) as integer
    i = from + way
    while i >= 0 and i < m.rows.Count()
        if m.rows[i].nodes.Count() > 0 then return i
        i = i + way
    end while
    return -1
end function

' the next page of the catalog, or more of a long list, before its end is there
sub onNearEnd()
    if m.focusRowIdx < m.rows.Count() - 4 then return
    if m.top.page = "social" and m.tab = "catalog" and m.cat.more and not m.cat.busy
        askCatalog(true)
        return
    end if
    n = 0
    if m.whole <> invalid then n = m.whole.entry.tracks.Count()
    if m.their <> invalid then n = m.their.songs.Count()
    if n > m.shown
        m.shown = m.shown + 40
        buildRows()
    end if
end sub

' ------------------------------------------------------------ pressing

sub go(where as string, more as object)
    req = { destination: where, id: "" }
    for each k in more
        req[k] = more[k]
    end for
    m.top.navigateRequest = req
end sub

sub playThem(items as object, at as integer)
    if items.Count() = 0 then return
    rest = []
    for i = at + 1 to items.Count() - 1
        rest.Push(items[i])
    end for
    m.top.playRequest = muPlayRequest(items[at], rest, "AUTO")
end sub

sub press(nd as object)
    a = nd.act
    if a.do = "none" or (nd.DoesExist("dull") and nd.dull) then return
    if a.do = "tab"
        if m.tab = a.id then return
        m.tab = a.id
        if m.tab = "following" and m.follows = invalid then m.followsWhy = ""
        buildRows()
    else if a.do = "add"
        m.typing = "somebody"
        uiOpenTextDialog("A name, @handle or friend code", "", ["Search", "Cancel"])
    else if a.do = "nopeople"
        m.look = invalid
        buildRows()
    else if a.do = "by"
        go("CatalogBy", { id: a.name })
    else if a.do = "search"
        m.typing = "words"
        uiOpenTextDialog("Search playlists, people and artists", "", ["Search", "Cancel"])
    else if a.do = "nosearch"
        m.cat.words = ""
        askCatalog(false)
        buildRows()
    else if a.do = "genre"
        if lcase(a.name) = lcase(m.cat.genre) then return
        m.cat.genre = a.name
        askCatalog(false)
        buildRows()
    else if a.do = "person"
        go("SocialProfile", { id: a.person.handle, seed: a.person })
    else if a.do = "answer"
        words = "You and " + a.name + " are friends now."
        if a.how <> "accept" then words = "Declined. They aren't told."
        send(words, "answer", "/api/social/friends/respond", { "friendship_id": a.id, "action": a.how })
    else if a.do = "find"
        ' your copy of it when you have one, else what else is by them
        go("SearchQuery", { query: a.song.title + " " + a.song.artist })
    else if a.do = "takeback"
        send("Taken back.", "answer", "/api/social/friends/remove", { "friendship_id": a.id })
    else if a.do = "askfriend"
        send("Asked @" + m.top.handle + ".", "answer", "/api/social/friends/request", { "target_handle": m.top.handle })
    else if a.do = "unfriend"
        if not m.sure
            m.sure = true
            buildRows()
            return
        end if
        send("@" + m.top.handle + " is no longer a friend.", "answer", "/api/social/friends/remove", { "target_handle": m.top.handle })
    else if a.do = "blend"
        send("blend", "blend", "/api/social/blend", { "target_handle": m.top.handle })
    else if a.do = "openblend"
        go("PlaylistDetail", { id: iplIntStr(m.blend.id), seedTitle: m.blend.name })
    else if a.do = "span"
        m.span = a.at
        buildRows()
    else if a.do = "artist"
        if a.artist.id >= 0
            go("ArtistDetail", { id: iplIntStr(a.artist.id), seedTitle: a.artist.name, seedArt: hmResolveArtwork(m.baseUrl, a.artist.imageUrl) })
        else
            go("SearchQuery", { query: a.artist.name })
        end if
    else if a.do = "album"
        if a.album.id >= 0
            go("AlbumDetail", { id: iplIntStr(a.album.id), seedTitle: a.album.title, seedArtist: a.album.artist, seedArt: a.art })
        else
            go("SearchQuery", { query: a.album.title })
        end if
    else if a.do = "song"
        if a.id = "now"
            playThem([songPlay(soWho().on.song)], 0)
            return
        end if
        ' the ones before it aren't played, the rest follow it
        items = []
        songs = m.prof.spans[m.span].songs
        for i = a.at to songs.Count() - 1
            one = songPlay(songs[i])
            if one <> invalid then items.Push(one)
        end for
        playThem(items, 0)
    else if a.do = "entry"
        go("CatalogPlaylist", { id: a.entry.key, seed: a.entry })
    else if a.do = "follow"
        f = a.follow
        if not f.mirrors
            go("FollowedPlaylist", { id: iplIntStr(f.id), seed: f })
        else if f.playlistId >= 0
            go("PlaylistDetail", { id: iplIntStr(f.playlistId), seedTitle: f.name, seedArt: hmResolveArtwork(m.baseUrl, f.cover) })
        else
            say("Its songs haven't come over yet.")
        end if
    else if a.do = "openlist"
        e = theEntry()
        if e.playlistId >= 0
            go("PlaylistDetail", { id: iplIntStr(e.playlistId), seedTitle: e.name, seedArt: hmResolveArtwork(m.baseUrl, e.cover) })
        else
            go("FollowedPlaylist", { id: iplIntStr(e.followId), seed: { id: e.followId, name: e.name, mirrors: false, host: e.server, playlistId: -1, songs: e.songs, cover: e.cover, problem: "" } })
        end if
    else if a.do = "opencopy"
        go("PlaylistDetail", { id: iplIntStr(m.copied), seedTitle: theEntry().name })
    else if a.do = "mirror" or a.do = "copy"
        if m.busy <> "" then return
        m.busy = a.do
        path = "/api/playlist-follows"
        if a.do = "copy" then path = path + "/copy"
        ask(a.do, "post", path, soLinkBody(theEntry().link))
        buildRows()
    else if a.do = "playall" or a.do = "shuffle" or a.do = "their"
        items = soTheirsAll(m.baseUrl, m.their, m.top.seed.cover)
        at = 0
        if a.do = "shuffle"
            items = muShuffle(items, nowS())
        else if a.do = "their"
            want = "theirs:" + iplIntStr(m.their.follow.id) + ":" + m.their.songs[a.at].id
            for i = 0 to items.Count() - 1
                if items[i].itemId = want then at = i
            end for
        end if
        playThem(items, at)
    else if a.do = "stop"
        if not m.sure
            m.sure = true
            buildRows()
            return
        end if
        if m.busy <> "" then return
        m.busy = "stop"
        ask("stop", "delete", "/api/playlist-follows/" + iplIntStr(m.top.seed.id), "")
        buildRows()
    end if
end sub

sub onTextDialogClosed()
    if m.textDialog = invalid then return
    typed = hmTrim(m.textDialog.text)
    what = m.typing
    if uiFinishTextDialog() <> 0 or typed = "" then return
    if what = "words"
        m.cat.words = typed
        askCatalog(false)
        buildRows()
        return
    end if
    code = soCode(typed)
    if code = ""
        if len(soName(typed)) < 2
            say("Two letters at least.")
            return
        end if
        lookFor(soName(typed))
        buildRows()
        return
    end if
    send("Asked. They're your friend once they say yes.", "answer", "/api/social/friends/request", { "target_code": code })
end sub

' ------------------------------------------------------------ keys

function onKeyEvent(key as string, press1 as boolean) as boolean
    rkPageKey(key, press1)
    if not press1 then return true
    if key = "back"
        ' "really?" is taken back first, then a search
        if m.sure
            m.sure = false
            buildRows()
            return true
        end if
        return false
    end if
    if m.rows.Count() = 0 or m.focusRowIdx >= m.rows.Count() then return key <> "left" and key <> "up"
    row = m.rows[m.focusRowIdx]
    if row.nodes.Count() = 0
        if key = "left" or key = "up" then return false
        return true
    end if
    if key = "right"
        if row.focusIdx < row.nodes.Count() - 1
            row.focusIdx = row.focusIdx + 1
            showFocus()
        end if
        return true
    else if key = "left"
        if row.focusIdx = 0 then return false
        row.focusIdx = row.focusIdx - 1
        showFocus()
        return true
    else if key = "down" or key = "up"
        way = 1
        if key = "up" then way = -1
        nxt = nextFocusable(m.focusRowIdx, way)
        if nxt < 0 then return key = "down"
        ' to what stands under it, not to where that row was left
        at = row.nodes[row.focusIdx]
        middle = at.x + at.w / 2 + row.inner.translation[0]
        there = m.rows[nxt]
        if there.nodes.Count() > 1 and there.nodes[0].kind = "card" and at.kind = "card"
            best = 99999
            for i = 0 to there.nodes.Count() - 1
                off = abs(there.nodes[i].x + there.nodes[i].w / 2 + there.inner.translation[0] - middle)
                if off < best
                    best = off
                    there.focusIdx = i
                end if
            end for
        end if
        m.focusRowIdx = nxt
        showFocus()
        if way = 1 then onNearEnd()
        return true
    else if key = "OK"
        press(row.nodes[row.focusIdx])
        return true
    end if
    return true
end function
