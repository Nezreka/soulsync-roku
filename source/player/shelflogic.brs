' shelflogic.brs: the order your playlists stand in. the server keeps two
' places per person: among the pinned ones for a pinned playlist, among the
' ones you moved for the rest. one you never moved (a new one) has none and
' comes right after the pinned ones. Liked Songs always leads.
'
' pure code, tests/test_shelf.brs runs it. the parse is muParsePlaylist's.

' filled by its own rules, so it's yours though the server lists it apart
function poIsMine(p as object) as boolean
    return p.kind <> "mirrored" or p.smart
end function

' what one can trade places with: pinned among pinned, the rest among the rest
function poGroup(p as object) as string
    if p.liked then return "leads"
    if p.pinned then return "pinned"
    return "rest"
end function

' the list as it stands: Liked Songs, the pinned ones, then the rest in your
' order when you ever made one, or as they came
function poArranged(list as object) as object
    own = false
    for each p in list
        if poGroup(p) = "rest" and p.position >= 0 then own = true
    end for
    out = []
    for each p in list
        if poGroup(p) = "leads" then out.Push(p)
    end for
    for each p in poByPlace(list, "pinned", true)
        out.Push(p)
    end for
    for each p in poByPlace(list, "rest", own)
        out.Push(p)
    end for
    return out
end function

function poByPlace(list as object, group as string, sorted as boolean) as object
    rows = []
    for i = 0 to list.Count() - 1
        p = list[i]
        if poGroup(p) = group
            k = i
            ' its place, then the way they came. no place yet is before the first
            if sorted then k = (p.position + 1) * 100000& + i
            rows.Push({ k: k, p: p })
        end if
    end for
    if sorted then rows.SortBy("k")
    out = []
    for each r in rows
        out.Push(r.p)
    end for
    return out
end function

' {yours, mirrored, all}: the page's two lists and both in one, what's pinned
' first in all three
function poShelves(playlists as object) as object
    yours = []
    mirrored = []
    for each p in playlists
        if poIsMine(p) then yours.Push(p) else mirrored.Push(p)
    end for
    yours = poArranged(yours)
    mirrored = poArranged(mirrored)
    all = []
    for each group in ["leads", "pinned", "rest"]
        both = []
        for each p in yours
            if poGroup(p) = group then both.Push(p)
        end for
        for each p in mirrored
            if poGroup(p) = group then both.Push(p)
        end for
        ' the pins count through both lists
        if group = "pinned" then both = poByPlace(both, "pinned", true)
        for each p in both
            all.Push(p)
        end for
    end for
    return { yours: yours, mirrored: mirrored, all: all }
end function

' the list a playlist stands in
function poListOf(shelves as object, idStr as string) as object
    for each p in shelves.yours
        if p.idStr = idStr then return shelves.yours
    end for
    return shelves.mirrored
end function

function poFind(list as object, idStr as string) as dynamic
    for each p in list
        if p.idStr = idStr then return p
    end for
    return invalid
end function

' the ids of its group in their new order, one place earlier (-1) or later
' (1). invalid at the edge
function poStepped(shown as object, idStr as string, dir as integer) as dynamic
    row = poFind(shown, idStr)
    if row = invalid or row.liked then return invalid
    ids = []
    at = -1
    for each p in shown
        if poGroup(p) = poGroup(row)
            if p.idStr = idStr then at = ids.Count()
            ids.Push(p.idStr)
        end if
    end for
    other = at + dir
    if other < 0 or other >= ids.Count() then return invalid
    ids[at] = ids[other]
    ids[other] = idStr
    return ids
end function

' as the server will send them once that order is saved
sub poPlace(playlists as object, ids as object)
    at = {}
    for i = 0 to ids.Count() - 1
        at[ids[i]] = i
    end for
    for each p in playlists
        if at.DoesExist(p.idStr) then p.position = at[p.idStr]
    end for
end sub

' a new pin goes after the ones there are. an unpinned one keeps no place
' until the server says so
sub poPin(playlists as object, idStr as string, pinned as boolean)
    last = -1
    for each p in playlists
        if p.pinned and p.position > last then last = p.position
    end for
    for each p in playlists
        if p.idStr = idStr
            p.pinned = pinned
            p.position = -1
            if pinned then p.position = last + 1
        end if
    end for
end sub

function poPinPath(idStr as string) as string
    return "/api/player/playlists/" + idStr + "/pin"
end function

function poPinBody(pinned as boolean) as string
    if pinned then return "{""pinned"":true}"
    return "{""pinned"":false}"
end function

function poOrderBody(ids as object) as string
    return "{""ids"":[" + hmJoinParts(ids, ",") + "]}"
end function

function poPinRow(pinned as boolean) as object
    if pinned then return rdRow("unpin", "Unpin", "", "close")
    return rdRow("pin", "Pin to the top", "", "vertical_align_top")
end function

' its rows in a playlist's menu, shown being the list it stands in. none for
' Liked Songs, or on a server that has no pins
function poMenuRows(p as object, shown as object) as object
    rows = []
    if p.liked or not p.canPin then return rows
    rows.Push(poPinRow(p.pinned))
    if poStepped(shown, p.idStr, -1) <> invalid then rows.Push(rdRow("earlier", "Move earlier", "", "keyboard_arrow_left"))
    if poStepped(shown, p.idStr, 1) <> invalid then rows.Push(rdRow("later", "Move later", "", "keyboard_arrow_right"))
    return rows
end function

' the words when it's done and when it isn't
function poPinWords(name as string, pinned as boolean, ok as boolean) as string
    if ok and pinned then return name + " is pinned to the top"
    if ok then return name + " is unpinned"
    if pinned then return "Couldn't pin " + name + ". Try again."
    return "Couldn't unpin " + name + ". Try again."
end function
