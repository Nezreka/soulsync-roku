' test_station_logos.brs: a live station's logo on the guide, the same rules
' as the web (live-guide.ts stationLogo) and the app (PictureWayTest.kt).
' Run like test_utility.brs, with this file last.

sub main()
    fails = 0
    base = "https://home.test:8008"
    cases = [
        ["http://192.0.2.7:9191/logos/3?a=1&b=2", base + "/api/image-proxy?url=http%3A%2F%2F192.0.2.7%3A9191%2Flogos%2F3%3Fa%3D1%26b%3D2"],
        ["https://l.test/fox.png", "https://l.test/fox.png"],
        ["/static/fox.png", base + "/static/fox.png"],
        [base + "/static/fox.png", base + "/static/fox.png"],
        ["", ""]
    ]
    for each c in cases
        got = utStationLogo(base, c[0])
        if got <> c[1] then
            print "FAIL logo of " + c[0] + ": " + got
            fails = fails + 1
        end if
    end for
    ' a server asked over http keeps its own pictures
    if utStationLogo("http://home.test:8008", "http://home.test:8008/static/fox.png") <> "http://home.test:8008/static/fox.png" then
        print "FAIL its own over http"
        fails = fails + 1
    end if
    names = [["AMC East HD", "AMC"], ["Bounce TV", "BOUNCE"], ["Animal-Planet US", "ANIMA"], ["9.2 KIDS", "9.2"], ["HD", "HD"]]
    for each n in names
        if utStationText(n[0]) <> n[1] then
            print "FAIL name of " + n[0] + ": " + utStationText(n[0])
            fails = fails + 1
        end if
    end for
    ' the server's pick goes before the playlist's, and an older server has only that one
    got = utParseLiveChannels({ channels: [
        { id: "1", name: "Fox", logo_url: "https://l.test/a.png", logo: "https://l.test/b.png" },
        { id: "2", name: "Abc", logo_url: "https://l.test/a.png" },
        { id: "3", name: "Nbc", logo_url: "https://l.test/a.png", logo: "" },
        { id: "4", name: "Cbs", logo: invalid }
    ] })
    want = ["https://l.test/b.png", "https://l.test/a.png", "https://l.test/a.png", ""]
    if got.Count() <> 4 then
        print "FAIL channels " + got.Count().ToStr()
        fails = fails + 1
    else
        for i = 0 to 3
            if got[i].logoUrl <> want[i] then
                print "FAIL pick " + i.ToStr() + ": " + got[i].logoUrl
                fails = fails + 1
            end if
        end for
        built = utBuildLiveChannels(got, {}, 0&, 3600&, base)
        if built[0].station <> "FOX" or built[0].mosaic[0] <> want[0] or built[3].mosaic.Count() <> 0 then
            print "FAIL built"
            fails = fails + 1
        end if
    end if
    if fails = 0 then print "station logos: all passed" else print "station logos: " + fails.ToStr() + " failed"
end sub
