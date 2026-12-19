' test_video.brs — desktop-harness tests for the video
' browsing milestone's pure logic (source/player/videologic.brs):
' the detail parsers, ResumeRules, DetailPresentation, season /
' episode helpers, the discover shelf builders, the wrappers'
' page set, and SmartFilters (incl. the splitmix64 port).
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
'            ~/workspace/soulsync-roku/tests/test_video.brs
' All files share one scope; this file's main() is the entry point.

function tvState() as object
    if m.tv = invalid then m.tv = { passed: 0, failed: 0 }
    return m.tv
end function

sub tvCheck(name as string, cond as boolean)
    st = tvState()
    if cond
        st.passed = st.passed + 1
        print "PASS "; name
    else
        st.failed = st.failed + 1
        print "FAIL "; name
    end if
end sub

sub tvEq(name as string, got as dynamic, want as dynamic)
    ok = false
    if type(got) = type(want)
        ok = (got = want)
    else if (type(got) = "Integer" or type(got) = "LongInteger") and (type(want) = "Integer" or type(want) = "LongInteger")
        ok = (got = want)
    else if (type(got) = "Float" or type(got) = "Double") and (type(want) = "Float" or type(want) = "Double")
        ok = (got = want)
    end if
    if not ok then print "  got: "; got; " want: "; want
    tvCheck(name, ok)
end sub

sub main()
    gridTop = 0
    for idx = 0 to 120 step 6
        gridTop = vdGridTop(idx, 121, gridTop)
        tvCheck("scroll down keeps selection on screen", (idx \ 6) - gridTop = 1 or idx = 0)
    end for
    for idx = 120 to 0 step -6
        gridTop = vdGridTop(idx, 121, gridTop)
        tvCheck("scroll up keeps selection on screen", (idx \ 6) - gridTop = 0 or idx = 120)
    end for
    tvEq("filter shrinks library", vdGridTop(3, 4, 20), 0)
    tvEq("short last row", vdGridDown(11, 14, 6), 13)
    tvEq("last row stays put", vdGridDown(12, 14, 6), 12)
    tvEq("genres short last row", vdGridDown(3, 6, 4), 5)
    print "== detail parsing =="
    tvTestDetailParse()
    print "== resume rules =="
    tvTestResume()
    print "== detail presentation =="
    tvTestPresentation()
    print "== seasons + episodes =="
    tvTestSeasons()
    print "== up next =="
    tvTestUpNext()
    print "== credits =="
    tvTestCredits()
    print "== api bodies =="
    tvTestBodies()
    print "== scores + page set =="
    tvTestPageSet()
    print "== movie shelves =="
    tvTestMovieShelves()
    print "== show shelves =="
    tvTestShowShelves()
    print "== smart filters =="
    tvTestFilters()
    print "== pills =="
    tvTestPills()
    print "== extras =="
    tvTestExtras()
    print "== versions =="
    tvTestVersions()
    print "== ratings =="
    tvTestRatings()
    print "== discovery rails =="
    tvTestDiscovery()
    print "== more flows =="
    tvTestMoreFlows()
    print "== watched marks =="
    tvTestWatchedMark()
    st = tvState()
    print ""
    print "VIDEO TESTS: "; st.passed; " passed, "; st.failed; " failed"
    if st.failed = 0 then print "ALL PASS"
end sub

' ------------------------------------------------------------ fixtures

function tvMovie(id as integer, over as object) as object
    out = {
        id: id, idStr: iplIntStr(id), title: "Movie " + iplIntStr(id),
        year: 2020, contentRating: "PG-13", rating: 7.5,
        genres: ["Drama"], addedAt: "2026-01-01T00:00:00",
        hasPoster: true, hasBackdrop: true, tmdbId: 1000 + id,
        runtimeSeconds: 7200, studio: "Studio", collection: "",
        libraryId: 0, positionSeconds: 0.0, durationSeconds: -1,
        placeWatched: false, progress: -1.0
    }
    for each k in over
        out[k] = over[k]
    end for
    return out
end function

function tvShow(id as integer, over as object) as object
    s = {
        id: id, idStr: iplIntStr(id), title: "Show " + iplIntStr(id),
        year: 2021, contentRating: "TV-MA", rating: 8.0,
        genres: ["Drama"], addedAt: "2026-01-01T00:00:00",
        hasPoster: true, hasBackdrop: true, tmdbId: 2000 + id,
        episodeCount: 10, firstEpisodeId: "", episodes: [],
        network: "HBO", libraryId: 0
    }
    for each k in over
        s[k] = over[k]
    end for
    return s
end function

function tvEp(id as integer, num as integer, over as object) as object
    e = {
        id: id, idStr: iplIntStr(id), episodeNumber: num,
        title: "Ep " + iplIntStr(num), overview: "", airDate: "",
        runtimeMinutes: 45, hasStill: true, owned: true, wanted: "",
        rating: -1.0, watched: false, resolution: "",
        positionSeconds: 0.0, durationSeconds: -1.0, bar: -1.0
    }
    for each k in over
        e[k] = over[k]
    end for
    return e
end function

function tvSeason(id as integer, num as integer, eps as object, over as object) as object
    s = {
        id: id, seasonNumber: num, title: "", hasPoster: false,
        episodeTotal: 0, episodeOwned: 0, episodes: eps
    }
    for each k in over
        s[k] = over[k]
    end for
    return s
end function

' ------------------------------------------------------------ detail parsing

sub tvTestDetailParse()
    raw = ParseJSON("{""id"":7,""title"":""Raw Title"",""display_title"":""Display Title"",""year"":1999,""runtime_minutes"":""136"",""rating"":8.7,""genres"":[""Action"",""Sci-Fi""],""content_rating"":""R"",""has_poster"":true,""has_backdrop"":true,""watched"":null,""imdb_rating"":8.7,""rt_rating"":83,""metacritic"":73,""logo"":""/logos/7.png"",""cast"":[{""name"":""Keanu"",""character"":""Neo"",""tmdb_id"":6384}],""crew"":[{""name"":""Lana"",""job"":""Director""}],""files"":[{""resolution"":""2160"",""video_codec"":""hevc"",""audio_codec"":""truehd"",""audio_channels"":8,""dynamic_range"":""HDR10"",""atmos"":1,""audio_languages"":""en""}],""subtitle_langs"":[""en"",""es""]}")
    d = vdParseMovieDetail(raw)
    tvCheck("movie detail parses", d <> invalid)
    tvEq("display title swapped in", d.title, "Display Title")
    tvEq("lenient runtime minutes", d.runtimeMinutes, 136)
    tvEq("watched null reads false", d.watched, false)
    tvEq("cast parsed", d.cast.Count(), 1)
    tvEq("cast tmdb", d.cast[0].tmdbId, 6384)
    tvEq("file atmos", d.files[0].atmos, 1)
    tvEq("subtitle langs", d.subtitleLangs.Count(), 2)
    tvCheck("movie detail invalid on junk", vdParseMovieDetail({}) = invalid)
    tvCheck("movie detail invalid on null", vdParseMovieDetail(invalid) = invalid)
    ' title is a required String in PlayerModels.kt: missing
    ' or mistyped fails the whole decode
    tvCheck("movie detail missing title fails", vdParseMovieDetail(ParseJSON("{""id"":7}")) = invalid)
    tvCheck("movie detail mistyped title fails", vdParseMovieDetail(ParseJSON("{""id"":7,""title"":42}")) = invalid)
    tvCheck("show detail missing title fails", vdParseShowDetail(ParseJSON("{""id"":3}")) = invalid)
    tvCheck("show detail mistyped title fails", vdParseShowDetail(ParseJSON("{""id"":3,""title"":true}")) = invalid)
    ' view_offset_ms is a plain Long: a fractional wire value
    ' fails the next-up decode, and with it the show's
    tvCheck("next up float offset fails", vdParseNextUp(ParseJSON("{""season_number"":1,""episode_number"":2,""view_offset_ms"":2.5}")) = invalid)
    tvCheck("next up float offset fails detail", vdParseShowDetail(ParseJSON("{""id"":3,""title"":""S"",""next_up"":{""season_number"":1,""episode_number"":2,""view_offset_ms"":1.5}}")) = invalid)

    rawShow = ParseJSON("{""id"":3,""title"":""Show"",""network"":""HBO"",""rating"":9.1,""seasons"":[{""id"":31,""season_number"":1,""episode_total"":2,""episodes"":[{""id"":311,""episode_number"":1,""title"":""Pilot"",""owned"":true,""watched"":true,""position_seconds"":0,""duration_seconds"":null},{""id"":312,""episode_number"":2,""owned"":true,""position_seconds"":600,""duration_seconds"":2700}]}],""next_up"":{""episode_id"":312,""season_number"":1,""episode_number"":2,""resume"":true,""view_offset_ms"":600000}}")
    sd = vdParseShowDetail(rawShow)
    tvCheck("show detail parses", sd <> invalid)
    tvEq("season count", sd.seasons.Count(), 1)
    tvEq("episode count", sd.seasons[0].episodes.Count(), 2)
    tvEq("watched ep bar none", sd.seasons[0].episodes[0].bar, -1.0)
    bar = sd.seasons[0].episodes[1].bar
    tvCheck("part-watched bar fraction", bar > 0.21 and bar < 0.23)
    tvEq("next up id", sd.nextUp.episodeId, 312)
    tvEq("next up offset", sd.nextUp.viewOffsetMs, 600000&)
    tvCheck("next up absent is invalid", vdParseShowDetail(ParseJSON("{""id"":1,""title"":""X""}")).nextUp = invalid)

    p = vdParseProgress(ParseJSON("{""progress"":{""position_seconds"":42.5,""finished"":false}}"))
    tvCheck("progress has", p.has)
    tvEq("progress seconds", p.positionSeconds, 42.5)
    p2 = vdParseProgress(ParseJSON("{""progress"":null}"))
    tvCheck("progress null has not", not p2.has)
    p3 = vdParseProgress(ParseJSON("{}"))
    tvCheck("progress absent has not", not p3.has)
end sub

' ------------------------------------------------------------ resume rules

sub tvTestResume()
    tvEq("resume at min is 0", vdResumePointMs(15000&, false), 0&)
    tvEq("resume past min", vdResumePointMs(15001&, false), 15001&)
    tvEq("finished is 0", vdResumePointMs(999999&, true), 0&)
    tvEq("from seconds", vdResumePointFromSeconds(42.5, false), 42500&)
    tvEq("from seconds finished", vdResumePointFromSeconds(42.5, true), 0&)
    prog = { has: true, positionSeconds: 100.0, finished: false }
    tvEq("progress wins over fallback", vdResumeFromProgress(prog, 5000&), 100000&)
    none = { has: false, positionSeconds: 0.0, finished: false }
    tvEq("no row falls to fallback", vdResumeFromProgress(none, 20000&), 20000&)
    tvEq("fallback itself is gated", vdResumeFromProgress(none, 10000&), 0&)
    tvEq("clock zero", vdClock(0&), "0:00")
    tvEq("clock negative clamps", vdClock(-90000&), "0:00")
    tvEq("clock 42:10", vdClock(2530000&), "42:10")
    tvEq("clock 1:02:03", vdClock(3723000&), "1:02:03")
    tvEq("resume label", vdResumeLabel(2530000&), "Resume 42:10")
    tvEq("detail runtime none", vdFmtDetailRuntime(0), "")
    tvEq("detail runtime 45m", vdFmtDetailRuntime(45), "45m")
    tvEq("detail runtime 2h16", vdFmtDetailRuntime(136), "2h 16m")
end sub

' ------------------------------------------------------------ detail presentation

sub tvTestPresentation()
    tvEq("res 2160", vdResolutionLabel("2160"), "4K")
    tvEq("res 4k", vdResolutionLabel("4K"), "4K")
    tvEq("res 1080p", vdResolutionLabel("1080p"), "1080p")
    tvEq("res 720", vdResolutionLabel("720"), "720p")
    tvEq("res sd", vdResolutionLabel("SD"), "SD")
    tvEq("res empty", vdResolutionLabel(""), "")
    tvEq("res odd", vdResolutionLabel("480i"), "480i")
    tvEq("codec hevc", vdCodecLabel("hevc"), "HEVC")
    tvEq("codec h264", vdCodecLabel("h264"), "H.264")
    tvEq("codec unknown upper", vdCodecLabel("prores"), "PRORES")
    tvEq("channels 8", vdChannelsLabel(8), "7.1")
    tvEq("channels 6", vdChannelsLabel(6), "5.1")
    tvEq("channels 2", vdChannelsLabel(2), "Stereo")
    tvEq("channels 1", vdChannelsLabel(1), "Mono")
    tvEq("channels 0", vdChannelsLabel(0), "")
    tvEq("lang en", vdLanguageName("en"), "English")
    tvEq("lang first of list", vdLanguageName("fr,en"), "French")
    tvEq("lang unknown upper", vdLanguageName("xx"), "XX")
    tvEq("lang empty", vdLanguageName(""), "")

    f = { resolution: "2160", videoCodec: "hevc", audioCodec: "truehd", audioChannels: 8, dynamicRange: "HDR10", atmos: 1, audioLanguages: "en", sizeBytes: 0.0 }
    chips = vdMediaChips([f], ["en", "es"])
    tvEq("chips count", chips.Count(), 3)
    tvEq("video chip", chips[0], "4K · HEVC · HDR10")
    tvEq("audio chip", chips[1], "English · TrueHD 7.1 · Atmos")
    tvEq("subtitle chip many", chips[2], "2 subtitles")
    chips2 = vdMediaChips([f, f], ["en"])
    tvEq("versions chip 2", chips2[3], "2 versions")
    tvEq("subtitle chip one", chips2[2], "English subtitles")
    f2 = { resolution: "1080", videoCodec: "h264", audioCodec: "aac", audioChannels: 2, dynamicRange: "SDR", atmos: 0, audioLanguages: "", sizeBytes: 0.0 }
    chips3 = vdMediaChips([f2], [])
    tvEq("sdr dropped from chip", chips3[0], "1080p · H.264")
    tvEq("no subs no chip", chips3.Count(), 2)
    tvEq("empty files no chips", vdMediaChips([], ["en"]).Count(), 1)

    sc = vdScores(8.7, 83, 73, 8.5)
    tvEq("scores all four", sc.Count(), 4)
    tvEq("imdb value", sc[0].value, "8.7")
    tvEq("rt value", sc[1].value, "83%")
    tvCheck("rt good at 83", sc[1].good)
    tvEq("mc good at 73", sc[2].good, true)
    tvEq("scores line", vdScoresLine(sc), "IMDb 8.7  ·  RT 83%  ·  MC 73  ·  ★ 8.5")
    sc2 = vdScores(-1.0, -1, -1, 7.25)
    tvEq("scores tmdb only", sc2.Count(), 1)
    tvEq("tmdb rounds half up", sc2[0].value, "7.3")
    tvEq("scores none", vdScores(-1.0, -1, -1, -1.0).Count(), 0)
end sub

' ------------------------------------------------------------ seasons + episodes

sub tvTestSeasons()
    s0 = tvSeason(30, 0, [tvEp(301, 1, {})], {})
    s2 = tvSeason(32, 2, [tvEp(321, 1, {})], {})
    s1 = tvSeason(31, 1, [tvEp(311, 1, {}), tvEp(312, 2, {})], {})
    ordered = vdOrderedSeasons([s0, s2, s1])
    tvEq("specials sort last", ordered[2].seasonNumber, 0)
    tvEq("season 1 first", ordered[0].seasonNumber, 1)
    tvEq("season label number", vdSeasonLabel(s1), "Season 1")
    tvEq("season label specials", vdSeasonLabel(s0), "Specials")
    titled = tvSeason(33, 3, [], { title: "Part Two" })
    tvEq("season label title wins", vdSeasonLabel(titled), "Part Two")
    tvEq("heading two seasons", vdSeasonsHeading([s1, s2]), "2 Seasons")
    tvEq("heading one + specials", vdSeasonsHeading([s1, s0]), "1 Season + Specials")
    tvEq("heading specials only", vdSeasonsHeading([s0]), "Specials")
    tvEq("heading one", vdSeasonsHeading([s1]), "1 Season")
    tvEq("count uses list size", vdSeasonCountText(s1), "2 Episodes")
    one = tvSeason(34, 4, [tvEp(341, 1, {})], {})
    tvEq("count singular", vdSeasonCountText(one), "1 Episode")
    empty = tvSeason(35, 5, [], { episodeTotal: 9 })
    tvEq("count falls to total", vdSeasonCountText(empty), "9 Episodes")

    today = 20261210
    owned = tvEp(1, 1, {})
    tvEq("state owned", vdEpisodeState(owned, today), "OWNED")
    future = tvEp(2, 2, { owned: false, airDate: "2026-12-25" })
    tvEq("state upcoming", vdEpisodeState(future, today), "UPCOMING")
    tvEq("pretty day", vdPrettyDay("2026-12-25"), "Dec 25, 2026")
    tvEq("state tag airs", vdEpisodeStateTag(future, today), "Airs Dec 25, 2026")
    past = tvEp(3, 3, { owned: false, airDate: "2026-11-01" })
    tvEq("state missing", vdEpisodeState(past, today), "MISSING")
    tvEq("state tag missing", vdEpisodeStateTag(past, today), "Missing")
    tvEq("state tag requested", vdEpisodeStateTag(tvEp(4, 4, { owned: false, airDate: "2026-11-01", wanted: "requested" }), today), "Requested")
    nodate = tvEp(5, 5, { owned: false })
    tvEq("no date is upcoming", vdEpisodeState(nodate, today), "UPCOMING")
    tvEq("no date tag", vdEpisodeStateTag(nodate, today), "Not aired yet")
    ' the yt path (vdYtEpisodeState, Android's undatedIsMissing):
    ' undated + unowned is MISSING there, never UPCOMING, while
    ' the TV semantics above stay untouched
    tvEq("yt no date is missing", vdYtEpisodeState(nodate, today), "MISSING")
    tvEq("yt bad date is missing", vdYtEpisodeState(tvEp(7, 7, { owned: false, airDate: "2026-13-40" }), today), "MISSING")
    tvEq("yt future date stays upcoming", vdYtEpisodeState(future, today), "UPCOMING")
    tvEq("yt past date missing", vdYtEpisodeState(past, today), "MISSING")
    tvEq("yt owned", vdYtEpisodeState(owned, today), "OWNED")
    tvEq("yt owned no date", vdYtEpisodeState(tvEp(8, 8, {}), today), "OWNED")
    preview = tvEp(6, 6, { owned: false, airDate: "2026-11-01", wanted: "preview" })
    tvEq("preview has no tag", vdEpisodeStateTag(preview, today), "")
    tvEq("bad date no pretty", vdPrettyDay("2026-13-40"), "")
    tvEq("leap day valid", vdPrettyDay("2028-02-29"), "Feb 29, 2028")
    tvEq("leap day invalid year", vdPrettyDay("2026-02-29"), "")

    ov = {}
    tvCheck("ep not watched", not vdIsEpWatched(owned, ov))
    ov["311"] = true
    ep311 = tvEp(311, 1, {})
    tvCheck("override watched", vdIsEpWatched(ep311, ov))
    ov["311"] = false
    tvCheck("override unwatched wins", not vdIsEpWatched(tvEp(311, 1, { watched: true }), ov))
    full = tvSeason(31, 1, [tvEp(311, 1, { watched: true }), tvEp(312, 2, { watched: true })], {})
    tvCheck("season watched", vdSeasonWatched(full, {}))
    tvCheck("show watched", vdShowWatched({ seasons: [full] }, {}))
    tvCheck("empty show not watched", not vdShowWatched({ seasons: [] }, {}))
    partial = tvSeason(31, 1, [tvEp(311, 1, { watched: true }), tvEp(312, 2, {})], {})
    tvCheck("partial season not watched", not vdSeasonWatched(partial, {}))

    ' the ShowDetail wrapper's number -> ID conversion
    ' (MoviesAndTvScreens): the New Episodes click hands
    ' over an episode NUMBER, the wrapper resolves it to
    ' the episode's ID through the initial season, and the
    ' detail matches on the ID from there
    hshow = { seasons: [s1, s2] }
    hid = vdHighlightEpisodeIdFromNumber(hshow, 1, 2)
    tvEq("highlight number converts to id", hid, 312)
    tvEq("highlight converted id focuses", vdSeasonFocusEpisodeId(hshow, s1, hid), 312)
    tvEq("highlight unknown number is 0", vdHighlightEpisodeIdFromNumber(hshow, 1, 9), 0)
    tvEq("highlight wrong season misses", vdHighlightEpisodeIdFromNumber(hshow, 2, 2), 0)
    tvEq("highlight unknown season is 0", vdHighlightEpisodeIdFromNumber(hshow, 7, 1), 0)
    tvEq("highlight number 0 is 0", vdHighlightEpisodeIdFromNumber(hshow, 1, 0), 0)
end sub

' ------------------------------------------------------------ up next

sub tvTestUpNext()
    e1 = tvEp(11, 1, { watched: true })
    e2 = tvEp(12, 2, {})
    e3 = tvEp(13, 3, {})
    s1 = tvSeason(1, 1, [e1, e2, e3], {})
    ' next up matched by episode id
    nu = { episodeId: 13, seasonNumber: 1, episodeNumber: 3, resume: true, viewOffsetMs: 5000& }
    det = { seasons: [s1], nextUp: nu }
    fp = vdFirstPlayable(det)
    tvEq("first playable is next up", fp.episode.id, 13)
    tvEq("hero offset from next up", vdNextUpOffsetMs(det, 1, e3), 5000&)
    ' next up matched by season+episode numbers
    nu2 = { episodeId: 999, seasonNumber: 1, episodeNumber: 2, resume: false, viewOffsetMs: 0& }
    det2 = { seasons: [s1], nextUp: nu2 }
    fp2 = vdFirstPlayable(det2)
    tvEq("first playable by numbers", fp2.episode.id, 12)
    tvEq("no resume no offset", vdNextUpOffsetMs(det2, 1, e2), 0&)
    ' no next up: first unwatched owned, payload order
    detNoNu = { seasons: [s1], nextUp: invalid }
    fp3 = vdFirstPlayable(detNoNu)
    tvEq("first unwatched", fp3.episode.id, 12)
    ' unowned next up is skipped
    e2u = tvEp(12, 2, { owned: false })
    s1b = tvSeason(1, 1, [e1, e2u, e3], {})
    nuUnowned = { episodeId: 12, seasonNumber: 1, episodeNumber: 2, resume: true, viewOffsetMs: 1000& }
    fp4 = vdFirstPlayable({ seasons: [s1b], nextUp: nuUnowned })
    tvEq("unowned next up skipped to unwatched", fp4.episode.id, 13)
    ' all watched: first owned
    s1c = tvSeason(1, 1, [tvEp(11, 1, { watched: true }), tvEp(12, 2, { watched: true })], {})
    fp5 = vdFirstPlayable({ seasons: [s1c], nextUp: invalid })
    tvEq("all watched first owned", fp5.episode.id, 11)
    ' nothing owned: invalid
    s1d = tvSeason(1, 1, [tvEp(11, 1, { owned: false })], {})
    tvCheck("nothing owned no play", vdFirstPlayable({ seasons: [s1d], nextUp: invalid }) = invalid)
    ' hero fallback: numbers only, never the episode id
    nuIdOnly = { episodeId: 13, seasonNumber: 9, episodeNumber: 9, resume: true, viewOffsetMs: 7000& }
    tvEq("hero fallback ignores id", vdHeroFallbackMs({ seasons: [s1], nextUp: nuIdOnly }, 1, e3), 0&)
    tvEq("hero fallback numbers", vdHeroFallbackMs(det, 1, e3), 5000&)
    tvEq("hero fallback not resume", vdHeroFallbackMs(det2, 1, e2), 0&)
    ' season focus seeds
    tvEq("focus highlight", vdSeasonFocusEpisodeId(detNoNu, s1, 13), 13)
    tvEq("focus up next in season", vdSeasonFocusEpisodeId(det, s1, 0), 13)
    tvEq("focus first unwatched", vdSeasonFocusEpisodeId(detNoNu, s1, 0), 12)
    tvEq("focus falls to first", vdSeasonFocusEpisodeId({ seasons: [s1c], nextUp: invalid }, s1c, 0), 11)
end sub

' ------------------------------------------------------------ watched marks

sub tvTestWatchedMark()
    ' episode: the mark lands, the place goes, next up naming it goes
    e1 = tvEp(11, 1, { watched: true })
    e2 = tvEp(12, 2, { positionSeconds: 600.0, bar: 0.2 })
    e3 = tvEp(13, 3, {})
    det = { seasons: [tvSeason(1, 1, [e1, e2, e3], {})], nextUp: { episodeId: 12, seasonNumber: 1, episodeNumber: 2, resume: true, viewOffsetMs: 600000& } }
    keys = vdApplyWatchedMark(det, vdMarkScopeIds(det, "episode", "12"), true)
    tvEq("episode mark one key", keys.Count(), 1)
    tvEq("episode mark key", keys[0], "episode:12")
    tvCheck("episode now watched", e2.watched)
    tvEq("episode place gone", e2.positionSeconds, 0.0)
    tvEq("episode bar gone", e2.bar, -1.0)
    tvCheck("next up naming it dropped", det.nextUp = invalid)
    tvEq("no old offset after mark", vdNextUpOffsetMs(det, 1, e2), 0&)
    tvEq("hero moves on to first unwatched", vdFirstPlayable(det).episode.id, 13)

    ' unwatched: same reset, the flag goes back
    det.nextUp = { episodeId: 0, seasonNumber: 1, episodeNumber: 2, resume: true, viewOffsetMs: 5000& }
    vdApplyWatchedMark(det, vdMarkScopeIds(det, "episode", "12"), false)
    tvCheck("unwatched flag", not e2.watched)
    tvCheck("next up by numbers dropped", det.nextUp = invalid)

    ' a mark elsewhere keeps next up
    det.nextUp = { episodeId: 13, seasonNumber: 1, episodeNumber: 3, resume: true, viewOffsetMs: 5000& }
    vdApplyWatchedMark(det, vdMarkScopeIds(det, "episode", "11"), false)
    tvCheck("unrelated next up kept", det.nextUp <> invalid)
    tvEq("unrelated offset kept", vdNextUpOffsetMs(det, 1, e3), 5000&)

    ' season and show scopes
    f1 = tvEp(21, 1, { positionSeconds: 100.0 })
    f2 = tvEp(22, 2, {})
    g1 = tvEp(31, 1, { positionSeconds: 200.0 })
    show = { seasons: [tvSeason(7, 1, [f1, f2], {}), tvSeason(8, 2, [g1], {})], nextUp: { episodeId: 31, seasonNumber: 2, episodeNumber: 1, resume: true, viewOffsetMs: 200000& } }
    sIds = vdMarkScopeIds(show, "season", "7")
    tvEq("season scope count", sIds.Count(), 2)
    tvCheck("season scope skips other season", not sIds.DoesExist("31"))
    sk = vdApplyWatchedMark(show, sIds, true)
    tvEq("season keys", sk.Count(), 2)
    tvCheck("season eps watched", f1.watched and f2.watched)
    tvEq("season place gone", f1.positionSeconds, 0.0)
    tvCheck("other season next up kept", show.nextUp <> invalid)
    tvEq("other season place kept", g1.positionSeconds, 200.0)
    all = vdMarkScopeIds(show, "show", "1")
    tvEq("show scope every episode", all.Count(), 3)
    vdApplyWatchedMark(show, all, false)
    tvCheck("show unwatched", not f1.watched and not g1.watched)
    tvEq("show place gone", g1.positionSeconds, 0.0)
    tvCheck("show next up dropped", show.nextUp = invalid)
    tvEq("show unwatched starts at the first", vdFirstPlayable(show).episode.id, 21)

    ' nothing to mark
    tvEq("no detail no keys", vdApplyWatchedMark(invalid, {}, true).Count(), 0)
    tvEq("empty scope no keys", vdApplyWatchedMark(show, {}, true).Count(), 0)
end sub

' ------------------------------------------------------------ credits

sub tvTestCredits()
    crew = [
        { name: "A", job: "Director", tmdbId: 1, photo: "" },
        { name: "B", job: "director", tmdbId: 2, photo: "" },
        { name: "C", job: "Co-Director", tmdbId: 3, photo: "" },
        { name: "D", job: "Screenplay", tmdbId: 4, photo: "" },
        { name: "E", job: "Writer", tmdbId: 5, photo: "" },
        { name: "F", job: "Story", tmdbId: 6, photo: "" },
        { name: "G", job: "Writer", tmdbId: 7, photo: "" },
        { name: "H", job: "Executive Producer", tmdbId: 8, photo: "" },
        { name: "I", job: "Creator", tmdbId: 9, photo: "" }
    ]
    dirs = vdDirectors(crew)
    tvEq("directors equals only", dirs.Count(), 2)
    wr = vdWriters(crew)
    tvEq("writers take 3", wr.Count(), 3)
    tvEq("writers order", wr[0].name, "D")
    cr = vdCreators(crew)
    tvEq("creators contains+equals", cr.Count(), 3)
    tvEq("movie credit line", vdMovieCreditLine({ crew: crew }), "Directed by A, B   ·   Written by D, E, F")
    tvEq("show credit line", vdShowCreditLine({ crew: crew }), "Created & produced by A, B, H")
    cast = [{ name: "A", character: "Lead", tmdbId: 1, photo: "" }, { name: "Z", character: "Support", tmdbId: 26, photo: "" }]
    merged = vdMovieCastAndCrew({ cast: cast, crew: crew })
    tvEq("merged skips cast-named crew", merged.Count(), 6)
    tvEq("merged crew character is job", merged[2].character, "director")
    tvEq("movie meta line", vdMovieMetaLine({ year: 1999, runtimeMinutes: 136, genres: ["Action", "Sci-Fi", "Drama", "Comedy"] }), "1999  ·  2h 16m  ·  Action, Sci-Fi, Drama")
    tvEq("show meta line", vdShowMetaLine({ year: 2021, network: "HBO", genres: ["Drama"], seasons: [tvSeason(1, 1, [], {}), tvSeason(2, 2, [], {}), tvSeason(0, 0, [], {})] }), "2021  ·  2 Seasons  ·  HBO  ·  Drama")
    tvEq("show meta one season", vdShowMetaLine({ year: 2021, network: "", genres: [], seasons: [tvSeason(1, 1, [], {})] }), "2021  ·  1 Season")
    tvEq("episode meta line", vdEpisodeMetaLine(tvSeason(9, 2, [], {}), tvEp(1, 3, { airDate: "2026-11-02", runtimeMinutes: 42 })), "S2 · E3   Nov 2, 2026   42m")
end sub

' ------------------------------------------------------------ api bodies

sub tvTestBodies()
    tvEq("mark watched body", vdMarkWatchedBody("movie", "7", true, []), "{""item_type"":""movie"",""item_id"":""7"",""watched"":true}")
    ' the detail screens' show and season toggles send NO
    ' item_ids (markWatched("show"/"season", id, watched))
    tvEq("mark watched show body has no ids", vdMarkWatchedBody("show", "3", false, []), "{""item_type"":""show"",""item_id"":""3"",""watched"":false}")
    tvEq("mark watched season body", vdMarkWatchedBody("season", "31", true, []), "{""item_type"":""season"",""item_id"":""31"",""watched"":true}")
    ' the item_ids form is the helper's other shape, the one
    ' the listening / YouTube callers use — never the show's
    tvEq("mark watched body with ids (helper form)", vdMarkWatchedBody("podcast_episode", "3", false, ["11", "12"]), "{""item_type"":""podcast_episode"",""item_id"":""3"",""watched"":false,""item_ids"":[""11"",""12""]}")
    tvEq("watchlist delete path", vdWatchlistDeletePath("episode", "42"), "/api/player/watchlist?item_type=episode&item_id=42")
    p = vdPlayPayload("movie", "7", "T", "1999", "a", "s", 0&, 8160000&, "", "AUTO")
    tvEq("play payload keeps intent auto", p.startIntent, "AUTO")
    tvEq("play payload kind", p.kind, "play")
    tvEq("play payload item", p.itemId, "7")
    p2 = vdPlayPayload("episode", "9", "E", "S", "", "", 123000&, 0&, "3", "RESUME")
    tvEq("play payload resume", p2.resumeMs, 123000&)
    tvEq("play payload parent", p2.parentId, "3")
    tvEq("play payload intent", p2.startIntent, "RESUME")
end sub

' ------------------------------------------------------------ scores + page set

sub tvTestPageSet()
    tvCheck("clamp 9.7", vdClampRating(9.7) > 6.79 and vdClampRating(9.7) < 6.81)
    tvEq("clamp raw", vdClampRating(8.0), 8.0)
    tvEq("clamp absent", vdClampRating(-1.0), 5.0)
    mv = tvMovie(1, { rating: 8.0 })
    ms = vdMovieScore(mv)
    tvCheck("movie score full", ms > 9.44 and ms < 9.46)
    bare = tvMovie(2, { rating: 8.0, hasPoster: false, hasBackdrop: false, contentRating: "", studio: "", collection: "" })
    tvCheck("movie score bare", vdMovieScore(bare) > 7.99 and vdMovieScore(bare) < 8.01)
    sh = tvShow(1, { rating: 8.0, episodeCount: 10 })
    ss = vdShowScore(sh)
    tvCheck("show score full", ss > 9.54 and ss < 9.56)
    sh2 = tvShow(2, { rating: 8.0, episodeCount: 3, network: "" })
    tvCheck("show score no bonuses", vdShowScore(sh2) > 9.14 and vdShowScore(sh2) < 9.16)

    cat = {
        movies: [
            tvMovie(1, { libraryId: 5 }),
            tvMovie(2, { libraryId: 0 }),
            tvMovie(3, { libraryId: 9 })
        ],
        shows: [tvShow(1, { libraryId: 0 }), tvShow(2, { libraryId: 5 })],
        recentEpisodes: [],
        libraries: [{ id: 5, idStr: "5", kind: "movie", name: "Kids", ownPage: true }]
    }
    main = vdPageItems(cat, "movie", 0)
    tvEq("main page excludes own-page library", main.Count(), 2)
    lib = vdPageItems(cat, "movie", 5)
    tvEq("library page only its own", lib.Count(), 1)
    tvEq("library page item", lib[0].id, 1)

    epA = { id: 1, idStr: "1", showId: 1, showTitle: "Show 1", seasonNumber: 1, episodeNumber: 1, title: "E", hasStill: false, addedAt: "", seasonId: 0, hasSeasonPoster: false, airDate: "", runtimeSeconds: -1, overview: "", newInShow: 1, progress: -1.0 }
    epB = { id: 2, idStr: "2", showId: 2, showTitle: "Show 2", seasonNumber: 1, episodeNumber: 1, title: "E", hasStill: false, addedAt: "", seasonId: 0, hasSeasonPoster: false, airDate: "", runtimeSeconds: -1, overview: "", newInShow: 1, progress: -1.0 }
    cat2 = { movies: [], shows: cat.shows, recentEpisodes: [epA, epB], libraries: cat.libraries }
    pageEps = vdPageRecentEpisodes(cat2, vdPageItems(cat2, "show", 0))
    tvEq("recent eps main page keeps main shows", pageEps.Count(), 1)
    tvEq("recent eps kept show", pageEps[0].showId, 1)

    cols = [
        { id: 1, name: "Saga", mediaType: "movie", summary: "", poster: "", memberPosters: [], pinned: false, members: [], group: "", home: false, homeTitle: "" },
        { id: 2, name: "Box Set", mediaType: "show", summary: "", poster: "", memberPosters: [], pinned: false, members: [], group: "", home: false, homeTitle: "" }
    ]
    tvEq("hub collections movies", vdHubCollections(cols, "movie").Count(), 1)
    tvEq("hub collections shows", vdHubCollections(cols, "show").Count(), 1)

    gm = [
        tvMovie(1, { genres: ["Drama", "Action"] }),
        tvMovie(2, { genres: ["Drama"] }),
        tvMovie(3, { genres: ["Comedy", "Drama"] })
    ]
    gc = vdGenreCounts(gm)
    tvEq("genre counts size", gc.Count(), 3)
    tvEq("genre top", gc[0].name, "Drama")
    tvEq("genre top count", gc[0].count, 3)
    tvEq("genre tie first seen", gc[1].name, "Action")

    nets = vdNetworks([tvShow(1, {}), tvShow(2, {}), tvShow(3, {}), tvShow(4, { network: "AMC" }), tvShow(5, { network: "AMC" }), tvShow(6, { network: "Solo" })])
    tvEq("networks min two", nets.Count(), 2)
    tvEq("networks order", nets[0].name, "HBO")

    grouped = [
        tvMovie(1, { collection: "Saga", studio: "X" }),
        tvMovie(2, { collection: "Saga", studio: "Y" }),
        tvMovie(3, { studio: "A24" }),
        tvMovie(4, { studio: "A24" }),
        tvMovie(5, { studio: "A24" }),
        tvMovie(6, { studio: "Tiny" })
    ]
    ng = vdNamedGroups(grouped)
    tvEq("named groups are collections only", ng.Count(), 1)
    tvEq("named group name", ng[0].name, "Saga")
    tvEq("named group size", ng[0].items.Count(), 2)

    colRow = { id: 9, name: "C", mediaType: "movie", summary: "", poster: "/api/video/collections/9/poster", memberPosters: [], pinned: false, members: [601, 602], group: "", home: false, homeTitle: "" }
    posters = vdCollectionRowPosters("http://x", colRow, "movie")
    tvEq("unsafe collection poster skipped", posters.Count(), 2)
    tvEq("member poster by id", posters[0], hmMoviePoster("http://x", 601))
    colRow2 = { id: 9, name: "C", mediaType: "movie", summary: "", poster: "http://cdn/p.jpg", memberPosters: [], pinned: false, members: [601], group: "", home: false, homeTitle: "" }
    posters2 = vdCollectionRowPosters("http://x", colRow2, "movie")
    tvEq("safe poster leads", posters2[0], "http://cdn/p.jpg")
    tvEq("row posters capped", posters2.Count(), 2)
end sub

' ------------------------------------------------------------ movie shelves

function tvShelfIds(shelves as object) as object
    out = []
    for each s in shelves
        out.Push(s.id)
    end for
    return out
end function

function tvHasShelf(shelves as object, id as string) as boolean
    for each s in shelves
        if s.id = id then return true
    end for
    return false
end function

function tvGetShelf(shelves as object, id as string) as object
    for each s in shelves
        if s.id = id then return s
    end for
    return invalid
end function

sub tvTestMovieShelves()
    ' small library: recently added (take 20) eats everything
    ' after new releases, exactly like Android
    small = []
    for i = 1 to 16
        yr = 2010
        if i <= 4 then yr = 2026
        small.Push(tvMovie(i, { year: yr, addedAt: "2026-0" + iplIntStr(1 + (i mod 9)) + "-15T00:00:00" }))
    end for
    catS = { movies: small, shows: [], recentEpisodes: [], libraries: [] }
    copiesS = hmBuildCopies(catS)
    pageS = vdPageItems(catS, "movie", 0)
    shelvesS = vdMovieShelves("http://x", hmCopiesMovies(copiesS, pageS), pageS, [], 2026)
    tvCheck("small lib new releases", tvHasShelf(shelvesS, "new-releases"))
    tvCheck("small lib recently added", tvHasShelf(shelvesS, "recent"))
    tvCheck("small lib no top10", not tvHasShelf(shelvesS, "top-10"))
    tvEq("new releases count", tvGetShelf(shelvesS, "new-releases").cards.Count(), 4)
    tvEq("new releases subtitle", tvGetShelf(shelvesS, "new-releases").subtitle, "2025–2026")

    ' bigger library exercising the gated shelves
    big = []
    for i = 1 to 4
        big.Push(tvMovie(100 + i, { year: 2026, rating: 7.0, addedAt: "2026-06-0" + iplIntStr(i) + "T00:00:00" }))
    end for
    for i = 1 to 20
        big.Push(tvMovie(200 + i, { year: 2010, rating: 6.0, addedAt: "2026-05-" + iplIntStr(10 + i) + "T00:00:00" }))
    end for
    ratings = [9.0, 9.0, 9.0, 9.0, 9.0, 9.0, 8.0, 8.0, 8.0, 8.0]
    for i = 1 to 10
        big.Push(tvMovie(300 + i, { year: 2015, rating: ratings[i - 1], addedAt: "2019-01-0" + iplIntStr(i) + "T00:00:00" }))
    end for
    for i = 1 to 4
        big.Push(tvMovie(400 + i, { year: 2018, rating: 8.2, hasBackdrop: false, addedAt: "2018-01-0" + iplIntStr(i) + "T00:00:00" }))
    end for
    for i = 1 to 4
        big.Push(tvMovie(500 + i, { year: 2015, rating: 7.0, runtimeSeconds: 5400, addedAt: "2017-01-0" + iplIntStr(i) + "T00:00:00" }))
    end for
    memberA = tvMovie(601, { year: 2012, rating: 6.5, collection: "Saga", addedAt: "2016-01-01T00:00:00" })
    memberB = tvMovie(602, { year: 2013, rating: 6.5, collection: "Saga", addedAt: "2016-01-02T00:00:00" })
    big.Push(memberA)
    big.Push(memberB)
    cols = [{ id: 9, idStr: "9", name: "Saga", mediaType: "movie", summary: "Two films.", poster: "", memberPosters: [], pinned: true, members: [601, 602], group: "", home: false, homeTitle: "" }]
    catB = { movies: big, shows: [], recentEpisodes: [], libraries: [] }
    copiesB = hmBuildCopies(catB)
    pageB = vdPageItems(catB, "movie", 0)
    shelvesB = vdMovieShelves("http://x", hmCopiesMovies(copiesB, pageB), pageB, cols, 2026)
    ids = tvShelfIds(shelvesB)
    tvEq("big lib shelf order", hmJoinParts(ids, ","), "new-releases,recent,top-10,collections,acclaimed,quick")
    top = tvGetShelf(shelvesB, "top-10")
    tvEq("top10 full", top.cards.Count(), 10)
    tvEq("top10 first rank", top.cards[0].rank, 1)
    tvEq("top10 first is a 9.0", top.cards[0].title, "Movie 301")
    tvCheck("top10 first rating high", top.cards[0].ratingText = "★ 9.0")
    cur = tvGetShelf(shelvesB, "collections")
    tvEq("curated subtitle", cur.subtitle, "1 collections")
    tvEq("curated card badge pinned", cur.cards[0].badge, "★")
    tvEq("curated card subtitle", cur.cards[0].subtitle, "2 films · SoulSync Collection")
    acc = tvGetShelf(shelvesB, "acclaimed")
    tvEq("acclaimed takes the backdropless", acc.cards.Count(), 4)
    qw = tvGetShelf(shelvesB, "quick")
    tvEq("quick watches count", qw.cards.Count(), 4)
    tvEq("quick watches subtitle", qw.subtitle, "Under 100 minutes")
end sub

' ------------------------------------------------------------ show shelves

sub tvTestShowShelves()
    shows = []
    for i = 1 to 20
        shows.Push(tvShow(100 + i, { rating: 6.0, network: "FillerNet", addedAt: "2026-05-" + iplIntStr(10 + i) + "T00:00:00" }))
    end for
    topRatings = [9.0, 8.5, 8.0, 7.8]
    for i = 1 to 4
        shows.Push(tvShow(200 + i, { rating: topRatings[i - 1], network: "NetA", addedAt: "2019-01-0" + iplIntStr(i) + "T00:00:00" }))
    end for
    for i = 1 to 4
        shows.Push(tvShow(300 + i, { rating: 7.0, network: "NetB", episodeCount: 6, addedAt: "2018-01-0" + iplIntStr(i) + "T00:00:00" }))
    end for
    for i = 1 to 5
        shows.Push(tvShow(400 + i, { rating: 6.5, network: "HBO", addedAt: "2017-01-0" + iplIntStr(i) + "T00:00:00" }))
    end for
    epNew = { id: 900, idStr: "900", showId: 101, showTitle: "Show 101", seasonNumber: 2, episodeNumber: 5, title: "Latest", hasStill: false, addedAt: "2026-06-01T00:00:00", seasonId: 0, hasSeasonPoster: false, airDate: "", runtimeSeconds: 2700, overview: "", newInShow: 3, progress: -1.0 }
    epOld = { id: 901, idStr: "901", showId: 101, showTitle: "Show 101", seasonNumber: 2, episodeNumber: 3, title: "Earlier", hasStill: false, addedAt: "2026-05-01T00:00:00", seasonId: 0, hasSeasonPoster: false, airDate: "", runtimeSeconds: 2700, overview: "", newInShow: 3, progress: -1.0 }
    cat = { movies: [], shows: shows, recentEpisodes: [epNew, epOld], libraries: [] }
    copies = hmBuildCopies(cat)
    pageShows = vdPageItems(cat, "show", 0)
    recentEps = vdPageRecentEpisodes(cat, pageShows)
    tvEq("recent eps both kept", recentEps.Count(), 2)
    shelves = vdShowShelves("http://x", hmCopiesShows(copies, pageShows), pageShows, recentEps, [])
    ids = tvShelfIds(shelves)
    tvEq("show shelf order", hmJoinParts(ids, ","), "new-eps,recent,top-10,mini,net-HBO")
    ne = tvGetShelf(shelves, "new-eps")
    tvEq("new ep badge", ne.cards[0].badge, "3 new")
    tvEq("new ep subtitle", ne.cards[0].subtitle, "3 new episodes · latest S2 • E5")
    tvEq("new ep action season", ne.cards[0].action.season, 2)
    tvEq("new ep action episode number", ne.cards[0].action.episode, 3)
    bo = tvGetShelf(shelves, "net-HBO")
    tvEq("best of subtitle is total", bo.subtitle, "5 series")
    tvEq("best of cards", bo.cards.Count(), 5)
    mini = tvGetShelf(shelves, "mini")
    tvEq("mini cards", mini.cards.Count(), 4)
    tvEq("mini subtitle", mini.subtitle, "12 episodes or fewer")
end sub

' ------------------------------------------------------------ smart filters

function tvSortableTitles(list as object) as object
    out = []
    for each s in list
        out.Push(s.card.title)
    end for
    return out
end function

sub tvTestFilters()
    ' splitmix64 vectors (verified against the reference)
    m0 = vdMix64(0&)
    tvEq("mix64(0) hi", m0.hi, 3793791033&)
    tvEq("mix64(0) lo", m0.lo, 2065550767&)
    m1 = vdMix64(12345&)
    tvEq("mix64(12345) hi", m1.hi, 571572824&)
    tvEq("mix64(12345) lo", m1.lo, 2849051040&)
    neg = vdMix64(-1&)
    tvCheck("mix64(-1) runs", neg.hi >= 0& and neg.lo >= 0&)

    f = vdFilterDefault()
    watchedM = vdMovieFacts(tvMovie(1, { placeWatched: true }))
    progM = vdMovieFacts(tvMovie(2, { positionSeconds: 120.0 }))
    plainM = vdMovieFacts(tvMovie(3, {}))
    tvCheck("all passes watched", vdMatches(watchedM, f))
    f.watch = "UNWATCHED"
    tvCheck("unwatched fails watched", not vdMatches(watchedM, f))
    tvCheck("unwatched fails in-progress", not vdMatches(progM, f))
    tvCheck("unwatched passes plain", vdMatches(plainM, f))
    f.watch = "IN_PROGRESS"
    tvCheck("in-progress passes prog", vdMatches(progM, f))
    tvCheck("in-progress fails watched", not vdMatches(watchedM, f))
    tvCheck("in-progress fails plain", not vdMatches(plainM, f))
    f.watch = "WATCHED"
    tvCheck("watched passes watched", vdMatches(watchedM, f))
    tvCheck("watched fails plain", not vdMatches(plainM, f))
    showF = vdShowFacts(tvShow(1, {}))
    tvCheck("show passes any watch state", vdMatches(showF, f))
    tvCheck("show knows no watch", not vdKnowsWatch(vdBuildSortables("http://x", [tvShow(1, {})], "show")))
    tvCheck("movie knows watch", vdKnowsWatch(vdBuildSortables("http://x", [tvMovie(1, {})], "movie")))

    f = vdFilterDefault()
    f.length = "SHORT"
    tvCheck("89 min is short", vdMatches(vdMovieFacts(tvMovie(1, { runtimeSeconds: 5340 })), f))
    tvCheck("90 min is not short", not vdMatches(vdMovieFacts(tvMovie(1, { runtimeSeconds: 5400 })), f))
    f.length = "FEATURE"
    tvCheck("90 min is feature", vdMatches(vdMovieFacts(tvMovie(1, { runtimeSeconds: 5400 })), f))
    tvCheck("120 min is not feature", not vdMatches(vdMovieFacts(tvMovie(1, { runtimeSeconds: 7200 })), f))
    f.length = "LONG"
    tvCheck("120 min is long", vdMatches(vdMovieFacts(tvMovie(1, { runtimeSeconds: 7200 })), f))
    f.length = "SHORT"
    tvCheck("no runtime fails length", not vdMatches(vdMovieFacts(tvMovie(1, { runtimeSeconds: -1 })), f))

    f = vdFilterDefault()
    f.minRating = 6.0
    tvCheck("unrated fails min rating", not vdMatches(vdMovieFacts(tvMovie(1, { rating: -1.0 })), f))
    tvCheck("6.5 passes min 6", vdMatches(vdMovieFacts(tvMovie(1, { rating: 6.5 })), f))
    f = vdFilterDefault()
    f.decades["1990"] = true
    tvCheck("1994 in 1990s", vdMatches(vdMovieFacts(tvMovie(1, { year: 1994 })), f))
    tvCheck("2001 not in 1990s", not vdMatches(vdMovieFacts(tvMovie(1, { year: 2001 })), f))
    tvCheck("yearless fails decades", not vdMatches(vdMovieFacts(tvMovie(1, { year: 0 })), f))
    f = vdFilterDefault()
    f.contentRatings["pg-13"] = true
    tvCheck("content rating case-insensitive", vdMatches(vdMovieFacts(tvMovie(1, { contentRating: "PG-13" })), f))
    tvCheck("content rating miss", not vdMatches(vdMovieFacts(tvMovie(1, { contentRating: "R" })), f))
    f = vdFilterDefault()
    f.studios["a24"] = true
    tvCheck("studio case-insensitive", vdMatches(vdMovieFacts(tvMovie(1, { studio: "A24" })), f))
    f = vdFilterDefault()
    f.genres["comedy"] = true
    tvCheck("genre any-match", vdMatches(vdMovieFacts(tvMovie(1, { genres: ["Drama", "Comedy"] })), f))
    tvCheck("genre miss", not vdMatches(vdMovieFacts(tvMovie(1, { genres: ["Drama"] })), f))

    tvEq("active count empty", vdActiveCount(vdFilterDefault()), 0)
    busy = vdFilterDefault()
    busy.watch = "WATCHED"
    busy.minRating = 7.0
    busy.genres["Drama"] = true
    busy.genres["Comedy"] = true
    tvEq("active count sums", vdActiveCount(busy), 4)

    ' sorts through the full apply path
    pool = [
        tvMovie(1, { title: "The Matrix", addedAt: "2026-01-02T00:00:00", rating: 7.0 }),
        tvMovie(2, { title: "Avatar", addedAt: "", rating: -1.0 }),
        tvMovie(3, { title: "Batman", addedAt: "2026-01-01T00:00:00", rating: 9.0 })
    ]
    sorts = vdBuildSortables("http://x", pool, "movie")
    sf = vdFilterDefault()
    sf.sort = "TITLE"
    sf.descending = false
    out = vdFilterSortables(sorts, "", "", sf)
    tvEq("title sort strips article", hmJoinParts(tvSortableTitles(out), ","), "Avatar,Batman,The Matrix")
    sf.descending = true
    out = vdFilterSortables(sorts, "", "", sf)
    tvEq("title sort desc", hmJoinParts(tvSortableTitles(out), ","), "The Matrix,Batman,Avatar")
    sf = vdFilterDefault()
    out = vdFilterSortables(sorts, "", "", sf)
    tvEq("added desc, blank last", hmJoinParts(tvSortableTitles(out), ","), "The Matrix,Batman,Avatar")
    sf.descending = false
    out = vdFilterSortables(sorts, "", "", sf)
    tvEq("added asc, blank still last", hmJoinParts(tvSortableTitles(out), ","), "Batman,The Matrix,Avatar")
    sf.sort = "RATING"
    sf.descending = false
    out = vdFilterSortables(sorts, "", "", sf)
    tvEq("rating asc, unrated last", hmJoinParts(tvSortableTitles(out), ","), "The Matrix,Batman,Avatar")
    sf.descending = true
    out = vdFilterSortables(sorts, "", "", sf)
    tvEq("rating desc, unrated last", hmJoinParts(tvSortableTitles(out), ","), "Batman,The Matrix,Avatar")
    sf.sort = "RANDOM"
    sf.seed = 42&
    outA = vdFilterSortables(sorts, "", "", sf)
    outB = vdFilterSortables(sorts, "", "", sf)
    tvEq("random is deterministic", hmJoinParts(tvSortableTitles(outA), ","), hmJoinParts(tvSortableTitles(outB), ","))
    tvEq("random keeps all", outA.Count(), 3)
    ' Android's sortedBy on the mixed Long is SIGNED:
    ' stableIds 1, 2, 3 with seed 42 order as 1, 3, 2
    ' (an unsigned limb compare would give 3, 2, 1)
    tvEq("random signed order", hmJoinParts(tvSortableTitles(outA), ","), "The Matrix,Batman,Avatar")

    ' genre / group pre-filters
    pool2 = [
        tvMovie(1, { title: "A", genres: ["Comedy"], collection: "Saga", studio: "X" }),
        tvMovie(2, { title: "B", genres: ["Drama"], studio: "Saga" }),
        tvMovie(3, { title: "C", genres: ["Drama"], studio: "Other" })
    ]
    sorts2 = vdBuildSortables("http://x", pool2, "movie")
    out = vdFilterSortables(sorts2, "comedy", "", vdFilterDefault())
    tvEq("genre pre-filter", out.Count(), 1)
    out = vdFilterSortables(sorts2, "", "saga", vdFilterDefault())
    tvEq("group is collection else studio", out.Count(), 2)

    dec = vdLibraryDecades(vdBuildSortables("http://x", [tvMovie(1, { year: 1994 }), tvMovie(2, { year: 1999 }), tvMovie(3, { year: 2003 }), tvMovie(4, { year: 0 })], "movie"))
    tvEq("decades distinct desc", dec.Count(), 2)
    tvEq("decades first", dec[0], 2000)
    tvEq("decades second", dec[1], 1990)
    tvEq("decade of", vdDecadeOf(1994), 1990)
    tvEq("decade of none", vdDecadeOf(0), 0)
    tvEq("sort title the", vdSortTitle("The Matrix"), "matrix")
    tvEq("sort title an", vdSortTitle("An Affair"), "affair")
    tvEq("sort title bare a", vdSortTitle("A"), "a")
end sub

' ------------------------------------------------------------ pills

sub tvTestPills()
    f = vdFilterDefault()
    decades = [2000, 1990]
    pills = vdPills(f, decades, true)
    tvEq("movie pill count", pills.Count(), 6)
    tvEq("pill 1 sort", pills[0].label, "Sort: Date added")
    tvCheck("pill sort unselected", not pills[0].selected)
    tvEq("pill 2 dir", pills[1].label, "Newest first")
    tvEq("pill 3 watch", pills[2].label, "Watched: Any")
    tvEq("pill 4 decade", pills[3].label, "Any decade")
    tvEq("pill 5 rating", pills[4].label, "Any rating")
    tvEq("pill 6 length", pills[5].label, "Any length")
    pillsShow = vdPills(f, decades, false)
    tvEq("show pill count", pillsShow.Count(), 4)
    pillsOne = vdPills(f, [1990], true)
    tvEq("one decade no decade pill", pillsOne.Count(), 5)

    cycled = vdCyclePill(f, "sort", decades, 777&)
    tvEq("sort cycles to title", cycled.sort, "TITLE")
    tvEq("title default is a-to-z", cycled.descending, false)
    tvEq("sort cycle reseeds", cycled.seed, 777&)
    cycled2 = vdCyclePill(cycled, "sort", decades, 888&)
    tvEq("sort cycles to year", cycled2.sort, "YEAR")
    tvEq("year default newest", cycled2.descending, true)
    toggled = vdCyclePill(f, "dir", decades, 0&)
    tvEq("dir toggles", toggled.descending, false)
    w = vdCyclePill(f, "watch", decades, 0&)
    tvEq("watch cycles", w.watch, "UNWATCHED")
    r = vdCyclePill(f, "rating", decades, 0&)
    tvEq("rating cycles to 6", r.minRating, 6.0)
    d1 = vdCyclePill(f, "decade", decades, 0&)
    tvEq("decade cycles to first", vdSingleDecade(d1), 2000)
    d2 = vdCyclePill(d1, "decade", decades, 0&)
    tvEq("decade cycles to second", vdSingleDecade(d2), 1990)
    d3 = vdCyclePill(d2, "decade", decades, 0&)
    tvEq("decade cycles back to any", vdSingleDecade(d3), 0)
    ln = vdCyclePill(f, "length", decades, 0&)
    tvEq("length cycles", ln.length, "SHORT")

    rf = vdFilterDefault()
    rf.sort = "RANDOM"
    rf.seed = 5&
    rpills = vdPills(rf, decades, true)
    tvEq("random dir pill", rpills[1].label, "Shuffle again")
    reshuffled = vdCyclePill(rf, "dir", decades, 999&)
    tvEq("shuffle reseeds only", reshuffled.seed, 999&)
    tvEq("shuffle keeps sort", reshuffled.sort, "RANDOM")

    busy = vdFilterDefault()
    busy.sort = "TITLE"
    busy.descending = false
    busy.watch = "WATCHED"
    busy.minRating = 8.0
    busy.length = "LONG"
    busy.decades["1990"] = true
    cleared = vdCyclePill(busy, "clear", decades, 0&)
    tvEq("clear keeps sort", cleared.sort, "TITLE")
    tvEq("clear keeps direction", cleared.descending, false)
    tvEq("clear resets watch", cleared.watch, "ALL")
    tvEq("clear resets rating", cleared.minRating, -1.0)
    tvEq("clear resets decades", cleared.decades.Count(), 0)
    tvEq("clear resets length", cleared.length, "ANY")
    tvEq("clear empties count", vdActiveCount(cleared), 0)
    busyPills = vdPills(busy, decades, true)
    lastPill = busyPills[busyPills.Count() - 1]
    tvEq("clear pill appears when active", lastPill.id, "clear")
    tvEq("busy watch pill label", busyPills[2].label, "Watched")
    tvCheck("busy watch pill selected", busyPills[2].selected)

    ' ---- the page layout (PageShelves): hub row map,
    ' default rows, arrangedHub ordering
    mmap = vdHubRowMap("movies")
    tvEq("movies hub maps edge to thrills", mmap["edge"], "thrills")
    tvEq("movies hub maps gems to top-rated", mmap["gems"], "top-rated")
    tvEq("movies hub maps feelgood", mmap["feelgood"], "feel-good")
    tmap = vdHubRowMap("tv")
    tvEq("tv hub maps new-eps", tmap["new-eps"], "new-episodes")
    tvEq("tv hub maps acclaimed-tv", tmap["acclaimed-tv"], "acclaimed")
    tvEq("unknown page has no hub map", vdHubRowMap("home").Count(), 0)
    mrows = vdPageDefaultRows("movies")
    tvEq("movies default rows count", mrows.Count(), 12)
    tvEq("movies default first row", mrows[0].id, "continue")
    tvCheck("movies default rows all on", mrows[0].on and mrows[11].on)
    tvEq("tv default rows count", vdPageDefaultRows("tv").Count(), 13)
    hubShelves = [vdShelfAA("new-releases", "New", "", []), vdShelfAA("recent", "Recent", "", []), vdShelfAA("top-10", "Top", "", []), vdShelfAA("mini", "Mini", "", [])]
    unarranged = vdArrangedHubShelves(hubShelves, "movies", [], false)
    tvEq("unarranged keeps count", unarranged.Count(), 4)
    tvEq("unarranged keeps order", unarranged[0].id, "new-releases")
    layoutRows = [{ id: "recent", style: "standard", on: true }, { id: "new-releases", style: "standard", on: true }, { id: "top-10", style: "standard", on: false }]
    arranged = vdArrangedHubShelves(hubShelves, "movies", layoutRows, true)
    tvEq("arranged drops off rows", arranged.Count(), 3)
    tvEq("arranged follows row order 1", arranged[0].id, "recent")
    tvEq("arranged follows row order 2", arranged[1].id, "new-releases")
    tvEq("arranged unmapped shelves last", arranged[2].id, "mini")
    tvShelves = [vdShelfAA("acclaimed-tv", "Acclaimed", "", []), vdShelfAA("new-eps", "New Eps", "", [])]
    tvRows = [{ id: "new-episodes", style: "wide", on: true }, { id: "acclaimed", style: "standard", on: true }]
    tvArranged = vdArrangedHubShelves(tvShelves, "tv", tvRows, true)
    tvEq("tv arranged order 1", tvArranged[0].id, "new-eps")
    tvEq("tv arranged order 2", tvArranged[1].id, "acclaimed-tv")
end sub

sub tvTestExtras()
    data = {
        trailer: { key: "abc123", name: "Official Trailer" },
        videos: [
            { key: "abc123", name: "Official Trailer", type: "Trailer" },
            { key: "def456", name: "Making of", type: "Behind the Scenes" }
        ],
        reviews: [
            { author: "Critic", content: "Great", rating: 8.0, created: "2024-10-12", avatar: "http://x/y.jpg" }
        ],
        keywords: ["heist", "neo-noir"],
        recommendations: [
            { title: "Rec One", tmdb_id: 11, kind: "movie", poster: "/p1.jpg", year: 2001, library_id: 5 }
        ],
        similar: [
            { title: "Sim One", tmdb_id: 11, kind: "movie", poster: "/p2.jpg", year: "2002" },
            { title: "Sim Two", tmdb_id: 12, kind: "movie", year: 2003 }
        ],
        collection: {
            id: 7, name: "Heist Collection", poster: "/c.jpg",
            items: [
                { title: "First", tmdb_id: 21, kind: "movie", year: 1999 },
                { title: "Second", tmdb_id: 22, kind: "movie", year: 2001, library_id: 9 }
            ]
        }
    }
    ex = vdParseTitleExtras(data)
    tvCheck("extras trailer", ex.hasTrailer and ex.trailerKey = "abc123")
    tvEq("extras trailer name", ex.trailerName, "Official Trailer")
    tvEq("extras videos", ex.videos.Count(), 2)
    tvEq("extras video type", ex.videos[1].vtype, "Behind the Scenes")
    tvEq("extras reviews", ex.reviews.Count(), 1)
    tvEq("extras review rating", ex.reviews[0].rating, 8.0)
    tvEq("extras review author", ex.reviews[0].author, "Critic")
    tvEq("extras keywords", ex.keywords.Count(), 2)
    tvEq("extras rec lib", ex.recommendations[0].libraryId, 5)
    tvEq("extras rec year", ex.recommendations[0].yearText, "2001")
    tvEq("extras sim year str", ex.similar[0].yearText, "2002")
    tvEq("extras sim unowned", ex.similar[0].libraryId, -1)
    tvCheck("extras collection", ex.hasCollection and ex.collection.name = "Heist Collection")
    tvEq("extras collection items", ex.collection.items.Count(), 2)
    sim = vdSimilarList(ex)
    tvEq("similar merged dedupes", sim.Count(), 2)
    tvEq("similar first is rec", sim[0].title, "Rec One")
    tvEq("similar second", sim[1].title, "Sim Two")
    tvEq("video type label bts", vdVideoTypeLabel("Behind the Scenes"), "Behind the scenes")
    tvEq("video type label empty", vdVideoTypeLabel(""), "Video")
    tvEq("video type label other", vdVideoTypeLabel("Teaser"), "Teaser")

    legacy = vdParseTitleExtras({ reviews: [], review: { author: "Old", content: "Solo", rating: 6.5, created: "2020-01-01" } })
    tvEq("legacy single review", legacy.reviews.Count(), 1)
    tvEq("legacy review author", legacy.reviews[0].author, "Old")
    empty = vdParseTitleExtras(invalid)
    tvCheck("extras invalid is empty", not empty.hasTrailer and empty.videos.Count() = 0 and not empty.hasCollection)
    noAuthor = vdParseTitleExtras({ reviews: [{ content: "x" }] })
    tvEq("review default author", noAuthor.reviews[0].author, "Anonymous")
end sub

sub tvTestVersions()
    data = { versions: [
        { item_id: 5, file_id: 51, height: 2160, resolution: "4K", video_codec: "hevc", audio_codec: "truehd", dynamic_range: "dv", audio_channels: 8.0, atmos: true, edition: "Extended Edition", size_bytes: 58200000000.0, library: "4K Movies", file_name: "heat.mkv" },
        { item_id: 5, file_id: 52, height: 1080, video_codec: "h264", audio_codec: "aac", dynamic_range: "sdr", audio_channels: 2.0, size_bytes: 8000000000.0, file_name: "heat2.mkv" }
    ] }
    vs = vdParseTitleVersions(data)
    tvEq("versions count", vs.Count(), 2)
    tvEq("version file id", vs[0].fileId, 51)
    tvEq("version headline 4k", vdVersionHeadline(vs[0]), "4K  ·  Dolby Vision  ·  Atmos 7.1  ·  HEVC")
    tvEq("version detail 4k", vdVersionDetail(vs[0]), "4K Movies  ·  58.2 GB  ·  Extended Edition")
    tvEq("version headline 1080", vdVersionHeadline(vs[1]), "1080p  ·  AAC Stereo  ·  H264")
    tvEq("version detail size only", vdVersionDetail(vs[1]), "8.0 GB")
    tvEq("versions invalid", vdParseTitleVersions(invalid).Count(), 0)
    tvEq("versions missing key", vdParseTitleVersions({}).Count(), 0)
    tvEq("pretty range hdr", vdPrettyRange("hdr10"), "HDR10")
    tvEq("pretty range other", vdPrettyRange("smpte2084"), "SMPTE2084")
end sub

sub tvTestRatings()
    tr = vdParseTitleRating({ rating: 4.5, server: { average: 4.3, count: 12, distribution: { "0.5": 1, "5": 3 } }, reviews: 2, can: { rate: true, review: true, words: true, moderate: false } })
    tvCheck("rating has", tr.hasRating and tr.rating = 4.5)
    tvEq("rating server avg", tr.server.average, 4.3)
    tvEq("rating server count", tr.server.count, 12)
    tvEq("rating dist", tr.server.distribution["5"], 3)
    tvEq("rating reviews", tr.reviews, 2)
    tvCheck("rating can", tr.can.rate and tr.can.review and tr.can.words and not tr.can.moderate)
    none = vdParseTitleRating({})
    tvCheck("rating none", not none.hasRating and none.server.count = 0 and not none.can.rate)

    tvEq("star fill full", vdStarFill(4.5, 3), 1.0)
    tvEq("star fill half", vdStarFill(4.5, 4), 0.5)
    tvEq("star fill empty", vdStarFill(4.5, 5), 0.0)
    tvEq("star snap", vdStarSnap(4.26), 4.5)
    tvEq("star snap zero", vdStarSnap(0.0), -1.0)
    tvEq("star snap clamp", vdStarSnap(5.4), 5.0)
    tvEq("avg text", vdStarAverageText(tr.server), "4.3")
    tvEq("avg text none", vdStarAverageText(none.server), "")
    tvEq("rate btn unrated", vdRateButtonText(false, -1.0), "Rate")
    tvEq("rate btn half", vdRateButtonText(true, 4.5), "4½")
    tvEq("rate btn whole", vdRateButtonText(true, 4.0), "4")
    tvEq("rate btn half only", vdRateButtonText(true, 0.5), "½")
    tvEq("star text half", vdStarText(true, 4.5), "4.5")
    tvEq("star text whole", vdStarText(true, 4.0), "4")
    tvEq("ratings count", vdRatingsCountText(12), "12 ratings")
    tvEq("ratings count one", vdRatingsCountText(1), "1 rating")
    counts = vdStarCounts(tr.server.distribution)
    tvEq("star counts len", counts.Count(), 10)
    tvEq("star counts low", counts[0], 1)
    tvEq("star counts high", counts[9], 3)
    heights = vdStarBarHeights(tr.server.distribution)
    tvEq("bar height max", heights[9], 100)
    tvEq("bar height third", heights[0], 33)
    tvEq("caption resting", vdStarCaption(tr.server.distribution, -1), "Most gave 5")
    tvEq("caption picked", vdStarCaption(tr.server.distribution, 0), "1 person gave ½")
    tvEq("caption empty", vdStarCaption({}, -1), "")
    tvEq("review stars", vdReviewStarsText(8.0), "4.0")
    tvEq("review stars none", vdReviewStarsText(0.0), "")
    tvEq("set rating body", vdSetRatingBody(true, 4.5), "{""rating"":4.5}")
    tvEq("clear rating body", vdSetRatingBody(false, -1.0), "{""rating"":0}")
    tvEq("save review body", vdSaveReviewBody(true, 5.0, "Great", true, true, false), "{""rating"":5,""body"":""Great"",""spoiler"":true,""shared"":false}")
    tvEq("save review no words", vdSaveReviewBody(true, 5.0, "Great", false, false, true), "{""rating"":5,""body"":null,""spoiler"":false,""shared"":true}")

    nowS = 1767225600.0 + 30 * 86400.0
    tvEq("age hours", vdAgeText(nowS - 3 * 3600.0, nowS), "3h ago")
    tvEq("age minutes", vdAgeText(nowS - 90.0, nowS), "1m ago")
    tvEq("age now", vdAgeText(nowS - 10.0, nowS), "just now")
    tvEq("age days", vdAgeText(nowS - 2 * 86400.0, nowS), "2d ago")
    tvEq("age date", vdAgeText(1767225600.0, nowS), "Jan 1")

    page = vdParseReviewsPage({
        mine: { id: "r1", profile_id: 3, profile: { name: "Me", avatar_color: "#fff", avatar_url: "" }, body: "Mine", spoiler: false, shared: true, mine: true, created_at: 1760000000.0, rating: 5.0, helpful: 0, replies: [] },
        reviews: [
            { id: "r2", profile_id: 4, profile: { name: "Ana" }, body: "Theirs", created_at: 1760000100.0, edited_at: 1760000200.0, rating: 4.0, helpful: 2, my_helpful: true, friend: true, replies: [
                { id: "rp1", profile_id: 5, profile: { name: "Bo" }, body: "Agree", mine: false, created_at: 1760000300.0 }
            ] }
        ],
        total: 1, rating: 4.5, server: { average: 4.5, count: 2, distribution: {} }, can: { rate: true, review: true, words: false, moderate: false }
    })
    tvCheck("page mine", page.mine <> invalid and page.mine.body = "Mine")
    tvEq("page reviews", page.reviews.Count(), 1)
    tvEq("page review helpful", page.reviews[0].helpful, 2)
    tvCheck("page review flags", page.reviews[0].myHelpful and page.reviews[0].friend)
    tvEq("page reply", page.reviews[0].replies.Count(), 1)
    tvEq("page reply name", page.reviews[0].replies[0].profileName, "Bo")
    tvEq("page total", page.total, 1)
    tvCheck("section shows", vdShowReviewsSection(page))
    emptyPage = vdParseReviewsPage({ reviews: [], total: 0, server: { average: -1.0, count: 0 }, can: { rate: false, review: false } })
    tvCheck("section hides for guest", not vdShowReviewsSection(emptyPage))
    emptyWritable = vdParseReviewsPage({ reviews: [], total: 0, server: { count: 0 }, can: { review: true } })
    tvCheck("section shows when writable", vdShowReviewsSection(emptyWritable))
end sub

sub tvTestDiscovery()
    detail = {
        kind: "movie", id: 5, title: "Heat", studio: "Warner Bros", network: "",
        cast: [
            { name: "Al Pacino", character: "Hanna", photo: "", tmdbId: 101 },
            { name: "Robert De Niro", character: "McCauley", photo: "", tmdbId: 102 },
            { name: "Val Kilmer", character: "Chris", photo: "", tmdbId: 103 }
        ],
        crew: [ { name: "Michael Mann", job: "Director", tmdbId: 100, photo: "" } ]
    }
    featured = vdFeaturedPeople(detail, "Director")
    tvEq("featured count", featured.Count(), 3)
    tvEq("featured first", featured[0].railTitle, "More from Michael Mann")
    tvEq("featured second", featured[1].railTitle, "More with Al Pacino")
    tvEq("featured third", featured[2].railTitle, "More with Robert De Niro")
    tvCheck("self credit self", vdIsSelfCredit("Self"))
    tvCheck("self credit himself", vdIsSelfCredit("Himself - Guest"))
    tvCheck("self credit herself", vdIsSelfCredit("Herself (archive footage)"))
    tvCheck("self credit role", not vdIsSelfCredit("Detective"))
    tvCheck("self credit name", not vdIsSelfCredit("Selfridge"))
    tvCheck("self credit empty", not vdIsSelfCredit(""))

    mSelf = tvCatMovie(5, "Heat", 1995, 8.0, 500, "Warner Bros")
    mWb1 = tvCatMovie(6, "WB One", 2001, 7.5, 501, "Warner Bros")
    mWb2 = tvCatMovie(7, "WB Two", 1999, 9.0, 502, "warner bros")
    mOther = tvCatMovie(8, "Other One", 2020, 9.5, 503, "Other")
    mCredit = tvCatMovie(9, "Credit Film", 2010, 7.0, 504, "Other")
    catalog = { movies: [mSelf, mWb1, mWb2, mOther, mCredit], shows: [] }
    collections = [ { id: 31, name: "Mann Collection", mediaType: "movie", members: [5, 6, 9] } ]
    extrasCollection = { id: 7, name: "Heist Collection", poster: "", items: [
        { title: "Heat", tmdbId: 500, kind: "movie", poster: "", yearText: "1995", libraryId: 5 },
        { title: "First", tmdbId: 21, kind: "movie", poster: "/f.jpg", yearText: "1999", libraryId: -1 },
        { title: "Second", tmdbId: 22, kind: "movie", poster: "", yearText: "2001", libraryId: 9 }
    ] }
    mann = { credits: [
        { kind: "movie", tmdbId: 504, title: "Credit Film", role: "Director", yearText: "2010", libraryId: 9 },
        { kind: "movie", tmdbId: 500, title: "Heat", role: "Director", yearText: "1995", libraryId: 5 },
        { kind: "movie", tmdbId: 999, title: "Unowned", role: "Director", yearText: "2011", libraryId: -1 },
        { kind: "movie", tmdbId: 501, title: "WB One", role: "Self", yearText: "2001", libraryId: 6 }
    ] }
    people = { "100": mann, "101": invalid }
    rails = vdDiscoveryRails("movie", 5, detail, extrasCollection, catalog, collections, people, "http://base")
    tvEq("rails count", rails.Count(), 4)
    tvEq("rail franchise title", rails[0].title, "Heist Collection · 1 of 2 more")
    tvEq("rail franchise items", rails[0].items.Count(), 2)
    tvEq("rail franchise first", rails[0].items[0].title, "First")
    tvEq("rail franchise unowned", rails[0].items[0].libraryId, -1)
    tvEq("rail franchise owned", rails[0].items[1].libraryId, 9)
    tvEq("rail collection title", rails[1].title, "In Mann Collection")
    tvEq("rail collection items", rails[1].items.Count(), 2)
    tvEq("rail person title", rails[2].title, "More from Michael Mann")
    tvEq("rail person items", rails[2].items.Count(), 1)
    tvEq("rail maker title", rails[3].title, "More from Warner Bros")
    tvEq("rail maker first", rails[3].items[0].title, "WB Two")
    tvEq("rail maker second", rails[3].items[1].title, "WB One")
    owned = vdOwnedDiscoveryRails(rails)
    tvEq("owned rails count", owned.Count(), 2)
    tvEq("owned rail first", owned[0].title, "In Mann Collection")
    tvEq("owned rail second", owned[1].title, "More from Warner Bros")
    noCatalog = vdDiscoveryRails("movie", 5, detail, invalid, invalid, [], {}, "http://base")
    tvEq("rails without data", noCatalog.Count(), 0)
end sub

function tvCatMovie(id as integer, title as string, year as integer, rating as float, tmdbId as integer, studio as string) as object
    return { id: id, idStr: iplIntStr(id), title: title, year: year, rating: rating, tmdbId: tmdbId, studio: studio, network: "" }
end function

' ------------------------------------------------------------ more flows (detail More sheets)

sub tvTestMoreFlows()
    ' vdRelativeArt (OfflineMigration.relativeArtwork)
    tvEq("relart blank", vdRelativeArt(""), "")
    tvEq("relart invalid", vdRelativeArt(invalid), "")
    tvEq("relart full poster", vdRelativeArt("http://host:8008/api/video/poster/movie/5?w=342"), "/api/video/poster/movie/5?w=342")
    tvEq("relart already relative", vdRelativeArt("/api/x.jpg"), "/api/x.jpg")
    tvEq("relart external https", vdRelativeArt("https://i.ytimg.com/vi/abc/hq.jpg"), "https://i.ytimg.com/vi/abc/hq.jpg")
    tvEq("relart trims", vdRelativeArt("  http://h/api/a  "), "/api/a")

    ' vdJsonDouble (kotlinx Double writing)
    tvEq("jsondouble zero", vdJsonDouble(0.0), "0.0")
    tvEq("jsondouble integral", vdJsonDouble(4860.0), "4860.0")
    tvEq("jsondouble fraction", vdJsonDouble(1.5), "1.5")

    ' vdPlaylistEntryJson (VideoPlaylistEntry, field order + nulls)
    e1 = { itemType: "movie", itemId: "5", title: "Toy Story", subtitle: "1995", hasArtwork: true, artwork: "/api/video/poster/movie/5?w=342", durationS: 4860.0, hasParent: false, parentId: "" }
    tvEq("entry movie json", vdPlaylistEntryJson(e1), "{""id"":null,""position"":null,""item_type"":""movie"",""item_id"":""5"",""title"":""Toy Story"",""subtitle"":""1995"",""artwork"":""/api/video/poster/movie/5?w=342"",""duration_s"":4860.0,""parent_id"":null}")
    e2 = { itemType: "episode", itemId: "9", title: "Ep One", subtitle: "Show · S1E1", hasArtwork: false, artwork: "", durationS: 0.0, hasParent: true, parentId: "7" }
    tvEq("entry episode json", vdPlaylistEntryJson(e2), "{""id"":null,""position"":null,""item_type"":""episode"",""item_id"":""9"",""title"":""Ep One"",""subtitle"":""Show \u00b7 S1E1"",""artwork"":null,""duration_s"":0.0,""parent_id"":""7""}")
    tvEq("create with item body", vdCreatePlaylistWithItemBody("Faves", vdPlaylistEntryJson(e1)), "{""name"":""Faves"",""description"":"""",""items"":[" + vdPlaylistEntryJson(e1) + "]}")
    ' the menu-built entry the detail page sends
    ' (dtPlaylistEntry is screen-level; these are its
    ' values): duration_s at the model's 0.0 default and
    ' the episode's own still as its artwork
    e3 = { itemType: "episode", itemId: "9", title: "Ep One", subtitle: "Show · S1E1", hasArtwork: true, artwork: "/api/video/poster/episode/9?w=500", durationS: 0.0, hasParent: true, parentId: "7" }
    tvEq("entry episode menu json", vdPlaylistEntryJson(e3), "{""id"":null,""position"":null,""item_type"":""episode"",""item_id"":""9"",""title"":""Ep One"",""subtitle"":""Show \u00b7 S1E1"",""artwork"":""/api/video/poster/episode/9?w=500"",""duration_s"":0.0,""parent_id"":""7""}")

    ' vdInfoParse (wrapped + direct, blank rows / empty sections dropped)
    wrapped = ParseJSON("{""success"":true,""info"":{""title"":""T"",""subtitle"":""S"",""artwork"":""/a.jpg"",""sections"":[{""title"":""File"",""rows"":[{""label"":""Size"",""value"":""1 GB"",""mono"":false,""copy"":true},{""label"":""Blank"",""value"":""  ""}]},{""title"":""Empty"",""rows"":[{""label"":""X"",""value"":""""}]}]}}")
    info = vdInfoParse(wrapped)
    tvCheck("info wrapped present", info.present)
    tvEq("info title", info.title, "T")
    tvCheck("info artwork", info.hasArtwork and info.artwork = "/a.jpg")
    tvEq("info sections kept", info.sections.Count(), 1)
    tvEq("info rows kept", info.sections[0].rows.Count(), 1)
    tvCheck("info row copy flag", info.sections[0].rows[0].copy)
    direct = vdInfoParse(ParseJSON("{""title"":""D"",""sections"":[]}"))
    tvCheck("info direct present", direct.present)
    ' ItemInfoParser.parse roots at info only when it is
    ' an object, and ANY JSON object decodes — an empty
    ' or unusual body is the sheet's "no details yet"
    ' state, not its error state
    emptyInfo = vdInfoParse(ParseJSON("{}"))
    tvCheck("info empty present", emptyInfo.present)
    tvEq("info empty no sections", emptyInfo.sections.Count(), 0)
    tvCheck("info null wrap roots outer", vdInfoParse(ParseJSON("{""info"":null}")).present)
    junkWrap = vdInfoParse(ParseJSON("{""info"":""junk"",""title"":""Outer"",""sections"":[{""title"":""F"",""rows"":[{""label"":""L"",""value"":""V""}]}]}"))
    tvCheck("info junk wrap roots outer", junkWrap.present and junkWrap.title = "Outer" and junkWrap.sections.Count() = 1)
    tvCheck("info array not present", not vdInfoParse(ParseJSON("[1,2]")).present)
    tvCheck("info invalid not present", not vdInfoParse(invalid).present)

    ' vdInfoErrorMessage (ItemInfoResponse.message)
    tvEq("info err 404", vdInfoErrorMessage(404, ""), "This isn't on the server any more.")
    tvEq("info err 403", vdInfoErrorMessage(403, ""), "This profile can't see this.")
    tvEq("info err 401", vdInfoErrorMessage(401, ""), "Not signed in. Pick your profile again.")
    tvEq("info err body message", vdInfoErrorMessage(500, "{""message"":""Boom""}"), "Boom")
    tvEq("info err spaced error", vdInfoErrorMessage(500, "{""error"":""some words here""}"), "some words here")
    tvEq("info err oneword error", vdInfoErrorMessage(500, "{""error"":""oneword""}"), "The server couldn't load the info. Try again.")
    tvEq("info err generic", vdInfoErrorMessage(500, ""), "The server couldn't load the info. Try again.")

    ' vdIssuePresets (presetsFor)
    pm = vdIssuePresets("movie")
    tvEq("presets movie count", pm.Count(), 6)
    tvEq("presets movie first", pm[0].key, "playback")
    hasMissing = false
    for each p in pm
        if p.key = "missing" then hasMissing = true
    end for
    tvCheck("presets movie no missing", not hasMissing)
    ps = vdIssuePresets("season")
    tvEq("presets season count", ps.Count(), 3)
    tvEq("presets season first", ps[0].key, "missing")
    tvEq("presets missing category", ps[0].category, "other")
    pt = vdIssuePresets("track")
    tvEq("presets track count", pt.Count(), 5)
    hasSubs = false
    for each p in pt
        if p.key = "subtitles" then hasSubs = true
    end for
    tvCheck("presets track no subtitles", not hasSubs)

    ' vdEpisodeReportTitle (IssueReport.episode): the
    ' episode's own title rides only when it has one
    tvEq("report ep title full", vdEpisodeReportTitle("Show", 1, 2, "Pilot"), "Show · S1E2 · Pilot")
    tvEq("report ep title bare", vdEpisodeReportTitle("Show", 3, 12, ""), "Show · S3E12")

    ' vdIssueBody / the video-issues mirror
    tvEq("issue body", vdIssueBody("movie", "5", "Title", "1995", "playback", "note text", 0, ""), "{""item_type"":""movie"",""item_id"":""5"",""title"":""Title"",""subtitle"":""1995"",""category"":""playback"",""note"":""note text"",""position_sec"":0,""part"":null}")
    tvEq("issue body part", vdIssueBody("movie", "6", "T", "", "audio", "", 0, "99"), "{""item_type"":""movie"",""item_id"":""6"",""title"":""T"",""subtitle"":"""",""category"":""audio"",""note"":"""",""position_sec"":0,""part"":""99""}")
    tvEq("video category playback", vdVideoIssueCategory("playback"), "playback_issue")
    tvEq("video category subtitles", vdVideoIssueCategory("subtitles"), "subtitle_issue")
    tvEq("video category missing", vdVideoIssueCategory("missing"), "missing_content")
    tvEq("video category other", vdVideoIssueCategory("whatever"), "other")
    tvEq("video issue body", vdVideoIssueBody("movie", 5, "playback_issue", "Title", "  note  "), "{""entity_type"":""movie"",""entity_id"":5,""category"":""playback_issue"",""title"":""Title"",""description"":""note""}")
    tvEq("video issue body blank note", vdVideoIssueBody("episode", 9, "other", "T", "   "), "{""entity_type"":""episode"",""entity_id"":9,""category"":""other"",""title"":""T"",""description"":null}")

    ' vdCopyChipLabels / vdMainCopyIndex over TitleVersion rows
    c1 = { itemId: 5, fileId: 51, height: 1080, resolution: "", videoCodec: "", audioCodec: "", dynamicRange: "", audioChannels: 2.0, atmos: false, edition: "", sizeBytes: 100.0, library: "Movies", fileName: "a.mkv" }
    c2 = { itemId: 5, fileId: 52, height: 1080, resolution: "", videoCodec: "", audioCodec: "", dynamicRange: "", audioChannels: 2.0, atmos: false, edition: "", sizeBytes: 300.0, library: "Movies 2", fileName: "b.mkv" }
    c3 = { itemId: 9, fileId: 91, height: 2160, resolution: "", videoCodec: "", audioCodec: "", dynamicRange: "", audioChannels: -1.0, atmos: false, edition: "", sizeBytes: 999.0, library: "Movies", fileName: "c.mkv" }
    labels = vdCopyChipLabels([c1, c2, c3])
    tvEq("copy labels count", labels.Count(), 3)
    tvCheck("copy twin a disambiguated", labels[0] <> labels[1] and instr(1, labels[0], " · ") > 0)
    ' ReportIssueDialog.kt:299: twins join headline and
    ' detail with TWO spaces around the dot
    tvCheck("copy twin sep two spaces", instr(1, labels[0], "Stereo  ·  Movies") > 0)
    tvCheck("copy unique plain", instr(1, labels[2], " · ") = 0)
    ' a lone copy with a blank headline falls back to
    ' its versionDetail; blank twins still get the
    ' detail appended after the two-space separator
    c4 = { itemId: 9, fileId: 92, height: 0, resolution: "", videoCodec: "", audioCodec: "", dynamicRange: "", audioChannels: -1.0, atmos: false, edition: "", sizeBytes: 0.0, library: "Lib", fileName: "d.mkv" }
    c5 = { itemId: 9, fileId: 93, height: 0, resolution: "", videoCodec: "", audioCodec: "", dynamicRange: "", audioChannels: -1.0, atmos: false, edition: "", sizeBytes: 0.0, library: "Lib2", fileName: "e.mkv" }
    tvEq("copy blank head fallback", vdCopyChipLabels([c4])[0], "Lib")
    tvEq("copy blank twin label", vdCopyChipLabels([c4, c5])[1], "  ·  Lib2")
    tvEq("main copy largest own", vdMainCopyIndex([c1, c2, c3], 5), 1)
    tvEq("main copy fallback first", vdMainCopyIndex([c1, c2], 7), 0)
    tvEq("main copy none", vdMainCopyIndex([], 5), -1)
end sub
