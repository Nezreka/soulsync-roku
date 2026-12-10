' SoulSync for Roku — entry point.
' Shows the main scene and keeps the app alive while it has focus.

sub Main(args as dynamic)
    screen = CreateObject("roSGScreen")
    m.port = CreateObject("roMessagePort")
    screen.setMessagePort(m.port)

    scene = screen.CreateScene("MainScene")
    screen.show()

    if args <> invalid and args.contentId <> invalid
        scene.callFunc("handleDeepLink", args)
    end if

    while true
        msg = wait(0, m.port)
        msgType = type(msg)
        if msgType = "roSGScreenEvent"
            if msg.isScreenClosed() then return
        end if
    end while
end sub
