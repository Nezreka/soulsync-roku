' verifier.brs — rendezvous answer verification: the full
' DESIGN-CONNECT v0 Option B pipeline, a check-for-check port of
' Android RendezvousAnswerVerifier.kt (+ JsonSealedPayloadCodec and
' DefaultHpkeInfoBuilder from the same file).
'
' verifySealedAnswer(ephemeralPrivateKey, sealedBytes,
' requestedCodeHash) NEVER throws on attacker-controlled bytes.
' It returns an AA:
'   success: { ok: true, lookup_id, dns_id, fingerprint,
'              formatted_fingerprint, server_pubkey,
'              server_pubkey_hex, cert_fingerprint,
'              addresses: [url, ...], server_name (when present) }
'   failure: { ok: false, reason: <machine code>, message: <the
'              Android exception message for the same check> }
'
' Check order, identical to the Kotlin verifier:
'   1. code_hash format (info builder validation)
'   2. HPKE open (info = "soulsync-connect-hpke-info-v1\n" +
'      code_hash, Option B: bound to code_hash only)
'   3. envelope decode: payload object, signature field, payload
'      field shapes, signature base64url
'   4. server_pubkey base64url decode + 32-byte length
'   5. Ed25519 signature over the canonical payload bytes
'   6. derived lookup_id = SHA-256(server_pubkey), constant-time
'      compared to payload.lookup_id (cross-server replay)
'   7. payload.fingerprint, when present, constant-time compared
'      to the derived fingerprint
'   8. payload.code_hash constant-time compared to the requested
'      code_hash (cross-code replay)
'   9. cert_fingerprint is 64 lowercase hex chars
'  10. at least one candidate address
'
' Canonical payload bytes are Python json.dumps(payload,
' separators=(',', ':'), sort_keys=True) — keys sorted by code
' point, compact separators, non-ASCII escaped as \uXXXX — which is
' what the server signed and what the Kotlin canonicalizer matches.

function vxError(reason as string, message as string) as object
    return { ok: false, reason: reason, message: message }
end function

function vxIsLowerHex(s as string) as boolean
    digits = "0123456789abcdef"
    for i = 1 to len(s)
        if instr(1, digits, mid(s, i, 1)) = 0 then return false
    end for
    return true
end function

' ---------------------------------------------------------------------------
' UTF-8 decode (HPKE plaintext -> string for ParseJSON).
' roByteArray.ToAsciiString() would mangle multi-byte characters;
' this decodes UTF-8 properly for the BMP. Characters outside the
' BMP and malformed sequences decode to U+FFFD, which makes the
' canonical bytes differ from the server's and the signature check
' fail closed — never open.
' ---------------------------------------------------------------------------

function vxUtf8Decode(bytes as object) as string
    out = ""
    i = 0
    n = bytes.Count()
    while i < n
        b0 = bytes.GetEntry(i)
        if b0 < 128
            out = out + chr(b0)
            i = i + 1
        else if b0 >= 194 and b0 <= 223 and i + 1 < n
            cp = (b0 - 192) * 64 + (bytes.GetEntry(i + 1) - 128)
            if bytes.GetEntry(i + 1) >= 128 and bytes.GetEntry(i + 1) <= 191 and cp >= 128
                out = out + chr(cp)
            else
                out = out + chr(65533)
            end if
            i = i + 2
        else if b0 >= 224 and b0 <= 239 and i + 2 < n
            b1 = bytes.GetEntry(i + 1)
            b2 = bytes.GetEntry(i + 2)
            cp = (b0 - 224) * 4096 + (b1 - 128) * 64 + (b2 - 128)
            if b1 >= 128 and b1 <= 191 and b2 >= 128 and b2 <= 191 and cp >= 2048
                out = out + chr(cp)
            else
                out = out + chr(65533)
            end if
            i = i + 3
        else if b0 >= 240 and b0 <= 244 and i + 3 < n
            ' Outside the BMP: chr() cannot express it here; fail
            ' closed via the replacement character (see header).
            out = out + chr(65533)
            i = i + 4
        else
            out = out + chr(65533)
            i = i + 1
        end if
    end while
    return out
end function

' ---------------------------------------------------------------------------
' Canonical JSON (what the server signed).
' ---------------------------------------------------------------------------

' Code-point comparison (Python's sort order for sort_keys=True).
' BrightScript's native string < is case-insensitive, which is NOT
' code-point order, so compare character codes explicitly.
function vxStrCodePointCompare(a as string, b as string) as integer
    la = len(a)
    lb = len(b)
    n = la
    if lb < n then n = lb
    for i = 1 to n
        ca = asc(mid(a, i, 1))
        cb = asc(mid(b, i, 1))
        if ca < cb then return -1
        if ca > cb then return 1
    end for
    if la < lb then return -1
    if la > lb then return 1
    return 0
end function

function vxSortedKeys(aa as object) as object
    keys = []
    for each k in aa
        keys.Push(k)
    end for
    ' Insertion sort; payload objects have a handful of keys.
    for i = 1 to keys.Count() - 1
        j = i
        while j > 0 and vxStrCodePointCompare(keys[j - 1], keys[j]) > 0
            tmp = keys[j - 1]
            keys[j - 1] = keys[j]
            keys[j] = tmp
            j = j - 1
        end while
    end for
    return keys
end function

function vxHex4(cp as integer) as string
    digits = "0123456789abcdef"
    out = ""
    v = cp
    for i = 1 to 4
        out = mid(digits, (v mod 16) + 1, 1) + out
        v = v \ 16
    end for
    return out
end function

' Python json.dumps string escaping with ensure_ascii=True (the
' default the reference canonicalizer relies on).
function vxEscapeJsonString(s as string) as string
    out = chr(34)
    for i = 1 to len(s)
        c = mid(s, i, 1)
        cp = asc(c)
        if c = chr(34)
            out = out + "\" + chr(34)
        else if c = "\"
            out = out + "\\"
        else if cp = 8
            out = out + "\b"
        else if cp = 9
            out = out + "\t"
        else if cp = 10
            out = out + "\n"
        else if cp = 12
            out = out + "\f"
        else if cp = 13
            out = out + "\r"
        else if cp < 32
            out = out + "\u" + vxHex4(cp)
        else if cp >= 128 and cp <= 65535
            out = out + "\u" + vxHex4(cp)
        else if cp > 65535
            v = cp - 65536
            hi = 55296 + (v \ 1024)
            lo = 56320 + (v mod 1024)
            out = out + "\u" + vxHex4(hi) + "\u" + vxHex4(lo)
        else
            out = out + c
        end if
    end for
    return out + chr(34)
end function

function vxLongToStr(v as longinteger) as string
    if v = 0& then return "0"
    neg = v < 0&
    n = v
    if neg then n = -v
    out = ""
    while n > 0&
        d = n mod 10&
        out = mid("0123456789", cint(d) + 1, 1) + out
        n = n \ 10&
    end while
    if neg then out = "-" + out
    return out
end function

function vxNumberToJson(v as object) as string
    t = rkType(v)
    if t = "Integer" or t = "LongInteger" or t = "roInteger" or t = "roLongInteger"
        return vxLongToStr(v)
    end if
    ' Float/Double: the Connect payload carries no fractional
    ' numbers (v is the only numeric field, an integer the server
    ' writes as "1"). a real roku's ParseJSON hands that integer
    ' back as a Float, so a whole float renders as the integer it
    ' was: "1.0" here made every live answer fail its signature
    ' on the device while the desktop harness (whose parser keeps
    ' integers) passed. anything fractional cannot occur here.
    fv = v
    if fv = int(fv)
        return vxLongToStr(int(fv))
    end if
    return pcTrim(str(fv))
end function

function vxJoin(parts as object, sep as string) as string
    out = ""
    for i = 0 to parts.Count() - 1
        if i > 0 then out = out + sep
        out = out + parts[i]
    end for
    return out
end function

function vxCanonicalJson(el as object) as string
    t = rkType(el)
    if t = "roAssociativeArray"
        parts = []
        keys = vxSortedKeys(el)
        for each k in keys
            parts.Push(vxEscapeJsonString(k) + ":" + vxCanonicalJson(el[k]))
        end for
        return "{" + vxJoin(parts, ",") + "}"
    else if t = "roArray"
        parts = []
        for each item in el
            parts.Push(vxCanonicalJson(item))
        end for
        return "[" + vxJoin(parts, ",") + "]"
    else if t = "String" or t = "roString"
        return vxEscapeJsonString(el)
    else if t = "Boolean" or t = "roBoolean"
        if el then return "true"
        return "false"
    else if t = "Invalid"
        return "null"
    else
        return vxNumberToJson(el)
    end if
end function

' ---------------------------------------------------------------------------
' Payload field extraction with the Kotlin data-class shapes:
' required strings lookup_id, code_hash, server_pubkey,
' cert_fingerprint; required string list addresses; optional
' fingerprint / server_name; v defaults to 1 and is not otherwise
' checked by the Android verifier. Returns the payload AA itself
' when the shapes hold, or invalid.
' ---------------------------------------------------------------------------

function vxPayloadShapesOk(p as object) as boolean
    reqStrings = ["lookup_id", "code_hash", "server_pubkey", "cert_fingerprint"]
    for each k in reqStrings
        if not p.DoesExist(k) then return false
        if rkType(p[k]) <> "String" and rkType(p[k]) <> "roString" then return false
    end for
    if not p.DoesExist("addresses") then return false
    if rkType(p.addresses) <> "roArray" then return false
    for each a in p.addresses
        if rkType(a) <> "String" and rkType(a) <> "roString" then return false
    end for
    if p.DoesExist("fingerprint") and p.fingerprint <> invalid
        if rkType(p.fingerprint) <> "String" and rkType(p.fingerprint) <> "roString" then return false
    end if
    ' grant: the invite code a short-code answer carries (DESIGN-CONNECT 11);
    ' String? in the Kotlin payload, so any other type fails the decode
    if p.DoesExist("grant") and p.grant <> invalid
        if rkType(p.grant) <> "String" and rkType(p.grant) <> "roString" then return false
    end if
    if p.DoesExist("server_name") and p.server_name <> invalid
        if rkType(p.server_name) <> "String" and rkType(p.server_name) <> "roString" then return false
    end if
    if p.DoesExist("v") and p.v <> invalid
        vt = rkType(p.v)
        if vt <> "Integer" and vt <> "LongInteger" and vt <> "roInteger" and vt <> "roLongInteger" and vt <> "Float" and vt <> "Double" then return false
    end if
    return true
end function

' ---------------------------------------------------------------------------
' The pipeline.
' ---------------------------------------------------------------------------

function verifySealedAnswer(ephemeralPrivateKey as object, sealedBytes as object, requestedCodeHash as string) as object
    ' Step 1: info construction validates the requested code_hash
    ' (DefaultHpkeInfoBuilder lowercases, then requires 64 hex).
    codeHash = lcase(requestedCodeHash)
    if len(codeHash) <> 64 or not vxIsLowerHex(codeHash)
        return vxError("bad_code_hash", "code_hash must be 64 lowercase hex characters")
    end if
    info = hpkeBuildInfo(codeHash)

    ' Step 2: HPKE open, AAD empty (Option B).
    if ephemeralPrivateKey = invalid or sealedBytes = invalid
        return vxError("unseal_failed", "Failed to unseal HPKE answer")
    end if
    plaintext = hpkeOpen(ephemeralPrivateKey, sealedBytes, info, cxNewByteArray())
    if plaintext = invalid
        return vxError("unseal_failed", "Failed to unseal HPKE answer")
    end if

    ' Step 3: envelope decode (JsonSealedPayloadCodec).
    root = ParseJSON(vxUtf8Decode(plaintext))
    if root = invalid or rkType(root) <> "roAssociativeArray"
        return vxError("malformed_envelope", "Sealed answer is not a JSON object")
    end if
    if not root.DoesExist("payload") or rkType(root.payload) <> "roAssociativeArray"
        return vxError("missing_payload", "Missing 'payload' object in sealed answer")
    end if
    payload = root.payload
    if not root.DoesExist("signature") or (rkType(root.signature) <> "String" and rkType(root.signature) <> "roString")
        return vxError("missing_signature", "Missing 'signature' field in sealed answer")
    end if
    signatureBytes = cxB64UrlDecode(root.signature)
    if signatureBytes = invalid
        return vxError("invalid_signature_encoding", "Invalid base64url signature")
    end if
    if not vxPayloadShapesOk(payload)
        return vxError("invalid_payload", "Sealed payload fields are missing or have wrong types")
    end if
    canonicalBytes = cxBytesFromAscii(vxCanonicalJson(payload))

    ' Step 4: server_pubkey decode + length.
    rawPubkey = cxB64UrlDecode(payload.server_pubkey)
    if rawPubkey = invalid
        return vxError("invalid_server_pubkey_encoding", "Invalid server_pubkey encoding")
    end if
    if rawPubkey.Count() <> 32
        return vxError("invalid_server_pubkey_length", "Invalid server_pubkey length: " + vxLongToStr(rawPubkey.Count()))
    end if

    ' Step 5: inner Ed25519 signature over the canonical payload.
    if not ed25519Verify(rawPubkey, canonicalBytes, signatureBytes)
        return vxError("bad_signature", "Inner Ed25519 signature verification failed")
    end if

    ' Step 6: derived lookup_id, constant-time (cross-server replay).
    derivedLookupId = cxSha256Hex(rawPubkey)
    if not cxConstantTimeEquals(cxBytesFromAscii(derivedLookupId), cxBytesFromAscii(lcase(payload.lookup_id)))
        return vxError("lookup_id_mismatch", "Cross-server replay rejected: derived lookup_id mismatch")
    end if
    fingerprint = left(derivedLookupId, 12)

    ' Step 7: optional payload fingerprint sanity check.
    if payload.DoesExist("fingerprint") and payload.fingerprint <> invalid
        if not cxConstantTimeEquals(cxBytesFromAscii(fingerprint), cxBytesFromAscii(lcase(payload.fingerprint)))
            return vxError("fingerprint_mismatch", "Payload fingerprint does not match derived lookup_id")
        end if
    end if

    ' Step 8: payload code_hash, constant-time (cross-code replay).
    if not cxConstantTimeEquals(cxBytesFromAscii(lcase(payload.code_hash)), cxBytesFromAscii(codeHash))
        return vxError("code_hash_mismatch", "Cross-code replay rejected: code_hash mismatch")
    end if

    ' Step 9: cert fingerprint shape.
    certFp = lcase(payload.cert_fingerprint)
    if len(certFp) <> 64 or not vxIsLowerHex(certFp)
        return vxError("invalid_cert_fingerprint", "Invalid cert_fingerprint SHA-256 hex")
    end if

    ' Step 10: at least one candidate address.
    if payload.addresses.Count() = 0
        return vxError("no_addresses", "Sealed answer contains no candidate addresses")
    end if

    answer = {
        ok: true,
        lookup_id: derivedLookupId,
        dns_id: iplDnsIdFromLookupId(derivedLookupId),
        fingerprint: fingerprint,
        formatted_fingerprint: ucase(mid(fingerprint, 1, 4)) + "-" + ucase(mid(fingerprint, 5, 4)) + "-" + ucase(mid(fingerprint, 9, 4)),
        server_pubkey: payload.server_pubkey,
        server_pubkey_hex: cxHexEncode(rawPubkey),
        cert_fingerprint: certFp,
        addresses: payload.addresses
    }
    if payload.DoesExist("server_name") and payload.server_name <> invalid
        answer.server_name = payload.server_name
    end if
    ' signed with the rest: the canonical bytes cover the whole payload
    if payload.DoesExist("grant") and payload.grant <> invalid
        answer.grant = payload.grant
    end if
    return answer
end function

' RendezvousClient.decodeSealedBytes parity: the relay's sealed
' answer may arrive as hex (either case, even length) or as
' unpadded base64url. Returns the bytes, or invalid.
function verifyDecodeSealedBytes(encoded as string) as object
    trimmed = pcTrim(encoded)
    if len(trimmed) mod 2 = 0
        allHex = len(trimmed) > 0
        hexChars = "0123456789abcdefABCDEF"
        for i = 1 to len(trimmed)
            if instr(1, hexChars, mid(trimmed, i, 1)) = 0 then allHex = false
        end for
        if allHex then return cxHexDecode(trimmed)
    end if
    return cxB64UrlDecode(trimmed)
end function
