' videologic.brs — pure logic for the video browsing milestone:
' the library hub (Movies / TV Shows / per-library pages) and the
' movie / show detail pages. No SceneGraph, no network: parsing,
' grouping, filtering, sorting and formatting only, so the
' desktop harness can test it (tests/test_video.brs).
'
' TRANSLATION (method rule, Dec 10, 2026): a function-by-function
' translation of the Android code at main
' dece11dcae117ae8aa5eea50adb793068583615a (0.8.4):
'   android/app/.../player/TvCinemaVideoBrowse.kt
'     (TvCinemaMoviesHub, TvCinemaTvHub, TvCinemaBrowseScaffold)
'   android/app/.../player/VideoBrowseScreens.kt
'     (MoviesScreen, TvScreen — the page-set rule)
'   android/app/.../player/SmartFilters.kt (SmartFilter,
'     SmartFilters, LibraryFacts) and SmartFilterUi.kt
'     (TvSmartFilterPills)
'   android/app/.../player/MoviesAndTvScreens.kt
'     (MovieDetailScreen, ShowDetailScreen — data flow)
'   android/app/.../player/TvCinemaDetailScreens.kt
'     (TvCinemaMovieDetail, TvCinemaShowDetail, episodeState,
'     prettyEpisodeDay, fmtDetailRuntime)
'   android/app/.../player/TvShowSeasonView.kt (seasonLabel,
'     TvSeasonsShelf heading, wantedWord, onItsWay)
'   android/core/player/.../PlayerModels.kt (MovieDetail,
'     ShowDetail, DetailSeason, DetailEpisode, CastMember,
'     CrewMember, DetailMediaFile, ShowNextUp)
'   android/core/player/.../PlayerApiClient.kt (fetchMovieDetail,
'     fetchShowDetail, fetchProgress, markWatched, watchlist)
'   android/core/player/.../ResumeRules.kt (resumePointMs,
'     clock, resumeLabel) and ResumeControls.kt
'     (rememberResumePoint)
'   android/core/player/.../DetailPresentation.kt (mediaChips,
'     scores, resolutionLabel, codecLabel, channelsLabel,
'     languageName)
'   android/app/.../player/PersonScreen.kt (PersonScreen,
'     PersonBody) and PersonPage.kt (the vp* rules) and
'     PlayerModels.kt (PersonDetail, PersonLibrary,
'     PersonCredit, PersonJob, PersonWatch, PersonTitle,
'     PersonImage, PersonLink, PersonCollaborator)
' The page studies (docs/pages/library.md, docs/pages/detail.md)
' are orientation; where they and the code disagree, the code
' wins. Divergences are marked DIVERGENCE at the site.
'
' AA conventions match homelogic.brs: absent numbers ride
' sentinels (rating -1.0, year 0, minutes -1, id 0), absent
' strings "", absent objects invalid. Watch out: no comment
' lines inside AA literals in this file (the desktop brs
' interpreter silently corrupts a literal that contains one).

' ------------------------------------------------------------ detail parsing (PlayerModels.kt)

function vdParseCast(raw as dynamic) as object
    out = []
    if raw = invalid or rkType(raw) <> "roArray" then return out
    for each el in raw
        if rkType(el) = "roAssociativeArray"
            nm = hmPrimStr(el.name)
            if nm <> ""
                out.Push({
                    name: nm,
                    character: hmPrimStr(el.character),
                    photo: hmPrimStr(el.photo),
                    tmdbId: hmIntOrDef(el.tmdb_id, 0)
                })
            end if
        end if
    end for
    return out
end function

function vdParseCrew(raw as dynamic) as object
    out = []
    if raw = invalid or rkType(raw) <> "roArray" then return out
    for each el in raw
        if rkType(el) = "roAssociativeArray"
            nm = hmPrimStr(el.name)
            if nm <> ""
                out.Push({
                    name: nm,
                    job: hmPrimStr(el.job),
                    tmdbId: hmIntOrDef(el.tmdb_id, 0),
                    photo: hmPrimStr(el.photo)
                })
            end if
        end if
    end for
    return out
end function

function vdParseMediaFile(raw as dynamic) as object
    f = {
        resolution: "", videoCodec: "", audioCodec: "",
        audioChannels: -1, dynamicRange: "", atmos: 0,
        audioLanguages: "", sizeBytes: 0.0
    }
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return f
    f.resolution = hmPrimStr(raw.resolution)
    f.videoCodec = hmPrimStr(raw.video_codec)
    f.audioCodec = hmPrimStr(raw.audio_codec)
    f.audioChannels = hmIntOrDef(raw.audio_channels, -1)
    f.dynamicRange = hmPrimStr(raw.dynamic_range)
    f.atmos = hmIntOrDef(raw.atmos, 0)
    f.audioLanguages = hmPrimStr(raw.audio_languages)
    sz = hmFloatOrInvalid(raw.size_bytes)
    if sz <> invalid then f.sizeBytes = sz
    return f
end function

function vdParseFiles(raw as dynamic) as object
    out = []
    if raw = invalid or rkType(raw) <> "roArray" then return out
    for each el in raw
        if rkType(el) = "roAssociativeArray" then out.Push(vdParseMediaFile(el))
    end for
    return out
end function

' MovieDetail.title / ShowDetail.title are required Strings
' in PlayerModels.kt (no default): a missing or mistyped
' title fails the whole kotlinx decode, so the parsers
' require a real string here even though display_title may
' replace it afterwards.
function vdHasStringTitle(data as object) as boolean
    if not data.DoesExist("title") then return false
    t = rkType(data.title)
    return t = "String" or t = "roString"
end function

' The detail payloads swap display_title into the title when it
' is non-blank (fetchMovieDetail / fetchShowDetail).
function vdDetailTitle(data as object) as string
    dt = hmPrimStr(data.display_title)
    if hmTrim(dt) <> "" then return dt
    return hmPrimStr(data.title)
end function

function vdRatingOrSentinel(v as dynamic) as float
    f = hmFloatOrInvalid(v)
    if f = invalid then return -1.0
    return f
end function

function vdParseMovieDetail(data as dynamic) as object
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    id = hmIntOrInvalid(data.id)
    if id = invalid then return invalid
    if not vdHasStringTitle(data) then return invalid
    return {
        kind: "movie",
        id: id,
        idStr: hmIdStr(id),
        title: vdDetailTitle(data),
        logo: hmPrimStr(data.logo),
        year: hmIntOrDef(data.year, 0),
        overview: hmPrimStr(data.overview),
        tagline: hmPrimStr(data.tagline),
        contentRating: hmPrimStr(data.content_rating),
        rating: vdRatingOrSentinel(data.rating),
        genres: hmStringList(data.genres),
        runtimeMinutes: hmIntOrDef(data.runtime_minutes, -1),
        hasPoster: hmBoolOrDef(data.has_poster, false),
        hasBackdrop: hmBoolOrDef(data.has_backdrop, false),
        studio: hmPrimStr(data.studio),
        cast: vdParseCast(data.cast),
        crew: vdParseCrew(data.crew),
        watched: hmBoolOrDef(data.watched, false),
        imdbRating: vdRatingOrSentinel(data.imdb_rating),
        rtRating: hmIntOrDef(data.rt_rating, -1),
        metacritic: hmIntOrDef(data.metacritic, -1),
        files: vdParseFiles(data.files),
        subtitleLangs: hmStringList(data.subtitle_langs)
    }
end function

function vdParseEpisode(raw as dynamic) as object
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    id = hmIntOrInvalid(raw.id)
    if id = invalid then return invalid
    epNum = hmIntOrInvalid(raw.episode_number)
    if epNum = invalid then return invalid
    posS = hmFloatOrInvalid(raw.position_seconds)
    posVal = 0.0
    if posS <> invalid then posVal = posS
    durS = hmFloatOrInvalid(raw.duration_seconds)
    durVal = -1.0
    if durS <> invalid then durVal = durS
    watchedFlag = hmBoolOrDef(raw.watched, false)
    durInt = -1
    if durVal >= 0 then durInt = int(durVal)
    return {
        id: id,
        idStr: hmIdStr(id),
        episodeNumber: epNum,
        title: hmPrimStr(raw.title),
        overview: hmPrimStr(raw.overview),
        airDate: hmPrimStr(raw.air_date),
        runtimeMinutes: hmIntOrDef(raw.runtime_minutes, -1),
        hasStill: hmBoolOrDef(raw.has_still, false),
        owned: hmBoolOrDef(raw.owned, true),
        wanted: hmPrimStr(raw.wanted),
        rating: vdRatingOrSentinel(raw.rating),
        watched: watchedFlag,
        resolution: hmPrimStr(raw.resolution),
        positionSeconds: posVal,
        durationSeconds: durVal,
        bar: hmYtProgress(posVal, durInt, watchedFlag)
    }
end function

function vdParseSeason(raw as dynamic) as object
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    sNum = hmIntOrInvalid(raw.season_number)
    if sNum = invalid then return invalid
    eps = []
    if raw.DoesExist("episodes") and rkType(raw.episodes) = "roArray"
        for each el in raw.episodes
            ep = vdParseEpisode(el)
            if ep <> invalid then eps.Push(ep)
        end for
    end if
    return {
        id: hmIntOrDef(raw.id, 0),
        seasonNumber: sNum,
        title: hmPrimStr(raw.title),
        hasPoster: hmBoolOrDef(raw.has_poster, false),
        episodeTotal: hmIntOrDef(raw.episode_total, 0),
        episodeOwned: hmIntOrDef(raw.episode_owned, 0),
        episodes: eps
    }
end function

function vdParseNextUp(raw as dynamic) as object
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    sNum = hmIntOrInvalid(raw.season_number)
    nextEpNum = hmIntOrInvalid(raw.episode_number)
    if sNum = invalid or nextEpNum = invalid then return invalid
    ' ShowNextUp.view_offset_ms is a plain Long in
    ' PlayerModels.kt: a fractional (or otherwise non-integer)
    ' wire value throws in kotlinx, so it fails here too
    ' instead of truncating.
    offMs = 0&
    if raw.DoesExist("view_offset_ms")
        ov = raw.view_offset_ms
        ot = rkType(ov)
        if ot = "Integer"
            offMs = ov * 1&
        else if ot = "LongInteger"
            offMs = ov
        else
            return invalid
        end if
    end if
    return {
        episodeId: hmIntOrDef(raw.episode_id, 0),
        seasonNumber: sNum,
        episodeNumber: nextEpNum,
        resume: hmBoolOrDef(raw.resume, false),
        viewOffsetMs: offMs
    }
end function

function vdParseShowDetail(data as dynamic) as object
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    id = hmIntOrInvalid(data.id)
    if id = invalid then return invalid
    if not vdHasStringTitle(data) then return invalid
    ' a present next_up that fails its own decode fails the
    ' whole ShowDetail decode in kotlinx too
    nextUp = invalid
    if data.DoesExist("next_up") and data.next_up <> invalid
        nextUp = vdParseNextUp(data.next_up)
        if nextUp = invalid then return invalid
    end if
    seasons = []
    if data.DoesExist("seasons") and rkType(data.seasons) = "roArray"
        for each el in data.seasons
            s = vdParseSeason(el)
            if s <> invalid then seasons.Push(s)
        end for
    end if
    return {
        kind: "show",
        id: id,
        idStr: hmIdStr(id),
        title: vdDetailTitle(data),
        logo: hmPrimStr(data.logo),
        year: hmIntOrDef(data.year, 0),
        overview: hmPrimStr(data.overview),
        tagline: hmPrimStr(data.tagline),
        contentRating: hmPrimStr(data.content_rating),
        rating: vdRatingOrSentinel(data.rating),
        genres: hmStringList(data.genres),
        network: hmPrimStr(data.network),
        hasPoster: hmBoolOrDef(data.has_poster, false),
        hasBackdrop: hmBoolOrDef(data.has_backdrop, false),
        cast: vdParseCast(data.cast),
        crew: vdParseCrew(data.crew),
        seasons: seasons,
        nextUp: nextUp,
        imdbRating: vdRatingOrSentinel(data.imdb_rating),
        rtRating: hmIntOrDef(data.rt_rating, -1),
        metacritic: hmIntOrDef(data.metacritic, -1)
    }
end function

' fetchProgress's parse (PlayerApiClient.fetchProgress): the
' {progress: {position_seconds, finished}} object, or no
' progress at all. Returns {has, positionSeconds, finished}.
function vdParseProgress(data as dynamic) as object
    out = { has: false, positionSeconds: 0.0, finished: false }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("progress") then return out
    row = data.progress
    if row = invalid or rkType(row) <> "roAssociativeArray" then return out
    posVal = hmFloatOrInvalid(row.position_seconds)
    if posVal <> invalid then out.positionSeconds = posVal
    ' fetchProgress reads finished as the primitive's
    ' content compared to "true" (PlayerApiClient.kt):
    ' a JSON 1 is NOT finished — hmBoolStrict is that
    ' read, hmBoolOrDef's int fallback is not
    out.finished = hmBoolStrict(row.finished)
    out.has = true
    return out
end function

' ------------------------------------------------------------ ResumeRules.kt + ResumeControls.kt

' ResumeRules.resumePointMs(positionMs, finished): a saved
' position at or under 15 s is a fresh start.
function vdResumePointMs(positionMs as longinteger, finished as boolean) as longinteger
    if not finished and positionMs > 15000& then return positionMs
    return 0&
end function

' resumePointMs(positionSeconds: Double?, finished): the
' seconds read as (seconds * 1000).toLong().
function vdResumePointFromSeconds(seconds as float, finished as boolean) as longinteger
    ms = int(seconds * 1000.0) * 1&
    return vdResumePointMs(ms, finished)
end function

' rememberResumePoint's resolution once the fetch lands: a
' progress row reads through resumePointMs; NO row falls back
' to the fallback, itself through resumePointMs. (A failed
' fetch reads 0 — the screen's call, not this function's.)
function vdResumeFromProgress(progress as object, fallbackMs as longinteger) as longinteger
    if progress.has then return vdResumePointFromSeconds(progress.positionSeconds, progress.finished)
    return vdResumePointMs(fallbackMs, false)
end function

' ResumeRules.clock(ms): "42:10", or "1:02:03" over an hour.
' The seconds are coerced to at least 0 first, so a negative
' position reads "0:00".
function vdClock(ms as longinteger) as string
    if ms < 0& then ms = 0&
    totalSec = int(ms \ 1000&)
    h = totalSec \ 3600
    mv = (totalSec mod 3600) \ 60
    s = totalSec mod 60
    ss = iplIntStr(s)
    if len(ss) < 2 then ss = "0" + ss
    if h > 0
        mm = iplIntStr(mv)
        if len(mm) < 2 then mm = "0" + mm
        return iplIntStr(h) + ":" + mm + ":" + ss
    end if
    return iplIntStr(mv) + ":" + ss
end function

' ResumeRules.resumeLabel(ms).
function vdResumeLabel(ms as longinteger) as string
    return "Resume " + vdClock(ms)
end function

' TvCinemaDetailScreens.fmtDetailRuntime(mins): on MINUTES,
' null at <= 0 ("2h 16m" / "45m"); "" is the port's null.
function vdFmtDetailRuntime(minutes as integer) as string
    if minutes <= 0 then return ""
    h = minutes \ 60
    mv = minutes mod 60
    if h > 0 then return iplIntStr(h) + "h " + iplIntStr(mv) + "m"
    return iplIntStr(mv) + "m"
end function

' ------------------------------------------------------------ DetailPresentation.kt

' resolutionLabel: "2160" / "4k" / "1080p" -> "4K" / "1080p".
function vdResolutionLabel(raw as string) as string
    r = lcase(hmTrim(raw))
    if right(r, 1) = "p" then r = left(r, len(r) - 1)
    if r = "" then return ""
    if r = "2160" or r = "4k" or r = "uhd" then return "4K"
    if r = "sd" then return "SD"
    allDigits = true
    for i = 1 to len(r)
        c = mid(r, i, 1)
        if c < "0" or c > "9" then allDigits = false
    end for
    if allDigits then return r + "p"
    return hmTrim(raw)
end function

' codecLabel: the CODECS map, else the raw codec uppercased.
function vdCodecLabel(raw as string) as string
    c = hmTrim(raw)
    if c = "" then return ""
    k = lcase(c)
    codecs = {
        h264: "H.264", avc: "H.264", x264: "H.264",
        h265: "HEVC", hevc: "HEVC", x265: "HEVC",
        av1: "AV1", vp9: "VP9", mpeg4: "MPEG-4",
        mpeg2video: "MPEG-2", vc1: "VC-1",
        aac: "AAC", ac3: "Dolby Digital", eac3: "Dolby Digital+",
        truehd: "TrueHD", dts: "DTS", dca: "DTS", flac: "FLAC",
        opus: "Opus", mp3: "MP3"
    }
    if codecs.DoesExist(k) then return codecs[k]
    return ucase(c)
end function

' channelsLabel: 6 -> "5.1", 2 -> "Stereo", 1 -> "Mono".
function vdChannelsLabel(ch as integer) as string
    if ch <= 0 then return ""
    if ch = 1 then return "Mono"
    if ch = 2 then return "Stereo"
    return iplIntStr(ch - 1) + ".1"
end function

' languageName: the first language the file carries, as a
' display name. DIVERGENCE: Android asks java.util.Locale for
' the display language; the port maps the common codes and
' otherwise falls back to the uppercased code — Android's own
' fallback when the display name equals the code.
function vdLanguageName(code as string) as string
    first = ""
    cur = ""
    src = code
    for i = 1 to len(src) + 1
        c = ""
        if i <= len(src) then c = mid(src, i, 1)
        if c = "," or c = "/" or c = " " or i > len(src)
            if cur <> ""
                first = cur
                exit for
            end if
        else
            cur = cur + c
        end if
    end for
    if first = "" then return ""
    names = {
        en: "English", es: "Spanish", fr: "French", de: "German",
        it: "Italian", pt: "Portuguese", ja: "Japanese",
        ko: "Korean", zh: "Chinese", ru: "Russian", nl: "Dutch",
        sv: "Swedish", no: "Norwegian", nb: "Norwegian",
        da: "Danish", fi: "Finnish", pl: "Polish", tr: "Turkish",
        ar: "Arabic", hi: "Hindi", th: "Thai", vi: "Vietnamese",
        id: "Indonesian", ms: "Malay", he: "Hebrew", el: "Greek",
        cs: "Czech", hu: "Hungarian", ro: "Romanian",
        uk: "Ukrainian", fa: "Persian", ur: "Urdu", bn: "Bengali",
        ta: "Tamil", te: "Telugu", ml: "Malayalam", kn: "Kannada",
        mr: "Marathi", pa: "Punjabi", tl: "Tagalog", fil: "Filipino"
    }
    k = lcase(first)
    if names.DoesExist(k) then return names[k]
    return ucase(first)
end function

' videoChip: "4K · HEVC · HDR" from the file's picture facts.
function vdVideoChip(f as object) as string
    parts = []
    res = vdResolutionLabel(f.resolution)
    if res <> "" then parts.Push(res)
    codec = vdCodecLabel(f.videoCodec)
    if codec <> "" then parts.Push(codec)
    dr = hmTrim(f.dynamicRange)
    if dr <> "" and lcase(dr) <> "sdr" then parts.Push(ucase(dr))
    return hmJoinParts(parts, " · ")
end function

' audioChip: "English · AAC 5.1", "Atmos" when the file has it.
function vdAudioChip(f as object) as string
    parts = []
    lang = vdLanguageName(f.audioLanguages)
    if lang <> "" then parts.Push(lang)
    codecParts = []
    ac = vdCodecLabel(f.audioCodec)
    if ac <> "" then codecParts.Push(ac)
    ch = vdChannelsLabel(f.audioChannels)
    if ch <> "" then codecParts.Push(ch)
    codec = hmJoinParts(codecParts, " ")
    if codec <> "" then parts.Push(codec)
    if f.atmos > 0 then parts.Push("Atmos")
    return hmJoinParts(parts, " · ")
end function

' subtitleChip: "English subtitles", "25 subtitles", "" with none.
function vdSubtitleChip(langs as object) as string
    clean = []
    seen = {}
    for each l in langs
        t = hmTrim(l)
        if t <> "" and not seen.DoesExist(t)
            seen[t] = true
            clean.Push(t)
        end if
    end for
    if clean.Count() = 0 then return ""
    if clean.Count() = 1
        nm = vdLanguageName(clean[0])
        if nm = "" then nm = clean[0]
        return nm + " subtitles"
    end if
    return iplIntStr(clean.Count()) + " subtitles"
end function

' mediaChips: the chips from the FIRST file (the server lists
' the biggest first) + the versions chip when there are several.
function vdMediaChips(files as object, subtitleLangs as object) as object
    out = []
    if files.Count() > 0
        v = vdVideoChip(files[0])
        if v <> "" then out.Push(v)
        a = vdAudioChip(files[0])
        if a <> "" then out.Push(a)
    end if
    s = vdSubtitleChip(subtitleLangs)
    if s <> "" then out.Push(s)
    if files.Count() > 1 then out.Push(iplIntStr(files.Count()) + " versions")
    return out
end function

' scores: IMDb / Rotten Tomatoes / Metacritic / TMDB, whichever
' the title has (DetailPresentation.scores). Absent rides the
' -1 sentinels. Each entry {source, value, good}.
function vdScores(imdb as float, rt as integer, metacritic as integer, tmdb as float) as object
    out = []
    if imdb > 0 then out.Push({ source: "IMDb", value: hmFormatRating1(imdb), good: imdb >= 7.0 })
    if rt > 0 then out.Push({ source: "Rotten Tomatoes", value: iplIntStr(rt) + "%", good: rt >= 60 })
    if metacritic > 0 then out.Push({ source: "Metacritic", value: iplIntStr(metacritic), good: metacritic >= 61 })
    if tmdb > 0 then out.Push({ source: "TMDB", value: hmFormatRating1(tmdb), good: tmdb >= 7.0 })
    return out
end function

' The scores line as the Roku hero renders it (TvScoresRow's
' words): "IMDb 8.7 · ★ 8.5" — the TMDB entry carries its star,
' as TvScoreBadge draws it beside the value.
function vdScoresLine(scores as object) as string
    parts = []
    for each s in scores
        if s.source = "TMDB"
            parts.Push("★ " + s.value)
        else if s.source = "IMDb"
            parts.Push("IMDb " + s.value)
        else if s.source = "Rotten Tomatoes"
            parts.Push("RT " + s.value)
        else
            parts.Push("MC " + s.value)
        end if
    end for
    return hmJoinParts(parts, "  ·  ")
end function

' ------------------------------------------------------------ show / season helpers (TvCinemaShowDetail, TvShowSeasonView.kt)

' The TV composable's season order: sortedBy with season 0 at
' 9999, so Specials ride last.
function vdOrderedSeasons(seasons as object) as object
    indexed = []
    for i = 0 to seasons.Count() - 1
        s = seasons[i]
        key = s.seasonNumber
        if key = 0 then key = 9999
        indexed.Push({ k: key, idx: i, s: s })
    end for
    sorted = vdStableSortBy(indexed, "intkey")
    out = []
    for each e in sorted
        out.Push(e.s)
    end for
    return out
end function

' seasonLabel: the season's own title, else "Specials" / "Season N".
function vdSeasonLabel(s as object) as string
    if hmTrim(s.title) <> "" then return s.title
    if s.seasonNumber = 0 then return "Specials"
    return "Season " + iplIntStr(s.seasonNumber)
end function

' TvSeasonsShelf's heading: specials aren't a season.
function vdSeasonsHeading(seasons as object) as string
    numbered = 0
    specials = false
    for each s in seasons
        if s.seasonNumber > 0 then numbered = numbered + 1
        if s.seasonNumber = 0 then specials = true
    end for
    if numbered = 0 then return "Specials"
    if specials
        if numbered = 1 then return "1 Season + Specials"
        return iplIntStr(numbered) + " Seasons + Specials"
    end if
    if numbered = 1 then return "1 Season"
    return iplIntStr(numbered) + " Seasons"
end function

' The season card's count line: the episode list's size, else
' the payload's episode_total; "" when neither says anything.
function vdSeasonCountText(s as object) as string
    count = s.episodes.Count()
    if count = 0 then count = s.episodeTotal
    if count <= 0 then return ""
    if count = 1 then return "1 Episode"
    return iplIntStr(count) + " Episodes"
end function

' A season's episodes sorted by number (TvSeasonStrip's order;
' the payload order is NOT trusted for the strip).
function vdSortedEpisodes(season as object) as object
    indexed = []
    eps = season.episodes
    for i = 0 to eps.Count() - 1
        indexed.Push({ k: eps[i].episodeNumber, idx: i, s: eps[i] })
    end for
    sorted = vdStableSortBy(indexed, "intkey")
    out = []
    for each e in sorted
        out.Push(e.s)
    end for
    return out
end function

' episodeDate: the air date's first 10 chars parsed as an ISO
' date (LocalDate.parse), {y, m, d} or invalid.
function vdParseIsoDate(raw as string) as object
    s = hmTrim(raw)
    if len(s) > 10 then s = left(s, 10)
    if len(s) <> 10 then return invalid
    if mid(s, 5, 1) <> "-" or mid(s, 8, 1) <> "-" then return invalid
    ys = left(s, 4)
    ms = mid(s, 6, 2)
    ds = mid(s, 9, 2)
    for each part in [ys, ms, ds]
        for i = 1 to len(part)
            c = mid(part, i, 1)
            if c < "0" or c > "9" then return invalid
        end for
    end for
    y = int(val(ys))
    mo = int(val(ms))
    d = int(val(ds))
    if mo < 1 or mo > 12 then return invalid
    monthDays = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
    maxDay = monthDays[mo - 1]
    if mo = 2 and ((y mod 4 = 0 and y mod 100 <> 0) or y mod 400 = 0) then maxDay = 29
    if d < 1 or d > maxDay then return invalid
    return { y: y, m: mo, d: d }
end function

function vdDateKey(dt as object) as integer
    return dt.y * 10000 + dt.m * 100 + dt.d
end function

' episodeState: owned; aired and missing; or not aired yet (no
' date and not owned counts as not aired). todayKey is
' vdDateKey of the local today, passed in so tests can pin it.
function vdEpisodeState(ep as object, todayKey as integer) as string
    if ep.owned then return "OWNED"
    dt = vdParseIsoDate(ep.airDate)
    if dt = invalid then return "UPCOMING"
    if vdDateKey(dt) > todayKey then return "UPCOMING"
    return "MISSING"
end function

' The YouTube channel page's episode state (TvShowSeasonView's
' undatedIsMissing, which TvYoutubeChannelDetail passes true):
' same state machine, but an UNDATED video that reads UPCOMING
' is MISSING — a YouTube video with no publish date is not
' "not aired yet". A dated future video stays UPCOMING. The
' TV-show path above keeps its own semantics; this wrapper is
' the yt path only.
function vdYtEpisodeState(ep as object, todayKey as integer) as string
    state = vdEpisodeState(ep, todayKey)
    if state = "UPCOMING" and vdParseIsoDate(ep.airDate) = invalid then return "MISSING"
    return state
end function

' prettyEpisodeDay: "2026-11-22" reads "Nov 22, 2026".
function vdPrettyDay(raw as string) as string
    dt = vdParseIsoDate(raw)
    if dt = invalid then return ""
    months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    return months[dt.m - 1] + " " + iplIntStr(dt.d) + ", " + iplIntStr(dt.y)
end function

' wantedWord: what a missing episode's tag says once asked for.
function vdWantedWord(ep as object) as string
    w = ep.wanted
    if w = "" or w = "failed" then return ""
    if w = "requested" then return "Requested"
    if w = "downloading" or w = "searching" then return "Downloading"
    if w = "downloaded" then return "Downloaded"
    return "On wishlist"
end function

' The episode card's state tag (TvSeasonEpisodeCard): "" for
' owned, and for a preview episode (its "missing" is not real).
function vdEpisodeStateTag(ep as object, todayKey as integer) as string
    state = vdEpisodeState(ep, todayKey)
    if state = "OWNED" then return ""
    if state = "UPCOMING"
        d = vdPrettyDay(ep.airDate)
        if d <> "" then return "Airs " + d
        return "Not aired yet"
    end if
    if ep.wanted = "preview" then return ""
    w = vdWantedWord(ep)
    if w <> "" then return w
    return "Missing"
end function

' ------------------------------------------------------------ watched state (the override map)

' isEpWatched: the override wins, else the payload's flag.
function vdIsEpWatched(ep as object, overrides as object) as boolean
    k = ep.idStr
    if overrides.DoesExist(k) then return overrides[k]
    return ep.watched
end function

function vdSeasonWatched(season as object, overrides as object) as boolean
    if season.episodes.Count() = 0 then return false
    for each ep in season.episodes
        if not vdIsEpWatched(ep, overrides) then return false
    end for
    return true
end function

function vdShowWatched(detail as object, overrides as object) as boolean
    any = false
    for each s in detail.seasons
        for each ep in s.episodes
            any = true
            if not vdIsEpWatched(ep, overrides) then return false
        end for
    end for
    return any
end function

' A watched mark, either way, starts the titles over: the
' server finished or dropped their rows, so no old place
' may come back. Every episode named in idSet (idStr ->
' true) takes the mark and loses its saved place, and a
' next-up pick naming one of them goes (its offset and the
' pick were the old place; the hero falls to the first
' owned unwatched). Returns the progress keys
' ("episode:<id>") the screen forgets.
function vdApplyWatchedMark(detail as object, idSet as object, watchedFlag as boolean) as object
    keys = []
    if detail = invalid or idSet = invalid then return keys
    if not detail.DoesExist("seasons") or detail.seasons = invalid then return keys
    dropNext = false
    nu = invalid
    if detail.DoesExist("nextUp") then nu = detail.nextUp
    for each s in detail.seasons
        for each ep in s.episodes
            if idSet.DoesExist(ep.idStr)
                ep.watched = watchedFlag
                ep.positionSeconds = 0.0
                ep.bar = -1.0
                keys.Push("episode:" + ep.idStr)
                if nu <> invalid
                    if nu.episodeId <> 0 and nu.episodeId = ep.id then dropNext = true
                    if nu.seasonNumber = s.seasonNumber and nu.episodeNumber = ep.episodeNumber then dropNext = true
                end if
            end if
        end for
    end for
    if dropNext then detail.nextUp = invalid
    return keys
end function

' The episode ids a mark covers, as an idStr -> true set:
' "episode" the one, "season" every episode of the season
' with that id, "show" every episode.
function vdMarkScopeIds(detail as object, scope as string, idStr as string) as object
    out = {}
    if scope = "episode"
        out[idStr] = true
        return out
    end if
    if detail = invalid or not detail.DoesExist("seasons") or detail.seasons = invalid then return out
    for each s in detail.seasons
        if scope = "show" or (scope = "season" and iplIntStr(s.id) = idStr)
            for each ep in s.episodes
                out[ep.idStr] = true
            end for
        end if
    end for
    return out
end function

' ------------------------------------------------------------ up next (TvCinemaShowDetail.firstPlayable)

' The nextUp match: an OWNED episode the server's pick names,
' by id, else by season + episode numbers.
function vdNextUpMatch(detail as object, season as object, ep as object) as boolean
    nu = detail.nextUp
    if nu = invalid then return false
    if not ep.owned then return false
    if nu.episodeId <> 0 and ep.id = nu.episodeId then return true
    return season.seasonNumber = nu.seasonNumber and ep.episodeNumber = nu.episodeNumber
end function

' firstPlayable: the server's pick matched to an owned episode,
' else the first owned unwatched, else the first owned — seasons
' in ordered order, episodes in PAYLOAD order (the composable
' reads the lists as they lie; the wrapper's number-sorted
' variant feeds the phone). Returns {seasonNumber, episode} or
' invalid.
function vdFirstPlayable(detail as object) as object
    ordered = vdOrderedSeasons(detail.seasons)
    for each s in ordered
        for each ep in s.episodes
            if vdNextUpMatch(detail, s, ep)
                return { seasonNumber: s.seasonNumber, episode: ep }
            end if
        end for
    end for
    for each s in ordered
        for each ep in s.episodes
            if ep.owned and not ep.watched
                return { seasonNumber: s.seasonNumber, episode: ep }
            end if
        end for
    end for
    for each s in ordered
        for each ep in s.episodes
            if ep.owned
                return { seasonNumber: s.seasonNumber, episode: ep }
            end if
        end for
    end for
    return invalid
end function

' nextUpOffsetMs: the server's offset rides only when it says
' resume and names this episode.
function vdNextUpOffsetMs(detail as object, seasonNumber as integer, ep as object) as longinteger
    nu = detail.nextUp
    if nu = invalid then return 0&
    if not nu.resume then return 0&
    if nu.episodeId <> 0 and ep.id = nu.episodeId then return nu.viewOffsetMs
    if nu.seasonNumber = seasonNumber and nu.episodeNumber = ep.episodeNumber then return nu.viewOffsetMs
    return 0&
end function

' The hero's fallback: the offset only when nextUp.resume names
' the hero's episode by season + episode numbers (the TV
' composable's check — the id is not consulted here).
function vdHeroFallbackMs(detail as object, seasonNumber as integer, ep as object) as longinteger
    nu = detail.nextUp
    if nu = invalid then return 0&
    if not nu.resume then return 0&
    if nu.seasonNumber = seasonNumber and nu.episodeNumber = ep.episodeNumber then return nu.viewOffsetMs
    return 0&
end function

' The ShowDetail wrapper's number -> ID conversion
' (MoviesAndTvScreens.kt): the TV click hands the wrapper an
' episode NUMBER (plus the initial season), and the wrapper
' resolves it to the episode's ID through that season before
' the detail composable ever matches on it. Returns the ID,
' or 0 when the season or the number names nothing.
function vdHighlightEpisodeIdFromNumber(detail as object, initialSeason as integer, episodeNumber as integer) as integer
    if detail = invalid or episodeNumber = 0 then return 0
    for each s in detail.seasons
        if s.seasonNumber = initialSeason
            for each ep in s.episodes
                if ep.episodeNumber = episodeNumber then return ep.id
            end for
            return 0
        end if
    end for
    return 0
end function

' The season view's first focus (TvCinemaShowDetail's
' focusedEpisodeId seed): the highlighted episode when it's in
' this season, else the up-next episode when it lives here,
' else the first unwatched by number, else the first by number.
' Returns an episode id, 0 for none.
function vdSeasonFocusEpisodeId(detail as object, season as object, highlightEpId as integer) as integer
    if highlightEpId <> 0
        for each ep in season.episodes
            if ep.id = highlightEpId then return ep.id
        end for
    end if
    fp = vdFirstPlayable(detail)
    if fp <> invalid and fp.seasonNumber = season.seasonNumber then return fp.episode.id
    sorted = vdSortedEpisodes(season)
    for each ep in sorted
        if not ep.watched then return ep.id
    end for
    if sorted.Count() > 0 then return sorted[0].id
    return 0
end function

' ------------------------------------------------------------ credits + cast (TvCinemaDetailScreens)

' Crew filters, as the TV composables write them: directors
' equal "Director" (case-insensitive); writers equal Writer /
' Screenplay / Story, distinct by name, take 3; creators contain
' Creator or Executive Producer or equal Director, distinct by
' name, take 3.
function vdCrewByJob(crew as object, jobs as object, containsMode as boolean) as object
    out = []
    seen = {}
    for each c in crew
        hit = false
        for each j in jobs
            if containsMode
                if instr(1, lcase(c.job), lcase(j)) > 0 then hit = true
            else
                if lcase(c.job) = lcase(j) then hit = true
            end if
        end for
        if hit and not seen.DoesExist(c.name)
            seen[c.name] = true
            out.Push(c)
        end if
    end for
    return out
end function

function vdDirectors(crew as object) as object
    return vdCrewByJob(crew, ["Director"], false)
end function

function vdWriters(crew as object) as object
    return hmTake(vdCrewByJob(crew, ["Writer", "Screenplay", "Story"], false), 3)
end function

function vdCreators(crew as object) as object
    out = []
    seen = {}
    for each c in crew
        lj = lcase(c.job)
        hit = instr(1, lj, "creator") > 0 or instr(1, lj, "executive producer") > 0 or lj = "director"
        if hit and not seen.DoesExist(c.name)
            seen[c.name] = true
            out.Push(c)
        end if
    end for
    return hmTake(out, 3)
end function

function vdNamesJoined(members as object) as string
    names = []
    for each c in members
        names.Push(c.name)
    end for
    return hmJoinParts(names, ", ")
end function

' The movie's credits line: "Directed by X" · "Written by Y".
function vdMovieCreditLine(detail as object) as string
    parts = []
    d = vdDirectors(detail.crew)
    if d.Count() > 0 then parts.Push("Directed by " + vdNamesJoined(d))
    w = vdWriters(detail.crew)
    if w.Count() > 0 then parts.Push("Written by " + vdNamesJoined(w))
    return hmJoinParts(parts, "   ·   ")
end function

function vdShowCreditLine(detail as object) as string
    c = vdCreators(detail.crew)
    if c.Count() = 0 then return ""
    return "Created & produced by " + vdNamesJoined(c)
end function

' Cast & Crew for a movie: cast (first 18), then directors and
' writers as cards with their job as the character line —
' deduped by name, and skipped when the name is already cast.
function vdMovieCastAndCrew(detail as object) as object
    out = hmTake(detail.cast, 18)
    castNames = {}
    for each c in out
        castNames[c.name] = true
    end for
    crewCards = []
    seen = {}
    merged = []
    for each c in vdDirectors(detail.crew)
        merged.Push(c)
    end for
    for each c in vdWriters(detail.crew)
        merged.Push(c)
    end for
    for each c in merged
        if not seen.DoesExist(c.name)
            seen[c.name] = true
            if not castNames.DoesExist(c.name)
                crewCards.Push({ name: c.name, character: c.job, photo: c.photo, tmdbId: c.tmdbId })
            end if
        end if
    end for
    for each c in crewCards
        out.Push(c)
    end for
    return out
end function

' ------------------------------------------------------------ hero meta lines

' The movie hero's meta: year · runtime (minutes) · genres(3).
function vdMovieMetaLine(detail as object) as string
    parts = []
    if detail.year > 0 then parts.Push(iplIntStr(detail.year))
    rt = vdFmtDetailRuntime(detail.runtimeMinutes)
    if rt <> "" then parts.Push(rt)
    if detail.genres.Count() > 0 then parts.Push(hmJoinParts(hmTake(detail.genres, 3), ", "))
    return hmJoinParts(parts, "  ·  ")
end function

' The show hero's meta: year · "N Season(s)" · network ·
' genres(3). The season count is seasons numbered > 0, at
' least 1, over the ORDERED list.
function vdShowMetaLine(detail as object) as string
    ordered = vdOrderedSeasons(detail.seasons)
    numbered = 0
    for each s in ordered
        if s.seasonNumber > 0 then numbered = numbered + 1
    end for
    if numbered < 1 then numbered = 1
    parts = []
    if detail.year > 0 then parts.Push(iplIntStr(detail.year))
    if numbered = 1 then parts.Push("1 Season") else parts.Push(iplIntStr(numbered) + " Seasons")
    if hmTrim(detail.network) <> "" then parts.Push(detail.network)
    if detail.genres.Count() > 0 then parts.Push(hmJoinParts(hmTake(detail.genres, 3), ", "))
    return hmJoinParts(parts, "  ·  ")
end function

' The season hero's meta for the focused episode:
' "S{s} · E{e}", the pretty day, "{m}m" — joined with three
' spaces, as TvSeasonHero writes it.
function vdEpisodeMetaLine(season as object, ep as object) as string
    parts = []
    parts.Push("S" + iplIntStr(season.seasonNumber) + " · E" + iplIntStr(ep.episodeNumber))
    d = vdPrettyDay(ep.airDate)
    if d <> "" then parts.Push(d)
    if ep.runtimeMinutes > 0 then parts.Push(iplIntStr(ep.runtimeMinutes) + "m")
    return hmJoinParts(parts, "   ")
end function

' ------------------------------------------------------------ API bodies (PlayerApiClient)

' markWatched's body: {item_type, item_id, watched}, with
' item_ids only when a non-empty list rides along.
function vdMarkWatchedBody(itemType as string, itemId as string, watchedFlag as boolean, itemIds as object) as string
    w = "false"
    if watchedFlag then w = "true"
    body = "{""item_type"":" + vxEscapeJsonString(itemType) + ",""item_id"":" + vxEscapeJsonString(itemId) + ",""watched"":" + w
    if itemIds <> invalid and rkType(itemIds) = "roArray" and itemIds.Count() > 0
        ids = []
        for each i in itemIds
            ids.Push(vxEscapeJsonString(i))
        end for
        body = body + ",""item_ids"":[" + hmJoinParts(ids, ",") + "]"
    end if
    return body + "}"
end function

' removeFromWatchlist's path: the ids ride the query string.
function vdWatchlistDeletePath(itemType as string, itemId as string) as string
    return "/api/player/watchlist?item_type=" + hmUrlEncode(itemType) + "&item_id=" + hmUrlEncode(itemId)
end function

' The play payload the detail pages hand the shell (Home's
' playRequest shape plus Android's startIntent — ActivePlayable
' in MoviesAndTvScreens). resumeMs rides as given; the intent
' says what it means.
function vdPlayPayload(itemType as string, itemId as string, title as string, subtitle as string, artwork as string, streamUrl as string, resumeMs as longinteger, durationMs as longinteger, parentId as string, startIntent as string) as object
    p = hmPlayAction(itemType, itemId, title, subtitle, artwork, streamUrl, resumeMs, durationMs, parentId)
    p.startIntent = startIntent
    return p
end function

' ------------------------------------------------------------ a stable merge sort

' vdMergeSortRange: sorts items[lo..hi] in place by
' vdCmp(a, b, mode, ctx); equal keys keep their input order
' (Kotlin's sortedWith is stable, and several Android orders
' depend on it — genre counts, network sizes, shelf scores).
sub vdMergeSortRange(items as object, lo as integer, hi as integer, mode as string, ctx as object)
    if hi - lo < 1 then return
    mid = (lo + hi) \ 2
    vdMergeSortRange(items, lo, mid, mode, ctx)
    vdMergeSortRange(items, mid + 1, hi, mode, ctx)
    leftHalf = []
    for i = lo to mid
        leftHalf.Push(items[i])
    end for
    rightHalf = []
    for i = mid + 1 to hi
        rightHalf.Push(items[i])
    end for
    li = 0
    ri = 0
    k = lo
    while li < leftHalf.Count() and ri < rightHalf.Count()
        if vdCmp(leftHalf[li], rightHalf[ri], mode, ctx) <= 0
            items[k] = leftHalf[li]
            li = li + 1
        else
            items[k] = rightHalf[ri]
            ri = ri + 1
        end if
        k = k + 1
    end while
    while li < leftHalf.Count()
        items[k] = leftHalf[li]
        li = li + 1
        k = k + 1
    end while
    while ri < rightHalf.Count()
        items[k] = rightHalf[ri]
        ri = ri + 1
        k = k + 1
    end while
end sub

function vdStableSort(items as object, mode as string, ctx as object) as object
    out = []
    for each it in items
        out.Push(it)
    end for
    if out.Count() > 1 then vdMergeSortRange(out, 0, out.Count() - 1, mode, ctx)
    return out
end function

' vdCmp modes:
'   "intkey"     — wrappers {k (int), idx}: k asc, idx breaks ties
'   "score"      — wrappers {score (float), idx}: score desc
'   "added"      — wrappers {addedAt, idx}: addedAt desc (string)
'   "newrelease" — wrappers {year, score, addedAt, idx}: year
'                  desc, score desc, addedAt desc
'   "count"      — wrappers {k = -count, idx}: count desc
'   "filter"     — sortables (see vdSortableCmp), ctx = the filter
'   "strkey"     — wrappers {s (string), idx}: s asc (the
'                  franchise rail's year order)
'   "maker"      — wrappers {score, year, idx}: rating desc,
'                  then year desc (the discovery maker rail)
function vdCmp(a as object, b as object, mode as string, ctx as object) as integer
    c = 0
    if mode = "intkey" or mode = "count"
        if a.k < b.k then c = -1 else if a.k > b.k then c = 1
    else if mode = "strkey"
        if a.s < b.s then c = -1 else if a.s > b.s then c = 1
    else if mode = "maker"
        if a.score <> b.score
            if a.score > b.score then c = -1 else c = 1
        else if a.year <> b.year
            if a.year > b.year then c = -1 else c = 1
        end if
    else if mode = "score"
        if a.score > b.score then c = -1 else if a.score < b.score then c = 1
    else if mode = "added"
        if a.addedAt > b.addedAt then c = -1 else if a.addedAt < b.addedAt then c = 1
    else if mode = "newrelease"
        if a.year <> b.year
            if a.year > b.year then c = -1 else c = 1
        else if a.score <> b.score
            if a.score > b.score then c = -1 else c = 1
        else
            if a.addedAt > b.addedAt then c = -1 else if a.addedAt < b.addedAt then c = 1
        end if
    else if mode = "filter"
        c = vdSortableCmp(a, b, ctx)
    end if
    if c <> 0 then return c
    ai = 0
    bi = 0
    if a.DoesExist("idx") then ai = a.idx
    if b.DoesExist("idx") then bi = b.idx
    if ai < bi then return -1
    if ai > bi then return 1
    return 0
end function

' vdStableSortBy: the {k, idx, s} wrappers of the season /
' episode sorts.
function vdStableSortBy(items as object, mode as string) as object
    return vdStableSort(items, mode, {})
end function

' ------------------------------------------------------------ scores (TvCinemaMoviesHub / TvCinemaTvHub)

' The curated-shelf clamp: a 1-vote 10.0 shouldn't beat real
' films. raw = rating (absent rides -1, Android's null -> 0.0):
' >= 9.6 -> 6.8, > 0 -> raw, else 5.0.
function vdClampRating(r as float) as float
    raw = r
    if raw < 0 then raw = 0.0
    if raw >= 9.6 then return 6.8
    if raw > 0.0 then return raw
    return 5.0
end function

function vdMovieScore(mv as object) as float
    s = vdClampRating(mv.rating)
    if mv.hasBackdrop then s = s + 0.55
    if mv.hasPoster then s = s + 0.35
    if hmTrim(mv.contentRating) <> "" then s = s + 0.30
    if hmTrim(mv.studio) <> "" then s = s + 0.25
    if hmTrim(mv.collection) <> "" then s = s + 0.15
    return s
end function

function vdShowScore(s as object) as float
    sc = vdClampRating(s.rating)
    if s.hasBackdrop then sc = sc + 0.55
    if s.hasPoster then sc = sc + 0.35
    if hmTrim(s.contentRating) <> "" then sc = sc + 0.25
    if hmTrim(s.network) <> "" then sc = sc + 0.25
    if s.episodeCount >= 6 then sc = sc + 0.15
    return sc
end function

function vdInRange(r as float, lo as float, hi as float) as boolean
    return r >= lo and r <= hi
end function

function vdGenreAny(genres as object, names as object) as boolean
    for each g in genres
        for each n in names
            if lcase(g) = lcase(n) then return true
        end for
    end for
    return false
end function

function vdGenreContains(genres as object, needle as string) as boolean
    for each g in genres
        if instr(1, lcase(g), lcase(needle)) > 0 then return true
    end for
    return false
end function

' ------------------------------------------------------------ browse cards (TvBrowseCard)

' The movie card (TvCinemaMoviesHub.toCard): chips = year,
' runtime from SECONDS, up to 2 genres; subtitle = studio.
function vdMovieCard(base as string, prefix as string, mv as object, rank as integer, badge as string) as object
    card = hmSpotCard()
    card.key = prefix + "-" + mv.idStr
    card.title = mv.title
    card.subtitle = mv.studio
    chips = []
    if mv.year > 0 then chips.Push(iplIntStr(mv.year))
    rt = hmFormatRuntime(mv.runtimeSeconds)
    if rt <> "" then chips.Push(rt)
    if mv.genres.Count() > 0 then chips.Push(hmJoinParts(hmTake(mv.genres, 2), ", "))
    card.chips = chips
    card.ratingText = hmRatingText(mv.rating)
    card.contentRating = mv.contentRating
    card.posterUrl = hmMoviePosterW(base, mv.id, 500)
    if mv.hasBackdrop then card.backdropUrl = hmMovieBackdropW(base, mv.id, 1280) else card.backdropUrl = hmMoviePosterW(base, mv.id, 780)
    card.badge = badge
    if rank > 0 then card.rank = rank else card.rank = 0
    card.detailKind = "movie"
    card.detailId = mv.id
    card.tmdbId = mv.tmdbId
    card.action = hmNavAction("MovieDetail", mv.idStr)
    return card
end function

' The show card (TvCinemaTvHub.toCard): chips = year, "N eps",
' up to 2 genres; subtitle = network.
function vdShowCard(base as string, prefix as string, s as object, rank as integer, badge as string) as object
    card = hmSpotCard()
    card.key = prefix + "-" + s.idStr
    card.title = s.title
    card.subtitle = s.network
    chips = []
    if s.year > 0 then chips.Push(iplIntStr(s.year))
    if s.episodeCount > 0 then chips.Push(iplIntStr(s.episodeCount) + " eps")
    if s.genres.Count() > 0 then chips.Push(hmJoinParts(hmTake(s.genres, 2), ", "))
    card.chips = chips
    card.ratingText = hmRatingText(s.rating)
    card.contentRating = s.contentRating
    card.posterUrl = hmShowPosterW(base, s.id, 500)
    if s.hasBackdrop then card.backdropUrl = hmShowBackdropW(base, s.id, 1280) else card.backdropUrl = hmShowPosterW(base, s.id, 780)
    card.badge = badge
    if rank > 0 then card.rank = rank else card.rank = 0
    card.detailKind = "show"
    card.detailId = s.id
    card.tmdbId = s.tmdbId
    card.action = hmNavAction("ShowDetail", s.idStr)
    return card
end function

' A studio collection's discover card: members that exist in
' the page's catalog, or invalid when none do.
function vdCollectionCard(base as string, c as object, byId as object, kind as string) as object
    mem = []
    for each mid_ in c.members
        if byId.DoesExist(iplIntStr(mid_)) then mem.Push(mid_)
    end for
    if mem.Count() = 0 then return invalid
    safePoster = ""
    if left(c.poster, len("/api/video/collections/")) <> "/api/video/collections/" then safePoster = c.poster
    art = ""
    if safePoster <> "" then art = hmResolveArtwork(base, safePoster)
    if art = "" and c.memberPosters.Count() > 0 then art = hmResolveArtwork(base, c.memberPosters[0])
    if art = ""
        if kind = "movie" then art = hmMoviePosterW(base, mem[0], 500) else art = hmShowPosterW(base, mem[0], 500)
    end if
    backdrop = ""
    if kind = "movie" then backdrop = hmMovieBackdropW(base, mem[0], 1280) else backdrop = hmShowBackdropW(base, mem[0], 1280)
    word = "films"
    one = "film"
    if kind = "show"
        word = "shows"
        one = "show"
    end if
    nWord = word
    if mem.Count() = 1 then nWord = one
    card = hmSpotCard()
    if kind = "movie" then card.key = "col-" + c.idStr else card.key = "tvcol-" + c.idStr
    card.title = c.name
    card.subtitle = iplIntStr(mem.Count()) + " " + nWord + " · SoulSync Collection"
    card.chips = ["Collection", iplIntStr(mem.Count()) + " " + word]
    card.overview = c.summary
    card.posterUrl = art
    card.backdropUrl = backdrop
    if c.pinned then card.badge = "★"
    act = hmNavAction("CollectionDetail", c.idStr)
    act.mediaType = kind
    card.action = act
    return card
end function

' The New Episodes card (TvCinemaTvHub): one per show from the
' recent-episode groups. g is hmGroupRecentEpisodes' group AA;
' show is the catalog show or invalid.
function vdNewEpisodeCard(base as string, g as object, show as object) as object
    ep = g.newest
    more = g.count
    start = g.earliest
    card = hmSpotCard()
    card.key = "newep-" + ep.idStr
    if ep.showTitle <> "" then card.title = ep.showTitle else if show <> invalid then card.title = show.title else card.title = "Episode"
    if more > 1
        card.badge = iplIntStr(more) + " new"
        card.subtitle = iplIntStr(more) + " new episodes · latest S" + iplIntStr(ep.seasonNumber) + " • E" + iplIntStr(ep.episodeNumber)
    else
        card.badge = "S" + iplIntStr(ep.seasonNumber) + "·E" + iplIntStr(ep.episodeNumber)
        subParts = ["S" + iplIntStr(ep.seasonNumber) + " • E" + iplIntStr(ep.episodeNumber)]
        if ep.title <> "" then subParts.Push(ep.title)
        card.subtitle = hmJoinParts(subParts, " · ")
    end if
    chips = []
    rt = hmFormatRuntime(ep.runtimeSeconds)
    if rt <> "" then chips.Push(rt)
    if show <> invalid and show.network <> "" then chips.Push(show.network)
    card.chips = chips
    if show <> invalid
        card.ratingText = hmRatingText(show.rating)
        card.contentRating = show.contentRating
        card.detailKind = "show"
        card.detailId = show.id
        card.tmdbId = show.tmdbId
    end if
    if ep.hasSeasonPoster and ep.seasonId <> 0
        card.posterUrl = hmSeasonPosterW(base, ep.seasonId, 500)
    else
        card.posterUrl = hmShowPosterW(base, ep.showId, 500)
    end if
    if ep.hasStill then card.backdropUrl = hmEpisodeStillW(base, ep.id, 1280) else card.backdropUrl = hmShowBackdropW(base, ep.showId, 1280)
    act = hmNavAction("ShowDetail", iplIntStr(ep.showId))
    act.season = start.seasonNumber
    act.episode = start.episodeNumber
    card.action = act
    return card
end function

' ------------------------------------------------------------ the wrappers' page set (VideoBrowseScreens.kt)

' MoviesScreen / TvScreen: a library's page holds only its
' titles; the main page holds every title whose library has no
' page of its own (libraryId 0 = no library, or not an own-page
' library). Returns the page's items of the kind.
function vdPageItems(catalog as object, kind as string, libraryId as integer) as object
    src = catalog.movies
    if kind = "show" then src = catalog.shows
    out = []
    if libraryId > 0
        for each it in src
            if it.libraryId = libraryId then out.Push(it)
        end for
        return out
    end if
    ownPage = {}
    for each lib in catalog.libraries
        if lib.ownPage then ownPage[lib.idStr] = true
    end for
    for each it in src
        if it.libraryId = 0 or not ownPage.DoesExist(iplIntStr(it.libraryId)) then out.Push(it)
    end for
    return out
end function

' The TV page's recent episodes: only episodes of shows on the
' page (TvScreen's filter).
function vdPageRecentEpisodes(catalog as object, pageShows as object) as object
    mine = {}
    for each s in pageShows
        mine[s.idStr] = true
    end for
    out = []
    for each ep in catalog.recentEpisodes
        if mine.DoesExist(iplIntStr(ep.showId)) then out.Push(ep)
    end for
    return out
end function

' The hub's studio collections: movies keep media_type "movie",
' shows keep everything else (the two wrappers' filters).
function vdHubCollections(collections as object, kind as string) as object
    out = []
    for each c in collections
        if kind = "movie"
            if c.mediaType = "movie" then out.Push(c)
        else
            if c.mediaType <> "movie" then out.Push(c)
        end if
    end for
    return out
end function

' Genre counts, most common first; ties keep first-seen order
' (groupingBy + a stable sort, as in the hubs).
function vdGenreCounts(items as object) as object
    order = []
    counts = {}
    for each it in items
        for each g in it.genres
            if not counts.DoesExist(g)
                counts[g] = 0
                order.Push(g)
            end if
            counts[g] = counts[g] + 1
        end for
    end for
    wrapped = []
    for i = 0 to order.Count() - 1
        wrapped.Push({ k: -counts[order[i]], idx: i, name: order[i], count: counts[order[i]] })
    end for
    sorted = vdStableSortBy(wrapped, "count")
    out = []
    for each w in sorted
        out.Push({ name: w.name, count: w.count })
    end for
    return out
end function

' Networks over ALL the page's shows: >= 2 shows, size desc.
function vdNetworks(shows as object) as object
    order = []
    byNet = {}
    for each s in shows
        n = s.network
        if hmTrim(n) <> ""
            if not byNet.DoesExist(n)
                byNet[n] = []
                order.Push(n)
            end if
            byNet[n].Push(s)
        end if
    end for
    wrapped = []
    for i = 0 to order.Count() - 1
        lst = byNet[order[i]]
        if lst.Count() >= 2 then wrapped.Push({ k: -lst.Count(), idx: i, name: order[i], shows: lst })
    end for
    sorted = vdStableSortBy(wrapped, "count")
    out = []
    for each w in sorted
        out.Push({ name: w.name, shows: w.shows })
    end for
    return out
end function

' Named movie groups: collection-name groups over the FOLDED
' rows with >= 2 members, size desc.
function vdNamedGroups(rowMovies as object) as object
    order = []
    byName = {}
    for each mv in rowMovies
        n = mv.collection
        if hmTrim(n) <> ""
            if not byName.DoesExist(n)
                byName[n] = []
                order.Push(n)
            end if
            byName[n].Push(mv)
        end if
    end for
    wrapped = []
    for i = 0 to order.Count() - 1
        lst = byName[order[i]]
        if lst.Count() >= 2 then wrapped.Push({ k: -lst.Count(), idx: i, name: order[i], items: lst })
    end for
    sorted = vdStableSortBy(wrapped, "count")
    out = []
    for each w in sorted
        out.Push({ name: w.name, items: w.items })
    end for
    return out
end function

' The COLLECTIONS mode's studio-row posters: the collection's
' own poster (when it isn't a server collection-art path), then
' member posters at the default width, deduped, at most 4.
function vdCollectionRowPosters(base as string, c as object, kind as string) as object
    out = []
    seen = {}
    if left(c.poster, len("/api/video/collections/")) <> "/api/video/collections/" and hmTrim(c.poster) <> ""
        u = hmResolveArtwork(base, c.poster)
        if u <> ""
            out.Push(u)
            seen[u] = true
        end if
    end if
    for each mid_ in c.members
        u = ""
        if kind = "movie" then u = hmMoviePoster(base, mid_) else u = hmShowPoster(base, mid_)
        if u <> "" and not seen.DoesExist(u)
            seen[u] = true
            out.Push(u)
        end if
        if out.Count() >= 4 then exit for
    end for
    return hmTake(out, 4)
end function

' ------------------------------------------------------------ discover shelves (the hubs)

function vdShelfAA(id as string, title as string, subtitle as string, cards as object) as object
    return { id: id, title: title, subtitle: subtitle, cards: cards }
end function

' ------------------------------------------------------------ page layout (PageShelves / PageRows)
' The page-layout contract (core/player/page_layout.py, the
' same mechanism as Home's layout): a profile can arrange a
' browse page's rows per device or shared. The TV hubs fetch
' theirs with page keys "movies" / "tv" (TvCinemaVideoBrowse
' calls rememberPageRows(api, "movies" | "tv") — including
' for per-library pages, whose hubs share the page's layout).

' PageShelves.TV_HUB_ROWS: which page row each of the TV
' hubs' own shelves is. Shelves absent here (the binges, the
' per-network shelves) are no row of the page.
function vdHubRowMap(page as string) as object
    if page = "movies"
        return {
            "new-releases": "new-releases", "recent": "recent", "top-10": "top-10",
            "collections": "collections", "acclaimed": "acclaimed", "edge": "thrills",
            "feelgood": "feel-good", "quick": "quick-watches", "epics": "epics",
            "gems": "top-rated", "classics": "classics"
        }
    end if
    if page = "tv"
        return {
            "new-eps": "new-episodes", "recent": "recent", "top-10": "top-10",
            "collections": "collections", "acclaimed-tv": "acclaimed",
            "comfort-tv": "comfort", "prestige-tv": "drama-scifi"
        }
    end if
    return {}
end function

' PageShelves.DEFAULT_ROWS for the two video pages: the rows
' a page shows before anyone has arranged it (PageRowsState
' starts from these; they only drive arrangedHub in the
' arranged-with-no-rows edge — until a page is arranged, the
' hub's own order stands regardless).
function vdPageDefaultRows(page as string) as object
    ids = []
    if page = "movies"
        ids = ["continue", "recommended", "recent", "recommended-add", "more-like", "top-rated", "genres", "popular", "in-theaters", "coming-soon", "top-all-time", "rediscover"]
    else if page = "tv"
        ids = ["continue", "new-episodes", "recommended", "recent", "recommended-add", "more-like", "top-rated", "genres", "popular", "airing-today", "on-the-air", "top-all-time", "rediscover"]
    end if
    out = []
    for each id in ids
        style = "standard"
        if id = "continue" or id = "new-episodes" then style = "wide"
        out.Push({ id: id, style: style, on: true })
    end for
    return out
end function

' PageShelves.arrangedHub: the order a TV hub's own shelves
' take under the page layout. Until someone has arranged the
' page (arranged false) the hub's own order stands. Once
' arranged, the page's rows decide: a shelf whose row is off
' (or absent from the on rows) is gone, the rest follow the
' rows' order, and shelves that are no row of the page keep
' their order after them.
function vdArrangedHubShelves(shelves as object, page as string, layoutRows as object, arranged as boolean) as object
    if not arranged then return shelves
    rowOf = vdHubRowMap(page)
    if rowOf.Count() = 0 then return shelves
    byRow = {}
    unmapped = []
    for each shelf in shelves
        rid = ""
        if rowOf.DoesExist(shelf.id) then rid = rowOf[shelf.id]
        if rid = ""
            unmapped.Push(shelf)
        else
            if not byRow.DoesExist(rid) then byRow[rid] = []
            byRow[rid].Push(shelf)
        end if
    end for
    out = []
    for each row in layoutRows
        if row.on and byRow.DoesExist(row.id)
            for each shelf in byRow[row.id]
                out.Push(shelf)
            end for
        end if
    end for
    for each shelf in unmapped
        out.Push(shelf)
    end for
    return out
end function

' pickUnique: candidates not yet seen, taken to the limit, and
' marked seen — one title in at most one shelf.
function vdPickUnique(candidates as object, limit as integer, seen as object) as object
    picked = []
    for each c in candidates
        if picked.Count() >= limit then exit for
        if not seen.DoesExist(c.idStr)
            seen[c.idStr] = true
            picked.Push(c)
        end if
    end for
    return picked
end function

function vdWrapIdx(items as object, mode as string) as object
    out = []
    for i = 0 to items.Count() - 1
        it = items[i]
        w = { idx: i, v: it, addedAt: it.addedAt }
        if mode = "score" or mode = "newrelease"
            w.score = 0.0
        end if
        out.Push(w)
    end for
    return out
end function

function vdSortByScore(items as object, kind as string) as object
    wrapped = vdWrapIdx(items, "score")
    for each w in wrapped
        if kind = "movie" then w.score = vdMovieScore(w.v) else w.score = vdShowScore(w.v)
    end for
    sorted = vdStableSort(wrapped, "score", {})
    out = []
    for each w in sorted
        out.Push(w.v)
    end for
    return out
end function

function vdSortByAdded(items as object) as object
    wrapped = vdWrapIdx(items, "added")
    sorted = vdStableSort(wrapped, "added", {})
    out = []
    for each w in sorted
        out.Push(w.v)
    end for
    return out
end function

function vdMovieCards(base as string, prefix as string, items as object, withRank as boolean) as object
    out = []
    for i = 0 to items.Count() - 1
        rank = 0
        if withRank then rank = i + 1
        out.Push(vdMovieCard(base, prefix, items[i], rank, ""))
    end for
    return out
end function

function vdShowCards(base as string, prefix as string, items as object, withRank as boolean) as object
    out = []
    for i = 0 to items.Count() - 1
        rank = 0
        if withRank then rank = i + 1
        out.Push(vdShowCard(base, prefix, items[i], rank, ""))
    end for
    return out
end function

' The movie hub's shelves, in order. Android builds them in two
' phases for speed (New Releases + Recently Added first); the
' resulting list is the same, and the port builds it in one
' pass. rowMovies is the TitleCopies fold; pageMovies is the
' full page set (the collections' member lookup spans copies).
function vdMovieShelves(base as string, rowMovies as object, pageMovies as object, collections as object, currentYear as integer) as object
    byId = {}
    for each mv in pageMovies
        byId[mv.idStr] = mv
    end for
    seen = {}
    shelves = []

    ' 1. New Releases (phase 1: seeds the seen set when it lands)
    fresh = []
    for each mv in rowMovies
        if mv.year >= currentYear - 1 and mv.hasPoster then fresh.Push(mv)
    end for
    wrapped = vdWrapIdx(fresh, "newrelease")
    for each w in wrapped
        w.year = w.v.year
        w.score = vdMovieScore(w.v)
    end for
    wrapped = vdStableSort(wrapped, "newrelease", {})
    newRel = []
    for each w in wrapped
        newRel.Push(w.v)
    end for
    newRel = hmTake(newRel, 20)
    if newRel.Count() >= 3
        for each mv in newRel
            seen[mv.idStr] = true
        end for
        shelves.Push(vdShelfAA("new-releases", "New Releases", iplIntStr(currentYear - 1) + "–" + iplIntStr(currentYear), vdMovieCards(base, "new", newRel, false)))
    end if

    ' 2. Recently Added (phase 1)
    rest = []
    for each mv in rowMovies
        if not seen.DoesExist(mv.idStr) then rest.Push(mv)
    end for
    recent = hmTake(vdSortByAdded(rest), 20)
    if recent.Count() > 0
        for each mv in recent
            seen[mv.idStr] = true
        end for
        shelves.Push(vdShelfAA("recent", "Recently Added", "", vdMovieCards(base, "rec", recent, false)))
    end if

    ' 3. Top 10 Highest Rated
    cand = []
    for each mv in rowMovies
        if vdInRange(mv.rating, 7.2, 9.5) and mv.hasBackdrop and mv.hasPoster then cand.Push(mv)
    end for
    top10 = vdPickUnique(vdSortByScore(cand, "movie"), 10, seen)
    if top10.Count() >= 3
        shelves.Push(vdShelfAA("top-10", "Top 10 Highest Rated", "", vdMovieCards(base, "top10", top10, true)))
    end if

    ' 4. Curated Collections
    colCards = []
    for each c in collections
        card = vdCollectionCard(base, c, byId, "movie")
        if card <> invalid then colCards.Push(card)
    end for
    if colCards.Count() > 0
        shelves.Push(vdShelfAA("collections", "Curated Collections", iplIntStr(colCards.Count()) + " collections", colCards))
    end if

    ' 5. Critically Acclaimed
    cand = []
    for each mv in rowMovies
        if vdInRange(mv.rating, 7.6, 9.5) and mv.hasPoster then cand.Push(mv)
    end for
    picked = vdPickUnique(vdSortByScore(cand, "movie"), 18, seen)
    if picked.Count() >= 4
        shelves.Push(vdShelfAA("acclaimed", "Critically Acclaimed", "★ 7.6+", vdMovieCards(base, "acc", picked, false)))
    end if

    ' 6. Edge of Your Seat
    cand = []
    for each mv in rowMovies
        if vdGenreAny(mv.genres, ["Thriller", "Action", "Sci-Fi", "Science Fiction"]) and vdInRange(mv.rating, 6.8, 9.5) and mv.hasPoster then cand.Push(mv)
    end for
    picked = vdPickUnique(vdSortByScore(cand, "movie"), 18, seen)
    if picked.Count() >= 4
        shelves.Push(vdShelfAA("edge", "Edge of Your Seat", "Action, Thriller & Sci-Fi", vdMovieCards(base, "edge", picked, false)))
    end if

    ' 7. Feel-Good & Date Night
    cand = []
    for each mv in rowMovies
        if vdGenreAny(mv.genres, ["Comedy", "Romance", "Family", "Animation"]) and vdInRange(mv.rating, 6.8, 9.5) and mv.hasPoster then cand.Push(mv)
    end for
    picked = vdPickUnique(vdSortByScore(cand, "movie"), 18, seen)
    if picked.Count() >= 4
        shelves.Push(vdShelfAA("feelgood", "Feel-Good & Date Night", "Comedy, Romance & Family", vdMovieCards(base, "fg", picked, false)))
    end if

    ' 8. Quick Watches
    cand = []
    for each mv in rowMovies
        if mv.runtimeSeconds >= 3600 and mv.runtimeSeconds <= 6000 and vdInRange(mv.rating, 6.6, 9.5) and mv.hasPoster then cand.Push(mv)
    end for
    picked = vdPickUnique(vdSortByScore(cand, "movie"), 18, seen)
    if picked.Count() >= 4
        shelves.Push(vdShelfAA("quick", "Quick Watches", "Under 100 minutes", vdMovieCards(base, "quick", picked, false)))
    end if

    ' 9. Epic Cinema
    cand = []
    for each mv in rowMovies
        if mv.runtimeSeconds >= 8100 and vdInRange(mv.rating, 6.8, 9.5) and mv.hasPoster then cand.Push(mv)
    end for
    picked = vdPickUnique(vdSortByScore(cand, "movie"), 18, seen)
    if picked.Count() >= 4
        shelves.Push(vdShelfAA("epics", "Epic Cinema", "2h 15m+", vdMovieCards(base, "epic", picked, false)))
    end if

    ' 10. Hidden Gems (a yearless title reads 9999 on Android and
    ' falls out of the window; the port's 0 does the same)
    cand = []
    for each mv in rowMovies
        if vdInRange(mv.rating, 7.3, 9.5) and mv.year >= 2005 and mv.year <= currentYear - 3 and mv.hasPoster then cand.Push(mv)
    end for
    picked = vdPickUnique(vdSortByScore(cand, "movie"), 18, seen)
    if picked.Count() >= 4
        shelves.Push(vdShelfAA("gems", "Hidden Gems", "Modern favorites ★ 7.3+", vdMovieCards(base, "gem", picked, false)))
    end if

    ' 11. Timeless Classics
    cand = []
    for each mv in rowMovies
        if mv.year >= 1970 and mv.year <= 2004 and vdInRange(mv.rating, 7.0, 9.5) and mv.hasPoster then cand.Push(mv)
    end for
    picked = vdPickUnique(vdSortByScore(cand, "movie"), 18, seen)
    if picked.Count() >= 4
        shelves.Push(vdShelfAA("classics", "Timeless Classics", "1970–2004", vdMovieCards(base, "cls", picked, false)))
    end if

    return shelves
end function

' The TV hub's shelves, in order. allShows is the full page set
' (networks and the collections' member lookup span copies);
' rowShows is the fold.
function vdShowShelves(base as string, rowShows as object, allShows as object, recentEpisodes as object, collections as object) as object
    byId = {}
    for each s in allShows
        byId[s.idStr] = s
    end for
    seen = {}
    shelves = []

    ' 1. New Episodes (does NOT seed the seen set)
    if recentEpisodes.Count() > 0
        groups = hmGroupRecentEpisodes(recentEpisodes)
        cards = []
        for each g in groups
            show = invalid
            if byId.DoesExist(iplIntStr(g.newest.showId)) then show = byId[iplIntStr(g.newest.showId)]
            cards.Push(vdNewEpisodeCard(base, g, show))
        end for
        if cards.Count() > 0
            shelves.Push(vdShelfAA("new-eps", "New Episodes", "", cards))
        end if
    end if

    ' 2. Recently Added Series
    recent = vdPickUnique(vdSortByAdded(rowShows), 20, seen)
    if recent.Count() > 0
        shelves.Push(vdShelfAA("recent", "Recently Added Series", "", vdShowCards(base, "rec", recent, false)))
    end if

    ' 3. Top 10 Highest Rated Series
    cand = []
    for each s in rowShows
        if vdInRange(s.rating, 7.2, 9.5) and s.hasBackdrop and s.hasPoster then cand.Push(s)
    end for
    top10 = vdPickUnique(vdSortByScore(cand, "show"), 10, seen)
    if top10.Count() >= 3
        shelves.Push(vdShelfAA("top-10", "Top 10 Highest Rated Series", "", vdShowCards(base, "top10", top10, true)))
    end if

    ' 4. Curated Collections (no shelf subtitle on the TV page)
    colCards = []
    for each c in collections
        card = vdCollectionCard(base, c, byId, "show")
        if card <> invalid then colCards.Push(card)
    end for
    if colCards.Count() > 0
        shelves.Push(vdShelfAA("collections", "Curated Collections", "", colCards))
    end if

    ' 5. Weekend Binges · Limited Series
    cand = []
    for each s in rowShows
        if s.episodeCount >= 2 and s.episodeCount <= 12 and vdInRange(s.rating, 6.8, 9.5) and s.hasPoster then cand.Push(s)
    end for
    picked = vdPickUnique(vdSortByScore(cand, "show"), 18, seen)
    if picked.Count() >= 4
        shelves.Push(vdShelfAA("mini", "Weekend Binges · Limited Series", "12 episodes or fewer", vdShowCards(base, "mini", picked, false)))
    end if

    ' 6. Deep Binges · 40+ Episodes
    cand = []
    for each s in rowShows
        if s.episodeCount >= 40 and vdInRange(s.rating, 6.8, 9.5) and s.hasPoster then cand.Push(s)
    end for
    picked = vdPickUnique(vdSortByScore(cand, "show"), 18, seen)
    if picked.Count() >= 4
        shelves.Push(vdShelfAA("marathon", "Deep Binges · 40+ Episodes", "", vdShowCards(base, "mar", picked, false)))
    end if

    ' 7. Best of {network}: the top 4 networks, their shows with
    ' posters through the same uniqueness pass
    networks = vdNetworks(allShows)
    netCount = 0
    for each net in networks
        if netCount >= 4 then exit for
        netCount = netCount + 1
        withPosters = []
        for each s in net.shows
            if s.hasPoster then withPosters.Push(s)
        end for
        netShows = vdPickUnique(vdSortByScore(withPosters, "show"), 18, seen)
        if netShows.Count() >= 3
            shelves.Push(vdShelfAA("net-" + net.name, "Best of " + net.name, iplIntStr(net.shows.Count()) + " series", vdShowCards(base, "net-" + net.name, netShows, false)))
        end if
    end for

    ' 8. Critically Acclaimed Series
    cand = []
    for each s in rowShows
        if vdInRange(s.rating, 7.8, 9.5) and s.hasPoster then cand.Push(s)
    end for
    picked = vdPickUnique(vdSortByScore(cand, "show"), 18, seen)
    if picked.Count() >= 4
        shelves.Push(vdShelfAA("acclaimed-tv", "Critically Acclaimed Series", "★ 7.8+", vdShowCards(base, "acctv", picked, false)))
    end if

    ' 9. Comfort & Comedy Binges
    cand = []
    for each s in rowShows
        if vdGenreAny(s.genres, ["Comedy", "Animation"]) and vdInRange(s.rating, 7.0, 9.5) and s.hasPoster then cand.Push(s)
    end for
    picked = vdPickUnique(vdSortByScore(cand, "show"), 18, seen)
    if picked.Count() >= 4
        shelves.Push(vdShelfAA("comfort-tv", "Comfort & Comedy Binges", "Easy-watching laughs", vdShowCards(base, "comf", picked, false)))
    end if

    ' 10. Prestige Drama & Sci-Fi
    cand = []
    for each s in rowShows
        if (vdGenreContains(s.genres, "Sci-Fi") or vdGenreAny(s.genres, ["Mystery", "Crime", "Drama"])) and vdInRange(s.rating, 7.2, 9.5) and s.hasPoster then cand.Push(s)
    end for
    picked = vdPickUnique(vdSortByScore(cand, "show"), 18, seen)
    if picked.Count() >= 4
        shelves.Push(vdShelfAA("prestige-tv", "Prestige Drama & Sci-Fi", "Gripping storytelling", vdShowCards(base, "prest", picked, false)))
    end if

    return shelves
end function

' ------------------------------------------------------------ splitmix64 (SmartFilters.mix)

' BrightScript has no 64-bit shifts or xor, so the mix runs on
' {hi, lo} limb pairs (each 0..2^32-1 in a LongInteger):
' addition and multiplication mod 2^64 by limb arithmetic, xor
' by 16-bit halves ((a or b) - (a and b) on small ints), ushr
' by division. The bit pattern is the Android function's.
function vdPow2(n as integer) as longinteger
    r = 1&
    for i = 1 to n
        r = r * 2&
    end for
    return r
end function

' A signed LongInteger as unsigned limbs.
function vdLimbs(x as longinteger) as object
    if x >= 0&
        hi = x \ 4294967296&
        lo = x - hi * 4294967296&
        return { hi: hi, lo: lo }
    end if
    ' u = x + 2^64 = 2^63 + w with w = x + 2^63, computed
    ' without overflowing: x + (2^63 - 1) + 1.
    w = x + 9223372036854775807&
    w = w + 1&
    hi0 = w \ 4294967296&
    lo = w - hi0 * 4294967296&
    return { hi: hi0 + 2147483648&, lo: lo }
end function

function vdXor16(p as integer, q as integer) as integer
    return (p or q) - (p and q)
end function

function vdXorLimb(a as longinteger, b as longinteger) as longinteger
    a1 = int(a \ 65536&)
    a0 = int(a - (a \ 65536&) * 65536&)
    b1 = int(b \ 65536&)
    b0 = int(b - (b \ 65536&) * 65536&)
    return vdXor16(a1, b1) * 65536& + vdXor16(a0, b0) * 1&
end function

function vdXorLimbs(a as object, b as object) as object
    return { hi: vdXorLimb(a.hi, b.hi), lo: vdXorLimb(a.lo, b.lo) }
end function

function vdUsHr(a as object, n as integer) as object
    powN = vdPow2(n)
    powRest = vdPow2(32 - n)
    newHi = a.hi \ powN
    newLo = a.lo \ powN + (a.hi mod powN) * powRest
    return { hi: newHi, lo: newLo }
end function

function vdAddLimbs(a as object, b as object) as object
    lo = a.lo + b.lo
    carry = 0&
    if lo >= 4294967296&
        lo = lo - 4294967296&
        carry = 1&
    end if
    hi = a.hi + b.hi + carry
    if hi >= 4294967296& then hi = hi - 4294967296&
    return { hi: hi, lo: lo }
end function

function vdLimbs16(v as object) as object
    return [
        v.lo mod 65536&,
        v.lo \ 65536&,
        v.hi mod 65536&,
        v.hi \ 65536&
    ]
end function

function vdMulLimbs(a as object, b as object) as object
    la = vdLimbs16(a)
    lb = vdLimbs16(b)
    r = [0&, 0&, 0&, 0&, 0&]
    for i = 0 to 3
        for j = 0 to 3 - i
            r[i + j] = r[i + j] + la[i] * lb[j]
        end for
    end for
    for i = 0 to 3
        carry = r[i] \ 65536&
        r[i] = r[i] mod 65536&
        r[i + 1] = r[i + 1] + carry
    end for
    return { hi: r[2] + r[3] * 65536&, lo: r[0] + r[1] * 65536& }
end function

function vdMixLimbs(x as object) as object
    z = vdAddLimbs(x, { hi: 2654435769&, lo: 2135587861& })
    z = vdMulLimbs(vdXorLimbs(z, vdUsHr(z, 30)), { hi: 3210233709&, lo: 484763065& })
    z = vdMulLimbs(vdXorLimbs(z, vdUsHr(z, 27)), { hi: 2496678331&, lo: 321982955& })
    return vdXorLimbs(z, vdUsHr(z, 31))
end function

' SmartFilters.mix(x): splitmix64's mix on (stableId xor seed).
function vdMix64(x as longinteger) as object
    return vdMixLimbs(vdLimbs(x))
end function

function vdCmpLimbs(a as object, b as object) as integer
    if a.hi < b.hi then return -1
    if a.hi > b.hi then return 1
    if a.lo < b.lo then return -1
    if a.lo > b.lo then return 1
    return 0
end function

' The SIGNED reading of the same limb pair: Kotlin's sortedBy
' on a Long compares signed, so a hi limb with the top bit
' set is a negative value and sorts before every positive
' one. The lo limb still compares unsigned.
function vdCmpLimbsSigned(a as object, b as object) as integer
    aHi = a.hi
    if aHi >= 2147483648& then aHi = aHi - 4294967296&
    bHi = b.hi
    if bHi >= 2147483648& then bHi = bHi - 4294967296&
    if aHi < bHi then return -1
    if aHi > bHi then return 1
    if a.lo < b.lo then return -1
    if a.lo > b.lo then return 1
    return 0
end function

' ------------------------------------------------------------ SmartFilters.kt

' The SmartFilter AA: sets ride as AAs (value -> true), the
' absent minRating as -1.0, the seed as a LongInteger.
function vdFilterDefault() as object
    return {
        watch: "ALL",
        contentRatings: {},
        length: "ANY",
        minRating: -1.0,
        studios: {},
        genres: {},
        decades: {},
        sort: "ADDED",
        descending: true,
        seed: 0&
    }
end function

function vdCopySet(s as object) as object
    out = {}
    for each k in s
        out[k] = true
    end for
    return out
end function

function vdCopyFilter(f as object) as object
    return {
        watch: f.watch,
        contentRatings: vdCopySet(f.contentRatings),
        length: f.length,
        minRating: f.minRating,
        studios: vdCopySet(f.studios),
        genres: vdCopySet(f.genres),
        decades: vdCopySet(f.decades),
        sort: f.sort,
        descending: f.descending,
        seed: f.seed
    }
end function

' activeCount: how many filters are on (sorting isn't one).
function vdActiveCount(f as object) as integer
    n = 0
    if f.watch <> "ALL" then n = n + 1
    n = n + f.contentRatings.Count()
    if f.length <> "ANY" then n = n + 1
    if f.minRating >= 0 then n = n + 1
    n = n + f.studios.Count()
    n = n + f.genres.Count()
    n = n + f.decades.Count()
    return n
end function

function vdSortLabel(key as string) as string
    if key = "TITLE" then return "Title"
    if key = "YEAR" then return "Release year"
    if key = "RATING" then return "Rating"
    if key = "RUNTIME" then return "Length"
    if key = "RANDOM" then return "Random"
    return "Date added"
end function

' The direction pill's words (LibrarySortKey's two labels).
function vdDirLabel(key as string, descending as boolean) as string
    if key = "TITLE"
        if descending then return "Z to A"
        return "A to Z"
    end if
    if key = "RATING"
        if descending then return "Highest first"
        return "Lowest first"
    end if
    if key = "RUNTIME"
        if descending then return "Longest first"
        return "Shortest first"
    end if
    if key = "RANDOM" then return "Shuffled"
    if descending then return "Newest first"
    return "Oldest first"
end function

' defaultDescending: newest, highest and longest first;
' titles A to Z.
function vdSortDefaultDescending(key as string) as boolean
    return key <> "TITLE"
end function

function vdWatchLabel(state as string) as string
    if state = "UNWATCHED" then return "Unwatched"
    if state = "IN_PROGRESS" then return "In progress"
    if state = "WATCHED" then return "Watched"
    return "Any"
end function

function vdLengthLabel(band as string) as string
    if band = "SHORT" then return "Under 90 min"
    if band = "FEATURE" then return "90 min to 2 hours"
    if band = "LONG" then return "Over 2 hours"
    return "Any length"
end function

' LengthBand's window; max -1 is Int.MAX_VALUE.
function vdLengthWindow(band as string) as object
    if band = "SHORT" then return { min: 0, max: 90 }
    if band = "FEATURE" then return { min: 90, max: 120 }
    if band = "LONG" then return { min: 120, max: -1 }
    return { min: 0, max: -1 }
end function

function vdDecadeOf(year as integer) as integer
    if year <= 0 then return 0
    return (year \ 10) * 10
end function

' sortTitle: "the matrix" sorts under mv.
function vdSortTitle(t as string) as string
    s = lcase(hmTrim(t))
    for each p in ["the ", "a ", "an "]
        if left(s, len(p)) = p and len(s) > len(p) then return mid(s, len(p) + 1)
    end for
    return s
end function

function vdEqCI(a as string, b as string) as boolean
    return lcase(a) = lcase(b)
end function

' movieFacts: the catalog's place data is the watch state.
function vdMovieFacts(mv as object) as object
    mins = -1
    if mv.runtimeSeconds > 0 then mins = mv.runtimeSeconds \ 60
    return {
        title: mv.title,
        year: mv.year,
        runtimeMinutes: mins,
        contentRating: mv.contentRating,
        rating: mv.rating,
        genres: mv.genres,
        studio: mv.studio,
        addedAt: mv.addedAt,
        watchedKnown: true,
        watched: mv.placeWatched,
        inProgress: (not mv.placeWatched) and mv.positionSeconds > 0.0,
        stableId: mv.id
    }
end function

' showFacts: no runtime, no watch state (nulls on Android).
function vdShowFacts(s as object) as object
    return {
        title: s.title,
        year: s.year,
        runtimeMinutes: -1,
        contentRating: s.contentRating,
        rating: s.rating,
        genres: s.genres,
        studio: s.network,
        addedAt: s.addedAt,
        watchedKnown: false,
        watched: false,
        inProgress: false,
        stableId: s.id
    }
end function

' SmartFilters.matches.
function vdMatches(facts as object, f as object) as boolean
    w = f.watch
    if w = "UNWATCHED"
        if facts.watchedKnown and facts.watched then return false
        if facts.watchedKnown and facts.inProgress then return false
    else if w = "IN_PROGRESS"
        if facts.watchedKnown and not facts.inProgress then return false
    else if w = "WATCHED"
        if facts.watchedKnown and not facts.watched then return false
    end if
    if f.contentRatings.Count() > 0
        hit = false
        for each r in f.contentRatings
            if vdEqCI(r, facts.contentRating) then hit = true
        end for
        if not hit then return false
    end if
    if f.length <> "ANY"
        if facts.runtimeMinutes < 0 then return false
        win = vdLengthWindow(f.length)
        mv = facts.runtimeMinutes
        if mv < win.min then return false
        if win.max >= 0 and mv >= win.max then return false
    end if
    if f.minRating >= 0
        eff = facts.rating
        if eff < 0 then eff = 0.0
        if eff < f.minRating then return false
    end if
    if f.studios.Count() > 0
        hit = false
        for each st in f.studios
            if vdEqCI(st, facts.studio) then hit = true
        end for
        if not hit then return false
    end if
    if f.genres.Count() > 0
        hit = false
        for each g in f.genres
            for each fg in facts.genres
                if vdEqCI(g, fg) then hit = true
            end for
        end for
        if not hit then return false
    end if
    if f.decades.Count() > 0
        d = vdDecadeOf(facts.year)
        if d = 0 then return false
        if not f.decades.DoesExist(iplIntStr(d)) then return false
    end if
    return true
end function

function vdStrCmp(a as string, b as string) as integer
    if a < b then return -1
    if a > b then return 1
    return 0
end function

' The nulls-last key for the value sorts: missing (<= 0 or
' blank) always sinks, whichever way round.
function vdSortKey(facts as object, sort as string) as object
    if sort = "ADDED"
        if facts.addedAt = "" then return { has: false, s: "", n: 0.0 }
        return { has: true, s: facts.addedAt, n: 0.0 }
    end if
    if sort = "YEAR"
        if facts.year <= 0 then return { has: false, s: "", n: 0.0 }
        return { has: true, s: "", n: facts.year * 1.0 }
    end if
    if sort = "RATING"
        if facts.rating <= 0 then return { has: false, s: "", n: 0.0 }
        return { has: true, s: "", n: facts.rating }
    end if
    if sort = "RUNTIME"
        if facts.runtimeMinutes <= 0 then return { has: false, s: "", n: 0.0 }
        return { has: true, s: "", n: facts.runtimeMinutes * 1.0 }
    end if
    return { has: false, s: "", n: 0.0 }
end function

' vdCmp's "filter" mode: SmartFilters.apply's orderings.
function vdSortableCmp(a as object, b as object, f as object) as integer
    sort = f.sort
    if sort = "TITLE"
        c = vdStrCmp(vdSortTitle(a.facts.title), vdSortTitle(b.facts.title))
        if f.descending then c = -c
        return c
    end if
    if sort = "RANDOM"
        ' sortedBy on a Long is a signed comparison
        return vdCmpLimbsSigned({ hi: a.mixHi, lo: a.mixLo }, { hi: b.mixHi, lo: b.mixLo })
    end if
    ka = vdSortKey(a.facts, sort)
    kb = vdSortKey(b.facts, sort)
    if not ka.has and not kb.has then return 0
    if not ka.has then return 1
    if not kb.has then return -1
    c = 0
    if sort = "ADDED"
        c = vdStrCmp(ka.s, kb.s)
    else
        if ka.n < kb.n then c = -1 else if ka.n > kb.n then c = 1
    end if
    if f.descending then c = -c
    return c
end function

' The grid's sortables: card + facts + groupKey per item
' (TvLibrarySortable). groupKey: movie = collection ?: studio;
' show = network.
function vdBuildSortables(base as string, items as object, kind as string) as object
    out = []
    for each it in items
        if kind = "movie"
            gk = it.collection
            if gk = "" then gk = it.studio
            out.Push({ card: vdMovieCard(base, "lib", it, 0, ""), facts: vdMovieFacts(it), groupKey: gk, idx: 0, mixHi: 0&, mixLo: 0& })
        else
            out.Push({ card: vdShowCard(base, "lib", it, 0, ""), facts: vdShowFacts(it), groupKey: it.network, idx: 0, mixHi: 0&, mixLo: 0& })
        end if
    end for
    return out
end function

' SmartFilters.apply over the genre/group pre-filtered base.
function vdFilterSortables(sortables as object, selectedGenre as string, selectedGroup as string, f as object) as object
    kept = []
    for each s in sortables
        keep = true
        if selectedGenre <> ""
            hit = false
            for each g in s.facts.genres
                if vdEqCI(g, selectedGenre) then hit = true
            end for
            if not hit then keep = false
        end if
        if selectedGroup <> "" and not vdEqCI(s.groupKey, selectedGroup) then keep = false
        if not vdMatches(s.facts, f) then keep = false
        if keep then kept.Push(s)
    end for
    for i = 0 to kept.Count() - 1
        kept[i].idx = i
        if f.sort = "RANDOM"
            xLimbs = vdXorLimbs(vdLimbs(f.seed), vdLimbs(kept[i].facts.stableId * 1&))
            mixed = vdMixLimbs(xLimbs)
            kept[i].mixHi = mixed.hi
            kept[i].mixLo = mixed.lo
        end if
    end for
    return vdStableSort(kept, "filter", f)
end function

' The decades the pill offers: distinct, descending.
function vdLibraryDecades(sortables as object) as object
    seen = {}
    vals = []
    for each s in sortables
        d = vdDecadeOf(s.facts.year)
        if d > 0 and not seen.DoesExist(iplIntStr(d))
            seen[iplIntStr(d)] = true
            vals.Push(d)
        end if
    end for
    wrapped = []
    for i = 0 to vals.Count() - 1
        wrapped.Push({ k: -vals[i], idx: i, v: vals[i] })
    end for
    sorted = vdStableSortBy(wrapped, "count")
    out = []
    for each w in sorted
        out.Push(w.v)
    end for
    return out
end function

' knowsWatch: some item knows its watch state (movies do,
' shows don't).
function vdKnowsWatch(sortables as object) as boolean
    for each s in sortables
        if s.facts.watchedKnown then return true
    end for
    return false
end function

' ------------------------------------------------------------ TvSmartFilterPills

' The pill row, in Android's order, as {id, label, selected}.
function vdPills(f as object, decades as object, knowsWatch as boolean) as object
    out = []
    out.Push({ id: "sort", label: "Sort: " + vdSortLabel(f.sort), selected: f.sort <> "ADDED" })
    dirLabel = vdDirLabel(f.sort, f.descending)
    if f.sort = "RANDOM" then dirLabel = "Shuffle again"
    out.Push({ id: "dir", label: dirLabel, selected: false })
    if knowsWatch
        wl = vdWatchLabel(f.watch)
        if f.watch = "ALL" then wl = "Watched: Any"
        out.Push({ id: "watch", label: wl, selected: f.watch <> "ALL" })
    end if
    if decades.Count() > 1
        cur = vdSingleDecade(f)
        lbl = "Any decade"
        if cur > 0 then lbl = iplIntStr(cur) + "s"
        out.Push({ id: "decade", label: lbl, selected: cur > 0 })
    end if
    rl = "Any rating"
    if f.minRating >= 0 then rl = "Rated " + iplIntStr(int(f.minRating)) + "+"
    out.Push({ id: "rating", label: rl, selected: f.minRating >= 0 })
    if knowsWatch
        out.Push({ id: "length", label: vdLengthLabel(f.length), selected: f.length <> "ANY" })
    end if
    if vdActiveCount(f) > 0
        out.Push({ id: "clear", label: "Clear filters", selected: false })
    end if
    return out
end function

' filter.decades.singleOrNull(): the one decade, or 0.
function vdSingleDecade(f as object) as integer
    if f.decades.Count() <> 1 then return 0
    for each k in f.decades
        return int(val(k))
    end for
    return 0
end function

function vdAfterStr(list as object, cur as string) as string
    for i = 0 to list.Count() - 1
        if list[i] = cur then return list[(i + 1) mod list.Count()]
    end for
    return list[0]
end function

' One pill press (TvSmartFilterPills' onClicks). newSeed is the
' press's nanoTime analogue, supplied by the caller so the
' logic stays pure.
function vdCyclePill(f as object, pillId as string, decades as object, newSeed as longinteger) as object
    out = vdCopyFilter(f)
    if pillId = "sort"
        nextKey = vdAfterStr(["ADDED", "TITLE", "YEAR", "RATING", "RUNTIME", "RANDOM"], f.sort)
        out.sort = nextKey
        out.descending = vdSortDefaultDescending(nextKey)
        out.seed = newSeed
    else if pillId = "dir"
        if f.sort = "RANDOM"
            out.seed = newSeed
        else
            out.descending = not f.descending
        end if
    else if pillId = "watch"
        out.watch = vdAfterStr(["ALL", "UNWATCHED", "IN_PROGRESS", "WATCHED"], f.watch)
    else if pillId = "decade"
        steps = [0]
        for each d in decades
            steps.Push(d)
        end for
        cur = vdSingleDecade(f)
        curIdx = 0
        for i = 0 to steps.Count() - 1
            if steps[i] = cur then curIdx = i
        end for
        nxt = steps[(curIdx + 1) mod steps.Count()]
        out.decades = {}
        if nxt > 0 then out.decades[iplIntStr(nxt)] = true
    else if pillId = "rating"
        steps = [-1.0, 6.0, 7.0, 8.0, 9.0]
        curIdx = 0
        for i = 0 to steps.Count() - 1
            if steps[i] = f.minRating then curIdx = i
        end for
        out.minRating = steps[(curIdx + 1) mod steps.Count()]
    else if pillId = "length"
        out.length = vdAfterStr(["ANY", "SHORT", "FEATURE", "LONG"], f.length)
    else if pillId = "clear"
        out.watch = "ALL"
        out.decades = {}
        out.minRating = -1.0
        out.length = "ANY"
        out.contentRatings = {}
        out.studios = {}
        out.genres = {}
    end if
    return out
end function

' ------------------------------------------------------------ person page (PersonScreen.kt + PersonPage.kt)
' The person detail's parsing and rules, translated from
' PersonScreen.kt (the row model + header + career card),
' PersonPage.kt (tabs / filter / sort / career / age /
' yearsActive / subtitle / upNextLine) and PlayerModels.kt
' (PersonDetail, PersonLibrary, PersonCredit, PersonJob,
' PersonWatch, PersonTitle, PersonImage, PersonLink,
' PersonCollaborator) at dece11d. Parse strictness follows
' the port's decoder family (the ln*Field reads): a typed
' field of the wrong JSON type fails the whole decode, as
' it does in kotlinx — for these two payloads that means
' the half (person or library) reads as absent, exactly
' Android's Error -> Unit landing. Nullable strings ride
' the "" sentinel; nullable ints -1 (libraryId, episodes);
' a credit's rating -1.0 for absent.

function vpYearText(raw as object, key as string) as string
    ' PersonCredit.year / PersonTitle.year: a JsonPrimitive
    ' whose content is the year text, "" when the primitive
    ' is absent, null, blank or the literal "null".
    if not raw.DoesExist(key) then return ""
    v = raw[key]
    if v = invalid then return ""
    s = hmPrimStr(v)
    if s = "null" then return ""
    return s
end function

function vpParseWatch(raw as dynamic) as object
    ' PersonWatch: every field defaulted; a bad typed field
    ' fails (invalid return), which fails the owning credit.
    out = { state: "new", progress: 0.0, playable: false, episodes: -1, episodesWatched: -1 }
    if raw = invalid then return out
    if rkType(raw) <> "roAssociativeArray" then return invalid
    f = lnStrField(raw, "state")
    if not f.ok then return invalid
    if f.present then out.state = f.value
    d = lnDoubleField(raw, "progress")
    if not d.ok then return invalid
    if d.present then out.progress = d.value
    b = lnBoolField(raw, "playable")
    if not b.ok then return invalid
    if b.present then out.playable = b.value
    ei = lnIntField(raw, "episodes")
    if not ei.ok then return invalid
    if ei.present then out.episodes = ei.value
    ew = lnIntField(raw, "episodes_watched")
    if not ew.ok then return invalid
    if ew.present then out.episodesWatched = ew.value
    return out
end function

function vpParseJob(raw as dynamic) as object
    if rkType(raw) <> "roAssociativeArray" then return invalid
    out = { department: "", role: "" }
    f = lnStrField(raw, "department")
    if not f.ok then return invalid
    if f.present then out.department = f.value
    r = lnStrField(raw, "role")
    if not r.ok then return invalid
    if r.present then out.role = r.value
    return out
end function

function vpParseCredit(raw as dynamic) as object
    if rkType(raw) <> "roAssociativeArray" then return invalid
    out = { kind: "movie", tmdbId: 0, title: "", role: "", department: "", jobs: [], yearText: "", date: "", poster: "", popularity: 0.0, rating: -1.0, votes: 0, upcoming: false, libraryId: -1, watch: invalid }
    f = lnStrField(raw, "kind")
    if not f.ok then return invalid
    if f.present then out.kind = f.value
    ti = lnIntField(raw, "tmdb_id")
    if not ti.ok then return invalid
    if ti.present then out.tmdbId = ti.value
    t = lnStrField(raw, "title")
    if not t.ok then return invalid
    if t.present then out.title = t.value
    r = lnStrField(raw, "role")
    if not r.ok then return invalid
    if r.present then out.role = r.value
    dp = lnStrField(raw, "department")
    if not dp.ok then return invalid
    if dp.present then out.department = dp.value
    if raw.DoesExist("jobs") and raw.jobs <> invalid
        if rkType(raw.jobs) <> "roArray" then return invalid
        for each jel in raw.jobs
            job = vpParseJob(jel)
            if job = invalid then return invalid
            out.jobs.Push(job)
        end for
    end if
    out.yearText = vpYearText(raw, "year")
    dt = lnStrField(raw, "date")
    if not dt.ok then return invalid
    if dt.present then out.date = dt.value
    po = lnStrField(raw, "poster")
    if not po.ok then return invalid
    if po.present then out.poster = po.value
    pp = lnDoubleField(raw, "popularity")
    if not pp.ok then return invalid
    if pp.present then out.popularity = pp.value
    ra = lnDoubleField(raw, "rating")
    if not ra.ok then return invalid
    if ra.present then out.rating = ra.value
    vo = lnIntField(raw, "votes")
    if not vo.ok then return invalid
    if vo.present then out.votes = vo.value
    up = lnBoolField(raw, "upcoming")
    if not up.ok then return invalid
    if up.present then out.upcoming = up.value
    li = lnIntField(raw, "library_id")
    if not li.ok then return invalid
    if li.present then out.libraryId = li.value
    if raw.DoesExist("watch") and raw.watch <> invalid
        w = vpParseWatch(raw.watch)
        if w = invalid then return invalid
        out.watch = w
    end if
    return out
end function

function vpParseImage(raw as dynamic) as object
    ' PersonImage: thumb and full are required strings.
    if rkType(raw) <> "roAssociativeArray" then return invalid
    th = lnStrField(raw, "thumb")
    if not th.ok or not th.present then return invalid
    fu = lnStrField(raw, "full")
    if not fu.ok or not fu.present then return invalid
    out = { thumb: th.value, full: fu.value, title: "" }
    ti = lnStrField(raw, "title")
    if not ti.ok then return invalid
    if ti.present then out.title = ti.value
    return out
end function

function vpParseTitle(raw as dynamic) as object
    ' PersonTitle: library_id is a required Int.
    if rkType(raw) <> "roAssociativeArray" then return invalid
    li = lnIntField(raw, "library_id")
    if not li.ok or not li.present then return invalid
    out = { kind: "movie", libraryId: li.value, title: "", yearText: "", rating: -1.0, poster: "", roles: [], watch: invalid }
    f = lnStrField(raw, "kind")
    if not f.ok then return invalid
    if f.present then out.kind = f.value
    t = lnStrField(raw, "title")
    if not t.ok then return invalid
    if t.present then out.title = t.value
    out.yearText = vpYearText(raw, "year")
    ra = lnDoubleField(raw, "rating")
    if not ra.ok then return invalid
    if ra.present then out.rating = ra.value
    po = lnStrField(raw, "poster")
    if not po.ok then return invalid
    if po.present then out.poster = po.value
    if raw.DoesExist("roles") and raw.roles <> invalid
        if rkType(raw.roles) <> "roArray" then return invalid
        for each rel in raw.roles
            if not lnIsStr(rel) then return invalid
            out.roles.Push(rel)
        end for
    end if
    if raw.DoesExist("watch") and raw.watch <> invalid
        w = vpParseWatch(raw.watch)
        if w = invalid then return invalid
        out.watch = w
    end if
    return out
end function

function vpParseTitleList(raw as dynamic) as object
    out = []
    if raw = invalid then return out
    if rkType(raw) <> "roArray" then return invalid
    for each el in raw
        t = vpParseTitle(el)
        if t = invalid then return invalid
        out.Push(t)
    end for
    return out
end function

function vpParseImageList(raw as dynamic) as object
    out = []
    if raw = invalid then return out
    if rkType(raw) <> "roArray" then return invalid
    for each el in raw
        im = vpParseImage(el)
        if im = invalid then return invalid
        out.Push(im)
    end for
    return out
end function

function vpParsePerson(data as dynamic) as object
    ' PersonDetail: name is required; the rest default.
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    nm = lnStrField(data, "name")
    if not nm.ok or not nm.present then return invalid
    out = { name: nm.value, biography: "", birthday: "", deathday: "", placeOfBirth: "", knownFor: "", photo: "", photos: [], stills: [], links: [], alsoKnownAs: [], credits: [], upNext: [] }
    for each key in ["biography", "birthday", "deathday", "place_of_birth", "known_for", "photo"]
        f = lnStrField(data, key)
        if not f.ok then return invalid
        if f.present
            if key = "place_of_birth" then out.placeOfBirth = f.value
            if key = "known_for" then out.knownFor = f.value
            if key = "biography" then out.biography = f.value
            if key = "birthday" then out.birthday = f.value
            if key = "deathday" then out.deathday = f.value
            if key = "photo" then out.photo = f.value
        end if
    end for
    ph = vpParseImageList(data.photos)
    if ph = invalid then return invalid
    out.photos = ph
    st = vpParseImageList(data.stills)
    if st = invalid then return invalid
    out.stills = st
    if data.DoesExist("links") and data.links <> invalid
        if rkType(data.links) <> "roArray" then return invalid
        for each lel in data.links
            if rkType(lel) <> "roAssociativeArray" then return invalid
            site = lnStrField(lel, "site")
            lab = lnStrField(lel, "label")
            url = lnStrField(lel, "url")
            if not site.ok or not site.present then return invalid
            if not lab.ok or not lab.present then return invalid
            if not url.ok or not url.present then return invalid
            out.links.Push({ site: site.value, label: lab.value, url: url.value })
        end for
    end if
    if data.DoesExist("also_known_as") and data.also_known_as <> invalid
        if rkType(data.also_known_as) <> "roArray" then return invalid
        for each ael in data.also_known_as
            if not lnIsStr(ael) then return invalid
            out.alsoKnownAs.Push(ael)
        end for
    end if
    if data.DoesExist("credits") and data.credits <> invalid
        if rkType(data.credits) <> "roArray" then return invalid
        for each cel in data.credits
            c = vpParseCredit(cel)
            if c = invalid then return invalid
            out.credits.Push(c)
        end for
    end if
    un = vpParseTitleList(data.up_next)
    if un = invalid then return invalid
    out.upNext = un
    return out
end function

function vpParseCollaborator(raw as dynamic) as object
    ' PersonCollaborator: tmdb_id and name are required.
    if rkType(raw) <> "roAssociativeArray" then return invalid
    ti = lnIntField(raw, "tmdb_id")
    if not ti.ok or not ti.present then return invalid
    nm = lnStrField(raw, "name")
    if not nm.ok or not nm.present then return invalid
    out = { tmdbId: ti.value, name: nm.value, photo: "", shared: 0, job: "" }
    po = lnStrField(raw, "photo")
    if not po.ok then return invalid
    if po.present then out.photo = po.value
    sh = lnIntField(raw, "shared")
    if not sh.ok then return invalid
    if sh.present then out.shared = sh.value
    jb = lnStrField(raw, "job")
    if not jb.ok then return invalid
    if jb.present then out.job = jb.value
    return out
end function

function vpParsePersonLibrary(data as dynamic) as object
    ' PersonLibrary: every field defaulted.
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    out = { name: "", hasName: false, photo: "", titles: [], upNext: [], collaborators: [], following: false, canFollow: false }
    nm = lnStrField(data, "name")
    if not nm.ok then return invalid
    if nm.present
        out.name = nm.value
        out.hasName = true
    end if
    po = lnStrField(data, "photo")
    if not po.ok then return invalid
    if po.present then out.photo = po.value
    ti = vpParseTitleList(data.titles)
    if ti = invalid then return invalid
    out.titles = ti
    un = vpParseTitleList(data.up_next)
    if un = invalid then return invalid
    out.upNext = un
    if data.DoesExist("collaborators") and data.collaborators <> invalid
        if rkType(data.collaborators) <> "roArray" then return invalid
        for each cel in data.collaborators
            c = vpParseCollaborator(cel)
            if c = invalid then return invalid
            out.collaborators.Push(c)
        end for
    end if
    fo = lnBoolField(data, "following")
    if not fo.ok then return invalid
    if fo.present then out.following = fo.value
    cf = lnBoolField(data, "can_follow")
    if not cf.ok then return invalid
    if cf.present then out.canFollow = cf.value
    return out
end function

function vpCreditsDedup(credits as object) as object
    ' PersonBody's credits: distinctBy "kind:tmdbId",
    ' first wins.
    seen = {}
    out = []
    for each c in credits
        key = c.kind + ":" + iplIntStr(c.tmdbId)
        if not seen.DoesExist(key)
            seen[key] = true
            out.Push(c)
        end if
    end for
    return out
end function

' ------------------------------------------------------------ PersonPage rules

function vpIsShow(c as object) as boolean
    return c.kind = "show" or c.kind = "tv"
end function

function vpDepartmentsOf(c as object) as object
    out = []
    seen = {}
    for each job in c.jobs
        if job.department <> "" and not seen.DoesExist(job.department)
            seen[job.department] = true
            out.Push(job.department)
        end if
    end for
    if out.Count() = 0
        d = c.department
        if d = "" then d = "Acting"
        out.Push(d)
    end if
    return out
end function

function vpRoleIn(c as object, department as string) as string
    ' department "" is the null department: the credit's
    ' own role. Otherwise the distinct non-blank roles of
    ' the jobs in that department joined ", ", falling
    ' back to the credit's role when the credit's own
    ' department matches, else "" (Kotlin null).
    if department = "" then return c.role
    words = []
    seen = {}
    for each job in c.jobs
        if job.department = department and job.role <> "" and not seen.DoesExist(job.role)
            seen[job.role] = true
            words.Push(job.role)
        end if
    end for
    out = hmJoinParts(words, ", ")
    if out <> "" then return out
    if c.department = department then return c.role
    return ""
end function

function vpTabs(credits as object) as object
    ' Department tabs: counts over departmentsOf, sorted
    ' Acting first, then count desc, then name asc.
    counts = {}
    order = []
    for each c in credits
        for each d in vpDepartmentsOf(c)
            if not counts.DoesExist(d)
                counts[d] = 0
                order.Push(d)
            end if
            counts[d] = counts[d] + 1
        end for
    end for
    tabs = []
    for each d in order
        tabs.Push({ department: d, count: counts[d], idx: tabs.Count() })
    end for
    return vpMergeSort(tabs, "tabs")
end function

function vpFilter(credits as object, department as string, showKey as string) as object
    out = []
    for each c in credits
        keep = true
        if department <> ""
            found = false
            for each d in vpDepartmentsOf(c)
                if d = department then found = true
            end for
            keep = found
        end if
        if keep
            if showKey = "owned" then keep = c.libraryId >= 0
            if showKey = "missing" then keep = c.libraryId < 0
            if showKey = "movie" then keep = not vpIsShow(c)
            if showKey = "show" then keep = vpIsShow(c)
        end if
        if keep then out.Push(c)
    end for
    return out
end function

function vpShowOptions(credits as object, department as string) as object
    ' The show-filter chip row's options: the Show enum in
    ' order, counted against the department-filtered list;
    ' ALL always survives, the rest only with a count in
    ' 1 until the department list's size. Labels carry
    ' their counts ("Everything 12").
    inDept = vpFilter(credits, department, "all")
    defs = [["all", "Everything"], ["owned", "In your library"], ["missing", "Not yet"], ["movie", "Movies"], ["show", "TV"]]
    out = []
    for each def in defs
        n = vpFilter(inDept, "", def[0]).Count()
        if def[0] = "all" or (n >= 1 and n < inDept.Count())
            out.Push({ key: def[0], label: def[1] + " " + iplIntStr(n), count: n })
        end if
    end for
    return out
end function

function vpDateKey(c as object) as string
    ' no date yet sorts as the newest thing: it hasn't
    ' come out
    if c.date <> "" then return c.date
    if c.yearText <> "" then return c.yearText + "-00-00"
    return "9999-99-99"
end function

function vpRatedScore(c as object) as float
    ' a 10 from four votes isn't their best work
    if c.votes >= 50
        if c.rating > 0 then return c.rating
        if c.rating = 0 then return 0.0
    end if
    return 0.0
end function

function vpSort(credits as object, sortKey as string) as object
    items = []
    for each c in credits
        items.Push({ c: c, idx: items.Count() })
    end for
    sorted = vpMergeSort(items, "sort-" + sortKey)
    out = []
    for each it in sorted
        out.Push(it.c)
    end for
    return out
end function

' A stable merge sort over AA rows; the mode names the
' comparison (BrightScript has no function values, so the
' comparator is a switch, like lnStableSort's modes).
function vpMergeSort(items as object, mode as string) as object
    n = items.Count()
    if n <= 1 then return items
    mid = n \ 2
    left = []
    right = []
    for i = 0 to n - 1
        if i < mid then left.Push(items[i]) else right.Push(items[i])
    end for
    left = vpMergeSort(left, mode)
    right = vpMergeSort(right, mode)
    out = []
    li = 0
    ri = 0
    while li < left.Count() and ri < right.Count()
        if vpCmp(left[li], right[ri], mode) <= 0
            out.Push(left[li])
            li = li + 1
        else
            out.Push(right[ri])
            ri = ri + 1
        end if
    end while
    while li < left.Count()
        out.Push(left[li])
        li = li + 1
    end while
    while ri < right.Count()
        out.Push(right[ri])
        ri = ri + 1
    end while
    return out
end function

function vpCmp(a as object, b as object, mode as string) as integer
    if mode = "tabs"
        aAct = (a.department = "Acting")
        bAct = (b.department = "Acting")
        if aAct <> bAct
            if aAct then return -1
            return 1
        end if
        if a.count <> b.count
            if a.count > b.count then return -1
            return 1
        end if
        if a.department <> b.department
            if a.department < b.department then return -1
            return 1
        end if
        return 0
    end if
    ' credit sorts: a and b are {c, idx} decorations; the
    ' index tiebreak keeps every sort stable
    ca = a.c
    cb = b.c
    cmp = 0
    if mode = "sort-popular"
        if ca.popularity <> cb.popularity
            if ca.popularity > cb.popularity then cmp = -1 else cmp = 1
        end if
    else if mode = "sort-rated"
        sa = vpRatedScore(ca)
        sb = vpRatedScore(cb)
        if sa <> sb
            if sa > sb then cmp = -1 else cmp = 1
        else if ca.votes <> cb.votes
            if ca.votes > cb.votes then cmp = -1 else cmp = 1
        end if
    else if mode = "sort-oldest"
        ka = vpDateKey(ca)
        kb = vpDateKey(cb)
        if ka <> kb
            if ka < kb then cmp = -1 else cmp = 1
        end if
    else
        ' newest
        ka = vpDateKey(ca)
        kb = vpDateKey(cb)
        if ka <> kb
            if ka > kb then cmp = -1 else cmp = 1
        end if
    end if
    if cmp <> 0 then return cmp
    if a.idx < b.idx then return -1
    if a.idx > b.idx then return 1
    return 0
end function

function vpCareer(credits as object) as object
    ' PersonPage.career: first/last/best read the released
    ' credits; the counts read them all.
    firstY = 0
    lastY = 0
    movies = 0
    shows = 0
    upcoming = 0
    best = invalid
    for each c in credits
        if vpIsShow(c) then shows = shows + 1 else movies = movies + 1
        if c.upcoming then upcoming = upcoming + 1
        if not c.upcoming
            yi = vpYearInt(c.yearText)
            if yi > 1800
                if firstY = 0 or yi < firstY then firstY = yi
                if yi > lastY then lastY = yi
            end if
            if c.votes >= 50 and c.rating > 0
                if best = invalid or c.rating > best.rating or (c.rating = best.rating and c.votes > best.votes)
                    best = c
                end if
            end if
        end if
    end for
    return { first: firstY, last: lastY, movies: movies, shows: shows, upcoming: upcoming, best: best }
end function

function vpYearInt(yearText as string) as integer
    ' Kotlin toIntOrNull on the year text.
    if yearText = "" then return 0
    if not hmIsIntText(yearText) then return 0
    return int(val(yearText))
end function

function vpDateParts(s as string) as object
    ' age's date split: parts that don't parse drop out;
    ' anything but exactly 3 parts is no date.
    out = []
    if s = "" then return out
    for each part in s.Split("-")
        if hmIsIntText(part) then out.Push(int(val(part)))
    end for
    if out.Count() <> 3 then return []
    return out
end function

function vpAge(birthday as string, deathday as string, todayY as integer, todayM as integer, todayD as integer) as integer
    ' age at death or today; -1 (Kotlin null) without a
    ' usable birthday, or when the result is negative.
    b = vpDateParts(birthday)
    if b.Count() <> 3 then return -1
    e = vpDateParts(deathday)
    if e.Count() <> 3 then e = [todayY, todayM, todayD]
    age = e[0] - b[0]
    if e[1] < b[1] or (e[1] = b[1] and e[2] < b[2]) then age = age - 1
    if age < 0 then return -1
    return age
end function

function vpYearsActive(firstY as integer, lastY as integer, alive as boolean, thisYear as integer) as string
    if firstY = 0 or lastY = 0 then return ""
    if firstY = lastY then return iplIntStr(firstY)
    if alive and lastY >= thisYear - 1 then return iplIntStr(firstY) + "–now"
    return iplIntStr(firstY) + "–" + iplIntStr(lastY)
end function

function vpMonthYear(dateStr as string) as string
    ' "Mar 2027" from 2027-03-14; a bad month keeps the
    ' year; no 4-char year part is "" (Kotlin null).
    if dateStr = "" then return ""
    parts = dateStr.Split("-")
    if parts.Count() = 0 then return ""
    y = parts[0]
    if len(y) <> 4 then return ""
    if parts.Count() < 2 then return y
    if not hmIsIntText(parts[1]) then return y
    mon = int(val(parts[1]))
    if mon < 1 or mon > 12 then return y
    months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    return months[mon - 1] + " " + y
end function

function vpSubtitle(c as object, department as string) as string
    ' the card's line: when, then the job in the tab it
    ' sits in
    whenText = ""
    if c.upcoming
        my = vpMonthYear(c.date)
        if my = "" then my = c.yearText
        whenText = "Coming " + my
    else if c.yearText <> ""
        whenText = c.yearText
    else
        whenText = "Date to come"
    end if
    parts = [whenText]
    role = vpRoleIn(c, department)
    if role <> "" then parts.Push(role)
    return hmJoinParts(parts, " · ")
end function

function vpUpNextLine(t as object) as string
    ' up next's line: where you are in it
    w = t.watch
    words = ""
    eps = -1
    watched = -1
    state = ""
    if w <> invalid
        state = w.state
        eps = w.episodes
        watched = w.episodesWatched
    end if
    if state = "started" and t.kind = "show" and eps > 0
        wv = watched
        if wv < 0 then wv = 0
        words = iplIntStr(wv) + " of " + iplIntStr(eps) + " episodes"
    else if state = "started"
        words = "Keep watching"
    else if t.kind = "show" and eps > 0
        words = iplIntStr(eps) + " episodes"
    else
        words = "Not watched yet"
    end if
    parts = []
    if t.yearText <> "" then parts.Push(t.yearText)
    parts.Push(words)
    return hmJoinParts(parts, " · ")
end function

' ------------------------------------------------------------ screen-shaped helpers

function vpUpNextOf(person as object, library as object) as object
    if person <> invalid and person.upNext.Count() > 0 then return person.upNext
    if library <> invalid then return library.upNext
    return []
end function

function vpOwnedCount(credits as object, library as object) as integer
    n = 0
    for each c in credits
        if c.libraryId >= 0 then n = n + 1
    end for
    if n > 0 then return n
    if library <> invalid then return library.titles.Count()
    return 0
end function

function vpHeaderName(person as object, library as object, fallbackName as string) as string
    if person <> invalid then return person.name
    if library <> invalid and library.hasName then return library.name
    return fallbackName
end function

function vpHeaderPhoto(person as object, library as object) as string
    if person <> invalid and person.photo <> "" then return person.photo
    if library <> invalid then return library.photo
    return ""
end function

function vpHeaderMeta(person as object, library as object, credits as object, thisYear as integer) as string
    career = vpCareer(credits)
    alive = true
    if person <> invalid then alive = person.deathday = ""
    parts = []
    active = vpYearsActive(career.first, career.last, alive, thisYear)
    if active <> "" then parts.Push(active)
    if credits.Count() > 0 then parts.Push(iplIntStr(credits.Count()) + " titles")
    owned = vpOwnedCount(credits, library)
    if owned > 0 then parts.Push(iplIntStr(owned) + " in your library")
    return hmJoinParts(parts, " · ")
end function

function vpScenes(person as object, credits as object, base as string) as object
    ' scenesOf: TMDB's tagged stills, then the backdrops
    ' of their best-known titles you own (the first 10
    ' owned credits, in credit order)
    out = []
    if person <> invalid
        for each im in person.stills
            out.Push(im)
        end for
    end if
    taken = 0
    for each c in credits
        if c.libraryId >= 0 and taken < 10
            taken = taken + 1
            if vpIsShow(c)
                out.Push({ thumb: hmShowBackdropW(base, c.libraryId, 780), full: hmShowBackdropW(base, c.libraryId, 1280), title: c.title })
            else
                out.Push({ thumb: hmMovieBackdropW(base, c.libraryId, 780), full: hmMovieBackdropW(base, c.libraryId, 1280), title: c.title })
            end if
        end if
    end for
    return out
end function

function vpCreditArt(c as object, base as string) as string
    ' creditArt: an owned credit draws its library poster;
    ' an unowned one its TMDB poster (resolved).
    if c.libraryId >= 0
        if vpIsShow(c) then return hmShowPoster(base, c.libraryId)
        return hmMoviePoster(base, c.libraryId)
    end if
    return hmResolveArtwork(base, c.poster)
end function

function vpCreditTarget(c as object, base as string) as object
    ' PersonBody.open: owned -> its detail page; unowned
    ' with a tmdb id -> the UnownedTitle destination;
    ' neither -> no target. The unowned poster goes
    ' through artwork resolve (Android: posterUrl =
    ' api.artwork.resolve(c.poster)), the same
    ' resolution SearchScreen's own UnownedTitle
    ' emission applies — never the raw payload path.
    if c.libraryId >= 0
        if vpIsShow(c) then return { destination: "ShowDetail", id: iplIntStr(c.libraryId) }
        return { destination: "MovieDetail", id: iplIntStr(c.libraryId) }
    end if
    if c.tmdbId > 0
        kind = "movie"
        if vpIsShow(c) then kind = "show"
        subTxt = c.role
        if subTxt = ""
            if kind = "show" then subTxt = "TV Show" else subTxt = "Movie"
        end if
        return { destination: "UnownedTitle", id: iplIntStr(c.tmdbId), kind: kind, title: c.title, year: c.yearText, subtitle: subTxt, poster: hmResolveArtwork(base, c.poster) }
    end if
    return invalid
end function

function vpTitleTarget(t as object) as object
    ' an up-next title's tap: its detail page by kind
    if t.kind = "show" then return { destination: "ShowDetail", id: iplIntStr(t.libraryId) }
    return { destination: "MovieDetail", id: iplIntStr(t.libraryId) }
end function

function vpCareerFacts(person as object, library as object, credits as object, todayY as integer, todayM as integer, todayD as integer) as object
    ' CareerCard's facts, in order, each present only
    ' when its source exists. (Links are not facts: the
    ' TV face never renders them.)
    facts = []
    k = vpCareer(credits)
    birthday = ""
    deathday = ""
    if person <> invalid
        if person.knownFor <> "" then facts.Push({ label: "Known for", value: person.knownFor })
        birthday = person.birthday
        deathday = person.deathday
    end if
    age = vpAge(birthday, deathday, todayY, todayM, todayD)
    if birthday <> ""
        v = birthday
        if deathday = "" and age >= 0 then v = v + " (age " + iplIntStr(age) + ")"
        facts.Push({ label: "Born", value: v })
    end if
    if deathday <> ""
        v = deathday
        if age >= 0 then v = v + " (aged " + iplIntStr(age) + ")"
        facts.Push({ label: "Died", value: v })
    end if
    if person <> invalid and person.placeOfBirth <> ""
        facts.Push({ label: "Birthplace", value: person.placeOfBirth })
    end if
    alive = deathday = ""
    active = vpYearsActive(k.first, k.last, alive, todayY)
    if active <> "" then facts.Push({ label: "Years active", value: active })
    if k.movies > 0 then facts.Push({ label: "Movies", value: iplIntStr(k.movies) })
    if k.shows > 0 then facts.Push({ label: "TV shows", value: iplIntStr(k.shows) })
    if k.best <> invalid
        facts.Push({ label: "Best rated", value: k.best.title + " (" + hmFormatRating1(k.best.rating) + ")" })
    end if
    if k.upcoming > 0 then facts.Push({ label: "Coming up", value: iplIntStr(k.upcoming) })
    owned = vpOwnedCount(credits, library)
    if owned > 0 then facts.Push({ label: "In your library", value: iplIntStr(owned) })
    return facts
end function

function vpFollowBody(name as string, photo as string) as string
    ' followPerson's POST body: {"name": ..., "photo": ...}
    ' with a JSON null for an absent photo.
    out = "{""name"":" + vxEscapeJsonString(name) + ",""photo"":"
    if photo = "" then out = out + "null" else out = out + vxEscapeJsonString(photo)
    return out + "}"
end function

function vpParseFollowResult(data as dynamic, requested as boolean) as boolean
    ' the answer is the response's "following" read
    ' strictly (toBooleanStrictOrNull), falling back to
    ' the requested state.
    if data <> invalid and rkType(data) = "roAssociativeArray" and data.DoesExist("following")
        v = data.following
        if rkType(v) = "Boolean" then return v
        if rkType(v) = "String" or rkType(v) = "roString"
            if v = "true" then return true
            if v = "false" then return false
        end if
    end if
    return requested
end function

' ------------------------------------------------------------ video playlists (VideoPlaylistsScreen.kt)
'
' TRANSLATION: VideoPlaylistsScreen.kt (VideoPlaylistsScreen,
' entryToPlayable) and PlayerModels.kt:3041-3111
' (VideoPlaylistEntry / VideoPlaylistSummary /
' VideoPlaylistDetail + envelopes), PlayerApiClient.kt:
' 2511-2575, at the same base commit as the header. Study:
' docs/pages/video-playlists.md. The AddToVideoPlaylistSheet
' half of that file is NOT ported: it hangs off detail-page
' More menus, which the port's detail pages do not have.

function vlParsePlaylistSummary(raw as dynamic) as object
    ' VideoPlaylistSummary {id, name required; description "",
    ' item_count 0, total_duration_s 0.0, cover_artwork null,
    ' updated_at 0.0}. A bad field fails the element's decode,
    ' as in kotlinx.
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    idF = lnIntField(raw, "id")
    nameF = lnStrField(raw, "name")
    descF = lnStrField(raw, "description")
    cntF = lnIntField(raw, "item_count")
    durF = lnDoubleField(raw, "total_duration_s")
    coverF = lnStrField(raw, "cover_artwork")
    updF = lnDoubleField(raw, "updated_at")
    if not idF.present or not nameF.present then return invalid
    if not descF.ok or not cntF.ok or not durF.ok or not coverF.ok or not updF.ok then return invalid
    out = {
        id: idF.value, idStr: iplIntStr(idF.value), name: nameF.value,
        description: "", itemCount: 0, totalDurationS: 0.0,
        hasCover: false, coverArtwork: "", updatedAt: 0.0
    }
    if descF.present then out.description = descF.value
    if cntF.present then out.itemCount = cntF.value
    if durF.present then out.totalDurationS = durF.value
    if coverF.present
        out.hasCover = true
        out.coverArtwork = coverF.value
    end if
    if updF.present then out.updatedAt = updF.value
    return out
end function

function vlParsePlaylists(data as dynamic) as object
    ' The list envelope {success, playlists}: returns the
    ' summaries, or invalid when the body fails its decode
    ' (one bad element fails the whole list in kotlinx).
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    if not data.DoesExist("playlists") then return out
    arr = data.playlists
    if arr = invalid or rkType(arr) <> "roArray" then return invalid
    for each raw in arr
        s = vlParsePlaylistSummary(raw)
        if s = invalid then return invalid
        out.Push(s)
    end for
    return out
end function

function vlParsePlaylistEntry(raw as dynamic) as object
    ' VideoPlaylistEntry {id null, position null, item_type,
    ' item_id required; title "", subtitle "", artwork null,
    ' duration_s 0.0, parent_id null}.
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    idF = lnIntField(raw, "id")
    posF = lnIntField(raw, "position")
    typeF = lnStrField(raw, "item_type")
    itemF = lnStrField(raw, "item_id")
    titleF = lnStrField(raw, "title")
    subF = lnStrField(raw, "subtitle")
    artF = lnStrField(raw, "artwork")
    durF = lnDoubleField(raw, "duration_s")
    parF = lnStrField(raw, "parent_id")
    if not idF.ok or not posF.ok or not durF.ok then return invalid
    if not typeF.present or not itemF.present then return invalid
    if not titleF.ok or not subF.ok or not artF.ok or not parF.ok then return invalid
    out = {
        hasId: idF.present, id: idF.value,
        hasPosition: posF.present, position: posF.value,
        itemType: typeF.value, itemId: itemF.value,
        title: "", subtitle: "",
        hasArtwork: artF.present, artwork: "",
        durationS: 0.0, hasParent: parF.present, parentId: ""
    }
    if titleF.present then out.title = titleF.value
    if subF.present then out.subtitle = subF.value
    if artF.present then out.artwork = artF.value
    if durF.present then out.durationS = durF.value
    if parF.present then out.parentId = parF.value
    return out
end function

function vlParsePlaylistDetail(data as dynamic) as object
    ' The detail envelope {success, playlist}: the summary
    ' fields plus items. Returns invalid on a failed decode.
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    if not data.DoesExist("playlist") then return invalid
    raw = data.playlist
    base = vlParsePlaylistSummary(raw)
    if base = invalid then return invalid
    base.items = []
    base.itemCount = 0
    if rkType(raw) = "roAssociativeArray" and raw.DoesExist("items") and raw.items <> invalid
        if rkType(raw.items) <> "roArray" then return invalid
        for each eraw in raw.items
            e = vlParsePlaylistEntry(eraw)
            if e = invalid then return invalid
            base.items.Push(e)
        end for
        base.itemCount = base.items.Count()
    end if
    return base
end function

function vlPlaylistRowId(idx as integer) as string
    ' The playlist list's rows, told apart by position
    ' for focus restore.
    return "playlist-" + iplIntStr(idx)
end function

function vlItemRowId(idx as integer) as string
    ' The playlist detail's item rows, told apart by
    ' position for focus restore: after a removal the
    ' focus lands where the removed row was (the item
    ' that slid into its place), clamped to the list.
    return "item-" + iplIntStr(idx)
end function

function vlCountLabel(n as integer) as string
    ' "<N> video" / "<N> videos" (the list row and the detail
    ' header both read the summary/detail count this way).
    if n = 1 then return "1 video"
    return iplIntStr(n) + " videos"
end function

function vlSummaryLine(s as object) as string
    ' The list row's second line: the count, plus the total
    ' duration as a clock when it is positive
    ' (WatchingNowText.clock over total_duration_s).
    line = vlCountLabel(s.itemCount)
    if s.totalDurationS > 0 then line = line + " · " + utWatchClock(s.totalDurationS)
    return line
end function

function vlEntryTitle(e as object) as string
    ' entryToPlayable / the item row: a blank title reads
    ' "Untitled".
    if hmTrim(e.title) = "" then return "Untitled"
    return e.title
end function

function vlEntrySubtitle(e as object) as string
    ' The item row's subtitle: the capitalized item type,
    ' plus " · " + the entry subtitle when non-blank.
    t = e.itemType
    cap = t
    if len(t) > 0 then cap = ucase(left(t, 1)) + mid(t, 2)
    if hmTrim(e.subtitle) <> "" then return cap + " · " + e.subtitle
    return cap
end function

function vlEntryPlayable(e as object, base as string) as object
    ' entryToPlayable: the ActivePlayable the coordinator
    ' receives; streamUrl = api.streamUrl(type, id) and the
    ' duration clamps at 0. In the port's playRequest shape.
    durMs = int(e.durationS * 1000.0)
    if durMs < 0 then durMs = 0
    out = {
        itemType: e.itemType, itemId: e.itemId,
        title: vlEntryTitle(e), subtitle: e.subtitle,
        artwork: "", streamUrl: hmStreamUrl(base, e.itemType, e.itemId),
        resumeMs: 0&, durationMs: durMs * 1&,
        parentId: "", partyId: "", part: "",
        startIntent: "watch", isVideo: true
    }
    if e.hasArtwork then out.artwork = hmResolveArtwork(base, e.artwork)
    if e.hasParent then out.parentId = e.parentId
    return out
end function

function vlPlayRequest(entries as object, startIdx as integer, base as string) as object
    ' coordinator.playVideo(first, rest): the shell's
    ' playRequest AA — the first playable at top level, the
    ' rest under "queue".
    if entries = invalid or startIdx < 0 or startIdx >= entries.Count() then return invalid
    first = vlEntryPlayable(entries[startIdx], base)
    rest = []
    for i = startIdx + 1 to entries.Count() - 1
        rest.Push(vlEntryPlayable(entries[i], base))
    end for
    first.queue = rest
    return first
end function

function vlShuffled(entries as object) as object
    ' items.shuffled() for the Shuffle button: a Fisher-Yates
    ' over a copy, seeded from the clock (Kotlin's shuffled()
    ' uses Random.Default — the ORDER is not contractual,
    ' only that it is a permutation).
    out = []
    for each e in entries
        out.Push(e)
    end for
    n = out.Count()
    if n < 2 then return out
    now = CreateObject("roDateTime")
    seed = now.asSeconds() * 1000& + now.getMilliseconds()
    for i = n - 1 to 1 step -1
        seed = (seed * 1103515245& + 12345&) mod 2147483648&
        ' The multiply wraps past int64 at current epoch
        ' times and can land negative; BrightScript's mod
        ' keeps the dividend's sign, and a negative j indexes
        ' off the array (invalid elements in the shuffle).
        ' Normalize into [0, 2^31) — the remainder's magnitude
        ' is always < 2^31, so the add cannot overflow.
        if seed < 0 then seed = seed + 2147483648&
        j = int(seed mod (i + 1))
        tmp = out[i]
        out[i] = out[j]
        out[j] = tmp
    end for
    return out
end function

function vlCreateBody(name as string) as string
    ' createVideoPlaylist's body: {name, description: "",
    ' items: []} (the client's Json serializes the request
    ' object as built — the trimmed name rides verbatim).
    return "{""name"":" + vxEscapeJsonString(name) + ",""description"":"""",""items"":[]}"
end function

' ------------------------------------------------------------ collection detail (CollectionDetailScreen)
'
' TRANSLATION: VideoBrowseScreens.kt:1076
' (CollectionDetailScreen) at the same base commit. Study:
' docs/pages/collection-detail.md. Android receives the whole
' StudioCollection through the destination; the port routes
' an id and re-fetches, so resolution runs over the port's
' hmParseCollections + hmDecodeCatalog shapes.

function vdCollectionCountLabel(collection as object, resolvedCount as integer) as string
    ' The header pill: "<N> film(s)" for movies, "<N> show(s)"
    ' otherwise — the RESOLVED member count, not the raw
    ' member list's.
    if collection.mediaType = "movie"
        if resolvedCount = 1 then return "1 film"
        return iplIntStr(resolvedCount) + " films"
    end if
    if resolvedCount = 1 then return "1 show"
    return iplIntStr(resolvedCount) + " shows"
end function

function vdCollectionMembers(catalog as object, collection as object, base as string) as object
    ' Resolve the collection's members against the catalog:
    ' movies for a movie collection, shows otherwise; member
    ' order preserved, ids missing from the catalog dropped.
    ' Each result: {id, idStr, title, subtitle, poster} with
    ' the ?w=342 poster endpoint and the year / rating
    ' subtitle the grid card shows.
    out = []
    if catalog = invalid or collection = invalid then return out
    pool = catalog.shows
    isMovie = collection.mediaType = "movie"
    if isMovie then pool = catalog.movies
    byId = {}
    for each item in pool
        byId[hmIdStr(item.id)] = item
    end for
    for each mid in collection.members
        key = hmIdStr(mid)
        for __onceC = 0 to 0
        if not byId.DoesExist(key) then exit for
        item = byId[key]
        subt = ""
        if item.year > 0 then subt = iplIntStr(item.year)
        if item.rating > 0
            star = "★ " + hmFormatRating1(item.rating)
            if subt <> "" then subt = subt + " · " + star else subt = star
        end if
        poster = ""
        if isMovie then poster = hmMoviePosterW(base, item.id, 342) else poster = hmShowPosterW(base, item.id, 342)
        out.Push({ id: item.id, idStr: item.idStr, title: item.title, subtitle: subt, poster: poster })
        end for
    end for
    return out
end function

' ============================================================ cinema detail:
' the fetches the detail page never made — extras, versions, the
' ratings subsystem — plus StarMath and the discovery rail builder.
' Translations of PlayerModels.kt (TitleExtras / TitleVideo /
' TitleReview / ExtraTitle / FranchiseCollection / TitleVersion),
' RatingsModels.kt (TitleRating / ServerScore / Review /
' ReviewsPage), RatingsLogic.kt (StarMath), PlayVersion.kt (the
' version labels) and VideoDiscoveryAndIssues.kt
' (rememberRelatedDiscoveryRails) at Android main dece11d.
' Sentinel conventions match the file's: absent string "",
' absent number -1 / -1.0, absent object invalid, absent
' library id -1 (ExtraTitle.library_id is null on the wire for
' an unowned title). One deliberate leniency: a malformed item
' inside an extras list is skipped, where Android's strict
' decode would fail the whole extras fetch — one bad similar
' title should not cost the page its trailer.

' ------------------------------------------------------------ extras

function vdParseExtraTitle(el as dynamic) as object
    if el = invalid or rkType(el) <> "roAssociativeArray" then return invalid
    title = hmPrimStr(el.title)
    if title = "" then return invalid
    kind = hmPrimStr(el.kind)
    if kind = "" then kind = "movie"
    yearText = ""
    if el.DoesExist("year") and el.year <> invalid
        ys = hmPrimStr(el.year)
        if ys <> "" and ys <> "null" then yearText = ys
    end if
    libId = -1
    lv = hmIntOrInvalid(el.library_id)
    if lv <> invalid then libId = lv
    return { title: title, tmdbId: hmIntOrDef(el.tmdb_id, 0), kind: kind, poster: hmPrimStr(el.poster), yearText: yearText, libraryId: libId }
end function

function vdParseExtraTitles(list as dynamic) as object
    out = []
    if list = invalid or rkType(list) <> "roArray" then return out
    for each el in list
        t = vdParseExtraTitle(el)
        if t <> invalid then out.Push(t)
    end for
    return out
end function

function vdEmptyExtras() as object
    return { hasTrailer: false, trailerKey: "", trailerName: "", videos: [], reviews: [], keywords: [], recommendations: [], similar: [], hasCollection: false, collection: { id: 0, name: "", poster: "", items: [] } }
end function

function vdParseTitleExtras(data as dynamic) as object
    out = vdEmptyExtras()
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if data.DoesExist("trailer") and data.trailer <> invalid and rkType(data.trailer) = "roAssociativeArray"
        tk = hmPrimStr(data.trailer.key)
        if tk <> ""
            out.hasTrailer = true
            out.trailerKey = tk
            out.trailerName = hmPrimStr(data.trailer.name)
        end if
    end if
    if data.DoesExist("videos") and rkType(data.videos) = "roArray"
        for each vel in data.videos
            if rkType(vel) = "roAssociativeArray"
                vk = hmPrimStr(vel.key)
                if vk <> "" then out.videos.Push({ key: vk, name: hmPrimStr(vel.name), vtype: hmPrimStr(vel.type) })
            end if
        end for
    end if
    if data.DoesExist("reviews") and rkType(data.reviews) = "roArray"
        for each rel in data.reviews
            rv = vdParseTitleReview(rel)
            if rv <> invalid then out.reviews.Push(rv)
        end for
    end if
    ' the older single-review field, used when the list is empty
    if out.reviews.Count() = 0 and data.DoesExist("review") and data.review <> invalid
        rv = vdParseTitleReview(data.review)
        if rv <> invalid then out.reviews.Push(rv)
    end if
    if data.DoesExist("keywords") and rkType(data.keywords) = "roArray"
        for each kw in data.keywords
            ks = hmPrimStr(kw)
            if ks <> "" then out.keywords.Push(ks)
        end for
    end if
    out.recommendations = vdParseExtraTitles(data.recommendations)
    out.similar = vdParseExtraTitles(data.similar)
    if data.DoesExist("collection") and data.collection <> invalid and rkType(data.collection) = "roAssociativeArray"
        col = data.collection
        out.hasCollection = true
        out.collection = { id: hmIntOrDef(col.id, 0), name: hmPrimStr(col.name), poster: hmPrimStr(col.poster), items: vdParseExtraTitles(col.items) }
    end if
    return out
end function

function vdParseTitleReview(el as dynamic) as object
    if el = invalid or rkType(el) <> "roAssociativeArray" then return invalid
    author = hmPrimStr(el.author)
    if author = "" then author = "Anonymous"
    rating = -1.0
    rv = hmFloatOrInvalid(el.rating)
    if rv <> invalid then rating = rv
    return { author: author, content: hmPrimStr(el.content), rating: rating, created: hmPrimStr(el.created), avatar: hmPrimStr(el.avatar) }
end function

' The Trailers & Extras type line (TvDetailParts'
' videoTypeLabel): "Behind the Scenes" reads "Behind the
' scenes"; an absent type reads "Video".
function vdVideoTypeLabel(vtype as string) as string
    if vtype = "Behind the Scenes" then return "Behind the scenes"
    if vtype = "" then return "Video"
    return vtype
end function

' The More Like This list (TvCinemaDetailScreens):
' recommendations + similar, first wins per tmdb id, max 18.
function vdSimilarList(extras as object) as object
    out = []
    if extras = invalid then return out
    seen = {}
    for each t in extras.recommendations
        key = iplIntStr(t.tmdbId)
        if not seen.DoesExist(key)
            seen[key] = true
            out.Push(t)
        end if
    end for
    for each t in extras.similar
        key = iplIntStr(t.tmdbId)
        if not seen.DoesExist(key)
            seen[key] = true
            out.Push(t)
        end if
    end for
    if out.Count() > 18
        trimmed = []
        for i = 0 to 17
            trimmed.Push(out[i])
        end for
        out = trimmed
    end if
    return out
end function

' ------------------------------------------------------------ versions

function vdParseTitleVersions(data as dynamic) as object
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("versions") or rkType(data.versions) <> "roArray" then return out
    for each vel in data.versions
        if rkType(vel) = "roAssociativeArray"
            sizeBytes = -1.0
            sv = hmFloatOrInvalid(vel.size_bytes)
            if sv <> invalid then sizeBytes = sv
            channels = -1.0
            cv = hmFloatOrInvalid(vel.audio_channels)
            if cv <> invalid then channels = cv
            out.Push({
                itemId: hmIntOrDef(vel.item_id, 0), fileId: hmIntOrDef(vel.file_id, 0),
                height: hmIntOrDef(vel.height, -1), resolution: hmPrimStr(vel.resolution),
                videoCodec: hmPrimStr(vel.video_codec), audioCodec: hmPrimStr(vel.audio_codec),
                dynamicRange: hmPrimStr(vel.dynamic_range), audioChannels: channels,
                atmos: hmBoolStrict(vel.atmos), edition: hmPrimStr(vel.edition),
                sizeBytes: sizeBytes, library: hmPrimStr(vel.library), fileName: hmPrimStr(vel.file_name)
                })
        end if
    end for
    return out
end function

function vdPrettyRange(r as string) as string
    lr = lcase(r)
    if lr = "dv" or lr = "dolby vision" or lr = "dovi" then return "Dolby Vision"
    if lr = "hdr10+" or lr = "hdr10plus" then return "HDR10+"
    if lr = "hdr" or lr = "hdr10" then return "HDR10"
    if lr = "hlg" then return "HLG"
    return ucase(r)
end function

function vdVersionAudioWords(v as object) as string
    layout = ""
    if v.audioChannels >= 0
        ch = int(v.audioChannels)
        if ch = 8 then layout = "7.1"
        if ch = 6 then layout = "5.1"
        if ch = 2 then layout = "Stereo"
        if ch = 1 then layout = "Mono"
        if layout = "" then layout = iplIntStr(ch) + "ch"
    end if
    codec = ucase(v.audioCodec)
    if v.atmos
        if layout <> "" then return "Atmos " + layout
        return "Atmos"
    end if
    if layout <> "" and codec <> "" then return codec + " " + layout
    if layout <> "" then return layout
    return codec
end function

' "4K · Dolby Vision · Atmos 7.1" (PlayVersion.versionHeadline)
function vdVersionHeadline(v as object) as string
    parts = []
    if v.height >= 2000
        parts.Push("4K")
    else if v.height > 0
        parts.Push(iplIntStr(v.height) + "p")
    else if v.resolution <> ""
        parts.Push(v.resolution)
    end if
    dr = v.dynamicRange
    if dr <> "" and lcase(dr) <> "sdr" then parts.Push(vdPrettyRange(dr))
    aw = vdVersionAudioWords(v)
    if aw <> "" then parts.Push(aw)
    if v.videoCodec <> "" then parts.Push(ucase(v.videoCodec))
    return hmJoinParts(parts, "  ·  ")
end function

' "4K Movies · 58.2 GB · Extended Edition"
' (PlayVersion.versionDetail; the file name when nothing else)
function vdVersionDetail(v as object) as string
    parts = []
    if v.library <> "" then parts.Push(v.library)
    if v.sizeBytes > 0
        gb = v.sizeBytes / 1000000000.0
        parts.Push(hmFormatRating1(gb) + " GB")
    end if
    if v.edition <> "" then parts.Push(v.edition)
    out = hmJoinParts(parts, "  ·  ")
    if out = "" then out = v.fileName
    return out
end function

' ------------------------------------------------------------ ratings

function vdParseServerScore(el as dynamic) as object
    out = { average: -1.0, count: 0, distribution: {} }
    if el = invalid or rkType(el) <> "roAssociativeArray" then return out
    av = hmFloatOrInvalid(el.average)
    if av <> invalid then out.average = av
    out.count = hmIntOrDef(el.count, 0)
    if el.DoesExist("distribution") and rkType(el.distribution) = "roAssociativeArray"
        for each k in el.distribution
            out.distribution[k] = hmIntOrDef(el.distribution[k], 0)
        end for
    end if
    return out
end function

function vdParseRateCan(el as dynamic) as object
    out = { rate: false, review: false, words: false, moderate: false }
    if el = invalid or rkType(el) <> "roAssociativeArray" then return out
    out.rate = hmBoolStrict(el.rate)
    out.review = hmBoolStrict(el.review)
    out.words = hmBoolStrict(el.words)
    out.moderate = hmBoolStrict(el.moderate)
    return out
end function

' GET /api/player/ratings/{kind}/{id} (RatingsApiClient's
' TitleRating): my stars (-1.0 = none), the server score, the
' review count, and what this profile may do.
function vdParseTitleRating(data as dynamic) as object
    out = { hasRating: false, rating: -1.0, server: vdParseServerScore(invalid), reviews: 0, can: vdParseRateCan(invalid) }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    rv = hmFloatOrInvalid(data.rating)
    if rv <> invalid
        out.hasRating = true
        out.rating = rv
    end if
    out.server = vdParseServerScore(data.server)
    out.reviews = hmIntOrDef(data.reviews, 0)
    out.can = vdParseRateCan(data.can)
    return out
end function

function vdParseReviewProfile(el as dynamic) as object
    out = { name: "", avatarColor: "", avatarUrl: "" }
    if el = invalid or rkType(el) <> "roAssociativeArray" then return out
    out.name = hmPrimStr(el.name)
    out.avatarColor = hmPrimStr(el.avatar_color)
    out.avatarUrl = hmPrimStr(el.avatar_url)
    return out
end function

function vdParseReviewReply(el as dynamic) as object
    if el = invalid or rkType(el) <> "roAssociativeArray" then return invalid
    createdAt = -1.0
    cv = hmFloatOrInvalid(el.created_at)
    if cv <> invalid then createdAt = cv
    prof = vdParseReviewProfile(el.profile)
    return { id: hmPrimStr(el.id), profileId: hmIntOrDef(el.profile_id, 0), profileName: prof.name, avatarColor: prof.avatarColor, avatarUrl: prof.avatarUrl, body: hmPrimStr(el.body), mine: hmBoolStrict(el.mine), createdAt: createdAt }
end function

function vdParseServerReview(el as dynamic) as object
    if el = invalid or rkType(el) <> "roAssociativeArray" then return invalid
    rating = -1.0
    rv = hmFloatOrInvalid(el.rating)
    if rv <> invalid then rating = rv
    createdAt = -1.0
    cv = hmFloatOrInvalid(el.created_at)
    if cv <> invalid then createdAt = cv
    editedAt = -1.0
    ev = hmFloatOrInvalid(el.edited_at)
    if ev <> invalid then editedAt = ev
    prof = vdParseReviewProfile(el.profile)
    replies = []
    if el.DoesExist("replies") and rkType(el.replies) = "roArray"
        for each rel in el.replies
            rp = vdParseReviewReply(rel)
            if rp <> invalid then replies.Push(rp)
        end for
    end if
    helpful = 0
    hv = hmIntOrInvalid(el.helpful)
    if hv <> invalid then helpful = hv
    return {
        id: hmPrimStr(el.id), profileId: hmIntOrDef(el.profile_id, 0),
        profileName: prof.name, avatarColor: prof.avatarColor, avatarUrl: prof.avatarUrl,
        body: hmPrimStr(el.body), spoiler: hmBoolStrict(el.spoiler), shared: hmBoolStrict(el.shared),
        mine: hmBoolStrict(el.mine), createdAt: createdAt, editedAt: editedAt,
        rating: rating, helpful: helpful, myHelpful: hmBoolStrict(el.my_helpful),
        friend: hmBoolStrict(el.friend), replies: replies
        }
end function

' GET /api/player/reviews/{kind}/{id}?sort=... (ReviewsPage)
function vdParseReviewsPage(data as dynamic) as object
    out = { mine: invalid, reviews: [], total: 0, hasRating: false, rating: -1.0, server: vdParseServerScore(invalid), can: vdParseRateCan(invalid) }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if data.DoesExist("mine") and data.mine <> invalid
        out.mine = vdParseServerReview(data.mine)
    end if
    if data.DoesExist("reviews") and rkType(data.reviews) = "roArray"
        for each rel in data.reviews
            rv = vdParseServerReview(rel)
            if rv <> invalid then out.reviews.Push(rv)
        end for
    end if
    out.total = hmIntOrDef(data.total, 0)
    rv2 = hmFloatOrInvalid(data.rating)
    if rv2 <> invalid
        out.hasRating = true
        out.rating = rv2
    end if
    out.server = vdParseServerScore(data.server)
    out.can = vdParseRateCan(data.can)
    return out
end function

' ReviewPowers.showSection: the guest with nothing to read
' gets no section at all.
function vdShowReviewsSection(page as object) as boolean
    if page = invalid then return false
    empty = page.reviews.Count() = 0 and page.mine = invalid and page.server.count <= 0
    return not (empty and not page.can.review)
end function

' ------------------------------------------------------------ StarMath
' RatingsLogic.kt's StarMath, function for function. The star
' glyph Android draws as text cannot ride the port's Roboto
' subset (no U+2605), so the words here carry the number only
' and the screens draw the star icon beside them — the Rate
' button does the same on Android (its label strips the star,
' the icon carries it).

function vdStarHalves() as object
    return ["0.5", "1", "1.5", "2", "2.5", "3", "3.5", "4", "4.5", "5"]
end function

' how full star i (0 to 4) is for value: 0, 0.5 or 1
function vdStarFill(value as float, i as integer) as float
    f = value - i
    if f < 0.0 then f = 0.0
    if f > 1.0 then f = 1.0
    return f
end function

' keep a server value on the half-star grid
function vdStarSnap(v as float) as float
    if v <= 0.0 then return -1.0
    n = int(v * 2 + 0.5)
    if n < 1 then n = 1
    if n > 10 then n = 10
    return n / 2.0
end function

' "4.3" from the server average, "" when nobody rated it
function vdStarAverageText(server as object) as string
    if server = invalid or server.count <= 0 or server.average < 0 then return ""
    return hmFormatRating1(server.average)
end function

' the Rate button's word beside its star icon: "Rate", or
' the rating itself ("4½", "4") once rated (StarMath's
' buttonLabel minus the star glyph — see the note above)
function vdRateButtonText(hasRating as boolean, rating as float) as string
    if not hasRating or rating <= 0.0 then return "Rate"
    whole = int(rating)
    out = ""
    if whole > 0 then out = iplIntStr(whole)
    if rating - whole <> 0.0 then out = out + "½"
    return out
end function

' "4.5" / "4" / "" (StarMath.text)
function vdStarText(hasRating as boolean, rating as float) as string
    if not hasRating or rating <= 0.0 then return ""
    if rating - int(rating) = 0.0 then return iplIntStr(int(rating))
    return hmFormatRating1(rating)
end function

' "12 ratings" / "1 rating" (StarMath.ratingsCount)
function vdRatingsCountText(n as integer) as string
    if n = 1 then return "1 rating"
    return iplIntStr(n) + " ratings"
end function

function vdStarCounts(distribution as object) as object
    out = []
    for each k in vdStarHalves()
        c = 0
        if distribution <> invalid and distribution.DoesExist(k) then c = distribution[k]
        out.Push(c)
    end for
    return out
end function

' each half star's bar as a share of the biggest, 0 to 100
function vdStarBarHeights(distribution as object) as object
    counts = vdStarCounts(distribution)
    most = 0
    for each c in counts
        if c > most then most = c
    end for
    out = []
    for each c in counts
        if most > 0 then out.Push(int(c / most * 100 + 0.5)) else out.Push(0)
    end for
    return out
end function

' "½" / "4" / "4½" for a distribution key (StarMath.halfStars
' minus the star glyph — see the note above)
function vdHalfStarsText(key as string) as string
    v = val(key)
    whole = int(v)
    out = ""
    if whole > 0 then out = iplIntStr(whole)
    if v - whole <> 0.0 then out = out + "½"
    return out
end function

' "12 people gave 4½" (StarMath.gaveWords)
function vdGaveWords(n as integer, key as string) as string
    who = "Nobody"
    if n = 1 then who = "1 person"
    if n > 1 then who = iplIntStr(n) + " people"
    return who + " gave " + vdHalfStarsText(key)
end function

' the chart's caption: the picked bar's words, else the
' resting ones (StarMath.caption / restingWords)
function vdStarCaption(distribution as object, picked as integer) as string
    halves = vdStarHalves()
    if picked >= 0 and picked < halves.Count()
        c = 0
        if distribution <> invalid and distribution.DoesExist(halves[picked]) then c = distribution[halves[picked]]
        return vdGaveWords(c, halves[picked])
    end if
    counts = vdStarCounts(distribution)
    total = 0
    most = 0
    for each c in counts
        total = total + c
        if c > most then most = c
    end for
    if total <= 0 then return ""
    tops = 0
    topIdx = -1
    firstUsed = -1
    lastUsed = -1
    for i = 0 to counts.Count() - 1
        if counts[i] = most
            tops = tops + 1
            topIdx = i
        end if
        if counts[i] > 0
            if firstUsed < 0 then firstUsed = i
            lastUsed = i
        end if
    end for
    if total = 1 then return vdGaveWords(1, halves[topIdx])
    if tops = 1 then return "Most gave " + vdHalfStarsText(halves[topIdx])
    return "From " + vdHalfStarsText(halves[firstUsed]) + " to " + vdHalfStarsText(halves[lastUsed])
end function

' a review's stars out of 5 (DetailPresentation.reviewStars:
' the tmdb score out of 10, shown out of 5)
function vdReviewStarsText(rating as float) as string
    if rating <= 0 then return ""
    return hmFormatRating1(rating / 2.0)
end function

' Social.kt's ageOf: "just now", "3h ago", "Oct 12". The
' params are Double: an epoch in a Float loses whole minutes
' to the 32-bit grid.
function vdAgeText(epochSeconds as double, nowSeconds as double) as string
    ago = nowSeconds - epochSeconds
    if ago < 0 then ago = 0
    if ago < 60 then return "just now"
    if ago < 3600 then return iplIntStr(int(ago / 60)) + "m ago"
    if ago < 86400 then return iplIntStr(int(ago / 3600)) + "h ago"
    if ago < 86400 * 7 then return iplIntStr(int(ago / 86400)) + "d ago"
    ' "MMM d" in UTC, computed arithmetically (civil-from-days)
    ' so the function stays pure: no roDateTime in the harness.
    days = int(epochSeconds / 86400)
    z = days + 719468
    era = z \ 146097
    if z < 0 then era = (z - 146096) \ 146097
    doe = z - era * 146097
    yoe = (doe - doe \ 1460 + doe \ 36524 - doe \ 146096) \ 365
    doy = doe - (365 * yoe + yoe \ 4 - yoe \ 100)
    mp = (5 * doy + 2) \ 153
    dy = doy - (153 * mp + 2) \ 5 + 1
    mo = mp + 3
    if mp >= 10 then mo = mp - 9
    months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    return months[mo - 1] + " " + iplIntStr(dy)
end function

' ------------------------------------------------------------ rating writes

' RatingsApiClient.setRating's body: {"rating": stars}, with
' 0 clearing the rating.
function vdSetRatingBody(hasRating as boolean, rating as float) as string
    v = "0"
    if hasRating then v = vdStarText(true, rating)
    return "{""rating"":" + v + "}"
end function

' RatingsApiClient.saveReview's body for a detail-page
' target (RateTarget carries no meta there): rating always,
' body only when the profile may write words (null drops the
' words server-side), spoiler + shared always.
function vdSaveReviewBody(hasRating as boolean, rating as float, bodyText as string, canWords as boolean, spoiler as boolean, shared as boolean) as string
    out = "{""rating"":" + vdStarText(hasRating, rating)
    if canWords
        out = out + ",""body"":" + vxEscapeJsonString(bodyText)
    else
        out = out + ",""body"":null"
    end if
    if spoiler then out = out + ",""spoiler"":true" else out = out + ",""spoiler"":false"
    if shared then out = out + ",""shared"":true}" else out = out + ",""shared"":false}"
    return out
end function

' ------------------------------------------------------------ discovery rails
' rememberRelatedDiscoveryRails (VideoDiscoveryAndIssues.kt):
' the rails a detail page builds from data it already holds —
' the catalog, the collections list, and up to three people's
' filmographies. A rail card: {key, kind, libraryId (-1 =
' unowned), tmdbId, title, subtitle, artwork}. The detail
' page renders only the owned cards and only rails that keep
' at least two (vdOwnedDiscoveryRails).

' The featured people: the first lead crew member with a
' tmdb id ("More from"), then the top cast ("More with"),
' three at most. leadCrew is the wrapper's filter — the
' movie page passes Directors, the show page Creators
' (MoviesAndTvScreens) — so the filter rides in as jobWord.
function vdFeaturedPeople(detail as object, jobWord as string) as object
    out = []
    if detail = invalid then return out
    seen = {}
    for each c in detail.crew
        if c.job = jobWord and c.tmdbId > 0
            seen[iplIntStr(c.tmdbId)] = true
            out.Push({ tmdbId: c.tmdbId, name: c.name, railTitle: "More from " + c.name })
            exit for
        end if
    end for
    for each c in detail.cast
        if out.Count() >= 3 then exit for
        if c.tmdbId > 0 and not seen.DoesExist(iplIntStr(c.tmdbId))
            seen[iplIntStr(c.tmdbId)] = true
            out.Push({ tmdbId: c.tmdbId, name: c.name, railTitle: "More with " + c.name })
        end if
    end for
    return out
end function

' "Self", "Himself - Guest", "Herself (archive footage)": a
' talk-show or news spot, not a role (DetailPresentation.
' isSelfCredit — the regex ^(self|himself|herself|themselves|
' themself)\b as prefix + word-boundary checks).
function vdIsSelfCredit(role as string) as boolean
    r = lcase(hmTrim(role))
    if r = "" then return false
    for each w in ["self", "himself", "herself", "themselves", "themself"]
        if left(r, len(w)) = w
            rest = mid(r, len(w) + 1, 1)
            if rest = "" or rest = " " or rest = "-" or rest = "(" or rest = "," or rest = "." then return true
        end if
    end for
    return false
end function

' sameTitleOnce: drop this title itself, then one card per
' tmdb id (an id-less card keeps its own key).
function vdSameTitleOnce(cards as object, selfTmdbId as integer) as object
    out = []
    seen = {}
    for each c in cards
        if selfTmdbId <= 0 or c.tmdbId <> selfTmdbId
            key = c.key
            if c.tmdbId > 0 then key = c.kind + ":" + iplIntStr(c.tmdbId)
            if not seen.DoesExist(key)
                seen[key] = true
                out.Push(c)
            end if
        end if
    end for
    return out
end function

function vdDiscoveryCard(key as string, kind as string, libraryId as integer, tmdbId as integer, title as string, subtitle as string, artwork as string) as object
    return { key: key, kind: kind, libraryId: libraryId, tmdbId: tmdbId, title: title, subtitle: subtitle, artwork: artwork }
end function

' The rail builder. catalog is hmDecodeCatalog's output (or
' invalid), collections hmParseCollections', people an AA
' keyed by tmdb id string holding vpParsePerson output (or
' invalid per person), extrasCollection the extras payload's
' collection (or invalid; shows pass invalid, as Android's
' show wrapper passes null).
function vdDiscoveryRails(kind as string, selfId as integer, detail as object, extrasCollection as object, catalog as object, collections as object, people as object, base as string) as object
    built = []
    if detail = invalid then return built
    movies = []
    shows = []
    if catalog <> invalid
        movies = catalog.movies
        shows = catalog.shows
    end if
    movieById = {}
    showById = {}
    ownedMovieByTmdb = {}
    ownedShowByTmdb = {}
    for each mv in movies
        movieById[hmIdStr(mv.id)] = mv
        if mv.tmdbId > 0 then ownedMovieByTmdb[iplIntStr(mv.tmdbId)] = mv.id
    end for
    for each sh in shows
        showById[hmIdStr(sh.id)] = sh
        if sh.tmdbId > 0 then ownedShowByTmdb[iplIntStr(sh.tmdbId)] = sh.id
    end for
    selfTmdbId = 0
    if kind = "movie"
        if movieById.DoesExist(hmIdStr(selfId)) then selfTmdbId = movieById[hmIdStr(selfId)].tmdbId
    else
        if showById.DoesExist(hmIdStr(selfId)) then selfTmdbId = showById[hmIdStr(selfId)].tmdbId
    end if

    ' 1. the TMDB franchise collection (movies)
    if extrasCollection <> invalid and hmTrim(extrasCollection.name) <> ""
        fname = hmTrim(extrasCollection.name)
        wrapped = []
        wi = 0
        for each t in extrasCollection.items
            if t.tmdbId <> selfTmdbId
                yk = t.yearText
                if yk = "" then yk = "9999"
                wrapped.Push({ s: yk, idx: wi, item: t })
                wi = wi + 1
            end if
        end for
        wrapped = vdStableSort(wrapped, "strkey", {})
        fItems = []
        have = 0
        for each wr in wrapped
            t = wr.item
            libId = t.libraryId
            if libId < 0
                if ownedMovieByTmdb.DoesExist(iplIntStr(t.tmdbId)) then libId = ownedMovieByTmdb[iplIntStr(t.tmdbId)]
            end if
            ckind = "movie"
            if t.kind = "show" or t.kind = "tv" then ckind = "show"
            art = ""
            if libId >= 0 then art = hmMoviePosterW(base, libId, 500) else art = hmResolveArtwork(base, t.poster)
            if libId >= 0 then have = have + 1
            fItems.Push(vdDiscoveryCard("fr-" + ckind + "-" + iplIntStr(t.tmdbId), ckind, libId, t.tmdbId, t.title, t.yearText, art))
        end for
        if fItems.Count() > 0
            built.Push({ key: "franchise-" + iplIntStr(extrasCollection.id), title: fname + " · " + iplIntStr(have) + " of " + iplIntStr(fItems.Count()) + " more", items: fItems })
        end if
    end if

    ' 2. the studio collections containing this title
    skipName = ""
    if extrasCollection <> invalid then skipName = lcase(hmTrim(extrasCollection.name))
    if collections <> invalid
        for each col in collections
            if col.mediaType = kind and vdIntInList(col.members, selfId)
                if skipName = "" or lcase(hmTrim(col.name)) <> skipName
                    cards = []
                    for each mid_ in col.members
                        if mid_ <> selfId
                            if kind = "movie"
                                if movieById.DoesExist(hmIdStr(mid_))
                                    mv = movieById[hmIdStr(mid_)]
                                    sub_ = ""
                                    if mv.year > 0 then sub_ = iplIntStr(mv.year)
                                    cards.Push(vdDiscoveryCard("col-" + iplIntStr(col.id) + "-m-" + iplIntStr(mv.id), "movie", mv.id, mv.tmdbId, mv.title, sub_, hmMoviePosterW(base, mv.id, 500)))
                                end if
                            else
                                if showById.DoesExist(hmIdStr(mid_))
                                    sh = showById[hmIdStr(mid_)]
                                    sub_ = ""
                                    if sh.year > 0 then sub_ = iplIntStr(sh.year)
                                    cards.Push(vdDiscoveryCard("col-" + iplIntStr(col.id) + "-s-" + iplIntStr(sh.id), "show", sh.id, sh.tmdbId, sh.title, sub_, hmShowPosterW(base, sh.id, 500)))
                                end if
                            end if
                        end if
                    end for
                    cards = vdSameTitleOnce(cards, selfTmdbId)
                    if cards.Count() > 20
                        trimmed = []
                        for i = 0 to 19
                            trimmed.Push(cards[i])
                        end for
                        cards = trimmed
                    end if
                    if cards.Count() > 0
                        built.Push({ key: "studio-col-" + iplIntStr(col.id), title: "In " + col.name, items: cards })
                    end if
                end if
            end if
        end for
    end if

    ' 3. more from the featured people (owned titles only)
    jobWord = "Director"
    if kind = "show" then jobWord = "Creator"
    featured = vdFeaturedPeople(detail, jobWord)
    for each ref in featured
        person = invalid
        if people <> invalid and people.DoesExist(iplIntStr(ref.tmdbId)) then person = people[iplIntStr(ref.tmdbId)]
        if person <> invalid
            cards = []
            seenKeys = {}
            for each c in person.credits
                if not vdIsSelfCredit(c.role)
                    ckind = "movie"
                    if c.kind = "show" or c.kind = "tv" then ckind = "show"
                    libId = c.libraryId
                    if libId < 0
                        if ckind = "movie"
                            if ownedMovieByTmdb.DoesExist(iplIntStr(c.tmdbId)) then libId = ownedMovieByTmdb[iplIntStr(c.tmdbId)]
                        else
                            if ownedShowByTmdb.DoesExist(iplIntStr(c.tmdbId)) then libId = ownedShowByTmdb[iplIntStr(c.tmdbId)]
                        end if
                    end if
                    if libId >= 0
                        isSelf = (ckind = kind and (libId = selfId or (selfTmdbId > 0 and c.tmdbId = selfTmdbId)))
                        if not isSelf
                            dkey = ckind + ":"
                            if c.tmdbId > 0 then dkey = dkey + iplIntStr(c.tmdbId) else dkey = dkey + "lib" + iplIntStr(libId)
                            if not seenKeys.DoesExist(dkey)
                                seenKeys[dkey] = true
                                art = ""
                                if ckind = "movie" then art = hmMoviePosterW(base, libId, 500) else art = hmShowPosterW(base, libId, 500)
                                sub_ = c.yearText
                                if sub_ = "" then sub_ = c.role
                                cards.Push(vdDiscoveryCard("p-" + iplIntStr(ref.tmdbId) + "-" + dkey, ckind, libId, c.tmdbId, c.title, sub_, art))
                            end if
                        end if
                    end if
                end if
            end for
            if cards.Count() > 18
                trimmed = []
                for i = 0 to 17
                    trimmed.Push(cards[i])
                end for
                cards = trimmed
            end if
            if cards.Count() > 0
                built.Push({ key: "person-rail-" + iplIntStr(ref.tmdbId), title: ref.railTitle, items: cards })
            end if
        end if
    end for

    ' 4. more from the studio (movies) / on the network (shows)
    makerLabel = ""
    if kind = "movie" then makerLabel = hmTrim(detail.studio) else makerLabel = hmTrim(detail.network)
    if makerLabel <> ""
        needle = lcase(makerLabel)
        pool = movies
        if kind = "show" then pool = shows
        wrapped = []
        wi = 0
        seenTmdb = {}
        for each item in pool
            itemMaker = ""
            if kind = "movie" then itemMaker = hmTrim(item.studio) else itemMaker = hmTrim(item.network)
            if item.id <> selfId and (selfTmdbId <= 0 or item.tmdbId <> selfTmdbId) and lcase(itemMaker) = needle
                dkey = iplIntStr(item.tmdbId)
                if item.tmdbId <= 0 then dkey = "-" + iplIntStr(item.id)
                if not seenTmdb.DoesExist(dkey)
                    seenTmdb[dkey] = true
                    rscore = item.rating
                    if rscore < 0 then rscore = 0.0
                    wrapped.Push({ score: rscore, year: item.year, idx: wi, item: item })
                    wi = wi + 1
                end if
            end if
        end for
        wrapped = vdStableSort(wrapped, "maker", {})
        matches = []
        for each wr in wrapped
            item = wr.item
            sub_ = ""
            if item.year > 0 then sub_ = iplIntStr(item.year)
            art = ""
            key = ""
            if kind = "movie"
                art = hmMoviePosterW(base, item.id, 500)
                key = "studio-m-" + iplIntStr(item.id)
            else
                art = hmShowPosterW(base, item.id, 500)
                key = "network-s-" + iplIntStr(item.id)
            end if
            matches.Push(vdDiscoveryCard(key, kind, item.id, item.tmdbId, item.title, sub_, art))
            if matches.Count() >= 18 then exit for
        end for
        if matches.Count() >= 2
            railTitle = "More from " + makerLabel
            railKey = "maker-studio"
            if kind = "show"
                railTitle = "More on " + makerLabel
                railKey = "maker-network"
            end if
            built.Push({ key: railKey, title: railTitle, items: matches })
        end if
    end if
    return built
end function

function vdIntInList(list as object, v as integer) as boolean
    if list = invalid then return false
    for each el in list
        if el = v then return true
    end for
    return false
end function

' The detail page's cut of the rails: owned cards only, and
' a rail survives only with at least two of them
' (TvCinemaDetailScreens' ownedDiscoveryRails).
function vdOwnedDiscoveryRails(rails as object) as object
    out = []
    if rails = invalid then return out
    for each rail in rails
        owned = []
        for each item in rail.items
            if item.libraryId >= 0 then owned.Push(item)
        end for
        if owned.Count() >= 2 then out.Push({ key: rail.key, title: rail.title, items: owned })
    end for
    return out
end function

' ------------------------------------------------------------ detail More flows
'
' The pure logic under DetailScreen's five More-sheet
' flows (AddToVideoPlaylistSheet, ItemInfoSheet,
' ReportIssueDialog), translated at the same base
' commit as the header. The sheets themselves live in
' DetailScreen.brs; the send-to-a-phone sheet's logic
' is downloadlogic.brs (dl*) and the share sheet's is
' sharelogic.brs (sh*).

' OfflineMigration.relativeArtwork (OfflineMigration.kt:
' 135): the server-relative form of an artwork URL —
' trimmed; blank reads ""; an http URL keeps only what
' follows its first "/api/"; anything else rides as-is.
' The menu hands this to playlist entries and download
' targets (MediaContextMenu's relativeArt(item.artworkUrl)).
function vdRelativeArt(url as dynamic) as string
    if url = invalid or rkType(url) <> "String" then return ""
    raw = hmTrim(url)
    if raw = "" then return ""
    if left(lcase(raw), 4) = "http"
        at = instr(1, raw, "/api/")
        if at > 1 then return mid(raw, at)
    end if
    return raw
end function

' A Double the way kotlinx.serialization writes it:
' integral values keep their ".0", the rest ride the
' shortest decimal Str() gives back.
function vdJsonDouble(x as float) as string
    if x = int(x) and x < 2147483647.0 and x > -2147483647.0
        return iplIntStr(int(x)) + ".0"
    end if
    s = Str(x).Trim()
    if instr(1, s, ".") = 0 and instr(1, s, "e") = 0 and instr(1, s, "E") = 0 then s = s + ".0"
    return s
end function

' VideoPlaylistEntry's JSON (PlayerModels.kt:3041), in
' the data class's field order, with the client's
' encodeDefaults + explicit nulls: a menu-built entry
' carries no id / position, and its artwork / parent
' ride as null when absent. e: {itemType, itemId,
' title, subtitle, hasArtwork, artwork, durationS,
' hasParent, parentId}.
function vdPlaylistEntryJson(e as object) as string
    out = "{""id"":null,""position"":null"
    out = out + ",""item_type"":" + vxEscapeJsonString(e.itemType)
    out = out + ",""item_id"":" + vxEscapeJsonString(e.itemId)
    out = out + ",""title"":" + vxEscapeJsonString(e.title)
    out = out + ",""subtitle"":" + vxEscapeJsonString(e.subtitle)
    if e.hasArtwork
        out = out + ",""artwork"":" + vxEscapeJsonString(e.artwork)
    else
        out = out + ",""artwork"":null"
    end if
    out = out + ",""duration_s"":" + vdJsonDouble(e.durationS)
    if e.hasParent
        out = out + ",""parent_id"":" + vxEscapeJsonString(e.parentId)
    else
        out = out + ",""parent_id"":null"
    end if
    return out + "}"
end function

' createVideoPlaylist(name, "", listOf(entry))'s body
' (AddToVideoPlaylistSheet's create path): vlCreateBody
' with the item riding along.
function vdCreatePlaylistWithItemBody(name as string, entryJson as string) as string
    return "{""name"":" + vxEscapeJsonString(name) + ",""description"":"""",""items"":[" + entryJson + "]}"
end function

' ------------------------------------------------------------ ItemInfoSheet's data

' ItemInfoApiClient.fetchInfo's parse (ItemInfo.kt's
' ItemInfoParser.parse): the response is the info object
' itself or wrapped in {"success":true,"info":{...}};
' the root is the info object when it is one, else the
' outer object, and ANY JSON object decodes (an object
' with no sections reads as the sheet's "no details
' yet" state, not an error); rows with blank values
' drop, and sections left with no rows drop.
' -> {present, title, subtitle, hasArtwork, artwork,
' sections: [{title, rows: [{label, value, mono,
' copy}]}]}; present=false only when the body is not
' a JSON object at all.
function vdInfoParse(data as dynamic) as object
    out = { present: false, title: "", subtitle: "", hasArtwork: false, artwork: "", sections: [] }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    info = data
    if data.DoesExist("info") and rkType(data.info) = "roAssociativeArray" then info = data.info
    out.present = true
    out.title = hmPrimStr(info.title)
    out.subtitle = hmStrOrNull(info.subtitle)
    art = hmStrOrNull(info.artwork)
    if art <> ""
        out.hasArtwork = true
        out.artwork = art
    end if
    if rkType(info.sections) = "roArray"
        for each sraw in info.sections
            if rkType(sraw) = "roAssociativeArray"
                sec = { title: hmPrimStr(sraw.title), rows: [] }
                if rkType(sraw.rows) = "roArray"
                    for each rraw in sraw.rows
                        if rkType(rraw) = "roAssociativeArray"
                            v = hmPrimStr(rraw.value)
                            if hmTrim(v) <> ""
                                sec.rows.Push({ label: hmPrimStr(rraw.label), value: v, mono: hmBoolOrDef(rraw.mono, false), copy: hmBoolOrDef(rraw.copy, false) })
                            end if
                        end if
                    end for
                end if
                if sec.rows.Count() > 0 then out.sections.Push(sec)
            end if
        end for
    end if
    return out
end function

' ItemInfoResponse.message(code, body) (ItemInfo.kt's
' companion): the body's "message" wins; then the
' per-code words; then a body "error" that reads like
' a sentence (it contains a space); then the generic.
' (The DeviceRevoked case never reaches here: the
' port's ApiTask reports it as the "unauthorized"
' outcome and the screen unpairs, as everywhere else.)
function vdInfoErrorMessage(code as integer, rawBody as string) as string
    msg = ""
    errText = ""
    if rawBody <> ""
        parsed = ParseJSON(rawBody)
        if parsed <> invalid and rkType(parsed) = "roAssociativeArray"
            msg = hmStrOrNull(parsed.message)
            errText = hmStrOrNull(parsed.error)
        end if
    end if
    if msg <> "" then return msg
    if code = 401 then return "Not signed in. Pick your profile again."
    if code = 403 then return "This profile can't see this."
    if code = 404 then return "This isn't on the server any more."
    if errText <> "" and instr(1, errText, " ") > 0 then return errText
    return "The server couldn't load the info. Try again."
end function

' ------------------------------------------------------------ ReportIssueDialog's data

' ISSUE_PRESETS + presetsFor (ReportIssueDialog.kt):
' the chip set for an item type — titles (show /
' season) get the forTitles three; video kinds get
' everything but "missing"; anything else drops
' "missing" and the video-only subtitles chip. The
' default pick is the first entry. Each preset:
' {key, label, category} — note "missing" reports
' under category "other", not its own key.
function vdIssuePresets(itemType as string) as object
    all = [
        { key: "playback", label: "Won't play / corrupted", category: "playback", videoOnly: false, forTitles: false },
        { key: "audio", label: "Audio / sync issue", category: "audio", videoOnly: false, forTitles: false },
        { key: "subtitles", label: "Subtitles missing / sync", category: "subtitles", videoOnly: true, forTitles: false },
        { key: "quality", label: "Poor quality", category: "quality", videoOnly: false, forTitles: false },
        { key: "missing", label: "Missing episodes or seasons", category: "other", videoOnly: false, forTitles: true },
        { key: "metadata", label: "Wrong media / metadata", category: "metadata", videoOnly: false, forTitles: true },
        { key: "other", label: "Other", category: "other", videoOnly: false, forTitles: true }
    ]
    isTitle = (itemType = "show" or itemType = "season")
    isVideo = (itemType = "movie" or itemType = "episode" or itemType = "youtube" or itemType = "music_video" or itemType = "commercial")
    out = []
    for each p in all
        keep = false
        if isTitle
            keep = p.forTitles
        else if isVideo
            keep = (p.key <> "missing")
        else
            keep = (p.key <> "missing" and not p.videoOnly)
        end if
        if keep then out.Push(p)
    end for
    return out
end function

' IssueReport.episode's target title (TvShowSeasonView
' .kt:746): "Show · SxEy", with the episode's own title
' appended only when the episode carries one.
function vdEpisodeReportTitle(showTitle as string, seasonNumber as integer, episodeNumber as integer, epTitle as string) as string
    out = showTitle + " · S" + iplIntStr(seasonNumber) + "E" + iplIntStr(episodeNumber)
    if epTitle <> "" then out = out + " · " + epTitle
    return out
end function

' PlayerApiClient.reportIssue's body
' (PlayerIssueCreateRequest, PlayerModels.kt:1845):
' the picked copy's item id replaces the item's, its
' file id rides as "part" (a string, or null); the
' subtitle and note are plain strings ("" when empty),
' position_sec is the caller's (0 from the detail
' pages).
function vdIssueBody(itemType as string, itemId as string, title as string, subtitle as string, category as string, note as string, positionSec as integer, partId as string) as string
    out = "{""item_type"":" + vxEscapeJsonString(itemType)
    out = out + ",""item_id"":" + vxEscapeJsonString(itemId)
    out = out + ",""title"":" + vxEscapeJsonString(title)
    out = out + ",""subtitle"":" + vxEscapeJsonString(subtitle)
    out = out + ",""category"":" + vxEscapeJsonString(category)
    out = out + ",""note"":" + vxEscapeJsonString(note)
    out = out + ",""position_sec"":" + iplIntStr(positionSec)
    if partId <> ""
        out = out + ",""part"":" + vxEscapeJsonString(partId)
    else
        out = out + ",""part"":null"
    end if
    return out + "}"
end function

' mirrorToVideoIssues' category map (PlayerApiClient
' .kt:1556): the video-issues taxonomy names.
function vdVideoIssueCategory(presetKey as string) as string
    if presetKey = "playback" then return "playback_issue"
    if presetKey = "audio" then return "audio_issue"
    if presetKey = "subtitles" then return "subtitle_issue"
    if presetKey = "quality" then return "bad_quality"
    if presetKey = "missing" then return "missing_content"
    if presetKey = "metadata" then return "wrong_metadata"
    return "other"
end function

' VideoIssueCreateRequest's body (PlayerModels.kt:
' 2347): the description is the trimmed note, or null
' when blank.
function vdVideoIssueBody(entityType as string, entityId as integer, category as string, title as string, note as string) as string
    out = "{""entity_type"":" + vxEscapeJsonString(entityType)
    out = out + ",""entity_id"":" + iplIntStr(entityId)
    out = out + ",""category"":" + vxEscapeJsonString(category)
    out = out + ",""title"":" + vxEscapeJsonString(title)
    if hmTrim(note) <> ""
        out = out + ",""description"":" + vxEscapeJsonString(hmTrim(note))
    else
        out = out + ",""description"":null"
    end if
    return out + "}"
end function

' ReportIssueDialog's copy chips (ReportIssueDialog.kt:
' 283-299): versionHeadline per copy; twins (duplicate
' headlines) are told apart by "  ·  " + versionDetail,
' and a lone copy whose headline is blank falls back
' to its versionDetail. Copies are the port's
' vdParseTitleVersions rows.
function vdCopyChipLabels(copies as object) as object
    heads = []
    counts = {}
    for each c in copies
        h = vdVersionHeadline(c)
        heads.Push(h)
        k = "h:" + h
        n = 0
        if counts.DoesExist(k) then n = counts[k]
        counts[k] = n + 1
    end for
    out = []
    for i = 0 to copies.Count() - 1
        h = heads[i]
        if counts["h:" + h] > 1
            out.Push(h + "  ·  " + vdVersionDetail(copies[i]))
        else if h <> ""
            out.Push(h)
        else
            out.Push(vdVersionDetail(copies[i]))
        end if
    end for
    return out
end function

' ReportIssueDialog's mainCopy: the largest copy (by
' sizeBytes) whose itemId is the item's own id, else
' the first copy; -1 when there are no copies.
function vdMainCopyIndex(copies as object, itemIdInt as integer) as integer
    best = -1
    bestSize = -1.0
    for i = 0 to copies.Count() - 1
        c = copies[i]
        if c.itemId = itemIdInt and c.sizeBytes > bestSize
            best = i
            bestSize = c.sizeBytes
        end if
    end for
    if best >= 0 then return best
    if copies.Count() > 0 then return 0
    return -1
end function

' Keep both poster rows visible when reversing direction.
function vdGridTop(idx as integer, count as integer, first as integer) as integer
    row = idx \ 6
    if row < first then first = row
    if row > first + 1 then first = row - 1
    maxFirst = ((count + 5) \ 6) - 2
    if first > maxFirst then first = maxFirst
    if first < 0 then first = 0
    return first
end function

' A short last row still has a reachable tile under the cursor.
function vdGridDown(idx as integer, count as integer, columns as integer) as integer
    if ((idx \ columns) + 1) * columns >= count then return idx
    if idx + columns >= count then return count - 1
    return idx + columns
end function
