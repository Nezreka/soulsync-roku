' test_memory.brs: desktop-harness tests for source/player/memorylogic.brs,
' what the app lets go of when the memory runs full.
'
' Run from the harness directory:
'   ./run.sh ~/workspace/soulsync-roku/source/player/memorylogic.brs \
'            ~/workspace/soulsync-roku/tests/test_memory.brs
' All files share one scope; this file's main() is the entry point.

function tmState() as object
    if m.tm = invalid then m.tm = { passed: 0, failed: 0 }
    return m.tm
end function

sub tmEq(name as string, got as string, want as string)
    st = tmState()
    if got = want
        st.passed = st.passed + 1
    else
        st.failed = st.failed + 1
        print "FAIL " + name + ": got [" + got + "] want [" + want + "]"
    end if
end sub

function tmStep(percent as integer, before as dynamic) as string
    s = mlStep(percent, before)
    out = ""
    if s.pages then out = "pages"
    if s.catalog then out = out + "+catalog"
    return out
end function

sub main()
    tmEq("room enough", tmStep(79, invalid), "")
    tmEq("the first word", tmStep(80, invalid), "pages")
    tmEq("further up", tmStep(85, 80), "pages")
    tmEq("nearly full", tmStep(90, 85), "pages+catalog")
    tmEq("straight to nearly full", tmStep(95, invalid), "pages+catalog")
    tmEq("the same word again", tmStep(90, 90), "pages+catalog")
    tmEq("on its way down", tmStep(85, 90), "")
    tmEq("all the way down", tmStep(75, 80), "")
    tmEq("and up again", tmStep(80, 75), "pages")
    tmEq("the older word: low", tmStep(mlPercentOf("low"), invalid), "pages")
    tmEq("the older word: critical", tmStep(mlPercentOf("critical"), invalid), "pages+catalog")
    tmEq("the older word: normal", tmStep(mlPercentOf("normal"), 80), "")
    tmEq("no word at all", tmStep(mlPercentOf(invalid), invalid), "")
    st = tmState()
    print "memory:"; st.passed; " passed,"; st.failed; " failed"
end sub
