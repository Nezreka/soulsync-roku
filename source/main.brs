' SoulSync for Roku — entry point.
' Shows the main scene and keeps the app alive while it has focus.

sub Main(args as dynamic)
    screen = CreateObject("roSGScreen")
    m.port = CreateObject("roMessagePort")
    screen.setMessagePort(m.port)

    scene = screen.CreateScene("MainScene")
    screen.show()

    ' Deep-link delivery: the standard contentId slot, or a
    ' "pair" launch parameter carrying a soulsync://pair link
    ' (MainScene.handleDeepLink routes it, MainActivity.takeLink's
    ' analogue).
    if args <> invalid and (args.contentId <> invalid or args.pair <> invalid)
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
