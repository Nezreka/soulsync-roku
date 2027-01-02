' test_downloads.brs — desktop-harness tests for the
' downloads milestone's pure logic
' (source/player/downloadlogic.brs +
' source/player/deviceprefs.brs): the offline DTO decodes,
' OfflineFormat (bytes / qualityTag / seenAgo), the
' remote grouping + rules, the wish/plan/fit math, the
' server-message mapping, the admin overview, and the
' device-prefs defaults/clamps.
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
'            ~/workspace/soulsync-roku/source/player/deviceprefs.brs \
'            ~/workspace/soulsync-roku/source/player/downloadlogic.brs \
'            ~/workspace/soulsync-roku/tests/test_downloads.brs
' All files share one scope; this file's main() is the entry point.

function tdState() as object
    if m.td = invalid then m.td = { passed: 0, failed: 0 }
    return m.td
end function

sub tdCheck(name as string, cond as boolean)
    st = tdState()
    if cond
        st.passed = st.passed + 1
        print "PASS "; name
    else
        st.failed = st.failed + 1
        print "FAIL "; name
    end if
end sub

sub tdEq(name as string, got as dynamic, want as dynamic)
    tdCheck(name + " [got=" + tdStr(got) + " want=" + tdStr(want) + "]", got = want)
end sub

function tdStr(v as dynamic) as string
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
    ' ---------------- OfflineFormat.bytes
    tdEq("bytes zero", dlBytes(0&), "0 MB")
    tdEq("bytes negative", dlBytes(-5&), "0 MB")
    tdEq("bytes 512", dlBytes(512&), "1 KB")
    tdEq("bytes 2k", dlBytes(2048&), "2 KB")
    tdEq("bytes 5mb", dlBytes(5242880&), "5 MB")
    tdEq("bytes 1.5gb", dlBytes(1610612736&), "1.5 GB")
    tdEq("bytes 2gb trimmed", dlBytes(2147483648&), "2 GB")
    tdEq("bytes 150gb", dlBytes(161061273600&), "150 GB")

    ' ---------------- qualityTag
    tdEq("qtag original", dlQualityTag("original"), "Original")
    tdEq("qtag high", dlQualityTag("high"), "1080p")
    tdEq("qtag phone", dlQualityTag("phone"), "720p")
    tdEq("qtag small", dlQualityTag("small"), "480p")
    tdEq("qtag 256", dlQualityTag("256"), "256 kbps")
    tdEq("qtag other", dlQualityTag("weird"), "weird")

    ' ---------------- ISO + seenAgo
    tdEq("iso epoch", dlIsoToEpochSec("2026-12-10T17:00:00Z"), 1796922000&)
    tdEq("iso bad", dlIsoToEpochSec("garbage"), -1&)
    tdEq("iso short", dlIsoToEpochSec("2026-12-10"), -1&)
    nowS = 1796922000&
    tdEq("ago just now", dlSeenAgo("2026-12-10T16:59:30Z", nowS), "just now")
    tdEq("ago 10 min", dlSeenAgo("2026-12-10T16:50:00Z", nowS), "10 min ago")
    tdEq("ago 5 h", dlSeenAgo("2026-12-10T12:00:00Z", nowS), "5 h ago")
    tdEq("ago 3 days", dlSeenAgo("2026-12-07T17:00:00Z", nowS), "3 days ago")
    tdEq("ago raw", dlSeenAgo("whenever", nowS), "whenever")
    tdEq("ago empty", dlSeenAgo("", nowS), "")

    ' ---------------- device parse (web filtered, flex types)
    body = "{""devices"":[{""device_id"":""d1"",""device_name"":""Pixel"",""platform"":""android"",""last_seen"":""2026-12-10T16:50:00Z"",""free_bytes"":""1073741824"",""limit_bytes"":0,""used_bytes"":2147483648,""wifi_only"":true,""items"":[{""item_type"":""episode"",""item_id"":11,""size_bytes"":734003200,""state"":""downloaded"",""title"":""Ep 1"",""downloaded_at"":""2026-12-09T10:00:00Z"",""group"":{""type"":""season"",""id"":""7:2"",""title"":""The Show""}},{""item_type"":""episode"",""item_id"":12,""size_bytes"":734003200,""state"":""downloading"",""progress"":0.5,""title"":""Ep 2"",""downloaded_at"":""2026-12-10T10:00:00Z"",""group"":{""type"":""season"",""id"":""7:2"",""title"":""The Show""}},{""item_type"":""movie"",""item_id"":5,""size_bytes"":1073741824,""state"":""queued"",""title"":""Film"",""downloaded_at"":""2026-12-08T10:00:00Z""}],""rules"":[{""rule_id"":3,""device_id"":""d1"",""type"":""show"",""id"":7,""quality"":""phone"",""keep_next"":3,""delete_watched"":true}],""wishes"":[]},{""device_id"":""w1"",""device_name"":""Browser"",""platform"":""web""}]}"
    devs = dlParseDevices(ParseJSON(body))
    tdEq("devices count (web filtered)", devs.count(), 1)
    d0 = devs[0]
    tdEq("device name", d0.deviceName, "Pixel")
    tdEq("device free flex", d0.freeBytes, 1073741824&)
    tdEq("device items", d0.items.count(), 3)
    tdEq("device rules", d0.rules.count(), 1)
    tdEq("device meta", dlDeviceMeta(d0, nowS), "2 GB used · 1 GB free · Wi-Fi only · seen 10 min ago")
    tdEq("device meta with cap", dlDeviceMeta({ limitBytes: 4294967296&, usedBytes: 2147483648&, freeBytes: 1073741824&, wifiOnly: false, lastSeen: "" }, nowS), "2 GB of 4 GB · 1 GB free")
    tdEq("storage scale no cap", dlStorageScale(d0), 3221225472&)
    tdEq("storage scale cap", dlStorageScale({ limitBytes: 4294967296&, usedBytes: 1&, freeBytes: 1& }), 4294967296&)

    ' ---------------- grouping
    sections = dlRemoteGroups(d0.items, "recent")
    tdEq("sections count", sections.count(), 2)
    tdEq("section 0 shelf", sections[0].shelf, "TV")
    tdEq("section 0 label", sections[0].label, "TV shows")
    tdEq("section 1 shelf", sections[1].shelf, "Movies")
    g0 = sections[0].groups[0]
    tdEq("group title raw", g0.title, "The Show")
    tdEq("season label at render", dlGroupDisplayTitle(g0), "The Show · Season 2")
    tdEq("group items", g0.items.count(), 2)
    tdEq("group bytes", g0.totalBytes, 1468006400&)
    tdEq("group keeps server order", g0.items[0].itemId, "11")
    tdEq("kindcount tv", dlKindCount("TV", 2), "2 episodes")
    tdEq("kindcount movie 1", dlKindCount("Movies", 1), "1 movie")
    tdEq("kindcount music", dlKindCount("Music", 3), "3 songs")
    tdEq("kindcount youtube", dlKindCount("YouTube", 1), "1 video")
    tdCheck("group not single", not dlGroupIsSingle(g0))
    tdCheck("group has smart", dlGroupHasSmart(g0))
    movieGroup = sections[1].groups[0]
    tdCheck("movie group single", dlGroupIsSingle(movieGroup))
    tdCheck("movie group no smart", not dlGroupHasSmart(movieGroup))

    ' specials + az sort
    spItems = [
        { itemType: "episode", itemId: "1", title: "X", sizeBytes: 1&, downloadedAt: "2026-01-01T00:00:00Z", artwork: "", group: { present: true, type: "season", id: "9:0", title: "Beta", artwork: "" } },
        { itemType: "episode", itemId: "2", title: "Y", sizeBytes: 1&, downloadedAt: "2026-01-02T00:00:00Z", artwork: "", group: { present: true, type: "season", id: "8:1", title: "Alpha", artwork: "" } }
    ]
    spSections = dlRemoteGroups(spItems, "az")
    tdEq("specials label", dlGroupDisplayTitle(spSections[0].groups[1]), "Beta · Specials")
    tdEq("az first", dlGroupDisplayTitle(spSections[0].groups[0]), "Alpha · Season 1")

    ' sort tie-breaks: AZ falls to the group id; RECENT
    ' falls to the title, case-sensitively
    tieItems = [
        { itemType: "track", itemId: "1", title: "One", sizeBytes: 1&, downloadedAt: "2026-01-01T00:00:00Z", artwork: "", group: { present: true, type: "album", id: "2", title: "Same", artwork: "" } },
        { itemType: "track", itemId: "2", title: "Two", sizeBytes: 1&, downloadedAt: "2026-01-01T00:00:00Z", artwork: "", group: { present: true, type: "album", id: "10", title: "Same", artwork: "" } },
        { itemType: "track", itemId: "3", title: "Three", sizeBytes: 1&, downloadedAt: "2026-01-01T00:00:00Z", artwork: "", group: { present: true, type: "album", id: "3", title: "beta", artwork: "" } },
        { itemType: "track", itemId: "4", title: "Four", sizeBytes: 1&, downloadedAt: "2026-01-01T00:00:00Z", artwork: "", group: { present: true, type: "album", id: "4", title: "Beta", artwork: "" } }
    ]
    azSections = dlRemoteGroups(tieItems, "az")
    tdEq("az tie falls to id", azSections[0].groups[2].groupId, "10")
    tdEq("az tie id order", azSections[0].groups[3].groupId, "2")
    recSections = dlRemoteGroups(tieItems, "recent")
    tdEq("recent tie is case-sensitive", recSections[0].groups[0].title, "Beta")
    tdCheck("id-less group object is no group", not dlParseGroup(ParseJSON("{""type"":""season"",""title"":""X""}")).present)
    tdCheck("group object with id parses", dlParseGroup(ParseJSON("{""type"":""season"",""id"":""7:2""}")).present)

    ' ---------------- rules
    rule = dlRuleFor("season", "7:2", d0.rules)
    tdCheck("ruleFor season->show", rule <> invalid)
    tdEq("ruleTag", dlRuleTag(rule), "Smart · next 3 unwatched · deletes watched · 720p")
    tdEq("ruleTag follow", dlRuleTag({ type: "playlist", follow: true, keepNext: 0, deleteWatched: true, quality: "original" }), "Smart · stays in step · Original")
    tdEq("ruleTag podcast", dlRuleTag({ type: "podcast", follow: false, keepNext: 5, deleteWatched: true, quality: "128" }), "Smart · newest 5 · deletes played · 128 kbps")
    tdEq("ruleTag follow is playlist-only", dlRuleTag({ type: "show", follow: true, keepNext: 0, deleteWatched: false, quality: "original" }), "Smart · Original")
    tdEq("ruleTag played is podcast-only", dlRuleTag({ type: "podcast_episode", follow: false, keepNext: 0, deleteWatched: true, quality: "original" }), "Smart · deletes watched · Original")
    tdCheck("ruleFor missing", dlRuleFor("show", "99", d0.rules) = invalid)

    ' ---------------- item words
    tdEq("state downloaded", dlItemStateWord(d0.items[0]), "on the phone")
    tdEq("state downloading", dlItemStateWord(d0.items[1]), "downloading 50%")
    tdEq("state queued", dlItemStateWord(d0.items[2]), "waiting")
    tdEq("action downloaded", dlItemActionLabel(d0.items[0]), "Remove")
    tdEq("action queued", dlItemActionLabel(d0.items[2]), "Cancel")

    ' ---------------- wishes + server messages
    tdEq("wish body", dlWishBody("d1", "remove", "episode", "11", "original"), "{""device_id"":""d1"",""action"":""remove"",""type"":""episode"",""id"":""11"",""quality"":""original""}")
    tdEq("wish note", dlWishDoneNote("Pixel"), "Done. Pixel changes the next time it's online.")
    tdEq("msg body wins", dlServerMessage(500, ParseJSON("{""message"":""Nope.""}"), ""), "Nope.")
    tdEq("msg blank skipped", dlServerMessage(500, ParseJSON("{""message"":""  "",""error"":""odd_code""}"), ""), "odd_code")
    tdEq("msg code mapped", dlServerMessage(400, ParseJSON("{""error"":""conversion_off""}"), ""), "Only the original can be downloaded: converted copies are off for this profile.")
    tdEq("msg raw error", dlServerMessage(400, ParseJSON("{""error"":""odd_code""}"), ""), "odd_code")
    tdEq("msg 401", dlServerMessage(401, invalid, ""), "Not signed in. Pick your profile again.")
    tdEq("msg 404", dlServerMessage(404, invalid, ""), "This isn't on the server any more.")
    tdEq("msg 503", dlServerMessage(503, invalid, ""), "The server is busy. It'll try again.")
    tdEq("msg other", dlServerMessage(500, invalid, ""), "Server returned HTTP 500")

    ' ---------------- plan + fit (the real server shape:
    ' items carry item_type/item_id; qualities are OBJECTS
    ' holding label/sub and the byte figures)
    planBody = "{""kind"":""video"",""title"":""The Show"",""items"":[{""item_type"":""episode"",""item_id"":11,""title"":""Ep 1"",""size_bytes"":734003200},{""item_type"":""episode"",""item_id"":12,""title"":""Ep 2"",""size_bytes"":734003200,""on_device"":true}],""qualities"":[{""id"":""original"",""label"":""Original"",""sub"":"""",""total_bytes"":1468006400,""per_item_bytes"":{""episode:11"":734003200,""episode:12"":734003200}},{""id"":""phone"",""label"":""Phone"",""sub"":""720p"",""total_bytes"":367001600,""per_item_bytes"":{""episode:11"":183500800,""episode:12"":183500800}}],""free_bytes"":10737418240,""limit_bytes"":0}"
    plan = dlParsePlan(ParseJSON(planBody))
    tdCheck("plan present", plan.present)
    tdEq("plan item type", plan.items[0].itemType, "episode")
    tdEq("plan item id", plan.items[0].itemId, "11")
    tdEq("plan quality label", plan.qualities[1].label, "Phone")
    tdEq("plan quality sub", plan.qualities[1].sub, "720p")
    tdEq("plan quality total", plan.qualities[0].totalBytes, 1468006400&)
    missing = dlPlanMissing(plan)
    tdEq("plan missing", missing.count(), 1)
    tdEq("plan bytes mapped", dlPlanBytesFor(plan, "original", missing), 734003200&)
    tdEq("plan bytes phone", dlPlanBytesFor(plan, "phone", missing), 183500800&)
    tdEq("plan bytes unknown quality", dlPlanBytesFor(plan, "nope", missing), 0&)
    fit = dlFitCheck(734003200&, 0&, 0&, 10737418240&)
    tdCheck("fit ok", fit.fits)
    tdCheck("fit not over", not fit.overLimit)
    tdEq("fit line", dlFitLine(fit, 734003200&, 0&), "Fits: 9.5 GB free on the phone")
    fitCapped = dlFitCheck(734003200&, 0&, 4294967296&, 10737418240&)
    tdEq("fit line capped", dlFitLine(fitCapped, 734003200&, 4294967296&), "Fits: 4 GB free under its 4 GB limit")
    fitOver = dlFitCheck(2147483648&, 1073741824&, 2147483648&, 10737418240&)
    tdCheck("fit over limit", fitOver.overLimit)
    tdCheck("fit over not fits", not fitOver.fits)
    tdEq("fit over line", dlFitLine(fitOver, 2147483648&, 2147483648&), "Needs 2 GB, only 1 GB left under the 2 GB limit. Pick a smaller quality, free up space or raise the limit.")
    fitTight = dlFitCheck(1073741824&, 0&, 0&, 1073741824&)
    tdCheck("fit tight disk", not fitTight.fits)
    tdEq("fit tight line", dlFitLine(fitTight, 1073741824&, 0&), "Needs 1 GB, only 512 MB free on the phone.")
    tdCheck("fit zero need on over-limit device", dlFitCheck(0&, 2147483648&, 1073741824&, 10737418240&).fits)
    tdEq("default quality video", dlDefaultQuality(plan, invalid, ""), "phone")
    tdEq("default quality remembered beats phone", dlDefaultQuality(plan, invalid, "original"), "original")
    tdEq("default quality rule", dlDefaultQuality(plan, { quality: "original" }, ""), "original")
    tdEq("default quality rule not offered", dlDefaultQuality(plan, { quality: "small" }, ""), "phone")

    ' empty per-item map -> the quality's total only when
    ' ALL are missing; a partial set reads 0
    plan2 = dlParsePlan(ParseJSON("{""kind"":""audio"",""title"":""Album"",""items"":[{""item_type"":""track"",""item_id"":1,""size_bytes"":100}],""qualities"":[{""id"":""original"",""total_bytes"":555}]}"))
    tdEq("plan total fallback", dlPlanBytesFor(plan2, "original", dlPlanMissing(plan2)), 555&)
    plan3 = dlParsePlan(ParseJSON("{""kind"":""audio"",""title"":""Album"",""items"":[{""item_type"":""track"",""item_id"":1,""size_bytes"":100},{""item_type"":""track"",""item_id"":2,""size_bytes"":100,""on_device"":true}],""qualities"":[{""id"":""original"",""total_bytes"":555}]}"))
    tdEq("plan total fallback partial is zero", dlPlanBytesFor(plan3, "original", dlPlanMissing(plan3)), 0&)
    ' an item absent from the map counts its own size at
    ' original, 0 at any other quality
    plan4 = dlParsePlan(ParseJSON("{""kind"":""audio"",""title"":""Album"",""items"":[{""item_type"":""track"",""item_id"":1,""size_bytes"":100}],""qualities"":[{""id"":""original"",""per_item_bytes"":{""track:9"":5}},{""id"":""phone"",""per_item_bytes"":{""track:9"":5}}]}"))
    tdEq("plan unmapped original uses size", dlPlanBytesFor(plan4, "original", dlPlanMissing(plan4)), 100&)
    tdEq("plan unmapped other is zero", dlPlanBytesFor(plan4, "phone", dlPlanMissing(plan4)), 0&)
    tdEq("default quality none offered", dlDefaultQuality(dlParsePlan(ParseJSON("{""kind"":""video""}")), invalid, ""), "")

    ' ---------------- rules + sheet text
    tdEq("rule body", dlRuleBody("d1", "show", "7", "phone", 3, true, false), "{""device_id"":""d1"",""type"":""show"",""id"":""7"",""quality"":""phone"",""keep_next"":3,""delete_watched"":true,""follow"":false}")
    tdEq("rule type season", dlRuleTypeFor("season"), "show")
    tdEq("rule id season", dlRuleIdFor("season", "7:2"), "7")
    tdEq("rule type album", dlRuleTypeFor("album"), "")
    tdEq("heading season", dlSheetHeading("season", true), "Send a season to a phone")
    tdEq("heading track local", dlSheetHeading("track", false), "Download a song")
    tdEq("heading movie", dlSheetHeading("movie", true), "Send a movie to a phone")
    tdEq("heading youtube is this", dlSheetHeading("youtube", true), "Send this to a phone")
    tdEq("heading home album", dlSheetHeading("home_album", true), "Send an album to a phone")
    tdEq("heading home", dlSheetHeading("home", true), "Send a video to a phone")
    tdEq("sheet done", dlSheetDoneNote("Pixel"), "Sent to Pixel. It downloads the next time it's online.")

    ' ---------------- sheet helpers
    tdEq("noun season 1", dlGroupNoun("season", 1, true), "episode")
    tdEq("noun season 3", dlGroupNoun("season", 3, true), "episodes")
    tdEq("noun movie", dlGroupNoun("movie", 2, true), "videos")
    tdEq("noun track", dlGroupNoun("track", 2, false), "songs")
    tdEq("noun audiobook", dlGroupNoun("audiobook", 2, false), "parts")
    tdEq("noun home album", dlGroupNoun("home_album", 2, true), "videos")
    planR = dlParsePlan(ParseJSON("{""kind"":""video"",""items"":[{""item_type"":""episode"",""item_id"":1},{""item_type"":""episode"",""item_id"":2},{""item_type"":""episode"",""item_id"":3}],""rule"":{""rule_id"":7,""type"":""playlist"",""id"":""9"",""quality"":""phone""}}"))
    devRules = [{ ruleId: "3", type: "show", id: "9", quality: "original", keepNext: 3, deleteWatched: false, follow: false }]
    tdCheck("existing rule wrong type falls to device", dlSheetExistingRule(planR, "show", "9", devRules) <> invalid)
    tdEq("existing rule from device", dlSheetExistingRule(planR, "show", "9", devRules).ruleId, "3")
    tdEq("existing rule from plan", dlSheetExistingRule(planR, "playlist", "9", devRules).ruleId, "7")
    tdCheck("existing rule none", dlSheetExistingRule(planR, "podcast", "9", devRules) = invalid)
    tdCheck("rule wanted keep", dlRuleWanted("show", true, false, false))
    tdCheck("rule wanted delete only", dlRuleWanted("podcast", false, true, false))
    tdCheck("rule not wanted", not dlRuleWanted("show", false, false, false))
    tdCheck("rule wanted follow", dlRuleWanted("playlist", false, false, true))
    tdCheck("changed none+wanted", dlRuleChanged(invalid, "show", true, "phone", true, 3, false, false))
    tdCheck("unchanged none+unwanted", not dlRuleChanged(invalid, "show", false, "phone", false, 3, false, false))
    existR = { ruleId: "3", quality: "phone", keepNext: 3, deleteWatched: false, follow: false }
    tdCheck("unchanged same rule", not dlRuleChanged(existR, "show", true, "phone", true, 3, false, false))
    tdCheck("changed quality", dlRuleChanged(existR, "show", true, "original", true, 3, false, false))
    tdCheck("changed keep off counts 0", dlRuleChanged(existR, "show", true, "phone", false, 3, true, false))
    tdCheck("changed rule off", dlRuleChanged(existR, "show", false, "phone", false, 3, false, false))
    tdEq("header sub partial", dlSheetHeaderSub(planR, "season", 1, true), "3 episodes · 1 not downloaded")
    tdEq("header sub all on", dlSheetHeaderSub(planR, "season", 0, true), "3 episodes · all on the phone")
    tdEq("header sub all missing", dlSheetHeaderSub(planR, "season", 3, true), "3 episodes")
    fitIn = dlFitInputs(planR, { usedBytes: 10&, limitBytes: 20&, freeBytes: 30& })
    tdEq("fit inputs device limit", fitIn.limit, 20&)
    tdEq("fit inputs device free", fitIn.free, 30&)
    planL = dlParsePlan(ParseJSON("{""kind"":""video"",""limit_bytes"":99,""free_bytes"":88}"))
    fitIn2 = dlFitInputs(planL, { usedBytes: 10&, limitBytes: 20&, freeBytes: 30& })
    tdEq("fit inputs plan limit wins", fitIn2.limit, 99&)
    tdEq("fit inputs plan free wins", fitIn2.free, 88&)
    tdEq("fit inputs used is device", fitIn2.used, 10&)

    ' ---------------- admin overview
    adminBody = "{""success"":true,""users"":[{""id"":1,""name"":""Dad"",""is_admin"":true,""allow_downloads"":true,""max_items"":0,""active_downloads"":4,""removed_downloads"":1,""active_bytes"":2147483648,""active_devices"":2},{""id"":2,""name"":""Kid"",""allow_downloads"":false,""max_items"":10,""active_downloads"":1,""removed_downloads"":0,""active_bytes"":734003200,""active_devices"":1}],""downloads"":[{""id"":9,""profile_id"":2,""profile_name"":""Kid"",""device_id"":""d1"",""device_name"":""Pixel"",""item_type"":""movie"",""item_id"":5,""title"":""Film"",""size_bytes"":1073741824,""status"":""downloaded"",""downloaded_at"":""2026-12-09T10:00:00Z""}],""totals"":{""active_downloads"":5,""removed_downloads"":1,""active_bytes"":2881486848}}"
    ov = dlParseAdminOverview(ParseJSON(adminBody))
    tdCheck("admin present", ov.present)
    tdEq("admin users", ov.users.count(), 2)
    tdEq("admin totals active", ov.totalActive, 5)
    tdEq("admin bytes dash", dlAdminBytes(0&), "—")
    tdEq("admin bytes value", dlAdminBytes(2147483648&), "2 GB")
    tdEq("admin user meta", dlAdminUserMeta(ov.users[0]), "4 on device · 2 GB · 1 removed")
    tdEq("admin user meta second", dlAdminUserMeta(ov.users[1]), "1 on device · 700 MB · 0 removed")
    tdEq("admin dl title", dlAdminDownloadTitle(ov.downloads[0]), "Film (MOVIE)")
    tdEq("admin dl meta", dlAdminDownloadMeta(ov.downloads[0]), "Kid · Pixel · 1 GB")
    tdEq("admin perm body", dlAdminPermBody(false), "{""allow_downloads"":false,""max_items"":0}")
    tdEq("admin perm body on", dlAdminPermBody(true), "{""allow_downloads"":true,""max_items"":0}")

    ' ---------------- device prefs (no registry in the harness)
    defs = dpLoad()
    tdEq("dp default quality", defs.video_quality, "auto")
    tdCheck("dp nothing a roku can't do is kept", not defs.DoesExist("crossfade_seconds") and not defs.DoesExist("smart_album_gapless") and not defs.DoesExist("prefetch_count"))
    tdEq("dp default visual is the cover", defs.music_visual, "cover")
    tdCheck("dp even loudness is off", defs.even_loudness = false)
    tdCheck("dp films sound as they are", defs.film_even = "" and defs.film_voices = false)
    tdEq("dp even sound goes round", dpNextEven("") + "|" + dpNextEven("on") + "|" + dpNextEven("night") + "|" + dpNextEven("loud"), "on|night||")
    tdEq("dp even sound in words", dpEvenLabel("") + "|" + dpEvenLabel("on") + "|" + dpEvenLabel("night") + "|" + dpEvenLabel("loud"), "Off|On|Night|Off")
    tdCheck("dp songs come as they are", defs.song_kbps = 0)
    sizes = dpSongSizes([320, 256, 128])
    tdEq("dp song sizes", sizes[0].label + "|" + sizes[1].label + "|" + sizes[1].detail + "|" + sizes[3].detail, "Original|320 kbps|About 140 MB an hour|About 60 MB an hour")
    tdCheck("dp a server that makes none", dpSongSizes([]).count() = 0)
    tdCheck("dp default trailers", defs.background_trailers)
    tdCheck("dp default home previews on", defs.home_previews)
    tdCheck("dp save fails soft", not dpSave(defs))
    tdCheck("dp auto signin off", not dpAutoSignIn("abc123"))
    tdEq("dp pin skipped none", dpPinSkippedFor("abc123"), "")
    tdEq("dp open profile none", dpOpenProfile("abc123"), "")
    tdEq("dp sort default", dpDownloadsSort(), "recent")
    tdEq("dp folded empty", dpDownloadsFolded().count(), 0)
    tdEq("dp brightness step", tdStr(dpBrightnessStepFor(0.5)), "0.45")
    tdEq("dp brightness step exact", tdStr(dpBrightnessStepFor(0.8)), "0.8")
    tdEq("dp brightness label full", dpBrightnessLabel(1.0), "Full")
    tdEq("dp brightness label 30", dpBrightnessLabel(0.3), "30%")
    tdEq("dp qualities", dpQualities().count(), 5)
    tdEq("dp fits", dpFits().count(), 3)
    tdEq("dp fit detail", dpFitDetail("fill"), "No bars, edges cropped to fill")
    ' what now playing shows, as older versions kept it. aurora was
    ' written for everybody who changed any setting, picked or not
    for each was in ["aurora", "ambient", "off", "", "never heard of"]
        tdEq("dp visual from " + was, dpVisual(was), "cover")
    end for
    tdEq("dp visual from bars", dpVisual("bars"), "barscope")
    tdEq("dp visual from wave", dpVisual("wave"), "dotplane")
    tdEq("dp visual from pulse", dpVisual("pulse"), "tunnel")
    for each stays in ["cover", "barscope", "tunnel", "dotplane"]
        tdEq("dp visual " + stays, dpVisual(stays), stays)
    end for
    ' a change is made to what's kept now, not to the copy a page
    ' read a while ago
    changed = dpWith({ music_visual: "tunnel", eq_enabled: true, brightness: 0.6 }, { eq_preset: "bass", music_visual: "cover" })
    tdCheck("dp a change keeps the rest", changed.eq_enabled and changed.eq_preset = "bass" and changed.music_visual = "cover" and changed.brightness = 0.6)

    st = tdState()
    print "RESULT passed="; st.passed; " failed="; st.failed
end sub
