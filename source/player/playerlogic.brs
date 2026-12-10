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
    t = type(v)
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
    if raw = invalid or type(raw) <> "roAssociativeArray" then return out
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
    if req <> invalid and type(req) = "roAssociativeArray"
        if req.DoesExist("startIntent") then first.startIntent = pbIntentOf(req.startIntent)
        rest = req.queue
        if rest <> invalid and type(rest) = "roArray"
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
    if data = invalid or type(data) <> "roAssociativeArray" then return 0&
    row = data.progress
    if row = invalid or type(row) <> "roAssociativeArray" then return 0&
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

' fetchPlayable's path: q=original, the part when the item
' carries one, no delay (AudioDelay 0 writes no param).
function pbPlayablePath(item as object) as string
    p = "/api/player/playable/" + item.itemType + "/" + item.itemId + "?q=original"
    if item.part <> "" then p = p + "&part=" + hmUrlEncode(item.part)
    return p
end function

' fetchPlayable's parse (PlayerApiClient.kt:71-97) plus the
' stream_url the server contract adds: url absolutized there
' against the base when it starts with "/"; duration seconds
' -> ms; a "transcode" object means the file needs converting.
' streamUrl stays RAW here; pbResolveStreamUrl absolutizes.
function pbParsePlayable(data as dynamic) as object
    out = { has: false, url: "", streamUrl: "", needsTranscode: false, durationMs: 0&, fileId: "" }
    if data = invalid or type(data) <> "roAssociativeArray" then return out
    out.has = true
    out.url = hmPrimStr(data.url)
    out.streamUrl = hmPrimStr(data.stream_url)
    if data.DoesExist("transcode") and data.transcode <> invalid and type(data.transcode) = "roAssociativeArray" then out.needsTranscode = true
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
    if data = invalid or type(data) <> "roAssociativeArray" then return out
    items = data.items
    if items = invalid or type(items) <> "roArray" then return out
    for each entry in items
        if type(entry) = "roAssociativeArray"
            p = pbNormalizePlayable(entry)
            if p.title = "" then p.title = "Untitled"
            durS = hmFloatOrInvalid(entry.duration_s)
            if durS <> invalid then p.durationMs = pbLongOf(durS * 1000.0)
            p.isVideo = true
            p.resumeMs = 0&
            out.Push(p)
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
    if history <> invalid and type(history) = "roArray"
        for each h in history
            out.Push(h)
        end for
    end if
    if played = invalid or type(played) <> "roAssociativeArray" then return out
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
    if history <> invalid and type(history) = "roArray" and history.Count() > 0 then return true
    return item.itemType = "episode"
end function

' VideoPrevious.episodeBefore: the owned episode just before
' (season, episode); specials (season 0) only count when one
' is playing. owned is [{id (Integer), season, episode}].
' Returns the ref AA or invalid.
function pbEpisodeBefore(owned as object, season as integer, episode as integer) as dynamic
    best = invalid
    if owned = invalid or type(owned) <> "roArray" then return invalid
    for each ref in owned
        if type(ref) = "roAssociativeArray"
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
    if detail = invalid or type(detail) <> "roAssociativeArray" then return out
    seasons = detail.seasons
    if seasons = invalid or type(seasons) <> "roArray" then return out
    for each s in seasons
        if type(s) = "roAssociativeArray"
            eps = s.episodes
            if eps <> invalid and type(eps) = "roArray"
                for each ep in eps
                    if type(ep) = "roAssociativeArray" and hmBoolOrDef(ep.owned, false)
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
