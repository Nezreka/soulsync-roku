' test_kids.brs: the guide's Kids tab (utIsKidsChannel), the same cases as
' the web (kids-channels.test.ts) and the app (KidsChannelsTest.kt).
' Run like test_utility.brs, with this file last.

function kc(name as string, kind = "livetv" as string, blurb = "" as string, groups = [] as object) as object
    return { id: name, name: name, kind: kind, blurb: blurb, isMusic: false, groups: groups }
end function

sub main()
    fails = 0
    yes = [kc("Cartoons", "kids"), kc("Mine", "rule", "kids · shows"), kc("Nickelodeon East HD"), kc("NICK JR"),
        kc("Disney Channel"), kc("Disney Junior"), kc("Disney XD"), kc("Cartoon Network"), kc("Boomerang"),
        kc("PBS Kids"), kc("Nicktoons"), kc("WXYZ Toons", "livetv", "", ["Kids & Family"]),
        kc("Nickelodeon", "network"), kc("Kids", "genre"), kc("season-christmas-kids", "season")]
    no = [kc("Hallmark", "livetv", "", ["Family"]), kc("Nick at Nite"), kc("Adult Swim"), kc("Disney+"),
        kc("ESPN"), kc("HBO"), kc("HBO", "network"), kc("Animation", "genre"), kc("season-christmas-movies", "season")]
    for each c in yes
        if not utGuideMatchesFilter(c, "kids", []) then
            print "FAIL kids: " + c.name + " (" + c.kind + ")"
            fails = fails + 1
        end if
    end for
    for each c in no
        if utGuideMatchesFilter(c, "kids", []) then
            print "FAIL not kids: " + c.name + " (" + c.kind + ")"
            fails = fails + 1
        end if
    end for
    g = utSplitGroups("Kids; Family ;")
    if g.Count() <> 2 or g[0] <> "Kids" or g[1] <> "Family" then
        print "FAIL split groups"
        fails = fails + 1
    end if
    ' a holiday's channels: under Live TV, over everything else
    if utKindLabel("season") <> "In season" or utKindOrdinal("season") <> 1 then
        print "FAIL in season"
        fails = fails + 1
    end if
    if fails = 0 then print "kids: all passed" else print "kids: " + fails.ToStr() + " failed"
end sub
