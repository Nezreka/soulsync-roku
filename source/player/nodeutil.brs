' nodeutil.brs: roSGNode identity. "=" and "<>" between two nodes is a
' runtime type mismatch on a roku (it stops the channel in the debugger);
' isSameNode is the comparison, and either side may be invalid here.

function rkSameNode(a as dynamic, b as dynamic) as boolean
    if type(a) <> "roSGNode" or type(b) <> "roSGNode" then return false
    return a.isSameNode(b)
end function

' a Poster pointed at artwork. the server's image routes want the device
' token, and a Poster sends no headers of its own: give it an http agent
' carrying the token, but ONLY for this server's own urls (a youtube thumb
' or an avatar on another host must never see the token). the shell
' publishes the base url and token on m.global (rkBase / rkToken)
sub rkArt(node as dynamic, url as dynamic)
    if type(node) <> "roSGNode" then return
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
