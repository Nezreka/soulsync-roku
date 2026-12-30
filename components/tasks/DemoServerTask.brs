' DemoServerTask: see DemoServerTask.xml. One loop, one port: the door that
' callers knock on, each caller until it has its answer, and the pictures
' being fetched for them (a picture from here can't send the app on to a
' secure address, so they're brought here first).

sub init()
    m.top.functionName = "serve"
end sub

sub serve()
    port = CreateObject("roMessagePort")
    addr = CreateObject("roSocketAddress")
    addr.SetAddress("127.0.0.1:" + m.top.door.toStr())
    door = CreateObject("roStreamSocket")
    door.SetMessagePort(port)
    door.SetAddress(addr)
    door.NotifyReadable(true)
    door.Listen(24)
    if not door.eOK()
        print "[demo] no door: "; door.Status()
        m.top.failed = true
        return
    end if
    print "[demo] open on "; addr.GetAddress()
    state = dsFresh(library())
    callers = {}
    m.pictures = {} ' address: { file, waiting: [callers] }
    m.fetches = {}  ' the transfer's id: address
    m.port = port
    m.top.open = true
    while true
        msg = wait(0, port)
        if rkType(msg) = "roUrlEvent"
            pictureLanded(msg)
        else if rkType(msg) = "roSocketEvent"
            id = msg.GetSocketID()
            if id = door.GetID()
                if door.IsReadable()
                    who = door.Accept()
                    if who <> invalid
                        who.SetMessagePort(port)
                        who.NotifyReadable(true)
                        callers[who.GetID().toStr()] = { sock: who, text: "" }
                    end if
                end if
            else
                one = callers[id.toStr()]
                if one <> invalid and one.sock.IsReadable()
                    part = one.sock.ReceiveStr(8192)
                    if part = ""
                        one.sock.Close()
                        callers.Delete(id.toStr())
                    else
                        one.text = one.text + part
                        ask = dsParse(one.text)
                        if ask <> invalid
                            callers.Delete(id.toStr())
                            answer = dsAnswer(state, ask)
                            if answer.picture <> invalid
                                bringPicture(answer.picture, { sock: one.sock, ask: ask })
                            else
                                say(one.sock, ask, answer)
                                one.sock.Close()
                            end if
                        end if
                    end if
                end if
            end if
        end if
    end while
end sub

sub bringPicture(url as string, caller as object)
    ' one that's in the app already
    if left(url, 5) = "pkg:/"
        say(caller.sock, caller.ask, { code: 200, file: url })
        caller.sock.Close()
        return
    end if
    known = m.pictures[url]
    if known <> invalid
        if known.waiting = invalid
            say(caller.sock, caller.ask, { code: 200, file: known.file })
            caller.sock.Close()
        else
            known.waiting.Push(caller)
        end if
        return
    end if
    get = CreateObject("roUrlTransfer")
    get.SetCertificatesFile("common:/certs/ca-bundle.crt")
    get.SetUrl(url)
    get.SetMessagePort(m.port)
    known = { file: "tmp:/demo-" + get.GetIdentity().toStr() + ".jpg", waiting: [caller], get: get }
    m.pictures[url] = known
    m.fetches[get.GetIdentity().toStr()] = url
    if not get.AsyncGetToFile(known.file) then pictureDone(url, false)
end sub

sub pictureLanded(msg as object)
    id = msg.GetSourceIdentity().toStr()
    url = m.fetches[id]
    if url = invalid then return
    m.fetches.Delete(id)
    pictureDone(url, msg.GetResponseCode() = 200)
end sub

sub pictureDone(url as string, here as boolean)
    known = m.pictures[url]
    answer = dsNo()
    if here then answer = { code: 200, file: known.file }
    for each caller in known.waiting
        say(caller.sock, caller.ask, answer)
        caller.sock.Close()
    end for
    known.waiting = invalid
    known.get = invalid
    ' the next one asking tries again
    if not here then m.pictures.Delete(url)
end sub

' today's list from the internet, or the copy in the app
function library() as object
    ask = CreateObject("roUrlTransfer")
    ask.SetCertificatesFile("common:/certs/ca-bundle.crt")
    ask.SetUrl(dcAddress() + "catalog.json")
    port = CreateObject("roMessagePort")
    ask.SetMessagePort(port)
    lib = invalid
    if ask.AsyncGetToString()
        msg = wait(2500, port)
        if msg <> invalid and msg.GetResponseCode() = 200 then lib = dcRead(msg.GetString())
        if msg = invalid then ask.AsyncCancel()
    end if
    if lib = invalid
        print "[demo] the list in the app"
        lib = dcRead(ReadAsciiFile("pkg:/images/demo/catalog.json"))
    end if
    return lib
end function

' the answer, all of it: a page of json or a picture
sub say(sock as object, ask as object, answer as object)
    nl = chr(13) + chr(10)
    body = CreateObject("roByteArray")
    kind = "application/json; charset=utf-8"
    if answer.file <> invalid
        body.ReadFile(answer.file)
        kind = "image/jpeg"
        if right(answer.file, 5) = ".webp" then kind = "image/webp"
    else if answer.data <> invalid
        body.FromAsciiString(FormatJson(answer.data))
    end if
    head = "HTTP/1.1 " + answer.code.toStr() + " " + dsWord(answer.code) + nl
    head = head + "Content-Type: " + kind + nl + "Content-Length: " + body.Count().toStr() + nl + "Connection: close" + nl + nl
    out = CreateObject("roByteArray")
    out.FromAsciiString(head)
    if ask.method <> "HEAD" then out.Append(body)
    clock = CreateObject("roTimespan")
    sent = 0
    while sent < out.Count() and clock.TotalMilliseconds() < 4000
        n = sock.Send(out, sent, out.Count() - sent)
        if n > 0
            sent = sent + n
        else if sock.eAgain() or sock.eWouldBlock()
            sleep(4)
        else
            exit while
        end if
    end while
    print "[demo] "; ask.method; " "; ask.path; " -> "; answer.code; " "; sent; "b"
end sub
