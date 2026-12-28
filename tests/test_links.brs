' test_links.brs: a link from Roku, read (linklogic.brs).
'
' Run from the harness directory with the same files as
' test_utility.brs, source/player/linklogic.brs, this file last.

sub tlEq(name as string, got as dynamic, want as dynamic)
    if got = want
        m.pass = m.pass + 1
        print "PASS  "; name
    else
        m.fail = m.fail + 1
        print "FAIL  "; name; "  got "; got; "  want "; want
    end if
end sub

function tlSay(id as dynamic, kind as dynamic) as string
    p = lkPlace({ contentId: id, mediaType: kind })
    if p = invalid then return "home"
    plays = "page"
    if p.play then plays = "plays"
    return p.kind + " " + p.id + " " + p.season.toStr() + " " + p.episode.toStr() + " " + plays
end function

sub main()
    m.pass = 0
    m.fail = 0
    tlEq("a film", tlSay("12", "movie"), "movie 12 -1 0 plays")
    tlEq("a show goes on", tlSay("7", "series"), "show 7 -1 0 plays")
    tlEq("a season is a page", tlSay("7-s2", "season"), "show 7 2 0 page")
    tlEq("specials are season 0", tlSay("7-s0", "season"), "show 7 0 0 page")
    tlEq("an episode", tlSay("7-s2-e5", "episode"), "show 7 2 5 plays")
    tlEq("capitals", tlSay("12", "Movie"), "movie 12 -1 0 plays")
    for each bad in [["", "movie"], ["abc", "movie"], ["0", "movie"], ["-4", "movie"], ["12-s1", "movie"], ["7", "episode"], ["7-s2", "episode"], ["7-e5-s2", "episode"], ["7-s2-e0", "episode"], ["7", "season"], ["12", "junk"], ["12", ""], ["12", invalid], [invalid, "movie"], ["99999999999999", "movie"], ["1e3", "movie"]]
        tlEq("just opens: " + hmPrimStr(bad[0]) + " " + hmPrimStr(bad[1]), tlSay(bad[0], bad[1]), "home")
    end for
    tlEq("no link at all", lkPlace(invalid) = invalid, true)
    print "LINKS: "; m.pass; " passed, "; m.fail; " failed"
end sub
