' test_settings.brs — desktop-harness tests for the
' player-settings milestone's pure logic
' (source/player/settingslogic.brs): the full
' PlayerSettings parse + whole-object save body (the
' ⚠NEVER omission rule), the commercials config/status +
' partial bodies, the issue queue, the notification prefs
' lenient parse + changes-only body, and the social prefs.
'
' Run from the harness directory:
'   ./run.sh ~/workspace/soulsync-roku/source/connect/codecs.brs \
'            ~/workspace/soulsync-roku/source/player/nodeutil.brs \
'            ~/workspace/soulsync-roku/source/connect/x25519.brs \
'            ~/workspace/soulsync-roku/source/connect/chacha.brs \
'            ~/workspace/soulsync-roku/source/connect/hpke.brs \
'            ~/workspace/soulsync-roku/source/connect/ed25519.brs \
'            ~/workspace/soulsync-roku/source/connect/iplabel.brs \
'            ~/workspace/soulsync-roku/source/connect/verifier.brs \
'            ~/workspace/soulsync-roku/source/connect/vault.brs \
'            ~/workspace/soulsync-roku/source/player/homelogic.brs \
'            ~/workspace/soulsync-roku/source/player/musiclogic.brs \
'            ~/workspace/soulsync-roku/source/player/settingslogic.brs \
'            ~/workspace/soulsync-roku/tests/test_settings.brs
' All files share one scope; this file's main() is the entry point.

function tseState() as object
    if m.tse = invalid then m.tse = { passed: 0, failed: 0 }
    return m.tse
end function

sub tseCheck(name as string, cond as boolean)
    st = tseState()
    if cond
        st.passed = st.passed + 1
        print "PASS "; name
    else
        st.failed = st.failed + 1
        print "FAIL "; name
    end if
end sub

sub tseEq(name as string, got as dynamic, want as dynamic)
    tseCheck(name + " [got=" + tseStr(got) + " want=" + tseStr(want) + "]", got = want)
end sub

function tseStr(v as dynamic) as string
    if v = invalid then return "invalid"
    t = type(v)
    if t = "String" or t = "roString" then return v
    if t = "Boolean"
        if v then return "true"
        return "false"
    end if
    if t = "LongInteger" then return vxLongToStr(v)
    if t = "Integer" then return iplIntStr(v)
    if t = "Float" or t = "Double" then return Str(v).Trim()
    return t
end function

sub main()
    ' ---------------- categories
    cats = stCategories()
    tseEq("categories count", cats.count(), 6)
    tseEq("category 0", cats[0].id, "playback")
    tseEq("category 3", cats[3].id, "livetv")
    tseEq("category 5 label", cats[5].label, "Server & Device")
    tseEq("category index", stCategoryIndex("notifications"), 4)
    tseEq("category index bad", stCategoryIndex("nope"), 0)

    ' ---------------- settings defaults + body
    defs = stParseSettingsObj(invalid)
    tseEq("default accent", defs.accent_color, "emerald")
    tseEq("default still watching", defs.still_watching_after, 3)
    tseCheck("default ask_resume absent", defs.ask_resume = invalid)
    tseCheck("default canvas absent", defs.canvas_theme = invalid)
    tseCheck("default yt titles absent", defs.show_youtube_titles = invalid)
    wantBody = "{""share_activity"":true,""autoplay_next"":true,""skip_intro"":""ask"",""skip_credits"":""ask"",""skip_recap"":""ask"",""next_at_credits"":true,""still_watching_after"":3,""show_movie_ratings"":false,""show_tv_episode_count"":true,""show_year_on_cards"":true,""show_episode_badges"":false,""accent_color"":""emerald"",""commercials_enabled"":false,""commercials_era"":""auto"",""commercials_mode"":""cable"",""sidebar_order"":[],""sidebar_hidden"":[]}"
    tseEq("default body exact", stSettingsBody(defs), wantBody)

    ' NEVER fields ride along only when set
    full = stParseSettingsObj(ParseJSON("{""ask_resume"":false,""show_youtube_titles"":true,""canvas_theme"":""nord"",""accent_color"":""rose"",""sidebar_order"":[""home"",""music""],""sidebar_hidden"":[""live""]}"))
    tseCheck("ask_resume parsed", full.ask_resume = false)
    tseEq("canvas parsed", full.canvas_theme, "nord")
    fullBody = stSettingsBody(full)
    tseCheck("body has ask_resume", instr(1, fullBody, """ask_resume"":false") > 0)
    tseCheck("body has canvas", instr(1, fullBody, """canvas_theme"":""nord""") > 0)
    tseCheck("body has yt titles", instr(1, fullBody, """show_youtube_titles"":true") > 0)
    tseCheck("body has order", instr(1, fullBody, """sidebar_order"":[""home"",""music""]") > 0)
    tseCheck("body never has server", instr(1, fullBody, "server") = 0)

    ' envelope: fetch keeps server; settings parse the same
    ' languages: named by the server, never saved along with the rest
    env = stParseSettingsEnvelope(ParseJSON("{""settings"":{""audio_language"":""is"",""subtitle_language"":""en"",""subtitles"":""auto""},""languages"":[{""code"":""en"",""name"":""English""},{""code"":""de"",""name"":""German""},{""code"":""is"",""name"":""Icelandic""},{""code"":""ja"",""name"":""Japanese""},{""code"":""uk"",""name"":""Ukrainian""}]}"))
    chips = stLangChips(env.languages, env.settings.audio_language, false, "As the file has it")
    tseEq("chips: count", chips.count(), 6)
    tseCheck("chips: the picked one leads", chips[0].data = "file" and chips[1].label = "Icelandic" and chips[1].active and not chips[2].active)
    tseEq("chips: the rest is behind more", chips[5].data, "more")
    chips = stLangChips(env.languages, "en", true, "")
    tseCheck("chips: all of them", chips.count() = 5 and chips[4].label = "Ukrainian" and chips[0].active)
    tseCheck("languages not in the whole save", instr(1, stSettingsBody(env.settings), "language") = 0 and instr(1, stSettingsBody(env.settings), "subtitles") = 0)
    tseEq("one setting", stOneSettingBody("subtitles", "off"), "{""subtitles"":""off""}")
    tseCheck("an older server has no languages", stParseSettingsObj({ autoplay_next: true }).audio_language = invalid)
    env = stParseSettingsEnvelope(ParseJSON("{""song_kbps"":[320,256,128]}"))
    tseCheck("envelope song sizes", env.songKbps.count() = 3 and env.songKbps[2] = 128)
    env = stParseSettingsEnvelope(ParseJSON("{""server"":{""name"":""Box""},""settings"":{""accent_color"":""ocean""}}"))
    tseEq("envelope server", env.server.name, "Box")
    tseCheck("envelope makes no smaller songs", env.songKbps.count() = 0)
    tseEq("envelope accent", env.settings.accent_color, "ocean")

    ' keep the music going: a switch only where the server has it
    tseCheck("keep going absent on an older server", stParseSettingsObj({ autoplay_next: true }).keep_music_going = invalid and instr(1, wantBody, "keep_music_going") = 0)
    keep = stParseSettingsObj(ParseJSON("{""keep_music_going"":false}"))
    tseCheck("keep going parsed", keep.keep_music_going = false)
    tseCheck("keep going saved", instr(1, stSettingsBody(keep), """keep_music_going"":false") > 0)
    tseCheck("the player hears it", hmParseSettings({ settings: { keep_music_going: true } }).keep_music_going = true)
    tseCheck("the player hears nothing from an older server", hmParseSettings({ settings: {} }).keep_music_going = invalid)
    tseCheck("film level absent on an older server", stParseSettingsObj({ autoplay_next: true }).video_loudness = invalid)
    evened = stParseSettingsObj(ParseJSON("{""video_loudness"":true}"))
    tseCheck("film level parsed", evened.video_loudness = true)
    tseCheck("film level saved", instr(1, stSettingsBody(evened), """video_loudness"":true") > 0)
    tseCheck("the player hears the film level", hmParseSettings({ settings: { video_loudness: true } }).video_loudness = true)
    tseCheck("and nothing of it from an older server", hmParseSettings({ settings: {} }).video_loudness = invalid)

    ' play songs you don't have: the same
    tseCheck("missing songs absent on an older server", stParseSettingsObj({ autoplay_next: true }).play_missing_songs = invalid and hmParseSettings({ settings: {} }).play_missing_songs = invalid)
    keep = stParseSettingsObj(ParseJSON("{""play_missing_songs"":false}"))
    tseCheck("missing songs saved", instr(1, stSettingsBody(keep), """play_missing_songs"":false") > 0)

    ' stWith copies
    changed = stWith(defs, "autoplay_next", false)
    tseCheck("stWith changed", changed.autoplay_next = false)
    tseCheck("stWith original kept", defs.autoplay_next = true)

    ' skip + still-watching tables
    tseEq("skip options", stSkipOptions().count(), 3)
    tseEq("ask after 0", stAskAfterLabel(0), "Never")
    tseEq("ask after 3", stAskAfterLabel(3), "3 eps")

    ' ---------------- commercials
    cfg = stParseCommercialsConfig(ParseJSON("{""enabled"":true,""era"":""80s"",""mode"":""short"",""can_edit"":true,""status"":{""ready"":false,""total_count"":12,""cached_count"":3,""cache_mb"":12.5,""max_cache_mb"":500,""warming"":true}}"))
    tseCheck("comm present", cfg.present)
    tseCheck("comm can edit", cfg.canEdit)
    tseEq("comm era", cfg.era, "80s")
    tseCheck("comm warming", cfg.status.warming)
    tseEq("comm body enabled only", stCommercialsBody({ enabled: false }), "{""enabled"":false}")
    tseEq("comm body era+mode", stCommercialsBody({ era: "90s", mode: "cable" }), "{""era"":""90s"",""mode"":""cable""}")
    tseEq("warm auto verbatim", stWarmBody("auto"), "{""era"":""auto""}")
    tseEq("warm 80s", stWarmBody("80s"), "{""era"":""80s""}")
    tseEq("hint warming", stCommercialsHint("", cfg.status, true, false), "Fetching retro spots from Archive.org… 12 ready so far.")
    warmingEmpty = stParseCommercialsStatus(ParseJSON("{""warming"":true}"))
    tseEq("hint warming none yet", stCommercialsHint("", warmingEmpty, true, false), "Fetching retro spots from Archive.org. This takes a few minutes.")
    tseEq("hint warming local flag", stCommercialsHint("", warmingEmpty, true, true), "Fetching retro spots from Archive.org. This takes a few minutes.")
    readyStatus = stParseCommercialsStatus(ParseJSON("{""total_count"":7,""cached_count"":7,""cache_mb"":42.0,""max_cache_mb"":500}"))
    tseEq("hint ready", stCommercialsHint("", readyStatus, true, false), "7 retro spots ready (42.0 / 500 MB cached).")
    tseEq("hint ready non-admin", stCommercialsHint("", readyStatus, false, false), "7 retro spots ready (42.0 / 500 MB cached). Managed by server admin.")
    tseEq("hint note wins", stCommercialsHint("Full up.", readyStatus, true, false), "Full up.")
    emptyStatus = stParseCommercialsStatus(ParseJSON("{""cached_count"":0}"))
    tseEq("hint empty admin", stCommercialsHint("", emptyStatus, true, false), "Off by default. Auto-caches vintage 15–60s spots (max 500 MB).")
    tseEq("hint empty non-admin", stCommercialsHint("", emptyStatus, false, false), "Off by default. Auto-caches vintage 15–60s spots (max 500 MB). Managed by server admin.")
    tseEq("double str whole", stDoubleStr(42.0), "42.0")
    tseEq("double str frac", stDoubleStr(12.5), "12.5")

    ' ---------------- issues
    issues = stParseIssues(ParseJSON("{""success"":true,""can_manage"":true,""open_count"":2,""issues"":[{""id"":5,""profile_id"":2,""profile_name"":""Kid"",""item_type"":""movie"",""item_id"":9,""title"":""Film"",""category"":""playback"",""note"":""stutters"",""status"":""open"",""created_at"":1796922000}]}"))
    tseCheck("issues present", issues.present)
    tseCheck("issues can manage", issues.canManage)
    tseEq("issues open count", issues.openCount, 2)
    tseEq("issue meta", stIssueMeta(issues.issues[0]), "MOVIE · playback · by Kid")
    tseEq("issue meta no name", stIssueMeta({ itemType: "movie", category: "playback", profileName: "" }), "MOVIE · playback")
    tseEq("issue body", stIssueStatusBody("resolved"), "{""status"":""resolved"",""admin_note"":null}")

    ' ---------------- notification prefs
    tseCheck("notif bool yes", stNotifBool("yes", false))
    tseCheck("notif bool 1", stNotifBool(1, false))
    tseCheck("notif bool off", not stNotifBool("off", true))
    tseCheck("notif bool junk", stNotifBool("junk", true))
    tseEq("notif time pad", stNotifTime("9:05", "00:00"), "09:05")
    tseEq("notif time ok", stNotifTime("22:30", "00:00"), "22:30")
    tseEq("notif time bad hour", stNotifTime("25:00", "22:00"), "22:00")
    tseEq("notif time 1-digit min", stNotifTime("9:5", "22:00"), "22:00")
    tseEq("notif time junk", stNotifTime("soon", "22:00"), "22:00")

    envN = stParseNotifEnvelope(ParseJSON("{""prefs"":{""kinds"":{""premieres"":false},""quiet_hours"":true,""quiet_start"":""21:00"",""timezone"":""America/Los_Angeles""},""kinds"":[]}"))
    tseEq("notif kinds fallback", envN.kinds.count(), 8)
    tseCheck("notif quiet on", envN.prefs.quiet_hours)
    tseEq("notif quiet start", envN.prefs.quiet_start, "21:00")
    tseEq("notif tz", envN.prefs.timezone, "America/Los_Angeles")
    prem = envN.kinds[0]
    tseEq("kind 0 id", prem.id, "premieres")
    tseCheck("kind stored off", not stKindOn(envN.prefs, prem))
    adminKind = envN.kinds[7]
    tseCheck("kind locked on", stKindOn(envN.prefs, adminKind))
    tseEq("known kinds admin locked", adminKind.id, "admin_alerts")

    ' changesFrom: nothing, one kind, scalars
    before = stDefaultNotifPrefs()
    tseEq("changes empty", stNotifChangesBody(before, before), "")
    after = stDefaultNotifPrefs()
    after.kinds = { premieres: false }
    tseEq("changes one kind", stNotifChangesBody(before, after), "{""kinds"":{""premieres"":false}}")
    after2 = stDefaultNotifPrefs()
    after2.quiet_hours = true
    after2.quiet_start = "21:00"
    tseEq("changes scalars", stNotifChangesBody(before, after2), "{""quiet_hours"":true,""quiet_start"":""21:00""}")

    ' withCurrent merges an unlisted value in sorted order
    merged = stWithCurrent(stDayTimes(), "07:30")
    tseEq("withCurrent count", merged.count(), 6)
    tseEq("withCurrent first", merged[0], "07:30")
    tseEq("withCurrent listed", stWithCurrent(stDayTimes(), "09:00").count(), 5)

    ' ---------------- social
    soc = stParseSocial(ParseJSON("{""enabled"":true,""prefs"":{""see"":""mine"",""tell_sender"":false}}"))
    tseCheck("social enabled", soc.enabled)
    tseEq("social see", soc.prefs.see, "mine")
    tseCheck("social tell off", not soc.prefs.tell_sender)
    tseCheck("social rate default", soc.prefs.rate_prompt)
    tseEq("social bad see", stParseSocial(ParseJSON("{""enabled"":true,""prefs"":{""see"":""bogus""}}")).prefs.see, "everyone")
    tseEq("social body", stSocialBody({ see: "off" }), "{""see"":""off""}")
    tseEq("see options", stSeeOptions().count(), 3)

    ' ---------------- up and down go by setting
    page = [
        { x: 0, w: 900, lineIdx: 1 },
        { x: 10, w: 50, lineIdx: 3 }, { x: 70, w: 50, lineIdx: 3 }, { x: 130, w: 50, lineIdx: 3 },
        { x: 10, w: 80, lineIdx: 4 }, { x: 100, w: 80, lineIdx: 4 },
        { x: 0, w: 900, lineIdx: 7 }
    ]
    tseEq("down from a switch", stRowStep(page, 0, 1), 1)
    tseEq("down lands on what's below", stRowStep(page, 3, 1), 5)
    tseEq("down over the rest of the row", stRowStep(page, 4, 1), 6)
    tseEq("down at the end", stRowStep(page, 6, 1), 6)
    tseEq("up over the whole row", stRowStep(page, 6, -1), 4)
    tseEq("up lands on what's above", stRowStep(page, 5, -1), 2)
    tseEq("up at the top", stRowStep(page, 0, -1), 0)
    tseEq("beyond the last one", stRowStep([{ x: 0, w: 50, lineIdx: 1 }, { x: 400, w: 50, lineIdx: 2 }, { x: 200, w: 50, lineIdx: 2 }], 0, 1), 2)
    tseEq("an empty page", stRowStep([], 0, 1), 0)

    st = tseState()
    print "RESULT passed="; st.passed; " failed="; st.failed
end sub
