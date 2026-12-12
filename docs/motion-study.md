# Motion study — Android TV app (0.8.5, ee39d5e6) → Roku port

Source: ~/workspace/soulsync-mobile-app @ ee39d5e6. All specs are Compose
`tween()`s; a tween with no easing named uses Compose's default
FastOutSlowInEasing (cubic-bezier 0.4, 0.0, 0.2, 1.0) — the port's engine
uses that curve for every tween below unless noted. dp × 2 = port px.

## (a) Screen / page navigation — PORTED (MainScene.activateNode)
PlayerShell.kt:815-820 — AnimatedContent on the destination:
enter = fadeIn(tween 220) + scaleIn(tween 240, initialScale 0.985),
exit = fadeOut(tween 140). Scale is about the screen centre.
Roku: timer-driven tweens on the incoming screen node (opacity 0→1/220ms,
scale 0.985→1/240ms, scaleRotateCenter [960,540]) and the outgoing node
(opacity →0/140ms, then visible=false). Focus never waits: the incoming
screen is visible and focusable from frame 0, exactly as on Android.

## (b) Sheets and dialogs
AdaptiveTvSheet (PlayerComponents.kt:980-1057) — every right-docked TV
sheet (profile sheet PlayerShell.kt:1564, Detail More
MediaContextMenu.kt:261, tracks AudioSubsSheet.kt:104, Home editor,
Downloads send sheet): scrim black 0.56 is STATIC (drawn by the Dialog's
box, not animated); the PANEL animates: enter fadeIn(tween 200) +
slideInHorizontally(tween 240, initialOffsetX = panelWidth/2), exit =
fadeOut(tween 160) only (no slide-out).
Roku: scrim snaps (end-state alpha), panel group tweens translation
+panelW/2 → panelW-end over 240ms and opacity 0→1 over 200ms; close
tweens opacity →0 over 160ms, then hides.

Music More panel (TvMusicNowPlaying.kt:354-360) — its own spec: scrim
fadeIn 160 / fadeOut 140; panel fadeIn 160 + slideInHorizontally 220
from +panelW/3; exit fadeOut 140 + slideOutHorizontally 180 to +panelW/3.
Roku: applied to PlayerScreen's "more" panel kind only.

Plain Dialogs with NO in-code motion spec — TvCinemaExitConfirmDialog
(PlayerShell.kt:1833), FourKDialog (AlertDialog, FourKDialog.kt:37),
MakeGuideChannelDialog (GuideScreen.kt:3175, plain Dialog). Nothing to
translate literally; the closest in-app equivalent is the shell's
full-screen overlay spec (PlayerShell.kt:1153-1156, the now-playing
sheet): fadeIn 240 + scaleIn 260 from 0.97, exit fadeOut 180. Roku:
applied to exit confirm body, credential overlay body, the 4K choice
card, the player error card, and the Make-a-Channel dialog body.
Scale centres are each surface's own centre.

Resume-ask (ResumeControls.kt:202) uses default fadeIn()/fadeOut();
the port's ask is an AdaptiveTvSheet-shaped panel, so the sheet spec
governs its entrance in the port.

Chapters (ChaptersUi.kt:146 ChaptersSheet) is a Material3
ModalBottomSheet; the port's chapters sheet is a bottom sheet. Roku:
fade 200 + rise from +sheetHeight over 240ms; exit fade 160 + sink
180ms. Approximation of M3 sheet motion (no exact TV spec exists).

StillWatchingPrompt (StillWatchingPrompt.kt:45) — NO animation:
`if (!visible) return`, instant. The port already matches; untouched.

## (c) Backdrop crossfade
Image loads crossfade 160ms everywhere (PlayerImageLoader.kt:85,177 —
Coil crossfade(160)).
Home spotlight backdrop (TvSpotlightHome.kt:1180-1185): AnimatedContent
fadeIn(tween 380, FastOutSlowIn) togetherWith fadeOut(tween 260) when
the focused card changes. Meta column (TvSpotlightHome.kt:1261-1265):
fadeIn 220 / fadeOut 140. Ambient colour (TvSpotlightHome.kt:1079,
TvCinemaDetailScreens.kt:211): animateColorAsState tween 520/480 —
NOT PORTED: the port's ambient is a fixed theme canvas by design (no
per-card colour extraction — a standing, marked divergence of the Home
build); there is no colour pair to tween between.
Roku Home: two Poster nodes ping-pong (the second is new; the old URI
is cleared when its fade completes, so only one backdrop bitmap stays
resident). The meta column crossfades by transferring the old children
to a dying group (fade 140) while the new column fades in (220).
Detail backdrop: fixed per item; changes only via navigation, which
(a) covers. Its scroll fade (TvCinemaDetailScreens.kt:269) is a
scroll-linked alpha, not a transition — untouched.
Gate picker backdrop (ProfilePicker.kt:389): Crossfade tween 1600
between backdrops that cycle every 9s, plus a Ken Burns zoom 1.08→1.18
over 18s (ProfilePicker.kt:382-387). The port fetches ONE backdrop
(a standing divergence of the gate build). Roku: the one backdrop
fades in over 1600ms when it lands; no cycle, no zoom (zooming a
masked full-bleed poster risks the MaskGroup scale landmine) —
DIVERGENCE marked in code.

## (d) Focus motion — the scale is animated everywhere on Android
- Home poster tiles: 1.06, tween(190, FastOutSlowIn)
  (TvSpotlightHome.kt:1526-1530). PORTED (HomeScreen).
- Browse tiles (Library): 1.06, tween(180, FastOutSlowIn)
  (TvCinemaVideoBrowse.kt:1386-1390). PORTED (LibraryScreen).
- Detail cards: 1.06 tween(160) cast (TvCinemaDetailScreens.kt:1486),
  chips 1.06 tween(150) (:1557), hero buttons TV_FOCUS_SCALE 1.08
  tween(150, FastOutSlowIn) (TvDetailParts.kt:201). PORTED
  (DetailScreen card/strip/button scale sites).
- Collection poster cards: same tile family — 1.06 tween(190).
  PORTED (CollectionScreen fx scale sites).
- Gate profile tiles: scale 1.12 tween(220); ring/glow/dim fraction
  tween(220) (ProfilePicker.kt:271-272). PORTED (MainScene
  styleGateTiles routes scale, ring, glow and group opacity through
  the engine; the port's focused opacity stays 0.99, its on-device
  MaskGroup workaround, not Android's 1.0).
- Gate PIN keys: the port's 1.08 focus scale gets tween(150)
  (the generic TV focus tween, TvDetailParts.kt:201). PORTED.
- Everywhere else (Music, Listening, Settings, Search, Utility,
  Downloads, Party rows): Android animates the same way, but those
  screens' style functions still set scale instantly in the port.
  End states are identical; the motion is NOT ported there in this
  pass — the engine (source/player/animlogic.brs) is shared, so any
  of them can adopt it by routing two assignments through anScaleTo.

## (e) Home entrance / stagger
No row stagger on Home itself (rows are covered by (a)). The GATE has
the stagger: picker title fades in tween(520) with an 18px lift
(ProfilePicker.kt:196-197); tiles enter one after another — tile i
waits 120 + i*70ms, then a 460ms tween drives alpha 0→(0.62 + 0.38
when focused) and a 40px rise (ProfilePicker.kt:264-281; the rise is
a graphicsLayer pixel offset, carried 1:1). PORTED
(MainScene renderGate: title + per-tile wrapper groups; the wrapper
carries entrance opacity/translation so styleGateTiles' own writes
never fight the tween).

## (f) Player overlay fades
Controls deck (VideoPlayerOverlay.kt:1686-1689), TV: enter
fadeIn(tween 200) + slideInVertically(tween 240) { it / 7 }, exit
fadeOut(tween 180) + slideOutVertically(tween 180) { it / 7 }.
Roku: hudGroup translation y +154 (1080/7) → 0 and opacity over the
same specs (PlayerScreen showHud).
Up Next card (UpNextCard.kt:162-166): slideInHorizontally { it / 3 } +
fadeIn(), exit mirrored — Compose's default slide spec is a spring;
Roku uses FastOutSlowIn tween 300 as the closest equivalent
(DIVERGENCE marked in code). PORTED (PlayerScreen upNextGroup).
Skip-feedback pill (VideoPlayerOverlay.kt:2539): default fadeIn()/
fadeOut() — the port's centre-label feedback is a different surface
(text, timed); not the same component, left alone.
Party curtain (1900ms) and floating reaction bubbles (3200ms) exist
in VideoPlayerOverlay.kt:3899/3230; the port's PartyRoom has no
curtain/bubble surfaces at all (missing subsystems, out of scope).

## (g) Other explicit specs
- Sidebar rail: width animateDpAsState tween(220, FastOutSlowIn)
  (PlayerShell.kt:2198-2200); content start padding animateDpAsState
  default spring (:719-722); expanded-drawer scrim AnimatedVisibility
  default fade (:886-889). NOT PORTED: the port's Sidebar swaps its
  drawer state discretely and its sky/weather system owns the
  component; noted here so the gap is on record.
- Sidebar brand breathe: infinite 2200ms EaseInOut alpha/scale loop
  (PlayerShell.kt:1973-1990). NOT PORTED (ambient loop inside the
  Sidebar component; see above).
- Boot splash (SoulSyncBootScreen.kt:49-100): 700ms reveal etc.
  The port has no boot-splash surface (first run is Pairing, launch
  is the gate) — nothing to animate. Out of scope.
- PIN pad (ProfilePicker.kt:473,482): a wrong PIN shakes the slot
  row — keyframes 22,-18,14,-10,6,0, one tween(55) per step;
  a filled slot's disc pops in over tween(160). These are
  graphicsLayer pixel offsets; the port's canvas is Android's
  device pixels at TV density, so they carry over 1:1. PORTED
  (MainScene gate PIN pad: shake on the slots group when an error
  lands; pop on the disc that a new digit fills).
- RatePrompt (RatePrompt.kt:148-152): fadeIn + slideInVertically
  { -it/2 } — the port has no shell-level rate prompt surface
  (Detail's rate sheet is an AdaptiveTvSheet, covered by (b)).

## Engine
source/player/animlogic.brs — pure, harness-tested math
(FastOutSlowIn bezier, lerp, tween/keyframe evaluation) plus a
per-component tween driver: anInit() finds or creates a 0.016s
repeating Timer per component, whose fire field the component
observes with its own handler. Tweens write node fields
(opacity / scale / translation) and always land EXACTLY on their end
value; starting a tween on a node+field replaces the running one
from the node's current value, so interruptions retarget instead of
stranding. Focus is never gated on a tween.

## As-built addendum (implementation pass)

- PlayerScreen HUD deck, ask sheet, choice card, error card, tracks/EQ/More
  panels, chapters sheet, and Up Next card all ride the same engine and specs
  above. Up Next: Android's slide defaults to a spring — ported as a 300 ms
  FastOutSlowIn tween (DIVERGENCE, also commented in paintUpNextCard).
- Resting states after a close: PlayerScreen's HUD deck, panel group, and
  chapters group rest at opacity 0 (the deck also at its +154 exit
  translation, the chapters sheet at its sunk offset) once their exit
  flights land — the completion handlers only hide the groups; they do
  NOT restore opacity 1.0. Every open path re-seeds translation and
  opacity before fading in, so the shown end states are exact.
- Downloads send sheet: AdaptiveTvSheet spec on modalPanel + modalClip
  (base x 960, slide from +480).
- PartyRoomScreen confirm sheet: AdaptiveTvSheet spec; the sliding set is
  panel + title + body + both buttons, bases captured per open because the
  button row's y follows the wrapped body height.
- Make-a-Channel dialog (UtilityScreen): the form renders as lines in the
  shared line list — there is no dialog body group to swell. The motion
  rides on the scrim alone (fade 240 in / 180 out at the rebuildLines choke
  point). DIVERGENCE from the dialog spec's body scale, forced by the
  port's line-list rendering.
- Focus scale now animates on: MainScene gate tiles (1.12/220) and PIN keys
  (1.08/150), Home tiles (1.06/190), Library + Collection tiles (1.06/180),
  Detail hero buttons (1.08/150), Detail cards/strips (per-node scaleTo/160),
  Detail keyboard Done (1.08/150). Music/Listening/Settings/Search/Utility/
  Downloads/Party focus scales still snap instantly (end states identical);
  the shared engine makes them a follow-up, not a rebuild.
