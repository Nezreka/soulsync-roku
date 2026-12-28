' linklogic.brs: what a link from Roku asks for. Roku's search and its test bot
' start the channel with a contentId and a mediaType.
'
' a film's id is its number: 12 (movie). a show's too, with the season and the
' episode after it: 12 (series), 12-s2 (season), 12-s2-e5 (episode).

' {kind, id, season, episode, play}, or invalid when it names nothing here: the
' channel just opens then
function lkPlace(args as dynamic) as dynamic
    if args = invalid or rkType(args) <> "roAssociativeArray" then return invalid
    kind = lcase(hmPrimStr(args.mediaType))
    parts = hmPrimStr(args.contentId).Split("-")
    id = lkNumber(parts[0], "")
    if id < 1 then return invalid
    out = { kind: "show", id: id.toStr(), season: -1, episode: 0, play: true }
    if parts.Count() > 1
        out.season = lkNumber(parts[1], "s")
        if out.season < 0 then return invalid
    end if
    if parts.Count() > 2
        out.episode = lkNumber(parts[2], "e")
        if out.episode < 1 then return invalid
    end if
    if kind = "movie" and parts.Count() = 1
        out.kind = "movie"
        return out
    end if
    ' a show goes on where it was left
    if kind = "series" and parts.Count() = 1 then return out
    if kind = "episode" and parts.Count() = 3 then return out
    ' a season is its page, to pick from
    if kind = "season" and parts.Count() = 2
        out.play = false
        return out
    end if
    return invalid
end function

' the number after that letter, -1 when it isn't one
function lkNumber(text as string, before as string) as integer
    if left(text, len(before)) <> before then return -1
    digits = mid(text, len(before) + 1)
    if digits = "" or len(digits) > 9 then return -1
    for i = 1 to len(digits)
        c = mid(digits, i, 1)
        if c < "0" or c > "9" then return -1
    end for
    return val(digits, 10)
end function
