# Study — the audio player (now playing surface + the Equalizer sheet)

Written Dec 10, 2026 from the Android code at soulsync-mobile-app main
**dece11dcae117ae8aa5eea50adb793068583615a**. Companion to
docs/pages/player.md, which covers the shared PlaybackCoordinator
engine (queues, the resume pipeline, saves, presence). This study
covers only what is audio-specific: the now playing surfaces and the
Equalizer.

Source files:

- `android/app/.../player/AudioNowPlayingSheet.kt` (1,408 lines) —
  the phone sheet; the seek / start-over / chip behavior.
- `android/app/.../player/TvMusicNowPlaying.kt` (563 lines) — the TV
  surface: layout, transport row, the More actions.
- `android/app/.../player/PlaybackCoordinator.kt` — the audio halves:
  playAudio / startAudioNow, syncAudioProgress, skipNext /
  skipPrevious, toggleShuffle, cycleRepeatMode, cycleSpeed,
  startOverAudio, the sleep timer.
- `android/app/.../player/EqualizerUi.kt` (154 lines) + the sheet's
  host in SettingsScreen.kt — the Equalizer sheet.
- `android/core/player/.../AudioEqualizer.kt` — EqCurves: presets,
  bands, the custom curve format.
- `android/app/.../player/PlayerDevicePrefs.kt` — the device prefs
  the EQ writes (eq_enabled / eq_preset / eq_custom — the Roku
  deviceprefs.brs already carries all three).

## 1. How audio plays on Android (and why Roku differs in shape)

Audio plays through a Media3 **MediaController** bound to a playback
service: the queue lives in the service's playlist, playback survives
the sheet closing, and the now playing sheet is just a window onto
it. The coordinator mirrors the service (rehydrateFromController /
syncAudioProgress). **Roku has no background playback service and no
queue-capable audio node**: the port plays audio inside the pushed
PlayerScreen through the same Video node the video face uses (it
plays audio-only content fine), the queue lives in the screen, and
leaving the screen stops audio — where Android's Back on the sheet
only closes the sheet. DIVERGENCE, marked in PlayerScreen's header:
the port's audio face is a full screen you Back out of (which runs
the pause-save), not a sheet over browsing with music continuing.

## 2. The TV now playing surface (TvMusicNowPlaying)

Layout: a row — the cover as big as the screen allows on the left
(square, rounded), and a column on the right:
- chips row: quality ("LOSSLESS · FLAC" style facts for tracks),
  "Crossfade Ns" when crossfade > 0 on a track (Android only: a Roku
  can't blend two songs, so it says nothing), "Offline" for local
  files, the sleep chip when a sleep timer is active.
- title / subtitle.
- the middle: **lyrics** when the track has synced lyrics, else
  **Up next** (the queue after the current item, "Up next · N"),
  else the song's facts (About: album, year, genre, quality rows
  from ItemInfo). Segments switch the middle between Lyrics and the
  queue.
- the "Resumed at" chip (AudioResumedChip, ResumeControls.kt:308):
  for resumable audio (audiobook / podcast_episode), live while
  ResumeRules.chipLive(resumedFromMs, positionMs) — the point is at
  least 30 s and the position is within [point − 2 s, point + 8 s);
  pressing it starts the item over (startOverAudio: the hold + a
  seek to 0).
- the seek bar with position / duration clocks.
- the transport row (RoundButtons with text labels — "nothing on
  screen is a tiny unlabelled icon"): **Shuffle** (toggle, lit when
  on), **Previous**, **Play/Pause** (the big one, focused first),
  **Next**, **Repeat** (cycles off → all → one), **More**.

The More panel (tvMusicMoreActions): for a track — "Add to a
playlist", "Start a radio from this song", "Sonic adventure"; always
— "Equalizer" (On/Off), "Show the visualizer" / "Show the cover",
"Visual style", "Sleep timer", "Speed", "Play from the start",
"Song info", "Report a problem", "Stop playing".

What the port carries: cover, title/subtitle, the Up next list, the
resumed chip, the seek bar, the full transport row, and a More list
with the entries Roku can honor — Equalizer (opens the EQ sheet,
§4), Sleep timer (§3), "Play from the start", "Stop playing".
Not carried (flagged): lyrics (the synced-lyrics fetch + LRC surface
is its own feature), crossfade (a service feature;
Roku plays one stream at a time — the chip would lie), radio /
adventure / add-to-playlist / song info / report (other surfaces'
features, reachable from the browse screens' own menus later).

### 2.1 Skins

Now Playing has the skins of the web player and the app (More > Skin):
records with an arm, cassettes, two big reels, needles, a radio, a disc, a
ring, a snow globe, an instant photo, a poster, the title filling the page,
and the plain cover on six backgrounds. 32 of the 47 so far: the ones that are
a whole player of their own (hi-fi stack, desktops, pocket player) aren't
offered here yet. Shared skins of the people on the server come after ours.
The page behind the list changes as you move through it, OK keeps one, Back
goes to the one from before. It's kept per Roku (deviceprefs `look`, and
`look_file` for one that isn't ours).

A Roku draws pictures, boxes and words, nothing else, so:

- `tools/skins/export.mjs` runs the web player's own drawing code and cuts
  every stage into pieces: what stands still, and each thing that moves. A
  piece has one layer per colour a skin can change, tinted and laid over each
  other they give the web's picture back for any colours.
  `tools/skins/pack.py` makes the files small, `tools/skins/fonts.py` the
  letters. Run them again when the stages change on the web.
- `source/player/skinlogic.brs` reads a skin, fills in the cover's two colours,
  keeps the words readable, and says what goes where and how it moves.
- `components/skin/SkinStage` makes the nodes and runs the clock (20 pictures
  a second for needles and reels, an Animation for what just turns, nothing at
  all while the music stands). `SkinArtTask` reads the cover's colours and
  paints the background into a small picture.
- `tools/skins/preview.mjs` draws every skin on a PC the way the Roku is told
  to. `tests/test_skins.brs` tests the sums and that every picture is there.

The needles go by the song's measured loudness at its spot: an app can't
listen to the sound on a Roku. The seek bar has the skin's shape (wave, line,
dots, ticks).

## 3. Audio transport rules (coordinator)

- Play/Pause: togglePlayPause — pause reports presence paused, play
  reports it playing.
- Next / Previous: the MediaController's seekToNext/PreviousMediaItem
  — the queue's neighbours, no wrap at the ends without repeat-all;
  repeat-one restarts the current item on auto-advance. Media3's
  shuffle plays the queue in a shuffled **order** (a permutation
  fixed when shuffle is enabled; the current item stays current).
  The port keeps an explicit play order: enabling shuffle builds a
  permutation with the current item first; disabling restores the
  natural order. Auto-advance at an item's end follows the order.
- Seek: the sheet's seek bar seeks to a fraction; Left/Right on the
  bar step 10 s, 30 s once the key repeat passes 3 (AudioNowPlaying
  Sheet.kt:911 — the same step rule as the video scrubber).
- Speed: cycleSpeed 1.0 → 1.25 → 1.5 → 2.0 → 1.0, applied to the
  controller. **Roku: no playback-rate control on the Video node** —
  not carried (player.md §9).
- Sleep timer (coordinator, so closing the sheet doesn't cancel it):
  setSleepTimer(minutes) — 0 off; the last 10 s fade the volume out,
  then pause. sleepAtEndOfThisItem: pause at the current item's end
  (position >= duration − 900 ms, or the item changes). The port
  carries both: its tick checks the same conditions and pauses.
  The 10 s volume fade does NOT carry — Roku's Video node has no
  volume control (the system owns volume); the stop is abrupt
  where Android fades. Divergence, marked in PlayerScreen.
- Start over: a track just seeks to 0; an audiobook / podcast
  episode goes through startOverAudio (the start-over hold is set
  from the current position, then seek 0) so a stray close right
  after doesn't erase the saved point.

## 4. Saves and presence for audio

Covered in player.md §5: presence every 10 s; progress every 15 s
while playing + once on pause, podcast_episode / audiobook only,
finished at >= 95%. The audiobook/podcast **play** itself is
resumable (player.md §2.2); tracks are not.

## 5. The Equalizer sheet (EqualizerUi.kt + AudioEqualizer.kt)

**Roku:** a Roku can't shape its own sound, so the server makes it,
the way it makes a volume (`source/player/volumelogic.brs`): the
converter's address with `&eq=6,4,0,0,0` (dB for the five bands) and
`&level=1` (Even loudness, a switch on the same sheet), songs of the
library only. A server that can says `eq_bands` and `levels` in its
playable answer; an older one gets nothing, and the sheet says it
needs an update. A change is taken 800 ms after the last press and
the song goes on at the same second. With the equalizer flat or off,
even loudness off and the volume at 100 the file plays untouched.
What follows is Android's sheet.

A bottom sheet titled "Equalizer", subtitle "Shapes every song on
this device, crossfades included.", with the on/off switch. Preset
chips: EqCurves.PRESETS in order — flat "Flat", bass "Bass boost",
treble "Treble boost", loudness "Loudness", vocal "Vocal", rock
"Rock", electronic "Electronic", hiphop "Hip-hop", acoustic
"Acoustic", classical "Classical", small "Small speakers", night
"Late night" — plus "Custom". Picking a preset turns the EQ on with
that preset. Five band sliders (centres 60 / 230 / 910 / 3.6k / 14k
Hz, −12..+12 dB): moving one switches the preset to Custom, seeded
from the current curve. The custom curve is stored as
"3,0,-2,1,4"-style text (gains rounded to the nearest 0.5 in
formatCustom; parseCustom clamps to ±12 and reads anything
unparseable as flat). The button label elsewhere: "EQ" when off,
"EQ · Custom", or "EQ · <preset label>".

State: PlayerDevicePrefs (device-local, NOT server settings):
eq_enabled (default false), eq_preset (default "flat"), eq_custom
(default "0,0,0,0,0"). The playback service follows the prefs live.

**Settings wiring**: the Player Settings screen's Equalizer row
(SettingsScreen.kt) opens this sheet; the Roku SettingsScreen
renders the row non-focusable pending this milestone. The port makes
the row open the same sheet (a modal in SettingsScreen writing
deviceprefs, which the port already loads/saves).

**Roku divergence**: Roku offers no audio DSP / equalizer on its
playback nodes, so the sheet edits the same device prefs with the
same words and the same state — and the shaping itself cannot take
effect on Roku playback. The prefs stay honest (they are the
device's EQ state, shared with nothing else) but no Roku code path
applies them; marked DIVERGENCE in the sheet and in the study, not
hidden.

## 6. Unknowns flagged

- The exact TV focus order inside TvMusicNowPlaying's More panel
  beyond "play/pause is focused first" (the code requests focus on
  the play/pause button at open, and on the panel's first row when
  More opens) — the port follows that much.
- Whether the phone sheet's chapter list (audiobooks) has a TV
  form: ChaptersUi.kt is hosted by the phone sheet; no TV hosting
  was found in TvMusicNowPlaying. The port does not build a chapter
  list this milestone (flagged, not guessed).

## 7. Since the study (Dec 22, 2026)

- A queue that runs low asks for its next songs, once a song and
  five seconds in, so it never competes with the song's own start.
  `rdWants` in `radiologic.brs` says when: a radio, a shuffle over
  the library, or the profile's `keep_music_going`.
- What's next can be changed (`queuelogic.brs`): the options key on a
  row, or "What's next" in the More list, offers Play next, Move up,
  Move down, Remove, Order by sound, Clear what's next, and Undo for
  the last change. Every change makes a new queue from the old one's
  rows, so none gets lost or doubled and the song that plays stays.
- "Play next" and "Add to queue" on the music pages show while music
  plays (`musicPlaying`, MainScene) and go to the player's
  `addToQueue`. After the queue's end the music goes on with them.
- The sonic adventure is the music pages' `MusicSheet` over the
  player. A card that needs an answer closes it.
