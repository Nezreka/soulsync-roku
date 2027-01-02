' settingslogic.brs — the Player Settings screen's data:
' the full profile-settings object (parse + whole-object
' save body), the commercials config/status, the media
' issue queue, the notification preferences (parse + the
' changes-only save body), and the social preferences.
' Pure data only; the screen fetches through ApiTask.
'
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of the Android sources at Android
' main dece11dcae117ae8aa5eea50adb793068583615a (0.8.4):
'   - core/api PlayerModels.kt's PlayerSettings +
'     PlayerApiClient.fetchSettings / saveSettings (the
'     {server, settings} envelope; saveSettings reads the
'     envelope's settings ONLY).
'   - core/api CommercialsModels.kt (CommercialsConfig /
'     CommercialsStatus) + PlayerSettingsScreen's
'     updateCommercials (partial-body writes).
'   - core/api PlayerModels.kt's PlayerIssuesResponse /
'     PlayerIssue.
'   - core/api NotificationsJson.kt: the lenient prefs
'     parse (booleans from "1"/"yes"/"on", HH:mm times
'     validated + re-padded, kinds falling back to the
'     known table) and changesFrom (only-differing-keys
'     save bodies, kinds nested).
'   - feature/social Social.kt: SocialHome / SocialPrefs.
'   - app/player PlayerSettingsScreen.kt: the category
'     rail table and the option tables (skip choices,
'     still-watching counts, commercial eras/modes, the
'     notification time tables).
'
' Study: docs/pages/player-settings.md.
'
' The three ⚠NEVER profile fields (ask_resume,
' show_youtube_titles, canvas_theme) live in the settings
' AA ONLY when they carry a value — an absent key is the
' null, and stSettingsBody omits absent keys exactly like
' the serializer. `server` is never part of the AA.

' ------------------------------------------------------------ categories + tables

function stCategories() as object
    return [
        { id: "playback", label: "Playback & Profile", detail: "Colors, autoplay, video quality" },
        { id: "display", label: "Music & Home", detail: "Audio, visualizers, home page" },
        { id: "subtitles", label: "Audio & Subtitles", detail: "Languages, size, live preview" },
        { id: "livetv", label: "Live TV & Issues", detail: "Commercials, issue reports" },
        { id: "notifications", label: "Notifications", detail: "What reaches you, quiet hours" },
        { id: "server", label: "Server & Device", detail: "Pairing and security" }
    ]
end function

function stCategoryIndex(id as string) as integer
    cats = stCategories()
    for i = 0 to cats.count() - 1
        if cats[i].id = id then return i
    end for
    return 0
end function

' up and down go to the next setting, left and right through
' its choices. the nearest choice of the row it lands on, the
' first one when several are as near
function stRowStep(stops as object, at as integer, dir as integer) as integer
    if at < 0 or at >= stops.count() then return at
    cur = stops[at]
    i = at
    while i >= 0 and i < stops.count() and stops[i].lineIdx = cur.lineIdx
        i = i + dir
    end while
    if i < 0 or i >= stops.count() then return at
    row = stops[i].lineIdx
    best = i
    least = -1
    while i >= 0 and i < stops.count() and stops[i].lineIdx = row
        gap = stops[i].x - (cur.x + cur.w)
        if cur.x - (stops[i].x + stops[i].w) > gap then gap = cur.x - (stops[i].x + stops[i].w)
        if gap < 0 then gap = 0
        if least < 0 or gap < least or (gap = least and i < best)
            best = i
            least = gap
        end if
        i = i + dir
    end while
    return best
end function

' The skip-choice rows (SkipSettingRow): ask / auto / never.
function stSkipOptions() as object
    return [
        { id: "ask", label: "Ask" },
        { id: "auto", label: "Skip" },
        { id: "never", label: "Never" }
    ]
end function

' The still-watching counts (0 = Never).
function stAskAfterOptions() as object
    return [0, 2, 3, 4, 5, 8]
end function

function stAskAfterLabel(n as integer) as string
    if n = 0 then return "Never"
    return iplIntStr(n) + " eps"
end function

function stEraOptions() as object
    return [
        { id: "auto", label: "Auto" },
        { id: "70s", label: "70s" },
        { id: "80s", label: "80s" },
        { id: "90s", label: "90s" },
        { id: "2000s", label: "2000s" },
        { id: "kids", label: "Kids" },
        { id: "mix", label: "Mix" }
    ]
end function

function stModeOptions() as object
    return [
        { id: "cable", label: "Classic cable" },
        { id: "short", label: "Short (1–2 spots)" }
    ]
end function

' The notifications time tables (PlayerSettingsScreen).
function stDayTimes() as object
    return ["08:00", "09:00", "12:00", "18:00", "20:00"]
end function

function stQuietStarts() as object
    return ["20:00", "21:00", "22:00", "23:00", "00:00"]
end function

function stQuietEnds() as object
    return ["06:00", "07:00", "08:00", "09:00", "10:00"]
end function

' withCurrent: the table plus the current value merged in
' sorted order when it is not already listed (the pickers
' never hide the saved value).
function stWithCurrent(options as object, current as string) as object
    out = []
    found = false
    for each o in options
        if o = current then found = true
        out.Push(o)
    end for
    if found or current = "" then return out
    out.Push(current)
    ' sorted insertion result: a plain sort of the set
    sorted = []
    for each o in out
        placed = false
        nextOut = []
        for each s in sorted
            if not placed and o < s
                nextOut.Push(o)
                placed = true
            end if
            nextOut.Push(s)
        end for
        if not placed then nextOut.Push(o)
        sorted = nextOut
    end for
    return sorted
end function

' ------------------------------------------------------------ PlayerSettings

' stFlexLong / stLongOr: the plain-Long read for the issue
' ids/timestamps, with the integer-text case built digit
' by digit (see dlLongFromText in downloadlogic.brs for
' why the text path avoids val()).
function stLongFromText(t as string) as dynamic
    s = hmTrim(t)
    if not hmIsIntText(s) then return invalid
    neg = false
    i = 1
    if left(s, 1) = "-"
        neg = true
        i = 2
    end if
    acc = 0&
    for j = i to len(s)
        acc = acc * 10& + (asc(mid(s, j, 1)) - 48)
    end for
    if neg then acc = -acc
    return acc
end function

function stFlexLong(v as dynamic) as dynamic
    if v = invalid then return invalid
    t = rkType(v)
    if t = "LongInteger" then return v
    if t = "Integer" then return v + 0&
    if t = "Float" then return muToLong(v * 1.0)
    if t = "Double" then return muToLong(v)
    if t = "String" or t = "roString"
        li = stLongFromText(v)
        if li <> invalid then return li
        return muLenientLong(v)
    end if
    if t = "Boolean" then return muLenientLong(v)
    return invalid
end function

function stLongOr(v as dynamic, def as longinteger) as longinteger
    r = stFlexLong(v)
    if r = invalid then return def
    return r
end function

' PlayerSettings()'s defaults (the NEVER fields absent =
' null).
function stDefaultSettings() as object
    return {
        share_activity: true,
        autoplay_next: true,
        skip_intro: "ask",
        skip_credits: "ask",
        skip_recap: "ask",
        next_at_credits: true,
        still_watching_after: 3,
        show_movie_ratings: false,
        show_tv_episode_count: true,
        show_year_on_cards: true,
        show_episode_badges: false,
        accent_color: "emerald",
        commercials_enabled: false,
        commercials_era: "auto",
        commercials_mode: "cable",
        sidebar_order: [],
        sidebar_hidden: []
    }
end function

function stStrOrDefault(v as dynamic, def as string) as string
    if v = invalid then return def
    t = rkType(v)
    if t = "String" or t = "roString" then return v
    if t = "roAssociativeArray" or t = "roArray" then return def
    return hmPrimStr(v)
end function

function stStrArray(v as dynamic) as object
    out = []
    if rkType(v) <> "roArray" then return out
    for each e in v
        out.Push(hmPrimStr(e))
    end for
    return out
end function

' The full PlayerSettings parse (the screen's own; the
' shell's hmParseSettings stays its partial read).
' Nullable fields appear only when the wire carries them.
function stParseSettingsObj(v as dynamic) as object
    out = stDefaultSettings()
    if rkType(v) <> "roAssociativeArray" then return out
    out.share_activity = hmBoolOrDef(v.share_activity, true)
    out.autoplay_next = hmBoolOrDef(v.autoplay_next, true)
    out.skip_intro = stStrOrDefault(v.skip_intro, "ask")
    out.skip_credits = stStrOrDefault(v.skip_credits, "ask")
    out.skip_recap = stStrOrDefault(v.skip_recap, "ask")
    out.next_at_credits = hmBoolOrDef(v.next_at_credits, true)
    out.still_watching_after = hmIntOrDef(v.still_watching_after, 3)
    out.show_movie_ratings = hmBoolOrDef(v.show_movie_ratings, false)
    out.show_tv_episode_count = hmBoolOrDef(v.show_tv_episode_count, true)
    out.show_year_on_cards = hmBoolOrDef(v.show_year_on_cards, true)
    out.show_episode_badges = hmBoolOrDef(v.show_episode_badges, false)
    out.accent_color = stStrOrDefault(v.accent_color, "emerald")
    out.commercials_enabled = hmBoolOrDef(v.commercials_enabled, false)
    out.commercials_era = stStrOrDefault(v.commercials_era, "auto")
    out.commercials_mode = stStrOrDefault(v.commercials_mode, "cable")
    out.sidebar_order = stStrArray(v.sidebar_order)
    out.sidebar_hidden = stStrArray(v.sidebar_hidden)
    if v.ask_resume <> invalid
        b = hmBoolOrInvalid(v.ask_resume)
        if b <> invalid then out.ask_resume = b
    end if
    if v.show_youtube_titles <> invalid
        b2 = hmBoolOrInvalid(v.show_youtube_titles)
        if b2 <> invalid then out.show_youtube_titles = b2
    end if
    if v.play_missing_songs <> invalid then out.play_missing_songs = hmBoolOrDef(v.play_missing_songs, true)
    if v.keep_music_going <> invalid then out.keep_music_going = hmBoolOrDef(v.keep_music_going, true)
    ' films as loud as each other; an older server doesn't have it
    if v.video_loudness <> invalid then out.video_loudness = hmBoolOrDef(v.video_loudness, false)
    ' a server that picks the languages (stLangChips)
    if v.audio_language <> invalid then out.audio_language = hmPrimStr(v.audio_language)
    if v.subtitle_language <> invalid then out.subtitle_language = hmPrimStr(v.subtitle_language)
    if v.subtitles <> invalid then out.subtitles = hmPrimStr(v.subtitles)
    if v.canvas_theme <> invalid
        ct = hmPrimStr(v.canvas_theme)
        out.canvas_theme = ct
    end if
    return out
end function

' fetchSettings: {server, settings} — both halves parsed;
' saveSettings' response: settings ONLY (the caller's
' server copy stays whatever it was).
function stParseSettingsEnvelope(data as dynamic) as object
    server = {}
    settings = stDefaultSettings()
    songKbps = []
    languages = []
    if rkType(data) = "roAssociativeArray"
        ' the smaller copies of a song this server makes
        if rkType(data.song_kbps) = "roArray"
            for each n in data.song_kbps
                k = hmIntOrDef(n, 0)
                if k > 0 then songKbps.Push(k)
            end for
        end if
        if rkType(data.server) = "roAssociativeArray" then server = data.server
        settings = stParseSettingsObj(data.settings)
        if rkType(data.languages) = "roArray"
            for each l in data.languages
                if rkType(l) = "roAssociativeArray" and hmPrimStr(l.code) <> "" then languages.Push({ code: hmPrimStr(l.code), name: hmPrimStr(l.name) })
            end for
        end if
    end if
    return { server: server, settings: settings, songKbps: songKbps, languages: languages }
end function

' The chips of a language setting: the picked one first, the
' ones most files come in, and the rest behind "More". The
' server names them all. file: "" or what the first chip says
' for no language at all.
function stLangChips(languages as object, picked as string, open as boolean, file as string) as object
    out = []
    if file <> "" then out.Push({ label: file, data: "file", active: picked = "file" })
    names = {}
    for each l in languages
        names[l.code] = l.name
    end for
    if picked <> "" and picked <> "file"
        label = ucase(picked)
        if names.DoesExist(picked) then label = names[picked]
        out.Push({ label: label, data: picked, active: true })
    end if
    if open
        for each l in languages
            if l.code <> picked then out.Push({ label: l.name, data: l.code, active: false })
        end for
        return out
    end if
    shown = 0
    for each code in ["en", "es", "fr", "de", "it", "pt", "ja", "ko"]
        if code <> picked and names.DoesExist(code)
            out.Push({ label: names[code], data: code, active: false })
            shown = shown + 1
        end if
    end for
    if languages.Count() > shown + 1 then out.Push({ label: "More languages", data: "more", active: false })
    return out
end function

function stSubtitleModes() as object
    return [
        { id: "auto", label: "Automatically", help: "On when it's spoken in another language than yours. In your own language only the lines somebody says in a foreign one." },
        { id: "always", label: "Always", help: "On for everything that has them in your language." },
        { id: "off", label: "Off", help: "Never on by themselves. You can still turn them on." }
    ]
end function

function stSubtitleModeHelp(id as string) as string
    for each o in stSubtitleModes()
        if o.id = id then return o.help
    end for
    return stSubtitleModes()[0].help
end function

' one setting on its own: a language nobody picked isn't sent
' as if somebody had
function stOneSettingBody(key as string, value as string) as string
    return "{" + vxEscapeJsonString(key) + ":" + vxEscapeJsonString(value) + "}"
end function

function stBoolJson(b as boolean) as string
    if b then return "true"
    return "false"
end function

function stStrArrayJson(items as object) as string
    parts = []
    for each s in items
        parts.Push(vxEscapeJsonString(s))
    end for
    return "[" + vxJoin(parts, ",") + "]"
end function

' saveSettings' body: the WHOLE object, encodeDefaults,
' the ⚠NEVER fields only when set, `server` never. Field
' order follows the model's declaration order.
function stSettingsBody(s as object) as string
    parts = []
    parts.Push("""share_activity"":" + stBoolJson(s.share_activity))
    parts.Push("""autoplay_next"":" + stBoolJson(s.autoplay_next))
    parts.Push("""skip_intro"":" + vxEscapeJsonString(s.skip_intro))
    parts.Push("""skip_credits"":" + vxEscapeJsonString(s.skip_credits))
    parts.Push("""skip_recap"":" + vxEscapeJsonString(s.skip_recap))
    parts.Push("""next_at_credits"":" + stBoolJson(s.next_at_credits))
    if s.ask_resume <> invalid
        parts.Push("""ask_resume"":" + stBoolJson(s.ask_resume))
    end if
    parts.Push("""still_watching_after"":" + iplIntStr(s.still_watching_after))
    if s.video_loudness <> invalid
        parts.Push("""video_loudness"":" + stBoolJson(s.video_loudness))
    end if
    if s.keep_music_going <> invalid
        parts.Push("""keep_music_going"":" + stBoolJson(s.keep_music_going))
    end if
    if s.play_missing_songs <> invalid
        parts.Push("""play_missing_songs"":" + stBoolJson(s.play_missing_songs))
    end if
    parts.Push("""show_movie_ratings"":" + stBoolJson(s.show_movie_ratings))
    parts.Push("""show_tv_episode_count"":" + stBoolJson(s.show_tv_episode_count))
    parts.Push("""show_year_on_cards"":" + stBoolJson(s.show_year_on_cards))
    parts.Push("""show_episode_badges"":" + stBoolJson(s.show_episode_badges))
    if s.show_youtube_titles <> invalid
        parts.Push("""show_youtube_titles"":" + stBoolJson(s.show_youtube_titles))
    end if
    parts.Push("""accent_color"":" + vxEscapeJsonString(s.accent_color))
    if s.canvas_theme <> invalid
        parts.Push("""canvas_theme"":" + vxEscapeJsonString(s.canvas_theme))
    end if
    parts.Push("""commercials_enabled"":" + stBoolJson(s.commercials_enabled))
    parts.Push("""commercials_era"":" + vxEscapeJsonString(s.commercials_era))
    parts.Push("""commercials_mode"":" + vxEscapeJsonString(s.commercials_mode))
    parts.Push("""sidebar_order"":" + stStrArrayJson(s.sidebar_order))
    parts.Push("""sidebar_hidden"":" + stStrArrayJson(s.sidebar_hidden))
    return "{" + vxJoin(parts, ",") + "}"
end function

' A settings copy with one key changed (saveProfile's
' `profileSettings.copy(...)`).
function stWith(s as object, key as string, value as dynamic) as object
    out = {}
    for each k in s
        out[k] = s[k]
    end for
    out[key] = value
    return out
end function

' ------------------------------------------------------------ commercials

function stParseCommercialsStatus(v as dynamic) as object
    out = {
        present: false, ready: false, totalCount: 0, cachedCount: 0,
        localCount: 0, cacheMb: 0.0, maxCacheMb: 500, warming: false,
        error: "", started: false, hasStarted: false
    }
    if rkType(v) <> "roAssociativeArray" then return out
    out.present = true
    out.ready = hmBoolOrDef(v.ready, false)
    out.totalCount = hmIntOrDef(v.total_count, 0)
    out.cachedCount = hmIntOrDef(v.cached_count, 0)
    out.localCount = hmIntOrDef(v.local_count, 0)
    mb = hmFloatOrInvalid(v.cache_mb)
    if mb <> invalid then out.cacheMb = mb
    out.maxCacheMb = hmIntOrDef(v.max_cache_mb, 500)
    out.warming = hmBoolOrDef(v.warming, false)
    out.error = hmStrOrNull(v.error)
    if v.started <> invalid
        out.hasStarted = true
        out.started = hmBoolOrDef(v.started, false)
    end if
    return out
end function

function stParseCommercialsConfig(data as dynamic) as object
    out = {
        present: false, enabled: false, era: "auto", mode: "cable",
        canEdit: false, status: stParseCommercialsStatus(invalid)
    }
    if rkType(data) <> "roAssociativeArray" then return out
    out.present = true
    out.enabled = hmBoolOrDef(data.enabled, false)
    out.era = stStrOrDefault(data.era, "auto")
    out.mode = stStrOrDefault(data.mode, "cable")
    out.canEdit = hmBoolOrDef(data.can_edit, false)
    out.status = stParseCommercialsStatus(data.status)
    return out
end function

' updateCommercials' body: ONLY the changed keys among
' enabled / era / mode. `changes` carries just the keys to
' send (presence = send).
function stCommercialsBody(changes as object) as string
    parts = []
    if changes.enabled <> invalid
        parts.Push("""enabled"":" + stBoolJson(changes.enabled))
    end if
    if changes.era <> invalid
        parts.Push("""era"":" + vxEscapeJsonString(changes.era))
    end if
    if changes.mode <> invalid
        parts.Push("""mode"":" + vxEscapeJsonString(changes.mode))
    end if
    return "{" + vxJoin(parts, ",") + "}"
end function

' The warm body: the config's era, verbatim ("auto"
' goes out as "auto"; "mix" is only the fallback when
' there is no config at all, which the screen applies
' before calling this).
function stWarmBody(era as string) as string
    return "{""era"":" + vxEscapeJsonString(era) + "}"
end function

' Kotlin's Double text for the cache size ("12.0", "12.5").
function stDoubleStr(x as float) as string
    if x = int(x) then return iplIntStr(int(x)) + ".0"
    s = str(x)
    return hmTrim(s)
end function

' The commercials status hint (the card's statusHint
' `when` chain, in order): a transient note wins; then
' warming (the status flag or the screen's local one),
' counting TOTAL spots; then the ready line; then the
' off-by-default line. Non-admins get the "Managed by
' server admin." suffix on the last two.
function stCommercialsHint(note as string, status as object, isAdmin as boolean, warmingLocal as boolean) as string
    if note <> "" then return note
    warming = warmingLocal
    if status.present and status.warming then warming = true
    if warming
        got = 0
        if status.present then got = status.totalCount
        if got > 0
            return "Fetching retro spots from Archive.org… " + iplIntStr(got) + " ready so far."
        end if
        return "Fetching retro spots from Archive.org. This takes a few minutes."
    end if
    suffix = ""
    if not isAdmin then suffix = " Managed by server admin."
    if status.present and status.totalCount > 0
        return iplIntStr(status.totalCount) + " retro spots ready (" + stDoubleStr(status.cacheMb) + " / " + iplIntStr(status.maxCacheMb) + " MB cached)." + suffix
    end if
    return "Off by default. Auto-caches vintage 15–60s spots (max 500 MB)." + suffix
end function

' ------------------------------------------------------------ issues

function stParseIssue(v as dynamic) as object
    out = {
        id: 0&, profileId: 0, profileName: "", itemType: "",
        itemId: "", title: "", subtitle: "", filePath: "",
        category: "playback", note: "", positionSec: 0,
        status: "open", adminNote: "", createdAt: 0&
    }
    if rkType(v) <> "roAssociativeArray" then return out
    out.id = stLongOr(v.id, 0&)
    out.profileId = hmIntOrDef(v.profile_id, 0)
    out.profileName = hmPrimStr(v.profile_name)
    out.itemType = hmPrimStr(v.item_type)
    out.itemId = hmIdStr(v.item_id)
    out.title = hmPrimStr(v.title)
    out.subtitle = hmPrimStr(v.subtitle)
    out.filePath = hmPrimStr(v.file_path)
    c = hmPrimStr(v.category)
    if c <> "" then out.category = c
    out.note = hmPrimStr(v.note)
    out.positionSec = hmIntOrDef(v.position_sec, 0)
    st = hmPrimStr(v.status)
    if st <> "" then out.status = st
    out.adminNote = hmPrimStr(v.admin_note)
    out.createdAt = stLongOr(v.created_at, 0&)
    return out
end function

function stParseIssues(data as dynamic) as object
    out = { present: false, canManage: false, openCount: 0, issues: [] }
    if rkType(data) <> "roAssociativeArray" then return out
    out.present = true
    out.canManage = hmBoolOrDef(data.can_manage, false)
    out.openCount = hmIntOrDef(data.open_count, 0)
    if rkType(data.issues) = "roArray"
        for each i in data.issues
            out.issues.Push(stParseIssue(i))
        end for
    end if
    return out
end function

' The resolve/dismiss body: PlayerIssueUpdateRequest
' serializes with encodeDefaults, so admin_note rides
' along as an explicit null.
function stIssueStatusBody(status as string) as string
    return "{""status"":" + vxEscapeJsonString(status) + ",""admin_note"":null}"
end function

' The issue row's meta line: "TYPE · category", plus
' " · by <profile>" only when the profile name is
' non-blank. (The note and the file path render as
' their own lines under the meta, not inside it.)
function stIssueMeta(issue as object) as string
    out = ucase(issue.itemType) + " · " + issue.category
    if issue.profileName <> "" then out = out + " · by " + issue.profileName
    return out
end function

' ------------------------------------------------------------ notification prefs
' NotificationsJson's lenient reads.

function stNotifBool(v as dynamic, def as boolean) as boolean
    if v = invalid then return def
    t = rkType(v)
    if t = "Boolean" then return v
    if t = "Integer" or t = "LongInteger" then return v <> 0
    if t = "Float" or t = "Double" then return v <> 0.0
    if t = "String" or t = "roString"
        lv = lcase(hmTrim(v))
        if lv = "true" or lv = "1" or lv = "yes" or lv = "on" then return true
        if lv = "false" or lv = "0" or lv = "no" or lv = "off" then return false
    end if
    return def
end function

function stNotifStr(v as dynamic, def as string) as string
    if v = invalid then return def
    t = rkType(v)
    if t = "String" or t = "roString" then return v
    if t = "roAssociativeArray" or t = "roArray" then return def
    return hmPrimStr(v)
end function

' An "HH:mm" value, validated (h 0-23, m 0-59) and
' re-padded; the fallback when the text is not a time.
function stNotifTime(v as dynamic, def as string) as string
    s = stNotifStr(v, "")
    parts = s.Split(":")
    if parts.count() <> 2 then return def
    ' the Android regex is ^(\d{1,2}):(\d{2})$ — hour 1-2
    ' digits, minutes exactly 2.
    if len(parts[0]) < 1 or len(parts[0]) > 2 or len(parts[1]) <> 2 then return def
    if not hmIsIntText(parts[0]) or not hmIsIntText(parts[1]) then return def
    h = int(val(hmTrim(parts[0])))
    mi = int(val(hmTrim(parts[1])))
    if h < 0 or h > 23 or mi < 0 or mi > 59 then return def
    hs = iplIntStr(h)
    if len(hs) = 1 then hs = "0" + hs
    ms = iplIntStr(mi)
    if len(ms) = 1 then ms = "0" + ms
    return hs + ":" + ms
end function

' NotificationChannels.KNOWN: the fallback kinds table
' (PlayerApiClient's copy: id, label, help, default,
' locked).
function stKnownKinds() as object
    return [
        { id: "premieres", label: "New episodes & premieres", help: "When a show you follow airs something new", def: true, locked: false },
        { id: "requests_ready", label: "Requests ready", help: "When something you asked for lands in the library", def: true, locked: false },
        { id: "downloads_done", label: "Server downloads finished", help: "When the server finishes a download you started", def: true, locked: false },
        { id: "home_memories", label: "Home memories", help: "A morning look back at what you were watching on this day", def: true, locked: false },
        { id: "featured_movie", label: "Featured movie nights", help: "The Friday-night pick from your library", def: true, locked: false },
        { id: "watch_party", label: "Watch parties", help: "Invites and reminders for parties you're in", def: true, locked: false },
        { id: "sent_to_you", label: "Sent to you", help: "When someone sends you something to watch", def: true, locked: false },
        { id: "admin_alerts", label: "Admin alerts", help: "Server problems that need an admin", def: true, locked: true }
    ]
end function

function stParseKind(v as dynamic) as object
    out = { id: "", label: "", help: "", def: true, locked: false }
    if rkType(v) <> "roAssociativeArray" then return out
    out.id = stNotifStr(v.id, "")
    out.label = stNotifStr(v.label, out.id)
    out.help = stNotifStr(v.help, "")
    out.def = stNotifBool(v.default, true)
    out.locked = stNotifBool(v.locked, false)
    return out
end function

function stDefaultNotifPrefs() as object
    return {
        kinds: {},
        featured_not_in_library: false,
        memories_time: "09:00",
        quiet_hours: false,
        quiet_start: "22:00",
        quiet_end: "08:00",
        digest: false,
        digest_time: "18:00",
        timezone: ""
    }
end function

function stParseNotifPrefs(v as dynamic) as object
    out = stDefaultNotifPrefs()
    if rkType(v) <> "roAssociativeArray" then return out
    if rkType(v.kinds) = "roAssociativeArray"
        for each k in v.kinds
            out.kinds[k] = stNotifBool(v.kinds[k], false)
        end for
    end if
    out.featured_not_in_library = stNotifBool(v.featured_not_in_library, false)
    out.memories_time = stNotifTime(v.memories_time, "09:00")
    out.quiet_hours = stNotifBool(v.quiet_hours, false)
    out.quiet_start = stNotifTime(v.quiet_start, "22:00")
    out.quiet_end = stNotifTime(v.quiet_end, "08:00")
    out.digest = stNotifBool(v.digest, false)
    out.digest_time = stNotifTime(v.digest_time, "18:00")
    out.timezone = stNotifStr(v.timezone, "")
    return out
end function

' The {prefs, kinds} envelope; an empty kinds list falls
' back to the known table.
function stParseNotifEnvelope(data as dynamic) as object
    prefs = stDefaultNotifPrefs()
    kinds = stKnownKinds()
    if rkType(data) = "roAssociativeArray"
        prefs = stParseNotifPrefs(data.prefs)
        if rkType(data.kinds) = "roArray" and data.kinds.count() > 0
            kinds = []
            for each k in data.kinds
                kinds.Push(stParseKind(k))
            end for
        end if
    end if
    return { prefs: prefs, kinds: kinds }
end function

' A kind's shown state: locked kinds always read on; else
' the stored pick, else the kind's own default.
function stKindOn(prefs as object, kind as object) as boolean
    if kind.locked then return true
    v = prefs.kinds[kind.id]
    if v <> invalid then return v
    return kind.def
end function

' NotificationsJson.changesFrom(before, after): a body
' with ONLY the differing keys (kinds as one nested object
' of the changed kinds). "" when nothing differs — the
' caller does not send an empty change set.
function stNotifChangesBody(before as object, after as object) as string
    parts = []
    kindParts = []
    kindIds = {}
    for each k in before.kinds
        kindIds[k] = true
    end for
    for each k in after.kinds
        kindIds[k] = true
    end for
    for each k in kindIds
        bv = before.kinds[k]
        av = after.kinds[k]
        if av <> invalid and bv <> av
            kindParts.Push(vxEscapeJsonString(k) + ":" + stBoolJson(av))
        end if
    end for
    if kindParts.count() > 0
        parts.Push("""kinds"":{" + vxJoin(kindParts, ",") + "}")
    end if
    if before.featured_not_in_library <> after.featured_not_in_library
        parts.Push("""featured_not_in_library"":" + stBoolJson(after.featured_not_in_library))
    end if
    if before.memories_time <> after.memories_time
        parts.Push("""memories_time"":" + vxEscapeJsonString(after.memories_time))
    end if
    if before.quiet_hours <> after.quiet_hours
        parts.Push("""quiet_hours"":" + stBoolJson(after.quiet_hours))
    end if
    if before.quiet_start <> after.quiet_start
        parts.Push("""quiet_start"":" + vxEscapeJsonString(after.quiet_start))
    end if
    if before.quiet_end <> after.quiet_end
        parts.Push("""quiet_end"":" + vxEscapeJsonString(after.quiet_end))
    end if
    if before.digest <> after.digest
        parts.Push("""digest"":" + stBoolJson(after.digest))
    end if
    if before.digest_time <> after.digest_time
        parts.Push("""digest_time"":" + vxEscapeJsonString(after.digest_time))
    end if
    if before.timezone <> after.timezone
        parts.Push("""timezone"":" + vxEscapeJsonString(after.timezone))
    end if
    if parts.count() = 0 then return ""
    return "{" + vxJoin(parts, ",") + "}"
end function

' ------------------------------------------------------------ social prefs

function stParseSocial(data as dynamic) as object
    out = {
        present: false, enabled: false,
        prefs: { see: "everyone", tell_sender: true, rate_prompt: true }
    }
    if rkType(data) <> "roAssociativeArray" then return out
    out.present = true
    out.enabled = hmBoolOrDef(data.enabled, false)
    p = data.prefs
    if rkType(p) = "roAssociativeArray"
        see = stNotifStr(p.see, "everyone")
        if see = "everyone" or see = "mine" or see = "off"
            out.prefs.see = see
        end if
        out.prefs.tell_sender = stNotifBool(p.tell_sender, true)
        out.prefs.rate_prompt = stNotifBool(p.rate_prompt, true)
    end if
    return out
end function

' updateSocialPrefs' body: only the changed key(s).
' `changes` carries just the keys to send.
function stSocialBody(changes as object) as string
    parts = []
    if changes.see <> invalid
        parts.Push("""see"":" + vxEscapeJsonString(changes.see))
    end if
    if changes.tell_sender <> invalid
        parts.Push("""tell_sender"":" + stBoolJson(changes.tell_sender))
    end if
    if changes.rate_prompt <> invalid
        parts.Push("""rate_prompt"":" + stBoolJson(changes.rate_prompt))
    end if
    return "{" + vxJoin(parts, ",") + "}"
end function

function stSeeOptions() as object
    return [
        { id: "everyone", label: "Everyone's" },
        { id: "mine", label: "Only mine" },
        { id: "off", label: "Off" }
    ]
end function
