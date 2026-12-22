' profilelogic.brs — the profile data behind the shell's
' profile sheet and the "Who's watching?" launch gate:
' the switch-profiles list (a hand-rolled parse on
' Android), the switch request/result, and the gate
' decision. Pure data only.
'
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of the Android sources at Android
' main dece11dcae117ae8aa5eea50adb793068583615a (0.8.4):
'   - core/connect DeviceProfileClient.kt:
'     fetchSwitchProfiles (the manual JsonObject walk),
'     switchProfile (the hand-built body, the success ==
'     "true" string check, the message -> error ->
'     fallback error read), DeviceProfileInfo.
'   - feature/pairing ProfileGate.kt: ProfileGate
'     .shouldShow (pickedThisLaunch + the auto-sign-in
'     compare), PickerFocus.target.
'   - app/player PlayerShell.kt: WhoIsWatching /
'     ProfileMenuSheet's choice rules (a credential step
'     when needs != null or the profile is an admin).
'   - app/player ProfilePicker.kt: the gate row's
'     LazyRow geometry (190 dp columns, 34 dp spacing)
'     and the tile artwork chain (resolve, else the
'     generated profile avatar).
'
' Study: docs/pages/profiles.md.

' DeviceProfileInfo: {id (Int), idStr, name, avatarColor,
' avatarUrl, isAdmin, needs ("" = none), active, guest}.
' The switch-profiles parse NEVER reads is_admin (the
' field stays its false default — kept, faithfully).

' fetchSwitchProfiles' id read: the primitive's CONTENT
' through toIntOrNull — an Int/Long or an integer-text
' string only. A fractional number (whose content reads
' "2.5", or "2.0") does NOT parse and the element is
' skipped; hmIntOrInvalid would truncate it instead.
function pfIdOrInvalid(v as dynamic) as dynamic
    if v = invalid then return invalid
    t = rkType(v)
    if t = "Integer" or t = "LongInteger" then return int(v)
    if t = "String" or t = "roString"
        if hmIsIntText(v) then return int(val(v))
    end if
    return invalid
end function

function pfParseOneProfile(v as dynamic) as object
    ' -> the profile AA, or invalid when the element lacks
    ' an Int-parseable id or a string name (Android skips
    ' the element).
    if rkType(v) <> "roAssociativeArray" then return invalid
    idv = pfIdOrInvalid(v.id)
    if idv = invalid then return invalid
    nameEl = v.name
    if nameEl = invalid then return invalid
    nt = rkType(nameEl)
    if nt = "roAssociativeArray" or nt = "roArray" then return invalid
    out = {
        id: int(idv), idStr: iplIntStr(int(idv)), name: hmPrimStr(nameEl),
        avatarColor: "", avatarUrl: "", isAdmin: false,
        needs: "", active: false, guest: false
    }
    ac = v.avatar_color
    if ac <> invalid and rkType(ac) <> "roAssociativeArray" and rkType(ac) <> "roArray"
        out.avatarColor = hmPrimStr(ac)
    end if
    au = v.avatar_url
    if au <> invalid and rkType(au) <> "roAssociativeArray" and rkType(au) <> "roArray"
        out.avatarUrl = hmPrimStr(au)
    end if
    nd = v.needs
    if nd <> invalid and rkType(nd) <> "roAssociativeArray" and rkType(nd) <> "roArray"
        out.needs = hmPrimStr(nd)
    end if
    out.active = hmBoolStrict(v.active)
    out.guest = hmBoolStrict(v.guest)
    return out
end function

' fetchSwitchProfiles' success read: a missing or
' non-array "profiles" is an EMPTY list, not an error.
function pfParseSwitchProfiles(data as dynamic) as object
    out = []
    if rkType(data) <> "roAssociativeArray" then return out
    if rkType(data.profiles) <> "roArray" then return out
    for each el in data.profiles
        p = pfParseOneProfile(el)
        if p <> invalid then out.Push(p)
    end for
    return out
end function

' WhoIsWatching's and the sheet's choice rule: a PIN /
' password profile, or an admin, goes through the
' credential step; everyone else signs in at once.
function pfNeedsCredential(p as object) as boolean
    return p.needs <> "" or p.isAdmin
end function

' Which credential the step asks for: the password entry
' for needs == "password", the PIN pad otherwise (admins
' included).
function pfCredentialKind(p as object) as string
    if p.needs = "password" then return "password"
    return "pin"
end function

' PickerFocus.target: the active profile's index, else
' the first tile; -1 for an empty list.
function pfPickerTarget(profiles as object) as integer
    if profiles.count() = 0 then return -1
    for i = 0 to profiles.count() - 1
        if profiles[i].active then return i
    end for
    return 0
end function

' ProfileGate.launch: how a launch begins. "in": straight to
' Home as the profile this Roku is on. "last": sign in as
' it, its PIN asked for when it has one. "ask": the
' "Who's watching?" picker. auto is Settings' "Sign in
' automatically"; pinSkippedFor the profile that chose not
' to be asked for its PIN here; openProfile the last
' profile, if it had no PIN when it was picked.
function pfLaunch(pickedThisLaunch as boolean, auto as boolean, last as string, pinSkippedFor as string, openProfile as string) as string
    if pickedThisLaunch then return "in"
    if not auto then return "ask"
    if last <> "" and (last = pinSkippedFor or last = openProfile) then return "in"
    return "last"
end function

' the profile a "last" launch signs in as, or invalid
function pfProfileById(profiles as object, idStr as string) as dynamic
    if idStr = "" then return invalid
    for each p in profiles
        if p.idStr = idStr then return p
    end for
    return invalid
end function

' switchProfile's hand-built body: profile_id always;
' pin / password only when non-blank.
function pfSwitchBody(profileId as integer, pin as string, password as string) as string
    out = "{""profile_id"":" + iplIntStr(profileId)
    if hmTrim(pin) <> ""
        out = out + ",""pin"":" + vxEscapeJsonString(pin)
    end if
    if hmTrim(password) <> ""
        out = out + ",""password"":" + vxEscapeJsonString(password)
    end if
    return out + "}"
end function

' switchProfile's success read: success must be the
' STRING "true"; the profile comes from the body's
' profile object (id falls back to the requested one,
' name to ""), active = true. Returns the profile AA, or
' invalid when the body does not carry success.
function pfParseSwitchResult(data as dynamic, requestedId as integer) as object
    if rkType(data) <> "roAssociativeArray" then return invalid
    if hmPrimStr(data.success) <> "true" then return invalid
    out = {
        id: requestedId, idStr: iplIntStr(requestedId), name: "",
        avatarColor: "", avatarUrl: "", isAdmin: false,
        needs: "", active: true, guest: false
    }
    p = data.profile
    if rkType(p) = "roAssociativeArray"
        idv = pfIdOrInvalid(p.id)
        if idv <> invalid
            out.id = int(idv)
            out.idStr = iplIntStr(int(idv))
        end if
        out.name = hmPrimStr(p.name)
        out.avatarColor = hmStrOrNull(p.avatar_color)
        out.avatarUrl = hmStrOrNull(p.avatar_url)
        out.guest = hmBoolStrict(p.guest)
    end if
    return out
end function

' switchProfile's failure read: the body's message, else
' its error, else "Could not switch profile (HTTP n)".
function pfSwitchError(data as dynamic, code as integer) as string
    if rkType(data) = "roAssociativeArray"
        msg = hmStrOrNull(data.message)
        if msg <> "" then return msg
        errText = hmStrOrNull(data.error)
        if errText <> "" then return errText
    end if
    return "Could not switch profile (HTTP " + iplIntStr(code) + ")"
end function

' The other profiles for the sheet's SWITCH PROFILE
' section: everyone but the PAIRED RECORD's profile
' (PlayerShell filters id != record.profileId, a string
' compare) — NOT everyone but the list's active flag;
' the two can disagree.
function pfOthers(profiles as object, currentProfileId as string) as object
    out = []
    for each p in profiles
        if p.idStr <> currentProfileId then out.Push(p)
    end for
    return out
end function

' The active profile in a switch-profiles list (the
' sheet's hero / the shell's isGuest source when the /me
' read has not landed).
function pfActive(profiles as object) as object
    for each p in profiles
        if p.active then return p
    end for
    return invalid
end function

' ------------------------------------------------------------ gate row geometry
' ProfilePicker's LazyRow on the TV face: tile columns
' 190 dp wide, spacedBy 34 dp — 380 px columns on a
' 448 px pitch across the 1920 frame. The row is one
' group translated by the shift pfGateRowShift returns:
' centered when the whole row fits (Android's picker
' column is centered and a short row reads centered),
' otherwise the least shift from the current one that
' leaves the focused tile fully on screen — the lazy
' row's scroll-into-view — clamped so the row's own
' ends never pass the frame's.

function pfGateRowTotal(count as integer) as integer
    if count <= 0 then return 0
    return count * 380 + (count - 1) * 68
end function

function pfGateRowShift(focusIdx as integer, count as integer, shift as integer) as integer
    total = pfGateRowTotal(count)
    if total <= 1920 then return (1920 - total) \ 2
    if focusIdx < 0 then focusIdx = 0
    if focusIdx > count - 1 then focusIdx = count - 1
    tileLeft = shift + focusIdx * 448
    if tileLeft < 0
        shift = -(focusIdx * 448)
    else if tileLeft + 380 > 1920
        shift = 1920 - (focusIdx * 448 + 380)
    end if
    minShift = 1920 - total
    if shift < minShift then shift = minShift
    if shift > 0 then shift = 0
    return shift
end function

' A gate tile's artwork address (WhoIsWatching's
' ProfileAvatarCircle read): the profile's own avatar_url
' resolved against the server, else the server's
' generated avatar for the profile (PlayerArtwork
' .profileAvatar) — the chain applyAvatar runs for the
' shell's own avatar.
function pfGateAvatarUrl(baseUrl as string, p as object) as string
    if p.avatarUrl <> "" then return hmResolveArtwork(baseUrl, p.avatarUrl)
    return baseUrl + "/api/profiles/" + p.idStr + "/avatar"
end function

' ------------------------------------------------------------ picker backdrop (ProfilePicker.kt PickerBackdrop)
'
' Android: family = movies with a content rating in
' {G, PG, TV-G, TV-Y, TV-Y7, TV-PG} AND a backdrop, shuffled,
' take 8, crossfaded behind the picker. The crossfade and
' the zoom drift are motion; per the standing no-motion
' rule the port renders the END STATE: the first pick, full
' frame. DIVERGENCE (selection): Android shuffles before
' taking, so its first visible pick is random; the port
' takes the first family movie in catalog order —
' deterministic, and the same set of candidates. The URL
' is PlayerArtwork.movieBackdrop(id, width = 300): on TV
' largeScreen is set, so w() asks for 300 * 3 / 2 = 450.
function pfPickerBackdropUrl(data as dynamic, baseUrl as string) as string
    ' read straight off the catalog's positional rows, stopping at
    ' the first fit: decoding the whole catalog here, on the render
    ' thread, timed out the watchdog on the first launch after an
    ' install (no home snapshot yet, Dec 13 2026)
    if data = invalid or rkType(data) <> "roAssociativeArray" then return ""
    rows = data.movies
    if rows = invalid or rkType(rows) <> "roArray" then return ""
    fields = invalid
    if data.fields <> invalid and rkType(data.fields) = "roAssociativeArray" then fields = data.fields.movie
    iId = pfFieldIndex(fields, "id", 0)
    iRating = pfFieldIndex(fields, "content_rating", 4)
    iBackdrop = pfFieldIndex(fields, "has_backdrop", 9)
    family = { "G": true, "PG": true, "TV-G": true, "TV-Y": true, "TV-Y7": true, "TV-PG": true }
    for each row in rows
        if row <> invalid and rkType(row) = "roArray" and row.Count() > iBackdrop and row.Count() > iRating
            if hmBoolOrDef(row[iBackdrop], false) or hmIntOrDef(row[iBackdrop], 0) = 1
                r = hmTrim(hmPrimStr(row[iRating]))
                if family.DoesExist(r) then return hmMovieBackdropW(baseUrl, hmIntOrDef(row[iId], 0), 450)
            end if
        end if
    end for
    return ""
end function

function pfFieldIndex(fields as dynamic, name as string, fallback as integer) as integer
    if fields = invalid or rkType(fields) <> "roArray" then return fallback
    for i = 0 to fields.Count() - 1
        if hmPrimStr(fields[i]) = name then return i
    end for
    return fallback
end function
