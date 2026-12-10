' EvpDigest.brs - desktop shim for Roku's roEVPDigest.
'
' brs 0.45.0 does not implement roEVPDigest: CreateObject("roEVPDigest")
' returns invalid. This shim mirrors the component's call pattern:
'
'     digest = NewRoEVPDigest()
'     digest.SetAlgorithm("sha256")
'     digest.Init()
'     digest.Update(someByteArrayShim)
'     result = digest.Final()          ' -> NewRoByteArray() shim object
'
' "sha256" and "sha512" are supported (backed by the pure-BrightScript
' SHA-256 in Sha256.brs and SHA-512 in Sha512.brs). SetAlgorithm returns
' false for anything else. Update accepts a byte-array shim object
' (anything with a "bytes" roArray field) or a plain string (taken as
' ASCII bytes), matching how the Connect code feeds it. Final() returns
' a byte-array shim object (NewRoByteArray()), the same shape for both
' algorithms. One-shot conveniences: ShimDigestSha256(data) -> roArray
' of 32 ints, ShimDigestSha512(data) -> roArray of 64 ints.

function NewRoEVPDigest() as object
    d = { algorithm: "", buffer: [] }

    d.SetAlgorithm = function(name as string) as boolean
        if lcase(name) = "sha256"
            m.algorithm = "sha256"
            return true
        end if
        if lcase(name) = "sha512"
            m.algorithm = "sha512"
            return true
        end if
        return false
    end function

    d.Init = function() as boolean
        m.buffer = []
        return true
    end function

    d.Update = function(data as dynamic) as boolean
        ints = ShimDigestCoerce(data)
        if ints = invalid then return false
        for each b in ints
            m.buffer.push(b)
        end for
        return true
    end function

    d.Final = function() as object
        if m.algorithm = "sha256"
            return RoByteArrayFromInts(Sha256Bytes(m.buffer))
        end if
        if m.algorithm = "sha512"
            return RoByteArrayFromInts(Sha512Bytes(m.buffer))
        end if
        return NewRoByteArray()
    end function

    return d
end function

' Coerce an Update()/HMAC input into an roArray of ints (0-255).
' Accepts: byte-array shim (object with "bytes"), roArray of ints, string.
function ShimDigestCoerce(data as dynamic) as dynamic
    if type(data) = "String" or type(data) = "roString"
        ints = []
        for i = 1 to len(data)
            ints.push(asc(mid(data, i, 1)))
        end for
        return ints
    end if
    if type(data) = "roArray"
        return data
    end if
    if type(data) = "roAssociativeArray"
        if data.bytes <> invalid then return data.bytes
    end if
    return invalid
end function

function ShimDigestSha256(data as dynamic) as object
    ints = ShimDigestCoerce(data)
    if ints = invalid then return []
    return Sha256Bytes(ints)
end function

function ShimDigestSha512(data as dynamic) as object
    ints = ShimDigestCoerce(data)
    if ints = invalid then return []
    return Sha512Bytes(ints)
end function
