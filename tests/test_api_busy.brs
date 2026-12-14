' test_api_busy.brs: a busy server (the request watchdog's 503) is
' waited out on reads, never on writes.
'
' Run from the harness directory:
'   node.exe node_modules/brs/bin/cli.js -r .pkgroot ../../components/tasks/ApiTask.brs ../../tests/test_api_busy.brs

sub tbEq(st as object, name as string, got as dynamic, want as dynamic)
    if got = want
        st.pass = st.pass + 1
        print "PASS  "; name
    else
        st.fail = st.fail + 1
        print "FAIL  "; name; "  got "; got; "  want "; want
    end if
end sub

sub main()
    st = { pass: 0, fail: 0 }
    tbEq(st, "a read waits out a busy server three times", apiBusyWaits("GET").Count(), 3)
    tbEq(st, "first wait", apiBusyWaits("get")[0], 1500)
    tbEq(st, "about ten seconds in all", apiBusyWaits("get")[0] + apiBusyWaits("get")[1] + apiBusyWaits("get")[2], 9500)
    tbEq(st, "a write is never sent twice", apiBusyWaits("post").Count(), 0)
    tbEq(st, "nor a put", apiBusyWaits("PUT").Count(), 0)
    tbEq(st, "nor a delete", apiBusyWaits("delete").Count(), 0)
    tbEq(st, "the console path drops the query", apiShownPath("/api/search?q=secret"), "/api/search")
    tbEq(st, "a path without one is kept", apiShownPath("/api/player/home"), "/api/player/home")
    ' a call's own deadline (#2698): the live tune waits past 10 s
    tbEq(st, "no deadline set is the usual 10 s", apiDeadlineMs(0), 10000)
    tbEq(st, "an unset field is the usual 10 s", apiDeadlineMs(invalid), 10000)
    tbEq(st, "a tune's long deadline", apiDeadlineMs(130000), 130000)
    tbEq(st, "never past three minutes", apiDeadlineMs(999999), 180000)
    print "api busy: "; st.pass; " passed, "; st.fail; " failed"
end sub
