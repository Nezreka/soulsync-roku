' test_genres.brs: the Genres and Folders tabs and the page of one genre, mood
' or label (source/player/musiclogic.brs, radiologic.brs).
'
'   ./run.sh ~/workspace/soulsync-roku/source/connect/codecs.brs \
'            ~/workspace/soulsync-roku/source/player/nodeutil.brs \
'            ~/workspace/soulsync-roku/source/connect/iplabel.brs \
'            ~/workspace/soulsync-roku/source/connect/vault.brs \
'            ~/workspace/soulsync-roku/source/player/homelogic.brs \
'            ~/workspace/soulsync-roku/source/player/musiclogic.brs \
'            ~/workspace/soulsync-roku/source/player/radiologic.brs \
'            ~/workspace/soulsync-roku/tests/test_genres.brs

sub tgEq(name as string, got as dynamic, want as dynamic)
    if m.tg = invalid then m.tg = { passed: 0, failed: 0 }
    ok = (FormatJson([got]) = FormatJson([want]))
    if ok
        m.tg.passed = m.tg.passed + 1
        print "PASS "; name
    else
        m.tg.failed = m.tg.failed + 1
        print "FAIL "; name; "  got: "; FormatJson([got]); " want: "; FormatJson([want])
    end if
end sub

function tgAlbum(id as integer, artistId as integer, artist as string, here as integer) as object
    return muParseAlbum({ id: id, title: "Album " + id.toStr(), artist_id: artistId, artist_name: artist, tracks_present: here, track_count: 10 }, true)
end function

sub main()
    tgNames()
    tgChannels()
    tgAlbums()
    tgFolders()
    tgAddresses()
    print "genres: "; m.tg.passed; " passed, "; m.tg.failed; " failed"
end sub

sub tgNames()
    tgEq("one genre however it's spelled", muShelfKey("Rap/Hip Hop") = muShelfKey("Hip-Hop/Rap"), true)
    tgEq("its words in order", muShelfKey("Hip-Hop/Rap"), "hip hop rap")
    tgEq("signs are no words", muShelfKey("Contemporary R&B"), "b contemporary r")
    tgEq("no name", muShelfKey(" / "), "")
    ' the same as java's hashCode in the app
    tgEq("rock's colour", muShelfHue("Rock"), 341)
    tgEq("rap's colour", muShelfHue("Rap/Hip Hop"), 95)
    tgEq("r&b's colour", muShelfHue("Contemporary R&B"), 137)
    tgEq("written for the screen", muShelfColour("Jazz"), "0x2D5575FF")
    tgEq("a grey", muHsv(200, 0, 1), "0xFFFFFFFF")
    tgEq("the last sixth", muHsv(330, 1, 1), "0xFF0080FF")
    tgEq("a line ends after a dash", muNamePieces("Singer-Songwriter & Folk"), ["Singer-", "Songwriter ", "& ", "Folk"])
    tgEq("a thousand", muThousands(1234567), "1,234,567")
    tgEq("under a thousand", muThousands(999), "999")
    tgEq("one of it", muMany(1, "song"), "1 song")
    tgEq("many of it", muMany(1200, "song"), "1,200 songs")
end sub

sub tgChannels()
    all = muParseMusicChannels({ channels: [
        { id: "s", name: "Christmas", kind: "season", count: 30, tracks: [[1, "a", "b", 200, 5]] }
        { id: "g1", name: "Hip-Hop/Rap", kind: "genre", count: 412, tracks: [[2, "T", "Who", 180, 6], [3, "U", "", 90]] }
        { id: "g2", name: "Empty", kind: "genre", count: 9, tracks: [] }
        { id: "v", name: "Chill", kind: "vibe", count: 40, tracks: [[4, "c", "d", 200, 7]] }
    ] })
    tgEq("genres with songs", muShelfOf(all, "genre").Count(), 1)
    tgEq("moods", muShelfOf(all, "vibe")[0].name, "Chill")
    tgEq("a genre's channel, by any spelling", muShelfChannel(all, "Rap / Hip Hop").id, "g1")
    tgEq("a holiday is no genre", muShelfChannel(all, "Christmas") = invalid, true)
    tgEq("no name, no channel", muShelfChannel(all, "") = invalid, true)
    songs = muChannelSongs(all[1])
    tgEq("its songs", songs.Count(), 2)
    p = muSongPlayable("http://s", songs[0])
    tgEq("one of them plays", [p.itemId, p.title, p.subtitle], ["2", "T", "Who"])
    tgEq("how long it is", songs[0].duration, 180000)
    tgEq("one without an album has no picture", muSongPlayable("http://s", songs[1]).artwork, "")
end sub

sub tgAlbums()
    albums = [tgAlbum(1, 9, "Nina", 3), tgAlbum(2, 8, "Miles", 0), tgAlbum(3, 8, "Miles", 5), tgAlbum(4, 7, "Various Artists", 5), tgAlbum(5, -1, "", 5)]
    who = muShelfArtists(albums, 30)
    tgEq("the one with the most albums first", [who[0].name, who[1].name], ["Miles", "Nina"])
    tgEq("various artists isn't one", who.Count(), 2)
    tgEq("how many albums", who[0].albumCount, 2)
    tgEq("not more than asked for", muShelfArtists(albums, 1).Count(), 1)
    tgEq("only what plays is shuffled", muShelfSome(albums, 10, 5&).Count(), 4)
    tgEq("a few of them", muShelfSome(albums, 2, 5&).Count(), 2)
    tgEq("all of them here", muShelfLine(412, 412, 96, true), "412 albums · 96 artists")
    tgEq("not all of them", muShelfLine(1412, 40, 12, false), "1,412 albums")
    tgEq("the server didn't say how many", muShelfLine(-1, 40, 12, false), "40+ albums")
    tgEq("one album", muShelfLine(1, 1, 1, true), "1 album")
    tgEq("how many there are", muPageTotal({ pagination: { total_count: 7 } }), 7)
    tgEq("it didn't say", muPageTotal({}), -1)
    tgEq("a label's albums", muShelfPath("label", "4AD & Co", 2, "year_desc"), "/api/library/v2/albums?page=2&limit=40&sort=year_desc&label=4AD%20%26%20Co")
    links = rdShelfLinks(["Rock", "", "Pop"], "4AD")
    tgEq("where an album's menu leads", [links[0].id, links[1].id, links[2].id], ["genre:Rock", "genre:Pop", "label:4AD"])
    rows = rdMenuRows({ kind: "album", id: "5", title: "x", subtitle: "", links: links }, false)
    tgEq("they come last", rows[rows.Count() - 1].id, "label:4AD")
    tgEq("not on a friend's server", rdMenuRows({ kind: "album", id: "5", title: "x", subtitle: "", links: links }, true).Count(), 0)
end sub

sub tgFolders()
    f = muParseFolder({ name: "Rock", path: "a1/Rock", up: [{ name: "Music", path: "a1" }], folder_count: 201, page: 1, pages: 2, song_count: 1
        folders: [{ name: "1999", path: "a1/Rock/1999", songs: 12 }, { name: "no path" }, "x"], songs: [{ id: 5, title: "S", artist_name: "W", album_id: 3, duration: 1000 }] })
    tgEq("the folders in it", f.folders, [{ name: "1999", path: "a1/Rock/1999", songs: 12 }])
    tgEq("the songs in it", f.songs[0].title, "S")
    tgEq("what's in it", muFolderLine(f), "201 folders · 1 song here")
    tgEq("the way there", muFolderTrail(f, 60), "Music › Rock")
    tgEq("a long way loses its start", muFolderTrail({ up: ["Music", "A folder with a long name"], name: "Rock" }, 36), "… › A folder with a long name › Rock")
    tgEq("one very long name stays", muFolderTrail({ up: ["Music"], name: "A very long name indeed" }, 5), "… › A very long name indeed")
    tgEq("only songs", muFolderLine({ folderCount: 0, songCount: 1200 }), "1,200 songs")
    tgEq("no folder", muParseFolder({ error: "gone" }) = invalid, true)
    tgEq("nothing", muParseFolder(invalid) = invalid, true)
    tgEq("one page of it", muFolderPath("a1/R&B", 2), "/api/library/v2/folders?path=a1%2FR%26B&page=2")
    tgEq("its songs in order", muFolderSongsPath("a1", false), "/api/library/v2/folders/songs?path=a1&count=500&after=0")
    tgEq("its songs mixed", muFolderSongsPath("a1", true), "/api/library/v2/folders/songs?path=a1&count=500&shuffle=1")
end sub

sub tgAddresses()
    tgEq("an accent", hmUrlEncode("Beyoncé"), "Beyonc%C3%A9")
    tgEq("another alphabet", hmUrlEncode("Кино"), "%D0%9A%D0%B8%D0%BD%D0%BE")
    tgEq("three bytes", hmUrlEncode("’宇"), "%E2%80%99%E5%AE%87")
    tgEq("four bytes", hmUtf8(128512), [240, 159, 152, 128])
    tgEq("plain ones stay", hmUrlEncode("a-Z_0.9~ /"), "a-Z_0.9~%20%2F")
end sub
