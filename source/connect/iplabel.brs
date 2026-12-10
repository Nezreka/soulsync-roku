' iplabel.brs — stateless IP <-> DNS label codec for
' connect.ssync.net, a port of Android IpLabelCodec.kt
' (DESIGN-CONNECT v0 + Nov 21, 2026 DNS label correction).
'
' - IPv4 label: "a-b-c-d" (no leading zeros, octets 0..255)
' - IPv6 label: 32-char lowercase hex (the 16 address bytes)
' - Hostnames use dns_id = lookup_id's first 32 lowercase hex chars,
'   because a full 64-char lookup_id would break DNS's 63-char label
'   limit:
'     prod:    <ip-label>.<dns_id>.connect.ssync.net
'     staging: <ip-label>.<dns_id>.staging.connect.ssync.net
'   Off-DNS (headers, sealed payload, vault) always uses the full
'   64-char lookup_id.
'
' Kotlin throws IllegalArgumentException on bad input; BrightScript
' has no exceptions, so decoders/parsers here return invalid, and
' validators return boolean.

' Decimal string for a small non-negative integer, built digit by
' digit: str() pads with a sign space whose exact shape differs
' between firmware and desktop interpreters, and octet labels must
' be byte-exact ("192", never " 192").
function iplIntStr(v as integer) as string
    if v = 0 then return "0"
    out = ""
    n = v
    while n > 0
        out = mid("0123456789", (n mod 10) + 1, 1) + out
        n = n \ 10
    end while
    return out
end function

function iplProdZone() as string
    return "connect.ssync.net"
end function

function iplStagingZone() as string
    return "staging.connect.ssync.net"
end function

' dns_id = first 32 chars of lookup_id (ServerIdentity.dnsId).
function iplDnsIdFromLookupId(lookupId as string) as string
    return left(lookupId, 32)
end function

' Kotlin's LOWER_HEX_32 regex: ^[0-9a-f]{32}$ (lowercase only).
function iplIsLowerHex32(s as string) as boolean
    if len(s) <> 32 then return false
    digits = "0123456789abcdef"
    for i = 1 to 32
        if instr(1, digits, mid(s, i, 1)) = 0 then return false
    end for
    return true
end function

function iplValidateDnsId(dnsId as string) as boolean
    return iplIsLowerHex32(dnsId)
end function

' Kotlin's IPV4_OCTET regex ^(0|[1-9][0-9]{0,2})$: 1-3 digits, no
' leading zero unless the octet is exactly "0". Returns the value
' 0..999, or -1 when the shape is wrong; callers range-check 0..255
' as a separate step, exactly like the Kotlin code (the regex admits
' up to 999, the range check rejects).
function iplOctetShapeValue(part as string) as integer
    n = len(part)
    if n < 1 or n > 3 then return -1
    digits = "0123456789"
    for i = 1 to n
        if instr(1, digits, mid(part, i, 1)) = 0 then return -1
    end for
    if n > 1 and left(part, 1) = "0" then return -1
    return val(part)
end function

' Strict dotted-quad parse shared by encodeIp's IPv4 branch.
' Returns a 4-byte array or invalid.
function iplParseIpv4Bytes(ip as string) as object
    parts = ip.split(".")
    if parts.Count() <> 4 then return invalid
    out = cxNewByteArray()
    for i = 0 to 3
        v = iplOctetShapeValue(parts[i])
        if v < 0 or v > 255 then return invalid
        out.Push(v)
    end for
    return out
end function

function iplHexDigitValue(c as string) as integer
    code = asc(c)
    if code >= 48 and code <= 57 then return code - 48   ' 0-9
    if code >= 97 and code <= 102 then return code - 87  ' a-f
    if code >= 65 and code <= 70 then return code - 55   ' A-F
    return -1
end function

' Parse one IPv6 group (1-4 hex digits) -> 0..65535 or -1.
function iplParseIpv6Group(g as string) as integer
    n = len(g)
    if n < 1 or n > 4 then return -1
    v = 0
    for i = 1 to n
        d = iplHexDigitValue(mid(g, i, 1))
        if d < 0 then return -1
        v = v * 16 + d
    end for
    return v
end function

' Strict IPv6 parse (the branch Kotlin reaches via
' InetAddress.getByName after requiring a ':'). Supports the full
' 8-group form and one "::" zero compression. Returns 16 bytes or
' invalid. (Kotlin checks for '.' FIRST and routes anything dotted
' to the IPv4 branch, so embedded-IPv4 forms like "::ffff:1.2.3.4"
' are rejected there — iplEncodeIp keeps that same branch order.)
function iplParseIpv6Bytes(ip as string) as object
    headParts = []
    tailParts = []
    dc = instr(1, ip, "::")
    if dc > 0
        if instr(dc + 2, ip, "::") > 0 then return invalid  ' at most one "::"
        headStr = left(ip, dc - 1)
        tailStr = mid(ip, dc + 2)
        if headStr <> "" then headParts = headStr.split(":")
        if tailStr <> "" then tailParts = tailStr.split(":")
        total = headParts.Count() + tailParts.Count()
        if total > 7 then return invalid  ' "::" must compress >= 1 group
        groups = []
        for each g in headParts
            groups.Push(g)
        end for
        for i = 1 to 8 - total
            groups.Push("0")
        end for
        for each g in tailParts
            groups.Push(g)
        end for
    else
        groups = ip.split(":")
        if groups.Count() <> 8 then return invalid
    end if

    out = cxNewByteArray()
    for each g in groups
        v = iplParseIpv6Group(g)
        if v < 0 then return invalid
        out.Push((v \ 256) mod 256)
        out.Push(v mod 256)
    end for
    return out
end function

' Kotlin parseStrictIp branch order: trim; empty -> throw; contains
' '.' -> strict IPv4; else must contain ':' -> IPv6.
' Returns { bytes, is_ipv6 } or invalid.
function iplParseStrictIp(ip as string) as object
    trimmed = pcTrim(ip)
    if trimmed = "" then return invalid
    if instr(1, trimmed, ".") > 0
        b = iplParseIpv4Bytes(trimmed)
        if b = invalid then return invalid
        return { bytes: b, is_ipv6: false }
    end if
    if instr(1, trimmed, ":") = 0 then return invalid
    b = iplParseIpv6Bytes(trimmed)
    if b = invalid then return invalid
    return { bytes: b, is_ipv6: true }
end function

' IpLabelCodec.encodeIp: IPv4 -> "a-b-c-d", IPv6 -> 32-char hex.
' Returns the label, or invalid on a bad address.
function iplEncodeIp(ip as string) as string
    parsed = iplParseStrictIp(ip)
    if parsed = invalid then return invalid
    b = parsed.bytes
    if parsed.is_ipv6 then return cxHexEncode(b)
    return iplIntStr(b.GetEntry(0)) + "-" + iplIntStr(b.GetEntry(1)) + "-" + iplIntStr(b.GetEntry(2)) + "-" + iplIntStr(b.GetEntry(3))
end function

' IpLabelCodec.decodeLabel. Returns an AA:
'   { bytes: <4 or 16 bytes>, is_ipv6: boolean,
'     ip: <dotted quad for IPv4; lowercase hex of the bytes for
'          IPv6 — the form the Android test compares> }
' or invalid when the label is malformed.
function iplDecodeLabel(label as string) as object
    if label = "" then return invalid

    if instr(1, label, "-") > 0
        parts = label.split("-")
        if parts.Count() <> 4 then return invalid
        out = cxNewByteArray()
        for i = 0 to 3
            v = iplOctetShapeValue(parts[i])
            if v < 0 or v > 255 then return invalid
            out.Push(v)
        end for
        return { bytes: out, is_ipv6: false, ip: iplIntStr(out.GetEntry(0)) + "." + iplIntStr(out.GetEntry(1)) + "." + iplIntStr(out.GetEntry(2)) + "." + iplIntStr(out.GetEntry(3)) }
    end if

    if not iplIsLowerHex32(label) then return invalid
    b = cxHexDecode(label)
    if b = invalid then return invalid
    return { bytes: b, is_ipv6: true, ip: cxHexEncode(b) }
end function

' IpLabelCodec.buildHostname. Returns the hostname or invalid.
function iplBuildHostname(ip as string, dnsId as string, staging as boolean) as string
    if not iplValidateDnsId(dnsId) then return invalid
    label = iplEncodeIp(ip)
    if label = invalid then return invalid
    zone = iplProdZone()
    if staging then zone = iplStagingZone()
    return label + "." + dnsId + "." + zone
end function

' IpLabelCodec.buildWildcardHostname: "*.<dns_id>.<zone>".
function iplBuildWildcardHostname(dnsId as string, staging as boolean) as string
    if not iplValidateDnsId(dnsId) then return invalid
    zone = iplProdZone()
    if staging then zone = iplStagingZone()
    return "*." + dnsId + "." + zone
end function

' ---------------------------------------------------------------
' Candidate classification — CandidateAddress.classifyUrl
' (ConnectProtocol.kt), used by the pairing candidate probe
' (CandidateAddressRacer on Android). Returns "lan", "wan", or
' "custom". Kotlin's logic, in its order:
'   1. Take the URL's host (lowercased). Decode its FIRST label
'      with IpLabelCodec: a connect hostname's first label is the
'      IP-encoded label (<ip-label>.<dns_id>.connect.ssync.net),
'      so a decodable label yields the server's real IP, and the
'      scope follows from whether that IP is private/link-local.
'      (Kotlin does not check the zone here — any host whose first
'      label decodes is classified by the decoded IP.)
'   2. Else, if the host is an IP literal (all digits/dots, or
'      contains ':'), parse it and classify the same way.
'   3. Else CUSTOM (plain hostnames, unparseable hosts).

' Extract the host from a URL the way java.net.URI.getHost does
' for the candidate shapes this client sees: scheme and
' path/query/fragment dropped, userinfo dropped, port dropped,
' IPv6 brackets unwrapped, result lowercased. "" when there is
' no usable host.
function iplHostOfUrl(url as string) as string
    rest = url
    schemeEnd = instr(1, rest, "://")
    if schemeEnd > 0 then rest = mid(rest, schemeEnd + 3)

    hostPort = ""
    stopped = false
    for i = 1 to len(rest)
        c = mid(rest, i, 1)
        if c = "/" or c = "?" or c = "#"
            stopped = true
        end if
        if not stopped then hostPort = hostPort + c
    end for

    atPos = instr(1, hostPort, "@")
    while atPos > 0
        hostPort = mid(hostPort, atPos + 1)
        atPos = instr(1, hostPort, "@")
    end while

    if left(hostPort, 1) = "["
        closePos = instr(1, hostPort, "]")
        if closePos > 2 then return lcase(mid(hostPort, 2, closePos - 2))
        return ""
    end if

    colonPos = instr(1, hostPort, ":")
    if colonPos > 0 then hostPort = left(hostPort, colonPos - 1)
    return lcase(hostPort)
end function

' InetAddress.isSiteLocalAddress || isLinkLocalAddress ||
' isLoopbackAddress, plus Kotlin's explicit RFC 1918 re-check
' (same set for IPv4). RFC 6598 CGNAT (100.64.0.0/10) is NOT LAN.
' IPv6 follows Java: site-local is fec0::/10, link-local is
' fe80::/10, loopback is ::1.
function iplIsPrivateOrLinkLocal(b as object, isIpv6 as boolean) as boolean
    if b = invalid then return false
    if isIpv6
        if b.Count() <> 16 then return false
        b0 = b.GetEntry(0)
        b1 = b.GetEntry(1)
        if b0 = 254 and (b1 and 192) = 128 then return true  ' fe80::/10 link-local
        if b0 = 254 and (b1 and 192) = 192 then return true  ' fec0::/10 site-local
        isLoop = true
        for i = 0 to 14
            if b.GetEntry(i) <> 0 then isLoop = false
        end for
        if isLoop and b.GetEntry(15) = 1 then return true    ' ::1
        return false
    end if
    if b.Count() <> 4 then return false
    b0 = b.GetEntry(0)
    b1 = b.GetEntry(1)
    if b0 = 10 then return true                             ' 10.0.0.0/8
    if b0 = 172 and b1 >= 16 and b1 <= 31 then return true  ' 172.16.0.0/12
    if b0 = 192 and b1 = 168 then return true               ' 192.168.0.0/16
    if b0 = 169 and b1 = 254 then return true               ' 169.254.0.0/16 link-local
    if b0 = 127 then return true                            ' 127.0.0.0/8 loopback
    return false
end function

function iplClassifyCandidate(url as string) as string
    host = iplHostOfUrl(url)
    if host = "" then return "custom"

    ' 1. IP-encoded label as the first label.
    firstLabel = host
    dotPos = instr(1, host, ".")
    if dotPos > 0 then firstLabel = left(host, dotPos - 1)
    decoded = iplDecodeLabel(firstLabel)
    if decoded <> invalid
        if iplIsPrivateOrLinkLocal(decoded.bytes, decoded.is_ipv6) then return "lan"
        return "wan"
    end if

    ' 2. Raw IP literal: all digits/dots (IPv4-shaped) or any ':'
    '    (IPv6). Kotlin attempts InetAddress.getByName only for
    '    those shapes; a parse failure falls through to CUSTOM.
    isLiteral = false
    if instr(1, host, ":") > 0
        isLiteral = true
    else
        isLiteral = len(host) > 0
        for i = 1 to len(host)
            c = mid(host, i, 1)
            if (c < "0" or c > "9") and c <> "." then isLiteral = false
        end for
    end if
    if isLiteral
        parsed = iplParseStrictIp(host)
        if parsed <> invalid
            if iplIsPrivateOrLinkLocal(parsed.bytes, parsed.is_ipv6) then return "lan"
            return "wan"
        end if
    end if

    return "custom"
end function

' ---------------------------------------------------------------
' Tailnet detection + away ordering — CandidateAddress
' .isTailnetUrl and CandidateAddressRacer.awayOrder
' (CandidateAddressRacer.kt), used by the pairing candidate probe
' (PairingScreen.startAdmit): away from home the direct public
' address is tried first, then tailscale, then the rest (a tunnel
' — its own address last, it carries everything through someone
' else's network).

' CandidateAddress.isTailnetUrl: the server on tailscale — a
' connect name (or raw ip) in 100.64.0.0/10 or fd7a:115c:a1e0::/48,
' or a MagicDNS name (*.ts.net). Kotlin's order: the .ts.net
' suffix first; then the IP from the first label's IpLabelCodec
' decode, falling back to a raw IP literal only when the label
' does not decode.
function iplIsTailnetUrl(url as string) as boolean
    host = iplHostOfUrl(url)
    if host = "" then return false
    if right(host, len(".ts.net")) = ".ts.net" then return true

    firstLabel = host
    dotPos = instr(1, host, ".")
    if dotPos > 0 then firstLabel = left(host, dotPos - 1)
    decoded = iplDecodeLabel(firstLabel)
    bytes = invalid
    isIpv6 = false
    if decoded <> invalid
        bytes = decoded.bytes
        isIpv6 = decoded.is_ipv6
    else
        parsed = iplParseStrictIp(host)
        if parsed = invalid then return false
        bytes = parsed.bytes
        isIpv6 = parsed.is_ipv6
    end if

    if isIpv6
        if bytes.Count() <> 16 then return false
        ' fd7a:115c:a1e0::/48
        return bytes.GetEntry(0) = 253 and bytes.GetEntry(1) = 122 and bytes.GetEntry(2) = 17 and bytes.GetEntry(3) = 92 and bytes.GetEntry(4) = 161 and bytes.GetEntry(5) = 224
    end if
    if bytes.Count() <> 4 then return false
    ' 100.64.0.0/10
    b1 = bytes.GetEntry(1)
    return bytes.GetEntry(0) = 100 and b1 >= 64 and b1 <= 127
end function

' awayOrder's sort key, the Kotlin `when` in its order: tailnet
' first-check (1), then WAN scope (0), else (2). A tailnet URL
' that also classifies WAN still gets 1.
function iplAwayKey(url as string) as integer
    if iplIsTailnetUrl(url) then return 1
    if iplClassifyCandidate(url) = "wan" then return 0
    return 2
end function

' awayOrder: a STABLE sort of the non-LAN candidate URLs by
' iplAwayKey (Kotlin's sortedBy is stable, so equal keys keep
' their answer order — the insertion sort here is stable too).
function iplAwayOrder(urls as object) as object
    out = []
    keys = []
    for each u in urls
        out.Push(u)
        keys.Push(iplAwayKey(u))
    end for
    for i = 1 to out.Count() - 1
        j = i
        while j > 0 and keys[j - 1] > keys[j]
            tmpU = out[j - 1]
            out[j - 1] = out[j]
            out[j] = tmpU
            tmpK = keys[j - 1]
            keys[j - 1] = keys[j]
            keys[j] = tmpK
            j = j - 1
        end while
    end for
    return out
end function

' IpLabelCodec.parseHostname. Returns
'   { ip, ip_label, dns_id, staging, bytes, is_ipv6 }
' or invalid. Mirrors the Kotlin order: trim, drop one trailing dot,
' staging zone is matched before prod (the staging zone string ends
' with the prod zone string, so order matters), then the prefix must
' be exactly <ip-label>.<dns_id>.
function iplParseHostname(hostname as string) as object
    normalized = pcTrim(hostname)
    if right(normalized, 1) = "." then normalized = left(normalized, len(normalized) - 1)

    staging = false
    prefix = ""
    stagingSuffix = "." + iplStagingZone()
    prodSuffix = "." + iplProdZone()
    if right(normalized, len(stagingSuffix)) = stagingSuffix
        prefix = left(normalized, len(normalized) - len(stagingSuffix))
        staging = true
    else if right(normalized, len(prodSuffix)) = prodSuffix
        prefix = left(normalized, len(normalized) - len(prodSuffix))
    else
        return invalid
    end if

    labels = prefix.split(".")
    if labels.Count() <> 2 then return invalid
    ipLabel = labels[0]
    dnsId = labels[1]
    if not iplValidateDnsId(dnsId) then return invalid
    decoded = iplDecodeLabel(ipLabel)
    if decoded = invalid then return invalid

    return { ip: decoded.ip, ip_label: ipLabel, dns_id: dnsId, staging: staging, bytes: decoded.bytes, is_ipv6: decoded.is_ipv6 }
end function
