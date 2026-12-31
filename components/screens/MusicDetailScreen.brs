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
' Loading is the seed hero plus one centered spinner
' (Android's LoadingBox idiom); there are no skeleton
' blocks on these pages.
' DIVERGENCE: the discover detail's playables take their
' artwork from the navigation seed's art (the card the
' user clicked); the discover detail envelope carries no
' cover of its own.
' The playlist queue buttons (Play next / Add to queue)
' show while music plays in the small bar (musicPlaying,
' MainScene); the same two are in the menu of every song,
' album, artist and list (MusicSheet).
' DIVERGENCE: no playback coordinator, so a track row's
' "now playing" active state never shows.

sub init()
    m.canvasRect = m.top.findNode("canvasRect")
    m.bgGroup = m.top.findNode("bgGroup")
    m.heroGroup = m.top.findNode("heroGroup")
    m.rowsClip = m.top.findNode("rowsClip")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.loadingGroup = m.top.findNode("loadingGroup")
    m.loadSpinner = m.top.findNode("loadSpinner")
    ' a BusySpinner draws nothing until its poster has an
    ' image (the LibraryScreen idiom)
    if m.loadSpinner <> invalid then m.loadSpinner.poster.uri = "pkg:/images/spinner.png"
    m.errorGroup = m.top.findNode("errorGroup")
    m.retryGroup = m.top.findNode("retryGroup")
    m.clockGroup = m.top.findNode("clockGroup")
    m.theme = thDefaultTheme()
    m.ambient = "0x151326FF"
    m.errorLabel = uiLabel("", 156, 300, 1700, 48, 20, "semibold", "0xFFFFFFFF", "left")
    m.errorGroup.appendChild(m.errorLabel)
    buildClock()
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
    ' an artist's Play waits for the track list of a release nobody has here
    m.fallbackTimer = CreateObject("roSGNode", "Timer")
    m.fallbackTimer.duration = 1
    m.fallbackTimer.repeat = false
    m.fallbackTimer.observeField("fire", "askFallbackAlbum")
    m.top.appendChild(m.fallbackTimer)
    resetDetailState()
    applyTheme()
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
    ' the music detail pages sit on the flat ambient, as
    ' the cinema detail pages do (the documented ambient
    ' divergence in this file's header)
    if m.canvasRect <> invalid then m.canvasRect.color = m.ambient
    if m.detail <> invalid then buildHero()
    if m.rows.Count() > 0 then rebuildRows()
end sub

' The clock pill (the DetailScreen / LibraryScreen idiom):
' full-round, black 36%, a white 12% ring, 13 sp SemiBold.
sub buildClock()
    while m.clockGroup.getChildCount() > 0
        m.clockGroup.removeChildIndex(0)
    end while
    w = uiTextWidth("12:00 AM", 13, "semibold") + 48
    g = uiGroup(1920 - 48 - w, 32)
    g.appendChild(uiRound(0, 0, w, 44, 22, "0x0000005C"))
    g.appendChild(uiRing(0, 0, w, 44, 22, 2, "0xFFFFFF1F"))
    m.clockLabel = uiLabel("", 0, 5, w, 34, 13, "semibold", "0xFFFFFFFF", "center")
    g.appendChild(m.clockLabel)
    m.clockGroup.appendChild(g)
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
    m.copyWords = {}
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
    m.pinTo = false
    m.missingOpen = false
    m.missingAsked = false
    m.fallbackId = ""
    m.fallbackTries = 0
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
    m.baseUrl = vaultPlaceBase(record)
    while right(m.baseUrl, 1) = "/"
        m.baseUrl = left(m.baseUrl, len(m.baseUrl) - 1)
    end while
    ' the rows clip sits under the hero, whose height is
    ' per kind (the built hero refines it in setDetailClip)
    clipY = 408
    if m.kind = "artist" then clipY = 380
    if m.kind = "playlist" then clipY = 348
    if m.kind = "discover" then clipY = 308
    setDetailClip(clipY)
    m.loading = true
    m.loadingGroup.visible = true
    m.rowsClip.visible = false
    m.errorGroup.visible = false
    buildSeedHero()
    if m.kind = "artist"
        fireArtist()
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
    ' an album nobody has opened yet looks its songs up first: longer than
    ' the usual ten seconds when the server is busy
    if tag = "detail" then task.deadlineMs = 30000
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
    m.lastCode = task.httpCode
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
                for each a in muOnlyHere(ad.albums)
                    if a.id <> m.detail.id then mine.Push(a)
                end for
                for each a in muOnlyHere(ad.eps)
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
                ' MusicDetailScreens): the album's songs with
                ' the ARTIST page's name as subtitle (one that
                ' isn't here keeps its own artists, it's
                ' looked for by them) — and the shuffle flag
                ' applies to this list too
                playables = []
                for each e in mzAlbumQueue(m.baseUrl, ad, muAlbumCoverUrl(m.baseUrl, ad), m.missingOpen)
                    if e.item.missing <> true then e.item.subtitle = m.detail.name
                    playables.Push(e.item)
                end for
                m.fallbackTries = m.fallbackTries + 1
                if playables.Count() = 0 and m.missingOpen and ad.tracklistPending and m.fallbackTries < 15
                    m.fallbackTimer.control = "start"
                    return
                end if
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
    if tag = "missingopen"
        m.missingOpen = mzOpen(outcome, m.lastCode)
        ' (an artist's page only needs it for its Play)
        if m.missingOpen and m.detail <> invalid and m.kind <> "artist"
            buildHero()
            rebuildRows()
        end if
        return
    end if
    if tag = "pin"
        ok = (outcome = "success")
        name = ""
        if m.detail <> invalid then name = m.detail.name
        if ok and m.detail <> invalid then m.detail.pinned = m.pinTo
        ensureSheet().callFunc("say", poPinWords(name, m.pinTo, ok))
        if ok then m.top.playlistChanged = true
        return
    end if
    if tag = "copy"
        m.copyWords[vtCopyKey("album", m.itemId, -1)] = vtCopyWord(outcome, data, vaultFriendName())
        buildHero()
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
    if m.kind = "artist" and m.loaded
        onListing(parsed)
        return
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
        if outcome = "unreachable" then m.errorLabel.text = "The server took too long to answer."
        ' under the cover and title drawn from what the last page knew
        m.errorGroup.translation = [0, m.rowsClip.translation[1] - 280]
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
    askMissingOpen()
    if firstLoad and m.kind = "discover" and vaultVisitId() = 0 then ensureSheet().callFunc("askTaste")
    if m.kind = "artist"
        genre = muGenreSeed(m.detail)
        if genre <> ""
            fireApi("fansgenre", "get", "/api/library/v2/albums?page=1&limit=32&sort=added&genre=" + hmUrlEncode(genre), "")
        end if
        if m.detail.listingPending then m.pollTimer.control = "start"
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
    if m.kind = "artist" and m.detail <> invalid and m.detail.listingPending
        m.pollCount = m.pollCount + 1
        fireArtist()
        return
    end if
    if m.kind <> "album" or m.detail = invalid then return
    if not m.detail.tracklistPending then return
    m.pollCount = m.pollCount + 1
    fireApi("detail", "get", "/api/library/v2/albums/" + hmUrlEncode(m.itemId) + "?resolve=1", "")
end sub

' plays songs it doesn't have: not at a friend's, who isn't asked for any
function mayPlayMissing() as boolean
    return m.top.playMissing and vaultVisitId() = 0
end function

' for a profile that plays those, with the releases nobody has here. the
' server looks them up in the background the first time
sub fireArtist()
    path = "/api/library/v2/artists/" + hmUrlEncode(m.itemId)
    if mayPlayMissing() then path = path + "?resolve=1"
    fireApi("detail", "get", path, "")
end sub

' what else they released was asked for again: 90 seconds at most
sub onListing(parsed as dynamic)
    if not m.detail.listingPending then return
    if (parsed = invalid or parsed.listingPending) and m.pollCount < 45
        m.pollTimer.control = "start"
        return
    end if
    if parsed <> invalid then m.detail = parsed
    m.detail.listingPending = false
    askMissingOpen()
    before = rowKeys()
    was = m.rowIdx
    at = 0
    if was < m.rows.Count() then at = m.rows[was].focusIdx
    lead = m.railsAt
    rebuildRows()
    if m.focusZone <> "rows" or m.rows.Count() = 0 then return
    ' the remote stays on the card it was on
    prev = m.rows[m.rowIdx]
    m.rowIdx = muRowAfter(before, was, rowKeys(), lead)
    if m.rowIdx < 0 or m.rowIdx >= m.rows.Count() then m.rowIdx = m.rows.Count() - 1
    row = m.rows[m.rowIdx]
    if at < row.nodes.Count() then row.focusIdx = at
    applyDetailFocus(prev)
end sub

function rowKeys() as object
    out = []
    for each row in m.rows
        if row.key = invalid then out.Push("") else out.Push(row.key)
    end for
    return out
end function

sub buildRetry()
    while m.retryGroup.getChildCount() > 0
        m.retryGroup.removeChildIndex(0)
    end while
    m.retryNode = invalid
    if m.kind <> "album" then return
    ' only the album page offers Retry (CinemaAlbumDetail's
    ' error box); the others show the label alone
    node = buildDetailPill("Retry", false, "")
    m.retryGroup.appendChild(node.group)
    m.retryNode = node
    m.focusZone = "retry"
    styleRetry()
end sub

sub styleRetry()
    if m.retryNode = invalid then return
    styleDetailPillNode(m.retryNode, m.focusZone = "retry")
end sub

sub styleDetailPillNode(node as object, focused as boolean)
    ' CinemaMusicActionPill's focus: white fill, ink
    ' content, the AccentLight ring, scale 1.08.
    if node = invalid then return
    if focused
        uiTint(node.bg, "0xFFFFFFFF")
        if node.ring <> invalid then uiTint(node.ring, m.theme.accent_light)
        if node.icon <> invalid then uiTint(node.icon, m.theme.ink)
        node.label.color = m.theme.ink
        node.group.scale = [1.08, 1.08]
    else if node.primary
        uiTint(node.bg, m.theme.accent)
        if node.ring <> invalid then uiTint(node.ring, thAlpha(m.theme.accent_light, "8C"))
        if node.icon <> invalid then uiTint(node.icon, m.theme.on_accent)
        node.label.color = m.theme.on_accent
        node.group.scale = [1.0, 1.0]
    else
        uiTint(node.bg, "0xFFFFFF1F")
        if node.ring <> invalid then uiTint(node.ring, "0xFFFFFF3D")
        if node.icon <> invalid then uiTint(node.icon, "0xFFFFFFFF")
        node.label.color = "0xFFFFFFFF"
        node.group.scale = [1.0, 1.0]
    end if
end sub

function buildDetailPill(label as string, primary as boolean, iconName as string) as object
    ' CinemaMusicActionPill: 13 dp horizontal / 7 dp
    ' vertical padding, a 15 dp icon, a 12 sp Bold label —
    ' the width comes from the measured label, never a
    ' per-character guess (the cut-off-buttons fix).
    textW = uiTextWidth(label, 12, "bold")
    w = textW + 52
    if iconName <> "" then w = 26 + 30 + 10 + textW + 26
    g = CreateObject("roSGNode", "Group")
    g.scaleRotateCenter = [w / 2, 30]
    bg = uiRound(0, 0, w, 60, 30, "0xFFFFFF1F")
    g.appendChild(bg)
    ring = uiRing(0, 0, w, 60, 30, 2, "0xFFFFFF3D")
    g.appendChild(ring)
    icon = invalid
    labelX = 26
    if iconName <> ""
        icon = uiIcon(iconName, 26, 15, 30, "0xFFFFFFFF")
        g.appendChild(icon)
        labelX = 66
    end if
    lab = uiLabel(label, labelX, 15, textW + 4, 30, 12, "bold", "0xFFFFFFFF", "left")
    g.appendChild(lab)
    node = { group: g, bg: bg, ring: ring, icon: icon, label: lab, w: w, h: 60, primary: primary }
    styleDetailPillNode(node, false)
    return node
end function

function buildActionPill(act as object) as object
    iconName = ""
    if act.id = "play" or act.id = "playtop" then iconName = "play_arrow"
    if act.id = "shuffle" then iconName = "shuffle"
    if act.id = "radio" then iconName = "radio"
    if act.id = "artist" then iconName = "person"
    if act.id = "getmissing" then iconName = "download"
    if act.id = "playnext" then iconName = "playlist_play"
    if act.id = "queue" then iconName = "queue_music"
    if act.id = "more" then iconName = "more_horiz"
    if act.id = "copy" then iconName = act.icon
    return buildDetailPill(act.label, act.primary, iconName)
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
    if m.sheet <> invalid then m.sheet.callFunc("dropRadio")
    m.top.playRequest = muPlayRequest(first, rest, "AUTO")
end sub

sub playPlayables(playables as object)
    if playables.Count() = 0 then return
    ownSongs(playables)
    rest = []
    for i = 1 to playables.Count() - 1
        rest.Push(playables[i])
    end for
    emitPlay(playables[0], rest)
end sub

' a playlist set to "don't count plays" is known by its number
sub ownSongs(playables as object)
    if m.kind = "playlist"
        for each p in playables
            p.playlistId = m.itemId
        end for
    else if m.kind = "discover"
        for each p in playables
            p.mixKey = m.itemId
        end for
    end if
end sub

function shuffleSeed() as longinteger
    dt = CreateObject("roDateTime")
    return dt.AsSeconds() * 1000& + dt.GetMilliseconds()
end function

' ------------------------------------------------------------ hero

sub setDetailClip(y as integer)
    if y < 200 then y = 200
    if y > 800 then y = 800
    m.rowsClip.translation = [0, y]
    m.rowsClip.clippingRect = [0, 0, 1920, 1080 - y]
end sub

sub clearHero()
    while m.heroGroup.getChildCount() > 0
        m.heroGroup.removeChildIndex(0)
    end while
    m.actions = []
    m.actionNodes = []
    m.actionPos = []
end sub

sub buildBackdrop(uri as string, alpha as float)
    ' The cinema backdrop stack: the art anchored top-right
    ' (0.72 x 0.68 of the frame) at Android's alpha, washed
    ' into the flat ambient by grad_spot_h + grad_spot_v_black
    ' + grad_spot_v_amb over the full frame.
    while m.bgGroup.getChildCount() > 0
        m.bgGroup.removeChildIndex(0)
    end while
    if uri = "" then return
    g = uiGroup(0, 0)
    bd = CreateObject("roSGNode", "Poster")
    bd.translation = [538, 0]
    bd.width = 1382
    bd.height = 734
    ' cropped, never stretched: this may be a poster or a cover
    bd.loadDisplayMode = "scaleToZoom"
    bd.opacity = alpha
    rkArt(bd, uri)
    g.appendChild(bd)
    g.appendChild(uiGradient("grad_spot_h", 0, 0, 1920, 1080, m.ambient))
    g.appendChild(uiGradient("grad_spot_v_black", 0, 0, 1920, 1080, "0x000000FF"))
    g.appendChild(uiGradient("grad_spot_v_amb", 0, 0, 1920, 1080, m.ambient))
    m.bgGroup.appendChild(g)
end sub

function mdLabel(x as integer, y as integer, w as integer, h as integer, sp as float, weight as string, color as string, text as string) as object
    lab = uiLabel(text, x, y, w, h, sp, weight, color, "left")
    m.heroGroup.appendChild(lab)
    return lab
end function

function mdPara(x as integer, y as integer, w as integer, sp as float, lineHeightSp as float, maxLines as integer, weight as string, color as string, text as string) as object
    lab = uiParagraph(text, x, y, w, sp, lineHeightSp, maxLines, weight, color)
    m.heroGroup.appendChild(lab)
    return lab
end function

function mdWrapCount(text as string, sp as float, weight as string, w as integer) as integer
    ' Greedy word-wrap line count at a uiTextWidth measure —
    ' the layout heights the hero reserves before it draws.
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

sub mdArt(x as integer, y as integer, w as integer, h as integer, radius as integer, uri as string, ringColor as string, ringT as integer)
    art = uiArt(uri, x, y, w, h, radius, m.theme.panel_solid)
    m.heroGroup.appendChild(art.group)
    if ringColor <> "" then m.heroGroup.appendChild(uiRing(x, y, w, h, radius, ringT, ringColor))
end sub

function mdChip(x as integer, y as integer, text as string, accentVariant as boolean) as integer
    ' CinemaMusicTagChip: 11 dp / 5 dp padding, 11.5 sp
    ' SemiBold; the accent variant is Android's emerald tint.
    w = uiTextWidth(text, 11.5, "semibold") + 44
    bgColor = "0xFFFFFF1A"
    ringColor = "0xFFFFFF2E"
    fgColor = "0xFFFFFFFF"
    if accentVariant
        bgColor = "0x34D3992E"
        ringColor = "0x34D39966"
        fgColor = "0x6EE7B7FF"
    end if
    m.heroGroup.appendChild(uiRound(x, y, w, 52, 26, bgColor))
    m.heroGroup.appendChild(uiRing(x, y, w, 52, 26, 2, ringColor))
    m.heroGroup.appendChild(uiLabel(text, x, 11 + y, w, 30, 11.5, "semibold", fgColor, "center"))
    return w
end function

function mdChipsRow(x as integer, y as integer, chips as object) as integer
    ' Draws {text, accent} chips left to right at a 16 px
    ' gap (Android's FlowRow spacedBy 8 dp), WRAPPING to a
    ' new line at the hero column's right edge (both heroes'
    ' text columns end at x = 1856) instead of running off
    ' the frame; returns the y under the last line (y itself
    ' when there are no chips).
    if chips.Count() = 0 then return y
    cx = x
    cy = y
    for each chip in chips
        w = uiTextWidth(chip.text, 11.5, "semibold") + 44
        if cx > x and cx + w > 1856
            cx = x
            cy = cy + 64
        end if
        mdChip(cx, cy, chip.text, chip.accent)
        cx = cx + w + 16
    end for
    return cy + 52
end function

sub buildSeedHero()
    ' The seed paints while the detail loads: title (and
    ' artist / art) in the hero's places, over the seed
    ' art's backdrop.
    clearHero()
    if m.kind = "artist"
        buildBackdrop(m.top.seedArt, 0.45)
        mdArt(156, 44, 288, 288, 144, m.top.seedArt, "0xFFFFFF47", 4)
        mdLabel(492, 58, 500, 26, 11, "extrabold", "0xFFFFFF9E", "ARTIST")
        mdPara(492, 88, 1364, 30, 34, 2, "extrabold", m.theme.text_primary, m.top.seedTitle)
    else if m.kind = "album"
        buildBackdrop(m.top.seedArt, 0.36)
        mdArt(156, 44, 336, 336, 28, m.top.seedArt, "0xFFFFFF3D", 2)
        mdPara(544, 52, 1312, 28, 32, 2, "extrabold", m.theme.text_primary, m.top.seedTitle)
        if m.top.seedArtist <> ""
            mdLabel(544, 196, 1312, 44, 18, "bold", "0xFFFFFFE0", m.top.seedArtist)
        end if
    else
        buildBackdrop("", 0)
        mdPara(156, 44, 1700, 24, 28, 2, "extrabold", m.theme.text_primary, m.top.seedTitle)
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

sub layoutActions(x as integer, y as integer)
    ' The actions FlowRow: CinemaMusicActionPills at 12 dp
    ' gaps, WRAPPING to a second line past the right edge
    ' instead of running off the frame.
    cx = x
    cy = y
    m.actionsBottom = y
    for i = 0 to m.actions.Count() - 1
        node = buildActionPill(m.actions[i])
        if cx > x and cx + node.w > 1856
            cx = x
            cy = cy + 76
        end if
        node.group.translation = [cx, cy]
        m.heroGroup.appendChild(node.group)
        m.actionNodes.Push(node)
        m.actionPos.Push({ x: cx, y: cy, w: node.w, h: node.h })
        cx = cx + node.w + 24
    end for
    m.actionsBottom = cy + 60
end sub

sub buildArtistHero()
    d = m.detail
    heroArt = muArtistHeroUrl(m.baseUrl, d)
    m.heroArt = heroArt
    buildBackdrop(heroArt, 0.45)
    mdArt(156, 44, 288, 288, 144, heroArt, "0xFFFFFF47", 4)
    mdLabel(492, 58, 500, 26, 11, "extrabold", "0xFFFFFF9E", "ARTIST")
    nameLines = mdWrapCount(d.name, 30, "extrabold", 1364)
    if nameLines > 2 then nameLines = 2
    if nameLines < 1 then nameLines = 1
    mdPara(492, 88, 1364, 30, 34, 2, "extrabold", m.theme.text_primary, d.name)
    y = 88 + nameLines * 68 + 10
    summary = muReleaseSummary(d)
    if summary <> ""
        mdLabel(492, y, 1364, 34, 14, "medium", "0xFFFFFFC7", summary)
        y = y + 48
    end if
    chips = []
    for each gname in d.genres
        chips.Push({ text: gname, accent: false })
        if chips.Count() >= 4 then exit for
    end for
    if d.style <> "" then chips.Push({ text: d.style, accent: false })
    y = mdChipsRow(492, y, chips)
    if chips.Count() > 0 then y = y + 22
    m.actions = [
        { id: "playtop", label: "Play Top", primary: true },
        { id: "shuffle", label: "Shuffle", primary: false },
        { id: "radio", label: "Artist Radio", primary: false }
    ]
    addMoreAction()
    layoutActions(492, y)
    ' an artist without genres has few lines: the round picture is the taller one then
    clipY = m.actionsBottom + 28
    if clipY < 364 then clipY = 364
    setDetailClip(clipY)
end sub

sub buildAlbumHero()
    d = m.detail
    cover = muAlbumCoverUrl(m.baseUrl, d)
    m.coverUrl = cover
    buildBackdrop(cover, 0.36)
    mdArt(156, 44, 336, 336, 28, cover, "0xFFFFFF3D", 2)
    titleLines = mdWrapCount(d.title, 28, "extrabold", 1312)
    if titleLines > 2 then titleLines = 2
    if titleLines < 1 then titleLines = 1
    mdPara(544, 48, 1312, 28, 32, 2, "extrabold", m.theme.text_primary, d.title)
    y = 48 + titleLines * 64
    if d.primaryArtistName <> ""
        y = y + 12
        mdLabel(544, y, 1312, 44, 18, "bold", "0xFFFFFFE0", d.primaryArtistName)
        y = y + 54
    end if
    owned = muPlayableTracks(m.baseUrl, d, cover).Count()
    meta = muAlbumMetaLine(d, owned)
    if meta <> ""
        y = y + 10
        mdLabel(544, y, 1312, 34, 13.5, "medium", "0xFFFFFFB8", meta)
        y = y + 48
    end if
    chips = []
    badge = muAudioBadge(d.tracks)
    if badge <> invalid then chips.Push({ text: badge.text, accent: badge.lossless })
    if d.label <> "" then chips.Push({ text: d.label, accent: false })
    ' Android's album chip row is badge + label +
    ' genres.take(3) — at most five chips before the wrap
    genreCount = 0
    for each gname in d.genres
        if genreCount >= 3 then exit for
        chips.Push({ text: gname, accent: false })
        genreCount = genreCount + 1
    end for
    y = mdChipsRow(544, y, chips)
    if chips.Count() > 0 then y = y + 24
    m.actions = []
    if albumSongs().Count() > 0
        m.actions.Push({ id: "play", label: "Play Album", primary: true })
        m.actions.Push({ id: "shuffle", label: "Shuffle", primary: false })
        if owned > 0 and vaultVisitId() = 0 then m.actions.Push({ id: "radio", label: "Radio", primary: false })
    end if
    if d.primaryArtistId >= 0
        m.actions.Push({ id: "artist", label: "Artist", primary: false })
    end if
    if owned > 0 and vaultCanCopy("album")
        c = vtCopyDef(m.copyWords, "album", m.itemId, -1, "Copy to our server")
        m.actions.Push({ id: "copy", label: c.label, icon: c.icon, primary: false })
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
    addMoreAction()
    layoutActions(544, y)
    clipY = m.actionsBottom + 28
    if clipY < 408 then clipY = 408
    setDetailClip(clipY)
end sub

function playlistPlayableItems() as object
    out = []
    if m.detail = invalid then return out
    for each s in m.detail.songs
        if canPlaySong(s) then out.Push(s)
    end for
    return out
end function

' in the library, or one that can be looked for
function canPlaySong(s as object) as boolean
    if s.trackId >= 0 then return true
    return m.missingOpen and mzCanFind(s)
end function

function playlistPlayable(s as object, listCover as string) as object
    cover = muSongCover(m.baseUrl, s, listCover)
    if s.trackId < 0 then return mzItem(s, cover)
    return muPlaylistItemPlayable(m.baseUrl, s, cover)
end function

' an album's songs that play, from its place there on
function albumSongs(fromAt = 0 as integer) as object
    out = []
    if m.detail = invalid then return out
    for each e in mzAlbumQueue(m.baseUrl, m.detail, muAlbumCoverUrl(m.baseUrl, m.detail), m.missingOpen)
        if e.at >= fromAt then out.Push(e.item)
    end for
    return out
end function

' a song of the album that isn't here and plays anyway
function canFindTrack(t as object) as boolean
    return m.missingOpen and mzAlbumSong(t, m.detail) <> invalid
end function

' songs that aren't here play too, when the profile wants that and the
' server lets this device ask for them. asked once a page, and only when it
' has such a song (an album's may get their names later)
sub askMissingOpen()
    if m.missingAsked or not mayPlayMissing() then return
    has = false
    if m.kind = "album"
        for each t in m.detail.tracks
            if mzAlbumSong(t, m.detail) <> invalid then has = true
        end for
    else if m.kind = "artist"
        has = muFirstToPlay(m.detail, true) <> invalid and muFirstToPlay(m.detail, false) = invalid
    else
        for each s in m.detail.songs
            if mzCanFind(s) then has = true
        end for
    end if
    if not has then return
    m.missingAsked = true
    fireApi("missingopen", "get", mzOpenPath(), "")
end sub

function buildSplitPill(act as object, x as integer, y as integer, w as integer) as object
    ' The playlist pages' wide split button: 44 dp tall
    ' in dp terms (88 px), the icon + label centred as one
    ' group.
    g = CreateObject("roSGNode", "Group")
    g.translation = [x, y]
    g.scaleRotateCenter = [w / 2, 44]
    bg = uiRound(0, 0, w, 88, 44, "0xFFFFFF1F")
    g.appendChild(bg)
    ring = uiRing(0, 0, w, 88, 44, 2, "0xFFFFFF3D")
    g.appendChild(ring)
    iconName = "play_arrow"
    if act.id = "shuffle" then iconName = "shuffle"
    if act.id = "radio" then iconName = "radio"
    if act.id = "playnext" then iconName = "playlist_play"
    if act.id = "queue" then iconName = "queue_music"
    if act.id = "more" then iconName = "more_horiz"
    textW = uiTextWidth(act.label, 12, "bold")
    contentW = 30 + 10 + textW
    icon = uiIcon(iconName, (w - contentW) / 2, 29, 30, "0xFFFFFFFF")
    g.appendChild(icon)
    lab = uiLabel(act.label, (w - contentW) / 2 + 40, 29, textW + 4, 30, 12, "bold", "0xFFFFFFFF", "left")
    g.appendChild(lab)
    node = { group: g, bg: bg, ring: ring, icon: icon, label: lab, w: w, h: 88, primary: act.primary }
    styleDetailPillNode(node, false)
    return node
end function

sub layoutSplitActions(y as integer)
    ' Play + Shuffle split the content width (weight 1f
    ' each, 10 dp apart), as PlaylistDetailScreen draws them.
    if m.actions.Count() = 0
        m.actionsBottom = y
        return
    end if
    ' anything after them is as wide as its words
    widths = []
    room = 1700 - 20 * (m.actions.Count() - 1)
    wide = 0
    for each act in m.actions
        w = 0
        if act.id <> "play" and act.id <> "shuffle" then w = uiTextWidth(act.label, 12, "bold") + 112
        if w = 0 then wide = wide + 1
        room = room - w
        widths.Push(w)
    end for
    x = 156
    for i = 0 to m.actions.Count() - 1
        w = widths[i]
        if w = 0 then w = room \ wide
        node = buildSplitPill(m.actions[i], x, y, w)
        m.heroGroup.appendChild(node.group)
        m.actionNodes.Push(node)
        m.actionPos.Push({ x: x, y: y, w: w, h: 88 })
        x = x + w + 20
    end for
    m.actionsBottom = y + 88
end sub

sub buildPlaylistHero()
    d = m.detail
    buildBackdrop("", 0)
    titleLines = mdWrapCount(d.name, 24, "extrabold", 1700)
    if titleLines > 2 then titleLines = 2
    if titleLines < 1 then titleLines = 1
    mdPara(156, 44, 1700, 24, 28, 2, "extrabold", m.theme.text_primary, d.name)
    y = 44 + titleLines * 56
    if d.description <> ""
        y = y + 12
        descLines = mdWrapCount(d.description, 13.5, "regular", 1700)
        if descLines > 2 then descLines = 2
        mdPara(156, y, 1700, 13.5, 18, 2, "regular", "0xFFFFFFB8", d.description)
        y = y + descLines * 36
    end if
    y = y + 10
    meta = muPlural(d.songs.Count(), "track")
    if d.smart then meta = "Smart playlist · " + meta
    mdLabel(156, y, 1700, 30, 12, "regular", m.theme.text_secondary, meta)
    y = y + 52
    if d.problem <> invalid
        ' why its service won't hand it over any more
        mdLabel(156, y - 8, 1700, 30, 13, "semibold", m.theme.warning, d.problem.text)
        y = y + 28
        if d.problem.detail <> ""
            mdPara(156, y, 1700, 12, 16, 2, "regular", m.theme.text_secondary, d.problem.detail)
            y = y + mdWrapCount(d.problem.detail, 12, "regular", 1700) * 32
        end if
        y = y + 16
    end if
    m.actions = []
    if playlistPlayableItems().Count() > 0
        m.actions.Push({ id: "play", label: "Play", primary: true })
        m.actions.Push({ id: "shuffle", label: "Shuffle", primary: false })
        if muShowsQueueActions(playlistPlayableItems().Count(), m.top.musicPlaying, false)
            m.actions.Push({ id: "playnext", label: "Play next", primary: false })
            m.actions.Push({ id: "queue", label: "Add to queue", primary: false })
        end if
        m.actions.Push({ id: "radio", label: "Radio", primary: false })
    end if
    addMoreAction()
    layoutSplitActions(y)
    setDetailClip(m.actionsBottom + 24)
end sub

sub buildDiscoverHero()
    d = m.detail
    buildBackdrop("", 0)
    name = d.name
    if name = "" then name = m.top.seedTitle
    titleLines = mdWrapCount(name, 24, "extrabold", 1700)
    if titleLines > 2 then titleLines = 2
    if titleLines < 1 then titleLines = 1
    mdPara(156, 44, 1700, 24, 28, 2, "extrabold", m.theme.text_primary, name)
    y = 44 + titleLines * 56 + 12
    meta = muPlural(d.songs.Count(), "song")
    unplayable = 0
    for each s in d.songs
        if s.trackId < 0 then unplayable = unplayable + 1
    end for
    if unplayable > 0 then meta = meta + " · " + iplIntStr(unplayable) + " not in your library"
    mdLabel(156, y, 1700, 34, 13.5, "medium", "0xFFFFFFB8", meta)
    y = y + 52
    m.actions = []
    if playlistPlayableItems().Count() > 0
        m.actions.Push({ id: "play", label: "Play", primary: true })
        m.actions.Push({ id: "shuffle", label: "Shuffle", primary: false })
        if muShowsQueueActions(playlistPlayableItems().Count(), m.top.musicPlaying, false)
            m.actions.Push({ id: "playnext", label: "Play next", primary: false })
            m.actions.Push({ id: "queue", label: "Add to queue", primary: false })
        end if
    end if
    addMoreAction()
    layoutSplitActions(y)
    setDetailClip(m.actionsBottom + 24)
end sub

sub styleActions()
    for i = 0 to m.actionNodes.Count() - 1
        styleDetailPillNode(m.actionNodes[i], m.focusZone = "actions" and m.actionIdx = i)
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
    ' Kept for compatibility with the row builders: a plain
    ' rectangular outline node with a visible flag.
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
    ' AlbumGridTile at the detail rails' size: masked art,
    ' the resting ring, the white focus ring + scale, and
    ' the 14 sp / 12 sp title stack.
    g = CreateObject("roSGNode", "Group")
    g.scaleRotateCenter = [w / 2, w / 2]
    g.opacity = 0.99
    art = uiArt(item.art, 0, 0, w, w, 24, m.theme.panel_solid)
    g.appendChild(art.group)
    g.appendChild(uiRing(0, 0, w, w, 24, 2, "0xFFFFFF17"))
    border = uiRing(0, 0, w, w, 24, 5, "0xFFFFFFFF")
    border.visible = false
    g.appendChild(border)
    title = uiLabel(item.title, 0, w + 16, w, 34, 14, "semibold", m.theme.text_primary, "left")
    g.appendChild(title)
    subLab = uiLabel(item.subtitle, 0, w + 52, w, 30, 12, "regular", m.theme.text_secondary, "left")
    g.appendChild(subLab)
    return { group: g, border: border, title: title, sub: subLab, w: w, h: w + 86 }
end function

function newDetailRowGroup() as object
    g = CreateObject("roSGNode", "Group")
    g.translation = [0, 0]
    return g
end function

sub addDetailRailRow(title as string, items as object, cardW as integer)
    ' CinemaDiscographyRail's shape: the 19 sp ExtraBold
    ' header (its count rides in the title text), then the
    ' 162 dp cards at 14 dp gaps.
    if items.Count() = 0 then return
    g = newDetailRowGroup()
    inner = CreateObject("roSGNode", "Group")
    inner.translation = [156, 84]
    g.appendChild(inner)
    titleLab = uiLabel(title, 156, 16, 1500, 48, 19, "extrabold", m.theme.text_primary, "left")
    g.appendChild(titleLab)
    nodes = []
    x = 0
    cardH = 0
    for each item in items
        node = buildDetailSquareCard(item, cardW)
        node.group.translation = [x, 0]
        inner.appendChild(node.group)
        nodes.Push(node)
        x = x + node.w + 28
        cardH = node.h
    end for
    m.rows.Push({
        kind: "rail", height: 84 + cardH + 24, group: g, inner: inner,
        nodes: nodes, items: items, focusIdx: 0, top: 0, focusable: true
    })
end sub

sub addDetailLabelRow(text as string, big as boolean)
    g = newDetailRowGroup()
    if big
        lab = uiLabel(text, 156, 4, 1700, 44, 17, "extrabold", m.theme.text_primary, "left")
        g.appendChild(lab)
        m.rows.Push({
            kind: "label", height: 52, group: g, inner: invalid,
            nodes: [], items: [], focusIdx: 0, top: 0, focusable: false
        })
    else
        lab = uiLabel(text, 156, 4, 1700, 32, 13, "semibold", m.theme.text_secondary, "left")
        g.appendChild(lab)
        m.rows.Push({
            kind: "label", height: 44, group: g, inner: invalid,
            nodes: [], items: [], focusIdx: 0, top: 0, focusable: false
        })
    end if
end sub

sub addAlbumHeaderRow(text as string)
    ' The album tracklist header: "N songs" at 12.5 sp
    ' SemiBold, white 60%, over a white 12% divider.
    g = newDetailRowGroup()
    lab = uiLabel(text, 156, 4, 1700, 32, 12.5, "semibold", "0xFFFFFF99", "left")
    g.appendChild(lab)
    g.appendChild(uiRect(156, 48, 1700, 2, "0xFFFFFF1F"))
    m.rows.Push({
        kind: "label", height: 58, group: g, inner: invalid,
        nodes: [], items: [], focusIdx: 0, top: 0, focusable: false
    })
end sub

function buildHeartNodes(g as object, liked as boolean, hx as integer, hy as integer) as object
    ' The like heart as its own focus stop: a disc that
    ' fills white on its own focus, with the material
    ' favorite / favorite_border icon (red when liked).
    heartBg = uiRound(hx, hy, 48, 48, 24, "0x00000000")
    g.appendChild(heartBg)
    heartName = "favorite_border"
    heartColor = m.theme.text_secondary
    if liked
        heartName = "favorite"
        heartColor = "0xF43F5EFF"
    end if
    heart = uiIcon(heartName, hx + 8, hy + 8, 32, heartColor)
    g.appendChild(heart)
    return { heart: heart, heartIcon: heart, heartBg: heartBg, heartBorder: invalid, liked: liked }
end function

sub mdStyleHeart(node as object, mode as integer)
    ' mode 0 rest, 1 the row itself is lit, 2 the heart
    ' stop is focused (the row tints, the heart goes white)
    if node.heartBg <> invalid
        if mode = 2
            uiTint(node.heartBg, "0xFFFFFFFF")
        else
            uiTint(node.heartBg, "0x00000000")
        end if
    end if
    if node.heartIcon <> invalid
        if node.liked
            node.heartIcon.uri = "pkg:/images/icons/favorite.png"
        else
            node.heartIcon.uri = "pkg:/images/icons/favorite_border.png"
        end if
        if mode = 0
            if node.liked
                uiTint(node.heartIcon, "0xF43F5EFF")
            else
                uiTint(node.heartIcon, m.theme.text_secondary)
            end if
        else
            uiTint(node.heartIcon, m.theme.ink)
        end if
    end if
end sub

function mdMiniPill(g as object, x as integer, y as integer, text as string, bgColor as string, fgColor as string) as object
    ' A small drawn pill riding after a measured title (the
    ' E / MISSING / format chips): 9-9.5 sp Bold words.
    w = uiTextWidth(text, 9.5, "bold") + 18
    bg = uiRound(x, y, w, 24, 8, bgColor)
    g.appendChild(bg)
    lab = uiLabel(text, x, y + 2, w, 22, 9.5, "bold", fgColor, "center")
    g.appendChild(lab)
    return { bg: bg, label: lab, w: w, restBg: bgColor, restLabel: fgColor }
end function

function buildTopTrackRowNode(item as object) as object
    ' A Popular Tracks row (MusicTrackRow with a rank):
    ' rank, 48 dp art, title + album/plays, duration, heart.
    t = item.data
    w = 1700
    h = 132
    g = CreateObject("roSGNode", "Group")
    bgRect = uiRect(0, 0, w, h, "0x00000000")
    g.appendChild(bgRect)
    rank = uiLabel(iplIntStr(item.rank), 36, 50, 48, 32, 13, "semibold", m.theme.text_secondary, "center")
    g.appendChild(rank)
    art = hmResolveArtwork(m.baseUrl, t.imageUrl)
    if art = "" and t.albumId >= 0 then art = hmAlbumArtwork(m.baseUrl, t.albumId)
    artNode = uiArt(art, 96, 18, 96, 96, 16, m.theme.panel_solid)
    g.appendChild(artNode.group)
    title = uiLabel(t.title, 216, 30, 1000, 36, 15, "medium", m.theme.text_primary, "left")
    g.appendChild(title)
    parts = []
    if t.album <> "" then parts.Push(t.album)
    if t.playCount > 0 then parts.Push(iplIntStr(t.playCount) + " plays")
    subLab = uiLabel(hmJoinParts(parts, " · "), 216, 72, 1000, 30, 12.5, "regular", m.theme.text_secondary, "left")
    g.appendChild(subLab)
    durLab = uiLabel(muFormatDuration(t.durationMs), 1330, 51, 180, 30, 12, "regular", m.theme.text_secondary, "right")
    g.appendChild(durLab)
    ref = topTrackRef(t)
    if vaultVisitId() > 0 then return { group: g, border: invalid, title: title, sub: subLab, dur: durLab, rank: rank, heart: invalid, heartIcon: invalid, heartBg: invalid, heartBorder: invalid, liked: false, bgRect: bgRect, w: w, h: h, stops: 1 }
    hn = buildHeartNodes(g, refLiked(ref), 1556, 42)
    dots = uiDots(g, 1616, 42, m.theme.text_secondary)
    return { group: g, border: invalid, title: title, sub: subLab, dur: durLab, rank: rank, heart: hn.heart, heartIcon: hn.heartIcon, heartBg: hn.heartBg, heartBorder: invalid, liked: hn.liked, dots: dots, bgRect: bgRect, w: w, h: h, stops: 3 }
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
    ' AlbumTrackRow: the number box, the MEASURED title
    ' with the E / MISSING pills riding after the real
    ' text (Android's weight(1f, fill=false) slot — the
    ' overlap fix: no per-character width guesses), the
    ' request status line under unowned titles, and the
    ' right cluster (format pill, duration, heart or the
    ' request pill).
    t = item.data
    posn = item.position
    owned = muTrackIsOwned(t)
    findable = not owned and canFindTrack(t)
    w = 1700
    h = 84
    if not owned then h = 116
    g = CreateObject("roSGNode", "Group")
    bgRect = uiRect(0, 0, w, h, "0x00000000")
    g.appendChild(bgRect)
    num = posn
    if t.trackNumber >= 0 then num = t.trackNumber
    numLab = uiLabel(iplIntStr(num), 36, (h - 32) / 2, 60, 32, 13, "medium", m.theme.text_secondary, "left")
    g.appendChild(numLab)
    titleTxt = muTrackDisplayTitle(t, posn)
    titleW = uiTextWidth(titleTxt, 15, "medium")
    if titleW > 850 then titleW = 850
    titleY = 24
    if not owned then titleY = 18
    title = uiLabel(titleTxt, 96, titleY, titleW, 36, 15, "medium", m.theme.text_primary, "left")
    g.appendChild(title)
    pillX = 96 + titleW + 12
    ePill = invalid
    if t.explicit
        ePill = mdMiniPill(g, pillX, titleY + 6, "E", "0xFFFFFF38", m.theme.text_secondary)
        pillX = pillX + ePill.w + 12
    end if
    missingPill = invalid
    if not owned and not findable
        missingPill = mdMiniPill(g, pillX, titleY + 6, "MISSING", "0xFFFFFF38", m.theme.text_secondary)
    end if
    statusLab = invalid
    key = muTrackKey(t, posn)
    st = ""
    if m.reqStates.DoesExist(key) then st = m.reqStates[key]
    if not owned
        statusTxt = "Not in library · Tap to request"
        if findable then statusTxt = "Not in your library"
        if st = "sending" then statusTxt = "Requesting…"
        if st = "wishlist" then statusTxt = "Added to wishlist"
        if st = "requested" then statusTxt = "Requested"
        if st = "owned" then statusTxt = "In your library"
        if st = "error" then statusTxt = "Request failed · Tap to try again"
        statusLab = uiLabel(statusTxt, 96, titleY + 44, 900, 28, 11.5, "regular", m.theme.text_secondary, "left")
        g.appendChild(statusLab)
    end if
    durLab = uiLabel(muFormatDuration(t.duration), 1390, (h - 30) / 2, 150, 30, 12, "medium", m.theme.text_secondary, "right")
    g.appendChild(durLab)
    dots = invalid
    heart = invalid
    heartIcon = invalid
    heartBg = invalid
    liked = false
    badgeBg = invalid
    badgeLabel = invalid
    badgeRestBg = ""
    badgeRestLabel = ""
    formatPill = invalid
    stops = 1
    if owned
        if t.file <> invalid and t.file.format <> ""
            fmtTxt = ucase(t.file.format)
            fw = uiTextWidth(fmtTxt, 9.5, "bold") + 20
            fx = 1390 - 12 - fw
            fBgColor = m.theme.card_raised
            fFgColor = m.theme.text_primary
            badgeInfo = muAudioBadge([t])
            if badgeInfo <> invalid and badgeInfo.lossless
                fBgColor = "0xD9F99D24"
                fFgColor = m.theme.hi_res
            end if
            formatPill = mdMiniPill(g, fx, (h - 24) / 2, fmtTxt, fBgColor, fFgColor)
        end if
        ' (likes are kept by song number: none for a friend's)
        if vaultVisitId() = 0
            ref = albumTrackRef(t)
            hn = buildHeartNodes(g, refLiked(ref), 1556, (h - 48) / 2)
            heart = hn.heart
            heartIcon = hn.heartIcon
            heartBg = hn.heartBg
            liked = hn.liked
            dots = uiDots(g, 1616, (h - 48) / 2, m.theme.text_secondary)
            stops = 3
        end if
    else if vaultVisitId() = 0 and muTrackIsRequestable(t)
        lbl = reqBadgeLabel(st)
        bw = uiTextWidth(lbl, 11, "semibold") + 40
        bx = 1700 - 36 - bw
        if bx < 1556 then durLab.translation = [bx - 166, (h - 30) / 2]
        badgeRestBg = thAlpha(m.theme.accent, "24")
        badgeRestLabel = m.theme.accent_light
        if st = "wishlist" or st = "requested" or st = "owned"
            badgeRestBg = thAlpha(m.theme.success, "29")
            badgeRestLabel = m.theme.success
        end if
        badgeBg = uiRound(bx, (h - 36) / 2, bw, 36, 18, badgeRestBg)
        g.appendChild(badgeBg)
        badgeLabel = uiLabel(lbl, bx, (h - 36) / 2 + 3, bw, 30, 11, "semibold", badgeRestLabel, "center")
        g.appendChild(badgeLabel)
        stops = 2
    end if
    return { group: g, border: invalid, title: title, sub: statusLab, num: numLab, dur: durLab, ePill: ePill, missingPill: missingPill, formatPill: formatPill, heart: heart, heartIcon: heartIcon, heartBg: heartBg, heartBorder: invalid, liked: liked, dots: dots, badgeBg: badgeBg, badgeLabel: badgeLabel, badgeRestBg: badgeRestBg, badgeRestLabel: badgeRestLabel, bgRect: bgRect, w: w, h: h, stops: stops }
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
    ' The playlist pages' rows are MusicTrackRows: 48 dp
    ' art, title + artist/album, duration, the heart; an
    ' unplayable row dims and carries the MISSING pill
    ' after its measured title.
    s = item.data
    playable = s.trackId >= 0
    findable = not playable and canPlaySong(s)
    hidden = s.unplayable = "explicit"
    w = 1700
    h = 132
    g = CreateObject("roSGNode", "Group")
    if not playable and not findable then g.opacity = 0.45
    bgRect = uiRect(0, 0, w, h, "0x00000000")
    g.appendChild(bgRect)
    art = ""
    if not hidden then art = muSongCover(m.baseUrl, s, item.cover)
    artNode = uiArt(art, 32, 18, 96, 96, 16, m.theme.panel_solid)
    g.appendChild(artNode.group)
    titleW = uiTextWidth(s.title, 15, "medium")
    if titleW > 850 then titleW = 850
    title = uiLabel(s.title, 152, 30, titleW, 36, 15, "medium", m.theme.text_primary, "left")
    g.appendChild(title)
    missingPill = invalid
    if not playable and not findable and not hidden
        missingPill = mdMiniPill(g, 152 + titleW + 12, 36, "MISSING", "0xFFFFFF38", m.theme.text_secondary)
    end if
    parts = []
    if s.artist <> "" then parts.Push(s.artist)
    if findable
        parts.Push("Not in your library")
    else if hidden
        parts.Push("Explicit, hidden for this profile")
    else if s.album <> ""
        parts.Push(s.album)
    end if
    subLab = uiLabel(hmJoinParts(parts, " · "), 152, 72, 1000, 30, 12.5, "regular", m.theme.text_secondary, "left")
    g.appendChild(subLab)
    durLab = uiLabel(muFormatDuration(s.durationMs), 1330, 51, 180, 30, 12, "regular", m.theme.text_secondary, "right")
    g.appendChild(durLab)
    dots = invalid
    heart = invalid
    heartIcon = invalid
    heartBg = invalid
    liked = false
    stops = 1
    if playable
        ref = playlistItemRef(s)
        hn = buildHeartNodes(g, refLiked(ref), 1556, 42)
        heart = hn.heart
        heartIcon = hn.heartIcon
        heartBg = hn.heartBg
        liked = hn.liked
        dots = uiDots(g, 1616, 42, m.theme.text_secondary)
        stops = 3
    end if
    return { group: g, border: invalid, title: title, sub: subLab, dur: durLab, missingPill: missingPill, heart: heart, heartIcon: heartIcon, heartBg: heartBg, heartBorder: invalid, liked: liked, dots: dots, bgRect: bgRect, w: w, h: h, stops: stops }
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
    ' The "You & [Artist]" panel: white 6% fill, 18 dp
    ' corners, 18 dp padding; the stat tiles split the
    ' inner width equally (black 28% tiles), then the
    ' 12-month activity bars at 42 dp.
    yp = m.yourPlays
    d = m.detail
    g = newDetailRowGroup()
    panelG = uiGroup(156, 0)
    g.appendChild(panelG)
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
    hasBars = false
    maxPlays = 0
    for each mv in yp.months
        if mv.plays > maxPlays then maxPlays = mv.plays
    end for
    if maxPlays > 0 then hasBars = true
    panelH = 240
    if hasBars then panelH = 372
    panelG.appendChild(uiRound(0, 0, 1700, panelH, 36, "0xFFFFFF0F"))
    panelG.appendChild(uiRing(0, 0, 1700, panelH, 36, 2, "0xFFFFFF1F"))
    panelG.appendChild(uiLabel("You & " + d.name, 36, 28, 900, 40, 17, "extrabold", m.theme.text_primary, "left"))
    if yp.lastPlayed <> ""
        panelG.appendChild(uiLabel(lastPlayedWords(yp.lastPlayed), 1000, 36, 664, 28, 11.5, "regular", "0xFFFFFF8F", "right"))
    end if
    tileGap = 24
    tileW = (1700 - 72 - (stats.Count() - 1) * tileGap) \ stats.Count()
    for i = 0 to stats.Count() - 1
        tx = 36 + i * (tileW + tileGap)
        panelG.appendChild(uiRound(tx, 88, tileW, 108, 24, "0x00000047"))
        panelG.appendChild(uiRing(tx, 88, tileW, 108, 24, 2, "0xFFFFFF14"))
        panelG.appendChild(uiLabel(stats[i].label, tx + 24, 108, tileW - 48, 24, 9.5, "extrabold", "0xFFFFFF85", "left"))
        panelG.appendChild(uiLabel(stats[i].value, tx + 24, 136, tileW - 48, 48, 20, "extrabold", m.theme.text_primary, "left"))
    end for
    if hasBars
        panelG.appendChild(uiLabel("YOUR ACTIVITY", 36, 220, 600, 24, 10, "extrabold", "0xFFFFFF80", "left"))
        barGap = 10
        barW = (1700 - 72 - (yp.months.Count() - 1) * barGap) \ yp.months.Count()
        bx = 36
        for each mv in yp.months
            ' Android floors the fraction at 0.08
            ' (coerceIn(0.08f, 1f)): a zero month still
            ' draws the short dim bar, and a small month
            ' never rounds away to nothing
            frac = mv.plays / maxPlays
            if frac < 0.08 then frac = 0.08
            if frac > 1 then frac = 1
            barH = int(84 * frac)
            barColor = "0xFFFFFFC7"
            if mv.plays = 0 then barColor = "0xFFFFFF1F"
            panelG.appendChild(uiRect(bx, 336 - barH, barW, barH, barColor))
            bx = bx + barW + barGap
        end for
    end if
    m.rows.Push({
        kind: "info", height: panelH + 12, group: g, inner: invalid,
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
    panelG = uiGroup(156, 0)
    g.appendChild(panelG)
    panelG.appendChild(uiRound(0, 0, 1700, 184, 36, "0xFFFFFF0F"))
    panelG.appendChild(uiRing(0, 0, 1700, 184, 36, 2, "0xFFFFFF1F"))
    panelG.appendChild(uiLabel("About This Release", 36, 26, 900, 40, 17, "extrabold", m.theme.text_primary, "left"))
    tileW = (1700 - 72 - (tiles.Count() - 1) * 24) \ tiles.Count()
    for i = 0 to tiles.Count() - 1
        tx = 36 + i * (tileW + 24)
        panelG.appendChild(uiLabel(tiles[i].label, tx, 88, tileW, 24, 9.5, "extrabold", "0xFFFFFF85", "left"))
        panelG.appendChild(uiLabel(tiles[i].value, tx, 118, tileW, 34, 15, "semibold", m.theme.text_primary, "left"))
    end for
    m.rows.Push({
        kind: "info", height: 196, group: g, inner: invalid,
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
        ' the measured wrap at the draw's own measure —
        ' 13.5 sp regular across the panel's 1628 px inner
        ' width, the uiParagraph call below — so the
        ' reserved height matches the lines the label
        ' actually takes (a character estimate undercounted
        ' and the paragraph truncated at the reserved count)
        lines = mdWrapCount(bio, 13.5, "regular", 1628)
        if not m.aboutExpanded and lines > 4 then lines = 4
        if m.aboutExpanded and lines > 30 then lines = 30
    end if
    bioH = lines * 36
    contentY = 68 + bioH
    if long then contentY = contentY + 76
    tagRows = 0
    if tags.Count() > 0
        ' the tags draw as chips, wrapping at the panel edge
        cx = 0
        tagRows = 1
        for each t in tags
            tw = uiTextWidth("#" + t, 11.5, "semibold") + 44
            if cx > 0 and cx + tw > 1628
                tagRows = tagRows + 1
                cx = 0
            end if
            cx = cx + tw + 12
        end for
        contentY = contentY + tagRows * 64
    end if
    h = contentY + 36
    g = newDetailRowGroup()
    panelG = uiGroup(156, 0)
    g.appendChild(panelG)
    panelG.appendChild(uiRound(0, 0, 1700, h, 36, "0xFFFFFF0F"))
    panelG.appendChild(uiRing(0, 0, 1700, h, 36, 2, "0xFFFFFF1F"))
    panelG.appendChild(uiLabel("About " + d.name, 36, 26, 900, 40, 17, "extrabold", m.theme.text_primary, "left"))
    toggleNode = invalid
    if bio <> ""
        bioLab = uiParagraph(bio, 36, 76, 1628, 13.5, 18, lines, "regular", "0xFFFFFFC7")
        panelG.appendChild(bioLab)
    end if
    if long
        lbl = "Read full biography"
        if m.aboutExpanded then lbl = "Show less"
        toggleNode = buildDetailPill(lbl, false, "")
        toggleNode.group.translation = [36, 76 + bioH + 16]
        panelG.appendChild(toggleNode.group)
    end if
    if tags.Count() > 0
        tagY = 76 + bioH
        if long then tagY = tagY + 76
        cx = 36
        for each t in tags
            tw = uiTextWidth("#" + t, 11.5, "semibold") + 44
            if cx > 36 and cx + tw > 1664
                cx = 36
                tagY = tagY + 64
            end if
            panelG.appendChild(uiRound(cx, tagY, tw, 52, 26, "0xFFFFFF1A"))
            panelG.appendChild(uiRing(cx, tagY, tw, 52, 26, 2, "0xFFFFFF2E"))
            panelG.appendChild(uiLabel("#" + t, cx, tagY + 11, tw, 30, 11.5, "semibold", m.theme.accent_light, "center"))
            cx = cx + tw + 12
        end for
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
        row.group.translation = [0, y]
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
            node.group.translation = [156, 0]
            g.appendChild(node.group)
            m.rows.Push({
                kind: "track2", height: 132, group: g, inner: invalid,
                nodes: [node], items: [item], focusIdx: 0, top: 0, focusable: true
            })
        end for
    end if
    m.railsAt = m.rows.Count()
    for each grp in muDiscGroups(d)
        items = []
        for each a in grp.albums
            items.Push({ kind: "album", data: a, title: a.title, subtitle: muDiscSubtitle(a), art: muAlbumCoverUrl(m.baseUrl, a), badge: "", tiles: [] })
        end for
        addDetailRailRow(grp.label + " (" + iplIntStr(grp.albums.Count()) + ")", items, 324)
        m.rows[m.rows.Count() - 1].key = grp.label
    end for
    if d.listingPending then addDetailLabelRow("Looking up everything " + d.name + " has released…", false)
    if m.fansAlbums.Count() >= 2
        items = []
        for each a in m.fansAlbums
            ttl = a.artistName
            if ttl = "" then ttl = a.title
            items.Push({ kind: "fansAlbum", data: a, title: ttl, subtitle: a.title, art: muAlbumCoverUrl(m.baseUrl, a), badge: "", tiles: [] })
        end for
        addDetailRailRow("Fans Also Like " + vaultLibraryCaption(), items, 324)
    end if
    addAboutArtistRow()
end sub

sub buildAlbumRows()
    d = m.detail
    addAlbumHeaderRow(muPlural(d.tracks.Count(), "song"))
    headers = muDiscHeaders(d.tracks)
    cover = muAlbumCoverUrl(m.baseUrl, d)
    for i = 0 to d.tracks.Count() - 1
        hk = iplIntStr(i)
        if headers.DoesExist(hk) then addDetailLabelRow(headers[hk], false)
        t = d.tracks[i]
        item = { kind: "albumtrack", data: t, position: i + 1 }
        g = newDetailRowGroup()
        node = buildAlbumTrackRowNode(item)
        node.group.translation = [156, 0]
        g.appendChild(node.group)
        m.rows.Push({
            kind: "track2", height: node.h, group: g, inner: invalid,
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
            addDetailRailRow("On your playlists", items, 324)
        end if
        if m.albumMore.similarAlbums.Count() > 0
            items = []
            for each s in m.albumMore.similarAlbums
                ttl = s.title
                if ttl = "" then ttl = "Untitled album"
                items.Push({ kind: "albumSim", data: s, title: ttl, subtitle: muSimilarAlbumSubtitle(s), art: muAlbumCoverUrl(m.baseUrl, s), badge: "", tiles: [] })
            end for
            addDetailRailRow("You might also like", items, 324)
        end if
    end if
    if m.moreByArtist.Count() > 0 and d.primaryArtistName <> ""
        items = []
        for each a in m.moreByArtist
            items.Push({ kind: "album", data: a, title: a.title, subtitle: muAlbumRailSubtitle(a), art: muAlbumCoverUrl(m.baseUrl, a), badge: "", tiles: [] })
        end for
        addDetailRailRow("More by " + d.primaryArtistName, items, 324)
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
        node.group.translation = [156, 0]
        g.appendChild(node.group)
        m.rows.Push({
            kind: "track2", height: 132, group: g, inner: invalid,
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
        if row.inner.translation <> invalid then shift = 156 - row.inner.translation[0]
        if x - shift < 0
            shift = x
        else if x + w - shift > 1716
            shift = x + w - 1716
        end if
        row.inner.translation = [156 - shift, 84]
    end if
end sub

sub mdStyleMiniPill(pill as dynamic, lit as boolean)
    if pill = invalid then return
    if lit
        uiTint(pill.bg, "0x0000001F")
        pill.label.color = m.theme.ink
    else
        uiTint(pill.bg, pill.restBg)
        pill.label.color = pill.restLabel
    end if
end sub

sub styleDetailRow(row as object, focused as boolean)
    if row.kind = "track2"
        node = row.nodes[0]
        mode = 0
        if focused and row.focusIdx = 1 then mode = 2
        if focused and row.focusIdx = 2 then mode = 3
        if focused and row.focusIdx = 0 then mode = 1
        if mode = 1
            node.bgRect.color = "0xFFFFFFFF"
        else if mode >= 2
            node.bgRect.color = "0xFFFFFF1A"
        else
            node.bgRect.color = "0x00000000"
        end if
        textColor = m.theme.text_primary
        softColor = m.theme.text_secondary
        if mode = 1
            textColor = m.theme.ink
            softColor = m.theme.ink
        end if
        node.title.color = textColor
        if node.DoesExist("sub") and node.sub <> invalid then node.sub.color = softColor
        if node.DoesExist("dur") and node.dur <> invalid then node.dur.color = softColor
        if node.DoesExist("num") and node.num <> invalid then node.num.color = softColor
        if node.DoesExist("rank") and node.rank <> invalid then node.rank.color = softColor
        if node.DoesExist("ePill") then mdStyleMiniPill(node.ePill, mode = 1)
        if node.DoesExist("missingPill") then mdStyleMiniPill(node.missingPill, mode = 1)
        if node.DoesExist("formatPill") then mdStyleMiniPill(node.formatPill, mode = 1)
        if mode = 3 then mdStyleHeart(node, 0) else mdStyleHeart(node, mode)
        if node.DoesExist("dots") then uiDotsStyle(node.dots, mode = 1, mode = 3, m.theme.ink)
        if node.DoesExist("badgeBg") and node.badgeBg <> invalid
            if mode = 2
                uiTint(node.badgeBg, "0xFFFFFFFF")
                node.badgeLabel.color = m.theme.ink
            else
                uiTint(node.badgeBg, node.badgeRestBg)
                node.badgeLabel.color = node.badgeRestLabel
            end if
        end if
        return
    end if
    if row.kind = "about"
        if row.toggleNode <> invalid then styleDetailPillNode(row.toggleNode, focused)
        return
    end if
    for i = 0 to row.nodes.Count() - 1
        node = row.nodes[i]
        on = focused and row.focusIdx = i
        if node.border <> invalid then node.border.visible = on
        if on
            node.group.scale = [1.06, 1.06]
        else
            node.group.scale = [1.0, 1.0]
        end if
    end for
end sub

function detailRowStops(row as object) as integer
    if row.kind = "track2" then return row.nodes[0].stops
    return row.items.Count()
end function

function onKeyEvent(key as string, press as boolean) as boolean
    rkPageKey(key, press)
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
    if key = "options"
        if m.focusZone = "actions"
            openMusicMenu(setSpec())
        else if m.rows.Count() > 0
            openMusicMenu(rowSpec(m.rows[m.rowIdx]))
        end if
        return true
    end if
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
        if key = "down" or key = "up"
            ' a wrapped actions row navigates vertically
            ' between its lines first (nearest x wins)
            if m.actionPos <> invalid and m.actionIdx < m.actionPos.Count()
                cur = m.actionPos[m.actionIdx]
                best = -1
                bestDx = 100000
                for i = 0 to m.actionPos.Count() - 1
                    apos = m.actionPos[i]
                    if (key = "down" and apos.y > cur.y + 1) or (key = "up" and apos.y < cur.y - 1)
                        dx = apos.x - cur.x
                        if dx < 0 then dx = -dx
                        if dx < bestDx
                            bestDx = dx
                            best = i
                        end if
                    end if
                end for
                if best >= 0
                    m.actionIdx = best
                    styleActions()
                    return true
                end if
            end if
            if key = "up" then return false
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
    if id = "more"
        openMusicMenu(setSpec())
        return
    end if
    if id = "radio" and m.kind <> "artist"
        ensureSheet().callFunc("startRadio", setSpec())
        return
    end if
    if m.kind = "artist"
        if id = "playtop" then playArtistTop(false)
        if id = "shuffle"
            ' all they have here, not only the top songs
            if vaultVisitId() > 0 or (m.topTracks.Count() = 0 and muFirstToPlay(m.detail, false) = invalid)
                playArtistTop(true)
            else
                ensureSheet().callFunc("startShuffle", setSpec())
            end if
        end if
        if id = "radio" then startRadio()
    else if m.kind = "album"
        if id = "play"
            playPlayables(albumSongs())
        else if id = "shuffle"
            playPlayables(muShuffle(albumSongs(), shuffleSeed()))
        else if id = "artist"
            m.top.navigateRequest = { destination: "ArtistDetail", id: iplIntStr(m.detail.primaryArtistId), season: -1, episode: -1, highlightTrackId: -1, channelName: "", seedTitle: m.detail.primaryArtistName, seedArtist: "", seedArt: "" }
        else if id = "getmissing"
            requestAllMissing()
        else if id = "copy"
            p = vtCopyPress(m.copyWords, "album", m.itemId, -1)
            m.copyWords[vtCopyKey("album", m.itemId, -1)] = p.state
            if p.send then fireApi("copy", "post", vtCopyPath(vaultVisitId()), vtCopyBody("album", m.itemId, -1))
            buildHero()
        end if
    else
        ' playlist + discover share their buttons
        if id = "play" then playPlayables(pageSongs())
        if id = "shuffle" then playPlayables(muShuffle(pageSongs(), shuffleSeed()))
        if id = "playnext" or id = "queue" then addPageSongs(id)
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
    ' no top tracks: the first owned release's tracks, or
    ' their first release, when nothing of theirs is here
    first = muFirstToPlay(d, m.missingOpen)
    if first = invalid then return
    m.fallbackPending = true
    m.fallbackShuffled = shuffled
    m.fallbackId = first.idStr
    m.fallbackTries = 0
    askFallbackAlbum()
end sub

sub askFallbackAlbum()
    path = "/api/library/v2/albums/" + m.fallbackId
    if m.missingOpen then path = path + "?resolve=1"
    fireApi("fallbackAlbum", "get", path, "")
end sub

sub startRadio()
    ' at a friend's there's no radio to ask for: the top tracks plus the
    ' first 3 owned tracks of each of up to 4 Fans Also Like albums,
    ' de-duplicated by item id, shuffled.
    if vaultVisitId() = 0
        ensureSheet().callFunc("startRadio", setSpec())
        return
    end if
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

' ------------------------------------------------------------ the menu

' made the first time a menu or a radio is asked for
function ensureSheet() as object
    if m.sheet = invalid
        m.sheet = CreateObject("roSGNode", "MusicSheet")
        m.sheet.observeField("playRequest", "onSheetPlay")
        m.sheet.observeField("picked", "onSheetPicked")
        m.sheet.observeField("closed", "onSheetClosed")
        m.sheet.observeField("deviceRevoked", "onSheetRevoked")
        m.sheet.observeField("tasteOpen", "onTasteOpen")
        m.top.appendChild(m.sheet)
    end if
    m.sheet.themeData = m.theme
    m.sheet.baseUrl = m.baseUrl
    m.sheet.musicPlaying = m.top.musicPlaying
    return m.sheet
end function

sub onQueueSaid()
    if m.top.queueSaid <> "" then ensureSheet().callFunc("say", m.top.queueSaid)
end sub

' "Play next" and "Add to queue" come and go with the music
sub onMusicPlaying()
    if m.sheet <> invalid then m.sheet.musicPlaying = m.top.musicPlaying
    if m.detail = invalid then return
    held = ""
    if m.actionIdx >= 0 and m.actionIdx < m.actions.Count() then held = m.actions[m.actionIdx].id
    buildHero()
    m.actionIdx = 0
    for i = 0 to m.actions.Count() - 1
        if m.actions[i].id = held then m.actionIdx = i
    end for
    styleActions()
end sub

' this page's songs go in the queue of what plays
sub addPageSongs(how as string)
    playables = pageSongs()
    if playables.Count() = 0
        ensureSheet().callFunc("say", "No songs here to add")
        return
    end if
    ownSongs(playables)
    req = muPlayRequest(playables.Shift(), playables, "AUTO")
    req.addTo = "end"
    if how = "playnext" then req.addTo = "next"
    m.top.playRequest = req
end sub

' what an album, a playlist or a mix plays, in its order
function pageSongs() as object
    if m.detail = invalid then return []
    if m.kind = "album" then return albumSongs()
    cover = m.top.seedArt
    if m.kind = "playlist" then cover = hmResolveArtwork(m.baseUrl, m.detail.imageUrl)
    out = []
    for each s in playlistPlayableItems()
        out.Push(playlistPlayable(s, cover))
    end for
    return out
end function

sub openMusicMenu(spec as dynamic)
    if spec = invalid then return
    ensureSheet().callFunc("openMenu", spec)
end sub

' a mix's page has a menu once there's something in it
sub onTasteOpen()
    if m.kind = "discover" and m.detail <> invalid then buildHero()
end sub

sub onSheetClosed()
    m.top.setFocus(true)
end sub

sub onSheetPlay()
    m.top.playRequest = m.sheet.playRequest
end sub

sub onSheetRevoked()
    m.top.deviceRevoked = true
end sub

sub onSheetPicked()
    id = m.sheet.picked.id
    if id = "shufflelocal" then playArtistTop(true)
    if left(id, 6) = "genre:" or left(id, 6) = "label:"
        m.top.navigateRequest = { destination: "MusicShelf", kind: left(id, 5), name: mid(id, 7) }
    end if
    if id = "playnext" or id = "queue" then addPageSongs(id)
    if (id = "pin" or id = "unpin") and m.kind = "playlist" and m.detail <> invalid
        m.pinTo = (id = "pin")
        fireApi("pin", "post", poPinPath(m.itemId), poPinBody(m.pinTo))
    end if
end sub

sub addMoreAction()
    has = rdMenuRows(setSpec(), vaultVisitId() > 0).Count() > 0
    if m.kind = "discover" and m.sheet <> invalid and m.sheet.tasteOpen then has = true
    if has then m.actions.Push({ id: "more", label: "More", primary: false })
end sub

' this page's artist, album, playlist or mix, as the sheet wants it
function setSpec() as object
    kind = m.kind
    if kind = "discover" then kind = "mix"
    title = m.top.seedTitle
    subTxt = ""
    d = m.detail
    if d <> invalid
        if m.kind = "album"
            title = d.title
            subTxt = d.primaryArtistName
        else if d.name <> ""
            title = d.name
        end if
    end if
    spec = { kind: kind, id: m.itemId, title: title, subtitle: subTxt, adding: m.top.musicPlaying }
    if m.kind = "playlist" or m.kind = "discover"
        ' "Play next" and "Add to queue" are buttons on the page
        spec.adding = false
    else if m.kind = "album" and d <> invalid
        ' its songs are here already. an artist's page has only some of them
        spec.ownPage = true
        spec.links = rdShelfLinks(d.genres, d.label)
    else if m.kind = "artist" and d <> invalid
        spec.links = rdShelfLinks(d.genres, "")
    end if
    ' its place in the list is the playlists page's to change
    if m.kind = "playlist" and d <> invalid and d.canPin and not d.liked then spec.rows = [poPinRow(d.pinned)]
    return spec
end function

' the song or the card a row's focus is on, or invalid
function rowSpec(row as object) as dynamic
    if row.kind = "track2"
        item = row.items[0]
        p = rowPlayable(item)
        if p = invalid then return invalid
        return { kind: "song", id: p.itemId, title: p.title, subtitle: p.subtitle, playable: p }
    end if
    if row.kind = "rail" and row.focusIdx < row.items.Count()
        return rdCardSpec(row.items[row.focusIdx])
    end if
    return invalid
end function

' a song's row as something to play: invalid for one that can't
function rowPlayable(item as object) as dynamic
    if item.kind = "toptrack" then return muTopTrackPlayable(m.baseUrl, item.data, m.detail.name, m.heroArt)
    if item.kind = "albumtrack" and muTrackIsOwned(item.data) then return muAlbumTrackPlayable(m.baseUrl, item.data, m.detail, muAlbumCoverUrl(m.baseUrl, m.detail))
    if item.kind = "albumtrack" and canFindTrack(item.data) then return mzItem(mzAlbumSong(item.data, m.detail), muAlbumCoverUrl(m.baseUrl, m.detail))
    if item.kind = "pltrack" and canPlaySong(item.data)
        p = playlistPlayable(item.data, item.cover)
        ownSongs([p])
        return p
    end if
    return invalid
end function

sub onDetailRowOK(row as object)
    if row.kind = "track2" and row.focusIdx = 2
        openMusicMenu(rowSpec(row))
        return
    end if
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
            if muTrackIsOwned(t) or canFindTrack(t)
                playPlayables(albumSongs(item.position - 1))
            else
                ' its line says a press asks for it
                requestTrackAt(item.position - 1)
            end if
            return
        end if
        if item.kind = "pltrack"
            s = item.data
            if row.focusIdx = 1
                toggleLikeRef(playlistItemRef(s))
                return
            end if
            if canPlaySong(s)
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
                    if started then playables.Push(playlistPlayable(s2, cover))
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

function lastPlayedWords(stamp as string) as string
    if len(stamp) < 19 then return "Last played " + left(stamp, 10)
    dt = CreateObject("roDateTime")
    now = dt.AsSeconds()
    today = localDay(dt)
    dt = CreateObject("roDateTime")
    dt.FromSeconds(now - 86400)
    before = localDay(dt)
    dt = CreateObject("roDateTime")
    dt.FromISO8601String(left(stamp, 10) + "T" + mid(stamp, 12, 8) + "Z")
    return muLastPlayed(localDay(dt), today, before)
end function

function localDay(dt as object) as object
    dt.ToLocalTime()
    return { y: dt.GetYear(), m: dt.GetMonth(), d: dt.GetDayOfMonth() }
end function
