' democatalog.brs: what's in the demo library. the list of films and albums is
' Nezreka/soulsync-demo-library's catalog.json (films and music anybody may
' play); images/demo/catalog.json is the copy for when that can't be had.

function dcAddress() as string
    return "https://cdn.jsdelivr.net/gh/Nezreka/soulsync-demo-library@main/"
end function

' the catalog as the server needs it: numbered films, albums, artists, songs.
' invalid when it isn't one
function dcRead(text as dynamic) as dynamic
    if text = invalid or text = "" then return invalid
    raw = ParseJson(text)
    if raw = invalid or rkType(raw) <> "roAssociativeArray" or rkType(raw.movies) <> "roArray" then return invalid
    lib = { films: [], shows: dcShows(), albums: [], artists: [], songs: {}, shelves: [] }
    for each one in raw.movies
        if one.title <> invalid and one.stream <> invalid
            more = dcMore(one.id)
            if more.seconds = 0 then more.seconds = dcNum(one.runtime_min) * 60
            lib.films.Push({
                id: lib.films.Count() + 1, title: one.title, year: dcNum(one.year), minutes: dcNum(one.runtime_min), seconds: more.seconds,
                about: dcText(one.synopsis), art: dcArt(one.poster), wide: dcArt(one.backdrop), stream: one.stream,
                subtitles: dcText(one.subtitles), credit: dcText(one.license), genres: more.genres, by: more.by, cast: more.cast
            })
        end if
    end for
    if lib.films.Count() = 0 then return invalid
    names = {}
    music = raw.music
    if rkType(music) <> "roArray" then music = []
    for each a in music
        who = names[a.artist]
        if who = invalid
            who = { id: 201 + lib.artists.Count(), name: a.artist, art: dcArt(a.cover), albums: [] }
            names[a.artist] = who
            lib.artists.Push(who)
        end if
        album = { id: 101 + lib.albums.Count(), title: a.album, year: dcNum(a.year), art: dcArt(a.cover), artist: who.name, artistId: who.id, songs: [], genres: dcGenres(a), label: dcText(a.label) }
        if album.label = "" then album.label = "SoulSync Demo"
        for each t in a.tracks
            song = { id: album.id * 100 + dcNum(t.n), n: dcNum(t.n), title: t.title, seconds: dcNum(t.duration_sec), stream: t.stream, album: album.title, albumId: album.id, artist: who.name }
            album.songs.Push(song)
            lib.songs[song.id.toStr()] = song
        end for
        lib.albums.Push(album)
        who.albums.Push(album)
    end for
    dcShelf(lib, 1, "Blender Open Movies", "Films made in the open, by artists for everyone.", "credit", "CC BY 3.0")
    dcShelf(lib, 2, "Midnight Movies", "Monsters, mad science and flying saucers.", "genre", "Horror")
    return lib
end function

' the demo's show: three short films about a llama, made as a series by the
' Blender Foundation. its pictures are frames of them, and they're in the app
function dcShows() as object
    from = "https://archive.org/download/"
    show = {
        id: 1, title: "Caminandes", year: 2013, credit: "CC BY 3.0", by: "Pablo Vazquez", genres: ["Animation", "Comedy"], art: dcPacked("show_poster"), wide: dcPacked("show_wide")
        about: "Koro the llama wants what's on the other side: of the road, of the fence, of a hungry penguin. Three short cartoons from Patagonia."
        episodes: [
            { id: 1, n: 1, title: "Llama Drama", seconds: 90, aired: "2013-01-01", about: "All that's between Koro and the other side is a road.", stream: from + "Caminandes1LlamaDrama/01_llama_drama_1080p.mp4" }
            { id: 2, n: 2, title: "Gran Dillama", seconds: 146, aired: "2013-11-01", about: "The greener grass is behind an electric fence.", stream: from + "Caminandes2GranDillama/02_gran_dillama_1080p.mp4" }
            { id: 3, n: 3, title: "Llamigos", seconds: 150, aired: "2016-01-29", about: "Winter, one berry left, and Oti the penguin saw it too.", stream: from + "CaminandesLlamigos/Caminandes_%20Llamigos-1080p.mp4" }
        ]
    }
    for each e in show.episodes
        e.art = dcPacked("show_e" + e.n.toStr())
        e.show = show.title
        e.showId = show.id
    end for
    return [show]
end function

function dcPacked(name as string) as string
    return "pkg:/images/demo/" + name + ".webp"
end function

sub dcShelf(lib as object, id as integer, name as string, about as string, how as string, what as string)
    members = []
    for each f in lib.films
        here = f.credit = what
        if how = "genre"
            here = false
            for each g in f.genres
                if g = what then here = true
            end for
        end if
        if here then members.Push(f.id)
    end for
    if members.Count() > 1 then lib.shelves.Push({ id: id, name: name, about: about, members: members })
end sub

' what the catalog doesn't say about its films, by its own ids. seconds is
' how long the file plays
function dcMore(id as dynamic) as object
    known = {
        "sintel": { seconds: 889, genres: ["Animation", "Fantasy"], by: "Colin Levy", cast: ["Halina Reijn", "Thom Hoffman"] }
        "big-buck-bunny": { seconds: 597, genres: ["Animation", "Comedy"], by: "Sacha Goedegebure", cast: [] }
        "tears-of-steel": { seconds: 734, genres: ["Science Fiction"], by: "Ian Hubert", cast: ["Derek de Lint", "Sergio Hasselbaink", "Vanja Rukavina"] }
        "night-of-the-living-dead": { seconds: 5732, genres: ["Horror"], by: "George A. Romero", cast: ["Duane Jones", "Judith O'Dea", "Karl Hardman"] }
        "charade": { seconds: 6785, genres: ["Mystery", "Romance", "Comedy"], by: "Stanley Donen", cast: ["Cary Grant", "Audrey Hepburn", "Walter Matthau"] }
        "his-girl-friday": { seconds: 5505, genres: ["Comedy", "Romance"], by: "Howard Hawks", cast: ["Cary Grant", "Rosalind Russell", "Ralph Bellamy"] }
        "plan-9-from-outer-space": { seconds: 6688, genres: ["Science Fiction", "Horror"], by: "Edward D. Wood Jr.", cast: ["Gregory Walcott", "Mona McKinnon", "Tor Johnson"] }
        "the-general": { seconds: 4039, genres: ["Comedy", "Action"], by: "Buster Keaton", cast: ["Buster Keaton", "Marion Mack", "Glen Cavender"] }
        "doa": { seconds: 5005, genres: ["Mystery", "Thriller"], by: "Rudolph Maté", cast: ["Edmond O'Brien", "Pamela Britton", "Luther Adler"] }
        "little-shop-of-horrors": { seconds: 2092, genres: ["Comedy", "Horror"], by: "Roger Corman", cast: ["Jonathan Haze", "Jackie Joseph", "Mel Welles"] }
    }
    if id <> invalid and known.DoesExist(id) then return known[id]
    return { seconds: 0, genres: [], by: "", cast: [] }
end function

' what kind of music an album is. the catalog may say it
function dcGenres(album as object) as object
    if rkType(album.genres) = "roArray" then return album.genres
    if instr(1, lcase(dcText(album.album)), "jazz") > 0 then return ["Jazz"]
    return ["Classical", "Piano"]
end function

function dcText(v as dynamic) as string
    if rkType(v) = "String" or rkType(v) = "roString" then return v
    return ""
end function

function dcNum(v as dynamic) as integer
    if v = invalid or rkType(v) = "String" or rkType(v) = "roString" then return 0
    return int(v)
end function

function dcArt(v as dynamic) as string
    if dcText(v) = "" then return ""
    if left(v, 4) = "http" then return v
    return dcAddress() + v
end function
