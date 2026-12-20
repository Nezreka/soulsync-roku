' DeviceCodeTask: sign in with a code shown on this device
' (DESIGN-CONNECT section 11), the Roku form of Android
' DeviceCodeClient.kt + PairingViewModel.runShortCode's inner loop.
'
' mode "status": GET /v1/status, available = its features list
'   "device_codes" (11.8). event "status".
' mode "run": ONE session. A fresh X25519 keypair, POST
'   /v1/device-codes, event "started" (shortCode, expiresIn), then
'   POST /v1/device-codes/poll at the service's interval until one of:
'     "approved"     answer (verified like a typed code's, opened with
'                    the session hash in place of code_hash) + grant
'                    (the invite code to redeem, normalized)
'     "expired"      ran out, or the record is gone (404 / 410)
'     "denied"       turned away in SoulSync
'     "bad_answer"   the answer didn't open or verify (userMessage)
'     "failed"       create failed (userMessage)
'     "rate_limited" create refused for now (retryAfterSeconds)
'   or the screen sets cancel, which ends the loop with no event.
'   The screen asks for a new session after "expired"; this task
'   never makes a second one.
'
' The private key never leaves this task and is zeroed whatever the
' ending. The poll token goes in the body, never the url, and is never
' logged; the short code is only a label.

sub init()
    m.top.functionName = "runTask"
end sub

sub runTask()
    m.pendingEvent = ""
    if m.top.mode = "status"
        dcStatus()
    else
        dcRun()
    end if
    if m.pendingEvent <> "" then m.top.event = m.pendingEvent
end sub

function dcRoot() as string
    out = m.top.baseUrl
    while right(out, 1) = "/"
        out = left(out, len(out) - 1)
    end while
    return out
end function

function dcStr(v as dynamic) as string
    if v = invalid then return ""
    t = rkType(v)
    if t = "String" or t = "roString" then return v
    return ""
end function

function dcInt(v as dynamic, fallback as integer) as integer
    if v = invalid then return fallback
    t = rkType(v)
    if t = "Integer" or t = "LongInteger" or t = "roInteger" or t = "roLongInteger" then return int(v)
    return fallback
end function

function dcClamp(v as integer, lo as integer, hi as integer) as integer
    if v < lo then return lo
    if v > hi then return hi
    return v
end function

' DeviceCodeClient.validShortCode: 6 characters of the pairing alphabet
' once dashes are dropped
function dcCleanShortCode(code as string) as string
    alphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
    clean = ""
    up = ucase(code)
    for i = 1 to len(up)
        ch = mid(up, i, 1)
        if ch <> "-" then clean = clean + ch
    end for
    if len(clean) <> 6 then return ""
    for i = 1 to 6
        if instr(1, alphabet, mid(clean, i, 1)) = 0 then return ""
    end for
    return clean
end function

function dcIsHex64(s as string) as boolean
    if len(s) <> 64 then return false
    digits = "0123456789abcdefABCDEF"
    for i = 1 to 64
        if instr(1, digits, mid(s, i, 1)) = 0 then return false
    end for
    return true
end function

sub dcZero(priv as object)
    if priv = invalid then return
    for i = 0 to priv.Count() - 1
        priv.SetEntry(i, 0)
    end for
end sub

' the error envelope's code + retry, or invalid when it doesn't decode
function dcEnvelope(text as string) as object
    parsed = ParseJSON(text)
    if parsed = invalid or rkType(parsed) <> "roAssociativeArray" then return invalid
    if not parsed.DoesExist("error") or rkType(parsed.error) <> "roAssociativeArray" then return invalid
    e = parsed.error
    return { code: dcStr(e.code), retry: dcInt(e.retry_after_seconds, -1) }
end function

sub dcStatus()
    m.top.available = false
    result = dcHttp("GET", dcRoot() + "/v1/status", "")
    if result <> invalid and result.code >= 200 and result.code < 300
        body = ParseJSON(result.body)
        if body <> invalid and rkType(body) = "roAssociativeArray" and body.DoesExist("features") and rkType(body.features) = "roArray"
            for each f in body.features
                if dcStr(f) = "device_codes" then m.top.available = true
            end for
        end if
    end if
    m.pendingEvent = "status"
end sub

sub dcRun()
    keyPair = hpkeGenerateEphemeralKeyPair()
    if keyPair = invalid
        m.top.userMessage = pmRelayError()
        m.pendingEvent = "failed"
        return
    end if
    dcRunWith(keyPair.privateKey, cxB64UrlEncode(keyPair.publicKey))
    dcZero(keyPair.privateKey)
end sub

sub dcRunWith(priv as object, pubB64 as string)
    body = "{""device_pubkey"":" + vxEscapeJsonString(pubB64) + ",""device_name"":" + vxEscapeJsonString(m.top.deviceName) + ",""app"":""SoulSync Player"",""app_version"":" + vxEscapeJsonString(m.top.appVersion) + "}"
    result = dcHttp("POST", dcRoot() + "/v1/device-codes", body)
    if result = invalid
        m.top.userMessage = pmNoInternet()
        m.pendingEvent = "failed"
        return
    end if
    if result.code < 200 or result.code >= 300
        env = dcEnvelope(result.body)
        if env <> invalid and env.code = "rate_limited"
            retry = env.retry
            if retry < 0 then retry = 60
            m.top.retryAfterSeconds = retry
            m.pendingEvent = "rate_limited"
        else if env <> invalid and env.code = "version_mismatch"
            m.top.userMessage = "Please update the SoulSync app to sign in with a code."
            m.pendingEvent = "failed"
        else
            m.top.userMessage = pmRelayError()
            m.pendingEvent = "failed"
        end if
        return
    end if
    created = ParseJSON(result.body)
    if created = invalid or rkType(created) <> "roAssociativeArray"
        m.top.userMessage = pmRelayError()
        m.pendingEvent = "failed"
        return
    end if
    shortCode = dcCleanShortCode(dcStr(created.short_code))
    pollToken = dcStr(created.poll_token)
    sessionHash = lcase(dcStr(created.session_hash))
    if shortCode = "" or pollToken = "" or not dcIsHex64(sessionHash)
        m.top.userMessage = pmRelayError()
        m.pendingEvent = "failed"
        return
    end if
    expiresIn = dcClamp(dcInt(created.expires_in, 600), 1, 600)
    interval = dcClamp(dcInt(created.interval, 2), 1, 60)

    m.top.shortCode = shortCode
    m.top.expiresIn = expiresIn
    m.top.event = "started"

    clock = CreateObject("roTimespan")
    deadlineMs = expiresIn * 1000
    pollBody = "{""poll_token"":" + vxEscapeJsonString(pollToken) + "}"
    waitMs = interval * 1000
    while true
        if not dcSleep(waitMs) then return          ' cancelled
        waitMs = interval * 1000
        if clock.TotalMilliseconds() >= deadlineMs
            m.pendingEvent = "expired"
            return
        end if
        poll = dcHttp("POST", dcRoot() + "/v1/device-codes/poll", pollBody)
        if m.top.cancel then return
        if poll = invalid
            ' the network blinked: poll again at the interval
        else if poll.code < 200 or poll.code >= 300
            env = dcEnvelope(poll.body)
            if env <> invalid and env.code = "rate_limited"
                slow = env.retry
                if slow < interval then slow = interval
                waitMs = slow * 1000
            else if poll.code = 404 or poll.code = 410
                m.pendingEvent = "expired"
                return
            end if
        else
            parsed = ParseJSON(poll.body)
            state = ""
            if parsed <> invalid and rkType(parsed) = "roAssociativeArray" then state = dcStr(parsed.state)
            if state = "expired"
                m.pendingEvent = "expired"
                return
            else if state = "denied"
                m.pendingEvent = "denied"
                return
            else if state = "approved"
                dcOpen(priv, dcStr(parsed.sealed_answer), sessionHash)
                return
            end if
            ' waiting, or a state this build doesn't know: keep polling
        end if
    end while
end sub

' 11.3: the answer opens with the session hash in place of code_hash and
' is verified like a typed code's; its grant must be a real pairing code
sub dcOpen(priv as object, sealed as string, sessionHash as string)
    bytes = invalid
    if sealed <> "" then bytes = verifyDecodeSealedBytes(sealed)
    if bytes = invalid
        m.top.userMessage = pmForBadAnswer("")
        m.pendingEvent = "bad_answer"
        return
    end if
    answer = verifySealedAnswer(priv, bytes, sessionHash)
    if not answer.ok
        m.top.userMessage = pmForBadAnswer(answer.reason)
        m.pendingEvent = "bad_answer"
        return
    end if
    grant = invalid
    if answer.DoesExist("grant") then grant = pcParse(answer.grant)
    if grant = invalid or not grant.ok
        m.top.userMessage = pmForBadAnswer("")
        m.pendingEvent = "bad_answer"
        return
    end if
    answer.Delete("grant")       ' the grant travels in its own field only
    m.top.grant = grant.code
    m.top.answer = answer
    m.pendingEvent = "approved"
end sub

' false when the screen cancelled during the wait
function dcSleep(ms as integer) as boolean
    span = CreateObject("roTimespan")
    port = CreateObject("roMessagePort")
    while span.TotalMilliseconds() < ms
        if m.top.cancel then return false
        wait(250, port)
    end while
    return not m.top.cancel
end function

' RendezvousTask.rtHttp's transfer: public-CA TLS, ~10s deadline.
' { code, body } or invalid on a transport failure
function dcHttp(method as string, url as string, body as string) as object
    port = CreateObject("roMessagePort")
    xfer = CreateObject("roUrlTransfer")
    xfer.SetMessagePort(port)
    xfer.SetUrl(url)
    xfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
    xfer.EnablePeerVerification(true)
    xfer.EnableHostVerification(true)
    xfer.AddHeader("Content-Type", "application/json; charset=utf-8")
    xfer.RetainBodyOnError(true)
    xfer.SetRequest(method)
    started = false
    if method = "POST"
        started = xfer.AsyncPostFromString(body)
    else
        started = xfer.AsyncGetToString()
    end if
    if not started then return invalid
    span = CreateObject("roTimespan")
    while span.TotalMilliseconds() < 10000
        msg = wait(250, port)
        if msg <> invalid and rkType(msg) = "roUrlEvent"
            if msg.GetResponseCode() < 0 then return invalid
            return { code: msg.GetResponseCode(), body: msg.GetString() }
        end if
        if m.top.cancel
            xfer.AsyncCancel()
            return invalid
        end if
    end while
    xfer.AsyncCancel()
    return invalid
end function
