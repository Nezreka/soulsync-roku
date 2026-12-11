' PlayerScreen.brs — the playback screen.
'
' TRANSLATION (method rule, Dec 10, 2026): a direct
' translation of the Android sources at Android main
' dece11dcae117ae8aa5eea50adb793068583615a (0.8.4):
'   - core/player ResumeRules.kt + VideoUpNext.kt +
'     VideoPrevious.kt and app/player PlaybackCoordinator.kt:
'     the engine (translated as data in
'     source/player/playerlogic.brs; this screen is its
'     driver — queues, starts, saves, presence).
'   - app/player VideoPlayerOverlay.kt: the video face —
'     the playable decision at load, the 400 ms loop (8 s
'     presence, 30 s / on-pause progress saves, the 92%
'     mid-play watched mark), the HUD (5 s auto-hide on TV),
'     ±10 s skips ("+10s »" / "« -10s"), Back = sheet, then
'     HUD, then close.
'   - app/player TvMusicNowPlaying.kt +
'     AudioNowPlayingSheet.kt: the audio face — cover,
'     Up next, the Resumed-at chip, the transport row
'     (Shuffle / Previous / Play-Pause / Next / Repeat /
'     More), the More actions.
'   - app/player ResumeControls.kt: the Resume / Start over
'     ask sheet ("You're partway through").
'   - app/player EqualizerUi.kt: the Equalizer panel (the
'     More list's Equalizer row; the same sheet the Player
'     Settings row opens).
' Studies: docs/pages/player.md, docs/pages/audio-player.md.
'
' DIVERGENCE (marked): one SceneGraph Video node plays both
' faces. Android splits a MediaController service (audio)
' from the overlay's ExoPlayer (video); Roku has no
' background playback service and no queue-capable audio
' node, so the queue lives here and leaving the screen
' stops audio (the pause-save still runs) where Android's
' sheet closes over continuing music.
' The stream contract (server dev c3c182da, player.md
' §3.1): playable's addresses have signed token twins, so
' a conversion plays through stream_url like anything
' else — the token-transcode address when the server
' converts, the token-stream address when it doesn't.
' A converted stream seeks through its /start twin
' (start + node position is the real position), track
' picks on a conversion reload through
' stream_transcode_url, and a direct-play error falls
' back to stream_fallback_url once. An earlier build
' played the original file even when the answer said
' convert, because the converter's addresses were
' header-auth only then; the signed twins retired that.
' DIVERGENCE (marked): no playback-speed control (the
' Video node has no rate), no audio sync (the transcode
' delay machinery), no minimize / PiP (Back
' closes with the close save), no cast, no downloads /
' offline copies, no skip intro / credits, no rate prompts,
' no lyrics / visualizer / crossfade on the audio face, no
' live-guide channel surfing inside the player (Android's
' onSurfChannel steps +/-1 through the guide's channel
' list; the port's tune hand-off carries ONE channel's
' session and no channel list, so there is nothing to surf
' to) or queue refill inside the player (the guide hands
' its queue at tune time), party
' items play as given without party state sync (the party
' room is its own milestone).
' DIVERGENCE (marked): the saved-point lookup at a start
' rides ApiTask's 10 s deadline, not Android's 1.5 s
' withTimeoutOrNull shrug; a slow server delays the start
' (the loading face shows) where Android starts at 0.
' DIVERGENCE (marked): the sleep timer's last-10 s volume
' fade cannot run (the Video node has no volume control);
' the stop itself is on time. The sleep options cycle in
' the More list (Off / 15 / 30 / 45 / 60 minutes / End of
' this item) — the coordinator's two modes, a port surface
' in place of Android's sheet.
' DIVERGENCE (marked): the Equalizer edits the same device
' prefs with the same words, but Roku offers no audio DSP,
' so the shaping cannot take effect on playback (see
' docs/pages/audio-player.md §5).
' DIVERGENCE (marked): holding Left/Right on the seek bar
' steps 10 s per key press; Android grows the step to 30 s
' after three key repeats, and Roku key events carry no
' repeat count.

sub init()
    root = m.top.findNode("video")
    m.video = root
    m.audioFace = m.top.findNode("audioFace")
    m.audioBg = m.top.findNode("audioBg")
    m.audioArt = m.top.findNode("audioArt")
    m.audioTitle = m.top.findNode("audioTitle")
    m.audioSubtitle = m.top.findNode("audioSubtitle")
    m.audioChips = m.top.findNode("audioChips")
    m.audioChip = m.top.findNode("audioChip")
    m.audioQueueGroup = m.top.findNode("audioQueueGroup")
    m.audioPos = m.top.findNode("audioPos")
    m.audioSeekFill = m.top.findNode("audioSeekFill")
    m.audioDur = m.top.findNode("audioDur")
    m.audioButtons = m.top.findNode("audioButtons")
    m.hudGroup = m.top.findNode("hudGroup")
    m.vidTitle = m.top.findNode("vidTitle")
    m.vidSub = m.top.findNode("vidSub")
    m.vidPos = m.top.findNode("vidPos")
    m.vidSeekFill = m.top.findNode("vidSeekFill")
    m.vidSeekFocus = m.top.findNode("vidSeekFocus")
    m.vidDur = m.top.findNode("vidDur")
    m.vidButtons = m.top.findNode("vidButtons")
    m.chipLabel = m.top.findNode("chipLabel")
    m.upNextGroup = m.top.findNode("upNextGroup")
    m.upNextHead = m.top.findNode("upNextHead")
    m.upNextTitle = m.top.findNode("upNextTitle")
    m.upNextSub = m.top.findNode("upNextSub")
    m.centerLabel = m.top.findNode("centerLabel")
    m.loadingLabel = m.top.findNode("loadingLabel")
    m.panelGroup = m.top.findNode("panelGroup")
    m.panelTitle = m.top.findNode("panelTitle")
    m.panelRows = m.top.findNode("panelRows")
    m.askGroup = m.top.findNode("askGroup")
    m.askTitle = m.top.findNode("askTitle")
    m.askButtons = m.top.findNode("askButtons")
    m.choiceGroup = m.top.findNode("choiceGroup")
    m.choiceTitle = m.top.findNode("choiceTitle")
    m.choiceMessage = m.top.findNode("choiceMessage")
    m.choiceNote = m.top.findNode("choiceNote")
    m.choiceButtons = m.top.findNode("choiceButtons")
    m.stillGroup = m.top.findNode("stillGroup")
    m.stillButtons = m.top.findNode("stillButtons")
    m.tickTimer = m.top.findNode("tickTimer")
    m.hudTimer = m.top.findNode("hudTimer")

    m.theme = thDefaultTheme()
    m.baseUrl = ""
    m.sessionId = ""
    m.revoked = false
    m.attempt = 0

    ' engine state (PlaybackCoordinator's fields)
    m.queue = []
    m.qIndex = 0
    m.order = []
    m.orderPos = 0
    m.history = []
    m.cur = invalid
    m.holds = {}
    m.autoRun = 0
    m.shuffleOn = false
    m.repeatMode = "off"
    m.settings = { autoplay_next: true, still_watching_after: 3, ask_resume: invalid }

    ' per-item state
    m.playing = false
    m.posMs = 0&
    m.durMs = 0&
    m.lastBeatMs = 0&
    m.lastSaveMs = 0&
    m.wasPlaying = false
    m.watchedMarked = false
    m.retried = false
    m.ended = false
    m.loading = false
    m.pendingSeekMs = 0&
    m.startedAtMs = 0&
    m.liveBeatMs = 0&
    m.liveWait = invalid

    ' the stream contract's per-item state (reset in
    ' launch): how the loaded address plays, and the
    ' playable answer's other addresses
    m.capsQuery = ""
    m.playKind = "direct" ' "direct" | "transcode"
    m.streamBaseUrl = "" ' the loaded token address, no &t=
    m.transStartSec = 0.0 ' a conversion's clock offset
    m.transcodeUrl = "" ' stream_transcode_url, resolved
    m.serverHls = false ' playable said token_transcode_hls
    m.convHls = false ' the loaded address is the converter's HLS
    m.fallbackUrl = "" ' stream_fallback_url, resolved
    m.fallbackUsed = false
    m.playableFetchedMs = 0& ' when the answer in hand arrived
    m.tcAudio = -1 ' the conversion's picked audio (-1 default)
    m.tcBurn = -1 ' the conversion's burned subtitle (-1 none)
    m.tcSeek = invalid ' a /start call in flight
    m.confirmAnswer = "" ' the 4K answer given for this item ("" = not asked)
    m.choice = invalid ' the 4K sheet's state while it is up
    m.caps = invalid ' the caps AA behind capsQuery (the 4K default pick reads it)
    m.streamMime = "" ' the playable answer's mime (the node's StreamFormat)
    m.durEstimate = false ' durMs is a conversion estimate, not a real duration
    m.serverAudio = [] ' the file's audio tracks, from the server (a conversion's sheet)
    m.serverSubs = [] ' the file's subtitle tracks, from the server
    m.serverTracksLoaded = false
    m.tracksKey = "" ' the item the server tracks in hand belong to
    m.startAuto = false ' the current launch came from autoplay

    ' start pipeline state
    m.pendingStart = invalid
    m.ask = invalid
    m.askAutoMs = 0&

    ' close state
    m.closing = false
    m.closePending = invalid
    m.closeDeadlineMs = 0&

    ' ui state
    m.btns = []
    m.askIdx = 0
    m.choiceIdx = 0
    m.stillIdx = 0
    m.stillWatching = false
    m.launchedKey = invalid
    m.pendingAutoplayFrom = invalid
    m.prevForItem = invalid
    m.prevCtx = invalid
    m.audioSel = -1
    m.subSel = -1
    m.panelFromMore = false
    m.curAddressFromToken = false
    m.hud = false
    m.panel = "" ' "", "tracks", "more", "eq"
    m.panelRowsData = []
    m.panelIdx = 0
    m.zone = "buttons" ' "seek" or "buttons" or "queue"
    m.btnIdx = 2 ' play/pause
    m.queueIdx = 0
    m.centerUntilMs = 0&
    m.sleepEndsAtMs = 0&
    m.sleepAtEnd = false
    m.sleepChoice = 0
    m.eqPrefs = invalid
    m.audioTracks = []
    m.subTracks = []

    m.video.observeField("state", "onVideoState")
    m.video.observeField("position", "onVideoPosition")
    m.tickTimer.observeField("fire", "onTick")
    m.hudTimer.observeField("fire", "onHudTimer")
    ' playRequest is observed from startPlayer on, not here: the shell
    ' sets the field and then calls startPlayer, which begins it; an
    ' observer from init could fire after that and start the same
    ' request a second time (two progress asks, the second landing on
    ' the playable start's pendingStart: beginWith via=invalid crash)
end sub

sub onThemeData()
    if m.top.themeData <> invalid then m.theme = m.top.themeData
    m.audioBg.color = m.theme.bg
end sub

function psNowMs() as longinteger
    dt = CreateObject("roDateTime")
    return dt.asSeconds() * 1000& + dt.getMilliseconds()
end function

' The shell calls this after the push (and the playRequest
' field carries the request).
sub startPlayer()
    applySettings()
    buildCaps()
    record = vaultLoad()
    if record = invalid
        m.top.deviceRevoked = true
        return
    end if
    m.baseUrl = record.last_working_base_url
    while right(m.baseUrl, 1) = "/"
        m.baseUrl = left(m.baseUrl, len(m.baseUrl) - 1)
    end while
    scene = m.top.getScene()
    if scene <> invalid and scene.presenceSessionId <> invalid and scene.presenceSessionId <> ""
        m.sessionId = scene.presenceSessionId
    else
        m.sessionId = pbPresenceSessionId(CreateObject("roDeviceInfo").GetRandomUUID())
        if scene <> invalid then scene.presenceSessionId = m.sessionId
    end if
    if m.eqPrefs = invalid then m.eqPrefs = dpLoad()
    req = m.top.playRequest
    if req <> invalid then beginRequest(req)
    m.top.observeField("playRequest", "onPlayRequestField")
    m.tickTimer.control = "start"
end sub

sub applySettings()
    s = m.top.settingsData
    if s = invalid or rkType(s) <> "roAssociativeArray" then return
    if s.DoesExist("autoplay_next") then m.settings.autoplay_next = hmBoolOrDef(s.autoplay_next, true)
    if s.DoesExist("still_watching_after") then m.settings.still_watching_after = hmIntOrDef(s.still_watching_after, 3)
    if s.DoesExist("ask_resume") then m.settings.ask_resume = s.ask_resume
end sub

function psAskResume() as boolean
    a = m.settings.ask_resume
    if a = invalid then return false
    return hmBoolOrDef(a, false)
end function

' The device's capabilities for playable's q=auto, read
' once per player from roDeviceInfo and shaped by
' pbCapsFromDevice (the pure part, harness-pinned). The
' probes are the long-standing ifDeviceInfo calls; a
' probe that answers nothing reads as "can't", which is
' the safe direction (the server converts instead).
' CanDecodeVideo takes a codec/profile/level triple and
' answers an AA whose "result" says whether it decodes.
sub buildCaps()
    raw = { videoMode: "", displayW: 0, displayH: 0, displayType: "", canH264: false, canHevc: false, canAv1: false, canVp9: false, canHevcMain10: false, canAc3: false, canEac3: false }
    di = CreateObject("roDeviceInfo")
    if di <> invalid
        vm = di.GetVideoMode()
        if vm <> invalid and (rkType(vm) = "String" or rkType(vm) = "roString") then raw.videoMode = vm
        ds = di.GetDisplaySize()
        if ds <> invalid and rkType(ds) = "roAssociativeArray"
            raw.displayW = hmIntOrDef(ds.w, 0)
            raw.displayH = hmIntOrDef(ds.h, 0)
        end if
        dt = di.GetDisplayType()
        if dt <> invalid and (rkType(dt) = "String" or rkType(dt) = "roString") then raw.displayType = dt
        raw.canH264 = diCanDecode(di, "h264", "high", "5.1")
        raw.canHevc = diCanDecode(di, "h265", "main", "5.1")
        raw.canHevcMain10 = diCanDecode(di, "h265", "main10", "5.1")
        raw.canAv1 = diCanDecode(di, "av1", "main", "5.1")
        raw.canVp9 = diCanDecode(di, "vp9", "profile 0", "5.1")
        raw.canAc3 = diCanDecodeAudio(di, "ac3")
        raw.canEac3 = diCanDecodeAudio(di, "eac3")
        ' the panel's hdr (Roku OS 9+). no answer: the Main10
        ' probe stands in (pbCapsFromDevice)
        props = di.GetDisplayProperties()
        if props <> invalid and rkType(props) = "roAssociativeArray"
            raw.displayHdr = hmBoolOrDef(props.Hdr10, false) or hmBoolOrDef(props.DolbyVision, false) or hmBoolOrDef(props.HLG, false) or hmBoolOrDef(props.Hdr10Plus, false)
        end if
    end if
    capsAA = pbCapsFromDevice(raw)
    m.caps = capsAA
    m.capsQuery = pbCapsQuery(capsAA)
end sub

function diCanDecodeAudio(di as object, codec as string) as boolean
    info = di.CanDecodeAudio({ codec: codec })
    if info = invalid then return false
    if rkType(info) = "roAssociativeArray"
        r = info.result
        if r <> invalid then return hmBoolOrDef(r, false)
        return false
    end if
    if rkType(info) = "Boolean" then return info
    return false
end function

function diCanDecode(di as object, codec as string, profile as string, level as string) as boolean
    info = di.CanDecodeVideo({ codec: codec, profile: profile, level: level })
    if info = invalid then return false
    if rkType(info) = "roAssociativeArray"
        r = info.result
        if r <> invalid then return hmBoolOrDef(r, false)
        return false
    end if
    if rkType(info) = "Boolean" then return info
    return false
end function

' A new playRequest while the player is already up (the
' shell reuses the open player): a fresh pick, like
' Android's screens calling play again.
sub onPlayRequestField()
    if m.closing then return
    req = m.top.playRequest
    if req = invalid then return
    if m.baseUrl = "" then return
    m.tickTimer.control = "start"
    beginRequest(req)
end sub

' ------------------------------------------------------------ starts

' A fresh pick (PlaybackCoordinator.playVideo / playAudio
' entry): the video history and the still-watching count
' start over, the item's start-over hold clears.
sub beginRequest(req as object)
    built = pbQueueFromRequest(req)
    m.queue = built.queue
    m.qIndex = 0
    m.history = []
    m.autoRun = 0
    m.stillWatching = false
    m.stillGroup.visible = false
    first = built.first
    pbHoldClear(m.holds, pbHoldKey(first))
    if first.isVideo
        m.order = []
        m.orderPos = 0
    else
        buildAudioOrder(0)
    end if
    startItem(first, "fresh")
end sub

sub buildAudioOrder(currentIdx as integer)
    if m.shuffleOn
        seed = int(psNowMs() mod 2147483647&)
        m.order = pbShuffledOrder(m.queue.Count(), currentIdx, seed)
        m.orderPos = 0
    else
        m.order = pbNaturalOrder(m.queue.Count())
        m.orderPos = currentIdx
    end if
end sub

' The coordinator's start for one item. via names the entry:
' "fresh" (a pick), "next" / "prev" (a person's transport),
' "auto" (played on by itself), "ask" (the sheet's answer).
sub startItem(item as object, via as string)
    m.attempt = m.attempt + 1
    m.startAuto = (via = "auto")
    m.ask = invalid
    m.choice = invalid
    m.liveWait = invalid
    m.tcSeek = invalid
    m.askGroup.visible = false
    m.choiceGroup.visible = false
    m.ended = false
    m.retried = false
    m.watchedMarked = false
    mode2 = pbStartMode(item)
    if mode2 = "given"
        launch(item, item.resumeMs, 0&)
    else if mode2 = "own"
        beginWith(item, item.resumeMs, via)
    else
        ' fetch the saved point first; the loading face shows
        m.pendingStart = { kind: "progress", item: item, via: via, seq: m.attempt }
        showLoading(true)
        fireApi("progress", "get", pbProgressPath(item), "", m.attempt)
    end if
end sub

' begin(): the plan, once the saved point is known.
sub beginWith(item as object, savedMs as longinteger, via as string)
    m.startAuto = (via = "auto")
    partyOrLive = item.partyId <> "" or item.isLiveGuide
    plan = pbPlan(item.startIntent, savedMs, psAskResume(), partyOrLive)
    if plan.ask
        m.ask = { item: item, atMs: plan.startMs, via: via, autoplayFrom: m.pendingAutoplayFrom }
        m.pendingAutoplayFrom = invalid
        if via = "auto" then m.askAutoMs = psNowMs() + 10000&
        showAsk()
        return
    end if
    m.pendingAutoplayFrom = invalid
    if plan.holdUntilMs > 0& then pbHoldSet(m.holds, pbHoldKey(item), savedMs)
    launch(item, plan.startMs, plan.chipFromMs)
end sub

' launchNow: the item becomes active and its address is
' resolved (the playable decision, §3.1 of the study).
sub launch(item as object, startMs as longinteger, chipFromMs as longinteger)
    it = {}
    for each k in item
        it[k] = item[k]
    end for
    it.resumeMs = startMs
    it.resumedFromMs = chipFromMs
    m.cur = it
    m.posMs = startMs
    m.durMs = it.durationMs
    m.playing = false
    m.wasPlaying = false
    m.lastSaveMs = psNowMs()
    m.lastBeatMs = 0&
    m.liveBeatMs = psNowMs()
    m.startedAtMs = psNowMs()
    m.curAddressFromToken = false
    m.audioTracks = []
    m.subTracks = []
    m.audioSel = -1
    m.subSel = -1
    m.playKind = "direct"
    m.streamBaseUrl = ""
    m.transStartSec = 0.0
    m.transcodeUrl = ""
    m.serverHls = false
    m.fallbackUrl = ""
    m.fallbackUsed = false
    m.playableFetchedMs = 0&
    m.tcAudio = -1
    m.tcBurn = -1
    m.tcSeek = invalid
    m.confirmAnswer = ""
    m.choice = invalid
    m.choiceGroup.visible = false
    m.streamMime = ""
    m.durEstimate = false
    showFace()
    if it.itemType = "live_tv"
        startLiveWait(it)
    else if it.itemType = "trailer"
        setContent(it, it.streamUrl)
    else
        m.pendingStart = { item: it, seq: m.attempt, autoplay: m.startAuto }
        showLoading(true)
        fireApi("playable", "get", pbPlayablePath(it, m.capsQuery), "", m.attempt)
    end if
    reportPresence(false)
    ' a lone video asks the server what follows (startVideo's
    ' followWithUpNext, fresh picks only — an advance already
    ' has its queue)
    if it.isVideo and m.qIndex = 0 and pbFollowsUpNext(it, m.queue.Count() - 1)
        fireApi("upnext", "get", pbUpNextPath(it), "", m.attempt)
    end if
end sub

' The playable answer landed (or failed): pick the address.
' The contract is stream_url or nothing FOR STREAM
' ANSWERS: the answer's plain url is the header-auth
' stream (the device token rides an Authorization header
' the Video node cannot send), so it NEVER reaches the
' node — a stream answer without stream_url fails cleanly
' below. stream_url is the token twin of whatever the
' server picked: the file as it is, or the live conversion
' when it converts. The answer's other token twins ride
' along (the fallback for a direct-play error, the
' converter's address for track picks). The one exception
' is mode="external": those answers carry the playable
' address in url with NO stream_url by design (the server
' signs only mode="stream"), so an external answer plays
' from url — guarded by the same header-stream test, so
' an address of that shape still fails cleanly.
' When the call itself fails, an item whose own address is
' directly playable still plays (a podcast enclosure
' through the audio proxy: podcasts never go through
' playable on the server); an item whose own address IS
' the plain server stream (hmStreamUrl's shape) fails
' cleanly the same way.
' A pending start may also be a RELOAD (the 401 retry, the
' long-pause re-ask): pend.resumeAtMs then carries the
' position to land back on, instead of the launch start.
sub onPlayableResult(outcome as string, data as dynamic)
    pend = m.pendingStart
    if pend = invalid then return
    item = pend.item
    if m.cur = invalid or m.cur.itemId <> item.itemId or m.cur.itemType <> item.itemType then return
    atMs = item.resumeMs
    if pend.DoesExist("resumeAtMs") then atMs = pend.resumeAtMs
    isReload = pend.DoesExist("resumeAtMs")
    url = ""
    if outcome = "success" and data <> invalid
        decision = pbParsePlayable(data)
        if decision.needsChoice <> invalid
            asked = decision.needsChoice
            msg = hmPrimStr(asked.message)
            if msg = "" then msg = "Couldn't play that."
            if m.confirmAnswer <> ""
                ' this item was already asked and answered,
                ' and the server asks again — the answer
                ' wasn't taken. Never loop the sheet, and
                ' never resumeLoadedContent the content that
                ' errored into this re-ask: a reload engages
                ' the fallback when one is still on offer,
                ' and either way the server's message
                ' surfaces.
                m.pendingStart = invalid
                showLoading(false)
                if isReload and m.fallbackUrl <> "" and not m.fallbackUsed
                    switchToFallback()
                else
                    showCenter(msg)
                end if
                return
            end if
            ' ask the person on the 4K sheet: a manual play
            ' waits for the answer; an autoplay advance
            ' answers itself in 10 s with the default pick
            ' (pbNeedsChoiceDefault); Back stops the launch
            ' (cancelChoice — Android's dismiss starts
            ' nothing)
            ch = { asked: asked, item: item, atMs: atMs, isReload: isReload, autoMs: 0&, defaultPick: pbNeedsChoiceDefault(asked, m.caps), buttons: pbChoiceButtons(asked), copyBusy: false }
            if pend.DoesExist("autoplay") and pend.autoplay then ch.autoMs = psNowMs() + 10000&
            m.choice = ch
            m.pendingStart = invalid
            showLoading(false)
            showChoice()
            return
        end if
        m.playableFetchedMs = psNowMs()
        m.streamMime = decision.mime
        ' a fresh answer re-arms the fallback: its twins are
        ' newly minted, so a fallback spent against the old
        ' answer's addresses is on offer again
        if isReload then m.fallbackUsed = false
        if decision.durationMs > 0& and (item.durationMs = 0& or decision.needsTranscode)
            item.durationMs = decision.durationMs
            m.durMs = decision.durationMs
        end if
        if decision.streamUrl <> ""
            url = pbResolveStreamUrl(m.baseUrl, decision.streamUrl)
            m.curAddressFromToken = true
        else if decision.mode = "external" and decision.url <> ""
            extUrl = pbResolveStreamUrl(m.baseUrl, decision.url)
            if not pbIsHeaderStreamUrl(m.baseUrl, extUrl)
                url = extUrl
                m.curAddressFromToken = false
            end if
        end if
        if decision.streamFallbackUrl <> "" then m.fallbackUrl = pbResolveStreamUrl(m.baseUrl, decision.streamFallbackUrl)
        if decision.streamTranscodeUrl <> "" then m.transcodeUrl = pbResolveStreamUrl(m.baseUrl, decision.streamTranscodeUrl)
        m.serverHls = decision.tokenHls
    end if
    if url = ""
        if item.streamUrl <> "" and not pbIsHeaderStreamUrl(m.baseUrl, item.streamUrl)
            url = item.streamUrl
        end if
        if url <> "" then m.curAddressFromToken = false
    end if
    m.pendingStart = invalid
    if url = ""
        ' nothing playable: a reload keeps the loaded
        ' content (its address may still work); a launch
        ' fails cleanly
        if isReload then resumeLoadedContent() else setContent(item, "")
        return
    end if
    loadPlayableUrl(item, url, atMs)
end sub

' Load a playable answer's token address at a position.
' A conversion (the token-transcode route) cannot be
' sought inside, so a position goes through the /start
' flow; at 0 it loads as it is. Anything else is direct:
' setContent's pending seek lands the position when the
' node starts, as before.
sub loadPlayableUrl(item as object, url as string, atMs as longinteger)
    m.convHls = false
    if pbIsTokenTranscodeUrl(url)
        ' the node can't play the converter's fragmented mp4. a server
        ' that offers it: the converter's own HLS, the standing track
        ' picks riding (it plays and seeks as a direct address). an
        ' older one: the cast HLS twin (pbCastHlsFromTranscode), where
        ' no picks ride, so the track sheet's conversion switch is off
        if m.serverHls = true
            url = pbTokenHlsUrl(pbTranscodeTrackUrl(url, m.tcAudio, m.tcBurn))
            m.convHls = true
            fetchServerTracks(item)
        else
            hls = pbCastHlsFromTranscode(url)
            if hls <> ""
                url = hls
                m.transcodeUrl = ""
            end if
        end if
    end if
    if pbIsTokenTranscodeUrl(url)
        ' a fresh conversion address (the first answer, a
        ' refetch, a fallback switch): the standing track
        ' picks ride again so the panel and the stream
        ' agree (they are -1/-1 on a first load, which
        ' writes nothing)
        url = pbTranscodeTrackUrl(url, m.tcAudio, m.tcBurn)
    end if
    m.streamBaseUrl = url
    if pbIsTokenTranscodeUrl(url)
        m.playKind = "transcode"
        ' no real duration in hand for this conversion:
        ' onVideoPosition estimates the total from the
        ' /start offset and the loaded remainder
        m.durEstimate = m.durMs <= 0&
        fetchServerTracks(item)
        if atMs > 0&
            startTranscodeSeek(atMs)
        else
            m.transStartSec = 0.0
            setContent(item, url)
        end if
    else
        m.playKind = "direct"
        m.durEstimate = false
        m.transStartSec = 0.0
        it = {}
        for each k in item
            it[k] = item[k]
        end for
        it.resumeMs = atMs
        setContent(it, url)
    end if
end sub

' A conversion's track sheet reads the FILE's tracks from
' the server (the conversion's own stream carries one
' audio stream and no subtitles — player.md §3.2):
' fetched when an item enters transcode mode, once per
' item; the answer lands in onApiResult's "tracks" tag.
' A failed fetch leaves serverTracksLoaded false and the
' sheet falls back to the node's own lists, saying so.
sub fetchServerTracks(item as object)
    key = pbHoldKey(item)
    if m.tracksKey = key and m.serverTracksLoaded then return
    m.tracksKey = key
    m.serverTracksLoaded = false
    m.serverAudio = []
    m.serverSubs = []
    fireApi("tracks", "get", pbTracksPath(item), "", m.attempt)
end sub

' The playable path for a re-ask (the 401 retry, the
' long-pause resume): when the person already answered
' this item's 4K question, the answer rides again — a
' bare re-ask would only be asked the same question.
function playableRefetchPath(item as object) as string
    if m.confirmAnswer <> "" then return pbPlayablePathConfirm(item, m.capsQuery, m.confirmAnswer)
    return pbPlayablePath(item, m.capsQuery)
end function

' Seek a converted stream to atMs (real position): ask
' the address's /start twin where that start really
' lands ({start, seek}, the same token riding along),
' then load the address with &t=<seek>. Displayed and
' saved positions are start + node position from then
' on (onVideoPosition maps them). An address outside
' the paired base can't be asked — it loads with &t=
' directly and the position is taken as asked.
sub startTranscodeSeek(atMs as longinteger)
    item = m.cur
    if item = invalid or m.streamBaseUrl = "" then return
    path = pbStartPath(m.baseUrl, m.streamBaseUrl, pbSecondsText(atMs))
    if path = ""
        m.transStartSec = atMs / 1000.0
        setContent(item, pbSeekLoadUrl(m.streamBaseUrl, pbSecondsText(atMs)))
        keepPausedIfPaused()
        return
    end if
    m.tcSeek = { atMs: atMs, seq: m.attempt }
    showLoading(true)
    fireApi("tstart", "get", path, "", m.attempt)
end sub

sub onStartAnswer(outcome as string, data as dynamic)
    pend = m.tcSeek
    if pend = invalid then return
    m.tcSeek = invalid
    item = m.cur
    if item = invalid then return
    startSec = pend.atMs / 1000.0
    seekText = pbSecondsText(pend.atMs)
    if outcome = "success"
        ans = pbParseStartAnswer(data)
        if ans.has
            startSec = ans.startSec
            seekText = pbSecondsText(pbLongOf(ans.seekSec * 1000.0))
        end if
    end if
    ' a failed ask still seeks: the wanted start, uncorrected
    m.transStartSec = startSec
    showLoading(false)
    setContent(item, pbSeekLoadUrl(m.streamBaseUrl, seekText))
    keepPausedIfPaused()
end sub

' A seek reload lands on a fresh content load, which the
' node auto-plays; a person who sought while paused
' stays paused.
sub keepPausedIfPaused()
    if not m.playing then m.video.control = "pause"
end sub

' A reload re-ask that produced nothing playable: the
' content already in the node is the best address in
' hand — just play it (the long-pause resume) or leave
' it (a 401 retry whose re-ask failed shows the error
' path's own message first; this only resumes).
sub resumeLoadedContent()
    showLoading(false)
    if m.launchedKey <> invalid
        m.video.control = "play"
        m.playing = true
        m.ended = false
    end if
    paintTransport()
end sub

' A direct-play error with a fallback on offer: switch
' to the answer's conversion, once, at the position
' reached (the /start flow lands it, the address being
' a conversion).
sub switchToFallback()
    m.fallbackUsed = true
    showLoading(true)
    loadPlayableUrl(m.cur, m.fallbackUrl, m.posMs)
end sub

' A track pick on a conversion: rebuild the converter
' address from stream_transcode_url with the picks
' (&audio= / &burn=) and reload at the position. No
' stream_transcode_url in the answer: the pick can't be
' honored — the panel says so instead of faking a node
' track change the conversion wouldn't hear.
' A conversion the track sheet treats as one: the server's file
' tracks, picks reloading the converter. The converter's HLS is
' one too, though it plays (and seeks) as a direct address.
function onConversion() as boolean
    return m.playKind = "transcode" or m.convHls = true
end function

sub applyTranscodeTracks()
    if m.transcodeUrl = ""
        showCenter("Track switching isn't available for this stream.")
        return
    end if
    if m.serverHls = true
        ' the converter's HLS with the new picks, at the position
        ' reached (a new pick is a new conversion on the server)
        showLoading(true)
        loadPlayableUrl(m.cur, m.transcodeUrl, m.posMs)
        keepPausedIfPaused()
        return
    end if
    m.streamBaseUrl = pbTranscodeTrackUrl(m.transcodeUrl, m.tcAudio, m.tcBurn)
    if m.posMs > 0&
        startTranscodeSeek(m.posMs)
    else
        m.transStartSec = 0.0
        setContent(m.cur, m.streamBaseUrl)
        keepPausedIfPaused()
    end if
end sub

' Live TV (the overlay's load effect, VideoPlayerOverlay.kt
' ~497-512): the tuned session's playlist may not exist yet
' — the server's live HLS relay writes the first
' stream.m3u8 after the tune. Android HEAD-polls the
' playlist URL 25 x 200 ms before setting the media item,
' and plays it either way once the polls run out. The port
' probes on the same budget (25 tries, ~200 ms apart, then
' set the content regardless); the probe rides ApiTask's
' GET, there being no HEAD operation — the answer's 2xx is
' the existence signal. A playlist URL outside the paired
' base can't be probed through ApiTask and plays at once,
' as does a non-HLS live address.
sub startLiveWait(item as object)
    url = item.streamUrl
    path = liveProbePath(url)
    if path = "" or not pbIsHlsUrl(url)
        setContent(item, url)
        return
    end if
    m.liveWait = { item: item, url: url, path: path, tries: 0, inFlight: false, nextMs: 0&, seq: m.attempt }
    showLoading(true)
    fireLiveProbe()
end sub

' The probe's ApiTask path for a playlist URL under the
' paired base; "" when the URL lives elsewhere.
function liveProbePath(url as string) as string
    if m.baseUrl = "" or url = "" then return ""
    if left(url, len(m.baseUrl)) = m.baseUrl
        rest = mid(url, len(m.baseUrl) + 1)
        if left(rest, 1) = "/" then return rest
    end if
    return ""
end function

sub fireLiveProbe()
    w = m.liveWait
    if w = invalid or w.inFlight then return
    w.inFlight = true
    w.tries = w.tries + 1
    fireApi("liveprobe", "get", w.path, "", w.seq)
end sub

sub setContent(item as object, url as string)
    showLoading(false)
    if url = ""
        showCenter("Couldn't play that. The server didn't send a playable address.")
        return
    end if
    m.launchedKey = pbHoldKey(item)
    content = CreateObject("roSGNode", "ContentNode")
    content.Url = url
    content.Title = item.title
    fmt = pbStreamFormatFor(url, m.streamMime)
    if fmt <> "" then content.StreamFormat = fmt
    m.video.content = content
    ' a conversion's position rides its &t= load, never a
    ' node seek (the node cannot seek inside it)
    if m.playKind = "transcode" then m.pendingSeekMs = 0& else m.pendingSeekMs = item.resumeMs
    m.video.control = "play"
    m.ended = false
end sub

sub showFace()
    item = m.cur
    if item = invalid then return
    if item.isVideo
        m.audioFace.visible = false
        m.video.visible = true
        m.vidTitle.text = item.title
        m.vidSub.text = item.subtitle
        showHud(true)
    else
        m.video.visible = true
        m.audioFace.visible = true
        m.hudGroup.visible = false
        m.audioTitle.text = item.title
        m.audioSubtitle.text = item.subtitle
        if item.artwork <> "" then rkArt(m.audioArt, item.artwork)
        paintAudioMeta()
        paintAudioQueue()
        paintTransport()
    end if
    paintSeek()
end sub

' ------------------------------------------------------------ api plumbing

sub fireApi(tag as string, operation as string, path as string, body as string, seq as integer)
    task = CreateObject("roSGNode", "ApiTask")
    if task = invalid
        onApiResult(tag, "unreachable", invalid, seq)
        return
    end if
    m.top.appendChild(task)
    task.observeField("outcome", "onApiOutcomeField")
    task.tag = tag
    task.epoch = seq
    task.operation = operation
    task.path = path
    task.body = body
    ' the /start twin of a converted stream is authorized by the ?ct=
    ' cast token in its url; a device token makes the server refuse it
    ' (403 device_not_allowed: the route is public, not @device_playback)
    if tag = "tstart" then task.anonymous = true
    task.control = "RUN"
end sub

sub onApiOutcomeField(event as object)
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid then return
    tag = task.tag
    outcome = task.outcome
    data = task.data
    seq = task.epoch
    response = task.response
    m.top.removeChild(task)
    if outcome = "unauthorized"
        if not m.revoked
            m.revoked = true
            m.top.deviceRevoked = true
        end if
        return
    end if
    onApiResult(tag, outcome, data, seq)
    ' a presence answer can carry a server order (an admin
    ' stop, or a message): ServerOrders' shapes
    if tag = "presence" and outcome = "success" and response <> ""
        handleServerOrder(response)
    end if
end sub

sub onApiResult(tag as string, outcome as string, data as dynamic, seq as integer)
    if tag = "progress"
        pend = m.pendingStart
        if pend = invalid or seq <> m.attempt then return
        ' only the saved-point ask's own pending start: a playable
        ' re-ask or a choice parks a different shape (no via)
        if not pend.DoesExist("kind") or pend.kind <> "progress" then return
        m.pendingStart = invalid
        showLoading(false)
        saved = 0&
        if outcome = "success" then saved = pbSavedFromProgress(data)
        beginWith(pend.item, saved, pend.via)
        return
    end if
    if tag = "playable"
        if seq <> m.attempt then return
        onPlayableResult(outcome, data)
        return
    end if
    if tag = "tstart"
        if seq <> m.attempt then return
        onStartAnswer(outcome, data)
        return
    end if
    if tag = "tracks"
        if seq <> m.attempt then return
        if outcome = "success"
            parsed = pbParseServerTracks(data)
            if parsed.has
                m.serverAudio = parsed.audio
                m.serverSubs = parsed.subs
                m.serverTracksLoaded = true
                if m.panel = "tracks"
                    buildPanelRows()
                    paintPanel()
                end if
                paintTransport()
            end if
        end if
        return
    end if
    if tag = "copyreq"
        ch = m.choice
        if ch <> invalid
            ch.copyBusy = false
            note = "Couldn't ask for it."
            if outcome = "success"
                lib = ""
                cp = ch.asked.copy
                if cp <> invalid and rkType(cp) = "roAssociativeArray" then lib = hmPrimStr(cp.library)
                note = "Asked for a copy"
                if lib <> "" then note = note + " in " + lib
                note = note + ". Next time it plays without converting."
            end if
            m.choiceNote.text = note
            ' Android swaps the button for the result text:
            ' the offer leaves the sheet once it is asked
            kept = []
            for each b in ch.buttons
                if b.id <> "get_copy" then kept.Push(b)
            end for
            ch.buttons = kept
            if m.choiceIdx >= kept.Count() then m.choiceIdx = kept.Count() - 1
            if m.choiceIdx < 0 then m.choiceIdx = 0
            paintChoiceButtons()
        end if
        return
    end if
    if tag = "liveprobe"
        w = m.liveWait
        if w = invalid or seq <> w.seq then return
        w.inFlight = false
        if outcome = "success" or w.tries >= 25
            m.liveWait = invalid
            setContent(w.item, w.url)
        else
            w.nextMs = psNowMs() + 200&
        end if
        return
    end if
    if tag = "upnext"
        if seq <> m.attempt then return
        if outcome = "success" and data <> invalid
            cur = m.cur
            if cur <> invalid and m.qIndex = m.queue.Count() - 1
                items = pbParseUpNext(data)
                for each p in items
                    p.artwork = pbAbsolutize(m.baseUrl, p.artwork)
                    m.queue.Push(p)
                end for
            end if
        end if
        return
    end if
    if tag = "closeProgress"
        if m.closePending <> invalid
            m.closePending.progressDone = true
            m.closePending.progressOk = (outcome = "success")
        end if
        return
    end if
    if tag = "epContext"
        onEpisodeContext(outcome, data)
        return
    end if
    if tag = "showDetail"
        onPrevShowDetail(outcome, data)
        return
    end if
end sub

' ServerOrders.parse: {"stop": {...}} stops playback with
' the admin's message; {"message": {"text": ...}} shows.
sub handleServerOrder(response as string)
    parsed = ParseJSON(response)
    if parsed = invalid or rkType(parsed) <> "roAssociativeArray" then return
    if parsed.DoesExist("stop") and parsed.stop <> invalid
        msg = "The server administrator ended this stream."
        if rkType(parsed.stop) = "roAssociativeArray" and hmPrimStr(parsed.stop.message) <> "" then msg = hmPrimStr(parsed.stop.message)
        stopPlayback()
        showCenter(msg)
        return
    end if
    if parsed.DoesExist("message") and rkType(parsed.message) = "roAssociativeArray"
        txt = hmPrimStr(parsed.message.text)
        if txt <> "" then showCenter(txt)
    end if
end sub

' ------------------------------------------------------------ presence + saves

' PlaybackCoordinator.reportPresence.
sub reportPresence(paused as boolean)
    item = m.cur
    if item = invalid or item.itemType = "trailer" then return
    if m.sessionId = "" then return
    body = pbPresenceBody(m.sessionId, item, m.posMs, m.durMs, paused, m.baseUrl)
    fireApi("presence", "post", "/api/player/presence", body, m.attempt)
    m.lastBeatMs = psNowMs()
end sub

' saveOrQueue through ApiTask (no offline queue on Roku —
' no downloads; a failed save is simply lost, where
' Android's local-file saves wait for the connection).
sub saveProgressNow(item as object, positionMs as longinteger, durationMs as longinteger, finished as boolean, markWatched as boolean)
    if not pbSaveAllowed(m.holds, item, positionMs, finished or markWatched) then return
    body = pbProgressBody(item, positionMs, durationMs, finished, m.baseUrl)
    fireApi("save", "put", "/api/player/progress", body, m.attempt)
    if markWatched then fireApi("watched", "post", "/api/player/watched", vdMarkWatchedBody(item.itemType, item.itemId, true, invalid), m.attempt)
end sub

sub markWatchedNow(item as object)
    fireApi("watched", "post", "/api/player/watched", vdMarkWatchedBody(item.itemType, item.itemId, true, invalid), m.attempt)
end sub

' The hand-off save for the item playback moves on from
' (playNextVideo's advance): closeVideo's decision under
' the OUTGOING item, at its own position / duration,
' before m.cur changes. A guide item never saves
' progress; a guide movie at credits is only marked
' watched (playNextVideo's own guide mark is Android's
' separate line and stays).
sub saveOutgoingItem(item as object)
    if item = invalid then return
    decision = pbCloseSave(item, m.posMs, m.durMs)
    if decision.save
        saveProgressNow(item, m.posMs, m.durMs, decision.finished, decision.markWatched)
    else if decision.markWatched
        markWatchedNow(item)
    end if
end sub

' ------------------------------------------------------------ the loop

sub onVideoPosition()
    if m.cur = invalid then return
    posSec = m.video.position
    if posSec <> invalid
        nodeMs = int(posSec * 1000.0) * 1&
        ' a conversion's clock starts at its /start offset:
        ' the real position is start + the node's
        if m.playKind = "transcode"
            m.posMs = pbRealPosMs(m.transStartSec, nodeMs)
        else
            m.posMs = nodeMs
        end if
    end if
    ' a conversion's node duration is only the loaded
    ' remainder (from its start to the end); the item's
    ' own duration — the playable answer's — is the real
    ' one, and the watched / save math judges by it. When
    ' the answer carried NO duration, the total is an
    ' estimate instead: the /start offset plus the loaded
    ' remainder, firmed up as seeks re-base the start —
    ' better an honest estimate than durMs 0, which would
    ' quietly disable the watched / close-save rules
    if m.playKind = "transcode"
        if m.durEstimate
            dur = m.video.duration
            if dur <> invalid and dur > 0
                est = pbTranscodeDurationMs(m.transStartSec, int(dur * 1000.0) * 1&)
                if est > 0& then m.durMs = est
            end if
        end if
    else
        dur = m.video.duration
        if dur <> invalid and dur > 0 then m.durMs = int(dur * 1000.0) * 1&
    end if
end sub

sub onVideoState()
    st = m.video.state
    if st = "playing"
        m.playing = true
        refreshTracks()
        if m.pendingSeekMs > 0&
            m.video.seek = m.pendingSeekMs / 1000.0
            m.posMs = m.pendingSeekMs
            m.pendingSeekMs = 0&
        end if
    else if st = "paused"
        m.playing = false
    else if st = "finished"
        m.playing = false
        if not m.ended
            m.ended = true
            onItemEnded()
        end if
    else if st = "error"
        m.playing = false
        onVideoError()
    end if
    paintTransport()
end sub

' A Video node error (the node exposes no HTTP status,
' so a dead token's 401 lands here as a plain load
' error): pbNodeErrorAction makes the call, in order —
' a DIRECT-play error with a fallback on offer switches
' to the answer's conversion FIRST (a decode failure is
' the common case and the conversion is the answer's own
' remedy); the re-fetch for a fresh stream_url (the 401
' rule, retried ONCE, landing back at the position
' reached) runs when there is no fallback to try or the
' fallback itself failed. Anything else shows the node's
' own message.
sub onVideoError()
    item = m.cur
    if item <> invalid
        act = pbNodeErrorAction(m.curAddressFromToken, m.retried, m.playKind = "transcode", m.fallbackUrl <> "", m.fallbackUsed)
        if act = "refetch"
            m.retried = true
            m.pendingStart = { item: item, seq: m.attempt, resumeAtMs: m.posMs }
            showLoading(true)
            fireApi("playable", "get", playableRefetchPath(item), "", m.attempt)
            return
        end if
        if act = "fallback"
            switchToFallback()
            return
        end if
    end if
    msg = "Playback error"
    if m.video.errorMsg <> invalid and m.video.errorMsg <> "" then msg = m.video.errorMsg
    ' the node's own words on the debug console (no url: it carries the token)
    print "[player] video error "; m.video.errorCode; " "; msg
    showCenter(msg)
    if item <> invalid and item.isVideo then showHud(true)
end sub

' The overlay's 400 ms loop + syncAudioProgress, on one
' 0.4 s tick: positions, beats, saves, the up-next card,
' the sleep timer, the ask sheet's autoplay answer.
sub onTick()
    if m.tickTimer.control <> "start" and m.tickTimer.control <> "START" then return
    if m.closing
        checkClose()
        return
    end if
    item = m.cur
    if item = invalid then return
    now = psNowMs()
    ' the live playlist wait's next probe, on its spacing
    lw = m.liveWait
    if lw <> invalid and not lw.inFlight and now >= lw.nextMs then fireLiveProbe()
    pausedJustNow = m.wasPlaying and not m.playing
    m.wasPlaying = m.playing

    ' presence beats: video 8 s, audio 10 s
    beatMs = 10000&
    if item.isVideo then beatMs = 8000&
    if item.itemType <> "trailer" and now - m.lastBeatMs >= beatMs
        reportPresence(not m.playing)
    end if

    ' progress saves
    if item.isVideo
        if pbVideoSaveDue(item, m.playing, pausedJustNow, m.posMs, m.lastSaveMs, now)
            m.lastSaveMs = now
            saveProgressNow(item, m.posMs, m.durMs, false, false)
        end if
        if not m.watchedMarked and pbMarksWatchedMidPlay(item, m.posMs, m.durMs)
            m.watchedMarked = true
            markWatchedNow(item)
        end if
    else
        if pbAudioSaveDue(item, m.playing, pausedJustNow, m.posMs, m.lastSaveMs, now)
            m.lastSaveMs = now
            saveProgressNow(item, m.posMs, m.durMs, pbAudioFinished(m.posMs, m.durMs), false)
        end if
    end if

    ' live tv heartbeat (the overlay's 15 s loop)
    if item.itemType = "live_tv" and now - m.liveBeatMs >= 15000&
        m.liveBeatMs = now
        fireApi("livebeat", "post", pbLiveHeartbeatPath(item.itemId), "{}", m.attempt)
    end if

    ' the sleep timer (audio face; the coordinator keeps it
    ' for both, the port surfaces it on the audio face)
    if m.sleepEndsAtMs > 0& and now >= m.sleepEndsAtMs
        m.sleepEndsAtMs = 0&
        if m.playing then togglePlayPause()
        paintAudioMeta()
    end if
    if m.sleepAtEnd and m.durMs > 0& and m.posMs >= m.durMs - 900&
        m.sleepAtEnd = false
        if m.playing then togglePlayPause()
        paintAudioMeta()
    end if

    ' an autoplay ask answers itself after 10 s
    if m.ask <> invalid and m.askAutoMs > 0& and now >= m.askAutoMs
        answerAsk(true)
    end if

    ' an autoplay 4K sheet answers itself after 10 s with
    ' the default pick (a manual play's sheet waits; a
    ' sheet with no playable pick closes the launch)
    chNow = m.choice
    if chNow <> invalid and chNow.autoMs > 0& and now >= chNow.autoMs
        if chNow.defaultPick <> ""
            answerChoice(chNow.defaultPick)
        else
            cancelChoice()
        end if
    end if

    ' the up-next card + the resumed chips
    if item.isVideo
        paintUpNextCard()
        paintChip()
    else
        paintAudioChip()
    end if
    if m.centerUntilMs > 0& and now >= m.centerUntilMs
        m.centerLabel.visible = false
        m.centerUntilMs = 0&
    end if
    paintSeek()
end sub

' ------------------------------------------------------------ item end + advance

function nextVideoItem() as dynamic
    if m.qIndex + 1 < m.queue.Count() then return m.queue[m.qIndex + 1]
    return invalid
end function

' The video ended (the overlay's onPlayedToEnd path):
' VideoUpNext.playsOn decides whether it plays on at all.
sub onItemEnded()
    item = m.cur
    if item = invalid then return
    if not item.isVideo
        audioAdvance(true)
        return
    end if
    hasNext = nextVideoItem() <> invalid
    autoplay = m.settings.autoplay_next
    if not pbPlaysOn(autoplay, item.isLiveGuide, hasNext)
        ' autoplay off: it stops and the card offers the next
        paintUpNextCard()
        return
    end if
    ' playedToEnd: the guide and the queue's end play on
    ' plainly (Android calls playNextVideo() there — auto
    ' false, so the still-watching count resets); a run
    ' nobody touched asks first
    if item.isLiveGuide or not hasNext
        playNextVideo(false, true)
        return
    end if
    if pbAsksStillWatching(m.autoRun, m.settings.still_watching_after)
        m.stillWatching = true
        m.stillIdx = 0
        m.stillGroup.visible = true
        paintStillButtons()
        return
    end if
    m.autoRun = m.autoRun + 1
    playNextVideo(true, true)
end sub

' playNextVideo (PlaybackCoordinator.playNextVideo).
' auto: it played on by itself (counts toward still
' watching; a person's advance resets the count).
' autoplay: an ask raised by this advance answers itself
' Resume after 10 s (Android's askTimeoutMs(autoplay));
' a person's own Next (autoplay=false) waits for them.
' keepWatching passes auto=false, autoplay=true: the
' count resets AND the next ask self-answers. Returns
' false when there is no next (the player stays, ended).
function playNextVideo(auto as boolean, autoplay as boolean) as boolean
    m.stillWatching = false
    m.stillGroup.visible = false
    if not auto then m.autoRun = 0
    finished = m.cur
    if finished <> invalid and finished.isLiveGuide and finished.itemType = "movie"
        markWatchedNow(finished)
    end if
    nxt = nextVideoItem()
    if nxt = invalid then return false
    ' the outgoing item's save runs HERE, while m.cur is
    ' still the outgoing item with its own final position /
    ' duration: Android's overlay fires its pause-transition
    ' save bound to the ended item, and its dispose hands
    ' closeVideo the closed item — never the now-active one.
    ' Saving after the advance would read the NEXT item.
    saveOutgoingItem(finished)
    m.history = pbPushHistory(m.history, finished)
    m.qIndex = m.qIndex + 1
    nxt.resumeMs = 0&
    nxt.startIntent = "AUTO"
    nxt.resumedFromMs = 0&
    pbHoldClear(m.holds, pbHoldKey(nxt))
    ' an ask from this advance is an autoplay ask (it
    ' answers itself) or a person's (it waits), by via
    m.pendingAutoplayFrom = finished
    if autoplay
        startItem(nxt, "auto")
    else
        startItem(nxt, "next")
    end if
    return true
end function

' The audio queue moved on (syncAudioProgress's world: the
' MediaController auto-advances; here the node finishing
' drives it). auto=false is a person's own Next.
sub audioAdvance(auto as boolean)
    pos2 = pbAutoAdvancePos(m.orderPos, m.order.Count(), m.repeatMode)
    if auto and m.sleepAtEnd
        m.sleepAtEnd = false
        paintAudioMeta()
        return
    end if
    if pos2 < 0
        m.playing = false
        paintTransport()
        return
    end if
    if auto and pos2 = m.orderPos and m.repeatMode = "one"
        ' repeat one restarts the item
        seekToMs(0&)
        m.video.control = "play"
        m.ended = false
        return
    end if
    m.orderPos = pos2
    m.qIndex = m.order[pos2]
    startItem(m.queue[m.qIndex], "auto")
end sub

sub audioNext()
    pos2 = pbManualNextPos(m.orderPos, m.order.Count(), m.repeatMode)
    if pos2 < 0 then return
    m.orderPos = pos2
    m.qIndex = m.order[pos2]
    startItem(m.queue[m.qIndex], "next")
end sub

sub audioPrevious()
    item = m.cur
    if item = invalid then return
    act = pbAudioPrevAction(m.posMs, m.orderPos)
    if act = "restart"
        seekToMs(0&)
        return
    end if
    m.orderPos = m.orderPos - 1
    m.qIndex = m.order[m.orderPos]
    startItem(m.queue[m.qIndex], "prev")
end sub

' The video Previous button: a few seconds in it starts
' this one over (with the hold); at the start it steps back
' through the history, or to the owned episode before.
sub videoPrevious()
    item = m.cur
    if item = invalid then return
    canStartOver = item.partyId = "" and not item.isLiveGuide and (item.itemType = "movie" or item.itemType = "episode" or item.itemType = "youtube" or item.itemType = "home")
    if canStartOver and pbRestartsInstead(m.posMs)
        startOverCurrent()
        return
    end if
    if not pbHasPrevious(item, m.history) then return
    m.autoRun = 0
    m.stillWatching = false
    if m.history.Count() > 0
        prev = m.history[m.history.Count() - 1]
        m.history.Pop()
        goBackTo(prev)
        return
    end if
    ' an episode on its own: look the show up
    epId = item.itemId
    if val(epId) = 0 and epId <> "0" then return
    m.prevForItem = item
    fireApi("epContext", "get", "/api/player/episode/" + epId + "/context", "", m.attempt)
end sub

sub onEpisodeContext(outcome as string, data as dynamic)
    cur = m.prevForItem
    if cur = invalid or m.cur = invalid or m.cur.itemId <> cur.itemId then return
    if outcome <> "success" or data = invalid then return
    showId = hmIntOrInvalid(data.show_id)
    season = hmIntOrInvalid(data.season_number)
    epNum = hmIntOrInvalid(data.episode_number)
    if showId = invalid or season = invalid or epNum = invalid then return
    m.prevCtx = { showId: showId, season: season, episode: epNum }
    fireApi("showDetail", "get", "/api/video/detail/show/" + iplIntStr(showId), "", m.attempt)
end sub

sub onPrevShowDetail(outcome as string, data as dynamic)
    cur = m.prevForItem
    ctx = m.prevCtx
    if cur = invalid or ctx = invalid then return
    if m.cur = invalid or m.cur.itemId <> cur.itemId then return
    if outcome <> "success" or data = invalid then return
    detail = vdParseShowDetail(data)
    if detail = invalid then return
    before = pbEpisodeBefore(pbOwnedEpisodes(detail), ctx.season, ctx.episode)
    if before = invalid then return
    ' the entry playable (PlaybackCoordinator's goBackTo
    ' argument, built like its upNextPlayable)
    epTitle = ""
    runtimeMin = 0
    for each s in detail.seasons
        if s.seasonNumber = before.season
            for each ep in s.episodes
                if ep.id = before.id
                    epTitle = ep.title
                    runtimeMin = ep.runtimeMinutes
                end if
            end for
        end if
    end for
    sub2 = "S" + iplIntStr(before.season) + " E" + iplIntStr(before.episode)
    if epTitle <> "" then sub2 = sub2 + " · " + epTitle
    entry = pbNormalizePlayable({
        itemType: "episode", itemId: iplIntStr(before.id),
        title: detail.title, subtitle: sub2,
        artwork: m.baseUrl + "/api/video/poster/show/" + iplIntStr(ctx.showId),
        durationMs: runtimeMin * 60000&, parentId: iplIntStr(ctx.showId)
    })
    goBackTo(entry)
end sub

' goBackTo: start prev with the current item and the rest
' of up next after it, keeping the history.
sub goBackTo(prev as object)
    cur = m.cur
    if cur = invalid then return
    upcoming = []
    curCopy = {}
    for each k in cur
        curCopy[k] = cur[k]
    end for
    curCopy.resumeMs = 0&
    curCopy.resumedFromMs = 0&
    upcoming.Push(curCopy)
    for i = m.qIndex + 1 to m.queue.Count() - 1
        upcoming.Push(m.queue[i])
    end for
    m.queue = [prev]
    for each u in upcoming
        m.queue.Push(u)
    end for
    m.qIndex = 0
    prev.resumeMs = 0&
    prev.startIntent = "SAVED"
    prev.resumedFromMs = 0&
    pbHoldClear(m.holds, pbHoldKey(prev))
    startItem(prev, "prev")
end sub

' Start over (the video button / the audio chip / More's
' "Play from the start"): the hold is set from here, then a
' seek to 0 — startOverAudio for audiobook / podcast, the
' overlay's onStartOverClick for video, a plain seek for a
' track.
sub startOverCurrent()
    item = m.cur
    if item = invalid then return
    if item.isVideo
        pbHoldSet(m.holds, pbHoldKey(item), m.posMs)
        seekToMs(0&)
    else if item.itemType = "audiobook" or item.itemType = "podcast_episode"
        pbHoldSet(m.holds, pbHoldKey(item), m.posMs)
        seekToMs(0&)
    else
        seekToMs(0&)
    end if
    item.resumedFromMs = 0&
    paintChip()
end sub

' ------------------------------------------------------------ transport

sub togglePlayPause()
    if m.playing
        m.video.control = "pause"
        m.playing = false
        if m.cur <> invalid and not m.cur.isVideo then reportPresence(true)
    else
        ' resuming after a long pause: the playable answer
        ' in hand may carry a token inside its last hour
        ' (6 h TTL, re-ask past 5) — re-ask and reload at
        ' the position before playing on. The reload's
        ' answer lands in onPlayableResult as a reload
        ' (resumeAtMs); a failed re-ask resumes what's
        ' loaded. Profile switches never reach here with a
        ' stale answer: the shell rebuilds the player and
        ' every item launch fetches playable fresh.
        if m.cur <> invalid and m.curAddressFromToken and m.pendingStart = invalid and pbReaskDue(m.playableFetchedMs, psNowMs())
            m.pendingStart = { item: m.cur, seq: m.attempt, resumeAtMs: m.posMs }
            showLoading(true)
            fireApi("playable", "get", playableRefetchPath(m.cur), "", m.attempt)
            paintTransport()
            return
        end if
        m.video.control = "play"
        m.playing = true
        m.ended = false
        if m.cur <> invalid and not m.cur.isVideo then reportPresence(false)
    end if
    paintTransport()
end sub

sub seekToMs(ms as longinteger)
    if ms < 0& then ms = 0&
    if m.durMs > 0& and ms > m.durMs then ms = m.durMs
    if m.playKind = "transcode" and m.streamBaseUrl <> ""
        ' a conversion cannot be sought inside: the jump
        ' is a reload through /start (or a plain reload
        ' for the start of the item)
        if ms <= 0&
            m.transStartSec = 0.0
            setContent(m.cur, m.streamBaseUrl)
            keepPausedIfPaused()
        else
            startTranscodeSeek(ms)
        end if
        m.posMs = ms
        if m.ended and (m.durMs = 0& or ms < m.durMs) then m.ended = false
        paintSeek()
        return
    end if
    m.video.seek = ms / 1000.0
    m.posMs = ms
    if m.ended and (m.durMs = 0& or ms < m.durMs) then m.ended = false
    paintSeek()
end sub

' skipBy with the overlay's feedback texts.
sub skipBy(delta as longinteger)
    seekToMs(m.posMs + delta)
    if delta > 0&
        showCenterTimed("+10s »", 1200&)
    else
        showCenterTimed("« -10s", 1200&)
    end if
end sub

sub toggleShuffle()
    m.shuffleOn = not m.shuffleOn
    if m.shuffleOn
        seed = int(psNowMs() mod 2147483647&)
        m.order = pbShuffledOrder(m.queue.Count(), m.qIndex, seed)
        m.orderPos = 0
    else
        m.order = pbNaturalOrder(m.queue.Count())
        m.orderPos = m.qIndex
    end if
    paintTransport()
end sub

' ------------------------------------------------------------ close

' The person's close (Back at the root, Stop): closeVideo's
' save runs under the closed item, then presence clears
' and the shell pops. The progress save gets to land first
' (bounded at 1.5 s) because the port has no app-scope
' coroutine to outlive the screen — Android's coordinator
' scope does this invisibly.
sub closePlayer()
    if m.closing then return
    if m.ask <> invalid
        cancelAsk()
        return
    end if
    if m.choice <> invalid
        cancelChoice()
        return
    end if
    item = m.cur
    if item = invalid
        finishClose()
        return
    end if
    m.closing = true
    m.liveWait = invalid
    m.video.control = "stop"
    if item.itemType = "live_tv"
        fireApi("liveleave", "post", pbLiveLeavePath(item.itemId), "{}", m.attempt)
    end if
    if item.isVideo
        decision = pbCloseSave(item, m.posMs, m.durMs)
    else
        ' the audio close is syncAudioProgress's last word:
        ' podcasts and audiobooks save (finished at 95%),
        ' tracks never save, nothing is marked watched
        decision = { save: (item.itemType = "podcast_episode" or item.itemType = "audiobook") and m.posMs > 0&, finished: pbAudioFinished(m.posMs, m.durMs), markWatched: false }
    end if
    needSave = decision.save and pbSaveAllowed(m.holds, item, m.posMs, decision.finished or decision.markWatched)
    m.closePending = { item: item, decision: decision, progressDone: not needSave, progressOk: false, stage: 1 }
    m.closeDeadlineMs = psNowMs() + 1500&
    if needSave
        body = pbProgressBody(item, m.posMs, m.durMs, decision.finished, m.baseUrl)
        fireApi("closeProgress", "put", "/api/player/progress", body, m.attempt)
    end if
end sub

sub checkClose()
    cp = m.closePending
    if cp = invalid
        finishClose()
        return
    end if
    now = psNowMs()
    if cp.stage = 1
        if cp.progressDone or now >= m.closeDeadlineMs
            ' saveOrQueue's markWatched rides a successful
            ' progress save; with no save to make (the guide)
            ' it fires on its own
            if cp.decision.markWatched and (cp.progressOk or not cp.decision.save)
                markWatchedNow(cp.item)
            end if
            if m.sessionId <> "" then fireApi("clearpres", "delete", pbClearPresencePath(m.sessionId), "", m.attempt)
            cp.stage = 2
            m.closeDeadlineMs = now + 400&
        end if
    else if now >= m.closeDeadlineMs
        m.closePending = invalid
        m.closing = false
        finishClose()
    end if
end sub

' The shell pops a closed player but keeps the node (m.playerScreen),
' so its tick would run on: presence beats every 8 s and progress
' saves for an item already closed (Dec 11 2026: 66 presence 400s
' from Home, a ghost beating an empty up-next item). Stop the tick
' and drop the item; startPlayer starts the tick again on a reuse.
sub finishClose()
    m.tickTimer.control = "stop"
    m.cur = invalid
    m.top.playerClosed = true
end sub

' stopPlayback (a server order, More's Stop): the overlay
' closing saves the item the same way a person's close
' does (closeVideo runs for the closed item either way).
sub stopPlayback()
    closePlayer()
end sub

' ------------------------------------------------------------ ask sheet

sub showAsk()
    ask = m.ask
    if ask = invalid then return
    m.askIdx = 0
    m.askTitle.text = ask.item.title
    m.askGroup.visible = true
    paintAskButtons()
end sub

sub answerAsk(resume as boolean)
    ask = m.ask
    if ask = invalid then return
    m.ask = invalid
    m.askAutoMs = 0&
    m.askGroup.visible = false
    it = {}
    for each k in ask.item
        it[k] = ask.item[k]
    end for
    if resume
        it.startIntent = "RESUME"
    else
        it.startIntent = "START_OVER"
    end if
    beginWith(it, ask.atMs, ask.via)
end sub

' Back on the sheet: nothing plays, you stay where you
' were (PlaybackCoordinator.cancelResumeAsk just clears
' pendingAsk). An ask raised over a playing item — an
' autoplay advance, a skip-next, a new hand over what's
' playing — only clears: the current item keeps playing.
' Only when nothing has launched yet in this player (a
' fresh pick's ask) is there nowhere to stay: the player
' closes with nothing started (no save, no presence: the
' item never launched), matching Android's no-overlay
' state for that case.
sub cancelAsk()
    ask = m.ask
    m.ask = invalid
    m.askAutoMs = 0&
    m.askGroup.visible = false
    if ask = invalid then return
    if m.launchedKey = invalid
        finishClose()
    end if
end sub

' ------------------------------------------------------------ the 4K choice sheet

' needs_choice on the resume-ask sheet's machinery:
' Android's FourKDialog (FourKDialog.kt) as a Roku sheet.
' The server's message shows verbatim; the buttons are
' the options it sent (pbChoiceButtons). Convert /
' original re-ask playable with that confirm4k answer,
' remembered for the item so the 401 / long-pause
' re-asks re-send it instead of asking again. Get a copy
' is NOT an answer — it fires the copies request and the
' sheet stays up with the result as a note, exactly like
' Android's button. Not now / Back answers nothing: a
' fresh launch stops and the player closes (Android's
' dismiss starts nothing — decide() returns null and no
' overlay opens); a re-ask over loaded content leaves
' the content alone and engages the fallback or surfaces
' the message instead.
' DIVERGENCE (marked): Android's sheet can remember the
' answer for the device (its "Remember for this device"
' checkbox, sent up front on later plays). The port
' remembers only within the item — a fresh play of the
' same item asks again.

sub showChoice()
    ch = m.choice
    if ch = invalid then return
    asked = ch.asked
    never = hmBoolOrDef(asked.never, false) or hmPrimStr(asked.never) = "true"
    if never
        m.choiceTitle.text = "This server doesn't convert 4K"
    else
        m.choiceTitle.text = "Convert this 4K video?"
    end if
    m.choiceMessage.text = hmPrimStr(asked.message)
    m.choiceNote.text = ""
    m.choiceIdx = 0
    for i = 0 to ch.buttons.Count() - 1
        if ch.buttons[i].id = ch.defaultPick then m.choiceIdx = i
    end for
    m.choiceGroup.visible = true
    paintChoiceButtons()
end sub

sub paintChoiceButtons()
    group = m.choiceButtons
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    ch = m.choice
    if ch = invalid then return
    for i = 0 to ch.buttons.Count() - 1
        bg = "0xFFFFFF14"
        fg = "0xFFFFFFFF"
        if i = m.choiceIdx
            bg = m.theme.accent
            fg = m.theme.on_accent
        end if
        r = CreateObject("roSGNode", "Rectangle")
        r.translation = [0, i * 64]
        r.width = 530
        r.height = 52
        r.color = bg
        group.appendChild(r)
        lbl = CreateObject("roSGNode", "Label")
        lbl.translation = [20, i * 64]
        lbl.width = 490
        lbl.height = 52
        lbl.vertAlign = "center"
        lbl.color = fg
        lbl.font = "font:MediumBoldSystemFont"
        lbl.text = ch.buttons[i].label
        group.appendChild(lbl)
    end for
end sub

sub answerChoice(pick as string)
    ch = m.choice
    if ch = invalid then return
    m.choice = invalid
    m.choiceGroup.visible = false
    m.confirmAnswer = pick
    np = { item: ch.item, seq: m.attempt, autoplay: false }
    if ch.isReload then np.resumeAtMs = ch.atMs
    m.pendingStart = np
    showLoading(true)
    fireApi("playable", "get", pbPlayablePathConfirm(ch.item, m.capsQuery, pick), "", m.attempt)
end sub

sub cancelChoice()
    ch = m.choice
    m.choice = invalid
    m.choiceGroup.visible = false
    if ch = invalid then return
    if ch.isReload
        if m.fallbackUrl <> "" and not m.fallbackUsed
            switchToFallback()
        else
            msg = hmPrimStr(ch.asked.message)
            if msg = "" then msg = "Couldn't play that."
            showCenter(msg)
        end if
    else
        finishClose()
    end if
end sub

function choiceKey(key as string) as boolean
    ch = m.choice
    if ch = invalid then return true
    if key = "back"
        cancelChoice()
        return true
    end if
    n = ch.buttons.Count()
    if n = 0 then return true
    if key = "up"
        if m.choiceIdx > 0
            m.choiceIdx = m.choiceIdx - 1
            paintChoiceButtons()
        end if
        return true
    end if
    if key = "down"
        if m.choiceIdx < n - 1
            m.choiceIdx = m.choiceIdx + 1
            paintChoiceButtons()
        end if
        return true
    end if
    if key = "OK"
        id = ch.buttons[m.choiceIdx].id
        if id = "convert" or id = "original"
            answerChoice(id)
        else if id = "get_copy"
            if not ch.copyBusy
                body = pbCopyRequestBody(ch.asked)
                if body <> ""
                    ch.copyBusy = true
                    m.choiceNote.text = "Asking…"
                    fireApi("copyreq", "post", "/api/video/downloads/quality/copies", body, m.attempt)
                end if
            end if
        else
            cancelChoice()
        end if
        return true
    end if
    return true
end function

' ------------------------------------------------------------ painting

sub showLoading(b as boolean)
    m.loading = b
    m.loadingLabel.text = "Loading…"
    m.loadingLabel.visible = b
end sub

sub showCenter(msg as string)
    showCenterTimed(msg, 2500&)
end sub

sub showCenterTimed(msg as string, ms as longinteger)
    m.centerLabel.text = msg
    m.centerLabel.visible = true
    m.centerUntilMs = psNowMs() + ms
end sub

sub showHud(b as boolean)
    m.hud = b
    m.hudGroup.visible = b
    if b
        m.hudTimer.control = "stop"
        m.hudTimer.control = "start"
        paintTransport()
        paintSeek()
    end if
end sub

sub pokeHud()
    if m.hud then showHud(true)
end sub

sub onHudTimer()
    ' the 5 s TV auto-hide, while playing with nothing open
    if m.playing and m.panel = "" and m.ask = invalid and m.choice = invalid and not m.stillWatching
        showHud(false)
    end if
end sub

sub paintSeek()
    item = m.cur
    if item = invalid then return
    frac = 0.0
    if m.durMs > 0& then frac = m.posMs / m.durMs
    if frac < 0.0 then frac = 0.0
    if frac > 1.0 then frac = 1.0
    if item.isVideo
        m.vidSeekFill.width = int(1520.0 * frac)
        m.vidPos.text = vdClock(m.posMs)
        m.vidDur.text = vdClock(m.durMs)
        if m.zone = "seek"
            m.vidSeekFocus.color = thAlpha(m.theme.accent, "3A")
        else
            m.vidSeekFocus.color = "0x00000000"
        end if
    else
        m.audioSeekFill.width = int(760.0 * frac)
        m.audioPos.text = vdClock(m.posMs)
        m.audioDur.text = vdClock(m.durMs)
    end if
end sub

' The current face's transport buttons, as data.
function currentButtons() as object
    item = m.cur
    if item = invalid then return []
    if item.isVideo
        out = []
        canStartOver = item.partyId = "" and not item.isLiveGuide and (item.itemType = "movie" or item.itemType = "episode" or item.itemType = "youtube" or item.itemType = "home")
        if pbHasPrevious(item, m.history) and item.partyId = "" and not item.isLiveGuide
            out.Push({ id: "prev", label: "Previous" })
        end if
        if m.playing
            out.Push({ id: "playpause", label: "Pause" })
        else
            out.Push({ id: "playpause", label: "Play" })
        end if
        if nextVideoItem() <> invalid and item.partyId = "" and not item.isLiveGuide
            out.Push({ id: "next", label: "Next" })
        end if
        if canStartOver then out.Push({ id: "startover", label: "Start over" })
        if m.audioTracks.Count() > 0 or m.subTracks.Count() > 0 or (onConversion() and m.serverTracksLoaded)
            out.Push({ id: "tracks", label: "Audio & Subtitles" })
        end if
        return out
    end if
    out = []
    shLabel = "Shuffle"
    if m.shuffleOn then shLabel = "Shuffle · On"
    out.Push({ id: "shuffle", label: shLabel })
    out.Push({ id: "prev", label: "Previous" })
    if m.playing
        out.Push({ id: "playpause", label: "Pause" })
    else
        out.Push({ id: "playpause", label: "Play" })
    end if
    out.Push({ id: "next", label: "Next" })
    repLabel = "Repeat"
    if m.repeatMode = "all" then repLabel = "Repeat · All"
    if m.repeatMode = "one" then repLabel = "Repeat · One"
    out.Push({ id: "repeat", label: repLabel })
    out.Push({ id: "more", label: "More" })
    return out
end function

sub paintTransport()
    item = m.cur
    if item = invalid then return
    btns = currentButtons()
    m.btns = btns
    if m.btnIdx >= btns.Count() then m.btnIdx = btns.Count() - 1
    if m.btnIdx < 0 then m.btnIdx = 0
    group = m.vidButtons
    if not item.isVideo then group = m.audioButtons
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    x = 0
    for i = 0 to btns.Count() - 1
        b = btns[i]
        w = len(b.label) * 13 + 40
        focused = (m.zone = "buttons" and i = m.btnIdx)
        bg = "0xFFFFFF14"
        fg = "0xFFFFFFFF"
        if focused
            bg = m.theme.accent
            fg = m.theme.on_accent
        end if
        r = CreateObject("roSGNode", "Rectangle")
        r.translation = [x, 0]
        r.width = w
        r.height = 52
        r.color = bg
        group.appendChild(r)
        lbl = CreateObject("roSGNode", "Label")
        lbl.translation = [x, 0]
        lbl.width = w
        lbl.height = 52
        lbl.horizAlign = "center"
        lbl.vertAlign = "center"
        lbl.color = fg
        lbl.font = "font:MediumBoldSystemFont"
        lbl.text = b.label
        group.appendChild(lbl)
        x = x + w + 16
    end for
end sub

sub paintAudioMeta()
    item = m.cur
    if item = invalid or item.isVideo then return
    chips = ""
    if m.sleepEndsAtMs > 0& or m.sleepAtEnd then chips = "Sleep timer"
    m.audioChips.text = chips
    paintAudioChip()
end sub

' The Resumed-at chip (AudioResumedChip): live for the
' first seconds of play after the point. Android's chip is
' itself a button (it starts the item over); the port shows
' it, and the start-over lives on More's "Play from the
' start" and the video face's Start over button.
sub paintAudioChip()
    item = m.cur
    if item = invalid or item.isVideo then return
    live = (item.itemType = "audiobook" or item.itemType = "podcast_episode") and pbChipLive(item.resumedFromMs, m.posMs)
    if live
        m.audioChip.text = pbChipLabel(item.resumedFromMs)
    else
        m.audioChip.text = ""
    end if
end sub

sub paintAudioQueue()
    item = m.cur
    if item = invalid or item.isVideo then return
    group = m.audioQueueGroup
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    upcoming = m.queue.Count() - 1 - m.qIndex
    if m.shuffleOn or m.repeatMode <> "off" then upcoming = m.queue.Count() - 1
    y = 0
    if m.queue.Count() > 1
        head = CreateObject("roSGNode", "Label")
        head.translation = [0, y]
        head.width = 1000
        head.height = 30
        head.color = "0xFFFFFF8F"
        head.font = "font:SmallBoldSystemFont"
        head.text = "Up next · " + iplIntStr(m.queue.Count() - 1 - m.qIndex)
        group.appendChild(head)
        y = y + 40
    end if
    shown = 0
    ' the order's upcoming items, in play order
    opos = m.orderPos + 1
    while opos < m.order.Count() and shown < 6
        qi = m.order[opos]
        p = m.queue[qi]
        lbl = CreateObject("roSGNode", "Label")
        lbl.translation = [0, y]
        lbl.width = 1000
        lbl.height = 34
        lbl.font = "font:MediumSystemFont"
        if m.zone = "queue" and shown = m.queueIdx
            lbl.color = m.theme.accent_light
        else
            lbl.color = "0xFFFFFFFF"
        end if
        txt = p.title
        if p.subtitle <> "" then txt = txt + " — " + p.subtitle
        lbl.text = txt
        group.appendChild(lbl)
        y = y + 40
        shown = shown + 1
        opos = opos + 1
    end while
end sub

sub paintUpNextCard()
    item = m.cur
    if item = invalid then return
    nxt = nextVideoItem()
    card = pbUpNextCard(m.posMs, m.durMs, m.ended, nxt <> invalid, m.settings.autoplay_next, item.isLiveGuide)
    if not card.show or nxt = invalid
        m.upNextGroup.visible = false
        return
    end if
    if card.secondsLeft >= 0
        m.upNextHead.text = "UP NEXT IN " + iplIntStr(card.secondsLeft)
    else
        m.upNextHead.text = "UP NEXT"
    end if
    m.upNextTitle.text = nxt.title
    m.upNextSub.text = nxt.subtitle
    m.upNextGroup.visible = true
end sub

sub paintChip()
    item = m.cur
    if item = invalid or not item.isVideo then return
    ' position-based, like the audio face (ResumeRules
    ' .chipLive): live while the position is inside
    ' [point - 2 s, point + 8 s) — a seek away ends it
    show = pbChipLive(item.resumedFromMs, m.posMs)
    m.chipLabel.visible = show
    if show then m.chipLabel.text = pbChipLabel(item.resumedFromMs)
end sub

sub paintAskButtons()
    group = m.askButtons
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    ask = m.ask
    if ask = invalid then return
    labels = [vdResumeLabel(ask.atMs), "Start over"]
    for i = 0 to labels.Count() - 1
        bg = "0xFFFFFF14"
        fg = "0xFFFFFFFF"
        if i = m.askIdx
            bg = m.theme.accent
            fg = m.theme.on_accent
        end if
        r = CreateObject("roSGNode", "Rectangle")
        r.translation = [0, i * 64]
        r.width = 430
        r.height = 52
        r.color = bg
        group.appendChild(r)
        lbl = CreateObject("roSGNode", "Label")
        lbl.translation = [20, i * 64]
        lbl.width = 400
        lbl.height = 52
        lbl.vertAlign = "center"
        lbl.color = fg
        lbl.font = "font:MediumBoldSystemFont"
        lbl.text = labels[i]
        group.appendChild(lbl)
    end for
end sub

sub paintStillButtons()
    group = m.stillButtons
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    labels = ["Keep watching", "Close"]
    x = 0
    for i = 0 to labels.Count() - 1
        w = len(labels[i]) * 13 + 48
        bg = "0xFFFFFF14"
        fg = "0xFFFFFFFF"
        if i = m.stillIdx
            bg = m.theme.accent
            fg = m.theme.on_accent
        end if
        r = CreateObject("roSGNode", "Rectangle")
        r.translation = [x, 0]
        r.width = w
        r.height = 56
        r.color = bg
        group.appendChild(r)
        lbl = CreateObject("roSGNode", "Label")
        lbl.translation = [x, 0]
        lbl.width = w
        lbl.height = 56
        lbl.horizAlign = "center"
        lbl.vertAlign = "center"
        lbl.color = fg
        lbl.font = "font:MediumBoldSystemFont"
        lbl.text = labels[i]
        group.appendChild(lbl)
        x = x + w + 20
    end for
end sub

' ------------------------------------------------------------ panels

' The Video node's own track lists (its embedded streams).
' On direct play the picks drive the node's own track
' fields and the sheet lists these. On a conversion the
' sheet lists the SERVER's tracks for the file instead
' (fetchServerTracks — the conversion's own stream
' carries one audio stream and no subtitles, so the
' node's lists could never offer another &audio= or any
' &burn=); these lists remain the sheet's fallback when
' the server's list didn't load. The audio-sync (delay)
' machinery of Android's sheet is not carried,
' player.md §9.
sub refreshTracks()
    m.audioTracks = []
    m.subTracks = []
    at = m.video.availableAudioTracks
    if at <> invalid and rkType(at) = "roArray" then m.audioTracks = at
    st = m.video.availableSubtitleTracks
    if st <> invalid and rkType(st) = "roArray" then m.subTracks = st
end sub

function trackLabel(t as dynamic, n as integer) as string
    if t <> invalid and rkType(t) = "roAssociativeArray"
        nm = hmPrimStr(t.Name)
        if nm = "" then nm = hmPrimStr(t.Language)
        if nm <> "" then return nm
    end if
    return "Track " + iplIntStr(n + 1)
end function

sub openPanel(kind as string)
    m.panel = kind
    m.panelIdx = 0
    buildPanelRows()
    ' land on the first selectable row
    for i = 0 to m.panelRowsData.Count() - 1
        k = m.panelRowsData[i].kind
        if k <> "header" and k <> "note" and k <> "suboff"
            m.panelIdx = i
            exit for
        end if
    end for
    m.panelGroup.visible = true
    paintPanel()
end sub

sub closePanel()
    m.panel = ""
    m.panelGroup.visible = false
    if m.cur <> invalid and m.cur.isVideo then pokeHud()
end sub

sub buildPanelRows()
    rows = []
    if m.panel = "tracks"
        m.panelTitle.text = "Audio & Subtitles"
        if onConversion() and m.serverTracksLoaded
            ' a conversion's sheet: the FILE's tracks from
            ' the server, rows carrying the server indices
            ' the picks reload with (&audio= / &burn=).
            ' A subtitle that can't be burned (a text sub,
            ' a sidecar) lists as a dimmed note row — it
            ' can't be drawn on a conversion at all.
            rows.Push({ kind: "header", label: "Audio", value: "" })
            sel = "  "
            if m.tcAudio = -1 then sel = "• "
            rows.Push({ kind: "audio", idx: -1, label: sel + "Default audio stream", value: "" })
            for i = 0 to m.serverAudio.Count() - 1
                t = m.serverAudio[i]
                sel = "  "
                if m.tcAudio = t.index then sel = "• "
                rows.Push({ kind: "audio", idx: t.index, label: sel + t.label, value: t.detail })
            end for
            rows.Push({ kind: "header", label: "Subtitles", value: "" })
            sel = "  "
            if m.tcBurn = -1 then sel = "• "
            rows.Push({ kind: "sub", idx: -1, label: sel + "Off", value: "" })
            for i = 0 to m.serverSubs.Count() - 1
                t = m.serverSubs[i]
                if t.burn >= 0
                    sel = "  "
                    if m.tcBurn = t.burn then sel = "• "
                    rows.Push({ kind: "sub", idx: t.burn, label: sel + t.label, value: t.detail })
                else
                    dv = t.detail
                    if dv <> "" then dv = dv + " · Not burnable"
                    if dv = "" then dv = "Not burnable"
                    rows.Push({ kind: "suboff", idx: -1, label: "  " + t.label, value: dv })
                end if
            end for
        else
            if onConversion()
                ' the server's track list didn't load (or
                ' hasn't yet): the node's own lists stand,
                ' and the sheet says so
                rows.Push({ kind: "note", label: "This stream's own tracks — the server's list didn't load.", value: "" })
            end if
            rows.Push({ kind: "header", label: "Audio", value: "" })
            sel = "  "
            if m.audioSel = invalid or m.audioSel = -1 then sel = "• "
            rows.Push({ kind: "audio", idx: -1, label: sel + "Default audio stream", value: "" })
            for i = 0 to m.audioTracks.Count() - 1
                sel = "  "
                if m.audioSel <> invalid and m.audioSel = i then sel = "• "
                rows.Push({ kind: "audio", idx: i, label: sel + trackLabel(m.audioTracks[i], i), value: "" })
            end for
            rows.Push({ kind: "header", label: "Subtitles", value: "" })
            sel = "  "
            if m.subSel = invalid or m.subSel = -1 then sel = "• "
            rows.Push({ kind: "sub", idx: -1, label: sel + "Off", value: "" })
            for i = 0 to m.subTracks.Count() - 1
                sel = "  "
                if m.subSel <> invalid and m.subSel = i then sel = "• "
                rows.Push({ kind: "sub", idx: i, label: sel + trackLabel(m.subTracks[i], i), value: "" })
            end for
        end if
    else if m.panel = "more"
        m.panelTitle.text = "More"
        if m.eqPrefs = invalid then m.eqPrefs = dpLoad()
        rows.Push({ kind: "more-eq", label: "Equalizer", value: pbEqLabel(m.eqPrefs) })
        rows.Push({ kind: "more-sleep", label: "Sleep timer", value: sleepLabel() })
        rows.Push({ kind: "more-startover", label: "Play from the start", value: "" })
        rows.Push({ kind: "more-stop", label: "Stop playing", value: "" })
    else if m.panel = "eq"
        m.panelTitle.text = "Equalizer"
        if m.eqPrefs = invalid then m.eqPrefs = dpLoad()
        onOff = "Off"
        if m.eqPrefs.eq_enabled then onOff = "On"
        rows.Push({ kind: "eqtoggle", label: "Equalizer", value: onOff })
        rows.Push({ kind: "header", label: "Preset", value: "" })
        for each p in pbEqPresets()
            sel = "  "
            if m.eqPrefs.eq_enabled and m.eqPrefs.eq_preset = p.key then sel = "• "
            rows.Push({ kind: "eqpreset", key: p.key, label: sel + p.label, value: "" })
        end for
        customSel = "  "
        if m.eqPrefs.eq_enabled and m.eqPrefs.eq_preset = "custom" then customSel = "• "
        rows.Push({ kind: "eqpreset", key: "custom", label: customSel + "Custom", value: "" })
        rows.Push({ kind: "header", label: "Bands", value: "" })
        gains = pbEqGainsFor(m.eqPrefs.eq_preset, m.eqPrefs.eq_custom)
        labels = pbEqBandLabels()
        for i = 0 to labels.Count() - 1
            rows.Push({ kind: "eqband", band: i, label: labels[i] + " Hz", value: psGainText(gains[i]) })
        end for
    end if
    m.panelRowsData = rows
end sub

function psGainText(v as float) as string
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

function sleepLabel() as string
    choices = sleepChoices()
    if m.sleepChoice < 0 or m.sleepChoice >= choices.Count() then return "Off"
    return choices[m.sleepChoice].label
end function

function sleepChoices() as object
    return [
        { mins: 0, label: "Off" },
        { mins: 15, label: "15 minutes" },
        { mins: 30, label: "30 minutes" },
        { mins: 45, label: "45 minutes" },
        { mins: 60, label: "60 minutes" },
        { mins: -1, label: "End of this item" }
    ]
end function

sub applySleepChoice()
    choices = sleepChoices()
    c = choices[m.sleepChoice]
    if c.mins = 0
        m.sleepEndsAtMs = 0&
        m.sleepAtEnd = false
    else if c.mins = -1
        m.sleepEndsAtMs = 0&
        m.sleepAtEnd = true
    else
        m.sleepEndsAtMs = psNowMs() + c.mins * 60000&
        m.sleepAtEnd = false
    end if
    paintAudioMeta()
end sub

sub paintPanel()
    group = m.panelRows
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    y = 0
    for i = 0 to m.panelRowsData.Count() - 1
        r = m.panelRowsData[i]
        if r.kind = "header"
            lbl = CreateObject("roSGNode", "Label")
            lbl.translation = [0, y + 8]
            lbl.width = 500
            lbl.height = 26
            lbl.color = "0xFFFFFF8F"
            lbl.font = "font:SmallBoldSystemFont"
            lbl.text = ucase(r.label)
            group.appendChild(lbl)
            y = y + 40
        else if r.kind = "note"
            lbl = CreateObject("roSGNode", "Label")
            lbl.translation = [0, y + 8]
            lbl.width = 500
            lbl.height = 26
            lbl.color = "0xFFFFFF8F"
            lbl.font = "font:SmallSystemFont"
            lbl.text = r.label
            group.appendChild(lbl)
            y = y + 40
        else
            bg = "0x00000000"
            fg = "0xFFFFFFFF"
            if r.kind = "suboff" then fg = "0xFFFFFF8F"
            if i = m.panelIdx
                bg = m.theme.accent
                fg = m.theme.on_accent
            end if
            rect = CreateObject("roSGNode", "Rectangle")
            rect.translation = [-12, y]
            rect.width = 524
            rect.height = 46
            rect.color = bg
            group.appendChild(rect)
            lbl = CreateObject("roSGNode", "Label")
            lbl.translation = [0, y]
            lbl.width = 360
            lbl.height = 46
            lbl.vertAlign = "center"
            lbl.color = fg
            lbl.font = "font:MediumSystemFont"
            lbl.text = r.label
            group.appendChild(lbl)
            if r.value <> ""
                val2 = CreateObject("roSGNode", "Label")
                val2.translation = [360, y]
                val2.width = 140
                val2.height = 46
                val2.vertAlign = "center"
                val2.horizAlign = "right"
                val2.color = fg
                val2.font = "font:MediumSystemFont"
                val2.text = r.value
                group.appendChild(val2)
            end if
            y = y + 52
        end if
    end for
end sub

sub panelMove(delta as integer)
    n = m.panelRowsData.Count()
    if n = 0 then return
    idx = m.panelIdx + delta
    while idx >= 0 and idx < n and (m.panelRowsData[idx].kind = "header" or m.panelRowsData[idx].kind = "note" or m.panelRowsData[idx].kind = "suboff")
        idx = idx + delta
    end while
    if idx >= 0 and idx < n
        m.panelIdx = idx
        paintPanel()
    end if
end sub

sub panelActivate()
    if m.panelRowsData.Count() = 0 then return
    r = m.panelRowsData[m.panelIdx]
    if r.kind = "audio"
        m.audioSel = r.idx
        if onConversion()
            ' a conversion bakes its audio in: the pick
            ' reloads through stream_transcode_url with
            ' &audio= (the default row writes no param)
            m.tcAudio = r.idx
            applyTranscodeTracks()
        else if r.idx >= 0
            m.video.audioTrack = iplIntStr(r.idx)
        end if
        buildPanelRows()
        paintPanel()
    else if r.kind = "sub"
        m.subSel = r.idx
        if onConversion()
            ' on a conversion a subtitle is burned in:
            ' &burn= through the same reload (Off writes
            ' no param)
            m.tcBurn = r.idx
            applyTranscodeTracks()
        else if r.idx >= 0
            m.video.subtitleTrack = iplIntStr(r.idx)
        else
            m.video.subtitleTrack = ""
        end if
        buildPanelRows()
        paintPanel()
    else if r.kind = "more-eq"
        openPanel("eq")
    else if r.kind = "more-sleep"
        m.sleepChoice = m.sleepChoice + 1
        if m.sleepChoice >= sleepChoices().Count() then m.sleepChoice = 0
        applySleepChoice()
        buildPanelRows()
        paintPanel()
    else if r.kind = "more-startover"
        closePanel()
        startOverCurrent()
    else if r.kind = "more-stop"
        closePanel()
        closePlayer()
    else if r.kind = "eqtoggle"
        m.eqPrefs.eq_enabled = not m.eqPrefs.eq_enabled
        dpSave(m.eqPrefs)
        buildPanelRows()
        paintPanel()
    else if r.kind = "eqpreset"
        m.eqPrefs.eq_enabled = true
        m.eqPrefs.eq_preset = r.key
        dpSave(m.eqPrefs)
        buildPanelRows()
        paintPanel()
    end if
end sub

' Left/right on an EQ band row: ±1 dB steps (Android's
' sliders are continuous; the port steps). Moving a band
' turns the preset into Custom from the current curve.
sub eqBandAdjust(delta as integer)
    if m.panel <> "eq" or m.panelRowsData.Count() = 0 then return
    r = m.panelRowsData[m.panelIdx]
    if r.kind <> "eqband" then return
    gains = pbEqGainsFor(m.eqPrefs.eq_preset, m.eqPrefs.eq_custom)
    v = gains[r.band] + delta * 1.0
    if v > 12.0 then v = 12.0
    if v < -12.0 then v = -12.0
    gains[r.band] = v
    m.eqPrefs.eq_enabled = true
    m.eqPrefs.eq_preset = "custom"
    m.eqPrefs.eq_custom = pbEqFormatCustom(gains)
    dpSave(m.eqPrefs)
    buildPanelRows()
    paintPanel()
end sub

' ------------------------------------------------------------ keys

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if m.closing then return true
    if m.ask <> invalid then return askKey(key)
    if m.choice <> invalid then return choiceKey(key)
    if m.stillWatching then return stillKey(key)
    if m.panel <> ""
        if key = "back"
            if m.panel = "eq" and m.panelFromMore
                openPanel("more")
            else
                closePanel()
            end if
            return true
        end if
        if key = "up" then panelMove(-1)
        if key = "down" then panelMove(1)
        if key = "left" then eqBandAdjust(-1)
        if key = "right" then eqBandAdjust(1)
        if key = "OK" then panelActivate()
        return true
    end if
    ' any other key is activity: the still-watching count
    ' starts over (the overlay's onActivity)
    m.autoRun = 0
    item = m.cur
    if item = invalid then return true
    if item.isVideo then return videoKey(key)
    return audioKey(key)
end function

function askKey(key as string) as boolean
    if key = "back"
        cancelAsk()
        return true
    end if
    if key = "up" or key = "down"
        m.askIdx = 1 - m.askIdx
        paintAskButtons()
        return true
    end if
    if key = "OK"
        answerAsk(m.askIdx = 0)
        return true
    end if
    return true
end function

function stillKey(key as string) as boolean
    if key = "left" or key = "right"
        m.stillIdx = 1 - m.stillIdx
        paintStillButtons()
        return true
    end if
    if key = "OK"
        if m.stillIdx = 0
            ' keepWatching: playNextVideo() — the count
            ' resets (auto=false) but the advance keeps
            ' autoplay semantics, so a resume ask it raises
            ' answers itself in 10 s
            m.stillWatching = false
            m.stillGroup.visible = false
            playNextVideo(false, true)
        else
            m.stillWatching = false
            m.stillGroup.visible = false
            closePlayer()
        end if
        return true
    end if
    if key = "back"
        m.stillWatching = false
        m.stillGroup.visible = false
        closePlayer()
        return true
    end if
    return true
end function

function videoKey(key as string) as boolean
    if key = "back"
        if m.hud
            showHud(false)
        else
            closePlayer()
        end if
        return true
    end if
    if key = "play"
        togglePlayPause()
        showHud(true)
        return true
    end if
    if key = "fastforward"
        skipBy(10000&)
        showHud(true)
        return true
    end if
    if key = "rewind"
        skipBy(-10000&)
        showHud(true)
        return true
    end if
    if not m.hud
        if key = "right"
            skipBy(10000&)
            showHud(true)
        else if key = "left"
            skipBy(-10000&)
            showHud(true)
        else if key = "OK" or key = "up" or key = "down"
            showHud(true)
        end if
        return true
    end if
    ' the HUD is up
    pokeHud()
    if key = "left"
        if m.zone = "seek"
            skipBy(-10000&)
        else if m.btnIdx > 0
            m.btnIdx = m.btnIdx - 1
            paintTransport()
        end if
    else if key = "right"
        if m.zone = "seek"
            skipBy(10000&)
        else if m.btnIdx < m.btns.Count() - 1
            m.btnIdx = m.btnIdx + 1
            paintTransport()
        end if
    else if key = "up"
        if m.zone = "buttons"
            m.zone = "seek"
            paintTransport()
            paintSeek()
        end if
    else if key = "down"
        if m.zone = "seek"
            m.zone = "buttons"
            paintTransport()
            paintSeek()
        end if
    else if key = "OK"
        if m.zone = "seek"
            togglePlayPause()
        else
            activateButton()
        end if
    end if
    return true
end function

function audioKey(key as string) as boolean
    if key = "back"
        closePlayer()
        return true
    end if
    if key = "play"
        togglePlayPause()
        return true
    end if
    if key = "fastforward"
        skipBy(10000&)
        return true
    end if
    if key = "rewind"
        skipBy(-10000&)
        return true
    end if
    if key = "left"
        if m.zone = "seek"
            skipBy(-10000&)
        else if m.zone = "buttons" and m.btnIdx > 0
            m.btnIdx = m.btnIdx - 1
            paintTransport()
        end if
        return true
    end if
    if key = "right"
        if m.zone = "seek"
            skipBy(10000&)
        else if m.zone = "buttons" and m.btnIdx < m.btns.Count() - 1
            m.btnIdx = m.btnIdx + 1
            paintTransport()
        end if
        return true
    end if
    if key = "up"
        if m.zone = "buttons"
            m.zone = "seek"
            paintTransport()
        else if m.zone = "queue"
            m.zone = "buttons"
            paintAudioQueue()
        end if
        return true
    end if
    if key = "down"
        if m.zone = "seek"
            m.zone = "buttons"
            paintTransport()
        else if m.zone = "buttons" and m.order.Count() > 1
            m.zone = "queue"
            m.queueIdx = 0
            paintAudioQueue()
        else if m.zone = "queue"
            shown = m.order.Count() - 1 - m.orderPos
            if shown > 6 then shown = 6
            if m.queueIdx < shown - 1
                m.queueIdx = m.queueIdx + 1
                paintAudioQueue()
            end if
        end if
        return true
    end if
    if key = "OK"
        if m.zone = "seek"
            togglePlayPause()
        else if m.zone = "buttons"
            activateButton()
        else if m.zone = "queue"
            targetPos = m.orderPos + 1 + m.queueIdx
            if targetPos < m.order.Count()
                m.orderPos = targetPos
                m.qIndex = m.order[targetPos]
                m.zone = "buttons"
                startItem(m.queue[m.qIndex], "next")
            end if
        end if
        return true
    end if
    return true
end function

sub activateButton()
    btns = m.btns
    if btns = invalid or m.btnIdx < 0 or m.btnIdx >= btns.Count() then return
    id = btns[m.btnIdx].id
    item = m.cur
    if item = invalid then return
    if item.isVideo
        if id = "playpause" then togglePlayPause()
        if id = "next" then playNextVideo(false, false)
        if id = "prev" then videoPrevious()
        if id = "startover" then startOverCurrent()
        if id = "tracks"
            refreshTracks()
            m.panelFromMore = false
            openPanel("tracks")
        end if
    else
        if id = "playpause" then togglePlayPause()
        if id = "next" then audioNext()
        if id = "prev" then audioPrevious()
        if id = "shuffle" then toggleShuffle()
        if id = "repeat"
            m.repeatMode = pbRepeatCycle(m.repeatMode)
            paintTransport()
            paintAudioQueue()
        end if
        if id = "more"
            m.panelFromMore = true
            openPanel("more")
        end if
    end if
end sub
