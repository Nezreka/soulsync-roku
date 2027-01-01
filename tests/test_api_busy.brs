' test_api_busy.brs: a busy server (the request watchdog's 503) is
' waited out on reads, never on writes.
'
' Run from the harness directory:
'   node.exe node_modules/brs/bin/cli.js -r ../.. ../../components/tasks/ApiTask.brs ../../source/player/nodeutil.brs ../../tests/test_api_busy.brs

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
    ' no answer at all: failed at once is a network that isn't up yet
    tries = { busy: 0, lost: 0 }
    tbEq(st, "a read that failed at once is asked again", apiPause("get", 0, 40, tries), 500)
    tbEq(st, "and again", apiPause("get", 0, 40, tries), 1200)
    tbEq(st, "and once more", apiPause("get", 0, 40, tries), 2500)
    tbEq(st, "then it has failed", apiPause("get", 0, 40, tries), -1)
    tries = { busy: 0, lost: 0 }
    tbEq(st, "a read that hung isn't", apiPause("get", 0, 10000, tries), -1)
    tbEq(st, "a write that failed isn't", apiPause("post", 0, 40, tries), -1)
    tbEq(st, "an answer is an answer", apiPause("get", 200, 40, tries), -1)
    tbEq(st, "so is an error", apiPause("get", 404, 40, tries), -1)
    tbEq(st, "busy has its own waits", apiPause("get", 503, 40, tries), 1500)
    tbEq(st, "each counted for itself", apiPause("get", 0, 40, tries), 500)
    tbEq(st, "busy a second time", apiPause("get", 503, 40, tries), 3000)
    tbEq(st, "a busy write isn't sent twice", apiPause("post", 503, 40, tries), -1)
    tbEq(st, "the console path drops the query", apiShownPath("/api/search?q=secret"), "/api/search")
    tbEq(st, "a path without one is kept", apiShownPath("/api/player/home"), "/api/player/home")
    ' a call's own deadline (#2698): the live tune waits past 10 s
    tbEq(st, "no deadline set is the usual 10 s", apiDeadlineMs(0), 10000)
    tbEq(st, "an unset field is the usual 10 s", apiDeadlineMs(invalid), 10000)
    tbEq(st, "a tune's long deadline", apiDeadlineMs(130000), 130000)
    tbEq(st, "never past three minutes", apiDeadlineMs(999999), 180000)
    ' a podcast from a server that can only send all of it
    notes = string(5000, "n")
    eps = []
    for i = 1 to 5
        eps.Push({ guid: "g" + i.toStr(), title: "t", description: notes, show_notes: notes, author: "x" })
    end for
    whole = { show: { title: "s", episodes: eps } }
    tbEq(st, "a show is cut", apiShortShow(whole, "/api/podcasts/show?url=a&limit=3&brief=1"), true)
    tbEq(st, "to the newest", whole.show.episodes.Count(), 3)
    tbEq(st, "without its notes", whole.show.episodes[0].DoesExist("show_notes"), false)
    tbEq(st, "and a short description", len(whole.show.episodes[0].description), 600)
    tbEq(st, "and says so", whole.DoesExist("whole"), true)
    ' and from one that can answer short: an older episode you're in comes along
    short = { show: { title: "s", episodes: [{ guid: "a", title: "t" }, { guid: "b", title: "t" }, { guid: "old", title: "t" }] } }
    tbEq(st, "a short show stays", apiShortShow(short, "/api/podcasts/show?url=a&limit=2&brief=1"), true)
    tbEq(st, "with the one you're in", short.show.episodes.Count(), 3)
    tbEq(st, "and isn't called whole", short.DoesExist("whole"), false)
    tbEq(st, "every episode on its own page", apiShortShow({ show: { episodes: eps } }, "/api/podcasts/show?url=a&brief=1"), true)
    tbEq(st, "nothing else is touched", apiShortShow({ show: { episodes: [] } }, "/api/video/show"), false)
    tbEq(st, "nor an answer without a show", apiShortShow({ success: false }, "/api/podcasts/show?url=a"), false)
    ' what the server says along with a 4xx only comes when it's asked for.
    ' without it no page had the server's words, and a device that was taken
    ' off stayed on its error pages
    for each file in ["components/tasks/ApiTask.brs", "components/tasks/AdmitTask.brs", "components/tasks/RendezvousTask.brs", "components/tasks/DeviceCodeTask.brs", "source/player/storelogic.brs"]
        text = ReadAsciiFile("pkg:/" + file)
        made = text.split("CreateObject(" + chr(34) + "roUrlTransfer").Count()
        kept = text.split("xfer.RetainBodyOnError(true)").Count()
        tbEq(st, "an error's own words are kept in " + file, made > 1 and made = kept, true)
    end for
    ' the focus sat on a row of the queue, the row went away with a repaint and
    ' the remote was dead until Home: who has it is asked before anything goes
    face = ReadAsciiFile("pkg:/components/screens/PlayerScreen.brs").split("sub paintAudioFace()")[1].split("end sub")[0]
    asked = Instr(1, face, "hadFocus = (m.audioBase.focusedChild <> invalid)")
    tbEq(st, "the music page asks for the focus before it's painted again", asked > 0 and asked < Instr(1, face, "removeChild("), true)
    tbEq(st, "and gives it back to the player", Instr(1, face, "else if hadFocus") > Instr(1, face, "removeChild("), true)
    print "api busy: "; st.pass; " passed, "; st.fail; " failed"
end sub
