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
    node.uri = u
end sub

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
        agent.InitClientCertificates()
        agent.AddHeader("Authorization", "Bearer " + token)
        m.rkArtAgentObj = agent
        m.rkArtAgentToken = token
    end if
    return m.rkArtAgentObj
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

