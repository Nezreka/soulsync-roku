' test_taste.brs: desktop-harness tests for source/player/tastelogic.brs,
' "Don't learn my taste from this".
'
' Run from the harness directory:
'   ./run.sh ~/workspace/soulsync-roku/source/connect/codecs.brs \
'            ~/workspace/soulsync-roku/source/player/nodeutil.brs \
'            ~/workspace/soulsync-roku/source/connect/x25519.brs \
'            ~/workspace/soulsync-roku/source/connect/chacha.brs \
'            ~/workspace/soulsync-roku/source/connect/hpke.brs \
'            ~/workspace/soulsync-roku/source/connect/ed25519.brs \
'            ~/workspace/soulsync-roku/source/connect/iplabel.brs \
'            ~/workspace/soulsync-roku/source/connect/verifier.brs \
'            ~/workspace/soulsync-roku/source/player/homelogic.brs \
'            ~/workspace/soulsync-roku/source/player/musiclogic.brs \
'            ~/workspace/soulsync-roku/source/player/radiologic.brs \
'            ~/workspace/soulsync-roku/source/player/tastelogic.brs \
'            ~/workspace/soulsync-roku/tests/test_taste.brs
' All files share one scope; this file's main() is the entry point.

function tgState() as object
    if m.tg = invalid then m.tg = { passed: 0, failed: 0 }
    return m.tg
end function

sub tgCheck(name as string, cond as boolean)
    st = tgState()
    if cond
        st.passed = st.passed + 1
        print "PASS "; name
    else
        st.failed = st.failed + 1
        print "FAIL "; name
    end if
end sub

sub tgEq(name as string, got as string, want as string)
    tgCheck(name, got = want)
    if got <> want
        print "   got:  "; got
        print "   want: "; want
    end if
end sub

sub main()
    song = taThing({ kind: "song", id: "4", title: " Hurt ", subtitle: "Johnny Cash" })
    artist = taThing({ kind: "artist", id: "7", title: "Johnny Cash", subtitle: "" })
    list = taThing({ kind: "playlist", id: "12", title: "Kids", subtitle: "" })
    mix = taThing({ kind: "mix", id: "mood_sleep", title: "Sleep", subtitle: "" })
    tgEq("a song", taBody(song), "{""kind"":""track"",""name"":""Hurt"",""artist"":""Johnny Cash""}")
    tgEq("an artist", taBody(artist), "{""kind"":""artist"",""name"":""Johnny Cash""}")
    tgEq("a playlist", taBody(list), "{""kind"":""playlist"",""name"":""Kids"",""key"":""12""}")
    tgEq("a mix", taBody(mix), "{""kind"":""mix"",""name"":""Sleep"",""key"":""mood_sleep""}")
    tgCheck("not an album", taThing({ kind: "album", id: "4", title: "LP", subtitle: "x" }) = invalid)
    tgCheck("not a song by nobody", taThing({ kind: "song", id: "4", title: "Hurt", subtitle: "" }) = invalid)

    items = taParse("success", ParseJson("{""success"":true,""items"":[{""id"":1,""kind"":""track"",""key"":""x"",""name"":""HURT"",""artist"":""johnny cash""},{""id"":2,""kind"":""mix"",""key"":""mood-sleep"",""name"":""Sleep"",""artist"":null},{""id"":3,""kind"":""playlist"",""key"":""12"",""name"":""Kids"",""artist"":null}]}"))
    tgCheck("a song on the list, however it's written", taFind(items, song) <> invalid and taFind(items, song).id = 1)
    tgCheck("a mix, dashes or underscores", taFind(items, mix) <> invalid and taFind(items, mix).id = 2)
    tgCheck("a playlist by its number", taFind(items, list) <> invalid and taFind(items, list).id = 3)
    tgCheck("an artist that isn't on it", taFind(items, artist) = invalid)
    song.artist = "Nine Inch Nails"
    tgCheck("the same name by somebody else isn't it", taFind(items, song) = invalid)

    tgCheck("a device that may not has none", taParse("http_error", invalid) = invalid)
    tgCheck("nor has an older server", taParse("success", {}) = invalid)
    tgCheck("an empty list is a list", taParse("success", { items: [] }) <> invalid)

    tgEq("to leave out", taRow(false).label, "Don't learn my taste from this")
    tgEq("to put back", taRow(true).label, "Learn my taste from this again")
    tgEq("left out", taWords("Kids", true, true, 0), "Kids won't shape your recommendations")
    tgEq("with one play", taWords("Kids", true, true, 1), "Kids won't shape your recommendations. Its 1 play stays in your history")
    tgEq("with some", taWords("Kids", true, true, 9), "Kids won't shape your recommendations. Its 9 plays stay in your history")
    tgEq("back in", taWords("Kids", false, true, 0), "Kids shapes your recommendations again")
    tgEq("not saved", taWords("Kids", true, false, 0), "Couldn't save that. Try again in a moment.")
    st = tgState()
    print "TASTE: "; st.passed; " passed, "; st.failed; " failed"
end sub
