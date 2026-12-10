# Study — the player (video surface + the playback coordinator)

Written Dec 10, 2026 from the Android code at soulsync-mobile-app main
**dece11dcae117ae8aa5eea50adb793068583615a**. The audio surface has its
own study (docs/pages/audio-player.md); this one covers the shared
engine both surfaces run on, and the video surface in full.

Source files, in the order the port translates them:

- `android/core/player/.../ResumeRules.kt` — StartIntent, StartPlan,
  the resume constants, StartOverHolds.
- `android/core/player/.../VideoUpNext.kt` — the up-next card rules,
  still-watching, what follows a lone video.
- `android/core/player/.../VideoPrevious.kt` — previous-button rules.
- `android/app/.../player/PlaybackCoordinator.kt` (1,235 lines) — the
  engine: queues, starts, saves, presence.
- `android/app/.../player/VideoPlayerOverlay.kt` (3,994 lines) — the
  video surface: ExoPlayer hosting, the HUD, the save/presence loop,
  key handling, the tracks sheet.
- `android/app/.../player/PlayerShell.kt` (3,069 lines) — hosting:
  who calls play, what the overlay is handed, settings flow.
- `android/core/player/.../PlayerApiClient.kt` — fetchPlayable,
  fetchProgress, saveProgress, markWatched, sendPresence,
  clearPresence, fetchUpNext, fetchEpisodeContext.
- `android/app/.../player/PlayerLinks.kt` — progress href / parent id.
- `android/app/.../player/ResumeControls.kt` — the Resume / Start over
  ask sheet.

## 1. The model: one coordinator, two surfaces

Android playback is a single `PlaybackCoordinator` (PlayerShell.kt
hosts it) with one `activeItem` (an `ActivePlayable`), an **audio
queue** (`queue`) and a **video queue** (`videoQueue`) plus a
`videoHistory`. Audio plays through a Media3 MediaController (a
background service); video plays in a full-screen overlay with its own
ExoPlayer. The two never sound at once: starting a video pauses the
audio controller, starting audio hides the video overlay.

`ActivePlayable` fields (PlaybackCoordinator.kt:26-48): itemType,
itemId, title, subtitle, artworkUrl, streamUrl, isVideo,
resumePositionMs, durationMs, parentId, partyId, isLiveGuide,
channelId, channelName, channelNumber, part, startIntent,
resumedFromMs. The Roku screens already emit exactly this shape as
the `playRequest` field (item fields at the top level, the rest of
the queue under `queue`, `startIntent` as a string: the enum names
"AUTO" / "SAVED" / "RESUME" / "START_OVER", plus the utility pages'
own "watch" marker for guide / watch-together hands, which is not an
Android StartIntent — those hands carry an explicit resumeMs and play
as given).

isVideo is **derived, not carried**: the coordinator sets it from the
entry point (`playVideo` copies isVideo=true onto item + upcoming;
`playAudio` leaves it false). The Roku port derives it the same way:
an item is video when its type is one Android's video path takes —
the playVideo call sites are the video detail / home / guide /
watching surfaces; in the port the rule is the item type set
{movie, episode, youtube, home, live_tv, trailer} plus any playable
whose hand came from a video surface. In practice every Roku
playRequest already knows: DetailScreen / HomeScreen / UtilityScreen
guide hands are video; MusicScreen / ListeningScreen hands are audio
— except YouTube videos from ListeningScreen, which are video
(itemType "youtube"). The port's rule: itemType in
{movie, episode, youtube, home, live_tv, trailer} → video; everything
else (track, podcast_episode, audiobook, music channels) → audio.
That matches every Android call site checked.

## 2. Starting something (PlaybackCoordinator)

### 2.1 The resume pipeline (ResumeRules.kt, number for number)

Constants: RESUME_MIN_MS 15,000 (a saved position at or under this is
a fresh start); CHIP_MIN_MS 30,000 (the "Resumed at" chip shows only
for points at or past this); HOLD_CAP_MS 120,000; CHIP_SHOW_MS 8,000;
ASK_AUTOPLAY_TIMEOUT_MS 10,000; AUTOPLAY_LOOKUP_MS 1,500.

`resumePointMs(positionMs, finished)` = positionMs when
!finished && positionMs > 15,000, else 0.

`plan(intent, savedMs, askResume, partyOrLive)`:
- party or live guide → StartPlan(savedMs as given): no chip, no ask,
  no hold.
- START_OVER → start 0, holdUntil = holdUntilMs(point) =
  min(point, 120,000) when point > 0 else 0.
- RESUME → start at point.
- AUTO / SAVED → point == 0: start 0. askResume on: ask (sheet, at
  point). else start at point, chipFromMs = point when point >=
  30,000 else 0.

StartOverHolds: one hold per "type:id". A save is **blocked** while
position < holdUntil, unless the save is a finished/watched save —
that always goes and clears the hold. Reaching the mark clears it.

### 2.2 Which starts are resumable (PlaybackCoordinator.kt)

- `playVideo(item, upcoming)`: clears videoHistory and the item's
  hold. Party items, live-guide items, and types outside
  {movie, episode, youtube, home} start **as given** (startVideo).
  The rest go through `startResumable(audio=false)`.
- `playAudio(item, upcoming)`: clears the item's hold. Only
  audiobook / podcast_episode (and no party) go through
  startResumable(audio=true); everything else (tracks) starts at
  once — **music tracks never resume**.
- `startResumable`: pendingAsk cleared. AUTO with resumePositionMs > 0
  is an explicit start (a moment, a hand-off) → starts as given.
  resumePositionMs > 0 or START_OVER → begin() with the item's own
  position as the saved point. Otherwise the saved position is
  fetched: GET /api/player/progress with a **1.5 s cap**
  (withTimeoutOrNull); success → resumePointMs(position, finished);
  failure → the local (download) position, 0 online. Then begin().
- `begin`: plan(); ask → pendingAsk (the sheet, §7); hold → holds;
  else launchNow with resumePositionMs = plan.startMs and
  resumedFromMs = plan.chipFromMs.

### 2.3 Starting a video (startVideo)

Pauses the audio controller, clears stillWatching/autoRun, resolves
offline copies, sets videoQueue = [item] + upcoming, activeItem,
position/duration from the item. **Up-next follow**: when the video
was picked on its own — VideoUpNext.follows(type, live, upcoming==0),
types {episode, movie, youtube} — the coordinator asks
GET /api/player/up-next/<type>/<id>?limit=20 and, if the answer has
items and the queue is still just this one, appends them (each mapped
through upNextPlayable: title "Untitled" when blank, duration from
duration_s, artwork resolved server-side shape). Presence is
reported at once (paused=false, the item's own position/duration).

### 2.4 Starting audio (startAudioNow / startLocalAudio)

activeItem + queue = [item] + upcoming set, videoQueue cleared (an
earlier video session's queue must not start when this ends), the
MediaController gets the whole queue as MediaItems starting at index
0 at the item's resume position, playback speed applied, prepare +
play. Presence reported at once. Lyrics fetched for tracks (the now
playing sheet's business — audio-player.md).

## 3. While a video plays (VideoPlayerOverlay)

The overlay runs a 400 ms loop (LaunchedEffect(exoPlayer)):

- **Presence beat every 8 s** (itemType != "trailer"):
  POST /api/player/presence (see §6).
- **Progress save every 30 s while playing, and once on the
  playing→paused transition**, only when positionMs > 10,000, never
  for trailers or live-guide items. The save is the coordinator's
  saveVideoProgress → saveOrQueue(finished=false, markWatched=false).
- **Mid-play watched mark**: marksWatchedMidPlay (YoutubeWatchedParts
  .kt:127) — duration > 0 && position >= 92% of duration && type in
  {movie, home, youtube} or (episode when not live guide) → mark
  watched once per item (POST /api/player/watched).

### 3.1 The playable decision (the overlay's load effect)

When a remote video item loads, the overlay asks
GET /api/player/playable/<type>/<id>?q=original[&part=] (or the auto
variant) and learns: url, needsTranscode, duration, file_id. It plays
the decision's url directly, or the transcode URL when the server
says the file needs converting.

**The Roku stream contract (server dev c3c182da, Dec 10, 2026 —
this section is the port's current truth, superseding the
Dec 10 first-build note that played the original file even when
the answer said convert):**

- **Ask first, with what the device can do.** For video types
  (movie / episode / youtube / home) the port asks
  `GET /api/player/playable/<type>/<id>?q=auto` plus the
  device's capabilities as query params — `max_h` (the screen's
  height in real pixels), `dec_h` (the tallest it decodes),
  `codecs` (e.g. `h264,hevc`), `hdr` (1/0) — read from
  roDeviceInfo once per player (video mode / display size /
  display type / CanDecodeVideo probes; `pbCapsFromDevice`
  shapes them, the Main10 decode probe stands in for panel
  HDR — marked divergence at the site). `dec_h` is capped
  by the decode probes: the display class may raise it
  only up to what the level-5.1 probes support (2160),
  and applies uncapped only when no probe answers at all
  — the class is a panel property, not a decoder one. The server
  (core/player/auto_quality) picks the copy and decides
  whether to convert. Non-video items keep asking
  `?q=original` (the server maps auto back to original for
  them anyway).
- **Play stream_url, never url.** The plain `url` needs the
  device-token header the Video node won't send. `stream_url`
  is its signed twin: the server base goes in front (it's
  relative) and it becomes the ContentNode url. The port
  never builds `/api/player/stream/...` itself. A stream
  answer with no stream_url can't be played header-less —
  the player shows the error. The one exception is
  `mode="external"`: those answers carry the playable
  address in `url` with **no** stream_url by design (the
  server signs only `mode="stream"` answers), so an
  external answer plays from `url` — still guarded by the
  header-stream test, so an address of that shape fails
  cleanly the same way. The token in `?ct=` is bound to
  the profile, the item, the part **and the paired device**
  it was minted for: revoking the device kills its links
  immediately. Each link lives **6 hours**.
- **Format.** A stream_url containing `/token-transcode/` is
  a live conversion: fragmented mp4, StreamFormat `mp4`.
  HLS playlists read as `hls`. Otherwise the format comes
  from the answer's `mime` (`pbMimeStreamFormat`:
  video/mp4 and video/quicktime → `mp4`,
  video/x-matroska → `mkv`, video/webm → `webm`,
  audio/mpeg → `mp3`, audio/flac → `flac`, audio/mp4 →
  `m4a`, audio/ogg → `ogg`, plus wav / aac / wma); a mime
  outside the table leaves StreamFormat unset and the node
  reads the file as it is.
- **Seeking a conversion.** The node can't seek inside a
  converted stream. To jump to T seconds the port calls the
  stream_url with `/start` inserted before the `?`, plus
  `&t=T` — the same `ct=` rides along — and the answer is
  `{start, seek}` (a copied picture can only start at a
  keyframe, so start may sit before T). It then loads
  stream_url + `&t=` + seek, and the real position is
  **start + node.position** everywhere a position is shown,
  saved, or judged (resume points, the 92% watched mark,
  the up-next card). Direct play (`/token-stream/`) seeks
  normally — Range requests, HEAD allowed. Every seek
  entry point (seek bar, ±10 s skips, start over, the
  resume-at-launch position) goes through this.
- **A conversion with no duration.** When the playable
  answer carries no duration for a conversion, the total
  is an **estimate**: the /start offset plus the remainder
  the node loaded (`pbTranscodeDurationMs`), firmed up as
  seeks re-base the start. The watched / close-save rules
  judge by it rather than by a 0 that would quietly
  disable them. Direct play is unchanged (the node's own
  duration rules).
- **Tracks on a conversion.** The conversion's own stream
  carries exactly one audio stream and no subtitle
  streams (the server's transcode maps only `0:a:{audio}`
  and passes `-sn`), so the Video node's track lists can
  never offer another `&audio=N` or any `&burn=` there.
  The sheet on a conversion is built from the server's
  track list for the file — `GET /api/player/tracks/<type>/<id>`,
  the route Android's sheet reads — audio in the file's
  order with each track's server index, subtitles as
  `s<n>` / `x<n>`; picks reload through the answer's
  `stream_transcode_url` with `&audio=N` / `&burn=N`
  appended (plus the /start flow to hold the position),
  and a fresh conversion address (a refetch, a fallback
  switch) has the standing picks re-applied. Only an
  embedded **image** subtitle can burn (`&burn=` is its
  number among the file's subtitles); text and sidecar
  subtitles can't be drawn on a conversion and list as
  non-selectable note rows. If the tracks fetch fails,
  the sheet falls back to the node's own lists and says
  so. Direct play keeps the Video node's own track
  fields. No stream_transcode_url in the answer: track
  switching on that conversion is unavailable, and the
  panel says so rather than faking it.
- **Fallback.** On a Video node error the tries run in
  this order: a direct-play error with a fallback on
  offer switches **first** to the answer's
  `stream_fallback_url` (a conversion — the transcode
  rules above then apply); the re-ask below runs when
  there is no fallback to try or the fallback itself
  failed; anything left surfaces the error.
- **Re-ask playable.** The links expire, so the port asks
  again: on a 401 `invalid_cast_token` (seen as the node's
  error event — the node exposes no HTTP status), **once**,
  landing back at the position reached; when resuming from
  a pause with an answer older than **5 hours** in hand
  (inside the token's last hour), reloading at the current
  position before playing on; and after a profile switch —
  which needs no machinery here, since the shell rebuilds
  the player and every item launch fetches playable fresh,
  so no answer (or token) crosses a switch.
- **The 4K question.** With q=auto, converting a 4K file
  can come back as `{"success": true, "needs_choice": ...}`
  when the admin's rule is "ask". The port asks like
  Android: a sheet (the resume-ask sheet's machinery)
  showing the server's message and the options it sent —
  Convert to {quality}, Play the original, Get a copy in
  {library}, Not now. Convert / original re-ask with that
  `confirm4k` answer, which the port remembers for the
  item so the re-asks above re-send it instead of asking
  again. Get a copy is **not** a confirm value (the
  server reads only convert/original): it POSTs
  /api/video/downloads/quality/copies and the sheet stays
  up with the result as a note, exactly like Android's
  button. A manual play waits for the person; an autoplay
  advance's sheet answers itself after **10 s** with the
  default pick (`pbNeedsChoiceDefault`: "original" only
  when offered **and** the file plays as it is by the
  server's own test — codec, height vs `dec_h`, HDR —
  read off the answer's height + why, not the server's
  codec-only offer; else "convert" when offered). Back /
  Not now answers nothing and stops the launch — the
  player closes, Android's dismiss behavior (its
  decide() returns null and nothing starts). If a re-ask
  after an error returns needs_choice **again** with the
  answer already given, the port never replays the
  errored content: it engages the fallback or surfaces
  the server's message. One marked divergence: Android
  can remember the answer for the device (its sheet's
  checkbox, sent up front on later plays); the port
  remembers only within the item, so a fresh play asks
  again.
- **Never log a stream address.** The `ct=` value is the
  credential: `pbScrubCt` cuts it from any print line, and
  the shell's deep-link print (the one print that can
  carry an address) logs its args scrubbed.

For live_tv the item's streamUrl is already the tuned session's
playlist URL; Android waits (HEAD polls, 25 × 200 ms) for the relay's
first playlist, then plays it as HLS. The port carries the same wait
(25 tries, ~200 ms apart, then plays either way); its probe rides
ApiTask's GET, there being no HEAD operation — the answer's 2xx is
the existence signal. Trailers and local files play their streamUrl
as given.

### 3.2 Transport (TV)

- Remote keys with the HUD hidden: FF / Rew and D-pad Right / Left
  skip **±10 s** with the feedback texts "+10s »" / "« -10s"; D-pad
  Center / Up / Down just raise the HUD. On the scrubber, holding
  Left/Right steps 10 s, 30 s once the key repeat count passes 3.
- The HUD auto-hides after **5.0 s on TV** while playing.
- Back on TV: tracks sheet open → close it; HUD visible → hide it;
  HUD hidden → close the video (onClose with the final position /
  duration).
- Play/Pause toggles; the seek bar seeks (seekOrTranscode on Android;
  a plain seek on Roku's direct stream, the /start reload on a
  conversion — §3.1).
- Next / Previous buttons when the queue / history has them (§4).
- Speed cycle (1.0 → 1.25 → 1.5 → 2.0 → 1.0) exists on the overlay's
  bottom bar; **Roku's Video node has no playback-rate control** —
  divergence, the control is not carried (see §9).
- "Audio & Subtitles" sheet (AudioSubsSheet, hosted by the overlay):
  the file's audio streams ("Default audio stream" = none picked),
  server subtitle tracks, audio sync for the transcode path. On
  Roku the Video node exposes its own audio/subtitle track lists
  (availableAudioTracks / availableSubtitleTracks) once loading;
  the port's sheet lists those and selects through the node on
  direct play — on a conversion the sheet lists the **server's**
  tracks for the file instead (GET /api/player/tracks, §3.1: the
  conversion's own stream carries one audio stream and no
  subtitles, so the node's lists could never offer the picks),
  and the picks reload through stream_transcode_url with the
  subtitle burned in; a subtitle that can't burn (text, sidecar)
  lists as a note row, and a failed tracks fetch falls back to
  the node's lists with the sheet saying so. The
  audio-sync machinery is not carried, divergence noted in §9.

### 3.3 The end of a video

The up-next card (UpNextCard.kt + VideoUpNext.card): shows in the
**last 25 s** when there is a next item and the item isn't live;
counts down (seconds left, rounded up) while autoplay is on; with
autoplay off the card waits at the end for a press. At the end:
`playedToEnd(stillWatchingAfter)` — live guide and queue-end play on
plainly; otherwise, when autoRun (videos played on by themselves
since anyone touched anything) reaches the profile's
still_watching_after (PlayerSettings, default 3, 0 = never), the
"are you still watching?" state waits for Keep watching; any key
activity resets autoRun (noteActivity). playNextVideo: a finished
live-guide **movie** is marked watched; the next item starts at 0
with intent AUTO and goes through the same resume pipeline as an
autoplay start (saved point looked up with the 1.5 s cap; an ask
sheet from autoplay auto-answers Resume after 10 s). A person's own
Next (autoplay=false) resets autoRun and its ask waits for them.
When the queue runs out on a live-guide channel, the guide refills
it (liveChannelRefiller — the guide screen's business; the port's
guide hands the player its queue up front, and the refill is the
marked guide divergence carried from the utility milestone).

**Previous** (VideoPrevious.kt): past 5,000 ms into an item,
Previous restarts this one; at the start it goes to the one before —
the session history (videoHistory, capped at 30, pushed when a video
is moved on from; guide and party items never join it), or, for an
episode played on its own, the owned episode before it in the show
(episodeBefore over the show detail's owned episodes; specials only
count inside season 0). Going back puts the current item at the
front of up next, resumed-from-saved rules (intent SAVED).

### 3.4 Closing a video (closeVideo)

The overlay's onClose hands the coordinator (closedItem, lastPos,
totalDur). The coordinator saves **under the closed item, never the
now-active one** (the overlay also closes when the next program
replaces it). Only when the closed item is still the active one (and
not a cast hand-off) does the player shut: overlay off, activeItem
cleared, queues + history cleared, presence cleared
(DELETE /api/player/presence?session=…). The save:
reachedCredits = duration > 0 && position >= 92% of duration.
Live guide: no progress ever; a movie at credits is marked watched.
Otherwise saveOrQueue(finished=reachedCredits, markWatched=
reachedCredits && type in {movie, episode, youtube, home}). A party
item closed for real also leaves the party
(POST leave — the party room is a later milestone; the port keeps
the detach/leave calls out, see §9).

## 4. Saves (saveOrQueue — the one funnel)

Every save goes through saveOrQueue(item, positionMs, durationMs,
finished, markWatched):
- trailers: never saved.
- the start-over hold gates it (§2.1): below the hold, nothing is
  saved unless finished/markWatched.
- PUT /api/player/progress with PlaybackProgressRequest:
  {item_type, item_id, position_seconds (positionMs/1000.0),
  duration_seconds (durationMs/1000.0 when > 0, else omitted),
  finished, meta} — meta = ProgressMeta{title, subtitle, artwork,
  backdrop (both the relativized artwork), href, parent_id} where
  href/parent come from PlayerLinks: href movie →
  /player/movies/<id>, episode → /player/tv/<parentId> (or
  /player/tv), youtube → the channel video href or /player/youtube,
  home → /player/home-videos, audiobook → /player/audiobooks/<id>,
  podcast/podcast_episode → /player/podcasts, else /player/music;
  parent_id is sent **only for youtube** (its channel).
- markWatched → POST /api/player/watched {item_type, item_id,
  watched: true} after a successful progress save.
- Offline/download queueing (OfflineSync) is Android-local state;
  Roku has no downloads — not applicable, not carried.

## 5. Audio saves and presence cadence (coordinator's audio loop)

PlayerShell ticks syncAudioProgress (250 ms with the sheet up, 1 s
otherwise):
- **Presence beat every 10 s** for the active audio item.
- **Progress save every 15 s while playing, and once on the
  playing→paused transition**, only for podcast_episode / audiobook,
  only when position > 0: finished = duration > 0 && position >= 95%
  of duration, markWatched=false. (Tracks save nothing — no resume
  for music.)
- The brief's phrasing "progress type podcast_episode for podcasts":
  podcast episodes already carry itemType "podcast_episode" end to
  end (the listening pages' playables), so the save's item_type is
  the item's own type — no remapping exists in Android. Noted here
  so the port doesn't invent one.

Audio transport (coordinator): skipNext / skipPrevious go to the
MediaController's queue neighbours; on Roku the Video node plays one
item at a time, so the port advances its own queue (next = queue
index+1, wrapping only under repeat-all; repeat-one restarts the
item; shuffle picks from the unplayed rest — Media3's shuffle is a
permutation of the queue: the port builds the same play order when
shuffle is toggled on, see audio-player.md). When the queue's last
audio item ends, playback stops (no auto-advance past the end
without repeat-all).

## 6. Presence (PlayerApiClient.sendPresence)

POST /api/player/presence, PresenceHeartbeatRequest:
{session, item_type, item_id, position (seconds, >= 0), duration
(seconds, only when > 0), playing (!paused), live (isLiveGuide),
channel {id, name, number} when the item carries a channel, meta
{title, subtitle, artwork, backdrop} (blank → omitted), buffering}.
**session = APP_PRESENCE_SESSION = "android-" + a random UUID's first
12 chars, generated once per app process** — a process-lifetime
constant, not per client or per item (PlayerApiClient.kt:36, 986).
The Roku port mints "roku-" + 12 hex chars once per channel run (the
same shape as the home-layout screen id's "roku-" prefix) and keeps
it in a global for the process. clearPresence: DELETE
/api/player/presence?session=<id>. The heartbeat answer can carry a
ServerOrder (an admin stop / message): PlayerShell stops playback on
a stop order and dialogs a message. The port reads the same field
from ApiTask responses (stop → stop playback; message → the player's
error line) — ServerOrders.parse lives in PlayerModels.kt ~2640:
{"stop": {...}} or {"message": {"text": ...}} shapes; the port
implements the stop half and surfaces the message text on the
player's status line (dialog surface is the shell's, later).

## 7. The ask sheet (ResumeControls.kt)

When plan() asks, the sheet shows the item title, "You're partway
through", and two rows: "Resume <clock>" (ResumeRules.resumeLabel =
"Resume " + clock(atMs)) and "Start over". Back dismisses = cancel:
nothing plays, you stay where you were. An autoplay ask answers
itself Resume after 10 s. Clock format: m:ss, or h:mm:ss over an
hour.

## 8. Settings the player reads (PlayerSettings, PlayerModels.kt:1699)

- autoplay_next (default true) — the up-next card / play-on rules.
- still_watching_after (default 3; 0 never asks).
- ask_resume — PlayerModels.asksToResume is `askResume == true`:
  null (an older server without the field) and false both mean NO
  ask; only an explicit true asks. coordinator.askResume, kept
  current by the shell from the settings fetch.
The Roku shell already fetches the full settings (settingslogic
stParse: autoplay_next, still_watching_after, ask_resume all parsed)
and hands them to screens; the player takes them through its
themeData-style input (a settings AA from MainScene's shellSettings).

## 9. What Roku cannot do (flagged, not silently dropped)

- **Transcode playback**: carried since the server grew signed
  token twins for its converter addresses (dev c3c182da, §3.1):
  conversions play through stream_url, seek through /start,
  and take track picks through stream_transcode_url. What is
  still not carried is the converter's audio-sync (delay)
  machinery.
- **Playback speed**: no rate control on Roku's Video node; the
  speed control isn't carried.
- **Server-rendered subtitles + audio sync**: a subtitle on a
  conversion is burned in through stream_transcode_url (§3.1) —
  embedded image subtitles only; text and sidecar subtitles
  can't be drawn on a Roku conversion at all and list as note
  rows on the sheet. The audio-sync (delay) half of the
  machinery is not carried. Embedded tracks on direct play
  are listed from the node itself.
- **Cast**: no Chromecast on Roku; the coordinator's cast branches
  don't exist in the port.
- **Downloads / offline**: no local files; resolveOffline,
  OfflineSync queueing, local resume don't exist.
- **Minimize / picture-in-picture**: Android can minimize the video
  to a mini player and keep browsing; the Roku port's player is a
  full-screen pushed screen — Back closes it (with the close save).
  Marked divergence.
- **Watch parties in the player**: party items play as given (no
  resume), but the party room / sync / leave calls belong to the
  party milestone; the port plays the item and skips party state
  sync — the Watching Now join hand already carries partyId.
- **Skip intro / credits / recap**: the overlay's skip buttons ride
  the transcode/segment machinery; not carried this milestone.
- **Rate prompts** ("rate it?" after a finish): a shell surface
  (RatePromptHost), not the player's; not carried.
- **Lyrics, visualizer, crossfade, ItemInfo facts**: the audio
  sheet's extras — audio-player.md covers what the audio surface
  carries.
- **Live guide refill + channel surfing inside the player**: the
  guide registers liveChannelSurfer/Refiller on the coordinator;
  Roku's guide screen hands a queue at tune time. CH up/down
  surfing inside the player is not carried: Android's
  onSurfChannel steps ±1 through the guide's channel list, and
  the port's tune hand-off (utGuideLivePlayable) carries ONE
  channel's session — no channel list reaches the player, so
  there is nothing to surf to.
- **Presence buffering flag**: Android's heartbeat reports a real
  stall signal (a playing item whose buffer is running thin);
  Roku's Video node gives the port no equivalent wired signal, so
  presence always sends buffering=false, the field's default.
  Marked DIVERGENCE at pbPresenceBody in playerlogic.brs.
- **Connection speed / stall cap with q=auto**: Android sends a
  measured kbps (its speed probe, re-measured at most every ten
  minutes) and a cap it lowers a rung at a time when playback
  stalls (two stalls in a minute, or a buffer running thin). The
  port runs no speed probe and keeps no stall feedback, and
  inventing a number would lie to the server, so neither rides
  the playable ask. Server effect: `Caps.kbps` / `Caps.cap` stay
  empty — `carried()` is always true (a big file is never "too
  big for this connection") and `target_height` ignores
  connection speed; the conversion target is picked from the
  screen alone, and a stalling conversion never steps down.
  Marked DIVERGENCE at pbCapsQuery in playerlogic.brs.
- **Subtitle languages on the track sheet**: Android spells each
  track's language name from its locale tables ("English"); the
  port has no equivalent table, so a conversion's sheet shows
  the server's language code as the file claims it. Labels,
  details and ordering otherwise follow Android's sheet.

## 10. Roku shape of the build

- `source/player/playerlogic.brs` (prefix `pb` — `pl` is the pairing
  link's): the pure engine — playable normalization from a
  playRequest, the ResumeRules plan + holds, queue/history
  operations (next/previous/shuffle order/repeat), the save
  decisions (video 30 s / audio 15 s cadence + pause + close, the
  92% / 95% thresholds, mid-play watched), the presence/progress/
  watched body builders, the playable response parse + stream_url
  resolution, the up-next parse.
- `components/screens/PlayerScreen.brs/.xml`: a SceneGraph Video
  node (audio items play through the same node — Roku has no
  separate audio node with a queue; Android's split is service vs
  overlay, the port's is one screen with video and audio faces,
  DIVERGENCE marked in the header), transport UI per §3.2 / the
  audio study, timers driving the §3/§5 loops, ApiTask calls for
  playable/progress/watched/presence/up-next/episode-context.
- MainScene: onPlayEvent pushes the player (replacing the TODO log);
  the player is a normal stack entry — pop restores the screen
  underneath with its focus, as every push does.
