' test_profiles.brs — desktop-harness tests for the
' profile milestone's pure logic
' (source/player/profilelogic.brs): the hand-rolled
' switch-profiles parse (skip rules, is_admin never read),
' the gate decision, the picker target, the switch
' body / result / error reads, and the gate's row
' geometry + tile artwork chain (ProfilePicker).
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
'            ~/workspace/soulsync-roku/source/player/profilelogic.brs \
'            ~/workspace/soulsync-roku/tests/test_profiles.brs
' All files share one scope; this file's main() is the entry point.

function tpState() as object
    if m.tp = invalid then m.tp = { passed: 0, failed: 0 }
    return m.tp
end function

sub tpCheck(name as string, cond as boolean)
    st = tpState()
    if cond
        st.passed = st.passed + 1
        print "PASS "; name
    else
        st.failed = st.failed + 1
        print "FAIL "; name
    end if
end sub

sub tpEq(name as string, got as dynamic, want as dynamic)
    tpCheck(name + " [got=" + tpStr(got) + " want=" + tpStr(want) + "]", got = want)
end sub

function tpStr(v as dynamic) as string
    if v = invalid then return "invalid"
    t = type(v)
    if t = "String" or t = "roString" then return v
    if t = "Boolean"
        if v then return "true"
        return "false"
    end if
    if t = "LongInteger" then return vxLongToStr(v)
    if t = "Integer"
        ' iplIntStr is an IP-label helper and returns ""
        ' for negatives; the row-shift assertions are
        ' mostly negative shifts, so format the sign here
        if v < 0 then return "-" + iplIntStr(-v)
        return iplIntStr(v)
    end if
    if t = "Float" or t = "Double" then return Str(v).Trim()
    return t
end function

sub main()
    ' ---------------- switch-profiles parse
    body = "{""profiles"":[{""id"":1,""name"":""Dad"",""avatar_color"":""#e11d48"",""is_admin"":true,""active"":true},{""id"":""2"",""name"":""Kid"",""needs"":""pin""},{""id"":""x"",""name"":""Bad""},{""name"":""NoId""},{""id"":4},{""id"":5,""name"":""Guest"",""needs"":""password"",""guest"":true,""active"":""false""}]}"
    profiles = pfParseSwitchProfiles(ParseJSON(body))
    tpEq("profiles kept", profiles.count(), 3)
    tpEq("p0 name", profiles[0].name, "Dad")
    tpCheck("p0 active", profiles[0].active)
    tpCheck("p0 is_admin never read", not profiles[0].isAdmin)
    tpEq("p0 color", profiles[0].avatarColor, "#e11d48")
    tpEq("p1 id from text", profiles[1].id, 2)
    tpEq("p1 needs", profiles[1].needs, "pin")
    tpEq("p2 guest", profiles[2].name, "Guest")
    tpCheck("p2 guest flag", profiles[2].guest)
    tpCheck("p2 active strict text false", not profiles[2].active)

    tpEq("missing profiles key", pfParseSwitchProfiles(ParseJSON("{}")).count(), 0)
    tpEq("profiles not array", pfParseSwitchProfiles(ParseJSON("{""profiles"":{}}")).count(), 0)
    tpEq("profiles invalid root", pfParseSwitchProfiles(invalid).count(), 0)

    ' fractional ids do not parse (content.toIntOrNull):
    ' the element is skipped, never truncated into place
    frac = pfParseSwitchProfiles(ParseJSON("{""profiles"":[{""id"":2.5,""name"":""Frac""},{""id"":3,""name"":""Ok""}]}"))
    tpEq("fractional id skipped", frac.count(), 1)
    tpEq("fractional survivor", frac[0].name, "Ok")

    ' ---------------- picker + others + active
    tpEq("picker target active", pfPickerTarget(profiles), 0)
    noActive = pfParseSwitchProfiles(ParseJSON("{""profiles"":[{""id"":7,""name"":""A""},{""id"":8,""name"":""B""}]}"))
    tpEq("picker target first", pfPickerTarget(noActive), 0)
    tpEq("picker target empty", pfPickerTarget([]), -1)
    ' pfOthers filters by the RECORD's profile id, not
    ' the active flag: with the record on Kid (id 2) the
    ' active-flagged Dad stays in the list and Kid goes
    others = pfOthers(profiles, "2")
    tpEq("others count", others.count(), 2)
    tpEq("others keeps active-flagged", others[0].name, "Dad")
    tpEq("others drops record profile", others[1].name, "Guest")
    tpEq("others count record is active", pfOthers(profiles, "1").count(), 2)
    tpEq("active found", pfActive(profiles).name, "Dad")
    tpCheck("active none", pfActive(noActive) = invalid)

    ' ---------------- credential rules
    tpCheck("needs pin", pfNeedsCredential(profiles[1]))
    tpCheck("needs password", pfNeedsCredential(profiles[2]))
    tpCheck("dad no credential (is_admin unread)", not pfNeedsCredential(profiles[0]))
    tpEq("cred kind pin", pfCredentialKind(profiles[1]), "pin")
    tpEq("cred kind password", pfCredentialKind(profiles[2]), "password")
    adminP = { needs: "", isAdmin: true }
    tpCheck("admin needs credential", pfNeedsCredential(adminP))
    tpEq("admin cred kind pin", pfCredentialKind(adminP), "pin")

    ' ---------------- gate decision
    tpEq("launch picked already", pfLaunch(true, false, "1", "", ""), "in")
    tpEq("launch auto off asks", pfLaunch(false, false, "1", "1", "1"), "ask")
    tpEq("launch auto, no pin", pfLaunch(false, true, "1", "", "1"), "in")
    tpEq("launch auto, pin skipped", pfLaunch(false, true, "1", "1", ""), "in")
    tpEq("launch auto, pin or unknown", pfLaunch(false, true, "1", "", ""), "last")
    tpEq("launch auto, another's pin skipped", pfLaunch(false, true, "3", "1", "2"), "last")
    tpEq("launch auto, no last profile", pfLaunch(false, true, "", "", ""), "last")
    two = [{ idStr: "1", needs: "pin" }, { idStr: "2", needs: "" }]
    tpEq("profile by id", pfProfileById(two, "2").idStr, "2")
    tpCheck("profile gone", pfProfileById(two, "9") = invalid)
    tpCheck("no last profile", pfProfileById(two, "") = invalid)

    ' ---------------- switch body
    tpEq("body plain", pfSwitchBody(5, "", ""), "{""profile_id"":5}")
    tpEq("body pin", pfSwitchBody(5, "1234", ""), "{""profile_id"":5,""pin"":""1234""}")
    tpEq("body blank pin omitted", pfSwitchBody(5, "  ", ""), "{""profile_id"":5}")
    tpEq("body password", pfSwitchBody(5, "", "hunter2"), "{""profile_id"":5,""password"":""hunter2""}")
    tpEq("body both", pfSwitchBody(5, "1234", "hunter2"), "{""profile_id"":5,""pin"":""1234"",""password"":""hunter2""}")

    ' ---------------- switch result
    res = pfParseSwitchResult(ParseJSON("{""success"":""true"",""profile"":{""id"":2,""name"":""Kid"",""avatar_color"":""#111111"",""guest"":false}}"), 9)
    tpCheck("result ok", res <> invalid)
    tpEq("result id", res.id, 2)
    tpEq("result name", res.name, "Kid")
    tpCheck("result active", res.active)
    resBool = pfParseSwitchResult(ParseJSON("{""success"":true,""profile"":{""name"":""Kid""}}"), 9)
    tpCheck("result bool success ok", resBool <> invalid)
    tpEq("result id fallback", resBool.id, 9)
    resFrac = pfParseSwitchResult(ParseJSON("{""success"":""true"",""profile"":{""id"":2.5,""name"":""Kid""}}"), 9)
    tpEq("result fractional id falls back", resFrac.id, 9)
    tpCheck("result false", pfParseSwitchResult(ParseJSON("{""success"":""false""}"), 9) = invalid)
    tpCheck("result missing", pfParseSwitchResult(ParseJSON("{}"), 9) = invalid)
    tpCheck("result invalid root", pfParseSwitchResult(invalid, 9) = invalid)

    ' ---------------- switch error
    tpEq("error message", pfSwitchError(ParseJSON("{""message"":""Wrong PIN""}"), 403), "Wrong PIN")
    tpEq("error error", pfSwitchError(ParseJSON("{""error"":""nope""}"), 403), "nope")
    tpEq("error fallback", pfSwitchError(ParseJSON("{}"), 500), "Could not switch profile (HTTP 500)")
    tpEq("error invalid", pfSwitchError(invalid, 401), "Could not switch profile (HTTP 401)")

    ' ---------------- gate row geometry (ProfilePicker's LazyRow)
    tpEq("row total 0", pfGateRowTotal(0), 0)
    tpEq("row total 1", pfGateRowTotal(1), 380)
    tpEq("row total 2", pfGateRowTotal(2), 828)
    tpEq("row total 8", pfGateRowTotal(8), 3516)
    ' a row that fits is centered, whatever the focus / shift
    tpEq("row shift fits centered", pfGateRowShift(0, 2, 0), 546)
    tpEq("row shift fits centered any focus", pfGateRowShift(1, 2, -300), 546)
    tpEq("row shift 4 centered", pfGateRowShift(3, 4, 0), 98)
    ' 5 tiles overflow (total 2172, min shift -252)
    tpEq("row shift 5 focus first", pfGateRowShift(0, 5, 0), 0)
    tpEq("row shift 5 focus mid keeps", pfGateRowShift(3, 5, 0), 0)
    tpEq("row shift 5 focus last pulls", pfGateRowShift(4, 5, 0), -252)
    tpEq("row shift 5 focus last stays", pfGateRowShift(4, 5, -252), -252)
    tpEq("row shift 5 back to first", pfGateRowShift(0, 5, -252), 0)
    tpEq("row shift 5 mid from pulled stays", pfGateRowShift(3, 5, -252), -252)
    ' 8 tiles (total 3516, min shift -1596): the device case
    tpEq("row shift 8 focus last pulls", pfGateRowShift(7, 8, 0), -1596)
    tpEq("row shift 8 focus last stays", pfGateRowShift(7, 8, -1596), -1596)
    tpEq("row shift 8 focus first resets", pfGateRowShift(0, 8, -1596), 0)
    tpEq("row shift clamps focus high", pfGateRowShift(99, 8, 0), -1596)
    tpEq("row shift clamps focus low", pfGateRowShift(-3, 8, -1596), 0)
    tpEq("row shift never positive", pfGateRowShift(0, 8, 400), 0)
    tpEq("row shift never past end", pfGateRowShift(7, 8, -4000), -1596)

    ' ---------------- gate tile artwork chain
    profGen = { avatarUrl: "", idStr: "7" }
    tpEq("avatar generated", pfGateAvatarUrl("http://srv:8008", profGen), "http://srv:8008/api/profiles/7/avatar")
    profRel = { avatarUrl: "/api/profiles/3/custom.png", idStr: "3" }
    tpEq("avatar server path", pfGateAvatarUrl("http://srv:8008", profRel), "http://srv:8008/api/profiles/3/custom.png")
    profAbs = { avatarUrl: "https://cdn.example.com/a.png", idStr: "3" }
    tpEq("avatar absolute passes", pfGateAvatarUrl("http://srv:8008", profAbs), "https://cdn.example.com/a.png")

    ' ---------------- picker backdrop (PickerBackdrop)
    ' positional rows: fields [id, title, content_rating, has_backdrop];
    ' family = G/PG/TV-*/… with a backdrop; first match in
    ' catalog order wins; the URL asks w=450 (300 * 3/2, TV).
    bdFields = ["id", "title", "content_rating", "has_backdrop"]
    bdCatalog = { fields: { movie: bdFields }, movies: [
        [11, "R Film", "R", true],
        [12, "PG No Art", "PG", false],
        [13, "Family One", "G", true],
        [14, "Family Two", "PG", true]
    ] }
    tpEq("backdrop first family", pfPickerBackdropUrl(bdCatalog, "http://srv:8008"), "http://srv:8008/api/video/backdrop/movie/13?w=450")
    bdNone = { fields: { movie: bdFields }, movies: [[11, "R Film", "R", true]] }
    tpEq("backdrop none family", pfPickerBackdropUrl(bdNone, "http://srv:8008"), "")
    tpEq("backdrop invalid root", pfPickerBackdropUrl(invalid, "http://srv:8008"), "")

    st = tpState()
    print "RESULT passed="; st.passed; " failed="; st.failed
end sub
