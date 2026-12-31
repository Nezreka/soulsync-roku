' citylogic.brs: soul city's rules, the roku's half of the web screensaver
' (webui/src/routes/player/-ui/screensaver: journey.ts, city-life.ts,
' engine.ts, store.ts, idle.ts). pure functions only: no nodes, no
' registry, so the desktop harness runs every one (tests/test_city.brs).
'
' the web draws the whole city every frame. here the still street comes
' baked (tools/city/bake_world.mjs, served from the server's
' /static/screensaver/roku/) and moves as SceneGraph planes; these
' functions say which tiles and sprites a plane needs at a given moment,
' where the things that move on their own are, and when the saver starts
' and stops. components/city/SoulCity.brs turns their answers into nodes.
'
' names follow the web's: t is the journey clock in seconds, scroll is
' t * speed, a district is one 6480 px stretch of the route, w the scene
' width (1920).

' ------------------------------------------------------------ the web's helpers

function cyMod(x as float, n as float) as float
    return x - n * Int(x / n)
end function

' journey.ts hash(): a stable pseudo-random 0..1 per integer. a roku's
' sin() is single precision, so the values differ from the web's; only
' things the roku decides for itself go through it (what the bake decided
' comes precomputed in city.json)
function cyHash(i as float) as float
    return cyMod(Sin(i * 73.41 + 97) * 19373, 1)
end function

' city-life.ts noise()
function cyNoise(i as float) as float
    return cyMod(Sin(i * 91.172) * 9283, 1)
end function

' journey.ts ease() and city-life.ts ramp(): the same smoothstep
function cyEase(v as float) as float
    x = v
    if x < 0 then x = 0.0
    if x > 1 then x = 1.0
    return x * x * (3 - 2 * x)
end function

function cyWave(x as float) as float
    return 0.5 + 0.5 * Sin(x)
end function

function cyClamp(v as float, lo as float, hi as float) as float
    if v < lo then return lo
    if v > hi then return hi
    return v
end function

' ------------------------------------------------------------ the route

' the plan's numbers the logic needs, from city.json's plan (or the
' defaults below when the pack isn't in yet: the offline scene)
function cyPlan(p as dynamic) as object
    out = {
        route: ["downtown", "neighborhood", "beacon", "valley", "highway", "cruise"],
        motion: {walkMin:8, walkSpread:10, pathPace:10, paradeSlow:9, paradeFast:15, gullRadius:490, gullRate:0.14, roomStep:5.75, roomMin:4, roomMax:10},
        spacing: 6480, buffer: 2160, speed: 36,
        lanes: [{ width: 142, groundOffset: 68, speed: -130, spacing: 535 }, { width: 163, groundOffset: 10, speed: 164, spacing: 628 }],
        findPeriod: 53, findStart: 13, findDuration: 25, beaconPeriod: 12,
        find: [], curioSizes: [],
        rail: { track: 736, speed: 97, interval: 71 }
    }
    if p = invalid or rkType(p) <> "roAssociativeArray" then return cyPlanDerived(out)
    if p.motion <> invalid and rkType(p.motion) = "roAssociativeArray"
        for each field in out.motion.Keys()
            if p.motion[field] <> invalid and Val(p.motion[field].ToStr()) > 0 then out.motion[field] = p.motion[field]
        end for
    end if
    if p.route <> invalid then out.route = p.route
    if p.block <> invalid then out.spacing = p.block
    if p.buffer <> invalid then out.buffer = p.buffer
    if p.speed <> invalid then out.speed = p.speed
    if p.lanes <> invalid then out.lanes = p.lanes
    if p.findPeriod <> invalid then out.findPeriod = p.findPeriod
    if p.findStart <> invalid then out.findStart = p.findStart
    if p.findDuration <> invalid then out.findDuration = p.findDuration
    if p.beaconPeriod <> invalid then out.beaconPeriod = p.beaconPeriod
    if p.find <> invalid then out.find = p.find
    if p.curioSizes <> invalid then out.curioSizes = p.curioSizes
    if p.railway <> invalid then out.rail = { track: p.railway.track, speed: p.railway.speed, interval: p.railway.interval }
    return cyPlanDerived(out)
end function

' Motion defaults for older packs. The shared plan comes from journey.json.
function cyStreetPace(plan as object, k as integer, seed as integer) as float
    return plan.speed + plan.motion.walkMin + cyHash(k + seed) * plan.motion.walkSpread
end function

function cyTravel(distance as float, extent as float) as object
    d = cyMod(distance, 2 * extent)
    if d < extent then return {offset:d, facing:1}
    return {offset:2 * extent - d, facing:-1}
end function

function cyGullFacing(plan as object, angle as float) as integer
    if plan.motion.gullRadius * plan.motion.gullRate * Cos(angle) > plan.speed then return 1
    return -1
end function

function cyParade(plan as object, i as integer) as object
    pace = plan.speed + plan.motion.paradeFast
    if i mod 2 = 1 then pace = plan.speed + plan.motion.paradeSlow
    if i mod 3 = 0 then return {pace:pace, facing:-1, startX:5150}
    return {pace:pace, facing:1, startX:-950}
end function

' Rotate a sampled loop to the current journey time when a tile comes into
' range. Interpolate both ends so a seek never restarts the animation.
function cyAccentPath(track as object, t as float, leftX as float) as object
    start = 24 * cyMod(t/track.period + track.phase,1)
    base = Int(start)
    fraction = start - base
    a = track.frames[base]
    b = track.frames[base+1]
    first = []
    for ch = 0 to 2
        first.Push(a[ch] + fraction*(b[ch]-a[ch]))
    end for
    times = [0.0]
    values = [first[2]]
    points = [[leftX+first[0],first[1]]]
    for n = 1 to 24
        at = (n-fraction)/24
        if at >= 1 then exit for
        idx = (base+n) mod 24
        v = track.frames[idx]
        times.Push(at)
        values.Push(v[2])
        points.Push([leftX+v[0],v[1]])
    end for
    times.Push(1.0)
    values.Push(first[2])
    points.Push(points[0])
    return {times:times,points:points,values:values}
end function

' how far across its window a guest has walked: it waits for the light, then takes 3 seconds
function cyGuestProgress(elapsed as float) as float
    return cyClamp((elapsed-0.45)/3,0,1)
end function

' Keep the baked eight frames in a 46-second loop, with 4-10 seconds between changes.
function cyRoomClock(motion as object, t as float) as object
    lo = motion.roomMin
    hi = motion.roomMax
    mid = cyClamp((8*motion.roomStep-4*lo-hi)/3,lo,hi)
    holds = [lo,mid,lo,hi,mid,lo,mid,lo]
    duration = 4*lo+3*mid+hi
    elapsed = cyMod(t,duration)
    frame = 0
    while frame < 7 and elapsed >= holds[frame]
        elapsed = elapsed - holds[frame]
        frame = frame + 1
    end while
    return {frame:frame, elapsed:elapsed, holds:holds, duration:duration}
end function

function cyPlanDerived(p as object) as object
    p.block = p.spacing - p.buffer
    p.lap = p.spacing * p.route.Count()
    return p
end function

' journey.ts district()
function cyDistrict(plan as object, i as integer) as string
    n = plan.route.Count()
    return plan.route[Int(cyMod(i, n))]
end function

' ------------------------------------------------------------ tiles: load ahead, drop behind

' the baked tiles a moment needs: every tile on screen plus `ahead` px of
' road still to come (its texture loads while it's off screen), nothing
' behind. tiles are numbered along the endless road; tile k shows the
' pack's tile k mod tilesPerLap
function cyTileWindow(scroll as float, width as float, tile as integer, ahead as float) as object
    first = Int(scroll / tile)
    last = Int((scroll + width + ahead) / tile)
    return { first: first, last: last }
end function

' a lap's tile for road tile k
function cyTileAsset(k as integer, tiles as integer) as integer
    return Int(cyMod(k, tiles))
end function

' what to add and what to drop: `have` maps a tile's key (its number as a
' string) to anything; the answer lists road tile numbers
function cyWindowDiff(have as object, first as integer, last as integer) as object
    add = []
    for k = first to last
        if not have.DoesExist(k.ToStr()) then add.Push(k)
    end for
    drop = []
    for each key in have
        k = Val(key)
        if k < first or k > last then drop.Push(Int(k))
    end for
    return { add: add, drop: drop }
end function

' ------------------------------------------------------------ the sky (city(), engine skyAt())

' the local hour, 0..24 (solarHour without a weather report)
function cyHourOf(dt as object) as float
    return dt.GetHours() + dt.GetMinutes() / 60.0 + dt.GetSeconds() / 3600.0
end function

' the hour's light. clouds is the web's no-weather 0.28
function cySky(hour as float, w as float, clouds = 0.28 as float) as object
    day = hour >= 6 and hour < 18
    progress = cyMod(hour - 6, 12) / 12.0
    arc = cyEase(Sin(progress * 3.14159265) * 3)
    out = {
        day: day,
        progress: progress,
        dayWash: 0.0,
        daylight: 0.0,
        cloudWash: clouds * 0.58,
        sunAlpha: cyEase(cyMin(progress, 1 - progress) * 25) * (1 - clouds * 0.78),
        sunX: w * (0.11 + 0.78 * progress),
        sunY: 465 - 320 * Sin(progress * 3.14159265)
    }
    if day
        out.dayWash = arc
        out.daylight = arc * (1 - clouds * 0.55)
    end if
    sky = cySkyAt(hour)
    out.skyFrom = sky.from
    out.skyTo = sky.to
    return out
end function

' what the sky's picture is made from, in steps nobody could see between
function cySkyKey(sky as object) as string
    return sky.skyFrom + sky.skyTo + " " + Int(sky.dayWash * 128 + 0.5).ToStr() + " " + Int(sky.cloudWash * 128 + 0.5).ToStr()
end function

' a light mask covers its parent's whole box and is nearly all empty. the
' pack says which part has light in it (sprites[key].lit, as 0..1 of the
' box): draw that alone. invalid: nothing to draw. a pack from before
' dec 2026 doesn't say, and gets the whole mask
function cyLitPart(sp as dynamic, x as float, y as float, w as float, h as float) as object
    if sp = invalid then return invalid
    lit = sp.lit
    if lit = invalid then return { file: sp.file, x: x, y: y, w: w, h: h }
    if lit.w <= 0 or lit.h <= 0 then return invalid
    return { file: lit.file, x: x + lit.x * w, y: y + lit.y * h, w: lit.w * w, h: lit.h * h }
end function

function cyMin(a as float, b as float) as float
    if a < b then return a
    return b
end function

' engine.ts skyAt() for the city scene (manifest.json: sky, skyDawn,
' skyDusk): the base sky most of the day, dawn around 06:15, dusk 18:15
function cySkyAt(hour as float) as object
    base = { from: "#0d0621", to: "#43257e" }
    dawn = { from: "#120b31", to: "#6d5ba6" }
    dusk = { from: "#170a38", to: "#8a4470" }
    keys = [[0, base], [4.75, base], [6.25, dawn], [7.75, base], [16.5, base], [18.25, dusk], [19.75, base], [24, base]]
    h = cyMod(hour, 24)
    for i = 1 to keys.Count() - 1
        if h <= keys[i][0]
            h0 = keys[i - 1][0]
            p0 = keys[i - 1][1]
            h1 = keys[i][0]
            p1 = keys[i][1]
            if p0.from = p1.from and p0.to = p1.to then return p0
            f = (h - h0) / (h1 - h0)
            return { from: cyMixHex(p0.from, p1.from, f), to: cyMixHex(p0.to, p1.to, f) }
        end if
    end for
    return base
end function

' engine.ts mixHex()
function cyMixHex(a as string, b as string, t as float) as string
    f = cyClamp(t, 0, 1)
    out = "#"
    for i = 0 to 2
        ca = Val(Mid(a, 2 + i * 2, 2), 16)
        cb = Val(Mid(b, 2 + i * 2, 2), 16)
        v = Int(ca + (cb - ca) * f + 0.5)
        out = out + cyHex2(v)
    end for
    return out
end function

function cyHex2(v as integer) as string
    digits = "0123456789abcdef"
    return Mid(digits, Int(v / 16) + 1, 1) + Mid(digits, (v mod 16) + 1, 1)
end function

' "#rrggbb" (and an 0..1 alpha) as a scenegraph colour
function cyColor(hex as string, alpha = 1.0 as float) as string
    a = Int(cyClamp(alpha, 0, 1) * 255 + 0.5)
    return "0x" + UCase(Mid(hex, 2, 6) + cyHex2(a))
end function

' "#rrggbb" as the solid 0xRRGGBBAA integer a bitmap draws with
function cyColorInt(hex as string) as integer
    return (Val(Mid(hex, 2, 2), 16) << 24) + (Val(Mid(hex, 4, 2), 16) << 16) + (Val(Mid(hex, 6, 2), 16) << 8) + 255
end function

' ------------------------------------------------------------ far planes

' city(): the cirrus rows. row j's cloud i sits at i * gap on its plane
function cyCirrus(i as integer, j as integer) as object
    gap = 690
    if j = 1 then gap = 970
    width = gap * (0.44 + cyHash(i + 37 * j) * 0.54)
    alpha = 0.12 + 0.28 * 0.52
    if j = 1 then alpha = 0.36 + 0.28 * 0.52
    return {
        x: i * gap, y: 78 + j * 130 + cyHash(i) * 140,
        w: width, h: width * 724 / 2172 * (0.78 + 0.42 * cyHash(i + 93)),
        flip: cyHash(i + 71 * j) > 0.5, alpha: cyMin(1, alpha)
    }
end function

function cyCirrusSpeed(j as integer) as float
    if j = 1 then return 6.2
    return 1.65
end function

' city(): the ridge rows, mirror-tiled. tile n of row j on its plane
function cyRidge(n as integer, j as integer) as object
    span = 2340
    alpha = 1.0
    if j = 1
        span = 1860
        alpha = 1.0
    end if
    h = span * 724 / 2108
    return { x: n * span, y: 953 - h, w: span + 1, h: h, flip: (n mod 2) <> 0, alpha: alpha }
end function

function cyRidgeSpeed(j as integer) as float
    if j = 1 then return 8
    return 4
end function

' the far towers (journey.json strips with parallax 0.56): downtown's two
' on the towers plane, which slides at 0.56 of the street
function cyTowers(plan as object, i as integer) as object
    if cyDistrict(plan, i) <> "downtown" then return []
    base = i * plan.spacing * 0.56
    return [
        { key: i.ToStr() + "a", x: base - 120, w: 2470, bottom: 899, alpha: 1.0 },
        { key: i.ToStr() + "b", x: base + 2290, w: 1810, bottom: 901, alpha: 1.0 }
    ]
end function

' ------------------------------------------------------------ street lamps (journey.ts streetLamp, lampPower)

function cyStreetLamp(plan as object, k as integer) as dynamic
    offset = cyMod(k * 360, plan.spacing)
    zone = cyDistrict(plan, Int(k * 360 / plan.spacing))
    if offset >= plan.block and cyMod(offset, 720) <> 0 then return invalid
    if zone = "valley" and offset < plan.block and cyMod(offset, 1080) <> 0 then return invalid
    kind = 0
    if zone = "highway" and offset < plan.block
        kind = 2
    else if zone = "neighborhood" or zone = "valley"
        kind = 1
    end if
    scale = [0.209, 0.255, 0.48][kind]
    return {
        kind: kind, scale: scale,
        bulb: k * 360 + 22 + [0, 195, 245][kind] * scale,
        top: 957 - [710, 665, 809][kind] * scale
    }
end function

' does pole k flicker (one in five)?
function cyLampFlickers(k as integer, seed as integer) as boolean
    return cyMod(k + seed, 5) = 0
end function

' lampPower's dip shape within its 47 s cycle, at `elapsed`
function cyLampDip(elapsed as float) as float
    return 1 - 0.68 * cyEase(cyMin(elapsed / 0.13, (0.48 - elapsed) / 0.26)) - 0.24 * cyEase(cyMin((elapsed - 0.55) / 0.1, (0.87 - elapsed) / 0.22))
end function

' a flickering lamp as a looping 47 s opacity animation that starts now:
' the dip's own breakpoints, rotated so the loop begins at the pole's
' present phase. {key: [], keyValue: []}
function cyLampLoop(t as float, k as integer, seed as integer) as object
    period = 47.0
    e0 = cyMod(t + 47 * cyHash(k + seed), period)
    marks = [0, 0.065, 0.13, 0.25, 0.37, 0.48, 0.55, 0.6, 0.65, 0.76, 0.87, 1.0]
    pts = []
    for each e in marks
        pts.Push({ f: cyMod(e - e0, period) / period, v: cyLampDip(e) })
    end for
    ' sort by position in the loop (a dozen points: insertion sort)
    for i = 1 to pts.Count() - 1
        j = i
        while j > 0 and pts[j - 1].f > pts[j].f
            tmp = pts[j - 1]
            pts[j - 1] = pts[j]
            pts[j] = tmp
            j = j - 1
        end while
    end for
    key = [0.0]
    vals = [cyLampDip(e0)]
    for each p in pts
        if p.f > key[key.Count() - 1]
            key.Push(p.f)
            vals.Push(p.v)
        end if
    end for
    key.Push(1.0)
    vals.Push(vals[0])
    return { key: key, keyValue: vals }
end function

' ------------------------------------------------------------ traffic (journey.ts vehicle, trafficGroup)

' the vehicle dealt to lane slot `slot`: the sprite's key in city.json
function cyVehicle(slot as integer, dir as integer, seed as integer, laneIdx as integer) as string
    i = slot + Int(cyMod(seed, 541))
    if dir <= 0 then i = i + 73
    visitor = dir > 0 and cyMod(i, 15) = 0
    service = not visitor and cyMod(i, 6) = 1
    batch = Int(i / 16)
    mult = 11
    if cyHash(batch) > 0.5 then mult = 5
    ordinary = Int(cyMod(i * mult + Int(cyHash(batch + 37) * 16), 16))
    sheet = "commuters"
    index = ordinary mod 8
    if visitor
        sheet = "visitors"
        index = Int(cyMod(Int(i / 15) * 3, 8))
    else if service
        sheet = "workday"
        index = Int(cyMod(Int(i / 6) * 5, 8))
    else if ordinary < 8
        sheet = "fleet"
    end if
    return "car-" + laneIdx.ToStr() + "-" + sheet + "-" + index.ToStr()
end function

' a lane's four cars of group g, as places on the lane's own plane (the
' plane slides by t * lane.speed; the web's small 14 px wobble is dropped)
function cyTrafficGroup(g as integer, lane as object, seed as integer) as object
    sign = 1
    if lane.speed < 0 then sign = -1
    key = g * 4 + seed + sign * 103
    clearance = lane.width * 2.62
    slack = 4 * (lane.spacing - clearance)
    offs = []
    for i = 0 to 3
        offs.Push(cyHash(key + i) * slack)
    end for
    for i = 1 to 3
        j = i
        while j > 0 and offs[j - 1] > offs[j]
            tmp = offs[j - 1]
            offs[j - 1] = offs[j]
            offs[j] = tmp
            j = j - 1
        end while
    end for
    out = []
    for i = 0 to 3
        out.Push(g * 4 * lane.spacing + i * clearance + offs[i])
    end for
    return out
end function

' the lane groups that can show a car on screen at time t
function cyTrafficGroups(lane as object, t as float, w as float) as object
    travel = t * lane.speed
    span = 4 * lane.spacing
    return { first: Int((-travel - 320 - span) / span), last: Int((w + 320 - travel) / span) }
end function

' ------------------------------------------------------------ things that pass (journey.ts skyPass, migration, city-life banner)

function cySkyPass(t as float, plan as object) as object
    interval = plan.spacing / plan.speed / 2
    turn = Int(t / interval)
    id = [0, 2, 1, 0, 2, 1, 0, 2, 3, 1, 0, 2][Int(cyMod(turn, 12))]
    duration = [29, 24, 51, 45][id]
    start = turn * interval + 5
    return { id: id, turn: turn, start: start, duration: duration, progress: (t - start) / duration }
end function

' where pass `id` is at progress p (screen px)
function cySkyAt2(id as integer, p as float, t as float, w as float) as object
    y = [191, 114, 228, 246][id] + [62, -108, 26, 88][id] * (p - 0.5)
    if id = 3 then y = y + 33 * Sin(t * 0.48)
    if id = 2 then y = y + 7 * Sin(t * 0.32)
    return { x: w + 310 - p * (w + 620), y: y }
end function

' migration(): the geese's 73 s cycle (flying 8..41 s of it)
function cyFlock(t as float, seed as integer) as object
    turn = Int(t / 73)
    dir = -1
    if (turn mod 2) <> 0 then dir = 1
    count = 6 + Int(cyHash(turn) * 6)
    return { turn: turn, start: turn * 73 + 8, duration: 33, dir: dir, count: count, y: 185 + cyHash(turn + seed) * 140 }
end function

' city-life banner(): every 180 s something crosses high up: the biplane
' with its SOUL CITY streamer, or a flying car, or a balloon
function cyBannerPass(t as float, seed as integer, plan as object) as object
    period = plan.spacing / plan.speed
    n = Int(t / period)
    begin = n * period + 55 + 14 * cyNoise(n * 43 + seed + 7)
    if (Int(cyMod(n + seed, 2))) = 1
        car = Int(cyMod(n + seed, 4)) = 1
        if car then return { kind: "car", n: n, start: begin, duration: 13 }
        return { kind: "balloon", n: n, start: begin, duration: 59 }
    end if
    return { kind: "plane", n: n, start: begin, duration: 40 }
end function

' ------------------------------------------------------------ landmarks that hold their place

' the lighthouse and the liner (bay()): screen x of their anchor while
' their district (screen x = x) passes
function cyBayAnchor(x as float, w as float) as float
    return x + 2160 + 1160 * cyDrift((w / 2 - x - 2160) / 2000)
end function

' the castle hill and the cove cabin (railway())
function cyCastleHill(x as float, speed as float) as float
    seconds = -x / speed
    return x + 2460 + 620 * cyDrift((seconds - 42) / 44)
end function

function cyCoveCabin(x as float, speed as float) as float
    seconds = -x / speed
    return x + 1640 + cyClamp((seconds - 42) * 6, -200, 200)
end function

' a landmark's key frames on the street's own plane (world x), while
' district world x xw is on screen from time t0 to t1. sampled every
' `stepSec`: the functions are piecewise linear, so a few samples land
' on them exactly between their two kinks
function cyAnchorFrames(kind as string, xw as float, t0 as float, t1 as float, plan as object, w as float, stepSec as float) as object
    key = []
    vals = []
    t = t0
    while true
        scroll = t * plan.speed
        x = xw - scroll
        if kind = "bay"
            sx = cyBayAnchor(x, w)
        else if kind = "castle"
            sx = cyCastleHill(x, plan.speed)
        else
            sx = cyCoveCabin(x, plan.speed)
        end if
        key.Push((t - t0) / (t1 - t0))
        vals.Push(sx + scroll)
        if t >= t1 then exit while
        t = t + stepSec
        if t > t1 then t = t1
    end while
    return { key: key, keyValue: vals }
end function

' when a district at world x is on screen (plus margin), in journey time
function cyOnScreen(xw as float, width as float, margin as float, plan as object, w as float) as object
    return { t0: (xw - w - margin) / plan.speed, t1: (xw + width + margin) / plan.speed }
end function

' ------------------------------------------------------------ the lighthouse beam (beaconSweep)

function cyBeacon(time as float, seed as integer, plan as object) as object
    turns = (time - 240) / plan.beaconPeriod
    angle = (cyMod(turns, 1) - 0.5) * 6.2831853
    depth = Cos(angle)
    return { depth: depth, dx: 540 * Sin(angle), y: 655 + 199 * depth }
end function

' one sweep as key frames for the beam sprite (pivot at the lamp, 545 up
' the screen): rotation in radians (scenegraph turns counter-clockwise),
' the sprite's scale for its length and spread, and its opacity
function cyBeamLoop(plan as object, steps as integer) as object
    key = []
    rot = []
    scl = []
    alpha = []
    prev = invalid
    turn = 0.0
    for s = 0 to steps
        f = s / steps
        time = 240 + f * plan.beaconPeriod
        b = cyBeacon(time, 0, plan)
        dy = b.y - 545
        length = Sqr(b.dx * b.dx + dy * dy)
        a = -cyAtan2(dy, b.dx)
        if prev <> invalid
            while a - prev > 3.14159265
                a = a - 6.2831853
            end while
            while a - prev < -3.14159265
                a = a + 6.2831853
            end while
        end if
        prev = a
        key.Push(f)
        rot.Push(a)
        scl.Push([length / 512, (68 + b.depth * 31) / 80])
        alpha.Push(0.71 + 0.29 * cyWave(b.depth * 1.5))
    end for
    return { key: key, rotation: rot, scale: scl, opacity: alpha }
end function

function cyAtan2(y as float, x as float) as float
    if x > 0 then return Atn(y / x)
    if x < 0 and y >= 0 then return Atn(y / x) + 3.14159265
    if x < 0 and y < 0 then return Atn(y / x) - 3.14159265
    if y > 0 then return 1.5707963
    if y < 0 then return -1.5707963
    return 0.0
end function

' ------------------------------------------------------------ the express (expressAt)

' the train's head on the street plane for the highway district at world
' x xw: it runs 97 px/s along the line, a new one every 71 s
function cyExpress(t as float, xw as float, plan as object) as object
    seconds = t - xw / plan.speed
    phase = cyMod(seconds + 1, plan.rail.interval)
    coaches = 5
    if cyMod(Int((seconds + 1) / plan.rail.interval), 2) <> 0 then coaches = 3
    return { head: xw + plan.block - phase * plan.rail.speed, phase: phase, coaches: coaches, left: plan.rail.interval - phase }
end function

' ------------------------------------------------------------ the saucer and its cow (city-life herd)

' the herd event's age at journey time t, for the valley at world x xw
function cyHerdAge(t as float, xw as float, plan as object, w as float) as float
    x = xw - t * plan.speed
    return (cyMin(960, w * 0.5) - x) / plan.speed - 70
end function

' the visit at age a (and the clock t, for the hover): the cow's lift and
' tilt, the saucer's height above the cow, its drift, the beam's strength
function cyHerdPose(a as float, t as float, size as float, aspect as float) as object
    lift = cyEase((a + 6) / 5) * cyEase((6 - a) / 4)
    beam = cyEase((a + 9) / 2) * cyEase((9 - a) / 2)
    absA = a
    if absA < 0 then absA = -a
    pivot = lift * size * aspect * 0.52
    return {
        lift: lift,
        cowDy: -lift * 184,
        cowRot: lift * 0.14 * Sin(t * 2),
        pivot: pivot,
        ufoDy: -315 - 695 * cyEase((absA - 8) / 6) + 7 * Sin(t * 2),
        ufoDx: 10 * Sin(t * 0.7),
        beam: beam,
        shown: absA < 14
    }
end function

' ------------------------------------------------------------ the street find (streetFind)

function cyFind(t as float, seed as integer, plan as object, w as float, second = false as boolean) as object
    turn = Int(t / plan.findPeriod)
    count = plan.find.Count()
    if count = 0 then return invalid
    if second and count < 2 then return invalid
    middle = Int(count / 2)
    if middle < 1 then middle = 1
    slot = cyMod(turn, middle)
    if second then slot = middle + cyMod(turn + Int(turn / middle), middle)
    id = Int(cyMod(slot + seed, count))
    travel = cyMin(plan.findDuration * plan.speed, (w - 120) * 0.68)
    if travel < 0 then travel = 0
    room = w - 120 - travel
    if room < 0 then room = 0
    fraction = 0.36 * cyHash(turn + seed)
    if second then fraction = 0.64 + 0.36 * cyHash(turn + seed + 71)
    start = 60 + travel + fraction * room
    born = turn * plan.findPeriod + plan.findStart
    duration = travel / plan.speed
    xw = start + born * plan.speed
    location = cyMod(xw, plan.spacing)
    zone = cyDistrict(plan, Int(xw / plan.spacing))
    y = 959
    if zone = "valley" and id <> 1 and location > 200 and location < plan.block - 200 then y = 891
    if location < plan.block and (zone = "beacon" or zone = "cruise") and (id = 0 or id = 2) then y = 912
    name = ""
    if id < count then name = plan.find[id]
    return { turn: turn, id: id, xw: xw, y: y, born: born, duration: duration, name: name }
end function

' the find's fade: 2 s in, 2 s out
function cyFindAlpha(phase as float, duration as float) as float
    return cyClamp(cyMin(phase / 2, (duration - phase) / 2), 0, 1)
end function

' ------------------------------------------------------------ starting and waking (store.ts, idle.ts, android ScreensaverHost)

' the store's package comes without it (tools/store/pack.py)
function cyHere() as boolean
    return CreateObject("roAppInfo").GetValue("soul_city") = "1"
end function

function cyIdleChoices() as object
    return [0, 2, 5, 10, 15]
end function

' start after `minutes` of quiet; never 0 (off), never over a video
function cyShouldStart(idleSec as float, minutes as integer, open as boolean, blocked as boolean) as boolean
    if open or blocked or minutes <= 0 then return false
    return idleSec >= minutes * 60
end function

' android's keepScreenOn rule: hold the roku's own screensaver off while
' ours is due, let go after ours has shown 2 h (the tv still sleeps by its
' own settings) or when ours should have started 2 min ago and didn't
function cyKeepAwake(minutes as integer, open as boolean, openedSec as float, idleSec as float) as boolean
    if minutes <= 0 then return false
    if open and openedSec > 2 * 60 * 60 then return false
    if not open and idleSec > minutes * 60 + 120 then return false
    return true
end function

' the last real key press. the roku tells how long since the last key
' (TimeSinceLastKeypress), but holding its own screensaver off pokes that
' same clock (UpdateLastKeyPressTime): a press that lands on one of our
' own pokes isn't the user. st: { lastInput, lastPoke } in seconds of
' uptime; sinceKey: the roku's seconds since the last key
function cyTrackInput(st as object, now as float, sinceKey as float) as object
    pressed = now - sinceKey
    gap = pressed - st.lastPoke
    if gap < 0 then gap = -gap
    if gap > 0.75 and pressed > st.lastInput then st.lastInput = pressed
    return st
end function

' the pack's layout this channel reads (city.json format, the server's
' core/screensaver/roku_pack.PACK_FORMAT). another one isn't drawn: the
' note says which side to update. "" when it's ours
function cyPackFormat() as integer
    return 1
end function

function cyFormatNote(pack as dynamic) as string
    fmt = invalid
    if pack <> invalid then fmt = pack.format
    if fmt = invalid or not (getInterface(fmt, "ifInt") <> invalid or getInterface(fmt, "ifFloat") <> invalid or getInterface(fmt, "ifDouble") <> invalid)
        return "Update SoulSync on your server to visit Soul City."
    end if
    if Int(fmt) < cyPackFormat() then return "Update SoulSync on your server to visit Soul City."
    if Int(fmt) > cyPackFormat() then return "Update the SoulSync app on this Roku to visit Soul City."
    return ""
end function

' every pack file is asked for with ?v=<the version city.json said>. when the
' server's pack has changed it answers 409 and the Poster fails; an older
' server sends the new image, which comes in the wrong shape for its box.
' either way city.json is read again (art failing: at most every 30 s; a
' shape alone: every 5 minutes) and a pack of another version replaces the
' one drawn, so the old index never places the new art
function cyPackRecheckDue(t as float, lastAt as float, shapeOnly as boolean) as boolean
    if lastAt < 0 then return true
    gap = 30
    if shapeOnly then gap = 300
    return t - lastAt >= gap
end function

' what a city.json read while [have] is drawn means: "keep" drawing it (no
' answer, a pack this channel can't draw, the same version) or "swap" to it
function cyPackOutcome(have as dynamic, data as dynamic) as string
    if data = invalid or getInterface(data, "ifAssociativeArray") = invalid then return "keep"
    if data.layers = invalid or cyFormatNote(data) <> "" then return "keep"
    if have = invalid then return "swap"
    a = ""
    b = ""
    if have.version <> invalid then a = have.version.ToStr()
    if data.version <> invalid then b = data.version.ToStr()
    if a = b then return "keep"
    return "swap"
end function

' a [bw] x [bh] image fits its [w] x [h] box: the shapes agree within 1%, plus
' the half pixel each side rounds to in the 2/3 ("hd") cut
function cyShapeAgrees(bw as float, bh as float, w as float, h as float) as boolean
    if bw <= 0 or bh <= 0 or w <= 0 or h <= 0 then return true
    want = w / h
    d = bw / bh - want
    if d < 0 then d = -d
    return d <= want * (0.01 + 0.6 / bw + 0.6 / bh)
end function

' a pack file's url, with the pack's version along
function cyPackUrl(base as string, file as string, version as dynamic) as string
    url = base + file
    if version <> invalid
        v = version.ToStr()
        if v <> "" then url = url + "?v=" + v
    end if
    return url
end function

' while the saver is up every key wakes it and does nothing else (the
' shield's consumeKey); the release of the waking press is swallowed too
function cyWakes(open as boolean, press as boolean) as boolean
    return open and press
end function

' a playing video, or a player up full screen on a video, keeps the saver off
function cyBlocked(info as dynamic, videoUp as boolean) as boolean
    if videoUp then return true
    if info = invalid then return false
    if info.active <> true then return false
    return info.isVideo = true
end function

' the marquee: what's playing on this roku, else nothing
function cyMarquee(info as dynamic) as string
    if info = invalid or info.active <> true then return ""
    if info.isVideo = true then return ""
    if info.title = invalid then return ""
    return info.title
end function

' the saver's own sound plays only when asked for and nothing else is
' playing (android: no saver sound over a song)
function cyAmbient(audioPref as boolean, info as dynamic) as boolean
    if not audioPref then return false
    if info <> invalid and info.active = true and info.playing = true then return false
    return true
end function

' ------------------------------------------------------------ which art

' the pack's scale for this roku: 1:1 on a 1080p ui, 2/3 on 720p (the
' scene is laid out at 1080p either way; a 720p roku shrinks it, so 2/3
' art is still drawn 1:1 there, with less than half the texture memory)
function cyArtScale(uiName as string) as string
    if UCase(uiName) = "FHD" then return "fhd"
    return "hd"
end function

function cyArtFor(devinfo as dynamic) as string
    if devinfo = invalid then return "fhd"
    res = devinfo.GetUIResolution()
    if res = invalid or res.name = invalid then return "fhd"
    return cyArtScale(res.name)
end function

' the web's holiday windows (holidays.ts): about two weeks with the day in
' the middle. christmas dec 18-28, halloween oct 24-nov 7, fireworks for
' the fourth jun 27-jul 11 (not for new year), thanksgiving a week either side of
' the fourth thursday of november. weekday: sunday = 0
function cySeason(month as integer, day as integer, weekday as integer) as string
    if month = 11 or month = 12
        ofNov = day
        if month = 12 then ofNov = 30 + day
        nov1 = cyMod(weekday - (ofNov - 1), 7)
        thursday = 1 + cyMod(4 - nov1, 7) + 21
        if Abs(ofNov - thursday) <= 7 then return "thanksgiving"
    end if
    md = month * 100 + day
    if md >= 1218 and md <= 1228 then return "christmas"
    if md >= 1024 and md <= 1107 then return "halloween"
    if md >= 627 and md <= 711 then return "fireworks"
    return "normal"
end function

function cyWaterTile(i as integer, tiles as integer) as integer
    if tiles = 42 and i >= 24
        if i < 30 then return -1
        return i - 6
    end if
    return i
end function

function cyDrift(v as float) as float
    e = Exp(2 * cyClamp(v, -10, 10))
    return (e - 1) / (e + 1)
end function

function cyLocalCar(plan as object, slot as integer, seed as integer, li as integer, season as string) as string
    lane = plan.lanes[li]
    dir = 1
    if lane.speed < 0 then dir = -1
    batch = Int(slot / 3)
    if cyMod(slot, 3) <> 1 + Int(cyHash(seed + dir * 103 + batch) * 2) then return ""
    crossing = 960 + (960 - (slot + 0.5) * lane.spacing) * plan.speed / lane.speed
    district = Int(crossing / plan.spacing)
    mix = cyEase((cyMod(crossing, plan.spacing) - plan.block) / plan.buffer)
    if cyHash(slot * 17 + seed + dir * 83) < mix then district = district + 1
    zone = cyDistrict(plan, district)
    rows = {downtown:0, neighborhood:1, beacon:2, valley:3, highway:4, cruise:5}
    sheet = "locals"
    if zone = "holiday"
        rows = {christmas:0, halloween:1, thanksgiving:2, fireworks:3}
        sheet = "parade"
        zone = season
    end if
    if rows[zone] = invalid then return ""
    idx = Int(2 * rows[zone] + cyMod(batch + seed + li, 2))
    return "car-" + li.ToStr() + "-" + sheet + "-" + idx.ToStr()
end function

' Polling removes ready posters from the pending list, so each decoded
' texture advances its own group exactly once.
sub cyFrameReady(gate as object)
    gate.remaining = gate.remaining - 1
    if gate.remaining = 0 then gate.node.opacity = 1
end sub

function cyWinterSnow(distance as float, width as float) as float
    return 0.43 + 0.57 * cyEase((4130 + width/2 - Abs(distance))/1950)
end function

function cyGlassPrefix(season as string, kind as string, tile as integer) as string
    prefix = kind + "-" + tile.ToStr() + "-"
    if season = "normal" then return prefix
    return season + "-" + prefix
end function

function cyVisitorX(v as object, t as float) as float
    if v.span <= 0 then return v.x + 0.0
    return v.x + v.facing * cyMod(t*v.speed+v.phase,v.span)
end function
