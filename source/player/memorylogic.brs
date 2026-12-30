' memorylogic.brs: what goes first when roku says the memory runs full.

' roku speaks up at 80, 85, 90 and 95 percent, on the way up and on the
' way down. before: what it said last
function mlStep(percent as integer, before as dynamic) as object
    last = 0
    if before <> invalid then last = before
    out = { pages: false, catalog: false }
    if percent < 80 or percent < last then return out
    ' pages nobody looks at cost a second when they're opened again
    out.pages = true
    ' the films and shows cost a whole download
    out.catalog = percent >= 90
    return out
end function

' the older word for it, "low" and "critical", as a percentage
function mlPercentOf(level as dynamic) as integer
    if level = invalid then return 0
    if level = "low" then return 80
    if level = "critical" then return 95
    return 0
end function
