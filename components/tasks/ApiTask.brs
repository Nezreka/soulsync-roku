' ApiTask — see ApiTask.xml for the contract. One call per task
' instance; screens fire several in parallel (one node each) the
' way Android fires async calls inside coroutineScope.

sub init()
    m.top.functionName = "runTask"
    ' where the page was when it asked: a save on its way out of a friend's
    ' place still belongs there
    m.visitId = vaultVisitId()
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
    op = lcase(m.top.operation)
    if op <> "get" and op <> "put" and op <> "post" and op <> "delete"
        m.pendingOutcome = "http_error"
        m.top.response = "Unknown Api operation: " + m.top.operation
        return
    end if

    base = m.top.baseUrl
    token = m.top.token
    if base = "" or token = ""
        record = vaultLoad()
        if record = invalid
            m.pendingOutcome = "unreachable"
            return
        end if
        if base = ""
            base = vaultHomeBase(record)
            if not m.top.home then base = vtBase(base, m.visitId)
        end if
        if token = "" then token = record.device_token
    end if
    if m.top.anonymous then token = ""
    base = apiTrimTrailingSlash(base)
    if base = ""
        m.pendingOutcome = "unreachable"
        return
    end if

    path = m.top.path
    if left(path, 1) <> "/" then path = "/" + path
    base = vtBaseFor(base, path)
    clock = CreateObject("roTimespan")
    turn = CreateObject("roTimespan")
    deadline = apiDeadlineMs(m.top.deadlineMs)
    result = invalid
    ' a busy server turns api calls away with 503 for a moment (its
    ' request watchdog keeps the pages up when every thread is taken),
    ' and a Roku that just woke has no network yet: a read is safe to
    ' ask again, so wait it out a few times rather than fail the
    ' screen ("Couldn't load the guide." on a busy night, an empty
    ' Home after a start)
    tries = { busy: 0, lost: 0 }
    while true
        turn.Mark()
        m.apiWhy = ""
        result = apiHttp(op, base + path, m.top.body, token, deadline)
        code = 0
        if result <> invalid then code = result.code
        pause = apiPause(op, code, turn.TotalMilliseconds(), tries)
        if pause < 0 then exit while
        why = "503 busy"
        if code = 0 then why = "no answer (" + m.apiWhy + ")"
        print "[api] "; ucase(op); " "; apiShownPath(path); " -> "; why; ", again in "; pause; "ms"
        sleep(pause)
    end while
    fetchMs = clock.TotalMilliseconds()
    ' one line per call on the debug console: the path without its query
    ' (queries can carry search text), the status. never the token
    shown = apiShownPath(path)
    if result = invalid
        print "[api] "; ucase(op); " "; shown; " -> no answer "; m.apiWhy
    else
        print "[api] "; ucase(op); " "; shown; " -> "; result.code; " "; fetchMs; "ms "; len(result.body); "b"
    end if
    if result = invalid
        m.pendingOutcome = "unreachable"
        return
    end if
    m.top.httpCode = result.code
    m.top.response = result.body
    if result.code = 401 and apiIsRevocation(result.body)
        ' DeviceRevoked: ONLY a 401 whose body carries a revocation
        ' marker unpairs (CertPinningOkHttp.isRevocation). A plain
        ' 401 is an ordinary error — the token may be fine and the
        ' endpoint merely refused.
        m.pendingOutcome = "unauthorized"
    else if result.code >= 200 and result.code < 300
        m.pendingOutcome = "success"
        clock.Mark()
        parsed = ParseJSON(result.body)
        parseMs = clock.TotalMilliseconds()
        if apiShortShow(parsed, path) or apiFaces(parsed, path) then m.top.response = ""
        if parsed <> invalid and rkType(parsed) = "roAssociativeArray"
            m.top.data = parsed
        end if
        if parseMs >= 100 then print "[api] parse "; shown; " "; parseMs; "ms publish "; clock.TotalMilliseconds() - parseMs; "ms"
    else
        m.pendingOutcome = "http_error"
    end if
end sub

' people come with their picture in the answer, as text. it becomes a file
' here, off the screen's thread, and the page gets the file's name: a Poster
' can't draw from text, and the answer is copied without it. true for a social one
function apiFaces(data as dynamic, path as string) as boolean
    if left(path, 12) <> "/api/social/" then return false
    apiFacesIn(data, 0)
    return true
end function

sub apiFacesIn(data as dynamic, depth as integer)
    if depth > 6 then return
    if rkType(data) = "roArray"
        for each one in data
            apiFacesIn(one, depth + 1)
        end for
    else if rkType(data) = "roAssociativeArray"
        for each k in data
            if k = "avatar_data_url"
                data[k] = apiFaceFile(data[k])
            else
                apiFacesIn(data[k], depth + 1)
            end if
        end for
    end if
end sub

' "data:image/webp;base64,…" as a file. named by what's in it, so the same
' face is written once
function apiFaceFile(raw as dynamic) as string
    if rkType(raw) <> "String" and rkType(raw) <> "roString" then return ""
    if left(raw, 11) <> "data:image/" or len(raw) > 400000 then return ""
    semi = instr(1, raw, ";base64,")
    if semi < 12 or semi > 20 then return ""
    kind = lcase(mid(raw, 12, semi - 12))
    if kind <> "webp" and kind <> "png" and kind <> "jpeg" then return ""
    bytes = CreateObject("roByteArray")
    bytes.FromBase64String(mid(raw, semi + 8))
    if bytes.Count() < 16 then return ""
    digest = CreateObject("roEVPDigest")
    digest.Setup("md5")
    file = "tmp:/face_" + digest.Process(bytes) + "." + kind
    if CreateObject("roFileSystem").Exists(file) then return file
    if not bytes.WriteFile(file) then return ""
    return file
end function

' a podcast's episodes with only what a page shows of them. an older server
' sends each one's whole notes, 6 MB for some shows: cut here, before the
' answer is handed over and copied. 22 shows of them at once closed the app
' for want of memory. true when it was a show
function apiShortShow(data as dynamic, path as string) as boolean
    if left(path, 18) <> "/api/podcasts/show" then return false
    if rkType(data) <> "roAssociativeArray" or rkType(data.show) <> "roAssociativeArray" then return false
    if rkType(data.show.episodes) <> "roArray" then return false
    most = 0
    at = instr(1, path, "&limit=")
    if at > 0 then most = val(mid(path, at + 7), 10)
    out = []
    whole = false
    for each ep in data.show.episodes
        if whole and most > 0 and out.Count() >= most then exit for
        if rkType(ep) = "roAssociativeArray"
            if ep.DoesExist("show_notes")
                ' the server that can't answer short
                whole = true
                for each k in ["show_notes", "show_title", "author", "transcript_url", "chapter_url", "enclosure_type"]
                    ep.Delete(k)
                end for
                words = ep.description
                if (rkType(words) = "roString" or rkType(words) = "String") and len(words) > 600 then ep.description = left(words, 600)
            end if
            out.Push(ep)
        end if
    end for
    data.show.episodes = out
    if whole then data.whole = true
    return true
end function

' CertPinningOkHttp.isRevocation: the server's two unpairing
' markers, matched as QUOTED JSON string values over the raw
' body (Kotlin: body.contains("\"device_token_invalid\"")) —
' a bare mention of the words is not a revocation.
function apiIsRevocation(body as string) as boolean
    q = chr(34)
    if instr(1, body, q + "device_token_invalid" + q) > 0 then return true
    if instr(1, body, q + "device_pick_expired" + q) > 0 then return true
    return false
end function

function apiTrimTrailingSlash(url as string) as string
    out = url
    while right(out, 1) = "/"
        out = left(out, len(out) - 1)
    end while
    return out
end function

' Synchronous transfer on this task's own thread, AdmitTask's
' shape: 10 s deadline in short wait slices (the Android client's
' OkHttp default read timeout). Returns {code, body} or invalid
' on transport failure / timeout. A response code < 0 (DNS,
' connect, TLS failure inside roUrlTransfer) is a transport
' failure, not an HTTP result.
function apiHttp(method as string, url as string, body as string, token as string, deadlineMs = 10000 as integer) as object
    port = CreateObject("roMessagePort")
    xfer = CreateObject("roUrlTransfer")
    xfer.SetMessagePort(port)
    xfer.SetUrl(url)
    ' without this the answer to a 4xx or 5xx comes empty: no words of the
    ' server's, and a device that was taken off never notices
    xfer.RetainBodyOnError(true)

    if lcase(left(url, 8)) = "https://"
        xfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
        xfer.EnablePeerVerification(true)
        host = apiHostOf(url)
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

    started = false
    if method = "put" or method = "post"
        xfer.SetRequest(ucase(method))
        xfer.AddHeader("Content-Type", "application/json; charset=utf-8")
        started = xfer.AsyncPostFromString(body)
    else if method = "delete"
        xfer.SetRequest("DELETE")
        started = xfer.AsyncGetToString()
    else
        xfer.SetRequest("GET")
        started = xfer.AsyncGetToString()
    end if
    if not started then return invalid

    span = CreateObject("roTimespan")
    while span.TotalMilliseconds() < deadlineMs
        msg = wait(200, port)
        if msg <> invalid and rkType(msg) = "roUrlEvent"
            if msg.GetResponseCode() < 0
                m.apiWhy = msg.GetFailureReason()
                return invalid
            end if
            return { code: msg.GetResponseCode(), body: msg.GetString() }
        end if
    end while
    m.apiWhy = "nothing in " + (deadlineMs \ 1000).toStr() + " s"
    return invalid
end function

function apiHostOf(url as string) as string
    rest = url
    schemeEnd = instr(1, rest, "://")
    if schemeEnd > 0 then rest = mid(rest, schemeEnd + 3)
    out = ""
    for i = 1 to len(rest)
        c = mid(rest, i, 1)
        if c = ":" or c = "/" then return out
        out = out + c
    end for
    return out
end function

' how long to wait before asking again after a busy 503: reads only (a
' write may have landed before the answer was lost), about ten seconds in
' all, past the watchdog's usual burst
function apiBusyWaits(op as string) as object
    if lcase(op) <> "get" then return []
    return [1500, 3000, 5000]
end function

' the wait before this call is asked again, -1: never. code 0 is no
' answer at all; one that failed at once found no network (or a server
' that's starting) and is worth another try within about four seconds,
' one that ran into its deadline isn't. counts the tries it hands out
function apiPause(op as string, code as integer, tookMs as integer, tries as object) as integer
    if code = 503
        waits = apiBusyWaits(op)
        if tries.busy >= waits.Count() then return -1
        tries.busy = tries.busy + 1
        return waits[tries.busy - 1]
    end if
    if code <> 0 or lcase(op) <> "get" or tookMs > 3000 then return -1
    waits = [500, 1200, 2500]
    if tries.lost >= waits.Count() then return -1
    tries.lost = tries.lost + 1
    return waits[tries.lost - 1]
end function

' the path for the debug console: without its query (queries can carry
' search text)
function apiShownPath(path as string) as string
    q = instr(1, path, "?")
    if q > 0 then return left(path, q - 1)
    return path
end function

' a call's own deadline: 10 s unless the caller set one. a live tune waits
' on the server for the channel's first playlist (the admin's startup wait,
' up to 120 s): 10 s gave up on a cold converted channel the server went on
' to start (#2698)
function apiDeadlineMs(asked as dynamic) as integer
    if asked = invalid then return 10000
    n = asked
    if n < 1000 then return 10000
    if n > 180000 then return 180000
    return n
end function
