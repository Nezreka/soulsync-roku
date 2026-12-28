' test_listening.brs — desktop-harness tests for the
' listening milestone's pure logic
' (source/player/listeninglogic.brs): the YouTube / podcast /
' audiobook parsers, the civil date math, BookShelf and
' PodcastShelf, the YouTube shelves / seasons / request
' words, and the play payloads. Cases are drawn from the
' Android unit tests (ListeningShelfTest, YoutubeWatchedTest,
' YoutubeProgressTest, ChaptersParseTest) where they exist.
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
'            ~/workspace/soulsync-roku/source/player/videologic.brs \
'            ~/workspace/soulsync-roku/source/player/musiclogic.brs \
'            ~/workspace/soulsync-roku/source/player/listeninglogic.brs \
'            ~/workspace/soulsync-roku/tests/test_listening.brs
' All files share one scope; this file's main() is the entry point.

function tlState() as object
    if m.tl = invalid then m.tl = { passed: 0, failed: 0 }
    return m.tl
end function

sub tlCheck(name as string, cond as boolean)
    st = tlState()
    if cond
        st.passed = st.passed + 1
        print "PASS "; name
    else
        st.failed = st.failed + 1
        print "FAIL "; name
    end if
end sub

sub tlEq(name as string, got as dynamic, want as dynamic)
    ok = false
    if type(got) = type(want)
        ok = (got = want)
    else if (type(got) = "Integer" or type(got) = "LongInteger") and (type(want) = "Integer" or type(want) = "LongInteger")
        ok = (got = want)
    else if (type(got) = "Float" or type(got) = "Double") and (type(want) = "Float" or type(want) = "Double")
        ok = (got = want)
    end if
    if not ok then print "  got: "; got; " want: "; want
    tlCheck(name, ok)
end sub

sub main()
    print "== parsers: youtube =="
    tlTestYtParsers()
    print "== parsers: podcasts =="
    tlTestPodcastParsers()
    print "== parsers: books =="
    tlTestBookParsers()
    print "== chapters =="
    tlTestChapters()
    print "== request wire =="
    tlTestRequestWire()
    print "== dates =="
    tlTestDates()
    print "== bookshelf =="
    tlTestBookShelf()
    print "== podcastshelf =="
    tlTestPodcastShelf()
    print "== podcast text =="
    tlTestPodcastText()
    print "== youtube derivations =="
    tlTestYtDerivations()
    print "== youtube shelves =="
    tlTestYtShelves()
    print "== youtube seasons =="
    tlTestYtSeasons()
    print "== request labels =="
    tlTestRequestLabels()
    print "== formats =="
    tlTestFormats()
    print "== playables =="
    tlTestPlayables()
    print "== progress helpers =="
    tlTestProgressHelpers()
    print "== watched marks reset the place =="
    tlTestMarkResets()
    st = tlState()
    print ""
    print "LISTENING TESTS: "; st.passed; " passed, "; st.failed; " failed"
    if st.failed = 0 then print "ALL PASS"
end sub

function tlVideo(json as string) as object
    return lnParseYtVideo(ParseJSON(json))
end function

function tlBook(json as string) as object
    return lnParseBook(ParseJSON(json))
end function

function tlEp(json as string) as object
    return lnParsePodcastEpisode(ParseJSON(json))
end function

sub tlTestYtParsers()
    ' YoutubeWatchedTest's channels, value for value
    ov = lnParseYtOverview(ParseJSON("{""channels"":[{""id"":""UC1"",""title"":""Some left"",""video_count"":40,""downloaded_count"":2,""unwatched_count"":12},{""id"":""UC2"",""title"":""All seen"",""video_count"":5,""downloaded_count"":0,""unwatched_count"":0},{""id"":""UC3"",""title"":""Older server"",""downloaded_count"":3},{""id"":""UC4"",""title"":""Lots"",""video_count"":2000,""unwatched_count"":1500}],""downloads"":[],""latest"":[],""videos"":[]}"))
    tlEq("channels parsed", ov.channels.Count(), 4)
    tlEq("badge 12", lnYtChannelBadge(ov.channels[0]), "12")
    tlCheck("some left not all watched", not lnYtChannelAllWatched(ov.channels[0]))
    tlEq("badge none when zero", lnYtChannelBadge(ov.channels[1]), "")
    tlCheck("all seen is all watched", lnYtChannelAllWatched(ov.channels[1]))
    tlCheck("older server has no count", not ov.channels[2].hasUnwatched)
    tlEq("older server badge empty", lnYtChannelBadge(ov.channels[2]), "")
    tlCheck("older server not all watched", not lnYtChannelAllWatched(ov.channels[2]))
    tlEq("badge 999+", lnYtChannelBadge(ov.channels[3]), "999+")
    tlCheck("channel description parses", lnParseYtChannel(ParseJSON("{""id"":""UC7"",""title"":""Desc"",""description"":""About this channel""}")).description = "About this channel")
    tlCheck("channel missing title drops", lnParseYtChannel(ParseJSON("{""id"":""UC9""}")) = invalid)
    tlCheck("channel missing id drops", lnParseYtChannel(ParseJSON("{""title"":""T""}")) = invalid)
    zeroOnly = lnParseYtChannel(ParseJSON("{""id"":""UC5"",""title"":""Empty"",""unwatched_count"":0}"))
    tlCheck("zero count no videos not all watched", not lnYtChannelAllWatched(zeroOnly))

    ' YoutubeProgressTest's channel-page videos
    page = lnParseYtChannelPage(ParseJSON("{""channel"":{""id"":""UC1"",""title"":""Chan""},""videos"":[{""id"":""half"",""title"":""Half"",""duration_seconds"":600,""downloaded"":true,""position_seconds"":150.0,""watched"":false},{""id"":""done"",""title"":""Done"",""duration_seconds"":600,""downloaded"":true,""position_seconds"":0,""watched"":true},{""id"":""old"",""title"":""Older server"",""duration_seconds"":600,""downloaded"":true}]}"))
    tlEq("page channel title", page.channel.title, "Chan")
    tlEq("page videos parsed", page.videos.Count(), 3)
    ' a List<YtVideo> decode is all-or-nothing: one
    ' malformed video fails the whole page, the whole
    ' overview, like decodeFromString
    tlCheck("page bad video fails whole", lnParseYtChannelPage(ParseJSON("{""channel"":{""id"":""UC1"",""title"":""Chan""},""videos"":[{""id"":""ok"",""title"":""Ok""},{""title"":""No id""}]}")) = invalid)
    tlCheck("overview bad channel fails whole", lnParseYtOverview(ParseJSON("{""channels"":[{""id"":""UC1"",""title"":""Chan""},{""title"":""No id""}],""downloads"":[],""latest"":[],""videos"":[]}")) = invalid)
    tlCheck("overview bad video fails whole", lnParseYtOverview(ParseJSON("{""channels"":[],""downloads"":[],""latest"":[{""id"":""l1""}],""videos"":[]}")) = invalid)
    ' required strings accept present-but-empty
    tlCheck("channel empty title survives", lnParseYtChannel(ParseJSON("{""id"":""UC8"",""title"":""""}")) <> invalid)
    tlCheck("video empty title survives", tlVideo("{""id"":""v"",""title"":""""}") <> invalid)
    ' typed fields read strictly: numeric text and
    ' fractional numbers fail instead of coercing
    tlCheck("channel count text fails", lnParseYtChannel(ParseJSON("{""id"":""UC8"",""title"":""T"",""video_count"":""40""}")) = invalid)
    tlCheck("video duration fraction fails", tlVideo("{""id"":""v"",""title"":""T"",""duration_seconds"":1.5}") = invalid)
    tlCheck("video position text fails", tlVideo("{""id"":""v"",""title"":""T"",""position_seconds"":""12""}") = invalid)
    tlCheck("video watched int fails", tlVideo("{""id"":""v"",""title"":""T"",""watched"":1}") = invalid)
    tlCheck("video views text fails", tlVideo("{""id"":""v"",""title"":""T"",""views"":""100""}") = invalid)
    ' channel_id presence: present-empty is a value,
    ' absent is null (the video-request wire reads it)
    tlCheck("video channel id present empty", tlVideo("{""id"":""v"",""title"":""T"",""channel_id"":""""}").hasChannelId)
    tlCheck("video channel id absent", not tlVideo("{""id"":""v"",""title"":""T""}").hasChannelId)
    tlEq("half progress", page.videos[0].progress, 0.25)
    tlEq("done progress none", page.videos[1].progress, -1.0)
    tlCheck("done watched", page.videos[1].watched)
    tlEq("old progress none", page.videos[2].progress, -1.0)
    tlEq("old position default", page.videos[2].positionSeconds, 0.0)
    tlEq("video views absent", page.videos[0].views, -1.0)
    noChan = lnParseYtChannelPage(ParseJSON("{""videos"":[{""id"":""a"",""title"":""A""}]}"))
    tlCheck("page without channel", noChan.channel = invalid)
    tlEq("page without channel videos", noChan.videos.Count(), 1)

    ' the overview fallback chain
    dlFirst = lnParseYtOverview(ParseJSON("{""downloads"":[{""id"":""d1"",""title"":""D1"",""downloaded"":true}],""latest"":[{""id"":""l1"",""title"":""L1""}],""videos"":[{""id"":""v1"",""title"":""V1"",""downloaded"":true},{""id"":""v2"",""title"":""V2""}]}"))
    tlEq("downloads win", dlFirst.downloadedVideos.Count(), 1)
    tlEq("downloads win id", dlFirst.downloadedVideos[0].id, "d1")
    tlEq("allVideos distinct", dlFirst.allVideos.Count(), 4)
    tlEq("screen videos downloads+latest", dlFirst.videos.Count(), 2)
    legacyDl = lnParseYtOverview(ParseJSON("{""downloads"":[],""latest"":[{""id"":""l1"",""title"":""L1""}],""videos"":[{""id"":""v1"",""title"":""V1"",""downloaded"":true},{""id"":""v2"",""title"":""V2""}]}"))
    tlEq("legacy downloaded fallback", legacyDl.downloadedVideos.Count(), 1)
    tlEq("legacy downloaded id", legacyDl.downloadedVideos[0].id, "v1")
    tlEq("screen videos legacy+latest", legacyDl.videos.Count(), 2)
    legacyAll = lnParseYtOverview(ParseJSON("{""downloads"":[],""latest"":[],""videos"":[{""id"":""v1"",""title"":""V1""},{""id"":""v2"",""title"":""V2""}]}"))
    tlEq("legacy whole fallback", legacyAll.downloadedVideos.Count(), 2)
    dup = lnParseYtOverview(ParseJSON("{""downloads"":[{""id"":""x"",""title"":""Dl""}],""latest"":[{""id"":""x"",""title"":""Latest""}],""videos"":[]}"))
    tlEq("screen videos dedup by id", dup.videos.Count(), 1)
    tlEq("screen videos dedup keeps first", dup.videos[0].title, "Dl")
end sub

sub tlTestPodcastParsers()
    subs = lnParsePodcastSubs(ParseJSON("{""podcasts"":[{""id"":1,""feed_url"":""https://f"",""title"":""Show"",""author"":""Au"",""episode_count"":42}]}"))
    tlEq("subs parsed", subs.Count(), 1)
    tlEq("sub idStr", subs[0].idStr, "1")
    tlEq("sub episode count", subs[0].episodeCount, 42)
    tlEq("sub count absent", lnParsePodcastSub(ParseJSON("{""id"":3,""feed_url"":""u"",""title"":""T""}")).episodeCount, -1)
    ' the subs list is all-or-nothing: one malformed sub
    ' fails the whole fetch
    tlCheck("subs bad item fails whole", lnParsePodcastSubs(ParseJSON("{""podcasts"":[{""id"":1,""feed_url"":""https://f"",""title"":""Show""},{""id"":2,""title"":""No feed""}]}")) = invalid)
    tlEq("subs absent key is empty", lnParsePodcastSubs(ParseJSON("{""nope"":1}")).Count(), 0)
    ' required strings accept present-but-empty; the id
    ' reads strictly
    tlCheck("sub empty title survives", lnParsePodcastSub(ParseJSON("{""id"":4,""feed_url"":""u"",""title"":""""}")) <> invalid)
    tlCheck("sub empty feed survives", lnParsePodcastSub(ParseJSON("{""id"":4,""feed_url"":"""",""title"":""T""}")) <> invalid)
    tlCheck("sub id text fails", lnParsePodcastSub(ParseJSON("{""id"":""4"",""feed_url"":""u"",""title"":""T""}")) = invalid)
    ' the hero's presence flags: a present-but-empty
    ' author is present; an absent one is not
    tlCheck("sub author present empty", lnParsePodcastSub(ParseJSON("{""id"":5,""feed_url"":""u"",""title"":""T"",""author"":""""}")).hasAuthor)
    tlCheck("sub author absent", not lnParsePodcastSub(ParseJSON("{""id"":5,""feed_url"":""u"",""title"":""T""}")).hasAuthor)

    show = lnParsePodcastShow(ParseJSON("{""show"":{""title"":""Show"",""author"":""Au"",""feed_url"":""https://f"",""episodes"":[{""guid"":""g1"",""title"":""E1"",""enclosure_url"":""https://a/1.mp3"",""duration_seconds"":600},{""title"":""E2""}]}}"))
    tlEq("show title", show.title, "Show")
    tlEq("show episodes parsed", show.episodes.Count(), 2)
    ' the show's episodes are all-or-nothing too
    tlCheck("show bad episode fails whole", lnParsePodcastShow(ParseJSON("{""show"":{""title"":""Show"",""episodes"":[{""title"":""E1""},{""enclosure_url"":""https://a/3.mp3""}]}}")) = invalid)
    ' an episode with an empty title survives
    tlCheck("episode empty title survives", tlEp("{""title"":""""}") <> invalid)
    ' the show's presence flags for the hero chains
    showEmpty = lnParsePodcastShow(ParseJSON("{""show"":{""title"":""S"",""author"":"""",""description"":"""",""artwork_url"":"""",""episodes"":[]}}"))
    tlCheck("show author present empty", showEmpty.hasAuthor)
    tlCheck("show description present empty", showEmpty.hasDescription)
    tlCheck("show artwork present empty", showEmpty.hasArtwork)
    showBare = lnParsePodcastShow(ParseJSON("{""show"":{""title"":""S"",""episodes"":[]}}"))
    tlCheck("show author absent", not showBare.hasAuthor)
    tlCheck("show description absent", not showBare.hasDescription)
    tlCheck("show artwork absent", not showBare.hasArtwork)
    tlCheck("show envelope without show invalid", lnParsePodcastShow(ParseJSON("{""error"":""nope""}")) = invalid)
    tlCheck("show envelope null show invalid", lnParsePodcastShow(ParseJSON("{""show"":null}")) = invalid)
    tlCheck("episode title required", tlEp("{""guid"":""g""}") = invalid)

    ' episodeKey's null-vs-empty distinction (Kotlin ?:)
    tlEq("key guid wins", lnEpisodeKey(tlEp("{""guid"":""g"",""title"":""T"",""enclosure_url"":""u""}")), "g")
    tlEq("key empty guid is the key", lnEpisodeKey(tlEp("{""guid"":"""",""title"":""T"",""enclosure_url"":""u""}")), "")
    tlEq("key enclosure next", lnEpisodeKey(tlEp("{""title"":""T"",""enclosure_url"":""u""}")), "u")
    tlEq("key empty enclosure is the key", lnEpisodeKey(tlEp("{""title"":""T"",""enclosure_url"":""""}")), "")
    tlEq("key title last", lnEpisodeKey(tlEp("{""title"":""T""}")), "T")
    longTitle = ""
    for i = 1 to 250
        longTitle = longTitle + "x"
    end for
    bigEp = tlEp("{""title"":""" + longTitle + """}")
    tlEq("key truncated to 200", len(lnEpisodeKey(bigEp)), 200)

    ' byKey (.toMap() semantics): a later duplicate key
    ' overwrites the earlier entry, episode and all
    subA = lnParsePodcastSub(ParseJSON("{""id"":11,""feed_url"":""fa"",""title"":""A""}"))
    subB = lnParsePodcastSub(ParseJSON("{""id"":12,""feed_url"":""fb"",""title"":""B""}"))
    showA = { title: "A", author: "", description: "", artworkUrl: "", feedUrl: "fa", episodes: [tlEp("{""guid"":""dup"",""title"":""First""}")] }
    showB = { title: "B", author: "", description: "", artworkUrl: "", feedUrl: "fb", episodes: [tlEp("{""guid"":""dup"",""title"":""Second""}")] }
    byKey = lnEpisodeByKey([{ sub: subA, show: showA }, { sub: subB, show: showB }])
    tlEq("byKey last wins episode", byKey["dup"].episode.title, "Second")
    tlEq("byKey last wins sub", byKey["dup"].sub.title, "B")
end sub

sub tlTestBookParsers()
    b = tlBook("{""asin"":""B1"",""title"":""T"",""author"":""Au"",""narrator"":""Na"",""series_title"":""Saga"",""series_sequence"":""2.5"",""runtime_minutes"":""785"",""imported_at"":""2026-01-02""}")
    tlEq("book runtime lenient string", b.runtimeMinutes, 785)
    tlEq("book sequence raw", b.seriesSequence, "2.5")
    tlEq("book runtime float truncates", tlBook("{""asin"":""B2"",""title"":""T"",""runtime_minutes"":45.9}").runtimeMinutes, 45)
    tlEq("book runtime junk absent", tlBook("{""asin"":""B3"",""title"":""T"",""runtime_minutes"":""abc""}").runtimeMinutes, -1)
    tlCheck("book asin required", tlBook("{""title"":""T""}") = invalid)
    tlCheck("book empty asin survives", tlBook("{""asin"":"""",""title"":""T""}") <> invalid)
    tlCheck("book empty title survives", tlBook("{""asin"":""B9"",""title"":""""}") <> invalid)
    books = lnParseBooks(ParseJSON("{""books"":[{""asin"":""B1"",""title"":""One""},{""asin"":""B2"",""title"":""Two""}]}"))
    tlEq("books envelope", books.Count(), 2)
    ' the book list is all-or-nothing, in the envelope
    ' and inside an about's series alike
    tlCheck("books bad item fails whole", lnParseBooks(ParseJSON("{""books"":[{""asin"":""B1"",""title"":""One""},{""title"":""No asin""}]}")) = invalid)
    tlCheck("about bad series fails whole", lnParseBookAbout(ParseJSON("{""book"":{""asin"":""x"",""title"":""X""},""series"":[{""title"":""No asin""}]}")) = invalid)
    tlEq("books absent key is empty", lnParseBooks(ParseJSON("{}")).Count(), 0)

    ' ListeningShelfTest's about payload
    about = lnParseBookAbout(ParseJSON("{""success"":true,""book"":{""asin"":""c2"",""title"":""Two"",""series_sequence"":""2""},""about"":{""summary"":""A lone astronaut."",""release_date"":""2021-05-04"",""genres"":[""Sci-Fi""],""rating"":{""average"":4.8,""count"":120000}},""series"":[{""asin"":""c1"",""title"":""One""},{""asin"":""c2"",""title"":""Two""}],""by_author"":[]}"))
    tlEq("about book sequence", about.book.seriesSequence, "2")
    tlEq("about rating avg", about.about.ratingAvg, 4.8)
    tlEq("about rating count", about.about.ratingCount, 120000)
    tlEq("about genre", about.about.genres[0], "Sci-Fi")
    tlEq("about series", about.series.Count(), 2)
    bare = lnParseBookAbout(ParseJSON("{""success"":true,""book"":{""asin"":""x"",""title"":""X""},""about"":{},""series"":[],""by_author"":[]}"))
    tlEq("about bare summary", bare.about.summary, "")
    tlEq("about bare rating", bare.about.ratingAvg, -1.0)
    tlEq("about rating string lenient", lnParseBookAbout(ParseJSON("{""about"":{""rating"":{""average"":""4.5""}}}")).about.ratingAvg, 4.5)
end sub

sub tlTestChapters()
    ' ChaptersParseTest, value for value
    chs = lnParseBookChapters("https://box", ParseJSON("{""success"":true,""chapters"":[{""start"":600.5,""end"":null,""title"":"""",""thumb"":null},{""start"":0,""end"":600.5,""title"":""Opening"",""thumb"":""/api/player/chapter-thumb/movie/7/0?v=3""}]}"))
    tlEq("chapters parsed", chs.Count(), 2)
    tlEq("chapters sorted first start", chs[0].startMs, 0&)
    tlEq("chapters sorted second start", chs[1].startMs, 600500&)
    tlEq("chapter title kept", chs[0].title, "Opening")
    tlEq("chapter end from next", chs[0].endMs, 600500&)
    tlCheck("chapter thumb resolved", left(chs[0].thumb, len("https://box/api/player/chapter-thumb/movie/7/0")) = "https://box/api/player/chapter-thumb/movie/7/0")
    ' the blank title defaults from the SOURCE index (0), not
    ' the sorted position: this chapter sorted second but is
    ' "Chapter 1"
    tlEq("chapter default title source index", chs[1].title, "Chapter 1")
    tlEq("chapter no end is -1", chs[1].endMs, -1&)
    tlEq("chapter no thumb empty", chs[1].thumb, "")
    dropped = lnParseBookChapters("https://box", ParseJSON("{""chapters"":[{""title"":""No start""},{""start"":""abc"",""title"":""Junk""},{""start"":-5,""title"":""Neg""},{""start"":""12.5"",""title"":""Text""}]}"))
    tlEq("chapters missing start dropped", dropped.Count(), 2)
    tlEq("chapter negative start clamped", dropped[0].startMs, 0&)
    tlEq("chapter text start reads", dropped[1].startMs, 12500&)
    tlEq("chapters empty envelope", lnParseBookChapters("https://box", ParseJSON("{""success"":true}")).Count(), 0)
end sub

sub tlTestRequestWire()
    ws = lnParseWatchedSet(ParseJSON("{""ids"":[""a"",""b"",7]}"))
    tlCheck("watched set has a", ws.DoesExist("a"))
    tlCheck("watched set numeric content", ws.DoesExist("7"))
    tlEq("watched set empty on junk", lnParseWatchedSet(ParseJSON("{}")).Count(), 0)
    modes = lnParseRequestModes(ParseJSON("{""modes"":{""movie"":""auto"",""youtube"":""ask""}}"))
    tlEq("mode movie", modes.movie, "auto")
    tlEq("mode show defaults none", modes.show, "none")
    tlEq("mode youtube", modes.youtube, "ask")
    tlEq("modes absent all none", lnParseRequestModes(ParseJSON("{}")).movie, "none")

    r = lnParseVideoRequestResult(ParseJSON("{""success"":true,""got"":true}"), 200)
    tlEq("result got", r.kind, "got")
    r = lnParseVideoRequestResult(ParseJSON("{""success"":true,""already"":true}"), 200)
    tlEq("result asked", r.kind, "asked")
    tlCheck("result asked already", r.already)
    r = lnParseVideoRequestResult(ParseJSON("{""success"":true}"), 200)
    tlCheck("result asked not already", not r.already)
    ' success is read before on_the_way: a success WITH
    ' on_the_way is Asked, not OnTheWay
    r = lnParseVideoRequestResult(ParseJSON("{""success"":true,""on_the_way"":true}"), 200)
    tlEq("result success plus on the way is asked", r.kind, "asked")
    r = lnParseVideoRequestResult(ParseJSON("{""success"":""true"",""got"":""true""}"), 200)
    tlEq("result string booleans read", r.kind, "got")
    r = lnParseVideoRequestResult(ParseJSON("{""success"":false,""on_the_way"":true}"), 200)
    tlEq("result on the way", r.kind, "ontheway")
    r = lnParseVideoRequestResult(ParseJSON("{""success"":false,""error"":""That title is already in the library""}"), 409)
    tlEq("result owned by error text", r.kind, "owned")
    r = lnParseVideoRequestResult(ParseJSON("{""success"":false,""error"":""ALREADY IN THE LIBRARY""}"), 409)
    tlEq("result owned case-insensitive", r.kind, "owned")
    r = lnParseVideoRequestResult(ParseJSON("{""success"":false,""error"":""E"",""message"":""M""}"), 500)
    tlEq("result error kind", r.kind, "error")
    tlEq("result message beats error", r.message, "M")
    r = lnParseVideoRequestResult(ParseJSON("{""success"":false,""error"":""E""}"), 500)
    tlEq("result error falls to error", r.message, "E")
    r = lnParseVideoRequestResult(ParseJSON("{""success"":1,""got"":1}"), 403)
    tlEq("result numeric booleans are false", r.kind, "error")
    tlEq("result default message", r.message, "Could not request title (HTTP 403)")
    r = lnParseVideoRequestResult(invalid, 502)
    tlEq("result unparseable body", r.message, "Could not request title (HTTP 502)")

    v = tlVideo("{""id"":""vid1"",""title"":""Some Title""}")
    tlEq("request body with channel", lnYtRequestBody(v, "UC1", "Chan", true), "{""kind"":""youtube"",""youtube_id"":""vid1"",""title"":""Some Title"",""get"":true,""channel"":{""youtube_id"":""UC1"",""title"":""Chan""}}")
    tlEq("request body channel omitted blank", lnYtRequestBody(v, "  ", "Chan", false), "{""kind"":""youtube"",""youtube_id"":""vid1"",""title"":""Some Title"",""get"":false}")
    tlEq("request body channel title default", lnYtRequestBody(v, "UC1", "", false), "{""kind"":""youtube"",""youtube_id"":""vid1"",""title"":""Some Title"",""get"":false,""channel"":{""youtube_id"":""UC1"",""title"":""""}}")
    vq = { id: "v", title: "He said " + chr(34) + "hi" + chr(34) }
    tlCheck("request body escapes quotes", instr(1, lnYtRequestBody(vq, "", "", false), "He said " + chr(92) + chr(34) + "hi" + chr(92) + chr(34)) > 0)

    ' the page-layout parse (PageRows.take): an absent or
    ' empty rows list yields NO replacement rows, so the
    ' page keeps its own defaults — never Home's; a
    ' non-empty list parses through
    pl = lnParsePageLayoutResponse(ParseJSON("{""layout"":{}}"))
    tlCheck("layout absent rows ok", pl.ok)
    tlCheck("layout absent rows none", not pl.hasRows)
    pl = lnParsePageLayoutResponse(ParseJSON("{""layout"":{""rows"":[]}}"))
    tlCheck("layout empty rows ok", pl.ok)
    tlEq("layout empty rows count", pl.rows.Count(), 0)
    pl = lnParsePageLayoutResponse(ParseJSON("{""layout"":{""rows"":[{""id"":""latest"",""style"":""standard"",""on"":true}]}}"))
    tlCheck("layout rows present", pl.hasRows)
    tlEq("layout rows parsed", pl.rows[0].id, "latest")
    tlCheck("layout bad row fails", not lnParsePageLayoutResponse(ParseJSON("{""layout"":{""rows"":[{""style"":""standard""}]}}")).ok)
    tlCheck("layout junk fails", not lnParsePageLayoutResponse(ParseJSON("{}")).ok)
end sub

sub tlTestDates()
    tlEq("epoch days epoch", lnEpochDays(1970, 1, 1), 0&)
    tlEq("epoch days y2k", lnEpochDays(2000, 1, 1), 10957&)
    tlEq("epoch days 2026-11-27", lnEpochDays(2026, 11, 27), 20784&)
    iso = lnPubEpoch("2026-11-27T08:00:01+00:00")
    tlCheck("pub iso has", iso.has)
    tlEq("pub iso sec", iso.sec, 1795766401&)
    tlEq("pub iso zulu", lnPubEpoch("2026-11-27T08:00:01Z").sec, 1795766401&)
    tlEq("pub iso offset shifts", lnPubEpoch("2026-11-27T10:00:01+02:00").sec, 1795766401&)
    rfc = lnPubEpoch("Fri, 27 Nov 2026 08:00:01 +0000")
    tlCheck("pub rfc has", rfc.has)
    tlEq("pub rfc equals iso", rfc.sec, iso.sec)
    tlEq("pub rfc gmt", lnPubEpoch("Wed, 03 Dec 2025 08:00:00 GMT").sec, lnPubEpoch("2025-12-03T08:00:00Z").sec)
    tlEq("pub rfc named zone", lnPubEpoch("Wed, 03 Dec 2025 03:00:00 EST").sec, lnPubEpoch("2025-12-03T08:00:00Z").sec)
    tlEq("pub bare date", lnPubEpoch("2026-11-27").sec, lnPubEpoch("2026-11-27T00:00:00Z").sec)
    ' an offset-less datetime fails the first two attempts and
    ' lands on the bare-date attempt, like Kotlin's
    tlEq("pub offset-less lands on date", lnPubEpoch("2026-11-27T08:00:01").sec, lnPubEpoch("2026-11-27").sec)
    tlCheck("pub garbage no value", not lnPubEpoch("someday").has)
    tlCheck("pub empty no value", not lnPubEpoch("").has)
    tlCheck("pub bad month no value", not lnPubEpoch("2026-13-01").has)

    pm = lnPublishedMs("2026-12-08T00:00:00Z")
    tlCheck("publishedMs iso has", pm.has)
    tlEq("publishedMs iso ms", pm.ms, 1796688000000&)
    tlEq("publishedMs bare date", lnPublishedMs("2026-12-08").ms, 1796688000000&)
    tlEq("publishedMs offset", lnPublishedMs("2026-12-08T02:00:00+02:00").ms, 1796688000000&)
    tlEq("publishedMs fraction", lnPublishedMs("2026-12-08T00:00:00.500Z").ms, 1796688000500&)
    tlCheck("publishedMs short no value", not lnPublishedMs("2026-12").has)
    tlCheck("publishedMs garbage no value", not lnPublishedMs("not-a-date-here").has)

    ' ListeningShelfTest's age cases (UTC)
    nowSec = lnPubEpoch("2026-12-06T12:00:00Z").sec
    tlEq("age today", lnAge(lnPubEpoch("2026-12-06T08:00:00Z").sec, nowSec, 0&), "Today")
    tlEq("age future is today", lnAge(lnPubEpoch("2026-12-07T08:00:00Z").sec, nowSec, 0&), "Today")
    tlEq("age yesterday", lnAge(lnPubEpoch("2026-12-05T08:00:00Z").sec, nowSec, 0&), "Yesterday")
    tlEq("age weekday", lnAge(lnPubEpoch("2026-12-01T08:00:00Z").sec, nowSec, 0&), "Tue")
    tlEq("age same year", lnAge(lnPubEpoch("2026-11-02T08:00:00Z").sec, nowSec, 0&), "Nov 2")
    tlEq("age other year", lnAge(lnPubEpoch("2025-11-02T08:00:00Z").sec, nowSec, 0&), "Nov 2, 2025")
    tlEq("age invalid empty", lnAge(-1&, nowSec, 0&), "")
    ' 01:00 UTC is still yesterday at UTC-8
    tlEq("age tz shift", lnAge(lnPubEpoch("2026-12-06T01:00:00Z").sec, nowSec, -28800&), "Yesterday")
    tlEq("age tz same day", lnAge(lnPubEpoch("2026-12-06T01:00:00Z").sec, nowSec, 0&), "Today")
end sub

function tlBookFull(asin as string, title as string, series as string, seq as string, added as string) as object
    return {
        asin: asin, title: title, author: "", narrator: "", seriesTitle: series,
        runtimeMinutes: -1, coverUrl: "", seriesSequence: seq, importedAt: added
    }
end function

sub tlTestBookShelf()
    tlCheck("seq plain", lnSequenceNumber("6").has and lnSequenceNumber("6").value = 6.0)
    tlEq("seq in words", lnSequenceNumber("Book 6.5").value, 6.5)
    tlEq("seq trailing zero", lnSequenceNumber("2.0").value, 2.0)
    tlEq("seq dot five finds digit", lnSequenceNumber(".5").value, 5.0)
    tlCheck("seq none empty", not lnSequenceNumber("").has)
    tlCheck("seq none word", not lnSequenceNumber("Prequel").has)
    tlEq("fmt whole", lnFmtSeqNum(6.0), "6")
    tlEq("fmt half", lnFmtSeqNum(6.5), "6.5")
    tlEq("fmt quarter", lnFmtSeqNum(2.25), "2.25")

    bk = tlBookFull("x", "t", "Dungeon Crawler Carl", "6", "")
    tlEq("series line numbered", lnSeriesLine(bk), "Book 6 of Dungeon Crawler Carl")
    tlEq("series line decimal", lnSeriesLine(tlBookFull("x", "t", "Saga", "2.5", "")), "Book 2.5 of Saga")
    tlEq("series line unnumbered", lnSeriesLine(tlBookFull("x", "t", "The Cosmere", "", "")), "The Cosmere")
    tlEq("series line none", lnSeriesLine(tlBookFull("x", "t", "", "", "")), "")
    tlEq("book line numbered", lnBookLine(bk), "Book 6")
    authorBk = tlBookFull("x", "t", "", "", "")
    authorBk.author = "Some Author"
    tlEq("book line author fallback", lnBookLine(authorBk), "Some Author")
    tlEq("book line neither", lnBookLine(tlBookFull("x", "t", "", "", "")), "")

    tlEq("runtime hours", lnBookRuntime(785), "13h 5m")
    tlEq("runtime minutes", lnBookRuntime(45), "45m")
    tlEq("runtime exact hour", lnBookRuntime(60), "1h 0m")
    tlEq("runtime zero", lnBookRuntime(0), "")
    tlEq("runtime absent", lnBookRuntime(-1), "")

    tlEq("time left hours", lnTimeLeft(0.0, 11520.0), "3h 12m left")
    tlEq("time left minutes", lnTimeLeft(3600.0, 4320.0), "12m left")
    tlEq("time left almost", lnTimeLeft(3590.0, 3600.0), "Almost done")
    tlEq("time left exactly 60s", lnTimeLeft(3540.0, 3600.0), "Almost done")
    tlEq("time left 119 min", lnTimeLeft(0.0, 7140.0), "1h 59m left")
    tlEq("time left two minutes", lnTimeLeft(3480.0, 3600.0), "2m left")
    tlEq("time left no duration", lnTimeLeft(10.0, -1.0), "")
    tlEq("time left overrun", lnTimeLeft(3700.0, 3600.0), "Almost done")

    tlEq("chapter name digits", lnChapterName("001", 0), "Chapter 1")
    tlEq("chapter name track", lnChapterName("Track 03", 2), "Chapter 3")
    tlEq("chapter name blank", lnChapterName("", 4), "Chapter 5")
    tlEq("chapter name part", lnChapterName("Part 2", 0), "Chapter 1")
    tlEq("chapter name real", lnChapterName("The Gun Show", 0), "The Gun Show")
    tlEq("chapter name titled number", lnChapterName("Chapter 12: Floor Three", 11), "Chapter 12: Floor Three")

    ' BookShelf.listening (ListeningShelfTest's rows)
    books = [tlBookFull("a", "A", "", "", ""), tlBookFull("b", "B", "", "", ""), tlBookFull("c", "C", "", "", "")]
    rows = hmParseContinueItems(ParseJSON("{""items"":[{""item_type"":""audiobook"",""item_id"":""b"",""position_seconds"":600,""duration_seconds"":3600},{""item_type"":""audiobook"",""item_id"":""a"",""position_seconds"":0,""duration_seconds"":3600},{""item_type"":""audiobook"",""item_id"":""c"",""position_seconds"":100,""duration_seconds"":3600,""finished"":true},{""item_type"":""podcast_episode"",""item_id"":""a"",""position_seconds"":50,""duration_seconds"":100},{""item_type"":""audiobook"",""item_id"":""gone"",""position_seconds"":10,""duration_seconds"":100}]}"))
    listening = lnBookListening(books, rows)
    tlEq("listening keeps one", listening.Count(), 1)
    tlEq("listening book", listening[0].book.asin, "b")
    tlCheck("listening fraction", abs(listening[0].fraction - 1.0 / 6.0) < 0.001)
    tlEq("listening left", listening[0].left, "50m left")
    dupRows = hmParseContinueItems(ParseJSON("{""items"":[{""item_type"":""audiobook"",""item_id"":""a"",""position_seconds"":100,""duration_seconds"":1000},{""item_type"":""audiobook"",""item_id"":""a"",""position_seconds"":900,""duration_seconds"":1000}]}"))
    tlEq("listening distinct by asin", lnBookListening(books, dupRows).Count(), 1)
    tlEq("listening distinct keeps first", lnBookListening(books, dupRows)[0].positionSec, 100.0)

    ' BookShelf.series (ListeningShelfTest's shelf)
    shelfBooks = [
        tlBookFull("c3", "Book Three", "Carl", "3", "2026-01-03"),
        tlBookFull("c1", "Book One", "Carl", "1", "2026-01-01"),
        tlBookFull("cx", "Side Story", "carl ", "", "2026-01-04"),
        tlBookFull("c2", "Book Two", "Carl", "2.0", "2026-01-02"),
        tlBookFull("solo", "Only One", "Lonely", "1", "2026-02-01"),
        tlBookFull("none", "No Series", "", "", "")
    ]
    series = lnBookSeries(shelfBooks)
    tlEq("series one group", series.Count(), 1)
    tlEq("series title first trimmed", series[0].title, "Carl")
    tlEq("series count", series[0].count, 4)
    order = ""
    for each b in series[0].books
        if order <> "" then order = order + ","
        order = order + b.asin
    end for
    tlEq("series reading order", order, "c1,c2,c3,cx")
    tlEq("up next skips finished", lnUpNext(series[0], { c1: true }).asin, "c2")
    tlCheck("up next none left", lnUpNext(series[0], { c1: true, c2: true, c3: true, cx: true }) = invalid)
    ' series order: the most recently added-to series first
    twoSeries = [
        tlBookFull("a1", "A1", "Alpha", "1", "2026-01-01"),
        tlBookFull("a2", "A2", "Alpha", "2", "2026-01-02"),
        tlBookFull("b1", "B1", "Beta", "1", "2026-03-01"),
        tlBookFull("b2", "B2", "Beta", "2", "2026-03-02")
    ]
    tlEq("series newest first", lnBookSeries(twoSeries)[0].title, "Beta")

    recent = lnRecentlyAddedBooks([tlBookFull("old", "O", "", "", "2026-01-01"), tlBookFull("new", "N", "", "", "2026-03-01"), tlBookFull("unk", "U", "", "", "")])
    tlEq("recent first", recent[0].asin, "new")
    tlEq("recent unknown last", recent[2].asin, "unk")

    sortable = [
        tlBookFull("1", "The Beta", "", "", ""),
        tlBookFull("2", "Alpha", "", "", ""),
        tlBookFull("3", "the gamma", "", "", "")
    ]
    byTitle = lnSortBooks(sortable, "title")
    tlEq("sort title strips the", byTitle[0].title + "|" + byTitle[1].title + "|" + byTitle[2].title, "Alpha|The Beta|the gamma")
    authBooks = [tlBookFull("1", "Zed", "", "", ""), tlBookFull("2", "Mid", "", "", ""), tlBookFull("3", "Aaa", "", "", "")]
    authBooks[0].author = "Bob"
    authBooks[1].author = "alice"
    authBooks[2].author = "Bob"
    byAuthor = lnSortBooks(authBooks, "author")
    tlEq("sort author then title", byAuthor[0].asin + "|" + byAuthor[1].asin + "|" + byAuthor[2].asin, "2|3|1")
    tlEq("sort unknown key is recent", lnSortBooks(recent, "bogus")[0].asin, "new")

    chs = lnParseBookChapters("https://box", ParseJSON("{""chapters"":[{""start"":0},{""start"":600.5}]}"))
    tlEq("current chapter gated at zero", lnCurrentChapter(chs, 0&), -1)
    tlEq("current chapter first", lnCurrentChapter(chs, 1&), 0)
    tlEq("current chapter mid", lnCurrentChapter(chs, 300000&), 0)
    tlEq("current chapter at start", lnCurrentChapter(chs, 600500&), 1)
end sub

sub tlTestPodcastShelf()
    tlEq("podcast length hour", lnPodcastLength(3840), "1h 4m")
    tlEq("podcast length minutes", lnPodcastLength(2280), "38m")
    tlEq("podcast length rounds", lnPodcastLength(90), "2m")
    tlEq("podcast length zero", lnPodcastLength(0), "")
    tlEq("podcast length absent", lnPodcastLength(-1), "")

    nowSec = lnPubEpoch("2026-12-06T00:00:00Z").sec
    fresh = tlEp("{""guid"":""g1"",""title"":""t"",""pub_date"":""2026-12-04""}")
    old = tlEp("{""guid"":""g2"",""title"":""t"",""pub_date"":""2026-11-01""}")
    tlEq("state new", lnEpisodeState(fresh, {}, {}, nowSec), "NEW")
    tlEq("state none old", lnEpisodeState(old, {}, {}, nowSec), "NONE")
    tlEq("state played", lnEpisodeState(fresh, { g1: true }, {}, nowSec), "PLAYED")
    tlEq("state in progress", lnEpisodeState(old, {}, { g2: true }, nowSec), "IN_PROGRESS")
    tlEq("state played beats in progress", lnEpisodeState(fresh, { g1: true }, { g1: true }, nowSec), "PLAYED")
    tlEq("state in progress beats new", lnEpisodeState(fresh, {}, { g1: true }, nowSec), "IN_PROGRESS")
    weekOld = tlEp("{""guid"":""g3"",""title"":""t"",""pub_date"":""2026-11-29T00:00:00Z""}")
    tlEq("state exactly 7 days not new", lnEpisodeState(weekOld, {}, {}, nowSec), "NONE")
    future = tlEp("{""guid"":""g4"",""title"":""t"",""pub_date"":""2026-12-09""}")
    tlEq("state future is new", lnEpisodeState(future, {}, {}, nowSec), "NEW")
    tlEq("state no date none", lnEpisodeState(tlEp("{""guid"":""g5"",""title"":""t""}"), {}, {}, nowSec), "NONE")

    ' PodcastShelf.latest (ListeningShelfTest's shows)
    subA = lnParsePodcastSub(ParseJSON("{""id"":1,""feed_url"":""a"",""title"":""A""}"))
    subB = lnParsePodcastSub(ParseJSON("{""id"":2,""feed_url"":""b"",""title"":""B""}"))
    showA = lnParsePodcastShow(ParseJSON("{""show"":{""episodes"":[{""title"":""a2"",""enclosure_url"":""u"",""pub_date"":""2026-12-05""},{""title"":""a1"",""enclosure_url"":""u"",""pub_date"":""2026-12-01""}]}}"))
    showB = lnParsePodcastShow(ParseJSON("{""show"":{""episodes"":[{""title"":""b-noaudio"",""pub_date"":""2026-12-06""},{""title"":""b1"",""enclosure_url"":""u"",""pub_date"":""2026-12-03""}]}}"))
    latest = lnLatestEpisodes([{ sub: subA, show: showA }, { sub: subB, show: showB }], 24)
    titles = ""
    for each l in latest
        if titles <> "" then titles = titles + ","
        titles = titles + l.episode.title
    end for
    tlEq("latest mixes shows newest first", titles, "a2,b1,a1")
    tlEq("latest limit", lnLatestEpisodes([{ sub: subA, show: showA }, { sub: subB, show: showB }], 2).Count(), 2)
    ' the 6-per-show cap counts feed order BEFORE dates: a
    ' 7th episode with the newest date never makes it
    manyEps = []
    for i = 1 to 8
        manyEps.Push({ title: "e" + iplIntStr(i), enclosure_url: "u", pub_date: "2026-12-0" + iplIntStr(i) })
    end for
    showMany = { title: "", author: "", description: "", artworkUrl: "", feedUrl: "", episodes: [] }
    for each e in manyEps
        showMany.episodes.Push(lnParsePodcastEpisode(e))
    end for
    capped = lnLatestEpisodes([{ sub: subA, show: showMany }], 24)
    tlEq("latest cap six per show", capped.Count(), 6)
    tlEq("latest cap newest of the six", capped[0].episode.title, "e6")
    ' no-date episodes drop out after the cap slot is spent
    nodate = lnParsePodcastShow(ParseJSON("{""show"":{""episodes"":[{""title"":""nd"",""enclosure_url"":""u""},{""title"":""d1"",""enclosure_url"":""u"",""pub_date"":""2026-12-02""}]}}"))
    tlEq("latest skips dateless", lnLatestEpisodes([{ sub: subA, show: nodate }], 24).Count(), 1)
end sub

sub tlTestPodcastText()
    tlEq("text paragraphs", lnPodcastTextPlain("<p>Hello</p><p>World</p>"), "Hello" + chr(10) + "World")
    tlEq("text br", lnPodcastTextPlain("a<br>b"), "a" + chr(10) + "b")
    tlEq("text br self closed", lnPodcastTextPlain("a<br/>b"), "a" + chr(10) + "b")
    tlEq("text br spaced caps", lnPodcastTextPlain("a<BR />b"), "a" + chr(10) + "b")
    tlEq("text para caps", lnPodcastTextPlain("a</P>b"), "a" + chr(10) + "b")
    tlEq("text tags stripped", lnPodcastTextPlain("<b>Bold</b> and <i>italic</i>"), "Bold and italic")
    tlEq("text amp", lnPodcastTextPlain("Fish &amp; Chips"), "Fish & Chips")
    tlEq("text lt no tag", lnPodcastTextPlain("a &lt; b"), "a < b")
    tlEq("text decoded tag strips", lnPodcastTextPlain("&lt;tag&gt;"), "")
    tlEq("text quot apos", lnPodcastTextPlain("&quot;it&#39;s&quot;"), chr(34) + "it's" + chr(34))
    tlEq("text numeric entity", lnPodcastTextPlain("it&#8217;s"), "it" + chr(8217) + "s")
    tlEq("text hex entity", lnPodcastTextPlain("caf&#xE9;"), "caf" + chr(233))
    tlEq("text nbsp collapses", lnPodcastTextPlain("a&nbsp;&nbsp;b"), "a b")
    tlEq("text spaces collapse", lnPodcastTextPlain("a   b" + chr(9) + chr(9) + "c"), "a b c")
    tlEq("text newline collapse", lnPodcastTextPlain("a</p></p></p></p>b"), "a" + chr(10) + chr(10) + "b")
    tlEq("text trims", lnPodcastTextPlain("  <p> hi </p>  "), "hi")
    tlEq("text unknown entity stays", lnPodcastTextPlain("a &copy; b"), "a &copy; b")
    tlEq("text plain passthrough", lnPodcastTextPlain("just words"), "just words")
end sub

function tlVidAA(id as string, dur as integer, views as float, published as string) as object
    return {
        id: id, title: "T" + id, channelId: "", channelTitle: "", thumbnail: "",
        durationSeconds: dur, publishedAt: published, downloaded: false, views: views,
        wanted: "", positionSeconds: 0.0, watched: false, progress: -1.0
    }
end function

sub tlTestYtDerivations()
    tlEq("yt progress quarter", lnYtProgress(150.0, 600, false), 0.25)
    tlEq("yt progress watched", lnYtProgress(150.0, 600, true), -1.0)
    tlEq("yt progress unstarted", lnYtProgress(0.0, 600, false), -1.0)
    tlEq("yt progress no duration", lnYtProgress(90.0, -1, false), -1.0)
    tlEq("yt progress zero duration", lnYtProgress(90.0, 0, false), -1.0)
    tlEq("yt progress clamps", lnYtProgress(900.0, 600, false), 1.0)

    tlEq("channel line unwatched", lnYtChannelLine(12, "3 downloaded"), "12 unwatched · 3 downloaded")
    tlEq("channel line zero", lnYtChannelLine(0, "3 downloaded"), "3 downloaded")
    tlEq("channel line null", lnYtChannelLine(-1, "3 downloaded"), "3 downloaded")

    w = lnYtMarkWords("channel", 3, 10)
    tlCheck("mark words mark", w.markWatched)
    tlEq("mark words label", w.label, "Mark channel watched")
    tlEq("mark words title", w.title, "Mark channel watched?")
    tlEq("mark words body plural", w.body, "3 unwatched videos get a check.")
    tlEq("mark words body singular", lnYtMarkWords("channel", 1, 5).body, "1 unwatched video gets a check.")
    wAll = lnYtMarkWords("2025", 0, 10)
    tlCheck("mark words unmark", not wAll.markWatched)
    tlEq("mark words unmark label", wAll.label, "Mark 2025 unwatched")
    tlEq("mark words unmark body", wAll.body, "All 10 videos go back to unwatched, and where you were in each is forgotten.")
    tlEq("mark words unmark singular", lnYtMarkWords("channel", 0, 1).body, "All 1 video goes back to unwatched, and where you were in each is forgotten.")
    tlCheck("mark words empty total marks", lnYtMarkWords("channel", 0, 0).markWatched)

    chA = lnParseYtChannel(ParseJSON("{""id"":""UC1"",""title"":""Alpha""}"))
    chB = lnParseYtChannel(ParseJSON("{""id"":""UC2"",""title"":""Beta""}"))
    vById = tlVidAA("1", 100, -1.0, "")
    vById.channelId = "UC1"
    vByTitle = tlVidAA("2", 100, -1.0, "")
    vByTitle.channelTitle = "Beta"
    vNone = tlVidAA("3", 100, -1.0, "")
    vNone.channelTitle = "Other"
    grouped = lnYtByChannel([chA, chB], [vById, vByTitle, vNone])
    tlEq("by channel groups", grouped.Count(), 2)
    tlEq("by channel id match", grouped[0].videos[0].id, "1")
    tlEq("by channel title match", grouped[1].videos[0].id, "2")
    manyCh = []
    manyV = []
    for i = 1 to 12
        manyCh.Push({ id: "UC" + iplIntStr(i), title: "Ch" + iplIntStr(i), handle: "", avatar: "", banner: "", followed: false, downloadedCount: 0, videoCount: 0, unwatchedCount: -1, hasUnwatched: false })
        mv = tlVidAA(iplIntStr(i), 100, -1.0, "")
        mv.channelId = "UC" + iplIntStr(i)
        manyV.Push(mv)
    end for
    tlEq("by channel caps at 10", lnYtByChannel(manyCh, manyV).Count(), 10)

    cats = lnYtCategories([tlVidAA("a", 599, -1.0, ""), tlVidAA("b", 600, -1.0, ""), tlVidAA("c", 1799, -1.0, ""), tlVidAA("d", 1800, -1.0, ""), tlVidAA("e", -1, -1.0, ""), tlVidAA("f", 0, -1.0, ""), tlVidAA("g", 1, -1.0, "")])
    tlEq("categories quick", cats.quick.Count(), 2)
    tlEq("categories sit down", cats.sitDown.Count(), 2)
    tlEq("categories long", cats.long.Count(), 1)
end sub

sub tlTestYtShelves()
    nowMs = 1796688000000&
    vids = [
        tlVidAA("edge", 100, -1.0, "2026-12-01T00:00:00Z"),
        tlVidAA("older", 100, -1.0, "2026-11-30T23:59:59.999Z"),
        tlVidAA("fresh", 100, -1.0, "2026-12-07"),
        tlVidAA("nodate", 100, -1.0, "")
    ]
    week = lnPageShelfYoutube("this-week", vids, nowMs)
    tlEq("shelf this week title", week.title, "This week")
    tlEq("shelf this week key", week.key, "this-week")
    tlEq("shelf this week boundary", week.items.Count(), 2)
    tlEq("shelf this week keeps edge", week.items[0].id, "edge")
    quick = lnPageShelfYoutube("quick", [tlVidAA("a", 599, -1.0, ""), tlVidAA("b", 600, -1.0, "")], nowMs)
    tlEq("shelf quick title", quick.title, "Quick watches · under 10 minutes")
    tlEq("shelf quick items", quick.items.Count(), 1)
    sit = lnPageShelfYoutube("sit-down", [tlVidAA("a", 600, -1.0, ""), tlVidAA("b", 1800, -1.0, "")], nowMs)
    tlEq("shelf sit-down title", sit.title, "Sit-down watches · 10 to 30 minutes")
    tlEq("shelf sit-down items", sit.items.Count(), 1)
    lng = lnPageShelfYoutube("long", [tlVidAA("a", 1800, -1.0, ""), tlVidAA("b", 1799, -1.0, "")], nowMs)
    tlEq("shelf long title", lng.title, "Long watches · 30 minutes or more")
    tlEq("shelf long items", lng.items.Count(), 1)
    mv = lnPageShelfYoutube("most-viewed", [tlVidAA("a", 100, 50.0, ""), tlVidAA("b", 100, 900.0, ""), tlVidAA("c", 100, 0.0, ""), tlVidAA("d", 100, -1.0, ""), tlVidAA("e", 100, 200.0, "")], nowMs)
    tlEq("shelf most viewed title", mv.title, "Most viewed")
    tlEq("shelf most viewed count", mv.items.Count(), 3)
    tlEq("shelf most viewed order", mv.items[0].id + "|" + mv.items[1].id + "|" + mv.items[2].id, "b|e|a")
    tlCheck("shelf unknown row invalid", lnPageShelfYoutube("bogus", vids, nowMs) = invalid)
    many = []
    for i = 1 to 30
        many.Push(tlVidAA("m" + iplIntStr(i), 100, -1.0, ""))
    end for
    tlEq("shelf takes 24", lnPageShelfYoutube("quick", many, nowMs).items.Count(), 24)
    dupVids = [tlVidAA("x", 100, -1.0, ""), tlVidAA("x", 100, -1.0, "")]
    tlEq("shelf distinct by id", lnPageShelfYoutube("quick", dupVids, nowMs).items.Count(), 1)
    tlEq("shelf empty still returns", lnPageShelfYoutube("quick", [], nowMs).items.Count(), 0)
end sub

sub tlTestYtSeasons()
    v1 = tlVidAA("v1", 600, -1.0, "2026-03-01")
    v1.downloaded = true
    v1.wantedEff = "requested"
    v1.watchedEff = false
    v2 = tlVidAA("v2", 600, -1.0, "2026-01-15")
    v2.wantedEff = "requested"
    v2.watchedEff = true
    v2.positionSeconds = 150.0
    v3 = tlVidAA("v3", 600, -1.0, "2025-06-01")
    v3.positionSeconds = 150.0
    v4 = tlVidAA("v4", 600, -1.0, "")
    v4.watched = true
    v4.positionSeconds = 150.0
    intIds = { v1: 11, v2: 12, v3: 13, v4: 14 }
    seasons = lnYtSeasons([v1, v2, v3, v4], intIds)
    tlEq("seasons count", seasons.Count(), 3)
    tlEq("seasons newest year first", seasons[0].seasonNumber, 2026)
    tlEq("seasons undated last", seasons[2].seasonNumber, 0)
    tlEq("seasons undated title", seasons[2].title, "Undated")
    tlEq("seasons year title", seasons[0].title, "2026")
    s26 = seasons[0]
    tlEq("season episode total", s26.episodeTotal, 2)
    tlEq("season episode owned", s26.episodeOwned, 1)
    tlEq("episodes oldest first", s26.episodes[0].video.id, "v2")
    tlEq("episode numbers", s26.episodes[0].episodeNumber, 1)
    tlEq("episode numbers second", s26.episodes[1].episodeNumber, 2)
    tlEq("episode int id", s26.episodes[0].intId, 12)
    tlEq("episode wanted kept", s26.episodes[0].wanted, "requested")
    tlCheck("episode watched eff", s26.episodes[0].watched)
    tlEq("episode progress suppressed watched", s26.episodes[0].progress, -1.0)
    tlEq("episode wanted suppressed owned", s26.episodes[1].wanted, "")
    tlCheck("episode owned flag", s26.episodes[1].owned)
    s25 = seasons[1]
    tlEq("episode progress flows", s25.episodes[0].progress, 0.25)
    s0 = seasons[2]
    ' the payload's own watched flag kills the bar even when
    ' the effective watched is false (v.progress reads it)
    tlEq("episode progress payload watched", s0.episodes[0].progress, -1.0)
    tlCheck("episode watched eff false", not s0.episodes[0].watched)

    ' the progress gate reads watchedLambda (payload ||
    ' watchedIds), NOT watchedEff: an override-marked
    ' video still shows its bar, and a lambda-watched one
    ' loses it even with watchedEff false
    lv = tlVidAA("lv", 600, -1.0, "2026-05-01")
    lv.positionSeconds = 150.0
    lv.watchedEff = true
    lv.watchedLambda = false
    lvSeasons = lnYtSeasons([lv], { lv: 21 })
    tlEq("lambda unwatched keeps progress", lvSeasons[0].episodes[0].progress, 0.25)
    tlCheck("lambda video watched flag stays eff", lvSeasons[0].episodes[0].watched)
    lw = tlVidAA("lw", 600, -1.0, "2026-05-01")
    lw.positionSeconds = 150.0
    lw.watchedEff = false
    lw.watchedLambda = true
    lwSeasons = lnYtSeasons([lw], { lw: 22 })
    tlEq("lambda watched drops progress", lwSeasons[0].episodes[0].progress, -1.0)
    tlCheck("lambda video watched flag stays eff false", not lwSeasons[0].episodes[0].watched)

    unw = lnYtUnwatchedIds([v1, v2, v3, v4])
    tlCheck("unwatched has v1", unw.DoesExist("v1"))
    tlCheck("unwatched skips watched eff", not unw.DoesExist("v2"))
    tlCheck("unwatched has undated", unw.DoesExist("v4"))

    n1 = tlVidAA("n1", 100, -1.0, "2026-01-01")
    n1.downloaded = true
    n1.watchedEff = true
    n2 = tlVidAA("n2", 100, -1.0, "2026-02-01")
    n2.downloaded = true
    n3 = tlVidAA("n3", 100, -1.0, "2026-03-01")
    tlEq("next is newest unwatched owned", lnNextYtVideo([n1, n2, n3]).id, "n2")
    tlEq("next falls back to newest owned", lnNextYtVideo([n1]).id, "n1")
    tlCheck("next none downloaded", lnNextYtVideo([n3]) = invalid)
end sub

sub tlTestRequestLabels()
    tlCheck("initial none", lnYtInitialResult("") = invalid)
    tlCheck("initial failed", lnYtInitialResult("failed") = invalid)
    tlEq("initial requested kind", lnYtInitialResult("requested").kind, "asked")
    tlCheck("initial requested already", lnYtInitialResult("requested").already)
    tlEq("initial other is got", lnYtInitialResult("downloading").kind, "got")
    tlEq("wanted after got", lnYtWantedAfter("got"), "wanted")
    tlEq("wanted after asked", lnYtWantedAfter("asked"), "requested")
    tlEq("wanted after ontheway", lnYtWantedAfter("ontheway"), "downloading")
    tlEq("wanted after error", lnYtWantedAfter("error"), "")
    tlEq("wanted after owned", lnYtWantedAfter("owned"), "")

    tlEq("label got", lnYtRequestLabel({ kind: "got", already: false, message: "" }, false, "ask"), "Added to wishlist")
    tlEq("label asked already", lnYtRequestLabel({ kind: "asked", already: true, message: "" }, false, "ask"), "Already requested")
    tlEq("label asked", lnYtRequestLabel({ kind: "asked", already: false, message: "" }, false, "ask"), "Requested")
    tlEq("label ontheway", lnYtRequestLabel({ kind: "ontheway", already: false, message: "" }, false, "ask"), "On the way")
    tlEq("label owned", lnYtRequestLabel({ kind: "owned", already: false, message: "" }, false, "ask"), "In library")
    tlEq("label error message", lnYtRequestLabel({ kind: "error", already: false, message: "Nope" }, false, "ask"), "Nope")
    tlEq("label not available", lnYtRequestLabel(invalid, false, "none"), "Not available")
    tlEq("label busy", lnYtRequestLabel(invalid, true, "download"), "Requesting…")
    tlEq("label get", lnYtRequestLabel(invalid, false, "download"), "Get video")
    tlEq("label ask", lnYtRequestLabel(invalid, false, "ask"), "Request video")
    tlCheck("done got", lnYtRequestDone({ kind: "got", already: false, message: "" }))
    tlCheck("done owned", lnYtRequestDone({ kind: "owned", already: false, message: "" }))
    tlCheck("done error not", not lnYtRequestDone({ kind: "error", already: false, message: "" }))
    tlCheck("done none not", not lnYtRequestDone(invalid))
end sub

sub tlTestFormats()
    tlEq("yt clock hours", lnYtClock(3723), "1:02:03")
    tlEq("yt clock minutes", lnYtClock(845), "14:05")
    tlEq("yt clock zero", lnYtClock(0), "0:00")
    tlEq("yt clock exact hour", lnYtClock(3600), "1:00:00")
    tlEq("yt views k", lnYtViews(194000.0), "194K views")
    tlEq("yt views m", lnYtViews(1500000.0), "1.5M views")
    tlEq("yt views m whole", lnYtViews(2000000.0), "2M views")
    tlEq("yt views small", lnYtViews(999.0), "999 views")
    tlEq("yt views 1k", lnYtViews(1000.0), "1K views")
    tlEq("yt views decimal k", lnYtViews(1234.0), "1.2K views")
    tlEq("compact m", lnCompactCount(1200000), "1.2M")
    tlEq("compact m whole", lnCompactCount(1000000), "1M")
    tlEq("compact k floor", lnCompactCount(1999), "1K")
    tlEq("compact k", lnCompactCount(1500), "1K")
    tlEq("compact small", lnCompactCount(999), "999")
end sub

sub tlTestPlayables()
    base = "http://srv:8008"
    v = tlVideo("{""id"":""abc"",""title"":""Vid"",""channel_id"":""UC1"",""channel_title"":""Chan"",""duration_seconds"":600,""position_seconds"":0}")
    p = lnYtPlayable(base, v, 0&)
    tlEq("yt playable type", p.itemType, "youtube")
    tlEq("yt playable stream", p.streamUrl, "http://srv:8008/api/player/stream/youtube/abc")
    tlEq("yt playable fallback art", p.artwork, "https://i.ytimg.com/vi/abc/mqdefault.jpg")
    ' the hub's playable leaves durationMs at the default
    ' 0, like Android's playYt ActivePlayable (the channel
    ' page's playAt sets its own — a different construction)
    tlEq("yt playable duration", p.durationMs, 0&)
    tlEq("yt playable parent is channel", p.parentId, "UC1")
    tlEq("yt playable intent auto", p.startIntent, "AUTO")
    tlEq("yt playable resume zero", p.resumeMs, 0&)
    pr = lnYtPlayable(base, v, 42000&)
    tlEq("yt playable intent resume", pr.startIntent, "RESUME")
    tlEq("yt playable resume rides", pr.resumeMs, 42000&)
    vThumb = tlVideo("{""id"":""abc"",""title"":""Vid"",""thumbnail"":""https://i.ytimg.com/vi/abc/hqdefault.jpg""}")
    tlEq("yt thumb resolves absolute", lnYtThumb(base, vThumb), "https://i.ytimg.com/vi/abc/hqdefault.jpg")
    so = lnStartOver(pr, 42000&)
    tlEq("start over intent", so.startIntent, "START_OVER")
    tlEq("start over holds spot", so.resumeMs, 42000&)
    tlEq("start over keeps stream", so.streamUrl, pr.streamUrl)
    tlEq("start over original untouched", pr.startIntent, "RESUME")

    book = tlBook("{""asin"":""B1"",""title"":""Book"",""author"":""Au"",""cover_url"":""/api/audiobooks/library/B1/cover""}")
    bp = lnBookPlayable(base, book, 5000&)
    tlEq("book playable type", bp.itemType, "audiobook")
    tlEq("book playable id", bp.itemId, "B1")
    tlEq("book playable subtitle", bp.subtitle, "Au")
    tlEq("book playable art resolved", bp.artwork, "http://srv:8008/api/audiobooks/library/B1/cover")
    tlEq("book playable stream", bp.streamUrl, "http://srv:8008/api/player/stream/audiobook/B1")
    tlEq("book playable intent", bp.startIntent, "RESUME")
    bareBook = tlBook("{""asin"":""B2"",""title"":""Bare""}")
    tlEq("book playable no cover no fallback", lnBookPlayable(base, bareBook, 0&).artwork, "")

    podSub = lnParsePodcastSub(ParseJSON("{""id"":1,""feed_url"":""f"",""title"":""Show"",""artwork_url"":""https://img/show.jpg""}"))
    ep = tlEp("{""guid"":""g1"",""title"":""Ep"",""enclosure_url"":""https://cdn.example.com/ep 1.mp3"",""artwork_url"":""https://img/ep.jpg""}")
    pp = lnEpisodePlayable(base, podSub, ep, 0&)
    tlEq("episode playable type", pp.itemType, "podcast_episode")
    tlEq("episode playable id is key", pp.itemId, "g1")
    tlEq("episode playable subtitle", pp.subtitle, "Show")
    tlEq("episode playable own art", pp.artwork, "https://img/ep.jpg")
    tlEq("episode playable proxied stream", pp.streamUrl, "http://srv:8008/api/podcasts/audio-proxy?url=https%3A%2F%2Fcdn.example.com%2Fep+1.mp3")
    epNoArt = tlEp("{""guid"":""g2"",""title"":""Ep2"",""enclosure_url"":""https://cdn.example.com/2.mp3""}")
    tlEq("episode playable show art fallback", lnEpisodePlayable(base, podSub, epNoArt, 0&).artwork, "https://img/show.jpg")
    epEmptyArt = tlEp("{""guid"":""g3"",""title"":""Ep3"",""enclosure_url"":""https://cdn.example.com/3.mp3"",""artwork_url"":""""}")
    tlEq("episode playable empty art no fallback", lnEpisodePlayable(base, podSub, epEmptyArt, 0&).artwork, "")
    epNoEnc = tlEp("{""guid"":""g4"",""title"":""Ep4""}")
    tlEq("episode playable no enclosure no stream", lnEpisodePlayable(base, podSub, epNoEnc, 0&).streamUrl, "")

    tlEq("audio proxy encoding", lnPodcastAudioUrl(base, "https://feeds.example.com/a b.mp3?x=1&y=2"), "http://srv:8008/api/podcasts/audio-proxy?url=https%3A%2F%2Ffeeds.example.com%2Fa+b.mp3%3Fx%3D1%26y%3D2")
    tlEq("audio proxy keeps unreserved", lnPodcastAudioUrl(base, "a*b_c.d-e"), "http://srv:8008/api/podcasts/audio-proxy?url=a*b_c.d-e")
    tlEq("audio proxy tilde encoded", lnPodcastAudioUrl(base, "a~b"), "http://srv:8008/api/podcasts/audio-proxy?url=a%7Eb")
end sub

sub tlTestProgressHelpers()
    rows = hmParseContinueItems(ParseJSON("{""items"":[{""item_type"":""audiobook"",""item_id"":""a"",""position_seconds"":100,""duration_seconds"":1000},{""item_type"":""podcast_episode"",""item_id"":""k1"",""position_seconds"":50,""duration_seconds"":500},{""item_type"":""podcast_episode"",""item_id"":""k2"",""position_seconds"":0,""duration_seconds"":500},{""item_type"":""podcast_episode"",""item_id"":""k3"",""position_seconds"":50,""duration_seconds"":500,""finished"":true},{""item_type"":""audiobook"",""item_id"":""a"",""position_seconds"":200,""duration_seconds"":1000}]}"))
    pm = lnProgressMap(rows)
    tlEq("progress map last wins", pm["a"].positionSeconds, 200.0)
    tlCheck("progress map has episode", pm.DoesExist("k1"))
    keys = lnInProgressKeys(rows)
    tlCheck("in progress has k1", keys.DoesExist("k1"))
    tlCheck("in progress skips unstarted", not keys.DoesExist("k2"))
    tlCheck("in progress skips finished", not keys.DoesExist("k3"))
    tlCheck("in progress has book", keys.DoesExist("a"))
    tlEq("rows for type books", lnRowsForType(rows, "audiobook").Count(), 2)
    tlEq("rows for type episodes", lnRowsForType(rows, "podcast_episode").Count(), 3)
    tlEq("rows for type none", lnRowsForType(rows, "movie").Count(), 0)

    ' fetchProgress reads finished as the primitive's
    ' content compared to "true": a JSON 1 is NOT finished
    tlCheck("progress finished true", vdParseProgress(ParseJSON("{""progress"":{""finished"":true}}")).finished)
    tlCheck("progress finished one is not finished", not vdParseProgress(ParseJSON("{""progress"":{""finished"":1}}")).finished)
    tlCheck("progress finished text true", vdParseProgress(ParseJSON("{""progress"":{""finished"":""true""}}")).finished)
    tlCheck("progress finished absent", not vdParseProgress(ParseJSON("{""progress"":{}}")).finished)
end sub

sub tlTestMarkResets()
    rows = hmParseContinueItems(ParseJSON("{""items"":[{""item_type"":""podcast_episode"",""item_id"":""s:k1"",""position_seconds"":50,""duration_seconds"":500},{""item_type"":""podcast_episode"",""item_id"":""s:k2"",""position_seconds"":80,""duration_seconds"":500}]}"))
    kept = lnDropProgressRows(rows, ["s:k1"])
    tlEq("dropped row gone", kept.Count(), 1)
    tlEq("other row kept", kept[0].itemId, "s:k2")
    tlCheck("dropped key not in progress", not lnInProgressKeys(kept).DoesExist("s:k1"))
    tlEq("drop nothing keeps all", lnDropProgressRows(rows, []).Count(), 2)

    cache = { "youtube:a": 90000&, "youtube:b": 30000&, "audiobook:x": 600000& }
    tags = { "progress:youtube:a": "youtube:a", "progress:youtube:b": "youtube:b" }
    lnForgetResume(cache, tags, "youtube", ["a"])
    tlEq("forgotten resume reads 0", cache["youtube:a"], 0&)
    tlEq("other resume kept", cache["youtube:b"], 30000&)
    tlCheck("in flight fetch dropped", not tags.DoesExist("progress:youtube:a"))
    tlCheck("other fetch kept", tags.DoesExist("progress:youtube:b"))
    lnForgetResume(cache, invalid, "audiobook", ["x"])
    tlEq("book resume reads 0", cache["audiobook:x"], 0&)
    lnForgetResume(cache, tags, "youtube", ["new"])
    tlEq("unseen id reads 0", cache["youtube:new"], 0&)

    vids = [{ id: "a", positionSeconds: 90.0 }, { id: "b", positionSeconds: 30.0 }]
    lnResetVideoPlaces(vids, ["a"])
    tlEq("video place reset", vids[0].positionSeconds, 0.0)
    tlEq("other video place kept", vids[1].positionSeconds, 30.0)

    ' pictures in sight are asked for first
    tlCheck("in sight", lnArtNear(0, 400, 0) and lnArtNear(1200, 400, 1700))
    tlCheck("a row down waits", not lnArtNear(1400, 400, 0))
    tlCheck("so does the end of a row", not lnArtNear(0, 400, 2400) and not lnArtNear(-900, 400, 0))

    ' the podcast page draws the episodes near the screen only
    near = lnRowsNear(0, 800, 200, 500)
    tlEq("from the first one", near[0], 0)
    tlEq("to a bit past the screen", near[1], 4)
    near = lnRowsNear(50000, 800, 200, 500)
    tlEq("further down, from", near[0], 242)
    tlEq("and to", near[1], 254)
    tlEq("never past the last", lnRowsNear(99500, 800, 200, 500)[1], 499)
    tlEq("a short text", lnTextLines("a few words", 160, 900, 3), 1)
    tlEq("a longer one", lnTextLines("more words", 1300, 900, 3), 2)
    tlEq("its own line breaks count", lnTextLines("one" + chr(10) + "two", 90, 900, 3), 2)
    tlEq("three at most", lnTextLines("long", 9000, 900, 3), 3)
end sub
