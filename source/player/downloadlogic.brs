' downloadlogic.brs — the Downloads destinations' data:
' the remote-device downloads manager (the TV face), the
' Send-to-a-phone sheet's planning math, and the admin
' Users & Downloads overview. Pure data only; the screens
' fetch through ApiTask and render from these AAs.
'
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of the Android sources at Android
' main dece11dcae117ae8aa5eea50adb793068583615a (0.8.4):
'   - app/player OfflineDownloadsScreen.kt: the
'     DownloadsScreen TV branch, TvDeviceDownloads,
'     RemoteDeviceCard (groups, rules, meta lines), the
'     DownloadsView sort/fold prefs use.
'   - feature/offline OfflineQueue.kt: OfflineGrouping
'     (SECTION_ORDER / remoteGroups / kindCount / ruleFor /
'     ruleTag / seasonLabel), OfflineFormat (bytes /
'     qualityTag / seenAgo).
'   - app/player DownloadSheet.kt: the send sheet's
'     heading, plan math (missing / bytesFor), fit lines.
'   - core/api OfflineApiClient.kt + OfflineModels.kt:
'     the DTO decodes (lenient serializers: FlexLong /
'     FlexId / LenientInt — see muLenientLong / hmIdStr)
'     and the serverMessage error mapping.
'   - app/player AdminUsersScreen.kt + PlayerApiClient's
'     AdminUsersOverview / AdminUserSummary /
'     PlayerDownloadRow decodes.
'
' Study: docs/pages/downloads.md.
'
' DIVERGENCE (marked, matches the study): this box manages
' OTHER devices' downloads — Android's TV face is exactly
' that, and the local on-device downloads a phone keeps
' have no Roku meaning (no local media store), so none of
' the phone-face local list is ported.

' ------------------------------------------------------------ DTO decodes

' dlFlexLong / dlLongOr: the FlexLong read (a Long from a
' number or a number-as-text), with the integer-text case
' built digit by digit. (muLenientLong's text path routes
' through val(), whose Float result the desktop harness
' refuses to pass to a Double parameter; the digit build
' is exact at any size and matches Android's read for the
' integer text the server writes. Exotic text falls back
' to muLenientLong.)
function dlLongFromText(t as string) as dynamic
    s = hmTrim(t)
    if not hmIsIntText(s) then return invalid
    neg = false
    i = 1
    if left(s, 1) = "-"
        neg = true
        i = 2
    end if
    acc = 0&
    for j = i to len(s)
        acc = acc * 10& + (asc(mid(s, j, 1)) - 48)
    end for
    if neg then acc = -acc
    return acc
end function

function dlFlexLong(v as dynamic) as dynamic
    if v = invalid then return invalid
    t = rkType(v)
    if t = "LongInteger" then return v
    if t = "Integer" then return v + 0&
    if t = "Float" then return muToLong(v * 1.0)
    if t = "Double" then return muToLong(v)
    if t = "String" or t = "roString"
        li = dlLongFromText(v)
        if li <> invalid then return li
        return muLenientLong(v)
    end if
    if t = "Boolean" then return muLenientLong(v)
    return invalid
end function

function dlLongOr(v as dynamic, def as longinteger) as longinteger
    r = dlFlexLong(v)
    if r = invalid then return def
    return r
end function

' OfflineDeviceItem.group: a string (the title) or an
' object {type,id,title|name,artwork,subtitle} or absent.
' -> {present, type, id, title, artwork} ("" fields absent).
function dlParseGroup(v as dynamic) as object
    out = { present: false, type: "", id: "", title: "", artwork: "" }
    if v = invalid then return out
    t = rkType(v)
    if t = "String" or t = "roString"
        out.present = true
        out.id = v
        out.title = v
        return out
    end if
    if t <> "roAssociativeArray" then return out
    ' parseGroupRef: an object with no id is no group at all.
    if v.id = invalid then return out
    idType = rkType(v.id)
    if idType = "roAssociativeArray" or idType = "roArray" then return out
    out.present = true
    out.type = hmPrimStr(v.type)
    out.id = hmIdStr(v.id)
    title = hmPrimStr(v.title)
    if title = "" then title = hmPrimStr(v.name)
    out.title = title
    art = hmStrOrNull(v.artwork)
    if art <> "" then out.artwork = art
    return out
end function

function dlParseItem(v as dynamic) as object
    out = {
        itemType: "", itemId: "", quality: "original",
        sizeBytes: 0&, state: "downloaded", progress: 0.0,
        title: "", subtitle: "", artwork: "", watched: false,
        positionS: 0.0, durationS: 0.0, kind: "", downloadedAt: "",
        group: dlParseGroup(invalid)
    }
    if rkType(v) <> "roAssociativeArray" then return out
    out.itemType = hmPrimStr(v.item_type)
    out.itemId = hmIdStr(v.item_id)
    q = hmPrimStr(v.quality)
    if q <> "" then out.quality = q
    out.sizeBytes = dlLongOr(v.size_bytes, 0&)
    st = hmPrimStr(v.state)
    if st <> "" then out.state = st
    pr = hmFloatOrInvalid(v.progress)
    if pr <> invalid then out.progress = pr
    out.title = hmStrOrNull(v.title)
    out.subtitle = hmStrOrNull(v.subtitle)
    out.artwork = hmStrOrNull(v.artwork)
    out.watched = hmBoolOrDef(v.watched, false)
    ps = hmFloatOrInvalid(v.position_s)
    if ps <> invalid then out.positionS = ps
    ds = hmFloatOrInvalid(v.duration_s)
    if ds <> invalid then out.durationS = ds
    out.kind = hmStrOrNull(v.kind)
    out.downloadedAt = hmStrOrNull(v.downloaded_at)
    out.group = dlParseGroup(v.group)
    return out
end function

function dlParseRule(v as dynamic) as object
    out = {
        ruleId: "", deviceId: "", type: "", id: "", quality: "original",
        keepNext: -1, deleteWatched: false, follow: false,
        title: "", artwork: ""
    }
    if rkType(v) <> "roAssociativeArray" then return out
    out.ruleId = hmIdStr(v.rule_id)
    out.deviceId = hmPrimStr(v.device_id)
    out.type = hmPrimStr(v.type)
    out.id = hmIdStr(v.id)
    q = hmPrimStr(v.quality)
    if q <> "" then out.quality = q
    kn = hmIntOrInvalid(v.keep_next)
    if kn <> invalid then out.keepNext = int(kn)
    out.deleteWatched = hmBoolOrDef(v.delete_watched, false)
    out.follow = hmBoolOrDef(v.follow, false)
    out.title = hmStrOrNull(v.title)
    out.artwork = hmStrOrNull(v.artwork)
    return out
end function

function dlParseWish(v as dynamic) as object
    out = {
        wishId: "", action: "add", type: "", id: "",
        quality: "original", title: "", subtitle: "", artwork: ""
    }
    if rkType(v) <> "roAssociativeArray" then return out
    out.wishId = hmIdStr(v.wish_id)
    a = hmPrimStr(v.action)
    if a <> "" then out.action = a
    out.type = hmPrimStr(v.type)
    out.id = hmIdStr(v.id)
    q = hmPrimStr(v.quality)
    if q <> "" then out.quality = q
    out.title = hmStrOrNull(v.title)
    out.subtitle = hmStrOrNull(v.subtitle)
    out.artwork = hmStrOrNull(v.artwork)
    return out
end function

function dlParseDevice(v as dynamic) as object
    out = {
        deviceId: "", deviceName: "", platform: "android",
        lastSeen: "", freeBytes: 0&, limitBytes: 0&, usedBytes: 0&,
        wifiOnly: true, items: [], rules: [], wishes: []
    }
    if rkType(v) <> "roAssociativeArray" then return out
    out.deviceId = hmPrimStr(v.device_id)
    out.deviceName = hmPrimStr(v.device_name)
    p = hmPrimStr(v.platform)
    if p <> "" then out.platform = p
    out.lastSeen = hmStrOrNull(v.last_seen)
    out.freeBytes = dlLongOr(v.free_bytes, 0&)
    out.limitBytes = dlLongOr(v.limit_bytes, 0&)
    out.usedBytes = dlLongOr(v.used_bytes, 0&)
    out.wifiOnly = hmBoolOrDef(v.wifi_only, true)
    if rkType(v.items) = "roArray"
        for each it in v.items
            out.items.Push(dlParseItem(it))
        end for
    end if
    if rkType(v.rules) = "roArray"
        for each r in v.rules
            out.rules.Push(dlParseRule(r))
        end for
    end if
    if rkType(v.wishes) = "roArray"
        for each w in v.wishes
            out.wishes.Push(dlParseWish(w))
        end for
    end if
    return out
end function

' OfflineDevicesResponse {devices:[...]} minus the web
' rows (DownloadsScreen's platform != "web" filter).
function dlParseDevices(data as dynamic) as object
    out = []
    if rkType(data) <> "roAssociativeArray" then return out
    if rkType(data.devices) <> "roArray" then return out
    for each d in data.devices
        dev = dlParseDevice(d)
        if dev.platform <> "web" then out.Push(dev)
    end for
    return out
end function

' ------------------------------------------------------------ OfflineFormat

' OfflineFormat.bytes: "0 MB" at/below zero; whole MB/KB
' (min 1) below a GB; one decimal (trimmed) at a GB+.
function dlBytes(n as longinteger) as string
    if n <= 0& then return "0 MB"
    gb = 1073741824.0
    mb = 1048576.0
    kb = 1024.0
    nd = n * 1.0
    if nd >= gb
        v = nd / gb
        if v >= 100.0 then return iplIntStr(int(v)) + " GB"
        s = hmFormatRating1(v)
        if right(s, 2) = ".0" then s = left(s, len(s) - 2)
        return s + " GB"
    end if
    if nd >= mb
        whole = int(nd / mb)
        if whole < 1 then whole = 1
        return iplIntStr(whole) + " MB"
    end if
    wholeK = int(nd / kb)
    if wholeK < 1 then wholeK = 1
    return iplIntStr(wholeK) + " KB"
end function

' OfflineFormat.qualityTag.
function dlQualityTag(quality as string) as string
    if quality = "original" then return "Original"
    if quality = "high" then return "1080p"
    if quality = "phone" then return "720p"
    if quality = "small" then return "480p"
    if quality = "320" or quality = "256" or quality = "128"
        return quality + " kbps"
    end if
    return quality
end function

' OfflineFormat.seenAgo's timestamp read: an ISO instant.
' Android tries Instant.parse, then LocalDateTime.parse of
' the first 19 chars as UTC. The port parses the first 19
' chars ("yyyy-MM-ddTHH:mm:ss") as UTC — the same value for
' the Z-suffixed stamps the server writes. Returns the
' epoch second, or -1 when the text is not that shape.
function dlIsoToEpochSec(s as string) as longinteger
    if len(s) < 19 then return -1&
    if mid(s, 5, 1) <> "-" or mid(s, 8, 1) <> "-" then return -1&
    if mid(s, 11, 1) <> "T" and mid(s, 11, 1) <> " " then return -1&
    if mid(s, 14, 1) <> ":" or mid(s, 17, 1) <> ":" then return -1&
    yTxt = left(s, 4)
    moTxt = mid(s, 6, 2)
    dTxt = mid(s, 9, 2)
    hTxt = mid(s, 12, 2)
    miTxt = mid(s, 15, 2)
    seTxt = mid(s, 18, 2)
    if not hmIsIntText(yTxt) or not hmIsIntText(moTxt) or not hmIsIntText(dTxt) then return -1&
    if not hmIsIntText(hTxt) or not hmIsIntText(miTxt) or not hmIsIntText(seTxt) then return -1&
    y = int(val(yTxt))
    mo = int(val(moTxt))
    d = int(val(dTxt))
    if mo < 1 or mo > 12 or d < 1 or d > 31 then return -1&
    ' Howard Hinnant's days-from-civil.
    yy = y
    if mo <= 2 then yy = yy - 1
    era = yy \ 400
    if yy < 0 and (yy mod 400) <> 0 then era = era - 1
    yoe = yy - era * 400
    mp = mo + 9
    if mo > 2 then mp = mo - 3
    doy = (153 * mp + 2) \ 5 + d - 1
    doe = yoe * 365 + yoe \ 4 - yoe \ 100 + doy
    days = era * 146097 + doe - 719468
    secs = days * 1& * 86400&
    secs = secs + int(val(hTxt)) * 3600& + int(val(miTxt)) * 60& + int(val(seTxt)) * 1&
    return secs
end function

' OfflineFormat.seenAgo(iso, nowMs): coarse relative text;
' the raw stamp when it does not parse.
function dlSeenAgo(iso as string, nowSec as longinteger) as string
    if iso = "" then return ""
    thenSec = dlIsoToEpochSec(iso)
    if thenSec < 0& then return iso
    diff = nowSec - thenSec
    if diff < 0& then diff = 0&
    mins = diff \ 60&
    if mins < 2& then return "just now"
    if mins < 60& then return vxLongToStr(mins) + " min ago"
    hours = mins \ 60&
    if hours < 48& then return vxLongToStr(hours) + " h ago"
    return vxLongToStr(hours \ 24&) + " days ago"
end function

' ------------------------------------------------------------ grouping
' OfflineGrouping: SECTION_ORDER labels are the display
' strings; the shelf keys order the buckets.

function dlSectionOrder() as object
    return ["TV", "Movies", "YouTube", "Music", "Books", "Podcasts", "Home"]
end function

function dlSectionLabel(shelf as string) as string
    if shelf = "TV" then return "TV shows"
    if shelf = "Books" then return "Audiobooks"
    if shelf = "Home" then return "Home videos"
    return shelf
end function

' OfflineGrouping.shelfOf: the bucket an item TYPE falls
' in (episode->TV, audiobook->Books, unknown->Music). The
' type is lowercased first (OfflineQueue.shelfOf).
function dlShelfOf(itemType as string) as string
    t = lcase(itemType)
    if t = "episode" then return "TV"
    if t = "movie" then return "Movies"
    if t = "youtube" then return "YouTube"
    if t = "home" then return "Home"
    if t = "podcast_episode" or t = "podcast" then return "Podcasts"
    if t = "audiobook" then return "Books"
    return "Music"
end function

' OfflineGrouping.kindCount: counts ITEMS.
function dlKindCount(shelf as string, n as integer) as string
    word = "videos"
    if shelf = "TV" or shelf = "Podcasts"
        word = "episodes"
    else if shelf = "Movies"
        word = "movies"
    else if shelf = "Books"
        word = "books"
    else if shelf = "Music"
        word = "songs"
    end if
    if n = 1 then word = left(word, len(word) - 1)
    return iplIntStr(n) + " " + word
end function

' The "type|id" key of an item's group (its own key when
' groupless).
function dlGroupRef(item as object) as string
    g = item.group
    if g.present and g.type <> "" and g.id <> ""
        return g.type + "|" + g.id
    end if
    return item.itemType + "|" + item.itemId
end function

' A season group's display title (RemoteGroupCard): the
' plain title plus " · Season N" (" · Specials" at 0),
' the number taken after the FIRST ':' of the group id.
' The suffix lives only here, at render time — the group
' itself keeps the server's title.
function dlGroupDisplayTitle(g as object) as string
    if g.groupType <> "season" then return g.title
    colon = instr(1, g.groupId, ":")
    if colon = 0 then return g.title
    tail = mid(g.groupId, colon + 1)
    if not hmIsIntText(tail) then return g.title
    n = int(val(tail))
    if n = 0 then return g.title + " · Specials"
    return g.title + " · Season " + iplIntStr(n)
end function

' OfflineText.remoteGroups + the card's ordering: fold by
' group ref (items keep server/encounter order inside a
' group), then bucket by shelf in SECTION_ORDER. Each
' group: {ref, groupType, groupId, title, artwork, items,
' totalBytes, shelf, newestAt}. Sort "az": groups by title
' (case-insensitive) then id. "recent": groups by newest
' downloadedAt desc, then title (case-sensitive).
function dlRemoteGroups(items as object, sort as string) as object
    byRef = {}
    order = []
    for each item in items
        ref = dlGroupRef(item)
        g = byRef[ref]
        if g = invalid
            gTitle = item.title
            gArt = item.artwork
            gType = item.itemType
            gId = item.itemId
            if item.group.present
                if item.group.title <> "" then gTitle = item.group.title
                gArt = item.group.artwork
                if gArt = "" then gArt = item.artwork
                if item.group.type <> "" then gType = item.group.type
                if item.group.id <> "" then gId = item.group.id
            end if
            if gTitle = "" then gTitle = gId
            g = {
                ref: ref, groupType: gType, groupId: gId,
                title: gTitle, artwork: gArt,
                items: [], totalBytes: 0&, shelf: dlShelfOf(item.itemType),
                newestAt: ""
            }
            byRef[ref] = g
            order.Push(ref)
        end if
        g.items.Push(item)
        g.totalBytes = g.totalBytes + item.sizeBytes
        if item.downloadedAt > g.newestAt then g.newestAt = item.downloadedAt
    end for
    groups = []
    for each ref in order
        groups.Push(byRef[ref])
    end for
    if sort = "az"
        groups = dlSortGroupsAz(groups)
    else
        groups = dlSortGroupsRecent(groups)
    end if
    ' bucket into sections, SECTION_ORDER order
    sections = []
    for each shelf in dlSectionOrder()
        bucket = []
        for each g in groups
            if g.shelf = shelf then bucket.Push(g)
        end for
        if bucket.count() > 0
            sections.Push({ shelf: shelf, label: dlSectionLabel(shelf), groups: bucket })
        end if
    end for
    return sections
end function

' Case-sensitive (char-code) string compare, for the
' RECENT sort's title tie-break: BrightScript's own string
' compare is case-insensitive, Kotlin's is not.
' -> -1 / 0 / 1
function dlStrCompareCs(a as string, b as string) as integer
    la = len(a)
    lb = len(b)
    n = la
    if lb < n then n = lb
    for i = 1 to n
        ca = asc(mid(a, i, 1))
        cb = asc(mid(b, i, 1))
        if ca <> cb
            if ca < cb then return -1
            return 1
        end if
    end for
    if la = lb then return 0
    if la < lb then return -1
    return 1
end function

function dlTitleLess(aTitle as string, aId as string, bTitle as string, bId as string) as boolean
    la = lcase(aTitle)
    lb = lcase(bTitle)
    if la <> lb then return la < lb
    return dlStrCompareCs(aId, bId) < 0
end function

function dlSortGroupsAz(groups as object) as object
    out = []
    for each g in groups
        placed = false
        nextOut = []
        for each o in out
            if not placed and dlTitleLess(g.title, g.groupId, o.title, o.groupId)
                nextOut.Push(g)
                placed = true
            end if
            nextOut.Push(o)
        end for
        if not placed then nextOut.Push(g)
        out = nextOut
    end for
    return out
end function

function dlSortGroupsRecent(groups as object) as object
    out = []
    for each g in groups
        placed = false
        nextOut = []
        for each o in out
            comesFirst = false
            if g.newestAt <> o.newestAt
                comesFirst = g.newestAt > o.newestAt
            else
                comesFirst = dlStrCompareCs(g.title, o.title) < 0
            end if
            if not placed and comesFirst
                nextOut.Push(g)
                placed = true
            end if
            nextOut.Push(o)
        end for
        if not placed then nextOut.Push(g)
        out = nextOut
    end for
    return out
end function

' OfflineGrouping.ruleFor(groupType, groupId, rules): a
' season's rule lives on its SHOW (id before the ':').
function dlRuleFor(groupType as string, groupId as string, rules as object) as object
    wantType = groupType
    wantId = groupId
    if groupType = "season"
        wantType = "show"
        colon = instr(1, groupId, ":")
        if colon > 0 then wantId = left(groupId, colon - 1)
    end if
    for each r in rules
        if r.type = wantType and r.id = wantId then return r
    end for
    return invalid
end function

' OfflineText.ruleTag(rule): the "Smart · ..." line.
' "stays in step" is a playlist-only follow; "deletes
' played" is podcast-only wording.
function dlRuleTag(rule as object) as string
    keep = rule.keepNext
    if keep < 0 then keep = 0
    parts = ["Smart"]
    if rule.type = "playlist" and rule.follow
        parts.Push("stays in step")
    else if rule.type = "podcast" and keep > 0
        parts.Push("newest " + iplIntStr(keep))
    else if rule.type <> "playlist" and keep > 0
        parts.Push("next " + iplIntStr(keep) + " unwatched")
    end if
    if rule.deleteWatched and rule.type <> "playlist"
        if rule.type = "podcast"
            parts.Push("deletes played")
        else
            parts.Push("deletes watched")
        end if
    end if
    parts.Push(dlQualityTag(rule.quality))
    return vxJoin(parts, " · ")
end function

' Is a group a "single" (its action row is skipped)?
' RemoteGroupCard: one item, and the GROUP's type is
' "movie", "youtube", or the item's own type.
function dlGroupIsSingle(g as object) as boolean
    if g.items.count() <> 1 then return false
    t = g.groupType
    return t = "movie" or t = "youtube" or t = g.items[0].itemType
end function

' Does the group offer "Smart settings"? (season / show /
' playlist / podcast groups.)
function dlGroupHasSmart(g as object) as boolean
    t = g.groupType
    return t = "season" or t = "show" or t = "playlist" or t = "podcast"
end function

' The item row's state word (RemoteItemRow).
function dlItemStateWord(item as object) as string
    if item.state = "downloaded"
        if item.watched then return "watched"
        return "on the phone"
    end if
    if item.state = "downloading"
        return "downloading " + iplIntStr(int(item.progress * 100)) + "%"
    end if
    if item.state = "queued" then return "waiting"
    return item.state
end function

' The item row's button: Remove once downloaded, Cancel
' otherwise — both post a remove wish.
function dlItemActionLabel(item as object) as string
    if item.state = "downloaded" then return "Remove"
    return "Cancel"
end function

' RemoteDeviceCard's header meta line, one line:
' "<used> of <limit>" (or "<used> used") · "<free> free"
' · "Wi-Fi only" · "seen <ago>".
function dlDeviceMeta(device as object, nowSec as longinteger) as string
    parts = []
    if device.limitBytes > 0&
        parts.Push(dlBytes(device.usedBytes) + " of " + dlBytes(device.limitBytes))
    else
        parts.Push(dlBytes(device.usedBytes) + " used")
    end if
    parts.Push(dlBytes(device.freeBytes) + " free")
    if device.wifiOnly then parts.Push("Wi-Fi only")
    if device.lastSeen <> "" then parts.Push("seen " + dlSeenAgo(device.lastSeen, nowSec))
    return vxJoin(parts, " · ")
end function

' RemoteDeviceCard's storage-bar scale: the limit when
' there is one, else used + free (at least 1).
function dlStorageScale(device as object) as longinteger
    if device.limitBytes > 0& then return device.limitBytes
    s = device.usedBytes + device.freeBytes
    if s < 1& then s = 1&
    return s
end function

' ------------------------------------------------------------ wishes + errors

' serverMessage's field read: the string, or "" when it
' is absent or blank.
function dlNonBlank(v as dynamic) as string
    s = hmStrOrNull(v)
    if s.Trim() = "" then return ""
    return s
end function

' OfflineApiClient.wish body (action add/remove).
function dlWishBody(deviceId as string, action as string, itemType as string, itemId as string, quality as string) as string
    out = "{""device_id"":" + vxEscapeJsonString(deviceId)
    out = out + ",""action"":" + vxEscapeJsonString(action)
    out = out + ",""type"":" + vxEscapeJsonString(itemType)
    out = out + ",""id"":" + vxEscapeJsonString(itemId)
    out = out + ",""quality"":" + vxEscapeJsonString(quality) + "}"
    return out
end function

' OfflineApiClient.serverMessage: the body's message,
' else the body's error (mapped when it is a known code),
' else detail, else the per-code text. Every field read
' goes through the same not-blank gate (a whitespace-only
' value counts as absent).
function dlServerMessage(code as integer, data as dynamic, rawBody as string) as string
    msg = ""
    errText = ""
    detail = ""
    if rkType(data) = "roAssociativeArray"
        msg = dlNonBlank(data.message)
        errText = dlNonBlank(data.error)
        detail = dlNonBlank(data.detail)
    end if
    if msg = "" and rawBody <> ""
        parsed = ParseJSON(rawBody)
        if rkType(parsed) = "roAssociativeArray"
            if msg = "" then msg = dlNonBlank(parsed.message)
            if errText = "" then errText = dlNonBlank(parsed.error)
            if detail = "" then detail = dlNonBlank(parsed.detail)
        end if
    end if
    if msg <> "" then return msg
    if errText <> ""
        mapped = dlServerErrorCodeText(errText)
        if mapped <> "" then return mapped
        return errText
    end if
    if detail <> "" then return detail
    if code = 401 then return "Not signed in. Pick your profile again."
    if code = 403 then return "Downloads are turned off for this profile."
    if code = 404 then return "This isn't on the server any more."
    if code = 409 then return "The server is busy with this one. Try again soon."
    if code = 429 or code = 503 then return "The server is busy. It'll try again."
    return "Server returned HTTP " + iplIntStr(code)
end function

function dlServerErrorCodeText(errText as string) as string
    if errText = "downloads_disabled" then return "Downloads are turned off for this profile."
    if errText = "conversion_off" then return "Only the original can be downloaded: converted copies are off for this profile."
    if errText = "not_allowed" or errText = "restricted" then return "This profile can't play this."
    if errText = "not_found" then return "This isn't on the server any more."
    if errText = "not_your_device" then return "Another device already reports with this id."
    return ""
end function

' The post-wish notes (RemoteDeviceCard / queue callers).
function dlWishDoneNote(deviceName as string) as string
    return "Done. " + deviceName + " changes the next time it's online."
end function

' ------------------------------------------------------------ the Send sheet's plan
' DownloadSheet / OfflinePlan (OfflineModels.kt).

function dlParsePlanItem(v as dynamic) as object
    out = {
        itemType: "", itemId: "", title: "", subtitle: "", artwork: "",
        sizeBytes: 0&, durationS: 0.0, onDevice: false, deviceState: "",
        watched: false, positionS: 0.0
    }
    if rkType(v) <> "roAssociativeArray" then return out
    out.itemType = hmPrimStr(v.item_type)
    out.itemId = hmIdStr(v.item_id)
    out.title = hmPrimStr(v.title)
    out.subtitle = hmStrOrNull(v.subtitle)
    out.artwork = hmStrOrNull(v.artwork)
    out.sizeBytes = dlLongOr(v.size_bytes, 0&)
    ds = hmFloatOrInvalid(v.duration_s)
    if ds <> invalid then out.durationS = ds
    out.onDevice = hmBoolOrDef(v.on_device, false)
    out.deviceState = hmStrOrNull(v.device_state)
    out.watched = hmBoolOrDef(v.watched, false)
    ps = hmFloatOrInvalid(v.position_s)
    if ps <> invalid then out.positionS = ps
    return out
end function

' OfflineQuality: an OBJECT {id, label, sub, total_bytes,
' per_item_bytes} — the byte figures live on the quality,
' not on the plan or its items.
function dlParseQuality(v as dynamic) as object
    out = { id: "", label: "", sub: "", totalBytes: 0&, perItemBytes: {} }
    if rkType(v) <> "roAssociativeArray" then return out
    out.id = hmPrimStr(v.id)
    out.label = hmStrOrNull(v.label)
    out.sub = hmStrOrNull(v.sub)
    out.totalBytes = dlLongOr(v.total_bytes, 0&)
    if rkType(v.per_item_bytes) = "roAssociativeArray"
        for each k in v.per_item_bytes
            out.perItemBytes[k] = dlLongOr(v.per_item_bytes[k], 0&)
        end for
    end if
    return out
end function

function dlParsePlan(data as dynamic) as object
    out = {
        present: false, kind: "", title: "", subtitle: "", artwork: "",
        items: [], qualities: [], conversionOff: false,
        rule: invalid, freeBytes: 0&, limitBytes: 0&
    }
    if rkType(data) <> "roAssociativeArray" then return out
    out.present = true
    out.kind = hmPrimStr(data.kind)
    out.title = hmPrimStr(data.title)
    out.subtitle = hmStrOrNull(data.subtitle)
    out.artwork = hmStrOrNull(data.artwork)
    if rkType(data.items) = "roArray"
        for each it in data.items
            out.items.Push(dlParsePlanItem(it))
        end for
    end if
    if rkType(data.qualities) = "roArray"
        for each q in data.qualities
            out.qualities.Push(dlParseQuality(q))
        end for
    end if
    out.conversionOff = hmBoolOrDef(data.conversion_off, false)
    if rkType(data.rule) = "roAssociativeArray"
        out.rule = dlParseRule(data.rule)
    end if
    out.freeBytes = dlLongOr(data.free_bytes, 0&)
    out.limitBytes = dlLongOr(data.limit_bytes, 0&)
    return out
end function

' OfflineModels.offlineKey(type, id).
function dlOfflineKey(itemType as string, itemId as string) as string
    return lcase(itemType) + ":" + itemId
end function

' DownloadSheet's missing set (remote): not on the device
' and no device state at all.
function dlPlanMissing(plan as object) as object
    out = []
    for each item in plan.items
        if not item.onDevice and item.deviceState = ""
            out.Push(item)
        end if
    end for
    return out
end function

' The offered quality with this id, or invalid.
function dlPlanQuality(plan as object, qualityId as string) as object
    for each q in plan.qualities
        if q.id = qualityId then return q
    end for
    return invalid
end function

' DownloadSheet.bytesFor(quality): the quality's per-item
' byte map summed over the missing set (an item missing
' from the map counts its own size at "original", else
' 0); an empty map falls back to the quality's total
' only when EVERYTHING is missing.
function dlPlanBytesFor(plan as object, qualityId as string, missing as object) as longinteger
    q = dlPlanQuality(plan, qualityId)
    if q = invalid then return 0&
    if missing.count() = 0 then return 0&
    if q.perItemBytes.count() = 0
        if missing.count() = plan.items.count() then return q.totalBytes
        return 0&
    end if
    total = 0&
    for each item in missing
        key = dlOfflineKey(item.itemType, item.itemId)
        b = q.perItemBytes[key]
        if b <> invalid
            total = total + b
        else if qualityId = "original"
            total = total + item.sizeBytes
        end if
    end for
    return total
end function

' OfflineStorage.check: the room a send has (the cap's
' room and the disk's, 512 MB reserve held back). The
' verdict tests needed <= room FIRST, so an over-limit
' device that needs nothing still FITS; OVER_LIMIT only
' when the CAP alone cannot hold the need (the cap
' remainder is NOT clamped for that test).
' -> {fits, overLimit, room}
function dlFitCheck(needBytes as longinteger, usedBytes as longinteger, limitBytes as longinteger, freeBytes as longinteger) as object
    reserve = 512& * 1024& * 1024&
    diskRoom = freeBytes - reserve
    if diskRoom < 0& then diskRoom = 0&
    room = diskRoom
    if limitBytes > 0&
        capRoom = limitBytes - usedBytes
        if capRoom < 0& then capRoom = 0&
        if capRoom < room then room = capRoom
    end if
    fits = needBytes <= room
    overLimit = false
    if not fits and limitBytes > 0& and needBytes > (limitBytes - usedBytes) then overLimit = true
    return { fits: fits, overLimit: overLimit, room: room }
end function

' DownloadSheet's fit line (remote wording: "its" /
' "the phone").
function dlFitLine(fit as object, needBytes as longinteger, limitBytes as longinteger) as string
    if fit.fits
        if limitBytes > 0&
            return "Fits: " + dlBytes(fit.room) + " free under its " + dlBytes(limitBytes) + " limit"
        end if
        return "Fits: " + dlBytes(fit.room) + " free on the phone"
    end if
    if fit.overLimit
        return "Needs " + dlBytes(needBytes) + ", only " + dlBytes(fit.room) + " left under the " + dlBytes(limitBytes) + " limit. Pick a smaller quality, free up space or raise the limit."
    end if
    return "Needs " + dlBytes(needBytes) + ", only " + dlBytes(fit.room) + " free on the phone."
end function

' The sheet's default quality (DownloadSheet's plan
' landing): the existing rule's quality when offered,
' else the remembered pick when offered, else "phone"
' for video when offered, else the first offered id,
' else "".
function dlDefaultQuality(plan as object, existingRule as object, remembered as string) as string
    if existingRule <> invalid and existingRule.quality <> ""
        if dlPlanQuality(plan, existingRule.quality) <> invalid then return existingRule.quality
    end if
    if remembered <> ""
        if dlPlanQuality(plan, remembered) <> invalid then return remembered
    end if
    if plan.kind = "video"
        if dlPlanQuality(plan, "phone") <> invalid then return "phone"
    end if
    if plan.qualities.count() > 0 then return plan.qualities[0].id
    return ""
end function

' OfflineText.groupNoun(type, count, video).
function dlGroupNoun(targetType as string, count as integer, video as boolean) as string
    word = ""
    if targetType = "home_album" or targetType = "home"
        word = "video"
    else if targetType = "season" or targetType = "show" or (video and targetType <> "movie")
        word = "episode"
    else if targetType = "podcast"
        word = "episode"
    else if targetType = "audiobook"
        word = "part"
    else if video
        word = "video"
    else
        word = "song"
    end if
    if count = 1 then return word
    return word + "s"
end function

' The smart-rule target type for a sheet target.
function dlRuleTypeFor(targetType as string) as string
    if targetType = "season" or targetType = "show" then return "show"
    if targetType = "playlist" then return "playlist"
    if targetType = "podcast" then return "podcast"
    return ""
end function

' The smart-rule target id (a season's rule lives on its
' show: the id before the ':').
function dlRuleIdFor(targetType as string, targetId as string) as string
    if targetType = "season"
        colon = instr(1, targetId, ":")
        if colon > 0 then return left(targetId, colon - 1)
    end if
    return targetId
end function

' OfflineApiClient.saveRule body: keep_next is always
' sent (0 = a delete-watched-only rule).
function dlRuleBody(deviceId as string, ruleType as string, ruleId as string, quality as string, keepNext as integer, deleteWatched as boolean, follow as boolean) as string
    out = "{""device_id"":" + vxEscapeJsonString(deviceId)
    out = out + ",""type"":" + vxEscapeJsonString(ruleType)
    out = out + ",""id"":" + vxEscapeJsonString(ruleId)
    out = out + ",""quality"":" + vxEscapeJsonString(quality)
    out = out + ",""keep_next"":" + iplIntStr(keepNext)
    out = out + ",""delete_watched"":" + dlBoolJson(deleteWatched)
    out = out + ",""follow"":" + dlBoolJson(follow) + "}"
    return out
end function

function dlBoolJson(b as boolean) as string
    if b then return "true"
    return "false"
end function

' DownloadSheet.sheetHeading(type, send = true). There
' is no youtube case (it falls through to "this");
' home_album reads "an album".
function dlSheetHeading(targetType as string, send as boolean) as string
    noun = "this"
    if targetType = "season" then noun = "a season"
    if targetType = "show" then noun = "a show"
    if targetType = "album" or targetType = "home_album" then noun = "an album"
    if targetType = "artist" then noun = "an artist"
    if targetType = "playlist" then noun = "a playlist"
    if targetType = "podcast" then noun = "a podcast"
    if targetType = "audiobook" then noun = "an audiobook"
    if targetType = "movie" then noun = "a movie"
    if targetType = "episode" then noun = "an episode"
    if targetType = "track" then noun = "a song"
    if targetType = "home" then noun = "a video"
    if send then return "Send " + noun + " to a phone"
    return "Download " + noun
end function

' The sheet's done line.
function dlSheetDoneNote(deviceName as string) as string
    return "Sent to " + deviceName + ". It downloads the next time it's online."
end function

' DownloadSheet's existingRule: the plan's rule when the
' server sent one OF THE RULE'S TYPE, else the target
' device's own rule list matched by type + rule id.
function dlSheetExistingRule(plan as object, ruleType as string, ruleId as string, deviceRules as object) as object
    if plan <> invalid and plan.rule <> invalid and plan.rule.type = ruleType
        return plan.rule
    end if
    if deviceRules <> invalid
        for each r in deviceRules
            if r.type = ruleType and r.id = ruleId then return r
        end for
    end if
    return invalid
end function

' A rule's keep_next as the sheet compares it: an absent
' keep_next (the parse's -1) reads as 0.
function dlRuleKeep(rule as object) as integer
    if rule = invalid then return 0
    if rule.keepNext < 0 then return 0
    return rule.keepNext
end function

' DownloadSheet's ruleWanted: a show/podcast rule is
' wanted when it keeps next ones coming or deletes
' watched ones; a playlist rule when it follows.
function dlRuleWanted(ruleType as string, keepOn as boolean, deleteWatched as boolean, follow as boolean) as boolean
    if ruleType = "show" or ruleType = "podcast" then return keepOn or deleteWatched
    if ruleType = "playlist" then return follow
    return false
end function

' DownloadSheet's ruleChanged: the toggles against the
' existing rule (keep compared with keep-off as 0).
function dlRuleChanged(existingRule as object, ruleType as string, ruleWanted as boolean, quality as string, keepOn as boolean, keepNext as integer, deleteWatched as boolean, follow as boolean) as boolean
    if ruleType = "" then return false
    if existingRule = invalid then return ruleWanted
    if not ruleWanted then return true
    if existingRule.quality <> quality then return true
    wantKeep = 0
    if keepOn then wantKeep = keepNext
    if dlRuleKeep(existingRule) <> wantKeep then return true
    if existingRule.deleteWatched <> deleteWatched then return true
    if existingRule.follow <> follow then return true
    return false
end function

' The sheet header's count line (only for multi-item
' plans): "N <noun>", plus " · M not downloaded" when
' some but not all are missing, or " · all on the
' phone" when none are.
function dlSheetHeaderSub(plan as object, targetType as string, missingCount as integer, video as boolean) as string
    n = plan.items.count()
    if n <= 1 then return ""
    out = iplIntStr(n) + " " + dlGroupNoun(targetType, n, video)
    if missingCount >= 1 and missingCount < n
        out = out + " · " + iplIntStr(missingCount) + " not downloaded"
    else if missingCount = 0
        out = out + " · all on the phone"
    end if
    return out
end function

' The sheet's fit inputs (remote): the plan's limit/free
' win when positive, else the device row's; used is the
' device row's used bytes.
' -> {used, limit, free}
function dlFitInputs(plan as object, device as object) as object
    used = 0&
    limit = 0&
    freeB = 0&
    if device <> invalid
        used = device.usedBytes
        limit = device.limitBytes
        freeB = device.freeBytes
    end if
    if plan <> invalid
        if plan.limitBytes > 0& then limit = plan.limitBytes
        if plan.freeBytes > 0& then freeB = plan.freeBytes
    end if
    return { used: used, limit: limit, free: freeB }
end function

' ------------------------------------------------------------ admin overview
' AdminUsersOverview / AdminUserSummary / PlayerDownloadRow
' (PlayerApiClient.kt's admin region; study §3).

function dlParseAdminUser(v as dynamic) as object
    out = {
        id: 0, name: "", isAdmin: false, avatarColor: "",
        allowDownloads: true, maxItems: 0, activeDownloads: 0,
        removedDownloads: 0, activeBytes: 0&, activeDevices: 0,
        lastDownloadAt: ""
    }
    if rkType(v) <> "roAssociativeArray" then return out
    out.id = hmIntOrDef(v.id, 0)
    out.name = hmPrimStr(v.name)
    out.isAdmin = hmBoolOrDef(v.is_admin, false)
    out.avatarColor = hmStrOrNull(v.avatar_color)
    out.allowDownloads = hmBoolOrDef(v.allow_downloads, true)
    out.maxItems = hmIntOrDef(v.max_items, 0)
    out.activeDownloads = hmIntOrDef(v.active_downloads, 0)
    out.removedDownloads = hmIntOrDef(v.removed_downloads, 0)
    out.activeBytes = dlLongOr(v.active_bytes, 0&)
    out.activeDevices = hmIntOrDef(v.active_devices, 0)
    out.lastDownloadAt = hmStrOrNull(v.last_download_at)
    return out
end function

function dlParseAdminDownload(v as dynamic) as object
    out = {
        id: 0&, profileId: 0, profileName: "", deviceId: "",
        deviceName: "", itemType: "", itemId: "", title: "",
        subtitle: "", artwork: "", quality: "", sizeBytes: 0&,
        status: "downloaded", downloadedAt: "", removedAt: ""
    }
    if rkType(v) <> "roAssociativeArray" then return out
    out.id = dlLongOr(v.id, 0&)
    out.profileId = hmIntOrDef(v.profile_id, 0)
    out.profileName = hmStrOrNull(v.profile_name)
    out.deviceId = hmPrimStr(v.device_id)
    out.deviceName = hmPrimStr(v.device_name)
    out.itemType = hmPrimStr(v.item_type)
    out.itemId = hmIdStr(v.item_id)
    out.title = hmPrimStr(v.title)
    out.subtitle = hmStrOrNull(v.subtitle)
    out.artwork = hmStrOrNull(v.artwork)
    out.quality = hmPrimStr(v.quality)
    out.sizeBytes = dlLongOr(v.size_bytes, 0&)
    st = hmPrimStr(v.status)
    if st <> "" then out.status = st
    out.downloadedAt = hmPrimStr(v.downloaded_at)
    out.removedAt = hmStrOrNull(v.removed_at)
    return out
end function

function dlParseAdminOverview(data as dynamic) as object
    out = {
        present: false, users: [], downloads: [],
        totalActive: 0, totalRemoved: 0, totalBytes: 0&
    }
    if rkType(data) <> "roAssociativeArray" then return out
    out.present = true
    if rkType(data.users) = "roArray"
        for each u in data.users
            out.users.Push(dlParseAdminUser(u))
        end for
    end if
    if rkType(data.downloads) = "roArray"
        for each d in data.downloads
            out.downloads.Push(dlParseAdminDownload(d))
        end for
    end if
    if rkType(data.totals) = "roAssociativeArray"
        out.totalActive = hmIntOrDef(data.totals.active_downloads, 0)
        out.totalRemoved = hmIntOrDef(data.totals.removed_downloads, 0)
        out.totalBytes = dlLongOr(data.totals.active_bytes, 0&)
    end if
    return out
end function

' AdminUsersScreen's formatDownloadBytes: "—" at zero
' (the StatCard's Storage value), else OfflineFormat.bytes.
function dlAdminBytes(n as longinteger) as string
    if n <= 0& then return "—"
    return dlBytes(n)
end function

' The admin profile row's meta line: "on device" is the
' screen's fixed wording (no plural), and the byte count
' goes through formatDownloadBytes ("—" at zero).
function dlAdminUserMeta(u as object) as string
    out = iplIntStr(u.activeDownloads) + " on device"
    out = out + " · " + dlAdminBytes(u.activeBytes)
    out = out + " · " + iplIntStr(u.removedDownloads) + " removed"
    return out
end function

' The admin download row's title + meta lines.
function dlAdminDownloadTitle(d as object) as string
    return d.title + " (" + ucase(d.itemType) + ")"
end function

function dlAdminDownloadMeta(d as object) as string
    who = d.profileName
    if who = "" then who = "User " + iplIntStr(d.profileId)
    return who + " · " + d.deviceName + " · " + dlAdminBytes(d.sizeBytes)
end function

' The setAdminUserDownloadPerm body: the screen's call
' site passes only the profile id and the new allow
' value, so max_items goes out as the client's default
' 0.
function dlAdminPermBody(allow as boolean) as string
    return "{""allow_downloads"":" + dlBoolJson(allow) + ",""max_items"":0}"
end function
