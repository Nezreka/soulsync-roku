' herologic.brs: the tv home's hero preview (Dec 16), the roku half
' of the android app's HeroPreview.kt (net.ssync.player). pure: the
' harness runs it (tests/test_hero.brs).
'
' once focus rests on a movie, show, episode or youtube video for a
' second and a half, a muted clip plays in the spotlight's art. which clip is the
' server's call (GET /api/player/preview/<kind>/<id>, SoulSync
' core/player/hero_preview.py), so roku and the android tv app show
' the same: the 30 s before the resume point (Play carries on from
' the moment on screen), the end of the episode before labelled
' "Previously" (Play starts the next one from the top), the trailer,
' or nothing (the art stays). a downloaded youtube video has no
' trailer: part way in it resumes like a film, otherwise it plays its
' own first 30 s ("start"; Play from the top). one that isn't
' downloaded is "none".
'
' a clip of the library plays as the file is: when playable would
' convert it the preview is skipped (the art stays). the one
' exception (Dec 16): a card in home's Continue Watching row (a 4K
' AV1 youtube download the roku can't decode) gets just its clip
' converted, at 720p, through the converter's HLS (?preview=1 and
' ?end=: the server stops at the clip's end, refuses while a game
' streams or the converter is full, and keeps it out of Server
' Activity). every other row keeps the art. the trailer plays
' through its signed address: the video node can't send the
' device's headers.

function heroRestMs() as integer
    return 1500
end function

function heroFadeMs() as integer
    return 320
end function

' the movie, show, episode or youtube video a home card previews:
' { kind, id } (id a string) or invalid (music, live, home videos). a
' continue watching episode previews the episode, not its show.
function heroTarget(card as dynamic) as dynamic
    if card = invalid or rkType(card) <> "roAssociativeArray" then return invalid
    ep = 0
    if card.DoesExist("previewEpisodeId") then ep = hmIntOrDef(card.previewEpisodeId, 0)
    if ep > 0 then return { kind: "episode", id: ep.ToStr() }
    yt = ""
    if card.DoesExist("previewYoutubeId") then yt = heroText(card.previewYoutubeId)
    if yt <> "" then return { kind: "youtube", id: yt }
    k = hmPrimStr(card.detailKind)
    id = hmIntOrDef(card.detailId, 0)
    if id > 0 and (k = "movie" or k = "show") then return { kind: k, id: id.ToStr() }
    return invalid
end function

function heroKey(t as dynamic) as string
    if t = invalid then return ""
    return t.kind + ":" + t.id
end function

function heroPreviewPath(t as object) as string
    return "/api/player/preview/" + t.kind + "/" + t.id
end function

' the modes that play a clip of a file (asked with playable first:
' direct play only)
function heroIsClip(mode as string) as boolean
    return mode = "resume" or mode = "previously" or mode = "start"
end function

' the clip's own file, asked as it is (q=original): the answer says
' whether it plays here unconverted. capsQuery is the player's device
' declaration (pbCapsQuery); without it the server keeps the
' browser's rules, which only ever converts more, never less
function heroPlayablePath(clip as object, capsQuery as string) as string
    return "/api/player/playable/" + clip.itemType + "/" + clip.itemId + "?q=original" + capsQuery
end function

' the home row whose clips may be converted, and at what quality
function heroConvertRow() as string
    return "continue"
end function

function heroConvertQuality() as string
    return "720p"
end function

' may this card's clip be converted when its file doesn't play as
' it is: only a clip, only from Continue Watching (rowId: the
' focused shelf's id)
function heroMayConvert(plan as object, rowId as string) as boolean
    return heroIsClip(plan.mode) and rowId = heroConvertRow()
end function

' the second ask for a Continue Watching clip that converts: the
' same file at 720p, so the answer's stream_url is the 720p
' converter
function heroConvertPlayablePath(clip as object, capsQuery as string) as string
    return "/api/player/playable/" + clip.itemType + "/" + clip.itemId + "?q=" + heroConvertQuality() + capsQuery
end function

function heroSecs(ms as longinteger) as string
    whole = ms \ 1000
    frac = ms - whole * 1000
    f = frac.ToStr()
    while len(f) < 3
        f = "0" + f
    end while
    return whole.ToStr() + "." + f
end function

' the converted clip: the 720p answer's signed converter address as
' its VOD HLS (/index.m3u8, the node seeks it to the clip's start),
' asked as a preview that ends with the clip. { url, startMs,
' endMs, isTrailer, converted, format } or invalid (the art stays):
' no converter address, or a server whose converter doesn't answer
' as HLS (the node can't play its fragmented mp4).
function heroConvertedSource(plan as object, base as string, playable as dynamic) as dynamic
    if not heroIsClip(plan.mode) then return invalid
    c = plan.clip
    if c = invalid or c.endMs <= c.startMs then return invalid
    if playable = invalid or rkType(playable) <> "roAssociativeArray" then return invalid
    if not (playable.DoesExist("token_transcode_hls") and rkType(playable.token_transcode_hls) = "Boolean" and playable.token_transcode_hls) then return invalid
    su = heroText(playable.stream_url)
    if instr(1, su, "/api/player/token-transcode/") <= 0 then return invalid
    if left(su, 1) = "/" then su = base + su
    q = instr(1, su, "?")
    path = su
    query = ""
    if q > 0
        path = left(su, q - 1)
        ' what the clip says about these is the clip's to say
        for each kv in mid(su, q + 1).Split("&")
            k = kv
            eq = instr(1, kv, "=")
            if eq > 0 then k = left(kv, eq - 1)
            if kv <> "" and k <> "t" and k <> "end" and k <> "q" and k <> "preview"
                if query = "" then query = "?" + kv else query = query + "&" + kv
            end if
        end for
    end if
    if right(path, 6) = "/start" then path = left(path, len(path) - 6)
    if query = "" then query = "?" else query = query + "&"
    query = query + "q=" + heroConvertQuality() + "&end=" + heroSecs(c.endMs) + "&preview=1"
    return { url: path + "/index.m3u8" + query, startMs: c.startMs, endMs: c.endMs, isTrailer: false, converted: true, format: "hls" }
end function

function heroMsOf(v as dynamic) as dynamic
    f = hmFloatOrInvalid(v)
    if f = invalid or f < 0 then return invalid
    whole = Int(f * 1000.0)
    return whole + 0&
end function

' the route's preview {mode, label, clip, trailer, play}, seconds to
' ms. junk, or a mode without what it plays, is mode "none".
function heroParsePlan(data as dynamic) as object
    out = { mode: "none", label: "", clip: invalid, trailer: invalid, play: invalid }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    p = data
    if data.DoesExist("preview") and rkType(data.preview) = "roAssociativeArray" then p = data.preview
    out.label = heroText(p.label)
    c = p.clip
    if c <> invalid and rkType(c) = "roAssociativeArray"
        t = heroText(c.item_type)
        i = heroText(c.item_id)
        s = heroMsOf(c.start)
        e = heroMsOf(c.end)
        if t <> "" and i <> "" and s <> invalid and e <> invalid then out.clip = { itemType: t, itemId: i, startMs: s, endMs: e }
    end if
    tr = p.trailer
    if tr <> invalid and rkType(tr) = "roAssociativeArray"
        key = heroText(tr.key)
        if key <> "" then out.trailer = { key: key, url: heroText(tr.url), streamUrl: heroText(tr.stream_url) }
    end if
    pl = p.play
    if pl <> invalid and rkType(pl) = "roAssociativeArray"
        t = heroText(pl.item_type)
        i = heroText(pl.item_id)
        s = heroMsOf(pl.start)
        if s = invalid then s = 0&
        if t <> "" and i <> "" then out.play = { itemType: t, itemId: i, startMs: s }
    end if
    mode = heroText(p.mode)
    if heroIsClip(mode) and out.clip <> invalid
        out.mode = mode
    else if mode = "trailer" and out.trailer <> invalid
        out.mode = mode
    end if
    return out
end function

function heroText(v as dynamic) as string
    t = hmPrimStr(v).Trim()
    if t = "null" then return ""
    return t
end function

' a library stream asked as a preview (?preview=1): Server Activity
' leaves it out
function heroPreviewUrl(url as string) as string
    if instr(1, url, "preview=1") > 0 then return url
    if instr(1, url, "?") > 0 then return url + "&preview=1"
    return url + "?preview=1"
end function

' what the video node loads: { url, startMs, endMs, isTrailer } or
' invalid (the art stays). playable: the clip's playable answer (the
' raw AA), invalid for a trailer.
function heroSource(plan as object, base as string, playable as dynamic) as dynamic
    if heroIsClip(plan.mode)
        c = plan.clip
        if c = invalid or c.endMs <= c.startMs then return invalid
        if playable = invalid or rkType(playable) <> "roAssociativeArray" then return invalid
        ' converting means skipping
        if playable.DoesExist("transcode") and playable.transcode <> invalid and rkType(playable.transcode) = "roAssociativeArray" then return invalid
        su = heroText(playable.stream_url)
        if su = "" then return invalid
        if left(su, 1) = "/" then su = base + su
        ' a token-transcode address converts whatever the answer said
        if instr(1, su, "/api/player/token-transcode/") > 0 then return invalid
        return { url: heroPreviewUrl(su), startMs: c.startMs, endMs: c.endMs, isTrailer: false }
    else if plan.mode = "trailer"
        t = plan.trailer
        if t = invalid or t.streamUrl = "" then return invalid
        u = t.streamUrl
        if left(u, 1) = "/" then u = base + u
        return { url: u, startMs: 0&, endMs: 0&, isTrailer: true }
    end if
    return invalid
end function

' does the clip show part of what Play plays (resume)
function heroClipIsPlayTarget(plan as object) as boolean
    if plan.mode <> "resume" or plan.clip = invalid or plan.play = invalid then return false
    return plan.clip.itemType = plan.play.itemType and plan.clip.itemId = plan.play.itemId
end function

' where Play starts. shownMs: the moment on screen on the item's own
' clock, -1 when no clip shows. resume carries on from it (kept inside
' the clip: never past the resume point into what wasn't watched);
' anything else starts where the plan says.
function heroPlayStartMs(plan as object, shownMs as longinteger) as longinteger
    if plan.play = invalid then return 0&
    if shownMs >= 0 and heroClipIsPlayTarget(plan)
        s = shownMs
        if s < plan.clip.startMs then s = plan.clip.startMs
        if s > plan.clip.endMs then s = plan.clip.endMs
        return s
    end if
    s = plan.play.startMs
    if s < 0 then s = 0&
    return s
end function

' Home's play request for the plan (ActivePlayable): a position is a
' hand-off (startIntent AUTO plays it as given), from the top is start
' over. card is the hero card (title, subtitle, art).
function heroPlayRequest(plan as object, startMs as longinteger, card as object, base as string) as dynamic
    if plan.play = invalid then return invalid
    p = plan.play
    intent = "AUTO"
    if startMs <= 0 then intent = "START_OVER"
    art = ""
    if card.DoesExist("posterUrl") then art = hmPrimStr(card.posterUrl)
    sub2 = ""
    if card.DoesExist("subtitle") then sub2 = hmPrimStr(card.subtitle)
    return { itemType: p.itemType, itemId: p.itemId, title: hmPrimStr(card.title), subtitle: sub2, artwork: art, streamUrl: hmStreamUrl(base, p.itemType, p.itemId), resumeMs: startMs, durationMs: 0&, parentId: "", startIntent: intent, isVideo: true }
end function

' ------------------------------------------------------------ the gate
' when the preview runs. every focus move stops what plays and starts
' the rest over; leaving the hero (the sidebar, the bell, a screen
' over home, the screensaver) stops it; a row moving stops it and
' rests again; a clip that played out isn't played again until focus
' moves. now: any millisecond clock.

function heroGateNew() as object
    return { key: "", since: 0&, away: false, done: false, running: false }
end function

sub heroGateFocus(g as object, key as string, now as longinteger)
    if key <> g.key then g.done = false
    g.key = key
    g.since = now
    g.away = false
    g.running = false
end sub

sub heroGateLeave(g as object)
    g.away = true
    g.running = false
end sub

sub heroGateMoved(g as object, now as longinteger)
    g.since = now
    g.running = false
end sub

sub heroGateBack(g as object, now as longinteger)
    if not g.away then return
    g.away = false
    g.since = now
    g.running = false
end sub

' ms until the rest is over (0: now), -1 when nothing may start
function heroGateWaitMs(g as object, now as longinteger) as longinteger
    if g.key = "" or g.away or g.done or g.running then return -1&
    w = g.since + heroRestMs() - now
    if w < 0 then w = 0&
    return w
end function

sub heroGateStarted(g as object)
    g.running = true
end sub

sub heroGateEnded(g as object)
    g.running = false
    g.done = true
end sub

' the video node's StreamFormat for a playable answer's mime (the
' video subset of playerlogic's pbMimeStreamFormat)
function heroStreamFormat(mime as string) as string
    mm = lcase(mime)
    if mm = "video/mp4" or mm = "video/quicktime" then return "mp4"
    if mm = "video/x-matroska" then return "mkv"
    if mm = "video/webm" then return "webm"
    return ""
end function
