' PairingScreen — SoulSync Connect pairing, a 1:1 port of the Android
' feature/pairing flow (PairingScreen.kt + PairingViewModel.kt):
'
'   CodeEntry -> ConfirmFingerprint -> ProfilePick -> Paired
'
' Same steps, same words, same error messages as the Android TV app.
'
' Theme: this screen always renders in the DEFAULT theme
' (emerald on dark, SoulSyncColors' initial state). No
' profile exists until pairing completes, and Android
' applies a profile's accent / canvas only inside
' PlayerShell, after pairing — so the literals here are
' the default palette on purpose, not an omission. The
' palette tables live in source/player/theme.brs.
'
' CLIENT-LAYER ISOLATION: every call into the Connect client layer
' lives behind exactly one function in this file, so a changed
' interface is a one-place rewire:
'   parsePairingCode()      - pcParse() (source/connect/pairingcode.brs)
'   startLocalScan()        - LocalTask operation "hello" over the
'                             /24 hosts from lfHomeHosts()
'                             (source/connect/localfind.brs), run
'                             once as the screen opens, exactly
'                             like PairingViewModel's init lookup
'   startLocalLookup()      - LocalTask operation "lookup": the
'                             found local server is asked FIRST on
'                             submit; any outcome short of verified
'                             falls back to the relay lookup
'   startLookup()           - RendezvousTask (components/tasks/)
'   applyPairingLink()      - plParse() (source/connect/
'                             pairinglink.brs): a soulsync://pair
'                             link fills the code in and submits,
'                             keeping the link's fingerprint as an
'                             extra check on the answer
'   startAdmit()            - AdmitTask operations "probe" (per
'                             candidate), then ONE "redeem", then
'                             "profiles", chained by this screen
'   startPick()             - AdmitTask operation "pick"
'   persistPairedRecord()   - vaultSave() (source/connect/vault.brs)
' Failure copy is PairingMessages' (source/connect/
' pairingmessages.brs), mapped at the same points Android maps it.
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
'                       this screen probes answer.addresses LAN
'                       group first, then the away-ordered rest
'                       (iplAwayOrder), and redeems exactly once,
'                       against the first candidate that probes
'                       alive), certFingerprint, code (raw code,
'                       redeem only), deviceName, token (unprofiled
'                       token), profileId (string, passed through
'                       unchanged), pin, password
'                   out outcome ("alive" | "dead" for probe;
'                       "success" | "expired" |
'                       "invalid_credentials" | "failed"), message,
'                       httpStatus (the redeem failure copy's
'                       input), probeAlive, deviceToken, deviceId,
'                       pickSeconds, profiles (AA[]: id, name,
'                       needs, avatar_color, avatar_url),
'                       pickedProfileId, pickedProfileName,
'                       pinningMode
'   LocalTask:      in  operation ("hello" | "lookup"), host
'                       (hello), baseUrl + codeHash (lookup — the
'                       raw code never enters the task; the
'                       selector is derived inside)
'                   out outcome ("found" | "not_found" for hello;
'                       "verified" | "unreachable" | "rate_limited"
'                       for lookup), userMessage, failureReason,
'                       retryAfterSeconds, foundBaseUrl,
'                       fingerprint, lookupId, answer (the same
'                       verified-answer AA RendezvousTask returns)
' Tasks are started with control = "RUN" and report through "outcome".
' If a task component does not exist yet, creation fails and the flow
' falls back to the same unreachable error Android shows, never a dead end.

sub init()
    ' the default theme (emerald on dark): this screen's permanent
    ' palette, per the header note
    m.theme = thDefaultTheme()

    m.codeGroup = m.top.findNode("codeGroup")
    m.shortGroup = m.top.findNode("shortGroup")
    m.fingerprintGroup = m.top.findNode("fingerprintGroup")
    m.profileGroup = m.top.findNode("profileGroup")
    m.credGroup = m.top.findNode("credGroup")
    m.pairedGroup = m.top.findNode("pairedGroup")
    m.headerRow = m.top.findNode("headerRow")
    m.headerStack = m.top.findNode("headerStack")

    m.codeKeyboard = m.top.findNode("codeKeyboard")
    m.codeBox = keyboardTextBox(m.codeKeyboard)
    m.credKeyboard = m.top.findNode("credKeyboard")
    m.credBox = keyboardTextBox(m.credKeyboard)

    m.state = "code"          ' read by the header builders below
    m.noticeText = ""
    m.fpName = ""
    buildChrome()

    ' a BusySpinner draws nothing until its poster has an image
    for each sp in [m.continueSpinner, m.matchesSpinner, m.profileSpinner, m.pairedSpinner, m.shortSpinner]
        if sp <> invalid then sp.poster.uri = "pkg:/images/spinner.png"
    end for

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
    m.rowParts = []
    m.selectedProfile = invalid
    m.credOpen = false

    ' Local pairing (PairingViewModel's localServer + link state):
    ' a SoulSync found on this network, looked for once as the
    ' screen opens; and the fingerprint a pairing link named, which
    ' the lookup's answer must also match.
    m.localServer = invalid     ' { base_url, fingerprint, lookup_id }
    m.linkFingerprint = ""
    m.linkFingerprintSet = false
    m.fromLink = false          ' this code entry was filled by a pairing link
    m.scanHosts = []
    m.scanFound = {}            ' host -> LocalServer AA
    m.scanNext = 0
    m.scanInFlight = 0
    m.scanDone = true

    if m.codeBox <> invalid
        m.codeBox.hintText = "XXXX-XXXX-XXXX-XXXX"
        m.codeBox.maxTextLength = 19
        m.codeBox.observeField("text", "onCodeTextChanged")
    end if
    if m.credBox <> invalid
        m.credBox.secureMode = true
        m.credBox.observeField("text", "onCredTextChanged")
    end if

    for each btn in [m.continueBtn, m.doesntBtn, m.matchesBtn, m.cancelBtn, m.unlockBtn, m.profileEmptyBtn, m.shortOfferBtn, m.demoBtn, m.newCodeBtn, m.typeCodeBtn, m.shortDemoBtn]
        btn.observeField("focusedChild", "onFocusChanged")
    end for
    m.top.observeField("focusedChild", "onScreenFocus")

    if m.top.noticeBanner <> invalid and m.top.noticeBanner <> ""
        m.noticeText = m.top.noticeBanner
        layoutHeaderRow()
        layoutHeaderStack()
    end if

    ' sign in with a code shown here (DESIGN-CONNECT 11): offered only
    ' when connect.ssync.net says it hands out short codes
    m.shortOffered = false
    m.shortTask = invalid
    m.shortCode = ""
    m.shortStopped = false
    m.shortRefreshes = 0
    m.shortExpiresIn = 0
    m.shortClock = CreateObject("roTimespan")
    m.linked = false            ' the answer came from an approved short code

    ' the short code comes first: nobody wants to type sixteen characters
    ' with a remote. the page waits on "Getting a code" until the service says
    ' it has them, and opens the keyboard when it doesn't
    showState("short")
    refreshShortCard()
    m.begun = false
    m.top.observeField("visible", "onShown")
end sub

' the shell builds this page at every start, hidden when there's a server
' already. looking round the house and asking for a code wait until it's seen
sub onShown()
    if not m.top.visible
        stopShortTask()
        return
    end if
    if m.begun then return
    m.begun = true
    startLocalScan()
    startShortCodeStatus()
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

sub refreshLocalFoundLabel()
    ' PairingScreen.kt's CodeEntry: when a SoulSync was found on
    ' this network, a line under the code field says so (the code
    ' will be looked up there first, no internet needed).
    ' The label follows the STEP's localServer, not the
    ' ViewModel's: startFromLink replaces the step with a fresh
    ' CodeEntry whose localServer is null, so a link-filled entry
    ' shows no label — while submit still looks the code up on
    ' the found server first (m.localServer drives that, and it
    ' is untouched by the link flow).
    if m.localFoundLabel = invalid then return
    if m.localServer <> invalid and not m.fromLink
        m.localFoundLabel.text = "Found SoulSync on this network · " + groupCode(ucase(m.localServer.fingerprint))
        m.localFoundLabel.visible = true
    else
        m.localFoundLabel.visible = false
        m.localFoundLabel.text = ""
    end if
end sub

' ------------------------------------------------------------ the design
' The rendering, translated element by element from Android
' 0.8.5's PairingScreen.kt (feature/pairing, ee39d5e6): the radial
' backdrop is a baked sprite (pairing_bg.png — Android's
' Brush.radialGradient Accent @ 0.24 -> 0xFF0B0E18 -> BgPrimary,
' radius 1350, composited over black), the cards' two-stop
' vertical gradients are baked sprites too (pairing_card.png /
' pairing_dialog.png, the profile sheet's precedent), and every
' other element is built here from the port's ui.* kit at
' Android's sizes (dp x 2). Android's colours are AARRGGBB; every
' literal below is the RRGGBBAA conversion.

sub buildChrome()
    buildHeaderRow()
    buildHeaderStack()
    buildCodeCard()
    buildShortCard()
    buildFingerprintCard()
    buildProfileStage()
    buildCredDialog()
    buildPairedStage()
end sub

function stepIndexForState() as integer
    ' PairingScreen.kt's activeStepIndex: CodeEntry 0,
    ' ConfirmFingerprint 1, ProfilePick / Paired 2
    if m.state = "fingerprint" then return 1
    if m.state = "profiles" or m.state = "paired" then return 2
    return 0
end function

function stepsTotalWidth() as integer
    labels = ["Pair", "Verify", "Profile"]
    total = 32
    for i = 0 to 2
        total = total + 24 + 32 + 12 + uiTextWidth(labels[i], 11.5, "semibold") + 24
    end for
    return total
end function

function buildSteps(parent as object, cx as integer, cy as integer) as object
    ' OnboardingStepIndicator: three pills (12dp horizontal
    ' padding, a 16dp numbered disc, an 11.5sp label). Styling by
    ' step lives in styleSteps; this only lays them out, centred
    ' on cx.
    labels = ["Pair", "Verify", "Profile"]
    x = cx - stepsTotalWidth() \ 2
    pills = []
    for i = 0 to 2
        w = 24 + 32 + 12 + uiTextWidth(labels[i], 11.5, "semibold") + 24
        g = uiGroup(x, cy)
        fill = uiRound(0, 0, w, 52, 26, "0xFFFFFFFF")
        ring = uiRing(0, 0, w, 52, 26, 2, "0xFFFFFFFF")
        disc = uiRound(24, 10, 32, 32, 16, "0xFFFFFFFF")
        num = uiLabel("", 24, 10, 32, 32, 10, "extrabold", "0xFFFFFFFF", "center")
        chk = uiIcon("check", 29, 15, 22, "0x000000FF")
        lbl = uiLabel(labels[i], 68, 0, w - 68, 52, 11.5, "semibold", "0xFFFFFFFF", "left")
        g.appendChild(fill)
        g.appendChild(ring)
        g.appendChild(disc)
        g.appendChild(num)
        g.appendChild(chk)
        g.appendChild(lbl)
        parent.appendChild(g)
        pills.push({ fill: fill, ring: ring, disc: disc, num: num, chk: chk, lbl: lbl })
        x = x + w + 16
    end for
    return pills
end function

sub styleSteps(pills as object, active as integer)
    if pills = invalid then return
    for i = 0 to pills.count() - 1
        p = pills[i]
        if i = active
            ' current: solid white pill, ink label, ink disc with a
            ' white number
            uiTint(p.fill, "0xFFFFFFFF")
            uiTint(p.ring, "0xFFFFFFFF")
            uiTint(p.disc, "0x0A0C14FF")
            p.num.visible = true
            p.num.text = (i + 1).toStr()
            p.num.color = "0xFFFFFFFF"
            p.chk.visible = false
            p.lbl.color = "0x0A0C14FF"
            p.lbl.font = uiFont(11.5, "extrabold")
        else if i < active
            ' done: white at 0.12, green disc with a black check
            uiTint(p.fill, "0xFFFFFF1F")
            uiTint(p.ring, "0xFFFFFF3D")
            uiTint(p.disc, "0x22C55EFF")
            p.num.visible = false
            p.chk.visible = true
            p.lbl.color = "0xFFFFFFD9"
            p.lbl.font = uiFont(11.5, "semibold")
        else
            ' ahead: white at 0.04, faint disc, TextSecondary number
            uiTint(p.fill, "0xFFFFFF0A")
            uiTint(p.ring, "0xFFFFFF1A")
            uiTint(p.disc, "0xFFFFFF29")
            p.num.visible = true
            p.num.text = (i + 1).toStr()
            p.num.color = "0x9AA0AAFF"
            p.chk.visible = false
            p.lbl.color = "0xFFFFFF8C"
            p.lbl.font = uiFont(11.5, "semibold")
        end if
    end for
end sub

sub buildHeaderRow()
    ' DIVERGENCE (platform): Android stacks logo / step pills /
    ' card in one centred column. Roku's MiniKeyboard is an
    ' in-layout widget roughly two thirds of the frame tall where
    ' Android's IME is an overlay, so the code step has no
    ' vertical room for the stack; it uses PairingLayout's
    ' compact logo (72dp — Android's own short-screen size) in a
    ' header row over the card. The other steps stack the full
    ' header (buildHeaderStack). The elements, their order and
    ' their styling are Android's in both.
    m.rowLogo = CreateObject("roSGNode", "Poster")
    m.rowLogo.uri = "pkg:/images/pairing_logo.png"
    m.rowLogo.loadDisplayMode = "scaleToFit"
    m.rowLogo.width = 144
    m.rowLogo.height = 144
    m.headerRow.appendChild(m.rowLogo)
    m.rowStepsHolder = uiGroup(0, 0)
    m.headerRow.appendChild(m.rowStepsHolder)
    ' the notice banner: PairingScreen.kt's header warning pill
    ' (Warning at 0.14 over a 0.4 ring, 13sp Medium)
    m.rowNotice = uiGroup(0, 0)
    m.rowNoticeFill = uiRound(0, 0, 100, 52, 24, "0xFBBF2424")
    m.rowNoticeRing = uiRing(0, 0, 100, 52, 24, 2, "0xFBBF2466")
    m.rowNoticeLabel = uiLabel("", 28, 0, 44, 52, 13, "medium", "0xFBBF24FF", "left")
    m.rowNotice.appendChild(m.rowNoticeFill)
    m.rowNotice.appendChild(m.rowNoticeRing)
    m.rowNotice.appendChild(m.rowNoticeLabel)
    m.rowNotice.visible = false
    m.headerRow.appendChild(m.rowNotice)
    layoutHeaderRow()
end sub

sub layoutHeaderRow()
    while m.rowStepsHolder.getChildCount() > 0
        m.rowStepsHolder.removeChildIndex(0)
    end while
    hasNotice = (m.noticeText <> invalid and m.noticeText <> "")
    noticeW = 0
    pillH = 52
    if hasNotice
        tw = uiTextWidth(m.noticeText, 13, "medium")
        noticeW = tw + 56
        if noticeW > 760
            noticeW = 760
            pillH = 84
        end if
        m.rowNoticeFill.width = noticeW
        m.rowNoticeFill.height = pillH
        m.rowNoticeRing.width = noticeW
        m.rowNoticeRing.height = pillH
        m.rowNoticeLabel.text = m.noticeText
        m.rowNoticeLabel.width = noticeW - 56
        m.rowNoticeLabel.height = pillH
        m.rowNoticeLabel.wrap = (pillH > 52)
    end if
    sw = stepsTotalWidth()
    total = 144 + 28 + sw
    if hasNotice then total = total + 28 + noticeW
    x = (1920 - total) \ 2
    m.rowLogo.translation = [x, 22]
    m.stepPillsRow = buildSteps(m.rowStepsHolder, x + 144 + 28 + sw \ 2, 68)
    if hasNotice
        m.rowNotice.translation = [x + 144 + 28 + sw + 28, (188 - pillH) \ 2]
        m.rowNotice.visible = true
    else
        m.rowNotice.visible = false
    end if
end sub

sub buildHeaderStack()
    ' the stacked header (fingerprint / profile / paired steps):
    ' the logo (94dp, 82dp on the profile step — PairingLayout's
    ' TV row) over the step pills, the notice pill under them
    ' when there is one
    m.stackLogo = CreateObject("roSGNode", "Poster")
    m.stackLogo.uri = "pkg:/images/pairing_logo.png"
    m.stackLogo.loadDisplayMode = "scaleToFit"
    m.stackLogo.width = 188
    m.stackLogo.height = 188
    m.headerStack.appendChild(m.stackLogo)
    m.stackStepsHolder = uiGroup(0, 0)
    m.headerStack.appendChild(m.stackStepsHolder)
    m.stackNotice = uiGroup(0, 0)
    m.stackNoticeFill = uiRound(0, 0, 100, 63, 24, "0xFBBF2424")
    m.stackNoticeRing = uiRing(0, 0, 100, 63, 24, 2, "0xFBBF2466")
    m.stackNoticeLabel = uiLabel("", 28, 0, 44, 63, 13, "medium", "0xFBBF24FF", "center")
    m.stackNotice.appendChild(m.stackNoticeFill)
    m.stackNotice.appendChild(m.stackNoticeRing)
    m.stackNotice.appendChild(m.stackNoticeLabel)
    m.stackNotice.visible = false
    m.headerStack.appendChild(m.stackNotice)
    m.stackStageY = 336
    layoutHeaderStack()
end sub

sub layoutHeaderStack()
    logoSize = 188
    if m.state = "profiles" or m.state = "paired" then logoSize = 164
    m.stackLogo.width = logoSize
    m.stackLogo.height = logoSize
    stepsY = 24 + logoSize + 28
    hasNotice = (m.noticeText <> invalid and m.noticeText <> "")
    stageY = stepsY + 52 + 44
    if hasNotice then stageY = stageY + 28 + 63
    if m.state = "profiles" or m.state = "paired"
        ' centre the header + stage column in the frame (the
        ' profile stage's content runs ~488px from stageY)
        extra = (1080 - (stageY + 488)) \ 2
        if extra < 0 then extra = 0
        stepsY = stepsY + extra
        stageY = stageY + extra
    end if
    m.stackLogo.translation = [(1920 - logoSize) \ 2, stepsY - logoSize - 28]
    while m.stackStepsHolder.getChildCount() > 0
        m.stackStepsHolder.removeChildIndex(0)
    end while
    m.stepPillsStack = buildSteps(m.stackStepsHolder, 960, stepsY)
    if hasNotice
        tw = uiTextWidth(m.noticeText, 13, "medium")
        pillW = tw + 56
        if pillW > 1200 then pillW = 1200
        m.stackNoticeFill.width = pillW
        m.stackNoticeRing.width = pillW
        m.stackNoticeLabel.text = m.noticeText
        m.stackNoticeLabel.width = pillW - 56
        m.stackNotice.translation = [(1920 - pillW) \ 2, stepsY + 52 + 28]
        m.stackNotice.visible = true
    else
        m.stackNotice.visible = false
    end if
    m.stackStageY = stageY
end sub

sub buildCodeCard()
    ' CodeEntryCard: the vertical gradient (0xF5141A2B ->
    ' 0xF50B0F1A) at r26dp with a white 0.14 ring, 28dp horizontal
    ' padding. DIVERGENCE (platform, layout only): Android stacks
    ' title / tiles / field / button in a 560dp card because its
    ' IME is an overlay; Roku's MiniKeyboard is in-layout and
    ' ~2/3 of the frame tall, so the card keeps the port's proven
    ' side-by-side interior (text column left, keyboard right,
    ' Continue under the keyboard) at the room the keyboard
    ' needs. Every element in it is Android's.
    card = uiGroup(160, 170)
    sprite = CreateObject("roSGNode", "Poster")
    sprite.uri = "pkg:/images/ui/pairing_card.png"
    sprite.width = 1600
    sprite.height = 856
    sprite.loadDisplayMode = "scaleToFill"
    card.appendChild(sprite)
    card.appendChild(uiRing(0, 0, 1600, 856, 52, 2, "0xFFFFFF24"))
    m.codeGroup.insertChild(card, 0)

    ' the text column (216..1064, centred on 640)
    m.codeGroup.appendChild(uiLabel("Connect to SoulSync", 216, 222, 848, 62, 26, "extrabold", "0xFFFFFFFF", "center"))
    m.codeGroup.appendChild(uiLabel("Enter the 16-character pairing code from your server", 216, 296, 848, 33, 13.5, "regular", "0x9AA0AAFF", "center"))
    ' the breadcrumb pill: where to find the code
    crumbText = "SoulSync Manager  ›  Settings  ›  Devices  ›  Add a device"
    crumbW = uiTextWidth(crumbText, 11.5, "semibold") + 48
    crumb = uiGroup(640 - crumbW \ 2, 348)
    crumb.appendChild(uiRound(0, 0, crumbW, 48, 24, "0xFFFFFF0F"))
    crumb.appendChild(uiRing(0, 0, crumbW, 48, 24, 2, "0xFFFFFF1A"))
    crumb.appendChild(uiLabel(crumbText, 0, 0, crumbW, 48, 11.5, "semibold", "0x1ED760FF", "center"))
    m.codeGroup.appendChild(crumb)

    ' the four segment tiles (live preview of the cleaned code)
    m.codeTiles = []
    for g = 0 to 3
        tile = uiGroup(216 + g * 217, 440)
        fill = uiRound(0, 0, 197, 104, 28, "0xFFFFFF0A")
        ring = uiRing(0, 0, 197, 104, 28, 3, "0xFFFFFF1F")
        lbl = uiLabel("••••", 0, 0, 197, 104, 17, "bold", "0xFFFFFF40", "center")
        tile.appendChild(fill)
        tile.appendChild(ring)
        tile.appendChild(lbl)
        m.codeGroup.appendChild(tile)
        m.codeTiles.push({ fill: fill, ring: ring, lbl: lbl })
    end for

    ' the local-server line and the error, under the tiles
    m.localFoundLabel = uiLabel("", 216, 576, 848, 33, 13, "semibold", "0x1ED760FF", "center")
    m.localFoundLabel.visible = false
    m.codeGroup.appendChild(m.localFoundLabel)
    m.codeError = CreateObject("roSGNode", "Label")
    m.codeError.font = uiFont(13, "medium")
    m.codeError.translation = [216, 622]
    m.codeError.width = 848
    m.codeError.height = 66
    m.codeError.wrap = true
    m.codeError.horizAlign = "center"
    m.codeError.vertAlign = "top"
    m.codeError.color = "0xEF4444FF"
    m.codeError.visible = false
    m.codeGroup.appendChild(m.codeError)

    ' Continue: Android's white pill (ink text, 16sp ExtraBold);
    ' TV focus is dpadFocusable's white ring + 1.028 lift, the
    ' busy spinner replaces the label (setBusy)
    m.continueBtn = uiGroup(1120, 910)
    m.continueBtn.scaleRotateCenter = [288, 52]
    m.continueBtnBg = uiRound(0, 0, 576, 104, 52, "0xFFFFFF1F")
    m.continueRing = uiRing(0, 0, 576, 104, 52, 6, "0xFFFFFF00")
    m.continueBtnLabel = uiLabel("Continue", 0, 0, 576, 104, 16, "extrabold", "0xFFFFFF61", "center")
    m.continueSpinner = CreateObject("roSGNode", "BusySpinner")
    m.continueSpinner.translation = [266, 30]
    m.continueSpinner.visible = false
    m.continueBtn.appendChild(m.continueBtnBg)
    m.continueBtn.appendChild(m.continueRing)
    m.continueBtn.appendChild(m.continueBtnLabel)
    m.continueBtn.appendChild(m.continueSpinner)
    m.codeGroup.appendChild(m.continueBtn)
    if m.continueSpinner.poster <> invalid
        m.continueSpinner.poster.width = 44
        m.continueSpinner.poster.height = 44
        uiTint(m.continueSpinner.poster, "0x0A0C14FF")
    end if
    ' Sign in with a code instead: the outlined pill, hidden until the
    ' service says it hands out short codes
    m.shortOfferBtn = uiGroup(216, 910)
    m.shortOfferBtn.scaleRotateCenter = [424, 52]
    m.shortOfferBtn.appendChild(uiRound(0, 0, 848, 104, 52, "0xFFFFFF00"))
    m.shortOfferRing = uiRing(0, 0, 848, 104, 52, 2, "0xFFFFFF38")
    m.shortOfferBtn.appendChild(m.shortOfferRing)
    m.shortOfferBtn.appendChild(uiLabel("Sign in with a code instead", 0, 0, 848, 104, 15, "bold", "0xFFFFFFFF", "center"))
    m.shortOfferBtn.visible = false
    m.codeGroup.appendChild(m.shortOfferBtn)
    ' Try the demo: a look around with no server (and what the store's
    ' testers use)
    m.demoBtn = uiGroup(216, 910)
    m.demoBtn.scaleRotateCenter = [424, 52]
    m.demoBtn.appendChild(uiRound(0, 0, 848, 104, 52, "0xFFFFFF00"))
    m.demoRing = uiRing(0, 0, 848, 104, 52, 2, "0xFFFFFF38")
    m.demoBtn.appendChild(m.demoRing)
    m.demoLabel = uiLabel("No server yet? Try the demo", 0, 0, 848, 104, 15, "bold", "0xFFFFFFFF", "center")
    m.demoBtn.appendChild(m.demoLabel)
    m.codeGroup.appendChild(m.demoBtn)
    refreshCodeTiles()
end sub

sub buildShortCard()
    ' ShortCodeCard (PairingScreen.kt): the code this device shows, where
    ' to type it, a countdown, and the way back to a typed code. No
    ' keyboard here, so the card's interior is centred.
    card = uiGroup(160, 170)
    sprite = CreateObject("roSGNode", "Poster")
    sprite.uri = "pkg:/images/ui/pairing_card.png"
    sprite.width = 1600
    sprite.height = 856
    sprite.loadDisplayMode = "scaleToFill"
    card.appendChild(sprite)
    card.appendChild(uiRing(0, 0, 1600, 856, 52, 2, "0xFFFFFF24"))
    m.shortGroup.appendChild(card)

    m.shortGroup.appendChild(uiLabel("Sign in with a code", 160, 236, 1600, 62, 26, "extrabold", "0xFFFFFFFF", "center"))
    m.shortGroup.appendChild(uiLabel("On your phone or computer, open SoulSync where you're already signed in and type this code:", 160, 310, 1600, 33, 13.5, "regular", "0x9AA0AAFF", "center"))
    crumbText = "Settings  ›  Link a device"
    crumbW = uiTextWidth(crumbText, 11.5, "semibold") + 48
    crumb = uiGroup(960 - crumbW \ 2, 362)
    crumb.appendChild(uiRound(0, 0, crumbW, 48, 24, "0xFFFFFF0F"))
    crumb.appendChild(uiRing(0, 0, crumbW, 48, 24, 2, "0xFFFFFF1A"))
    crumb.appendChild(uiLabel(crumbText, 0, 0, crumbW, 48, 11.5, "semibold", "0x1ED760FF", "center"))
    m.shortGroup.appendChild(crumb)
    m.shortGroup.appendChild(uiLabel("On a newer SoulSync the manager has it too, under Settings > Devices.", 160, 420, 1600, 30, 11, "regular", "0x9AA0AAFF", "center"))

    ' six tiles, XXX-XXX: two groups of three around a dash
    m.shortTiles = []
    m.shortTileRow = uiGroup(0, 0)
    m.shortGroup.appendChild(m.shortTileRow)
    x = 524
    for i = 0 to 5
        if i = 3
            m.shortTileRow.appendChild(uiRound(x + 2, 535, 40, 8, 4, "0xFFFFFF61"))
            x = x + 80
        end if
        tile = uiGroup(x, 464)
        tile.appendChild(uiRound(0, 0, 120, 150, 28, "0x1DB9542E"))
        tile.appendChild(uiRing(0, 0, 120, 150, 28, 2, "0x1DB9548C"))
        lbl = uiLabel("", 0, 0, 120, 150, 30, "bold", "0xFFFFFFFF", "center")
        tile.appendChild(lbl)
        m.shortTileRow.appendChild(tile)
        m.shortTiles.push(lbl)
        x = x + 138
    end for

    ' waiting line: spinner + countdown; or the error once stopped
    m.shortSpinner = CreateObject("roSGNode", "BusySpinner")
    m.shortSpinner.translation = [700, 664]
    m.shortGroup.appendChild(m.shortSpinner)
    m.shortWaitLabel = uiLabel("", 160, 660, 1600, 48, 14, "medium", "0x9AA0AAFF", "center")
    m.shortGroup.appendChild(m.shortWaitLabel)
    m.shortError = CreateObject("roSGNode", "Label")
    m.shortError.font = uiFont(13, "medium")
    m.shortError.translation = [360, 648]
    m.shortError.width = 1200
    m.shortError.height = 80
    m.shortError.wrap = true
    m.shortError.horizAlign = "center"
    m.shortError.vertAlign = "top"
    m.shortError.color = "0xEF4444FF"
    m.shortError.visible = false
    m.shortGroup.appendChild(m.shortError)

    ' Get a new code: the white pill, only once stopped
    m.newCodeBtn = uiGroup(560, 752)
    m.newCodeBtn.scaleRotateCenter = [400, 50]
    m.newCodeBtn.appendChild(uiRound(0, 0, 800, 100, 50, "0xFFFFFFFF"))
    m.newCodeRing = uiRing(0, 0, 800, 100, 50, 6, "0xFFFFFF00")
    m.newCodeBtn.appendChild(m.newCodeRing)
    m.newCodeBtn.appendChild(uiLabel("Get a new code", 0, 0, 800, 100, 16, "extrabold", "0x0A0C14FF", "center"))
    m.newCodeBtn.visible = false
    m.shortGroup.appendChild(m.newCodeBtn)

    ' Type a pairing code instead, and the demo beside it: outlined pills
    m.typeCodeBtn = uiGroup(280, 800)
    m.typeCodeBtn.scaleRotateCenter = [330, 50]
    m.typeCodeBtn.appendChild(uiRound(0, 0, 660, 100, 50, "0xFFFFFF14"))
    m.typeCodeRing = uiRing(0, 0, 660, 100, 50, 2, "0xFFFFFF38")
    m.typeCodeBtn.appendChild(m.typeCodeRing)
    m.typeCodeBtn.appendChild(uiLabel("Type a pairing code instead", 0, 0, 660, 100, 15, "bold", "0xFFFFFFFF", "center"))
    m.shortGroup.appendChild(m.typeCodeBtn)
    m.shortDemoBtn = uiGroup(980, 800)
    m.shortDemoBtn.scaleRotateCenter = [330, 50]
    m.shortDemoBtn.appendChild(uiRound(0, 0, 660, 100, 50, "0xFFFFFF14"))
    m.shortDemoRing = uiRing(0, 0, 660, 100, 50, 2, "0xFFFFFF38")
    m.shortDemoBtn.appendChild(m.shortDemoRing)
    m.shortDemoLabel = uiLabel("No server yet? Try the demo", 0, 0, 660, 100, 15, "bold", "0xFFFFFFFF", "center")
    m.shortDemoBtn.appendChild(m.shortDemoLabel)
    m.shortGroup.appendChild(m.shortDemoBtn)

    m.shortTimer = CreateObject("roSGNode", "Timer")
    m.shortTimer.duration = 1
    m.shortTimer.repeat = true
    m.shortTimer.observeField("fire", "refreshShortCard")
    m.shortGroup.appendChild(m.shortTimer)
end sub

sub refreshShortCard()
    if m.shortTiles = invalid then return
    for i = 0 to 5
        if i < len(m.shortCode) then m.shortTiles[i].text = mid(m.shortCode, i + 1, 1) else m.shortTiles[i].text = ""
    end for
    ' a stopped code is dead: it leaves the screen with the countdown
    m.shortTileRow.visible = (not m.shortStopped) and m.shortCode <> ""
    waiting = (not m.shortStopped) and m.shortCode <> ""
    if waiting
        remain = m.shortExpiresIn - m.shortClock.TotalSeconds()
        if remain < 0 then remain = 0
        secs = (remain mod 60).toStr()
        if len(secs) < 2 then secs = "0" + secs
        text = "Waiting for you to approve it · " + (remain \ 60).toStr() + ":" + secs
        m.shortWaitLabel.text = text
        m.shortSpinner.translation = [960 - uiTextWidth(text, 14, "medium") \ 2 - 56, 666]
    else if not m.shortStopped
        m.shortWaitLabel.text = "Getting a code…"
        m.shortSpinner.translation = [960 - uiTextWidth("Getting a code…", 14, "medium") \ 2 - 56, 666]
    end if
    m.shortWaitLabel.visible = not m.shortStopped
    m.shortSpinner.visible = not m.shortStopped
    if m.shortSpinner.poster <> invalid
        m.shortSpinner.poster.width = 36
        m.shortSpinner.poster.height = 36
        uiTint(m.shortSpinner.poster, "0x1ED760FF")
    end if
    m.newCodeBtn.visible = m.shortStopped
    y = 800
    if m.shortStopped then y = 880
    m.typeCodeBtn.translation = [280, y]
    m.shortDemoBtn.translation = [980, y]
end sub

sub onDemoState()
    if m.demoLabel = invalid then return
    if m.top.demoState = "opening"
        m.demoLabel.text = "Opening the demo…"
        m.shortDemoLabel.text = m.demoLabel.text
        return
    end if
    m.demoLabel.text = "No server yet? Try the demo"
    m.shortDemoLabel.text = m.demoLabel.text
    if m.top.demoState <> "failed" then return
    trouble = "The demo couldn't start on this Roku. Restart it and try again."
    if m.state = "short" then stopShortCode(trouble) else setError(m.codeError, trouble)
end sub

sub refreshCodeTiles()
    ' CodeEntryCard's segment tiles: the cleaned code in four
    ' groups of four, bullet-padded (Android's padEnd(4, '•')).
    ' A full group is accent-tinted, the group being typed in is
    ' lit with an AccentLight ring, the rest are faint. The ring
    ' is 1.5dp (3px) on the current group only, 1dp (2px) on the
    ' others — a uiRing's thickness is baked into its 9-patch
    ' asset name, so the state change swaps the ring's uri (the
    ' two names are exactly what uiRing builds for this box).
    ' DIVERGENCE: Android sets the tiles in Monospace with 2sp
    ' letter-spacing; the port bundles no monospace font and has
    ' no letter-spacing, so the tiles draw in Roboto Bold at the
    ' same size.
    if m.codeTiles = invalid then return
    clean = ""
    if m.codeRaw <> invalid then clean = m.codeRaw
    activeGroup = len(clean) \ 4
    if activeGroup > 3 then activeGroup = 3
    for g = 0 to 3
        grp = ""
        start = g * 4
        if start < len(clean)
            take = len(clean) - start
            if take > 4 then take = 4
            grp = mid(clean, start + 1, take)
        end if
        tile = m.codeTiles[g]
        disp = grp
        while len(disp) < 4
            disp = disp + "•"
        end while
        tile.lbl.text = disp
        isFilled = (len(grp) = 4)
        isCurrent = (g = activeGroup and len(clean) < 16)
        if isFilled
            uiTint(tile.fill, "0x1DB9542E")
            uiTint(tile.ring, "0x1DB9548C")
            tile.ring.uri = "pkg:/images/ui/ring28_2.9.png"
        else if isCurrent
            uiTint(tile.fill, "0xFFFFFF17")
            uiTint(tile.ring, "0x1ED760FF")
            tile.ring.uri = "pkg:/images/ui/ring28_3.9.png"
        else
            uiTint(tile.fill, "0xFFFFFF0A")
            uiTint(tile.ring, "0xFFFFFF1F")
            tile.ring.uri = "pkg:/images/ui/ring28_2.9.png"
        end if
        if grp = ""
            tile.lbl.color = "0xFFFFFF40"
        else
            tile.lbl.color = "0xFFFFFFFF"
        end if
    end for
end sub

sub buildFingerprintCard()
    ' FingerprintVerifyCard: the same card as CodeEntry's, with
    ' the shield emblem, the server name pill, the segmented
    ' fingerprint tiles and the two answer buttons
    card = uiGroup(400, 300)
    sprite = CreateObject("roSGNode", "Poster")
    sprite.uri = "pkg:/images/ui/pairing_card.png"
    sprite.width = 1120
    sprite.height = 762
    sprite.loadDisplayMode = "scaleToFill"
    card.appendChild(sprite)
    card.appendChild(uiRing(0, 0, 1120, 762, 52, 2, "0xFFFFFF24"))
    m.fingerprintGroup.appendChild(card)

    ' the shield emblem: a radial accent disc (pairing_shield.png
    ' — Accent 0.36 -> 0.10) with an AccentLight ring and the
    ' VerifiedUser glyph
    emblem = uiGroup(492, 52)
    shield = CreateObject("roSGNode", "Poster")
    shield.uri = "pkg:/images/ui/pairing_shield.png"
    shield.width = 136
    shield.height = 136
    emblem.appendChild(shield)
    emblem.appendChild(uiRing(0, 0, 136, 136, 68, 3, "0x1ED7608C"))
    emblem.appendChild(uiIcon("verified_user", 34, 34, 68, "0x1ED760FF"))
    card.appendChild(emblem)

    card.appendChild(uiLabel("Verify your server", 0, 216, 1120, 62, 26, "extrabold", "0xFFFFFFFF", "center"))

    ' the server name pill (renderFingerprint sizes + shows it)
    m.fpNamePill = uiGroup(0, 294)
    m.fpNameFill = uiRound(0, 0, 100, 50, 25, "0xFFFFFF14")
    m.fpNameRing = uiRing(0, 0, 100, 50, 25, 2, "0xFFFFFF24")
    m.fpNameDot = uiRound(24, 17, 16, 16, 8, "0x22C55EFF")
    m.fpNameLabel = uiLabel("", 54, 0, 46, 50, 13, "semibold", "0xFFFFFFFF", "left")
    m.fpNamePill.appendChild(m.fpNameFill)
    m.fpNamePill.appendChild(m.fpNameRing)
    m.fpNamePill.appendChild(m.fpNameDot)
    m.fpNamePill.appendChild(m.fpNameLabel)
    m.fpNamePill.visible = false
    card.appendChild(m.fpNamePill)

    body = CreateObject("roSGNode", "Label")
    m.fpBody = body
    body.font = uiFont(13.5, "regular")
    body.text = "Check this server fingerprint matches the one SoulSync shows with your pairing code:"
    body.translation = [56, 360]
    body.width = 1008
    body.height = 66
    body.wrap = true
    body.horizAlign = "center"
    body.vertAlign = "top"
    body.color = "0x9AA0AAFF"
    card.appendChild(body)

    ' the fingerprint tiles: one per segment, accent-tinted with
    ' an AccentLight ring (the monospace note in refreshCodeTiles
    ' applies here too)
    m.fpTiles = []
    tileW = [323, 322, 323]
    tileX = [56, 399, 741]
    for i = 0 to 2
        tile = uiGroup(tileX[i], 418)
        fill = uiRound(0, 0, tileW[i], 116, 28, "0x1DB95424")
        ring = uiRing(0, 0, tileW[i], 116, 28, 3, "0x1ED76073")
        lbl = uiLabel("", 0, 0, tileW[i], 116, 20, "extrabold", "0xFFFFFFFF", "center")
        tile.appendChild(fill)
        tile.appendChild(ring)
        tile.appendChild(lbl)
        card.appendChild(tile)
        m.fpTiles.push({ group: tile, lbl: lbl })
    end for

    m.fpError = CreateObject("roSGNode", "Label")
    m.fpError.font = uiFont(13, "medium")
    m.fpError.translation = [56, 566]
    m.fpError.width = 1008
    m.fpError.height = 40
    m.fpError.wrap = true
    m.fpError.horizAlign = "center"
    m.fpError.vertAlign = "top"
    m.fpError.color = "0xEF4444FF"
    m.fpError.visible = false
    card.appendChild(m.fpError)

    ' Doesn't match: outlined pill, TextSoft content, white ring
    ' + lift on focus (dpadFocusable, scaleOnFocus)
    m.doesntBtn = uiGroup(56, 610)
    m.doesntBtn.scaleRotateCenter = [246, 50]
    m.doesntBtnBg = uiRound(0, 0, 492, 100, 50, "0xFFFFFF00")
    m.doesntRing = uiRing(0, 0, 492, 100, 50, 2, "0xFFFFFF38")
    tw = uiTextWidth("Doesn't match", 15, "semibold")
    startX = (492 - (36 + 12 + tw)) \ 2
    m.doesntBtn.appendChild(m.doesntBtnBg)
    m.doesntBtn.appendChild(m.doesntRing)
    m.doesntBtn.appendChild(uiIcon("close", startX, 32, 36, "0xB3B3B3FF"))
    m.doesntBtnLabel = uiLabel("Doesn't match", startX + 48, 0, tw, 100, 15, "semibold", "0xB3B3B3FF", "left")
    m.doesntBtn.appendChild(m.doesntBtnLabel)
    card.appendChild(m.doesntBtn)

    ' Matches: the accent pill, OnAccent content, white ring +
    ' lift on focus; the busy spinner replaces the content
    m.matchesBtn = uiGroup(572, 610)
    m.matchesBtn.scaleRotateCenter = [246, 50]
    m.matchesBtnBg = uiRound(0, 0, 492, 100, 50, "0x1DB954FF")
    m.matchesRing = uiRing(0, 0, 492, 100, 50, 6, "0xFFFFFF00")
    tw2 = uiTextWidth("Matches", 15, "bold")
    startX2 = (492 - (36 + 12 + tw2)) \ 2
    m.matchesIcon = uiIcon("check", startX2, 32, 36, "0x04140AFF")
    m.matchesBtnLabel = uiLabel("Matches", startX2 + 48, 0, tw2, 100, 15, "bold", "0x04140AFF", "left")
    m.matchesSpinner = CreateObject("roSGNode", "BusySpinner")
    m.matchesSpinner.translation = [226, 30]
    m.matchesSpinner.visible = false
    m.matchesBtn.appendChild(m.matchesBtnBg)
    m.matchesBtn.appendChild(m.matchesRing)
    m.matchesBtn.appendChild(m.matchesIcon)
    m.matchesBtn.appendChild(m.matchesBtnLabel)
    m.matchesBtn.appendChild(m.matchesSpinner)
    card.appendChild(m.matchesBtn)
    if m.matchesSpinner.poster <> invalid
        m.matchesSpinner.poster.width = 40
        m.matchesSpinner.poster.height = 40
        uiTint(m.matchesSpinner.poster, "0x04140AFF")
    end if
end sub

sub renderFingerprint()
    ' FingerprintVerifyCard's dynamic content: the fingerprint
    ' tiles (the verified answer's formatted fingerprint, split
    ' on its separators — one tile per segment) and the server
    ' name pill, shown only when the server sent a name (m.fpName
    ' carries the guarded read from onLookupOutcome).
    if m.fpTiles = invalid then return
    segs = []
    fp = fingerprintText()
    ' Android splits the formatted fingerprint on "-", " " and
    ' ":" alike; normalise the other two to "-" first so any
    ' separator format lands one segment per tile
    norm = ""
    for ci = 1 to len(fp)
        ch = mid(fp, ci, 1)
        if ch = " " or ch = ":" then ch = "-"
        norm = norm + ch
    end for
    parts = norm.split("-")
    for each p in parts
        t = trimSpaces(p)
        if t <> "" then segs.push(t)
    end for
    if segs.count() = 0 then segs.push(fp)
    for i = 0 to m.fpTiles.count() - 1
        if i < segs.count()
            m.fpTiles[i].group.visible = true
            m.fpTiles[i].lbl.text = segs[i]
        else
            m.fpTiles[i].group.visible = false
        end if
    end for
    if m.fpName <> invalid and m.fpName <> ""
        tw = uiTextWidth(m.fpName, 13, "semibold")
        pillW = 24 + 16 + 14 + tw + 24
        m.fpNamePill.translation = [(1120 - pillW) \ 2, 294]
        m.fpNameFill.width = pillW
        m.fpNameRing.width = pillW
        m.fpNameLabel.text = m.fpName
        m.fpNameLabel.width = pillW - 78
        m.fpNamePill.visible = true
    else
        m.fpNamePill.visible = false
    end if
end sub

sub buildProfileStage()
    ' ProfilePickStage: no card — the title, the subtitle and the
    ' bubble row sit on the backdrop. Positions are set by
    ' layoutProfileStage (the header's height depends on the
    ' step).
    m.profileTitle = uiLabel("Who's watching?", 0, 0, 1920, 72, 30, "extrabold", "0xFFFFFFFF", "center")
    m.profileGroup.appendChild(m.profileTitle)
    m.profileSub = uiLabel("Select your profile to continue", 0, 84, 1920, 34, 14, "regular", "0x9AA0AAFF", "center")
    m.profileGroup.appendChild(m.profileSub)
    m.profileError = CreateObject("roSGNode", "Label")
    m.profileError.font = uiFont(13, "medium")
    m.profileError.translation = [0, 132]
    m.profileError.width = 1920
    m.profileError.height = 34
    m.profileError.horizAlign = "center"
    m.profileError.vertAlign = "center"
    m.profileError.color = "0xEF4444FF"
    m.profileError.visible = false
    m.profileGroup.appendChild(m.profileError)
    ' the bubble row, clipped to the frame (Android's LazyRow
    ' clips the same way). The clip starts 14px above the rows'
    ' rest line and the rows sit 14px down inside it (the pad
    ' group), so a column's origin is 28px below the clip top —
    ' Android's LazyRow carries 14dp of vertical content
    ' padding, which is what absorbs the focused bubble's 1.12
    ' scale lift; without the headroom the focused ring rides
    ' into the clip edge. The clip is 14px taller to keep its
    ' bottom edge where it was, and layoutProfileStage raises
    ' the clip the same 14px, so no rest position moves.
    m.profileClip = uiGroup(0, 170)
    m.profileClip.clippingRect = [0, 0, 1920, 370]
    m.profileGroup.appendChild(m.profileClip)
    profilePad = uiGroup(0, 14)
    m.profileClip.appendChild(profilePad)
    m.profileRows = uiGroup(0, 0)
    profilePad.appendChild(m.profileRows)
    ' the empty state (the port's focus-safe stand-in for
    ' Android's empty row: a line and an OK pill back to the
    ' fingerprint step)
    m.profileEmpty = CreateObject("roSGNode", "Label")
    m.profileEmpty.font = uiFont(15, "regular")
    m.profileEmpty.text = "No profiles are available for this device yet."
    m.profileEmpty.translation = [516, 250]
    m.profileEmpty.width = 888
    m.profileEmpty.height = 88
    m.profileEmpty.wrap = true
    m.profileEmpty.horizAlign = "center"
    m.profileEmpty.color = "0xB3B3B3FF"
    m.profileEmpty.visible = false
    m.profileGroup.appendChild(m.profileEmpty)
    m.profileEmptyBtn = uiGroup(746, 340)
    m.profileEmptyBtn.scaleRotateCenter = [214, 50]
    m.profileEmptyBtnBg = uiRound(0, 0, 428, 100, 50, "0x1DB954FF")
    m.profileEmptyRing = uiRing(0, 0, 428, 100, 50, 6, "0xFFFFFF00")
    m.profileEmptyBtn.appendChild(m.profileEmptyBtnBg)
    m.profileEmptyBtn.appendChild(m.profileEmptyRing)
    m.profileEmptyBtn.appendChild(uiLabel("OK", 0, 0, 428, 100, 15, "bold", "0x04140AFF", "center"))
    m.profileEmptyBtn.visible = false
    m.profileGroup.appendChild(m.profileEmptyBtn)
    ' the busy spinner under the bubbles (ProfilePickStage shows
    ' it while a pick runs with no credential prompt open)
    m.profileSpinner = CreateObject("roSGNode", "BusySpinner")
    m.profileSpinner.translation = [932, 530]
    m.profileSpinner.visible = false
    m.profileGroup.appendChild(m.profileSpinner)
    if m.profileSpinner.poster <> invalid
        m.profileSpinner.poster.width = 56
        m.profileSpinner.poster.height = 56
        uiTint(m.profileSpinner.poster, "0x1ED760FF")
    end if
    layoutProfileStage()
end sub

sub layoutProfileStage()
    y = m.stackStageY
    if y = invalid then y = 336
    m.profileTitle.translation = [0, y]
    m.profileSub.translation = [0, y + 84]
    m.profileError.translation = [0, y + 132]
    m.profileClip.translation = [0, y + 170]
    m.profileEmpty.translation = [516, y + 250]
    m.profileEmptyBtn.translation = [746, y + 340]
    m.profileSpinner.translation = [932, y + 530]
end sub

sub buildCredDialog()
    ' ProfileCredentialDialog: the scrim, the gradient panel
    ' (0xFA14192A -> 0xFA0C101B at r26dp), the profile's gradient
    ' avatar + initial, its name, the prompt for its credential
    ' kind, the PIN dots, the error, and Cancel / Unlock pills.
    ' DIVERGENCE (platform): Android's dialog is a 390dp card
    ' with a 3x4 PIN pad for PIN profiles; Roku enters both PIN
    ' and password on the MiniKeyboard (the port's text entry),
    ' which needs the wide panel the port already proved.
    ' Android's dialog content renders in it — the dots follow
    ' the typed secret's length (refreshCredDots).
    scrim = uiRect(0, 0, 1920, 1080, "0x00000052")
    m.credGroup.insertChild(scrim, 0)
    panel = CreateObject("roSGNode", "Poster")
    panel.uri = "pkg:/images/ui/pairing_dialog.png"
    panel.translation = [260, 136]
    panel.width = 1400
    panel.height = 840
    panel.loadDisplayMode = "scaleToFill"
    m.credGroup.insertChild(panel, 1)
    m.credGroup.appendChild(uiRing(260, 136, 1400, 840, 52, 2, "0xFFFFFF24"))
    ' the mini avatar: the profile's gradient disc (set in
    ' openCredPrompt) with its initial, ringed by a white disc
    ' at 0.28 showing 2dp around it
    m.credGroup.appendChild(pairDisc(316, 176, 132, "0xFFFFFF47"))
    m.credAvatar = CreateObject("roSGNode", "Poster")
    m.credAvatar.uri = "pkg:/images/ui/pairing_grad_0.png"
    m.credAvatar.translation = [320, 180]
    m.credAvatar.width = 124
    m.credAvatar.height = 124
    m.credAvatar.loadDisplayMode = "scaleToFill"
    m.credGroup.appendChild(m.credAvatar)
    m.credAvatarInitial = uiLabel("S", 320, 180, 124, 124, 26, "extrabold", "0xFFFFFFFF", "center")
    m.credGroup.appendChild(m.credAvatarInitial)
    m.credPicture = uiGroup(0, 0)
    m.credGroup.appendChild(m.credPicture)
    m.credTitle = uiLabel("", 320, 328, 640, 48, 20, "bold", "0xFFFFFFFF", "left")
    m.credGroup.appendChild(m.credTitle)
    m.credCaption = uiLabel("", 320, 384, 640, 33, 13, "regular", "0x9AA0AAFF", "left")
    m.credGroup.appendChild(m.credCaption)
    ' the PIN dots: one per character, at least four; each dot
    ' carries Android's 1.5dp (3px) border — solid white when
    ' filled, white at 0.25 when empty (refreshCredDots tints
    ' and sizes the ring with its dot)
    m.credDotsGroup = uiGroup(320, 446)
    m.credDots = []
    m.credDotRings = []
    for i = 0 to 7
        cell = uiGroup(i * 58, 0)
        dot = uiRound(2, 2, 26, 26, 13, "0xFFFFFF24")
        ring = uiRing(2, 2, 26, 26, 13, 3, "0xFFFFFF40")
        cell.appendChild(dot)
        cell.appendChild(ring)
        m.credDotsGroup.appendChild(cell)
        m.credDots.push(dot)
        m.credDotRings.push(ring)
    end for
    m.credDotsGroup.visible = false
    m.credGroup.appendChild(m.credDotsGroup)
    m.credError = CreateObject("roSGNode", "Label")
    m.credError.font = uiFont(12.5, "medium")
    m.credError.translation = [320, 520]
    m.credError.width = 640
    m.credError.height = 120
    m.credError.wrap = true
    m.credError.vertAlign = "top"
    m.credError.color = "0xEF4444FF"
    m.credError.visible = false
    m.credGroup.appendChild(m.credError)
    ' Cancel: the outlined pill; TV focus paints it white with
    ' ink text (dpadFocusable without scaleOnFocus)
    m.cancelBtn = uiGroup(1040, 880)
    m.cancelBtnBg = uiRound(0, 0, 276, 88, 44, "0xFFFFFF00")
    m.cancelRing = uiRing(0, 0, 276, 88, 44, 2, "0xFFFFFF33")
    m.cancelBtnLabel = uiLabel("Cancel", 0, 0, 276, 88, 14, "semibold", "0xFFFFFFFF", "center")
    m.cancelBtn.appendChild(m.cancelBtnBg)
    m.cancelBtn.appendChild(m.cancelRing)
    m.cancelBtn.appendChild(m.cancelBtnLabel)
    m.credGroup.appendChild(m.cancelBtn)
    ' Unlock: the accent pill, enabled only with a non-blank
    ' secret; TV focus paints it white with ink text too
    m.unlockBtn = uiGroup(1340, 880)
    m.unlockBtnBg = uiRound(0, 0, 276, 88, 44, "0xFFFFFF1F")
    m.unlockBtnLabel = uiLabel("Unlock", 0, 0, 276, 88, 14, "bold", "0xFFFFFF61", "center")
    m.unlockBtn.appendChild(m.unlockBtnBg)
    m.unlockBtn.appendChild(m.unlockBtnLabel)
    m.credGroup.appendChild(m.unlockBtn)
end sub

sub refreshCredDots()
    ' the dialog's PIN dots (ProfileCredentialDialog): one dot
    ' per typed character, at least four shown; a filled dot is
    ' AccentLight at 15dp with a solid white border, an empty
    ' one white at 0.14 at 13dp with the border at white 0.25
    if m.credDotsGroup = invalid then return
    isPin = (m.selectedProfile <> invalid and m.selectedProfile.needs = "pin")
    m.credDotsGroup.visible = isPin
    if not isPin then return
    secret = ""
    if m.credBox <> invalid and m.credBox.text <> invalid then secret = m.credBox.text
    n = len(secret)
    shown = n
    if shown < 4 then shown = 4
    if shown > 8 then shown = 8
    for i = 0 to m.credDots.count() - 1
        dot = m.credDots[i]
        ring = m.credDotRings[i]
        dot.visible = (i < shown)
        ring.visible = (i < shown)
        if i < n
            uiTint(dot, "0x1ED760FF")
            dot.width = 30
            dot.height = 30
            dot.translation = [0, 0]
            uiTint(ring, "0xFFFFFFFF")
            ring.width = 30
            ring.height = 30
            ring.translation = [0, 0]
        else
            uiTint(dot, "0xFFFFFF24")
            dot.width = 26
            dot.height = 26
            dot.translation = [2, 2]
            uiTint(ring, "0xFFFFFF40")
            ring.width = 26
            ring.height = 26
            ring.translation = [2, 2]
        end if
    end for
end sub

sub buildPairedStage()
    ' PairingStep.Paired: a lone progress indicator in
    ' AccentLight until the shell swaps the screen
    m.pairedSpinner = CreateObject("roSGNode", "BusySpinner")
    m.pairedSpinner.translation = [924, 504]
    m.pairedGroup.appendChild(m.pairedSpinner)
    if m.pairedSpinner.poster <> invalid
        m.pairedSpinner.poster.width = 72
        m.pairedSpinner.poster.height = 72
        uiTint(m.pairedSpinner.poster, "0x1ED760FF")
    end if
end sub

function pairDisc(x as integer, y as integer, d as integer, color as string) as object
    ' a true disc: a Rectangle seen through a circular MaskGroup
    ' mask (the gate's ring-disc mechanism — a 9-patch round rect
    ' is not a circle at these sizes). d must be one of the
    ' generated mask sizes.
    g = CreateObject("roSGNode", "MaskGroup")
    if uiHasMask(d, d, d \ 2)
        g.maskUri = "pkg:/images/ui/mask_" + d.toStr() + "x" + d.toStr() + "_r" + (d \ 2).toStr() + ".png"
        g.maskSize = [uiMaskDim(d), uiMaskDim(d)]
        g.opacity = 0.99
    end if
    g.translation = [x, y]
    r = CreateObject("roSGNode", "Rectangle")
    r.width = d
    r.height = d
    r.color = color
    g.appendChild(r)
    return g
end function

function trimSpaces(s as string) as string
    out = s
    while out <> "" and thIsSpace(left(out, 1))
        out = mid(out, 2)
    end while
    while out <> "" and thIsSpace(right(out, 1))
        out = left(out, len(out) - 1)
    end while
    return out
end function

sub showState(state as string)
    m.state = state
    if state = "code" then refreshLocalFoundLabel()
    ' the header follows the step: the compact row over the code
    ' card, the stacked header over the other steps
    if state = "code" or state = "short"
        m.headerRow.visible = true
        m.headerStack.visible = false
    else
        m.headerRow.visible = false
        m.headerStack.visible = true
        layoutHeaderStack()
        if state = "profiles" or state = "paired" then layoutProfileStage()
    end if
    m.codeGroup.visible = (state = "code")
    m.shortGroup.visible = (state = "short")
    m.fingerprintGroup.visible = (state = "fingerprint")
    m.profileGroup.visible = (state = "profiles")
    m.pairedGroup.visible = (state = "paired")
    if state = "paired"
        m.pairedGroup.setFocus(true)
    else if state = "code"
        m.codeKeyboard.setFocus(true)
    else if state = "short"
        focusShortCard()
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
            if m.matchesIcon <> invalid then m.matchesIcon.visible = false
        else if m.state = "profiles"
            m.profileSpinner.visible = true
        end if
    else
        m.continueSpinner.visible = false
        m.continueBtnLabel.visible = true
        m.matchesSpinner.visible = false
        m.matchesBtnLabel.visible = true
        if m.matchesIcon <> invalid then m.matchesIcon.visible = true
        m.profileSpinner.visible = false
    end if
    refreshStyles()
end sub

sub onScreenFocus()
    ' MainScene hands focus to this whole screen; forward it to the
    ' current state's primary control.
    if not m.top.hasFocus() then return
    onShown()
    if m.credOpen
        m.credKeyboard.setFocus(true)
    else if m.state = "code"
        m.codeKeyboard.setFocus(true)
    else if m.state = "short"
        focusShortCard()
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
    if m.top.noticeBanner = invalid then m.noticeText = "" else m.noticeText = m.top.noticeBanner
    layoutHeaderRow()
    layoutHeaderStack()
    if m.state = "profiles" or m.state = "paired" then layoutProfileStage()
end sub

sub onFocusChanged()
    refreshStyles()
end sub

' ------------------------------------------------------------- focus styles
' Android TV focus treatment (feature/pairing's DpadFocusable):
' a control built with scaleOnFocus (the pills on the pairing
' cards) gets a white ring and a 1.028 lift; a control without
' it (the dialog's Cancel / Unlock) is painted white with ink
' content. The profile bubbles have their own treatment in
' refreshRowStyles. SceneGraph gets the same reads via colour
' swaps and group scale.

sub styleRingButton(btn as object, ring as object, focused as boolean)
    if focused
        uiTint(ring, "0xFFFFFFFF")
        btn.scale = [1.028, 1.028]
    else
        uiTint(ring, "0xFFFFFF00")
        btn.scale = [1.0, 1.0]
    end if
end sub

sub refreshStyles()
    ' the step pills follow the step, in both header variants
    active = stepIndexForState()
    styleSteps(m.stepPillsRow, active)
    styleSteps(m.stepPillsStack, active)

    ' Continue (CodeEntryCard's Button: a white pill with ink
    ' text; disabled while the code is blank or a call runs —
    ' white at 0.12, text at 0.38, like Android's disabled
    ' colours)
    if m.codeRaw = "" or m.busy
        uiTint(m.continueBtnBg, "0xFFFFFF1F")
        m.continueBtnLabel.color = "0xFFFFFF61"
    else
        uiTint(m.continueBtnBg, "0xFFFFFFFF")
        m.continueBtnLabel.color = "0x0A0C14FF"
    end if
    styleRingButton(m.continueBtn, m.continueRing, m.continueBtn.hasFocus())

    ' the short-code buttons: outlined pills brighten their ring, the
    ' white Get a new code takes the white focus ring
    for each b in [[m.shortOfferBtn, m.shortOfferRing], [m.demoBtn, m.demoRing], [m.typeCodeBtn, m.typeCodeRing], [m.shortDemoBtn, m.shortDemoRing]]
        if b[0] <> invalid
            if b[0].hasFocus()
                uiTint(b[1], "0xFFFFFFFF")
                b[0].scale = [1.028, 1.028]
            else
                uiTint(b[1], "0xFFFFFF38")
                b[0].scale = [1.0, 1.0]
            end if
        end if
    end for
    if m.newCodeBtn <> invalid then styleRingButton(m.newCodeBtn, m.newCodeRing, m.newCodeBtn.hasFocus())

    ' Matches (the accent pill; ring + lift on focus)
    styleRingButton(m.matchesBtn, m.matchesRing, m.matchesBtn.hasFocus())

    ' Doesn't match (outlined; its ring brightens to white and
    ' it lifts on focus, its content stays TextSoft)
    if m.doesntBtn.hasFocus()
        uiTint(m.doesntRing, "0xFFFFFFFF")
        m.doesntBtn.scale = [1.028, 1.028]
    else
        uiTint(m.doesntRing, "0xFFFFFF38")
        m.doesntBtn.scale = [1.0, 1.0]
    end if

    ' Unlock: the dialog's accent pill, enabled only with a
    ' non-blank secret (Android's disabled colours otherwise);
    ' focus paints it white with ink text
    secret = ""
    if m.credBox <> invalid and m.credBox.text <> invalid then secret = m.credBox.text
    if m.unlockBtn.hasFocus()
        uiTint(m.unlockBtnBg, "0xFFFFFFFF")
        m.unlockBtnLabel.color = "0x0A0C14FF"
    else if secret = ""
        uiTint(m.unlockBtnBg, "0xFFFFFF1F")
        m.unlockBtnLabel.color = "0xFFFFFF61"
    else
        uiTint(m.unlockBtnBg, m.theme.accent)
        m.unlockBtnLabel.color = m.theme.on_accent
    end if

    ' Cancel: the dialog's outlined pill; focus paints it white
    ' with ink text
    if m.cancelBtn.hasFocus()
        uiTint(m.cancelBtnBg, "0xFFFFFFFF")
        m.cancelBtnLabel.color = "0x0A0C14FF"
    else
        uiTint(m.cancelBtnBg, "0xFFFFFF00")
        m.cancelBtnLabel.color = "0xFFFFFFFF"
    end if

    ' Empty-profiles OK (accent pill; ring + lift on focus)
    if m.profileEmptyBtn <> invalid and m.profileEmptyRing <> invalid
        styleRingButton(m.profileEmptyBtn, m.profileEmptyRing, m.profileEmptyBtn.hasFocus())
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
    ' PairingViewModel.onCodeChanged: typing over the code drops
    ' any fingerprint a pairing link supplied (the link's code is
    ' filled in programmatically under the reformatting guard, so
    ' this only fires for real edits).
    m.linkFingerprint = ""
    m.linkFingerprintSet = false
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
    refreshCodeTiles()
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
    ' A typed submit drops any link fingerprint first
    ' (PairingViewModel.submitCode(keepLinkFingerprint = false)).
    m.linkFingerprint = ""
    m.linkFingerprintSet = false
    submitParsedCode()
end sub

sub submitParsedCode()
    if m.busy then return
    if not parsePairingCode(m.codeRaw)
        setError(m.codeError, "Enter the 16-character pairing code shown in SoulSync Settings.")
        return
    end if
    setError(m.codeError, invalid)
    setBusy(true)
    ' On the home network: ask the found server directly (same
    ' sealed answer, same verification); anything short of a
    ' verified answer falls back to connect.ssync.net, so nothing
    ' that worked before stops (PairingViewModel.submitCode).
    if m.localServer <> invalid
        startLocalLookup()
    else
        startLookup(m.codeHash)
    end if
end sub

' ----------------------------------------------------- local server scan
' PairingViewModel.init: as the screen opens, look once for a
' SoulSync on this network. Android's find() probes every host on
' the device's private /24s concurrently (48-permit semaphore)
' and keeps the responders in host order, distinct by lookup_id;
' the ViewModel keeps the first.
'
' DIVERGENCE: Roku has no background thread pool on the render
' thread, so the scan runs as a window of 24 concurrent LocalTask
' hello probes fed from the same host list; the result is the
' same (responders in host order, first kept), only the
' concurrency mechanism differs. The scan result lands whenever
' it lands: like Android, submit uses the found server only once
' the scan has COMPLETED (m.localServer is set at the end, never
' mid-scan).

function ownIpAddresses() as object
    out = []
    di = CreateObject("roDeviceInfo")
    if di = invalid then return out
    addrs = di.GetIPAddrs()
    if addrs = invalid then return out
    for each iface in addrs
        v = addrs[iface]
        if rkType(v) = "String" or rkType(v) = "roString" then out.Push(v)
    end for
    return out
end function

sub startLocalScan()
    m.scanHosts = lfHomeHosts(ownIpAddresses())
    m.scanFound = {}
    m.scanNext = 0
    m.scanInFlight = 0
    m.scanDone = false
    if m.scanHosts.count() = 0
        finishLocalScan()
        return
    end if
    pumpLocalScan()
end sub

sub pumpLocalScan()
    while m.scanInFlight < 24 and m.scanNext < m.scanHosts.count()
        host = m.scanHosts[m.scanNext]
        m.scanNext = m.scanNext + 1
        task = CreateObject("roSGNode", "LocalTask")
        if task = invalid
            ' Creation failed: count the host as probed-and-dead
            ' and keep the scan moving.
            if m.scanNext >= m.scanHosts.count() and m.scanInFlight = 0
                finishLocalScan()
            end if
        else
            m.scanInFlight = m.scanInFlight + 1
            m.top.appendChild(task)
            task.observeField("outcome", "onHelloOutcomeField")
            task.operation = "hello"
            task.host = host
            task.control = "RUN"
        end if
    end while
end sub

sub onHelloOutcomeField(event as object)
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid then return
    host = task.host
    if task.outcome = "found"
        m.scanFound[host] = { base_url: task.foundBaseUrl, fingerprint: task.fingerprint, lookup_id: task.lookupId }
    end if
    m.top.removeChild(task)
    m.scanInFlight = m.scanInFlight - 1
    if m.scanNext < m.scanHosts.count()
        pumpLocalScan()
    else if m.scanInFlight = 0
        finishLocalScan()
    end if
end sub

sub finishLocalScan()
    m.scanDone = true
    ' First responder in host order (Android's distinct-by
    ' lookup_id + firstOrNull keeps exactly this one).
    for each host in m.scanHosts
        if m.scanFound.DoesExist(host)
            m.localServer = m.scanFound[host]
            exit for
        end if
    end for
    if m.state = "code" then refreshLocalFoundLabel()
end sub

' --------------------------------------------------------- local lookup

sub startLocalLookup()
    ' LocalTask operation "lookup" owns the local POST + HPKE open
    ' + Ed25519 verify against the found server. It takes the
    ' code_hash (for the verifier's info binding) — the raw code
    ' never enters the task; the selector is derived inside it.
    task = CreateObject("roSGNode", "LocalTask")
    if task = invalid
        ' No local task: straight to the relay, the same fallback
        ' any unverified local outcome gets.
        startLookup(m.codeHash)
        return
    end if
    m.localLookupTask = task
    m.top.appendChild(task)
    task.observeField("outcome", "onLocalLookupOutcomeField")
    task.operation = "lookup"
    task.baseUrl = m.localServer.base_url
    task.codeHash = m.codeHash
    task.control = "RUN"
end sub

sub onLocalLookupOutcomeField(event as object)
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid then task = m.localLookupTask
    if task = invalid then return
    outcome = task.outcome
    if outcome = "verified" and task.answer <> invalid
        m.answer = task.answer
    end if
    m.top.removeChild(task)
    if m.localLookupTask <> invalid and m.localLookupTask.isSameNode(task) then m.localLookupTask = invalid
    if outcome = "verified" and m.answer <> invalid
        onLookupOutcome("verified", 0, "")
    else
        ' Anything short of a verified answer — unreachable,
        ' rate-limited, unknown selector — falls back to the
        ' relay lookup, and the RELAY's outcome is what the user
        ' sees (PairingViewModel.submitCode).
        startLookup(m.codeHash)
    end if
end sub

' ------------------------------------------------------- pairing links

' A soulsync://pair link delivered to the channel (MainScene's
' deep-link routing — the Roku analogue of Android's ACTION_VIEW
' intent into MainActivity.takeLink). Returns true when the text
' was a pairing link (or tried to be); MainScene ignores anything
' else. DIVERGENCE: Android TV receives the link by intent; a
' Roku channel receives launch arguments — the parse and the
' screen behavior after it are the same code path either way.
function applyPairingLink(raw as string) as boolean
    if not plIsPairingLink(raw) then return false
    parsed = plParse(raw)
    if parsed.ok
        startFromLink(parsed)
    else
        showLinkProblem(parsed.message)
    end if
    return true
end function

sub startFromLink(parsed as object)
    ' PairingViewModel.startFromLink: fill the code in and look it
    ' up, keeping the link's fingerprint — the user still confirms
    ' the fingerprint, as with a typed code, and the answer must
    ' match the link's on top of that. Android builds a FRESH
    ' CodeEntry step for it (localServer display null), which is
    ' what m.fromLink records for refreshLocalFoundLabel.
    ' DIVERGENCE: Android cancels any in-flight lookup when a link
    ' arrives; Roku tasks can't be cancelled mid-flight, so a link
    ' that arrives while a lookup is running is dropped and the
    ' in-flight pairing continues. (At channel launch — the normal
    ' delivery — nothing is in flight.)
    if m.busy then return
    stopShortTask()
    m.fromLink = true
    m.linkFingerprint = parsed.fingerprint
    m.linkFingerprintSet = (parsed.fingerprint <> "")
    m.codeRaw = parsed.code
    if m.codeBox <> invalid
        m.reformatting = true
        m.codeBox.text = groupCode(parsed.code)
        m.reformatting = false
    end if
    refreshCodeTiles()
    setError(m.codeError, invalid)
    showState("code")
    submitParsedCode()
end sub

sub showLinkProblem(message as string)
    ' PairingViewModel.showLinkProblem: a link that couldn't be
    ' read says so over the normal code boxes (a fresh CodeEntry
    ' carrying the message; the found local server stays — that
    ' CodeEntry passes localServer explicitly, so the "found"
    ' label shows again: fromLink clears here).
    stopShortTask()
    m.fromLink = false
    m.linkFingerprint = ""
    m.linkFingerprintSet = false
    m.codeRaw = ""
    m.codeHash = ""
    if m.codeBox <> invalid
        m.reformatting = true
        m.codeBox.text = ""
        m.reformatting = false
    end if
    refreshCodeTiles()
    showState("code")
    setError(m.codeError, message)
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
    if m.lookupTask <> invalid and m.lookupTask.isSameNode(task) then m.lookupTask = invalid
    onLookupOutcome(outcome, retry, message)
end sub

sub onLookupOutcome(outcome as string, retryAfterSeconds as integer, userMessage as string)
    ' Outcome mapping, LookupOutcome -> screen states (shared by
    ' the relay lookup and a verified local lookup):
    '   verified         -> fingerprint state, after the pairing
    '                       link's fingerprint check below
    '   rate_limited     -> code state, "too many attempts" error
    '   version_mismatch -> code state, update-the-app error
    '   unreachable (and anything else) -> code state, with the
    '                       task's PairingMessages copy (unknown
    '                       code / relay error / no internet / bad
    '                       answer — the relay still can't tell an
    '                       unknown code from an expired one)
    setBusy(false)
    if outcome = "verified" and m.answer = invalid then outcome = "unreachable"
    if outcome = "verified" and m.linkFingerprintSet
        ' The link named a server; the answer must be that server.
        answerFp = ""
        if m.answer.DoesExist("fingerprint") and m.answer.fingerprint <> invalid then answerFp = m.answer.fingerprint
        if answerFp <> m.linkFingerprint
            resetToCodeEntry("The server that answered isn't the one in the QR code, so pairing stopped. Make a new code in SoulSync and try again.")
            return
        end if
    end if
    if outcome = "verified"
        ' -> ConfirmFingerprint
        m.fpName = ""
        if m.answer <> invalid and m.answer.DoesExist("server_name") and m.answer.server_name <> invalid then m.fpName = m.answer.server_name
        renderFingerprint()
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
        if userMessage = "" then userMessage = pmFallback()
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
    stopShortTask()
    m.linked = false
    m.fpBody.text = "Check this server fingerprint matches the one SoulSync shows with your pairing code:"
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
    refreshCodeTiles()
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
    ' CandidateAddress.classifyUrl), probe the LAN group first,
    ' then the rest in awayOrder (iplAwayOrder: direct public
    ' first, then tailscale, then tunnels/custom) with
    ' GET /api/devices/me (alive = 2xx or 401, 2.5s per probe),
    ' take the first alive candidate, and redeem the code
    ' EXACTLY ONCE against it. The code is single-use: redeeming
    ' per candidate, as this screen used to, burned the code on
    ' the first dead-or-alive candidate and made every later
    ' candidate fail.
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
    for each u in iplAwayOrder(rest)
        ordered.Push(u)
    end for
    m.admitProbeList = ordered
    m.admitProbeIndex = 0
    startProbeCandidate()
end sub

sub startProbeCandidate()
    if m.admitProbeList = invalid or m.admitProbeIndex >= m.admitProbeList.count()
        ' No candidate probed alive: the relay found the server
        ' but none of its addresses answered — Android stays on
        ' ConfirmFingerprint with PairingMessages.CANT_CONNECT
        ' (#2328), it does not go back to code entry.
        onAdmitOutcome("cantConnect", "")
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

function trimTrailingSlashes(url as string) as string
    ' CandidateAddressRacer.raceGroup probes candidate.url
    ' .trimEnd('/') and returns the TRIMMED base; that trimmed
    ' value is what Android works with from there and persists
    ' as lastWorkingBaseUrl.
    out = url
    while right(out, 1) = "/"
        out = left(out, len(out) - 1)
    end while
    return out
end function

sub onProbeOutcomeField(event as object)
    task = invalid
    if event <> invalid then task = event.getRoSGNode()
    if task = invalid then task = m.probeTask
    if task = invalid then return
    alive = task.probeAlive
    url = task.baseUrl
    m.top.removeChild(task)
    if m.probeTask <> invalid and m.probeTask.isSameNode(task) then m.probeTask = invalid
    if alive
        m.baseUrl = trimTrailingSlashes(url)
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
        redeemFailed(-1)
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
    status = task.httpStatus
    joined = invalid
    if outcome = "success" and task.pickedProfileId <> invalid and task.pickedProfileId <> ""
        joined = pairedRecordFromPick(task)
    end if
    m.top.removeChild(task)
    if m.redeemTask <> invalid and m.redeemTask.isSameNode(task) then m.redeemTask = invalid
    if joined <> invalid
        ' a linked device's grant named its profile (DESIGN-CONNECT
        ' 11.5): the server already put this device on it, no pick
        if not persistPairedRecord(joined)
            resetToCodeEntry("Could not save the pairing on this device. Try again.")
            return
        end if
        setBusy(false)
        showState("paired")
        m.top.paired = true
    else if outcome = "success"
        m.unprofiledToken = token
        startProfiles()
    else
        ' PairingViewModel parity: a failed redeem goes back to
        ' CodeEntry with PairingMessages.forRedeemStatus — the
        ' AdmitResult.Failed HTTP status (404 the code was used,
        ' 429 too many tries, 0 the server never answered), or -1
        ' for the non-Failed results ("expired" from a 401/409
        ' here, "invalid_credentials" from a 403), which read as
        ' the fallback. The expired-session copy is only for
        ' UnprofiledTokenExpired at the profiles/pick stages,
        ' where a token exists that can actually expire.
        if outcome = "failed"
            redeemFailed(status)
        else
            redeemFailed(-1)
        end if
    end if
end sub

sub redeemFailed(status as integer)
    resetToCodeEntry(pmForRedeemStatus(status))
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
    if m.profilesTask <> invalid and m.profilesTask.isSameNode(task) then m.profilesTask = invalid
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
    else if outcome = "cantConnect"
        ' The server was found but no address answered: Android
        ' stays on ConfirmFingerprint with CANT_CONNECT.
        setBusy(false)
        showState("fingerprint")
        setError(m.fpError, pmCantConnect())
    else if outcome = "profilesFailed" or outcome = "invalidCredentials" or outcome = "failed"
        ' Android stays on ConfirmFingerprint with this message.
        setBusy(false)
        showState("fingerprint")
        setError(m.fpError, "Could not load profiles from your SoulSync server.")
    else
        ' Anything else: back to CodeEntry with the fallback
        ' message (PairingMessages.FALLBACK).
        resetToCodeEntry(pmFallback())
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
    m.rowParts = []
    m.pictures = {}
    m.profileFocus = 0
    m.rowWindow = 0
    m.profileRows.translation = [0, 0]

    ' Empty list: an explicit empty state with its own focusable
    ' OK button (below), never an empty screen with dead focus.
    m.profilesEmpty = (m.profiles.count() = 0)
    if m.profileEmpty <> invalid then m.profileEmpty.visible = m.profilesEmpty
    if m.profileEmptyBtn <> invalid then m.profileEmptyBtn.visible = m.profilesEmpty

    ' The bubbles (ProfileBubbleCard): a 108dp gradient disc
    ' with the profile's initial, a lock badge when the profile
    ' needs a PIN or password, and the name under it, in a
    ' 136dp column at 26dp spacing. The gradient is Android's
    ' PROFILE_GRADIENTS by index, baked as a disc sprite
    ' (pairing_grad_<i>.png). The row is centred until it
    ' outgrows the frame, then it starts at the 24dp content
    ' padding and window-scrolls like Android's LazyRow.
    n = m.profiles.count()
    total = 0
    if n > 0 then total = n * 272 + (n - 1) * 52
    startX = (1920 - total) \ 2
    if total > 1824 then startX = 48
    for i = 0 to n - 1
        profile = m.profiles[i]
        col = uiGroup(startX + i * 324, 14)
        col.id = "profileRow" + stri(i)
        col.scaleRotateCenter = [136, 148]

        ' the disc's ring: white at 0.22 (1.5dp) at rest, solid
        ' white (3.5dp) focused — two true discs behind the
        ' gradient, the wider one showing as the wider ring
        rimFocus = pairDisc(21, 13, 230, "0xFFFFFFFF")
        rimFocus.visible = false
        col.appendChild(rimFocus)
        rimIdle = pairDisc(25, 17, 222, "0xFFFFFF38")
        col.appendChild(rimIdle)
        disc = CreateObject("roSGNode", "Poster")
        disc.uri = "pkg:/images/ui/pairing_grad_" + (i mod 6).toStr() + ".png"
        disc.translation = [28, 20]
        disc.width = 216
        disc.height = 216
        disc.loadDisplayMode = "scaleToFill"
        col.appendChild(disc)
        nm = ""
        if profile.name <> invalid then nm = profile.name
        initial = "S"
        t = trimSpaces(nm)
        if t <> "" then initial = ucase(left(t, 1))
        letter = uiLabel(initial, 28, 20, 216, 216, 40, "extrabold", "0xFFFFFFFF", "center")
        col.appendChild(letter)
        col.appendChild(pairPicture(profile, "p" + i.toStr(), 28, 20, 216, [disc, letter]))

        if profile.needs <> invalid and profile.needs <> ""
            ' the lock badge at the disc's bottom end: a dark
            ' disc (0xEB0E121E) with an AccentLight lock
            badge = uiGroup(184, 176)
            badge.appendChild(uiRound(0, 0, 60, 60, 30, "0x0E121EEB"))
            badge.appendChild(uiRing(0, 0, 60, 60, 30, 3, "0xFFFFFF47"))
            badge.appendChild(uiIcon("lock", 15, 15, 30, "0x1ED760FF"))
            col.appendChild(badge)
        end if

        nameLbl = uiLabel(nm, 0, 260, 272, 36, 15, "semibold", "0xB3B3B3FF", "center")
        col.appendChild(nameLbl)

        col.observeField("focusedChild", "onFocusChanged")
        m.profileRows.appendChild(col)
        m.rowNodes.push(col)
        m.rowParts.push({ rimIdle: rimIdle, rimFocus: rimFocus, name: nameLbl })
    end for
    refreshRowStyles()
end sub

' a profile's own picture over its letter. The letter and its
' disc stay until the picture has loaded, then step aside: a
' picture that never comes (an older server refuses it here)
' leaves the tile as it was
function pairPicture(profile as object, key as string, x as integer, y as integer, size as integer, behind as object) as object
    art = uiArt("", x, y, size, size, size \ 2, "")
    ' clear, not hidden: a hidden poster need not load at all
    art.group.opacity = 0
    url = pairPictureUrl(m.baseUrl, profile)
    if url = "" then return art.group
    art.poster.id = "pic_" + key
    m.pictures[art.poster.id] = { group: art.group, behind: behind }
    if left(url, len(m.baseUrl) + 1) = m.baseUrl + "/"
        ' only this server is shown the token
        agent = CreateObject("roHttpAgent")
        agent.SetCertificatesFile("common:/certs/ca-bundle.crt")
        agent.AddHeader("Authorization", "Bearer " + m.unprofiledToken)
        art.poster.setHttpAgent(agent)
    end if
    art.poster.observeField("loadStatus", "onPairPicture")
    art.poster.uri = url
    return art.group
end function

sub onPairPicture(event as object)
    if event.getData() <> "ready" then return
    it = m.pictures[event.getNode()]
    if it = invalid then return
    ' 0.99: see uiArt
    it.group.opacity = 0.99
    for each n in it.behind
        n.visible = false
    end for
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
    ' Window scroll: 5 bubbles visible (the 272px columns at
    ' 324px pitch across the frame, Android's LazyRow slice).
    if index < m.rowWindow then m.rowWindow = index
    if index > m.rowWindow + 4 then m.rowWindow = index - 4
    m.profileRows.translation = [-m.rowWindow * 324, 0]
    if m.rowNodes.count() > 0
        m.rowNodes[index].setFocus(true)
    else
        m.profileGroup.setFocus(true)
    end if
    refreshRowStyles()
end sub

sub refreshRowStyles()
    ' ProfileBubbleCard's focus read: the column scales to 1.12,
    ' the disc's ring goes solid white at 3.5dp, and the name
    ' turns white and Bold (TextSoft SemiBold at rest)
    if m.rowParts = invalid or m.rowNodes = invalid then return
    for i = 0 to m.rowNodes.count() - 1
        row = m.rowNodes[i]
        parts = m.rowParts[i]
        if row.hasFocus()
            row.scale = [1.12, 1.12]
            parts.rimIdle.visible = false
            parts.rimFocus.visible = true
            parts.name.color = "0xFFFFFFFF"
            parts.name.font = uiFont(15, "bold")
        else
            row.scale = [1.0, 1.0]
            parts.rimIdle.visible = true
            parts.rimFocus.visible = false
            parts.name.color = "0xB3B3B3FF"
            parts.name.font = uiFont(15, "semibold")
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
    ' ProfileCredentialDialog's header: the profile's gradient
    ' avatar (PROFILE_GRADIENTS by its index in the list) with
    ' its initial, its name, and the prompt for its credential
    ' kind — Android's dialog copy, not a form title
    idx = 0
    for i = 0 to m.profiles.count() - 1
        if idToString(m.profiles[i].id) = idToString(profile.id) then idx = i
    end for
    if m.credAvatar <> invalid then m.credAvatar.uri = "pkg:/images/ui/pairing_grad_" + (idx mod 6).toStr() + ".png"
    nm = ""
    if profile.name <> invalid then nm = profile.name
    if m.credAvatarInitial <> invalid
        t = trimSpaces(nm)
        if t <> "" then m.credAvatarInitial.text = ucase(left(t, 1)) else m.credAvatarInitial.text = "S"
        m.credAvatar.visible = true
        m.credAvatarInitial.visible = true
        while m.credPicture.getChildCount() > 0
            m.credPicture.removeChildIndex(0)
        end while
        m.credPicture.appendChild(pairPicture(profile, "cred", 320, 180, 124, [m.credAvatar, m.credAvatarInitial]))
    end if
    m.credTitle.text = nm
    if profile.needs = "pin"
        m.credCaption.text = "Enter your PIN"
        if m.credBox <> invalid then m.credBox.hintText = "PIN"
    else
        m.credCaption.text = "Enter your password"
        if m.credBox <> invalid then m.credBox.hintText = "Password"
    end if
    if m.credBox <> invalid
        m.credBox.text = ""
    end if
    setError(m.credError, invalid)
    setError(m.profileError, invalid)
    m.credGroup.visible = true
    m.credKeyboard.setFocus(true)
    refreshCredDots()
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
    refreshCredDots()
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
        onPickOutcome("failed", pmFallback(), invalid)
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
    if rkType(value) = "String" or rkType(value) = "roString" then return value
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
    if m.pickTask <> invalid and m.pickTask.isSameNode(task) then m.pickTask = invalid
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
        if message = "" then message = pmFallback()
        if m.credOpen
            setError(m.credError, message)
            m.credKeyboard.setFocus(true)
        else
            setError(m.profileError, message)
            focusProfileRow(m.profileFocus)
        end if
    end if
end sub

' ------------------------------------------------------- sign in with a code
' PairingViewModel.runShortCode: each DeviceCodeTask run is one session;
' a code that runs out is replaced on its own twice, then the card waits
' for "Get a new code". Approval lands on the same Verify step a typed
' code reaches, and its grant is redeemed like a typed code.

sub startShortCodeStatus()
    task = CreateObject("roSGNode", "DeviceCodeTask")
    if task = invalid then return
    m.shortStatusTask = task
    m.top.appendChild(task)
    task.observeField("event", "onShortStatusEvent")
    task.mode = "status"
    task.control = "RUN"
end sub

sub onShortStatusEvent(event as object)
    task = event.getRoSGNode()
    if task = invalid then return
    m.shortOffered = task.available
    task.unobserveField("event")
    m.top.removeChild(task)
    m.shortStatusTask = invalid
    m.shortOfferBtn.visible = m.shortOffered
    ' the way in with a code keeps the corner, the demo sits over it
    if m.shortOffered then m.demoBtn.translation = [216, 786] else m.demoBtn.translation = [216, 910]
    ' somebody may have gone on to the keyboard, or come in by a link
    if m.state <> "short" or m.shortTask <> invalid or not m.top.visible then return
    if m.shortOffered then startShortCode() else showState("code")
end sub

sub startShortCode()
    m.shortRefreshes = 0
    setError(m.codeError, invalid)
    showState("short")
    beginShortSession()
end sub

sub beginShortSession()
    stopShortTask()
    m.shortCode = ""
    m.shortStopped = false
    setError(m.shortError, invalid)
    refreshShortCard()
    focusShortCard()
    task = CreateObject("roSGNode", "DeviceCodeTask")
    if task = invalid
        stopShortCode(pmRelayError())
        return
    end if
    m.shortTask = task
    m.top.appendChild(task)
    task.observeField("event", "onShortEvent")
    task.mode = "run"
    task.deviceName = deviceName()
    task.appVersion = CreateObject("roAppInfo").GetVersion()
    task.control = "RUN"
end sub

sub onShortEvent(event as object)
    task = event.getRoSGNode()
    if task = invalid or m.shortTask = invalid or not m.shortTask.isSameNode(task) then return
    ev = task.event
    if ev = "started"
        m.shortCode = task.shortCode
        m.shortExpiresIn = task.expiresIn
        m.shortClock.Mark()
        m.shortTimer.control = "start"
        refreshShortCard()
    else if ev = "approved"
        answer = task.answer
        grant = task.grant
        stopShortTask()
        m.shortCode = ""
        ' -> ConfirmFingerprint, as a typed code (11.1 step 6)
        m.answer = answer
        m.codeRaw = grant
        m.linked = true
        m.linkFingerprint = ""
        m.linkFingerprintSet = false
        m.fpBody.text = "Check this fingerprint matches the one SoulSync showed when you approved:"
        m.fpName = ""
        if answer.DoesExist("server_name") and answer.server_name <> invalid then m.fpName = answer.server_name
        renderFingerprint()
        setError(m.fpError, invalid)
        showState("fingerprint")
    else if ev = "expired"
        stopShortTask()
        m.shortRefreshes = m.shortRefreshes + 1
        if m.shortRefreshes > 2
            stopShortCode("The code ran out. Get a new one when you're ready.")
        else
            beginShortSession()
        end if
    else if ev = "denied"
        stopShortCode("That was turned away in SoulSync. Get a new code to try again.")
    else if ev = "rate_limited"
        stopShortCode("Too many codes asked for. Try again in " + iplIntStr(task.retryAfterSeconds) + "s.")
    else if ev = "bad_answer" or ev = "failed"
        msg = task.userMessage
        if msg = "" then msg = pmFallback()
        stopShortCode(msg)
    end if
end sub

sub stopShortCode(message as string)
    stopShortTask()
    m.shortStopped = true
    setError(m.shortError, message)
    refreshShortCard()
    focusShortCard()
    refreshStyles()
end sub

' the running session ends: the task sees cancel within a quarter second
' and zeroes its key; nothing it says after this is read
sub stopShortTask()
    if m.shortTimer <> invalid then m.shortTimer.control = "stop"
    task = m.shortTask
    m.shortTask = invalid
    if task = invalid then return
    task.cancel = true
    task.unobserveField("event")
    m.top.removeChild(task)
end sub

sub cancelShortCode()
    stopShortTask()
    m.shortCode = ""
    m.shortStopped = false
    showState("code")
end sub

sub focusShortCard()
    if m.state <> "short" then return
    if m.shortStopped
        m.newCodeBtn.setFocus(true)
    else
        m.typeCodeBtn.setFocus(true)
    end if
    refreshStyles()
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
        ' the short code is the front page: back leaves from there, and comes
        ' back to it from the keyboard
        if m.state = "short"
            stopShortTask()
            return false
        end if
        if m.state = "code" and m.shortOffered
            if not m.busy then startShortCode()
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
            else if m.shortOfferBtn.hasFocus() and m.shortOfferBtn.visible
                startShortCode()
                return true
            else if m.demoBtn.hasFocus()
                m.top.demoAsked = true
                return true
            end if
            return false
        else if m.state = "short"
            if m.newCodeBtn.hasFocus() and m.newCodeBtn.visible
                m.shortRefreshes = 0
                beginShortSession()
                return true
            else if m.typeCodeBtn.hasFocus()
                cancelShortCode()
                return true
            else if m.shortDemoBtn.hasFocus()
                m.top.demoAsked = true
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
        offered = m.shortOfferBtn.visible
        if key = "down" and m.codeKeyboard.isInFocusChain()
            m.continueBtn.setFocus(true)
            refreshStyles()
            return true
        else if key = "up" and m.shortOfferBtn.hasFocus()
            m.demoBtn.setFocus(true)
            refreshStyles()
            return true
        else if key = "down" and m.demoBtn.hasFocus() and offered
            m.shortOfferBtn.setFocus(true)
            refreshStyles()
            return true
        else if key = "up" and (m.continueBtn.hasFocus() or m.demoBtn.hasFocus())
            m.codeKeyboard.setFocus(true)
            refreshStyles()
            return true
        else if key = "left" and (m.continueBtn.hasFocus() or m.codeKeyboard.isInFocusChain())
            ' the keyboard hands left back at its edge: the offer sits
            ' to its left, under the text column
            if offered then m.shortOfferBtn.setFocus(true) else m.demoBtn.setFocus(true)
            refreshStyles()
            return true
        else if key = "right" and (m.shortOfferBtn.hasFocus() or m.demoBtn.hasFocus())
            m.continueBtn.setFocus(true)
            refreshStyles()
            return true
        end if
        return false
    else if m.state = "short"
        if key = "up" and (m.typeCodeBtn.hasFocus() or m.shortDemoBtn.hasFocus()) and m.newCodeBtn.visible
            m.newCodeBtn.setFocus(true)
            refreshStyles()
            return true
        else if key = "right" and m.typeCodeBtn.hasFocus()
            m.shortDemoBtn.setFocus(true)
            refreshStyles()
            return true
        else if key = "left" and m.shortDemoBtn.hasFocus()
            m.typeCodeBtn.setFocus(true)
            refreshStyles()
            return true
        else if key = "down" and m.newCodeBtn.hasFocus()
            m.typeCodeBtn.setFocus(true)
            refreshStyles()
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
        ' the bubbles are a horizontal row (Android's LazyRow):
        ' left / right move along it
        if key = "right" and m.profileFocus < m.profiles.count() - 1
            focusProfileRow(m.profileFocus + 1)
            return true
        else if key = "left" and m.profileFocus > 0
            focusProfileRow(m.profileFocus - 1)
            return true
        end if
        return false
    end if
    return false
end function
