' test_social.brs: friends, their pages, the playlist catalog and what comes
' from other servers (sociallogic.brs), and its place in the sidebar.
'
' Run from the harness directory:
'   ./run.sh ~/workspace/soulsync-roku/source/connect/codecs.brs \
'            ~/workspace/soulsync-roku/source/connect/iplabel.brs \
'            ~/workspace/soulsync-roku/source/connect/vault.brs \
'            ~/workspace/soulsync-roku/source/player/nodeutil.brs \
'            ~/workspace/soulsync-roku/source/player/homelogic.brs \
'            ~/workspace/soulsync-roku/source/player/listeninglogic.brs \
'            ~/workspace/soulsync-roku/source/player/musiclogic.brs \
'            ~/workspace/soulsync-roku/source/player/videologic.brs \
'            ~/workspace/soulsync-roku/source/player/sidebarlogic.brs \
'            ~/workspace/soulsync-roku/source/player/utilitylogic.brs \
'            ~/workspace/soulsync-roku/source/player/missinglogic.brs \
'            ~/workspace/soulsync-roku/source/player/playerlogic.brs \
'            ~/workspace/soulsync-roku/source/player/sociallogic.brs \
'            ~/workspace/soulsync-roku/tests/test_social.brs

sub check(st as object, name as string, ok as boolean)
    if ok
        st.pass = st.pass + 1
        print "PASS  "; name
    else
        st.fail = st.fail + 1
        print "FAIL  "; name
    end if
end sub

function handles(people as object) as string
    out = ""
    for each p in people
        out = out + p.handle + " "
    end for
    return out
end function

function ids(rows as object) as string
    out = ""
    for each r in rows
        if r.id <> "" then out = out + r.id + " "
    end for
    return out
end function

sub main()
    st = { pass: 0, fail: 0 }
    q = chr(34)

    check(st, "the server says it's there", soOpen({ settings: {}, server: { name: "x", social: true } }))
    check(st, "an older server says nothing", not soOpen({ settings: {}, server: { name: "x" } }) and not soOpen(invalid) and not soOpen({}))
    rows = ids(sbBuildModel({ hasProfile: true, social: true }).rows)
    check(st, "after watching now in the sidebar", instr(1, rows, "/player/watching /player/social ") > 0)
    check(st, "and not there without it", instr(1, ids(sbBuildModel({ hasProfile: true }).rows), "social") = 0)
    check(st, "a profile can hide it", instr(1, ids(sbBuildModel({ hasProfile: true, social: true, hiddenSet: { "/player/social": true } }).rows), "social") = 0)
    check(st, "gone with music", instr(1, ids(sbBuildModel({ hasProfile: true, social: true, sidesOff: { music: true } }).rows), "social") = 0)
    check(st, "not for a guest", instr(1, ids(sbBuildModel({ hasProfile: true, social: true, isGuest: true }).rows), "social") = 0)
    check(st, "gone at a friend's place", instr(1, ids(sbBuildModel({ hasProfile: true, social: true, visit: { name: "Bo", home: "Mine", movies: true, tv: true, music: true } }).rows), "social") = 0)
    lit = false
    for each r in sbBuildModel({ hasProfile: true, social: true, current: { dest: "Social", id: "", mediaType: "" } }).rows
        if r.id = "/player/social" and r.selected and r.dest = "Social" and r.badge = 0 then lit = true
    end for
    check(st, "lit on its own page", lit)

    now = 1766900000&
    check(st, "a time in text", soWhen("2025-12-28T05:33:20Z") = now)
    check(st, "with an hour of its own", soWhen("2025-12-28T07:33:20.123456+02:00") = now and soWhen("2025-12-28T05:33:20.123+00:00") = now)
    check(st, "in seconds and in milliseconds", soWhen(1766900000&) = now and soWhen(1766900000000&) = now)
    check(st, "to the second", soWhen(ParseJson("{""a"":1798633451}").a) = 1798633451& and soWhen(1798633451&) = 1798633451& and soWhen(1798633451999&) = 1798633451&)
    check(st, "no time", soWhen(invalid) = 0 and soWhen("soon") = 0)
    on = { track_title: "Low Tide", artist_name: "Ada", paused: false, updated_at: "2025-12-28T05:33:20Z" }
    check(st, "what they play", soPlays(soPresence(on, now + 60)) = "Low Tide · Ada")
    check(st, "old news is none", soPresence(on, now + 301) = invalid and soPresence(on, now - 151) = invalid and soPresence({ track_title: "", updated_at: now }, now) = invalid)

    p = soPerson({ handle: "mara", display_name: " ", avatar_data_url: "https://evil.example/x.png", avatar_color: "url(x)", taste_match: 87.4 }, now)
    check(st, "no name: the handle", p.name = "@mara")
    check(st, "an address is never loaded", p.face = "" and p.color = "0x3B4252FF")
    check(st, "a picture of ours is", soPerson({ handle: "a", avatar_data_url: "tmp:/face_1.webp", avatar_color: "#1d6f5a" }, now).face = "tmp:/face_1.webp" and soColor("#1d6f5a") = "0x1D6F5AFF")
    check(st, "how close", soMatch(p.match) = "87% match" and soMatch(-1) = "" and soMatch(0.2) = "1% match" and soMatch(180) = "100% match")

    ov = soOverview({
        configured: true, profile: { handle: "you", enabled: true, friend_code: "SS-7KQ2-M9XD" }, household: [{ handle: "sam" }]
        friends: [{ handle: "a" }, { handle: "b", presence: { track_title: "x", paused: true, updated_at: now } }, { handle: "c", presence: { track_title: "y", updated_at: now } }, { display_name: "nobody" }]
        incoming: [{ friendship_id: 7, profile: { handle: "noor" } }, { friendship_id: 8, profile: {} }], outgoing: [{ friendship_id: "f2", profile: { handle: "orla" } }], trouble: invalid
    }, now)
    check(st, "who plays something first", handles(ov.friends) = "c b a ")
    check(st, "your code and your page", ov.mine and ov.code = "SS-7KQ2-M9XD")
    check(st, "what they are to you", soTie(ov, "you") = "you" and soTie(ov, "sam") = "house" and soTie(ov, "a") = "friend" and soTie(ov, "orla") = "asked" and soTie(ov, "noor") = "asks" and soTie(ov, "x") = "none" and soTie(invalid, "a") = "none")
    check(st, "the request to answer", soAskId(ov, "noor") = "7" and soAskId(ov, "a") = "" and ov.asks.Count() = 1)
    check(st, "no page of your own yet", not soOverview({ configured: true, profile: invalid }, now).mine and soOverview(invalid, now) = invalid)

    good = true
    for each typed in ["SS-7KQ2-M9XD", "ss-7kq2-m9xd", " ss 7kq2 m9xd ", "SS7KQ2M9XD"]
        if soCode(typed) <> "SS-7KQ2-M9XD" then good = false
    end for
    check(st, "a code however it was typed", good)
    check(st, "a name to look for", soName(" @mara ") = "mara" and soName("Juno Vale") = "Juno Vale" and soPeoplePath("juno & vale") = "/api/social/search?q=juno%20%26%20vale")
    people = [{ name: "Juno Vale", handle: "a" }, { name: "Juno", handle: "b" }, { name: " juno vale", handle: "c" }]
    check(st, "somebody by exactly that name", handles(soNamed(people, "Juno Vale")) = "a c ")
    lists = [{ owner: "Juno Vale", key: "1" }, { owner: "Theo", key: "2" }, { owner: "juno vale ", key: "3" }]
    by = soBy(lists, "Juno Vale")
    check(st, "only what they published", by.Count() = 2 and by[0].key = "1" and by[1].key = "3")
    check(st, "not a code", soCode("mara") = "" and soCode("sssssssss") = "" and soCode("SS-7KQ2") = "" and soCode("SS-7KQ0-M9XD") = "")

    page = soPage({
        profile: { handle: "mara", display_name: "Mara", stats_snapshot: { period_30d: { minutes: 1807, play_count: 428, unique_artists: 47, top_artists: [], top_tracks: [] }
            period_6m: { minutes: 90, play_count: 1, unique_artists: 1, top_artists: [{ name: "Ada", play_count: 3, artist_id: 4 }, { play_count: 2 }], top_tracks: [{ title: "One", artist: "Ada", track_id: 9, album_id: 2, duration_ms: 1000 }], top_genres: [{ name: "dub", share: 0.314 }] }
            top_albums: [{ title: "Low", artist: "Ada", album_id: 5 }] } }
        taste_match: 64, shared: [{ name: "Ada", mine: 3, theirs: 9 }], shared_genres: ["dub"], playlists: [{ key: "k", name: "Mix" }]
    }, now)
    check(st, "a page", page.person.match = 64 and page.shared[0].theirs = 9 and page.playlists.Count() = 1 and page.albums[0].id = 5 and not page.own)
    check(st, "only the time with something in it", page.spans.Count() = 1 and page.spans[0].label = "Last 6 months" and page.spans[0].artists.Count() = 1)
    check(st, "its numbers", soNumbers(page.spans[0]) = "1 play · 2 hours · 1 artist" and soNumbers(invalid) = "")
    check(st, "its genres", soGenreLine(page.spans[0].genres) = "dub 31%")
    check(st, "one that keeps its plays", not soPage({ profile: { handle: "noor" } }, now).plays and soPage({}, now) = invalid)

    readable = ""
    for each look in ["midnight", "sunset_vinyl", "clean_light", "neon_nights", "paper", "mono", "from_next_year"]
        for each accent in ["", "green", "purple", "blue", "cyan", "orange", "pink", "red", "yellow", "white", "none of these"]
            d = soDress(look, accent)
            if soContrast(mid(d.ink, 3, 6), mid(d.card, 3, 6)) < 7 or soContrast(mid(d.onAccent, 3, 6), mid(d.accent, 3, 6)) < 4.5 then readable = readable + look + "/" + accent + " "
        end for
    end for
    check(st, "every look can be read: " + readable, readable = "")
    check(st, "a look nobody knows, and mono", soDress("from_next_year", "").id = "midnight" and soDress("mono", "red").accent = "0xFFFFFFFF")

    e = soEntry({ key: "k", name: "Lamplight", mode: "mirror", artists: 18, artists_here: 14, share_url: "https://b.invalid/s/1", genres: ["dub"] })
    check(st, "nothing to you yet", soYours(e) = "" and soFits(e) = "14 of 18 artists here" and e.playlistId = -1)
    mirrored = soEntry({ key: "k", name: "x", mode: "mirror", follow: { id: 4, mode: "mirror", playlist_id: 12 } })
    check(st, "mirrored", soYours(mirrored) = "Mirrored" and mirrored.playlistId = 12 and mirrored.followId = -1)
    streamed = soEntry({ key: "k", name: "x", mode: "stream", follow: { id: 5, mode: "stream" } })
    check(st, "followed", soYours(streamed) = "Following" and streamed.followId = 5)
    check(st, "your own", soYours(soEntry({ key: "k", name: "x", playlist_id: 3, from_here: true })) = "Yours" and soYours(soEntry({ key: "k", name: "x", from_here: true })) = "From this server")
    check(st, "all of them", soFits(soEntry({ key: "k", name: "x", artists: 3, artists_here: 3 })) = "All 3 artists here" and soFits(soEntry({ key: "k", name: "x" })) = "")
    check(st, "the same one twice, and one without a name", soEntries([{ key: "a", name: "x" }, { key: "a", name: "x" }, { key: "b" }, 5]).Count() = 1)
    found = soEntries([{ key: "a", name: "x", genres: ["Pop", "Rock"] }, { key: "b", name: "y", genres: ["rock"] }])
    check(st, "the common ones first", hmJoinParts(soGenres(found, "Jazz"), ",") = "Jazz,Rock,Pop" and hmJoinParts(soGenres(found, "rock"), ",") = "Rock,Pop")
    check(st, "asked for", soCatalogPath("night & day", "R&B", 48) = "/api/playlist-catalog/search?q=night%20%26%20day&limit=48&offset=48&genre=R%26B")
    check(st, "why it's empty", instr(1, soCatalogNote("success", { results: [], error: "no_catalog" }, ""), "needs an update") > 0 and soCatalogNote("success", { results: [{}] }, "") = "" and instr(1, soCatalogNote("success", { results: [] }, "dub"), "dub") > 0 and instr(1, soCatalogNote("success", { configured: false }, ""), "connected") > 0 and instr(1, soCatalogNote("unreachable", invalid, ""), "didn't answer") > 0)
    whole = soWhole({ entry: { key: "k", name: "x", tracks: [{ title: "a" }, { title: "b" }] }, have: [true, false] })
    check(st, "whole", whole.haveCount = 1 and whole.entry.tracks.Count() = 2 and soWhole({ entry: {} }) = invalid)
    said = ParseJSON(soLinkBody("https://b.invalid/s/1"))
    check(st, "a link out of the catalog says so", said.url = "https://b.invalid/s/1" and said.from_catalog = true)

    follows = soFollows({ follows: [{ id: 4, name: "Sunday", mode: "mirror", origin: "https://harbour.invalid/", playlist_id: 12, state: "ok", track_count: 31 }, { id: 5, name: "Dub", mode: "stream", origin: "https://j.invalid", state: "unreachable", track_count: 1 }, {}] })
    check(st, "what you follow", follows.Count() = 2 and follows[0].host = "harbour.invalid" and soFollowLine(follows[0]) = "Mirrored · 31 songs" and soFollowLine(follows[1]) = "Can't reach that server")
    theirs = soFollowPage({ follow: { id: 5, name: "Dub", mode: "stream" }, songs: [{ id: 7, title: "One", artist: "Ada", duration_ms: 9000 }, { id: invalid, title: "Gone" }, { id: 8, title: "" }] })
    plays = soTheirsAll("http://h", theirs, "/art/1")
    check(st, "only what they can play", theirs.songs.Count() = 2 and plays.Count() = 1)
    check(st, "through your own server", plays[0].streamUrl = "http://h/api/playlist-follows/5/songs/7/sound" and plays[0].artwork = "http://h/art/1")
    norm = pbNormalizePlayable(plays[0])
    check(st, "no play of yours", norm.missing and norm.streamUrl <> "" and mzLine(norm) = "Ada")
    hit = mzKnown({}, norm, 5&)
    check(st, "it's not looked for, its address is there", hit <> invalid and hit.url = norm.streamUrl and not hit.clip)
    check(st, "one that isn't here still is", mzKnown({}, pbNormalizePlayable(mzItem({ title: "a", artist: "b", durationMs: 0&, album: "" }, "")), 5&) = invalid)
    check(st, "asked as this roku", pbNeedsSignIn("http://h", norm.streamUrl) and not pbNeedsSignIn("http://h", "https://other.example/api/playlist-follows/5"))

    check(st, "the server's words", soWhy("http_error", "{" + q + "error" + q + ":" + q + "claimed" + q + "," + q + "message" + q + ":" + q + "another server follows this link" + q + "}") = "Another server follows this link.")
    check(st, "never a name for a machine", soWhy("http_error", "{" + q + "error" + q + ":" + q + "invalid_handle" + q + "}") = "That didn't work. Try again in a moment." and soWhy("http_error", "<html>") = "That didn't work. Try again in a moment.")

    ' your own page
    none = soOwn(invalid)
    check(st, "a new page wants to be seen", none.isNew and none.enabled and none.visibility = "code_only" and not none.playing and none.most and none.lists)
    own = soOwn({ enabled: true, handle: "robin", display_name: "Robin", bio: "hi", avatar_data_url: "tmp:/face_1.webp", avatar_color: "#0090FF", template_id: "from_next_year", accent: invalid, visibility: "everyone", show_now_playing: true, show_top_plays: false, friend_code: "SS-7KQ2-M9XD" })
    check(st, "as the server has it", own.playing and not own.most and own.lists and own.face = "tmp:/face_1.webp" and own.color = "#0090ff" and own.code = "SS-7KQ2-M9XD" and not own.isNew)
    check(st, "what nobody here knows is the default", own.look = "midnight" and own.visibility = "code_only" and own.accent = "")
    check(st, "never an address as a picture", soOwn({ avatar_data_url: "https://evil.example/x.png" }).face = "")
    other = {}
    other.Append(own)
    check(st, "nothing changed", soSame(own, other))
    other.look = "paper"
    check(st, "a look did", not soSame(own, other))
    sent = soOwnBody(other, own)
    check(st, "the picture isn't sent, it only is a file here", not sent.DoesExist("avatar_data_url") and sent["template_id"] = "paper" and sent["visibility"] = "code_only" and sent["show_top_plays"] = false)
    other.face = ""
    gone = soOwnBody(other, own)
    check(st, "unless it goes", gone.DoesExist("avatar_data_url") and gone["avatar_data_url"] = "")
    good = true
    for each h in ["abc", "a.b-c_d", "0x9", "abcdefghijklmnopqrstuvwx"]
        other.handle = h
        if soOwnProblem(other) <> "" then good = false
    end for
    for each h in ["", "ab", "abcdefghijklmnopqrstuvwxy", ".robin", "robin.", "ro bin", "ro/bin", "ro..bin", "ro--bin", "Robin"]
        other.handle = h
        if soOwnProblem(other) = "" then good = false
    end for
    check(st, "what a handle may be", good and soHandle(" @Robin ") = "robin")
    other.name = " "
    check(st, "a page needs a name", soOwnProblem(other) = "Your page needs a name.")
    check(st, "who finds you goes round", soSeenAfter("public") = "code_only" and soSeenAfter("friends_only") = "public")
    check(st, "how saving went", soSaved({ sent: true }, true) = "Saved." and instr(1, soSaved({ sent: true }, false), "shared") > 0 and instr(1, soSaved({ sent: false, code: "metasync_not_configured" }, true), "house") > 0 and instr(1, soSaved({ sent: false }, true), "once a day") > 0)
    looks = 0
    for each l in soLooks()
        if soDress(l.id, "").id = l.id then looks = looks + 1
    end for
    check(st, "every look that's offered is one", looks = 6)

    ' messages
    raw = { state: "on", words: invalid, read_receipts: false, text_max: 4000, unread: 2, conversations: [{ handle: "mara", display_name: "Mara", unread: 2, last: { id: "a", n: 5, mine: false, kind: "text", text: "two" + chr(10) + "lines", at: now } }], friends: [{ handle: "mara" }, { handle: "theo", display_name: "Theo", why_not: "They haven't turned messages on." }] }
    ts = soTalks(raw, now)
    check(st, "who you write with", ts.writes and ts.unread = 2 and not ts.receipts and ts.talks.Count() = 1 and soUnder(ts.talks[0]) = "two lines")
    check(st, "and who you haven't yet", ts.friends.Count() = 1 and soUnder(ts.friends[0]) = "They haven't turned messages on.")
    check(st, "no answer is none", soTalks(invalid, now) = invalid and soTalk({}, now) = invalid)
    tk = soTalk({ state: "off", words: "Messages are off for you.", person: { handle: "mara" }, messages: [{ id: "x", n: 1, mine: true, kind: "poll", text: "zzz", state: "read", at: now }, { n: 2 }] }, now)
    check(st, "off: nothing can be written", not tk.writes and tk.why = "Messages are off for you." and tk.messages.Count() = 1 and instr(1, tk.messages[0].text, "newer") > 0)
    a = { id: "a", n: 1, mine: false, text: "1", at: now - 90000, unread: false, state: "", why: "" }
    b = { id: "b", n: 2, mine: false, text: "2", at: now - 120, unread: false, state: "", why: "" }
    c = { id: "c", n: 3, mine: true, text: "3", at: now - 60, unread: false, state: "sent", why: "" }
    c2 = { id: "c", n: 3, mine: true, text: "3", at: now - 60, unread: false, state: "read", why: "" }
    w = { id: "w", n: 0, mine: true, text: "4", at: now, unread: false, state: "sending", why: "" }
    all = soTogether([w, c, a], [b, c2])
    line = ""
    for each one in all
        line = line + one.id + one.state + " "
    end for
    check(st, "in their order, the newer answer wins, what's on its way is last", line = "a b cread wsending ")
    check(st, "the first and the last of them", soNewest(all) = 3 and soOldest(all) = 1 and soOldest([w]) = 0)
    drawn = ""
    for each l in soLines(all, 2, now - 90&, now)
        drawn = drawn + l.kind
        if l.kind = "said"
            drawn = drawn + l.msg.id
            if l.last then drawn = drawn + "."
        end if
        drawn = drawn + " "
    end for
    check(st, "days, what's new, a changed key", drawn = "day saida. day new saidb. key saidc saidw. ")
    check(st, "how far it got", soState(c) = "Sent" and soState(c2) = "Read" and soState(a) = "" and instr(1, soState({ mine: true, state: "failed", why: "They aren't your friend." }), "aren't your friend. Press OK") > 0)
    check(st, "days in words", soDay(now, now) = "Today" and soDay(now - 86400, now) = "Yesterday" and instr(1, soDay(now - 86400& * 400, now), ", 20") > 0)
    ' the harness' clock is this pc's own: the day has to fit it, not a fixed one
    d3 = CreateObject("roDateTime")
    d3.FromSeconds(1766900000 - 3 * 86400)
    d3.ToLocalTime()
    check(st, "with its weekday", left(soDay(now - 3 * 86400, now), 3) = left(d3.GetWeekday(), 3) and instr(1, soDay(now - 3 * 86400, now), " " + d3.GetDayOfMonth().toStr()) > 0)
    noon = 1766900000& - 1766900000& mod 86400&
    local = soLocal(noon)
    check(st, "the clock both ways", soClock(noon, true) = right("0" + local.hour.toStr(), 2) + ":" + right("0" + local.minute.toStr(), 2) and (right(soClock(noon, false), 2) = "AM" or right(soClock(noon, false), 2) = "PM"))

    em = []
    for each one in [[&hD83C, &hDF19], [&h2764, &hFE0F], [&hD83D, &hDE02], [&hD83D, &hDC4D, &hD83C, &hDFFD], [&hD83D, &hDC68, &h200D, &hD83D, &hDCBB], [&hD83C, &hDDE9, &hD83C, &hDDEA], [&h30B7]]
        word = ""
        for each unit in one
            word = word + chr(unit)
        end for
        em.Push(word)
    end for
    check(st, "emoji in words", soPlain(em[0]) = "(moon)" and soPlain("so good" + em[1] + "really") = "so good (heart) really" and soPlain(em[2] + em[2] + em[2] + "!") = "(laughing)!")
    check(st, "tones and joined ones count once", soPlain(em[3]) = "(thumbs up)" and soPlain(em[4]) = "(emoji)" and soPlain(em[5]) = "(flag)")
    check(st, "other letters stay", soPlain(em[6] + " ok") = em[6] + " ok" and soPlain("plain") = "plain")

    first = FormatJson({ "code": "rules", "message": "Sharing has a few rules to agree to first." })
    check(st, "the rules are what's missing", soRulesFirst(409, first))
    check(st, "any other no isn't", not soRulesFirst(409, FormatJson({ "code": "handle_taken" })) and not soRulesFirst(503, first) and not soRulesFirst(409, "<html>") and not soRulesFirst(409, ""))
    r = soRules({ version: 2, title: "T", intro: "I", rules: ["one", "two"], outro: "O", terms_url: "https://ssync.net/terms/", reasons: [{ id: "spam", words: "Spam" }, { id: "x" }, 4], note_max: 400, messages_max: 3 })
    check(st, "the rules in the server's words", r.version = 2 and r.rules.Count() = 2 and r.terms = "ssync.net/terms" and r.reasons.Count() = 1 and r.noteMost = 400 and r.messagesMost = 3)
    check(st, "a server without any", soRules(invalid) = invalid and soRules({ success: true }) = invalid)
    can = soReportable([soMsg({ id: "a", n: 1, kind: "text", text: "first" }), soMsg({ id: "b", n: 2, kind: "sticker" }), soMsg({ id: "c", n: 3, kind: "text", text: " " }), soMsg({ id: "d", n: 4, kind: "text", text: "last", mine: true }), soMsg({ id: "e", n: 0, kind: "text", text: "on its way" })])
    check(st, "the newest first, only words the server has", can.Count() = 2 and can[0].id = "d" and can[1].id = "a")
    two = soTicked(soTicked([], "a", 2), "b", 2)
    check(st, "ticked, full, and taken back", two.Count() = 2 and soTicked(two, "c", 2).Count() = 2 and soTicked(two, "a", 2).Count() = 1 and soTicked(two, "a", 2)[0] = "b")
    o = { about: "messages", handle: "ada", id: "pl_1", picked: ["a", "b"], reason: "spam", note: "n" }
    what = soReport(o)
    said = ParseJson(what.body)
    check(st, "messages go to their own route", what.path = "/api/social/messages/report" and said.handle = "ada" and said.ids.Count() = 2 and said.reason = "spam" and said.note = "n")
    o.about = "playlist"
    what = soReport(o)
    said = ParseJson(what.body)
    check(st, "a playlist by the catalog's name for it", what.path = "/api/playlist-catalog/report" and said.catalog_id = "pl_1" and not said.DoesExist("ids"))
    o.about = "person"
    what = soReport(o)
    check(st, "a person by the handle", what.path = "/api/social/report" and ParseJson(what.body).target_handle = "ada")
    gone = soOverview({ blocked: [{ friendship_id: "7", profile: { handle: "bo" } }], outgoing: [{ friendship_id: "8", profile: { handle: "bo" } }] }, now)
    check(st, "somebody you blocked", soTie(gone, "bo") = "blocked" and soBlockId(gone, "bo") = "7" and soBlockId(gone, "x") = "" and soBlockId(invalid, "bo") = "")
    check(st, "the catalog's own name comes along", soEntry({ key: "k", name: "n", catalog_id: "pl_9" }).catalogId = "pl_9" and soEntry({ key: "k", name: "n" }).catalogId = "")

    bye = soGoneWords("ada")
    check(st, "what goes with your page", bye.Count() = 2 and instr(1, bye[1], "@ada for 90 days") > 0 and instr(1, soGoneWords("")[1], "Playlists") = 1)

    print "TOTAL "; st.pass; " passed, "; st.fail; " failed"
end sub
