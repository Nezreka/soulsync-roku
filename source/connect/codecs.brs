' codecs.brs — byte codecs and small helpers for SoulSync Connect.
'
' Pure-BrightScript counterparts of the Android core/connect CryptoUtils:
' hex, base64url (unpadded encoding; the decoder also accepts padded
' input, see cxB64UrlDecode), byte-array plumbing, constant-time
' compare, little-endian load/store, and SHA-256 / HMAC-SHA256.
'
' Bytes are "byte array" objects throughout, matching the Android
' ByteArray shapes. Two portability rules, both forced by the desktop
' test harness (brs) and true on device too:
' - Byte arrays are created ONLY through cxNewByteArray() and accessed
'   ONLY through GetEntry/SetEntry/Push/Count. On device the factory
'   returns a real roByteArray; under brs, CreateObject("roByteArray")
'   returns invalid and the factory falls back to the harness shim
'   (NewRoByteArray), which implements the same method names.
' - SHA-256 / HMAC go through cxSha256Bytes / cxHmacSha256, which use
'   the native roEVPDigest / roHMAC on device and the harness shims
'   (identical math) under brs.
'
' BrightScript has no XOR operator and no shift operators, on Roku or
' in brs: xor(a, b) is spelled (a or b) - (a and b), shifts are \ and
' multiplication by powers of two, and / is never used on LongInteger
' (it routes through float and corrupts low bits).
'
' All functions are prefixed cx* — BrightScript source files share one
' global namespace, so every library in source/ uses its own prefix.

' ---------------------------------------------------------------------------
' Factory
' ---------------------------------------------------------------------------

function cxNewByteArray() as object
    ba = CreateObject("roByteArray")
    if ba = invalid then ba = NewRoByteArray()
    return ba
end function

' ---------------------------------------------------------------------------
' Construction / copying
' ---------------------------------------------------------------------------

' n zero bytes.
function cxZeroBytes(n as integer) as object
    ba = cxNewByteArray()
    for i = 1 to n
        ba.Push(0)
    end for
    return ba
end function

' n copies of one byte value (0-255).
function cxFilledBytes(n as integer, value as integer) as object
    ba = cxNewByteArray()
    for i = 1 to n
        ba.Push(value)
    end for
    return ba
end function

function cxCopyBytes(src as object) as object
    out = cxNewByteArray()
    for i = 0 to src.Count() - 1
        out.Push(src.GetEntry(i))
    end for
    return out
end function

' Bytes [start, start+length) of src; length is clamped to what exists.
function cxSliceBytes(src as object, start as integer, length as integer) as object
    out = cxNewByteArray()
    lastIdx = start + length
    if lastIdx > src.Count() then lastIdx = src.Count()
    for i = start to lastIdx - 1
        out.Push(src.GetEntry(i))
    end for
    return out
end function

' Concatenate an roArray of byte arrays, in order.
function cxConcatParts(parts as object) as object
    out = cxNewByteArray()
    for each part in parts
        for i = 0 to part.Count() - 1
            out.Push(part.GetEntry(i))
        end for
    end for
    return out
end function

function cxConcat2(a as object, b as object) as object
    return cxConcatParts([a, b])
end function

' XOR of two bytes (0-255). BrightScript has no xor operator:
' xor(a, b) = (a or b) - (a and b).
function cxXor8(a as integer, b as integer) as integer
    return (a or b) - (a and b)
end function

' Byte-wise XOR of two equal-length byte arrays.
function cxXorBytes(a as object, b as object) as object
    out = cxNewByteArray()
    for i = 0 to a.Count() - 1
        out.Push(cxXor8(a.GetEntry(i), b.GetEntry(i)))
    end for
    return out
end function

' Ordinary (not constant-time) equality — tests and non-secret data only.
function cxBytesEqual(a as object, b as object) as boolean
    if a.Count() <> b.Count() then return false
    for i = 0 to a.Count() - 1
        if a.GetEntry(i) <> b.GetEntry(i) then return false
    end for
    return true
end function

' Constant-time equality, the MessageDigest.isEqual counterpart used for
' lookup_id / code_hash checks in the Option B pipeline. Length mismatch
' returns immediately (lengths here are public); content comparison
' never exits early.
function cxConstantTimeEquals(a as object, b as object) as boolean
    if a.Count() <> b.Count() then return false
    acc = 0
    for i = 0 to a.Count() - 1
        acc = acc or cxXor8(a.GetEntry(i), b.GetEntry(i))
    end for
    return acc = 0
end function

' ---------------------------------------------------------------------------
' ASCII strings <-> bytes (HPKE labels, suite IDs)
' ---------------------------------------------------------------------------

function cxBytesFromAscii(s as string) as object
    ba = cxNewByteArray()
    ba.FromAsciiString(s)
    return ba
end function

function cxBytesToAscii(ba as object) as string
    return ba.ToAsciiString()
end function

' ---------------------------------------------------------------------------
' Hex
' ---------------------------------------------------------------------------

function cxHexEncode(bytes as object) as string
    digits = "0123456789abcdef"
    out = ""
    for i = 0 to bytes.Count() - 1
        v = bytes.GetEntry(i)
        out = out + mid(digits, (v \ 16) + 1, 1) + mid(digits, (v mod 16) + 1, 1)
    end for
    return out
end function

' Hex string -> bytes, or invalid on odd length / non-hex characters.
function cxHexDecode(s as string) as object
    if (len(s) mod 2) <> 0 then return invalid
    out = cxNewByteArray()
    for i = 0 to len(s) - 1 step 2
        hi = cxHexDigit(mid(s, i + 1, 1))
        lo = cxHexDigit(mid(s, i + 2, 1))
        if hi < 0 or lo < 0 then return invalid
        out.Push(hi * 16 + lo)
    end for
    return out
end function

function cxHexDigit(c as string) as integer
    code = asc(c)
    if code >= 48 and code <= 57 then return code - 48   ' 0-9
    if code >= 97 and code <= 102 then return code - 87  ' a-f
    if code >= 65 and code <= 70 then return code - 55   ' A-F
    return -1
end function

' ---------------------------------------------------------------------------
' Base64url (RFC 4648 section 5) — Roku's base64 codec is the standard
' alphabet with padding, so this codec is hand-rolled. The encoder
' emits the unpadded form; the decoder additionally accepts padded
' input (see the L2 note on cxB64UrlDecode).
' ---------------------------------------------------------------------------

function cxB64UrlEncode(bytes as object) as string
    alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
    out = ""
    n = bytes.Count()
    i = 0
    while i + 3 <= n
        v = bytes.GetEntry(i) * 65536 + bytes.GetEntry(i + 1) * 256 + bytes.GetEntry(i + 2)
        out = out + mid(alphabet, (v \ 262144) + 1, 1)
        out = out + mid(alphabet, ((v \ 4096) mod 64) + 1, 1)
        out = out + mid(alphabet, ((v \ 64) mod 64) + 1, 1)
        out = out + mid(alphabet, (v mod 64) + 1, 1)
        i = i + 3
    end while
    remaining = n - i
    if remaining = 1
        v = bytes.GetEntry(i) * 65536
        out = out + mid(alphabet, (v \ 262144) + 1, 1)
        out = out + mid(alphabet, ((v \ 4096) mod 64) + 1, 1)
    else if remaining = 2
        v = bytes.GetEntry(i) * 65536 + bytes.GetEntry(i + 1) * 256
        out = out + mid(alphabet, (v \ 262144) + 1, 1)
        out = out + mid(alphabet, ((v \ 4096) mod 64) + 1, 1)
        out = out + mid(alphabet, ((v \ 64) mod 64) + 1, 1)
    end if
    return out
end function

' Base64url -> bytes, or invalid on a bad character, bad padding, or
' an impossible length (length mod 4 = 1).
'
' Padding (L2 decision): the decoder accepts-and-strips trailing '='
' padding, for parity with java.util.Base64's URL decoder, which the
' Android side uses — the padded and unpadded spellings of a value
' decode identically. Padding must be exactly right when present:
' none for a core length mod 4 of 0, "==" for 2, "=" for 3, and never
' more than two '=' in total; an '=' anywhere else is a bad
' character. All other strictness is unchanged.
'
' Trailing pad BITS are not checked (L1, accepted deliberately):
' "YR" decodes to the same byte as the canonical "YQ". That leniency
' is safe here because every value this codec carries in the Connect
' pipeline is bound by a signature or hash check over the DECODED
' bytes (the HPKE envelope, code_hash, lookup_id), so a
' non-canonical spelling cannot change what gets accepted.
function cxB64UrlDecode(s as string) as object
    ' Count and strip trailing '=' padding.
    core = s
    padCount = 0
    while core <> "" and right(core, 1) = "="
        core = left(core, len(core) - 1)
        padCount = padCount + 1
    end while
    if padCount > 2 then return invalid
    coreMod = len(core) mod 4
    if coreMod = 1 then return invalid
    if padCount > 0
        if coreMod = 0 then return invalid
        if coreMod = 2 and padCount <> 2 then return invalid
        if coreMod = 3 and padCount <> 1 then return invalid
    end if
    out = cxNewByteArray()
    acc = 0
    nbits = 0
    for i = 1 to len(core)
        v = cxB64UrlValue(mid(core, i, 1))
        if v < 0 then return invalid
        acc = acc * 64 + v
        nbits = nbits + 6
        while nbits >= 8
            nbits = nbits - 8
            out.Push((acc \ cxPow2Int(nbits)) mod 256)
            acc = acc mod cxPow2Int(nbits)
        end while
    end for
    if nbits = 6 then return invalid
    return out
end function

function cxB64UrlValue(c as string) as integer
    code = asc(c)
    if code >= 65 and code <= 90 then return code - 65    ' A-Z
    if code >= 97 and code <= 122 then return code - 71   ' a-z
    if code >= 48 and code <= 57 then return code + 4     ' 0-9
    if c = "-" then return 62
    if c = "_" then return 63
    return -1
end function

' ---------------------------------------------------------------------------
' Small integer powers of two (Integer and LongInteger flavors)
' ---------------------------------------------------------------------------

function cxPow2Int(n as integer) as integer
    v = 1
    for i = 1 to n
        v = v * 2
    end for
    return v
end function

function cxPow2(n as integer) as longinteger
    v = 1&
    for i = 1 to n
        v = v * 2&
    end for
    return v
end function

' ---------------------------------------------------------------------------
' Little-endian load/store. Loads return LongInteger so 32-bit values
' keep their full unsigned range (BrightScript Integer is signed
' 32-bit). Out-of-range bytes read as zero (GetEntry semantics), which
' the limb decoders rely on.
' ---------------------------------------------------------------------------

function cxByteAt(bytes as object, idx as integer) as integer
    if idx < 0 or idx >= bytes.Count() then return 0
    return bytes.GetEntry(idx)
end function

function cxLoad32LE(bytes as object, offset as integer) as longinteger
    v = cxByteAt(bytes, offset)
    v = v + cxByteAt(bytes, offset + 1) * 256&
    v = v + cxByteAt(bytes, offset + 2) * 65536&
    return v + cxByteAt(bytes, offset + 3) * 16777216&
end function

function cxLoad16LE(bytes as object, offset as integer) as integer
    return cxByteAt(bytes, offset) + cxByteAt(bytes, offset + 1) * 256
end function

' Append value (taken mod 2^32) as 4 little-endian bytes.
sub cxAppend32LE(out as object, value as longinteger)
    v = value mod 4294967296&
    out.Push(int(v mod 256&))
    out.Push(int((v \ 256&) mod 256&))
    out.Push(int((v \ 65536&) mod 256&))
    out.Push(int((v \ 16777216&) mod 256&))
end sub

' Append a non-negative length as 8 little-endian bytes (AEAD length
' block encoding).
sub cxAppend64LE(out as object, value as longinteger)
    v = value
    for i = 1 to 8
        out.Push(int(v mod 256&))
        v = v \ 256&
    end for
end sub

' ---------------------------------------------------------------------------
' SHA-256 and HMAC-SHA256. On device these are the native roEVPDigest /
' roHMAC; under the desktop harness they are the harness shims, which
' compute identical values. roEVPDigest.Process returns the digest as a
' hex string on device, so the device branch converts back to bytes.
' ---------------------------------------------------------------------------

function cxSha256Bytes(data as object) as object
    digest = CreateObject("roEVPDigest")
    if digest <> invalid
        digest.Setup("sha256")
        hex = digest.Process(data)
        ' A failed native digest fails cleanly (invalid) — never
        ' throw inside FromHexString on an invalid result, and never
        ' hand back a short or garbled digest.
        if hex = invalid then return invalid
        if len(hex) <> 64 then return invalid
        out = cxNewByteArray()
        out.FromHexString(lcase(hex))
        if out.Count() <> 32 then return invalid
        return out
    end if
    shim = NewRoEVPDigest()
    shim.SetAlgorithm("sha256")
    shim.Init()
    shim.Update(data)
    return shim.Final()
end function

function cxSha256Hex(data as object) as string
    return cxHexEncode(cxSha256Bytes(data))
end function

' code_hash = lowercase hex SHA-256 of the code as UTF-8 (ASCII here).
function cxSha256HexOfAscii(s as string) as string
    return cxSha256Hex(cxBytesFromAscii(s))
end function

function cxHmacSha256(key as object, data as object) as object
    hmac = CreateObject("roHMAC")
    if hmac <> invalid
        hmac.Setup("sha256", key)
        result = hmac.Process(data)
        ' Same clean-failure rule as cxSha256Bytes: a failed native
        ' HMAC returns invalid, not an empty or short byte array.
        if result = invalid then return invalid
        if result.Count() <> 32 then return invalid
        return result
    end if
    shim = NewRoHMAC()
    shim.SetAlgorithm("sha256")
    shim.SetKey(key)
    shim.Init()
    shim.Update(data)
    return shim.Final()
end function
