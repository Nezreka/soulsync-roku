# How it all works — cross-cutting behavior the Roku port must honor

**Status: binding.** This study governs every screen build in `soulsync-roku`.
It describes how the SoulSync player system actually behaves — where state
lives, who owns it, and how devices stay in agreement — as established from
the Android TV app's code (`~/workspace/soulsync-mobile-app`) and the API
inventory in [api-parity-inventory.md](api-parity-inventory.md). Endpoint
numbers like (#91) refer to that inventory.

The one rule that follows from everything below:

> **The server owns almost everything the user can see. The client owns
> almost nothing.** A Roku screen that caches server state across sessions,
> stores locally something the server owns, or invents a local default where
> the server has a value is a defect — even if it looks identical.

Every claim below carries its evidence (file + endpoint/field). Anything the
code could not establish is collected in §7 and marked ⚠ NOT ESTABLISHED —
builders must not guess those.

---

## 1. The token is the profile (read this first)

Everything token-scoped follows from one fact: **the device token is bound
to a profile on the server, and the profile is a property of the token, not
of the device.**

- Pairing mints a temporary *unprofiled* token (15 min,
  `POST /api/devices/redeem`, `pick_seconds` default 900), the user picks a
  profile (`POST /api/devices/me/profile`), and the same token is *upgraded
  in place* to the permanent device token (`AdmitClient.kt` header comment;
  inventory #17–#19).
- From then on, every `/api/player/*` call is implicitly "as that profile":
  progress, watchlist, settings, guide favorites, presence, downloads are
  all resolved by the server from the Bearer token
  (`CertPinningOkHttp.kt` injects it on every request; inventory §3.1).
- Switching profile does **not** change the token. `POST
  /api/devices/me/switch-profile` (#25) re-binds the token server-side. The
  Android shell responds by bumping `profileEpoch`, which **rebuilds the
  entire API client and remounts the whole UI** (`PlayerShell.kt`:
  `val api = remember(activeBaseUrl, pinnedClient, profileEpoch)`,
  `key(profileEpoch) { … }`, navigate to Home, clear to root). Settings,
  presence, avatar, and every profile-scoped list are refetched for the new
  profile.
- **Roku rule:** a profile switch is a full state reset. Discard every
  profile-scoped cache (settings, continue list, watchlist, favorites,
  presence), refetch, and land on Home. Anything less leaks the previous
  profile's state into the new one.
- HTTP 401 anywhere means the token is dead (revoked or expired) →
  `MusicApiResult.DeviceRevoked` → the app unpairs back to the pairing
  screen. Roku must preserve this distinction on every call (inventory §3.1).

What the client stores locally about the pairing is exactly one record
(`core/storage/PairedServerRecord.kt`, Keystore-encrypted vault): `lookup_id`,
`server_pubkey`, `cert_fingerprint_sha256`, `candidate_addresses`,
`last_working_base_url`, `device_token`, `server_name`, `profile_id`,
`profile_name`. (Roku equivalent: the registry vault — inventory flag F3.)

---

## 2. Settings taxonomy

There are exactly three classes. The Settings screen (`SettingsScreen.kt`)
shows all three side by side, which is how ports go wrong — they look like
one list but have three different owners.

### 2.1 Per-profile server settings — `GET/PUT /api/player/settings` (#91/#92)

Stored on the server, resolved from the device token, therefore **per
active profile**. Android names the object `profileSettings` throughout
`SettingsScreen.kt`. Fields (`PlayerModels.kt` `PlayerSettings`, defaults
are the *client-side decode defaults* used when the server omits a field):

| Field | Default | What it does (evidence) |
|---|---|---|
| `share_activity` | `true` | Whether other profiles see this profile's playback in Watching Now. The Android client sends presence unconditionally (see §4.4); the server reports the effective state back as `PresenceResponse.sharing`, and `WatchPartyAndWatchingScreen.kt` shows "Activity sharing is off in Settings — others can't see what you're playing." when it is false. Visibility is therefore **server-mediated**; the toggle's owner is this settings object. |
| `autoplay_next` | `true` | ⚠ No consumer exists in the Android app code — it is read/written in `SettingsScreen.kt` only. It is presumably honored by the web player and/or server-side episode flow. Roku must still read/write it faithfully (see ⚠ in §7). |
| `still_watching_after` | `3` (episodes) | Same status as `autoplay_next`: written by Settings, no Android consumer found. |
| `show_movie_ratings` | `false` | Card display. Consumed via `LocalPlayerSettings` in `PlayerComponents.kt` (card rendering). |
| `show_tv_episode_count` | `true` | Card display, same path. |
| `show_year_on_cards` | `true` | Card display, same path. |

How a client must honor them:

- Fetch once when the shell starts (`PlayerShell.kt` `LaunchedEffect(api)`
  → `api.fetchSettings()`), publish to all screens (Android:
  `LocalPlayerSettings` CompositionLocal), and **refetch after every
  profile switch** (the client rebuild in §1 does this automatically).
  There is no polling and no push: a change made on another device/profile
  session is picked up on next app start or profile switch, not live.
- Writes are **whole-object**: every toggle in `SettingsScreen.kt` calls
  `saveProfile(profileSettings.copy(field = it))` → `PUT
  /api/player/settings` with the complete `PlayerSettings` body, and the
  response replaces the local copy (`SettingsScreen.kt` `saveProfile`).
  Roku must PUT the full object it last fetched, never a partial patch —
  a client that PUTs only defaults would wipe the profile's other choices.
- Settings screen itself refetches on open (`LaunchedEffect(api)` in
  `SettingsScreen.kt`).

### 2.2 Per-device local settings — no endpoint, ever

`PlayerDevicePrefs.kt` (`DeviceDisplayPrefs`, Android `SharedPreferences`
file `soulsync_player_device_prefs`; Roku: registry via `DevicePrefs.brs`).
These describe *this screen and this room*, and the web player's equivalents
are browser-scoped — they are **not synced anywhere**:

| Key | Values / default |
|---|---|
| `video_quality` | `auto` (default) / `original` / `1080p` / `720p` / `480p` |
| `picture_fit` | `fit` (default) / `fill` / `stretch` |
| `brightness` | 0.15–1.0, default 1.0 (implemented as a black-overlay alpha) |
| `background_trailers` | bool, default `true` |
| `subtitle_size` | `small` / `medium` (default) / `large` |
| `subtitle_box` | bool, default `true` |
| `music_visual` | `aurora` (default) / `bars` / `wave` / `pulse` / `ambient` / `off` |
| `crossfade_seconds` | 0–12, default 4 (read live by `SoulSyncPlaybackService.kt` from the same prefs) |
| `smart_album_gapless` | bool, default `true` (also read by the playback service) |
| `prefetch_count` | 0 / 3 / 5 / 10, default 10 |

**Roku rule:** these live and die on the device. Never send them to the
server, never read them from a server response. (Several have no Roku
playback effect at all — inventory flag F5 — but they remain per-device UI
state, not server state.)

Also per-device, stored with the pairing rather than the prefs file:

- The **presence session id** — a property of the API client instance:
  `"android-" + UUID.randomUUID().toString().take(12)`
  (`PlayerApiClient.kt` line 484). It is *not* persisted and *not*
  per-install (this corrects the inventory §3.3 #12 wording): a new client
  instance (app relaunch, base-URL change, profile switch) means a new
  session id. Roku: generate `"roku-" + …` the same way, once per client
  instance.
- `last_working_base_url` and the refreshed candidate address list — the
  shell re-fetches addresses from `GET /api/devices/me` (#20) on start and
  persists changes into the vault record (`PlayerShell.kt`). Address
  selection itself (LAN-first race, #21) is a device-local transport
  decision, never server state.

### 2.3 Global / server-owned configuration that is not a "setting"

These apply to every client because there is only one copy, on the server:

- **The Home row catalog** (§3) — labels, hints, allowed styles, and which
  rows exist come from the server in every home-layout response.
- **Guide channel specs with `scope == "server"`** (§5.3) — admin-defined
  channels every profile sees.
- **Per-profile download permission** — `allow_downloads` / `max_items`
  are set by an admin (`PUT /api/player/admin/users/{profileId}/downloads`,
  #97) and read back in `GET /api/player/downloads` (#93,
  `MyDownloadsResponse.allow_downloads / max_items / is_admin`). The
  Android download engine checks them client-side before downloading
  (`OfflineDownloadManager.kt`: refuses when `!allowDownloads &&
  !isAdmin`). The permission is server-owned; the check location is a
  client behavior to mirror where applicable.
- **Request modes** — `GET /api/video/requests/options` (#64) returns
  per-kind `download | ask | none`, decided on the server (library /
  integration configuration). Clients render the mode; they never choose it.
- **Server name** — comes from the verified Connect payload at pairing
  (`PairedServerRecord.serverName`), displayed in Settings and the profile
  sheet, fallback literal `"SoulSync"` (`SettingsScreen.kt`:
  `record.serverName ?: "SoulSync"`). It is not fetched from a settings
  endpoint. The 12-character pairing fingerprint shown next to it is
  *derived locally*: `lookupId.take(12)`, uppercased, grouped by 4
  (`PairedServerRecord.formattedFingerprint`).

### 2.4 Not settings at all

- **Theme/design tokens are compiled in, never fetched.** `SoulSyncTheme.kt`:
  "Official SoulSync design tokens ported 1:1 from `SoulSync/webui/static/
  tokens.css`" — accent `0xFF1DB954`, canvas `--pl-ink` `0xFF07070A`, etc.
  There is no server theme endpoint and no per-server branding payload
  beyond the server name above. Roku uses the same token values (see
  docs/design-parity.md).

---

## 3. The shared Home layout

### 3.1 Where it lives and its exact shape

Server-side, via three calls (`PlayerApiClient.kt` lines 564–590):

- `GET /api/player/home-layout?device={device}` (#3) →
  `HomeLayoutResponse{layout, catalog, shared}`
- `PUT /api/player/home-layout` (#4), body
  `HomeLayoutPutRequest{layout, device, shared}` — `device` is sent as
  `null` when `shared == true`
- `DELETE /api/player/home-layout?device={device}` (#5) — reset

`HomeLayout` (`PlayerModels.kt`): `{version: Int = 1, billboard: Boolean =
true, rows: [LayoutRow{id, style, on}]}` where `style ∈ standard | large |
wide | ranked`. Client decode defaults (`HomeLayout.defaultRows()`, used
when the server returns nothing usable): `continue` (wide), `watchlist`,
`new-episodes` (wide), `top-rated` (ranked), `recent-movies`,
`recent-shows`, `recent-music`, `youtube` (wide), `podcasts`,
`audiobooks` — all `on = true`, billboard on.

The response's `catalog` (`LayoutCatalog{version, rows: [RowDef{id, label,
hint, styles[], style, on}]}`) is the **server-owned menu of rows that
exist**. The layout only orders/toggles/styles catalog rows (plus custom
genre rows, §3.3). A row id the catalog doesn't define has no label or
allowed-style list — Roku must render from the catalog, not from a
hardcoded row list.

### 3.2 Shared vs per-device — the exact mechanism

This is the part Boulder called out, and the mechanism is a single flag:

- `HomeLayoutResponse.shared` says whether the layout returned is the
  shared one. The editor exposes it as a switch: "Shared layout across
  devices — Sync this Home order with Web & TV" (`HomeEditorSheet.kt`).
- **Fetch:** `HomeScreen.kt` calls `api.fetchHomeLayout(device = "phone")`
  on load. The server resolves the `device` key against the shared flag:
  a profile/server with sharing on returns the one shared layout; with
  sharing off, each device key has its own.
- **Save:** `HomeScreen.kt` line 926 —
  `api.saveHomeLayout(layout = updated, device = if (shared) "*" else "phone")`.
  Shared saves go out under the literal device key `"*"` (and `device =
  null` in the PUT body when `shared` is true, per `saveHomeLayout` in
  `PlayerApiClient.kt`); per-device saves go under `"phone"`.
- **Reset:** `DELETE …?device="phone"` (line 932) — note reset always
  targets the `"phone"` key in the Android code, even in shared mode.
- ⚠ **The device key is literally `"phone"` everywhere in this app** —
  `fetchHomeLayout(device = "phone")`, save `"phone"`, reset `"phone"`;
  the client's own default parameter `"android-phone"` is never what the
  screens pass. This app *is* the TV app, and it still uses `"phone"`.
  **Roku must not invent a `"roku"` or `"tv"` key on assumption** — doing
  so would silently fork the layout away from the other clients in
  per-device mode. Which key Roku should use is a decision for Boulder
  (⚠ §7); until decided, mirror the TV app's behavior.
- The editor's other controls (`HomeEditorSheet.kt`, a 1:1 port of the web
  `/player` editor): billboard on/off, per-row on/off, per-row style,
  reorder up/down, reset. All edits are draft-local until Save; Save PUTs
  the whole layout (last writer wins, §6).

### 3.3 Custom genre rows

The editor can add rows with ids `genre:movie:<Genre>` /
`genre:show:<Genre>` (`HomeEditorSheet.kt`; chips are built from the
catalog's genre list, max 6 offered). They are ordinary layout rows — the
*content* is filtered client-side from the video catalog (#2) by genre.
Roku must support these ids in the layout and in `labelForRowId`-style
labeling ("<Genre> Movies" / "<Genre> Shows").

### 3.4 When it changes on another client

There is **no push, no polling, and no version check** in the Android code.
Home fetches the layout in its initial load (`LaunchedEffect(api)` in
`HomeScreen.kt`, alongside continue/catalog/watchlist/albums/podcasts/
books in parallel) and applies it only if `layout.rows` is non-empty.
Consequences Roku must reproduce, not "improve":

- A layout change made on the web or another device appears when Home is
  next loaded with a fresh fetch (app start, profile switch — anything
  that rebuilds the client/Home). It does not live-update an open Home.
- The local edit flow is optimistic: `onSave` updates local state
  immediately and fires the PUT in the background; a failed PUT is not
  surfaced to the user in the Android code.
- The layout is **not profile-switched separately** — it is fetched with
  the device token, so it follows the token's profile binding like
  everything else (§1), keyed additionally by the device/shared mechanism
  above. Whether the server stores layouts per profile or per server is
  ⚠ not provable from the client (§7); the client-visible contract is
  exactly the flag + device key behavior above.

---

## 4. Cross-device state

All of the following are **server-stored under the token's profile** unless
said otherwise. "Sync" below means: there is no socket anywhere in this
system — **the Android app contains no WebSocket code at all** (inventory
§3.11). Everything is fetch-on-load or HTTP polling at the intervals given.

### 4.1 Playback progress & Continue Watching

- Write: `PUT /api/player/progress` (#10), body
  `PlaybackProgressRequest{item_type, item_id, position_seconds,
  duration_seconds?, finished, meta?}`. `meta` is a `ProgressMeta{title,
  subtitle, artwork, backdrop, href, parent_id, parent_title}` built by
  the *client* (`PlaybackCoordinator.buildProgressMeta`, with per-type
  `href` like `/player/tv/<showId>`) — the server stores and returns it
  verbatim in Continue Watching rows, so a Roku client that sends a
  thinner meta degrades every other client's Continue rail.
- Read: `GET /api/player/continue?limit=30` (#1) → `ProgressRow{item_type,
  item_id, position_seconds, duration_seconds?, finished, meta,
  updated_at}`. Fetched when Home loads; the client renders rows as
  returned (no client-side filtering of `finished` in `fetchContinue`).
- Resume: screens construct playback with `resumePositionMs =
  positionSeconds × 1000` from the progress row (Home continue rail,
  `HomeScreen.kt` lines 474/505/519; Watching Now join-in,
  `WatchPartyAndWatchingScreen.kt` line 314). The video overlay seeks to
  it after prepare (`VideoPlayerOverlay.kt` line 144–145); transcode
  starts pass it as the `t` parameter (#9). There is no server "resume"
  call — resume is just "fetch progress, start at position".
- When progress is written (Android behavior, `PlaybackCoordinator.kt`):
  - **Video:** on player close — `closeVideo()` saves once with the final
    position and `finished = duration > 0 && position ≥ 92% of duration`,
    then `DELETE /api/player/presence` (#13). The overlay's 400 ms loop is
    HUD-only; it does not save progress.
  - **Podcasts & audiobooks (audio):** continuously — the shell runs
    `syncAudioProgress()` every **1 s** (`PlayerShell.kt`), which PUTs
    progress (no `finished` flag) whenever position > 0 for item types
    `podcast`/`audiobook` only.
  - **Music tracks:** the coordinator does **not** save track progress in
    the code reviewed; `MusicApiClient.reportProgress` (#10 variant) has
    no production call site in the app module (only a unit test). ⚠ Treat
    "tracks report progress like podcasts" as NOT ESTABLISHED (§7).
- Remove: long-press/context-menu "remove from Continue Watching" →
  `DELETE /api/player/progress?item_type=&item_id=` (#11).
- Conflict behavior: plain overwrite per `(item_type, item_id)` — the
  most recent PUT wins; `updated_at` orders the rail. Two devices playing
  the same item race by last write. There is no merge and no locking.

### 4.2 Watched flags

- There is **no mark-watched endpoint in the client**. `watched` arrives
  computed inside detail responses: `MovieDetail.watched?`,
  `DetailEpisode.watched?` (#26/#27). The UI only reads it (episode rows
  render a watched treatment; "up next" picks the first episode with
  `owned && watched != true`, `MoviesAndTvScreens.kt` line 1226).
- The only client action that plausibly sets it is finishing playback
  (§4.1, `finished = true` at the 92% threshold). ⚠ Whether the server
  derives `watched` from progress, and at what threshold, is server
  behavior not visible in this code (§7). Roku rule: never invent a local
  watched state; render the server's flag, and produce it the same way —
  by reporting finished progress.

### 4.3 Watchlist

- Server-stored, per profile: `GET /api/player/watchlist` (#58),
  `PUT /api/player/watchlist` (#59, body `{item_type, item_id, meta?}`),
  `DELETE /api/player/watchlist?item_type=&item_id=` (#60).
- Fetched at Home load and by the Watchlist screen; card/detail context
  menus toggle with PUT/DELETE and update local state from the action,
  not by refetching the whole list. The Home `watchlist` layout row
  renders this same server list.
- Conflict: set semantics per item — PUT adds (idempotent shape), DELETE
  removes; last action wins. No ordering field is client-managed;
  `added_at` comes from the server.

### 4.4 Presence / Watching Now

- Write: `POST /api/player/presence` (#12), body
  `PresenceHeartbeatRequest{session, item_type, item_id, position,
  duration?, playing, live = false, meta}`. Despite the type name, the
  Android coordinator sends it **on events, not on a timer**:
  `reportPresence()` fires on play start, pause (`playing=false`), and
  resume (`PlaybackCoordinator.kt`). Position is the position at that
  moment. Stop/exit sends `DELETE /api/player/presence?session=…` (#13).
  ⚠ Whether the server expires sessions it stops hearing from, and after
  how long, is not in the client code (§7) — but note Android can leave a
  stale session behind if the app dies without the DELETE.
- Read: `GET /api/player/presence` (#69) → `PresenceResponse{sessions:
  [WatchingSession], sharing}`. Session rows carry `profile_id`, profile
  name/avatar, `you` (bool — this device's own profile), item, `playing /
  paused`, `live`, optional guide `channel{id,name,number}`, and position
  under both spellings (`position`/`position_seconds`,
  `duration`/`duration_seconds`; client resolves position-then-seconds).
- Poll intervals (measured in the screens):
  - Watching Now screen: fetch presence + `GET
    /api/player/presence/together` (#70) together, then **every 8 s**
    (`WatchPartyAndWatchingScreen.kt` line ~165, `delay(8_000L)`).
  - The shell fetches presence **once** at start for the sidebar
    "watching others" count (`sessions.count { !it.you }`,
    `PlayerShell.kt`). It is not re-polled in the shell.
  - Party detail screen polls its party every **2.5 s**; the video
    overlay polls party state/chat every **2 s** (§4.5).
- `sharing` (see §2.1): the response tells the *viewing* client whether
  the active profile's own activity is being shared; when false the
  Watching Now screen shows the explanatory banner quoted in §2.1.
- "Watch together" (#70) is fully derived server-side from everyone's
  progress/presence (`TogetherTitle{mine, others, …}`) — clients only
  render it. Joining someone plays their item at their `position`
  (Watching screen line 314).

### 4.5 Watch parties

- Fully server-stored: `GET/POST /api/player/parties`, `GET
  /api/player/parties/{id}`, `…/join`, `…/state`, `…/chat`, `DELETE`
  (#71–#77). `WatchParty` carries `status`
  (`scheduled|lobby|playing|paused|ended`), `host_profile_id`, `is_host`,
  `is_member`, `can_control`, `live_position`, `lobby_track{…,
  live_position}`, members with `ready`, and `messages[]`.
- Sync is polling only: **2.5 s** on the party screen
  (`WatchPartyAndWatchingScreen.kt` line ~1049), **2 s** in the video
  overlay for chat/reactions/sync (`VideoPlayerOverlay.kt` line ~1037).
  Playback control goes through `POST …/state {action?, position?,
  shuffle_lobby_music?}`; clients follow `live_position` from the polled
  party object. There is no push channel to replicate.
- Permissions are server-computed per response (`is_host`, `can_control`)
  — the client renders controls from those booleans; Roku must do the
  same and never infer host rights from "I created it on this device".

### 4.6 Guide favorites, lineup, channels

- **Favorites:** server-stored, per profile. `GET
  /api/player/guide/favorites` (#56) → `{channels: [channelId]}`; toggle
  sends the **whole set back**: `PUT /api/player/guide/favorites` (#57)
  with `GuideFavoritesPutRequest{channels}` (`GuideScreen.kt` line
  1540–1542: local list updated, then `saveGuideFavorites(updated)`).
  Conflict: last whole-set write wins — a client holding a stale list
  will silently drop favorites added elsewhere. Roku must PUT the list it
  most recently fetched plus its toggle, exactly like Android.
- **Lineup:** `GET /api/player/guide/lineup` (#55) →
  `[GuideLineupEntry{channel_id, hidden, name?}]` — the profile's channel
  order, renames, and hidden set, **applied client-side** on top of the
  built channels (`GuideScreen.kt` line 931: "Apply Profile Lineup
  (order, renames, hidden) + Desktop GROUP order + Channel numbering from
  101"). **There is no lineup write call anywhere in the Android client**
  — lineup editing happens somewhere else (web /player); Android and
  therefore Roku are consumers only. Do not build a lineup editor against
  an invented endpoint.
- **Channels themselves** come from three sources, merged client-side:
  1. Built-in channels constructed in code from the catalog (comfort,
     late-night, the kids block, etc. — `GuideScreen.kt` channel-building
     section, ported from desktop `/player`'s `schedule.ts` lineage);
  2. Saved channels from `GET /api/player/guide/channels` (#54b):
     top-level `server: […]` and `mine: […]` arrays of `{id, scope, spec}`
     — `GuideChannelSpec{name, kinds[], genres[], decades[], studios[],
     networks[], collection?, min_score?, kids, added_days?, show?,
     people[], order}`;
  3. Music channels (#48) and playlists (#40/#41) as channel sources.
  No client endpoint creates or edits saved channels either.
- **The schedule is generated locally, identically on every client.** The
  programme grid is computed from channel pools with the bit-exact
  FNV-1a + mulberry32 algorithm ported from desktop `schedule.ts`
  (inventory §3.9, flag F8). This is why the Guide agrees across devices
  with no schedule endpoint: same inputs + same algorithm + same day key
  (`YYYY-MM-DD`) = same grid. Any numeric deviation in BrightScript
  breaks that agreement invisibly. This is shared state by construction,
  and it is the easiest thing in the port to silently get wrong.
- **Kids channels are a content-rating filter applied client-side:**
  built-in kids channels pool only items whose `content_rating` passes
  `isKidSafe()` (rating non-blank and in the `KID_RATINGS` set; a stricter
  `isLittleKidSafe()` for "Little ones"), and saved-channel specs with
  `spec.kids = true` filter their pools the same way (`GuideScreen.kt`
  line 1002). The ratings themselves are server data on catalog items;
  the *filter* is client logic that must match exactly.

### 4.7 Music queue, playback state, likes

- **The queue is device-local and in-memory only.**
  `PlaybackCoordinator.queue` is a Compose state list; `playAudio`
  replaces it, `enqueueAudio` appends. It is never sent to the server,
  never persisted, and dies with the app. Playback speed is likewise a
  local coordinator field (cycles 1.0 → 1.25 → 1.5 → 2.0), not stored
  anywhere. Sleep timer and lyrics display state are local UI.
  **Roku rule:** do not sync a queue, do not expect another device's
  queue, do not persist speed. (What *does* cross devices for music is
  progress/presence per §4.1/§4.4 and likes/playlists below.)
- **Likes and playlist membership are server state** written as whole
  song references, not ids: `POST /api/user-playlists/liked`,
  `…/liked/remove`, `POST /api/user-playlists/{playlistId}/tracks`
  (#44–#46) with `PlaylistTracksWriteRequest{tracks: [SongRefPayload{
  title, artist, album?, duration_ms?, lib2_track_id?}]}`.
- **Playlists themselves** (`GET /api/player/playlists` #40, detail #41)
  are server objects in two families the client concatenates: `yours`
  (user playlists) and `mirrored` (playlists mirrored from external
  services — hence fields like `MusicPlaylist.kind`, `liked`). Discover
  playlists (#42/#43) are server-composed. No client call creates or
  deletes a playlist in the API surface reviewed.
- **Lyrics** are fetched per track (`GET /api/player/lyrics/track/{id}`,
  #47; client picks `synced ?: plain ?: lyrics`) and rendered locally;
  nothing about lyric state is stored or synced.

### 4.8 Notes, requests, calendar

- **Notes** are server-stored per item: `GET/POST
  /api/player/notes/{itemType}/{itemId}`, `DELETE /api/player/note/{id}`
  (#61–#63 — note the singular/plural trap in the inventory). Fetched when
  a detail screen opens. ⚠ Whether notes are visible across profiles is
  not determinable from the client (§7).
- **Requests** (ask/download for unowned items) are server workflows:
  `POST /api/video/requests` (#65) and `POST
  /api/player/music/request-track` (#66) return status flags
  (`got / already / on_the_way / …`) the client renders. The request
  itself, its mode (#64), and its fulfillment live entirely server-side.
- **Calendar** is server-computed (`GET /api/video/calendar`,
  `…/calendar/followed`, #78/#79). The Android calendar screen contains
  **no follow/unfollow call** — "followed" is whatever the server
  returns; the client cannot change it. ⚠ Where follow state is managed
  (presumably web) is outside this code (§7).

### 4.9 Downloads ledger

Server-stored for all devices: `GET /api/player/downloads` (#93) returns
rows keyed by `profile_id` **and** `device_id`/`device_name`, plus the
caller's `allow_downloads`, `max_items`, `is_admin`. Clients log completed
downloads (`POST /api/player/downloads`, #94 — Android sends
`device_id: "android"`) and removals (#95). The ledger is shared truth
(admin screen #96 reads everyone's rows); the *files* are device-local
(inventory flag F13 — the Roku channel has no equivalent store, but the
ledger reads still apply if a Downloads screen is built).

---

## 5. Profiles and permissions

### 5.1 The permission that gates pairing: "Use music apps"

- `AdmitClient.kt` header, verbatim: "`GET /api/devices/me/profiles`:
  returns profiles ALREADY filtered server-side by `\"Use music apps\"`
  (kid profiles excluded; client never filters)."
- So: a profile without the "Use music apps" permission **cannot be
  picked on a player device at all** — it never appears in the list. This
  is **server-enforced**; there is nothing for the client to hide, and
  Roku must **not** re-filter (a client-side filter would be a second,
  divergent source of truth).
- Kid profiles are excluded by the same server mechanism. There is no
  client-side "kids mode" profile concept: `DeviceProfileInfo{id, name,
  avatar_color, avatar_url, is_admin, needs, active}` has no kids flag.
  (Kids *content* exists as Guide channel filtering, §4.6 — a different
  thing entirely.)

### 5.2 PIN / password protection

- A profile's protection is advertised as `needs: "pin" | "password" |
  null` on the profile objects (#18, #24). The credential is submitted
  with the pick/switch call (`POST /api/devices/me/profile`,
  `POST /api/devices/me/switch-profile` with `{profile_id, pin?,
  password?}`); the **server verifies it** — 403 maps to
  `InvalidCredentials` in the admit flow (#18). The client never stores or
  checks a PIN locally.
- At pairing, an unprofiled token that expires mid-pick surfaces as 401
  (or 409 `device_pick_expired`) → the flow must restart from redeem
  (#18 result mapping). The in-app switcher surfaces server error text
  (`message`/`error`) and a distinct "Device session revoked." on 401
  (`PlayerShell.kt` profile sheet).

### 5.3 What an unprofiled token can and cannot do

From the admit flow's construction, the unprofiled (post-redeem,
pre-pick) token is used for exactly: `GET /api/devices/me/profiles` and
`POST /api/devices/me/profile`, with a 15-minute lifetime
(`pick_seconds`). No player endpoint is called with it anywhere in the
app. ⚠ The precise server-side allowlist is server code, not client code
(§7) — but the client-visible contract is: **no profile, no player**.
Roku's pairing flow must not attempt to render Home on an unprofiled
token.

### 5.4 Admin

- Admin surfaces are gated on a server-reported boolean: the shell sets
  `isAdminUser` from `MyDownloadsResponse.is_admin` (#93) at start
  (`PlayerShell.kt` lines 173–179). If admin, the sidebar shows "Users &
  Downloads" (→ AdminUsers, #96/#97); otherwise it shows plain
  "Downloads". This is **client-side hiding driven by a server value**.
- ⚠ Whether the server independently enforces admin on #96/#97 cannot be
  established from client code (§7). Roku mirrors the hiding exactly and
  does not treat it as a security boundary.

### 5.5 Enforcement summary

| Gate | Server-enforced | Client-hidden only |
|---|---|---|
| "Use music apps" profile eligibility | ✔ (list pre-filtered, #18) | — |
| Kid-profile exclusion from player devices | ✔ (same mechanism) | — |
| Profile PIN/password | ✔ (403 on wrong credential) | entry UI only |
| Activity sharing visibility | ✔ (server mediates; `sharing` reported back) | — |
| Party host controls | ✔ (`can_control`/`is_host` computed per response) | controls rendered from the flags |
| Download permission (`allow_downloads`) | value is server-owned (#93/#97) | the pre-download check is client-side (`OfflineDownloadManager.kt`) |
| Admin screens | value is server-owned (`is_admin`) | ✔ nav hiding (server enforcement ⚠ not established) |
| Guide kids channels | — (ratings are server data) | ✔ filter is client logic (`isKidSafe`) |
| Content ratings generally | — | display only (`show_movie_ratings`); no client-side content blocking by rating was found anywhere outside the Guide kids pools |

No other content gating exists in the client: with a valid profile token,
Movies/TV/Music/YouTube/Podcasts/Audiobooks are all fetched the same way
for every profile. If the server scopes catalog content per profile, it
does so invisibly to the client (⚠ §7).

---

## 6. Conflict & freshness rules (the whole system in one table)

| State | Write shape | Winner | Freshness on other devices |
|---|---|---|---|
| Progress (#10) | whole row per item | last PUT | next Home/detail fetch |
| Home layout (#4) | whole layout | last PUT | next Home load (no live update) |
| Player settings (#92) | whole object | last PUT | next app start / profile switch |
| Guide favorites (#57) | whole set | last PUT | next Guide load |
| Watchlist (#59/#60) | per-item PUT/DELETE | last action | next fetch |
| Presence (#12) | per-session POST/DELETE | latest event per session | 8 s poll (Watching Now); one-shot in shell |
| Parties (#71–#77) | server object, action POSTs | server state machine | 2–2.5 s poll while viewing |
| Downloads ledger (#94/#95) | append-style POSTs | server ledger | next fetch |

Client-side caches that sit in front of server truth (Android values;
Roku should match or consciously flag): video catalog **5 min**
(`PlayerApiClient.cachedVideoCatalog`), music channels **10 min**
(`cachedMusicChannels`). These are per-client-instance memory caches,
never persisted.

---

## 7. ⚠ NOT ESTABLISHED — do not guess these

Each item below could not be proven from the Android code. They are open
questions for Boulder / server-code inspection, and any Roku behavior that
depends on one must be flagged in its screen study, not assumed.

1. **Home-layout device key for Roku.** Android (the TV app) uses the
   literal key `"phone"` for fetch/save and `"phone"` for reset, with
   `"*"` as the shared save key. Whether Roku should also use `"phone"`
   (one layout shared with the phone/TV app in per-device mode) or a new
   key is a product decision the code cannot make.
2. **Home-layout storage scope on the server** — per profile, per server,
   or per (profile × device key): the client contract (§3.2) works under
   any of these; the server code decides.
3. **`autoplay_next` and `still_watching_after` consumers** — no Android
   code reads them for behavior. Who honors them (web player? server?)
   and what exactly they do there is unverified. Roku Settings must
   round-trip them regardless (§2.1).
4. **`share_activity` mechanics** — Android sends presence regardless of
   the toggle; the server reports `sharing` back. Whether the server
   drops, hides, or merely labels unshared presence is server behavior.
5. **Presence expiry** — no client-side TTL or heartbeat exists; how long
   a crashed client's session lingers in Watching Now is server-defined.
6. **Music-track progress** — no production call site saves progress for
   `item_type = "track"` in the app module reviewed. Whether tracks reach
   Continue Watching via another path (playback service internals, web,
   server inference) is unverified.
7. **`watched` derivation** — detail responses carry the flag; the
   server-side rule that sets it (progress threshold, manual marking in
   web, import state) is not in this code.
8. **Notes visibility across profiles** — endpoints are token-scoped;
   cross-profile read/write visibility is server policy.
9. **Guide lineup & saved-channel editing** — no write endpoints exist in
   the Android client for lineup or channel specs. Where they are edited
   (presumably web /player) and with what payloads is outside this code.
10. **Guide reminders** — the inventory (§3.9) describes reminders as a
    client-side GuideScreen feature, but **no reminder code, storage, or
    endpoint exists anywhere in the Android app or API clients reviewed**
    (full-text search for "reminder" across `app/` and `core/` is empty).
    Whether reminders exist in the web player only, were removed, or are
    planned is NOT ESTABLISHED. Do not build a Roku reminder feature from
    the inventory line alone.
11. **Calendar follow management** — `…/calendar/followed` is read-only
    from this client; where follows are set is not in this code.
12. **Server enforcement behind client-hidden gates** — admin endpoints
    (#96/#97) and any per-profile catalog scoping: the client hides and
    pre-filters nothing here; server-side enforcement is plausible but
    unproven from this side.
13. **Unprofiled-token allowlist** — the client uses it for two calls
    (§5.3); the server's exact allowlist is not visible.
14. **Settings storage scope** — the client treats `/api/player/settings`
    as the active profile's (naming, refetch-on-switch behavior), which
    is strong behavioral evidence for per-profile storage, but the
    server's actual keying is not in this repo.

---

## 8. Builder's checklist (per screen)

Before building any Roku screen, confirm against this doc:

1. Every list/object on the screen traces to a server endpoint in the
   inventory — if you're about to store it in the registry, stop: only
   §2.2 items and the vault record belong there.
2. Profile-scoped data is refetched (not carried over) on profile switch.
3. Writes use the same shape as Android: whole-object PUTs for settings,
   layout, and guide favorites; per-item calls for watchlist/progress.
4. Poll intervals match §4.4/§4.5 where the screen polls; nothing polls
   that Android fetches once.
5. Guide work preserves the bit-exact schedule inputs and algorithm
   (§4.6).
6. Permissions render from server values (`is_admin`, `can_control`,
   pre-filtered profile lists) — never from local inference.
7. Anything in §7 that your screen touches gets flagged in its page study
   for Boulder, not decided unilaterally.
