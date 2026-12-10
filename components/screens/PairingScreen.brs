' PairingScreen — SoulSync Connect pairing, a 1:1 port of the Android
' feature/pairing flow (PairingScreen.kt + PairingViewModel.kt):
'
'   CodeEntry -> ConfirmFingerprint -> ProfilePick -> Paired
'
' Same steps, same words, same error messages as the Android TV app.
'
' CLIENT-LAYER ISOLATION: every call into the Connect client layer
' lives behind exactly one function in this file, so a changed
' interface is a one-place rewire:
'   parsePairingCode()      - pcParse() (source/connect/pairingcode.brs)
'   startLookup()           - RendezvousTask (components/tasks/)
'   startAdmit()            - AdmitTask operations "probe" (per
'                             candidate), then ONE "redeem", then
'                             "profiles", chained by this screen
'   startPick()             - AdmitTask operation "pick"
'   persistPairedRecord()   - vaultSave() (source/connect/vault.brs)
'
' Real task interfaces (RendezvousTask.xml / AdmitTask.xml):
'   RendezvousTask: in  codeHash (string, SHA-256 hex of the code —
'                       the raw code NEVER enters the task), baseUrl,
'                       mode ("lookup" | "status")
'                   out outcome ("verified" | "unreachable" |
'                       "rate_limited" | "version_mismatch" |
'                       "status_ok"), userMessage, failureReason,
'                       retryAfterSeconds (int), sealedAnswer,
'                       answer (verified-answer AA from verifier.brs:
'                       lookup_id, dns_id, fingerprint,
'                       formatted_fingerprint, server_pubkey,
'                       server_pubkey_hex, cert_fingerprint,
'                       addresses[], server_name?)
'   AdmitTask:      in  operation ("probe" | "redeem" | "profiles"
'                       | "pick"), baseUrl (ONE candidate address —
'                       this screen probes answer.addresses in
'                       LAN-then-WAN order and redeems exactly once,
'                       against the first candidate that probes
'                       alive), certFingerprint, code (raw code,
'                       redeem only), deviceName, token (unprofiled
'                       token), profileId (string, passed through
'                       unchanged), pin, password
'                   out outcome ("alive" | "dead" for probe;
'                       "success" | "expired" |
'                       "invalid_credentials" | "failed"), message,
'                       probeAlive, deviceToken, deviceId,
'                       pickSeconds, profiles (AA[]: id, name,
'                       needs, avatar_color, avatar_url),
'                       pickedProfileId, pickedProfileName,
'                       pinningMode
' Tasks are started with control = "RUN" and report through "outcome".
' If a task component does not exist yet, creation fails and the flow
' falls back to the same unreachable error Android shows, never a dead end.

sub init()
    m.codeGroup = m.top.findNode("codeGroup")
    m.fingerprintGroup = m.top.findNode("fingerprintGroup")
    m.profileGroup = m.top.findNode("profileGroup")
    m.credGroup = m.top.findNode("credGroup")
    m.pairedGroup = m.top.findNode("pairedGroup")

    m.noticeLabel = m.top.findNode("noticeLabel")

    m.codeKeyboard = m.top.findNode("codeKeyboard")
    m.codeBox = keyboardTextBox(m.codeKeyboard)
    m.codeError = m.top.findNode("codeError")
    m.continueBtn = m.top.findNode("continueBtn")
    m.continueBtnBg = m.top.findNode("continueBtnBg")
    m.continueBtnLabel = m.top.findNode("continueBtnLabel")
    m.continueSpinner = m.top.findNode("continueSpinner")

    m.fpServerName = m.top.findNode("fpServerName")
    m.fpValue = m.top.findNode("fpValue")
    m.fpError = m.top.findNode("fpError")
    m.doesntBtn = m.top.findNode("doesntBtn")
    m.doesntBtnBg = m.top.findNode("doesntBtnBg")
    m.doesntBtnLabel = m.top.findNode("doesntBtnLabel")
    m.matchesBtn = m.top.findNode("matchesBtn")
    m.matchesBtnBg = m.top.findNode("matchesBtnBg")
    m.matchesBtnLabel = m.top.findNode("matchesBtnLabel")
    m.matchesSpinner = m.top.findNode("matchesSpinner")

    m.profileError = m.top.findNode("profileError")
    m.profileRows = m.top.findNode("profileRows")
    m.profileSpinner = m.top.findNode("profileSpinner")
    m.profileEmpty = m.top.findNode("profileEmpty")
    m.profileEmptyBtn = m.top.findNode("profileEmptyBtn")
    m.profileEmptyBtnBg = m.top.findNode("profileEmptyBtnBg")

    m.credTitle = m.top.findNode("credTitle")
    m.credCaption = m.top.findNode("credCaption")
    m.credKeyboard = m.top.findNode("credKeyboard")
    m.credBox = keyboardTextBox(m.credKeyboard)
    m.credError = m.top.findNode("credError")
    m.cancelBtn = m.top.findNode("cancelBtn")
    m.cancelBtnBg = m.top.findNode("cancelBtnBg")
    m.cancelBtnLabel = m.top.findNode("cancelBtnLabel")
    m.unlockBtn = m.top.findNode("unlockBtn")
    m.unlockBtnBg = m.top.findNode("unlockBtnBg")
    m.unlockBtnLabel = m.top.findNode("unlockBtnLabel")

    m.pairedSpinner = m.top.findNode("pairedSpinner")

    ' State (mirrors PairingStep in PairingViewModel.kt)
    m.state = "code"          ' code | fingerprint | profiles | paired
    m.busy = false
    m.codeRaw = ""            ' normalized code (no dashes, uppercase)
    m.codeHash = ""           ' SHA-256 hex of the code (from pcParse)
    m.reformatting = false
    m.answer = invalid        ' VerifiedServerAnswer as an AA
    m.baseUrl = ""
    m.unprofiledToken = ""
    m.profiles = []
    m.profilesEmpty = false
    m.profileFocus = 0
    m.rowWindow = 0
    m.rowNodes = []
    m.selectedProfile = invalid
    m.credOpen = false

    if m.codeBox <> invalid
        m.codeBox.hintText = "XXXX-XXXX-XXXX-XXXX"
        m.codeBox.maxTextLength = 19
        m.codeBox.observeField("text", "onCodeTextChanged")
    end if
    if m.credBox <> invalid
        m.credBox.secureMode = true
        m.credBox.observeField("text", "onCredTextChanged")
    end if

    for each btn in [m.continueBtn, m.doesntBtn, m.matchesBtn, m.cancelBtn, m.unlockBtn, m.profileEmptyBtn]
        btn.observeField("focusedChild", "onFocusChanged")
    end for
    m.top.observeField("focusedChild", "onScreenFocus")

    if m.top.noticeBanner <> invalid and m.top.noticeBanner <> ""
        m.noticeLabel.text = m.top.noticeBanner
        m.noticeLabel.visible = true
    end if

    showState("code")
end sub

' ---------------------------------------------------------------- helpers

function keyboardTextBox(keyboard as object) as dynamic
    ' Keyboard-family nodes expose their TextEditBox through the
    ' textEditBox field (the pattern the original stub used).
    if keyboard = invalid then return invalid
    tbox = keyboard.textEditBox
    if tbox = invalid then tbox = keyboard.findNode("textEditBox")
    return tbox
end function

sub setError(label as object, message as dynamic)
    if message = invalid or message = ""
        label.visible = false
        label.text = ""
    else
        label.text = message
        label.visible = true
    end if
end sub

sub showState(state as string)
    m.state = state
    m.codeGroup.visible = (state = "code")
    m.fingerprintGroup.visible = (state = "fingerprint")
    m.profileGroup.visible = (state = "profiles")
    m.pairedGroup.visible = (state = "paired")
    if state = "paired"
        m.pairedGroup.setFocus(true)
    else if state = "code"
        m.codeKeyboard.setFocus(true)
    else if state = "fingerprint"
        m.matchesBtn.setFocus(true)
    else if state = "profiles"
        if m.profilesEmpty
            m.profileEmptyBtn.setFocus(true)
        else
            focusProfileRow(m.profileFocus)
        end if
    end if
    refreshStyles()
end sub

sub setBusy(busy as boolean)
    m.busy = busy
    if busy
        if m.state = "code"
            m.continueSpinner.visible = true
            m.continueBtnLabel.visible = false
        else if m.state = "fingerprint"
            m.matchesSpinner.visible = true
            m.matchesBtnLabel.visible = false
        else if m.state = "profiles"
            m.profileSpinner.visible = true
        end if
    else
        m.continueSpinner.visible = false
        m.continueBtnLabel.visible = true
        m.matchesSpinner.visible = false
        m.matchesBtnLabel.visible = true
        m.profileSpinner.visible = false
    end if
    refreshStyles()
end sub

sub onScreenFocus()
    ' MainScene hands focus to this whole screen; forward it to the
    ' current state's primary control.
    if not m.top.hasFocus() then return
    if m.credOpen
        m.credKeyboard.setFocus(true)
    else if m.state = "code"
        m.codeKeyboard.setFocus(true)
    else if m.state = "fingerprint"
        m.matchesBtn.setFocus(true)
    else if m.state = "profiles"
        if m.profilesEmpty
            m.profileEmptyBtn.setFocus(true)
        else
            focusProfileRow(m.profileFocus)
        end if
    end if
end sub

sub onNoticeBannerChanged()
    if m.top.noticeBanner = invalid or m.top.noticeBanner = ""
        m.noticeLabel.visible = false
        m.noticeLabel.text = ""
    else
        m.noticeLabel.text = m.top.noticeBanner
        m.noticeLabel.visible = true
    end if
end sub

sub onFocusChanged()
    refreshStyles()
end sub

' ------------------------------------------------------------- focus styles
' Android TV focus treatment is a scale/highlight from dpadFocusable;
' SceneGraph gets the same read via token color swaps.

sub refreshStyles()
    ' Continue (primary, disabled while the code is blank, like Android)
    if m.codeRaw = ""
        m.continueBtnBg.color = "0x1A1A24FF"
        m.continueBtnLabel.color = "0x9AA0AAFF"
    else if m.continueBtn.hasFocus()
        m.continueBtnBg.color = "0x1ED760FF"
        m.continueBtnLabel.color = "0x04140AFF"
    else
        m.continueBtnBg.color = "0x1DB954FF"
        m.continueBtnLabel.color = "0x04140AFF"
    end if

    ' Matches (primary)
    if m.matchesBtn.hasFocus()
        m.matchesBtnBg.color = "0x1ED760FF"
    else
        m.matchesBtnBg.color = "0x1DB954FF"
    end if

    ' Doesn't match (outlined)
    if m.doesntBtn.hasFocus()
        m.doesntBtnBg.color = "0x1E1E2EFF"
        m.doesntBtnLabel.color = "0xF4F5F7FF"
    else
        m.doesntBtnBg.color = "0x14141CFF"
        m.doesntBtnLabel.color = "0xB3B3B3FF"
    end if

    ' Unlock (primary) / Cancel (text button)
    if m.unlockBtn.hasFocus()
        m.unlockBtnBg.color = "0x1ED760FF"
    else
        m.unlockBtnBg.color = "0x1DB954FF"
    end if
    if m.cancelBtn.hasFocus()
        m.cancelBtnBg.color = "0x2A2A2AFF"
        m.cancelBtnLabel.color = "0xF4F5F7FF"
    else
        m.cancelBtnBg.color = "0x1E1E2EFF"
        m.cancelBtnLabel.color = "0xB3B3B3FF"
    end if

    ' Empty-profiles OK button (primary)
    if m.profileEmptyBtn <> invalid and m.profileEmptyBtnBg <> invalid
        if m.profileEmptyBtn.hasFocus()
            m.profileEmptyBtnBg.color = "0x1ED760FF"
        else
            m.profileEmptyBtnBg.color = "0x1DB954FF"
        end if
    end if

    refreshRowStyles()
end sub

' ------------------------------------------------------------- code entry

sub onCodeTextChanged()
    if m.reformatting then return
    if m.codeBox = invalid then return
    if m.busy
        ' Android disables the field while busy; restore the submitted text.
        m.reformatting = true
        m.codeBox.text = groupCode(m.codeRaw)
        m.reformatting = false
        return
    end if
    raw = normalizeCodeText(m.codeBox.text)
    if len(raw) > 16 then raw = left(raw, 16)
    m.codeRaw = raw
    grouped = groupCode(raw)
    if m.codeBox.text <> grouped
        m.reformatting = true
        m.codeBox.text = grouped
        m.reformatting = false
    end if
    setError(m.codeError, invalid)
    refreshStyles()
end sub

function normalizeCodeText(text as string) as string
    ' PairingCode.parse cleaning: strip dashes/spaces, uppercase, keep
    ' only characters a keyboard can produce for a code.
    out = ""
    for i = 1 to len(text)
        ch = mid(text, i, 1)
        if ch <> "-" and ch <> " "
            out = out + ucase(ch)
        end if
    end for
    return out
end function

function groupCode(raw as string) as string
    ' Display format from the Android placeholder: XXXX-XXXX-XXXX-XXXX
    out = ""
    for i = 1 to len(raw)
        if i > 1 and (i - 1) mod 4 = 0 then out = out + "-"
        out = out + mid(raw, i, 1)
    end for
    return out
end function

function parsePairingCode(raw as string) as boolean
    ' pcParse (pairingcode.brs): exactly 16 chars from the Crockford
    ' Base32 alphabet (no I, L, O, U), returning the normalized code
    ' and its SHA-256 code_hash. On success this also refreshes
    ' m.codeRaw / m.codeHash from the parse result, so what the
    ' rendezvous lookup uses is exactly what pcParse produced. The
    ' screen keeps its own error wording (submitCode below) for both
    ' pcParse failure reasons (bad_length / bad_character).
    parsed = pcParse(raw)
    if parsed = invalid or not parsed.ok then return false
    m.codeRaw = parsed.code
    m.codeHash = parsed.code_hash
    return true
end function

sub submitCode()
    if m.busy then return
    if not parsePairingCode(m.codeRaw)
        setError(m.codeError, "Enter the 16-character pairing code shown in SoulSync Settings.")
        return
    end if
    setError(m.codeError, invalid)
    setBusy(true)
    startLookup(m.codeHash)
end sub

' ------------------------------------------------------- rendezvous lookup

sub startLookup(codeHash as string)
    ' RendezvousTask owns POST /v1/lookup + HPKE open + Ed25519
    ' verify (spec/README.md). It takes ONLY the code_hash — the
    ' raw code never enters the task — plus mode "lookup".
    task = CreateObject("roSGNode", "RendezvousTask")
    if task = invalid
        onLookupOutcome("unreachable", 0, "")
        return
    end if
    m.lookupTask = task
    m.top.appendChild(task)
    task.observeField("outcome", "onLookupOutcomeField")
    task.mode = "lookup"
    task.codeHash = codeHash
    task.control = "RUN"
end sub

sub onLookupOutcomeField(event as object)
    ' Work from the node that actually fired, not the latest
    ' stored field; once its outcome is consumed the finished
    ' task node leaves the scene graph.
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid then task = m.lookupTask
    if task = invalid then return
    retry = task.retryAfterSeconds
    message = task.userMessage
    outcome = task.outcome
    if outcome = "verified" and task.answer <> invalid
        m.answer = task.answer
    end if
    m.top.removeChild(task)
    if m.lookupTask = task then m.lookupTask = invalid
    onLookupOutcome(outcome, retry, message)
end sub

sub onLookupOutcome(outcome as string, retryAfterSeconds as integer, userMessage as string)
    ' Outcome mapping, RendezvousTask -> screen states:
    '   verified         -> fingerprint state
    '   rate_limited     -> code state, "too many attempts" error
    '   version_mismatch -> code state, update-the-app error
    '   unreachable (and anything else) -> code state, collapsed
    '                       "couldn't reach" error (no existence oracle)
    setBusy(false)
    if outcome = "verified" and m.answer = invalid then outcome = "unreachable"
    if outcome = "verified"
        ' -> ConfirmFingerprint
        name = ""
        if m.answer <> invalid and m.answer.DoesExist("server_name") and m.answer.server_name <> invalid then name = m.answer.server_name
        if name <> ""
            m.fpServerName.text = name
            m.fpServerName.visible = true
        else
            m.fpServerName.visible = false
        end if
        m.fpValue.text = fingerprintText()
        setError(m.fpError, invalid)
        showState("fingerprint")
    else if outcome = "rate_limited"
        ' iplIntStr, not stri(): stri() leaves a leading sign space,
        ' which would double the space after "in".
        setError(m.codeError, "Too many attempts. Try again in " + iplIntStr(retryAfterSeconds) + "s.")
        m.codeKeyboard.setFocus(true)
    else if outcome = "version_mismatch"
        if userMessage = "" then userMessage = "Please update the SoulSync app to pair with this server."
        setError(m.codeError, userMessage)
        m.codeKeyboard.setFocus(true)
    else
        if userMessage = "" then userMessage = "Couldn't reach that server with this code."
        setError(m.codeError, userMessage)
        m.codeKeyboard.setFocus(true)
    end if
end sub

function fingerprintText() as string
    ' ServerIdentity: first 12 hex chars of lookup_id, uppercase,
    ' grouped XXXX-XXXX-XXXX. The verified answer AA carries all
    ' three forms (formatted_fingerprint / fingerprint / lookup_id).
    a = m.answer
    if a = invalid then return ""
    if a.DoesExist("formatted_fingerprint") and a.formatted_fingerprint <> invalid and a.formatted_fingerprint <> ""
        return a.formatted_fingerprint
    end if
    fp = ""
    if a.DoesExist("fingerprint") and a.fingerprint <> invalid and a.fingerprint <> ""
        fp = a.fingerprint
    else if a.DoesExist("lookup_id") and a.lookup_id <> invalid
        fp = left(a.lookup_id, 12)
    end if
    return groupCode(ucase(fp))
end function

' ------------------------------------------------------------ fingerprint

sub rejectFingerprint()
    if m.busy then return
    resetToCodeEntry("Pairing cancelled because the server fingerprint did not match.")
end sub

sub confirmFingerprint()
    if m.busy then return
    setError(m.fpError, invalid)
    setBusy(true)
    startAdmit()
end sub

sub resetToCodeEntry(message as string)
    setBusy(false)
    m.credOpen = false
    m.credGroup.visible = false
    m.selectedProfile = invalid
    m.answer = invalid
    m.baseUrl = ""
    m.unprofiledToken = ""
    m.profiles = []
    m.profilesEmpty = false
    if m.profileEmpty <> invalid then m.profileEmpty.visible = false
    if m.profileEmptyBtn <> invalid then m.profileEmptyBtn.visible = false
    m.codeRaw = ""
    m.codeHash = ""
    if m.codeBox <> invalid
        m.reformatting = true
        m.codeBox.text = ""
        m.reformatting = false
    end if
    showState("code")
    setError(m.codeError, message)
end sub

' ------------------------------------------------------------------ admit

function deviceName() as string
    ' Android sends Build.MANUFACTURER + " " + Build.MODEL.
    di = CreateObject("roDeviceInfo")
    name = di.getModelDisplayName()
    if name = invalid or name = "" then name = "Roku"
    return name
end function

sub startAdmit()
    ' Android's confirmFingerprintAndRedeem (PairingViewModel) +
    ' CandidateAddressRacer.selectBestBaseUrl: classify the
    ' verified answer's candidates (iplClassifyCandidate =
    ' CandidateAddress.classifyUrl), probe the LAN group first and
    ' then the WAN/Custom group with GET /api/devices/me (alive =
    ' 2xx or 401, 2.5s per probe), take the first alive candidate,
    ' and redeem the code EXACTLY ONCE against it. The code is
    ' single-use: redeeming per candidate, as this screen used to,
    ' burned the code on the first dead-or-alive candidate and
    ' made every later candidate fail.
    '
    ' Deliberate difference from Android, timing only: the racer
    ' probes a group in PARALLEL and returns the first success in
    ' list order; this screen probes SEQUENTIALLY in the same
    ' order, so the winner is the same, but each dead candidate
    ' costs up to one 2.5s probe timeout serially where Android
    ' pays those costs concurrently.
    lan = []
    rest = []
    candidates = invalid
    if m.answer <> invalid and m.answer.DoesExist("addresses") then candidates = m.answer.addresses
    if candidates <> invalid
        for each u in candidates
            if iplClassifyCandidate(u) = "lan"
                lan.Push(u)
            else
                rest.Push(u)
            end if
        end for
    end if
    ordered = []
    for each u in lan
        ordered.Push(u)
    end for
    for each u in rest
        ordered.Push(u)
    end for
    m.admitProbeList = ordered
    m.admitProbeIndex = 0
    startProbeCandidate()
end sub

sub startProbeCandidate()
    if m.admitProbeList = invalid or m.admitProbeIndex >= m.admitProbeList.count()
        ' No candidate probed alive: collapsed to the same
        ' unreachable outcome Android shows.
        onAdmitOutcome("unreachable", "")
        return
    end if
    task = CreateObject("roSGNode", "AdmitTask")
    if task = invalid
        ' Cannot even create the probe: count this candidate as
        ' dead and move on rather than dead-ending the flow.
        m.admitProbeIndex = m.admitProbeIndex + 1
        startProbeCandidate()
        return
    end if
    m.probeTask = task
    m.top.appendChild(task)
    task.observeField("outcome", "onProbeOutcomeField")
    task.operation = "probe"
    task.baseUrl = m.admitProbeList[m.admitProbeIndex]
    if m.answer <> invalid and m.answer.DoesExist("cert_fingerprint") and m.answer.cert_fingerprint <> invalid
        task.certFingerprint = m.answer.cert_fingerprint
    end if
    task.control = "RUN"
end sub

sub onProbeOutcomeField(event as object)
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid then task = m.probeTask
    if task = invalid then return
    alive = task.probeAlive
    url = task.baseUrl
    m.top.removeChild(task)
    if m.probeTask = task then m.probeTask = invalid
    if alive
        m.baseUrl = url
        startRedeem()
    else
        m.admitProbeIndex = m.admitProbeIndex + 1
        startProbeCandidate()
    end if
end sub

sub startRedeem()
    ' THE redeem of this pairing attempt — the only one. It runs
    ' against the candidate that probed alive, never per candidate.
    task = CreateObject("roSGNode", "AdmitTask")
    if task = invalid
        onAdmitOutcome("unreachable", "")
        return
    end if
    m.redeemTask = task
    m.top.appendChild(task)
    task.observeField("outcome", "onRedeemOutcomeField")
    task.operation = "redeem"
    task.baseUrl = m.baseUrl
    task.code = m.codeRaw
    task.deviceName = deviceName()
    if m.answer <> invalid and m.answer.DoesExist("cert_fingerprint") and m.answer.cert_fingerprint <> invalid
        task.certFingerprint = m.answer.cert_fingerprint
    end if
    task.control = "RUN"
end sub

sub onRedeemOutcomeField(event as object)
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid then task = m.redeemTask
    if task = invalid then return
    outcome = task.outcome
    token = task.deviceToken
    m.top.removeChild(task)
    if m.redeemTask = task then m.redeemTask = invalid
    if outcome = "success"
        m.unprofiledToken = token
        startProfiles()
    else
        ' PairingViewModel parity: at the redeem stage EVERY
        ' non-Success outcome — including the task's "expired"
        ' (a 401 here means the code was refused) and
        ' "invalid_credentials" — collapses to CodeEntry with the
        ' unreachable message. The expired-session copy is only
        ' for UnprofiledTokenExpired at the profiles/pick stages,
        ' where a token exists that can actually expire.
        onAdmitOutcome("unreachable", "")
    end if
end sub

sub startProfiles()
    task = CreateObject("roSGNode", "AdmitTask")
    if task = invalid
        onAdmitOutcome("profilesFailed", "")
        return
    end if
    m.profilesTask = task
    m.top.appendChild(task)
    task.observeField("outcome", "onProfilesOutcomeField")
    task.operation = "profiles"
    task.baseUrl = m.baseUrl
    task.token = m.unprofiledToken
    if m.answer <> invalid and m.answer.DoesExist("cert_fingerprint") and m.answer.cert_fingerprint <> invalid
        task.certFingerprint = m.answer.cert_fingerprint
    end if
    task.control = "RUN"
end sub

sub onProfilesOutcomeField(event as object)
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid then task = m.profilesTask
    if task = invalid then return
    outcome = task.outcome
    message = task.message
    if outcome = "success" and task.profiles <> invalid then m.profiles = task.profiles
    m.top.removeChild(task)
    if m.profilesTask = task then m.profilesTask = invalid
    ' Outcome mapping, AdmitTask "profiles" -> screen admit outcomes:
    '   success             -> "profiles"
    '   expired             -> "expired"
    '   invalid_credentials -> "invalidCredentials"
    '   failed (and other)  -> "profilesFailed"
    if outcome = "success"
        onAdmitOutcome("profiles", "")
    else if outcome = "expired"
        onAdmitOutcome("expired", "")
    else if outcome = "invalid_credentials"
        onAdmitOutcome("invalidCredentials", "")
    else
        onAdmitOutcome("profilesFailed", message)
    end if
end sub

sub onAdmitOutcome(outcome as string, message as string)
    if outcome = "profiles"
        setBusy(false)
        setError(m.profileError, invalid)
        buildProfileRows()
        showState("profiles")
    else if outcome = "expired"
        resetToCodeEntryExpired()
    else if outcome = "profilesFailed" or outcome = "invalidCredentials" or outcome = "failed"
        ' Android stays on ConfirmFingerprint with this message.
        setBusy(false)
        showState("fingerprint")
        setError(m.fpError, "Could not load profiles from your SoulSync server.")
    else
        ' redeem failure / no reachable address: back to CodeEntry with
        ' the collapsed unreachable message, exactly like Android.
        resetToCodeEntry("Couldn't reach that server with this code.")
    end if
end sub

sub resetToCodeEntryExpired()
    resetToCodeEntry("Your pairing session expired. Generate a new code in SoulSync Settings.")
end sub

' ------------------------------------------------------------ profile pick

sub buildProfileRows()
    while m.profileRows.getChildCount() > 0
        m.profileRows.removeChildIndex(0)
    end while
    m.rowNodes = []
    m.profileFocus = 0
    m.rowWindow = 0
    m.profileRows.translation = [516, 466]

    ' Empty list: an explicit empty state with its own focusable
    ' OK button (below), never an empty screen with dead focus.
    m.profilesEmpty = (m.profiles.count() = 0)
    if m.profileEmpty <> invalid then m.profileEmpty.visible = m.profilesEmpty
    if m.profileEmptyBtn <> invalid then m.profileEmptyBtn.visible = m.profilesEmpty

    for i = 0 to m.profiles.count() - 1
        profile = m.profiles[i]
        row = CreateObject("roSGNode", "Group")
        row.id = "profileRow" + stri(i)
        row.translation = [0, i * 110]

        bg = CreateObject("roSGNode", "Rectangle")
        bg.width = 888
        bg.height = 92
        bg.color = "0x1A1A24FF"
        row.appendChild(bg)

        bar = CreateObject("roSGNode", "Rectangle")
        bar.translation = [28, 26]
        bar.width = 40
        bar.height = 40
        bar.color = "0x1DB954FF"
        row.appendChild(bar)

        nameLabel = CreateObject("roSGNode", "Label")
        nameLabel.translation = [92, 0]
        nameLabel.width = 560
        nameLabel.height = 92
        nameLabel.vertAlign = "center"
        nameLabel.font = "font:MediumBoldSystemFont"
        nameLabel.color = "0xF4F5F7FF"
        if profile.name <> invalid then nameLabel.text = profile.name
        row.appendChild(nameLabel)

        if profile.needs <> invalid and profile.needs <> ""
            lockLabel = CreateObject("roSGNode", "Label")
            lockLabel.translation = [620, 0]
            lockLabel.width = 240
            lockLabel.height = 92
            lockLabel.horizAlign = "right"
            lockLabel.vertAlign = "center"
            lockLabel.font = "font:SmallSystemFont"
            lockLabel.color = "0x9AA0AAFF"
            lockLabel.text = "Protected"
            row.appendChild(lockLabel)
        end if

        row.observeField("focusedChild", "onFocusChanged")
        m.profileRows.appendChild(row)
        m.rowNodes.push(row)
    end for
    refreshRowStyles()
end sub

sub returnToFingerprintFromEmpty()
    ' The empty-profiles OK/back affordance: back to the
    ' fingerprint step, where Matches can be tried again or
    ' Doesn't match cancels, exactly the choices Android leaves
    ' open after an empty pick list.
    m.profilesEmpty = false
    if m.profileEmpty <> invalid then m.profileEmpty.visible = false
    if m.profileEmptyBtn <> invalid then m.profileEmptyBtn.visible = false
    setError(m.profileError, invalid)
    showState("fingerprint")
end sub

sub focusProfileRow(index as integer)
    if m.rowNodes.count() = 0
        m.profileFocus = 0
        if m.profilesEmpty and m.profileEmptyBtn <> invalid
            m.profileEmptyBtn.setFocus(true)
        else
            m.profileGroup.setFocus(true)
        end if
        return
    end if
    if index < 0 then index = 0
    if index > m.rowNodes.count() - 1 then index = m.rowNodes.count() - 1
    m.profileFocus = index
    ' Window scroll: 4 rows visible (Android's list viewport shows a
    ' similar slice of the LazyColumn).
    if index < m.rowWindow then m.rowWindow = index
    if index > m.rowWindow + 3 then m.rowWindow = index - 3
    m.profileRows.translation = [516, 466 - m.rowWindow * 110]
    if m.rowNodes.count() > 0
        m.rowNodes[index].setFocus(true)
    else
        m.profileGroup.setFocus(true)
    end if
    refreshRowStyles()
end sub

sub refreshRowStyles()
    for i = 0 to m.rowNodes.count() - 1
        row = m.rowNodes[i]
        bg = row.getChild(0)
        if bg <> invalid
            if row.hasFocus()
                bg.color = "0x1E1E2EFF"
            else
                bg.color = "0x1A1A24FF"
            end if
        end if
    end for
end sub

sub selectProfile(index as integer)
    if m.busy then return
    if index < 0 or index >= m.profiles.count() then return
    profile = m.profiles[index]
    if profile.needs = "pin" or profile.needs = "password"
        openCredPrompt(profile)
    else
        m.selectedProfile = profile
        startPick(profile, "", "")
    end if
end sub

' ------------------------------------------------------- credential prompt

sub openCredPrompt(profile as object)
    m.selectedProfile = profile
    m.credOpen = true
    if profile.needs = "pin"
        m.credTitle.text = "Enter PIN for " + profile.name
        m.credCaption.text = "PIN"
        if m.credBox <> invalid then m.credBox.hintText = "PIN"
    else
        m.credTitle.text = "Enter password for " + profile.name
        m.credCaption.text = "Password"
        if m.credBox <> invalid then m.credBox.hintText = "Password"
    end if
    if m.credBox <> invalid
        m.credBox.text = ""
    end if
    setError(m.credError, invalid)
    setError(m.profileError, invalid)
    m.credGroup.visible = true
    m.credKeyboard.setFocus(true)
    refreshStyles()
end sub

sub dismissCredPrompt()
    m.credOpen = false
    m.credGroup.visible = false
    m.selectedProfile = invalid
    setError(m.profileError, invalid)
    focusProfileRow(m.profileFocus)
end sub

sub onCredTextChanged()
    if m.credBox = invalid then return
    ' Unlock is enabled only with a non-blank secret, like Android.
    refreshStyles()
end sub

sub submitCredentials()
    if m.busy then return
    profile = m.selectedProfile
    if profile = invalid then return
    secret = ""
    if m.credBox <> invalid and m.credBox.text <> invalid then secret = m.credBox.text
    if secret = "" then return
    pin = ""
    password = ""
    if profile.needs = "pin"
        pin = secret
    else
        password = secret
    end if
    startPick(profile, pin, password)
end sub

' -------------------------------------------------------------------- pick

sub startPick(profile as object, pin as string, password as string)
    ' AdmitTask operation "pick" owns POST /api/devices/me/profile
    ' with the unprofiled token; on success the token is upgraded
    ' in place to the permanent device token. The profile id is
    ' passed through UNCHANGED as a string (the task embeds it
    ' exactly — a raw JSON number literal when all digits, a JSON
    ' string otherwise); no numeric conversion happens here, so
    ' ids of any size survive.
    setBusy(true)
    task = CreateObject("roSGNode", "AdmitTask")
    if task = invalid
        onPickOutcome("failed", "Couldn't reach that server with this code.", invalid)
        return
    end if
    m.pickTask = task
    m.top.appendChild(task)
    task.observeField("outcome", "onPickOutcomeField")
    task.operation = "pick"
    task.baseUrl = m.baseUrl
    task.token = m.unprofiledToken
    if profile.id <> invalid then task.profileId = idToString(profile.id)
    if m.answer <> invalid and m.answer.DoesExist("cert_fingerprint") and m.answer.cert_fingerprint <> invalid
        task.certFingerprint = m.answer.cert_fingerprint
    end if
    task.pin = pin
    task.password = password
    task.control = "RUN"
end sub

function idToString(value as dynamic) as string
    ' Profile ids arrive as JSON primitives: string or number.
    if value = invalid then return ""
    if type(value) = "String" or type(value) = "roString" then return value
    return stri(value)
end function

sub onPickOutcomeField(event as object)
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid then task = m.pickTask
    if task = invalid then return
    outcome = task.outcome
    message = task.message
    record = invalid
    if outcome = "success" then record = pairedRecordFromPick(task)
    m.top.removeChild(task)
    if m.pickTask = task then m.pickTask = invalid
    ' Outcome mapping, AdmitTask "pick" -> screen pick outcomes:
    '   success             -> "picked"
    '   expired             -> "expired"
    '   invalid_credentials -> "invalidCredentials"
    '   failed (and other)  -> "failed" (message shown on ProfilePick)
    if outcome = "success"
        onPickOutcome("picked", message, record)
    else if outcome = "expired"
        onPickOutcome("expired", message, invalid)
    else if outcome = "invalid_credentials"
        onPickOutcome("invalidCredentials", message, invalid)
    else
        onPickOutcome("failed", message, invalid)
    end if
end sub

function pairedRecordFromPick(task as object) as object
    ' PairedServerRecord (KeystoreServerVault.kt) assembled from the
    ' verified answer + the pick result, in the exact field shape
    ' vaultSave() (vault.brs) defines: snake_case keys,
    ' candidate_addresses as an array of URL strings, and the
    ' winning base URL as last_working_base_url.
    record = {}
    a = m.answer
    if a <> invalid
        if a.DoesExist("lookup_id") and a.lookup_id <> invalid then record.lookup_id = a.lookup_id
        if a.DoesExist("server_pubkey") and a.server_pubkey <> invalid then record.server_pubkey = a.server_pubkey
        if a.DoesExist("cert_fingerprint") and a.cert_fingerprint <> invalid then record.cert_fingerprint_sha256 = a.cert_fingerprint
        if a.DoesExist("addresses") and a.addresses <> invalid then record.candidate_addresses = a.addresses
        if a.DoesExist("server_name") and a.server_name <> invalid then record.server_name = a.server_name
    end if
    record.last_working_base_url = m.baseUrl
    if task.deviceToken <> invalid then record.device_token = task.deviceToken
    if task.pickedProfileId <> invalid then record.profile_id = task.pickedProfileId
    if task.pickedProfileName <> invalid then record.profile_name = task.pickedProfileName
    return record
end function

sub onPickOutcome(outcome as string, message as string, record as dynamic)
    if outcome = "picked"
        if record <> invalid and not persistPairedRecord(record)
            ' The vault refused the record (vaultSave already
            ' rolled back its partial writes). Do NOT mark paired:
            ' stay on the profile step with an error and a usable
            ' screen so the pick can be tried again.
            setBusy(false)
            m.credOpen = false
            m.credGroup.visible = false
            showState("profiles")
            setError(m.profileError, "Could not save the pairing on this device. Try again.")
            if not m.profilesEmpty then focusProfileRow(m.profileFocus)
            return
        end if
        setBusy(false)
        m.credOpen = false
        m.credGroup.visible = false
        showState("paired")
        m.top.paired = true
    else if outcome = "expired"
        resetToCodeEntryExpired()
    else if outcome = "invalidCredentials"
        setBusy(false)
        profile = m.selectedProfile
        if profile <> invalid and profile.needs = "pin"
            msg = "Incorrect PIN. Try again."
        else
            msg = "Incorrect password. Try again."
        end if
        if m.credOpen
            setError(m.credError, msg)
            m.credKeyboard.setFocus(true)
        else
            setError(m.profileError, msg)
        end if
    else
        ' Failed: Android surfaces the server's message on ProfilePick
        ' (inside the credential dialog when it is open).
        setBusy(false)
        if message = "" then message = "Couldn't reach that server with this code."
        if m.credOpen
            setError(m.credError, message)
            m.credKeyboard.setFocus(true)
        else
            setError(m.profileError, message)
            focusProfileRow(m.profileFocus)
        end if
    end if
end sub

' ------------------------------------------------------------------- vault

function persistPairedRecord(record as object) as boolean
    ' vaultSave() (source/connect/vault.brs, the analogue of
    ' KeystoreServerVault) owns the registry writes: section
    ' "soulsync", the PairedServerRecord key set, one Flush. Its
    ' "device_token" key is the same one MainScene.isPaired()
    ' reads, so a saved record is what makes the shell skip this
    ' screen on the next launch. The result is returned, not
    ' swallowed: the caller must not treat the device as paired
    ' when the save failed.
    return vaultSave(record)
end function

' --------------------------------------------------------------- key events

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false

    if key = "back"
        if m.credOpen
            if not m.busy then dismissCredPrompt()
            return true
        end if
        if m.state = "profiles" and m.profilesEmpty
            if not m.busy then returnToFingerprintFromEmpty()
            return true
        end if
        if m.state = "fingerprint"
            ' Back from fingerprint restarts pairing, like Android's
            ' reject path.
            if not m.busy then rejectFingerprint()
            return true
        end if
        return false
    end if

    if m.busy then return true ' swallow everything else while a call runs

    if key = "OK"
        if m.credOpen
            if m.unlockBtn.hasFocus()
                submitCredentials()
                return true
            else if m.cancelBtn.hasFocus()
                dismissCredPrompt()
                return true
            end if
            return false
        end if
        if m.state = "code"
            if m.continueBtn.hasFocus()
                submitCode()
                return true
            end if
            return false
        else if m.state = "fingerprint"
            if m.matchesBtn.hasFocus()
                confirmFingerprint()
                return true
            else if m.doesntBtn.hasFocus()
                rejectFingerprint()
                return true
            end if
            return false
        else if m.state = "profiles"
            if m.profilesEmpty
                if m.profileEmptyBtn.hasFocus()
                    returnToFingerprintFromEmpty()
                    return true
                end if
                return false
            end if
            for i = 0 to m.rowNodes.count() - 1
                if m.rowNodes[i].hasFocus()
                    selectProfile(i)
                    return true
                end if
            end for
            return false
        end if
        return false
    end if

    if key = "down" or key = "up" or key = "left" or key = "right"
        return handleNavigation(key)
    end if

    return false
end function

function handleNavigation(key as string) as boolean
    if m.credOpen
        if key = "down" and m.credKeyboard.isInFocusChain()
            m.unlockBtn.setFocus(true)
            refreshStyles()
            return true
        else if key = "up" and (m.unlockBtn.hasFocus() or m.cancelBtn.hasFocus())
            m.credKeyboard.setFocus(true)
            return true
        else if (key = "left" or key = "right") and m.unlockBtn.hasFocus()
            m.cancelBtn.setFocus(true)
            refreshStyles()
            return true
        else if (key = "left" or key = "right") and m.cancelBtn.hasFocus()
            m.unlockBtn.setFocus(true)
            refreshStyles()
            return true
        end if
        return false
    end if

    if m.state = "code"
        if key = "down" and m.codeKeyboard.isInFocusChain()
            m.continueBtn.setFocus(true)
            refreshStyles()
            return true
        else if key = "up" and m.continueBtn.hasFocus()
            m.codeKeyboard.setFocus(true)
            return true
        end if
        return false
    else if m.state = "fingerprint"
        if (key = "left" or key = "right") and m.matchesBtn.hasFocus()
            m.doesntBtn.setFocus(true)
            refreshStyles()
            return true
        else if (key = "left" or key = "right") and m.doesntBtn.hasFocus()
            m.matchesBtn.setFocus(true)
            refreshStyles()
            return true
        end if
        return false
    else if m.state = "profiles"
        if m.profilesEmpty then return false ' single OK affordance; nothing to navigate
        if key = "down" and m.profileFocus < m.profiles.count() - 1
            focusProfileRow(m.profileFocus + 1)
            return true
        else if key = "up" and m.profileFocus > 0
            focusProfileRow(m.profileFocus - 1)
            return true
        end if
        return false
    end if
    return false
end function
