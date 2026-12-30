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
    out = { configured: true, friends: [], household: [], incoming: [], outgoing: [], trouble: invalid }
    for each p in dpPeople()
        tie = p.tie
        if state.ties.DoesExist(p.handle) then tie = state.ties[p.handle]
        card = dpCard(state.lib, p, nowS)
        if tie = "friend" then out.friends.Push(card)
        if tie = "asks" then out.incoming.Push({ friendship_id: p.handle, profile: card })
        if tie = "asked" then out.outgoing.Push({ friendship_id: p.handle, profile: card })
        if tie = "you"
            card.friend_code = "SS-DEMQ-2345"
            out.profile = card
        end if
    end for
    return dsYes(out)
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
    p = dpFind(handle)
    if p = invalid then return dsNo()
    lib = state.lib
    turn = asc(left(handle, 1))
    card = dpCard(lib, p, nowS)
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
            out.Push({ key: e.key, handle: e.handle, name: e.name, owner_name: e.owner, server_name: e.server, description: e.about, genres: e.genres, mode: e.mode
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

' answering a friend works. what would need another server says so
function dpTold(state as object, path as string, said as dynamic) as object
    if rkType(said) <> "roAssociativeArray" then said = {}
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
