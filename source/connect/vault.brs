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

function vaultHasRecord() as boolean
    sec = vaultSection()
    if sec = invalid then return false
    return vaultReadString(sec, "lookup_id") <> ""
end function

' Unpair: delete every vault key (Android's clear() deletes the
' encrypted file; there is no server call for unpairing).
function vaultClear() as boolean
    sec = vaultSection()
    if sec = invalid then return false
    return vaultDeleteAll(sec)
end function
