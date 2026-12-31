' hpke.brs — RFC 9180 HPKE Base Mode open for SoulSync Connect, plus
' the pairing ephemeral key generator.
'
' Suite, fixed by DESIGN-CONNECT v0 (same as Android RawRfc9180Hpke):
'   KEM  0x0020  DHKEM(X25519, HKDF-SHA256)
'   KDF  0x0001  HKDF-SHA256
'   AEAD 0x0003  ChaCha20-Poly1305
' Wire format: raw enc (32 bytes) || ciphertext, no Tink prefix.
' HPKE info for pairing: ASCII "soulsync-connect-hpke-info-v1\n"
' followed by the code_hash lowercase hex (Option B: info is built
' from code_hash only) — see hpkeBuildInfo.
'
' The KDF layer is glue over native HMAC-SHA256 (cxHmacSha256):
' LabeledExtract is one HMAC call, LabeledExpand an HMAC counter loop,
' exactly as the Android code structures it.

function hpkeSuiteKem() as object
    suite = cxBytesFromAscii("KEM")
    suite.Push(0)
    suite.Push(32)
    return suite
end function

function hpkeSuiteFull() as object
    suite = cxBytesFromAscii("HPKE")
    suite.Push(0)
    suite.Push(32)  ' KEM 0x0020
    suite.Push(0)
    suite.Push(1)   ' KDF 0x0001
    suite.Push(0)
    suite.Push(3)   ' AEAD 0x0003
    return suite
end function

' RFC 9180 section 4 LabeledExtract. An empty salt means Hash.N zero
' bytes (32 for SHA-256), per the RFC and the Android code.
function hpkeLabeledExtract(suiteId as object, salt as object, label as string, ikm as object) as object
    actualSalt = salt
    if actualSalt.Count() = 0 then actualSalt = cxZeroBytes(32)
    labeledIkm = cxConcatParts([cxBytesFromAscii("HPKE-v1"), suiteId, cxBytesFromAscii(label), ikm])
    return cxHmacSha256(actualSalt, labeledIkm)
end function

' RFC 9180 section 4 LabeledExpand.
function hpkeLabeledExpand(suiteId as object, prk as object, label as string, info as object, length as integer) as object
    labeledInfo = cxNewByteArray()
    labeledInfo.Push((length \ 256) mod 256)
    labeledInfo.Push(length mod 256)
    labeledInfo = cxConcatParts([labeledInfo, cxBytesFromAscii("HPKE-v1"), suiteId, cxBytesFromAscii(label), info])

    out = cxNewByteArray()
    t = cxNewByteArray()
    counter = 1
    while out.Count() < length
        ctr = cxNewByteArray()
        ctr.Push(counter)
        t = cxHmacSha256(prk, cxConcatParts([t, labeledInfo, ctr]))
        for i = 0 to t.Count() - 1
            out.Push(t.GetEntry(i))
        end for
        counter = counter + 1
    end while
    return cxSliceBytes(out, 0, length)
end function

' DHKEM ExtractAndExpand (RFC 9180 section 4.1).
function hpkeExtractAndExpand(dh as object, kemContext as object) as object
    eaePrk = hpkeLabeledExtract(hpkeSuiteKem(), cxNewByteArray(), "eae_prk", dh)
    return hpkeLabeledExpand(hpkeSuiteKem(), eaePrk, "shared_secret", kemContext, 32)
end function

' Base Mode key schedule (RFC 9180 section 5.1): returns an AA with
' "key" (32 bytes) and "baseNonce" (12 bytes). Single-shot use only —
' sequence number 0, so the AEAD nonce is the base nonce itself.
function hpkeKeyScheduleBase(sharedSecret as object, info as object) as object
    suite = hpkeSuiteFull()
    empty = cxNewByteArray()
    pskIdHash = hpkeLabeledExtract(suite, empty, "psk_id_hash", empty)
    infoHash = hpkeLabeledExtract(suite, empty, "info_hash", info)
    context = cxNewByteArray()
    context.Push(0)  ' mode base
    context = cxConcatParts([context, pskIdHash, infoHash])
    secret = hpkeLabeledExtract(suite, sharedSecret, "secret", empty)
    return {
        key: hpkeLabeledExpand(suite, secret, "key", context, 32),
        baseNonce: hpkeLabeledExpand(suite, secret, "base_nonce", context, 12)
    }
end function

' The pairing info value: "soulsync-connect-hpke-info-v1\n" + code_hash.
function hpkeBuildInfo(codeHashHex as string) as object
    return cxBytesFromAscii("soulsync-connect-hpke-info-v1" + chr(10) + codeHashHex)
end function

' Open a sealed answer. recipientPrivateKey is the ephemeral private
' key (32 bytes); sealedBytes is enc || ciphertext; aad is empty for
' pairing (the parameter exists for the RFC 9180 A.2.1 vector, which
' uses a non-empty AAD). Returns the plaintext bytes, or invalid on
' any failure — short input, low-order enc, or AEAD tag mismatch —
' mirroring the Android opener throwing HpkeDecryptionException.
function hpkeOpen(recipientPrivateKey as object, sealedBytes as object, info as object, aad as object) as object
    if recipientPrivateKey.Count() <> 32 then return invalid
    if sealedBytes.Count() <= 32 + 16 then return invalid
    enc = cxSliceBytes(sealedBytes, 0, 32)
    ciphertext = cxSliceBytes(sealedBytes, 32, sealedBytes.Count() - 32)

    pkR = x25519PublicFromPrivate(recipientPrivateKey)
    dh = x25519Agree(recipientPrivateKey, enc)
    if dh = invalid then return invalid

    kemContext = cxConcat2(enc, pkR)
    sharedSecret = hpkeExtractAndExpand(dh, kemContext)
    schedule = hpkeKeyScheduleBase(sharedSecret, info)
    return chachaPolyOpen(schedule.key, schedule.baseNonce, aad, ciphertext)
end function

' ---------------------------------------------------------------------------
' Ephemeral key generation — READ THIS before touching.
'
' LIMITATION (accepted by Boulder, Dec 10, 2026): classic BrightScript
' has NO documented cryptographically secure random generator. Rnd()
' is a PRNG with an inaccessible internal seed, and the real CSPRNG
' (RSG 2.0 crypto.getRandomBytes) is unavailable to a publishable
' channel today. No code can manufacture entropy Roku does not
' provide; what this generator does is gather every portable source
' available and hash the pool with SHA-256 into the private key:
'   - a persistent 32-byte seed in the registry, rotated on every use
'     (so one generation's pool never repeats and state compromise
'     does not replay earlier keys). The rotation's registry writes
'     and flush are CHECKED: if the rotated state cannot be
'     persisted, generation fails (returns invalid) rather than
'     proceeding — an unrotated seed would otherwise repeat the
'     pool on the next launch,
'   - a stored seed that fails to decode, or decodes to anything
'     other than 32 bytes, is treated as corruption, never silently
'     dropped: a fresh seed is minted from the non-registry sources
'     below, persisted with the same checked write, and used; if
'     that persist fails, generation fails,
'   - a registry counter, incremented and flushed on every use,
'   - roDeviceInfo.GetRandomUUID() (device-generated random UUID),
'     plus model / version strings,
'   - roTimespan millisecond samples taken around busy loops, and
'     wall-clock seconds,
'   - 64 Rnd(0) draws.
' The stored seed is then replaced with SHA-256(pool || privateKey).
' (The persistence checks above apply on device, where the registry
' exists; the desktop test harness has no registry, so there is
' nothing to persist or check there and generation proceeds without
' it.) A SHA-256 failure anywhere in generation also fails it.
' The result's unpredictability is UNVERIFIABLE and weaker than every
' other Connect client's — that is the documented trade. The blast
' radius is bounded: a predicted ephemeral key exposes only that one
' pairing's sealed answer (server addresses + cert fingerprint), not
' the pairing code or the post-pairing device token.
'
' Port note: GetDeviceUniqueId is deliberately NOT called here — it
' does not exist in the desktop test harness's roDeviceInfo, and
' BrightScript cannot probe for a missing method without crashing.
' Device-only callers with a hashed device id at hand can pass it as
' extraEntropy to hpkeGenerateEphemeralKeyPairWithExtra.
' ---------------------------------------------------------------------------

function hpkeGenerateEphemeralKeyPair() as object
    return hpkeGenerateEphemeralKeyPairWithExtra(cxNewByteArray())
end function

' Returns an AA: { privateKey: 32 bytes, publicKey: 32 bytes }.
function hpkeGenerateEphemeralKeyPairWithExtra(extraEntropy as object) as object
    pool = cxNewByteArray()

    ' Persistent seed + counter (registry is absent under the desktop
    ' harness; persistence is skipped there, everything else still runs).
    sec = CreateObject("roRegistrySection", "soulsync-connect")
    counter = 0
    if sec <> invalid
        counterStr = sec.Read("entropy_counter")
        if counterStr <> invalid and counterStr <> "" then counter = val(counterStr)
        seedHex = sec.Read("entropy_seed_hex")
        if seedHex <> invalid and seedHex <> ""
            seedBytes = cxHexDecode(seedHex)
            seedOk = false
            if seedBytes <> invalid
                if seedBytes.Count() = 32 then seedOk = true
            end if
            if seedOk
                pool = cxConcat2(pool, seedBytes)
            else
                ' Corrupt stored seed (undecodable hex, or not 32
                ' bytes): never silently drop it — that would quietly
                ' shrink the pool to the repeatable sources. Mint a
                ' fresh seed, persist it (checked), and use it; if
                ' the persist fails, generation fails.
                freshSeed = hpkeMintFreshSeed(counter, extraEntropy)
                if freshSeed = invalid then return invalid
                if not hpkePersistSeed(sec, freshSeed) then return invalid
                pool = cxConcat2(pool, freshSeed)
            end if
        end if
    end if
    pool = cxConcat2(pool, cxBytesFromAscii(str(counter)))

    ' Device-flavored inputs.
    di = CreateObject("roDeviceInfo")
    if di <> invalid
        pool = cxConcat2(pool, cxBytesFromAscii(di.GetRandomUUID()))
        pool = cxConcat2(pool, cxBytesFromAscii(di.GetModel()))
        pool = cxConcat2(pool, cxBytesFromAscii(FormatJSON(di.GetOsVersion())))
    end if
    if extraEntropy <> invalid and extraEntropy.Count() > 0
        pool = cxConcat2(pool, extraEntropy)
    end if

    ' Timing samples around busy loops, plus Rnd draws.
    ts = CreateObject("roTimespan")
    for sample = 1 to 4
        ts.Mark()
        acc = 0&
        for i = 1 to 2000
            acc = acc + int(Rnd(0) * 1000000)
        end for
        pool = cxConcat2(pool, cxBytesFromAscii(str(ts.TotalMilliseconds()) + ":" + str(acc)))
    end for
    dt = CreateObject("roDateTime")
    pool = cxConcat2(pool, cxBytesFromAscii(str(dt.AsSeconds())))
    rndBytes = cxNewByteArray()
    for i = 1 to 64
        rndBytes.Push(int(Rnd(0) * 256))
    end for
    pool = cxConcat2(pool, rndBytes)

    privateKey = cxSha256Bytes(pool)
    if privateKey = invalid then return invalid

    ' Rotate the stored seed so the next generation starts from fresh
    ' state: seed' = SHA-256(pool || privateKey), counter + 1. The
    ' writes and the flush are checked: if the rotated state cannot
    ' be persisted, fail the whole generation rather than return a
    ' key whose seed state would repeat on the next launch.
    if sec <> invalid
        newSeed = cxSha256Bytes(cxConcat2(pool, privateKey))
        if newSeed = invalid then return invalid
        if not hpkePersistRotation(sec, newSeed, counter + 1) then return invalid
    end if

    return {
        privateKey: privateKey,
        publicKey: x25519PublicFromPrivate(privateKey)
    }
end function

' Persist a seed and flush; true only when both report success.
' Used by the corruption-recovery path in the generator.
function hpkePersistSeed(sec as object, seedBytes as object) as boolean
    wrote = sec.Write("entropy_seed_hex", cxHexEncode(seedBytes))
    flushed = sec.Flush()
    return wrote and flushed
end function

' Persist the rotated seed + counter and flush; true only when
' every step reports success.
function hpkePersistRotation(sec as object, seedBytes as object, counter as integer) as boolean
    wroteSeed = sec.Write("entropy_seed_hex", cxHexEncode(seedBytes))
    wroteCounter = sec.Write("entropy_counter", str(counter))
    flushed = sec.Flush()
    return wroteSeed and wroteCounter and flushed
end function

' Mint a fresh 32-byte registry seed from the non-registry entropy
' sources, for recovery when the stored seed is corrupt. The label
' keeps this pool domain-separated from a normal generation pool
' built from the same sources. Returns invalid if the hash fails.
function hpkeMintFreshSeed(counter as integer, extraEntropy as object) as object
    pool = cxNewByteArray()
    pool = cxConcat2(pool, cxBytesFromAscii("soulsync-connect seed recovery " + str(counter)))
    di = CreateObject("roDeviceInfo")
    if di <> invalid
        pool = cxConcat2(pool, cxBytesFromAscii(di.GetRandomUUID()))
        pool = cxConcat2(pool, cxBytesFromAscii(di.GetModel()))
        pool = cxConcat2(pool, cxBytesFromAscii(FormatJSON(di.GetOsVersion())))
    end if
    if extraEntropy <> invalid and extraEntropy.Count() > 0
        pool = cxConcat2(pool, extraEntropy)
    end if
    ts = CreateObject("roTimespan")
    for sample = 1 to 4
        ts.Mark()
        acc = 0&
        for i = 1 to 2000
            acc = acc + int(Rnd(0) * 1000000)
        end for
        pool = cxConcat2(pool, cxBytesFromAscii(str(ts.TotalMilliseconds()) + ":" + str(acc)))
    end for
    dt = CreateObject("roDateTime")
    pool = cxConcat2(pool, cxBytesFromAscii(str(dt.AsSeconds())))
    rndBytes = cxNewByteArray()
    for i = 1 to 64
        rndBytes.Push(int(Rnd(0) * 256))
    end for
    pool = cxConcat2(pool, rndBytes)
    return cxSha256Bytes(pool)
end function
