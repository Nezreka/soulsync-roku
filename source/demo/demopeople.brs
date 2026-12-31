' demopeople.brs: friends for "Try the demo", their pages and a playlist
' catalog. all of them are made up. what they play is the demo's own music, so
' every song on these pages can be played.

function dpPeople() as object
    return [
        { handle: "mara", name: "Mara Lindqvist", bio: "Piano before breakfast.", look: "midnight", accent: "green", color: "#1d6f5a", match: 87, album: 1, song: 2, tie: "friend" }
        { handle: "theo", name: "Theo Abara", bio: "Liner notes and long walks.", look: "paper", accent: "orange", color: "#8a4b2a", match: 58, album: 2, song: 1, tie: "friend", paused: true }
        { handle: "junovale", name: "Juno Vale", bio: "Old records, loud.", look: "sunset_vinyl", accent: "orange", color: "#c2410c", match: 64, album: 4, song: 2, tie: "friend" }
        { handle: "kitsune", name: "Kitsune", bio: "Awake at two.", look: "neon_nights", accent: "purple", color: "#7c3aed", match: 42, tie: "friend" }
        { handle: "ida", name: "Ida Brandt", bio: "", look: "clean_light", accent: "blue", color: "#1d4ed8", match: 71, tie: "asks" }
        { handle: "noor", name: "Noor", bio: "Keeps to herself.", look: "mono", accent: "", color: "#52525b", match: -1, tie: "none", quiet: true }
        { handle: "you", name: "You", bio: "This is your page. Friends see it as it is here.", look: "midnight", accent: "cyan", color: "#0e7490", match: -1, tie: "you" }
    ]
end function

function dpFind(handle as string) as dynamic
    for each p in dpPeople()
        if p.handle = handle then return p
    end for
    return invalid
end function

' the picture goes along in the answer, as from a real server
function dpFace(handle as string) as dynamic
    bytes = CreateObject("roByteArray")
    if bytes = invalid or not bytes.ReadFile("pkg:/images/demo/face_" + handle + ".webp") then return invalid
    return "data:image/webp;base64," + bytes.ToBase64String()
end function

function dpCover(album as object) as string
    return "/api/library/v2/artwork/album/" + album.id.toStr()
end function

function dpSong(lib as object, album as object, s as object) as object
    return { title: s.title, artist: s.artist, album: album.title, track_id: s.id, album_id: album.id, image_url: dpCover(album), duration_ms: s.seconds * 1000 }
end function

function dpCard(lib as object, p as object, nowS as longinteger) as object
    out = { handle: p.handle, display_name: p.name, bio: p.bio, avatar_color: p.color, avatar_data_url: dpFace(p.handle), template_id: p.look, accent: p.accent, enabled: true }
    if p.match >= 0 then out.taste_match = p.match
    if p.handle = "you" then out.you = true
    if p.album <> invalid and p.album <= lib.albums.Count()
        a = lib.albums[p.album - 1]
        s = a.songs[(p.song - 1) mod a.songs.Count()]
        out.presence = { track_title: s.title, artist_name: s.artist, album_name: a.title, paused: p.paused = true, updated_at: nowS, song: dpSong(lib, a, s) }
    end if
    return out
end function

function dpOverview(state as object, nowS as longinteger) as object
    out = { configured: true, friends: [], household: [], incoming: [], outgoing: [], blocked: [], trouble: invalid }
    for each p in dpPeople()
        tie = dpTie(state, p.handle)
        card = dpCard(state.lib, p, nowS)
        if tie = "friend" then out.friends.Push(card)
        if tie = "asks" then out.incoming.Push({ friendship_id: p.handle, profile: card })
        if tie = "asked" then out.outgoing.Push({ friendship_id: p.handle, profile: card })
        if tie = "blocked" then out.blocked.Push({ friendship_id: p.handle, profile: card })
        if tie = "you" and not state.gone then out.profile = dpMine(state, nowS)
    end for
    return dsYes(out)
end function

function dpTie(state as object, handle as string) as string
    if state.ties.DoesExist(handle) then return state.ties[handle]
    return dpFind(handle).tie
end function

' your page is deleted: nobody knows you, and nothing you wrote is left. the
' next one is a page like any new one
function dpGone(state as object) as object
    state.gone = true
    state.me = { friend_code: "SS-DEMS-4567" }
    state.talks = {}
    for each p in dpPeople()
        if p.tie <> "you"
            state.ties[p.handle] = "none"
            state.talks[p.handle] = []
        end if
    end for
    return dsYes({})
end function

' your own page with what was changed in here. gone when the app closes
function dpMine(state as object, nowS as longinteger) as object
    card = dpCard(state.lib, dpFind("you"), nowS)
    card.Append({ friend_code: "SS-DEMQ-2345", visibility: "code_only", show_now_playing: true, show_top_plays: true, show_playlists: true })
    card.Append(state.me)
    return card
end function

' whoever has the words in their name
function dpNamed(state as object, query as object, nowS as longinteger) as object
    found = []
    for each p in dpPeople()
        if dsFound(lcase(dcText(query["q"])), [p.name, p.handle]) then found.Push(dpCard(state.lib, p, nowS))
    end for
    return dsYes({ results: found })
end function

' everybody's plays are the same list from another place, so no two pages look alike
function dpSpan(lib as object, turn as integer, times as integer) as object
    songs = []
    for each a in lib.albums
        for each s in a.songs
            songs.Push(dpSong(lib, a, s))
        end for
    end for
    top = []
    plays = 0
    for i = 0 to 7
        if i < songs.Count()
            one = songs[(i * 5 + turn * 3) mod songs.Count()]
            one.play_count = (16 - i * 2) * times
            plays = plays + one.play_count
            top.Push(one)
        end if
    end for
    artists = []
    for i = 0 to lib.artists.Count() - 1
        who = lib.artists[(i + turn) mod lib.artists.Count()]
        artists.Push({ name: who.name, artist_id: who.id, image_url: "/api/library/v2/artwork/album/" + who.albums[0].id.toStr(), play_count: (60 - i * 9) * times })
    end for
    return { minutes: plays * 4.6, play_count: plays, unique_artists: artists.Count(), top_artists: artists, top_tracks: top
        top_genres: [{ name: "classical", share: 0.46 }, { name: "jazz", share: 0.31 }, { name: "ragtime", share: 0.14 }] }
end function

function dpView(state as object, handle as string, nowS as longinteger) as object
    mine = dpMine(state, nowS)
    if handle = mine.handle then handle = "you"
    p = dpFind(handle)
    if p = invalid then return dsNo()
    lib = state.lib
    turn = asc(left(handle, 1))
    card = dpCard(lib, p, nowS)
    if handle = "you" then card = mine
    out = { profile: card, shared: [], shared_genres: [], in_their_rotation: [], playlists: [] }
    if p.match >= 0 then out.taste_match = p.match
    if p.quiet = true or lib.albums.Count() = 0 then return dsYes(out)
    albums = []
    for i = 0 to lib.albums.Count() - 1
        a = lib.albums[(i + turn) mod lib.albums.Count()]
        albums.Push({ title: a.title, artist: a.artist, album_id: a.id, image_url: dpCover(a), play_count: 40 - i * 4 })
    end for
    card.stats_snapshot = { period_30d: dpSpan(lib, turn, 1), period_6m: dpSpan(lib, turn + 1, 5), top_albums: albums }
    if p.tie = "you"
        out.own = {}
    else
        for each who in card.stats_snapshot.period_30d.top_artists
            out.shared.Push({ name: who.name, artist_id: who.artist_id, image_url: who.image_url, mine: who.play_count - 11, theirs: who.play_count })
        end for
        out.shared_genres = ["classical", "jazz"]
    end if
    for each e in dpEntries(lib)
        if e.handle = handle then out.playlists.Push(e)
    end for
    return dsYes(out)
end function

function dpEntries(lib as object) as object
    out = []
    for each e in [
        { key: "demo-1", handle: "mara", name: "Night train", owner: "Mara Lindqvist", server: "Harbour House", about: "For when the last bus has gone.", genres: ["Classical", "Piano"], start: 0, mode: "mirror" }
        { key: "demo-2", handle: "junovale", name: "Seventy-eights", owner: "Juno Vale", server: "Vale Radio", about: "Crackle and all.", genres: ["Jazz", "Ragtime"], start: 3, mode: "mirror" }
        { key: "demo-3", handle: "theo", name: "Rainy Sunday", owner: "Theo Abara", server: "Abara", about: "", genres: ["Classical"], start: 1, mode: "stream" }
        { key: "demo-4", handle: "", name: "Slow mornings", owner: "Edda", server: "Little Attic", about: "Tea first.", genres: ["Piano"], start: 2, mode: "mirror" }
    ]
        if lib.albums.Count() > 0
            a = lib.albums[e.start mod lib.albums.Count()]
            songs = []
            for each s in a.songs
                songs.Push(dpSong(lib, a, s))
            end for
            out.Push({ key: e.key, catalog_id: "pl_" + e.key, handle: e.handle, name: e.name, owner_name: e.owner, server_name: e.server, description: e.about, genres: e.genres, mode: e.mode
                cover: dpCover(a), track_count: songs.Count(), artists: 1, artists_here: 1, share_url: "https://demo.invalid/s/" + e.key, tracks: songs })
        end if
    end for
    return out
end function

function dpSearch(lib as object, query as object) as object
    found = []
    genre = lcase(dcText(query["genre"]))
    for each e in dpEntries(lib)
        fits = genre = ""
        for each g in e.genres
            if lcase(g) = genre then fits = true
        end for
        if fits and dsFound(lcase(dcText(query["q"])), [e.name, e.owner_name, e.description]) and dcText(query["offset"]) <> "48" then found.Push(e)
    end for
    return dsYes({ configured: true, results: found, has_more: false })
end function

function dpWhole(lib as object, key as string) as object
    for each e in dpEntries(lib)
        if e.key = key
            have = []
            for each s in e.tracks
                have.Push(true)
            end for
            return dsYes({ entry: e, have: have })
        end if
    end for
    return dsNo()
end function

' ------------------------------------------------------------ messages

' what was written before you came. mine: by you
function dpWritten(state as object, nowS as longinteger) as object
    if state.talks <> invalid then return state.talks
    out = { mara: [], theo: [], junovale: [], kitsune: [] }
    for each one in [
        ["mara", true, 93600, "Your night train list is lovely. Where did you find the Satie?", "read"]
        ["mara", false, 93420, "A box of old recordings at the library. Half of them were in the wrong sleeves.", ""]
        ["mara", false, 93360, "I put two more on it this morning.", ""]
        ["mara", false, 1500, "Are you listening to it right now?", ""]
        ["theo", false, 266400, "Rainy Sunday is up. Tea first, then side one.", ""]
        ["theo", true, 265800, "Perfect timing, it hasn't stopped raining since Friday.", "delivered"]
    ]
        list = out[one[0]]
        msg = { id: one[0] + list.Count().toStr(), n: list.Count() + 1, mine: one[1], kind: "text", text: one[3], at: nowS - one[2], state: invalid, why_not: invalid, unread: not one[1] and one[2] < 3600 }
        if one[1] then msg.state = one[4]
        list.Push(msg)
    end for
    state.talks = out
    return out
end function

function dpUnread(state as object, nowS as longinteger, handle as string) as integer
    n = 0
    talks = dpWritten(state, nowS)
    for each who in talks
        if handle = "" or who = handle
            for each msg in talks[who]
                if msg.unread then n = n + 1
            end for
        end if
    end for
    return n
end function

function dpTalker(state as object, handle as string, nowS as longinteger) as object
    card = dpCard(state.lib, dpFind(handle), nowS)
    card.unread = dpUnread(state, nowS, handle)
    card.can = "yes"
    return card
end function

function dpTalks(state as object, nowS as longinteger) as object
    out = { state: state.standing.state, read_receipts: state.standing.read_receipts, text_max: 4000, unread: dpUnread(state, nowS, ""), conversations: [], friends: [] }
    if out.state = "off" then out.words = "Messages are off for you."
    talks = dpWritten(state, nowS)
    ' the newest first: whoever was written with last
    for each handle in ["mara", "theo", "junovale", "kitsune"]
        who = dpTalker(state, handle, nowS)
        list = talks[handle]
        if dpTie(state, handle) = "friend" then out.friends.Push(who)
        if list.Count() > 0
            who.last = list[list.Count() - 1]
            i = out.conversations.Count()
            out.conversations.Push(who)
            while i > 0 and out.conversations[i - 1].last.at < who.last.at
                out.conversations[i] = out.conversations[i - 1]
                i = i - 1
            end while
            out.conversations[i] = who
        end if
    end for
    return dsYes(out)
end function

function dpTalk(state as object, handle as string, nowS as longinteger) as object
    talks = dpWritten(state, nowS)
    if not talks.DoesExist(handle) then return dsNo()
    out = { state: state.standing.state, read_receipts: state.standing.read_receipts, text_max: 4000, person: dpTalker(state, handle, nowS), messages: talks[handle], more: false
        safety_code: "04417 92835 11870 56620 73391 20948 66105 38274 90513 47782 15036 82649" }
    if out.state = "off" then out.words = "Messages are off for you."
    return dsYes(out)
end function

' a message, read marks and the switches. nobody answers in here
function dpWrote(state as object, what as string, said as object, nowS as longinteger) as object
    talks = dpWritten(state, nowS)
    handle = dcText(said.handle)
    if what = "settings"
        if said.on = true then state.standing.state = "on"
        if said.on = false then state.standing.state = "off"
        if said.read_receipts <> invalid then state.standing.read_receipts = said.read_receipts = true
        return dsYes({ state: state.standing.state })
    end if
    if not talks.DoesExist(handle) then return dsNo()
    list = talks[handle]
    if what = "send"
        msg = { id: dcText(said.id), n: list.Count() + 1, mine: true, kind: "text", text: dcText(said.text), at: nowS, state: "sent", why_not: invalid, unread: false }
        list.Push(msg)
        return dsYes({ message: msg })
    else if what = "read"
        for each msg in list
            msg.unread = false
        end for
    else if what = "clear"
        list.Clear()
    end if
    return dsYes({})
end function

' the same words a real server has
function dpRules(state as object) as object
    return dsYes({ accepted: state.agreed, version: 1, title: "Before you share", terms_url: "https://ssync.net/terms/", note_max: 500, messages_max: 10
        intro: "Your profile, your playlists and your messages reach people on other servers. Going on means you agree to these rules."
        rules: ["Be kind. No harassment, no threats, no hate.", "Nothing sexual, nothing violent, and nothing that harms a child.", "Be yourself. Don't pretend to be somebody else, and no spam or scams.", "Only share what's yours to share."]
        outro: "You can report or block anybody. The people who run MetaSync read every report, and breaking the rules can cost you your profile or your playlist."
        reasons: [
            { id: "spam", words: "Spam or a scam" }
            { id: "harassment", words: "Harassment or threats" }
            { id: "hate", words: "Hate" }
            { id: "sexual", words: "Sexual content" }
            { id: "violence", words: "Violence" }
            { id: "child_safety", words: "Harms a child" }
            { id: "impersonation", words: "Pretends to be somebody else" }
            { id: "copyright", words: "It isn't theirs to share" }
            { id: "other", words: "Something else" }
        ] })
end function

' answering a friend works, writing to one and your own page too. what would
' need another server says so
function dpTold(state as object, path as string, said as dynamic, nowS as longinteger) as object
    if rkType(said) <> "roAssociativeArray" then said = {}
    if path = "/api/social/rules/accept"
        state.agreed = true
        return dsYes({})
    end if
    if right(path, 7) = "/report" then return dsYes({})
    if not state.agreed and (path = "/api/social/profile/save" or path = "/api/social/friends/request" or path = "/api/social/messages/send")
        return { code: 409, data: { success: false, code: "rules", message: "Sharing has a few rules to agree to first." } }
    end if
    if path = "/api/social/friends/block" and dpFind(dcText(said.target_handle)) <> invalid
        state.ties[said.target_handle] = "blocked"
        return dsYes({})
    end if
    if left(path, 21) = "/api/social/messages/" then return dpWrote(state, mid(path, 22), said, nowS)
    if path = "/api/social/profile/save"
        for each k in ["enabled", "handle", "display_name", "bio", "avatar_data_url", "avatar_color", "template_id", "accent", "visibility", "show_now_playing", "show_top_plays", "show_playlists"]
            if said.DoesExist(k) then state.me[k] = said[k]
        end for
        state.gone = false
        return dsYes({ sent: true, profile: dpMine(state, nowS) })
    end if
    if path = "/api/social/profile/delete" then return dpGone(state)
    if path = "/api/social/profile/rotate-code"
        state.me.friend_code = "SS-DEMR-6789"
        return dsYes({})
    end if
    if path = "/api/social/friends/respond" and dpFind(dcText(said.friendship_id)) <> invalid
        state.ties[said.friendship_id] = "none"
        if said.action = "accept" then state.ties[said.friendship_id] = "friend"
        return dsYes({})
    end if
    if path = "/api/social/friends/request" and dpFind(dcText(said.target_handle)) <> invalid
        state.ties[said.target_handle] = "asked"
        return dsYes({})
    end if
    if path = "/api/social/friends/remove"
        who = dcText(said.target_handle)
        if who = "" then who = dcText(said.friendship_id)
        if dpFind(who) <> invalid
            state.ties[who] = "none"
            return dsYes({})
        end if
    end if
    return { code: 409, data: { success: false, error: "That needs a server of your own. The demo only shows it." } }
end function
