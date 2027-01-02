' playerlogic.brs — the playback engine's pure logic: the
' PlaybackCoordinator's queue / resume / save / presence rules
' as data-in, data-out functions the PlayerScreen drives.
'
' Direct translation of (Android main
' dece11dcae117ae8aa5eea50adb793068583615a):
'   android/app/.../player/PlaybackCoordinator.kt
'     (ActivePlayable, playVideo / playAudio / startResumable /
'     begin, advanceTo / playNextVideo / playedToEnd,
'     playPreviousVideo, saveOrQueue / saveVideoProgress /
'     closeVideo, syncAudioProgress's save + presence cadence,
'     reportPresence, buildProgressMeta)
'   android/core/player/.../ResumeRules.kt (StartIntent,
'     StartPlan, resumePointMs via videologic's vdResumePointMs,
'     clock via vdClock, the holds)
'   android/core/player/.../VideoUpNext.kt (card, follows,
'     asksStillWatching, playsOn)
'   android/core/player/.../VideoPrevious.kt (restartsInstead,
'     pushed, episodeBefore, ownedEpisodes)
'   android/core/player/.../PlayerApiClient.kt (fetchPlayable,
'     fetchProgress, saveProgress, markWatched, sendPresence,
'     clearPresence, fetchUpNext, APP_PRESENCE_SESSION)
'   android/app/.../player/PlayerLinks.kt (progressHref,
'     progressParentId)
'   android/app/.../player/YoutubeWatchedParts.kt
'     (marksWatchedMidPlay)
'   android/core/player/.../AudioEqualizer.kt (EqCurves) and
'   android/app/.../player/EqualizerUi.kt (eqLabel)
'
' Studies: docs/pages/player.md, docs/pages/audio-player.md.
' Prefix pb* (pl* is the pairing link's). Reuses homelogic's
' hm* JSON helpers, videologic's vdResumePointMs / vdClock /
' vdMarkWatchedBody, and vxEscapeJsonString.
'
' A playable is an AA in the ActivePlayable shape the screens
' already emit in playRequest:
'   { itemType, itemId, title, subtitle, artwork, streamUrl,
'     resumeMs (LongInteger ms), durationMs (LongInteger ms),
'     parentId, partyId, isLiveGuide, channelId, channelName,
'     channelNumber (-1 = none), part, startIntent, resumedFromMs,
'     isVideo }
' Optional fields read absent as Android's defaults ("", 0,
' false, invalid part / party).

' ------------------------------------------------------------ intents

' StartIntent's names; the screens' "watch" marker (the guide /
' watch-together hands) and anything unknown read as AUTO, the
' enum's as-given value — those hands carry an explicit
' resumeMs, which AUTO honors as an explicit start.
function pbIntentOf(raw as dynamic) as string
    s = hmPrimStr(raw)
    if s = "RESUME" or s = "START_OVER" or s = "SAVED" then return s
    return "AUTO"
end function

' The video types: PlaybackCoordinator's playVideo call sites
' take these; everything else goes through playAudio. (The
' coordinator copies isVideo=true onto video items itself —
' the port derives it here, from the same call-site split.)
' A guide's commercial break and a music video are pictures
' too (Android's VIDEO set): played as audio, the break
' opened the music screen and the channel stopped after it.
' A live game already has its HLS URL. Allow the first segment time to
' arrive, then leave repeated failures to the viewer's Retry button.
function pbGameRetryDelay(itemType as string, retries as integer) as integer
    if itemType <> "game_watch" then return 0
    if retries = 0 then return 1000
    if retries = 1 then return 2500
    return 0
end function

function pbIsVideoType(itemType as string) as boolean
    return itemType = "movie" or itemType = "episode" or itemType = "youtube" or itemType = "home" or itemType = "live_tv" or itemType = "trailer" or itemType = "commercial" or itemType = "music_video" or itemType = "game_watch"
end function

' ResumeRules.RESUMABLE_TYPES.
function pbIsResumableType(itemType as string) as boolean
    return itemType = "movie" or itemType = "episode" or itemType = "youtube" or itemType = "home" or itemType = "audiobook" or itemType = "podcast_episode"
end function

function pbLongOf(v as dynamic) as longinteger
    if v = invalid then return 0&
    t = rkType(v)
    if t = "LongInteger" then return v
    if t = "Integer" then return v * 1&
    if t = "Float" or t = "Double"
        if v <= 0 then return 0&
        return int(v) * 1&
    end if
    if t = "String" or t = "roString"
        f = hmFloatOrInvalid(v)
        if f <> invalid then return pbLongOf(f)
    end if
    return 0&
end function

function pbStrOf(v as dynamic) as string
    return hmPrimStr(v)
end function

' One playable out of a raw AA (a playRequest's top level, a
' queue entry, an up-next entry): absent fields take
' ActivePlayable's defaults.
function pbNormalizePlayable(raw as dynamic) as object
    out = {
        itemType: "", itemId: "", title: "", subtitle: "",
        artwork: "", streamUrl: "", resumeMs: 0&, durationMs: 0&,
        parentId: "", partyId: "", isLiveGuide: false,
        channelId: "", channelName: "", channelNumber: -1,
        part: "", startIntent: "AUTO", resumedFromMs: 0&,
        isVideo: false, playlistId: "", mixKey: "",
        ' picked by a radio, or after the queue ran out (radiologic.brs)
        radio: false, similar: false,
        ' not in the library (missinglogic.brs)
        missing: false, clip: false, albumName: ""
    }
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return out
    out.playlistId = pbStrOf(raw.playlistId)
    out.mixKey = pbStrOf(raw.mixKey)
    out.radio = hmBoolOrDef(raw.radio, false)
    out.similar = hmBoolOrDef(raw.similar, false)
    out.missing = hmBoolOrDef(raw.missing, false)
    out.albumName = pbStrOf(raw.albumName)
    out.itemType = pbStrOf(raw.itemType)
    out.itemId = pbStrOf(raw.itemId)
    out.title = pbStrOf(raw.title)
    out.subtitle = pbStrOf(raw.subtitle)
    out.artwork = pbStrOf(raw.artwork)
    if raw.DoesExist("artworkUrl") and pbStrOf(raw.artworkUrl) <> "" then out.artwork = pbStrOf(raw.artworkUrl)
    out.streamUrl = pbStrOf(raw.streamUrl)
    out.resumeMs = pbLongOf(raw.resumeMs)
    if raw.DoesExist("resumePositionMs") then out.resumeMs = pbLongOf(raw.resumePositionMs)
    out.durationMs = pbLongOf(raw.durationMs)
    out.parentId = pbStrOf(raw.parentId)
    out.partyId = pbStrOf(raw.partyId)
    out.part = pbStrOf(raw.part)
    out.isLiveGuide = hmBoolOrDef(raw.isLiveGuide, false)
    out.channelId = pbStrOf(raw.channelId)
    out.channelName = pbStrOf(raw.channelName)
    cn = hmIntOrInvalid(raw.channelNumber)
    if cn <> invalid then out.channelNumber = cn
    out.startIntent = pbIntentOf(raw.startIntent)
    out.resumedFromMs = pbLongOf(raw.resumedFromMs)
    if raw.DoesExist("isVideo")
        out.isVideo = hmBoolOrDef(raw.isVideo, false)
    else
        out.isVideo = pbIsVideoType(out.itemType)
    end if
    return out
end function

' A playRequest -> { first, queue }: the request's top level
' IS the first playable (muPlayRequest copies the first
' playable's fields up, DetailScreen's emitPlay the same);
' "queue" carries the REST of the queue. The request's
' startIntent overrides the first playable's own (muPlayRequest
' writes it last).
function pbQueueFromRequest(req as dynamic) as object
    first = pbNormalizePlayable(req)
    queue = [first]
    if req <> invalid and rkType(req) = "roAssociativeArray"
        if req.DoesExist("startIntent") then first.startIntent = pbIntentOf(req.startIntent)
        rest = req.queue
        if rest <> invalid and rkType(rest) = "roArray"
            for each entry in rest
                queue.Push(pbNormalizePlayable(entry))
            end for
        end if
    end if
    return { first: first, queue: queue }
end function

' ------------------------------------------------------------ ResumeRules

' ResumeRules.plan(intent, savedMs, ask, partyOrLive): the
' start, once the saved point is known. A watch party or the
' live guide plays as given: no chip, no ask, no hold.
function pbPlan(intent as string, savedMs as longinteger, askResume as boolean, partyOrLive as boolean) as object
    if partyOrLive
        start = savedMs
        if start < 0& then start = 0&
        return { startMs: start, chipFromMs: 0&, holdUntilMs: 0&, ask: false }
    end if
    point = vdResumePointMs(savedMs, false)
    if intent = "START_OVER"
        return { startMs: 0&, chipFromMs: 0&, holdUntilMs: pbHoldUntilMs(point), ask: false }
    end if
    if intent = "RESUME"
        return { startMs: point, chipFromMs: 0&, holdUntilMs: 0&, ask: false }
    end if
    ' AUTO, SAVED
    if point = 0& then return { startMs: 0&, chipFromMs: 0&, holdUntilMs: 0&, ask: false }
    if askResume then return { startMs: point, chipFromMs: 0&, holdUntilMs: 0&, ask: true }
    chip = 0&
    if pbShowsChip(point) then chip = point
    return { startMs: point, chipFromMs: chip, holdUntilMs: 0&, ask: false }
end function

' ResumeRules.holdUntilMs: a start over from P commits after
' min(P, 2 min); 0 is no hold.
function pbHoldUntilMs(fromMs as longinteger) as longinteger
    if fromMs > 0&
        if fromMs < 120000& then return fromMs
        return 120000&
    end if
    return 0&
end function

' ResumeRules.showsChip: under 30 s the chip isn't worth
' showing.
function pbShowsChip(fromMs as longinteger) as boolean
    return fromMs >= 30000&
end function

' ResumeRules.chipLabel.
function pbChipLabel(ms as longinteger) as string
    return "Resumed at " + vdClock(ms)
end function

' ResumeRules.chipLive: the now playing chip is live for the
' first 8 s of play after the point (a seek away ends it).
function pbChipLive(fromMs as longinteger, positionMs as longinteger) as boolean
    return pbShowsChip(fromMs) and positionMs >= fromMs - 2000& and positionMs < fromMs + 8000&
end function

' ------------------------------------------------------------ StartOverHolds
' The holds are an AA map "type:id" -> holdUntilMs (LongInteger),
' mutated in place (BrightScript AAs pass by reference).

function pbHoldKey(item as object) as string
    return item.itemType + ":" + item.itemId
end function

' StartOverHolds.hold.
sub pbHoldSet(holds as object, key as string, fromMs as longinteger)
    u = pbHoldUntilMs(fromMs)
    if u > 0& then holds[key] = u else holds.Delete(key)
end sub

' StartOverHolds.clear.
sub pbHoldClear(holds as object, key as string)
    holds.Delete(key)
end sub

' StartOverHolds.allows: may a save at positionMs go out. A
' finished (or watched) save always goes, and lets go of the
' hold; reaching the mark lets go for good.
function pbHoldAllows(holds as object, key as string, positionMs as longinteger, finished as boolean) as boolean
    if not holds.DoesExist(key) then return true
    u = holds[key]
    if finished or positionMs >= u
        holds.Delete(key)
        return true
    end if
    return false
end function

' ------------------------------------------------------------ start modes
' How a play begins (PlaybackCoordinator.playVideo / playAudio
' / startResumable), as a decision the screen acts on:
'   "given"  start as given (party / live / non-resumable /
'            an explicit position with AUTO)
'   "own"    begin() with the item's own resumeMs as the
'            saved point (resumeMs > 0 or START_OVER)
'   "fetch"  look the saved point up first (GET progress,
'            1.5 s cap on Android; the port's ApiTask has its
'            own 10 s deadline — DIVERGENCE: a slow server
'            delays the start past Android's 1.5 s shrug;
'            the lookup is one call and the player shows its
'            loading face meanwhile)
function pbStartMode(item as object) as string
    party = item.partyId <> ""
    if item.isVideo
        ' playVideo: a party, the guide, and types outside
        ' {movie, episode, youtube, home} start as given
        if party or item.isLiveGuide then return "given"
        if not (item.itemType = "movie" or item.itemType = "episode" or item.itemType = "youtube" or item.itemType = "home") then return "given"
    else
        ' playAudio: only an audiobook or a podcast episode
        ' (and no party) picks up where it was left
        if party then return "given"
        if not (item.itemType = "audiobook" or item.itemType = "podcast_episode") then return "given"
    end if
    ' startResumable: a position with no intent is an explicit
    ' start (a moment, a hand-off): as given
    if item.startIntent = "AUTO" and item.resumeMs > 0& then return "given"
    if item.resumeMs > 0& or item.startIntent = "START_OVER" then return "own"
    return "fetch"
end function

' The saved point from a fetchProgress answer
' (PlayerApiClient.fetchProgress): the {progress: {...}} row
' through resumePointMs; no row (or no answer) is 0.
function pbSavedFromProgress(data as dynamic) as longinteger
    if data = invalid or rkType(data) <> "roAssociativeArray" then return 0&
    row = data.progress
    if row = invalid or rkType(row) <> "roAssociativeArray" then return 0&
    posS = hmFloatOrInvalid(row.position_seconds)
    if posS = invalid then return 0&
    fin = hmBoolStrict(row.finished)
    return vdResumePointFromSeconds(posS, fin)
end function

' fetchProgress's path (encodeSeg on both parts).
function pbProgressPath(item as object) as string
    return "/api/player/progress?item_type=" + hmUrlEncode(item.itemType) + "&item_id=" + hmUrlEncode(item.itemId)
end function

' ------------------------------------------------------------ playable

' fetchPlayable's path. Video types ask q=auto with the
' device's capabilities riding along (the caps query the
' screen builds once from roDeviceInfo, pbCapsQuery's
' shape); the server picks the copy and whether to convert
' (core/player/auto_quality). Everything else keeps
' q=original — the server maps auto back to original for
' non-video anyway. The part rides when the item carries
' one; no delay (AudioDelay 0 writes no param).
function pbPlayablePath(item as object, capsQuery as string) as string
    return pbPlayablePathQ(item, capsQuery, "")
end function

' The needs_choice re-ask: the same path with the person's
' (or the port's default) 4K answer as confirm4k.
function pbPlayablePathConfirm(item as object, capsQuery as string, confirm as string) as string
    return pbPlayablePathQ(item, capsQuery, confirm)
end function

function pbPlayablePathQ(item as object, capsQuery as string, confirm as string) as string
    if pbIsServerVideoType(item.itemType)
        p = "/api/player/playable/" + item.itemType + "/" + item.itemId + "?q=auto" + capsQuery
    else
        p = "/api/player/playable/" + item.itemType + "/" + item.itemId + "?q=original"
    end if
    if item.part <> "" then p = p + "&part=" + hmUrlEncode(item.part)
    if confirm <> "" then p = p + "&confirm4k=" + confirm
    ' and which language to start in (pbParsePick)
    if pbIsServerVideoType(item.itemType) then p = p + "&pick=1"
    return p
end function

' a song in the size picked for this roku: the server makes the
' smaller copy once, and the address it answers with is that one's
function pbSongSizePath(path as string, item as object, kbps as dynamic) as string
    if kbps = invalid or kbps <= 0 or item.itemType <> "track" or item.missing then return path
    return path + "&kbps=" + iplIntStr(kbps)
end function

' fetchPlayable's parse (PlayerApiClient.kt:71-97) plus the
' stream_url the server contract adds: url absolutized there
' against the base when it starts with "/"; duration seconds
' -> ms; a "transcode" object means the file needs converting.
' streamUrl stays RAW here; pbResolveStreamUrl absolutizes.
function pbParsePlayable(data as dynamic) as object
    out = { has: false, mode: "", url: "", streamUrl: "", streamFallbackUrl: "", streamTranscodeUrl: "", tokenHls: false, gainMax: 0, eqBands: false, levels: false, films: false, speakers: 0, measured: false, mime: "", needsTranscode: false, durationMs: 0&, fileId: "", autoItem: "", autoFile: "", needsChoice: invalid, quality: invalid }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    out.has = true
    out.mode = hmPrimStr(data.mode)
    out.url = hmPrimStr(data.url)
    out.streamUrl = hmPrimStr(data.stream_url)
    out.streamFallbackUrl = hmPrimStr(data.stream_fallback_url)
    out.streamTranscodeUrl = hmPrimStr(data.stream_transcode_url)
    ' the server's converter also answers as VOD HLS (/index.m3u8)
    if rkType(data.token_transcode_hls) = "Boolean" then out.tokenHls = data.token_transcode_hls
    ' how loud that converter goes (&gain=, volumelogic). 0: it can't
    if out.tokenHls and out.streamTranscodeUrl <> ""
        out.gainMax = hmIntOrDef(data.gain_max, 0)
        ' and whether it makes a song's equalizer and even loudness (&eq=, &level=1)
        out.eqBands = pbEqSameBands(data.eq_bands)
        if rkType(data.levels) = "Boolean" then out.levels = data.levels
        ' and a film's sound (&even=, &voices=1, &level=1)
        if rkType(data.film_sound) = "roAssociativeArray"
            out.films = true
            out.speakers = hmIntOrDef(data.film_sound.channels, 0)
            out.measured = rkType(data.loudness) = "roAssociativeArray"
        end if
    end if
    out.mime = hmPrimStr(data.mime)
    if data.DoesExist("transcode") and data.transcode <> invalid and rkType(data.transcode) = "roAssociativeArray" then out.needsTranscode = true
    if data.DoesExist("needs_choice") and data.needs_choice <> invalid and rkType(data.needs_choice) = "roAssociativeArray" then out.needsChoice = data.needs_choice
    durS = hmFloatOrInvalid(data.duration)
    if durS <> invalid then out.durationMs = pbLongOf(durS * 1000.0)
    out.fileId = hmPrimStr(data.file_id)
    ' of several copies, the one the server picked for this screen
    if rkType(data.auto) = "roAssociativeArray"
        out.autoItem = hmPrimStr(data.auto.item_id)
        out.autoFile = hmPrimStr(data.auto.file_id)
    end if
    out.quality = pbParseQuality(data)
    out.pick = pbParsePick(data.pick)
    return out
end function

' The server says which audio track and subtitle this profile
' starts with (its Languages settings, or what was picked by
' hand for the film or show before). invalid: an older server,
' or nothing it had to say yet.

function pbParsePick(v as dynamic) as dynamic
    if rkType(v) <> "roAssociativeArray" then return invalid
    out = { audio: hmIntOrDef(v.audio, 0), fileAudio: hmIntOrDef(v.file_audio, 0), count: hmIntOrDef(v.audio_count, 0), subtitle: hmPrimStr(v.subtitle), burn: hmIntOrDef(v.burn, -1), made: hmBoolOrDef(v.made, false), burned: hmBoolOrDef(v.burned, false) }
    if v.subtitle = invalid then out.subtitle = ""
    if v.burn = invalid then out.burn = -1
    return out
end function

' The playable answer's quality block (the server's
' core/player/quality_badges.py; QualityBadges.kt on
' Android): { resolution, hdr, audioCodec, audioChannels,
' atmos, delivery, convertedTo }. A fact the server left
' out stays "" (false for atmos) and gets no badge;
' invalid when there's no block (an older server, a song).
function pbParseQuality(data as dynamic) as dynamic
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    q = data.quality
    if q = invalid or rkType(q) <> "roAssociativeArray" then return invalid
    out = { resolution: pbQualText(q.resolution), hdr: pbQualText(q.hdr), audioCodec: "", audioChannels: "", atmos: false, delivery: "direct", convertedTo: pbQualText(q.converted_to) }
    a = q.audio
    if a <> invalid and rkType(a) = "roAssociativeArray"
        out.audioCodec = pbQualText(a.codec)
        out.audioChannels = pbQualText(a.channels)
        out.atmos = (rkType(a.atmos) = "Boolean" and a.atmos = true)
    end if
    if pbQualText(q.delivery) = "converted" then out.delivery = "converted"
    return out
end function

function pbQualText(v as dynamic) as string
    t = hmPrimStr(v).Trim()
    if t = "null" then return ""
    return t
end function

' The badges in reading order: picture, hdr, atmos,
' sound, then how it plays — each { text, tone } with
' tone plain | hdr | atmos | direct | converted.
' converting is what the screen really does (a quality
' session, a fallback); rung the session's quality
' ("1080p"), anything else meaning the file's own size.
function pbQualityBadges(q as dynamic, converting as boolean, rung as string) as object
    out = []
    if q <> invalid
        if q.resolution <> "" then out.Push({ text: q.resolution, tone: "plain" })
        if q.hdr <> "" then out.Push({ text: q.hdr, tone: "hdr" })
        if q.atmos then out.Push({ text: "Atmos", tone: "atmos", sound: true })
        sound = q.audioCodec
        if q.audioChannels <> ""
            if sound <> "" then sound = sound + " "
            sound = sound + q.audioChannels
        end if
        if sound <> "" then out.Push({ text: sound, tone: "plain", sound: true })
    end if
    if q = invalid and not converting then return out
    if converting
        convTo = ""
        if rung = "1080p" or rung = "720p" or rung = "480p"
            convTo = rung
        else if q <> invalid and q.delivery = "converted"
            convTo = q.convertedTo
        end if
        label = "Converted"
        if convTo <> "" then label = "Converted · " + convTo
        out.Push({ text: label, tone: "converted" })
    else
        out.Push({ text: "Direct", tone: "direct" })
    end if
    return out
end function

' The token-stream address resolved against the paired
' server base, exactly like the playable url's own rule (a
' leading "/" takes the base; an absolute URL stands).
function pbResolveStreamUrl(base as string, streamUrl as string) as string
    if streamUrl = "" then return ""
    if left(streamUrl, 1) = "/" then return base + streamUrl
    return streamUrl
end function

' An artwork / href path absolutized the same way (up-next
' entries carry server-relative art).
function pbAbsolutize(base as string, path as string) as string
    if path = "" then return ""
    if left(path, 1) = "/" then return base + path
    return path
end function

' Is this address the plain header-auth server stream —
' the shape hmStreamUrl builds (base + /api/player/stream/
' ...)? The Video node cannot send the device token as a
' header, so such an address must never reach it: the item
' plays its token stream_url or fails cleanly. Addresses
' that are NOT this shape (a podcast enclosure through the
' audio proxy, a live playlist) play directly.
function pbIsHeaderStreamUrl(base as string, url as string) as boolean
    if url = "" or base = "" then return false
    prefix = base + "/api/player/stream/"
    return left(url, len(prefix)) = prefix
end function

' a podcast episode's address on our own server: it plays only for a
' signed in device, and nothing in the address says who asks
function pbNeedsSignIn(base as string, url as string) as boolean
    if url = "" or base = "" then return false
    for each path in ["/api/podcasts/", "/api/playlist-follows/"]
        prefix = base + path
        if left(url, len(prefix)) = prefix then return true
    end for
    return false
end function

' The overlay's isHlsUrl: the URL before any query string
' ends with .m3u8 (any case).
function pbIsHlsUrl(url as string) as boolean
    u = url
    q = instr(1, u, "?")
    if q > 0 then u = left(u, q - 1)
    if len(u) < 5 then return false
    return lcase(right(u, 5)) = ".m3u8"
end function

' ------------------------------------------------------------ the stream contract (server dev c3c182da)
' The current server playback contract, from SoulSync dev
' c3c182da's api/player_stream.py + core/player/
' auto_quality.py (the authority; docs/pages/player.md
' §3.1 tells the same story):
'  - playable's stream addresses come in signed twins: the
'    plain url / fallback_url / transcode_url each get a
'    token twin (stream_url / stream_fallback_url /
'    stream_transcode_url) whose ?ct= cast token is bound
'    to the profile, the item, the part AND the paired
'    device it was minted for — revoking the device kills
'    its links at once. The token lives 6 hours.
'  - stream_url follows the plain url: when the answer
'    converts, stream_url is the token-transcode address
'    (a live conversion, fragmented mp4); otherwise the
'    token-stream address of the file as it is.
'  - a converted stream cannot be sought inside; the
'    /start twin of the address answers where a ?t= start
'    really lands ({start, seek}).

' player_stream's VIDEO_TYPES: the types q=auto applies
' to (and the only types the transcode routes serve).
function pbIsServerVideoType(itemType as string) as boolean
    return itemType = "movie" or itemType = "episode" or itemType = "youtube" or itemType = "home"
end function

' The device's capabilities for auto_quality's Caps, from
' the raw roDeviceInfo readings the screen gathers (the
' screen's probes are device-only; this shaping is pure):
'   { videoMode ("2160p60"), displayW, displayH,
'     displayType ("4K/UHD"), canH264, canHevc, canAv1,
'     canVp9, canHevcMain10, decodesH (the tallest any of
'     them goes; absent: 2160) }
' maxH is the screen's height in real pixels: the video
' mode's height first (what is actually on the glass),
' then the display size, then the display class. decH is
' the tallest the device decodes. The display class is a
' PANEL property, not a decoder property, so it may raise
' decH only as far as the decode probes support (decodesH:
' level 5.x tops out at 4096x2160, level 4.x at 1080).
' When at least one probe answered, the
' class raises decH up to that probe ceiling and no
' further. Only when the probes gave nothing at all
' (every probe false, e.g. CanDecodeVideo unsupported)
' does the class term apply uncapped, as the last
' evidence standing. Unknown heights stay 0 and the
' query omits them (the server then judges by the rest).
' Codecs are the probed set in the server's names; no
' positive probe falls back to h264, the one codec every
' Roku plays (and the server's own default).
' hdr is the panel's own answer when the device gives one
' (GetDisplayProperties: HDR10, Dolby Vision or HLG, read
' into raw.displayHdr): a stick that decodes Main10 on an
' SDR set would otherwise be sent HDR as it is and look
' washed out, where the server tone-maps it. Firmware
' without the reading (displayHdr absent) falls back to
' the HEVC Main10 decode probe, as before.
' acodecs and containers say what the device plays beyond
' a browser (server: api/player_stream._declared_plays):
' with both sent the server judges each file for this
' device, so ac3 / e-ac3 play as they are instead of being
' converted by browser rules. mkv is NOT declared: Roku
' plays mkv from USB, but the streaming Video node rejected
' an mkv direct play on Boulder's TV ("malformed data",
' Dec 11 2026), so the server converts mkv for the Roku as
' it does for a browser (the safe direction). aac and mp3 always;
' ac3 / eac3 when the audio probes (CanDecodeAudio, which
' counts passthrough to a receiver) say yes.
function pbCapsFromDevice(raw as dynamic) as object
    out = { maxH: 0, decH: 0, codecs: "h264", hdr: false, acodecs: "aac,mp3", containers: "mp4,mov,ts" }
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return out
    modeH = 0
    vm = hmPrimStr(raw.videoMode)
    i = 1
    digits = ""
    while i <= len(vm)
        c = mid(vm, i, 1)
        if c >= "0" and c <= "9"
            digits = digits + c
            i = i + 1
        else
            exit while
        end if
    end while
    if digits <> "" then modeH = val(digits)
    dispH = hmIntOrDef(raw.displayH, 0)
    dtype = hmPrimStr(raw.displayType)
    classH = 0
    if instr(1, dtype, "8K") > 0
        classH = 4320
    else if instr(1, dtype, "4K") > 0
        classH = 2160
    else if dtype <> ""
        classH = 1080
    end if
    maxH = modeH
    if maxH <= 0 then maxH = dispH
    if maxH <= 0 then maxH = classH
    out.maxH = maxH
    probed = hmBoolOrDef(raw.canH264, false) or hmBoolOrDef(raw.canHevc, false) or hmBoolOrDef(raw.canAv1, false) or hmBoolOrDef(raw.canVp9, false) or hmBoolOrDef(raw.canHevcMain10, false)
    decH = maxH
    if probed
        raised = classH
        most = hmIntOrDef(raw.decodesH, 2160)
        if raised > most then raised = most
        if raised > decH then decH = raised
    else
        if classH > decH then decH = classH
    end if
    out.decH = decH
    names = []
    if hmBoolOrDef(raw.canH264, false) then names.Push("h264")
    ' a Main10 decoder is an HEVC decoder (the profile
    ' contains the codec), whichever probe answered
    if hmBoolOrDef(raw.canHevc, false) or hmBoolOrDef(raw.canHevcMain10, false) then names.Push("hevc")
    if hmBoolOrDef(raw.canAv1, false) then names.Push("av1")
    if hmBoolOrDef(raw.canVp9, false) then names.Push("vp9")
    ' dolby vision ("dv") only when the panel shows it and the
    ' device decodes it: the server copies a profile 5 file (no
    ' hdr10 base layer) only to a device that says so, and
    ' converts it for the rest, where it shows purple and green
    if names.Count() > 0 and hmBoolOrDef(raw.displayDv, false) and hmBoolOrDef(raw.canDv, false) then names.Push("dv")
    if names.Count() > 0
        joined = ""
        for j = 0 to names.Count() - 1
            if j > 0 then joined = joined + ","
            joined = joined + names[j]
        end for
        out.codecs = joined
    end if
    if raw.DoesExist("displayHdr") and rkType(raw.displayHdr) = "Boolean"
        out.hdr = raw.displayHdr
    else
        out.hdr = hmBoolOrDef(raw.canHevcMain10, false)
    end if
    audio = "aac,mp3"
    if hmBoolOrDef(raw.canAc3, false) then audio = audio + ",ac3"
    if hmBoolOrDef(raw.canEac3, false) then audio = audio + ",eac3"
    out.acodecs = audio
    return out
end function

' Caps as the playable query's tail: "&max_h=..&dec_h=..
' &codecs=..&hdr=1" — heights only when known, hdr always
' spelled (Caps.from_args reads "1" as true, else false).
' DIVERGENCE (marked): no kbps and no cap ride along.
' Android sends a measured connection speed (its
' SpeedtestProbe) and a stall cap it lowers when playback
' stalls; the port runs no speed probe and keeps no stall
' feedback, and inventing a number would lie to the
' server. With neither sent, the server's Caps.kbps and
' Caps.cap stay empty: carried() is always true (a big
' file is never "too big for this connection"), and
' target_height ignores connection speed entirely — the
' conversion target is picked from the screen alone.
function pbCapsQuery(caps as object) as string
    q = ""
    if caps = invalid then return q
    if caps.maxH > 0 then q = q + "&max_h=" + iplIntStr(caps.maxH)
    if caps.decH > 0 then q = q + "&dec_h=" + iplIntStr(caps.decH)
    q = q + "&codecs=" + hmUrlEncode(caps.codecs)
    if caps.hdr then q = q + "&hdr=1" else q = q + "&hdr=0"
    ' the device declaration: both or the server keeps the
    ' browser rules (see pbCapsFromDevice)
    if caps.DoesExist("containers") and caps.containers <> "" then q = q + "&containers=" + hmUrlEncode(caps.containers)
    if caps.DoesExist("acodecs") and caps.acodecs <> "" then q = q + "&acodecs=" + hmUrlEncode(caps.acodecs)
    return q
end function

' A needs_choice answer (auto quality wants to convert a
' 4K file and the admin's rule is "ask"): the player asks
' the person on its 4K sheet (PlayerScreen's choice sheet,
' Android's FourKDialog); this is the DEFAULT pick — the
' button the sheet opens on and the answer an autoplay
' advance gives itself after 10 seconds.
' "original" only when it is offered AND the file is
' actually decodable by the server's plays_as_is test
' (core/player/auto_quality.py): codec in the device's
' probed set AND height within dec_h (40px of slack) AND
' HDR only on an HDR device. The answer itself does NOT
' carry the file's codec or dynamic range — only its
' height and the server's why. But "original" is offered
' only when the codec leg already passed the server's
' codec-only can_try, and the why tells the rest: with
' the height inside dec_h, a why of "converted for this
' screen" means plays_as_is passed outright (the file
' plays as it is and only the size argues for converting),
' while "this device can't play this file as it is" with
' the codec and height legs green can only be the HDR leg
' failing. Any other why (or a height past dec_h) means
' the original does not play as it is here. Else "convert"
' when offered, else "" — nothing playable is on offer and
' the caller shows the server's message.
function pbNeedsChoiceDefault(needsChoice as dynamic, caps as dynamic) as string
    if needsChoice = invalid or rkType(needsChoice) <> "roAssociativeArray" then return ""
    opts = needsChoice.options
    if opts = invalid or rkType(opts) <> "roArray" then return ""
    hasOriginal = false
    hasConvert = false
    for each o in opts
        if o = "original" then hasOriginal = true
        if o = "convert" then hasConvert = true
    end for
    if hasOriginal
        decH = 0
        if caps <> invalid and rkType(caps) = "roAssociativeArray" then decH = hmIntOrDef(caps.decH, 0)
        height = hmIntOrDef(needsChoice.height, 0)
        heightOk = true
        if height > 0 and decH > 0 and height > decH + 40 then heightOk = false
        why = hmPrimStr(needsChoice.reason)
        if heightOk and (why = "" or why = "converted for this screen") then return "original"
    end if
    if hasConvert then return "convert"
    return ""
end function

' The 4K sheet's buttons, in Android's FourKDialog order:
' convert, original, get_copy, not-now. Each button is
' {id, label}; the ids are the sheet's own vocabulary —
' "convert" / "original" are the confirm4k values the
' re-ask accepts, "get_copy" is NOT a confirm value (the
' server reads only convert/original): it fires the
' copies request below and the sheet stays up, exactly
' like Android's button. get_copy renders only when the
' answer carries the copy offer (a library_id and the
' asked item_id), as Android gates it.
function pbChoiceButtons(needsChoice as dynamic) as object
    rows = []
    if needsChoice <> invalid and rkType(needsChoice) = "roAssociativeArray"
        opts = needsChoice.options
        if opts = invalid or rkType(opts) <> "roArray" then opts = []
        hasOpt = { convert: false, original: false, getCopy: false }
        for each o in opts
            if o = "convert" then hasOpt.convert = true
            if o = "original" then hasOpt.original = true
            if o = "get_copy" then hasOpt.getCopy = true
        end for
        quality = hmPrimStr(needsChoice.quality)
        if hasOpt.convert
            label = "Convert"
            if quality <> "" then label = "Convert to " + quality
            rows.Push({ id: "convert", label: label })
        end if
        if hasOpt.original then rows.Push({ id: "original", label: "Play the original" })
        if hasOpt.getCopy and pbCopyRequestBody(needsChoice) <> ""
            lib = ""
            cp = needsChoice.copy
            if cp <> invalid and rkType(cp) = "roAssociativeArray" then lib = hmPrimStr(cp.library)
            label = "Get a copy"
            if lib <> "" then label = "Get a copy in " + lib
            rows.Push({ id: "get_copy", label: label })
        end if
    end if
    ' the way out is always on the sheet, whatever the
    ' answer carried
    rows.Push({ id: "cancel", label: "Not now" })
    return rows
end function

' The get_copy request body (Android's FourKDialog ask
' for a copy): POST /api/video/downloads/quality/copies
' {media_id, media_source: "library", library_id} — ""
' when the answer carries no usable offer (no copy, no
' library_id, no item_id).
function pbCopyRequestBody(needsChoice as dynamic) as string
    if needsChoice = invalid or rkType(needsChoice) <> "roAssociativeArray" then return ""
    cp = needsChoice.copy
    if cp = invalid or rkType(cp) <> "roAssociativeArray" then return ""
    libId = hmIntOrDef(cp.library_id, 0)
    itemId = hmIntOrDef(needsChoice.item_id, 0)
    if libId <= 0 or itemId <= 0 then return ""
    return "{""media_id"": " + iplIntStr(itemId) + ", ""media_source"": ""library"", ""library_id"": " + iplIntStr(libId) + "}"
end function

' Is this address a live conversion (the token-transcode
' route)? Its bytes are fragmented mp4 and it cannot be
' sought inside — the /start flow below is how it seeks.
function pbIsTokenTranscodeUrl(url as string) as boolean
    ' the converter's HLS (/index.m3u8) is not this: it seeks natively
    return instr(1, url, "/token-transcode/") > 0 and not pbIsHlsUrl(url)
end function

' The converter's own VOD HLS for a token-transcode address: the
' same path and query (token and picks) with /index.m3u8 before
' the query; a /start twin's suffix goes. "" when not a converter
' address. Servers that offer it say token_transcode_hls: true.
function pbTokenHlsUrl(url as string) as string
    if not pbIsTokenTranscodeUrl(url) then return ""
    q = instr(1, url, "?")
    path = url
    query = ""
    if q > 0
        path = left(url, q - 1)
        query = mid(url, q)
    end if
    if right(path, 6) = "/start" then path = left(path, len(path) - 6)
    return path + "/index.m3u8" + query
end function

' Does a stream begin at its spot (the content's PlayStart),
' rather than at 0 with a seek after the first picture? The
' converter's HLS does: asked for the beginning first, the server
' converted all of the film up to the spot (a minute of waiting
' four minutes in). A change of volume does too.
function pbStartsAtSpot(url as string, playKind as string, volumeChange as boolean, atMs as longinteger) as boolean
    if atMs <= 0& or playKind = "transcode" then return false
    if volumeChange then return true
    return instr(1, url, "/token-transcode/") > 0 and pbIsHlsUrl(url)
end function

' The cast HLS playlist for a token-transcode address, or ""
' when it can't be built (no ?ct=). The Video node rejects the
' converter's fragmented mp4 over plain http ("malformed data",
' error -5, Boulder's TV Dec 11 2026): roku plays fragmented
' mp4 only inside HLS/DASH. The server's chromecast route
' (/api/player/cast-hls/<type>/<id>/index.m3u8?ct=) takes the
' same cast token and serves VOD HLS of mpeg-ts segments, which
' seeks natively. STOPGAP: that route converts with its own
' plan, so audio-track / burn picks don't ride (the player says
' track switching isn't available) until the server's Roku
' route grows an HLS mode that keeps them.
function pbCastHlsFromTranscode(url as string) as string
    at = instr(1, url, "/api/player/token-transcode/")
    if at = 0 then return ""
    origin = left(url, at - 1)
    rest = mid(url, at + len("/api/player/token-transcode/"))
    q = instr(1, rest, "?")
    if q = 0 then return ""
    itemPath = left(rest, q - 1)
    if right(itemPath, 6) = "/start" then itemPath = left(itemPath, len(itemPath) - 6)
    slash = instr(1, itemPath, "/")
    if slash < 2 or slash = len(itemPath) then return ""
    ct = ""
    for each pair in mid(rest, q + 1).Split("&")
        if left(pair, 3) = "ct=" then ct = mid(pair, 4)
    end for
    if ct = "" then return ""
    return origin + "/api/player/cast-hls/" + itemPath + "/index.m3u8?ct=" + ct
end function

' The Video node's StreamFormat from the playable
' answer's mime (the server's own word for the file —
' Source.public's mime, from mime_for / audio_mime on the
' server). Only the values the node names formats by are
' mapped; a mime outside the table (an avi, a wmv-era
' container, an octet-stream) leaves the format unset and
' the node reads the file as it is, as it did before.
function pbMimeStreamFormat(mime as string) as string
    mm = lcase(mime)
    if mm = "video/mp4" then return "mp4"
    if mm = "video/quicktime" then return "mp4"
    if mm = "video/x-matroska" then return "mkv"
    if mm = "video/webm" then return "webm"
    if mm = "audio/mpeg" then return "mp3"
    if mm = "audio/flac" then return "flac"
    if mm = "audio/mp4" then return "m4a"
    if mm = "audio/ogg" then return "ogg"
    if mm = "audio/wav" then return "wav"
    if mm = "audio/aac" then return "aac"
    if mm = "audio/x-ms-wma" then return "wma"
    if mm = "audio/webm" then return "webm"
    return ""
end function

' The Video node's StreamFormat for an address: a
' conversion is fragmented mp4 whatever its query or
' mime says; an HLS playlist is "hls"; anything else
' takes the answer's mime (pbMimeStreamFormat), which
' may itself leave it unset.
function pbStreamFormatFor(url as string, mime as string) as string
    if pbIsTokenTranscodeUrl(url) then return "mp4"
    if pbIsHlsUrl(url) then return "hls"
    return pbMimeStreamFormat(mime)
end function

' One query arg removed from a URL (every occurrence);
' the URL's other args keep their order and spelling.
function pbStripUrlArg(url as string, name as string) as string
    q = instr(1, url, "?")
    if q = 0 then return url
    head = left(url, q - 1)
    rest = mid(url, q + 1)
    if rest = "" then return head
    kept = []
    for each pair in rest.Split("&")
        k = pair
        eq = instr(1, pair, "=")
        if eq > 0 then k = left(pair, eq - 1)
        if k <> name then kept.Push(pair)
    end for
    if kept.Count() = 0 then return head
    out = head + "?"
    for i = 0 to kept.Count() - 1
        if i > 0 then out = out + "&"
        out = out + kept[i]
    end for
    return out
end function

' A URL with one query arg set (replaced when present,
' appended when not). The value rides raw — the callers
' pass numbers and the server's own tokens.
function pbWithUrlArg(url as string, name as string, value as string) as string
    u = pbStripUrlArg(url, name)
    if instr(1, u, "?") > 0 then return u + "&" + name + "=" + value
    return u + "?" + name + "=" + value
end function

' The /start address for a converted stream: "/start"
' inserted before the query, the SAME query the stream
' carries (the token included), plus ?t= for the wanted
' start in seconds (seconds text, pbSecondsText's shape).
function pbStartUrl(url as string, tText as string) as string
    q = instr(1, url, "?")
    if q = 0 then return pbWithUrlArg(url + "/start", "t", tText)
    return pbWithUrlArg(left(url, q - 1) + "/start" + mid(url, q), "t", tText)
end function

' pbStartUrl as an ApiTask path (the address must live
' under the paired base; "" when it doesn't — the caller
' then loads with &t= directly and gives up the snap
' correction).
function pbStartPath(base as string, url as string, tText as string) as string
    if base = "" or url = "" then return ""
    if left(url, len(base)) <> base then return ""
    rest = mid(url, len(base) + 1)
    if left(rest, 1) <> "/" then return ""
    return pbStartUrl(rest, tText)
end function

' The load address for a converted stream starting at
' the /start answer's seek: the stream address with
' &t=<seek> (the token and the picked tracks ride along).
function pbSeekLoadUrl(url as string, seekText as string) as string
    return pbWithUrlArg(url, "t", seekText)
end function

' The /start answer: {start, seek} in seconds (Doubles) —
' start is where the loaded stream's clock begins (a
' keyframe at or before the ask when the picture is
' copied; the ask itself when it is converted), seek the
' t to load with. has=false when the answer carries
' neither number.
function pbParseStartAnswer(data as dynamic) as object
    out = { has: false, startSec: 0.0, seekSec: 0.0 }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    s = hmFloatOrInvalid(data.start)
    k = hmFloatOrInvalid(data.seek)
    if s = invalid and k = invalid then return out
    out.has = true
    if s <> invalid then out.startSec = s
    if k <> invalid then out.seekSec = k
    if s = invalid then out.startSec = out.seekSec
    if k = invalid then out.seekSec = out.startSec
    return out
end function

' The real position inside a converted stream: the
' stream begins at startSec on the item's own clock, so
' real = start + the node's position. Every position the
' player shows, saves or judges (resume, watched, the
' up-next card) is this real position.
function pbRealPosMs(startSec as double, nodePosMs as longinteger) as longinteger
    if nodePosMs < 0& then nodePosMs = 0&
    return int(startSec * 1000.0) * 1& + nodePosMs
end function

' The converter's address with a picked audio track /
' burned-in subtitle: stream_transcode_url plus &audio=N
' / &burn=N (the server's own recipe; a -1 pick writes no
' param — the default audio, no burn). Any t the address
' carried is dropped: the caller re-seeks after the swap.
function pbTranscodeTrackUrl(transcodeUrl as string, audioIdx as integer, burnIdx as integer) as string
    u = pbStripUrlArg(pbStripUrlArg(pbStripUrlArg(transcodeUrl, "audio"), "burn"), "t")
    if audioIdx >= 0 then u = pbWithUrlArg(u, "audio", iplIntStr(audioIdx))
    if burnIdx >= 0 then u = pbWithUrlArg(u, "burn", iplIntStr(burnIdx))
    return u
end function

' ------------------------------------------------------------ server tracks (a conversion's sheet)
' A conversion's own stream carries exactly ONE audio
' stream and NO subtitle streams (the server's transcode
' maps only 0:a:{audio} and passes -sn), so the Video
' node's track lists can never offer another &audio=N or
' any &burn= on a conversion. The sheet on a conversion
' is therefore built from the server's track list for the
' FILE (GET /api/player/tracks/<type>/<id>, the route
' Android's sheet reads — core/player/tracks.py): audio
' in the file's order, each with its explicit server
' index (the &audio= value; ffmpeg maps 0:a:{index});
' subtitles as s<n> (embedded, n counts embedded subs —
' the &burn= value, ffmpeg maps 0:s:{n}) or x<n>
' (sidecar files). Only an embedded IMAGE subtitle can
' be burned into a conversion (the web player's rule:
' burn = the number in s<n> when kind is "image" and the
' sub is not external); text and sidecar subtitles cannot
' be drawn on a Roku conversion at all.

' Whether the server picks which copy of it plays: a film or
' an episode nobody picked a copy of.
function pbServerPicksCopy(item as object) as boolean
    return (item.itemType = "movie" or item.itemType = "episode") and item.part = ""
end function

' The file that really plays: what the server picked
' (AutoPlayback's itemFor / partFor), else what was asked for.
' Its tracks, subtitles and chapters are asked for with this,
' not with the item: another copy has other languages, and a
' subtitle of another cut doesn't fit.
function pbPlaysOf(item as object, decision as dynamic) as object
    out = { itemType: item.itemType, itemId: item.itemId, part: item.part }
    if decision = invalid or decision.autoFile = "" then return out
    out.part = decision.autoFile
    if decision.autoItem <> "" then out.itemId = decision.autoItem
    return out
end function

' The tracks route's path for an item (the part rides
' when the item carries one).
function pbTracksPath(item as object) as string
    p = "/api/player/tracks/" + item.itemType + "/" + item.itemId
    if item.part <> "" then p = p + "?part=" + hmUrlEncode(item.part)
    return p
end function

' One audio track's sheet label (Android's
' ServerAudioTrack.label): the language, or "Audio N"
' (1-based) when the file names none, plus the track's
' own title when it has one. The language rides as the
' server's code — Android spells the display name from
' its locale tables, which the port has no equivalent
' of; the code is what the file itself claims.
function pbServerAudioLabel(track as object) as string
    idx = hmIntOrDef(track.index, 0)
    lang = hmPrimStr(track.language)
    if lang = "" then lang = "Audio " + iplIntStr(idx + 1)
    title = hmPrimStr(track.title)
    if title <> "" then return lang + " · " + title
    return lang
end function

' One audio track's sheet detail (Android's
' ServerAudioTrack.detail): the channel layout in words
' and the codec, upper-cased as Android spells it.
function pbServerAudioDetail(track as object) as string
    parts = []
    ch = hmIntOrDef(track.channels, 0)
    chLabel = ""
    if ch = 1
        chLabel = "Mono"
    else if ch = 2
        chLabel = "Stereo"
    else if ch = 6
        chLabel = "5.1"
    else if ch = 8
        chLabel = "7.1"
    else if ch > 0
        chLabel = iplIntStr(ch) + " ch"
    end if
    if chLabel <> "" then parts.Push(chLabel)
    codec = hmPrimStr(track.codec)
    if codec <> "" then parts.Push(ucase(codec))
    out = ""
    for i = 0 to parts.Count() - 1
        if i > 0 then out = out + " · "
        out = out + parts[i]
    end for
    return out
end function

' One subtitle's sheet label (Android's
' SubtitleLanguages.label): the language (or "Unknown
' language"), an (AI) mark for an AI-generated sub, and
' the title when the sub carries one and is not AI.
function pbServerSubLabel(track as object) as string
    lang = hmPrimStr(track.language)
    if lang = "" then lang = "Unknown language"
    ai = hmBoolOrDef(track.ai, false)
    if ai then return lang + " (AI)"
    title = hmPrimStr(track.title)
    if title <> "" then return lang + " · " + title
    return lang
end function

' One subtitle's sheet detail (Android's
' SubtitleLanguages.detail): the first that applies of
' low-confidence (an AI sub the recognizer doubted),
' Forced, SDH, File (a sidecar).
function pbServerSubDetail(track as object) as string
    if hmBoolOrDef(track.ai, false) and hmBoolOrDef(track.low_confidence, false) then return "low confidence"
    if hmBoolOrDef(track.forced, false) then return "Forced"
    if hmBoolOrDef(track.sdh, false) then return "SDH"
    if hmBoolOrDef(track.external, false) then return "File"
    return ""
end function

' The burn number a subtitle takes on a conversion: the
' n in its s<n> id, and only for an embedded image sub;
' -1 for everything else (text subs and sidecars cannot
' be burned — see the section header).
function pbServerSubBurn(track as object) as integer
    if hmBoolOrDef(track.external, false) then return -1
    if hmPrimStr(track.kind) <> "image" then return -1
    id = hmPrimStr(track.id)
    if left(id, 1) <> "s" then return -1
    n = mid(id, 2)
    if n = "" then return -1
    for i = 1 to len(n)
        c = mid(n, i, 1)
        if c < "0" or c > "9" then return -1
    end for
    return val(n)
end function

' The tracks answer shaped for the sheet: audio rows
' {index, label, detail} in the file's order (an entry
' with no explicit index takes its position, Android's
' own fallback), subtitle rows {burn, label, detail,
' kind, id} with burn -1 for the unburnable (kind/id
' ride along so the sheet can tell a text sub — which
' the server-subtitle rows cover — from an unburnable
' picture one). has=false when the answer carries
' neither list — the caller then keeps the node's own
' lists and says so on the sheet.
function pbParseServerTracks(data as dynamic) as object
    out = { has: false, audio: [], subs: [] }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    aud = data.audio
    if aud <> invalid and rkType(aud) = "roArray"
        apos = 0
        for each t in aud
            if t <> invalid and rkType(t) = "roAssociativeArray"
                idx = hmIntOrDef(t.index, -1)
                if idx < 0 then idx = apos
                norm = { index: idx, language: hmPrimStr(t.language), title: hmPrimStr(t.title), channels: hmIntOrDef(t.channels, 0), codec: hmPrimStr(t.codec) }
                out.audio.Push({ index: idx, label: pbServerAudioLabel(norm), detail: pbServerAudioDetail(norm), language: norm.language, title: norm.title })
            end if
            apos = apos + 1
        end for
    end if
    subs = data.subtitles
    if subs <> invalid and rkType(subs) = "roArray"
        for each t in subs
            if t <> invalid and rkType(t) = "roAssociativeArray"
                out.subs.Push({ burn: pbServerSubBurn(t), label: pbServerSubLabel(t), detail: pbServerSubDetail(t), kind: hmPrimStr(t.kind), id: hmPrimStr(t.id) })
            end if
        end for
    end if
    out.has = out.audio.Count() > 0 or out.subs.Count() > 0
    return out
end function

' A conversion's total length when the playable answer
' carried no duration: an ESTIMATE — the loaded stream
' begins transStartSec into the item and the node reports
' the remainder it loaded, so the total is the two added.
' It firms up as seeks re-base the start. 0 when the node
' has reported no duration yet (nothing honest to say).
function pbTranscodeDurationMs(startSec as double, nodeDurMs as longinteger) as longinteger
    if nodeDurMs <= 0& then return 0&
    return int(startSec * 1000.0) * 1& + nodeDurMs
end function

' What a Video node error means, as one decision, in
' the order the tries run:
'   "fallback" direct play failed and the playable
'              answer named a fallback conversion not
'              yet tried — switch to it FIRST (once). A
'              decode failure is the common case and the
'              conversion is the answer's own remedy;
'              re-asking first would only re-mint the
'              same unplayable direct address.
'   "refetch"  the address was a token address and no
'              retry has run yet — the token may simply
'              be dead (the 401 rule: re-ask playable
'              once; the node exposes no HTTP status, so
'              an error with nothing better to try takes
'              this path). This is also where a fallback
'              that itself failed lands: the re-ask mints
'              fresh addresses all round.
'   "show"     nothing left to try: surface the error
function pbNodeErrorAction(fromToken as boolean, retried as boolean, isTranscode as boolean, hasFallback as boolean, fallbackUsed as boolean) as string
    if not isTranscode and hasFallback and not fallbackUsed then return "fallback"
    if fromToken and not retried then return "refetch"
    return "show"
end function

' The re-ask rule for a long pause: a playable answer
' older than 5 hours may carry a token inside its last
' hour (the TTL is 6), so resuming re-asks playable and
' reloads at the position before playing on. fetchedMs
' is when the answer in hand arrived (0 = no answer in
' hand — a direct address, nothing to re-ask).
function pbReaskDue(fetchedMs as longinteger, nowMs as longinteger) as boolean
    if fetchedMs <= 0& then return false
    return (nowMs - fetchedMs) > 18000000&
end function

' A log line with the credential cut out: a stream
' address's ?ct= value is a cast token — it never reaches
' print. The value is replaced with *** wherever a ct=
' param sits (after a ? or &); every other character of
' the text stands. Applied at every print site that can
' touch an address (the shell's deep-link print is the
' standing one; the player prints no addresses at all).
function pbScrubCt(text as string) as string
    out = ""
    i = 1
    n = len(text)
    while i <= n
        if mid(text, i, 3) = "ct=" and (i = 1 or mid(text, i - 1, 1) = "?" or mid(text, i - 1, 1) = "&")
            out = out + "ct=***"
            i = i + 3
            while i <= n and mid(text, i, 1) <> "&"
                i = i + 1
            end while
        else
            out = out + mid(text, i, 1)
            i = i + 1
        end if
    end while
    return out
end function

' ------------------------------------------------------------ up next

' VideoUpNext.follows: one episode, movie or youtube video
' played on its own asks the server what follows.
function pbFollowsUpNext(item as object, upcomingCount as integer) as boolean
    if item.isLiveGuide then return false
    if upcomingCount <> 0 then return false
    return item.itemType = "episode" or item.itemType = "movie" or item.itemType = "youtube"
end function

' VideoEndReturn (android) / end-return.ts (web): a video
' that ends with nothing after it goes back to its page
' instead of sitting on the last frame. It waits this
' long first; a key in that time holds it there.
function pbEndReturnAfterMs() as integer
    return 10000
end function

' Does an ended video go back at all: nothing next, not
' the guide, not a trailer, not parked in the PiP.
function pbEndReturns(hasNext as boolean, isLiveGuide as boolean, itemType as string, parked as boolean) as boolean
    if hasNext or isLiveGuide or parked then return false
    return itemType <> "trailer" and itemType <> "commercial"
end function

' Its page as a navigateRequest, or invalid to just close
' (which leaves the screen it was played from):
' an episode -> its show on that season and episode
' (ctx: /api/player/episode/<id>/context, may be invalid),
' a movie -> its page, a youtube video -> its channel on
' that video (there is no page for a video alone).
function pbEndReturn(item as object, ctx as dynamic) as dynamic
    if item = invalid then return invalid
    if item.isLiveGuide = true then return invalid
    t = item.itemType
    if t = "movie"
        if item.itemId = "" then return invalid
        return { destination: "MovieDetail", id: item.itemId }
    end if
    if t = "youtube"
        ch = ""
        if item.parentId <> invalid then ch = item.parentId
        if ch = "" then return invalid
        ttl = ""
        if item.subtitle <> invalid then ttl = item.subtitle
        return { destination: "YouTubeChannel", id: ch, title: ttl, focusVideoId: item.itemId }
    end if
    if t <> "episode" then return invalid
    show = ""
    season = invalid
    num = invalid
    if ctx <> invalid and rkType(ctx) = "roAssociativeArray"
        sid = hmIntOrInvalid(ctx.show_id)
        if sid <> invalid and sid > 0 then show = iplIntStr(sid)
        season = hmIntOrInvalid(ctx.season_number)
        num = hmIntOrInvalid(ctx.episode_number)
    end if
    if show = "" and item.parentId <> invalid then show = item.parentId
    if show = "" then return invalid
    req = { destination: "ShowDetail", id: show }
    if season <> invalid
        req.season = season
        if num <> invalid then req.episode = num
    end if
    return req
end function

' The name the wait says: a movie's title, an episode's
' show (its subtitle before " • "), a youtube channel.
function pbEndReturnName(item as object) as string
    if item = invalid then return ""
    t = item.itemType
    if t = "movie" then return item.title
    sub1 = ""
    if item.subtitle <> invalid then sub1 = item.subtitle
    if t = "youtube" then return sub1
    if t = "episode"
        i = Instr(1, sub1, " • ")
        if i > 1 then return Left(sub1, i - 1)
    end if
    return ""
end function

' What the wait says after waitedMs: "Back to Lost in 7",
' or "Closing in 7" when there is no page to go to.
function pbEndReturnText(waitedMs as dynamic, name as string, hasPage as boolean) as string
    leftMs = pbEndReturnAfterMs() - waitedMs
    secs = Int((leftMs + 999) / 1000)
    if secs < 0 then secs = 0
    n = secs.ToStr()
    if not hasPage then return "Closing in " + n
    if name = "" then name = "its page"
    return "Back to " + name + " in " + n
end function

' The tick runs every 0.4 s and the text moves once a
' second: only a changed text is written to the label.
function pbEndReturnRepaint(lastText as string, text as string) as boolean
    return text <> lastText
end function

' A key during the wait: any press keeps the video here
' (the wait and its countdown go); a release changes nothing.
function pbEndReturnAfterKey(endRet as dynamic, press as boolean) as dynamic
    if press then return invalid
    return endRet
end function

' Is the screen under the player already the page an
' ended video goes back to? Then the shell swaps it for
' the one on the episode, so Back doesn't show it twice.
' stackKind: the stack entry's kind; pageKind / pageId:
' the screen's kind and its itemId (channelId for a channel).
function pbSameEndPage(stackKind as string, pageKind as string, pageId as string, req as dynamic) as boolean
    if req = invalid or pageId = "" then return false
    d = req.destination
    if d = "ShowDetail" then return stackKind = "detail" and pageKind = "show" and pageId = req.id
    if d = "MovieDetail" then return stackKind = "detail" and pageKind = "movie" and pageId = req.id
    if d = "YouTubeChannel" then return stackKind = "listeningdetail" and pageKind = "ytchannel" and pageId = req.id
    return false
end function

' fetchUpNext's path (limit 20, the coordinator's call).
function pbUpNextPath(item as object) as string
    return "/api/player/up-next/" + item.itemType + "/" + item.itemId + "?limit=20"
end function

' UpNextResponse -> playables (PlaybackCoordinator's
' upNextPlayable): a blank title reads "Untitled", duration
' from duration_s, isVideo true. The artwork is the entry's
' own, absolutized by the caller against the base (Android
' resolves it through PlayerArtwork, falling back to the
' item's art route; the port keeps the entry's art — the
' fallback differs, the card looks the same when art exists).
function pbParseUpNext(data as dynamic) as object
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    items = data.items
    if items = invalid or rkType(items) <> "roArray" then return out
    for each entry in items
        if rkType(entry) = "roAssociativeArray"
            p = pbNormalizePlayable(entry)
            ' the server's up-next items are snake_case (item_type,
            ' item_id, parent_id: core/player/video_playlists.py);
            ' read as camelCase they came through empty and the
            ' player asked for /api/player/playable// (403) when it
            ' moved on. an entry with no kind or id is dropped.
            if p.itemType = "" then p.itemType = pbStrOf(entry.item_type)
            if p.itemId = "" then p.itemId = pbStrOf(entry.item_id)
            if p.parentId = "" then p.parentId = pbStrOf(entry.parent_id)
            if p.itemType <> "" and p.itemId <> ""
                if p.title = "" then p.title = "Untitled"
                durS = hmFloatOrInvalid(entry.duration_s)
                if durS <> invalid then p.durationMs = pbLongOf(durS * 1000.0)
                p.isVideo = true
                p.resumeMs = 0&
                out.Push(p)
            end if
        end if
    end for
    return out
end function

' VideoUpNext.card: the card shows in the last 25 s with a
' next item waiting and the item not live; secondsLeft counts
' down while autoplay is on, -1 when it waits for a press.
' Returns {show, secondsLeft}.
function pbUpNextCard(positionMs as longinteger, durationMs as longinteger, ended as boolean, hasNext as boolean, autoplay as boolean, live as boolean) as object
    if not hasNext or live then return { show: false, secondsLeft: -1 }
    if ended
        if autoplay then return { show: false, secondsLeft: -1 }
        return { show: true, secondsLeft: -1 }
    end if
    if durationMs <= 0& then return { show: false, secondsLeft: -1 }
    leftMs = durationMs - positionMs
    if leftMs <= 0& or leftMs > 25000& then return { show: false, secondsLeft: -1 }
    secs = -1
    if autoplay then secs = int((leftMs + 999&) \ 1000&)
    return { show: true, secondsLeft: secs }
end function

' VideoUpNext.asksStillWatching: after this many videos
' played on by themselves, the next one waits (0 never asks).
function pbAsksStillWatching(autoRun as integer, after as integer) as boolean
    return after > 0 and autoRun >= after
end function

' VideoUpNext.playsOn: a video played to its end goes on to
' the next one, or stops and offers it.
function pbPlaysOn(autoplay as boolean, live as boolean, hasNext as boolean) as boolean
    return live or autoplay or not hasNext
end function

' ------------------------------------------------------------ previous / history

' over, though the node doesn't say so: a playlist can promise a moment
' more than there is in its last piece, and a roku then stands on
' "playing" there for good (an episode did for 18 hours, Dec 27). endMs is
' where the node's stream ends, durMs the item's own length (0 unknown),
' stillMs how long the spot hasn't moved. a wait for more data takes longer
function pbEndStuck(itemType as string, state as string, posMs as longinteger, endMs as longinteger, durMs as longinteger, stillMs as longinteger) as boolean
    if itemType = "live_tv" or itemType = "game_watch" then return false
    wait_ = 5000&
    if state = "buffering" then wait_ = 20000& else if state <> "playing" then return false
    if stillMs < wait_ or posMs <= 0& then return false
    if endMs <= 0& then endMs = durMs
    if endMs <= 0& or posMs < endMs - 3000& then return false
    ' a stream that's still being made ends where it has got to
    return durMs <= 0& or posMs >= durMs - 15000&
end function

' VideoPrevious.restartsInstead: past 5 s in, Previous starts
' this one over instead.
function pbRestartsInstead(positionMs as longinteger) as boolean
    return positionMs > 5000&
end function

' PlaybackCoordinator.rememberPlayed + VideoPrevious.pushed:
' a video moved on from joins the history (never the guide or
' a party), replacing any earlier entry for the same item,
' newest last, capped at 30.
function pbPushHistory(history as object, played as dynamic) as object
    out = []
    if history <> invalid and rkType(history) = "roArray"
        for each h in history
            out.Push(h)
        end for
    end if
    if played = invalid or rkType(played) <> "roAssociativeArray" then return out
    if not played.isVideo or played.isLiveGuide or played.partyId <> "" then return out
    kept = []
    for each h in out
        if not (h.itemType = played.itemType and h.itemId = played.itemId) then kept.Push(h)
    end for
    kept.Push(played)
    while kept.Count() > 30
        kept.Shift()
    end while
    return kept
end function

' PlaybackCoordinator.hasPreviousVideo.
function pbHasPrevious(item as object, history as object) as boolean
    if item = invalid then return false
    if item.isLiveGuide or item.partyId <> "" then return false
    if history <> invalid and rkType(history) = "roArray" and history.Count() > 0 then return true
    return item.itemType = "episode"
end function

' VideoPrevious.episodeBefore: the owned episode just before
' (season, episode); specials (season 0) only count when one
' is playing. owned is [{id (Integer), season, episode}].
' Returns the ref AA or invalid.
function pbEpisodeBefore(owned as object, season as integer, episode as integer) as dynamic
    best = invalid
    if owned = invalid or rkType(owned) <> "roArray" then return invalid
    for each ref in owned
        if rkType(ref) = "roAssociativeArray"
            if not (season <> 0 and ref.season = 0)
                if ref.season < season or (ref.season = season and ref.episode < episode)
                    if best = invalid or ref.season > best.season or (ref.season = best.season and ref.episode > best.episode)
                        best = ref
                    end if
                end if
            end if
        end if
    end for
    return best
end function

' VideoPrevious.ownedEpisodes over the port's parsed show
' detail (videologic's vdParseShowDetail: seasons carry
' seasonNumber + episodes with id / episodeNumber / owned).
function pbOwnedEpisodes(detail as object) as object
    out = []
    if detail = invalid or rkType(detail) <> "roAssociativeArray" then return out
    seasons = detail.seasons
    if seasons = invalid or rkType(seasons) <> "roArray" then return out
    for each s in seasons
        if rkType(s) = "roAssociativeArray"
            eps = s.episodes
            if eps <> invalid and rkType(eps) = "roArray"
                for each ep in eps
                    if rkType(ep) = "roAssociativeArray" and hmBoolOrDef(ep.owned, false)
                        out.Push({ id: ep.id, season: s.seasonNumber, episode: ep.episodeNumber })
                    end if
                end for
            end if
        end if
    end for
    return out
end function

' ------------------------------------------------------------ audio order
' Media3's transport, as explicit order math: the audio queue
' plays through an ORDER (a permutation of queue indices).
' Shuffle on: a permutation with the current item first.
' Repeat cycles OFF -> ALL -> ONE (PlaybackCoordinator.
' cycleRepeatMode).

function pbRepeatCycle(mode as string) as string
    if mode = "off" then return "all"
    if mode = "all" then return "one"
    return "off"
end function

' A small deterministic RNG (the Numerical Recipes LCG,
' state kept as a Double in [0, 2^32) so every step is exact)
' so the shuffle is testable; the screen seeds it from the
' clock. Returns an Integer in [0, 2^31).
function pbRngNext(state as object) as integer
    s = state.seedD
    s = s * 1664525.0 + 1013904223.0
    s = s - int(s / 4294967296.0) * 4294967296.0
    state.seedD = s
    return int(s / 2.0)
end function

' Fisher-Yates over the indices other than the current one,
' current first: Media3 keeps the playing item current when
' shuffle is enabled.
function pbShuffledOrder(count as integer, currentIdx as integer, seed as integer) as object
    order = []
    if count <= 0 then return order
    rest = []
    for i = 0 to count - 1
        if i <> currentIdx then rest.Push(i)
    end for
    state = { seedD: (seed * 1.0) - int(seed / 4294967296.0) * 4294967296.0 }
    if state.seedD < 0 then state.seedD = state.seedD + 4294967296.0
    for i = rest.Count() - 1 to 1 step -1
        r = pbRngNext(state)
        j = r mod (i + 1)
        tmp = rest[i]
        rest[i] = rest[j]
        rest[j] = tmp
    end for
    if currentIdx >= 0 and currentIdx < count then order.Push(currentIdx)
    for each idx in rest
        order.Push(idx)
    end for
    return order
end function

' The natural order (shuffle off).
function pbNaturalOrder(count as integer) as object
    order = []
    for i = 0 to count - 1
        order.Push(i)
    end for
    return order
end function

' Where playback goes when the current item ENDS on its own:
' the order position of the next item, or -1 to stop.
' Repeat ONE restarts the item (its own position); repeat ALL
' wraps to the order's head.
function pbAutoAdvancePos(orderPos as integer, orderCount as integer, repeatMode as string) as integer
    if orderCount <= 0 then return -1
    if repeatMode = "one" then return orderPos
    if orderPos + 1 < orderCount then return orderPos + 1
    if repeatMode = "all" then return 0
    return -1
end function

' A person's own Next: the next order position, wrapping only
' under repeat ALL; -1 when there is none (the button hides).
function pbManualNextPos(orderPos as integer, orderCount as integer, repeatMode as string) as integer
    if orderCount <= 0 then return -1
    if orderPos + 1 < orderCount then return orderPos + 1
    if repeatMode = "all" and orderCount > 1 then return 0
    return -1
end function

' A person's own Previous (Media3's seekToPreviousMediaItem):
' more than 3 s in, it restarts this item ("restart"); at the
' start, the previous order position or -1.
function pbAudioPrevAction(positionMs as longinteger, orderPos as integer) as string
    if positionMs > 3000& then return "restart"
    if orderPos > 0 then return "prev"
    return "restart"
end function

' ------------------------------------------------------------ save rules

' The video overlay's save condition (VideoPlayerOverlay's
' 400 ms loop): every 30 s while playing, and once as it
' pauses, past 10 s in; never a trailer or the live guide.
function pbVideoSaveDue(item as object, isPlaying as boolean, pausedJustNow as boolean, positionMs as longinteger, lastSaveMs as longinteger, nowMs as longinteger) as boolean
    if item.itemType = "trailer" or item.itemType = "game_watch" or item.isLiveGuide then return false
    if positionMs <= 10000& then return false
    if isPlaying and nowMs - lastSaveMs >= 30000& then return true
    return pausedJustNow
end function

' syncAudioProgress's save condition: every 15 s while
' playing, and once as it pauses; podcast episodes and
' audiobooks only, past 0.
function pbAudioSaveDue(item as object, isPlaying as boolean, pausedJustNow as boolean, positionMs as longinteger, lastSaveMs as longinteger, nowMs as longinteger) as boolean
    if item.isLiveGuide then return false
    if not (item.itemType = "podcast_episode" or item.itemType = "audiobook") then return false
    if positionMs <= 0& then return false
    if isPlaying and nowMs - lastSaveMs >= 15000& then return true
    return pausedJustNow
end function

' closeVideo's reachedCredits: position >= 92% of duration.
function pbReachedCredits(positionMs as longinteger, durationMs as longinteger) as boolean
    return durationMs > 0& and (positionMs * 1.0) >= (durationMs * 1.0) * 0.92
end function

' syncAudioProgress's finished: position >= 95% of duration.
function pbAudioFinished(positionMs as longinteger, durationMs as longinteger) as boolean
    return durationMs > 0& and (positionMs * 1.0) >= (durationMs * 1.0) * 0.95
end function

' marksWatchedMidPlay (YoutubeWatchedParts.kt:127): at 92%,
' movies / home videos / youtube always, episodes when not
' the live guide.
function pbMarksWatchedMidPlay(item as object, positionMs as longinteger, durationMs as longinteger) as boolean
    if not pbReachedCredits(positionMs, durationMs) then return false
    if item.itemType = "movie" or item.itemType = "home" or item.itemType = "youtube" then return true
    return (not item.isLiveGuide) and item.itemType = "episode"
end function

' closeVideo's save decision for one closed item:
'   { save, finished, markWatched }
' The live guide never saves progress; a guide movie at
' credits is only marked watched. A trailer is never saved
' (saveOrQueue's first line).
function pbCloseSave(item as object, positionMs as longinteger, durationMs as longinteger) as object
    out = { save: false, finished: false, markWatched: false }
    if item.itemType = "trailer" or item.itemType = "game_watch" then return out
    reached = pbReachedCredits(positionMs, durationMs)
    if item.isLiveGuide
        out.markWatched = reached and item.itemType = "movie"
        return out
    end if
    out.save = true
    out.finished = reached
    out.markWatched = reached and (item.itemType = "movie" or item.itemType = "episode" or item.itemType = "youtube" or item.itemType = "home")
    return out
end function

' The closed player leaves once its last calls are out (readyAt)
' and the server has the watched mark, or took too long over it.
' The page under it reads the title again right after.
function pbCloseReady(now as longinteger, readyAt as longinteger, markDone as boolean, markUntil as longinteger) as boolean
    if now < readyAt then return false
    return markDone or now >= markUntil
end function

' saveOrQueue's gate: trailers never; the start-over hold
' blocks a save below its mark unless the save finishes or
' marks watched (finished || markWatched in the call).
function pbSaveAllowed(holds as object, item as object, positionMs as longinteger, finishedOrWatched as boolean) as boolean
    if item.itemType = "trailer" or item.itemType = "game_watch" then return false
    return pbHoldAllows(holds, pbHoldKey(item), positionMs, finishedOrWatched)
end function

' ------------------------------------------------------------ payload bodies

' Milliseconds -> the JSON number text for seconds, exact at
' ms precision (positionMs / 1000.0 in the Kotlin bodies).
function pbSecondsText(ms as longinteger) as string
    if ms < 0& then ms = 0&
    whole = ms \ 1000&
    remMs = int(ms mod 1000&)
    out = vxLongToStr(whole)
    if remMs = 0 then return out
    frac = iplIntStr(remMs)
    while len(frac) < 3
        frac = "0" + frac
    end while
    while right(frac, 1) = "0"
        frac = left(frac, len(frac) - 1)
    end while
    return out + "." + frac
end function

' PlaybackCoordinator.toRelativeArtwork: a server-absolute
' artwork URL becomes its path; file:/content: art is dropped.
function pbRelativeArtwork(url as string, base as string) as string
    raw = url
    while len(raw) > 0 and (left(raw, 1) = " " or left(raw, 1) = chr(9))
        raw = mid(raw, 2)
    end while
    while len(raw) > 0 and (right(raw, 1) = " " or right(raw, 1) = chr(9))
        raw = left(raw, len(raw) - 1)
    end while
    if raw = "" then return ""
    if rkElsewhere(raw) then return ""
    b = base
    while right(b, 1) = "/"
        b = left(b, len(b) - 1)
    end while
    if b <> "" and lcase(left(raw, len(b))) = lcase(b)
        rel = mid(raw, len(b) + 1)
        if left(rel, 1) = "/" then return rel
    end if
    return raw
end function

' PlayerLinks.progressHref: the web link saved with progress.
function pbProgressHref(item as object) as string
    t = item.itemType
    if t = "movie" then return "/player/movies/" + item.itemId
    if t = "show" then return "/player/tv/" + item.itemId
    if t = "episode"
        if item.parentId <> "" then return "/player/tv/" + item.parentId
        return "/player/tv"
    end if
    if t = "youtube"
        ' YoutubeLinks.videoHref (YoutubeLinks.kt:10-13):
        ' the channel's video link when a channel is known,
        ' else the youtube page — ?video=, and both parts
        ' percent-encoded (enc: URLEncoder, space %20)
        if item.parentId <> "" then return "/player/youtube/" + hmUrlEncode(item.parentId) + "?video=" + hmUrlEncode(item.itemId)
        return "/player/youtube"
    end if
    if t = "home" then return "/player/home-videos"
    if t = "audiobook" then return "/player/audiobooks/" + item.itemId
    if t = "podcast" or t = "podcast_episode" then return "/player/podcasts"
    return "/player/music"
end function

' PlayerLinks.progressParentId: a youtube video's channel;
' other kinds never send one.
function pbProgressParentId(item as object) as string
    if item.itemType = "youtube" and item.parentId <> "" then return item.parentId
    return ""
end function

' buildProgressMeta's JSON object (ProgressMeta): non-blank
' title / subtitle, the relativized artwork as artwork AND
' backdrop, href, and parent_id only when there is one.
function pbProgressMetaJson(item as object, base as string) as string
    parts = []
    if item.title <> "" then parts.Push(chr(34) + "title" + chr(34) + ":" + vxEscapeJsonString(item.title))
    if item.subtitle <> "" then parts.Push(chr(34) + "subtitle" + chr(34) + ":" + vxEscapeJsonString(item.subtitle))
    relArt = pbRelativeArtwork(item.artwork, base)
    if relArt <> ""
        parts.Push(chr(34) + "artwork" + chr(34) + ":" + vxEscapeJsonString(relArt))
        parts.Push(chr(34) + "backdrop" + chr(34) + ":" + vxEscapeJsonString(relArt))
    end if
    parts.Push(chr(34) + "href" + chr(34) + ":" + vxEscapeJsonString(pbProgressHref(item)))
    parent = pbProgressParentId(item)
    if parent <> "" then parts.Push(chr(34) + "parent_id" + chr(34) + ":" + vxEscapeJsonString(parent))
    out = "{"
    for i = 0 to parts.Count() - 1
        if i > 0 then out = out + ","
        out = out + parts[i]
    end for
    return out + "}"
end function

' PlaybackProgressRequest (PUT /api/player/progress):
' duration_seconds only when the duration is known (> 0);
' meta always (buildProgressMeta never returns null).
function pbProgressBody(item as object, positionMs as longinteger, durationMs as longinteger, finished as boolean, base as string) as string
    out = "{"
    out = out + chr(34) + "item_type" + chr(34) + ":" + vxEscapeJsonString(item.itemType)
    out = out + "," + chr(34) + "item_id" + chr(34) + ":" + vxEscapeJsonString(item.itemId)
    out = out + "," + chr(34) + "position_seconds" + chr(34) + ":" + pbSecondsText(positionMs)
    if durationMs > 0& then out = out + "," + chr(34) + "duration_seconds" + chr(34) + ":" + pbSecondsText(durationMs)
    out = out + "," + chr(34) + "finished" + chr(34) + ":"
    if finished then out = out + "true" else out = out + "false"
    out = out + "," + chr(34) + "meta" + chr(34) + ":" + pbProgressMetaJson(item, base)
    return out + "}"
end function

' PresenceHeartbeatRequest (POST /api/player/presence):
' duration only when > 0; channel only when the item carries
' one; meta's artwork is the relativized one (the
' coordinator's reportPresence; the video overlay passes the
' raw URL — the relativized form is the server's stored
' shape either way, and the coordinator is the engine this
' file translates).
' DIVERGENCE: "buffering" is always false here. Android's
' heartbeat carries a real stall signal (its auto-playback
' machinery reports a playing item running thin); the port
' has no equivalent signal from the Video node wired, so it
' sends the field's default. See docs/pages/player.md §9.
function pbPresenceBody(sessionId as string, item as object, positionMs as longinteger, durationMs as longinteger, paused as boolean, base as string) as string
    if positionMs < 0& then positionMs = 0&
    out = "{"
    out = out + chr(34) + "session" + chr(34) + ":" + vxEscapeJsonString(sessionId)
    out = out + "," + chr(34) + "item_type" + chr(34) + ":" + vxEscapeJsonString(item.itemType)
    out = out + "," + chr(34) + "item_id" + chr(34) + ":" + vxEscapeJsonString(item.itemId)
    out = out + "," + chr(34) + "position" + chr(34) + ":" + pbSecondsText(positionMs)
    if durationMs > 0& then out = out + "," + chr(34) + "duration" + chr(34) + ":" + pbSecondsText(durationMs)
    out = out + "," + chr(34) + "playing" + chr(34) + ":"
    if paused then out = out + "false" else out = out + "true"
    out = out + "," + chr(34) + "live" + chr(34) + ":"
    if item.isLiveGuide then out = out + "true" else out = out + "false"
    if item.channelId <> ""
        ch = "{" + chr(34) + "id" + chr(34) + ":" + vxEscapeJsonString(item.channelId)
        ch = ch + "," + chr(34) + "name" + chr(34) + ":" + vxEscapeJsonString(item.channelName)
        if item.channelNumber >= 0 then ch = ch + "," + chr(34) + "number" + chr(34) + ":" + iplIntStr(item.channelNumber)
        ch = ch + "}"
        out = out + "," + chr(34) + "channel" + chr(34) + ":" + ch
    end if
    ' the heartbeat's meta is ProgressMeta without href /
    ' parent (sendPresence builds it from title/subtitle/art)
    metaParts = []
    if item.title <> "" then metaParts.Push(chr(34) + "title" + chr(34) + ":" + vxEscapeJsonString(item.title))
    if item.subtitle <> "" then metaParts.Push(chr(34) + "subtitle" + chr(34) + ":" + vxEscapeJsonString(item.subtitle))
    relArt = pbRelativeArtwork(item.artwork, base)
    if relArt <> ""
        metaParts.Push(chr(34) + "artwork" + chr(34) + ":" + vxEscapeJsonString(relArt))
        metaParts.Push(chr(34) + "backdrop" + chr(34) + ":" + vxEscapeJsonString(relArt))
    end if
    meta = "{"
    for i = 0 to metaParts.Count() - 1
        if i > 0 then meta = meta + ","
        meta = meta + metaParts[i]
    end for
    meta = meta + "}"
    out = out + "," + chr(34) + "meta" + chr(34) + ":" + meta
    out = out + "," + chr(34) + "buffering" + chr(34) + ":false"
    return out + "}"
end function

' The real Live TV session calls (PlayerApiClient.kt:2648,
' 2657, 2665): tune is the guide's (utilitylogic owns it);
' the player heartbeats every 15 s while a live_tv item
' plays and leaves on close. Bodies are "{}".
function pbLiveHeartbeatPath(channelId as string) as string
    return "/api/live/heartbeat/" + hmUrlEncode(channelId)
end function

function pbLiveLeavePath(channelId as string) as string
    return "/api/live/leave/" + hmUrlEncode(channelId)
end function

' clearPresence's path: DELETE with the session as a query
' param (encodeSeg; the id's own chars are URL-safe).
function pbClearPresencePath(sessionId as string) as string
    return "/api/player/presence?session=" + hmUrlEncode(sessionId)
end function

' APP_PRESENCE_SESSION: "android-" + a random UUID's first 12
' chars, once per app process. The port's is "roku-" + the
' same 12 chars of its own UUID (GetRandomUUID on device);
' the screen mints it once at first use and keeps it for the
' process — this helper is the pure shape.
function pbPresenceSessionId(uuidText as string) as string
    return "roku-" + left(uuidText, 12)
end function

' ------------------------------------------------------------ Equalizer (EqCurves)

' EqCurves.PRESETS, in order, gains in dB for the five
' centres (60 / 230 / 910 / 3.6k / 14k Hz).
function pbEqPresets() as object
    return [
        { key: "flat", label: "Flat", gains: [0.0, 0.0, 0.0, 0.0, 0.0] },
        { key: "bass", label: "Bass boost", gains: [6.0, 4.0, 0.0, 0.0, 0.0] },
        { key: "treble", label: "Treble boost", gains: [0.0, 0.0, 0.0, 3.0, 6.0] },
        { key: "loudness", label: "Loudness", gains: [5.0, 2.0, -1.0, 2.0, 4.0] },
        { key: "vocal", label: "Vocal", gains: [-2.0, -1.0, 3.0, 3.0, 0.0] },
        { key: "rock", label: "Rock", gains: [4.0, 2.0, -1.0, 2.0, 4.0] },
        { key: "electronic", label: "Electronic", gains: [5.0, 3.0, 0.0, 2.0, 4.0] },
        { key: "hiphop", label: "Hip-hop", gains: [5.0, 3.0, 0.0, 1.0, 2.0] },
        { key: "acoustic", label: "Acoustic", gains: [3.0, 1.0, 1.0, 2.0, 2.0] },
        { key: "classical", label: "Classical", gains: [3.0, 2.0, -1.0, 2.0, 3.0] },
        { key: "small", label: "Small speakers", gains: [-3.0, 0.0, 2.0, 3.0, 1.0] },
        { key: "night", label: "Late night", gains: [-3.0, -1.0, 2.0, 1.0, -2.0] }
    ]
end function

function pbEqPreset(key as string) as dynamic
    for each p in pbEqPresets()
        if p.key = key then return p
    end for
    return invalid
end function

' EqCurves.parseCustom: "3,0,-2,1,4" from the prefs.
' Android splits, DROPS the tokens that don't parse
' (mapNotNull toFloatOrNull), and only then checks the
' count: five kept values or flat. Values clamp to ±12 dB.
function pbEqParseCustom(raw as string) as object
    flat = [0.0, 0.0, 0.0, 0.0, 0.0]
    if raw = "" then return flat
    parts = raw.Split(",")
    kept = []
    for each part in parts
        t = part
        while left(t, 1) = " "
            t = mid(t, 2)
        end while
        while right(t, 1) = " "
            t = left(t, len(t) - 1)
        end while
        if hmIsNumberText(t) then kept.Push(val(t))
    end for
    if kept.Count() <> 5 then return flat
    out = []
    for each v in kept
        if v > 12.0 then v = 12.0
        if v < -12.0 then v = -12.0
        out.Push(v)
    end for
    return out
end function

' EqCurves.formatCustom: gains rounded to the nearest 0.5,
' Kotlin Float text ("3.0", "-2.5").
function pbEqFormatCustom(gains as object) as string
    parts = []
    for each g in gains
        ' Kotlin roundToInt is floor(x + 0.5): halves go
        ' toward +infinity, so -1.25 -> -1.0 (NOT away from
        ' zero). int() floors in the desktop harness and
        ' truncates on device; both agree on positives, so
        ' the value is shifted positive before int() and
        ' the shift taken back off.
        halves = int(g * 2.0 + 0.5 + 1024.0) - 1024
        v = halves / 2.0
        sign = ""
        av = v
        if v < 0
            sign = "-"
            av = -v
        end if
        if av = int(av)
            parts.Push(sign + iplIntStr(int(av)) + ".0")
        else
            parts.Push(sign + iplIntStr(int(av)) + ".5")
        end if
    end for
    out = ""
    for i = 0 to parts.Count() - 1
        if i > 0 then out = out + ","
        out = out + parts[i]
    end for
    return out
end function

' EqCurves.gainsFor: a preset's curve, or "custom"'s from
' the prefs; an unknown preset is the first (Flat).
function pbEqGainsFor(presetKey as string, customRaw as string) as object
    if presetKey = "custom" then return pbEqParseCustom(customRaw)
    p = pbEqPreset(presetKey)
    if p = invalid then p = pbEqPresets()[0]
    return p.gains
end function

' EqualizerUi.eqLabel: what the EQ button / row says.
' prefs is the deviceprefs AA (eq_enabled / eq_preset).
function pbEqLabel(prefs as object) as string
    if not prefs.eq_enabled then return "EQ"
    if prefs.eq_preset = "custom" then return "EQ · Custom"
    p = pbEqPreset(prefs.eq_preset)
    if p = invalid then return "EQ · Flat"
    return "EQ · " + p.label
end function

' The band labels (EqCurves.BAND_LABELS) and centres.
function pbEqBandLabels() as object
    return ["60", "230", "910", "3.6k", "14k"]
end function

' the server's bands are the ones the curves here are drawn for
function pbEqSameBands(bands as dynamic) as boolean
    if rkType(bands) <> "roArray" or bands.Count() <> 5 then return false
    ours = [60, 230, 910, 3600, 14000]
    for i = 0 to 4
        if hmIntOrDef(bands[i], 0) <> ours[i] then return false
    end for
    return true
end function

' ------------------------------------------------------------ skip markers
'
' Ported from the shared player's VideoSkip.kt +
' VideoSkipButton.kt and the overlay's fetch rules
' (VideoPlayerOverlay.kt): markers come from
' GET /api/player/markers/{type}/{id} for movies and
' episodes only (never live guide), as
' {markers: [{kind, start, end, source, label,
' post_credits: {start, end} | null}]} with times in
' seconds. A span offers when the position is inside it
' (from start - 0.5 s); the skip lands on the span's end,
' or on the post-credits scene's start for credits; a
' target within 2 s of the position offers nothing.

function pbMarkersPath(itemType as string, itemId as string) as string
    return "/api/player/markers/" + itemType + "/" + itemId
end function

function pbParseMarkers(data as dynamic) as object
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    list = data.markers
    if list = invalid or rkType(list) <> "roArray" then return out
    for each e in list
        if rkType(e) = "roAssociativeArray"
            startS = hmFloatOrInvalid(e.start)
            if startS <> invalid
                endMs = -1&
                endS = hmFloatOrInvalid(e.end)
                if endS <> invalid then endMs = pbLongOf(endS * 1000.0)
                postStartMs = -1&
                postEndMs = -1&
                pc = e.post_credits
                if pc <> invalid and rkType(pc) = "roAssociativeArray"
                    ps = hmFloatOrInvalid(pc.start)
                    if ps <> invalid then postStartMs = pbLongOf(ps * 1000.0)
                    pe = hmFloatOrInvalid(pc.end)
                    if pe <> invalid then postEndMs = pbLongOf(pe * 1000.0)
                end if
                out.Push({
                    kind: hmPrimStr(e.kind),
                    label: hmPrimStr(e.label),
                    startMs: pbLongOf(startS * 1000.0),
                    endMs: endMs,
                    postStartMs: postStartMs,
                    postEndMs: postEndMs
                })
            end if
        end if
    end for
    return out
end function

' VideoSkips.defaultLabel: the four kinds that ever
' offer; anything else (commercials included) never does.
function pbSkipDefaultLabel(kind as string) as string
    if kind = "recap" then return "Skip recap"
    if kind = "intro" then return "Skip intro"
    if kind = "credits" then return "Skip credits"
    if kind = "preview" then return "Skip preview"
    return ""
end function

' VideoSkipButton's undo words.
function pbSkipUndoLabel(kind as string) as string
    if kind = "intro" then return "Watch the intro"
    if kind = "recap" then return "Watch the recap"
    return "Watch it"
end function

' The span's identity inside one item: kind + its start,
' the overlay's declined-set key (kind:fromSeconds).
function pbSkipKey(mk as object) as string
    return mk.kind + ":" + vxLongToStr(mk.startMs \ 1000&)
end function

' VideoSkips.at: the first span (commercials and
' unlabelled kinds aside) holding the position, with its
' landing point; invalid when none offers. The marker's
' own label wins over the kind's default.
function pbSkipAt(markers as object, posMs as longinteger, durMs as longinteger) as dynamic
    for each mk in markers
        defLabel = pbSkipDefaultLabel(mk.kind)
        if mk.kind = "commercial" or defLabel = ""
            ' never offers: not this span's turn to decide
        else if posMs < mk.startMs - 500&
            ' not reached yet
        else if mk.endMs >= 0& and posMs >= mk.endMs
            ' already past it
        else
            ' the first span holding the position decides,
            ' even when its landing is too close to offer
            toMs = mk.endMs
            if mk.kind = "credits" and mk.postStartMs >= 0& then toMs = mk.postStartMs
            if toMs < 0&
                toMs = durMs
            else if durMs > 0& and toMs > durMs
                toMs = durMs
            end if
            if toMs <= posMs + 2000& then return invalid
            lbl = mk.label
            if lbl = "" then lbl = defLabel
            return { kind: mk.kind, label: lbl, fromMs: mk.startMs, toMs: toMs, key: pbSkipKey(mk) }
        end if
    end for
    return invalid
end function

' PlayerSettings' per-kind mode: skip_intro /
' skip_credits / skip_recap off the shell settings;
' preview (and anything unknown) always asks.
function pbSkipMode(kind as string, introMode as string, creditsMode as string, recapMode as string) as string
    mode = "ask"
    if kind = "intro"
        mode = introMode
    else if kind = "credits"
        mode = creditsMode
    else if kind = "recap"
        mode = recapMode
    end if
    if mode <> "auto" and mode <> "never" then mode = "ask"
    return mode
end function

' ------------------------------------------------------------ chapters
'
' GET /api/player/chapters/{type}/{id} (+ ?part=) ->
' {chapters: [{start, end, title, thumb}]} in seconds
' (PlayerApiClient.parseChapters): entries with no start
' are dropped, a missing title reads "Chapter {n}" off
' the ORIGINAL index, the list is sorted by start. The
' overlay discards a single whole-file "chapter".

function pbChaptersPath(itemType as string, itemId as string, part as string) as string
    p = "/api/player/chapters/" + itemType + "/" + itemId
    if part <> "" then p = p + "?part=" + part
    return p
end function

function pbParseChapters(data as dynamic) as object
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    list = data.chapters
    if list = invalid or rkType(list) <> "roArray" then return out
    idx = 0
    for each e in list
        if rkType(e) = "roAssociativeArray"
            startS = hmFloatOrInvalid(e.start)
            if startS <> invalid
                endMs = -1&
                endS = hmFloatOrInvalid(e.end)
                if endS <> invalid then endMs = pbLongOf(endS * 1000.0)
                title = hmPrimStr(e.title)
                if title = "" then title = "Chapter " + iplIntStr(idx + 1)
                out.Push({ startMs: pbLongOf(startS * 1000.0), endMs: endMs, title: title, thumb: hmPrimStr(e.thumb) })
            end if
        end if
        idx = idx + 1
    end for
    ' sorted by start (insertion sort: chapter counts are small)
    for i = 1 to out.Count() - 1
        cur = out[i]
        j = i - 1
        while j >= 0 and out[j].startMs > cur.startMs
            out[j + 1] = out[j]
            j = j - 1
        end while
        out[j + 1] = cur
    end for
    return out
end function

' The overlay's single whole-file discard: one chapter
' starting at 0 that runs to (within a second of) the
' end — or has no end at all — is no chapter at all.
function pbChaptersUsable(chapters as object, durMs as longinteger) as object
    if chapters.Count() <> 1 then return chapters
    c = chapters[0]
    if c.startMs <> 0& then return chapters
    if c.endMs < 0& then return []
    if durMs > 0& and c.endMs >= durMs - 1000& then return []
    return chapters
end function

' Chapters.currentIndex: the last chapter that started
' at or before the position; -1 before the first.
function pbChapterIndexAt(chapters as object, posMs as longinteger) as integer
    idx = -1
    for i = 0 to chapters.Count() - 1
        if chapters[i].startMs <= posMs then idx = i
    end for
    return idx
end function

' ------------------------------------------------------------ HLS quality + versions
'
' The tracks sheet's VIDEO QUALITY section
' (AudioSubsSheet.kt): "Direct Play (Original)", then
' the server's HLS rungs from
' GET /api/player/hls/capabilities ->
' {qualities: [{id, label, max_height}], hdr_tonemap}.
' A pick runs POST /api/player/hls/start
' {kind, id, quality, start_s, audio,
' replace_session_id, hdr_supported} ->
' {success, session: {session_id, quality, start_s,
' playlist_url, ...}, error}; leaving a session is
' DELETE /api/player/hls/{sessionId}.

function pbHlsCapsPath() as string
    return "/api/player/hls/capabilities"
end function

function pbParseHlsCaps(data as dynamic) as object
    out = { has: false, qualities: [], hdrTonemap: false }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    list = data.qualities
    if list = invalid or rkType(list) <> "roArray" then return out
    for each e in list
        if rkType(e) = "roAssociativeArray"
            id = hmPrimStr(e.id)
            if id <> ""
                lbl = hmPrimStr(e.label)
                if lbl = "" then lbl = id
                out.qualities.Push({ id: id, label: lbl, maxHeight: hmIntOrDef(e.max_height, 0) })
            end if
        end if
    end for
    out.has = out.qualities.Count() > 0
    out.hdrTonemap = hmBoolOrDef(data.hdr_tonemap, false)
    return out
end function

' A rung's sheet label: the plain "original" rung is the
' one that reads "(HLS)" after its name (the direct row
' above it already claims "Original").
function pbHlsQualityLabel(q as object) as string
    if q.id = "original" then return q.label + " (HLS)"
    return q.label
end function

function pbHlsStartBody(itemType as string, itemId as string, quality as string, startMs as longinteger, audioIdx as integer, replaceId as string, hdrSupported as boolean) as string
    idJson = vxEscapeJsonString(itemId)
    if hmIsIntText(itemId) then idJson = itemId
    repJson = "null"
    if replaceId <> "" then repJson = vxEscapeJsonString(replaceId)
    hdrJson = "false"
    if hdrSupported then hdrJson = "true"
    return "{""kind"":" + vxEscapeJsonString(itemType) + ",""id"":" + idJson + ",""quality"":" + vxEscapeJsonString(quality) + ",""start_s"":" + pbSecondsText(startMs) + ",""audio"":" + iplIntStr(audioIdx) + ",""replace_session_id"":" + repJson + ",""hdr_supported"":" + hdrJson + "}"
end function

function pbParseHlsStart(data as dynamic) as object
    out = { ok: false, sessionId: "", quality: "", startMs: 0&, playlistUrl: "", error: "" }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    out.error = hmPrimStr(data.error)
    if not hmBoolOrDef(data.success, false) then return out
    sess = data.session
    if sess = invalid or rkType(sess) <> "roAssociativeArray" then return out
    out.sessionId = hmPrimStr(sess.session_id)
    out.quality = hmPrimStr(sess.quality)
    startS = hmFloatOrInvalid(sess.start_s)
    if startS <> invalid then out.startMs = pbLongOf(startS * 1000.0)
    out.playlistUrl = hmPrimStr(sess.playlist_url)
    out.ok = out.sessionId <> "" and out.playlistUrl <> ""
    return out
end function

function pbHlsSessionPath(sessionId as string) as string
    return "/api/player/hls/" + sessionId
end function

' Versions (PlayVersion.kt over
' GET /api/player/versions/{kind}/{id}): the headline is
' "4K · Dolby Vision · Atmos 7.1" shaped — resolution
' word, dynamic range word, audio word — and the detail
' "{library} · {size} · {edition}", falling back to the
' file name when all three are empty.

function pbVersionsPath(itemType as string, itemId as string) as string
    return "/api/player/versions/" + itemType + "/" + itemId
end function

function pbVersionDynWord(raw as string) as string
    d = lcase(hmTrim(raw))
    if d = "dv" or d = "dolby vision" or d = "dolbyvision" then return "Dolby Vision"
    if d = "hdr10+" or d = "hdr10plus" then return "HDR10+"
    if d = "hdr" or d = "hdr10" then return "HDR10"
    if d = "hlg" then return "HLG"
    if d = "sdr" then return ""
    return raw
end function

function pbVersionLayout(channels as integer) as string
    if channels = 8 then return "7.1"
    if channels = 6 then return "5.1"
    if channels = 2 then return "Stereo"
    if channels = 1 then return "Mono"
    if channels > 0 then return iplIntStr(channels) + "ch"
    return ""
end function

function pbVersionSizeText(sizeBytes as longinteger) as string
    if sizeBytes <= 0& then return ""
    gb = sizeBytes / 1000000000.0
    if gb >= 0.95
        tenths = int(gb * 10.0 + 0.5)
        return iplIntStr(tenths \ 10) + "." + iplIntStr(tenths mod 10) + " GB"
    end if
    mb = int(sizeBytes / 1000000.0 + 0.5)
    if mb < 1 then mb = 1
    return iplIntStr(mb) + " MB"
end function

function pbVersionHeadline(v as object) as string
    parts = []
    if v.height >= 2000
        parts.Push("4K")
    else if v.height > 0
        parts.Push(iplIntStr(v.height) + "p")
    else if v.resolution <> ""
        parts.Push(v.resolution)
    end if
    dyn = pbVersionDynWord(v.dynRange)
    if dyn <> "" then parts.Push(dyn)
    layout = pbVersionLayout(v.channels)
    audio = ""
    if v.atmos
        audio = "Atmos"
        if layout <> "" then audio = audio + " " + layout
    else if v.audioCodec <> "" and layout <> ""
        audio = ucase(v.audioCodec) + " " + layout
    else if v.audioCodec <> ""
        audio = ucase(v.audioCodec)
    else
        audio = layout
    end if
    if audio <> "" then parts.Push(audio)
    out = ""
    for each p in parts
        if out <> "" then out = out + " · "
        out = out + p
    end for
    return out
end function

function pbVersionDetail(v as object) as string
    parts = []
    if v.library <> "" then parts.Push(v.library)
    sizeText = pbVersionSizeText(v.sizeBytes)
    if sizeText <> "" then parts.Push(sizeText)
    if v.edition <> "" then parts.Push(v.edition)
    out = ""
    for each p in parts
        if out <> "" then out = out + " · "
        out = out + p
    end for
    if out = "" then out = v.fileName
    return out
end function

' the item to start for a copy that's catalogued as an item of its own
' (the same film in the 4K library): the server knows the file under that
' item only. invalid: the copy is the playing item's own, which re-asks
' for another file of itself
function pbVersionEntry(cur as object, itemId as string, fileId as string, posMs as dynamic) as object
    if itemId = "" or itemId = cur.itemId then return invalid
    entry = {}
    for each k in cur
        entry[k] = cur[k]
    end for
    entry.itemId = itemId
    entry.part = fileId
    entry.resumeMs = posMs
    ' exactly here, also when this one was started with "Start over"
    entry.startIntent = "AUTO"
    entry.Delete("cameFrom")
    return entry
end function

function pbParseVersions(data as dynamic) as object
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    list = data.versions
    if list = invalid or rkType(list) <> "roArray" then return out
    for each e in list
        if rkType(e) = "roAssociativeArray"
            sizeF = hmFloatOrInvalid(e.size_bytes)
            sizeBytes = 0&
            if sizeF <> invalid then sizeBytes = pbLongOf(sizeF)
            v = {
                itemId: hmPrimStr(e.item_id),
                fileId: hmPrimStr(e.file_id),
                height: hmIntOrDef(e.height, 0),
                resolution: hmPrimStr(e.resolution),
                videoCodec: hmPrimStr(e.video_codec),
                audioCodec: hmPrimStr(e.audio_codec),
                dynRange: hmPrimStr(e.dynamic_range),
                channels: hmIntOrDef(e.audio_channels, 0),
                atmos: hmBoolOrDef(e.atmos, false),
                edition: hmPrimStr(e.edition),
                sizeBytes: sizeBytes,
                library: hmPrimStr(e.library),
                fileName: hmPrimStr(e.file_name)
            }
            v.headline = pbVersionHeadline(v)
            v.detail = pbVersionDetail(v)
            out.Push(v)
        end if
    end for
    return out
end function

' ------------------------------------------------- video More panel
'
' TvPlayerMorePanel's data (the panel's loadMorePanel): the
' item's notes — marks and comments on one list — and the
' About block's meta line. Notes: GET
' /api/player/notes/{type}/{id} -> {notes: [{id, body, at
' (seconds; null for a comment), shared, profile: {name},
' created_at, profile_id, mine}]} (PlayerModels.kt's
' PlayerNote). A mark carries `at`; a comment's is null.
' Adding a mark POSTs the same path with
' {body: "", at: <seconds>, shared: false}
' (NoteCreateRequest, PlayerModels.kt).

function pbNotesPath(itemType as string, itemId as string) as string
    return "/api/player/notes/" + itemType + "/" + itemId
end function

function pbParseNote(e as dynamic) as object
    if e = invalid or rkType(e) <> "roAssociativeArray" then return invalid
    atSec = -1.0
    atF = hmFloatOrInvalid(e.at)
    if atF <> invalid then atSec = atF
    name = ""
    prof = e.profile
    if prof <> invalid and rkType(prof) = "roAssociativeArray" then name = hmPrimStr(prof.name)
    return {
        id: hmIntOrDef(e.id, 0),
        body: hmPrimStr(e.body),
        atSec: atSec,
        profileName: name,
        mine: hmBoolOrDef(e.mine, false)
    }
end function

function pbParseNotes(data as dynamic) as object
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    list = data.notes
    if list = invalid or rkType(list) <> "roArray" then return out
    for each e in list
        n = pbParseNote(e)
        if n <> invalid then out.Push(n)
    end for
    return out
end function

' the show id the episode panel falls back to when
' its context fetch fails: loadMorePanel's
' ctx?.showId ?: item.parentId?.toIntOrNull() — the
' playable's parentId, when it carries a usable one.
' 0 when it doesn't (no fallback: the panel fails).
function pbVmFallbackShowId(parentId as string) as integer
    if not hmIsIntText(parentId) then return 0
    id = int(val(parentId))
    if id <= 0 then return 0
    return id
end function

' the notes a detail payload carries with it, when it
' carries any: loadMorePanel's MorePanelData.notes —
' the panel renders marks and comments from them the
' moment its data lands, and the notes fetch only
' overrides them. found=false when the payload has no
' notes list at all (the fetch is then the only source)
function pbVmEmbeddedNotes(data as dynamic) as object
    out = { found: false, notes: [] }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("notes") then return out
    list = data.notes
    if list = invalid or rkType(list) <> "roArray" then return out
    out.found = true
    for each e in list
        n = pbParseNote(e)
        if n <> invalid then out.notes.Push(n)
    end for
    return out
end function

' the Versions rail's note heads: the playing copy is
' the accented one and wears the suffix (two spaces,
' TvPlayerMorePanel's "  (playing)"); every other copy
' rides plain
function pbVmVersionHeads(versions as object, playingFile as string) as object
    out = []
    for each v in versions
        playing = v.fileId = playingFile
        head = v.headline
        if playing then head = head + "  (playing)"
        out.Push({ head: head, playing: playing, accent: playing })
    end for
    return out
end function

' an episode's display title: the parser's empty title
' is Android's null, which the panel spells out
' ("Episode 4" on the card and on the pick)
function pbVmEpTitle(ep as object) as string
    if ep.title <> "" then return ep.title
    return "Episode " + iplIntStr(ep.episodeNumber)
end function

' the episode pick's duration: an absent runtime (the
' parser's -1) is Android's null, which plays as 0 —
' never a negative duration
function pbVmRuntimeMs(runtimeMinutes as integer) as longinteger
    if runtimeMinutes <= 0 then return 0&
    return pbLongOf(runtimeMinutes) * 60000&
end function

' the chapters the PANEL rails: Android's
' rememberChapters drops any one-chapter list
' (takeIf { it.size > 1 }); the chapters sheet keeps
' its own rule — this filter is the panel's only
function pbVmChaptersRail(chapters as object) as object
    if chapters.Count() > 1 then return chapters
    return []
end function

' the add-a-mark body: an empty, unshared note at the
' position (the overlay's addMark call)
function pbMarkBody(atMs as longinteger) as string
    out = "{"
    out = out + chr(34) + "body" + chr(34) + ":" + chr(34) + chr(34)
    out = out + "," + chr(34) + "at" + chr(34) + ":" + pbSecondsText(atMs)
    out = out + "," + chr(34) + "shared" + chr(34) + ":false"
    return out + "}"
end function

' which file the panel's Versions rail marks "(playing)":
' the playing part when the item names one, else the copy
' catalogued as this item (TvPlayerMorePanel's playingFile)
function pbVmPlayingFile(versions as object, itemId as string, part as string) as string
    if part <> "" then return part
    for each v in versions
        if v.itemId = itemId then return v.fileId
    end for
    return ""
end function

' the panel's About meta line: loadMorePanel joins its
' parts with "  ·  " (the panel's own separator)
function pbVmJoinMeta(parts as object) as string
    out = ""
    for each p in parts
        if p <> ""
            if out <> "" then out = out + "  ·  "
            out = out + p
        end if
    end for
    return out
end function

' a movie's meta: year, runtime, content rating
function pbVmMovieMeta(d as object) as string
    parts = []
    if d.year > 0 then parts.Push(iplIntStr(d.year))
    rt = vdFmtDetailRuntime(d.runtimeMinutes)
    if rt <> "" then parts.Push(rt)
    if d.contentRating <> "" then parts.Push(d.contentRating)
    return pbVmJoinMeta(parts)
end function

' an episode's meta: S/E, air day, runtime, the show's
' content rating
function pbVmEpisodeMeta(ep as object, seasonNum as integer, epNum as integer, showRating as string) as string
    parts = []
    parts.Push("S" + iplIntStr(seasonNum) + " E" + iplIntStr(epNum))
    day = vdPrettyDay(ep.airDate)
    if day <> "" then parts.Push(day)
    rt = vdFmtDetailRuntime(ep.runtimeMinutes)
    if rt <> "" then parts.Push(rt)
    if showRating <> "" then parts.Push(showRating)
    return pbVmJoinMeta(parts)
end function

' ------------------------------------------------------------ video More: cast + related
'
' The panel's Cast shelf and Related rails
' (TvPlayerMorePanel.kt: the cast item at :458 and
' MorePanelRelated at :514-545, both fed by the same
' loadMorePanel payloads the rest of the panel reads:
' the detail's cast/crew/studio and the title extras).
' The shaping below is pure; PlayerScreen owns the
' fetches (extras, catalog, collections, people) and
' the paint.

' the Cast shelf's cards: TvDetailCastShelf over
' detail.cast.take(18) (TvPlayerMorePanel.kt:462) —
' photo resolved the way DetailScreen's cast rail
' resolves it, tmdbId carried for the pick (0 = the
' payload named none, and Android's click is then a
' no-op: p.tmdbId?.let)
function pbVmCastCards(cast as dynamic, base as string) as object
    out = []
    if cast = invalid or rkType(cast) <> "roArray" then return out
    for each c in cast
        if out.Count() >= 18 then exit for
        if rkType(c) = "roAssociativeArray"
            photo = ""
            rawPhoto = ""
            if c.DoesExist("photo") and c.photo <> invalid then rawPhoto = c.photo
            if rawPhoto <> "" then photo = hmResolveArtwork(base, rawPhoto)
            out.Push({ kind: "person", name: c.name, character: c.character, photo: photo, tmdbId: c.tmdbId })
        end if
    end for
    return out
end function

' the panel's featured people (TvPlayerMorePanel.kt:518
' + VideoDiscoveryAndIssues.kt:127-141): the lead is
' the FIRST crew member whose job is Director OR
' Creator with a TMDB id — the panel filters the union
' where the detail pages pass a single job each — then
' top-billed cast fills the rest, three people at most.
' Returns [{tmdbId, name, railTitle}] with the rail
' titles Android builds ("More from" the lead, "More
' with" the cast) — the vdFeaturedPeople shape.
function pbVmFeaturedPeople(detail as dynamic) as object
    out = []
    if detail = invalid or rkType(detail) <> "roAssociativeArray" then return out
    seen = {}
    if detail.DoesExist("crew") and detail.crew <> invalid
        for each cm in detail.crew
            if rkType(cm) = "roAssociativeArray" and cm.tmdbId > 0 and (cm.job = "Director" or cm.job = "Creator")
                out.Push({ tmdbId: cm.tmdbId, name: cm.name, railTitle: "More from " + cm.name })
                seen[cm.tmdbId.toStr()] = true
                exit for
            end if
        end for
    end if
    if detail.DoesExist("cast") and detail.cast <> invalid
        for each cm in detail.cast
            if out.Count() >= 3 then exit for
            if rkType(cm) = "roAssociativeArray" and cm.tmdbId > 0 and not seen.DoesExist(cm.tmdbId.toStr())
                out.Push({ tmdbId: cm.tmdbId, name: cm.name, railTitle: "More with " + cm.name })
                seen[cm.tmdbId.toStr()] = true
            end if
        end for
    end if
    return out
end function

' the detail copy the panel feeds vdDiscoveryRails.
' That builder picks its lead by ONE job word (the
' detail pages' rule: Directors for a movie, Creators
' for a show); the panel's lead is the union pick
' above. Rewriting the copy's crew to just that pick,
' wearing the builder's job word, makes the builder's
' featured list come out exactly the panel's — its
' other inputs (cast, studio/network, tmdbId) ride
' unchanged. No pick -> an empty crew (cast-only
' featured, as Android).
function pbVmPanelDetail(detail as dynamic, kind as string) as object
    if detail = invalid or rkType(detail) <> "roAssociativeArray" then return invalid
    out = {}
    for each k in detail
        out[k] = detail[k]
    end for
    jobWord = "Director"
    if kind = "show" then jobWord = "Creator"
    crew = []
    featured = pbVmFeaturedPeople(detail)
    if featured.Count() > 0
        lead = featured[0]
        ' the lead is only a crew pick when a crew
        ' member actually holds the id (a cast member
        ' can never be featured[0] — the cast fill
        ' starts after the crew scan — but check
        ' anyway so the rewrite stays honest)
        crewList = []
        if detail.DoesExist("crew") and detail.crew <> invalid then crewList = detail.crew
        for each cm in crewList
            if rkType(cm) = "roAssociativeArray" and cm.tmdbId = lead.tmdbId and (cm.job = "Director" or cm.job = "Creator")
                crew.Push({ name: cm.name, job: jobWord, tmdbId: cm.tmdbId, photo: cm.photo })
                exit for
            end if
        end for
    end if
    out.crew = crew
    return out
end function

' one owned rail's cards for the panel: the rail items
' out of vdOwnedDiscoveryRails, in the poster-card
' shape the panel paints (all owned by construction —
' the >= 2 owned cut already ran)
function pbVmRailCards(rail as object) as object
    out = []
    if rail = invalid or not rail.DoesExist("items") then return out
    for each it in rail.items
        out.Push({ kind: "disc", destKind: it.kind, libId: it.libraryId, title: it.title, artwork: it.artwork, owned: true, dim: false })
    end for
    return out
end function

' the "More Like This" cards: vdSimilarList's merged
' recommendations + similar (dedupe by TMDB id, take
' 18), shaped for TvDetailExtraTitlesShelf as the
' panel calls it (TvPlayerMorePanel.kt:537-544) —
' an owned title's art is the PANEL item's kind of
' poster (shelf kind = d.kind), an unowned title
' resolves its raw poster and paints dimmed under
' the amber badge
function pbVmSimilarCards(extras as dynamic, panelKind as string, base as string) as object
    out = []
    if extras = invalid then return out
    for each t in vdSimilarList(extras)
        owned = t.libraryId >= 0
        art = ""
        if owned
            if panelKind = "movie"
                art = hmMoviePosterW(base, t.libraryId, 500)
            else
                art = hmShowPosterW(base, t.libraryId, 500)
            end if
        else
            art = hmResolveArtwork(base, t.poster)
        end if
        out.Push({ kind: "extra", tmdbId: t.tmdbId, libId: t.libraryId, owned: owned, dim: not owned, itemKind: t.kind, title: t.title, yearText: t.yearText, artwork: art })
    end for
    return out
end function

' ------------------------------------------------------------ trickplay
'
' Scrub previews (the overlay's trickplay fetch):
' GET /api/analysis/video/{kind}/{id}/trickplay ->
' {success, available, manifest: {tile_width,
' tile_height, cols, rows, interval_s, sprite_count,
' sprite_url_template}}. A moment's tile: index =
' floor(seconds / interval_s); the sprite holding it is
' tile div (cols*rows), the tile's cell inside the
' sprite is (tile mod cols, tile div cols within the
' sprite). Sprite addresses are built, not templated:
' {base}/api/analysis/video/{kind}/{id}/trickplay/{n}.jpg.

function pbTrickplayPath(itemType as string, itemId as string) as string
    return "/api/analysis/video/" + itemType + "/" + itemId + "/trickplay"
end function

function pbTrickplaySpritePath(itemType as string, itemId as string, sprite as integer) as string
    return "/api/analysis/video/" + itemType + "/" + itemId + "/trickplay/" + iplIntStr(sprite) + ".jpg"
end function

function pbParseTrickplay(data as dynamic) as object
    out = { available: false, tileW: 320, tileH: 180, cols: 10, rows: 10, intervalS: 10.0, spriteCount: 0 }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not hmBoolOrDef(data.success, false) then return out
    if not hmBoolOrDef(data.available, false) then return out
    mf = data.manifest
    if mf = invalid or rkType(mf) <> "roAssociativeArray" then return out
    out.tileW = hmIntOrDef(mf.tile_width, 320)
    out.tileH = hmIntOrDef(mf.tile_height, 180)
    out.cols = hmIntOrDef(mf.cols, 10)
    out.rows = hmIntOrDef(mf.rows, 10)
    iv = hmFloatOrInvalid(mf.interval_s)
    if iv <> invalid and iv > 0 then out.intervalS = iv
    out.spriteCount = hmIntOrDef(mf.sprite_count, 0)
    if out.cols <= 0 or out.rows <= 0 then return { available: false, tileW: 320, tileH: 180, cols: 10, rows: 10, intervalS: 10.0, spriteCount: 0 }
    out.available = true
    return out
end function

function pbTrickplayTile(manifest as object, posMs as longinteger) as object
    tile = int((posMs / 1000.0) / manifest.intervalS)
    if tile < 0 then tile = 0
    per = manifest.cols * manifest.rows
    sprite = tile \ per
    within = tile mod per
    return { sprite: sprite, col: within mod manifest.cols, row: within \ manifest.cols }
end function

' ------------------------------------------------------------ scrub + waveform helpers

' The scrub step ladder (VideoPlayerOverlay's
' scrubStepMs): 10 s a press, 30 s from the fifth quick
' repeat, then a minute or a hundredth of the title
' (whichever is bigger) from the fifteenth.
' DIVERGENCE (platform): Roku key events carry no
' repeatCount, so the screen counts presses inside the
' current preview burst instead — the same ladder, fed
' by burst position rather than the OS repeat count.
function pbSeekStepMs(repeats as integer, durMs as longinteger) as longinteger
    if repeats >= 14
        stepMs = durMs \ 100&
        if stepMs < 60000& then stepMs = 60000&
        return stepMs
    end if
    if repeats >= 4 then return 30000&
    return 10000&
end function

' The now playing scrubber's bars, from the song's
' measured loudness (WaveformBars.kt): the server's
' music analysis keeps 200 rms levels per song (0..255).
' Before they're known the bars are even and quiet, so
' nothing pretends to be the song (the bars used to be
' seeded from the track id: the same made-up shape
' whatever played).
function pbWavePlaceholder(count as integer) as object
    bars = []
    for i = 0 to count - 1
        bars.Push(0.3)
    end for
    return bars
end function

' The levels squeezed into count bars: each bar is the
' loudest level in its stretch (a quiet bridge between
' two loud beats still shows the beats), scaled to the
' song's own loudest, on a gentle curve with a floor.
' invalid when there is nothing to draw.
function pbWaveFromLevels(levels as dynamic, count as integer) as dynamic
    if levels = invalid or type(levels) <> "roArray" or count <= 0 then return invalid
    n = levels.Count()
    if n = 0 then return invalid
    top = 0.0
    for each v in levels
        if v > top then top = v
    end for
    if top <= 0 then return invalid
    bars = []
    for i = 0 to count - 1
        a = int((i * n) / count)
        b = int(((i + 1) * n + count - 1) / count)
        if b > n then b = n
        if b < a + 1 then b = a + 1
        peak = 0.0
        for j = a to b - 1
            k = j
            if k > n - 1 then k = n - 1
            if levels[k] > peak then peak = levels[k]
        end for
        f = peak / top
        h = 0.14 + 0.86 * f * f
        if h < 0.14 then h = 0.14
        if h > 1.0 then h = 1.0
        bars.Push(h)
    end for
    return bars
end function

' the song's analysis, with its levels; now=1 analyses a
' song not analysed yet, so asking again a few seconds
' later finds it (newer servers)
function pbWavePath(trackId as string) as string
    return "/api/analysis/track/" + trackId + "?now=1"
end function

' the analysis answer's 200 levels, or invalid
function pbParseWaveLevels(data as dynamic) as dynamic
    if data = invalid or type(data) <> "roAssociativeArray" then return invalid
    a = data.analysis
    if a = invalid or type(a) <> "roAssociativeArray" then return invalid
    w = a.waveform
    if w = invalid or type(w) <> "roArray" or w.Count() = 0 then return invalid
    out = []
    for each v in w
        t = type(v)
        if t = "roInt" or t = "roInteger" or t = "Integer" or t = "roFloat" or t = "Float" or t = "roDouble" or t = "Double" or t = "LongInteger" or t = "roLongInteger"
            out.Push(v)
        end if
    end for
    if out.Count() = 0 then return invalid
    return out
end function

' ------------------------------------------------------------ lyrics

function pbLyricsPath(trackId as string) as string
    return "/api/player/lyrics/track/" + trackId
end function

' the richest text the lyrics answer has: word timings,
' else line timings, else plain (LyricsResponse.best)
function pbLyricsBest(data as dynamic) as string
    if data = invalid or type(data) <> "roAssociativeArray" then return ""
    for each k in ["enhanced", "synced", "plain", "lyrics"]
        v = data[k]
        if v <> invalid and (type(v) = "roString" or type(v) = "String")
            if v.Trim() <> "" then return v
        end if
    end for
    return ""
end function

' LRC to lines, the same rules as Android (LyricsLrc.kt)
' and the web player: a line with several stamps (a
' chorus) is one entry per stamp; [ti:]-style tags aren't
' lyrics; [offset:+ms] shows the lyrics sooner; v1:/v2:
' mark a duet's voices; [bg:...] is backing vocals under
' the line; word stamps <mm:ss.xx> are dropped (lines
' light whole); lines sharing one stamp are one line, the
' rest its sub (a translation); a stamp with no words is
' a pause. No stamps at all: plain lyrics, ms = -1.
' Each line: { ms, text, sub (string), bg, v2 }.
function pbParseLrc(raw as string) as object
    out = []
    if raw = invalid or raw.Trim() = "" then return out
    if left(raw, 1) = chr(65279) then raw = mid(raw, 2)
    rows = raw.Split(chr(10))
    stampRe = CreateObject("roRegex", "\[(\d+):(\d+(?:\.\d+)?)\]", "")
    wordRe = CreateObject("roRegex", "<\d+:\d+(?:\.\d+)?>", "")
    agentRe = CreateObject("roRegex", "^(v[12])\s*:\s*", "i")
    bgRe = CreateObject("roRegex", "\[bg:\s*(.*?)\]\s*$", "i")
    offRe = CreateObject("roRegex", "^\s*\[offset:\s*([+-]?\d+)\s*\]\s*$", "i")
    tagRe = CreateObject("roRegex", "^\[[^\]]*\]\s*", "")
    spaceRe = CreateObject("roRegex", "\s+", "")
    fileOffset = 0
    for each row in rows
        mo = offRe.Match(row)
        if mo.Count() > 1
            fileOffset = val(mo[1], 10)
            exit for
        end if
    end for
    plainRows = []
    for each row0 in rows
        row = row0
        if right(row, 1) = chr(13) then row = left(row, len(row) - 1)
        if not offRe.IsMatch(row)
            plainRows.Push(row)
            pbLrcRow(row, out, stampRe, wordRe, agentRe, bgRe, spaceRe)
        end if
    end for
    if out.Count() = 0
        lines = []
        for each row in plainRows
            cleaned = tagRe.Replace(row.Trim(), "").Trim()
            if cleaned <> "" then lines.Push({ ms: -1, text: cleaned, sub: "", bg: "", v2: false })
        end for
        return lines
    end if
    if fileOffset <> 0
        for each l in out
            l.ms = l.ms - fileOffset
            if l.ms < 0 then l.ms = 0
        end for
    end if
    out = pbSortLinesStable(out)
    grouped = []
    for each l in out
        if not pbLrcJoin(grouped, l) then grouped.Push(l)
    end for
    kept = []
    for each l in grouped
        if l.text <> "" or l.bg <> "" then kept.Push(l)
    end for
    return kept
end function

' one LRC row's entries (one per stamp) onto out
sub pbLrcRow(row as string, out as object, stampRe as object, wordRe as object, agentRe as object, bgRe as object, spaceRe as object)
    hits = stampRe.MatchAll(row)
    if hits.Count() = 0 then return
    stamps = []
    for each mm in hits
        stamps.Push(int(val(mm[1], 10)) * 60000 + int(val(mm[2]) * 1000 + 0.5))
    end for
    body = stampRe.ReplaceAll(row, "").Trim()
    v2 = false
    ma = agentRe.Match(body)
    if ma.Count() > 1
        v2 = (lcase(ma[1]) = "v2")
        body = agentRe.Replace(body, "").Trim()
    end if
    bg = ""
    mb = bgRe.Match(body)
    if mb.Count() > 1
        bg = spaceRe.ReplaceAll(wordRe.ReplaceAll(mb[1], ""), " ").Trim()
        body = bgRe.Replace(body, "").Trim()
    end if
    text = spaceRe.ReplaceAll(wordRe.ReplaceAll(body, ""), " ").Trim()
    for each t in stamps
        out.Push({ ms: t, text: text, sub: "", bg: bg, v2: v2 })
    end for
end sub

' a line on the same stamp as the last one kept (within
' 5 ms: LRC writes hundredths) joins it: the first is the
' line, the rest its sub; backing vocals alone go under
' it. true when l was folded in (not a line of its own)
function pbLrcJoin(grouped as object, l as object) as boolean
    if grouped.Count() = 0 then return false
    last = grouped[grouped.Count() - 1]
    d = l.ms - last.ms
    if d < 0 then d = -d
    if d >= 5 then return false
    if l.text = ""
        if last.bg = "" then last.bg = l.bg
        return true
    end if
    if last.text = ""
        if l.bg = "" then l.bg = last.bg
        grouped[grouped.Count() - 1] = l
    else if l.text <> last.text
        if last.sub = "" then last.sub = l.text else last.sub = last.sub + " / " + l.text
    end if
    return true
end function

' a stable merge sort by ms (the harness's SortBy is not
' stable; a file's own order must stay for same stamps)
function pbSortLinesStable(a as object) as object
    n = a.Count()
    if n <= 1 then return a
    mid0 = n \ 2
    l = []
    r = []
    for i = 0 to n - 1
        if i < mid0 then l.Push(a[i]) else r.Push(a[i])
    end for
    l = pbSortLinesStable(l)
    r = pbSortLinesStable(r)
    out = []
    i = 0
    j = 0
    while i < l.Count() and j < r.Count()
        if r[j].ms < l[i].ms
            out.Push(r[j])
            j = j + 1
        else
            out.Push(l[i])
            i = i + 1
        end if
    end while
    while i < l.Count()
        out.Push(l[i])
        i = i + 1
    end while
    while j < r.Count()
        out.Push(r[j])
        j = j + 1
    end while
    return out
end function

' the line sung at posMs: the last line started by then
' (-1 before the first, and always for plain lyrics)
function pbLyricIndex(lines as object, posMs as dynamic) as integer
    found = -1
    for i = 0 to lines.Count() - 1
        if lines[i].ms < 0 then return -1
        if lines[i].ms <= posMs then found = i else exit for
    end for
    return found
end function

' the five-line window shown on the face, centred on
' the focus line (the sung line, or the one picked)
function pbLyricWindow(total as integer, focusIdx as integer, size as integer) as integer
    if total <= size then return 0
    start = focusIdx - size \ 2
    if start < 0 then start = 0
    if start > total - size then start = total - size
    return start
end function

' The timeline's remaining-time label: "-M:SS".
function pbRemainingText(ms as longinteger) as string
    if ms < 0& then ms = 0&
    return "-" + vdClock(ms)
end function

' ------------------------------------------------------------ the music More rows' data
'
' The rows tvMusicMoreActions adds over the port's first
' More list (TvMusicNowPlaying.kt:401): Add to a playlist,
' Start a radio from this song, Sonic adventure, the
' visualizer pair, Song info, Report a problem. The pure
' halves live here; PlayerScreen drives them.

' the album a song is on, "" for none: it carries the id, and a song from
' a radio only has it in its cover's address
function pbSongAlbum(item as dynamic) as string
    if item = invalid or item.itemType <> "track" or item.missing = true then return ""
    if item.parentId <> invalid and hmIsIntText(item.parentId) then return item.parentId
    if item.artwork = invalid then return ""
    mark = "/artwork/album/"
    at = instr(1, item.artwork, mark)
    if at = 0 then return ""
    id = mid(item.artwork, at + len(mark)).Split("?")[0].Split("/")[0]
    if hmIsIntText(id) then return id
    return ""
end function

' ItemInfoTypes.serverType: the app's type names to the
' info route's; "" when the kind has no info sheet (a
' whole show, season, album or artist).
function pbInfoServerType(appType as string) as string
    t = lcase(hmTrim(appType))
    if t = "movie" then return "movie"
    if t = "episode" or t = "tv_episode" then return "episode"
    if t = "track" or t = "song" then return "track"
    if t = "audiobook" or t = "book" then return "audiobook"
    if t = "podcast_episode" or t = "podcast" then return "podcast_episode"
    if t = "home" or t = "home_video" then return "home"
    if t = "youtube" or t = "youtube_video" then return "youtube"
    return ""
end function

' ItemInfoSheet's watched pill gate: the kinds that can
' be marked (a track is not one of them).
function pbInfoCanWatch(itemType as string) as boolean
    return itemType = "movie" or itemType = "show" or itemType = "season" or itemType = "episode" or itemType = "youtube" or itemType = "podcast_episode" or itemType = "audiobook"
end function

' ------------------------------------------------------------ the visualizer
'
' DIVERGENCE (marked): Android's visualizer draws 17
' themes from the live spectrum. Roku's Video node gives
' nothing of the sound it plays, and the path, particle and
' gradient painters have no SceneGraph form. What ports is
' the rectangle-native painters (Barscope, Tunnel, Dot
' Plane) and the song itself: the server measured how loud
' it is in 200 stretches (the seek bar's levels), so the
' picture follows the level at the spot that plays. A song
' nobody measured moves like Android's idle picture
' (AudioSpectrumBus.idleSynth).

' The portable themes, in DesktopVisualizerTheme's
' order; the Visual style row cycles these.
function pbVizThemes() as object
    return [
        { id: "barscope", label: "Barscope" },
        { id: "tunnel", label: "Tunnel" },
        { id: "dotplane", label: "Dot Plane" }
    ]
end function

' what now playing shows, in the settings and in the player's menu:
' the cover or one of the themes
function pbMusicVisuals() as object
    out = [{ id: "cover", label: "Cover" }]
    out.Append(pbVizThemes())
    return out
end function

function pbMusicVisualIdx(id as string) as integer
    all = pbMusicVisuals()
    for i = 0 to all.Count() - 1
        if all[i].id = id then return i
    end for
    return 0
end function

' the menu row goes round
function pbMusicVisualNext(id as string) as string
    all = pbMusicVisuals()
    return all[(pbMusicVisualIdx(id) + 1) mod all.Count()].id
end function

' A fresh visualizer state: 64 smoothed bands at rest,
' 56 peak caps, no beat.
function pbVizState() as object
    bands = []
    for i = 0 to 63
        bands.Push(0.0)
    end for
    peaks = []
    for i = 0 to 55
        peaks.Push(0.0)
    end for
    return { bands: bands, peaks: peaks, beat: 0.0, timeSec: 0.0, phase: 0.0, level: -1.0, energy: 0.0 }
end function

' a song's levels as the picture reads them: 0 to 1 of its own
' loudest, on the seek bar's curve, which keeps loud and quiet far
' apart. invalid when there are none
function pbVizLevels(levels as dynamic) as dynamic
    if levels = invalid then return invalid
    top = 0.0
    for each v in levels
        if v > top then top = v
    end for
    if top <= 0 then return invalid
    out = []
    for each v in levels
        f = v / top
        out.Push(f * f)
    end for
    return out
end function

' One frame. level is how loud the song is at its spot, 0 to 1: every
' band aims at its share of it, up nearly at once and down with a tail,
' and a sudden loud spot is a beat. below 0 nobody measured the song:
' idleSynth's own motion. The peaks fall at 0.55 / s
' (DesktopVizRuntime's cap update). Paused, it all stands still. dt
' clamps the way sampleFrame clamps it. Mutates and returns state, with
' the frame's metrics riding along.
function pbVizFrame(state as object, dtSec as float, playing as boolean, level as float) as object
    if not playing then return state
    dt = dtSec
    if dt < 0.001 then dt = 0.001
    if dt > 0.1 then dt = 0.1
    state.timeSec = state.timeSec + dt
    t = state.timeSec
    hit = 0.0
    if level < 0.0
        energy = 0.22
        ease = dt * 6.0
        for i = 0 to 63
            v = 0.5 + 0.5 * sin(t * 0.6 + i * 0.55) * sin(t * 0.23 + i * 0.21)
            target = 0.15 + v * 0.22
            state.bands[i] = state.bands[i] + (target - state.bands[i]) * ease
        end for
    else
        energy = level
        up = dt * 9.0
        down = dt * 5.0
        for i = 0 to 63
            v = 0.5 + 0.5 * sin(t * 2.6 + i * 0.95) * sin(t * 1.7 + i * 0.41)
            target = level * (1.0 - i * 0.006) * (0.4 + v * 0.6)
            was = state.bands[i]
            if target > was then state.bands[i] = was + (target - was) * up else state.bands[i] = was + (target - was) * down
        end for
        if state.level >= 0.0 then hit = (level - state.level) * 10.0
        if hit > 1.0 then hit = 1.0
    end if
    state.level = level
    ' the rings' way out of the middle: louder is faster, from where they are
    state.phase = state.phase + dt * (0.28 + energy * 0.22)
    beat = state.beat - dt * 2.4
    if beat < 0.0 then beat = 0.0
    if hit > beat then beat = hit
    state.beat = beat
    for i = 0 to 55
        b = (i * 64) \ 56
        pk = state.bands[b]
        fallen = state.peaks[i] - 0.55 * dt
        if fallen > pk then pk = fallen
        state.peaks[i] = pk
    end for
    state.energy = energy
    state.bass = state.bands[2]
    state.mid = state.bands[24]
    state.treble = state.bands[50]
    return state
end function

' ------------------------------------------------------------ channel surfing

' The live lineup the deck's CH - / CH + step through
' (Android's onSurfChannel), in the server's order: id,
' name, and the guide's number (guide_number up to the
' first ".", else its place + 1, as the guide numbers it).
function pbLiveSurfList(data as dynamic) as object
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    chans = data.channels
    if chans = invalid or rkType(chans) <> "roArray" then return out
    for each raw in chans
        if raw <> invalid and rkType(raw) = "roAssociativeArray"
            id = pbStrOf(raw.id)
            name = pbStrOf(raw.name)
            if id <> "" and name <> ""
                num = out.Count() + 1
                gn = pbStrOf(raw.guide_number)
                if gn <> ""
                    dot = instr(1, gn, ".")
                    head = gn
                    if dot > 0 then head = left(gn, dot - 1)
                    n = hmIntOrInvalid(head)
                    if n <> invalid then num = n
                end if
                out.Push({ id: id, name: name, number: num })
            end if
        end if
    end for
    return out
end function

' the channel delta steps from the one playing, wrapping
' at the ends; -1 when there is nowhere to go
function pbSurfIndex(list as object, currentId as string, delta as integer) as integer
    n = list.Count()
    if n < 2 then return -1
    at = -1
    for i = 0 to n - 1
        if list[i].id = currentId
            at = i
            exit for
        end if
    end for
    if at < 0
        if delta > 0 then return 0
        return n - 1
    end if
    return ((at + delta) mod n + n) mod n
end function

' the playable a surf tunes into: the guide's live hand-off
' (utGuideLivePlayable) for a channel the player picked
function pbSurfPlayable(ch as object, playlistUrl as string, artwork as string) as object
    return pbNormalizePlayable({
        itemType: "live_tv", itemId: ch.id, title: ch.name,
        subtitle: "LIVE · CH " + iplIntStr(ch.number) + " " + ch.name,
        artwork: artwork, streamUrl: playlistUrl, isLiveGuide: true,
        channelId: "livetv:" + ch.id, channelName: ch.name, channelNumber: ch.number
    })
end function

' ------------------------------------------------------------ rate at the end

' "how was it?" at the credits or the end (EndRating.kt,
' the web player's rate-at-end.tsx): movies and episodes,
' never live, at the credits by their marker (not over the
' scene after them) or once it has played to the end
function pbRateMoment(itemType as string, live as boolean, markers as object, posMs as longinteger, ended as boolean) as boolean
    if itemType <> "movie" and itemType <> "episode" then return false
    if live then return false
    if ended then return true
    credits = invalid
    for each mk in markers
        if mk.kind = "credits"
            credits = mk
            exit for
        end if
    end for
    if credits = invalid then return false
    if posMs < credits.startMs - 500& then return false
    if credits.postStartMs >= 0& and posMs >= credits.postStartMs - 500& then return false
    return true
end function

' the social switch and "ask me to rate what I finish"
' (GET /api/player/social): both default on, as Settings
' reads them
function pbRateSocial(data as dynamic) as object
    out = { enabled: false, ratePrompt: true }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    out.enabled = hmBoolOrDef(data.enabled, false)
    p = data.prefs
    if p <> invalid and rkType(p) = "roAssociativeArray" then out.ratePrompt = hmBoolOrDef(p.rate_prompt, true)
    return out
end function

' your rating and what the server lets this profile do
' (GET /api/player/ratings/<kind>/<id>): stars snap to
' halves (StarMath.snap), 0 when none
function pbParseTitleRating(data as dynamic) as object
    out = { present: false, stars: 0.0, canRate: false }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    out.present = true
    r = hmFloatOrInvalid(data.rating)
    if r <> invalid and r > 0 then out.stars = pbStarSnap(r)
    can = data.can
    if can <> invalid and rkType(can) = "roAssociativeArray" then out.canRate = hmBoolOrDef(can.rate, false)
    return out
end function

function pbStarSnap(v as float) as float
    if v <= 0 then return 0.0
    h = int(v * 2 + 0.5)
    if h < 1 then h = 1
    if h > 10 then h = 10
    return h / 2.0
end function

' what the strip shows: "none", "ask" (How was it? and
' empty stars) or "gave" (You gave it N). nothing for the
' guest (social off), "don't ask me", a watch party, a
' profile that can't rate, or when the server didn't ask
function pbRateShow(social as object, inParty as boolean, rating as object, serverAsks as dynamic) as string
    if not social.enabled or not social.ratePrompt or inParty then return "none"
    if rating = invalid or not rating.present or not rating.canRate then return "none"
    if rating.stars > 0 then return "gave"
    if serverAsks = true then return "ask"
    return "none"
end function

' the strip asks the server only when there's no rating yet
function pbRateAskServer(social as object, inParty as boolean, rating as object) as boolean
    if not social.enabled or not social.ratePrompt or inParty then return false
    if rating = invalid or not rating.present or not rating.canRate then return false
    return rating.stars <= 0
end function

' a remote press on the stars (StarMath.key): Right adds a
' half (to 5), Left takes one off and clears below a half;
' Left on empty stars isn't the stars' to take (-1)
function pbStarKey(current as float, right as boolean) as float
    if right
        v = current + 0.5
        if v > 5 then v = 5.0
        return v
    end if
    if current <= 0 then return -1.0
    if current <= 0.5 then return 0.0
    return current - 0.5
end function

' 4.5 -> "4.5", 4 -> "4"
function pbStarText(v as float) as string
    if v <= 0 then return ""
    if int(v) = v then return iplIntStr(int(v))
    return iplIntStr(int(v)) + ".5"
end function

function pbRatingPath(itemType as string, itemId as string) as string
    return "/api/player/ratings/" + itemType + "/" + itemId
end function

' the save (PUT the rating path) and the prompt (POST
' /api/player/ratings/prompt, at_end) carry what the app
' knows of the title, for lists and Home
function pbRateMetaJson(item as object) as string
    q = chr(34)
    parts = []
    if item.title <> "" then parts.Push(q + "title" + q + ":" + vxEscapeJsonString(item.title))
    if item.subtitle <> "" then parts.Push(q + "subtitle" + q + ":" + vxEscapeJsonString(item.subtitle))
    if item.artwork <> "" then parts.Push(q + "artwork" + q + ":" + vxEscapeJsonString(item.artwork))
    if item.parentId <> "" then parts.Push(q + "parent_id" + q + ":" + vxEscapeJsonString(item.parentId))
    return "{" + vxJoin(parts, ",") + "}"
end function

function pbRatingBody(stars as float, item as object) as string
    q = chr(34)
    return "{" + q + "rating" + q + ":" + pbStarJson(stars) + "," + q + "meta" + q + ":" + pbRateMetaJson(item) + "}"
end function

function pbRatePromptBody(item as object) as string
    q = chr(34)
    out = "{" + q + "item_type" + q + ":" + vxEscapeJsonString(item.itemType)
    out = out + "," + q + "item_id" + q + ":" + vxEscapeJsonString(item.itemId)
    out = out + "," + q + "meta" + q + ":" + pbRateMetaJson(item)
    return out + "," + q + "at_end" + q + ":true}"
end function

function pbStarJson(v as float) as string
    if int(v) = v then return iplIntStr(int(v))
    return iplIntStr(int(v)) + ".5"
end function

' the prompt's answer: ask only with a title the server names
function pbRatePromptAsks(data as dynamic) as boolean
    if data = invalid or rkType(data) <> "roAssociativeArray" then return false
    if not hmBoolOrDef(data.ask, false) then return false
    return hmPrimStr(data.item_type) <> "" and hmPrimStr(data.item_id) <> ""
end function

' A part of the whole as a fraction. Positions and
' durations are LongIntegers, and a LongInteger divided
' by a LongInteger comes out 0 (the timeline's dot sat at
' the start of every item, Dec 20 2026): both go through
' Cdbl first.
function pbFrac(part as dynamic, whole as dynamic) as float
    if part = invalid or whole = invalid then return 0.0
    w = Cdbl(whole)
    if w <= 0 then return 0.0
    return Cdbl(part) / w
end function

' Why there's nothing to play: a server that never
' answered isn't one that sent no address. The outcome is
' the playable ask's, or invalid before the first one.
function pbNoAddressText(outcome as dynamic) as string
    if rkType(outcome) = "roString" or rkType(outcome) = "String"
        if outcome = "unreachable" then return "SoulSync took too long to answer. Try again in a moment."
    end if
    return "Couldn't play that. The server didn't send a playable address."
end function

' A converter address with a picked quality: its ?q=
' replaced ("" keeps the one it came with). The audio and
' burn picks ride through pbTranscodeTrackUrl as ever.
function pbQualityUrl(url as string, quality as string) as string
    if url = "" or quality = "" then return url
    return pbWithUrlArg(pbStripUrlArg(url, "q"), "q", quality)
end function

' ------------------------------------------------------------ song plays

' when a song counts, by time really heard (a skip ahead isn't a play). the
' app keeps the same marks in SongPlays.kt, the web player in its engine
function pbListenNew(seq as integer) as object
    return { seq: seq, heardMs: 0&, logged: false, counted: false, playId: 0 }
end function

' stepMs more of the song was heard: "log" once at ten seconds, "count" once
' at half its length or four minutes (when the server kept the play), else ""
function pbListenHear(li as object, stepMs as longinteger, durationMs as longinteger) as string
    if stepMs < 0& then stepMs = 0&
    if stepMs > 5000& then stepMs = 5000&
    li.heardMs = li.heardMs + stepMs
    if not li.logged and li.heardMs >= 10000&
        li.logged = true
        return "log"
    end if
    at = 240000&
    if durationMs > 0& and durationMs / 2 < 240000 then at = int(durationMs / 2) * 1&
    if li.logged and not li.counted and li.playId > 0 and li.heardMs >= at
        li.counted = true
        return "count"
    end if
    return ""
end function

' POST /api/library/log-play. a playlist set to "don't count plays" is the
' server's to honour, once it knows which one this is from
function pbLogPlayBody(item as object, durationMs as longinteger) as string
    q = chr(34)
    artist = item.subtitle
    cut = instr(1, artist, " · ")
    if cut > 0 then artist = left(artist, cut - 1)
    ' one that isn't in the library goes by its name
    trackId = item.itemId
    if item.missing = true then trackId = ""
    track = q + "id" + q + ":" + vxEscapeJsonString(trackId)
    track = track + "," + q + "title" + q + ":" + vxEscapeJsonString(item.title)
    track = track + "," + q + "artist" + q + ":" + vxEscapeJsonString(artist)
    if hmIsIntText(item.itemId) then track = track + "," + q + "lib2_track_id" + q + ":" + item.itemId
    if durationMs < 0& then durationMs = 0&
    out = "{" + q + "track" + q + ":{" + track + "}," + q + "duration_ms" + q + ":" + durationMs.toStr()
    if item.playlistId <> "" and hmIsIntText(item.playlistId)
        out = out + "," + q + "context" + q + ":{" + q + "type" + q + ":" + q + "playlist" + q + "," + q + "id" + q + ":" + item.playlistId + "}"
    else if hmPrimStr(item.mixKey) <> ""
        ' and a mix somebody doesn't want their taste judged by
        out = out + "," + q + "context" + q + ":{" + q + "type" + q + ":" + q + "mix" + q + "," + q + "id" + q + ":" + vxEscapeJsonString(item.mixKey) + "}"
    end if
    return out + "}"
end function
