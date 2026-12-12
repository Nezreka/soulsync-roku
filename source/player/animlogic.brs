' animlogic.brs — the port's motion engine (docs/motion-study.md).
'
' Android's TV app animates with Compose tweens; every spec the
' study extracted is a tween, most on Compose's default easing
' (FastOutSlowIn, cubic-bezier 0.4 / 0.0 / 0.2 / 1.0). This file
' carries the pure math (harness-tested: the easing curve, the
' lerp, tween and keyframe evaluation) plus a small per-component
' tween driver. A component that animates:
'   - includes this file in its XML script set,
'   - calls anInit() from init() (it finds a declared
'     <Timer id="anTimer" ... /> or creates one in code,
'     the MainScene timer pattern),
'   - observes the timer with its own handler:
'       m.anTimer.observeField("fire", "anTimerFired")
'     where anTimerFired() calls anStep() and feeds the returned
'     finished tags to the component's own anHandleDone(tag).
'
' Driver rules (the study's safety contract):
'   - a tween always lands EXACTLY on its end value;
'   - starting a tween on a node+field replaces the running one,
'     taking off from the node's current value, so interruptions
'     retarget instead of stranding a surface mid-flight;
'   - focus is never gated on a tween — surfaces are visible and
'     focusable from the first frame of their entrance;
'   - a tween whose node has gone away is dropped silently.

' ------------------------------------------------------------ pure math

function anClamp01(x as float) as float
    if x < 0.0 then return 0.0
    if x > 1.0 then return 1.0
    return x
end function

' One axis of a cubic bezier with fixed endpoints (0,0) and (1,1).
function anBezierAxis(u as float, c1 as float, c2 as float) as float
    v = 1.0 - u
    return 3.0 * v * v * u * c1 + 3.0 * v * u * u * c2 + u * u * u
end function

' The y of a cubic-bezier easing curve at x: solve x(u) = x by
' Newton steps with a bisection bracket, then read y(u).
function anBezierY(x as float, x1 as float, y1 as float, x2 as float, y2 as float) as float
    if x <= 0.0 then return 0.0
    if x >= 1.0 then return 1.0
    lo = 0.0
    hi = 1.0
    u = x
    for i = 0 to 11
        xu = anBezierAxis(u, x1, x2)
        if xu < x then lo = u else hi = u
        ' the x derivative of the axis polynomial
        v = 1.0 - u
        d = 3.0 * v * v * x1 + 6.0 * v * u * (x2 - x1) + 3.0 * u * u * (1.0 - x2)
        if d > 0.0001
            nu = u - (xu - x) / d
            if nu > lo and nu < hi
                u = nu
            else
                u = (lo + hi) / 2.0
            end if
        else
            u = (lo + hi) / 2.0
        end if
    end for
    return anBezierAxis(u, y1, y2)
end function

' Compose's FastOutSlowInEasing — the default easing of every
' tween() that names none, and of the ones that name it.
function anEaseFastOutSlowIn(t as float) as float
    return anBezierY(anClamp01(t), 0.4, 0.0, 0.2, 1.0)
end function

function anEaseLinear(t as float) as float
    return anClamp01(t)
end function

function anEase(ease as string, t as float) as float
    if ease = "linear" then return anEaseLinear(t)
    return anEaseFastOutSlowIn(t)
end function

function anLerpF(a as float, b as float, f as float) as float
    return a + (b - a) * f
end function

' A tween value at an eased fraction: floats lerp directly,
' [x, y] pairs component-wise (translation / scale). A
' shape mismatch (pair on one side, scalar on the other)
' cannot lerp; it evaluates straight to `to` rather than
' indexing into a scalar.
function anValueAt(fromV as dynamic, toV as dynamic, f as float) as dynamic
    if type(fromV) = "roArray"
        if type(toV) <> "roArray" then return toV
        return [anLerpF(fromV[0], toV[0], f), anLerpF(fromV[1], toV[1], f)]
    end if
    if type(toV) = "roArray" then return toV
    return anLerpF(fromV, toV, f)
end function

' Evaluate a tween record { from, to, dur, delay, ease } at an
' elapsed-ms reading (delay already subtracted by the caller is
' NOT assumed: elapsed is measured from the tween's start, and
' the delay is part of the record). Returns { done, value } —
' at and past the end the value is the record's `to` EXACTLY.
function anTweenEval(tw as object, elapsedMs as float) as object
    t = elapsedMs - tw.delay
    if t < 0.0 then return { done: false, value: tw.from }
    if tw.dur <= 0.0 or t >= tw.dur then return { done: true, value: tw.to }
    f = anEase(tw.ease, t / tw.dur)
    return { done: false, value: anValueAt(tw.from, tw.to, f) }
end function

' Evaluate a keyframe record { keys: [v0, v1, ...], segMs,
' ease } — each step from keys[i] to keys[i+1] takes segMs with
' the record's easing, the way Android's PIN shake steps an
' Animatable through its offsets one tween(55) at a time.
' Returns { done, value }; the last key is the resting value.
function anKeysEval(tw as object, elapsedMs as float) as object
    keys = tw.keys
    last = keys.Count() - 1
    if last < 1 then return { done: true, value: keys[0] }
    t = elapsedMs - tw.delay
    if t < 0.0 then return { done: false, value: keys[0] }
    ' a non-positive step cannot be divided by: the flight
    ' is instant, landing on the last key
    if tw.segMs <= 0.0 then return { done: true, value: keys[last] }
    total = tw.segMs * last
    if t >= total then return { done: true, value: keys[last] }
    seg = int(t / tw.segMs)
    if seg > last - 1 then seg = last - 1
    f = anEase(tw.ease, (t - seg * tw.segMs) / tw.segMs)
    return { done: false, value: anValueAt(keys[seg], keys[seg + 1], f) }
end function

' ------------------------------------------------------------ the driver

sub anInit()
    m.anTweens = []
    m.anClock = CreateObject("roTimespan")
    m.anTimer = m.top.findNode("anTimer")
    if m.anTimer = invalid
        m.anTimer = CreateObject("roSGNode", "Timer")
        m.anTimer.id = "anTimer"
        m.anTimer.duration = 0.016
        m.anTimer.repeat = true
        m.anTimer.control = "stop"
        m.top.appendChild(m.anTimer)
    end if
end sub

function anNowMs() as float
    if m.anClock = invalid then m.anClock = CreateObject("roTimespan")
    return m.anClock.TotalMilliseconds()
end function

' Drop every tween writing to this node+field (a surface that
' snaps a value itself cancels the flight first).
sub anCancel(node as object, field as string)
    if m.anTweens = invalid then return
    kept = []
    for each tw in m.anTweens
        if not (tw.node.isSameNode(node) and tw.field = field) then kept.Push(tw)
    end for
    m.anTweens = kept
end sub

' Snap a field to a value now, cancelling its tween.
sub anSnap(node as object, field as string, value as dynamic)
    if node = invalid then return
    anCancel(node, field)
    node.setField(field, value)
end sub

' Queue a tween. Record fields: node, field, mode ("tween" or
' "keys"), from (optional — defaults to the node's current
' value), to (tween mode), keys + segMs (keys mode), dur,
' delay (ms, default 0), ease ("fosi" default, or "linear"),
' tag (reported back by anStep when the tween completes).
sub anAdd(tw as object)
    if tw.node = invalid then return
    if m.anTweens = invalid then anInit()
    anCancel(tw.node, tw.field)
    if not tw.DoesExist("from") or tw.from = invalid
        tw.from = tw.node.getField(tw.field)
    end if
    if not tw.DoesExist("delay") then tw.delay = 0.0
    if not tw.DoesExist("ease") then tw.ease = "fosi"
    if not tw.DoesExist("tag") then tw.tag = ""
    if not tw.DoesExist("mode") then tw.mode = "tween"
    if tw.mode = "tween" and tw.dur > 0.0
        ' already there: land exactly, no flight
        if type(tw.from) <> "roArray" and type(tw.to) <> "roArray"
            if tw.from = tw.to
                tw.node.setField(tw.field, tw.to)
                return
            end if
        else if type(tw.from) = "roArray" and type(tw.to) = "roArray"
            if tw.from[0] = tw.to[0] and tw.from[1] = tw.to[1]
                tw.node.setField(tw.field, tw.to)
                return
            end if
        end if
    end if
    tw.startAt = anNowMs()
    m.anTweens.Push(tw)
    if m.anTimer <> invalid and m.anTimer.control <> "start" then m.anTimer.control = "start"
end sub

' One timer tick: advance every tween, write its value, and
' collect the tags of the ones that finished. The timer stops
' itself when nothing is left flying.
function anStep() as object
    finished = []
    if m.anTweens = invalid or m.anTweens.Count() = 0
        if m.anTimer <> invalid and m.anTimer.control <> "stop" then m.anTimer.control = "stop"
        return finished
    end if
    now = anNowMs()
    kept = []
    for each tw in m.anTweens
        node = tw.node
        if node = invalid
            ' the surface went away mid-flight: drop the tween
        else
            elapsed = now - tw.startAt
            if tw.mode = "keys"
                ev = anKeysEval(tw, elapsed)
            else
                ev = anTweenEval(tw, elapsed)
            end if
            node.setField(tw.field, ev.value)
            if ev.done
                if tw.tag <> "" then finished.Push(tw.tag)
            else
                kept.Push(tw)
            end if
        end if
    end for
    m.anTweens = kept
    if m.anTweens.Count() = 0 and m.anTimer <> invalid and m.anTimer.control <> "stop" then m.anTimer.control = "stop"
    return finished
end function

' ------------------------------------------------------------ conveniences

' Fade a node's opacity to a target over durMs.
sub anFade(node as object, toOp as float, durMs as float, tag = "" as string)
    anAdd({ node: node, field: "opacity", from: node.opacity, to: toOp, dur: durMs, delay: 0.0, ease: "fosi", tag: tag, mode: "tween" })
end sub

' Scale a node uniformly to s over durMs (focus motion).
' The current scale is normalized first: SceneGraph lets a
' scalar be assigned to scale (some port code does), and a
' scalar current value must not reach the pair lerp.
sub anScaleTo(node as object, s as float, durMs as float)
    cur = node.scale
    if type(cur) <> "roArray" then cur = [cur, cur]
    anAdd({ node: node, field: "scale", from: cur, to: [s, s], dur: durMs, delay: 0.0, ease: "fosi", tag: "", mode: "tween" })
end sub

' Slide a node horizontally to toX (its current y is kept).
sub anSlideX(node as object, toX as float, durMs as float, tag = "" as string)
    cur = node.translation
    anAdd({ node: node, field: "translation", from: cur, to: [toX, cur[1]], dur: durMs, delay: 0.0, ease: "fosi", tag: tag, mode: "tween" })
end sub

' Slide a node vertically to toY (its current x is kept).
sub anSlideY(node as object, toY as float, durMs as float, tag = "" as string)
    cur = node.translation
    anAdd({ node: node, field: "translation", from: cur, to: [cur[0], toY], dur: durMs, delay: 0.0, ease: "fosi", tag: tag, mode: "tween" })
end sub
