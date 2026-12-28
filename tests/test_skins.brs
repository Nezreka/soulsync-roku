' test_skins.brs: desktop-harness tests for source/player/skinlogic.brs, what
' now playing looks like: colours, the skin files, the decks' sums, and that
' every one of our skins comes out as things that exist.
'
' Run from the harness directory, with a root that has a manifest and the two
' lists of images/skins (the harness can't scan the whole channel):
'   BRS_ROOT=/tmp/skinroot ./run.sh ~/workspace/soulsync-roku/source/player/nodeutil.brs \
'            ~/workspace/soulsync-roku/source/player/skinlogic.brs \
'            ~/workspace/soulsync-roku/tests/test_skins.brs
' All files share one scope; this file's main() is the entry point.

function tsState() as object
    if m.ts = invalid then m.ts = { passed: 0, failed: 0 }
    return m.ts
end function

sub tsCheck(name as string, cond as boolean)
    st = tsState()
    if cond
        st.passed = st.passed + 1
        print "PASS "; name
    else
        st.failed = st.failed + 1
        print "FAIL "; name
    end if
end sub

sub tsEq(name as string, got as dynamic, want as dynamic)
    ok = false
    if got <> invalid and want <> invalid then ok = (got = want)
    if got = invalid and want = invalid then ok = true
    tsCheck(name, ok)
    if not ok
        print "   got:  "; got
        print "   want: "; want
    end if
end sub

sub tsNear(name as string, got as float, want as float, far as float)
    tsCheck(name, abs(got - want) <= far)
    if abs(got - want) > far then print "   got:  "; got; "  want: "; want
end sub

function tsRed() as object
    return { main: [190, 70, 60, 1.0], accent: [70, 140, 200, 1.0] }
end function

sub main()
    colors()
    contrast()
    coverColors()
    files()
    inks()
    decks()
    bigTitle()
    seekBars()
    everySkin()
    st = tsState()
    print "skins: "; st.passed; " passed,"; st.failed; " failed"
end sub

sub colors()
    c = tsRed()
    tsEq("a plain colour", skHex(skRead("#1B1B1F", c)), "0x1B1B1FFF")
    tsEq("the cover's own", skHex(skRead("$main", c)), "0xBE463CFF")
    tsEq("the second one, small letters too", skHex(skRead("$accent", c)), "0x468CC8FF")
    ' the same numbers the web player and the app get
    tsEq("towards black", skHex(skRead("$main*0.4", c)), "0x4C1C18FF")
    tsEq("towards white", skHex(skRead("$main+0.25", c)), "0xCE746DFF")
    tsEq("see-through", skHex(skRead("#FFFFFF@0.5", c)), "0xFFFFFF80")
    tsEq("one after the other", skHex(skRead("$main*0.5+0.5@0.25", c)), "0xAF918F40")
    for each bad in ["", "red", "#12345", "$main*2", "$main*", "#1234567", "$other", "#12345G", "$main*0.4x"]
        tsEq("not a colour: '" + bad + "'", skColorBits(bad), invalid)
    end for
    tsEq("something unreadable is white", skHex(skRead("nonsense", c)), "0xFFFFFFFF")
    tsEq("for a bitmap", skInt([1, 2, 3, 1.0]), &h010203FF)
    tsEq("for a bitmap, a high one", skInt([255, 255, 255, 1.0]), -1)
    tsEq("over something: nothing shines through", skHex(skOver([255, 255, 255, 0.5], [0, 0, 0, 1.0])), "0x808080FF")
    tsEq("a solid one stays", skHex(skOver([9, 9, 9, 1.0], [0, 0, 0, 1.0])), "0x090909FF")
end sub

sub contrast()
    tsNear("black on white", skContrast(skBlack(), skWhite()), 21.0, 0.01)
    tsNear("either way round", skContrast(skWhite(), skBlack()), 21.0, 0.01)
    ink = [120, 120, 120, 1.0]
    tsCheck("made readable on dark", skContrast(skReadable(ink, [20, 20, 20, 1.0], 7.0), [20, 20, 20, 1.0]) >= 7.0)
    tsCheck("made readable on light", skContrast(skReadable(ink, [240, 240, 235, 1.0], 7.0), [240, 240, 235, 1.0]) >= 7.0)
    tsEq("left alone when it is", skHex(skReadable(skWhite(), skBlack(), 7.0)), "0xFFFFFFFF")
end sub

function tsPixels(list as object) as object
    b = []
    for each one in list
        for i = 1 to one[0]
            ' every fourth pixel is looked at
            for j = 1 to 4
                b.Push(one[1])
                b.Push(one[2])
                b.Push(one[3])
                b.Push(255)
            end for
        end for
    end for
    return b
end function

sub coverColors()
    tsEq("a black cover says nothing", skCoverColors(tsPixels([[50, 3, 3, 3]])), invalid)
    tsEq("a white one neither", skCoverColors(tsPixels([[50, 250, 250, 250]])), invalid)
    tsEq("an empty one neither", skCoverColors([]), invalid)
    ' the lively one wins over the big dull one, the blue is far enough from it
    got = skCoverColors(tsPixels([[60, 120, 115, 110], [40, 200, 60, 40], [20, 40, 90, 190]]))
    tsEq("the main colour is the lively one", skHex(got.main), skHex(skPunch([200, 60, 40])))
    tsEq("the second is another", skHex(got.accent), skHex(skPunch([40, 90, 190])))
    got = skCoverColors(tsPixels([[60, 200, 60, 40]]))
    tsCheck("one colour gives a neighbour", skHue(got.accent[0], got.accent[1], got.accent[2]) - skHue(got.main[0], got.main[1], got.main[2]) > 20)
    dark = skPunch([30, 10, 10])
    tsCheck("a dark cover still glows", (dark[0] + dark[1] + dark[2]) / 3 >= 60)
end sub

sub files()
    s = skTake({ id: "mine", name: "Mine" })
    tsEq("what's left out is the app's own", s.stage + " " + s.seek + " " + s.back.kind + " " + s.corner.toStr(), "cover wave blur 22")
    tsEq("no name, no skin", skTake({ id: "mine" }), invalid)
    tsEq("not a skin at all", skTake("mine"), invalid)
    tsEq("nothing", skTake(invalid), invalid)
    tsEq("made for a newer one", skTake({ id: "a", name: "A", v: 2 }), invalid)
    tsEq("a stage nobody knows", skTake({ id: "a", name: "A", stage: "hologram" }), invalid)
    tsEq("a whole player isn't one of these", skTake({ id: "a", name: "A", stage: "rack" }), invalid)
    tsEq("a colour that isn't one", skTake({ id: "a", name: "A", ink: "blue" }), invalid)
    tsEq("a part that isn't one", skTake({ id: "a", name: "A", parts: { shell: "blue" } }), invalid)
    tsEq("a background that isn't one", skTake({ id: "a", name: "A", back: { colors: ["blue"] } }), invalid)
    tsEq("a kind that isn't one", skTake({ id: "a", name: "A", back: { kind: "fire" } }), invalid)
    tsEq("a number where a word goes", skTake({ id: "a", name: "A", stage: 4 }), invalid)
    s = skTake({ id: "a", name: "A", corner: 900, back: { kind: "glow", colors: ["#101010", "$main"], dim: 4, grain: true } })
    tsEq("too much of anything is cut", s.corner.toStr() + " " + s.back.dim.toStr(), "200 1")
    tsEq("grain", s.back.grain, true)
    tsEq("a list keeps the good ones", skShelf([{ id: "a", name: "A" }, { id: "b" }, 4]).Count(), 1)
    tsEq("no list", skShelf(invalid).Count(), 0)
    tsEq("found by its id", skFind(skShelf([{ id: "a", name: "A" }]), "a").name, "A")
    tsEq("or not", skFind([], "a"), invalid)
end sub

sub inks()
    paper = skLook(skTake({ id: "p", name: "P", ink: "#1C1A17", back: { kind: "flat", colors: ["#F3EFE6"] } }), tsRed())
    night = skLook(skTake({ id: "n", name: "N", back: { kind: "flat", colors: ["#000000"] } }), tsRed())
    tsEq("paper is light", paper.light, true)
    tsEq("night isn't", night.light, false)
    tsEq("white words are ink on paper", skInk(paper, "0xFFFFFFDB"), "0x1C1A17DB")
    tsEq("and stay on black", skInk(night, "0xFFFFFFDB"), "0xFFFFFFDB")
    tsEq("the dark words on a white button turn too", skInk(paper, "0x14141CFF"), "0xF3EFE6FF")
    tsEq("the shade behind a button is light", skInk(paper, "0x0000008C"), "0x1C1A1714")
    tsEq("and dark on black", skInk(night, "0x0000008C"), "0x0000008C")
    tsEq("a red heart stays red", skInk(paper, "0xF43F5EFF"), "0xF43F5EFF")
    tsEq("no skin, no change", skInk(invalid, "0xFFFFFFDB"), "0xFFFFFFDB")
    tsEq("latin in the hand's letters", skFontFile("hand", "Für Elise – it’s"), "pkg:/fonts/Skin-hand.ttf")
    tsEq("others in the app's", skFontFile("hand", "Кино"), "")
    tsEq("the narrow one has them", skFontFile("condensed", "Кино"), "pkg:/fonts/Skin-condensed.ttf")
    tsEq("the app's own font", skFontFile("sans", "abc"), "")
end sub

sub decks()
    ' the needle is over its groove, from the first to the last
    for each at in [0.0, 0.25, 0.5, 1.0]
        a = skArm(at)
        x = 1.12 + 1.52 * cos(a)
        y = 1.52 * sin(a) - 0.92
        tsNear("the needle at " + at.toStr(), sqr(x * x + y * y), skGroove(at), 0.001)
    end for
    a = skArmRest()
    x = 1.12 + 1.52 * cos(a)
    y = 1.52 * sin(a) - 0.92
    tsCheck("at rest it's beside the record", sqr(x * x + y * y) > 1.05)
    tsNear("a full reel", skWound(1.0, 10, 40), 40, 0.001)
    tsNear("an empty one", skWound(0.0, 10, 40), 10, 0.001)
    ' what leaves one lands on the other
    a = skWound(0.3, 10, 40)
    b = skWound(0.7, 10, 40)
    tsNear("no tape gets lost", a * a + b * b, 1700, 0.5)
    n = { at: 0.0, speed: 0.0 }
    top = 0.0
    for i = 1 to 40
        skNeedle(n, 0.7, 0.05)
        if n.at > top then top = n.at
    end for
    tsNear("a needle gets there", n.at, 0.7, 0.01)
    tsCheck("a hair too far first", top > 0.7 and top < 0.76)
    st = skMotion()
    skStep(st, "polaroid", 1.0, true, 0.0, 0.5, skGear("polaroid", tsPlaces()))
    pose = skPose("polaroid", st, { places: {} })
    tsNear("a photo comes up", pose[0][2], 0.58, 0.01)
    tsCheck("and isn't done yet", not skAtRest(st, "polaroid"))
    skStep(st, "polaroid", 4.0, false, 0.0, 0.5, skGear("polaroid", tsPlaces()))
    tsNear("then it's there, playing or not", skPose("polaroid", st, { places: {} })[0][2], 0.0, 0.0001)
    tsCheck("and nothing moves any more", skAtRest(st, "polaroid"))
    tsNear("0 db", skVuPlace(0.2238721), 0.708, 0.001)
    tsNear("nothing", skVuPlace(0.0), 0.0, 0.001)

    places = tsPlaces()
    for each stage in skStages()
        gear = skGear(stage, places)
        st = skMotion()
        if stage = "globe" then skSnow(st, 44)
        for i = 1 to 60
            skStep(st, stage, 0.05, true, 0.5, 0.8, gear)
        end for
        tsNear(stage + ": running", st.pace, 1.0, 0.001)
        for i = 1 to 200
            skStep(st, stage, 0.05, false, 0.5, 0.8, gear)
        end for
        tsCheck(stage + ": comes to rest", skAtRest(st, stage))
        out = 0
        for i = 0 to st.x.Count() - 1
            if st.x[i] * st.x[i] + st.y[i] * st.y[i] > 0.96 then out = out + 1
        end for
        if stage = "globe" then tsEq("no snow outside the glass", out, 0)
    end for
end sub

function tsPlaces() as object
    return {
        tape: { hub: 37.6, full: 118.4 }
        reel: { core: 61.3, full: 169.5 }
    }
end function

sub bigTitle()
    words = [{ text: "Midnight", wide: 400 }, { text: "City", wide: 180 }]
    got = skBiggest(words, 26, 800, 700)
    tsEq("two words, two lines", got.lines.Count(), 2)
    tsCheck("as big as fits", got.size >= 195 and got.size <= 200)
    long_ = []
    for i = 1 to 30
        long_.Push({ text: "word", wide: 220 })
    end for
    got = skBiggest(long_, 26, 800, 700)
    wide = 0
    for each l in got.lines
        if l.wide > 800 then wide = wide + 1
    end for
    tsEq("a long title stays inside", wide, 0)
    tsCheck("and on the page", got.lines.Count() * got.size * 0.98 <= 700)
    lines = [{ text: "a", wide: 300 }, { text: "b", wide: 100 }]
    f = skFilled(lines, 0.5)
    tsNear("half way through both", f[0], 200, 0.01)
    tsNear("the second not yet", f[1], 0, 0.01)
    f = skFilled(lines, 1.0)
    tsNear("all of it", f[0] + f[1], 400, 0.01)
    tsEq("a short one is one line", skTwoLines("Midnight City", 26).Count(), 1)
    two = skTwoLines("A much longer title than one line can hold", 26)
    tsEq("a long one is two", two.Count(), 2)
    tsEq("no word is lost", two[0] + " " + two[1], "A much longer title than one line can hold")
end sub

sub seekBars()
    tsEq("a wave is as tall as it's loud", skSeekBar("wave", 3, 0.5, 56).h, 28)
    tsEq("never nothing", skSeekBar("wave", 3, 0.0, 56).h, 4)
    tsEq("a line has no gaps", skSeekBar("line", 3, 0.5, 56).w, 11)
    tsEq("a tall tick every ten", skSeekBar("ticks", 10, 0.5, 56).h, 38)
    d = skSeekBar("dots", 10, 1.0, 56)
    tsEq("dots are round", d.w, d.h)
end sub

' the ids and pictures of a list, all the way down
sub tsWalk(list as object, ids as object, files as object)
    for each one in list
        if one.id <> invalid then ids[one.id] = true
        if one.k = "pic" then files[one.file] = true
        if one.k = "cover" and one.cut <> "" then files["skins/round_" + one.cut] = true
        if one.kids <> invalid then tsWalk(one.kids, ids, files)
    end for
end sub

sub everySkin()
    set = ParseJson(ReadAsciiFile("pkg:/images/skins/pieces.json"))
    if set = invalid
        tsCheck("pieces.json can be read", false)
        return
    end if
    shelf = skShelf(ParseJson(ReadAsciiFile("pkg:/images/skins/shelf.json")))
    tsEq("our skins", shelf.Count(), 32)
    ' the pictures that are there, from pieces.json and the round ones
    have = {}
    for each name in set.pieces
        for each l in set.pieces[name].layers
            have["skins/" + l[0]] = true
        end for
    end for
    for each name in ["label", "disc", "orbit", "globe", "corner4", "corner14", "corner22", "corner30", "corner60", "corner100", "corner200"]
        have["skins/round_" + name] = true
    end for
    have["skins/orbit-ray_accent"] = true
    have["skins/cover-shadow"] = true
    for each s in shelf
        for each song in [{ title: "Midnight City", artist: "M83", sec: 244, levels: [0.2, 0.9] }, { title: "", artist: "", sec: 0, levels: invalid }]
            look = skLook(s, tsRed())
            ids = {}
            files = {}
            tsWalk(skStage(look, song, set), ids, files)
            missing = ""
            for each f in files
                if not have.DoesExist(f) then missing = missing + f + " "
            end for
            st = skMotion()
            st.sec = song.sec
            if s.stage = "globe" then skSnow(st, 44)
            for each p in skPose(s.stage, st, set)
                if not ids.DoesExist(p[0]) then missing = missing + "id:" + p[0] + " "
            end for
            if missing <> "" or song.sec > 0 then tsEq(s.id + ": all of it is there", missing, "")
        end for
        tsCheck(s.id + ": words can be read", skContrast(look.ink, look.ground) >= 6.9)
    end for
end sub
