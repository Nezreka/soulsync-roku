' sharelogic.brs — pure logic for the Share detail
' screen: the share payload's parsing, the card's words
' (who line, age, moment, state line), the reaction
' emoji table, the page/play routing, and the artwork
' fallback. No SceneGraph, no network.
'
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of the Android code at main
' dece11dcae117ae8aa5eea50adb793068583615a (0.8.4):
'   android/app/.../player/SocialScreens.kt
'     (ShareDetailScreen, playShare, sharePage)
'   android/app/.../player/Social.kt (SocialEmojis,
'     formatMoment, ageOf, personColor, SocialHub)
'   android/core/player/.../SocialModels.kt (Share,
'     SharePerson, ShareEnvelope, SocialHome)
'   android/core/player/.../PlayerArtwork.kt (forItem)
' The page study (docs/pages/share-detail.md) is
' orientation; where it and the code disagree, the code
' wins. Divergences are marked DIVERGENCE at the site.
'
' AA conventions match homelogic.brs: nullable strings
' ride "", the nullable moment rides at = -1.0 with
' hasAt alongside, absent objects invalid. Watch out:
' no comment lines inside AA literals in this file.

' ------------------------------------------------------------ parsing (SocialModels.kt)

function shParsePerson(raw as dynamic) as object
    out = { name: "", avatarColor: "", avatarUrl: "" }
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return out
    nm = lnStrField(raw, "name")
    if not nm.ok then return invalid
    if nm.present then out.name = nm.value
    ac = lnStrField(raw, "avatar_color")
    if not ac.ok then return invalid
    if ac.present then out.avatarColor = ac.value
    au = lnStrField(raw, "avatar_url")
    if not au.ok then return invalid
    if au.present then out.avatarUrl = au.value
    return out
end function

function shParseShare(data as dynamic) as object
    ' Share: id is required; everything else defaults.
    ' A bad typed field fails the decode (invalid), and
    ' the screen reads that as "isn't here any more".
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    idF = lnIntField(data, "id")
    if not idF.ok or not idF.present then return invalid
    out = { id: idF.value, fromProfile: 0, toProfile: 0, itemType: "", itemId: "", parentId: "", title: "", subtitle: "", artwork: "", hasAt: false, at: -1.0, message: "", emoji: "", createdAt: 0.0, seen: false, opened: false, finished: false, replyEmoji: "", fromP: { name: "", avatarColor: "", avatarUrl: "" }, toP: { name: "", avatarColor: "", avatarUrl: "" }, link: "" }
    fp = lnIntField(data, "from_profile")
    if not fp.ok then return invalid
    if fp.present then out.fromProfile = fp.value
    tp = lnIntField(data, "to_profile")
    if not tp.ok then return invalid
    if tp.present then out.toProfile = tp.value
    for each key in ["item_type", "item_id", "parent_id", "title", "subtitle", "artwork", "message", "emoji", "reply_emoji", "link"]
        f = lnStrField(data, key)
        if not f.ok then return invalid
        if f.present
            if key = "item_type" then out.itemType = f.value
            if key = "item_id" then out.itemId = f.value
            if key = "parent_id" then out.parentId = f.value
            if key = "title" then out.title = f.value
            if key = "subtitle" then out.subtitle = f.value
            if key = "artwork" then out.artwork = f.value
            if key = "message" then out.message = f.value
            if key = "emoji" then out.emoji = f.value
            if key = "reply_emoji" then out.replyEmoji = f.value
            if key = "link" then out.link = f.value
        end if
    end for
    at = lnDoubleField(data, "at")
    if not at.ok then return invalid
    if at.present
        out.hasAt = true
        out.at = at.value
    end if
    ca = lnDoubleField(data, "created_at")
    if not ca.ok then return invalid
    if ca.present then out.createdAt = ca.value
    for each key in ["seen", "opened", "finished"]
        b = lnBoolField(data, key)
        if not b.ok then return invalid
        if b.present
            if key = "seen" then out.seen = b.value
            if key = "opened" then out.opened = b.value
            if key = "finished" then out.finished = b.value
        end if
    end for
    fp2 = shParsePerson(data["from"])
    if fp2 = invalid then return invalid
    out.fromP = fp2
    tp2 = shParsePerson(data["to"])
    if tp2 = invalid then return invalid
    out.toP = tp2
    return out
end function

function shParseShareEnvelope(data as dynamic) as object
    ' ShareEnvelope {share, mine}: the share is required
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    share = shParseShare(data.share)
    if share = invalid then return invalid
    mine = false
    b = lnBoolField(data, "mine")
    if not b.ok then return invalid
    if b.present then mine = b.value
    return { share: share, mine: mine }
end function

function shParseSocialEnabled(data as dynamic) as boolean
    ' SocialHome.enabled (SocialHub's gate for the reply
    ' tray); an unreadable home reads as disabled
    if data = invalid or rkType(data) <> "roAssociativeArray" then return false
    return hmBoolOrDef(data.enabled, false)
end function

' ------------------------------------------------------------ the card's words

function shWho(share as object, mine as boolean) as object
    ' the person the card is about: the recipient when
    ' this profile sent it, the sender otherwise
    if mine then return { person: share.toP, profileId: share.toProfile }
    return { person: share.fromP, profileId: share.fromProfile }
end function

function shWhoLine(share as object, mine as boolean) as string
    if mine
        nm = share.toP.name
        if nm = "" then nm = "them"
        return "You sent " + nm
    end if
    nm = share.fromP.name
    if nm = "" then nm = "Someone"
    return nm + " sent you"
end function

function shAgeOf(createdAt as double, nowSec as double, createdLabel as string) as string
    ' ageOf: relative under a week, the date ("MMM d")
    ' after; the screen supplies the date text (the
    ' device's own formatting, as Android's
    ' SimpleDateFormat on the default locale)
    ago = nowSec - createdAt
    if ago < 0 then ago = 0
    if ago < 60 then return "just now"
    if ago < 3600 then return iplIntStr(int(ago / 60)) + "m ago"
    if ago < 86400 then return iplIntStr(int(ago / 3600)) + "h ago"
    if ago < 86400 * 7 then return iplIntStr(int(ago / 86400)) + "d ago"
    return createdLabel
end function

function shFormatMoment(seconds as double) as string
    ' formatMoment: "3:07" or "1:02:03", truncated,
    ' never negative
    s = int(seconds)
    if s < 0 then s = 0
    h = s \ 3600
    mins = (s mod 3600) \ 60
    sec = s mod 60
    ss = iplIntStr(sec)
    if sec < 10 then ss = "0" + ss
    if h > 0
        mm = iplIntStr(mins)
        if mins < 10 then mm = "0" + mm
        return iplIntStr(h) + ":" + mm + ":" + ss
    end if
    return iplIntStr(mins) + ":" + ss
end function

function shPersonColor(hex as string, fallbackSeed as integer) as string
    ' personColor: a 6-digit hex (with or without "#")
    ' wins; anything else falls to the palette by seed
    h = hmTrim(hex)
    if left(h, 1) = "#" then h = mid(h, 2)
    if len(h) = 6
        ok = true
        for i = 1 to 6
            ch = mid(h, i, 1)
            if instr(1, "0123456789abcdefABCDEF", ch) = 0 then ok = false
        end for
        if ok then return "0x" + ucase(h) + "FF"
    end if
    palette = ["8B5CF6", "EC4899", "38BDF8", "F59E0B", "10B981", "EF4444", "6366F1"]
    seed = fallbackSeed
    if seed < 0 then seed = -seed
    return "0x" + palette[seed mod 7] + "FF"
end function

function shStateLine(share as object) as string
    ' the sender's read of the share: seen, started,
    ' watched
    parts = []
    if share.seen then parts.Push("Seen") else parts.Push("Not seen yet")
    if share.opened then parts.Push("Started")
    if share.finished then parts.Push("Watched")
    return hmJoinParts(parts, " · ")
end function

function shPrimaryLabel(share as object) as string
    if share.itemType = "show" or share.itemType = "album" then return "Open"
    if share.hasAt then return "Play from " + shFormatMoment(share.at)
    return "Play"
end function

' ------------------------------------------------------------ emojis (SocialEmojis)

function shEmojis() as object
    return [
        { id: "joy", char: "😂", label: "Funny" },
        { id: "heart", char: "❤️", label: "Love it" },
        { id: "fire", char: "🔥", label: "Fire" },
        { id: "scream", char: "😱", label: "Scary" },
        { id: "sob", char: "😭", label: "Sad" },
        { id: "mindblown", char: "🤯", label: "Mind blown" },
        { id: "clap", char: "👏", label: "Applause" },
        { id: "hearteyes", char: "😍", label: "Gorgeous" },
        { id: "skull", char: "💀", label: "Dead" },
        { id: "wow", char: "😮", label: "Whoa" },
        { id: "hundred", char: "💯", label: "Perfect" },
        { id: "popcorn", char: "🍿", label: "Popcorn" },
        { id: "thinking", char: "🤔", label: "Hmm" },
        { id: "starstruck", char: "🤩", label: "Amazing" },
        { id: "party", char: "🥳", label: "Celebrate" },
        { id: "yawn", char: "🥱", label: "Boring" },
        { id: "heartbreak", char: "💔", label: "Heartbreak" },
        { id: "sparkles", char: "✨", label: "Magic" }
    ]
end function

function shQuickEmojis() as object
    ' SocialEmojis.QUICK: the tray's first six
    out = []
    all = shEmojis()
    for i = 0 to 5
        out.Push(all[i])
    end for
    return out
end function

function shEmojiChar(id as string) as string
    if id = "" then return ""
    for each e in shEmojis()
        if e.id = id then return e.char
    end for
    return ""
end function

' ------------------------------------------------------------ routing (sharePage + playShare)

function shSharePage(share as object) as object
    ' sharePage: where the item's own page is, or
    ' invalid. Ids that don't parse as ints have no
    ' page (Android's toIntOrNull chain)
    t = share.itemType
    if t = "movie"
        if hmIsIntText(share.itemId) then return { destination: "MovieDetail", id: share.itemId }
        return invalid
    end if
    if t = "show"
        if hmIsIntText(share.itemId) then return { destination: "ShowDetail", id: share.itemId }
        return invalid
    end if
    if t = "episode"
        if hmIsIntText(share.parentId) and hmIsIntText(share.itemId)
            return { destination: "EpisodeDetail", id: share.parentId, episode: int(val(share.itemId)) }
        end if
        return invalid
    end if
    if t = "album"
        if hmIsIntText(share.itemId) then return { destination: "AlbumDetail", id: share.itemId }
        return invalid
    end if
    if t = "track"
        if hmIsIntText(share.parentId) then return { destination: "AlbumDetail", id: share.parentId, highlightTrackId: share.itemId }
        return invalid
    end if
    if t = "audiobook" then return { destination: "Audiobooks" }
    if t = "podcast_episode" then return { destination: "Podcasts" }
    return invalid
end function

function shForItemArtwork(base as string, share as object, preferBackdrop as boolean) as string
    ' PlayerArtwork.forItem: the per-type artwork URL
    t = share.itemType
    idInt = 0
    hasId = hmIsIntText(share.itemId)
    if hasId then idInt = int(val(share.itemId))
    if t = "movie"
        if not hasId then return ""
        if preferBackdrop then return hmMovieBackdropW(base, idInt, 1280)
        return hmMoviePoster(base, idInt)
    end if
    if t = "show"
        if not hasId then return ""
        if preferBackdrop then return hmShowBackdropW(base, idInt, 1280)
        return hmShowPoster(base, idInt)
    end if
    if t = "episode"
        if hasId then return hmEpisodeStill(base, idInt)
        if hmIsIntText(share.parentId)
            pid = int(val(share.parentId))
            if preferBackdrop then return hmShowBackdropW(base, pid, 1280)
            return hmShowPoster(base, pid)
        end if
        return ""
    end if
    if t = "audiobook" then return hmAudiobookCover(base, share.itemId)
    if t = "track"
        if hmIsIntText(share.parentId) then return hmAlbumArtwork(base, int(val(share.parentId)))
        return ""
    end if
    if t = "youtube" then return "https://i.ytimg.com/vi/" + share.itemId + "/mqdefault.jpg"
    if t = "home" then return base + "/api/player/home/thumb/" + hmUrlEncode(share.itemId)
    return ""
end function

function shPlayTarget(share as object, fromMoment as boolean, base as string) as object
    ' playShare's decision: a page to open, a playable
    ' to hand the player, or neither. {mode: "page",
    ' nav} / {mode: "play", playable} / invalid
    page = shSharePage(share)
    if share.itemType = "show" or share.itemType = "album"
        if page = invalid then return invalid
        return { mode: "page", nav: page }
    end if
    if share.itemType = "audiobook" or share.itemType = "podcast_episode"
        if page <> invalid then return { mode: "page", nav: page }
    end if
    isVideo = share.itemType <> "track"
    art = hmResolveArtwork(base, share.artwork)
    if art = "" then art = shForItemArtwork(base, share, isVideo)
    resumeMs = 0&
    intent = "AUTO"
    if fromMoment and share.hasAt
        resumeMs = int(share.at * 1000) * 1&
        intent = "RESUME"
    end if
    playable = {
        itemType: share.itemType,
        itemId: share.itemId,
        title: share.title,
        subtitle: share.subtitle,
        artwork: art,
        streamUrl: hmStreamUrl(base, share.itemType, share.itemId),
        resumeMs: resumeMs,
        durationMs: 0&,
        parentId: share.parentId,
        startIntent: intent
    }
    return { mode: "play", playable: playable }
end function

function shReplyBody(emojiId as string) as string
    return "{""emoji"":" + vxEscapeJsonString(emojiId) + "}"
end function

function shBackdropUrl(share as object, base as string) as string
    ' the card's backdrop: the share's own artwork,
    ' else the item's backdrop-flavoured artwork
    art = hmResolveArtwork(base, share.artwork)
    if art <> "" then return art
    return shForItemArtwork(base, share, true)
end function
