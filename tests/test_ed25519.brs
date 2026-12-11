' test_ed25519.brs — RFC 8032 vector tests for ed25519.brs.
'
' Run on desktop from the harness directory, with the Connect sources
' the verifier depends on (codecs for cx*, x25519 for the shared fe*
' field library):
'
'   ./run.sh ~/workspace/soulsync-roku/source/connect/codecs.brs \
'            ~/workspace/soulsync-roku/source/player/nodeutil.brs \
'            ~/workspace/soulsync-roku/source/connect/x25519.brs \
'            ~/workspace/soulsync-roku/source/connect/ed25519.brs \
'            ~/workspace/soulsync-roku/tests/test_ed25519.brs
'
' SHA-512 comes through edSha512Bytes (see ed25519.brs header): native
' roEVPDigest on device, the harness NewRoEVPDigest shim on desktop.
'
' Cases: the first three official RFC 8032 section 7.1 vectors must
' verify, plus the RFC's 1023-byte vector (labeled TEST 1024 in the
' RFC); every negative must be rejected — a flipped signature byte,
' a flipped message byte, the wrong public key, non-canonical S
' (S + L, and S = L exactly), small-order public keys (identity and
' an order-8 point), mirroring the negative cases BouncyCastle's
' verifier is expected to catch (spike report stage 4).
'
' The forgery block below is the sharp end: signatures with S = 0
' whose verification equation [S]B = R + [k]A HOLDS EXACTLY for a
' small-order A (identity, order 2, order 4, and both order-8
' encodings under both sign bits). Each was computed with a Python
' Ed25519 model and confirmed to verify under a cofactorless
' verifier with the A small-order screen (edCheckPointFullVar)
' removed — so if that screen ever regresses, these go green and
' the suite goes red. The decode block pairs plausible signatures
' with R/A encodings that must fail point decoding or the
' canonical-y screens, not the equation.

function edTestHex(s as string) as object
    return cxHexDecode(s)
end function

sub edTestExpect(name as string, got as boolean, want as boolean, counts as object)
    if got = want
        print "PASS: " + name
        counts.pass = counts.pass + 1
    else
        print "FAIL: " + name + " (expected " + formatBool(want) + ", got " + formatBool(got) + ")"
        counts.fail = counts.fail + 1
    end if
end sub

function formatBool(b as boolean) as string
    if b then return "true"
    return "false"
end function

' Copy of a byte array with the lowest bit of byte idx flipped,
' arithmetically (BrightScript has no xor operator).
function edTestFlipLowBit(src as object, idx as integer) as object
    out = cxCopyBytes(src)
    b = out.GetEntry(idx)
    if (b mod 2) = 0
        out.SetEntry(idx, b + 1)
    else
        out.SetEntry(idx, b - 1)
    end if
    return out
end function

' sBytes + L as 32 little-endian bytes (the non-canonical S case).
function edTestAddL(sBytes as object) as object
    lBytes = edTestHex("edd3f55c1a631258d69cf7a2def9de1400000000000000000000000000000010")
    out = cxNewByteArray()
    carry = 0
    for i = 0 to 31
        v = sBytes.GetEntry(i) + lBytes.GetEntry(i) + carry
        out.Push(v mod 256)
        carry = v \ 256
    end for
    return out
end function

' Signature bytes from an R encoding (hex) and raw S bytes.
function edTestSig(rHex as string, sBytes as object) as object
    return cxConcat2(edTestHex(rHex), sBytes)
end function

' The 1023-byte message of the RFC 8032 section 7.1 long vector
' (labeled TEST 1024 in the RFC), assembled line by line from the
' RFC's published hex dump. The values were verified in Python
' before being hardcoded here: the public key derived from the
' RFC's secret key matches, the signature verifies, and a
' deterministic re-sign reproduces the signature byte for byte.
function edTestLongMessage() as object
    lines = [
        "08b8b2b733424243760fe426a4b54908", "632110a66c2f6591eabd3345e3e4eb98",
        "fa6e264bf09efe12ee50f8f54e9f77b1", "e355f6c50544e23fb1433ddf73be84d8",
        "79de7c0046dc4996d9e773f4bc9efe57", "38829adb26c81b37c93a1b270b20329d",
        "658675fc6ea534e0810a4432826bf58c", "941efb65d57a338bbd2e26640f89ffbc",
        "1a858efcb8550ee3a5e1998bd177e93a", "7363c344fe6b199ee5d02e82d522c4fe",
        "ba15452f80288a821a579116ec6dad2b", "3b310da903401aa62100ab5d1a36553e",
        "06203b33890cc9b832f79ef80560ccb9", "a39ce767967ed628c6ad573cb116dbef",
        "efd75499da96bd68a8a97b928a8bbc10", "3b6621fcde2beca1231d206be6cd9ec7",
        "aff6f6c94fcd7204ed3455c68c83f4a4", "1da4af2b74ef5c53f1d8ac70bdcb7ed1",
        "85ce81bd84359d44254d95629e9855a9", "4a7c1958d1f8ada5d0532ed8a5aa3fb2",
        "d17ba70eb6248e594e1a2297acbbb39d", "502f1a8c6eb6f1ce22b3de1a1f40cc24",
        "554119a831a9aad6079cad88425de6bd", "e1a9187ebb6092cf67bf2b13fd65f270",
        "88d78b7e883c8759d2c4f5c65adb7553", "878ad575f9fad878e80a0c9ba63bcbcc",
        "2732e69485bbc9c90bfbd62481d9089b", "eccf80cfe2df16a2cf65bd92dd597b07",
        "07e0917af48bbb75fed413d238f5555a", "7a569d80c3414a8d0859dc65a46128ba",
        "b27af87a71314f318c782b23ebfe808b", "82b0ce26401d2e22f04d83d1255dc51a",
        "ddd3b75a2b1ae0784504df543af8969b", "e3ea7082ff7fc9888c144da2af58429e",
        "c96031dbcad3dad9af0dcbaaaf268cb8", "fcffead94f3c7ca495e056a9b47acdb7",
        "51fb73e666c6c655ade8297297d07ad1", "ba5e43f1bca32301651339e22904cc8c",
        "42f58c30c04aafdb038dda0847dd988d", "cda6f3bfd15c4b4c4525004aa06eeff8",
        "ca61783aacec57fb3d1f92b0fe2fd1a8", "5f6724517b65e614ad6808d6f6ee34df",
        "f7310fdc82aebfd904b01e1dc54b2927", "094b2db68d6f903b68401adebf5a7e08",
        "d78ff4ef5d63653a65040cf9bfd4aca7", "984a74d37145986780fc0b16ac451649",
        "de6188a7dbdf191f64b5fc5e2ab47b57", "f7f7276cd419c17a3ca8e1b939ae49e4",
        "88acba6b965610b5480109c8b17b80e1", "b7b750dfc7598d5d5011fd2dcc5600a3",
        "2ef5b52a1ecc820e308aa342721aac09", "43bf6686b64b2579376504ccc493d97e",
        "6aed3fb0f9cd71a43dd497f01f17c0e2", "cb3797aa2a2f256656168e6c496afc5f",
        "b93246f6b1116398a346f1a641f3b041", "e989f7914f90cc2c7fff357876e506b5",
        "0d334ba77c225bc307ba537152f3f161", "0e4eafe595f6d9d90d11faa933a15ef1",
        "369546868a7f3a45a96768d40fd9d034", "12c091c6315cf4fde7cb68606937380d",
        "b2eaaa707b4c4185c32eddcdd306705e", "4dc1ffc872eeee475a64dfac86aba41c",
        "0618983f8741c5ef68d3a101e8a3b8ca", "c60c905c15fc910840b94c00a0b9d0"
    ]
    parts = []
    for each line in lines
        parts.Push(edTestHex(line))
    end for
    return cxConcatParts(parts)
end function

sub main()
    counts = { pass: 0, fail: 0 }

    ' RFC 8032 section 7.1, TEST 1 (empty message).
    pk1 = edTestHex("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a")
    msg1 = edTestHex("")
    sig1 = edTestHex("e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b")
    edTestExpect("rfc8032 vector 1 (empty message)", ed25519Verify(pk1, msg1, sig1), true, counts)

    ' RFC 8032 section 7.1, TEST 2 (1-byte message 0x72).
    pk2 = edTestHex("3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c")
    msg2 = edTestHex("72")
    sig2 = edTestHex("92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00")
    edTestExpect("rfc8032 vector 2 (1-byte message)", ed25519Verify(pk2, msg2, sig2), true, counts)

    ' RFC 8032 section 7.1, TEST 3 (2-byte message 0xaf82).
    pk3 = edTestHex("fc51cd8e6218a1a38da47ed00230f0580816ed13ba3303ac5deb911548908025")
    msg3 = edTestHex("af82")
    sig3 = edTestHex("6291d657deec24024827e69c3abe01a30ce548a284743a445e3680d7db5ac3ac18ff9b538d16f290ae67f760984dc6594a7c15e9716ed28dc027beceea1ec40a")
    edTestExpect("rfc8032 vector 3 (2-byte message)", ed25519Verify(pk3, msg3, sig3), true, counts)

    ' Negative: one flipped bit in the S half of vector 1's signature.
    badSig = edTestFlipLowBit(sig1, 40)
    edTestExpect("negative: flipped signature byte", ed25519Verify(pk1, msg1, badSig), false, counts)

    ' Negative: one flipped bit in the message of vector 2.
    badMsg = edTestFlipLowBit(msg2, 0)
    edTestExpect("negative: flipped message byte", ed25519Verify(pk2, badMsg, sig2), false, counts)

    ' Negative: vector 1's signature under vector 2's public key.
    edTestExpect("negative: wrong public key", ed25519Verify(pk2, msg1, sig1), false, counts)

    ' Negative: non-canonical S (S + L in place of S).
    sPlusL = edTestAddL(edTestHex("5fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b"))
    rPart = cxNewByteArray()
    for i = 0 to 31
        rPart.Push(sig1.GetEntry(i))
    end for
    badSig2 = cxConcat2(rPart, sPlusL)
    edTestExpect("negative: non-canonical S (S + L)", ed25519Verify(pk1, msg1, badSig2), false, counts)

    ' Negative: small-order public key — the identity encoding (y = 1).
    idPk = edTestHex("0100000000000000000000000000000000000000000000000000000000000000")
    edTestExpect("negative: small-order A (identity)", ed25519Verify(idPk, msg1, sig1), false, counts)

    ' Negative: small-order public key — an order-8 point encoding.
    ord8Pk = edTestHex("c7176a703d4dd84fba3c0b760d10670f2a2053fa2c39ccc64ec7fd7792ac037a")
    edTestExpect("negative: small-order A (order 8)", ed25519Verify(ord8Pk, msg1, sig1), false, counts)

    ' ------------------------------------------------------------------
    ' Long-message positive: the RFC 8032 section 7.1 vector with the
    ' 1023-byte message (labeled TEST 1024 in the RFC). Exercises the
    ' SHA-512 multi-block path through edSha512Bytes.
    ' ------------------------------------------------------------------
    longMsg = edTestLongMessage()
    edTestExpect("rfc8032 long vector message is 1023 bytes", longMsg.Count() = 1023, true, counts)
    pkLong = edTestHex("278117fc144c72340f67d0f2316e8386ceffbf2b2428c9c51fef7c597f1d426e")
    sigLong = edTestHex("0aab4c900501b3e24d7cdf4663326a3a87df5e4843b2cbdb67cbf6e460fec350aa5371b1508f9f4528ecea23c436d94b5e8fcd4f681e30a6ac00a9704a188a03")
    edTestExpect("rfc8032 vector 1024 (1023-byte message)", ed25519Verify(pkLong, longMsg, sigLong), true, counts)

    ' ------------------------------------------------------------------
    ' Equation-satisfying small-order forgeries (S = 0 throughout).
    ' Every one of these verifies under a cofactorless verifier whose
    ' only missing piece is the A screen (edCheckPointFullVar); the
    ' screen alone must reject them. Computed and confirmed in a
    ' Python Ed25519 model before being hardcoded.
    ' ------------------------------------------------------------------
    zeroS = cxZeroBytes(32)
    idEnc = "0100000000000000000000000000000000000000000000000000000000000000"

    ' A = identity, R = identity: [k]A is the identity for every k,
    ' so the equation holds unconditionally, for any message.
    edTestExpect("forgery: A=identity, R=identity, S=0", ed25519Verify(edTestHex(idEnc), msg1, edTestSig(idEnc, zeroS)), false, counts)

    ' A = order 2 (y = p - 1). [k]A is the identity exactly when k is
    ' even; for the message "order2-0" the Python model gives
    ' k = 7001644003236728695332148590615060366005961954181040493479125337068998879164 (even),
    ' so R = identity satisfies the equation.
    ord2Pk = edTestHex("ecffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f")
    edTestExpect("forgery: A=order 2, R=identity, S=0, k even", ed25519Verify(ord2Pk, cxBytesFromAscii("order2-0"), edTestSig(idEnc, zeroS)), false, counts)

    ' A = order 4 (y = 0, sign 0). R was brute-forced over the
    ' torsion cycle in the Python model: for the message
    ' "order4 forgery", R = the order-4 point with sign bit set
    ' (j = 3 in the cycle) satisfies the equation.
    ord4Pk = edTestHex("0000000000000000000000000000000000000000000000000000000000000000")
    ord4R = "0000000000000000000000000000000000000000000000000000000000000080"
    edTestExpect("forgery: A=order 4, R in torsion cycle, S=0", ed25519Verify(ord4Pk, cxBytesFromAscii("order4 forgery"), edTestSig(ord4R, zeroS)), false, counts)

    ' A = order 8, both y coordinates from ed25519.brs
    ' (edConstOrder8Y1 / edConstOrder8Y2), both sign bits. Each R
    ' was brute-forced over the 8-point torsion cycle in the Python
    ' model for its message, so the equation holds in all four.
    y1 = "c7176a703d4dd84fba3c0b760d10670f2a2053fa2c39ccc64ec7fd7792ac037a"
    y1s = "c7176a703d4dd84fba3c0b760d10670f2a2053fa2c39ccc64ec7fd7792ac03fa"
    y2 = "26e8958fc2b227b045c3f489f2ef98f0d5dfac05d3c63339b13802886d53fc05"
    y2s = "26e8958fc2b227b045c3f489f2ef98f0d5dfac05d3c63339b13802886d53fc85"
    edTestExpect("forgery: A=order 8 (Y1, sign 0), S=0", ed25519Verify(edTestHex(y1), cxBytesFromAscii("order8 Y1 sign0 #0"), edTestSig(y2s, zeroS)), false, counts)
    edTestExpect("forgery: A=order 8 (Y1, sign 1), S=0", ed25519Verify(edTestHex(y1s), cxBytesFromAscii("order8 Y1 sign1 #0"), edTestSig(y2, zeroS)), false, counts)
    edTestExpect("forgery: A=order 8 (Y2, sign 0), S=0", ed25519Verify(edTestHex(y2), cxBytesFromAscii("order8 Y2 sign0 #0"), edTestSig(idEnc, zeroS)), false, counts)
    edTestExpect("forgery: A=order 8 (Y2, sign 1), S=0", ed25519Verify(edTestHex(y2s), cxBytesFromAscii("order8 Y2 sign1 #0"), edTestSig(y1s, zeroS)), false, counts)

    ' ------------------------------------------------------------------
    ' Decode-rejection negatives. The signature is vector 1's, with
    ' only the named encoding swapped in: rejection must come from
    ' point decoding or the canonical-y screens.
    ' ------------------------------------------------------------------
    sPart1 = edTestHex("5fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b")

    ' R with y = 2: x^2 = 3/(4d+1) is a non-residue, no x exists.
    edTestExpect("negative: R y=2 (non-residue, undecodable)", ed25519Verify(pk1, msg1, edTestSig("0200000000000000000000000000000000000000000000000000000000000000", sPart1)), false, counts)

    ' R = y = 1 with the x sign bit set: x would be 0, and x = 0
    ' with the sign bit set is explicitly undecodable (RFC 8032).
    edTestExpect("negative: R x=0 with sign bit set", ed25519Verify(pk1, msg1, edTestSig("0100000000000000000000000000000000000000000000000000000000000080", sPart1)), false, counts)

    ' R with y = p: non-canonical encoding, the R screen (y < p)
    ' must reject before decoding.
    edTestExpect("negative: R y=p (non-canonical)", ed25519Verify(pk1, msg1, edTestSig("edffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f", sPart1)), false, counts)

    ' A with y = p + 1: non-canonical, caught by the A screen's
    ' y >= p - 1 compare. Signature is vector 1's, untouched.
    edTestExpect("negative: A y=p+1 (non-canonical)", ed25519Verify(edTestHex("eeffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f"), msg1, sig1), false, counts)

    ' ------------------------------------------------------------------
    ' Boundary: S = L exactly. [L]B is the identity, so this is the
    ' tight edge of the S screen (S < L); S + L above only proves
    ' values strictly greater than L are caught.
    ' ------------------------------------------------------------------
    sigEqL = edTestSig("e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e06522490155", edTestHex("edd3f55c1a631258d69cf7a2def9de1400000000000000000000000000000010"))
    edTestExpect("negative: S = L exactly", ed25519Verify(pk1, msg1, sigEqL), false, counts)

    print "ED25519 TESTS: " + str(counts.pass) + " passed, " + str(counts.fail) + " failed"
end sub
