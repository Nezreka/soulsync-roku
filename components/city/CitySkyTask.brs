' CitySkyTask.brs: see CitySkyTask.xml.

sub init()
    m.top.functionName = "skyDraw"
end sub

sub skyDraw()
    look = m.top.look
    if m.top.stale <> "" then DeleteFile(m.top.stale)
    sky = CreateObject("roBitmap", { width: 480, height: 1080, AlphaEnable: true })
    if sky = invalid or look = invalid
        m.top.file = ""
        return
    end if
    sky.Clear(look.bottom)
    ' the same art, order and strengths as SoulCity's own layers
    drawn = skyLayer(sky, "fade", look.top)
    stars = CreateObject("roBitmap", "pkg:/images/city/stars.png")
    if stars <> invalid
        sky.DrawObject(0, 0, stars)
        sky.DrawObject(0, 336, stars)
    end if
    drawn = skyLayer(sky, "wash-base", &hFFFFFFFF) and drawn
    if look.day > 0 then drawn = skyLayer(sky, "wash-day", skyWhite(look.day)) and drawn
    if look.cloud > 0 then drawn = skyLayer(sky, "wash-cloud", skyWhite(look.cloud)) and drawn
    sky.Finish()
    png = invalid
    if drawn then png = sky.GetPng(0, 0, 480, 1080)
    if png <> invalid and png.Count() > 0 and png.WriteFile(m.top.path)
        m.top.file = m.top.path
    else
        m.top.file = ""
    end if
end sub

' a 4 px wide gradient, stretched across
function skyLayer(sky as object, name as string, tint as integer) as boolean
    art = CreateObject("roBitmap", "pkg:/images/city/" + name + ".png")
    if art = invalid then return false
    return sky.DrawScaledObject(0, 0, 480 / art.GetWidth(), 1.0, art, tint)
end function

' white at a strength: what a poster's opacity does
function skyWhite(strength as float) as integer
    a = Int(strength * 255 + 0.5)
    if a > 255 then a = 255
    return &hFFFFFF00 + a
end function
