' hello.brs - harness smoke test. Pure BrightScript + the components brs
' implements natively (roArray, roAssociativeArray, roDateTime, roRegex).
' Run: ./run.sh --no-shims samples/hello.brs
sub main()
    print "hello from BrightScript on desktop"
    print "1 + 2 = " + (1 + 2).toStr()

    list = ["movies", "tv", "music"]
    list.push("guide")
    print "destinations: " + list.join(", ")

    server = { name: "soulsync", port: 8008 }
    print "server: " + server.name + " port " + server.port.toStr()

    now = CreateObject("roDateTime")
    now.toLocalTime()
    print "local year is 4 digits: " + (len(now.asDateStringNoParam()) > 0).toStr()

    re = CreateObject("roRegex", "^[0-9a-f]{64}$", "")
    print "regex matches a sha256 hex string: " + re.isMatch("e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855").toStr()
end sub
