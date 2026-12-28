' unownedlogic.brs — pure logic for the unowned title
' screen: a TMDB title the library does not have, its
' request state machine, seasons/episodes and the
' more-like-this routing. No SceneGraph, no network:
' parsing, labels and body building only, so the desktop
' harness can test it (tests/test_tail.brs).
'
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of the Android code at main
' dece11dcae117ae8aa5eea50adb793068583615a (0.8.4):
'   android/app/.../player/UnownedTitleScreen.kt
'     (TitleRequester, episodeWord, extraTitleDestination,
'     metaLine, TmdbSeasonDetail.asDetailSeason, the TV
'     face's data rules)
'   android/core/player/.../PlayerModels.kt (TmdbTitle
'     :2176, TmdbSeason, TmdbSeasonDetail, TmdbEpisode,
'     TitleExtras, ExtraTitle, TrailerInfo, CastMember,
'     VideoRequestModes :2008, VideoRequestResult,
'     VideoRequestPayload :2031)
'   android/core/player/.../PlayerApiClient.kt
'     (fetchTmdbTitle, fetchTmdbSeason,
'     fetchVideoRequestOptions, requestVideoTitle /
'     postVideoRequest)
' Study: docs/pages/unowned-title.md.
'
' DIVERGENCE (trailer): Android shows a Trailer button when
' extras.trailer exists and plays it through the
' coordinator. The port has no trailer playback anywhere
' (the owned DetailScreen does not play trailers either),
' so the button is not built; the trailer's presence still
' parses (uoParseTmdbTitle's hasTrailer).

' ------------------------------------------------------------ parses

function uoParseCastMember(raw as dynamic) as object
    ' CastMember {name required; character, photo,
    ' tmdb_id nullable}.
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    nameF = lnStrField(raw, "name")
    charF = lnStrField(raw, "character")
    photoF = lnStrField(raw, "photo")
    idF = lnIntField(raw, "tmdb_id")
    if not nameF.present or not charF.ok or not photoF.ok or not idF.ok then return invalid
    out = { name: nameF.value, character: "", hasPhoto: photoF.present, photo: "", hasTmdbId: idF.present, tmdbId: 0 }
    if charF.present then out.character = charF.value
    if photoF.present then out.photo = photoF.value
    if idF.present then out.tmdbId = idF.value
    return out
end function

function uoParseTmdbSeason(raw as dynamic) as object
    ' TmdbSeason {season_number required; title, poster_url
    ' nullable; episode_total 0}.
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    numF = lnIntField(raw, "season_number")
    titleF = lnStrField(raw, "title")
    posterF = lnStrField(raw, "poster_url")
    totalF = lnIntField(raw, "episode_total")
    if not numF.present or not titleF.ok or not posterF.ok or not totalF.ok then return invalid
    out = { seasonNumber: numF.value, hasTitle: titleF.present, title: "", hasPoster: posterF.present, poster: "", episodeTotal: 0 }
    if titleF.present then out.title = titleF.value
    if posterF.present then out.poster = posterF.value
    if totalF.present then out.episodeTotal = totalF.value
    return out
end function

function uoParseExtraTitle(raw as dynamic) as object
    ' ExtraTitle {title required; tmdb_id 0; kind "movie";
    ' poster nullable; year a JsonPrimitive (its text rides
    ' when non-blank and not "null"); library_id nullable}.
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    titleF = lnStrField(raw, "title")
    idF = lnIntField(raw, "tmdb_id")
    kindF = lnStrField(raw, "kind")
    posterF = lnStrField(raw, "poster")
    libF = lnIntField(raw, "library_id")
    if not titleF.present or not idF.ok or not kindF.ok or not posterF.ok or not libF.ok then return invalid
    yearText = ""
    if raw.DoesExist("year") and raw.year <> invalid
        yv = raw.year
        yt = rkType(yv)
        if yt = "String" or yt = "roString"
            yearText = yv
        else if yt = "Integer" or yt = "LongInteger"
            yearText = iplIntStr(int(yv))
        else if yt = "Float" or yt = "Double"
            yearText = hmTrim(str(yv))
        else
            return invalid
        end if
        if hmTrim(yearText) = "" or yearText = "null" then yearText = ""
    end if
    out = {
        title: titleF.value, tmdbId: 0, kind: "movie",
        hasPoster: posterF.present, poster: "",
        yearText: yearText, hasLibraryId: libF.present, libraryId: 0
    }
    if idF.present then out.tmdbId = idF.value
    if kindF.present then out.kind = kindF.value
    if posterF.present then out.poster = posterF.value
    if libF.present then out.libraryId = libF.value
    return out
end function

function uoParseExtraList(raw as dynamic) as object
    ' A List<ExtraTitle> field: absent/null -> empty; a bad
    ' element fails the whole decode, as in kotlinx.
    out = []
    if raw = invalid then return out
    if rkType(raw) <> "roArray" then return invalid
    for each el in raw
        x = uoParseExtraTitle(el)
        if x = invalid then return invalid
        out.Push(x)
    end for
    return out
end function

function uoRedirectDestination(parsed as object) as string
    ' The owned redirect's destination: the REDIRECT's
    ' own kind decides (UnownedTitleScreen: redirect.kind
    ' == "show" -> ShowDetail, anything else ->
    ' MovieDetail), never the asked-for title's kind.
    ' "" when the title carries no redirect.
    if parsed = invalid or parsed.redirectId <= 0 then return ""
    if parsed.redirectKind = "show" then return "ShowDetail"
    return "MovieDetail"
end function

function uoParseTmdbTitle(data as dynamic) as object
    ' fetchTmdbTitle decodes the SAME body twice — as
    ' TmdbTitle and as TitleExtras — and either decode
    ' failing fails the fetch. Every TmdbTitle field is
    ' defaulted, so a sparse body decodes; a mistyped field
    ' (a cast member without a name, a season without its
    ' number, a bad extra) fails the whole thing. Returns
    ' {title fields..., recommendations, similar,
    ' hasTrailer} or invalid.
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    kindF = lnStrField(data, "kind")
    idF = lnIntField(data, "tmdb_id")
    titleF = lnStrField(data, "title")
    overF = lnStrField(data, "overview")
    tagF = lnStrField(data, "tagline")
    yearF = lnStrField(data, "year")
    ratingF = lnDoubleField(data, "rating")
    crF = lnStrField(data, "content_rating")
    posterF = lnStrField(data, "poster_url")
    backF = lnStrField(data, "backdrop_url")
    logoF = lnStrField(data, "logo")
    statusF = lnStrField(data, "status")
    netF = lnStrField(data, "network")
    studioF = lnStrField(data, "studio")
    if not kindF.ok or not idF.ok or not titleF.ok or not overF.ok or not tagF.ok or not yearF.ok or not ratingF.ok or not crF.ok or not posterF.ok or not backF.ok or not logoF.ok or not statusF.ok or not netF.ok or not studioF.ok then return invalid
    genres = []
    if data.DoesExist("genres") and data.genres <> invalid
        if rkType(data.genres) <> "roArray" then return invalid
        for each g in data.genres
            if not lnIsStr(g) then return invalid
            genres.Push(g)
        end for
    end if
    runtime = -1
    if data.DoesExist("runtime_minutes") and data.runtime_minutes <> invalid
        ' runtime_minutes is a LenientIntSerializer field:
        ' lenientNumber()?.toInt() — a number or numeric
        ' text reads (truncated toward zero); garbage reads
        ' as null, never a failed decode. The port's
        ' established read (lnParseBook): pre-truncate via
        ' lnLenientDouble, then muLenientLong.
        rtRaw = data.runtime_minutes
        rtDbl = lnLenientDouble(rtRaw)
        if rtDbl <> invalid
            if rtDbl > 2147483647.0 then rtDbl = 2147483647.0
            if rtDbl < -2147483648.0 then rtDbl = -2147483648.0
            rtRaw = int(rtDbl)
        end if
        rtLong = muLenientLong(rtRaw)
        if rtLong <> invalid then runtime = int(rtLong)
    end if
    cast = []
    if data.DoesExist("cast") and data.cast <> invalid
        if rkType(data.cast) <> "roArray" then return invalid
        for each craw in data.cast
            cm = uoParseCastMember(craw)
            if cm = invalid then return invalid
            cast.Push(cm)
        end for
    end if
    seasons = []
    if data.DoesExist("seasons") and data.seasons <> invalid
        if rkType(data.seasons) <> "roArray" then return invalid
        for each sraw in data.seasons
            ts = uoParseTmdbSeason(sraw)
            if ts = invalid then return invalid
            seasons.Push(ts)
        end for
    end if
    hasRedirect = false
    redirectId = 0
    redirectKind = "movie"
    if data.DoesExist("redirect") and data.redirect <> invalid
        rd = data.redirect
        if rkType(rd) <> "roAssociativeArray" then return invalid
        rdId = lnIntField(rd, "id")
        rdKind = lnStrField(rd, "kind")
        rdSrc = lnStrField(rd, "source")
        if not rdId.ok or not rdKind.ok or not rdSrc.ok then return invalid
        hasRedirect = true
        if rdId.present then redirectId = rdId.value
        if rdKind.present then redirectKind = rdKind.value
    end if
    recommendations = uoParseExtraList(data.recommendations)
    if recommendations = invalid then return invalid
    similar = uoParseExtraList(data.similar)
    if similar = invalid then return invalid
    hasTrailer = false
    if data.DoesExist("trailer") and data.trailer <> invalid
        tr = data.trailer
        if rkType(tr) <> "roAssociativeArray" then return invalid
        keyF = lnStrField(tr, "key")
        nameF2 = lnStrField(tr, "name")
        if not keyF.present or not nameF2.ok then return invalid
        hasTrailer = true
    end if
    out = {
        kind: "movie", tmdbId: 0, title: "",
        hasOverview: overF.present, overview: "",
        hasTagline: tagF.present, tagline: "",
        hasYear: yearF.present, year: "",
        hasRating: ratingF.present, rating: 0.0,
        hasContentRating: crF.present, contentRating: "",
        hasPoster: posterF.present, posterUrl: "",
        hasBackdrop: backF.present, backdropUrl: "",
        hasLogo: logoF.present, logo: "",
        genres: genres, runtimeMinutes: runtime,
        hasNetwork: netF.present, network: "",
        hasStudio: studioF.present, studio: "",
        cast: cast, seasons: seasons,
        hasRedirect: hasRedirect, redirectId: redirectId, redirectKind: redirectKind,
        recommendations: recommendations, similar: similar,
        hasTrailer: hasTrailer
    }
    if kindF.present then out.kind = kindF.value
    if idF.present then out.tmdbId = idF.value
    if titleF.present then out.title = titleF.value
    if overF.present then out.overview = overF.value
    if tagF.present then out.tagline = tagF.value
    if yearF.present then out.year = yearF.value
    if ratingF.present then out.rating = ratingF.value
    if crF.present then out.contentRating = crF.value
    if posterF.present then out.posterUrl = posterF.value
    if backF.present then out.backdropUrl = backF.value
    if logoF.present then out.logo = logoF.value
    if netF.present then out.network = netF.value
    if studioF.present then out.studio = studioF.value
    return out
end function

function uoParseTmdbSeasonDetail(data as dynamic) as object
    ' TmdbSeasonDetail {season_number 0; overview,
    ' poster_url nullable; episodes []} with TmdbEpisode
    ' {episode_number required; title, overview, air_date
    ' nullable; runtime_minutes (LenientInt) nullable;
    ' rating nullable; still_url nullable}. Episode ids
    ' synthesize as seasonNumber * 10000 + episodeNumber
    ' (asDetailSeason).
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    numF = lnIntField(data, "season_number")
    overF = lnStrField(data, "overview")
    posterF = lnStrField(data, "poster_url")
    if not numF.ok or not overF.ok or not posterF.ok then return invalid
    seasonNumber = 0
    if numF.present then seasonNumber = numF.value
    episodes = []
    if data.DoesExist("episodes") and data.episodes <> invalid
        if rkType(data.episodes) <> "roArray" then return invalid
        for each eraw in data.episodes
            if eraw = invalid or rkType(eraw) <> "roAssociativeArray" then return invalid
            epNum = lnIntField(eraw, "episode_number")
            epTitle = lnStrField(eraw, "title")
            epOver = lnStrField(eraw, "overview")
            epAir = lnStrField(eraw, "air_date")
            epStill = lnStrField(eraw, "still_url")
            epRating = lnDoubleField(eraw, "rating")
            if not epNum.present or not epTitle.ok or not epOver.ok or not epAir.ok or not epStill.ok or not epRating.ok then return invalid
            epRuntime = -1
            if eraw.DoesExist("runtime_minutes") and eraw.runtime_minutes <> invalid
                ' LenientInt, same read as the title's
                epRtRaw = eraw.runtime_minutes
                epRtDbl = lnLenientDouble(epRtRaw)
                if epRtDbl <> invalid
                    if epRtDbl > 2147483647.0 then epRtDbl = 2147483647.0
                    if epRtDbl < -2147483648.0 then epRtDbl = -2147483648.0
                    epRtRaw = int(epRtDbl)
                end if
                epRtLong = muLenientLong(epRtRaw)
                if epRtLong <> invalid then epRuntime = int(epRtLong)
            end if
            ep = {
                episodeNumber: epNum.value,
                id: seasonNumber * 10000 + epNum.value,
                hasTitle: epTitle.present, title: "",
                hasOverview: epOver.present, overview: "",
                hasAirDate: epAir.present, airDate: "",
                runtimeMinutes: epRuntime,
                hasRating: epRating.present, rating: 0.0,
                hasStill: epStill.present, stillUrl: ""
            }
            if epTitle.present then ep.title = epTitle.value
            if epOver.present then ep.overview = epOver.value
            if epAir.present then ep.airDate = epAir.value
            if epRating.present then ep.rating = epRating.value
            if epStill.present then ep.stillUrl = epStill.value
            episodes.Push(ep)
        end for
    end if
    return {
        seasonNumber: seasonNumber,
        hasOverview: overF.present, overview: "",
        hasPoster: posterF.present, posterUrl: "",
        episodes: episodes
    }
end function

function uoSeasonDetailTitle(seasonNumber as integer) as string
    ' asDetailSeason's title: the DETAIL carries no title
    ' of its own — "Specials" for 0, else "Season N". (The
    ' shelf's placeholder season uses the TmdbSeason's own
    ' title first — uoShelfSeasonTitle.)
    if seasonNumber = 0 then return "Specials"
    return "Season " + iplIntStr(seasonNumber)
end function

function uoShelfSeasonTitle(s as object) as string
    if s.hasTitle and hmTrim(s.title) <> "" then return s.title
    return uoSeasonDetailTitle(s.seasonNumber)
end function

function uoParseModes(data as dynamic) as object
    ' The options answer {success, modes: {movie, show,
    ' youtube}, admin, moderator} — fetchVideoRequestOptions'
    ' parse of its modes object: a missing kind defaults
    ' to "none" here (the requester's own error fallback
    ' is uoErrorModes). The same nesting lnParseRequestModes
    ' reads for the listening pages.
    out = { movie: "none", show: "none", youtube: "none", follow: false }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    modes = data.modes
    if modes = invalid or rkType(modes) <> "roAssociativeArray" then return out
    out.movie = lnModeValue(modes, "movie")
    out.show = lnModeValue(modes, "show")
    out.youtube = lnModeValue(modes, "youtube")
    ' the server can leave new episodes out (#3082)
    if data.DoesExist("follow") and rkType(data.follow) = "Boolean" then out.follow = data.follow
    ' asked about one show, the server answers for that
    ' show: an anime one goes by the anime setting
    if lnModeValue(data, "kind") = "show" and data.DoesExist("mode") then out.show = lnModeValue(data, "mode")
    return out
end function

function uoOptionsPath(showTmdbId as string) as string
    ' the request options, for one show when it is known
    ' (PlayerApiClient.fetchVideoRequestOptions)
    path = "/api/video/requests/options"
    if showTmdbId = "" or showTmdbId = "0" then return path
    return path + "?kind=show&tmdb_id=" + showTmdbId
end function

function uoErrorModes() as object
    ' The requester's fallback when the options fetch
    ' ERRORED (not when fields were missing): movie and
    ' show ask, youtube stays "none".
    return { movie: "ask", show: "ask", youtube: "none" }
end function

function uoModeFor(modes as object, kind as string) as string
    ' TitleRequester.mode: the show mode for shows, the
    ' movie mode for everything else; "ask" while modes
    ' are unloaded (modes invalid).
    if modes = invalid then return "ask"
    if kind = "show" then return modes.show
    return modes.movie
end function

' ------------------------------------------------------------ the request state machine

function uoResult(kind as string, already as boolean, message as string) as object
    ' A VideoRequestResult as a plain AA: {kind: "got" |
    ' "asked" | "on_the_way" | "owned" | "error", ...}.
    return { kind: kind, already: already, message: message }
end function

function uoParseRequestResult(data as dynamic, httpCode as integer) as object
    ' postVideoRequest: the body parses on ANY HTTP code.
    ' success/got/already/on_the_way read as strict
    ' booleans (JsonPrimitive.content.toBooleanStrictOrNull
    ' — the port's quoted-"true" read, like vdParseProgress's
    ' finished). The Owned check reads the ERROR text only.
    if data = invalid or rkType(data) <> "roAssociativeArray" then data = {}
    success = hmBoolStrict(data.success)
    got = hmBoolStrict(data.got)
    already = hmBoolStrict(data.already)
    onTheWay = hmBoolStrict(data.on_the_way)
    errText = hmPrimStr(data.error)
    msgText = hmPrimStr(data.message)
    if success and got then return uoResult("got", false, "")
    if success then return uoResult("asked", already, "")
    if onTheWay then return uoResult("on_the_way", false, "")
    if instr(1, lcase(errText), "already in the library") > 0 then return uoResult("owned", false, "")
    msg = msgText
    if msg = "" then msg = errText
    if msg = "" then msg = "Could not request title (HTTP " + iplIntStr(httpCode) + ")"
    return uoResult("error", false, msg)
end function

function uoLabel(result as object, busy as boolean, modes as object, kind as string) as string
    ' TitleRequester.label: a result wins over the mode.
    ' what = "show" for shows, "movie" otherwise.
    if result <> invalid
        if result.kind = "got" then return "Added to wishlist"
        if result.kind = "asked"
            if result.already then return "Already requested"
            return "Requested"
        end if
        if result.kind = "on_the_way" then return "On the way"
        if result.kind = "owned" then return "In your library"
        if result.kind = "error" then return result.message
    end if
    if busy then return "Requesting…"
    what = "movie"
    if kind = "show" then what = "show"
    mode = uoModeFor(modes, kind)
    if mode = "download" then return "Get " + what
    if mode = "none" then return "Can't request"
    return "Request " + what
end function

function uoDone(result as object) as boolean
    ' TitleRequester.done: a result that is not an Error.
    return result <> invalid and result.kind <> "error"
end function

function uoEpisodeWord(result as object, mode as string) as string
    ' episodeWord: the per-episode button's words.
    if result <> invalid
        if result.kind = "got" then return "Added to wishlist"
        if result.kind = "asked"
            if result.already then return "Already requested"
            return "Requested"
        end if
        if result.kind = "on_the_way" then return "On the way"
        if result.kind = "owned" then return "In your library"
        if result.kind = "error" then return result.message
    end if
    if mode = "download" then return "Get episode"
    return "Request episode"
end function

function uoRequestBody(kind as string, tmdbId as integer, title as string, hasYear as boolean, year as string, hasPoster as boolean, posterUrl as string, hasSeason as boolean, season as integer, hasEpisode as boolean, episode as integer, getFlag as boolean) as string
    ' requestVideoTitle's VideoRequestPayload serialized
    ' with the client's encodeDefaults Json: ALL fields in
    ' declaration order — kind, tmdb_id, title, year,
    ' poster_url, season, episode, get. The whole-title
    ' call passes year/poster and null season/episode; the
    ' episode call passes kind "episode", null year and
    ' poster, and its season/episode.
    body = "{""kind"":" + vxEscapeJsonString(kind)
    body = body + ",""tmdb_id"":" + iplIntStr(tmdbId)
    body = body + ",""title"":" + vxEscapeJsonString(title)
    if hasYear then body = body + ",""year"":" + vxEscapeJsonString(year) else body = body + ",""year"":null"
    if hasPoster then body = body + ",""poster_url"":" + vxEscapeJsonString(posterUrl) else body = body + ",""poster_url"":null"
    if hasSeason then body = body + ",""season"":" + iplIntStr(season) else body = body + ",""season"":null"
    if hasEpisode then body = body + ",""episode"":" + iplIntStr(episode) else body = body + ",""episode"":null"
    if getFlag then body = body + ",""get"":true}" else body = body + ",""get"":false}"
    return body
end function

' ------------------------------------------------------------ hero words and routing

' ---- which seasons of a show (#3082), the app's and the web's choices

function uoSeasonChoices() as object
    return [
        { id: "all", name: "All seasons", hint: "Everything that has aired" },
        { id: "first_season", name: "First season", hint: "Try it out before committing" },
        { id: "latest_season", name: "Latest season", hint: "Catch up on the newest one" },
        { id: "future", name: "Only new episodes", hint: "Nothing old, just what airs from now" }
    ]
end function

' the sheet's rows, top to bottom. mayFollow: an older server always
' brings new episodes, so there's no switch for it there. only new
' episodes without new episodes would be nothing
function uoAskRows(pick as string, mayFollow as boolean) as object
    rows = []
    for each c in uoSeasonChoices()
        rows.Push(c.id)
    end for
    if mayFollow and pick <> "future" then rows.Push("follow")
    rows.Push("go")
    return rows
end function

' new episodes come along until somebody says no. trying a first
' season starts without them. said: "" while nobody touched the switch
function uoAskFollows(pick as string, said as string) as boolean
    if said <> "" then return said = "yes"
    return pick <> "first_season"
end function

' a whole-title body with the seasons in it
function uoWithSeasons(body as string, pick as string, said as string, mayFollow as boolean) as string
    more = ",""monitor"":" + vxEscapeJsonString(pick)
    if mayFollow and pick <> "future"
        if uoAskFollows(pick, said) then more = more + ",""follow"":true" else more = more + ",""follow"":false"
    end if
    return left(body, len(body) - 1) + more + "}"
end function

function uoMetaLine(t as object) as string
    ' metaLine: [year, shows: the season count / movies:
    ' the runtime, network ?: studio, the first 3 genres
    ' joined ", "] joined with "  ·  " (two spaces each
    ' side — the Android string).
    parts = []
    if t.hasYear and hmTrim(t.year) <> "" then parts.Push(t.year)
    if t.kind = "show"
        n = 0
        for each s in t.seasons
            if s.seasonNumber > 0 then n = n + 1
        end for
        if n = 1 then parts.Push("1 Season")
        if n > 1 then parts.Push(iplIntStr(n) + " Seasons")
    else
        if t.runtimeMinutes > 0
            mins = t.runtimeMinutes
            if mins >= 60 then parts.Push(iplIntStr(mins \ 60) + "h " + iplIntStr(mins mod 60) + "m") else parts.Push(iplIntStr(mins) + "m")
        end if
    end if
    net = ""
    if t.hasNetwork then net = t.network else if t.hasStudio then net = t.studio
    if hmTrim(net) <> "" then parts.Push(net)
    gline = ""
    gi = 0
    for each g in t.genres
        if gi >= 3 then exit for
        if gline <> "" then gline = gline + ", "
        gline = gline + g
        gi = gi + 1
    end for
    if hmTrim(gline) <> "" then parts.Push(gline)
    out = ""
    first = true
    for each pt in parts
        if not first then out = out + "  ·  "
        first = false
        out = out + pt
    end for
    return out
end function

function uoCastLine(cast as object) as string
    ' The hero's cast line: the first 4 cast names joined
    ' ", " ("" when there are none).
    out = ""
    n = 0
    for each cm in cast
        if n >= 4 then exit for
        if out <> "" then out = out + ", "
        out = out + cm.name
        n = n + 1
    end for
    return out
end function

function uoSimilarMerged(t as object) as object
    ' More Like This: (recommendations + similar)
    ' distinctBy tmdbId, take 18.
    out = []
    seen = {}
    for each x in t.recommendations
        key = iplIntStr(x.tmdbId)
        if not seen.DoesExist(key)
            seen[key] = true
            out.Push(x)
        end if
    end for
    for each x in t.similar
        key = iplIntStr(x.tmdbId)
        if not seen.DoesExist(key)
            seen[key] = true
            out.Push(x)
        end if
    end for
    trimmed = []
    for each x in out
        if trimmed.Count() >= 18 then exit for
        trimmed.Push(x)
    end for
    return trimmed
end function

function uoExtraDestination(x as object, base as string) as object
    ' extraTitleDestination as a shell navigateRequest:
    ' a library id opens the owned detail (ShowDetail for
    ' shows, MovieDetail otherwise); anything else opens
    ' another unowned page. The unowned hand carries the
    ' poster resolved, like the other emitters.
    if x.hasLibraryId
        if x.kind = "show" then return { destination: "ShowDetail", id: iplIntStr(x.libraryId) }
        return { destination: "MovieDetail", id: iplIntStr(x.libraryId) }
    end if
    poster = ""
    if x.hasPoster then poster = hmResolveArtwork(base, x.poster)
    return { destination: "UnownedTitle", id: iplIntStr(x.tmdbId), kind: x.kind, title: x.title, year: x.yearText, subtitle: "", poster: poster }
end function

function uoBackdrop(t as object, base as string) as string
    ' The TV face's backdrop: the resolved backdrop,
    ' falling back to the resolved poster.
    if t.hasBackdrop then return hmResolveArtwork(base, t.backdropUrl)
    if t.hasPoster then return hmResolveArtwork(base, t.posterUrl)
    return ""
end function
