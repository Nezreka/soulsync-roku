' PartyRoomScreen — the watch party room.
' TRANSLATION (method rule, Dec 10, 2026): a translation
' of TvPartyRoom.kt (TvPartyRoomScreen, partyPlayable,
' RoomActions, RoomButtons, RoomSecondRow, RoomSide) and
' WatchPartyText.kt's room rules at Android main dece11d
' (0.8.4); the rules live as the wp* functions in
' source/player/partylogic.brs. Study:
' docs/pages/watch-party.md.
'
' Endpoints: GET /api/player/parties/{id} (polled every
' 2s), POST /api/player/parties/{id}/join, /leave, /state,
' /chat, DELETE /api/player/parties/{id}.
'
' Hosting note: Android renders the room as an overlay
' over Watching Now; the port pushes it in the shell
' stack. The side panel (who's here + chat) is drawn with
' the heading row and scrolls with the rows; Android's
' panel is fixed while its column scrolls.
'
' DIVERGENCE (lobby music): Android plays the lobby
' track under the room through the shared coordinator.
' The port's player is a pushed screen, not a background
' coordinator, so the room shows the lobby-music line
' and the mute / shuffle controls but plays no audio
' under the room.
' DIVERGENCE (bubbles): Android floats animated emoji
' bubbles up the room's sides for ~3s. The port shows
' the latest reaction as a transient overlay label
' (bubbleGroup) for the same span.
' DIVERGENCE (leave detach): Android's leave also calls
' coordinator.detachWatchParty(); the port's player
' holds no persistent party attachment beyond the play
' hand-off, so there is nothing extra to detach.

sub init()
    m.canvasRect = m.top.findNode("canvasRect")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.bubbleGroup = m.top.findNode("bubbleGroup")
    m.bubbleLabel = m.top.findNode("bubbleLabel")
    m.bubbleName = m.top.findNode("bubbleName")
    m.confirmGroup = m.top.findNode("confirmGroup")
    m.confirmTitle = m.top.findNode("confirmTitle")
    m.confirmBody = m.top.findNode("confirmBody")
    m.confirmOkBtn = m.top.findNode("confirmOkBtn")
    m.confirmOkBg = m.top.findNode("confirmOkBg")
    m.confirmOkLabel = m.top.findNode("confirmOkLabel")
    m.confirmCancelBtn = m.top.findNode("confirmCancelBtn")
    m.confirmCancelBg = m.top.findNode("confirmCancelBg")
    m.kbGroup = m.top.findNode("kbGroup")
    m.kb = m.top.findNode("kb")
    m.kbDoneBtn = m.top.findNode("kbDoneBtn")
    m.kbCancelBtn = m.top.findNode("kbCancelBtn")
    m.theme = thDefaultTheme()
    m.pollTimer = CreateObject("roSGNode", "Timer")
    m.pollTimer.duration = 2
    m.pollTimer.repeat = true
    m.pollTimer.observeField("fire", "onPollTimer")
    m.top.appendChild(m.pollTimer)
    m.noteTimer = CreateObject("roSGNode", "Timer")
    m.noteTimer.duration = 3.5
    m.noteTimer.repeat = false
    m.noteTimer.observeField("fire", "onNoteTimer")
    m.top.appendChild(m.noteTimer)
    m.bubbleTimer = CreateObject("roSGNode", "Timer")
    m.bubbleTimer.duration = 3.5
    m.bubbleTimer.repeat = false
    m.bubbleTimer.observeField("fire", "onBubbleTimer")
    m.top.appendChild(m.bubbleTimer)
    resetRoomState()
end sub

sub onThemeData()
    td = m.top.themeData
    if td <> invalid and rkType(td) = "roAssociativeArray" and td.Count() > 0
        m.theme = td
        if m.canvasRect <> invalid then m.canvasRect.color = m.theme.bg
        ' The rows read the theme too (accent labels, ready
        ' colors, pills), and the theme is NOT part of the
        ' poll signature — before the signature skip, the
        ' next poll's unconditional rebuild repainted them;
        ' now a late theme must repaint explicitly, or a
        ' quiet room keeps the default theme's colors.
        if m.lastBuildSig <> "" then buildRows()
    end if
end sub

sub resetRoomState()
    m.started = false
    m.revoked = false
    m.baseUrl = ""
    m.lastHttpCode = 0
    m.lastResponseBody = ""
    m.party = invalid
    m.gone = false
    m.busy = false
    m.note = ""
    m.confirmMode = ""
    m.confirmFocus = 0
    m.kbOpen = false
    m.limiter = { times: [], coolUntil: 0& }
    m.seen = {}
    m.seenReady = false
    m.prevStatus = ""
    m.curPrimary = ""
    m.prevPrimary = ""
    m.partySeq = 0
    m.partySeqSeen = 0
    m.lobbyMuted = false
    m.ownPressAtMs = 0&
    m.firstBuildDone = false
    m.joinedOnce = false
    m.lastBuildSig = ""
    m.rows = []
    m.focusRowIdx = 0
    m.rowsScrollY = 0
    m.rowsBaseY = 64
    m.rowsTotalH = 0
    m.attempt = 0
end sub

function nowMs() as longinteger
    dt = CreateObject("roDateTime")
    return dt.asSeconds() * 1000& + dt.getMilliseconds()
end function

function nowSec() as double
    dt = CreateObject("roDateTime")
    return dt.asSeconds() * 1.0
end function

' ------------------------------------------------------------ load + poll

sub startRoom()
    m.attempt = m.attempt + 1
    keepAttempt = m.attempt
    resetRoomState()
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
    m.started = true
    m.loadingGroup.visible = true
    fireApi("party", "get", wpPartyPath(m.top.partyId), "")
    m.pollTimer.control = "start"
end sub

sub onPollTimer()
    if not m.started or m.gone then return
    if m.kbOpen or m.confirmMode <> "" then return
    fireApi("party", "get", wpPartyPath(m.top.partyId), "")
end sub

sub fireApi(tag as string, operation as string, path as string, body as string)
    task = CreateObject("roSGNode", "ApiTask")
    if task = invalid
        onApiResult(tag, "unreachable", invalid)
        return
    end if
    m.top.appendChild(task)
    task.observeField("outcome", "onApiOutcomeField")
    taskTag = tag
    if tag = "party"
        ' the poll sequence rides the tag: Android polls
        ' sequentially, so each party fetch is numbered
        ' and a late older answer is dropped in
        ' onApiOutcomeField instead of rewinding the
        ' room (wpAcceptPoll)
        m.partySeq = m.partySeq + 1
        taskTag = "party#" + iplIntStr(m.partySeq)
    end if
    task.tag = taskTag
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
    if left(tag, 6) = "party#"
        seq = val(mid(tag, 7))
        if not wpAcceptPoll(m.partySeqSeen, seq) then return
        m.partySeqSeen = seq
        tag = "party"
    end if
    onApiResult(tag, outcome, data)
end sub

sub onApiResult(tag as string, outcome as string, data as dynamic)
    if tag = "party"
        if outcome = "success"
            parsed = wpParsePartyEnvelope(data)
            if parsed <> invalid
                absorb(parsed)
                maybeJoin()
            else if m.party = invalid
                goGone()
            end if
        else
            ' a fetch error with no party yet is the
            ' "gone" state; a revocation reads the same
            ' way here (TvPartyRoom.refresh) — neither
            ' unpairs from the room
            if m.party = invalid then goGone()
        end if
        return
    end if
    ' leave / end close the room whatever the server
    ' answered (the act is done either way on Android)
    if tag = "leave"
        m.top.closeRequest = "leave"
        return
    end if
    if tag = "end"
        m.top.forgetStartPoint = m.top.partyId
        m.top.closeRequest = "end"
        return
    end if
    if outcome = "unauthorized"
        if not m.revoked
            m.revoked = true
            m.top.deviceRevoked = true
        end if
        m.busy = false
        return
    end if
    if tag = "join0"
        ' opening the room joins it; the refresh runs
        ' whatever the join answered
        fireApi("party", "get", wpPartyPath(m.top.partyId), "")
        return
    end if
    if tag = "join"
        m.busy = false
        fireApi("party", "get", wpPartyPath(m.top.partyId), "")
        return
    end if
    if tag = "start"
        m.busy = false
        if outcome = "success"
            parsed = wpParsePartyEnvelope(data)
            if parsed <> invalid
                m.top.forgetStartPoint = parsed.id
                launch(parsed)
                return
            end if
        end if
        say(serverErrorText("Couldn't start the party."))
        return
    end if
    if tag = "resume"
        m.busy = false
        if outcome = "success"
            parsed = wpParsePartyEnvelope(data)
            if parsed <> invalid
                launch(parsed)
                return
            end if
        end if
        say(serverErrorText("Couldn't resume."))
        return
    end if
    if tag = "pause"
        m.busy = false
        if outcome = "success"
            parsed = wpParsePartyEnvelope(data)
            if parsed <> invalid
                if m.pauseWasResume
                    launch(parsed)
                else
                    absorb(parsed)
                end if
                return
            end if
        end if
        say(serverErrorText("That didn't work."))
        return
    end if
    if tag = "break"
        m.busy = false
        if outcome = "success"
            parsed = wpParsePartyEnvelope(data)
            if parsed <> invalid then absorb(parsed)
            fireApi("breakchat", "post", wpPartyPath(m.top.partyId) + "/chat", wpChatBody("reaction", "🚽💨"))
        else
            say(serverErrorText("Couldn't take a break."))
        end if
        return
    end if
    if tag = "breakchat" or tag = "react"
        if outcome = "success"
            msg = wpParseMessageEnvelope(data)
            ' a panel reaction already bubbled locally, so
            ' its echo is marked seen; the break call is
            ' NOT marked — Android lets it bubble back
            ' through the room with your name on it
            if msg <> invalid and tag = "react" then m.seen[iplIntStr(msg.id)] = true
        end if
        if tag = "react" then m.busy = false
        return
    end if
    if tag = "chat"
        m.busy = false
        if outcome = "success"
            msg = wpParseMessageEnvelope(data)
            if msg <> invalid then m.seen[iplIntStr(msg.id)] = true
            fireApi("party", "get", wpPartyPath(m.top.partyId), "")
        end if
        return
    end if
    if tag = "shuffle"
        m.busy = false
        fireApi("party", "get", wpPartyPath(m.top.partyId), "")
        return
    end if
end sub

function serverErrorText(fallback as string) as string
    msg = seHttpErrorText(m.lastHttpCode, m.lastResponseBody)
    if msg = "" then return fallback
    return msg
end function

sub goGone()
    m.gone = true
    m.loadingGroup.visible = false
    m.pollTimer.control = "stop"
    buildRows()
end sub

sub maybeJoin()
    p = m.party
    if p = invalid or m.joinedOnce then return
    if p.isMember or p.status = "ended" then return
    m.joinedOnce = true
    fireApi("join0", "post", wpPartyPath(p.id) + "/join", wpJoinBody(false, false, p.status = "scheduled"))
end sub

sub absorb(p as object)
    ' bubbles first (the seen rules), then the forget
    ' rule, then the lobby -> playing launch watch
    for each msg in p.messages
        key = iplIntStr(msg.id)
        already = m.seen.DoesExist(key)
        if wpBubbleFor(msg, m.seenReady, already)
            showBubble(msg.body, msg.profile.name)
        end if
        m.seen[key] = true
    end for
    m.seenReady = true
    if not wpIsLobby(p.status)
        m.top.forgetStartPoint = p.id
    end if
    oldStatus = m.prevStatus
    m.party = p
    m.prevStatus = p.status
    m.loadingGroup.visible = false
    ' The poll lands every 2s, but the rows only change
    ' when the room does: rebuild when the build signature
    ' moved, skip the teardown/rebuild when it did not
    ' (buildRows records the signature of what it drew).
    if currentBuildSignature() <> m.lastBuildSig then buildRows()
    if oldStatus <> "" and wpIsLobby(oldStatus) and p.status = "playing" and not m.busy
        launch(p)
    end if
end sub

sub launch(p as object)
    m.pollTimer.control = "stop"
    m.top.launchRequest = wpPartyPlayable(p, m.baseUrl)
end sub

sub say(msg as string)
    m.note = msg
    buildRows()
    m.noteTimer.control = "stop"
    m.noteTimer.control = "start"
end sub

sub onNoteTimer()
    if m.note <> ""
        m.note = ""
        buildRows()
    end if
end sub

sub showBubble(body as string, name as string)
    ' DIVERGENCE (bubbles): the transient overlay label
    ' stands in for Android's floating bubble
    m.bubbleLabel.text = hmTrim(body)
    m.bubbleName.text = name
    m.bubbleGroup.visible = true
    m.bubbleTimer.control = "stop"
    m.bubbleTimer.control = "start"
end sub

sub onBubbleTimer()
    m.bubbleGroup.visible = false
end sub

' ------------------------------------------------------------ rows

sub buildRows()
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
    if m.gone
        g = CreateObject("roSGNode", "Group")
        g.translation = [0, 300]
        m.rowsGroup.appendChild(g)
        lab = prLabel("This party has ended", 117, 0, 1386, 52, "font:LargeBoldSystemFont", "0xFFFFFFFF")
        lab.horizAlign = "center"
        g.appendChild(lab)
        m.rows.Push({ id: "gone", kind: "none", height: 56, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: 300, cellW: 0 })
        nodes = []
        cg = CreateObject("roSGNode", "Group")
        cg.translation = [0, 380]
        m.rowsGroup.appendChild(cg)
        inner = CreateObject("roSGNode", "Group")
        cg.appendChild(inner)
        pill = prPill(700, 0, "Close")
        inner.appendChild(pill.group)
        pill.def = { id: "close" }
        pill.primary = true
        nodes.Push(pill)
        m.rows.Push({ id: "goneactions", kind: "pills", height: 44, group: cg, inner: inner, nodes: nodes, items: [], focusIdx: 0, top: 380, cellW: 0 })
        m.rowsTotalH = 424
    else if m.party <> invalid
        buildRoomRows()
    end if
    if not m.firstBuildDone and m.rows.Count() > 0
        ' focus lands on the primary button when the
        ' room opens (refocusMain's first landing)
        m.firstBuildDone = true
        m.focusRowIdx = firstFocusableRow()
        for ri = 0 to m.rows.Count() - 1
            if m.rows[ri].id = "primary" then m.focusRowIdx = ri
        end for
        m.prevPrimary = m.curPrimary
    else
        ' refocusMain: when the primary action changed
        ' under the room, focus moves to the main button
        ' only on the Android rule — it was on the main
        ' button (the primary row's first pill), or this
        ' device just pressed something. Otherwise the
        ' restore below keeps focus where it was.
        wantMain = false
        if m.curPrimary <> "" and m.curPrimary <> m.prevPrimary
            wantMain = wpRefocusMain(false, keepId = "primary" and keepIdx = 0, nowMs() - m.ownPressAtMs)
        end if
        if m.curPrimary <> "" then m.prevPrimary = m.curPrimary
        m.focusRowIdx = 0
        restored = false
        if wantMain
            for ri = 0 to m.rows.Count() - 1
                if m.rows[ri].id = "primary" and m.rows[ri].nodes.Count() > 0
                    m.focusRowIdx = ri
                    restored = true
                end if
            end for
        end if
        if not restored
            for ri = 0 to m.rows.Count() - 1
                if m.rows[ri].id = keepId and m.rows[ri].nodes.Count() > 0
                    m.focusRowIdx = ri
                    if keepIdx < m.rows[ri].nodes.Count() then m.rows[ri].focusIdx = keepIdx
                    restored = true
                end if
            end for
        end if
        if not restored then m.focusRowIdx = firstFocusableRow()
    end if
    applyRowFocus()
    ' Record what this build drew, so absorb() can skip
    ' the rebuild when the next poll changes nothing.
    m.lastBuildSig = currentBuildSignature()
end sub

' ------------------------------------------------ build signature

' The signature of everything buildRows() can draw, so
' the 2s poll only pays the teardown/rebuild when the
' room actually changed. Two parts: the parsed envelope
' (partyEnvelopeSignature) and the local state the rows
' also read — the note line, the lobby mute, the
' reaction limiter's cooling flag, the gone branch.
' buildRows() itself stores the signature of what it
' drew in m.lastBuildSig (every caller — say(), the
' note timer, the action handlers — rebuilds directly
' and so refreshes it); absorb() compares and skips.
function currentBuildSignature() as string
    parts = []
    if m.gone
        parts.Push("gone")
    else if m.party = invalid
        parts.Push("noparty")
    else
        parts.Push(partyEnvelopeSignature(m.party))
    end if
    parts.Push("note=" + m.note)
    if m.lobbyMuted then parts.Push("muted") else parts.Push("unmuted")
    if nowMs() < m.limiter.coolUntil then parts.Push("cooling") else parts.Push("cooled")
    out = ""
    for each pt in parts
        if out <> "" then out = out + "|"
        out = out + pt
    end for
    return out
end function

' Every envelope field buildRoomRows / buildSidePanel
' (or a wp* helper they call) reads, at the granularity
' it is drawn: the two time-dependent texts ride as
' their exact strings (the headline carries the
' scheduled countdown at minute granularity and the
' live clock at second granularity; the break pill's
' label carries the cooldown at minute granularity),
' so the signature moves exactly when the words would.
function sigFlag(b as boolean) as string
    if b then return "1"
    return "0"
end function

function sigInt(v as integer) as string
    if v < 0 then return "-" + iplIntStr(-v)
    return iplIntStr(v)
end function

function partyEnvelopeSignature(p as object) as string
    s = "id=" + p.id
    s = s + "|st=" + p.status
    s = s + "|t=" + p.title
    s = s + "|ty=" + p.itemType + "|iid=" + p.itemId
    s = s + "|host=" + sigFlag(p.isHost) + sigFlag(p.isMember) + sigFlag(p.canControl) + sigFlag(p.majorityReady)
    s = s + "|cm=" + p.controlMode
    s = s + "|mc=" + iplIntStr(p.memberCount) + "|rc=" + iplIntStr(p.readyCount)
    if p.hasHostProfile then s = s + "|hp=" + p.hostProfile.name else s = s + "|hp="
    s = s + "|sub=" + p.meta.subtitle
    effStartAt = -1.0
    if m.top.startAtSec >= 0
        effStartAt = m.top.startAtSec
    else if p.meta.hasStartAt
        effStartAt = p.meta.startAt
    end if
    s = s + "|sa=" + sigInt(int(effStartAt))
    ' the state card's headline and the primary pill, as
    ' drawn (wpPrimary's inputs are all covered above or
    ' derived here the same way buildRoomRows does)
    canStart = wpCanStart(p)
    me = wpMe(p)
    meReady = false
    if me <> invalid then meReady = me.ready
    prim = wpPrimary(p, canStart, meReady, wpOnMyBreak(p))
    s = s + "|prim=" + prim
    s = s + "|head=" + wpRoomHeadline(p, nowSec(), wpBreakName(p))
    s = s + "|plabel=" + wpPrimaryLabel(prim, effStartAt >= 0, effStartAt, p, nowSec())
    pb = wpPauseButton(p, wpBreakName(p), wpOnMyBreak(p))
    s = s + "|pause=" + pb.label + sigFlag(pb.enabled)
    s = s + "|hint=" + wpRoomHint(p, canStart)
    s = s + "|eye=" + wpEyebrow(p)
    ' the break pill (label at minute granularity) and
    ' the break state the member list marks
    s = s + "|brk=" + wpBreakLabel(p.peeCooldownRemaining, p.hasPeeBreak)
    s = s + "|pee=" + sigFlag(p.hasPeeBreak) + iplIntStr(p.peeProfileId) + sigFlag(p.hasPeeProfile)
    if p.hasPeeProfile then s = s + p.peeProfile.name
    ' the lobby-music line and its row
    s = s + "|lob=" + wpLobbyMusicLine(p)
    if p.hasLobbyTrack then s = s + "|lt=" + p.lobbyTrack.trackId + "," + p.lobbyTrack.title + "," + p.lobbyTrack.artist
    ' the member list, in order (name, state inputs)
    for each mem in p.members
        s = s + "|m=" + iplIntStr(mem.profileId) + "," + mem.profile.name + "," + sigFlag(mem.ready) + "," + mem.status + "," + sigFlag(mem.isHost) + "," + sigFlag(mem.you)
    end for
    ' the chat: every message's id + kind (the panel's
    ' last-five selection depends on the whole sequence),
    ' plus the name + body of the five lines it draws
    s = s + "|msgs=" + iplIntStr(p.messages.Count())
    for each msg in p.messages
        s = s + "," + iplIntStr(msg.id) + ":" + msg.kind
    end for
    for each ln in wpChatLines(p)
        s = s + "|chat=" + ln.name + ">" + ln.body
    end for
    return s
end function

function firstFocusableRow() as integer
    for ri = 0 to m.rows.Count() - 1
        if m.rows[ri].nodes.Count() > 0 then return ri
    end for
    return 0
end function

function prLabel(text as string, x as integer, y as integer, w as integer, h as integer, font as string, color as string) as object
    lab = CreateObject("roSGNode", "Label")
    lab.translation = [x, y]
    lab.width = w
    lab.height = h
    lab.font = font
    lab.color = color
    lab.text = text
    return lab
end function

function prPill(x as integer, y as integer, text as string) as object
    w = len(text) * 11 + 36
    if w < 90 then w = 90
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

sub buildRoomRows()
    p = m.party
    y = 0
    ' heading + the side panel (drawn with this row, at
    ' the right; the left column stays 950 wide)
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    g.appendChild(prLabel(wpEyebrow(p), 117, 0, 950, 28, "font:SmallBoldSystemFont", m.theme.accent_light))
    titleLab = prLabel(p.title, 117, 32, 950, 88, "font:LargeBoldSystemFont", "0xFFFFFFFF")
    titleLab.wrap = true
    titleLab.maxLines = 2
    g.appendChild(titleLab)
    g.appendChild(prLabel(wpSubline(p), 117, 122, 950, 30, "font:MediumSystemFont", "0xFFFFFF9E"))
    buildSidePanel(g, p)
    m.rows.Push({ id: "heading", kind: "none", height: 156, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 156 + 14
    ' the state card
    sg = CreateObject("roSGNode", "Group")
    sg.translation = [0, y]
    m.rowsGroup.appendChild(sg)
    cardBg = CreateObject("roSGNode", "Rectangle")
    cardBg.translation = [117, 0]
    cardBg.width = 950
    cardBg.color = "0x00000061"
    sg.appendChild(cardBg)
    canStart = wpCanStart(p)
    breakName = wpBreakName(p)
    sy = 14
    sg.appendChild(prLabel(wpRoomHeadline(p, nowSec(), breakName), 135, sy, 914, 44, "font:LargeBoldSystemFont", "0xFFFFFFFF"))
    sy = sy + 48
    hint = wpRoomHint(p, canStart)
    if hint <> ""
        sg.appendChild(prLabel(hint, 135, sy, 914, 32, "font:MediumSystemFont", "0xFFFFFF9E"))
        sy = sy + 36
    end if
    lobbyLine = wpLobbyMusicLine(p)
    if lobbyLine <> ""
        sg.appendChild(prLabel(lobbyLine, 135, sy, 914, 30, "font:MediumSystemFont", m.theme.accent_light))
        sy = sy + 34
    end if
    if m.note <> ""
        sg.appendChild(prLabel(m.note, 135, sy, 914, 30, "font:SmallBoldSystemFont", "0xFFFDE68A"))
        sy = sy + 34
    end if
    cardBg.height = sy + 10
    m.rows.Push({ id: "state", kind: "none", height: sy + 10, group: sg, inner: sg, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + sy + 10 + 16
    ' the primary row
    me = wpMe(p)
    meReady = false
    if me <> invalid then meReady = me.ready
    onMyBreak = wpOnMyBreak(p)
    prim = wpPrimary(p, canStart, meReady, onMyBreak)
    m.curPrimary = prim
    effStartAt = -1.0
    if m.top.startAtSec >= 0
        effStartAt = m.top.startAtSec
    else if p.meta.hasStartAt
        effStartAt = p.meta.startAt
    end if
    nodes = []
    cg = CreateObject("roSGNode", "Group")
    cg.translation = [0, y]
    m.rowsGroup.appendChild(cg)
    inner = CreateObject("roSGNode", "Group")
    cg.appendChild(inner)
    bx = 117
    mainPill = prPill(bx, 0, wpPrimaryLabel(prim, effStartAt >= 0, effStartAt, p, nowSec()))
    inner.appendChild(mainPill.group)
    mainPill.def = { id: "primary" }
    mainPill.primary = true
    nodes.Push(mainPill)
    bx = bx + mainPill.w + 10
    if prim = "wait_scheduled"
        sn = prPill(bx, 0, "Start now")
        inner.appendChild(sn.group)
        sn.def = { id: "startnow" }
        nodes.Push(sn)
        bx = bx + sn.w + 10
    end if
    if wpIsLobby(p.status) and canStart and not p.isHost
        rtLabel = "I'm ready"
        if meReady then rtLabel = "Not ready yet"
        rt = prPill(bx, 0, rtLabel)
        inner.appendChild(rt.group)
        rt.def = { id: "toggleready" }
        nodes.Push(rt)
        bx = bx + rt.w + 10
    end if
    sayPill = prPill(bx, 0, "Say something")
    inner.appendChild(sayPill.group)
    sayPill.def = { id: "say" }
    nodes.Push(sayPill)
    m.rows.Push({ id: "primary", kind: "pills", height: 44, group: cg, inner: inner, nodes: nodes, items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 44 + 12
    ' the second row
    secNodes = []
    scg = CreateObject("roSGNode", "Group")
    scg.translation = [0, y]
    m.rowsGroup.appendChild(scg)
    sinner = CreateObject("roSGNode", "Group")
    scg.appendChild(sinner)
    sbx = 117
    if wpIsLive(p.status)
        if not onMyBreak
            pb = wpPauseButton(p, breakName, false)
            pp = prPill(sbx, 0, pb.label)
            sinner.appendChild(pp.group)
            pp.def = { id: "pauseresume" }
            pp.dim = not pb.enabled
            secNodes.Push(pp)
            sbx = sbx + pp.w + 10
        end if
        breakActive = p.hasPeeBreak
        bp = prPill(sbx, 0, wpBreakLabel(p.peeCooldownRemaining, breakActive))
        sinner.appendChild(bp.group)
        bp.def = { id: "break" }
        bp.dim = not wpBreakEnabled(p.peeCooldownRemaining, breakActive)
        secNodes.Push(bp)
    else if p.hasLobbyTrack and wpIsLobby(p.status)
        muteLabel = "Mute lobby music"
        if m.lobbyMuted then muteLabel = "Play lobby music"
        mp = prPill(sbx, 0, muteLabel)
        sinner.appendChild(mp.group)
        mp.def = { id: "mute" }
        secNodes.Push(mp)
        sbx = sbx + mp.w + 10
        if p.isHost or p.controlMode = "everyone"
            shp = prPill(sbx, 0, "Shuffle lobby music")
            sinner.appendChild(shp.group)
            shp.def = { id: "shuffle" }
            secNodes.Push(shp)
        end if
    end if
    if secNodes.Count() > 0
        m.rows.Push({ id: "second", kind: "pills", height: 44, group: scg, inner: sinner, nodes: secNodes, items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 44 + 12
    end if
    ' reactions: two rows of three, as on Android
    reactions = wpReactions()
    cooling = nowMs() < m.limiter.coolUntil
    for half = 0 to 1
        nodes = []
        rg = CreateObject("roSGNode", "Group")
        rg.translation = [0, y]
        m.rowsGroup.appendChild(rg)
        rinner = CreateObject("roSGNode", "Group")
        rg.appendChild(rinner)
        rx = 117
        for k = 0 to 2
            r = reactions[half * 3 + k]
            rp = prPill(rx, 0, r.emoji + " " + r.word)
            rinner.appendChild(rp.group)
            rp.def = { id: "react", emoji: r.emoji }
            rp.dim = cooling
            nodes.Push(rp)
            rx = rx + rp.w + 10
        end for
        m.rows.Push({ id: wpReactionRowId(half), kind: "pills", height: 44, group: rg, inner: rinner, nodes: nodes, items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 44 + 8
    end for
    ' leave / end
    nodes = []
    lg = CreateObject("roSGNode", "Group")
    lg.translation = [0, y]
    m.rowsGroup.appendChild(lg)
    linner = CreateObject("roSGNode", "Group")
    lg.appendChild(linner)
    lx = 117
    if p.isMember
        lv = prPill(lx, 0, "Leave the party")
        linner.appendChild(lv.group)
        lv.def = { id: "leave" }
        lv.danger = true
        nodes.Push(lv)
        lx = lx + lv.w + 10
    end if
    if p.isHost
        en = prPill(lx, 0, "End for everyone")
        linner.appendChild(en.group)
        en.def = { id: "end" }
        en.danger = true
        nodes.Push(en)
    end if
    if nodes.Count() > 0
        m.rows.Push({ id: "leaveend", kind: "pills", height: 44, group: lg, inner: linner, nodes: nodes, items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 44
    end if
    m.rowsTotalH = y
end sub

sub buildSidePanel(g as object, p as object)
    panel = CreateObject("roSGNode", "Group")
    panel.translation = [1020, 0]
    g.appendChild(panel)
    bg = CreateObject("roSGNode", "Rectangle")
    bg.width = 483
    bg.color = "0x0000006B"
    panel.appendChild(bg)
    headText = "Who's here · " + iplIntStr(p.memberCount)
    if wpIsLobby(p.status) then headText = headText + " · " + iplIntStr(p.readyCount) + " ready"
    panel.appendChild(prLabel(headText, 16, 14, 450, 30, "font:MediumBoldSystemFont", "0xFFFFFFFF"))
    py = 52
    shown = 0
    for each mem in p.members
        if shown >= 6 then exit for
        onBreak = p.hasPeeBreak and mem.profileId = p.peeProfileId
        panel.appendChild(prLabel(wpMemberName(mem.profile.name, mem.you), 16, py, 250, 26, "font:SmallBoldSystemFont", "0xFFFFFFFF"))
        stateText = wpMemberState(mem.ready, mem.status, mem.isHost, onBreak)
        stateColor = "0xFFFFFF9E"
        if mem.ready then stateColor = m.theme.accent_light
        panel.appendChild(prLabel(stateText, 270, py, 200, 26, "font:SmallSystemFont", stateColor))
        py = py + 30
        shown = shown + 1
    end for
    if p.members.Count() > 6
        panel.appendChild(prLabel("and " + iplIntStr(p.members.Count() - 6) + " more", 16, py, 450, 24, "font:SmallSystemFont", "0xFFFFFF9E"))
        py = py + 28
    end if
    py = py + 10
    panel.appendChild(prLabel("Chat", 16, py, 450, 30, "font:MediumBoldSystemFont", "0xFFFFFFFF"))
    py = py + 36
    lines = wpChatLines(p)
    if lines.Count() = 0
        panel.appendChild(prLabel("Nothing yet. Say hi with Say something.", 16, py, 450, 26, "font:SmallSystemFont", "0xFFFFFF9E"))
        py = py + 30
    else
        for each ln in lines
            panel.appendChild(prLabel(ln.name, 16, py, 450, 24, "font:SmallBoldSystemFont", "0xFFFFFFFF"))
            py = py + 24
            bodyLab = prLabel(ln.body, 16, py, 450, 26, "font:SmallSystemFont", "0xFFFFFFCC")
            panel.appendChild(bodyLab)
            py = py + 30
        end for
    end if
    bg.height = py + 12
end sub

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
                else if nd.DoesExist("dim") and nd.dim
                    nd.bg.color = "0xFFFFFF14"
                    nd.label.color = "0xFFFFFF73"
                else if nd.DoesExist("danger") and nd.danger
                    nd.bg.color = "0xFFF43F5E2E"
                    nd.label.color = "0xFFFFFFFF"
                else if nd.DoesExist("primary") and nd.primary
                    nd.bg.color = m.theme.accent
                    nd.label.color = "0xFFFFFFFF"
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

sub pressFocused(row as object)
    if row.nodes.Count() = 0 then return
    nd = row.nodes[row.focusIdx]
    m.ownPressAtMs = nowMs()
    if row.id = "goneactions"
        m.top.closeRequest = "close"
        return
    end if
    if m.party = invalid then return
    if row.id = "primary"
        if nd.def.id = "primary" then doPrimary()
        if nd.def.id = "startnow" then openConfirm("start")
        if nd.def.id = "toggleready" then doToggleReady()
        if nd.def.id = "say" then openKeyboard()
        return
    end if
    if row.id = "second"
        if nd.def.id = "pauseresume"
            if not nd.dim then doPauseResume()
        else if nd.def.id = "break"
            if not nd.dim then doTakeBreak()
        else if nd.def.id = "mute"
            m.lobbyMuted = not m.lobbyMuted
            buildRows()
        else if nd.def.id = "shuffle"
            if not m.busy
                m.busy = true
                fireApi("shuffle", "post", wpPartyPath(m.top.partyId) + "/state", wpStateBody("", false, 0.0, true))
            end if
        end if
        return
    end if
    if left(row.id, 10) = "reactions-"
        if not nd.dim then doReact(nd.def.emoji)
        return
    end if
    if row.id = "leaveend"
        if nd.def.id = "leave"
            if not m.busy
                m.busy = true
                fireApi("leave", "post", wpPartyPath(m.top.partyId) + "/leave", "{}")
            end if
        end if
        if nd.def.id = "end" then openConfirm("end")
        return
    end if
end sub

sub doPrimary()
    p = m.party
    if p = invalid or m.busy then return
    me = wpMe(p)
    meReady = false
    if me <> invalid then meReady = me.ready
    prim = wpPrimary(p, wpCanStart(p), meReady, wpOnMyBreak(p))
    if prim = "start"
        if wpStartAsksFirst(p.isHost, p.status, p.hasScheduledFor)
            openConfirm("start")
        else
            doStart()
        end if
    else if prim = "wait_scheduled"
        say("The room opens 15 minutes before. Start now is beside this one.")
    else if prim = "ready" or prim = "unready"
        doToggleReady()
    else if prim = "join"
        launch(p)
    else if prim = "back_from_break"
        m.busy = true
        fireApi("resume", "post", wpPartyPath(p.id) + "/state", wpStateBody("resume", false, 0.0, false))
    else if prim = "close"
        m.top.closeRequest = "close"
    end if
end sub

sub doStart()
    p = m.party
    if p = invalid or m.busy then return
    m.busy = true
    hasPos = m.top.startAtSec >= 0
    fireApi("start", "post", wpPartyPath(p.id) + "/state", wpStateBody("start", hasPos, m.top.startAtSec, false))
end sub

sub doToggleReady()
    p = m.party
    if p = invalid or m.busy then return
    me = wpMe(p)
    meReady = false
    if me <> invalid then meReady = me.ready
    m.busy = true
    fireApi("join", "post", wpPartyPath(p.id) + "/join", wpJoinBody(true, not meReady, false))
end sub

sub doPauseResume()
    p = m.party
    if p = invalid or m.busy then return
    action = "resume"
    if p.status = "playing" then action = "pause"
    m.pauseWasResume = (action = "resume")
    m.busy = true
    fireApi("pause", "post", wpPartyPath(p.id) + "/state", wpStateBody(action, false, 0.0, false))
end sub

sub doTakeBreak()
    p = m.party
    if p = invalid or m.busy then return
    m.busy = true
    fireApi("break", "post", wpPartyPath(p.id) + "/state", wpStateBody("pee_break", false, 0.0, false))
end sub

sub doReact(emoji as string)
    res = wpReactionTry(m.limiter, nowMs())
    m.limiter = res.state
    if not res.ok
        say("Easy! Reactions are back in a few seconds.")
        buildRows()
        return
    end if
    showBubble(emoji, "You")
    fireApi("react", "post", wpPartyPath(m.top.partyId) + "/chat", wpChatBody("reaction", emoji))
end sub

' ------------------------------------------------------------ confirm sheet

sub openConfirm(mode as string)
    p = m.party
    if p = invalid then return
    m.confirmMode = mode
    m.confirmFocus = 0
    if mode = "start"
        m.confirmTitle.text = "Start it for everyone now?"
        if p.status = "scheduled"
            m.confirmBody.text = "It's set for later (" + lcase(wpCountdown(true, p.scheduledFor, nowSec())) + "). Everyone in the room goes in now."
        else
            m.confirmBody.text = "Everyone in the room goes into the video together."
        end if
        m.confirmOkLabel.text = "Start"
    else
        m.confirmTitle.text = "End the party for everyone?"
        m.confirmBody.text = "Everyone in the room stops watching together. Their own place in it is kept."
        m.confirmOkLabel.text = "End it"
    end if
    m.confirmBody.wrap = true
    paintConfirm()
    m.confirmGroup.visible = true
    m.confirmOkBtn.setFocus(true)
end sub

sub closeConfirm()
    m.confirmMode = ""
    m.confirmGroup.visible = false
    m.top.setFocus(true)
end sub

sub paintConfirm()
    if m.confirmFocus = 0
        m.confirmOkBg.color = "0xFFFFFFFF"
        m.confirmOkLabel.color = "0x04140AFF"
        m.confirmCancelBg.color = "0xFFFFFF1F"
    else
        m.confirmOkBg.color = "0xFFFFFF1F"
        m.confirmOkLabel.color = "0xFFFFFFFF"
        m.confirmCancelBg.color = "0xFFFFFFFF"
    end if
end sub

sub actConfirm()
    mode = m.confirmMode
    closeConfirm()
    if mode = "start"
        doStart()
    else if mode = "end"
        if not m.busy
            m.busy = true
            task = CreateObject("roSGNode", "ApiTask")
            if task = invalid
                m.top.forgetStartPoint = m.top.partyId
                m.top.closeRequest = "end"
                return
            end if
            m.top.appendChild(task)
            task.observeField("outcome", "onApiOutcomeField")
            task.tag = "end"
            task.epoch = m.attempt
            task.operation = "delete"
            task.path = wpPartyPath(m.top.partyId)
            task.body = ""
            task.control = "RUN"
        end if
    end if
end sub

' ------------------------------------------------------------ keyboard

function prTextBox() as dynamic
    if m.kb = invalid then return invalid
    tbox = m.kb.textEditBox
    if tbox = invalid then tbox = m.kb.findNode("textEditBox")
    return tbox
end function

sub openKeyboard()
    m.kbOpen = true
    m.kbGroup.visible = true
    tbox = prTextBox()
    if tbox <> invalid
        tbox.text = ""
        tbox.hintText = "Message"
    end if
    if m.kb <> invalid then m.kb.setFocus(true)
end sub

sub closeKeyboard(commit as boolean)
    text = ""
    tbox = prTextBox()
    if tbox <> invalid then text = hmTrim(tbox.text)
    ' the prompt caps its text at 200 characters
    if len(text) > 200 then text = left(text, 200)
    m.kbOpen = false
    m.kbGroup.visible = false
    m.top.setFocus(true)
    if commit and text <> "" and not m.busy
        m.busy = true
        fireApi("chat", "post", wpPartyPath(m.top.partyId) + "/chat", wpChatBody("chat", text))
    end if
end sub

' ------------------------------------------------------------ keys

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return true
    if m.kbOpen
        if key = "back"
            closeKeyboard(false)
            return true
        end if
        if key = "OK"
            if m.kbDoneBtn.hasFocus()
                closeKeyboard(true)
                return true
            end if
            if m.kbCancelBtn.hasFocus()
                closeKeyboard(false)
                return true
            end if
        end if
        return true
    end if
    if m.confirmMode <> ""
        if key = "back"
            closeConfirm()
            return true
        end if
        if key = "left" or key = "right"
            if m.confirmFocus = 0 then m.confirmFocus = 1 else m.confirmFocus = 0
            paintConfirm()
            if m.confirmFocus = 0 then m.confirmOkBtn.setFocus(true) else m.confirmCancelBtn.setFocus(true)
            return true
        end if
        if key = "OK"
            if m.confirmFocus = 0 then actConfirm() else closeConfirm()
            return true
        end if
        return true
    end if
    if key = "back" then return false
    if not m.started or (m.party = invalid and not m.gone)
        return true
    end if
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
