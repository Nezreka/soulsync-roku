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
' DIVERGENCE (marked): no playback-speed control —
' re-verified Dec 11, 2026 against Roku's Video node
' reference (developer.roku.com): the node's documented
' field list carries no rate / playbackSpeed field. A
' developer-forum thread reports an undocumented
' playbackSpeed property that works on some models
' (e.g. 4800X) with stereo-only audio problems and no
' way to detect support, so the deck's Speed pill is
' omitted rather than faked or shipped blind. No audio
' sync (the transcode delay machinery), no minimize /
' PiP (Back closes with the close save), no cast, no
' downloads / offline copies, no rate prompts (the
' Like button, chips row, lyrics (Dec 13: line-synced,
' no word-by-word lighting) and the real waveform ARE
' ported; the visualizer ports in its subset form — see
' the divergence on pbVizState). Live TV channels surf
' inside the player (Dec 13: CH - / CH + read the live
' lineup once and tune the neighbour); SoulSync's own
' guide channels don't (their schedule lives on the
' guide task, not here). No queue refill inside the
' player (the guide hands
' its queue at tune time), party
' items play as given without party state sync (the party
' room is its own milestone).
' DIVERGENCE (marked): the saved-point lookup at a start
' rides ApiTask's 10 s deadline, not Android's 1.5 s
' withTimeoutOrNull shrug; a slow server delays the start
' (the loading face shows) where Android starts at 0.
' The volume (0 to 150 %): the Video node only knows mute, so
' anything else between 0 and 100, or above, is made by the
' server while it plays (volumelogic). For the same reason,
' DIVERGENCE (marked): the sleep timer's last-10 s volume
' fade doesn't run; the stop itself is on time. The sleep options cycle in
' the More list (Off / 15 / 30 / 45 / 60 minutes / End of
' this item) — the coordinator's two modes, a port surface
' in place of Android's sheet.
' DIVERGENCE (marked): Roku offers no audio DSP, so the
' Equalizer and the even loudness are made by the server for
' a song of the library, the way a volume is (volumelogic;
' docs/pages/audio-player.md §5).
' DIVERGENCE (marked): the scrub step ladder (10 s, then
' 30 s, then a minute / a hundredth of the title) is fed
' by presses counted inside the current preview burst:
' Roku key events carry no repeatCount, so burst position
' stands in for Android's OS repeat count.
' DIVERGENCE (marked): the deck's design pass (Dec 11,
' 2026) ports the TV overlay's look and its wireable
' features — the gradient deck, the wavy timeline, skip
' intro / recap / credits, chapters, the tracks sheet's
' VIDEO QUALITY section (HLS rungs + versions), trickplay
' scrub previews, the actionable Up Next card and resume
' chip, the audio face's Like — but not the in-player
' party sync or UI, the social layer (reactions / heat /
' Send), the video face's in-player Info and Report
' sheets until Dec 13 (now the deck's Info and Report
' pills, Android's TvRightPills), the rate-at-end stars
' until Dec 13 (now rateTick / paintRate, review writing
' left to the phone and web).
' They are follow-ups, not silent drops. The audio
' face's Info and Report sheets port as the music More
' rows' sheets.
' The subtitle subsystems (Dec 12, 2026) ARE in: the
' tracks sheet carries the server's text subtitles with
' app-drawn WebVTT cues and the SubtitleDelayControl,
' the Find Subtitles tab (provider search + download)
' and the AI subtitle row with its job polling — the
' logic lives in source/player/subslogic.brs, the state
' in this screen (Android's ServerSubtitleState).
' DIVERGENCE (marked): Android's AudioSyncLinkRow is
' NOT ported — the row alone would be a dead link. Its
' whole subsystem (the AudioDelay store, the converter
' re-open with &delay=, the deck's Sync pill and the
' floating sync card) is the audio sync the port has
' never carried (see the refreshTracks note below);
' it stays a build of its own.

sub init()
    root = m.top.findNode("video")
    m.video = root
    ' the brightness setting dims the picture (it was saved but never shown)
    m.videoDim = m.top.findNode("videoDim")
    applyBrightness()
    m.audioFace = m.top.findNode("audioFace")
    m.audioBg = m.top.findNode("audioBg")
    m.skinStage = m.top.findNode("skinStage")
    m.skinStage.observeField("look", "onSkinLook")
    m.audioBase = m.top.findNode("audioBase")
    m.audioSeekGroup = m.top.findNode("audioSeekGroup")
    m.audioTransportGroup = m.top.findNode("audioTransportGroup")
    m.hudGroup = m.top.findNode("hudGroup")
    m.deckBase = m.top.findNode("deckBase")
    m.deckTimeline = m.top.findNode("deckTimeline")
    m.deckTransport = m.top.findNode("deckTransport")
    m.chipGroup = m.top.findNode("chipGroup")
    m.cueGroup = m.top.findNode("cueGroup")
    m.cueContent = m.top.findNode("cueContent")
    m.skipGroup = m.top.findNode("skipGroup")
    m.upNextGroup = m.top.findNode("upNextGroup")
    m.seekPillGroup = m.top.findNode("seekPillGroup")
    m.bufferGroup = m.top.findNode("bufferGroup")
    m.errGroup = m.top.findNode("errGroup")
    m.centerLabel = m.top.findNode("centerLabel")
    m.panelGroup = m.top.findNode("panelGroup")
    m.panelScrim = m.top.findNode("panelScrim")
    m.panelBgNode = m.top.findNode("panelBg")
    m.chapGroup = m.top.findNode("chapGroup")
    m.vmGroup = m.top.findNode("vmGroup")
    m.vmScrim = m.top.findNode("vmScrim")
    m.vmContent = m.top.findNode("vmContent")
    m.panelRows = m.top.findNode("panelRows")
    m.askGroup = m.top.findNode("askGroup")
    m.askBg = m.top.findNode("askBg")
    m.askButtons = m.top.findNode("askButtons")
    m.choiceGroup = m.top.findNode("choiceGroup")
    m.choiceCardBg = m.top.findNode("choiceCardBg")
    m.choiceTitle = m.top.findNode("choiceTitle")
    m.choiceMessage = m.top.findNode("choiceMessage")
    m.choiceNote = m.top.findNode("choiceNote")
    m.choiceButtons = m.top.findNode("choiceButtons")
    m.stillGroup = m.top.findNode("stillGroup")
    m.endRetGroup = m.top.findNode("endRetGroup")
    m.endRetText = m.top.findNode("endRetText")
    m.stillContent = m.top.findNode("stillContent")
    m.pipGroup = m.top.findNode("pipGroup")
    m.tickTimer = m.top.findNode("tickTimer")
    m.hudTimer = m.top.findNode("hudTimer")
    m.vizTimer = m.top.findNode("vizTimer")
    m.holdTimer = m.top.findNode("holdTimer")
    m.repGroup = m.top.findNode("repGroup")
    m.repCard = m.top.findNode("repCard")
    m.kbGroup = m.top.findNode("kbGroup")
    m.kb = m.top.findNode("kb")
    m.kbTitle = m.top.findNode("kbTitle")
    m.kbDoneBtn = m.top.findNode("kbDoneBtn")
    m.kbDoneBg = m.top.findNode("kbDoneBg")

    m.theme = thDefaultTheme()
    m.baseUrl = ""
    m.sessionId = ""
    m.revoked = false
    m.attempt = 0
    m.gameRetryAt = 0&
    m.gameRetries = 0

    ' the parked (mini player) session state: false while this
    ' player owns the screen; enterPark flips it when the audio
    ' face's Back dismisses the "sheet" (Android keeps the
    ' session alive under browsing — PlaybackCoordinator outlives
    ' the sheet) or when an in-player navigation parks a video.
    ' While parked the shell reparents this node under its
    ' session host and renders the mini surfaces from
    ' sessionInfo; the tick keeps running (presence, saves,
    ' end-of-item advance all continue, exactly like Android's
    ' coordinator ticking under browse screens).
    m.parked = false
    m.sessionKey = ""
    m.pipKey = ""
    m.pipFocused = false
    m.pipHit = invalid
    m.parkArtStash = [] ' remote posters released while parked (releaseParkArt)

    ' engine state (PlaybackCoordinator's fields)
    m.queue = []
    m.qIndex = 0
    m.order = []
    m.quN = 1 ' the number the queue's next new row gets (queuelogic)
    m.quPick = invalid ' the row the queue's menu was opened on
    m.undo = invalid ' the queue before its last change, and what that was
    m.flow = invalid ' an order by sound on its way (quFlowAsk)
    m.flowN = 0
    m.ranOut = false ' the last song has ended and nothing came after it
    m.orderPos = 0
    m.history = []
    m.cur = invalid
    m.holds = {}
    m.autoRun = 0
    m.shuffleOn = false
    m.repeatMode = "off"
    m.keep = invalid ' what a queue running low asked for (keepNew)
    m.dj = invalid ' the DJ beside this queue (djNew)
    djNew()
    m.miss = { off: false, found: {}, asks: {}, n: 0, passed: 0, dir: 1 } ' songs that aren't in the library (startMissing)
    m.settings = { autoplay_next: true, still_watching_after: 3, ask_resume: invalid, keep_music_going: false }

    ' per-item state
    m.guideNext = invalid
    m.guideQueueOnly = false
    m.playing = false
    m.posMs = 0&
    m.playableOutcome = ""
    m.durMs = 0&
    m.lastBeatMs = 0&
    m.lastSaveMs = 0&
    m.wasPlaying = false
    m.watchedMarked = false
    m.retried = false
    m.ended = false
    ' an ended video's way back to its page (pbEndReturn):
    ' the wait, and the request handed to the shell on close
    m.endRet = invalid
    m.endReturnReq = invalid
    m.endRetLast = ""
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
    m.landMs = 0& ' the spot a stream is still loading at
    m.transcodeUrl = "" ' stream_transcode_url, resolved
    m.playQuality = invalid ' the playable answer's quality badges (pbParseQuality)
    m.serverHls = false ' playable said token_transcode_hls
    m.convHls = false ' the loaded address is the converter's HLS
    m.fallbackUrl = "" ' stream_fallback_url, resolved
    m.fallbackUsed = false
    m.playableFetchedMs = 0& ' when the answer in hand arrived
    m.tcAudio = -1 ' the conversion's picked audio (-1 default)
    m.tcQuality = "" ' the quality picked on the converter's HLS ("" none: what playable chose)
    m.tcBurn = -1 ' the conversion's burned subtitle (-1 none)
    m.tcSeek = invalid ' a /start call in flight
    m.confirmAnswer = "" ' the 4K answer given for this item ("" = not asked)
    m.choice = invalid ' the 4K sheet's state while it is up
    m.caps = invalid ' the caps AA behind capsQuery (the 4K default pick reads it)
    m.streamMime = "" ' the playable answer's mime (the node's StreamFormat)
    m.vol = volState() ' how loud it plays (volumelogic)
    m.hold = invalid ' a key held down: { what: "volume"|"seek", dir }
    m.trackAgain = invalid ' tracks to pick again once the file's own list is in (tracksToFile)
    m.pick = invalid ' the tracks this profile starts with, as the server says (takePick)
    m.pickOver = false ' the pick is done, or somebody picked by hand
    m.firstTrack = "" ' the audio track the file started with, once another was picked
    m.trackVia = false ' the audio track picked comes through the converter: the node doesn't list it
    m.durEstimate = false ' durMs is a conversion estimate, not a real duration
    m.serverAudio = [] ' the file's audio tracks, from the server (a conversion's sheet)
    m.serverSubs = [] ' the file's subtitle tracks, from the server
    m.serverTracksLoaded = false
    m.tracksKey = "" ' the item the server tracks in hand belong to
    m.startAuto = false ' the current launch came from autoplay
    m.chosenUrl = "" ' the address the current non-session playback came from (playable's pick, a fallback switch, a track-pick reload): what the quality sheet's Direct row returns to. For a conversion this is the conversion address itself — the direct-equivalent, there being no direct file stream behind it
    m.hdrSupported = false ' the caps' hdr flag, for HLS starts

    ' the design pass's per-item state (reset in launch):
    ' skip markers + their session rules, chapters,
    ' trickplay, the HLS quality session, versions
    ' "how was it?" at the end: the strip's state, titles it
    ' timed out on this player, the social prefs (read once),
    ' and its own top-most group
    m.rate = invalid
    m.rateTimedOut = {}
    m.rateSocial = invalid
    m.rateGroup = invalid
    ' the live lineup CH - / CH + step through (read once)
    m.surfList = invalid
    m.guideSurf = invalid
    m.surfPending = invalid
    ' the song's lyrics and real levels (the audio face)
    m.lyrics = []
    m.lyricShown = -2
    m.lyricSel = 0
    m.lyricsGroup = invalid
    m.middle = "lyrics"
    m.middleShown = ""
    m.waveBars = invalid
    m.waveRetryAt = 0&
    m.waveRetried = false
    m.markers = []
    m.skipDeclined = {} ' span keys declined this item (undo / seek-back)
    m.skippedSpans = {} ' span keys already skipped this item
    m.autoSkip = invalid ' an armed auto-skip { key, atMs, skip }
    m.undoSkip = invalid ' a fired auto-skip's undo { skip, untilMs }
    m.videosStarted = 0 ' non-trailer videos this player run (the first intro never auto-skips)
    m.skipModes = { intro: "ask", credits: "ask", recap: "ask" }
    m.chapters = []
    m.trickplay = invalid ' the trickplay manifest AA, when the server has one
    m.hlsCaps = invalid ' the HLS capabilities answer, once per player
    m.hlsCapsLoaded = false
    m.hls = invalid ' a running quality session { sessionId, quality }
    m.hlsStartSec = 0.0 ' a quality session's clock offset
    m.hlsPending = invalid ' an hls/start in flight { atMs, quality, seq }
    m.hlsStartSeq = 0 ' hls/start calls carry their own seq, not m.attempt (see startHlsAt)
    m.hlsProbe = invalid ' the playlist probe wait { path, absUrl, tries, inFlight, nextMs, firedMs }
    m.versions = []
    m.versionsLoaded = false
    m.versionsLoading = false
    m.selVersionFileId = "" ' the version the sheet marks current
    m.preview = invalid ' a scrub preview { targetMs, lastMs, repeats }
    m.bufferingSinceMs = 0& ' when the current buffering stretch began
    m.still = { posMs: -1&, sinceMs: 0& } ' the spot the clock last saw, and since when (pbEndStuck)
    m.errorCard = invalid ' the error card { msg, idx } while it is up
    m.seekPillUntilMs = 0& ' the seek feedback pill's expiry
    m.popup = "" ' the focused over-picture popup: "", "skip", "undo", "upnext", "chip"
    m.chipShown = false ' the video resume chip's painted state
    m.audioChipShown = false ' the audio resume chip's painted state
    m.bufSpinner = invalid ' the buffering card's spinner node, built once
    ' the per-tick painters' change gates (the buffering
    ' card's bufKey pattern): a painter rebuilds only
    ' when its key moves
    m.upNextKey = ""
    m.chipKey = ""
    m.skipKey = ""
    m.deckKey = ""
    m.timelineKey = ""
    m.sleepChipKey = "" ' the audio face's sleep chip text as last painted
    m.faceFactsKey = "" ' and its quality and length
    m.panelScroll = 0 ' the panel's scroll offset in px (the sheets' layout pass)
    m.chapIdx = 0 ' the chapters sheet's focused card
    ' the design pass's real-focus registries: every rebuilt
    ' sheet registers its focusable row nodes here (the
    ' gate / profile-sheet pattern: real nodes, real focus,
    ' a style pass keyed on the tracked index)
    m.panelNodes = [] ' panel row entries { node, row, parts }
    m.chapNodes = [] ' chapter card entries { node, ring, label }
    m.askNodes = [] ' resume-ask row entries { node, bg, icon, label }
    m.choiceNodes = [] ' 4K-choice row entries { node, bg, label }
    m.stillNodes = [] ' still-watching pill entries { node, idx }
    m.errNodes = [] ' error pill entries { node, pill }
    m.queueNodes = [] ' audio queue row entries { node, ring, pos }
    m.chipNode = invalid ' the audio resume chip's focusable node

    ' the audio face's liked-tracks state (the music
    ' screens' LikedTracksState, seeded the same way)
    m.likedState = { ids: {}, keys: {} }
    m.likedLoaded = false
    m.likedLoading = false
    m.likePendings = {}

    ' the music More rows' state (the tvMusicMoreActions
    ' delta: playlist picker, radio, sonic adventure,
    ' visualizer, song info, report)
    m.plist = invalid ' the picker { phase, playlists } while its panel is up
    m.plistAdded = {} ' playlist ids added this picker session (the sheet's addedIds)
    m.sheet = invalid ' the music pages' sheet, for the adventure (openAdventure)
    m.sheetUp = false
    m.infoPanel = invalid ' the info sheet { phase, info, errorText, watched } while its panel is up
    m.report = invalid ' the report dialog's state while it is up (see openReport)
    m.repItems = [] ' report dialog focus items { node, kind, cx, cy, parts }
    m.repIdx = 0
    m.repDoneAtMs = 0& ' the sent state's auto-dismiss deadline
    m.kbOpen = false ' the text keyboard (the report's note)
    m.kbField = "" ' "reportnote"
    m.lastHttpCode = 0 ' the last API answer's status (the info sheet's error text reads it)
    m.lastResponseBody = ""
    ' the visualizer (see pbVizState's divergence note):
    ' shown when "Music visuals" says so (usePrefs); the
    ' frame state eases in the
    ' viz timer, the nodes rebuild with the face's cover
    m.showViz = false
    m.vizThemeIdx = 0
    m.vizState = pbVizState()
    m.vizSeen = { posMs: -1&, atMs: 0& } ' the song's spot between two answers of the node (pbVizPos)
    m.vizLevels = invalid ' the song's own levels (pbVizLevels), invalid when nobody measured it
    m.vizNodes = invalid ' { kind, bars, capsT, capsB, rings, dots } for the live theme
    m.vizGroup = invalid ' the live surface group
    m.skinLook = invalid ' the skin's colours for this song (onSkinLook), invalid until SkinStage says
    m.skinUp = invalid ' the skin SkinStage has
    m.skinShelf = invalid ' ours, read when first needed
    m.skinShared = [] ' { skin, from }: what people here share
    m.skinSong = "" ' the song SkinStage was last told
    m.vizPaintKey = "" ' theme|item the surface was last painted for (its fade runs once per key)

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
    m.panelReturnIdx = 0 ' the More row a sub-sheet returns focus to
    m.curAddressFromToken = false
    m.hud = false
    m.panel = "" ' "", "tracks", "video", "more", "eq"
    m.panelRowsData = []
    m.panelIdx = 0
    ' the video More panel's state (invalid while closed)
    m.vm = invalid
    m.vmDecodeTask = invalid
    m.vmNodes = []
    m.vmFocus = { section: 0, card: 0 }
    m.vmCardIdx = {}
    m.vmRail = {}
    m.vmKinds = []
    m.vmScroll = 0
    m.vmClosedAtMs = 0&
    m.zone = "buttons" ' "seek" or "buttons" or "queue"
    m.btnIdx = 2 ' play/pause
    m.audioLanded = false
    m.queueIdx = 0
    m.centerUntilMs = 0&
    m.sleepEndsAtMs = 0&
    m.sleepAtEnd = false
    m.sleepChoice = 0
    m.eqPrefs = dpDefaults() ' what's kept on this roku (usePrefs)
    m.eqLine = invalid ' the line under the equalizer's name while its sheet is up
    m.audioTracks = []
    m.subTracks = []
    ' the server-subtitle state (ServerSubtitleState):
    ' the item's server subs, the one showing, its cues
    ' and the delay control's save state
    m.ssSubs = []
    m.ssLoaded = false
    m.ssSel = invalid
    m.ssCues = []
    m.ssLoadingCues = false
    m.ssCueError = ""
    m.ssDelayMs = 0
    m.ssDelaySave = invalid
    m.ssCueSeq = 0
    m.ssCueText = ""
    m.ssCueRaised = false
    m.tracksInFlight = false
    m.tracksSeq = 0
    m.plays = invalid ' the file that plays: { itemType, itemId, part } (copyPlays)
    ' the tracks sheet's tab ("tracks" / "search") and
    ' the in-row sub-focus (tab toggle, chips, pills)
    m.panelTab = "tracks"
    m.panelSubIdx = 0
    ' the Find Subtitles tab's state (SubtitleSearch)
    m.subLang = "en"
    m.subCandidates = []
    m.subSearching = false
    m.subStatus = ""
    m.subBusy = false
    m.subSearchSeq = 0
    m.subDlPending = false
    ' the AI subtitle state (AiSubtitleUiState + the
    ' job polling ServerSubtitleState runs)
    m.aiJob = invalid
    m.aiLang = "en"
    m.aiMessage = ""
    m.aiAvailable = true
    m.aiWhy = ""
    m.aiBusy = false
    m.aiSeq = 0
    m.aiFetchLang = ""
    m.aiPolling = false
    m.aiPollMs = 0&
    m.aiWantMade = false
    m.aiStartLang = ""
    ' a jobs fetch fired by the poll reads quietly (a
    ' failed poll surfaces nothing; a failed load does)
    m.aiFetchQuiet = false

    m.video.observeField("state", "onVideoState")
    m.video.observeField("position", "onVideoPosition")
    ' real-focus sync for the rebuilt sheets: focus landing
    ' on a row without a key-driven move (the first focus,
    ' a repaint's restore) syncs the tracked index + style
    m.panelRows.observeField("focusedChild", "onPanelFocus")
    m.chapGroup.observeField("focusedChild", "onChapFocus")
    m.vmContent.observeField("focusedChild", "onVmFocus")
    m.askButtons.observeField("focusedChild", "onAskFocus")
    m.choiceButtons.observeField("focusedChild", "onChoiceFocus")
    m.stillContent.observeField("focusedChild", "onStillFocus")
    m.errGroup.observeField("focusedChild", "onErrFocus")
    m.audioBase.observeField("focusedChild", "onAudioFaceFocus")
    m.tickTimer.observeField("fire", "onTick")
    m.hudTimer.observeField("fire", "onHudTimer")
    m.vizTimer.observeField("fire", "onVizTick")
    m.holdTimer.observeField("fire", "onKeyHold")
    m.repCard.observeField("focusedChild", "onRepFocus")
    m.kbDoneBtn.observeField("focusedChild", "onKbDoneFocus")
    ' the motion engine (animlogic.brs, docs/motion-study.md)
    anInit()
    m.anTimer.observeField("fire", "anTimerFired")
    ' playRequest is observed from startPlayer on, not here: the shell
    ' sets the field and then calls startPlayer, which begins it; an
    ' observer from init could fire after that and start the same
    ' request a second time (two progress asks, the second landing on
    ' the playable start's pendingStart: beginWith via=invalid crash)
end sub

sub anTimerFired()
    tags = anStep()
    for each t in tags
        anHandleDone(t)
    end for
end sub

' Tween completions: a faded-out surface hides when its
' flight lands — each hide is guarded by the surface's
' own state, so a reopen (which cancels the flight)
' makes the tag a no-op.
sub anHandleDone(tag as string)
    if tag = "panelout"
        if m.panel = "" then m.panelGroup.visible = false
    else if tag = "chapout"
        if m.panel = "" then m.chapGroup.visible = false
    else if tag = "askout"
        if m.ask = invalid then m.askGroup.visible = false
    else if tag = "choiceout"
        if m.choice = invalid then m.choiceGroup.visible = false
    else if tag = "hudout"
        if not m.hud then m.hudGroup.visible = false
    else if tag = "upnextout"
        if m.upNextKey = "off"
            while m.upNextGroup.getChildCount() > 0
                m.upNextGroup.removeChildIndex(0)
            end while
            m.upNextGroup.visible = false
        end if
    end if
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
    m.baseUrl = vaultPlaceBase(record)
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
    usePrefs(dpLoad())
    req = m.top.playRequest
    if req <> invalid
        takeGuideSurf(req)
        beginRequest(req)
    end if
    m.top.observeField("playRequest", "onPlayRequestField")
    m.tickTimer.control = "start"
    updateVizTimer()
end sub

sub applySettings()
    s = m.top.settingsData
    if s = invalid or rkType(s) <> "roAssociativeArray" then return
    if s.DoesExist("autoplay_next") then m.settings.autoplay_next = hmBoolOrDef(s.autoplay_next, true)
    if s.DoesExist("still_watching_after") then m.settings.still_watching_after = hmIntOrDef(s.still_watching_after, 3)
    if s.DoesExist("ask_resume") then m.settings.ask_resume = s.ask_resume
    if s.DoesExist("video_loudness") then m.vol.filmLevel = hmBoolOrDef(s.video_loudness, false)
    if s.DoesExist("subtitle_language") then m.settings.subtitle_language = hmPrimStr(s.subtitle_language)
    applyMusicSettings()
    if s.DoesExist("skip_intro") then m.skipModes.intro = hmPrimStr(s.skip_intro)
    if s.DoesExist("skip_credits") then m.skipModes.credits = hmPrimStr(s.skip_credits)
    if s.DoesExist("skip_recap") then m.skipModes.recap = hmPrimStr(s.skip_recap)
end sub

' what's kept on this roku for the music: the equalizer, and what now
' playing shows
sub usePrefs(prefs as object)
    m.eqPrefs = prefs
    at = pbMusicVisualIdx(prefs.music_visual)
    m.showViz = at > 0
    if at > 0 then m.vizThemeIdx = at - 1
    volSoundSet(prefs)
    if m.panel <> "looks" then skinUse(skinPicked(prefs))
end sub

sub changePrefs(changes as object)
    usePrefs(dpChange(changes))
    m.top.prefsChanged = true
end sub

' the settings page changed them while the music plays on behind it
sub readDevicePrefs()
    usePrefs(dpLoad())
    volSay()
end sub

' these also follow the settings page while a song plays on behind it
sub applyMusicSettings()
    s = m.top.settingsData
    if s = invalid or rkType(s) <> "roAssociativeArray" then return
    if s.DoesExist("keep_music_going") then m.settings.keep_music_going = hmBoolOrDef(s.keep_music_going, false)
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
        ' in Roku's own names: "h264", "h265" and "main10" are
        ' unknown to it and answer no on every device
        h264 = diDecodesTo(di, "mpeg4 avc", "high")
        hevc = diDecodesTo(di, "hevc", "main")
        ten = diDecodesTo(di, "hevc", "main 10")
        av1 = diDecodesTo(di, "av1", "main")
        vp9 = diDecodesTo(di, "vp9", "profile 0")
        raw.canH264 = h264 > 0
        raw.canHevc = hevc > 0
        raw.canHevcMain10 = ten > 0
        raw.canAv1 = av1 > 0
        raw.canVp9 = vp9 > 0
        raw.decodesH = 0
        for each h in [h264, hevc, ten, av1, vp9]
            if h > raw.decodesH then raw.decodesH = h
        end for
        raw.canAc3 = diCanDecodeAudio(di, "ac3")
        raw.canEac3 = diCanDecodeAudio(di, "eac3")
        ' does a receiver or a soundbar get the Dolby as it is?
        through = di.CanDecodeAudio({ codec: "ac3", PassThru: 1 })
        if rkType(through) = "roAssociativeArray" then m.vol.receiver = hmBoolOrDef(through.result, false)
        ' the panel's hdr (Roku OS 9+). no answer: the Main10
        ' probe stands in (pbCapsFromDevice)
        props = di.GetDisplayProperties()
        if props <> invalid and rkType(props) = "roAssociativeArray"
            raw.displayHdr = hmBoolOrDef(props.Hdr10, false) or hmBoolOrDef(props.DolbyVision, false) or hmBoolOrDef(props.HLG, false) or hmBoolOrDef(props.Hdr10Plus, false)
            raw.displayDv = hmBoolOrDef(props.DolbyVision, false)
        end if
        ' dolby vision decode (Roku's spec names dvhe.05 for hevc);
        ' asked both ways firmware spells it
        raw.canDv = diCanDecode(di, "hevc", "dvhe.05", "5.1") or diCanDecode(di, "dvhe", "dvhe.05", "5.1")
    end if
    capsAA = pbCapsFromDevice(raw)
    m.caps = capsAA
    m.capsQuery = pbCapsQuery(capsAA)
    ' Home's hero preview asks playable with the same declaration
    ' (HomeHero.brs): without it the server keeps the browser's
    ' rules and the clip is skipped more than it needs to be
    if not m.global.hasField("rkCapsQuery") then m.global.addFields({ rkCapsQuery: "" })
    m.global.rkCapsQuery = m.capsQuery
    m.hdrSupported = hmBoolOrDef(capsAA.hdr, false)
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

' The tallest picture of this codec the device decodes: level
' 5.x is 2160 lines, 4.x is 1080 (a stick for a 1080p TV says
' no to 5.1 and still plays every 1080p file). 0: not at all.
function diDecodesTo(di as object, codec as string, profile as string) as integer
    for each level in ["5.1", "5.0"]
        if diCanDecode(di, codec, profile, level) then return 2160
    end for
    for each level in ["4.2", "4.1"]
        if diCanDecode(di, codec, profile, level) then return 1080
    end for
    return 0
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
    updateVizTimer()
    takeGuideSurf(req)
    beginRequest(req)
end sub

' Home's Favorite Channels row hands its channels along with the tune
' (GET /guide/favorites/now): CH - / CH + cycle them. Any other pick
' drops them.
sub takeGuideSurf(req as object)
    m.guideSurf = invalid
    if req.DoesExist("guideSurf") and rkType(req.guideSurf) = "roAssociativeArray"
        gs = req.guideSurf
        if gs.channels <> invalid and rkType(gs.channels) = "roArray" and gs.channels.Count() > 1 then m.guideSurf = gs
    end if
end sub

' ------------------------------------------------------------ starts

' A fresh pick (PlaybackCoordinator.playVideo / playAudio
' entry): the video history and the still-watching count
' start over, the item's start-over hold clears.
sub beginRequest(req as object)
    built = pbQueueFromRequest(req)
    m.queue = built.queue
    m.undo = invalid
    ' an order on its way was for the queue before
    if m.flow <> invalid then m.centerUntilMs = psNowMs()
    m.flow = invalid
    m.qIndex = 0
    m.history = []
    m.autoRun = 0
    m.stillWatching = false
    m.stillGroup.visible = false
    first = built.first
    ' a mute ends with what it was made for
    volKeep()
    m.vol.kind = ""
    keepNew()
    ' a shuffle over more songs than a queue holds
    if rkType(req.songSource) = "roAssociativeArray" then m.keep.source = req.songSource
    pbHoldClear(m.holds, pbHoldKey(first))
    if first.isVideo
        m.order = []
        m.orderPos = 0
    else
        buildAudioOrder(0)
    end if
    startItem(first, "fresh")
    if hmPrimStr(req.note) <> "" then showCenter(req.note)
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
    m.gameRetryAt = 0&
    m.gameRetries = 0
    m.startAuto = (via = "auto")
    m.miss.dir = 1
    if via = "prev" then m.miss.dir = -1
    m.ask = invalid
    m.choice = invalid
    m.liveWait = invalid
    m.tcSeek = invalid
    m.askGroup.visible = false
    m.choiceGroup.visible = false
    m.ended = false
    m.ranOut = false
    m.endRet = invalid
    if m.endRetGroup <> invalid then m.endRetGroup.visible = false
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
    ' a delay save the item being left still owes goes
    ' out first, while m.cur is still that item and the
    ' save's path is its own (Android's state flushes
    ' its debouncer when the state is disposed, and an
    ' item change disposes it — closePlayer flushes the
    ' same way)
    ssFlushDelay()
    volItem(item.isVideo)
    it = {}
    for each k in item
        it[k] = item[k]
    end for
    it.resumeMs = startMs
    it.resumedFromMs = chipFromMs
    m.cur = it
    m.posMs = startMs
    m.landMs = 0&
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
    ' the server-track state is per item too: the lists
    ' in hand, the loaded flag, the key they belong to,
    ' and the in-flight flag. Left over, the old item's
    ' lists would serve the new item's tracks sheet —
    ' and a tracks answer still in flight for the old
    ' item lands stale (its seq no longer matches), so
    ' the flag must clear here or fetchServerTracks
    ' early-returns for the life of this node.
    m.serverAudio = []
    m.serverSubs = []
    m.serverTracksLoaded = false
    m.tracksKey = ""
    m.tracksInFlight = false
    m.tracksSeq = m.tracksSeq + 1
    m.plays = invalid
    m.pick = invalid
    m.pickOver = false
    ' "End of this item" is spent with the item: left
    ' armed, it would pause the NEXT item at its end
    ' for a choice made about this one, and the sleep
    ' row would go on naming it. The timed sleep (an
    ' absolute end) is the coordinator's and persists.
    if m.sleepAtEnd
        m.sleepAtEnd = false
        m.sleepChoice = 0
    end if
    ' a fresh ServerSubtitleState per item: the server
    ' subs, the selection, the cues and the tab state
    ' all start over (Android creates the state per
    ' item; the search tab likewise resets on entry)
    m.ssSubs = []
    m.ssLoaded = false
    m.ssSel = invalid
    m.ssCues = []
    m.ssLoadingCues = false
    m.ssCueError = ""
    m.ssDelayMs = 0
    m.ssDelaySave = invalid
    m.ssCueSeq = m.ssCueSeq + 1
    m.ssCueText = ""
    m.ssCueRaised = false
    m.cueGroup.visible = false
    m.panelTab = "tracks"
    m.panelSubIdx = 0
    m.subLang = pbSubLangStart(m.settings)
    m.subCandidates = []
    m.subSearching = false
    m.subStatus = ""
    m.subBusy = false
    m.subSearchSeq = m.subSearchSeq + 1
    m.subDlPending = false
    m.aiJob = invalid
    m.aiLang = "en"
    m.aiMessage = ""
    m.aiAvailable = true
    m.aiWhy = ""
    m.aiBusy = false
    m.aiSeq = m.aiSeq + 1
    m.aiFetchLang = ""
    m.aiPolling = false
    m.aiPollMs = 0&
    m.aiWantMade = false
    m.aiStartLang = ""
    m.aiFetchQuiet = false
    m.playKind = "direct"
    m.streamBaseUrl = ""
    m.transStartSec = 0.0
    m.transcodeUrl = ""
    m.playQuality = invalid
    m.serverHls = false
    m.fallbackUrl = ""
    m.fallbackUsed = false
    m.playableFetchedMs = 0&
    m.tcAudio = -1
    m.tcQuality = ""
    m.tcBurn = -1
    m.tcSeek = invalid
    m.confirmAnswer = ""
    m.choice = invalid
    m.choiceGroup.visible = false
    m.streamMime = ""
    m.trackAgain = invalid
    m.trackVia = false
    m.durEstimate = false
    ' the design pass's per-item reset: a quality session
    ' belongs to the item that started it (Android
    ' disposes the session with the item), and so do the
    ' skip session rules, the chapters and the preview
    stopHlsSession()
    m.chosenUrl = ""
    m.upNextKey = ""
    m.chipKey = ""
    m.skipKey = ""
    m.deckKey = ""
    m.timelineKey = ""
    m.markers = []
    m.skipDeclined = {}
    m.skippedSpans = {}
    m.autoSkip = invalid
    m.undoSkip = invalid
    m.chapters = []
    m.trickplay = invalid
    m.versions = []
    m.versionsLoaded = false
    m.versionsLoading = false
    m.selVersionFileId = it.part
    m.preview = invalid
    m.popup = ""
    m.errorCard = invalid
    m.errGroup.visible = false
    if it.itemType = "track" then m.dj.due = true
    ' the skins and the DJ aren't about the song: those lists stay while
    ' you look through them
    if (m.panel <> "looks" and m.panel <> "dj") or it.isVideo
        m.panel = ""
        m.panelGroup.visible = false
    end if
    m.chapGroup.visible = false
    m.vm = invalid
    dropVmDecodeTask()
    m.vmGroup.visible = false
    ' the music More rows' surfaces die with the item
    ' too (a fresh item never inherits a report, a
    ' keyboard, or another song's sheets)
    m.report = invalid
    m.repItems = []
    m.repDoneAtMs = 0&
    m.repGroup.visible = false
    m.repCard.visible = false
    m.kbOpen = false
    m.kbField = ""
    m.kbGroup.visible = false
    m.plist = invalid
    m.infoPanel = invalid
    m.chipShown = false
    m.audioChipShown = false
    m.panelScroll = 0
    showFace()
    updateVizTimer()
    fetchPlayerExtras(it)
    if it.itemType = "live_tv"
        startLiveWait(it)
    else if it.itemType = "trailer" or it.itemType = "game_watch"
        ' a live game watched (game_watch): its HLS stream as it is
        setContent(it, it.streamUrl)
    else if it.missing
        startMissing(it)
    else
        m.pendingStart = { item: it, seq: m.attempt, autoplay: m.startAuto }
        showLoading(true)
        fireApi("playable", "get", playablePath(it), "", m.attempt)
    end if
    reportPresence(false)
    ' a lone video asks the server what follows (startVideo's
    ' followWithUpNext, fresh picks only — an advance already
    ' has its queue)
    if it.isVideo and m.qIndex = 0 and pbFollowsUpNext(it, m.queue.Count() - 1)
        fireApi("upnext", "get", pbUpNextPath(it), "", m.attempt)
    end if
end sub

' The design pass's per-item fetches, fired at launch
' the way the overlay fires them: skip markers and
' chapters and trickplay for server video (markers and
' trickplay for movies and episodes only — never live
' guide; trailers fetch nothing but still count as a
' video started), the HLS capabilities once per player,
' and the liked-tracks seed for a track. Every answer is
' best-effort: a failure just leaves the feature off.
sub fetchPlayerExtras(it as object)
    if it.isVideo
        if it.itemType <> "trailer" then m.videosStarted = m.videosStarted + 1
        if it.itemType = "live_tv" and m.surfList = invalid then fireApi("surflist", "get", "/api/live/channels", "", m.attempt)
        if it.itemType = "live_tv" or it.itemType = "trailer" or it.itemType = "game_watch" then return
        if it.itemType = "movie" or it.itemType = "episode"
            fireApi("markers", "get", pbMarkersPath(it.itemType, it.itemId), "", m.attempt)
            if hmIsIntText(it.itemId) then fireApi("trickplay", "get", pbTrickplayPath(it.itemType, it.itemId), "", m.attempt)
        end if
        ' the chapters and the server's subtitle list ride from
        ' the start, unless the server picks the copy: then they
        ' come with its answer (copyPlays)
        if not pbServerPicksCopy(it) then copyPlays(it, invalid)
        if not m.hlsCapsLoaded
            m.hlsCapsLoaded = true
            fireApi("hlscaps", "get", pbHlsCapsPath(), "", m.attempt)
        end if
    else if it.missing
        ' nobody has its lyrics or its levels by a number
        ensureLikedLoaded()
        resetSongExtras()
    else if it.itemType = "track"
        ensureLikedLoaded()
        ' the song's lyrics and its real levels for the
        ' scrubber (TvMusicNowPlaying's middle and
        ' WaveformBars): both best-effort
        resetSongExtras()
        fireApi("lyrics", "get", pbLyricsPath(it.itemId), "", m.attempt)
        fireApi("wave", "get", pbWavePath(it.itemId), "", m.attempt)
    else
        resetSongExtras()
    end if
end sub

' a new item: no lyrics or levels until its own land
sub resetSongExtras()
    m.lyrics = []
    m.lyricShown = -2
    m.waveBars = invalid
    m.vizLevels = invalid
    m.waveRetryAt = 0&
    m.waveRetried = false
    if m.zone = "lyrics" then m.zone = "buttons"
    m.middle = "lyrics"
end sub

' the lyrics answer: the richest text, as lines
sub onLyricsAnswer(outcome as string, data as dynamic)
    m.lyrics = []
    if outcome = "success" then m.lyrics = pbParseLrc(pbLyricsBest(data))
    m.lyricShown = -2
    cur = m.cur
    if cur <> invalid and not cur.isVideo then paintAudioFace()
end sub

' the levels answer; a song not analysed yet is asked
' once more 6 s later (now=1 analyses it meanwhile)
sub onWaveAnswer(outcome as string, data as dynamic)
    levels = invalid
    if outcome = "success" then levels = pbParseWaveLevels(data)
    if levels = invalid
        if not m.waveRetried then m.waveRetryAt = psNowMs() + 6000&
        return
    end if
    m.waveBars = pbWaveFromLevels(levels, 76)
    m.vizLevels = pbVizLevels(levels)
    cur = m.cur
    if cur <> invalid and not cur.isVideo then paintAudioSeek()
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
    m.playableOutcome = outcome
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
            ch = { asked: asked, item: item, atMs: atMs, isReload: isReload, picked: pend.DoesExist("picked"), autoMs: 0&, defaultPick: pbNeedsChoiceDefault(asked, m.caps), buttons: pbChoiceButtons(asked), copyBusy: false }
            if pend.DoesExist("autoplay") and pend.autoplay then ch.autoMs = psNowMs() + 10000&
            m.choice = ch
            m.pendingStart = invalid
            ' the guide is a channel, not a pick: it answers
            ' with the default pick at once (converting a 4K
            ' file this screen can't show), no sheet
            if item.isLiveGuide and ch.defaultPick <> ""
                answerChoice(ch.defaultPick)
                return
            end if
            showLoading(false)
            showChoice()
            return
        end if
        m.cur.part = item.part
        if pend.DoesExist("picked") then stopHlsSession()
        if m.cur.DoesExist("cameFrom")
            m.cur.Delete("cameFrom")
            if m.qIndex >= 0 and m.qIndex < m.queue.Count() then m.queue[m.qIndex].Delete("cameFrom")
        end if
        copyPlays(item, decision)
        m.playableFetchedMs = psNowMs()
        m.streamMime = decision.mime
        m.playQuality = decision.quality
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
        m.vol.most = decision.gainMax
        if item.itemType = "track"
            m.vol.bands = decision.eqBands
            m.vol.levels = decision.levels
            tellMusicSound(decision)
        else
            m.vol.films = decision.films
            m.vol.speakers = decision.speakers
            m.vol.measured = decision.measured
        end if
    end if
    ' no answer: what was asked for is all there is to go by
    if m.plays = invalid then copyPlays(item, invalid)
    if url <> "" and m.tcQuality <> "" and m.serverHls = true and m.transcodeUrl <> ""
        ' a picked quality outlives a fresh answer (a long
        ' pause, a retry, another version): Direct goes
        ' back to the new address, the pick plays on
        m.chosenUrl = url
        url = m.transcodeUrl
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
    picked = invalid
    if outcome = "success" and data <> invalid then picked = decision.pick
    if picked <> invalid and m.pick = invalid and not m.pickOver then takePick(picked, url)
    loadPlayableUrl(item, url, atMs)
    ' (the switch to the converter counts by the node's list, and there's none yet)
    if picked <> invalid and onConversion() then m.audioSel = m.tcAudio
end sub

' The languages this profile starts in (pbParsePick), once per
' file: what's picked by hand after that stays. A conversion
' has the sound in it already, a file turns to the track when
' it plays, and a picture subtitle this Roku can't draw is
' drawn in by the converter.
sub takePick(p as object, url as string)
    m.pick = p
    if pbIsTokenTranscodeUrl(url)
        if p.audio > 0 then m.tcAudio = p.audio
        if p.burn >= 0 and (p.burned or not p.made) then m.tcBurn = p.burn
        m.subSel = m.tcBurn
    else if p.burn >= 0 and m.serverHls = true and m.transcodeUrl <> ""
        if p.audio > 0 then m.tcAudio = p.audio
        m.tcBurn = p.burn
    else if p.count > 1
        turnToAudio(p.audio)
    end if
end sub

' once it plays (pickTracksAgain): the node says no sooner which
' tracks it has, and may start with any of them
sub turnToAudio(index as integer)
    m.trackAgain = { server: index, node: -1, subIdx: -1, audio: [], subs: [], looks: 0, fresh: true }
end sub

' The file's tracks are here: the pick's subtitle is drawn from
' now on. A start that wasn't told what to pick (a friend's
' film) hears it from this answer.
sub pickFromTracks(data as object)
    if m.pickOver then return
    m.pickOver = true
    p = m.pick
    if p = invalid
        p = pbParsePick(data.pick)
        if p = invalid then return
        m.pick = p
        if m.audioSel < 0 and m.tcAudio < 0 and m.trackAgain = invalid and p.audio <> p.fileAudio
            if onConversion()
                m.tcAudio = p.audio
                m.audioSel = p.audio
                applyTranscodeTracks()
            else
                turnToAudio(p.audio)
            end if
        end if
    end if
    if m.ssSel <> invalid or m.tcBurn >= 0 or m.subSel >= 0 then return
    s = pbPickedTextSub(p, m.ssSubs)
    if s <> invalid then ssSelect(s)
end sub

' A track picked by hand: the server keeps it for the film or
' the whole show, and every device starts with it.
sub tellAudioPick(index as integer)
    if index < 0 and m.pick <> invalid then index = m.pick.fileAudio
    if index < 0 then index = 0
    tellPick(pbAudioPickBody(index))
end sub

sub tellPick(body as string)
    m.pickOver = true
    if m.cur = invalid or not pbIsServerVideoType(m.cur.itemType) then return
    fireApi("trackpick", "put", pbTrackPickPath(playingCopy()), body, m.attempt)
end sub

' the settings page has the equalizer too, and no song to ask about:
' whether this server can make one, for its sheet
sub tellMusicSound(decision as object)
    if vaultVisitId() > 0 then return
    says = "no"
    if decision.eqBands or decision.levels then says = "yes"
    if not m.global.hasField("musicSound") then m.global.addFields({ musicSound: "" })
    if m.global.musicSound <> says then m.global.musicSound = says
end sub

' Load a playable answer's token address at a position.
' A conversion (the token-transcode route) cannot be
' sought inside, so a position goes through the /start
' flow; at 0 it loads as it is. Anything else is direct:
' setContent's pending seek lands the position when the
' node starts, as before.
sub loadPlayableUrl(item as object, url as string, atMs as longinteger)
    wasFile = not onConversion() and m.playKind <> "hls"
    m.convHls = false
    ' the Direct row's way back: the address as it
    ' arrived, before any converter-HLS rewrite — a
    ' reload re-derives the playable form from it. A
    ' picked quality isn't it: Direct goes back to what
    ' played before the pick
    if m.tcQuality = "" then m.chosenUrl = url
    m.vol.loaded = 100
    m.vol.made = ""
    m.vol.only = false
    if m.tcQuality = "" and not pbIsTokenTranscodeUrl(url)
        aside = volAside(m.vol) or m.tcBurn >= 0 or (m.trackVia and m.tcAudio >= 0)
        if wasFile and aside then tracksToConverter()
        if aside and m.serverHls = true and m.transcodeUrl <> ""
            ' a file this roku plays as it is, at another volume or
            ' with an equalizer (volumelogic), or in a language it doesn't list: the
            ' converter copies the picture and makes the sound. a
            ' subtitle burned in there stays there when the volume
            ' is back at 100
            m.vol.only = true
            url = m.transcodeUrl
        end if
    end if
    if pbIsTokenTranscodeUrl(url)
        ' the node can't play the converter's fragmented mp4. a server
        ' that offers it: the converter's own HLS, the standing track
        ' picks riding (it plays and seeks as a direct address). an
        ' older one: the cast HLS twin (pbCastHlsFromTranscode), where
        ' no picks ride, so the track sheet's conversion switch is off
        if m.serverHls = true
            url = pbTokenHlsUrl(volStreamUrl(pbQualityUrl(pbTranscodeTrackUrl(url, m.tcAudio, m.tcBurn), m.tcQuality), m.vol))
            m.vol.loaded = volGain(m.vol)
            m.vol.made = volSound(m.vol)
            m.convHls = true
            if item.isVideo then fetchServerTracks(item)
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
    if not onConversion() and not pbIsTokenTranscodeUrl(url) then tracksToFile()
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

' From the file onto the converter: the tracks picked on
' the node go along, as the server counts them.
sub tracksToConverter()
    a = m.trackAgain
    m.trackAgain = invalid
    if a <> invalid
        ' the file never got to play: the picks wait in there
        m.audioTracks = a.audio
        m.subTracks = a.subs
        if a.server >= 0
            m.tcAudio = a.server
            m.audioSel = -1
        end if
    end if
    if m.audioSel >= 0
        m.tcAudio = pbServerAudioOf(m.audioTracks, m.audioSel, m.serverAudio)
    end if
    m.audioSel = m.tcAudio
    if m.subSel >= 0 and m.ssSel = invalid
        m.tcBurn = pbBurnOfNodeSub(m.ssSubs, m.subTracks.Count(), m.subSel)
        m.subSel = m.tcBurn
    end if
end sub

' The file itself is loaded (again): the node starts on its
' default tracks and has no list yet, so what was picked is
' picked again once it plays (pickTracksAgain).
sub tracksToFile()
    if m.trackAgain = invalid
        subIdx = -1
        if m.ssSel = invalid then subIdx = m.subSel
        if m.tcAudio >= 0 or m.audioSel >= 0 or subIdx >= 0
            m.trackAgain = { server: m.tcAudio, node: m.audioSel, subIdx: subIdx, audio: m.audioTracks, subs: m.subTracks, looks: 0 }
        end if
    end if
    m.tcAudio = -1
end sub

sub pickTracksAgain()
    a = m.trackAgain
    if a = invalid then return
    refreshTracks()
    fresh = a.DoesExist("fresh")
    if fresh and m.tracksInFlight and a.looks < 8
        ' which one that is here, the server's list says
        a.looks = a.looks + 1
        return
    end if
    if m.audioTracks.Count() = 0
        ' a file with one track may never list it, and one
        ' with several in an mp4 doesn't either: about three
        ' seconds of looks
        a.looks = a.looks + 1
        if a.looks < 8 then return
        m.trackAgain = invalid
        m.audioSel = -1
        m.subSel = -1
        if fresh and m.pick <> invalid and a.server = m.pick.fileAudio
            ' it starts with that one anyway
        else if a.server >= 0
            trackFromServer(a.server)
        else
            sheetAgain()
        end if
        return
    end if
    m.trackAgain = invalid
    n = a.node
    if a.server >= 0 then n = pbNodeAudioOf(m.audioTracks, m.serverAudio, a.server)
    if n >= m.audioTracks.Count() then n = -1
    if n < 0 and a.server >= 0
        trackFromServer(a.server)
        return
    end if
    m.audioSel = n
    if fresh and n >= 0 and pbNodeTrackId(m.audioTracks[n]) = hmPrimStr(m.video.currentAudioTrack)
        ' it started with it
        m.firstTrack = hmPrimStr(m.video.currentAudioTrack)
    else if n >= 0
        m.firstTrack = hmPrimStr(m.video.currentAudioTrack)
        m.video.audioTrack = pbNodeTrackId(m.audioTracks[n])
        print "[player] track again "; m.audioTracks.Count(); " "; m.firstTrack; " -> "; pbNodeTrackId(m.audioTracks[n])
    end if
    if a.subIdx >= 0 and a.subIdx < m.subTracks.Count() then m.video.subtitleTrack = pbNodeSubId(m.subTracks[a.subIdx])
    sheetAgain()
end sub

' an audio track the node doesn't offer (it lists none for an
' mp4 with several): through the converter, the picture copied
sub trackFromServer(index as integer)
    if m.cur = invalid or m.serverHls <> true or m.transcodeUrl = "" then return
    m.trackVia = true
    m.tcAudio = index
    m.audioSel = -1
    m.posMs = volSpot()
    m.vol.atMs = m.posMs
    m.vol.busy = true
    showLoading(true)
    loadPlayableUrl(m.cur, m.chosenUrl, m.posMs)
    keepPausedIfPaused()
    sheetAgain()
end sub

' the open track sheet after another stream was loaded: the
' rows are that stream's, the focus stays on its row
sub sheetAgain()
    if m.panel <> "tracks" or m.panelTab = "search" then return
    kind = ""
    label = ""
    if m.panelIdx < m.panelRowsData.Count()
        kind = m.panelRowsData[m.panelIdx].kind
        label = m.panelRowsData[m.panelIdx].label
    end if
    buildPanelRows()
    m.panelIdx = 0
    for i = 0 to m.panelRowsData.Count() - 1
        r = m.panelRowsData[i]
        if r.kind = kind and r.label = label
            m.panelIdx = i
            exit for
        end if
        if m.panelIdx = 0 and r.kind = "volume" then m.panelIdx = i
    end for
    paintPanel()
end sub

' ------------------------------------------------------------ volume
'
' 0 to 150 percent (volumelogic). The node mutes at once; any
' other volume is a stream of its own, loaded at the spot
' reached when the last press has settled. A song's equalizer
' and its even loudness go the same way.

' another item starts: its kind's volume, or the mute it was
' reached with
sub volItem(isVideo as boolean)
    volKeep()
    holdRelease()
    v = m.vol
    volNewItem(v)
    kind = "music"
    if isVideo then kind = "video"
    if kind = v.kind then return
    v.kind = kind
    v.kept = dpVolume(kind)
    v.want = v.kept
end sub

' what was settled on is remembered on this roku
sub volKeep()
    v = m.vol
    v.dueMs = 0&
    if v.want = 0 or v.want = v.kept or not volCan(v) then return
    v.kept = v.want
    dpSetVolume(v.kind, v.kept)
end sub

sub volSet(percent as integer)
    v = m.vol
    if percent = v.want then return
    if v.want = 0 and volCan(v) then v.hush = true
    v.want = percent
    v.dueMs = 0&
    if percent > 0 and volCan(v) then v.dueMs = psNowMs() + 800&
    volMute()
    volSay()
end sub

' how music and films sound on this roku changed: what plays goes on
' with it when the last press has settled
sub volSoundSet(prefs as object)
    v = m.vol
    eq = volEq(prefs)
    if eq = v.eq and prefs.even_loudness = v.level and prefs.film_even = v.even and prefs.film_voices = v.voices then return
    v.eq = eq
    v.level = prefs.even_loudness
    v.even = prefs.film_even
    v.voices = prefs.film_voices
    v.dueMs = 0&
    if volOff(v) then v.dueMs = psNowMs() + 800&
end sub

' the row, and the badge over a video. a song's chip follows
' on the tick (faceFacts)
sub volSay()
    paintVolume()
    if m.hud and not m.parked then paintHudBase()
end sub

sub volMute()
    quiet = volSilent(m.vol)
    if m.video.mute <> quiet then m.video.mute = quiet
end sub

' OK on the row: silent, and back to the volume before
sub volToggle()
    v = m.vol
    if v.want = 0
        volSet(v.kept)
    else if v.known
        volKeep()
        volSet(0)
    end if
end sub

' one press left or right. a held key stops at 100: louder
' than the file is asked for on purpose
sub volPress(dir as integer)
    holdRelease()
    before = m.vol.want
    volSet(volNext(m.vol, dir))
    if m.vol.want <> before then holdStart("volume", dir)
end sub

' on the tick: the last press has settled
sub volTick(now as longinteger)
    if m.vol.dueMs = 0& or now < m.vol.dueMs then return
    volKeep()
    volApply()
    volMute()
    volSay()
end sub

function volDue() as boolean
    if m.cur = invalid or m.closing or m.ended or m.vol.dueMs > 0& then return false
    return volOff(m.vol)
end function

' plays on from the stream at the volume asked for. paused it
' waits: the converter works for nobody then
sub volApply()
    if not volDue() or not m.playing or m.pendingStart <> invalid or m.errorCard <> invalid then return
    m.posMs = volSpot()
    m.vol.atMs = m.posMs
    m.vol.busy = true
    m.vol.triedMs = 0&
    ssReloadStream()
    paintVolume()
    sheetAgain()
end sub

' where it plays: a stream still starting says nothing true yet
function volSpot() as longinteger
    if m.vol.busy then return m.vol.atMs
    return m.posMs
end function

' it plays (again)
sub volPlays()
    if m.vol.busy
        m.vol.busy = false
        sheetAgain()
    end if
    volApply()
    volMute()
    volSay()
end sub

' the stream made for its volume failed. a fresh address once,
' then the file as it is, at 100
sub volFailed(item as object)
    v = m.vol
    m.posMs = volSpot()
    v.atMs = m.posMs
    v.busy = true
    if volGivesUp(v, psNowMs())
        v.failed = true
        loadPlayableUrl(item, m.chosenUrl, m.posMs)
        sheetAgain()
        showCenterTimed(volFailWords(v), 5000&)
        return
    end if
    v.triedMs = psNowMs()
    m.pendingStart = { item: item, seq: m.attempt, resumeAtMs: m.posMs }
    showLoading(true)
    fireApi("playable", "get", playableRefetchPath(item), "", m.attempt)
end sub

' The track sheet reads the FILE's tracks from the
' server (a conversion's own stream carries one audio
' stream and no subtitles — player.md §3.2; a direct
' play's server text subtitles and their delays live
' only on the server): fetched for every video item at
' launch (Android's state fetches its tracks when the
' item starts, and again when the sheet opens) and when
' an item enters transcode mode; the answer lands in
' onApiResult's "tracks" tag. A failed fetch leaves
' serverTracksLoaded false and the sheet falls back to
' the node's own lists, saying so.
sub fetchServerTracks(item as object)
    file = m.plays
    if file = invalid then return ' the server hasn't said yet which copy plays
    key = pbHoldKey(file) + ":" + file.part
    if m.tracksKey = key and m.serverTracksLoaded then return
    if m.tracksInFlight then return
    m.tracksKey = key
    m.serverTracksLoaded = false
    m.serverAudio = []
    m.serverSubs = []
    m.tracksInFlight = true
    m.tracksSeq = m.tracksSeq + 1
    fireApi("tracks", "get", pbTracksPath(file), "", m.tracksSeq)
end sub

' It's known which file plays (pbPlaysOf): its tracks and its
' chapters are asked for. A fresh answer for the same item may
' have picked another copy; what was picked in the old one is
' gone then.
sub copyPlays(item as object, decision as dynamic)
    was = m.plays
    file = pbPlaysOf(item, decision)
    if was <> invalid
        if was.itemId = file.itemId and was.part = file.part then return
        forgetTracks()
    end if
    m.plays = file
    if file.part <> "" then m.selVersionFileId = file.part
    fetchServerTracks(item)
    m.chapters = []
    fireApi("chapters", "get", pbChaptersPath(file.itemType, file.itemId, file.part), "", m.attempt)
end sub

' The picks and the lists were another file's.
sub forgetTracks()
    m.audioSel = -1
    m.subSel = -1
    m.tcAudio = -1
    m.tcBurn = -1
    m.trackAgain = invalid
    m.trackVia = false
    m.pick = invalid
    m.pickOver = false
    ssSelect(invalid)
    m.serverTracksLoaded = false
    m.tracksInFlight = false
end sub

' The file the subtitle requests are about.
function playingCopy() as object
    if m.plays <> invalid then return m.plays
    return pbPlaysOf(m.cur, invalid)
end function

' ------------------------------------------------------------ server subtitles
'
' ServerSubtitleState's screen half: picking a server
' text subtitle turns the player's own text tracks off
' and draws the server's cues itself; the delay control
' rides the same selection. The state's delay save is
' debounced (DelaySaveDebouncer): a nudge schedules a
' save 600 ms out on the screen's tick, a save owed to a
' DIFFERENT subtitle fires at once, and closing the
' player flushes whatever is still owed.

' select a server subtitle (invalid = none): the cues
' fetch starts over, the delay becomes the sub's own
sub ssSelect(sb as dynamic)
    ' a delay save owed to the subtitle being left
    ' fires now (the debouncer's other-key rule)
    if m.ssDelaySave <> invalid
        if sb = invalid or m.ssDelaySave.subId <> sb.id then ssFireDelaySave()
    end if
    m.ssSel = sb
    m.ssCues = []
    m.ssCueError = ""
    m.ssCueText = ""
    paintCues()
    if sb = invalid
        m.ssLoadingCues = false
        m.ssDelayMs = 0
        return
    end if
    m.ssDelayMs = sb.delayMs
    ' a server text subtitle replaces the player's own:
    ' the node's text tracks go off (the state's select
    ' does the same to the engine)
    m.video.subtitleTrack = ""
    m.ssLoadingCues = true
    m.ssCueSeq = m.ssCueSeq + 1
    fireApi("subvtt", "get", pbSubtitlePath(playingCopy(), sb.id), "", m.ssCueSeq)
end sub

' the answers to the subtitle subsystem's own calls
sub onSubsApiResult(tag as string, outcome as string, data as dynamic, response as string, httpCode as integer)
    if tag = "subvtt"
        onSubVttResult(outcome, response, data, httpCode)
    else if tag = "subsearch"
        onSubSearchResult(outcome, data, httpCode)
    else if tag = "subdl"
        onSubDownloadResult(outcome, data, httpCode)
    else if tag = "subdelay"
        ' the save's answer carries nothing the state
        ' reads (its delay_ms is ignored) — a failed
        ' save is silent, as Android's is
    else if tag = "aijobs"
        onAiJobsResult(outcome, data, httpCode)
    else if tag = "aistart"
        onAiStartResult(outcome, data, httpCode)
    else if tag = "aicancel"
        onAiCancelResult(outcome, data, httpCode)
    end if
end sub

sub onSubVttResult(outcome as string, response as string, data as dynamic, httpCode as integer)
    if m.ssSel = invalid then return
    if outcome = "success"
        cues = pbVttParse(response)
        m.ssCues = cues
        m.ssLoadingCues = false
        if cues.Count() = 0
            m.ssCueError = "This subtitle has no lines."
        else
            m.ssCueError = ""
        end if
        paintCues()
    else
        m.ssLoadingCues = false
        if outcome = "unreachable"
            m.ssCueError = "Can't reach SoulSync."
        else
            m.ssCueError = pbSsErrorMessage(httpCode, data)
        end if
    end if
    if m.panel = "tracks"
        buildPanelRows()
        paintPanel()
    end if
end sub

' a delay step from the sheet: the local value moves
' at once (the cues follow it on the next position
' tick), the save is scheduled. Android's setDelay
' returns early when the clamped value is the current
' one (no save is owed for a step that changed
' nothing), and writes the value back onto the list
' entry and the selected object — remember it on the
' list too, so picking the sub again keeps the delay
' instead of re-reading the stale server value.
sub ssSetDelay(ms as integer)
    if m.ssSel = invalid then return
    clamped = pbSsDelayClamp(ms)
    if clamped = m.ssDelayMs then return
    m.ssDelayMs = clamped
    for i = 0 to m.ssSubs.Count() - 1
        entry = m.ssSubs[i]
        if entry.id = m.ssSel.id then entry.delayMs = clamped
    end for
    m.ssSel.delayMs = clamped
    m.ssDelaySave = { subId: m.ssSel.id, ms: m.ssDelayMs, dueMs: psNowMs() + 600& }
    paintCues()
end sub

sub ssFireDelaySave()
    pend = m.ssDelaySave
    if pend = invalid then return
    m.ssDelaySave = invalid
    if m.cur = invalid then return
    fireApi("subdelay", "put", pbSubtitleDelayPath(playingCopy(), pend.subId), pbSsDelayBody(pend.ms), m.attempt)
end sub

sub ssFlushDelay()
    ssFireDelaySave()
end sub

' the cues on screen now (ServerSubtitleCues): the
' open cues at the subtitle's own clock, white on a
' translucent black plate, lifted clear of the deck
' while it is up. Painted only when the text or the
' lift changes — the position observer fires often.
sub paintCues()
    if m.parked
        ' no cue layer over the mini player (the parked
        ' session's sheets and overlays are suppressed
        ' the same way); the stale change keys repaint
        ' the cues when the player comes back up
        m.cueGroup.visible = false
        return
    end if
    txt = ""
    if m.ssSel <> invalid and m.ssCues.Count() > 0
        txt = pbSsLinesAt(m.ssCues, m.posMs, m.ssDelayMs)
    end if
    raised = m.hud
    if txt = m.ssCueText and raised = m.ssCueRaised then return
    m.ssCueText = txt
    m.ssCueRaised = raised
    while m.cueContent.getChildCount() > 0
        m.cueContent.removeChild(m.cueContent.getChild(0))
    end while
    if txt = ""
        m.cueGroup.visible = false
        return
    end if
    bottomPad = 72
    if raised then bottomPad = 264
    ' the plate's padding is Android's 10 dp across /
    ' 4 dp down (20 / 8 px here), and a long line wraps
    ' inside the cue box instead of running off the
    ' screen's edges (ssWrapCueLine)
    lines = []
    for each srcLine in pbSsSplit(txt, chr(10))
        for each wrapped in ssWrapCueLine(srcLine)
            lines.Push(wrapped)
        end for
    end for
    widest = 0
    for each ln in lines
        w = uiTextWidth(ln, 19, "semibold")
        if w > widest then widest = w
    end for
    plateW = widest + 40
    plateH = lines.Count() * 50 + 16
    plateX = (1920 - plateW) \ 2
    plateY = 1080 - bottomPad - plateH
    m.cueContent.appendChild(uiRound(plateX, plateY, plateW, plateH, 12, "0x0000009E"))
    for i = 0 to lines.Count() - 1
        m.cueContent.appendChild(uiLabel(lines[i], plateX + 20, plateY + 8 + i * 50, plateW - 40, 50, 19, "semibold", "0xFFFFFFFF", "center"))
    end for
    m.cueGroup.visible = true
end sub

' one cue line wrapped to the cue box's measure: the
' frame minus the box's 24 dp sides and the plate's
' 10 dp padding (1920 - 96 - 40 = 1784 px), wrapped on
' word boundaries the way the sheet's own wrap counts
' (vmWrapLines) — a single word wider than the box
' stays whole
function ssWrapCueLine(line as string) as object
    maxW = 1784
    if uiTextWidth(line, 19, "semibold") <= maxW then return [line]
    out = []
    cur = ""
    for each word in line.Split(" ")
        trial = word
        if cur <> "" then trial = cur + " " + word
        if cur = "" or uiTextWidth(trial, 19, "semibold") <= maxW
            cur = trial
        else
            out.Push(cur)
            cur = word
        end if
    end for
    if cur <> "" or out.Count() = 0 then out.Push(cur)
    return out
end function

' ------------------------------------------------------------ Find Subtitles + AI
'
' The search tab's control flow (SubtitleSearch +
' AiSubtitleUiState): entering the tab (or changing
' the language) searches at once; a download refreshes
' the tracks and the refresh's own branch (onApiResult
' "tracks") picks the saved sidecar up. The AI row's
' jobs load with the tab and poll while one is active.

sub ssSwitchTab(tabName as string)
    if m.panelTab = tabName then return
    m.panelTab = tabName
    if tabName = "search"
        m.panelSubIdx = 1
        ssEnterSearch()
    else
        m.panelSubIdx = 0
    end if
    buildPanelRows()
    ' focus stays on the toggle itself; Down walks
    ' into the tab's rows
    m.panelIdx = 0
    for i = 0 to m.panelRowsData.Count() - 1
        if m.panelRowsData[i].kind = "tabs"
            m.panelIdx = i
            exit for
        end if
    end for
    paintPanel()
    focusPanelRow(m.panelIdx)
end sub

' entering the tab starts over, the way the sheet's
' state does: English, no results, no status — and a
' search fires (Android searches from the tab's own
' first composition)
sub ssEnterSearch()
    m.subLang = pbSubLangStart(m.settings)
    m.aiLang = m.subLang
    m.subCandidates = []
    m.subStatus = ""
    m.aiMessage = ""
    m.aiFetchQuiet = false
    ssFireSearch()
    ssLoadAi()
end sub

sub ssFireSearch()
    if m.cur = invalid then return
    if not pbCanSubsTab(m.cur.itemType, m.cur.itemId) then return
    m.subSearching = true
    m.subSearchSeq = m.subSearchSeq + 1
    fireApi("subsearch", "get", pbSubSearchPath(m.cur.itemType, m.cur.itemId, m.subLang), "", m.subSearchSeq)
end sub

sub onSubSearchResult(outcome as string, data as dynamic, httpCode as integer)
    m.subSearching = false
    if outcome = "success"
        ' a readable answer with no candidates list is
        ' an empty result, not an error: Android's
        ' envelope defaults the list to empty and the
        ' tab shows its "No subtitle matches" line
        parsed = pbParseSubCandidates(data)
        m.subCandidates = parsed.candidates
        m.subStatus = ""
    else if outcome = "unreachable"
        m.subCandidates = []
        m.subStatus = "Unable to reach SoulSync server"
    else
        m.subCandidates = []
        m.subStatus = pbPlayerApiErrorMessage(httpCode)
    end if
    if m.panel = "tracks" and m.panelTab = "search"
        buildPanelRows()
        paintPanel()
    end if
end sub

sub ssPickLang(lang as string)
    if m.subLang = lang then return
    m.subLang = lang
    m.aiLang = lang
    m.subCandidates = []
    m.subStatus = ""
    m.aiMessage = ""
    m.aiFetchQuiet = false
    ssFireSearch()
    ssLoadAi()
    buildPanelRows()
    paintPanel()
end sub

' a candidate pick: download it; the answer refreshes
' the tracks and the refresh picks the saved sidecar
' up (or reloads the stream when it can't be found)
sub ssDownload(cand as object)
    if m.cur = invalid or m.subBusy then return
    m.subBusy = true
    m.subStatus = "Downloading subtitle…"
    buildPanelRows()
    paintPanel()
    fireApi("subdl", "post", "/api/video/subtitles/manual-download", pbSubDownloadBody(m.cur.itemType, int(val(m.cur.itemId)), m.subLang, cand.candidateId), m.attempt)
end sub

sub onSubDownloadResult(outcome as string, data as dynamic, httpCode as integer)
    if outcome = "success"
        if not m.ssLoaded
            ' the tracks never loaded for this item, so
            ' there is no list to refresh the sidecar
            ' into: Android gates the refresh on the
            ' state's loaded flag and takes the stream
            ' reload at once
            m.subBusy = false
            m.subStatus = "Subtitle saved! Reloading stream…"
            ssReloadStream()
            if m.panel = "tracks" then closePanel()
            return
        end if
        m.subDlPending = true
        fetchServerTracks(m.cur)
        ' the refresh may legitimately already be in
        ' flight (the answer then resolves the wait) —
        ' but if the tracks are already loaded and
        ' current, fetchServerTracks is a no-op and the
        ' wait would never end: force the re-read
        if not m.tracksInFlight and m.subDlPending
            m.serverTracksLoaded = false
            fetchServerTracks(m.cur)
        end if
    else
        m.subBusy = false
        m.subDlPending = false
        if outcome = "unreachable"
            m.subStatus = "Unable to reach SoulSync server"
        else
            m.subStatus = pbPlayerApiErrorMessage(httpCode)
        end if
        if m.panel = "tracks" and m.panelTab = "search"
            buildPanelRows()
            paintPanel()
        end if
    end if
end sub

' the stream reload Android falls back to when the
' downloaded sidecar doesn't surface in the refreshed
' tracks (SubtitleSearch's onReloadStream)
sub ssReloadStream()
    if m.cur = invalid then return
    if m.hls <> invalid
        startHlsAt(m.posMs, m.hls.quality)
    else if m.tcQuality <> "" and m.transcodeUrl <> ""
        loadPlayableUrl(m.cur, m.transcodeUrl, m.posMs)
    else
        loadPlayableUrl(m.cur, m.chosenUrl, m.posMs)
    end if
end sub

sub ssLoadAi()
    if m.cur = invalid then return
    if not pbCanSubsTab(m.cur.itemType, m.cur.itemId) then return
    m.aiSeq = m.aiSeq + 1
    m.aiFetchLang = m.aiLang
    fireApi("aijobs", "get", pbAiJobsPath(m.cur.itemType, m.cur.itemId), "", m.aiSeq)
end sub

sub onAiJobsResult(outcome as string, data as dynamic, httpCode as integer)
    quiet = m.aiFetchQuiet
    m.aiFetchQuiet = false
    if outcome = "success"
        parsed = pbParseAiJobs(data)
        if parsed.has
            m.aiAvailable = parsed.available
            m.aiWhy = parsed.why
            job = pbAiJobForLanguage(parsed.jobs, m.aiFetchLang)
            if job = invalid and quiet and m.aiJob <> invalid
                ' the poll's second look (pollAi): the job
                ' being watched, found by its id when the
                ' language match misses — the server may
                ' write its language in a code the match
                ' doesn't pair with the row's
                job = pbAiJobById(parsed.jobs, m.aiJob.idText)
            end if
            wasActive = pbAiIsActive(m.aiJob)
            if job <> invalid
                m.aiJob = job
                if pbAiIsActive(job)
                    m.aiPolling = true
                    m.aiPollMs = psNowMs()
                else
                    m.aiPolling = false
                    if wasActive and job.state = "done"
                        ' the job finished while the player
                        ' watched: refresh and show it
                        m.aiWantMade = true
                        m.aiLang = m.aiFetchLang
                        fetchServerTracks(m.cur)
                        if not m.tracksInFlight and m.aiWantMade
                            m.serverTracksLoaded = false
                            fetchServerTracks(m.cur)
                        end if
                    end if
                end if
            else if quiet and wasActive
                ' the poll matched neither the language
                ' nor the id: the job is still out there,
                ' so the watch keeps polling (Android's
                ' pollAi loops on rather than giving up)
                m.aiPolling = true
                m.aiPollMs = psNowMs()
            else
                m.aiJob = invalid
                m.aiPolling = false
            end if
        end if
    else if not quiet
        ' a failed load reads on the row (loadAi puts
        ' the error in aiMessage); a failed poll is
        ' silent — Android's loop just asks again
        if outcome = "unreachable"
            m.aiMessage = "Can't reach SoulSync."
        else
            m.aiMessage = pbSsErrorMessage(httpCode, data)
        end if
    end if
    if m.panel = "tracks" and m.panelTab = "search"
        buildPanelRows()
        paintPanel()
    end if
end sub

' the 3-second job poll (the state's loop while a job
' is active), driven by the screen's tick. DIVERGENCE
' (marked): the poll pauses while the player is parked
' — the mini-player session keeps the screen alive but
' its sheets are suppressed, and Android has no parked
' state to translate; the jobs list re-reads when the
' player comes back up.
sub ssPollAi()
    if not m.aiPolling then return
    if m.parked then return
    now = psNowMs()
    if now - m.aiPollMs < 3000& then return
    m.aiPollMs = now
    m.aiFetchQuiet = true
    ssLoadAi()
end sub

sub ssStartAi()
    if m.cur = invalid or m.aiBusy then return
    m.aiBusy = true
    m.aiStartLang = m.aiLang
    buildPanelRows()
    paintPanel()
    fireApi("aistart", "post", "/api/video/subtitles/ai/jobs", pbAiStartBody(m.cur.itemType, int(val(m.cur.itemId)), m.aiLang), m.attempt)
end sub

sub onAiStartResult(outcome as string, data as dynamic, httpCode as integer)
    m.aiBusy = false
    if outcome = "success"
        job = invalid
        if data <> invalid and rkType(data) = "roAssociativeArray" then job = pbParseAiJob(data.job)
        if job <> invalid
            ' the started job is kept only while the
            ' language it was REQUESTED in is still the
            ' row's language (startAi compares its
            ' captured lang against the current aiLang,
            ' not the returned job's own language)
            if m.aiStartLang = m.aiLang
                m.aiJob = job
                m.aiPolling = true
                m.aiPollMs = psNowMs()
            end if
            m.aiMessage = ""
        else
            m.aiMessage = "The server didn't start it."
        end if
    else if outcome = "unreachable"
        m.aiMessage = "Can't reach SoulSync."
    else
        m.aiMessage = pbSsErrorMessage(httpCode, data)
    end if
    if m.panel = "tracks" and m.panelTab = "search"
        buildPanelRows()
        paintPanel()
    end if
end sub

sub ssStopAi()
    job = m.aiJob
    if job = invalid then return
    ' the jobs list re-reads only once the cancel has
    ' landed (Android's stopAi reloads on its success,
    ' and surfaces a cancel error as the row's message)
    fireApi("aicancel", "post", pbAiCancelPath(job.idText), "{}", m.attempt)
end sub

sub onAiCancelResult(outcome as string, data as dynamic, httpCode as integer)
    if outcome = "success"
        m.aiFetchQuiet = false
        ssLoadAi()
        return
    end if
    if outcome = "unreachable"
        m.aiMessage = "Can't reach SoulSync."
    else
        m.aiMessage = pbSsErrorMessage(httpCode, data)
    end if
    if m.panel = "tracks" and m.panelTab = "search"
        buildPanelRows()
        paintPanel()
    end if
end sub

' what's asked for an item: a video with what this roku can
' play, a song in the size picked for it
function playablePath(item as object) as string
    kbps = 0
    if m.eqPrefs <> invalid then kbps = m.eqPrefs.song_kbps
    return pbSongSizePath(pbPlayablePath(item, m.capsQuery), item, kbps)
end function

' The playable path for a re-ask (the 401 retry, the
' long-pause resume): when the person already answered
' this item's 4K question, the answer rides again — a
' bare re-ask would only be asked the same question.
function playableRefetchPath(item as object) as string
    if m.confirmAnswer <> "" then return pbPlayablePathConfirm(item, m.capsQuery, m.confirmAnswer)
    return playablePath(item)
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
        playOn()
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
        if m.vol.only
            loadPlayableUrl(m.cur, m.chosenUrl, m.posMs)
        else
            loadPlayableUrl(m.cur, m.transcodeUrl, m.posMs)
        end if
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

' ------------------------------------------------------------ HLS quality sessions
'
' The tracks sheet's VIDEO QUALITY picks (the overlay's
' startHlsQualityAt): a rung starts a server HLS session
' at the current position (POST /api/player/hls/start,
' the standing session named as replace_session_id),
' the playlist is polled until it exists (20 x 200 ms,
' the overlay's budget), and the item then plays from
' the session with the position read as start + node
' position, exactly like a conversion's /start clock.
' Seeks restart the session at the target. "Direct"
' stops the session (DELETE, fire-and-forget) and
' reloads the address playable chose. Picking a server
' audio track while a session runs restarts it with the
' new index — the session bakes its audio in; burned
' subtitles can't ride an HLS start (no burn parameter
' exists), so a burn pick leaves the session for the
' converter instead.
'
' Session-leak invariant: every start carries its own
' seq (m.hlsStartSeq), NOT m.attempt, and onHlsStart
' answers for EVERY response — the current pending one
' is adopted; a superseded one (a newer pick or seek
' restart replaced it, or the item changed under it)
' is never loaded, and the session it created is
' DELETE'd the moment its response lands. No start
' response is ever dropped on the floor, so no session
' is ever created server-side without an owner here.

sub startHlsAt(atMs as longinteger, quality as string)
    item = m.cur
    if item = invalid then return
    audioIdx = m.audioSel
    if audioIdx < 0 then audioIdx = 0
    replaceId = ""
    if m.hls <> invalid then replaceId = m.hls.sessionId
    m.hlsStartSeq = m.hlsStartSeq + 1
    m.hlsPending = { atMs: atMs, quality: quality, seq: m.hlsStartSeq }
    showLoading(true)
    fireApi("hlsstart", "post", "/api/player/hls/start", pbHlsStartBody(item.itemType, item.itemId, quality, atMs, audioIdx, replaceId, m.hdrSupported), m.hlsStartSeq)
end sub

sub onHlsStart(outcome as string, data as dynamic, seq as integer)
    pend = m.hlsPending
    st = { ok: false, error: "" }
    if outcome = "success" then st = pbParseHlsStart(data)
    if pend = invalid or seq <> pend.seq
        ' a superseded start: its session exists on the
        ' server but will never play — delete it here,
        ' the only place its id is ever learned. The
        ' pending start (if any) owns the loading face.
        if st.ok and st.sessionId <> "" then fireApi("hlsstop", "delete", pbHlsSessionPath(st.sessionId), "", m.attempt)
        return
    end if
    m.hlsPending = invalid
    showLoading(false)
    if not st.ok
        msg = "Couldn't start that quality."
        if st.error <> "" then msg = st.error
        showErrorCard(msg)
        return
    end if
    m.hls = { sessionId: st.sessionId, quality: st.quality }
    m.hlsStartSec = st.startMs / 1000.0
    ' the playlist may not exist yet: poll it like the
    ' live wait does, then load it either way once the
    ' polls run out
    path = st.playlistUrl
    absUrl = path
    if left(path, 4) = "http"
        if left(path, len(m.baseUrl)) = m.baseUrl
            absUrl = path
            path = mid(path, len(m.baseUrl) + 1)
        end if
    else if left(path, 1) <> "/"
        path = "/" + path
        absUrl = m.baseUrl + path
    else
        absUrl = m.baseUrl + path
    end if
    if left(path, 1) <> "/" or absUrl = path
        ' a playlist outside the paired base can't be
        ' probed through ApiTask: load it at once
        loadHlsPlaylist(absUrl)
        return
    end if
    m.hlsProbe = { path: path, absUrl: absUrl, tries: 0, inFlight: false, nextMs: 0&, firedMs: 0&, seq: m.attempt }
    fireHlsProbe()
end sub

sub fireHlsProbe()
    w = m.hlsProbe
    if w = invalid or w.inFlight then return
    w.inFlight = true
    w.firedMs = psNowMs()
    w.tries = w.tries + 1
    fireApi("hlsprobe", "get", w.path, "", w.seq)
end sub

' Load a quality session's playlist: the item plays
' from the session's start offset, the node's own
' position counting from there.
sub loadHlsPlaylist(url as string)
    item = m.cur
    if item = invalid then return
    m.playKind = "hls"
    m.durEstimate = (m.durMs <= 0&)
    m.streamBaseUrl = url
    it = {}
    for each k in item
        it[k] = item[k]
    end for
    it.resumeMs = 0&
    setContent(it, url)
    keepPausedIfPaused()
    paintTransport()
    if m.panel = "tracks" or m.panel = "video"
        buildPanelRows()
        paintPanel()
    end if
end sub

sub stopHlsSession()
    if m.hls <> invalid
        fireApi("hlsstop", "delete", pbHlsSessionPath(m.hls.sessionId), "", m.attempt)
        m.hls = invalid
    end if
    m.hlsPending = invalid
    m.hlsProbe = invalid
    if m.playKind = "hls" then m.playKind = "direct"
end sub

' A VIDEO QUALITY row's pick. "Direct" leaves the
' session for the address the current playback came
' from (m.chosenUrl): playable's own pick — for a
' conversion, the conversion address itself, reloaded
' the way playable chose it. The session is stopped
' only when there is somewhere to go: a pick never
' leaves the node streaming a deleted session.
sub pickQuality(qid as string)
    item = m.cur
    if item = invalid then return
    if qid = "direct" and m.tcQuality <> ""
        ' back to what playable chose: its own picks stay
        ' when that is a conversion. a file burns nothing in
        ' (its language is picked again, tracksToFile)
        m.tcQuality = ""
        if not pbIsTokenTranscodeUrl(m.chosenUrl)
            if m.tcBurn >= 0 then m.subSel = -1
            m.tcBurn = -1
        end if
        showLoading(true)
        loadPlayableUrl(item, m.chosenUrl, m.posMs)
        keepPausedIfPaused()
    else if qid <> "direct" and m.serverHls = true and m.transcodeUrl <> ""
        ' the converter's HLS at that quality: one playlist
        ' of the whole item, so it seeks like a file and
        ' the audio and burn picks ride. An older server
        ' has the sessions below
        if qid = m.tcQuality then return
        if not onConversion() then tracksToConverter()
        stopHlsSession()
        m.tcQuality = qid
        showLoading(true)
        loadPlayableUrl(item, m.transcodeUrl, m.posMs)
        keepPausedIfPaused()
    else if qid = "direct"
        if m.hls = invalid then return
        if m.chosenUrl = ""
            showCenter("There's no original stream to return to.")
            return
        end if
        stopHlsSession()
        showLoading(true)
        loadPlayableUrl(item, m.chosenUrl, m.posMs)
        keepPausedIfPaused()
    else
        if m.hls = invalid and m.audioSel >= 0 then m.audioSel = pbServerAudioOf(m.audioTracks, m.audioSel, m.serverAudio)
        startHlsAt(m.posMs, qid)
    end if
    buildPanelRows()
    paintPanel()
end sub

' a VERSIONS row or a version card: a copy that's an item of its own
' starts as that item, at this position and in this one's place in the
' queue. (the row asked for it under this item: the server knew no such
' file, and the old copy started over)
sub playVersion(itemId as string, fileId as string)
    if m.cur = invalid or fileId = "" then return
    entry = pbVersionEntry(m.cur, itemId, fileId, m.posMs)
    if entry = invalid
        pickVersion(fileId)
        return
    end if
    entry.cameFrom = pbVersionEntry(m.cur, "back", m.cur.part, m.posMs)
    entry.cameFrom.itemId = m.cur.itemId
    closePanel()
    saveOutgoingItem(m.cur)
    if m.qIndex >= 0 and m.qIndex < m.queue.Count()
        m.queue[m.qIndex] = entry
    else
        m.queue = [entry]
        m.qIndex = 0
    end if
    startItem(entry, "fresh")
end sub

' A VERSIONS row's pick: the same item with the chosen
' copy as its part, re-asked at the position reached. what
' plays goes on until the answer is there: the 4K question
' may be answered with "Not now", and then nothing changed
' (the playable path appends &part=; the DetailScreen's
' version picker proved the shape end to end).
sub pickVersion(fileId as string)
    item = m.cur
    if item = invalid or fileId = "" or fileId = m.selVersionFileId then return
    it = {}
    for each k in item
        it[k] = item[k]
    end for
    it.part = fileId
    m.pendingStart = { item: it, seq: m.attempt, resumeAtMs: m.posMs, picked: true }
    showLoading(true)
    fireApi("playable", "get", pbPlayablePath(it, m.capsQuery), "", m.attempt)
    closePanel()
end sub

' ------------------------------------------------------------ likes (audio face)
'
' The music screens' LikedTracksState pattern, carried
' into the player for the audio face's Like button:
' seed from the "Liked Songs" playlist detail, flip
' optimistically, POST the SongRef body to
' /api/user-playlists/liked (or /liked/remove), roll
' back on error. A track item's id is its library id
' and its subtitle its artist (muSongPlayable's shape).

sub ensureLikedLoaded()
    if m.likedLoaded or m.likedLoading then return
    m.likedLoading = true
    fireApi("likedPlaylists", "get", "/api/player/playlists", "", m.attempt)
end sub

sub onLikedPlaylists(outcome as string, data as dynamic)
    if outcome = "success" and data <> invalid
        pls = muParsePlaylists(data)
        for each p in pls.all
            if lcase(p.name) = "liked songs"
                if hmIsIntText(p.idStr)
                    fireApi("likedDetail", "get", "/api/player/playlists/" + p.idStr, "", m.attempt)
                    return
                end if
            end if
        end for
    end if
    m.likedLoaded = true
    m.likedLoading = false
end sub

function trackLiked() as boolean
    item = m.cur
    if item = invalid or item.itemType <> "track" then return false
    libId = item.itemId
    if item.missing then libId = ""
    return muIsLiked(m.likedState, libId, item.subtitle, item.title)
end function

sub toggleLikePlayer()
    item = m.cur
    if item = invalid or item.itemType <> "track" then return
    libId = item.itemId
    if item.missing then libId = ""
    artist = item.subtitle
    was = muIsLiked(m.likedState, libId, artist, item.title)
    nowLiked = not was
    muLikedSet(m.likedState, libId, artist, item.title, nowLiked)
    key = "key:" + muLikedKey(artist, item.title)
    if libId <> "" then key = "id:" + libId
    m.likePendings[key] = { libId: libId, artist: artist, title: item.title, was: was }
    body = muSongRefBody(item.title, artist, "", false, item.durationMs, item.durationMs > 0&, libId, libId <> "")
    if nowLiked
        fireApi("like:" + key, "post", "/api/user-playlists/liked", body, m.attempt)
    else
        fireApi("unlike:" + key, "post", "/api/user-playlists/liked/remove", body, m.attempt)
    end if
    paintTransport()
end sub

sub onLikeResult(outcome as string, key as string)
    if m.likePendings = invalid then return
    if not m.likePendings.DoesExist(key) then return
    p = m.likePendings[key]
    if outcome <> "success"
        muLikedSet(m.likedState, p.libId, p.artist, p.title, p.was)
        paintTransport()
    end if
    m.likePendings.Delete(key)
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
        ' an advert that's gone doesn't stop its channel
        if passAdvert(item) then return
        showErrorCard(pbNoAddressText(m.playableOutcome))
        return
    end if
    m.launchedKey = pbHoldKey(item)
    content = CreateObject("roSGNode", "ContentNode")
    content.Url = url
    content.Title = item.title
    fmt = pbStreamFormatFor(url, m.streamMime)
    if fmt <> "" then content.StreamFormat = fmt
    ' at its spot from the first byte where that matters: the
    ' seek below comes after a moment of the beginning
    straight = pbStartsAtSpot(url, m.playKind, m.vol.busy, item.resumeMs)
    if straight then content.PlayStart = item.resumeMs / 1000.0
    ' an episode comes through our server, which asks who it is. a film's
    ' address carries that itself (?ct=), this one doesn't
    if pbNeedsSignIn(m.baseUrl, url)
        agent = rkArtAgent()
        if agent <> invalid then m.video.setHttpAgent(agent)
        m.videoSignedIn = true
    else if m.videoSignedIn = true
        ' and the next thing may come from someone else's server: that one
        ' must never see who we are
        plain = CreateObject("roHttpAgent")
        plain.SetCertificatesFile("common:/certs/ca-bundle.crt")
        m.video.setHttpAgent(plain)
        m.videoSignedIn = false
    end if
    m.vol.known = true
    m.firstTrack = ""
    volMute()
    m.audioTracks = []
    m.subTracks = []
    ' until it plays the node says 0: Back in that moment saved
    ' the beginning, and the place in the film was gone
    m.landMs = 0&
    if m.playKind = "direct" and item.resumeMs > 0&
        m.landMs = item.resumeMs
        m.posMs = item.resumeMs
    end if
    m.video.content = content
    ' a conversion's position rides its &t= load, never a
    ' node seek (the node cannot seek inside it)
    if m.playKind = "transcode" or straight then m.pendingSeekMs = 0& else m.pendingSeekMs = item.resumeMs
    m.video.control = "play"
    m.ended = false
end sub

sub showFace()
    item = m.cur
    if item = invalid then return
    if m.parked
        ' a new item starting under browsing: the parked visuals
        ' re-assert for its kind (audio hides the Video node, a
        ' video takes the PiP rect) and the shell's mini surfaces
        ' repaint from the fresh session snapshot
        applyParkVisuals()
        return
    end if
    if item.isVideo
        m.audioFace.visible = false
        m.video.visible = true
        showHud(true)
    else
        m.video.visible = true
        m.audioFace.visible = true
        m.hudGroup.visible = false
        m.audioBg.color = m.theme.bg
        ' the first time it comes up the focus is on
        ' play/pause, wherever that stands in the row
        if not m.audioLanded
            m.audioLanded = true
            btns = currentButtons()
            for i = 0 to btns.Count() - 1
                if btns[i].id = "playpause" then m.btnIdx = i
            end for
        end if
        paintAudioFace()
        paintTransport()
    end if
    paintSeek()
    publishSession()
end sub

' ------------------------------------------------------------ the parked session (mini player)
'
' Android's split (PlaybackCoordinator + PlayerShell): the
' session lives in the shell, the full player is a sheet over
' browsing. Back on the audio sheet dismisses the sheet only
' (PlayerShell.kt:472); a video leaves full screen when an
' in-player navigation minimizes it (PlaybackCoordinator
' .kt:794). Here the player stays the engine: parking hides its
' chrome, shrinks (video) or hides (audio) the Video node, and
' flips parkState — the shell observes that, reparents this node
' under its session host, and renders TvTopRightMiniPlayer /
' the PiP focus from sessionInfo while the tick keeps the
' session's beats, saves and queue advance running.
'
' Residency, stated plainly: the PlayerScreen node tree
' stays resident for the whole park — the node structure,
' its labels and shapes, and the Video node itself (which
' is the session; it is never touched). That mirrors
' Android keeping its coordinator and player alive under
' browsing. What parking does NOT keep is the heavy
' artwork: every remote poster in the hidden chrome (the
' audio face's 800x800 cover and queue art, the up-next
' card, the chapter thumbs) has its uri released by
' releaseParkArt and restored by restoreParkArt on
' unpark, so the decoded bitmaps are the firmware's to
' reclaim while the user browses. Home's history is a
' hard memory limit, so this trade is deliberate — but
' the residual cost of the resident tree itself is
' device-unverified: only the TV can prove the firmware
' actually frees the released textures and that the tree
' plus a browsing Home stays under the limit.

' The session snapshot for the shell, change-gated (mnSessionKey:
' item, playing, whole seconds) so the shell repaints its mini
' surfaces at most once a second.
sub publishSession()
    info = mnSessionInfo(m.cur, m.playing, m.posMs, m.durMs)
    key = mnSessionKey(info)
    if key = m.sessionKey then return
    m.sessionKey = key
    if info.active then info.subtitle = volParked(m.vol, info.subtitle)
    m.top.sessionInfo = info
end sub

' The shell's park verb: an in-player navigation ask
' (onOpenPage) parks the session before the destination
' opens — a video minimizes, the audio sheet dismisses.
sub parkSession()
    enterPark()
end sub

' Park: the audio face's Back (Android: dismiss the sheet, the
' session continues) and the in-player navigation path for a
' video. The shell does the reparenting when parkState lands.
sub enterPark()
    if m.parked or m.cur = invalid then return
    ' the keyboard and the report dialog close without
    ' committing (a parked player holds no modal)
    if m.kbOpen then psCloseKeyboard(false)
    if m.report <> invalid
        m.report = invalid
        m.repItems = []
        m.repDoneAtMs = 0&
    end if
    ' an open side panel closes first (the in-player
    ' navigation that parks a video is picked from the
    ' More panel); its exit flight is superseded by the
    ' chrome wipe in applyParkVisuals
    if m.panel <> "" then closePanel()
    ' the video More panel goes too, by its own close
    ' (the deck fade and focus hand-back are superseded
    ' by the chrome wipe, the close stamp still lands)
    ' (merge-resolution addition, video-more x mini-player)
    if m.vm <> invalid then closeVmPanel()
    m.parked = true
    m.sessionKey = ""
    applyParkVisuals()
    publishSession()
    m.top.parkState = true
    updateVizTimer()
end sub

' Everything the full player paints goes away; what remains is
' the session itself: a video keeps playing in the PiP rect
' (TvMiniVideo), audio keeps playing with the Video node hidden
' (the standard Roku music pattern — the node decodes with
' visible=false; the TV proves it, the harness cannot run SG).
sub applyParkVisuals()
    hidePlayerChrome()
    releaseParkArt()
    item = m.cur
    if item = invalid then return
    if item.isVideo
        rect = mnPipRect()
        m.video.visible = true
        m.video.translation = [rect.x, rect.y]
        m.video.width = rect.w
        m.video.height = rect.h
        ' the focus swell (1.05) turns around the PiP's centre
        m.video.scaleRotateCenter = [rect.w \ 2, rect.h \ 2]
        m.pipGroup.scaleRotateCenter = [rect.w \ 2, rect.h \ 2]
        m.pipGroup.translation = [rect.x, rect.y]
        m.pipGroup.visible = true
        m.pipKey = ""
        paintPip()
    else
        m.pipGroup.visible = false
        m.video.visible = false
    end if
end sub

sub hidePlayerChrome()
    m.audioFace.visible = false
    m.hudGroup.visible = false
    m.hud = false
    m.chipGroup.visible = false
    m.skipGroup.visible = false
    m.upNextGroup.visible = false
    m.seekPillGroup.visible = false
    m.bufferGroup.visible = false
    m.errGroup.visible = false
    m.panelGroup.visible = false
    m.chapGroup.visible = false
    m.cueGroup.visible = false
    m.askGroup.visible = false
    m.choiceGroup.visible = false
    m.stillGroup.visible = false
    m.repGroup.visible = false
    m.repCard.visible = false
    m.kbGroup.visible = false
    m.centerLabel.visible = false
    m.hudTimer.control = "stop"
end sub

' The parked player's artwork release (see the residency
' note at the top of this section): walk the whole player
' tree and clear the uri of every Poster pointed at a
' remote image (anything not pkg:/ — the icons, 9-patches,
' gradients and the spinner are package assets and stay),
' stashing { node, uri } so unpark can restore them. The
' Video node is not a Poster and is never touched; the
' PiP group is skipped outright (it is the one surface
' still live while parked, and its chrome is all pkg:/
' anyway). Idempotent: a poster already cleared reads
' uri "" and is not stashed twice, so the parked
' showFace re-assert (a new item starting under browsing)
' can run this again safely.
sub releaseParkArt()
    stashParkArtIn(m.top)
end sub

sub stashParkArtIn(node as object)
    for i = 0 to node.getChildCount() - 1
        child = node.getChild(i)
        if not rkSameNode(child, m.video) and not rkSameNode(child, m.pipGroup)
            if child.subtype() = "Poster"
                u = child.uri
                if u <> "" and lcase(left(u, 5)) <> "pkg:/"
                    m.parkArtStash.Push({ node: child, uri: u })
                    child.uri = ""
                end if
            end if
            if child.getChildCount() > 0 then stashParkArtIn(child)
        end if
    end for
end sub

' Unpark: point the released posters back at their artwork
' (rkArt re-applies the server http agent with the uri).
' A stashed node a repaint has since dropped from the
' tree is harmless to re-point — it is simply not drawn —
' and the face's own repaint (showFace) rebuilds the
' audio face from the item either way.
sub restoreParkArt()
    for each e in m.parkArtStash
        rkArt(e.node, e.uri)
    end for
    m.parkArtStash = []
end sub

' TvMiniVideo's chrome (MiniVideoPlayers.kt:186-247), painted in
' the PiP group's local frame: the border ring (1 dp white at
' 0.18, 3 dp solid white focused), the bottom gradient (84 dp,
' transparent into black at 0.85 — the port's grad_v ramp under a
' black tint at 0xD9), the title, the 3 dp progress line and,
' focused, the "OK to go back" chip. Repainted on the tick,
' change-gated like the shell's bar.
sub paintPip()
    if not m.parked or m.cur = invalid or not m.cur.isVideo then return
    focused = false
    if m.pipHit <> invalid then focused = m.pipHit.hasFocus()
    if focused <> m.pipFocused
        m.pipFocused = focused
        m.top.pipFocus = focused
        if focused
            anScaleTo(m.video, 1.05, 160.0)
            anScaleTo(m.pipGroup, 1.05, 160.0)
        else
            anScaleTo(m.video, 1.0, 160.0)
            anScaleTo(m.pipGroup, 1.0, 160.0)
        end if
    end if
    key = m.cur.title + "|" + (m.posMs \ 1000&).ToStr() + "|" + (m.durMs \ 1000&).ToStr() + "|" + focused.ToStr()
    if key = m.pipKey then return
    m.pipKey = key
    rect = mnPipRect()
    group = m.pipGroup
    ' the focus target persists across repaints (it may hold
    ' focus right now); the painted chrome wipes around it
    if m.pipHit = invalid
        m.pipHit = uiGroup(0, 0)
        m.pipHit.focusable = true
    end if
    ci = group.getChildCount() - 1
    while ci >= 0
        child = group.getChild(ci)
        if not rkSameNode(child, m.pipHit) then group.removeChild(child)
        ci = ci - 1
    end while
    if focused
        group.appendChild(uiRing(0, 0, rect.w, rect.h, 32, 6, "0xFFFFFFFF"))
    else
        group.appendChild(uiRing(0, 0, rect.w, rect.h, 32, 2, "0xFFFFFF2E"))
    end if
    group.appendChild(uiGradient("grad_v", 0, 120, rect.w, 168, "0x000000D9"))
    group.appendChild(uiLabel(m.cur.title, 24, 224, 464, 34, 13, "bold", "0xFFFFFFFF", "left"))
    group.appendChild(uiRound(24, 264, 464, 6, 3, "0xFFFFFF40"))
    frac = mnFraction(m.posMs, m.durMs)
    if frac > 0.0
        fillW = int(464 * frac)
        if fillW < 6 then fillW = 6
        group.appendChild(uiRound(24, 264, fillW, 6, 3, m.theme.accent_light))
    end if
    if focused
        chipText = "OK to go back"
        chipW = uiTextWidth(chipText, 11, "semibold") + 28
        chipX = rect.w - 16 - chipW
        group.appendChild(uiRound(chipX, 16, chipW, 30, 12, "0x00000099"))
        group.appendChild(uiLabel(chipText, chipX, 16, chipW, 30, 11, "semibold", "0xFFFFFFFF", "center"))
    end if
    group.appendChild(m.pipHit)
end sub

' Keys while parked. Focus sits either on the page (keys never
' reach here) or on the PiP's hit target: OK expands back to the
' full player (TvMiniVideo's click), the media keys drive the
' session like Android's media session, and everything else
' falls through so the shell can release focus to the page.
function parkKey(key as string) as boolean
    if key = "OK"
        if m.cur <> invalid and m.cur.isVideo
            m.top.miniAction = "expand"
            return true
        end if
        return false
    end if
    if key = "play"
        togglePlayPause()
        publishSession()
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
    return false
end function

' The shell re-entered the full player (OK on the PiP or the
' mini bar's cover): restore the full-frame picture and face.
' A sheet that was pending when the player parked (resume ask,
' 4K choice, an error card) re-shows — parked, those ran their
' timers invisibly and auto-answered on schedule.
sub unparkPlayer()
    if not m.parked then return
    m.parked = false
    m.pipGroup.visible = false
    anSnap(m.video, "scale", [1.0, 1.0])
    anSnap(m.pipGroup, "scale", [1.0, 1.0])
    m.video.translation = [0, 0]
    m.video.width = 1920
    m.video.height = 1080
    m.video.visible = true
    if m.pipFocused
        m.pipFocused = false
        m.top.pipFocus = false
    end if
    m.top.parkState = false
    restoreParkArt()
    showFace()
    if m.errorCard <> invalid
        m.errGroup.visible = true
        focusErrorPill(m.errorCard.idx)
    end if
    if m.ask <> invalid then showAsk()
    if m.choice <> invalid then showChoice()
    if m.stillWatching then m.stillGroup.visible = true
    publishSession()
    updateVizTimer()
end sub

' The session ends for real (the mini bar's Stop, a profile
' switch, unpair): Android's stopPlayback (PlaybackCoordinator
' .kt:958) — stop, drop the item, clear the server presence.
' No progress save: Android saves on item close, not on stop,
' and the close handshake's reads belong to the full player's
' own exits. The shell destroys this node when sessionInfo
' lands inactive.
sub stopSession()
    m.closing = true
    stopHlsSession()
    m.liveWait = invalid
    m.video.control = "stop"
    m.tickTimer.control = "stop"
    m.vizTimer.control = "stop"
    if m.sessionId <> "" then fireApi("clearpres", "delete", pbClearPresencePath(m.sessionId), "", m.attempt)
    m.cur = invalid
    m.queue = []
    m.playing = false
    m.parked = false
    m.sessionKey = "stopped"
    m.top.parkState = false
    m.top.sessionInfo = { active: false }
end sub

' The mini bar's verbs (shell-called).
sub miniToggle()
    if m.cur = invalid then return
    togglePlayPause()
    publishSession()
end sub

sub miniNext()
    if m.cur = invalid then return
    if m.cur.isVideo
        playNextVideo(false, false)
    else
        audioNext()
    end if
    publishSession()
end sub

sub miniMediaKey(key as string)
    if m.cur = invalid then return
    if key = "play"
        togglePlayPause()
        publishSession()
    else if key = "fastforward"
        skipBy(10000&)
    else if key = "rewind"
        skipBy(-10000&)
    end if
end sub

' The shell routes Up to the parked video: focus the PiP.
sub focusPip()
    if m.parked and m.cur <> invalid and m.cur.isVideo and m.pipHit <> invalid
        m.pipHit.setFocus(true)
    end if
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
    ' a surf's tune answers once the channel's first
    ' playlist exists: a cold converted channel takes
    ' longer than the default 10 s (#2698)
    if tag = "surftune" then task.deadlineMs = 130000
    ' a subtitle's first ask waits while the server reads
    ' the whole file for it: 14 s for an episode on a nas,
    ' longer for a movie (kept there after that)
    if tag = "subvtt" then task.deadlineMs = 180000
    ' what to play: a busy server gets as long as the phone
    ' app gives it, 10 s turned a slow moment into an error
    if tag = "playable" then task.deadlineMs = 30000
    if tag = "missing" then task.deadlineMs = mzLimits().askMs
    ' a radio analyses its song first when nobody has yet
    if tag = "radio" or tag = "keepon" or tag = "flow" or tag = "dj" then task.deadlineMs = 30000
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
    ' the info sheet's error text reads the raw answer
    ' (DetailScreen's pattern): the last status + body
    m.lastHttpCode = task.httpCode
    m.lastResponseBody = response
    m.top.removeChild(task)
    if outcome = "unauthorized"
        if not m.revoked
            m.revoked = true
            m.top.deviceRevoked = true
        end if
        return
    end if
    ' the subtitle subsystem's calls need the raw body
    ' (the WebVTT text) and the HTTP code (the two
    ' clients' error words), which onApiResult's parsed
    ' shape doesn't carry — they route to their own
    ' handler with both in hand. The cue fetch, the
    ' search and the jobs read carry their own
    ' generation as the seq (a re-pick supersedes the
    ' in-flight ask, and launch bumps all three), the
    ' rest ride the attempt like everything else
    if tag = "subvtt"
        if seq = m.ssCueSeq then onSubsApiResult(tag, outcome, data, response, task.httpCode)
        return
    end if
    if tag = "subsearch"
        if seq = m.subSearchSeq then onSubsApiResult(tag, outcome, data, response, task.httpCode)
        return
    end if
    if tag = "aijobs"
        if seq = m.aiSeq then onSubsApiResult(tag, outcome, data, response, task.httpCode)
        return
    end if
    if tag = "subdl" or tag = "subdelay" or tag = "aistart" or tag = "aicancel"
        if seq = m.attempt then onSubsApiResult(tag, outcome, data, response, task.httpCode)
        return
    end if
    if tag = "missing"
        onMissing(outcome, data, task.httpCode, seq)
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
    if tag = "looks"
        if outcome = "success" then onSharedLooks(data)
        return
    end if
    if tag = "tstart"
        if seq <> m.attempt then return
        onStartAnswer(outcome, data)
        return
    end if
    if tag = "tracks"
        ' its own count: an answer about a skipped item, or
        ' about the copy that played before, is dropped and
        ' leaves the flag of the newer request alone (a new
        ' item clears it itself)
        if seq <> m.tracksSeq then return
        m.tracksInFlight = false
        refreshed = false
        if outcome = "success"
            parsed = pbParseServerTracks(data)
            if parsed.has then refreshed = true
            if parsed.has
                m.serverAudio = parsed.audio
                m.serverSubs = parsed.subs
                m.serverTracksLoaded = true
                ' the subtitle state's own read of the
                ' same answer (refreshTracks): the subs,
                ' the selection kept current by id — its
                ' delay is NOT reset — and the two
                ' refresh-driven follow-ups below
                ss = pbParseServerSubs(data)
                m.ssSubs = ss.subs
                ' loaded latches: once a tracks answer has
                ' landed for the item, the state counts as
                ' loaded (the download flow gates its
                ' refresh on it, as Android's does)
                if ss.has then m.ssLoaded = true
                if m.ssSel <> invalid
                    ' keep the picked one current by id; a
                    ' pick the new list no longer carries
                    ' stays picked — Android's refreshTracks
                    ' leaves the selection untouched then,
                    ' and its cues keep showing
                    for each s in m.ssSubs
                        if s.id = m.ssSel.id then m.ssSel = s
                    end for
                end if
                pickFromTracks(data)
                if m.aiWantMade
                    m.aiWantMade = false
                    made = pbAiSubtitleFor(m.ssSubs, m.aiLang)
                    if made <> invalid
                        ssSelect(made)
                        tellPick(pbSubPickBody(made.id))
                        m.aiMessage = "Now showing " + made.label + "."
                    else
                        m.aiMessage = "Done, but the new subtitle isn't showing up yet."
                    end if
                end if
                if m.subDlPending
                    m.subDlPending = false
                    m.subBusy = false
                    saved = pbSsSavedDownload(m.ssSubs, m.subLang)
                    if saved <> invalid
                        m.subStatus = "Subtitle saved."
                        ssSelect(saved)
                        tellPick(pbSubPickBody(saved.id))
                        if m.panel = "tracks" then closePanel()
                    else
                        m.subStatus = "Subtitle saved! Reloading stream…"
                        ssReloadStream()
                        if m.panel = "tracks" then closePanel()
                    end if
                end if
                if m.panel = "tracks"
                    buildPanelRows()
                    paintPanel()
                end if
                paintTransport()
            end if
        end if
        if not refreshed
            ' a failed refresh still ends the waits that
            ' hung on it (the download's outcome can't
            ' be told apart from a failed refresh —
            ' Android takes the same road: no saved sub
            ' found, so the stream reloads)
            if m.subDlPending
                m.subDlPending = false
                m.subBusy = false
                m.subStatus = "Subtitle saved! Reloading stream…"
                ssReloadStream()
                if m.panel = "tracks" then closePanel()
            end if
            m.aiWantMade = false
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
            focusChoiceRow(m.choiceIdx)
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
    if tag = "watched"
        if m.closePending <> invalid then m.closePending.markDone = true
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
    if tag = "endCtx"
        if seq <> m.attempt or m.endRet = invalid then return
        if outcome = "success" then m.endRet.ctx = data
        m.endRet.ctxDone = true
        return
    end if
    if tag = "showDetail"
        onPrevShowDetail(outcome, data)
        return
    end if
    if tag = "ratesocial"
        if outcome = "success" then m.rateSocial = pbRateSocial(data) else m.rateSocial = { enabled: false, ratePrompt: false }
        rateDecide()
        return
    end if
    if tag = "rating"
        if m.rate <> invalid and seq = m.attempt
            if outcome = "success" then m.rate.rating = pbParseTitleRating(data) else m.rate.rating = { present: false, stars: 0.0, canRate: false }
            rateDecide()
        end if
        return
    end if
    if tag = "rateprompt"
        if m.rate <> invalid and seq = m.attempt
            m.rate.serverAsks = (outcome = "success" and pbRatePromptAsks(data))
            m.rate.asked = true
            rateDecide()
        end if
        return
    end if
    if tag = "ratesave"
        if outcome <> "success" then showCenter("Couldn't save your rating")
        return
    end if
    if tag = "surflist"
        if outcome = "success" then m.surfList = pbLiveSurfList(data)
        paintTransport()
        return
    end if
    if tag = "surftune"
        onSurfTuned(outcome, data)
        return
    end if
    if tag = "guidenext"
        if seq <> m.attempt then return
        onGuideNext(outcome, data)
        return
    end if
    if tag = "lyrics"
        if seq <> m.attempt then return
        onLyricsAnswer(outcome, data)
        return
    end if
    if tag = "wave"
        if seq <> m.attempt then return
        onWaveAnswer(outcome, data)
        return
    end if
    if tag = "markers"
        if seq <> m.attempt then return
        if outcome = "success" then m.markers = pbParseMarkers(data)
        paintSkip()
        return
    end if
    if tag = "chapters"
        if seq <> m.attempt then return
        if outcome = "success"
            chs = pbParseChapters(data)
            for each c in chs
                c.thumb = pbAbsolutize(m.baseUrl, c.thumb)
            end for
            m.chapters = pbChaptersUsable(chs, m.durMs)
            if m.panel = "chapters" then paintChapters()
            paintTransport()
        end if
        return
    end if
    if tag = "trickplay"
        if seq <> m.attempt then return
        if outcome = "success"
            tp = pbParseTrickplay(data)
            if tp.available then m.trickplay = tp
        end if
        return
    end if
    if tag = "hlscaps"
        ' once per player (the fetch is gated in
        ' fetchPlayerExtras); the sheet section appears
        ' when the answer lands. A failure clears the
        ' gate, so the next sheet open asks again instead
        ' of the section vanishing for the player's life.
        if outcome = "success"
            m.hlsCaps = pbParseHlsCaps(data)
        else
            m.hlsCapsLoaded = false
        end if
        if m.panel = "tracks" or m.panel = "video"
            buildPanelRows()
            paintPanel()
        end if
        return
    end if
    if tag = "versions"
        if seq <> m.attempt then return
        m.versionsLoading = false
        if outcome = "success"
            m.versions = pbParseVersions(data)
            m.versionsLoaded = true
        end if
        if m.panel = "tracks" or m.panel = "video"
            buildPanelRows()
            paintPanel()
        end if
        if m.vm <> invalid then paintVm()
        return
    end if
    if tag = "vmdetail"
        ' the More panel's detail fetch (a movie's own
        ' detail, or an episode's show detail after its
        ' context): stale answers (panel closed, item
        ' moved on) drop on the seq the panel opened with
        if m.vm = invalid or seq <> m.vm.seq then return
        if outcome = "success" and data <> invalid
            if m.vm.itemType = "movie"
                d = vdParseMovieDetail(data)
                if d <> invalid
                    m.vm.title = d.title
                    m.vm.meta = pbVmMovieMeta(d)
                    m.vm.overview = d.overview
                    ' the Cast shelf + Related rails read
                    ' the parsed detail (cast, crew,
                    ' studio) — keep it, and start the
                    ' rails' fetches off its landing
                    m.vm.detail = d
                    m.vm.kind2 = "movie"
                    m.vm.selfId = d.id
                    vmSeedNotes(data)
                    m.vm.detailOk = true
                    vmKickDiscovery()
                else
                    vmFailLoad()
                end if
            else
                vmFillShow(data)
            end if
        else
            vmFailLoad()
        end if
        vmFinishLoad()
        paintVm()
        return
    end if
    if tag = "vmepctx"
        if m.vm = invalid or seq <> m.vm.seq then return
        ok = false
        if outcome = "success" and data <> invalid and rkType(data) = "roAssociativeArray"
            sid = hmIntOrDef(data.show_id, 0)
            if sid > 0
                m.vm.showId = sid
                m.vm.ctxSeason = hmIntOrDef(data.season_number, 0)
                m.vm.ctxEpisode = hmIntOrDef(data.episode_number, 0)
                fireApi("vmdetail", "get", "/api/video/detail/show/" + iplIntStr(sid), "", m.attempt)
                ' the episode's extras are its show's
                ' (loadMorePanel's fetchTitleExtras
                ' ("show", showId))
                fireApi("vmextras", "get", "/api/video/detail/show/" + iplIntStr(sid) + "/extras", "", m.attempt)
                ok = true
            end if
        end if
        if not ok
            ' a failed context fetch does not fail the
            ' panel when the playable knows its show:
            ' loadMorePanel falls back to the item's
            ' parentId (ctx?.showId ?: item.parentId) and
            ' carries on with no context — the season /
            ' episode numbers stay 0 and vmFillShow works
            ' the ctx-less way. Only with no show id from
            ' either source is the panel failed.
            fbShowId = pbVmFallbackShowId(m.vm.parentId)
            if fbShowId > 0
                m.vm.showId = fbShowId
                fireApi("vmdetail", "get", "/api/video/detail/show/" + iplIntStr(fbShowId), "", m.attempt)
                fireApi("vmextras", "get", "/api/video/detail/show/" + iplIntStr(fbShowId) + "/extras", "", m.attempt)
                ok = true
            end if
        end if
        if not ok
            m.vm.status = "failed"
            m.vm.justLoaded = true
            paintVm()
        end if
        return
    end if
    if tag = "vmnotes"
        if m.vm = invalid or seq <> m.vm.seq then return
        if outcome = "success"
            ' the fetch's list replaces whatever the
            ' panel holds (the detail's embedded seed,
            ' or the pre-mark list on the refetch)
            m.vm.notes = pbParseNotes(data)
            m.vm.notesLoaded = true
            m.vm.notesDone = true
        else if not m.vm.notesDone
            ' a failed fetch still resolves the panel's
            ' load — with the seed (or nothing) left in
            ' place, loadMorePanel's orEmpty()
            m.vm.notesLoaded = true
            m.vm.notesDone = true
        end if
        vmFinishLoad()
        paintVm()
        return
    end if
    if tag = "vmextras"
        if m.vm = invalid or seq <> m.vm.seq then return
        if outcome = "success" and data <> invalid
            m.vm.extras = vdParseTitleExtras(data)
        else
            ' Android catches a failed extras fetch to
            ' null; the panel still settles, just with
            ' no franchise rail and no More Like This
            m.vm.extras = vdEmptyExtras()
        end if
        m.vm.extrasDone = true
        vmKickDiscovery()
        vmFinishLoad()
        paintVm()
        return
    end if
    if tag = "vmcatalog"
        if m.vm = invalid or seq <> m.vm.seq then return
        if outcome = "success" and data <> invalid
            vmStartCatalogDecode(data)
        else
            ' a failed catalog leaves the rails to the
            ' franchise + payload-carried ids, the way
            ' DetailScreen's failure path settles
            m.vm.catalogReady = true
            vmTryDiscovery()
        end if
        return
    end if
    if tag = "vmcollections"
        if m.vm = invalid or seq <> m.vm.seq then return
        if outcome = "success" and data <> invalid
            m.vm.collections = hmParseCollections(data)
        end if
        m.vm.collLanded = true
        vmTryDiscovery()
        return
    end if
    if left(tag, 9) = "vmperson:"
        if m.vm = invalid or seq <> m.vm.seq then return
        if outcome = "success" and data <> invalid
            person = vpParsePerson(data)
            if person <> invalid then m.vm.people[mid(tag, 10)] = person
        end if
        if m.vm.discPending > 0 then m.vm.discPending = m.vm.discPending - 1
        vmTryDiscovery()
        return
    end if
    if tag = "vmmark"
        if m.vm = invalid or seq <> m.vm.seq then return
        if outcome = "success"
            m.vm.markSaved = "Marked " + vdClock(m.vm.markAtMs)
            fireApi("vmnotes", "get", pbNotesPath(m.vm.itemType, m.vm.itemId), "", m.attempt)
        end if
        paintVm()
        return
    end if
    if tag = "hlsstart"
        ' no m.attempt gate: the call carries its own
        ' seq, and a start the player has moved past
        ' still has to be answered for — its session
        ' exists server-side (onHlsStart deletes it)
        onHlsStart(outcome, data, seq)
        return
    end if
    if tag = "hlsprobe"
        w = m.hlsProbe
        if w = invalid or seq <> m.attempt then return
        w.inFlight = false
        if outcome = "success" or w.tries >= 20
            m.hlsProbe = invalid
            loadHlsPlaylist(w.absUrl)
        else
            w.nextMs = psNowMs() + 200&
        end if
        return
    end if
    if tag = "hlsstop"
        return
    end if
    if tag = "likedPlaylists"
        onLikedPlaylists(outcome, data)
        return
    end if
    if tag = "likedDetail"
        if outcome = "success" and data <> invalid
            detail = muParsePlaylistDetail(data)
            if detail <> invalid then m.likedState = muLikedSeed(detail)
        end if
        m.likedLoaded = true
        m.likedLoading = false
        paintTransport()
        return
    end if
    if left(tag, 5) = "like:" or left(tag, 7) = "unlike:"
        onLikeResult(outcome, mid(tag, instr(1, tag, ":") + 1))
        return
    end if
    if tag = "plist"
        onPlistResult(outcome, data)
        return
    end if
    if tag = "plistadd"
        ' fire-and-forget (the sheet marks the row added
        ' before the call; a failure stays silent)
        return
    end if
    if tag = "radio"
        onRadioResult(outcome, data, seq)
        return
    end if
    if tag = "keepon"
        onKeepOn(outcome, data, seq)
        return
    end if
    if tag = "flow"
        onFlow(outcome, data, seq)
        return
    end if
    if tag = "dj"
        onDjSongs(outcome, data, seq)
        return
    end if
    if tag = "djmodes"
        onDjModes(outcome, data)
        return
    end if
    if tag = "info"
        onInfoResult(outcome, data)
        return
    end if
    if tag = "songartist"
        onSongArtist(outcome, data)
        return
    end if
    if tag = "infowatched"
        ' fire-and-forget (the pill flips first)
        return
    end if
    if tag = "logplay"
        ' the server's number for this play; none when it wasn't kept
        if outcome = "success" and m.listen <> invalid and m.listen.seq = seq and data <> invalid
            id = hmIntOrInvalid(data.play_id)
            if id <> invalid then m.listen.playId = id
        end if
        return
    end if
    if tag = "reportsubmit"
        onReportSubmitResult(outcome)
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
    if item = invalid or item.itemType = "trailer" or item.itemType = "game_watch" or item.missing then return
    ' at a friend's, their server sees the stream itself
    if vaultVisitId() > 0 then return
    if m.sessionId = "" then return
    body = pbPresenceBody(m.sessionId, item, m.posMs, m.durMs, paused, m.baseUrl)
    fireApi("presence", "post", "/api/player/presence", body, m.attempt)
    m.lastBeatMs = psNowMs()
end sub

' saveOrQueue through ApiTask (no offline queue on Roku —
' no downloads; a failed save is simply lost, where
' Android's local-file saves wait for the connection).
sub saveProgressNow(item as object, positionMs as longinteger, durationMs as longinteger, finished as boolean, markWatched as boolean)
    if item.missing or not pbSaveAllowed(m.holds, item, positionMs, finished or markWatched) then return
    body = pbProgressBody(item, positionMs, durationMs, finished, m.baseUrl)
    fireApi("save", "put", "/api/player/progress", body, m.attempt)
    if markWatched then fireApi("watched", "post", "/api/player/watched", vdMarkWatchedBody(item.itemType, item.itemId, true, invalid), m.attempt)
end sub

' a song counts by the web player's two marks (pbListen): ten seconds heard
' puts it in the listening history, half of it or four minutes scrobbles it
sub countPlay(item as object, now as longinteger)
    if m.listen = invalid or m.listen.seq <> m.attempt then m.listen = pbListenNew(m.attempt)
    stepMs = 0&
    if m.playing and m.listenAt <> invalid then stepMs = now - m.listenAt
    m.listenAt = now
    mark = pbListenHear(m.listen, stepMs, m.durMs)
    if mark = "log"
        fireApi("logplay", "post", "/api/library/log-play", pbLogPlayBody(item, m.durMs), m.attempt)
    else if mark = "count"
        fireApi("logcount", "post", "/api/library/log-play/eligible", "{" + chr(34) + "play_id" + chr(34) + ":" + m.listen.playId.toStr() + "}", m.attempt)
    end if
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
    if m.cur = invalid or m.vol.busy or m.landMs > 0& then return
    posSec = m.video.position
    if posSec <> invalid
        nodeMs = int(posSec * 1000.0) * 1&
        ' a conversion's clock starts at its /start offset:
        ' the real position is start + the node's
        if m.playKind = "transcode"
            m.posMs = pbRealPosMs(m.transStartSec, nodeMs)
        else if m.playKind = "hls"
            m.posMs = pbRealPosMs(m.hlsStartSec, nodeMs)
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
    if m.playKind = "transcode" or m.playKind = "hls"
        if m.durEstimate
            dur = m.video.duration
            if dur <> invalid and dur > 0
                offSec = m.transStartSec
                if m.playKind = "hls" then offSec = m.hlsStartSec
                est = pbTranscodeDurationMs(offSec, int(dur * 1000.0) * 1&)
                if est > 0& then m.durMs = est
            end if
        end if
    else
        dur = m.video.duration
        if dur <> invalid and dur > 0 then m.durMs = int(dur * 1000.0) * 1&
    end if
    ' the drawn server subtitles follow the position
    paintCues()
end sub

sub onVideoState()
    st = m.video.state
    ' the guide schedules its channels on a task while a
    ' video plays over it: on a stick that starved the
    ' player (a 4K start took minutes, a channel's next
    ' item stalled into a retry). it waits while this is set
    if m.global.hasField("videoBusy")
        busy = (st = "playing" or st = "buffering")
        if m.global.videoBusy <> busy then m.global.videoBusy = busy
    end if
    if st = "playing"
        if m.gameRetryAt > 0& then showLoading(false)
        m.gameRetryAt = 0&
        ' playback starting (or resuming from a pause) gives
        ' the deck its full 5 s from now, not from whenever
        ' it was raised during the load
        if not m.playing and m.hud
            m.hudTimer.control = "stop"
            m.hudTimer.control = "start"
        end if
        m.playing = true
        m.miss.passed = 0
        refreshTracks()
        if m.pendingSeekMs > 0&
            m.video.seek = m.pendingSeekMs / 1000.0
            m.posMs = m.pendingSeekMs
            m.pendingSeekMs = 0&
        end if
        m.landMs = 0&
        pickTracksAgain()
        volPlays()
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
    paintBuffering()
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
    if item <> invalid and item.itemType = "game_watch"
        if m.closing or m.gameRetryAt > 0& or m.errorCard <> invalid then return
        delayMs = pbGameRetryDelay(item.itemType, m.gameRetries)
        if delayMs > 0
            m.gameRetries = m.gameRetries + 1
            m.gameRetryAt = psNowMs() + delayMs
            showLoading(true)
        else
            showErrorCard("Could not reconnect to the game. Check that it is still live, then retry.")
        end if
        return
    end if
    ' a guide commercial that won't decode is skipped into
    ' the next programme, never an error card (Android's
    ' VideoPlayerOverlay does the same)
    if passAdvert(item) then return
    if item <> invalid and item.missing
        passMissing()
        return
    end if
    if item <> invalid and m.vol.only and volMade(m.vol)
        volFailed(item)
        return
    end if
    m.vol.busy = false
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
    showErrorCard(msg)
end sub

' true for an advert on a guide channel: over it, into what follows. until
' that has started nothing passes twice
function passAdvert(item as dynamic) as boolean
    if item = invalid or not item.isLiveGuide or item.itemType <> "commercial" then return false
    if not m.ended
        m.ended = true
        onItemEnded()
    end if
    return true
end function

' The overlay's 400 ms loop + syncAudioProgress, on one
' 0.4 s tick: positions, beats, saves, the up-next card,
' the sleep timer, the ask sheet's autoplay answer.
' the end is reached and the node didn't notice (pbEndStuck)
function endStuck(item as object, now as longinteger) as boolean
    if m.ended or m.preview <> invalid or m.vol.busy or m.landMs > 0& or m.errorCard <> invalid or m.posMs <> m.still.posMs
        m.still = { posMs: m.posMs, sinceMs: now }
        return false
    end if
    endMs = 0&
    ' a conversion's own length grows while it loads
    dur = m.video.duration
    if m.playKind <> "transcode" and dur <> invalid and dur > 0
        endMs = int(dur * 1000.0) * 1&
        if m.playKind = "hls" then endMs = pbRealPosMs(m.hlsStartSec, endMs)
    end if
    return pbEndStuck(item.itemType, m.video.state, m.posMs, endMs, m.durMs, now - m.still.sinceMs)
end function

sub onTick()
    if m.tickTimer.control <> "start" and m.tickTimer.control <> "START" then return
    if m.closing
        checkClose()
        return
    end if
    item = m.cur
    if item = invalid then return
    now = psNowMs()
    if item.itemType = "game_watch" and not m.parked and m.errorCard = invalid
        if m.gameRetryAt > 0&
            if now >= m.gameRetryAt
                m.gameRetryAt = 0&
                m.bufferingSinceMs = 0&
                setContent(item, item.streamUrl)
            end if
            return
        end if
        if m.video.state = "buffering" and m.bufferingSinceMs > 0& and now - m.bufferingSinceMs > 15000&
            m.video.control = "stop"
            onVideoError()
            return
        end if
    end if
    ' the subtitle delay's debounced save, when its
    ' 600 ms are up (DelaySaveDebouncer on the tick)
    if m.ssDelaySave <> invalid and now >= m.ssDelaySave.dueMs then ssFireDelaySave()
    volTick(now)
    if m.trackAgain <> invalid and m.video.state = "playing" then pickTracksAgain()
    if endStuck(item, now)
        m.video.control = "stop"
        m.playing = false
        m.ended = true
        onItemEnded()
        paintTransport()
        return
    end if
    if item.isVideo then rateTick(now)
    if m.endRet <> invalid then endReturnTick(now)
    ' a song's levels asked once more, if it wasn't analysed yet
    if item.itemType = "track"
        ' a clip isn't a listen
        if not item.clip then countPlay(item, now)
        keepOnTick()
        missingTick(now)
        if m.dj.due then djShow(djSee())
    end if
    if m.waveRetryAt > 0& and now >= m.waveRetryAt and item.itemType = "track"
        m.waveRetryAt = 0&
        m.waveRetried = true
        fireApi("wave", "get", pbWavePath(item.itemId), "", m.attempt)
    end if
    ' the AI job poll, on its 3-second spacing
    ssPollAi()
    ' the live playlist wait's next probe, on its spacing
    lw = m.liveWait
    if lw <> invalid and not lw.inFlight and now >= lw.nextMs then fireLiveProbe()
    ' an HLS quality playlist's next probe, on its
    ' spacing; a probe whose ApiTask never answers
    ' counts as a failed try after 4 s, so the sequence
    ' can never stick on inFlight forever
    hp = m.hlsProbe
    if hp <> invalid and hp.inFlight and now - hp.firedMs > 4000&
        hp.inFlight = false
        if hp.tries >= 20
            m.hlsProbe = invalid
            loadHlsPlaylist(hp.absUrl)
            hp = invalid
        else
            hp.nextMs = now + 200&
        end if
    end if
    if hp <> invalid and not hp.inFlight and now >= hp.nextMs then fireHlsProbe()
    ' a scrub preview commits once, 750 ms after the
    ' last press
    if m.preview <> invalid and now - m.preview.lastMs >= 750& then commitPreview()
    ' the seek feedback pill's expiry
    if m.seekPillUntilMs > 0& and now >= m.seekPillUntilMs then clearSeekPill()
    pausedJustNow = m.wasPlaying and not m.playing
    m.wasPlaying = m.playing

    ' presence beats: video 8 s, audio 10 s
    beatMs = 10000&
    if item.isVideo then beatMs = 8000&
    if item.itemType <> "trailer" and item.itemType <> "game_watch" and now - m.lastBeatMs >= beatMs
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

    ' the up-next card + the resumed chips + the skip
    ' button's session rules — parked, the popups stay
    ' unpainted (their groups are hidden and their change
    ' keys stay stale, so the first unparked tick repaints
    ' them fresh); the session snapshot and the PiP publish
    ' instead
    if item.isVideo
        if not m.parked
            paintUpNextCard()
            paintChip()
            updateSkipState(now)
        end if
    else
        if not m.parked
            paintAudioChip()
            ' the sleep chip's countdown text moves once a
            ' second; the face repaints when it does (the
            ' chip rides paintAudioFace)
            ' the stream's quality and length can land after
            ' the song's lyrics painted the face
            if sleepChipText() <> m.sleepChipKey or faceFacts() <> m.faceFactsKey then paintAudioMeta()
        end if
    end if
    if m.centerUntilMs > 0& and now >= m.centerUntilMs
        m.centerLabel.visible = false
        m.centerUntilMs = 0&
    end if
    ' the report dialog's sent-state auto-dismiss (900 ms)
    if m.report <> invalid and m.repDoneAtMs > 0& and now >= m.repDoneAtMs
        m.repDoneAtMs = 0&
        closeReport()
    end if
    paintBuffering()
    paintSeek()
    if m.parked
        publishSession()
        paintPip()
    end if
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
    if m.vm <> invalid
        ' the item ended under the More panel: the panel
        ' goes with it and the deck comes straight back,
        ' so what follows (an advance, the Up Next card,
        ' the still-watching ask) lands on a clean deck
        m.vm = invalid
        dropVmDecodeTask()
        m.vmGroup.visible = false
        anSnap(m.hudGroup, "opacity", 1.0)
    end if
    hasNext = nextVideoItem() <> invalid
    autoplay = m.settings.autoplay_next
    if not pbPlaysOn(autoplay, item.isLiveGuide, hasNext)
        ' autoplay off: it stops and the card offers the next
        paintUpNextCard()
        return
    end if
    ' nothing next: back to its page after a wait
    ' (pbEndReturn); a key in the wait holds it here
    if pbEndReturns(hasNext, item.isLiveGuide, item.itemType, m.parked) then startEndReturn(item)
    ' playedToEnd: the guide and the queue's end play on
    ' plainly (Android calls playNextVideo() there — auto
    ' false, so the still-watching count resets); a run
    ' nobody touched asks first
    if item.isLiveGuide or not hasNext
        playNextVideo(false, true)
        return
    end if
    ' parked, no prompt can render over a browse page:
    ' the run plays on (Android's minimized player never
    ' raises the sheet either)
    if pbAsksStillWatching(m.autoRun, m.settings.still_watching_after) and not m.parked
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
    ' a guide channel moves on by its clock, not the queue
    ' its tune handed over: what's on now, at its minute
    ' (utGuideOnAirRequest). that queue ran out after the
    ' guide window and the channel stopped; it's the
    ' fallback now, when the server can't say
    if finished <> invalid and finished.isLiveGuide and finished.isVideo and finished.itemType <> "live_tv" and pbStrOf(finished.channelId) <> "" and not m.guideQueueOnly
        nowSec = CreateObject("roDateTime").AsSeconds() * 1&
        m.guideNext = { auto: auto, autoplay: autoplay, itemType: finished.itemType, itemId: finished.itemId }
        fireApi("guidenext", "get", utServerSchedulePath(nowSec - 60&, nowSec + 21600&, 0, 1, [pbStrOf(finished.channelId)]), "", m.attempt)
        return true
    end if
    m.guideQueueOnly = false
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
        m.ranOut = true
        paintTransport()
        ' the next ones may still be on their way
        if keepOn() then m.keep.goOn = true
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
    ' the list moves up by one, the focus stays on its song
    if m.zone = "queue" and m.queueIdx > 0 then m.queueIdx = m.queueIdx - 1
    startItem(m.queue[m.qIndex], "auto")
end sub

sub audioNext()
    pos2 = pbManualNextPos(m.orderPos, m.order.Count(), m.repeatMode)
    if pos2 < 0
        if keepOn() then m.keep.goOn = true
        return
    end if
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
        again = m.ended
        m.playing = true
        m.ended = false
        m.ranOut = false
        if volDue() and not again and m.pendingStart = invalid and m.errorCard = invalid
            ' turned up or down while it was paused: it plays on at that volume
            volApply()
        else if again
            m.video.control = "play"
        else
            playOn()
        end if
        if m.cur <> invalid and not m.cur.isVideo then reportPresence(false)
    end if
    paintTransport()
    publishSession()
end sub

' out of a pause. "play" starts the file over from its
' beginning, "resume" is the one that goes on
sub playOn()
    if m.video.state = "paused" or m.video.control = "pause"
        m.video.control = "resume"
    else
        m.video.control = "play"
    end if
end sub

sub seekToMs(ms as longinteger)
    if ms < 0& then ms = 0&
    if m.durMs > 0& and ms > m.durMs then ms = m.durMs
    ' seeking back into a span that was already skipped
    ' declines it for the session (the overlay's rule)
    if m.markers.Count() > 0
        span = pbSkipAt(m.markers, ms, m.durMs)
        if span <> invalid and m.skippedSpans.DoesExist(span.key) and m.posMs > span.toMs
            m.skipDeclined[span.key] = true
        end if
    end if
    if m.playKind = "hls" and m.hls <> invalid
        ' a quality session cannot be sought inside
        ' either: the session restarts at the target,
        ' replacing itself (the overlay's seek rule for
        ' an active HLS session)
        startHlsAt(ms, m.hls.quality)
        m.posMs = ms
        if m.ended and (m.durMs = 0& or ms < m.durMs) then m.ended = false
        paintSeek()
        return
    end if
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
    if m.landMs > 0&
        ' still loading: it lands there instead
        m.landMs = ms
        if m.pendingSeekMs > 0& then m.pendingSeekMs = ms
    end if
    m.video.seek = ms / 1000.0
    m.posMs = ms
    if m.ended and (m.durMs = 0& or ms < m.durMs) then m.ended = false
    paintSeek()
end sub

' skipBy with the overlay's feedback: the seek pill at
' the top centre of the picture ("« -10s" / "+10s »").
sub skipBy(delta as longinteger)
    seekToMs(m.posMs + delta)
    if delta > 0&
        showSeekPill("+10s »")
    else
        showSeekPill("« -10s")
    end if
end sub

sub showSeekPill(text as string)
    m.seekPillUntilMs = psNowMs() + 900&
    group = m.seekPillGroup
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    w = uiTextWidth(text, 15, "bold") + 56
    x = (1920 - w) \ 2
    group.appendChild(uiRound(x, 168, w, 64, 32, "0x000000D1"))
    group.appendChild(uiRing(x, 168, w, 64, 32, 3, m.theme.accent_light))
    group.appendChild(uiLabel(text, x, 168, w, 64, 15, "bold", "0xFFFFFFFF", "center"))
end sub

sub clearSeekPill()
    m.seekPillUntilMs = 0&
    while m.seekPillGroup.getChildCount() > 0
        m.seekPillGroup.removeChild(m.seekPillGroup.getChild(0))
    end while
end sub

sub toggleShuffle()
    m.shuffleOn = not m.shuffleOn
    m.undo = invalid
    if m.shuffleOn
        seed = int(psNowMs() mod 2147483647&)
        m.order = pbShuffledOrder(m.queue.Count(), m.qIndex, seed)
        m.orderPos = 0
    else
        m.order = pbNaturalOrder(m.queue.Count())
        m.orderPos = m.qIndex
    end if
    djShow(djSee())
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
    dropVmDecodeTask()
    m.liveWait = invalid
    ' a delay save still owed goes out with the close
    ' (the debouncer's flush on dispose)
    ssFlushDelay()
    volKeep()
    holdRelease()
    m.aiPolling = false
    stopHlsSession()
    m.video.control = "stop"
    if item.itemType = "live_tv"
        fireApi("liveleave", "post", pbLiveLeavePath(item.itemId), "{}", m.attempt)
    end if
    if item.itemType = "game_watch"
        ' stop counting this roku as a viewer of the live game
        fireApi("gameleave", "post", "/api/games/sessions/" + hmUrlEncode(item.itemId) + "/watch/leave", "{}", m.attempt)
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
            cp.markDone = true
            if cp.decision.markWatched and (cp.progressOk or not cp.decision.save)
                cp.markDone = false
                markWatchedNow(cp.item)
            end if
            ' the page beneath asks the server as soon as this
            ' closes: the mark is there first, or a second goes by
            cp.markUntilMs = now + 1200&
            if m.sessionId <> "" then fireApi("clearpres", "delete", pbClearPresencePath(m.sessionId), "", m.attempt)
            cp.stage = 2
            m.closeDeadlineMs = now + 400&
        end if
    else if pbCloseReady(now, m.closeDeadlineMs, cp.markDone, cp.markUntilMs)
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
    if m.global.hasField("videoBusy") then m.global.videoBusy = false
    m.tickTimer.control = "stop"
    m.vizTimer.control = "stop"
    dropVmDecodeTask()
    m.cur = invalid
    ' an ended video's page rides to the shell with the close
    if m.endReturnReq <> invalid
        m.top.endReturn = m.endReturnReq
        m.endReturnReq = invalid
    end if
    m.top.playerClosed = true
end sub

' The video ended with nothing next: wait, then close and
' hand the shell its page (onPlayerClosed navigates). An
' episode asks the server its season and number first.
sub startEndReturn(item as object)
    m.endRet = { item: item, atMs: psNowMs(), ctx: invalid, ctxDone: (item.itemType <> "episode") }
    paintEndReturn(m.endRet.atMs)
    if item.itemType = "episode"
        epId = item.itemId
        if val(epId) = 0 and epId <> "0"
            m.endRet.ctxDone = true
        else
            fireApi("endCtx", "get", "/api/player/episode/" + epId + "/context", "", m.attempt)
        end if
    end if
end sub

sub endReturnTick(now as longinteger)
    er = m.endRet
    if er = invalid then return
    if not m.ended or m.parked or m.closing or m.cur = invalid or m.cur.itemId <> er.item.itemId
        m.endRet = invalid
        paintEndReturn(now)
        return
    end if
    paintEndReturn(now)
    waited = now - er.atMs
    if waited < pbEndReturnAfterMs() then return
    ' the episode's context, a few seconds more at most
    if not er.ctxDone and waited < pbEndReturnAfterMs() + 5000 then return
    m.endRet = invalid
    paintEndReturn(now)
    m.endReturnReq = pbEndReturn(er.item, er.ctx)
    closePlayer()
end sub

' The wait's countdown over the ended frame: shown only
' while a wait is on, put away by a key (onKeyEvent).
sub paintEndReturn(now as longinteger)
    if m.endRetGroup = invalid then return
    er = m.endRet
    if er = invalid
        if m.endRetGroup.visible then m.endRetGroup.visible = false
        m.endRetLast = ""
        return
    end if
    hasPage = pbEndReturn(er.item, invalid) <> invalid
    text = pbEndReturnText(now - er.atMs, pbEndReturnName(er.item), hasPage)
    if pbEndReturnRepaint(m.endRetLast, text)
        m.endRetText.text = text
        m.endRetLast = text
    end if
    if not m.endRetGroup.visible then m.endRetGroup.visible = true
end sub

' stopPlayback (a server order, More's Stop): the overlay
' closing saves the item the same way a person's close
' does (closeVideo runs for the closed item either way).
sub stopPlayback()
    closePlayer()
end sub

' ------------------------------------------------------------ ask sheet

' The ask sheet (ResumeAskHost): an AdaptiveTvSheet in
' Panel2, 400 dp wide — the item's title, "You're partway
' through", then two ContextMenuRows (Resume first, and
' a TV focuses it). The rows are real focusables.
sub showAsk()
    ask = m.ask
    if ask = invalid then return
    m.askIdx = 0
    while m.askBg.getChildCount() > 0
        m.askBg.removeChild(m.askBg.getChild(0))
    end while
    m.askBg.appendChild(uiRound(1120, 0, 848, 1080, 48, "0x131520FF"))
    m.askBg.appendChild(uiRing(1120, 0, 848, 1080, 48, 2, "0xFFFFFF24"))
    m.askBg.appendChild(uiLabel(ask.item.title, 1172, 72, 696, 34, 16, "bold", "0xFFFFFFFF", "left"))
    m.askBg.appendChild(uiLabel("You're partway through", 1172, 112, 696, 30, 12.5, "regular", m.theme.text_secondary, "left"))
    ' parked: the sheet stays invisible and unfocused (its
    ' 10 s auto-answer still runs on the tick); unparkPlayer
    ' re-shows it if it is still pending. A person's own pick
    ' (no auto-answer) pulls the full player up instead of
    ' hanging invisibly behind the browse page
    m.askGroup.visible = not m.parked
    paintAskButtons()
    if not m.parked
        focusAskRow(0)
    else if m.askAutoMs = 0&
        m.top.miniAction = "expand"
    end if
    ' sheet entrance (AdaptiveTvSheet): fade in over
    ' 200 ms while sliding in from half the panel's
    ' width over 240 ms
    m.askGroup.translation = [400, 0]
    m.askGroup.opacity = 0.0
    anSlideX(m.askGroup, 0, 240.0)
    anFade(m.askGroup, 1.0, 200.0)
end sub

sub answerAsk(resume as boolean)
    ask = m.ask
    if ask = invalid then return
    m.ask = invalid
    m.askAutoMs = 0&
    anFade(m.askGroup, 0.0, 160.0, "askout")
    if not m.parked then m.top.setFocus(true)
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
    anFade(m.askGroup, 0.0, 160.0, "askout")
    if not m.parked then m.top.setFocus(true)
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
    paintSheetCard(m.choiceCardBg, 600, 680, 32)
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
    ' parked: invisible and unfocused like the resume ask;
    ' unparkPlayer re-shows a still-pending sheet. A sheet
    ' with no auto-answer pulls the full player up
    m.choiceGroup.visible = not m.parked
    paintChoiceButtons()
    if not m.parked
        focusChoiceRow(m.choiceIdx)
    else if ch.autoMs = 0&
        m.top.miniAction = "expand"
    end if
    ' dialog entrance (the shell overlay spec — the
    ' Android dialog names none of its own): fade in
    ' over 240 ms, the card swells from 0.97 over
    ' 260 ms around the frame centre, where the card sits
    m.choiceGroup.opacity = 0.0
    m.choiceGroup.scaleRotateCenter = [960, 540]
    m.choiceGroup.scale = [0.97, 0.97]
    anFade(m.choiceGroup, 1.0, 240.0)
    anAdd({ node: m.choiceGroup, field: "scale", from: [0.97, 0.97], to: [1.0, 1.0], dur: 260.0, delay: 0.0, ease: "fosi", tag: "", mode: "tween" })
end sub

' The choice sheet's button rows: the player's sheet-row
' form (white 0.08 at rest, a white fill with dark words
' on focus), each a real focusable.
sub paintChoiceButtons()
    group = m.choiceButtons
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    m.choiceNodes = []
    ch = m.choice
    if ch = invalid then return
    for i = 0 to ch.buttons.Count() - 1
        rg = uiGroup(0, i * 68)
        rg.focusable = true
        bg = uiRound(0, 0, 530, 56, 28, "0xFFFFFF14")
        rg.appendChild(bg)
        lb = uiLabel(ch.buttons[i].label, 24, 0, 482, 56, 14, "semibold", "0xFFFFFFFF", "left")
        rg.appendChild(lb)
        group.appendChild(rg)
        m.choiceNodes.Push({ node: rg, bg: bg, label: lb, idx: i })
    end for
    styleChoiceRows()
end sub

sub styleChoiceRows()
    for each e in m.choiceNodes
        if e.idx = m.choiceIdx
            uiTint(e.bg, "0xFFFFFFFF")
            e.label.color = "0x14141CFF"
        else
            uiTint(e.bg, "0xFFFFFF14")
            e.label.color = "0xFFFFFFFF"
        end if
    end for
end sub

sub focusChoiceRow(idx as integer)
    for each e in m.choiceNodes
        if e.idx = idx
            e.node.setFocus(true)
            exit for
        end if
    end for
end sub

sub onChoiceFocus()
    fc = m.choiceButtons.focusedChild
    if fc = invalid then return
    for each e in m.choiceNodes
        if fc.isSameNode(e.node)
            if m.choiceIdx <> e.idx
                m.choiceIdx = e.idx
                styleChoiceRows()
            end if
            return
        end if
    end for
end sub

sub answerChoice(pick as string)
    ch = m.choice
    if ch = invalid then return
    m.choice = invalid
    anFade(m.choiceGroup, 0.0, 180.0, "choiceout")
    if not m.parked then m.top.setFocus(true)
    m.confirmAnswer = pick
    np = { item: ch.item, seq: m.attempt, autoplay: false }
    if ch.isReload then np.resumeAtMs = ch.atMs
    if ch.picked then np.picked = true
    m.pendingStart = np
    showLoading(true)
    fireApi("playable", "get", pbPlayablePathConfirm(ch.item, m.capsQuery, pick), "", m.attempt)
end sub

sub cancelChoice()
    ch = m.choice
    m.choice = invalid
    anFade(m.choiceGroup, 0.0, 180.0, "choiceout")
    if not m.parked then m.top.setFocus(true)
    if ch = invalid then return
    if ch.picked
        ' another version was asked for: this one plays on
        showLoading(false)
        return
    end if
    if ch.item.DoesExist("cameFrom")
        ' the same from a version that's an item of its own
        back = ch.item.cameFrom
        back.resumeMs = m.posMs
        if m.qIndex >= 0 and m.qIndex < m.queue.Count() then m.queue[m.qIndex] = back
        startItem(back, "fresh")
        return
    end if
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
            styleChoiceRows()
            focusChoiceRow(m.choiceIdx)
        end if
        return true
    end if
    if key = "down"
        if m.choiceIdx < n - 1
            m.choiceIdx = m.choiceIdx + 1
            styleChoiceRows()
            focusChoiceRow(m.choiceIdx)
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
    if b and m.bufferingSinceMs = 0& then m.bufferingSinceMs = psNowMs()
    paintBuffering()
end sub

sub showCenter(msg as string)
    showCenterTimed(msg, 2500&)
end sub

sub showCenterTimed(msg as string, ms as longinteger)
    if m.parked then return
    m.centerLabel.text = msg
    m.centerLabel.visible = true
    m.centerUntilMs = psNowMs() + ms
end sub

sub showHud(b as boolean)
    if not b and m.preview <> invalid then commitPreview()
    if not b then m.popup = ""
    wasHud = m.hud
    m.hud = b
    ' the drawn cues lift clear of the deck (and settle
    ' back) with it
    paintCues()
    if b
        m.hudGroup.visible = true
        if not wasHud
            ' the deck's entrance (VideoPlayerOverlay.kt:
            ' 1686-1689): fade in over 200 ms while rising
            ' from a seventh of the frame over 240 ms
            m.hudGroup.translation = [0, 154]
            m.hudGroup.opacity = 0.0
            anSlideY(m.hudGroup, 0, 240.0)
            anFade(m.hudGroup, 1.0, 200.0)
        end if
    else if wasHud
        ' the deck's exit: fade out over 180 ms while
        ' sinking the same seventh; the group hides when
        ' the flight lands (anHandleDone "hudout")
        anSlideY(m.hudGroup, 154, 180.0, "hudout")
        anFade(m.hudGroup, 0.0, 180.0, "hudout")
    end if
    if b
        m.hudTimer.control = "stop"
        m.hudTimer.control = "start"
        ' a reopen always lands the deck's focus on
        ' play/pause (the overlay's initial focus),
        ' whatever zone it hid in; a poke while the deck
        ' is already up leaves the focus where it is
        if not wasHud
            btns = currentButtons()
            for i = 0 to btns.Count() - 1
                if btns[i].id = "playpause" then m.btnIdx = i
            end for
        end if
        paintTransport()
        paintSeek()
        paintSkip()
        paintUpNextCard()
        paintChip()
    end if
end sub

sub pokeHud()
    if m.hud then showHud(true)
end sub

sub onHudTimer()
    ' the 5 s TV auto-hide, while playing with nothing open
    if m.playing and m.panel = "" and m.vm = invalid and m.ask = invalid and m.choice = invalid and not m.stillWatching and m.preview = invalid and m.popup = "" and m.errorCard = invalid
        showHud(false)
    else if m.hud
        ' the timer fires once: one that landed while the
        ' video was still loading or buffering (or a popup
        ' was up) left the deck up until Back. it keeps
        ' checking until the deck can go
        m.hudTimer.control = "start"
    end if
end sub

sub paintSeek()
    item = m.cur
    if item = invalid then return
    if item.isVideo
        if m.hud then paintHudBase()
        paintTimeline()
    else
        paintAudioSeek()
        if m.lyrics <> invalid and m.lyrics.Count() > 0 and m.middleShown = "lyrics"
            if pbLyricIndex(m.lyrics, m.posMs) <> m.lyricShown then paintLyrics()
        end if
    end if
end sub

' The deck's fixed chrome: the top vignette, the
' gradient scrim (grad_deck carries the overlay's stops:
' transparent, 0.72 at 28%, 0.90 at 65%, 0.96 at the
' bottom), the badges, the title block, the Up Next pill
' and "Ends at". The timeline and transport paint into
' their own groups over it.
sub paintHudBase()
    ' change gate (the bufKey pattern): the deck's
    ' fixed chrome is decided by the item, its live /
    ' conversion badges, the next item's pill and the
    ' Ends-at minute — none of which move per tick
    key = ""
    gateItem = m.cur
    if gateItem <> invalid and gateItem.isVideo
        key = gateItem.itemType + ":" + gateItem.itemId
        if gateItem.isLiveGuide or gateItem.itemType = "live_tv" then key = key + "|live" + iplIntStr(gateItem.channelNumber)
        key = key + "|q:" + qualityBadgeKey()
        gnxt = nextVideoItem()
        if gnxt <> invalid and not gateItem.isLiveGuide then key = key + "|next:" + gnxt.title
        if m.durMs > 0& and not gateItem.isLiveGuide then key = key + "|" + endsAtText()
    end if
    if key = m.deckKey then return
    m.deckKey = key
    group = m.deckBase
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    item = m.cur
    if item = invalid or not item.isVideo then return
    group.appendChild(uiGradient("grad_vignette", 0, 0, 1920, 200, "0x000000FF"))
    group.appendChild(uiGradient("grad_deck", 0, 470, 1920, 610, "0x000000FF"))
    ' badges row
    bx = 80
    if item.isLiveGuide or item.itemType = "live_tv"
        liveText = "LIVE"
        if item.channelNumber >= 0 then liveText = "LIVE · CH " + iplIntStr(item.channelNumber)
        bw = uiTextWidth(liveText, 12, "bold") + 62
        group.appendChild(uiRound(bx, 660, bw, 40, 20, "0x0000008C"))
        group.appendChild(uiRing(bx, 660, bw, 40, 20, 2, "0xFFFFFF2E"))
        group.appendChild(uiRound(bx + 16, 672, 16, 16, 8, m.theme.danger))
        group.appendChild(uiLabel(liveText, bx + 42, 660, bw - 42, 40, 12, "bold", "0xFFFFFFFF", "left"))
        bx = bx + bw + 16
    end if
    paintQualityBadges(group)
    ' the Up Next pill, right end of the badges line
    nxt = nextVideoItem()
    if nxt <> invalid and not item.isLiveGuide
        pillText = "Up Next · " + nxt.title
        tw = uiTextWidth(pillText, 12.5, "semibold")
        if tw > 470 then tw = 470
        bw = tw + 78
        bx2 = 1840 - bw
        group.appendChild(uiRound(bx2, 660, bw, 40, 20, "0x0000008C"))
        group.appendChild(uiRing(bx2, 660, bw, 40, 20, 2, "0xFFFFFF2E"))
        group.appendChild(uiIcon("skip_next", bx2 + 14, 668, 24, "0xFFFFFFFF"))
        group.appendChild(uiLabel(pillText, bx2 + 46, 660, tw + 16, 40, 12.5, "semibold", "0xFFFFFFFF", "left"))
    end if
    group.appendChild(uiLabel(item.title, 80, 704, 1180, 56, 26, "extrabold", "0xFFFFFFFF", "left"))
    group.appendChild(uiLabel(item.subtitle, 80, 762, 1180, 36, 14, "regular", m.theme.text_soft, "left"))
    if m.durMs > 0& and not item.isLiveGuide
        group.appendChild(uiLabel(endsAtText(), 1290, 762, 550, 36, 13, "medium", "0xFFFFFFBF", "right"))
    end if
end sub

' The quality badges, top right in the deck's vignette
' (QualityBadgeRow.kt): picture, hdr, atmos, sound, and
' direct or converted. They live in the hud, so they
' fade and slide with it.
function currentQualityBadges() as object
    rung = ""
    if m.playKind = "hls" and m.hls <> invalid then rung = hmPrimStr(m.hls.quality)
    if m.tcQuality <> "" then rung = m.tcQuality
    ' the picture is the file's own when only the sound is made
    converted = onConversion() and not (m.vol.only and m.tcBurn < 0)
    return volBadges(pbQualityBadges(m.playQuality, converted or m.playKind = "hls", rung), m.vol)
end function

function qualityBadgeKey() as string
    key = ""
    for each b in currentQualityBadges()
        key = key + b.text + "|"
    end for
    return key
end function

sub paintQualityBadges(group as object)
    badges = currentQualityBadges()
    if badges.Count() = 0 then return
    gold = "0xF5B942FF"
    widths = []
    total = 0
    for each b in badges
        weight = "bold"
        if b.tone = "direct" then weight = "semibold"
        w = uiTextWidth(b.text, 12, weight) + 36
        widths.Push(w)
        total = total + w
    end for
    total = total + 12 * (badges.Count() - 1)
    x = 1840 - total
    for i = 0 to badges.Count() - 1
        b = badges[i]
        w = widths[i]
        fill = "0x00000073"
        ring = "0xFFFFFF2E"
        ink = "0xFFFFFFEB"
        weight = "bold"
        if b.tone = "hdr"
            ring = thAlpha(gold, "8C")
            ink = gold
        else if b.tone = "atmos"
            ring = thAlpha(m.theme.accent_light, "8C")
            ink = m.theme.accent_light
        else if b.tone = "direct"
            ring = "0xFFFFFF29"
            ink = "0xFFFFFFAD"
            weight = "semibold"
        else if b.tone = "converted"
            fill = thAlpha(m.theme.accent, "4D")
            ring = thAlpha(m.theme.accent_light, "73")
        end if
        group.appendChild(uiRound(x, 44, w, 40, 12, fill))
        group.appendChild(uiRing(x, 44, w, 40, 12, 2, ring))
        group.appendChild(uiLabel(b.text, x, 44, w, 40, 12, weight, ink, "center"))
        x = x + w + 12
    end for
end sub

' "Ends at 9:41 PM": the wall clock when the item ends
' at the position reached.
function endsAtText() as string
    remainMs = m.durMs - m.posMs
    if remainMs < 0& then remainMs = 0&
    dt = CreateObject("roDateTime")
    target = CreateObject("roDateTime")
    target.fromSeconds(dt.asSeconds() + int(remainMs \ 1000&))
    target.toLocalTime()
    h = target.getHours()
    ampm = "AM"
    if h >= 12 then ampm = "PM"
    h12 = h mod 12
    if h12 = 0 then h12 = 12
    mm = iplIntStr(target.getMinutes())
    if len(mm) < 2 then mm = "0" + mm
    return "Ends at " + iplIntStr(h12) + ":" + mm + " " + ampm
end function

' The wavy timeline (TvWavyTimeline): the played part
' waves while playing (amplitude 3.2 dp, wavelength
' 34 dp, the phase looping over 1400 ms, easing flat
' toward the head; the gradient runs AccentLight ->
' AccentNeon -> white in bands where Android lerps it
' continuously) and lies flat when paused; the unplayed
' part is white 0.20 with the buffered stretch at 0.36;
' chapter starts cut 3 px gaps; marker spans tint
' AccentLight 0.55 under the wave. While a scrub
' preview runs, a ring marks the target, a white 0.55
' line stretches from the real head, and the bubble
' over it carries the trickplay tile (or just the time
' chip when the server has no trickplay).
sub paintTimeline()
    ' change gate (the bufKey pattern): rebuild only
    ' when a painted input moves — the position or
    ' buffered second, the chapter / marker sets, the
    ' preview target, the focus ring, or the wave's
    ' phase (bucketed at 350 ms, so the wave still
    ' animates); paused and still, it paints once
    key = ""
    gateItem = m.cur
    if gateItem <> invalid and gateItem.isVideo
        hudBit = "0"
        if m.hud then hudBit = "1"
        focBit = "0"
        if m.zone = "seek" then focBit = "1"
        playBit = "0"
        if m.playing then playBit = "1"
        bufSec = -1
        if m.video.hasField("bufferedPosition")
            bpv = m.video.bufferedPosition
            if bpv <> invalid then bufSec = int(bpv)
        end if
        chapSig = iplIntStr(m.chapters.Count())
        if m.chapters.Count() > 0 then chapSig = chapSig + ":" + iplIntStr(int(m.chapters[0].startMs)) + ":" + iplIntStr(int(m.chapters[m.chapters.Count() - 1].startMs))
        markSig = iplIntStr(m.markers.Count())
        if m.markers.Count() > 0 then markSig = markSig + ":" + iplIntStr(int(m.markers[0].startMs)) + ":" + iplIntStr(int(m.markers[m.markers.Count() - 1].startMs))
        prevSec = -1
        if m.preview <> invalid then prevSec = int(m.preview.targetMs \ 1000&)
        phaseBucket = -1
        if m.playing and m.hud then phaseBucket = int((psNowMs() mod 1400&) \ 350&)
        key = gateItem.itemType + ":" + gateItem.itemId + "|" + hudBit + "|" + iplIntStr(int(m.posMs \ 1000&)) + "|" + iplIntStr(bufSec) + "|" + iplIntStr(int(m.durMs \ 1000&)) + "|" + playBit + "|" + focBit + "|" + chapSig + "|" + markSig + "|" + iplIntStr(prevSec) + "|" + iplIntStr(phaseBucket) + "|" + m.theme.accent + m.theme.accent_light + m.theme.accent_neon
    end if
    if key = m.timelineKey then return
    m.timelineKey = key
    group = m.deckTimeline
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    item = m.cur
    if item = invalid or not item.isVideo or not m.hud then return
    dur = m.durMs
    previewing = m.preview <> invalid
    shownMs = m.posMs
    if previewing then shownMs = m.preview.targetMs
    frac = 0.0
    if dur > 0& then frac = pbFrac(m.posMs, dur)
    if frac < 0.0 then frac = 0.0
    if frac > 1.0 then frac = 1.0
    trackX = 80
    trackW = 1760
    cy = 866
    focused = (m.zone = "seek")
    thick = 8
    if focused then thick = 12
    playedX = trackX + int(frac * trackW)
    ' the buffered stretch, on the item's own clock
    bufFrac = frac
    if m.video.hasField("bufferedPosition")
        bp = m.video.bufferedPosition
        if bp <> invalid and dur > 0&
            offMs = 0&
            if m.playKind = "transcode" then offMs = int(m.transStartSec * 1000.0) * 1&
            if m.playKind = "hls" then offMs = int(m.hlsStartSec * 1000.0) * 1&
            bf = pbFrac(offMs + int(bp * 1000.0) * 1&, dur)
            if bf > bufFrac then bufFrac = bf
            if bufFrac > 1.0 then bufFrac = 1.0
        end if
    end if
    ' chapter boundaries inside the track
    bounds = [0.0]
    if dur > 0&
        for each c in m.chapters
            f = pbFrac(c.startMs, dur)
            if f > 0.0 and f < 1.0 then bounds.Push(f)
        end for
    end if
    bounds.Push(1.0)
    ' unplayed + buffered, segment by segment (the 3 px
    ' chapter gaps fall between segments)
    for si = 0 to bounds.Count() - 2
        s0 = bounds[si]
        s1 = bounds[si + 1]
        x0 = trackX + int(s0 * trackW)
        if si > 0 then x0 = x0 + 3
        x1 = trackX + int(s1 * trackW)
        if si < bounds.Count() - 2 then x1 = x1 - 3
        if x1 > x0
            group.appendChild(uiRect(x0, cy - thick \ 2, x1 - x0, thick, "0xFFFFFF33"))
            bx1 = x1
            if s1 > bufFrac then bx1 = trackX + int(bufFrac * trackW)
            if bx1 > x0 then group.appendChild(uiRect(x0, cy - thick \ 2, bx1 - x0, thick, "0xFFFFFF5C"))
        end if
    end for
    ' marker spans tint the unplayed track
    if dur > 0&
        for each mk in m.markers
            f0 = pbFrac(mk.startMs, dur)
            f1 = 1.0
            if mk.endMs >= 0& then f1 = pbFrac(mk.endMs, dur)
            if f1 > 1.0 then f1 = 1.0
            if f1 > f0
                group.appendChild(uiRect(trackX + int(f0 * trackW), cy - thick \ 2, int((f1 - f0) * trackW), thick, thAlpha(m.theme.accent_light, "8C")))
            end if
        end for
    end if
    ' the played part
    if playedX > trackX
        if m.playing
            phasePx = ((psNowMs() mod 1400&) / 1400.0) * 68.0
            span = playedX - trackX
            x = trackX
            while x < playedX
                t = (x - trackX) / span
                inGap = false
                for bi = 1 to bounds.Count() - 2
                    gx = trackX + int(bounds[bi] * trackW)
                    if x >= gx - 1 and x < gx + 3 then inGap = true
                end for
                if not inGap
                    yOff = 6.4 * sin(6.2831853 * (x - phasePx) / 68.0) * (1.0 - 0.8 * t)
                    col = m.theme.accent_light
                    if t >= 0.8
                        col = "0xFFFFFFFF"
                    else if t >= 0.5
                        col = m.theme.accent_neon
                    end if
                    group.appendChild(uiRect(x, cy + int(yOff) - thick \ 2, 5, thick, col))
                end if
                x = x + 8
            end while
        else
            ' paused: the flat line, in the same bands
            mid1 = trackX + int((playedX - trackX) * 0.5)
            mid2 = trackX + int((playedX - trackX) * 0.8)
            group.appendChild(uiRect(trackX, cy - thick \ 2, mid1 - trackX, thick, m.theme.accent_light))
            if mid2 > mid1 then group.appendChild(uiRect(mid1, cy - thick \ 2, mid2 - mid1, thick, m.theme.accent_neon))
            if playedX > mid2 then group.appendChild(uiRect(mid2, cy - thick \ 2, playedX - mid2, thick, "0xFFFFFFFF"))
        end if
    end if
    ' a scrub preview: the stretch line, the target ring,
    ' the bubble
    if previewing
        targetX = playedX
        if dur > 0& then targetX = trackX + int(pbFrac(shownMs, dur) * trackW)
        lx0 = playedX
        lx1 = targetX
        if lx1 < lx0
            tmp = lx0
            lx0 = lx1
            lx1 = tmp
        end if
        if lx1 > lx0 then group.appendChild(uiRect(lx0, cy - 2, lx1 - lx0, 4, "0xFFFFFF8C"))
        group.appendChild(uiRing(targetX - 22, cy - 22, 44, 44, 22, 3, "0xFFFFFFFF"))
        paintScrubBubble(group, targetX, shownMs)
    end if
    ' the head (a white circle, glowing when focused)
    if focused then group.appendChild(uiRound(playedX - 38, cy - 38, 76, 76, 38, "0xFFFFFF38"))
    headR = 12
    if focused then headR = 18
    group.appendChild(uiRound(playedX - headR, cy - headR, headR * 2, headR * 2, headR, "0xFFFFFFFF"))
    ' the labels under the track: elapsed, the centred
    ' chapter / hint line, remaining
    group.appendChild(uiLabel(vdClock(shownMs), trackX, 884, 220, 30, 13, "medium", "0xFFFFFFFF", "left"))
    centreText = ""
    chIdx = pbChapterIndexAt(m.chapters, shownMs)
    if chIdx >= 0 then centreText = m.chapters[chIdx].title
    if focused and not previewing then centreText = "Left and right skip · hold to go faster · OK pauses"
    if centreText <> "" then group.appendChild(uiLabel(centreText, 460, 884, 1000, 30, 12.5, "medium", "0xFFFFFFBF", "center"))
    group.appendChild(uiLabel(pbRemainingText(dur - shownMs), 1540, 884, 300, 30, 13, "medium", "0xFFFFFF8C", "right"))
end sub

' The scrub bubble: the trickplay tile for the target
' moment (the sprite sheet cropped by a MaskGroup to
' the one tile), with the time chip under it; without a
' manifest, the chip alone.
sub paintScrubBubble(group as object, targetX as integer, targetMs as longinteger)
    item = m.cur
    chIdx = pbChapterIndexAt(m.chapters, targetMs)
    chTitle = ""
    if chIdx >= 0 then chTitle = m.chapters[chIdx].title
    timeText = vdClock(targetMs)
    chipW = uiTextWidth(timeText, 16, "bold") + 44
    if chTitle <> "" then chipW = chipW + 16 + uiTextWidth(chTitle, 11.5, "medium")
    chipX = targetX - chipW \ 2
    if chipX < 80 then chipX = 80
    if chipX + chipW > 1840 then chipX = 1840 - chipW
    chipY = 756
    if m.trickplay <> invalid and item <> invalid
        tile = pbTrickplayTile(m.trickplay, targetMs)
        bw = 400
        bh = 225
        bx = targetX - 200
        if bx < 80 then bx = 80
        if bx + bw > 1840 then bx = 1840 - bw
        by = 756 - 14 - bh
        mg = CreateObject("roSGNode", "MaskGroup")
        mg.maskUri = "pkg:/images/ui/mask_400x225_r20.png"
        ' MaskGroup measures maskSize in 720p units even
        ' on an fhd manifest (the 2/3 rule), and a masked
        ' group rides at 0.99, never the direct path
        mg.maskSize = [uiMaskDim(bw), uiMaskDim(bh)]
        mg.opacity = 0.99
        mg.translation = [bx, by]
        bgRect = CreateObject("roSGNode", "Rectangle")
        bgRect.width = bw
        bgRect.height = bh
        bgRect.color = m.theme.card
        mg.appendChild(bgRect)
        poster = CreateObject("roSGNode", "Poster")
        scaleF = 400.0 / m.trickplay.tileW
        poster.width = int(m.trickplay.tileW * m.trickplay.cols * scaleF)
        poster.height = int(m.trickplay.tileH * m.trickplay.rows * scaleF)
        ' a tile displays 400 wide; its height follows
        ' the manifest's own tile shape, not a 16:9 guess
        tileDispH = int(m.trickplay.tileH * scaleF)
        poster.translation = [-tile.col * 400, -tile.row * tileDispH]
        poster.loadDisplayMode = "scaleToFit"
        rkArt(poster, m.baseUrl + pbTrickplaySpritePath(item.itemType, item.itemId, tile.sprite))
        mg.appendChild(poster)
        group.appendChild(mg)
    end if
    group.appendChild(uiRound(chipX, chipY, chipW, 56, 20, "0x000000C7"))
    tx = chipX + 22
    group.appendChild(uiLabel(timeText, tx, chipY, uiTextWidth(timeText, 16, "bold") + 4, 56, 16, "bold", "0xFFFFFFFF", "left"))
    if chTitle <> ""
        tx = tx + uiTextWidth(timeText, 16, "bold") + 16
        group.appendChild(uiLabel(chTitle, tx, chipY, uiTextWidth(chTitle, 11.5, "medium") + 4, 56, 11.5, "medium", "0xFFFFFFBF", "left"))
    end if
end sub

' ------------------------------------------------------------ scrub preview
'
' The overlay's scrub model: Left/Right on the timeline
' moves a PREVIEW head (the picture keeps playing); the
' step grows with quick repeats (pbSeekStepMs); the
' seek commits once, 750 ms after the last press (or at
' once on OK / Down / focus loss); Back cancels it.

sub previewPress(dir as integer)
    holdRelease()
    previewStep(dir)
    if m.preview <> invalid then holdStart("seek", dir)
end sub

' a roku says when a key goes down and when it comes up, and
' nothing in between: what a held key repeats is stepped here
sub holdStart(what as string, dir as integer)
    m.hold = { what: what, dir: dir }
    m.holdTimer.duration = 0.45
    m.holdTimer.control = "start"
end sub

sub onKeyHold()
    h = m.hold
    if h = invalid then return
    goOn = false
    if h.what = "volume" and m.panel <> ""
        before = m.vol.want
        volSet(volNext(m.vol, h.dir))
        goOn = m.vol.want <> before and m.vol.want <> 100
    else if h.what = "seek" and m.preview <> invalid
        fromMs = m.preview.targetMs
        previewStep(h.dir)
        goOn = m.preview.targetMs <> fromMs
    end if
    if not goOn
        holdRelease()
        return
    end if
    m.holdTimer.duration = 0.12
    m.holdTimer.control = "start"
end sub

sub holdRelease()
    m.hold = invalid
    m.holdTimer.control = "stop"
end sub

sub previewStep(dir as integer)
    if m.cur = invalid then return
    if m.cur.isLiveGuide or m.cur.itemType = "live_tv"
        skipBy(dir * 10000&)
        return
    end if
    now = psNowMs()
    if m.preview = invalid then m.preview = { targetMs: m.posMs, lastMs: 0&, repeats: 0 }
    pv = m.preview
    if pv.lastMs > 0& and now - pv.lastMs > 600& then pv.repeats = 0
    pv.targetMs = pv.targetMs + dir * pbSeekStepMs(pv.repeats, m.durMs)
    if pv.targetMs < 0& then pv.targetMs = 0&
    if m.durMs > 0& and pv.targetMs > m.durMs then pv.targetMs = m.durMs
    pv.repeats = pv.repeats + 1
    pv.lastMs = now
    pokeHud()
    paintSeek()
end sub

sub commitPreview()
    pv = m.preview
    if pv = invalid then return
    m.preview = invalid
    if pv.targetMs = m.posMs
        paintSeek()
    else
        seekToMs(pv.targetMs)
    end if
end sub

sub cancelPreview()
    if m.preview = invalid then return
    m.preview = invalid
    paintSeek()
end sub

' The current face's transport buttons, as data. Kinds:
' "play" (the white circle), "circle" (the round skip
' buttons), "pill" (a CinemaPill). The player's focus
' language is a white fill with dark content; the accent
' lives on the wave and the eyebrows only.
function currentButtons() as object
    item = m.cur
    if item = invalid then return []
    if item.isVideo
        out = []
        canStartOver = item.partyId = "" and not item.isLiveGuide and (item.itemType = "movie" or item.itemType = "episode" or item.itemType = "youtube" or item.itemType = "home")
        hasPrev = pbHasPrevious(item, m.history) and item.partyId = "" and not item.isLiveGuide
        if hasPrev then out.Push({ id: "prev", kind: "circle", icon: "skip_previous" })
        out.Push({ id: "minus10", kind: "circle", icon: "replay_10" })
        if m.playing
            out.Push({ id: "playpause", kind: "play", icon: "pause" })
        else
            out.Push({ id: "playpause", kind: "play", icon: "play_arrow" })
        end if
        out.Push({ id: "plus10", kind: "circle", icon: "forward_10" })
        if nextVideoItem() <> invalid and item.partyId = "" and not item.isLiveGuide
            out.Push({ id: "next", kind: "circle", icon: "skip_next" })
        end if
        ' CH - / CH + on a live channel (Android's onSurfChannel)
        if (item.itemType = "live_tv" and m.surfList <> invalid and m.surfList.Count() > 1) or (item.isLiveGuide and item.itemType <> "live_tv" and m.guideSurf <> invalid)
            out.Push({ id: "chdown", kind: "pill", label: "CH −" })
            out.Push({ id: "chup", kind: "pill", label: "CH +" })
        end if
        if canStartOver and not hasPrev then out.Push({ id: "startover", kind: "circle", icon: "restart_alt" })
        out.Push({ id: "tracks", kind: "pill", icon: "subtitles", label: "Audio", side: "right" })
        ' Video: quality, versions and brightness (android's Video button)
        out.Push({ id: "video", kind: "pill", icon: "tune", label: "Video", side: "right" })
        if m.chapters.Count() > 0 then out.Push({ id: "chapters", kind: "pill", label: "Chapters", side: "right" })
        ' Info and Report, as Android's TV pills (Info for the
        ' kinds the info route knows, Report always)
        if pbInfoServerType(item.itemType) <> "" then out.Push({ id: "info", kind: "pill", icon: "info_outlined", label: "Info", side: "right" })
        if vaultVisitId() = 0 then out.Push({ id: "report", kind: "pill", icon: "flag", label: "Report", side: "right" })
        return out
    end if
    out = []
    liked = trackLiked()
    likeIcon = "favorite_border"
    likeLabel = "Like"
    if liked
        likeIcon = "favorite"
        likeLabel = "Liked"
    end if
    if vaultVisitId() = 0 then out.Push({ id: "like", kind: "pill", icon: likeIcon, label: likeLabel })
    out.Push({ id: "shuffle", kind: "circle", icon: "shuffle", on: m.shuffleOn })
    out.Push({ id: "prev", kind: "bigcircle", icon: "skip_previous" })
    if m.playing
        out.Push({ id: "playpause", kind: "play", icon: "pause" })
    else
        out.Push({ id: "playpause", kind: "play", icon: "play_arrow" })
    end if
    out.Push({ id: "next", kind: "bigcircle", icon: "skip_next" })
    if item.itemType = "audiobook" or item.itemType = "podcast_episode"
        out.Push({ id: "startover", kind: "circle", icon: "restart_alt" })
    end if
    repIcon = "repeat"
    if m.repeatMode = "one" then repIcon = "repeat_one"
    out.Push({ id: "repeat", kind: "circle", icon: repIcon, on: m.repeatMode <> "off" })
    out.Push({ id: "more", kind: "pill", label: "More" })
    return out
end function

sub paintTransport()
    item = m.cur
    if item = invalid then return
    btns = currentButtons()
    m.btns = btns
    if m.btnIdx >= btns.Count() then m.btnIdx = btns.Count() - 1
    if m.btnIdx < 0 then m.btnIdx = 0
    if item.isVideo
        paintVideoTransport(btns)
    else
        paintAudioTransport(btns)
    end if
end sub

' One transport button's width, by kind.
function btnWidth(b as object) as integer
    if b.kind = "play" then return 100
    if b.kind = "circle" then return 84
    if b.kind = "bigcircle" then return 96
    w = uiTextWidth(b.label, 11, "semibold") + 40
    if b.DoesExist("icon") then w = w + 42
    return w
end function

' A CinemaPill: black 0.55 with a white 0.18 ring at
' rest, a white fill with dark content when focused.
sub drawPill(group as object, b as object, x as integer, cy as integer, focused as boolean)
    w = btnWidth(b)
    h = 60
    y = cy - h \ 2
    if focused
        group.appendChild(uiRound(x, y, w, h, 30, fi("0xFFFFFFFF")))
    else
        group.appendChild(uiRound(x, y, w, h, 30, fi("0x0000008C")))
        group.appendChild(uiRing(x, y, w, h, 30, 2, fi("0xFFFFFF2E")))
    end if
    fg = fi("0xFFFFFFFF")
    if focused then fg = fi("0x14141CFF")
    tx = x + 20
    if b.DoesExist("icon")
        iconCol = fg
        if b.id = "like" and trackLiked() then iconCol = "0xF43F5EFF"
        group.appendChild(uiIcon(b.icon, tx, cy - 15, 30, iconCol))
        tx = tx + 42
    end if
    textCol = fg
    if b.id = "like" and trackLiked() and not focused then textCol = "0xF43F5EFF"
    group.appendChild(uiLabel(b.label, tx, y, w - (tx - x) - 12, h, 11, "semibold", textCol, "left"))
end sub

' A round skip button: a dark disc at rest, white when
' focused; an "on" state (shuffle / repeat) tints the
' icon with the accent and sets a dot under the button.
sub drawCircleBtn(group as object, b as object, x as integer, cy as integer, focused as boolean, d as integer)
    y = cy - d \ 2
    if focused
        group.appendChild(uiRound(x, y, d, d, d \ 2, fi("0xFFFFFFFF")))
    else
        group.appendChild(uiRound(x, y, d, d, d \ 2, fi("0x0000008C")))
        group.appendChild(uiRing(x, y, d, d, d \ 2, 2, fi("0xFFFFFF2E")))
    end if
    iconSize = 44
    if d >= 96 then iconSize = 48
    iconCol = fi("0xFFFFFFFF")
    if focused
        iconCol = fi("0x14141CFF")
    else if b.DoesExist("on") and b.on
        iconCol = faBright()
    end if
    group.appendChild(uiIcon(b.icon, x + (d - iconSize) \ 2, cy - iconSize \ 2, iconSize, iconCol))
    if b.DoesExist("on") and b.on
        group.appendChild(uiRound(x + d \ 2 - 5, cy + d \ 2 + 8, 10, 10, 5, faAccent()))
    end if
end sub

' The white play circle: 100 px on video, 120 on the
' audio face; focused it grows with a soft white glow.
sub drawPlayBtn(group as object, b as object, x as integer, cy as integer, focused as boolean, d as integer)
    if focused
        gd = d + 24
        group.appendChild(uiRound(x + (d - gd) \ 2, cy - gd \ 2, gd, gd, gd \ 2, fi("0xFFFFFF2E")))
        d = d + 8
        x = x - 4
    end if
    group.appendChild(uiRound(x, cy - d \ 2, d, d, d \ 2, fi("0xFFFFFFFF")))
    iconSize = 60
    if d >= 120 then iconSize = 64
    group.appendChild(uiIcon(b.icon, x + d \ 2 - iconSize \ 2, cy - iconSize \ 2, iconSize, fi("0x000000FF")))
end sub

sub paintVideoTransport(btns as object)
    group = m.deckTransport
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    if not m.hud then return
    cy = 970
    focusedZone = (m.zone = "buttons")
    ' the left cluster
    x = 80
    for i = 0 to btns.Count() - 1
        b = btns[i]
        if b.DoesExist("side") and b.side = "right" then goto nextLeft
        focused = focusedZone and i = m.btnIdx
        if b.kind = "play"
            drawPlayBtn(group, b, x, cy, focused, 100)
        else if b.kind = "pill"
            drawPill(group, b, x, cy, focused)
        else
            drawCircleBtn(group, b, x, cy, focused, 84)
        end if
        x = x + btnWidth(b) + 20
        nextLeft:
    end for
    ' the right pills, right-aligned to the deck padding
    totalW = 0
    for i = 0 to btns.Count() - 1
        b = btns[i]
        if b.DoesExist("side") and b.side = "right"
            if totalW > 0 then totalW = totalW + 16
            totalW = totalW + btnWidth(b)
        end if
    end for
    x = 1840 - totalW
    for i = 0 to btns.Count() - 1
        b = btns[i]
        if b.DoesExist("side") and b.side = "right"
            focused = focusedZone and i = m.btnIdx
            drawPill(group, b, x, cy, focused)
            x = x + btnWidth(b) + 16
        end if
    end for
    ' the peek row under the buttons (movie / episode
    ' items only): a centred chevron pill — in the
    ' overlay, focus landing on it opens the More panel;
    ' the port's focus never rests on the deck's rows,
    ' so the pill paints at its rest treatment and Down
    ' off the buttons opens the panel (videoKey)
    if m.cur <> invalid and not m.cur.isLiveGuide and (m.cur.itemType = "movie" or m.cur.itemType = "episode")
        text = "Details & cast"
        if m.cur.itemType = "episode" then text = "Episodes, details & cast"
        tw = uiTextWidth(text, 12, "semibold")
        w = tw + 64 + 36 + 12
        x = (1920 - w) \ 2
        group.appendChild(uiIcon("expand_more", x + 32, 1044, 36, "0xFFFFFFB3"))
        group.appendChild(uiLabel(text, x + 32 + 36 + 12, 1040, tw + 4, 44, 12, "semibold", "0xFFFFFFB3", "left"))
    end if
end sub

sub paintAudioTransport(btns as object)
    group = m.audioTransportGroup
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    cy = 950
    focusedZone = (m.zone = "buttons")
    x = 992
    for i = 0 to btns.Count() - 1
        b = btns[i]
        focused = focusedZone and i = m.btnIdx
        w = btnWidth(b)
        if b.kind = "play"
            drawPlayBtn(group, b, x, cy, focused, 120)
            w = 120
        else if b.kind = "pill"
            drawPill(group, b, x, cy, focused)
        else if b.kind = "bigcircle"
            drawCircleBtn(group, b, x, cy, focused, 96)
        else
            drawCircleBtn(group, b, x, cy, focused, 84)
        end if
        x = x + w + 16
    end for
end sub

' ------------------------------------------------------------ the audio face
'
' TvMusicNowPlaying at the port's scale: the cover at
' 74% of the frame's height (800 px, radius 40, with a
' soft shadow), then the right column — the chips row,
' the title block, the queue, the Sonic waveform
' scrubber and the circular transport (painted by
' paintTransport). The whole face paints into audioBase;
' the waveform and transport have their own groups so
' the tick and the keys can repaint them alone.

' One info chip (the chips row's pill): white 0.08 at
' rest, accent-tinted when accented. Returns its width.
function drawInfoChip(group as object, x as integer, y as integer, text as string, accented as boolean) as integer
    w = uiTextWidth(text, 11, "bold") + 36
    bg = fi("0xFFFFFF14")
    fg = fi("0xFFFFFFFF")
    if accented
        bg = thAlpha(faAccent(), "29")
        fg = faBright()
    end if
    group.appendChild(uiRound(x, y, w, 44, 22, bg))
    group.appendChild(uiLabel(text, x, y, w, 44, 11, "bold", fg, "center"))
    return w
end function

' The quality chip's words, from the playable answer's
' mime (the track's own format).
function audioQualityChip() as string
    mime = lcase(m.streamMime)
    if volMade(m.vol) then mime = "audio/aac"
    if mime = "" then return ""
    slash = instr(1, mime, "/")
    if slash = 0 then return ""
    subType = mid(mime, slash + 1)
    if subType = "flac" then return "LOSSLESS · FLAC"
    if subType = "wav" or subType = "x-wav" then return "LOSSLESS · WAV"
    if subType = "alac" then return "LOSSLESS · ALAC"
    if subType = "mpeg" then return "MP3"
    if subType = "aac" or subType = "mp4" then return "AAC"
    if subType = "ogg" or subType = "vorbis" then return "OGG"
    if subType = "opus" then return "OPUS"
    return ucase(subType)
end function

' what the face says about the stream
function faceFacts() as string
    facts = audioQualityChip() + "|" + volChip(m.vol) + "|" + m.vol.made
    if m.durMs > 0& then facts = facts + "|" + vdClock(m.durMs)
    return facts
end function

function sleepChipText() as string
    if m.sleepAtEnd then return "Sleep · End"
    if m.sleepEndsAtMs > 0&
        leftMs = m.sleepEndsAtMs - psNowMs()
        if leftMs < 0& then leftMs = 0&
        return "Sleep · " + vdClock(leftMs)
    end if
    return ""
end function

sub paintAudioFace()
    ' asked before anything goes: a row that's taken away with the focus on it
    ' takes the focus along, and no key reaches the player any more
    hadFocus = (m.audioBase.focusedChild <> invalid)
    ' first: new colours paint the face themselves (onSkinLook)
    skinSay()
    group = m.audioBase
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    item = m.cur
    if item = invalid or item.isVideo then return
    ' the cover, or what the skin has in its place, is
    ' SkinStage's. the visualizer (the "Music visuals"
    ' pick) goes over it
    if m.showViz
        group.appendChild(uiRound(112, 118, 800, 800, 40, "0x00000059"))
        paintVizSurface(group)
    else
        m.vizNodes = invalid
        m.vizGroup = invalid
        m.vizPaintKey = ""
    end if
    ' the chips row
    cx = 992
    q = audioQualityChip()
    if q <> "" then cx = cx + drawInfoChip(group, cx, 96, q, false) + 12
    vc = volChip(m.vol)
    if vc <> "" then cx = cx + drawInfoChip(group, cx, 96, vc, true) + 12
    st = sleepChipText()
    m.sleepChipKey = st
    m.faceFactsKey = faceFacts()
    if st <> "" then cx = cx + drawInfoChip(group, cx, 96, st, true) + 12
    ' why it isn't the file's own sound, as far as there's room
    for each sc in volSoundChips(m.vol, m.eqPrefs)
        if cx + uiTextWidth(sc, 11, "bold") + 36 <= 1840 then cx = cx + drawInfoChip(group, cx, 96, sc, true) + 12
    end for
    ' the title block
    paintFaceTitle(group, item.title)
    group.appendChild(uiLabel(mzLine(item), 992, 308, 848, 40, 17, "semibold", fi("0xFFFFFFDB"), "left"))
    meta = ""
    if m.durMs > 0& then meta = vdClock(m.durMs)
    ' a shuffle over everything has no end to count to
    if m.keep = invalid or m.keep.source = invalid then meta = hmJoinParts([meta, rdTrackOf(m.queue, m.qIndex)], " · ")
    if meta <> "" then group.appendChild(uiLabel(meta, 992, 356, 848, 32, 13.5, "regular", fi("0xFFFFFF8C"), "left"))
    paintMiddleInto(group)
    ' the resumed chip, over the queue's foot: a real
    ' focusable (Android's chip takes the focus the same
    ' way, ResumeControls' AudioResumedChip)
    live = (item.itemType = "audiobook" or item.itemType = "podcast_episode") and pbChipLive(item.resumedFromMs, m.posMs)
    m.audioChipShown = live
    m.chipNode = invalid
    if live
        text = pbChipLabel(item.resumedFromMs)
        w = uiTextWidth(text, 13, "semibold") + 86
        focused = (m.zone = "chip")
        chip = uiGroup(992, 692)
        chip.focusable = true
        if focused
            chip.appendChild(uiRound(0, 0, w, 52, 26, fi("0xFFFFFFFF")))
            chip.appendChild(uiIcon("restart_alt", 18, 12, 28, fi("0x14141CFF")))
            chip.appendChild(uiLabel(text, 58, 0, w - 58, 52, 13, "semibold", fi("0x14141CFF"), "left"))
        else
            chip.appendChild(uiRound(0, 0, w, 52, 26, fi("0x0000009E")))
            chip.appendChild(uiRing(0, 0, w, 52, 26, 2, fi("0xFFFFFF2E")))
            chip.appendChild(uiIcon("restart_alt", 18, 12, 28, fi("0xFFFFFFFF")))
            chip.appendChild(uiLabel(text, 58, 0, w - 58, 52, 13, "semibold", fi("0xFFFFFFFF"), "left"))
        end if
        group.appendChild(chip)
        m.chipNode = chip
    end if
    ' focus restore (the gate's rule: a repaint rebuilds the
    ' rows, then focus goes back to the zone's node) — only
    ' while no sheet or modal is up over the face
    if m.panel = "" and not m.sheetUp and m.ask = invalid and m.choice = invalid and not m.stillWatching and m.errorCard = invalid
        if m.zone = "queue" and m.middleShown = "queue"
            focusQueueRow()
        else if m.zone = "chip" and m.chipNode <> invalid
            m.chipNode.setFocus(true)
        else if hadFocus
            m.top.setFocus(true)
        end if
    end if
end sub

' The queue block of the audio face (its own painter in
' the old face; now a section of paintAudioFace, with
' this entry kept for the key handlers' repaints).
sub paintAudioQueue()
    paintAudioFace()
end sub

' The face's middle (TvMusicNowPlaying): the song's
' lyrics when it has any, else what's next. With both,
' two segment pills switch them (Left / Right inside
' either); a track without lyrics says so beside the
' queue's pill.
sub paintMiddleInto(group as object)
    item = m.cur
    m.middleShown = ""
    m.lyricsGroup = invalid
    if item = invalid or item.isVideo then return
    hasLyrics = (m.lyrics <> invalid and m.lyrics.Count() > 0)
    hasQueue = (m.queue.Count() > 1)
    if hasLyrics and (m.middle <> "queue" or not hasQueue)
        m.middleShown = "lyrics"
    else if hasQueue
        m.middleShown = "queue"
    end if
    if hasLyrics
        x = 992
        x = x + drawSegment(group, x, "Lyrics", "lyrics", m.middleShown = "lyrics") + 12
        if hasQueue
            drawSegment(group, x, rdQueueHead(rdNextCounts(m.queue, m.order, m.orderPos)), "queue_music", m.middleShown = "queue")
        end if
    end if
    if m.middleShown = "queue"
        if hasLyrics
            paintAudioQueueRows(group)
        else
            paintAudioQueueInto(group)
            if item.itemType = "track" and m.zone <> "queue" then group.appendChild(uiLabel("No lyrics for this song", 1500, 430, 340, 44, 12, "regular", fi("0xFFFFFF61"), "right"))
        end if
        if m.zone = "queue" and quMusic() then group.appendChild(uiLabel("Press right to change a song", 1440, 430, 400, 44, 12, "regular", fi("0xFFFFFF99"), "right"))
    else if m.middleShown = "lyrics"
        m.queueNodes = []
        lg = uiGroup(0, 0)
        group.appendChild(lg)
        m.lyricsGroup = lg
        paintLyrics()
    else if item.itemType = "track"
        group.appendChild(uiLabel("No lyrics for this song", 992, 430, 848, 44, 12, "regular", fi("0xFFFFFF61"), "left"))
    end if
end sub

' one segment pill: white 0.14 when it's the one showing
function drawSegment(group as object, x as integer, text as string, icon as string, selected as boolean) as integer
    w = uiTextWidth(text, 12, "bold") + 76
    bg = fi("0xFFFFFF0A")
    fg = fi("0xFFFFFF99")
    if selected
        bg = fi("0xFFFFFF24")
        fg = fi("0xFFFFFFFF")
    end if
    group.appendChild(uiRound(x, 430, w, 44, 22, bg))
    group.appendChild(uiIcon(icon, x + 18, 438, 28, fg))
    group.appendChild(uiLabel(text, x + 52, 430, w - 64, 44, 12, "bold", fg, "left"))
    return w
end function

' The lyrics (SyncedLyricsView at the face's scale):
' five lines centred on the sung line, it white and
' larger, the rest dim. In the lyrics zone the picked
' line wears the ring and OK plays from it. Its own
' group, so the tick repaints only this as the song
' moves on.
sub paintLyrics()
    lg = m.lyricsGroup
    if lg = invalid then return
    while lg.getChildCount() > 0
        lg.removeChild(lg.getChild(0))
    end while
    lines = m.lyrics
    if lines = invalid or lines.Count() = 0 then return
    sung = pbLyricIndex(lines, m.posMs)
    m.lyricShown = sung
    picking = (m.zone = "lyrics")
    focusIdx = sung
    if picking then focusIdx = m.lyricSel
    if focusIdx < 0 then focusIdx = 0
    start = pbLyricWindow(lines.Count(), focusIdx, 5)
    shown = 0
    while shown < 5 and start + shown < lines.Count()
        i = start + shown
        l = lines[i]
        y = 486 + shown * 52
        text = l.text
        if text = "" then text = "(" + l.bg + ")"
        if picking and i = m.lyricSel
            lg.appendChild(uiRound(992, y, 848, 48, 24, fi("0xFFFFFF14")))
            lg.appendChild(uiRing(992, y, 848, 48, 24, 3, fi("0xFFFFFFFF")))
        end if
        if i = sung
            lg.appendChild(uiLabel(text, 1004, y, 824, 48, 17, "bold", fi("0xFFFFFFFF"), "center"))
        else
            lg.appendChild(uiLabel(text, 1004, y, 824, 48, 15, "regular", fi("0xFFFFFF59"), "center"))
        end if
        shown = shown + 1
    end while
end sub

' The queue block (AudioNowPlayingSheet's UpNextQueueList,
' the compact TV form): the segment pill ("Up next · N"),
' then rows on a 12 dp radius — white 0.04 at rest, the
' 32 dp art, the title over the subtitle — in a window of
' three that scrolls with the selection (the face gives
' the block a fixed stretch between the meta line and the
' waveform; Android's list scrolls the same way). The
' rows are real focusables; the focus is the tvArtFocus
' ring. (The list's current-item row is the face's hero
' here, so no row carries the PLAYING tag.)
sub paintAudioQueueInto(group as object)
    item = m.cur
    if item = invalid or item.isVideo then return
    m.queueNodes = []
    if m.queue.Count() <= 1 then return
    head = rdQueueHead(rdNextCounts(m.queue, m.order, m.orderPos))
    hw = uiTextWidth(head, 12, "bold") + 40
    group.appendChild(uiRound(992, 430, hw, 44, 22, fi(fi("0xFFFFFF24"))))
    group.appendChild(uiLabel(head, 992, 430, hw, 44, 12, "bold", fi(fi("0xFFFFFFFF")), "center"))
    paintAudioQueueRows(group)
end sub

' the queue's rows (under its pill, or under the
' segments when the song has lyrics too)
sub paintAudioQueueRows(group as object)
    m.queueNodes = []
    upcoming = m.order.Count() - 1 - m.orderPos
    if upcoming <= 0
        group.appendChild(uiLabel("Queue is empty", 992, 502, 848, 36, 14, "regular", fi("0xFFFFFF99"), "center"))
        return
    end if
    start = 0
    if m.queueIdx > upcoming - 1 then m.queueIdx = upcoming - 1
    if m.zone = "queue"
        start = m.queueIdx - 2
        if start < 0 then start = 0
        if m.queueIdx < start then start = m.queueIdx
    end if
    shown = 0
    similarAt = rdSimilarAt(m.queue, m.order, m.orderPos)
    while shown < 3 and start + shown < upcoming
        qi = m.order[m.orderPos + 1 + start + shown]
        p = m.queue[qi]
        rowY = 486 + shown * 84
        rowG = uiGroup(992, rowY)
        rowG.focusable = true
        rowG.appendChild(uiRound(0, 0, 848, 80, 24, fi("0xFFFFFF0A")))
        ring = uiRing(0, 0, 848, 80, 24, 5, fi("0xFFFFFFFF"))
        ring.visible = false
        rowG.appendChild(ring)
        art = uiArt(p.artwork, 20, 8, 64, 64, 12, m.theme.card)
        rowG.appendChild(art.group)
        textW = 664
        ' Right opens what can be done with the song
        dots = uiIcon("more_horiz", 848 - 60, 20, 40, fi("0xFFFFFFCC"))
        dots.visible = false
        rowG.appendChild(dots)
        if start + shown = similarAt
            ' where the picked ones end
            tagW = uiTextWidth("More like this", 11, "bold") + 32
            rowG.appendChild(uiRound(848 - 76 - tagW, 22, tagW, 36, 18, fi("0xFFFFFF1F")))
            rowG.appendChild(uiLabel("More like this", 848 - 76 - tagW, 22, tagW, 36, 11, "bold", fi("0xFFFFFFDB"), "center"))
            textW = 664 - tagW - 12
        end if
        rowG.appendChild(uiLabel(p.title, 104, 10, textW, 32, 13, "medium", fi("0xFFFFFFFF"), "left"))
        way = djWay(p, m.dj.modes)
        lineX = 104
        words = mzLine(p)
        if way <> ""
            rowG.appendChild(uiIcon("headphones", 104, 44, 24, fi("0xFFFFFFCC")))
            lineX = 136
            words = hmJoinParts([way, words], " · ")
        end if
        rowG.appendChild(uiLabel(words, lineX, 42, textW - lineX + 104, 28, 11, "regular", fi("0xFFFFFF99"), "left"))
        group.appendChild(rowG)
        m.queueNodes.Push({ node: rowG, ring: ring, dots: dots, pos: start + shown })
        shown = shown + 1
    end while
    styleQueueNodes()
end sub

' the queue rows' focus style: the white ring on the
' selected row while the queue zone holds the focus
sub styleQueueNodes()
    for each e in m.queueNodes
        e.ring.visible = (m.zone = "queue" and e.pos = m.queueIdx)
        e.dots.visible = e.ring.visible and quMusic()
    end for
end sub

sub focusQueueRow()
    for each e in m.queueNodes
        if e.pos = m.queueIdx
            e.node.setFocus(true)
            exit for
        end if
    end for
end sub

' focus landing on the face's own nodes (a repaint's
' restore, the chip's own arrival): sync the zone model
' to it, the way the sheets sync their indices
sub onAudioFaceFocus()
    fc = m.audioBase.focusedChild
    if fc = invalid then return
    if m.chipNode <> invalid and fc.isSameNode(m.chipNode)
        if m.zone <> "chip"
            m.zone = "chip"
            paintAudioFace()
        end if
        return
    end if
    for each e in m.queueNodes
        if fc.isSameNode(e.node)
            if m.zone <> "queue" or m.queueIdx <> e.pos
                m.zone = "queue"
                m.queueIdx = e.pos
                styleQueueNodes()
            end if
            return
        end if
    end for
end sub

' The Sonic waveform scrubber: the song's real levels
' (pbWaveFromLevels; even placeholder bars until they
' land), the played stretch white, the rest
' white 0.35; while a scrub preview runs, the stretch
' up to the target tints AccentLight.
sub paintAudioSeek()
    skinSay()
    group = m.audioSeekGroup
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    item = m.cur
    if item = invalid or item.isVideo then return
    dur = m.durMs
    shownMs = m.posMs
    if m.preview <> invalid then shownMs = m.preview.targetMs
    frac = 0.0
    if dur > 0& then frac = pbFrac(m.posMs, dur)
    if frac < 0.0 then frac = 0.0
    if frac > 1.0 then frac = 1.0
    targetFrac = frac
    if m.preview <> invalid and dur > 0& then targetFrac = pbFrac(m.preview.targetMs, dur)
    bars = m.waveBars
    if bars = invalid then bars = pbWavePlaceholder(76)
    maxH = 56
    if m.zone = "seek" then maxH = 64
    midY = 780
    kind = "wave"
    if m.skinLook <> invalid then kind = m.skinLook.skin.seek
    rest = fi("0xFFFFFF59")
    played = fi("0xFFFFFFFF")
    if m.skinLook <> invalid then played = faAccent()
    ahead = thAlpha(faBright(), "B3")
    for i = 0 to bars.Count() - 1
        f = i / bars.Count()
        col = rest
        if m.preview <> invalid
            if f <= targetFrac then col = ahead
        else if f <= frac
            col = played
        end if
        one = skSeekBar(kind, i, bars[i], maxH)
        x = 992 + i * 11 + (6 - one.w) \ 2
        if kind = "dots"
            group.appendChild(uiRound(x, midY - 8, 16, 16, 8, col))
            group.getChild(group.getChildCount() - 1).scale = [one.w / 16.0, one.h / 16.0]
            group.getChild(group.getChildCount() - 1).scaleRotateCenter = [8, 8]
        else
            group.appendChild(uiRect(x, midY - one.h \ 2, one.w, one.h, col))
        end if
    end for
    ' a line is thin: where the song is needs a knob
    if kind = "line" and m.preview = invalid then group.appendChild(uiRound(992 + int(frac * bars.Count() * 11) - 10, midY - 10, 20, 20, 10, played))
    group.appendChild(uiLabel(vdClock(shownMs), 992, 824, 220, 30, 12.5, "semibold", fi("0xFFFFFFFF"), "left"))
    group.appendChild(uiLabel(pbRemainingText(dur - shownMs), 1490, 824, 350, 30, 12.5, "regular", fi("0xFFFFFF8C"), "right"))
end sub

' The sleep timer's repaint entry (the chips carry it).
sub paintAudioMeta()
    paintAudioFace()
end sub

' The audio Resumed-at chip: live for the first seconds
' after the point; it is itself a button (the "chip"
' zone starts the item over).
sub paintAudioChip()
    item = m.cur
    if item = invalid or item.isVideo then return
    live = (item.itemType = "audiobook" or item.itemType = "podcast_episode") and pbChipLive(item.resumedFromMs, m.posMs)
    if live <> m.audioChipShown then paintAudioFace()
end sub

' ------------------------------------------------------------ the skins
'
' what now playing looks like: SkinStage draws what's
' behind the page and what stands in the cover's place,
' the words and buttons here take their colours from
' m.skinLook (skLook).

' one of the face's own colours in the skin. a video's
' buttons stay as they are
function fi(color as string) as string
    if m.skinLook = invalid then return color
    if m.cur <> invalid and m.cur.isVideo then return color
    return skInk(m.skinLook, color)
end function

function faAccent() as string
    if m.skinLook = invalid or (m.cur <> invalid and m.cur.isVideo) then return m.theme.accent
    return skHex(m.skinLook.accent)
end function

function faBright() as string
    if m.skinLook = invalid or (m.cur <> invalid and m.cur.isVideo) then return m.theme.accent_light
    return skHex(m.skinLook.bright)
end function

' the title, in the skin's own letters
sub paintFaceTitle(group as object, title as string)
    label = uiParagraph(title, 992, 160, 848, 30, 34, 2, "extrabold", fi("0xFFFFFFFF"))
    if m.skinLook <> invalid
        file = skFontFile(m.skinLook.skin.font, title)
        if file <> ""
            f = CreateObject("roSGNode", "Font")
            f.uri = file
            f.size = 60
            label.font = f
            label.lineSpacing = 0
        end if
    end if
    group.appendChild(label)
end sub

' what plays and where it is, for the stage. only what's
' new goes over: every field set there is work
sub skinSay()
    st = m.skinStage
    if st = invalid then return
    item = m.cur
    on = item <> invalid and not m.parked
    if on then on = not item.isVideo
    if on
        sec = int(m.durMs / 1000)
        key = item.itemId + "|" + item.artwork + "|" + item.title + "|" + iplIntStr(sec)
        if m.vizLevels <> invalid then key = key + "|levels"
        if key <> m.skinSong
            m.skinSong = key
            artist = item.subtitle
            cut = instr(1, artist, " · ")
            if cut > 0 then artist = left(artist, cut - 1)
            st.song = { title: item.title, artist: artist, art: item.artwork, sec: sec, levels: m.vizLevels }
        end if
        at = m.posMs
        if m.preview <> invalid then at = m.preview.targetMs
        st.spot = at
        if st.playing <> m.playing then st.playing = m.playing
    end if
    if st.bare <> m.showViz then st.bare = m.showViz
    if st.running <> on then st.running = on
end sub

sub skinUse(skin as object)
    if m.skinStage = invalid or skin = invalid then return
    if m.skinUp <> invalid and FormatJson(m.skinUp) = FormatJson(skin) then return
    m.skinUp = skin
    m.skinStage.skin = skin
end sub

' the song's colours are in, or another skin is up
sub onSkinLook()
    m.skinLook = m.skinStage.look
    if m.cur = invalid or m.cur.isVideo then return
    paintAudioFace()
    paintTransport()
    paintAudioSeek()
end sub

function skinColors() as object
    if m.skinLook = invalid then return skOurs()
    return m.skinLook.cover
end function

function skinOurs() as object
    if m.skinShelf = invalid then m.skinShelf = skShelf(ParseJson(ReadAsciiFile("pkg:/images/skins/shelf.json")))
    return m.skinShelf
end function

' the one picked on this roku. one somebody shared is kept
' whole: it may be gone from the server tomorrow
function skinPicked(prefs as object) as object
    if prefs.look_file <> ""
        own = skTake(ParseJson(prefs.look_file))
        if own <> invalid and own.id = prefs.look then return own
    end if
    found = skFind(skinOurs(), prefs.look)
    if found = invalid then found = skinOurs()[0]
    return found
end function

' ours, then what people here share
function skinList() as object
    out = []
    for each s in skinOurs()
        out.Push({ skin: s, from: invalid })
    end for
    for each s in m.skinShared
        out.Push(s)
    end for
    return out
end function

sub skinPick(skin as object)
    file = ""
    if skFind(skinOurs(), skin.id) = invalid then file = FormatJson(skin)
    changePrefs({ look: skin.id, look_file: file })
end sub

sub openLooks()
    openPanel("looks")
    mine = skinPicked(m.eqPrefs).id
    for i = 0 to m.panelRowsData.Count() - 1
        if m.panelRowsData[i].skin.id = mine then m.panelIdx = i
    end for
    paintPanel()
    fireApi("looks", "get", "/api/player/skins", "", m.attempt)
end sub

sub onSharedLooks(data as dynamic)
    if rkType(data) <> "roAssociativeArray" or rkType(data.skins) <> "roArray" then return
    m.skinShared = []
    for each one in data.skins
        if rkType(one) = "roAssociativeArray"
            skin = skTake(one.skin)
            if skin <> invalid and skFind(skinOurs(), skin.id) = invalid
                who = "you"
                if one.yours <> true and rkType(one.profile) = "roAssociativeArray" and one.profile.name <> invalid then who = one.profile.name
                m.skinShared.Push({ skin: skin, from: who })
            end if
        end if
    end for
    if m.panel <> "looks" then return
    buildPanelRows()
    paintPanel()
end sub

' ------------------------------------------------------------ up next + chip + skip

function upNextState() as object
    item = m.cur
    if item = invalid or not item.isVideo then return { show: false, secondsLeft: -1, nxt: invalid }
    nxt = nextVideoItem()
    card = pbUpNextCard(m.posMs, m.durMs, m.ended, nxt <> invalid, m.settings.autoplay_next, item.isLiveGuide)
    return { show: card.show, secondsLeft: card.secondsLeft, nxt: nxt }
end function

' The Up Next card (UpNextCard's TV card): 880 wide,
' docked 56 dp off the right edge, black 0.78, radius 24,
' a white 0.22 ring (a 2 dp white ring when it holds the
' popup focus), 20 px padding, the 300 px 16:9 thumbnail,
' the AccentLight eyebrow over the title over the
' subtitle, and the Play-now pill under the text. Its
' bottom sits 72 dp off the picture's foot (230 dp with
' the HUD up — UpNextPlacement; the rated kinds' higher
' lane belongs to the rate-at-end strip, which the port
' doesn't carry). DIVERGENCE (marked): Android tracks
' the eyebrow with 1 sp letter spacing; the port's fonts
' have no tracking, so the eyebrow paints plain. The card
' keeps the popup chain's focus model like its siblings
' (the skip button, the chip). OK on it plays now
' (pressUpNext).
sub paintUpNextCard()
    st = upNextState()
    ' change gate (the buffering card's bufKey pattern):
    ' the card's inputs are its show state, the next
    ' item, the countdown second, the deck's lift and
    ' its popup focus — a rebuild on any other tick
    ' would refetch the thumbnail Poster for nothing
    key = "off"
    if st.show and st.nxt <> invalid
        hudBit = "0"
        if m.hud then hudBit = "1"
        focBit = "0"
        if m.popup = "upnext" then focBit = "1"
        key = st.nxt.itemType + ":" + st.nxt.itemId + "|" + st.nxt.title + "|" + st.nxt.artwork + "|" + iplIntStr(st.secondsLeft) + "|" + hudBit + "|" + focBit
    end if
    if key = m.upNextKey then return
    prevKey = m.upNextKey
    m.upNextKey = key
    group = m.upNextGroup
    if not st.show or st.nxt = invalid
        ' the card's exit (UpNextCard.kt:162-166): slide
        ' out + fade; the group hides when the flight
        ' lands (anHandleDone "upnextout")
        if group.visible and group.getChildCount() > 0
            inner = group.getChild(0)
            cur = inner.translation
            ' the target is measured from the card's
            ' RESTING x (928, where the entrance lands),
            ' not its current x: dismissed mid-entrance,
            ' cur is only partway in, and cur + 293 would
            ' stop short of the spec offset
            anAdd({ node: inner, field: "translation", from: cur, to: [928 + 293, cur[1]], dur: 300.0, delay: 0.0, ease: "fosi", tag: "upnextout", mode: "tween" })
            anFade(inner, 0.0, 300.0, "upnextout")
        else
            group.visible = false
        end if
        if m.popup = "upnext" then m.popup = ""
        return
    end if
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    nxt = st.nxt
    focused = (m.popup = "upnext")
    cardY = 712
    if m.hud then cardY = 396
    inner = uiGroup(928, cardY)
    inner.appendChild(uiRound(0, 0, 880, 224, 24, "0x000000C7"))
    if focused
        inner.appendChild(uiRing(0, 0, 880, 224, 24, 4, "0xFFFFFFFF"))
    else
        inner.appendChild(uiRing(0, 0, 880, 224, 24, 2, "0xFFFFFF38"))
    end if
    art = uiArt(nxt.artwork, 20, 20, 300, 169, 16, m.theme.card)
    inner.appendChild(art.group)
    head = "UP NEXT"
    if st.secondsLeft >= 0 then head = "UP NEXT IN " + iplIntStr(st.secondsLeft)
    inner.appendChild(uiLabel(head, 344, 24, 516, 26, 12, "bold", m.theme.accent_light, "left"))
    inner.appendChild(uiParagraph(nxt.title, 344, 54, 516, 17, 20, 2, "bold", "0xFFFFFFFF"))
    inner.appendChild(uiLabel(nxt.subtitle, 344, 126, 516, 30, 13, "regular", "0xFFFFFFB3", "left"))
    ' the Play-now pill, under the text: white 0.14 at
    ' rest, a white fill with dark content while the card
    ' holds the popup focus
    pw = uiTextWidth("Play now", 13, "bold") + 84
    pillFg = "0xFFFFFFFF"
    if focused
        inner.appendChild(uiRound(344, 158, pw, 52, 26, "0xFFFFFFFF"))
        pillFg = "0x000000FF"
    else
        inner.appendChild(uiRound(344, 158, pw, 52, 26, "0xFFFFFF24"))
    end if
    inner.appendChild(uiIcon("play_arrow", 364, 166, 36, pillFg))
    inner.appendChild(uiLabel("Play now", 408, 158, pw - 64, 52, 13, "bold", pillFg, "left"))
    group.appendChild(inner)
    m.upNextGroup.visible = true
    if prevKey = "off" or prevKey = ""
        ' the card's entrance (UpNextCard.kt:162-166):
        ' slide in from a third of the card's width with
        ' a fade. DIVERGENCE: Android's default slide is
        ' a spring; the port's closest equivalent is a
        ' 300 ms FastOutSlowIn tween.
        inner.translation = [928 + 293, cardY]
        inner.opacity = 0.0
        anSlideX(inner, 928, 300.0)
        anFade(inner, 1.0, 300.0)
    end if
end sub

' The video Resumed-at chip: a pill at the bottom left,
' lifted over the deck while the HUD is up; focused
' through the popup chain it turns white.
sub paintChip()
    item = m.cur
    if item = invalid or not item.isVideo
        m.chipShown = false
        m.chipKey = ""
        return
    end if
    show = pbChipLive(item.resumedFromMs, m.posMs)
    ' change gate (the bufKey pattern): the chip's
    ' inputs are its liveness, the point it names, the
    ' deck's lift and its popup focus — the position
    ' moving alone never repaints it
    showBit = "0"
    if show then showBit = "1"
    hudBit = "0"
    if m.hud then hudBit = "1"
    focBit = "0"
    if m.popup = "chip" then focBit = "1"
    key = item.itemType + ":" + item.itemId + "|" + iplIntStr(int(item.resumedFromMs \ 1000&)) + "|" + showBit + "|" + hudBit + "|" + focBit
    if key = m.chipKey then return
    m.chipKey = key
    group = m.chipGroup
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    m.chipShown = show
    if not show
        if m.popup = "chip" then m.popup = ""
        return
    end if
    text = pbChipLabel(item.resumedFromMs)
    w = uiTextWidth(text, 13, "semibold") + 86
    y = 968
    if m.hud then y = 596
    focused = (m.popup = "chip")
    if focused
        group.appendChild(uiRound(80, y, w, 52, 26, "0xFFFFFFFF"))
        group.appendChild(uiIcon("restart_alt", 98, y + 12, 28, "0x14141CFF"))
        group.appendChild(uiLabel(text, 138, y, w - 58, 52, 13, "semibold", "0x14141CFF", "left"))
    else
        group.appendChild(uiRound(80, y, w, 52, 26, "0x0000009E"))
        group.appendChild(uiRing(80, y, w, 52, 26, 2, "0xFFFFFF2E"))
        group.appendChild(uiIcon("restart_alt", 98, y + 12, 28, "0xFFFFFFFF"))
        group.appendChild(uiLabel(text, 138, y, w - 58, 52, 13, "semibold", "0xFFFFFFFF", "left"))
    end if
end sub

' The span the skip button would offer right now
' (VideoSkips.at over the fetched markers, the session's
' declined set honoured), or invalid.
function currentSkipOffer() as dynamic
    item = m.cur
    if item = invalid or not item.isVideo then return invalid
    if item.isLiveGuide or item.itemType = "trailer" or item.itemType = "game_watch" then return invalid
    if m.markers.Count() = 0 then return invalid
    sk = pbSkipAt(m.markers, m.posMs, m.durMs)
    if sk = invalid then return invalid
    if m.skipDeclined.DoesExist(sk.key) then return invalid
    return sk
end function

function skipModeOf(sk as object) as string
    return pbSkipMode(sk.kind, m.skipModes.intro, m.skipModes.credits, m.skipModes.recap)
end function

' The skip / undo button, bottom right over the picture
' (lifted over the deck while the HUD is up): black 0.62
' with a white 0.55 ring at rest, a white fill when it
' holds the popup focus; an armed auto-skip sweeps
' white 0.22 across it over its 3 s.
sub paintSkip()
    ' change gate (the bufKey pattern): what's painted
    ' is decided by the undo / offer state, the popup
    ' focus, the deck's lift and the auto-skip sweep —
    ' the sweep quantized to twentieths, so its fill
    ' still animates without a rebuild on every tick
    key = "x"
    gateItem = m.cur
    if gateItem <> invalid and gateItem.isVideo
        hudBit = "0"
        if m.hud then hudBit = "1"
        if m.undoSkip <> invalid
            focBit = "0"
            if m.popup = "undo" then focBit = "1"
            key = "undo|" + m.undoSkip.skip.key + "|" + focBit + "|" + hudBit
        else
            gsk = currentSkipOffer()
            if gsk = invalid or skipModeOf(gsk) = "never"
                key = "none"
            else
                focBit = "0"
                if m.popup = "skip" then focBit = "1"
                sweepBucket = -1
                if m.autoSkip <> invalid and m.autoSkip.key = gsk.key
                    sweepBucket = int((1.0 - (m.autoSkip.atMs - psNowMs()) / 3000.0) * 20.0)
                    if sweepBucket < 0 then sweepBucket = 0
                    if sweepBucket > 20 then sweepBucket = 20
                end if
                key = "skip|" + gsk.key + "|" + focBit + "|" + hudBit + "|" + iplIntStr(sweepBucket)
            end if
        end if
    end if
    if key = m.skipKey then return
    m.skipKey = key
    group = m.skipGroup
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    item = m.cur
    if item = invalid or not item.isVideo then return
    if m.undoSkip <> invalid
        drawSkipButton(group, pbSkipUndoLabel(m.undoSkip.skip.kind), m.popup = "undo", 0.0)
        return
    end if
    sk = currentSkipOffer()
    if sk = invalid
        if m.popup = "skip" then m.popup = ""
        return
    end if
    if skipModeOf(sk) = "never"
        if m.popup = "skip" then m.popup = ""
        return
    end if
    sweep = 0.0
    if m.autoSkip <> invalid and m.autoSkip.key = sk.key
        sweep = 1.0 - (m.autoSkip.atMs - psNowMs()) / 3000.0
        if sweep < 0.0 then sweep = 0.0
        if sweep > 1.0 then sweep = 1.0
    end if
    drawSkipButton(group, sk.label, m.popup = "skip", sweep)
end sub

sub drawSkipButton(group as object, label as string, focused as boolean, sweep as float)
    w = uiTextWidth(label, 17, "bold") + 110
    h = 84
    x = 1808 - w
    y = 932
    if m.hud then y = 556
    fg = "0xFFFFFFFF"
    if focused
        group.appendChild(uiRound(x, y, w, h, 20, "0xFFFFFFFF"))
        fg = "0x000000FF"
    else
        group.appendChild(uiRound(x, y, w, h, 20, "0x0000009E"))
    end if
    if sweep > 0.0
        sw = int((w - 8) * sweep)
        if sw > 4 then group.appendChild(uiRound(x + 4, y + 4, sw, h - 8, 16, "0xFFFFFF38"))
    end if
    if not focused then group.appendChild(uiRing(x, y, w, h, 20, 2, "0xFFFFFF8C"))
    group.appendChild(uiLabel(label, x + 24, y, w - 100, h, 17, "bold", fg, "left"))
    group.appendChild(uiIcon("skip_next", x + w - 58, y + 25, 34, fg))
end sub

' A skip fires (the button, or an auto-skip's sweep
' ending): the span is spent for the session; an
' auto-skip leaves its undo behind for 5 s, a manual
' press does not.
sub doSkip(sk as object, auto as boolean)
    m.skippedSpans[sk.key] = true
    m.autoSkip = invalid
    if m.popup = "skip" then m.popup = ""
    seekToMs(sk.toMs)
    if auto then m.undoSkip = { skip: sk, untilMs: psNowMs() + 5000& }
    paintSkip()
end sub

' The undo: back to the span's start, and the span is
' declined for the session.
sub pressUndo()
    u = m.undoSkip
    if u = invalid then return
    m.skipDeclined[u.skip.key] = true
    m.undoSkip = invalid
    if m.popup = "undo" then m.popup = ""
    seekToMs(u.skip.fromMs)
    paintSkip()
end sub

' The tick's skip bookkeeping: arm an auto-skip when an
' auto span is entered, fire it when its 3 s sweep
' ends, expire undos. The first-video exemption is
' Android's own (VideoSkipButton.kt:83): it covers the
' INTRO kind only, while the run's started count is
' still <= 1 — recap and credits auto-skip from the
' first video when their setting says auto.
sub updateSkipState(now as longinteger)
    sk = currentSkipOffer()
    if sk <> invalid
        if skipModeOf(sk) = "auto" and not m.skippedSpans.DoesExist(sk.key) and not (sk.kind = "intro" and m.videosStarted <= 1)
            if m.autoSkip = invalid or m.autoSkip.key <> sk.key
                m.autoSkip = { key: sk.key, atMs: now + 3000& }
            else if now >= m.autoSkip.atMs
                doSkip(sk, true)
                return
            end if
        else
            m.autoSkip = invalid
        end if
    else
        m.autoSkip = invalid
    end if
    if m.undoSkip <> invalid and now >= m.undoSkip.untilMs
        m.undoSkip = invalid
        if m.popup = "undo" then m.popup = ""
    end if
    paintSkip()
end sub

' The over-picture popups Up can reach, in the overlay's
' order: the skip (or its undo), the Up Next card, the
' resume chip. (The rate stars that follow them on
' Android are out of this build's scope.)
function popupChain() as object
    out = []
    item = m.cur
    if item = invalid or not item.isVideo then return out
    if m.undoSkip <> invalid
        out.Push("undo")
    else
        sk = currentSkipOffer()
        if sk <> invalid and skipModeOf(sk) <> "never" then out.Push("skip")
    end if
    st = upNextState()
    if st.show then out.Push("upnext")
    if pbChipLive(item.resumedFromMs, m.posMs) then out.Push("chip")
    return out
end function

sub activatePopup()
    p = m.popup
    if p = "skip"
        sk = currentSkipOffer()
        if sk <> invalid then doSkip(sk, false)
    else if p = "undo"
        pressUndo()
    else if p = "upnext"
        m.popup = ""
        pressUpNext()
    else if p = "chip"
        m.popup = ""
        startOverCurrent()
    end if
    paintSkip()
    paintUpNextCard()
    paintChip()
end sub

' The Up Next card's press: the end-of-item path — the
' still-watching rule judges first, then the advance
' with autoplay semantics.
sub pressUpNext()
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

' ------------------------------------------------------------ buffering + error cards

' The buffering card: centred, black 0.78, radius 36,
' the spinner and the staged headline (LoadingMessages:
' the words change at 3 s, 8 s and 18 s). Shown while a
' load is in flight or the node buffers; repainted only
' when its words change.
sub paintBuffering()
    if m.parked
        ' the spinner never shows over a browse page; the
        ' first unparked tick repaints it from live state
        if m.bufferGroup.visible then m.bufferGroup.visible = false
        return
    end if
    active = false
    item = m.cur
    if item <> invalid and m.errorCard = invalid and m.ask = invalid and m.choice = invalid and not m.stillWatching and m.panel = ""
        if m.loading then active = true
        if m.video.state = "buffering" then active = true
    end if
    if not active
        m.bufferingSinceMs = 0&
        m.bufKey = ""
        if m.bufferGroup.visible then m.bufferGroup.visible = false
        return
    end if
    if m.bufferingSinceMs = 0& then m.bufferingSinceMs = psNowMs()
    elapsed = psNowMs() - m.bufferingSinceMs
    transcoding = (onConversion() and not (m.vol.only and m.tcBurn < 0)) or m.playKind = "hls" or m.hlsPending <> invalid
    secs = int(elapsed \ 1000&)
    headline = "Loading stream…"
    if item.itemType = "game_watch" and m.gameRetries > 0 then headline = "Reconnecting to game…"
    if transcoding then headline = "Starting transcode…"
    subText = ""
    if transcoding and elapsed >= 8000&
        ' a conversion that is slow to start is the server
        ' converting, not a drive spinning up: saying so sent
        ' people looking at their disks
        headline = "Still preparing the converted stream…"
        subText = "The server is converting this file (" + iplIntStr(secs) + "s)"
    else if elapsed >= 18000&
        headline = "Still waking storage drive…"
        subText = "Sleeping drives can take up to 30 seconds to spin up (" + iplIntStr(secs) + "s)"
    else if elapsed >= 8000&
        headline = "Waking storage drive…"
        subText = "Sleeping drives can take up to 30 seconds to spin up (" + iplIntStr(secs) + "s)"
    else if elapsed >= 3000&
        if transcoding
            headline = "Preparing transcoded stream…"
        else
            headline = "Locating media file on server…"
        end if
        subText = "Hang tight (" + iplIntStr(secs) + "s)"
    end if
    key = headline + "|" + subText
    if m.bufferGroup.visible and m.bufKey = key then return
    m.bufKey = key
    group = m.bufferGroup
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    ' the overlay's buffering card: a centred column —
    ' spinner over headline over subtext — on black 0.78,
    ' radius 36, a white 0.14 ring, 24 dp / 18 dp padding,
    ' the card hugging its words (measured, uiTextWidth)
    hw = uiTextWidth(headline, 14.5, "semibold")
    sw = 0
    if subText <> "" then sw = uiTextWidth(subText, 12, "regular")
    contentW = hw
    if sw > contentW then contentW = sw
    cardW = contentW + 96
    cardH = 224
    if subText <> "" then cardH = 272
    cardX = 960 - cardW \ 2
    cardY = 540 - cardH \ 2
    group.appendChild(uiRound(cardX, cardY, cardW, cardH, 36, "0x000000C7"))
    group.appendChild(uiRing(cardX, cardY, cardW, cardH, 36, 2, "0xFFFFFF24"))
    if m.bufSpinner = invalid
        sp = CreateObject("roSGNode", "BusySpinner")
        sp.poster.uri = "pkg:/images/spinner.png"
        m.bufSpinner = sp
    end if
    ' the spinner poster is 96 px at natural size (Android's
    ' indicator is 34 dp; the port's asset runs larger —
    ' the card's rhythm is built around the asset)
    m.bufSpinner.translation = [912, cardY + 36]
    group.appendChild(m.bufSpinner)
    group.appendChild(uiLabel(headline, cardX, cardY + 152, cardW, 36, 14.5, "semibold", "0xFFFFFFFF", "center"))
    if subText <> "" then group.appendChild(uiLabel(subText, cardX, cardY + 208, cardW, 28, 12, "regular", m.theme.text_soft, "center"))
    m.bufferGroup.visible = true
end sub

' The error card's pills: Retry always; Transcode only
' when direct-playing something the answer can convert
' — offered exactly when its activation can perform:
' a fallback not yet spent, or a converter address.
function errorPills() as object
    out = [{ id: "retry", label: "Retry", icon: "play_arrow" }]
    if not onConversion() and m.playKind <> "hls" and ((m.fallbackUrl <> "" and not m.fallbackUsed) or m.transcodeUrl <> "")
        out.Push({ id: "transcode", label: "Transcode", icon: "speed" })
    end if
    out.Push({ id: "close", label: "Close", icon: "close" })
    return out
end function

sub showErrorCard(msg as string)
    m.errorCard = { msg: msg, idx: 0 }
    m.loading = false
    if m.parked
        ' an error under browsing can't render here: the
        ' session asks the shell for the full player, and
        ' unparkPlayer re-shows the card from m.errorCard
        paintErrorCard()
        m.errGroup.visible = false
        m.top.miniAction = "expand"
        return
    end if
    paintErrorCard()
    paintBuffering()
    ' dialog entrance (the shell overlay spec): fade in
    ' over 240 ms, swell from 0.97 over 260 ms around
    ' the frame centre, where the card is centred
    m.errGroup.scaleRotateCenter = [960, 540]
    m.errGroup.opacity = 0.0
    m.errGroup.scale = [0.97, 0.97]
    anFade(m.errGroup, 1.0, 240.0)
    anAdd({ node: m.errGroup, field: "scale", from: [0.97, 0.97], to: [1.0, 1.0], dur: 260.0, delay: 0.0, ease: "fosi", tag: "", mode: "tween" })
end sub

' The overlay's error card: a centred column on black
' 0.86, radius 32, a white 0.16 ring, 20 dp padding —
' "Playback error" over the message over the CinemaPill
' row (Retry / Transcode / Close, with their icons). The
' pills are real focusables; the card's height follows
' the message's measured wrap.
sub paintErrorCard()
    group = m.errGroup
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    m.errNodes = []
    ec = m.errorCard
    if ec = invalid
        m.errGroup.visible = false
        return
    end if
    tw = uiTextWidth(ec.msg, 13, "regular")
    lines = (tw + 699) \ 700
    if lines < 1 then lines = 1
    if lines > 3 then lines = 3
    cardX = 570
    cardH = 216 + lines * 34
    cardY = (1080 - cardH) \ 2
    group.appendChild(uiRound(cardX, cardY, 780, cardH, 32, "0x000000DB"))
    group.appendChild(uiRing(cardX, cardY, 780, cardH, 32, 2, "0xFFFFFF29"))
    group.appendChild(uiLabel("Playback error", cardX + 40, cardY + 40, 700, 36, 16, "bold", "0xFFFFFFFF", "center"))
    msg = CreateObject("roSGNode", "Label")
    msg.font = uiFont(13, "regular")
    msg.text = ec.msg
    msg.translation = [cardX + 40, cardY + 96]
    msg.width = 700
    msg.height = lines * 34
    msg.wrap = true
    msg.maxLines = 3
    msg.horizAlign = "center"
    msg.vertAlign = "top"
    msg.color = m.theme.text_soft
    group.appendChild(msg)
    pills = errorPills()
    totalW = 0
    for each p in pills
        if totalW > 0 then totalW = totalW + 20
        totalW = totalW + btnWidth({ id: p.id, kind: "pill", icon: p.icon, label: p.label })
    end for
    x = 960 - totalW \ 2
    pillY = cardY + cardH - 100
    for i = 0 to pills.Count() - 1
        w = btnWidth({ id: pills[i].id, kind: "pill", icon: pills[i].icon, label: pills[i].label })
        pg = uiGroup(x, pillY)
        pg.focusable = true
        group.appendChild(pg)
        m.errNodes.Push({ node: pg, pill: pills[i], idx: i })
        x = x + w + 20
    end for
    m.errGroup.visible = true
    styleErrorPills()
    ' parked: showErrorCard hides the group again and asks
    ' the shell for the full player — no focus steal here
    if not m.parked
        dropSheet()
        focusErrorPill(ec.idx)
    end if
end sub

' the error pills' paint: each pill group repainted with
' its focus state (drawPill is the CinemaPill)
sub styleErrorPills()
    ec = m.errorCard
    if ec = invalid then return
    ' the card is the app's own, whatever the skin
    kept = m.skinLook
    m.skinLook = invalid
    for each e in m.errNodes
        while e.node.getChildCount() > 0
            e.node.removeChild(e.node.getChild(0))
        end while
        drawPill(e.node, { id: e.pill.id, kind: "pill", icon: e.pill.icon, label: e.pill.label }, 0, 30, e.idx = ec.idx)
    end for
    m.skinLook = kept
end sub

sub focusErrorPill(idx as integer)
    for each e in m.errNodes
        if e.idx = idx
            e.node.setFocus(true)
            exit for
        end if
    end for
end sub

sub onErrFocus()
    fc = m.errGroup.focusedChild
    if fc = invalid then return
    ec = m.errorCard
    if ec = invalid then return
    for each e in m.errNodes
        if fc.isSameNode(e.node)
            if ec.idx <> e.idx
                ec.idx = e.idx
                styleErrorPills()
            end if
            return
        end if
    end for
end sub

sub activateErrorPill()
    ec = m.errorCard
    if ec = invalid then return
    pills = errorPills()
    if ec.idx < 0 or ec.idx >= pills.Count() then return
    id = pills[ec.idx].id
    m.errorCard = invalid
    m.errGroup.visible = false
    m.top.setFocus(true)
    if id = "retry"
        item = m.cur
        if item <> invalid
            if item.itemType = "game_watch"
                m.gameRetries = 0
                m.gameRetryAt = 0&
                m.bufferingSinceMs = 0&
                setContent(item, item.streamUrl)
                return
            end if
            m.retried = false
            m.pendingStart = { item: item, seq: m.attempt, resumeAtMs: m.posMs }
            showLoading(true)
            fireApi("playable", "get", playableRefetchPath(item), "", m.attempt)
        end if
    else if id = "transcode"
        if m.fallbackUrl <> "" and not m.fallbackUsed
            switchToFallback()
        else if m.transcodeUrl <> ""
            showLoading(true)
            loadPlayableUrl(m.cur, m.transcodeUrl, m.posMs)
            keepPausedIfPaused()
        end if
    else
        closePlayer()
    end if
end sub

' A sheet's card background, painted when the sheet
' shows (its colour is the canvas's card).
sub paintSheetCard(group as object, w as integer, h as integer, radius as integer)
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    group.appendChild(uiRound(0, 0, w, h, radius, m.theme.card))
    group.appendChild(uiRing(0, 0, w, h, radius, 2, "0xFFFFFF1F"))
end sub

' The ask's two ContextMenuRows: radius 24, an icon and
' a 14.5 sp medium label; the Resume row rests in
' AccentLight (its Android tint), Start over in white
' 0.9; the focused row is a white fill with dark content
' (tvFocusFill).
sub paintAskButtons()
    group = m.askButtons
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    m.askNodes = []
    ask = m.ask
    if ask = invalid then return
    defs = [
        { icon: "play_arrow", label: vdResumeLabel(ask.atMs) },
        { icon: "replay", label: "Start over" }
    ]
    for i = 0 to defs.Count() - 1
        rg = uiGroup(1172, 170 + i * 98)
        rg.focusable = true
        bg = uiRound(0, 0, 696, 90, 24, "0xFFFFFF00")
        rg.appendChild(bg)
        ic = uiIcon(defs[i].icon, 24, 24, 42, "0xFFFFFFFF")
        rg.appendChild(ic)
        lb = uiLabel(defs[i].label, 94, 0, 578, 90, 14.5, "medium", "0xFFFFFFFF", "left")
        rg.appendChild(lb)
        group.appendChild(rg)
        m.askNodes.Push({ node: rg, bg: bg, icon: ic, label: lb, idx: i })
    end for
    styleAskRows()
end sub

sub styleAskRows()
    for each e in m.askNodes
        if e.idx = m.askIdx
            uiTint(e.bg, "0xFFFFFFFF")
            uiTint(e.icon, "0x0B0D14FF")
            e.label.color = "0x0B0D14FF"
        else
            uiTint(e.bg, "0xFFFFFF00")
            if e.idx = 0
                uiTint(e.icon, m.theme.accent_light)
                e.label.color = m.theme.accent_light
            else
                uiTint(e.icon, "0xFFFFFFE6")
                e.label.color = "0xFFFFFFE6"
            end if
        end if
    end for
end sub

sub focusAskRow(idx as integer)
    for each e in m.askNodes
        if e.idx = idx
            e.node.setFocus(true)
            exit for
        end if
    end for
end sub

sub onAskFocus()
    fc = m.askButtons.focusedChild
    if fc = invalid then return
    for each e in m.askNodes
        if fc.isSameNode(e.node)
            if m.askIdx <> e.idx
                m.askIdx = e.idx
                styleAskRows()
            end if
            return
        end if
    end for
end sub

' Still watching (StillWatchingPrompt's TV form): no
' card — a black 0.72 scrim, the 28 sp question, the
' "Next: …" line when a next episode is queued, and two
' TvButtons: Keep watching (the accent at rest, and the
' focus lands on it) and "I'm done" (white 0.1 with a
' white 0.35 ring). Focused, a pill is a white fill with
' an AccentLight ring and dark words. The pills are real
' focusables.
sub paintStillButtons()
    group = m.stillContent
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    m.stillNodes = []
    group.appendChild(uiLabel("Are you still watching?", 460, 440, 1000, 56, 28, "bold", "0xFFFFFFFF", "center"))
    btnY = 612
    nxt = nextVideoItem()
    if nxt <> invalid and nxt.title <> ""
        group.appendChild(uiLabel("Next: " + nxt.title, 460, 516, 1000, 34, 16, "regular", "0xFFFFFFB3", "center"))
        btnY = 646
    end if
    labels = ["Keep watching", "I'm done"]
    widths = []
    totalW = 0
    for each lab in labels
        w = uiTextWidth(lab, 17, "bold") + 104
        widths.Push(w)
        totalW = totalW + w
    end for
    totalW = totalW + 24
    x = 960 - totalW \ 2
    for i = 0 to labels.Count() - 1
        pg = uiGroup(x, btnY)
        pg.focusable = true
        group.appendChild(pg)
        m.stillNodes.Push({ node: pg, idx: i, w: widths[i], label: labels[i] })
        x = x + widths[i] + 24
    end for
    styleStillRows()
    dropSheet()
    focusStillRow(m.stillIdx)
end sub

sub styleStillRows()
    for each e in m.stillNodes
        while e.node.getChildCount() > 0
            e.node.removeChild(e.node.getChild(0))
        end while
        focused = (e.idx = m.stillIdx)
        if focused
            e.node.appendChild(uiRound(0, 0, e.w, 82, 41, "0xFFFFFFFF"))
            e.node.appendChild(uiRing(0, 0, e.w, 82, 41, 5, m.theme.accent_light))
            e.node.appendChild(uiLabel(e.label, 0, 0, e.w, 82, 17, "bold", "0x000000FF", "center"))
        else if e.idx = 0
            e.node.appendChild(uiRound(0, 0, e.w, 82, 41, m.theme.accent))
            e.node.appendChild(uiLabel(e.label, 0, 0, e.w, 82, 17, "bold", "0xFFFFFFFF", "center"))
        else
            e.node.appendChild(uiRound(0, 0, e.w, 82, 41, "0xFFFFFF1A"))
            e.node.appendChild(uiRing(0, 0, e.w, 82, 41, 2, "0xFFFFFF59"))
            e.node.appendChild(uiLabel(e.label, 0, 0, e.w, 82, 17, "bold", "0xFFFFFFFF", "center"))
        end if
    end for
end sub

sub focusStillRow(idx as integer)
    for each e in m.stillNodes
        if e.idx = idx
            e.node.setFocus(true)
            exit for
        end if
    end for
end sub

sub onStillFocus()
    fc = m.stillContent.focusedChild
    if fc = invalid then return
    for each e in m.stillNodes
        if fc.isSameNode(e.node)
            if m.stillIdx <> e.idx
                m.stillIdx = e.idx
                styleStillRows()
            end if
            return
        end if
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
' the server's list didn't load. The AUDIO-sync (delay)
' machinery of Android's sheet is not carried,
' player.md §9 — the SUBTITLE delay is carried, in the
' server-subtitle section (ssSelect and friends).
sub refreshTracks()
    m.audioTracks = []
    m.subTracks = []
    at = m.video.availableAudioTracks
    if at <> invalid and rkType(at) = "roArray" then m.audioTracks = at
    st = m.video.availableSubtitleTracks
    if st <> invalid and rkType(st) = "roArray" then m.subTracks = st
end sub

' the sheets that look like More
function moreKind(kind as string) as boolean
    return kind = "more" or kind = "queue" or kind = "looks" or kind = "dj"
end function

sub openPanel(kind as string)
    m.panel = kind
    m.panelIdx = 0
    m.panelScroll = 0
    if kind = "tracks"
        ' the sheet always opens on its Tracks tab
        ' (AudioSubsSheet's tab state starts there)
        m.panelTab = "tracks"
        m.panelSubIdx = 0
    end if
    if kind = "chapters"
        ' the chapters sheet is its own bottom sheet;
        ' focus starts on the chapter playing
        m.chapIdx = pbChapterIndexAt(m.chapters, m.posMs)
        if m.chapIdx < 0 then m.chapIdx = 0
        m.panelGroup.visible = false
        m.chapGroup.visible = true
        paintChapters()
        ' the bottom sheet rises: fade in over 200 ms
        ' while the sheet's 482 px climb the frame over
        ' 240 ms (the M3 sheet entrance, approximated —
        ' docs/motion-study.md)
        m.chapGroup.translation = [0, 482]
        m.chapGroup.opacity = 0.0
        anSlideY(m.chapGroup, 0, 240.0)
        anFade(m.chapGroup, 1.0, 200.0)
        return
    end if
    buildPanelRows()
    ' land on the first selectable row (the tab toggle
    ' is reachable with Up from there, as the sheet's
    ' other headers are)
    for i = 0 to m.panelRowsData.Count() - 1
        if panelSelectable(m.panelRowsData[i].kind)
            m.panelIdx = i
            exit for
        end if
    end for
    paintPanelSheet()
    m.panelGroup.visible = true
    paintPanel()
    ' sheet entrances (docs/motion-study.md): tracks and
    ' EQ ride AdaptiveTvSheet — the scrim is static, the
    ' panel fades in over 200 ms while sliding in from
    ' half its width over 240 ms. The More panel has its
    ' own spec (TvMusicNowPlaying.kt:354-360): the scrim
    ' fades over 160 ms with it, the panel slides from a
    ' third of its width over 220 ms.
    if moreKind(kind)
        m.panelScrim.opacity = 0.0
        anFade(m.panelScrim, 1.0, 160.0)
        for each g in [m.panelBgNode, m.panelRows]
            g.translation = [227, 0]
            g.opacity = 0.0
            anSlideX(g, 0, 220.0)
            anFade(g, 1.0, 160.0)
        end for
    else
        for each g in [m.panelBgNode, m.panelRows]
            g.translation = [440, 0]
            g.opacity = 0.0
            anSlideX(g, 0, 240.0)
            anFade(g, 1.0, 200.0)
        end for
    end if
    ' the tracks refresh rides the sheet opening too
    ' (the overlay refreshes its subtitle state when it
    ' opens; the fetch is a no-op while the list is
    ' already current for the item)
    if kind = "tracks" and m.cur <> invalid and m.cur.isVideo then fetchServerTracks(m.cur)
    ' the versions fetch rides the sheet opening (the
    ' overlay fetches them for its sheet the same way)
    if (kind = "tracks" or kind = "video") and m.cur <> invalid and m.cur.isVideo and not m.versionsLoaded and not m.versionsLoading
        m.versionsLoading = true
        fireApi("versions", "get", pbVersionsPath(m.cur.itemType, m.cur.itemId), "", m.attempt)
    end if
    ' the HLS capabilities retry rides the sheet opening
    ' too, when an earlier fetch failed (the answer's
    ' handler clears the gate on failure)
    if (kind = "tracks" or kind = "video") and m.cur <> invalid and m.cur.isVideo and not m.hlsCapsLoaded
        m.hlsCapsLoaded = true
        fireApi("hlscaps", "get", pbHlsCapsPath(), "", m.attempt)
    end if
end sub

sub closePanel()
    kind = m.panel
    m.panel = ""
    if kind = "chapters"
        ' the bottom sheet sinks as it fades (180 / 160 ms)
        anSlideY(m.chapGroup, 482, 180.0, "chapout")
        anFade(m.chapGroup, 0.0, 160.0, "chapout")
    else if kind <> ""
        ' sheet exits: AdaptiveTvSheet fades alone over
        ' 160 ms; the More panel fades over 140 ms and
        ' its scrim goes with it. The groups hide when
        ' the flights land (anHandleDone "panelout").
        if moreKind(kind)
            anFade(m.panelBgNode, 0.0, 140.0, "panelout")
            anFade(m.panelRows, 0.0, 140.0)
            anFade(m.panelScrim, 0.0, 140.0)
            anSlideX(m.panelBgNode, 227, 180.0, "panelout")
            anSlideX(m.panelRows, 227, 180.0)
        else
            anFade(m.panelBgNode, 0.0, 160.0, "panelout")
            anFade(m.panelRows, 0.0, 160.0)
        end if
    else
        m.panelGroup.visible = false
        m.chapGroup.visible = false
    end if
    m.top.setFocus(true)
    if m.cur <> invalid and m.cur.isVideo then pokeHud()
end sub

' The sheets' frames (AdaptiveTvSheet for tracks / EQ,
' the More panel's own box for More): a scrim over the
' picture, then a full-height panel docked to the right
' edge — 440 dp wide with its left corners rounded 24 dp
' and a white 0.14 border for the sheets, 340 dp of Ink
' with a white 0.06 border for More. The sheet's
' background runs 48 px past the right edge so its right
' corners fall offscreen. DIVERGENCE (marked): Android
' fills the sheet with a two-stop vertical gradient
' (Surface at 0.97 into #0B0F1A); the port fills it flat
' at Surface 0.97 — the two stops are 3% apart in value
' and the port has no two-colour sheet sprite.
sub paintPanelSheet()
    while m.panelBgNode.getChildCount() > 0
        m.panelBgNode.removeChild(m.panelBgNode.getChild(0))
    end while
    if moreKind(m.panel)
        m.panelScrim.color = "0x00000073"
        ' picking a look, the page behind is what it's about
        if m.panel = "looks" then m.panelScrim.color = "0x00000000"
        m.panelBgNode.appendChild(uiRect(1240, 0, 680, 1080, "0x0B0D14FF"))
        m.panelBgNode.appendChild(uiRect(1240, 0, 2, 1080, "0xFFFFFF0F"))
    else if m.panel = "info"
        ' the info sheet is 520 dp wide: its frame starts
        ' further left, on the Panel2 colour
        m.panelScrim.color = "0x0000008F"
        m.panelBgNode.appendChild(uiRound(928, 0, 1040, 1080, 48, m.theme.panel2))
        m.panelBgNode.appendChild(uiRing(928, 0, 1040, 1080, 48, 2, "0xFFFFFF24"))
    else
        m.panelScrim.color = "0x0000008F"
        m.panelBgNode.appendChild(uiRound(1040, 0, 928, 1080, 48, "0x121212F7"))
        m.panelBgNode.appendChild(uiRing(1040, 0, 928, 1080, 48, 2, "0xFFFFFF24"))
    end if
end sub

' The sheets' rows. Selection rides on each row's sel
' flag (the sheets paint it as Android's fill + border —
' the old bullet prefix in the label string is gone).
' The tracks sheet's sections run in AudioSubsSheet's
' order: VIDEO QUALITY, AUDIO TRACKS, SUBTITLES, then
' the port's VERSIONS.
' the selected server sub's delay block (its cue
' state line, then SubtitleDelayControl): the LAST
' items of the SUBTITLES section in Android's
' tracksItems order, present only while a server sub
' is selected
sub ssDelayRows(rows as object)
    if m.ssSel = invalid then return
    if m.ssLoadingCues
        rows.Push({ kind: "substatus", label: "Loading subtitle…", value: "", tone: "soft" })
    else if m.ssCueError <> ""
        rows.Push({ kind: "substatus", label: m.ssCueError, value: "", tone: "accent" })
    end if
    rows.Push({ kind: "delayhead", label: "SUBTITLE TIMING", value: pbSsDelayDescribe(m.ssDelayMs), delayMs: m.ssDelayMs })
    rows.Push({ kind: "delaypills", label: "", value: "" })
    if m.ssDelayMs <> 0 then rows.Push({ kind: "delayreset", label: "Back in sync", value: "", sel: false })
end sub

sub buildPanelRows()
    rows = []
    if m.panel = "tracks"
        ' the sheet's header toggle (AudioSubsSheet's
        ' Tracks / Find Subtitles switch): shown only
        ' when the item can search — a movie or episode
        ' with a numeric id, not live. A conversion CAN
        ' search: canSearchSubs carries no transcode
        ' gate, and the server's text subtitles work on
        ' a converted stream too
        canTab = false
        if m.cur <> invalid and m.cur.isVideo and not m.cur.isLiveGuide and m.cur.itemType <> "live_tv"
            canTab = pbCanSubsTab(m.cur.itemType, m.cur.itemId)
        end if
        if canTab then rows.Push({ kind: "tabs", label: "", value: "" })
        if not canTab or m.panelTab <> "search"
            rows.Push({ kind: "volume", label: "Volume", value: "", sel: false })
            if m.vol.films
                rows.Push({ kind: "evensound", label: "Even sound", value: dpEvenLabel(m.vol.even), sel: m.vol.even <> "" })
                clear = "Off"
                if m.vol.voices then clear = "On"
                rows.Push({ kind: "clearvoices", label: "Clear voices", value: clear, sel: m.vol.voices })
            end if
        end if
        if canTab and m.panelTab = "search"
            ' the Find Subtitles tab (AudioSubsSheet's
            ' search side): the language chips, the AI
            ' row, the status line and the candidates.
            ' The tab replaces the tracks content on a
            ' conversion too (canSearchSubs has no
            ' transcode gate), so it is tested first.
            for each code in pbSubLangs()
                rows.Push({ kind: "langchip", lang: code, label: ucase(code), value: "", sel: (code = m.subLang) })
            end for
            rows.Push(ssAiRow())
            ' the status line reads in AccentLight
            ' whatever it says (SubtitleSearch renders
            ' subStatus in the one tone); the searching
            ' and no-matches lines are separate rows with
            ' their own words and tones
            if m.subStatus <> ""
                rows.Push({ kind: "substatus", label: m.subStatus, value: "", tone: "accent" })
            else if m.subSearching
                rows.Push({ kind: "substatus", label: "Searching subtitle providers…", value: "", tone: "soft" })
            end if
            for each cand in m.subCandidates
                rows.Push({ kind: "candidate", cand: cand, label: cand.head, value: cand.meta, sel: false })
            end for
            if not m.subSearching and m.subCandidates.Count() = 0 and m.subStatus = ""
                rows.Push({ kind: "substatus", label: "No subtitle matches found for " + ucase(m.subLang) + ".", value: "", tone: "secondary" })
            end if
        else if onConversion() and m.serverTracksLoaded
            ' a conversion's sheet: the FILE's tracks from
            ' the server, rows carrying the server indices
            ' the picks reload with (&audio= / &burn=).
            ' The SUBTITLES section runs in tracksItems'
            ' order: Off, the server's text subs (drawn by
            ' the app over the converted picture — they
            ' work on a converted stream too), then the
            ' file's own burnable picture subs, then the
            ' delay block. A picture sub that can't be
            ' burned lists as a dimmed row.
            rows.Push({ kind: "header", label: "AUDIO TRACKS", value: "" })
            rows.Push({ kind: "audio", idx: -1, label: "Default audio stream", value: "", sel: (m.tcAudio = -1) })
            for i = 0 to m.serverAudio.Count() - 1
                t = m.serverAudio[i]
                rows.Push({ kind: "audio", idx: t.index, label: pbServerAudioWords(t), value: t.detail, sel: (m.tcAudio = t.index) })
            end for
            rows.Push({ kind: "header", label: "SUBTITLES", value: "" })
            rows.Push({ kind: "sub", idx: -1, label: "Off", value: "", sel: (m.tcBurn = -1 and m.ssSel = invalid) })
            for each s in pbSsTextSubs(m.ssSubs)
                rows.Push({ kind: "ssub", subId: s.id, label: s.label, value: s.detail, sel: (m.ssSel <> invalid and m.ssSel.id = s.id) })
            end for
            for i = 0 to m.serverSubs.Count() - 1
                t = m.serverSubs[i]
                if t.burn >= 0
                    rows.Push({ kind: "sub", idx: t.burn, label: t.label, value: t.detail, sel: (m.tcBurn = t.burn) })
                else if t.kind <> "text"
                    dv = t.detail
                    if dv <> "" then dv = dv + " · Not burnable"
                    if dv = "" then dv = "Not burnable"
                    rows.Push({ kind: "suboff", idx: -1, label: t.label, value: dv, sel: false })
                end if
            end for
            ssDelayRows(rows)
        else
            if onConversion()
                ' the server's track list didn't load (or
                ' hasn't yet): the node's own lists stand,
                ' and the sheet says so
                rows.Push({ kind: "note", label: "This stream's own tracks — the server's list didn't load.", value: "" })
            end if
            rows.Push({ kind: "header", label: "AUDIO TRACKS", value: "" })
            rows.Push({ kind: "audio", idx: -1, label: "Default audio stream", value: "", sel: (m.audioSel = invalid or m.audioSel = -1) })
            own = pbNodeAudioRows(m.audioTracks, m.serverAudio)
            if own.Count() < 2 and m.serverAudio.Count() > 1 and m.serverHls = true and m.transcodeUrl <> "" and m.playKind = "direct"
                own = []
                for each t in m.serverAudio
                    rows.Push({ kind: "audio", idx: t.index, via: true, label: pbServerAudioWords(t), value: t.detail, sel: false })
                end for
            end if
            for i = 0 to own.Count() - 1
                rows.Push({ kind: "audio", idx: i, label: own[i].label, value: own[i].detail, sel: (m.audioSel <> invalid and m.audioSel = i) })
            end for
            rows.Push({ kind: "header", label: "SUBTITLES", value: "" })
            ' tracksItems' order: the Off row, the
            ' server's text subs, the player's own tracks
            ' the server can't send as text, and the
            ' delay block last (ssDelayRows)
            rows.Push({ kind: "sub", idx: -1, label: "Off", value: "", sel: (m.ssSel = invalid and (m.subSel = invalid or m.subSel = -1)) })
            for each s in pbSsTextSubs(m.ssSubs)
                rows.Push({ kind: "ssub", subId: s.id, label: s.label, value: s.detail, sel: (m.ssSel <> invalid and m.ssSel.id = s.id) })
            end for
            for each ni in pbSsNodeSubRows(m.ssSubs, m.subTracks.Count())
                rows.Push({ kind: "sub", idx: ni, label: pbNodeTrackLabel(m.subTracks[ni], ni), value: "", sel: (m.ssSel = invalid and m.subSel <> invalid and m.subSel = ni) })
            end for
            ssDelayRows(rows)
        end if
    else if m.panel = "video"
        ' the Video sheet (android's Video button): the
        ' stream's quality, the item's versions and the
        ' picture's brightness, out of Audio & Subtitles
        if m.cur <> invalid and m.cur.isVideo and not m.cur.isLiveGuide and m.cur.itemType <> "live_tv"
            ' VIDEO QUALITY (AudioSubsSheet's first
            ' section): Direct Play, then the server's
            ' HLS rungs. A quality pick replaces the
            ' stream — the session machinery is
            ' startHlsAt / pickQuality.
            if m.hlsCaps <> invalid and m.hlsCaps.has
                rows.Push({ kind: "header", label: "VIDEO QUALITY", value: "" })
                ' the mark is what's actually playing:
                ' with no session running that is the
                ' Direct row — unless a conversion is
                ' playing, which is no row's pick
                rows.Push({ kind: "quality", qid: "direct", label: "Direct Play (Original)", value: "", sel: (m.hls = invalid and (not onConversion() or m.vol.only)) })
                for each q in m.hlsCaps.qualities
                    rows.Push({ kind: "quality", qid: q.id, label: pbHlsQualityLabel(q), value: "", sel: (m.tcQuality = q.id or (m.hls <> invalid and m.hls.quality = q.id)) })
                end for
                if m.tcBurn >= 0 and m.serverHls <> true
                    rows.Push({ kind: "note", label: "Burned subtitles ride the converted stream; a quality pick plays without them.", value: "" })
                end if
            end if
        end if
        if m.cur <> invalid and m.cur.isVideo and not m.cur.isLiveGuide and m.cur.itemType <> "live_tv"
            ' VERSIONS: the item's copies, fetched when the
            ' sheet opens; a pick replays the item from
            ' that copy at the position reached
            if m.versionsLoaded and m.versions.Count() > 1
                rows.Push({ kind: "header", label: "VERSIONS", value: "" })
                for each v in m.versions
                    rows.Push({ kind: "version", fileId: v.fileId, itemId: v.itemId, label: v.headline, value: v.detail, sel: (v.fileId = m.selVersionFileId) })
                end for
            end if
        end if
        rows.Push({ kind: "header", label: "BRIGHTNESS", value: "" })
        cur = dpBrightnessStepFor(dpLoad().brightness)
        steps = dpBrightnessSteps()
        for i = steps.Count() - 1 to 0 step -1
            rows.Push({ kind: "brightness", stp: steps[i], label: dpBrightnessLabel(steps[i]), value: "", sel: (steps[i] = cur) })
        end for
    else if m.panel = "more"
        ' tvMusicMoreActions (TvMusicNowPlaying.kt:401),
        ' in its order: the track-only rows first, then
        ' Equalizer, the visualizer pair, Sleep timer,
        ' Play from the start, Song info, Report a
        ' problem, Stop playing. (Speed stays out — the
        ' platform gap the header notes.)
        item = m.cur
        isTrack = item <> invalid and item.itemType = "track"
        if djFits()
            now2 = "Picks what plays next"
            if m.dj.book.mode <> invalid then now2 = m.dj.book.mode.name
            rows.Push({ kind: "more-djopen", label: "DJ", value: now2, icon: "headphones", sel: false })
        end if
        ' a friend's song stays theirs: no list of yours takes it, and only
        ' their server could build a radio from it
        if isTrack and pbSongAlbum(item) <> ""
            rows.Push({ kind: "more-album", label: "Go to album", value: "", icon: "album", sel: false })
            rows.Push({ kind: "more-artist", label: "Go to artist", value: "", icon: "person", sel: false })
        end if
        if isTrack and vaultVisitId() = 0 and not item.missing
            rows.Push({ kind: "more-playlist", label: "Add to a playlist", value: "", icon: "playlist_add", sel: false })
            rows.Push({ kind: "more-radio", label: "Start a radio from this song", value: "Replaces what's queued after it", icon: "radio", sel: false })
            if hmIsIntText(item.itemId)
                rows.Push({ kind: "more-adventure", label: "Sonic adventure", value: "A path from this song to another", icon: "explore", sel: false })
            end if
        end if
        if quMusic()
            can = []
            for each r in quMenuRows(quNow(), -1, quUndoWords(), vaultVisitId() > 0)
                can.Push(r.label)
            end for
            if can.Count() > 0 then rows.Push({ kind: "more-queue", label: "What's next", value: hmJoinParts(can, " · "), icon: "queue_music", sel: false })
        end if
        rows.Push({ kind: "volume", label: "Volume", value: "", sel: false })
        rows.Push({ kind: "more-eq", label: "Equalizer", value: volSoundMenu(m.eqPrefs), icon: "equalizer", sel: false })
        rows.Push({ kind: "more-viz", label: "Music visuals", value: pbMusicVisuals()[pbMusicVisualIdx(m.eqPrefs.music_visual)].label, icon: "graphic_eq", sel: false })
        rows.Push({ kind: "more-looks", label: "Skin", value: skinPicked(m.eqPrefs).name, icon: "album", sel: false })
        rows.Push({ kind: "more-sleep", label: "Sleep timer", value: sleepLabel(), icon: "bedtime", sel: false })
        rows.Push({ kind: "more-startover", label: "Play from the start", value: "", icon: "replay", sel: false })
        if item <> invalid and pbInfoServerType(item.itemType) <> "" and not item.missing
            rows.Push({ kind: "more-info", label: "Song info", value: "File, quality and tags", icon: "info", sel: false })
        end if
        if item <> invalid
            rows.Push({ kind: "more-report", label: "Report a problem", value: "", icon: "flag", sel: false })
        end if
        rows.Push({ kind: "more-stop", label: "Stop playing", value: "", icon: "stop", sel: false })
    else if m.panel = "looks"
        mine = skinPicked(m.eqPrefs).id
        for each one in skinList()
            words = ""
            if one.from <> invalid then words = "From " + one.from
            rows.Push({ kind: "more-look", skin: one.skin, label: one.skin.name, value: words, icon: "check", sel: one.skin.id = mine })
        end for
    else if m.panel = "dj"
        for each r in djMenuRows(m.dj.modes, m.dj.book.mode)
            rows.Push({ kind: "more-dj", act: r.id, label: r.label, value: r.detail, icon: r.icon, sel: r.sel })
        end for
        ' nothing to pick from yet, and the line above says why
        if rows.Count() = 0 then rows.Push({ kind: "plist-msg", label: "", value: "", sel: false })
    else if m.panel = "queue"
        st = quNow()
        for each r in quMenuRows(st, quPlaceOf(st, m.quPick), quUndoWords(), vaultVisitId() > 0)
            rows.Push({ kind: "more-qedit", act: r.id, label: r.label, value: r.detail, icon: r.icon, sel: false })
        end for
    else if m.panel = "plist"
        ' AddToPlaylistSheet's body: the loading line,
        ' the empty line, or the personal playlists
        ' (yours + mirrored, kind "yours" only)
        if m.plist = invalid or m.plist.phase = "loading"
            rows.Push({ kind: "plist-msg", label: "Loading playlists…", value: "", sel: false })
        else if m.plist.playlists.Count() = 0
            rows.Push({ kind: "plist-msg", label: "No personal playlists yet.", value: "", sel: false })
        else
            for each p in m.plist.playlists
                added = m.plistAdded.DoesExist(p.idStr)
                rows.Push({ kind: "plist-item", pid: p.idStr, label: p.name, value: iplIntStr(p.trackCount) + " tracks", sel: added, added: added })
            end for
        end if
    else if m.panel = "info"
        ' ItemInfoSheet's body: the watched pill (its
        ' kinds only), then the states / sections
        ip = m.infoPanel
        if ip <> invalid
            if ip.canWatch
                wl = "Mark Watched"
                if ip.watched then wl = "Watched"
                rows.Push({ kind: "info-watched", label: wl, value: "", sel: ip.watched })
            end if
            if ip.phase = "loading"
                rows.Push({ kind: "info-msg", label: "Loading info…", value: "", sel: false })
            else if ip.phase = "failed"
                rows.Push({ kind: "info-msg", label: "Couldn't load the info. " + ip.errorText, value: "", sel: false })
                rows.Push({ kind: "info-retry", label: "Try again", value: "", sel: false })
            else if ip.phase = "ready"
                if ip.info.sections.Count() = 0
                    rows.Push({ kind: "info-msg", label: "The server has no details for this one yet.", value: "", sel: false })
                else
                    for each sec in ip.info.sections
                        if sec.title <> "" then rows.Push({ kind: "infoheader", label: ucase(sec.title), value: "", sel: false })
                        for each rw in sec.rows
                            rows.Push({ kind: "info-row", label: rw.label, value: rw.value, sel: false, mono: rw.mono, canCopy: rw.copy })
                        end for
                    end for
                end if
            end if
        end if
    else if m.panel = "eq"
        onOff = "Off"
        if m.eqPrefs.eq_enabled then onOff = "On"
        rows.Push({ kind: "eqtoggle", label: "Equalizer", value: onOff, sel: false })
        for each p in pbEqPresets()
            rows.Push({ kind: "eqpreset", key: p.key, label: p.label, value: "", sel: (m.eqPrefs.eq_enabled and m.eqPrefs.eq_preset = p.key) })
        end for
        rows.Push({ kind: "eqpreset", key: "custom", label: "Custom", value: "", sel: (m.eqPrefs.eq_enabled and m.eqPrefs.eq_preset = "custom") })
        gains = pbEqGainsFor(m.eqPrefs.eq_preset, m.eqPrefs.eq_custom)
        labels = pbEqBandLabels()
        for i = 0 to labels.Count() - 1
            rows.Push({ kind: "eqband", band: i, label: labels[i] + " Hz", value: psGainText(gains[i]), sel: false })
        end for
        ' Android's reset: an AccentLight text button,
        ' only while the curve is a custom one
        if m.eqPrefs.eq_preset = "custom"
            rows.Push({ kind: "eqreset", label: "Reset to flat", value: "", sel: false })
        end if
        ' quiet and loud songs at one loudness, with the equalizer
        ' on or off
        evenly = "Off"
        if m.eqPrefs.even_loudness then evenly = "On"
        rows.Push({ kind: "eqlevel", label: "Even loudness", value: evenly, sel: m.eqPrefs.even_loudness })
    end if
    m.panelRowsData = rows
end sub

' the AI subtitle row's contents (AiSubtitleRow): the
' title and sub-line follow the job, the made subtitle
' and the server's ability, in Android's order; the
' pill is Stop while a job runs, Show when one is made
' and not showing, Make when the server can and
' nothing is running (no pill while a start is in
' flight — Android shows a spinner the port has no
' glyph for, so the row simply waits)
function ssAiRow() as object
    job = m.aiJob
    made = pbAiSubtitleFor(m.ssSubs, m.aiLang)
    langName = pbSubLangName(m.aiLang)
    active = pbAiIsActive(job)
    title = "Make them with AI"
    if active
        title = "Making " + langName + " subtitles with AI"
    else if made <> invalid
        title = langName + " subtitles made with AI"
    end if
    subLine = ""
    problem = ""
    if job <> invalid then problem = pbAiProblem(job)
    if active
        subLine = pbAiStatusLine(job)
    else if made <> invalid
        if m.ssSel <> invalid and m.ssSel.id = made.id
            subLine = "Showing now"
        else
            subLine = "Ready to show"
        end if
    else if problem = ""
        if not m.aiAvailable
            if m.aiWhy <> ""
                subLine = m.aiWhy
            else
                subLine = "This server can't make subtitles with AI."
            end if
        else
            subLine = "SoulSync listens to the audio and writes " + langName + " subtitles."
        end if
    end if
    pill = ""
    if active
        pill = "Stop"
    else if made <> invalid
        if m.ssSel = invalid or m.ssSel.id <> made.id then pill = "Show"
    else if m.aiAvailable and not m.aiBusy
        pill = "Make"
    end if
    progress = -1
    if job <> invalid and job.state = "running" then progress = pbAiPercent(job.progress)
    return { kind: "ai", label: title, value: subLine, pill: pill, progress: progress, problem: problem, message: m.aiMessage, sel: false }
end function

' the EQ value's words, Android's format: a plus on a
' positive gain, no fraction on a whole one ("+3 dB",
' "3.5 dB", "-3 dB", "0 dB")
function psGainText(v as float) as string
    if v = 0 then return "0 dB"
    sign = "-"
    if v > 0 then sign = "+"
    av = v
    if av < 0 then av = -av
    if av = int(av)
        return sign + iplIntStr(int(av)) + " dB"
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

' The sheets' layout metrics: the content column inside
' the sheet's own padding (the tracks / EQ sheets pad
' 8 dp + 20 dp, More pads 18 dp), where the rows start
' under the fixed head, and the bottom the rows may
' reach (28 dp off the foot).
' The row kinds the panel's focus walk lands on:
' headers, notes, section titles and message lines
' paint but never take focus.
function panelSelectable(kind as string) as boolean
    if kind = "header" or kind = "note" or kind = "suboff" then return false
    if kind = "infoheader" or kind = "info-msg" or kind = "plist-msg" then return false
    if kind = "substatus" or kind = "delayhead" or kind = "tabs" then return false
    return true
end function

function panelMetrics() as object
    ' the DJ's line under its name has two lines
    if m.panel = "dj" then return { x: 1276, w: 608, top: 200, bottom: 1024, gap: 8 }
    if moreKind(m.panel)
        return { x: 1276, w: 608, top: 176, bottom: 1024, gap: 8 }
    end if
    if m.panel = "eq"
        return { x: 1096, w: 768, top: 148, bottom: 1024, gap: 24 }
    end if
    if m.panel = "plist"
        ' the picker's head is two lines (title + the
        ' song's name), its rows sit 8 dp apart
        return { x: 1096, w: 768, top: 148, bottom: 1024, gap: 16 }
    end if
    if m.panel = "info"
        ' the info sheet is wider (520 dp) and its head
        ' is the artwork block; rows sit 6 dp apart
        return { x: 984, w: 928, top: 190, bottom: 1024, gap: 12 }
    end if
    return { x: 1096, w: 768, top: 108, bottom: 1024, gap: 24 }
end function

function panelItemHeight(r as object) as integer
    if r.kind = "volume" then return 100
    if r.kind = "header" then return 38
    if r.kind = "note" then return 58
    if r.kind = "eqpreset" then return 48
    if r.kind = "eqreset" then return 56
    if r.kind = "plist-item" then return 104
    if r.kind = "plist-msg" then return 76
    if r.kind = "infoheader" then return 44
    if r.kind = "info-row" then return 68
    if r.kind = "info-watched" then return 76
    if r.kind = "info-msg" then return 76
    if r.kind = "info-retry" then return 64
    if r.kind = "tabs" then return 56
    if r.kind = "langchip" then return 56
    if r.kind = "delayhead" then return 38
    if r.kind = "delaypills" then return 56
    if r.kind = "delayreset" then return 56
    if r.kind = "candidate" then return 88
    if r.kind = "substatus" then return 34 + 26 * (vmWrapLines(r.label, 712, 12.5, "regular", 6) - 1)
    if r.kind = "ai"
        h = 92
        if r.problem <> "" then h = h + 8 + 26 * vmWrapLines(r.problem, 712, 12.5, "regular", 6)
        if r.message <> "" then h = h + 8 + 26 * vmWrapLines(r.message, 712, 12.5, "regular", 6)
        return h
    end if
    if left(r.kind, 5) = "more-"
        if r.kind = "more-dj" and vmWrapLines(r.value, r.w - 112, 12, "regular", 2) > 1 then return 124
        if r.value <> "" then return 96
        return 80
    end if
    return 72
end function

' Lay the rows out: every row gets its rect (x / y / w /
' h, sheet coordinates). The EQ presets flow as chips
' (SmartChip: text-hugging pills, 7 dp apart, wrapping);
' the EQ toggle's rect is its switch slot in the head.
sub panelLayout()
    met = panelMetrics()
    rows = m.panelRowsData
    y = met.top
    chipX = -1
    chipRowY = 0
    for i = 0 to rows.Count() - 1
        r = rows[i]
        if r.kind = "eqtoggle"
            r.x = met.x + met.w - 104
            r.y = 40
            r.w = 104
            r.h = 64
        else if r.kind = "eqpreset" or r.kind = "langchip"
            weight = "medium"
            if r.sel then weight = "bold"
            cw = uiTextWidth(r.label, 12.5, weight) + 52
            if chipX < 0
                chipX = met.x
                chipRowY = y
            end if
            if chipX + cw > met.x + met.w and chipX > met.x
                chipRowY = chipRowY + 62
                chipX = met.x
            end if
            r.x = chipX
            r.y = chipRowY
            r.w = cw
            r.h = 48
            chipX = chipX + cw + 14
            y = chipRowY + 48
        else
            if chipX >= 0
                chipX = -1
                y = y + met.gap
            end if
            r.x = met.x
            r.y = y
            r.w = met.w
            r.h = panelItemHeight(r)
            y = y + r.h + met.gap
        end if
    end for
end sub

' The sheets' paint: the fixed head (title block, the
' EQ's switch, More's item line), then the rows in a
' window that scrolls to keep the focused row in view.
' Every selectable row is a real focusable node (the
' gate / profile-sheet pattern); a style pass paints
' focus + selection from the tracked index.
sub paintPanel()
    if m.panel = "chapters"
        paintChapters()
        return
    end if
    group = m.panelRows
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    m.panelNodes = []
    rows = m.panelRowsData
    if rows.Count() = 0
        ' no rows to hold focus: hand it back to the
        ' component rather than the cleared row nodes
        m.top.setFocus(true)
        return
    end if
    panelLayout()
    met = panelMetrics()
    paintPanelHead(group)
    ' the scroll: keep the focused row fully in view
    contentBottom = 0
    for each r in rows
        if r.y + r.h > contentBottom then contentBottom = r.y + r.h
    end for
    scrollY = m.panelScroll
    if contentBottom - scrollY < met.bottom then scrollY = contentBottom - met.bottom
    if scrollY < 0 then scrollY = 0
    if m.panelIdx >= 0 and m.panelIdx < rows.Count()
        fr = rows[m.panelIdx]
        if fr.y - scrollY < met.top then scrollY = fr.y - met.top
        if fr.y + fr.h - scrollY > met.bottom then scrollY = fr.y + fr.h - met.bottom
        if scrollY < 0 then scrollY = 0
    end if
    m.panelScroll = scrollY
    for i = 0 to rows.Count() - 1
        r = rows[i]
        ry = r.y - scrollY
        if r.kind = "eqtoggle"
            paintPanelRow(group, r, i, r.x, r.y)
        else if ry >= met.top and ry + r.h <= met.bottom
            paintPanelRow(group, r, i, r.x, ry)
        end if
    end for
    stylePanelNodes()
    focusPanelRow(m.panelIdx)
end sub

' The sheets' fixed heads: the tracks sheet's title,
' the EQ's title + its line + (through its row) the
' switch, More's title + the item's name.
sub paintPanelHead(group as object)
    if m.panel = "tracks"
        group.appendChild(uiLabel("Audio & Subtitles", 1096, 44, 768, 40, 18, "bold", "0xFFFFFFFF", "left"))
    else if m.panel = "video"
        group.appendChild(uiLabel("Video", 1096, 44, 768, 40, 18, "bold", "0xFFFFFFFF", "left"))
    else if m.panel = "eq"
        group.appendChild(uiLabel("Equalizer", 1096, 44, 560, 44, 20, "bold", "0xFFFFFFFF", "left"))
        m.eqLine = uiLabel(volSoundNote(m.vol, m.cur, m.playing), 1096, 90, 640, 30, 12.5, "regular", m.theme.text_secondary, "left")
        group.appendChild(m.eqLine)
    else if m.panel = "more"
        group.appendChild(uiLabel("More", 1276, 56, 608, 44, 20, "extrabold", "0xFFFFFFFF", "left"))
        if m.cur <> invalid then group.appendChild(uiLabel(m.cur.title, 1276, 104, 608, 30, 12.5, "regular", "0xFFFFFF8C", "left"))
    else if m.panel = "looks"
        group.appendChild(uiLabel("Skins", 1276, 56, 608, 44, 20, "extrabold", "0xFFFFFFFF", "left"))
        group.appendChild(uiLabel("What Now Playing looks like on this Roku", 1276, 104, 608, 30, 12.5, "regular", "0xFFFFFF8C", "left"))
    else if m.panel = "dj"
        group.appendChild(uiLabel("DJ", 1276, 56, 608, 44, 20, "extrabold", "0xFFFFFFFF", "left"))
        dj = { mode: m.dj.book.mode, busy: m.dj.busy, line: m.dj.line }
        words = djLine(dj, djComing())
        if m.dj.modes = invalid and m.dj.line = "" and m.dj.book.mode = invalid then words = "Asking your server…"
        group.appendChild(uiParagraph(words, 1276, 106, 608, 12.5, 16, 2, "regular", "0xFFFFFF8C"))
    else if m.panel = "queue"
        st = quNow()
        at = quPlaceOf(st, m.quPick)
        head = "What's next"
        line = rdQueueHead(rdNextCounts(st.queue, st.order, st.orderPos))
        if at >= 0
            head = m.queue[m.order[m.orderPos + 1 + at]].title
            line = iplIntStr(at + 1) + " of " + iplIntStr(m.order.Count() - 1 - m.orderPos) + " next"
        end if
        group.appendChild(uiLabel(head, 1276, 56, 608, 44, 20, "extrabold", "0xFFFFFFFF", "left"))
        group.appendChild(uiLabel(line, 1276, 104, 608, 30, 12.5, "regular", "0xFFFFFF8C", "left"))
    else if m.panel = "plist"
        ' AddToPlaylistSheet's head: the title, then the
        ' song it adds ("{title} · {artist}", the artist
        ' being the subtitle's first leg — the same split
        ' the pick's payload makes)
        group.appendChild(uiLabel("Add to playlist", 1096, 44, 768, 40, 19, "bold", "0xFFFFFFFF", "left"))
        if m.cur <> invalid
            artist = m.cur.subtitle
            cut = instr(1, artist, " · ")
            if cut > 0 then artist = left(artist, cut - 1)
            group.appendChild(uiLabel(m.cur.title + " · " + artist, 1096, 92, 768, 30, 13, "regular", m.theme.text_secondary, "left"))
        end if
    else if m.panel = "info"
        ' ItemInfoSheet's head: the 52 dp artwork box,
        ' the title and subtitle from the answer (the
        ' item's own stand in while it loads), then the
        ' divider
        ip = m.infoPanel
        title = ""
        subTxt = ""
        art = ""
        if ip <> invalid and ip.phase = "ready"
            title = ip.info.title
            subTxt = ip.info.subtitle
            if ip.info.hasArtwork then art = ip.info.artwork
        end if
        if ip <> invalid
            if title = "" then title = ip.fbTitle
            if subTxt = "" then subTxt = ip.fbSubtitle
            if art = "" then art = ip.fbArtwork
        end if
        if title = "" then title = "Info"
        group.appendChild(uiRound(984, 44, 104, 104, 20, "0x1D2030FF"))
        group.appendChild(uiRing(984, 44, 104, 104, 20, 2, "0xFFFFFF1F"))
        if art <> ""
            a = uiArt(art, 984, 44, 104, 104, 20, "")
            group.appendChild(a.group)
        else
            group.appendChild(uiIcon("info", 1012, 72, 48, "0xFFFFFFFF"))
        end if
        group.appendChild(uiLabel(title, 1112, 52, 824, 40, 16, "bold", "0xFFFFFFFF", "left"))
        if subTxt <> "" then group.appendChild(uiLabel(subTxt, 1112, 96, 824, 30, 12.5, "regular", m.theme.text_secondary, "left"))
        group.appendChild(uiRect(984, 168, 928, 2, "0xFFFFFF14"))
    end if
end sub

' One row's nodes. Selectable kinds get a focusable
' group registered in m.panelNodes with the parts the
' style pass recolours; headers / notes / the dimmed
' unburnable rows paint straight into the sheet.
sub paintPanelRow(group as object, r as object, idx as integer, x as integer, y as integer)
    kind = r.kind
    if kind = "header"
        group.appendChild(uiLabel(r.label, x, y + 8, r.w, 22, 11, "bold", m.theme.text_secondary, "left"))
        return
    end if
    if kind = "note"
        group.appendChild(uiParagraph(r.label, x, y + 4, r.w, 12.5, 16, 2, "regular", m.theme.text_secondary))
        return
    end if
    if kind = "delayhead"
        ' SUBTITLE TIMING, the delay's words right-aligned
        ' (SubtitleDelayControl's header line): the words
        ' are bold, in the soft tone while in sync and
        ' AccentLight whenever a delay is set
        group.appendChild(uiLabel(r.label, x, y + 8, r.w, 22, 11, "bold", m.theme.text_secondary, "left"))
        valCol = m.theme.text_soft
        if r.delayMs <> invalid and r.delayMs <> 0 then valCol = m.theme.accent_light
        group.appendChild(uiLabel(r.value, x + r.w - 328, y + 4, 300, 26, 12.5, "bold", valCol, "right"))
        return
    end if
    if kind = "substatus"
        col = m.theme.text_soft
        if r.tone = "accent" then col = m.theme.accent_light
        if r.tone = "secondary" then col = m.theme.text_secondary
        group.appendChild(uiParagraph(r.label, x, y + 4, r.w, 12.5, 16, 6, "regular", col))
        return
    end if
    if kind = "suboff"
        group.appendChild(uiRound(x, y, r.w, r.h, 20, "0xFFFFFF0A"))
        group.appendChild(uiLabel(r.label, x + 28, y, r.w - 56, r.h, 14, "medium", "0xFFFFFF8F", "left"))
        if r.value <> "" then group.appendChild(uiLabel(r.value, x + r.w - 328, y, 300, r.h, 11, "regular", "0xFFFFFF8F", "right"))
        return
    end if
    if kind = "infoheader"
        ' ItemInfoSheet's section title: AccentLight,
        ' uppercased (the rows builder uppercases it)
        group.appendChild(uiLabel(r.label, x, y + 10, r.w, 24, 11.5, "bold", m.theme.accent_light, "left"))
        return
    end if
    if kind = "info-msg" or kind = "plist-msg"
        group.appendChild(uiLabel(r.label, x, y + 8, r.w, 30, 13.5, "regular", m.theme.text_soft, "left"))
        return
    end if
    rg = uiGroup(x, y)
    rg.focusable = true
    parts = {}
    if kind = "audio" or kind = "sub" or kind = "quality" or kind = "version" or kind = "ssub" or kind = "brightness" or kind = "eqlevel" or kind = "evensound" or kind = "clearvoices"
        ' TrackOptionRow: radius 20, 14 dp / 11 dp padding,
        ' the label, the detail right-aligned at 11 sp
        parts.bg = uiRound(0, 0, r.w, r.h, 20, "0xFFFFFF0A")
        rg.appendChild(parts.bg)
        parts.ring = uiRing(0, 0, r.w, r.h, 20, 2, "0xFFFFFF14")
        rg.appendChild(parts.ring)
        parts.label = uiLabel(r.label, 28, 0, r.w - 56, r.h, 14, "medium", m.theme.text_soft, "left")
        rg.appendChild(parts.label)
        parts.detail = invalid
        if r.value <> ""
            parts.detail = uiLabel(r.value, r.w - 328, 0, 300, r.h, 11, "regular", m.theme.text_secondary, "right")
            rg.appendChild(parts.detail)
        end if
    else if left(kind, 5) = "more-"
        ' MoreRow: radius 24, 12 dp / 10 dp padding, a
        ' 20 dp icon, the label, its detail under it
        parts.bg = uiRound(0, 0, r.w, r.h, 24, "0xFFFFFF00")
        rg.appendChild(parts.bg)
        parts.ring = invalid
        parts.icon = uiIcon(r.icon, 24, (r.h - 40) \ 2, 40, "0xFFFFFFE6")
        rg.appendChild(parts.icon)
        if kind = "more-look"
            ' its colours where the others have an icon, the tick
            ' of the one that's picked at the end
            parts.icon.translation = [r.w - 64, (r.h - 40) \ 2]
            parts.icon.visible = r.sel
            look = skLook(r.skin, skinColors())
            cy = (r.h - 44) \ 2
            rg.appendChild(uiRound(24, cy, 44, 44, 22, skHex(look.ground)))
            rg.appendChild(uiRound(36, cy + 12, 20, 20, 10, skHex(look.accent)))
            rg.appendChild(uiRing(24, cy, 44, 44, 22, 2, "0xFFFFFF59"))
        end if
        if kind = "more-dj"
            ' what it does in up to two lines, and the tick of the one
            ' that's on
            parts.label = uiLabel(r.label, 88, 20, r.w - 176, 30, 14.5, "semibold", "0xFFFFFFFF", "left")
            rg.appendChild(parts.label)
            parts.detail = uiParagraph(r.value, 88, 54, r.w - 112, 12, 15, 2, "regular", "0xFFFFFF8C")
            rg.appendChild(parts.detail)
            if r.sel
                parts.tick = uiIcon("check", r.w - 60, 16, 36, "0xFFFFFFE6")
                rg.appendChild(parts.tick)
            end if
        else if r.value <> ""
            parts.label = uiLabel(r.label, 88, 20, r.w - 112, 30, 14.5, "semibold", "0xFFFFFFFF", "left")
            rg.appendChild(parts.label)
            parts.detail = uiLabel(r.value, 88, 52, r.w - 112, 26, 12, "regular", "0xFFFFFF8C", "left")
            rg.appendChild(parts.detail)
        else
            parts.label = uiLabel(r.label, 88, 0, r.w - 112, r.h, 14.5, "semibold", "0xFFFFFFFF", "left")
            rg.appendChild(parts.label)
            parts.detail = invalid
        end if
    else if kind = "eqpreset" or kind = "langchip"
        ' SmartChip: a text-hugging pill, 13 dp / 7 dp
        ' padding, 12.5 sp (the subtitle language chips
        ' are Android's own SubtitleLangChip, same shape)
        parts.bg = uiRound(0, 0, r.w, r.h, 24, "0xFFFFFF0D")
        rg.appendChild(parts.bg)
        parts.ring = uiRing(0, 0, r.w, r.h, 24, 2, "0xFFFFFF14")
        rg.appendChild(parts.ring)
        parts.label = uiLabel(r.label, 0, 0, r.w, r.h, 12.5, "medium", m.theme.text_soft, "center")
        rg.appendChild(parts.label)
        parts.detail = invalid
    else if kind = "eqband"
        ' a band row: the "N Hz" label at a fixed 62 dp,
        ' the slider, the value at a fixed 56 dp. The
        ' slider's track is white 0.16; its thumb sits at
        ' the gain (the port steps ±1 dB on left / right —
        ' eqBandAdjust, a standing divergence from
        ' Android's continuous drag).
        parts.bg = uiRound(0, 0, r.w, r.h, 20, "0xFFFFFF00")
        rg.appendChild(parts.bg)
        parts.ring = uiRing(0, 0, r.w, r.h, 20, 3, "0xFFFFFFE0")
        parts.ring.visible = false
        rg.appendChild(parts.ring)
        parts.label = uiLabel(r.label, 28, 0, 124, r.h, 12, "regular", m.theme.text_soft, "left")
        rg.appendChild(parts.label)
        gains = pbEqGainsFor(m.eqPrefs.eq_preset, m.eqPrefs.eq_custom)
        gv = gains[r.band]
        frac = (gv + 12.0) / 24.0
        if frac < 0.0 then frac = 0.0
        if frac > 1.0 then frac = 1.0
        trackX = 164
        trackW = r.w - 164 - 132
        rg.appendChild(uiRound(trackX, (r.h - 8) \ 2, trackW, 8, 4, "0xFFFFFF29"))
        thumbCx = trackX + int(frac * trackW)
        thumbCol = "0xFFFFFFFF"
        if m.eqPrefs.eq_enabled then thumbCol = m.theme.accent_light
        parts.thumb = uiRound(thumbCx - 14, (r.h - 28) \ 2, 28, 28, 14, thumbCol)
        rg.appendChild(parts.thumb)
        valCol = m.theme.text_secondary
        if m.eqPrefs.eq_enabled then valCol = "0xFFFFFFFF"
        parts.detail = uiLabel(r.value, r.w - 124, 0, 112, r.h, 12, "regular", valCol, "right")
        rg.appendChild(parts.detail)
    else if kind = "volume"
        ' the slider with its mark at 100, a line of words
        ' under it. what moves is painted by paintVolumeParts,
        ' a press never rebuilds the sheet
        parts.bg = uiRound(0, 0, r.w, r.h, 20, "0xFFFFFF00")
        rg.appendChild(parts.bg)
        parts.ring = uiRing(0, 0, r.w, r.h, 20, 3, "0xFFFFFFE0")
        parts.ring.visible = false
        rg.appendChild(parts.ring)
        parts.icon = uiIcon("volume_up", 24, 14, 40, "0xFFFFFFE6")
        rg.appendChild(parts.icon)
        parts.label = uiLabel(r.label, 88, 14, 126, 40, 14.5, "semibold", "0xFFFFFFFF", "left")
        rg.appendChild(parts.label)
        parts.trackX = 216
        parts.trackW = r.w - 216 - 148
        rg.appendChild(uiRound(parts.trackX, 30, parts.trackW, 8, 4, "0xFFFFFF29"))
        parts.fill = uiRound(parts.trackX, 30, parts.trackW, 8, 4, m.theme.accent_light)
        rg.appendChild(parts.fill)
        parts.over = uiRound(parts.trackX, 30, parts.trackW, 8, 4, "0xF5B942FF")
        rg.appendChild(parts.over)
        rg.appendChild(uiRect(parts.trackX + (parts.trackW * 2) \ 3 - 1, 22, 2, 24, "0xFFFFFF66"))
        parts.thumb = uiRound(0, 20, 28, 28, 14, "0xFFFFFFFF")
        rg.appendChild(parts.thumb)
        parts.detail = uiLabel("", r.w - 136, 14, 112, 40, 14.5, "bold", "0xFFFFFFFF", "right")
        rg.appendChild(parts.detail)
        parts.words = uiLabel("", 88, 58, r.w - 112, 28, 12, "regular", m.theme.text_secondary, "left")
        rg.appendChild(parts.words)
        paintVolumeParts(parts)
    else if kind = "eqtoggle"
        ' the header switch: a 52 dp track, the thumb at
        ' the state's end
        parts.bg = uiRound(0, 8, 104, 48, 24, "0xFFFFFF29")
        rg.appendChild(parts.bg)
        parts.ring = uiRing(-4, 4, 112, 56, 28, 5, "0xFFFFFFFF")
        parts.ring.visible = false
        rg.appendChild(parts.ring)
        thumbX = 8
        if m.eqPrefs.eq_enabled then thumbX = 60
        parts.thumb = uiRound(thumbX, 14, 36, 36, 18, "0xFFFFFFFF")
        rg.appendChild(parts.thumb)
        parts.label = invalid
        parts.detail = invalid
    else if kind = "eqreset" or kind = "delayreset"
        parts.bg = uiRound(0, 0, r.w, r.h, 20, "0xFFFFFF00")
        rg.appendChild(parts.bg)
        parts.ring = invalid
        parts.label = uiLabel(r.label, 28, 0, r.w - 56, r.h, 14, "medium", m.theme.accent_light, "left")
        rg.appendChild(parts.label)
        parts.detail = invalid
    else if kind = "plist-item"
        ' a playlist row (AddToPlaylistSheet): the name
        ' and its track count, the round add / check
        ' button at the right edge. An added row rests
        ' on the accent wash with the accent ring; the
        ' style pass owns the colours.
        if r.added = true
            parts.bg = uiRound(0, 0, r.w, r.h, 24, thAlpha(m.theme.accent, "29"))
            rg.appendChild(parts.bg)
            parts.ring = uiRing(0, 0, r.w, r.h, 24, 2, m.theme.accent)
            rg.appendChild(parts.ring)
        else
            parts.bg = uiRound(0, 0, r.w, r.h, 24, m.theme.card)
            rg.appendChild(parts.bg)
            parts.ring = uiRing(0, 0, r.w, r.h, 24, 2, "0xFFFFFF14")
            rg.appendChild(parts.ring)
        end if
        parts.label = uiLabel(r.label, 28, 16, r.w - 140, 34, 15, "semibold", "0xFFFFFFFF", "left")
        rg.appendChild(parts.label)
        parts.detail = uiLabel(r.value, 28, 54, r.w - 140, 28, 12, "regular", m.theme.text_secondary, "left")
        rg.appendChild(parts.detail)
        circX = r.w - 28 - 56
        circY = (r.h - 56) \ 2
        if r.added = true
            parts.circle = uiRound(circX, circY, 56, 56, 28, m.theme.accent)
            rg.appendChild(parts.circle)
            parts.icon = uiIcon("check", circX + 10, circY + 10, 36, "0x000000FF")
            rg.appendChild(parts.icon)
        else
            parts.circle = uiRound(circX, circY, 56, 56, 28, "0xFFFFFF14")
            rg.appendChild(parts.circle)
            parts.icon = uiIcon("add", circX + 10, circY + 10, 36, "0xFFFFFFFF")
            rg.appendChild(parts.icon)
        end if
    else if kind = "info-row"
        ' an info row (ItemInfoSheet's InfoRow): the
        ' label at its fixed 140 dp, the value beside
        ' it, the copy glyph at the right edge when the
        ' row copies. DIVERGENCE (marked, the Detail
        ' build's): Roku has no clipboard, so the glyph
        ' shows but a press copies nothing.
        parts.bg = uiRound(0, 0, r.w, r.h, 20, "0xFFFFFF09")
        rg.appendChild(parts.bg)
        parts.ring = uiRing(0, 0, r.w, r.h, 20, 2, "0xFFFFFF00")
        rg.appendChild(parts.ring)
        parts.label = uiLabel(r.label, 24, 0, 256, r.h, 12.5, "regular", m.theme.text_secondary, "left")
        rg.appendChild(parts.label)
        vsp = 13.5
        if r.mono = true then vsp = 12
        parts.detail = uiLabel(r.value, 304, 0, r.w - 304 - 88, r.h, vsp, "regular", "0xFFFFFFFF", "left")
        rg.appendChild(parts.detail)
        parts.icon = invalid
        if r.canCopy = true
            parts.icon = uiIcon("content_copy", r.w - 64, (r.h - 36) \ 2, 36, m.theme.text_secondary)
            rg.appendChild(parts.icon)
        end if
    else if kind = "info-watched"
        ' the watched pill (TvAwareOutlinedButton):
        ' hugs its words at the row's left edge
        pw = uiTextWidth(r.label, 13.5, "semibold") + 116
        parts.bg = uiRound(0, 6, pw, 64, 32, "0xFFFFFF0F")
        rg.appendChild(parts.bg)
        parts.ring = uiRing(0, 6, pw, 64, 32, 2, "0xFFFFFF40")
        rg.appendChild(parts.ring)
        ic = "visibility"
        if r.sel then ic = "check_circle"
        parts.icon = uiIcon(ic, 28, 22, 32, "0xFFFFFFFF")
        rg.appendChild(parts.icon)
        parts.label = uiLabel(r.label, 72, 6, pw - 88, 64, 13.5, "semibold", "0xFFFFFFFF", "left")
        rg.appendChild(parts.label)
        parts.detail = invalid
        parts.pillW = pw
    else if kind = "info-retry"
        parts.bg = uiRound(0, 0, r.w, r.h, 20, "0xFFFFFF00")
        rg.appendChild(parts.bg)
        parts.ring = invalid
        parts.label = uiLabel(r.label, 28, 0, r.w - 56, r.h, 14, "medium", m.theme.accent_light, "left")
        rg.appendChild(parts.label)
        parts.detail = invalid
    else if kind = "tabs"
        ' the sheet's header toggle: two text segments,
        ' the current one filled (Android's two
        ' TextButtons, the active in accent bold)
        parts.segA = uiGroup(0, 4)
        parts.segABg = uiRound(0, 0, 200, 48, 16, "0xFFFFFF0D")
        parts.segA.appendChild(parts.segABg)
        parts.segALabel = uiLabel("Tracks", 0, 0, 200, 48, 14, "medium", m.theme.text_soft, "center")
        parts.segA.appendChild(parts.segALabel)
        rg.appendChild(parts.segA)
        parts.segB = uiGroup(216, 4)
        parts.segBBg = uiRound(0, 0, 280, 48, 16, "0xFFFFFF0D")
        parts.segB.appendChild(parts.segBBg)
        parts.segBLabel = uiLabel("Find Subtitles", 0, 0, 280, 48, 14, "medium", m.theme.text_soft, "center")
        parts.segB.appendChild(parts.segBLabel)
        rg.appendChild(parts.segB)
        parts.bg = invalid
        parts.ring = invalid
        parts.label = invalid
        parts.detail = invalid
    else if kind = "delaypills"
        ' SubtitleDelayControl's four step pills on one
        ' row: -1 s / Show earlier / Show later / +1 s —
        ' text-hugging, the sub-focused one filled
        labels = ["-1 s", "Show earlier", "Show later", "+1 s"]
        parts.pills = []
        px = 0
        for pi = 0 to 3
            pw = uiTextWidth(labels[pi], 12.5, "medium") + 52
            pg = uiGroup(px, 4)
            pbg = uiRound(0, 0, pw, 48, 16, "0xFFFFFF0D")
            pg.appendChild(pbg)
            plab = uiLabel(labels[pi], 0, 0, pw, 48, 12.5, "medium", m.theme.text_soft, "center")
            pg.appendChild(plab)
            rg.appendChild(pg)
            parts.pills.Push({ bg: pbg, label: plab })
            px = px + pw + 14
        end for
        parts.bg = invalid
        parts.ring = invalid
        parts.label = invalid
        parts.detail = invalid
    else if kind = "candidate"
        ' a search result (CandidateRow): the title in
        ' white semibold, the meta line under it, a
        ' download glyph at the end; a hash match takes
        ' the accent border (the style pass keeps it)
        parts.bg = uiRound(0, 0, r.w, r.h, 20, "0xFFFFFF0A")
        rg.appendChild(parts.bg)
        ringCol = "0xFFFFFF14"
        if r.cand.hashMatch then ringCol = thAlpha(m.theme.accent, "80")
        parts.ring = uiRing(0, 0, r.w, r.h, 20, 2, ringCol)
        rg.appendChild(parts.ring)
        parts.label = uiLabel(r.label, 28, 14, r.w - 140, 30, 13, "semibold", "0xFFFFFFFF", "left")
        rg.appendChild(parts.label)
        metaCol = m.theme.text_secondary
        if r.cand.hashMatch then metaCol = m.theme.accent_light
        parts.detail = uiLabel(r.value, 28, 48, r.w - 140, 26, 11.5, "regular", metaCol, "left")
        rg.appendChild(parts.detail)
        parts.icon = uiIcon("download", r.w - 84, (r.h - 40) \ 2, 40, "0xFFFFFFE6")
        rg.appendChild(parts.icon)
    else if kind = "ai"
        ' the AI card (AiSubtitleRow): a surface card —
        ' the sparkle, the title and its line, the pill;
        ' a running job's progress under them, then the
        ' problem and message lines when they exist
        parts.bg = uiRound(0, 0, r.w, r.h, 20, "0xFFFFFF0A")
        rg.appendChild(parts.bg)
        parts.ring = uiRing(0, 0, r.w, r.h, 20, 2, "0xFFFFFF14")
        rg.appendChild(parts.ring)
        parts.icon = uiIcon("auto_awesome", 24, 26, 40, m.theme.accent_light)
        rg.appendChild(parts.icon)
        textW = r.w - 112
        if r.pill <> "" then textW = r.w - 112 - 172
        parts.label = uiLabel(r.label, 88, 16, textW, 30, 14, "semibold", "0xFFFFFFFF", "left")
        rg.appendChild(parts.label)
        parts.detail = uiLabel(r.value, 88, 50, textW, 26, 12, "regular", m.theme.text_secondary, "left")
        rg.appendChild(parts.detail)
        parts.pillBg = invalid
        parts.pillLabel = invalid
        if r.pill <> ""
            pw = uiTextWidth(r.pill, 12.5, "bold") + 56
            parts.pillBg = uiRound(r.w - 28 - pw, 22, pw, 48, 16, thAlpha(m.theme.accent, "38"))
            rg.appendChild(parts.pillBg)
            parts.pillLabel = uiLabel(r.pill, r.w - 28 - pw, 22, pw, 48, 12.5, "bold", m.theme.accent_light, "center")
            rg.appendChild(parts.pillLabel)
        end if
        parts.progFill = invalid
        if r.progress >= 0
            rg.appendChild(uiRound(88, 80, textW, 6, 3, "0xFFFFFF29"))
            fw = int(textW * r.progress / 100.0)
            if fw < 6 then fw = 6
            parts.progFill = uiRound(88, 80, fw, 6, 3, m.theme.accent)
            rg.appendChild(parts.progFill)
        end if
        ly = 92
        if r.problem <> ""
            rg.appendChild(uiParagraph(r.problem, 28, ly + 4, r.w - 56, 12.5, 16, 6, "regular", m.theme.accent_light))
            ly = ly + 8 + 26 * vmWrapLines(r.problem, 712, 12.5, "regular", 6)
        end if
        if r.message <> ""
            rg.appendChild(uiParagraph(r.message, 28, ly + 4, r.w - 56, 12.5, 16, 6, "regular", m.theme.text_soft))
        end if
    end if
    group.appendChild(rg)
    m.panelNodes.Push({ node: rg, row: r, idx: idx, parts: parts })
end sub

' the volume row's moving parts, in place
sub paintVolume()
    for each e in m.panelNodes
        if e.row.kind = "volume" then paintVolumeParts(e.parts)
    end for
    ' the equalizer's sheet says what becomes of a pick
    if m.panel = "eq" and m.eqLine <> invalid then m.eqLine.text = volSoundNote(m.vol, m.cur, m.playing)
end sub

sub paintVolumeParts(p as object)
    percent = volShown(m.vol)
    upTo = percent
    if upTo > 100 then upTo = 100
    full = p.trackW
    p.fill.width = (full * upTo) \ 150
    p.fill.visible = percent > 0
    ' louder than the file is its own colour
    p.over.visible = percent > 100
    p.over.translation = [p.trackX + (full * 100) \ 150, 30]
    p.over.width = (full * (percent - upTo)) \ 150
    p.thumb.translation = [p.trackX + (full * percent) \ 150 - 14, 20]
    icon = "volume_up"
    if percent = 0 then icon = "volume_off"
    p.icon.uri = "pkg:/images/icons/" + icon + ".png"
    p.detail.text = volLabel(percent)
    p.words.text = volNote(m.vol, m.cur, m.playing)
end sub

' The sheets' style pass. Focus is Android's TV look:
' option rows and More rows fill white with dark content
' (tvFocusFill); a selected row at rest keeps the
' accent 0.18 fill + 0.55 border with white bold words;
' an unselected row rests at white 0.04 with the Line
' border. Chips follow SmartChip; a focused band row
' takes the focus wash (DIVERGENCE, marked: Android's
' slider focus rides the thumb — the port rings the row
' so the adjustable band reads at a distance).
sub stylePanelNodes()
    for each e in m.panelNodes
        focused = (e.idx = m.panelIdx)
        r = e.row
        p = e.parts
        if r.kind = "audio" or r.kind = "sub" or r.kind = "quality" or r.kind = "version" or r.kind = "ssub" or r.kind = "brightness" or r.kind = "eqlevel" or r.kind = "evensound" or r.kind = "clearvoices"
            if focused
                uiTint(p.bg, "0xFFFFFFFF")
                p.ring.visible = false
                p.label.color = "0x0B0D14FF"
                if p.detail <> invalid then p.detail.color = "0x0B0D14FF"
            else if r.sel
                uiTint(p.bg, thAlpha(m.theme.accent, "2E"))
                p.ring.visible = true
                uiTint(p.ring, thAlpha(m.theme.accent, "8C"))
                p.label.color = "0xFFFFFFFF"
                if p.detail <> invalid then p.detail.color = m.theme.text_secondary
            else
                uiTint(p.bg, "0xFFFFFF0A")
                p.ring.visible = true
                uiTint(p.ring, "0xFFFFFF14")
                p.label.color = m.theme.text_soft
                if p.detail <> invalid then p.detail.color = m.theme.text_secondary
            end if
            ' the label's weight follows the state (a fresh
            ' font, the way uiLabel builds them)
            wt = "medium"
            if focused or r.sel then wt = "bold"
            p.label.font = uiFont(14, wt)
        else if left(r.kind, 5) = "more-"
            if focused
                uiTint(p.bg, "0xFFFFFFFF")
                uiTint(p.icon, "0x0B0D14FF")
                if p.tick <> invalid then uiTint(p.tick, "0x0B0D14FF")
                p.label.color = "0x0B0D14FF"
                if p.detail <> invalid then p.detail.color = "0x0B0D14FF"
            else
                uiTint(p.bg, "0xFFFFFF00")
                uiTint(p.icon, "0xFFFFFFE6")
                if p.tick <> invalid then uiTint(p.tick, "0xFFFFFFE6")
                p.label.color = "0xFFFFFFFF"
                if p.detail <> invalid then p.detail.color = "0xFFFFFF8C"
            end if
        else if r.kind = "plist-item"
            if focused and not r.sel
                uiTint(p.bg, "0xFFFFFFFF")
                uiTint(p.ring, "0xFFFFFFFF")
                p.label.color = "0x0B0D14FF"
                p.detail.color = "0x0B0D14FF"
            else if r.sel
                ' an added row stays on its accent wash,
                ' focused or not (Android disables it)
                uiTint(p.bg, thAlpha(m.theme.accent, "29"))
                uiTint(p.ring, m.theme.accent)
                p.label.color = "0xFFFFFFFF"
                p.detail.color = m.theme.text_secondary
            else
                uiTint(p.bg, m.theme.card)
                uiTint(p.ring, "0xFFFFFF14")
                p.label.color = "0xFFFFFFFF"
                p.detail.color = m.theme.text_secondary
            end if
        else if r.kind = "info-row"
            if focused
                uiTint(p.ring, "0xFFFFFFFF")
            else
                uiTint(p.ring, "0xFFFFFF00")
            end if
        else if r.kind = "info-watched"
            if r.sel
                ' watched: the accent wash + accent ring
                uiTint(p.bg, thAlpha(m.theme.accent, "38"))
                p.ring.visible = true
                uiTint(p.ring, m.theme.accent)
                uiTint(p.icon, "0xFFFFFFFF")
                p.label.color = "0xFFFFFFFF"
            else if focused
                uiTint(p.bg, "0xFFFFFFFF")
                p.ring.visible = false
                uiTint(p.icon, "0x0B0D14FF")
                p.label.color = "0x0B0D14FF"
            else
                uiTint(p.bg, "0xFFFFFF0F")
                p.ring.visible = true
                uiTint(p.ring, "0xFFFFFF40")
                uiTint(p.icon, "0xFFFFFFFF")
                p.label.color = "0xFFFFFFFF"
            end if
        else if r.kind = "info-retry"
            if focused
                uiTint(p.bg, "0xFFFFFFFF")
                p.label.color = "0x0B0D14FF"
            else
                uiTint(p.bg, "0xFFFFFF00")
                p.label.color = m.theme.accent_light
            end if
        else if r.kind = "eqpreset" or r.kind = "langchip"
            if focused
                uiTint(p.bg, "0xFFFFFFFF")
                p.ring.visible = false
                p.label.color = "0x0B0D14FF"
                p.label.font = uiFont(12.5, "bold")
            else if r.sel
                uiTint(p.bg, thAlpha(m.theme.accent, "38"))
                p.ring.visible = true
                uiTint(p.ring, thAlpha(m.theme.accent, "A6"))
                p.label.color = "0xFFFFFFFF"
                p.label.font = uiFont(12.5, "bold")
            else
                uiTint(p.bg, "0xFFFFFF0D")
                p.ring.visible = true
                uiTint(p.ring, "0xFFFFFF14")
                p.label.color = m.theme.text_soft
                p.label.font = uiFont(12.5, "medium")
            end if
        else if r.kind = "eqband" or r.kind = "volume"
            if focused
                uiTint(p.bg, "0xFFFFFF1A")
                p.ring.visible = true
            else
                uiTint(p.bg, "0xFFFFFF00")
                p.ring.visible = false
            end if
        else if r.kind = "eqtoggle"
            if m.eqPrefs <> invalid and m.eqPrefs.eq_enabled
                uiTint(p.bg, m.theme.accent)
                p.thumb.translation = [60, 14]
            else
                uiTint(p.bg, "0xFFFFFF29")
                p.thumb.translation = [8, 14]
            end if
            p.ring.visible = focused
        else if r.kind = "eqreset" or r.kind = "delayreset"
            if focused
                uiTint(p.bg, "0xFFFFFFFF")
                p.label.color = "0x0B0D14FF"
            else
                uiTint(p.bg, "0xFFFFFF00")
                p.label.color = m.theme.accent_light
            end if
        else if r.kind = "tabs"
            ' the current tab reads selected (accent fill
            ' + bold white); the sub-focused segment takes
            ' the focus fill when the row holds focus
            ssStyleTabSeg(p.segABg, p.segALabel, m.panelTab = "tracks", focused and m.panelSubIdx = 0)
            ssStyleTabSeg(p.segBBg, p.segBLabel, m.panelTab = "search", focused and m.panelSubIdx = 1)
        else if r.kind = "delaypills"
            for pi = 0 to p.pills.Count() - 1
                pill = p.pills[pi]
                if focused and m.panelSubIdx = pi
                    uiTint(pill.bg, "0xFFFFFFFF")
                    pill.label.color = "0x0B0D14FF"
                    pill.label.font = uiFont(12.5, "bold")
                else
                    uiTint(pill.bg, "0xFFFFFF0D")
                    pill.label.color = m.theme.text_soft
                    pill.label.font = uiFont(12.5, "medium")
                end if
            end for
        else if r.kind = "candidate"
            if focused
                uiTint(p.bg, "0xFFFFFFFF")
                p.ring.visible = false
                p.label.color = "0x0B0D14FF"
                p.detail.color = "0x0B0D14FF"
                uiTint(p.icon, "0x0B0D14FF")
            else
                uiTint(p.bg, "0xFFFFFF0A")
                p.ring.visible = true
                if r.cand.hashMatch
                    uiTint(p.ring, thAlpha(m.theme.accent, "80"))
                else
                    uiTint(p.ring, "0xFFFFFF14")
                end if
                p.label.color = "0xFFFFFFFF"
                p.label.font = uiFont(13, "semibold")
                if r.cand.hashMatch
                    p.detail.color = m.theme.accent_light
                else
                    p.detail.color = m.theme.text_secondary
                end if
                uiTint(p.icon, "0xFFFFFFE6")
            end if
        else if r.kind = "ai"
            if focused
                uiTint(p.bg, "0xFFFFFFFF")
                p.ring.visible = false
                p.label.color = "0x0B0D14FF"
                p.detail.color = "0x0B0D14FF"
                uiTint(p.icon, "0x0B0D14FF")
            else
                uiTint(p.bg, "0xFFFFFF0A")
                p.ring.visible = true
                uiTint(p.ring, "0xFFFFFF14")
                p.label.color = "0xFFFFFFFF"
                p.detail.color = m.theme.text_secondary
                uiTint(p.icon, m.theme.accent_light)
            end if
        end if
    end for
end sub

' Back on the More panel after a sub-sheet: focus
' returns to the row that opened the sheet (Android's
' panel never leaves composition, so its focus never
' moves). openPanel landed on the first selectable
' row; put the saved one back — clamped into the
' rebuilt rows, walking to a selectable row if the
' saved one no longer is.
sub restoreMoreFocus()
    rows = m.panelRowsData
    n = rows.Count()
    if n = 0 then return
    idx = m.panelReturnIdx
    if idx < 0 then idx = 0
    if idx >= n then idx = n - 1
    if not panelSelectable(rows[idx].kind)
        found = -1
        for i = idx to n - 1
            if panelSelectable(rows[i].kind)
                found = i
                exit for
            end if
        end for
        if found < 0
            for i = 0 to idx
                if panelSelectable(rows[i].kind)
                    found = i
                    exit for
                end if
            end for
        end if
        if found < 0 then return
        idx = found
    end if
    if idx = m.panelIdx then return
    m.panelIdx = idx
    paintPanel()
end sub

' one segment of the tracks sheet's tab toggle: the
' sub-focused segment takes the focus fill, the
' current tab keeps the accent selection, the other
' rests quiet
sub ssStyleTabSeg(bg as object, lbl as object, current as boolean, hot as boolean)
    if hot
        uiTint(bg, "0xFFFFFFFF")
        lbl.color = "0x0B0D14FF"
        lbl.font = uiFont(14, "bold")
    else if current
        uiTint(bg, thAlpha(m.theme.accent, "38"))
        lbl.color = "0xFFFFFFFF"
        lbl.font = uiFont(14, "bold")
    else
        uiTint(bg, "0xFFFFFF0D")
        lbl.color = m.theme.text_soft
        lbl.font = uiFont(14, "medium")
    end if
end sub

sub focusPanelRow(idx as integer)
    for each e in m.panelNodes
        if e.idx = idx
            e.node.setFocus(true)
            exit for
        end if
    end for
end sub

sub onPanelFocus()
    fc = m.panelRows.focusedChild
    if fc = invalid then return
    if m.panel = "" or m.panel = "chapters" then return
    for each e in m.panelNodes
        if fc.isSameNode(e.node)
            if m.panelIdx <> e.idx
                m.panelIdx = e.idx
                stylePanelNodes()
            end if
            return
        end if
    end for
end sub

' ------------------------------------------------------------ chapters sheet
'
' The overlay's chapter sheet (ChaptersUi's ChaptersSheet):
' a bottom sheet on panel-solid, "Chapters" at 20 sp,
' cards 260 dp wide — the 16:9 thumb on a 12 dp radius,
' the start-time chip at its bottom left (black 0.66,
' 11 sp bold), the "N. Title" line under it (AccentLight
' + bold on the playing chapter, white semibold else).
' The playing card rings in the accent (2 dp), the
' focused card in white (3 dp). The cards are real
' focusables. A press seeks and dismisses.

sub paintChapters()
    group = m.chapGroup
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    m.chapNodes = []
    if m.chapters.Count() = 0
        m.chapGroup.visible = false
        return
    end if
    group.appendChild(uiRound(0, 598, 1920, 530, 56, m.theme.panel_solid))
    group.appendChild(uiLabel("Chapters", 80, 626, 400, 44, 20, "bold", "0xFFFFFFFF", "left"))
    curIdx = pbChapterIndexAt(m.chapters, m.posMs)
    first = m.chapIdx - 2
    if first < 0 then first = 0
    maxFirst = m.chapters.Count() - 3
    if maxFirst < 0 then maxFirst = 0
    if first > maxFirst then first = maxFirst
    for i = first to m.chapters.Count() - 1
        cx = 80 + (i - first) * 548
        if cx >= 1920 then exit for
        c = m.chapters[i]
        card = uiGroup(cx, 694)
        card.focusable = true
        if c.thumb <> ""
            art = uiArt(c.thumb, 0, 0, 520, 292, 24, m.theme.card)
            card.appendChild(art.group)
        else
            card.appendChild(uiRound(0, 0, 520, 292, 24, m.theme.card))
            card.appendChild(uiIcon("movie", 220, 106, 80, "0xFFFFFF59"))
        end if
        t = vdClock(c.startMs)
        tw = uiTextWidth(t, 11, "bold") + 24
        card.appendChild(uiRound(12, 248, tw, 32, 12, "0x000000A8"))
        card.appendChild(uiLabel(t, 12, 248, tw, 32, 11, "bold", "0xFFFFFFFF", "center"))
        ' two rings: the playing chapter's 2 dp accent and
        ' the focused card's 3 dp white (the focus wins)
        ringCur = uiRing(-2, -2, 524, 296, 24, 4, m.theme.accent)
        ringCur.visible = (i = curIdx and i <> m.chapIdx)
        card.appendChild(ringCur)
        ringFoc = uiRing(-3, -3, 526, 298, 24, 6, "0xFFFFFFFF")
        ringFoc.visible = (i = m.chapIdx)
        card.appendChild(ringFoc)
        col = "0xFFFFFFFF"
        wt = "semibold"
        if i = curIdx
            col = m.theme.accent_light
            wt = "bold"
        end if
        titleLbl = uiLabel(iplIntStr(i + 1) + ". " + c.title, 0, 304, 520, 26, 12.5, wt, col, "left")
        card.appendChild(titleLbl)
        group.appendChild(card)
        m.chapNodes.Push({ node: card, ringFoc: ringFoc, ringCur: ringCur, label: titleLbl, idx: i })
    end for
    focusChapCard(m.chapIdx)
end sub

sub styleChapCards()
    curIdx = pbChapterIndexAt(m.chapters, m.posMs)
    for each e in m.chapNodes
        e.ringFoc.visible = (e.idx = m.chapIdx)
        e.ringCur.visible = (e.idx = curIdx and e.idx <> m.chapIdx)
        if e.idx = curIdx
            e.label.color = m.theme.accent_light
            e.label.font = uiFont(12.5, "bold")
        else
            e.label.color = "0xFFFFFFFF"
            e.label.font = uiFont(12.5, "semibold")
        end if
    end for
end sub

sub focusChapCard(idx as integer)
    for each e in m.chapNodes
        if e.idx = idx
            e.node.setFocus(true)
            exit for
        end if
    end for
end sub

sub onChapFocus()
    fc = m.chapGroup.focusedChild
    if fc = invalid then return
    for each e in m.chapNodes
        if fc.isSameNode(e.node)
            if m.chapIdx <> e.idx
                m.chapIdx = e.idx
                styleChapCards()
            end if
            return
        end if
    end for
end sub

sub chapMove(delta as integer)
    n = m.chapters.Count()
    if n = 0 then return
    idx = m.chapIdx + delta
    if idx < 0 then idx = 0
    if idx > n - 1 then idx = n - 1
    m.chapIdx = idx
    paintChapters()
end sub

sub chapActivate()
    if m.chapIdx < 0 or m.chapIdx >= m.chapters.Count() then return
    target = m.chapters[m.chapIdx].startMs
    closePanel()
    seekToMs(target)
end sub

' ------------------------------------------------------------ the video More panel
'
' TvPlayerMorePanel (TvPlayerMorePanel.kt): not a list of
' actions — the panel that covers the picture's lower
' part while a movie or episode plays: a full-frame
' gradient scrim (transparent at the top, black 0.70 at
' 30%, 0.93 at 45%, 0.97 at the bottom; baked as
' grad_vmpanel), then a scrolling column of sections in
' the overlay's order — the season's episodes, Versions,
' About, Chapters, Marks, Comments — each a header and a
' rail of cards, inset 78 dp at the left, the column's
' window running from y367 to the frame's bottom edge.
' It opens on Down off the action bar (the overlay opens
' it when focus lands on the peek row under the buttons;
' the port paints that pill in paintVideoTransport and
' opens the panel on the same Down), closes on Back or
' on Up from its top row, and while it is open the deck
' sits faded out (180 ms) and the HUD auto-hide is
' suspended. The column paints at 0.6 until its data
' lands, then fades to 1 over 220 ms (the overlay's
' shown alpha). Focus is real, per the sheets' pattern:
' focusable card groups, a focusedChild sync, focus
' restored to play/pause on close before the deck fades
' back. First focus: the current episode's card (the
' rail starts one card before it), else the About block.
'
' Cast + Related (ported with the mini-player build's
' park + navigate path): after Comments, Android's
' order — the Cast shelf (TvDetailCastShelf over the
' detail's cast, take 18) and the Related rails
' (MorePanelRelated: the owned discovery rails cut to
' >= 2 owned, then the More Like This shelf). Their
' picks ride the same onOpen Android wires
' (PlayerShell.kt:1209-1212): set navigateRequest and
' the shell parks this session (which closes the
' panel on the way through enterPark) and pushes the
' target page — a cast member to their person page
' (a member with no TMDB id is a no-op, Android's
' tmdbId?.let), a rail/similar card to its Detail
' page, an unowned similar title to the unowned-title
' page. The rails' data rides the panel's own load:
' the extras fetch joins loadMorePanel's set (and
' gates readiness like Android's), and the rails'
' catalog / collections / featured-person fetches run
' off the detail landing, the catalog decoded on the
' shared CatalogDecodeTask (the render thread's
' watchdog is why DetailScreen decodes off-thread
' too). One nuance: Android re-runs its rails effect
' per input, the port builds them once when every
' input has landed; the inputs are all fetch-final,
' so the built set is the same.
' Marks nuance: Android hides the add-a-mark card from
' guests (canMark); the player receives no guest flag,
' so the card always shows and a guest's POST simply
' fails server-side, like every other best-effort
' player call.

function vmCanOpen() as boolean
    ' parked (mini player session): the panel never opens
    ' under browsing — onKeyEvent already routes parked
    ' keys to parkKey, this keeps the guard local too
    ' (merge-resolution addition, video-more x mini-player)
    if m.parked then return false
    if m.cur = invalid then return false
    if m.cur.itemType <> "movie" and m.cur.itemType <> "episode" then return false
    ' a live-guide movie is still guide playback: the
    ' overlay's Down-to-open lives in the non-guide
    ' overlay, so the panel stays shut for it
    if m.cur.isLiveGuide then return false
    ' the overlay's re-open debounce: 700 ms after a close
    if psNowMs() - m.vmClosedAtMs <= 700& then return false
    return true
end function

sub openVmPanel()
    item = m.cur
    m.vm = {
        seq: m.attempt,
        status: "loading",
        itemType: item.itemType,
        itemId: item.itemId,
        parentId: item.parentId,
        title: "",
        meta: "",
        overview: "",
        showId: 0,
        showTitle: "",
        ctxSeason: 0,
        ctxEpisode: 0,
        season: invalid,
        ep: invalid,
        seasonTitle: "",
        detailOk: false,
        notesDone: false,
        notes: [],
        notesLoaded: false,
        markSaved: "",
        markAtMs: 0&,
        justLoaded: false,
        detail: invalid,
        kind2: "",
        selfId: 0,
        extras: invalid,
        extrasDone: false,
        catalog: invalid,
        catalogReady: false,
        collections: invalid,
        collLanded: false,
        people: {},
        discPending: 0,
        discStarted: false,
        discBuilt: false,
        rails: [],
        similarCards: []
    }
    m.vmFocus = { section: 0, card: 0 }
    m.vmCardIdx = {}
    m.vmRail = {}
    m.vmKinds = []
    m.vmScroll = 0
    while m.vmScrim.getChildCount() > 0
        m.vmScrim.removeChildIndex(0)
    end while
    m.vmScrim.appendChild(uiGradient("grad_vmpanel", 0, 0, 1920, 1080, "0x000000FF"))
    m.vmGroup.visible = true
    ' the deck leaves over 180 ms (the overlay's deckAlpha)
    anFade(m.hudGroup, 0.0, 180.0)
    if item.itemType = "movie"
        fireApi("vmdetail", "get", "/api/video/detail/movie/" + item.itemId, "", m.attempt)
        ' loadMorePanel's extras ride along from the
        ' start for a movie; an episode's extras are
        ' the SHOW's and fire when the context names it
        fireApi("vmextras", "get", "/api/video/detail/movie/" + item.itemId + "/extras", "", m.attempt)
    else
        fireApi("vmepctx", "get", "/api/player/episode/" + item.itemId + "/context", "", m.attempt)
    end if
    fireApi("vmnotes", "get", pbNotesPath(item.itemType, item.itemId), "", m.attempt)
    if not m.versionsLoaded and not m.versionsLoading
        m.versionsLoading = true
        fireApi("versions", "get", pbVersionsPath(item.itemType, item.itemId), "", m.attempt)
    end if
    paintVm()
end sub

' the panel's catalog decode dies with the panel, the
' item, or the player: stop the task and drop the
' handle (its done handler also drops a task it no
' longer tracks, this just doesn't wait for it)
sub dropVmDecodeTask()
    if m.vmDecodeTask <> invalid
        m.vmDecodeTask.control = "STOP"
        m.top.removeChild(m.vmDecodeTask)
        m.vmDecodeTask = invalid
    end if
end sub

sub closeVmPanel()
    dropVmDecodeTask()
    m.vm = invalid
    m.vmGroup.visible = false
    m.vmClosedAtMs = psNowMs()
    ' focus returns to play/pause before the panel goes
    ' (the overlay's onClose), the deck fades back over
    ' 180 ms and the auto-hide window restarts
    for i = 0 to m.btns.Count() - 1
        if m.btns[i].kind = "play" then m.btnIdx = i
    end for
    m.zone = "buttons"
    if m.hud
        anFade(m.hudGroup, 1.0, 180.0)
        paintTransport()
    end if
    m.top.setFocus(true)
    pokeHud()
end sub

' the panel's load settles: like loadMorePanel, the
' panel is ready only when the detail, its extras AND
' its notes have all resolved (a failed notes fetch
' resolves with whatever the panel already holds, a
' failed extras fetch with none — Android's catches);
' a detail failure fails the panel at once, notes or
' not
sub vmFinishLoad()
    vm = m.vm
    if vm = invalid or vm.status <> "loading" then return
    if vm.detailOk and vm.notesDone and vm.extrasDone
        vm.status = "ready"
        vm.justLoaded = true
        vmSetInitialFocus()
    end if
end sub

sub vmFailLoad()
    m.vm.status = "failed"
    m.vm.justLoaded = true
end sub

' seed the panel's notes from the detail payload's own
' notes when it carries them (MorePanelData.notes);
' the notes fetch overrides them when it lands, and a
' failed fetch leaves the seed in place
sub vmSeedNotes(data as dynamic)
    seed = pbVmEmbeddedNotes(data)
    if seed.found
        m.vm.notes = seed.notes
        m.vm.notesDone = true
        m.vm.notesLoaded = true
    end if
end sub

' an episode's show detail lands: find the season holding
' this episode (else the context's season) and the
' episode in it, then shape the About block the way
' loadMorePanel does (TvPlayerMorePanel.kt). Only an
' unparseable detail fails the panel: with no season
' located the About block still renders (the playing
' item's title, the show's overview), and with a season
' but no episode in it the rail renders and the About
' falls back the same way — loadMorePanel returns its
' data either way
sub vmFillShow(data as dynamic)
    vm = m.vm
    sd = vdParseShowDetail(data)
    if sd = invalid
        vmFailLoad()
        return
    end if
    vm.showId = sd.id
    vm.showTitle = sd.title
    season = invalid
    for each s in sd.seasons
        for each e in s.episodes
            if e.idStr = vm.itemId then season = s
        end for
    end for
    if season = invalid
        for each s in sd.seasons
            if s.seasonNumber = vm.ctxSeason then season = s
        end for
    end if
    ep = invalid
    if season <> invalid
        for each e in season.episodes
            if e.idStr = vm.itemId then ep = e
        end for
        vm.seasonTitle = season.title
        if vm.seasonTitle = "" then vm.seasonTitle = "Season " + iplIntStr(season.seasonNumber)
    end if
    vm.season = season
    vm.ep = ep
    if ep <> invalid
        vm.title = ep.title
        if vm.title = "" then vm.title = m.cur.title
        vm.meta = pbVmEpisodeMeta(ep, season.seasonNumber, ep.episodeNumber, sd.contentRating)
        ov = ep.overview
        if ov = "" then ov = sd.overview
        vm.overview = ov
    else
        vm.title = m.cur.title
        parts = []
        if season <> invalid
            epNum = ""
            if vm.ctxEpisode > 0 then epNum = iplIntStr(vm.ctxEpisode)
            parts.Push("S" + iplIntStr(season.seasonNumber) + " E" + epNum)
        end if
        if sd.contentRating <> "" then parts.Push(sd.contentRating)
        vm.meta = pbVmJoinMeta(parts)
        vm.overview = sd.overview
    end if
    ' the Cast shelf + Related rails read the SHOW's
    ' parsed detail (its cast, crew, network) — the
    ' panel's kind is "show" and its self the show,
    ' exactly loadMorePanel's episode assembly
    vm.detail = sd
    vm.kind2 = "show"
    vm.selfId = sd.id
    vmSeedNotes(data)
    vm.detailOk = true
    vmKickDiscovery()
end sub

' the Related rails' fetches, started off the
' detail's landing the way Android's rails effect
' keys off the panel data: the catalog, the
' collections, and one person fetch per featured
' person (rememberRelatedDiscoveryRails' parallel
' asyncs; the port's DetailScreen starts its person
' fetches only once the catalog lands — the panel
' fires all of them together, as Android does)
sub vmKickDiscovery()
    vm = m.vm
    if vm = invalid or vm.detail = invalid or vm.discStarted then return
    vm.discStarted = true
    fireApi("vmcatalog", "get", "/api/player/video-catalog", "", vm.seq)
    fireApi("vmcollections", "get", "/api/player/collections", "", vm.seq)
    for each f in pbVmFeaturedPeople(vm.detail)
        vm.discPending = vm.discPending + 1
        fireApi("vmperson:" + iplIntStr(f.tmdbId), "get", "/api/video/person/" + iplIntStr(f.tmdbId), "", vm.seq)
    end for
end sub

' the catalog decode runs on the shared task, never
' this thread (hmDecodeCatalog on a big library
' outlives the render watchdog — DetailScreen's
' contract, mirrored)
sub vmStartCatalogDecode(data as dynamic)
    task = CreateObject("roSGNode", "CatalogDecodeTask")
    if task = invalid
        ' no task node: decode here as the fallback
        ' (DetailScreen's own fallback), better than
        ' no rails at all
        m.vm.catalog = hmDecodeCatalog(data)
        m.vm.catalogReady = true
        vmTryDiscovery()
        return
    end if
    m.top.appendChild(task)
    m.vmDecodeTask = task
    task.observeField("done", "vmOnDecodeDone")
    task.catalogData = data
    task.control = "RUN"
end sub

sub vmOnDecodeDone(event as object)
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid then task = m.vmDecodeTask
    if task = invalid then return
    if not rkSameNode(task, m.vmDecodeTask)
        ' a superseded decode (the panel closed or
        ' the item moved on): drop it unapplied
        m.top.removeChild(task)
        return
    end if
    m.vmDecodeTask = invalid
    m.top.removeChild(task)
    if m.vm = invalid then return
    m.vm.catalog = task.catalogOut
    m.vm.catalogReady = true
    vmTryDiscovery()
end sub

' build the Related rails once every input has
' landed (detail + extras + catalog + collections +
' featured people): the owned cut of the shared
' discovery builder over the panel-normalized
' detail, plus the More Like This cards
sub vmTryDiscovery()
    vm = m.vm
    if vm = invalid or vm.discBuilt then return
    if vm.detail = invalid or not vm.extrasDone then return
    if not vm.catalogReady or not vm.collLanded then return
    if vm.discPending > 0 then return
    vm.discBuilt = true
    coll = invalid
    if vm.extras <> invalid and vm.extras.hasCollection then coll = vm.extras.collection
    rails = vdDiscoveryRails(vm.kind2, vm.selfId, pbVmPanelDetail(vm.detail, vm.kind2), coll, vm.catalog, vm.collections, vm.people, m.baseUrl)
    vm.rails = vdOwnedDiscoveryRails(rails)
    vm.similarCards = pbVmSimilarCards(vm.extras, vm.kind2, m.baseUrl)
    if vm.status = "ready" then paintVm()
end sub

' the sections in the overlay's order, with the geometry
' each rail paints at (dp x 2 throughout)
function vmSections() as object
    vm = m.vm
    secs = []
    if vm.itemType = "episode" and vm.season <> invalid and vm.season.episodes.Count() > 0
        cards = []
        cardH = 312
        for each e in vm.season.episodes
            still = ""
            if e.hasStill then still = hmEpisodeStill(m.baseUrl, e.id)
            cards.Push({ kind: "episode", ep: e, current: e.idStr = vm.itemId, owned: e.owned, still: still, label: iplIntStr(e.episodeNumber) + ". " + pbVmEpTitle(e), head: "", body: "" })
            if not e.owned then cardH = 340
        end for
        secs.Push({ kind: "episodes", header: vm.showTitle + " · " + vm.seasonTitle, cards: cards, cardW: 472, cardH: cardH, gap: 32 })
    end if
    if m.versionsLoaded and m.versions.Count() > 1
        playingFile = pbVmPlayingFile(m.versions, vm.itemId, playingCopy().part)
        heads = pbVmVersionHeads(m.versions, playingFile)
        cards = []
        for i = 0 to m.versions.Count() - 1
            v = m.versions[i]
            h = heads[i]
            cards.Push({ kind: "version", v: v, playing: h.playing, accent: h.accent, head: h.head, body: v.detail })
        end for
        secs.Push({ kind: "versions", header: "Versions", cards: cards, cardW: 560, cardH: 156, gap: 28 })
    end if
    sz = vmAboutSize()
    secs.Push({ kind: "about", header: "", cards: [{ kind: "about", h: sz.h, titleH: sz.titleH, head: "", body: "" }], cardW: 1190, cardH: sz.h, gap: 0 })
    railChapters = pbVmChaptersRail(m.chapters)
    if railChapters.Count() > 0
        cur = pbChapterIndexAt(railChapters, m.posMs)
        cards = []
        for i = 0 to railChapters.Count() - 1
            c = railChapters[i]
            t = c.title
            if t = "" then t = "Chapter " + iplIntStr(i + 1)
            cards.Push({ kind: "chapter", startMs: c.startMs, thumb: c.thumb, current: i = cur, label: iplIntStr(i + 1) + ". " + t, head: "", body: "" })
        end for
        secs.Push({ kind: "chapters", header: "Chapters", cards: cards, cardW: 480, cardH: 314, gap: 32 })
    end if
    if vm.notesLoaded
        cards = [{ kind: "addmark", head: "", body: "", accent: true }]
        comments = []
        for each n in vm.notes
            if n.atSec >= 0.0
                head = vdClock(pbLongOf(n.atSec * 1000.0))
                if n.profileName <> "" then head = head + "  ·  " + n.profileName
                body = n.body
                if body = "" then body = "Jump to this moment"
                cards.Push({ kind: "mark", atSec: n.atSec, head: head, body: body })
            else
                comments.Push(n)
            end if
        end for
        secs.Push({ kind: "marks", header: "Marks", cards: cards, cardW: 560, cardH: 156, gap: 28 })
        if comments.Count() > 0
            ccards = []
            for i = 0 to comments.Count() - 1
                if i >= 30 then exit for
                n = comments[i]
                head = n.profileName
                if head = "" then head = "Someone"
                ccards.Push({ kind: "comment", head: head, body: n.body })
            end for
            secs.Push({ kind: "comments", header: "Comments", cards: ccards, cardW: 560, cardH: 156, gap: 28 })
        end if
    end if
    ' Cast, then Related — Android's order after
    ' Comments (TvPlayerMorePanel.kt:458, :514). The
    ' cast rides the detail; the rails wait for the
    ' discovery build (vmTryDiscovery).
    if vm.detail <> invalid
        castCards = pbVmCastCards(vm.detail.cast, m.baseUrl)
        if castCards.Count() > 0
            castH = 216
            for each cc in castCards
                if cc.character <> "" then castH = 242
            end for
            secs.Push({ kind: "cast", key: "cast", header: "Cast", caption: "", captionColor: "", captionSize: 12.5, cards: castCards, cardW: 208, cardH: castH, gap: 28 })
        end if
    end if
    if vm.discBuilt
        for each rail in vm.rails
            secs.Push({ kind: "ownedrail", key: "rail-" + rail.key, header: rail.title, caption: vaultLibraryCaption(), captionColor: "0xFFFFFF85", captionSize: 12, cards: pbVmRailCards(rail), cardW: 252, cardH: 416, gap: 28 })
        end for
        if vm.similarCards.Count() > 0
            secs.Push({ kind: "similar", key: "similar", header: "More Like This", caption: "· Recommended & similar", captionColor: "0xFFFFFF8C", captionSize: 12.5, cards: vm.similarCards, cardW: 252, cardH: 416, gap: 28 })
        end if
    end if
    return secs
end function

' the About block's height: 10 dp padding around a title
' of up to 2 lines (28 sp line), the meta line and an
' overview of up to 5 lines (20 sp line), 6 dp gaps
function vmAboutSize() as object
    titleLines = vmWrapLines(m.vm.title, 1150, 22, "extrabold", 2)
    h = 20 + titleLines * 56
    if m.vm.meta <> "" then h = h + 12 + 34
    if m.vm.overview <> "" then h = h + 12 + vmWrapLines(m.vm.overview, 1150, 14, "regular", 5) * 40
    return { h: h + 20, titleH: titleLines * 56 }
end function

' how many lines text wraps to at a width (measured, the
' uiTextWidth way — never estimated from its length)
function vmWrapLines(text as string, w as integer, sp as float, weight as string, maxLines as integer) as integer
    if text = "" then return 0
    lines = 1
    cur = ""
    for each word in text.Split(" ")
        trial = word
        if cur <> "" then trial = cur + " " + word
        if cur = "" or uiTextWidth(trial, sp, weight) <= w
            cur = trial
        else
            lines = lines + 1
            if lines >= maxLines then return maxLines
            cur = word
        end if
    end for
    return lines
end function

' first focus when the data lands: the current episode's
' card (its rail seeded one card back, the overlay's
' startIndex - 1), else the About block
sub vmSetInitialFocus()
    secs = vmSections()
    m.vmRail = {}
    for si = 0 to secs.Count() - 1
        if secs[si].kind = "episodes"
            for ci = 0 to secs[si].cards.Count() - 1
                if secs[si].cards[ci].current
                    m.vmFocus = { section: si, card: ci }
                    m.vmCardIdx = {}
                    m.vmCardIdx[si.toStr()] = ci
                    back = (ci - 1) * (secs[si].cardW + secs[si].gap)
                    if back < 0 then back = 0
                    m.vmRail[si.toStr()] = back
                    return
                end if
            end for
        end if
    end for
    for si = 0 to secs.Count() - 1
        if secs[si].kind = "about"
            m.vmFocus = { section: si, card: 0 }
            m.vmCardIdx = {}
            return
        end if
    end for
    m.vmFocus = { section: 0, card: 0 }
    m.vmCardIdx = {}
end sub

function vmCardFor(si as integer) as integer
    k = si.toStr()
    if m.vmCardIdx.DoesExist(k) then return m.vmCardIdx[k]
    return 0
end function

' re-key an index-keyed map through a section remap
' (old index string -> new index), dropping entries
' whose section is gone
function vmRekey(map as object, remap as object) as object
    out = {}
    for each k in map
        if remap.DoesExist(k) then out[remap[k].toStr()] = map[k]
    end for
    return out
end function

' a rail's horizontal scroll: kept per section; the
' focused section's rail keeps its focused card inside
' the window (the cards run from x156 to the frame's
' right padding at 1840)
function vmRailScroll(sec as object, si as integer) as integer
    k = si.toStr()
    cur = 0
    if m.vmRail.DoesExist(k) then cur = m.vmRail[k]
    if si = m.vmFocus.section
        ci = vmCardFor(si)
        cardL = ci * (sec.cardW + sec.gap)
        cardR = cardL + sec.cardW
        if cardL - cur < 0 then cur = cardL
        if cardR - cur > 1684 then cur = cardR - 1684
        if cur < 0 then cur = 0
        m.vmRail[k] = cur
    end if
    return cur
end function

sub paintVm()
    vm = m.vm
    if vm = invalid then return
    content = m.vmContent
    while content.getChildCount() > 0
        content.removeChildIndex(0)
    end while
    m.vmNodes = []
    if vm.status <> "ready"
        ' before the data: the one line at the column's
        ' head, the column dimmed to 0.6 with it; a
        ' failure fades in the same way the data does
        text = "Loading…"
        if vm.status = "failed" then text = "Nothing more to show for this one."
        content.appendChild(uiLabel(text, 156, 0, 1400, 44, 15, "regular", "0xFFFFFFA6", "left"))
        content.translation = [0, 367]
        content.opacity = 0.6
        if vm.justLoaded
            vm.justLoaded = false
            anFade(content, 1.0, 220.0)
        end if
        return
    end if
    secs = vmSections()
    ' sections appear as their data lands (versions,
    ' chapters), which would shift a raw section
    ' index under the focus: keep the focus on its
    ' section identity across the rebuild instead —
    ' its kind, or its key where a kind repeats (the
    ' Related rails are all "ownedrail")
    if m.vmKinds.Count() > 0 and m.vmFocus.section < m.vmKinds.Count() and m.vmFocus.section < secs.Count()
        wantKind = m.vmKinds[m.vmFocus.section]
        if vmSectionKey(secs[m.vmFocus.section]) <> wantKind
            remap = {}
            for oi = 0 to m.vmKinds.Count() - 1
                for nj = 0 to secs.Count() - 1
                    if vmSectionKey(secs[nj]) = m.vmKinds[oi] then remap[oi.toStr()] = nj
                end for
            end for
            if remap.DoesExist(m.vmFocus.section.toStr())
                m.vmCardIdx = vmRekey(m.vmCardIdx, remap)
                m.vmRail = vmRekey(m.vmRail, remap)
                m.vmFocus.section = remap[m.vmFocus.section.toStr()]
            end if
        end if
    end if
    kinds = []
    for each s2 in secs
        kinds.Push(vmSectionKey(s2))
    end for
    m.vmKinds = kinds
    if m.vmFocus.section > secs.Count() - 1 then m.vmFocus.section = secs.Count() - 1
    if m.vmFocus.section < 0 then m.vmFocus.section = 0
    y = 0
    for si = 0 to secs.Count() - 1
        sec = secs[si]
        sec.y = y
        hdrH = 0
        if sec.header <> "" then hdrH = 64
        sec.cardsY = y + hdrH
        sec.h = hdrH + sec.cardH
        y = y + sec.h + 40
    end for
    contentH = y - 40
    fsec = secs[m.vmFocus.section]
    cardIdx = vmCardFor(m.vmFocus.section)
    if cardIdx > fsec.cards.Count() - 1 then cardIdx = fsec.cards.Count() - 1
    if cardIdx < 0 then cardIdx = 0
    m.vmFocus.card = cardIdx
    ' the column scrolls so the focused section sits in
    ' the window (44 dp of air above it, the overlay's
    ' row spec; the window is 66% of the frame from y367)
    if fsec.y - m.vmScroll < 88 then m.vmScroll = fsec.y - 88
    if fsec.y + fsec.h - m.vmScroll > 713 then m.vmScroll = fsec.y + fsec.h - 713
    if m.vmScroll < 0 then m.vmScroll = 0
    maxScroll = contentH - 713
    if maxScroll < 0 then maxScroll = 0
    if m.vmScroll > maxScroll then m.vmScroll = maxScroll
    content.translation = [0, 367 - m.vmScroll]
    for si = 0 to secs.Count() - 1
        sec = secs[si]
        if sec.header <> ""
            content.appendChild(uiLabel(sec.header, 156, sec.y, 1600, 44, 17, "bold", "0xFFFFFFFF", "left"))
            ' the two-tone headers (the owned rails'
            ' "· In Your Library", More Like This'
            ' "· Recommended & similar"): the caption
            ' rides 6 dp after the title, DetailScreen's
            ' dtSectionTitle placement
            if sec.DoesExist("caption") and sec.caption <> ""
                capX = 156 + uiTextWidth(sec.header, 17, "bold") + 12
                content.appendChild(uiLabel(sec.caption, capX, sec.y + 6, 900, 32, sec.captionSize, "regular", sec.captionColor, "left"))
            end if
        end if
        railScroll = vmRailScroll(sec, si)
        for ci = 0 to sec.cards.Count() - 1
            card = sec.cards[ci]
            focused = (si = m.vmFocus.section and ci = cardIdx)
            node = vmPaintCard(sec, card, 156 - railScroll + ci * (sec.cardW + sec.gap), sec.cardsY, focused)
            content.appendChild(node)
            m.vmNodes.Push({ node: node, section: si, card: ci })
        end for
    end for
    if vm.justLoaded
        vm.justLoaded = false
        content.opacity = 0.6
        anFade(content, 1.0, 220.0)
    else
        content.opacity = 1.0
    end if
    focusVmCard()
end sub

function vmPaintCard(sec as object, card as object, x as integer, y as integer, focused as boolean) as object
    if sec.kind = "episodes" then return vmPaintEpisodeCard(card, x, y, focused)
    if sec.kind = "chapters" then return vmPaintChapterCard(card, x, y, focused)
    if sec.kind = "about" then return vmPaintAboutCard(card, x, y, focused)
    if sec.kind = "cast" then return vmPaintCastCard(card, x, y, focused)
    if sec.kind = "ownedrail" then return vmPaintPosterCard(card, x, y, focused, false)
    if sec.kind = "similar" then return vmPaintPosterCard(card, x, y, focused, true)
    return vmPaintNoteCard(card, x, y, focused)
end function

' a section's stable identity across paintVm
' rebuilds: its kind, or its key when kinds repeat
function vmSectionKey(sec as object) as string
    if sec.DoesExist("key") then return sec.key
    return sec.kind
end function

' a cast card (TvDetailCastShelf): the round photo
' (86 dp), the name under it and the character under
' that when the payload names one; focus draws the
' white ring and the 1.06 scale Android tweens to
' (the panel paints end states — its other cards do
' the same). The geometry is DetailScreen's cast
' rail cell for cell — same shelf, same numbers.
function vmPaintCastCard(card as object, x as integer, y as integer, focused as boolean) as object
    g = uiGroup(x, y)
    g.focusable = true
    if card.photo <> ""
        art = uiArt(card.photo, 18, 0, 172, 172, 86, "")
        g.appendChild(art.group)
        ' a scaling group holding a MaskGroup rides
        ' at 0.99 (the device lesson)
        g.opacity = 0.99
    else
        g.appendChild(uiRound(18, 0, 172, 172, 80, "0xFFFFFF14"))
        g.appendChild(uiIcon("person", 62, 44, 84, "0xFFFFFF66"))
    end if
    if focused
        g.appendChild(uiRing(13, -5, 182, 182, 80, 5, "0xFFFFFFFF"))
        g.scale = [1.06, 1.06]
    end if
    g.scaleRotateCenter = [104, 86]
    g.appendChild(uiLabel(card.name, 0, 186, 208, 30, 12.5, "bold", "0xFFFFFFFF", "center"))
    if card.character <> ""
        g.appendChild(uiLabel(card.character, 0, 220, 208, 26, 11, "regular", "0xFFFFFF9E", "center"))
    end if
    return g
end function

' a poster card for the Related rails: the owned
' discovery shelf's card, and the More Like This
' shelf's with its library corner badge (green check
' owned, amber add unowned — LibraryCornerBadge).
' DetailScreen's poster rail paints the same card;
' the numbers are its. An unowned title's poster
' rides at 0.65 and its title at white 72%.
function vmPaintPosterCard(card as object, x as integer, y as integer, focused as boolean, badge as boolean) as object
    g = uiGroup(x, y)
    g.focusable = true
    art = uiArt(card.artwork, 0, 0, 252, 376, 22, m.theme.panel2)
    if card.dim then art.poster.opacity = 0.65
    g.appendChild(art.group)
    if badge
        g.appendChild(uiRound(198, 12, 42, 42, 20, "0x00000073"))
        if card.owned
            g.appendChild(uiRound(201, 15, 36, 36, 16, "0x22C55EFF"))
            g.appendChild(uiIcon("check", 206, 20, 26, "0xFFFFFFFF"))
        else
            g.appendChild(uiRound(201, 15, 36, 36, 16, "0xF59E0BFF"))
            g.appendChild(uiIcon("add", 205, 19, 28, "0x14110AFF"))
        end if
    end if
    g.appendChild(uiRing(0, 0, 252, 376, 22, 2, "0xFFFFFF1A"))
    if focused
        g.appendChild(uiRing(-5, -5, 262, 386, 22, 5, "0xFFFFFFFF"))
        g.scale = [1.06, 1.06]
    end if
    g.scaleRotateCenter = [126, 188]
    g.opacity = 0.99
    titleColor = "0xFFFFFFFF"
    if not card.owned then titleColor = "0xFFFFFFB8"
    g.appendChild(uiLabel(card.title, 0, 386, 252, 30, 12, "semibold", titleColor, "left"))
    return g
end function

' an episode card: the still (236 dp wide, r10), the
' "Now playing" badge on the playing one, a play arrow
' on the focused owned one, the "N. Title" label under
' it and "Not in your library" under that for a copy
' the server does not hold (its still rides at 0.45)
function vmPaintEpisodeCard(card as object, x as integer, y as integer, focused as boolean) as object
    g = uiGroup(x, y)
    g.focusable = true
    if card.still <> ""
        art = uiArt(card.still, 0, 0, 472, 266, 20, "0xFFFFFF0F")
        if not card.owned then art.group.opacity = 0.45
        g.appendChild(art.group)
    else
        cardBox = uiRound(0, 0, 472, 266, 20, "0xFFFFFF0F")
        if not card.owned then cardBox.opacity = 0.45
        g.appendChild(cardBox)
        g.appendChild(uiIcon("tv", 196, 93, 80, "0xFFFFFF59"))
    end if
    if focused then g.appendChild(uiRing(0, 0, 472, 266, 20, 5, "0xFFFFFFFF"))
    if card.current
        bw = uiTextWidth("Now playing", 11, "bold") + 24
        g.appendChild(uiRound(12, 12, bw, 32, 12, m.theme.accent_light))
        g.appendChild(uiLabel("Now playing", 12, 12, bw, 32, 11, "bold", "0x000000FF", "center"))
    else if focused and card.owned
        g.appendChild(uiIcon("play_arrow", 192, 89, 88, "0xFFFFFFFF"))
    end if
    labelColor = "0xFFFFFFCC"
    if focused then labelColor = "0xFFFFFFFF"
    g.appendChild(uiLabel(card.label, 0, 278, 472, 34, 13, "semibold", labelColor, "left"))
    if not card.owned
        g.appendChild(uiLabel("Not in your library", 0, 312, 472, 28, 11, "regular", "0xFFFFFF80", "left"))
    end if
    return g
end function

' a chapter card at the panel's own width (240 dp —
' the chapters sheet's cards are 260 dp): the thumb
' (r12), the time chip at its lower start, the title
' under it; the playing chapter rings in the accent,
' the focused one in white
function vmPaintChapterCard(card as object, x as integer, y as integer, focused as boolean) as object
    g = uiGroup(x, y)
    g.focusable = true
    if card.thumb <> ""
        art = uiArt(card.thumb, 0, 0, 480, 270, 24, "0xFFFFFF0F")
        g.appendChild(art.group)
    else
        g.appendChild(uiRound(0, 0, 480, 270, 24, "0xFFFFFF0F"))
        g.appendChild(uiIcon("movie", 200, 95, 80, "0xFFFFFF59"))
    end if
    if card.current then g.appendChild(uiRing(0, 0, 480, 270, 24, 4, m.theme.accent))
    if focused then g.appendChild(uiRing(0, 0, 480, 270, 24, 6, "0xFFFFFFFF"))
    chipText = vdClock(card.startMs)
    cw = uiTextWidth(chipText, 11, "bold") + 24
    g.appendChild(uiRound(12, 226, cw, 32, 12, "0x000000A8"))
    g.appendChild(uiLabel(chipText, 12, 226, cw, 32, 11, "bold", "0xFFFFFFFF", "center"))
    titleColor = "0xFFFFFFFF"
    weight = "semibold"
    if card.current
        titleColor = m.theme.accent_light
        weight = "bold"
    end if
    g.appendChild(uiLabel(card.label, 0, 282, 480, 32, 12.5, weight, titleColor, "left"))
    return g
end function

' a note card (MorePanelNote): 280 x 78 dp, r12, the
' head over up to two lines of body; an accented card
' (the playing version, the add-a-mark card) rides
' accent-tinted until focused, the focused card fills
' white 0.16 and rings
function vmPaintNoteCard(card as object, x as integer, y as integer, focused as boolean) as object
    head = card.head
    body = card.body
    if card.kind = "addmark"
        if m.vm.markSaved <> ""
            head = m.vm.markSaved
            body = "Only you see it unless you share it"
        else
            head = "Add a mark at " + vdClock(m.posMs)
            body = "Saves this moment, just for you"
        end if
    end if
    g = uiGroup(x, y)
    g.focusable = true
    bg = "0xFFFFFF12"
    if focused
        bg = "0xFFFFFF29"
    else if card.DoesExist("accent") and card.accent
        bg = thAlpha(m.theme.accent, "38")
    end if
    g.appendChild(uiRound(0, 0, 560, 156, 24, bg))
    if focused then g.appendChild(uiRing(0, 0, 560, 156, 24, 4, "0xFFFFFFFF"))
    g.appendChild(uiLabel(head, 24, 22, 512, 34, 13, "bold", "0xFFFFFFFF", "left"))
    if body <> "" then g.appendChild(uiParagraph(body, 24, 64, 512, 12.5, 17, 2, "regular", "0xFFFFFFD1"))
    return g
end function

' the About block: inset 68 dp (the rail's 78 less the
' block's own 10 dp padding), 62% of the frame wide, a
' focus stop with no action — its fill (white 0.08)
' shows only while focused
function vmPaintAboutCard(card as object, x as integer, y as integer, focused as boolean) as object
    g = uiGroup(x - 20, y)
    g.focusable = true
    if focused then g.appendChild(uiRound(0, 0, 1190, card.h, 24, "0xFFFFFF14"))
    yy = 20
    g.appendChild(uiParagraph(m.vm.title, 20, yy, 1150, 22, 28, 2, "extrabold", "0xFFFFFFFF"))
    yy = yy + card.titleH
    if m.vm.meta <> ""
        yy = yy + 12
        g.appendChild(uiLabel(m.vm.meta, 20, yy, 1150, 34, 13.5, "regular", "0xFFFFFFBF", "left"))
        yy = yy + 34
    end if
    if m.vm.overview <> ""
        yy = yy + 12
        g.appendChild(uiParagraph(m.vm.overview, 20, yy, 1150, 14, 20, 5, "regular", "0xFFFFFFE0"))
    end if
    return g
end function

sub focusVmCard()
    for each rec in m.vmNodes
        if rec.section = m.vmFocus.section and rec.card = m.vmFocus.card
            rec.node.setFocus(true)
            return
        end if
    end for
end sub

sub onVmFocus()
    fc = m.vmContent.focusedChild
    if fc = invalid then return
    for each rec in m.vmNodes
        if fc.isSameNode(rec.node)
            if rec.section <> m.vmFocus.section or rec.card <> m.vmFocus.card
                m.vmFocus = { section: rec.section, card: rec.card }
                m.vmCardIdx[rec.section.toStr()] = rec.card
                paintVm()
            end if
            return
        end if
    end for
end sub

function vmKey(key as string) as boolean
    if key = "back"
        closeVmPanel()
    else if key = "up"
        ' Up off the top row closes the panel (the
        ' overlay's focus exit back to the deck)
        if m.vmFocus.section = 0
            closeVmPanel()
        else
            vmMoveSection(-1)
        end if
    else if key = "down"
        vmMoveSection(1)
    else if key = "left"
        vmMoveCard(-1)
    else if key = "right"
        vmMoveCard(1)
    else if key = "OK"
        vmActivate()
    end if
    return true
end function

sub vmMoveSection(d as integer)
    secs = vmSections()
    ns = m.vmFocus.section + d
    if ns < 0 or ns > secs.Count() - 1 then return
    m.vmCardIdx[m.vmFocus.section.toStr()] = m.vmFocus.card
    m.vmFocus = { section: ns, card: vmCardFor(ns) }
    paintVm()
end sub

sub vmMoveCard(d as integer)
    secs = vmSections()
    if m.vmFocus.section > secs.Count() - 1 then return
    sec = secs[m.vmFocus.section]
    nc = m.vmFocus.card + d
    if nc < 0 or nc > sec.cards.Count() - 1 then return
    m.vmFocus.card = nc
    m.vmCardIdx[m.vmFocus.section.toStr()] = nc
    paintVm()
end sub

sub vmActivate()
    vm = m.vm
    if vm = invalid or vm.status <> "ready" then return
    secs = vmSections()
    if m.vmFocus.section > secs.Count() - 1 then return
    sec = secs[m.vmFocus.section]
    if m.vmFocus.card > sec.cards.Count() - 1 then return
    card = sec.cards[m.vmFocus.card]
    if card.kind = "episode"
        ' an owned, not-playing episode plays (the
        ' overlay's onPlay): a fresh pick of that
        ' episode, which derives its own up-next
        ep = card.ep
        if not card.owned or card.current then return
        entry = pbNormalizePlayable({
            itemType: "episode",
            itemId: ep.idStr,
            title: pbVmEpTitle(ep),
            subtitle: vm.showTitle + " • S" + iplIntStr(vm.season.seasonNumber) + "E" + iplIntStr(ep.episodeNumber),
            artwork: hmShowPoster(m.baseUrl, vm.showId),
            durationMs: pbVmRuntimeMs(ep.runtimeMinutes),
            parentId: iplIntStr(vm.showId),
            isVideo: true
        })
        closeVmPanel()
        saveOutgoingItem(m.cur)
        m.history = pbPushHistory(m.history, m.cur)
        m.queue = [entry]
        m.qIndex = 0
        startItem(entry, "fresh")
    else if card.kind = "version"
        if card.playing then return
        closeVmPanel()
        playVersion(card.v.itemId, card.v.fileId)
    else if card.kind = "chapter"
        seekToMs(card.startMs)
        closeVmPanel()
    else if card.kind = "addmark"
        vm.markAtMs = m.posMs
        fireApi("vmmark", "post", pbNotesPath(vm.itemType, vm.itemId), pbMarkBody(m.posMs), m.attempt)
    else if card.kind = "mark"
        seekToMs(pbLongOf(card.atSec * 1000.0))
        closeVmPanel()
    else if card.kind = "person"
        ' a cast pick opens the member's page (the
        ' shelf's onPersonClick): a member the payload
        ' named no TMDB id for is a no-op, Android's
        ' tmdbId?.let. Setting navigateRequest is the
        ' whole action — the shell parks the session
        ' (closing this panel through enterPark) and
        ' pushes the page, Android's onOpen wiring
        if card.tmdbId > 0
            m.top.navigateRequest = { destination: "PersonDetail", id: iplIntStr(card.tmdbId), season: -1, episode: -1, highlightTrackId: "", channelName: "", name: card.name }
        end if
    else if card.kind = "disc"
        ' an owned rail pick opens its Detail page
        ' (the shelf's onOpenItem, kind-routed)
        dest = "MovieDetail"
        if card.destKind = "show" then dest = "ShowDetail"
        m.top.navigateRequest = { destination: dest, id: iplIntStr(card.libId), season: -1, episode: -1, highlightTrackId: "", channelName: "", name: "" }
    else if card.kind = "extra"
        if card.libId >= 0
            ' an owned More Like This pick opens by
            ' the PANEL's kind (the shelf's onOpenOwned
            ' routes on d.kind, not the title's)
            dest = "MovieDetail"
            if vm.kind2 = "show" then dest = "ShowDetail"
            m.top.navigateRequest = { destination: dest, id: iplIntStr(card.libId), season: -1, episode: -1, highlightTrackId: "", channelName: "", name: "" }
        else
            ' an unowned pick asks for the title
            ' (extraTitleDestination's fall-through)
            m.top.navigateRequest = { destination: "UnownedTitle", id: iplIntStr(card.tmdbId), kind: card.itemKind, title: card.title, year: card.yearText, subtitle: "", poster: card.artwork }
        end if
    end if
    ' the About block and the comment cards are focus
    ' stops with no action (the overlay's empty handlers)
end sub

sub panelMove(delta as integer)
    n = m.panelRowsData.Count()
    if n = 0 then return
    idx = m.panelIdx + delta
    ' navigation skips the non-selectable kinds, but
    ' the tab toggle IS a landing row here (its
    ' sub-focus is set just below) — panelSelectable
    ' excludes it only for the sheets' first landing
    while idx >= 0 and idx < n and not panelSelectable(m.panelRowsData[idx].kind) and m.panelRowsData[idx].kind <> "tabs"
        idx = idx + delta
    end while
    if idx >= 0 and idx < n
        m.panelIdx = idx
        ' landing on a tab toggle or a language chip
        ' points its sub-focus at the current value
        nr = m.panelRowsData[idx]
        if nr.kind = "tabs"
            if m.panelTab = "search" then m.panelSubIdx = 1 else m.panelSubIdx = 0
        end if
        if nr.kind = "delaypills" then m.panelSubIdx = 0
        paintPanel()
        if nr.kind = "more-look" then skinUse(nr.skin)
    end if
end sub

' left/right inside a panel row that carries its own
' sub-focus: the EQ bands keep their adjust; the
' tracks sheet's toggle, language chips and delay
' pills take the direction themselves
sub panelSide(dir as integer)
    if m.panelIdx < m.panelRowsData.Count() and m.panelRowsData[m.panelIdx].kind = "volume"
        volPress(dir)
        return
    end if
    if m.panel = "eq"
        eqBandAdjust(dir)
        return
    end if
    if m.panel <> "tracks" or m.panelRowsData.Count() = 0 then return
    r = m.panelRowsData[m.panelIdx]
    if r.kind = "tabs"
        want = m.panelSubIdx + dir
        if want < 0 then want = 0
        if want > 1 then want = 1
        if want <> m.panelSubIdx
            m.panelSubIdx = want
            if want = 1
                ssSwitchTab("search")
            else
                ssSwitchTab("tracks")
            end if
        end if
    else if r.kind = "langchip"
        panelMove(dir)
    else if r.kind = "delaypills"
        want = m.panelSubIdx + dir
        if want < 0 then want = 0
        if want > 3 then want = 3
        if want <> m.panelSubIdx
            m.panelSubIdx = want
            paintPanel()
            focusPanelRow(m.panelIdx)
        end if
    end if
end sub

sub panelActivate()
    if m.panelRowsData.Count() = 0 then return
    r = m.panelRowsData[m.panelIdx]
    if r.kind = "volume"
        volToggle()
    else if r.kind = "quality"
        pickQuality(r.qid)
    else if r.kind = "brightness"
        changePrefs({ brightness: r.stp })
        applyBrightness()
        buildPanelRows()
    else if r.kind = "version"
        playVersion(r.itemId, r.fileId)
    else if r.kind = "audio"
        ' rows of the node's own list count its way
        own = r.via <> true and not onConversion()
        told = r.idx
        if own then told = pbServerAudioOf(m.audioTracks, r.idx, m.serverAudio)
        if told >= 0 or r.idx < 0 then tellAudioPick(told)
        m.audioSel = r.idx
        if r.via = true
            trackFromServer(r.idx)
        else if onConversion()
            ' a conversion bakes its audio in: the pick
            ' reloads through stream_transcode_url with
            ' &audio= (the default row writes no param)
            m.tcAudio = r.idx
            if r.idx < 0 then m.trackVia = false
            applyTranscodeTracks()
        else if m.playKind = "hls" and m.hls <> invalid
            ' a quality session bakes its audio in too:
            ' the session restarts with the new index
            startHlsAt(m.posMs, m.hls.quality)
        else if r.idx >= 0 and r.idx < m.audioTracks.Count()
            if m.firstTrack = "" then m.firstTrack = hmPrimStr(m.video.currentAudioTrack)
            m.video.audioTrack = pbNodeTrackId(m.audioTracks[r.idx])
        else if m.firstTrack <> ""
            ' the default is the one it started with
            m.video.audioTrack = m.firstTrack
        end if
        buildPanelRows()
        paintPanel()
    else if r.kind = "sub"
        subId = ""
        if r.idx >= 0
            subId = pbSubIdOfNodeSub(m.ssSubs, m.subTracks.Count(), r.idx)
            if onConversion() then subId = "s" + iplIntStr(r.idx)
        end if
        if subId <> "" or r.idx < 0 then tellPick(pbSubPickBody(subId))
        m.subSel = r.idx
        if onConversion()
            ' on a conversion a subtitle is burned in:
            ' &burn= through the same reload (Off writes
            ' no param). The burn replaces whatever the
            ' app was drawing, so the server-sub
            ' selection clears with it
            ssSelect(invalid)
            m.tcBurn = r.idx
            applyTranscodeTracks()
        else
            ' a node track (or Off) replaces the drawn
            ' server subtitle first (the state's own
            ' pick does the same)
            ssSelect(invalid)
            if r.idx >= 0
                m.video.subtitleTrack = pbNodeSubId(m.subTracks[r.idx])
            else
                m.video.subtitleTrack = ""
            end if
        end if
        buildPanelRows()
        paintPanel()
    else if r.kind = "more-playlist"
        m.panelReturnIdx = m.panelIdx
        openPlistPanel()
    else if r.kind = "more-radio"
        startRadio()
    else if r.kind = "more-queue"
        m.panelReturnIdx = m.panelIdx
        openQueueMenu(-1)
    else if r.kind = "more-qedit"
        queueAct(r.act)
    else if r.kind = "more-adventure"
        openAdventure()
    else if r.kind = "more-viz"
        ' the cover, then each of the visualizers. the sheet stays,
        ' the face behind it shows the pick
        changePrefs({ music_visual: pbMusicVisualNext(m.eqPrefs.music_visual) })
        m.vizState = pbVizState()
        paintAudioFace()
        updateVizTimer()
        buildPanelRows()
        paintPanel()
    else if r.kind = "more-album"
        openSongAlbum(pbSongAlbum(m.cur))
    else if r.kind = "more-artist"
        ' a song only knows its album, and the album knows whose it is
        m.artistOf = pbSongAlbum(m.cur)
        fireApi("songartist", "get", "/api/library/v2/albums/" + m.artistOf + "?resolve=1", "", m.attempt)
    else if r.kind = "more-info"
        m.panelReturnIdx = m.panelIdx
        openInfoPanel()
    else if r.kind = "more-report"
        closePanel()
        openReport()
    else if r.kind = "plist-item"
        addCurToPlaylist(r.pid)
    else if r.kind = "info-watched"
        toggleInfoWatched()
    else if r.kind = "info-retry"
        fetchInfo()
    else if r.kind = "info-row"
        ' a press would copy the value; Roku has no
        ' clipboard, so the row takes focus and nothing
        ' more (the Detail build's standing divergence)
    else if r.kind = "ssub"
        ' a server text subtitle: the state selects it
        ' (its cues load, the node's own tracks go off)
        ' and the sheet closes, as Android's pick does
        picked = invalid
        for each s in m.ssSubs
            if s.id = r.subId then picked = s
        end for
        if picked <> invalid
            ssSelect(picked)
            tellPick(pbSubPickBody(picked.id))
            closePanel()
        end if
    else if r.kind = "tabs"
        if m.panelSubIdx = 1 then ssSwitchTab("search") else ssSwitchTab("tracks")
    else if r.kind = "langchip"
        ssPickLang(r.lang)
        ' keep the focus on the picked chip (the rows
        ' rebuilt under it)
        for i = 0 to m.panelRowsData.Count() - 1
            if m.panelRowsData[i].kind = "langchip" and m.panelRowsData[i].lang = r.lang
                m.panelIdx = i
                exit for
            end if
        end for
        paintPanel()
        focusPanelRow(m.panelIdx)
    else if r.kind = "delaypills"
        steps = [-1000, -100, 100, 1000]
        ssSetDelay(m.ssDelayMs + steps[m.panelSubIdx])
        buildPanelRows()
        paintPanel()
        focusPanelRow(m.panelIdx)
    else if r.kind = "delayreset"
        ssSetDelay(0)
        buildPanelRows()
        paintPanel()
        focusPanelRow(m.panelIdx)
    else if r.kind = "candidate"
        ssDownload(r.cand)
    else if r.kind = "ai"
        if r.pill = "Stop"
            ssStopAi()
        else if r.pill = "Show"
            made = pbAiSubtitleFor(m.ssSubs, m.aiLang)
            if made <> invalid
                ssSelect(made)
                closePanel()
            end if
        else if r.pill = "Make"
            ssStartAi()
        end if
    else if r.kind = "more-eq"
        m.panelReturnIdx = m.panelIdx
        openPanel("eq")
    else if r.kind = "more-looks"
        m.panelReturnIdx = m.panelIdx
        openLooks()
    else if r.kind = "more-djopen"
        m.panelReturnIdx = m.panelIdx
        openDj()
    else if r.kind = "more-dj"
        djAct(r.act)
    else if r.kind = "more-look"
        skinPick(r.skin)
        openPanel("more")
        restoreMoreFocus()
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
        changePrefs({ eq_enabled: not m.eqPrefs.eq_enabled })
        buildPanelRows()
        paintPanel()
    else if r.kind = "eqlevel"
        changePrefs({ even_loudness: not m.eqPrefs.even_loudness })
        buildPanelRows()
        paintPanel()
    else if r.kind = "evensound"
        changePrefs({ film_even: dpNextEven(m.vol.even) })
        buildPanelRows()
        paintPanel()
    else if r.kind = "clearvoices"
        changePrefs({ film_voices: not m.vol.voices })
        buildPanelRows()
        paintPanel()
    else if r.kind = "eqpreset"
        changePrefs({ eq_enabled: true, eq_preset: r.key })
        buildPanelRows()
        paintPanel()
    else if r.kind = "eqreset"
        ' Android's Reset to flat: the custom curve back
        ' to all-zero gains, saved the same way
        gains = pbEqGainsFor(m.eqPrefs.eq_preset, m.eqPrefs.eq_custom)
        for i = 0 to gains.Count() - 1
            gains[i] = 0.0
        end for
        changePrefs({ eq_custom: pbEqFormatCustom(gains) })
        buildPanelRows()
        paintPanel()
    end if
end sub

' ------------------------------------------------------------ the music More rows' flows
'
' Add to a playlist, Start a radio, Sonic adventure,
' Song info — the sheets and calls behind the More
' rows this build adds (tvMusicMoreActions'
' handlers). Each rides the panel machinery above.

' The playlist picker (AddToPlaylistSheet): open on
' the loading line, fetch the playlists, keep the
' personal ones (yours + mirrored filtered to kind
' "yours" — the sheet's own filter).
sub openPlistPanel()
    m.plist = { phase: "loading", playlists: [] }
    m.plistAdded = {}
    openPanel("plist")
    fireApi("plist", "get", "/api/player/playlists", "", m.attempt)
end sub

sub onPlistResult(outcome as string, data as dynamic)
    if m.panel <> "plist" or m.plist = invalid then return
    mine = []
    if outcome = "success"
        parsed = muParsePlaylists(data)
        for each p in parsed.all
            if p.kind = "yours" then mine.Push(p)
        end for
    end if
    ' a failed fetch lands on the same empty sheet
    ' (Android clears its loading flag either way)
    m.plist.phase = "ready"
    m.plist.playlists = mine
    buildPanelRows()
    paintPanel()
end sub

' A pick: the row marks itself added at once (the
' sheet's optimistic addedIds) and the write rides
' fire-and-forget. The payload is the now-playing
' sheet's SongRefPayload: the artist is the subtitle's
' first leg, the album absent, the duration only when
' the item carries one.
sub addCurToPlaylist(pid as string)
    if m.plistAdded.DoesExist(pid) then return
    item = m.cur
    if item = invalid then return
    m.plistAdded[pid] = true
    artist = item.subtitle
    cut = instr(1, artist, " · ")
    if cut > 0 then artist = left(artist, cut - 1)
    if artist = "" then artist = "Unknown Artist"
    libId = ""
    hasLib = false
    if hmIsIntText(item.itemId)
        libId = item.itemId
        hasLib = true
    end if
    hasDur = item.durationMs > 0&
    body = muSongRefBody(item.title, artist, "", false, item.durationMs, hasDur, libId, hasLib)
    fireApi("plistadd", "post", "/api/user-playlists/" + pid + "/tracks", body, m.attempt)
    buildPanelRows()
    paintPanel()
end sub

' Start a radio (TrackRadioStarter.start from the
' now-playing surface): the panel closes, the radio
' fetch runs, and its songs REPLACE what was queued
' after the current one — the current song keeps
' playing (the coordinator's replaceUpNext).
sub startRadio()
    item = m.cur
    if item = invalid or item.itemType <> "track" then return
    if not hmIsIntText(item.itemId) then return
    closePanel()
    fireApi("radio", "get", rdSongPath(item.itemId, rdLimits().radio, [], []), "", m.attempt)
end sub

sub onRadioResult(outcome as string, data as dynamic, seq as integer)
    if seq <> m.attempt then return
    item = m.cur
    if item = invalid or item.itemType <> "track" then return
    if outcome <> "success"
        showCenter(rdRadioFailed(""))
        return
    end if
    radio = rdParseRadio(data)
    if radio.tracks.Count() = 0
        showCenter(rdRadioWords("song", "none", item.title))
        return
    end if
    ' the song playing is the radio's first one, marked like the rest
    item.radio = true
    m.queue[m.qIndex].radio = true
    plays = []
    for each p in rdRadioQueue(m.baseUrl, invalid, { seed: invalid, tracks: radio.tracks })
        if p.itemId <> item.itemId then plays.Push(pbNormalizePlayable(p))
    end for
    replaceUpNext(plays)
    showCenter(rdRadioWords("song", radio.kind, item.title))
end sub

' ------------------------------------------------------------ the queue goes on
'
' a queue that runs low asks for its next songs (rdWants says when), once a
' song and a few seconds in, so it never competes with the song's own start.
' when they come late the music picks up as they land. a server that can't
' say leaves the queue to end as it always did.

' a new queue: an answer still on its way belongs to the old one
sub keepNew()
    n = 1
    if m.keep <> invalid then n = m.keep.n + 1
    m.keep = { n: n, askedFor: 0, waiting: false, goOn: false, source: invalid, cleared: false }
    djNew()
end sub

sub keepOnTick()
    if m.keep = invalid or m.keep.askedFor = m.attempt then return
    ' somebody just emptied the list: it stays empty until the song ends
    if m.keep.cleared then return
    if m.order.Count() - 1 - m.orderPos > rdLimits().ahead then return
    if m.playing and m.posMs >= 5000& then keepOn()
end sub

' true while more songs are coming
function keepOn() as boolean
    if m.keep = invalid or vaultVisitId() > 0 then return false
    if m.keep.waiting then return true
    if m.keep.askedFor = m.attempt then return false
    if m.qIndex < 0 or m.qIndex >= m.queue.Count() then return false
    kind = rdWants({
        item: m.queue[m.qIndex], ahead: rdAhead(m.queue, m.order, m.orderPos),
        repeatMode: m.repeatMode, keepGoing: m.settings.keep_music_going,
        source: m.keep.source <> invalid
    })
    if kind = "" then return false
    if kind = "batch"
        path = rdShufflePath(m.keep.source, rdLimits().batch)
    else
        path = rdMorePath(m.queue, m.order, m.orderPos)
    end if
    if path = "" then return false
    m.keep.askedFor = m.attempt
    m.keep.waiting = true
    fireApi("keepon", "get", path, "", m.keep.n)
    return true
end function

sub onKeepOn(outcome as string, data as dynamic, seq as integer)
    if m.keep = invalid or seq <> m.keep.n then return
    m.keep.waiting = false
    goOn = m.keep.goOn
    m.keep.goOn = false
    if outcome <> "success" or m.queue.Count() = 0 then return
    source = m.keep.source
    if source <> invalid
        batch = rdParseShuffle(m.baseUrl, data, source)
        if batch = invalid then return
        m.keep.source = batch.source
        if batch.items.Count() = 0
            ' the round ended on the last song it gave: the next one starts
            if source.after = "0"
                m.keep.source = invalid
            else
                m.keep.askedFor = 0
                if keepOn() then m.keep.goOn = goOn
            end if
            return
        end if
        more = batch.items
        if source.after = "0" then more = rdNewRound(m.queue, m.order, m.orderPos, more)
    else
        from = m.queue[m.qIndex]
        more = rdFresh(m.queue, rdCarry(rdMark(rdPlayables(m.baseUrl, rdParseRadio(data).tracks), rdMoreMark(from)), from))
    end if
    if more.Count() = 0 then return
    plays = []
    for each p in more
        plays.Push(pbNormalizePlayable(p))
    end for
    rdAppend(m.queue, m.order, plays)
    m.undo = invalid
    m.keep.cleared = false
    if m.repeatMode <> "all" or source <> invalid
        cut = rdTrimPlayed(m.queue, m.order, m.orderPos)
        if cut <> invalid
            m.queue = cut.queue
            m.order = cut.order
            m.orderPos = cut.orderPos
            m.qIndex = m.order[m.orderPos]
        end if
    end if
    m.dj.due = true
    if goOn
        audioNext()
    else if not m.parked
        paintAudioFace()
    end if
end sub

' ------------------------------------------------------------ songs that aren't in the library
'
' a playlist or a mix can hold songs nobody has here (missinglogic.brs). one
' is looked up while the song before it plays; when it isn't found, or won't
' play, the queue goes past it.

sub startMissing(item as object)
    hit = invalid
    ' one of a playlist you follow (soTheirs) has its address and isn't looked up
    if m.miss.off and item.streamUrl = ""
        hit = mzParse("", invalid, psNowMs())
    else
        hit = mzKnown(m.miss.found, item, psNowMs())
    end if
    if hit <> invalid
        playMissing(item, hit)
        return
    end if
    m.pendingStart = { item: item, seq: m.attempt }
    showLoading(true)
    askMissing(item)
end sub

sub askMissing(item as object)
    for each k in m.miss.asks
        if m.miss.asks[k] = item.itemId then return
    end for
    m.miss.n = m.miss.n + 1
    m.miss.asks[iplIntStr(m.miss.n)] = item.itemId
    fireApi("missing", "post", "/api/player/music/missing", mzBody(item), m.miss.n)
end sub

sub onMissing(outcome as string, data as dynamic, httpCode as integer, seq as integer)
    k = iplIntStr(seq)
    id = m.miss.asks[k]
    if id = invalid then return
    m.miss.asks.Delete(k)
    if mzRefused(outcome, httpCode) then m.miss.off = true
    hit = mzParse(outcome, data, psNowMs())
    m.miss.found[id] = hit
    if hit.clip
        for each p in m.queue
            if p.itemId = id then p.clip = true
        end for
    end if
    pend = m.pendingStart
    if pend <> invalid and pend.item.itemId = id and m.cur <> invalid and m.cur.itemId = id
        playMissing(m.cur, hit)
    else if hit.clip and not m.parked and m.cur <> invalid and not m.cur.isVideo
        paintAudioFace()
    end if
end sub

sub playMissing(item as object, hit as object)
    m.pendingStart = invalid
    if hit.url = ""
        passMissing()
        return
    end if
    item.clip = hit.clip
    if hit.durationMs > 0& and (hit.clip or item.durationMs <= 0&) then item.durationMs = hit.durationMs
    if item.artwork = "" then item.artwork = hmResolveArtwork(m.baseUrl, hit.image)
    m.durMs = item.durationMs
    m.curAddressFromToken = false
    m.streamMime = hit.mime
    if not m.parked then paintAudioFace()
    loadPlayableUrl(item, pbResolveStreamUrl(m.baseUrl, hit.url), 0&)
end sub

sub passMissing()
    m.pendingStart = invalid
    hit = m.miss.found[m.cur.itemId]
    if hit <> invalid then hit.url = ""
    nxt = mzPass(m.queue, m.order, m.orderPos, m.miss.passed, m.miss.dir, m.repeatMode, m.miss.off, m.miss.found, psNowMs())
    m.miss.passed = nxt.passed
    if nxt.at < 0
        showLoading(false)
        m.playing = false
        m.ranOut = true
        m.miss.passed = 0
        paintTransport()
        ' the next ones may still be on their way
        if keepOn()
            m.keep.goOn = true
        else
            showCenter("Couldn't find “" + m.cur.title + "”")
        end if
        return
    end if
    m.orderPos = nxt.at
    m.qIndex = m.order[m.orderPos]
    ' a person going back keeps going back
    via = "auto"
    if nxt.dir < 0 then via = "prev"
    startItem(m.queue[m.qIndex], via)
end sub

sub missingTick(now as longinteger)
    if m.miss.off or not m.playing or m.posMs < 5000& or m.miss.asks.Count() > 0 then return
    at = mzAhead(m.queue, m.order, m.orderPos, m.miss.found, now)
    if at >= 0 then askMissing(m.queue[at])
end sub

' AudioQueueEdit.replaceAfter, in the port's queue
' model: the play order's played prefix (through the
' current song) stays, the new songs follow — in
' order, or shuffled among themselves while shuffle
' is on (the coordinator's queue edit keeps the
' player's shuffle mode; the fresh tail shuffles the
' way a fresh queue's tail does).
sub replaceUpNext(plays as object)
    if m.queue.Count() = 0 or m.order.Count() = 0 then return
    newQueue = []
    for i = 0 to m.orderPos
        if i < m.order.Count()
            qi = m.order[i]
            if qi >= 0 and qi < m.queue.Count() then newQueue.Push(m.queue[qi])
        end if
    end for
    curPos = newQueue.Count() - 1
    if curPos < 0 then return
    for each p in plays
        newQueue.Push(p)
    end for
    m.queue = newQueue
    m.undo = invalid
    m.qIndex = curPos
    keepNew()
    if m.shuffleOn and plays.Count() > 1
        tail = pbShuffledOrder(plays.Count(), -1, int(psNowMs() mod 2147483647&))
        ord = []
        for i = 0 to curPos
            ord.Push(i)
        end for
        for each t in tail
            ord.Push(curPos + 1 + t)
        end for
        m.order = ord
    else
        ord = []
        for i = 0 to m.queue.Count() - 1
            ord.Push(i)
        end for
        m.order = ord
    end if
    m.orderPos = curPos
    paintAudioFace()
end sub

' ------------------------------------------------------------ changing the queue
'
' what's next can be moved, taken out, emptied, ordered by sound and added
' to (queuelogic.brs). the song that plays is never touched, and the last
' change can be taken back.

' music somebody can change the queue of: songs, not a watch party's
function quMusic() as boolean
    if m.closing or m.cur = invalid or m.queue.Count() = 0 then return false
    return m.cur.itemType = "track" and m.cur.partyId = ""
end function

function quNow() as object
    m.quN = quStamp(m.queue, m.quN)
    return { queue: m.queue, order: m.order, orderPos: m.orderPos, shuffle: m.shuffleOn }
end function

sub quSet(st as object)
    quHold(st)
    djSee()
    if m.parked then return
    paintAudioFace()
    paintTransport()
end sub

' the queue is this one now, and nothing is drawn yet
sub quHold(st as object)
    m.queue = st.queue
    m.order = st.order
    m.orderPos = st.orderPos
    m.qIndex = m.order[m.orderPos]
    m.quN = quStamp(m.queue, m.quN)
    n = m.order.Count() - 1 - m.orderPos
    if m.queueIdx > n - 1 then m.queueIdx = n - 1
    if m.queueIdx < 0 then m.queueIdx = 0
    if m.zone = "queue" and n = 0 then m.zone = "buttons"
end sub

' a change, and how to take it back
sub quTake(got as object, words as string)
    before = quNow()
    before.words = words
    before.keep = invalid
    m.undo = before
    quSet(got)
end sub

' a page adds songs to what plays (MainScene): after this song, or at the
' end. says what became of it, "" when there's no music to add to
function addToQueue(req as object) as string
    if not quMusic() then return ""
    items = pbQueueFromRequest(req).queue
    where = hmPrimStr(req.addTo)
    if where = "next" then got = quAddNext(quNow(), items) else got = quAddEnd(quNow(), items)
    if got = invalid then return ""
    if items.Count() = 1 then words = "Added “" + items[0].title + "”" else words = "Added " + iplIntStr(items.Count()) + " songs"
    quTake(got, words)
    if m.keep <> invalid then m.keep.cleared = false
    if m.ranOut and not m.playing
        ' the music had come to its end: it goes on with these
        if m.keep <> invalid then m.keep.goOn = false
        audioNext()
    end if
    said = quAddWords(where, items, m.repeatMode = "one")
    ' the page took a while and is under the player by now
    showCenter(said)
    return said
end function

' the queue's own menu, on a row of what's next or (-1) for all of it
sub openQueueMenu(at as integer)
    if not quMusic() then return
    st = quNow()
    m.quPick = invalid
    if at >= 0 and m.orderPos + 1 + at < m.order.Count() then m.quPick = m.queue[m.order[m.orderPos + 1 + at]].qid
    if quMenuRows(st, quPlaceOf(st, m.quPick), quUndoWords(), vaultVisitId() > 0).Count() = 0 then return
    openPanel("queue")
end sub

function quUndoWords() as string
    if m.undo = invalid then return ""
    return m.undo.words
end function

sub queueAct(act as string)
    st = quNow()
    at = quPlaceOf(st, m.quPick)
    if act = "undo"
        closePanel()
        quTakeBack()
    else if act = "flow"
        closePanel()
        askFlow()
    else if act = "clear"
        closePanel()
        quEmpty(st)
    else if at < 0
        ' it plays by now, or it's gone
        closePanel()
    else
        title = m.queue[m.order[m.orderPos + 1 + at]].title
        if act = "remove"
            closePanel()
            quTake(quRemove(st, at), "Removed “" + title + "”")
        else if act = "tonext"
            closePanel()
            m.queueIdx = 0
            if at > 0 then quTake(quMove(st, at, 0), "Moved “" + title + "”")
        else
            toAt = at + 1
            if act = "up" then toAt = at - 1
            got = quMove(st, at, toAt)
            if got <> invalid
                m.queueIdx = toAt
                quTake(got, "Moved “" + title + "”")
            end if
            ' the menu stays, for the next step
            quMenuAgain(act)
        end if
    end if
end sub

' the open menu as the queue is now, on the same thing to do
sub quMenuAgain(act as string)
    buildPanelRows()
    m.panelIdx = 0
    for i = 0 to m.panelRowsData.Count() - 1
        if m.panelRowsData[i].act = act then m.panelIdx = i
    end for
    paintPanel()
end sub

' nothing after this song. a radio or a shuffle over everything ends with
' it. a profile that keeps the music going still gets its songs, once this
' one is over
sub quEmpty(st as object)
    got = quClear(st)
    if got = invalid then return
    n = st.order.Count() - got.order.Count()
    playing = m.queue[m.qIndex]
    held = { source: invalid, radio: playing.radio = true }
    if m.keep <> invalid then held.source = m.keep.source
    ' the DJ would only fill it up again
    djNew()
    quTake(got, "Cleared " + muPlural(n, "song"))
    m.undo.keep = held
    playing.radio = false
    m.cur.radio = false
    keepNew()
    m.keep.cleared = true
    showCenter("Nothing comes after this song")
end sub

sub quTakeBack()
    before = m.undo
    m.undo = invalid
    if before = invalid or not quMusic() then return
    st = quNow()
    back = djBack(before, st)
    if back = invalid then return
    ' what the DJ put in since goes with it, and may come again
    m.dj.book.coming = {}
    ' the shuffle switch hasn't moved since: that ends an undo
    quSet(back)
    if before.keep <> invalid
        keepNew()
        m.keep.source = before.keep.source
        m.queue[m.qIndex].radio = before.keep.radio
        m.cur.radio = before.keep.radio
    end if
    showCenter("It's back as it was")
end sub

' ------------------------------------------------------------ the DJ
'
' picks what plays next: djlogic.brs has the rules, the server the songs. it
' belongs to the queue it was switched on for. playing something else is the
' end of it, as it is for a radio.

' another queue: nothing of the one before counts
sub djNew()
    n = 1
    modes = invalid
    if m.dj <> invalid
        n = m.dj.n + 1
        modes = m.dj.modes
    end if
    ' n counts the questions, an old answer isn't for this one. due: look at
    ' the queue on the next tick
    m.dj = { book: djBook(), modes: modes, n: n, ask: invalid, busy: false, line: "", due: false }
end sub

' it only plays songs of this library, in a queue that's yours
function djFits() as boolean
    return quMusic() and vaultVisitId() = 0
end function

function djComing() as integer
    n = 0
    for at = m.orderPos + 1 to m.order.Count() - 1
        if hmPrimStr(m.queue[m.order[at]].dj) <> "" then n = n + 1
    end for
    return n
end function

' looks at the queue after any change: takes out what doesn't stand right any
' more, or asks for the next songs. true when the queue is another one now
function djSee() as boolean
    dj = m.dj
    dj.due = false
    if dj.book.mode = invalid or not djFits() then return false
    changed = false
    for turn = 1 to 3
        st = quNow()
        todo = djLook(dj.book, djRows(st), st.orderPos, st.shuffle)
        if todo.nOut > 0
            djHold(djPutIn(st, todo.out, []))
            changed = true
        else
            if todo.done
                djOff(djNoMore())
            else if todo.ask <> invalid
                dj.n = dj.n + 1
                dj.ask = todo.ask
                dj.busy = true
                dj.line = ""
                fireApi("dj", "get", djPath(todo.ask), "", dj.n)
            end if
            return changed
        end if
    end for
    return changed
end function

' its songs come and go, and the focus stays on the song it was on
sub djHold(st as object)
    at = invalid
    if m.zone = "queue" and m.orderPos + 1 + m.queueIdx < m.order.Count() then at = m.queue[m.order[m.orderPos + 1 + m.queueIdx]].qid
    quHold(st)
    place = quPlaceOf(quNow(), at)
    if place >= 0 then m.queueIdx = place
end sub

' draws what it changed: the queue, and a sheet that tells about it
sub djShow(changed as boolean)
    if m.parked then return
    if changed then paintAudioFace()
    if m.panel <> "dj" and m.panel <> "queue" then return
    act = ""
    if m.panelIdx >= 0 and m.panelIdx < m.panelRowsData.Count() then act = hmPrimStr(m.panelRowsData[m.panelIdx].act)
    quMenuAgain(act)
end sub

' off, or one of its ways
sub djSwitch(mode as dynamic)
    dj = m.dj
    dj.n = dj.n + 1
    dj.ask = invalid
    dj.busy = false
    dj.line = ""
    st = quNow()
    rows = djRows(st)
    if mode <> invalid
        if not djCan(mode, rows, st.orderPos)
            mode = invalid
            dj.line = djNeedsSong()
        end if
    end if
    djTakeOut(st, djChooseMode(dj.book, mode, rows, st.orderPos))
end sub

' out of the queue, and on with what comes next. the change before this one
' can't be taken back, its songs would come with it
sub djTakeOut(st as object, out as object)
    if out.Count() > 0
        m.undo = invalid
        djHold(djPutIn(st, out, []))
    end if
    djSee()
    djShow(true)
end sub

' it's done here, and says why
sub djOff(why as string)
    djSwitch(invalid)
    m.dj.line = why
    if m.panel = "dj" then djShow(false) else showCenter(why)
end sub

sub onDjSongs(outcome as string, data as dynamic, seq as integer)
    dj = m.dj
    if seq <> dj.n or dj.ask = invalid then return
    ask = dj.ask
    dj.ask = invalid
    dj.busy = false
    if outcome <> "success"
        why = djRefusal(m.lastHttpCode)
        if why <> ""
            djOff(why)
        else
            dj.line = "Your server didn't answer. It tries again with the next song."
            djShow(false)
        end if
        return
    end if
    if not djFits() then return
    got = djParse(m.baseUrl, data, ask.mode)
    if got.picks.Count() = 0
        dj.line = got.message
    else if dj.book.noOthers
        dj.line = "There are no others that fit, so the same ones stay."
    end if
    st = quNow()
    puts = djTake(dj.book, ask, got, djRows(st), st.orderPos, m.quN)
    if puts.Count() > 0
        plays = []
        for each p in puts
            plays.Push(p.pick.item)
        end for
        rdCarry(plays, m.queue[m.qIndex])
        m.quN = m.quN + puts.Count()
        djHold(djPutIn(st, {}, puts))
    end if
    djSee()
    djShow(puts.Count() > 0)
    if puts.Count() > 0 and m.ranOut and not m.playing
        ' the music had come to its end meanwhile: it goes on with these
        if m.keep <> invalid then m.keep.goOn = false
        audioNext()
    end if
end sub

sub openDj()
    openPanel("dj")
    for i = 0 to m.panelRowsData.Count() - 1
        if m.panelRowsData[i].sel then m.panelIdx = i
    end for
    paintPanel()
    if m.dj.modes = invalid then fireApi("djmodes", "get", djModesPath(), "", 0)
end sub

sub onDjModes(outcome as string, data as dynamic)
    if outcome = "success"
        m.dj.modes = djParseModes(data)
    else
        why = djRefusal(m.lastHttpCode)
        if why = "" then why = "Your server didn't answer."
        m.dj.line = why
    end if
    if m.panel = "dj" then openDjRows()
end sub

' the ways are here: the sheet fills up, on the one that's picked
sub openDjRows()
    buildPanelRows()
    m.panelIdx = 0
    for i = 0 to m.panelRowsData.Count() - 1
        if m.panelRowsData[i].sel then m.panelIdx = i
    end for
    paintPanel()
end sub

sub djAct(act as string)
    if not djFits() then return
    if act = "off"
        djSwitch(invalid)
    else if act = "others"
        m.dj.n = m.dj.n + 1
        m.dj.ask = invalid
        m.dj.busy = false
        st = quNow()
        djTakeOut(st, djOtherSongs(m.dj.book, djRows(st), st.orderPos))
    else if m.dj.modes <> invalid
        for each one in m.dj.modes
            if "way:" + one.id = act then djSwitch(one)
        end for
    end if
end sub

sub askFlow()
    ask = quFlowAsk(quNow())
    if ask = invalid then return
    m.flowN = m.flowN + 1
    m.flow = ask
    showCenterTimed("Putting the songs in order…", 30000&)
    fireApi("flow", "post", quFlowPath(), quFlowBody(ask), m.flowN)
end sub

sub onFlow(outcome as string, data as dynamic, seq as integer)
    if seq <> m.flowN or m.flow = invalid then return
    ask = m.flow
    m.flow = invalid
    words = "Ordered by sound"
    if outcome <> "success"
        words = "Couldn't put the songs in order. Try again."
        if m.lastHttpCode = 404 then words = "To order by sound, update your server."
    else if not quFlowKnows(data)
        words = "Your server hasn't listened to these songs yet."
    else
        got = invalid
        if quMusic() then got = quFlowMerge(quNow(), ask, quFlowIds(data))
        if got = invalid then words = "The queue has changed. It stays as it is." else quTake(got, words)
    end if
    showCenter(words)
end sub

' the music pages' own sheet, over the player (MusicSheet)
sub openAdventure()
    item = m.cur
    if item = invalid or not hmIsIntText(item.itemId) then return
    closePanel()
    if m.sheet = invalid
        m.sheet = CreateObject("roSGNode", "MusicSheet")
        ' this screen stands 300 to the right (MainScene), and
        ' everything it draws is moved back
        m.sheet.translation = [-300, 0]
        m.sheet.observeField("playRequest", "onSheetPlay")
        m.sheet.observeField("closed", "onSheetClosed")
        m.sheet.observeField("deviceRevoked", "onSheetRevoked")
        m.top.appendChild(m.sheet)
    end if
    m.sheet.themeData = m.theme
    m.sheet.baseUrl = m.baseUrl
    m.sheetUp = true
    m.sheet.callFunc("openAdventure", { kind: "song", id: item.itemId, title: item.title, subtitle: item.subtitle })
end sub

' a card that needs an answer comes before the sheet
sub dropSheet()
    if m.sheetUp then m.sheet.callFunc("dismiss")
end sub

sub onSheetClosed()
    m.sheetUp = false
    m.top.setFocus(true)
end sub

sub onSheetPlay()
    beginRequest(m.sheet.playRequest)
end sub

sub onSheetRevoked()
    if m.revoked then return
    m.revoked = true
    m.top.deviceRevoked = true
end sub

' Song info (ItemInfoSheet): the info fetch for the
' current item, its watched pill riding the sheet.
' the pages a song leads to. the shell parks the player and opens them,
' the music plays on
sub openSongAlbum(album as string)
    if album = "" then return
    song = -1
    if m.cur <> invalid and hmIsIntText(m.cur.itemId) then song = int(val(m.cur.itemId))
    m.top.navigateRequest = { destination: "AlbumDetail", id: album, season: -1, episode: -1, highlightTrackId: song, channelName: "" }
end sub

sub onSongArtist(outcome as string, data as dynamic)
    ' closed while the server looked: they went on to something else
    if m.panel <> "more" or m.artistOf = invalid then return
    album = m.artistOf
    m.artistOf = invalid
    page = invalid
    if outcome = "success" then page = muParseAlbumDetail(data)
    if page = invalid or page.primaryArtistId < 0
        openSongAlbum(album)
        return
    end if
    m.top.navigateRequest = { destination: "ArtistDetail", id: iplIntStr(page.primaryArtistId), season: -1, episode: -1, highlightTrackId: -1, channelName: "", seedTitle: page.primaryArtistName, seedArtist: "", seedArt: "" }
end sub

sub openInfoPanel()
    item = m.cur
    if item = invalid then return
    sType = pbInfoServerType(item.itemType)
    if sType = "" then return
    m.infoPanel = {
        phase: "loading", info: invalid, errorText: "",
        watched: false, canWatch: pbInfoCanWatch(item.itemType),
        serverType: sType, itemId: item.itemId, itemType: item.itemType,
        fbTitle: item.title, fbSubtitle: item.subtitle, fbArtwork: item.artwork
    }
    openPanel("info")
    fetchInfo()
end sub

sub fetchInfo()
    ip = m.infoPanel
    if ip = invalid then return
    ip.phase = "loading"
    ip.errorText = ""
    if m.panel = "info"
        buildPanelRows()
        paintPanel()
    end if
    fireApi("info", "get", "/api/player/info/" + ip.serverType + "/" + ip.itemId, "", m.attempt)
end sub

sub onInfoResult(outcome as string, data as dynamic)
    ip = m.infoPanel
    if ip = invalid or m.panel <> "info" then return
    if outcome = "success"
        parsed = vdInfoParse(data)
        if parsed.present
            ip.phase = "ready"
            ip.info = parsed
        else
            ip.phase = "failed"
            ip.errorText = "The server sent something the app can't read."
        end if
    else if outcome = "http_error"
        ip.phase = "failed"
        ip.errorText = vdInfoErrorMessage(m.lastHttpCode, m.lastResponseBody)
    else
        ip.phase = "failed"
        ip.errorText = "Can't reach SoulSync."
    end if
    ' the head repaints too — the answer carries the
    ' title and artwork it shows
    buildPanelRows()
    paintPanel()
end sub

' The watched pill: the flag flips first (the sheet
' reads its own state), the write rides along.
sub toggleInfoWatched()
    ip = m.infoPanel
    item = m.cur
    if ip = invalid or item = invalid then return
    ip.watched = not ip.watched
    fireApi("infowatched", "post", "/api/player/watched", vdMarkWatchedBody(item.itemType, item.itemId, ip.watched, invalid), m.attempt)
    buildPanelRows()
    paintPanel()
end sub

' ------------------------------------------------------------ report a problem
'
' ReportIssueDialog for the playing item (the More
' row's "Report a problem"; the dialog's own title is
' "Report an issue"). The Detail page's dialog is the
' port's blueprint — same card, chips, note and
' buttons; the track variant asks for no copies
' (askCopy is false from now-playing) and submits
' without the video mirror (that mirror gates
' movie / episode / show only).

sub openReport()
    item = m.cur
    if item = invalid then return
    presets = vdIssuePresets(item.itemType)
    m.report = {
        itemType: item.itemType, itemId: item.itemId,
        title: item.title, subtitle: item.subtitle,
        presets: presets, presetIdx: 0, note: "",
        error: "", submitting: false, phase: "form"
    }
    m.repIdx = 0
    m.repDoneAtMs = 0&
    m.repGroup.visible = true
    m.repCard.visible = true
    paintReport()
    focusRepItem(0)
    ' dialog entrance (docs/motion-study.md): fade +
    ' a slight scale settle, no Android in-code spec —
    ' the shell's overlay spec stands in
    m.repCard.opacity = 0.0
    m.repCard.scale = [0.97, 0.97]
    anFade(m.repCard, 1.0, 240.0)
    anScaleTo(m.repCard, 1.0, 260.0)
end sub

sub closeReport()
    m.report = invalid
    m.repItems = []
    m.repDoneAtMs = 0&
    m.repGroup.visible = false
    m.repCard.visible = false
    m.top.setFocus(true)
end sub

function psReportTitleLines() as integer
    rep = m.report
    if rep = invalid or rep.title = "" then return 0
    w = uiTextWidth(rep.title, 13, "regular")
    lines = (w + 1047) \ 1048
    if lines < 1 then lines = 1
    if lines > 2 then lines = 2
    return lines
end function

' The chip flow's height: chips pack left to right at
' 16 px gaps, a row is 58 px at a 74 px pitch.
function psRepChipFlowH() as integer
    rep = m.report
    if rep = invalid then return 0
    x = 0
    rowsUsed = 1
    for each p in rep.presets
        cw = uiTextWidth(p.label, 12, "semibold") + 48
        if x > 0 and x + cw > 1048
            rowsUsed = rowsUsed + 1
            x = 0
        end if
        x = x + cw + 16
    end for
    return (rowsUsed - 1) * 74 + 58
end function

function psReportContentH() as integer
    rep = m.report
    if rep = invalid then return 400
    h = 36 + 44 + 8 + psReportTitleLines() * 34 + 24
    if rep.phase = "done"
        return h + 36 + 36
    end if
    h = h + 28 + 16 + psRepChipFlowH()
    h = h + 24 + 32 + 110
    if rep.error <> "" then h = h + 46
    return h + 24 + 72 + 36
end function

sub paintReport()
    rep = m.report
    group = m.repCard
    while group.getChildCount() > 0
        group.removeChild(group.getChild(0))
    end while
    m.repItems = []
    if rep = invalid then return
    cardW = 1120
    cardH = psReportContentH()
    cardX = (1920 - cardW) \ 2
    cardY = (1080 - cardH) \ 2
    group.translation = [cardX, cardY]
    group.scaleRotateCenter = [cardW \ 2, cardH \ 2]
    ' the dialog's own card colour (0xFF161822 in
    ' Android, whatever the theme)
    group.appendChild(uiRound(0, 0, cardW, cardH, 36, "0x161822FF"))
    group.appendChild(uiRing(0, 0, cardW, cardH, 36, 2, "0xFFFFFF1F"))
    cx = 36
    cw = cardW - 72
    y = 36
    group.appendChild(uiLabel("Report an issue", cx, y, cw, 44, 19, "bold", "0xFFFFFFFF", "left"))
    y = y + 44 + 8
    if rep.title <> ""
        group.appendChild(uiParagraph(rep.title, cx, y, cw, 13, 17, 2, "regular", m.theme.text_secondary))
        y = y + psReportTitleLines() * 34
    end if
    y = y + 24
    if rep.phase = "done"
        group.appendChild(uiLabel("Sent. Thanks for flagging it.", cx, y, cw, 36, 15, "semibold", "0x8FF0B3FF", "left"))
        return
    end if
    group.appendChild(uiLabel("WHAT'S WRONG?", cx, y, cw, 28, 11.5, "bold", m.theme.text_secondary, "left"))
    y = y + 28 + 16
    ' the category chips, flowing
    chipX = 0
    chipRowY = y
    for i = 0 to rep.presets.Count() - 1
        p = rep.presets[i]
        chw = uiTextWidth(p.label, 12, "semibold") + 48
        if chipX > 0 and chipX + chw > cw
            chipX = 0
            chipRowY = chipRowY + 74
        end if
        cg = uiGroup(cx + chipX, chipRowY)
        cg.focusable = true
        bgC = "0xFFFFFF0F"
        ringC = "0xFFFFFF24"
        txtC = "0xFFFFFFD9"
        if i = rep.presetIdx
            bgC = thAlpha(m.theme.accent, "47")
            ringC = m.theme.accent
            txtC = "0xFFFFFFFF"
        end if
        cbg = uiRound(0, 0, chw, 58, 29, bgC)
        cg.appendChild(cbg)
        cring = uiRing(0, 0, chw, 58, 29, 2, ringC)
        cg.appendChild(cring)
        wash = uiRound(0, 0, chw, 58, 29, "0xFFFFFF00")
        cg.appendChild(wash)
        clbl = uiLabel(p.label, 0, 0, chw, 58, 12, "semibold", txtC, "center")
        cg.appendChild(clbl)
        group.appendChild(cg)
        m.repItems.Push({ node: cg, kind: "chip", cx: cx + chipX + chw \ 2, cy: chipRowY + 29, parts: { wash: wash, label: clbl, ring: cring, selected: (i = rep.presetIdx) } })
        chipX = chipX + chw + 16
    end for
    y = y + psRepChipFlowH() + 24
    group.appendChild(uiLabel("Details (optional)", cx, y, cw, 32, 13, "semibold", "0xFFFFFFFF", "left"))
    y = y + 32
    ' the note box: the field's words or its hint
    ng = uiGroup(cx, y)
    ng.focusable = true
    nring = uiRing(0, 0, cw, 110, 16, 2, "0xFFFFFF24")
    ng.appendChild(nring)
    noteTxt = rep.note
    noteC = "0xFFFFFFFF"
    if noteTxt = ""
        noteTxt = "Timestamp, language, or what went wrong…"
        noteC = "0xFFFFFF59"
    end if
    nlbl = uiParagraph(noteTxt, 24, 16, cw - 48, 13.5, 18, 3, "regular", noteC)
    ng.appendChild(nlbl)
    group.appendChild(ng)
    m.repItems.Push({ node: ng, kind: "note", cx: cx + cw \ 2, cy: y + 55, parts: { ring: nring } })
    y = y + 110
    if rep.error <> ""
        y = y + 14
        group.appendChild(uiLabel(rep.error, cx, y, cw, 32, 13, "regular", "0xFF7B7BFF", "left"))
        y = y + 32
    end if
    y = y + 24
    ' the buttons, right-aligned: Cancel, then Submit
    subW = uiTextWidth("Submit issue", 14, "semibold") + 56
    if rep.submitting then subW = uiTextWidth("Submitting…", 14, "semibold") + 56
    canW = uiTextWidth("Cancel", 14, "semibold") + 56
    subX = cx + cw - subW
    canX = subX - 16 - canW
    cg2 = uiGroup(canX, y)
    cg2.focusable = true
    cwash = uiRound(0, 0, canW, 72, 36, "0xFFFFFF14")
    cg2.appendChild(cwash)
    clbl2 = uiLabel("Cancel", 0, 0, canW, 72, 14, "semibold", "0xFFFFFFFF", "center")
    cg2.appendChild(clbl2)
    group.appendChild(cg2)
    m.repItems.Push({ node: cg2, kind: "cancel", cx: canX + canW \ 2, cy: y + 36, parts: { wash: cwash, label: clbl2 } })
    sg = uiGroup(subX, y)
    sg.focusable = true
    sbg = uiRound(0, 0, subW, 72, 36, m.theme.accent)
    sg.appendChild(sbg)
    slbl = uiLabel("Submit issue", 0, 0, subW, 72, 14, "semibold", "0xFFFFFFFF", "center")
    if rep.submitting then slbl.text = "Submitting…"
    sg.appendChild(slbl)
    group.appendChild(sg)
    m.repItems.Push({ node: sg, kind: "submit", cx: subX + subW \ 2, cy: y + 36, parts: { bg: sbg, label: slbl } })
    styleRepFocus()
end sub

' The dialog's focus styling: a chip's focus is its
' wash + ring, the note's its ring, Cancel's its wash,
' Submit's the inverted pill (the Detail dialog's
' vocabulary).
sub styleRepFocus()
    rep = m.report
    if rep = invalid then return
    locked = rep.submitting
    for i = 0 to m.repItems.Count() - 1
        e = m.repItems[i]
        focused = (i = m.repIdx) and not locked
        p = e.parts
        if e.kind = "chip"
            if focused
                uiTint(p.wash, "0xFFFFFF30")
                uiTint(p.ring, "0xFFFFFFFF")
            else if p.selected
                uiTint(p.wash, "0xFFFFFF00")
                uiTint(p.ring, m.theme.accent)
            else
                uiTint(p.wash, "0xFFFFFF00")
                uiTint(p.ring, "0xFFFFFF24")
            end if
        else if e.kind = "note"
            if focused
                uiTint(p.ring, "0xFFFFFFFF")
            else
                uiTint(p.ring, "0xFFFFFF24")
            end if
        else if e.kind = "cancel"
            if focused
                uiTint(p.wash, "0xFFFFFFFF")
                p.label.color = "0x0B0D14FF"
            else
                uiTint(p.wash, "0xFFFFFF14")
                p.label.color = "0xFFFFFFFF"
            end if
        else if e.kind = "submit"
            if focused
                uiTint(p.bg, "0xFFFFFFFF")
                p.label.color = "0x0B0D14FF"
            else
                uiTint(p.bg, m.theme.accent)
                p.label.color = "0xFFFFFFFF"
            end if
        end if
    end for
end sub

sub focusRepItem(idx as integer)
    if idx < 0 or idx >= m.repItems.Count() then return
    m.repIdx = idx
    styleRepFocus()
    m.repItems[idx].node.setFocus(true)
end sub

sub onRepFocus()
    fc = m.repCard.focusedChild
    if fc = invalid then return
    for i = 0 to m.repItems.Count() - 1
        if fc.isSameNode(m.repItems[i].node)
            if m.repIdx <> i
                m.repIdx = i
                styleRepFocus()
            end if
            return
        end if
    end for
end sub

' Up / down walk rows by centre distance (the Detail
' sheet's rule); left / right walk the flat order.
sub repMove(key as string)
    n = m.repItems.Count()
    if n = 0 then return
    cur = m.repItems[m.repIdx]
    if key = "left" or key = "right"
        d = 1
        if key = "left" then d = -1
        j = m.repIdx + d
        if j >= 0 and j < n then focusRepItem(j)
        return
    end if
    best = -1
    bestScore = 0
    for i = 0 to n - 1
        if i <> m.repIdx
            e = m.repItems[i]
            dy = e.cy - cur.cy
            inDir = (key = "up" and dy < -4) or (key = "down" and dy > 4)
            if inDir
                score = abs(e.cx - cur.cx) * 4 + abs(dy)
                if best < 0 or score < bestScore
                    best = i
                    bestScore = score
                end if
            end if
        end if
    end for
    if best >= 0 then focusRepItem(best)
end sub

sub repActivate()
    rep = m.report
    if rep = invalid or rep.submitting then return
    e = m.repItems[m.repIdx]
    if e.kind = "chip"
        rep.presetIdx = psRepChipOrder(m.repIdx)
        paintReport()
        focusRepItem(m.repIdx)
    else if e.kind = "note"
        psOpenKeyboard("reportnote")
    else if e.kind = "cancel"
        closeReport()
    else if e.kind = "submit"
        psSubmitReport()
    end if
end sub

' The chips are the items list's first entries, in
' preset order — a chip item's preset index is its
' position among the chips.
function psRepChipOrder(itemIdx as integer) as integer
    n = 0
    for i = 0 to itemIdx
        if m.repItems[i].kind = "chip" then n = n + 1
    end for
    return n - 1
end function

sub psSubmitReport()
    rep = m.report
    if rep = invalid or rep.submitting then return
    rep.submitting = true
    rep.error = ""
    paintReport()
    preset = rep.presets[rep.presetIdx]
    posSec = int(m.posMs \ 1000&)
    body = vdIssueBody(rep.itemType, rep.itemId, rep.title, rep.subtitle, preset.category, hmTrim(rep.note), posSec, "")
    fireApi("reportsubmit", "post", "/api/player/issues", body, m.attempt)
end sub

sub onReportSubmitResult(outcome as string)
    rep = m.report
    if rep = invalid or not rep.submitting then return
    rep.submitting = false
    if outcome = "success"
        rep.phase = "done"
        m.repDoneAtMs = psNowMs() + 900&
        paintReport()
    else
        rep.error = "Couldn't submit issue. Try again."
        paintReport()
        focusRepItem(m.repIdx)
    end if
end sub

function reportKey(key as string, press as boolean) as boolean
    if not press then return true
    rep = m.report
    if rep = invalid then return true
    if rep.phase = "done" then return true
    if key = "back"
        if not rep.submitting then closeReport()
        return true
    end if
    if rep.submitting then return true
    if key = "up" or key = "down" or key = "left" or key = "right"
        repMove(key)
        return true
    end if
    if key = "OK"
        repActivate()
        return true
    end if
    return true
end function

' ------------------------------------------------------------ the text keyboard
'
' The Detail page's keyboard, transplanted: the
' MiniKeyboard plus a Done button. Back commits (the
' platform keyboard has no cancel of its own — the
' surfaces that want a discard carry their own).

function psTextBox() as dynamic
    tb = invalid
    if m.kb <> invalid
        tb = m.kb.textEditBox
        if tb = invalid then tb = m.kb.findNode("textEditBox")
    end if
    return tb
end function

sub psOpenKeyboard(field as string)
    m.kbField = field
    m.kbOpen = true
    tb = psTextBox()
    m.kbTitle.text = "Details (optional)"
    m.kbTitle.font = uiFont(20, "bold")
    m.kbTitle.color = "0xFFFFFFFF"
    if tb <> invalid
        startText = ""
        if m.report <> invalid then startText = m.report.note
        tb.text = startText
        tb.hintText = "Timestamp, language, or what went wrong…"
    end if
    psStyleKbDone(false)
    m.kbGroup.visible = true
    if m.kb <> invalid then m.kb.setFocus(true)
end sub

sub psCloseKeyboard(commit as boolean)
    text = ""
    tb = psTextBox()
    if tb <> invalid then text = tb.text
    m.kbGroup.visible = false
    m.kbOpen = false
    field = m.kbField
    m.kbField = ""
    if commit
        if field = "reportnote"
            if m.report <> invalid
                m.report.note = text
                paintReport()
                ' land back on the note field
                for i = 0 to m.repItems.Count() - 1
                    if m.repItems[i].kind = "note" then focusRepItem(i)
                end for
            end if
        end if
    else
        ' no commit (a park): focus returns to the
        ' surface underneath
        if field = "reportnote" and m.report <> invalid
            focusRepItem(m.repIdx)
        else if m.panel <> ""
            focusPanelRow(m.panelIdx)
        end if
    end if
end sub

sub psStyleKbDone(focused as boolean)
    if focused
        m.kbDoneBg.color = m.theme.accent_light
        m.kbDoneBtn.scale = [1.08, 1.08]
        m.kbDoneBtn.scaleRotateCenter = [110, 28]
    else
        m.kbDoneBg.color = "0xFFFFFFFF"
        m.kbDoneBtn.scale = [1.0, 1.0]
    end if
end sub

sub onKbDoneFocus()
    if m.kbDoneBtn.hasFocus() then psStyleKbDone(true)
end sub

function kbKey(key as string, press as boolean) as boolean
    if key = "back"
        if press then psCloseKeyboard(true)
        return true
    end if
    if not press then return true
    doneFocused = m.kbDoneBtn.hasFocus()
    if key = "down" and not doneFocused
        psStyleKbDone(true)
        m.kbDoneBtn.setFocus(true)
        return true
    end if
    if key = "up" and doneFocused
        psStyleKbDone(false)
        if m.kb <> invalid then m.kb.setFocus(true)
        return true
    end if
    if key = "OK" and doneFocused
        psCloseKeyboard(true)
        return true
    end if
    return false
end function

' ------------------------------------------------------------ the visualizer
'
' The surface lives in the cover box (112, 96, 800 x
' 800): the near-black field Android draws on, the
' artwork dimmed under it (its blurred backdrop, as
' close as the platform gets), then the theme's nodes.
' The frame timer steps pbVizFrame with the song's level
' at its spot and re-poses the nodes; nothing here runs
' while the surface is down.

sub paintVizSurface(group as object)
    item = m.cur
    themes = pbVizThemes()
    kind = themes[m.vizThemeIdx].id
    vg = uiGroup(112, 96)
    vg.appendChild(uiRound(0, 0, 800, 800, 40, "0x07080FFF"))
    if item <> invalid and item.artwork <> ""
        a = uiArt(item.artwork, 0, 0, 800, 800, 40, "")
        a.group.opacity = 0.22
        vg.appendChild(a.group)
    end if
    nodes = { kind: kind, bars: [], capsT: [], capsB: [], rings: [], dots: [], centre: invalid }
    if kind = "barscope"
        ' 56 bars across the middle band (drawBarscope):
        ' flat AccentLight where Android grades
        ' AccentLight → Accent → Accent 0.16 (a
        ' gradient has no rectangle form)
        nodes.centre = uiRect(0, 415, 800, 2, "0xFFFFFF24")
        vg.appendChild(nodes.centre)
        bw = 800.0 / 56.0
        for i = 0 to 55
            bx = int(i * bw + bw * 0.18)
            bwid = int(bw * 0.64)
            if bwid < 2 then bwid = 2
            bar = uiRound(bx, 414, bwid, 2, 2, m.theme.accent_light)
            vg.appendChild(bar)
            nodes.bars.Push(bar)
            capT = uiRect(bx, 410, bwid, 3, "0xFFFFFF47")
            vg.appendChild(capT)
            nodes.capsT.Push(capT)
            capB = uiRect(bx, 418, bwid, 3, "0xFFFFFF47")
            vg.appendChild(capB)
            nodes.capsB.Push(capB)
        end for
    else if kind = "tunnel"
        ' 14 rings breathing out from the centre
        ' (drawTunnel); a ring is a 9-patch outline
        ' resized per frame
        for i = 0 to 13
            ring = uiRing(392, 392, 16, 16, 8, 2, m.theme.accent)
            vg.appendChild(ring)
            nodes.rings.Push(ring)
        end for
    else if kind = "dotplane"
        ' the 16 x 10 dot field (drawDotPlane)
        for i = 0 to 159
            d = uiRound(0, 0, 6, 6, 3, m.theme.accent)
            vg.appendChild(d)
            nodes.dots.Push(d)
        end for
    end if
    group.appendChild(vg)
    m.vizNodes = nodes
    m.vizGroup = vg
    ' a repaint shows where it was, playing or paused
    poseViz(m.vizState)
    ' Android crossfades the surface in over 260 ms —
    ' on a toggle or a theme / item change, not on the
    ' face's routine repaints (the sleep chip's
    ' countdown repaints the face every second)
    paintKey = kind + "|" + item.itemId
    if m.vizPaintKey = paintKey
        vg.opacity = 1.0
    else
        m.vizPaintKey = paintKey
        vg.opacity = 0.0
        anFade(vg, 1.0, 260.0)
    end if
end sub

' The frame timer lives only while the visualizer is
' composed (Android's frame loop exists only while
' the visualizer is on screen): an audio item up, the
' viz toggled on, the player not parked. Everything
' that changes one of those calls this; onVizTick's
' own guards stay as backstops, and finishClose /
' stopSession keep their outright stops.
sub updateVizTimer()
    skinSay()
    want = m.showViz and not m.parked and m.cur <> invalid and not m.cur.isVideo
    if want
        m.vizTimer.control = "start"
    else
        m.vizTimer.control = "stop"
    end if
end sub

sub onVizTick()
    if not m.showViz or m.vizNodes = invalid then return
    if m.cur = invalid or m.cur.isVideo then return
    if m.parked then return
    if not m.playing
        ' it stands still with the song
        m.vizSeen.posMs = -1&
        return
    end if
    level = pbVizLevelAt(m.vizLevels, pbVizPos(m.vizSeen, m.posMs, psNowMs()), m.durMs)
    m.vizState = pbVizFrame(m.vizState, 0.1, true, level)
    poseViz(m.vizState)
end sub

' the theme's nodes at a frame
sub poseViz(st as object)
    nodes = m.vizNodes
    t = st.timeSec
    beat = st.beat
    if nodes.kind = "barscope"
        cy = 416.0
        maxH = 800.0 * 0.42
        for i = 0 to 55
            b = (i * 64) \ 56
            v = st.bands[b]
            bh = v * maxH
            if bh < 3.0 then bh = 3.0
            bar = nodes.bars[i]
            bar.translation = [bar.translation[0], int(cy - bh)]
            bar.height = int(bh * 2)
            pk = st.peaks[i]
            py = pk * maxH
            if py < 3.0 then py = 3.0
            capA = 0.28 + pk * 0.45 + beat * 0.27
            if capA > 1.0 then capA = 1.0
            capHex = psAlphaHex(capA)
            capT = nodes.capsT[i]
            capT.translation = [capT.translation[0], int(cy - py - 3)]
            capT.color = "0xFFFFFF" + capHex
            capB = nodes.capsB[i]
            capB.translation = [capB.translation[0], int(cy + py + 0.5)]
            capB.color = "0xFFFFFF" + psAlphaHex(capA * 0.7)
        end for
        lineA = 0.14 + beat * 0.18
        if lineA > 1.0 then lineA = 1.0
        nodes.centre.color = "0xFFFFFF" + psAlphaHex(lineA)
    else if nodes.kind = "tunnel"
        pal = [m.theme.accent, m.theme.accent_light, "0x38BDF8FF"]
        for i = 0 to 13
            prog = i / 14.0 + st.phase
            prog = prog - int(prog)
            band = st.bands[(i * 4) mod 64]
            rr = (prog ^ 1.6) * 416.0 * (1.0 + band * 0.12)
            if rr < 8.0 then rr = 8.0
            ring = nodes.rings[i]
            d = int(rr * 2)
            ring.translation = [int(400 - rr), int(400 - rr)]
            ring.width = d
            ring.height = d
            aF = ((1.0 - prog) * 0.2 + prog * 0.7) * (0.45 + band * 0.55)
            if aF > 1.0 then aF = 1.0
            ci = 0
            if i mod 3 = 0 then ci = 2
            if i mod 3 <> 0 and i mod 2 = 0 then ci = 1
            uiTint(ring, pal[ci])
            ring.opacity = aF
        end for
    else if nodes.kind = "dotplane"
        idx = 0
        for rI = 0 to 9
            depth = (rI + 1) / 10.0
            yBase = 800.0 * (0.30 + depth * depth * 0.62)
            spread = 0.38 + depth * 0.62
            for cI = 0 to 15
                u = cI / 15.0 - 0.5
                x = 400.0 + u * 800.0 * spread
                band = st.bands[(cI * 4 + rI) mod 64]
                lift = (band * 56.0 + sin(t * 2.0 + cI * 0.5 + rI * 0.6) * 8.0) * depth
                rad = (2.2 + band * 5.5 + beat * 2.0) * depth
                if rad < 1.0 then rad = 1.0
                d = nodes.dots[idx]
                dd = int(rad * 2)
                if dd < 2 then dd = 2
                d.translation = [int(x - rad), int(yBase - lift - rad)]
                d.width = dd
                d.height = dd
                if band > 0.55
                    uiTint(d, m.theme.accent_light)
                    d.opacity = 0.9
                else
                    uiTint(d, m.theme.accent)
                    aF = 0.35 + depth * 0.5
                    if aF > 1.0 then aF = 1.0
                    d.opacity = aF
                end if
                idx = idx + 1
            end for
        end for
    end if
end sub

' An alpha fraction as two hex digits, for the
' Rectangle colours the frame painter writes.
function psAlphaHex(f as float) as string
    v = int(f * 255.0 + 0.5)
    if v < 0 then v = 0
    if v > 255 then v = 255
    digits = "0123456789ABCDEF"
    return mid(digits, (v \ 16) + 1, 1) + mid(digits, (v mod 16) + 1, 1)
end function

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
    changePrefs({ eq_enabled: true, eq_preset: "custom", eq_custom: pbEqFormatCustom(gains) })
    buildPanelRows()
    paintPanel()
end sub

' ------------------------------------------------------------ keys

function onKeyEvent(key as string, press as boolean) as boolean
    holdRelease()
    if not press then return false
    if m.closing then return true
    ' someone's there: an ended video stays (the stars, the card)
    if m.endRet <> invalid
        m.endRet = pbEndReturnAfterKey(m.endRet, press)
        paintEndReturn(0&)
    end if
    ' parked: only the PiP's own keys live here (the sheets that
    ' may be pending run their timers invisibly and auto-answer;
    ' their key routes would paint and focus invisible chrome)
    if m.parked then return parkKey(key)
    if m.kbOpen then return kbKey(key, press)
    if m.report <> invalid then return reportKey(key, press)
    if m.ask <> invalid then return askKey(key)
    if m.choice <> invalid then return choiceKey(key)
    if m.stillWatching then return stillKey(key)
    if m.errorCard <> invalid then return errorKey(key)
    if m.vm <> invalid then return vmKey(key)
    if m.panel <> ""
        if key = "play" and m.cur <> invalid
            ' the remote's play/pause works over a sheet too: a
            ' volume or a language is picked by ear
            togglePlayPause()
            paintVolume()
            return true
        end if
        if m.panel = "chapters"
            if key = "back" then closePanel()
            if key = "left" then chapMove(-1)
            if key = "right" then chapMove(1)
            if key = "OK" then chapActivate()
            return true
        end if
        if key = "back"
            if m.panel = "looks"
                ' only looked at: the one from before comes back
                openPanel("more")
                skinUse(skinPicked(m.eqPrefs))
                restoreMoreFocus()
            else if m.panel = "dj"
                openPanel("more")
                restoreMoreFocus()
            else if m.panelFromMore and (m.panel = "eq" or m.panel = "plist" or m.panel = "info" or m.panel = "queue")
                ' a sheet opened from the More panel
                ' dismisses back onto it (the sub-sheets
                ' stack over the still-open panel)
                openPanel("more")
                restoreMoreFocus()
            else
                closePanel()
            end if
            return true
        end if
        if key = "options" and m.panel = "queue"
            closePanel()
            return true
        end if
        if key = "up" then panelMove(-1)
        if key = "down" then panelMove(1)
        if key = "left" then panelSide(-1)
        if key = "right" then panelSide(1)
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

function errorKey(key as string) as boolean
    ec = m.errorCard
    if ec = invalid then return true
    pills = errorPills()
    if key = "left"
        if ec.idx > 0
            ec.idx = ec.idx - 1
            styleErrorPills()
            focusErrorPill(ec.idx)
        end if
    else if key = "right"
        if ec.idx < pills.Count() - 1
            ec.idx = ec.idx + 1
            styleErrorPills()
            focusErrorPill(ec.idx)
        end if
    else if key = "OK"
        activateErrorPill()
    else if key = "back"
        m.errorCard = invalid
        m.errGroup.visible = false
        closePlayer()
    end if
    return true
end function

function askKey(key as string) as boolean
    if key = "back"
        cancelAsk()
        return true
    end if
    if key = "up" or key = "down"
        m.askIdx = 1 - m.askIdx
        styleAskRows()
        focusAskRow(m.askIdx)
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
        styleStillRows()
        focusStillRow(m.stillIdx)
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
            m.top.setFocus(true)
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
    ' the end-of-title stars hold the remote while focused;
    ' Up with the controls hidden takes them (EndRating's
    ' RateAtEndFocus)
    if rateKey(key) then return true
    ' a scrub preview owns the keys while it runs: more
    ' presses grow it, OK / Down commit it, Back cancels
    if m.preview <> invalid
        if key = "left"
            previewPress(-1)
        else if key = "right"
            previewPress(1)
        else if key = "OK" or key = "down"
            commitPreview()
            if key = "down" and m.zone = "seek"
                m.zone = "buttons"
                paintTransport()
                paintSeek()
            end if
        else if key = "back"
            cancelPreview()
        else if key = "play"
            commitPreview()
            togglePlayPause()
            showHud(true)
        end if
        return true
    end if
    if key = "back"
        if m.popup <> ""
            m.popup = ""
            paintSkip()
            paintUpNextCard()
            paintChip()
        else if m.hud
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
    if m.popup <> ""
        ' an over-picture popup holds the focus: Up / Down
        ' walk the chain, OK presses it, Back (above)
        ' releases it
        chain = popupChain()
        idx = -1
        for i = 0 to chain.Count() - 1
            if chain[i] = m.popup then idx = i
        end for
        if key = "OK"
            activatePopup()
        else if key = "up"
            if idx >= 0 and idx < chain.Count() - 1
                m.popup = chain[idx + 1]
                paintSkip()
                paintUpNextCard()
                paintChip()
            end if
        else if key = "down"
            if idx > 0
                m.popup = chain[idx - 1]
            else
                m.popup = ""
            end if
            paintSkip()
            paintUpNextCard()
            paintChip()
        end if
        return true
    end if
    if not m.hud
        if key = "right"
            skipBy(10000&)
            showHud(true)
        else if key = "left"
            skipBy(-10000&)
            showHud(true)
        else if key = "up"
            ' Up from the picture reaches the popups
            ' first (the overlay's focus order); with
            ' none live it opens the deck
            chain = popupChain()
            if chain.Count() > 0
                m.popup = chain[0]
                paintSkip()
                paintUpNextCard()
                paintChip()
            else
                showHud(true)
            end if
        else if key = "OK" or key = "down"
            showHud(true)
        end if
        return true
    end if
    ' the HUD is up
    pokeHud()
    if key = "left"
        if m.zone = "seek"
            previewPress(-1)
        else if m.btnIdx > 0
            m.btnIdx = m.btnIdx - 1
            paintTransport()
        end if
    else if key = "right"
        if m.zone = "seek"
            previewPress(1)
        else if m.btnIdx < m.btns.Count() - 1
            m.btnIdx = m.btnIdx + 1
            paintTransport()
        end if
    else if key = "up"
        if m.zone = "buttons"
            m.zone = "seek"
            paintTransport()
            paintSeek()
        else if m.zone = "seek"
            chain = popupChain()
            if chain.Count() > 0
                m.popup = chain[0]
                paintSkip()
                paintUpNextCard()
                paintChip()
            end if
        end if
    else if key = "down"
        if m.zone = "seek"
            m.zone = "buttons"
            paintTransport()
            paintSeek()
        else if vmCanOpen()
            ' Down off the action bar opens the video
            ' More panel (the overlay's peek-row path:
            ' focus leaving the buttons downward lands
            ' on the peek row, whose focus opens it)
            openVmPanel()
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

function audioChipLive() as boolean
    item = m.cur
    if item = invalid then return false
    return (item.itemType = "audiobook" or item.itemType = "podcast_episode") and pbChipLive(item.resumedFromMs, m.posMs)
end function

function audioKey(key as string) as boolean
    if m.preview <> invalid
        if key = "left"
            previewPress(-1)
        else if key = "right"
            previewPress(1)
        else if key = "OK" or key = "down"
            commitPreview()
        else if key = "back"
            cancelPreview()
        end if
        return true
    end if
    if key = "back" and m.zone = "lyrics"
        ' picking a line: Back is the buttons again, the
        ' lyrics follow the song
        m.zone = "buttons"
        paintTransport()
        paintLyrics()
        return true
    end if
    if (key = "left" or key = "right") and (m.zone = "lyrics" or m.zone = "queue") and middleSwitch(key)
        return true
    end if
    if key = "back"
        ' Android: Back on the audio sheet dismisses the sheet
        ' only (PlayerShell.kt:472 — showAudioSheet = false);
        ' the session keeps playing under browsing and the
        ' shell draws the mini bar. The session's real exits
        ' are the bar's Stop and the More panel's Stop.
        enterPark()
        return true
    end if
    if key = "play"
        togglePlayPause()
        return true
    end if
    ' a roku keeps * for its own options as long as anything plays, even
    ' paused (seen on a stick, OS 16.0.4): Right does the same. * still comes
    ' through on others
    if (key = "options" or key = "right") and m.zone = "queue"
        m.panelFromMore = false
        openQueueMenu(m.queueIdx)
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
            previewPress(-1)
        else if m.zone = "buttons" and m.btnIdx > 0
            m.btnIdx = m.btnIdx - 1
            paintTransport()
        end if
        return true
    end if
    if key = "right"
        if m.zone = "seek"
            previewPress(1)
        else if m.zone = "buttons" and m.btnIdx < m.btns.Count() - 1
            m.btnIdx = m.btnIdx + 1
            paintTransport()
        end if
        return true
    end if
    if key = "up"
        if m.zone = "seek"
            if audioChipLive()
                m.zone = "chip"
                paintAudioFace()
            end if
        else if m.zone = "buttons"
            m.zone = "seek"
            paintTransport()
        else if m.zone = "queue"
            m.zone = "buttons"
            paintAudioQueue()
        else if m.zone = "lyrics"
            ' back through the lines; above the first, the buttons
            if m.lyricSel > 0
                m.lyricSel = m.lyricSel - 1
            else
                m.zone = "buttons"
                paintTransport()
            end if
            paintLyrics()
        end if
        return true
    end if
    if key = "down"
        if m.zone = "chip"
            m.zone = "seek"
            paintAudioFace()
        else if m.zone = "seek"
            m.zone = "buttons"
            paintTransport()
        else if m.zone = "buttons" and m.middleShown = "lyrics"
            ' into the lyrics, at the line being sung
            m.zone = "lyrics"
            m.lyricSel = pbLyricIndex(m.lyrics, m.posMs)
            if m.lyricSel < 0 then m.lyricSel = 0
            paintTransport()
            paintLyrics()
        else if m.zone = "lyrics"
            if m.lyricSel < m.lyrics.Count() - 1
                m.lyricSel = m.lyricSel + 1
                paintLyrics()
            end if
        else if m.zone = "buttons" and m.orderPos < m.order.Count() - 1
            m.zone = "queue"
            m.queueIdx = 0
            paintAudioQueue()
        else if m.zone = "queue"
            if m.queueIdx < m.order.Count() - 2 - m.orderPos
                m.queueIdx = m.queueIdx + 1
                paintAudioQueue()
            end if
        end if
        return true
    end if
    if key = "OK"
        if m.zone = "chip"
            m.zone = "seek"
            startOverCurrent()
        else if m.zone = "seek"
            togglePlayPause()
        else if m.zone = "buttons"
            activateButton()
        else if m.zone = "lyrics"
            ' play from the picked line (plain lyrics have no time)
            if m.lyricSel >= 0 and m.lyricSel < m.lyrics.Count()
                at = m.lyrics[m.lyricSel].ms
                if at >= 0 then seekToMs(at)
            end if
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

' ------------------------------------------------------------ rate at the end
'
' RateAtEnd.kt on the TV: small stars at the bottom when
' the credits start (by their marker) or when it ends,
' never over the scene after the credits. Nothing takes
' the focus: Up (controls hidden) reaches the stars, Left /
' Right set half stars and save once they settle (0.9 s),
' OK saves now, Down or Back hand the remote back. Unused
' for 30 s it fades and isn't asked again on this player.
' Writing a review stays on the phone and web (a remote
' is no keyboard).

sub rateTick(now as longinteger)
    item = m.cur
    if item = invalid then return
    key = item.itemType + ":" + item.itemId
    moment = pbRateMoment(item.itemType, item.isLiveGuide, m.markers, m.posMs, m.ended)
    r = m.rate
    if r <> invalid and r.key <> key
        rateHide()
        r = invalid
    end if
    if moment and r = invalid and not m.rateTimedOut.DoesExist(key)
        m.rate = {
            key: key, phase: "loading", rating: invalid, serverAsks: invalid, asked: false,
            show: "none", asking: false, stars: 0.0, focused: false, shownAtMs: 0&, saveAtMs: 0&, paintedHud: false
        }
        if m.rateSocial = invalid then fireApi("ratesocial", "get", "/api/player/social", "", m.attempt)
        fireApi("rating", "get", pbRatingPath(item.itemType, item.itemId), "", m.attempt)
        return
    end if
    if r = invalid then return
    if r.saveAtMs > 0& and now >= r.saveAtMs then rateSave()
    if r.phase <> "shown" then return
    if not moment
        rateHide()
        return
    end if
    ' its 30 seconds: running only while nobody's on the stars
    if r.focused
        r.shownAtMs = now
    else if now - r.shownAtMs > 30000&
        m.rateTimedOut[key] = true
        rateHide()
        r.phase = "done"
        return
    end if
    ' the controls coming and going move it
    if r.paintedHud <> m.hud then paintRate()
end sub

' both answers in (the social prefs, the title's rating):
' ask the server when there's no rating yet, then show
sub rateDecide()
    r = m.rate
    item = m.cur
    if r = invalid or item = invalid or r.phase <> "loading" then return
    if m.rateSocial = invalid or r.rating = invalid then return
    inParty = (item.partyId <> "")
    if not r.asked and pbRateAskServer(m.rateSocial, inParty, r.rating)
        r.asked = true
        fireApi("rateprompt", "post", "/api/player/ratings/prompt", pbRatePromptBody(item), m.attempt)
        return
    end if
    r.show = pbRateShow(m.rateSocial, inParty, r.rating, r.serverAsks)
    if r.show = "none"
        r.phase = "done"
        return
    end if
    ' started by asking: the stars stay the stars after a rating
    r.asking = (r.show = "ask")
    r.stars = r.rating.stars
    r.phase = "shown"
    r.shownAtMs = psNowMs()
    paintRate()
end sub

function rateVisible() as boolean
    r = m.rate
    return r <> invalid and r.phase = "shown" and m.panel = "" and m.vm = invalid and m.ask = invalid and m.choice = invalid and not m.stillWatching and m.errorCard = invalid
end function

function rateKey(key as string) as boolean
    r = m.rate
    if r = invalid or r.phase <> "shown" then return false
    if not r.focused
        if key = "up" and not m.hud and m.preview = invalid and rateVisible()
            r.focused = true
            paintRate()
            return true
        end if
        return false
    end if
    if key = "left" or key = "right"
        v = pbStarKey(r.stars, key = "right")
        if v >= 0
            r.stars = v
            ' a cleared row isn't saved (RatingsHub.rate: only a value saves)
            if v > 0 then r.saveAtMs = psNowMs() + 900& else r.saveAtMs = 0&
            paintRate()
        end if
        return true
    end if
    if key = "OK"
        if r.stars > 0 then rateSave()
        return true
    end if
    if key = "down" or key = "back"
        r.focused = false
        paintRate()
        return true
    end if
    ' nothing above the stars: stay put
    return key = "up"
end function

sub rateSave()
    r = m.rate
    item = m.cur
    if r = invalid or item = invalid then return
    r.saveAtMs = 0&
    if r.stars <= 0 then return
    fireApi("ratesave", "put", pbRatingPath(item.itemType, item.itemId), pbRatingBody(r.stars, item), m.attempt)
end sub

sub rateHide()
    r = m.rate
    if r <> invalid
        if r.saveAtMs > 0& then rateSave()
        r.focused = false
    end if
    if m.rateGroup <> invalid then m.rateGroup.visible = false
    m.rate = invalid
end sub

' the strip: black 0.55 / 0.62 on a 16 dp radius, the
' words, then five stars (22 dp), centred at the bottom,
' above the controls while they're up; the focus is a
' white ring
sub paintRate()
    if m.rateGroup = invalid
        m.rateGroup = uiGroup(0, 0)
        m.top.appendChild(m.rateGroup)
    end if
    g = m.rateGroup
    while g.getChildCount() > 0
        g.removeChild(g.getChild(0))
    end while
    r = m.rate
    item = m.cur
    if r = invalid or item = invalid or not rateVisible()
        g.visible = false
        return
    end if
    g.visible = true
    r.paintedHud = m.hud
    words = "How was " + item.title + "?"
    ' plain words: the stars beside them show the rating (a ★ glyph
    ' may not be in the TV's font)
    if not r.asking and r.stars > 0
        words = "You gave it " + pbStarText(r.stars)
        if r.stars = 1 then words = words + " star" else words = words + " stars"
    end if
    tw = uiTextWidth(words, 15, "semibold")
    if tw > 520 then tw = 520
    starSize = 44
    starsW = 5 * starSize + 4 * 8
    w = 28 + tw + 20 + starsW + 28
    h = 92
    x = (1920 - w) \ 2
    bottom = 112
    if m.hud then bottom = 472
    y = 1080 - bottom - h
    bg = "0x0000008C"
    if not m.hud then bg = "0x0000009E"
    g.appendChild(uiRound(x, y, w, h, 32, bg))
    if r.focused
        g.appendChild(uiRing(x, y, w, h, 32, 4, "0xFFFFFFFF"))
    else
        g.appendChild(uiRing(x, y, w, h, 32, 2, "0xFFFFFF1F"))
    end if
    g.appendChild(uiLabel(words, x + 28, y, tw, h, 15, "semibold", "0xFFFFFFFF", "left"))
    sx = x + 28 + tw + 20
    sy = y + (h - starSize) \ 2
    on = m.theme.accent_light
    for i = 0 to 4
        fill = r.stars - i
        g.appendChild(uiIcon("star_border", sx, sy, starSize, "0xFFFFFF8C"))
        if fill >= 1
            g.appendChild(uiIcon("star", sx, sy, starSize, on))
        else if fill >= 0.5
            half = CreateObject("roSGNode", "Group")
            half.translation = [sx, sy]
            half.clippingRect = [0, 0, starSize \ 2, starSize]
            half.appendChild(uiIcon("star", 0, 0, starSize, on))
            g.appendChild(half)
        end if
        sx = sx + starSize + 8
    end for
    if r.focused
        g.appendChild(uiLabel("Left / Right to rate · OK saves", x, y + h + 8, w, 32, 11, "regular", "0xFFFFFFB3", "center"))
    end if
end sub

' CH - / CH +: tune the live channel next to this one in
' the lineup (wrapping), then play it as the guide's
' tune does. One surf at a time; the server lets the old
' channel go when this viewer joins the new one.
sub surfChannel(delta as integer)
    item = m.cur
    if item <> invalid and item.isLiveGuide and item.itemType <> "live_tv" and m.guideSurf <> invalid
        ' a favourite channel: the next one with something on now
        hop = utFavSurf(m.baseUrl, m.guideSurf, pbStrOf(item.channelId), delta, CreateObject("roDateTime").AsSeconds() * 1&)
        if hop = invalid
            showCenter("Nothing else on now")
            return
        end if
        showCenterTimed("CH " + iplIntStr(hmIntOrDef(hop.raw.number, 0)) + "  " + hmPrimStr(hop.raw.name), 4000&)
        beginRequest(hop.request)
        return
    end if
    if item = invalid or item.itemType <> "live_tv" or m.surfList = invalid then return
    if m.surfPending <> invalid then return
    i = pbSurfIndex(m.surfList, item.itemId, delta)
    if i < 0 then return
    ch = m.surfList[i]
    m.surfPending = ch
    showCenterTimed("CH " + iplIntStr(ch.number) + "  " + ch.name, 4000&)
    fireApi("surftune", "post", "/api/live/tune/" + ch.id, "{}", m.attempt)
end sub

' the server's answer for a guide channel's next programme
' (playNextVideo). no answer, a guide still being built, or
' nothing on: the queue the tune handed over plays on
sub onGuideNext(outcome as string, data as dynamic)
    ctx = m.guideNext
    m.guideNext = invalid
    if ctx = invalid or m.closing or m.cur = invalid then return
    req = invalid
    if outcome = "success" and data <> invalid and rkType(data) = "roAssociativeArray" and not hmBoolOrDef(data.building, false)
        if data.channels <> invalid and rkType(data.channels) = "roArray" and data.channels.Count() > 0
            nowSec = CreateObject("roDateTime").AsSeconds() * 1&
            req = utGuideOnAirRequest(m.baseUrl, data.channels[0], utServerBaseSec(data), nowSec, ctx.itemType, ctx.itemId)
        end if
    end if
    if req = invalid
        m.guideQueueOnly = true
        playNextVideo(ctx.auto, ctx.autoplay)
        return
    end if
    finished = m.cur
    if finished.itemType = "movie" then markWatchedNow(finished)
    saveOutgoingItem(finished)
    beginRequest(req)
end sub

sub onSurfTuned(outcome as string, data as dynamic)
    ch = m.surfPending
    m.surfPending = invalid
    if ch = invalid or m.closing then return
    url = ""
    if outcome = "success" and data <> invalid and rkType(data) = "roAssociativeArray"
        sess = data.session
        if sess <> invalid and rkType(sess) = "roAssociativeArray" then url = pbStrOf(sess.playlist_url)
    end if
    if url = ""
        showCenter("Couldn't tune " + ch.name)
        return
    end if
    beginRequest(pbSurfPlayable(ch, pbAbsolutize(m.baseUrl, url), ""))
end sub

' Left / Right in the face's middle: Lyrics <-> Up next,
' when the song has both. true when it switched.
function middleSwitch(key as string) as boolean
    hasLyrics = (m.lyrics <> invalid and m.lyrics.Count() > 0)
    if not hasLyrics or m.queue.Count() <= 1 then return false
    if key = "right" and m.middleShown = "lyrics"
        m.middle = "queue"
        m.zone = "queue"
        m.queueIdx = 0
        paintAudioFace()
        return true
    end if
    if key = "left" and m.middleShown = "queue"
        m.middle = "lyrics"
        m.zone = "lyrics"
        m.lyricSel = pbLyricIndex(m.lyrics, m.posMs)
        if m.lyricSel < 0 then m.lyricSel = 0
        paintAudioFace()
        return true
    end if
    return false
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
        if id = "minus10" then skipBy(-10000&)
        if id = "plus10" then skipBy(10000&)
        if id = "startover" then startOverCurrent()
        if id = "tracks"
            refreshTracks()
            m.panelFromMore = false
            openPanel("tracks")
        end if
        if id = "video"
            m.panelFromMore = false
            openPanel("video")
        end if
        if id = "chapters" then openPanel("chapters")
        if id = "info"
            m.panelFromMore = false
            openInfoPanel()
        end if
        if id = "report" then openReport()
        if id = "chdown" then surfChannel(-1)
        if id = "chup" then surfChannel(1)
    else
        if id = "playpause" then togglePlayPause()
        if id = "next" then audioNext()
        if id = "prev" then audioPrevious()
        if id = "like" then toggleLikePlayer()
        if id = "startover" then startOverCurrent()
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

' The device's brightness over the video: a black layer
' (android's dimAlpha = 1 - brightness, at most 0.85).
sub applyBrightness()
    if m.videoDim = invalid then return
    shade = 1.0 - dpLoad().brightness
    if shade < 0 then shade = 0
    if shade > 0.85 then shade = 0.85
    m.videoDim.opacity = shade
end sub
