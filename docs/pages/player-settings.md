# Player Settings — study (Android main dece11d, 0.8.4)

Sources read for this study (the code governs):

- `app/player/SettingsScreen.kt` — the screen: six categories, every
  card, `saveProfile` / `updateDevice`, the unpair confirm.
- `app/player/PlayerShell.kt` — routing (`PlayerDestination.Settings`),
  `onSettingsChanged` → the shell's `playerSettings`, the
  accent/canvas apply effects, the notifications-settings jump.
- `app/player/NotificationsUi.kt` — `NotificationsSettingsSection`
  (the Notifications category's main card set).
- `app/player/Social.kt` — `SocialSettingsCard`, `MomentChoicePublic`.
- `app/player/PlayerDevicePrefs.kt` — `DeviceDisplayPrefs`, the
  option tables, the auto-sign-in pref.
- `core/player/PlayerModels.kt` — `PlayerSettings`, `ServerPrefs`,
  `PlayerSettingsEnvelope`, `CommercialsConfig`, `CommercialsStatus`,
  `PlayerIssue`, `PlayerIssuesResponse`.
- `core/player/PlayerApiClient.kt` — `fetchSettings`, `saveSettings`,
  the commercials calls, `fetchIssues`, `updateIssueStatus`,
  `fetchSocial`, `saveSocialPrefs`.
- `core/player/PlayerNotifications.kt` — `NotificationPrefs`,
  `NotificationKindInfo`, `changesFrom`, the prefs endpoints.
- `docs/how-it-works.md` §2 — the three settings classes (already
  ported doctrine; this study is the screen-level detail).

## 1. Shape of the screen

TV face: a **left rail** (248dp) with the header ("Settings" +
the profile's name in accent-light, and the "Saved" badge when a
save just landed) and one pill per category — icon, label, subtitle —
above a **scrolling content column** for the active category. The
rail scrolls too (TvSettingsRailTest pins it: six pills + header
overflow a TV's height). Phone face: a header + horizontal pill row;
not ported (Roku is TV).

Six categories (`SettingsCategory`, in order):

| Category | Label | Subtitle |
|---|---|---|
| PLAYBACK | "Playback & Profile" | "Colors, autoplay, video quality" |
| DISPLAY | "Music & Home" | "Audio, visualizers, home page" |
| SUBTITLES | "Subtitles" | "Size, style, live preview" |
| LIVETV | "Live TV & Issues" | "Commercials, issue reports" |
| NOTIFICATIONS | "Notifications" | "What reaches you, quiet hours" |
| SERVER | "Server & Device" | "Pairing and security" |

Entry state: the category is NOTIFICATIONS when
`NotificationsSettingsJump.take()` returns true (set by a
notification-link route — `NotificationRoutes.opensNotificationSettings`),
else PLAYBACK.

Two save channels, visually identical (a "Saved" badge pulses for
1.8 s on either):

- `saveProfile(next)`: optimistic — local copy replaced at once,
  `onSettingsChanged(next)` fired, then `PUT /api/player/settings`
  with the WHOLE `PlayerSettings`; on success the response's
  settings replace the local copy and `onSettingsChanged` fires
  again; on failure only `saveError` is set (the optimistic copy is
  NOT rolled back) to "Couldn't save that change. Try again in a
  moment."
- `updateDevice(transform)`: device prefs written locally
  (`PlayerDevicePrefs.update`), badge pulses. No network.

`loadedProfile` gates every profile control until the first
`fetchSettings` settles (success or failure — either way it flips
true; a failed first fetch leaves the defaults on screen).

## 2. The profile settings object (PlayerSettings)

`GET /api/player/settings` → envelope `{server, settings}`;
`fetchSettings` folds `server` into the returned object as a
transient. `PUT /api/player/settings` sends the whole object;
`saveSettings` decodes the envelope's `settings` ONLY (the returned
object's server is the default — a quirk the port keeps: after a
save, the screen's copy has an empty server until the next fetch).

Fields (wire name, decode default, EncodeDefault):

| Field | Default | Notes |
|---|---|---|
| share_activity | true | |
| autoplay_next | true | |
| skip_intro / skip_credits / skip_recap | "ask" | "ask" \| "auto" \| "never" |
| next_at_credits | true | decoded; **no row edits it** on this screen |
| ask_resume | null | ⚠NEVER: omitted from the PUT when null |
| still_watching_after | 3 | |
| show_movie_ratings | false | |
| show_tv_episode_count | true | |
| show_year_on_cards | true | |
| show_episode_badges | false | |
| show_youtube_titles | null | ⚠NEVER |
| accent_color | "emerald" | |
| canvas_theme | null | ⚠NEVER |
| commercials_enabled / _era / _mode | false / "auto" / "cable" | decoded; edited via the SEPARATE commercials config calls (§5), never via this object from this screen |
| sidebar_order / sidebar_hidden | [] | decoded; edited by the sidebar/Home surfaces, round-tripped untouched here |

⚠NEVER = `@EncodeDefault(Mode.NEVER)`: a null value is OMITTED from
the PUT body entirely (an older server refuses a save over a key it
doesn't know). Everything else is always sent (the client's Json is
encodeDefaults = true). The `server` object is never sent.

Decode is kotlinx-strict in Android (a mistyped field fails the
whole fetch → the screen keeps defaults and enables the controls).
The port's house style is the manual lenient parse; the settings
screen follows the port's existing `hmParseSettings` precedent for
the fields the shell reads, extended to all 20 fields here.

## 3. PLAYBACK category

Two cards:

### 3.1 "Playback & profile" (badge "ALL SCREENS", subtitle "Synced with your SoulSync profile.")

- **Accent color** — heading "Accent color", help "Personalize your
  profile's highlight color across all screens." One pill per
  `SOULSYNC_ACCENT_SWATCHES` row (emerald/violet/ocean/amber/rose/
  crimson, labels Emerald…Crimson): swatch dot (check when selected)
  + label. Picking applies the accent locally at once
  (`SoulSyncColors.applyAccent`) and saveProfiles accent_color.
  The active accent is `accent_color.lowercase()`.
- **Background** — only when `canvas_theme != null` (a pre-3.7.2
  server sends none: no picker). Heading "Background", one pill per
  `SOULSYNC_CANVASES` row (dark/dim/oled/nord/catppuccin/forest;
  active = `(canvas_theme ?: "dark").lowercase()`), dot = the
  canvas' panelSolid. Picking applies + saves.
  (Both tables are already ported: `thAccentSwatches()` /
  `thCanvases()` in theme.brs.)
- Toggle **"Share what I'm playing"** — help "Show your live
  session on Watching now so others can join you." → share_activity.
- Toggle **"Autoplay next episode"** — help "Start the next episode,
  or the channel's next YouTube video, by itself when one finishes.
  Off, the up next card waits for a press." → autoplay_next.
- Toggle **"Ask to resume or start over"** — only when
  `ask_resume != null`. Help "Each time you start something you're
  partway through, pick Resume or Start over." → ask_resume.
- **"Intros, recaps and credits"** — text "Ask shows a Skip button.
  Skip does it on its own after three seconds, with a way back. The
  first intro of a sitting always plays." Three rows (Intro / Recap
  / Credits), each a 3-way choice Ask/Skip/Never → skip_intro /
  skip_recap / skip_credits ("ask"/"auto"/"never").
- **"Still watching check"** — help "Pause and ask after
  consecutive episodes with no activity." Segmented options from
  `ASK_AFTER_OPTIONS = [0, 2, 3, 4, 5, 8]`: 0 → "Never", else
  "N eps" → still_watching_after.
- `saveError`, when set, renders at the card's foot.

### 3.2 "Video & display" (badge "THIS SCREEN", subtitle "Tailored for this phone, tablet, or TV.") — all device prefs

- **Video quality** — help "Lower plays smoother on slow
  connections. Original plays directly whenever possible." Cards
  from `PlayerDevicePrefs.QUALITIES`: auto "Auto / Adapts to your
  connection", original "Original / Direct play whenever
  possible", 1080p "1080p / Full HD · up to 10 Mbps", 720p "720p /
  HD · up to 4 Mbps", 480p "480p / Data saver · up to 1.5 Mbps"
  → video_quality.
- **Picture shape** — the active fit's detail line is the section
  help. Segmented: fit "Fit / The whole picture, bars where it
  needs them", fill "Fill screen / No bars, edges cropped to
  fill", stretch "Stretch / No bars, picture stretched to fit"
  → picture_fit.
- **Screen brightness** — help "Dims the video picture for watching
  in the dark." Steps [0.15, 0.30, 0.45, 0.60, 0.80, 1.0] labeled
  "15%"…"80%", 1.0 → "Full"; the selected step is the one nearest
  the stored value → brightness.
- Toggle **"Background trailers"** — help "Automatically play
  muted trailers behind movie and show detail pages." →
  background_trailers.

## 4. DISPLAY category ("Music & Home")

- **"Poster cards"** (badge "ALL SCREENS", subtitle "Choose which
  badges and metadata appear on movie and TV cards.") — profile
  toggles:
  - "Show movie ratings" / "Display the star rating pill on movie
    poster cards." → show_movie_ratings
  - "Show episode count on TV shows" / "Display the episode count
    on TV show poster cards." → show_tv_episode_count
  - "Show release year on cards" / "Display the release year
    beneath movie and TV posters." → show_year_on_cards
  - "Show badges on episode cards" / "Resolution, runtime and
    rating on episode cards. Off, a card shows only its number."
    → show_episode_badges
  - "Show titles on YouTube cards" — only when
    `show_youtube_titles != null`; help "The channel and the
    video's title over the bottom of YouTube cards, where the
    picture alone doesn't say which video it is."; checked =
    `show_youtube_titles != false` → show_youtube_titles.
- (Phone-only card "Sidebar weather" — location permission flow;
  `!isTv`, so absent on TV. Not ported: Android TV doesn't show it.)
- **Roku:** Crossfade, Smart album gapless and Pre-cache upcoming
  songs are not on the Roku's card (one stream at a time, nothing
  kept on disk). Music visuals picks what Now Playing shows: Cover,
  Barscope, Tunnel or Dot Plane, the same choice as the "Music
  visuals" row in the player's menu. What follows is Android's card.
- **"Music & home"** (badge "THIS SCREEN", subtitle "Crossfade,
  lookahead pre-caching, visuals, and your home dashboard.") —
  device prefs:
  - **Crossfade** — help "Equal-power blend between songs on
    playlists, shuffles, and Artist Mixes." Pills from
    CROSSFADE_OPTIONS [0,2,4,6,8,10,12]: 0 → "Off", else "Ns"
    → crossfade_seconds.
  - **Equalizer** row — opens `EqualizerSheet` (a separate
    surface: presets + a 5-band custom curve over the eq device
    prefs). Row subtitle: off → "Off. Presets like Bass boost,
    Vocal and Late night, or your own curve."; on → "<eq label
    minus 'EQ · '> is on". **The sheet itself is NOT part of this
    milestone** (it belongs with the audio player's milestone;
    Android's EQ is read by the playback service). The row is
    rendered with its state read from the eq prefs; opening it is
    a marked divergence until the player lands.
  - Toggle **"Smart album gapless"** — help "Automatically disable
    crossfade when consecutive tracks come from the same album."
    → smart_album_gapless (a raw Switch row, same save channel).
  - **Pre-cache upcoming songs** — help "Caches up to the next 10
    queued songs on disk for instant skips and seamless
    crossfades." Pills PREFETCH_OPTIONS [0,3,5,10]: 0 → "Off",
    else "Next N" → prefetch_count.
  - **Music visuals** — help "Animated backdrop shown in
    full-screen Now Playing." Pills MUSIC_VISUALS: aurora
    "Aurora", bars "Spectrum", wave "Waveform", pulse "Pulse",
    ambient "Ambient Glow", off "Off" → music_visual.
  - **Home dashboard layout** row — help "Show, hide, reorder,
    and restyle your home rails." + a "Customize" button →
    `onCustomizeHome` (the shell navigates Home and opens the
    Home editor; Roku: HomeScreen.openEditor via the shell).

## 5. LIVETV category ("Live TV & Issues")

### 5.1 "Retro commercial breaks" (badge "SERVER-WIDE", subtitle "Shared broadcast commercial breaks built directly into the Live Guide clock so every viewer stays 100% in sync.")

State comes from `GET /api/player/commercials/config`
(`fetchCommercialsConfig`, no ?guide=1 here) → `CommercialsConfig
{enabled, era "auto", mode "cable", can_edit, clips, status}`; the
screen's `isAdminUser` = `config.can_edit`. Status polls
`GET /api/player/commercials/status` every 3 s while warming.
`CommercialsStatus{ready, total_count, cached_count, local_count,
cache_mb (double), max_cache_mb 500, warming, error?, started?}`.

- Toggle **"Include retro commercials in Live Guide"**, enabled
  only for admins and not while saving. Help = the status hint:
  warming → "Fetching retro spots from Archive.org… N ready so
  far." (or without a count, "Fetching retro spots from
  Archive.org. This takes a few minutes."); count>0 → "N retro
  spots ready (X / Y MB cached)."; else "Off by default.
  Auto-caches vintage 15–60s spots (max 500 MB)." — plus, for
  non-admins, the suffix " Managed by server admin." (not on the
  warming lines).
- Writes are PARTIAL: `PUT /api/player/commercials/config` with
  only the changed keys among `{enabled, era, mode}`
  (`saveCommercialsConfig`). Optimistic flip; a failure restores
  the old config and sets saveError "Couldn't save the commercial
  settings. Try again in a moment."
- When enabled: **"Commercial era"** pills — auto "Auto", 70s, 80s,
  90s, 2000s, kids "Kids", mix "Mix"; **"Break style"** pills —
  cable "Classic cable", short "Short (1–2 spots)".
- Admin-only buttons: **"Fetch spots now"** ("Fetching spots…"
  while warming) → `POST /api/player/commercials/warm` with body
  `{"era":"<era or "mix">"}`; when the answer has
  `started == false && !warming`, the note becomes "Your
  commercial space is full: N spots. Clear it to fetch a fresh
  set."; on error "Couldn't reach the server. Try again in a
  moment." **"Clear cache"** ("Clearing…" while running), enabled
  when cached_count > 0 → `DELETE /api/player/commercials/cache`.

### 5.2 "Reported media issues" (badge: "N OPEN" when open_count>0, else "ADMIN QUEUE" when can_manage, else "MY REPORTS"; subtitle "Broken files, audio/sync issues, or bad metadata flagged from movies, episodes, YouTube, music, podcasts, and audiobooks.")

- `GET /api/player/issues` → `PlayerIssuesResponse{success,
  can_manage, open_count, issues: [PlayerIssue]}`. PlayerIssue:
  id, profile_id, profile_name "", item_type, item_id, title,
  subtitle "", file_path "", category "playback", note "",
  position_sec, status "open", admin_note "", created_at (epoch
  SECONDS as a Long — the model declares Long), resolved_at?.
- Empty: "No reported media issues yet. Tap the flag icon on any
  movie, episode, YouTube video, track, podcast, or audiobook to
  report a broken file."
- Rows (first 20): title + status chip (status uppercase; open is
  amber, else green), meta `"<ITEM_TYPE uppercase> · <category>"`
  (+ " · by <profile_name>" when non-blank), note when non-blank,
  file_path when non-blank. When `can_manage` and the issue is
  open: **Resolve** / **Dismiss** buttons →
  `PUT /api/player/issues/<id>` with body `{"status":"resolved"}` /
  `{"status":"dismissed"}` (`PlayerIssueUpdateRequest{status,
  admin_note}` — admin_note null is omitted? The request model has
  no EncodeDefault annotation on adminNote: it is a nullable field
  with no default, so kotlinx sends `"admin_note":null`. The port
  sends exactly `{"status":"..."}` — see the divergence note in
  the code; the server reads status only for this flow), then the
  list refetches and the Saved badge pulses. One update at a time.

## 6. SUBTITLES category

Card "Subtitles" (badge "THIS SCREEN", subtitle "Preview updates
live as you adjust."):

- A preview strip: the line "The night is darkest just before the
  dawn." at the size for the current pref (small 13 / medium 16 /
  large 19 sp), over a gradient darkened by `brightness`
  (alpha = max(brightness, 0.35)), in a black 75% box when
  subtitle_box is on.
- **"Subtitle size"** segmented: Small / Medium / Large →
  subtitle_size (device pref).
- Toggle **"Dark backing box"** — help "Improves contrast over
  bright scenes." → subtitle_box (device pref).

## 7. NOTIFICATIONS category

Two card groups (the phone-only "This device" card is `!isTv` —
absent on TV):

### 7.1 "What to tell you" (badge "PROFILE", subtitle "Shared with every screen of <profile name>.")

From `notificationsClient(api)` (core PlayerNotifications):
`GET /api/player/notifications/prefs` → envelope `{prefs, kinds}`;
kinds falls back to `NotificationChannels.KNOWN` when the server
sends none. `NotificationKindInfo{id, label, help "", default
true, locked false}`. `NotificationPrefs` is FLAT keys on the
server; the client model: kinds {id: bool}, featured_not_in_library
false, memories_time "09:00", quiet_hours false, quiet_start
"22:00", quiet_end "08:00", digest false, digest_time "18:00",
timezone "". Parse rules (NotificationsJson.parsePrefs): times
must match `^(\d{1,2}):(\d{2})` with h 0–23, m 0–59, re-formatted
zero-padded, else the default; bools accept true/false/1/0/yes/no/
on/off strings too.

- One toggle row per kind: label = kind.label; help = kind.help,
  or for a locked kind `(help or "From your admin") + " · always
  on"`; checked = locked || (kinds[id] ?? kind.default); locked
  kinds are disabled.
- When kind `featured_movie` is on: extra toggle **"Also films
  not in your library"** — help "Newly released anywhere, not just
  what's here to watch" → featured_not_in_library.
- When kind `home_memories` is on: "Time of day" segmented from
  DAY_TIMES [08:00, 09:00, 12:00, 18:00, 20:00] with the current
  value merged in (sorted) when not listed (`withCurrent`) →
  memories_time.
- Load failure: "Couldn't load notification settings. <message>"
  inside the card; before load: "Loading…".

### 7.2 "When" (badge "PROFILE", subtitle "Quiet hours and the daily digest, on your profile's clock.") — only once prefs loaded

- Toggle **"Quiet hours"** — help when on: "Held from <start> to
  <end>, then sent. Admin messages still come through"; off:
  "Off". When on: "From" segmented QUIET_STARTS [20:00, 21:00,
  22:00, 23:00, 00:00] (withCurrent) and "Until" segmented
  QUIET_ENDS [06:00, 07:00, 08:00, 09:00, 10:00] (withCurrent).
- Toggle **"Daily digest"** — help when on: "One notification a
  day at <time>, instead of each one. Invites and admin messages
  still come right away"; off: "Each one as it happens". When on:
  segmented DAY_TIMES (withCurrent) → digest_time.
- **"Send a test"** row — help is the test state or, idle on TV,
  "It lands on the bell". **Send** button → `POST
  /api/player/notifications/test` with body `{}`; success on TV →
  "Sent. Look at the bell"; failure → "Couldn't send it. Try again
  in a moment."; while sending "Sending…".
- Saves: `save(edit)` computes the timezone side-effect first —
  when the edit's timezone is blank AND (quiet_hours or digest is
  on) AND the device's zone id contains '/', the device zone
  becomes the timezone in the same save. The PUT body is
  `changesFrom(before)`: ONLY the keys that differ (kinds as one
  nested object of just the changed kinds). `PUT
  /api/player/notifications/prefs`; an empty change set is not
  sent at all. Success: the response's prefs (when present)
  replace local, `onSaved` pulses the badge. Failure: local prefs
  roll back to `before`, saveError "Couldn't save that change.
  Try again in a moment." (rendered under the section).

### 7.3 "Reactions and sharing" (SocialSettingsCard; badge "ALL SCREENS", subtitle "What people on this server see of each other.")

Rendered only when `GET /api/player/social` (`fetchSocial`) →
`SocialHome{enabled}` has enabled == true (SocialHub.refresh; the
card returns nothing otherwise). `SocialPrefs{see "everyone",
tell_sender true, rate_prompt true}`.

- "Reactions while watching" — text "Others' reactions float up
  at the moment they made them, and the busy moments show on the
  seek bar." 3-way choice: everyone's / Only mine / Off →
  see ∈ everyone|mine|off.
- Toggle **"Let people know when I've watched what they sent"** —
  help "When you play through something someone sent you, they
  get a note saying so." → tell_sender.
- Toggle **"Ask me to rate what I finish"** — help "A small card
  after a film, an episode, a book or an album. Never in the way."
  → rate_prompt.
- Footer: `SocialEmojis.ATTRIBUTION` = "Animated emoji: Noto
  Animated Emoji by Google, CC BY 4.0" (Social.kt:154).
- Writes: optimistic local set, then `PUT /api/player/social/prefs`
  with only the changed key (`{see}` / `{tell_sender}` /
  `{rate_prompt}`); the badge pulses only on success.

## 8. SERVER category ("Server & Device")

Card "Connected server" (badge "CERT-PINNED", subtitle "Direct
HTTPS · zero cloud media relay."):

- Meta rows: "Server" = record.server_name ?: "SoulSync";
  "Profile" = record.profile_name; "Fingerprint" =
  formattedFingerprint (lookup_id's first 12 chars, uppercased,
  grouped XXXX-XXXX-XXXX — `plFormatFingerprint` already ports
  this), accent-colored.
- Toggle **"Sign in automatically as <profile name>"** — help
  "Opens straight into this profile instead of asking who's
  watching. Off, the app shows every profile when it starts and
  asks for the PIN on one that has it." State:
  `autoSignInProfile(lookupId) == record.profileId`; writing sets
  or clears the per-server device pref (PlayerDevicePrefs; Roku:
  the device-prefs registry store, keyed by lookup_id).
- **"Unpair This Device"** button → confirm dialog: title "Unpair
  this device?", text "This clears your pinned certificate and
  device token from Android Keystore. You'll need a new pairing
  code to reconnect.", buttons **Unpair** (danger) / **Cancel**.
  Unpair → the shell's unpair path (Roku: `unpairToPairing`,
  which clears the vault and returns to pairing).

## 9. Device prefs (PlayerDevicePrefs) — Roku storage

Android: SharedPreferences `soulsync_player_device_prefs`,
defaults in `DeviceDisplayPrefs` (video_quality "auto",
picture_fit "fit", brightness 1.0 clamped [0.15, 1.0],
background_trailers true, subtitle_size "medium", subtitle_box
true, music_visual "aurora", crossfade_seconds 4 clamped [0, 12],
smart_album_gapless true, prefetch_count 10 clamped [0, 10],
hide_lyric_translation false, eq_enabled false, eq_preset "flat",
eq_custom "0,0,0,0,0"). Plus `auto_sign_in_<lookupId>` and the
layout device id (Roku's lives in the vault module already).
Roku: a dedicated registry section ("soulsync" is the vault's;
device prefs get their own keys in a `dp*` module — they must
survive unpairing exactly as Android's separate prefs file does,
and `vaultClear` must not touch them). Writes are whole-record
(Android's update() rewrites every key on every change).

## 10. Roku notes

- The screen refetches settings on open (its own fetch, not the
  shell's copy) — Android does the same (`LaunchedEffect(api)`).
- Every profile save PUTs the whole object; the NEVER-omission
  rule in §2 is load-bearing.
- Theme pickers apply immediately through the shell: the screen
  publishes the new settings (Android's `onSettingsChanged`), the
  shell re-derives its theme and hands the screen a fresh
  themeData — the same loop Android runs through
  `LaunchedEffect(playerSettings.accentColor)`.

## 11. Since the study (Dec 27, 2026)

- **Audio & Subtitles** (badge "ALL SCREENS") has the languages films
  and shows start in: "Audio language", "Subtitles" (Automatic, Always,
  Off) and "Subtitle language". They belong to the profile
  (`audio_language`, `subtitle_language`, `subtitles`) and are only
  shown when the server lists its `languages`.
- One of them is saved on its own. The server answers with its best
  guess for a language nobody chose, and saving all settings at once
  would turn that guess into a choice.
- What a file starts with is the server's answer (`pick`,
  `pbParsePick`), and a track picked by hand is told to it.
