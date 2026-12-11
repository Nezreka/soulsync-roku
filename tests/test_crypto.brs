' test_crypto.brs — desktop-harness tests for the Connect crypto core
' (source/connect/: codecs, x25519, chacha, hpke).
'
' Run from the harness directory:
'   ./run.sh ~/workspace/soulsync-roku/source/connect/codecs.brs \
'            ~/workspace/soulsync-roku/source/player/nodeutil.brs \
'            ~/workspace/soulsync-roku/source/connect/x25519.brs \
'            ~/workspace/soulsync-roku/source/connect/chacha.brs \
'            ~/workspace/soulsync-roku/source/connect/hpke.brs \
'            ~/workspace/soulsync-roku/tests/test_crypto.brs
' All files share one scope; this file's main() is the entry point.
' Prints one PASS/FAIL line per case and a summary at the end.
'
' Coverage: RFC 4231 HMAC, RFC 7748 X25519 (iterated vector, first
' iteration in main(); the full 1000-iteration run lives in
' tcRunLongTests for patient runs), the X25519 derivations from
' spec/conformance-vectors.json (values hardcoded below with their
' field names — the JSON itself is the source), the 12-encoding
' small-order blocklist, non-canonical u handling, base64url padding
' edges, RFC 8439 Poly1305 and AEAD vectors, and the RFC 9180 A.2.1
' HPKE open from the conformance file. The full sealed_answer
' pipeline and Ed25519 are NOT covered here; they belong to the
' envelope/verifier work.

' ---------------------------------------------------------------------------
' Harness
' ---------------------------------------------------------------------------

function tcState() as object
    if m.tc = invalid then m.tc = { passed: 0, failed: 0 }
    return m.tc
end function

sub tcCheck(name as string, cond as boolean)
    st = tcState()
    if cond
        st.passed = st.passed + 1
        print "PASS "; name
    else
        st.failed = st.failed + 1
        print "FAIL "; name
    end if
end sub

sub tcCheckBytes(name as string, actual as object, expectedHex as string)
    if actual = invalid
        tcCheck(name + " (got invalid)", false)
        return
    end if
    got = cxHexEncode(actual)
    if got <> expectedHex
        print "  expected: "; expectedHex
        print "  got:      "; got
    end if
    tcCheck(name, got = expectedHex)
end sub

sub main()
    print "== codecs =="
    tcTestCodecs()
    print "== x25519 =="
    tcTestX25519()
    print "== chacha20-poly1305 =="
    tcTestAead()
    print "== hpke =="
    tcTestHpke()
    print "== ephemeral generator (smoke) =="
    tcTestGenerator()
    st = tcState()
    print ""
    print "CRYPTO TESTS: "; st.passed; " passed, "; st.failed; " failed"
    if st.failed = 0 then print "ALL PASS"
end sub

' The RFC 7748 1000-iteration vector, kept out of main() because a
' thousand interpreted scalar multiplications is a long run. Call by
' pointing the harness at a variant main, or temporarily from main().
sub tcRunLongTests()
    k = cxHexDecode("0900000000000000000000000000000000000000000000000000000000000000")
    u = cxCopyBytes(k)
    for i = 1 to 1000
        nextK = x25519ScalarMult(k, u)
        u = k
        k = nextK
    end for
    tcCheckBytes("x25519 rfc7748 iterated x1000", k, "684cf59ba83309552800ef566f2f4d3c1c3887c49360e3875f2eb94d99532c51")
end sub

' ---------------------------------------------------------------------------
' Codecs + native hash/HMAC plumbing
' ---------------------------------------------------------------------------

sub tcTestCodecs()
    ' Hex roundtrip and rejection.
    ba = cxHexDecode("00ff10ab")
    tcCheck("hex decode count", ba <> invalid and ba.Count() = 4)
    tcCheck("hex encode roundtrip", cxHexEncode(ba) = "00ff10ab")
    tcCheck("hex decode odd length rejected", cxHexDecode("abc") = invalid)
    tcCheck("hex decode bad char rejected", cxHexDecode("zz") = invalid)

    ' code_hash from spec/conformance-vectors.json (/code):
    ' SHA-256 of the pairing code as UTF-8.
    tcCheck("sha256 code_hash (conformance /code)", cxSha256HexOfAscii("K7M9P2X4Q8RTW3ZA") = "f6bae887878e96e428a1474ff1ce607b038e1a689dab35a7c72840b3fb610586")

    ' base64url against /identity: public_key_b64url <-> public_key_hex.
    pub = cxB64UrlDecode("3QNuq0xaDiXePh_47nJKh7X_PeXJQt3bcTy7PlYjapA")
    tcCheckBytes("base64url decode (conformance /identity)", pub, "dd036eab4c5a0e25de3e1ff8ee724a87b5ff3de5c942dddb713cbb3e56236a90")
    tcCheck("base64url encode (conformance /identity)", cxB64UrlEncode(pub) = "3QNuq0xaDiXePh_47nJKh7X_PeXJQt3bcTy7PlYjapA")
    tcCheck("base64url bad char rejected", cxB64UrlDecode("a*b") = invalid)

    ' Padding (L2): correctly padded input decodes exactly like the
    ' unpadded form, matching Java's URL decoder on the Android side.
    tcCheckBytes("base64url padded decode (=)", cxB64UrlDecode("3QNuq0xaDiXePh_47nJKh7X_PeXJQt3bcTy7PlYjapA="), "dd036eab4c5a0e25de3e1ff8ee724a87b5ff3de5c942dddb713cbb3e56236a90")
    tcCheckBytes("base64url padded decode (==)", cxB64UrlDecode("YQ=="), "61")
    ' A core length of 1 mod 4 is impossible, padded or not.
    tcCheck("base64url length 1 mod 4 rejected", cxB64UrlDecode("abcde") = invalid)
    tcCheck("base64url padded length 1 mod 4 rejected", cxB64UrlDecode("abcde=") = invalid)
    ' Padding must be exactly right when present.
    tcCheck("base64url short padding rejected", cxB64UrlDecode("YQ=") = invalid)
    tcCheck("base64url excess padding rejected", cxB64UrlDecode("YQ===") = invalid)
    tcCheck("base64url interior padding rejected", cxB64UrlDecode("Y=Q=") = invalid)

    ' lookup_id from /identity: SHA-256 of the raw public key bytes.
    tcCheck("sha256 lookup_id (conformance /identity)", cxSha256Hex(pub) = "ee767f6e8f8602fe277759e44a85cca92c1edcdfa62f789ac99a275b3c5234bd")

    ' HMAC-SHA256, RFC 4231 test cases 1 and 2.
    tcCheckBytes("hmac rfc4231 case 1", cxHmacSha256(cxFilledBytes(20, 11), cxBytesFromAscii("Hi There")), "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7")
    tcCheckBytes("hmac rfc4231 case 2", cxHmacSha256(cxBytesFromAscii("Jefe"), cxBytesFromAscii("what do ya want for nothing?")), "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843")

    ' Constant-time compare basics.
    tcCheck("constantTimeEquals equal", cxConstantTimeEquals(cxHexDecode("abcd"), cxHexDecode("abcd")))
    tcCheck("constantTimeEquals different", not cxConstantTimeEquals(cxHexDecode("abcd"), cxHexDecode("abce")))
    tcCheck("constantTimeEquals length", not cxConstantTimeEquals(cxHexDecode("abcd"), cxHexDecode("abcde0")))
end sub

' ---------------------------------------------------------------------------
' X25519
' ---------------------------------------------------------------------------

sub tcTestX25519()
    ' RFC 7748 section 5.2 iterated vector, first iteration:
    ' k = u = 09 || 00*31, one round of k = X25519(k, u).
    start = cxHexDecode("0900000000000000000000000000000000000000000000000000000000000000")
    tcCheckBytes("x25519 rfc7748 iterated x1", x25519ScalarMult(start, start), "422c8e7a6227d7bca1350b3e2bb7279f7897b87bb6854b783c60e80311ae3079")

    ' Conformance derivations (spec/conformance-vectors.json):
    ' /sealed_answer app_private_hex -> app_public_hex.
    appPriv = cxHexDecode("101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f")
    tcCheckBytes("x25519 app pubkey (conformance /sealed_answer)", x25519PublicFromPrivate(appPriv), "d89e3bad79437dbed9f843418304f460ff05c7fe81fe4a9577a804cb9367ff66")
    ' /hpke_rfc9180_a21 sk_rm_hex -> pk_rm_hex, sk_em_hex -> enc_hex.
    tcCheckBytes("x25519 pkRm (conformance /hpke_rfc9180_a21)", x25519PublicFromPrivate(cxHexDecode("8057991eef8f1f1af18f4a9491d16a1ce333f695d4db8e38da75975c4478e0fb")), "4310ee97d88cc1f088a5576c77ab0cf5c3ac797f3d95139c6c84b5429c59662a")
    tcCheckBytes("x25519 enc (conformance /hpke_rfc9180_a21)", x25519PublicFromPrivate(cxHexDecode("f4ec9b33b792c372c1d2c2063507b684ef925b8c75a42dbcbf57d63ccd381600")), "1afa08d3dec047a643885163f1180476fa7ddb54c6a8029ea33f95796bf2ac4a")

    ' Agreement symmetry with the conformance keys.
    sealPriv = cxHexDecode("404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f")
    lhs = x25519Agree(appPriv, x25519PublicFromPrivate(sealPriv))
    rhs = x25519Agree(sealPriv, cxHexDecode("d89e3bad79437dbed9f843418304f460ff05c7fe81fe4a9577a804cb9367ff66"))
    tcCheck("x25519 agreement symmetry", lhs <> invalid and rhs <> invalid and cxBytesEqual(lhs, rhs))

    ' Low-order points rejected (all-zero agreement), as on Android.
    tcCheck("x25519 low-order u=0 rejected", x25519Agree(appPriv, cxZeroBytes(32)) = invalid)
    uOne = cxZeroBytes(32)
    uOne.SetEntry(0, 1)
    tcCheck("x25519 low-order u=1 rejected", x25519Agree(appPriv, uOne) = invalid)

    ' The full known list of 12 small-order u encodings: the five
    ' canonical values (u = 0, order 2; u = 1 and u = p-1, order 4 on
    ' the curve and on the twist; the two order-8 values), the
    ' non-canonical p and p+1 encodings of 0 and 1, and the
    ' bit-255-set spelling of each canonical value (bit 255 is masked
    ' on decode, so those are the same five points). The list was
    ' derived by enumerating the rational small-order points on the
    ' curve and its twist, and every entry was cross-checked with a
    ' reference ladder to yield an all-zero agreement, so
    ' x25519Agree must reject all 12. (u = 0 and u = 1 also appear
    ' individually above.)
    smallOrder = [
        "0000000000000000000000000000000000000000000000000000000000000000",
        "0100000000000000000000000000000000000000000000000000000000000000",
        "e0eb7a7c3b41b8ae1656e3faf19fc46ada098deb9c32b1fd866205165f49b800",
        "5f9c95bca3508c24b1d0b1559c83ef5b04445cc4581c8e86d8224eddd09f1157",
        "ecffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f",
        "edffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f",
        "eeffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f",
        "0000000000000000000000000000000000000000000000000000000000000080",
        "0100000000000000000000000000000000000000000000000000000000000080",
        "e0eb7a7c3b41b8ae1656e3faf19fc46ada098deb9c32b1fd866205165f49b880",
        "5f9c95bca3508c24b1d0b1559c83ef5b04445cc4581c8e86d8224eddd09f11d7",
        "ecffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"
    ]
    for each uHex in smallOrder
        tcCheck("x25519 small-order rejected " + left(uHex, 16), x25519Agree(appPriv, cxHexDecode(uHex)) = invalid)
    end for

    ' Non-canonical u (expected outputs computed with a reference
    ' ladder and hardcoded): u = p is the same field element as
    ' u = 0 after decode, so the raw scalar multiplication is the
    ' all-zero result.
    tcCheckBytes("x25519 u=p is u=0", x25519ScalarMult(appPriv, cxHexDecode("edffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f")), "0000000000000000000000000000000000000000000000000000000000000000")
    ' Bit 255 of u is masked off on decode (RFC 7748 section 5): the
    ' base point with bit 255 set gives the same result as the base
    ' point itself — Alice's public key from RFC 7748 section 6.1.
    alicePriv = cxHexDecode("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a")
    uBitSet = cxZeroBytes(32)
    uBitSet.SetEntry(0, 9)
    uBitSet.SetEntry(31, 128)
    tcCheckBytes("x25519 u bit 255 masked", x25519ScalarMult(alicePriv, uBitSet), "8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a")
    ' A value above p reduces the same way: u = p + 9 is the base
    ' point again.
    tcCheckBytes("x25519 u=p+9 is base point", x25519ScalarMult(alicePriv, cxHexDecode("f6ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f")), "8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a")

    ' Length validation (L3): non-32-byte inputs return invalid,
    ' matching the Android side throwing on them.
    tcCheck("x25519 short scalar rejected", x25519ScalarMult(cxZeroBytes(31), start) = invalid)
    tcCheck("x25519 short u rejected", x25519ScalarMult(start, cxZeroBytes(31)) = invalid)
    tcCheck("x25519 long u rejected", x25519ScalarMult(start, cxZeroBytes(33)) = invalid)
    tcCheck("x25519 short private rejected", x25519PublicFromPrivate(cxZeroBytes(16)) = invalid)
end sub

' ---------------------------------------------------------------------------
' ChaCha20-Poly1305
' ---------------------------------------------------------------------------

sub tcTestAead()
    ' Poly1305 one-time auth, RFC 8439 section 2.5.2.
    polyKey = cxHexDecode("85d6be7857556d337f4452fe42d506a80103808afb0db2fd4abff6af4149f51b")
    tcCheckBytes("poly1305 rfc8439 2.5.2", poly1305Mac(polyKey, cxBytesFromAscii("Cryptographic Forum Research Group")), "a8061dc1305136c6c22b8baf0c0127a9")

    ' AEAD, RFC 8439 section A.5.
    key = cxHexDecode("808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f")
    nonce = cxHexDecode("070000004041424344454647")
    aad = cxHexDecode("50515253c0c1c2c3c4c5c6c7")
    plaintext = cxBytesFromAscii("Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it.")
    expected = "d31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d63dbea45e8ca9671282fafb69da92728b1a71de0a9e060b2905d6a5b67ecd3b3692ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc3ff4def08e4b7a9de576d26586cec64b61161ae10b594f09e26a7e902ecbd0600691"
    sealed = chachaPolySeal(key, nonce, aad, plaintext)
    tcCheckBytes("aead rfc8439 A.5 seal", sealed, expected)
    opened = chachaPolyOpen(key, nonce, aad, sealed)
    tcCheck("aead rfc8439 A.5 open roundtrip", opened <> invalid and cxBytesEqual(opened, plaintext))

    ' A flipped tag byte must fail.
    tampered = cxCopyBytes(sealed)
    last = tampered.Count() - 1
    tampered.SetEntry(last, cxXor8(tampered.GetEntry(last), 128))
    tcCheck("aead tampered tag rejected", chachaPolyOpen(key, nonce, aad, tampered) = invalid)
end sub

' ---------------------------------------------------------------------------
' HPKE
' ---------------------------------------------------------------------------

sub tcTestHpke()
    ' Info construction, from /sealed_answer hpke_info_hex:
    ' "soulsync-connect-hpke-info-v1\n" + code_hash.
    info = hpkeBuildInfo("f6bae887878e96e428a1474ff1ce607b038e1a689dab35a7c72840b3fb610586")
    tcCheckBytes("hpke info (conformance /sealed_answer)", info, "736f756c73796e632d636f6e6e6563742d68706b652d696e666f2d76310a66366261653838373837386539366534323861313437346666316365363037623033386531613638396461623335613763373238343062336662363130353836")

    ' RFC 9180 A.2.1 (the Connect suite), from /hpke_rfc9180_a21:
    ' open enc || ciphertext with sk_rm, info, aad "Count-0".
    skRm = cxHexDecode("8057991eef8f1f1af18f4a9491d16a1ce333f695d4db8e38da75975c4478e0fb")
    sealed = cxHexDecode("1afa08d3dec047a643885163f1180476fa7ddb54c6a8029ea33f95796bf2ac4a" + "1c5250d8034ec2b784ba2cfd69dbdb8af406cfe3ff938e131f0def8c8b60b4db21993c62ce81883d2dd1b51a28")
    infoA21 = cxHexDecode("4f6465206f6e2061204772656369616e2055726e")
    pt = hpkeOpen(skRm, sealed, infoA21, cxBytesFromAscii("Count-0"))
    tcCheck("hpke rfc9180 A.2.1 open", pt <> invalid and cxBytesToAscii(pt) = "Beauty is truth, truth beauty")
    ' Same vector with the wrong AAD must fail (tag mismatch).
    tcCheck("hpke rfc9180 A.2.1 wrong aad rejected", hpkeOpen(skRm, sealed, infoA21, cxBytesFromAscii("Count-1")) = invalid)
    ' A small-order enc (here u = 0 in place of the real enc) must
    ' fail at the HPKE layer: the agreement inside hpkeOpen comes
    ' back invalid before any AEAD work happens.
    badSealed = cxConcat2(cxZeroBytes(32), cxSliceBytes(sealed, 32, sealed.Count() - 32))
    tcCheck("hpke small-order enc rejected", hpkeOpen(skRm, badSealed, infoA21, cxBytesFromAscii("Count-0")) = invalid)
    ' Truncated input must fail cleanly.
    tcCheck("hpke short input rejected", hpkeOpen(skRm, cxZeroBytes(40), infoA21, cxNewByteArray()) = invalid)
end sub

' ---------------------------------------------------------------------------
' Ephemeral generator smoke test (no vectors — shape only; see the
' entropy limitation comment in hpke.brs)
' ---------------------------------------------------------------------------

sub tcTestGenerator()
    kp1 = hpkeGenerateEphemeralKeyPair()
    kp2 = hpkeGenerateEphemeralKeyPair()
    tcCheck("generator private key length", kp1.privateKey.Count() = 32)
    tcCheck("generator public matches private", cxBytesEqual(kp1.publicKey, x25519PublicFromPrivate(kp1.privateKey)))
    tcCheck("generator generations differ", not cxBytesEqual(kp1.privateKey, kp2.privateKey))
end sub
