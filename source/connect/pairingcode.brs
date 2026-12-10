' pairingcode.brs — SoulSync Connect pairing codes.
'
' Port of Android PairingCode.kt (DESIGN-CONNECT v0 section 2).
' A pairing code is 16 characters from the 32-symbol unambiguous
' alphabet 0123456789ABCDEFGHJKMNPQRSTVWXYZ (Crockford Base32,
' excluding I, L, O, U) — about 80 bits of entropy.
'
' The raw code travels ONLY user -> app and app -> SoulSync (direct,
' cert-pinned redemption in the Admit flow). It is NEVER sent to
' connect.ssync.net and NEVER logged. The rendezvous lookup uses
' code_hash = lowercase hex SHA-256(code as UTF-8) instead.
'
' pcParse returns an AA instead of throwing (BrightScript has no
' exceptions):
'   success: { ok: true, code: <normalized>, code_hash: <hex> }
'   failure: { ok: false, reason: "bad_length" | "bad_character",
'              message: <the Android exception message> }

function pcAlphabet() as string
    return "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
end function

function pcLength() as integer
    return 16
end function

' Kotlin String.trim() removes leading/trailing characters <= ' '
' (space, tab, CR, LF, and the other C0 controls). BrightScript has
' no string trim, so do it by hand.
function pcTrim(s as string) as string
    first = 0
    last = len(s) - 1
    while first <= last and asc(mid(s, first + 1, 1)) <= 32
        first = first + 1
    end while
    while last >= first and asc(mid(s, last + 1, 1)) <= 32
        last = last - 1
    end while
    if last < first then return ""
    return mid(s, first + 1, last - first + 1)
end function

' Remove every occurrence of a single character (Kotlin's
' String.replace(old, "") semantics).
function pcStripAll(s as string, ch as string) as string
    out = ""
    for i = 1 to len(s)
        c = mid(s, i, 1)
        if c <> ch then out = out + c
    end for
    return out
end function

function pcParse(input as string) as object
    cleaned = pcTrim(input)
    cleaned = pcStripAll(cleaned, "-")
    cleaned = pcStripAll(cleaned, " ")
    cleaned = ucase(cleaned)

    if len(cleaned) <> pcLength()
        return { ok: false, reason: "bad_length", message: "Pairing code must be 16 characters (got " + pcTrim(str(len(cleaned))) + ")" }
    end if

    alphabet = pcAlphabet()
    for i = 1 to len(cleaned)
        if instr(1, alphabet, mid(cleaned, i, 1)) = 0
            return { ok: false, reason: "bad_character", message: "Pairing code contains invalid character" }
        end if
    end for

    return { ok: true, code: cleaned, code_hash: cxSha256HexOfAscii(cleaned) }
end function
