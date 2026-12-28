' SkinArtTask.brs: see SkinArtTask.xml.

sub init()
    m.steps = 0
    m.top.functionName = "skinArt"
end sub

sub skinArt()
    ask = m.top.ask
    if ask = invalid then return
    out = { key: ask.key, art: ask.art, main: invalid, accent: invalid, file: "", missed: false }
    if ask.stale <> "" then DeleteFile(ask.stale)
    cover = invalid
    if ask.art <> ""
        if ask.had = ask.art or skFetch(ask)
            cover = CreateObject("roBitmap", "tmp:/skin-cover")
        else
            out.missed = true
        end if
    end if
    colors = skOurs()
    if cover <> invalid
        cover = skSized(cover, 160, 160)
        if cover <> invalid then read = skCoverRead(cover) else read = invalid
        if read <> invalid
            colors = read
            out.main = read.main
            out.accent = read.accent
        end if
    end if
    look = skLook(ask.skin, colors)
    pic = invalid
    if look.skin.back.kind <> "flat" then pic = skBackdrop(look, cover)
    if pic <> invalid
        pic.Finish()
        png = pic.GetPng(0, 0, pic.GetWidth(), pic.GetHeight())
        if png <> invalid and png.Count() > 0 and png.WriteFile(ask.path) then out.file = ask.path
    end if
    m.top.answer = out
end sub

' the cover into tmp:/skin-cover
function skFetch(ask as object) as boolean
    if left(ask.art, 4) <> "http" then return CopyFile(ask.art, "tmp:/skin-cover")
    xfer = CreateObject("roUrlTransfer")
    port = CreateObject("roMessagePort")
    xfer.SetMessagePort(port)
    xfer.SetUrl(ask.art)
    xfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
    xfer.InitClientCertificates()
    ' only this server may see the token
    if ask.token <> "" then xfer.AddHeader("Authorization", "Bearer " + ask.token)
    DeleteFile("tmp:/skin-cover")
    if not xfer.AsyncGetToFile("tmp:/skin-cover") then return false
    msg = wait(15000, port)
    if type(msg) <> "roUrlEvent"
        xfer.AsyncCancel()
        return false
    end if
    return msg.GetResponseCode() = 200
end function

function skSmooth(pic as object) as object
    r = CreateObject("roRegion", pic, 0, 0, pic.GetWidth(), pic.GetHeight())
    if r <> invalid then r.SetScaleMode(1)
    return r
end function

' pic as w by h. a roku that is told to draw does it later: a picture that was
' just drawn is empty for the next one that's made from it, and for reading
' its pixels, whatever Finish says. as a png it is there for sure
function skSized(pic as object, w as integer, h as integer) as object
    out = CreateObject("roBitmap", { width: w, height: h, AlphaEnable: true })
    if out = invalid then return invalid
    out.Clear(255)
    out.DrawScaledObject(0, 0, w / pic.GetWidth(), h / pic.GetHeight(), skSmooth(pic))
    out.Finish()
    png = out.GetPng(0, 0, w, h)
    if png = invalid or png.Count() = 0 then return invalid
    m.steps = m.steps + 1
    file = "tmp:/skin-step-" + m.steps.toStr() + ".png"
    if not png.WriteFile(file) then return invalid
    made = CreateObject("roBitmap", file)
    DeleteFile(file)
    return made
end function

function skCoverRead(cover as object) as object
    small = skSized(cover, 64, 64)
    if small = invalid then return invalid
    px = small.GetByteArray(0, 0, 64, 64)
    if px = invalid then return invalid
    return skCoverColors(px)
end function

' what's behind the page, 256 by 144
function skBackdrop(look as object, cover as object) as object
    w = 256
    h = 144
    pic = CreateObject("roBitmap", { width: w, height: h, AlphaEnable: true })
    if pic = invalid then return invalid
    first = look.back[0]
    pic.Clear(skInt(skAlpha(first, 1.0)))
    kind = look.skin.back.kind
    if kind = "fade"
        n = look.back.Count() - 1
        if n < 1 then return invalid
        for y = 0 to h - 1
            at = y * n / (h - 1.0)
            i = int(at)
            if i > n - 1 then i = n - 1
            pic.DrawRect(0, y, w, 1, skInt(skAlpha(skMix(look.back[i], look.back[i + 1], at - i), 1.0)))
        end for
    else if kind = "glow"
        light = CreateObject("roBitmap", "pkg:/images/skins/back-light_light.png")
        if light = invalid then return invalid
        for i = 1 to look.back.Count() - 1
            a = (i - 1) * 2.4
            r = w * (0.5 - (i - 1) * 0.06)
            x = w * (0.5 + 0.42 * cos(a))
            y = h * (0.3 + 0.22 * (i - 1) + 0.1 * sin(a * 1.3))
            k = r * 2 / light.GetWidth()
            c = look.back[i]
            pic.DrawScaledObject(int(x - r), int(y - r), k, k, light, skInt(skAlpha(c, c[3] * 0.62)))
        end for
        ' the buttons keep a calm ground
        for y = int(h * 0.55) to h - 1
            pic.DrawRect(0, y, w, 1, skInt(skAlpha(first, skClamp(0.72 * (y / h - 0.55) / 0.45, 0.0, 1.0))))
        end for
    else
        if cover = invalid then return invalid
        soft = cover
        if kind = "blur"
            ' down to a few pixels, then up again step by step
            for each side in [48, 18, 36, 72, 144]
                soft = skSized(soft, side, side)
                if soft = invalid then return invalid
            end for
        end if
        wide = w * 1.24
        k = wide / soft.GetWidth()
        pic.DrawScaledObject(int(-w * 0.12), int((h - soft.GetHeight() * k) / 2), k, k, skSmooth(soft))
        ' as solid as it takes to read words on it anywhere
        dim_ = look.skin.back.dim
        top = skClamp(dim_ + 0.08, 0.0, 1.0)
        middle = skClamp(dim_ + 0.16, 0.0, 1.0)
        foot = skClamp(dim_, 0.9, 1.0)
        for y = 0 to h - 1
            at = y / (h - 1.0)
            if at < 0.45
                a = top + (middle - top) * at / 0.45
            else
                a = middle + (foot - middle) * (at - 0.45) / 0.55
            end if
            pic.DrawRect(0, y, w, 1, skInt(skAlpha(first, a)))
        end for
    end if
    return pic
end function
