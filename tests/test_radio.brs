' test_radio.brs: desktop-harness tests for source/player/radiologic.brs, what
' plays when nobody picked the next song: a radio from anything, the songs
' that follow a queue running low, the sheet's menu.
'
' Run from the harness directory:
'   ./run.sh ~/workspace/soulsync-roku/source/connect/codecs.brs \
'            ~/workspace/soulsync-roku/source/player/nodeutil.brs \
'            ~/workspace/soulsync-roku/source/connect/iplabel.brs \
'            ~/workspace/soulsync-roku/source/player/homelogic.brs \
'            ~/workspace/soulsync-roku/source/player/musiclogic.brs \
'            ~/workspace/soulsync-roku/source/player/radiologic.brs \
'            ~/workspace/soulsync-roku/tests/test_radio.brs
' All files share one scope; this file's main() is the entry point.

function trState() as object
    if m.tr = invalid then m.tr = { passed: 0, failed: 0 }
    return m.tr
end function

sub trCheck(name as string, cond as boolean)
    st = trState()
    if cond
        st.passed = st.passed + 1
        print "PASS "; name
    else
        st.failed = st.failed + 1
        print "FAIL "; name
    end if
end sub

sub trEq(name as string, got as dynamic, want as dynamic)
    ok = false
    if rkType(got) = rkType(want) or (rkType(got) <> "roAssociativeArray" and rkType(want) <> "roAssociativeArray")
        if got <> invalid and want <> invalid then ok = (got = want)
        if got = invalid and want = invalid then ok = true
    end if
    trCheck(name, ok)
    if not ok
        print "   got:  "; got
        print "   want: "; want
    end if
end sub

' a queue of songs by number, and the order they play in
function trQueue(ids as object) as object
    out = []
    for each id in ids
        out.Push({ itemType: "track", itemId: id, title: "s" + id, subtitle: "a", partyId: "" })
    end for
    return out
end function

function trIds(items as object) as string
    out = ""
    for each p in items
        if out <> "" then out = out + ","
        out = out + p.itemId
    end for
    return out
end function

function trPlain(n as integer) as object
    out = []
    for i = 0 to n - 1
        out.Push(i)
    end for
    return out
end function

function trOrder(order as object) as string
    out = ""
    for each i in order
        if out <> "" then out = out + ","
        out = out + iplIntStr(i)
    end for
    return out
end function

sub main()
    trTestAsking()
    trTestAnswer()
    trTestOldServer()
    trTestWants()
    trTestKeepGoing()
    trTestMore()
    trTestShuffle()
    trTestTrim()
    trTestAdventure()
    trTestMenu()
    trTestAddSets()
    st = trState()
    print "RADIO: "; st.passed; " passed, "; st.failed; " failed"
end sub

sub trTestAsking()
    trEq("a song's radio", rdSongPath("42", 50, [], []), "/api/player/music/radio/42?count=50")
    trEq("going on names what was heard and what is queued", rdSongPath("42", 10, ["7", "8"], ["1", "2", "3"]), "/api/player/music/radio/42?count=10&recent=7,8&exclude=1,2,3")
    trEq("an album's radio", rdSetPath("album", "9", 50), "/api/player/music/radio/album/9?count=50")
    trEq("an artist's radio", rdSetPath("artist", "9", 50), "/api/player/music/radio/artist/9?count=50")
    trEq("a playlist's radio", rdSetPath("playlist", "9", 50), "/api/player/music/radio/playlist/9?count=50")
    trEq("no radio from a mix", rdSetPath("mix", "9", 50), "")
    trEq("no radio from a name", rdSetPath("album", "abc", 50), "")
end sub

sub trTestAnswer()
    base = "http://server:8008"
    data = ParseJson("{""success"":true,""kind"":""sonic"",""seed"":{""track_id"":1,""title"":""Seed"",""artist"":""A"",""album_id"":7},""tracks"":[{""track_id"":2,""title"":""B"",""artist"":""C"",""duration_ms"":123000,""album_id"":3},{""track_id"":1,""title"":""Seed""},{""title"":""no id""},{""track_id"":5,""title"":""  ""}]}")
    radio = rdParseRadio(data)
    trEq("kind", radio.kind, "sonic")
    trEq("seed", radio.seed.title, "Seed")
    trEq("songs without an id or a name are dropped", radio.tracks.Count(), 2)
    q = rdRadioQueue(base, invalid, radio)
    trEq("the seed opens it and comes once", trIds(q), "1,2")
    trCheck("every song is marked", q[0].radio = true and q[1].radio = true)
    trEq("a song is ready to play", q[1].streamUrl, "http://server:8008/api/player/stream/track/2")
    trEq("its art is its album's", q[1].artwork, "http://server:8008/api/library/v2/artwork/album/3?size=thumb")
    trEq("its album is its parent", q[1].parentId, "3")
    own = { itemType: "track", itemId: "2", title: "Mine", subtitle: "x" }
    q2 = rdRadioQueue(base, own, radio)
    trEq("the song it was asked from opens it", trIds(q2), "2,1")
    trEq("as the page knew it", q2[0].title, "Mine")
    none = rdParseRadio(invalid)
    trCheck("no answer is no radio", none.kind = "none" and none.tracks.Count() = 0 and none.seed = invalid)
    trEq("nothing to play from nothing", rdRadioQueue(base, invalid, none).Count(), 0)
    trEq("words: sonic", rdRadioWords("song", "sonic", "Seed Song"), "Sonic radio from “Seed Song”")
    trEq("words: its artist's songs", rdRadioWords("song", "artist", "Seed Song"), "Artist radio from “Seed Song”")
    trEq("words: a set", rdRadioWords("album", "sonic", "LP"), "Radio from “LP”")
    trEq("words: a set by its artist", rdRadioWords("artist", "artist", "Her"), "Radio from “Her”")
    trEq("words: none", rdRadioWords("song", "none", "Seed Song"), "No songs to make a radio from “Seed Song”")
    trEq("words: no name", rdRadioWords("song", "sonic", " "), "Sonic radio from this song")
    trEq("words: a set with no name", rdRadioWords("playlist", "none", ""), "No songs to make a radio from this playlist")
    trEq("words: failed", rdRadioFailed("X"), "Couldn't start a radio from “X”")
end sub

' before there was a radio from a set: one of its songs is asked for
sub trTestOldServer()
    trEq("an album's songs", rdSetSongsPath("album", "9"), "/api/library/v2/albums/9")
    trEq("an artist's songs", rdSetSongsPath("artist", "9"), "/api/player/music/artist/9/top")
    trEq("a playlist's songs", rdSetSongsPath("playlist", "9"), "/api/player/playlists/9")
    ids = rdSetSongIds("artist", ParseJson("{""tracks"":[{""track_id"":4,""title"":""A""},{""id"":5,""title"":""B""}]}"))
    trCheck("ids from top tracks", ids.Count() = 2 and ids[0] = "4" and ids[1] = "5")
    ids = rdSetSongIds("playlist", ParseJson("{""playlist"":{""id"":1,""name"":""P"",""songs"":[{""title"":""A"",""track_id"":8},{""title"":""gone"",""track_id"":null}]}}"))
    trCheck("ids from a playlist, only the ones here", ids.Count() = 1 and ids[0] = "8")
    trEq("no songs from nothing", rdSetSongIds("playlist", invalid).Count(), 0)
    trEq("no songs from a broken album", rdSetSongIds("album", {}).Count(), 0)
end sub

function trAsk(queue as object, orderPos as integer, repeatMode as string) as string
    return rdWants({ item: queue[orderPos], ahead: rdAhead(queue, trPlain(queue.Count()), orderPos), repeatMode: repeatMode, keepGoing: false, source: false })
end function

sub trTestWants()
    q = rdMark(trQueue(["1", "2", "3", "4"]), "radio")
    trEq("three left is enough", trAsk(q, 0, "off"), "")
    trEq("two left asks", trAsk(q, 1, "off"), "more")
    trEq("the last one asks", trAsk(q, 3, "off"), "more")
    trEq("repeat has its songs", trAsk(q, 3, "all"), "")
    trEq("repeat one has its song", trAsk(q, 3, "one"), "")
    q[3].partyId = "9"
    trEq("not in a watch party", trAsk(q, 3, "off"), "")
    trEq("a plain queue ends", trAsk(trQueue(["1"]), 0, "off"), "")
    pod = rdMark(trQueue(["1", "2"]), "radio")
    pod[1].itemType = "podcast_episode"
    trEq("not in front of a podcast", trAsk(pod, 0, "off"), "")
    trEq("not after one", trAsk(pod, 1, "off"), "")
    trEq("nothing playing asks nothing", rdWants({ item: invalid, ahead: { n: 0, songs: true }, repeatMode: "off", keepGoing: true, source: true }), "")
end sub

' the profile wants the music to go on when its queue runs out
sub trTestKeepGoing()
    q = trQueue(["1", "2", "3", "4"])
    st = { item: q[3], ahead: rdAhead(q, trPlain(4), 3), repeatMode: "off", keepGoing: true, source: false }
    trEq("a plain queue goes on", rdWants(st), "more")
    trEq("with songs that say why", rdMoreMark(q[3]), "similar")
    trEq("a radio's stay the radio's", rdMoreMark({ radio: true }), "radio")
    st.repeatMode = "all"
    trEq("not while it repeats", rdWants(st), "")
    st.repeatMode = "off"
    for each kind in ["podcast_episode", "audiobook", "movie", "music_video"]
        st.item = { itemType: kind, itemId: "1", partyId: "", radio: false }
        trEq("not after a " + kind, rdWants(st), "")
    end for
    q[3].partyId = "5"
    st.item = q[3]
    trEq("not in a watch party's queue", rdWants(st), "")
    q = trQueue(["1", "2", "3", "4", "5"])
    q[3].similar = true
    q[4].similar = true
    order = trPlain(5)
    trEq("the head counts what was picked", rdQueueHead(rdNextCounts(q, order, 0)), "Up next · 2")
    trEq("the first song nobody picked", rdSimilarAt(q, order, 0), 2)
    trEq("none are picked", rdQueueHead(rdNextCounts(q, order, 2)), "More like this")
    trEq("the head says it then", rdSimilarAt(q, order, 2), -1)
    trEq("nothing is next", rdQueueHead(rdNextCounts(q, order, 4)), "Up next · 0")
    trEq("a queue all picked", rdSimilarAt(trQueue(["1", "2"]), trPlain(2), 0), -1)
    trEq("its place in the queue", rdTrackOf(q, 1), "Track 2 of 3")
    trEq("past the end it has none", rdTrackOf(q, 3), "")
    trEq("nor in a radio", rdTrackOf(rdMark(trQueue(["1", "2"]), "radio"), 0), "")
    trEq("nor alone", rdTrackOf(trQueue(["1"]), 0), "")
    carried = rdCarry(trQueue(["8"]), { playlistId: "4" })
    trEq("they count as the playlist's plays would", carried[0].playlistId, "4")
end sub

sub trTestMore()
    q = trQueue(["10", "11", "12", "13", "14", "15", "16"])
    order = [6, 5, 4, 3, 2, 1, 0]
    heard = rdHeard(q, order, 5, 5)
    trEq("heard last first, in the order it played", hmJoinParts(heard, ","), "11,12,13,14,15")
    q[1].itemId = "missing:a|b"
    trEq("a song that isn't in the library leads nowhere", hmJoinParts(rdHeard(q, order, 5, 5), ","), "12,13,14,15,16")
    trEq("the path from there", rdMorePath(q, order, 5), "/api/player/music/radio/12?count=10&recent=13,14,15,16&exclude=16,15,14,13,12,10")
    trEq("no library song, no path", rdMorePath([{ itemType: "track", itemId: "missing:x" }], [0], 0), "")
    trEq("only so many are named", rdKnown(q, 2).Count(), 2)
    fresh = rdFresh(q, trQueue(["12", "20", "20", "21"]))
    trEq("the same song twice comes once", trIds(fresh), "20,21")
    rdAppend(q, order, fresh)
    trEq("they go at the end of the queue", trIds(q), "10,missing:a|b,12,13,14,15,16,20,21")
    trEq("and of the order", trOrder(order), "6,5,4,3,2,1,0,7,8")
end sub

' shuffle the whole library, or all an artist has
sub trTestShuffle()
    base = "http://s"
    lib = rdShuffleSource("")
    trEq("it starts at the start", rdShufflePath(lib, 100), "/api/library/v2/songs/shuffle?after=0&count=100")
    trEq("an artist's", rdShufflePath(rdShuffleSource("9"), 100), "/api/library/v2/songs/shuffle?after=0&count=100&artist=9")
    got = rdParseShuffle(base, ParseJson("{""success"":true,""songs"":[{""id"":4,""title"":""A"",""artist_name"":""X"",""album_id"":3},{""id"":5,""title"":""B""}],""seed"":""ab12"",""next"":""9.1234""}"), lib)
    trEq("a batch", trIds(got.items), "4,5")
    trEq("ready to play", got.items[0].streamUrl, "http://s/api/player/stream/track/4")
    trEq("goes on from its place", rdShufflePath(got.source, 50), "/api/library/v2/songs/shuffle?after=9.1234&count=50&seed=ab12")
    trEq("and stays with its artist", rdParseShuffle(base, ParseJson("{""songs"":[],""seed"":""a"",""next"":""1.2""}"), rdShuffleSource("9")).source.artist, "9")
    done = rdParseShuffle(base, ParseJson("{""songs"":[{""id"":4,""title"":""A""}],""seed"":""ab12"",""next"":null}"), got.source)
    trCheck("every song came: another round, in another order", done.source.after = "0" and done.source.seed = "")
    old = rdParseShuffle(base, ParseJson("{""success"":true,""songs"":[{""id"":4,""title"":""A""}]}"), lib)
    trCheck("an older server gives some at random each time", old.items.Count() = 1 and old.source.after = "0" and old.source.seed = "")
    trCheck("but can't keep to an artist", rdParseShuffle(base, ParseJson("{""songs"":[{""id"":4,""title"":""A""}]}"), rdShuffleSource("9")) = invalid)
    trCheck("no answer is no shuffle", rdParseShuffle(base, invalid, lib) = invalid and rdParseShuffle(base, {}, lib) = invalid)
    q = trQueue(["1", "2", "3", "4"])
    trEq("a new round doesn't open with what was just heard", trIds(rdNewRound(q, trPlain(4), 3, trQueue(["4", "9", "1", "8"]))), "9,8,4,1")
    ids = []
    for i = 1 to 40
        ids.Push(iplIntStr(i))
    end for
    trEq("what was heard a while ago may come again", trIds(rdNewRound(trQueue(ids), trPlain(40), 39, trQueue(["40", "5", "21"]))), "5,40,21")
    q = trQueue(["1", "2", "3", "4"])
    st = { item: q[1], ahead: rdAhead(q, trPlain(4), 1), repeatMode: "off", keepGoing: true, source: true }
    trEq("a shuffle asks for its own next ones", rdWants(st), "batch")
    st.repeatMode = "all"
    trEq("repeating it changes nothing", rdWants(st), "batch")
    st.repeatMode = "one"
    trEq("one song on repeat needs none", rdWants(st), "")
end sub

sub trTestTrim()
    ids = []
    for i = 1 to 160
        ids.Push(iplIntStr(i))
    end for
    q = trQueue(ids)
    trCheck("a short queue is left alone", rdTrimPlayed(trQueue(["1", "2"]), [0, 1], 1) = invalid)
    trCheck("so is one that hasn't played much", rdTrimPlayed(q, trPlain(160), 50) = invalid)
    t = rdTrimPlayed(q, trPlain(160), 150)
    trEq("what played long ago goes", t.queue.Count(), 60)
    trEq("the same song plays on", t.queue[t.order[t.orderPos]].itemId, "151")
    trEq("so does the one after", t.queue[t.order[t.orderPos + 1]].itemId, "152")
    back = []
    for i = 159 to 0 step -1
        back.Push(i)
    end for
    t = rdTrimPlayed(q, back, 150)
    trEq("shuffled: the same song plays on", t.queue[t.order[t.orderPos]].itemId, "10")
    trEq("shuffled: the last one is still last", t.queue[t.order[t.order.Count() - 1]].itemId, "1")
    trEq("shuffled: the order is as long as the queue", t.order.Count(), t.queue.Count())
end sub

sub trTestAdventure()
    adv = rdParseAdventure({ kind: "path", reason: "", tracks: [{ id: 1, title: "From" }, { id: 2, title: "Mid" }, { id: 3, title: "To" }] })
    trCheck("adventure parse", adv.tracks.Count() = 3 and rdAdventurePlayable(adv))
    trEq("adventure journey line", rdAdventureText(adv, "To"), "A journey of 3 songs to “To”")
    trEq("adventure not analysed", rdAdventureText(rdParseAdventure({ reason: "not_analysed", tracks: [] }), "To"), "The sound analysis hasn't reached one of these songs yet. Try another.")
    trEq("adventure not playable", rdAdventureText(rdParseAdventure({ reason: "not_playable", tracks: [] }), "To"), "That song isn't one this profile can play")
    trEq("adventure no journey", rdAdventureText(rdParseAdventure({ reason: "too_far", tracks: [] }), "To"), "No journey between these two yet")
    trCheck("adventure failed fetch", rdAdventureText(invalid, "To") = "Couldn't plan that journey" and not rdAdventurePlayable(invalid))
    songs = rdAdventureSearch({ songs: [{ id: 10, title: "Hit", artist_name: "A", album_title: "B" }, { id: 11, title: "Skip me" }, { id: 12, title: "Bare" }] }, 11)
    trCheck("search leaves the start out", songs.Count() = 2 and songs[0].id = 10 and songs[1].id = 12)
    trCheck("search song's second line", rdAdventureSongSub(songs[0]) = "A · B" and rdAdventureSongSub(songs[1]) = "")
    trEq("the way asked for", rdAdventurePath("4", "9", 12, []), "/api/player/music/adventure?from=4&to=9&steps=12")
    trEq("another way", rdAdventurePath("4", "9", 20, rdAvoid(["7"], muParseTopTracks({ tracks: [{ id: 4, title: "a" }, { id: 5, title: "b" }, { id: 6, title: "c" }, { id: 9, title: "d" }] }))), "/api/player/music/adventure?from=4&to=9&steps=20&avoid=7,5,6")
    a = muParseTopTracks({ tracks: [{ id: 4, title: "a" }, { id: 5, title: "b" }] })
    b = muParseTopTracks({ tracks: [{ id: 4, title: "a" }, { id: 6, title: "c" }] })
    trCheck("the same way twice isn't another one", rdSameWay(a, a) and not rdSameWay(a, b) and not rdSameWay(a, []))
    long = []
    for i = 1 to 210
        long.Push(iplIntStr(i))
    end for
    trCheck("no more than the server reads", rdAvoid(long, []).Count() = 200 and rdAvoid(long, [])[0] = "11")
    trCheck("lengths go round", rdNextSteps(8) = 12 and rdNextSteps(30) = 8 and rdNextSteps(5) = 8)
    st2 = { from: { id: "4", title: "From" }, dest: invalid, query: "", songs: [], steps: 12, tracks: [], busy: false, note: "" }
    trEq("first where it ends", rdAdventureRows(st2)[0].label, "Find the song to end on")
    st2.query = "hit"
    st2.songs = songs
    trEq("the songs found", trRows(rdAdventureRows(st2)), "find,dest,dest")
    st2.dest = { id: "9", title: "To" }
    st2.busy = true
    rows = rdAdventureRows(st2)
    trCheck("while it's planned", rows[0].note and rows[0].label = "Planning the journey…" and trRows(rows) = "-,steps,again")
    st2.busy = false
    st2.tracks = muParseTopTracks({ tracks: [{ id: 4, title: "a", duration_ms: 90000 }, { id: 5, title: "b", duration_ms: 90000 }] })
    rows = rdAdventureRows(st2)
    trEq("the way there, before it plays", trRows(rows), "play,other,steps,again,song,song")
    trEq("how long it is", rows[0].detail, "2 songs · 3 min")
    st2.tracks = []
    st2.note = "No journey between these two yet"
    trEq("no way", trRows(rdAdventureRows(st2)), "-,again")
    trCheck("search with no answer", rdAdventureSearch(invalid, 1).Count() = 0 and rdAdventureSearch({}, 1).Count() = 0)
end sub

function trRows(rows as object) as string
    out = ""
    for each r in rows
        if out <> "" then out = out + ","
        if r.note = true then out = out + "-" else out = out + r.id
    end for
    return out
end function

' a set's songs, to put them in a queue
sub trTestAddSets()
    base = "http://s"
    trEq("a mix's songs", rdSetSongsPath("mix", "daily mix"), "/api/player/discover-playlists/daily%20mix")
    alb = ParseJson("{""album"":{""id"":9,""title"":""LP"",""primary_artist"":{""id"":3,""name"":""Her""},""tracks"":[{""id"":4,""title"":""A"",""file_count"":1},{""id"":5,""title"":""gone"",""is_missing"":true},{""id"":6,""title"":""B"",""file_count"":1}]}}")
    got = rdSetPlayables(base, { kind: "album", id: "9", title: "LP" }, alb)
    trEq("an album's, the ones here", trIds(got), "4,6")
    got = rdSetPlayables(base, { kind: "artist", id: "9", title: "Her" }, ParseJson("{""tracks"":[{""track_id"":4,""title"":""A""},{""id"":5,""title"":""B"",""artist"":""Him""}]}"))
    trEq("an artist's", trIds(got), "4,5")
    trCheck("say whose they are", got[0].subtitle = "Her" and got[1].subtitle = "Him")
    got = rdSetPlayables(base, { kind: "playlist", id: "12", title: "P" }, ParseJson("{""playlist"":{""id"":12,""name"":""P"",""songs"":[{""title"":""A"",""track_id"":8,""artist"":""X""},{""title"":""gone"",""track_id"":null},{""title"":""B"",""track_id"":9}]}}"))
    trEq("a playlist's, the ones here", trIds(got), "8,9")
    trCheck("they count as its plays", got[0].playlistId = "12" and got[0].mixKey = invalid)
    trEq("nothing from nothing", rdSetPlayables(base, { kind: "playlist", id: "12", title: "P" }, invalid).Count(), 0)
    trEq("nor from a broken mix", rdSetPlayables(base, { kind: "mix", id: "a", title: "P" }, {}).Count(), 0)
end sub

sub trTestMenu()
    trEq("a song while music plays", trRows(rdMenuRows({ kind: "song", id: "4", adding: true }, false)), "playnext,queue,radio,adventure")
    trEq("a song that isn't in the library can still be queued", trRows(rdMenuRows({ kind: "song", id: "missing:x", adding: true }, false)), "playnext,queue")
    trEq("a mix while music plays", trRows(rdMenuRows({ kind: "mix", id: "daily_mix_1", adding: true }, false)), "playnext,queue")
    trEq("an artist while music plays", trRows(rdMenuRows({ kind: "artist", id: "4", adding: true }, false)), "playnext,queue,radio")
    trEq("a friend's album goes in the queue of what plays there", trRows(rdMenuRows({ kind: "album", id: "4", adding: true }, true)), "playnext,queue")
    trEq("nothing plays, nothing to add to", trRows(rdMenuRows({ kind: "album", id: "4", adding: false }, false)), "radio")
    trEq("a song", trRows(rdMenuRows({ kind: "song", id: "4" }, false)), "radio,adventure")
    trEq("an album", trRows(rdMenuRows({ kind: "album", id: "4" }, false)), "radio")
    trEq("a song that isn't in the library", trRows(rdMenuRows({ kind: "song", id: "" }, false)), "")
    trEq("a mix", trRows(rdMenuRows({ kind: "mix", id: "daily_mix_1" }, false)), "")
    trEq("at a friend's", trRows(rdMenuRows({ kind: "song", id: "4" }, true)), "")
    trEq("the page's own rows are first", trRows(rdMenuRows({ kind: "playlist", id: "4", rows: [rdRow("pin", "Pin", "", "star")] }, false)), "pin,radio")
    card = rdCardSpec({ kind: "album", data: { idStr: "7", title: "LP", artistName: "Her" } })
    trCheck("an album's card", card.kind = "album" and card.id = "7" and card.subtitle = "Her")
    trEq("a mix's card", rdCardSpec({ kind: "discover", data: { key: "daily_mix_1", title: "Mix" } }).id, "daily_mix_1")
    trCheck("a card with nothing to do", rdCardSpec({ kind: "hero", hero: {} }) = invalid and rdCardSpec({ kind: "station", data: {} }) = invalid)
end sub
