' HomeHero.brs: the hero preview's glue on HomeScreen (Dec 16).
' herologic.brs is the rule (which clip, the rest, where Play
' starts); this file owns the Timer, the Video node and the
' answers. Android's TvHeroPreview.kt.
'
' the clip sits over the spotlight's backdrop and under its
' feathering, muted, fades in on its first frame and back to the
' art when it stops. any key that moves focus, the bell, a screen
' over Home, or the stage being rebuilt stops it. Play on the
' remote while it shows plays the title from the moment shown.

sub heroInit()
    m.heroGate = heroGateNew()
    m.heroClock = CreateObject("roTimespan")
    m.heroTimer = CreateObject("roSGNode", "Timer")
    m.heroTimer.repeat = false
    m.heroTimer.observeField("fire", "onHeroTimer")
    m.top.appendChild(m.heroTimer)
    m.heroPlans = {}
    m.heroSeq = 0
    m.heroPlan = invalid
    m.heroSrc = invalid
    m.heroShown = false
    m.heroPosMs = -1&
    m.heroVideo = invalid
    m.heroLabel = invalid
    m.heroCard = invalid
    m.heroRowId = ""
    m.heroCapsQuery = ""
    m.heroFading = false
    m.heroOn = heroReadEnabled()
end sub

function heroNow() as longinteger
    return m.heroClock.TotalMilliseconds() + 0&
end function

' Player settings > Home previews (deviceprefs.brs home_previews),
' read once and again each time Home comes back (Settings is a
' screen over it), not on every key
function heroEnabled() as boolean
    return m.heroOn
end function

function heroReadEnabled() as boolean
    sec = CreateObject("roRegistrySection", "soulsync_device_prefs")
    if sec = invalid then return true
    v = sec.Read("home_previews")
    if v = invalid then return true
    return v <> "0"
end function

' the clip's node, made with the stage (buildStage), right over the
' two backdrop posters. 16:9 at the art's width: the art's box is
' wider than 16:9, and the overhang sits under the feathering, so
' the picture fills it with no bars
sub heroBuildVideo(stage as object)
    heroStopNow()
    v = CreateObject("roSGNode", "Video")
    v.translation = [1920 - 1459, 0]
    v.width = 1459
    v.height = 821
    v.visible = false
    v.opacity = 0.0
    v.mute = true
    v.enableUI = false
    v.notificationInterval = 0.5
    v.observeField("state", "onHeroVideoState")
    v.observeField("position", "onHeroVideoPos")
    stage.appendChild(v)
    m.heroVideo = v
end sub

' the "Previously" pill: over the feathering, under the clock
sub heroBuildLabel(stage as object)
    g = CreateObject("roSGNode", "Group")
    g.opacity = 0.0
    g.visible = false
    stage.appendChild(g)
    m.heroLabel = g
end sub

sub heroDrawLabel(text as string)
    g = m.heroLabel
    if g = invalid then return
    while g.getChildCount() > 0
        g.removeChildIndex(0)
    end while
    if text = ""
        g.visible = false
        return
    end if
    h = 52
    w = uiTextWidth(text, 12, "semibold") + 48
    x = 1920 - 56 - w
    y = 128
    g.appendChild(uiRound(x, y, w, h, h \ 2, "0x00000061"))
    g.appendChild(uiRing(x, y, w, h, h \ 2, 2, "0xFFFFFF24"))
    g.appendChild(uiLabel(text, x, y, w, h, 12, "semibold", "0xFFFFFFEB", "center"))
    g.visible = true
end sub

' a key moved focus (or the card under it changed): stop, rest again
sub heroOnFocus()
    if not m.top.visible or m.top.saverUp
        ' Home draws itself again under another screen too, when its
        ' fresh rows come. a preview starting there took the decoder
        ' from the film just opened: it stayed black
        heroLeave()
        return
    end if
    card = activeCard()
    if card <> invalid and m.heroCard = invalid then m.heroOn = heroReadEnabled()
    if m.bellFocused then card = invalid
    m.heroCard = card
    m.heroRowId = heroFocusedRowId()
    heroGateFocus(m.heroGate, heroKey(heroTarget(card)), heroNow())
    heroStop(true)
    heroArm()
end sub

' the focused shelf's id ("continue" for Continue Watching), ""
' when none
function heroFocusedRowId() as string
    if m.focusSection < 0 or m.focusSection >= m.sections.Count() then return ""
    sec = m.sections[m.focusSection]
    if sec.DoesExist("id") and sec.id <> invalid then return hmPrimStr(sec.id)
    return ""
end function

' focus left the shelves (the bell, the mini bar, the sidebar), or a
' screen covers Home
sub heroLeave()
    heroGateLeave(m.heroGate)
    m.heroTimer.control = "stop"
    heroStop(true)
end sub

' the screensaver opened over Home: stop the preview (its sound played on
' under the city, and roku plays one thing at a time, so the city's music
' was refused). the next move on Home rests a card again: re-arming here
' could start a preview under another screen
sub onSaverUp()
    if m.top.saverUp then heroLeave()
end sub

sub heroArm()
    m.heroTimer.control = "stop"
    if not heroEnabled() then return
    w = heroGateWaitMs(m.heroGate, heroNow())
    if w < 0 then return
    secs = w / 1000.0
    if secs < 0.05 then secs = 0.05
    m.heroTimer.duration = secs
    m.heroTimer.control = "start"
end sub

sub onHeroTimer()
    if not heroEnabled() then return
    if heroGateWaitMs(m.heroGate, heroNow()) <> 0 then return
    t = heroTarget(m.heroCard)
    if t = invalid then return
    m.heroSeq = m.heroSeq + 1
    key = heroKey(t)
    if m.heroPlans.DoesExist(key)
        heroWithPlan(m.heroPlans[key])
        return
    end if
    fireApi("heroPlan:" + m.heroSeq.ToStr() + ":" + key, "get", heroPreviewPath(t), "")
end sub

' an answer for the hero: stale ones (focus moved since) are dropped
sub heroOnApi(tag as string, outcome as string, data as dynamic)
    parts = tag.Split(":")
    if parts.Count() < 2 then return
    if val(parts[1]) <> m.heroSeq then return
    if heroGateWaitMs(m.heroGate, heroNow()) <> 0 then return
    if parts[0] = "heroPlan"
        if outcome <> "success"
            heroGateEnded(m.heroGate)
            return
        end if
        plan = heroParsePlan(data)
        key = parts[2] + ":" + parts[3]
        if m.heroPlans.Count() > 60 then m.heroPlans = {}
        m.heroPlans[key] = plan
        heroWithPlan(plan)
    else if parts[0] = "heroPlayable"
        plan = m.heroPlan
        if plan = invalid or outcome <> "success"
            heroGateEnded(m.heroGate)
            return
        end if
        src = heroSource(plan, m.baseUrl, data)
        if src = invalid and heroMayConvert(plan, m.heroRowId)
            ' Continue Watching only: just the clip, converted at 720p
            caps = ""
            if m.global.hasField("rkCapsQuery") then caps = m.global.rkCapsQuery
            fireApi("heroConvert:" + m.heroSeq.ToStr(), "get", heroConvertPlayablePath(plan.clip, caps), "")
            return
        end if
        heroStart(plan, src, hmPrimStr(data.mime))
    else if parts[0] = "heroConvert"
        plan = m.heroPlan
        if plan = invalid or outcome <> "success"
            heroGateEnded(m.heroGate)
            return
        end if
        heroStart(plan, heroConvertedSource(plan, m.baseUrl, data), "")
    end if
end sub

sub heroWithPlan(plan as object)
    m.heroPlan = plan
    if heroIsClip(plan.mode)
        caps = ""
        if m.global.hasField("rkCapsQuery") then caps = m.global.rkCapsQuery
        fireApi("heroPlayable:" + m.heroSeq.ToStr(), "get", heroPlayablePath(plan.clip, caps), "")
    else if plan.mode = "trailer"
        heroStart(plan, heroSource(plan, m.baseUrl, invalid), "video/mp4")
    else
        heroGateEnded(m.heroGate)
    end if
end sub

sub heroStart(plan as object, src as dynamic, mime as string)
    v = m.heroVideo
    if src = invalid or v = invalid
        heroGateEnded(m.heroGate)
        return
    end if
    heroGateStarted(m.heroGate)
    m.heroSrc = src
    m.heroShown = false
    m.heroFading = false
    m.heroPosMs = -1&
    content = CreateObject("roSGNode", "ContentNode")
    content.Url = src.url
    fmt = heroStreamFormat(mime)
    if src.isTrailer then fmt = "mp4"
    if src.DoesExist("format") then fmt = src.format
    if fmt <> "" then content.StreamFormat = fmt
    if src.startMs > 0 then content.PlayStart = src.startMs / 1000.0
    anCancel(v, "opacity")
    v.opacity = 0.0
    v.visible = true
    v.content = content
    v.control = "play"
    heroDrawLabel(plan.label)
    if m.heroLabel <> invalid then m.heroLabel.opacity = 0.0
end sub

sub onHeroVideoState()
    v = m.heroVideo
    if v = invalid or m.heroSrc = invalid then return
    st = v.state
    if st = "playing" and not m.heroShown and not m.heroFading
        m.heroShown = true
        anFade(v, 1.0, 450.0)
        if m.heroLabel <> invalid and m.heroLabel.visible then anFade(m.heroLabel, 1.0, 450.0)
    else if st = "error" or st = "finished"
        heroGateEnded(m.heroGate)
        heroStop(true)
    end if
end sub

sub onHeroVideoPos()
    v = m.heroVideo
    src = m.heroSrc
    if v = invalid or src = invalid or m.heroFading then return
    ms = Int(v.position * 1000.0) + 0&
    m.heroPosMs = ms
    ' a library clip ends where the plan says (the resume point,
    ' the credits): never on into what wasn't watched
    if not src.isTrailer and src.endMs > 0 and ms >= src.endMs
        heroGateEnded(m.heroGate)
        heroStop(true)
    end if
end sub

' back to the art: a fade, then the node lets the stream go
sub heroStop(fade as boolean)
    v = m.heroVideo
    if v = invalid then return
    if m.heroSrc = invalid
        if not m.heroFading then v.visible = false
        return
    end if
    m.heroSrc = invalid
    m.heroShown = false
    if m.heroLabel <> invalid then anFade(m.heroLabel, 0.0, 240.0)
    if fade and v.visible and v.opacity > 0.01
        m.heroFading = true
        anFade(v, 0.0, heroFadeMs() * 1.0, "herooff")
    else
        heroStopNow()
    end if
end sub

' at once: Play hands the decoder to the player (one video node at
' a time on a roku), and a rebuilt stage drops its old node
sub heroStopNow()
    m.heroFading = false
    m.heroSrc = invalid
    m.heroShown = false
    v = m.heroVideo
    if v = invalid then return
    anCancel(v, "opacity")
    v.control = "stop"
    v.content = invalid
    v.visible = false
    v.opacity = 0.0
    if m.heroLabel <> invalid
        anCancel(m.heroLabel, "opacity")
        m.heroLabel.opacity = 0.0
        m.heroLabel.visible = false
    end if
end sub

' animlogic's done tag for the fade out
sub heroFadeDone()
    if not m.heroFading then return
    heroStopNow()
end sub

' Play on the remote: only while a clip shows (the key stays the
' player's the rest of the time)
function heroPlayKey() as boolean
    if m.heroPlan = invalid or m.heroPlan.play = invalid or not m.heroShown or m.heroFading then return false
    card = m.heroCard
    if card = invalid then return false
    shown = -1&
    if m.heroSrc <> invalid and not m.heroSrc.isTrailer then shown = m.heroPosMs
    startMs = heroPlayStartMs(m.heroPlan, shown)
    req = heroPlayRequest(m.heroPlan, startMs, card, m.baseUrl)
    if req = invalid then return false
    heroGateLeave(m.heroGate)
    m.heroTimer.control = "stop"
    heroStopNow()
    m.top.playRequest = req
    return true
end function
