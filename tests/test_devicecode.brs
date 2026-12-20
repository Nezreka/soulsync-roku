' test_devicecode.brs: sign in with a code shown on the Roku
' (DESIGN-CONNECT section 11). The verifier opens an answer sealed by
' SoulSync's own Python build_sealed_answer (the vector Android's
' DeviceCodeClientTest uses) with the session hash in place of
' code_hash and hands back the signed grant; DeviceCodeTask's pure
' halves (short code check, error envelope, dcOpen) against a
' stand-in task node.
'
' Run from the harness directory:
'   ./run.sh <channel>/source/connect/codecs.brs \
'            <channel>/source/player/nodeutil.brs \
'            <channel>/source/connect/x25519.brs \
'            <channel>/source/connect/chacha.brs \
'            <channel>/source/connect/hpke.brs \
'            <channel>/source/connect/ed25519.brs \
'            <channel>/source/connect/pairingcode.brs \
'            <channel>/source/connect/pairingmessages.brs \
'            <channel>/source/connect/iplabel.brs \
'            <channel>/source/connect/verifier.brs \
'            <channel>/components/tasks/DeviceCodeTask.brs \
'            <channel>/tests/test_devicecode.brs

function tdState() as object
    if m.td = invalid then m.td = { passed: 0, failed: 0 }
    return m.td
end function

sub tdCheck(name as string, cond as boolean)
    st = tdState()
    if cond
        st.passed = st.passed + 1
        print "PASS "; name
    else
        st.failed = st.failed + 1
        print "FAIL "; name
    end if
end sub

function tdSealed() as string
    return "V9tLNZ8jrl4Ubk4lEgVnBHIlBjSMFQwUdT0Mkz0E1CHvKDfWJM_ywmEpGZqh86VkTMyc6ueYQkZkiVNdtYoPGzWMATJSEhkGwIKPuoIO3oHVyEDWzLUzwI2Ifm63EXdsOljtCQgq3FnCr4bgj1pmklssY8E5Midg-crfGmD_a5a9M31IENSW8DWRAuayCPIcwRsLkdETClRK7uw1H17K1j3RrijQ06wCqBUF93hIW_nQ4BEFN9jdRBoDV63scO4tRk0uo7X9LPItCloBtaRb87TUxuG3Ut55tyyPFSH3QX5hviqM3ZOC96ndSR9B5TPxg2SxAVDJSmxDWhjMldlyHsJB_gIOuJ-4d7HpJ8RF-umBskVNLvKiHf4OSMjvCcrBwFJAQBh3BEL1N-XT0t2QtKVZGgL8hCYZUm9zeFVrMfhSwUSW4d6-K9QUU-_XYJxdSwQbLXxb5BpSYa1GR4DDfXO3ZcYfejC2u5K1EJkp3qD5YTLY_Y_DIXlCngIMwcOtUJ0GUVOp4yPklBdfsFA8iN4yqA4TT-VcEsyP0USNSSvJtYKXC9wTh0OyBjrkn3eb4g18HdA5wOngcqX_UhV0OkBdKTzJjnyIrUoc1xkzzd9l06_b0mq1f2hiLXSWC0F8HCIGTd3oLMkRiDnJChh6Pu7rqk3O3_vFMNROQ-qAPLwkrnhTHANkJujTp_9BcUhx0ki1vf5F7ZDrzQ_Ds-6ritmsycRlel82ovgoA39_FqBgdS0ObVi6QlHOifQ"
end function

function tdSessionHash() as string
    return "cdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcd"
end function

function tdPriv() as object
    return cxHexDecode("0707070707070707070707070707070707070707070707070707070707070707")
end function

sub main()
    print "== verifier opens a linked answer =="
    tdTestVerifier()
    print "== short code check =="
    tdTestShortCode()
    print "== error envelope =="
    tdTestEnvelope()
    print "== dcOpen =="
    tdTestOpen()
    st = tdState()
    print ""
    print "DEVICECODE TESTS: "; st.passed; " passed, "; st.failed; " failed"
    if st.failed = 0 then print "ALL PASS"
end sub

sub tdTestVerifier()
    bytes = verifyDecodeSealedBytes(tdSealed())
    tdCheck("sealed decodes", bytes <> invalid)
    a = verifySealedAnswer(tdPriv(), bytes, tdSessionHash())
    tdCheck("opens with the session hash", a.ok = true)
    if a.ok
        tdCheck("grant is the signed invite code", a.grant = "K7M9P2X4Q8RTW3ZA")
        tdCheck("fingerprint from the server key", a.fingerprint = "7ec6b624de80")
    end if
    wrong = verifySealedAnswer(tdPriv(), verifyDecodeSealedBytes(tdSealed()), "ab" + mid(tdSessionHash(), 3))
    tdCheck("another session hash does not open it", wrong.ok = false)
    other = cxHexDecode("0808080808080808080808080808080808080808080808080808080808080808")
    tdCheck("another device key does not open it", verifySealedAnswer(other, verifyDecodeSealedBytes(tdSealed()), tdSessionHash()).ok = false)
    p = { lookup_id: "a", code_hash: "b", server_pubkey: "c", cert_fingerprint: "d", addresses: ["https://x"], grant: 12 }
    tdCheck("a numeric grant fails the payload shape", vxPayloadShapesOk(p) = false)
    p.grant = "K7M9P2X4Q8RTW3ZA"
    tdCheck("a string grant passes the payload shape", vxPayloadShapesOk(p) = true)
    p.Delete("grant")
    tdCheck("no grant still passes (typed codes)", vxPayloadShapesOk(p) = true)
end sub

sub tdTestShortCode()
    tdCheck("plain code", dcCleanShortCode("K7M9P2") = "K7M9P2")
    tdCheck("dashed lowercase code", dcCleanShortCode("k7m-9p2") = "K7M9P2")
    tdCheck("five characters refused", dcCleanShortCode("K7M9P") = "")
    tdCheck("seven characters refused", dcCleanShortCode("K7M9P2X") = "")
    tdCheck("I is not in the alphabet", dcCleanShortCode("I7M9P2") = "")
    tdCheck("U is not in the alphabet", dcCleanShortCode("U7M9P2") = "")
    tdCheck("hex64 ok", dcIsHex64(tdSessionHash()))
    tdCheck("hex63 refused", not dcIsHex64(mid(tdSessionHash(), 2)))
    tdCheck("non-hex refused", not dcIsHex64("zz" + mid(tdSessionHash(), 3)))
end sub

sub tdTestEnvelope()
    e = dcEnvelope("{""error"":{""code"":""rate_limited"",""message"":""slow"",""retry_after_seconds"":30}}")
    tdCheck("rate limited with retry", e <> invalid and e.code = "rate_limited" and e.retry = 30)
    e = dcEnvelope("{""error"":{""code"":""rate_limited"",""message"":""slow""}}")
    tdCheck("rate limited without retry", e <> invalid and e.retry = -1)
    tdCheck("not an envelope", dcEnvelope("<html>") = invalid)
    tdCheck("error not an object", dcEnvelope("{""error"":""x""}") = invalid)
end sub

sub tdTestOpen()
    m.top = { userMessage: "", grant: "", answer: invalid, cancel: false }
    m.pendingEvent = ""
    dcOpen(tdPriv(), tdSealed(), tdSessionHash())
    tdCheck("approved", m.pendingEvent = "approved")
    tdCheck("grant normalized", m.top.grant = "K7M9P2X4Q8RTW3ZA")
    tdCheck("answer keeps no grant", m.top.answer <> invalid and not m.top.answer.DoesExist("grant"))
    tdCheck("answer has addresses", m.top.answer <> invalid and m.top.answer.addresses.Count() > 0)

    m.pendingEvent = ""
    dcOpen(tdPriv(), "", tdSessionHash())
    tdCheck("no sealed answer is a bad answer", m.pendingEvent = "bad_answer" and m.top.userMessage <> "")

    m.pendingEvent = ""
    dcOpen(cxHexDecode("0808080808080808080808080808080808080808080808080808080808080808"), tdSealed(), tdSessionHash())
    tdCheck("wrong key is a bad answer", m.pendingEvent = "bad_answer")
    m.top = invalid
end sub
