' DetailScreen — a movie's / a show's detail page.
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of the Android TV detail pages at
' main dece11dcae117ae8aa5eea50adb793068583615a (0.8.4):
'   TvCinemaDetailScreens.kt (TvCinemaMovieDetail,
'     TvCinemaShowDetail, TvSeasonHero, episodeState,
'     prettyEpisodeDay, fmtDetailRuntime)
'   TvShowSeasonView.kt (TvSeasonsShelf, TvSeasonStrip,
'     TvSeasonButtons, TvEpisodeRequestButton, seasonLabel)
'   TvDetailParts.kt (TvHeroTitleText, TvMetaRow,
'     TvScoresRow, TvScoreBadge, TvServerScoreBadge,
'     TvSynopsis, TvCreditLine, TvHeroButton,
'     TvClickableTagChip, TvTab, TvSectionTitle, TvTinyCheck,
'     TvReviewCard, TvTrailersRail, videoTypeLabel)
'   TvRatingParts.kt (TvRateButton) + TitleRatingUi.kt
'     (RateSheet, StarPicker, SheetRow, ReviewsSheet)
'   ServerReviews.kt (TvServerReviewsItem, ReviewComposerSheet)
'   ReviewCards.kt (ReviewCard, StarsDisplay, ageOf)
'   PlayVersion.kt (PlayVersionSheet, versionHeadline,
'     versionDetail)
'   VideoDiscoveryAndIssues.kt (rememberRelatedDiscoveryRails,
'     ownedDiscoveryRails)
'   RatingsModels.kt / RatingsLogic.kt (StarMath) /
'     RatingsApiClient.kt; PlayerApiClient.kt (detail,
'     extras, versions, watchlist, watched, progress,
'     requests); MoviesAndTvScreens.kt (the wrappers: data
'     flow, featured people, the highlight conversion).
' Parsing and the presentation rules live in
' source/player/videologic.brs as pure functions; this file
' owns load orchestration, rendering and focus.
'
' GEOMETRY: Android's own, 2 px per dp on the full
' 1920x1080 frame (MainScene sits this screen at the frame
' origin, full bleed under the floating sidebar). Content
' gutter 78 dp (156 px), right reserve 36 dp (72 px). The
' whole page scrolls as one column; focus snaps the focused
' section's title to the top (Android's TvDetailScrollSnap),
' the server-reviews section keeps the focused element in
' view instead.
'
' DIVERGENCE (ambient): Android tints the page from the
' backdrop's own pixels (dynamic ambient); Roku cannot read
' them, so the page rides the design system's flat ambient
' #151326 under the same gradient stack Home uses — the
' spec's stated fallback.
' DIVERGENCE (logo alignment): Android bottom-left aligns
' the logo art inside its box; a Roku Poster only centers
' (scaleToFit), so a logo with padding in its art sits a
' few px off. Same limit the old build had.
' DIVERGENCE (episode info sheet): Android opens
' ItemInfoSheet on a remote LONG-press; Roku remotes send
' no long-press event, so the sheet (and the season More
' menu's "Episode info" row) is not built.
' DIVERGENCE (rate sheet's reviews row): Android's RateSheet
' carries a Reviews row opening ReviewsSheet; on this page
' the same reviews section is rendered on the page itself,
' so the row is omitted rather than duplicating the section
' into a second surface.
' DIVERGENCE (review powers): helpful toggling, reaction
' chips, reply composing and review delete/take-down ride
' Android's SocialHub state, which the port does not track;
' reviews render read-only (helpful counts as words, replies
' as text), and the "Friends first" sort chip is omitted
' with them.
' DIVERGENCE (composer seeding): the composer for episode /
' season targets starts blank — the port fetches review
' pages for the page's own title only, so an existing
' episode review's text is not loaded into the editor (its
' stars are).
' NOTE (the highlight's two shapes): the New Episodes
' click hands over an episode NUMBER, and Android's
' ShowDetail wrapper converts it to an episode ID through
' the initial season (MoviesAndTvScreens.kt) before the
' detail composable matches on IDs — the highlight works.
' The port mirrors the wrapper: the number rides the
' highlightEpisodeNumber field and is converted here once
' the show loads (vdHighlightEpisodeIdFromNumber).
' EpisodeDetail carries a real ID in highlightEpisodeId,
' which wins when both are set, as in the wrapper.

sub init()
    m.canvasRect = m.top.findNode("canvasRect")
    m.bgGroup = m.top.findNode("bgGroup")
    m.contentGroup = m.top.findNode("contentGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.errorGroup = m.top.findNode("errorGroup")
    m.clockGroup = m.top.findNode("clockGroup")
    m.sheetGroup = m.top.findNode("sheetGroup")
    m.kbGroup = m.top.findNode("kbGroup")
    m.kb = m.top.findNode("kb")
    m.kbDoneBtn = m.top.findNode("kbDoneBtn")
    m.kbDoneBg = m.top.findNode("kbDoneBg")
    m.kbTitle = m.top.findNode("kbTitle")
    m.theme = thDefaultTheme()
    m.ambient = "0x151326FF"
    if m.canvasRect <> invalid then m.canvasRect.color = m.ambient
    m.clockTimer = CreateObject("roSGNode", "Timer")
    m.clockTimer.duration = 15
    m.clockTimer.repeat = true
    m.clockTimer.observeField("fire", "onClockTimer")
    m.top.appendChild(m.clockTimer)
    m.rateTimer = CreateObject("roSGNode", "Timer")
    m.rateTimer.duration = 0.6
    m.rateTimer.repeat = false
    m.rateTimer.observeField("fire", "dtOnRateTimer")
    m.top.appendChild(m.rateTimer)
    ' the motion engine (animlogic.brs, docs/motion-study.md)
    anInit()
    m.anTimer.observeField("fire", "anTimerFired")
    m.sheetPanelNode = invalid
    m.sheetPanelW = 0
    resetDetailState()
    dtBuildClock()
    updateClock()
    m.clockTimer.control = "start"
end sub

sub anTimerFired()
    tags = anStep()
    for each t in tags
        anHandleDone(t)
    end for
end sub

sub anHandleDone(tag as string)
    if tag = "sheetout"
        ' the sheet's fade-out landed: hide the group —
        ' unless a new sheet has opened in the meantime
        if m.sheet = invalid then m.sheetGroup.visible = false
    end if
end sub

sub onThemeData()
    td = m.top.themeData
    if td <> invalid and rkType(td) = "roAssociativeArray" and td.Count() > 0
        m.theme = td
    end if
end sub

' The clock pill (TvDetailTopRightHud): top-right, black
' 36%, a 1 dp white-12% ring, 13 sp SemiBold; it fades out
' once the page scrolls (dtApplyScroll).
sub dtBuildClock()
    while m.clockGroup.getChildCount() > 0
        m.clockGroup.removeChildIndex(0)
    end while
    m.clockLabel = uiLabel("", 0, 0, 10, 34, 13, "semibold", "0xFFFFFFFF", "center")
    w = uiTextWidth("12:00 AM", 13, "semibold") + 48
    g = uiGroup(1920 - 48 - w, 32)
    g.appendChild(uiRound(0, 0, w, 44, 22, "0x0000005C"))
    g.appendChild(uiRing(0, 0, w, 44, 22, 2, "0xFFFFFF1F"))
    m.clockLabel.translation = [0, 5]
    m.clockLabel.width = w
    g.appendChild(m.clockLabel)
    m.clockGroup.appendChild(g)
    m.clockPill = g
end sub

sub updateClock()
    dt = CreateObject("roDateTime")
    dt.ToLocalTime()
    h = dt.GetHours()
    ap = "AM"
    if h >= 12 then ap = "PM"
    h12 = h mod 12
    if h12 = 0 then h12 = 12
    mins = dt.GetMinutes()
    ms = iplIntStr(mins)
    if mins < 10 then ms = "0" + ms
    if m.clockLabel <> invalid then m.clockLabel.text = iplIntStr(h12) + ":" + ms + " " + ap
end sub

sub onClockTimer()
    updateClock()
end sub

sub resetDetailState()
    m.loaded = false
    m.loadError = false
    m.revoked = false
    m.baseUrl = ""
    m.detail = invalid
    m.inWatchlist = false
    m.movieWatched = false
    m.overrides = {}
    m.progressCache = {}
    m.progressInFlight = ""
    m.heroResumeMs = 0&
    m.view = "show"
    m.seasonTab = -1
    m.focusEpId = 0
    m.epResumeMs = 0&
    m.attempt = 0
    ' the design pass's fetches and their landings
    m.extras = invalid
    m.versions = []
    m.titleRating = invalid
    m.ratingsGone = false
    m.reviewsPage = invalid
    m.reviewSort = "newest"
    m.reviewUi = { expanded: {}, spoiler: {}, chartPicked: -1 }
    m.catalog = invalid
    m.catalogReady = false
    m.collections = []
    m.collLanded = false
    m.people = {}
    m.discPending = 0
    m.discBuilt = false
    m.discoveryRails = []
    m.showTmdbId = 0
    m.reqModes = invalid
    m.epReqKey = ""
    m.epReqBusy = false
    m.epReqResult = invalid
    m.missingBusy = false
    m.missingLabel = ""
    m.missingQueue = []
    m.missingOk = 0
    m.missingHad = 0
    m.missingFailed = 0
    m.epRatings = {}
    m.epRatingBusy = ""
    m.seasonRating = invalid
    m.seasonRatingFor = -2
    ' the season hero's repaint handles (dtRepaintSeasonFocus)
    m.seasonHeroGroup = invalid
    m.seasonHeroY = 0
    m.lastHttpCode = 0
    m.lastResponseBody = ""
    if m.decodeTask <> invalid
        m.decodeTask.control = "STOP"
        m.top.removeChild(m.decodeTask)
    end if
    m.decodeTask = invalid
    ' layout + focus
    m.rows = []
    m.focusRowId = ""
    m.rowFocusIdx = {}
    m.focusInit = false
    m.scrollY = 0
    m.contentH = 0
    m.focusSection = ""
    m.sheet = invalid
    m.sheetItems = []
    m.sheetIdx = 0
    m.kbOpen = false
end sub

' ------------------------------------------------------------ load

sub startDetail()
    m.attempt = m.attempt + 1
    keepAttempt = m.attempt
    resetDetailState()
    m.attempt = keepAttempt
    record = vaultLoad()
    if record = invalid
        m.top.deviceRevoked = true
        return
    end if
    m.baseUrl = record.last_working_base_url
    while right(m.baseUrl, 1) = "/"
        m.baseUrl = left(m.baseUrl, len(m.baseUrl) - 1)
    end while
    m.loadingGroup.visible = true
    m.errorGroup.visible = false
    kind = m.top.kind
    fireApi("detail", "get", "/api/video/detail/" + kind + "/" + m.top.itemId, "")
    fireApi("watchlist", "get", "/api/player/watchlist", "")
end sub

sub fireApi(tag as string, operation as string, path as string, body as string)
    task = CreateObject("roSGNode", "ApiTask")
    if task = invalid
        onApiResult(tag, "unreachable", invalid)
        return
    end if
    m.top.appendChild(task)
    task.observeField("outcome", "onApiOutcomeField")
    task.tag = tag
    ' the load attempt that fired this task; a retry bumps
    ' m.attempt, and results stamped with an older attempt
    ' are dropped in onApiOutcomeField
    task.epoch = m.attempt
    task.operation = operation
    task.path = path
    task.body = body
    task.control = "RUN"
end sub

sub onApiOutcomeField(event as object)
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid then return
    tag = task.tag
    outcome = task.outcome
    data = task.data
    attempt = task.epoch
    ' the request plumbing (UnownedScreen's pattern): the
    ' raw code + body ride along for the request results,
    ' whose parse reads them on any HTTP code
    m.lastHttpCode = task.httpCode
    m.lastResponseBody = task.response
    m.top.removeChild(task)
    ' a result from before the latest startDetail (a retry
    ' while the first attempt's calls were still in flight)
    ' belongs to a load the screen has already replaced
    if attempt <> m.attempt then return
    onApiResult(tag, outcome, data)
end sub

sub onApiResult(tag as string, outcome as string, data as dynamic)
    if outcome = "unauthorized"
        if not m.revoked
            m.revoked = true
            m.top.deviceRevoked = true
        end if
        return
    end if
    if tag = "detail"
        if outcome = "success" and data <> invalid
            if m.top.kind = "movie"
                m.detail = vdParseMovieDetail(data)
            else
                m.detail = vdParseShowDetail(data)
            end if
            if m.detail = invalid
                showLoadError()
                return
            end if
            if m.top.kind = "movie" then m.movieWatched = m.detail.watched
            onDetailLanded()
        else
            showLoadError()
        end if
        return
    end if
    if tag = "watchlist"
        if outcome = "success" and data <> invalid
            items = hmParseWatchlistItems(data)
            m.inWatchlist = false
            for each it in items
                if it.itemType = m.top.kind and it.itemId = m.top.itemId then m.inWatchlist = true
            end for
            if m.loaded then dtBuildPage()
        end if
        return
    end if
    if tag = "watchlistToggle"
        ' Android flips the local state once the call
        ' completes, whatever it returned.
        if outcome <> "unauthorized"
            m.inWatchlist = not m.inWatchlist
            dtBuildPage()
        end if
        return
    end if
    if tag = "progress"
        dtOnProgress(outcome, data)
        return
    end if
    if tag = "extras"
        if outcome = "success" and data <> invalid
            m.extras = vdParseTitleExtras(data)
        else
            m.extras = vdEmptyExtras()
        end if
        dtBuildPage()
        dtTryDiscovery()
        return
    end if
    if tag = "versions"
        if outcome = "success" and data <> invalid
            m.versions = vdParseTitleVersions(data)
        end if
        if m.loaded then dtBuildPage()
        return
    end if
    if tag = "rating"
        landed = false
        if outcome = "success" and data <> invalid
            m.titleRating = vdParseTitleRating(data)
            landed = true
        else
            ' RatingsHub's availability probe: one failed
            ' ratings call retires the whole subsystem on
            ' this page (badges, rate buttons, the reviews
            ' section) — an older server without the API.
            m.ratingsGone = true
            m.titleRating = invalid
        end if
        if m.loaded
            dtBuildPage()
            if landed and m.view = "season"
                ' a show that opened straight into a season
                ' view ran enterSeason before this landing,
                ' when the episode + season rating fetches
                ' bailed on the missing title rating (their
                ' hub gate). Fire them now: their landings
                ' repaint what reads them — the hero's
                ' episode badge, dtSeasonButtonDefs' Rate
                ' row, and dtOpenMore's rate items (both
                ' read the fetched ratings at build/open
                ' time, so nothing else needs re-running).
                epNow = focusedEpisode()
                if epNow <> invalid then dtFetchEpRating(epNow.idStr)
                dtFetchSeasonRating()
            end if
        end if
        return
    end if
    if tag = "reviews"
        if outcome = "success" and data <> invalid
            m.reviewsPage = vdParseReviewsPage(data)
            m.reviewUi.chartPicked = -1
        end if
        if m.loaded then dtBuildPage()
        return
    end if
    if tag = "catalog"
        if outcome = "success" and data <> invalid
            dtStartCatalogDecode(data)
        else
            m.catalogReady = true
            dtTryDiscovery()
        end if
        return
    end if
    if tag = "collections"
        if outcome = "success" and data <> invalid
            m.collections = hmParseCollections(data)
        end if
        m.collLanded = true
        dtTryDiscovery()
        return
    end if
    if left(tag, 7) = "person:"
        pid = mid(tag, 8)
        m.discPending = m.discPending - 1
        if outcome = "success" and data <> invalid
            person = vpParsePerson(data)
            if person <> invalid then m.people[pid] = person
        end if
        dtTryDiscovery()
        return
    end if
    if tag = "reqopts"
        if outcome = "success" and data <> invalid
            m.reqModes = uoParseModes(data)
        else if outcome <> "unauthorized"
            m.reqModes = uoErrorModes()
        end if
        if m.loaded then dtBuildPage()
        return
    end if
    if tag = "eprequest"
        m.epReqBusy = false
        parsed = invalid
        if outcome = "success"
            parsed = uoParseRequestResult(data, 200)
        else if outcome = "http_error"
            parsed = uoParseRequestResult(ParseJson(m.lastResponseBody), m.lastHttpCode)
        end if
        if parsed <> invalid then m.epReqResult = parsed
        if m.loaded then dtBuildPage()
        return
    end if
    if tag = "missingreq"
        dtOnMissingResult(outcome)
        return
    end if
    if left(tag, 9) = "eprating:"
        epKey = mid(tag, 10)
        if m.epRatingBusy = epKey then m.epRatingBusy = ""
        if outcome = "success" and data <> invalid
            m.epRatings[epKey] = vdParseTitleRating(data)
        end if
        if m.loaded then dtBuildPage()
        return
    end if
    if tag = "seasrating"
        if outcome = "success" and data <> invalid
            m.seasonRating = vdParseTitleRating(data)
            m.seasonRatingFor = m.seasonTab
        end if
        if m.loaded then dtBuildPage()
        return
    end if
    if tag = "ratesave"
        ' RatingsHub.changed: the saved target's reads
        ' refresh (the hero badge/button and the section
        ' ride the title reads; an episode target refreshes
        ' its own)
        tgt = m.rateSaveTarget
        if tgt <> invalid
            if tgt.kind = m.top.kind and tgt.id = m.top.itemId
                fireApi("rating", "get", "/api/player/ratings/" + m.top.kind + "/" + m.top.itemId, "")
                fireApi("reviews", "get", "/api/player/reviews/" + m.top.kind + "/" + m.top.itemId + "?sort=" + m.reviewSort, "")
            else if tgt.kind = "episode"
                m.epRatings.Delete(tgt.id)
                dtFetchEpRating(tgt.id)
            else if tgt.kind = "season"
                m.seasonRatingFor = -2
                dtFetchSeasonRating()
            end if
        end if
        return
    end if
    if tag = "reviewsave"
        if outcome = "success"
            tgt2 = invalid
            if m.sheet <> invalid and m.sheet.kind = "composer" then tgt2 = m.sheet.target
            dtCloseSheet()
            if tgt2 <> invalid
                if tgt2.kind = m.top.kind and tgt2.id = m.top.itemId
                    fireApi("rating", "get", "/api/player/ratings/" + m.top.kind + "/" + m.top.itemId, "")
                    fireApi("reviews", "get", "/api/player/reviews/" + m.top.kind + "/" + m.top.itemId + "?sort=" + m.reviewSort, "")
                else if tgt2.kind = "episode"
                    m.epRatings.Delete(tgt2.id)
                    dtFetchEpRating(tgt2.id)
                else if tgt2.kind = "season"
                    m.seasonRatingFor = -2
                    dtFetchSeasonRating()
                end if
            end if
        else
            if m.sheet <> invalid and m.sheet.kind = "composer"
                m.sheet.error = "Couldn't save your review. Try again."
                dtBuildSheet()
            end if
        end if
        return
    end if
end sub

' The progress landing, as the old build ran it
' (rememberResumePoint's resolution): a successful fetch
' resolves through the row, or through the fallback when
' there is no row; a FAILED fetch reads 0.
sub dtOnProgress(outcome as string, data as dynamic)
    key = m.progressInFlight
    m.progressInFlight = ""
    if key = "" then return
    fetched = (outcome = "success" and data <> invalid)
    prog = { has: false, positionSeconds: 0.0, finished: false }
    if fetched then prog = vdParseProgress(data)
    parts = key.Split(":")
    if m.top.kind = "movie"
        m.heroResumeMs = 0&
        if fetched then m.heroResumeMs = vdResumeFromProgress(prog, 0&)
        m.progressCache[key] = m.heroResumeMs
    else
        ep = focusedEpisode()
        hero = heroEpisode()
        if hero <> invalid and parts.Count() = 2 and parts[1] = hero.episode.idStr
            m.heroResumeMs = 0&
            if fetched then m.heroResumeMs = vdResumeFromProgress(prog, vdHeroFallbackMs(m.detail, hero.seasonNumber, hero.episode))
            m.progressCache[key] = m.heroResumeMs
        end if
        if ep <> invalid and parts.Count() = 2 and parts[1] = ep.idStr
            m.epResumeMs = 0&
            if fetched then m.epResumeMs = vdResumeFromProgress(prog, seasonEpFallback(ep))
            m.progressCache[key] = m.epResumeMs
        end if
    end if
    if m.loaded then dtBuildPage()
    if m.view = "season" then ensureEpProgress()
end sub

' The season view's focused-episode progress, fetched
' once the in-flight slot frees up.
sub ensureEpProgress()
    if m.view <> "season" then return
    ep = focusedEpisode()
    if ep = invalid or not ep.owned then return
    if m.progressCache.DoesExist("episode:" + ep.idStr) then return
    fetchProgress("episode", ep.idStr)
end sub

sub showLoadError()
    m.loadError = true
    m.loadingGroup.visible = false
    while m.errorGroup.getChildCount() > 0
        m.errorGroup.removeChildIndex(0)
    end while
    word = "movie"
    if m.top.kind = "show" then word = "show"
    g = uiGroup(0, 0)
    g.appendChild(uiLabel("Couldn't load this " + word, 156, 470, 1200, 60, 24, "bold", "0xFFFFFFFF", "left"))
    g.appendChild(uiLabel("Press OK to try again", 156, 540, 1200, 40, 14, "regular", "0xFFFFFF99", "left"))
    m.errorGroup.appendChild(g)
    m.errorGroup.visible = true
end sub

' The highlight as an episode ID: the explicit ID when
' one was carried, else the wrapper's conversion of the
' episode NUMBER through the initial season (needs the
' loaded show). 0 for none.
function effectiveHighlightId() as integer
    if m.top.highlightEpisodeId <> 0 then return m.top.highlightEpisodeId
    if m.top.highlightEpisodeNumber <> 0 and m.detail <> invalid
        return vdHighlightEpisodeIdFromNumber(m.detail, m.top.initialSeason, m.top.highlightEpisodeNumber)
    end if
    return 0
end function

sub onDetailLanded()
    m.loaded = true
    m.loadingGroup.visible = false
    kind = m.top.kind
    ' the design pass's fetches (PlayerApiClient): extras,
    ' versions, the title's rating + server reviews, the
    ' catalog + collections behind the discovery rails,
    ' and the request options the season view's request
    ' buttons read. All ApiTask calls; each landing rebuilds
    ' the page with what it has.
    fireApi("extras", "get", "/api/video/detail/" + kind + "/" + m.top.itemId + "/extras", "")
    fireApi("rating", "get", "/api/player/ratings/" + kind + "/" + m.top.itemId, "")
    fireApi("reviews", "get", "/api/player/reviews/" + kind + "/" + m.top.itemId + "?sort=" + m.reviewSort, "")
    fireApi("catalog", "get", "/api/player/video-catalog", "")
    fireApi("collections", "get", "/api/player/collections", "")
    if kind = "movie"
        fireApi("versions", "get", "/api/player/versions/movie/" + m.top.itemId, "")
    end if
    if kind = "show"
        fireApi("reqopts", "get", "/api/video/requests/options", "")
        ' the opening view: the highlight's season when the
        ' highlight names an episode in it, else the initial
        ' season when valid, else the show view
        m.view = "show"
        m.seasonTab = -1
        hl = effectiveHighlightId()
        if hl <> 0
            for each s in m.detail.seasons
                for each ep in s.episodes
                    if ep.id = hl then m.seasonTab = s.seasonNumber
                end for
            end for
        end if
        if m.seasonTab < 0 and m.top.initialSeason >= 0
            for each s in m.detail.seasons
                if s.seasonNumber = m.top.initialSeason then m.seasonTab = s.seasonNumber
            end for
        end if
        if m.seasonTab >= 0
            m.view = "season"
            enterSeason(m.seasonTab, false)
            startHeroProgress()
            return
        end if
    end if
    dtBuildBackdrop()
    dtBuildPage()
    startHeroProgress()
end sub

' The hero resume point: fetched for the movie, or for
' the show's hero episode (rememberResumePoint).
sub startHeroProgress()
    if m.top.kind = "movie"
        fetchProgress("movie", m.top.itemId)
    else
        hero = heroEpisode()
        if hero <> invalid
            m.heroResumeMs = vdResumePointMs(vdHeroFallbackMs(m.detail, hero.seasonNumber, hero.episode), false)
            fetchProgress("episode", hero.episode.idStr)
        end if
    end if
end sub

sub fetchProgress(itemType as string, itemId as string)
    key = itemType + ":" + itemId
    if m.progressCache.DoesExist(key)
        cached = m.progressCache[key]
        if itemType = "movie" or itemId = heroEpisodeIdStr() then m.heroResumeMs = cached
        ep = focusedEpisode()
        if ep <> invalid and itemId = ep.idStr then m.epResumeMs = cached
        return
    end if
    if m.progressInFlight <> "" then return
    m.progressInFlight = key
    fireApi("progress", "get", "/api/player/progress?item_type=" + itemType + "&item_id=" + itemId, "")
end sub

function heroEpisodeIdStr() as string
    hero = heroEpisode()
    if hero = invalid then return ""
    return hero.episode.idStr
end function

' The show hero's playable: {seasonNumber, episode} from
' vdFirstPlayable, or invalid when nothing is owned.
function heroEpisode() as object
    if m.detail = invalid or m.top.kind <> "show" then return invalid
    return vdFirstPlayable(m.detail)
end function

' The season view's focused episode + its season.
function focusedEpisode() as object
    if m.detail = invalid then return invalid
    s = currentSeason()
    if s = invalid then return invalid
    for each ep in s.episodes
        if ep.id = m.focusEpId then return ep
    end for
    return invalid
end function

function currentSeason() as object
    if m.detail = invalid then return invalid
    if not m.detail.DoesExist("seasons") or m.detail.seasons = invalid then return invalid
    for each s in m.detail.seasons
        if s.seasonNumber = m.seasonTab then return s
    end for
    return invalid
end function

' The season view's resume fallback for an episode: the
' nextUp offset when the server's resume pick names it.
function seasonEpFallback(ep as object) as longinteger
    s = currentSeason()
    if s = invalid then return 0&
    return vdNextUpOffsetMs(m.detail, s.seasonNumber, ep)
end function

' ------------------------------------------------------------ catalog decode + discovery

' The catalog decode runs on the shared CatalogDecodeTask:
' hmDecodeCatalog walks the whole library, and on a large
' one it blows the render thread's watchdog (the Home
' kill, Dec 11 2026). The discovery rails wait for it.
sub dtStartCatalogDecode(data as dynamic)
    task = CreateObject("roSGNode", "CatalogDecodeTask")
    if task = invalid
        m.catalog = hmDecodeCatalog(data)
        m.catalogReady = true
        dtOnCatalogReady()
        return
    end if
    m.top.appendChild(task)
    task.observeField("done", "dtOnDecodeDone")
    task.catalogData = data
    m.decodeTask = task
    task.control = "RUN"
end sub

sub dtOnDecodeDone(event as object)
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid then task = m.decodeTask
    if task = invalid then return
    if not rkSameNode(task, m.decodeTask)
        ' a superseded decode (a reset stopped tracking
        ' it): drop it without applying anything
        m.top.removeChild(task)
        return
    end if
    m.decodeTask = invalid
    m.top.removeChild(task)
    if m.revoked then return
    m.catalog = task.catalogOut
    m.catalogReady = true
    dtOnCatalogReady()
end sub

' The decoded catalog names the show's own TMDB id (the
' episode requests ride it, as Android's HomeWarmCache
' lookup does) and unlocks the featured-people fetches.
sub dtOnCatalogReady()
    if m.top.kind = "show" and m.catalog <> invalid
        for each sh in m.catalog.shows
            if hmIdStr(sh.id) = m.top.itemId then m.showTmdbId = sh.tmdbId
        end for
    end if
    if not m.discBuilt and m.discPending = 0
        jobWord = "Director"
        if m.top.kind = "show" then jobWord = "Creator"
        featured = vdFeaturedPeople(m.detail, jobWord)
        for each ref in featured
            pid = iplIntStr(ref.tmdbId)
            if not m.people.DoesExist(pid)
                m.discPending = m.discPending + 1
                fireApi("person:" + pid, "get", "/api/video/person/" + pid, "")
            end if
        end for
    end if
    dtTryDiscovery()
end sub

' rememberRelatedDiscoveryRails waits for the catalog,
' the collections and every featured person's filmography
' before it builds; the rails then render (owned cut).
sub dtTryDiscovery()
    if m.discBuilt then return
    if not m.loaded or m.detail = invalid then return
    if m.extras = invalid then return
    if not m.catalogReady then return
    if not m.collLanded then return
    if m.discPending > 0 then return
    m.discBuilt = true
    coll = invalid
    if m.extras <> invalid and m.extras.hasCollection then coll = m.extras.collection
    rails = vdDiscoveryRails(m.top.kind, m.detail.id, m.detail, coll, m.catalog, m.collections, m.people, m.baseUrl)
    m.discoveryRails = vdOwnedDiscoveryRails(rails)
    dtBuildPage()
end sub

' The focused episode's own rating (its server badge, its
' Rate button, its composer seed): one fetch per episode,
' cached; the hub must be alive (the title rating landed).
sub dtFetchEpRating(epIdStr as string)
    if m.ratingsGone or m.titleRating = invalid then return
    if epIdStr = "" or m.epRatings.DoesExist(epIdStr) then return
    if m.epRatingBusy <> "" then return
    m.epRatingBusy = epIdStr
    fireApi("eprating:" + epIdStr, "get", "/api/player/ratings/episode/" + epIdStr, "")
end sub

' The current season's rating (its More menu's Rate row).
sub dtFetchSeasonRating()
    if m.ratingsGone or m.titleRating = invalid then return
    s = currentSeason()
    if s = invalid or s.id <= 0 then return
    if m.seasonRatingFor = m.seasonTab then return
    fireApi("seasrating", "get", "/api/player/ratings/season/" + iplIntStr(s.id), "")
end sub

' ------------------------------------------------------------ backdrop

' The backdrop (TvBackdropArt): the art's top-right
' 0.78 x 0.80, washed to the ambient by the baked gradient
' stack (Home's idiom: grad_spot_h + grad_spot_v_black +
' grad_spot_v_amb over the full frame). The whole stack
' fades to 0.22 once the page scrolls past 140 dp
' (dtApplyScroll).
sub dtBuildBackdrop()
    while m.bgGroup.getChildCount() > 0
        m.bgGroup.removeChildIndex(0)
    end while
    d = m.detail
    if d = invalid then return
    url = ""
    if d.hasBackdrop
        if m.top.kind = "movie" then url = hmMovieBackdropW(m.baseUrl, d.id, 1920) else url = hmShowBackdropW(m.baseUrl, d.id, 1920)
    else
        if m.top.kind = "movie" then url = hmMoviePosterW(m.baseUrl, d.id, 600) else url = hmShowPosterW(m.baseUrl, d.id, 600)
    end if
    g = uiGroup(0, 0)
    bd = CreateObject("roSGNode", "Poster")
    bd.translation = [422, 0]
    bd.width = 1498
    bd.height = 864
    bd.loadDisplayMode = "scaleToFill"
    rkArt(bd, url)
    g.appendChild(bd)
    g.appendChild(uiGradient("grad_spot_h", 0, 0, 1920, 1080, m.ambient))
    g.appendChild(uiGradient("grad_spot_v_black", 0, 0, 1920, 1080, "0x000000FF"))
    g.appendChild(uiGradient("grad_spot_v_amb", 0, 0, 1920, 1080, m.ambient))
    m.bgGroup.appendChild(g)
    m.backdropGroup = g
    dtApplyScroll()
end sub

' ------------------------------------------------------------ draw helpers

' Greedy word-wrap line count at a uiTextWidth measure —
' the layout heights the page reserves before it draws.
function dtWrapCount(text as string, sp as float, weight as string, w as integer) as integer
    if text = "" then return 0
    words = text.Split(" ")
    lines = 1
    cur = 0
    spaceW = uiTextWidth(" ", sp, weight)
    for each word in words
        ww = uiTextWidth(word, sp, weight)
        if cur = 0
            cur = ww
        else if cur + spaceW + ww <= w
            cur = cur + spaceW + ww
        else
            lines = lines + 1
            cur = ww
        end if
    end for
    return lines
end function

' One star at a fill of 0, 0.5 or 1 (StarsDisplay /
' StarPicker): the half rides a clipped group.
sub dtStar(parent as object, x as integer, y as integer, size as integer, fill as float, gold as string, emptyColor as string)
    if fill >= 1.0
        parent.appendChild(uiIcon("star", x, y, size, gold))
    else if fill <= 0.0
        parent.appendChild(uiIcon("star_border", x, y, size, emptyColor))
    else
        parent.appendChild(uiIcon("star_border", x, y, size, emptyColor))
        clip = uiGroup(x, y)
        clip.clippingRect = [0, 0, int(size / 2), size]
        clip.appendChild(uiIcon("star", 0, 0, size, gold))
        parent.appendChild(clip)
    end if
end sub

' A row of five stars for a value (-1 draws all empty).
sub dtStars(parent as object, x as integer, y as integer, size as integer, gap as integer, value as float)
    for i = 0 to 4
        f = 0.0
        if value > 0 then f = vdStarFill(value, i)
        dtStar(parent, x + i * (size + gap), y, size, f, "0xFBBF24FF", "0xFFFFFF40")
    end for
end sub

' A section title at the gutter (TvSectionTitle, 17 sp
' Bold) with an optional dimmer caption riding after it.
sub dtSectionTitle(parent as object, y as integer, text as string, caption as string, captionColor as string)
    parent.appendChild(uiLabel(text, 156, y, 900, 42, 17, "bold", "0xFFFFFFFF", "left"))
    if caption <> ""
        tw = uiTextWidth(text, 17, "bold")
        parent.appendChild(uiLabel(caption, 156 + tw + 12, y + 6, 900, 32, 12.5, "regular", captionColor, "left"))
    end if
end sub

' The hero meta row (TvMetaRow): the meta words, the
' bordered content-rating box, the watched pill. Returns
' nothing; the row is 34 px tall at y.
sub dtDrawMetaRow(parent as object, y as integer, meta as string, contentRating as string, watched as boolean)
    x = 156
    if meta <> ""
        parent.appendChild(uiLabel(meta, x, y, 1100, 34, 13.5, "semibold", "0xFFFFFFE0", "left"))
        x = x + uiTextWidth(meta, 13.5, "semibold") + 20
    end if
    if contentRating <> ""
        bw = uiTextWidth(contentRating, 11, "bold") + 24
        parent.appendChild(uiRing(x, y + 3, bw, 28, 8, 2, "0xFFFFFF73"))
        parent.appendChild(uiLabel(contentRating, x, y + 3, bw, 28, 11, "bold", "0xFFFFFFFF", "center"))
        x = x + bw + 20
    end if
    if watched
        tw = uiTextWidth("Watched", 10.5, "bold")
        bw2 = 16 + 24 + 8 + tw + 16
        parent.appendChild(uiRound(x, y + 1, bw2, 32, 16, "0x22C55E38"))
        parent.appendChild(uiRing(x, y + 1, bw2, 32, 16, 2, "0x22C55E8C"))
        parent.appendChild(uiIcon("check", x + 16, y + 5, 24, "0x4ADE80FF"))
        parent.appendChild(uiLabel("Watched", x + 48, y + 1, tw + 4, 32, 10.5, "bold", "0x86EFACFF", "left"))
    end if
end sub

' The scores row (TvTitleStars): the server score badge
' FIRST (TvServerScoreBadge), then the drawn external
' badges (TvScoresRow) — the IMDb and Metacritic boxes,
' the Rotten Tomatoes disc, the TMDB star.
' 30 px tall at y.
sub dtDrawScoresRow(parent as object, y as integer, d as object)
    x = 156
    if m.titleRating <> invalid and not m.ratingsGone
        avg = vdStarAverageText(m.titleRating.server)
        if avg <> ""
            parent.appendChild(uiIcon("star", x, y + 1, 28, "0xFBBF24FF"))
            parent.appendChild(uiLabel(avg, x + 38, y, 80, 30, 13, "bold", "0xFFFFFFEB", "left"))
            ax = x + 38 + uiTextWidth(avg, 13, "bold") + 12
            cap = "On your server · " + iplIntStr(m.titleRating.server.count)
            parent.appendChild(uiLabel(cap, ax, y + 3, 500, 26, 11, "semibold", "0x9AA0AAFF", "left"))
            x = ax + uiTextWidth(cap, 11, "semibold") + 28
        end if
    end if
    scores = vdScores(d.imdbRating, d.rtRating, d.metacritic, d.rating)
    for each s in scores
        if s.source = "IMDb"
            bw = uiTextWidth("IMDb", 9.5, "black") + 16
            parent.appendChild(uiRound(x, y + 2, bw, 26, 8, "0xF5C518FF"))
            parent.appendChild(uiLabel("IMDb", x, y + 2, bw, 26, 9.5, "black", "0x000000FF", "center"))
            x = x + bw + 10
        else if s.source = "Rotten Tomatoes"
            discColor = "0x7BC043FF"
            if s.good then discColor = "0xFA320AFF"
            parent.appendChild(uiRound(x, y + 2, 26, 26, 12, discColor))
            x = x + 26 + 10
        else if s.source = "Metacritic"
            mcColor = "0xFF0000FF"
            mcVal = val(s.value)
            if mcVal >= 61 then mcColor = "0x66CC33FF" else if mcVal >= 40 then mcColor = "0xFFCC33FF"
            bw = uiTextWidth("MC", 9.5, "black") + 16
            parent.appendChild(uiRound(x, y + 2, bw, 26, 8, mcColor))
            parent.appendChild(uiLabel("MC", x, y + 2, bw, 26, 9.5, "black", "0x000000FF", "center"))
            x = x + bw + 10
        else if s.source = "TMDB"
            parent.appendChild(uiIcon("star", x, y + 1, 28, "0xFBBF24FF"))
            x = x + 28 + 10
        end if
        parent.appendChild(uiLabel(s.value, x, y, 120, 30, 13, "bold", "0xFFFFFFEB", "left"))
        x = x + uiTextWidth(s.value, 13, "bold") + 28
    end for
end sub

function dtHasScores(d as object) as boolean
    if vdScores(d.imdbRating, d.rtRating, d.metacritic, d.rating).Count() > 0 then return true
    if m.titleRating <> invalid and not m.ratingsGone
        if vdStarAverageText(m.titleRating.server) <> "" then return true
    end if
    return false
end function

' ------------------------------------------------------------ page build

' The whole page, rebuilt whenever data lands (the port's
' established shape: the old screen rebuilt its rows on
' every landing too). Sections stack from the top padding
' with Android's per-variant spacing between them.
sub dtBuildPage()
    if not m.loaded or m.detail = invalid then return
    while m.contentGroup.getChildCount() > 0
        m.contentGroup.removeChildIndex(0)
    end while
    ' the season hero group died with the cleared page;
    ' dtBuildSeasonMain re-registers it when it builds
    m.seasonHeroGroup = invalid
    m.rows = []
    spacing = 52
    if m.top.kind = "show" then spacing = 44
    y = 56
    if m.top.kind = "show"
        y = dtBuildTabsSection(y)
        y = y + spacing
    end if
    if m.view = "season"
        y = dtBuildSeasonMain(y)
    else
        y = dtBuildHeroSection(y)
    end if
    ' m.view starts "show" on every page: a movie's detail has no seasons
    hasSeasons = m.top.kind = "show" and m.detail.DoesExist("seasons") and m.detail.seasons <> invalid
    if hasSeasons then hasSeasons = m.detail.seasons.Count() > 0
    if m.view = "show" and hasSeasons
        y = y + spacing
        y = dtBuildSeasonsSection(y)
    end if
    castCount = 0
    if m.top.kind = "movie" then castCount = vdMovieCastAndCrew(m.detail).Count() else castCount = m.detail.cast.Count()
    if castCount > 0
        y = y + spacing
        y = dtBuildCastSection(y)
    end if
    if m.view <> "season"
        if m.reviewsPage <> invalid and vdShowReviewsSection(m.reviewsPage)
            y = y + spacing
            y = dtBuildReviewsSection(y)
        end if
        if m.extras <> invalid and m.extras.reviews.Count() > 0
            y = y + spacing
            y = dtBuildTmdbRail(y)
        end if
        if m.extras <> invalid and m.extras.videos.Count() > 0
            y = y + spacing
            y = dtBuildExtrasRail(y)
        end if
        for each rail in m.discoveryRails
            y = y + spacing
            y = dtBuildPosterRail(y, rail, "discovery")
        end for
        y = y + dtFranchiseAndSimilar(y, spacing)
    end if
    m.contentH = y
    dtResolveFocus()
    dtApplyFocus()
end sub

' The franchise + similar rails ride the extras payload
' (not the discovery builder): franchise first (movies,
' from the collection), then More Like This.
function dtFranchiseAndSimilar(y as integer, spacing as integer) as integer
    if m.extras = invalid then return 0
    used = 0
    ' Android's gate: the franchise rail shows only when
    ' the collection holds more than this one film
    if m.top.kind = "movie" and m.extras.hasCollection and m.extras.collection.items.Count() > 1
        rail = dtFranchiseRail()
        if rail <> invalid
            y = y + spacing
            used = used + spacing
            h = dtBuildPosterRail(y, rail, "franchise")
            used = used + (h - y)
            y = h
        end if
    end if
    sim = vdSimilarList(m.extras)
    if sim.Count() > 0
        rail2 = dtSimilarRail(sim)
        y = y + spacing
        used = used + spacing
        h2 = dtBuildPosterRail(y, rail2, "similar")
        used = used + (h2 - y)
    end if
    return used
end function

' The franchise rail in the discovery card shape: items
' sorted by year (the builder's franchise order), owned
' resolved through the payload's library ids.
function dtFranchiseRail() as object
    col = m.extras.collection
    wrapped = []
    wi = 0
    for each t in col.items
        yk = t.yearText
        if yk = "" then yk = "9999"
        wrapped.Push({ s: yk, idx: wi, item: t })
        wi = wi + 1
    end for
    wrapped = vdStableSort(wrapped, "strkey", {})
    items = []
    for each wr in wrapped
        t = wr.item
        ckind = "movie"
        if t.kind = "show" or t.kind = "tv" then ckind = "show"
        art = ""
        if t.libraryId >= 0 then art = hmMoviePosterW(m.baseUrl, t.libraryId, 500) else art = hmResolveArtwork(m.baseUrl, t.poster)
        items.Push(vdDiscoveryCard("fr-" + iplIntStr(t.tmdbId), ckind, t.libraryId, t.tmdbId, t.title, t.yearText, art))
    end for
    if items.Count() = 0 then return invalid
    name = col.name
    if name = "" then name = "Franchise Collection"
    return { key: "franchise", title: name, caption: "· " + iplIntStr(items.Count()) + " films in franchise", items: items }
end function

function dtSimilarRail(sim as object) as object
    items = []
    for each t in sim
        ckind = "movie"
        if t.kind = "show" or t.kind = "tv" then ckind = "show"
        art = ""
        if t.libraryId >= 0
            if ckind = "movie" then art = hmMoviePosterW(m.baseUrl, t.libraryId, 500) else art = hmShowPosterW(m.baseUrl, t.libraryId, 500)
        else
            art = hmResolveArtwork(m.baseUrl, t.poster)
        end if
        items.Push(vdDiscoveryCard("sim-" + ckind + "-" + iplIntStr(t.tmdbId), ckind, t.libraryId, t.tmdbId, t.title, t.yearText, art))
    end for
    caption = "· Recommended & similar"
    if m.top.kind = "show" then caption = "· Recommended & similar series"
    return { key: "similar", title: "More Like This", caption: caption, items: items }
end function

' ------------------------------------------------------------ hero sections

' The movie / show hero (TvCinemaMovieDetail /
' TvCinemaShowDetail): logo, meta, scores, the focusable
' synopsis, the credit line, the button row with the media
' chips riding its right end (movies).
function dtBuildHeroSection(y as integer) as integer
    d = m.detail
    g = m.contentGroup
    top = y
    ' logo or the text title
    logoUrl = hmResolveArtwork(m.baseUrl, d.logo)
    logoH = 168
    if m.top.kind = "show" then logoH = 152
    if logoUrl <> ""
        logo = CreateObject("roSGNode", "Poster")
        logo.translation = [156, y]
        logo.width = 806
        logo.height = logoH
        logo.loadDisplayMode = "scaleToFit"
        rkArt(logo, logoUrl)
        g.appendChild(logo)
        y = y + logoH
    else
        lines = dtWrapCount(d.title, 30, "extrabold", 806)
        if lines > 2 then lines = 2
        if lines < 1 then lines = 1
        g.appendChild(uiParagraph(d.title, 156, y, 806, 30, 40, 2, "extrabold", "0xFFFFFFFF"))
        y = y + lines * 80
    end if
    y = y + 20
    ' meta row
    meta = ""
    if m.top.kind = "movie" then meta = vdMovieMetaLine(d) else meta = vdShowMetaLine(d)
    watched = false
    if m.top.kind = "movie" then watched = m.movieWatched else watched = vdShowWatched(d, m.overrides)
    dtDrawMetaRow(g, y, meta, d.contentRating, watched)
    y = y + 34
    ' scores
    if dtHasScores(d)
        y = y + 20
        dtDrawScoresRow(g, y, d)
        y = y + 30
    end if
    ' synopsis (its own focus stop)
    if d.overview <> ""
        y = y + 20
        lines2 = dtWrapCount(d.overview, 14, "regular", 1075 - 24)
        if lines2 > 3 then lines2 = 3
        synH = lines2 * 40 + 16
        bg = uiRound(156, y, 1075, synH, 16, "0xFFFFFFFF")
        bg.opacity = 0.0
        g.appendChild(bg)
        g.appendChild(uiParagraph(d.overview, 168, y + 8, 1051, 14, 20, 3, "regular", "0xFFFFFFE0"))
        m.rows.Push({ id: "synopsis", section: "hero", y: y, height: synH, nodes: [{ kind: "synopsis", group: g, bg: bg }], inner: invalid, winR: 1848 })
        y = y + synH
    end if
    ' credit line
    credit = ""
    if m.top.kind = "movie" then credit = vdMovieCreditLine(d) else credit = vdShowCreditLine(d)
    if credit <> ""
        y = y + 20
        g.appendChild(uiLabel(credit, 156, y, 1190, 30, 12.5, "regular", "0xFFFFFF99", "left"))
        y = y + 30
    end if
    ' buttons (+ the movie's media chips)
    y = y + 20
    chips = []
    if m.top.kind = "movie" then chips = vdMediaChips(d.files, d.subtitleLangs)
    dtBuildButtonsRow(y, dtButtonDefs(), chips)
    y = y + 68
    return y
end function

' The season view's single column (TvShowSeasonView):
' the season hero, the episode strip, the season buttons,
' 14 dp apart inside the column.
function dtBuildSeasonMain(y as integer) as integer
    s = currentSeason()
    ep = focusedEpisode()
    if s = invalid or ep = invalid then return y
    ' the hero rides in its own group so a strip focus
    ' change can repaint just it (dtRepaintSeasonFocus)
    heroGroup = uiGroup(0, 0)
    m.contentGroup.appendChild(heroGroup)
    m.seasonHeroGroup = heroGroup
    m.seasonHeroY = y
    y = dtDrawSeasonHero(heroGroup, y)
    ' the strip
    y = y + 28
    y = dtBuildStripRow(y)
    ' the season buttons (+ the single resolution chip)
    y = y + 28
    chips = []
    rl = vdResolutionLabel(ep.resolution)
    if rl <> "" then chips.Push(rl)
    dtBuildButtonsRow(y, dtSeasonButtonDefs(), chips)
    y = y + 68
    return y
end function

' The season hero block (small logo or the show title,
' the focused episode's title, its meta row + badges,
' the overview reserve) drawn into g at y; returns the
' y below the block. The block's height never depends
' on the episode (logo vs title is the show's, the
' overview always reserves three lines), so repainting
' it in place cannot move the strip or the buttons.
function dtDrawSeasonHero(g as object, y as integer) as integer
    d = m.detail
    s = currentSeason()
    ep = focusedEpisode()
    if s = invalid or ep = invalid then return y
    ' small logo or the show title
    logoUrl = hmResolveArtwork(m.baseUrl, d.logo)
    if logoUrl <> ""
        logo = CreateObject("roSGNode", "Poster")
        logo.translation = [156, y]
        logo.width = 576
        logo.height = 104
        logo.loadDisplayMode = "scaleToFit"
        rkArt(logo, logoUrl)
        g.appendChild(logo)
        y = y + 104
    else
        g.appendChild(uiLabel(d.title, 156, y, 1000, 58, 24, "extrabold", "0xFFFFFFFF", "left"))
        y = y + 58
    end if
    y = y + 16
    ' the focused episode's title
    g.appendChild(uiLabel(epTitle(ep), 156, y, 1190, 46, 19, "bold", "0xFFFFFFFF", "left"))
    y = y + 46 + 8
    ' its meta row: the meta words, the show's rating box,
    ' the episode's TMDB + server badges, the watched word
    x = 156
    meta = vdEpisodeMetaLine(s, ep)
    g.appendChild(uiLabel(meta, x, y, 900, 30, 12.5, "semibold", "0xFFFFFFD1", "left"))
    x = x + uiTextWidth(meta, 12.5, "semibold") + 20
    if d.contentRating <> ""
        bw = uiTextWidth(d.contentRating, 10, "bold") + 20
        g.appendChild(uiRing(x, y + 3, bw, 24, 8, 2, "0xFFFFFF73"))
        g.appendChild(uiLabel(d.contentRating, x, y + 3, bw, 24, 10, "bold", "0xFFFFFFFF", "center"))
        x = x + bw + 20
    end if
    if ep.rating > 0
        g.appendChild(uiIcon("star", x, y + 3, 24, "0xFBBF24FF"))
        g.appendChild(uiLabel(hmFormatRating1(ep.rating), x + 32, y, 70, 30, 12.5, "bold", "0xFFFFFFEB", "left"))
        x = x + 32 + uiTextWidth(hmFormatRating1(ep.rating), 12.5, "bold") + 20
    end if
    epRating = invalid
    if m.epRatings.DoesExist(ep.idStr) then epRating = m.epRatings[ep.idStr]
    if epRating <> invalid
        avg = vdStarAverageText(epRating.server)
        if avg <> ""
            g.appendChild(uiIcon("star", x, y + 3, 24, "0xFBBF24FF"))
            g.appendChild(uiLabel(avg, x + 32, y, 70, 30, 12.5, "bold", "0xFFFFFFEB", "left"))
            ax = x + 32 + uiTextWidth(avg, 12.5, "bold") + 10
            g.appendChild(uiLabel("On your server · " + iplIntStr(epRating.server.count), ax, y + 2, 460, 26, 11, "semibold", "0x9AA0AAFF", "left"))
            x = ax + uiTextWidth("On your server · " + iplIntStr(epRating.server.count), 11, "semibold") + 20
        end if
    end if
    if vdIsEpWatched(ep, m.overrides)
        g.appendChild(uiLabel("Watched", x, y + 2, 160, 28, 11.5, "bold", "0x86EFACFF", "left"))
    end if
    y = y + 30 + 12
    ' the overview: exactly three lines reserved
    if ep.overview <> ""
        g.appendChild(uiParagraph(ep.overview, 156, y, 1075, 13.5, 19, 3, "regular", "0xFFFFFFDB"))
    end if
    y = y + 114
    return y
end function

' ------------------------------------------------------------ tabs

' The season tabs (TvTab row): "Show" + one pill per
' season in the TV order, in a row that itself maxes at
' 440 dp wide.
function dtBuildTabsSection(y as integer) as integer
    clip = uiGroup(0, y)
    clip.clippingRect = [0, 0, 1920, 50]
    m.contentGroup.appendChild(clip)
    inner = uiGroup(0, 0)
    clip.appendChild(inner)
    items = [{ label: "Show", season: -1 }]
    ordered = vdOrderedSeasons(m.detail.seasons)
    for each s in ordered
        items.Push({ label: vdSeasonLabel(s), season: s.seasonNumber })
    end for
    nodes = []
    x = 156
    for i = 0 to items.Count() - 1
        it = items[i]
        w = uiTextWidth(it.label, 12.5, "semibold") + 48
        pill = uiGroup(x, 0)
        bg = uiRound(0, 0, w, 50, 24, "0x00000000")
        pill.appendChild(bg)
        ring = uiRing(0, 0, w, 50, 24, 2, "0xFFFFFF8C")
        ring.visible = false
        pill.appendChild(ring)
        lab = uiLabel(it.label, 0, 0, w, 50, 12.5, "semibold", "0xFFFFFFA8", "center")
        pill.appendChild(lab)
        inner.appendChild(pill)
        nodes.Push({ kind: "tab", group: pill, bg: bg, ring: ring, label: lab, season: it.season, x: x, w: w })
        x = x + w + 8
    end for
    m.rows.Push({ id: "tabs", section: "tabs", y: y, height: 50, nodes: nodes, inner: inner, winR: 1036 })
    return y + 50
end function

' ------------------------------------------------------------ buttons

' The hero button row (TvHeroButton): circular icon pills
' that grow their label on focus (the primary and an
' already-rated Rate always show theirs), white + ink +
' the AccentLight ring at 1.08 scale when focused. The
' media chips ride the row's right end, unfocusable.
sub dtBuildButtonsRow(y as integer, defs as object, chips as object)
    g = uiGroup(0, y)
    m.contentGroup.appendChild(g)
    nodes = dtFillButtonsGroup(g, defs, chips)
    section = "hero"
    if m.view = "season" then section = "seasonmain"
    m.rows.Push({ id: "buttons", section: section, y: y, height: 68, nodes: nodes, inner: invalid, group: g, winR: 1848 })
end sub

' Fill a buttons row's group (the buttons + the
' right-aligned chips) and return its node list; split
' out so the season view can refill its row in place
' when the focused episode changes (dtRepaintSeasonFocus)
' instead of rebuilding the whole page.
function dtFillButtonsGroup(g as object, defs as object, chips as object) as object
    nodes = []
    for each def in defs
        btn = uiGroup(0, 0)
        bg = uiRound(0, 0, 68, 68, 32, "0xFFFFFF1F")
        btn.appendChild(bg)
        ' the primary's resting 1 dp AccentLight border
        ringEdge = uiRing(0, 0, 68, 68, 32, 2, m.theme.accent_light)
        ringEdge.visible = false
        btn.appendChild(ringEdge)
        ' the focus ring (2.5 dp AccentLight)
        ring = uiRing(0, 0, 68, 68, 32, 5, m.theme.accent_light)
        ring.visible = false
        btn.appendChild(ring)
        icon = uiIcon(def.icon, 17, 17, 34, "0xFFFFFFFF")
        btn.appendChild(icon)
        lab = uiLabel(def.label, 61, 0, 300, 68, 12, "bold", "0xFFFFFFFF", "left")
        btn.appendChild(lab)
        btn.scaleRotateCenter = [34, 34]
        g.appendChild(btn)
        wLabel = 84 + uiTextWidth(def.label, 12, "bold")
        nodes.Push({ kind: "button", group: btn, bg: bg, ring: ring, ringEdge: ringEdge, icon: icon, label: lab, def: def, x: 0, wRest: 68, wLabel: wLabel })
    end for
    ' the chips, right-aligned on the row
    if chips.Count() > 0
        widths = []
        total = 0
        for ci = 0 to chips.Count() - 1
            iconName = dtChipIcon(chips[ci], ci)
            cw = 32 + uiTextWidth(chips[ci], 11.5, "semibold") + 16
            if iconName <> "" then cw = cw + 34
            widths.Push(cw)
            total = total + cw
            if ci > 0 then total = total + 16
        end for
        cx = 1848 - total
        for ci = 0 to chips.Count() - 1
            cw = widths[ci]
            g.appendChild(uiRound(cx, 14, cw, 40, 12, "0x0000006B"))
            g.appendChild(uiRing(cx, 14, cw, 40, 12, 2, "0xFFFFFF1A"))
            lx = cx + 16
            iconName = dtChipIcon(chips[ci], ci)
            if iconName <> ""
                g.appendChild(uiIcon(iconName, lx, 21, 26, "0xFFFFFFCC"))
                lx = lx + 34
            end if
            g.appendChild(uiLabel(chips[ci], lx, 14, cw, 40, 11.5, "semibold", "0xFFFFFFE6", "left"))
            cx = cx + cw + 16
        end for
    end if
    return nodes
end function

' TvMediaChips' icon rule: CC for the subtitles chip, the
' speaker for the audio chip (second, or an AAC / Stereo /
' surround label), nothing for the versions chip, the
' camera otherwise.
function dtChipIcon(label as string, idx as integer) as string
    if instr(1, label, "subtitles") > 0 then return "closed_caption"
    if right(label, 9) = " versions" then return ""
    if idx = 1 or instr(1, label, "AAC") > 0 or instr(1, label, "Stereo") > 0 or instr(1, label, ".1") > 0 then return "volume_up"
    return "videocam"
end function

' Lay the button row out for a focus index: the focused
' button (and every always-labelled one) shows its label;
' widths and x positions follow.
sub dtLayoutButtons(row as object, focusIdx as integer, rowFocused as boolean)
    x = 156
    for ni = 0 to row.nodes.Count() - 1
        nd = row.nodes[ni]
        def = nd.def
        focused = rowFocused and ni = focusIdx
        labelled = def.alwaysLabel or def.primary or focused
        w = nd.wRest
        if labelled then w = nd.wLabel
        nd.group.translation = [x, 0]
        nd.group.scaleRotateCenter = [w / 2, 34]
        ' the hero button's focus scale animates
        ' (TvDetailParts.kt:201, tween 150)
        if focused then anScaleTo(nd.group, 1.08, 150.0) else anScaleTo(nd.group, 1.0, 150.0)
        ' the 9-patch posters carry their size in fields:
        ' widen them in place for the grown label
        nd.bg.width = w
        nd.ring.width = w
        nd.ring.visible = focused
        nd.ringEdge.width = w
        uiTint(nd.ringEdge, thAlpha(m.theme.accent_light, "8C"))
        nd.ringEdge.visible = (def.primary and not focused)
        nd.label.visible = labelled
        nd.label.width = w - 70
        if focused
            uiTint(nd.bg, "0xFFFFFFFF")
            uiTint(nd.icon, m.theme.ink)
            nd.label.color = m.theme.ink
        else if def.primary
            uiTint(nd.bg, m.theme.accent)
            uiTint(nd.icon, "0xFFFFFFFF")
            nd.label.color = "0xFFFFFFFF"
        else if def.active
            uiTint(nd.bg, thAlpha(m.theme.accent, "52"))
            uiTint(nd.icon, m.theme.accent_light)
            nd.label.color = m.theme.accent_light
        else
            uiTint(nd.bg, "0xFFFFFF1F")
            uiTint(nd.icon, "0xFFFFFFFF")
            nd.label.color = "0xFFFFFFFF"
        end if
        nd.x = x
        x = x + w + 20
    end for
end sub

' ------------------------------------------------------------ button defs

' The hero buttons (TvCinemaMovieDetail / TvCinemaShowDetail):
' Play (its label is the resume label when resuming),
' Start over (only when resuming), Trailer, Versions
' (movies with several), Watchlist, Rate, Watched, More.
' Guests lose Watchlist + Watched (Android's rule).
function dtButtonDefs() as object
    defs = []
    d = m.detail
    guest = m.top.guestFlag
    hasPlay = false
    if m.top.kind = "movie"
        playLabel = "Play"
        if m.heroResumeMs > 0 then playLabel = vdResumeLabel(m.heroResumeMs)
        defs.Push({ id: "play", label: playLabel, icon: "play_arrow", primary: true, active: false, alwaysLabel: true })
        hasPlay = true
        if m.heroResumeMs > 0 then defs.Push({ id: "startover", label: "Start over", icon: "replay", primary: false, active: false, alwaysLabel: false })
    else
        hero = heroEpisode()
        if hero <> invalid
            ep = hero.episode
            se = "S" + iplIntStr(hero.seasonNumber) + " E" + iplIntStr(ep.episodeNumber)
            playLabel = "Play " + se
            if m.heroResumeMs > 0 then playLabel = "Resume " + vdClock(m.heroResumeMs) + " · " + se
            defs.Push({ id: "play", label: playLabel, icon: "play_arrow", primary: true, active: false, alwaysLabel: true })
            hasPlay = true
            if m.heroResumeMs > 0 then defs.Push({ id: "startover", label: "Start over", icon: "replay", primary: false, active: false, alwaysLabel: false })
        end if
    end if
    if m.extras <> invalid and m.extras.hasTrailer
        defs.Push({ id: "trailer", label: "Trailer", icon: "theaters", primary: false, active: false, alwaysLabel: false })
    end if
    if m.top.kind = "movie" and m.versions.Count() > 1
        defs.Push({ id: "versions", label: iplIntStr(m.versions.Count()) + " versions", icon: "layers", primary: false, active: false, alwaysLabel: false })
    end if
    if not guest
        wlLabel = "Watchlist"
        wlIcon = "bookmark_add"
        if m.inWatchlist
            wlLabel = "In watchlist"
            wlIcon = "bookmark_added"
        end if
        ' with nothing playable the watchlist takes the
        ' first focus slot, and with it the primary
        ' silhouette Android gives that slot (Accent
        ' fill, label shown)
        defs.Push({ id: "watchlist", label: wlLabel, icon: wlIcon, primary: not hasPlay, active: m.inWatchlist, alwaysLabel: false })
    end if
    if m.titleRating <> invalid and not m.ratingsGone and m.titleRating.can.rate
        has = m.titleRating.hasRating
        rateIcon = "star_border"
        if has then rateIcon = "star"
        defs.Push({ id: "rate", label: vdRateButtonText(has, m.titleRating.rating), icon: rateIcon, primary: false, active: has, alwaysLabel: has })
    end if
    if not guest
        watched = false
        if m.top.kind = "movie" then watched = m.movieWatched else watched = vdShowWatched(d, m.overrides)
        wLabel = "Mark watched"
        wIcon = "check"
        if watched
            wLabel = "Watched"
            wIcon = "check_circle"
        end if
        defs.Push({ id: "watched", label: wLabel, icon: wIcon, primary: false, active: watched, alwaysLabel: false })
    end if
    defs.Push({ id: "more", label: "More", icon: "more_horiz", primary: false, active: false, alwaysLabel: false })
    return defs
end function

' The season buttons (TvSeasonButtons) for the FOCUSED
' episode: Play / Start over for an owned one, the request
' button for an unowned one, then its Rate, the watched
' toggle, More, and the missing-episodes button.
function dtSeasonButtonDefs() as object
    defs = []
    ep = focusedEpisode()
    if ep = invalid then return defs
    guest = m.top.guestFlag
    if ep.owned
        playLabel = "Play"
        if m.epResumeMs > 0 then playLabel = vdResumeLabel(m.epResumeMs)
        defs.Push({ id: "play", label: playLabel, icon: "play_arrow", primary: true, active: false, alwaysLabel: true })
        if m.epResumeMs > 0 then defs.Push({ id: "startover", label: "Start over", icon: "replay", primary: false, active: false, alwaysLabel: false })
    else
        defs.Push(dtRequestDef(ep))
    end if
    er = invalid
    if m.epRatings.DoesExist(ep.idStr) then er = m.epRatings[ep.idStr]
    if er <> invalid and er.can.rate
        rateIcon = "star_border"
        if er.hasRating then rateIcon = "star"
        defs.Push({ id: "eprate", label: vdRateButtonText(er.hasRating, er.rating), icon: rateIcon, primary: false, active: er.hasRating, alwaysLabel: er.hasRating })
    end if
    if not guest
        watched = vdIsEpWatched(ep, m.overrides)
        wLabel = "Mark watched"
        wIcon = "check"
        if watched
            wLabel = "Watched"
            wIcon = "check_circle"
        end if
        defs.Push({ id: "watched", label: wLabel, icon: wIcon, primary: false, active: watched, alwaysLabel: false })
    end if
    defs.Push({ id: "more", label: "More", icon: "more_horiz", primary: false, active: false, alwaysLabel: false })
    if not guest
        missing = dtMissingList()
        if missing.Count() > 0 or m.missingBusy or m.missingLabel <> ""
            mLabel = m.missingLabel
            mIcon = "download"
            mActive = false
            if m.missingBusy
                mLabel = "Requesting…"
            else if mLabel <> ""
                mIcon = "check"
                mActive = true
            else
                mode = uoModeFor(m.reqModes, "show")
                if mode = "download" then mLabel = "Request " + iplIntStr(missing.Count()) + " missing" else mLabel = "Wishlist " + iplIntStr(missing.Count()) + " missing"
            end if
            defs.Push({ id: "missing", label: mLabel, icon: mIcon, primary: false, active: mActive, alwaysLabel: true })
        end if
    end if
    return defs
end function

' The unowned episode's request button (TvEpisodeRequestButton):
' its words come from the request state (uoEpisodeWord),
' it is primary while a request can still be made, and it
' always shows its label.
function dtRequestDef(ep as object) as object
    mode = uoModeFor(m.reqModes, "show")
    canReq = m.showTmdbId > 0 and (mode = "download" or mode = "ask")
    res = invalid
    if m.epReqKey = ep.idStr then res = m.epReqResult
    label = ""
    icon = "download"
    primary = false
    active = false
    if res <> invalid
        label = uoEpisodeWord(res, mode)
        if uoDone(res)
            icon = "check"
            active = true
        end if
    else if m.epReqBusy and m.epReqKey = ep.idStr
        label = "Requesting…"
    else if not canReq
        label = "Not available"
    else
        if mode = "download" then label = "Get episode" else label = "Request episode"
        primary = true
    end if
    return { id: "eprequest", label: label, icon: icon, primary: primary, active: active, alwaysLabel: true }
end function

' Seed the focused episode's request state from its
' wanted flag (TvEpisodeRequestButton's initial state):
' "requested" reads as already-asked; an on-its-way state
' reads as got.
sub dtSeedEpRequest()
    ep = focusedEpisode()
    if ep = invalid or ep.owned then return
    if m.epReqKey = ep.idStr then return
    m.epReqKey = ep.idStr
    m.epReqResult = invalid
    m.epReqBusy = false
    if ep.wanted = "requested"
        m.epReqResult = { kind: "asked", already: true, message: "" }
    else if ep.wanted <> "" and ep.wanted <> "failed" and ep.wanted <> "preview"
        m.epReqResult = { kind: "got", already: false, message: "" }
    end if
end sub

' The season's aired, unowned episodes (the missing
' button's count and queue).
function dtMissingList() as object
    out = []
    s = currentSeason()
    if s = invalid then return out
    today = dtTodayKey()
    for each ep in vdSortedEpisodes(s)
        if vdEpisodeState(ep, today) = "MISSING" then out.Push(ep)
    end for
    return out
end function

function dtTodayKey() as integer
    dt = CreateObject("roDateTime")
    dt.ToLocalTime()
    return dt.GetYear() * 10000 + dt.GetMonth() * 100 + dt.GetDayOfMonth()
end function

' Fire one episode request (the single button, or one
' step of the missing chain).
sub dtFireEpisodeRequest(ep as object, tag as string)
    s = currentSeason()
    if s = invalid then return
    mode = uoModeFor(m.reqModes, "show")
    body = uoRequestBody("episode", m.showTmdbId, m.detail.title, false, "", false, "", true, s.seasonNumber, true, ep.episodeNumber, mode = "download")
    fireApi(tag, "post", "/api/video/requests", body)
end sub

sub dtRequestEpisode()
    ep = focusedEpisode()
    if ep = invalid or ep.owned then return
    if m.epReqBusy then return
    mode = uoModeFor(m.reqModes, "show")
    if not (m.showTmdbId > 0 and (mode = "download" or mode = "ask")) then return
    if m.epReqResult <> invalid and uoDone(m.epReqResult) then return
    m.epReqKey = ep.idStr
    m.epReqBusy = true
    dtBuildPage()
    dtFireEpisodeRequest(ep, "eprequest")
end sub

' The missing chain: one POST at a time through the
' season's unrequested missing episodes, Android's done
' labels at the end.
sub dtRequestMissing()
    if m.missingBusy then return
    missing = dtMissingList()
    m.missingQueue = []
    m.missingAsked = 0
    m.missingGot = 0
    m.missingHad = 0
    m.missingFailed = 0
    for each ep in missing
        if ep.wanted = "requested"
            m.missingHad = m.missingHad + 1
        else
            m.missingQueue.Push(ep)
        end if
    end for
    if m.missingQueue.Count() = 0
        if m.missingHad > 0 then m.missingLabel = "Already in your library"
        dtBuildPage()
        return
    end if
    m.missingBusy = true
    m.missingLabel = ""
    dtBuildPage()
    dtFireEpisodeRequest(m.missingQueue[0], "missingreq")
end sub

sub dtOnMissingResult(outcome as string)
    parsed = invalid
    if outcome = "success"
        parsed = uoParseRequestResult(ParsedOrEmpty(m.lastResponseBody), 200)
    else if outcome = "http_error"
        parsed = uoParseRequestResult(ParseJson(m.lastResponseBody), m.lastHttpCode)
    end if
    if parsed <> invalid
        if parsed.kind = "asked" then m.missingAsked = m.missingAsked + 1
        if parsed.kind = "got" then m.missingGot = m.missingGot + 1
        if parsed.kind = "owned" then m.missingHad = m.missingHad + 1
        if parsed.kind = "error" then m.missingFailed = m.missingFailed + 1
    else
        m.missingFailed = m.missingFailed + 1
    end if
    rest = []
    for i = 1 to m.missingQueue.Count() - 1
        rest.Push(m.missingQueue[i])
    end for
    m.missingQueue = rest
    if m.missingQueue.Count() > 0
        dtFireEpisodeRequest(m.missingQueue[0], "missingreq")
        return
    end if
    m.missingBusy = false
    parts = []
    if m.missingGot > 0 then parts.Push(iplIntStr(m.missingGot) + " on wishlist")
    if m.missingAsked > 0 then parts.Push(iplIntStr(m.missingAsked) + " requested")
    if parts.Count() > 0
        m.missingLabel = hmJoinParts(parts, " · ")
    else if m.missingHad > 0
        m.missingLabel = "Already in your library"
    else
        m.missingLabel = "Couldn't request"
    end if
    if m.loaded then dtBuildPage()
end sub

function ParsedOrEmpty(body as string) as object
    parsed = ParseJson(body)
    if parsed = invalid then return {}
    return parsed
end function

' ------------------------------------------------------------ seasons shelf

' The seasons shelf (TvSeasonsShelf): poster cards with
' the all-watched check, the season's name and its count.
function dtBuildSeasonsSection(y as integer) as integer
    ordered = vdOrderedSeasons(m.detail.seasons)
    if ordered.Count() = 0 then return y
    g = m.contentGroup
    dtSectionTitle(g, y, vdSeasonsHeading(m.detail.seasons), "", "")
    y = y + 42 + 20
    clip = uiGroup(0, y)
    clip.clippingRect = [0, 0, 1920, 426]
    g.appendChild(clip)
    inner = uiGroup(0, 0)
    clip.appendChild(inner)
    nodes = []
    x = 156
    for each s in ordered
        cell = uiGroup(x, 0)
        art = uiArt(hmSeasonPosterW(m.baseUrl, s.id, 500), 0, 0, 236, 354, 20, m.theme.panel2)
        cell.appendChild(art.group)
        if vdSeasonWatched(s, m.overrides)
            cell.appendChild(uiRound(194, 12, 30, 30, 12, "0x00000099"))
            cell.appendChild(uiIcon("check", 198, 16, 22, "0xFFFFFFFF"))
        end if
        ring = uiRing(-5, -5, 246, 364, 20, 5, "0xFFFFFFFF")
        ring.visible = false
        cell.appendChild(ring)
        cell.appendChild(uiLabel(vdSeasonLabel(s), -20, 362, 276, 30, 12.5, "semibold", "0xFFFFFFFF", "center"))
        cell.appendChild(uiLabel(vdSeasonCountText(s), -20, 396, 276, 26, 11, "regular", "0xFFFFFF8C", "center"))
        cell.scaleRotateCenter = [118, 177]
        ' a scaling group holding a MaskGroup rides
        ' at 0.99 (the device lesson)
        cell.opacity = 0.99
        inner.appendChild(cell)
        nodes.Push({ kind: "card", group: cell, ring: ring, x: x, w: 236, scaleTo: 1.05, data: s })
        x = x + 236 + 28
    end for
    m.rows.Push({ id: "seasons", section: "seasons", y: y, height: 426, nodes: nodes, inner: inner, winR: 1848 })
    return y + 426
end function

' ------------------------------------------------------------ cast rail

' The cast rail (TvCastShelf): round photos, name +
' character; a movie appends its directors and writers
' as crew cards (vdMovieCastAndCrew), a show runs its
' cast only.
function dtBuildCastSection(y as integer) as integer
    people = []
    if m.top.kind = "movie" then people = vdMovieCastAndCrew(m.detail) else people = hmTake(m.detail.cast, 18)
    if people.Count() = 0 then return y
    g = m.contentGroup
    dtSectionTitle(g, y, "Cast", "", "")
    y = y + 42 + 24
    clip = uiGroup(0, y)
    clip.clippingRect = [0, 0, 1920, 242]
    g.appendChild(clip)
    inner = uiGroup(0, 0)
    clip.appendChild(inner)
    nodes = []
    x = 156
    for each p in people
        cell = uiGroup(x, 0)
        if p.photo <> ""
            art = uiArt(hmResolveArtwork(m.baseUrl, p.photo), 18, 0, 172, 172, 86, "")
            cell.appendChild(art.group)
            ' a scaling group holding a MaskGroup rides
            ' at 0.99 (the device lesson)
            cell.opacity = 0.99
        else
            cell.appendChild(uiRound(18, 0, 172, 172, 80, "0xFFFFFF14"))
            cell.appendChild(uiIcon("person", 62, 44, 84, "0xFFFFFF66"))
        end if
        ring = uiRing(13, -5, 182, 182, 80, 5, "0xFFFFFFFF")
        ring.visible = false
        cell.appendChild(ring)
        cell.appendChild(uiLabel(p.name, 0, 186, 208, 30, 12.5, "bold", "0xFFFFFFFF", "center"))
        cell.appendChild(uiLabel(p.character, 0, 220, 208, 26, 11, "regular", "0xFFFFFF9E", "center"))
        cell.scaleRotateCenter = [104, 86]
        inner.appendChild(cell)
        nodes.Push({ kind: "card", group: cell, ring: ring, x: x, w: 208, scaleTo: 1.06, data: p })
        x = x + 208 + 28
    end for
    m.rows.Push({ id: "cast", section: "cast", y: y, height: 242, nodes: nodes, inner: inner, winR: 1848 })
    return y + 242
end function

' ------------------------------------------------------------ episode strip

' The season's episode strip (TvSeasonStrip): still cards
' in episode-number order, dimmed by state, opening
' scrolled to the focused episode.
function dtBuildStripRow(y as integer) as integer
    s = currentSeason()
    clip = uiGroup(0, y)
    clip.clippingRect = [0, 0, 1920, 234]
    m.contentGroup.appendChild(clip)
    inner = uiGroup(0, 0)
    clip.appendChild(inner)
    nodes = []
    x = 156
    focusIdx = 0
    if s <> invalid
        today = dtTodayKey()
        eps = vdSortedEpisodes(s)
        for i = 0 to eps.Count() - 1
            ep = eps[i]
            cell = uiGroup(x, 0)
            stillUrl = hmShowBackdropW(m.baseUrl, m.detail.id, 1280)
            if ep.hasStill then stillUrl = hmEpisodeStillW(m.baseUrl, ep.id, 1280)
            art = uiArt(stillUrl, 0, 0, 416, 234, 20, m.theme.panel2)
            state = vdEpisodeState(ep, today)
            alpha = 0.62
            if state = "UPCOMING" then alpha = 0.3
            if state = "MISSING" and ep.wanted <> "preview" then alpha = 0.45
            if ep.owned and vdIsEpWatched(ep, m.overrides) then alpha = 0.62
            art.poster.opacity = alpha
            cell.appendChild(art.group)
            ' the E{n} tag, top-end
            tagText = "E" + iplIntStr(ep.episodeNumber)
            tw = uiTextWidth(tagText, 9.5, "bold") + 16
            cell.appendChild(uiRound(416 - 10 - tw, 10, tw, 24, 8, "0x00000099"))
            cell.appendChild(uiLabel(tagText, 416 - 10 - tw, 10, tw, 24, 9.5, "bold", "0xFFFFFFFF", "center"))
            ' the watched check, top-start
            if vdIsEpWatched(ep, m.overrides)
                cell.appendChild(uiRound(10, 10, 30, 30, 12, "0x00000099"))
                cell.appendChild(uiIcon("check", 14, 14, 22, "0xFFFFFFFF"))
            else
                bar = hmYtProgress(ep.positionSeconds, int(ep.durationSeconds), false)
                if bar > 0
                    frac = bar
                    if frac < 0.04 then frac = 0.04
                    if frac > 1.0 then frac = 1.0
                    cell.appendChild(uiRect(10, 224, 396, 6, "0xFFFFFF2E"))
                    cell.appendChild(uiRect(10, 224, int(396 * frac), 6, m.theme.accent))
                end if
            end if
            ' the bottom-start tags: the state word, then
            ' the badges when the setting is on
            tagX = 10
            stateTag = vdEpisodeStateTag(ep, today)
            if stateTag <> ""
                tagColor = "0xFCD34DFF"
                if state = "UPCOMING" then tagColor = "0x93C5FDFF"
                tw2 = uiTextWidth(stateTag, 9.5, "bold") + 16
                cell.appendChild(uiRound(tagX, 200, tw2, 24, 8, "0x00000099"))
                cell.appendChild(uiLabel(stateTag, tagX, 200, tw2, 24, 9.5, "bold", tagColor, "center"))
                tagX = tagX + tw2 + 8
            end if
            if m.top.episodeBadges and ep.owned
                badgeTexts = []
                rl = vdResolutionLabel(ep.resolution)
                if rl <> "" then badgeTexts.Push({ text: rl, star: false })
                if ep.runtimeMinutes > 0 then badgeTexts.Push({ text: iplIntStr(ep.runtimeMinutes) + "m", star: false })
                if ep.rating > 0 then badgeTexts.Push({ text: hmFormatRating1(ep.rating), star: true })
                for each bt in badgeTexts
                    tw3 = uiTextWidth(bt.text, 9.5, "bold") + 16
                    if bt.star then tw3 = tw3 + 22
                    cell.appendChild(uiRound(tagX, 200, tw3, 24, 8, "0x00000099"))
                    lx = tagX + 8
                    if bt.star
                        cell.appendChild(uiIcon("star", lx, 203, 18, "0xFBBF24FF"))
                        lx = lx + 22
                    end if
                    cell.appendChild(uiLabel(bt.text, lx, 200, tw3, 24, 9.5, "bold", "0xFFFFFFFF", "left"))
                    tagX = tagX + tw3 + 8
                end for
            end if
            ring = uiRing(-5, -5, 426, 244, 20, 5, "0xFFFFFFFF")
            ring.visible = false
            cell.appendChild(ring)
            cell.scaleRotateCenter = [208, 117]
            cell.opacity = 0.99
            inner.appendChild(cell)
            if ep.id = m.focusEpId then focusIdx = i
            nodes.Push({ kind: "strip", group: cell, ring: ring, poster: art.poster, ep: ep, x: x, w: 416, scaleTo: 1.04, alpha: alpha })
            x = x + 416 + 24
        end for
    end if
    m.rowFocusIdx["strip"] = focusIdx
    m.rows.Push({ id: "strip", section: "seasonmain", y: y, height: 234, nodes: nodes, inner: inner, winR: 1848 })
    return y + 234
end function

' ------------------------------------------------------------ server reviews

' The server reviews section (TvServerReviewsItem): the
' heading, the summary card with the focusable star
' chart, the write button, my review, the sort chips and
' everyone's cards. Width caps at 760 dp.
function dtBuildReviewsSection(y as integer) as integer
    page = m.reviewsPage
    g = m.contentGroup
    count = page.total
    if page.mine <> invalid then count = count + 1
    g.appendChild(uiLabel("Reviews on your server", 156, y, 700, 48, 20, "extrabold", "0xFFFFFFFF", "left"))
    tw = uiTextWidth("Reviews on your server", 20, "extrabold")
    g.appendChild(uiLabel(iplIntStr(count), 156 + tw + 16, y + 10, 200, 36, 15, "bold", "0x9AA0AAFF", "left"))
    y = y + 48 + 16
    ' the summary card
    if page.server.count > 0
        cardY = y
        cardH = 233
        card = uiGroup(156, cardY)
        card.appendChild(uiRound(0, 0, 1240, cardH, 32, "0xFFFFFF0A"))
        card.appendChild(uiRing(0, 0, 1240, cardH, 32, 2, "0xFFFFFF14"))
        avg = vdStarAverageText(page.server)
        card.appendChild(uiLabel(avg, 32, 28, 192, 72, 30, "extrabold", "0xFFFFFFFF", "left"))
        dtStars(card, 32, 106, 26, 4, vdStarSnap(page.server.average))
        card.appendChild(uiLabel(vdRatingsCountText(page.server.count), 32, 140, 192, 28, 11.5, "regular", "0xFFFFFF99", "left"))
        ' the chart: ten half-star bars, focusable
        heights = vdStarBarHeights(page.server.distribution)
        bars = []
        barW = 90
        for i = 0 to 9
            bh = int(112 * heights[i] / 100)
            if bh < 5 then bh = 5
            b = uiRect(248 + i * (barW + 6), 28 + (112 - bh), barW, bh, "0xFBBF24B3")
            card.appendChild(b)
            bars.Push(b)
        end for
        card.appendChild(uiLabel("½", 248, 148, 40, 20, 10, "regular", "0x9AA0AAFF", "left"))
        card.appendChild(uiIcon("star", 274, 146, 20, "0x9AA0AAFF"))
        card.appendChild(uiLabel("5", 248 + 960 - 46, 148, 26, 20, 10, "regular", "0x9AA0AAFF", "right"))
        card.appendChild(uiIcon("star", 248 + 960 - 20, 146, 20, "0x9AA0AAFF"))
        caption = uiLabel(vdStarCaption(page.server.distribution, m.reviewUi.chartPicked), 248, 176, 960, 29, 12, "semibold", "0xB3B3B3FF", "left")
        card.appendChild(caption)
        chartRing = uiRing(232, 12, 992, 156, 16, 2, "0xFFFFFF73")
        chartRing.visible = false
        card.appendChild(chartRing)
        g.appendChild(card)
        m.rows.Push({ id: "chart", section: "reviews", y: cardY + 16, height: 168, nodes: [{ kind: "chart", group: card, ring: chartRing, bars: bars, caption: caption, heights: heights, dist: page.server.distribution }], inner: invalid, winR: 1848 })
        y = y + cardH + 20
    end if
    ' the write button
    if page.can.review
        wLabel = "Rate and review " + m.detail.title
        if page.mine <> invalid
            wLabel = "Edit your review"
        else if page.hasRating
            wLabel = "Review " + m.detail.title
        end if
        bw = uiTextWidth(wLabel, 14, "bold") + 48
        btn = uiGroup(156, y)
        bg = uiRound(0, 0, bw, 54, 28, "0x00000000")
        btn.appendChild(bg)
        ring = uiRing(0, 0, bw, 54, 28, 2, "0xFFFFFF38")
        btn.appendChild(ring)
        wLab = uiLabel(wLabel, 0, 0, bw, 54, 14, "bold", "0xFFFFFFFF", "center")
        btn.appendChild(wLab)
        g.appendChild(btn)
        m.rows.Push({ id: "write", section: "reviews", y: y, height: 54, nodes: [{ kind: "write", group: btn, bg: bg, ring: ring, label: wLab }], inner: invalid, winR: 1848 })
        y = y + 54 + 20
    end if
    ' my review first
    drewCard = false
    if page.mine <> invalid
        y = dtReviewCard(y, page.mine, true)
        drewCard = true
    end if
    ' the sort chips (the Friends chip rides SocialHub —
    ' omitted, see the header)
    if page.reviews.Count() > 1
        if drewCard then y = y + 16
        chips = [{ sort: "newest", label: "Newest" }, { sort: "helpful", label: "Most helpful" }]
        nodes = []
        x = 156
        for each ch in chips
            w = uiTextWidth(ch.label, 12.5, "semibold") + 48
            pill = uiGroup(x, y)
            bg2 = uiRound(0, 0, w, 50, 24, "0x00000000")
            pill.appendChild(bg2)
            ring2 = uiRing(0, 0, w, 50, 24, 2, "0xFFFFFF8C")
            ring2.visible = false
            pill.appendChild(ring2)
            lab = uiLabel(ch.label, 0, 0, w, 50, 12.5, "semibold", "0xFFFFFFA8", "center")
            pill.appendChild(lab)
            g.appendChild(pill)
            nodes.Push({ kind: "chip", group: pill, bg: bg2, ring: ring2, label: lab, sort: ch.sort, x: x, w: w })
            x = x + w + 8
        end for
        m.rows.Push({ id: "sortchips", section: "reviews", y: y, height: 50, nodes: nodes, inner: invalid, winR: 1848 })
        y = y + 50
        drewCard = true
    end if
    ' everyone's cards
    for each rv in page.reviews
        if drewCard then y = y + 16
        y = dtReviewCard(y, rv, false)
        drewCard = true
    end for
    if page.mine = invalid and page.reviews.Count() = 0
        emptyText = "Nobody here has reviewed this yet."
        if page.server.count > 0 then emptyText = "Rated here, not reviewed yet."
        g.appendChild(uiLabel(emptyText, 156, y, 900, 32, 13, "regular", "0x9AA0AAFF", "left"))
        y = y + 32
    end if
    return y
end function

' One review card (ReviewCard): avatar, head row (name,
' stars, tags, age), the body (frosted when an unrevealed
' spoiler, folded past 8 lines when long), the helpful
' count as words, and read-only replies.
function dtReviewCard(y as integer, rv as object, isMine as boolean) as integer
    g = m.contentGroup
    cardW = 1520
    textW = 1404
    spoilerHidden = rv.spoiler and not isMine and not m.reviewUi.spoiler.DoesExist(rv.id)
    expanded = m.reviewUi.expanded.DoesExist(rv.id)
    bodyLines = dtWrapCount(rv.body, 15, "regular", textW)
    longBody = len(rv.body) > 600
    folded = longBody and not expanded and bodyLines > 8
    shownLines = bodyLines
    if folded then shownLines = 8
    bodyH = shownLines * 42
    if folded or (longBody and expanded) then bodyH = bodyH + 38
    if spoilerHidden then bodyH = 94
    helpfulH = 0
    if rv.helpful > 0 then helpfulH = 37
    repliesH = 0
    for each rp in rv.replies
        rl2 = dtWrapCount(rp.body, 14, "regular", 1320)
        if rl2 < 1 then rl2 = 1
        rh = 32 + rl2 * 40
        if rh < 52 then rh = 52
        repliesH = repliesH + rh + 16
    end for
    if rv.replies.Count() > 0 then repliesH = repliesH + 8
    cardH = 32 + 30 + 8 + bodyH + helpfulH + repliesH
    card = uiGroup(156, y)
    if isMine then card.appendChild(uiRound(0, 0, cardW, cardH, 28, "0xFFFFFF09"))
    ring = uiRing(0, 0, cardW, cardH, 28, 5, "0xFFFFFFFF")
    ring.visible = false
    card.appendChild(ring)
    ' avatar: the image, else the colored disc + initial
    name = rv.profileName
    if isMine then name = "You"
    if rv.avatarUrl <> ""
        art = uiArt(hmResolveArtwork(m.baseUrl, rv.avatarUrl), 12, 16, 72, 72, 36, "")
        card.appendChild(art.group)
    else
        card.appendChild(uiRound(12, 16, 72, 72, 36, dtAvatarColor(rv)))
        initial = ""
        if name <> "" then initial = ucase(left(name, 1))
        card.appendChild(uiLabel(initial, 12, 16, 72, 72, 15, "bold", "0xFFFFFFFF", "center"))
    end if
    ' head row
    hx = 104
    card.appendChild(uiLabel(name, hx, 16, 500, 30, 14, "bold", "0xFFFFFFFF", "left"))
    hx = hx + uiTextWidth(name, 14, "bold") + 16
    if rv.rating > 0
        dtStars(card, hx, 18, 26, 4, vdStarSnap(rv.rating))
        hx = hx + 146 + 12
    end if
    tags = []
    if rv.friend then tags.Push("Friend")
    if not rv.shared then tags.Push("Only you")
    if rv.spoiler then tags.Push("Spoilers")
    for each t in tags
        tw2 = uiTextWidth(t, 10.5, "bold") + 24
        card.appendChild(uiRound(hx, 18, tw2, 26, 12, "0xFFFFFF14"))
        card.appendChild(uiLabel(t, hx, 18, tw2, 26, 10.5, "bold", "0xB3B3B3FF", "center"))
        hx = hx + tw2 + 8
    end for
    nowSec = dtNowSeconds()
    age = vdAgeText(rv.createdAt, nowSec)
    if rv.editedAt > 0 then age = age + " · edited " + vdAgeText(rv.editedAt, nowSec)
    card.appendChild(uiLabel(age, cardW - 412, 16, 400, 30, 12, "regular", "0x9AA0AAFF", "right"))
    ' body
    by = 54
    if spoilerHidden
        widths = [1404, 1292, 843]
        for bi = 0 to 2
            card.appendChild(uiRound(104, by + bi * 36, widths[bi], 22, 12, "0xFFFFFF1A"))
        end for
        pillText = "Spoilers · press OK to read"
        pw = uiTextWidth(pillText, 12, "bold") + 48
        px = 104 + int((1404 - pw) / 2)
        card.appendChild(uiRound(px, by + 25, pw, 44, 22, "0x202230E6"))
        card.appendChild(uiLabel(pillText, px, by + 25, pw, 44, 12, "bold", "0xFFFFFFFF", "center"))
    else
        if rv.body <> ""
            card.appendChild(uiParagraph(rv.body, 104, by, textW, 15, 21, shownLines, "regular", "0xE6E7EAFF"))
        end if
        if folded or (longBody and expanded)
            moreText = "Read more"
            if expanded then moreText = "Show less"
            card.appendChild(uiLabel(moreText, 104, by + shownLines * 42 + 8, 300, 30, 12.5, "semibold", m.theme.accent_light, "left"))
        end if
    end if
    cy = by + bodyH
    ' the helpful count, as words (the toggle rides
    ' SocialHub — see the header)
    if rv.helpful > 0
        card.appendChild(uiLabel(iplIntStr(rv.helpful) + " found this helpful", 104, cy + 8, 600, 29, 12, "regular", "0x9AA0AAFF", "left"))
        cy = cy + helpfulH
    end if
    ' replies, read-only
    if rv.replies.Count() > 0
        cy = cy + 8
        for each rp in rv.replies
            rl3 = dtWrapCount(rp.body, 14, "regular", 1320)
            if rl3 < 1 then rl3 = 1
            rh2 = 32 + rl3 * 40
            if rh2 < 52 then rh2 = 52
            card.appendChild(uiRect(104, cy, 4, rh2, "0xFFFFFF1A"))
            rname = rp.profileName
            if rp.mine then rname = "You"
            if rp.avatarUrl <> ""
                art2 = uiArt(hmResolveArtwork(m.baseUrl, rp.avatarUrl), 124, cy, 52, 52, 26, "")
                card.appendChild(art2.group)
            else
                fakeRv = { profileId: rp.profileId, avatarColor: rp.avatarColor }
                card.appendChild(uiRound(124, cy, 52, 52, 26, dtAvatarColor(fakeRv)))
                rinitial = ""
                if rname <> "" then rinitial = ucase(left(rname, 1))
                card.appendChild(uiLabel(rinitial, 124, cy, 52, 52, 11, "bold", "0xFFFFFFFF", "center"))
            end if
            card.appendChild(uiLabel(rname, 188, cy, 400, 26, 13, "bold", "0xFFFFFFFF", "left"))
            rage = vdAgeText(rp.createdAt, nowSec)
            card.appendChild(uiLabel(rage, 188 + uiTextWidth(rname, 13, "bold") + 12, cy + 1, 300, 24, 11.5, "regular", "0x9AA0AAFF", "left"))
            if rp.body <> ""
                card.appendChild(uiParagraph(rp.body, 188, cy + 32, 1320, 14, 20, rl3, "regular", "0xE6E7EAFF"))
            end if
            cy = cy + rh2 + 16
        end for
    end if
    g.appendChild(card)
    m.rows.Push({ id: "review-" + rv.id, section: "reviews", y: y, height: cardH, nodes: [{ kind: "review", group: card, ring: ring, review: rv, spoilerHidden: spoilerHidden, expandable: longBody }], inner: invalid, winR: 1848 })
    return y + cardH
end function

' PersonAvatar's color: the profile's own color when the
' server sent one, else the palette by profile id.
function dtAvatarColor(rv as object) as string
    c = rv.avatarColor
    if c <> "" and left(c, 1) = "#" and len(c) = 7 then return "0x" + mid(c, 2) + "FF"
    palette = ["0x7C5CD6FF", "0x2E9E6BFF", "0xC75B39FF", "0x3E7CB1FF", "0xB03A5BFF", "0x8A8D24FF", "0x5B8C5AFF", "0x946B2DFF"]
    idx = rv.profileId mod 8
    if idx < 0 then idx = 0
    return palette[idx]
end function

function dtNowSeconds() as double
    dt = CreateObject("roDateTime")
    return dt.AsSeconds()
end function

' ------------------------------------------------------------ TMDB reviews rail

' The TMDB reviews rail (TvReviewsRail): wide cards with
' the author, the date and the score pill; OK opens the
' full text panel.
function dtBuildTmdbRail(y as integer) as integer
    g = m.contentGroup
    dtSectionTitle(g, y, "Reviews", "", "")
    y = y + 42 + 20
    clip = uiGroup(0, y)
    clip.clippingRect = [0, 0, 1920, 300]
    g.appendChild(clip)
    inner = uiGroup(0, 0)
    clip.appendChild(inner)
    nodes = []
    x = 156
    for each rv in m.extras.reviews
        cell = uiGroup(x, 0)
        bg = uiRound(0, 0, 600, 300, 24, "0x00000057")
        cell.appendChild(bg)
        ringRest = uiRing(0, 0, 600, 300, 24, 2, "0xFFFFFF1A")
        cell.appendChild(ringRest)
        ring = uiRing(-5, -5, 610, 310, 24, 5, "0xFFFFFFFF")
        ring.visible = false
        cell.appendChild(ring)
        if rv.avatar <> ""
            art = uiArt(hmResolveArtwork(m.baseUrl, rv.avatar), 28, 28, 60, 60, 30, "")
            cell.appendChild(art.group)
        else
            cell.appendChild(uiRound(28, 28, 60, 60, 30, thAlpha(m.theme.accent, "66")))
            initial = ""
            if rv.author <> "" then initial = ucase(left(rv.author, 1))
            cell.appendChild(uiLabel(initial, 28, 28, 60, 60, 13, "bold", "0xFFFFFFFF", "center"))
        end if
        cell.appendChild(uiLabel(rv.author, 100, 34, 380, 30, 12.5, "bold", "0xFFFFFFFF", "left"))
        cell.appendChild(uiLabel(vdPrettyDay(rv.created), 100, 66, 380, 26, 10.5, "regular", "0xFFFFFF8C", "left"))
        if rv.rating > 0
            starText = vdReviewStarsText(rv.rating)
            pw = 24 + 8 + uiTextWidth(starText, 11.5, "extrabold") + 20
            cell.appendChild(uiRound(600 - 28 - pw, 28, pw, 34, 10, "0xFBBF2429"))
            cell.appendChild(uiIcon("star", 600 - 28 - pw + 12, 33, 24, "0xFBBF24FF"))
            cell.appendChild(uiLabel(starText, 600 - 28 - pw + 44, 28, pw - 44, 34, 11.5, "extrabold", "0xFBBF24FF", "left"))
        end if
        bodyText = rv.content
        cell.appendChild(uiParagraph(bodyText, 28, 100, 544, 12, 17, 4, "regular", "0xFFFFFFD1"))
        inner.appendChild(cell)
        nodes.Push({ kind: "tmdbcard", group: cell, bg: bg, ring: ring, ringRest: ringRest, x: x, w: 600, scaleTo: 1.0, data: rv })
        x = x + 600 + 28
    end for
    m.rows.Push({ id: "tmdb", section: "tmdb", y: y, height: 300, nodes: nodes, inner: inner, winR: 1848 })
    return y + 300
end function

' ------------------------------------------------------------ extras rail

' Trailers & Extras (TvTrailersRail): YouTube thumbs;
' the focused card grows the centered play badge; OK
' plays through the Listening pages' YouTube shape.
function dtBuildExtrasRail(y as integer) as integer
    g = m.contentGroup
    dtSectionTitle(g, y, "Trailers & Extras", "", "")
    y = y + 42 + 20
    clip = uiGroup(0, y)
    clip.clippingRect = [0, 0, 1920, 326]
    g.appendChild(clip)
    inner = uiGroup(0, 0)
    clip.appendChild(inner)
    nodes = []
    x = 156
    for each v in m.extras.videos
        cell = uiGroup(x, 0)
        thumb = "https://i.ytimg.com/vi/" + v.key + "/hqdefault.jpg"
        art = uiArt(thumb, 0, 0, 464, 260, 22, m.theme.panel2)
        cell.appendChild(art.group)
        ringRest = uiRing(0, 0, 464, 260, 22, 2, "0xFFFFFF1A")
        cell.appendChild(ringRest)
        ring = uiRing(-5, -5, 474, 270, 22, 5, "0xFFFFFFFF")
        ring.visible = false
        cell.appendChild(ring)
        badge = uiGroup(191, 89)
        badge.appendChild(uiRound(0, 0, 82, 82, 40, "0x00000099"))
        badge.appendChild(uiIcon("play_arrow", 15, 15, 52, "0xFFFFFFFF"))
        badge.visible = false
        cell.appendChild(badge)
        cell.appendChild(uiLabel(v.name, 0, 270, 464, 30, 12.5, "semibold", "0xFFFFFFFF", "left"))
        cell.appendChild(uiLabel(vdVideoTypeLabel(v.vtype), 0, 304, 464, 26, 11, "regular", "0xFFFFFF8C", "left"))
        cell.scaleRotateCenter = [232, 130]
        cell.opacity = 0.99
        inner.appendChild(cell)
        nodes.Push({ kind: "extracard", group: cell, ring: ring, ringRest: ringRest, badge: badge, x: x, w: 464, scaleTo: 1.05, data: v })
        x = x + 464 + 28
    end for
    m.rows.Push({ id: "extras", section: "extras", y: y, height: 326, nodes: nodes, inner: inner, winR: 1848 })
    return y + 326
end function

' ------------------------------------------------------------ poster rails

' A poster rail (discovery / franchise / similar): cards
' with the library corner badge on the unowned ones
' (franchise + similar; discovery rails are owned-only
' by construction).
function dtBuildPosterRail(y as integer, rail as object, flavor as string) as integer
    g = m.contentGroup
    caption = ""
    captionColor = "0xFFFFFF8C"
    if flavor = "discovery"
        caption = "· In Your Library"
        captionColor = "0xFFFFFF85"
    else
        caption = rail.caption
    end if
    dtSectionTitle(g, y, rail.title, caption, captionColor)
    y = y + 42 + 20
    clip = uiGroup(0, y)
    clip.clippingRect = [0, 0, 1920, 416]
    g.appendChild(clip)
    inner = uiGroup(0, 0)
    clip.appendChild(inner)
    nodes = []
    x = 156
    for each card in rail.items
        cell = uiGroup(x, 0)
        art = uiArt(card.artwork, 0, 0, 252, 376, 22, m.theme.panel2)
        owned = card.libraryId >= 0
        if not owned then art.poster.opacity = 0.65
        cell.appendChild(art.group)
        if flavor <> "discovery"
            cell.appendChild(uiRound(198, 12, 42, 42, 20, "0x00000073"))
            if owned
                cell.appendChild(uiRound(201, 15, 36, 36, 16, "0x22C55EFF"))
                cell.appendChild(uiIcon("check", 206, 20, 26, "0xFFFFFFFF"))
            else
                cell.appendChild(uiRound(201, 15, 36, 36, 16, "0xF59E0BFF"))
                cell.appendChild(uiIcon("add", 205, 19, 28, "0x14110AFF"))
            end if
        end if
        ringRest = uiRing(0, 0, 252, 376, 22, 2, "0xFFFFFF1A")
        cell.appendChild(ringRest)
        ring = uiRing(-5, -5, 262, 386, 22, 5, "0xFFFFFFFF")
        ring.visible = false
        cell.appendChild(ring)
        titleColor = "0xFFFFFFFF"
        if not owned then titleColor = "0xFFFFFFB8"
        cell.appendChild(uiLabel(card.title, 0, 386, 252, 30, 12, "semibold", titleColor, "left"))
        cell.scaleRotateCenter = [126, 188]
        cell.opacity = 0.99
        inner.appendChild(cell)
        nodes.Push({ kind: "postercard", group: cell, ring: ring, ringRest: ringRest, x: x, w: 252, scaleTo: 1.06, data: card })
        x = x + 252 + 28
    end for
    m.rows.Push({ id: "rail-" + rail.key, section: "rail-" + rail.key, y: y, height: 416, nodes: nodes, inner: inner, winR: 1848 })
    return y + 416
end function

' ------------------------------------------------------------ focus

' Resolve the logical focus after a build: the row id +
' per-row index survive rebuilds; the first build lands
' where Android lands — the strip in the season view,
' Play in the hero (Watchlist when nothing is playable,
' More for a guest with nothing playable).
sub dtResolveFocus()
    if m.rows.Count() = 0
        m.focusRowId = ""
        return
    end if
    if not m.focusInit
        m.focusInit = true
        if m.view = "season"
            if dtRowById("strip") <> invalid
                m.focusRowId = "strip"
            else
                ' empty season: no strip row exists to
                ' hold focus (see enterSeason's guard)
                m.focusRowId = "tabs"
            end if
        else
            m.focusRowId = "buttons"
            brow = dtRowById("buttons")
            if brow <> invalid
                pick = -1
                for each want in ["play", "watchlist", "more"]
                    if pick < 0
                        for ni = 0 to brow.nodes.Count() - 1
                            if brow.nodes[ni].def.id = want then pick = ni
                        end for
                    end if
                end for
                if pick < 0 then pick = 0
                m.rowFocusIdx["buttons"] = pick
            end if
        end if
    end if
    if dtRowById(m.focusRowId) = invalid
        m.focusRowId = m.rows[0].id
        if dtRowById("buttons") <> invalid then m.focusRowId = "buttons"
    end if
    for each r in m.rows
        idx = 0
        if m.rowFocusIdx.DoesExist(r.id) then idx = m.rowFocusIdx[r.id]
        if idx > r.nodes.Count() - 1 then idx = r.nodes.Count() - 1
        if idx < 0 then idx = 0
        m.rowFocusIdx[r.id] = idx
    end for
end sub

function dtRowById(id as string) as object
    for each r in m.rows
        if r.id = id then return r
    end for
    return invalid
end function

function dtFocusRow() as object
    return dtRowById(m.focusRowId)
end function

function dtFocusIdx(row as object) as integer
    if m.rowFocusIdx.DoesExist(row.id) then return m.rowFocusIdx[row.id]
    return 0
end function

' Keep-visible rail scrolling: the focused card keeps
' the 78 dp left clearance and the row's right edge.
function dtRailTx(row as object, idx as integer) as integer
    if idx < 0 or idx >= row.nodes.Count() then return 0
    nd = row.nodes[idx]
    tx = 0
    if row.DoesExist("tx") then tx = row.tx
    if nd.x + tx < 156 then tx = 156 - nd.x
    if nd.x + nd.w + tx > row.winR then tx = row.winR - nd.x - nd.w
    if tx > 0 then tx = 0
    row.tx = tx
    return tx
end function

sub dtApplyFocus()
    row = dtFocusRow()
    if row = invalid then return
    fIdx = dtFocusIdx(row)
    for each r in m.rows
        isFocusRow = (r.id = row.id)
        if r.id = "buttons"
            dtLayoutButtons(r, fIdx, isFocusRow)
        else
            for ni = 0 to r.nodes.Count() - 1
                dtRestyleNode(r.nodes[ni], isFocusRow and ni = fIdx, r)
            end for
        end if
        if isFocusRow and r.inner <> invalid
            r.inner.translation = [dtRailTx(r, fIdx), 0]
        end if
    end for
    dtApplyScroll()
end sub

sub dtRestyleNode(nd as object, focused as boolean, row as object)
    k = nd.kind
    if k = "tab" or k = "chip"
        selected = false
        if k = "tab"
            selected = (nd.season = -1 and m.view = "show") or (nd.season = m.seasonTab and m.view = "season")
        else
            selected = (nd.sort = m.reviewSort)
        end if
        if focused
            uiTint(nd.bg, "0xFFFFFFFF")
            nd.label.color = m.theme.ink
            nd.ring.visible = false
        else if selected
            uiTint(nd.bg, "0xFFFFFF29")
            nd.label.color = "0xFFFFFFFF"
            nd.ring.visible = (k = "tab")
        else
            uiTint(nd.bg, "0x00000000")
            nd.label.color = "0xFFFFFFA8"
            nd.ring.visible = false
        end if
    else if k = "card" or k = "postercard" or k = "extracard"
        nd.ring.visible = focused
        if nd.DoesExist("ringRest") then nd.ringRest.visible = not focused
        if nd.DoesExist("badge") then nd.badge.visible = focused
        ' the card's focus scale animates
        ' (TvCinemaDetailScreens.kt:1486, tween 160)
        if focused then anScaleTo(nd.group, nd.scaleTo, 160.0) else anScaleTo(nd.group, 1.0, 160.0)
    else if k = "tmdbcard"
        nd.ring.visible = focused
        nd.ringRest.visible = not focused
        if focused then uiTint(nd.bg, "0x0000008C") else uiTint(nd.bg, "0x00000057")
    else if k = "strip"
        nd.ring.visible = focused
        if focused
            anScaleTo(nd.group, nd.scaleTo, 160.0)
            nd.poster.opacity = 1.0
        else
            anScaleTo(nd.group, 1.0, 160.0)
            nd.poster.opacity = nd.alpha
        end if
    else if k = "synopsis"
        if focused then nd.bg.opacity = 0.12 else nd.bg.opacity = 0.0
    else if k = "chart"
        nd.ring.visible = focused
        picked = m.reviewUi.chartPicked
        for i = 0 to nd.bars.Count() - 1
            h = nd.heights[i]
            ' the bars are Rectangles: color directly
            ' (uiTint's blendColor is a Poster field)
            if picked >= 0
                if i = picked
                    nd.bars[i].color = "0xFBBF24FF"
                else if h <= 0
                    nd.bars[i].color = "0xFFFFFF1F"
                else
                    nd.bars[i].color = "0xFBBF2459"
                end if
            else
                if h <= 0 then nd.bars[i].color = "0xFFFFFF1F" else nd.bars[i].color = "0xFBBF24B3"
            end if
        end for
        nd.caption.text = vdStarCaption(nd.dist, picked)
        if picked >= 0 then nd.caption.color = "0xFFFFFFFF" else nd.caption.color = "0xB3B3B3FF"
    else if k = "review"
        nd.ring.visible = focused
    else if k = "write"
        if focused
            uiTint(nd.bg, "0xFFFFFFFF")
            nd.ring.visible = false
            nd.label.color = m.theme.ink
        else
            uiTint(nd.bg, "0x00000000")
            nd.ring.visible = true
            nd.label.color = "0xFFFFFFFF"
        end if
    end if
end sub

' The scroll model (TvDetailScrollSnap): focus entering
' a section snaps its title to the top of the screen;
' the hero and tabs snap to the page top; the reviews
' section keeps the focused element in view (96 dp top
' margin, 64 dp bottom). The backdrop fades to 0.22 past
' 140 dp of scroll; the clock fades with any scroll.
sub dtApplyScroll()
    row = dtFocusRow()
    if row = invalid then return
    maxScroll = m.contentH + 600 - 1080
    if maxScroll < 0 then maxScroll = 0
    target = m.scrollY
    if row.section <> m.focusSection
        m.focusSection = row.section
        if row.section = "reviews"
            target = dtKeepInView(row, target)
        else
            target = dtSectionTop(row)
        end if
    else if row.section = "reviews"
        target = dtKeepInView(row, target)
    end if
    if target > maxScroll then target = maxScroll
    if target < 0 then target = 0
    m.scrollY = target
    m.contentGroup.translation = [0, -target]
    if m.backdropGroup <> invalid
        if target > 280 then m.backdropGroup.opacity = 0.22 else m.backdropGroup.opacity = 1.0
    end if
    if m.clockGroup <> invalid
        if target > 120 then m.clockGroup.opacity = 0.0 else m.clockGroup.opacity = 1.0
    end if
end sub

function dtSectionTop(row as object) as integer
    if row.section = "hero" or row.section = "tabs" or row.section = "seasonmain" then return 0
    if row.id = "cast" then return row.y - 66
    return row.y - 62
end function

function dtKeepInView(row as object, fromY as integer) as integer
    target = fromY
    if row.y - target < 192 then target = row.y - 192
    if row.y + row.height - target > 1080 - 128 then target = row.y + row.height - (1080 - 128)
    return target
end function

' The star chart's pick: first focus lands on the
' tallest bar; left/right walk it (StarMath's chart
' focus behavior in SummaryChart).
sub dtChartPick(dir as integer)
    row = dtFocusRow()
    if row = invalid or row.nodes.Count() = 0 then return
    nd = row.nodes[0]
    picked = m.reviewUi.chartPicked
    if picked < 0
        best = -1
        bestH = -1
        for i = 0 to nd.heights.Count() - 1
            if nd.heights[i] > bestH
                bestH = nd.heights[i]
                best = i
            end if
        end for
        picked = best
    else
        picked = picked + dir
        if picked < 0 then picked = 0
        if picked > 9 then picked = 9
    end if
    m.reviewUi.chartPicked = picked
    dtRestyleNode(nd, true, row)
end sub

' ------------------------------------------------------------ season entry

sub enterSeason(seasonNumber as integer, moveFocus as boolean)
    prev = m.seasonTab
    m.view = "season"
    m.seasonTab = seasonNumber
    s = currentSeason()
    if s = invalid then return
    if seasonNumber <> prev then m.missingLabel = ""
    m.focusEpId = vdSeasonFocusEpisodeId(m.detail, s, effectiveHighlightId())
    ep = focusedEpisode()
    m.epResumeMs = 0&
    if ep <> invalid and ep.owned
        m.epResumeMs = vdResumePointMs(seasonEpFallback(ep), false)
        fetchProgress("episode", ep.idStr)
    end if
    if ep <> invalid and not ep.owned then dtSeedEpRequest()
    if ep <> invalid then dtFetchEpRating(ep.idStr)
    dtFetchSeasonRating()
    dtBuildBackdrop()
    dtBuildPage()
    if dtRowById("strip") <> invalid
        m.focusRowId = "strip"
    else
        ' an empty season builds no strip row (and no
        ' season buttons): land on the tabs row instead
        ' of a row that does not exist — a phantom row
        ' id swallows every key until the next landing
        m.focusRowId = "tabs"
    end if
    dtApplyFocus()
    startHeroProgress()
end sub

sub exitSeason()
    m.view = "show"
    m.seasonTab = -1
    dtBuildBackdrop()
    dtBuildPage()
    m.focusRowId = "buttons"
    dtApplyFocus()
end sub

sub onStripFocus()
    row = dtFocusRow()
    if row = invalid or row.id <> "strip" then return
    nd = row.nodes[dtFocusIdx(row)]
    if nd = invalid then return
    if nd.ep.id <> m.focusEpId
        m.focusEpId = nd.ep.id
        m.epResumeMs = 0&
        if nd.ep.owned
            m.epResumeMs = vdResumePointMs(seasonEpFallback(nd.ep), false)
            fetchProgress("episode", nd.ep.idStr)
        else
            dtSeedEpRequest()
        end if
        dtFetchEpRating(nd.ep.idStr)
        dtRepaintSeasonFocus()
    end if
end sub

' A strip focus change repaints only what the newly
' focused episode changes: the season hero block (its
' title, meta, badges, overview — redrawn inside its
' own group) and the season buttons row (its defs ride
' the episode — its group is refilled in place and the
' row's node list swapped). The strip's own cells keep
' their nodes; dtApplyFocus restyles their focus dress
' (ring, scale, poster alpha) and the rail offset, and
' every other section's nodes are left untouched. The
' full-page rebuild stays reserved for data landings.
' Falls back to it if the repaint handles are stale.
sub dtRepaintSeasonFocus()
    ep = focusedEpisode()
    brow = dtRowById("buttons")
    if ep = invalid or m.seasonHeroGroup = invalid or brow = invalid or not brow.DoesExist("group") or brow.group = invalid
        dtBuildPage()
        return
    end if
    hg = m.seasonHeroGroup
    while hg.getChildCount() > 0
        hg.removeChildIndex(0)
    end while
    dtDrawSeasonHero(hg, m.seasonHeroY)
    bg2 = brow.group
    while bg2.getChildCount() > 0
        bg2.removeChildIndex(0)
    end while
    chips = []
    rl = vdResolutionLabel(ep.resolution)
    if rl <> "" then chips.Push(rl)
    brow.nodes = dtFillButtonsGroup(bg2, dtSeasonButtonDefs(), chips)
    dtApplyFocus()
end sub

' ------------------------------------------------------------ actions

sub pressButton(def as object)
    if def.id = "play" then playPrimary(false)
    if def.id = "startover" then playPrimary(true)
    if def.id = "watchlist" then toggleWatchlist()
    if def.id = "watched" then toggleWatched()
    if def.id = "trailer" then dtPlayTrailer()
    if def.id = "versions" then dtOpenVersions()
    if def.id = "rate" then dtOpenRate({ kind: m.top.kind, id: m.top.itemId, title: m.detail.title, subtitle: dtTargetSubtitle(m.top.kind), artwork: dtTargetArtwork(m.top.kind) })
    if def.id = "eprate"
        ep = focusedEpisode()
        if ep <> invalid then dtOpenRate({ kind: "episode", id: ep.idStr, title: epTitle(ep), subtitle: m.detail.title, artwork: hmShowPoster(m.baseUrl, m.detail.id) })
    end if
    if def.id = "more" then dtOpenMore()
    if def.id = "eprequest" then dtRequestEpisode()
    if def.id = "missing" then dtRequestMissing()
end sub

function dtTargetSubtitle(kind as string) as string
    d = m.detail
    if kind = "movie"
        if d.year > 0 then return iplIntStr(d.year)
        return ""
    end if
    return vdShowMetaLine(d)
end function

function dtTargetArtwork(kind as string) as string
    if kind = "movie" then return hmMoviePoster(m.baseUrl, m.detail.id)
    return hmShowPoster(m.baseUrl, m.detail.id)
end function

sub emitPlay(payload as object)
    out = { itemType: payload.itemType, itemId: payload.itemId, title: payload.title, subtitle: payload.subtitle, artwork: payload.artwork, streamUrl: payload.streamUrl, resumeMs: payload.resumeMs, durationMs: payload.durationMs, parentId: payload.parentId, startIntent: payload.startIntent }
    if payload.DoesExist("part") then out.part = payload.part
    m.top.playRequest = out
end sub

sub playPrimary(startOver as boolean)
    d = m.detail
    if m.view = "season"
        ep = focusedEpisode()
        s = currentSeason()
        if ep = invalid or s = invalid or not ep.owned then return
        intent = "SAVED"
        atMs = vdNextUpOffsetMs(d, s.seasonNumber, ep)
        if startOver
            intent = "START_OVER"
            atMs = m.epResumeMs
        else if m.epResumeMs > 0
            intent = "RESUME"
            atMs = m.epResumeMs
        end if
        emitPlay(vdPlayPayload("episode", ep.idStr, epTitle(ep), d.title + " • S" + iplIntStr(s.seasonNumber) + "E" + iplIntStr(ep.episodeNumber), hmShowPoster(m.baseUrl, d.id), hmStreamUrl(m.baseUrl, "episode", ep.idStr), atMs, ep.runtimeMinutes * 60000&, d.idStr, intent))
        return
    end if
    if m.top.kind = "movie"
        intent = "AUTO"
        atMs = 0&
        if startOver
            intent = "START_OVER"
            atMs = m.heroResumeMs
        else if m.heroResumeMs > 0
            intent = "RESUME"
            atMs = m.heroResumeMs
        end if
        sub_ = ""
        if d.year > 0 then sub_ = iplIntStr(d.year)
        emitPlay(vdPlayPayload("movie", d.idStr, d.title, sub_, hmMoviePoster(m.baseUrl, d.id), hmStreamUrl(m.baseUrl, "movie", d.idStr), atMs, d.runtimeMinutes * 60000&, "", intent))
        return
    end if
    hero = heroEpisode()
    if hero = invalid then return
    ep = hero.episode
    intent = "AUTO"
    atMs = 0&
    if startOver
        intent = "START_OVER"
        atMs = m.heroResumeMs
    else if m.heroResumeMs > 0
        intent = "RESUME"
        atMs = m.heroResumeMs
    end if
    emitPlay(vdPlayPayload("episode", ep.idStr, epTitle(ep), d.title + " • S" + iplIntStr(hero.seasonNumber) + "E" + iplIntStr(ep.episodeNumber), hmShowPoster(m.baseUrl, d.id), hmStreamUrl(m.baseUrl, "episode", ep.idStr), atMs, ep.runtimeMinutes * 60000&, d.idStr, intent))
end sub

' The trailer + the extras rail play through the same
' playRequest shape the Listening YouTube pages use
' (vdPlayPayload with type "youtube" and the video key).
sub dtPlayYoutube(key as string, name as string)
    thumb = "https://i.ytimg.com/vi/" + key + "/hqdefault.jpg"
    title = name
    if title = "" then title = "Trailer"
    p = vdPlayPayload("youtube", key, title, m.detail.title, thumb, hmStreamUrl(m.baseUrl, "youtube", key), 0&, 0&, "", "AUTO")
    m.top.playRequest = p
end sub

sub dtPlayTrailer()
    if m.extras = invalid or not m.extras.hasTrailer then return
    dtPlayYoutube(m.extras.trailerKey, m.extras.trailerName)
end sub

function epTitle(ep as object) as string
    if ep.title <> "" then return ep.title
    return "Episode " + iplIntStr(ep.episodeNumber)
end function

sub toggleWatchlist()
    if m.inWatchlist
        fireApi("watchlistToggle", "delete", vdWatchlistDeletePath(m.top.kind, m.top.itemId), "")
    else
        fireApi("watchlistToggle", "put", "/api/player/watchlist", hmBuildWatchlistPutBody(m.top.kind, m.top.itemId))
    end if
end sub

sub toggleWatched()
    d = m.detail
    if m.view = "season"
        ep = focusedEpisode()
        if ep = invalid then return
        next_ = not vdIsEpWatched(ep, m.overrides)
        m.overrides[ep.idStr] = next_
        fireApi("markWatched", "post", "/api/player/watched", vdMarkWatchedBody("episode", ep.idStr, next_, []))
        dtBuildPage()
        return
    end if
    if m.top.kind = "movie"
        next_ = not m.movieWatched
        m.movieWatched = next_
        fireApi("markWatched", "post", "/api/player/watched", vdMarkWatchedBody("movie", d.idStr, next_, []))
        dtBuildPage()
        return
    end if
    next_ = not vdShowWatched(d, m.overrides)
    for each s in d.seasons
        for each ep in s.episodes
            m.overrides[ep.idStr] = next_
        end for
    end for
    ' the show toggle sends no item_ids: Android's detail
    ' screens call markWatched("show", id, watched) and let
    ' the server fold the episodes (TvCinemaDetailScreens'
    ' toggleShowWatched)
    fireApi("markWatched", "post", "/api/player/watched", vdMarkWatchedBody("show", d.idStr, next_, []))
    dtBuildPage()
end sub

' The season toggle (the season More menu's mark row):
' every episode of the season flips locally, and one
' markWatched("season", ...) call carries it.
sub toggleSeasonWatched()
    s = currentSeason()
    if s = invalid then return
    next_ = not vdSeasonWatched(s, m.overrides)
    for each ep in s.episodes
        m.overrides[ep.idStr] = next_
    end for
    fireApi("markWatched", "post", "/api/player/watched", vdMarkWatchedBody("season", iplIntStr(s.id), next_, []))
    dtBuildPage()
end sub

' ------------------------------------------------------------ keys

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return true
    if m.kbOpen
        if key = "back"
            ' commit-on-close: the typed words land in
            ' the composer (its own Cancel row is the
            ' discard path, not Back)
            dtCloseKeyboard(true)
            return true
        end if
        if key = "down" and m.kbDoneBtn <> invalid and not m.kbDoneBtn.hasFocus()
            ' the keyboard node keeps the direction keys
            ' it can use; a Down it cannot (its bottom
            ' row) bubbles up here — move focus to the
            ' Done button explicitly
            m.kbDoneBtn.setFocus(true)
            dtStyleKbDone(true)
            return true
        end if
        if key = "up" and m.kbDoneBtn <> invalid and m.kbDoneBtn.hasFocus()
            if m.kb <> invalid then m.kb.setFocus(true)
            dtStyleKbDone(false)
            return true
        end if
        if key = "OK" and m.kbDoneBtn <> invalid and m.kbDoneBtn.hasFocus()
            dtCloseKeyboard(true)
            return true
        end if
        return true
    end if
    if m.loadError or m.errorGroup.visible
        if key = "OK"
            m.errorGroup.visible = false
            m.loadError = false
            startDetail()
            return true
        end if
        if key = "back" then return false
        return true
    end if
    if not m.loaded
        if key = "back" then return false
        return true
    end if
    if m.sheet <> invalid then return dtSheetKey(key)
    if key = "back"
        if m.view = "season"
            ' the season view's own BackHandler: back to
            ' the show view; the shell pops from there
            exitSeason()
            return true
        end if
        return false
    end if
    if key = "options" then return true
    row = dtFocusRow()
    if row = invalid then return true
    idx = dtFocusIdx(row)
    if key = "right"
        if row.id = "chart"
            dtChartPick(1)
            return true
        end if
        if idx < row.nodes.Count() - 1
            m.rowFocusIdx[row.id] = idx + 1
            dtApplyFocus()
            if row.id = "strip" then onStripFocus()
        end if
        return true
    else if key = "left"
        if row.id = "chart"
            if m.reviewUi.chartPicked <= 0 then return false
            dtChartPick(-1)
            return true
        end if
        if idx > 0
            m.rowFocusIdx[row.id] = idx - 1
            dtApplyFocus()
            if row.id = "strip" then onStripFocus()
            return true
        end if
        return false
    else if key = "down"
        nxt = dtRowIndex(m.focusRowId) + 1
        if nxt < m.rows.Count()
            m.focusRowId = m.rows[nxt].id
            dtApplyFocus()
        end if
        return true
    else if key = "up"
        prv = dtRowIndex(m.focusRowId) - 1
        if prv >= 0
            m.focusRowId = m.rows[prv].id
            dtApplyFocus()
            return true
        end if
        return false
    else if key = "OK"
        pressFocused(row)
        return true
    end if
    return true
end function

function dtRowIndex(id as string) as integer
    for i = 0 to m.rows.Count() - 1
        if m.rows[i].id = id then return i
    end for
    return -1
end function

sub pressFocused(row as object)
    idx = dtFocusIdx(row)
    if idx < 0 or idx >= row.nodes.Count() then return
    nd = row.nodes[idx]
    if row.id = "tabs"
        if nd.season = -1
            if m.view = "season" then exitSeason()
        else
            enterSeason(nd.season, true)
        end if
        return
    end if
    if row.id = "buttons"
        pressButton(nd.def)
        return
    end if
    if row.id = "seasons"
        enterSeason(nd.data.seasonNumber, true)
        return
    end if
    if row.id = "cast"
        person = nd.data
        if person.tmdbId > 0
            out = { destination: "PersonDetail", id: iplIntStr(person.tmdbId), season: -1, episode: -1, highlightTrackId: "", channelName: "", name: person.name }
            m.top.navigateRequest = out
        end if
        return
    end if
    if row.id = "strip"
        ep = focusedEpisode()
        s = currentSeason()
        if ep = invalid or s = invalid then return
        if ep.owned
            atMs = vdNextUpOffsetMs(m.detail, s.seasonNumber, ep)
            emitPlay(vdPlayPayload("episode", ep.idStr, epTitle(ep), m.detail.title + " • S" + iplIntStr(s.seasonNumber) + "E" + iplIntStr(ep.episodeNumber), hmShowPoster(m.baseUrl, m.detail.id), hmStreamUrl(m.baseUrl, "episode", ep.idStr), atMs, ep.runtimeMinutes * 60000&, m.detail.idStr, "SAVED"))
        else
            ' an unowned episode's OK moves focus to the
            ' button row (its request button lives there)
            m.focusRowId = "buttons"
            dtApplyFocus()
        end if
        return
    end if
    if row.id = "write"
        dtOpenComposer({ kind: m.top.kind, id: m.top.itemId, title: m.detail.title, subtitle: dtTargetSubtitle(m.top.kind), artwork: dtTargetArtwork(m.top.kind) })
        return
    end if
    if row.id = "sortchips"
        if nd.sort <> m.reviewSort
            m.reviewSort = nd.sort
            fireApi("reviews", "get", "/api/player/reviews/" + m.top.kind + "/" + m.top.itemId + "?sort=" + m.reviewSort, "")
        end if
        return
    end if
    if left(row.id, 7) = "review-"
        rv = nd.review
        if nd.spoilerHidden
            m.reviewUi.spoiler[rv.id] = true
            dtBuildPage()
        else if nd.expandable
            if m.reviewUi.expanded.DoesExist(rv.id) then m.reviewUi.expanded.Delete(rv.id) else m.reviewUi.expanded[rv.id] = true
            dtBuildPage()
        end if
        return
    end if
    if row.id = "tmdb"
        rv = nd.data
        starText = ""
        if rv.rating > 0 then starText = vdReviewStarsText(rv.rating)
        dtOpenText(rv.author, vdPrettyDay(rv.created), rv.content, starText)
        return
    end if
    if row.id = "extras"
        v = nd.data
        dtPlayYoutube(v.key, v.name)
        return
    end if
    if row.id = "synopsis"
        sub_ = ""
        if m.top.kind = "movie"
            if m.detail.year > 0 then sub_ = iplIntStr(m.detail.year)
        else
            sub_ = vdShowMetaLine(m.detail)
        end if
        dtOpenText(m.detail.title, sub_, m.detail.overview, "")
        return
    end if
    if left(row.id, 5) = "rail-"
        dtActivateCard(nd.data)
        return
    end if
end sub

' A poster rail card: an owned title opens its detail
' page; an unowned one opens its request page.
sub dtActivateCard(card as object)
    if card.libraryId >= 0
        dest = "MovieDetail"
        if card.kind = "show" then dest = "ShowDetail"
        out = { destination: dest, id: iplIntStr(card.libraryId), season: -1, episode: -1, highlightTrackId: "", channelName: "", name: "" }
        m.top.navigateRequest = out
    else
        out2 = { destination: "UnownedTitle", id: iplIntStr(card.tmdbId), kind: card.kind, title: card.title, year: card.subtitle, subtitle: "", poster: card.artwork }
        m.top.navigateRequest = out2
    end if
end sub

' ------------------------------------------------------------ sheets
' Android's sheets are right-anchored panels over a 56%
' black scrim (AdaptiveTvSheet): versions and More at the
' default 440 dp, the text panel and the composer at
' 520 dp. One sheet at a time; Back dismisses.

sub dtOpenSheet(sheet as object)
    dtSheetFocusHome()
    wasOpen = (m.sheet <> invalid)
    if m.sheetPanelNode <> invalid then anCancel(m.sheetPanelNode, "opacity")
    m.sheetPanelNode = invalid
    m.sheet = sheet
    m.sheetIdx = 0
    m.sheetGroup.visible = true
    dtBuildSheet()
    if not wasOpen and m.sheetPanelNode <> invalid
        ' sheet entrance (AdaptiveTvSheet): the scrim is
        ' static; the panel fades in over 200 ms while
        ' sliding in from half its width over 240 ms
        baseX = 1920 - m.sheetPanelW
        m.sheetPanelNode.translation = [baseX + m.sheetPanelW / 2, 0]
        m.sheetPanelNode.opacity = 0.0
        anSlideX(m.sheetPanelNode, baseX, 240.0)
        anFade(m.sheetPanelNode, 1.0, 200.0)
    end if
end sub

sub dtCloseSheet()
    dtSheetFocusHome()
    m.sheet = invalid
    m.sheetItems = []
    if m.sheetPanelNode <> invalid
        ' the exit is a fade alone (160 ms); the group
        ' hides when it lands (anHandleDone "sheetout")
        anFade(m.sheetPanelNode, 0.0, 160.0, "sheetout")
    else
        m.sheetGroup.visible = false
    end if
    if m.loaded then dtApplyFocus()
end sub

' The More sheet's rows hold REAL focus (see
' dtBuildMoreSheet). Before that sheet is replaced or
' torn down, focus returns to the screen itself, or it
' dies with the row nodes and the remote goes with it.
sub dtSheetFocusHome()
    if m.sheet <> invalid and m.sheet.kind = "more" then m.top.setFocus(true)
end sub

' Draw the scrim + panel; returns the panel group.
function dtSheetPanel(panelW as integer) as object
    while m.sheetGroup.getChildCount() > 0
        m.sheetGroup.removeChildIndex(0)
    end while
    m.sheetGroup.appendChild(uiRect(0, 0, 1920, 1080, "0x0000008F"))
    panel = uiGroup(1920 - panelW, 0)
    panel.appendChild(uiRect(0, 0, panelW, 1080, m.theme.panel2))
    m.sheetGroup.appendChild(panel)
    m.sheetPanelNode = panel
    m.sheetPanelW = panelW
    return panel
end function

sub dtBuildSheet()
    if m.sheet = invalid then return
    if m.sheet.kind = "versions" then dtBuildVersionsSheet()
    if m.sheet.kind = "rate" then dtBuildRateSheet()
    if m.sheet.kind = "more" then dtBuildMoreSheet()
    if m.sheet.kind = "text" then dtBuildTextSheet()
    if m.sheet.kind = "composer" then dtBuildComposerSheet()
end sub

' ------------------------------------------------------------ versions sheet

sub dtOpenVersions()
    if m.versions.Count() = 0 then return
    dtOpenSheet({ kind: "versions" })
end sub

sub dtBuildVersionsSheet()
    panel = dtSheetPanel(880)
    panel.appendChild(uiLabel("Play version", 40, 48, 700, 48, 20, "extrabold", "0xFFFFFFFF", "left"))
    panel.appendChild(uiLabel(m.detail.title, 40, 100, 760, 32, 13, "regular", "0xFFFFFF99", "left"))
    m.sheetItems = []
    y = 160
    for each v in m.versions
        rowG = uiGroup(40, y)
        bg = uiRound(0, 0, 800, 100, 24, "0xFFFFFF0F")
        rowG.appendChild(bg)
        ring = uiRing(0, 0, 800, 100, 24, 2, "0xFFFFFF14")
        rowG.appendChild(ring)
        icon = uiIcon("play_arrow", 24, 28, 44, "0xFFFFFFFF")
        rowG.appendChild(icon)
        head = uiLabel(vdVersionHeadline(v), 84, 16, 690, 36, 15, "bold", "0xFFFFFFFF", "left")
        rowG.appendChild(head)
        det = uiLabel(vdVersionDetail(v), 84, 56, 690, 30, 12.5, "regular", "0xFFFFFF99", "left")
        rowG.appendChild(det)
        panel.appendChild(rowG)
        m.sheetItems.Push({ id: "version", group: rowG, bg: bg, ring: ring, icon: icon, head: head, det: det, version: v })
        y = y + 120
    end for
    dtApplySheetFocus()
end sub

' Play a chosen version: the play payload carries the
' file's part, and the player's playable path appends it
' (pbPlayablePathQ's part=) — Android's playVersion rides
' the same streamUrl + ?part={fileId}.
sub dtPlayVersion(v as object)
    d = m.detail
    intent = "AUTO"
    atMs = 0&
    if m.heroResumeMs > 0
        intent = "RESUME"
        atMs = m.heroResumeMs
    end if
    sub_ = ""
    if d.year > 0 then sub_ = iplIntStr(d.year)
    p = vdPlayPayload("movie", d.idStr, d.title, sub_, hmMoviePoster(m.baseUrl, d.id), hmStreamUrl(m.baseUrl, "movie", d.idStr), atMs, d.runtimeMinutes * 60000&, "", intent)
    p.part = iplIntStr(v.fileId)
    dtCloseSheet()
    emitPlay(p)
end sub

' ------------------------------------------------------------ rate sheet

' The rate sheet (RateSheet): header art + title, the
' half-star picker in its pill, the server line. Saving
' is debounced (dtOnRateTimer), mirroring the hub's
' save-once-it-settles.
sub dtOpenRate(target as object)
    tr = invalid
    if target.kind = m.top.kind and target.id = m.top.itemId
        tr = m.titleRating
    else if target.kind = "episode"
        if m.epRatings.DoesExist(target.id) then tr = m.epRatings[target.id]
    else if target.kind = "season"
        tr = m.seasonRating
    end if
    if tr = invalid then return
    dtOpenSheet({ kind: "rate", target: target, hasValue: tr.hasRating, value: tr.rating, serverAvg: vdStarAverageText(tr.server), serverCount: tr.server.count })
end sub

sub dtBuildRateSheet()
    sh = m.sheet
    panel = dtSheetPanel(880)
    art = uiArt(sh.target.artwork, 36, 28, 104, 104, 20, m.theme.panel2)
    panel.appendChild(art.group)
    panel.appendChild(uiLabel("Rate " + sh.target.title, 156, 40, 680, 42, 17, "bold", "0xFFFFFFFF", "left"))
    if sh.target.subtitle <> ""
        panel.appendChild(uiLabel(sh.target.subtitle, 156, 86, 680, 30, 12.5, "regular", "0x9AA0AAFF", "left"))
    end if
    ' the star pill
    pill = uiGroup(36, 170)
    pill.appendChild(uiRound(0, 0, 440, 96, 48, "0xFFFFFF1A"))
    pill.appendChild(uiRing(0, 0, 440, 96, 48, 2, "0xFFFFFFD9"))
    for i = 0 to 4
        f = 0.0
        if sh.hasValue then f = vdStarFill(sh.value, i)
        dtStar(pill, 16 + i * 84, 12, 72, f, "0xFBBF24FF", "0xFFFFFF47")
    end for
    panel.appendChild(pill)
    hint = "Not rated"
    hintColor = "0x9AA0AAFF"
    if sh.hasValue
        hint = vdStarText(true, sh.value)
        hintColor = "0xFFFFFFFF"
    end if
    panel.appendChild(uiLabel(hint, 500, 196, 300, 44, 15, "bold", hintColor, "left"))
    if sh.serverAvg <> ""
        panel.appendChild(uiLabel(sh.serverAvg + " on your server (" + iplIntStr(sh.serverCount) + ")", 36, 300, 700, 32, 13, "regular", "0x9AA0AAFF", "left"))
    end if
    m.sheetItems = [{ id: "stars", group: pill }]
end sub

' StarMath.key: right steps a half up (5 max), left a
' half down; stepping below a half clears, and left on
' an empty row is not consumed on Android — in a modal
' sheet it simply does nothing.
sub dtRateAdjust(dir as integer)
    sh = m.sheet
    if sh = invalid then return
    v = 0.0
    if sh.hasValue then v = sh.value
    if dir > 0
        v = v + 0.5
        if v > 5.0 then v = 5.0
        sh.hasValue = true
        sh.value = v
    else
        v = v - 0.5
        if v < 0.5
            sh.hasValue = false
            sh.value = -1.0
        else
            sh.hasValue = true
            sh.value = v
        end if
    end if
    dtBuildSheet()
    if sh.kind = "rate"
        ' the page behind updates at once; the save
        ' settles through the timer
        dtSyncRateCache(sh)
        m.rateSaveTarget = sh.target
        m.rateTimer.control = "stop"
        m.rateTimer.control = "start"
    end if
end sub

sub dtSyncRateCache(sh as object)
    tgt = sh.target
    if tgt.kind = m.top.kind and tgt.id = m.top.itemId
        if m.titleRating <> invalid
            m.titleRating.hasRating = sh.hasValue
            m.titleRating.rating = sh.value
        end if
    else if tgt.kind = "episode"
        if m.epRatings.DoesExist(tgt.id)
            m.epRatings[tgt.id].hasRating = sh.hasValue
            m.epRatings[tgt.id].rating = sh.value
        end if
    else if tgt.kind = "season"
        if m.seasonRating <> invalid
            m.seasonRating.hasRating = sh.hasValue
            m.seasonRating.rating = sh.value
        end if
    end if
end sub

sub dtOnRateTimer()
    tgt = m.rateSaveTarget
    if tgt = invalid then return
    sh = m.sheet
    has = false
    v = -1.0
    if sh <> invalid and sh.kind = "rate"
        has = sh.hasValue
        v = sh.value
    else
        ' the sheet closed before the save settled: read
        ' the cache the adjust synced
        tr = invalid
        if tgt.kind = m.top.kind and tgt.id = m.top.itemId then tr = m.titleRating
        if tgt.kind = "episode" and m.epRatings.DoesExist(tgt.id) then tr = m.epRatings[tgt.id]
        if tgt.kind = "season" then tr = m.seasonRating
        if tr = invalid then return
        has = tr.hasRating
        v = tr.rating
    end if
    fireApi("ratesave", "put", "/api/player/ratings/" + tgt.kind + "/" + tgt.id, vdSetRatingBody(has, v))
end sub

' ------------------------------------------------------------ more sheet

' The More sheet: a translation of Android's shared
' context menu (MediaContextMenuSheet over a
' MediaContextItem with actionsOnly = true), opened by
' this page's More button with the hero items built in
' TvCinemaDetailScreens and the episode item in
' TvShowSeasonView. Rows below are Android's, in
' Android's order: the item's extraActions first, then
' the sheet's standard rows. Android rows whose flow
' exists nowhere in this port are NOT built (content
' gaps, Boulder's call): "Add to video playlist"
' (AddToVideoPlaylistSheet — the port's playlist screen
' never adds an item and has no picker), "Send to a
' phone" (the send-mode DownloadSheet — the port's send
' sheet lives inside Downloads and takes no cross-screen
' seed), "Send to…" (ShareSheet — the port has no
' social/people or social/send calls), "Info"
' (ItemInfoSheet — not ported; see the header), and
' "Report issue" / "Report an issue with season N"
' (ReportIssueDialog — the port never creates an issue,
' it only lists and updates them from Settings).
' Versions and Rate stay as menu rows: on Android they
' are hero buttons beside More, and this port's hero
' already carries them there too; the rows keep their
' existing actions.
sub dtOpenMore()
    items = []
    guest = m.top.guestFlag
    title = m.detail.title
    kindLabel = "Movie"
    subtitle = dtTargetSubtitle(m.top.kind)
    artwork = dtTargetArtwork(m.top.kind)
    if m.top.kind = "show"
        kindLabel = "TV Series"
        ' Android's show item carries no subtitle
        subtitle = ""
    end if
    if m.view = "season"
        ep = focusedEpisode()
        s = currentSeason()
        if ep = invalid or s = invalid then return
        title = epTitle(ep)
        kindLabel = "Episode"
        subtitle = m.detail.title + " · S" + iplIntStr(s.seasonNumber) + "E" + iplIntStr(ep.episodeNumber)
        artwork = hmShowPoster(m.baseUrl, m.detail.id)
        if not guest
            epWatched = vdIsEpWatched(ep, m.overrides)
            wLabel = "Mark watched"
            wIcon = "check"
            if epWatched
                wLabel = "Mark as unwatched"
                wIcon = "check_circle"
            end if
            items.Push({ id: "watched", label: wLabel, icon: wIcon })
        end if
        if not guest
            sWatched = vdSeasonWatched(s, m.overrides)
            sLabel = "Mark " + LCase(vdSeasonLabel(s)) + " watched"
            sIcon = "check_circle"
            if sWatched
                sLabel = "Mark " + LCase(vdSeasonLabel(s)) + " unwatched"
                sIcon = "visibility"
            end if
            items.Push({ id: "seasonwatched", label: sLabel, icon: sIcon })
            items.Push({ id: "party", label: "Start a watch party for this episode", icon: "tv" })
        end if
        if s.id > 0 and m.seasonRating <> invalid and m.seasonRating.can.rate
            items.Push({ id: "seasonrate", label: "Rate " + LCase(vdSeasonLabel(s)), icon: "star_border" })
        end if
        er = invalid
        if m.epRatings.DoesExist(ep.idStr) then er = m.epRatings[ep.idStr]
        if er <> invalid and er.can.rate
            items.Push({ id: "eprate", label: "Rate episode…", icon: "star" })
        end if
        if ep.owned and m.epResumeMs > 0
            items.Push({ id: "frombeginning", label: "Play from beginning", icon: "replay" })
        end if
        items.Push({ id: "gotoshow", label: "Go to show", icon: "open_in_new" })
    else
        if m.extras <> invalid and m.extras.hasTrailer
            items.Push({ id: "trailer", label: "Watch trailer", icon: "theaters" })
        end if
        if not guest
            items.Push({ id: "party", label: "Start a watch party", icon: "group" })
        end if
        ' DIVERGENCE (guest gate on the hero watched row): for
        ' shows this matches Android exactly (its menu row and
        ' hero button are both guest-gated), but for MOVIES
        ' Android's MediaContextMenu adds the watched row
        ' unconditionally (TvCinemaDetailScreens.kt:476-482);
        ' only its hero Watched BUTTON is guest-gated
        ' (kt:442). So movie guests never see this row in the
        ' port while Android's menu shows it. Gate kept from
        ' HEAD pending a behavior decision.
        if not guest
            watched = false
            if m.top.kind = "movie" then watched = m.movieWatched else watched = vdShowWatched(m.detail, m.overrides)
            wLabel2 = "Mark as watched"
            wIcon2 = "check_circle"
            if m.top.kind = "show" then wLabel2 = "Mark the show watched"
            if watched
                wLabel2 = "Mark as unwatched"
                if m.top.kind = "show" then wLabel2 = "Mark the show unwatched"
                wIcon2 = "visibility"
            end if
            items.Push({ id: "watched", label: wLabel2, icon: wIcon2 })
        end if
        if m.top.kind = "movie" and m.versions.Count() > 1
            items.Push({ id: "versions", label: "Play version…", icon: "layers" })
        end if
        if m.titleRating <> invalid and not m.ratingsGone and m.titleRating.can.rate
            items.Push({ id: "rate", label: "Rate…", icon: "star" })
        end if
        if not guest
            wlLabel = "Add to watchlist"
            wlIcon = "bookmark_add"
            if m.inWatchlist
                wlLabel = "Remove from watchlist"
                wlIcon = "bookmark_added"
            end if
            items.Push({ id: "watchlist", label: wlLabel, icon: wlIcon })
        end if
        if m.top.kind = "movie" and m.heroResumeMs > 0
            items.Push({ id: "frombeginning", label: "Play from beginning", icon: "replay" })
        end if
        if m.top.kind = "movie"
            items.Push({ id: "gotomovie", label: "Go to movie", icon: "open_in_new" })
        end if
    end if
    dtOpenSheet({ kind: "more", items: items, title: title, subtitle: subtitle, kindLabel: kindLabel, artwork: artwork })
end sub

' MediaContextMenuSheet's layout, at the port's 2x dp:
' the 440 dp panel (dtSheetPanel), 18 dp content
' padding, the header (52 dp artwork at r10 over the
' 0xFF1D2030 box with a white 0.12 ring, the title at
' 16 sp bold, "Kind · subtitle" at 12.5 sp in
' TextSecondary), a white 0.08 divider, then
' ContextMenuRows: r12, 12 dp padding, a 21 dp icon,
' a 14 dp gap, the label at 14.5 sp medium, icon and
' label inked white at 0.9. Focus is Android's
' tvFocusFill (a white fill, ink content) and it is
' REAL here: each row is a focusable group on the
' gate/profile-sheet pattern, focus moves node to
' node, and OK activates the row that holds it.
sub dtBuildMoreSheet()
    sh = m.sheet
    panel = dtSheetPanel(880)
    art = uiArt(sh.artwork, 36, 36, 104, 104, 20, "0x1D2030FF")
    panel.appendChild(art.group)
    panel.appendChild(uiRing(36, 36, 104, 104, 20, 2, "0xFFFFFF1F"))
    panel.appendChild(uiLabel(sh.title, 164, 52, 680, 40, 16, "bold", "0xFFFFFFFF", "left"))
    subText = sh.kindLabel
    if sh.subtitle <> "" then subText = subText + " · " + sh.subtitle
    panel.appendChild(uiLabel(subText, 164, 94, 680, 32, 12.5, "regular", "0x9AA0AAFF", "left"))
    panel.appendChild(uiRect(36, 168, 808, 2, "0xFFFFFF14"))
    m.sheetItems = []
    y = 194
    for each it in sh.items
        rowG = uiGroup(36, y)
        bg = uiRound(0, 0, 808, 90, 24, "0x00000000")
        rowG.appendChild(bg)
        icon = uiIcon(it.icon, 24, 24, 42, "0xFFFFFFE6")
        rowG.appendChild(icon)
        lab = uiLabel(it.label, 94, 0, 690, 90, 14.5, "medium", "0xFFFFFFE6", "left")
        rowG.appendChild(lab)
        rowG.observeField("focusedChild", "onMoreRowFocus")
        panel.appendChild(rowG)
        m.sheetItems.Push({ id: it.id, group: rowG, bg: bg, icon: icon, label: lab })
        y = y + 98
    end for
    m.sheetIdx = 0
    dtPaintMoreRows()
    if m.sheetItems.Count() > 0 then m.sheetItems[0].group.setFocus(true)
end sub

' The More rows' focus dress (tvFocusFill): the
' focused row fills white and its content inks; the
' rest are bare, inked white at 0.9.
sub dtPaintMoreRows()
    for i = 0 to m.sheetItems.Count() - 1
        it = m.sheetItems[i]
        if i = m.sheetIdx
            uiTint(it.bg, "0xFFFFFFFF")
            uiTint(it.icon, m.theme.ink)
            it.label.color = m.theme.ink
        else
            uiTint(it.bg, "0x00000000")
            uiTint(it.icon, "0xFFFFFFE6")
            it.label.color = "0xFFFFFFE6"
        end if
    end for
end sub

sub dtFocusMoreRow(idx as integer)
    if m.sheetItems.Count() = 0 then return
    if idx < 0 then idx = 0
    if idx > m.sheetItems.Count() - 1 then idx = m.sheetItems.Count() - 1
    m.sheetIdx = idx
    m.sheetItems[idx].group.setFocus(true)
    dtPaintMoreRows()
end sub

' A row gaining or losing real focus re-syncs the
' painted row to the node that actually holds it.
sub onMoreRowFocus()
    if m.sheet = invalid or m.sheet.kind <> "more" then return
    for i = 0 to m.sheetItems.Count() - 1
        if m.sheetItems[i].group.hasFocus()
            m.sheetIdx = i
            dtPaintMoreRows()
            return
        end if
    end for
end sub

' The row that holds focus wins; the painted index is
' only the fallback (the gate's OK rule).
function dtFocusedMoreItem() as dynamic
    for i = 0 to m.sheetItems.Count() - 1
        if m.sheetItems[i].group.hasFocus() then return m.sheetItems[i]
    end for
    if m.sheetItems.Count() > 0 then return m.sheetItems[m.sheetIdx]
    return invalid
end function

' StartWatchParty's seeds, exactly as the Android
' detail pages hand them to the destination: a movie
' seeds itself, a show seeds itself (PartyStart
' resolves it to an episode), an episode seeds itself
' under its show's art with the "Show · Sx Ey" title.
' MainScene's pushPartyStart reads the seed fields off
' the navigateRequest, the shape PartyStartScreen
' already consumes.
sub dtStartWatchParty()
    d = m.detail
    req = { destination: "WatchPartyCreate" }
    if m.view = "season"
        ep = focusedEpisode()
        s = currentSeason()
        if ep = invalid or s = invalid then return
        req.seedType = "episode"
        req.seedId = ep.idStr
        req.seedTitle = d.title + " · S" + iplIntStr(s.seasonNumber) + " E" + iplIntStr(ep.episodeNumber)
        seedSub = "S" + iplIntStr(s.seasonNumber) + " E" + iplIntStr(ep.episodeNumber)
        if ep.title <> "" then seedSub = seedSub + " · " + ep.title
        req.seedSubtitle = seedSub
        req.seedArtwork = hmShowPoster(m.baseUrl, d.id)
        req.seedBackdrop = hmShowBackdrop(m.baseUrl, d.id)
        req.seedShowId = d.id
    else if m.top.kind = "movie"
        req.seedType = "movie"
        req.seedId = m.top.itemId
        req.seedTitle = d.title
        req.seedArtwork = hmMoviePoster(m.baseUrl, d.id)
        req.seedBackdrop = hmMovieBackdrop(m.baseUrl, d.id)
    else
        req.seedType = "show"
        req.seedId = m.top.itemId
        req.seedTitle = d.title
        req.seedArtwork = hmShowPoster(m.baseUrl, d.id)
        req.seedBackdrop = hmShowBackdrop(m.baseUrl, d.id)
        req.seedShowId = d.id
    end if
    m.top.navigateRequest = req
end sub

sub dtPressMoreItem(id as string)
    if id = "trailer"
        dtCloseSheet()
        dtPlayTrailer()
    else if id = "versions"
        dtOpenVersions()
    else if id = "rate"
        dtOpenRate({ kind: m.top.kind, id: m.top.itemId, title: m.detail.title, subtitle: dtTargetSubtitle(m.top.kind), artwork: dtTargetArtwork(m.top.kind) })
    else if id = "eprate"
        ep = focusedEpisode()
        dtCloseSheet()
        if ep <> invalid then dtOpenRate({ kind: "episode", id: ep.idStr, title: epTitle(ep), subtitle: m.detail.title, artwork: hmShowPoster(m.baseUrl, m.detail.id) })
    else if id = "seasonrate"
        s = currentSeason()
        dtCloseSheet()
        if s <> invalid then dtOpenRate({ kind: "season", id: iplIntStr(s.id), title: vdSeasonLabel(s), subtitle: m.detail.title, artwork: hmShowPoster(m.baseUrl, m.detail.id) })
    else if id = "watched"
        dtCloseSheet()
        toggleWatched()
    else if id = "seasonwatched"
        dtCloseSheet()
        toggleSeasonWatched()
    else if id = "watchlist"
        dtCloseSheet()
        toggleWatchlist()
    else if id = "party"
        dtCloseSheet()
        dtStartWatchParty()
    else if id = "frombeginning"
        ' the menu's Play from beginning is the hero's
        ' Start over: playPrimary(true) emits START_OVER
        ' at the resume point, both views
        dtCloseSheet()
        playPrimary(true)
    else if id = "gotomovie"
        dtCloseSheet()
        m.top.navigateRequest = { destination: "MovieDetail", id: m.top.itemId, season: -1, episode: -1, highlightTrackId: "", channelName: "", name: "" }
    else if id = "gotoshow"
        ep = focusedEpisode()
        dtCloseSheet()
        if ep <> invalid then m.top.navigateRequest = { destination: "EpisodeDetail", id: iplIntStr(m.detail.id), episode: ep.id }
    end if
end sub

' ------------------------------------------------------------ text panel

' The full-text panel (TvTextPanel): title, subtitle,
' the whole body, scrolled with up/down.
sub dtOpenText(title as string, subtitle as string, body as string, starText as string)
    dtOpenSheet({ kind: "text", title: title, subtitle: subtitle, body: body, starText: starText, scrollY: 0 })
end sub

sub dtBuildTextSheet()
    sh = m.sheet
    panel = dtSheetPanel(1040)
    panel.appendChild(uiLabel(sh.title, 44, 32, 900, 48, 20, "extrabold", "0xFFFFFFFF", "left"))
    sx = 44
    if sh.subtitle <> ""
        panel.appendChild(uiLabel(sh.subtitle, sx, 88, 700, 32, 13, "regular", "0xFFFFFF99", "left"))
        sx = sx + uiTextWidth(sh.subtitle, 13, "regular") + 12
    end if
    if sh.starText <> ""
        panel.appendChild(uiIcon("star", sx, 90, 26, "0xFBBF24FF"))
        panel.appendChild(uiLabel(sh.starText, sx + 34, 88, 200, 32, 13, "bold", "0xFBBF24FF", "left"))
    end if
    lines = dtWrapCount(sh.body, 15, "regular", 952)
    if lines < 1 then lines = 1
    bodyH = lines * 46
    maxScroll = bodyH - 880
    if maxScroll < 0 then maxScroll = 0
    sh.maxScroll = maxScroll
    if sh.scrollY > maxScroll then sh.scrollY = maxScroll
    clip = uiGroup(44, 140)
    clip.clippingRect = [0, 0, 952, 880]
    inner = uiGroup(0, -sh.scrollY)
    inner.appendChild(uiParagraph(sh.body, 0, 0, 952, 15, 23, 10000, "regular", "0xFFFFFFE6"))
    clip.appendChild(inner)
    panel.appendChild(clip)
    sh.inner = inner
    m.sheetItems = []
end sub

' ------------------------------------------------------------ review composer

' The review composer (ReviewComposerSheet): stars,
' the words (through the MiniKeyboard), the spoiler and
' only-me switches, Cancel / Post. Seeded from my
' existing review for the page's title; episode/season
' targets seed their stars only (see the header).
sub dtOpenComposer(target as object)
    hasValue = false
    value = -1.0
    bodyText = ""
    spoiler = false
    shared = true
    canWords = false
    canRate = false
    isMine = false
    if target.kind = m.top.kind and target.id = m.top.itemId
        page = m.reviewsPage
        if page <> invalid
            canWords = page.can.words
            canRate = page.can.rate
            if page.mine <> invalid
                isMine = true
                if page.mine.rating > 0
                    hasValue = true
                    value = page.mine.rating
                end if
                bodyText = page.mine.body
                spoiler = page.mine.spoiler
                shared = page.mine.shared
            else if page.hasRating
                hasValue = true
                value = page.rating
            end if
        end if
    else
        tr = invalid
        if target.kind = "episode" and m.epRatings.DoesExist(target.id) then tr = m.epRatings[target.id]
        if target.kind = "season" then tr = m.seasonRating
        if tr <> invalid
            hasValue = tr.hasRating
            value = tr.rating
            canRate = tr.can.rate
        end if
        if m.reviewsPage <> invalid then canWords = m.reviewsPage.can.words
    end if
    dtOpenSheet({ kind: "composer", target: target, hasValue: hasValue, value: value, body: bodyText, spoiler: spoiler, shared: shared, canWords: canWords, canRate: canRate, isMine: isMine, error: "" })
end sub

sub dtBuildComposerSheet()
    sh = m.sheet
    panel = dtSheetPanel(1040)
    kicker = "RATE AND REVIEW"
    if sh.isMine or sh.hasValue then kicker = "YOUR REVIEW"
    panel.appendChild(uiLabel(kicker, 44, 40, 600, 26, 11, "bold", "0x9AA0AAFF", "left"))
    panel.appendChild(uiLabel(sh.target.title, 44, 70, 900, 48, 20, "extrabold", "0xFFFFFFFF", "left"))
    m.sheetItems = []
    y = 150
    if sh.canRate
        pill = uiGroup(44, y)
        pill.appendChild(uiRound(0, 0, 372, 84, 42, "0xFFFFFF1A"))
        ringS = uiRing(0, 0, 372, 84, 42, 2, "0xFFFFFFD9")
        pill.appendChild(ringS)
        for i = 0 to 4
            f = 0.0
            if sh.hasValue then f = vdStarFill(sh.value, i)
            dtStar(pill, 14 + i * 70, 12, 60, f, "0xFBBF24FF", "0xFFFFFF47")
        end for
        panel.appendChild(pill)
        if not sh.hasValue
            panel.appendChild(uiLabel("◀ ▶ to rate", 440, y + 20, 300, 40, 12.5, "regular", "0x9AA0AAFF", "left"))
        else
            panel.appendChild(uiLabel(vdStarText(true, sh.value), 440, y + 18, 300, 44, 15, "bold", "0xFFFFFFFF", "left"))
        end if
        m.sheetItems.Push({ id: "stars", group: pill, ring: ringS })
        y = y + 110
    end if
    if sh.canWords
        boxG = uiGroup(44, y)
        boxG.appendChild(uiRound(0, 0, 952, 150, 16, "0xFFFFFF0A"))
        ringB = uiRing(0, 0, 952, 150, 16, 2, "0xFFFFFF14")
        boxG.appendChild(ringB)
        bodyShow = sh.body
        bodyColor = "0xE6E7EAFF"
        if bodyShow = ""
            bodyShow = "What did you think? (optional)"
            bodyColor = "0xFFFFFF66"
        end if
        boxG.appendChild(uiParagraph(bodyShow, 16, 14, 920, 15, 21, 3, "regular", bodyColor))
        panel.appendChild(boxG)
        m.sheetItems.Push({ id: "body", group: boxG, ring: ringB })
        y = y + 166
        words = 0
        if sh.body <> "" then words = sh.body.Split(" ").Count()
        if words > 4600
            panel.appendChild(uiLabel(iplIntStr(5000 - words) + " words left", 44, y, 600, 28, 12, "regular", "0x9AA0AAFF", "left"))
            y = y + 36
        end if
        ' the spoiler switch
        sp = dtSwitchRow(panel, y, "Has spoilers", "Blurred for everyone until they open it.", sh.spoiler)
        m.sheetItems.Push({ id: "spoiler", group: sp.group, focusBg: sp.focusBg, track: sp.track, knob: sp.knob })
        y = y + 108
        ' the only-me switch
        omHelp = "Everyone on the server can see it."
        if not sh.shared then omHelp = "Only you can see it."
        om = dtSwitchRow(panel, y, "Only me", omHelp, not sh.shared)
        m.sheetItems.Push({ id: "onlyme", group: om.group, focusBg: om.focusBg, track: om.track, knob: om.knob })
        y = y + 108
    end if
    if sh.error <> ""
        panel.appendChild(uiLabel(sh.error, 44, y, 900, 32, 13, "regular", "0xFF8080FF", "left"))
        y = y + 44
    end if
    ' Cancel / Post
    cancelG = uiGroup(44, y)
    cbg = uiRound(0, 0, 160, 64, 32, "0x00000000")
    cancelG.appendChild(cbg)
    cring = uiRing(0, 0, 160, 64, 32, 2, "0xFFFFFF38")
    cancelG.appendChild(cring)
    clab = uiLabel("Cancel", 0, 0, 160, 64, 13, "bold", "0xFFFFFFFF", "center")
    cancelG.appendChild(clab)
    panel.appendChild(cancelG)
    postLabel = "Post"
    if sh.isMine then postLabel = "Save"
    postG = uiGroup(220, y)
    pbg = uiRound(0, 0, 160, 64, 32, m.theme.accent)
    if not sh.hasValue then pbg = uiRound(0, 0, 160, 64, 32, "0xFFFFFF1F")
    postG.appendChild(pbg)
    plab = uiLabel(postLabel, 0, 0, 160, 64, 13, "bold", "0xFFFFFFFF", "center")
    if not sh.hasValue then plab.color = "0xFFFFFF66"
    postG.appendChild(plab)
    panel.appendChild(postG)
    m.sheetItems.Push({ id: "cancel", group: cancelG, bg: cbg, ring: cring, label: clab })
    m.sheetItems.Push({ id: "post", group: postG, bg: pbg, label: plab })
    dtApplySheetFocus()
end sub

' A settings switch row: title + help on the left, the
' track + knob riding the right end of the panel.
function dtSwitchRow(panel as object, y as integer, title as string, help as string, on as boolean) as object
    g = uiGroup(44, y)
    focusBg = uiRound(0, 0, 952, 92, 16, "0xFFFFFFFF")
    focusBg.opacity = 0.0
    g.appendChild(focusBg)
    g.appendChild(uiLabel(title, 16, 10, 600, 34, 15, "semibold", "0xFFFFFFFF", "left"))
    g.appendChild(uiLabel(help, 16, 48, 700, 28, 12, "regular", "0x9AA0AAFF", "left"))
    trackColor = "0xFFFFFF33"
    if on then trackColor = m.theme.accent
    track = uiRound(832, 18, 104, 56, 28, trackColor)
    g.appendChild(track)
    knobX = 838
    if on then knobX = 886
    knob = uiRound(knobX, 24, 44, 44, 22, "0xFFFFFFFF")
    g.appendChild(knob)
    panel.appendChild(g)
    return { group: g, focusBg: focusBg, track: track, knob: knob }
end function

sub dtPressComposerItem(item as object)
    sh = m.sheet
    if item.id = "body"
        dtOpenKeyboard()
    else if item.id = "spoiler"
        sh.spoiler = not sh.spoiler
        dtBuildSheet()
    else if item.id = "onlyme"
        sh.shared = not sh.shared
        dtBuildSheet()
    else if item.id = "cancel"
        dtCloseSheet()
    else if item.id = "post"
        if not sh.hasValue then return
        sh.error = ""
        body = vdSaveReviewBody(sh.hasValue, sh.value, sh.body, sh.canWords, sh.spoiler, sh.shared)
        fireApi("reviewsave", "post", "/api/player/reviews/" + sh.target.kind + "/" + sh.target.id, body)
    end if
end sub

' ------------------------------------------------------------ sheet focus + keys

sub dtApplySheetFocus()
    if m.sheet = invalid then return
    for i = 0 to m.sheetItems.Count() - 1
        it = m.sheetItems[i]
        focused = (i = m.sheetIdx)
        if m.sheet.kind = "versions"
            if focused
                uiTint(it.bg, "0xFFFFFFFF")
                it.ring.visible = false
                uiTint(it.icon, m.theme.ink)
                it.head.color = m.theme.ink
                it.det.color = "0x0B0D1499"
            else
                uiTint(it.bg, "0xFFFFFF0F")
                it.ring.visible = true
                uiTint(it.icon, "0xFFFFFFFF")
                it.head.color = "0xFFFFFFFF"
                it.det.color = "0xFFFFFF99"
            end if
        else if m.sheet.kind = "composer"
            if it.id = "stars"
                if focused then it.ring.opacity = 1.0 else it.ring.opacity = 0.35
            else if it.id = "body"
                if focused then uiTint(it.ring, "0xFFFFFFFF") else uiTint(it.ring, "0xFFFFFF14")
            else if it.id = "spoiler" or it.id = "onlyme"
                if focused then it.focusBg.opacity = 0.08 else it.focusBg.opacity = 0.0
            else if it.id = "cancel"
                if focused
                    uiTint(it.bg, "0xFFFFFFFF")
                    it.ring.visible = false
                    it.label.color = m.theme.ink
                else
                    uiTint(it.bg, "0x00000000")
                    it.ring.visible = true
                    it.label.color = "0xFFFFFFFF"
                end if
            else if it.id = "post"
                if focused and m.sheet.hasValue
                    uiTint(it.bg, "0xFFFFFFFF")
                    it.label.color = m.theme.ink
                else if m.sheet.hasValue
                    uiTint(it.bg, m.theme.accent)
                    it.label.color = "0xFFFFFFFF"
                end if
            end if
        end if
    end for
end sub

function dtSheetKey(key as string) as boolean
    sh = m.sheet
    if key = "back"
        dtCloseSheet()
        return true
    end if
    if sh.kind = "text"
        if key = "down"
            sh.scrollY = sh.scrollY + 220
            if sh.scrollY > sh.maxScroll then sh.scrollY = sh.maxScroll
            if sh.inner <> invalid then sh.inner.translation = [0, -sh.scrollY]
        else if key = "up"
            sh.scrollY = sh.scrollY - 220
            if sh.scrollY < 0 then sh.scrollY = 0
            if sh.inner <> invalid then sh.inner.translation = [0, -sh.scrollY]
        end if
        return true
    end if
    if sh.kind = "rate"
        if key = "right" then dtRateAdjust(1)
        if key = "left" then dtRateAdjust(-1)
        return true
    end if
    if sh.kind = "more"
        ' the rows hold real focus: up/down move it node
        ' to node, OK activates the row that holds it
        if key = "down"
            dtFocusMoreRow(m.sheetIdx + 1)
        else if key = "up"
            dtFocusMoreRow(m.sheetIdx - 1)
        else if key = "OK"
            cur = dtFocusedMoreItem()
            if cur <> invalid then dtPressMoreItem(cur.id)
        end if
        return true
    end if
    ' versions / composer: a vertical item list
    if key = "down"
        if m.sheetIdx < m.sheetItems.Count() - 1
            m.sheetIdx = m.sheetIdx + 1
            dtApplySheetFocus()
        end if
        return true
    else if key = "up"
        if m.sheetIdx > 0
            m.sheetIdx = m.sheetIdx - 1
            dtApplySheetFocus()
        end if
        return true
    else if key = "left" or key = "right"
        if sh.kind = "composer" and m.sheetItems.Count() > 0
            cur = m.sheetItems[m.sheetIdx]
            if cur.id = "stars"
                if key = "right" then dtRateAdjust(1) else dtRateAdjust(-1)
            end if
        end if
        return true
    else if key = "OK"
        if m.sheetItems.Count() = 0 then return true
        cur = m.sheetItems[m.sheetIdx]
        if sh.kind = "versions"
            v = cur.version
            dtPlayVersion(v)
        else if sh.kind = "composer"
            dtPressComposerItem(cur)
        end if
        return true
    end if
    return true
end function

' ------------------------------------------------------------ composer keyboard
' The SearchScreen MiniKeyboard pattern: the keyboard
' node takes focus. Down at the keyboard's bottom edge
' moves focus to the Done button (Up hands it back);
' OK on Done commits the words into the composer.
' Back commits too (commit-on-close) — discarding is
' the composer sheet's own Cancel row, not Back.

function dtTextBox() as dynamic
    if m.kb = invalid then return invalid
    tbox = m.kb.textEditBox
    if tbox = invalid then tbox = m.kb.findNode("textEditBox")
    return tbox
end function

sub dtOpenKeyboard()
    if m.sheet = invalid then return
    m.kbOpen = true
    m.kbGroup.visible = true
    if m.kbTitle <> invalid then m.kbTitle.text = "Your review"
    tbox = dtTextBox()
    if tbox <> invalid
        tbox.text = m.sheet.body
        tbox.hintText = "What did you think? (optional)"
    end if
    if m.kb <> invalid then m.kb.setFocus(true)
    dtStyleKbDone(false)
end sub

' The Done button's focus dress: AccentLight fill and
' a slight grow while it holds focus; plain white at
' rest (the keyboard shows its own cursor then).
sub dtStyleKbDone(focused as boolean)
    if m.kbDoneBtn = invalid then return
    if focused
        m.kbDoneBtn.scaleRotateCenter = [110, 28]
        anScaleTo(m.kbDoneBtn, 1.08, 150.0)
        if m.kbDoneBg <> invalid then m.kbDoneBg.color = m.theme.accent_light
    else
        anScaleTo(m.kbDoneBtn, 1.0, 150.0)
        if m.kbDoneBg <> invalid then m.kbDoneBg.color = "0xFFFFFFFF"
    end if
end sub

sub dtCloseKeyboard(commit as boolean)
    if commit and m.sheet <> invalid
        tbox = dtTextBox()
        if tbox <> invalid then m.sheet.body = tbox.text
    end if
    m.kbOpen = false
    m.kbGroup.visible = false
    m.top.setFocus(true)
    if m.sheet <> invalid then dtBuildSheet()
end sub
