' SoulSync for Roku — entry point.
' Shows the main scene and keeps the app alive while it has focus.

sub Main(args as dynamic)
    screen = CreateObject("roSGScreen")
    m.port = CreateObject("roMessagePort")
    screen.setMessagePort(m.port)

    scene = screen.CreateScene("MainScene")
    screen.show()
    ' focus set before this is lost: the page that opened by itself
    ' (Settings' "Sign in automatically") gets it now
    scene.callFunc("shown")
    ' The exit-confirm dialog's Exit App choice (Android's
    ' Activity.finish()): the scene raises exitApp and the
    ' channel ends.
    scene.observeField("exitApp", m.port)
    ' the screensaver's poke (MainScene saverPoke): roAppManager is a
    ' main-thread object, so the roku's own screensaver is held off here
    appMgr = CreateObject("roAppManager")
    scene.observeField("saverPoke", m.port)

    ' Deep-link delivery: the standard contentId slot, or a
    ' "pair" launch parameter carrying a soulsync://pair link
    ' (MainScene.handleDeepLink routes it, MainActivity.takeLink's
    ' analogue).
    if args <> invalid and (args.contentId <> invalid or args.pair <> invalid or args.demo <> invalid)
        scene.callFunc("handleDeepLink", args)
    end if
    ' the same while the channel is open already
    asked = CreateObject("roInput")
    asked.SetMessagePort(m.port)

    while true
        msg = wait(0, m.port)
        msgType = rkType(msg)
        if msgType = "roSGScreenEvent"
            if msg.isScreenClosed() then return
        else if msgType = "roInputEvent"
            said = msg.GetInfo()
            if said <> invalid and (said.contentId <> invalid or said.pair <> invalid or said.demo <> invalid)
                scene.callFunc("handleDeepLink", said)
            end if
        else if msgType = "roSGNodeEvent"
            if msg.getField() = "exitApp" and msg.getData() = true then return
            if msg.getField() = "saverPoke" and appMgr <> invalid then appMgr.UpdateLastKeyPressTime()
        end if
    end while
end sub
