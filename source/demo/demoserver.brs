' demoserver.brs: what the server inside "Try the demo" answers. pure: no
' sockets here (components/tasks/DemoServerTask.brs has those). what it
' doesn't know is a 404, as from an older SoulSync, and the app copes.

' the library, and what changes while somebody tries it: how far a film was
' watched, what's been seen, what's on the watchlist. gone when the app closes
function dsFresh(lib as object) as object
    return { lib: lib, places: {}, order: [], seen: {}, list: {}, ties: {}, me: {}, gone: false, talks: invalid, standing: { state: "on", read_receipts: true }, agreed: false }
end function

' one request, or invalid while it isn't all there yet
function dsParse(text as string) as dynamic
    nl = chr(13) + chr(10)
    headEnd = instr(1, text, nl + nl)
    if headEnd = 0 then return invalid
    head = left(text, headEnd - 1)
    body = mid(text, headEnd + 4)
    lines = head.split(nl)
    first = lines[0].split(" ")
    if first.Count() < 2 then return invalid
    for each line in lines
        if lcase(left(line, 15)) = "content-length:"
            ' counted in bytes: a title with an accent is longer than its letters
            if cxBytesFromAscii(body).Count() < val(mid(line, 16).trim(), 10) then return invalid
        end if
    end for
    path = first[1]
    query = {}
    q = instr(1, path, "?")
    if q > 0
        for each pair in mid(path, q + 1).split("&")
            eq = instr(1, pair, "=")
            if eq > 0 then query[left(pair, eq - 1)] = mid(pair, eq + 1).DecodeUriComponent()
        end for
        path = left(path, q - 1)
    end if
    return { method: ucase(first[0]), path: path, query: query, body: body }
end function

function dsWord(code as integer) as string
    if code = 200 then return "OK"
    return "Not Found"
end function

function dsNo() as object
    return { code: 404, data: { success: false, error: "not in the demo" } }
end function

function dsYes(data as object) as object
    data.success = true
    return { code: 200, data: data }
end function

function dsPicture(url as string) as object
    if url = "" then return dsNo()
    return { code: 200, picture: url }
end function

' the last part of a path, as a number: /api/video/detail/movie/3
function dsTail(path as string, before as string) as integer
    if left(path, len(before)) <> before then return 0
    return val(mid(path, len(before) + 1), 10)
end function

function dsFilm(lib as object, id as integer) as dynamic
    if id < 1 or id > lib.films.Count() then return invalid
    return lib.films[id - 1]
end function

function dsShow(lib as object, id as integer) as dynamic
    if id < 1 or id > lib.shows.Count() then return invalid
    return lib.shows[id - 1]
end function

function dsEpisode(lib as object, id as integer) as dynamic
    for each s in lib.shows
        for each e in s.episodes
            if e.id = id then return e
        end for
    end for
    return invalid
end function

function dsAnswer(state as object, ask as object) as object
    path = ask.path
    lib = state.lib
    if ask.method <> "GET" and ask.method <> "HEAD" then return dsTold(state, ask)

    if path = "/api/player/video-catalog" then return dsCatalog(state)
    if path = "/api/player/settings" then return dsYes({ settings: {}, server: {
        name: "SoulSync demo", sidebar_order: [], sidebar_hidden: dsHidden(), social: lib.albums.Count() > 0 } })
    if path = "/api/devices/me" then return dsYes({ device: { id: 1, name: "Demo" }, profile: { id: 1, name: "Demo", guest: false }, server: { name: "SoulSync demo" } })
    if path = "/api/devices/me/switch-profiles" or path = "/api/devices/me/profiles" then return dsYes({ profiles: [{ id: 1, name: "Demo", current: true }] })
    if path = "/api/sides"
        off = { on: false }
        return dsYes({ sides: { music: { on: lib.albums.Count() > 0 }, video: { on: true }, audiobooks: off, podcasts: off, games: off } })
    end if
    if path = "/api/player/home-layout" then return dsYes({ scope: invalid, catalog: { version: 1, rows: [] }, layout: { version: 1, billboard: true, rows: [
        { id: "continue", style: "wide", on: true }
        { id: "recent-movies", style: "standard", on: true }
        { id: "recent-shows", style: "standard", on: true }
        { id: "recent-music", style: "standard", on: true }
        { id: "collections", style: "standard", on: true }
    ] } })
    if path = "/api/player/continue" then return dsContinue(state)
    if path = "/api/player/music-channels" then return dsStations(lib)
    if path = "/api/player/music/dj" then return dsYes({ queue_max: 8, modes: dsDjWays() })
    if left(path, 21) = "/api/player/music/dj/" then return dsDj(lib, mid(path, 22), ask.query)
    if path = "/api/player/watchlist" then return dsList(state)
    if path = "/api/player/guide/schedule" then return dsGuide(lib, ask.query)
    if path = "/api/player/guide/favorites" then return dsYes({ favorites: [] })
    if path = "/api/live/channels" then return dsYes({ channels: [] })
    if path = "/api/live/programs" then return dsYes({ programs: [] })
    if path = "/api/player/collections" then return dsShelves(lib)
    if left(path, 24) = "/api/player/collections/"
        id = dsTail(path, "/api/player/collections/")
        for each s in lib.shelves
            if s.id = id then return dsPicture(lib.films[s.members[0] - 1].art)
        end for
        return dsNo()
    end if
    if left(path, 24) = "/api/video/detail/movie/"
        film = dsFilm(lib, dsTail(path, "/api/video/detail/movie/"))
        if film = invalid then return dsNo()
        if right(path, 7) = "/extras" then return dsYes({})
        return dsPage(state, film)
    end if
    if left(path, 24) = "/api/video/poster/movie/"
        film = dsFilm(lib, dsTail(path, "/api/video/poster/movie/"))
        if film = invalid then return dsNo()
        return dsPicture(film.art)
    end if
    if left(path, 26) = "/api/video/backdrop/movie/"
        film = dsFilm(lib, dsTail(path, "/api/video/backdrop/movie/"))
        if film = invalid then return dsNo()
        return dsPicture(film.wide)
    end if
    if left(path, 23) = "/api/video/detail/show/"
        show = dsShow(lib, dsTail(path, "/api/video/detail/show/"))
        if show = invalid then return dsNo()
        if right(path, 7) = "/extras" then return dsYes({})
        return dsShowPage(state, show)
    end if
    ' the season wears the show's poster
    for each kind in ["poster/show/", "poster/season/", "backdrop/show/"]
        if left(path, 11 + len(kind)) = "/api/video/" + kind
            show = dsShow(lib, dsTail(path, "/api/video/" + kind))
            if show = invalid then return dsNo()
            if left(kind, 4) = "back" then return dsPicture(show.wide)
            return dsPicture(show.art)
        end if
    end for
    if left(path, 26) = "/api/video/poster/episode/"
        episode = dsEpisode(lib, dsTail(path, "/api/video/poster/episode/"))
        if episode = invalid then return dsNo()
        return dsPicture(episode.art)
    end if
    if path = "/api/player/progress" then return dsYes({ progress: state.places[dcText(ask.query["item_type"]) + "/" + dcText(ask.query["item_id"])] })
    if left(path, 27) = "/api/player/playable/movie/"
        film = dsFilm(lib, dsTail(path, "/api/player/playable/movie/"))
        if film = invalid then return dsNo()
        return dsYes({ mode: "external", mime: "video/mp4", url: film.stream })
    end if
    if left(path, 29) = "/api/player/playable/episode/"
        episode = dsEpisode(lib, dsTail(path, "/api/player/playable/episode/"))
        if episode = invalid then return dsNo()
        return dsYes({ mode: "external", mime: "video/mp4", url: episode.stream })
    end if
    if left(path, 27) = "/api/player/playable/track/"
        song = lib.songs[mid(path, 28)]
        if song = invalid then return dsNo()
        return dsYes({ mode: "external", mime: "audio/mpeg", url: song.stream, duration: song.seconds })
    end if
    ' friends and the playlist catalog (demopeople.brs)
    if path = "/api/player/notifications" then return dsYes({ notifications: [], unread: 0, latest_id: 0 })
    if path = "/api/player/notifications/prefs" then return dsYes({ prefs: {}, kinds: [] })
    if path = "/api/player/commercials/config" then return dsYes({ enabled: false, era: "auto", mode: "cable", can_edit: false, status: {} })
    if path = "/api/player/issues" then return dsYes({ issues: [], can_manage: false, open_count: 0 })
    if path = "/api/social/overview" then return dpOverview(state, dsNow())
    if path = "/api/social/rules" then return dpRules(state)
    if path = "/api/social/messages" then return dpTalks(state, dsNow())
    if path = "/api/social/messages/unread" then return dsYes({ on: state.standing.state = "on", unread: dpUnread(state, dsNow(), "") })
    if left(path, 26) = "/api/social/messages/with/" then return dpTalk(state, mid(path, 27), dsNow())
    if path = "/api/social/search" then return dpNamed(state, ask.query, dsNow())
    if left(path, 17) = "/api/social/view/" then return dpView(state, mid(path, 18), dsNow())
    if path = "/api/playlist-catalog/search" then return dpSearch(lib, ask.query)
    if left(path, 30) = "/api/playlist-catalog/entries/" then return dpWhole(lib, mid(path, 31))
    if path = "/api/playlist-follows" then return dsYes({ follows: [] })
    if left(path, 16) = "/api/library/v2/" then return dsMusic(lib, ask, mid(path, 17))
    return dsNo()
end function

function dsNow() as longinteger
    return CreateObject("roDateTime").AsSeconds() * 1&
end function

' the places the demo has nothing for
function dsHidden() as object
    return ["/player/youtube", "/player/video-playlists", "/player/calendar", "/player/watching", "/player/ratings", "/player/music/playlists", "/player/podcasts", "/player/audiobooks", "/player/games"]
end function

function dsCatalog(state as object) as object
    rows = []
    places = {}
    seen = []
    n = state.lib.films.Count()
    for each f in state.lib.films
        day = n - f.id + 1
        rows.Push([f.id, f.title, f.year, f.minutes * 60, f.genres, "2026-12-" + right("0" + day.toStr(), 2) + "T12:00:00", f.art <> "", f.wide <> "", 1])
        key = "movie/" + f.id.toStr()
        if state.seen[key] = true then seen.Push(f.id)
        place = state.places[key]
        if place <> invalid and not place.finished then places[f.id.toStr()] = { position_seconds: place.position_seconds, duration_seconds: place.duration_seconds, watched: false }
    end for
    shows = []
    fresh = []
    seenEpisodes = []
    for each s in state.lib.shows
        own = []
        for each e in s.episodes
            own.Push([e.id, 1, e.n, e.seconds, e.title])
            place = dsEpisodePlace(state, e)
            if place.watched then seenEpisodes.Push(e.id)
            fresh.Push({ id: e.id, show_id: s.id, show_title: s.title, season_number: 1, episode_number: e.n, title: e.title, has_still: true, added_at: "2026-12-0" + e.n.toStr() + "T12:00:00", season_id: s.id, has_season_poster: true
                air_date: e.aired, runtime_seconds: e.seconds, overview: e.about, new_in_show: s.episodes.Count(), position_seconds: place.at, duration_seconds: e.seconds, watched: place.watched })
        end for
        shows.Push([s.id, s.title, s.year, s.genres, "2026-12-09T12:00:00", true, true, s.episodes.Count(), own, 2])
    end for
    return dsYes({
        fields: { movie: ["id", "title", "year", "runtime_seconds", "genres", "added_at", "has_poster", "has_backdrop", "library_id"]
            show: ["id", "title", "year", "genres", "added_at", "has_poster", "has_backdrop", "episode_count", "episodes", "library_id"] }
        genres: {}, movies: rows, shows: shows, recent_episodes: fresh, youtube: []
        kinds: { movies: true, shows: shows.Count() > 0, youtube: false }
        libraries: [{ id: 1, kind: "movie", name: "Movies", main: true, own_page: false, in_guide: true }, { id: 2, kind: "show", name: "TV Shows", main: true, own_page: false, in_guide: true }]
        watched: { movie: seen, episode: seenEpisodes, youtube: [] }
        progress: { movie: places, episode: {}, youtube: {} }
    })
end function

function dsPage(state as object, film as object) as object
    cast = []
    for each name in film.cast
        cast.Push({ name: name })
    end for
    crew = []
    if film.by <> "" then crew.Push({ name: film.by, job: "Director" })
    return dsYes({
        id: film.id, title: film.title, year: film.year, overview: film.about, tagline: film.credit
        genres: film.genres, runtime_minutes: film.minutes, has_poster: film.art <> "", has_backdrop: film.wide <> ""
        cast: cast, crew: crew, watched: state.seen["movie/" + film.id.toStr()] = true, files: [], subtitle_langs: []
    })
end function

' how far an episode was watched
function dsEpisodePlace(state as object, e as object) as object
    key = "episode/" + e.id.toStr()
    place = state.places[key]
    out = { at: 0, watched: state.seen[key] = true }
    if place = invalid then return out
    if place.finished then out.watched = true else out.at = place.position_seconds
    return out
end function

function dsShowPage(state as object, show as object) as object
    own = []
    up = invalid
    begun = false
    for each e in show.episodes
        place = dsEpisodePlace(state, e)
        if place.watched or place.at > 15 then begun = true
        if up = invalid and not place.watched then up = { episode_id: e.id, season_number: 1, episode_number: e.n, resume: place.at > 15, view_offset_ms: int(place.at) * 1000 }
        own.Push({ id: e.id, episode_number: e.n, title: e.title, overview: e.about, air_date: e.aired, runtime_minutes: cint(e.seconds / 60), has_still: true, owned: true
            watched: place.watched, position_seconds: place.at, duration_seconds: e.seconds })
    end for
    out = { id: show.id, title: show.title, year: show.year, overview: show.about, tagline: show.credit, genres: show.genres, has_poster: true, has_backdrop: true
        cast: [], crew: [{ name: show.by, job: "Creator" }], seasons: [{ id: show.id, season_number: 1, title: "Season 1", has_poster: true, episode_total: own.Count(), episode_owned: own.Count(), episodes: own }] }
    if begun and up <> invalid then out.next_up = up
    return dsYes(out)
end function

function dsShelves(lib as object) as object
    out = []
    for each s in lib.shelves
        art = []
        for each id in s.members
            art.Push("/api/video/poster/movie/" + id.toStr())
        end for
        out.Push({ id: s.id, name: s.name, summary: s.about, media_type: "movie", members: s.members, member_posters: art, home: false, group: "" })
    end for
    return dsYes({ collections: out, pending: 0, home_min: 1, can_edit: false })
end function

' a time in ms, as the seconds in it: the ms don't fit a number here
function dsSeconds(ms as dynamic) as integer
    if dcText(ms) = "" or len(ms) < 4 then return 0
    return val(left(ms, len(ms) - 3), 10)
end function

' the guide: every shelf and kind of film is a channel that plays it round and
' round, the same for everybody at the same minute, and the music has one
function dsGuide(lib as object, query as object) as object
    from = dsSeconds(query["from"])
    till = dsSeconds(query["to"])
    channels = []
    every = []
    kinds = []
    of = {}
    for each f in lib.films
        every.Push(f)
        for each g in f.genres
            if of[g] = invalid
                of[g] = []
                kinds.Push(g)
            end if
            of[g].Push(f)
        end for
    end for
    dsAir(channels, "all", "SoulSync Movies", "collection", "Every film in the demo, one after the other.", every, from, till)
    for each s in lib.shelves
        some = []
        for each id in s.members
            some.Push(lib.films[id - 1])
        end for
        dsAir(channels, "shelf-" + s.id.toStr(), s.name, "collection", s.about, some, from, till)
    end for
    for each g in kinds
        if of[g].Count() > 1 then dsAir(channels, "kind-" + channels.Count().toStr(), g, "genre", g + " films, all day.", of[g], from, till)
    end for
    for each s in lib.shows
        dsAir(channels, "show-" + s.id.toStr(), s.title, "show", s.about, s.episodes, from, till)
    end for
    songs = []
    for each a in lib.albums
        for each s in a.songs
            songs.Push(s)
        end for
    end for
    if songs.Count() > 0 then dsAir(channels, "music", "Demo Radio", "music", "Chopin and early jazz.", songs, from, till)
    only = dcText(query["ids"])
    if only <> ""
        kept = []
        for each c in channels
            if instr(1, "," + only + ",", "," + c.id + ",") > 0 then kept.Push(c)
        end for
        channels = kept
    end if
    total = channels.Count()
    first = val("0" + dcText(query["offset"]), 10)
    most = val("0" + dcText(query["limit"]), 10)
    page = []
    for i = first to total - 1
        if most = 0 or page.Count() < most then page.Push(channels[i])
    end for
    return dsYes({ total: total, base_s: from.toStr(), channels: page })
end function

sub dsAir(channels as object, id as string, name as string, kind as string, about as string, plays as object, from as integer, till as integer)
    round = 0
    for each one in plays
        round = round + one.seconds
    end for
    if round < 1 then return
    music = kind = "music"
    rows = []
    art = []
    at = from - (from mod round)
    while at < till
        for each one in plays
            ends = at + one.seconds
            if ends > from and at < till
                if music
                    rows.Push([at - from, ends - from, "track", one.id, one.albumId, one.title, one.artist, "/api/library/v2/artwork/album/" + one.albumId.toStr(), 0])
                else if kind = "show"
                    rows.Push([at - from, ends - from, "episode", one.id, one.showId, one.show, "S1 E" + one.n.toStr() + " · " + one.title, "/api/video/poster/episode/" + one.id.toStr(), 0])
                else
                    face = "poster"
                    if one.wide <> "" then face = "backdrop"
                    rows.Push([at - from, ends - from, "movie", one.id, one.id, one.title, one.year.toStr(), "/api/video/" + face + "/movie/" + one.id.toStr(), 0])
                end if
            end if
            at = ends
        end for
    end while
    for each row in rows
        if art.Count() < 4 then art.Push(row[7])
    end for
    channels.Push({ id: id, number: channels.Count() + 2, name: name, kind: kind, blurb: about, music: music, ordered: true, art: art, programs: rows })
end sub

' the newest first, the way it was last played
function dsContinue(state as object) as object
    items = []
    for i = state.order.Count() - 1 to 0 step -1
        place = state.places[state.order[i]]
        if place <> invalid and not place.finished and place.position_seconds > 15 then items.Push(place)
    end for
    return dsYes({ items: items })
end function

function dsList(state as object) as object
    items = []
    for each key in state.list
        items.Push(state.list[key])
    end for
    return dsYes({ items: items })
end function

' the app telling the server something
function dsTold(state as object, ask as object) as object
    path = ask.path
    said = invalid
    if ask.body <> "" then said = ParseJson(ask.body)
    if ask.method = "DELETE" and path = "/api/player/watchlist"
        state.list.Delete(dcText(ask.query["item_type"]) + "/" + dcText(ask.query["item_id"]))
        return dsYes({})
    end if
    if left(path, 12) = "/api/social/" or left(path, 21) = "/api/playlist-follows" or path = "/api/playlist-catalog/report" then return dpTold(state, path, said, dsNow())
    if said = invalid or rkType(said) <> "roAssociativeArray" then return dsYes({})
    id = dcText(said.item_id)
    if id = "" then id = dcNum(said.item_id).toStr()
    key = dcText(said.item_type) + "/" + id
    if path = "/api/player/watchlist"
        state.list[key] = { item_type: said.item_type, item_id: said.item_id }
    else if path = "/api/player/progress"
        said.finished = said.finished = true
        if said.position_seconds = invalid then said.position_seconds = 0
        state.places[key] = said
        kept = []
        for each k in state.order
            if k <> key then kept.Push(k)
        end for
        kept.Push(key)
        state.order = kept
    else if path = "/api/player/watched"
        state.seen[key] = said.watched <> false
        if state.seen[key] then state.places.Delete(key)
    end if
    return dsYes({})
end function

' ------------------------------------------------------------ music

function dsAlbumRow(a as object) as object
    return { id: a.id, title: a.title, year: a.year, album_type: "album", image_url: a.art, artist_id: a.artistId, artist_name: a.artist, track_count: a.songs.Count(), tracks_present: a.songs.Count(), genres: a.genres, label: a.label }
end function

function dsArtistRow(who as object) as object
    n = 0
    for each a in who.albums
        n = n + a.songs.Count()
    end for
    return { id: who.id, name: who.name, image_url: who.art, genres: [], album_count: who.albums.Count(), track_count: n }
end function

function dsAlbumRows(albums as object) as object
    out = []
    for each a in albums
        out.Push(dsAlbumRow(a))
    end for
    return out
end function

function dsFound(word as string, texts as object) as boolean
    ' every word, in any of them: "nocturne chopin"
    for each w in word.split(" ")
        here = w = ""
        for each t in texts
            if instr(1, lcase(t), w) > 0 then here = true
        end for
        if not here then return false
    end for
    return true
end function

function dsSongRow(s as object, a as object) as object
    return { id: s.id, title: s.title, artist_name: s.artist, album_title: s.album, album_id: s.albumId, duration: s.seconds * 1000, image_url: a.art }
end function

' in the order that's asked for. "added" is the one they're in
function dsSorted(rows as object, query as object) as object
    fields = { title: "title", name: "name", year_desc: "year", year_asc: "year", year: "year", artist: "artist_name", album: "album_title", albums: "album_count", tracks: "track_count" }
    order = dcText(query["sort"])
    if not fields.DoesExist(order) then return rows
    field = fields[order]
    ' newest and most first
    down = (order = "year" or order = "year_desc" or order = "albums" or order = "tracks")
    out = []
    for each one in rows
        if one[field] = invalid then return rows
        at = out.Count()
        while at > 0 and dsBefore(one[field], out[at - 1][field], down)
            at = at - 1
        end while
        kept = []
        for i = 0 to out.Count()
            if i = at then kept.Push(one)
            if i < out.Count() then kept.Push(out[i])
        end for
        out = kept
    end for
    return out
end function

function dsBefore(a as dynamic, b as dynamic, down as boolean) as boolean
    if down then return a > b
    if rkType(a) = "String" or rkType(a) = "roString" then return lcase(a) < lcase(b)
    return a < b
end function

' an album of the genre or the label that's asked for
function dsOfShelf(a as object, query as object) as boolean
    if dcText(query["label"]) <> "" and dcText(query["label"]) <> a.label then return false
    if dcText(query["genre"]) = "" then return true
    for each g in a.genres
        if lcase(g) = lcase(query["genre"]) then return true
    end for
    return false
end function

' the genres and moods there are, each with its songs
function dsStations(lib as object) as object
    out = []
    names = []
    by = {}
    for each a in lib.albums
        kinds = [{ name: "Romantic", kind: "vibe" }]
        if a.genres[0] = "Jazz" then kinds = [{ name: "Feel good", kind: "vibe" }]
        for each g in a.genres
            kinds.Push({ name: g, kind: "genre" })
        end for
        for each k in kinds
            if not by.DoesExist(k.name)
                by[k.name] = { id: "demo-" + lcase(k.name), name: k.name, kind: k.kind, count: 0, tracks: [] }
                names.Push(k.name)
            end if
            for each s in a.songs
                by[k.name].tracks.Push([s.id, s.title, s.artist, s.seconds, s.albumId])
            end for
            by[k.name].count = by[k.name].tracks.Count()
        end for
    end for
    for each n in names
        out.Push(by[n])
    end for
    return dsYes({ channels: out })
end function

' the music as folders: Music, a folder for each artist, one for each album
function dsFolder(lib as object, path as string) as object
    parts = path.split("/")
    if path = "" then parts = ["music"]
    up = [{ name: "Music", path: "music" }]
    folders = []
    if parts.Count() = 1
        for each who in lib.artists
            n = 0
            for each a in who.albums
                n = n + a.songs.Count()
            end for
            folders.Push({ name: who.name, path: "music/" + who.name, songs: n })
        end for
        return dsYes({ name: "Music", path: "music", up: [], folders: folders, folder_count: folders.Count(), page: 1, pages: 1, songs: [], song_count: 0 })
    end if
    for each who in lib.artists
        if who.name = parts[1]
            if parts.Count() = 2
                for each a in who.albums
                    folders.Push({ name: a.title, path: path + "/" + a.title, songs: a.songs.Count() })
                end for
                return dsYes({ name: who.name, path: path, up: up, folders: folders, folder_count: folders.Count(), page: 1, pages: 1, songs: [], song_count: 0 })
            end if
            up.Push({ name: who.name, path: "music/" + who.name })
            for each a in who.albums
                if a.title = parts[2]
                    songs = []
                    for each s in a.songs
                        songs.Push(dsSongRow(s, a))
                    end for
                    return dsYes({ name: a.title, path: path, up: up, folders: [], folder_count: 0, page: 1, pages: 1, songs: songs, song_count: songs.Count() })
                end if
            end for
        end if
    end for
    return dsNo()
end function

' every song below a folder
function dsFolderSongs(lib as object, path as string) as object
    parts = path.split("/")
    songs = []
    for each a in lib.albums
        if (parts.Count() < 2 or parts[1] = a.artist) and (parts.Count() < 3 or parts[2] = a.title)
            for each s in a.songs
                songs.Push(dsSongRow(s, a))
            end for
        end if
    end for
    return dsYes({ songs: songs })
end function

' the DJ's ways, in the server's words (core/player/dj.py)
function dsDjWays() as object
    return [
        { id: "bridge", name: "Bridge", holds: false, about: "A song between every two that leads from one to the next." }
        { id: "twin", name: "Sound-alikes", holds: false, about: "After every song, the one that sounds most like it." }
        { id: "double", name: "Two in a row", holds: false, about: "Every artist gets a second song." }
        { id: "mood", name: "Same mood", holds: true, about: "Keeps to how this song feels. Your queue waits." }
        { id: "artist", name: "Same artist", holds: true, about: "Stays with who's playing. Your queue waits." }
        { id: "era", name: "Same years", holds: true, about: "Songs from around the year this one came out. Your queue waits." }
        { id: "surprise", name: "Surprise me", holds: false, about: "Something else after every song." }
    ]
end function

' nobody listened to these songs, so it goes by what the catalog says
function dsDj(lib as object, way as string, query as object) as object
    holds = invalid
    for each w in dsDjWays()
        if w.id = way then holds = w.holds
    end for
    if holds = invalid then return dsNo()
    gone = {}
    for each key in ["queue", "exclude", "recent", "start"]
        for each id in dcText(query[key]).Split(",")
            gone[id] = true
        end for
    end for
    queue = []
    for each id in dcText(query["queue"]).Split(",")
        if id <> "" then queue.Push(id)
    end for
    final = dcText(query["last"]) = "1"
    picks = []
    planned = 1
    if holds
        start = dcText(query["start"])
        if start = "" and queue.Count() > 0 then start = queue[0]
        most = val(dcText(query["count"]), 10)
        if most < 1 then most = 5
        for i = 1 to most
            song = dsDjPick(lib, way, start, gone)
            if song <> invalid then picks.Push({ at: 0, mode: way, track: song })
        end for
    else
        planned = queue.Count()
        if way = "bridge" or not final then planned = planned - 1
        if planned < 0 then planned = 0
        for i = 0 to planned - 1
            one = way
            if way = "surprise" then one = ["bridge", "twin", "double"][i mod 3]
            song = dsDjPick(lib, one, queue[i], gone)
            if song <> invalid then picks.Push({ at: i, mode: one, track: song })
        end for
    end if
    out = { mode: way, holds: holds, planned: planned, picks: picks, reason: invalid, message: invalid }
    if picks.Count() = 0
        out.reason = "no_more"
        out.message = "Nothing else in the demo fits right now."
    end if
    return dsYes(out)
end function

function dsDjPick(lib as object, way as string, like as string, gone as object) as dynamic
    from = invalid
    for each a in lib.albums
        for each s in a.songs
            if s.id.toStr() = like then from = a
        end for
    end for
    if from = invalid then return invalid
    fits = []
    for each a in lib.albums
        if way = "artist" or way = "double"
            ok = a.artist = from.artist
        else if way = "era"
            ok = abs(a.year - from.year) <= 10
        else
            ok = a.id <> from.id
        end if
        for each s in a.songs
            if ok and not gone.DoesExist(s.id.toStr()) then fits.Push({ a: a, s: s })
        end for
    end for
    if fits.Count() = 0 then return invalid
    got = fits[val(like, 10) * 7 mod fits.Count()]
    gone[got.s.id.toStr()] = true
    return { track_id: got.s.id, title: got.s.title, artist: got.a.artist, album: got.a.title, album_id: got.a.id, duration_ms: got.s.seconds * 1000 }
end function

function dsMusic(lib as object, ask as object, path as string) as object
    one = { has_next: false }
    word = dcText(ask.query["q"])
    if word = "" then word = dcText(ask.query["search"])
    word = lcase(word)
    if path = "recent-albums" or path = "albums"
        some = []
        for each a in lib.albums
            if dsFound(word, [a.title, a.artist]) and dsOfShelf(a, ask.query) then some.Push(a)
        end for
        one.total_count = some.Count()
        return dsYes({ albums: dsSorted(dsAlbumRows(some), ask.query), pagination: one })
    end if
    if path = "quick-search"
        all = { success: true }
        for each kind in ["artists", "albums", "songs"]
            all[kind] = dsMusic(lib, ask, kind).data[kind]
        end for
        return dsYes(all)
    end if
    if path = "artists"
        out = []
        for each who in lib.artists
            if dsFound(word, [who.name]) then out.Push(dsArtistRow(who))
        end for
        return dsYes({ artists: dsSorted(out, ask.query), pagination: one })
    end if
    if path = "songs"
        out = []
        for each a in lib.albums
            for each s in a.songs
                if dsFound(word, [s.title, s.artist]) then out.Push(dsSongRow(s, a))
            end for
        end for
        return dsYes({ songs: dsSorted(out, ask.query), pagination: one })
    end if
    if path = "folders" then return dsFolder(lib, dcText(ask.query["path"]))
    if path = "folders/songs" then return dsFolderSongs(lib, dcText(ask.query["path"]))
    id = dsTail(path, "artwork/artist/")
    for each who in lib.artists
        if who.id = id then return dsPicture(who.art)
    end for
    id = dsTail(path, "artwork/album/")
    if id = 0 then id = dsTail(path, "albums/")
    if id > 0
        for each a in lib.albums
            if a.id = id
                if left(path, 8) = "artwork/" then return dsPicture(a.art)
                if instr(1, mid(path, 8), "/") > 0 then return dsNo()
                songs = []
                for each s in a.songs
                    songs.Push({ id: s.id, title: s.title, track_number: s.n, disc_number: 1, duration: s.seconds * 1000, file_count: 1, file: { format: "mp3" }, artists: [{ name: s.artist }] })
                end for
                page = dsAlbumRow(a)
                page.primary_artist = { id: a.artistId, name: a.artist }
                page.tracks = songs
                return dsYes({ album: page })
            end if
        end for
        return dsNo()
    end if
    id = dsTail(path, "artists/")
    for each who in lib.artists
        if who.id = id
            page = dsArtistRow(who)
            page.albums = dsAlbumRows(who.albums)
            page.eps = []
            page.singles = []
            page.appears_on = []
            return dsYes({ artist: page })
        end if
    end for
    return dsNo()
end function
