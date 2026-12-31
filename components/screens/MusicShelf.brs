' MusicShelf.brs: the rest of the Music page, in the same component as
' MusicScreen.brs: the Genres tab, the Folders tab, and a page of its own for a
' genre, a mood or a label (startShelf, pushed over the page it was opened from).

sub onMiniRoom()
    if m.shelf <> invalid or m.baseUrl = "" then return
    buildTabs()
    buildUtility()
    if m.rows.Count() > 0 then applyRowFocus(invalid)
end sub

' what the page is waiting for has nothing to show yet
sub paintWait()
    waits = m.loading
    if m.tab = "genres" and m.channels.Count() = 0 and m.channelsAre = "asked" then waits = true
    if m.tab = "folders" and m.folder = invalid and m.folderAsk <> invalid then waits = true
    if m.shelf <> invalid and m.shelf.asked and m.shelf.albums.Count() = 0 then waits = true
    m.loadingGroup.visible = waits
end sub

' a line of its own over what follows
sub addHeadingRow(text as string)
    g = newRowGroup()
    g.appendChild(uiLabel(text, 156, 10, 1700, 44, 17, "bold", m.theme.text_primary, "left"))
    m.rows.Push({
        kind: "empty", height: 60, group: g, inner: invalid,
        nodes: [], items: [], focusIdx: 0, top: 0, focusable: false,
        actionNode: invalid, actionId: "", actionIdx: -1, gapAfter: 8
    })
end sub

' the next lot of a list that's here already, or the next page of it
sub showMore(what as string)
    if what = "genres" then m.genresShown = m.genresShown + 60
    if what = "moodsongs" then m.shelf.shown = m.shelf.shown + 60
    if what = "foldersongs" then m.folderSongsShown = m.folderSongsShown + 60
    if what = "folders"
        f = m.folder
        if m.foldersShown >= f.folders.Count()
            if m.folderAsk = invalid
                m.folderAsk = { path: f.path, deeper: false }
                fireApi("folderMore", "get", muFolderPath(f.path, f.page + 1), "")
                applyDim()
            end if
            return
        end if
        m.foldersShown = m.foldersShown + 60
    end if
    if what = "shelf"
        fireApi("shelfMore", "get", muShelfPath(m.shelf.kind, m.shelf.name, m.shelf.page + 1, m.shelf.sortedBy), "")
        return
    end if
    if what = "shelfagain"
        m.shelf.failed = false
        askShelf()
    end if
    rebuildRows()
end sub

' ------------------------------------------------------------ genres and moods

sub askChannels()
    m.channelsAre = "asked"
    m.channelTries = 0
    fireApi("channels", "get", "/api/player/music-channels", "")
end sub

' a big library's first answer takes the server a while, it says so meanwhile
sub onChannels(outcome as string, data as dynamic)
    if outcome = "success" and data <> invalid
        m.channelsAre = "here"
        m.channels = muParseMusicChannels(data)
        if m.shelf <> invalid and m.shelf.channel = invalid then m.shelf.channel = muShelfChannel(m.channels, m.shelf.name)
    else if m.channelTries < 6
        m.channelTries = m.channelTries + 1
        if m.channelTimer = invalid
            m.channelTimer = CreateObject("roSGNode", "Timer")
            m.channelTimer.duration = 4
            m.channelTimer.observeField("fire", "onChannelTimer")
            m.top.appendChild(m.channelTimer)
        end if
        m.channelTimer.control = "start"
        return
    else
        m.channelsAre = "failed"
    end if
    if m.tab = "foryou" or m.tab = "genres" or m.tab = "shelf" then rebuildRows()
end sub

sub onChannelTimer()
    fireApi("channels", "get", "/api/player/music-channels", "")
end sub

sub buildGenreRows()
    moods = muShelfOf(m.channels, "vibe")
    genres = muShelfOf(m.channels, "genre")
    if moods.Count() = 0 and genres.Count() = 0
        if m.channelsAre = "failed" then addEmptyRow("Couldn't read your genres. Try again in a moment.")
        if m.channelsAre = "here" then addEmptyRow("A genre shows up here once your library has 20 songs of it.")
        return
    end if
    addGenreTiles("Moods", "mood", moods)
    addGenreTiles("Genres", "genre", hmTake(genres, m.genresShown))
    if genres.Count() > m.genresShown then addLoadMoreRow("Show more genres", "more:genres")
end sub

sub addGenreTiles(title as string, shelfKind as string, channels as object)
    if channels.Count() = 0 then return
    addHeadingRow(title)
    items = []
    for each c in channels
        items.Push({ kind: "genre", shelf: shelfKind, data: c })
    end for
    addGridRows(items, 4, 415, 24, 24)
end sub

' its own colour, always the same one, and a cover in the corner
function buildGenreTile(item as object, w as integer) as object
    c = item.data
    h = 208
    g = CreateObject("roSGNode", "Group")
    g.scaleRotateCenter = [w / 2, h / 2]
    g.opacity = 0.99
    g.appendChild(uiRound(0, 0, w, h, 32, muShelfColour(c.name)))
    g.appendChild(uiRing(0, 0, w, h, 32, 2, "0xFFFFFF1F"))
    cover = -1
    for each t in c.trackItems
        if t.albumId >= 0
            cover = t.albumId
            exit for
        end if
    end for
    if cover >= 0
        art = uiArt(hmAlbumArtwork(m.baseUrl, cover), w - 132, h - 132, 112, 112, 20, "0xFFFFFF1A")
        g.appendChild(art.group)
    end if
    lines = nameLines(c.name, w - 28 - 144, 3)
    y = 20
    for each t in lines
        g.appendChild(uiLabel(t, 28, y, w - 56, 42, 16, "extrabold", "0xFFFFFFFF", "left"))
        y = y + 40
    end for
    g.appendChild(uiLabel(muMany(c.count, "song"), 28, y + 4, w - 28 - 144, 32, 12, "regular", "0xFFFFFFC7", "left"))
    border = uiRing(0, 0, w, h, 32, 5, "0xFFFFFFFF")
    border.visible = false
    g.appendChild(border)
    return { group: g, border: border, w: w, h: h }
end function

' a name over a few lines. one broken by the roku itself splits a long word
' in its middle, this ends a line after a space, a dash or a slash
function nameLines(name as string, w as integer, most as integer) as object
    lines = []
    line = ""
    for each piece in muNamePieces(name)
        if line = "" or uiTextWidth(hmTrim(line + piece), 16, "extrabold") <= w
            line = line + piece
        else
            lines.Push(hmTrim(line))
            line = piece
        end if
    end for
    if hmTrim(line) <> "" then lines.Push(hmTrim(line))
    if lines.Count() <= most then return lines
    out = hmTake(lines, most)
    out[most - 1] = out[most - 1] + "…"
    return out
end function

sub shuffleChannel(channel as object)
    playPlayables(hmTake(muShuffle(muSongsPlayables(m.baseUrl, muChannelSongs(channel)), shuffleSeed()), 100))
end sub

' ------------------------------------------------------------ a page of one genre, mood or label

sub openShelf(kind as string, name as string, channel as dynamic)
    m.top.navigateRequest = { destination: "MusicShelf", kind: kind, name: name, channel: channel }
end sub

sub startShelf()
    resetMusicState()
    m.visitGen = m.visitGen + 1
    m.visitBase = m.visitGen * 1000000
    if not msReadBase() then return
    s = m.top.shelf
    channel = invalid
    if s.DoesExist("channel") then channel = s.channel
    m.shelf = {
        kind: s.kind, name: s.name, channel: channel,
        albums: [], page: 0, hasMore: false, total: -1, here: false, failed: false, asked: false,
        sort: "year_desc", sortedBy: "", songs: [], shown: 60, waiting: 0, found: []
    }
    m.tab = "shelf"
    m.focusZone = "rows"
    m.headerGroup.visible = false
    m.utilityGroup.visible = false
    m.rowsClip.translation = [0, 0]
    m.rowsClip.clippingRect = [0, 0, 1920, 1080]
    m.rowsClip.visible = false
    m.loading = true
    m.loadingGroup.visible = true
    applyTheme()
    if m.shelf.kind = "mood"
        if channel <> invalid then m.shelf.songs = muChannelSongs(channel)
        ensureLikedLoaded()
        finishLoad()
        return
    end if
    askShelf()
    ' opened from an album: what Shuffle plays comes from the genre's channel
    if m.shelf.kind = "genre" and channel = invalid then askChannels()
end sub

sub askShelf()
    m.shelf.asked = true
    fireApi("shelf", "get", muShelfPath(m.shelf.kind, m.shelf.name, 1, m.shelf.sort), "")
end sub

sub onShelfResult(tag as string, outcome as string, data as dynamic)
    s = m.shelf
    if s = invalid then return
    if left(tag, 11) = "shelfAlbum:"
        if outcome = "success"
            d = muParseAlbumDetail(data)
            if d <> invalid
                for each p in muPlayableTracks(m.baseUrl, d, muAlbumCoverUrl(m.baseUrl, d))
                    s.found.Push(p)
                end for
            end if
        end if
        s.waiting = s.waiting - 1
        if s.waiting > 0 then return
        if s.found.Count() = 0
            ensureSheet().callFunc("say", "Nothing of it can be played right now.")
        else
            playPlayables(hmTake(muShuffle(s.found, shuffleSeed()), 100))
        end if
        s.found = []
        return
    end if
    s.asked = false
    if outcome = "success" and data <> invalid
        page = muParseAlbumsPage(data)
        if tag = "shelf"
            s.albums = page.items
            s.page = 1
            s.sortedBy = s.sort
            s.total = muPageTotal(data)
        else
            s.albums = appendDistinctAlbums(s.albums, page.items)
            s.page = s.page + 1
        end if
        s.hasMore = muPageHasNext(page, 40)
        s.here = true
    else if s.here
        s.sort = s.sortedBy
        ensureSheet().callFunc("say", "Couldn't load more albums.")
    else
        s.failed = true
    end if
    if m.loaded then rebuildRows() else finishLoad()
end sub

sub buildShelfRows()
    s = m.shelf
    if s.kind = "mood"
        addShelfHead([])
        addTrackRows(hmTake(s.songs, s.shown))
        if s.songs.Count() > s.shown then addLoadMoreRow("Show more songs", "more:moodsongs")
        return
    end if
    artists = muShelfArtists(s.albums, 30)
    addShelfHead(artists)
    if s.albums.Count() = 0
        if s.asked then return
        if s.failed
            addEmptyRow("Couldn't load these albums.")
            addLoadMoreRow("Try again", "more:shelfagain")
        else
            addEmptyRow("None of your albums say so.")
        end if
        return
    end if
    if artists.Count() > 1
        items = []
        for each a in artists
            item = artistCardItem(a)
            item.subtitle = muMany(a.albumCount, "album")
            items.Push(item)
        end for
        addRailRow("Artists", "", "", items, 256)
    end if
    addHeadingRow("Albums")
    items = []
    for each a in s.albums
        items.Push(albumCardItem(a))
    end for
    cols = muGridCols(866, 176, 14)
    addGridRows(items, cols, muGridCellW(1732, cols, 28), 28, 36)
    if s.hasMore then addLoadMoreRow("Load more albums", "more:shelf")
end sub

function shelfCovers() as object
    s = m.shelf
    out = []
    seen = {}
    if s.kind = "mood"
        for each t in s.songs
            id = iplIntStr(t.albumId)
            if t.albumId >= 0 and not seen.DoesExist(id)
                seen[id] = true
                out.Push(hmAlbumArtwork(m.baseUrl, t.albumId))
                if out.Count() = 4 then exit for
            end if
        end for
        return out
    end if
    for each a in s.albums
        art = muAlbumCoverUrl(m.baseUrl, a)
        if art <> "" then out.Push(art)
        if out.Count() = 4 then exit for
    end for
    return out
end function

' the covers, what it is, its name, how much there is of it, and its buttons
sub addShelfHead(artists as object)
    s = m.shelf
    g = newRowGroup()
    covers = shelfCovers()
    if covers.Count() >= 4
        for i = 0 to 3
            tile = uiArt(covers[i], 156 + (i mod 2) * 156, 44 + (i \ 2) * 156, 148, 148, 24, m.theme.panel_solid)
            g.appendChild(tile.group)
        end for
    else
        art = ""
        if covers.Count() > 0 then art = covers[0]
        g.appendChild(uiArt(art, 156, 44, 300, 300, 24, m.theme.panel_solid).group)
        if art = "" then g.appendChild(uiIcon("music_note", 246, 134, 120, m.theme.text_secondary))
    end if
    words = { mood: "MOOD", genre: "GENRE", label: "LABEL" }
    g.appendChild(uiLabel(words[s.kind], 508, 148, 800, 28, 11, "extrabold", "0xFFFFFF9E", "left"))
    g.appendChild(uiLabel(s.name, 508, 174, 1350, 72, 30, "extrabold", m.theme.text_primary, "left"))
    line = ""
    if s.kind = "mood"
        line = muMany(s.songs.Count(), "song")
    else if s.here
        line = muShelfLine(s.total, s.albums.Count(), artists.Count(), not s.hasMore)
        if s.kind = "genre" and s.channel <> invalid then line = line + " · " + muMany(s.channel.count, "song")
    end if
    g.appendChild(uiLabel(line, 508, 248, 1350, 34, 14, "medium", "0xFFFFFFC7", "left"))
    items = []
    if s.kind = "mood"
        if s.songs.Count() > 0
            items.Push({ kind: "button", id: "play", label: "Play", icon: "play_arrow", primary: true })
            items.Push({ kind: "button", id: "shuffle", label: "Shuffle", icon: "shuffle", primary: false })
        end if
    else
        if s.channel <> invalid or muShelfSome(s.albums, 1, 1&).Count() > 0 then items.Push({ kind: "button", id: "shuffle", label: "Shuffle", icon: "shuffle", primary: true })
        if s.albums.Count() > 1 then items.Push({ kind: "button", id: "sort", label: muSortLabel(muSortOptions("albums"), s.sort), icon: "swap_vert", primary: false })
    end if
    nodes = []
    x = 508
    for each item in items
        node = buildMiniPill(item.label, x, 300, item.primary, item.icon)
        g.appendChild(node.group)
        nodes.Push(node)
        x = x + node.w + 16
    end for
    m.rows.Push({
        kind: "head", height: 364, group: g, inner: invalid,
        nodes: nodes, items: items, focusIdx: 0, top: 0, focusable: items.Count() > 0,
        actionNode: invalid, actionId: "", actionIdx: -1, gapAfter: 20
    })
end sub

sub onShelfButton(id as string)
    s = m.shelf
    if id = "play"
        playPlayables(muSongsPlayables(m.baseUrl, s.songs))
    else if id = "sort"
        s.sort = muSortNextKey(muSortOptions("albums"), s.sort)
        askShelf()
        rebuildRows()
    else if id = "shuffle"
        if s.channel <> invalid
            shuffleChannel(s.channel)
            return
        end if
        ' a label, or a genre with too few songs for a channel: some albums of it
        if s.waiting > 0 then return
        some = muShelfSome(s.albums, 12, shuffleSeed())
        s.waiting = some.Count()
        s.found = []
        ensureSheet().callFunc("say", "Shuffling…")
        for each a in some
            fireApi("shelfAlbum:" + a.idStr, "get", "/api/library/v2/albums/" + a.idStr, "")
        end for
    end if
end sub

' ------------------------------------------------------------ folders

' deeper: a folder was opened, Back leads to the one that's shown now
sub askFolder(path as string, deeper as boolean)
    if m.folderAsk <> invalid then return
    m.folderAsk = { path: path, deeper: deeper }
    m.folderSaid = ""
    fireApi("folder", "get", muFolderPath(path, 1), "")
    applyDim()
end sub

sub onFolderResult(tag as string, outcome as string, data as dynamic)
    if tag = "folderPlay"
        songs = []
        if outcome = "success" and data <> invalid then songs = muParseSongsPage(data).items
        if songs.Count() = 0
            ensureSheet().callFunc("say", "Couldn't read the songs of this folder.")
        else
            playPlayables(muSongsPlayables(m.baseUrl, songs))
        end if
        return
    end if
    ask = m.folderAsk
    m.folderAsk = invalid
    if ask = invalid then return
    got = invalid
    if outcome = "success" then got = muParseFolder(data)
    if got = invalid
        said = "Couldn't open that folder."
        if m.lastCode = 404 then said = "This folder isn't there any more."
        if m.folder <> invalid
            ensureSheet().callFunc("say", said)
        else if m.lastCode = 404
            m.folderSaid = "Folders need a newer SoulSync server."
        else
            m.folderSaid = "Couldn't read your folders. Try again in a moment."
        end if
    else if tag = "folderMore"
        for each f in got.folders
            m.folder.folders.Push(f)
        end for
        m.folder.page = got.page
        m.foldersShown = m.foldersShown + 60
    else
        if ask.deeper then m.folderTrail.Push({ folder: m.folder, rowIdx: m.rowIdx, folders: m.foldersShown, songs: m.folderSongsShown })
        m.folder = got
        m.foldersShown = 60
        m.folderSongsShown = 60
        m.rowIdx = 0
        m.rowsScrollY = 0
    end if
    if m.tab <> "folders" then return
    buildUtility()
    rebuildRows()
end sub

' one folder up, to the row it was opened from. false: this is the top
function folderBack() as boolean
    if m.folderTrail.Count() = 0 then return false
    before = m.folderTrail.Pop()
    m.folderAsk = invalid
    m.folder = before.folder
    m.foldersShown = before.folders
    m.folderSongsShown = before.songs
    m.rowIdx = before.rowIdx
    m.focusZone = "rows"
    buildUtility()
    rebuildRows()
    return true
end function

' where you are and what's in it, with Play and Shuffle for all below it
sub buildFolderLine()
    f = m.folder
    if f = invalid then return
    m.utilityGroup.visible = true
    if f.path = ""
        m.utilityGroup.appendChild(uiLabel("Your music folders", 160, 124, 900, 34, 13.5, "bold", m.theme.text_primary, "left"))
        return
    end if
    trail = muFolderTrail(f, 62)
    m.utilityGroup.appendChild(uiLabel(trail, 160, 124, 1000, 34, 13.5, "bold", m.theme.text_primary, "left"))
    x = 160 + uiTextWidth(trail, 13.5, "bold") + 24
    if x > 1184 then x = 1184
    m.utilityGroup.appendChild(uiLabel(muFolderLine(f), x, 126, 1520 - x, 30, 12, "regular", m.theme.text_secondary, "left"))
    if f.folderCount + f.songCount > 0 then addPlayPills()
    styleUtility()
end sub

sub buildFolderRows()
    f = m.folder
    if f = invalid
        if m.folderSaid <> "" then addEmptyRow(m.folderSaid)
        return
    end if
    if f.folders.Count() = 0 and f.songs.Count() = 0
        addEmptyRow("There's no music in here yet.")
        return
    end if
    for each one in hmTake(f.folders, m.foldersShown)
        item = { kind: "folder", data: one, title: one.name, rightText: muMany(one.songs, "song"), rightHiRes: false }
        g = newRowGroup()
        node = buildFolderRowNode(item)
        node.group.translation = [124, 0]
        g.appendChild(node.group)
        m.rows.Push({
            kind: "list", height: 96, group: g, inner: invalid,
            nodes: [node], items: [item], focusIdx: 0, top: 0, focusable: true,
            actionNode: invalid, actionId: "", actionIdx: -1, gapAfter: 4
        })
    end for
    if f.folders.Count() > m.foldersShown or f.page < f.pages
        addLoadMoreRow("Show more folders", "more:folders")
    end if
    if f.songs.Count() = 0 then return
    addTrackRows(hmTake(f.songs, m.folderSongsShown))
    if f.songs.Count() > m.folderSongsShown then addLoadMoreRow("Show more songs", "more:foldersongs")
end sub

function buildFolderRowNode(item as object) as object
    w = 1796
    h = 96
    g = CreateObject("roSGNode", "Group")
    bgRect = uiRect(0, 0, w, h, "0x00000000")
    g.appendChild(bgRect)
    icon = uiIcon("folder", 40, 24, 48, m.theme.accent_light)
    g.appendChild(icon)
    title = uiLabel(item.title, 116, 0, 1200, h, 15, "semibold", m.theme.text_primary, "left")
    g.appendChild(title)
    subLab = uiLabel("", 0, 0, 1, 1, 12, "regular", m.theme.text_secondary, "left")
    rightLab = uiLabel(item.rightText, 1390, 0, 300, h, 12, "regular", m.theme.text_secondary, "right")
    g.appendChild(rightLab)
    chevron = uiIcon("chevron_right", 1728, 30, 36, m.theme.text_secondary)
    g.appendChild(chevron)
    g.appendChild(uiRect(116, 94, 1648, 2, "0xFFFFFF14"))
    return { group: g, border: invalid, title: title, sub: subLab, right: rightLab, chevron: chevron, icon: icon, bgRect: bgRect, w: w, h: h }
end function

sub playFolder(mixed as boolean)
    if m.folder = invalid or m.folder.path = "" then return
    fireApi("folderPlay", "get", muFolderSongsPath(m.folder.path, mixed), "")
end sub
