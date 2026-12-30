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
' - Failures say what actually failed, with the PairingMessages
'   copy (pairingmessages.brs): the relay can't tell an unknown
'   code from an expired one or an offline server (DESIGN-CONNECT
'   v0 section 3: no existence oracle), so those share
'   pmUnknownCode(); the phone's internet, the relay, and a bad
'   answer each get their own message. The verifier's typed
'   reason is kept in the internal failureReason field for
'   diagnostics only; it is never user-facing.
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
    rtSetUnreachableMsg(pmFallback(), "other")
end sub

sub rtSetUnreachableMsg(message as string, reason as string)
    print "[pairing] relay lookup not verified: "; reason
    m.pendingOutcome = "unreachable"
    m.top.userMessage = message
    m.top.failureReason = reason
end sub

' Safe coercion for wire JSON. ParseJSON hands back whatever
' types the sender used; a mistyped STRING field degrades to ""
' here, never a throw inside the task thread. (Numeric DTO
' fields are NOT coerced: the error envelope's
' retry_after_seconds is type-checked strictly in rtMapError,
' where a mistype makes the whole envelope undecodable,
' matching the kotlinx decode.)
function rtCoerceString(v as dynamic) as string
    if v = invalid then return ""
    t = rkType(v)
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

' the outcome is published last, once, after every other output field:
' the screen's observer runs the moment outcome is set and reads the rest
' (message, reason, data) right then. set first, they read empty.
sub runTask()
    m.pendingOutcome = ""
    runTaskBody()
    if m.pendingOutcome <> "" then m.top.outcome = m.pendingOutcome
end sub

sub runTaskBody()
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
    if body = invalid or rkType(body) <> "roAssociativeArray"
        rtSetUnreachable()
        return
    end if
    ' StatusResponse DTO parity (ConnectProtocol.kt): ok and
    ' version are required fields of the Kotlin data class, so a
    ' body without ok=true and a version string is not a status
    ' response at all — treat it as unreachable, never status_ok.
    okVal = false
    if body.DoesExist("ok") and rkType(body.ok) = "Boolean" then okVal = body.ok
    version = rtCoerceString(body.version)
    if not okVal or version = ""
        m.top.statusOk = false
        m.top.statusVersion = ""
        rtSetUnreachable()
        return
    end if
    m.top.statusOk = true
    m.top.statusVersion = version
    m.pendingOutcome = "status_ok"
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
        ' Transport failure: the device couldn't reach the relay
        ' at all (Android's IOException catch).
        rtZeroPriv(keyPair)
        rtSetUnreachableMsg(pmNoInternet(), "no_internet")
        return
    end if

    if result.code < 200 or result.code >= 300
        rtZeroPriv(keyPair)
        rtMapError(result.body)
        return
    end if

    ' A 2xx whose body doesn't decode, or carries no sealed
    ' answer, is the relay's failure, not the code's
    ' (RendezvousClient relayError()).
    parsed = ParseJSON(result.body)
    if parsed = invalid or rkType(parsed) <> "roAssociativeArray"
        rtZeroPriv(keyPair)
        rtSetUnreachableMsg(pmRelayError(), "relay_error")
        return
    end if
    ' LookupResponseBody DTO parity: sealed_answer and sealed are
    ' both String? in the Kotlin data class, so a present, non-null,
    ' non-string value fails the decode of the WHOLE body there ->
    ' relayError here. When both fields decode, sealed_answer wins
    ' whenever it is present — even as "" (it decodes to zero bytes
    ' and the verifier answers badAnswer) — and sealed is used only
    ' when sealed_answer is absent/null: parsed.sealedAnswer ?:
    ' parsed.sealed, with both absent/null landing on relayError.
    sealedEncoded = ""
    haveSealed = false
    sealedBadType = false
    for each fieldName in ["sealed_answer", "sealed"]
        if parsed.DoesExist(fieldName) and parsed[fieldName] <> invalid
            ft = rkType(parsed[fieldName])
            if ft <> "String" and ft <> "roString" then sealedBadType = true
        end if
    end for
    if parsed.DoesExist("sealed_answer") and parsed.sealed_answer <> invalid
        sealedEncoded = rtCoerceString(parsed.sealed_answer)
        haveSealed = true
    else if parsed.DoesExist("sealed") and parsed.sealed <> invalid
        sealedEncoded = rtCoerceString(parsed.sealed)
        haveSealed = true
    end if
    if sealedBadType or not haveSealed
        rtZeroPriv(keyPair)
        rtSetUnreachableMsg(pmRelayError(), "relay_error")
        return
    end if
    m.top.sealedAnswer = sealedEncoded

    sealedBytes = verifyDecodeSealedBytes(sealedEncoded)
    if sealedBytes = invalid
        rtZeroPriv(keyPair)
        rtSetUnreachableMsg(pmForBadAnswer(""), "bad_answer")
        return
    end if

    answer = verifySealedAnswer(keyPair.privateKey, sealedBytes, m.top.codeHash)
    ' The key has done its one job; zero it now, mirroring the
    ' Android finally block (which runs after verifyAndUnseal).
    rtZeroPriv(keyPair)
    if not answer.ok
        ' The message is forBadAnswer's (a no-addresses answer
        ' gets its own copy); the verifier's typed reason stays
        ' internal.
        rtSetUnreachableMsg(pmForBadAnswer(answer.reason), "bad_answer")
        m.top.failureReason = answer.reason
        return
    end if

    m.top.answer = answer
    m.pendingOutcome = "verified"
    m.top.userMessage = ""
end sub

' Error-envelope mapping, RendezvousClient.mapErrorResponse parity:
' rate_limited and version_mismatch get their own outcomes;
' unknown_or_expired_code gets pmUnknownCode(); an envelope that
' doesn't decode, and any other code, is the relay's error.
sub rtMapError(bodyStr as string)
    parsed = ParseJSON(bodyStr)
    if parsed = invalid or rkType(parsed) <> "roAssociativeArray" or not parsed.DoesExist("error")
        rtSetUnreachableMsg(pmRelayError(), "relay_error")
        return
    end if
    errObj = parsed.error
    if rkType(errObj) <> "roAssociativeArray"
        rtSetUnreachableMsg(pmRelayError(), "relay_error")
        return
    end if
    ' ConnectError DTO parity: message is a required String in the
    ' Kotlin data class, so an envelope whose error lacks a string
    ' message fails to decode there and lands on relayError() —
    ' including for rate_limited. Match that here before looking
    ' at the code at all.
    if not errObj.DoesExist("message")
        rtSetUnreachableMsg(pmRelayError(), "relay_error")
        return
    end if
    msgType = rkType(errObj.message)
    if msgType <> "String" and msgType <> "roString"
        rtSetUnreachableMsg(pmRelayError(), "relay_error")
        return
    end if
    ' ConnectError DTO parity: retry_after_seconds is a Long? —
    ' kotlinx decodes the whole envelope before the code is ever
    ' looked at, so a present, non-null value that is not a JSON
    ' integer (a string, a float, ...) makes the envelope
    ' undecodable -> relayError, whatever the code says. Absent
    ' or null keeps the Kotlin default (?: 60).
    retryAfter = 60&
    if errObj.DoesExist("retry_after_seconds") and errObj.retry_after_seconds <> invalid
        rtType = rkType(errObj.retry_after_seconds)
        if rtType = "Integer" or rtType = "LongInteger"
            retryAfter = errObj.retry_after_seconds
        else
            rtSetUnreachableMsg(pmRelayError(), "relay_error")
            return
        end if
    end if
    code = rtCoerceString(errObj.code)
    if code = "rate_limited"
        m.top.retryAfterSeconds = int(retryAfter)
        m.pendingOutcome = "rate_limited"
        m.top.userMessage = pmFallback()
    else if code = "version_mismatch"
        m.pendingOutcome = "version_mismatch"
        m.top.userMessage = "Please update the SoulSync app to pair with this server."
    else if code = "unknown_or_expired_code"
        rtSetUnreachableMsg(pmUnknownCode(), "unknown_code")
    else
        rtSetUnreachableMsg(pmRelayError(), "relay_error")
    end if
end sub

' Minimal synchronous transfer on this task's own thread.
' Returns { code, body } or invalid on transport failure/timeout.
function rtHttp(method as string, url as string, body as string) as object
    port = CreateObject("roMessagePort")
    xfer = CreateObject("roUrlTransfer")
    xfer.SetMessagePort(port)
    xfer.SetUrl(url)
    ' why the code didn't work comes with the 4xx (rtMapError)
    xfer.RetainBodyOnError(true)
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
        if msg <> invalid and rkType(msg) = "roUrlEvent"
            if msg.GetResponseCode() < 0 then return invalid
            return { code: msg.GetResponseCode(), body: msg.GetString() }
        end if
    end while
    return invalid
end function
