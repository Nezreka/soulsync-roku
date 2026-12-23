' tastelogic.brs: "Don't learn my taste from this" on a song, an artist, a
' playlist or a mix. its plays go on counting in history, they just don't
' shape what's recommended. the server keeps the list (GET, POST and DELETE
' /api/discover/left-out); where it won't hand it to this device or this
' profile, nothing is offered.
'
' pure code, tests/test_taste.brs runs it.

function taPath() as string
    return "/api/discover/left-out"
end function

' a music sheet's spec as the server's {kind, name, artist, key}, invalid for
' what can't be left out (an album)
function taThing(spec as object) as dynamic
    name = hmTrim(hmPrimStr(spec.title))
    if name = "" then return invalid
    out = { kind: spec.kind, name: name, artist: "", key: "" }
    if spec.kind = "artist" then return out
    if spec.kind = "song"
        out.kind = "track"
        out.artist = hmTrim(hmPrimStr(spec.subtitle))
        if out.artist = "" then return invalid
        return out
    end if
    if (spec.kind = "playlist" or spec.kind = "mix") and spec.id <> ""
        out.key = spec.id
        return out
    end if
    return invalid
end function

' the list, invalid when the answer isn't one: then nothing is offered
function taParse(outcome as string, data as dynamic) as dynamic
    if outcome <> "success" or data = invalid or rkType(data) <> "roAssociativeArray" then return invalid
    if rkType(data.items) <> "roArray" then return invalid
    out = []
    for each raw in data.items
        if rkType(raw) = "roAssociativeArray"
            id = hmIntOrInvalid(raw.id)
            if id <> invalid then out.Push({ id: id, kind: hmPrimStr(raw.kind), key: hmPrimStr(raw.key), name: hmPrimStr(raw.name), artist: hmStrOrNull(raw.artist) })
        end if
    end for
    return out
end function

' this one on that list, or invalid
function taFind(items as object, thing as object) as dynamic
    for each it in items
        if it.kind = thing.kind
            if thing.kind = "playlist" and it.key = thing.key then return it
            if thing.kind = "mix" and taMixKey(it.key) = taMixKey(thing.key) then return it
            if thing.kind = "artist" and taFold(it.name) = taFold(thing.name) then return it
            if thing.kind = "track" and taFold(it.name) = taFold(thing.name) and taFold(it.artist) = taFold(thing.artist) then return it
        end if
    end for
    return invalid
end function

function taFold(s as string) as string
    return lcase(hmTrim(s))
end function

' a mix's key is written with dashes here and with underscores there
function taMixKey(key as string) as string
    out = ""
    s = taFold(key)
    for i = 1 to len(s)
        c = mid(s, i, 1)
        if c = "_" then c = "-"
        out = out + c
    end for
    return out
end function

function taRow(isOut as boolean) as object
    if isOut then return rdRow("letin", "Learn my taste from this again", "It's kept out of your recommendations now", "visibility")
    return rdRow("keepout", "Don't learn my taste from this", "Its plays stay in your history", "visibility_off_outlined")
end function

function taBody(thing as object) as string
    q = chr(34)
    out = "{" + q + "kind" + q + ":" + vxEscapeJsonString(thing.kind) + "," + q + "name" + q + ":" + vxEscapeJsonString(thing.name)
    if thing.artist <> "" then out = out + "," + q + "artist" + q + ":" + vxEscapeJsonString(thing.artist)
    if thing.key <> "" then out = out + "," + q + "key" + q + ":" + vxEscapeJsonString(thing.key)
    return out + "}"
end function

' the words when it's done and when it isn't
function taWords(name as string, isOut as boolean, ok as boolean, plays as integer) as string
    if not ok then return "Couldn't save that. Try again in a moment."
    if not isOut then return name + " shapes your recommendations again"
    out = name + " won't shape your recommendations"
    if plays = 1 then return out + ". Its 1 play stays in your history"
    if plays > 1 then return out + ". Its " + iplIntStr(plays) + " plays stay in your history"
    return out
end function
