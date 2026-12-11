' localfind.brs — the pure half of pairing on the home network.
'
' Port of Android LocalServerFinder.kt's pure functions
' (core/connect): the /24 host expansion behind find(), the
' hello-response decode behind hello(), and the lookup request
' body. The network halves (the hello probes and the lookup call
' themselves) live in components/tasks/LocalTask.brs, the
' SceneGraph form of the same class.
'
' A found server is an AA:
'   { base_url, fingerprint, lookup_id }
' base_url is built exactly as Kotlin builds it (lfHelloBase).

' LocalServerFinder.DEFAULT_PORT: SoulSync's https listener
' (core/connect/rendezvous.py DEFAULT_TLS_PORT).
function lfDefaultPort() as integer
    return 8443
end function

' java.net.Inet4Address.isSiteLocalAddress: RFC 1918 only
' (10/8, 172.16/12, 192.168/16). Link-local and loopback are NOT
' site-local in Java, so homeHosts never scans them.
function lfIsSiteLocalV4(b as object) as boolean
    if b = invalid or b.Count() <> 4 then return false
    b0 = b.GetEntry(0)
    b1 = b.GetEntry(1)
    if b0 = 10 then return true
    if b0 = 172 and b1 >= 16 and b1 <= 31 then return true
    if b0 = 192 and b1 = 168 then return true
    return false
end function

' LocalServerFinder.homeHosts: every other address on this
' device's private IPv4 networks, as /24s. Takes the device's own
' IPv4 addresses as strings (on device: the values of
' roDeviceInfo.GetIPAddrs(); the harness feeds fixtures). For
' each site-local address, the /24 is every last-octet 1..254
' except the device's own, in order; the combined list is
' de-duplicated keeping first occurrences (Kotlin's distinct()).
function lfHomeHosts(ownIps as object) as object
    out = []
    seen = {}
    for each ipStr in ownIps
        bytes = iplParseIpv4Bytes(ipStr)
        if bytes = invalid then ' skip unparseable / non-IPv4 values
        else if lfIsSiteLocalV4(bytes)
            prefix = iplIntStr(bytes.GetEntry(0)) + "." + iplIntStr(bytes.GetEntry(1)) + "." + iplIntStr(bytes.GetEntry(2))
            selfLast = bytes.GetEntry(3)
            for last = 1 to 254
                if last <> selfLast
                    host = prefix + "." + iplIntStr(last)
                    if not seen.DoesExist(host)
                        seen[host] = true
                        out.Push(host)
                    end if
                end if
            end for
        end if
    end for
    return out
end function

' The hello base URL (LocalServerFinder.hello): an address that
' contains ':' is used as-is (host:port — or an IPv6 literal,
' which is why Kotlin checks ':' and nothing smarter); anything
' else gets the default port appended.
function lfHelloBase(hostAndMaybePort as string, port as integer) as string
    if instr(1, hostAndMaybePort, ":") > 0
        return "https://" + hostAndMaybePort
    end if
    return "https://" + hostAndMaybePort + ":" + iplIntStr(port)
end function

' LocalServerFinder.probe's address cleaning: trim, drop an
' https:// or http:// prefix, drop trailing '/'s.
function lfCleanProbeAddress(address as string) as string
    out = pcTrim(address)
    if left(out, 8) = "https://" then out = mid(out, 9)
    if left(out, 7) = "http://" then out = mid(out, 8)
    while right(out, 1) = "/"
        out = left(out, len(out) - 1)
    end while
    return out
end function

' Safe string coercion for wire JSON (the LocalTask/RendezvousTask
' standard): only a real JSON string reads as a string.
function lfCoerceString(v as dynamic) as string
    if v = invalid then return ""
    t = rkType(v)
    if t = "String" or t = "roString" then return v
    return ""
end function

' Is the wire value a real JSON string? (LocalHello decode
' strictness: a field the Kotlin model declares String rejects
' the whole hello when it arrives as anything else.)
function lfIsString(v as dynamic) as boolean
    if v = invalid then return false
    t = rkType(v)
    return t = "String" or t = "roString"
end function

' The hello decode (LocalServerFinder.hello + LocalHello): a 2xx
' body counts only when it is a JSON object with soulsync
' exactly true and a non-blank lookup_id. fingerprint defaults
' to "" (LocalHello's declared default). Returns the LocalServer
' AA or invalid.
function lfParseHello(body as string, baseUrl as string) as object
    parsed = ParseJSON(body)
    if parsed = invalid or rkType(parsed) <> "roAssociativeArray" then return invalid
    soulsync = false
    if parsed.DoesExist("soulsync") and rkType(parsed.soulsync) = "Boolean" then soulsync = parsed.soulsync
    if not soulsync then return invalid
    ' LocalHello decode strictness: lookup_id and fingerprint are
    ' declared String in the Kotlin model, so a present non-string
    ' value (a numeric fingerprint, say) fails the decode there
    ' and the host is not a candidate — reject it here too,
    ' rather than coercing the value away.
    lookupId = ""
    if parsed.DoesExist("lookup_id")
        if not lfIsString(parsed.lookup_id) then return invalid
        lookupId = parsed.lookup_id
    end if
    if pcTrim(lookupId) = "" then return invalid
    fingerprint = ""
    if parsed.DoesExist("fingerprint")
        if not lfIsString(parsed.fingerprint) then return invalid
        fingerprint = parsed.fingerprint
    end if
    return { base_url: baseUrl, fingerprint: fingerprint, lookup_id: lookupId }
end function

' The local lookup request body (LocalLookupBody): the code's
' one-way selector and the ephemeral reply key, never the code
' and never its hash.
function lfBuildLookupBody(selector as string, replyKeyB64 as string) as string
    return "{""selector"":" + vxEscapeJsonString(selector) + ",""reply_key"":" + vxEscapeJsonString(replyKeyB64) + "}"
end function

' The local lookup response decode (LocalLookupResponse): the
' sealed answer is the body's "sealed" string, base64url-decoded
' directly (unlike the relay's, no hex spelling is accepted).
' Returns the sealed bytes or invalid.
function lfDecodeLocalSealed(body as string) as object
    parsed = ParseJSON(body)
    if parsed = invalid or rkType(parsed) <> "roAssociativeArray" then return invalid
    sealedStr = ""
    if parsed.DoesExist("sealed") then sealedStr = lfCoerceString(parsed.sealed)
    if sealedStr = "" then return invalid
    return cxB64UrlDecode(sealedStr)
end function
