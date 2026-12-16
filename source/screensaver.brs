' screensaver.brs: soul city as the roku's own screensaver.
'
' the roku calls RunScreenSaver() (instead of Main) when it has been idle
' for the time set in Roku Settings and SoulSync is the screensaver picked
' there (Theme, Screensavers): soul city shows even when the app is
' closed. it reads the paired server from the vault the app keeps; with
' none paired, or the server unreachable, it shows the sky and the hills
' with a line saying why. any key ends it (the roku closes the screen).

sub RunScreenSaver()
    screen = CreateObject("roSGScreen")
    port = CreateObject("roMessagePort")
    screen.setMessagePort(port)
    ' the pack's posters carry the device token, only to this server
    ' (nodeutil.brs rkArt reads these, as the app's own posters do)
    g = screen.getGlobalNode()
    base = ""
    token = ""
    record = vaultLoad()
    if record <> invalid
        base = record.last_working_base_url
        while Right(base, 1) = "/"
            base = Left(base, Len(base) - 1)
        end while
        token = record.device_token
    end if
    g.addFields({ rkBase: base, rkToken: token })
    screen.CreateScene("CityScreensaver")
    screen.show()
    while true
        msg = wait(0, port)
        if type(msg) = "roSGScreenEvent" and msg.isScreenClosed() then return
    end while
end sub
