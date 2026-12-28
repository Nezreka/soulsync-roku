' minilogic.brs — the mini player session's pure logic.
'
' Android's TV shell keeps playback alive under browsing
' (PlaybackCoordinator, app/src/main/java/com/soulsync/tv/
' PlaybackCoordinator.kt): Back on the audio sheet dismisses the
' sheet only, and the shell draws TvTopRightMiniPlayer (PlayerShell
' .kt:2828) over browse pages; a minimized video parks as
' TvMiniVideo (MiniVideoPlayers.kt:160). The port keeps the same
' split: PlayerScreen stays the playback engine, the shell hosts
' the parked player and draws the audio bar, and everything
' computable about the bar / the picture-in-picture card lives
' here as pure functions so the harness can pin it.
'
' Sizes are the port's 2x dp (1920x1080 frame).

' PlaybackCoordinator.clock() (:2807): "M:SS", hours folded into
' the minutes, negatives clamped to zero.
function mnClockText(ms as longinteger) as string
    if ms < 0& then ms = 0&
    totalSec = ms \ 1000&
    mins = totalSec \ 60&
    secs = totalSec mod 60&
    secText = secs.ToStr()
    if secs < 10 then secText = "0" + secText
    return mins.ToStr() + ":" + secText
end function

' The progress fraction both mini surfaces draw (Android clamps
' position/duration into 0..1 in both cards).
function mnFraction(posMs as longinteger, durMs as longinteger) as float
    if durMs <= 0& then return 0.0
    if posMs <= 0& then return 0.0
    f = posMs / (durMs + 0.0)
    if f > 1.0 then return 1.0
    return f
end function

' The mini bar's second line (TvTopRightMiniPlayer :2909): the
' item's subtitle and, when the duration is known, the
' "pos / dur" clock, joined with "  ·  " — Android joins a list of
' the non-blank parts, so a missing subtitle leaves the clock
' alone and a missing duration leaves the subtitle alone.
function mnSubLine(subtitle as string, posMs as longinteger, durMs as longinteger) as string
    parts = []
    if subtitle <> "" then parts.Push(subtitle)
    if durMs > 0& then parts.Push(mnClockText(posMs) + " / " + mnClockText(durMs))
    return vxJoin(parts, "  ·  ")
end function

' TvTopRightMiniPlayer's card (:2864): 280 dp wide at rest, 396 dp
' when focus is within (it tweens 180 ms; the port snaps between
' the end states with the right edge pinned — see MainScene's
' paintMiniBar).
function mnBarWidth(focusedWithin as boolean) as integer
    if focusedWithin then return 792
    return 560
end function

' The card's height (52 dp) and the placements: Android puts the
' card in the shell's floating top header (top 14 dp, end 14 dp)
' on standard pages and in each spotlight page's own top-right HUD
' row (Home: top 16 dp, end 24 dp). The port draws one shell bar:
' Home keeps Android's HUD-row placement (right edge 1872, top 32);
' every other page reserves the shared top-right clock pill's
' strip (the port's pages draw their clock pill ending at 1872,
' ~210 wide), so the bar ends at 1668, top 32.
function mnBarHeight() as integer
    return 104
end function

function mnBarRight(isHome as boolean) as integer
    if isHome then return 1872
    return 1668
end function

function mnBarTop(isHome as boolean) as integer
    if isHome then return 32
    return 32
end function

function mnBarX(focusedWithin as boolean, isHome as boolean) as integer
    return mnBarRight(isHome) - mnBarWidth(focusedWithin)
end function

' The bar's focus stops, left to right. At rest only the cover and
' the play/pause button show (and take focus); focus within the
' card reveals Next and Stop (Android :2931 composes them only
' when focusedWithin), so the expanded walk is all four, in the
' order they stand: Right went from the title over to pause at the
' far end, and back from there to Next.
function mnBarStops(focusedWithin as boolean) as object
    if focusedWithin then return ["cover", "stop", "next", "toggle"]
    return ["cover", "toggle"]
end function

' TvMiniVideo's frame (MiniVideoPlayers.kt:186): 256x144 dp at
' top 92 dp, end 36 dp of the 960x540 dp frame.
function mnPipRect() as object
    return { x: 1336, y: 184, w: 512, h: 288 }
end function

' The session snapshot the player publishes for the shell
' (PlayerScreen.sessionInfo): the coordinator fields the mini
' surfaces read (activeItem's title / subtitle / artwork, the
' playing flag, position and duration). item is the player's
' normalized playable (playerlogic) or invalid when no session
' exists; itemKey is the identity the shell's change gate and the
' Home reserve key on (type + id + part, the same identity
' pbPresenceKey uses for an item).
function mnSessionInfo(item as dynamic, playing as boolean, posMs as longinteger, durMs as longinteger) as object
    if item = invalid then return { active: false }
    return {
        active: true,
        isVideo: item.isVideo,
        title: item.title,
        subtitle: item.subtitle,
        artwork: item.artwork,
        playing: playing,
        posMs: posMs,
        durMs: durMs,
        itemKey: item.itemType + ":" + item.itemId + ":" + item.part.ToStr(),
        ' songs can be added to what plays (the pages' "Play next")
        music: item.itemType = "track" and hmPrimStr(item.partyId) = ""
    }
end function

' The change gate for publishing: item identity, the playing flag
' and whole-second position / duration — the bar repaints at most
' once a second while parked, never per tick.
function mnSessionKey(info as object) as string
    if info = invalid or not info.active then return ""
    return info.itemKey + "|" + info.playing.ToStr() + "|" + (info.posMs \ 1000&).ToStr() + "|" + (info.durMs \ 1000&).ToStr()
end function
