' RendezvousTask — blind rendezvous client for connect.ssync.net,
' the SceneGraph Task form of Android RendezvousClient.kt
' (inventory #15/#16).
'
' Security invariants, same as Android:
' - Sends ONLY code_hash + the ephemeral X25519 public key (as both
'   reply_key and ephemeral_public_key, the exact body the Android
'   client serializes). The raw pairing code is NEVER sent here and
'   never logged; it does not even enter this component — the
'   caller passes the code_hash from pairingcode.brs.
' - Lookups never burn a code.
' - Every unknown / expired / offline / verification failure
'   collapses into outcome "unreachable" with the single honest
'   user message "Couldn't reach that server with this code."
'   (DESIGN-CONNECT v0 section 3: no existence oracle). The
'   verifier's typed reason is kept in the internal failureReason
'   field for diagnostics only; it is never user-facing.
' - The ephemeral private key is zeroed after the lookup, success
'   or failure (Android zeroes it in a finally block).
'
' Fields:
'   in:  codeHash, baseUrl ("https://connect.ssync.net" prod,
'        "https://soulsync-connect-staging.fly.dev" staging),
'        mode ("lookup" | "status")
'   out: outcome ("verified" | "unreachable" | "rate_limited" |
'        "version_mismatch" | "status_ok"), userMessage,
'        failureReason, retryAfterSeconds, sealedAnswer (the raw
'        encoded sealed answer as received), answer (the verified
'        answer AA from verifier.brs), statusOk, statusVersion
'
' TLS to the relay is ordinary public-CA verification: the relay is
' a public service with a real certificate, so peer + host
' verification are both on. (The leaf-cert pin applies to direct
' server connections — see AdmitTask — not to the relay.)

sub init()
    m.top.functionName = "runTask"
end sub

function rtTrimTrailingSlash(url as string) as string
    out = url
    while right(out, 1) = "/"
        out = left(out, len(out) - 1)
    end while
    return out
end function

sub rtSetUnreachable()
    m.top.outcome = "unreachable"
    m.top.userMessage = "Couldn't reach that server with this code."
end sub

' Safe coercions for wire JSON. ParseJSON hands back whatever
' types the sender used; a mistyped field (retry_after_seconds as
' a string, a numeric sealed_answer, ...) must degrade to a
' default or "" here, never throw inside the task thread.
function rtIsIntString(s as string) as boolean
    if len(s) = 0 then return false
    startAt = 1
    if left(s, 1) = "-" then startAt = 2
    if startAt > len(s) then return false
    for i = startAt to len(s)
        c = mid(s, i, 1)
        if c < "0" or c > "9" then return false
    end for
    return true
end function

function rtCoerceLong(v as dynamic, def as longinteger) as longinteger
    if v = invalid then return def
    t = type(v)
    if t = "Integer" or t = "LongInteger" then return v
    if t = "Float" or t = "Double" then return int(v)
    if t = "String" or t = "roString"
        if rtIsIntString(v) then return val(v)
    end if
    return def
end function

function rtCoerceString(v as dynamic) as string
    if v = invalid then return ""
    t = type(v)
    if t = "String" or t = "roString" then return v
    return ""
end function

sub rtZeroPriv(keyPair as object)
    priv = keyPair.privateKey
    if priv = invalid then return
    for i = 0 to priv.Count() - 1
        priv.SetEntry(i, 0)
    end for
end sub

sub runTask()
    baseUrl = rtTrimTrailingSlash(m.top.baseUrl)
    if m.top.mode = "status"
        rtRunStatus(baseUrl)
    else
        rtRunLookup(baseUrl)
    end if
end sub

' GET /v1/status — unauthenticated liveness check.
sub rtRunStatus(baseUrl as string)
    result = rtHttp("GET", baseUrl + "/v1/status", "")
    if result = invalid or result.code < 200 or result.code >= 300
        rtSetUnreachable()
        return
    end if
    body = ParseJSON(result.body)
    if body = invalid or type(body) <> "roAssociativeArray"
        rtSetUnreachable()
        return
    end if
    ' StatusResponse DTO parity (ConnectProtocol.kt): ok and
    ' version are required fields of the Kotlin data class, so a
    ' body without ok=true and a version string is not a status
    ' response at all — treat it as unreachable, never status_ok.
    okVal = false
    if body.DoesExist("ok") and type(body.ok) = "Boolean" then okVal = body.ok
    version = rtCoerceString(body.version)
    if not okVal or version = ""
        m.top.statusOk = false
        m.top.statusVersion = ""
        rtSetUnreachable()
        return
    end if
    m.top.statusOk = true
    m.top.statusVersion = version
    m.top.outcome = "status_ok"
    m.top.userMessage = ""
end sub

' POST /v1/lookup — the pairing lookup + full Option B verify.
sub rtRunLookup(baseUrl as string)
    keyPair = hpkeGenerateEphemeralKeyPair()
    if keyPair = invalid
        rtSetUnreachable()
        m.top.failureReason = "keygen_failed"
        return
    end if

    pubB64 = cxB64UrlEncode(keyPair.publicKey)
    body = "{""code_hash"":" + vxEscapeJsonString(m.top.codeHash) + ",""reply_key"":" + vxEscapeJsonString(pubB64) + ",""ephemeral_public_key"":" + vxEscapeJsonString(pubB64) + "}"
    result = rtHttp("POST", baseUrl + "/v1/lookup", body)

    if result = invalid
        rtZeroPriv(keyPair)
        rtSetUnreachable()
        return
    end if

    if result.code < 200 or result.code >= 300
        rtZeroPriv(keyPair)
        rtMapError(result.body)
        return
    end if

    parsed = ParseJSON(result.body)
    if parsed = invalid or type(parsed) <> "roAssociativeArray"
        rtZeroPriv(keyPair)
        rtSetUnreachable()
        return
    end if
    sealedEncoded = ""
    if parsed.DoesExist("sealed_answer")
        sealedEncoded = rtCoerceString(parsed.sealed_answer)
    end if
    if sealedEncoded = "" and parsed.DoesExist("sealed")
        sealedEncoded = rtCoerceString(parsed.sealed)
    end if
    if sealedEncoded = ""
        rtZeroPriv(keyPair)
        rtSetUnreachable()
        return
    end if
    m.top.sealedAnswer = sealedEncoded

    sealedBytes = verifyDecodeSealedBytes(sealedEncoded)
    if sealedBytes = invalid
        rtZeroPriv(keyPair)
        rtSetUnreachable()
        return
    end if

    answer = verifySealedAnswer(keyPair.privateKey, sealedBytes, m.top.codeHash)
    ' The key has done its one job; zero it now, mirroring the
    ' Android finally block (which runs after verifyAndUnseal).
    rtZeroPriv(keyPair)
    if not answer.ok
        ' Collapsed on purpose (no existence oracle); the typed
        ' reason stays internal.
        rtSetUnreachable()
        m.top.failureReason = answer.reason
        return
    end if

    m.top.answer = answer
    m.top.outcome = "verified"
    m.top.userMessage = ""
end sub

' Error-envelope mapping, RendezvousClient.mapErrorResponse parity:
' rate_limited and version_mismatch get their own outcomes;
' everything else (including unknown_or_expired_code) collapses.
sub rtMapError(bodyStr as string)
    parsed = ParseJSON(bodyStr)
    if parsed = invalid or type(parsed) <> "roAssociativeArray" or not parsed.DoesExist("error")
        rtSetUnreachable()
        return
    end if
    errObj = parsed.error
    if type(errObj) <> "roAssociativeArray"
        rtSetUnreachable()
        return
    end if
    ' ConnectError DTO parity: message is a required String in the
    ' Kotlin data class, so an envelope whose error lacks a string
    ' message fails to decode there and collapses to Unreachable —
    ' including for rate_limited. Match that here before looking
    ' at the code at all.
    if not errObj.DoesExist("message")
        rtSetUnreachable()
        return
    end if
    msgType = type(errObj.message)
    if msgType <> "String" and msgType <> "roString"
        rtSetUnreachable()
        return
    end if
    code = rtCoerceString(errObj.code)
    if code = "rate_limited"
        retry = rtCoerceLong(errObj.retry_after_seconds, 60)
        m.top.retryAfterSeconds = int(retry)
        m.top.outcome = "rate_limited"
        m.top.userMessage = "Couldn't reach that server with this code."
    else if code = "version_mismatch"
        m.top.outcome = "version_mismatch"
        m.top.userMessage = "Please update the SoulSync app to pair with this server."
    else
        rtSetUnreachable()
    end if
end sub

' Minimal synchronous transfer on this task's own thread.
' Returns { code, body } or invalid on transport failure/timeout.
function rtHttp(method as string, url as string, body as string) as object
    port = CreateObject("roMessagePort")
    xfer = CreateObject("roUrlTransfer")
    xfer.SetMessagePort(port)
    xfer.SetUrl(url)
    xfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
    xfer.EnablePeerVerification(true)
    xfer.EnableHostVerification(true)
    xfer.AddHeader("Content-Type", "application/json; charset=utf-8")
    xfer.SetRequest(method)

    started = false
    if method = "POST"
        started = xfer.AsyncPostFromString(body)
    else
        started = xfer.AsyncGetToString()
    end if
    if not started then return invalid

    ' One wait loop with a real deadline: ~10s per call, matching
    ' the Android client's OkHttp default read timeout. Poll in
    ' short slices so the deadline is what actually ends the wait.
    span = CreateObject("roTimespan")
    while span.TotalMilliseconds() < 10000
        msg = wait(250, port)
        if msg <> invalid and type(msg) = "roUrlEvent"
            return { code: msg.GetResponseCode(), body: msg.GetString() }
        end if
    end while
    return invalid
end function
