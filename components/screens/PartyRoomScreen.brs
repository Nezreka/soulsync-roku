' PartyRoomScreen — the watch party room.
' TRANSLATION (method rule, Dec 10, 2026): a translation
' of TvPartyRoom.kt (TvPartyRoomScreen, partyPlayable,
' RoomActions, RoomButtons, RoomSecondRow, RoomSide,
' RoomHeading, RoomState, PartyGone), TvPartyParts.kt
' (PartyBackdrop, PartyTvButton, PartyMemberLine,
' PartyChatLine, PartyReactionRow) and WatchPartyText.kt's
' room rules at Android main ee39d5e6 (0.8.5); the rules
' live as the wp* functions in source/player/partylogic.brs.
' Study: docs/pages/watch-party.md.
'
' Endpoints: GET /api/player/parties/{id} (polled every
' 2s), POST /api/player/parties/{id}/join, /leave, /state,
' /chat, DELETE /api/player/parties/{id}.
'
' Hosting note: Android renders the room as an overlay
' over Watching Now; the port pushes it in the shell
' stack.
'
' DESIGN REBUILD (Dec 11, 2026): the rendering is the
' Android layout at the 1920x1080 frame — the room over
' the party's PartyBackdrop, the left column (heading,
' state card, button rows) scrolling under a FIXED side
' panel (who's here + chat) at the right, and the confirm
' as Android's right-docked sheet. Behavior (polling,
' flows, focus model) is the earlier port's, unchanged.
' DIVERGENCE (backdrop gradient): as on the start
' screen, Android's three-stop ink gradient is a solid
' ink layer at the last stop under the flipped ramp.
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
    m.bgGroup = m.top.findNode("bgGroup")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.sideGroup = m.top.findNode("sideGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.loadingLabel = m.top.findNode("loadingLabel")
    m.bubbleGroup = m.top.findNode("bubbleGroup")
    m.bubbleLabel = m.top.findNode("bubbleLabel")
    m.bubbleName = m.top.findNode("bubbleName")
    m.confirmGroup = m.top.findNode("confirmGroup")
    m.confirmPanel = m.top.findNode("confirmPanel")
    m.confirmTitle = m.top.findNode("confirmTitle")
    m.confirmBody = m.top.findNode("confirmBody")
    m.confirmOkBtn = m.top.findNode("confirmOkBtn")
    m.confirmCancelBtn = m.top.findNode("confirmCancelBtn")
    ' the sheet's buttons are built per open (their words
    ' and widths change); the refs land in openConfirm
    m.confirmOkBg = invalid
    m.confirmOkLabel = invalid
    m.confirmCancelBg = invalid
    m.confirmCancelLabel = invalid
    m.kbGroup = m.top.findNode("kbGroup")
    m.kb = m.top.findNode("kb")
    m.kbTitle = m.top.findNode("kbTitle")
    m.kbDoneBtn = m.top.findNode("kbDoneBtn")
    m.kbDoneLabel = m.top.findNode("kbDoneLabel")
    m.kbDoneBg = m.top.findNode("kbDoneBg")
    m.kbCancelBtn = m.top.findNode("kbCancelBtn")
    m.kbCancelLabel = m.top.findNode("kbCancelLabel")
    m.kbCancelBg = m.top.findNode("kbCancelBg")
    m.theme = thDefaultTheme()
    ' the static chrome's fonts: the loading line is
    ' PartyWaiting's words (18 sp semibold, TextSoft), the
    ' sheet's title and body and the prompt's words take
    ' the Roboto faces, the bubble's sender chip is
    ' 11 sp bold on its dark pill (built here, sized to
    ' the name in showBubble)
    if m.loadingLabel <> invalid then m.loadingLabel.font = uiFont(18, "semibold")
    if m.confirmTitle <> invalid then m.confirmTitle.font = uiFont(19, "extrabold")
    if m.confirmBody <> invalid then m.confirmBody.font = uiFont(14, "regular")
    if m.confirmPanel <> invalid then m.confirmPanel.color = m.theme.panel2
    if m.kbTitle <> invalid then m.kbTitle.font = uiFont(20, "extrabold")
    if m.kbDoneLabel <> invalid then m.kbDoneLabel.font = uiFont(15, "semibold")
    if m.kbCancelLabel <> invalid then m.kbCancelLabel.font = uiFont(15, "semibold")
    if m.bubbleName <> invalid then m.bubbleName.font = uiFont(11, "bold")
    m.bubbleChip = uiRound(0, 84, 120, 30, 15, "0x0A0C14AA")
    if m.bubbleGroup <> invalid then m.bubbleGroup.insertChild(m.bubbleChip, 1)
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
    ' the motion engine (animlogic.brs, docs/motion-study.md)
    anInit()
    m.anTimer.observeField("fire", "anTimerFired")
    m.confirmBase = invalid
    resetRoomState()
end sub

sub anTimerFired()
    tags = anStep()
    for each t in tags
        anHandleDone(t)
    end for
end sub

sub anHandleDone(tag as string)
    if tag = "confirmout"
        if m.confirmMode = "" then m.confirmGroup.visible = false
    end if
end sub

sub onThemeData()
    td = m.top.themeData
    if td <> invalid and rkType(td) = "roAssociativeArray" and td.Count() > 0
        m.theme = td
        ' the room sits on Ink (PartyBackdrop's fill and
        ' PartyGone's / PartyWaiting's background)
        if m.canvasRect <> invalid then m.canvasRect.color = m.theme.ink
        if m.confirmPanel <> invalid then m.confirmPanel.color = m.theme.panel2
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
    ' rows are laid out in frame coordinates (the first
    ' row's top is its frame y), so no base offset
    m.rowsBaseY = 0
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
    ' stands in for Android's floating bubble; its dress
    ' is the bubble's own — the emoji large, the sender
    ' on the dark chip under it, sized to the name
    m.bubbleLabel.text = hmTrim(body)
    m.bubbleName.text = name
    chipW = uiTextWidth(name, 11, "bold") + 28
    if chipW < 40 then chipW = 40
    if m.bubbleChip <> invalid then m.bubbleChip.width = chipW
    if m.bubbleName <> invalid then m.bubbleName.width = chipW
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
    while m.bgGroup.getChildCount() > 0
        m.bgGroup.removeChildIndex(0)
    end while
    while m.sideGroup.getChildCount() > 0
        m.sideGroup.removeChildIndex(0)
    end while
    m.rows = []
    if m.gone
        ' PartyGone: the words and the Close button
        ' centered on the frame, 16 dp apart
        g = CreateObject("roSGNode", "Group")
        g.translation = [0, 0]
        m.rowsGroup.appendChild(g)
        g.appendChild(uiLabel("This party has ended", 0, 452, 1920, 53, 22, "extrabold", "0xFFFFFFFF", "center"))
        m.rows.Push({ id: "gone", kind: "none", height: 1080, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: 0, cellW: 0 })
        nodes = []
        cg = CreateObject("roSGNode", "Group")
        cg.translation = [0, 537]
        m.rowsGroup.appendChild(cg)
        inner = CreateObject("roSGNode", "Group")
        cg.appendChild(inner)
        pill = prButton(0, 0, "Close", { primary: true })
        closeX = (1920 - pill.w) \ 2
        pill.group.translation = [closeX, 0]
        pill.x = closeX
        inner.appendChild(pill.group)
        pill.def = { id: "close" }
        nodes.Push(pill)
        m.rows.Push({ id: "goneactions", kind: "pills", height: 76, group: cg, inner: inner, nodes: nodes, items: [], focusIdx: 0, top: 537, cellW: 0 })
        m.rowsTotalH = 1080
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

' ------------------------------------------------------------ pieces
' PartyTvButton (TvPartyParts.kt): a pill that hugs its
' measured content (18 dp sides, 10 dp top and bottom),
' white-filled with ink content while focused
' (tvFocusFill), the accent at rest for the primary, rose
' at 0.18 for danger, white at 0.10 for the rest; a
' disabled button draws at 0.42. Widths are measured
' (uiTextWidth), never counted.

function prLabel(text as string, x as integer, y as integer, w as integer, h as integer, sp as float, weight as string, color as string) as object
    return uiLabel(text, x, y, w, h, sp, weight, color, "left")
end function

' the eyebrow's 1.4 sp tracking: hair spaces between the
' letters (the sidebar's sbTracked idiom)
function prTracked(text as string) as string
    out = ""
    for i = 1 to len(text)
        if i > 1 then out = out + chr(8202)
        out = out + mid(text, i, 1)
    end for
    return out
end function

' repaint a pill's fill: a 9-patch Poster takes a tint, a
' Rectangle its color
sub prSetBg(node as object, color as string)
    if node = invalid then return
    if node.subtype() = "Rectangle"
        node.color = color
    else
        uiTint(node, color)
    end if
end sub

' how many lines measured text takes at a width, capped
function prLines(text as string, sp as float, weight as string, w as integer, maxLines as integer) as integer
    if text = "" then return 0
    if w < 1 then w = 1
    n = (uiTextWidth(text, sp, weight) + w - 1) \ w
    if n < 1 then n = 1
    if n > maxLines then n = maxLines
    return n
end function

function prButton(x as integer, y as integer, text as string, opts as object) as object
    primary = false
    danger = false
    iconName = ""
    emoji = ""
    fixedW = 0
    dimmed = false
    if opts <> invalid
        if opts.DoesExist("primary") then primary = opts.primary
        if opts.DoesExist("danger") then danger = opts.danger
        if opts.DoesExist("icon") then iconName = opts.icon
        if opts.DoesExist("emoji") then emoji = opts.emoji
        if opts.DoesExist("fixedW") then fixedW = opts.fixedW
        if opts.DoesExist("dimmed") then dimmed = opts.dimmed
    end if
    weight = "semibold"
    if primary then weight = "extrabold"
    labelW = uiTextWidth(text, 15, weight) + 4
    iconW = 0
    if iconName <> "" then iconW = 52
    emojiW = 0
    if emoji <> "" then emojiW = 60
    contentW = iconW + emojiW + labelW
    w = fixedW
    if w <= 0 then w = 72 + contentW
    g = CreateObject("roSGNode", "Group")
    g.translation = [x, y]
    fill = "0xFFFFFF1A"
    if primary then fill = m.theme.accent
    if danger then fill = "0xF43F5E2E"
    bg = uiRound(0, 0, w, 76, 38, fill)
    g.appendChild(bg)
    ringColor = "0xFFFFFF29"
    if danger then ringColor = "0xF43F5E77"
    ring = uiRing(0, 0, w, 76, 38, 2, ringColor)
    g.appendChild(ring)
    startX = (w - contentW) \ 2
    iconNode = invalid
    if iconName <> ""
        iconNode = uiIcon(iconName, startX, 20, 36, "0xFFFFFFFF")
        g.appendChild(iconNode)
    end if
    emojiNode = invalid
    if emoji <> ""
        ' the emoji rides over the tint in its own colours,
        ' in a system font (Roboto carries no emoji glyphs)
        emojiNode = CreateObject("roSGNode", "Label")
        emojiNode.translation = [startX + iconW, 0]
        emojiNode.width = 44
        emojiNode.height = 76
        emojiNode.horizAlign = "center"
        emojiNode.vertAlign = "center"
        emojiNode.font = "font:LargeBoldSystemFont"
        emojiNode.text = emoji
        g.appendChild(emojiNode)
    end if
    labelColor = "0xFFFFFFFF"
    if danger then labelColor = "0xFDA4AFFF"
    lab = uiLabel(text, startX + iconW + emojiW, 0, labelW, 76, 15, weight, labelColor, "left")
    g.appendChild(lab)
    if dimmed then g.opacity = 0.42
    rec = { group: g, bg: bg, ring: ring, label: lab, icon: iconNode, emojiLabel: emojiNode, x: x, w: w, h: 76, primary: primary, danger: danger }
    rec.dim = dimmed
    return rec
end function

' the focus dress: white fill, ink content while focused
' (the emoji keeps its colours — it is not tinted); at
' rest, the fill Android gives the button's kind. A dim
' button's 0.42 rides on its group and is not repainted.
sub prPaintPill(nd as object, focused as boolean)
    if focused
        prSetBg(nd.bg, "0xFFFFFFFF")
        nd.label.color = m.theme.ink
        if nd.icon <> invalid then uiTint(nd.icon, m.theme.ink)
    else if nd.primary
        prSetBg(nd.bg, m.theme.accent)
        nd.label.color = "0xFFFFFFFF"
        if nd.icon <> invalid then uiTint(nd.icon, "0xFFFFFFFF")
    else if nd.danger
        prSetBg(nd.bg, "0xF43F5E2E")
        nd.label.color = "0xFDA4AFFF"
        if nd.icon <> invalid then uiTint(nd.icon, "0xFFFFFFFF")
    else
        prSetBg(nd.bg, "0xFFFFFF1A")
        nd.label.color = "0xFFFFFFFF"
        if nd.icon <> invalid then uiTint(nd.icon, "0xFFFFFFFF")
    end if
end sub

sub buildRoomRows()
    p = m.party
    ' PartyBackdrop: the party's art (the meta backdrop,
    ' else the meta artwork, else the item's own —
    ' wpPartyPlayable's chain) at 0.42 under the ink
    ' gradient
    burl = wpPartyPlayable(p, m.baseUrl).artwork
    if burl <> ""
        bp = CreateObject("roSGNode", "Poster")
        bp.width = 1920
        bp.height = 1080
        bp.loadDisplayMode = "scaleToZoom"
        bp.opacity = 0.42
        rkArt(bp, burl)
        m.bgGroup.appendChild(bp)
        m.bgGroup.appendChild(uiRect(0, 0, 1920, 1080, thAlpha(m.theme.ink, "9E")))
        grad = uiGradient("grad_h", 0, 0, 1920, 1080, thAlpha(m.theme.ink, "E3"))
        grad.scale = [-1, 1]
        grad.translation = [1920, 0]
        m.bgGroup.appendChild(grad)
    end if
    buildSidePanel(p)
    ' RoomHeading: eyebrow, title, subline, 4 dp apart
    y = 68
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, y]
    m.rowsGroup.appendChild(g)
    g.appendChild(prLabel(prTracked(wpEyebrow(p)), 112, 0, 989, 29, 12, "extrabold", m.theme.accent_light))
    titleLines = prLines(p.title, 28, "extrabold", 989, 2)
    g.appendChild(uiParagraph(p.title, 112, 37, 989, 28, 33, 2, "extrabold", "0xFFFFFFFF"))
    subY = 37 + (titleLines * 67) + 8
    g.appendChild(prLabel(wpSubline(p), 112, subY, 989, 34, 14, "regular", m.theme.text_soft))
    headH = subY + 34
    m.rows.Push({ id: "heading", kind: "none", height: headH, group: g, inner: g, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + headH + 24
    ' RoomState: the black 0.38 card (r 18 dp, white 0.10
    ' ring, 18/14 dp padding): headline, hint, the lobby
    ' line, the note, 4 dp apart
    canStart = wpCanStart(p)
    breakName = wpBreakName(p)
    headline = wpRoomHeadline(p, nowSec(), breakName)
    hint = wpRoomHint(p, canStart)
    lobbyLine = wpLobbyMusicLine(p)
    headLines = prLines(headline, 22, "extrabold", 917, 3)
    hintLines = 0
    if hint <> "" then hintLines = prLines(hint, 14, "regular", 917, 3)
    cardH = 28 + (headLines * 53)
    if hint <> "" then cardH = cardH + 8 + (hintLines * 34)
    if lobbyLine <> "" then cardH = cardH + 8 + 32
    if m.note <> "" then cardH = cardH + 8 + 32
    cardH = cardH + 28
    sg = CreateObject("roSGNode", "Group")
    sg.translation = [0, y]
    m.rowsGroup.appendChild(sg)
    sg.appendChild(uiRound(112, 0, 989, cardH, 36, "0x00000061"))
    sg.appendChild(uiRing(112, 0, 989, cardH, 36, 2, "0xFFFFFF1A"))
    sy = 28
    sg.appendChild(uiParagraph(headline, 148, sy, 917, 22, 26, 3, "extrabold", "0xFFFFFFFF"))
    sy = sy + (headLines * 53)
    if hint <> ""
        sy = sy + 8
        sg.appendChild(uiParagraph(hint, 148, sy, 917, 14, 17, 3, "regular", m.theme.text_soft))
        sy = sy + (hintLines * 34)
    end if
    if lobbyLine <> ""
        sy = sy + 8
        sg.appendChild(prLabel(lobbyLine, 148, sy, 917, 32, 13, "regular", m.theme.accent_light))
        sy = sy + 32
    end if
    if m.note <> ""
        sy = sy + 8
        sg.appendChild(prLabel(m.note, 148, sy, 917, 32, 13, "bold", "0xFDE68AFF"))
        sy = sy + 32
    end if
    m.rows.Push({ id: "state", kind: "none", height: cardH, group: sg, inner: sg, nodes: [], items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + cardH + 24
    ' RoomButtons' primary row (10 dp between buttons)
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
    bx = 112
    mainIcon = ""
    if prim = "start" or prim = "join" then mainIcon = "play_arrow"
    mainPill = prButton(bx, 0, wpPrimaryLabel(prim, effStartAt >= 0, effStartAt, p, nowSec()), { primary: true, icon: mainIcon })
    inner.appendChild(mainPill.group)
    mainPill.def = { id: "primary" }
    nodes.Push(mainPill)
    bx = bx + mainPill.w + 20
    if prim = "wait_scheduled"
        sn = prButton(bx, 0, "Start now", { icon: "play_arrow" })
        inner.appendChild(sn.group)
        sn.def = { id: "startnow" }
        nodes.Push(sn)
        bx = bx + sn.w + 20
    end if
    if wpIsLobby(p.status) and canStart and not p.isHost
        rtLabel = "I'm ready"
        rtIcon = ""
        if meReady
            rtLabel = "Not ready yet"
            rtIcon = "check"
        end if
        rt = prButton(bx, 0, rtLabel, { icon: rtIcon })
        inner.appendChild(rt.group)
        rt.def = { id: "toggleready" }
        nodes.Push(rt)
        bx = bx + rt.w + 20
    end if
    sayPill = prButton(bx, 0, "Say something", { icon: "chat" })
    inner.appendChild(sayPill.group)
    sayPill.def = { id: "say" }
    nodes.Push(sayPill)
    m.rows.Push({ id: "primary", kind: "pills", height: 76, group: cg, inner: inner, nodes: nodes, items: [], focusIdx: 0, top: y, cellW: 0 })
    y = y + 76 + 24
    ' RoomSecondRow: live — pause/resume and the break;
    ' the lobby — its music's mute and shuffle
    secNodes = []
    scg = CreateObject("roSGNode", "Group")
    scg.translation = [0, y]
    m.rowsGroup.appendChild(scg)
    sinner = CreateObject("roSGNode", "Group")
    scg.appendChild(sinner)
    sbx = 112
    if wpIsLive(p.status)
        if not onMyBreak
            pb = wpPauseButton(p, breakName, false)
            pIcon = "play_arrow"
            if p.status = "playing" then pIcon = "pause"
            pp = prButton(sbx, 0, pb.label, { icon: pIcon, dimmed: not pb.enabled })
            sinner.appendChild(pp.group)
            pp.def = { id: "pauseresume" }
            secNodes.Push(pp)
            sbx = sbx + pp.w + 20
        end if
        breakActive = p.hasPeeBreak
        bk = prButton(sbx, 0, wpBreakLabel(p.peeCooldownRemaining, breakActive), { emoji: "🚽", dimmed: not wpBreakEnabled(p.peeCooldownRemaining, breakActive) })
        sinner.appendChild(bk.group)
        bk.def = { id: "break" }
        secNodes.Push(bk)
    else if p.hasLobbyTrack and wpIsLobby(p.status)
        muteLabel = "Mute lobby music"
        if m.lobbyMuted then muteLabel = "Play lobby music"
        mp = prButton(sbx, 0, muteLabel, {})
        sinner.appendChild(mp.group)
        mp.def = { id: "mute" }
        secNodes.Push(mp)
        sbx = sbx + mp.w + 20
        if p.isHost or p.controlMode = "everyone"
            shp = prButton(sbx, 0, "Shuffle lobby music", { icon: "shuffle" })
            sinner.appendChild(shp.group)
            shp.def = { id: "shuffle" }
            secNodes.Push(shp)
        end if
    end if
    if secNodes.Count() > 0
        m.rows.Push({ id: "second", kind: "pills", height: 76, group: scg, inner: sinner, nodes: secNodes, items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 76 + 24
    end if
    ' PartyReactionRow: two rows of three at 150 dp
    ' wide, 8 dp apart both ways
    reactions = wpReactions()
    cooling = nowMs() < m.limiter.coolUntil
    for half = 0 to 1
        nodes = []
        rg = CreateObject("roSGNode", "Group")
        rg.translation = [0, y]
        m.rowsGroup.appendChild(rg)
        rinner = CreateObject("roSGNode", "Group")
        rg.appendChild(rinner)
        rx = 112
        for k = 0 to 2
            r = reactions[half * 3 + k]
            rp = prButton(rx, 0, r.word, { emoji: r.emoji, fixedW: 300, dimmed: cooling })
            rinner.appendChild(rp.group)
            rp.def = { id: "react", emoji: r.emoji }
            nodes.Push(rp)
            rx = rx + 300 + 16
        end for
        m.rows.Push({ id: wpReactionRowId(half), kind: "pills", height: 76, group: rg, inner: rinner, nodes: nodes, items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 76 + 16
    end for
    y = y - 16 + 24
    ' leave / end, the danger buttons
    nodes = []
    lg = CreateObject("roSGNode", "Group")
    lg.translation = [0, y]
    m.rowsGroup.appendChild(lg)
    linner = CreateObject("roSGNode", "Group")
    lg.appendChild(linner)
    lx = 112
    if p.isMember
        lv = prButton(lx, 0, "Leave the party", { danger: true })
        linner.appendChild(lv.group)
        lv.def = { id: "leave" }
        nodes.Push(lv)
        lx = lx + lv.w + 20
    end if
    if p.isHost
        en = prButton(lx, 0, "End for everyone", { danger: true })
        linner.appendChild(en.group)
        en.def = { id: "end" }
        nodes.Push(en)
    end if
    if nodes.Count() > 0
        m.rows.Push({ id: "leaveend", kind: "pills", height: 76, group: lg, inner: linner, nodes: nodes, items: [], focusIdx: 0, top: y, cellW: 0 })
        y = y + 76
    end if
    m.rowsTotalH = y + 52
end sub

sub buildSidePanel(p as object)
    ' RoomSide: the black 0.42 panel (r 18 dp, white 0.10
    ' ring, 16 dp padding, 10 dp between children),
    ' fixed at the right while the left column scrolls.
    ' Its height is its content's, measured first.
    lines = wpChatLines(p)
    memberShown = p.members.Count()
    if memberShown > 6 then memberShown = 6
    contentH = 36
    if memberShown > 0 then contentH = contentH + (memberShown * 88)
    if p.members.Count() > 6 then contentH = contentH + 20 + 29
    contentH = contentH + 20 + 8 + 20 + 36
    chatHeights = []
    if lines.Count() = 0
        contentH = contentH + 20 + 29
    else
        for each ln in lines
            if ln.system
                lh = prLines(ln.name + " " + lcase(ln.body), 12, "regular", 595, 2) * 29
            else
                senderW = uiTextWidth(ln.name, 13, "bold") + 4
                bodyW = 595 - senderW - 12
                if bodyW < 60 then bodyW = 60
                lh = prLines(ln.body, 13, "regular", bodyW, 2) * 32
            end if
            chatHeights.Push(lh)
            contentH = contentH + 20 + lh
        end for
    end if
    panelH = 32 + contentH + 32
    m.sideGroup.appendChild(uiRound(1173, 68, 659, panelH, 36, "0x0000006B"))
    m.sideGroup.appendChild(uiRing(1173, 68, 659, panelH, 36, 2, "0xFFFFFF1A"))
    cy = 100
    headText = "Who's here · " + iplIntStr(p.memberCount)
    if wpIsLobby(p.status) then headText = headText + " · " + iplIntStr(p.readyCount) + " ready"
    m.sideGroup.appendChild(prLabel(headText, 1205, cy, 595, 36, 15, "extrabold", "0xFFFFFFFF"))
    cy = cy + 36
    shown = 0
    for each mem in p.members
        if shown >= 6 then exit for
        cy = cy + 20
        onBreak = p.hasPeeBreak and mem.profileId = p.peeProfileId
        fill = thAlpha(m.theme.accent, "59")
        if onBreak then fill = "0xF59E0BFF"
        m.sideGroup.appendChild(uiRound(1205, cy, 68, 68, 34, fill))
        dispName = wpMemberName(mem.profile.name, mem.you)
        initial = "?"
        if dispName <> "" then initial = ucase(left(dispName, 1))
        m.sideGroup.appendChild(uiLabel(initial, 1205, cy, 68, 68, 14, "extrabold", "0xFFFFFFFF", "center"))
        m.sideGroup.appendChild(prLabel(dispName, 1293, cy + 2, 507, 34, 14, "bold", "0xFFFFFFFF"))
        stateText = wpMemberState(mem.ready, mem.status, mem.isHost, onBreak)
        stateColor = m.theme.text_secondary
        if mem.ready then stateColor = "0x86EFACFF"
        m.sideGroup.appendChild(prLabel(stateText, 1293, cy + 36, 507, 29, 12, "semibold", stateColor))
        cy = cy + 68
        shown = shown + 1
    end for
    if p.members.Count() > 6
        cy = cy + 20
        m.sideGroup.appendChild(prLabel("and " + iplIntStr(p.members.Count() - 6) + " more", 1205, cy, 595, 29, 12, "regular", m.theme.text_secondary))
        cy = cy + 29
    end if
    cy = cy + 20 + 8 + 20
    m.sideGroup.appendChild(prLabel("Chat", 1205, cy, 595, 36, 15, "extrabold", "0xFFFFFFFF"))
    cy = cy + 36
    if lines.Count() = 0
        cy = cy + 20
        m.sideGroup.appendChild(prLabel("Nothing yet. Say hi with Say something.", 1205, cy, 595, 29, 12, "regular", m.theme.text_secondary))
    else
        li = 0
        for each ln in lines
            cy = cy + 20
            if ln.system
                m.sideGroup.appendChild(uiParagraph(ln.name + " " + lcase(ln.body), 1205, cy, 595, 12, 14.5, 2, "regular", m.theme.text_secondary))
            else
                senderW = uiTextWidth(ln.name, 13, "bold") + 4
                bodyW = 595 - senderW - 12
                if bodyW < 60 then bodyW = 60
                m.sideGroup.appendChild(prLabel(ln.name, 1205, cy, senderW, 32, 13, "bold", m.theme.accent_light))
                m.sideGroup.appendChild(uiParagraph(ln.body, 1205 + senderW + 12, cy, bodyW, 13, 16, 2, "regular", "0xFFFFFFFF"))
            end if
            cy = cy + chatHeights[li]
            li = li + 1
        end for
    end if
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
                prPaintPill(nd, focused and ni = row.focusIdx)
                if ni = row.focusIdx
                    if nd.x + nd.w + tx > 1872 then tx = 1872 - (nd.x + nd.w)
                    if nd.x + tx < 112 then tx = 112 - nd.x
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
    ' a re-entry while a confirm is already up (or still
    ' flying in) would capture part-slid translations as
    ' the bases below; snap home first — the same snap
    ' closeConfirm performs — so the bases are always
    ' the rest positions
    if m.confirmMode <> "" and m.confirmBase <> invalid
        for each e in m.confirmBase
            anSnap(e.node, "translation", [e.x, e.y])
        end for
    end if
    m.confirmMode = mode
    ' ConfirmSheet puts Cancel first, so a stray OK on a
    ' remote never deletes: focus lands on Cancel
    ' (confirmFocus 0), the action is 1
    m.confirmFocus = 0
    okText = "Start"
    if mode = "start"
        m.confirmTitle.text = "Start it for everyone now?"
        if p.status = "scheduled"
            m.confirmBody.text = "It's set for later (" + lcase(wpCountdown(true, p.scheduledFor, nowSec())) + "). Everyone in the room goes in now."
        else
            m.confirmBody.text = "Everyone in the room goes into the video together."
        end if
    else
        m.confirmTitle.text = "End the party for everyone?"
        m.confirmBody.text = "Everyone in the room stops watching together. Their own place in it is kept."
        okText = "End it"
    end if
    buildConfirmButtons(okText)
    m.confirmGroup.visible = true
    ' sheet entrance (AdaptiveTvSheet): the scrim is
    ' static; the panel and its content fade in over
    ' 200 ms while sliding in from half the panel's
    ' width over 240 ms. The bases are read after the
    ' buttons are built (their y follows the body).
    m.confirmBase = []
    for each nd in [m.confirmPanel, m.confirmTitle, m.confirmBody, m.confirmCancelBtn, m.confirmOkBtn]
        t = nd.translation
        m.confirmBase.Push({ node: nd, x: t[0], y: t[1] })
        nd.translation = [t[0] + 440, t[1]]
        nd.opacity = 0.0
        anAdd({ node: nd, field: "translation", from: [t[0] + 440, t[1]], to: [t[0], t[1]], dur: 240.0, delay: 0.0, ease: "fosi", tag: "", mode: "tween" })
        anFade(nd, 1.0, 200.0)
    end for
    m.confirmCancelBtn.setFocus(true)
end sub

' the sheet's buttons, built per open (ReviewComposer's
' SheetButton + DangerButton): Cancel first — no fill,
' a white 0.2 ring, white bold words; then the danger
' button, solid B91C1C. Both hug their words at 18/10 dp
' padding and sit 12 dp under the body, whose wrapped
' height is measured
sub buildConfirmButtons(okText as string)
    bodyLines = prLines(m.confirmBody.text, 14, "regular", 776, 6)
    if bodyLines < 1 then bodyLines = 1
    btnY = 98 + (bodyLines * 34) + 24
    while m.confirmCancelBtn.getChildCount() > 0
        m.confirmCancelBtn.removeChildIndex(0)
    end while
    m.confirmCancelBtn.translation = [1092, btnY]
    cancelW = 76 + uiTextWidth("Cancel", 14, "bold")
    m.confirmCancelBg = uiRound(0, 0, cancelW, 74, 37, "0x00000000")
    m.confirmCancelBtn.appendChild(m.confirmCancelBg)
    m.confirmCancelBtn.appendChild(uiRing(0, 0, cancelW, 74, 37, 2, "0xFFFFFF33"))
    m.confirmCancelLabel = uiLabel("Cancel", 0, 0, cancelW, 74, 14, "bold", "0xFFFFFFFF", "center")
    m.confirmCancelBtn.appendChild(m.confirmCancelLabel)
    while m.confirmOkBtn.getChildCount() > 0
        m.confirmOkBtn.removeChildIndex(0)
    end while
    m.confirmOkBtn.translation = [1092 + cancelW + 20, btnY]
    okW = 76 + uiTextWidth(okText, 14, "bold")
    m.confirmOkBg = uiRound(0, 0, okW, 74, 37, "0xB91C1CFF")
    m.confirmOkBtn.appendChild(m.confirmOkBg)
    m.confirmOkLabel = uiLabel(okText, 0, 0, okW, 74, 14, "bold", "0xFFFFFFFF", "center")
    m.confirmOkBtn.appendChild(m.confirmOkLabel)
    paintConfirm()
end sub

sub closeConfirm()
    m.confirmMode = ""
    ' sheet exit: a lone 160 ms fade (AdaptiveTvSheet's
    ' exit); positions snap home first so a close
    ' mid-entrance never leaves the panel part-slid.
    ' The group hides when the flight lands
    ' (anHandleDone "confirmout").
    if m.confirmBase <> invalid
        for each e in m.confirmBase
            anSnap(e.node, "translation", [e.x, e.y])
        end for
    end if
    for each nd in [m.confirmPanel, m.confirmTitle, m.confirmBody, m.confirmCancelBtn, m.confirmOkBtn]
        anFade(nd, 0.0, 160.0, "confirmout")
    end for
    m.top.setFocus(true)
end sub

sub paintConfirm()
    ' dpadFocusable's dress: the focused button is white
    ' with ink words; at rest Cancel is ring-only and the
    ' danger button solid
    if m.confirmOkBg = invalid or m.confirmCancelBg = invalid then return
    if m.confirmFocus = 0
        prSetBg(m.confirmCancelBg, "0xFFFFFFFF")
        m.confirmCancelLabel.color = m.theme.ink
        prSetBg(m.confirmOkBg, "0xB91C1CFF")
        m.confirmOkLabel.color = "0xFFFFFFFF"
    else
        prSetBg(m.confirmCancelBg, "0x00000000")
        m.confirmCancelLabel.color = "0xFFFFFFFF"
        prSetBg(m.confirmOkBg, "0xFFFFFFFF")
        m.confirmOkLabel.color = m.theme.ink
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
' The MiniKeyboard takes focus. The Done/Cancel buttons
' under it are reached by the DetailScreen keyboard
' pattern (see onKeyEvent): a Down the keyboard cannot
' use (its bottom row) bubbles up and moves focus to
' Done, Left/Right walk the two buttons, Up hands
' focus back to the keyboard.

function prTextBox() as dynamic
    if m.kb = invalid then return invalid
    tbox = m.kb.textEditBox
    if tbox = invalid then tbox = m.kb.findNode("textEditBox")
    return tbox
end function

' True while either keyboard button holds focus.
function prKbButtonFocused() as boolean
    if m.kbDoneBtn <> invalid and m.kbDoneBtn.hasFocus() then return true
    if m.kbCancelBtn <> invalid and m.kbCancelBtn.hasFocus() then return true
    return false
end function

' The keyboard buttons' focus dress (DetailScreen's
' dtStyleKbDone, widened to the two buttons): the
' focused button grows slightly and takes its
' focused fill — Done takes AccentLight, Cancel a
' plain white fill with ink words; at rest both sit
' plain (the keyboard shows its own cursor then).
' which is "done", "cancel", or "" when the keyboard
' itself holds focus.
sub prStyleKbButtons(which as string)
    if m.kbDoneBtn <> invalid
        if which = "done"
            m.kbDoneBtn.scaleRotateCenter = [110, 28]
            m.kbDoneBtn.scale = [1.08, 1.08]
            if m.kbDoneBg <> invalid then m.kbDoneBg.color = m.theme.accent_light
        else
            m.kbDoneBtn.scale = [1.0, 1.0]
            if m.kbDoneBg <> invalid then m.kbDoneBg.color = "0xFFFFFFFF"
        end if
    end if
    if m.kbCancelBtn <> invalid
        if which = "cancel"
            m.kbCancelBtn.scaleRotateCenter = [110, 28]
            m.kbCancelBtn.scale = [1.08, 1.08]
            if m.kbCancelBg <> invalid then m.kbCancelBg.color = "0xFFFFFFFF"
            if m.kbCancelLabel <> invalid then m.kbCancelLabel.color = "0x04140AFF"
        else
            m.kbCancelBtn.scale = [1.0, 1.0]
            if m.kbCancelBg <> invalid then m.kbCancelBg.color = "0xFFFFFF1F"
            if m.kbCancelLabel <> invalid then m.kbCancelLabel.color = "0xFFFFFFFF"
        end if
    end if
end sub

sub openKeyboard()
    m.kbOpen = true
    m.kbGroup.visible = true
    tbox = prTextBox()
    if tbox <> invalid
        tbox.text = ""
        tbox.hintText = "Message"
    end if
    if m.kb <> invalid then m.kb.setFocus(true)
    prStyleKbButtons("")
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
    rkPageKey(key, press)
    if not press then return true
    if m.kbOpen
        if key = "back"
            closeKeyboard(false)
            return true
        end if
        if key = "down" and not prKbButtonFocused()
            ' the keyboard node keeps the direction keys
            ' it can use; a Down it cannot (its bottom
            ' row) bubbles up here — move focus to the
            ' Done button explicitly (the DetailScreen
            ' keyboard pattern)
            if m.kbDoneBtn <> invalid
                m.kbDoneBtn.setFocus(true)
                prStyleKbButtons("done")
            end if
            return true
        end if
        if key = "up" and prKbButtonFocused()
            if m.kb <> invalid then m.kb.setFocus(true)
            prStyleKbButtons("")
            return true
        end if
        if key = "right" and m.kbDoneBtn <> invalid and m.kbDoneBtn.hasFocus()
            if m.kbCancelBtn <> invalid
                m.kbCancelBtn.setFocus(true)
                prStyleKbButtons("cancel")
            end if
            return true
        end if
        if key = "left" and m.kbCancelBtn <> invalid and m.kbCancelBtn.hasFocus()
            if m.kbDoneBtn <> invalid
                m.kbDoneBtn.setFocus(true)
                prStyleKbButtons("done")
            end if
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
            if m.confirmFocus = 0 then m.confirmCancelBtn.setFocus(true) else m.confirmOkBtn.setFocus(true)
            return true
        end if
        if key = "OK"
            if m.confirmFocus = 0 then closeConfirm() else actConfirm()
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
