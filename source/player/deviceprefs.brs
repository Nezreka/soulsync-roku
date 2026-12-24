' deviceprefs.brs — this screen's own preferences: the
' display prefs, the per-server auto-sign-in pick, and the
' downloads view prefs. None of it ever leaves the device.
'
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of the Android device-local state at
' Android main dece11dcae117ae8aa5eea50adb793068583615a
' (0.8.4):
'   - app/player PlayerDevicePrefs.kt: DeviceDisplayPrefs
'     (fields + decode clamps), the option tables
'     (QUALITIES / FITS / BRIGHTNESS_STEPS / SUBTITLE_SIZES
'     / MUSIC_VISUALS / CROSSFADE_OPTIONS /
'     PREFETCH_OPTIONS), autoSignInProfile /
'     setAutoSignInProfile.
'   - app/player OfflineDownloadsScreen.kt's DownloadsView:
'     the downloads sort + folded kinds (its own prefs file
'     "soulsync_downloads_view" on Android).
'
' Android keeps these in SharedPreferences files SEPARATE
' from the pairing vault: unpairing clears the vault and
' leaves them. Roku mirrors that with a dedicated registry
' section ("soulsync_device_prefs") that vaultClear never
' touches (the vault lives in "soulsync"). Android's
' update() rewrites EVERY key on every change; dpSave does
' the same. All functions fail soft: with no registry (the
' desktop harness) loads return the defaults and saves
' return false.
'
' Storage encoding: registry values are strings. Booleans
' store "1"/"0", numbers their plain text.

function dpSection() as object
    return CreateObject("roRegistrySection", "soulsync_device_prefs")
end function

' DeviceDisplayPrefs' defaults (PlayerDevicePrefs.kt).
function dpDefaults() as object
    return {
        video_quality: "auto",
        picture_fit: "fit",
        brightness: 1.0,
        background_trailers: true,
        home_previews: true,
        subtitle_size: "medium",
        subtitle_box: true,
        music_visual: "aurora",
        crossfade_seconds: 4,
        smart_album_gapless: true,
        prefetch_count: 10,
        hide_lyric_translation: false,
        eq_enabled: false,
        eq_preset: "flat",
        eq_custom: "0,0,0,0,0",
        saver_idle: 5,
        saver_audio: false
    }
end function

function dpReadStr(sec as object, key as string) as string
    v = sec.Read(key)
    if v = invalid then return ""
    return v
end function

function dpStoredBool(sec as object, key as string, def as boolean) as boolean
    s = dpReadStr(sec, key)
    if s = "1" then return true
    if s = "0" then return false
    return def
end function

function dpStoredStr(sec as object, key as string, def as string) as string
    s = dpReadStr(sec, key)
    if s = "" then return def
    return s
end function

function dpStoredInt(sec as object, key as string, def as integer) as integer
    s = dpReadStr(sec, key)
    if s = "" then return def
    return int(val(s))
end function

function dpStoredFloat(sec as object, key as string, def as float) as float
    s = dpReadStr(sec, key)
    if s = "" then return def
    return val(s)
end function

function dpClampF(v as float, lo as float, hi as float) as float
    if v < lo then return lo
    if v > hi then return hi
    return v
end function

function dpClampI(v as integer, lo as integer, hi as integer) as integer
    if v < lo then return lo
    if v > hi then return hi
    return v
end function

' PlayerDevicePrefs.init: the stored prefs with Android's
' decode clamps (brightness [0.15, 1.0], crossfade [0, 12],
' prefetch [0, 10]).
function dpLoad() as object
    out = dpDefaults()
    sec = dpSection()
    if sec = invalid then return out
    out.video_quality = dpStoredStr(sec, "video_quality", out.video_quality)
    out.picture_fit = dpStoredStr(sec, "picture_fit", out.picture_fit)
    out.brightness = dpClampF(dpStoredFloat(sec, "brightness", out.brightness), 0.15, 1.0)
    out.background_trailers = dpStoredBool(sec, "background_trailers", out.background_trailers)
    out.home_previews = dpStoredBool(sec, "home_previews", out.home_previews)
    out.subtitle_size = dpStoredStr(sec, "subtitle_size", out.subtitle_size)
    out.subtitle_box = dpStoredBool(sec, "subtitle_box", out.subtitle_box)
    out.music_visual = dpStoredStr(sec, "music_visual", out.music_visual)
    out.crossfade_seconds = dpClampI(dpStoredInt(sec, "crossfade_seconds", out.crossfade_seconds), 0, 12)
    out.smart_album_gapless = dpStoredBool(sec, "smart_album_gapless", out.smart_album_gapless)
    out.prefetch_count = dpClampI(dpStoredInt(sec, "prefetch_count", out.prefetch_count), 0, 10)
    out.hide_lyric_translation = dpStoredBool(sec, "hide_lyric_translation", out.hide_lyric_translation)
    out.eq_enabled = dpStoredBool(sec, "eq_enabled", out.eq_enabled)
    out.eq_preset = dpStoredStr(sec, "eq_preset", out.eq_preset)
    out.eq_custom = dpStoredStr(sec, "eq_custom", out.eq_custom)
    ' the screensaver (android's Screensaver prefs): minutes of quiet
    ' before soul city starts itself, one of 0 (never) 2 5 10 15, a tv's
    ' 5 by default; and its sound, off unless asked for
    idle = dpStoredInt(sec, "saver_idle", out.saver_idle)
    if idle = 0 or idle = 2 or idle = 5 or idle = 10 or idle = 15 then out.saver_idle = idle
    out.saver_audio = dpStoredBool(sec, "saver_audio", out.saver_audio)
    return out
end function

function dpBoolText(b as boolean) as string
    if b then return "1"
    return "0"
end function

' PlayerDevicePrefs.update: every key rewritten on every
' change, one Flush at the end.
function dpSave(prefs as object) as boolean
    sec = dpSection()
    if sec = invalid then return false
    ok = true
    if not sec.Write("video_quality", prefs.video_quality) then ok = false
    if not sec.Write("picture_fit", prefs.picture_fit) then ok = false
    if not sec.Write("brightness", str(prefs.brightness)) then ok = false
    if not sec.Write("background_trailers", dpBoolText(prefs.background_trailers)) then ok = false
    if not sec.Write("home_previews", dpBoolText(prefs.home_previews)) then ok = false
    if not sec.Write("subtitle_size", prefs.subtitle_size) then ok = false
    if not sec.Write("subtitle_box", dpBoolText(prefs.subtitle_box)) then ok = false
    if not sec.Write("music_visual", prefs.music_visual) then ok = false
    if not sec.Write("crossfade_seconds", iplIntStr(prefs.crossfade_seconds)) then ok = false
    if not sec.Write("smart_album_gapless", dpBoolText(prefs.smart_album_gapless)) then ok = false
    if not sec.Write("prefetch_count", iplIntStr(prefs.prefetch_count)) then ok = false
    if not sec.Write("hide_lyric_translation", dpBoolText(prefs.hide_lyric_translation)) then ok = false
    if not sec.Write("eq_enabled", dpBoolText(prefs.eq_enabled)) then ok = false
    if not sec.Write("eq_preset", prefs.eq_preset) then ok = false
    if not sec.Write("eq_custom", prefs.eq_custom) then ok = false
    if prefs.saver_idle <> invalid
        if not sec.Write("saver_idle", iplIntStr(prefs.saver_idle)) then ok = false
    end if
    if prefs.saver_audio <> invalid
        if not sec.Write("saver_audio", dpBoolText(prefs.saver_audio)) then ok = false
    end if
    if not sec.Flush() then ok = false
    return ok
end function

' ------------------------------------------------------------ auto sign-in
' PlayerDevicePrefs' sign-in prefs, per paired server (keyed
' by the server's lookup id):
' - autoSignIn: open as the last profile used here. The
'   switch used to belong to one profile (pinSkippedFor);
'   having set that one counts as on.
' - pinSkippedFor: the one profile whose PIN this Roku does
'   not ask for, turned on from inside that profile.
' - openProfile: the last profile, when it has no PIN or
'   password: it opens without asking the server first.
' "" is Android's null.

function dpAutoSignIn(lookupId as string) as boolean
    v = dpSignInRead("auto_last_" + lookupId, lookupId)
    if v = "" then return dpPinSkippedFor(lookupId) <> ""
    return v = "1"
end function

function dpSetAutoSignIn(lookupId as string, on as boolean) as boolean
    if on then return dpSignInWrite("auto_last_" + lookupId, lookupId, "1")
    dpSetPinSkippedFor(lookupId, "")
    return dpSignInWrite("auto_last_" + lookupId, lookupId, "0")
end function

function dpPinSkippedFor(lookupId as string) as string
    return dpSignInRead("auto_sign_in_" + lookupId, lookupId)
end function

function dpSetPinSkippedFor(lookupId as string, profileId as string) as boolean
    return dpSignInWrite("auto_sign_in_" + lookupId, lookupId, profileId)
end function

function dpOpenProfile(lookupId as string) as string
    return dpSignInRead("open_profile_" + lookupId, lookupId)
end function

function dpSetOpenProfile(lookupId as string, profileId as string) as boolean
    return dpSignInWrite("open_profile_" + lookupId, lookupId, profileId)
end function

function dpSignInRead(key as string, lookupId as string) as string
    sec = dpSection()
    if sec = invalid or lookupId = "" then return ""
    return dpReadStr(sec, key)
end function

function dpSignInWrite(key as string, lookupId as string, value as string) as boolean
    sec = dpSection()
    if sec = invalid or lookupId = "" then return false
    ok = true
    if value = ""
        if sec.Exists(key)
            if not sec.Delete(key) then ok = false
        end if
    else
        if not sec.Write(key, value) then ok = false
    end if
    if not sec.Flush() then ok = false
    return ok
end function

' ------------------------------------------------------------ downloads view
' DownloadsView (OfflineDownloadsScreen.kt): the downloads
' sort ("recent" unless stored "az") and the folded kind
' set, in their own store on Android — the same section
' here, under dl_ keys.

function dpDownloadsSort() as string
    sec = dpSection()
    if sec = invalid then return "recent"
    if dpReadStr(sec, "dl_sort") = "az" then return "az"
    return "recent"
end function

function dpSetDownloadsSort(sort as string) as boolean
    sec = dpSection()
    if sec = invalid then return false
    v = "recent"
    if sort = "az" then v = "az"
    ok = sec.Write("dl_sort", v)
    if not sec.Flush() then ok = false
    return ok
end function

' The folded shelf names as a set AA ({name: true}).
function dpDownloadsFolded() as object
    out = {}
    sec = dpSection()
    if sec = invalid then return out
    raw = dpReadStr(sec, "dl_folded")
    if raw = "" then return out
    for each name in raw.Split(",")
        if name <> "" then out[name] = true
    end for
    return out
end function

function dpSetDownloadsFolded(folded as object) as boolean
    sec = dpSection()
    if sec = invalid then return false
    names = []
    for each k in folded
        names.Push(k)
    end for
    ok = sec.Write("dl_folded", vxJoin(names, ","))
    if not sec.Flush() then ok = false
    return ok
end function

' ------------------------------------------------------------ volume
' how loud this roku plays (volumelogic), one for video and one for music:
' percent of a file's own sound. on their own, not among dpSave's keys: the
' player's sheets hold a copy of those and would write an old volume back

function dpVolume(kind as string) as integer
    sec = dpSection()
    if sec = invalid then return 100
    percent = dpStoredInt(sec, "volume_" + kind, 100)
    ' never a silent tv the next day
    if percent < 5 or percent > 150 then return 100
    return percent
end function

function dpSetVolume(kind as string, percent as integer) as boolean
    sec = dpSection()
    if sec = invalid or kind = "" or percent < 5 or percent > 150 then return false
    ok = sec.Write("volume_" + kind, iplIntStr(percent))
    if not sec.Flush() then ok = false
    return ok
end function

' ------------------------------------------------------------ option tables
' PlayerDevicePrefs' tables, row for row. Each row is an AA
' so the settings screen and the tests read one shape.

function dpQualities() as object
    return [
        { id: "auto", label: "Auto", detail: "Adapts to your connection" },
        { id: "original", label: "Original", detail: "Direct play whenever possible" },
        { id: "1080p", label: "1080p", detail: "Full HD · up to 10 Mbps" },
        { id: "720p", label: "720p", detail: "HD · up to 4 Mbps" },
        { id: "480p", label: "480p", detail: "Data saver · up to 1.5 Mbps" }
    ]
end function

function dpFits() as object
    return [
        { id: "fit", label: "Fit", detail: "The whole picture, bars where it needs them" },
        { id: "fill", label: "Fill screen", detail: "No bars, edges cropped to fill" },
        { id: "stretch", label: "Stretch", detail: "No bars, picture stretched to fit" }
    ]
end function

function dpFitDetail(fitId as string) as string
    for each f in dpFits()
        if f.id = fitId then return f.detail
    end for
    return ""
end function

function dpBrightnessSteps() as object
    return [0.15, 0.30, 0.45, 0.60, 0.80, 1.0]
end function

' The step the segmented row selects: the one nearest the
' stored value (SettingsScreen's minByOrNull { abs }).
function dpBrightnessStepFor(value as float) as float
    best = 1.0
    bestDiff = 999.0
    for each stp in dpBrightnessSteps()
        d = stp - value
        if d < 0 then d = -d
        if d < bestDiff
            bestDiff = d
            best = stp
        end if
    end for
    return best
end function

function dpBrightnessLabel(stp as float) as string
    if stp >= 0.99 then return "Full"
    pct = int(stp * 100 + 0.5)
    return iplIntStr(pct) + "%"
end function

function dpSubtitleSizes() as object
    return [
        { id: "small", label: "Small" },
        { id: "medium", label: "Medium" },
        { id: "large", label: "Large" }
    ]
end function

function dpMusicVisuals() as object
    return [
        { id: "aurora", label: "Aurora" },
        { id: "bars", label: "Spectrum" },
        { id: "wave", label: "Waveform" },
        { id: "pulse", label: "Pulse" },
        { id: "ambient", label: "Ambient Glow" },
        { id: "off", label: "Off" }
    ]
end function

function dpCrossfadeOptions() as object
    return [0, 2, 4, 6, 8, 10, 12]
end function

function dpPrefetchOptions() as object
    return [0, 3, 5, 10]
end function
