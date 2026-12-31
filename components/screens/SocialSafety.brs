' SocialSafety: what stands between somebody and the rest of the world. the few
' rules before the first thing that's shared, and the way out of a person, a
' message or a playlist. part of SocialScreen: these pages stand in front of
' the one that's open, m.over says which.
'
' GET /api/social/rules, POST .../rules/accept, .../friends/block,
' .../profile/delete, .../report, .../messages/report, /api/playlist-catalog/report.

sub overOpen(over as object)
    over.back = ""
    over.backIdx = 0
    if m.over <> invalid
        over.back = m.over.back
        over.backIdx = m.over.backIdx
    else if m.focusRowIdx < m.rows.Count()
        over.back = m.rows[m.focusRowIdx].id
        over.backIdx = m.rows[m.focusRowIdx].focusIdx
    end if
    m.over = over
    m.sure = false
    buildRows()
end sub

sub overClose()
    m.goTo = m.over.back
    m.goIdx = m.over.backIdx
    m.over = invalid
    m.sure = false
    buildRows()
end sub

' Back, one step at a time
sub overBack()
    if m.over.kind = "rules"
        rulesDone(false)
    else if m.over.kind = "gone" and m.over.busy
        ' it can't be called back, and the answer needs this page
        say("One moment. Your page is being deleted.")
    else if m.over.kind = "report" and m.over.about = "messages" and m.over.at = "what"
        m.over.at = "which"
        buildRows()
    else if m.over.kind = "report" and m.over.from <> invalid
        m.over = m.over.from
        buildRows()
    else
        overClose()
    end if
end sub

sub buildOver()
    m.inset = 0
    m.headGroup.visible = false
    m.y = 96
    if m.over.kind = "rules"
        buildRules()
    else if m.over.kind = "person"
        buildChoices()
    else if m.over.kind = "gone"
        buildGone()
    else if m.over.at = "which"
        buildWhich()
    else
        buildWhatsWrong()
    end if
end sub

' a title, and a few lines under it
sub addTitle(text as string)
    row = addRow("", 60, 20, 0)
    row.group.appendChild(uiLabel(text, 156, 0, 1684, 60, 28, "extrabold", m.c.ink, "left"))
end sub

sub addWords(text as string, colour as string, gap as integer)
    if text = "" then return
    lines = wrapCount(text, 16, 1380)
    row = addRow("", lines * 44, gap, 0)
    row.group.appendChild(uiParagraph(text, 156, 0, 1420, 16, 22, lines + 1, "regular", colour))
end sub

' ------------------------------------------------------------ the rules

' the server wants a yes to them before this goes out: it waits until then
sub rulesWanted(what as object)
    m.waiting.Push(what)
    if m.over <> invalid and m.over.kind = "rules" then return
    overOpen({ kind: "rules", rules: invalid, why: "", busy: false })
    ask("rules", "get", "/api/social/rules", "")
end sub

' a yes sends what waited, a no takes it back
sub rulesDone(yes as boolean)
    waiting = m.waiting
    m.waiting = []
    overClose()
    for each one in waiting
        if yes
            ask(one.tag, one.operation, one.path, one.body)
        else if left(one.tag, 4) = "sent"
            onSent(mid(one.tag, 5), false, soNotNow(), invalid)
        else
            onDone(one.tag, false, soNotNow(), invalid)
        end if
    end for
end sub

sub buildRules()
    r = m.over.rules
    if r = invalid
        addTitle("Before you share")
        if m.over.why <> "" then addWords(m.over.why, m.c.soft, 32) else addWords("One moment.", m.c.soft, 32)
    else
        addTitle(r.title)
        addWords(r.intro, m.c.soft, 28)
        for each one in r.rules
            row = addRow("", 48, 14, 0)
            row.group.appendChild(uiIcon("check", 160, 6, 36, m.c.accent))
            row.group.appendChild(uiLabel(one, 220, 0, 1600, 48, 17, "semibold", m.c.ink, "left"))
        end for
        m.y = m.y + 14
        addWords(r.outro, m.c.soft, 12)
        if r.terms <> "" then addWords("The full terms: " + r.terms, m.c.faint, 36)
    end if
    row = addRow("ovrules", 72, 32, 0)
    x = 156
    if r <> invalid then x = addPill(row, x, 0, "I agree", "check", { do: "agree" }, true, m.over.busy)
    addPill(row, x, 0, "Not now", "", { do: "overback" })
end sub

' ------------------------------------------------------------ deleting your page

' says what goes and what stays. nothing is gone before the second press
sub buildGone()
    o = m.over
    if o.older
        addTitle("Your server is older")
        addWords("It can't do this from a TV yet. In a browser it works: open SoulSync's player, then Social, then Your profile. Delete your profile is at the bottom.", m.c.soft, 28)
        addWords("The steps are on ssync.net/delete too.", m.c.soft, 40)
        row = addRow("ovgone", 72, 32, 0)
        addPill(row, 156, 0, "Close", "", { do: "overback" }, true)
        return
    end if
    addTitle("Delete your page?")
    for each words in soGoneWords(o.handle)
        addWords(words, m.c.soft, 28)
    end for
    if o.why <> "" then addWords(o.why, m.c.ink, 28)
    m.y = m.y + 12
    row = addRow("ovgone", 72, 32, 0)
    ' first, so it's what the remote stands on
    x = addPill(row, 156, 0, "Keep it", "", { do: "overback" }, true, o.busy)
    label = "Delete my page"
    if o.busy then label = "Deleting…"
    addPill(row, x, 0, label, "", { do: "gone" }, false, o.busy)
end sub

' the pages under this one are about somebody who isn't there any more: Social
' starts over, and says so
sub onGone(good as boolean, code as integer, why as string)
    if good
        turnOn()
        m.global.socialSaid = "Your page is gone."
        go("Social", {})
        return
    end if
    o = m.over
    if o = invalid or o.kind <> "gone" then return
    o.busy = false
    ' a server up to 3.8.0 only lets a browser do it
    if code = 403 then o.older = true else o.why = why
    m.goTo = "ovgone"
    buildRows()
end sub

' ------------------------------------------------------------ report or block

' whether a profile of yours is there to block with, and what they are to you
function mayBlock(handle as string) as boolean
    return m.ov <> invalid and m.ov.mine and soTie(m.ov, handle) <> "house"
end function

sub buildChoices()
    who = m.over.handle
    addTitle("@" + who)
    addWords("A report goes to the people who run MetaSync. Whoever it's about isn't told.", m.c.soft, 28)
    dull = m.busy <> ""
    row = addRow("ovperson", 72, 36, 0)
    label = "Report @" + who
    if m.over.said.Count() > 0 then label = "Report messages"
    x = addPill(row, 156, 0, label, "flag", { do: "report" }, true)
    if mayBlock(who)
        if soTie(m.ov, who) = "blocked"
            x = addPill(row, x, 0, "Unblock @" + who, "", { do: "unblock", id: soBlockId(m.ov, who), name: "@" + who }, false, dull)
        else
            label = "Block @" + who
            if m.sure then label = "Really block @" + who + "?"
            x = addPill(row, x, 0, label, "", { do: "block" }, false, dull)
        end if
    end if
    addPill(row, x, 0, "Back", "arrow_back", { do: "overback" })
    if mayBlock(who) then addWords("Somebody you block can't see your page, ask to be friends or write to you. Nobody tells them. If you're friends, that ends too.", m.c.faint, 0)
end sub

' a line that can be ticked. grey holds on the dark page and on the remote's white
sub addPick(id as string, on as boolean, title as string, words as string, act as object)
    row = addRow(id, 96, 6, 0)
    g = uiGroup(156, 0)
    row.inner.appendChild(g)
    bg = uiRound(0, 0, 1684, 96, 20, "0x00000000")
    g.appendChild(bg)
    if on
        g.appendChild(uiRound(24, 26, 44, 44, 22, m.c.accent))
        g.appendChild(uiIcon("check", 30, 32, 32, m.c.onAccent))
    else
        g.appendChild(uiRing(24, 26, 44, 44, 22, 3, "0x8A8F9CFF"))
    end if
    a = uiLabel(title, 100, 14, 1540, 38, 16, "semibold", m.c.ink, "left")
    b = uiLabel(words, 100, 52, 1540, 30, 12.5, "regular", m.c.faint, "left")
    g.appendChild(a)
    g.appendChild(b)
    row.nodes.Push({ kind: "line", x: 156, w: 1684, group: g, bg: bg, labels: [a, b], rests: [m.c.ink, m.c.faint], act: act })
end sub

' nobody can read a message but the two who wrote. the ones that go along are
' picked here, the newest on top
sub buildWhich()
    o = m.over
    most = 10
    if o.rules <> invalid then most = o.rules.messagesMost
    addTitle("Which messages?")
    addWords("The people who run MetaSync see the ones you tick here and none of the others.", m.c.soft, 28)
    row = addRow("ovnext", 72, 28, 0)
    x = addPill(row, 156, 0, "Next", "", { do: "what" }, o.picked.Count() > 0, o.picked.Count() = 0)
    row.group.appendChild(uiLabel(o.picked.Count().toStr() + " of up to " + most.toStr(), x + 8, 0, 600, 72, 14, "medium", m.c.faint, "left"))
    for i = 0 to lesser(o.said.Count(), o.shown) - 1
        msg = o.said[i]
        who = "@" + o.handle
        if msg.mine then who = "You"
        on = false
        for each id in o.picked
            if id = msg.id then on = true
        end for
        addPick("pk" + msg.id, on, soOneLine(soPlain(msg.text)), who + " · " + soAgo(msg.at, nowS(), clock24()), { do: "tick", id: msg.id, most: most })
    end for
    if o.said.Count() > o.shown
        row = addRow("ovolder", 72, 28, 0)
        addPill(row, 156, 12, "Earlier messages", "", { do: "earlier" })
    end if
end sub

sub buildWhatsWrong()
    o = m.over
    if o.about = "playlist"
        addTitle("Report this playlist")
        addWords(o.name, m.c.ink, 8)
    else if o.about = "messages"
        addTitle("Report " + muPlural(o.picked.Count(), "message"))
    else
        addTitle("Report @" + o.handle)
    end if
    addWords("It goes to the people who run MetaSync. Whoever it's about isn't told.", m.c.soft, 28)
    if o.rules = invalid
        if o.why <> "" then addWords(o.why, m.c.soft, 28) else addWords("One moment.", m.c.soft, 28)
        ' not the name of the row that sends: the remote goes to the reasons once they're here
        row = addRow("ovwait", 72, 28, 0)
        addPill(row, 156, 0, "Back", "arrow_back", { do: "overback" })
        return
    end if
    addHeading("What's wrong?")
    n = 0
    row = addRow("ovr0", 72, 18, 0)
    x = 156
    for each one in o.rules.reasons
        on = one.id = o.reason
        icon = ""
        if on then icon = "check"
        wide = uiTextWidth(one.words, 14, "semibold") + 120
        if x + wide > 1840
            n = n + 1
            row = addRow("ovr" + iplIntStr(n), 72, 18, 0)
            x = 156
        end if
        x = addPill(row, x, 0, one.words, icon, { do: "reason", id: one.id }, on)
    end for
    m.y = m.y + 26
    row = addRow("ovnote", 72, 28, 0)
    label = "Anything to add?"
    if o.note <> "" then label = "Change what you added"
    x = addPill(row, 156, 0, label, "chat", { do: "note" })
    if o.about <> "playlist" and mayBlock(o.handle) and soTie(m.ov, o.handle) <> "blocked"
        icon = ""
        if o.block then icon = "check"
        addPill(row, x, 0, "Block @" + o.handle + " too", icon, { do: "blocktoo" }, o.block)
    end if
    if o.note <> "" then addWords(soOneLine(soPlain(o.note)), m.c.soft, 28)
    row = addRow("ovsend", 72, 28, 0)
    label = "Send report"
    if o.busy then label = "One moment…"
    x = addPill(row, 156, 0, label, "send", { do: "sendreport" }, true, o.busy or o.reason = "")
    addPill(row, x, 0, "Cancel", "", { do: "overclose" })
end sub

sub reportOpen(about as string, id as string, name as string, said as object)
    from = m.over
    at = "what"
    if about = "messages"
        at = "which"
        ' "Next" does nothing until one is ticked
        m.goTo = "pk" + said[0].id
    end if
    handle = m.top.handle
    if from <> invalid then handle = from.handle
    overOpen({ kind: "report", from: from, about: about, handle: handle, id: id, name: name, said: said, at: at, shown: 12, picked: [], reason: "", note: "", block: false, rules: invalid, why: "", busy: false })
    ask("rules", "get", "/api/social/rules", "")
end sub

' true: it was one of ours
function pressSafety(a as object) as boolean
    o = m.over
    if a.do = "more"
        said = []
        if m.top.page = "talk" and m.talk <> invalid then said = soReportable(m.talk.messages)
        overOpen({ kind: "person", handle: m.top.handle, said: said })
        ' a conversation never asked who's blocked
        if m.ov = invalid then ask("overview", "get", "/api/social/overview", "")
        return true
    else if a.do = "reportlist"
        reportOpen("playlist", theEntry().catalogId, theEntry().name, [])
        return true
    else if a.do = "gone?"
        overOpen({ kind: "gone", handle: m.before.handle, why: "", busy: false, older: false })
        return true
    end if
    if o = invalid then return false
    if a.do = "agree"
        o.busy = true
        ask("agree", "post", "/api/social/rules/accept", FormatJson({ "version": o.rules.version }))
    else if a.do = "gone"
        o.busy = true
        o.why = ""
        ask("gone", "post", "/api/social/profile/delete", "{}")
    else if a.do = "overback"
        overBack()
        return true
    else if a.do = "overclose"
        overClose()
        return true
    else if a.do = "report"
        about = "person"
        if o.said.Count() > 0 then about = "messages"
        reportOpen(about, "", "", o.said)
        return true
    else if a.do = "block"
        if not m.sure
            m.sure = true
        else
            blockThem(o.handle)
            return true
        end if
    else if a.do = "tick"
        o.picked = soTicked(o.picked, a.id, a.most)
    else if a.do = "earlier"
        o.shown = o.shown + 12
    else if a.do = "what"
        o.at = "what"
    else if a.do = "reason"
        o.reason = a.id
    else if a.do = "blocktoo"
        o.block = not o.block
    else if a.do = "note"
        m.typing = "note"
        uiOpenTextDialog("Anything to add?", o.note, ["Done", "Cancel"], o.rules.noteMost)
        return true
    else if a.do = "sendreport"
        o.busy = true
        what = soReport(o)
        ask("reported", "post", what.path, what.body)
    else
        return false
    end if
    buildRows()
    return true
end function

sub blockThem(handle as string)
    send("@" + handle + " is blocked. You can undo it under Friends.", "answer", "/api/social/friends/block", { "target_handle": handle })
end sub

' true: the answer was for one of these pages
function onSafety(tag as string, good as boolean, code as integer, why as string, data as dynamic) as boolean
    if tag = "gone"
        onGone(good, code, why)
        return true
    end if
    if tag <> "rules" and tag <> "agree" and tag <> "reported" then return false
    o = m.over
    if o = invalid then return true
    if tag = "rules"
        if good then o.rules = soRules(data)
        if o.rules = invalid
            o.why = why
            ' a server from before there were reports
            if code = 404 then o.why = "This needs a newer SoulSync on your server."
        end if
        buildRows()
        return true
    end if
    o.busy = false
    if not good
        say(why)
        ' the rules changed while they were open: the new ones, then the button again
        if tag = "agree" and code = 409 then ask("rules", "get", "/api/social/rules", "")
        buildRows()
    else if tag = "agree"
        rulesDone(true)
    else
        overClose()
        say("Thanks. The people who run MetaSync will look at it.")
        if o.block then blockThem(o.handle)
    end if
    return true
end function
