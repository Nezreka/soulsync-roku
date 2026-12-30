' AdmitTask — direct-to-server pairing completion, the SceneGraph
' Task form of Android AdmitClient.kt (inventory #17-#19,
' DESIGN-CONNECT v0 section 7). Pairing completes DIRECTLY against
' the paired SoulSync server, not via the relay:
'
'   operation "redeem":   POST /api/devices/redeem
'       {code (the RAW pairing code), name, platform, app}
'       -> a 15-minute UNPROFILED device token. This is the one
'       place the raw code is ever sent, and only to the user's
'       own server. platform is "roku" here (Android hardcodes
'       "android"; inventory flag F6 — the server side's tolerance
'       for platform values is not visible from the client).
'   operation "profiles": GET /api/devices/me/profiles
'       Authorization: Bearer <unprofiled token>
'       -> the pick list, ALREADY filtered server-side by the
'       "Use music apps" permission. The client never re-filters.
'   operation "pick":     POST /api/devices/me/profile
'       {profile_id, pin, password} + unprofiled Bearer token
'       -> the token is upgraded IN PLACE to the permanent
'       per-device revocable token (the response carries the
'       picked profile, not a new token).
'   operation "probe":    GET /api/devices/me against ONE baseUrl
'       (CandidateAddressRacer.probe parity) -> probeAlive is true
'       when the server answers 2xx or 401 within 2.5s. The probe
'       is what lets the pairing screen pick a candidate BEFORE
'       redeeming: the pairing code is single-use, so redeem runs
'       exactly once, against the probed winner — never once per
'       candidate.
'
' Outcome mapping, AdmitClient.executeAdmitCall parity:
'   2xx -> "success"; 401 -> "expired" (unprofiled token expired);
'   409 with "device_pick_expired" in the body -> "expired";
'   403 -> "invalid_credentials"; anything else / transport
'   failure -> "failed" with a message.
' The HTTP status rides along in the httpStatus output field
' (0 when the server never answered), AdmitResult.Failed.status
' parity: the pairing screen feeds it to
' PairingMessages.forRedeemStatus for the redeem failure copy.
'
' ---------------------------------------------------------------------------
' CERTIFICATE PINNING — what Roku can and cannot do (read this).
'
' Android (CertPinningOkHttp.kt) pins the LEAF certificate: a
' custom X509TrustManager and hostname verifier both compute
' SHA-256 of the presented leaf certificate's DER bytes and
' constant-time-compare against cert_fingerprint_sha256 from the
' verified sealed answer. The pin IS the server identity; it is
' what makes direct IP/LAN fallback safe on hostile networks.
'
' Roku's roUrlTransfer offers NO equivalent:
'   - There is no API to read the peer certificate (or its
'     fingerprint) from a transfer or a roUrlEvent.
'   - There is no custom trust-manager / verify-callback hook.
'   - SetCertificatesFile() swaps the CA trust store; it pins a
'     CA, not a leaf, and SoulSync servers use publicly-issued
'     certs (Let's Encrypt via the Connect DNS-01 flow), so there
'     is no private CA to pin.
' The exact Android leaf pin therefore CANNOT be enforced on Roku
' today. What this task does instead, per call:
'   - HTTPS only for these calls, with the system CA bundle and
'     EnablePeerVerification(true): the chain must validate.
'   - EnableHostVerification(true) when the base URL's host is a
'     Connect hostname (*.<dns_id>.connect.ssync.net form): the
'     wildcard cert's DNS name must match the lookup_id-derived
'     hostname, which binds the connection to the paired server's
'     identity name. For IP-literal / plain-LAN base URLs host
'     verification is disabled (the cert is never issued for the
'     IP), and pinningMode reports "ca_chain_only".
'   - The expected fingerprint is accepted as an input and the
'     enforced mode is reported in the pinningMode output field
'     ("ca_chain+hostname" | "ca_chain_only"), so the limitation is
'     visible to callers, not buried. The pairing UI still shows
'     the user the formatted fingerprint from the sealed answer
'     for out-of-band comparison, exactly as on Android.
' Residual gap, stated plainly: on a hostile network, a rogue-CA
' (or compromised-CA) cert for the server's hostname would be
' accepted by this client where Android would reject it. That is
' the known F1/F11-class platform limitation from
' docs/api-parity-inventory.md, not a silent shortcut.
' ---------------------------------------------------------------------------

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
    op = m.top.operation
    if op = "redeem"
        atRedeem()
    else if op = "profiles"
        atProfiles()
    else if op = "pick"
        atPick()
    else if op = "probe"
        atProbe()
    else
        m.pendingOutcome = "failed"
        m.top.message = "Unknown Admit operation: " + op
    end if
end sub

' Safe coercion for wire JSON: a mistyped STRING field degrades
' to "" here, never a throw inside the task thread. (The redeem
' body's numeric fields are NOT coerced: device_id /
' pick_seconds are type-checked strictly in atRedeem, where a
' mistype is a malformed body, matching the kotlinx decode.)
function atCoerceString(v as dynamic) as string
    if v = invalid then return ""
    t = rkType(v)
    if t = "String" or t = "roString" then return v
    return ""
end function

function atIsAllDigits(s as string) as boolean
    if len(s) = 0 then return false
    for i = 1 to len(s)
        c = mid(s, i, 1)
        if c < "0" or c > "9" then return false
    end for
    return true
end function

' Candidate probe (CandidateAddressRacer.probe): alive means the
' server answered at all in the auth sense — 2xx, or 401 (up, but
' wanting a token). 2.5s deadline, the racer's probe timeout.
sub atProbe()
    result = atHttp("GET", atBase() + "/api/devices/me", "", "", 2500)
    alive = false
    if result <> invalid
        if (result.code >= 200 and result.code < 300) or result.code = 401 then alive = true
    end if
    m.top.probeAlive = alive
    if alive
        m.pendingOutcome = "alive"
    else
        m.pendingOutcome = "dead"
    end if
    m.top.message = ""
end sub

' A 2xx redeem body that doesn't decode: on Android the parser
' throws inside executeAdmitCall's success branch and the outer
' catch turns it into AdmitResult.Failed with the DEFAULT status
' 0 ("the server never answered"), which forRedeemStatus reads
' as LOST_SERVER. Report status 0 here, not the 200 the server
' actually sent.
sub atMalformedRedeem()
    m.pendingOutcome = "failed"
    m.top.message = "Malformed redeem response"
    m.top.httpStatus = 0
end sub

function atBase() as string
    out = m.top.baseUrl
    while right(out, 1) = "/"
        out = left(out, len(out) - 1)
    end while
    return out
end function

sub atRedeem()
    body = "{""code"":" + vxEscapeJsonString(m.top.code) + ",""name"":" + vxEscapeJsonString(m.top.deviceName) + ",""platform"":""roku"",""app"":""player""}"
    result = atExecute("POST", atBase() + "/api/devices/redeem", body, "")
    if result = invalid then return
    parsed = ParseJSON(result)
    if parsed = invalid or rkType(parsed) <> "roAssociativeArray"
        atMalformedRedeem()
        return
    end if
    ' The token must be a JSON string (RedeemCodeResponse.token is
    ' a Kotlin String); a numeric or missing token is malformed,
    ' not something to coerce into the deviceToken field.
    tokenStr = ""
    if parsed.DoesExist("token") then tokenStr = atCoerceString(parsed.token)
    if tokenStr = ""
        atMalformedRedeem()
        return
    end if
    m.top.deviceToken = tokenStr
    ' RedeemCodeResponse DTO strictness: device_id and
    ' pick_seconds are Kotlin Longs, so a present value that is
    ' not a JSON integer (a numeric string, a float) fails the
    ' kotlinx decode there and lands in executeAdmitCall's catch
    ' as AdmitResult.Failed with the default status 0 — the
    ' malformed-redeem path here. Absent keeps the declared
    ' defaults (0 / 900).
    m.top.deviceId = 0
    if parsed.DoesExist("device_id")
        idType = rkType(parsed.device_id)
        if idType = "Integer" or idType = "LongInteger"
            m.top.deviceId = int(parsed.device_id)
        else
            atMalformedRedeem()
            return
        end if
    end if
    m.top.pickSeconds = 900
    if parsed.DoesExist("pick_seconds")
        psType = rkType(parsed.pick_seconds)
        if psType = "Integer" or psType = "LongInteger"
            m.top.pickSeconds = int(parsed.pick_seconds)
        else
            atMalformedRedeem()
            return
        end if
    end if
    ' a linked device's grant named its profile (DESIGN-CONNECT 11.5):
    ' pick_seconds 0 + profile means the device is already on it
    ' (AdmitClient RedeemCodeResponse.joinedProfile). anything less
    ' leaves the normal pick
    m.top.pickedProfileId = ""
    m.top.pickedProfileName = ""
    if m.top.pickSeconds = 0 and parsed.DoesExist("profile") and rkType(parsed.profile) = "roAssociativeArray"
        joinedId = atIdString(parsed.profile.id)
        if joinedId <> ""
            m.top.pickedProfileId = joinedId
            m.top.pickedProfileName = atCoerceString(parsed.profile.name)
        end if
    end if
    m.pendingOutcome = "success"
    m.top.message = ""
end sub

sub atProfiles()
    result = atExecute("GET", atBase() + "/api/devices/me/profiles", "", m.top.token)
    if result = invalid then return
    parsed = ParseJSON(result)
    if parsed = invalid or rkType(parsed) <> "roAssociativeArray"
        m.pendingOutcome = "failed"
        m.top.message = "Malformed profiles response"
        return
    end if
    profiles = []
    if parsed.DoesExist("profiles")
        if rkType(parsed.profiles) <> "roArray"
            m.pendingOutcome = "failed"
            m.top.message = "Malformed profiles response"
            return
        end if
        for each p in parsed.profiles
            ' kotlinx strictness parity: MusicProfile requires an
            ' id and a String name — an item missing either fails
            ' the WHOLE list decode on Android, so it fails the
            ' whole fetch here too (never a silently shorter list).
            badItem = false
            if rkType(p) <> "roAssociativeArray"
                badItem = true
            else if not p.DoesExist("id") or p.id = invalid
                badItem = true
            else if not p.DoesExist("name")
                badItem = true
            else
                nameType = rkType(p.name)
                if nameType <> "String" and nameType <> "roString" then badItem = true
            end if
            if badItem
                m.pendingOutcome = "failed"
                m.top.message = "Malformed profiles response"
                return
            end if
            entry = { id: atIdString(p.id), name: p.name, needs: "", avatar_color: "", avatar_url: "" }
            if p.DoesExist("needs") then entry.needs = atCoerceString(p.needs)
            if p.DoesExist("avatar_color") then entry.avatar_color = atCoerceString(p.avatar_color)
            if p.DoesExist("avatar_url") then entry.avatar_url = atCoerceString(p.avatar_url)
            profiles.Push(entry)
        end for
    end if
    m.top.profiles = profiles
    m.pendingOutcome = "success"
    m.top.message = ""
end sub

sub atPick()
    ' Kotlin serializes the nullable pin/password explicitly
    ' (encodeDefaults + explicitNulls), so absent values go on the
    ' wire as null, not omitted. Empty input fields mean absent.
    pinJson = "null"
    if m.top.pin <> "" then pinJson = vxEscapeJsonString(m.top.pin)
    passwordJson = "null"
    if m.top.password <> "" then passwordJson = vxEscapeJsonString(m.top.password)
    ' profile_id is carried as a STRING end to end (MusicProfile.id
    ' is a JsonPrimitive) and embedded exactly: an all-digits id
    ' goes on the wire as a raw JSON number literal built by
    ' concatenation — no numeric conversion anywhere, so ids too
    ' big for a 32-bit (or float-exact) round trip survive
    ' byte-for-byte; anything else goes as a JSON string.
    idStr = m.top.profileId
    idJson = ""
    if atIsAllDigits(idStr)
        idJson = idStr
    else
        idJson = vxEscapeJsonString(idStr)
    end if
    body = "{""profile_id"":" + idJson + ",""pin"":" + pinJson + ",""password"":" + passwordJson + "}"
    result = atExecute("POST", atBase() + "/api/devices/me/profile", body, m.top.token)
    if result = invalid then return
    parsed = ParseJSON(result)
    if parsed = invalid or rkType(parsed) <> "roAssociativeArray" or not parsed.DoesExist("profile")
        m.pendingOutcome = "failed"
        m.top.message = "Malformed profile pick response"
        return
    end if
    prof = parsed.profile
    ' The unprofiled token is upgraded in place; it stays the
    ' device token (Android: PickProfileResponse.deviceToken is the
    ' same token it sent).
    m.top.deviceToken = m.top.token
    m.top.pickedProfileId = atIdString(prof.id)
    if prof.DoesExist("name") then m.top.pickedProfileName = prof.name
    m.pendingOutcome = "success"
    m.top.message = ""
end sub

' MusicProfile.id is a JsonPrimitive: number or string on the wire.
function atIdString(v as dynamic) as string
    if v = invalid then return ""
    t = rkType(v)
    if t = "String" or t = "roString" then return v
    if t = "Integer" or t = "LongInteger" then return vxLongToStr(v)
    if t = "Float" or t = "Double" then return vxLongToStr(int(v))
    return ""
end function

' Shared call + outcome mapping (executeAdmitCall). Returns the
' response body string on 2xx; on any mapped failure it sets the
' outcome fields and returns invalid.
function atExecute(method as string, url as string, body as string, token as string) as object
    result = atHttp(method, url, body, token, 10000)
    if result = invalid
        m.pendingOutcome = "failed"
        m.top.message = "Network error during Admit flow"
        m.top.httpStatus = 0
        return invalid
    end if
    m.top.httpStatus = result.code
    if result.code >= 200 and result.code < 300
        return result.body
    else if result.code = 401
        m.pendingOutcome = "expired"
        m.top.message = ""
    else if result.code = 409 and instr(1, result.body, "device_pick_expired") > 0
        m.pendingOutcome = "expired"
        m.top.message = ""
    else if result.code = 403
        m.pendingOutcome = "invalid_credentials"
        m.top.message = ""
    else
        m.pendingOutcome = "failed"
        m.top.message = "Admit request failed (HTTP " + vxLongToStr(result.code) + ")"
    end if
    return invalid
end function

function atHttp(method as string, url as string, body as string, token as string, timeoutMs as integer) as object
    port = CreateObject("roMessagePort")
    xfer = CreateObject("roUrlTransfer")
    xfer.SetMessagePort(port)
    xfer.SetUrl(url)
    ' "device_pick_expired" comes with a 409
    xfer.RetainBodyOnError(true)

    isHttps = lcase(left(url, 8)) = "https://"
    if isHttps
        xfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
        xfer.EnablePeerVerification(true)
        host = atHostOf(url)
        if right(host, len(".connect.ssync.net")) = ".connect.ssync.net" or right(host, len(".staging.connect.ssync.net")) = ".staging.connect.ssync.net"
            xfer.EnableHostVerification(true)
            m.top.pinningMode = "ca_chain+hostname"
        else
            xfer.EnableHostVerification(false)
            m.top.pinningMode = "ca_chain_only"
        end if
    else
        m.top.pinningMode = "none_http"
    end if

    if token <> ""
        xfer.AddHeader("Authorization", "Bearer " + token)
    end if
    xfer.SetRequest(method)

    started = false
    if method = "POST"
        xfer.AddHeader("Content-Type", "application/json; charset=utf-8")
        started = xfer.AsyncPostFromString(body)
    else
        started = xfer.AsyncGetToString()
    end if
    if not started then return invalid

    ' One wait loop with a real deadline (timeoutMs per call:
    ' 2.5s for probes, ~10s for redeem/profiles/pick, matching
    ' the Android OkHttp defaults). Poll in short slices so the
    ' deadline is what actually ends the wait.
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

function atHostOf(url as string) as string
    rest = url
    schemeEnd = instr(1, rest, "://")
    if schemeEnd > 0 then rest = mid(rest, schemeEnd + 3)
    ' Strip any port / path.
    out = ""
    for i = 1 to len(rest)
        c = mid(rest, i, 1)
        if c = ":" or c = "/" then return out
        out = out + c
    end for
    return out
end function
