' ByteArray.brs - desktop shim for Roku's roByteArray.
'
' brs 0.45.0 does not implement roByteArray at all: CreateObject("roByteArray")
' returns invalid. This shim provides the subset of the ifByteArray / ifArray
' interface that the SoulSync Connect crypto code uses, backed by an roArray
' of integers (0-255) stored in the "bytes" field of an roAssociativeArray.
' Methods are function fields; BrightScript binds `m` to the AA on method
' calls, which is the classic pre-SceneGraph "class" pattern and works in brs.
'
' Usage in harness tests (instead of CreateObject("roByteArray")):
'     ba = NewRoByteArray()
'     ba.FromHexString("deadbeef")
'
' Implemented: Count, IsEmpty, Clear, Push, Pop, Shift, Unshift, GetEntry,
' SetEntry, Delete, FromHexString, ToHexString, FromAsciiString,
' ToAsciiString, FromBase64String, ToBase64String.
' Not implemented (not used by the crypto code): GetSignedByte,
' GetMetadata/setMetadata, ifEnum (Reset/Next/IsNext).

function NewRoByteArray() as object
    ba = { bytes: [] }

    ba.Count = function() as integer
        return m.bytes.count()
    end function

    ba.IsEmpty = function() as boolean
        return m.bytes.count() = 0
    end function

    ba.Clear = sub() as void
        m.bytes.clear()
    end sub

    ba.Push = sub(b as integer) as void
        m.bytes.push(b and 255)
    end sub

    ba.Pop = function() as integer
        if m.bytes.count() = 0 then return 0
        return m.bytes.pop()
    end function

    ba.Shift = function() as integer
        if m.bytes.count() = 0 then return 0
        return m.bytes.shift()
    end function

    ba.Unshift = sub(b as integer) as void
        m.bytes.unshift(b and 255)
    end sub

    ba.GetEntry = function(i as integer) as integer
        if i < 0 or i >= m.bytes.count() then return 0
        return m.bytes[i]
    end function

    ' roByteArray.SetEntry auto-extends with zeroes, like the real component.
    ba.SetEntry = sub(i as integer, b as integer) as void
        while m.bytes.count() <= i
            m.bytes.push(0)
        end while
        m.bytes[i] = b and 255
    end sub

    ba.Delete = function(i as integer) as boolean
        if i < 0 or i >= m.bytes.count() then return false
        m.bytes.delete(i)
        return true
    end function

    ba.FromHexString = function(s as string) as boolean
        result = []
        if (len(s) mod 2) <> 0 then return false
        for i = 1 to len(s) step 2
            hi = ShimHexValue(mid(s, i, 1))
            lo = ShimHexValue(mid(s, i + 1, 1))
            if hi < 0 or lo < 0 then return false
            result.push(hi * 16 + lo)
        end for
        m.bytes = result
        return true
    end function

    ba.ToHexString = function() as string
        out = ""
        for each b in m.bytes
            out = out + ShimByteToHex(b)
        end for
        return out
    end function

    ba.FromAsciiString = sub(s as string) as void
        result = []
        for i = 1 to len(s)
            result.push(asc(mid(s, i, 1)))
        end for
        m.bytes = result
    end sub

    ba.ToAsciiString = function() as string
        out = ""
        for each b in m.bytes
            out = out + chr(b)
        end for
        return out
    end function

    ba.FromBase64String = function(s as string) as boolean
        decoded = ShimBase64Decode(s)
        if decoded = invalid then return false
        m.bytes = decoded
        return true
    end function

    ba.ToBase64String = function() as string
        return ShimBase64Encode(m.bytes)
    end function

    return ba
end function

' Convenience: build a shim byte array from a plain roArray of ints.
function RoByteArrayFromInts(ints as object) as object
    ba = NewRoByteArray()
    for each b in ints
        ba.Push(b)
    end for
    return ba
end function

' Convenience: hex string -> shim byte array (invalid on bad input).
function RoByteArrayFromHex(s as string) as object
    ba = NewRoByteArray()
    if not ba.FromHexString(s) then return invalid
    return ba
end function

function ShimHexValue(c as string) as integer
    code = asc(c)
    if code >= 48 and code <= 57 then return code - 48   ' 0-9
    if code >= 97 and code <= 102 then return code - 87  ' a-f
    if code >= 65 and code <= 70 then return code - 55   ' A-F
    return -1
end function

function ShimByteToHex(b as integer) as string
    digits = "0123456789abcdef"
    hi = (b and 240) \ 16
    lo = b and 15
    return mid(digits, hi + 1, 1) + mid(digits, lo + 1, 1)
end function

function ShimBase64Alphabet() as string
    return "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
end function

function ShimBase64Value(c as string) as integer
    alphabet = ShimBase64Alphabet()
    for i = 1 to len(alphabet)
        if mid(alphabet, i, 1) = c then return i - 1
    end for
    return -1
end function

function ShimBase64Encode(bytes as object) as string
    alphabet = ShimBase64Alphabet()
    out = ""
    i = 0
    n = bytes.count()
    while i < n
        b0 = bytes[i]
        b1 = -1
        b2 = -1
        if i + 1 < n then b1 = bytes[i + 1]
        if i + 2 < n then b2 = bytes[i + 2]
        out = out + mid(alphabet, (b0 \ 4) + 1, 1)
        if b1 < 0
            out = out + mid(alphabet, ((b0 and 3) * 16) + 1, 1) + "=="
        else if b2 < 0
            out = out + mid(alphabet, (((b0 and 3) * 16) + (b1 \ 16)) + 1, 1)
            out = out + mid(alphabet, ((b1 and 15) * 4) + 1, 1) + "="
        else
            out = out + mid(alphabet, (((b0 and 3) * 16) + (b1 \ 16)) + 1, 1)
            out = out + mid(alphabet, (((b1 and 15) * 4) + (b2 \ 64)) + 1, 1)
            out = out + mid(alphabet, (b2 and 63) + 1, 1)
        end if
        i = i + 3
    end while
    return out
end function

function ShimBase64Decode(s as string) as dynamic
    result = []
    quad = []
    for i = 1 to len(s)
        c = mid(s, i, 1)
        if c = "="
            quad.push(-2)
        else
            v = ShimBase64Value(c)
            if v < 0 then return invalid
            quad.push(v)
        end if
        if quad.count() = 4
            if quad[2] = -2
                result.push((quad[0] * 4) + (quad[1] \ 16))
            else if quad[3] = -2
                result.push((quad[0] * 4) + (quad[1] \ 16))
                result.push(((quad[1] and 15) * 16) + (quad[2] \ 4))
            else
                result.push((quad[0] * 4) + (quad[1] \ 16))
                result.push(((quad[1] and 15) * 16) + (quad[2] \ 4))
                result.push(((quad[2] and 3) * 64) + quad[3])
            end if
            quad = []
        end if
    end for
    if quad.count() <> 0 then return invalid
    return result
end function
