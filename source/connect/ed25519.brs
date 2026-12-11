' ed25519.brs — Ed25519 signature verification (PureEdDSA, RFC 8032) in
' pure BrightScript, for the SoulSync Connect inner-envelope check.
'
' Semantics match the Android reference exactly. The Android verifier
' (RendezvousAnswerVerifier.kt) delegates to BouncyCastle 1.79's
' Ed25519Signer.verifySignature over the canonical payload bytes, so this
' file reproduces BouncyCastle's Ed25519.implVerify accept/reject
' behavior, step for step:
'
'   1. Lengths: public key 32 bytes, signature 64 bytes, else reject
'      (the Android wrapper returns false there too).
'   2. R (first half of the signature): BouncyCastle's checkPointVar —
'      the encoded y (sign bit masked) must be canonical, y < p. There
'      is deliberately NO small-order screen on R; BouncyCastle does not
'      apply one in verify.
'   3. S (second half): BouncyCastle's Scalar25519.checkVar — reject
'      unless S < L. This kills the S + L malleability.
'   4. A (the public key): BouncyCastle's checkPointFullVar — reject if
'      y is 0 or 1, if y >= p - 1, or if y equals one of the two
'      order-8 points' y coordinates. Together those are exactly the
'      encodings of the 8 small-order points (either sign bit), plus
'      every non-canonical y >= p - 1 (the interval [p, 2^255) is only
'      19 values wide and all of them are >= p - 1, so the one compare
'      covers them).
'   5. Both R and A must decode: x is recovered from y via the RFC 8032
'      square-root ratio; a non-residue, or x = 0 with the sign bit set,
'      rejects (BouncyCastle's decodePointVar).
'   6. k = SHA-512(R || A || M) mod L, PureEdDSA, no context, no
'      prehash — the message is the canonical payload JSON bytes.
'   7. The verification equation is COFACTORLESS, like BouncyCastle:
'      [S]B = R + [k]A as a group identity, NOT multiplied through by
'      the cofactor 8. (RFC 8032 permits either; the Android side uses
'      the cofactorless form, so a signature that only verifies under
'      the cofactored equation is rejected here too.)
'
' Implementation choices where BouncyCastle's internals differ from a
' textbook implementation (same accept set, different route):
'   - BouncyCastle decodes A and R negated and evaluates the equation
'     with a Straus double-scalar multiplication after a Pornin basis
'     reduction of k. Here the double-scalar multiplication is a plain
'     Shamir loop over bits 252..0 computing [S]B - [k]A (A negated up
'     front), compared projectively against R. Algebraically the same
'     cofactorless check.
'   - Field arithmetic is the shared fe* library from x25519.brs
'     (radix-2^26 limbs in LongInteger, wrap factor 608). Equality of
'     field elements is decided by feEncode + byte compare, since fe*
'     representations are not canonical.
'   - Verification is variable-time (BouncyCastle's verify routines are
'     the variable-time "Var" ones too; everything here is public data:
'     signature, message, public key).
'
' SHA-512 goes through edSha512Bytes, mirroring cxSha256Bytes in
' codecs.brs: on device the native roEVPDigest (Setup("sha512"),
' Update per part, Final() -> hex string); under the desktop harness
' the NewRoEVPDigest shim with SetAlgorithm("sha512") / Init / Update /
' Final() -> byte array. That shim interface is the contract the
' harness's sha512 support must implement.
'
' All functions are prefixed ed* (the shared fe* field library and cx*
' codecs are used, not redefined).

' ---------------------------------------------------------------------------
' Constants, as radix-2^26 limb arrays (the fe* representation). Values
' were derived from the RFC 8032 / BouncyCastle integer constants and
' cross-checked against the curve equation and the base point encoding
' 586666...66 before being written here.
' ---------------------------------------------------------------------------

' Curve constant d = -121665/121666 mod p.
function edFeD() as object
    return [56195235&, 47411844&, 25868126&, 20251911&, 28682&, 31357478&, 7604119&, 66702899&, 15608687&, 1343707&]
end function

' 2*d mod p (the point-addition formula uses 2*d*T1*T2).
function edFeD2() as object
    return [45281625&, 27714825&, 51736253&, 40503822&, 57364&, 62714956&, 15208238&, 66296934&, 31217375&, 590262&]
end function

' sqrt(-1) mod p = 2^((p-1)/4) mod p.
function edFeI() as object
    return [34513072&, 59165138&, 38243406&, 1750207&, 53429016&, 58652137&, 13633939&, 58469549&, 8409025&, 712905&]
end function

' Base point B, x coordinate.
function edFeBx() as object
    return [52811034&, 25909283&, 41626773&, 25318550&, 6892743&, 58046231&, 38675231&, 22018818&, 47435118&, 547405&]
end function

' Base point B, y coordinate (4/5 mod p).
function edFeBy() as object
    return [40265304&, 26843545&, 40265318&, 26843545&, 40265318&, 26843545&, 40265318&, 26843545&, 40265318&, 1677721&]
end function

' Group order L as 32 little-endian bytes, and p / p-1 for the encoding
' screens. Kept as hex and decoded through cxHexDecode so there is one
' obvious source of truth per constant.
function edConstL() as object
    return cxHexDecode("edd3f55c1a631258d69cf7a2def9de1400000000000000000000000000000010")
end function

function edConstP() as object
    return cxHexDecode("edffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f")
end function

function edConstPMinus1() as object
    return cxHexDecode("ecffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f")
end function

' The two y coordinates of the order-8 points (BouncyCastle's
' ORDER8_y1 / ORDER8_y2 in checkPointFullVar), as 32-byte little-endian
' encodings with the sign bit clear.
function edConstOrder8Y1() as object
    return cxHexDecode("c7176a703d4dd84fba3c0b760d10670f2a2053fa2c39ccc64ec7fd7792ac037a")
end function

function edConstOrder8Y2() as object
    return cxHexDecode("26e8958fc2b227b045c3f489f2ef98f0d5dfac05d3c63339b13802886d53fc05")
end function

' ---------------------------------------------------------------------------
' Field helpers on top of the shared fe* library (x25519.brs)
' ---------------------------------------------------------------------------

function edFeNeg(a as object) as object
    return feSub(feZero(), a)
end function

' Field equality via the canonical encoding: fe* limb representations
' are not unique, feEncode output is.
function edFeEq(a as object, b as object) as boolean
    return cxBytesEqual(feEncode(a), feEncode(b))
end function

function edFeIsZero(a as object) as boolean
    return edFeEq(a, feZero())
end function

' a^((p-5)/8) mod p, the exponentiation inside the RFC 8032 square-root
' ratio for point decoding. (p-5)/8 = 2^252 - 3, little-endian bytes
' FD FF ... FF 0F. Square-and-multiply from bit 254 down; leading zero
' bits just square the initial 1, so no special-casing.
function edFePow5d8(a as object) as object
    expBytes = [253, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 15]
    result = feOne()
    for t = 254 to 0 step -1
        result = feMul(result, result)
        bit = (expBytes[t \ 8] \ cxPow2Int(t mod 8)) mod 2
        if bit = 1 then result = feMul(result, a)
    end for
    return result
end function

' ---------------------------------------------------------------------------
' SHA-512 over the concatenation of an roArray of byte-array parts.
' Returns a 64-byte array, or invalid if no digest is available.
' Device: roEVPDigest, whose Final() returns the digest as a hex
' string. Harness: the NewRoEVPDigest shim (see the header comment).
' ---------------------------------------------------------------------------

function edSha512Bytes(parts as object) as object
    digest = CreateObject("roEVPDigest")
    if digest <> invalid
        digest.Setup("sha512")
        for each part in parts
            digest.Update(part)
        end for
        hex = digest.Final()
        if rkType(hex) <> "String" and rkType(hex) <> "roString" then return invalid
        out = cxNewByteArray()
        out.FromHexString(lcase(hex))
        return out
    end if
    shim = NewRoEVPDigest()
    if shim.SetAlgorithm("sha512")
        shim.Init()
        for each part in parts
            shim.Update(part)
        end for
        return shim.Final()
    end if
    return invalid
end function

' ---------------------------------------------------------------------------
' Byte helpers
' ---------------------------------------------------------------------------

' Bytes [start, start+length) of src, clamped to what exists.
function edSliceBytes(src as object, start as integer, length as integer) as object
    out = cxNewByteArray()
    last = start + length
    if last > src.Count() then last = src.Count()
    for i = start to last - 1
        out.Push(src.GetEntry(i))
    end for
    return out
end function

' Compare two 32-byte arrays as little-endian integers: -1, 0, or 1.
function edBytesCmpLE(a as object, b as object) as integer
    for i = 31 to 0 step -1
        av = a.GetEntry(i)
        bv = b.GetEntry(i)
        if av <> bv
            if av > bv then return 1
            return -1
        end if
    end for
    return 0
end function

' Copy of a 32-byte point encoding with the x sign bit (bit 255)
' cleared, leaving the bare y coordinate bytes.
function edMaskedY(enc as object) as object
    out = cxCopyBytes(enc)
    out.SetEntry(31, out.GetEntry(31) and 127)
    return out
end function

' ---------------------------------------------------------------------------
' Encoding screens (BouncyCastle checkPointVar / checkPointFullVar)
' ---------------------------------------------------------------------------

' For R: the masked y must be canonical, y < p. Nothing else.
function edCheckPointVar(enc as object) as boolean
    return edBytesCmpLE(edMaskedY(enc), edConstP()) < 0
end function

' For A: reject the small-order encodings and non-canonical y.
' Mirrors checkPointFullVar's y-only tests, which cover both sign
' bits at once: y in {0, 1} (order 4 points and the identity),
' y >= p - 1 (the order 2 point and every non-canonical y), and the
' two order-8 y coordinates.
function edCheckPointFullVar(enc as object) as boolean
    y = edMaskedY(enc)
    one = cxNewByteArray()
    one.Push(1)
    for i = 1 to 31
        one.Push(0)
    end for
    if edBytesCmpLE(y, one) <= 0 then return false
    if edBytesCmpLE(y, edConstPMinus1()) >= 0 then return false
    if cxBytesEqual(y, edConstOrder8Y1()) then return false
    if cxBytesEqual(y, edConstOrder8Y2()) then return false
    return true
end function

' ---------------------------------------------------------------------------
' k = SHA-512 digest mod L, by bitwise long division. The digest is a
' 512-bit little-endian integer; L is 253 bits. 512 shift/subtract
' steps over a 33-byte remainder: slow in the abstract, trivial next
' to the point arithmetic, and obviously correct.
' ---------------------------------------------------------------------------

function edReduceModL(digest as object) as object
    lBytes = edConstL()
    remdr = []
    for i = 0 to 32
        remdr.push(0)
    end for
    for bitIdx = 511 to 0 step -1
        carry = 0
        for i = 0 to 32
            nextCarry = remdr[i] \ 128
            remdr[i] = ((remdr[i] * 2) and 255) or carry
            carry = nextCarry
        end for
        remdr[0] = remdr[0] or ((digest.GetEntry(bitIdx \ 8) \ cxPow2Int(bitIdx mod 8)) mod 2)
        cmp = 0
        for i = 32 to 0 step -1
            lv = 0
            if i < 32 then lv = lBytes.GetEntry(i)
            if remdr[i] <> lv
                if remdr[i] > lv
                    cmp = 1
                else
                    cmp = -1
                end if
                exit for
            end if
        end for
        if cmp >= 0
            borrow = 0
            for i = 0 to 32
                lv = 0
                if i < 32 then lv = lBytes.GetEntry(i)
                v = remdr[i] - lv - borrow
                if v < 0
                    v = v + 256
                    borrow = 1
                else
                    borrow = 0
                end if
                remdr[i] = v
            end for
        end if
    end for
    out = cxNewByteArray()
    for i = 0 to 31
        out.Push(remdr[i])
    end for
    return out
end function

' ---------------------------------------------------------------------------
' Points in extended coordinates, as [X, Y, Z, T] roArrays of fe*
' elements. Formulas: add-2008-hwcd-2 and dbl-2008-hwcd for a = -1
' (Hisil et al.), the same complete formulas BouncyCastle and every
' RFC 8032 implementation use; they hold for all inputs, including
' the identity and P = Q.
' ---------------------------------------------------------------------------

function edPtIdentity() as object
    return [feZero(), feOne(), feOne(), feZero()]
end function

function edPtFromAffine(x as object, y as object) as object
    return [x, y, feOne(), feMul(x, y)]
end function

function edPtNeg(pt as object) as object
    return [edFeNeg(pt[0]), pt[1], pt[2], edFeNeg(pt[3])]
end function

function edPtDouble(pt as object) as object
    a = feMul(pt[0], pt[0])
    b = feMul(pt[1], pt[1])
    c = feAdd(feMul(pt[2], pt[2]), feMul(pt[2], pt[2]))
    d = edFeNeg(a)
    e = feSub(feSub(feMul(feAdd(pt[0], pt[1]), feAdd(pt[0], pt[1])), a), b)
    g = feAdd(d, b)
    f = feSub(g, c)
    h = feSub(d, b)
    return [feMul(e, f), feMul(g, h), feMul(f, g), feMul(e, h)]
end function

function edPtAdd(p as object, q as object) as object
    a = feMul(feSub(p[1], p[0]), feSub(q[1], q[0]))
    b = feMul(feAdd(p[1], p[0]), feAdd(q[1], q[0]))
    c = feMul(feMul(p[3], q[3]), edFeD2())
    d = feMul(feAdd(p[2], p[2]), q[2])
    e = feSub(b, a)
    f = feSub(d, c)
    g = feAdd(d, c)
    h = feAdd(b, a)
    return [feMul(e, f), feMul(g, h), feMul(f, g), feMul(e, h)]
end function

' ---------------------------------------------------------------------------
' Point decoding (RFC 8032 section 5.1.3, BouncyCastle decodePointVar).
' Input: a 32-byte encoding that has already passed its encoding
' screen. Output: [X, Y, Z, T] extended point, or invalid when x
' cannot be recovered.
'
' x = (u * v^3) * (u * v^7)^((p-5)/8), with u = y^2 - 1, v = d*y^2 + 1.
' Then v*x^2 is u (done), -u (multiply x by sqrt(-1)), or neither
' (no square root exists: reject).
' ---------------------------------------------------------------------------

function edDecodePoint(enc as object) as object
    signBit = (enc.GetEntry(31) \ 128) mod 2
    y = feDecodeU(enc)
    y2 = feMul(y, y)
    u = feSub(y2, feOne())
    v = feAdd(feMul(edFeD(), y2), feOne())
    v2 = feMul(v, v)
    v3 = feMul(v2, v)
    v4 = feMul(v2, v2)
    v7 = feMul(v4, v3)
    x = feMul(feMul(u, v3), edFePow5d8(feMul(u, v7)))
    vx2 = feMul(v, feMul(x, x))
    if edFeEq(vx2, edFeNeg(u))
        x = feMul(x, edFeI())
    else if not edFeEq(vx2, u)
        return invalid
    end if
    if signBit = 1 and edFeIsZero(x) then return invalid
    xParity = feEncode(x).GetEntry(0) mod 2
    if xParity <> signBit then x = edFeNeg(x)
    return edPtFromAffine(x, y)
end function

' ---------------------------------------------------------------------------
' The verifier. PureEdDSA over the raw message bytes (for Connect:
' the canonical payload JSON), exactly the BouncyCastleEd25519Verifier
' call in the Android RendezvousAnswerVerifier. Any malformed input
' returns false; nothing here throws on attacker-controlled bytes.
' ---------------------------------------------------------------------------

function ed25519Verify(publicKey as object, message as object, signature as object) as boolean
    if publicKey = invalid or message = invalid or signature = invalid then return false
    if publicKey.Count() <> 32 or signature.Count() <> 64 then return false

    rEnc = edSliceBytes(signature, 0, 32)
    sBytes = edSliceBytes(signature, 32, 32)

    ' Step 2: R encoding screen (canonical y only).
    if not edCheckPointVar(rEnc) then return false

    ' Step 3: S must be canonical, S < L.
    if edBytesCmpLE(sBytes, edConstL()) >= 0 then return false

    ' Step 4: A encoding screen (small order + non-canonical).
    if not edCheckPointFullVar(publicKey) then return false

    ' Step 5: decode both points.
    pR = edDecodePoint(rEnc)
    if pR = invalid then return false
    pA = edDecodePoint(publicKey)
    if pA = invalid then return false

    ' Step 6: k = SHA-512(R || A || M) mod L. The hash input uses the
    ' original encodings, not re-encoded points.
    digest = edSha512Bytes([rEnc, publicKey, message])
    if digest = invalid or digest.Count() <> 64 then return false
    kBytes = edReduceModL(digest)

    ' Step 7: Shamir double-scalar multiplication computing
    ' [S]B - [k]A, compared projectively against R. Equivalent to the
    ' cofactorless [S]B = R + [k]A.
    bExt = edPtFromAffine(edFeBx(), edFeBy())
    aNeg = edPtNeg(pA)
    acc = edPtIdentity()
    for t = 252 to 0 step -1
        acc = edPtDouble(acc)
        if ((sBytes.GetEntry(t \ 8) \ cxPow2Int(t mod 8)) mod 2) = 1 then acc = edPtAdd(acc, bExt)
        if ((kBytes.GetEntry(t \ 8) \ cxPow2Int(t mod 8)) mod 2) = 1 then acc = edPtAdd(acc, aNeg)
    end for

    ' Projective equality acc == R: Xacc * Zr = Xr * Zacc and
    ' Yacc * Zr = Yr * Zacc (no inversion needed).
    if not edFeEq(feMul(acc[0], pR[2]), feMul(pR[0], acc[2])) then return false
    if not edFeEq(feMul(acc[1], pR[2]), feMul(pR[1], acc[2])) then return false
    return true
end function
