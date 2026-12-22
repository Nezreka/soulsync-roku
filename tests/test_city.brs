' test_city.brs: desktop-harness tests for soul city's rules
' (source/player/citylogic.brs cy*): the tile scheduler (load one tile
' ahead, drop behind, never more than the screen needs), the idle-to-wake
' path (start after the quiet while, never over a video, any key wakes,
' the roku's own screensaver held off only while ours is due), the sky,
' lamps, traffic, the beam and the saucer.
'
' Run from the harness directory:
'   ./run.sh ~/workspace/soulsync-roku/source/player/nodeutil.brs \
'            ~/workspace/soulsync-roku/source/player/citylogic.brs \
'            ~/workspace/soulsync-roku/tests/test_city.brs
' All files share one scope; this file's main() is the entry point.

function ctState() as object
    if m.ct = invalid then m.ct = { passed: 0, failed: 0 }
    return m.ct
end function

sub ctCheck(name as string, cond as boolean)
    st = ctState()
    if cond
        st.passed = st.passed + 1
        print "PASS "; name
    else
        st.failed = st.failed + 1
        print "FAIL "; name
    end if
end sub

function ctNear(a as float, b as float, eps as float) as boolean
    d = a - b
    if d < 0 then d = -d
    return d <= eps
end function

sub main()
    guest = {x:6360,span:8400,speed:46,phase:0,facing:-1}
    ctCheck("elf walks left",cyVisitorX(guest,1) = 6314)
    guest.span = 0
    ctCheck("turkeys stay on their patch",cyVisitorX(guest,721) = 6360)
    ctCheck("normal panels keep their keys",cyGlassPrefix("normal","rooms",2) = "rooms-2-")
    for each holiday in ["christmas","halloween","thanksgiving","fireworks"]
        ctCheck("glass follows " + holiday,cyGlassPrefix(holiday,"rooms",7) = holiday+"-rooms-7-")
    end for
    ctCheck("snow continues downtown",ctNear(cyWinterSnow(14000,1920),0.43,0.001))
    ctCheck("snow peaks at the mill",ctNear(cyWinterSnow(0,1920),1,0.001))
    ctCheck("both approaches match",cyWinterSnow(-4100,1920)=cyWinterSnow(4100,1920))
    walker = {node:{opacity:0}, remaining:8}
    rooms = {node:{opacity:0}, remaining:2}
    for i = 1 to 7
        cyFrameReady(walker)
        ctCheck("no incomplete walk cycle", walker.node.opacity = 0)
    end for
    cyFrameReady(rooms)
    cyFrameReady(walker)
    ctCheck("walker ready independently", walker.node.opacity = 1 and rooms.node.opacity = 0)
    cyFrameReady(rooms)
    ctCheck("all glass frames loaded", rooms.node.opacity = 1)
    plan = cyPlan(invalid)
    for each extent in [112,210,415]
        for each pace in [44,54]
            for each phase in [extent*0.5,extent*1.5]
                a = cyTravel(phase,extent)
                b = cyTravel(phase+pace*0.1,extent)
                ctCheck("walk follows screen travel", (b.offset-a.offset-plan.speed*0.1)*a.facing > 0)
            end for
        end for
    end for
    for i = 0 to 63
        angle = i*3.14159265/32
        dx = 490*(Sin(angle+0.0014)-Sin(angle-0.0014))-plan.speed*0.02
        ctCheck("gull faces travel", dx*cyGullFacing(plan,angle) > 0)
    end for
    ctCheck("holiday walkers face both ways", cyParade(plan,0).facing = -1 and cyParade(plan,1).facing = 1)
    ctCheck("guest waits for light",cyGuestProgress(0.4)=0)
    ctCheck("guest passes center",Abs(cyGuestProgress(1.95)-0.5)<0.001)
    ctCheck("guest clears before shortest hold",cyGuestProgress(3.9)=1)
    samples = []
    for n = 0 to 24
        samples.Push([n,n*2,n/24])
    end for
    framePath = cyAccentPath({frames:samples,period:12,phase:0.25},0.25,0)
    ctCheck("accent seek interpolates the first sample",Abs(framePath.points[0][0] - 6.5) < .0001)
    ctCheck("accent loop returns to the seek pose",Abs(framePath.points[25][0] - 6.5) < .0001 and framePath.times[25] = 1)
    room = cyRoomClock(plan.motion,0)
    ctCheck("hotel loop wraps", room.duration = 46 and cyRoomClock(plan.motion,46).frame = 0)
    for each hold in room.holds
        ctCheck("hotel switch intervals",hold >= 4 and hold <= 10)
    end for
    ctTiles(plan)
    ctScheduler(plan)
    ctIdle()
    ctSky()
    ctLamps(plan)
    ctTraffic(plan)
    ctLandmarks(plan)
    ctHerdAndFind(plan)
    ctFormat()
    st = ctState()
    print ""
    print "city: "; st.passed; " passed, "; st.failed; " failed"
    if st.failed > 0 then print "CITY TESTS FAILED" else print "CITY TESTS: ALL PASSED"
end sub

sub ctFormat()
    ctCheck("the pack's own format is drawn", cyFormatNote({ format: cyPackFormat() }) = "")
    ctCheck("a pack read from json (a float) is drawn", cyFormatNote({ format: 1.0 }) = "")
    ctCheck("a pack without a format asks for a server update", Instr(1, cyFormatNote({ version: "x" }), "your server") > 0)
    ctCheck("an older format asks for a server update", Instr(1, cyFormatNote({ format: cyPackFormat() - 1 }), "your server") > 0)
    ctCheck("a newer format asks for an app update", Instr(1, cyFormatNote({ format: cyPackFormat() + 1 }), "app on this Roku") > 0)
    ctCheck("a format that isn't a number asks for a server update", Instr(1, cyFormatNote({ format: "1" }), "your server") > 0)
    ctCheck("no pack asks for a server update", cyFormatNote(invalid) <> "")
    ctPackFreshness()
end sub

sub ctTiles(plan as object)
    ctCheck("plan lap is six districts", plan.lap = 38880)
    ctCheck("plan block is spacing minus buffer", plan.block = 4320)
    w = cyTileWindow(0, 1920, 1080, 1080)
    ctCheck("window at the start: tiles 0..2", w.first = 0 and w.last = 2)
    w = cyTileWindow(1100, 1920, 1080, 1080)
    ctCheck("window moves on: tiles 1..3", w.first = 1 and w.last = 3)
    ctCheck("tile asset wraps a lap", cyTileAsset(36, 36) = 0 and cyTileAsset(37, 36) = 1)
    ctCheck("tile asset of the far past", cyTileAsset(-1, 36) = 35)
    have = { "0": true, "1": true, "2": true }
    d = cyWindowDiff(have, 1, 3)
    ctCheck("diff adds the tile ahead", d.add.Count() = 1 and d.add[0] = 3)
    ctCheck("diff drops the tile behind", d.drop.Count() = 1 and d.drop[0] = 0)
    d = cyWindowDiff(have, 0, 2)
    ctCheck("diff of a settled window is empty", d.add.Count() = 0 and d.drop.Count() = 0)
end sub

' drive the scheduler along two laps the way SoulCity's tick does (every
' half second) and hold it to its promises
sub ctScheduler(plan as object)
    tile = 1080
    width = 1920
    ahead = 1080
    have = {}
    addedAt = {}
    maxHeld = 0
    missing = 0
    early = true
    lateDrop = false
    loads = 0
    t = 0.0
    while t * plan.speed < plan.lap * 2
        scroll = t * plan.speed
        win = cyTileWindow(scroll, width, tile, ahead)
        d = cyWindowDiff(have, win.first, win.last)
        for each k in d.drop
            ' a dropped tile must be wholly behind the screen
            if (k + 1) * tile > scroll then lateDrop = true
            have.Delete(k.ToStr())
        end for
        for each k in d.add
            have[k.ToStr()] = true
            addedAt[k.ToStr()] = t
            loads = loads + 1
        end for
        if have.Count() > maxHeld then maxHeld = have.Count()
        ' every tile with a pixel on screen is held
        firstVis = Int(scroll / tile)
        lastVis = Int((scroll + width - 0.001) / tile)
        for k = firstVis to lastVis
            if not have.DoesExist(k.ToStr()) then missing = missing + 1
        end for
        t = t + 0.5
    end while
    ctCheck("scheduler never misses a tile on screen", missing = 0)
    ctCheck("scheduler holds at most 4 tiles", maxHeld <= 4)
    ctCheck("scheduler drops only tiles fully behind", not lateDrop)
    ' each tile is asked for well before it shows: (tile k shows at
    ' k * tile - width of scroll); 25 s is plenty for a lan fetch. the
    ' first screen's tiles load at the start (the saver fades in on them)
    for each key in addedAt
        k = Val(key)
        showsAt = (k * tile - width) / plan.speed
        if addedAt[key] > 0 and addedAt[key] > showsAt - 25 then early = false
    end for
    ctCheck("scheduler loads each tile 25 s ahead", early)
    ctCheck("scheduler loads each tile once per pass", loads = Int(plan.lap * 2 / tile) + 3)
end sub

sub ctIdle()
    ctCheck("idle choices match the web", cyIdleChoices().Count() = 5 and cyIdleChoices()[2] = 5)
    ctCheck("never starts when off", not cyShouldStart(99999, 0, false, false))
    ctCheck("not before the quiet while", not cyShouldStart(299, 5, false, false))
    ctCheck("starts at the quiet while", cyShouldStart(300, 5, false, false))
    ctCheck("never over a video", not cyShouldStart(9999, 5, false, true))
    ctCheck("not twice", not cyShouldStart(9999, 5, true, false))
    ctCheck("keep-awake off when the saver is off", not cyKeepAwake(0, false, 0, 10))
    ctCheck("keep-awake while ours is due", cyKeepAwake(5, false, 0, 200))
    ctCheck("keep-awake lets go 2 min past due", not cyKeepAwake(5, false, 0, 421))
    ctCheck("keep-awake holds while ours shows", cyKeepAwake(5, true, 3600, 4000))
    ctCheck("keep-awake lets go after 2 h shown", not cyKeepAwake(5, true, 7201, 8000))
    ' our own poke at 100 is not a key press
    st = { lastInput: 50.0, lastPoke: 100.0 }
    st = cyTrackInput(st, 110, 10)
    ctCheck("a poke is not the user", st.lastInput = 50)
    st = cyTrackInput(st, 110, 5)
    ctCheck("a real press is the user", ctNear(st.lastInput, 105, 0.01))
    st = cyTrackInput({ lastInput: 50.0, lastPoke: 0.0 }, 300, 240)
    ctCheck("a press seen late still counts", ctNear(st.lastInput, 60, 0.01))
    ctCheck("any key wakes the saver", cyWakes(true, true))
    ctCheck("a key with the saver down is the page's", not cyWakes(false, true))
    ctCheck("a release doesn't wake", not cyWakes(true, false))
    video = { active: true, isVideo: true, playing: true, title: "Film" }
    song = { active: true, isVideo: false, playing: true, title: "Song" }
    ctCheck("a video session blocks", cyBlocked(video, false))
    ctCheck("a song doesn't block", not cyBlocked(song, false))
    ctCheck("a video up full screen blocks", cyBlocked(invalid, true))
    ctCheck("nothing playing doesn't block", not cyBlocked({ active: false }, false))
    ctCheck("the marquee shows the song", cyMarquee(song) = "Song")
    ctCheck("the marquee never shows a video", cyMarquee(video) = "")
    ctCheck("no session, no marquee", cyMarquee(invalid) = "")
    ctCheck("sound off unless asked", not cyAmbient(false, invalid))
    ctCheck("no saver sound over a song", not cyAmbient(true, song))
    ctCheck("saver sound when quiet", cyAmbient(true, { active: true, isVideo: false, playing: false }))
end sub

sub ctSky()
    noon = cySky(12, 1920)
    ctCheck("noon is day", noon.day)
    ctCheck("noon washes in the day sky", noon.dayWash > 0.99)
    ctCheck("noon daylight is the clear-day value", ctNear(noon.daylight, 1 - 0.28 * 0.55, 0.01))
    ctCheck("noon sun is high and centred", ctNear(noon.sunX, 960, 1) and ctNear(noon.sunY, 145, 1))
    night = cySky(21, 1920)
    ctCheck("nine at night is night", not night.day and night.daylight = 0)
    ctCheck("dawn sky at 06:15", cySkyAt(6.25).to = "#6d5ba6")
    ctCheck("base sky at midnight", cySkyAt(0).from = "#0d0621")
    ctCheck("mixHex halfway", cyMixHex("#000000", "#ffffff", 0.5) = "#808080")
    ctCheck("colour with alpha", cyColor("#ff8000", 0.5) = "0xFF800080")
    ctCheck("a bitmap's colour is solid", cyColorInt("#0d0621") = &h0D0621FF)
    bright = cyColorInt("#8a4470")
    ctCheck("a bright one too", ((bright >> 24) and 255) = 138 and (bright and &hFFFFFF) = &h4470FF)
    ' the sky's one picture
    ctCheck("the same sky is drawn once", cySkyKey(cySky(1.0, 1920)) = cySkyKey(cySky(1.2, 1920)))
    ctCheck("dawn is another sky", cySkyKey(cySky(6.25, 1920)) <> cySkyKey(cySky(5.5, 1920)))
    ctCheck("clouds are another sky", cySkyKey(cySky(1.0, 1920, 0.9)) <> cySkyKey(cySky(1.0, 1920, 0.1)))
    ' the light masks' lit parts
    whole = cyLitPart({ file: "sprites/emit-a-0.png", w: 360, h: 360 }, 2160, 0, 1080, 1080)
    ctCheck("an older pack's mask is drawn whole", whole.file = "sprites/emit-a-0.png" and whole.x = 2160 and whole.y = 0 and whole.w = 1080 and whole.h = 1080)
    part = cyLitPart({ file: "a.png", w: 360, h: 360, lit: { file: "lit.png", x: 0.25, y: 0.5, w: 0.5, h: 0.1 } }, 2160, 0, 1080, 1080)
    ctCheck("the lit part sits where it was in the mask", part.file = "lit.png" and part.x = 2430 and part.y = 540 and part.w = 540 and ctNear(part.h, 108, 0.01))
    ctCheck("a mask with no light draws nothing", cyLitPart({ file: "a.png", lit: { w: 0, h: 0 } }, 0, 0, 10, 10) = invalid)
    ctCheck("no mask draws nothing", cyLitPart(invalid, 0, 0, 10, 10) = invalid)
end sub

sub ctLamps(plan as object)
    l = cyStreetLamp(plan, 0)
    ctCheck("lamp 0 is a city lamp", l <> invalid and l.kind = 0)
    ctCheck("lamp bulb sits right of the pole", l <> invalid and ctNear(l.bulb, 22, 0.01))
    ' the transition stretch keeps only every other pole
    ctCheck("no lamp mid-transition", cyStreetLamp(plan, 13) = invalid)
    hw = cyStreetLamp(plan, Int(4 * 6480 / 360))
    ctCheck("highway lamps are tall", hw <> invalid and hw.kind = 2)
    ctCheck("one pole in five flickers", cyLampFlickers(3, 7) and not cyLampFlickers(4, 7))
    loop = cyLampLoop(123.4, 3, 7)
    ok = loop.key[0] = 0 and loop.key[loop.key.Count() - 1] = 1
    for i = 1 to loop.key.Count() - 1
        if loop.key[i] <= loop.key[i - 1] then ok = false
    end for
    ctCheck("lamp loop keys rise from 0 to 1", ok)
    ctCheck("lamp loop closes on itself", loop.keyValue[0] = loop.keyValue[loop.keyValue.Count() - 1])
    dips = false
    for each v in loop.keyValue
        if v < 0.5 then dips = true
    end for
    ctCheck("lamp loop dips", dips)
end sub

sub ctTraffic(plan as object)
    lane = plan.lanes[0]
    xs = cyTrafficGroup(5, lane, 7)
    ok = xs.Count() = 4
    for i = 1 to 3
        if xs[i] - xs[i - 1] < lane.width * 1.9 - 0.01 then ok = false
    end for
    ctCheck("a group keeps truck clearance between cars", ok)
    ctCheck("a group sits in its own span", xs[0] >= 5 * 4 * lane.spacing and xs[3] < 6 * 4 * lane.spacing + lane.width * 1.9 * 3)
    visitors = false
    for s = 0 to 400
        if Instr(1, cyVehicle(s, -1, 7, 0), "visitors") > 0 then visitors = true
    end for
    ctCheck("visitors never drive the left lane", not visitors)
    ctCheck("a vehicle names its lane's sprite", Left(cyVehicle(3, 1, 7, 1), 6) = "car-1-")
    g = cyTrafficGroups(lane, 100, 1920)
    ctCheck("the lane's groups cover the screen", g.first <= g.last)
end sub

sub ctLandmarks(plan as object)
    ' the lighthouse holds still against the street while the bay's start
    ' is far right of the middle (clamped), then drifts
    ctCheck("holiday dates", cySeason(12, 24, 4) = "christmas" and cySeason(11, 26, 4) = "thanksgiving" and cySeason(11, 18, 3) = "normal")
    ctCheck("thanksgiving runs a week either side", cySeason(11, 19, 4) = "thanksgiving" and cySeason(12, 3, 4) = "thanksgiving" and cySeason(12, 4, 5) = "normal")
    ctCheck("two week windows", cySeason(11, 7, 6) = "halloween" and cySeason(12, 28, 1) = "christmas" and cySeason(12, 29, 2) = "fireworks" and cySeason(1, 4, 1) = "fireworks" and cySeason(1, 5, 2) = "normal" and cySeason(6, 27, 6) = "fireworks" and cySeason(7, 12, 0) = "normal")
    ctCheck("seasonal water", cyWaterTile(36, 42) = 30 and cyWaterTile(24, 42) = -1 and cyWaterTile(30, 36) = 30)
    clearSky = cySky(12,1920,0)
    wetSky = cySky(12,1920,1)
    ctCheck("live weather dims daylight", wetSky.sunAlpha < clearSky.sunAlpha)
    ctCheck("ambient yields to playback", not cyAmbient(true,{active:true,playing:true}))
    ctCheck("ambient can start idle", cyAmbient(true,invalid))
    carPlan = cyPlan(invalid)
    locals = 0
    for v = -90 to 89
        model = cyLocalCar(carPlan, v, 7, 0, "normal")
        if model <> "" then locals = locals + 1
    end for
    ctCheck("one local per three slots including past zero", locals = 60)
    a1 = cyBayAnchor(3000, 1920) + 0
    a2 = cyBayAnchor(2900, 1920)
    ctCheck("bay anchor moves with the street far offshore", a1 - a2 > 90 and a1 - a2 < 100)
    m1 = cyBayAnchor(-1000, 1920)
    m2 = cyBayAnchor(-1100, 1920)
    ctCheck("bay anchor drifts at 0.42 mid-bay", ctNear(m1 - m2, 42, 1))
    fr = cyAnchorFrames("bay", 2 * 6480, 300, 520, plan, 1920, 2)
    ctCheck("anchor frames start at 0 and end at 1", fr.key[0] = 0 and fr.key[fr.key.Count() - 1] = 1)
    beam = cyBeamLoop(plan, 48)
    smooth = true
    for i = 1 to beam.rotation.Count() - 1
        d = beam.rotation[i] - beam.rotation[i - 1]
        if d < 0 then d = -d
        if d > 1.0 then smooth = false
    end for
    ctCheck("the beam turns without jumps", smooth)
    ctCheck("the beam makes one full turn", ctNear(beam.rotation[beam.rotation.Count() - 1] - beam.rotation[0], -6.2831853, 0.05) or ctNear(beam.rotation[beam.rotation.Count() - 1] - beam.rotation[0], 6.2831853, 0.05))
    ex = cyExpress(0, 4 * 6480, plan)
    ctCheck("the express runs inside its district", ex.head <= 4 * 6480 + plan.block)
    ctCheck("the express has 3 or 5 coaches", ex.coaches = 3 or ex.coaches = 5)
end sub

sub ctHerdAndFind(plan as object)
    xw = 3 * 6480 + 2470
    age = cyHerdAge((xw - 960) / plan.speed + 70, xw, plan, 1920)
    ctCheck("herd age is 0 at the visit's middle", ctNear(age, 0, 0.01))
    p = cyHerdPose(0, 0, 87, 0.78)
    ctCheck("the cow is up at the middle", ctNear(p.lift, 1, 0.001) and ctNear(p.cowDy, -184, 0.01))
    ctCheck("the beam is on at the middle", ctNear(p.beam, 1, 0.001) and p.shown)
    q = cyHerdPose(-14.5, 0, 87, 0.78)
    ctCheck("before the visit nothing shows", not q.shown and q.lift = 0)
    r = cyHerdPose(10, 0, 87, 0.78)
    ctCheck("the cow is down again at +10", r.lift = 0)
    fplan = cyPlan({ find: ["the ginger cat", "the fox"], curioSizes: [24, 58] })
    f = cyFind(13 + 53 * 4, 7, fplan, 1920)
    ctCheck("a find names its curio", f <> invalid and (f.name = "the ginger cat" or f.name = "the fox"))
    ctCheck("a find holds still on the street", f <> invalid and f.xw > 13 * 36)
    other = cyFind(13 + 53 * 4, 7, fplan, 1920, true)
    ctCheck("separate clues", other.id <> f.id and other.xw - f.xw > 100)
    ctCheck("a find fades in", cyFindAlpha(1, 25) = 0.5 and cyFindAlpha(12, 25) = 1)
    ctCheck("no finds without a list", cyFind(100, 7, plan, 1920) = invalid)
    ctCheck("1080p rokus get 1:1 art", cyArtScale("FHD") = "fhd")
    ctCheck("720p rokus get 2/3 art", cyArtScale("HD") = "hd" and cyArtScale("SD") = "hd")
end sub

' dec 16: the shield kept an old city.json while the server's pack changed
' and drew the new world-night-29 (h 552) into the old box (h 630). the roku
' asks for every file with ?v= and starts over on the new pack instead
sub ctPackFreshness()
    v1 = { format: cyPackFormat(), version: "df62f4a8160c8db7", layers: [] }
    v2 = { format: cyPackFormat(), version: "2db8feed8519fb4f", layers: [] }
    ctCheck("another version replaces the pack drawn", cyPackOutcome(v1, v2) = "swap")
    ctCheck("the same version keeps drawing", cyPackOutcome(v1, { format: cyPackFormat(), version: "df62f4a8160c8db7", layers: [] }) = "keep")
    ctCheck("no answer keeps the pack drawn", cyPackOutcome(v1, invalid) = "keep")
    ctCheck("an error body keeps the pack drawn", cyPackOutcome(v1, { status: "stale", version: "2db8feed8519fb4f" }) = "keep")
    ctCheck("a format this channel can't draw keeps the pack drawn", cyPackOutcome(v1, { format: cyPackFormat() + 1, version: "x", layers: [] }) = "keep")
    ctCheck("the first pack is taken", cyPackOutcome(invalid, v2) = "swap")
    ctCheck("a pack without a version still swaps for one with", cyPackOutcome({ format: 1, layers: [] }, v2) = "swap")
    ctCheck("a failing file reads city.json again at once", cyPackRecheckDue(5, -1, false))
    ctCheck("never more than every 30 s", not cyPackRecheckDue(29, 0, false) and cyPackRecheckDue(30, 0, false))
    ctCheck("a shape alone every 5 minutes", not cyPackRecheckDue(299, 0, true) and cyPackRecheckDue(300, 0, true))
    ctCheck("the old box refuses the new tile", not cyShapeAgrees(1080, 552, 1080, 630) and not cyShapeAgrees(720, 368, 1080, 630))
    ctCheck("the new box takes it", cyShapeAgrees(1080, 552, 1080, 552) and cyShapeAgrees(720, 368, 1080, 552))
    ctCheck("the 2/3 cut's rounding is never an alarm", cyShapeAgrees(23, 21, 34, 32) and cyShapeAgrees(31, 17, 46, 26) and cyShapeAgrees(19, 37, 28, 56))
    ctCheck("a 2% shape change is another image", not cyShapeAgrees(1080, 541, 1080, 552))
    ctCheck("pack urls carry the version", cyPackUrl("http://s/static/screensaver/roku/", "audio/city-pad.wav", "abc") = "http://s/static/screensaver/roku/audio/city-pad.wav?v=abc")
    ctCheck("no version, no query", cyPackUrl("http://s/p/", "fhd/a.png", invalid) = "http://s/p/fhd/a.png")
end sub
