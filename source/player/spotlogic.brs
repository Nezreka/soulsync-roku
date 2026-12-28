' spotlogic.brs: where a song is between two answers of the player, and how
' loud it is there. for whatever moves with the music.

' how loud it is at a spot, between the middles of the two stretches
' around it. -1 when nobody knows
function pbVizLevelAt(levels as dynamic, posMs as longinteger, durMs as longinteger) as float
    if levels = invalid or durMs <= 0& then return -1.0
    n = levels.Count()
    if n = 0 then return -1.0
    at = (posMs * 1.0 / durMs) * n - 0.5
    if at <= 0.0 then return levels[0]
    if at >= n - 1 then return levels[n - 1]
    i = int(at)
    return levels[i] + (levels[i + 1] - levels[i]) * (at - i)
end function

' where the song is now. the node says it twice a second, the picture
' moves ten times: between two answers the clock goes on, at most a
' second. seen is { posMs, atMs }, the last answer and when it came
function pbVizPos(seen as object, posMs as longinteger, nowMs as longinteger) as longinteger
    if posMs <> seen.posMs
        seen.posMs = posMs
        seen.atMs = nowMs
    end if
    gone = nowMs - seen.atMs
    if gone < 0& then gone = 0&
    if gone > 1000& then gone = 1000&
    return posMs + gone
end function
