' Sha256.brs - pure-BrightScript SHA-256 (FIPS 180-4), desktop harness only.
'
' On a real Roku this is NOT needed: roEVPDigest does SHA-256 natively.
' It exists so the harness's roEVPDigest / roHMAC shims return real values,
' which lets desktop tests run HKDF / HPKE conformance vectors end to end.
'
' Implementation notes (hard-won, see README):
'   * 32-bit words are held in LongInteger variables in range [0, 2^32).
'   * BrightScript has no XOR operator and no shift operators:
'       xor(a,b)  = (a or b) - (a and b)
'       not(a)    = 4294967295 - a            (within 32 bits)
'       shr(a,n)  = a \ 2^n                   (integer division)
'       rotr(a,n) = shr(a,n) + (a mod 2^n) * 2^(32-n), mod 2^32
'   * Use "\" (integer division), never "/": in brs, "/" on LongInteger
'     goes through float and silently loses low bits on large values.
'   * LongInteger literals take a trailing "&" (e.g. 4294967295&). Do NOT
'     put the "&" suffix on variable names in bitwise expressions - the
'     brs parser rejects `a& and b&`; plain names holding LongInteger
'     values work fine.
'
' Entry point: Sha256Bytes(data) where data is an roArray of ints (0-255);
' returns an roArray of 32 ints. Sha256Hex(data) returns the lowercase hex.

function ShimPow2(n as integer) as longinteger
    table = [
        1&, 2&, 4&, 8&, 16&, 32&, 64&, 128&,
        256&, 512&, 1024&, 2048&, 4096&, 8192&, 16384&, 32768&,
        65536&, 131072&, 262144&, 524288&, 1048576&, 2097152&, 4194304&, 8388608&,
        16777216&, 33554432&, 67108864&, 134217728&, 268435456&, 536870912&, 1073741824&, 2147483648&
    ]
    return table[n]
end function

function ShimAdd32(a as longinteger, b as longinteger) as longinteger
    return (a + b) mod 4294967296&
end function

function ShimXor32(a as longinteger, b as longinteger) as longinteger
    return (a or b) - (a and b)
end function

function ShimNot32(a as longinteger) as longinteger
    return 4294967295& - a
end function

function ShimShr32(a as longinteger, n as integer) as longinteger
    return a \ ShimPow2(n)
end function

function ShimRotr32(a as longinteger, n as integer) as longinteger
    hi = a \ ShimPow2(n)
    lo = a mod ShimPow2(n)
    return (hi + lo * ShimPow2(32 - n)) mod 4294967296&
end function

function ShimCh(x as longinteger, y as longinteger, z as longinteger) as longinteger
    return ShimXor32((x and y), (ShimNot32(x) and z))
end function

function ShimMaj(x as longinteger, y as longinteger, z as longinteger) as longinteger
    return ShimXor32(ShimXor32((x and y), (x and z)), (y and z))
end function

function ShimBigS0(x as longinteger) as longinteger
    return ShimXor32(ShimXor32(ShimRotr32(x, 2), ShimRotr32(x, 13)), ShimRotr32(x, 22))
end function

function ShimBigS1(x as longinteger) as longinteger
    return ShimXor32(ShimXor32(ShimRotr32(x, 6), ShimRotr32(x, 11)), ShimRotr32(x, 25))
end function

function ShimSmallS0(x as longinteger) as longinteger
    return ShimXor32(ShimXor32(ShimRotr32(x, 7), ShimRotr32(x, 18)), ShimShr32(x, 3))
end function

function ShimSmallS1(x as longinteger) as longinteger
    return ShimXor32(ShimXor32(ShimRotr32(x, 17), ShimRotr32(x, 19)), ShimShr32(x, 10))
end function

function ShimSha256K() as object
    return [
        1116352408&, 1899447441&, 3049323471&, 3921009573&,
        961987163&, 1508970993&, 2453635748&, 2870763221&,
        3624381080&, 310598401&, 607225278&, 1426881987&,
        1925078388&, 2162078206&, 2614888103&, 3248222580&,
        3835390401&, 4022224774&, 264347078&, 604807628&,
        770255983&, 1249150122&, 1555081692&, 1996064986&,
        2554220882&, 2821834349&, 2952996808&, 3210313671&,
        3336571891&, 3584528711&, 113926993&, 338241895&,
        666307205&, 773529912&, 1294757372&, 1396182291&,
        1695183700&, 1986661051&, 2177026350&, 2456956037&,
        2730485921&, 2820302411&, 3259730800&, 3345764771&,
        3516065817&, 3600352804&, 4094571909&, 275423344&,
        430227734&, 506948616&, 659060556&, 883997877&,
        958139571&, 1322822218&, 1537002063&, 1747873779&,
        1955562222&, 2024104815&, 2227730452&, 2361852424&,
        2428436474&, 2756734187&, 3204031479&, 3329325298&
    ]
end function

function Sha256Bytes(data as object) as object
    k = ShimSha256K()
    h = [
        1779033703&, 3144134277&, 1013904242&, 2773480762&,
        1359893119&, 2600822924&, 528734635&, 1541459225&
    ]

    ' Padding: 0x80, zeroes, then 64-bit big-endian bit length.
    msg = []
    for each b in data
        msg.push(b and 255)
    end for
    bitLen = msg.count() * 8
    msg.push(128)
    while (msg.count() mod 64) <> 56
        msg.push(0)
    end while
    lenHi = (bitLen \ 4294967296&) and 4294967295&
    lenLo = bitLen mod 4294967296&
    for shift = 24 to 0 step -8
        msg.push((lenHi \ ShimPow2(shift)) and 255)
    end for
    for shift = 24 to 0 step -8
        msg.push((lenLo \ ShimPow2(shift)) and 255)
    end for

    blockCount = msg.count() \ 64
    for blk = 0 to blockCount - 1
        base = blk * 64
        w = []
        for t = 0 to 15
            o = base + t * 4
            word = (msg[o] * 16777216&) + (msg[o + 1] * 65536&) + (msg[o + 2] * 256&) + msg[o + 3]
            w.push(word)
        end for
        for t = 16 to 63
            s0 = ShimSmallS0(w[t - 15])
            s1 = ShimSmallS1(w[t - 2])
            sum = ShimAdd32(w[t - 16], s0)
            sum = ShimAdd32(sum, w[t - 7])
            sum = ShimAdd32(sum, s1)
            w.push(sum)
        end for

        a = h[0] : b = h[1] : c = h[2] : d = h[3]
        e = h[4] : f = h[5] : g = h[6] : hh = h[7]

        for t = 0 to 63
            t1 = hh
            t1 = ShimAdd32(t1, ShimBigS1(e))
            t1 = ShimAdd32(t1, ShimCh(e, f, g))
            t1 = ShimAdd32(t1, k[t])
            t1 = ShimAdd32(t1, w[t])
            t2 = ShimAdd32(ShimBigS0(a), ShimMaj(a, b, c))
            hh = g : g = f : f = e
            e = ShimAdd32(d, t1)
            d = c : c = b : b = a
            a = ShimAdd32(t1, t2)
        end for

        h[0] = ShimAdd32(h[0], a)
        h[1] = ShimAdd32(h[1], b)
        h[2] = ShimAdd32(h[2], c)
        h[3] = ShimAdd32(h[3], d)
        h[4] = ShimAdd32(h[4], e)
        h[5] = ShimAdd32(h[5], f)
        h[6] = ShimAdd32(h[6], g)
        h[7] = ShimAdd32(h[7], hh)
    end for

    out = []
    for each word in h
        for shift = 24 to 0 step -8
            out.push((word \ ShimPow2(shift)) and 255)
        end for
    end for
    return out
end function

function Sha256Hex(data as object) as string
    digest = Sha256Bytes(data)
    out = ""
    for each b in digest
        out = out + ShimByteToHex(b)
    end for
    return out
end function
