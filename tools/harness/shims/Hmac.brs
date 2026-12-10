' Hmac.brs - desktop shim for Roku's roHMAC.
'
' brs 0.45.0 does not implement roHMAC: CreateObject("roHMAC") returns
' invalid. This shim mirrors the component's call pattern:
'
'     hmac = NewRoHMAC()
'     hmac.SetAlgorithm("sha256")
'     hmac.SetKey(keyByteArrayShim)
'     hmac.Init()
'     hmac.Update(dataByteArrayShim)
'     result = hmac.Final()            ' -> NewRoByteArray() shim object
'
' Only "sha256" is supported, computed as real HMAC (RFC 2104) over the
' pure-BrightScript SHA-256 in Sha256.brs, so HKDF (RFC 5869) built on top
' of this shim produces genuine values that can be checked against the
' SoulSync Connect conformance vectors. One-shot convenience:
' ShimHmacSha256(keyInts, dataInts) -> roArray of 32 ints.

function NewRoHMAC() as object
    h = { algorithm: "", keyBytes: [], buffer: [] }

    h.SetAlgorithm = function(name as string) as boolean
        if lcase(name) = "sha256"
            m.algorithm = "sha256"
            return true
        end if
        return false
    end function

    h.SetKey = function(key as dynamic) as boolean
        ints = ShimDigestCoerce(key)
        if ints = invalid then return false
        m.keyBytes = ints
        return true
    end function

    h.Init = function() as boolean
        m.buffer = []
        return true
    end function

    h.Update = function(data as dynamic) as boolean
        ints = ShimDigestCoerce(data)
        if ints = invalid then return false
        for each b in ints
            m.buffer.push(b)
        end for
        return true
    end function

    h.Final = function() as object
        if m.algorithm <> "sha256" then return NewRoByteArray()
        digest = ShimHmacSha256(m.keyBytes, m.buffer)
        return RoByteArrayFromInts(digest)
    end function

    return h
end function

function ShimHmacSha256(keyInts as object, dataInts as object) as object
    blockSize = 64
    key = []
    for each b in keyInts
        key.push(b and 255)
    end for
    if key.count() > blockSize
        key = Sha256Bytes(key)
    end if
    while key.count() < blockSize
        key.push(0)
    end while

    inner = []
    for each b in key
        inner.push(ShimXor32(b, 54) and 255)   ' 0x36
    end for
    for each b in dataInts
        inner.push(b and 255)
    end for
    innerHash = Sha256Bytes(inner)

    outer = []
    for each b in key
        outer.push(ShimXor32(b, 92) and 255)   ' 0x5c
    end for
    for each b in innerHash
        outer.push(b)
    end for
    return Sha256Bytes(outer)
end function
