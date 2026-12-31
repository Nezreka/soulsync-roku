' sociallogic.brs: friends on other soulsync servers, their pages, the
' playlist catalog, and the playlists that come from somebody else's server.
' the server only says "social" when it's connected to metasync, and only then
' is any of this shown. every word in here is somebody else's: text, no more.
'
' pure code, tests/test_social.brs runs it.

' ------------------------------------------------------------ is it there

' the settings' answer: this server has it, and this profile may
function soOpen(settingsAnswer as dynamic) as boolean
    if rkType(settingsAnswer) <> "roAssociativeArray" then return false
    srv = settingsAnswer.server
    if rkType(srv) <> "roAssociativeArray" then return false
    return hmBoolOrDef(srv.social, false)
end function

' ------------------------------------------------------------ people

function soList(raw as dynamic) as object
    if rkType(raw) <> "roArray" then return []
    return raw
end function

' a time as text, as seconds or as milliseconds: in seconds, 0 for none
function soWhen(raw as dynamic) as longinteger
    t = rkType(raw)
    if t = "String" or t = "roString"
        if len(raw) < 19 then return 0&
        at = CreateObject("roDateTime")
        at.FromISO8601String(left(raw, 19) + "Z")
        out = at.AsSeconds() * 1&
        ' "+02:00" at the end: it was that much earlier
        sign = mid(raw, len(raw) - 5, 1)
        if (sign = "+" or sign = "-") and mid(raw, len(raw) - 2, 1) = ":"
            off = val(mid(raw, len(raw) - 4, 2), 10) * 3600 + val(right(raw, 2), 10) * 60
            if sign = "+" then out = out - off else out = out + off
        end if
        return out
    end if
    ' whole numbers stay whole: a Float only knows a time like this to a minute or two
    if t = "Integer" or t = "LongInteger"
        whole = raw * 1&
        if whole > 1000000000000& then whole = whole \ 1000&
        return whole
    end if
    n = hmFloatOrInvalid(raw)
    if n = invalid then return 0&
    d = raw * 1.0#
    if d > 1000000000000.0# then d = d / 1000.0#
    return int(d) * 1&
end function

' what they're playing, invalid when it's old news or a time that hasn't been
' yet. nowS: this roku's clock
function soPresence(raw as dynamic, nowS as longinteger) as dynamic
    if rkType(raw) <> "roAssociativeArray" then return invalid
    title = hmStrOrNull(raw.track_title)
    if title = "" then return invalid
    said = soWhen(raw.updated_at)
    if said = 0& or nowS - said > 300& or nowS - said < -150& then return invalid
    song = invalid
    if rkType(raw.song) = "roAssociativeArray" then song = soSong(raw.song)
    return { title: title, artist: hmStrOrNull(raw.artist_name), album: hmStrOrNull(raw.album_name), paused: hmBoolOrDef(raw.paused, false), song: song }
end function

function soPlays(on as dynamic) as string
    if on = invalid then return ""
    return hmJoinParts([on.title, on.artist], " · ")
end function

' face: the file its picture went to (ApiTask puts it there), "" for none
function soPerson(raw as dynamic, nowS as longinteger) as object
    out = { handle: "", name: "", bio: "", face: "", color: "", look: "", accent: "", match: -1.0, you: false, on: invalid }
    if rkType(raw) <> "roAssociativeArray" then return out
    out.handle = hmStrOrNull(raw.handle)
    out.name = soPlain(hmTrim(hmStrOrNull(raw.display_name)))
    if out.name = "" then out.name = "@" + out.handle
    out.bio = soPlain(hmTrim(hmStrOrNull(raw.bio)))
    out.face = soFace(raw.avatar_data_url)
    out.color = soColor(raw.avatar_color)
    out.look = hmStrOrNull(raw.template_id)
    out.accent = hmStrOrNull(raw.accent)
    out.you = hmBoolOrDef(raw.you, false)
    m1 = hmFloatOrInvalid(raw.taste_match)
    if m1 <> invalid then out.match = m1
    out.on = soPresence(raw.presence, nowS)
    return out
end function

' a roku draws no emoji, only a gap: the usual ones by name, any other as
' (emoji)
function soPlain(text as string) as string
    if m.soOdd = invalid then m.soOdd = CreateObject("roRegex", "[^\x00-\x7F]", "")
    if not m.soOdd.IsMatch(text) then return text
    chars = text.Split("")
    n = chars.Count()
    out = ""
    names = invalid
    joined = false
    before = ""
    gap = false
    i = 0
    while i < n
        c = chars[i]
        cp = asc(c)
        if cp >= &hD800 and cp <= &hDBFF and (len(c) > 1 or i + 1 < n)
            ' one letter in two halves
            if len(c) = 1
                i = i + 1
                c = c + chars[i]
            end if
            cp = &h10000 + (cp - &hD800) * 1024 + (asc(mid(c, 2)) - &hDC00)
        end if
        if cp = &h200D
            ' what follows belongs to the one before
            joined = true
        else if cp = &hFE0F or (cp >= &h1F3FB and cp <= &h1F3FF)
            ' a style, a skin tone
        else if (cp >= &h1F000 and cp <= &h1FAFF) or (cp >= &h2600 and cp <= &h27BF) or (cp >= &h2B00 and cp <= &h2BFF) or (cp >= &h2300 and cp <= &h23FF)
            if names = invalid then names = soEmoji()
            word = "emoji"
            if names.DoesExist(cp.toStr()) then word = names[cp.toStr()]
            if cp >= &h1F1E6 and cp <= &h1F1FF then word = "flag"
            ' three of the same are one
            if not joined and word <> before
                last = right(out, 1)
                if last <> "" and last <> " " and last <> chr(10) then out = out + " "
                out = out + "(" + word + ")"
                gap = true
            end if
            joined = false
            before = word
        else
            if gap and (cp >= 65 or (cp >= 48 and cp <= 57)) then out = out + " "
            gap = false
            joined = false
            before = ""
            out = out + c
        end if
        i = i + 1
    end while
    return out
end function

function soEmoji() as object
    words = {
        "smile": "1F600 1F601 1F603 1F604 1F60A 1F642 263A 1F60B"
        "laughing": "1F602 1F923 1F606"
        "nervous laugh": "1F605"
        "wink": "1F609"
        "heart eyes": "1F60D"
        "kiss": "1F618 1F617 1F619 1F61A 1F48B"
        "cool": "1F60E"
        "thinking": "1F914"
        "crying": "1F62D 1F622 1F972"
        "pleading": "1F97A"
        "eye roll": "1F644"
        "scream": "1F631"
        "angry": "1F621 1F620"
        "mind blown": "1F92F"
        "party": "1F973 1F389 1F38A"
        "sleeping": "1F634 1F4A4"
        "silly": "1F92A 1F61C 1F61B"
        "smirk": "1F60F"
        "sad": "1F614 1F641 2639 1F61E"
        "skull": "1F480"
        "ghost": "1F47B"
        "thumbs up": "1F44D"
        "thumbs down": "1F44E"
        "ok": "1F44C"
        "clapping": "1F44F"
        "hands up": "1F64C"
        "praying hands": "1F64F"
        "strong": "1F4AA"
        "waving": "1F44B"
        "handshake": "1F91D"
        "peace": "270C"
        "fingers crossed": "1F91E"
        "rock on": "1F918"
        "facepalm": "1F926"
        "shrug": "1F937"
        "heart": "2764 1F9E1 1F49B 1F49A 1F499 1F49C 1F5A4 1F90D 1F90E 1F970 1F495 1F496 1F497 1F493 1F49E"
        "broken heart": "1F494"
        "fire": "1F525"
        "sparkles": "2728"
        "star": "2B50 1F31F"
        "music": "1F3B5 1F3B6"
        "headphones": "1F3A7"
        "microphone": "1F3A4"
        "guitar": "1F3B8"
        "piano": "1F3B9"
        "drum": "1F941"
        "trumpet": "1F3BA"
        "saxophone": "1F3B7"
        "violin": "1F3BB"
        "record": "1F4BF 1F4C0"
        "eyes": "1F440"
        "100": "1F4AF"
        "moon": "1F319 1F31D"
        "sun": "2600 1F31E"
        "rainbow": "1F308"
        "rain": "1F327 2614"
        "snow": "2744 26C4"
        "coffee": "2615"
        "cheers": "1F37A 1F37B 1F942"
        "wine": "1F377"
        "pizza": "1F355"
        "popcorn": "1F37F"
        "cake": "1F382"
        "gift": "1F381"
        "christmas tree": "1F384"
        "film": "1F3AC 1F3A5"
        "game": "1F3AE"
        "rocket": "1F680"
        "dog": "1F436"
        "cat": "1F431"
        "check": "2705 2714 2713"
        "no": "274C"
        "lightning": "26A1"
    }
    out = {}
    for each word in words
        for each hex in words[word].Split(" ")
            out[Val(hex, 16).toStr()] = word
        end for
    end for
    return out
end function

' only a file of our own. an address would tell its server who is looking
function soFace(raw as dynamic) as string
    s = hmStrOrNull(raw)
    if left(s, 5) = "tmp:/" then return s
    return ""
end function

' "#1d6f5a" as this app writes colours
function soColor(raw as dynamic) as string
    s = hmStrOrNull(raw)
    if len(s) <> 7 or left(s, 1) <> "#" then return "0x3B4252FF"
    for i = 2 to 7
        if instr(1, "0123456789abcdef", lcase(mid(s, i, 1))) = 0 then return "0x3B4252FF"
    end for
    return "0x" + ucase(mid(s, 2)) + "FF"
end function

function soPeople(raw as dynamic, nowS as longinteger) as object
    out = []
    for each one in soList(raw)
        p = soPerson(one, nowS)
        if p.handle <> "" then out.Push(p)
    end for
    return out
end function

function soWaiting(raw as dynamic, nowS as longinteger) as object
    out = []
    for each one in soList(raw)
        if rkType(one) = "roAssociativeArray"
            p = soPerson(one.profile, nowS)
            id = hmIdStr(one.friendship_id)
            if p.handle <> "" and id <> "" then out.Push({ id: id, person: p })
        end if
    end for
    return out
end function

' mine: they have a page of their own that others can find
function soOverview(data as dynamic, nowS as longinteger) as dynamic
    if rkType(data) <> "roAssociativeArray" then return invalid
    out = { configured: hmBoolOrDef(data.configured, false), mine: false, me: invalid, code: "", own: soOwn(data.profile), listening: hmStrOrNull(data.listening), blocked: soWaiting(data.blocked, nowS), friends: soPeople(data.friends, nowS), house: soPeople(data.household, nowS)
        asks: soWaiting(data.incoming, nowS), asked: soWaiting(data.outgoing, nowS), trouble: hmStrOrNull(data.trouble) }
    if rkType(data.profile) = "roAssociativeArray"
        out.me = soPerson(data.profile, nowS)
        out.mine = hmBoolOrDef(data.profile.enabled, false)
        out.code = hmStrOrNull(data.profile.friend_code)
    end if
    out.friends = soListeningFirst(out.friends)
    out.house = soListeningFirst(out.house)
    return out
end function

' who plays something, then who paused it, then the rest. each part as it came
function soListeningFirst(people as object) as object
    out = []
    for turn = 0 to 2
        for each p in people
            rank = 2
            if p.on <> invalid
                rank = 0
                if p.on.paused then rank = 1
            end if
            if rank = turn then out.Push(p)
        end for
    end for
    return out
end function

function soHas(people as object, handle as string) as boolean
    for each p in people
        if p.handle = handle then return true
    end for
    return false
end function

' what somebody is to you: you, house, friend, blocked, asked, asks, or none
function soTie(ov as dynamic, handle as string) as string
    if ov = invalid then return "none"
    if ov.me <> invalid and ov.me.handle = handle then return "you"
    if soHas(ov.house, handle) then return "house"
    if soHas(ov.friends, handle) then return "friend"
    if soBlockId(ov, handle) <> "" then return "blocked"
    for each p in ov.asked
        if p.person.handle = handle then return "asked"
    end for
    for each p in ov.asks
        if p.person.handle = handle then return "asks"
    end for
    return "none"
end function

function soAskId(ov as dynamic, handle as string) as string
    if ov <> invalid
        for each p in ov.asks
            if p.person.handle = handle then return p.id
        end for
    end if
    return ""
end function

function soBlockId(ov as dynamic, handle as string) as string
    if ov <> invalid
        for each p in ov.blocked
            if p.person.handle = handle then return p.id
        end for
    end if
    return ""
end function

function soMatch(match as float) as string
    if match < 0 then return ""
    n = cint(match)
    if n < 1 then n = 1
    if n > 100 then n = 100
    return n.toStr() + "% match"
end function

' "SS-XXXX-XXXX" however it was typed, "" when it isn't one
function soCode(typed as string) as string
    out = ""
    for i = 1 to len(typed)
        c = ucase(mid(typed, i, 1))
        if instr(1, "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789", c) > 0 then out = out + c
    end for
    if len(out) <> 10 or left(out, 2) <> "SS" then return ""
    if instr(1, out, "0") > 0 or instr(1, out, "1") > 0 then return ""
    return "SS-" + mid(out, 3, 4) + "-" + mid(out, 7, 4)
end function

' the name to look for: people write the @ too
function soName(typed as string) as string
    out = hmTrim(typed)
    if left(out, 1) = "@" then out = hmTrim(mid(out, 2))
    return out
end function

function soPeoplePath(words as string) as string
    return "/api/social/search?q=" + hmUrlEncode(words)
end function

' the ones who go by exactly this name
function soNamed(people as object, name as string) as object
    out = []
    for each p in people
        if lcase(hmTrim(p.name)) = lcase(hmTrim(name)) and out.Count() < 3 then out.Push(p)
    end for
    return out
end function

' ------------------------------------------------------------ your own page

' your page with every switch it has. none yet: how a new one starts
' (soulsync webui social/-profile-editor.tsx). somebody who makes one wants it seen
function soOwn(raw as dynamic) as object
    out = { isNew: true, enabled: true, handle: "", name: "", bio: "", face: "", color: "#0090ff", look: "midnight", accent: "", visibility: "code_only", playing: false, most: true, lists: true, code: "" }
    if rkType(raw) <> "roAssociativeArray" then return out
    out.isNew = false
    out.enabled = hmBoolOrDef(raw.enabled, false)
    out.handle = hmStrOrNull(raw.handle)
    out.name = hmStrOrNull(raw.display_name)
    out.bio = hmStrOrNull(raw.bio)
    out.face = soFace(raw.avatar_data_url)
    if soColor(raw.avatar_color) <> soColor("") then out.color = lcase(raw.avatar_color)
    look = hmStrOrNull(raw.template_id)
    for each l in soLooks()
        if l.id = look then out.look = look
    end for
    out.accent = hmStrOrNull(raw.accent)
    for each v in soSeenBy()
        if v.id = hmStrOrNull(raw.visibility) then out.visibility = v.id
    end for
    out.playing = hmBoolOrDef(raw.show_now_playing, false)
    out.most = hmBoolOrDef(raw.show_top_plays, true)
    out.lists = hmBoolOrDef(raw.show_playlists, true)
    out.code = hmStrOrNull(raw.friend_code)
    return out
end function

function soSame(a as object, b as object) as boolean
    for each k in ["enabled", "handle", "name", "bio", "face", "color", "look", "accent", "visibility", "playing", "most", "lists"]
        if a[k] <> b[k] then return false
    end for
    return true
end function

function soLooks() as object
    return [
        { id: "midnight", name: "Midnight" }
        { id: "sunset_vinyl", name: "Sunset Vinyl" }
        { id: "clean_light", name: "Clean Light" }
        { id: "neon_nights", name: "Neon Nights" }
        { id: "paper", name: "Paper" }
        { id: "mono", name: "Mono" }
    ]
end function

function soAccentIds() as object
    return ["", "green", "purple", "blue", "cyan", "orange", "pink", "red", "yellow", "white"]
end function

' without a picture a face is one of these
function soFaceColours() as object
    return ["#e5484d", "#f76b15", "#ffc53d", "#46a758", "#12a594", "#0090ff", "#6e56cf", "#d6409f", "#8b8d98", "#5d6b7a"]
end function

function soSeenBy() as object
    return [
        { id: "public", name: "Everybody", help: "They can search for you and see your page." }
        { id: "code_only", name: "People with your friend code", help: "A search doesn't find you." }
        { id: "friends_only", name: "Only friends", help: "Nobody else sees your page." }
    ]
end function

function soSeen(id as string) as object
    for each v in soSeenBy()
        if v.id = id then return v
    end for
    return soSeenBy()[1]
end function

function soSeenAfter(id as string) as string
    all = soSeenBy()
    for i = 0 to all.Count() - 1
        if all[i].id = id then return all[(i + 1) mod all.Count()].id
    end for
    return "code_only"
end function

function soMostHelp(listening as string) as string
    if listening = "shared" then return "It's counted with the rest of the house, so it isn't sent as yours."
    return "Artists, albums and songs. A match is worked out from it."
end function

' a handle as it's sent
function soHandle(typed as string) as string
    out = lcase(hmTrim(typed))
    if left(out, 1) = "@" then out = mid(out, 2)
    return out
end function

' what the server would say no to, "" when it's fine
function soOwnProblem(p as object) as string
    if hmTrim(p.name) = "" then return "Your page needs a name."
    h = p.handle
    good = len(h) >= 3 and len(h) <= 24 and instr(1, h, "..") = 0 and instr(1, h, "--") = 0
    for i = 1 to len(h)
        c = mid(h, i, 1)
        if instr(1, "abcdefghijklmnopqrstuvwxyz0123456789", c) = 0
            if instr(1, "._-", c) = 0 or i = 1 or i = len(h) then good = false
        end if
    end for
    if not good then return "An @handle has 3 to 24 lowercase letters or numbers. A dot, dash or underscore can go in between."
    return ""
end function

' what's sent. the picture only when it goes: this roku has it as a file, not
' as what the server gave, and what isn't said stays as it is
function soOwnBody(p as object, before as object) as object
    out = { "enabled": p.enabled, "handle": p.handle, "display_name": hmTrim(p.name), "bio": hmTrim(p.bio), "avatar_color": p.color, "template_id": p.look, "accent": p.accent
        "visibility": p.visibility, "show_now_playing": p.playing, "show_top_plays": p.most, "show_playlists": p.lists }
    if p.face = "" and before.face <> "" then out["avatar_data_url"] = ""
    return out
end function

function soSaved(data as dynamic, on as boolean) as string
    if rkType(data) <> "roAssociativeArray" then return "Saved."
    if hmBoolOrDef(data.sent, false)
        if not on then return "Saved. Nothing is shared any more."
        if hmBoolOrDef(data.look_waits, false) then return "Saved. MetaSync doesn't know page looks yet, other servers show the default one."
        return "Saved."
    end if
    if hmStrOrNull(data.code) = "metasync_not_configured" then return "Saved for this house. MetaSync isn't set up on your server, so nobody else sees it."
    return "Saved here, but not on MetaSync yet. SoulSync tries again once a day."
end function

' ------------------------------------------------------------ messages

' how messages stand for you, on top of every answer about them
function soStanding(data as object) as object
    st = hmStrOrNull(data.state)
    return { state: st, words: hmStrOrNull(data.words), receipts: hmBoolOrDef(data.read_receipts, true), most: hmIntOrDef(data.text_max, 4000), writes: st = "on" or st = "waits" }
end function

function soMsg(raw as dynamic) as dynamic
    if rkType(raw) <> "roAssociativeArray" then return invalid
    out = { id: hmIdStr(raw.id), n: hmIntOrDef(raw.n, 0), mine: hmBoolOrDef(raw.mine, false), kind: hmStrOrNull(raw.kind), text: hmStrOrNull(raw.text), at: soWhen(raw.at), unread: hmBoolOrDef(raw.unread, false), state: hmStrOrNull(raw.state), why: hmStrOrNull(raw.why_not) }
    if out.id = "" then return invalid
    if out.kind <> "text"
        out.text = "Something this app can't show yet. A newer one can."
    end if
    return out
end function

function soTalker(raw as dynamic, nowS as longinteger) as dynamic
    p = soPerson(raw, nowS)
    if p.handle = "" then return invalid
    return { person: p, unread: hmIntOrDef(raw.unread, 0), last: soMsg(raw.last), why: hmStrOrNull(raw.why_not) }
end function

function soTalkers(raw as dynamic, nowS as longinteger) as object
    out = []
    for each one in soList(raw)
        t = soTalker(one, nowS)
        if t <> invalid then out.Push(t)
    end for
    return out
end function

function soTalks(data as dynamic, nowS as longinteger) as dynamic
    if rkType(data) <> "roAssociativeArray" then return invalid
    out = soStanding(data)
    out.unread = hmIntOrDef(data.unread, 0)
    out.talks = soTalkers(data.conversations, nowS)
    have = {}
    for each t in out.talks
        have[t.person.handle] = true
    end for
    ' who you could write to and haven't yet
    out.friends = []
    for each f in soTalkers(data.friends, nowS)
        if not have.DoesExist(f.person.handle) then out.friends.Push(f)
    end for
    return out
end function

function soTalk(data as dynamic, nowS as longinteger) as dynamic
    if rkType(data) <> "roAssociativeArray" then return invalid
    who = soTalker(data.person, nowS)
    if who = invalid then return invalid
    out = soStanding(data)
    out.person = who.person
    out.why = who.why
    if not out.writes
        out.why = out.words
        if out.why = "" then out.why = "Messages are off for you."
    end if
    out.messages = []
    for each one in soList(data.messages)
        msg = soMsg(one)
        if msg <> invalid then out.messages.Push(msg)
    end for
    out.more = hmBoolOrDef(data.more, false)
    out.safety = hmStrOrNull(data.safety_code)
    out.keyAt = soWhen(data.key_changed_at)
    return out
end function

' two lists as one, oldest first: the newer answer wins. what's still on its
' way (n 0) goes last
function soTogether(old as object, fresh as object) as object
    at = {}
    all = []
    for each list in [old, fresh]
        for each one in list
            if at.DoesExist(one.id)
                all[at[one.id]] = one
            else
                at[one.id] = all.Count()
                all.Push(one)
            end if
        end for
    end for
    out = []
    waiting = []
    for each one in all
        if one.n = 0
            waiting.Push(one)
        else
            i = out.Count()
            out.Push(one)
            while i > 0 and out[i - 1].n > one.n
                out[i] = out[i - 1]
                i = i - 1
            end while
            out[i] = one
        end if
    end for
    out.Append(waiting)
    return out
end function

function soNewest(messages as object) as integer
    out = 0
    for each one in messages
        if one.n > out then out = one.n
    end for
    return out
end function

function soOldest(messages as object) as integer
    out = 0
    for each one in messages
        if one.n > 0 and (out = 0 or one.n < out) then out = one.n
    end for
    return out
end function

function soState(msg as object) as string
    if not msg.mine then return ""
    words = { sending: "Sending…", waiting: "Waiting to be sent", sent: "Sent", delivered: "Delivered", read: "Read", failed: "Not sent.", gone: "Not delivered. They haven't been online for 30 days" }
    if not words.DoesExist(msg.state) then return ""
    if msg.state = "failed"
        out = words.failed
        if msg.why <> "" then out = out + " " + msg.why
        return out + " Press OK to try again."
    end if
    return words[msg.state]
end function

function soTwo(n as integer) as string
    return right("0" + n.toStr(), 2)
end function

' that moment on this roku's clock and calendar
function soLocal(at as longinteger) as object
    d = CreateObject("roDateTime")
    d.FromSeconds(at)
    d.ToLocalTime()
    return { day: d.GetYear().toStr() + "-" + soTwo(d.GetMonth()) + "-" + soTwo(d.GetDayOfMonth()), year: d.GetYear(), month: d.GetMonth(), dom: d.GetDayOfMonth(), hour: d.GetHours(), minute: d.GetMinutes(), days: int(d.AsSeconds() / 86400) }
end function

function soClock(at as longinteger, clock24 as boolean) as string
    t = soLocal(at)
    if clock24 then return soTwo(t.hour) + ":" + soTwo(t.minute)
    h = t.hour mod 12
    if h = 0 then h = 12
    half = " AM"
    if t.hour >= 12 then half = " PM"
    return h.toStr() + ":" + soTwo(t.minute) + half
end function

' "Today", "Yesterday", "Mon, Dec 28", and the year when it was another one
function soDay(at as longinteger, nowS as longinteger) as string
    t = soLocal(at)
    n = soLocal(nowS)
    ago = n.days - t.days
    if ago <= 0 then return "Today"
    if ago = 1 then return "Yesterday"
    months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    ' day 0 of all of them was a thursday
    week = ["Thu", "Fri", "Sat", "Sun", "Mon", "Tue", "Wed"]
    out = week[t.days mod 7] + ", " + months[t.month - 1] + " " + t.dom.toStr()
    if t.year <> n.year then out = out + ", " + t.year.toStr()
    return out
end function

' beside a conversation: the time when it was today, else the day
function soAgo(at as longinteger, nowS as longinteger, clock24 as boolean) as string
    if at = 0& then return ""
    day = soDay(at, nowS)
    if day = "Today" then return soClock(at, clock24)
    return day
end function

function soOneLine(text as string) as string
    out = ""
    for each word in soPlain(text).Replace(chr(13), " ").Replace(chr(10), " ").Replace(chr(9), " ").Split(" ")
        if word <> "" then out = hmJoinParts([out, word], " ")
    end for
    return out
end function

function soUnder(t as object) as string
    if t.last = invalid
        if t.why <> "" then return t.why
        return "@" + t.person.handle
    end if
    if t.last.mine then return "You: " + soOneLine(t.last.text)
    return soOneLine(t.last.text)
end function

' what's drawn, oldest first: a day, "new", a changed key, or what was said.
' newFrom: the first one that was unread when this was opened, 0 for none
function soLines(messages as object, newFrom as integer, keyAt as longinteger, nowS as longinteger) as object
    out = []
    before = invalid
    key = keyAt
    for i = 0 to messages.Count() - 1
        one = messages[i]
        if key > 0& and one.at >= key
            if before <> invalid then out.Push({ kind: "key" })
            key = 0&
        end if
        day = soDay(one.at, nowS)
        newDay = before = invalid or soDay(before.at, nowS) <> day
        if newDay then out.Push({ kind: "day", text: day })
        isNew = newFrom > 0 and one.n = newFrom
        if isNew then out.Push({ kind: "new" })
        endsRun = true
        if i < messages.Count() - 1
            after = messages[i + 1]
            endsRun = after.mine <> one.mine or after.at - one.at >= 300& or soDay(after.at, nowS) <> day or (newFrom > 0 and after.n = newFrom)
        end if
        out.Push({ kind: "said", msg: one, last: endsRun })
        before = one
    end for
    if key > 0& and before <> invalid then out.Push({ kind: "key" })
    return out
end function

' ------------------------------------------------------------ a person's page

' a song they play a lot, as a playlist has its songs: yours when you have it
function soSong(raw as dynamic) as object
    out = { title: "", artist: "", album: "", plays: 0, trackId: -1, albumId: -1, imageUrl: "", unplayable: "", durationMs: 0& }
    if rkType(raw) <> "roAssociativeArray" then return out
    out.title = hmStrOrNull(raw.title)
    out.artist = hmStrOrNull(raw.artist)
    out.album = hmStrOrNull(raw.album)
    out.plays = hmIntOrDef(raw.play_count, 0)
    out.trackId = hmIntOrDef(raw.track_id, -1)
    out.albumId = hmIntOrDef(raw.album_id, -1)
    out.imageUrl = hmStrOrNull(raw.image_url)
    out.unplayable = hmStrOrNull(raw.unplayable)
    out.durationMs = hmIntOrDef(raw.duration_ms, 0) * 1&
    return out
end function

function soSongs(raw as dynamic) as object
    out = []
    for each one in soList(raw)
        s = soSong(one)
        if s.title <> "" then out.Push(s)
    end for
    return out
end function

function soArtists(raw as dynamic) as object
    out = []
    for each one in soList(raw)
        if rkType(one) = "roAssociativeArray" and hmStrOrNull(one.name) <> ""
            out.Push({ name: one.name, plays: hmIntOrDef(one.play_count, 0), id: hmIntOrDef(one.artist_id, -1), imageUrl: hmStrOrNull(one.image_url), mine: hmIntOrDef(one.mine, 0), theirs: hmIntOrDef(one.theirs, 0) })
        end if
    end for
    return out
end function

function soAlbums(raw as dynamic) as object
    out = []
    for each one in soList(raw)
        if rkType(one) = "roAssociativeArray" and hmStrOrNull(one.title) <> ""
            out.Push({ title: one.title, artist: hmStrOrNull(one.artist), plays: hmIntOrDef(one.play_count, 0), id: hmIntOrDef(one.album_id, -1), imageUrl: hmStrOrNull(one.image_url) })
        end if
    end for
    return out
end function

function soSpan(raw as dynamic, label as string) as object
    out = { label: label, minutes: 0.0, plays: 0, artists: [], artistCount: 0, songs: [], genres: [] }
    if rkType(raw) <> "roAssociativeArray" then return out
    mins = hmFloatOrInvalid(raw.minutes)
    if mins <> invalid then out.minutes = mins
    out.plays = hmIntOrDef(raw.play_count, 0)
    out.artistCount = hmIntOrDef(raw.unique_artists, 0)
    out.artists = soArtists(raw.top_artists)
    out.songs = soSongs(raw.top_tracks)
    for each g in soList(raw.top_genres)
        if rkType(g) = "roAssociativeArray" and hmStrOrNull(g.name) <> ""
            share = hmFloatOrInvalid(g.share)
            if share = invalid then share = 0.0
            out.genres.Push({ name: g.name, share: share })
        end if
    end for
    return out
end function

' spans: the last 30 days and six months, only the ones with something in them
function soPage(data as dynamic, nowS as longinteger) as dynamic
    if rkType(data) <> "roAssociativeArray" or rkType(data.profile) <> "roAssociativeArray" then return invalid
    p = soPerson(data.profile, nowS)
    if p.handle = "" then return invalid
    m1 = hmFloatOrInvalid(data.taste_match)
    if m1 <> invalid then p.match = m1
    out = { person: p, own: rkType(data.own) = "roAssociativeArray", shared: soArtists(data.shared), genres: hmStringList(data.shared_genres)
        rotation: soArtists(data.in_their_rotation), playlists: soEntries(data.playlists), spans: [], albums: [], plays: false }
    most = data.profile.stats_snapshot
    if rkType(most) = "roAssociativeArray"
        out.plays = true
        for each s in [soSpan(most.period_30d, "Last 30 days"), soSpan(most.period_6m, "Last 6 months")]
            if s.artists.Count() > 0 then out.spans.Push(s)
        end for
        out.albums = soAlbums(most.top_albums)
    end if
    return out
end function

' "428 plays · 30 hours · 47 artists"
function soNumbers(span as dynamic) as string
    if span = invalid then return ""
    parts = []
    if span.plays > 0 then parts.Push(muPlural(span.plays, "play"))
    hours = cint(span.minutes / 60)
    if hours > 0 then parts.Push(muPlural(hours, "hour"))
    if span.artistCount > 0 then parts.Push(muPlural(span.artistCount, "artist"))
    return hmJoinParts(parts, " · ")
end function

function soGenreLine(genres as object) as string
    parts = []
    for each g in genres
        if parts.Count() < 6 then parts.Push(g.name + " " + cint(g.share * 100).toStr() + "%")
    end for
    return hmJoinParts(parts, " · ")
end function

' ------------------------------------------------------------ how a page is dressed

' a look's colours, with the accent its owner picked. light: dark words on it.
' the banner has its fade and its colour painted in (tools/social_looks.py)
function soDress(look as string, accent as string) as object
    looks = {
        midnight: { light: false, page: "060D0B", card: "0D1814", ink: "F0F8F4", over: "F6FCF9", accent: "1ED760" }
        sunset_vinyl: { light: true, page: "F8ECD6", card: "FFF9ED", ink: "3A1B0C", over: "FFF2DB", accent: "BE3E0C" }
        clean_light: { light: true, page: "F3F4F7", card: "FFFFFF", ink: "161A22", over: "161A22", accent: "3A5884" }
        neon_nights: { light: false, page: "090618", card: "161032", ink: "F4F0FF", over: "FAF7FF", accent: "B870FF" }
        paper: { light: true, page: "F7F1E3", card: "EFE7D3", ink: "2C2218", over: "2C2218", accent: "7A4626" }
        mono: { light: false, page: "000000", card: "141414", ink: "FFFFFF", over: "FFFFFF", accent: "FFFFFF" }
    }
    accents = {
        green: ["1ED760", "107A34"], purple: ["B07CFF", "7030C8"], blue: ["5C9CFF", "1C54C8"], cyan: ["38CEEC", "086C84"], orange: ["FF9230", "AC4804"]
        pink: ["FF7AB6", "BA1C68"], red: ["FF6860", "BA1C1C"], yellow: ["F5C83C", "805800"], white: ["FFFFFF", "20242C"]
    }
    id = look
    if not looks.DoesExist(id) then id = "midnight"
    l = looks[id]
    own = l.accent
    ' mono has no colour, whatever was picked
    if id <> "mono" and accents.DoesExist(lcase(accent))
        pair = accents[lcase(accent)]
        if l.light then own = pair[1] else own = pair[0]
    end if
    onAccent = "FFFFFF"
    if soLight(own) then onAccent = "080A0E"
    soft = "C7"
    faint = "9E"
    if l.light then faint = "AD"
    return {
        id: id, light: l.light, page: "0x" + l.page + "FF", card: "0x" + l.card + "FF", ink: "0x" + l.ink + "FF", soft: "0x" + l.ink + soft, faint: "0x" + l.ink + faint
        over: "0x" + l.over + "FF", overSoft: "0x" + l.over + "DB", accent: "0x" + own + "FF", onAccent: "0x" + onAccent + "FF", banner: "pkg:/images/social/" + id + ".jpg"
    }
end function

' how bright a colour is to the eye, 0 to 1, as wcag counts
function soLum(rgb as string) as float
    out = 0.0
    parts = [0.2126, 0.7152, 0.0722]
    for i = 0 to 2
        c = val(mid(rgb, 1 + i * 2, 2), 16) / 255.0
        if c <= 0.04045 then c = c / 12.92 else c = ((c + 0.055) / 1.055) ^ 2.4
        out = out + parts[i] * c
    end for
    return out
end function

function soContrast(a as string, b as string) as float
    x = soLum(a)
    y = soLum(b)
    if y > x then return (y + 0.05) / (x + 0.05)
    return (x + 0.05) / (y + 0.05)
end function

' dark words read better on it than white ones
function soLight(rgb as string) as boolean
    return soContrast(rgb, "080A0E") > soContrast(rgb, "FFFFFF")
end function

' ------------------------------------------------------------ the catalog

function soCatalogPath(words as string, genre as string, offset as integer) as string
    out = "/api/playlist-catalog/search?q=" + hmUrlEncode(words) + "&limit=48&offset=" + offset.toStr()
    if genre <> "" then out = out + "&genre=" + hmUrlEncode(genre)
    return out
end function

function soEntry(raw as dynamic) as dynamic
    if rkType(raw) <> "roAssociativeArray" then return invalid
    out = { key: hmStrOrNull(raw.key), catalogId: hmStrOrNull(raw.catalog_id), name: hmStrOrNull(raw.name), about: hmTrim(hmStrOrNull(raw.description)), owner: hmStrOrNull(raw.owner_name), server: hmStrOrNull(raw.server_name)
        mirrors: hmStrOrNull(raw.mode) <> "stream", genres: hmStringList(raw.genres), songs: hmIntOrDef(raw.track_count, 0), cover: hmStrOrNull(raw.cover)
        artists: hmIntOrDef(raw.artists, 0), here: hmIntOrDef(raw.artists_here, 0), link: hmStrOrNull(raw.share_url), followed: hmBoolOrDef(raw.already_followed, false)
        fromHere: hmBoolOrDef(raw.from_here, false), playlistId: hmIntOrDef(raw.playlist_id, -1), followId: -1, tracks: soSongs(raw.tracks) }
    if out.key = "" or out.name = "" then return invalid
    f = raw.follow
    if rkType(f) = "roAssociativeArray"
        out.followed = true
        if hmStrOrNull(f.mode) = "stream"
            out.followId = hmIntOrDef(f.id, -1)
        else if out.playlistId < 0
            out.playlistId = hmIntOrDef(f.playlist_id, -1)
        end if
    end if
    return out
end function

function soEntries(raw as dynamic) as object
    out = []
    seen = {}
    for each one in soList(raw)
        e = soEntry(one)
        if e <> invalid and not seen.DoesExist(e.key)
            seen[e.key] = true
            out.Push(e)
        end if
    end for
    return out
end function

' the catalog looks in names and songs too: only what this one published
function soBy(entries as object, owner as string) as object
    out = []
    for each e in entries
        if lcase(hmTrim(e.owner)) = lcase(hmTrim(owner)) then out.Push(e)
    end for
    return out
end function

' what it is to you already, in a word
function soYours(e as object) as string
    if e.followed and e.mirrors then return "Mirrored"
    if e.followed then return "Following"
    if e.playlistId >= 0 then return "Yours"
    if e.fromHere then return "From this server"
    return ""
end function

' how much of it is your kind of music
function soFits(e as object) as string
    if e.artists < 1 or e.here < 1 then return ""
    if e.here >= e.artists
        if e.artists = 1 then return "The artist is here"
        return "All " + e.artists.toStr() + " artists here"
    end if
    return e.here.toStr() + " of " + e.artists.toStr() + " artists here"
end function

' the genres of what was found, the most common first
function soGenres(entries as object, active as string) as object
    counts = {}
    names = {}
    order = []
    for each e in entries
        for each g in e.genres
            k = lcase(g)
            if not counts.DoesExist(k)
                counts[k] = 0
                names[k] = g
                order.Push(k)
            end if
            counts[k] = counts[k] + 1
        end for
    end for
    out = []
    if active <> "" and not counts.DoesExist(lcase(active)) then out.Push(active)
    best = 0
    for each k in order
        if counts[k] > best then best = counts[k]
    end for
    for n = best to 1 step -1
        for each k in order
            if counts[k] = n and out.Count() < 10 then out.Push(names[k])
        end for
    end for
    return out
end function

' why the catalog has nothing to show, "" when it has
function soCatalogNote(outcome as string, data as dynamic, words as string) as string
    if outcome = "unreachable" then return "Your server didn't answer. Try again in a moment."
    if outcome <> "success" or rkType(data) <> "roAssociativeArray" then return "The catalog isn't there on this server."
    why = hmStrOrNull(data.error)
    if not hmBoolOrDef(data.configured, true) then return "Your server isn't connected to MetaSync."
    if why = "no_catalog" then return "Your MetaSync doesn't have the catalog yet. It needs an update."
    if why <> "" then return "The catalog didn't answer. Try again in a moment."
    if soList(data.results).Count() > 0 then return ""
    if words <> "" then return "Nothing in the catalog for " + chr(34) + words + chr(34) + "."
    return "Nobody has published a playlist yet."
end function

' have: which of its songs are here, [] when nobody could say
function soWhole(data as dynamic) as dynamic
    if rkType(data) <> "roAssociativeArray" then return invalid
    e = soEntry(data.entry)
    if e = invalid then return invalid
    have = []
    for each h in soList(data.have)
        have.Push(hmBoolOrDef(h, false))
    end for
    n = 0
    for each h in have
        if h then n = n + 1
    end for
    return { entry: e, have: have, haveCount: n }
end function

function soLinkBody(link as string) as string
    return FormatJson({ "url": link, "from_catalog": true })
end function

' ------------------------------------------------------------ what you follow

function soFollow(raw as dynamic) as dynamic
    if rkType(raw) <> "roAssociativeArray" then return invalid
    id = hmIntOrDef(raw.id, -1)
    if id < 0 then return invalid
    host = hmStrOrNull(raw.origin)
    at = instr(1, host, "://")
    if at > 0 then host = mid(host, at + 3)
    while right(host, 1) = "/"
        host = left(host, len(host) - 1)
    end while
    return { id: id, name: hmStrOrNull(raw.name), mirrors: hmStrOrNull(raw.mode) <> "stream", host: host, playlistId: hmIntOrDef(raw.playlist_id, -1)
        songs: hmIntOrDef(raw.track_count, 0), cover: hmStrOrNull(raw.cover), problem: soProblem(hmStrOrNull(raw.state)) }
end function

function soProblem(state as string) as string
    words = { unreachable: "Can't reach that server", claimed: "Another server follows this link", clock: "Your server's clock is off", gone: "This link has ended", unreadable: "Add this link again" }
    if words.DoesExist(state) then return words[state]
    return ""
end function

function soFollows(data as dynamic) as object
    out = []
    if rkType(data) = "roAssociativeArray"
        for each one in soList(data.follows)
            f = soFollow(one)
            if f <> invalid then out.Push(f)
        end for
    end if
    return out
end function

function soFollowLine(f as object) as string
    if f.problem <> "" then return f.problem
    if f.mirrors then return "Mirrored · " + muPlural(f.songs, "song")
    return "Plays from there · " + muPlural(f.songs, "song")
end function

' the songs of one that plays from their server. id "" for what they can't play
function soFollowPage(data as dynamic) as dynamic
    if rkType(data) <> "roAssociativeArray" then return invalid
    f = soFollow(data.follow)
    if f = invalid then return invalid
    songs = []
    for each one in soList(data.songs)
        s = soSong(one)
        if s.title <> ""
            s.id = hmIdStr(one.id)
            songs.Push(s)
        end if
    end for
    return { follow: f, about: hmTrim(hmStrOrNull(data.description)), songs: songs }
end function

' one of them as something to play, through your own server. not in the
' library, so it's no play of yours and has no heart. the same id twice is the
' same song
function soTheirs(base as string, followId as integer, cover as string, s as object) as object
    path = "/api/playlist-follows/" + followId.toStr() + "/songs/"
    return {
        itemType: "track", itemId: "theirs:" + followId.toStr() + ":" + s.id, title: s.title, subtitle: s.artist, artwork: hmResolveArtwork(base, cover)
        streamUrl: base + path + s.id + "/sound", resumeMs: 0, durationMs: s.durationMs, parentId: "", missing: true, albumName: s.album
    }
end function

function soTheirsAll(base as string, page as object, cover as string) as object
    out = []
    for each s in page.songs
        if s.id <> "" then out.Push(soTheirs(base, page.follow.id, cover, s))
    end for
    return out
end function

' ------------------------------------------------------------ rules and reports

' the server wants a yes to its rules before this one goes out
function soRulesFirst(code as integer, body as string) as boolean
    if code <> 409 then return false
    said = ParseJSON(body)
    if rkType(said) <> "roAssociativeArray" then return false
    return hmStrOrNull(said.code) = "rules"
end function

' what goes with your page and what doesn't. two paragraphs
function soGoneWords(handle as string) as object
    name = ""
    if handle <> "" then name = "Nobody else gets @" + handle + " for 90 days. "
    return ["Your name, bio, picture, friend code and friends are gone for good, here and on MetaSync. So are your messages on your server. Your friends keep their own copy."
        name + "Playlists you published stay in the catalog until you take them out in the web player."]
end function

function soNotNow() as string
    return "Nothing was shared. It needs a yes to the rules first."
end function

' the rules and the reasons in the server's words, invalid when it has none
function soRules(data as dynamic) as dynamic
    if rkType(data) <> "roAssociativeArray" then return invalid
    out = { version: hmIntOrDef(data.version, 0), title: hmStrOrNull(data.title), intro: hmStrOrNull(data.intro), rules: hmStringList(data.rules), outro: hmStrOrNull(data.outro)
        terms: hmStrOrNull(data.terms_url), noteMost: hmIntOrDef(data.note_max, 500), messagesMost: hmIntOrDef(data.messages_max, 10), reasons: [] }
    if left(out.terms, 8) = "https://" then out.terms = mid(out.terms, 9)
    if right(out.terms, 1) = "/" then out.terms = left(out.terms, len(out.terms) - 1)
    for each one in soList(data.reasons)
        if rkType(one) = "roAssociativeArray"
            id = hmStrOrNull(one.id)
            words = hmStrOrNull(one.words)
            if id <> "" and words <> "" then out.reasons.Push({ id: id, words: words })
        end if
    end for
    if out.version < 1 or out.reasons.Count() = 0 then return invalid
    return out
end function

' the messages a report can take along, the newest first: words the server has
function soReportable(messages as object) as object
    out = []
    for i = messages.Count() - 1 to 0 step -1
        one = messages[i]
        if one.n > 0 and one.kind = "text" and hmTrim(one.text) <> "" then out.Push(one)
    end for
    return out
end function

' ticked, or not any more. never more than fit in one report
function soTicked(picked as object, id as string, most as integer) as object
    out = []
    was = false
    for each one in picked
        if one = id then was = true else out.Push(one)
    end for
    if not was and out.Count() < most then out.Push(id)
    return out
end function

' where a report goes and what's in it
function soReport(o as object) as object
    said = { "reason": o.reason, "note": o.note }
    if o.about = "playlist"
        said["catalog_id"] = o.id
        return { path: "/api/playlist-catalog/report", body: FormatJson(said) }
    else if o.about = "messages"
        said["handle"] = o.handle
        said["ids"] = o.picked
        return { path: "/api/social/messages/report", body: FormatJson(said) }
    end if
    said["target_handle"] = o.handle
    return { path: "/api/social/report", body: FormatJson(said) }
end function

' ------------------------------------------------------------ when it didn't work

function soWhy(outcome as string, body as string) as string
    if outcome = "unreachable" then return "Your server didn't answer. Try again in a moment."
    said = ParseJSON(body)
    if rkType(said) = "roAssociativeArray"
        for each k in ["message", "error"]
            words = hmTrim(hmStrOrNull(said[k]))
            ' a name for a machine isn't shown
            if instr(1, words, " ") > 0
                words = ucase(left(words, 1)) + mid(words, 2)
                if instr(1, ".!?", right(words, 1)) = 0 then words = words + "."
                return words
            end if
        end for
    end if
    return "That didn't work. Try again in a moment."
end function
