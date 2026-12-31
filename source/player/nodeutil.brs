' nodeutil.brs: roSGNode identity. "=" and "<>" between two nodes is a
' runtime type mismatch on a roku (it stops the channel in the debugger);
' isSameNode is the comparison, and either side may be invalid here.

function rkSameNode(a as dynamic, b as dynamic) as boolean
    if rkType(a) <> "roSGNode" or rkType(b) <> "roSGNode" then return false
    return a.isSameNode(b)
end function

' a Poster pointed at artwork. the server's image routes want the device
' token, and a Poster sends no headers of its own: give it an http agent
' carrying the token, but ONLY for this server's own urls (a youtube thumb
' or an avatar on another host must never see the token). the shell
' publishes the base url and token on m.global (rkBase / rkToken)
sub rkArt(node as dynamic, url as dynamic)
    if rkType(node) <> "roSGNode" then return
    u = ""
    if url <> invalid then u = url
    if u <> "" and rkIsOwnServer(u)
        agent = rkArtAgent()
        if agent <> invalid then node.setHttpAgent(agent)
    end if
    node.uri = rkCoverSize(u)
end sub

' an imported playlist can carry the store's original cover, 3000 px and
' megabytes of it: a stick gives up on those. the shops that keep smaller
' copies say the size in the address
function rkCoverSize(url as string) as string
    if instr(1, url, "mzstatic.com/") > 0 then return rkSizeIn(url, "/", 600)
    if instr(1, url, "dzcdn.net/") > 0 then return rkSizeIn(url, "/", 500)
    if instr(1, url, "beatport.com/image_size/") > 0 then return rkSizeIn(url, "/image_size/", 500)
    ' spotify says the size with a code: 82c1 is the original (1400 px and
    ' more), b273 the same picture at 640
    if instr(1, url, "i.scdn.co/image/ab67616d000082c1") > 0
        return url.Replace("/ab67616d000082c1", "/ab67616d0000b273")
    end if
    if instr(1, url, "coverartarchive.org/") > 0
        for each side in ["/front", "/back"]
            if right(url, len(side)) = side then return url + "-500"
        end for
    end if
    return url
end function

' the <n>x<n> right after the last `before` brought down to px, when it is
' bigger. anything else is left as it is
function rkSizeIn(url as string, before as string, px as integer) as string
    at = 0
    seek = instr(1, url, before)
    while seek > 0
        at = seek + len(before)
        seek = instr(at, url, before)
    end while
    if at = 0 then return url
    i = at
    w = ""
    while mid(url, i, 1) >= "0" and mid(url, i, 1) <= "9"
        w = w + mid(url, i, 1)
        i = i + 1
    end while
    if w = "" or mid(url, i, 1) <> "x" then return url
    i = i + 1
    h = ""
    while mid(url, i, 1) >= "0" and mid(url, i, 1) <= "9"
        h = h + mid(url, i, 1)
        i = i + 1
    end while
    if h <> w or val(w) <= px then return url
    size = px.toStr()
    return left(url, at - 1) + size + "x" + size + mid(url, i)
end function

function rkIsOwnServer(url as string) as boolean
    g = m.global
    if g = invalid or not g.hasField("rkBase") then return false
    base = g.rkBase
    if base = invalid or base = "" then return false
    if len(url) < len(base) then return false
    if lcase(left(url, len(base))) <> lcase(base) then return false
    if len(url) = len(base) then return true
    nxt = mid(url, len(base) + 1, 1)
    return nxt = "/" or nxt = "?"
end function

function rkArtAgent() as dynamic
    g = m.global
    if g = invalid or not g.hasField("rkToken") then return invalid
    token = g.rkToken
    if token = invalid or token = "" then return invalid
    if m.rkArtAgentObj = invalid or m.rkArtAgentToken <> token
        agent = CreateObject("roHttpAgent")
        if agent = invalid then return invalid
        agent.SetCertificatesFile("common:/certs/ca-bundle.crt")
        agent.AddHeader("Authorization", "Bearer " + token)
        m.rkArtAgentObj = agent
        m.rkArtAgentToken = token
    end if
    return m.rkArtAgentObj
end function

' a picture's address that only means something on the device that saved it
' (a phone's own file or content address)
function rkElsewhere(url as string) as boolean
    at = instr(1, url, "://")
    return at > 1 and at < 9 and lcase(left(url, 4)) <> "http"
end function

' rkType(), with the boxed names a real roku gives values read out of parsed
' json (an array cell is "roInt", "roFloat", "roBoolean", not "Integer",
' "Float", "Boolean") folded onto the intrinsic names every check here
' compares against. the desktop interpreter only ever says the intrinsic
' name, which is how a whole catalog decoded to nothing on the tv
function rkType(v as dynamic) as string
    t = type(v)
    if left(t, 2) <> "ro" then return t
    if t = "roInt" or t = "roInteger" then return "Integer"
    if t = "roFloat" then return "Float"
    if t = "roDouble" or t = "roIntrinsicDouble" then return "Double"
    if t = "roLongInteger" then return "LongInteger"
    if t = "roBoolean" then return "Boolean"
    if t = "roInvalid" then return "Invalid"
    return t
end function

' a title logo drawn as android draws it (ContentScale.Fit, aligned
' bottom-start): a Poster's scaleToFit centers the art in its box, so a
' wide box put a tall logo in the middle of the page (Movies, a show's
' page). Once the bitmap is in, the box shrinks to the art's own shape,
' keeping its left edge and its bottom.
sub rkLogoBottomStart(p as object)
    if rkType(p) <> "roSGNode" then return
    ' a logo already in the texture cache can be ready before the observer
    if p.loadStatus = "ready"
        rkFitLogo(p)
    else
        p.observeField("loadStatus", "rkOnLogoBottomStart")
    end if
end sub

sub rkOnLogoBottomStart(event as object)
    p = event.getRoSGNode()
    if p = invalid or p.loadStatus <> "ready" then return
    p.unobserveField("loadStatus")
    rkFitLogo(p)
end sub

sub rkFitLogo(p as object)
    bw = p.bitmapWidth
    bh = p.bitmapHeight
    if bw <= 0 or bh <= 0 then return
    boxW = p.width
    boxH = p.height
    if boxW <= 0 or boxH <= 0 then return
    fitW = boxH * bw / bh
    if fitW <= boxW
        p.width = int(fitW + 0.5)
    else
        fitH = int(boxW * bh / bw + 0.5)
        t = p.translation
        p.translation = [t[0], t[1] + boxH - fitH]
        p.height = fitH
    end if
end sub

' a left right behind another left is still the same run along a row: at the
' row's start it stays there. after a short rest a left opens the sidebar.
' was / answer: { at (ms), running }. another key starts over
function rkLeftRun(was as object, key as string, press as boolean, at as longinteger) as object
    if key <> "left"
        if press then return { at: 0&, running: false }
        return was
    end if
    running = was.running
    if press then running = was.at > 0 and at >= was.at and at - was.at < 350
    return { at: at, running: running }
end function

' every page says which key it got, before anything else: the scene only hears
' the lefts a page has no use for
sub rkPageKey(key as string, press as boolean)
    if m.global = invalid or not m.global.hasField("leftRun") then return
    m.global.leftRun = rkLeftRun(m.global.leftRun, key, press, rkNowMs())
end sub

' the left that just came belongs to a run: the sidebar stays shut
function rkLeftStays() as boolean
    last = m.global.leftRun
    return last <> invalid and last.running and rkNowMs() - last.at < 350
end function

function rkNowMs() as longinteger
    dt = CreateObject("roDateTime")
    return dt.asSeconds() * 1000& + dt.getMilliseconds()
end function
