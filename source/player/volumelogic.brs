' volumelogic.brs: how loud this roku plays, in percent of a
' file's own sound (100), from 0 (muted) to 150 like the web
' player.
'
' The Video node can only mute, so every other volume is made
' by the server: the converter's playlist with &gain=NN on it
' (api/player_stream.py; playable says gain_max when it can).
' The picture is copied and only the sound is made, a song
' comes as sound alone. Each volume is a stream of its own, so
' the player waits for the last press before it asks.
'
' One volume is kept for video and one for music (deviceprefs:
' dpVolume). A mute is never kept: it lasts while things play
' on by themselves, and the next pick has its sound again.
'
' The state (volState) belongs to PlayerScreen:
'   kind      "video" or "music"
'   want      what somebody asked for, 0 is muted
'   kept      the last volume above 0 that was settled on
'   loaded    the volume of the stream in the node
'   most      how loud this server goes, 0 when it can't
'   known     the address is in (most means something)
'   failed    the server couldn't make this one: only mute
'   only      on the converter for its sound, the file would play
'   hush      up from 0: silent until it comes at that volume
'   busy      a stream at another volume is starting, at atMs
'   triedMs   when a fresh address was asked for after an error
'   dueMs     when the last press has settled, 0 for none

function volState() as object
    return { kind: "", want: 100, kept: 100, loaded: 100, most: 0, known: false, failed: false, only: false, hush: false, busy: false, atMs: 0&, triedMs: 0&, dueMs: 0& }
end function

' another item: what belonged to the one before is over. a mute
' stays, and so does the volume of its kind
sub volNewItem(v as object)
    v.loaded = 100
    v.most = 0
    v.known = false
    v.failed = false
    v.only = false
    v.hush = false
    v.busy = false
    v.atMs = 0&
    v.triedMs = 0&
    v.dueMs = 0&
end sub

' louder and quieter, or only silent?
function volCan(v as object) as boolean
    return v.most > 0 and not v.failed
end function

' what the row shows is what's heard: a stream that can only be
' muted plays at 100 whatever volume is kept
function volShown(v as object) as integer
    if v.want = 0 then return 0
    if volCan(v) or not v.known then return v.want
    return 100
end function

' one press further, in steps of 5. a stream that can only be
' muted has two stops
function volNext(v as object, dir as integer) as integer
    if not v.known then return v.want
    if not volCan(v)
        if dir < 0 then return 0
        if v.want = 0 then return v.kept
        return v.want
    end if
    if dir > 0
        n = (v.want \ 5) * 5 + 5
    else
        n = ((v.want + 4) \ 5) * 5 - 5
    end if
    if n > v.most then n = v.most
    if n < 0 then n = 0
    return n
end function

' the volume the stream has to be made at. muted, the one it
' comes back at is loaded, so the sound returns at once
function volGain(v as object) as integer
    if not volCan(v) then return 100
    g = v.want
    if g = 0 then g = v.kept
    if g > v.most then g = v.most
    return g
end function

' what plays isn't at the volume asked for yet
function volWaiting(v as object) as boolean
    if v.busy then return true
    return volCan(v) and v.want > 0 and volGain(v) <> v.loaded
end function

' silent at 0, and on the way up from there until the stream at
' the new volume plays
function volSilent(v as object) as boolean
    if v.hush and not volWaiting(v) then v.hush = false
    return v.want = 0 or v.hush
end function

' the converter's address at a volume: 100 is no pick at all
function volUrl(url as string, gain as integer) as string
    if gain = 100 then return pbStripUrlArg(url, "gain")
    return pbWithUrlArg(url, "gain", iplIntStr(gain))
end function

' an error on a stream made for its volume: a fresh address
' first, and a second one within a minute means it can't be made
function volGivesUp(v as object, nowMs as longinteger) as boolean
    return v.triedMs > 0& and nowMs - v.triedMs < 60000&
end function

function volLabel(percent as integer) as string
    if percent <= 0 then return "Muted"
    return iplIntStr(percent) + "%"
end function

' the small line under the slider
function volNote(v as object, item as object, playing as boolean) as string
    if v.want = 0 then return "Muted. OK brings the sound back."
    if not v.known then return "One moment…"
    if volWaiting(v)
        if playing then return "One moment…"
        return "It changes when you play on."
    end if
    if not volCan(v) then return volMuteOnly(v, item)
    if v.want < 100 then return "Quieter than the original. OK mutes."
    if v.want > 100 then return "Louder than the original. OK mutes."
    return "100% is the original sound. OK mutes."
end function

function volMuteOnly(v as object, item as object) as string
    if v.failed then return "This one can only be muted. OK mutes."
    kind = ""
    if item <> invalid then kind = item.itemType
    if kind = "live_tv" then return "Live TV can only be muted. OK mutes."
    if kind = "podcast_episode" then return "Podcasts can only be muted. OK mutes."
    if kind = "game_watch" then return "Games can only be muted. OK mutes."
    if kind = "" or kind = "trailer" or item.missing then return "This one can only be muted. OK mutes."
    ' something of the library, and the server says nothing of a volume
    return "To change the volume, update your server."
end function

' what the player says while the row isn't open: nothing at 100
function volChip(v as object) as string
    if v.want = 0 then return "Muted"
    if v.loaded <> 100 then return "Volume " + iplIntStr(v.loaded) + "%"
    return ""
end function

' music that plays on in the small bar without a sound: the bar
' is all there is to see then, so it says why nothing is heard
function volParked(v as object, subtitle as string) as string
    if v.want <> 0 then return subtitle
    if subtitle = "" then return "Muted"
    return "Muted  ·  " + subtitle
end function

' the badges over a picture at a volume. what they say of the
' file's sound isn't what's heard then, and "Direct" was only
' true of the picture
function volBadges(badges as object, v as object) as object
    chip = volChip(v)
    if chip = "" then return badges
    out = []
    for each b in badges
        stays = true
        if v.loaded <> 100
            if b.sound <> invalid then stays = false
            if v.only and b.tone = "direct" then stays = false
        end if
        if stays then out.Push(b)
    end for
    out.Push({ text: chip, tone: "converted" })
    return out
end function
