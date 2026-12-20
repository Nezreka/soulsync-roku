' test_guide_onair.brs — a guide channel moving on by its clock
' (utGuideOnAirRequest, Android's GuideOnAir.next): what airs now
' and how far in, from one channel of GET /guide/schedule.
'
' Run from the harness directory with the same files as
' test_utility.brs, this file last.

function toState() as object
    if m.to = invalid then m.to = { pass: 0, fail: 0 }
    return m.to
end function

sub toEq(name as string, got as dynamic, want as dynamic)
    st = toState()
    if got = want
        st.pass = st.pass + 1
        print "PASS  "; name
    else
        st.fail = st.fail + 1
        print "FAIL  "; name; "  got "; got; "  want "; want
    end if
end sub

function toRow(s as integer, e as integer, t as string, id as string) as object
    return [s, e, t, id, invalid, "T " + id, "", "", 0]
end function

function toChan() as object
    ' base_s 1000: a 1000-2800, b 2800-4600, c (commercial)
    ' 4600-4630, d 4630-7000 (seconds after base)
    return {
        id: "type-tv", number: 101, name: "TV", kind: "type", blurb: "",
        music: false, ordered: false, art: [],
        programs: [toRow(0, 1800, "episode", "a"), toRow(1800, 3600, "episode", "b"), toRow(3600, 3630, "commercial", "c"), toRow(3630, 6000, "movie", "d")]
    }
end function

sub main()
    m.utSoftBits = true
    base = "http://srv:8008"
    raw = toChan()
    r = utGuideOnAirRequest(base, raw, 1000&, 3200&, "episode", "a")
    toEq("behind the clock: what's on", r.itemId, "b")
    toEq("behind the clock: at its minute", r.resumeMs, 400000&)
    toEq("behind the clock: the rest queued", r.queue.Count(), 2)
    toEq("queue order", r.queue[0].itemId, "c")
    toEq("guide item", r.isLiveGuide, true)
    toEq("channel kept", r.channelId, "type-tv")
    r = utGuideOnAirRequest(base, raw, 1000&, 2803&, "episode", "a")
    toEq("on time: next from its top", r.itemId, "b")
    toEq("on time: offset 0", r.resumeMs, 0&)
    r = utGuideOnAirRequest(base, raw, 1000&, 2700&, "episode", "a")
    toEq("a file short of its slot: not itself again", r.itemId, "b")
    toEq("a file short of its slot: from the top", r.resumeMs, 0&)
    r = utGuideOnAirRequest(base, raw, 1000&, 4590&, "episode", "a")
    toEq("last seconds skipped for the next", r.itemId, "c")
    toEq("nothing after the schedule", utGuideOnAirRequest(base, raw, 1000&, 9000&, "movie", "d"), invalid)
    toEq("last programme just played", utGuideOnAirRequest(base, raw, 1000&, 6990&, "movie", "d"), invalid)
    toEq("no channel", utGuideOnAirRequest(base, invalid, 1000&, 10&, "", ""), invalid)
    mus = toChan()
    mus.music = true
    toEq("a music channel isn't moved on here", utGuideOnAirRequest(base, mus, 1000&, 3200&, "track", "a"), invalid)
    st = toState()
    print "GUIDE-ONAIR: "; st.pass; " passed, "; st.fail; " failed"
    if st.fail > 0 then stop
end sub
