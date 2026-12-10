' chacha.brs — ChaCha20, Poly1305, and the ChaCha20-Poly1305 AEAD
' (RFC 8439) in pure BrightScript. Roku's roEVPCipher has no ChaCha or
' Poly1305 in any mode, and the HPKE suite fixes AEAD 0x0003, so this
' cannot be substituted with the native AES-GCM.
'
' Word math: ChaCha words are unsigned 32-bit, held in LongInteger.
' BrightScript has no xor operator and no shifts, so:
'   xor(a, b)  = (a or b) - (a and b)
'   add32      = (a + b) mod 2^32
'   rotl(v, n) = (v * 2^n mod 2^32) + (v \ 2^(32-n))
' and / is never used on LongInteger (float corruption).
'
' Poly1305 uses radix-2^26 limbs (5 limbs span exactly 130 bits, so
' the wrap factor is 2^130 mod (2^130-5) = 5). Limb products are
' < 2^54 and convolution sums < 2^58 — comfortable in LongInteger.

' ---------------------------------------------------------------------------
' 32-bit word helpers
' ---------------------------------------------------------------------------

function ccXor32(a as longinteger, b as longinteger) as longinteger
    return (a or b) - (a and b)
end function

function ccAdd32(a as longinteger, b as longinteger) as longinteger
    return (a + b) mod 4294967296&
end function

function ccRotl32(v as longinteger, n as integer) as longinteger
    return ((v * cxPow2(n)) mod 4294967296&) + (v \ cxPow2(32 - n))
end function

' ---------------------------------------------------------------------------
' ChaCha20 block function (RFC 8439 section 2.3)
' ---------------------------------------------------------------------------

sub ccQuarterRound(s as object, a as integer, b as integer, c as integer, d as integer)
    s[a] = ccAdd32(s[a], s[b])
    s[d] = ccRotl32(ccXor32(s[d], s[a]), 16)
    s[c] = ccAdd32(s[c], s[d])
    s[b] = ccRotl32(ccXor32(s[b], s[c]), 12)
    s[a] = ccAdd32(s[a], s[b])
    s[d] = ccRotl32(ccXor32(s[d], s[a]), 8)
    s[c] = ccAdd32(s[c], s[d])
    s[b] = ccRotl32(ccXor32(s[b], s[c]), 7)
end sub

' 64-byte keystream block for (key, counter, nonce12).
function chachaBlock(key as object, counter as longinteger, nonce as object) as object
    consts = cxBytesFromAscii("expand 32-byte k")
    state = []
    for i = 0 to 3
        state.push(cxLoad32LE(consts, 4 * i))
    end for
    for i = 0 to 7
        state.push(cxLoad32LE(key, 4 * i))
    end for
    state.push(counter)
    for i = 0 to 2
        state.push(cxLoad32LE(nonce, 4 * i))
    end for

    work = []
    for i = 0 to 15
        work.push(state[i])
    end for
    for round = 1 to 10
        ccQuarterRound(work, 0, 4, 8, 12)
        ccQuarterRound(work, 1, 5, 9, 13)
        ccQuarterRound(work, 2, 6, 10, 14)
        ccQuarterRound(work, 3, 7, 11, 15)
        ccQuarterRound(work, 0, 5, 10, 15)
        ccQuarterRound(work, 1, 6, 11, 12)
        ccQuarterRound(work, 2, 7, 8, 13)
        ccQuarterRound(work, 3, 4, 9, 14)
    end for

    out = cxNewByteArray()
    for i = 0 to 15
        cxAppend32LE(out, ccAdd32(work[i], state[i]))
    end for
    return out
end function

' XOR data with the keystream starting at the given block counter.
function chachaXor(key as object, counter as longinteger, nonce as object, data as object) as object
    out = cxNewByteArray()
    ctr = counter
    offset = 0
    while offset < data.Count()
        block = chachaBlock(key, ctr, nonce)
        ctr = ctr + 1&
        chunkLen = data.Count() - offset
        if chunkLen > 64 then chunkLen = 64
        for i = 0 to chunkLen - 1
            out.Push(cxXor8(data.GetEntry(offset + i), block.GetEntry(i)))
        end for
        offset = offset + 64
    end while
    return out
end function

' ---------------------------------------------------------------------------
' Poly1305 (RFC 8439 section 2.5), radix-2^26 limbs
' ---------------------------------------------------------------------------

' Decode up to 17 bytes into 5 limbs of 26 bits (same overlapping-word
' decode as the X25519 limbs; bytes past the end read as zero).
function polyLimbsFromBytes(bytes as object) as object
    out = []
    for j = 0 to 4
        bitpos = 26 * j
        word = cxLoad32LE(bytes, bitpos \ 8)
        out.push((word \ cxPow2(bitpos mod 8)) mod 67108864&)
    end for
    return out
end function

' Carry sweep for the 5-limb accumulator, including the mod-2^130-5
' wrap: overflow out of limb 4 folds back into limb 0 times 5.
function polyCarry(h as object) as object
    out = []
    for i = 0 to 4
        out.push(h[i])
    end for
    for i = 0 to 3
        c = out[i] \ 67108864&
        out[i] = out[i] - c * 67108864&
        out[i + 1] = out[i + 1] + c
    end for
    c = out[4] \ 67108864&
    out[4] = out[4] - c * 67108864&
    out[0] = out[0] + 5& * c
    c = out[0] \ 67108864&
    out[0] = out[0] - c * 67108864&
    out[1] = out[1] + c
    return out
end function

function polyMul(h as object, r as object) as object
    t = []
    for i = 0 to 8
        t.push(0&)
    end for
    for i = 0 to 4
        for j = 0 to 4
            if i + j < 5
                t[i + j] = t[i + j] + h[i] * r[j]
            else
                t[i + j - 5] = t[i + j - 5] + 5& * h[i] * r[j]
            end if
        end for
    end for
    low = []
    for i = 0 to 4
        low.push(t[i])
    end for
    return polyCarry(low)
end function

' Serialize 5 limbs (value < 2^130) as 17 little-endian bytes.
function polyLimbsToBytes(h as object) as object
    ext = []
    for i = 0 to 4
        ext.push(h[i])
    end for
    ext.push(0&)
    out = cxNewByteArray()
    for i = 0 to 16
        bitpos = 8 * i
        j = bitpos \ 26
        offset = bitpos mod 26
        word = ext[j] \ cxPow2(offset)
        if offset <> 0 then word = word + ext[j + 1] * cxPow2(26 - offset)
        out.Push(int(word mod 256&))
    end for
    return out
end function

' floor(x / 2^26) for either sign of x (BrightScript "\" truncates
' toward zero). Same explicit-locals form as feFloorDiv26 in
' x25519.brs: the one-line negative form mis-parses under brs.
function ccFloorDiv26(x as longinteger) as longinteger
    if x >= 0& then return x \ 67108864&
    negated = 0& - x
    q = (negated + 67108863&) \ 67108864&
    return 0& - q
end function

' Poly1305 one-time authenticator: 32-byte one-time key, message ->
' 16-byte tag.
function poly1305Mac(oneTimeKey as object, msg as object) as object
    ' Clamp r in place on a copy (RFC 8439 section 2.5).
    rBytes = cxSliceBytes(oneTimeKey, 0, 16)
    rBytes.SetEntry(3, rBytes.GetEntry(3) and 15)
    rBytes.SetEntry(7, rBytes.GetEntry(7) and 15)
    rBytes.SetEntry(11, rBytes.GetEntry(11) and 15)
    rBytes.SetEntry(15, rBytes.GetEntry(15) and 15)
    rBytes.SetEntry(4, rBytes.GetEntry(4) and 252)
    rBytes.SetEntry(8, rBytes.GetEntry(8) and 252)
    rBytes.SetEntry(12, rBytes.GetEntry(12) and 252)
    r = polyLimbsFromBytes(rBytes)
    pad = cxSliceBytes(oneTimeKey, 16, 16)

    h = [0&, 0&, 0&, 0&, 0&]
    offset = 0
    while offset < msg.Count()
        chunkLen = msg.Count() - offset
        if chunkLen > 16 then chunkLen = 16
        block = cxNewByteArray()
        for i = 0 to chunkLen - 1
            block.Push(msg.GetEntry(offset + i))
        end for
        if chunkLen < 16 then block.Push(1)
        bl = polyLimbsFromBytes(block)
        if chunkLen = 16 then bl[4] = bl[4] + 16777216&
        for i = 0 to 4
            h[i] = h[i] + bl[i]
        end for
        h = polyMul(h, r)
        offset = offset + 16
    end while

    h = polyCarry(polyCarry(h))
    ' Conditional subtraction of p = 2^130-5 (limbs: 2^26-5, then
    ' 2^26-1 four times), run twice — the second pass is a no-op once
    ' h < p, and guards the boundary the single pass can leave. The
    ' subtraction and its acceptance are branchless, as in feEncode:
    ' the borrow comes from floor division and d is accepted through
    ' a mask-select instead of a branch-assign.
    plimbs = [67108859&, 67108863&, 67108863&, 67108863&, 67108863&]
    for attempt = 1 to 2
        d = []
        borrow = 0&
        for i = 0 to 4
            t = h[i] - plimbs[i] - borrow
            borrow = 0& - ccFloorDiv26(t)
            d.push(t + borrow * 67108864&)
        end for
        mask = borrow - 1&
        for i = 0 to 4
            sel = mask and ccXor32(h[i], d[i])
            h[i] = ccXor32(h[i], sel)
        end for
    end for

    ' Tag = (h + pad) mod 2^128, little-endian.
    raw = polyLimbsToBytes(h)
    out = cxNewByteArray()
    carry = 0
    for i = 0 to 15
        v = raw.GetEntry(i) + pad.GetEntry(i) + carry
        out.Push(v mod 256)
        carry = v \ 256
    end for
    return out
end function

' ---------------------------------------------------------------------------
' AEAD ChaCha20-Poly1305 (RFC 8439 section 2.8)
' ---------------------------------------------------------------------------

function chachaPolyMacData(aad as object, ciphertext as object) as object
    lens = cxNewByteArray()
    cxAppend64LE(lens, aad.Count())
    cxAppend64LE(lens, ciphertext.Count())
    aadPad = (16 - (aad.Count() mod 16)) mod 16
    ctPad = (16 - (ciphertext.Count() mod 16)) mod 16
    return cxConcatParts([aad, cxZeroBytes(aadPad), ciphertext, cxZeroBytes(ctPad), lens])
end function

function chachaPolyTag(key as object, nonce as object, aad as object, ciphertext as object) as object
    polyKeyBlock = chachaBlock(key, 0&, nonce)
    polyKey = cxSliceBytes(polyKeyBlock, 0, 32)
    return poly1305Mac(polyKey, chachaPolyMacData(aad, ciphertext))
end function

' Encrypt and append the 16-byte tag.
function chachaPolySeal(key as object, nonce as object, aad as object, plaintext as object) as object
    ciphertext = chachaXor(key, 1&, nonce, plaintext)
    tag = chachaPolyTag(key, nonce, aad, ciphertext)
    return cxConcat2(ciphertext, tag)
end function

' Verify the tag (constant-time) and decrypt. Returns invalid on any
' mismatch, like BouncyCastle's doFinal throwing on Android.
function chachaPolyOpen(key as object, nonce as object, aad as object, sealed as object) as object
    if sealed.Count() < 16 then return invalid
    ciphertext = cxSliceBytes(sealed, 0, sealed.Count() - 16)
    tag = cxSliceBytes(sealed, sealed.Count() - 16, 16)
    expected = chachaPolyTag(key, nonce, aad, ciphertext)
    if not cxConstantTimeEquals(tag, expected) then return invalid
    return chachaXor(key, 1&, nonce, ciphertext)
end function
