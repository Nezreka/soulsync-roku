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
' A song's equalizer and its even loudness come the same way:
' &eq=6,4,0,0,0 (dB for 60, 230, 910, 3600 and 14000 Hz) and
' &level=1 on the same address, from a server whose playable
' answer has eq_bands and levels. With nothing asked for the
' file plays as it is.
'
' And a film's sound: &even=on or night holds loud scenes down
' and brings quiet ones up, &voices=1 lifts speech, and &level=1
' plays films as loud as each other (the profile's Level video
' loudness), from a server that answers film_sound.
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
'   eq        the curve somebody asked for (volEq), "" for none
'   level     songs at an even loudness
'   bands     this server makes a curve for this one
'   levels    and an even loudness
'   even      films evened out: "on", "night" or ""
'   voices    and their voices brought up
'   filmLevel films as loud as each other
'   films     this server does that for this one
'   speakers  how many the film's sound has, 0 when nobody knows
'   measured  the server knows how loud it is
'   receiver  somebody else decodes this roku's Dolby
'   made      how the sound of the stream in the node was made (volSound)

function volState() as object
    return { kind: "", want: 100, kept: 100, loaded: 100, most: 0, known: false, failed: false, only: false, hush: false, busy: false, atMs: 0&, triedMs: 0&, dueMs: 0&, eq: "", level: false, bands: false, levels: false, even: "", voices: false, filmLevel: false, films: false, speakers: 0, measured: false, receiver: false, made: "" }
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
    v.bands = false
    v.levels = false
    v.films = false
    v.speakers = 0
    v.measured = false
    v.made = ""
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

' the equalizer kept on this roku as the converter reads it, "" when
' it's off or flat
function volEq(prefs as object) as string
    if not prefs.eq_enabled then return ""
    out = ""
    some = false
    for each part in pbEqFormatCustom(pbEqGainsFor(prefs.eq_preset, prefs.eq_custom)).Split(",")
        if right(part, 2) = ".0" then part = left(part, len(part) - 2)
        if part <> "0" then some = true
        if out <> "" then out = out + ","
        out = out + part
    end for
    if not some then return ""
    return out
end function

' how a song or a film has to be made, as the converter's own args:
' nothing this server can't, and "" for one as it is
function volSound(v as object) as string
    if v.failed then return ""
    if v.kind = "video" then return volFilmSound(v)
    out = ""
    if v.bands and v.eq <> "" then out = "eq=" + v.eq
    if v.levels and v.level
        if out <> "" then out = out + "&"
        out = out + "level=1"
    end if
    return out
end function

function volFilmSound(v as object) as string
    if not v.films then return ""
    out = ""
    if v.even <> "" then out = "even=" + v.even
    if v.voices
        if out <> "" then out = out + "&"
        out = out + "voices=1"
    end if
    ' evened out it's brought to one level anyway. and that alone is
    ' no reason to take a receiver its surround sound
    if v.even <> "" or not v.filmLevel or not v.measured then return out
    if out <> "" then return out + "&level=1"
    if v.receiver and v.speakers <> 1 and v.speakers <> 2 then return ""
    return "level=1"
end function

' the file itself won't do: the converter makes the sound
function volAside(v as object) as boolean
    return volGain(v) <> 100 or volSound(v) <> ""
end function

' what's in the node was made for its volume or its sound
function volMade(v as object) as boolean
    return v.loaded <> 100 or v.made <> ""
end function

' what plays isn't what's asked for. muted, nobody hears the difference
function volOff(v as object) as boolean
    if v.want = 0 then return false
    if volCan(v) and volGain(v) <> v.loaded then return true
    return volSound(v) <> v.made
end function

' what plays isn't at the volume asked for yet
function volWaiting(v as object) as boolean
    if v.busy then return true
    return volOff(v)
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

' the converter's address for all that's asked for
function volStreamUrl(url as string, v as object) as string
    for each arg in ["eq", "level", "even", "voices"]
        url = pbStripUrlArg(url, arg)
    end for
    out = volUrl(url, volGain(v))
    sound = volSound(v)
    if sound = "" then return out
    if instr(1, out, "?") > 0 then return out + "&" + sound
    return out + "?" + sound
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
    if v.made <> "" and v.kind = "video" then return "100% is the film's own volume. OK mutes."
    if v.made <> "" then return "100% is the song's own volume. OK mutes."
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

' the line under the equalizer's name
function volSoundNote(v as object, item as object, playing as boolean) as string
    line = "Changes how music sounds on this device."
    if item = invalid then return line
    if item.itemType <> "track" or item.missing then return "Only songs in your library can be changed."
    if not v.known then return line
    if not v.bands and not v.levels then return "To use it, update your server."
    if v.failed then return "This song's sound can't be changed. It plays as it is."
    if volWaiting(v)
        if playing then return "One moment…"
        return "It changes when you play on."
    end if
    return line
end function

' what the player says of the sound that's heard
function volSoundChips(v as object, prefs as object) as object
    out = []
    if instr(1, v.made, "eq=") > 0 and prefs.eq_enabled then out.Push(pbEqLabel(prefs))
    if instr(1, v.made, "level=1") > 0 then out.Push("Even loudness")
    return out
end function

' the menu row's second line
function volSoundMenu(prefs as object) as string
    if prefs.eq_enabled and prefs.even_loudness then return "On · Even loudness"
    if prefs.eq_enabled then return "On"
    if prefs.even_loudness then return "Even loudness"
    return "Off"
end function

function volFailWords(v as object) as string
    if v.kind = "video"
        changed = v.even <> "" or v.voices or v.filmLevel
    else
        changed = v.eq <> "" or v.level
    end if
    if changed then return "Couldn't change how this one sounds. It plays as it is."
    return "Couldn't change this one's volume. It plays at 100%."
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
    chips = []
    if volChip(v) <> "" then chips.Push(volChip(v))
    if instr(1, v.made, "even=") > 0 then chips.Push("Even sound")
    if instr(1, v.made, "voices=1") > 0 then chips.Push("Clear voices")
    if chips.Count() = 0 then return badges
    out = []
    for each b in badges
        stays = true
        if volMade(v)
            if b.sound <> invalid then stays = false
            if v.only and b.tone = "direct" then stays = false
        end if
        if stays then out.Push(b)
    end for
    for each c in chips
        out.Push({ text: c, tone: "converted" })
    end for
    return out
end function
