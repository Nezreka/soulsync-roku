' MusicDetailScreen — the pushed music detail pages:
' artist, album, playlist, discover playlist.
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of CinemaMusicDetailScreens.kt
' (CinemaArtistDetailScreen, CinemaAlbumDetailScreen,
' CinemaDiscographyRail) + MusicScreens.kt
' (PlaylistDetailScreen, DiscoverPlaylistDetailScreen) +
' AlbumMoreRows.kt at Android main dece11d (0.8.4). All
' data shaping lives in source/player/musiclogic.brs; this
' file owns load orchestration, rendering and focus.
' Studies: docs/pages/music-detail.md, docs/pages/playlists.md.
'
' DIVERGENCE (marked): the ratings subsystem (HeroRating,
' the AlbumRatePill, the reviews section) is not ported —
' the rate pill is not drawn, as on the video detail.
' DIVERGENCE: the group download button (artist / album /
' playlist pages) belongs to the downloads subsystem and
' is not drawn; the nothing-to-download NOTE on playlist
' pages is drawn, with Android's exact words.
' DIVERGENCE: genre chips, the style chip and the About
' tags render as hero / card text, not focus stops — they
' navigate to SearchQuery, and Search is a later milestone
' (the destination stub-routes in the shell).
' DIVERGENCE: the seed skeletons are the standard loading
' group (the seed's title and art paint in the hero while
' loading, which is what the seeds are for).
' DIVERGENCE: the discover detail's playables take their
' artwork from the navigation seed's art (the card the
' user clicked); the discover detail envelope carries no
' cover of its own.
' DIVERGENCE: the playlist queue buttons (Play next / Add
' to queue) never render: muShowsQueueActions is ported,
' but its "something is playing" input is always false —
' Roku has no playback coordinator yet (the same standing
' note as the play hand-off).
' DIVERGENCE: no playback coordinator, so a track row's
' "now playing" active state never shows.

sub init()
    m.canvasRect = m.top.findNode("canvasRect")
    m.heroGroup = m.top.findNode("heroGroup")
    m.rowsClip = m.top.findNode("rowsClip")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.errorGroup = m.top.findNode("errorGroup")
    m.errorLabel = m.top.findNode("errorLabel")
    m.retryGroup = m.top.findNode("retryGroup")
    m.clockLabel = m.top.findNode("clockLabel")
    m.theme = thDefaultTheme()
    m.clockTimer = CreateObject("roSGNode", "Timer")
    m.clockTimer.duration = 15
    m.clockTimer.repeat = true
    m.clockTimer.observeField("fire", "onClockTimer")
    m.top.appendChild(m.clockTimer)
    m.pollTimer = CreateObject("roSGNode", "Timer")
    m.pollTimer.duration = 2
    m.pollTimer.repeat = false
    m.pollTimer.observeField("fire", "onPollTimer")
    m.top.appendChild(m.pollTimer)
    resetDetailState()
    updateClock()
    m.clockTimer.control = "start"
end sub

sub onThemeData()
    td = m.top.themeData
    if td <> invalid and rkType(td) = "roAssociativeArray" and td.Count() > 0
        m.theme = td
        applyTheme()
    end if
end sub

sub applyTheme()
    if m.canvasRect <> invalid then m.canvasRect.color = m.theme.bg
    if m.detail <> invalid then buildHero()
    if m.rows.Count() > 0 then rebuildRows()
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
    m.failed = false
    m.revoked = false
    m.baseUrl = ""
    m.attempt = 0
    m.tagEpoch = {}
    m.kind = "album"
    m.itemId = ""
    m.detail = invalid
    m.topTracks = []
    m.yourPlays = invalid
    m.fansAlbums = []
    m.albumMore = invalid
    m.moreByArtist = []
    m.reqStates = {}
    m.reqQueue = []
    m.pollCount = 0
    m.aboutExpanded = false
    m.likedState = { ids: {}, keys: {} }
    m.likedLoaded = false
    m.likedLoading = false
    m.likePendings = {}
    m.radioCtx = invalid
    m.fallbackPending = false
    m.fallbackShuffled = false
    ' hero + rows focus
    m.actions = []
    m.actionNodes = []
    m.actionIdx = 0
    m.focusZone = "actions"
    m.rows = []
    m.rowIdx = 0
    m.rowsScrollY = 0
end sub

' ------------------------------------------------------------ load

sub startDetail()
    resetDetailState()
    m.kind = m.top.kind
    m.itemId = m.top.itemId
    record = vaultLoad()
    if record = invalid
        m.top.deviceRevoked = true
        return
    end if
    m.baseUrl = record.last_working_base_url
    while right(m.baseUrl, 1) = "/"
        m.baseUrl = left(m.baseUrl, len(m.baseUrl) - 1)
    end while
    ' the rows clip sits under the hero, whose height is
    ' per kind
    clipY = 430
    if m.kind = "artist" then clipY = 400
    if m.kind = "playlist" or m.kind = "discover" then clipY = 300
    m.rowsClip.translation = [0, clipY]
    m.rowsClip.clippingRect = [0, 0, 1620, 1080 - clipY]
    m.loading = true
    m.loadingGroup.visible = true
    m.rowsClip.visible = false
    m.errorGroup.visible = false
    buildSeedHero()
    if m.kind = "artist"
        fireApi("detail", "get", "/api/library/v2/artists/" + hmUrlEncode(m.itemId), "")
        fireApi("toptracks", "get", "/api/player/music/artist/" + hmUrlEncode(m.itemId) + "/top?limit=10", "")
        fireApi("yourplays", "get", "/api/library/v2/artists/" + hmUrlEncode(m.itemId) + "/your-plays", "")
    else if m.kind = "album"
        fireApi("detail", "get", "/api/library/v2/albums/" + hmUrlEncode(m.itemId) + "?resolve=1", "")
        fireApi("more", "get", "/api/player/music/album/" + hmUrlEncode(m.itemId) + "/more?limit=12", "")
    else if m.kind = "playlist"
        fireApi("detail", "get", "/api/player/playlists/" + hmUrlEncode(m.itemId), "")
    else if m.kind = "discover"
        fireApi("detail", "get", "/api/player/discover-playlists/" + hmUrlEncode(m.itemId), "")
    end if
    ensureLikedLoaded()
end sub

sub fireApi(tag as string, operation as string, path as string, body as string)
    m.attempt = m.attempt + 1
    m.tagEpoch[tag] = m.attempt
    task = CreateObject("roSGNode", "ApiTask")
    if task = invalid
        onApiResult(tag, "unreachable", invalid)
        return
    end if
    m.top.appendChild(task)
    task.observeField("outcome", "onApiOutcomeField")
    task.tag = tag
    task.operation = operation
    task.path = path
    task.body = body
    task.epoch = m.attempt
    task.control = "RUN"
end sub

sub onApiOutcomeField(event as object)
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid then return
    tag = task.tag
    outcome = task.outcome
    data = task.data
    epoch = task.epoch
    m.top.removeChild(task)
    if m.tagEpoch.DoesExist(tag) and epoch < m.tagEpoch[tag] then return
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
        onDetailResult(outcome, data)
        return
    end if
    if tag = "toptracks"
        if outcome = "success" and data <> invalid
            m.topTracks = muParseTopTracks(data)
            if m.loaded then rebuildRows()
        end if
        return
    end if
    if tag = "yourplays"
        if outcome = "success" and data <> invalid
            m.yourPlays = muParseYourPlays(data)
            if m.loaded then rebuildRows()
        end if
        return
    end if
    if tag = "fansgenre"
        if outcome = "success" and data <> invalid and m.detail <> invalid
            page = muParseAlbumsPage(data)
            m.fansAlbums = muFansAlsoLikeFilter(page.items, m.detail)
            if m.loaded then rebuildRows()
        end if
        return
    end if
    if tag = "more"
        if outcome = "success" and data <> invalid
            m.albumMore = muParseAlbumMore(data)
            if m.loaded then rebuildRows()
        end if
        return
    end if
    if tag = "artistmore"
        if outcome = "success" and data <> invalid
            ad = muParseArtistDetail(data)
            if ad <> invalid and m.detail <> invalid
                mine = []
                for each a in ad.albums
                    if a.id <> m.detail.id then mine.Push(a)
                end for
                for each a in ad.eps
                    if a.id <> m.detail.id then mine.Push(a)
                end for
                seen = {}
                dedup = []
                for each a in mine
                    if not seen.DoesExist(a.idStr)
                        seen[a.idStr] = true
                        dedup.Push(a)
                    end if
                end for
                m.moreByArtist = hmTake(dedup, 16)
                if m.loaded then rebuildRows()
            end if
        end if
        return
    end if
    if tag = "fallbackAlbum"
        if outcome = "success" and data <> invalid
            ad = muParseAlbumDetail(data)
            if ad <> invalid and m.detail <> invalid
                ' the artist Play/Shuffle fallback (Cinema
                ' MusicDetailScreens): the album's owned
                ' tracks as playables with the ARTIST
                ' page's name as subtitle and the tracks'
                ' raw titles — and the shuffle flag applies
                ' to this list too
                cover = muAlbumCoverUrl(m.baseUrl, ad)
                playables = []
                for each t in ad.tracks
                    if muTrackIsOwned(t)
                        playables.Push(muPlayable(m.baseUrl, t.idStr, t.title, m.detail.name, cover, ad.idStr, t.duration))
                    end if
                end for
                if m.fallbackShuffled then playables = muShuffle(playables, shuffleSeed())
                playPlayables(playables)
            end if
        end if
        m.fallbackPending = false
        return
    end if
    if tag = "radioAlbum"
        onRadioAlbumResult(outcome, data)
        return
    end if
    if tag = "request"
        onRequestResult(outcome, data)
        return
    end if
    if tag = "likedPlaylists"
        onLikedPlaylists(outcome, data)
        return
    end if
    if tag = "likedDetail"
        if outcome = "success" and data <> invalid
            detail = muParsePlaylistDetail(data)
            if detail <> invalid then m.likedState = muLikedSeed(detail)
        end if
        m.likedLoaded = true
        m.likedLoading = false
        if m.loaded then rebuildRows()
        return
    end if
    if left(tag, 5) = "like:" or left(tag, 7) = "unlike:"
        ' the like key rides after the prefix
        key = ""
        if left(tag, 5) = "like:" then key = mid(tag, 6)
        if left(tag, 7) = "unlike:" then key = mid(tag, 8)
        onLikeResult(outcome, key)
        return
    end if
end sub

sub onDetailResult(outcome as string, data as dynamic)
    parsed = invalid
    if outcome = "success" and data <> invalid
        if m.kind = "artist" then parsed = muParseArtistDetail(data)
        if m.kind = "album" then parsed = muParseAlbumDetail(data)
        if m.kind = "playlist" then parsed = muParsePlaylistDetail(data)
        if m.kind = "discover" then parsed = muParseDiscoverDetail(data)
    end if
    if parsed = invalid
        if m.kind = "album" and m.pollCount > 0
            ' a poll refetch failing keeps the page (the
            ' tracklist just stays as it was) AND keeps
            ' polling: pollAlbumTracklist rides through
            ' errors until the 60 s bound
            if m.detail <> invalid and m.detail.tracklistPending and m.pollCount < 30
                m.pollTimer.control = "start"
            end if
            return
        end if
        m.failed = true
        m.loadingGroup.visible = false
        m.errorGroup.visible = true
        if m.kind = "artist" then m.errorLabel.text = "Artist not found."
        if m.kind = "album" then m.errorLabel.text = "Album not found."
        if m.kind = "playlist" or m.kind = "discover" then m.errorLabel.text = "Playlist not found."
        buildRetry()
        return
    end if
    ' a poll update swaps the data only — focus stays
    ' where the user left it; the move to the actions
    ' zone happens on the first load alone
    firstLoad = not m.loaded
    m.detail = parsed
    m.loaded = true
    if firstLoad
        m.focusZone = "actions"
        m.actionIdx = 0
    end if
    m.loadingGroup.visible = false
    m.rowsClip.visible = true
    buildHero()
    rebuildRows()
    if m.kind = "artist"
        genre = muGenreSeed(m.detail)
        if genre <> ""
            fireApi("fansgenre", "get", "/api/library/v2/albums?page=1&limit=32&sort=added&genre=" + hmUrlEncode(genre), "")
        end if
    end if
    if m.kind = "album"
        if m.detail.tracklistPending and m.pollCount < 30
            m.pollTimer.control = "start"
        end if
        if m.detail.primaryArtistId >= 0
            fireApi("artistmore", "get", "/api/library/v2/artists/" + iplIntStr(m.detail.primaryArtistId), "")
        end if
    end if
end sub

sub onPollTimer()
    ' pollAlbumTracklist: refetch (resolve = true) every
    ' 2 s while the tracklist is pending, up to 60 s
    if m.kind <> "album" or m.detail = invalid then return
    if not m.detail.tracklistPending then return
    m.pollCount = m.pollCount + 1
    fireApi("detail", "get", "/api/library/v2/albums/" + hmUrlEncode(m.itemId) + "?resolve=1", "")
end sub

sub buildRetry()
    while m.retryGroup.getChildCount() > 0
        m.retryGroup.removeChildIndex(0)
    end while
    m.retryNode = invalid
    if m.kind <> "album" then return
    ' only the album page offers Retry (CinemaAlbumDetail's
    ' error box); the others show the label alone
    node = buildDetailPill("Retry", false)
    m.retryGroup.appendChild(node.group)
    m.retryNode = node
    m.focusZone = "retry"
    styleRetry()
end sub

sub styleRetry()
    if m.retryNode = invalid then return
    if m.focusZone = "retry"
        m.retryNode.bg.color = "0xFFFFFFFF"
        m.retryNode.label.color = m.theme.ink
    else
        m.retryNode.bg.color = "0x00000057"
        m.retryNode.label.color = "0xFFFFFFFF"
    end if
end sub

function buildDetailPill(label as string, primary as boolean) as object
    w = len(label) * 11 + 56
    g = CreateObject("roSGNode", "Group")
    bg = CreateObject("roSGNode", "Rectangle")
    bg.width = w
    bg.height = 46
    if primary
        bg.color = m.theme.accent
    else
        bg.color = "0x00000057"
    end if
    g.appendChild(bg)
    lab = CreateObject("roSGNode", "Label")
    lab.width = w
    lab.height = 46
    lab.horizAlign = "center"
    lab.vertAlign = "center"
    lab.font = "font:SmallBoldSystemFont"
    lab.text = label
    if primary
        lab.color = m.theme.on_accent
    else
        lab.color = "0xFFFFFFFF"
    end if
    g.appendChild(lab)
    return { group: g, bg: bg, label: lab, w: w }
end function

' ------------------------------------------------------------ likes

sub ensureLikedLoaded()
    if m.likedLoaded or m.likedLoading then return
    m.likedLoading = true
    fireApi("likedPlaylists", "get", "/api/player/playlists", "")
end sub

sub onLikedPlaylists(outcome as string, data as dynamic)
    if outcome = "success" and data <> invalid
        pls = muParsePlaylists(data)
        for each p in pls.all
            if lcase(p.name) = "liked songs"
                if hmIsIntText(p.idStr)
                    fireApi("likedDetail", "get", "/api/player/playlists/" + p.idStr, "")
                    return
                end if
            end if
        end for
    end if
    m.likedLoaded = true
    m.likedLoading = false
end sub

function detailLikeKey(ref as object) as string
    ' LikedTracksState's per-track key: the library id
    ' when the ref carries one, else the artist|title key.
    if ref.hasLibId and ref.libId <> "" then return "id:" + ref.libId
    return "key:" + muLikedKey(ref.artist, ref.title)
end function

sub toggleLikeRef(ref as object)
    ' LikedTracksState.toggle via a SongRefPayload-shaped
    ' ref {title, artist, album, hasAlbum, durationMs,
    ' hasDuration, libId, hasLibId}. Each track's pending
    ' flip is kept separately (keyed by the track's like
    ' key, which rides in the task tag), so in-flight
    ' toggles roll back independently.
    was = muIsLiked(m.likedState, ref.libId, ref.artist, ref.title)
    nowLiked = not was
    muLikedSet(m.likedState, ref.libId, ref.artist, ref.title, nowLiked)
    key = detailLikeKey(ref)
    if m.likePendings = invalid then m.likePendings = {}
    m.likePendings[key] = { ref: ref, was: was }
    body = muSongRefBody(ref.title, ref.artist, ref.album, ref.hasAlbum, ref.durationMs, ref.hasDuration, ref.libId, ref.hasLibId)
    if nowLiked
        fireApi("like:" + key, "post", "/api/user-playlists/liked", body)
    else
        fireApi("unlike:" + key, "post", "/api/user-playlists/liked/remove", body)
    end if
    rebuildRows()
end sub

sub onLikeResult(outcome as string, key as string)
    if m.likePendings = invalid then return
    if not m.likePendings.DoesExist(key) then return
    p = m.likePendings[key]
    if outcome <> "success"
        ref = p.ref
        muLikedSet(m.likedState, ref.libId, ref.artist, ref.title, p.was)
        rebuildRows()
    end if
    m.likePendings.Delete(key)
end sub

function refLiked(ref as object) as boolean
    return muIsLiked(m.likedState, ref.libId, ref.artist, ref.title)
end function

' ------------------------------------------------------------ play

sub emitPlay(first as object, rest as object)
    m.top.playRequest = muPlayRequest(first, rest, "AUTO")
end sub

sub playPlayables(playables as object)
    if playables.Count() = 0 then return
    rest = []
    for i = 1 to playables.Count() - 1
        rest.Push(playables[i])
    end for
    emitPlay(playables[0], rest)
end sub

function shuffleSeed() as longinteger
    dt = CreateObject("roDateTime")
    return dt.AsSeconds() * 1000& + dt.GetMilliseconds()
end function

' ------------------------------------------------------------ hero

sub clearHero()
    while m.heroGroup.getChildCount() > 0
        m.heroGroup.removeChildIndex(0)
    end while
    m.actions = []
    m.actionNodes = []
end sub

sub addHeroLabel(x as integer, y as integer, w as integer, h as integer, font as string, color as string, text as string) as object
    lab = CreateObject("roSGNode", "Label")
    lab.translation = [x, y]
    lab.width = w
    lab.height = h
    lab.font = font
    lab.color = color
    lab.text = text
    m.heroGroup.appendChild(lab)
    return lab
end sub

sub addHeroPoster(x as integer, y as integer, w as integer, h as integer, uri as string)
    bgRect = CreateObject("roSGNode", "Rectangle")
    bgRect.translation = [x, y]
    bgRect.width = w
    bgRect.height = h
    bgRect.color = m.theme.panel_solid
    m.heroGroup.appendChild(bgRect)
    if uri <> ""
        poster = CreateObject("roSGNode", "Poster")
        poster.translation = [x, y]
        poster.width = w
        poster.height = h
        poster.loadDisplayMode = "scaleToFit"
        rkArt(poster, uri)
        m.heroGroup.appendChild(poster)
    end if
end sub

sub buildSeedHero()
    ' The seed paints while the detail loads: title (and
    ' artist / art) in the hero's places.
    clearHero()
    if m.kind = "artist"
        addHeroPoster(93, 40, 216, 216, m.top.seedArt)
        addHeroLabel(345, 44, 400, 22, "font:SmallestBoldSystemFont", m.theme.accent_light, "ARTIST")
        addHeroLabel(345, 70, 1100, 44, "font:LargeBoldSystemFont", m.theme.text_primary, m.top.seedTitle)
    else if m.kind = "album"
        addHeroPoster(93, 40, 252, 252, m.top.seedArt)
        addHeroLabel(381, 48, 1050, 44, "font:LargeBoldSystemFont", m.theme.text_primary, m.top.seedTitle)
        if m.top.seedArtist <> ""
            addHeroLabel(381, 100, 1050, 30, "font:MediumSystemFont", m.theme.accent_light, m.top.seedArtist)
        end if
    else
        addHeroLabel(93, 40, 1300, 44, "font:LargeBoldSystemFont", m.theme.text_primary, m.top.seedTitle)
    end if
end sub

sub buildHero()
    if m.detail = invalid then return
    clearHero()
    if m.kind = "artist" then buildArtistHero()
    if m.kind = "album" then buildAlbumHero()
    if m.kind = "playlist" then buildPlaylistHero()
    if m.kind = "discover" then buildDiscoverHero()
    styleActions()
end sub

sub layoutActions(y as integer)
    x = 93
    if m.kind = "artist" or m.kind = "album" then x = 345
    if m.kind = "album" then x = 381
    for i = 0 to m.actions.Count() - 1
        node = buildDetailPill(m.actions[i].label, m.actions[i].primary)
        node.group.translation = [x, y]
        m.heroGroup.appendChild(node.group)
        m.actionNodes.Push(node)
        x = x + node.w + 14
    end for
end sub

sub buildArtistHero()
    d = m.detail
    heroArt = muArtistHeroUrl(m.baseUrl, d)
    m.heroArt = heroArt
    addHeroPoster(93, 40, 216, 216, heroArt)
    addHeroLabel(345, 44, 400, 22, "font:SmallestBoldSystemFont", m.theme.accent_light, "ARTIST")
    addHeroLabel(345, 70, 1100, 44, "font:LargeBoldSystemFont", m.theme.text_primary, d.name)
    summary = muReleaseSummary(d)
    if summary <> ""
        addHeroLabel(345, 122, 1100, 28, "font:MediumSystemFont", m.theme.text_soft, summary)
    end if
    chips = []
    for each g in d.genres
        chips.Push(g)
        if chips.Count() >= 4 then exit for
    end for
    if d.style <> "" then chips.Push(d.style)
    if chips.Count() > 0
        addHeroLabel(345, 162, 1100, 26, "font:SmallSystemFont", m.theme.text_secondary, hmJoinParts(chips, "   "))
    end if
    m.actions = [
        { id: "playtop", label: "Play Top", primary: true },
        { id: "shuffle", label: "Shuffle", primary: false },
        { id: "radio", label: "Artist Radio", primary: false }
    ]
    layoutActions(300)
end sub

sub buildAlbumHero()
    d = m.detail
    cover = muAlbumCoverUrl(m.baseUrl, d)
    m.coverUrl = cover
    addHeroPoster(93, 40, 252, 252, cover)
    addHeroLabel(381, 48, 1050, 44, "font:LargeBoldSystemFont", m.theme.text_primary, d.title)
    if d.primaryArtistName <> ""
        addHeroLabel(381, 100, 1050, 30, "font:MediumSystemFont", m.theme.accent_light, d.primaryArtistName)
    end if
    playable = muPlayableTracks(m.baseUrl, d, cover)
    meta = muAlbumMetaLine(d, playable.Count())
    if meta <> ""
        addHeroLabel(381, 140, 1050, 28, "font:MediumSystemFont", m.theme.text_soft, meta)
    end if
    chips = []
    badge = muAudioBadge(d.tracks)
    if badge <> invalid then chips.Push(badge.text)
    if d.label <> "" then chips.Push(d.label)
    for each g in d.genres
        chips.Push(g)
        if chips.Count() >= 6 then exit for
    end for
    if chips.Count() > 0
        addHeroLabel(381, 180, 1050, 26, "font:SmallSystemFont", m.theme.text_secondary, hmJoinParts(chips, "   "))
    end if
    m.actions = []
    if playable.Count() > 0
        m.actions.Push({ id: "play", label: "Play Album", primary: true })
        m.actions.Push({ id: "shuffle", label: "Shuffle", primary: false })
    end if
    if d.primaryArtistId >= 0
        m.actions.Push({ id: "artist", label: "Artist", primary: false })
    end if
    missing = unrequestedMissing()
    if missing.Count() > 0
        sending = false
        for each e in missing
            if e.state = "sending" then sending = true
        end for
        lbl = "Get Missing (" + iplIntStr(missing.Count()) + ")"
        if sending then lbl = "Requesting…"
        m.actions.Push({ id: "getmissing", label: lbl, primary: false })
    end if
    layoutActions(310)
end sub

function playlistPlayableItems() as object
    out = []
    if m.detail = invalid then return out
    for each s in m.detail.songs
        if s.trackId >= 0 then out.Push(s)
    end for
    return out
end function

sub buildPlaylistHero()
    d = m.detail
    addHeroLabel(93, 40, 1300, 44, "font:LargeBoldSystemFont", m.theme.text_primary, d.name)
    if d.description <> ""
        addHeroLabel(93, 92, 1300, 28, "font:MediumSystemFont", m.theme.text_soft, d.description)
    end if
    addHeroLabel(93, 128, 1300, 26, "font:SmallSystemFont", m.theme.text_secondary, muPlural(d.songs.Count(), "track"))
    m.actions = []
    if playlistPlayableItems().Count() > 0
        m.actions.Push({ id: "play", label: "Play", primary: true })
        m.actions.Push({ id: "shuffle", label: "Shuffle", primary: false })
        ' the queue buttons (Play next / Add to queue) are
        ' gated by muShowsQueueActions(playable, playing,
        ' isVideo): with no playback coordinator the
        ' "playing" input is false, so they never render
        if muShowsQueueActions(playlistPlayableItems().Count(), false, false)
            m.actions.Push({ id: "playnext", label: "Play next", primary: false })
            m.actions.Push({ id: "queue", label: "Add to queue", primary: false })
        end if
    end if
    layoutActions(186)
    m.actionsX = 93
end sub

sub buildDiscoverHero()
    d = m.detail
    name = d.name
    if name = "" then name = m.top.seedTitle
    addHeroLabel(93, 40, 1300, 44, "font:LargeBoldSystemFont", m.theme.text_primary, name)
    meta = muPlural(d.songs.Count(), "song")
    unplayable = 0
    for each s in d.songs
        if s.trackId < 0 then unplayable = unplayable + 1
    end for
    if unplayable > 0 then meta = meta + " · " + iplIntStr(unplayable) + " not in your library"
    addHeroLabel(93, 92, 1300, 28, "font:MediumSystemFont", m.theme.text_soft, meta)
    m.actions = []
    if playlistPlayableItems().Count() > 0
        m.actions.Push({ id: "play", label: "Play", primary: true })
        m.actions.Push({ id: "shuffle", label: "Shuffle", primary: false })
        if muShowsQueueActions(playlistPlayableItems().Count(), false, false)
            m.actions.Push({ id: "playnext", label: "Play next", primary: false })
            m.actions.Push({ id: "queue", label: "Add to queue", primary: false })
        end if
    end if
    layoutActions(150)
end sub

sub styleActions()
    for i = 0 to m.actionNodes.Count() - 1
        node = m.actionNodes[i]
        act = m.actions[i]
        if m.focusZone = "actions" and m.actionIdx = i
            node.bg.color = "0xFFFFFFFF"
            node.label.color = m.theme.ink
        else if act.primary
            node.bg.color = m.theme.accent
            node.label.color = m.theme.on_accent
        else
            node.bg.color = "0x00000057"
            node.label.color = "0xFFFFFFFF"
        end if
    end for
end sub

' ------------------------------------------------------------ requests

function unrequestedMissing() as object
    ' The album page's unrequestedMissing: requestable
    ' tracks whose request state is unset or errored.
    out = []
    if m.detail = invalid then return out
    for i = 0 to m.detail.tracks.Count() - 1
        t = m.detail.tracks[i]
        if muTrackIsRequestable(t)
            key = muTrackKey(t, i + 1)
            st = ""
            if m.reqStates.DoesExist(key) then st = m.reqStates[key]
            if st = "" or st = "error"
                out.Push({ track: t, idx: i, key: key, state: st })
            end if
        end if
    end for
    return out
end function

sub requestTrackAt(idx as integer)
    t = m.detail.tracks[idx]
    if not muTrackIsRequestable(t) then return
    key = muTrackKey(t, idx + 1)
    st = ""
    if m.reqStates.DoesExist(key) then st = m.reqStates[key]
    if st = "sending" or st = "wishlist" or st = "requested" or st = "owned" then return
    m.reqStates[key] = "sending"
    m.reqPendingKey = key
    body = muRequestTrackBody(t, m.detail, idx + 1)
    fireApi("request", "post", "/api/player/music/request-track", body)
    rebuildRows()
    buildHero()
end sub

sub requestAllMissing()
    m.reqQueue = []
    for each e in unrequestedMissing()
        m.reqQueue.Push(e.idx)
    end for
    requestNextInQueue()
end sub

sub requestNextInQueue()
    if m.reqQueue.Count() = 0 then return
    idx = m.reqQueue[0]
    rest = []
    for i = 1 to m.reqQueue.Count() - 1
        rest.Push(m.reqQueue[i])
    end for
    m.reqQueue = rest
    requestTrackAt(idx)
end sub

sub onRequestResult(outcome as string, data as dynamic)
    key = m.reqPendingKey
    m.reqPendingKey = ""
    if key <> ""
        if outcome = "success" and data <> invalid
            res = muParseRequestResult(data)
            m.reqStates[key] = res.state
        else
            ' an HTTP failure reads as the error state (the
            ' badge returns to "Request"); Android's message
            ' carries the status code, which ApiTask does
            ' not surface — the badge text is unaffected
            m.reqStates[key] = "error"
        end if
    end if
    buildHero()
    rebuildRows()
    requestNextInQueue()
end sub

function reqBadgeLabel(st as string) as string
    if st = "sending" then return "Requesting…"
    if st = "wishlist" then return "In Wishlist"
    if st = "requested" then return "Requested"
    if st = "owned" then return "Owned"
    return "Request"
end function

' ------------------------------------------------------------ row builders

function buildDetailBorder(w as integer, h as integer, color as string, t as integer) as object
    g = CreateObject("roSGNode", "Group")
    top = CreateObject("roSGNode", "Rectangle")
    top.width = w
    top.height = t
    top.color = color
    g.appendChild(top)
    bot = CreateObject("roSGNode", "Rectangle")
    bot.width = w
    bot.height = t
    bot.translation = [0, h - t]
    bot.color = color
    g.appendChild(bot)
    lft = CreateObject("roSGNode", "Rectangle")
    lft.width = t
    lft.height = h
    lft.color = color
    g.appendChild(lft)
    rgt = CreateObject("roSGNode", "Rectangle")
    rgt.width = t
    rgt.height = h
    rgt.translation = [w - t, 0]
    rgt.color = color
    g.appendChild(rgt)
    g.visible = false
    return g
end function

function buildDetailSquareCard(item as object, w as integer) as object
    g = CreateObject("roSGNode", "Group")
    bgRect = CreateObject("roSGNode", "Rectangle")
    bgRect.width = w
    bgRect.height = w
    bgRect.color = m.theme.panel_solid
    g.appendChild(bgRect)
    poster = CreateObject("roSGNode", "Poster")
    poster.width = w
    poster.height = w
    poster.loadDisplayMode = "scaleToFit"
    if item.art <> "" then rkArt(poster, item.art)
    g.appendChild(poster)
    border = buildDetailBorder(w, w, "0xFFFFFFEB", 3)
    g.appendChild(border)
    title = CreateObject("roSGNode", "Label")
    title.translation = [0, w + 6]
    title.width = w
    title.height = 24
    title.font = "font:SmallBoldSystemFont"
    title.color = m.theme.text_primary
    title.text = item.title
    g.appendChild(title)
    subLab = CreateObject("roSGNode", "Label")
    subLab.translation = [0, w + 30]
    subLab.width = w
    subLab.height = 20
    subLab.font = "font:SmallSystemFont"
    subLab.color = m.theme.text_secondary
    subLab.text = item.subtitle
    g.appendChild(subLab)
    return { group: g, border: border, title: title, sub: subLab, w: w, h: w + 54 }
end function

function newDetailRowGroup() as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [93, 0]
    return g
end function

sub addDetailRailRow(title as string, items as object, cardW as integer)
    if items.Count() = 0 then return
    g = newDetailRowGroup()
    inner = CreateObject("roSGNode", "Group")
    inner.translation = [0, 44]
    g.appendChild(inner)
    titleLab = CreateObject("roSGNode", "Label")
    titleLab.width = 1200
    titleLab.height = 32
    titleLab.font = "font:MediumBoldSystemFont"
    titleLab.color = m.theme.text_primary
    titleLab.text = title
    g.appendChild(titleLab)
    nodes = []
    x = 0
    cardH = 0
    for each item in items
        node = buildDetailSquareCard(item, cardW)
        node.group.translation = [x, 0]
        inner.appendChild(node.group)
        nodes.Push(node)
        x = x + node.w + 24
        cardH = node.h
    end for
    m.rows.Push({
        kind: "rail", height: 44 + cardH + 8, group: g, inner: inner,
        nodes: nodes, items: items, focusIdx: 0, top: 0, focusable: true
    })
end sub

sub addDetailLabelRow(text as string, big as boolean)
    g = newDetailRowGroup()
    lab = CreateObject("roSGNode", "Label")
    lab.width = 1428
    lab.height = 36
    if big
        lab.font = "font:MediumBoldSystemFont"
        lab.color = m.theme.text_primary
    else
        lab.font = "font:SmallBoldSystemFont"
        lab.color = m.theme.text_secondary
    end if
    lab.text = text
    g.appendChild(lab)
    m.rows.Push({
        kind: "label", height: 44, group: g, inner: invalid,
        nodes: [], items: [], focusIdx: 0, top: 0, focusable: false
    })
end sub

function buildHeartNodes(g as object, liked as boolean) as object
    heartBg = CreateObject("roSGNode", "Rectangle")
    heartBg.translation = [1332, 18]
    heartBg.width = 48
    heartBg.height = 48
    heartBg.color = "0x00000000"
    g.appendChild(heartBg)
    heart = CreateObject("roSGNode", "Label")
    heart.translation = [1332, 18]
    heart.width = 48
    heart.height = 48
    heart.horizAlign = "center"
    heart.vertAlign = "center"
    heart.font = "font:MediumSystemFont"
    if liked
        heart.text = "♥"
        heart.color = "0xF43F5EFF"
    else
        heart.text = "♡"
        heart.color = m.theme.text_secondary
    end if
    g.appendChild(heart)
    heartBorder = buildDetailBorder(48, 48, "0xFFFFFFEB", 3)
    heartBorder.translation = [1332, 18]
    g.appendChild(heartBorder)
    return { heart: heart, heartBorder: heartBorder }
end function

function buildTopTrackRowNode(item as object) as object
    t = item.data
    w = 1428
    h = 84
    g = CreateObject("roSGNode", "Group")
    bgRect = CreateObject("roSGNode", "Rectangle")
    bgRect.width = w
    bgRect.height = h
    bgRect.color = "0x00000000"
    g.appendChild(bgRect)
    rank = CreateObject("roSGNode", "Label")
    rank.translation = [0, 26]
    rank.width = 44
    rank.height = 32
    rank.horizAlign = "center"
    rank.font = "font:MediumBoldSystemFont"
    rank.color = m.theme.text_secondary
    rank.text = iplIntStr(item.rank)
    g.appendChild(rank)
    poster = CreateObject("roSGNode", "Poster")
    poster.width = 57
    poster.height = 57
    poster.translation = [56, 13]
    poster.loadDisplayMode = "scaleToFit"
    art = hmResolveArtwork(m.baseUrl, t.imageUrl)
    if art = "" and t.albumId >= 0 then art = hmAlbumArtwork(m.baseUrl, t.albumId)
    if art <> "" then rkArt(poster, art)
    g.appendChild(poster)
    title = CreateObject("roSGNode", "Label")
    title.translation = [130, 12]
    title.width = 860
    title.height = 28
    title.font = "font:MediumSystemFont"
    title.color = m.theme.text_primary
    title.text = t.title
    g.appendChild(title)
    parts = []
    if t.album <> "" then parts.Push(t.album)
    if t.playCount > 0 then parts.Push(iplIntStr(t.playCount) + " plays")
    subLab = CreateObject("roSGNode", "Label")
    subLab.translation = [130, 44]
    subLab.width = 860
    subLab.height = 24
    subLab.font = "font:SmallSystemFont"
    subLab.color = m.theme.text_secondary
    subLab.text = hmJoinParts(parts, " · ")
    g.appendChild(subLab)
    durLab = CreateObject("roSGNode", "Label")
    durLab.translation = [1130, 28]
    durLab.width = 150
    durLab.height = 28
    durLab.horizAlign = "right"
    durLab.font = "font:SmallSystemFont"
    durLab.color = m.theme.text_secondary
    durLab.text = muFormatDuration(t.durationMs)
    g.appendChild(durLab)
    ref = topTrackRef(t)
    hn = buildHeartNodes(g, refLiked(ref))
    border = buildDetailBorder(w, h, "0xFFFFFFEB", 3)
    g.appendChild(border)
    return { group: g, border: border, title: title, sub: subLab, heart: hn.heart, heartBorder: hn.heartBorder, bgRect: bgRect, w: w, h: h, stops: 2 }
end function

function topTrackRef(t as object) as object
    artist = t.artist
    if artist = "" and m.detail <> invalid then artist = m.detail.name
    return {
        title: t.title, artist: artist, album: t.album, hasAlbum: t.album <> "",
        durationMs: t.durationMs, hasDuration: t.durationMs >= 0&,
        libId: t.idStr, hasLibId: true
    }
end function

function buildAlbumTrackRowNode(item as object) as object
    t = item.data
    posn = item.position
    w = 1428
    h = 84
    g = CreateObject("roSGNode", "Group")
    bgRect = CreateObject("roSGNode", "Rectangle")
    bgRect.width = w
    bgRect.height = h
    bgRect.color = "0x00000000"
    g.appendChild(bgRect)
    num = posn
    if t.trackNumber >= 0 then num = t.trackNumber
    numLab = CreateObject("roSGNode", "Label")
    numLab.translation = [0, 26]
    numLab.width = 48
    numLab.height = 32
    numLab.horizAlign = "center"
    numLab.font = "font:MediumSystemFont"
    numLab.color = m.theme.text_secondary
    numLab.text = iplIntStr(num)
    g.appendChild(numLab)
    titleTxt = muTrackDisplayTitle(t, posn)
    title = CreateObject("roSGNode", "Label")
    title.translation = [64, 26]
    title.width = 760
    title.height = 32
    title.font = "font:MediumSystemFont"
    title.color = m.theme.text_primary
    title.text = titleTxt
    g.appendChild(title)
    ' the explicit + format pills ride after the title
    pillX = 64 + len(titleTxt) * 10 + 14
    if t.explicit
        eLab = CreateObject("roSGNode", "Label")
        eLab.translation = [pillX, 28]
        eLab.width = 26
        eLab.height = 28
        eLab.horizAlign = "center"
        eLab.font = "font:SmallestBoldSystemFont"
        eLab.color = m.theme.text_secondary
        eLab.text = "E"
        g.appendChild(eLab)
        pillX = pillX + 34
    end if
    if t.file <> invalid and t.file.format <> ""
        fLab = CreateObject("roSGNode", "Label")
        fLab.translation = [pillX, 28]
        fLab.width = 120
        fLab.height = 28
        fLab.font = "font:SmallestBoldSystemFont"
        fLab.color = m.theme.text_secondary
        fLab.text = ucase(t.file.format)
        g.appendChild(fLab)
    end if
    durLab = CreateObject("roSGNode", "Label")
    durLab.translation = [1130, 28]
    durLab.width = 150
    durLab.height = 28
    durLab.horizAlign = "right"
    durLab.font = "font:SmallSystemFont"
    durLab.color = m.theme.text_secondary
    durLab.text = muFormatDuration(t.duration)
    g.appendChild(durLab)
    heart = invalid
    heartBorder = invalid
    badgeBg = invalid
    badgeLabel = invalid
    stops = 1
    if muTrackIsOwned(t)
        ref = albumTrackRef(t)
        hn = buildHeartNodes(g, refLiked(ref))
        heart = hn.heart
        heartBorder = hn.heartBorder
        stops = 2
    else if muTrackIsRequestable(t)
        key = muTrackKey(t, posn)
        st = ""
        if m.reqStates.DoesExist(key) then st = m.reqStates[key]
        lbl = reqBadgeLabel(st)
        bw = len(lbl) * 9 + 30
        badgeBg = CreateObject("roSGNode", "Rectangle")
        badgeBg.translation = [1428 - bw, 25]
        badgeBg.width = bw
        badgeBg.height = 34
        badgeBg.color = "0x00000057"
        g.appendChild(badgeBg)
        badgeLabel = CreateObject("roSGNode", "Label")
        badgeLabel.translation = [1428 - bw, 25]
        badgeLabel.width = bw
        badgeLabel.height = 34
        badgeLabel.horizAlign = "center"
        badgeLabel.vertAlign = "center"
        badgeLabel.font = "font:SmallBoldSystemFont"
        badgeLabel.color = "0xFFFFFFFF"
        badgeLabel.text = lbl
        g.appendChild(badgeLabel)
        stops = 2
    end if
    border = buildDetailBorder(w, h, "0xFFFFFFEB", 3)
    g.appendChild(border)
    return { group: g, border: border, title: title, sub: invalid, heart: heart, heartBorder: heartBorder, badgeBg: badgeBg, badgeLabel: badgeLabel, bgRect: bgRect, w: w, h: h, stops: stops }
end function

function albumTrackRef(t as object) as object
    artist = "Unknown Artist"
    albumTitle = ""
    if m.detail <> invalid
        if m.detail.primaryArtistName <> "" then artist = m.detail.primaryArtistName
        albumTitle = m.detail.title
    end if
    return {
        title: t.title, artist: artist, album: albumTitle, hasAlbum: true,
        durationMs: t.duration, hasDuration: t.duration >= 0&,
        libId: t.idStr, hasLibId: t.idStr <> ""
    }
end function

function buildPlaylistTrackRowNode(item as object) as object
    s = item.data
    playable = s.trackId >= 0
    w = 1428
    h = 84
    g = CreateObject("roSGNode", "Group")
    if not playable then g.opacity = 0.45
    bgRect = CreateObject("roSGNode", "Rectangle")
    bgRect.width = w
    bgRect.height = h
    bgRect.color = "0x00000000"
    g.appendChild(bgRect)
    poster = CreateObject("roSGNode", "Poster")
    poster.width = 72
    poster.height = 72
    poster.translation = [6, 6]
    poster.loadDisplayMode = "scaleToFit"
    art = item.cover
    if art = "" and s.albumId >= 0 then art = hmAlbumArtwork(m.baseUrl, s.albumId)
    if art <> "" then rkArt(poster, art)
    g.appendChild(poster)
    title = CreateObject("roSGNode", "Label")
    title.translation = [96, 12]
    title.width = 880
    title.height = 28
    title.font = "font:MediumSystemFont"
    title.color = m.theme.text_primary
    title.text = s.title
    g.appendChild(title)
    parts = []
    if s.artist <> "" then parts.Push(s.artist)
    if s.album <> "" then parts.Push(s.album)
    subLab = CreateObject("roSGNode", "Label")
    subLab.translation = [96, 44]
    subLab.width = 880
    subLab.height = 24
    subLab.font = "font:SmallSystemFont"
    subLab.color = m.theme.text_secondary
    subLab.text = hmJoinParts(parts, " · ")
    g.appendChild(subLab)
    durLab = CreateObject("roSGNode", "Label")
    durLab.translation = [1130, 28]
    durLab.width = 150
    durLab.height = 28
    durLab.horizAlign = "right"
    durLab.font = "font:SmallSystemFont"
    durLab.color = m.theme.text_secondary
    durLab.text = muFormatDuration(s.durationMs)
    g.appendChild(durLab)
    heart = invalid
    heartBorder = invalid
    stops = 1
    if playable
        ref = playlistItemRef(s)
        hn = buildHeartNodes(g, refLiked(ref))
        heart = hn.heart
        heartBorder = hn.heartBorder
        stops = 2
    else
        mLab = CreateObject("roSGNode", "Label")
        mLab.translation = [1300, 28]
        mLab.width = 110
        mLab.height = 28
        mLab.horizAlign = "center"
        mLab.font = "font:SmallestBoldSystemFont"
        mLab.color = m.theme.text_secondary
        mLab.text = "MISSING"
        g.appendChild(mLab)
    end if
    border = buildDetailBorder(w, h, "0xFFFFFFEB", 3)
    g.appendChild(border)
    return { group: g, border: border, title: title, sub: subLab, heart: heart, heartBorder: heartBorder, bgRect: bgRect, w: w, h: h, stops: stops }
end function

function playlistItemRef(s as object) as object
    return {
        title: s.title, artist: s.artist, album: s.album, hasAlbum: s.hasAlbum,
        durationMs: s.durationMs, hasDuration: s.durationMs >= 0&,
        libId: s.trackIdStr, hasLibId: s.trackId >= 0
    }
end function

' ------------------------------------------------------------ info rows

sub addYouRow()
    yp = m.yourPlays
    d = m.detail
    g = newDetailRowGroup()
    panel = CreateObject("roSGNode", "Rectangle")
    panel.width = 1428
    panel.height = 236
    panel.color = m.theme.panel_solid
    g.appendChild(panel)
    title = CreateObject("roSGNode", "Label")
    title.translation = [24, 18]
    title.width = 900
    title.height = 30
    title.font = "font:MediumBoldSystemFont"
    title.color = m.theme.text_primary
    title.text = "You & " + d.name
    g.appendChild(title)
    if yp.lastPlayed <> ""
        lp = CreateObject("roSGNode", "Label")
        lp.translation = [24, 52]
        lp.width = 900
        lp.height = 24
        lp.font = "font:SmallSystemFont"
        lp.color = m.theme.text_secondary
        lp.text = "Last played " + left(yp.lastPlayed, 10)
        g.appendChild(lp)
    end if
    stats = [
        { label: "TOTAL PLAYS", value: iplIntStr(yp.playCount) },
        { label: "LAST 30 DAYS", value: iplIntStr(yp.plays30d) }
    ]
    ' the rank tile renders only when a rank is present,
    ' and its "/ N" suffix only when artists_played is
    ' present too (CinemaMusicDetailScreens' rank?.let)
    if yp.rank >= 0
        rankVal = "#" + iplIntStr(yp.rank)
        if yp.artistsPlayed >= 0 then rankVal = rankVal + " / " + iplIntStr(yp.artistsPlayed)
        stats.Push({ label: "YOUR RANK", value: rankVal })
    end if
    for i = 0 to stats.Count() - 1
        x = 24 + i * 240
        cap = CreateObject("roSGNode", "Label")
        cap.translation = [x, 92]
        cap.width = 220
        cap.height = 20
        cap.font = "font:SmallestBoldSystemFont"
        cap.color = m.theme.text_secondary
        cap.text = stats[i].label
        g.appendChild(cap)
        val = CreateObject("roSGNode", "Label")
        val.translation = [x, 114]
        val.width = 220
        val.height = 34
        val.font = "font:LargeBoldSystemFont"
        val.color = m.theme.text_primary
        val.text = stats[i].value
        g.appendChild(val)
    end for
    ' the 12-month bars
    maxPlays = 0
    for each mv in yp.months
        if mv.plays > maxPlays then maxPlays = mv.plays
    end for
    if maxPlays > 0
        bx = 24
        for each mv in yp.months
            frac = mv.plays / maxPlays
            if frac < 0.08 then frac = 0.08
            if frac > 1.0 then frac = 1.0
            barH = int(56 * frac)
            bar = CreateObject("roSGNode", "Rectangle")
            bar.translation = [bx, 216 - barH]
            bar.width = 26
            bar.height = barH
            bar.color = m.theme.accent
            g.appendChild(bar)
            bx = bx + 36
        end for
    end if
    m.rows.Push({
        kind: "info", height: 248, group: g, inner: invalid,
        nodes: [], items: [], focusIdx: 0, top: 0, focusable: false
    })
end sub

sub addAboutReleaseRow()
    d = m.detail
    tiles = []
    if d.label <> "" then tiles.Push({ label: "RECORD LABEL", value: d.label })
    released = d.releaseDate
    if released = "" and d.year > 0 then released = iplIntStr(d.year)
    if released <> "" then tiles.Push({ label: "RELEASED", value: released })
    badge = muAudioBadge(d.tracks)
    if badge <> invalid then tiles.Push({ label: "AUDIO FORMAT", value: badge.text })
    sm = hmJoinParts([d.style, d.mood], " · ")
    if sm <> "" then tiles.Push({ label: "STYLE & MOOD", value: sm })
    if tiles.Count() = 0 then return
    g = newDetailRowGroup()
    panel = CreateObject("roSGNode", "Rectangle")
    panel.width = 1428
    panel.height = 120
    panel.color = m.theme.panel_solid
    g.appendChild(panel)
    title = CreateObject("roSGNode", "Label")
    title.translation = [24, 16]
    title.width = 900
    title.height = 28
    title.font = "font:MediumBoldSystemFont"
    title.color = m.theme.text_primary
    title.text = "About This Release"
    g.appendChild(title)
    x = 24
    for each t in tiles
        cap = CreateObject("roSGNode", "Label")
        cap.translation = [x, 56]
        cap.width = 320
        cap.height = 20
        cap.font = "font:SmallestBoldSystemFont"
        cap.color = m.theme.text_secondary
        cap.text = t.label
        g.appendChild(cap)
        val = CreateObject("roSGNode", "Label")
        val.translation = [x, 78]
        val.width = 320
        val.height = 28
        val.font = "font:MediumSystemFont"
        val.color = m.theme.text_primary
        val.text = t.value
        g.appendChild(val)
        x = x + 340
    end for
    m.rows.Push({
        kind: "info", height: 132, group: g, inner: invalid,
        nodes: [], items: [], focusIdx: 0, top: 0, focusable: false
    })
end sub

sub addAboutArtistRow()
    d = m.detail
    bio = d.aboutBio
    if bio = "" then bio = d.summary
    tags = muAboutTags(d)
    if bio = "" and tags.Count() = 0 and d.label = "" and d.mood = "" then return
    long = len(bio) > 180
    lines = 0
    if bio <> ""
        lines = (len(bio) + 139) \ 140
        if not m.aboutExpanded and lines > 4 then lines = 4
        if m.aboutExpanded and lines > 30 then lines = 30
    end if
    bioH = lines * 26
    h = 52 + bioH + 10
    if long then h = h + 50
    if tags.Count() > 0 then h = h + 34
    g = newDetailRowGroup()
    panel = CreateObject("roSGNode", "Rectangle")
    panel.width = 1428
    panel.height = h
    panel.color = m.theme.panel_solid
    g.appendChild(panel)
    title = CreateObject("roSGNode", "Label")
    title.translation = [24, 16]
    title.width = 900
    title.height = 28
    title.font = "font:MediumBoldSystemFont"
    title.color = m.theme.text_primary
    title.text = "About " + d.name
    g.appendChild(title)
    toggleNode = invalid
    if bio <> ""
        bioLab = CreateObject("roSGNode", "Label")
        bioLab.translation = [24, 52]
        bioLab.width = 1380
        bioLab.height = bioH
        bioLab.font = "font:SmallSystemFont"
        bioLab.color = m.theme.text_soft
        bioLab.wrap = true
        bioLab.text = bio
        g.appendChild(bioLab)
    end if
    if long
        lbl = "Read full biography"
        if m.aboutExpanded then lbl = "Show less"
        toggleNode = buildDetailPill(lbl, false)
        toggleNode.group.translation = [24, 52 + bioH + 6]
        g.appendChild(toggleNode.group)
    end if
    if tags.Count() > 0
        tagTexts = []
        for each t in tags
            tagTexts.Push("#" + t)
        end for
        tagLab = CreateObject("roSGNode", "Label")
        tagLab.translation = [24, h - 36]
        tagLab.width = 1380
        tagLab.height = 26
        tagLab.font = "font:SmallSystemFont"
        tagLab.color = m.theme.accent_light
        tagLab.text = hmJoinParts(tagTexts, "   ")
        g.appendChild(tagLab)
    end if
    m.rows.Push({
        kind: "about", height: h + 12, group: g, inner: invalid,
        nodes: [], items: [{ kind: "aboutToggle" }], focusIdx: 0, top: 0,
        focusable: long, toggleNode: toggleNode
    })
end sub

' ------------------------------------------------------------ rebuild

sub rebuildRows()
    while m.rowsGroup.getChildCount() > 0
        m.rowsGroup.removeChildIndex(0)
    end while
    m.rows = []
    if m.detail = invalid then return
    if m.kind = "artist" then buildArtistRows()
    if m.kind = "album" then buildAlbumRows()
    if m.kind = "playlist" or m.kind = "discover" then buildPlaylistRows()
    y = 6
    for each row in m.rows
        row.top = y
        row.group.translation = [93, y]
        m.rowsGroup.appendChild(row.group)
        y = y + row.height + 12
    end for
    if m.rowIdx >= m.rows.Count() then m.rowIdx = m.rows.Count() - 1
    if m.rowIdx < 0 then m.rowIdx = 0
    if m.rows.Count() > 0 and not m.rows[m.rowIdx].focusable
        for i = 0 to m.rows.Count() - 1
            if m.rows[i].focusable
                m.rowIdx = i
                exit for
            end if
        end for
    end if
    ' the album highlight: open focused on the track
    if m.kind = "album" and m.top.highlightTrackId >= 0 and not (m.highlightApplied = true)
        m.highlightApplied = true
        for i = 0 to m.rows.Count() - 1
            row = m.rows[i]
            if row.kind = "albumtrack" and row.items[0].data.id = m.top.highlightTrackId
                m.rowIdx = i
                m.focusZone = "rows"
                styleActions()
            end if
        end for
    end if
    applyDetailFocus(invalid)
end sub

sub buildArtistRows()
    d = m.detail
    if m.yourPlays <> invalid and m.yourPlays.playCount > 0 then addYouRow()
    if m.topTracks.Count() > 0
        addDetailLabelRow("Popular Tracks", true)
        rank = 0
        for each t in hmTake(m.topTracks, 8)
            rank = rank + 1
            item = { kind: "toptrack", data: t, rank: rank }
            g = newDetailRowGroup()
            node = buildTopTrackRowNode(item)
            g.appendChild(node.group)
            m.rows.Push({
                kind: "track2", height: 84, group: g, inner: invalid,
                nodes: [node], items: [item], focusIdx: 0, top: 0, focusable: true
            })
        end for
    end if
    for each grp in muDiscGroups(d)
        items = []
        for each a in grp.albums
            items.Push({ kind: "album", data: a, title: a.title, subtitle: muDiscSubtitle(a), art: muAlbumCoverUrl(m.baseUrl, a), badge: "", tiles: [] })
        end for
        addDetailRailRow(grp.label + " (" + iplIntStr(grp.albums.Count()) + ")", items, 243)
    end for
    if m.fansAlbums.Count() >= 2
        items = []
        for each a in m.fansAlbums
            ttl = a.artistName
            if ttl = "" then ttl = a.title
            items.Push({ kind: "fansAlbum", data: a, title: ttl, subtitle: a.title, art: muAlbumCoverUrl(m.baseUrl, a), badge: "", tiles: [] })
        end for
        addDetailRailRow("Fans Also Like · In Your Library", items, 243)
    end if
    addAboutArtistRow()
end sub

sub buildAlbumRows()
    d = m.detail
    addDetailLabelRow(muPlural(d.tracks.Count(), "song"), true)
    headers = muDiscHeaders(d.tracks)
    cover = muAlbumCoverUrl(m.baseUrl, d)
    for i = 0 to d.tracks.Count() - 1
        hk = iplIntStr(i)
        if headers.DoesExist(hk) then addDetailLabelRow(headers[hk], false)
        t = d.tracks[i]
        item = { kind: "albumtrack", data: t, position: i + 1 }
        g = newDetailRowGroup()
        node = buildAlbumTrackRowNode(item)
        g.appendChild(node.group)
        m.rows.Push({
            kind: "track2", height: 84, group: g, inner: invalid,
            nodes: [node], items: [item], focusIdx: 0, top: 0, focusable: true
        })
    end for
    addAboutReleaseRow()
    if m.albumMore <> invalid
        if m.albumMore.featuredOn.Count() > 0
            items = []
            for each f in m.albumMore.featuredOn
                items.Push({ kind: "featuredPl", data: f, title: f.name, subtitle: muAlbumMorePlaylistLine(f), art: hmResolveArtwork(m.baseUrl, f.imageUrl), badge: "", tiles: [] })
            end for
            addDetailRailRow("On your playlists", items, 243)
        end if
        if m.albumMore.similarAlbums.Count() > 0
            items = []
            for each s in m.albumMore.similarAlbums
                ttl = s.title
                if ttl = "" then ttl = "Untitled album"
                items.Push({ kind: "albumSim", data: s, title: ttl, subtitle: muSimilarAlbumSubtitle(s), art: muAlbumCoverUrl(m.baseUrl, s), badge: "", tiles: [] })
            end for
            addDetailRailRow("You might also like", items, 243)
        end if
    end if
    if m.moreByArtist.Count() > 0 and d.primaryArtistName <> ""
        items = []
        for each a in m.moreByArtist
            items.Push({ kind: "album", data: a, title: a.title, subtitle: muAlbumRailSubtitle(a), art: muAlbumCoverUrl(m.baseUrl, a), badge: "", tiles: [] })
        end for
        addDetailRailRow("More by " + d.primaryArtistName, items, 243)
    end if
end sub

sub buildPlaylistRows()
    d = m.detail
    cover = ""
    if m.kind = "playlist"
        cover = hmResolveArtwork(m.baseUrl, d.imageUrl)
    else
        cover = m.top.seedArt
    end if
    playables = playlistPlayableItems()
    if d.songs.Count() > 0 and playables.Count() = 0
        note = "None of these songs are in your library yet, so there is nothing to download."
        if m.kind = "discover" then note = "None of these are in your library yet, so there is nothing to download."
        addDetailLabelRow(note, false)
    end if
    for each s in d.songs
        item = { kind: "pltrack", data: s, cover: cover }
        g = newDetailRowGroup()
        node = buildPlaylistTrackRowNode(item)
        g.appendChild(node.group)
        m.rows.Push({
            kind: "track2", height: 84, group: g, inner: invalid,
            nodes: [node], items: [item], focusIdx: 0, top: 0, focusable: true
        })
    end for
end sub

' ------------------------------------------------------------ focus + keys

sub applyDetailFocus(prevRow as dynamic)
    if prevRow <> invalid and rkType(prevRow) = "roAssociativeArray"
        styleDetailRow(prevRow, false)
    end if
    if m.rows.Count() = 0 then return
    if m.rowIdx < 0 then m.rowIdx = 0
    if m.rowIdx >= m.rows.Count() then m.rowIdx = m.rows.Count() - 1
    row = m.rows[m.rowIdx]
    if m.focusZone = "rows" then styleDetailRow(row, true)
    winH = 1080 - m.rowsClip.translation[1]
    top = row.top
    bottom = top + row.height
    if top - m.rowsScrollY < 0
        m.rowsScrollY = top
    else if bottom - m.rowsScrollY > winH
        m.rowsScrollY = bottom - winH
    end if
    if m.rowsScrollY < 0 then m.rowsScrollY = 0
    m.rowsGroup.translation = [0, -m.rowsScrollY]
    if row.inner <> invalid and row.focusIdx < row.nodes.Count()
        node = row.nodes[row.focusIdx]
        x = node.group.translation[0]
        w = node.w
        shift = 0
        if row.inner.translation <> invalid then shift = -row.inner.translation[0]
        if x - shift < 0
            shift = x
        else if x + w - shift > 1428
            shift = x + w - 1428
        end if
        row.inner.translation = [-shift, 44]
    end if
end sub

sub styleDetailRow(row as object, focused as boolean)
    if row.kind = "track2"
        node = row.nodes[0]
        if focused and row.focusIdx = 1
            node.border.visible = false
            if node.heartBorder <> invalid then node.heartBorder.visible = true
            if node.badgeBg <> invalid
                node.badgeBg.color = "0xFFFFFFFF"
                node.badgeLabel.color = m.theme.ink
            end if
            node.bgRect.color = "0x00000000"
        else if focused
            node.border.visible = true
            if node.heartBorder <> invalid then node.heartBorder.visible = false
            if node.badgeBg <> invalid
                node.badgeBg.color = "0x00000057"
                node.badgeLabel.color = "0xFFFFFFFF"
            end if
            node.bgRect.color = m.theme.panel2
        else
            node.border.visible = false
            if node.heartBorder <> invalid then node.heartBorder.visible = false
            if node.badgeBg <> invalid
                node.badgeBg.color = "0x00000057"
                node.badgeLabel.color = "0xFFFFFFFF"
            end if
            node.bgRect.color = "0x00000000"
        end if
        return
    end if
    if row.kind = "about"
        if row.toggleNode <> invalid
            if focused
                row.toggleNode.bg.color = "0xFFFFFFFF"
                row.toggleNode.label.color = m.theme.ink
            else
                row.toggleNode.bg.color = "0x00000057"
                row.toggleNode.label.color = "0xFFFFFFFF"
            end if
        end if
        return
    end if
    for i = 0 to row.nodes.Count() - 1
        node = row.nodes[i]
        on = focused and row.focusIdx = i
        if node.border <> invalid then node.border.visible = on
    end for
end sub

function detailRowStops(row as object) as integer
    if row.kind = "track2" then return row.nodes[0].stops
    return row.items.Count()
end function

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if m.failed
        if m.focusZone = "retry"
            if key = "OK"
                m.failed = false
                m.errorGroup.visible = false
                m.loadingGroup.visible = true
                m.pollCount = 0
                fireApi("detail", "get", "/api/library/v2/albums/" + hmUrlEncode(m.itemId) + "?resolve=1", "")
                return true
            end if
            if key = "left" then return false
            return true
        end if
        return false
    end if
    if not m.loaded then return false
    if m.focusZone = "actions"
        if key = "left"
            if m.actionIdx = 0 then return false
            m.actionIdx = m.actionIdx - 1
            styleActions()
            return true
        end if
        if key = "right"
            if m.actionIdx < m.actions.Count() - 1 then m.actionIdx = m.actionIdx + 1
            styleActions()
            return true
        end if
        if key = "down"
            if m.rows.Count() > 0
                m.focusZone = "rows"
                styleActions()
                applyDetailFocus(invalid)
            end if
            return true
        end if
        if key = "OK"
            onActionOK()
            return true
        end if
        return false
    end if
    ' rows zone
    if m.rows.Count() = 0 then return false
    row = m.rows[m.rowIdx]
    if key = "left"
        if row.focusIdx > 0
            prev = row
            row.focusIdx = row.focusIdx - 1
            applyDetailFocus(prev)
            return true
        end if
        return false
    end if
    if key = "right"
        if row.focusIdx < detailRowStops(row) - 1
            prev = row
            row.focusIdx = row.focusIdx + 1
            applyDetailFocus(prev)
        end if
        return true
    end if
    if key = "up"
        if m.rowIdx > 0
            prev = row
            ni = m.rowIdx - 1
            while ni > 0 and not m.rows[ni].focusable
                ni = ni - 1
            end while
            if m.rows[ni].focusable
                m.rowIdx = ni
                nrow = m.rows[m.rowIdx]
                if nrow.focusIdx > detailRowStops(nrow) - 1 then nrow.focusIdx = detailRowStops(nrow) - 1
                applyDetailFocus(prev)
            end if
            return true
        end if
        m.focusZone = "actions"
        applyDetailFocus(row)
        styleActions()
        return true
    end if
    if key = "down"
        if m.rowIdx < m.rows.Count() - 1
            prev = row
            ni = m.rowIdx + 1
            while ni < m.rows.Count() - 1 and not m.rows[ni].focusable
                ni = ni + 1
            end while
            if m.rows[ni].focusable
                m.rowIdx = ni
                nrow = m.rows[m.rowIdx]
                if nrow.focusIdx > detailRowStops(nrow) - 1 then nrow.focusIdx = detailRowStops(nrow) - 1
                applyDetailFocus(prev)
            end if
        end if
        return true
    end if
    if key = "OK"
        onDetailRowOK(row)
        return true
    end if
    return false
end function

' ------------------------------------------------------------ activation

sub onActionOK()
    if m.actionIdx < 0 or m.actionIdx >= m.actions.Count() then return
    id = m.actions[m.actionIdx].id
    if m.kind = "artist"
        if id = "playtop" then playArtistTop(false)
        if id = "shuffle" then playArtistTop(true)
        if id = "radio" then startRadio()
    else if m.kind = "album"
        if id = "play"
            playPlayables(muPlayableTracks(m.baseUrl, m.detail, muAlbumCoverUrl(m.baseUrl, m.detail)))
        else if id = "shuffle"
            playPlayables(muShuffle(muPlayableTracks(m.baseUrl, m.detail, muAlbumCoverUrl(m.baseUrl, m.detail)), shuffleSeed()))
        else if id = "artist"
            m.top.navigateRequest = { destination: "ArtistDetail", id: iplIntStr(m.detail.primaryArtistId), season: -1, episode: -1, highlightTrackId: -1, channelName: "", seedTitle: m.detail.primaryArtistName, seedArtist: "", seedArt: "" }
        else if id = "getmissing"
            requestAllMissing()
        end if
    else
        ' playlist + discover share their buttons
        playables = []
        cover = ""
        if m.kind = "playlist"
            cover = hmResolveArtwork(m.baseUrl, m.detail.imageUrl)
        else
            cover = m.top.seedArt
        end if
        for each s in playlistPlayableItems()
            playables.Push(muPlaylistItemPlayable(m.baseUrl, s, cover))
        end for
        if id = "play" then playPlayables(playables)
        if id = "shuffle" then playPlayables(muShuffle(playables, shuffleSeed()))
        ' playnext / queue never render (see the hero note)
    end if
end sub

sub playArtistTop(shuffled as boolean)
    d = m.detail
    if m.topTracks.Count() > 0
        playables = []
        for each t in m.topTracks
            playables.Push(muTopTrackPlayable(m.baseUrl, t, d.name, m.heroArt))
        end for
        if shuffled then playables = muShuffle(playables, shuffleSeed())
        playPlayables(playables)
        return
    end if
    ' no top tracks: the first owned release's tracks
    all = []
    for each a in d.albums
        all.Push(a)
    end for
    for each a in d.eps
        all.Push(a)
    end for
    for each a in d.singles
        all.Push(a)
    end for
    for each a in all
        if a.tracksPresent > 0 or a.trackCount > 0
            m.fallbackPending = true
            m.fallbackShuffled = shuffled
            fireApi("fallbackAlbum", "get", "/api/library/v2/albums/" + a.idStr, "")
            return
        end if
    end for
end sub

sub startRadio()
    ' Artist Radio: the top tracks plus the first 3 owned
    ' tracks of each of up to 4 Fans Also Like albums,
    ' de-duplicated by item id, shuffled.
    d = m.detail
    pool = []
    for each t in m.topTracks
        pool.Push(muTopTrackPlayable(m.baseUrl, t, d.name, m.heroArt))
    end for
    queue = []
    for each a in hmTake(m.fansAlbums, 4)
        queue.Push(a.idStr)
    end for
    if queue.Count() = 0
        playPlayables(muShuffle(pool, shuffleSeed()))
        return
    end if
    m.radioCtx = { pool: pool, queue: queue }
    radioNext()
end sub

sub radioNext()
    ctx = m.radioCtx
    if ctx = invalid then return
    if ctx.queue.Count() = 0
        seen = {}
        dedup = []
        for each p in ctx.pool
            if not seen.DoesExist(p.itemId)
                seen[p.itemId] = true
                dedup.Push(p)
            end if
        end for
        m.radioCtx = invalid
        playPlayables(muShuffle(dedup, shuffleSeed()))
        return
    end if
    id = ctx.queue[0]
    rest = []
    for i = 1 to ctx.queue.Count() - 1
        rest.Push(ctx.queue[i])
    end for
    ctx.queue = rest
    m.radioCtx = ctx
    fireApi("radioAlbum", "get", "/api/library/v2/albums/" + id, "")
end sub

sub onRadioAlbumResult(outcome as string, data as dynamic)
    ctx = m.radioCtx
    if ctx = invalid then return
    if outcome = "success" and data <> invalid
        ad = muParseAlbumDetail(data)
        if ad <> invalid
            cover = muAlbumCoverUrl(m.baseUrl, ad)
            taken = 0
            for each t in ad.tracks
                if muTrackIsOwned(t) and taken < 3
                    ctx.pool.Push(muAlbumTrackPlayable(m.baseUrl, t, ad, cover))
                    taken = taken + 1
                end if
            end for
        end if
    end if
    m.radioCtx = ctx
    radioNext()
end sub

sub onDetailRowOK(row as object)
    if row.kind = "about"
        m.aboutExpanded = not m.aboutExpanded
        rebuildRows()
        return
    end if
    if row.kind = "track2"
        item = row.items[0]
        if item.kind = "toptrack"
            t = item.data
            if row.focusIdx = 1
                toggleLikeRef(topTrackRef(t))
                return
            end if
            playables = []
            started = false
            for each t2 in m.topTracks
                if t2.idStr = t.idStr then started = true
                if started then playables.Push(muTopTrackPlayable(m.baseUrl, t2, m.detail.name, m.heroArt))
            end for
            playPlayables(playables)
            return
        end if
        if item.kind = "albumtrack"
            t = item.data
            if row.focusIdx = 1
                if muTrackIsOwned(t)
                    toggleLikeRef(albumTrackRef(t))
                else
                    requestTrackAt(item.position - 1)
                end if
                return
            end if
            if muTrackIsOwned(t)
                playables = muPlayableTracks(m.baseUrl, m.detail, muAlbumCoverUrl(m.baseUrl, m.detail))
                ' start at this track's place in the playable
                ' list
                startAt = 0
                seen = 0
                for each tr in m.detail.tracks
                    if muTrackIsOwned(tr)
                        if tr.idStr = t.idStr then startAt = seen
                        seen = seen + 1
                    end if
                end for
                fromHere = []
                for i = startAt to playables.Count() - 1
                    fromHere.Push(playables[i])
                end for
                playPlayables(fromHere)
            end if
            return
        end if
        if item.kind = "pltrack"
            s = item.data
            if row.focusIdx = 1
                toggleLikeRef(playlistItemRef(s))
                return
            end if
            if s.trackId >= 0
                cover = ""
                if m.kind = "playlist"
                    cover = hmResolveArtwork(m.baseUrl, m.detail.imageUrl)
                else
                    cover = m.top.seedArt
                end if
                playables = []
                started = false
                for each s2 in playlistPlayableItems()
                    if s2.trackIdStr = s.trackIdStr and s2.title = s.title then started = true
                    if started then playables.Push(muPlaylistItemPlayable(m.baseUrl, s2, cover))
                end for
                playPlayables(playables)
            end if
            return
        end if
        return
    end if
    if row.kind = "rail"
        if row.focusIdx < 0 or row.focusIdx >= row.items.Count() then return
        item = row.items[row.focusIdx]
        if item.kind = "album" or item.kind = "albumSim"
            a = item.data
            m.top.navigateRequest = { destination: "AlbumDetail", id: a.idStr, season: -1, episode: -1, highlightTrackId: -1, channelName: "", seedTitle: a.title, seedArtist: a.artistName, seedArt: muAlbumCoverUrl(m.baseUrl, a) }
        else if item.kind = "fansAlbum"
            a = item.data
            if a.artistId >= 0
                m.top.navigateRequest = { destination: "ArtistDetail", id: iplIntStr(a.artistId), season: -1, episode: -1, highlightTrackId: -1, channelName: "", seedTitle: a.artistName, seedArtist: "", seedArt: "" }
            else
                m.top.navigateRequest = { destination: "AlbumDetail", id: a.idStr, season: -1, episode: -1, highlightTrackId: -1, channelName: "", seedTitle: a.title, seedArtist: a.artistName, seedArt: muAlbumCoverUrl(m.baseUrl, a) }
            end if
        else if item.kind = "featuredPl"
            f = item.data
            m.top.navigateRequest = { destination: "PlaylistDetail", id: f.idStr, season: -1, episode: -1, highlightTrackId: -1, channelName: "", seedTitle: f.name, seedArtist: "", seedArt: "" }
        end if
        return
    end if
end sub
