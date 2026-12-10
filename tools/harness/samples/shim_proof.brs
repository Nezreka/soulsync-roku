' shim_proof.brs - proves the Roku shims return real values.
' Checks the byte-array shim (hex/base64/ascii round-trips), the pure
' BrightScript SHA-256 and SHA-512 against FIPS 180-4 example vectors,
' the roEVPDigest shim end to end (both algorithms, multi-part Update),
' and the roHMAC shim against RFC 4231 test cases 1-2.
' Run: ./run.sh samples/shim_proof.brs   (shims are auto-included)

sub main()
    failures = 0
    failures = failures + CheckByteArray()
    failures = failures + CheckSha256()
    failures = failures + CheckSha512()
    failures = failures + CheckDigest()
    failures = failures + CheckHmac()
    print ""
    if failures = 0
        print "SHIM PROOF: ALL CHECKS PASSED"
    else
        print "SHIM PROOF: " + failures.toStr() + " CHECK(S) FAILED"
    end if
end sub

function Expect(label as string, actual as dynamic, expected as dynamic) as integer
    if actual = expected
        print "PASS " + label
        return 0
    end if
    print "FAIL " + label
    print "  expected: " + expected.toStr()
    print "  actual:   " + actual.toStr()
    return 1
end function

function AsciiInts(s as string) as object
    ints = []
    for i = 1 to len(s)
        ints.push(asc(mid(s, i, 1)))
    end for
    return ints
end function

function CheckByteArray() as integer
    f = 0
    ba = NewRoByteArray()
    f = f + Expect("bytearray FromHexString ok", ba.FromHexString("deadbeef"), true)
    f = f + Expect("bytearray Count", ba.Count(), 4)
    f = f + Expect("bytearray GetEntry(0)", ba.GetEntry(0), 222)
    f = f + Expect("bytearray GetEntry(3)", ba.GetEntry(3), 239)
    f = f + Expect("bytearray ToHexString roundtrip", ba.ToHexString(), "deadbeef")
    ba.Push(255)
    f = f + Expect("bytearray Push + hex", ba.ToHexString(), "deadbeefff")
    f = f + Expect("bytearray Pop", ba.Pop(), 255)
    ba.SetEntry(6, 171)
    f = f + Expect("bytearray SetEntry auto-extends", ba.ToHexString(), "deadbeef0000ab")

    b2 = NewRoByteArray()
    b2.FromAsciiString("hello")
    f = f + Expect("bytearray ascii roundtrip", b2.ToAsciiString(), "hello")
    f = f + Expect("bytearray base64 encode", b2.ToBase64String(), "aGVsbG8=")

    b3 = NewRoByteArray()
    f = f + Expect("bytearray FromBase64String ok", b3.FromBase64String("aGVsbG8="), true)
    f = f + Expect("bytearray base64 decode", b3.ToAsciiString(), "hello")
    f = f + Expect("bytearray bad hex rejected", ba.FromHexString("zz"), false)
    return f
end function

function CheckSha256() as integer
    f = 0
    f = f + Expect("sha256 empty", Sha256Hex([]), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    f = f + Expect("sha256 abc", Sha256Hex(AsciiInts("abc")), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    msg56 = "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"
    f = f + Expect("sha256 56-byte (2 blocks)", Sha256Hex(AsciiInts(msg56)), "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
    return f
end function

function CheckSha512() as integer
    f = 0
    f = f + Expect("sha512 empty", Sha512Hex([]), "cf83e1357eefb8bdf1542850d66d8007d620e4050b5715dc83f4a921d36ce9ce47d0d13c5d85f2b0ff8318d2877eec2f63b931bd47417a81a538327af927da3e")
    f = f + Expect("sha512 abc", Sha512Hex(AsciiInts("abc")), "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f")
    msg112 = "abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu"
    f = f + Expect("sha512 112-byte (2 blocks)", Sha512Hex(AsciiInts(msg112)), "8e959b75dae313da8cf4f72814fc143f8f7779c6eb9f7fa17299aeadb6889018501d289e4900f7e4331b99dec4b5433ac7d329eeb6dd26545e96e55b874be909")
    return f
end function

function CheckDigest() as integer
    f = 0
    d = NewRoEVPDigest()
    f = f + Expect("digest SetAlgorithm sha256", d.SetAlgorithm("sha256"), true)
    f = f + Expect("digest SetAlgorithm md5 rejected", d.SetAlgorithm("md5"), false)
    d.SetAlgorithm("sha256")
    d.Init()
    data = NewRoByteArray()
    data.FromAsciiString("abc")
    d.Update(data)
    result = d.Final()
    f = f + Expect("digest Final = sha256(abc)", result.ToHexString(), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")

    d2 = NewRoEVPDigest()
    f = f + Expect("digest SetAlgorithm sha512", d2.SetAlgorithm("sha512"), true)
    d2.Init()
    part1 = NewRoByteArray()
    part1.FromAsciiString("ab")
    part2 = NewRoByteArray()
    part2.FromAsciiString("c")
    d2.Update(part1)
    d2.Update(part2)
    result2 = d2.Final()
    f = f + Expect("digest Final = sha512(abc) via 2 Updates", result2.ToHexString(), "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f")
    return f
end function

function CheckHmac() as integer
    f = 0
    ' RFC 4231 test case 1: key = 0x0b x 20, data = "Hi There"
    key = NewRoByteArray()
    for i = 1 to 20
        key.Push(11)
    end for
    h1 = NewRoHMAC()
    h1.SetAlgorithm("sha256")
    h1.SetKey(key)
    h1.Init()
    data = NewRoByteArray()
    data.FromAsciiString("Hi There")
    h1.Update(data)
    f = f + Expect("hmac RFC4231 case 1", h1.Final().ToHexString(), "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7")

    ' RFC 4231 test case 2: key = "Jefe", data = "what do ya want for nothing?"
    mac = ShimHmacSha256(AsciiInts("Jefe"), AsciiInts("what do ya want for nothing?"))
    hexOut = ""
    for each b in mac
        hexOut = hexOut + ShimByteToHex(b)
    end for
    f = f + Expect("hmac RFC4231 case 2", hexOut, "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843")
    return f
end function
