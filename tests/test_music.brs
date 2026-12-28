' test_music.brs — desktop-harness tests for the music
' milestone's pure logic (source/player/musiclogic.brs):
' the lenient numbers, the library / stats / playlists
' decoders, the format helpers, the sort orders, the
' playable builders, the liked-tracks state, the request
' wire, and the For You / hub derivations.
'
' Run from the harness directory:
'   ./run.sh ~/workspace/soulsync-roku/source/connect/codecs.brs \
'            ~/workspace/soulsync-roku/source/player/nodeutil.brs \
'            ~/workspace/soulsync-roku/source/connect/x25519.brs \
'            ~/workspace/soulsync-roku/source/connect/chacha.brs \
'            ~/workspace/soulsync-roku/source/connect/hpke.brs \
'            ~/workspace/soulsync-roku/source/connect/ed25519.brs \
'            ~/workspace/soulsync-roku/source/connect/iplabel.brs \
'            ~/workspace/soulsync-roku/source/connect/verifier.brs \
'            ~/workspace/soulsync-roku/source/connect/vault.brs \
'            ~/workspace/soulsync-roku/source/player/homelogic.brs \
'            ~/workspace/soulsync-roku/source/player/musiclogic.brs \
'            ~/workspace/soulsync-roku/tests/test_music.brs
' All files share one scope; this file's main() is the entry point.

function tmState() as object
    if m.tm = invalid then m.tm = { passed: 0, failed: 0 }
    return m.tm
end function

sub tmCheck(name as string, cond as boolean)
    st = tmState()
    if cond
        st.passed = st.passed + 1
        print "PASS "; name
    else
        st.failed = st.failed + 1
        print "FAIL "; name
    end if
end sub

sub tmEq(name as string, got as dynamic, want as dynamic)
    ok = false
    if type(got) = type(want)
        ok = (got = want)
    else if (type(got) = "Integer" or type(got) = "LongInteger") and (type(want) = "Integer" or type(want) = "LongInteger")
        ok = (got = want)
    else if (type(got) = "Float" or type(got) = "Double") and (type(want) = "Float" or type(want) = "Double")
        ok = (got = want)
    end if
    if not ok then print "  got: "; got; " want: "; want
    tmCheck(name, ok)
end sub

sub main()
    mucTestCoverSize()
    mucTestSongCover()
    print "== lenient numbers =="
    tmTestLenient()
    print "== library pages =="
    tmTestPages()
    print "== tracks: owned / titles =="
    tmTestTracks()
    print "== detail envelopes =="
    tmTestDetails()
    print "== stats =="
    tmTestStats()
    print "== top tracks / your plays / album more =="
    tmTestDetailExtras()
    print "== playlists + discover =="
    tmTestPlaylists()
    print "== channels =="
    tmTestChannels()
    print "== formats =="
    tmTestFormats()
    print "== grid layout =="
    tmTestGridLayout()
    print "== sorts =="
    tmTestSorts()
    print "== playables =="
    tmTestPlayables()
    print "== liked =="
    tmTestLiked()
    print "== request wire =="
    tmTestRequest()
    print "== for you derivations =="
    tmTestForYou()
    print "== hub derivations =="
    tmTestHub()
    print "== detail derivations =="
    tmTestDetailDerivations()
    st = tmState()
    print "music: "; st.passed; " passed, "; st.failed; " failed"
end sub

sub tmTestLenient()
    tmEq("lenient int", muLenientLong(215000), 215000&)
    tmEq("lenient float truncates", muLenientLong(215000.9), 215000&)
    tmEq("lenient string number", muLenientLong("215000"), 215000&)
    tmEq("lenient string kbps", muLenientLong("320kbps"), 320&)
    tmEq("lenient string commas", muLenientLong("1,411 kbps"), 1411&)
    tmEq("lenient negative", muLenientLong("-42"), -42&)
    tmEq("lenient plus sign", muLenientLong("+42"), 42&)
    tmEq("lenient exponent", muLenientLong("1e3"), 1000&)
    tmEq("lenient signed exponent", muLenientLong("-2.5e2"), -250&)
    tmCheck("lenient junk absent", muLenientLong("abc") = invalid)
    tmCheck("lenient bool absent", muLenientLong(true) = invalid)
    tmCheck("lenient null absent", muLenientLong(invalid) = invalid)
    tmEq("lenient decimal string", muLenientLong("3.9"), 3&)
end sub

sub tmTestPages()
    page = muParseAlbumsPage(ParseJSON("{""albums"":[{""id"":1,""title"":""A"",""artist_name"":""X"",""year"":2001,""track_count"":10,""tracks_present"":4},{""id"":2,""title"":""""},{""title"":""No id""}],""pagination"":{""has_next"":true}}"))
    tmEq("albums parsed", page.items.Count(), 2)
    tmEq("album title", page.items[0].title, "A")
    tmEq("album blank title untitled", page.items[1].title, "Untitled album")
    tmEq("album year", page.items[0].year, 2001)
    tmCheck("albums hasNext true", muPageHasNext(page, 40))
    page2 = muParseAlbumsPage(ParseJSON("{""albums"":[{""id"":1,""title"":""A""}],""pagination"":{}}"))
    tmCheck("albums hasNext fallback short page", not muPageHasNext(page2, 40))
    tmCheck("albums hasNext fallback full page", muPageHasNext(page2, 1))
    fracPage = muParseAlbumsPage(ParseJSON("{""albums"":[{""id"":1.5,""title"":""Frac""},{""id"":2,""title"":""Ok""}]}"))
    tmEq("fractional page id dropped", fracPage.items.Count(), 1)
    tmEq("fractional page id keeps good", fracPage.items[0].title, "Ok")
    rawAlbum = muParseAlbum(ParseJSON("{""id"":3,""title"":""""}"), false)
    tmEq("embedded album keeps blank title", rawAlbum.title, "")
    artists = muParseArtistsPage(ParseJSON("{""artists"":[{""id"":5,""name"":""N"",""album_count"":2,""track_count"":9,""genres"":[""Rock""]}],""pagination"":{""has_next"":false}}"))
    tmEq("artists parsed", artists.items.Count(), 1)
    tmEq("artist genre", artists.items[0].genres[0], "Rock")
    tmCheck("artists hasNext false", not muPageHasNext(artists, 40))
    songs = muParseSongsPage(ParseJSON("{""songs"":[{""id"":7,""title"":""S"",""artist_name"":""A"",""album_title"":""AL"",""album_id"":3,""duration"":""215000""},{""id"":8,""duration"":45.9}],""pagination"":{""total_pages"":3,""has_next"":true}}"))
    tmEq("songs parsed", songs.items.Count(), 2)
    tmEq("song duration string", songs.items[0].duration, 215000&)
    tmEq("song duration float", songs.items[1].duration, 45&)
    tmEq("song album id", songs.items[0].albumId, 3)
    tmCheck("songs hasNext", muPageHasNext(songs, 50))
end sub

function tmTrack(json as string) as object
    return muParseTrack(ParseJSON(json))
end function

sub tmTestTracks()
    tmCheck("owned via file", muTrackIsOwned(tmTrack("{""id"":1,""file"":{""format"":""FLAC""}}")))
    tmCheck("owned via file count", muTrackIsOwned(tmTrack("{""id"":1,""file_count"":2}")))
    tmCheck("owned via server id", muTrackIsOwned(tmTrack("{""id"":1,""server_track_id"":""x""}")))
    tmCheck("not owned bare", not muTrackIsOwned(tmTrack("{""id"":1}")))
    tmCheck("not owned no id", not muTrackIsOwned(tmTrack("{""file_count"":2}")))
    tmCheck("not owned missing flag", not muTrackIsOwned(tmTrack("{""id"":1,""is_missing"":true,""file_count"":2}")))
    tmCheck("not owned missing status", not muTrackIsOwned(tmTrack("{""id"":1,""file_status"":""Missing"",""file_count"":2}")))
    tmEq("display title real", muTrackDisplayTitle(tmTrack("{""title"":""Song""}"), 4), "Song")
    tmEq("display title from number", muTrackDisplayTitle(tmTrack("{""title"":"""",""track_number"":3}"), 4), "Track 3")
    tmEq("display title from position", muTrackDisplayTitle(tmTrack("{""title"":""null""}"), 5), "Track 5")
    tmCheck("hasTitle null literal", not muTrackHasTitle(tmTrack("{""title"":"" Null ""}")))
    tmCheck("requestable", muTrackIsRequestable(tmTrack("{""title"":""Song""}")))
    tmCheck("owned not requestable", not muTrackIsRequestable(tmTrack("{""id"":1,""title"":""Song"",""file_count"":1}")))
    tmEq("track key id", muTrackKey(tmTrack("{""id"":9}"), 2), "9")
    tmEq("track key index", muTrackKey(tmTrack("{}"), 2), "m-2")
    ft = tmTrack("{""id"":1,""file"":{""format"":""FLAC"",""bitrate"":""900kbps"",""quality_tier"":""hi""}}")
    tmEq("file bitrate lenient", ft.file.bitrate, 900&)
end sub

sub tmTestDetails()
    tmCheck("artist detail null artist", muParseArtistDetail(ParseJSON("{""artist"":null}")) = invalid)
    ad = muParseArtistDetail(ParseJSON("{""artist"":{""id"":5,""name"":""N"",""image_url"":""/a.jpg"",""summary"":""Sum"",""about"":{""bio"":""Bio"",""tags"":[""rock"",""pop""]},""genres"":[""Rock""],""style"":""Alt"",""mood"":""Calm"",""label"":""Lab"",""total_size_bytes"":3000000000,""albums"":[{""id"":1,""title"":""A1""}],""eps"":[{""id"":2,""title"":""E1""}],""singles"":[],""appears_on"":[{""id"":3,""title"":""AP""}]}}"))
    tmEq("artist detail name", ad.name, "N")
    tmEq("artist detail size long", ad.totalSizeBytes, 3000000000&)
    tmEq("artist detail albums", ad.albums.Count(), 1)
    tmEq("artist detail eps", ad.eps.Count(), 1)
    tmEq("artist detail appears", ad.appearsOn.Count(), 1)
    tmEq("artist detail bio", ad.aboutBio, "Bio")
    tmCheck("album detail null album", muParseAlbumDetail(ParseJSON("{""album"":null}")) = invalid)
    ' a fractional total_size_bytes fails the whole
    ' decode (plain Long), it does not truncate
    tmCheck("artist detail fractional size fails", muParseArtistDetail(ParseJSON("{""artist"":{""id"":5,""name"":""N"",""total_size_bytes"":1.5}}")) = invalid)
    tmCheck("album detail fractional size fails", muParseAlbumDetail(ParseJSON("{""album"":{""id"":9,""title"":""A"",""total_size_bytes"":""2.5""}}")) = invalid)
    ald = muParseAlbumDetail(ParseJSON("{""album"":{""id"":9,""title"":"""",""album_type"":""album"",""year"":1999,""primary_artist"":{""id"":5,""name"":""N""},""tracklist_sync"":{""status"":""Pending""},""tracks"":[{""id"":1,""title"":""T1"",""file_count"":1,""duration"":180000},{""title"":""T2""}]}}"))
    tmEq("album detail untitled", ald.title, "Untitled album")
    tmCheck("album detail pending", ald.tracklistPending)
    tmEq("album detail artist id", ald.primaryArtistId, 5)
    tmEq("album detail tracks", ald.tracks.Count(), 2)
end sub

sub tmTestStats()
    st = muParseStatsCached(ParseJSON("{""top_artists"":[{""name"":""A"",""play_count"":10,""image_url"":""/a.png""},{""album"":""FallbackName"",""plays"":3},{""name"":""  "",""play_count"":1}],""top_albums"":[{""name"":""AL"",""artist"":""AR"",""artist_id"":5,""id"":11,""plays"":7}],""top_tracks"":[{""title"":""T"",""artist"":""AR"",""id"":21}],""recent"":[{""title"":""R1"",""artist"":""AR"",""artist_db_id"":5},{""name"":""R2""}],""genres"":[{""genre"":""Rock"",""count"":4},{""name"":""Pop"",""plays"":2}]}"))
    ' artists read o["name"] alone: the album-keyed entry
    ' and the blank-named entry both drop
    tmEq("stats artists kept", st.topArtists.Count(), 1)
    tmEq("stats artist name", st.topArtists[0].name, "A")
    ' the per-kind name chains: albums name ?: album ?:
    ' title; tracks name ?: title (an album key does NOT
    ' name a track); recent title ?: name with blanks
    ' dropped; genres genre ?: name with blanks dropped
    tmEq("stats album chain album key", muParseStatAlbum(ParseJSON("{""album"":""ALB""}")).name, "ALB")
    tmEq("stats album chain title key", muParseStatAlbum(ParseJSON("{""title"":""ALT""}")).name, "ALT")
    tmCheck("stats track album key drops", muParseStatTrack(ParseJSON("{""album"":""ALB""}")) = invalid)
    tmEq("stats track chain title key", muParseStatTrack(ParseJSON("{""title"":""TT""}")).name, "TT")
    tmCheck("stats recent blank title drops", muParseStatRecent(ParseJSON("{""title"":""  "",""name"":""RN""}")) = invalid)
    tmEq("stats recent name key", muParseStatRecent(ParseJSON("{""name"":""RN""}")).title, "RN")
    tmCheck("stats genre blank drops", muParseStatGenre(ParseJSON("{""genre"":"" "",""name"":""GN""}")) = invalid)
    tmEq("stats genre name key", muParseStatGenre(ParseJSON("{""name"":""GN""}")).genre, "GN")
    tmEq("stats album id", st.topAlbums[0].id, 11)
    tmEq("stats album artist id", st.topAlbums[0].artistId, 5)
    tmEq("stats track name from title", st.topTracks[0].name, "T")
    tmEq("stats recent count", st.recent.Count(), 2)
    tmEq("stats recent db id", st.recent[0].artistDbId, 5)
    tmEq("stats genre count", st.genres[0].count, 4)
    tmEq("stats genre plays fallback", st.genres[1].count, 2)
    tmCheck("stats needs live when empty", muStatsNeedsLive(muEmptyStats()))
    tmCheck("stats no live when albums", not muStatsNeedsLive(st))
    liveArtists = muParseStatsLive(ParseJSON("{""artists"":[{""name"":""LA"",""play_count"":1}]}"), "artists", "artist")
    merged = muStatsMerge(st, liveArtists, [], [], [])
    tmEq("merge live artists win", merged.topArtists[0].name, "LA")
    tmEq("merge cached albums stand", merged.topAlbums[0].name, "AL")
    tmEq("merge recent from cached", merged.recent.Count(), 2)
    recent = muParseRecentTracks(ParseJSON("{""tracks"":[{""title"":""X"",""artist"":""Y""}]}"))
    tmEq("recent endpoint parse", recent.Count(), 1)
    res = muParseResolveTrack(ParseJSON("{""track"":{""lib2_track_id"":42,""lib2_artist_id"":5,""album_id"":9}}"), "QT", "QA")
    tmEq("resolve id", res.id, 42)
    tmEq("resolve title defaults to query", res.title, "QT")
    tmEq("resolve artist id", res.artistId, 5)
    res2 = muParseResolveTrack(ParseJSON("{""id"":7,""title"":""RT""}"), "QT", "QA")
    tmEq("resolve root form", res2.id, 7)
    tmCheck("resolve no id invalid", muParseResolveTrack(ParseJSON("{""title"":""RT""}"), "QT", "QA") = invalid)
    res3 = muParseResolveTrack(ParseJSON("{""track"":{""lib2_track_id"":9,""artist_name"":""AN"",""album_title"":""AT"",""artist"":""WRONG"",""album"":""WRONG""}}"), "QT", "QA")
    tmEq("resolve artist_name key", res3.artist, "AN")
    tmEq("resolve album_title key", res3.album, "AT")
    ' Recently Played precedence (muRecentFromStats)
    cur = [{ title: "C" }]
    tmEq("recent endpoint replaces", muRecentFromStats(cur, [{ title: "N" }], false)[0].title, "N")
    tmEq("recent endpoint empty keeps", muRecentFromStats(cur, [], false)[0].title, "C")
    tmEq("recent 30d empty keeps", muRecentFromStats(cur, [], false).Count(), 1)
    tmEq("recent all-time blocked by current", muRecentFromStats(cur, [{ title: "N" }], true)[0].title, "C")
    tmEq("recent all-time fills empty", muRecentFromStats([], [{ title: "N" }], true)[0].title, "N")
    tmEq("recent all-time empty keeps empty", muRecentFromStats([], [], true).Count(), 0)
    withArt = [{ title: "A", imageUrl: "" }, { title: "B", imageUrl: "/i.jpg" }]
    bare = [{ title: "S", imageUrl: "" }]
    tmEq("recent with covers stays when the bare stats land last", muRecentFromStats(withArt, bare, false)[0].title, "A")
    tmEq("recent with covers replaces the bare stats", muRecentFromStats(bare, withArt, false)[0].title, "A")
    tmEq("recent bare replaces bare", muRecentFromStats([{ title: "O", imageUrl: "" }], bare, false)[0].title, "S")
end sub

sub tmTestDetailExtras()
    tops = muParseTopTracks(ParseJSON("{""tracks"":[{""track_id"":31,""title"":""T1"",""album_id"":9,""duration_ms"":""215000"",""play_count"":4,""image_url"":""/i.png""},{""id"":32,""name"":""T2""},{""id"":33,""title"":""  ""},{""title"":""No id""}]}"))
    tmEq("top tracks kept", tops.Count(), 2)
    tmEq("top track duration text", tops[0].durationMs, 215000&)
    tmEq("top track name fallback", tops[1].title, "T2")
    ' (duration_ms ?: duration).toLongOrNull(): a present
    ' duration_ms wins outright — junk or fractional text
    ' yields NO duration and never falls back
    tops2 = muParseTopTracks(ParseJSON("{""tracks"":[{""id"":41,""title"":""J"",""duration_ms"":""abc"",""duration"":5000},{""id"":42,""title"":""F"",""duration_ms"":""215000.5"",""duration"":5000},{""id"":43,""title"":""D"",""duration"":5000},{""id"":44,""title"":""E"",""image_url"":"""",""artwork"":""/a.png""}]}"))
    tmEq("top track junk duration_ms blocks", tops2[0].durationMs, -1&)
    tmEq("top track fractional duration_ms blocks", tops2[1].durationMs, -1&)
    tmEq("top track duration fallback when absent", tops2[2].durationMs, 5000&)
    tmEq("top track empty image blocks artwork", tops2[3].imageUrl, "")
    tmCheck("your plays absent", muParseYourPlays(ParseJSON("{}")) = invalid)
    yp = muParseYourPlays(ParseJSON("{""listening"":{""play_count"":50,""plays_30d"":5,""rank"":2,""artists_played"":40,""last_played"":""2026-01-02T03:04:05"",""months"":[{""month"":""2026-01"",""plays"":7}],""top_tracks"":[{""title"":""TT"",""play_count"":3,""track_id"":31}]}}"))
    tmEq("your plays count", yp.playCount, 50)
    tmEq("your plays rank", yp.rank, 2)
    tmEq("your plays artists played", yp.artistsPlayed, 40)
    yp2 = muParseYourPlays(ParseJSON("{""listening"":{""play_count"":3}}"))
    tmEq("your plays rank absent", yp2.rank, -1)
    tmEq("your plays artists played absent", yp2.artistsPlayed, -1)
    tmEq("your plays month", yp.months[0].plays, 7)
    tmEq("your plays top track", yp.topTracks[0].trackId, 31)
    more = muParseAlbumMore(ParseJSON("{""featured_on"":[{""id"":3,""name"":""P"",""track_count"":10,""matched_tracks"":2}],""similar_albums"":[{""id"":4,""title"":""S"",""artist_name"":""SA"",""year"":1999,""reason"":""Because""}]}"))
    tmEq("album more featured", more.featuredOn.Count(), 1)
    tmEq("playlist line matched", muAlbumMorePlaylistLine(more.featuredOn[0]), "2 songs from it")
    tmEq("playlist line one from it", muAlbumMorePlaylistLine({ matchedTracks: 1, trackCount: 9 }), "1 song from it")
    tmEq("playlist line total one", muAlbumMorePlaylistLine({ matchedTracks: 0, trackCount: 1 }), "1 song")
    tmEq("playlist line total many", muAlbumMorePlaylistLine({ matchedTracks: 0, trackCount: 6 }), "6 songs")
    tmEq("similar subtitle year", muSimilarAlbumSubtitle(more.similarAlbums[0]), "SA · 1999")
    tmEq("similar subtitle reason", muSimilarAlbumSubtitle({ artistName: "SA", year: -1, reason: "Because" }), "Because")
end sub

sub tmTestPlaylists()
    pls = muParsePlaylists(ParseJSON("{""yours"":[{""id"":42,""name"":""Mine"",""track_count"":3,""cover_tiles"":[""/a.jpg""]},{""id"":""abc"",""name"":""Liked Songs""}],""mirrored"":[{""id"":7,""name"":""Theirs"",""kind"":""mirrored""}]}"))
    tmEq("playlists yours", pls.yours.Count(), 2)
    tmEq("playlists mirrored", pls.mirrored.Count(), 1)
    tmEq("playlists all concat", pls.all.Count(), 3)
    tmEq("playlist numeric id string", pls.yours[0].idStr, "42")
    tmEq("playlist kind default", pls.yours[0].kind, "yours")
    tmEq("playlist kind mirrored", pls.mirrored[0].kind, "mirrored")
    tmCheck("playlist detail null", muParsePlaylistDetail(ParseJSON("{""playlist"":null}")) = invalid)
    ' PlaylistDetail.id is a required Int
    tmCheck("playlist detail missing id", muParsePlaylistDetail(ParseJSON("{""playlist"":{""name"":""Mine""}}")) = invalid)
    tmCheck("playlist detail non-numeric id", muParsePlaylistDetail(ParseJSON("{""playlist"":{""id"":""abc"",""name"":""Mine""}}")) = invalid)
    pd = muParsePlaylistDetail(ParseJSON("{""playlist"":{""id"":""42"",""name"":""Mine"",""description"":""D"",""songs"":[{""title"":""T"",""artist"":""A"",""album"":""AL"",""track_id"":31,""album_id"":9,""duration_ms"":215000},{""title"":""T2"",""artist"":""A2""}]}}"))
    tmEq("playlist detail songs", pd.songs.Count(), 2)
    tmEq("playlist song track id", pd.songs[0].trackId, 31)
    tmEq("playlist song no track id", pd.songs[1].trackId, -1)
    tmEq("playlist song duration", pd.songs[0].durationMs, 215000&)
    ' a plain Long duration_ms never truncates: a
    ' fractional value reads as absent
    pdFrac = muParsePlaylistDetail(ParseJSON("{""playlist"":{""id"":7,""name"":""F"",""songs"":[{""title"":""T"",""duration_ms"":215000.5}]}}"))
    tmEq("playlist song fractional duration absent", pdFrac.songs[0].durationMs, -1&)
    dd = muParseDiscoverDetail(ParseJSON("{""playlist"":{""key"":""flow"",""name"":""Flow"",""songs"":[{""title"":""T"",""artist"":""A"",""track_id"":1}]}}"))
    tmEq("discover detail name", dd.name, "Flow")
    disc = muParseDiscoverPlaylists(ParseJSON("{""sections"":[{""label"":""Daily"",""playlists"":[{""key"":""daily-1"",""name"":""D1"",""blurb"":""B"",""track_count"":9,""cover_tiles"":["""",""null"",""/c.jpg""]}]},{""label"":"""",""playlists"":[{""key"":""flow"",""title"":""Flow"",""cover_url"":""/f.jpg""}]}]}"))
    tmEq("discover parsed", disc.Count(), 2)
    tmEq("discover label", disc[0].sectionLabel, "Daily")
    tmEq("discover subtitle blurb", disc[0].subtitle, "B")
    tmEq("discover cover from tile", disc[0].coverUrl, "/c.jpg")
    tmEq("discover tiles filtered", disc[0].coverTiles.Count(), 1)
    tmEq("discover title fallback", disc[1].title, "Flow")
    flat = muParseDiscoverPlaylists(ParseJSON("{""playlists"":[{""key"":""k"",""name"":""N""},{""name"":""No key""}]}"))
    tmEq("discover flat form", flat.Count(), 1)
    ' a present name is taken as-is: an empty name is kept
    ' and blocks the title fallback; same for blurb over
    ' subtitle
    discEmpty = muParseDiscoverPlaylists(ParseJSON("{""playlists"":[{""key"":""k"",""name"":"""",""title"":""T""},{""key"":""k2"",""name"":""N2"",""blurb"":"""",""subtitle"":""S""}]}"))
    tmEq("discover empty name kept", discEmpty.Count(), 2)
    tmEq("discover empty name value", discEmpty[0].title, "")
    tmEq("discover empty blurb blocks subtitle", discEmpty[1].subtitle, "")
    groups = muGroupDiscover(disc)
    tmEq("discover groups", groups.Count(), 2)
    tmEq("discover group blank label", groups[1].label, "Made for you")
end sub

sub tmTestChannels()
    ' fetchMusicChannels: tuple entries land in BOTH the
    ' id list and trackItems; bare ids land in the id list
    ' only; the count falls back to the id list's size
    chs = muParseMusicChannels(ParseJSON("{""channels"":[{""id"":""genre:rock"",""name"":""Rock"",""kind"":""vibe"",""tracks"":[[31,""T1"",""A1"",215,9],33]},{""id"":""artist:5"",""count"":12,""tracks"":[]}]}"))
    tmEq("channels parsed", chs.Count(), 2)
    tmEq("channel kind", chs[0].kind, "vibe")
    tmEq("channel count from ids", chs[0].count, 2)
    tmEq("channel ids include bare", chs[0].ids.Count(), 2)
    tmEq("channel items tuples only", chs[0].trackItems.Count(), 1)
    tmEq("channel tuple title", chs[0].trackItems[0].title, "T1")
    tmEq("channel tuple seconds", chs[0].trackItems[0].durationSec, 215)
    tmEq("channel tuple album", chs[0].trackItems[0].albumId, 9)
    tmEq("channel name default kind", chs[1].kind, "genre")
    tmEq("channel explicit count", chs[1].count, 12)
    ' an object-form entry fails the whole fetch, as
    ' Android's jsonPrimitive read throws
    chsObj = muParseMusicChannels(ParseJSON("{""channels"":[{""id"":""c"",""tracks"":[{""track_id"":32,""title"":""T2""}]}]}"))
    tmEq("channel object entry fails fetch", chsObj.Count(), 0)
end sub

sub tmTestGridLayout()
    tmEq("grid albums cols", muGridCols(866, 176, 14), 4)
    tmEq("grid artists cols", muGridCols(866, 144, 14), 5)
    tmEq("grid playlists cols", muGridCols(866, 128, 12), 6)
    tmEq("grid narrow one col", muGridCols(100, 176, 14), 1)
    tmEq("grid album cell", muGridCellW(1732, 4, 28), 412)
    tmEq("grid artist cell", muGridCellW(1732, 5, 28), 324)
    tmEq("grid playlist cell", muGridCellW(1732, 6, 24), 268)
    tmEq("grid one cell", muGridCellW(1732, 1, 28), 1732)
end sub

sub tmTestFormats()
    tmEq("duration absent", muFormatDuration(-1&), "")
    tmEq("duration zero", muFormatDuration(0&), "")
    tmEq("duration seconds", muFormatDuration(45&), "0:45")
    tmEq("duration boundary seconds", muFormatDuration(10000&), "166:40")
    tmEq("duration ms", muFormatDuration(215000&), "3:35")
    tmEq("duration hour", muFormatDuration(3600000&), "60:00")
    tracks = [tmTrack("{""duration"":180000}"), tmTrack("{""duration"":240000}"), tmTrack("{}")]
    tmEq("total runtime minutes", muFormatTotalRuntime(tracks), "7 min")
    tracks2 = [tmTrack("{""duration"":3600000}"), tmTrack("{""duration"":1800000}")]
    tmEq("total runtime hours", muFormatTotalRuntime(tracks2), "1h 30m")
    tmEq("total runtime empty", muFormatTotalRuntime([]), "")
    tmEq("bytes zero", muFormatBytes(0&), "")
    tmEq("bytes mb", muFormatBytes(524288000&), "500 MB")
    tmEq("bytes gb", muFormatBytes(2147483648&), "2.00 GB")
    tmEq("bytes gb frac", muFormatBytes(1610612736&), "1.50 GB")
    tmEq("artist meta both", muFormatArtistMeta(2, 9), "2 albums · 9 tracks")
    tmEq("artist meta one album", muFormatArtistMeta(1, 0), "1 album")
    tmEq("artist meta tracks only", muFormatArtistMeta(0, 1), "1 tracks")
    tmEq("artist meta none", muFormatArtistMeta(0, 0), "Artist")
    tmEq("count label albums more", muCountLabel("albums", 40, true), "40+ albums")
    tmEq("count label playlists", muCountLabel("playlists", 5, false), "5 playlists")
end sub

sub tmTestSorts()
    albums = muSortOptions("albums")
    tmEq("sort label", muSortLabel(albums, "year_desc"), "Newest first")
    tmEq("sort label fallback", muSortLabel(albums, "bogus"), "Recently added")
    tmEq("sort next", muSortNextKey(albums, "added"), "title")
    tmEq("sort next wraps", muSortNextKey(albums, "year_asc"), "added")
    tmEq("sort next unknown", muSortNextKey(albums, "bogus"), "added")
    tmEq("sort artists first", muSortOptions("artists")[0].key, "name")
    tmEq("sort artists name label", muSortOptions("artists")[0].label, "A to Z")
    tmEq("sort songs recent", muSortOptions("songs")[1].key, "recent")
    tmEq("sort songs title label", muSortOptions("songs")[0].label, "A to Z")
end sub

sub tmTestPlayables()
    base = "http://srv:8008"
    song = muParseSong(ParseJSON("{""id"":7,""title"":""S"",""artist_name"":""A"",""album_title"":""AL"",""album_id"":3,""duration"":215000}"))
    p = muSongPlayable(base, song)
    tmEq("song playable type", p.itemType, "track")
    tmEq("song playable stream", p.streamUrl, "http://srv:8008/api/player/stream/track/7")
    tmEq("song playable art", p.artwork, "http://srv:8008/api/library/v2/artwork/album/3?size=thumb")
    ' the subtitle is the artist alone (no album)
    tmEq("song playable subtitle", p.subtitle, "A")
    tmEq("song playable parent", p.parentId, "3")
    songNoArtist = muParseSong(ParseJSON("{""id"":8,""title"":""S2""}"))
    tmEq("song playable subtitle unknown", muSongPlayable(base, songNoArtist).subtitle, "Unknown Artist")
    songEmptyArtist = muParseSong(ParseJSON("{""id"":9,""title"":""S3"",""artist_name"":""""}"))
    tmEq("song playable subtitle empty stays", muSongPlayable(base, songEmptyArtist).subtitle, "")
    req = muPlayRequest(p, [p], "AUTO")
    tmEq("play request intent", req.startIntent, "AUTO")
    tmEq("play request queue", req.queue.Count(), 1)
    sh = muShuffle([1, 2, 3, 4, 5, 6, 7, 8], 42&)
    tmEq("shuffle keeps count", sh.Count(), 8)
    seen = {}
    for each v in sh
        seen[iplIntStr(v)] = true
    end for
    tmEq("shuffle keeps set", seen.Count(), 8)
    sh2 = muShuffle([1, 2, 3, 4, 5, 6, 7, 8], 42&)
    same = true
    for i = 0 to 7
        if sh[i] <> sh2[i] then same = false
    end for
    tmCheck("shuffle deterministic", same)
end sub

sub tmTestLiked()
    detail = muParsePlaylistDetail(ParseJSON("{""playlist"":{""id"":""1"",""name"":""Liked Songs"",""songs"":[{""title"":""T"",""artist"":""A"",""track_id"":31},{""title"":""T2"",""artist"":""A2""}]}}"))
    state = muLikedSeed(detail)
    tmCheck("liked by id", muIsLiked(state, "31", "A", "T"))
    tmCheck("liked by key", muIsLiked(state, "", "a2", "t2"))
    tmCheck("not liked", not muIsLiked(state, "99", "X", "Y"))
    state.ids["31"] = false
    tmCheck("id verdict wins over key", not muIsLiked(state, "31", "A", "T"))
    muLikedSet(state, "99", "X", "Y", true)
    tmCheck("liked after set", muIsLiked(state, "99", "X", "Y"))
    tmEq("song ref body nulls", muSongRefBody("T", "A", "", true, -1&, false, "", false), "{""tracks"":[{""title"":""T"",""artist"":""A"",""album"":"""",""duration_ms"":null,""lib2_track_id"":null}]}")
    tmEq("song ref body values", muSongRefBody("T", "A", "AL", true, 215000&, true, "42", true), "{""tracks"":[{""title"":""T"",""artist"":""A"",""album"":""AL"",""duration_ms"":215000,""lib2_track_id"":42}]}")
end sub

sub tmTestRequest()
    ald = muParseAlbumDetail(ParseJSON("{""album"":{""id"":9,""title"":""AL"",""year"":1999,""image_url"":""/c.jpg"",""primary_artist"":{""id"":5,""name"":""N""},""tracks"":[]}}"))
    t = tmTrack("{""title"":""T"",""track_number"":3,""disc_number"":2,""duration"":215000}")
    tmEq("request body", muRequestTrackBody(t, ald, 7), "{""title"":""T"",""artist"":""N"",""album"":""AL"",""album_id"":9,""artist_id"":5,""track_id"":null,""track_number"":3,""disc_number"":2,""duration_ms"":215000,""year"":1999,""image_url"":""/c.jpg""}")
    t2 = tmTrack("{""id"":44,""title"":""T2""}")
    tmEq("request body defaults", muRequestTrackBody(t2, ald, 7), "{""title"":""T2"",""artist"":""N"",""album"":""AL"",""album_id"":9,""artist_id"":5,""track_id"":44,""track_number"":7,""disc_number"":1,""duration_ms"":null,""year"":1999,""image_url"":""/c.jpg""}")
    tmEq("request result owned", muParseRequestResult(ParseJSON("{""success"":true,""skipped"":true}")).state, "owned")
    tmEq("request result requested", muParseRequestResult(ParseJSON("{""success"":true,""mode"":""ask""}")).state, "requested")
    tmEq("request result wishlist", muParseRequestResult(ParseJSON("{""success"":true,""mode"":""auto""}")).state, "wishlist")
    err = muParseRequestResult(ParseJSON("{""success"":false,""error"":""Nope""}"))
    tmEq("request result error", err.state, "error")
    tmEq("request result error message", err.message, "Nope")
end sub

function tmAlbum(id as integer, year as integer, artistId as integer, artistName as string, tp as integer, tc as integer) as object
    return {
        id: id, idStr: iplIntStr(id), title: "A" + iplIntStr(id), albumType: "album",
        year: year, imageUrl: "", remoteImageUrl: "", artistId: artistId,
        artistName: artistName, trackCount: tc, tracksPresent: tp
    }
end function

sub tmTestForYou()
    rec = [
        { title: "One", artist: "A", album: "", playedAt: "", imageUrl: "", artistDbId: -1, artistDbIdStr: "" },
        { title: "one", artist: "a", album: "", playedAt: "", imageUrl: "", artistDbId: -1, artistDbIdStr: "" },
        { title: "Two", artist: "B", album: "", playedAt: "", imageUrl: "", artistDbId: -1, artistDbIdStr: "" }
    ]
    tmEq("dedup recent", muDedupRecent(rec).Count(), 2)
    eraAlbums = [tmAlbum(1, 1965, 1, "X", 1, 1), tmAlbum(2, 1967, 1, "X", 1, 1), tmAlbum(3, 1968, 1, "X", 1, 1), tmAlbum(4, 1969, 1, "X", 1, 1), tmAlbum(5, 2001, 1, "X", 1, 1), tmAlbum(6, 2002, 1, "X", 1, 1), tmAlbum(7, 2003, 1, "X", 1, 1)]
    era = muEraRail(eraAlbums)
    tmEq("era title 60s", era.title, "Top Albums of the 60s")
    tmEq("era albums", era.albums.Count(), 4)
    tmCheck("era too small", muEraRail([tmAlbum(1, 1965, 1, "X", 1, 1)]) = invalid)
    era2 = muEraRail([tmAlbum(1, 2001, 1, "X", 1, 1), tmAlbum(2, 2002, 1, "X", 1, 1), tmAlbum(3, 2003, 1, "X", 1, 1), tmAlbum(4, 2004, 1, "X", 1, 1)])
    tmEq("era title 2000s", era2.title, "Top Albums of the 2000s")
    stAll = muEmptyStats()
    stAll.topAlbums = [{ id: 1, idStr: "1", name: "M", artist: "", artistId: -1, artistIdStr: "", playCount: 1, imageUrl: "" }, { id: 2, idStr: "2", name: "A", artist: "", artistId: -1, artistIdStr: "", playCount: 1, imageUrl: "" }]
    month = [{ id: 1, idStr: "1", name: "M", artist: "", artistId: -1, artistIdStr: "", playCount: 1, imageUrl: "" }]
    tmEq("all time minus month", muAllTimeAlbums(stAll, month).Count(), 1)
    tmEq("all time unfiltered when emptied", muAllTimeAlbums(stAll, stAll.topAlbums).Count(), 2)
    detail = muParseArtistDetail(ParseJSON("{""artist"":{""id"":5,""name"":""N"",""genres"":["""","" Rock ""],""about"":{""tags"":[""pop""]},""albums"":[{""id"":1,""tracks_present"":2,""track_count"":3},{""id"":2,""tracks_present"":0,""track_count"":0},{""id"":3,""tracks_present"":0,""track_count"":4}]}}"))
    tmEq("genre seed trims", muGenreSeed(detail), "Rock")
    tmEq("more by owned", muMoreByOwned(detail).Count(), 2)
    genreAlbums = [tmAlbum(10, 2000, 5, "N", 1, 1), tmAlbum(11, 2000, 6, "n", 1, 1), tmAlbum(12, 2000, 7, "Other", 1, 1), tmAlbum(12, 2001, 7, "Other", 1, 1)]
    tmEq("albums like filter", muAlbumsLikeFilter(genreAlbums, detail).Count(), 1)
    tmEq("fans also like filter", muFansAlsoLikeFilter(genreAlbums, detail).Count(), 1)
    st = muEmptyStats()
    st.genres = [{ genre: "Rock", count: 3 }, { genre: "rock", count: 2 }, { genre: "Pop", count: 1 }]
    tmEq("top genres distinct", muTopGenres(st, 2).Count(), 2)
    stG = muEmptyStats()
    stG.genres = [{ genre: " Rock ", count: 3 }, { genre: "rock", count: 2 }, { genre: "   ", count: 9 }, { genre: "Pop", count: 1 }]
    seeds = muTopGenres(stG, 2)
    tmEq("genre seeds trimmed distinct", seeds.Count(), 2)
    tmEq("genre seed trimmed value", seeds[0], "Rock")
    tmEq("genre seed second", seeds[1], "Pop")
    ch = muParseMusicChannels(ParseJSON("{""channels"":[{""id"":""c"",""name"":""Mix"",""kind"":""vibe"",""count"":9,""tracks"":[[1,""T"",""A1"",200,10],[2,""T"",""a1"",200,10],[3,""T"",""A2"",200,11]]}]}"))[0]
    card = muStationCard(ch, "http://srv:8008")
    tmEq("station badge vibe", card.badge, "MIX VIBE")
    tmEq("station headline", card.headline, "A1, A2 & More")
    tmEq("station subtitle", card.subtitle, "Mix · 9 songs")
    tmEq("station tiles distinct", card.tiles.Count(), 2)
    tmEq("settled before press", muSettledVisible(invalid, ["a", "b"]).Count(), 2)
    held = muSettledHold(["a"])
    tmEq("settled after press", muSettledVisible(held, ["a", "b"]).Count(), 1)
    pieces = muMusicOrderedPieces(muMusicDefaultRows())
    tmEq("default pieces count", pieces.Count(), 8)
    tmEq("default pieces first", pieces[0], "recent")
    tmEq("default pieces artists order", pieces[5], "more-by")
    shared = muMusicOrderedPieces([{ id: "heavy-rotation", style: "standard", on: true }, { id: "top-tracks", style: "standard", on: true }])
    tmEq("shared piece drawn once", shared.Count(), 1)
end sub

sub tmTestHub()
    disc = [
        { key: "on-repeat", title: "OR", subtitle: "", trackCount: 5, coverUrl: "", coverTiles: [], sectionLabel: "" },
        { key: "daily-1", title: "D1", subtitle: "", trackCount: 5, coverUrl: "", coverTiles: [], sectionLabel: "" },
        { key: "flow", title: "Flow", subtitle: "Sub", trackCount: 5, coverUrl: "", coverTiles: [], sectionLabel: "" }
    ]
    hero = muHeroPick(disc, [])
    tmEq("hero flow wins", hero.item.key, "flow")
    tmEq("hero badge discover", muHeroBadge(hero), "SOULSYNC MIX · MADE FOR YOU")
    tmEq("hero subtitle own", muHeroSubtitle(hero), "Sub")
    hero2 = muHeroPick([disc[0], disc[1]], [])
    tmEq("hero on-repeat next", hero2.item.key, "on-repeat")
    yours = [{ idStr: "1", name: "P1", kind: "yours", liked: false, trackCount: 2, imageUrl: "", coverTiles: [] }, { idStr: "2", name: "P2", kind: "yours", liked: true, trackCount: 3, imageUrl: "", coverTiles: [] }]
    hero3 = muHeroPick([], yours)
    tmEq("hero liked playlist", hero3.item.idStr, "2")
    tmEq("hero playlist subtitle", muHeroSubtitle(hero3), "3 tracks")
    ' the playlist hero line never singularizes
    heroOne = muHeroPick([], [{ idStr: "9", name: "One", kind: "yours", liked: false, trackCount: 1, imageUrl: "", coverTiles: [] }])
    tmEq("hero playlist subtitle one", muHeroSubtitle(heroOne), "1 tracks")
    tmEq("playlist card subtitle one", muPlaylistCardSubtitle(yours[0]), "2 tracks")
    tmEq("discover card subtitle count", muDiscoverCardSubtitle(disc[0]), "5 tracks")
    tmEq("discover card subtitle mix", muDiscoverCardSubtitle({ key: "k", title: "t", subtitle: "", trackCount: 0, coverUrl: "", coverTiles: [], sectionLabel: "" }), "SoulSync Mix")
    groups = muGroupDiscover(disc)
    chips = muFilterChips(groups, yours, [])
    tmEq("chips count", chips.Count(), 3)
    tmEq("chips yours label", chips[2].label, "Yours (2)")
    items = muFilterItems("yours", groups, yours, [])
    tmEq("filter yours items", items.Count(), 2)
    tmCheck("queue actions rule", muShowsQueueActions(3, true, false) and not muShowsQueueActions(3, false, false) and not muShowsQueueActions(3, true, true) and not muShowsQueueActions(0, true, false))
end sub

sub tmTestDetailDerivations()
    ad = muParseArtistDetail(ParseJSON("{""artist"":{""id"":5,""name"":""N"",""total_size_bytes"":2147483648,""genres"":[""Rock"",""Pop""],""style"":""Alt"",""mood"":""Calm"",""label"":""Lab"",""about"":{""bio"":""B"",""tags"":[""Rock"",""Live""]},""albums"":[{""id"":1,""title"":""A""},{""id"":2,""title"":""B""}],""eps"":[{""id"":3,""title"":""E""}],""singles"":[]}}"))
    tmEq("release summary", muReleaseSummary(ad), "2 Albums · 1 EP · 2.00 GB")
    tmEq("about tags", muAboutTags(ad).Count(), 4)
    tmEq("about tags first", muAboutTags(ad)[0], "Rock")
    tmEq("disc groups", muDiscGroups(ad).Count(), 2)
    tmEq("artist hero fallback id", muArtistHeroUrl("http://srv:8008", ad), "http://srv:8008/api/library/v2/artwork/album/1?size=thumb")
    ald = muParseAlbumDetail(ParseJSON("{""album"":{""id"":9,""title"":""AL"",""album_type"":""album"",""year"":1999,""total_size_bytes"":524288000,""primary_artist"":{""id"":5,""name"":""N""},""tracks"":[{""id"":1,""title"":""T1"",""file_count"":1,""duration"":180000,""disc_number"":1,""file"":{""format"":""FLAC"",""bitrate"":1000000}},{""id"":2,""title"":""T2"",""duration"":240000,""disc_number"":2,""file"":{""format"":""FLAC"",""bitrate"":900000}},{""title"":""T3"",""disc_number"":2}]}}"))
    tmCheck("an ep is an EP", muAlbumKind("ep") = "EP" and muAlbumKind("album") = "Album" and muAlbumKind("Single") = "Single")
    today = { y: 2026, m: 1, d: 1 }
    before = { y: 2025, m: 12, d: 31 }
    tmEq("last played today", muLastPlayed(today, today, before), "Last played today")
    tmEq("last played yesterday, another year", muLastPlayed(before, today, before), "Last played yesterday")
    tmEq("last played this year", muLastPlayed({ y: 2026, m: 3, d: 9 }, { y: 2026, m: 5, d: 2 }, { y: 2026, m: 5, d: 1 }), "Last played Mar 9")
    tmEq("last played long ago", muLastPlayed({ y: 2024, m: 3, d: 9 }, today, before), "Last played Mar 9, 2024")
    tmEq("album meta line", muAlbumMetaLine(ald, 1), "Album · 1999 · 1/3 tracks · 7 min · 500 MB")
    badge = muAudioBadge(ald.tracks)
    tmEq("audio badge lossless", badge.text, "LOSSLESS · FLAC · 950 kbps")
    tmCheck("audio badge flag", badge.lossless)
    tmCheck("audio badge none", muAudioBadge([tmTrack("{""id"":1}")]) = invalid)
    ' no positive bitrate anywhere: the badge is the
    ' format alone (listOfNotNull drops the bitrate part)
    badgeNoBr = muAudioBadge([tmTrack("{""file"":{""format"":""FLAC""}}"), tmTrack("{""file"":{""format"":""FLAC"",""bitrate"":0}}")])
    tmEq("audio badge no bitrate", badgeNoBr.text, "LOSSLESS · FLAC")
    mp3 = muAudioBadge([tmTrack("{""file"":{""format"":""mp3"",""bitrate"":320000}}")])
    tmEq("audio badge mp3", mp3.text, "MP3 · 320 kbps")
    heads = muDiscHeaders(ald.tracks)
    tmEq("disc headers count", heads.Count(), 2)
    tmEq("disc header first", heads["0"], "DISC 1")
    tmEq("disc header second", heads["1"], "DISC 2")
    tmEq("disc headers single", muDiscHeaders([tmTrack("{""disc_number"":1}"), tmTrack("{""disc_number"":1}")]).Count(), 0)
    ' thisDisc (discNumber ?: 1) compares against the RAW
    ' previous value: [1, null] heads nothing past index
    ' 0, and [1, null, 2] heads the 2 (1 != null)
    headsNull = muDiscHeaders([tmTrack("{""disc_number"":1}"), tmTrack("{}"), tmTrack("{""disc_number"":2}")])
    tmEq("disc headers null sequence count", headsNull.Count(), 2)
    tmCheck("disc headers null no middle head", not headsNull.DoesExist("1"))
    tmEq("disc headers null last head", headsNull["2"], "DISC 2")
    tmEq("disc headers one-null pair", muDiscHeaders([tmTrack("{""disc_number"":1}"), tmTrack("{}")]).Count(), 0)
    playables = muPlayableTracks("http://srv:8008", ald, "http://srv:8008/cover.jpg")
    tmEq("playable tracks owned only", playables.Count(), 2)
    tmEq("playable track subtitle artist", playables[0].subtitle, "N")
end sub

sub mucTestCoverSize()
    apple = "https://is1-ssl.mzstatic.com/image/thumb/Music124/v4/d8/e3/a5/d8e3-26/886448741190.jpg/"
    tmEq("cover: apple original", rkCoverSize(apple + "3000x3000bb.jpg"), apple + "600x600bb.jpg")
    tmEq("cover: apple small stays", rkCoverSize(apple + "300x300bb.jpg"), apple + "300x300bb.jpg")
    tmEq("cover: apple without a size", rkCoverSize("https://is1-ssl.mzstatic.com/a/b.png"), "https://is1-ssl.mzstatic.com/a/b.png")
    dz = "https://cdn-images.dzcdn.net/images/cover/37788af586/"
    tmEq("cover: deezer", rkCoverSize(dz + "1000x1000-000000-80-0-0.jpg"), dz + "500x500-000000-80-0-0.jpg")
    tmEq("cover: beatport", rkCoverSize("https://geo-media.beatport.com/image_size/1400x1400/439d.jpg"), "https://geo-media.beatport.com/image_size/500x500/439d.jpg")
    caa = "https://coverartarchive.org/release-group/21159e3f/front"
    tmEq("cover: archive original", rkCoverSize(caa), caa + "-500")
    tmEq("cover: archive sized", rkCoverSize(caa + "-500"), caa + "-500")
    sp = "https://i.scdn.co/image/ab67616d0000"
    tmEq("cover: spotify original", rkCoverSize(sp + "82c19cd48ea5"), sp + "b2739cd48ea5")
    tmEq("cover: spotify sized", rkCoverSize(sp + "b2739cd48ea5"), sp + "b2739cd48ea5")
    tmEq("cover: spotify small", rkCoverSize(sp + "1e029cd48ea5"), sp + "1e029cd48ea5")
    tmEq("cover: ours untouched", rkCoverSize("http://192.168.1.2:8008/api/library/v2/artwork/album/5?size=thumb"), "http://192.168.1.2:8008/api/library/v2/artwork/album/5?size=thumb")
    tmEq("cover: none", rkCoverSize(""), "")
end sub

sub mucTestSongCover()
    base = "http://s:8008"
    here = muParsePlaylistTrackItem({ title: "A", artist: "x", track_id: 4, album_id: 7, image_url: "https://i.scdn.co/image/a" })
    gone = muParsePlaylistTrackItem({ title: "B", artist: "x", track_id: invalid, image_url: "https://i.scdn.co/image/b" })
    bare = muParsePlaylistTrackItem({ title: "C", artist: "x" })
    tmEq("song cover: its album here", muSongCover(base, here, "list"), hmAlbumArtwork(base, 7))
    tmEq("song cover: the one it came with", muSongCover(base, gone, "list"), "https://i.scdn.co/image/b")
    tmEq("song cover: else the playlist's", muSongCover(base, bare, "list"), "list")
end sub
