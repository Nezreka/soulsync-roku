' partylogic.brs — pure logic for the watch party surfaces:
' the create flow (title picker + choices) and the party
' room. No SceneGraph, no network: parsing, the party words
' and rules, request bodies and the reaction limiter only, so
' the desktop harness can test it (tests/test_tail.brs).
'
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of the Android code at main
' dece11dcae117ae8aa5eea50adb793068583615a (0.8.4):
'   android/app/.../player/WatchPartyText.kt (WatchPartyText
'     — every label and rule; PartyStartPoints' semantics;
'     ReactionLimiter)
'   android/app/.../player/TvPartyStart.kt (partyCandidates,
'     the create flow's state rules)
'   android/app/.../player/TvPartyRoom.kt (the room's state
'     rules: absorb, the primary action dispatch)
'   android/app/.../player/TvWatchingNow.kt (WatchingNowText
'     .countdown — the port's utPartyStatus already carries
'     its partyStatus form; the bare countdown lives here)
'   android/core/player/.../PlayerModels.kt (WatchParty
'     :1563 and family, ProgressMeta, MobilePartySeed)
'   android/core/player/.../PlayerApiClient.kt
'     (createWatchParty, joinWatchParty, leaveWatchParty,
'     updateWatchPartyState, postWatchPartyChat,
'     deleteWatchParty, fetchShowDetail's use in
'     resolvePartySeed)
' Study: docs/pages/watch-party.md.
'
' DIVERGENCE (hosting): PartyStartPoints is an in-process map
' on Android; the port's shell (MainScene) owns the map and
' hands the room its point as an input field — the remember /
' of / forget RULES below are the Android ones, the storage
' lives in the shell.
'
' DIVERGENCE (lobby music): Android plays the lobby track
' under the room through the shared coordinator. The port's
' player is a pushed screen, not a background coordinator, so
' the room renders the lobby-music line and its mute/shuffle
' controls but plays no audio under the room.
'
' DIVERGENCE (bubbles): Android floats animated emoji bubbles
' up the room's sides. The port shows the latest reaction as
' a transient overlay label (the room screen marks the site).

' ------------------------------------------------------------ the full party parse

function wpParseMember(raw as dynamic) as object
    ' WatchPartyMember {profile_id 0, profile null,
    ' status "joined", ready false, is_host false, you false}.
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    pidF = lnIntField(raw, "profile_id")
    statusF = lnStrField(raw, "status")
    readyF = lnBoolField(raw, "ready")
    hostF = lnBoolField(raw, "is_host")
    youF = lnBoolField(raw, "you")
    if not pidF.ok or not statusF.ok or not readyF.ok or not hostF.ok or not youF.ok then return invalid
    profile = utParseProfileRef(raw.profile)
    if profile = invalid then return invalid
    out = {
        profileId: 0, profile: profile, status: "joined",
        ready: false, isHost: false, you: false
    }
    if pidF.present then out.profileId = pidF.value
    if statusF.present then out.status = statusF.value
    if readyF.present then out.ready = readyF.value
    if hostF.present then out.isHost = hostF.value
    if youF.present then out.you = youF.value
    return out
end function

function wpParseMessage(raw as dynamic) as object
    ' WatchPartyMessage {id 0, profile_id 0, profile null,
    ' kind "chat", body "", created_at 0.0, you false}.
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    idF = lnIntField(raw, "id")
    pidF = lnIntField(raw, "profile_id")
    kindF = lnStrField(raw, "kind")
    bodyF = lnStrField(raw, "body")
    atF = lnDoubleField(raw, "created_at")
    youF = lnBoolField(raw, "you")
    if not idF.ok or not pidF.ok or not kindF.ok or not bodyF.ok or not atF.ok or not youF.ok then return invalid
    profile = utParseProfileRef(raw.profile)
    if profile = invalid then return invalid
    out = {
        id: 0, profileId: 0, profile: profile, kind: "chat",
        body: "", createdAt: 0.0, you: false
    }
    if idF.present then out.id = idF.value
    if pidF.present then out.profileId = pidF.value
    if kindF.present then out.kind = kindF.value
    if bodyF.present then out.body = bodyF.value
    if atF.present then out.createdAt = atF.value
    if youF.present then out.you = youF.value
    return out
end function

function wpParseParty(raw as dynamic) as object
    ' The FULL WatchParty (PlayerModels.kt:1563) — the room's
    ' decode. utParseParty (utilitylogic) is the Watching Now
    ' list's lighter strict parse; this one also carries
    ' members, messages, can_control, majority_ready,
    ' control_mode, the pee break and the full lobby track.
    ' id is the one required field; everything else defaults.
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    idF = lnStrField(raw, "id")
    if not idF.present then return invalid
    hostPidF = lnIntField(raw, "host_profile_id")
    isHostF = lnBoolField(raw, "is_host")
    isMemF = lnBoolField(raw, "is_member")
    canCtlF = lnBoolField(raw, "can_control")
    majF = lnBoolField(raw, "majority_ready")
    titleF = lnStrField(raw, "title")
    typeF = lnStrField(raw, "item_type")
    itemIdF = lnStrField(raw, "item_id")
    statusF = lnStrField(raw, "status")
    schedF = lnDoubleField(raw, "scheduled_for")
    resumeF = lnDoubleField(raw, "resume_at")
    coolF = lnIntField(raw, "pee_cooldown_remaining")
    showF = lnIntField(raw, "show_id")
    modeF = lnStrField(raw, "control_mode")
    posF = lnDoubleField(raw, "position")
    livePosF = lnDoubleField(raw, "live_position")
    nowF = lnDoubleField(raw, "server_now")
    mcF = lnIntField(raw, "member_count")
    rcF = lnIntField(raw, "ready_count")
    if not hostPidF.ok or not isHostF.ok or not isMemF.ok or not canCtlF.ok or not majF.ok or not titleF.ok or not typeF.ok or not itemIdF.ok or not statusF.ok or not schedF.ok or not resumeF.ok or not coolF.ok or not showF.ok or not modeF.ok or not posF.ok or not livePosF.ok or not nowF.ok or not mcF.ok or not rcF.ok then return invalid
    hasHostProfile = raw.DoesExist("host_profile") and raw.host_profile <> invalid
    hostProfile = utParseProfileRef(raw.host_profile)
    if hostProfile = invalid then return invalid
    meta = utParseMetaStrict(raw.meta)
    if meta = invalid then return invalid
    out = {
        id: idF.value, hostProfileId: 0, hasHostProfile: hasHostProfile, hostProfile: hostProfile,
        isHost: false, isMember: false, canControl: false,
        majorityReady: false, title: "Watch Party",
        itemType: "movie", itemId: "", meta: meta,
        hasPeeBreak: false, peeProfileId: 0, hasPeeProfile: false, peeProfile: utParseProfileRef(invalid),
        peeStartedAt: 0.0, peeEndsAt: 0.0,
        hasResumeAt: false, resumeAt: 0.0,
        peeCooldownRemaining: 0, hasShowId: false, showId: 0,
        status: "lobby", hasScheduledFor: false, scheduledFor: 0.0,
        controlMode: "host", position: 0.0, livePosition: 0.0,
        serverNow: 0.0, hasLobbyTrack: false,
        lobbyTrack: { trackId: "", title: "Lobby Music", artist: "", hasAlbumId: false, albumId: 0, artwork: "", hasDurationMs: false, durationMs: 0&, livePosition: 0.0 },
        members: [], memberCount: 0, readyCount: 0, messages: []
    }
    if hostPidF.present then out.hostProfileId = hostPidF.value
    if isHostF.present then out.isHost = isHostF.value
    if isMemF.present then out.isMember = isMemF.value
    if canCtlF.present then out.canControl = canCtlF.value
    if majF.present then out.majorityReady = majF.value
    if titleF.present then out.title = titleF.value
    if typeF.present then out.itemType = typeF.value
    if itemIdF.present then out.itemId = itemIdF.value
    if statusF.present then out.status = statusF.value
    if schedF.present
        out.hasScheduledFor = true
        out.scheduledFor = schedF.value
    end if
    if resumeF.present
        out.hasResumeAt = true
        out.resumeAt = resumeF.value
    end if
    if coolF.present then out.peeCooldownRemaining = coolF.value
    if showF.present
        out.hasShowId = true
        out.showId = showF.value
    end if
    if modeF.present then out.controlMode = modeF.value
    if posF.present then out.position = posF.value
    if livePosF.present then out.livePosition = livePosF.value
    if nowF.present then out.serverNow = nowF.value
    if mcF.present then out.memberCount = mcF.value
    if rcF.present then out.readyCount = rcF.value
    if raw.DoesExist("pee_break") and raw.pee_break <> invalid
        pb = raw.pee_break
        if rkType(pb) <> "roAssociativeArray" then return invalid
        pbPid = lnIntField(pb, "profile_id")
        pbStart = lnDoubleField(pb, "started_at")
        pbEnd = lnDoubleField(pb, "ends_at")
        if not pbPid.ok or not pbStart.ok or not pbEnd.ok then return invalid
        pbProfile = utParseProfileRef(pb.profile)
        if pbProfile = invalid then return invalid
        out.hasPeeBreak = true
        if pbPid.present then out.peeProfileId = pbPid.value
        out.hasPeeProfile = pb.DoesExist("profile") and pb.profile <> invalid
        out.peeProfile = pbProfile
        if pbStart.present then out.peeStartedAt = pbStart.value
        if pbEnd.present then out.peeEndsAt = pbEnd.value
    end if
    if raw.DoesExist("lobby_track") and raw.lobby_track <> invalid
        lt = raw.lobby_track
        if rkType(lt) <> "roAssociativeArray" then return invalid
        ltId = lnStrField(lt, "track_id")
        ltTitle = lnStrField(lt, "title")
        ltArtist = lnStrField(lt, "artist")
        ltAlbum = lnIntField(lt, "album_id")
        ltArt = lnStrField(lt, "artwork")
        ltLive = lnDoubleField(lt, "live_position")
        if not ltId.ok or not ltTitle.ok or not ltArtist.ok or not ltAlbum.ok or not ltArt.ok or not ltLive.ok then return invalid
        durMs = 0&
        hasDur = false
        if lt.DoesExist("duration_ms") and lt.duration_ms <> invalid
            dv = lt.duration_ms
            dt = rkType(dv)
            if dt = "Integer"
                durMs = dv * 1&
                hasDur = true
            else if dt = "LongInteger"
                durMs = dv
                hasDur = true
            else
                return invalid
            end if
        end if
        out.hasLobbyTrack = true
        if ltId.present then out.lobbyTrack.trackId = ltId.value
        if ltTitle.present then out.lobbyTrack.title = ltTitle.value
        if ltArtist.present then out.lobbyTrack.artist = ltArtist.value
        if ltAlbum.present
            out.lobbyTrack.hasAlbumId = true
            out.lobbyTrack.albumId = ltAlbum.value
        end if
        if ltArt.present then out.lobbyTrack.artwork = ltArt.value
        out.lobbyTrack.hasDurationMs = hasDur
        out.lobbyTrack.durationMs = durMs
        if ltLive.present then out.lobbyTrack.livePosition = ltLive.value
    end if
    if raw.DoesExist("members") and raw.members <> invalid
        if rkType(raw.members) <> "roArray" then return invalid
        for each mraw in raw.members
            mem = wpParseMember(mraw)
            if mem = invalid then return invalid
            out.members.Push(mem)
        end for
    end if
    if raw.DoesExist("messages") and raw.messages <> invalid
        if rkType(raw.messages) <> "roArray" then return invalid
        for each graw in raw.messages
            msg = wpParseMessage(graw)
            if msg = invalid then return invalid
            out.messages.Push(msg)
        end for
    end if
    return out
end function

function wpParsePartyEnvelope(data as dynamic) as object
    ' fetchWatchParty / the state calls decode the {party}
    ' envelope; a missing party fails the decode.
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    if not data.DoesExist("party") then return invalid
    return wpParseParty(data.party)
end function

function wpParseMessageEnvelope(data as dynamic) as object
    ' postWatchPartyChat decodes {message}.
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    if not data.DoesExist("message") then return invalid
    return wpParseMessage(data.message)
end function

' ------------------------------------------------------------ WatchPartyText: labels and rules

function wpClock(sec as double) as string
    ' WatchPartyText.clock = WatchingNowText.clock (the
    ' port's utWatchClock).
    return utWatchClock(sec)
end function

function wpWhenLabel(hasMin as boolean, mins as integer) as string
    ' whenLabel: null -> "Now"; < 60 -> "In N min"; 60 ->
    ' "In 1 hour"; whole hours -> "In N hours"; else
    ' "In H h M min".
    if not hasMin then return "Now"
    if mins < 60 then return "In " + iplIntStr(mins) + " min"
    if mins = 60 then return "In 1 hour"
    if mins mod 60 = 0 then return "In " + iplIntStr(mins \ 60) + " hours"
    return "In " + iplIntStr(mins \ 60) + " h " + iplIntStr(mins mod 60) + " min"
end function

function wpControlLabel(mode as string) as string
    if mode = "everyone" then return "Anyone controls"
    return "Host controls"
end function

function wpCreateLabel(hasSchedule as boolean, creating as boolean) as string
    if creating then return "Opening…"
    if not hasSchedule then return "Open the lobby"
    return "Schedule it"
end function

function wpCreateNote(hasSchedule as boolean) as string
    if not hasSchedule then return "Opens a waiting room now. Anyone in the house can join it from Watching Now."
    return "Everyone who can watch this gets an invite."
end function

function wpFromHereLabel(sec as double) as string
    return "Where you left off (" + wpClock(sec) + ")"
end function

function wpStartPoint(hasPos as boolean, posSec as double, finished as boolean) as double
    ' startPoint: the position when it exists, the title is
    ' not finished, and it is at least 30 seconds in; -1 for
    ' Android's null.
    if hasPos and not finished and posSec >= 30.0 then return posSec * 1#
    return -1#
end function

function wpCanStart(p as object) as boolean
    ' canStart: the host, anyone-controls, or a ready
    ' majority of two or more.
    majority = p.majorityReady or (p.memberCount > 0 and p.readyCount * 2 > p.memberCount)
    return p.isHost or p.canControl or (p.memberCount > 1 and majority)
end function

function wpIsLobby(status as string) as boolean
    return status = "lobby" or status = "scheduled"
end function

function wpIsLive(status as string) as boolean
    return status = "playing" or status = "paused"
end function

function wpCountdown(hasAt as boolean, atSec as double, nowSec as double) as string
    ' WatchingNowText.countdown: no time -> "Scheduled";
    ' whole minutes until it starts.
    if not hasAt then return "Scheduled"
    mins = int((atSec - nowSec) / 60.0)
    if mins <= 0 then return "Starting now"
    if mins < 60 then return "Starts in " + iplIntStr(mins) + " min"
    return "Starts in " + iplIntStr(mins \ 60) + " h " + iplIntStr(mins mod 60) + " min"
end function

function wpRoomHeadline(p as object, nowSec as double, breakName as string) as string
    ' roomHeadline: the room's big line.
    if p.status = "scheduled" then return wpCountdown(p.hasScheduledFor, p.scheduledFor, nowSec)
    if p.status = "playing" then return "Playing now at " + wpClock(p.livePosition)
    if p.status = "paused"
        if breakName <> "" then return breakName + " is on a break"
        return "Paused at " + wpClock(p.livePosition)
    end if
    if p.status = "ended" then return "This party has ended"
    if p.memberCount <= 1 then return "Waiting for others to join"
    if p.readyCount >= p.memberCount then return "Everyone's ready"
    return iplIntStr(p.readyCount) + " of " + iplIntStr(p.memberCount) + " ready"
end function

function wpRoomHint(p as object, canStart as boolean) as string
    ' roomHint: the line under the headline; "" for
    ' Android's null.
    if wpIsLobby(p.status) and canStart and p.memberCount <= 1 then return "Start now, or wait for people to join from Watching Now."
    if wpIsLobby(p.status) and canStart then return "Start whenever you like. Everyone here jumps in together."
    if wpIsLobby(p.status) then return "It starts when the host does, or once most of the room is ready."
    if p.status = "paused" then return "Anyone can pause. Resuming counts everyone down from 5."
    return ""
end function

function wpPrimary(p as object, canStart as boolean, meReady as boolean, onMyBreak as boolean) as string
    ' primary: the one thing OK does when the room opens.
    if onMyBreak then return "back_from_break"
    if wpIsLive(p.status) then return "join"
    if p.status = "scheduled" and canStart then return "wait_scheduled"
    if wpIsLobby(p.status) and canStart then return "start"
    if wpIsLobby(p.status) and not meReady then return "ready"
    if wpIsLobby(p.status) then return "unready"
    return "close"
end function

function wpPrimaryLabel(primary as string, hasStartAt as boolean, startAtSec as double, p as object, nowSec as double) as string
    if primary = "start"
        if hasStartAt then return "Start for everyone at " + wpClock(startAtSec)
        return "Start for everyone"
    end if
    if primary = "wait_scheduled" then return wpCountdown(p.hasScheduledFor, p.scheduledFor, nowSec)
    if primary = "ready" then return "I'm ready"
    if primary = "unready" then return "Not ready yet"
    if primary = "join" then return "Join at " + wpClock(p.livePosition)
    if primary = "back_from_break" then return "I'm back, resume"
    return "Close"
end function

function wpMemberState(ready as boolean, status as string, isHost as boolean, onBreak as boolean) as string
    state = "Not ready yet"
    if onBreak
        state = "On a break"
    else if status = "rsvp" and not ready
        state = "Coming"
    else if ready
        state = "Ready"
    end if
    if isHost then return "Host · " + state
    return state
end function

function wpMemberName(name as string, you as boolean) as string
    n = name
    if hmTrim(n) = "" then n = "Someone"
    if you then return n + " (you)"
    return n
end function

function wpBreakLabel(cooldownSec as integer, breakActive as boolean) as string
    if breakActive then return "Break in progress"
    if cooldownSec > 0 then return "Break again in " + iplIntStr((cooldownSec + 59) \ 60) + " min"
    return "Take a 5-min break"
end function

function wpBreakEnabled(cooldownSec as integer, breakActive as boolean) as boolean
    return cooldownSec <= 0 and not breakActive
end function

function wpPauseButton(p as object, breakName as string, onMyBreak as boolean) as object
    ' pauseButton: {label, enabled} — anyone pauses;
    ' resuming is the host's, an anyone-room's, or the
    ' break-callers'.
    if p.status = "playing" then return { label: "Pause for everyone", enabled: true }
    if onMyBreak then return { label: "I'm back, resume", enabled: true }
    if p.isHost or p.canControl then return { label: "Resume for everyone", enabled: true }
    if breakName <> "" then return { label: "Waiting for " + breakName, enabled: false }
    return { label: "The host resumes", enabled: false }
end function

function wpStartAsksFirst(isHost as boolean, status as string, wasScheduled as boolean) as boolean
    return (not isHost) or status = "scheduled" or wasScheduled
end function

function wpRefocusMain(firstLanding as boolean, mainHadFocus as boolean, msSinceOwnPress as longinteger) as boolean
    ' refocusMain: land on open, when the main button held
    ' focus, or just after this device's own press — never
    ' because the room changed under someone.
    if firstLanding then return true
    if mainHadFocus then return true
    return msSinceOwnPress >= 0& and msSinceOwnPress <= 3000&
end function

function wpAcceptPoll(lastAbsorbed as integer, seq as integer) as boolean
    ' The room's poll guard: Android polls sequentially
    ' (one refresh at a time), so a party answer is
    ' absorbed only when it is newer than every answer
    ' absorbed before it. An older answer landing late
    ' is dropped, never rewinding the room.
    return seq > lastAbsorbed
end function

function wpReactionRowId(half as integer) as string
    ' The room's two reaction rows carry distinct ids,
    ' told apart by position, so focus restore lands on
    ' the half that held focus (both rows are rebuilt
    ' on every poll absorb).
    return "reactions-" + iplIntStr(half)
end function

function wpTileRowId(rowIdx as integer) as string
    ' The party picker's tile rows, told apart by
    ' position for focus restore.
    return "tiles-" + iplIntStr(rowIdx)
end function

function wpReactions() as object
    ' REACTIONS: the six, emoji + the word a remote reads.
    return [
        { emoji: "🍿", word: "Popcorn" },
        { emoji: "🔥", word: "Fire" },
        { emoji: "😂", word: "Haha" },
        { emoji: "😮", word: "Wow" },
        { emoji: "👏", word: "Clap" },
        { emoji: "❤️", word: "Love" }
    ]
end function

function wpReactionTry(state as object, nowMs as longinteger) as object
    ' ReactionLimiter.tryReact over a plain state AA
    ' {times: [ms], coolUntil: ms}: five reactions in four
    ' seconds, then a 2.8 second cooldown. Returns
    ' {state, ok} — the state rides back either way (a
    ' refused try can still set the cooldown).
    times = []
    for each t in state.times
        times.Push(t)
    end for
    coolUntil = state.coolUntil
    if nowMs < coolUntil then return { state: { times: times, coolUntil: coolUntil }, ok: false }
    kept = []
    for each t in times
        if nowMs - t < 4000& then kept.Push(t)
    end for
    if kept.Count() >= 5
        return { state: { times: kept, coolUntil: nowMs + 2800& }, ok: false }
    end if
    kept.Push(nowMs)
    return { state: { times: kept, coolUntil: coolUntil }, ok: true }
end function

function wpBubbleFor(msg as object, seenReady as boolean, alreadySeen as boolean) as boolean
    ' absorb's bubble rule: only messages arriving after
    ' the first absorb, only reactions — or a non-system
    ' note whose body starts with the toilet emoji (the
    ' pee-break call); never system notes.
    if alreadySeen or not seenReady then return false
    if msg.kind = "reaction" then return true
    body = hmTrim(msg.body)
    if msg.kind <> "system" and left(body, 2) = "🚽" then return true
    return false
end function

' ------------------------------------------------------------ seeds: candidates and episode resolution

function wpPartyTypes() as object
    ' PARTY_TYPES: what the server plays in a party.
    return { movie: true, episode: true, youtube: true }
end function

function wpSeed(itemType as string, itemId as string, title as string, subtitle as string, artwork as string, backdrop as string, hasShowId as boolean, showId as integer, hasStartAt as boolean, startAtSec as double) as object
    ' MobilePartySeed's shape in the port: nullable fields
    ' ride as has-flags (subtitle/artwork/backdrop ride ""
    ' when absent; the create body omits nothing Android
    ' would send — see wpCreateBody's meta rule).
    return {
        itemType: itemType, itemId: itemId, title: title,
        hasSubtitle: subtitle <> "", subtitle: subtitle,
        hasArtwork: artwork <> "", artwork: artwork,
        hasBackdrop: backdrop <> "", backdrop: backdrop,
        hasShowId: hasShowId, showId: showId,
        hasStartAt: hasStartAt, startAtSec: startAtSec
    }
end function

function wpPartyCandidates(catalog as object, query as string, base as string) as object
    ' partyCandidates(catalog, query, movieLimit = 120,
    ' totalLimit = 240, showsAsShows = true) over the port's
    ' hmDecodeCatalog shape: movies first (title contains
    ' the trimmed, lowercased query), then shows AS
    ' THEMSELVES (the TV face resolves a show to its episode
    ' when picked). Artwork paths ride unresolved; the
    ' screen resolves them against the base.
    out = []
    if catalog = invalid then return out
    q = lcase(hmTrim(query))
    for each mv in catalog.movies
        for __onceP1 = 0 to 0
        if q <> "" and instr(1, lcase(mv.title), q) = 0 then exit for
        subt = ""
        if mv.year > 0 then subt = iplIntStr(mv.year)
        art = ""
        if mv.hasPoster then art = "/api/video/poster/movie/" + iplIntStr(mv.id) + "?w=342"
        back = ""
        if mv.hasBackdrop then back = "/api/video/backdrop/movie/" + iplIntStr(mv.id) + "?w=1280"
        out.Push(wpSeed("movie", mv.idStr, mv.title, subt, art, back, false, 0, false, 0.0))
        end for
        if out.Count() >= 120 then exit for
    end for
    for each sh in catalog.shows
        for __onceP2 = 0 to 0
        if q <> "" and instr(1, lcase(sh.title), q) = 0 then exit for
        art = ""
        if sh.hasPoster then art = "/api/video/poster/show/" + iplIntStr(sh.id) + "?w=342"
        back = ""
        if sh.hasBackdrop then back = "/api/video/backdrop/show/" + iplIntStr(sh.id) + "?w=1280"
        out.Push(wpSeed("show", sh.idStr, sh.title, "Show", art, back, true, sh.id, false, 0.0))
        end for
        if out.Count() >= 240 then exit for
    end for
    return out
end function

function wpEpisodeSeed(detail as object, baseSeed as object) as object
    ' episodeSeed over the port's vdParseShowDetail shape:
    ' with a next-up, the pick is the next-up's own season /
    ' episode numbers and id (its title rides only when the
    ' episode is among the owned ones); without one, the
    ' first owned episode — seasons ordered with season 0
    ' last (vdOrderedSeasons), episodes owned-only sorted
    ' by number. Returns invalid when there is nothing to
    ' pick (Android's null).
    if detail = invalid then return invalid
    owned = []
    for each s in vdOrderedSeasons(detail.seasons)
        eps = []
        for each ep in s.episodes
            if ep.owned then eps.Push(ep)
        end for
        ' episodes sorted by episodeNumber (stable)
        sorted = eps
        for i = 1 to sorted.Count() - 1
            j = i
            while j > 0 and sorted[j - 1].episodeNumber > sorted[j].episodeNumber
                tmp = sorted[j - 1]
                sorted[j - 1] = sorted[j]
                sorted[j] = tmp
                j = j - 1
            end while
        end for
        for each ep in sorted
            owned.Push({ seasonNumber: s.seasonNumber, episode: ep })
        end for
    end for
    nu = detail.nextUp
    pickSeason = -1
    pickEpNum = -1
    pickId = 0
    pickTitle = ""
    hasPick = false
    if nu <> invalid and nu.episodeId <> 0
        pickSeason = nu.seasonNumber
        pickEpNum = nu.episodeNumber
        pickId = nu.episodeId
        hasPick = true
        for each o in owned
            if o.episode.id = nu.episodeId
                pickTitle = o.episode.title
                exit for
            end if
        end for
    else if owned.Count() > 0
        pickSeason = owned[0].seasonNumber
        pickEpNum = owned[0].episode.episodeNumber
        pickId = owned[0].episode.id
        pickTitle = owned[0].episode.title
        hasPick = true
    end if
    if not hasPick then return invalid
    code = "S" + iplIntStr(pickSeason) + " E" + iplIntStr(pickEpNum)
    subtitle = code
    if hmTrim(pickTitle) <> "" then subtitle = code + " · " + pickTitle
    startAt = -1.0
    if nu <> invalid and nu.resume and nu.episodeId = pickId
        startAt = wpStartPoint(true, nu.viewOffsetMs / 1000.0, false)
    end if
    if startAt < 0 and baseSeed.hasStartAt then startAt = baseSeed.startAtSec
    out = wpSeed("episode", iplIntStr(pickId), detail.title + " · " + code, subtitle, baseSeed.artwork, baseSeed.backdrop, true, detail.id, startAt >= 0, startAt)
    out.hasSubtitle = true
    return out
end function

' ------------------------------------------------------------ request bodies (PlayerApiClient)

function wpMetaJson(seed as object) as string
    ' The create call's meta: ProgressMeta(title, subtitle,
    ' artwork, backdrop) serialized by the client's Json —
    ' every ProgressMeta field rides, unset ones as null, in
    ' declaration order (title, subtitle, artwork, backdrop,
    ' href, parent_id, parent_title, start_at).
    t = "null"
    if seed.title <> "" then t = vxEscapeJsonString(seed.title)
    s = "null"
    if seed.hasSubtitle then s = vxEscapeJsonString(seed.subtitle)
    a = "null"
    if seed.hasArtwork then a = vxEscapeJsonString(seed.artwork)
    b = "null"
    if seed.hasBackdrop then b = vxEscapeJsonString(seed.backdrop)
    sa = "null"
    if seed.hasStartAt then sa = wpNumText(seed.startAtSec)
    return "{""title"":" + t + ",""subtitle"":" + s + ",""artwork"":" + a + ",""backdrop"":" + b + ",""href"":null,""parent_id"":null,""parent_title"":null,""start_at"":" + sa + "}"
end function

function wpNumText(x as double) as string
    ' A JSON number the way Kotlin's JsonPrimitive(Double)
    ' writes it: whole values keep a trailing .0.
    if x = int(x) then return iplIntStr(int(x)) + ".0"
    s = str(x)
    return hmTrim(s)
end function

function wpCreateBody(name as string, seed as object, hasSchedule as boolean, scheduledForSec as longinteger, mode as string, lobbyMusic as boolean, fromHere as boolean) as string
    ' createWatchParty's buildJsonObject, in its field
    ' order: title, item_type, item_id, meta, show_id (when
    ' set), scheduled_for (when scheduled), control_mode,
    ' lobby_music, start_at (only when the seed carries one,
    ' fromHere is on, and it is > 0). The title is the
    ' trimmed name, blank -> the seed title (the composable
    ' applies that before the call).
    title = hmTrim(name)
    if title = "" then title = seed.title
    body = "{""title"":" + vxEscapeJsonString(title)
    body = body + ",""item_type"":" + vxEscapeJsonString(seed.itemType)
    body = body + ",""item_id"":" + vxEscapeJsonString(seed.itemId)
    body = body + ",""meta"":" + wpMetaJson(seed)
    if seed.hasShowId then body = body + ",""show_id"":" + iplIntStr(seed.showId)
    if hasSchedule then body = body + ",""scheduled_for"":" + iplIntStr(int(scheduledForSec))
    body = body + ",""control_mode"":" + vxEscapeJsonString(mode)
    if lobbyMusic then body = body + ",""lobby_music"":true" else body = body + ",""lobby_music"":false"
    if seed.hasStartAt and fromHere and seed.startAtSec > 0 then body = body + ",""start_at"":" + wpNumText(seed.startAtSec)
    return body + "}"
end function

function wpJoinBody(hasReady as boolean, ready as boolean, rsvp as boolean) as string
    ' joinWatchParty: ready only when set, rsvp always.
    body = "{"
    if hasReady
        if ready then body = body + """ready"":true," else body = body + """ready"":false,"
    end if
    if rsvp then body = body + """rsvp"":true}" else body = body + """rsvp"":false}"
    return body
end function

function wpStateBody(action as string, hasPosition as boolean, positionSec as double, shuffleLobby as boolean) as string
    ' updateWatchPartyState: action when set, position when
    ' set, shuffle_lobby_music only when true.
    parts = []
    if action <> "" then parts.Push("""action"":" + vxEscapeJsonString(action))
    if hasPosition then parts.Push("""position"":" + wpNumText(positionSec))
    if shuffleLobby then parts.Push("""shuffle_lobby_music"":true")
    body = "{"
    first = true
    for each pt in parts
        if not first then body = body + ","
        first = false
        body = body + pt
    end for
    return body + "}"
end function

function wpChatBody(kind as string, text as string) as string
    return "{""kind"":" + vxEscapeJsonString(kind) + ",""body"":" + vxEscapeJsonString(text) + "}"
end function

function wpPartyPath(partyId as string) as string
    ' The party endpoints encode the id (encodeSeg =
    ' java.net.URLEncoder — the port's lnFormEncode).
    return "/api/player/parties/" + lnFormEncode(partyId)
end function

' ------------------------------------------------------------ the room's play hand-off

function wpPartyPlayable(p as object, base as string) as object
    ' partyPlayable: the room's launch hand-off in the
    ' port's playRequest shape. Artwork: the meta backdrop,
    ' else the meta artwork, else the item's own art
    ' (backdrop preferred) — resolved against the base.
    ' resumeMs = livePosition * 1000 clamped at 0; the
    ' partyId rides so the player treats it as a party item
    ' (play as given: no ask, no chip, no hold).
    ' the subtitle's host words: the profile's name
    ' verbatim when a profile rides, "Host" only when none
    ' does (partyPlayable's ?: rule — no blank check)
    hostName = "Host"
    if p.hasHostProfile then hostName = p.hostProfile.name
    art = ""
    if p.meta.backdrop <> "" then art = p.meta.backdrop else art = p.meta.artwork
    if art = ""
        ' PlayerArtwork.forItem(preferBackdrop = true) at
        ' its default widths: movie/show backdrops at 780,
        ' an episode's still at 500, a YouTube thumb, a home
        ' video's thumb; anything else has no fallback
        iid = val(p.itemId)
        if p.itemType = "movie"
            art = hmMovieBackdropW(base, iid, 780)
        else if p.itemType = "show"
            art = hmShowBackdropW(base, iid, 780)
        else if p.itemType = "episode"
            art = base + "/api/video/poster/episode/" + iplIntStr(iid) + "?w=500"
        else if p.itemType = "youtube"
            art = "https://i.ytimg.com/vi/" + p.itemId + "/mqdefault.jpg"
        else if p.itemType = "home"
            art = base + "/api/player/home/thumb/" + lnFormEncode(p.itemId)
        end if
    else
        art = hmResolveArtwork(base, art)
    end if
    resumeMs = int(p.livePosition * 1000.0)
    if resumeMs < 0 then resumeMs = 0
    return {
        itemType: p.itemType, itemId: p.itemId, title: p.title,
        subtitle: "Watch Party · " + hostName,
        artwork: art, streamUrl: hmStreamUrl(base, p.itemType, p.itemId),
        resumeMs: resumeMs * 1&, durationMs: 0&,
        parentId: "", partyId: p.id, part: "",
        startIntent: "watch", isVideo: true
    }
end function

function wpMe(p as object) as object
    ' The members list's "you" entry, or invalid.
    for each mem in p.members
        if mem.you then return mem
    end for
    return invalid
end function

function wpOnMyBreak(p as object) as boolean
    if not p.hasPeeBreak then return false
    me = wpMe(p)
    if me = invalid then return false
    return me.profileId = p.peeProfileId
end function

function wpBreakName(p as object) as string
    ' The break caller's name for roomHeadline /
    ' pauseButton: the pee break's profile name verbatim;
    ' "" (Android's null) when there is no break or the
    ' break carries no profile.
    if not p.hasPeeBreak or not p.hasPeeProfile then return ""
    return p.peeProfile.name
end function

function wpHostLine(p as object) as string
    ' The room subline's hosted-by words: "you" for the
    ' host, the profile's name verbatim when one rides,
    ' "someone" only when no profile does.
    if p.isHost then return "Hosted by you"
    if p.hasHostProfile then return "Hosted by " + p.hostProfile.name
    return "Hosted by someone"
end function

function wpSubline(p as object) as string
    ' The room's subline: the meta subtitle (when not blank
    ' and not contained in the title) + the hosted-by words,
    ' joined with " · ".
    parts = []
    ms = p.meta.subtitle
    if hmTrim(ms) <> "" and instr(1, p.title, ms) = 0 then parts.Push(ms)
    parts.Push(wpHostLine(p))
    out = ""
    first = true
    for each pt in parts
        if not first then out = out + " · "
        first = false
        out = out + pt
    end for
    return out
end function

function wpEyebrow(p as object) as string
    if p.status = "scheduled" then return "SCHEDULED WATCH PARTY"
    if p.status = "playing" then return "● LIVE WATCH PARTY"
    if p.status = "paused" then return "WATCH PARTY · PAUSED"
    return "WATCH PARTY · WAITING ROOM"
end function

function wpLobbyMusicLine(p as object) as string
    ' The state card's lobby line (lobby + a lobby track):
    ' "♪ Lobby music: <title>" + " · <artist>" when the
    ' artist is non-blank. "" when it does not apply.
    if not p.hasLobbyTrack or not wpIsLobby(p.status) then return ""
    line = "♪ Lobby music: " + p.lobbyTrack.title
    if hmTrim(p.lobbyTrack.artist) <> "" then line = line + " · " + p.lobbyTrack.artist
    return line
end function

function wpChatLines(p as object) as object
    ' The side panel's chat: messages with kind !=
    ' "reaction", the last five, oldest first, each
    ' {name, body} (the sender's memberName words).
    picked = []
    for each msg in p.messages
        if msg.kind <> "reaction" then picked.Push(msg)
    end for
    start = picked.Count() - 5
    if start < 0 then start = 0
    out = []
    for i = start to picked.Count() - 1
        msg = picked[i]
        ' PartyChatLine's sender: the profile's name
        ' verbatim (the parse's default already reads
        ' "Someone" when no profile rides)
        out.Push({ name: msg.profile.name, body: msg.body, system: msg.kind = "system" })
    end for
    return out
end function
