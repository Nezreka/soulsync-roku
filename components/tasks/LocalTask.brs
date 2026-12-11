' LocalTask — pairing on the home network without
' connect.ssync.net, the SceneGraph Task form of Android
' LocalServerFinder.kt (core/connect). The pure halves (host
' expansion, hello decode, lookup body) are in
' source/connect/localfind.brs; this task is the network half:
'
'   operation "hello":  GET <base>/api/devices/local/hello for
'       ONE host (m.top.host, a bare IPv4 address from the scan,
'       or a typed host / host:port) -> outcome "found" with
'       foundBaseUrl / fingerprint / lookupId, or "not_found".
'   operation "lookup": POST <baseUrl>/api/devices/local/lookup
'       {selector, reply_key} -> the same sealed, signed answer
'       the relay would carry, verified by the same verifier.brs
'       pipeline. Outcomes mirror LookupOutcome: "verified"
'       (answer AA set), "rate_limited" (retryAfterSeconds = 60,
'       Android's fixed local value), "unreachable" with
'       userMessage / failureReason from pairingmessages.brs.
'
' The code is still the authorisation: only something that knows
' the code's hash can seal an answer that opens and verifies, and
' the code is named by its one-way selector (pairingcode.brs
' pcLocalSelector) — the raw code never enters this task, and
' its hash is used only to derive the selector and to bind the
' HPKE info inside the verifier. The ephemeral private key is
' zeroed after the lookup, success or failure (Android zeroes it
' in a finally block).
'
' TLS: these two calls skip certificate checks ON PURPOSE, like
' Android's trust-all client for the same calls: the server's
' certificate isn't pinned yet (the answer is what pins it),
' nothing secret is sent, and what comes back is trusted for its
' signature, not for the connection.
' DIVERGENCE: Android installs a trust-all X509TrustManager (the
' TLS chain is ignored but the handshake still runs); Roku has
' no trust-manager hook, so this task disables peer and host
' verification on roUrlTransfer for these two calls only — the
' same trust posture, reached by the platform's only switch.
'
' DIVERGENCE (timeouts): Android's finder client sets a 700ms
' connect timeout and a 4s read timeout; roUrlTransfer has one
' deadline per transfer, so hello probes get a single 1000ms
' deadline (a live host answers hello in milliseconds; a dead
' one is a refused or unanswered connect) and the lookup gets
' 4000ms, Android's read timeout. The pairing screen also scans
' with a window of concurrent hello tasks instead of Android's
' 48-permit semaphore over the whole /24 (see PairingScreen).

sub init()
    m.top.functionName = "runTask"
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
    if m.top.operation = "lookup"
        ltRunLookup()
    else
        ltRunHello()
    end if
end sub

sub ltZeroPriv(keyPair as object)
    priv = keyPair.privateKey
    if priv = invalid then return
    for i = 0 to priv.Count() - 1
        priv.SetEntry(i, 0)
    end for
end sub

sub ltSetUnreachable(message as string, reason as string)
    print "[pairing] local lookup not verified: "; reason
    m.pendingOutcome = "unreachable"
    m.top.userMessage = message
    m.top.failureReason = reason
end sub

' GET /api/devices/local/hello for one host.
sub ltRunHello()
    base = lfHelloBase(m.top.host, lfDefaultPort())
    result = ltHttp("GET", base + "/api/devices/local/hello", "", 1000)
    if result = invalid or result.code < 200 or result.code >= 300
        m.pendingOutcome = "not_found"
        return
    end if
    server = lfParseHello(result.body, base)
    if server = invalid
        m.pendingOutcome = "not_found"
        return
    end if
    m.top.foundBaseUrl = server.base_url
    m.top.fingerprint = server.fingerprint
    m.top.lookupId = server.lookup_id
    m.pendingOutcome = "found"
end sub

' POST /api/devices/local/lookup + full Option B verify,
' LocalServerFinder.lookup's outcome mapping:
'   429 -> RateLimited(60); any other non-2xx -> the server
'   doesn't know this code's selector (UNKNOWN_CODE); transport
'   failure -> NO_INTERNET; an unparseable or unverifiable
'   sealed answer -> forBadAnswer.
sub ltRunLookup()
    keyPair = hpkeGenerateEphemeralKeyPair()
    if keyPair = invalid
        ltSetUnreachable(pmFallback(), "keygen_failed")
        return
    end if

    selector = pcLocalSelector(m.top.codeHash)
    body = lfBuildLookupBody(selector, cxB64UrlEncode(keyPair.publicKey))
    result = ltHttp("POST", m.top.baseUrl + "/api/devices/local/lookup", body, 4000)

    if result = invalid
        ltZeroPriv(keyPair)
        ltSetUnreachable(pmNoInternet(), "no_internet")
        return
    end if
    if result.code = 429
        ltZeroPriv(keyPair)
        m.top.retryAfterSeconds = 60
        m.pendingOutcome = "rate_limited"
        m.top.userMessage = pmFallback()
        return
    end if
    if result.code < 200 or result.code >= 300
        ltZeroPriv(keyPair)
        ltSetUnreachable(pmUnknownCode(), "unknown_code")
        return
    end if

    sealedBytes = lfDecodeLocalSealed(result.body)
    if sealedBytes = invalid
        ltZeroPriv(keyPair)
        ltSetUnreachable(pmForBadAnswer(""), "bad_answer")
        return
    end if

    answer = verifySealedAnswer(keyPair.privateKey, sealedBytes, m.top.codeHash)
    ltZeroPriv(keyPair)
    if not answer.ok
        ltSetUnreachable(pmForBadAnswer(answer.reason), answer.reason)
        return
    end if

    m.top.answer = answer
    m.pendingOutcome = "verified"
    m.top.userMessage = ""
end sub

' Minimal synchronous transfer on this task's own thread, with
' certificate verification disabled (see the header: these two
' calls trust the answer's signature, not the connection).
' Returns { code, body } or invalid on transport failure/timeout.
function ltHttp(method as string, url as string, body as string, timeoutMs as integer) as object
    port = CreateObject("roMessagePort")
    xfer = CreateObject("roUrlTransfer")
    xfer.SetMessagePort(port)
    xfer.SetUrl(url)
    xfer.EnablePeerVerification(false)
    xfer.EnableHostVerification(false)
    xfer.AddHeader("Content-Type", "application/json; charset=utf-8")
    xfer.SetRequest(method)

    started = false
    if method = "POST"
        started = xfer.AsyncPostFromString(body)
    else
        started = xfer.AsyncGetToString()
    end if
    if not started then return invalid

    span = CreateObject("roTimespan")
    while span.TotalMilliseconds() < timeoutMs
        msg = wait(200, port)
        if msg <> invalid and rkType(msg) = "roUrlEvent"
            if msg.GetResponseCode() < 0 then return invalid
            return { code: msg.GetResponseCode(), body: msg.GetString() }
        end if
    end while
    return invalid
end function
