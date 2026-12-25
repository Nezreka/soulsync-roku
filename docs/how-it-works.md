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

**Corrected Dec 10, 2026.** The first version of this study was written
against a stale alpha checkout of the Android app. This version is re-based
on Android main `dece11d` (app 0.8.4) and SoulSync server dev `a6468c71`,
per the stale-base audit (`~/workspace/soulsync-roku-work/stale-base-audit.md`).
Where the two versions disagree, this one is right.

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
  /api/devices/me/switch-profile` (#25) re-binds the token server-side. (A
  separate list endpoint, `GET /api/devices/me/switch-profiles`, feeds the
  switcher.) The Android shell responds by bumping `profileEpoch`, which
  **rebuilds the entire API client and remounts the whole UI**
  (`PlayerShell.kt`: `val api = remember(activeBaseUrl, pinnedClient,
  profileEpoch)`, `key(profileEpoch) { … }`, navigate to Home, clear to
  root). Settings, presence, avatar, and every profile-scoped list are
  refetched for the new profile. The reset list is explicit in
  `applyProfile`: `HomeWarmCache.forgetProfile()` (continue list, catalog,
  watchlist, layout, TV shelves, memories, music caches),
  `forgetGuideForProfileSwitch()`, `SocialHub.forget()`,
  `ShareInbox.forget()`, `RatingsHub.forget()`, and the on-disk Home
  snapshot (`HomeDiskSnapshot.clear`) are all forgotten.
- **Roku rule:** a profile switch is a full state reset. Discard every
  profile-scoped cache (settings, continue list, watchlist, favorites,
  presence, guide state, social/ratings state, disk snapshots), refetch,
  and land on Home. Anything less leaks the previous profile's state into
  the new one.
- **A 401 unpairs only when it is a revocation.** The pinned client maps a
  response to `MusicApiResult.DeviceRevoked` (→ unpair to the pairing
  screen) only on `401 && isRevocation(body)`, where `isRevocation` means
  the body contains `"device_token_invalid"` or `"device_pick_expired"`
  (`CertPinningOkHttp.kt` `isRevocation`). A plain 401 with any other body
  is an ordinary error — the contract test is named
  "aPlain401IsNotAnUnpairing". Roku must preserve this distinction on every
  call: **any-401-unpairs is a defect** (it was one in the first Roku
  ApiTask). The pairing flow is the exception by design: AdmitTask's
  any-401 → expired mapping for redeem/pick is unchanged and correct
  there.
- **Guest profiles exist.** The server offers a built-in profile with
  `guest = true` on `DeviceProfileInfo` ("the built-in Guest: watches and
  listens, keeps nothing", `PlayerModels.kt`). The shell reads it from the
  active profile (`isGuest = activeProf?.guest == true`) and hides
  Watchlist and Your Ratings for guests (sidebar checks
  `LocalIsGuest`). The pairing-time profiles list parses `guest` in its
  Player variant too. A guest keeps nothing: no watchlist, no ratings.
- **"Who's watching?" gate.** Once per launch the shell stands a profile
  picker in front of the whole shell (`WhoIsWatching` in `PlayerShell.kt`)
  unless Settings' "Sign in automatically" is on (per device, per server).
  Then `ProfileGate.launch` answers how to open: straight in when the last
  profile had no PIN or password, or chose not to be asked for it here;
  otherwise that profile is signed in first, its PIN pad shown when it has
  one (Back from the pad is the picker). Picking a
  profile ends in the same `applyProfile` path as a switch; skipping keeps
  the current profile. The gate is per-launch (`ProfileGate.pickedThisLaunch`),
  not per pairing.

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
`SettingsScreen.kt`. The object has grown: `PlayerSettings`
(`PlayerModels.kt`) now carries 20 serialized fields (defaults are the
*client-side decode defaults* used when the server omits a field):

| Field | Default | What it does (evidence) |
|---|---|---|
| `share_activity` | `true` | Whether other profiles see this profile's playback in Watching Now. The server enforces it at presence ingest (§4.4) and reports the effective state back as `PresenceResponse.sharing`; `WatchPartyAndWatchingScreen.kt` shows "Activity sharing is off in Settings — others can't see what you're playing." when it is false. |
| `autoplay_next` | `true` | Auto-advance to the next episode/item. Has real consumers in the current app (§7 item 3, resolved). |
| `skip_intro` / `skip_credits` / `skip_recap` | `"ask"` | At an intro, recap, or the credits: `"ask"` (a button), `"auto"` (skipped, with an undo), or `"never"`. |
| `next_at_credits` | `true` | Offer the next episode when the credits start. |
| `ask_resume` | `null` ⚠NEVER | Resume / Start over prompt each time something partway through starts. `null` means an older server without the field: reads as off. |
| `still_watching_after` | `3` (episodes) | "Still watching?" check after this many episodes. Has real consumers now (§7 item 3, resolved). |
| `show_movie_ratings` | `false` | Card display. Consumed via `LocalPlayerSettings` in `PlayerComponents.kt` (card rendering). |
| `show_tv_episode_count` | `true` | Card display, same path. |
| `show_year_on_cards` | `true` | Card display, same path. |
| `show_episode_badges` | `false` | Resolution, runtime and rating on episode cards; off, a card shows only its number. |
| `show_youtube_titles` | `null` ⚠NEVER | The channel and the video's title over YouTube cards. `null` (older server) is treated as on by the cards. |
| `accent_color` | `"emerald"` | The profile's accent swatch (§2.4). |
| `canvas_theme` | `null` ⚠NEVER | The profile's canvas/background set (§2.4). `null` when the server predates it. |
| `commercials_enabled` | `false` | Retro Guide commercials (§4.6 note in the Guide study; `CommercialsConfig` is fetched separately). |
| `commercials_era` | `"auto"` | Commercial era selection. |
| `commercials_mode` | `"cable"` | Commercial break mode. |
| `sidebar_order` | `[]` | This profile's sidebar order for the WATCH/LISTEN places (`NavOrder`); empty → the server-wide order from `ServerPrefs` applies (`effectiveSidebarOrder`). |
| `sidebar_hidden` | `[]` | Places this profile left out of the sidebar; the effective hidden set is the server's plus the profile's (`effectiveSidebarHidden`). |

⚠NEVER = `@EncodeDefault(Mode.NEVER)` in the Kotlin model: **when the
field is null it is omitted from the PUT body entirely**, because an older
server refuses a whole save over a key it doesn't know. A Roku writer that
hardcodes the old 6-field object — or that sends these three keys with an
explicit null — breaks the round-trip. Rule: fetch the object, change the
field, send the object back with null-valued NEVER fields *absent*.

The GET response is an **envelope**, not the bare object:
`PlayerSettingsEnvelope{server: ServerPrefs, settings: PlayerSettings}`
(`PlayerApiClient.fetchSettings` decodes the envelope and folds `server`
into the returned object as a `@Transient` field — it is filled in from
the response and **never sent back**). `ServerPrefs` is the server-wide
player-setup state (§2.3): the server name and the server-wide sidebar
order/hidden defaults.

How a client must honor them:

- Fetch once when the shell starts (`PlayerShell.kt` `LaunchedEffect(api)`
  → `api.fetchSettings()`), publish to all screens (Android:
  `LocalPlayerSettings` CompositionLocal), and **refetch after every
  profile switch** (the client rebuild in §1 does this automatically).
  There is no polling and no push: a change made on another device/profile
  session is picked up on next app start or profile switch, not live.
- Writes are **whole-object, because that is what Android does**: every
  toggle in `SettingsScreen.kt` calls `saveProfile(profileSettings.copy(
  field = it))` → `PUT /api/player/settings` with the complete
  `PlayerSettings` body, and the response replaces the local copy.
  **The old warning that a partial PUT would wipe the profile's other
  choices is withdrawn**: the server's `settings.py put()` is a per-key
  upsert with all-or-nothing validation, so an omitted key keeps its
  stored value. Whole-object PUT remains the practice to mirror (it is
  the client's contract, and it is what keeps the NEVER-omission rule
  above meaningful), but the wipe hazard no longer exists server-side.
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
| `music_visual` | what Now Playing shows: `cover` (default) / `barscope` / `tunnel` / `dotplane`. Older versions kept Android's `aurora` / `bars` / `wave` / `pulse` / `ambient` / `off` here; `dpVisual` reads them |
| `crossfade_seconds`, `smart_album_gapless`, `prefetch_count` | Android only. A Roku plays one stream at a time, so the settings are gone here; a stored value is never read |
| `hide_lyric_translation` | bool, default `false` |
| EQ keys (`eq_enabled` / `eq_preset` / `eq_custom`) | `EqCurves` keys in the same prefs file: enabled bool default `false`, preset default `"flat"`, custom curve default `"0,0,0,0,0"` |
| `layout_device_id` | this install's layout screen id (§3.2), made once and kept in this same prefs file |
| `auto_last_<server>` | "1" / "0": open as the last profile used here (§1). Unset counts as on when `auto_sign_in_` is set, the older per-profile switch |
| `auto_sign_in_<server>` | the one profile whose PIN this install doesn't ask for (§1) |
| `open_profile_<server>` | the last profile when it had no PIN or password: it opens without asking the server first |

**Roku rule:** these live and die on the device. Never send them to the
server, never read them from a server response. (Several have no Roku
playback effect at all — inventory flag F5 — but they remain per-device UI
state, not server state.)

Also per-device, stored with the pairing rather than the prefs file:

- The **presence session id** — a **process-lifetime** constant:
  `APP_PRESENCE_SESSION = "android-" + UUID.randomUUID().toString()
  .take(12)` (`PlayerApiClient.kt` line 36), one id for the app's whole
  run, shared by every API client instance. This is deliberate, with the
  reason in the code: a per-client-instance id (the old behavior) left the
  old id's "watching" entry behind in Watching Now whenever a new client
  was built (Wi-Fi/mobile switch, profile change). **Do not resurrect the
  per-instance rule** — it recreates the stale-entry bug Android fixed.
  Roku: generate `"roku-" + …` once per channel launch (process), and use
  it for every client instance in that run. It is not persisted.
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
- **Server name** — has two sources. The pairing record carries the name
  from the verified Connect payload (`PairedServerRecord.serverName`),
  displayed in Settings and the profile sheet, fallback literal
  `"SoulSync"` (`SettingsScreen.kt`: `record.serverName ?: "SoulSync"`).
  But the name also has a **live settings source**: the settings GET
  envelope's `ServerPrefs.name` (§2.1) is what an admin set in player
  setup, and the shell adopts it when non-blank (`PlayerShell.kt`:
  `PlayerNavPrefs.serverName`). The 12-character pairing fingerprint
  shown next to it is *derived locally*: `lookupId.take(12)`, uppercased,
  grouped by 4 (`PairedServerRecord.formattedFingerprint`).
- **Server-wide sidebar defaults** — `ServerPrefs.sidebar_order` /
  `sidebar_hidden` are the admin's defaults for every profile; a
  profile's own `sidebar_order`/`sidebar_hidden` (§2.1) layer on top
  (profile order wins when non-empty; hidden sets union).

### 2.4 Theme is per-profile runtime state (not compiled-in constants)

The token *values* are compiled in, but **which set is live is a
per-profile server setting** (§2.1 `accent_color` × `canvas_theme`). The
old claim "theme is compiled in, never fetched" is wrong: the shell
applies the profile's choices at runtime (`PlayerShell.kt`:

```kotlin
LaunchedEffect(playerSettings.accentColor) { SoulSyncColors.applyAccent(playerSettings.accentColor) }
LaunchedEffect(playerSettings.canvasTheme) { SoulSyncColors.applyCanvas(playerSettings.canvasTheme) }
```

- **6 accent swatches** (`SOULSYNC_ACCENT_SWATCHES` in `SoulSyncTheme.kt`;
  accent / light / neon / on-accent): `emerald` (default) `1DB954` /
  `1ED760` / `22FF6B` / `04140A`; `violet` `A855F7` / `C084FC` / `D8B4FE` /
  `FFFFFF`; `ocean` `38BDF8` / `7DD3FC` / `BAE6FD` / `041019`; `amber`
  `F59E0B` / `FBBF24` / `FDE68A` / `190E02`; `rose` `F43F5E` / `FB7185` /
  `FDA4AF` / `FFFFFF`; `crimson` `E50914` / `F83842` / `FF6B72` / `FFFFFF`.
  An unknown id falls back to the first swatch (emerald).
- **6 canvases** (`SOULSYNC_CANVASES`; each swaps bg, ink, panel,
  panel-solid, panel-2, surface, card, card-raised, bg-secondary,
  bg-raised-2 as a set): `dark` (default), `dim`, `oled`, `nord`,
  `catppuccin`, `forest`. The dark set is the token table in
  docs/design-parity.md (canvas `07070A`, panel `101017`, panel-solid
  `16161E`, panel-2 `131520`, surface `121212`, card `14141C`, card-raised
  `1A1A24`, bg-secondary `1E1E2E`, bg-raised-2 `2A2A2A`, ink `0B0D14`).
- **`PanelGlass` is derived, not a constant**: `panelSolid @ 0.72 alpha`
  (`applyCanvas`: `PanelGlass = c.panelSolid.copy(alpha = 0.72f)`). It
  equals the old hardcoded `rgba(22,22,30,0.72)` only on the dark canvas;
  on any other canvas the glass follows that canvas's panel-solid.
- Text and semantic colors (text-primary `F4F5F7`, text-soft `B3B3B3`,
  text-secondary `9AA0AA`, line, danger/warning/success/info/hi-res) and
  the radii (6/10/14/18/24) do **not** vary by theme.

**Roku rule:** every screen must render through the *effective* theme —
the profile's `accent_color` × `canvas_theme` resolved through the tables
above — never through hardcoded default tokens. A profile using any
non-default theme renders wrong colors on a client that hardcodes the
defaults. There is still no server *theme endpoint* and no per-server
branding payload beyond the server name; the theme choice itself travels
inside the profile settings object (§2.1).

---

## 3. The shared Home layout

### 3.1 Where it lives and its exact shape

Server-side, via three calls (`PlayerApiClient.kt`):

- `GET /api/player/home-layout?device={device}` (#3) →
  `HomeLayoutResponse{layout, catalog, scope}` — the response carries
  **`scope`, never `shared`** (see §3.2)
- `PUT /api/player/home-layout` (#4), body
  `HomeLayoutPutRequest{layout, device, from_device}` (§3.2)
- `DELETE /api/player/home-layout?device={device}` (#5) — reset; the
  `device` param is optional and its absence means something (§3.2)

`HomeLayout` (`PlayerModels.kt`): `{version: Int = 1, billboard: Boolean =
true, rows: [LayoutRow{id, style, on}]}` where `style ∈ standard | large |
wide | ranked`. Client decode defaults (`HomeLayout.defaultRows()`, used
when the server returns nothing usable) are 15 rows, mirroring the
server's own default row for row: `continue` (wide), `recent-movies`,
`new-episodes` (wide), `recent-music`, `youtube` (wide), `live-guide`
(wide), `premieres` (wide), `discovery-playlists`, `top-movies` (ranked),
`top-shows` (ranked), `collections`, `because`, `seasonal`, `audiobooks`,
`podcasts` — all `on = true`, billboard on.

The response's `catalog` (`LayoutCatalog{version, rows: [RowDef{id, label,
hint, styles[], style, on}]}`) is the **server-owned menu of rows that
exist**. The layout only orders/toggles/styles catalog rows (plus custom
genre rows, §3.3). A row id the catalog doesn't define has no label or
allowed-style list — Roku must render from the catalog, not from a
hardcoded row list. The catalog is **not** the frozen list the first
version of this doc described: the server catalog is now 19 fixed rows
plus dynamic rows — per-library rows (`lib-recent:*`, `lib-continue:*`),
`home-memories`, and per-collection rows (`collection:*`) — with
`live-guide`, `premieres`, `discovery-playlists`, `collections`, and
`seasonal` default-on and `genre-picks`/`top-rated` flipped to
default-off. And the **`watchlist` row no longer exists**: it was removed
from the catalog, the server's `normalize()` drops it from returned
layouts, and `clean()` *refuses* a PUT that contains it
(`LayoutError: not a row: 'watchlist'`). A client whose fallback rows
still carry `watchlist` can never save successfully — the shipped Roku
`homelogic.brs` fallback had exactly this defect (audit A4).

### 3.2 The screen id, shared vs per-device — the exact mechanism

This is the part Boulder called out. The mechanism is the **screen id**
(commit `fe9e07c` on Android main; the old `"phone"`-key description in
the first version of this doc no longer exists anywhere in the client):

- **Each install makes its own id once and keeps it.**
  `PlayerDevicePrefs.layoutDeviceId(context, isTv)`: `"android-tv-"` or
  `"android-phone-"` + the first 12 hex chars of a dash-stripped UUID,
  persisted in the device prefs file (`layout_device_id`), reused for
  Home, every page layout (§3.5), and the downloads ledger's `device_id`
  (§4.9). The id satisfies the server's rule `^[A-Za-z0-9_-]{8,64}$`
  (`home_layout.device()` refuses anything else). Roku's settled
  equivalent: `"roku-"` + a kept random suffix, stored with the pairing
  record (PARITY.md, Dec 10, 2026).
- **Legacy migration, once, lazily.** Every Android install used to send
  the one constant `"android-phone"` (`PHONE_LAYOUT_DEVICE`), so "this
  screen only" really meant "every Android device of the profile". On the
  first Home load under the new id (`layoutForThisScreen()` in
  `HomeScreen.kt`, gated by a one-time `takeLegacyLayoutCheck` pref): if
  this screen's fetch comes back with `scope != "device"` (it has no
  layout of its own), the client fetches the legacy `"android-phone"`
  layout; if *that* has `scope == "device"`, it saves it under the new
  own id and uses it. Nobody's arrangement is lost by the id changing.
- **Fetch resolution** (server `home_layout.get()`): this screen's own
  row → the shared `"*"` row → the built-in default. The response's
  `scope` says which one came back: `"device"` (own), `"all"` (shared),
  or `null` (default). `HomeLayoutResponse.shared` is a **derived
  property** on the client — `scope != "device"` — not a wire field.
  Roku reads `scope` and derives the same way.
- **Save:** `PUT {layout, device, from_device}`. Per-device save:
  `device = <own id>`, no `from_device`. Shared save: `device = "*"` and
  `from_device = <own id>` — the `from_device` side effect deletes this
  screen's own layout row server-side, so the screen that just published
  a shared layout stops shadowing it with its private one. On success the
  client **replaces its local layout with the server's cleaned layout**
  from the response (the server normalizes: unknown rows out, a style a
  row can't take back to its default). On failure the client **refetches
  and reverts** to what the server holds. Optimistic-until-answered, but
  no longer "silent, result never read" — the first version of this doc
  described the alpha behavior.
- **Reset:** `DELETE /api/player/home-layout?device=<own id>` deletes
  this screen's own row (the screen follows the shared layout again). If
  the screen is *already* on the shared layout, reset sends **no device
  param at all** — the server then resets the whole profile (every
  screen back to the default). The client picks between the two from its
  current `shared` state (`resetHomeLayout(device = if (layoutShared)
  null else layoutDevice)`), then refetches and applies the result.
- The editor exposes the shared/per-device choice as a switch titled
  "Shared layout across devices" with the copy **"Use the same rows on
  every screen of this profile"** (`HomeEditorSheet.kt`). Its other
  controls: billboard on/off, per-row on/off, per-row style (only the
  styles the catalog allows for that row), reorder up/down, add genre /
  library rows, remove rows, reset. All edits are draft-local until Save;
  Save PUTs the whole layout (last writer wins, §6).

### 3.3 Custom genre rows

The editor can add rows with ids `genre:movie:<Genre>` /
`genre:show:<Genre>` (`HomeEditorSheet.kt`; chips are built from the
library's distinct genres, movies then shows). Current behavior: **both**
movie and show genres are addable, there is **no cap**, a new genre row
is **inserted at the top** of the draft, and genre rows (and library
rows) carry a remove control. They are ordinary layout rows — the
*content* is filtered client-side from the video catalog (#2) by genre.
Roku must support these ids in the layout and in `labelForRowId`-style
labeling ("<Genre> Movies" / "<Genre> Shows"). (Whether the TV Home
*renderer* draws genre rows is a separate question — it does not; see
the Home page study.)

### 3.4 When it changes on another client

There is **no push and no version check**. Home fetches the layout as
part of its load (the primary trio, see the Home page study) and applies
it only if `layout.rows` is non-empty; while Home stays on screen it
**revalidates every 60 s** (`loadHomeData(revalidate = true)`), which is
also how newly added episodes and movies land. Consequences Roku must
reproduce:

- A layout change made on the web or another device appears at the next
  Home load or the next 60 s revalidate — not instantly, and never
  mid-interaction.
- The local edit flow is optimistic with a server-truth ending: the
  draft applies immediately, then a successful save replaces it with the
  server's cleaned layout and a failed save refetches and reverts
  (§3.2). A failed save is not surfaced as an error to the user, but the
  unsaved layout does **not** stay on screen.
- The layout is **not profile-switched separately** — it is fetched with
  the device token, so it follows the token's profile binding like
  everything else (§1). Server-side it is stored per (profile × device
  key): the table's primary key is `(profile_id, device_id)`
  (`home_layout.py`), which settles the old §7 question — the
  client-visible contract in §3.2 is the whole story.

### 3.5 Page layouts — the same contract, one per browse page

Home is not the only layout. The browse pages carry their own row
layouts under the identical mechanism (`PlayerApiClient.kt`, server
`core/player/page_layout.py`):

- `GET /api/player/page-layout/{page}?device={device}`
- `PUT /api/player/page-layout/{page}`, body `{layout, device,
  from_device}` — same shared-save side effect as §3.2
- `DELETE /api/player/page-layout/{page}?device={device}` — same reset
  semantics (no param = the page's default on every screen)

`{page}` is `"movies"`, `"tv"`, `"music"`, `"youtube"`, or one library's
`"<page>:lib:<id>"`. The response is the same `HomeLayoutResponse`
(`{layout, catalog, scope}`), the screen id is the same per-install id
(§3.2), and the editor is the same sheet reused (`PageRows.kt` opens
`HomeEditorSheet` for the page). Every Roku browse screen that has rows
must fetch/save/reset its page layout exactly this way — a browse page
with hardcoded rows is the same class of defect as a hardcoded Home.

---

## 4. Cross-device state

All of the following are **server-stored under the token's profile** unless
said otherwise. "Sync" below means: there is no socket anywhere in this
system — **the Android app contains no WebSocket code at all** (inventory
§3.11). Everything is fetch-on-load or HTTP polling at the intervals given.

### 4.1 Playback progress & Continue Watching

- Write: `PUT /api/player/progress` (#10), body
  `PlaybackProgressRequest{item_type, item_id, position_seconds,
  duration_seconds?, finished, meta?}`. `meta` is a `ProgressMeta` built
  by the *client* — the server stores and returns it verbatim in Continue
  Watching rows, so a Roku client that sends a thinner meta degrades
  every other client's Continue rail. **The exact writer**
  (`PlaybackCoordinator.buildProgressMeta`, the only progress-save
  writer) sets:
  - `title` / `subtitle` — only if non-blank;
  - `artwork` and `backdrop` — **the same value**: the item's artwork URL
    relativized against the active base URL (`toRelativeArtwork`);
  - `href` — via `PlayerLinks.progressHref(itemType, itemId, parentId)`;
  - `parent_id` — **only for YouTube** (the channel id):
    `PlayerLinks.progressParentId` returns the parent id when
    `itemType == "youtube"` and null for everything else;
  - `parent_title` — **written by no call site, ever**;
  - `start_at` — a model field that exists on `ProgressMeta`; progress
    saves never set it.
  Roku must reproduce this writer field-for-field, including the
  YouTube-only `parent_id` — not "fix" it (the Home study §3.4 has the
  full account).
- Read: `GET /api/player/continue?limit={n}` (#1) — the client's
  `fetchContinue` **default limit is now 50** → `ProgressRow{item_type,
  item_id, position_seconds, duration_seconds?, finished, meta,
  updated_at}`. Fetched when Home loads; the client renders rows as
  returned (no client-side filtering of `finished` in `fetchContinue`).
  A per-item read also exists: `GET /api/player/progress?item_type=&
  item_id=` → `(position_seconds, finished)` or nothing
  (`fetchProgress`) — the resume read for a single item.
- Resume: screens construct playback with `resumePositionMs =
  positionSeconds × 1000` from the progress row or the per-item read.
  The video overlay seeks to it after prepare; transcode starts pass it
  as the `t` parameter (#9).
- When progress is written (Android behavior, `PlaybackCoordinator.kt` +
  `VideoPlayerOverlay.kt`):
  - **Video:** not only on close. The overlay's HUD loop saves **every
    30 s while playing and once on each pause** (`saveVideoProgress`,
    only when position > 10 s, never for trailers or Live Guide items),
    because a crash, power cut, or kill used to lose everything since
    play. On player close, `closeVideo()` saves once with the final
    position and `finished = duration > 0 && position ≥ 92% of
    duration`, marks watched at the same threshold (§4.2), then
    `DELETE /api/player/presence` (#13).
  - **Podcasts & audiobooks (audio):** `syncAudioProgress()` throttles
    saves to **every 15 s while playing, plus once on pause** (it was
    every 1 s, paused or not), for item types `podcast_episode` /
    `audiobook` only, and it **does** send `finished` — at **≥ 95%** of
    duration.
  - **Live Guide playback** never saves Continue Watching progress; for
    movies it only marks watched at ≥ 92% (§4.2).
  - **Music tracks:** the coordinator does **not** save track progress;
    `MusicApiClient.reportProgress` (#10 variant) has no production call
    site in the app module (only a unit test). ⚠ Treat "tracks report
    progress like podcasts" as NOT ESTABLISHED (§7).
  - **Offline queue:** saves go through `saveOrQueue` — a failed
    progress/watched save for a local file is recorded
    (`OfflineSync.noteLocal` / `queueEvent`) and **replayed on
    reconnect**. "Last PUT wins" is therefore "last PUT wins, and a
    queued PUT may arrive later" (§6).
- Remove: long-press/context-menu "remove from Continue Watching" →
  `DELETE /api/player/progress?item_type=&item_id=` (#11).
- Conflict behavior: plain overwrite per `(item_type, item_id)` — the
  most recent PUT wins; `updated_at` orders the rail. Two devices playing
  the same item race by last write. There is no merge and no locking.

### 4.2 Watched flags

- **The mark-watched endpoints exist and are used heavily** (the first
  version of this doc said they didn't — that was the alpha):
  - `POST /api/player/watched` (`markWatched`) — body `{item_type,
    item_id, watched, item_ids?}`; sets or clears watched for one item,
    or a batch via `item_ids`.
  - `GET /api/player/watched?item_type=` (`fetchWatchedIds`) — returns
    `{ids: […]}`: the profile's watched id set for a type. The video
    catalog also carries a watched set (`catalog.watched.episodes`,
    consumed by the TV Home episode cards).
- Who writes watched (all in the current client):
  - **Episode toggles** on detail screens (mark/unmark an episode, or a
    batch of them).
  - **Close-save:** `closeVideo()` marks watched when playback reached
    the 92% threshold, for `movie` / `episode` / `youtube` / `home`
    item types, alongside the finished progress save (§4.1).
  - **Mid-play:** the video overlay marks watched **once per item** the
    moment playback crosses 92% (`marksWatchedMidPlay` in
    `VideoPlayerOverlay.kt`) — the flag lands before the player closes,
    not after.
  - **Live Guide movies** at ≥ 92% (Guide playback writes no progress,
    §4.1, but does write watched).
  - **Removing a Continue Watching card** marks it watched when the user
    picks the watched variant (`dropContinue(item, watched)`).
  - Offline, a watched mark for a local file is queued and replayed
    (§4.1 offline queue).
- Reads still arrive computed inside detail responses too:
  `MovieDetail.watched?`, `DetailEpisode.watched?` (#26/#27) — episode
  rows render a watched treatment; "up next" picks the first episode
  with `owned && watched != true`. Roku rule: never invent a local
  watched state; render the server's flag, and write it the same way
  Android does — through `POST /api/player/watched` at the same moments.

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
  duration?, playing, live = false, channel?, meta, buffering}`. The
  type name is now accurate: **presence is a heartbeat**, not
  event-only (the first version of this doc described the alpha's
  event-only model):
  - **Video: every 8 s** from the player overlay's HUD loop
    (`VideoPlayerOverlay.kt`, `lastPresenceBeatMs >= 8_000L`), on top of
    event reports.
  - **Audio: every 10 s** from `PlaybackCoordinator.syncAudioProgress`
    (`lastAudioPresenceBeatMs >= 10_000L`), on top of event reports
    (play start, pause, resume, track change via `reportPresence()`).
  - `session` is the process-lifetime id (§2.2) — the same id across
    client rebuilds, so a profile switch or network change does not
    strand the old session.
  - `buffering` carries the client's stall signal
    (`StallSignal.consume()` in `sendPresence`).
  - `meta` is a presence-shaped `ProgressMeta{title, subtitle, artwork,
    backdrop}` (artwork = backdrop, not relativized here).
  - Stop/exit sends `DELETE /api/player/presence?session=…` (#13).
  - **Expiry is server-side and short**: the server's `presence.py`
    forgets a session shortly after its last heartbeat. A client that
    only reports on events (the alpha model) vanishes from Watching Now
    between events — Roku must heartbeat at the intervals above.
  - **`share_activity` is enforced at ingest**: presence from a profile
    with `share_activity = false` is *dropped by the server*, not merely
    labeled (§7 item 4, resolved). The client still sends; the server
    decides.
  - **Server orders ride the response.** The presence POST's answer can
    carry an admin's order for this screen (`ServerOrder{stop, header,
    text}` — stop the stream with the admin's words, or show a message
    without stopping; sent from the server's Activity page). The client
    parses every presence response and posts orders to `ServerOrders`
    for the app to act on. Roku must parse the presence response too —
    ignoring it drops an admin feature on the floor.
- Read: `GET /api/player/presence` (#69) → `PresenceResponse{sessions:
  [WatchingSession], sharing}`. Session rows carry `profile_id`, profile
  name/avatar, `you` (bool — this device's own profile), item, `playing /
  paused`, `live`, optional guide `channel{id,name,number}`, and position
  under both spellings (`position`/`position_seconds`,
  `duration`/`duration_seconds`; client resolves position-then-seconds).
- Poll intervals (measured in the screens):
  - Watching Now screen: fetch presence + `GET
    /api/player/presence/together` (#70) together, then **every 8 s**
    (`WatchPartyAndWatchingScreen.kt`, `delay(8_000L)`).
  - The shell fetches presence **once** at start for the sidebar
    "Watching now" badge count (`sessions.count { !it.you }`,
    `PlayerShell.kt`). It is not re-polled in the shell.
  - Party polls are in §4.5.
- `sharing` (see §2.1): the response tells the *viewing* client whether
  the active profile's own activity is being shared; when false the
  Watching Now screen shows the explanatory banner quoted in §2.1.
- "Watch together" (#70) is fully derived server-side from everyone's
  progress/presence (`TogetherTitle{mine, others, …}`) — clients only
  render it. Joining someone plays their item at their `position`.

### 4.5 Watch parties

- Fully server-stored: `GET/POST /api/player/parties`, `GET
  /api/player/parties/{id}`, `…/join`, `…/state`, `…/chat`, `DELETE`
  (#71–#77). `WatchParty` carries `status`
  (`scheduled|lobby|playing|paused|ended`), `host_profile_id`, `is_host`,
  `is_member`, `can_control`, `live_position`, `lobby_track{…,
  live_position}`, members with `ready`, and `messages[]`.
- Sync is polling only: **2.0 s** in the TV party room
  (`TvPartyRoom.kt`), **2.2 s** in the phone room screen
  (`WatchPartyAndWatchingScreen.kt` `refreshRoom` loop — backing off
  to **2.8 s** while the server rate-limits it), **1.8 s** in the
  video overlay for party state/chat/reactions
  (`VideoPlayerOverlay.kt`). Playback control goes through `POST
  …/state {action?, position?, shuffle_lobby_music?}`; clients follow
  `live_position` from the polled party object. There is no push channel
  to replicate.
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
downloads (`POST /api/player/downloads`, #94) and removals (#95). The
`device_id` Android sends is **the per-install layout screen id** (§3.2):
`OfflineDownloads.deviceId()` returns `PlayerDevicePrefs.layoutDeviceId(
context, isTv = false)` — the literal `"android"` in the API client's
default parameter is an unused-ish fallback, not what the real flow
sends. Roku sends its own `"roku-…"` screen id the same way. The ledger is shared truth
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
  avatar_color, avatar_url, is_admin, needs, active, guest}` has no kids
  flag. (Kids *content* exists as Guide channel filtering, §4.6 — a
  different thing entirely.) The one flag it did gain is `guest` — the
  built-in Guest profile (§1), which is *not* a kids mechanism: it keeps
  nothing, and the shell hides Watchlist / Your Ratings for it.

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
| Progress (#10) | whole row per item | last PUT (a queued offline PUT may arrive later, §4.1) | next Home/detail fetch |
| Watched (POST/GET `/api/player/watched`) | per-item POST (or `item_ids` batch) | last action | next fetch |
| Home layout (#4) | whole layout | last PUT (server-cleaned copy replaces local) | next Home load or 60 s revalidate |
| Page layouts (§3.5) | whole layout per page | last PUT | next page load |
| Player settings (#92) | whole object (server upserts per key) | last PUT | next app start / profile switch |
| Guide favorites (#57) | whole set | last PUT | next Guide load |
| Watchlist (#59/#60) | per-item PUT/DELETE | last action | next fetch |
| Presence (#12) | per-session POST/DELETE, heartbeat 8 s video / 10 s audio | latest heartbeat per session; server forgets shortly after the last one | 8 s poll (Watching Now); one-shot in shell |
| Parties (#71–#77) | server object, action POSTs | server state machine | 2.0 s TV room / 2.2 s phone room / 1.8 s overlay poll while viewing |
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

1. **Home-layout device key for Roku.** ✅ RESOLVED (Boulder, Dec 10,
   2026): Roku generates its own persistent screen id (`"roku-"` + kept
   random suffix), exactly parallel to Android's per-install id — see
   §3.2 and PARITY.md. The alpha's literal `"phone"` key no longer
   exists in the Android client at all.
2. **Home-layout storage scope on the server** — ✅ RESOLVED: per
   (profile × device key); the server table's primary key is
   `(profile_id, device_id)` (§3.4).
3. **`autoplay_next` and `still_watching_after` consumers** — ✅
   RESOLVED: both have real consumers in the current Android app (the
   alpha had none). Roku Settings must round-trip them regardless
   (§2.1), and the Roku player must honor them the way the current
   clients do when its playback screens are built.
4. **`share_activity` mechanics** — ✅ RESOLVED: the server **drops**
   presence from a `share_activity = false` profile at ingest (§4.4);
   the client sends regardless, and `sharing` is reported back.
5. **Presence expiry** — ✅ RESOLVED: presence is a heartbeat (8 s
   video / 10 s audio, §4.4) and the server forgets a session shortly
   after its last heartbeat. A crashed client's session does not linger.
6. **Music-track progress** — no production call site saves progress for
   `item_type = "track"` in the app module reviewed. Whether tracks reach
   Continue Watching via another path (playback service internals, web,
   server inference) is unverified.
7. **`watched` derivation** — ✅ RESOLVED: watched is written by clients
   through `POST /api/player/watched` at the moments listed in §4.2
   (episode toggles, 92% close-save, mid-play 92% mark, Live Guide
   movies) and read back via `GET /api/player/watched` and the detail
   responses. There is no hidden server derivation to guess.
8. **Notes visibility across profiles** — endpoints are token-scoped;
   cross-profile read/write visibility is server policy.
9. **Guide lineup & saved-channel editing** — no write endpoints exist in
   the Android client for lineup or channel specs. Where they are edited
   (presumably web /player) and with what payloads is outside this code.
10. **Guide reminders** — ✅ RESOLVED: they are not a product feature.
    No reminder code, storage, or endpoint exists anywhere in the
    Android app or API clients (full-text search for "reminder" across
    `app/` and `core/` is empty), and Boulder confirmed Dec 10, 2026
    that "we don't have guide reminders." Removed from scope in
    PARITY.md. (One audit pass saw `/api/player/guide/reminders` routes
    in a stale server clone; not re-verified against current dev, and
    moot — no client uses them and the feature isn't planned.)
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
