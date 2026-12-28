' theme.brs — the per-profile theme: the palette tables and
' the derivation every themed surface renders from.
'
' TRANSLATION (method rule, Dec 10, 2026): a function-by-
' function translation of the Android theme at Android main
' dece11d (0.8.4):
'   - feature/pairing theme/SoulSyncTheme.kt:
'     SOULSYNC_ACCENT_SWATCHES, SOULSYNC_CANVASES, and
'     SoulSyncColors — applyAccent / applyCanvas (the
'     fallback rules), PanelGlass' derivation, and the
'     fixed tokens (text shades, lines, the semantic
'     colors), which no canvas swaps.
'   - app/player PlayerShell.kt: the application points —
'     LaunchedEffect(playerSettings.accentColor) {
'     applyAccent(...) } and LaunchedEffect(playerSettings
'     .canvasTheme) { applyCanvas(...) }: a settings change
'     re-applies the theme and the UI recomposes from it.
'     Here, the shell (MainScene) and Home each derive a
'     theme AA from their settings via thThemeFor whenever
'     settings land and hand it to the surfaces, which
'     re-render from it — the same data flow, SceneGraph
'     style.
' Colors are "0xRRGGBBAA" strings, the SceneGraph form the
' whole port uses (Android's Color(0xAARRGGBB) reordered).
'
' The five webui-era tokens the stale-base audit found
' missing from the Roku token table (Surface, BgSecondary,
' BgRaised2, Ink, Panel2) are fields of Android's
' SoulSyncCanvas itself — every canvas carries them — so
' they are part of the palettes below, not additions.

' ------------------------------------------------------------ accents
' SOULSYNC_ACCENT_SWATCHES, row for row: id, label, accent,
' light, neon, onAccent.

function thAccentSwatches() as object
    return [
        { id: "emerald", label: "Emerald", accent: "0x1DB954FF", light: "0x1ED760FF", neon: "0x22FF6BFF", onAccent: "0x04140AFF" },
        { id: "violet", label: "Violet", accent: "0xA855F7FF", light: "0xC084FCFF", neon: "0xD8B4FEFF", onAccent: "0xFFFFFFFF" },
        { id: "ocean", label: "Ocean", accent: "0x38BDF8FF", light: "0x7DD3FCFF", neon: "0xBAE6FDFF", onAccent: "0x041019FF" },
        { id: "amber", label: "Amber", accent: "0xF59E0BFF", light: "0xFBBF24FF", neon: "0xFDE68AFF", onAccent: "0x190E02FF" },
        { id: "rose", label: "Rose", accent: "0xF43F5EFF", light: "0xFB7185FF", neon: "0xFDA4AFFF", onAccent: "0xFFFFFFFF" },
        { id: "crimson", label: "Crimson", accent: "0xE50914FF", light: "0xF83842FF", neon: "0xFF6B72FF", onAccent: "0xFFFFFFFF" }
    ]
end function

' ------------------------------------------------------------ canvases
' SOULSYNC_CANVASES, row for row: id, label, bg, ink,
' panel, panelSolid, panel2, surface, card, cardRaised,
' bgSecondary, bgRaised2 (SoulSyncCanvas' field order).

function thCanvases() as object
    return [
        { id: "dark", label: "Dark", bg: "0x07070AFF", ink: "0x0B0D14FF", panel: "0x101017FF", panelSolid: "0x16161EFF", panel2: "0x131520FF", surface: "0x121212FF", card: "0x14141CFF", cardRaised: "0x1A1A24FF", bgSecondary: "0x1E1E2EFF", bgRaised2: "0x2A2A2AFF" },
        { id: "dim", label: "Dim", bg: "0x161A22FF", ink: "0x181C25FF", panel: "0x1E2330FF", panelSolid: "0x232838FF", panel2: "0x232838FF", surface: "0x1B1F29FF", card: "0x222736FF", cardRaised: "0x2A3042FF", bgSecondary: "0x2B3144FF", bgRaised2: "0x333A4DFF" },
        { id: "oled", label: "OLED", bg: "0x000000FF", ink: "0x000000FF", panel: "0x0A0A0AFF", panelSolid: "0x0E0E0EFF", panel2: "0x101010FF", surface: "0x050505FF", card: "0x0C0C0CFF", cardRaised: "0x141414FF", bgSecondary: "0x161616FF", bgRaised2: "0x1E1E1EFF" },
        { id: "nord", label: "Nord", bg: "0x242933FF", ink: "0x262B35FF", panel: "0x2E3440FF", panelSolid: "0x333A47FF", panel2: "0x343B48FF", surface: "0x2B303BFF", card: "0x313744FF", cardRaised: "0x3B4252FF", bgSecondary: "0x3B4252FF", bgRaised2: "0x434C5EFF" },
        { id: "catppuccin", label: "Catppuccin", bg: "0x11111BFF", ink: "0x181825FF", panel: "0x1E1E2EFF", panelSolid: "0x24243AFF", panel2: "0x262637FF", surface: "0x181825FF", card: "0x232336FF", cardRaised: "0x313244FF", bgSecondary: "0x313244FF", bgRaised2: "0x45475AFF" },
        { id: "forest", label: "Forest", bg: "0x07100BFF", ink: "0x0A140FFF", panel: "0x0F1A14FF", panelSolid: "0x132019FF", panel2: "0x15221BFF", surface: "0x0C1410FF", card: "0x111C16FF", cardRaised: "0x17241DFF", bgSecondary: "0x1B2A22FF", bgRaised2: "0x24352BFF" }
    ]
end function

' ------------------------------------------------------------ lookup
' The key normalization both apply* functions share:
' trim + lowercase, a non-string reads as absent.

' The whitespace the trim strips: space, tab, LF, CR.
function thIsSpace(c as string) as boolean
    return c = " " or c = chr(9) or c = chr(10) or c = chr(13)
end function

function thKeyStr(v as dynamic) as string
    if v = invalid then return ""
    t = rkType(v)
    if t <> "String" and t <> "roString" then return ""
    s = v
    while thIsSpace(left(s, 1))
        s = mid(s, 2)
    end while
    while thIsSpace(right(s, 1))
        s = left(s, len(s) - 1)
    end while
    return lcase(s)
end function

' SoulSyncColors.applyAccent's pick: the swatch whose id
' is the normalized key, else the FIRST swatch (emerald) —
' a null key normalizes to "emerald" there and lands on
' the same row.
function thAccentFor(key as dynamic) as object
    swatches = thAccentSwatches()
    norm = thKeyStr(key)
    if norm = "" then norm = "emerald"
    for each sw in swatches
        if sw.id = norm then return sw
    end for
    return swatches[0]
end function

' SoulSyncColors.applyCanvas' pick: the canvas whose id
' is the normalized key, else the FIRST canvas (dark) —
' a null canvas_theme (PlayerSettings' unset default)
' matches nothing and lands on dark the same way.
function thCanvasFor(key as dynamic) as object
    canvases = thCanvases()
    norm = thKeyStr(key)
    for each c in canvases
        if c.id = norm then return c
    end for
    return canvases[0]
end function

' ------------------------------------------------------------ the theme
' The full token set one derivation hands the surfaces:
' the accent set, the canvas set, PanelGlass (derived:
' the canvas' panelSolid at 0.72 alpha — applyCanvas'
' panelSolid.copy(alpha = 0.72f), the 0xB8 byte of
' SoulSyncColors' own initial value), and SoulSyncColors'
' fixed tokens, which no canvas swaps.

' a profile's colours as this roku last saw them: the saved rows are on screen
' before the server answers, and they were drawn in green until then. invalid
' when it was never here
function thKeptColours(profileId as dynamic) as dynamic
    if profileId = invalid or profileId = "" then return invalid
    sec = CreateObject("roRegistrySection", "soulsync_device_prefs")
    if sec = invalid then return invalid
    kept = sec.Read("colours_" + profileId)
    if kept = invalid or instr(1, kept, "|") = 0 then return invalid
    cut = instr(1, kept, "|")
    return { accent_color: left(kept, cut - 1), canvas_theme: mid(kept, cut + 1) }
end function

sub thKeepColours(profileId as dynamic, settings as dynamic)
    if profileId = invalid or profileId = "" then return
    t = thThemeFor(settings)
    now = t.accent_id + "|" + t.canvas_id
    sec = CreateObject("roRegistrySection", "soulsync_device_prefs")
    if sec = invalid or sec.Read("colours_" + profileId) = now then return
    if sec.Write("colours_" + profileId, now) then sec.Flush()
end sub

function thThemeFor(settings as dynamic) as object
    accentKey = invalid
    canvasKey = invalid
    if settings <> invalid and rkType(settings) = "roAssociativeArray"
        if settings.DoesExist("accent_color") then accentKey = settings.accent_color
        if settings.DoesExist("canvas_theme") then canvasKey = settings.canvas_theme
    end if
    sw = thAccentFor(accentKey)
    cv = thCanvasFor(canvasKey)
    return {
        accent_id: sw.id,
        accent_label: sw.label,
        accent: sw.accent,
        accent_light: sw.light,
        accent_neon: sw.neon,
        on_accent: sw.onAccent,
        canvas_id: cv.id,
        canvas_label: cv.label,
        bg: cv.bg,
        ink: cv.ink,
        panel: cv.panel,
        panel_glass: thAlpha(cv.panelSolid, "B8"),
        panel_solid: cv.panelSolid,
        panel2: cv.panel2,
        surface: cv.surface,
        card: cv.card,
        card_raised: cv.cardRaised,
        bg_secondary: cv.bgSecondary,
        bg_raised2: cv.bgRaised2,
        text_primary: "0xF4F5F7FF",
        text_soft: "0xB3B3B3FF",
        text_secondary: "0x9AA0AAFF",
        line: "0xFFFFFF14",
        line_strong: "0xFFFFFF1F",
        danger: "0xEF4444FF",
        warning: "0xFBBF24FF",
        success: "0x4ADE80FF",
        info: "0x38BDF8FF",
        hi_res: "0xD9F99DFF"
    }
end function

' The theme before any profile's settings land (and the
' pairing flow's permanent theme: no profile exists yet):
' emerald on dark, SoulSyncColors' initial state.
function thDefaultTheme() as object
    return thThemeFor(invalid)
end function

' A theme color at another alpha: the RRGGBB kept, the
' trailing AA byte replaced — Color.copy(alpha = ...) for
' the port's flat stand-ins (gradient stops, washes).
function thAlpha(color as string, aa as string) as string
    if len(color) <> 10 then return color
    return left(color, 8) + aa
end function
