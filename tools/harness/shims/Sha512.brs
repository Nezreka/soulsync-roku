' Sha512.brs - pure-BrightScript SHA-512 (FIPS 180-4), desktop harness only.
'
' On a real Roku this is NOT needed: roEVPDigest does SHA-512 natively.
' It exists so the harness's roEVPDigest shim returns real SHA-512 values,
' which is what the Ed25519 verifier (source/connect/ed25519.brs) needs:
' k = SHA-512(R || A || M) mod L on every verify.
'
' Word representation (the signed-64-bit problem):
'   * A SHA-512 word is 64 bits; a BrightScript LongInteger is a SIGNED
'     64-bit integer, so a word is stored as its two's-complement bit
'     pattern in one LongInteger. Constants >= 2^63 are therefore written
'     below as negative decimal literals (value - 2^64). The K constants
'     and initial H were generated from the fractional parts of the cube
'     roots / square roots of the first primes (FIPS 180-4 sections
'     4.2.3 and 5.3.5) and verified against a reference implementation.
'   * Addition needs NO explicit masking: LongInteger arithmetic in brs
'     wraps modulo 2^64 (verified live: 9223372036854775807& + 1& =
'     -9223372036854775808&), so a + b IS the mod-2^64 sum of the bit
'     patterns. Multiplication wraps the same way.
'   * `and` / `or` operate on the bit pattern directly (verified:
'     (-1&) and 255& = 255&). There is no xor operator:
'     xor(a,b) = (a or b) - (a and b), which holds because or = and + xor
'     as bit patterns and the subtraction wraps. not(a) = -a - 1.
'   * `\` and `mod` are SIGNED operations (truncating division; mod takes
'     the dividend's sign), so they must never touch a word whose top bit
'     may be set. Logical shifts and byte extraction therefore go through
'     Shim64Hi / Shim64Lo, which split a word into two unsigned 32-bit
'     halves held in [0, 2^32) - for a negative word they work off the
'     complement (~a = -a - 1 >= 0) and complement the halves back. All
'     shift arithmetic then happens on non-negative values < 2^33 with
'     the proven ShimPow2 / "\" / "mod" pattern from Sha256.brs, and
'     Shim64Make reassembles the halves (via the complement again when
'     the top half has its high bit set, so no intermediate ever leaves
'     the signed-positive range).
'
' Entry point: Sha512Bytes(data) where data is an roArray of ints (0-255);
' returns an roArray of 64 ints. Sha512Hex(data) returns the lowercase hex.

function Shim64Add(a as longinteger, b as longinteger) as longinteger
    ' Wrapping LongInteger addition IS addition mod 2^64.
    return a + b
end function

function Shim64Xor(a as longinteger, b as longinteger) as longinteger
    return (a or b) - (a and b)
end function

function Shim64Not(a as longinteger) as longinteger
    return (0& - a) - 1&
end function

' Unsigned top 32 bits of the word's bit pattern, as a value in [0, 2^32).
function Shim64Hi(a as longinteger) as longinteger
    if a >= 0& then return a \ 4294967296&
    na = (0& - a) - 1&   ' ~a, non-negative
    return 4294967295& - (na \ 4294967296&)
end function

' Unsigned bottom 32 bits of the word's bit pattern, in [0, 2^32).
function Shim64Lo(a as longinteger) as longinteger
    if a >= 0& then return a mod 4294967296&
    na = (0& - a) - 1&   ' ~a, non-negative
    return 4294967295& - (na mod 4294967296&)
end function

' Reassemble a word from unsigned halves hi, lo in [0, 2^32).
function Shim64Make(hi as longinteger, lo as longinteger) as longinteger
    if hi < 2147483648&
        return hi * 4294967296& + lo
    end if
    ' Top bit set: build the complement (fits signed-positive), negate.
    comp = (4294967295& - hi) * 4294967296& + (4294967295& - lo)
    return (0& - comp) - 1&
end function

' Logical shift right by n (0-63), via the unsigned halves.
function Shim64Shr(a as longinteger, n as integer) as longinteger
    if n = 0 then return a
    if n < 32
        hi = Shim64Hi(a)
        lo = Shim64Lo(a)
        newHi = hi \ ShimPow2(n)
        newLo = (hi mod ShimPow2(n)) * ShimPow2(32 - n) + (lo \ ShimPow2(n))
        return Shim64Make(newHi, newLo)
    end if
    if n = 32 then return Shim64Hi(a)
    return Shim64Hi(a) \ ShimPow2(n - 32)
end function

' Rotate right by n (1-31) via the unsigned halves.
function Shim64RotrSmall(a as longinteger, n as integer) as longinteger
    hi = Shim64Hi(a)
    lo = Shim64Lo(a)
    newHi = (hi \ ShimPow2(n)) + (lo mod ShimPow2(n)) * ShimPow2(32 - n)
    newLo = (lo \ ShimPow2(n)) + (hi mod ShimPow2(n)) * ShimPow2(32 - n)
    return Shim64Make(newHi, newLo)
end function

' Rotate right by n (0-63). Rotations >= 32 swap the halves first.
function Shim64Rotr(a as longinteger, n as integer) as longinteger
    n = n mod 64
    if n = 0 then return a
    if n = 32 then return Shim64Make(Shim64Lo(a), Shim64Hi(a))
    if n > 32
        swapped = Shim64Make(Shim64Lo(a), Shim64Hi(a))
        return Shim64RotrSmall(swapped, n - 32)
    end if
    return Shim64RotrSmall(a, n)
end function

function Shim64Ch(x as longinteger, y as longinteger, z as longinteger) as longinteger
    return Shim64Xor((x and y), (Shim64Not(x) and z))
end function

function Shim64Maj(x as longinteger, y as longinteger, z as longinteger) as longinteger
    return Shim64Xor(Shim64Xor((x and y), (x and z)), (y and z))
end function

function Shim64BigS0(x as longinteger) as longinteger
    return Shim64Xor(Shim64Xor(Shim64Rotr(x, 28), Shim64Rotr(x, 34)), Shim64Rotr(x, 39))
end function

function Shim64BigS1(x as longinteger) as longinteger
    return Shim64Xor(Shim64Xor(Shim64Rotr(x, 14), Shim64Rotr(x, 18)), Shim64Rotr(x, 41))
end function

function Shim64SmallS0(x as longinteger) as longinteger
    return Shim64Xor(Shim64Xor(Shim64Rotr(x, 1), Shim64Rotr(x, 8)), Shim64Shr(x, 7))
end function

function Shim64SmallS1(x as longinteger) as longinteger
    return Shim64Xor(Shim64Xor(Shim64Rotr(x, 19), Shim64Rotr(x, 61)), Shim64Shr(x, 6))
end function

function ShimSha512K() as object
    return [
        4794697086780616226&, 8158064640168781261&, -5349999486874862801&, -1606136188198331460&,
        4131703408338449720&, 6480981068601479193&, -7908458776815382629&, -6116909921290321640&,
        -2880145864133508542&, 1334009975649890238&, 2608012711638119052&, 6128411473006802146&,
        8268148722764581231&, -9160688886553864527&, -7215885187991268811&, -4495734319001033068&,
        -1973867731355612462&, -1171420211273849373&, 1135362057144423861&, 2597628984639134821&,
        3308224258029322869&, 5365058923640841347&, 6679025012923562964&, 8573033837759648693&,
        -7476448914759557205&, -6327057829258317296&, -5763719355590565569&, -4658551843659510044&,
        -4116276920077217854&, -3051310485924567259&, 489312712824947311&, 1452737877330783856&,
        2861767655752347644&, 3322285676063803686&, 5560940570517711597&, 5996557281743188959&,
        7280758554555802590&, 8532644243296465576&, -9096487096722542874&, -7894198246740708037&,
        -6719396339535248540&, -6333637450476146687&, -4446306890439682159&, -4076793802049405392&,
        -3345356375505022440&, -2983346525034927856&, -860691631967231958&, 1182934255886127544&,
        1847814050463011016&, 2177327727835720531&, 2830643537854262169&, 3796741975233480872&,
        4115178125766777443&, 5681478168544905931&, 6601373596472566643&, 7507060721942968483&,
        8399075790359081724&, 8693463985226723168&, -8878714635349349518&, -8302665154208450068&,
        -8016688836872298968&, -6606660893046293015&, -4685533653050689259&, -4147400797238176981&,
        -3880063495543823972&, -3348786107499101689&, -1523767162380948706&, -757361751448694408&,
        500013540394364858&, 748580250866718886&, 1242879168328830382&, 1977374033974150939&,
        2944078676154940804&, 3659926193048069267&, 4368137639120453308&, 4836135668995329356&,
        5532061633213252278&, 6448918945643986474&, 6902733635092675308&, 7801388544844847127&
    ]
end function

function Sha512Bytes(data as object) as object
    k = ShimSha512K()
    h = [
        7640891576956012808&, -4942790177534073029&, 4354685564936845355&, -6534734903238641935&,
        5840696475078001361&, -7276294671716946913&, 2270897969802886507&, 6620516959819538809&
    ]

    ' Padding: 0x80, zeroes, then the 128-bit big-endian bit length.
    ' (The high 64 bits of the length are zero for any message this
    ' harness will ever hash; the low 64 bits are written in full.)
    msg = []
    for each b in data
        msg.push(b and 255)
    end for
    bitLen = msg.count() * 8
    msg.push(128)
    while (msg.count() mod 128) <> 112
        msg.push(0)
    end while
    for i = 1 to 8
        msg.push(0)
    end for
    lenHi = (bitLen \ 4294967296&) and 4294967295&
    lenLo = bitLen mod 4294967296&
    for shift = 24 to 0 step -8
        msg.push((lenHi \ ShimPow2(shift)) and 255)
    end for
    for shift = 24 to 0 step -8
        msg.push((lenLo \ ShimPow2(shift)) and 255)
    end for

    blockCount = msg.count() \ 128
    for blk = 0 to blockCount - 1
        base = blk * 128
        w = []
        for t = 0 to 15
            o = base + t * 8
            hiWord = (msg[o] * 16777216&) + (msg[o + 1] * 65536&) + (msg[o + 2] * 256&) + msg[o + 3]
            loWord = (msg[o + 4] * 16777216&) + (msg[o + 5] * 65536&) + (msg[o + 6] * 256&) + msg[o + 7]
            w.push(Shim64Make(hiWord, loWord))
        end for
        for t = 16 to 79
            sum = Shim64Add(w[t - 16], Shim64SmallS0(w[t - 15]))
            sum = Shim64Add(sum, w[t - 7])
            sum = Shim64Add(sum, Shim64SmallS1(w[t - 2]))
            w.push(sum)
        end for

        a = h[0] : b = h[1] : c = h[2] : d = h[3]
        e = h[4] : f = h[5] : g = h[6] : hh = h[7]

        for t = 0 to 79
            t1 = hh
            t1 = Shim64Add(t1, Shim64BigS1(e))
            t1 = Shim64Add(t1, Shim64Ch(e, f, g))
            t1 = Shim64Add(t1, k[t])
            t1 = Shim64Add(t1, w[t])
            t2 = Shim64Add(Shim64BigS0(a), Shim64Maj(a, b, c))
            hh = g : g = f : f = e
            e = Shim64Add(d, t1)
            d = c : c = b : b = a
            a = Shim64Add(t1, t2)
        end for

        h[0] = Shim64Add(h[0], a)
        h[1] = Shim64Add(h[1], b)
        h[2] = Shim64Add(h[2], c)
        h[3] = Shim64Add(h[3], d)
        h[4] = Shim64Add(h[4], e)
        h[5] = Shim64Add(h[5], f)
        h[6] = Shim64Add(h[6], g)
        h[7] = Shim64Add(h[7], hh)
    end for

    out = []
    for each word in h
        hiWord = Shim64Hi(word)
        loWord = Shim64Lo(word)
        for shift = 24 to 0 step -8
            out.push((hiWord \ ShimPow2(shift)) and 255)
        end for
        for shift = 24 to 0 step -8
            out.push((loWord \ ShimPow2(shift)) and 255)
        end for
    end for
    return out
end function

function Sha512Hex(data as object) as string
    digest = Sha512Bytes(data)
    out = ""
    for each b in digest
        out = out + ShimByteToHex(b)
    end for
    return out
end function
