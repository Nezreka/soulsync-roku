' x25519.brs — RFC 7748 X25519 in pure BrightScript.
'
' Field arithmetic over GF(2^255-19) in radix-2^26 limbs (10 limbs per
' element) held in LongInteger: a limb product is < 2^54 and a full
' 10-term convolution sum stays < 2^58, so nothing overflows a signed
' 64-bit LongInteger as long as limbs are carry-normalized between
' multiplications (the design validated against the RFC 7748 iterated
' vectors and the Connect conformance derivations).
'
' Two representation facts that are easy to get wrong:
' - 10 limbs x 26 bits span 260 bits, so the wrap factor when folding
'   high limbs is 2^260 mod p = 2^5 * 19 = 608, NOT 19. (19 is the
'   factor for 255-bit representations like ref10's alternating
'   26/25 limbs.)
' - Carries must use floor division: BrightScript "\" truncates toward
'   zero, and difference limbs go negative, so feFloorDiv26 corrects
'   for that explicitly.
'
' Behavior matches the Android side (BouncyCastle X25519): scalars are
' clamped per RFC 7748, the top bit of a decoded u-coordinate is masked,
' and an all-zero agreement result (low-order peer point) is rejected —
' x25519Agree returns invalid there, like calculateAgreement returning
' false.

' ---------------------------------------------------------------------------
' Limb plumbing. A field element is an roArray of 10 LongInteger limbs.
' ---------------------------------------------------------------------------

function feZero() as object
    return [0&, 0&, 0&, 0&, 0&, 0&, 0&, 0&, 0&, 0&]
end function

function feOne() as object
    return [1&, 0&, 0&, 0&, 0&, 0&, 0&, 0&, 0&, 0&]
end function

function feCopy(a as object) as object
    out = []
    for i = 0 to 9
        out.push(a[i])
    end for
    return out
end function

' floor(x / 2^26) for either sign of x. Written with explicit locals:
' brs mis-parses the one-line form -((-x + c) \ d) (the unary minus
' binds into the sum), which silently turns floor into truncation for
' negative limbs — verified live in the desktop harness.
function feFloorDiv26(x as longinteger) as longinteger
    if x >= 0& then return x \ 67108864&
    negated = 0& - x
    q = (negated + 67108863&) \ 67108864&
    return 0& - q
end function

' One carry sweep, limbs 0..8 into the next limb. Limb 9 is left as-is
' (it absorbs the overflow; callers wrap it explicitly).
function feCarry(a as object) as object
    out = feCopy(a)
    for i = 0 to 8
        c = feFloorDiv26(out[i])
        out[i] = out[i] - c * 67108864&
        out[i + 1] = out[i + 1] + c
    end for
    return out
end function

' Carry-normalize: after this, limbs 0..8 are in [0, 2^26) and limb 9
' holds whatever remains (bounded, possibly a few times 2^26).
function feNormalize(a as object) as object
    out = feCarry(a)
    c = feFloorDiv26(out[9])
    out[9] = out[9] - c * 67108864&
    out[0] = out[0] + 608& * c
    return feCarry(out)
end function

function feAdd(a as object, b as object) as object
    out = []
    for i = 0 to 9
        out.push(a[i] + b[i])
    end for
    return out
end function

function feSub(a as object, b as object) as object
    out = []
    for i = 0 to 9
        out.push(a[i] - b[i])
    end for
    return out
end function

function feMul(a as object, b as object) as object
    t = []
    for i = 0 to 20
        t.push(0&)
    end for
    for i = 0 to 9
        for j = 0 to 9
            t[i + j] = t[i + j] + a[i] * b[j]
        end for
    end for
    ' Carry sweep, extended to slot 19 (slot 20 absorbs the last
    ' carry). This matters: a sweep over slots 0..17 alone leaves
    ' t[18] around 2^54, and the fold's 608 * t[18] would overflow a
    ' signed 64-bit LongInteger (it silently wrapped in testing and
    ' corrupted low limbs). After the extended sweep every high limb
    ' is < 2^26 and the fold products stay under 2^37.
    for i = 0 to 19
        c = feFloorDiv26(t[i])
        t[i] = t[i] - c * 67108864&
        t[i + 1] = t[i + 1] + c
    end for
    ' Fold high limbs: slot k >= 10 sits at 2^(26k) and 2^260 = 608
    ' (mod p), so slot 19 (2^494 = 608 * 2^234) folds into limb 9 and
    ' slot 20 (2^520 = 608^2) into limb 0.
    t[9] = t[9] + 608& * t[19]
    t[0] = t[0] + 369664& * t[20]
    for k = 18 to 10 step -1
        t[k - 10] = t[k - 10] + 608& * t[k]
    end for
    low = []
    for i = 0 to 9
        low.push(t[i])
    end for
    return feNormalize(low)
end function

function feScalarMul(a as object, s as longinteger) as object
    out = []
    for i = 0 to 9
        out.push(a[i] * s)
    end for
    return feNormalize(out)
end function

' XOR of two LongInteger limb values. BrightScript has no xor
' operator: xor(a, b) = (a or b) - (a and b), which holds for any
' two's-complement limb values, negative difference limbs included.
function feXor(a as longinteger, b as longinteger) as longinteger
    return (a or b) - (a and b)
end function

' Branchless conditional swap, BouncyCastle-style: mask is 0& when
' swap = 0 and all-ones (-1&) when swap = 1, and each limb pair is
' swapped through the mask. There is deliberately no branch on swap:
' it is a bit of the private scalar, and the old early-return form
' branched on it directly.
sub feCswap(swap as integer, a as object, b as object)
    mask = 0& - swap
    for i = 0 to 9
        dummy = mask and feXor(a[i], b[i])
        a[i] = feXor(a[i], dummy)
        b[i] = feXor(b[i], dummy)
    end for
end sub

' ---------------------------------------------------------------------------
' Decode / encode
' ---------------------------------------------------------------------------

' Limb j covers bits [26j, 26j+26). It is read from the 32-bit LE word
' at byte (26j \ 8), shifted by (26j mod 8) — the offset is at most 6,
' so 26 bits always fit inside that one word.
function feDecodeLimb(bytes as object, j as integer) as longinteger
    bitpos = 26 * j
    word = cxLoad32LE(bytes, bitpos \ 8)
    return (word \ cxPow2(bitpos mod 8)) mod 67108864&
end function

function feDecodeLimbs(bytes as object) as object
    out = []
    for j = 0 to 9
        out.push(feDecodeLimb(bytes, j))
    end for
    return out
end function

' Decode a u-coordinate: mask bit 255 (limb 9 keeps its low 21 bits).
function feDecodeU(bytes as object) as object
    out = feDecodeLimbs(bytes)
    out[9] = out[9] mod 2097152&
    return out
end function

' Fully reduce mod p and serialize to 32 LE bytes. One conditional
' subtraction is not enough for the values multiplication can produce,
' so limb 9's bits above bit 21 are folded first (multiples of
' 2^255 = 19 mod p) and the subtraction runs twice.
function feEncode(a as object) as object
    v = feNormalize(a)
    c = v[9] \ 2097152&
    if c <> 0&
        v[9] = v[9] - c * 2097152&
        v[0] = v[0] + 19& * c
        v = feCarry(v)
        c2 = feFloorDiv26(v[9])
        v[9] = v[9] - c2 * 67108864&
        v[0] = v[0] + 608& * c2
        v = feCarry(v)
    end if
    ' p in limbs: 2^26-19, then 2^26-1 eight times, then 2^21-1.
    ' The subtraction and its acceptance are branchless: the borrow
    ' comes from floor division (the feCarry trick — borrow is 1
    ' exactly when the difference limb went negative), and d is
    ' accepted through a mask-select (mask all-ones when borrow = 0,
    ' i.e. v >= p; zero when borrow = 1, keeping v) instead of a
    ' branch-assign on the result.
    plimbs = [67108845&, 67108863&, 67108863&, 67108863&, 67108863&, 67108863&, 67108863&, 67108863&, 67108863&, 2097151&]
    for attempt = 1 to 2
        d = []
        borrow = 0&
        for i = 0 to 9
            t = v[i] - plimbs[i] - borrow
            borrow = 0& - feFloorDiv26(t)
            d.push(t + borrow * 67108864&)
        end for
        mask = borrow - 1&
        for i = 0 to 9
            sel = mask and feXor(v[i], d[i])
            v[i] = feXor(v[i], sel)
        end for
    end for
    ext = feCopy(v)
    ext.push(0&)
    out = cxNewByteArray()
    for i = 0 to 31
        bitpos = 8 * i
        j = bitpos \ 26
        offset = bitpos mod 26
        word = ext[j] \ cxPow2(offset)
        if offset <> 0 then word = word + ext[j + 1] * cxPow2(26 - offset)
        out.Push(int(word mod 256&))
    end for
    return out
end function

' ---------------------------------------------------------------------------
' Inversion: square-and-multiply by p-2 = 2^255 - 21, whose LE bytes are
' EB FF FF ... FF 7F. (A fixed addition chain would be faster; pairing
' runs this a handful of times, so clarity wins.)
' ---------------------------------------------------------------------------

function feInv(a as object) as object
    expBytes = [235, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 127]
    result = feOne()
    started = false
    for t = 254 to 0 step -1
        if started then result = feMul(result, result)
        bit = (expBytes[t \ 8] \ cxPow2Int(t mod 8)) mod 2
        if bit = 1
            if started
                result = feMul(result, a)
            else
                result = feCopy(a)
                started = true
            end if
        end if
    end for
    return result
end function

' ---------------------------------------------------------------------------
' The Montgomery ladder (RFC 7748 section 5) and the public entry points
' ---------------------------------------------------------------------------

' Raw X25519: returns the 32-byte encoded result, which may be all zero
' for low-order inputs — callers that need the agreement check should
' use x25519Agree. Inputs must be exactly 32 bytes; anything else
' returns invalid, matching the Android side, where a non-32-byte key
' throws (and hpkeOpen turns that into a failed open).
function x25519ScalarMult(scalarBytes as object, uBytes as object) as object
    if scalarBytes = invalid then return invalid
    if uBytes = invalid then return invalid
    if scalarBytes.Count() <> 32 then return invalid
    if uBytes.Count() <> 32 then return invalid
    ' Clamp a private copy of the scalar, per RFC 7748 section 5.
    kb = cxCopyBytes(scalarBytes)
    kb.SetEntry(0, kb.GetEntry(0) and 248)
    kb.SetEntry(31, kb.GetEntry(31) and 127)
    kb.SetEntry(31, kb.GetEntry(31) or 64)

    x1 = feDecodeU(uBytes)
    x2 = feOne()
    z2 = feZero()
    x3 = feCopy(x1)
    z3 = feOne()
    swap = 0
    for t = 254 to 0 step -1
        kt = (kb.GetEntry(t \ 8) \ cxPow2Int(t mod 8)) mod 2
        swap = (swap + kt) mod 2
        feCswap(swap, x2, x3)
        feCswap(swap, z2, z3)
        swap = kt

        fa = feAdd(x2, z2)
        aa = feMul(fa, fa)
        fb = feSub(x2, z2)
        bb = feMul(fb, fb)
        e = feSub(aa, bb)
        fc = feAdd(x3, z3)
        fd = feSub(x3, z3)
        da = feMul(fd, fa)
        cb = feMul(fc, fb)
        x3sum = feAdd(da, cb)
        x3 = feMul(x3sum, x3sum)
        z3diff = feSub(da, cb)
        z3 = feMul(x1, feMul(z3diff, z3diff))
        x2 = feMul(aa, bb)
        z2 = feMul(e, feAdd(aa, feScalarMul(e, 121665&)))
    end for
    feCswap(swap, x2, x3)
    feCswap(swap, z2, z3)
    return feEncode(feMul(x2, feInv(z2)))
end function

' X25519 with the base point u = 9: the public key for a private key.
' The private key must be exactly 32 bytes (see x25519ScalarMult).
function x25519PublicFromPrivate(privateKey as object) as object
    if privateKey = invalid then return invalid
    if privateKey.Count() <> 32 then return invalid
    base = cxZeroBytes(32)
    base.SetEntry(0, 9)
    return x25519ScalarMult(privateKey, base)
end function

' Diffie-Hellman agreement. Returns invalid when the result is all
' zeros (low-order peer point), matching BouncyCastle's
' X25519.calculateAgreement returning false on Android.
function x25519Agree(privateKey as object, peerPublic as object) as object
    out = x25519ScalarMult(privateKey, peerPublic)
    if out = invalid then return invalid
    allZero = true
    for i = 0 to out.Count() - 1
        if out.GetEntry(i) <> 0 then allZero = false
    end for
    if allZero then return invalid
    return out
end function
