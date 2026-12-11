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
function pbIsVideoType(itemType as string) as boolean
    return itemType = "movie" or itemType = "episode" or itemType = "youtube" or itemType = "home" or itemType = "live_tv" or itemType = "trailer"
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
        isVideo: false
    }
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return out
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
    return p
end function

' fetchPlayable's parse (PlayerApiClient.kt:71-97) plus the
' stream_url the server contract adds: url absolutized there
' against the base when it starts with "/"; duration seconds
' -> ms; a "transcode" object means the file needs converting.
' streamUrl stays RAW here; pbResolveStreamUrl absolutizes.
function pbParsePlayable(data as dynamic) as object
    out = { has: false, mode: "", url: "", streamUrl: "", streamFallbackUrl: "", streamTranscodeUrl: "", tokenHls: false, mime: "", needsTranscode: false, durationMs: 0&, fileId: "", needsChoice: invalid }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    out.has = true
    out.mode = hmPrimStr(data.mode)
    out.url = hmPrimStr(data.url)
    out.streamUrl = hmPrimStr(data.stream_url)
    out.streamFallbackUrl = hmPrimStr(data.stream_fallback_url)
    out.streamTranscodeUrl = hmPrimStr(data.stream_transcode_url)
    ' the server's converter also answers as VOD HLS (/index.m3u8)
    if rkType(data.token_transcode_hls) = "Boolean" then out.tokenHls = data.token_transcode_hls
    out.mime = hmPrimStr(data.mime)
    if data.DoesExist("transcode") and data.transcode <> invalid and rkType(data.transcode) = "roAssociativeArray" then out.needsTranscode = true
    if data.DoesExist("needs_choice") and data.needs_choice <> invalid and rkType(data.needs_choice) = "roAssociativeArray" then out.needsChoice = data.needs_choice
    durS = hmFloatOrInvalid(data.duration)
    if durS <> invalid then out.durationMs = pbLongOf(durS * 1000.0)
    out.fileId = hmPrimStr(data.file_id)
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
'     canVp9, canHevcMain10 }
' maxH is the screen's height in real pixels: the video
' mode's height first (what is actually on the glass),
' then the display size, then the display class. decH is
' the tallest the device decodes. The display class is a
' PANEL property, not a decoder property, so it may raise
' decH only as far as the decode probes support: every
' probe is asked at level 5.1, whose frame ceiling is
' 2160 (h264 and hevc level 5.1 both top out at
' 4096x2160), so a probe that answers positively supports
' 2160 and no more. When at least one probe answered, the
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
        if raised > 2160 then raised = 2160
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
' own fallback), subtitle rows {burn, label, detail}
' with burn -1 for the unburnable. has=false when the
' answer carries neither list — the caller then keeps
' the node's own lists and says so on the sheet.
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
                out.audio.Push({ index: idx, label: pbServerAudioLabel(norm), detail: pbServerAudioDetail(norm) })
            end if
            apos = apos + 1
        end for
    end if
    subs = data.subtitles
    if subs <> invalid and rkType(subs) = "roArray"
        for each t in subs
            if t <> invalid and rkType(t) = "roAssociativeArray"
                out.subs.Push({ burn: pbServerSubBurn(t), label: pbServerSubLabel(t), detail: pbServerSubDetail(t) })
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
    if item.itemType = "trailer" or item.isLiveGuide then return false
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
    if item.itemType = "trailer" then return out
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

' saveOrQueue's gate: trailers never; the start-over hold
' blocks a save below its mark unless the save finishes or
' marks watched (finished || markWatched in the call).
function pbSaveAllowed(holds as object, item as object, positionMs as longinteger, finishedOrWatched as boolean) as boolean
    if item.itemType = "trailer" then return false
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
    if lcase(left(raw, 7)) = "file://" or lcase(left(raw, 10)) = "content://" then return ""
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
