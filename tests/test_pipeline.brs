' test_pipeline.brs — desktop-harness tests for the Connect
' client layer (source/connect/: pairingcode, iplabel, verifier)
' on top of the crypto core. This is Stage 5 of the test plan in
' docs/connect-crypto-spike.md (plus the Stage 6 DNS labels and
' pairing-code checks): the FULL conformance sealed_answer
' pipeline, end to end through verifier.brs.
'
' Run from the harness directory:
'   ./run.sh ~/workspace/soulsync-roku/source/connect/codecs.brs \
'            ~/workspace/soulsync-roku/source/player/nodeutil.brs \
'            ~/workspace/soulsync-roku/source/connect/x25519.brs \
'            ~/workspace/soulsync-roku/source/connect/chacha.brs \
'            ~/workspace/soulsync-roku/source/connect/hpke.brs \
'            ~/workspace/soulsync-roku/source/connect/ed25519.brs \
'            ~/workspace/soulsync-roku/source/connect/pairingcode.brs \
'            ~/workspace/soulsync-roku/source/connect/iplabel.brs \
'            ~/workspace/soulsync-roku/source/connect/verifier.brs \
'            ~/workspace/soulsync-roku/source/connect/vault.brs \
'            ~/workspace/soulsync-roku/tests/test_pipeline.brs
' All files share one scope; this file's main() is the entry point.
'
' The vector answer is fed DIRECTLY to verifySealedAnswer: the
' desktop harness has no roUrlTransfer, so RendezvousTask (the
' network half) is not exercised here — the verifier is.
'
' Negative mutations (c), (d), (e) are sealed answers built
' offline with the vector's own keys, exactly as the Android
' RendezvousAnswerVerifierTest builds them with BouncyCastle
' (re-signed payloads, re-sealed with seal_ephemeral_private_hex;
' the offline builder first reproduced the published sealed_hex
' byte-for-byte from the opened plaintext, proving the builder
' matches the vector's seal):
'   (a) wrong requested code_hash -> HPKE info binding fails
'   (b) last ciphertext byte XOR 0x80 -> AEAD fails
'   (c) payload lookup_id = 00..00 (cross-server replay)
'   (d) payload code_hash = hash of A2B3C4D5E6F7G8H9 (cross-code)
'   (e) signature byte 0 XOR 0xFF (invalid Ed25519 signature)
' Each must fail at the stage named in the test.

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
    print "== pairing code =="
    tpTestPairingCode()
    print "== dns labels =="
    tpTestDnsLabels()
    print "== sealed answer pipeline =="
    tpTestPipeline()
    st = tpState()
    print ""
    print "PIPELINE TESTS: "; st.passed; " passed, "; st.failed; " failed"
    if st.failed = 0 then print "ALL PASS"
end sub

sub tpTestPairingCode()
    r = pcParse("K7M9P2X4Q8RTW3ZA")
    tpCheck("code parses", r.ok)
    tpCheck("code normalized", r.code = "K7M9P2X4Q8RTW3ZA")
    tpCheck("code_hash (conformance /code)", r.code_hash = "f6bae887878e96e428a1474ff1ce607b038e1a689dab35a7c72840b3fb610586")

    messy = pcParse("  k7m9-p2x4 q8rt w3za ")
    tpCheck("code parses with dashes/spaces/lowercase", messy.ok and messy.code = "K7M9P2X4Q8RTW3ZA" and messy.code_hash = r.code_hash)

    short = pcParse("K7M9P2X4Q8RTW3Z")
    tpCheck("short code -> bad_length", not short.ok and short.reason = "bad_length")

    badChar = pcParse("K7M9P2X4Q8RTW3ZI")
    tpCheck("letter I -> bad_character", not badChar.ok and badChar.reason = "bad_character")

    empty = pcParse("")
    tpCheck("empty code -> bad_length", not empty.ok and empty.reason = "bad_length")
end sub

sub tpTestDnsLabels()
    tpCheck("ipv4 encode 192.168.1.50", iplEncodeIp("192.168.1.50") = "192-168-1-50")
    tpCheck("ipv4 encode 203.0.113.7", iplEncodeIp("203.0.113.7") = "203-0-113-7")
    tpCheck("ipv4 encode 0.0.0.0", iplEncodeIp("0.0.0.0") = "0-0-0-0")
    tpCheck("ipv6 encode 2001:db8::1", iplEncodeIp("2001:db8::1") = "20010db8000000000000000000000001")
    tpCheck("ipv6 encode ::1", iplEncodeIp("::1") = "00000000000000000000000000000001")
    tpCheck("ipv6 encode fe80::a634:d9ff:fe07:c5a8", iplEncodeIp("fe80::a634:d9ff:fe07:c5a8") = "fe80000000000000a634d9fffe07c5a8")

    d = iplDecodeLabel("192-168-1-50")
    tpCheck("ipv4 label decode", d <> invalid and d.ip = "192.168.1.50" and not d.is_ipv6)
    d6 = iplDecodeLabel("20010db8000000000000000000000001")
    tpCheck("ipv6 label decode", d6 <> invalid and d6.is_ipv6 and d6.ip = "20010db8000000000000000000000001")

    bad = ["192-168-01-50", "192-168-1-256", "192-168-1", "192.168.1.50", "20010DB8000000000000000000000001", "gggggggggggggggggggggggggggggggg", "", "1-2-3-4-5"]
    for each label in bad
        tpCheck("malformed label rejected: '" + label + "'", iplDecodeLabel(label) = invalid)
    end for

    lookupId = "ee767f6e8f8602fe277759e44a85cca92c1edcdfa62f789ac99a275b3c5234bd"
    dnsId = iplDnsIdFromLookupId(lookupId)
    tpCheck("dns_id is first 32 of lookup_id", dnsId = "ee767f6e8f8602fe277759e44a85cca9")
    host = iplBuildHostname("192.168.1.50", dnsId, false)
    tpCheck("build hostname", host = "192-168-1-50.ee767f6e8f8602fe277759e44a85cca9.connect.ssync.net")
    tpCheck("wildcard hostname", iplBuildWildcardHostname(dnsId, false) = "*.ee767f6e8f8602fe277759e44a85cca9.connect.ssync.net")
    parsed = iplParseHostname(host)
    tpCheck("parse hostname roundtrip", parsed <> invalid and parsed.ip = "192.168.1.50" and parsed.dns_id = dnsId and not parsed.staging)
    parsedStaging = iplParseHostname("203-0-113-7." + dnsId + ".staging.connect.ssync.net")
    tpCheck("parse staging hostname", parsedStaging <> invalid and parsedStaging.staging and parsedStaging.ip = "203.0.113.7")
    tpCheck("foreign hostname rejected", iplParseHostname("192-168-1-50." + dnsId + ".example.com") = invalid)
end sub

sub tpTestPipeline()
    codeHash = "f6bae887878e96e428a1474ff1ce607b038e1a689dab35a7c72840b3fb610586"
    appPriv = cxHexDecode("101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f")
    sealedBytes = cxHexDecode(tpSealedHex())

    infoHex = cxHexEncode(hpkeBuildInfo(codeHash))
    tpCheck("hpke info bytes (conformance /sealed_answer)", infoHex = "736f756c73796e632d636f6e6e6563742d68706b652d696e666f2d76310a66366261653838373837386539366534323861313437346666316365363037623033386531613638396461623335613763373238343062336662363130353836")

    pubHex = cxHexEncode(x25519PublicFromPrivate(appPriv))
    tpCheck("app public key from private (conformance)", pubHex = "d89e3bad79437dbed9f843418304f460ff05c7fe81fe4a9577a804cb9367ff66")

    ' The relay may send the sealed answer hex- or base64url-
    ' encoded; both spellings must decode to the same bytes.
    rt = verifyDecodeSealedBytes(tpSealedHex())
    tpCheck("sealed decode (hex spelling)", rt <> invalid and cxBytesEqual(rt, sealedBytes))
    rt2 = verifyDecodeSealedBytes(cxB64UrlEncode(sealedBytes))
    tpCheck("sealed decode (base64url spelling)", rt2 <> invalid and cxBytesEqual(rt2, sealedBytes))

    ans = verifySealedAnswer(appPriv, sealedBytes, codeHash)
    tpCheck("positive: answer verifies", ans.ok)
    if ans.ok
        tpCheck("positive: lookup_id", ans.lookup_id = "ee767f6e8f8602fe277759e44a85cca92c1edcdfa62f789ac99a275b3c5234bd")
        tpCheck("positive: dns_id", ans.dns_id = "ee767f6e8f8602fe277759e44a85cca9")
        tpCheck("positive: fingerprint", ans.fingerprint = "ee767f6e8f86")
        tpCheck("positive: formatted fingerprint", ans.formatted_fingerprint = "EE76-7F6E-8F86")
        tpCheck("positive: cert_fingerprint", ans.cert_fingerprint = "abababababababababababababababababababababababababababababababab")
        tpCheck("positive: server_pubkey b64url", ans.server_pubkey = "3QNuq0xaDiXePh_47nJKh7X_PeXJQt3bcTy7PlYjapA")
        tpCheck("positive: server_pubkey hex", ans.server_pubkey_hex = "dd036eab4c5a0e25de3e1ff8ee724a87b5ff3de5c942dddb713cbb3e56236a90")
        tpCheck("positive: address count", ans.addresses.Count() = 3)
        if ans.addresses.Count() = 3
            tpCheck("positive: address[0]", ans.addresses[0] = "https://203-0-113-7.ee767f6e8f8602fe277759e44a85cca92c1edcdfa62f789ac99a275b3c5234bd.connect.ssync.net")
            tpCheck("positive: address[1]", ans.addresses[1] = "https://192-168-1-50.ee767f6e8f8602fe277759e44a85cca92c1edcdfa62f789ac99a275b3c5234bd.connect.ssync.net")
            tpCheck("positive: address[2]", ans.addresses[2] = "http://192.168.1.50:8008")
        end if
    end if

    badInfo = verifySealedAnswer(appPriv, sealedBytes, "0000000000000000000000000000000000000000000000000000000000000000")
    tpCheck("negative (a) wrong code_hash -> unseal_failed", not badInfo.ok and badInfo.reason = "unseal_failed")

    tampered = cxCopyBytes(sealedBytes)
    lastIdx = tampered.Count() - 1
    tampered.SetEntry(lastIdx, cxXor8(tampered.GetEntry(lastIdx), 128))
    tamp = verifySealedAnswer(appPriv, tampered, codeHash)
    tpCheck("negative (b) tampered ciphertext -> unseal_failed", not tamp.ok and tamp.reason = "unseal_failed")

    crossServer = verifySealedAnswer(appPriv, cxHexDecode(tpMutCrossServerHex()), codeHash)
    tpCheck("negative (c) cross-server replay -> lookup_id_mismatch", not crossServer.ok and crossServer.reason = "lookup_id_mismatch")

    crossCode = verifySealedAnswer(appPriv, cxHexDecode(tpMutCrossCodeHex()), codeHash)
    tpCheck("negative (d) cross-code replay -> code_hash_mismatch", not crossCode.ok and crossCode.reason = "code_hash_mismatch")

    badSig = verifySealedAnswer(appPriv, cxHexDecode(tpMutBadSigHex()), codeHash)
    tpCheck("negative (e) corrupted signature -> bad_signature", not badSig.ok and badSig.reason = "bad_signature")

    badReq = verifySealedAnswer(appPriv, sealedBytes, "xyz")
    tpCheck("malformed requested code_hash -> bad_code_hash", not badReq.ok and badReq.reason = "bad_code_hash")

    shortSealed = verifySealedAnswer(appPriv, cxHexDecode("00112233"), codeHash)
    tpCheck("truncated sealed answer -> unseal_failed", not shortSealed.ok and shortSealed.reason = "unseal_failed")
end sub



function tpSealedHex() as string
    out = ""
    out = out + "79a631eede1bf9c98f12032cdeadd0e7a079398fc786b88cc846ec89af85a51a07eb4419c2827b51cdcb705b4e6cebe7"
    out = out + "06180b40d171d23e8162c2f85aaf39d1aa2efc54081d4105b1bfd72fdc61bbb3b3e2f9b9445fc92600ffd1a508ed7dfc"
    out = out + "527db6f32b6537e94045f42b52563a6bb72d54687483a3b101ce081d484528b647192a7974049034de7437a91d318423"
    out = out + "1b808dcfba4d0d86d91fd182d59660bd0c1f37d9aa587e872d849596f5d867cea1479657d3399c7158b5cc9263ebe72f"
    out = out + "14f8080bad381f74d8f502aeb45ef75f57e4f1d772a3cb1f4162919c4930c81d2db482abc6a1f4b7c267015897964434"
    out = out + "1b1f573b2df5e5ee9f8c536d58fd0082ba6ed01b13e9f589626e441c2d77f5b58611d22c9896acd86f4716d4316a6319"
    out = out + "e7dd16f1f5f2c09b8df075e8cbd0ee61be9821dadd1e0882635e288441c2b42ecd766f9d8777bb51fe9272239533566f"
    out = out + "128bc107263801a33e91ffd8597d3667aacf2831ddad8aea83b9a0ff912c11861a00985990f0dca4b00ade34a790a6b1"
    out = out + "7bb8d8252e2f036864c0bdef76f529b5d0169f98a4203f6b5f2fe360254fc26fcd7a26dce9dcf1a163324ff926c49801"
    out = out + "1677dbbd631fb8177a95145398fb65b8fb8e5f27f3811f941c4c8d3dbf07215d0b59fe6f640b2629f74712267e172179"
    out = out + "9d90405133eb3050398046f6eaeebca87fa63d8334b44110c952144466108be72bdcb50e869e18d442ae76f9b1dfc9d4"
    out = out + "12bfcc7e401c208c43812a2b91809cf372e8b414ecd112a86b1fb2e07a559b93e8c706399271dc6b78b9616346c823fe"
    out = out + "41288a12c6ebb24cd46c2c38aa65dee56e27205abbcdd0274b7b9244ada896e205cf69393b00c3b12e50a80250b4a5fd"
    out = out + "2afc1b15a2d6c3a769d700643b447febac80983e4a8b6bfa45f2d4dd063d9bc02079438dff9ebcdfef581ce2bc9d9d3a"
    out = out + "6baa9812c3b4f7d6b9edff4f9990165fb2a7c96e92508aef2c84f2f0dfce0079a6d0c79530c0d98fbcd18d38675dc7eb"
    out = out + "b356603728b8864433e32f9ad15597df334696d6502b37a6b66145444816f86118573b"
    return out
end function

function tpMutCrossServerHex() as string
    out = ""
    out = out + "79a631eede1bf9c98f12032cdeadd0e7a079398fc786b88cc846ec89af85a51a07eb4419c2827b51cdcb705b4e6cebe7"
    out = out + "06180b40d171d23e8162c2f85aaf39d1aa2efc54081d4105b1bfd72fdc61bbb3b3e2f9b9445fc92600ffd1a508ed7dfc"
    out = out + "527db6f32b6537e94045f42b52563a6bb72d54687483a3b101ce081d484528b647192a7974049034de7437a91d318423"
    out = out + "1b808dcfba4d0d86d91fd182d59660bd0c1f37d9aa587e872d849596f5d867cea1479657d3399c7158b5cc9263ebe72f"
    out = out + "14f8080bad381f74d8f502aeb45ef75f57e4f1d772a3cb1f4162919c4930c81d2db482abc6a1f4b7c267015897964434"
    out = out + "1b1f573b2df5e5ee9f8c536d58fd0082ba6ed01b13e9f589626e441c2d77f5b58611d22c9896acd86f4716d4316a6319"
    out = out + "e7dd16f1f5f2c09b8df075e8cbd0ee61be9821dadd1e0882635e288441c2b42ecd766f9d8777bb51fe9272239533566f"
    out = out + "128bc107263801a33e91ffd8597d3667aacf2831ddad8aea83b9a0ff912c11861a00985990f0dca4b00ade34a790a6b1"
    out = out + "7bb8d8252e2f036864c0bdef76f529b5d0169f98a4203f6b5f2fe360254fc26fcd7a26dce9dcf1a163324ff926c49801"
    out = out + "1677dbbd631fb8177a95145398fb65b8fb8e5f27f3811f941c4c8d3dbf07215d0b59fe6f640b2629f74712267e172179"
    out = out + "9d90405133eb3050398046f6eaeebca87fa63d8334b441459c5512433016deef7dd4b30e84c84dd645a971fcb88acdd0"
    out = out + "43b7c92d134d298e10807f7fc2d4caa274eae213e4d843fb6216e3e27d50c990bbc2043a9623886b78b9616346c823fe"
    out = out + "41288a12c6ebb24cd46c2c38aa65dee56e27205abbcdd0274b7b9244ada896e205cf69393b00c3b12e50a80250b4a5fd"
    out = out + "2afc1b15a2d6c3a769d700643b447febac80983e4a8b6bfa45f2d4f81c4daaf8195b4ab4d4b2bcd8c40a07c285b09c34"
    out = out + "6f86f962a2b98bcd82dd874ea5d14d76bd979741a263d2de42b4f78985db3e7b96d6aa873f81a3bbfafa9a1b4e4fb08d"
    out = out + "9b573f070f89b13d37d11a86fd16e9dc054696739729838cd20586028fc3b93c4c1694"
    return out
end function

function tpMutCrossCodeHex() as string
    out = ""
    out = out + "79a631eede1bf9c98f12032cdeadd0e7a079398fc786b88cc846ec89af85a51a07eb4419c2827b51cdcb705b4e6cebe7"
    out = out + "06180b40d171d23e8162c2f85aaf39d1aa2efc54081d4105b1bfd72fdc61bbb3b3e2f9b9445fc92600ffd1a508ed7dfc"
    out = out + "527db6f32b6537e94045f42b52563a6bb72d54687483a3b101ce081d484528b647192a7974049034de7437a91d318423"
    out = out + "1b808dcfba4d0d86d91fd182d59660bd0c1f37d9aa587e872d849596f5d867cea1479657d3399c7158b5cc9263ebe72f"
    out = out + "14f8080bad381f74d8f502aeb45ef75f57e4f1d772a3cb1f4162919c4930c81d2db482abc6a1f4b7c267015897964434"
    out = out + "1b1f573b2df5e5ee9f8c536d58fd0082ba6ed01b13e9f589626e441c2d77f5b58611d22c9896acd86f4716d4316a6319"
    out = out + "e7dd16f1f5f2c09b8df075e8cbd0ee61be9821dadd1e0882635e288441c2b42ecd766f9d8777bb51fe9272239533566f"
    out = out + "128bc107263801a33e91ffd8597d3667aacf2831ddad8aea83b9a0ff912c11861a00985990f0dca4b00ade34a790a6b1"
    out = out + "7bb8d8252e2f036864c0bdbb24a271b48b1dcec2f5793f335d7eb6332d1bc63fc82f788eeb86a7a566361cf171ceca05"
    out = out + "1123d6e5361db8137dc516059fac6feffcde0d77f48248c71f408e3dbf07215d0b59fe6f640b2629f74712267e172179"
    out = out + "9d90405133eb3050398046f6eaeebca87fa63d8334b44110c952144466108be72bdcb50e869e18d442ae76f9b1dfc9d4"
    out = out + "12bfcc7e401c208c43812a2b91809cf372e8b414ecd112a86b1fb2e07a559b93e8c706399271dc6b78b9616346c823fe"
    out = out + "41288a12c6ebb24cd46c2c38aa65dee56e27205abbcdd0274b7b9244ada896e205cf69393b00c3b12e50a80250b4a5fd"
    out = out + "2afc1b15a2d6c3a769d700643b447febac80983e4a8b6bfa45f2d4c93c6f9fd12e7e7498e59c87de9c2667d681b08138"
    out = out + "089bf96ab5b1ebcd8fc6d27a8de42776a4aacb518d2cf1cf5ca8e4c7b49a0d488eabc0950084c598a4f4ff2a086fed8d"
    out = out + "9570215300befb7239eb329fe54089df234696c5c7569312c551792dab930da6f629d6"
    return out
end function

function tpMutBadSigHex() as string
    out = ""
    out = out + "79a631eede1bf9c98f12032cdeadd0e7a079398fc786b88cc846ec89af85a51a07eb4419c2827b51cdcb705b4e6cebe7"
    out = out + "06180b40d171d23e8162c2f85aaf39d1aa2efc54081d4105b1bfd72fdc61bbb3b3e2f9b9445fc92600ffd1a508ed7dfc"
    out = out + "527db6f32b6537e94045f42b52563a6bb72d54687483a3b101ce081d484528b647192a7974049034de7437a91d318423"
    out = out + "1b808dcfba4d0d86d91fd182d59660bd0c1f37d9aa587e872d849596f5d867cea1479657d3399c7158b5cc9263ebe72f"
    out = out + "14f8080bad381f74d8f502aeb45ef75f57e4f1d772a3cb1f4162919c4930c81d2db482abc6a1f4b7c267015897964434"
    out = out + "1b1f573b2df5e5ee9f8c536d58fd0082ba6ed01b13e9f589626e441c2d77f5b58611d22c9896acd86f4716d4316a6319"
    out = out + "e7dd16f1f5f2c09b8df075e8cbd0ee61be9821dadd1e0882635e288441c2b42ecd766f9d8777bb51fe9272239533566f"
    out = out + "128bc107263801a33e91ffd8597d3667aacf2831ddad8aea83b9a0ff912c11861a00985990f0dca4b00ade34a790a6b1"
    out = out + "7bb8d8252e2f036864c0bdef76f529b5d0169f98a4203f6b5f2fe360254fc26fcd7a26dce9dcf1a163324ff926c49801"
    out = out + "1677dbbd631fb8177a95145398fb65b8fb8e5f27f3811f941c4c8d3dbf07215d0b59fe6f640b2629f74712267e172179"
    out = out + "9d90405133eb3050398046f6eaeebca87fa63d8334b44110c952144466108be72bdcb50e869e18d442ae76f9b1dfc9d4"
    out = out + "12bfcc7e401c208c43812a2b91809cf372e8b414ecd112a86b1fb2e07a559b93e8c706399271dc6b78b9616346c823fe"
    out = out + "41288a12c6ebb24cd46c2c38aa65dee56e27205abbcdd0274b7b9244ada896e205cf69393b00c3b12e50a80250b4a5fd"
    out = out + "2afc1b15a2d6c3a769d700643b447febac80983e4a8b6bfa45f2d4c33c3d9bc02079438dff9ebcdfef581ce2bc9d9d3a"
    out = out + "6baa9812c3b4f7d6b9edff4f9990165fb2a7c96e92508aef2c84f2f0dfce0079a6d0c79530c0d98fbcd18d38675dc7eb"
    out = out + "b356603728b8864433e32f9ad15597df334696cce3e9530335078917796122f131ade5"
    return out
end function
