' utilitylogic.brs — the utility pages' pure logic: the
' Live Guide, Calendar, Watchlist, Watching Now,
' Notifications and Your Ratings screens in one file, in
' the homelogic / videologic / listeninglogic grain.
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of the Android code at main
' dece11dcae117ae8aa5eea50adb793068583615a (0.8.4):
'   app/player/GuideScreen.kt (the guide: channel build,
'     scheduleVideoPrograms / scheduleMusicBlocks, the
'     FNV-1a / mulberry32 seeded math, spec pools, lineup,
'     filtering) + core/player PlayerModels.kt guide DTOs
'     + GuideClock.kt
'   app/player/CalendarScreen.kt + TvCinemaCalendar.kt
'     (entries, filters, acq states, TV card model, the
'     request gating) + PlayerModels.kt calendar DTOs
'   app/player/GuideWatchlistWatchingScreens.kt
'     (WatchlistScreen) + PlayerModels.kt WatchlistItem
'   app/player/WatchPartyAndWatchingScreen.kt +
'     TvWatchingNow.kt (WatchingNowText) + PlayerModels.kt
'     presence / party / together DTOs + PlayerLinks.kt
'     watchingDetails
'   core/player/PlayerNotifications.kt (the hand-written
'     feed parser, kind labels, NotificationTime) +
'     app/player/NotificationRoutes.kt (destinationFor)
'   app/player/YourRatingsScreen.kt + core/player
'     RatingsModels.kt / RatingsLogic.kt (RateLinks) +
'     Social.kt ageOf
' Studies: docs/pages/guide.md, calendar.md, watchlist.md,
' watching-now.md, notifications.md, your-ratings.md (the
' CODE governs over the studies).
'
' DIVERGENCE (guide clock): GuideClock counts guide days
' on the server's named time zone when the device knows
' the name. BrightScript has no IANA zone database, so
' utGuideDayStartMs counts days on the server's fixed
' offset_minutes when the catalogue's clock carries one,
' and on the device-local zone otherwise (offset 0 =
' "use local"). A named zone whose offset differs from
' the server's current offset (a DST edge) can shift a
' guide day boundary; flagged in guide.md §10, not solved.
' DIVERGENCE (FNV-1a): hashSeed32 runs over UTF-16 code
' units; utFnv1a runs over BrightScript character codes
' (asc()). Identical for ASCII text — channel ids, day
' keys and slugs are ASCII in practice; a title-derived
' show key with non-ASCII characters could hash
' differently. Noted at utFnv1a.

' ------------------------------------------------- uint32

function utU32(x as longinteger) as longinteger
    ' Unsigned 32-bit values ride as LongIntegers (the
    ' desktop harness's int()/float path loses precision
    ' above 2^24, so the whole seeded layer stays in
    ' LongInteger arithmetic, where \ and mod are exact).
    y = x mod 4294967296&
    if y < 0 then y = y + 4294967296&
    return y
end function

function utXor32(a as longinteger, b as longinteger) as longinteger
    ' native bitwise on the device: the per-byte software xor below
    ' made the guide's commercial scheduling grind for minutes on one
    ' core (Dec 11 2026). Checked bit for bit on the TV for 32-bit
    ' edge values. The desktop harness can't NOT a LongInteger, so
    ' its tests set m.utSoftBits and keep the software path.
    if m.utSoftBits = invalid then return (a or b) and (not (a and b))
    out = 0&
    mul = 1&
    x = a
    y = b
    for i = 0 to 3
        xb = int(x mod 256&)
        yb = int(y mod 256&)
        out = out + cxXor8(xb, yb) * mul
        x = x \ 256&
        y = y \ 256&
        mul = mul * 256&
    end for
    return out
end function

function utAnd32(a as longinteger, b as longinteger) as longinteger
    ' and/or derived arithmetically:
    ' a + b = (a xor b) + 2 * (a and b).
    if m.utSoftBits = invalid then return a and b
    return (a + b - utXor32(a, b)) \ 2&
end function

function utOr32(a as longinteger, b as longinteger) as longinteger
    if m.utSoftBits = invalid then return a or b
    return utXor32(a, b) + utAnd32(a, b)
end function

function utPow2L(n as integer) as longinteger
    ' a table, not a loop: mulberry32 shifts three times per draw
    ' and the guide draws hundreds of thousands of times
    if m.utPow2Tab = invalid
        pows = []
        v = 1&
        for i = 0 to 62
            pows.Push(v)
            v = v * 2&
        end for
        m.utPow2Tab = pows
    end if
    if n >= 0 and n <= 62 then return m.utPow2Tab[n]
    r = 1&
    for i = 1 to n
        r = r * 2&
    end for
    return r
end function

function utShr32(a as longinteger, n as integer) as longinteger
    ' logical shift right on the unsigned value
    return a \ utPow2L(n)
end function

function utMul32(a as longinteger, b as longinteger) as longinteger
    ' (a * b) mod 2^32 via 16-bit limbs; every intermediate
    ' stays below 2^48, exact in a LongInteger.
    aLo = a mod 65536&
    aHi = a \ 65536&
    bLo = b mod 65536&
    bHi = b \ 65536&
    lo = aLo * bLo
    mid = (aLo * bHi + aHi * bLo) mod 65536&
    return utU32(lo + mid * 65536&)
end function

' --------------------------------------------- FNV/mulberry

function utFnv1a(text as string) as longinteger
    ' hashSeed32 (GuideScreen.kt:388): 32-bit FNV-1a over
    ' UTF-16 code units. DIVERGENCE: BrightScript asc()
    ' gives the character's code point; identical to the
    ' UTF-16 unit for the BMP's ASCII range the seeds use.
    h = 2166136261&
    if m.utSoftBits = invalid
        ' native xor + inlined mul32 (hashed once per commercial
        ' break and per channel-day: hot in the guide build)
        for i = 1 to len(text)
            c = asc(mid(text, i, 1)) * 1&
            x = (h or c) and (not (h and c))
            ' x < 2^32 and the prime < 2^25: the product fits a LongInteger
            h = (x * 16777619&) mod 4294967296&
        end for
        return h
    end if
    for i = 1 to len(text)
        h = utMul32(utXor32(h, asc(mid(text, i, 1)) * 1&), 16777619&)
    end for
    return h
end function

function utMbState(seed as longinteger) as object
    return { a: utU32(seed) }
end function

function utMbNext(st as object) as double
    ' mulberry32 (GuideScreen.kt:397), bit-for-bit.
    if m.utSoftBits = invalid then return utMbNextNative(st)
    st.a = utU32(st.a + 1831565813&)
    t = st.a
    t = utMul32(utXor32(t, utShr32(t, 15)), utOr32(t, 1&))
    inner = utMul32(utXor32(t, utShr32(t, 7)), utOr32(t, 61&))
    t = utXor32(t, utU32(t + inner))
    return utXor32(t, utShr32(t, 14)) * 1.0# / 4294967296.0#
end function

' mulberry32 inlined with native bitwise ops: the guide draws
' hundreds of thousands of times, and ~15 helper calls per draw
' were most of its build time on the TV (Dec 11 2026). Same
' values as the helper path (the harness runs that one; it
' can't NOT a LongInteger).
function utMbNextNative(st as object) as double
    a = (st.a + 1831565813&) mod 4294967296&
    st.a = a
    t = a
    ' t = mul32(t xor (t >> 15), t or 1)
    s = t \ 32768&
    x = (t or s) and (not (t and s))
    y = t or 1&
    ' mul32 in two products (each under 2^48), not three
    t = (x * (y mod 65536&) + ((x * (y \ 65536&)) mod 65536&) * 65536&) mod 4294967296&
    ' inner = mul32(t xor (t >> 7), t or 61)
    s = t \ 128&
    x = (t or s) and (not (t and s))
    y = t or 61&
    inner = (x * (y mod 65536&) + ((x * (y \ 65536&)) mod 65536&) * 65536&) mod 4294967296&
    ' t = t xor (t + inner)
    s = (t + inner) mod 4294967296&
    t = (t or s) and (not (t and s))
    ' (t xor (t >> 14)) / 2^32
    s = t \ 16384&
    return ((t or s) and (not (t and s))) * 1.0# / 4294967296.0#
end function

function utSeededShuffle(items as object, seed as longinteger) as object
    ' seededShuffle32: Fisher-Yates from the last index.
    out = []
    for each it in items
        out.Push(it)
    end for
    if out.Count() <= 1 then return out
    st = utMbState(seed)
    for i = out.Count() - 1 to 1 step -1
        j = int(utMbNext(st) * (i + 1))
        if j < 0 then j = 0
        if j > i then j = i
        tmp = out[i]
        out[i] = out[j]
        out[j] = tmp
    end for
    return out
end function

' A seeded drawer (makeSeededDrawer): lazy forward
' Fisher-Yates with laps. State rides in an AA because
' BrightScript has no closures.
function utDrawerNew(pool as object, seed as longinteger, salt as longinteger) as object
    return {
        pool: pool,
        seed: seed,
        salt: salt,
        lap: 0,
        rand: utMbState(utU32(seed + salt)),
        swapped: {},
        i: 0
    }
end function

function utDrawerNext(d as object) as dynamic
    n = d.pool.Count()
    if n = 0 then return invalid
    if d.i >= n
        d.lap = d.lap + 1
        d.rand = utMbState(utU32(d.seed + d.salt + d.lap * 1&))
        d.swapped = {}
        d.i = 0
    end if
    span = n - d.i
    j = d.i + int(utMbNext(d.rand) * span)
    if j < d.i then j = d.i
    if j > n - 1 then j = n - 1
    keyJ = iplIntStr(j)
    keyI = iplIntStr(d.i)
    atJ = j
    if d.swapped.DoesExist(keyJ) then atJ = d.swapped[keyJ]
    atI = d.i
    if d.swapped.DoesExist(keyI) then atI = d.swapped[keyI]
    d.swapped[keyJ] = atI
    d.i = d.i + 1
    return d.pool[atJ]
end function

' --------------------------------------------- guide time

' The guide-day containing epochMs, on the guide clock:
' offsetMin = the server clock's offset_minutes when the
' catalogue carried one, else 0 meaning device-local.
function utGuideDayStartMs(epochMs as longinteger, offsetMin as dynamic) as longinteger
    if offsetMin = invalid
        dt = utDateTimeFromEpochSec(epochMs \ 1000&)
        dt.ToLocalTime()
        elapsed = ((dt.GetHours() * 60 + dt.GetMinutes()) * 60 + dt.GetSeconds()) * 1000&
        return epochMs - elapsed - (epochMs mod 1000&)
    end if
    shifted = epochMs + offsetMin * 60000&
    days = lnFloorDiv(shifted, 86400000&)
    return days * 86400000& - offsetMin * 60000&
end function

function utGuideDayKey(dayStartMs as longinteger, offsetMin as dynamic) as string
    ' dayKeyIso: the guide-clock calendar date of the day
    ' start, zero-padded yyyy-MM-dd.
    if offsetMin = invalid
        dt = utDateTimeFromEpochSec(dayStartMs \ 1000&)
        dt.ToLocalTime()
        return utIsoOf(dt.GetYear(), dt.GetMonth(), dt.GetDayOfMonth())
    end if
    shifted = dayStartMs + offsetMin * 60000&
    days = lnFloorDiv(shifted, 86400000&)
    c = lnCivilFromDays(days)
    return utIsoOf(c.y, c.m, c.d)
end function

function utDateTimeFromEpochSec(sec as longinteger) as object
    ' roDateTime has no from-epoch call in the desktop
    ' harness, so the instant is built through its ISO
    ' string form (civil math, UTC) — the same value on
    ' device.
    days = lnFloorDiv(sec, 86400&)
    remSec = sec - days * 86400&
    c = lnCivilFromDays(days)
    hh = int(remSec \ 3600&)
    mm = int((remSec mod 3600&) \ 60&)
    ss = int(remSec mod 60&)
    iso = utIsoOf(c.y, c.m, c.d) + "T" + utPad2(hh) + ":" + utPad2(mm) + ":" + utPad2(ss) + "Z"
    dt = CreateObject("roDateTime")
    dt.fromISO8601String(iso)
    return dt
end function

function utPad2(n as integer) as string
    if n < 10 then return "0" + iplIntStr(n)
    return iplIntStr(n)
end function

function utIsoOf(y as integer, mo as integer, d as integer) as string
    ys = iplIntStr(y)
    while len(ys) < 4
        ys = "0" + ys
    end while
    ms = iplIntStr(mo)
    if mo < 10 then ms = "0" + ms
    ds = iplIntStr(d)
    if d < 10 then ds = "0" + ds
    return ys + "-" + ms + "-" + ds
end function

function utGuideNextDayMs(dayStartMs as longinteger, offsetMin as dynamic) as longinteger
    ' startOfLocalDayMs(dayStart + 36h), the scheduler's
    ' next-midnight step (DST-safe on Android; on the
    ' fixed-offset / local paths here it is +24h exactly
    ' unless a local DST change intervenes).
    return utGuideDayStartMs(dayStartMs + 36& * 3600000&, offsetMin)
end function

function utGuideWindowStartSec(nowSec as longinteger, offsetHours as integer) as longinteger
    ' guideWindowStartSec + the screen's browse offset:
    ' the half-hour boundary at or before 30 minutes ago.
    base = ((nowSec - 1800&) \ 1800&) * 1800&
    return base + offsetHours * 3600&
end function

function utGuideWindowEndSec(windowStartSec as longinteger) as longinteger
    ' the guide window is 240 minutes (GuideScreen's
    ' windowMinutes = 240; GuidePreload's we = ws +
    ' 240 * 60), for the build and the live EPG alike.
    return windowStartSec + 14400&
end function

' the guide's left gutter: PlayerShell pads every TV
' page's content by tvContentStartPadding (68dp) while
' the sidebar rail is shown, so the collapsed pill
' (46dp wide at a 12dp start margin) floats in reserved
' space and never covers content — the guide's pinned
' channel column included. A hidden rail reserves
' nothing. 68dp at the house x2 scale = 136px.
function utGuideGutter(railHidden as boolean) as integer
    if railHidden then return 0
    return 136
end function

' ------------------------------------------------------------ guide delivery
' The warm-cache / fetch-wave / publish-chunk decisions
' behind GuidePreload (GuideScreen.kt, Android main
' ee39d5e6): the screen and the build task hold the
' state; these pure functions hold the rules so the
' harness can pin them.

function utGuideFreshSec() as longinteger
    ' GuidePreload.FRESH_SEC: after this long the last
    ' fetch is asked again.
    return 600&
end function

function utGuideCacheFresh(sourcesAtSec as longinteger, builtAtSec as longinteger, builtCount as integer, cacheBase as string, base as string, atSec as longinteger) as boolean
    ' GuideWarmCache.isFresh + the screen's paint rule: a
    ' COMPLETED build of THIS server's sources, younger
    ' than FRESH_SEC, paints as-is, no fetch. The built
    ' stamp is the completion witness: the sources stamp
    ' lands when a fetch cycle settles, BEFORE its build
    ' runs, so a lineup whose build was cut short (or
    ' never ran) has builtAtSec < sourcesAtSec and must
    ' never be adopted as fresh — the next visit rebuilds
    ' instead of painting a partial as the whole guide.
    if cacheBase = "" or cacheBase <> base then return false
    if sourcesAtSec <= 0& then return false
    if builtAtSec < sourcesAtSec then return false
    if builtCount <= 0 then return false
    return (atSec - sourcesAtSec) < utGuideFreshSec()
end function

function utGuideIsLoadTag(tag as string) as boolean
    ' the tags one guide load cycle fires (the store
    ' fetches in startLoads + the playlist details the
    ' gplaylists answer fans out). Session tags (gtune,
    ' gfavput, gmake) are not load tags.
    if tag = "gcat" or tag = "gprem" or tag = "gsaved" or tag = "glineup" or tag = "gfav" or tag = "gcoll" or tag = "gcomm" then return true
    if tag = "gmusic" or tag = "gsongs" or tag = "gplaylists" or tag = "glive" or tag = "gliveepg" then return true
    if left(tag, 9) = "gpldetail" then return true
    return false
end function

function utGuideTagWave(tag as string) as integer
    ' GuidePreload.fetch's split: the quick reads (catalog,
    ' saved channels, lineup, favorites, collections,
    ' commercials, premieres) settle build #1; the slow
    ' ones (music channels — 13 s the first time after a
    ' server restart — songs, playlist details, live TV)
    ' join in build #2.
    if tag = "gmusic" or tag = "gsongs" or tag = "gplaylists" or tag = "glive" or tag = "gliveepg" then return 2
    if left(tag, 9) = "gpldetail" then return 2
    return 1
end function

function utGuideWaveSettled(pending as object, wave as integer) as boolean
    ' every tag of the wave has answered (answered tags
    ' leave the pending set; a tag never fired this
    ' cycle is not in it either — the wave's tags all
    ' fire up front, so an empty intersection once the
    ' first settles means the wave is done).
    for each k in pending
        if utGuideIsLoadTag(k) and utGuideTagWave(k) = wave then return false
    end for
    return true
end function

function utGuideWaveOutstanding(pending as object, wave as integer) as boolean
    return not utGuideWaveSettled(pending, wave)
end function

function utGuideChunkDue(doneCount as integer, publishedCount as integer, total as integer) as boolean
    ' runGuideBuild's publish points: the first screenful
    ' once 8 channels are scheduled, then every 24 more,
    ' and the remainder with the last one — the screen
    ' fills in while the rest schedule, and every channel
    ' crosses task -> screen exactly once.
    if doneCount <= 0 or total <= 0 then return false
    if doneCount >= total then return true
    if publishedCount = 0 and doneCount >= 8 then return true
    if doneCount - publishedCount >= 24 then return true
    return false
end function

function utResolveServerPath(base as string, path as string) as string
    ' PlayerApiClient.resolveServerPath: an absolute
    ' http(s) URL passes untouched; anything else joins
    ' the base with exactly one slash.
    if path = "" then return base + "/"
    low = lcase(path)
    if left(low, 7) = "http://" or left(low, 8) = "https://" then return path
    if left(path, 1) = "/" then return base + path
    return base + "/" + path
end function

' --------------------------------------------- guide DTOs

' The catalogue's clock block: {tz, offset_minutes} read
' manually by fetchGuideCatalog before the decode.
function utParseGuideClock(data as dynamic) as object
    out = { has: false, offsetMin: invalid }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("clock") then return out
    clk = data.clock
    if clk = invalid or rkType(clk) <> "roAssociativeArray" then return out
    out.has = true
    if clk.DoesExist("offset_minutes")
        om = lnStrictInt(clk.offset_minutes)
        if om <> invalid then out.offsetMin = om
    end if
    return out
end function

function utParsePremieres(data as dynamic) as object
    ' GuidePremieresEnvelope {success=false, premieres=[]};
    ' every GuidePremiere field is defaulted, a mistyped
    ' typed field fails the element's decode (kotlinx), so
    ' the whole list fails — invalid here.
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("premieres") or data.premieres = invalid then return out
    if rkType(data.premieres) <> "roArray" then return invalid
    for each raw in data.premieres
        p = utParsePremiere(raw)
        if p = invalid then return invalid
        out.Push(p)
    end for
    return out
end function

function utParsePremiere(raw as dynamic) as dynamic
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    keyF = lnStrField(raw, "key")
    kindF = lnStrField(raw, "kind")
    titleF = lnStrField(raw, "title")
    subF = lnStrField(raw, "subtitle")
    idF = lnIntField(raw, "id")
    showF = lnIntField(raw, "show_id")
    secF = lnIntField(raw, "seconds")
    atF = lnDoubleField(raw, "at")
    postF = lnBoolField(raw, "has_poster")
    if not keyF.ok or not kindF.ok or not titleF.ok or not subF.ok or not idF.ok or not showF.ok or not secF.ok or not atF.ok or not postF.ok then return invalid
    homes = []
    if raw.DoesExist("homes") and raw.homes <> invalid
        if rkType(raw.homes) <> "roArray" then return invalid
        for each h in raw.homes
            if not lnIsStr(h) then return invalid
            homes.Push(h)
        end for
    end if
    showId = -1
    if showF.present then showId = showF.value
    return {
        key: keyF.value,
        kind: kindF.value,
        id: idF.value,
        hasShowId: showF.present,
        showId: showId,
        title: titleF.value,
        subtitle: subF.value,
        hasSubtitle: subF.present,
        seconds: secF.value,
        atMs: atF.value,
        homes: homes,
        hasPoster: postF.value
    }
end function

function utParseGuideSpec(raw as dynamic) as dynamic
    ' GuideChannelSpec: every field defaulted; a mistyped
    ' typed field makes the spec undecodable (the saved
    ' channel carrying it is then skipped by the caller).
    spec = {
        name: "",
        kinds: ["movies", "tv"],
        genres: [],
        decades: [],
        studios: [],
        networks: [],
        youtubeChannels: [],
        hasCollection: false,
        collection: "",
        hasMinScore: false,
        minScore: 0.0,
        kids: false,
        hasAddedDays: false,
        addedDays: 0,
        hasShow: false,
        show: 0,
        people: [],
        order: "shuffle"
    }
    if raw = invalid then return spec
    if rkType(raw) <> "roAssociativeArray" then return invalid
    nameF = lnStrField(raw, "name")
    collF = lnStrField(raw, "collection")
    ordF = lnStrField(raw, "order")
    kidF = lnBoolField(raw, "kids")
    scoreF = lnDoubleField(raw, "min_score")
    addF = lnIntField(raw, "added_days")
    showF = lnIntField(raw, "show")
    if not nameF.ok or not collF.ok or not ordF.ok or not kidF.ok or not scoreF.ok or not addF.ok or not showF.ok then return invalid
    spec.name = nameF.value
    if collF.present
        spec.hasCollection = true
        spec.collection = collF.value
    end if
    if ordF.present then spec.order = ordF.value
    spec.kids = kidF.value
    if scoreF.present
        spec.hasMinScore = true
        spec.minScore = scoreF.value
    end if
    if addF.present
        spec.hasAddedDays = true
        spec.addedDays = addF.value
    end if
    if showF.present
        spec.hasShow = true
        spec.show = showF.value
    end if
    strLists = [
        ["kinds", "kinds"],
        ["genres", "genres"],
        ["studios", "studios"],
        ["networks", "networks"],
        ["youtube_channels", "youtubeChannels"]
    ]
    for each pair in strLists
        wire = pair[0]
        if raw.DoesExist(wire) and raw[wire] <> invalid
            if rkType(raw[wire]) <> "roArray" then return invalid
            vals = []
            for each v in raw[wire]
                if not lnIsStr(v) then return invalid
                vals.Push(v)
            end for
            spec[pair[1]] = vals
        end if
    end for
    if raw.DoesExist("decades") and raw.decades <> invalid
        if rkType(raw.decades) <> "roArray" then return invalid
        vals = []
        for each v in raw.decades
            iv = lnStrictInt(v)
            if iv = invalid then return invalid
            vals.Push(iv)
        end for
        spec.decades = vals
    end if
    if raw.DoesExist("people") and raw.people <> invalid
        if rkType(raw.people) <> "roArray" then return invalid
        for each praw in raw.people
            if praw = invalid or rkType(praw) <> "roAssociativeArray" then return invalid
            pidF = lnIntField(praw, "id")
            pnameF = lnStrField(praw, "name")
            if not pidF.present or not pnameF.ok then return invalid
            spec.people.Push({ id: pidF.value, name: pnameF.value })
        end for
    end if
    ' hand-picked (soulsync 3.7.5): kept whole so a channel
    ' the web made keeps every pick when changed here
    spec.picks = utParsePicks(raw.picks)
    spec.exclude = utParsePicks(raw.exclude)
    spec.hasAir = false
    spec.air = { rotate: true, blocks: 1, daypart: false }
    if raw.DoesExist("air") and raw.air <> invalid and rkType(raw.air) = "roAssociativeArray"
        spec.hasAir = true
        spec.air.rotate = hmBoolOrDef(raw.air.rotate, true)
        spec.air.blocks = hmIntOrDef(raw.air.blocks, 1)
        spec.air.daypart = hmBoolOrDef(raw.air.daypart, false)
    end if
    return spec
end function

' a spec's picks or exclude: [{type, id, seasons?, weight?}],
' the id kept as words (a show or film id, or a youtube
' channel id). an element that isn't one is skipped
function utParsePicks(raw as dynamic) as object
    out = []
    if raw = invalid or rkType(raw) <> "roArray" then return out
    for each p in raw
        if p <> invalid and rkType(p) = "roAssociativeArray"
            t = hmPrimStr(p.type)
            id = hmPrimStr(p.id)
            if (t = "show" or t = "movie" or t = "youtube") and id <> ""
                item = { type: t, id: id, key: t + ":" + id, weight: hmIntOrDef(p.weight, 2), seasons: invalid }
                if p.DoesExist("seasons") and p.seasons <> invalid and rkType(p.seasons) = "roArray"
                    ss = []
                    for each x in p.seasons
                        n = lnStrictInt(x)
                        if n <> invalid then ss.Push(n)
                    end for
                    item.seasons = ss
                end if
                out.Push(item)
            end if
        end if
    end for
    return out
end function

' the saved channels this profile can change: its own,
' and everyone's when it's an admin's
function utEditableChannels(saved as object, canServer as boolean) as object
    out = []
    for each ch in saved
        if ch.id <> "" and (ch.scope = "mine" or (canServer and ch.scope = "server")) then out.Push(ch)
    end for
    return out
end function

function utCanEditServer(data as dynamic) as boolean
    if data = invalid or rkType(data) <> "roAssociativeArray" then return false
    return hmBoolOrDef(data["can_edit_server"], false)
end function

function utParseSavedChannels(data as dynamic) as object
    ' fetchSavedGuideChannels' manual parse: root keys
    ' "server" and "mine"; an element without an id or
    ' with an undecodable spec object is skipped; scope
    ' falls back to the array's own default.
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    for each bucket in ["server", "mine"]
        for __once1 = 0 to 0
        if not data.DoesExist(bucket) then exit for
        arr = data[bucket]
        if arr = invalid or rkType(arr) <> "roArray" then exit for
        for each raw in arr
            for __once2 = 0 to 0
            if raw = invalid or rkType(raw) <> "roAssociativeArray" then exit for
            idF = lnStrField(raw, "id")
            if not idF.present then exit for
            spec = utParseGuideSpec(raw.spec)
            if spec = invalid then exit for
            scope = bucket
            scopeF = lnStrField(raw, "scope")
            if scopeF.present then scope = scopeF.value
            out.Push({ id: idF.value, scope: scope, spec: spec })
            end for
        end for
        end for
    end for
    return out
end function

function utParseLineup(data as dynamic) as object
    ' GuideLineupEntry {channel_id required, hidden=false,
    ' name=null}; undecodable elements are skipped, a
    ' missing/non-array "entries" yields an empty lineup.
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("entries") then return out
    arr = data.entries
    if arr = invalid or rkType(arr) <> "roArray" then return out
    for each raw in arr
        for __once3 = 0 to 0
        if raw = invalid or rkType(raw) <> "roAssociativeArray" then exit for
        idF = lnStrField(raw, "channel_id")
        hidF = lnBoolField(raw, "hidden")
        nameF = lnStrField(raw, "name")
        if not idF.present or not hidF.ok or not nameF.ok then exit for
        out.Push({ channelId: idF.value, hidden: hidF.value, hasName: nameF.present, name: nameF.value })
        end for
    end for
    return out
end function

function utParseFavoritesList(data as dynamic) as object
    ' fetchGuideFavoritesList: root key "channels", the
    ' ordered favourite channel ids. The envelope's
    ' channels is a List<String> under kotlinx: ONE
    ' non-string element fails the whole decode, and
    ' the caller reads the failure as no favourites.
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("channels") then return out
    arr = data.channels
    if arr = invalid or rkType(arr) <> "roArray" then return out
    for each v in arr
        if not lnIsStr(v) then return []
        out.Push(v)
    end for
    return out
end function

function utFavoritesPutBody(channels as object) as string
    body = "{""channels"":["
    first = true
    for each c in channels
        if not first then body = body + ","
        first = false
        body = body + vxEscapeJsonString(c)
    end for
    return body + "]}"
end function

function utParseCommercials(data as dynamic) as object
    ' CommercialsConfig {enabled=false, era="auto",
    ' mode="cable", can_edit=false, clips=[]};
    ' CommercialClip {id required, title="Retro
    ' Commercial", era="mix", year=null,
    ' duration_seconds=30, source="archive",
    ' stream_path=""}. A clip without an id fails its
    ' decode (kotlinx) — the whole config parse follows.
    cfg = { enabled: false, era: "auto", mode: "cable", clips: [] }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return cfg
    enF = lnBoolField(data, "enabled")
    eraF = lnStrField(data, "era")
    modeF = lnStrField(data, "mode")
    if not enF.ok or not eraF.ok or not modeF.ok then return cfg
    cfg.enabled = enF.value
    if eraF.present then cfg.era = eraF.value
    if modeF.present then cfg.mode = modeF.value
    if data.DoesExist("clips") and data.clips <> invalid
        if rkType(data.clips) <> "roArray" then return cfg
        for each raw in data.clips
            clip = utParseCommercialClip(raw)
            if clip = invalid then return { enabled: false, era: "auto", mode: "cable", clips: [] }
            cfg.clips.Push(clip)
        end for
    end if
    return cfg
end function

function utParseCommercialClip(raw as dynamic) as dynamic
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    idF = lnStrField(raw, "id")
    titleF = lnStrField(raw, "title")
    eraF = lnStrField(raw, "era")
    yearF = lnIntField(raw, "year")
    durF = lnIntField(raw, "duration_seconds")
    if not idF.present or not titleF.ok or not eraF.ok or not yearF.ok or not durF.ok then return invalid
    clip = { id: idF.value, title: "Retro Commercial", era: "mix", hasYear: false, year: 0, durationSeconds: 30 }
    if titleF.present then clip.title = titleF.value
    if eraF.present then clip.era = eraF.value
    if yearF.present
        clip.hasYear = true
        clip.year = yearF.value
    end if
    if durF.present then clip.durationSeconds = durF.value
    return clip
end function

function utParseMusicChannels(data as dynamic) as object
    ' fetchMusicChannels: root list under "channels" (the
    ' client's envelope read); MusicChannel {id, name
    ' required; kind="genre", count=0, track_count=0,
    ' tracks=[]}. A tracks element is either a positional
    ' array [trackId, title, artist, seconds, albumId?]
    ' (→ a track item) or a bare integer (id only).
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("channels") or data.channels = invalid then return out
    if rkType(data.channels) <> "roArray" then return out
    for each raw in data.channels
        ch = utParseMusicChannel(raw)
        if ch <> invalid then out.Push(ch)
    end for
    return out
end function

function utParseMusicChannel(raw as dynamic) as dynamic
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    idF = lnStrField(raw, "id")
    nameF = lnStrField(raw, "name")
    kindF = lnStrField(raw, "kind")
    countF = lnIntField(raw, "count")
    tcF = lnIntField(raw, "track_count")
    if not idF.present or not nameF.present or not kindF.ok or not countF.ok or not tcF.ok then return invalid
    tracks = []
    ids = []
    if raw.DoesExist("tracks") and raw.tracks <> invalid
        if rkType(raw.tracks) <> "roArray" then return invalid
        for each el in raw.tracks
            for __once4 = 0 to 0
            if rkType(el) = "roArray"
                if el.Count() = 0 then exit for
                tid = lnStrictInt(el[0])
                if tid = invalid then exit for
                title = "Track"
                artist = ""
                seconds = 210
                albumId = 0
                if el.Count() > 1 and lnIsStr(el[1]) and el[1] <> "" then title = el[1]
                if el.Count() > 2 and lnIsStr(el[2]) then artist = el[2]
                if el.Count() > 3
                    sv = lnStrictInt(el[3])
                    if sv <> invalid then seconds = sv
                end if
                if el.Count() > 4
                    av = lnStrictInt(el[4])
                    if av <> invalid then albumId = av
                end if
                tracks.Push({ id: tid, title: title, artist: artist, seconds: seconds, albumId: albumId })
                ids.Push(tid)
            else
                iv = lnStrictInt(el)
                if iv <> invalid then ids.Push(iv)
            end if
            end for
        end for
    end if
    count = 0
    if countF.present then count = countF.value
    if count = 0 and tcF.present then count = tcF.value
    if count = 0 then count = ids.Count()
    kind = "genre"
    if kindF.present then kind = kindF.value
    return { id: idF.value, name: nameF.value, kind: kind, count: count, trackItems: tracks }
end function

function utParseLiveChannels(data as dynamic) as object
    ' LiveTvChannelsEnvelope {success=false, channels=[]};
    ' LiveTvChannel {id, name required; guide_number,
    ' logo_url, group_title, source_name, source_kind
    ' nullable; enabled=true}. The guide maps every
    ' returned channel (no enabled filter).
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("channels") or data.channels = invalid then return out
    if rkType(data.channels) <> "roArray" then return out
    for each raw in data.channels
        for __once5 = 0 to 0
        if raw = invalid or rkType(raw) <> "roAssociativeArray" then exit for
        idF = lnStrField(raw, "id")
        nameF = lnStrField(raw, "name")
        gnF = lnStrField(raw, "guide_number")
        logoF = lnStrField(raw, "logo_url")
        ' the server's pick first: an admin's own logo, the
        ' playlist's, then the guide feed's. logo_url is only
        ' the playlist's (and all an older server has)
        pickF = lnStrField(raw, "logo")
        grpF = lnStrField(raw, "group_title")
        srcF = lnStrField(raw, "source_name")
        if not idF.present or not nameF.present or not gnF.ok or not logoF.ok or not grpF.ok or not srcF.ok then exit for
        logo = logoF.value
        if pickF.ok and hmTrim(pickF.value) <> "" then logo = pickF.value
        out.Push({
            id: idF.value, name: nameF.value,
            guideNumber: gnF.value, logoUrl: logo,
            groupTitle: grpF.value, sourceName: srcF.value
        })
        end for
    end for
    return out
end function

function utParseLivePrograms(data as dynamic) as object
    ' LiveTvProgramsEnvelope {programs: map channelId →
    ' [LiveTvProgram {title="", subtitle=null,
    ' description=null, start_ts=0.0, end_ts=0.0}]}.
    out = {}
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("programs") or data.programs = invalid then return out
    if rkType(data.programs) <> "roAssociativeArray" then return out
    for each cid in data.programs.Keys()
        arr = data.programs[cid]
        list = []
        if arr <> invalid and rkType(arr) = "roArray"
            for each raw in arr
                for __once6 = 0 to 0
                if raw = invalid or rkType(raw) <> "roAssociativeArray" then exit for
                titleF = lnStrField(raw, "title")
                subF = lnStrField(raw, "subtitle")
                sF = lnDoubleField(raw, "start_ts")
                eF = lnDoubleField(raw, "end_ts")
                if not titleF.ok or not subF.ok or not sF.ok or not eF.ok then exit for
                list.Push({ title: titleF.value, subtitle: subF.value, startTs: sF.value, endTs: eF.value })
                end for
            end for
        end if
        out[cid] = list
    end for
    return out
end function

' --------------------------------------------- guide pools

function utSlug(text as string) as string
    ' slug (GuideScreen.kt:256): lowercase (US), NFKD,
    ' every run of non-word characters → "-", trimmed of
    ' "-". DIVERGENCE: no NFKD in BrightScript, so an
    ' accented letter becomes a "-" run instead of its
    ' base letter; ASCII names — the overwhelming case —
    ' slug identically.
    low = LCase(text)
    out = ""
    dash = false
    for i = 1 to len(low)
        c = mid(low, i, 1)
        word = (c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c = "_"
        if word
            if dash and out <> "" then out = out + "-"
            dash = false
            out = out + c
        else
            dash = true
        end if
    end for
    return out
end function

function utDecadeOf(year as integer) as integer
    ' decadeOf: (year/10)*10 for year >= 1900, else -1
    ' (the Kotlin null).
    if year < 1900 then return -1
    return (year \ 10) * 10
end function

function utDecadeLabel(decade as integer) as string
    s = iplIntStr(decade)
    if len(s) > 2 then s = right(s, 2)
    return s + "s"
end function

function utIsKidSafe(rating as string) as boolean
    r = UCase(hmTrim(rating))
    if r = "" then return false
    return r = "G" or r = "PG" or r = "TV-Y" or r = "TV-Y7" or r = "TV-Y7-FV" or r = "TV-G" or r = "TV-PG"
end function

function utIsLittleKidSafe(rating as string) as boolean
    r = UCase(hmTrim(rating))
    if r = "" then return false
    return r = "TV-Y" or r = "TV-Y7" or r = "TV-Y7-FV" or r = "G"
end function

function utPrimInt(v as dynamic) as dynamic
    ' JsonPrimitive.content.toIntOrNull(): a JSON number
    ' with no fraction, or a string whose whole text is
    ' an integer.
    if v = invalid then return invalid
    t = rkType(v)
    if t = "Integer" or t = "LongInteger" then return int(v)
    if t = "Float" or t = "Double"
        if v = int(v) then return int(v)
        return invalid
    end if
    if t = "String" or t = "roString"
        s = hmTrim(v)
        if hmIsIntText(s) then return int(val(s))
        return invalid
    end if
    return invalid
end function

function utParseIsoEpochMs(raw as string) as dynamic
    ' parseIsoEpochMs: SimpleDateFormat
    ' "yyyy-MM-dd'T'HH:mm:ss" in UTC; null on failure.
    ' Returns epoch milliseconds (LongInteger) or invalid.
    if len(raw) < 19 then return invalid
    if mid(raw, 5, 1) <> "-" or mid(raw, 8, 1) <> "-" or mid(raw, 11, 1) <> "T" or mid(raw, 14, 1) <> ":" or mid(raw, 17, 1) <> ":" then return invalid
    y = utDigits(raw, 1, 4)
    mo = utDigits(raw, 6, 2)
    d = utDigits(raw, 9, 2)
    hh = utDigits(raw, 12, 2)
    mi = utDigits(raw, 15, 2)
    ss = utDigits(raw, 18, 2)
    if y < 0 or mo < 0 or d < 0 or hh < 0 or mi < 0 or ss < 0 then return invalid
    if not lnValidDate(y, mo, d) then return invalid
    if hh > 23 or mi > 59 or ss > 60 then return invalid
    days = lnEpochDays(y, mo, d)
    return days * 86400000& + (hh * 3600 + mi * 60 + ss) * 1000&
end function

function utDigits(s as string, startAt as integer, count as integer) as integer
    out = 0
    for i = startAt to startAt + count - 1
        c = mid(s, i, 1)
        if c < "0" or c > "9" then return -1
        out = out * 10 + asc(c) - 48
    end for
    return out
end function

function utShowEpisodes(show as object) as object
    ' parseShowEpisodes (GuideScreen.kt:275): positional
    ' [id, season, episode, seconds, title?]; an element
    ' with no parseable id is dropped; season 1, episode
    ' 1, seconds 2700 defaults; title null when blank or
    ' the string "null".
    out = []
    for each el in show.episodes
        for __once7 = 0 to 0
        if rkType(el) <> "roArray" or el.Count() = 0 then exit for
        eid = utPrimInt(el[0])
        if eid = invalid then exit for
        season = 1
        episode = 1
        seconds = 2700
        title = ""
        if el.Count() > 1
            sv = utPrimInt(el[1])
            if sv <> invalid then season = sv
        end if
        if el.Count() > 2
            ev = utPrimInt(el[2])
            if ev <> invalid then episode = ev
        end if
        if el.Count() > 3
            cv = utPrimInt(el[3])
            if cv <> invalid then seconds = cv
        end if
        if el.Count() > 4
            ts = hmPrimStr(el[4])
            if ts <> "" and ts <> "null" then title = ts
        end if
        out.Push({ id: eid, season: season, episode: episode, seconds: seconds, title: title })
        end for
    end for
    return out
end function

function utMoviePoolItem(mv as object, base as string) as object
    secs = 0
    if mv.runtimeSeconds >= 0 then secs = mv.runtimeSeconds
    parts = []
    if mv.year > 0 then parts.Push(iplIntStr(mv.year))
    if mv.contentRating <> "" then parts.Push(mv.contentRating)
    poster = ""
    if mv.hasPoster then poster = hmMoviePoster(base, mv.id)
    backdrop = ""
    if mv.hasBackdrop
        backdrop = hmMovieBackdrop(base, mv.id)
    else if mv.hasPoster
        backdrop = poster
    end if
    rating = 0.0
    if mv.rating >= 0 then rating = mv.rating
    return {
        key: "movie:" + mv.idStr,
        itemType: "movie",
        itemId: mv.idStr,
        detailId: mv.id,
        title: mv.title,
        subtitle: hmJoinParts(parts, " · "),
        seconds: secs,
        posterUrl: poster,
        backdropUrl: backdrop,
        year: mv.year,
        rating: rating
    }
end function

function utShowEpisodePoolItems(show as object, base as string) as object
    poster = ""
    if show.hasPoster then poster = hmShowPoster(base, show.id)
    backdrop = ""
    if show.hasBackdrop
        backdrop = hmShowBackdrop(base, show.id)
    else
        backdrop = poster
    end if
    out = []
    for each ep in utShowEpisodes(show)
        subTxt = "S" + iplIntStr(ep.season) + " E" + iplIntStr(ep.episode)
        if ep.title <> "" then subTxt = subTxt + " · " + ep.title
        out.Push({
            key: "episode:" + iplIntStr(ep.id),
            itemType: "episode",
            itemId: iplIntStr(ep.id),
            detailId: show.id,
            season: ep.season,
            title: show.title,
            subtitle: subTxt,
            seconds: ep.seconds,
            posterUrl: poster,
            backdropUrl: backdrop,
            year: show.year,
            rating: 0.0
        })
    end for
    return out
end function

function utYoutubePoolItem(v as object, base as string) as object
    art = hmResolveArtwork(base, v.thumbnailUrl)
    if art = "" then art = hmArtworkForItem(base, "youtube", v.id, false, "")
    secs = 0
    if v.durationSeconds >= 0 then secs = v.durationSeconds
    return {
        key: "youtube:" + v.id,
        itemType: "youtube",
        itemId: v.id,
        detailId: -1,
        title: v.title,
        subtitle: v.channelTitle,
        seconds: secs,
        posterUrl: art,
        backdropUrl: art,
        year: 0,
        rating: 0.0
    }
end function

function utParseGuideHome(data as dynamic) as object
    ' CatalogHome {id required, title="", duration_s=0.0,
    ' thumb_url=null, album="", filmed_at=null} from the
    ' guide catalogue's root "home" list (hmDecodeCatalog
    ' does not decode it).
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("home") or data.home = invalid then return out
    if rkType(data.home) <> "roArray" then return out
    for each raw in data.home
        for __once8 = 0 to 0
        if raw = invalid or rkType(raw) <> "roAssociativeArray" then exit for
        idF = lnStrField(raw, "id")
        if not idF.present then exit for
        titleF = lnStrField(raw, "title")
        albumF = lnStrField(raw, "album")
        thumbF = lnStrField(raw, "thumb_url")
        durF = lnDoubleField(raw, "duration_s")
        if not titleF.ok or not albumF.ok or not thumbF.ok or not durF.ok then exit for
        out.Push({
            id: idF.value, title: titleF.value, album: albumF.value,
            thumbUrl: thumbF.value, durationS: durF.value
        })
        end for
    end for
    return out
end function

function utHomePoolItem(h as object, base as string) as object
    art = hmResolveArtwork(base, h.thumbUrl)
    return {
        key: "home:" + h.id,
        itemType: "home",
        itemId: h.id,
        detailId: -1,
        title: h.title,
        subtitle: h.album,
        seconds: int(h.durationS),
        posterUrl: art,
        backdropUrl: art,
        year: 0,
        rating: 0.0
    }
end function

function utSongPoolItem(s as object, base as string) as object
    ' LibSong pool rule: seconds = duration > 10_000 ?
    ' duration/1000 : duration, null → 210 (the duration
    ' rides muParseSong's Long, -1 for null).
    secs = 210
    if s.duration >= 0&
        if s.duration > 10000& then secs = int(s.duration \ 1000&) else secs = int(s.duration)
    end if
    artist = "Unknown Artist"
    if s.hasArtist then artist = s.artistName
    art = ""
    if s.albumId > 0 then art = hmAlbumArtwork(base, s.albumId)
    detail = -1
    if s.albumId > 0 then detail = s.albumId
    return {
        key: "track:" + s.idStr,
        itemType: "track",
        itemId: s.idStr,
        detailId: detail,
        title: s.title,
        subtitle: artist,
        seconds: secs,
        posterUrl: art,
        backdropUrl: art,
        year: 0,
        rating: 0.0
    }
end function

function utHasEnoughPool(pool as object) as boolean
    ' hasEnoughPool: at least 3 distinct keys with
    ' seconds >= 60.
    seen = {}
    for each item in pool
        for __once9 = 0 to 0
        if item.seconds < 60 then exit for
        seen[item.key] = true
        if seen.Count() >= 3 then return true
        end for
    end for
    return false
end function

function utPlayablePool(pool as object) as object
    out = []
    for each item in pool
        if item.seconds >= 60 then out.Push(item)
    end for
    return out
end function

' --------------------------------------------- spec pools

function utSameWord(list as object, value as string) as boolean
    ' sameWord: empty list → true; blank value → false;
    ' else any case-insensitive equality.
    if list.Count() = 0 then return true
    if hmTrim(value) = "" then return false
    lv = LCase(value)
    for each w in list
        if LCase(w) = lv then return true
    end for
    return false
end function

function utSpecPool(spec as object, catalog as object, episodesByShow as object, homeItems as object, nowMs as longinteger, base as string) as object
    ' buildSpecPool (GuideScreen.kt:1274).
    if spec.hasShow
        key = iplIntStr(spec.show)
        if episodesByShow.DoesExist(key) then return episodesByShow[key]
        return []
    end if
    picks = utListOr(spec, "picks")
    exclude = utListOr(spec, "exclude")
    if picks.Count() = 0 and exclude.Count() = 0 then return utSpecRulesPool(spec, catalog, episodesByShow, homeItems, nowMs, base)
    ' hand-picked first, then what the rules add, each once,
    ' less anything kept off
    out = []
    seen = {}
    for each p in picks
        for each item in utPickPool(p, catalog, episodesByShow, base)
            if not seen.DoesExist(item.key)
                seen[item.key] = true
                out.Push(item)
            end if
        end for
    end for
    for each item in utSpecRulesPool(spec, catalog, episodesByShow, homeItems, nowMs, base)
        if not seen.DoesExist(item.key)
            seen[item.key] = true
            out.Push(item)
        end if
    end for
    if exclude.Count() = 0 then return out
    off = {}
    for each x in exclude
        for each item in utPickPool(x, catalog, episodesByShow, base)
            off[item.key] = true
        end for
    end for
    kept = []
    for each item in out
        if not off.DoesExist(item.key) then kept.Push(item)
    end for
    return kept
end function

' one pick's programs: a show's episodes (its picked
' seasons), a film, a youtube channel's videos
function utPickPool(p as object, catalog as object, episodesByShow as object, base as string) as object
    out = []
    if p.type = "show"
        eps = episodesByShow[p.id]
        if eps = invalid then return out
        for each e in eps
            if p.seasons = invalid or p.seasons.Count() = 0 or utIntIn(p.seasons, hmIntOrDef(e.season, -1))
                out.Push(e)
            end if
        end for
    else if p.type = "movie"
        for each mv in catalog.movies
            if mv.idStr = p.id
                out.Push(utMoviePoolItem(mv, base))
                exit for
            end if
        end for
    else if p.type = "youtube"
        for each v in catalog.youtube
            if v.channelId = p.id then out.Push(utYoutubePoolItem(v, base))
        end for
    end if
    return out
end function

function utSpecRulesPool(spec as object, catalog as object, episodesByShow as object, homeItems as object, nowMs as longinteger, base as string) as object
    out = []
    hasCutoff = spec.hasAddedDays
    cutoff = 0&
    if hasCutoff then cutoff = nowMs - spec.addedDays * 86400000&
    wantsMovies = false
    wantsTv = false
    wantsYt = false
    for each k in spec.kinds
        if k = "movies" then wantsMovies = true
        if k = "tv" then wantsTv = true
        if k = "youtube" then wantsYt = true
    end for
    if wantsMovies
        ' a spec naming networks but no studios excludes
        ' all movies
        if not (spec.networks.Count() > 0 and spec.studios.Count() = 0)
            for each mv in catalog.movies
                for __once10 = 0 to 0
                if not utGenreHit(spec.genres, mv.genres) then exit for
                if spec.decades.Count() > 0
                    dec = utDecadeOf(mv.year)
                    if dec < 0 or not utIntIn(spec.decades, dec) then exit for
                end if
                if spec.kids and not utIsKidSafe(mv.contentRating) then exit for
                if spec.hasMinScore
                    r = 0.0
                    if mv.rating >= 0 then r = mv.rating
                    if r < spec.minScore then exit for
                end if
                if hasCutoff
                    at = utParseIsoEpochMs(mv.addedAt)
                    av = 0&
                    if at <> invalid then av = at
                    if av < cutoff then exit for
                end if
                if not utSameWord(spec.studios, mv.studio) then exit for
                if spec.hasCollection
                    if mv.collection <> spec.collection then exit for
                end if
                out.Push(utMoviePoolItem(mv, base))
                end for
            end for
        end if
    end if
    if wantsTv
        ' a spec naming studios but no networks excludes
        ' all shows; any collection excludes all shows
        if not (spec.studios.Count() > 0 and spec.networks.Count() = 0) and not spec.hasCollection
            for each show in catalog.shows
                for __once11 = 0 to 0
                if not utGenreHit(spec.genres, show.genres) then exit for
                if spec.decades.Count() > 0
                    dec = utDecadeOf(show.year)
                    if dec < 0 or not utIntIn(spec.decades, dec) then exit for
                end if
                if spec.kids and not utIsKidSafe(show.contentRating) then exit for
                if spec.hasMinScore
                    r = 0.0
                    if show.rating >= 0 then r = show.rating
                    if r < spec.minScore then exit for
                end if
                if hasCutoff
                    at = utParseIsoEpochMs(show.addedAt)
                    av = 0&
                    if at <> invalid then av = at
                    if av < cutoff then exit for
                end if
                if not utSameWord(spec.networks, show.network) then exit for
                eps = episodesByShow[show.idStr]
                if eps <> invalid
                    for each e in eps
                        out.Push(e)
                    end for
                end if
                end for
            end for
        end if
    end if
    if wantsYt and spec.people.Count() = 0
        for each v in catalog.youtube
            if utSameWord(spec.youtubeChannels, v.channelTitle) or utSameWord(spec.youtubeChannels, v.channelId)
                out.Push(utYoutubePoolItem(v, base))
            end if
        end for
    end if
    return out
end function

function utGenreHit(specGenres as object, itemGenres as object) as boolean
    if specGenres.Count() = 0 then return true
    for each g in itemGenres
        if utSameWord(specGenres, g) then return true
    end for
    return false
end function

function utIntIn(list as object, v as integer) as boolean
    for each x in list
        if x = v then return true
    end for
    return false
end function

function utSpecBlurb(spec as object, showTitle as string) as string
    ' buildSpecBlurb (GuideScreen.kt:1320).
    if spec.hasShow
        t = showTitle
        if t = "" then t = "one show"
        return t + ", start to finish"
    end if
    parts = []
    if spec.people.Count() > 0
        names = []
        for each p in spec.people
            names.Push(p.name)
        end for
        parts.Push(hmJoinParts(names, ", "))
    end if
    picks = utListOr(spec, "picks")
    if picks.Count() = 1 then parts.Push("1 pick")
    if picks.Count() > 1 then parts.Push(iplIntStr(picks.Count()) + " picks")
    if spec.kinds.Count() > 0
        mapped = []
        for each k in spec.kinds
            if k = "tv"
                mapped.Push("TV")
            else if k = "youtube"
                mapped.Push("YouTube")
            else
                mapped.Push("movies")
            end if
        end for
        parts.Push(hmJoinParts(mapped, " + "))
    end if
    if spec.genres.Count() > 0
        parts.Push(hmJoinParts(hmTake(spec.genres, 2), ", "))
    end if
    if spec.decades.Count() > 0
        ds = []
        for each d in spec.decades
            ds.Push(iplIntStr(d) + "s")
        end for
        parts.Push(hmJoinParts(ds, ", "))
    end if
    places = []
    for each s in spec.studios
        places.Push(s)
    end for
    for each n in spec.networks
        places.Push(n)
    end for
    for each y in spec.youtubeChannels
        places.Push(y)
    end for
    if places.Count() > 0 then parts.Push(hmJoinParts(hmTake(places, 2), ", "))
    if spec.hasCollection and spec.collection <> "" then parts.Push(spec.collection)
    if spec.hasMinScore then parts.Push("★ " + hmFormatRating1(spec.minScore) + "+")
    if spec.hasAddedDays then parts.Push("added in " + iplIntStr(spec.addedDays) + " days")
    if spec.kids then parts.Push("kids")
    kept = []
    for each p in parts
        if p <> "" then kept.Push(p)
    end for
    return hmJoinParts(kept, " · ")
end function

function utStripCollectionSuffix(name as string) as string
    ' COLLECTION_SUFFIX: a trailing " collection"
    ' (case-insensitive) stripped.
    suffix = " collection"
    if len(name) > len(suffix)
        if LCase(right(name, len(suffix))) = suffix
            return left(name, len(name) - len(suffix))
        end if
    end if
    return name
end function

function utParseGuideCollections(data as dynamic) as object
    ' StudioCollection for the guide: hmParseCollections'
    ' fields plus the guide switch (guide ?: pinned —
    ' hmParseCollections drops it).
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("collections") or rkType(data.collections) <> "roArray" then return out
    for each el in data.collections
        for __once12 = 0 to 0
        if el = invalid or rkType(el) <> "roAssociativeArray" then exit for
        cid = hmIntOrInvalid(el.id)
        name = hmPrimStr(el.name)
        if cid = invalid or name = "" then exit for
        members = []
        if el.DoesExist("members") and rkType(el.members) = "roArray"
            for each mid_ in el.members
                mv = hmIntOrInvalid(mid_)
                if mv <> invalid then members.Push(mv)
            end for
        end if
        mediaType = hmPrimStr(el.media_type)
        if mediaType = "" then mediaType = "movie"
        pinned = hmBoolStrict(el.pinned)
        guideVal = pinned
        if el.DoesExist("guide") and el.guide <> invalid
            gv = hmBoolOrInvalid(el.guide)
            if gv <> invalid then guideVal = gv
        end if
        out.Push({
            id: cid, idStr: hmIdStr(cid), name: name, mediaType: mediaType,
            summary: hmPrimStr(el.summary), pinned: pinned,
            forGuide: guideVal, members: members
        })
        end for
    end for
    return out
end function

' --------------------------------------------- channels

function utKindOrder() as object
    return ["livetv", "season", "network", "pick", "server", "rule", "type", "genre", "studio", "collection", "decade", "kids", "playlist", "vibe", "music"]
end function

function utKindLabel(kind as string) as string
    if kind = "livetv" then return "Live TV"
    if kind = "season" then return "In season"
    if kind = "network" then return "Networks"
    if kind = "pick" then return "Picks"
    if kind = "server" then return "Channels for everyone"
    if kind = "rule" then return "Your channels"
    if kind = "type" then return "Everything"
    if kind = "genre" then return "Movie and TV genres"
    if kind = "studio" then return "Studios"
    if kind = "collection" then return "Film series"
    if kind = "decade" then return "Decades"
    if kind = "kids" then return "Kids"
    if kind = "playlist" then return "Your playlists"
    if kind = "vibe" then return "Vibes"
    if kind = "music" then return "Music"
    return kind
end function

function utKindOrdinal(kind as string) as integer
    order = utKindOrder()
    for i = 0 to order.Count() - 1
        if order[i] = kind then return i
    end for
    return 99
end function

function utRawChannel(id as string, name as string, kind as string, blurb as string, pool as object, isMusic as boolean, ordered as boolean) as object
    return { id: id, name: name, kind: kind, blurb: blurb, pool: pool, isMusic: isMusic, ordered: ordered }
end function

sub utAddChannel(raw as object, cand as object)
    playable = utPlayablePool(cand.pool)
    if utHasEnoughPool(playable)
        cand.pool = playable
        raw.Push(cand)
    end if
end sub

function utMergeSortUt(items as object, mode as string) as object
    n = items.Count()
    if n <= 1 then return items
    midIdx = n \ 2
    leftPart = []
    rightPart = []
    for i = 0 to n - 1
        if i < midIdx then leftPart.Push(items[i]) else rightPart.Push(items[i])
    end for
    leftSorted = utMergeSortUt(leftPart, mode)
    rightSorted = utMergeSortUt(rightPart, mode)
    out = []
    li = 0
    ri = 0
    while li < leftSorted.Count() and ri < rightSorted.Count()
        if utSortCmp(leftSorted[li], rightSorted[ri], mode) <= 0
            out.Push(leftSorted[li])
            li = li + 1
        else
            out.Push(rightSorted[ri])
            ri = ri + 1
        end if
    end while
    while li < leftSorted.Count()
        out.Push(leftSorted[li])
        li = li + 1
    end while
    while ri < rightSorted.Count()
        out.Push(rightSorted[ri])
        ri = ri + 1
    end while
    return out
end function

function utSortCmp(a as object, b as object, mode as string) as integer
    ' Returns <= 0 when a sorts first (stable merge).
    if mode = "countName"
        ' count descending, then name case-insensitive asc
        if a.sortCount <> b.sortCount
            if a.sortCount > b.sortCount then return -1
            return 1
        end if
        return utCiCompare(a.sortName, b.sortName)
    end if
    if mode = "decadeAsc"
        if a.sortCount <> b.sortCount
            if a.sortCount < b.sortCount then return -1
            return 1
        end if
        return 0
    end if
    if mode = "yearAsc"
        if a.sortYear <> b.sortYear
            if a.sortYear < b.sortYear then return -1
            return 1
        end if
        return 0
    end if
    if mode = "azTitle"
        ' watchlist A to Z: the precomputed lowercase,
        ' "the "-stripped title key, code-point compare
        return vxStrCodePointCompare(a.sortKey, b.sortKey)
    end if
    if mode = "calDate"
        return vxStrCodePointCompare(a.dateKey, b.dateKey)
    end if
    if mode = "calTv"
        c = vxStrCodePointCompare(a.dateKey, b.dateKey)
        if c <> 0 then return c
        return vxStrCodePointCompare(a.sortTime, b.sortTime)
    end if
    if mode = "posIdx"
        ' lineup / numbering: position asc, then the
        ' original index asc (both precomputed fields)
        if a.sp <> b.sp
            if a.sp < b.sp then return -1
            return 1
        end if
        if a.si <> b.si
            if a.si < b.si then return -1
            return 1
        end if
        return 0
    end if
    return 0
end function

function utCiCompare(a as string, b as string) as integer
    return vxStrCodePointCompare(LCase(a), LCase(b))
end function

function utBuildRawChannels(catalog as object, homeItems as object, songs as object, playlistDetails as object, musicChannels as object, guideCollections as object, savedChannels as object, base as string, nowMs as longinteger) as object
    ' buildDesktopParityChannels' construction steps
    ' 1-10 (the lineup/numbering/scheduling step is
    ' utFinishChannels). nowMs is System.currentTimeMillis
    ' on Android; the screen passes its load time.
    raw = []
    movies = catalog.movies
    shows = catalog.shows
    episodesByShow = {}
    for each show in shows
        episodesByShow[show.idStr] = utShowEpisodePoolItems(show, base)
    end for
    monthAgoMs = utGuideDayStartMs(nowMs, invalid) - 30& * 86400000&
    ' DIVERGENCE: monthAgoMs on Android is counted on the
    ' guide clock; here it is device-local (the screen has
    ' no zone database — see the header's clock note).

    ' 1. Everything
    pool = []
    for each mv in movies
        pool.Push(utMoviePoolItem(mv, base))
    end for
    utAddChannel(raw, utRawChannel("type-movies", "Movies", "type", "every film you own", pool, false, false))
    pool = []
    for each show in shows
        for each e in episodesByShow[show.idStr]
            pool.Push(e)
        end for
    end for
    utAddChannel(raw, utRawChannel("type-tv", "TV", "type", "episodes from every show", pool, false, false))
    pool = []
    for each v in catalog.youtube
        pool.Push(utYoutubePoolItem(v, base))
    end for
    utAddChannel(raw, utRawChannel("type-youtube", "YouTube", "type", "your downloaded videos", pool, false, false))
    pool = []
    for each h in homeItems
        pool.Push(utHomePoolItem(h, base))
    end for
    utAddChannel(raw, utRawChannel("type-home", "Home videos", "type", "your own clips", pool, false, false))
    pool = []
    for each s in songs
        pool.Push(utSongPoolItem(s, base))
    end for
    utAddChannel(raw, utRawChannel("type-music", "Music", "music", "songs from your library", pool, true, false))

    ' 2. Genres
    genreRows = []
    genreIndex = {}
    for each mv in movies
        for each g in mv.genres
            row = genreIndex[g]
            if row = invalid
                row = { sortName: g, sortCount: 0, gm: [], gs: [] }
                genreIndex[g] = row
                genreRows.Push(row)
            end if
            row.gm.Push(mv)
        end for
    end for
    for each show in shows
        for each g in show.genres
            row = genreIndex[g]
            if row = invalid
                row = { sortName: g, sortCount: 0, gm: [], gs: [] }
                genreIndex[g] = row
                genreRows.Push(row)
            end if
            row.gs.Push(show)
        end for
    end for
    for each row in genreRows
        row.sortCount = row.gm.Count() + row.gs.Count()
    end for
    genreRows = utMergeSortUt(genreRows, "countName")
    for each row in genreRows
        parts = []
        if row.gm.Count() > 0 then parts.Push(iplIntStr(row.gm.Count()) + " films")
        if row.gs.Count() > 0 then parts.Push(iplIntStr(row.gs.Count()) + " shows")
        pool = []
        for each mv in row.gm
            pool.Push(utMoviePoolItem(mv, base))
        end for
        for each show in row.gs
            for each e in episodesByShow[show.idStr]
                pool.Push(e)
            end for
        end for
        utAddChannel(raw, utRawChannel("genre-" + utSlug(row.sortName), row.sortName, "genre", hmJoinParts(parts, " · "), pool, false, false))
    end for

    ' 3. Networks (>= 2 shows)
    netRows = []
    netIndex = {}
    for each show in shows
        for __once13 = 0 to 0
        if hmTrim(show.network) = "" then exit for
        row = netIndex[show.network]
        if row = invalid
            row = { sortName: show.network, sortCount: 0, gs: [] }
            netIndex[show.network] = row
            netRows.Push(row)
        end if
        row.gs.Push(show)
        end for
    end for
    kept = []
    for each row in netRows
        if row.gs.Count() >= 2
            row.sortCount = row.gs.Count()
            kept.Push(row)
        end if
    end for
    kept = utMergeSortUt(kept, "countName")
    for each row in kept
        pool = []
        for each show in row.gs
            for each e in episodesByShow[show.idStr]
                pool.Push(e)
            end for
        end for
        utAddChannel(raw, utRawChannel("network-" + utSlug(row.sortName), row.sortName, "network", iplIntStr(row.gs.Count()) + " shows", pool, false, false))
    end for

    ' 4. Decades (ascending)
    decRows = []
    decIndex = {}
    for each mv in movies
        for __once14 = 0 to 0
        dec = utDecadeOf(mv.year)
        if dec < 0 then exit for
        key = iplIntStr(dec)
        row = decIndex[key]
        if row = invalid
            row = { sortName: key, sortCount: dec, gm: [] }
            decIndex[key] = row
            decRows.Push(row)
        end if
        row.gm.Push(mv)
        end for
    end for
    decRows = utMergeSortUt(decRows, "decadeAsc")
    for each row in decRows
        pool = []
        for each mv in row.gm
            pool.Push(utMoviePoolItem(mv, base))
        end for
        dec = row.sortCount
        utAddChannel(raw, utRawChannel("decade-" + iplIntStr(dec), utDecadeLabel(dec) + " movies", "decade", iplIntStr(row.gm.Count()) + " films from the " + iplIntStr(dec) + "s", pool, false, false))
    end for

    ' 5. Picks
    pool = []
    for each mv in movies
        if mv.rating >= 8.0 then pool.Push(utMoviePoolItem(mv, base))
    end for
    for each show in shows
        if show.rating >= 8.0
            for each e in episodesByShow[show.idStr]
                pool.Push(e)
            end for
        end if
    end for
    utAddChannel(raw, utRawChannel("pick-top", "Top rated", "pick", "films and shows scored 8 or better", pool, false, false))
    pool = []
    for each mv in movies
        at = utParseIsoEpochMs(mv.addedAt)
        av = 0&
        if at <> invalid then av = at
        if av >= monthAgoMs then pool.Push(utMoviePoolItem(mv, base))
    end for
    for each show in shows
        at = utParseIsoEpochMs(show.addedAt)
        av = 0&
        if at <> invalid then av = at
        if av >= monthAgoMs
            for each e in episodesByShow[show.idStr]
                pool.Push(e)
            end for
        end if
    end for
    utAddChannel(raw, utRawChannel("pick-new", "New arrivals", "pick", "added in the last month", pool, false, false))
    pool = []
    for each mv in movies
        y = mv.year
        if y <= 0 then y = 9999
        r = 0.0
        if mv.rating >= 0 then r = mv.rating
        if y < 1980 and r >= 7.0 then pool.Push(utMoviePoolItem(mv, base))
    end for
    utAddChannel(raw, utRawChannel("pick-classics", "Classics", "pick", "films before 1980, scored 7 or better", pool, false, false))
    pool = []
    for each show in shows
        if utGenreCi(show.genres, "comedy")
            for each e in episodesByShow[show.idStr]
                pool.Push(e)
            end for
        end if
    end for
    utAddChannel(raw, utRawChannel("pick-comfort", "Comfort TV", "pick", "sitcoms, back to back", pool, false, false))
    pool = []
    for each mv in movies
        if utGenreCi(mv.genres, "horror") or utGenreCi(mv.genres, "thriller") then pool.Push(utMoviePoolItem(mv, base))
    end for
    utAddChannel(raw, utRawChannel("pick-late", "Late night", "pick", "horror and thrillers", pool, false, false))

    ' 6. Kids
    kidMovies = []
    kidShows = []
    for each mv in movies
        if utIsKidSafe(mv.contentRating) then kidMovies.Push(mv)
    end for
    for each show in shows
        if utIsKidSafe(show.contentRating) then kidShows.Push(show)
    end for
    pool = []
    for each mv in kidMovies
        pool.Push(utMoviePoolItem(mv, base))
    end for
    for each show in kidShows
        for each e in episodesByShow[show.idStr]
            pool.Push(e)
        end for
    end for
    utAddChannel(raw, utRawChannel("kids", "Kids", "kids", "rated G, PG, TV-Y to TV-PG", pool, false, false))
    pool = []
    for each mv in movies
        if utIsLittleKidSafe(mv.contentRating) then pool.Push(utMoviePoolItem(mv, base))
    end for
    for each show in shows
        if utIsLittleKidSafe(show.contentRating)
            for each e in episodesByShow[show.idStr]
                pool.Push(e)
            end for
        end if
    end for
    utAddChannel(raw, utRawChannel("kids-little", "Little ones", "kids", "rated TV-Y, TV-Y7 and G", pool, false, false))
    pool = []
    for each mv in kidMovies
        if utGenreCi(mv.genres, "animation") then pool.Push(utMoviePoolItem(mv, base))
    end for
    for each show in kidShows
        if utGenreCi(show.genres, "animation")
            for each e in episodesByShow[show.idStr]
                pool.Push(e)
            end for
        end if
    end for
    utAddChannel(raw, utRawChannel("kids-cartoons", "Cartoons", "kids", "animation for kids", pool, false, false))
    pool = []
    for each show in kidShows
        for each e in episodesByShow[show.idStr]
            pool.Push(e)
        end for
    end for
    utAddChannel(raw, utRawChannel("kids-tv", "Kids TV", "kids", "shows for kids, back to back", pool, false, false))
    pool = []
    for each mv in kidMovies
        pool.Push(utMoviePoolItem(mv, base))
    end for
    utAddChannel(raw, utRawChannel("kids-family", "Family movies", "kids", "G and PG films for everyone", pool, false, false))

    ' 7. Studios (>= 6) & film series (>= 3, ordered)
    stuRows = []
    stuIndex = {}
    for each mv in movies
        for __once15 = 0 to 0
        if hmTrim(mv.studio) = "" then exit for
        row = stuIndex[mv.studio]
        if row = invalid
            row = { sortName: mv.studio, sortCount: 0, gm: [] }
            stuIndex[mv.studio] = row
            stuRows.Push(row)
        end if
        row.gm.Push(mv)
        end for
    end for
    kept = []
    for each row in stuRows
        if row.gm.Count() >= 6
            row.sortCount = row.gm.Count()
            kept.Push(row)
        end if
    end for
    kept = utMergeSortUt(kept, "countName")
    for each row in kept
        pool = []
        for each mv in row.gm
            pool.Push(utMoviePoolItem(mv, base))
        end for
        utAddChannel(raw, utRawChannel("studio-" + utSlug(row.sortName), row.sortName, "studio", iplIntStr(row.gm.Count()) + " films", pool, false, false))
    end for
    colRows = []
    colIndex = {}
    for each mv in movies
        for __once16 = 0 to 0
        if hmTrim(mv.collection) = "" then exit for
        row = colIndex[mv.collection]
        if row = invalid
            row = { sortName: mv.collection, sortCount: 0, gm: [] }
            colIndex[mv.collection] = row
            colRows.Push(row)
        end if
        row.gm.Push(mv)
        end for
    end for
    kept = []
    for each row in colRows
        if row.gm.Count() >= 3
            row.sortCount = row.gm.Count()
            kept.Push(row)
        end if
    end for
    kept = utMergeSortUt(kept, "countName")
    for each row in kept
        sorted = []
        for each mv in row.gm
            y = mv.year
            if y < 0 then y = 0
            sorted.Push({ sortYear: y, mv: mv })
        end for
        sorted = utMergeSortUt(sorted, "yearAsc")
        pool = []
        for each entry in sorted
            pool.Push(utMoviePoolItem(entry.mv, base))
        end for
        utAddChannel(raw, utRawChannel("collection-" + utSlug(row.sortName), utStripCollectionSuffix(row.sortName), "collection", iplIntStr(row.gm.Count()) + " films, in order", pool, false, true))
    end for

    ' 7b. Studio collections switched into the guide
    movieById = hmCatalogIndexById(movies)
    showById = hmCatalogIndexById(shows)
    for each col in guideCollections
        for __once17 = 0 to 0
        if not col.forGuide then exit for
        pool = []
        if col.mediaType = "movie"
            sorted = []
            for each mid_ in col.members
                mv = movieById[hmIdStr(mid_)]
                if mv <> invalid
                    y = mv.year
                    if y < 0 then y = 0
                    sorted.Push({ sortYear: y, mv: mv })
                end if
            end for
            sorted = utMergeSortUt(sorted, "yearAsc")
            for each entry in sorted
                pool.Push(utMoviePoolItem(entry.mv, base))
            end for
        else
            for each mid_ in col.members
                show = showById[hmIdStr(mid_)]
                if show <> invalid
                    for each e in episodesByShow[show.idStr]
                        pool.Push(e)
                    end for
                end if
            end for
        end if
        if pool.Count() >= 2
            playable = utPlayablePool(pool)
            if playable.Count() >= 2
                cleanName = utStripCollectionSuffix(col.name)
                if hmTrim(cleanName) = "" then cleanName = col.name
                blurb = col.summary
                if hmTrim(blurb) = ""
                    if col.mediaType = "movie"
                        blurb = iplIntStr(playable.Count()) + " films, in order"
                    else
                        blurb = iplIntStr(col.members.Count()) + " curated shows"
                    end if
                end if
                raw.Push(utRawChannel("studio-col-" + col.idStr, cleanName, "collection", blurb, playable, false, col.mediaType = "movie"))
            end if
        end if
        end for
    end for

    ' 8. Playlists
    for each pl in playlistDetails
        pool = []
        for each t in pl.songs
            for __once18 = 0 to 0
            if t.trackId < 0 then exit for
            durMs = 210000&
            if t.durationMs >= 0& then durMs = t.durationMs
            art = ""
            if t.albumId > 0 then art = hmAlbumArtwork(base, t.albumId)
            detail = -1
            if t.albumId > 0 then detail = t.albumId
            pool.Push({
                key: "track:" + t.trackIdStr,
                itemType: "track",
                itemId: t.trackIdStr,
                detailId: detail,
                title: t.title,
                subtitle: t.artist,
                seconds: int(durMs \ 1000&),
                posterUrl: art,
                backdropUrl: art,
                year: 0,
                rating: 0.0
            })
            end for
        end for
        utAddChannel(raw, utRawChannel("playlist-" + pl.idStr, pl.name, "playlist", "your playlist · " + iplIntStr(pool.Count()) + " songs", pool, true, false))
    end for

    ' 9. Server music channels
    for each mc in musicChannels
        pool = []
        for each t in mc.trackItems
            art = ""
            if t.albumId > 0 then art = hmAlbumArtwork(base, t.albumId)
            detail = -1
            if t.albumId > 0 then detail = t.albumId
            pool.Push({
                key: "track:" + iplIntStr(t.id),
                itemType: "track",
                itemId: iplIntStr(t.id),
                detailId: detail,
                title: t.title,
                subtitle: t.artist,
                seconds: t.seconds,
                posterUrl: art,
                backdropUrl: art,
                year: 0,
                rating: 0.0
            })
        end for
        isVibe = LCase(mc.kind) = "vibe"
        kind = "music"
        if isVibe then kind = "vibe"
        blurb = iplIntStr(mc.count) + " songs"
        if isVibe then blurb = blurb + " · by mood"
        utAddChannel(raw, utRawChannel(mc.id, mc.name, kind, blurb, pool, true, false))
    end for

    ' 10. Saved channels
    showTitleById = {}
    for each show in shows
        showTitleById[show.idStr] = show.title
    end for
    for each saved in savedChannels
        spec = saved.spec
        pool = utSpecPool(spec, catalog, episodesByShow, homeItems, nowMs, base)
        st = ""
        if spec.hasShow and showTitleById.DoesExist(iplIntStr(spec.show)) then st = showTitleById[iplIntStr(spec.show)]
        name = spec.name
        if hmTrim(name) = "" then name = "Custom Channel"
        kind = "rule"
        if saved.scope = "server" then kind = "server"
        ordered = spec.order = "in_order" or spec.hasShow
        utAddChannel(raw, utRawChannel("made-" + saved.id, name, kind, utSpecBlurb(spec, st), pool, false, ordered))
    end for
    return raw
end function

function utGenreCi(genres as object, want as string) as boolean
    lw = LCase(want)
    for each g in genres
        if LCase(g) = lw then return true
    end for
    return false
end function

' --------------------------------------------- scheduler

function utPremieresByChannel(premieres as object, rawDistinct as object, base as string) as object
    ' premieresByChannel (GuideScreen.kt:169): hosts are
    ' the raw channels that are not music and not ordered
    ' — lineup-hidden ones included.
    hosts = {}
    for each c in rawDistinct
        if not c.isMusic and not c.ordered then hosts[c.id] = true
    end for
    out = {}
    for each p in premieres
        for __once19 = 0 to 0
        home = ""
        for each h in p.homes
            if hosts.DoesExist(h)
                home = h
                exit for
            end if
        end for
        if home = "" then exit for
        if p.seconds <= 0 then exit for
        isShow = p.kind = "episode"
        owner = p.id
        if isShow and p.hasShowId then owner = p.showId
        poster = ""
        if p.hasPoster
            if isShow then poster = hmShowPoster(base, owner) else poster = hmMoviePoster(base, owner)
        end if
        itemType = "movie"
        if isShow then itemType = "episode"
        item = {
            key: p.key,
            itemType: itemType,
            itemId: iplIntStr(p.id),
            detailId: owner,
            title: p.title,
            subtitle: p.subtitle,
            seconds: p.seconds,
            posterUrl: poster,
            backdropUrl: poster,
            year: 0,
            rating: 0.0
        }
        list = out[home]
        if list = invalid then list = []
        list.Push({ atMs: p.atMs, item: item })
        out[home] = list
        end for
    end for
    return out
end function

function utRotatedNew(subPool as object, seed as longinteger, salt as longinteger, channelId as string, dayStamp as string) as object
    ' makeRotatedShowDrawer: episodes grouped by show;
    ' non-episodes form "__other__". Fewer than 2 shows
    ' degrades to a plain seeded drawer.
    byShow = {}
    showKeys = []
    nonEpisodes = []
    for each item in subPool
        if item.itemType = "episode"
            if item.detailId >= 0
                sk = "/player/tv/" + iplIntStr(item.detailId)
            else
                sk = item.title
            end if
            list = byShow[sk]
            if list = invalid
                list = []
                showKeys.Push(sk)
            end if
            list.Push(item)
            byShow[sk] = list
        else
            nonEpisodes.Push(item)
        end if
    end for
    if showKeys.Count() < 2
        return { mode: "seeded", drawer: utDrawerNew(subPool, seed, salt) }
    end if
    queues = {}
    queueIdx = {}
    for each sk in showKeys
        eps = byShow[sk]
        startOffset = int(utFnv1a(channelId + "|" + sk + "|" + dayStamp) mod eps.Count())
        queues[sk] = eps
        queueIdx[sk] = startOffset
    end for
    if nonEpisodes.Count() > 0
        shuffled = utSeededShuffle(nonEpisodes, utU32(seed + salt + 31337&))
        queues["__other__"] = shuffled
        queueIdx["__other__"] = 0
        showKeys.Push("__other__")
    end if
    return {
        mode: "rotated",
        queues: queues,
        queueIdx: queueIdx,
        showKeys: showKeys,
        roundOrder: utSeededShuffle(showKeys, utU32(seed + salt)),
        pos: 0,
        round: 0,
        lastShow: "",
        seed: seed,
        salt: salt
    }
end function

function utRotatedNext(st as object) as dynamic
    if st.mode = "seeded" then return utDrawerNext(st.drawer)
    if st.pos >= st.roundOrder.Count()
        st.round = st.round + 1
        nextOrder = utSeededShuffle(st.showKeys, utU32(st.seed + st.salt + st.round * 997&))
        if nextOrder.Count() > 1 and nextOrder[0] = st.lastShow
            tmp = nextOrder[0]
            nextOrder[0] = nextOrder[1]
            nextOrder[1] = tmp
        end if
        st.roundOrder = nextOrder
        st.pos = 0
    end if
    sk = st.roundOrder[st.pos]
    st.pos = st.pos + 1
    st.lastShow = sk
    list = st.queues[sk]
    cur = st.queueIdx[sk]
    item = list[cur mod list.Count()]
    st.queueIdx[sk] = (cur + 1) mod list.Count()
    return item
end function

function utFindYear(text as string) as integer
    ' the scheduler's year regex \b(19[5-9]\d|20[0-2]\d)\b
    ' over "<subtitle> <title>": the first 4-digit run at
    ' a word boundary in 1950-1999 or 2000-2029.
    n = len(text)
    i = 1
    while i + 3 <= n
        c = mid(text, i, 1)
        if c >= "0" and c <= "9"
            runLen = 0
            j = i
            while j <= n
                cj = mid(text, j, 1)
                if cj >= "0" and cj <= "9"
                    runLen = runLen + 1
                    j = j + 1
                else
                    exit while
                end if
            end while
            if runLen = 4
                beforeOk = true
                if i > 1
                    pb = mid(text, i - 1, 1)
                    if utIsWordChar(pb) then beforeOk = false
                end if
                afterOk = true
                if j <= n
                    ab = mid(text, j, 1)
                    if utIsWordChar(ab) then afterOk = false
                end if
                if beforeOk and afterOk
                    v = utDigits(text, i, 4)
                    if (v >= 1950 and v <= 1999) or (v >= 2000 and v <= 2029) then return v
                end if
            end if
            i = j
        else
            i = i + 1
        end if
    end while
    return -1
end function

function utIsWordChar(c as string) as boolean
    return (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9") or c = "_"
end function

function utInferChannelEra(cid as string) as string
    low = LCase(cid)
    if instr(1, low, "1970") > 0 or instr(1, low, "70s") > 0 then return "70s"
    if instr(1, low, "1980") > 0 or instr(1, low, "80s") > 0 then return "80s"
    if instr(1, low, "1990") > 0 or instr(1, low, "90s") > 0 then return "90s"
    if instr(1, low, "2000") > 0 or instr(1, low, "00s") > 0 then return "2000s"
    if instr(1, low, "kid") > 0 or instr(1, low, "animat") > 0 or instr(1, low, "family") > 0 then return "kids"
    if instr(1, low, "horror") > 0 or instr(1, low, "late") > 0 or instr(1, low, "thriller") > 0 then return "horror"
    return "mix"
end function

function utEraForYear(y as integer) as string
    if y >= 1970 and y <= 1979 then return "70s"
    if y >= 1980 and y <= 1989 then return "80s"
    if y >= 1990 and y <= 1999 then return "90s"
    if y >= 2000 and y <= 2011 then return "2000s"
    return ""
end function

sub utPremiereNow(st as object)
    while st.nextPremiere < st.dayPremieres.Count() and st.dayPremieres[st.nextPremiere].atMs <= st.cursor * 1.0
        slot = st.dayPremieres[st.nextPremiere]
        st.nextPremiere = st.nextPremiere + 1
        secs = slot.item.seconds
        if secs > 21600 then secs = 21600
        art = slot.item.backdropUrl
        if art = "" then art = slot.item.posterUrl
        st.out.Push({
            itemType: slot.item.itemType,
            itemId: slot.item.itemId,
            detailId: slot.item.detailId,
            title: slot.item.title,
            subtitle: slot.item.subtitle,
            artworkUrl: art,
            startSec: st.cursor \ 1000&,
            endSec: (st.cursor + secs * 1000&) \ 1000&,
            premiere: true
        })
        st.cursor = st.cursor + secs * 1000&
    end while
end sub

sub utPlaceCommercialBreak(st as object, afterItem as object)
    cfg = st.commercials
    if cfg = invalid then return
    clips = cfg.clips
    if clips.Count() = 0 then return
    if st.cursor >= st.dayEndMs then return
    itemYear = utFindYear(afterItem.subtitle + " " + afterItem.title)
    yearEra = ""
    if cfg.era = "auto" and itemYear >= 0 then yearEra = utEraForYear(itemYear)
    targetEra = cfg.era
    if cfg.era = "auto"
        if yearEra <> "" then targetEra = yearEra else targetEra = utInferChannelEra(st.channelId)
    end if
    brkSeed = utFnv1a(st.channelId + "|" + st.dayStamp + "|brk|" + vxLongToStr(st.cursor))
    closeYear = []
    if cfg.era = "auto" and itemYear >= 0 and yearEra <> ""
        for each c in clips
            if c.hasYear and abs(c.year - itemYear) <= 4 then closeYear.Push(c)
        end for
    end if
    exactEra = []
    for each c in clips
        if c.era = targetEra then exactEra.Push(c)
    end for
    tiers = [closeYear, exactEra, clips]
    targetCount = 3
    budget = 120
    if cfg.mode = "short"
        targetCount = 2
        budget = 65
    end if
    orderedSpots = []
    seenIds = {}
    for ti = 0 to 1
        shuf = utSeededShuffle(tiers[ti], utU32(brkSeed + ti * 7919&))
        for each c in shuf
            if not seenIds.DoesExist(c.id)
                seenIds[c.id] = true
                orderedSpots.Push(c)
            end if
        end for
    end for
    ' The pick is greedy in freshFirst order, and freshFirst opens
    ' with the fresh spots of the first two tiers: when those alone
    ' fill the break, the whole-library third shuffle can't change
    ' the result, so it is skipped (it was most of the guide's
    ' build time on the TV, Dec 11 2026). Same picks either way.
    freshFirst = []
    for each c in orderedSpots
        if not st.lastBreakIds.DoesExist(c.id) then freshFirst.Push(c)
    end for
    chosen = utChooseBreakSpots(freshFirst, targetCount, budget)
    if chosen.Count() < targetCount
        shuf = utSeededShuffle(tiers[2], utU32(brkSeed + 2 * 7919&))
        for each c in shuf
            if not seenIds.DoesExist(c.id)
                seenIds[c.id] = true
                orderedSpots.Push(c)
            end if
        end for
        freshFirst = []
        for each c in orderedSpots
            if not st.lastBreakIds.DoesExist(c.id) then freshFirst.Push(c)
        end for
        for each c in orderedSpots
            if st.lastBreakIds.DoesExist(c.id) then freshFirst.Push(c)
        end for
        chosen = utChooseBreakSpots(freshFirst, targetCount, budget)
    end if
    if chosen.Count() = 0 then return
    st.lastBreakIds = {}
    for each entry in chosen
        st.lastBreakIds[entry.clip.id] = true
    end for
    utEmitBreak(st, chosen)
end sub

' the break's greedy pick: in order, up to targetCount spots
' within the budget (a spot that would overrun is passed over)
function utChooseBreakSpots(freshFirst as object, targetCount as integer, budget as integer) as object
    chosen = []
    usedSec = 0
    for each c in freshFirst
        for __once20 = 0 to 0
        if chosen.Count() >= targetCount then exit for
        dur = c.durationSeconds
        if dur <= 0 then dur = 30
        if dur < 10 then dur = 10
        if dur > 95 then dur = 95
        if chosen.Count() > 0 and usedSec + dur > budget then exit for
        chosen.Push({ clip: c, dur: dur })
        usedSec = usedSec + dur
        end for
    end for
    return chosen
end function

' the chosen spots, back to back from the cursor
sub utEmitBreak(st as object, chosen as object)
    for each entry in chosen
        if st.cursor >= st.dayEndMs then exit for
        cEnd = st.cursor + entry.dur * 1000&
        st.out.Push({
            itemType: "commercial",
            itemId: entry.clip.id,
            detailId: -1,
            title: entry.clip.title,
            subtitle: "Commercial Break",
            artworkUrl: "",
            startSec: st.cursor \ 1000&,
            endSec: cEnd \ 1000&,
            premiere: false
        })
        st.cursor = cEnd
    end for
end sub

sub utPlaceItem(st as object, item as object)
    utPremiereNow(st)
    if st.cursor >= st.dayEndMs then return
    endMs = st.cursor + item.seconds * 1000&
    if st.nextPremiere < st.dayPremieres.Count()
        due = st.dayPremieres[st.nextPremiere]
        if due.atMs < endMs * 1.0 then endMs = muToLong(due.atMs)
    end if
    if endMs - st.cursor >= 60000&
        art = item.backdropUrl
        if art = "" then art = item.posterUrl
        st.out.Push({
            itemType: item.itemType,
            itemId: item.itemId,
            detailId: item.detailId,
            title: item.title,
            subtitle: item.subtitle,
            artworkUrl: art,
            startSec: st.cursor \ 1000&,
            endSec: endMs \ 1000&,
            premiere: false
        })
    end if
    airedSec = int((endMs - st.cursor) / 1000.0 + 0.5)
    if endMs > st.cursor then st.cursor = endMs
    if st.commercials <> invalid and st.commercials.clips.Count() > 0 and airedSec > 0
        st.contentSinceBreak = st.contentSinceBreak + airedSec
        if st.contentSinceBreak >= 300
            utPlaceCommercialBreak(st, item)
            st.contentSinceBreak = 0
        end if
    end if
    utPremiereNow(st)
end sub

function utScheduleDay(channelId as string, items as object, ordered as boolean, dayStartMs as longinteger, commercials as dynamic, slots as object, offsetMin as dynamic, stopMs = 0& as longinteger) as object
    ' scheduleDayExact: one guide day of programmes,
    ' back-to-back from guide-midnight, guard 400.
    ' stopMs (when > 0): stop placing once the cursor reaches it.
    ' Each round places only programmes starting at the cursor or
    ' later, so everything cut is at or past stopMs: the caller's
    ' window drops those anyway, the rest is identical. (A full day
    ' per channel, with a commercial break shuffle per programme,
    ' kept the guide "Tuning channels" for minutes, Dec 11 2026.)
    dayEndMs = dayStartMs + 86400000&
    stopAt = dayEndMs
    if stopMs > 0 and stopMs < dayEndMs then stopAt = stopMs
    dayStamp = utGuideDayKey(dayStartMs, offsetMin)
    seed = utFnv1a(channelId + "|" + dayStamp)
    dayPremieres = []
    for each slot in slots
        atMs = slot.atMs
        if atMs >= dayStartMs * 1.0 and atMs < dayEndMs * 1.0 and slot.item.seconds >= 60
            dayPremieres.Push(slot)
        end if
    end for
    ' stable sort by atMs (insertion on a short list)
    for i = 1 to dayPremieres.Count() - 1
        j = i
        while j > 0 and dayPremieres[j - 1].atMs > dayPremieres[j].atMs
            tmp = dayPremieres[j - 1]
            dayPremieres[j - 1] = dayPremieres[j]
            dayPremieres[j] = tmp
            j = j - 1
        end while
    end for
    st = {
        channelId: channelId,
        dayStamp: dayStamp,
        dayEndMs: dayEndMs,
        cursor: dayStartMs,
        out: [],
        dayPremieres: dayPremieres,
        nextPremiere: 0,
        commercials: commercials,
        contentSinceBreak: 0,
        lastBreakIds: {}
    }
    if commercials <> invalid and commercials.enabled <> true then st.commercials = invalid
    if ordered
        dayIndex = int(lnFloorDiv(dayStartMs, 86400000&))
        n = items.Count()
        seedVal = utFnv1a(channelId) + dayIndex * 7&
        idx = 0
        if n > 1 then idx = int(seedVal mod n)
        guard = 0
        while st.cursor < stopAt and guard < 400
            utPlaceItem(st, items[idx])
            idx = (idx + 1) mod n
            guard = guard + 1
        end while
        return st.out
    end if
    films = []
    shows = []
    for each item in items
        if item.itemType = "movie" then films.Push(item) else shows.Push(item)
    end for
    guard = 0
    if films.Count() > 0 and shows.Count() > 0
        drawFilm = utDrawerNew(films, seed, 1&)
        drawShow = utRotatedNew(shows, seed, 2&, channelId, dayStamp)
        while st.cursor < stopAt and guard < 400
            h = int(((st.cursor - dayStartMs) \ 3600000&) mod 24&)
            nxt = invalid
            if h >= 18 or h < 2
                nxt = utDrawerNext(drawFilm)
            else
                nxt = utRotatedNext(drawShow)
            end if
            if nxt = invalid then exit while
            utPlaceItem(st, nxt)
            guard = guard + 1
        end while
        return st.out
    end if
    drawAny = utRotatedNew(items, seed, 0&, channelId, dayStamp)
    while st.cursor < stopAt and guard < 400
        nxt = utRotatedNext(drawAny)
        if nxt = invalid then exit while
        utPlaceItem(st, nxt)
        guard = guard + 1
    end while
    return st.out
end function

function utScheduleVideoPrograms(channelId as string, pool as object, ordered as boolean, windowStartSec as longinteger, windowEndSec as longinteger, commercials as dynamic, slots as object, offsetMin as dynamic) as object
    ' scheduleVideoPrograms: pool prep (>= 60s, 6h clamp),
    ' then days from the guide-day before the window,
    ' clipped at each next midnight and to the window.
    items = []
    for each item in pool
        for __once21 = 0 to 0
        if item.seconds < 60 then exit for
        it = item
        if it.seconds > 21600
            it = {
                key: item.key, itemType: item.itemType, itemId: item.itemId,
                detailId: item.detailId, title: item.title, subtitle: item.subtitle,
                seconds: 21600, posterUrl: item.posterUrl, backdropUrl: item.backdropUrl,
                year: item.year, rating: item.rating
            }
        end if
        items.Push(it)
        end for
    end for
    if items.Count() = 0 or windowEndSec <= windowStartSec then return []
    fromMs = windowStartSec * 1000&
    toMs = windowEndSec * 1000&
    result = []
    dayStart = utGuideDayStartMs(fromMs, offsetMin) - 86400000&
    while dayStart < toMs
        nextDayMs = utGuideNextDayMs(dayStart, offsetMin)
        nextDaySec = nextDayMs \ 1000&
        ' a day that ends by the window's start adds nothing (its
        ' programmes are clipped at its end): don't schedule it
        programs = []
        if nextDaySec > windowStartSec then programs = utScheduleDay(channelId, items, ordered, dayStart, commercials, slots, offsetMin, toMs)
        for each p in programs
            if p.startSec >= nextDaySec then exit for
            clippedEnd = p.endSec
            if clippedEnd > nextDaySec then clippedEnd = nextDaySec
            if clippedEnd > windowStartSec and p.startSec < windowEndSec
                q = p
                q.endSec = clippedEnd
                result.Push(q)
            end if
        end for
        dayStart = nextDayMs
    end while
    return result
end function

function utScheduleMusicBlocks(channel as object, windowStartSec as longinteger, windowEndSec as longinteger, offsetMin as dynamic) as object
    ' scheduleMusicBlocks: the video scheduler over the
    ' track pool (no commercials, no premieres), merged
    ' into blocks of at least 1800s.
    raw = utScheduleVideoPrograms(channel.id, channel.pool, false, windowStartSec, windowEndSec, invalid, [], offsetMin)
    return utMusicBlocksFrom(channel, raw)
end function

function utMusicBlocksFrom(channel as object, raw as object) as object
    ' the grid's blocks of a music channel's run (raw:
    ' its tracks in airing order, scheduled here or on
    ' the server): at least 1800s each, titled by the
    ' channel, subtitled by up to two artists.
    if raw.Count() = 0 then return []
    blocks = []
    current = []
    for each p in raw
        if current.Count() = 0
            current = [p]
            blocks.Push(current)
        else
            lastP = current[current.Count() - 1]
            firstP = current[0]
            if lastP.endSec <> p.startSec or (lastP.endSec - firstP.startSec) >= 1800&
                current = [p]
                blocks.Push(current)
            else
                current.Push(p)
            end if
        end if
    end for
    out = []
    for each block in blocks
        lead = block[0]
        lastP = block[block.Count() - 1]
        artists = []
        seen = {}
        for each p in block
            a = hmTrim(p.subtitle)
            if a <> "" and not seen.DoesExist(a)
                seen[a] = true
                artists.Push(a)
            end if
        end for
        subTxt = channel.blurb
        if artists.Count() = 1
            subTxt = artists[0]
        else if artists.Count() = 2
            subTxt = artists[0] + ", " + artists[1]
        else if artists.Count() > 2
            subTxt = artists[0] + ", " + artists[1] + " and " + iplIntStr(artists.Count() - 2) + " more"
        end if
        out.Push({
            itemType: "track",
            itemId: lead.itemId,
            detailId: lead.detailId,
            title: channel.name,
            subtitle: subTxt,
            artworkUrl: lead.artworkUrl,
            startSec: lead.startSec,
            endSec: lastP.endSec,
            premiere: false
        })
    end for
    return out
end function

function utFinishChannels(raw as object, lineup as object, premieres as object, commercials as dynamic, windowStartSec as longinteger, windowEndSec as longinteger, offsetMin as dynamic, base as string) as object
    ' Construction step 11: distinctBy id, the lineup
    ' (order / rename / hide), kind-order numbering from
    ' 101, and the per-channel schedule for the window.
    ' Split in two so the guide task can publish the first
    ' channels while the rest schedule (utFinishPrep /
    ' utFinishOne); this is the whole-list form.
    prep = utFinishPrep(raw, lineup, premieres, base)
    out = []
    for i = 0 to prep.numbered.Count() - 1
        out.Push(utFinishOne(prep, i, commercials, windowStartSec, windowEndSec, offsetMin))
    end for
    return out
end function

' the channel list in final (numbered) order + the premiere slots
function utFinishPrep(raw as object, lineup as object, premieres as object, base as string) as object
    distinct = []
    seenIds = {}
    for each c in raw
        if not seenIds.DoesExist(c.id)
            seenIds[c.id] = true
            distinct.Push(c)
        end if
    end for
    slotsByChannel = utPremieresByChannel(premieres, distinct, base)
    lineupPos = {}
    lineupById = {}
    for i = 0 to lineup.Count() - 1
        lineupPos[lineup[i].channelId] = i
        lineupById[lineup[i].channelId] = lineup[i]
    end for
    lined = []
    for i = 0 to distinct.Count() - 1
        c = distinct[i]
        lpos = 1073741824
        if lineupPos.DoesExist(c.id) then lpos = lineupPos[c.id]
        lined.Push({ sp: lpos, si: i, ch: c })
    end for
    lined = utMergeSortUt(lined, "posIdx")
    kept = []
    for each entry in lined
        for __once22 = 0 to 0
        c = entry.ch
        le = lineupById[c.id]
        if le <> invalid and le.hidden then exit for
        if le <> invalid and le.hasName and hmTrim(le.name) <> "" then c.name = le.name
        kept.Push(c)
        end for
    end for
    numbered = []
    for i = 0 to kept.Count() - 1
        numbered.Push({ sp: utKindOrdinal(kept[i].kind), si: i, ch: kept[i] })
    end for
    numbered = utMergeSortUt(numbered, "posIdx")
    return { numbered: numbered, slotsByChannel: slotsByChannel }
end function

' channel i of utFinishPrep's order, scheduled for the window
function utFinishOne(prep as object, i as integer, commercials as dynamic, windowStartSec as longinteger, windowEndSec as longinteger, offsetMin as dynamic) as object
        slotsByChannel = prep.slotsByChannel
        c = prep.numbered[i].ch
        mosaic = []
        seenArt = {}
        for each item in c.pool
            if item.posterUrl <> "" and not seenArt.DoesExist(item.posterUrl)
                seenArt[item.posterUrl] = true
                mosaic.Push(item.posterUrl)
                if mosaic.Count() >= 4 then exit for
            end if
        end for
        progs = []
        musicPool = []
        if c.isMusic
            progs = utScheduleMusicBlocks(c, windowStartSec, windowEndSec, offsetMin)
            musicPool = c.pool
        else
            slots = []
            if not c.ordered and slotsByChannel.DoesExist(c.id) then slots = slotsByChannel[c.id]
            progs = utScheduleVideoPrograms(c.id, c.pool, c.ordered, windowStartSec, windowEndSec, commercials, slots, offsetMin)
        end if
        return {
            id: c.id,
            number: 101 + i,
            name: c.name,
            kind: c.kind,
            kindLabel: utKindLabel(c.kind),
            blurb: c.blurb,
            isMusic: c.isMusic,
            ordered: c.ordered,
            mosaic: mosaic,
            programs: progs,
            musicPool: musicPool,
            liveTvChannelId: ""
        }
end function

function utStationLogo(base as string, url as string) as string
    ' a station's logo from a tuner or a playlist is mostly a
    ' plain http address in the home network, out of reach
    ' when the Roku isn't at home: the server fetches those
    t = hmTrim(url)
    if lcase(left(t, 7)) = "http://"
        if base <> "" and lcase(left(t, len(base) + 1)) = lcase(base + "/") then return t
        return base + "/api/image-proxy?url=" + t.EncodeUriComponent()
    end if
    return hmResolveArtwork(base, t)
end function

function utStationText(name as string) as string
    ' a station without a logo, in short ("AMC East HD" is
    ' AMC), as the web guide writes it
    words = []
    for each w in hmTrim(name).Split(" ")
        low = lcase(w)
        if w <> "" and low <> "east" and low <> "west" and low <> "hd" and low <> "sd" and low <> "us" then words.Push(w)
    end for
    if words.Count() = 0 then return ucase(left(hmTrim(name), 6))
    if len(words[0]) <= 6 then return ucase(words[0])
    return ucase(left(words[0], 5))
end function

function utBuildLiveChannels(channels as object, programsById as object, windowStartSec as longinteger, windowEndSec as longinteger, base as string) as object
    ' GuidePreload.liveTvFor: real Live TV channels,
    ' prepended before the synthetic lineup. Number =
    ' guide_number up to the first ".", else index + 1.
    out = []
    idx = 0
    for each ch in channels
        idx = idx + 1
        num = idx
        if ch.guideNumber <> ""
            head = ch.guideNumber
            dot = instr(1, head, ".")
            if dot > 0 then head = left(head, dot - 1)
            parsed = utPrimInt(head)
            if parsed <> invalid then num = parsed
        end if
        blurbParts = []
        if ch.groupTitle <> "" then blurbParts.Push(ch.groupTitle)
        if ch.sourceName <> "" then blurbParts.Push(ch.sourceName)
        blurb = hmJoinParts(blurbParts, " · ")
        if blurb = "" then blurb = "Live TV"
        logo = utStationLogo(base, ch.logoUrl)
        progs = []
        rawProgs = programsById[ch.id]
        if rawProgs <> invalid
            for each rp in rawProgs
                title = rp.title
                if title = "" then title = ch.name
                subTxt = rp.subtitle
                if subTxt = "" then subTxt = ch.groupTitle
                progs.Push({
                    itemType: "live_tv",
                    itemId: ch.id,
                    detailId: -1,
                    title: title,
                    subtitle: subTxt,
                    artworkUrl: logo,
                    startSec: int(rp.startTs) * 1&,
                    endSec: int(rp.endTs) * 1&,
                    premiere: false
                })
            end for
        end if
        if progs.Count() = 0
            subTxt = ch.sourceName
            if subTxt = "" then subTxt = ch.groupTitle
            if subTxt = "" then subTxt = "Live TV"
            progs.Push({
                itemType: "live_tv",
                itemId: ch.id,
                detailId: -1,
                title: ch.name,
                subtitle: subTxt,
                artworkUrl: logo,
                startSec: windowStartSec,
                endSec: windowEndSec,
                premiere: false
            })
        end if
        mosaic = []
        if logo <> "" then mosaic.Push(logo)
        out.Push({
            id: "livetv:" + ch.id,
            number: num,
            name: ch.name,
            kind: "livetv",
            kindLabel: "Live TV",
            blurb: blurb,
            isMusic: false,
            ordered: false,
            mosaic: mosaic,
            programs: progs,
            musicPool: [],
            liveTvChannelId: ch.id,
            station: utStationText(ch.name),
            groups: utSplitGroups(ch.groupTitle)
        })
    end for
    return out
end function

' --------------------------------------------- guide view

function utSplitGroups(groupTitle as dynamic) as object
    ' a playlist's group-title, split on ';' as the server does
    out = []
    if groupTitle = invalid or groupTitle = "" then return out
    for each g in groupTitle.Split(";")
        t = g.Trim()
        if t <> "" then out.Push(t)
    end for
    return out
end function

function utParseTuneSession(data as dynamic) as object
    ' tuneLiveTvChannel's decode (PlayerApiClient):
    ' LiveTvTuneEnvelope {session, message, error}; a
    ' null session throws, so the hand-off reads Error
    ' and nothing plays. {ok, playlistUrl} here.
    out = { ok: false, playlistUrl: "" }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("session") then return out
    sess = data.session
    if sess = invalid or rkType(sess) <> "roAssociativeArray" then return out
    urlF = lnStrField(sess, "playlist_url")
    if not urlF.ok or not urlF.present then return out
    out.ok = true
    out.playlistUrl = urlF.value
    return out
end function

function utGuideLivePlayable(channel as object, progTitle as string, playlistUrl as string) as object
    ' tuneInChannel's live hand-off (GuideScreen): the
    ' tuned session's playlist URL, LIVE subtitle, no
    ' resume / duration, the guide channel fields.
    art = ""
    if channel.mosaic.Count() > 0 then art = channel.mosaic[0]
    return {
        itemType: "live_tv",
        itemId: channel.liveTvChannelId,
        title: progTitle,
        subtitle: "LIVE · CH " + iplIntStr(channel.number) + " " + channel.name,
        artwork: art,
        streamUrl: playlistUrl,
        resumeMs: 0&,
        durationMs: 0&,
        parentId: "",
        isLiveGuide: true,
        channelId: channel.id,
        channelName: channel.name,
        channelNumber: channel.number
    }
end function

function utGuideTrackPlayable(base as string, channel as object, item as object) as object
    ' one track of tuneInChannel's music queue: the
    ' track's own subtitle plus the channel tag.
    return {
        itemType: "track",
        itemId: item.itemId,
        title: item.title,
        subtitle: item.subtitle + " · CH " + iplIntStr(channel.number) + " " + channel.name,
        artwork: item.posterUrl,
        streamUrl: hmStreamUrl(base, "track", item.itemId),
        resumeMs: 0&,
        durationMs: 0&,
        parentId: "",
        isLiveGuide: true,
        channelId: channel.id,
        channelName: channel.name,
        channelNumber: channel.number
    }
end function

function utGuideMusicPlayables(base as string, channel as object, activeItemId as string) as object
    ' tuneInChannel's music queue: the channel pool
    ' rotated to start at the active track (an absent
    ' active track starts at the top), the first 60.
    pool = channel.musicPool
    out = []
    if pool.Count() = 0 then return out
    startIdx = 0
    for i = 0 to pool.Count() - 1
        if pool[i].itemId = activeItemId
            startIdx = i
            exit for
        end if
    end for
    n = pool.Count()
    take = n
    if take > 60 then take = 60
    for k = 0 to take - 1
        out.Push(utGuideTrackPlayable(base, channel, pool[(startIdx + k) mod n]))
    end for
    return out
end function

function utGuideProgramPlayable(base as string, channel as object, p as object, resumeMs as longinteger) as object
    ' one programme of tuneInChannel's video hand-off:
    ' "CH <n> · <name>", or the commercial-break form;
    ' duration is the programme's own span.
    subTxt = "CH " + iplIntStr(channel.number) + " · " + channel.name
    if p.itemType = "commercial" then subTxt = "Commercial Break · CH " + iplIntStr(channel.number) + " " + channel.name
    durMs = (p.endSec - p.startSec) * 1000&
    if durMs < 0 then durMs = 0&
    return {
        itemType: p.itemType,
        itemId: p.itemId,
        title: p.title,
        subtitle: subTxt,
        artwork: p.artworkUrl,
        streamUrl: hmStreamUrl(base, p.itemType, p.itemId),
        resumeMs: resumeMs,
        durationMs: durMs,
        parentId: "",
        isLiveGuide: true,
        channelId: channel.id,
        channelName: channel.name,
        channelNumber: channel.number
    }
end function

function utGuideVideoHandOff(base as string, channel as object, active as object, nowSec as longinteger) as object
    ' tuneInChannel's video hand-off: the active
    ' programme first (resumed at the offset into it
    ' when it is on now, from the top otherwise), then
    ' the programmes that start at or after its end,
    ' the first 18, as the queue.
    offsetMs = 0&
    if nowSec >= active.startSec and nowSec < active.endSec then offsetMs = (nowSec - active.startSec) * 1000&
    queue = []
    for each p in channel.programs
        if p.startSec >= active.endSec
            queue.Push(utGuideProgramPlayable(base, channel, p, 0&))
            if queue.Count() >= 18 then exit for
        end if
    end for
    return { primary: utGuideProgramPlayable(base, channel, active, offsetMs), queue: queue }
end function

' A guide channel moving on (GuideOnAir.next on Android, the
' web's retuneIfDrifted): when a programme ends, what airs now
' on the channel's clock and how far in. A queue plays whole
' files back to back and every load starts a few seconds late,
' so a channel left on fell behind the guide, and the queue the
' tune handed over ran out after the guide window (three hours
' or so) and the channel stopped. Asking the server's schedule
' at each change keeps it on the minute and never runs out.
' raw: one channel of GET /guide/schedule. finishedType/Id: the
' programme that just ended. invalid: nothing to play from it.
function utGuideOnAirRequest(base as string, raw as dynamic, baseSec as longinteger, nowSec as longinteger, finishedType as string, finishedId as string) as dynamic
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    ch = utServerChannel(raw, baseSec, base)
    if ch.id = "" or ch.isMusic then return invalid
    progs = ch.programs
    pick = -1
    offsetMs = 0&
    onIdx = -1
    for i = 0 to progs.Count() - 1
        if nowSec >= progs[i].startSec and nowSec < progs[i].endSec
            onIdx = i
            exit for
        end if
    end for
    if onIdx < 0
        ' a gap in the schedule: the next thing on, from its top
        for i = 0 to progs.Count() - 1
            if progs[i].startSec > nowSec
                pick = i
                exit for
            end if
        end for
    else
        onP = progs[onIdx]
        ' the one that just ended is still on for a moment (its
        ' file ran a little short of its slot), or what's on is
        ' nearly over (15 s): the one after it, from its top
        justPlayed = (onP.itemType = finishedType and onP.itemId = finishedId)
        if justPlayed or onP.endSec - nowSec <= 15&
            if onIdx + 1 < progs.Count() then pick = onIdx + 1
        else
            pick = onIdx
            into = nowSec - onP.startSec
            ' a load's own few seconds start from the top
            if into > 5& then offsetMs = into * 1000&
        end if
    end if
    if pick < 0 then return invalid
    active = progs[pick]
    queue = []
    for i = pick + 1 to progs.Count() - 1
        if progs[i].startSec >= active.endSec
            queue.Push(utGuideProgramPlayable(base, ch, progs[i], 0&))
            if queue.Count() >= 18 then exit for
        end if
    end for
    return muPlayRequest(utGuideProgramPlayable(base, ch, active, offsetMs), queue, "watch")
end function

function utGuideCurrentProgram(channel as object, nowSec as longinteger) as dynamic
    for each p in channel.programs
        if nowSec >= p.startSec and nowSec < p.endSec then return p
    end for
    return invalid
end function

function utGuideNextProgram(channel as object, nowSec as longinteger) as dynamic
    cur = utGuideCurrentProgram(channel, nowSec)
    if cur = invalid then return invalid
    for each p in channel.programs
        if p.startSec >= cur.endSec then return p
    end for
    return invalid
end function

function utGuideMatchesQuery(channel as object, query as string) as boolean
    q = LCase(hmTrim(query))
    if q = "" then return true
    allDigits = true
    for i = 1 to len(q)
        c = mid(q, i, 1)
        if c < "0" or c > "9" then allDigits = false
    end for
    if allDigits
        return left(iplIntStr(channel.number), len(q)) = q
    end if
    if instr(1, LCase(channel.name), q) > 0 then return true
    if instr(1, LCase(channel.blurb), q) > 0 then return true
    for each p in channel.programs
        if instr(1, LCase(p.title), q) > 0 then return true
    end for
    return false
end function

function utGuideMatchesFilter(channel as object, filterKey as string, favorites as object) as boolean
    if filterKey = "all" then return true
    if filterKey = "favorites"
        for each f in favorites
            if f = channel.id then return true
        end for
        return false
    end if
    if filterKey = "video" then return not channel.isMusic
    if filterKey = "music" then return channel.isMusic
    if filterKey = "kids" then return utIsKidsChannel(channel)
    return true
end function

function utIsKidsChannel(channel as object) as boolean
    ' the Kids tab: the kids channels, a kids-only rule, TMDB's Kids genre,
    ' and live stations and networks made for kids. the same rule as the
    ' web guide (channels.ts isKidsChannel) and the app (GuideScreen.kt).
    ' Nick at Nite is Nickelodeon's grown-up night block; a "family" group
    ' is Hallmark as often as cartoons, so it doesn't count
    kind = channel.kind
    if kind = "kids" then return true
    ' "Christmas for kids", not every Christmas film
    if kind = "season" then return Right(channel.id, 5) = "-kids"
    if kind = "rule" then return instr(1, LCase(channel.blurb), "kids") > 0
    if kind = "genre" then return LCase(channel.name.Trim()) = "kids"
    if kind <> "livetv" and kind <> "network" then return false
    notKids = CreateObject("roRegex", "\bnick at nite\b|\badult ?swim\b", "i")
    if notKids.IsMatch(channel.name) then return false
    kidsNet = CreateObject("roRegex", "\b(nick(elodeon)?( jr\.?)?|nicktoons|teennick|disney( channel| junior| jr\.?| xd)|cartoon ?network|cartoonito|boomerang|pbs kids|universal kids|sprout|discovery family|baby ?tv|babyfirst|duck ?tv|cbeebies|cbbc|treehouse|ytv|teletoon|nat ?geo kids|kidz|kids)\b", "i")
    if kidsNet.IsMatch(channel.name) then return true
    if kind <> "livetv" then return false
    kidsGroup = CreateObject("roRegex", "\b(kids?|children'?s?|cartoons?|preschool|animation)\b", "i")
    groups = channel.groups
    if groups = invalid then return false
    for each g in groups
        if kidsGroup.IsMatch(g) then return true
    end for
    return false
end function

function utGuideSections(channels as object, filterKey as string, favorites as object, query as string) as object
    ' The display sections: a Favorites section first
    ' (filter ALL + a non-empty favourites list, in
    ' favourites order, query-filtered only), then one
    ' section per kind in enum order. shownCount excludes
    ' the Favorites section.
    sections = []
    shownCount = 0
    if filterKey = "all" and favorites.Count() > 0
        favChs = []
        byId = {}
        for each c in channels
            byId[c.id] = c
        end for
        for each fid in favorites
            c = byId[fid]
            if c <> invalid and utGuideMatchesQuery(c, query) then favChs.Push(c)
        end for
        if favChs.Count() > 0 then sections.Push({ key: "favorites", label: "Favorites", channels: favChs })
    end if
    for each kind in utKindOrder()
        group = []
        for each c in channels
            for __once23 = 0 to 0
            if c.kind <> kind then exit for
            if not utGuideMatchesFilter(c, filterKey, favorites) then exit for
            if not utGuideMatchesQuery(c, query) then exit for
            group.Push(c)
            end for
        end for
        if group.Count() > 0
            sections.Push({ key: kind, label: utKindLabel(kind), channels: group })
            shownCount = shownCount + group.Count()
        end if
    end for
    return { sections: sections, shownCount: shownCount }
end function

function utGuideProgramLabel(p as object) as string
    if p.premiere then return "NEW · " + p.title
    return p.title
end function

' --------------------------------------------- watchlist

function utParseMetaStrict(raw as dynamic) as dynamic
    ' ProgressMeta (PlayerModels.kt:16): every field
    ' nullable, default null — title, subtitle, artwork,
    ' backdrop, href, parent_id, parent_title (String?),
    ' start_at (Double?). A present non-null value of the
    ' wrong type fails the decode (kotlinx).
    meta = { title: "", subtitle: "", artwork: "", backdrop: "", href: "", parentId: "", parentTitle: "", hasStartAt: false, startAt: 0.0 }
    if raw = invalid then return meta
    if rkType(raw) <> "roAssociativeArray" then return invalid
    for each key in ["title", "subtitle", "artwork", "backdrop", "href", "parent_id", "parent_title"]
        f = lnStrField(raw, key)
        if not f.ok then return invalid
        if f.present
            if key = "title" then meta.title = f.value
            if key = "subtitle" then meta.subtitle = f.value
            if key = "artwork" then meta.artwork = f.value
            if key = "backdrop" then meta.backdrop = f.value
            if key = "href" then meta.href = f.value
            if key = "parent_id" then meta.parentId = f.value
            if key = "parent_title" then meta.parentTitle = f.value
        end if
    end for
    sf = lnDoubleField(raw, "start_at")
    if not sf.ok then return invalid
    if sf.present
        meta.hasStartAt = true
        meta.startAt = sf.value
    end if
    return meta
end function

function utParseWatchlist(data as dynamic) as dynamic
    ' WatchlistEnvelope {items = []} of WatchlistItem
    ' {item_type, item_id required; meta=null;
    ' added_at=null}. One bad element fails the whole
    ' decode (kotlinx) — invalid here, and the screen
    ' treats it like Android's Error: swallowed, the
    ' empty page when nothing was loaded.
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    out = []
    if not data.DoesExist("items") or data.items = invalid then return out
    if rkType(data.items) <> "roArray" then return invalid
    for each raw in data.items
        item = utParseWatchlistItem(raw)
        if item = invalid then return invalid
        out.Push(item)
    end for
    return out
end function

function utParseWatchlistItem(raw as dynamic) as dynamic
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    typeF = lnStrField(raw, "item_type")
    idF = lnStrField(raw, "item_id")
    addF = lnDoubleField(raw, "added_at")
    if not typeF.present or not idF.present or not addF.ok then return invalid
    meta = utParseMetaStrict(raw.meta)
    if meta = invalid then return invalid
    return { itemType: typeF.value, itemId: idF.value, meta: meta }
end function

function utWatchlistTabs(items as object) as object
    ' The kind tabs, in order, each present only when its
    ' count is > 0 (except All, always present).
    counts = { all: items.Count(), movie: 0, show: 0, youtube: 0 }
    for each item in items
        if counts.DoesExist(item.itemType) then counts[item.itemType] = counts[item.itemType] + 1
    end for
    tabs = [{ key: "all", label: "All " + iplIntStr(counts.all), count: counts.all }]
    if counts.movie > 0 then tabs.Push({ key: "movie", label: "Movies " + iplIntStr(counts.movie), count: counts.movie })
    if counts.show > 0 then tabs.Push({ key: "show", label: "TV " + iplIntStr(counts.show), count: counts.show })
    if counts.youtube > 0 then tabs.Push({ key: "youtube", label: "YouTube " + iplIntStr(counts.youtube), count: counts.youtube })
    return tabs
end function

function utWatchlistTitle(item as object, movieTitles as object, showTitles as object) as string
    ' titleOf: the catalog title for a movie/show whose
    ' itemId parses as Int, else meta.title, else the
    ' raw itemId.
    if item.itemType = "movie" or item.itemType = "show"
        iid = utPrimInt(item.itemId)
        if iid <> invalid
            table = movieTitles
            if item.itemType = "show" then table = showTitles
            t = table[hmIdStr(iid)]
            if t <> invalid then return t
        end if
    end if
    if item.meta.title <> "" then return item.meta.title
    return item.itemId
end function

' a movie or show on the list by its TMDB id ("tmdb:<id>",
' #2845): not in the library yet. Its TMDB id, or invalid
' for a library title (or anything else).
function utWatchlistTmdb(item as object) as dynamic
    if item.itemType <> "movie" and item.itemType <> "show" then return invalid
    if left(item.itemId, 5) <> "tmdb:" then return invalid
    n = utPrimInt(mid(item.itemId, 6))
    if n = invalid or n <= 0 then return invalid
    return n
end function

function utWatchlistArt(item as object, base as string) as string
    ' artOf: resolve(meta.artwork), else the per-kind
    ' artwork builder (preferBackdrop = false). A title not
    ' in the library has only its saved poster: the
    ' library's artwork route has no such id.
    art = hmResolveArtwork(base, item.meta.artwork)
    if art <> "" then return art
    if utWatchlistTmdb(item) <> invalid then return ""
    return hmArtworkForItem(base, item.itemType, item.itemId, false, "")
end function

' the row's second line: "Not in your library" for a title
' saved by its TMDB id, else the item type
function utWatchlistSubtitleOf(item as object) as string
    if utWatchlistTmdb(item) <> invalid then return "Not in your library"
    return utWatchlistSubtitle(item.itemType)
end function

function utWatchlistSubtitle(itemType as string) as string
    ' the item type with its first letter upper-cased
    ' ("youtube" → "Youtube", as the code produces).
    if itemType = "" then return ""
    return UCase(left(itemType, 1)) + mid(itemType, 2)
end function

function utWatchlistVisible(items as object, filterKey as string, byTitle as boolean, movieTitles as object, showTitles as object) as object
    out = []
    for each item in items
        if filterKey = "all" or item.itemType = filterKey then out.Push(item)
    end for
    if byTitle
        decorated = []
        for each item in out
            t = LCase(utWatchlistTitle(item, movieTitles, showTitles))
            if left(t, 4) = "the " then t = mid(t, 5)
            decorated.Push({ sortKey: t, item: item })
        end for
        decorated = utMergeSortUt(decorated, "azTitle")
        out = []
        for each d in decorated
            out.Push(d.item)
        end for
    end if
    return out
end function

function utWatchlistNav(item as object, base = "" as string) as dynamic
    ' A movie/show with a parseable Int id navigates;
    ' one saved by its TMDB id opens the title page for
    ' titles not in the library (UnownedTitle, as Android's
    ' watchlist does); YouTube items (and anything else)
    ' are inert.
    if item.itemType <> "movie" and item.itemType <> "show" then return invalid
    tmdb = utWatchlistTmdb(item)
    if tmdb <> invalid
        return { destination: "UnownedTitle", id: iplIntStr(tmdb), kind: item.itemType, title: item.meta.title, year: item.meta.subtitle, subtitle: "", poster: hmResolveArtwork(base, item.meta.artwork) }
    end if
    iid = utPrimInt(item.itemId)
    if iid = invalid then return invalid
    if item.itemType = "movie" then return { destination: "MovieDetail", id: hmIdStr(iid) }
    return { destination: "ShowDetail", id: hmIdStr(iid) }
end function

' --------------------------------------------- presence

function utParseProfileRef(raw as dynamic) as dynamic
    ' SocialProfileRef {name="Someone", avatar_color=null,
    ' avatar_url=null}.
    ref = { name: "Someone", avatarColor: "", avatarUrl: "" }
    if raw = invalid then return ref
    if rkType(raw) <> "roAssociativeArray" then return invalid
    nameF = lnStrField(raw, "name")
    colF = lnStrField(raw, "avatar_color")
    urlF = lnStrField(raw, "avatar_url")
    if not nameF.ok or not colF.ok or not urlF.ok then return invalid
    if nameF.present then ref.name = nameF.value
    if colF.present then ref.avatarColor = colF.value
    if urlF.present then ref.avatarUrl = urlF.value
    return ref
end function

function utParseSession(raw as dynamic) as dynamic
    ' WatchingSession (PlayerModels.kt:1437): almost
    ' every field defaulted; a mistyped typed field
    ' fails the decode.
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    pidF = lnIntField(raw, "profile_id")
    nameF = lnStrField(raw, "profile_name")
    colF = lnStrField(raw, "avatar_color")
    youF = lnBoolField(raw, "you")
    typeF = lnStrField(raw, "item_type")
    idF = lnStrField(raw, "item_id")
    titleF = lnStrField(raw, "title")
    subF = lnStrField(raw, "subtitle")
    artF = lnStrField(raw, "artwork")
    playF = lnBoolField(raw, "playing")
    pauseF = lnBoolField(raw, "paused")
    liveF = lnBoolField(raw, "live")
    posF = lnDoubleField(raw, "position")
    durF = lnDoubleField(raw, "duration")
    posSF = lnDoubleField(raw, "position_seconds")
    durSF = lnDoubleField(raw, "duration_seconds")
    if not pidF.ok or not nameF.ok or not colF.ok or not youF.ok or not typeF.ok or not idF.ok or not titleF.ok or not subF.ok or not artF.ok or not playF.ok or not pauseF.ok or not liveF.ok or not posF.ok or not durF.ok or not posSF.ok or not durSF.ok then return invalid
    profile = utParseProfileRef(raw.profile)
    if profile = invalid then return invalid
    meta = utParseMetaStrict(raw.meta)
    if meta = invalid then return invalid
    channel = { has: false, id: "", name: "", hasNumber: false, number: 0 }
    if raw.DoesExist("channel") and raw.channel <> invalid
        ch = raw.channel
        if rkType(ch) <> "roAssociativeArray" then return invalid
        cidF = lnStrField(ch, "id")
        cnameF = lnStrField(ch, "name")
        cnumF = lnIntField(ch, "number")
        if not cidF.ok or not cnameF.ok or not cnumF.ok then return invalid
        channel.has = true
        channel.id = cidF.value
        channel.name = cnameF.value
        if cnumF.present
            channel.hasNumber = true
            channel.number = cnumF.value
        end if
    end if
    s = {
        profileId: pidF.value,
        profile: profile,
        profileName: nameF.value,
        you: youF.value,
        itemType: typeF.value,
        itemId: idF.value,
        title: titleF.value,
        subtitle: subF.value,
        hasSubtitle: subF.present,
        artwork: artF.value,
        meta: meta,
        playing: true,
        paused: pauseF.value,
        live: liveF.value,
        channel: channel,
        position: posF.value,
        hasDuration: durF.present,
        duration: durF.value,
        positionSeconds: posSF.value,
        hasDurationSeconds: durSF.present,
        durationSeconds: durSF.value
    }
    if playF.present then s.playing = playF.value
    ' resolved accessors (the page reads only these).
    ' resolvedName = profile?.name when non-blank, else
    ' profileName, else "Someone" — an absent profile
    ' must not read as the ref's "Someone" default.
    s.resolvedName = ""
    if raw.DoesExist("profile") and raw.profile <> invalid then s.resolvedName = profile.name
    if hmTrim(s.resolvedName) = "" then s.resolvedName = s.profileName
    if hmTrim(s.resolvedName) = "" then s.resolvedName = "Someone"
    s.resolvedTitle = meta.title
    if s.resolvedTitle = "" then s.resolvedTitle = s.title
    if s.resolvedTitle = "" then s.resolvedTitle = "Playing"
    s.resolvedSubtitle = meta.subtitle
    if s.resolvedSubtitle = "" then s.resolvedSubtitle = s.subtitle
    s.resolvedArtwork = meta.backdrop
    if s.resolvedArtwork = "" then s.resolvedArtwork = meta.artwork
    if s.resolvedArtwork = "" then s.resolvedArtwork = s.artwork
    s.resolvedPosition = s.position
    if s.resolvedPosition <= 0 then s.resolvedPosition = s.positionSeconds
    s.hasResolvedDuration = s.hasDuration or s.hasDurationSeconds
    s.resolvedDuration = s.duration
    if not s.hasDuration then s.resolvedDuration = s.durationSeconds
    s.isPlayingNow = s.playing and not s.paused
    return s
end function

function utParsePresence(data as dynamic) as dynamic
    ' PresenceResponse {sessions=[], sharing=true}: a
    ' mistyped session fails the whole decode (the shell
    ' badge parser sbParsePresenceCount decodes the same
    ' way).
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    shareF = lnBoolField(data, "sharing")
    if not shareF.ok then return invalid
    sharing = true
    if shareF.present then sharing = shareF.value
    sessions = []
    if data.DoesExist("sessions") and data.sessions <> invalid
        if rkType(data.sessions) <> "roArray" then return invalid
        for each raw in data.sessions
            s = utParseSession(raw)
            if s = invalid then return invalid
            sessions.Push(s)
        end for
    end if
    return { sharing: sharing, sessions: sessions }
end function

function utParseParty(raw as dynamic) as dynamic
    ' WatchParty: id required; everything this page
    ' reads is defaulted.
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    idF = lnStrField(raw, "id")
    if not idF.present then return invalid
    hostF = lnIntField(raw, "host_profile_id")
    isHostF = lnBoolField(raw, "is_host")
    isMemF = lnBoolField(raw, "is_member")
    titleF = lnStrField(raw, "title")
    typeF = lnStrField(raw, "item_type")
    itemIdF = lnStrField(raw, "item_id")
    statusF = lnStrField(raw, "status")
    schedF = lnDoubleField(raw, "scheduled_for")
    posF = lnDoubleField(raw, "position")
    livePosF = lnDoubleField(raw, "live_position")
    nowF = lnDoubleField(raw, "server_now")
    mcF = lnIntField(raw, "member_count")
    rcF = lnIntField(raw, "ready_count")
    if not hostF.ok or not isHostF.ok or not isMemF.ok or not titleF.ok or not typeF.ok or not itemIdF.ok or not statusF.ok or not schedF.ok or not posF.ok or not livePosF.ok or not nowF.ok or not mcF.ok or not rcF.ok then return invalid
    hostProfile = utParseProfileRef(raw.host_profile)
    if hostProfile = invalid then return invalid
    meta = utParseMetaStrict(raw.meta)
    if meta = invalid then return invalid
    lobbyTrack = { has: false, title: "", artist: "" }
    if raw.DoesExist("lobby_track") and raw.lobby_track <> invalid
        lt = raw.lobby_track
        if rkType(lt) <> "roAssociativeArray" then return invalid
        ltTitle = lnStrField(lt, "title")
        ltArtist = lnStrField(lt, "artist")
        if not ltTitle.ok or not ltArtist.ok then return invalid
        lobbyTrack.has = true
        lobbyTrack.title = ltTitle.value
        lobbyTrack.artist = ltArtist.value
    end if
    p = {
        id: idF.value,
        hostProfileId: hostF.value,
        hostProfile: hostProfile,
        isHost: isHostF.value,
        isMember: isMemF.value,
        title: "Watch Party",
        itemType: "movie",
        itemId: itemIdF.value,
        meta: meta,
        status: "lobby",
        hasScheduledFor: schedF.present,
        scheduledFor: schedF.value,
        position: posF.value,
        livePosition: livePosF.value,
        serverNow: nowF.value,
        memberCount: mcF.value,
        readyCount: rcF.value,
        lobbyTrack: lobbyTrack
    }
    if titleF.present then p.title = titleF.value
    if typeF.present then p.itemType = typeF.value
    if statusF.present then p.status = statusF.value
    return p
end function

function utParseParties(data as dynamic) as dynamic
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    out = []
    if not data.DoesExist("parties") or data.parties = invalid then return out
    if rkType(data.parties) <> "roArray" then return invalid
    for each raw in data.parties
        p = utParseParty(raw)
        if p = invalid then return invalid
        out.Push(p)
    end for
    return out
end function

function utParseTogetherPlace(raw as dynamic) as dynamic
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    typeF = lnStrField(raw, "item_type")
    idF = lnStrField(raw, "item_id")
    posF = lnDoubleField(raw, "position")
    durF = lnDoubleField(raw, "duration")
    finF = lnBoolField(raw, "finished")
    pidF = lnIntField(raw, "profile_id")
    if not typeF.ok or not idF.ok or not posF.ok or not durF.ok or not finF.ok or not pidF.ok then return invalid
    meta = utParseMetaStrict(raw.meta)
    if meta = invalid then return invalid
    profile = utParseProfileRef(raw.profile)
    if profile = invalid then return invalid
    return {
        itemType: typeF.value, itemId: idF.value,
        position: posF.value, hasDuration: durF.present, duration: durF.value,
        finished: finF.value, meta: meta, profileId: pidF.value, profile: profile
    }
end function

function utParseTogether(data as dynamic) as dynamic
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    out = []
    if not data.DoesExist("titles") or data.titles = invalid then return out
    if rkType(data.titles) <> "roArray" then return invalid
    for each raw in data.titles
        if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
        keyF = lnStrField(raw, "key")
        typeF = lnStrField(raw, "item_type")
        idF = lnStrField(raw, "item_id")
        titleF = lnStrField(raw, "title")
        artF = lnStrField(raw, "artwork")
        if not keyF.ok or not typeF.ok or not idF.ok or not titleF.ok or not artF.ok then return invalid
        mine = invalid
        if raw.DoesExist("mine") and raw.mine <> invalid
            mine = utParseTogetherPlace(raw.mine)
            if mine = invalid then return invalid
        end if
        others = []
        if raw.DoesExist("others") and raw.others <> invalid
            if rkType(raw.others) <> "roArray" then return invalid
            for each oraw in raw.others
                place = utParseTogetherPlace(oraw)
                if place = invalid then return invalid
                others.Push(place)
            end for
        end if
        profiles = []
        if raw.DoesExist("profiles") and raw.profiles <> invalid
            if rkType(raw.profiles) <> "roArray" then return invalid
            for each pv in raw.profiles
                if not lnIsStr(pv) then return invalid
                profiles.Push(pv)
            end for
        end if
        out.Push({
            key: keyF.value, mine: mine, others: others,
            itemType: typeF.value, itemId: idF.value, title: titleF.value,
            artwork: artF.value, profiles: profiles
        })
    end for
    return out
end function

' --------------------------------------- WatchingNowText

function utWatchIsAudio(itemType as string) as boolean
    return itemType = "track" or itemType = "audiobook" or itemType = "podcast_episode"
end function

function utWatchPartyAble(itemType as string) as boolean
    return itemType = "movie" or itemType = "episode" or itemType = "youtube"
end function

function utWatchStartPoint(hasPos as boolean, posSec as double, finished as boolean) as double
    ' startPoint: the position when it exists, the title is
    ' not finished, and it is at least 30 seconds in; -1 for
    ' Android's null. The same rule as partylogic.brs's
    ' wpStartPoint (the party screens' copy); this one
    ' serves the utility component, whose script set does
    ' not include partylogic.brs.
    if hasPos and not finished and posSec >= 30.0 then return posSec * 1#
    return -1#
end function

function utWatchClock(sec as double) as string
    ' WatchingNowText.clock: mm:ss, or h:mm:ss at an hour
    ' or more.
    total = int(sec)
    if total < 0 then total = 0
    h = total \ 3600
    mm = (total mod 3600) \ 60
    s = total mod 60
    ss = iplIntStr(s)
    if s < 10 then ss = "0" + ss
    if h > 0
        ms = iplIntStr(mm)
        if mm < 10 then ms = "0" + ms
        return iplIntStr(h) + ":" + ms + ":" + ss
    end if
    return iplIntStr(mm) + ":" + ss
end function

function utWatchTimeLine(position as double, hasDuration as boolean, duration as double) as string
    ' timeLine: no/zero duration → "at <clock>" when
    ' position > 0, else ""; with duration →
    ' "<pos> of <dur> · <left>".
    if not hasDuration or duration <= 0
        if position > 0 then return "at " + utWatchClock(position)
        return ""
    end if
    leftSec = duration - position
    if leftSec < 0 then leftSec = 0
    leftText = ""
    if leftSec < 60
        leftText = "under a minute left"
    else if leftSec < 3600
        leftText = iplIntStr(int(leftSec / 60)) + " min left"
    else
        lh = int(leftSec / 3600)
        lm = int((leftSec - lh * 3600) / 60)
        leftText = iplIntStr(lh) + " h " + iplIntStr(lm) + " min left"
    end if
    return utWatchClock(position) + " of " + utWatchClock(duration) + " · " + leftText
end function

function utWatchJoinLabel(s as object) as string
    if s.live then return "Tune in here"
    if s.resolvedPosition < 5
        if s.you then return "Continue here"
        return "Watch here"
    end if
    if s.you then return "Continue here from " + utWatchClock(s.resolvedPosition)
    return "Watch here from " + utWatchClock(s.resolvedPosition)
end function

function utWatchStatus(s as object) as string
    ' status(name, you, itemType, isPlayingNow, channel)
    who = s.resolvedName
    if s.you then who = "You"
    if s.live and s.channel.has
        parts = []
        if s.channel.hasNumber then parts.Push("CH " + iplIntStr(s.channel.number))
        if s.channel.name <> "" then parts.Push(s.channel.name)
        chStr = hmJoinParts(parts, " · ")
        if chStr <> ""
            if s.you then return "You're on " + chStr
            return who + " is on " + chStr
        end if
    end if
    if not s.isPlayingNow
        if s.you then return "You paused"
        return who + " paused"
    end if
    if utWatchIsAudio(s.itemType)
        if s.you then return "You're listening"
        return who + " is listening"
    end if
    if s.you then return "You're watching"
    return who + " is watching"
end function

function utPartyStatus(p as object, nowSec as double) as string
    ' partyStatus (TvWatchingNow.kt:118).
    if p.status = "playing" then return "Live · " + utWatchClock(p.livePosition)
    if p.status = "paused" then return "Paused · " + utWatchClock(p.livePosition)
    if p.status = "scheduled"
        atSec = 0.0
        if p.hasScheduledFor then atSec = p.scheduledFor
        mins = int((atSec - nowSec) / 60)
        if mins <= 0 then return "Starting now"
        if mins < 60 then return "Starts in " + iplIntStr(mins) + " min"
        h = mins \ 60
        mm = mins mod 60
        return "Starts in " + iplIntStr(h) + " h " + iplIntStr(mm) + " min"
    end if
    return "In the lobby · " + iplIntStr(p.readyCount) + " of " + iplIntStr(p.memberCount) + " ready"
end function

function utPartySubtitle(p as object) as string
    host = p.hostProfile.name
    if hmTrim(host) = "" then host = "someone"
    out = ""
    if p.isHost then out = "Hosted by you" else out = "Hosted by " + host
    viewers = "1 viewer"
    if p.memberCount <> 1 then viewers = iplIntStr(p.memberCount) + " viewers"
    return out + " · " + viewers
end function

function utPartyPrimary(p as object) as string
    if p.status = "playing" or p.status = "paused"
        return "Jump in at " + utWatchClock(p.livePosition)
    end if
    if p.status = "scheduled" and not p.isMember then return "RSVP and open the lobby"
    return "Open the lobby"
end function

function utWatchSummary(sessions as object, parties as object, sharing as boolean) as string
    parts = []
    if sessions.Count() = 1
        parts.Push("1 screen playing")
    else if sessions.Count() > 1
        parts.Push(iplIntStr(sessions.Count()) + " screens playing")
    end if
    if parties.Count() = 1
        parts.Push("1 watch party")
    else if parties.Count() > 1
        parts.Push(iplIntStr(parties.Count()) + " watch parties")
    end if
    out = ""
    if parts.Count() = 0
        out = "Nothing playing right now"
    else
        out = hmJoinParts(parts, " · ")
    end if
    ' TV face (TvWatchingNow.kt): when sharing is off the
    ' caller appends this suffix to the summary line
    ' itself. (The phone face shows a separate card,
    ' "Activity sharing is off in Settings, so others
    ' can't see what you're playing." — not ported;
    ' this port follows the TV face.)
    if not sharing
        out = out + " · your activity sharing is off, so nobody sees yours"
    end if
    return out
end function

function utWithLine(names as object) as string
    ' withLine: de-duplicated, blanks dropped.
    kept = []
    seen = {}
    for each n in names
        if hmTrim(n) <> "" and not seen.DoesExist(n)
            seen[n] = true
            kept.Push(n)
        end if
    end for
    if kept.Count() = 0 then return ""
    if kept.Count() = 1 then return "With " + kept[0]
    if kept.Count() = 2 then return "With " + kept[0] + " and " + kept[1]
    if kept.Count() = 3 then return "With " + kept[0] + ", " + kept[1] + " and " + kept[2]
    return "With " + kept[0] + ", " + kept[1] + " and " + iplIntStr(kept.Count() - 2) + " more"
end function

function utWatchingDetails(s as object) as dynamic
    ' PlayerLinks.watchingDetails: the session "details"
    ' destination, or invalid when none exists.
    iid = utPrimInt(s.itemId)
    if s.itemType = "movie"
        if iid = invalid then return invalid
        return { destination: "MovieDetail", id: hmIdStr(iid) }
    end if
    if s.itemType = "show"
        if iid = invalid then return invalid
        return { destination: "ShowDetail", id: hmIdStr(iid) }
    end if
    if s.itemType = "episode"
        pid = utPrimInt(s.meta.parentId)
        if pid = invalid then return invalid
        return { destination: "ShowDetail", id: hmIdStr(pid) }
    end if
    if s.itemType = "youtube"
        if s.meta.parentId = "" then return { destination: "YouTube" }
        title = s.meta.parentTitle
        if title = "" then title = s.resolvedSubtitle
        if title = "" then title = "Channel"
        return { destination: "YouTubeChannel", id: s.meta.parentId, title: title, video: s.itemId }
    end if
    if s.itemType = "track"
        pid = utPrimInt(s.meta.parentId)
        if pid = invalid then return invalid
        return { destination: "AlbumDetail", id: hmIdStr(pid) }
    end if
    return invalid
end function

' --------------------------------------------- notifications

function utParseNotifyFeed(data as dynamic) as object
    ' PlayerNotifications.parseFeed: a body that isn't a
    ' JSON object is an empty feed. Items are parsed by
    ' hand: only the id is required (read leniently);
    ' kind defaults "admin_message" (blank counts as
    ' missing); read = bool(read) ?: (read_at non-blank).
    feed = { items: [], unread: 0, latestId: 0& }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return feed
    items = []
    if data.DoesExist("notifications") and rkType(data.notifications) = "roArray"
        for each raw in data.notifications
            item = utParseNotification(raw)
            if item <> invalid then items.Push(item)
        end for
    end if
    feed.items = items
    unread = invalid
    if data.DoesExist("unread") then unread = sbNotifyLong(data.unread)
    if unread <> invalid
        if unread < 0 then unread = 0
        feed.unread = unread
    else
        count = 0
        for each item in items
            if not item.read then count = count + 1
        end for
        feed.unread = count
    end if
    latest = invalid
    if data.DoesExist("latest_id") then latest = sbNotifyLong(data.latest_id)
    if latest <> invalid
        feed.latestId = latest * 1&
    else
        mx = 0&
        for each item in items
            if item.id > mx then mx = item.id
        end for
        feed.latestId = mx
    end if
    return feed
end function

function utParseNotification(raw as dynamic) as dynamic
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    id = sbNotifyLong(raw.id)
    if id = invalid then return invalid
    kind = hmPrimStr(raw.kind)
    if hmTrim(kind) = "" then kind = "admin_message"
    image = hmPrimStr(raw.image)
    if hmTrim(image) = "" then image = ""
    link = hmPrimStr(raw.link)
    if hmTrim(link) = "" then link = ""
    return {
        id: id * 1&,
        kind: kind,
        title: hmPrimStr(raw.title),
        body: hmPrimStr(raw.body),
        image: image,
        link: link,
        createdAt: hmPrimStr(raw.created_at),
        read: sbNotifyItemRead(raw)
    }
end function

function utNotifySortDesc(items as object) as object
    ' sortedByDescending { id } — stable.
    out = []
    for each item in items
        out.Push(item)
    end for
    for i = 1 to out.Count() - 1
        j = i
        while j > 0 and out[j - 1].id < out[j].id
            tmp = out[j - 1]
            out[j - 1] = out[j]
            out[j] = tmp
            j = j - 1
        end while
    end for
    return out
end function

function utNotifyKindLabel(kind as string) as string
    ' NotificationChannels.fallbackLabel.
    if kind = "new_episode" then return "New episodes"
    if kind = "featured_movie" then return "Featured films"
    if kind = "watchlist_available" then return "From your watchlist"
    if kind = "request_done" then return "Your requests"
    if kind = "season_premiere" then return "Season premieres"
    if kind = "leaving_soon" then return "Leaving soon"
    if kind = "download_ready" then return "Downloads ready"
    if kind = "party_invite" then return "Watch party invites"
    if kind = "admin_message" then return "Messages from the admin"
    if kind = "new_music" then return "New music"
    if kind = "home_memories" then return "Memories"
    if kind = "digest" then return "Daily digest"
    if kind = "test" then return "Test notifications"
    if hmTrim(kind) = "" then return "SoulSync"
    spaced = ""
    for i = 1 to len(kind)
        c = mid(kind, i, 1)
        if c = "_" then spaced = spaced + " " else spaced = spaced + c
    end for
    return UCase(left(spaced, 1)) + mid(spaced, 2)
end function

function utNotifyEpoch(createdAt as string) as dynamic
    ' NotificationTime's parse: a number (epoch seconds,
    ' or ms when > 1e12), else ISO offset date-time, else
    ' ISO instant, else a zone-less local date-time read
    ' as UTC. {has, sec} — sec a LongInteger.
    fail = { has: false, sec: 0& }
    s = hmTrim(createdAt)
    if s = "" then return fail
    num = hmFloatOrInvalid(s)
    if num <> invalid
        v = num
        if v > 1000000000000.0 then v = v / 1000.0
        return { has: true, sec: int(v) * 1& }
    end if
    dt = lnIsoDateTime(s)
    if dt.has then return { has: true, sec: dt.sec }
    if len(s) >= 17 and (mid(s, 11, 1) = "T" or mid(s, 11, 1) = "t")
        dt2 = lnIsoDateTime(s + "Z")
        if dt2.has then return { has: true, sec: dt2.sec }
    end if
    return fail
end function

function utAgoText(sec as longinteger, nowSec as longinteger, withAgo as boolean) as string
    ' The shared age shape: NotificationTime.ago drops
    ' the "ago" suffixes, Social.ageOf keeps them; both
    ' end at "MMM d" past a week.
    diff = nowSec - sec
    if diff < 0 then diff = 0
    if diff < 60
        if withAgo then return "just now"
        return "just now"
    end if
    if diff < 3600
        mm = int(diff \ 60&)
        if withAgo then return iplIntStr(mm) + "mm ago"
        return iplIntStr(mm) + "mm"
    end if
    if diff < 86400
        h = int(diff \ 3600&)
        if withAgo then return iplIntStr(h) + "h ago"
        return iplIntStr(h) + "h"
    end if
    if diff < 604800
        d = int(diff \ 86400&)
        if withAgo then return iplIntStr(d) + "d ago"
        return iplIntStr(d) + "d"
    end if
    dt = utDateTimeFromEpochSec(sec)
    dt.ToLocalTime()
    months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    return months[dt.GetMonth() - 1] + " " + iplIntStr(dt.GetDayOfMonth())
end function

function utNotifyAgo(createdAt as string, nowSec as longinteger) as string
    ep = utNotifyEpoch(createdAt)
    if not ep.has then return ""
    return utAgoText(ep.sec, nowSec, false)
end function

function utMarkReadBody(ids as object) as string
    body = "{""ids"":["
    first = true
    seen = {}
    for each id in ids
        for __once24 = 0 to 0
        key = vxLongToStr(id)
        if seen.DoesExist(key) then exit for
        seen[key] = true
        if not first then body = body + ","
        first = false
        body = body + key
        end for
    end for
    return body + "]}"
end function

' --------------------------------------------- routes

function utUrlDecode(s as string, plusSpace as boolean) as string
    ' NotificationRoutes.decode: URLDecoder.decode(s,
    ' "UTF-8") under runCatching — ANY malformed %
    ' escape makes the decoder throw, and the whole
    ' string comes back raw (no partial decode, no
    ' '+' conversion). Valid escapes form byte runs
    ' that decode as UTF-8, so %C3%A9 is é, not two
    ' Latin-1 characters.
    n = len(s)
    i = 1
    while i <= n
        if mid(s, i, 1) = "%"
            if i + 2 > n then return s
            if cxHexDigit(mid(s, i + 1, 1)) < 0 or cxHexDigit(mid(s, i + 2, 1)) < 0 then return s
            i = i + 3
        else
            i = i + 1
        end if
    end while
    out = ""
    bytes = []
    i = 1
    while i <= n
        c = mid(s, i, 1)
        if c = "%"
            bytes.Push(cxHexDigit(mid(s, i + 1, 1)) * 16 + cxHexDigit(mid(s, i + 2, 1)))
            i = i + 3
        else
            if bytes.Count() > 0
                out = out + utUtf8DecodeBytes(bytes)
                bytes = []
            end if
            if c = "+" and plusSpace
                out = out + " "
            else
                out = out + c
            end if
            i = i + 1
        end if
    end while
    if bytes.Count() > 0 then out = out + utUtf8DecodeBytes(bytes)
    return out
end function

function utUtf8DecodeBytes(bytes as object) as string
    ' one run of percent-decoded bytes as UTF-8:
    ' valid sequences become their code point, a
    ' malformed byte becomes U+FFFD and decoding
    ' resumes at the next byte (the UTF-8 decoder's
    ' replacement behaviour).
    out = ""
    i = 0
    n = bytes.Count()
    while i < n
        b = bytes[i]
        if b < 128
            out = out + chr(b)
            i = i + 1
        else if b >= 194 and b <= 223
            if i + 1 < n and bytes[i + 1] >= 128 and bytes[i + 1] <= 191
                cp = (b - 192) * 64 + (bytes[i + 1] - 128)
                out = out + chr(cp)
                i = i + 2
            else
                out = out + chr(65533)
                i = i + 1
            end if
        else if b >= 224 and b <= 239
            if i + 2 < n and bytes[i + 1] >= 128 and bytes[i + 1] <= 191 and bytes[i + 2] >= 128 and bytes[i + 2] <= 191
                cp = (b - 224) * 4096 + (bytes[i + 1] - 128) * 64 + (bytes[i + 2] - 128)
                out = out + chr(cp)
                i = i + 3
            else
                out = out + chr(65533)
                i = i + 1
            end if
        else if b >= 240 and b <= 244
            if i + 3 < n and bytes[i + 1] >= 128 and bytes[i + 1] <= 191 and bytes[i + 2] >= 128 and bytes[i + 2] <= 191 and bytes[i + 3] >= 128 and bytes[i + 3] <= 191
                cp = (b - 240) * 262144 + (bytes[i + 1] - 128) * 4096 + (bytes[i + 2] - 128) * 64 + (bytes[i + 3] - 128)
                if cp <= 65535
                    out = out + chr(cp)
                else
                    out = out + chr(65533)
                end if
                i = i + 4
            else
                out = out + chr(65533)
                i = i + 1
            end if
        else
            out = out + chr(65533)
            i = i + 1
        end if
    end while
    return out
end function

function utRouteFor(link as string) as dynamic
    ' NotificationRoutes.destinationFor (NotificationRoutes
    ' .kt:13), in exact terms. Returns a navigate AA or
    ' invalid (Android's null). Side channels ride along:
    ' reviewId (0 = none), audiobookId ("" = none),
    ' opensNotifySettings.
    out = { destination: "", id: "", season: -1, episode: 0, name: "", query: "", track: -1, video: "", reviewId: 0, audiobookId: "", opensNotifySettings: false }
    s = hmTrim(link)
    if s = "" then return invalid
    rawTrimmed = s
    ' a full URL: everything through "://" and the host
    ' is dropped, only the path counts
    proto = instr(1, s, "://")
    if proto > 0
        rest = mid(s, proto + 3)
        slash = instr(1, rest, "/")
        if slash = 0 then return invalid
        s = mid(rest, slash)
    end if
    hash = instr(1, s, "#")
    if hash > 0 then s = left(s, hash - 1)
    path = s
    query = {}
    q = instr(1, s, "?")
    if q > 0
        path = left(s, q - 1)
        qs = mid(s, q + 1)
        for each pair in qs.Split("&")
            for __once27 = 0 to 0
            if hmTrim(pair) = "" then exit for
            eq = instr(1, pair, "=")
            if eq > 0
                query[utUrlDecode(left(pair, eq - 1), true)] = utUrlDecode(mid(pair, eq + 1), true)
            else
                query[utUrlDecode(pair, true)] = ""
            end if
            end for
        end for
    end if
    ' trimEnd('/'): ALL trailing slashes go
    while len(path) > 1 and right(path, 1) = "/"
        path = left(path, len(path) - 1)
    end while
    ' the ?review= side channel (ReviewJump.idIn)
    if query.DoesExist("review")
        rv = utPrimInt(query.review)
        if rv <> invalid and rv > 0 then out.reviewId = rv
    end if
    if path = "/player" or path = "/player/"
        out.destination = "Home"
        return out
    end if
    if left(path, 8) <> "/player/" then return invalid
    ' segments: split on '/', empty segments drop out
    ' ANYWHERE, and each decodes the URLDecoder way
    ' ('+' is a space in segments too)
    segs = []
    for each part in mid(path, 9).Split("/")
        if part <> "" then segs.Push(utUrlDecode(part, true))
    end for
    if segs.Count() = 0
        out.destination = "Home"
        return out
    end if
    first = segs[0]
    ' the audiobook side channel (TitleLinks.note)
    if first = "audiobooks" and segs.Count() > 1 and segs[1] <> ""
        out.audiobookId = segs[1]
    end if
    seg1 = ""
    if segs.Count() > 1 then seg1 = segs[1]
    seg2 = ""
    if segs.Count() > 2 then seg2 = segs[2]
    seg3 = ""
    if segs.Count() > 3 then seg3 = segs[3]
    if first = "home"
        out.destination = "Home"
    else if first = "guide"
        out.destination = "Guide"
    else if first = "calendar"
        out.destination = "Calendar"
    else if first = "downloads"
        out.destination = "Downloads"
    else if first = "admin-users"
        out.destination = "AdminUsers"
    else if first = "settings"
        out.destination = "Settings"
    else if first = "notifications"
        out.destination = "Notifications"
    else if first = "shares"
        sid = utPrimInt(seg1)
        if sid <> invalid
            out.destination = "ShareDetail"
            out.id = hmIdStr(sid)
        else
            out.destination = "Home"
        end if
    else if first = "watchlist"
        out.destination = "Watchlist"
    else if first = "ratings"
        out.destination = "YourRatings"
    else if first = "watching" or first = "party" or first = "watch-party"
        out.destination = "WatchingNow"
    else if first = "search"
        if query.DoesExist("q") and hmTrim(query.q) <> ""
            out.destination = "SearchQuery"
            out.query = query.q
        else
            out.destination = "Search"
        end if
    else if first = "movies"
        ' an id in segment 2 is a MovieDetail however
        ' much path follows it; no id is the hub
        mid_ = utPrimInt(seg1)
        if mid_ <> invalid
            out.destination = "MovieDetail"
            out.id = hmIdStr(mid_)
        else
            out.destination = "Movies"
        end if
    else if first = "tv"
        sid = utPrimInt(seg1)
        if sid = invalid
            out.destination = "Tv"
        else if seg2 = "episode" and utPrimInt(seg3) <> invalid
            out.destination = "EpisodeDetail"
            out.id = hmIdStr(sid)
            out.episode = utPrimInt(seg3)
        else
            ' every other shaped link for a show is its
            ' ShowDetail: the season comes from the
            ' "season" segment when there is one (a
            ' present-but-unreadable segment 3 blocks
            ' the query fallback; a missing one doesn't),
            ' and ?episode= highlights in all cases
            out.destination = "ShowDetail"
            out.id = hmIdStr(sid)
            sn = invalid
            if seg2 = "season"
                if segs.Count() > 3
                    sn = utPrimInt(seg3)
                else if query.DoesExist("season")
                    sn = utPrimInt(query.season)
                end if
            else if query.DoesExist("season")
                sn = utPrimInt(query.season)
            end if
            if sn <> invalid then out.season = sn
            if query.DoesExist("episode")
                en = utPrimInt(query.episode)
                if en <> invalid then out.episode = en
            end if
        end if
    else if first = "person"
        pid = utPrimInt(seg1)
        if pid = invalid then return invalid
        out.destination = "PersonDetail"
        out.id = hmIdStr(pid)
        if query.DoesExist("name") then out.name = query.name
    else if first = "music"
        if segs.Count() = 1
            out.destination = "Music"
        else if seg1 = "playlists"
            out.destination = "Playlists"
        else if seg1 = "playlist"
            pid = utPrimInt(seg2)
            if pid <> invalid
                out.destination = "PlaylistDetail"
                out.id = hmIdStr(pid)
            else
                out.destination = "Playlists"
            end if
        else if seg1 = "artist"
            aid = utPrimInt(seg2)
            if aid <> invalid
                out.destination = "ArtistDetail"
                out.id = hmIdStr(aid)
            else
                out.destination = "Music"
            end if
        else if seg1 = "album"
            aid = utPrimInt(seg2)
            if aid <> invalid
                out.destination = "AlbumDetail"
                out.id = hmIdStr(aid)
                if query.DoesExist("track")
                    tn = utPrimInt(query.track)
                    if tn <> invalid then out.track = tn
                end if
            else
                out.destination = "Music"
            end if
        else
            out.destination = "Music"
        end if
    else if first = "youtube"
        if segs.Count() = 1
            out.destination = "YouTube"
        else
            out.destination = "YouTubeChannel"
            out.id = seg1
            out.name = "Channel"
            if query.DoesExist("title") then out.name = query.title
            if query.DoesExist("video") and hmTrim(query.video) <> "" then out.video = query.video
        end if
    else if first = "video-playlists"
        out.destination = "VideoPlaylists"
    else if first = "podcasts"
        out.destination = "Podcasts"
    else if first = "audiobooks"
        out.destination = "Audiobooks"
    else if first = "home-videos"
        out.destination = "Home"
    else if first = "title"
        if seg1 = "movie"
            out.destination = "Movies"
        else if seg1 = "tv" or seg1 = "show"
            out.destination = "Tv"
        else
            return invalid
        end if
    else if first = "collections"
        out.destination = "Movies"
    else
        return invalid
    end if
    if out.destination = "" then return invalid
    ' opensNotificationSettings: a Settings landing
    ' whose link asks for the notifications section,
    ' by ?section= or by ending in /notifications
    ' (the raw link's path, trailing slashes off)
    if out.destination = "Settings"
        if query.DoesExist("section") and query.section = "notifications"
            out.opensNotifySettings = true
        else
            rawPath = rawTrimmed
            rq = instr(1, rawPath, "?")
            if rq > 0 then rawPath = left(rawPath, rq - 1)
            while len(rawPath) > 0 and right(rawPath, 1) = "/"
                rawPath = left(rawPath, len(rawPath) - 1)
            end while
            if len(rawPath) >= 14 and right(rawPath, 14) = "/notifications" then out.opensNotifySettings = true
        end if
    end if
    return out
end function

' --------------------------------------------- ratings

function utRatingKinds() as object
    return [
        { key: "", label: "Everything" },
        { key: "movie", label: "Movies" },
        { key: "show", label: "Shows" },
        { key: "season", label: "Seasons" },
        { key: "episode", label: "Episodes" },
        { key: "album", label: "Albums" },
        { key: "track", label: "Songs" },
        { key: "audiobook", label: "Audiobooks" },
        { key: "podcast_episode", label: "Podcasts" },
        { key: "youtube", label: "YouTube" }
    ]
end function

function utRatingKindLabel(kind as string) as string
    for each k in utRatingKinds()
        if k.key = kind and kind <> "" then return k.label
    end for
    return ""
end function

function utRatingSorts() as object
    return [
        { key: "recent", label: "Newest" },
        { key: "rating", label: "Highest" },
        { key: "lowest", label: "Lowest" }
    ]
end function

function utRatingPath(kind as string, sortKey as string) as string
    ' fetchMine's exact query construction: sort first
    ' (URL-encoded), then limit, offset, then kind only
    ' when a kind is picked.
    path = "/api/player/ratings?sort=" + hmUrlEncode(sortKey) + "&limit=500&offset=0"
    if kind <> "" then path = path + "&kind=" + hmUrlEncode(kind)
    return path
end function

function utStrictNumVal(v as dynamic) as object
    ' {ok, value} for a kotlinx Double field under the
    ' ratings client's Json {isLenient, coerceInput
    ' Values}: a JSON number, or numeric text; anything
    ' else fails the decode.
    out = { ok: false, value: 0.0 }
    if v = invalid then return out
    t = rkType(v)
    if t = "Integer" or t = "LongInteger"
        out.ok = true
        out.value = v * 1.0
    else if t = "Float" or t = "Double"
        out.ok = true
        out.value = v
    else if t = "String" or t = "roString"
        f = hmFloatOrInvalid(hmTrim(v))
        if f <> invalid
            out.ok = true
            out.value = f
        end if
    end if
    return out
end function

function utStrictIntVal(v as dynamic) as object
    ' {ok, value} for a kotlinx Int field: a whole
    ' number, or whole numeric text; a fraction (or
    ' anything non-numeric) fails the decode.
    out = { ok: false, value: 0 }
    nv = utStrictNumVal(v)
    if not nv.ok then return out
    if nv.value = int(nv.value)
        out.ok = true
        out.value = int(nv.value)
    end if
    return out
end function

function utParseRatingsPage(data as dynamic) as dynamic
    ' MyRatingsPage {total=0, counts={}, ratings=[]}
    ' under the ratings client's decode (RatingsApi
    ' Client.fetchMine): kotlinx decoding is
    ' all-or-nothing, so a wrong-typed field anywhere
    ' — a non-object ratings element, a non-numeric
    ' rating, a fractional count — fails the whole
    ' page (invalid here), and the screen reads that
    ' as a failed fetch. Absent / null fields still
    ' take their defaults (coerceInputValues).
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    page = { total: 0, counts: {}, ratings: [] }
    if data.DoesExist("total") and data.total <> invalid
        tv = utStrictIntVal(data.total)
        if not tv.ok then return invalid
        page.total = tv.value
    end if
    if data.DoesExist("counts") and data.counts <> invalid
        if rkType(data.counts) <> "roAssociativeArray" then return invalid
        for each k in data.counts.Keys()
            cv = utStrictIntVal(data.counts[k])
            if not cv.ok then return invalid
            page.counts[k] = cv.value
        end for
    end if
    if data.DoesExist("ratings") and data.ratings <> invalid
        if rkType(data.ratings) <> "roArray" then return invalid
        for each raw in data.ratings
            row = utParseRatingRow(raw)
            if row = invalid then return invalid
            page.ratings.Push(row)
        end for
    end if
    return page
end function

function utParseRatingRow(raw as dynamic) as dynamic
    ' MyRating, field by field under the same decode:
    ' every field defaulted, but a present field of
    ' the wrong type fails the row (and so the page).
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    row = {
        itemType: "", itemId: "", rating: 0.0, ratedAt: 0.0,
        title: "", subtitle: "", hasSubtitle: false,
        artwork: "", hasArtwork: false, href: "", hasHref: false,
        parentId: "", hasParent: false,
        reviewBody: "", reviewSpoiler: false, hasReview: false
    }
    f = lnStrField(raw, "item_type")
    if not f.ok then return invalid
    if f.present then row.itemType = f.value
    f = lnStrField(raw, "item_id")
    if not f.ok then return invalid
    if f.present then row.itemId = f.value
    f = lnStrField(raw, "title")
    if not f.ok then return invalid
    if f.present then row.title = f.value
    if raw.DoesExist("rating") and raw.rating <> invalid
        rv = utStrictNumVal(raw.rating)
        if not rv.ok then return invalid
        row.rating = rv.value
    end if
    if raw.DoesExist("rated_at") and raw.rated_at <> invalid
        av = utStrictNumVal(raw.rated_at)
        if not av.ok then return invalid
        row.ratedAt = av.value
    end if
    f = lnStrField(raw, "subtitle")
    if not f.ok then return invalid
    if f.present
        row.hasSubtitle = true
        row.subtitle = f.value
    end if
    f = lnStrField(raw, "artwork")
    if not f.ok then return invalid
    if f.present
        row.hasArtwork = true
        row.artwork = f.value
    end if
    f = lnStrField(raw, "href")
    if not f.ok then return invalid
    if f.present
        row.hasHref = true
        row.href = f.value
    end if
    f = lnStrField(raw, "parent_id")
    if not f.ok then return invalid
    if f.present
        row.hasParent = true
        row.parentId = f.value
    end if
    if raw.DoesExist("review") and raw.review <> invalid
        if rkType(raw.review) <> "roAssociativeArray" then return invalid
        row.hasReview = true
        bf = lnStrField(raw.review, "body")
        if not bf.ok then return invalid
        if bf.present then row.reviewBody = bf.value
        if raw.review.DoesExist("spoiler") and raw.review.spoiler <> invalid
            bv = raw.review.spoiler
            if rkType(bv) = "Boolean"
                row.reviewSpoiler = bv
            else if lnIsStr(bv) and (bv = "true" or bv = "false")
                row.reviewSpoiler = bv = "true"
            else
                return invalid
            end if
        end if
    end if
    return row
end function

function utRatingPills(counts as object) as object
    ' Everything always; every other pill only when its
    ' unfiltered count is > 0, labelled "<Label> · <N>".
    pills = [{ key: "", label: "Everything" }]
    for each k in utRatingKinds()
        for __once25 = 0 to 0
        if k.key = "" then exit for
        c = 0
        if counts.DoesExist(k.key) then c = counts[k.key]
        if c > 0 then pills.Push({ key: k.key, label: k.label + " · " + iplIntStr(c) })
        end for
    end for
    return pills
end function

function utRatingSubtitle(row as object) as string
    parts = []
    if row.hasSubtitle and row.subtitle <> "" then parts.Push(row.subtitle)
    label = utRatingKindLabel(row.itemType)
    if label <> "" then parts.Push(label)
    return hmJoinParts(parts, " · ")
end function

function utRatingSquareKind(itemType as string) as boolean
    return itemType = "album" or itemType = "track" or itemType = "audiobook" or itemType = "podcast_episode"
end function

function utStarsFill(rating as double, starIndex as integer) as double
    ' StarMath.fill: the raw rating minus the star index,
    ' clamped 0..1 (this screen does NOT snap).
    f = rating - starIndex
    if f < 0 then f = 0.0#
    if f > 1 then f = 1.0#
    return f
end function

function utRatingAge(ratedAtSec as double, nowSec as longinteger) as string
    ' ageOf (Social.kt:1024): nothing when ratedAt <= 0.
    if ratedAtSec <= 0 then return ""
    return utAgoText(int(ratedAtSec) * 1&, nowSec, true)
end function

function utHrefFor(row as object) as string
    ' RateLinks.hrefFor: YouTube rows rebuild their href
    ' from parent_id when the server href isn't already
    ' a channel link; a blank channel falls back to the
    ' raw href after all. "" = no href (the row is inert).
    href = ""
    if row.hasHref then href = row.href
    if row.itemType = "youtube"
        if href <> "" and left(href, 17) = "/player/youtube/" then return href
        if row.hasParent and hmTrim(row.parentId) <> ""
            return "/player/youtube/" + hmUrlEncode(row.parentId) + "?video=" + hmUrlEncode(row.itemId)
        end if
        return href
    end if
    return href
end function

' --------------------------------------------- calendar

function utCalEpIdContent(raw as dynamic) as string
    ' CalendarEpisode.id is a JsonPrimitive: its content
    ' text (a string's own text, a number's decimal).
    if raw = invalid then return ""
    return hmPrimStr(raw)
end function

function utCalPrimBool(raw as dynamic) as boolean
    ' has_still / show_has_backdrop: the primitive's
    ' content is "true" or "1".
    if raw = invalid then return false
    c = hmPrimStr(raw)
    if rkType(raw) = "Boolean"
        if raw then return true
        return false
    end if
    return c = "true" or c = "1"
end function

function utParseCalEpisode(raw as dynamic) as dynamic
    ' CalendarEpisode: every field defaulted; the typed
    ' fields are strict (kotlinx) except
    ' runtime_minutes (lenient-int) and the JsonPrimitive
    ' fields (id, has_still, show_has_backdrop).
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    showIdF = lnIntField(raw, "show_id")
    showTitleF = lnStrField(raw, "show_title")
    showTmdbF = lnIntField(raw, "show_tmdb_id")
    tmdbF = lnIntField(raw, "tmdb_id")
    seasonF = lnIntField(raw, "season_number")
    episodeF = lnIntField(raw, "episode_number")
    titleF = lnStrField(raw, "title")
    airF = lnStrField(raw, "air_date")
    airsF = lnStrField(raw, "airs_time")
    netF = lnStrField(raw, "network")
    stillF = lnStrField(raw, "still_url")
    backF = lnStrField(raw, "backdrop_url")
    posterF = lnStrField(raw, "poster_url")
    overF = lnStrField(raw, "overview")
    yearF = lnIntField(raw, "show_year")
    statusF = lnStrField(raw, "show_status")
    nilF = lnBoolField(raw, "not_in_library")
    acqF = lnStrField(raw, "acq")
    progF = lnDoubleField(raw, "progress")
    if not showIdF.ok or not showTitleF.ok or not showTmdbF.ok or not tmdbF.ok or not seasonF.ok or not episodeF.ok or not titleF.ok or not airF.ok or not airsF.ok or not netF.ok or not stillF.ok or not backF.ok or not posterF.ok or not overF.ok or not yearF.ok or not statusF.ok or not nilF.ok or not acqF.ok or not progF.ok then return invalid
    runtime = -1
    if raw.DoesExist("runtime_minutes") and raw.runtime_minutes <> invalid
        rv = lnLenientDouble(raw.runtime_minutes)
        if rv <> invalid then runtime = int(rv)
    end if
    rating = -1.0
    if raw.DoesExist("rating") and raw.rating <> invalid
        rf = lnDoubleField(raw, "rating")
        if not rf.ok then return invalid
        rating = rf.value
    end if
    ep = {
        idContent: utCalEpIdContent(raw.id),
        hasShowId: showIdF.present, showId: showIdF.value,
        showTitle: showTitleF.value,
        hasShowTmdb: showTmdbF.present, showTmdbId: showTmdbF.value,
        hasTmdb: tmdbF.present, tmdbId: tmdbF.value,
        seasonNumber: 1, episodeNumber: 1,
        title: titleF.value, hasTitle: titleF.present,
        airDate: airF.value,
        airsTime: airsF.value, hasAirsTime: airsF.present,
        network: netF.value, hasNetwork: netF.present,
        stillUrl: stillF.value, hasStillUrl: stillF.present,
        backdropUrl: backF.value, hasBackdropUrl: backF.present,
        posterUrl: posterF.value, hasPosterUrl: posterF.present,
        hasStill: utCalPrimBool(raw.has_still),
        showHasBackdrop: utCalPrimBool(raw.show_has_backdrop),
        overview: overF.value, hasOverview: overF.present,
        runtimeMinutes: runtime,
        rating: rating,
        hasShowYear: yearF.present, showYear: yearF.value,
        showStatus: statusF.value, hasShowStatus: statusF.present,
        notInLibrary: nilF.value,
        acq: "upcoming",
        hasProgress: progF.present, progress: progF.value
    }
    if seasonF.present then ep.seasonNumber = seasonF.value
    if episodeF.present then ep.episodeNumber = episodeF.value
    if acqF.present then ep.acq = acqF.value
    ' resolvedTmdbId = show_tmdb_id ?: tmdb_id
    ep.hasResolvedTmdb = ep.hasShowTmdb or ep.hasTmdb
    ep.resolvedTmdb = ep.showTmdbId
    if not ep.hasShowTmdb then ep.resolvedTmdb = ep.tmdbId
    ep.episodeIdInt = -1
    iid = utPrimInt(ep.idContent)
    if iid <> invalid then ep.episodeIdInt = iid
    return ep
end function

function utParseCalMovie(raw as dynamic) as dynamic
    ' CalendarMovie: every field defaulted.
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    idF = lnIntField(raw, "id")
    movieIdF = lnIntField(raw, "movie_id")
    tmdbF = lnIntField(raw, "tmdb_id")
    titleF = lnStrField(raw, "title")
    yearF = lnIntField(raw, "year")
    dateF = lnStrField(raw, "date")
    typeF = lnStrField(raw, "type")
    relF = lnStrField(raw, "release_date")
    eventF = lnStrField(raw, "event_date")
    kindF = lnStrField(raw, "event_kind")
    posterF = lnStrField(raw, "poster_url")
    libF = lnIntField(raw, "library_id")
    acqF = lnStrField(raw, "acq")
    progF = lnDoubleField(raw, "progress")
    if not idF.ok or not movieIdF.ok or not tmdbF.ok or not titleF.ok or not yearF.ok or not dateF.ok or not typeF.ok or not relF.ok or not eventF.ok or not kindF.ok or not posterF.ok or not libF.ok or not acqF.ok or not progF.ok then return invalid
    mv = {
        hasId: idF.present, id: idF.value,
        hasMovieId: movieIdF.present, movieId: movieIdF.value,
        tmdbId: 0,
        title: titleF.value,
        hasYear: yearF.present, year: yearF.value,
        date: dateF.value, hasDate: dateF.present,
        type: typeF.value, hasType: typeF.present,
        releaseDate: relF.value, hasReleaseDate: relF.present,
        eventDate: eventF.value, hasEventDate: eventF.present,
        eventKind: kindF.value, hasEventKind: kindF.present,
        posterUrl: posterF.value, hasPosterUrl: posterF.present,
        hasLibraryId: libF.present, libraryId: libF.value,
        acq: "upcoming",
        hasProgress: progF.present, progress: progF.value
    }
    if tmdbF.present then mv.tmdbId = tmdbF.value
    if acqF.present then mv.acq = acqF.value
    ' derived: effectiveDate = date ?: eventDate ?:
    ' releaseDate ?: ""; effectiveType = type ?:
    ' eventKind ?: "available"; effectiveLibraryId =
    ' movieId ?: libraryId
    mv.effectiveDate = ""
    if mv.hasDate then mv.effectiveDate = mv.date else if mv.hasEventDate then mv.effectiveDate = mv.eventDate else if mv.hasReleaseDate then mv.effectiveDate = mv.releaseDate
    mv.effectiveType = "available"
    if mv.hasType then mv.effectiveType = mv.type else if mv.hasEventKind then mv.effectiveType = mv.eventKind
    mv.hasLibrary = mv.hasMovieId or mv.hasLibraryId
    mv.effectiveLibraryId = mv.movieId
    if not mv.hasMovieId then mv.effectiveLibraryId = mv.libraryId
    return mv
end function

function utParseCalendar(data as dynamic) as dynamic
    ' VideoCalendarResponse {today="", start="", end="",
    ' days=14, episodes=[], movies=[]}.
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    todayF = lnStrField(data, "today")
    if not todayF.ok then return invalid
    out = { today: todayF.value, episodes: [], movies: [] }
    if data.DoesExist("episodes") and data.episodes <> invalid
        if rkType(data.episodes) <> "roArray" then return invalid
        for each raw in data.episodes
            ep = utParseCalEpisode(raw)
            if ep = invalid then return invalid
            out.episodes.Push(ep)
        end for
    end if
    if data.DoesExist("movies") and data.movies <> invalid
        if rkType(data.movies) <> "roArray" then return invalid
        for each raw in data.movies
            mv = utParseCalMovie(raw)
            if mv = invalid then return invalid
            out.movies.Push(mv)
        end for
    end if
    return out
end function

function utParseCalendarFollowed(data as dynamic) as dynamic
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    out = []
    if data.DoesExist("episodes") and data.episodes <> invalid
        if rkType(data.episodes) <> "roArray" then return invalid
        for each raw in data.episodes
            ep = utParseCalEpisode(raw)
            if ep = invalid then return invalid
            out.Push(ep)
        end for
    end if
    return out
end function

function utMergeCalendarEpisodes(calEps as object, followed as object) as object
    ' calendar episodes + followed, de-duplicated by
    ' "<resolvedTmdbId>|<season>|<episode>" — the
    ' calendar's own copy wins; a null TMDB id stringifies
    ' as "null", so TMDB-less episodes of the same
    ' season/episode numbers collide into one.
    out = []
    seen = {}
    for each ep in calEps
        out.Push(ep)
        seen[utCalDedupeKey(ep)] = true
    end for
    for each ep in followed
        key = utCalDedupeKey(ep)
        if not seen.DoesExist(key)
            seen[key] = true
            out.Push(ep)
        end if
    end for
    return out
end function

function utCalDedupeKey(ep as object) as string
    tmdb = "null"
    if ep.hasResolvedTmdb then tmdb = iplIntStr(ep.resolvedTmdb)
    return tmdb + "|" + iplIntStr(ep.seasonNumber) + "|" + iplIntStr(ep.episodeNumber)
end function

function utCalEntries(episodes as object, movies as object) as object
    ' allEntries: episodes + movies, sorted by dateKey
    ' only (stable).
    out = []
    for each ep in episodes
        out.Push({ kind: "episode", dateKey: ep.airDate, acq: ep.acq, ep: ep, mv: invalid })
    end for
    for each mv in movies
        out.Push({ kind: "movie", dateKey: mv.effectiveDate, acq: mv.acq, ep: invalid, mv: mv })
    end for
    return utMergeSortUt(out, "calDate")
end function

function utCalFilter(entries as object, filterKey as string) as object
    out = []
    for each e in entries
        if utCalFilterMatch(e.acq, filterKey) then out.Push(e)
    end for
    return out
end function

function utCalFilterMatch(acq as string, filterKey as string) as boolean
    if filterKey = "all" then return true
    if filterKey = "owned" then return acq = "owned"
    if filterKey = "wishlist" then return acq = "wishlist" or acq = "downloading"
    if filterKey = "missing" then return acq = "missing"
    if filterKey = "upcoming" then return acq = "upcoming"
    return false
end function

function utCalCounts(entries as object) as object
    counts = { all: entries.Count(), owned: 0, wishlist: 0, missing: 0, upcoming: 0 }
    for each e in entries
        if utCalFilterMatch(e.acq, "owned") then counts.owned = counts.owned + 1
        if utCalFilterMatch(e.acq, "wishlist") then counts.wishlist = counts.wishlist + 1
        if utCalFilterMatch(e.acq, "missing") then counts.missing = counts.missing + 1
        if utCalFilterMatch(e.acq, "upcoming") then counts.upcoming = counts.upcoming + 1
    end for
    return counts
end function

function utCalParseAirMins(raw as string) as integer
    ' parseAirMins: "HH:MM" split on ":" (hour required,
    ' minutes default 0); unparseable → -1 (9999 in the
    ' phone sort).
    if hmTrim(raw) = "" then return -1
    parts = raw.Split(":")
    if parts.Count() = 0 then return -1
    h = utPrimInt(parts[0])
    if h = invalid then return -1
    mm = 0
    if parts.Count() > 1
        mv = utPrimInt(parts[1])
        if mv = invalid then return -1
        mm = mv
    end if
    return h * 60 + mm
end function

function utCalFormatTime12h(raw as string) as string
    ' formatAirTime12h: "<h> AM/PM" on the hour, else
    ' "<h>:<mm> PM"; "" when unparseable.
    mins = utCalParseAirMins(raw)
    if mins < 0 then return ""
    h24 = mins \ 60
    mm = mins mod 60
    ap = "AM"
    if h24 >= 12 then ap = "PM"
    h = h24 mod 12
    if h = 0 then h = 12
    if mm = 0 then return iplIntStr(h) + " " + ap
    ms = iplIntStr(mm)
    if mm < 10 then ms = "0" + ms
    return iplIntStr(h) + ":" + ms + " " + ap
end function

function utCalStatusColor(acq as string) as string
    if acq = "owned" then return "0x22C55EFF"
    if acq = "downloading" then return "0x38BDF8FF"
    if acq = "wishlist" then return "0x818CF8FF"
    if acq = "missing" then return "0xF59E0BFF"
    return "0x94A3B8FF"
end function

function utCalStatusLabel(acq as string, hasProgress as boolean, progress as double, tv as boolean) as string
    ' the TV label set (tvCalStatusLabel); the phone
    ' downloading label differs only in word order,
    ' noted in the study.
    if acq = "owned"
        if tv then return "In Library"
        return "In library"
    end if
    if acq = "downloading"
        if hasProgress
            if tv then return "Downloading " + iplIntStr(int(progress)) + "%"
            return iplIntStr(int(progress)) + "%"
        end if
        return "Downloading"
    end if
    if acq = "wishlist" then return "Wanted"
    if acq = "missing" then return "Missing"
    return "Upcoming"
end function

function utCalShortLabel(acq as string, hasProgress as boolean, progress as double) as string
    if acq = "owned" then return "Ready"
    if acq = "downloading"
        if hasProgress then return iplIntStr(int(progress)) + "%"
        return "DL"
    end if
    if acq = "wishlist" then return "Wanted"
    if acq = "missing" then return "Missing"
    return "Soon"
end function

function utCalMovieReleaseLabel(effectiveType as string) as string
    ' the TV mapping (TvCinemaCalendar).
    if effectiveType = "digital" then return "Digital Release"
    if effectiveType = "theatrical" or effectiveType = "in_cinemas" then return "In Theaters"
    if effectiveType = "physical" then return "Physical Release"
    return "Movie Release"
end function

function utCalDateLabel(iso as string, todayIso as string) as string
    if iso = todayIso and iso <> "" then return "Today"
    return utFormatDayLabel(iso)
end function

function utFormatDayLabel(iso as string) as string
    ' "EEE, MMM d" in the device locale's English names
    ' (the port's standing date-name tables).
    dt = vdParseIsoDate(iso)
    if dt = invalid then return iso
    days = lnEpochDays(dt.y, dt.m, dt.d)
    wd = int((days + 4) mod 7)
    if wd < 0 then wd = wd + 7
    weekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    return weekdays[wd] + ", " + months[dt.m - 1] + " " + iplIntStr(dt.d)
end function

function utCalRangeLabel(weekStartIso as string) as string
    ' "<MMM d> – <MMM d>" over weekStart … weekStart+6.
    a = vdParseIsoDate(weekStartIso)
    if a = invalid then return ""
    months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    daysA = lnEpochDays(a.y, a.m, a.d)
    b = lnCivilFromDays(daysA + 6)
    return months[a.m - 1] + " " + iplIntStr(a.d) + " – " + months[b.m - 1] + " " + iplIntStr(b.d)
end function

function utIsoAddDays(iso as string, n as integer) as string
    dt = vdParseIsoDate(iso)
    if dt = invalid then return iso
    c = lnCivilFromDays(lnEpochDays(dt.y, dt.m, dt.d) + n)
    return utIsoOf(c.y, c.m, c.d)
end function

function utCalTvCards(entries as object, base as string) as object
    ' TvCalendarCardItem: episodes-then-movies flattened,
    ' sorted by dateKey, then by the timeLabel STRING
    ' ("ZZ" when null — movies sort last within a day,
    ' and "10 PM" before "9 PM": lexicographic, as
    ' coded).
    cards = []
    for each e in entries
        if e.kind = "episode"
            cards.Push(utCalEpCard(e.ep, base))
        end if
    end for
    for each e in entries
        if e.kind = "movie"
            cards.Push(utCalMovieCard(e.mv, base))
        end if
    end for
    return utMergeSortUt(cards, "calTv")
end function

function utCalEpCard(ep as object, base as string) as object
    keyTmdb = "null"
    if ep.hasResolvedTmdb then keyTmdb = iplIntStr(ep.resolvedTmdb) else if ep.hasShowId then keyTmdb = iplIntStr(ep.showId)
    title = ep.showTitle
    if title = "" then title = "Episode"
    subTxt = "S" + iplIntStr(ep.seasonNumber) + " • E" + iplIntStr(ep.episodeNumber)
    if ep.hasTitle and ep.title <> "" then subTxt = subTxt + " · " + ep.title
    timeLabel = ""
    if ep.hasAirsTime then timeLabel = utCalFormatTime12h(ep.airsTime)
    runtimeLabel = ""
    if ep.runtimeMinutes > 0 then runtimeLabel = iplIntStr(ep.runtimeMinutes) + "m"
    ratingText = ""
    if ep.rating > 0 then ratingText = "★ " + hmFormatRating1(ep.rating)
    logoKey = ""
    if ep.hasResolvedTmdb then logoKey = "show:" + iplIntStr(ep.resolvedTmdb)
    sortTime = timeLabel
    if sortTime = "" then sortTime = "ZZ"
    return {
        key: "ep-" + keyTmdb + "-" + iplIntStr(ep.seasonNumber) + "-" + iplIntStr(ep.episodeNumber) + "-" + ep.airDate,
        isMovie: false,
        ep: ep, mv: invalid,
        title: title, subtitle: subTxt,
        dateKey: ep.airDate, timeLabel: timeLabel, sortTime: sortTime,
        networkOrStudio: ep.network,
        runtimeLabel: runtimeLabel, ratingText: ratingText,
        overview: ep.overview,
        acq: ep.acq, hasProgress: ep.hasProgress, progress: ep.progress,
        cardArtUrl: utCalEpisodeArt(ep, base, 780),
        backdropUrl: utCalEpisodeBackdrop(ep, base),
        logoKey: logoKey
    }
end function

function utCalMovieCard(mv as object, base as string) as object
    label = utCalMovieReleaseLabel(mv.effectiveType)
    subTxt = label
    if mv.hasYear then subTxt = subTxt + " · " + iplIntStr(mv.year)
    logoKey = ""
    if mv.tmdbId > 0 then logoKey = "movie:" + iplIntStr(mv.tmdbId)
    return {
        key: "mov-" + iplIntStr(mv.tmdbId) + "-" + mv.effectiveDate,
        isMovie: true,
        ep: invalid, mv: mv,
        title: mv.title, subtitle: subTxt,
        dateKey: mv.effectiveDate, timeLabel: "", sortTime: "ZZ",
        networkOrStudio: "", runtimeLabel: "", ratingText: "",
        overview: "",
        acq: mv.acq, hasProgress: mv.hasProgress, progress: mv.progress,
        cardArtUrl: utCalMovieArt(mv, base),
        backdropUrl: utCalMovieArt(mv, base),
        logoKey: logoKey
    }
end function

function utCalEpisodeArt(ep as object, base as string, w as integer) as string
    ' calendarEpisodeArt: first hit wins (see the study
    ' §2.2 for the chain).
    if not ep.notInLibrary and ep.hasStill and ep.episodeIdInt >= 0
        return base + "/api/video/poster/episode/" + iplIntStr(ep.episodeIdInt) + "?w=" + iplIntStr(w)
    end if
    if ep.hasStillUrl
        art = hmResolveArtwork(base, ep.stillUrl)
        if art <> "" then return art
    end if
    if not ep.notInLibrary and ep.showHasBackdrop and ep.hasShowId
        return base + "/api/video/backdrop/show/" + iplIntStr(ep.showId) + "?w=1280"
    end if
    if ep.hasBackdropUrl
        art = hmResolveArtwork(base, ep.backdropUrl)
        if art <> "" then return art
    end if
    if not ep.notInLibrary and ep.hasShowId
        return base + "/api/video/poster/show/" + iplIntStr(ep.showId) + "?w=500"
    end if
    if ep.hasPosterUrl
        art = hmResolveArtwork(base, ep.posterUrl)
        if art <> "" then return art
    end if
    return ""
end function

function utCalEpisodeBackdrop(ep as object, base as string) as string
    if not ep.notInLibrary and ep.showHasBackdrop and ep.hasShowId
        return base + "/api/video/backdrop/show/" + iplIntStr(ep.showId) + "?w=1280"
    end if
    if ep.hasBackdropUrl
        art = hmResolveArtwork(base, ep.backdropUrl)
        if art <> "" then return art
    end if
    return utCalEpisodeArt(ep, base, 780)
end function

function utCalMovieArt(mv as object, base as string) as string
    if mv.hasLibrary
        return base + "/api/video/backdrop/movie/" + iplIntStr(mv.effectiveLibraryId) + "?w=1280"
    end if
    if mv.hasPosterUrl then return hmResolveArtwork(base, mv.posterUrl)
    return ""
end function

' --------------------------------------- calendar requests

function utCalRequestMode(modes as object) as string
    ' requestMode = modes.show unless "none", else
    ' modes.movie.
    if modes.show <> "none" then return modes.show
    return modes.movie
end function

function utCalCanRequest(requestMode as string, acq as string, dateIso as string, todayIso as string, hasTmdb as boolean) as boolean
    ' showRequest ⇔ canRequest && aired && acq ==
    ' "missing" && has a TMDB id. aired ⇔ date <=
    ' todayIso (string compare; a blank movie date
    ' counts as aired).
    if requestMode <> "download" and requestMode <> "ask" then return false
    if acq <> "missing" then return false
    if not hasTmdb then return false
    return dateIso <= todayIso
end function

function utCalRequestKey(isMovie as boolean, tmdbId as integer, season as integer, episode as integer) as string
    if isMovie then return "movie:" + iplIntStr(tmdbId)
    return "ep:" + iplIntStr(tmdbId) + ":" + iplIntStr(season) + ":" + iplIntStr(episode)
end function

function utCalRequestBody(kind as string, tmdbId as integer, title as string, year as string, season as integer, episode as integer, getFlag as boolean) as string
    ' VideoRequestPayload {kind, tmdb_id, title, year,
    ' poster_url, season, episode, get} — the client's
    ' Json is encodeDefaults = true (PlayerApiClient),
    ' so ALL fields serialize in declaration order,
    ' unset ones as null: year null when the caller
    ' passes "", season / episode null on -1, and
    ' poster_url always null (the calendar has none).
    body = "{""kind"":" + vxEscapeJsonString(kind) + ",""tmdb_id"":" + iplIntStr(tmdbId) + ",""title"":" + vxEscapeJsonString(title)
    if year <> "" then body = body + ",""year"":" + vxEscapeJsonString(year) else body = body + ",""year"":null"
    body = body + ",""poster_url"":null"
    if season >= 0 then body = body + ",""season"":" + iplIntStr(season) else body = body + ",""season"":null"
    if episode >= 0 then body = body + ",""episode"":" + iplIntStr(episode) else body = body + ",""episode"":null"
    if getFlag then body = body + ",""get"":true" else body = body + ",""get"":false"
    return body + "}"
end function

function utCalDayDots(cards as object) as object
    ' TvCalDayPill's dot row: per day, the distinct
    ' status colours of that day's items in first-
    ' appearance order, at most 3 (the cards arrive in
    ' the TV sort, so first appearance is the day's
    ' earliest items first).
    out = {}
    for each c in cards
        lst = []
        if out.DoesExist(c.dateKey) then lst = out[c.dateKey]
        if lst.Count() < 3
            col = utCalStatusColor(c.acq)
            seen = false
            for each x in lst
                if x = col then seen = true
            end for
            if not seen then lst.Push(col)
        end if
        out[c.dateKey] = lst
    end for
    return out
end function

function utCalLogoBatches(keys as object) as object
    ' The TV calendar's logo prefetch (TvCinemaCalendar):
    ' the distinct logoKeys are chunked by 30 and each
    ' chunk makes one fetchLogos call — and fetchLogos
    ' itself truncates its items to the first 12
    ' (PlayerApiClient.fetchLogos: items.take(12)), so a
    ' chunk contributes at most its first 12 keys.
    ' Ported as written, cap included. Returns the
    ' "items" query value of each call, in order.
    out = []
    i = 0
    while i < keys.Count()
        items = ""
        j = i
        while j < keys.Count() and j < i + 12
            if items <> "" then items = items + ","
            items = items + keys[j]
            j = j + 1
        end while
        if items <> "" then out.Push(items)
        i = i + 30
    end while
    return out
end function

function utParseCalLogos(data as dynamic) as object
    ' fetchLogos' answer: {"logos": {key: url}} — a
    ' value counts only when it is a non-blank primitive
    ' (a JSON null or a blank string is no logo).
    out = {}
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("logos") then return out
    logos = data.logos
    if logos = invalid or rkType(logos) <> "roAssociativeArray" then return out
    for each k in logos
        v = hmPrimStr(logos[k])
        if v <> "" then out[k] = v
    end for
    return out
end function

' ------------------------------------------------------------ make-a-channel (MakeGuideChannelDialog)
'
' TRANSLATION: GuideScreen.kt's MakeGuideChannelDialog
' (the available-genres / available-youtube-channels
' computations and the create call's shape) and
' PlayerApiClient.createSavedGuideChannel, at the same
' base commit as this file's header. Study:
' docs/pages/guide.md §7.4 + docs/pages/make-channel.md.
' The form itself lives in UtilityScreen's guide mode.

function utMakeChannelGenres(catalog as object) as object
    ' availableGenres: every genre of every movie, then
    ' every show, counted; count-descending (stable —
    ' first-seen order breaks ties, as Kotlin's
    ' groupingBy + sortedByDescending keeps it); take 18.
    counts = {}
    order = []
    if catalog <> invalid
        for each mv in catalog.movies
            for each g in mv.genres
                if counts.DoesExist(g)
                    counts[g] = counts[g] + 1
                else
                    counts[g] = 1
                    order.Push(g)
                end if
            end for
        end for
        for each sh in catalog.shows
            for each g in sh.genres
                if counts.DoesExist(g)
                    counts[g] = counts[g] + 1
                else
                    counts[g] = 1
                    order.Push(g)
                end if
            end for
        end for
    end if
    ' stable insertion sort by count, descending
    for i = 1 to order.Count() - 1
        j = i
        while j > 0 and counts[order[j - 1]] < counts[order[j]]
            tmp = order[j - 1]
            order[j - 1] = order[j]
            order[j] = tmp
            j = j - 1
        end while
    end for
    out = []
    for each g in order
        if out.Count() >= 18 then exit for
        out.Push(g)
    end for
    return out
end function

function utMakeChannelYoutubeChannels(catalog as object) as object
    ' availableYoutubeChannels: the catalog's YouTube
    ' channel titles (blank titles dropped — mapNotNull +
    ' isNotBlank), counted, count-descending stable,
    ' take 20.
    counts = {}
    order = []
    if catalog <> invalid
        for each v in catalog.youtube
            t = v.channelTitle
            if hmTrim(t) <> ""
                if counts.DoesExist(t)
                    counts[t] = counts[t] + 1
                else
                    counts[t] = 1
                    order.Push(t)
                end if
            end if
        end for
    end if
    for i = 1 to order.Count() - 1
        j = i
        while j > 0 and counts[order[j - 1]] < counts[order[j]]
            tmp = order[j - 1]
            order[j - 1] = order[j]
            order[j] = tmp
            j = j - 1
        end while
    end for
    out = []
    for each t in order
        if out.Count() >= 20 then exit for
        out.Push(t)
    end for
    return out
end function

function utMakeChannelDecades() as object
    ' The dialog's fixed decade list.
    return [1960, 1970, 1980, 1990, 2000, 2010, 2020]
end function

function utMakeChannelValidate(name as string, kinds as object) as string
    ' The dialog's submit validation, in its order; ""
    ' when the form may submit.
    if hmTrim(name) = "" then return "Give the channel a name."
    if kinds = invalid or kinds.Count() = 0 then return "Pick Movies, TV, YouTube, or any combination."
    return ""
end function

function utMakeChannelOrderNext(order as string) as string
    ' The dialog's order chip toggle: shuffle <-> in_order
    ' (the chip's clickable in GuideScreen.kt; the
    ' server's lineup ORDERS are exactly these two).
    if order = "shuffle" then return "in_order"
    return "shuffle"
end function

function utMakeChannelOrderLabel(order as string) as string
    ' The order chip's words: "Order: Shuffled" when
    ' shuffled, "Order: In Order" otherwise.
    if order = "shuffle" then return "Order: Shuffled"
    return "Order: In Order"
end function

function utMakeChannelSpec(name as string, kinds as object, genres as object, decades as object, ytChannels as object, kids as boolean, order as string) as object
    ' The GuideChannelSpec the dialog builds, in
    ' utParseGuideSpec's output shape (so a created channel
    ' can join the saved list directly): the name rides
    ' trimmed; studios/networks/people stay empty;
    ' collection/min_score/added_days/show stay unset.
    return {
        name: hmTrim(name), kinds: kinds, genres: genres,
        decades: decades, studios: [], networks: [],
        youtubeChannels: ytChannels,
        hasCollection: false, collection: "",
        hasMinScore: false, minScore: 0.0,
        kids: kids, hasAddedDays: false, addedDays: 0,
        hasShow: false, show: 0, people: [],
        order: order
    }
end function

function utStringListJson(items as object) as string
    out = "["
    first = true
    for each s in items
        if not first then out = out + ","
        first = false
        out = out + vxEscapeJsonString(s)
    end for
    return out + "]"
end function

function utIntListJson(items as object) as string
    out = "["
    first = true
    for each n in items
        if not first then out = out + ","
        first = false
        out = out + iplIntStr(n)
    end for
    return out + "]"
end function

function utMakeChannelBody(spec as object) as string
    ' a new channel: {"scope": "mine", "spec": {...}}
    return "{""scope"":""mine"",""spec"":" + utSpecJson(spec) + "}"
end function

function utEditChannelBody(spec as object) as string
    ' a change: PUT /api/player/guide/channels/<id> {"spec": {...}}
    return "{""spec"":" + utSpecJson(spec) + "}"
end function

' the spec as the server keeps it: every field the spec
' carries (an older channel's rules ride as they were),
' picks / exclude / air only when it has them, so an older
' server sees what it always did
function utSpecJson(spec as object) as string
    body = "{""name"":" + vxEscapeJsonString(hmTrim(spec.name))
    body = body + ",""kinds"":" + utStringListJson(spec.kinds)
    body = body + ",""genres"":" + utStringListJson(spec.genres)
    body = body + ",""decades"":" + utIntListJson(spec.decades)
    body = body + ",""studios"":" + utStringListJson(utListOr(spec, "studios"))
    body = body + ",""networks"":" + utStringListJson(utListOr(spec, "networks"))
    body = body + ",""youtube_channels"":" + utStringListJson(spec.youtubeChannels)
    if hmBoolOrDef(spec.hasCollection, false) then body = body + ",""collection"":" + vxEscapeJsonString(spec.collection) else body = body + ",""collection"":null"
    if hmBoolOrDef(spec.hasMinScore, false) then body = body + ",""min_score"":" + utNumStr(spec.minScore) else body = body + ",""min_score"":null"
    if spec.kids then body = body + ",""kids"":true" else body = body + ",""kids"":false"
    if hmBoolOrDef(spec.hasAddedDays, false) then body = body + ",""added_days"":" + iplIntStr(spec.addedDays) else body = body + ",""added_days"":null"
    if hmBoolOrDef(spec.hasShow, false) then body = body + ",""show"":" + iplIntStr(spec.show) else body = body + ",""show"":null"
    people = "["
    first = true
    for each pp in utListOr(spec, "people")
        if not first then people = people + ","
        first = false
        people = people + "{""id"":" + iplIntStr(pp.id) + ",""name"":" + vxEscapeJsonString(pp.name) + "}"
    end for
    body = body + ",""people"":" + people + "]"
    body = body + ",""order"":" + vxEscapeJsonString(spec.order)
    picks = utListOr(spec, "picks")
    if picks.Count() > 0 then body = body + ",""picks"":" + utPicksJson(picks, true)
    ex = utListOr(spec, "exclude")
    if ex.Count() > 0 then body = body + ",""exclude"":" + utPicksJson(ex, false)
    if hmBoolOrDef(spec.hasAir, false)
        a = spec.air
        body = body + ",""air"":{""rotate"":" + utBoolStr(a.rotate) + ",""blocks"":" + iplIntStr(a.blocks) + ",""daypart"":" + utBoolStr(a.daypart) + "}"
    end if
    return body + "}"
end function

function utListOr(aa as object, key as string) as object
    if aa.DoesExist(key) and aa[key] <> invalid and rkType(aa[key]) = "roArray" then return aa[key]
    return []
end function

function utBoolStr(b as dynamic) as string
    if hmBoolOrDef(b, false) then return "true"
    return "false"
end function

function utNumStr(n as dynamic) as string
    ' a score like 7 or 7.5, as json writes it
    i = Int(n)
    if i = n then return iplIntStr(i)
    return Str(n).Trim()
end function

' picks as json: a show or film id is a number, a youtube
' channel id words
function utPicksJson(picks as object, withWeight as boolean) as string
    out = "["
    first = true
    for each p in picks
        if not first then out = out + ","
        first = false
        if p.type = "youtube" then idJson = vxEscapeJsonString(p.id) else idJson = p.id
        item = "{""type"":""" + p.type + """,""id"":" + idJson
        if p.type = "show" and p.seasons <> invalid and p.seasons.Count() > 0 then item = item + ",""seasons"":" + utIntListJson(p.seasons)
        if withWeight then item = item + ",""weight"":" + iplIntStr(p.weight)
        out = out + item + "}"
    end for
    return out + "]"
end function

' the kind / genre / decade / channel toggles: a value
' in the list comes out, a value outside goes on the
' end (the dialog's toggleInList)
function utToggleString(list as object, value as string) as object
    out = []
    found = false
    for each v in list
        if v = value
            found = true
        else
            out.Push(v)
        end if
    end for
    if not found then out.Push(value)
    return out
end function

function utToggleInt(list as object, value as integer) as object
    out = []
    found = false
    for each v in list
        if v = value
            found = true
        else
            out.Push(v)
        end if
    end for
    if not found then out.Push(value)
    return out
end function

function utParseCreatedChannel(data as dynamic, sentSpec as object) as object
    ' createSavedGuideChannel's answer parse: root.channel
    ' must be an object (else the call errors); id reads
    ' its primitive content ("" when absent); scope falls
    ' back to the sent scope ("mine"); a present spec must
    ' decode (utParseGuideSpec), an absent one falls back
    ' to the spec that was sent.
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    if not data.DoesExist("channel") then return invalid
    ch = data.channel
    if ch = invalid or rkType(ch) <> "roAssociativeArray" then return invalid
    id = hmPrimStr(ch.id)
    scope = "mine"
    scopeF = lnStrField(ch, "scope")
    if scopeF.present then scope = scopeF.value
    spec = sentSpec
    if ch.DoesExist("spec") and ch.spec <> invalid
        spec = utParseGuideSpec(ch.spec)
        if spec = invalid then return invalid
    end if
    return { id: id, scope: scope, spec: spec }
end function

function utFavoritesFirst(numbered as object, favorites as dynamic) as object
    ' the schedule order: the favourites' indices, then
    ' every other channel's, each in number order.
    fav = {}
    if favorites <> invalid
        for each f in favorites
            if type(f) = "String" or type(f) = "roString" then fav[f] = true
        end for
    end if
    first = []
    rest = []
    for i = 0 to numbered.Count() - 1
        if fav.DoesExist(numbered[i].ch.id) then first.Push(i) else rest.Push(i)
    end for
    for each i in rest
        first.Push(i)
    end for
    return first
end function

sub utGuideInsertByNumber(list as object, c as object)
    ' a numbered channel goes before the first numbered
    ' one with a higher number (favourites schedule out of
    ' order); anything else (live) keeps its place.
    if c = invalid or not c.DoesExist("number") or rkType(c.number) <> "Integer"
        list.Push(c)
        return
    end if
    j = list.Count()
    while j > 0
        prev = list[j - 1]
        if prev = invalid or not prev.DoesExist("number") or rkType(prev.number) <> "Integer" then exit while
        if prev.number <= c.number then exit while
        j = j - 1
    end while
    if j = list.Count()
        list.Push(c)
        return
    end if
    tail = []
    while list.Count() > j
        tail.Push(list.Pop())
    end while
    list.Push(c)
    for k = tail.Count() - 1 to 0 step -1
        list.Push(tail[k])
    end for
end sub

' ------------------------------------------------------------ the server's schedule
'
' GET /api/player/guide/schedule (core/player/guide): the
' guide scheduled on the server, the web guide's own
' schedule, so this device skips building and scheduling
' every channel itself (about two minutes on a stick). A
' row is [start, end, type, id, detail_id, title,
' subtitle, art, premiere], start and end in seconds after
' the answer's base_s (small: exact even as the 32-bit
' floats ParseJSON can hand back).

function utServerSchedulePath(winStartSec as longinteger, winEndSec as longinteger, offset as integer, limit as integer, ids as object) as string
    q = "/api/player/guide/schedule?from=" + vxLongToStr(winStartSec * 1000&) + "&to=" + vxLongToStr(winEndSec * 1000&)
    if ids <> invalid and ids.Count() > 0
        safe = []
        for each id in ids
            t = hmPrimStr(id)
            ok = t <> ""
            for i = 1 to len(t)
                c = mid(t, i, 1)
                if not ((c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9") or c = "-" or c = "_" or c = ".")
                    ok = false
                    exit for
                end if
            end for
            if ok then safe.Push(t)
        end for
        if safe.Count() > 0 then return q + "&ids=" + hmJoinParts(safe, ",")
    end if
    return q + "&offset=" + iplIntStr(offset) + "&limit=" + iplIntStr(limit)
end function

function utServerBaseSec(answer as object) as longinteger
    if answer = invalid then return 0&
    t = hmPrimStr(answer.base_s)
    if t = "" then return 0&
    out = 0&
    for i = 1 to len(t)
        c = mid(t, i, 1)
        if c < "0" or c > "9" then return 0&
        out = out * 10& + (asc(c) - 48)
    end for
    return out
end function

function utServerProgram(row as object, baseSec as longinteger, base as string) as object
    detail = -1
    if row.Count() > 4 and row[4] <> invalid then detail = hmIntOrDef(row[4], -1)
    art = ""
    if row.Count() > 7 then art = hmResolveArtwork(base, hmPrimStr(row[7]))
    return {
        itemType: hmPrimStr(row[2]),
        itemId: hmPrimStr(row[3]),
        detailId: detail,
        title: hmPrimStr(row[5]),
        subtitle: hmPrimStr(row[6]),
        artworkUrl: art,
        startSec: baseSec + muLongOr(row[0], 0&),
        endSec: baseSec + muLongOr(row[1], 0&),
        premiere: row.Count() > 8 and hmIntOrDef(row[8], 0) = 1
    }
end function

' one channel of the answer, in utFinishOne's shape, so the
' grid, the tuner and favourites treat it like one built
' here. A music channel's blocks are merged here and its
' pool is the window's tracks in airing order (a tune
' starts at the one on now and plays on in that order).
function utServerChannel(c as object, baseSec as longinteger, base as string) as object
    mosaic = []
    if c.art <> invalid and rkType(c.art) = "roArray"
        for each a in c.art
            u = hmResolveArtwork(base, hmPrimStr(a))
            if u <> "" then mosaic.Push(u)
        end for
    end if
    raw = []
    if c.programs <> invalid and rkType(c.programs) = "roArray"
        for each row in c.programs
            if row <> invalid and rkType(row) = "roArray" and row.Count() >= 7 then raw.Push(utServerProgram(row, baseSec, base))
        end for
    end if
    kind = hmPrimStr(c.kind)
    isMusic = hmBoolOrDef(c.music, false)
    ch = {
        id: hmPrimStr(c.id),
        number: hmIntOrDef(c.number, 0),
        name: hmPrimStr(c.name),
        kind: kind,
        kindLabel: utKindLabel(kind),
        blurb: hmPrimStr(c.blurb),
        isMusic: isMusic,
        ordered: hmBoolOrDef(c.ordered, false),
        mosaic: mosaic,
        programs: raw,
        musicPool: [],
        liveTvChannelId: ""
    }
    if isMusic
        pool = []
        for each p in raw
            pool.Push({ key: "track:" + p.itemId, itemType: "track", itemId: p.itemId, detailId: p.detailId, title: p.title, subtitle: p.subtitle, seconds: (p.endSec - p.startSec), posterUrl: p.artworkUrl, backdropUrl: p.artworkUrl })
        end for
        ch.musicPool = pool
        ch.programs = utMusicBlocksFrom(ch, raw)
    end if
    return ch
end function


' ------------------------------------------------------------ live games (watch only)
' GET /api/games/sessions: the live game sessions anyone
' may watch (the server keeps the profile's age rating).
' A roku only ever watches a game: no games section, no
' co-op, no controller handoff. A row missing its id is
' skipped, never the whole list.
function utParseGameSessions(data as dynamic) as object
    out = []
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    if not data.DoesExist("sessions") or rkType(data.sessions) <> "roArray" then return out
    for each raw in data.sessions
        if raw <> invalid and rkType(raw) = "roAssociativeArray"
            id = utGameStr(raw, "id")
            if id <> ""
                viewers = 0
                if raw.DoesExist("viewer_count") and raw.viewer_count <> invalid
                    t = rkType(raw.viewer_count)
                    if t = "roInt" or t = "roInteger" or t = "Integer" or t = "roFloat" or t = "Float" or t = "Double" or t = "roDouble" then viewers = int(raw.viewer_count)
                end if
                out.Push({
                    id: id,
                    gameName: utGameStr(raw, "game_name"),
                    systemCode: utGameStr(raw, "system_code"),
                    boxart: utGameStr(raw, "boxart_url"),
                    hls: utGameStr(raw, "hls_url"),
                    viewers: viewers
                })
            end if
        end if
    end for
    return out
end function

function utGameStr(raw as object, key as string) as string
    if not raw.DoesExist(key) then return ""
    v = raw[key]
    if v = invalid then return ""
    t = rkType(v)
    if t = "roString" or t = "String" then return v
    return ""
end function

' the watch play request: the session's HLS stream, live
function utGameWatchPlayable(base as string, g as object) as object
    art = ""
    if g.boxart <> "" then art = utResolveServerPath(base, g.boxart)
    return {
        itemType: "game_watch",
        itemId: g.id,
        title: g.gameName,
        subtitle: "LIVE · " + ucase(g.systemCode),
        artwork: art,
        streamUrl: utResolveServerPath(base, g.hls),
        resumeMs: 0&,
        durationMs: 0&,
        parentId: "",
        isLiveGuide: false,
        startIntent: "watch"
    }
end function

' ------------------------------------------------------------ favorite channels: tune
' One channel of GET /guide/favorites/now (the /guide/schedule row
' shape), tuned the way the guide tunes a channel (gdTuneChannel):
' video plays the programme on now at its offset with the ones after
' it as the queue; music plays the window's tracks from the one on
' now. invalid when nothing is on at nowSec (the window ran out).
' Home's Favorite Channels row and the player's CH - / CH + use it.
function utFavTuneRequest(base as string, raw as dynamic, baseSec as longinteger, nowSec as longinteger) as dynamic
    if raw = invalid or rkType(raw) <> "roAssociativeArray" then return invalid
    ch = utServerChannel(raw, baseSec, base)
    if ch.id = "" then return invalid
    if ch.isMusic
        curId = ""
        if raw.programs <> invalid and rkType(raw.programs) = "roArray"
            for each row in raw.programs
                if row <> invalid and rkType(row) = "roArray" and row.Count() >= 7
                    pr = utServerProgram(row, baseSec, base)
                    if nowSec >= pr.startSec and nowSec < pr.endSec
                        curId = pr.itemId
                        exit for
                    end if
                end if
            end for
        end if
        if curId = "" then return invalid
        playables = utGuideMusicPlayables(base, ch, curId)
        if playables.Count() = 0 then return invalid
        rest = []
        for i = 1 to playables.Count() - 1
            rest.Push(playables[i])
        end for
        return muPlayRequest(playables[0], rest, "watch")
    end if
    cur = utGuideCurrentProgram(ch, nowSec)
    if cur = invalid then return invalid
    hand = utGuideVideoHandOff(base, ch, cur, nowSec)
    return muPlayRequest(hand.primary, hand.queue, "watch")
end function

' the channel next to currentId in the answer's order (wrapping), as
' {raw, request}; skips channels with nothing on now. invalid when
' there is no other channel to go to.
function utFavSurf(base as string, surf as dynamic, currentId as string, delta as integer, nowSec as longinteger) as dynamic
    if surf = invalid or rkType(surf) <> "roAssociativeArray" then return invalid
    chans = surf.channels
    if chans = invalid or rkType(chans) <> "roArray" then return invalid
    n = chans.Count()
    if n < 2 then return invalid
    at = -1
    for i = 0 to n - 1
        if rkType(chans[i]) = "roAssociativeArray" and hmPrimStr(chans[i].id) = currentId
            at = i
            exit for
        end if
    end for
    baseSec = hmBaseSec(surf.base_s)
    i = at
    if i < 0 and delta < 0 then i = 0
    for k = 1 to n
        i = ((i + delta) mod n + n) mod n
        if i = at then return invalid
        req = utFavTuneRequest(base, chans[i], baseSec, nowSec)
        if req <> invalid then return { raw: chans[i], request: req }
    end for
    return invalid
end function

' ── the channel maker (the web player's guide form, on a remote) ──

' the starters: one press fills the form
function utMakeStarters() as object
    return [
        { id: "picks", label: "Pick my own", hint: "shows, films and YouTube, any mix" },
        { id: "cartoons", label: "Saturday morning cartoons", hint: "animated shows fine for kids" },
        { id: "movies", label: "Movie night", hint: "well-rated films around the clock" },
        { id: "comfort", label: "Comfort TV", hint: "comedies, two episodes at a time" },
        { id: "new", label: "Just added", hint: "whatever came in this month" },
        { id: "show", label: "One show, start to finish", hint: "every episode, in order" }
    ]
end function

' a fresh form: a hand-picked channel, everything takes turns
function utMakeNewForm(genreOptions as object, ytOptions as object, pickables as object) as object
    return {
        name: "", kinds: [], genres: [], decades: [], yt: [], kids: false, order: "shuffle",
        picks: [], exclude: [], air: { rotate: true, blocks: 1, daypart: false },
        rulesOn: false, marathon: false, show: 0, showTitle: "",
        hasMinScore: false, minScore: 0.0, hasAddedDays: false, addedDays: 0,
        base: invalid, editing: invalid, query: "", hits: [], seasonsOpen: "", error: "",
        genreOptions: genreOptions, ytOptions: ytOptions, pickables: pickables
    }
end function

function utMakeHasWord(list as object, want as string) as string
    for each g in list
        if LCase(g) = LCase(want) then return g
    end for
    return want
end function

' a starter applied to the form
sub utMakeApplyStarter(f as object, id as string)
    keep = utMakeNewForm(f.genreOptions, f.ytOptions, f.pickables)
    keep.editing = f.editing
    for each k in keep
        f[k] = keep[k]
    end for
    if id = "cartoons"
        f.name = "Saturday morning"
        f.kinds = ["tv"]
        f.genres = [utMakeHasWord(f.genreOptions, "Animation")]
        f.kids = true
        f.air.blocks = 2
    else if id = "movies"
        f.name = "Movie night"
        f.kinds = ["movies"]
        f.hasMinScore = true
        f.minScore = 7.0
    else if id = "comfort"
        f.name = "Comfort TV"
        f.kinds = ["tv"]
        f.genres = [utMakeHasWord(f.genreOptions, "Comedy")]
        f.air.blocks = 2
    else if id = "new"
        f.name = "Just added"
        f.kinds = ["movies", "tv"]
        f.hasAddedDays = true
        f.addedDays = 30
        f.air.daypart = true
    else if id = "show"
        f.marathon = true
        f.order = "in_order"
    end if
    f.rulesOn = f.kinds.Count() > 0
end sub

' a saved channel opened for a change. one made before
' picks keeps how it aired: films in the evening
function utMakeFormFromSaved(ch as object, genreOptions as object, ytOptions as object, pickables as object) as object
    sp = ch.spec
    f = utMakeNewForm(genreOptions, ytOptions, pickables)
    f.editing = { id: ch.id, scope: ch.scope }
    f.base = sp
    f.name = sp.name
    f.kinds = sp.kinds
    f.genres = sp.genres
    f.decades = sp.decades
    f.yt = sp.youtubeChannels
    f.kids = sp.kids
    f.order = sp.order
    f.picks = utListOr(sp, "picks")
    f.exclude = utListOr(sp, "exclude")
    f.hasMinScore = sp.hasMinScore
    f.minScore = sp.minScore
    f.hasAddedDays = sp.hasAddedDays
    f.addedDays = sp.addedDays
    if sp.hasShow
        f.marathon = true
        f.show = sp.show
    end if
    if hmBoolOrDef(sp.hasAir, false)
        f.air = { rotate: sp.air.rotate, blocks: sp.air.blocks, daypart: sp.air.daypart }
    else if f.picks.Count() = 0
        f.air = { rotate: true, blocks: 1, daypart: true }
    end if
    f.rulesOn = f.kinds.Count() > 0
    return f
end function

' the spec the form makes: an edited channel's untouched
' rules (studios, networks, collection, people) ride along
function utMakeFormSpec(f as object) as object
    base = f.base
    sp = {
        name: hmTrim(f.name), kinds: f.kinds, genres: f.genres, decades: f.decades,
        studios: [], networks: [], youtubeChannels: f.yt,
        hasCollection: false, collection: "",
        hasMinScore: f.hasMinScore, minScore: f.minScore,
        kids: f.kids, hasAddedDays: f.hasAddedDays, addedDays: f.addedDays,
        hasShow: false, show: 0, people: [], order: f.order,
        picks: [], exclude: [], hasAir: true, air: f.air
    }
    if not f.rulesOn
        sp.kinds = []
    else
        sp.exclude = f.exclude
    end if
    if base <> invalid
        sp.studios = base.studios
        sp.networks = base.networks
        sp.hasCollection = base.hasCollection
        sp.collection = base.collection
        sp.people = base.people
    end if
    if f.marathon
        sp.hasShow = f.show > 0
        sp.show = f.show
        sp.order = "in_order"
        sp.kinds = []
        sp.hasAir = false
    else
        sp.picks = f.picks
    end if
    return sp
end function

' why it can't be saved yet, or ""
function utMakeValidate(f as object) as string
    if hmTrim(f.name) = "" then return "Give the channel a name."
    if f.marathon
        if f.show <= 0 then return "Pick the show."
        return ""
    end if
    if f.picks.Count() = 0 and (not f.rulesOn or f.kinds.Count() = 0) then return "Add a show, film or YouTube channel, or turn on a rule."
    return ""
end function

' everything a channel can pick, from the decoded catalog
' (built on the task: the screen only gets this summary)
function utMakePickables(catalog as object) as object
    out = []
    if catalog = invalid then return out
    for each sh in catalog.shows
        detail = "Show"
        if sh.year > 0 then detail = detail + " · " + iplIntStr(sh.year)
        out.Push({ key: "show:" + iplIntStr(sh.id), type: "show", id: iplIntStr(sh.id), title: sh.title, detail: detail })
    end for
    for each mv in catalog.movies
        detail = "Film"
        if mv.year > 0 then detail = detail + " · " + iplIntStr(mv.year)
        out.Push({ key: "movie:" + iplIntStr(mv.id), type: "movie", id: iplIntStr(mv.id), title: mv.title, detail: detail })
    end for
    seen = {}
    counts = {}
    for each v in catalog.youtube
        if v.channelId <> ""
            if counts.DoesExist(v.channelId) then counts[v.channelId] = counts[v.channelId] + 1 else counts[v.channelId] = 1
        end if
    end for
    for each v in catalog.youtube
        cid = v.channelId
        if cid <> "" and not seen.DoesExist(cid)
            seen[cid] = true
            t = v.channelTitle
            if hmTrim(t) = "" then t = cid
            n = counts[cid]
            word = " videos"
            if n = 1 then word = " video"
            out.Push({ key: "youtube:" + cid, type: "youtube", id: cid, title: t, detail: "YouTube · " + iplIntStr(n) + word })
        end if
    end for
    return out
end function

' titles that start with the words first, then those that
' contain them; onlyType "" for all
function utMakeSearch(all as object, query as string, onlyType as string, limit as integer) as object
    q = LCase(hmTrim(query))
    if q = "" then return []
    starts = []
    inside = []
    for each p in all
        if onlyType = "" or p.type = onlyType
            t = LCase(p.title)
            if Left(t, Len(q)) = q
                starts.Push(p)
            else if Instr(1, t, q) > 0
                inside.Push(p)
            end if
        end if
    end for
    out = []
    for each p in starts
        if out.Count() >= limit then return out
        out.Push(p)
    end for
    for each p in inside
        if out.Count() >= limit then return out
        out.Push(p)
    end for
    return out
end function

function utMakeFindPick(picks as object, key as string) as integer
    for i = 0 to picks.Count() - 1
        if picks[i].key = key then return i
    end for
    return -1
end function

function utMakeTogglePick(picks as object, p as object) as object
    out = []
    found = false
    for each x in picks
        if x.key = p.key then found = true else out.Push(x)
    end for
    if not found then out.Push({ type: p.type, id: p.id, key: p.key, weight: 2, seasons: invalid })
    return out
end function

function utMakeRemovePick(picks as object, key as string) as object
    out = []
    for each x in picks
        if x.key <> key then out.Push(x)
    end for
    return out
end function

sub utMakeSetWeight(picks as object, key as string, weight as integer)
    i = utMakeFindPick(picks, key)
    if i >= 0 then picks[i].weight = weight
end sub

' a season in or out; every season (or none) is the whole show
sub utMakeToggleSeason(picks as object, key as string, season as integer, allSeasons as object)
    i = utMakeFindPick(picks, key)
    if i < 0 then return
    cur = picks[i].seasons
    if cur = invalid then cur = allSeasons
    want = utToggleInt(cur, season)
    if want.Count() = 0 or want.Count() = allSeasons.Count()
        picks[i].seasons = invalid
    else
        sorted = []
        for each sn in allSeasons
            for each x in want
                if x = sn then sorted.Push(sn)
            end for
        end for
        picks[i].seasons = sorted
    end if
end sub

function utMakeMovePick(picks as object, key as string, by as integer) as object
    i = utMakeFindPick(picks, key)
    j = i + by
    if i < 0 or j < 0 or j >= picks.Count() then return picks
    out = []
    for each x in picks
        out.Push(x)
    end for
    t = out[i]
    out[i] = out[j]
    out[j] = t
    return out
end function

' "turns" / "shuffle" / "in_order"
function utMakeFlowOf(f as object) as string
    if f.order = "in_order" then return "in_order"
    if not f.air.rotate then return "shuffle"
    return "turns"
end function

sub utMakeApplyFlow(f as object, flow as string)
    if flow = "in_order"
        f.order = "in_order"
        f.air.rotate = false
    else if flow = "shuffle"
        f.order = "shuffle"
        f.air.rotate = false
    else
        f.order = "shuffle"
        f.air.rotate = true
    end if
end sub

' POST /api/player/guide/channels/preview's answer: the
' next programs, start in epoch seconds
function utParsePreview(data as dynamic) as dynamic
    if data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    base = val(hmPrimStr(data.base_s))
    fields = ["start", "end", "type", "id", "detail_id", "title", "subtitle", "art", "premiere"]
    if data.DoesExist("fields") and rkType(data.fields) = "roArray" then fields = data.fields
    iStart = -1
    iTitle = -1
    iSub = -1
    for i = 0 to fields.Count() - 1
        if fields[i] = "start" then iStart = i
        if fields[i] = "title" then iTitle = i
        if fields[i] = "subtitle" then iSub = i
    end for
    rows = []
    if data.DoesExist("programs") and rkType(data.programs) = "roArray"
        for each r in data.programs
            if rkType(r) = "roArray" and iStart >= 0 and iTitle >= 0 and r.Count() > iTitle
                subt = ""
                if iSub >= 0 and r.Count() > iSub then subt = hmPrimStr(r[iSub])
                rows.Push({ start: base + val(hmPrimStr(r[iStart])), title: hmPrimStr(r[iTitle]), subtitle: subt })
            end if
        end for
    end if
    return {
        count: hmIntOrDef(data.count, 0),
        hours: val(hmPrimStr(data.hours)),
        blurb: hmPrimStr(data.blurb),
        rows: rows
    }
end function
