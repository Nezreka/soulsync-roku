' test_theme.brs — desktop-harness tests for the per-profile
' theme (source/player/theme.brs): the accent and canvas
' palette tables pinned byte-exact against Android's
' SoulSyncTheme.kt (SOULSYNC_ACCENT_SWATCHES /
' SOULSYNC_CANVASES, Android main dece11d, 0.8.4), the
' applyAccent / applyCanvas fallback rules, PanelGlass'
' derivation, the fixed tokens, and theme derivation from
' an hmParseSettings payload (source/player/homelogic.brs).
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
'            ~/workspace/soulsync-roku/source/player/theme.brs \
'            ~/workspace/soulsync-roku/tests/test_theme.brs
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

sub tpEq(name as string, got as string, want as string)
    if got = want
        tpCheck(name, true)
    else
        print "  want "; want; " got "; got
        tpCheck(name, false)
    end if
end sub

sub main()
    testAccentTable()
    testCanvasTable()
    testFallbacks()
    testFixedTokens()
    testPanelGlass()
    testDerivation()
    st = tpState()
    print "THEME TESTS: "; st.passed; " passed, "; st.failed; " failed"
    if st.failed = 0 then print "ALL PASS" else print "FAILURES PRESENT"
end sub

' ------------------------------------------------------------ the tables

sub testAccentTable()
    sw = thAccentSwatches()
    tpCheck("accents: six swatches", sw.Count() = 6)
    ' SOULSYNC_ACCENT_SWATCHES, in order: emerald, violet,
    ' ocean, amber, rose, crimson
    ids = ["emerald", "violet", "ocean", "amber", "rose", "crimson"]
    labels = ["Emerald", "Violet", "Ocean", "Amber", "Rose", "Crimson"]
    accents = ["0x1DB954FF", "0xA855F7FF", "0x38BDF8FF", "0xF59E0BFF", "0xF43F5EFF", "0xE50914FF"]
    lights = ["0x1ED760FF", "0xC084FCFF", "0x7DD3FCFF", "0xFBBF24FF", "0xFB7185FF", "0xF83842FF"]
    neons = ["0x22FF6BFF", "0xD8B4FEFF", "0xBAE6FDFF", "0xFDE68AFF", "0xFDA4AFFF", "0xFF6B72FF"]
    ons = ["0x04140AFF", "0xFFFFFFFF", "0x041019FF", "0x190E02FF", "0xFFFFFFFF", "0xFFFFFFFF"]
    for i = 0 to 5
        tpEq("accent " + ids[i] + ": id", sw[i].id, ids[i])
        tpEq("accent " + ids[i] + ": label", sw[i].label, labels[i])
        tpEq("accent " + ids[i] + ": accent", sw[i].accent, accents[i])
        tpEq("accent " + ids[i] + ": light", sw[i].light, lights[i])
        tpEq("accent " + ids[i] + ": neon", sw[i].neon, neons[i])
        tpEq("accent " + ids[i] + ": onAccent", sw[i].onAccent, ons[i])
    end for
end sub

sub testCanvasTable()
    cv = thCanvases()
    tpCheck("canvases: six canvases", cv.Count() = 6)
    ' SOULSYNC_CANVASES, in order: dark, dim, oled, nord,
    ' catppuccin, forest — fields in SoulSyncCanvas order:
    ' bg, ink, panel, panelSolid, panel2, surface, card,
    ' cardRaised, bgSecondary, bgRaised2
    ids = ["dark", "dim", "oled", "nord", "catppuccin", "forest"]
    labels = ["Dark", "Dim", "OLED", "Nord", "Catppuccin", "Forest"]
    fields = ["bg", "ink", "panel", "panelSolid", "panel2", "surface", "card", "cardRaised", "bgSecondary", "bgRaised2"]
    rows = [
        ["0x07070AFF", "0x0B0D14FF", "0x101017FF", "0x16161EFF", "0x131520FF", "0x121212FF", "0x14141CFF", "0x1A1A24FF", "0x1E1E2EFF", "0x2A2A2AFF"],
        ["0x161A22FF", "0x181C25FF", "0x1E2330FF", "0x232838FF", "0x232838FF", "0x1B1F29FF", "0x222736FF", "0x2A3042FF", "0x2B3144FF", "0x333A4DFF"],
        ["0x000000FF", "0x000000FF", "0x0A0A0AFF", "0x0E0E0EFF", "0x101010FF", "0x050505FF", "0x0C0C0CFF", "0x141414FF", "0x161616FF", "0x1E1E1EFF"],
        ["0x242933FF", "0x262B35FF", "0x2E3440FF", "0x333A47FF", "0x343B48FF", "0x2B303BFF", "0x313744FF", "0x3B4252FF", "0x3B4252FF", "0x434C5EFF"],
        ["0x11111BFF", "0x181825FF", "0x1E1E2EFF", "0x24243AFF", "0x262637FF", "0x181825FF", "0x232336FF", "0x313244FF", "0x313244FF", "0x45475AFF"],
        ["0x07100BFF", "0x0A140FFF", "0x0F1A14FF", "0x132019FF", "0x15221BFF", "0x0C1410FF", "0x111C16FF", "0x17241DFF", "0x1B2A22FF", "0x24352BFF"]
    ]
    for i = 0 to 5
        tpEq("canvas " + ids[i] + ": id", cv[i].id, ids[i])
        tpEq("canvas " + ids[i] + ": label", cv[i].label, labels[i])
        for f = 0 to 9
            tpEq("canvas " + ids[i] + ": " + fields[f], cv[i][fields[f]], rows[i][f])
        end for
    end for
end sub

' ------------------------------------------------------------ fallbacks
' SoulSyncColors.applyAccent / applyCanvas: the key is
' trimmed + lowercased; null and unknown both land on the
' FIRST entry (emerald / dark).

sub testFallbacks()
    tpEq("accent: null -> emerald", thAccentFor(invalid).id, "emerald")
    tpEq("accent: empty -> emerald", thAccentFor("").id, "emerald")
    tpEq("accent: unknown -> emerald", thAccentFor("chartreuse").id, "emerald")
    tpEq("accent: case folded", thAccentFor("VIOLET").id, "violet")
    tpEq("accent: trimmed", thAccentFor("  ocean ").id, "ocean")
    tpEq("accent: non-string -> emerald", thAccentFor(7).id, "emerald")
    tpEq("canvas: null -> dark", thCanvasFor(invalid).id, "dark")
    tpEq("canvas: empty -> dark", thCanvasFor("").id, "dark")
    tpEq("canvas: unknown -> dark", thCanvasFor("solarized").id, "dark")
    tpEq("canvas: case folded", thCanvasFor("Nord").id, "nord")
    tpEq("canvas: trimmed", thCanvasFor(" forest ").id, "forest")
    tpEq("canvas: non-string -> dark", thCanvasFor(true).id, "dark")
    ' the trim strips LF and CR too, not just space/tab
    tpEq("accent: LF/CR trimmed", thAccentFor(chr(10) + "rose" + chr(13)).id, "rose")
    tpEq("canvas: tab/LF trimmed", thCanvasFor(chr(9) + chr(10) + "OLED" + chr(13)).id, "oled")
    tpEq("keystr: all-whitespace -> empty", thKeyStr(" " + chr(9) + chr(10) + chr(13)), "")
end sub

' ------------------------------------------------------------ fixed tokens
' SoulSyncColors' val tokens: the same on every canvas.

sub testFixedTokens()
    t = thThemeFor({ accent_color: "rose", canvas_theme: "forest" })
    tpEq("fixed: text_primary", t.text_primary, "0xF4F5F7FF")
    tpEq("fixed: text_soft", t.text_soft, "0xB3B3B3FF")
    tpEq("fixed: text_secondary", t.text_secondary, "0x9AA0AAFF")
    tpEq("fixed: line (white 8%)", t.line, "0xFFFFFF14")
    tpEq("fixed: line_strong (white 12%)", t.line_strong, "0xFFFFFF1F")
    tpEq("fixed: danger", t.danger, "0xEF4444FF")
    tpEq("fixed: warning", t.warning, "0xFBBF24FF")
    tpEq("fixed: success", t.success, "0x4ADE80FF")
    tpEq("fixed: info", t.info, "0x38BDF8FF")
    tpEq("fixed: hi_res", t.hi_res, "0xD9F99DFF")
    ' PanelGlass: panelSolid at 0.72 alpha (0xB8)
    tpEq("glass: dark", thThemeFor(invalid).panel_glass, "0x16161EB8")
    tpEq("glass: nord", thThemeFor({ canvas_theme: "nord" }).panel_glass, "0x333A47B8")
    tpEq("glass: oled", thThemeFor({ canvas_theme: "oled" }).panel_glass, "0x0E0E0EB8")
    ' thAlpha swaps only the alpha byte
    tpEq("alpha: swap", thAlpha("0x1DB954FF", "30"), "0x1DB95430")
    tpEq("alpha: danger wash", thAlpha(thThemeFor(invalid).danger, "28"), "0xEF444428")
    ' a malformed-length color passes through untouched
    tpEq("alpha: short passthrough", thAlpha("0x12345", "30"), "0x12345")
    tpEq("alpha: long passthrough", thAlpha("0x1DB954FFEE", "30"), "0x1DB954FFEE")
    tpEq("alpha: empty passthrough", thAlpha("", "30"), "")
end sub

' ------------------------------------------------------------ panel glass
' PanelGlass on EVERY canvas: the canvas' panelSolid at
' 0.72 alpha (the 0xB8 byte), no exceptions.

sub testPanelGlass()
    ids = ["dark", "dim", "oled", "nord", "catppuccin", "forest"]
    glass = ["0x16161EB8", "0x232838B8", "0x0E0E0EB8", "0x333A47B8", "0x24243AB8", "0x132019B8"]
    for i = 0 to 5
        t = thThemeFor({ canvas_theme: ids[i] })
        tpEq("glass all: " + ids[i], t.panel_glass, glass[i])
        tpEq("glass all: " + ids[i] + " is panelSolid @B8", t.panel_glass, thAlpha(t.panel_solid, "B8"))
    end for
end sub

' ------------------------------------------------------------ derivation

sub testDerivation()
    ' the default theme is SoulSyncColors' initial state
    d = thDefaultTheme()
    tpEq("default: accent id", d.accent_id, "emerald")
    tpEq("default: canvas id", d.canvas_id, "dark")
    tpEq("default: bg", d.bg, "0x07070AFF")
    tpEq("default: accent", d.accent, "0x1DB954FF")
    tpEq("default: on_accent", d.on_accent, "0x04140AFF")

    ' a settings AA (hmParseSettings' shape) drives both picks
    t = thThemeFor({ accent_color: "violet", canvas_theme: "catppuccin" })
    tpEq("derived: accent", t.accent, "0xA855F7FF")
    tpEq("derived: accent_light", t.accent_light, "0xC084FCFF")
    tpEq("derived: accent_neon", t.accent_neon, "0xD8B4FEFF")
    tpEq("derived: on_accent", t.on_accent, "0xFFFFFFFF")
    tpEq("derived: bg", t.bg, "0x11111BFF")
    tpEq("derived: ink", t.ink, "0x181825FF")
    tpEq("derived: panel2", t.panel2, "0x262637FF")
    tpEq("derived: surface", t.surface, "0x181825FF")
    tpEq("derived: bg_secondary", t.bg_secondary, "0x313244FF")
    tpEq("derived: bg_raised2", t.bg_raised2, "0x45475AFF")

    ' from the wire: hmParseSettings over a settings payload
    payload = ParseJSON("{""settings"":{""accent_color"":""ocean"",""canvas_theme"":""dim""}}")
    s = hmParseSettings(payload)
    tpEq("wire: accent_color parsed", s.accent_color, "ocean")
    tpEq("wire: canvas_theme parsed", s.canvas_theme, "dim")
    wt = thThemeFor(s)
    tpEq("wire: accent", wt.accent, "0x38BDF8FF")
    tpEq("wire: bg", wt.bg, "0x161A22FF")
    tpEq("wire: card", wt.card, "0x222736FF")

    ' an older server sends no canvas_theme (PlayerSettings
    ' canvasTheme = null): the theme is the default canvas
    ' with the profile's accent intact
    old = hmParseSettings(ParseJSON("{""settings"":{""accent_color"":""amber""}}"))
    ot = thThemeFor(old)
    tpEq("wire old server: canvas", ot.canvas_id, "dark")
    tpEq("wire old server: accent", ot.accent, "0xF59E0BFF")

    ' an explicit JSON null canvas_theme on the wire reads
    ' the same as absent: default canvas, accent intact
    nul = hmParseSettings(ParseJSON("{""settings"":{""accent_color"":""ocean"",""canvas_theme"":null}}"))
    tpEq("wire null canvas: parsed empty", nul.canvas_theme, "")
    nt = thThemeFor(nul)
    tpEq("wire null canvas: canvas", nt.canvas_id, "dark")
    tpEq("wire null canvas: accent", nt.accent, "0x38BDF8FF")
    tpEq("wire null canvas: bg", nt.bg, "0x07070AFF")

    ' unknown names from the wire fall back, never crash
    bad = thThemeFor({ accent_color: "neon-pink", canvas_theme: "midnight" })
    tpEq("wire unknown: accent", bad.accent_id, "emerald")
    tpEq("wire unknown: canvas", bad.canvas_id, "dark")
end sub
