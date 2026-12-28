' vault.brs — paired-server storage, the Roku counterpart of
' Android's KeystoreServerVault + PairedServerRecord
' (core/storage). Same record, same fields:
'
'   lookup_id, server_pubkey, cert_fingerprint_sha256,
'   candidate_addresses, last_working_base_url, device_token,
'   server_name, profile_id, profile_name
'
' STORAGE DIFFERENCE (parity flag F3 in docs/api-parity-
' inventory.md): Android encrypts this record at rest with an
' Android Keystore AES-256-GCM key and never writes plaintext
' preferences. Roku has NO equivalent: there is no channel-accessible
' keystore and no at-rest encryption API for registry data. The
' registry section used here ("soulsync") is per-channel sandboxed —
' only this channel, signed with the same developer key, can read it
' — but the values are plaintext inside that sandbox. That is the
' platform's storage model, not a choice this file can undo; it is
' recorded here so the difference is deliberate and visible.
'
' lookup_id and device_token are SECRETS: never log them, never put
' them in URLs, never surface them outside this module's callers.
'
' candidate_addresses is stored as one registry string with the
' URLs joined by chr(10) (URLs never contain a newline), which
' keeps the record to a fixed key set and one Flush per save.
'
' All functions fail soft (BrightScript has no exceptions): save
' and clear return boolean, load returns the record AA or invalid
' when nothing is paired (or the registry is unavailable, e.g. the
' desktop test harness, which has no roRegistrySection).

function vaultSection() as object
    return CreateObject("roRegistrySection", "soulsync")
end function

function vaultKeys() as object
    return ["lookup_id", "server_pubkey", "cert_fingerprint_sha256", "candidate_addresses", "last_working_base_url", "device_token", "server_name", "profile_id", "profile_name"]
end function

function vaultReadString(sec as object, key as string) as string
    v = sec.Read(key)
    if v = invalid then return ""
    return v
end function

' Delete every vault key and Flush the deletions. Shared by
' vaultSave's rollback and vaultClear. Returns true only when
' every delete and the Flush succeeded.
function vaultDeleteAll(sec as object) as boolean
    ok = true
    for each k in vaultKeys()
        if sec.Exists(k)
            if not sec.Delete(k) then ok = false
        end if
    end for
    if not sec.Flush() then ok = false
    return ok
end function

' Save a paired-server record AA with the PairedServerRecord field
' names above (candidate_addresses as an roArray of URL strings;
' server_name may be absent). ATOMIC from the caller's point of
' view: returns true only when every write and the final Flush
' succeeded; on ANY failure the save rolls back — all 9 keys are
' deleted and the deletions flushed — so a partial record is never
' left behind for a later vaultLoad to trip over.
function vaultSave(record as object) as boolean
    ' a demo never touches a real pairing
    if vaultDemoOn() then return true
    sec = vaultSection()
    if sec = invalid then return false

    addresses = ""
    if record.DoesExist("candidate_addresses") and record.candidate_addresses <> invalid
        parts = []
        for each u in record.candidate_addresses
            parts.Push(u)
        end for
        addresses = vxJoin(parts, chr(10))
    end if

    ok = true
    if not sec.Write("lookup_id", record.lookup_id) then ok = false
    if not sec.Write("server_pubkey", record.server_pubkey) then ok = false
    if not sec.Write("cert_fingerprint_sha256", record.cert_fingerprint_sha256) then ok = false
    if not sec.Write("candidate_addresses", addresses) then ok = false
    if not sec.Write("last_working_base_url", record.last_working_base_url) then ok = false
    if not sec.Write("device_token", record.device_token) then ok = false
    serverName = ""
    if record.DoesExist("server_name") and record.server_name <> invalid then serverName = record.server_name
    if not sec.Write("server_name", serverName) then ok = false
    if not sec.Write("profile_id", record.profile_id) then ok = false
    if not sec.Write("profile_name", record.profile_name) then ok = false
    if ok and not sec.Flush() then ok = false
    if not ok
        vaultDeleteAll(sec)
        return false
    end if
    return true
end function

' Load the paired-server record, or invalid when no server is
' paired. A record counts as paired only when BOTH lookup_id and
' device_token are non-empty — anything less is a torn or legacy
' record, not a usable pairing. candidate_addresses comes back
' as an roArray of URL strings (empty when none were stored).
function vaultLoad() as object
    if vaultDemoOn() then return vaultDemoRecord()
    sec = vaultSection()
    if sec = invalid then return invalid

    lookupId = vaultReadString(sec, "lookup_id")
    if lookupId = "" then return invalid
    deviceToken = vaultReadString(sec, "device_token")
    if deviceToken = "" then return invalid

    addresses = []
    joined = vaultReadString(sec, "candidate_addresses")
    if joined <> ""
        for each u in joined.split(chr(10))
            addresses.Push(u)
        end for
    end if

    record = {
        lookup_id: lookupId,
        server_pubkey: vaultReadString(sec, "server_pubkey"),
        cert_fingerprint_sha256: vaultReadString(sec, "cert_fingerprint_sha256"),
        candidate_addresses: addresses,
        last_working_base_url: vaultReadString(sec, "last_working_base_url"),
        device_token: deviceToken,
        profile_id: vaultReadString(sec, "profile_id"),
        profile_name: vaultReadString(sec, "profile_name")
    }
    serverName = vaultReadString(sec, "server_name")
    if serverName <> "" then record.server_name = serverName
    return record
end function

' "Try the demo" (components/tasks/DemoServerTask.brs): the app is paired with
' the server inside itself. nothing of it is written over a real pairing
function vaultDemoOn() as boolean
    if m.global = invalid then return false
    if not m.global.hasField("demo") then return false
    return m.global.demo = true
end function

' the demo stays the demo after a restart, until somebody leaves it
function vaultDemoKept() as boolean
    sec = vaultSection()
    if sec = invalid then return false
    return vaultReadString(sec, "demo") = "on"
end function

sub vaultKeepDemo(on as boolean)
    sec = vaultSection()
    if sec = invalid then return
    if on then sec.Write("demo", "on") else sec.Delete("demo")
    sec.Flush()
end sub

function vaultDemoPort() as integer
    return 54880
end function

function vaultDemoRecord() as object
    base = "http://127.0.0.1:" + vaultDemoPort().toStr()
    return {
        lookup_id: "demo",
        server_pubkey: "",
        cert_fingerprint_sha256: "",
        candidate_addresses: [base],
        last_working_base_url: base,
        device_token: "demo",
        profile_id: "1",
        profile_name: "Demo",
        server_name: "SoulSync demo"
    }
end function

function vaultHasRecord() as boolean
    sec = vaultSection()
    if sec = invalid then return false
    return vaultReadString(sec, "lookup_id") <> ""
end function

' Unpair: delete every vault key (Android's clear() deletes the
' encrypted file; there is no server call for unpairing).
function vaultClear() as boolean
    if vaultDemoOn() then return true
    sec = vaultSection()
    if sec = invalid then return false
    return vaultDeleteAll(sec)
end function

' ---------------------------------------------------------------
' The persistent Home-layout screen id.
'
' Translation of PlayerDevicePrefs.layoutDeviceId
' (PlayerDevicePrefs.kt, Android main dece11d): an install makes
' its layout device id once and keeps it forever. Android's form
' is "android-tv-"/"android-phone-" + 12 UUID hex chars; Roku's
' settled form is "roku-" + 16 hex chars (a Roku decision, kept).
' The server contract (SoulSync core/player/home_layout.py): "a
' screen is a device id the player makes once and keeps" — the id
' keys this screen's private home-layout row (fetch / save /
' reset all carry it), and it must satisfy the server's rule
' ^[A-Za-z0-9_-]{8,64}$. Roku's is "roku-" + 16 lowercase hex
' chars from the Connect crypto entropy pool (hpkeMintFreshSeed
' — the same gathered-entropy SHA-256 pool the pairing ephemeral
' keys come from; see hpke.brs for the accepted no-CSPRNG
' limitation).
'
' The id lives under its OWN registry key, deliberately NOT one
' of the 9 pairing-record keys above: it is this screen's
' identity, not part of the pairing, so vaultClear() must NOT
' delete it — unpairing and re-pairing the same server keeps the
' screen's layout row, exactly like "makes once and keeps" says.
' ---------------------------------------------------------------

function vaultScreenIdKey() as string
    return "home_layout_screen_id"
end function

function vaultIsScreenId(s as string) as boolean
    if len(s) <> 21 then return false
    if left(s, 5) <> "roku-" then return false
    for i = 6 to 21
        c = mid(s, i, 1)
        if (c < "0" or c > "9") and (c < "a" or c > "f") then return false
    end for
    return true
end function

' Return the stored screen id, generating and persisting one on
' first use. The persist is a checked Write + Flush. If the
' persist fails the generated id is still returned for this
' session (the next launch will mint another and retry the
' persist — a forked private layout row is the worst case, and
' only until a persist lands). Returns "" only when no entropy
' is available at all; callers must treat "" as "no screen id"
' and skip layout calls that require one.
function vaultScreenId() as string
    sec = vaultSection()
    if sec <> invalid
        existing = vaultReadString(sec, vaultScreenIdKey())
        if vaultIsScreenId(existing) then return existing
    end if
    bytes = hpkeMintFreshSeed(0, cxNewByteArray())
    if bytes = invalid or bytes.Count() < 8 then return ""
    id = "roku-" + left(cxHexEncode(bytes), 16)
    if sec <> invalid
        wrote = sec.Write(vaultScreenIdKey(), id)
        flushed = sec.Flush()
        ' Checked, per the header: a failed persist is not fatal
        ' to this session's id, it just is not durable yet.
        if not (wrote and flushed)
            ' fall through and return the session id
        end if
    end if
    return id
end function

' ------------------------------------------------------------ a friend's place

' Visiting a friend's server (soulsync core/friends/place.py): while
' MainScene's m.global.visit names one, a page's address is
' <server>/api/friends/<id>, so every title, song and picture it asks for
' is the friend's, under an address of its own. It lasts as long as the
' channel is open: a fresh start is always your own server. It is never
' part of the saved pairing.

' the friend this component is at, 0 at home
function vaultVisitId() as integer
    if m.global = invalid then return 0
    if not m.global.hasField("visit") then return 0
    v = m.global.visit
    if v = invalid or type(v) <> "roAssociativeArray" then return 0
    if v.id = invalid then return 0
    return v.id
end function

' the paired server's address, with no slash at its end
function vaultHomeBase(record as object) as string
    base = record.last_working_base_url
    while right(base, 1) = "/"
        base = left(base, len(base) - 1)
    end while
    return base
end function

' where the pages ask: the paired server, or the friend being visited
function vaultPlaceBase(record as object) as string
    return vtBase(vaultHomeBase(record), vaultVisitId())
end function

function vtBase(home as string, friendId as integer) as string
    if home = "" or friendId <= 0 then return home
    return home + "/api/friends/" + friendId.toStr()
end function

' the server a base belongs to: itself, or without its visit
function vtHomeOf(base as string) as string
    at = instr(1, base, "/api/friends/")
    if at = 0 then return base
    return left(base, at - 1)
end function

' the base to ask for one path from: your own things (settings, alerts,
' home layout, the weather, your account) go home from a visit. anything
' else stays the friend's to answer, and what they don't share is a 404:
' your own podcasts or listening stats sent home would come back as if they
' were theirs, and play by the wrong numbers. the app keeps the same list in
' VisitPaths.kt
function vtBaseFor(base as string, path as string) as string
    home = vtHomeOf(base)
    if home = base or not vtIsOwn(path) then return base
    return home
end function

function vtIsOwn(path as string) as boolean
    p = path
    q = instr(1, p, "?")
    if q > 0 then p = left(p, q - 1)
    ' a play kept at home has counted
    if p = "/api/library/log-play/eligible" then return true
    for each own in ["/api/player/settings", "/api/player/setup", "/api/player/notifications", "/api/player/home-layout", "/api/player/page-layout", "/api/devices", "/api/profiles", "/api/weather", "/api/sides", "/api/friends", "/api/friend-servers", "/api/image-proxy", "/api/games"]
        if p = own or left(p, len(own) + 1) = own + "/" then return true
    end for
    return false
end function

' ------------------------------------------------------ copies from a friend

' "Copy to our server" on a friend's titles (soulsync
' api/friend_copies.py): an admin's, while the friend allows it.
' MainScene asks your own server on arriving and keeps the answer in
' m.global.visit.copies, {movie, episode, track: true}

function vtCopyPath(friendId as integer) as string
    return "/api/friend-servers/" + friendId.toStr() + "/copies"
end function

' the answer as {movie: true, ...}: empty while the friend allows none, and
' for anyone but an admin (a 403 has no data)
function vtCopyKinds(data as dynamic) as object
    out = {}
    if data = invalid or type(data) <> "roAssociativeArray" then return out
    if data.copies <> "ask" and data.copies <> "auto" then return out
    if data.kinds = invalid or type(data.kinds) <> "roArray" then return out
    for each kind in data.kinds
        out[kind] = true
    end for
    return out
end function

' a show comes as its episodes, an album as its songs
function vtCopyOffers(kinds as dynamic, kind as string) as boolean
    if kinds = invalid then return false
    want = kind
    if kind = "show" then want = "episode"
    if kind = "album" then want = "track"
    return kinds.DoesExist(want)
end function

' what to call the friend being visited
function vaultFriendName() as string
    if vaultVisitId() = 0 then return "Your friend"
    if m.global.visit.name = invalid or m.global.visit.name.Trim() = "" then return "Your friend"
    return m.global.visit.name.Trim()
end function

function vaultCanCopy(kind as string) as boolean
    if vaultVisitId() = 0 then return false
    return vtCopyOffers(m.global.visit.copies, kind)
end function

' season: -1 for all of it
function vtCopyBody(kind as string, id as string, season as integer) as string
    out = "{" + chr(34) + "kind" + chr(34) + ":" + chr(34) + kind + chr(34) + "," + chr(34) + "id" + chr(34) + ":" + chr(34) + id + chr(34)
    if season >= 0 then out = out + "," + chr(34) + "season" + chr(34) + ":" + season.toStr()
    return out + "}"
end function

function vtCopyKey(kind as string, id as string, season as integer) as string
    return kind + ":" + id + ":" + season.toStr()
end function

' what the button says once your server has answered
function vtCopyWord(outcome as string, data as dynamic, friend as string) as string
    if outcome <> "success" or data = invalid then return "Couldn't ask · try again"
    if data.started <> invalid and data.started > 0 then return "Copying to our server"
    if data.asked <> invalid and data.asked > 0 then return "Asked " + friend
    if data.refused <> invalid and data.refused > 0 then return friend + " said no"
    return "On your server already"
end function

' the button for one thing: words is the page's own {key: state}. a whole
' show asks twice, so one stray press never asks for all of it
function vtCopyDef(words as object, kind as string, id as string, season as integer, label as string) as object
    key = vtCopyKey(kind, id, season)
    st = ""
    if words.DoesExist(key) then st = words[key]
    if st = "" then return { label: label, icon: "download", active: false }
    if st = "sure" then return { label: "Copy every episode?", icon: "download", active: false }
    if st = "asking" then return { label: "Asking…", icon: "download", active: false }
    if vtCopyAgain(st) then return { label: st, icon: "download", active: false }
    return { label: st, icon: "check", active: true }
end function

function vtCopyAgain(st as string) as boolean
    return st = "" or st = "sure" or left(st, 11) = "Couldn't as"
end function

' a press: the state to show next, and whether to send
function vtCopyPress(words as object, kind as string, id as string, season as integer) as object
    key = vtCopyKey(kind, id, season)
    st = ""
    if words.DoesExist(key) then st = words[key]
    if not vtCopyAgain(st) then return { state: st, send: false }
    if kind = "show" and season < 0 and st = "" then return { state: "sure", send: false }
    return { state: "asking", send: true }
end function

' beside a row of titles: whose library they are in
function vaultLibraryCaption() as string
    if vaultVisitId() = 0 then return "· In Your Library"
    who = ""
    if m.global.visit.name <> invalid then who = m.global.visit.name.Trim()
    if who = "" then return "· In Their Library"
    return "· On " + who
end function
