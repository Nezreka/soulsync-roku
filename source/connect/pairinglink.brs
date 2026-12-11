' pairinglink.brs — pairing links from the QR in SoulSync
' Settings > Devices.
'
' Port of Android PairingLink.kt (+ PairingLinkDecision),
' core/connect:
'   soulsync://pair?d=<base64url of {v, lookup_id, fingerprint,
'                                      addresses, code}>
'
' The link only fills the pairing screen in. The code still goes
' through the normal lookup (local first, then the relay) and the
' user still confirms the fingerprint; the link's fingerprint is
' one more check on top (the answer must match it).
'
' plParse returns an AA instead of throwing:
'   success: { ok: true, code: <normalized code>, code_text:
'              <the code grouped XXXX-XXXX-XXXX-XXXX>, code_hash,
'              fingerprint: <12 lowercase hex, "" when the link
'              carried none>, formatted_fingerprint: <uppercase
'              grouped, "" when none> }
'   failure: { ok: false, message: <BAD_LINK or NEWER_LINK copy> }

function plMaxLinkChars() as integer
    return 8192
end function

function plMaxJsonBytes() as integer
    return 6144
end function

function plBadLink() as string
    return "That pairing link didn't work. Type the code shown in SoulSync instead."
end function

function plNewerLink() as string
    return "That pairing link is from a newer SoulSync. Update this app, or type the code shown in SoulSync."
end function

function plFail(message as string) as object
    return { ok: false, message: message }
end function

' String.substringBefore(delimiter): up to the FIRST occurrence,
' or the whole string when absent.
function plBefore(s as string, delim as string) as string
    p = instr(1, s, delim)
    if p = 0 then return s
    return left(s, p - 1)
end function

' String.substringAfter(delimiter, missingDelimiterValue = "").
function plAfter(s as string, delim as string) as string
    p = instr(1, s, delim)
    if p = 0 then return ""
    return mid(s, p + len(delim))
end function

' PairingLink.isPairingLink: true for a soulsync://pair link,
' whatever its contents.
function plIsPairingLink(raw as dynamic) as boolean
    if raw = invalid then return false
    if rkType(raw) <> "String" and rkType(raw) <> "roString" then return false
    text = pcTrim(raw)
    head = lcase(plBefore(plBefore(text, "?"), "#"))
    return head = "soulsync://pair" or head = "soulsync://pair/"
end function

' JsonObject.string(key) from PairingLink.kt: the value only when
' it is a JSON string primitive — numbers, booleans, objects and
' missing keys all read as "" here (Kotlin: null).
function plJsonString(obj as object, key as string) as string
    if not obj.DoesExist(key) then return ""
    v = obj[key]
    if rkType(v) = "String" or rkType(v) = "roString" then return v
    return ""
end function

function plIsHex(s as string) as boolean
    digits = "0123456789abcdef"
    if len(s) = 0 then return false
    for i = 1 to len(s)
        if instr(1, digits, mid(s, i, 1)) = 0 then return false
    end for
    return true
end function

' Uppercase, grouped XXXX-XXXX-XXXX (PairingLink
' .formattedFingerprint; the same grouping ServerIdentity uses).
function plFormatFingerprint(fp as string) as string
    up = ucase(fp)
    if len(up) <> 12 then return up
    return mid(up, 1, 4) + "-" + mid(up, 5, 4) + "-" + mid(up, 9, 4)
end function

function plParse(raw as dynamic) as object
    if raw = invalid or (rkType(raw) <> "String" and rkType(raw) <> "roString")
        return plFail(plBadLink())
    end if
    text = pcTrim(raw)
    ' A real link is well under 2 KB; anything far past that is
    ' not ours. The size check runs before any decoding, as in
    ' Kotlin.
    if not plIsPairingLink(text) or len(text) > plMaxLinkChars()
        return plFail(plBadLink())
    end if

    query = plBefore(plAfter(text, "?"), "#")
    d = ""
    found = false
    for each part in query.split("&")
        if left(part, 2) = "d="
            d = mid(part, 3)
            found = true
            exit for
        end if
    end for
    if not found then return plFail(plBadLink())
    ' Kotlin trims trailing '=' padding off d before decoding.
    while right(d, 1) = "="
        d = left(d, len(d) - 1)
    end while
    if d = "" or len(d) > plMaxLinkChars() then return plFail(plBadLink())

    bytes = cxB64UrlDecode(d)
    if bytes = invalid then return plFail(plBadLink())
    if bytes.Count() > plMaxJsonBytes() then return plFail(plBadLink())

    obj = ParseJSON(vxUtf8Decode(bytes))
    if obj = invalid or rkType(obj) <> "roAssociativeArray"
        return plFail(plBadLink())
    end if

    ' v must be a JSON number that reads as an Int (a string "1",
    ' a float, or an out-of-Int-range number all fail, Kotlin's
    ' intOrNull). ParseJSON gives Integer for in-range ints and
    ' LongInteger past them.
    if not obj.DoesExist("v") then return plFail(plBadLink())
    v = obj.v
    vType = rkType(v)
    version = 0
    if vType = "Integer" or vType = "roInteger"
        version = v
    else if vType = "LongInteger" or vType = "roLongInteger"
        if v > 2147483647& or v < -2147483648& then return plFail(plBadLink())
        version = int(v)
    else
        return plFail(plBadLink())
    end if
    if version > 1 then return plFail(plNewerLink())
    if version < 1 then return plFail(plBadLink())

    codeTextRaw = plJsonString(obj, "code")
    if codeTextRaw = "" then return plFail(plBadLink())
    parsed = pcParse(codeTextRaw)
    if parsed = invalid or not parsed.ok then return plFail(plBadLink())

    ' lookup_id / fingerprint are each optional and each must be
    ' exact-shape lowercase hex to be trusted at all; junk is
    ' dropped, not trusted (Kotlin's takeIf). When both are there
    ' they must agree.
    lookupId = lcase(plJsonString(obj, "lookup_id"))
    if len(lookupId) <> 64 or not plIsHex(lookupId) then lookupId = ""
    fp = lcase(plJsonString(obj, "fingerprint"))
    if len(fp) <> 12 or not plIsHex(fp) then fp = ""
    if lookupId <> "" and fp <> "" and left(lookupId, 12) <> fp
        return plFail(plBadLink())
    end if
    fingerprint = fp
    if fingerprint = "" and lookupId <> "" then fingerprint = left(lookupId, 12)

    shown = mid(parsed.code, 1, 4) + "-" + mid(parsed.code, 5, 4) + "-" + mid(parsed.code, 9, 4) + "-" + mid(parsed.code, 13, 4)
    result = {
        ok: true,
        code: parsed.code,
        code_text: shown,
        code_hash: parsed.code_hash,
        fingerprint: fingerprint,
        formatted_fingerprint: ""
    }
    if fingerprint <> "" then result.formatted_fingerprint = plFormatFingerprint(fingerprint)
    return result
end function

' PairingLinkDecision.decide: what to do with a pairing link,
' given what this device is paired to now. pairedFingerprint is
' the stored server's fingerprint (first 12 hex of its lookup
' id) — a full lookup id works too, it compares by its first
' 12 — or "" when the device isn't paired. A link without a
' fingerprint can't be matched, so it's treated as another
' server: the user is asked before anything changes.
' Returns "pair" | "already_paired" | "switch".
function plDecide(linkFingerprint as string, pairedFingerprint as string) as string
    if pairedFingerprint = "" then return "pair"
    paired = lcase(pairedFingerprint)
    if linkFingerprint = "" then return "switch"
    if cxConstantTimeEquals(cxBytesFromAscii(linkFingerprint), cxBytesFromAscii(left(paired, 12)))
        return "already_paired"
    end if
    return "switch"
end function
