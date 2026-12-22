' test_pairing2.brs — desktop-harness tests for the pairing
' follow-up pass: PairingCode.localSelector, the PairingMessages
' mapping, CandidateAddress.isTailnetUrl + awayOrder, the
' PairingLink parse/decision port, LocalServerFinder's pure
' halves (homeHosts / hello decode / lookup body), the empty
' sealed answer's decode, and RendezvousTask's error-envelope
' mapping (rtMapError, driven against a stand-in task node).
' Mirrors the Android tests (PairingCodeTest, PairingMessagesTest,
' PairingLinkTest, CandidateAddressRacerTest's ordering inputs)
' case for case where they exist.
'
' Run from the harness directory:
'   ./run.sh ~/workspace/soulsync-roku/source/connect/codecs.brs \
'            ~/workspace/soulsync-roku/source/player/nodeutil.brs \
'            ~/workspace/soulsync-roku/source/connect/x25519.brs \
'            ~/workspace/soulsync-roku/source/connect/chacha.brs \
'            ~/workspace/soulsync-roku/source/connect/hpke.brs \
'            ~/workspace/soulsync-roku/source/connect/ed25519.brs \
'            ~/workspace/soulsync-roku/source/connect/pairingcode.brs \
'            ~/workspace/soulsync-roku/source/connect/pairingmessages.brs \
'            ~/workspace/soulsync-roku/source/connect/pairpicture.brs \
'            ~/workspace/soulsync-roku/source/connect/iplabel.brs \
'            ~/workspace/soulsync-roku/source/connect/verifier.brs \
'            ~/workspace/soulsync-roku/source/connect/localfind.brs \
'            ~/workspace/soulsync-roku/source/connect/pairinglink.brs \
'            ~/workspace/soulsync-roku/components/tasks/RendezvousTask.brs \
'            ~/workspace/soulsync-roku/tests/test_pairing2.brs
' All files share one scope; this file's main() is the entry point.

function tpState() as object
    if m.tp = invalid then m.tp = { passed: 0, failed: 0 }
    return m.tp
end function

sub tpCheck(name as string, cond as boolean)
    st = tpState()
    if cond
        st.passed = st.passed + 1
        print "PASS "; name
    else
        st.failed = st.failed + 1
        print "FAIL "; name
    end if
end sub

sub main()
    print "== local selector =="
    tpTestLocalSelector()
    print "== tailnet + away order =="
    tpTestAwayOrder()
    print "== pairing messages =="
    tpTestMessages()
    print "== pairing link =="
    tpTestPairingLink()
    print "== local finder =="
    tpTestLocalFind()
    print "== sealed empty =="
    tpTestSealedEmpty()
    print "== error envelope =="
    tpTestErrorEnvelope()
    print "== pick list pictures =="
    tpTestPictures()
    print "== canonical numbers =="
    tpTestCanonicalNumbers()
    st = tpState()
    print ""
    print "PAIRING2 TESTS: "; st.passed; " passed, "; st.failed; " failed"
    if st.failed = 0 then print "ALL PASS"
end sub

' ------------------------------------------------------ canonical numbers

sub tpTestCanonicalNumbers()
    ' a real roku's ParseJSON returns the payload's "v": 1 as a Float;
    ' this harness's parser keeps an Integer, so build the float by
    ' hand. the server signed "v":1, so the canonical form must too
    tpCheck("whole float renders as integer", vxNumberToJson(1.0) = "1")
    tpCheck("double renders as integer", vxNumberToJson(cdbl(1)) = "1")
    tpCheck("integer stays", vxNumberToJson(1) = "1")
    tpCheck("payload with float v", vxCanonicalJson({ v: 1.0, lookup_id: "ab" }) = "{""lookup_id"":""ab"",""v"":1}")
end sub

' ------------------------------------------------------------ selector

sub tpTestLocalSelector()
    ' Pinned by PairingCodeTest (and SoulSync's
    ' test_connect_local_pairing.py on the server side).
    parsed = pcParse("K7M9-P2X4-Q8RT-W3ZA")
    tpCheck("selector: parse ok", parsed.ok)
    tpCheck("selector: value", parsed.local_selector = "997cb600e8a39daa31823a2e0d26d96a")
    tpCheck("selector: from hash", pcLocalSelector(parsed.code_hash) = "997cb600e8a39daa31823a2e0d26d96a")
    tpCheck("selector: length 32", len(parsed.local_selector) = 32)
end sub

' ---------------------------------------------------------- away order

sub tpTestAwayOrder()
    tpCheck("tailnet: ts.net name", iplIsTailnetUrl("https://myserver.tail1234.ts.net:8443"))
    tpCheck("tailnet: 100.64.0.5", iplIsTailnetUrl("https://100.64.0.5:8443"))
    tpCheck("tailnet: 100.127.255.255", iplIsTailnetUrl("https://100.127.255.255"))
    tpCheck("tailnet: 100.128.0.1 no", not iplIsTailnetUrl("https://100.128.0.1"))
    tpCheck("tailnet: 100.63.1.1 no", not iplIsTailnetUrl("https://100.63.1.1"))
    tpCheck("tailnet: fd7a:115c:a1e0::1", iplIsTailnetUrl("https://[fd7a:115c:a1e0::1]:8443"))
    tpCheck("tailnet: fd7a:115c:a1e1::1 no", not iplIsTailnetUrl("https://[fd7a:115c:a1e1::1]"))
    tpCheck("tailnet: fe80::1 no", not iplIsTailnetUrl("https://[fe80::1]"))
    dnsId = "0123456789abcdef0123456789abcdef"
    tailHost = iplBuildHostname("100.64.0.5", dnsId, false)
    tpCheck("tailnet: label-encoded 100.64.0.5", iplIsTailnetUrl("https://" + tailHost))
    lanHost = iplBuildHostname("192.168.1.5", dnsId, false)
    tpCheck("tailnet: label-encoded LAN no", not iplIsTailnetUrl("https://" + lanHost))
    wanHost = iplBuildHostname("8.8.8.8", dnsId, false)
    tpCheck("tailnet: label-encoded WAN no", not iplIsTailnetUrl("https://" + wanHost))
    tpCheck("tailnet: plain LAN no", not iplIsTailnetUrl("https://192.168.1.5:8443"))
    tpCheck("tailnet: plain hostname no", not iplIsTailnetUrl("https://example.com:8443"))
    ' Suffix attacks: the .ts.net check is a DOT-anchored suffix,
    ' not a substring — lookalike hosts must not classify.
    tpCheck("tailnet: evilts.net no", not iplIsTailnetUrl("https://evilts.net"))
    tpCheck("tailnet: x.ts.net.evil.com no", not iplIsTailnetUrl("https://x.ts.net.evil.com"))
    tpCheck("tailnet: bare ts.net no", not iplIsTailnetUrl("https://ts.net"))

    tunnel = "https://tunnel.example.com:8443"
    wan1 = "https://8.8.8.8:8443"
    tsnet = "https://box.ts.net:8443"
    wan2 = "https://1.2.3.4:8443"
    custom = "https://other.example.org"
    ordered = iplAwayOrder([tunnel, wan1, tsnet, wan2, custom])
    tpCheck("away: count", ordered.count() = 5)
    tpCheck("away: direct first (stable)", ordered[0] = wan1 and ordered[1] = wan2)
    tpCheck("away: tailnet second", ordered[2] = tsnet)
    tpCheck("away: rest last (stable)", ordered[3] = tunnel and ordered[4] = custom)
    ' A tailnet IP classifies WAN but must still sort as tailnet.
    tailIp = "https://100.64.0.9:8443"
    ordered2 = iplAwayOrder([tailIp, wan1])
    tpCheck("away: tailnet IP after direct", ordered2[0] = wan1 and ordered2[1] = tailIp)
    tpCheck("away: empty", iplAwayOrder([]).count() = 0)
end sub

' ------------------------------------------------------------- messages

sub tpTestMessages()
    ' PairingMessagesTest, case for case.
    tpCheck("redeem 404 -> code used", pmForRedeemStatus(404) = pmCodeUsed())
    tpCheck("redeem 429 -> too many tries", pmForRedeemStatus(429) = pmTooManyTries())
    tpCheck("redeem 0 -> lost server", pmForRedeemStatus(0) = pmLostServer())
    tpCheck("redeem 500 -> fallback", pmForRedeemStatus(500) = pmFallback())
    tpCheck("redeem -1 -> fallback", pmForRedeemStatus(-1) = pmFallback())
    tpCheck("redeem 401 -> fallback", pmForRedeemStatus(401) = pmFallback())
    tpCheck("fallback copy", pmFallback() = "Couldn't reach that server with this code.")
    tpCheck("bad answer: no_addresses", pmForBadAnswer("no_addresses") = pmNoHomeAddress())
    tpCheck("bad answer: bad_signature", pmForBadAnswer("bad_signature") = pmBadAnswer())
    tpCheck("bad answer: empty reason", pmForBadAnswer("") = pmBadAnswer())
    tpCheck("unknown code names Settings, Devices", instr(1, pmUnknownCode(), "Settings, Devices") > 0)
    tpCheck("cant connect names port guidance", instr(1, pmCantConnect(), "SOULSYNC_CONNECT_PUBLISHED_PORT") > 0 and instr(1, pmCantConnect(), "8443") > 0)
    tpCheck("no internet copy", instr(1, pmNoInternet(), "internet connection") > 0)
    tpCheck("relay error copy", instr(1, pmRelayError(), "pairing service had a problem") > 0)
end sub

' ---------------------------------------------------------- pairing link

function tpLink(jsonText as string) as string
    return "soulsync://pair?d=" + cxB64UrlEncode(cxBytesFromAscii(jsonText))
end function

function tpLookupId() as string
    out = "ae0396a668c3"
    for i = 1 to 52
        out = out + "0"
    end for
    return out
end function

function tpServerJson() as string
    return "{""addresses"":[{""kind"":""local"",""url"":""http://192.168.1.5:8008""}],""code"":""7KQ4-M2XD-9FHA-T3VB"",""fingerprint"":""ae0396a668c3"",""lookup_id"":""" + tpLookupId() + """,""v"":1}"
end function

sub tpTestPairingLink()
    ' The exact bytes the server sends (PairingLinkTest).
    fromServer = "soulsync://pair?d=eyJhZGRyZXNzZXMiOlt7ImtpbmQiOiJsb2NhbCIsInVybCI6Imh0dHA6Ly8xOTIuMTY4LjEuNTo4MDA4In1dLCJjb2RlIjoiN0tRNC1NMlhELTlGSEEtVDNWQiIsImZpbmdlcnByaW50IjoiYWUwMzk2YTY2OGMzIiwibG9va3VwX2lkIjoiYWUwMzk2YTY2OGMzMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMCIsInYiOjF9"
    parsed = plParse(fromServer)
    tpCheck("link: server bytes parse", parsed.ok)
    tpCheck("link: code normalized", parsed.code = "7KQ4M2XD9FHAT3VB")
    tpCheck("link: code text grouped", parsed.code_text = "7KQ4-M2XD-9FHA-T3VB")
    tpCheck("link: fingerprint", parsed.fingerprint = "ae0396a668c3")
    tpCheck("link: formatted fingerprint", parsed.formatted_fingerprint = "AE03-96A6-68C3")
    tpCheck("link: built link equals server bytes", tpLink(tpServerJson()) = fromServer)

    ' Padded payload + mixed-case scheme are fine too.
    dPart = mid(fromServer, instr(1, fromServer, "?d=") + 3)
    pad = (4 - (len(dPart) mod 4)) mod 4
    paddedD = dPart
    for i = 1 to pad
        paddedD = paddedD + "="
    end for
    tpCheck("link: padded + case", plParse("SoulSync://Pair?d=" + paddedD).ok)

    extra = plParse(tpLink("{""addresses"":[],""code"":""7KQ4M2XD9FHAT3VB"",""v"":1,""name"":""Home"",""later"":{""x"":[1,2]}}"))
    tpCheck("link: unknown fields ignored", extra.ok)

    fpOnly = plParse(tpLink("{""v"":1,""code"":""7KQ4M2XD9FHAT3VB"",""fingerprint"":""ae0396a668c3""}"))
    tpCheck("link: fingerprint alone", fpOnly.ok and fpOnly.fingerprint = "ae0396a668c3")
    idOnly = plParse(tpLink("{""v"":1,""code"":""7KQ4M2XD9FHAT3VB"",""lookup_id"":""" + tpLookupId() + """}"))
    tpCheck("link: lookup id alone gives fingerprint", idOnly.ok and idOnly.fingerprint = "ae0396a668c3")
    neither = plParse(tpLink("{""v"":1,""code"":""7KQ4M2XD9FHAT3VB""}"))
    tpCheck("link: neither gives empty fingerprint", neither.ok and neither.fingerprint = "")

    disagree = plParse(tpLink("{""v"":1,""code"":""7KQ4M2XD9FHAT3VB"",""lookup_id"":""" + tpLookupId() + """,""fingerprint"":""ffffffffffff""}"))
    tpCheck("link: fingerprint disagreement refused", not disagree.ok and disagree.message = plBadLink())

    junk = plParse(tpLink("{""v"":1,""code"":""7KQ4M2XD9FHAT3VB"",""fingerprint"":""<script>"",""lookup_id"":42}"))
    tpCheck("link: junk fingerprint dropped", junk.ok and junk.fingerprint = "")

    newer = plParse(tpLink("{""v"":2,""code"":""7KQ4M2XD9FHAT3VB""}"))
    tpCheck("link: newer version message", not newer.ok and newer.message = plNewerLink())

    badInputs = []
    badInputs.Push("")
    badInputs.Push("https://example.com/pair?d=abc")
    badInputs.Push("soulsync://other?d=abc")
    badInputs.Push("soulsync://pair")
    badInputs.Push("soulsync://pair?d=")
    badInputs.Push("soulsync://pair?d=%%%%")
    badInputs.Push("soulsync://pair?d=a")
    badInputs.Push(tpLink("not json"))
    badInputs.Push(tpLink("[1,2]"))
    badInputs.Push(tpLink("{""code"":""7KQ4M2XD9FHAT3VB""}"))
    badInputs.Push(tpLink("{""v"":""1"",""code"":""7KQ4M2XD9FHAT3VB""}"))
    badInputs.Push(tpLink("{""v"":0,""code"":""7KQ4M2XD9FHAT3VB""}"))
    badInputs.Push(tpLink("{""v"":1}"))
    badInputs.Push(tpLink("{""v"":1,""code"":""SHORT""}"))
    badInputs.Push(tpLink("{""v"":1,""code"":""7KQ4M2XD9FHAT3VI""}"))
    badInputs.Push(tpLink("{""v"":1,""code"":12345}"))
    for i = 0 to badInputs.count() - 1
        r = plParse(badInputs[i])
        tpCheck("link: bad input " + iplIntStr(i), not r.ok and r.message = plBadLink())
    end for
    rInvalid = plParse(invalid)
    tpCheck("link: invalid input", not rInvalid.ok and rInvalid.message = plBadLink())

    bigD = "soulsync://pair?d="
    for i = 1 to 8192
        bigD = bigD + "A"
    end for
    tpCheck("link: oversized link refused", not plParse(bigD).ok)
    padStr = ""
    for i = 1 to 6200
        padStr = padStr + "x"
    end for
    bigJson = plParse(tpLink("{""v"":1,""code"":""7KQ4M2XD9FHAT3VB"",""pad"":""" + padStr + """}"))
    tpCheck("link: oversized json refused", not bigJson.ok and bigJson.message = plBadLink())

    tpCheck("isPairingLink: plain", plIsPairingLink("soulsync://pair?d=x"))
    tpCheck("isPairingLink: trailing slash", plIsPairingLink("soulsync://pair/?d=x"))
    tpCheck("isPairingLink: pairing no", not plIsPairingLink("soulsync://pairing?d=x"))
    tpCheck("isPairingLink: invalid no", not plIsPairingLink(invalid))

    ' PairingLinkDecision (PairingLinkTest).
    tpCheck("decide: not paired pairs", plDecide(parsed.fingerprint, "") = "pair")
    tpCheck("decide: same server", plDecide(parsed.fingerprint, "ae0396a668c3") = "already_paired")
    tpCheck("decide: same server uppercase", plDecide(parsed.fingerprint, "AE0396A668C3") = "already_paired")
    tpCheck("decide: full lookup id compares by 12", plDecide(parsed.fingerprint, tpLookupId()) = "already_paired")
    tpCheck("decide: another server switches", plDecide(parsed.fingerprint, "0123456789ab") = "switch")
    tpCheck("decide: unmatchable link switches", plDecide("", "ae0396a668c3") = "switch")
    tpCheck("decide: unmatchable + unpaired pairs", plDecide("", "") = "pair")
end sub

' ---------------------------------------------------------- local finder

function tpContains(arr as object, s as string) as boolean
    for each item in arr
        if item = s then return true
    end for
    return false
end function

sub tpTestLocalFind()
    hosts = lfHomeHosts(["192.168.1.20"])
    tpCheck("hosts: /24 count", hosts.count() = 253)
    tpCheck("hosts: first", hosts[0] = "192.168.1.1")
    tpCheck("hosts: last", hosts[252] = "192.168.1.254")
    tpCheck("hosts: self excluded", not tpContains(hosts, "192.168.1.20"))
    tpCheck("hosts: neighbours present", tpContains(hosts, "192.168.1.19") and tpContains(hosts, "192.168.1.21"))
    ' Two interfaces on one /24: each excludes only its OWN
    ' address, so the other interface's address IS scanned
    ' (Kotlin's flatMap + distinct does exactly this): 254 hosts.
    twoIf = lfHomeHosts(["192.168.1.20", "192.168.1.30"])
    tpCheck("hosts: two ifaces same /24", twoIf.count() = 254 and tpContains(twoIf, "192.168.1.20") and tpContains(twoIf, "192.168.1.30"))
    tpCheck("hosts: two /24s", lfHomeHosts(["10.0.0.2", "192.168.1.20"]).count() = 506)
    tpCheck("hosts: public ip none", lfHomeHosts(["8.8.8.8"]).count() = 0)
    tpCheck("hosts: link-local none", lfHomeHosts(["169.254.1.5"]).count() = 0)
    tpCheck("hosts: loopback none", lfHomeHosts(["127.0.0.1"]).count() = 0)
    tpCheck("hosts: garbage none", lfHomeHosts(["not-an-ip"]).count() = 0)
    hosts172 = lfHomeHosts(["172.16.5.4"])
    tpCheck("hosts: 172.16 /24", hosts172.count() = 253 and hosts172[0] = "172.16.5.1")
    tpCheck("hosts: 172.32 not site-local", lfHomeHosts(["172.32.0.1"]).count() = 0)

    tpCheck("hello base: default port", lfHelloBase("192.168.1.5", 8443) = "https://192.168.1.5:8443")
    tpCheck("hello base: explicit port kept", lfHelloBase("192.168.1.5:9000", 8443) = "https://192.168.1.5:9000")
    tpCheck("probe clean: scheme + slash", lfCleanProbeAddress("  https://192.168.1.5:8443/ ") = "192.168.1.5:8443")
    tpCheck("probe clean: http", lfCleanProbeAddress("http://192.168.1.5/") = "192.168.1.5")

    hello = lfParseHello("{""soulsync"":true,""fingerprint"":""AB12-CD34"",""lookup_id"":""abc123""}", "https://192.168.1.5:8443")
    tpCheck("hello: parsed", hello <> invalid and hello.base_url = "https://192.168.1.5:8443" and hello.fingerprint = "AB12-CD34" and hello.lookup_id = "abc123")
    tpCheck("hello: not soulsync", lfParseHello("{""soulsync"":false,""lookup_id"":""abc""}", "x") = invalid)
    tpCheck("hello: missing lookup id", lfParseHello("{""soulsync"":true}", "x") = invalid)
    tpCheck("hello: blank lookup id", lfParseHello("{""soulsync"":true,""lookup_id"":""  ""}", "x") = invalid)
    tpCheck("hello: numeric lookup id", lfParseHello("{""soulsync"":true,""lookup_id"":42}", "x") = invalid)
    ' LocalHello declares fingerprint a String: a non-string value
    ' fails the Kotlin decode, so the host is not a candidate —
    ' it must NOT be coerced to "" and accepted.
    tpCheck("hello: numeric fingerprint rejected", lfParseHello("{""soulsync"":true,""fingerprint"":42,""lookup_id"":""abc""}", "x") = invalid)
    tpCheck("hello: boolean fingerprint rejected", lfParseHello("{""soulsync"":true,""fingerprint"":true,""lookup_id"":""abc""}", "x") = invalid)
    tpCheck("hello: garbage body", lfParseHello("not json", "x") = invalid)
    helloNoFp = lfParseHello("{""soulsync"":true,""lookup_id"":""abc""}", "x")
    tpCheck("hello: fingerprint defaults empty", helloNoFp <> invalid and helloNoFp.fingerprint = "")

    tpCheck("lookup body", lfBuildLookupBody("sel123", "keyABC") = "{""selector"":""sel123"",""reply_key"":""keyABC""}")
    sealedBody = "{""sealed"":""" + cxB64UrlEncode(cxBytesFromAscii("hello")) + """}"
    sealedBytes = lfDecodeLocalSealed(sealedBody)
    tpCheck("local sealed: decodes", sealedBytes <> invalid and cxBytesToAscii(sealedBytes) = "hello")
    tpCheck("local sealed: missing", lfDecodeLocalSealed("{}") = invalid)
    tpCheck("local sealed: numeric", lfDecodeLocalSealed("{""sealed"":42}") = invalid)
end sub

' ------------------------------------------------------- sealed empty

sub tpTestSealedEmpty()
    ' A present-but-empty sealed_answer is USED, never treated as
    ' missing: Kotlin's decodeSealedBytes("") takes the hex path
    ' and returns ZERO bytes, and zero bytes fail the verifier —
    ' the badAnswer outcome, not relayError. The field selection
    ' itself lives in RendezvousTask.rtRunLookup (a SceneGraph
    ' task; not harness-runnable), so this pins the decode +
    ' verify half the selection feeds.
    bytes = verifyDecodeSealedBytes("")
    tpCheck("sealed empty: decodes to zero bytes", bytes <> invalid and bytes.Count() = 0)
    zeroKey = cxHexDecode("0000000000000000000000000000000000000000000000000000000000000000")
    zeroHash = "0000000000000000000000000000000000000000000000000000000000000000"
    ans = verifySealedAnswer(zeroKey, bytes, zeroHash)
    tpCheck("sealed empty: verifier rejects zero bytes", not ans.ok)
end sub

' ---------------------------------------------------- error envelope

sub tpTestPictures()
    base = "http://192.168.1.4:8008"
    own = "/api/devices/me/profiles/3/avatar?v=9"
    tpCheck("picture: on this server", pairPictureUrl(base, { avatar_url: own }) = base + own)
    tpCheck("picture: a web address as it is", pairPictureUrl(base, { avatar_url: " https://plex.tv/u/a.png " }) = "https://plex.tv/u/a.png")
    tpCheck("picture: none", pairPictureUrl(base, { avatar_url: invalid }) = "" and pairPictureUrl(base, {}) = "" and pairPictureUrl(base, { avatar_url: "" }) = "")
    tpCheck("picture: nothing else is opened", pairPictureUrl(base, { avatar_url: "//evil.example/a.png" }) = "" and pairPictureUrl(base, { avatar_url: "file:///x" }) = "")
    tpCheck("picture: no server, no address", pairPictureUrl("", { avatar_url: own }) = "")
end sub

sub tpTestErrorEnvelope()
    ' rtMapError writes task fields; stand a plain AA in for the
    ' task node (the harness has no SceneGraph tasks). ConnectError
    ' DTO parity: retry_after_seconds is a Long?, decoded with the
    ' whole envelope BEFORE the code is looked at.
    m.top = {}
    ' the task publishes outcome last (runTask); the mapping writes it here
    m.pendingOutcome = ""
    rtMapError("{""error"":{""code"":""rate_limited"",""message"":""slow down"",""retry_after_seconds"":45}}")
    tpCheck("envelope: rate_limited int retry", m.pendingOutcome = "rate_limited" and m.top.retryAfterSeconds = 45)
    rtMapError("{""error"":{""code"":""rate_limited"",""message"":""slow down""}}")
    tpCheck("envelope: rate_limited default retry 60", m.pendingOutcome = "rate_limited" and m.top.retryAfterSeconds = 60)
    rtMapError("{""error"":{""code"":""rate_limited"",""message"":""slow down"",""retry_after_seconds"":null}}")
    tpCheck("envelope: rate_limited null retry 60", m.pendingOutcome = "rate_limited" and m.top.retryAfterSeconds = 60)
    rtMapError("{""error"":{""code"":""rate_limited"",""message"":""slow down"",""retry_after_seconds"":""45""}}")
    tpCheck("envelope: string retry undecodable", m.pendingOutcome = "unreachable" and m.top.failureReason = "relay_error")
    rtMapError("{""error"":{""code"":""rate_limited"",""message"":""slow down"",""retry_after_seconds"":45.5}}")
    tpCheck("envelope: float retry undecodable", m.pendingOutcome = "unreachable" and m.top.failureReason = "relay_error")
    rtMapError("{""error"":{""code"":""unknown_or_expired_code"",""message"":""nope"",""retry_after_seconds"":""45""}}")
    tpCheck("envelope: bad retry poisons any code", m.pendingOutcome = "unreachable" and m.top.failureReason = "relay_error")
    rtMapError("{""error"":{""code"":""unknown_or_expired_code"",""message"":""nope""}}")
    tpCheck("envelope: unknown code still maps", m.pendingOutcome = "unreachable" and m.top.failureReason = "unknown_code")
    m.top = invalid
end sub
