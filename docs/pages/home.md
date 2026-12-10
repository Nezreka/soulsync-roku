# Page study — Home (TV)

**Status: binding for the Roku Home build.** This is the **TV** Home
study. Written from the current Android app on main `dece11d` (0.8.4):
`TvSpotlightHome.kt`, `HomeScreen.kt`, `HomeEditorSheet.kt`,
`PlayerShell.kt`, `PlaybackCoordinator.kt`, `PlayerApiClient.kt`,
`PlayerModels.kt`, `PlayerDevicePrefs.kt` in
`~/workspace/soulsync-mobile-app`, and the server contract
(`core/player/home_layout.py`, `core/player/page_layout.py`,
`api/player.py` on SoulSync dev). Cross-cutting rules in
[../how-it-works.md](../how-it-works.md) apply throughout and are not
restated except where Home is the screen that lives them. Design rules
in [../design-parity.md](../design-parity.md).

**Corrected Dec 10, 2026.** The first version of this study described
the *phone* Home, studied from a stale alpha checkout: a rotating
billboard hero, seven parallel calls behind one spinner, a Customize
footer. **None of that reaches a TV screen.** `HomeScreen.kt` branches
on `LocalIsTv` and returns `TvSpotlightHome` — a different screen,
documented below. The phone Home survives only as the short §10 note.
Where the two versions disagree, this one is right (stale-base audit,
`~/workspace/soulsync-roku-work/stale-base-audit.md`).

Settled decisions baked in (Boulder, Dec 10, 2026 — do not re-litigate):

- **Roku's home-layout screen id is self-generated and persistent:**
  `"roku-" + <random suffix>`, generated once and stored with the pairing
  record (the registry vault record), reused for every layout fetch /
  save / reset for the life of the pairing. This is the server contract's
  own model ("a screen is a device id the player makes once and keeps",
  `home_layout.py`) and it parallels what Android does now (§5.2).
- **`"*"` is the shared layout** (`home_layout.ALL`). A profile's screens
  each may have their own layout row; a screen without its own uses the
  shared one (`home_layout.get()` resolution order: this device's row →
  the `"*"` row → the built-in default).
- **Android's current keys are per-install ids, not quirks.**
  `PlayerDevicePrefs.layoutDeviceId` mints `"android-tv-"` /
  `"android-phone-"` + 12 hex chars once per install (§5.2). The old
  shared constant `"android-phone"` survives only as the legacy key the
  one-time migration reads. Roku copies the model with its own prefix.
- **Guide reminders do not exist.** No reminder code, storage, or
  endpoint exists in the Android app, and Boulder confirmed it. Nothing
  in this study or the Home build may reference them.

---

## 1. What Home loads, in what order

### 1.1 Shell start sequence (before Home's own load)

`PlayerShell.kt` builds the world Home lives in:

1. **Pinned client + API client.** `CertPinningOkHttp.createPinnedClient`
   from the vault record (cert fingerprint + device token), then
   `PlayerApiClient(baseUrl = activeBaseUrl, …)` where `activeBaseUrl`
   starts as the vault's `last_working_base_url`. The client is
   `remember(activeBaseUrl, pinnedClient, profileEpoch)` — a new base
   URL or a profile switch builds a **new client instance** (but *not* a
   new presence session id: that is process-lifetime, how-it-works
   §2.2).
2. **"Who's watching?" gate.** Once per launch, unless the per-device
   auto-sign-in pref names the current profile, the picker stands in
   front of the whole shell (how-it-works §1). Home does not compose
   behind it.
3. **Candidate refresh + race (concurrent effects).** `GET
   /api/devices/me` refreshes the candidate address list and persists
   changes to the vault; if more than one candidate exists,
   `CandidateAddressRacer.selectBestBaseUrl` re-races and, on a
   different winner, swaps `activeBaseUrl` (→ new client) and persists
   `last_working_base_url`. A network change bumps `networkEpoch` and
   re-races.
4. **Settings + theme + sidebar state.** `fetchSettings()` →
   `playerSettings`, published via `LocalPlayerSettings`; the envelope's
   `ServerPrefs` fills the server name and server-wide sidebar defaults;
   the profile's `accent_color` / `canvas_theme` are applied to the
   theme (how-it-works §2.4); `sidebar_order` / `sidebar_hidden` drive
   the sidebar's WATCH/LISTEN sections. Settings do **not** gate Home's
   render: Home can appear before they arrive, and cards re-render when
   the settings object lands.
5. **Admin flag + avatar + presence badge.** `fetchMyDownloads()` →
   `isAdminUser` (sidebar's Users & Downloads vs Downloads);
   `fetchActiveDeviceProfile()` → avatar + `isGuest`; one
   `fetchPresence()` → the sidebar "Watching now" badge count
   (`sessions.count { !it.you }`), fetched **once**, never re-polled in
   the shell.
6. **Home mounts.** The back stack starts at `PlayerDestination.Home`;
   content renders inside `key(profileEpoch) { … }`.

Roku translation: the shell sequence is the MainScene sequence — vault →
gate → address refresh/race → API client → settings/theme → the
one-shot badge/avatar fetches in parallel with Home's own load.

### 1.2 Home's own load — progressive, cached, gated on a trio

`HomeScreen.loadHomeData()` (shared by phone and TV up to the render
branch). There is **no** "seven parallel calls, one spinner" model
anymore:

- **Instant paint first.** On a cold start, Home reads the on-disk
  snapshot (`HomeDiskSnapshot`, written after every changed-catalog
  load: continue items, catalog, collections, layout, albums) and
  paints from it in <20 ms while the live load runs. On a warm return,
  `HomeWarmCache` (in-memory, per base URL) does the same. `isLoading`
  starts false on either hit.
- **Fast path.** If the cached catalog is fresh (< 120 s) and this is
  not a refresh/revalidate, the load is **Continue Watching only**
  (`fetchContinue()`), then done.
- **Primary trio gates the screen.** Otherwise three calls fire in
  parallel and gate: `fetchContinue()`, `fetchVideoCatalog()`, and the
  layout fetch (`layoutForThisScreen()`, §5.2 — includes the one-time
  legacy migration). `isLoading` clears when the trio settles. The
  catalog is additionally cached 5 min per client instance
  (`PlayerApiClient.cachedVideoCatalog`).
- **Secondary batch lands progressively.** Watchlist, recent albums
  (`fetchRecentAlbums(limit = 50)`), collections, podcast subscriptions,
  audiobooks — each in its own job, each row appearing the moment its
  own answer lands (no waiting for the slowest). Discover playlists
  stream in a separate launch. The whole batch is **skipped if it is
  < 180 s old** (`secondaryFetchedAtMs`). Guide favorites + saved
  channels are also warmed silently in the background so the Guide
  opens complete.
- **Failure is silent and per-call.** Results apply only on
  `MusicApiResult.Success`; a failed call leaves its state empty and
  its shelves simply never appear (§7). The one exception: **401 →
  unpair is checked on the catalog result** in the cold path — a
  `DeviceRevoked` from `fetchVideoCatalog` calls `onDeviceRevoked()`
  and the app leaves the shell (and per how-it-works §1, only a
  revocation-marked 401 is a `DeviceRevoked` at all). The
  continue-only fast path checks its own result the same way. Other
  calls' failures, including the layout's, never unpair.
- **Layout applies only if non-empty** — and the response's `catalog`
  replaces the editor's catalog when *its* rows are non-empty. The
  shared flag comes from the derived `shared` (`scope != "device"`,
  how-it-works §3.2).

### 1.3 Reload triggers

- **Pull-to-refresh exists**: Home is wrapped in a `PullToRefreshBox`;
  a pull runs `loadHomeData(forceRefresh = true)`.
- **60 s revalidate**: while Home is on screen, a loop calls
  `loadHomeData(revalidate = true)` every 60 s ("newly added episodes &
  movies land ASAP"). Revalidation that finds the same catalog object
  changes nothing (no recomposition storm, no disk rewrite).
- **Remounts**: returning from a detail/player destination, an
  API-client rebuild (base-URL change after a race), or a profile
  switch (§1.4) all rerun the load — subject to the warm cache, the
  disk snapshot, and the freshness windows above, so a return is
  normally instant.
- Nothing else polls. A layout changed on the web appears at the next
  load or the next 60 s revalidate (how-it-works §3.4).

### 1.4 Profile switch

Per how-it-works §1: `POST /api/devices/me/switch-profile` (or the
"Who's watching?" pick), the record's profile is updated, the reset
list is forgotten (`HomeWarmCache.forgetProfile()` — continue, catalog,
watchlist, layout, TV shelves, memories, music caches — plus guide,
social, share-inbox, ratings, and the disk snapshot), `profileEpoch`
bumps, and the shell navigates to Home with the root cleared. **Home
performs its full load from scratch under the new profile.** No Home
state survives — except the focus anchor is keyed per screen, not per
profile, so §4.3's memory is about *navigation*, not profiles. Roku: a
profile switch is a full Home teardown and reload, landing on Home.

---

## 2. The spotlight stage (the TV "hero")

TV Home has **no billboard**: no slide rotation, no auto-advance timer,
no preview video, no dots. (The phone billboard and its
`HeroVideoBackdrop` are phone-path code; the hero video is dead code
even there — `allowHeroVideo = false` in `HomeScreen.kt`. Roku builds
none of it.)

Instead, the top ~45 % of the screen is a **pinned spotlight stage**
that shows the card focus currently rests on:

- **Backdrop.** The focused card's backdrop (or poster), full-bleed,
  anchored top-right at 76 % width × 68 % height, requested at 720p
  ("what it looks like faded under the feathering"), crossfaded
  (380 ms in / 260 ms out) when the settled focus changes. Two
  feathering gradients blend it into the canvas on the left and bottom.
- **Ambient color.** The whole screen's background is a color extracted
  from the focused card's artwork (sampled at 48 px,
  `extractCinemaAmbientColor`), animated over 520 ms when it changes.
  The stage, gradients, and shelves all sit on this living canvas —
  not on the flat theme canvas. (With no card focused yet, the default
  card — first card of the first shelf — drives it.)
- **Metadata column.** Bottom-start, 56 % of the width: the TMDB
  wordmark logo (66 dp tall) when one is known, else the title (26 sp
  ExtraBold, ≤ 2 lines); subtitle (15 sp SemiBold); a meta line —
  chips joined by " · " (year · runtime · genres), the ★ rating in
  warning amber, and the content rating as a small outlined pill;
  overview (13 sp, ≤ 2 lines); cast line (12 sp, 56 % white). The block
  crossfades on settled-focus change (220 ms in / 140 ms out).
- **Enrichment is lazy and debounced.** When focus settles on a card
  (220 ms debounce), the client fetches its detail (movie/show) for
  overview + top-4 cast, and its TMDB logo if not already known;
  results are cached per card. Logos for the **top 3 shelves** are
  batch-prefetched (≤ 30 keys, `fetchLogos`) so the fold opens
  complete.
- **HUD, top-right.** A floating row: the mini music player when audio
  is playing, the **notification bell** with its unread count (→
  Notifications destination), and a **clock pill** (black 34 %, 13 sp
  SemiBold). Up from the top shelf goes to the bell, never the sidebar
  (§4.2).

The stage shows **no action buttons**. Play/Details/watchlist actions
live on the detail screens and the card context menu (§4.4) — a
focused card's OK simply opens it (§3.3).

---

## 3. The shelves

### 3.1 How shelves are built

`TvSpotlightHome` builds its shelf list from the applied layout's
**on** rows, in layout order, one branch per row id; a branch also
requires its data to be non-empty. An off row, a row with no TV
branch, or an empty branch produces **nothing** — no placeholder, no
header. Two always-on rows are not layout rows at all: **Sent to You**
(shares sent to this profile) is pinned **first**, and **Reviewed on
Server** ("what people here said lately") is pinned **last**; each
renders only when it has content.

Card styles (`TvCardStyle`, tile sizes in §8): POSTER (2:3), WIDESCREEN
(16:9), SQUARE (1:1). Shelf titles are hardcoded in the TV branches —
they do not always match the server catalog labels (the catalog's
labels/hints serve the editor, §5.3).

### 3.2 Shelf-by-shelf

| Row id | Shelf title (exact) | Source | Limit | Style | Notes |
|---|---|---|---|---|---|
| *(pinned first)* | Sent to You | shares inbox (social) | — | — | Not a layout row; opens `ShareDetail` |
| `lib:<id>` Memories | `On this day` (+ today's date as subtitle) | Home Videos "memories" (`HomeVideosApiClient`) | all returned | WIDESCREEN | Per-library row; plays the clip |
| `lib-continue:<id>` | the library's own title | Continue items filtered to the library | 50 | POSTER | Per-library row |
| `lib-recent:<id>` | the library's own title | that library's movies/shows by `addedAt` | 50 | POSTER | Per-library row |
| `continue` | `Continue Watching` | `GET /api/player/continue` (§1.2) | 50 | POSTER | Cards per §3.4 |
| `recent-movies` | `Recently Added in Movies` | catalog movies by `addedAt` desc, one card per title across libraries | 50 | POSTER | 4K badge where a 4K copy exists |
| `recent-shows` | `Recently Added in TV Shows` | catalog shows by `addedAt` desc | 50 | POSTER | 4K badge likewise |
| `new-episodes` | `Recently Added Episodes` | `catalog.recentEpisodes`, **grouped one card per show** (`RecentEpisodeGroups`) | one per show | POSTER | §3.3 |
| `live-guide` | `On Live TV Right Now` | Guide highlights (now-playing channels) | 16 | WIDESCREEN | Card carries a LIVE chip + progress; OK tunes the channel |
| `collection:<id>` | the collection's server title | that collection's members, in collection order | 50 + a "see all" card | POSTER | Only at/above the server's minimum shelf size |
| `collections` | `Collections` | studio collections in server order | first 30 + an "all collections" card | POSTER | ★ badge on pinned collections |
| `watchlist` | `Your Watchlist` | `GET /api/player/watchlist` | 50 | POSTER | **No "See all" action on TV** |
| `youtube` | `Recently Added YouTube` | `catalog.youtube` | 50 | WIDESCREEN or POSTER (per `ytWide`) | |
| `recent-music` | `Recently Added Music` | recent albums (§1.2) | 50 | SQUARE | |
| `discovery-playlists` | `SoulSync Discovery Playlists` | discover playlists (§1.2) | 50 | SQUARE | |
| `podcasts` | `Podcasts` | podcast subscriptions | 50 | SQUARE | |
| `seasonal` | (seasonal title, computed) | movies + shows matched to the current season client-side | 50 | POSTER | Client-computed shelf, not a catalog feed |
| `audiobooks` | `Audiobooks` | audiobook library | 50 | SQUARE | |
| *(pinned last)* | Reviewed on Server | recent reviews on this server | — | — | Not a layout row; empty when nobody reviewed anything |

**Rows with NO TV branch** — a layout that turns them on shows nothing
for them on TV, exactly as on Android TV:

- `top-movies`, `top-shows`, `top-rated` — the ranked Top-10 rails are
  a phone/web rendering; TV has no branch. (The layout *styles* still
  round-trip through the editor; the TV renderer ignores these rows.)
- `genre:*` — explicitly skipped in the shelf builder: "Raw genre spam
  rows omitted on Cinema Home."
- `because` — no row branch; instead, up to **2 "Because you watched
  <Title>" shelves are appended after the layout shelves**,
  unconditionally (not gated on the `because` row): seeded from
  Continue Watching items (movie, or episode → its show), matched by
  genre overlap scored `overlap × 2 + same-studio/network × 1.5 +
  rating × 0.25`, ≥ 4 matches required, 18 cards each.
- `genre-picks`, `rediscover` — no TV branch (phone renders both).

**Per-library visibility**: a library row for a library this profile
can't see is skipped (`HomeLibraries.visible`); library shelves are
titled with the library's current name.

### 3.3 New-episodes cards

One card per show, not per episode: the card stands for the show's
newest landed episode, badged `"N new"` when more than one landed
(else `"S<s>·E<e>"`), subtitled `"<N> new episodes · latest S<s> •
E<e>"` (or the single episode's `S<s> • E<e> · <title>`). Artwork is
the season poster when the episode has one, else the show poster;
backdrop is the episode still when present. OK opens the show detail
**at the earliest of the new episodes** — its season, with that
episode highlighted — "to watch in order". A card reads as watched
when the catalog's watched set contains the episode and it has no
progress.

### 3.4 Continue Watching cards on TV

- **Data:** `ProgressRow` as returned (§1.2); progress fraction is
  shown only when > 1 % (`progressFraction.takeIf { it > 0.01f }`),
  drawn as the tile's bottom progress bar over a dark gradient.
- **Resolution is catalog-first, meta-second** (`continueCard`):
  - `movie` → the catalog movie's card; if the movie is gone from the
    catalog, a meta-built card (`meta.title` / `meta.subtitle`,
    artwork via `forItem`) that opens its detail by id.
  - `episode` → parent resolution in this order: `meta.parent_id` →
    the recent-episodes list → the show's own episode lists → title
    matching against `meta.parent_title`, then `meta.subtitle` /
    `meta.title` prefixes. With a show, the card is the show's card
    (episode line as subtitle, season poster preferred) opening
    **EpisodeDetail**; without any parent, it falls back to **direct
    play** with `resumePositionMs = positionSeconds × 1000`.
  - `youtube` → the catalog video when present; the channel's avatar
    stands as the card's cover (a video thumbnail is the backdrop),
    chips are date · runtime · views · quality · "YouTube"; OK plays
    with resume.
  - Other types follow the same pattern (catalog card when known,
    meta card otherwise).
- **Removing a card** is a context-menu action (§4.4): the card leaves
  at once, then the server is told — the watched variant marks it
  watched (`POST /api/player/watched`), the other forgets the progress
  row (`DELETE /api/player/progress`).
- **What Roku must write** when *it* saves progress is the exact
  Android writer — field-for-field in how-it-works §4.1 (title/subtitle
  if non-blank, artwork = backdrop = relativized artwork URL, `href`
  per type, `parent_id` **YouTube-only**, `parent_title` never,
  `start_at` never). Episode cards above read `meta.parent_id` /
  `parent_title` that **other** clients (the web player) wrote; Roku
  writers copy Android exactly and do not "fix" the gap unilaterally.

### 3.5 Profile settings as consumed on Home

TV cards consume `LocalPlayerSettings` (how-it-works §2.1) the same
way phone cards do: rating-shaped badges hidden when
`show_movie_ratings == false`, episode-count badges/subtitles hidden
when `show_tv_episode_count == false`, bare-year subtitles hidden when
`show_year_on_cards == false`, episode badges governed by
`show_episode_badges`, YouTube card titles by `show_youtube_titles`.
And the whole screen renders in the profile's **effective theme**
(`accent_color` × `canvas_theme`, how-it-works §2.4) — with the TV
exception that stage text and the focus ring are literal white in the
code (§4.1), on top of the ambient canvas (§2).

---

## 4. Focus and navigation (TV)

### 4.1 The focus treatment

TV tiles (`TvCinemaPosterTile`) have their own treatment — **not** the
phone's accent ring:

- **Focused tile: scale 1.06×** (190 ms, FastOutSlowIn), a **2.5 dp
  white border**, and a **16 dp black shadow**. Unfocused: 1 dp white
  border at 8 %.
- Shared focusable *art* elsewhere in the TV UI gets the subtler
  **1.028× "cinema lift"** with a white ring (`DpadFocusable.kt`:
  "Subtle, silky 1.028x cinema lift with zero overshoot").
- There is no accent-colored focus ring on TV Home. Roku's TV focus
  treatment is: white ring + the scale values above.

### 4.2 Where focus starts and goes

- **Initial focus is explicit on TV** (unlike the alpha phone code):
  a `FocusRequester` sits on the **restored anchor card** (§4.3), or
  the first card of the first shelf when there is no anchor. The
  vertical list and the anchor shelf's row are initialized scrolled to
  the anchor (`initialFirstVisibleItemIndex`).
- **The spotlight follows settled focus**, not every card passed:
  focus changes are debounced (`rememberSettledFocus`) so fast
  scrolling doesn't thrash the backdrop/enrichment.
- **Up from the top shelf goes to the notification bell** in the HUD
  (`focusProperties { up = bellFocus }` on shelf 0), never sideways
  into the sidebar rail.
- **Sidebar interplay** is the shell's (PlayerShell TV sidebar: Left
  from a row's start opens it; it is a floating drawer over the page,
  not a permanent column). Home itself binds no sidebar keys.

### 4.3 Focus memory — TV Home remembers

**Leaving and returning restores your place.** Every card that takes
focus records it in `TvFocusMemory` under `"home"` (shelf index, card
index, card key, via `.tvReturnTarget("home", …)`). When Home
recomposes, the saved anchor — validated against the current shelves —
becomes the initial focus target and the scroll position (§4.2).
Back from a detail screen lands on the card you left. This is
deliberate TV behavior and the opposite of the alpha phone behavior
the first study described; Roku reproduces the TV rule. (The data
underneath still reloads per §1.3; the *anchor* is what is restored.)

### 4.4 Keys

- **OK / select** opens the focused card (destinations per §3; live
  cards tune the channel; memories play the clip).
- **Long-press** on a card opens the shared context menu
  (`MediaContextMenu`): Play now, Add to / Remove from Watchlist,
  Remove from Continue Watching (watched / forget variants, §3.4),
  Open Details, Request (unowned) — contents are item-dependent. Roku
  has no long-press on the standard remote: the build maps this menu
  to the **Options (`*`) key** — the menu contents and effects are
  unchanged. (Mapping mechanism is a build decision; the behavior —
  this menu, on these cards — is not.)
- **Back:** the shell's rules (how-it-works, PlayerShell): at Home
  root on TV, Back opens the sidebar the way Left does; the sidebar's
  Back asks before leaving the app. Back anywhere deeper pops one
  destination — and lands on the remembered anchor (§4.3).
- No other keys (play/pause, FF/rew) are handled at the Home level.

---

## 5. The Home editor

### 5.1 How it is opened — profile sheet only, on TV

On TV there is **no Customize button on Home itself** (no footer, no
strip). The editor is reached from the **profile sheet**: its
"Customize Home" action (`PlayerShell.kt`) sets `openHomeEditor` and
navigates to Home with the root cleared; Home opens the sheet on mount
(`openEditorInitially`). The same sheet also edits every page layout
(how-it-works §3.5) from those pages' own entry points.

**Presentation:** `HomeEditorSheet` is wrapped in `AdaptiveTvSheet` —
on TV that is a **Dialog with a right-anchored panel**: 440 dp wide,
full height, sliding in over a black 56 % scrim, panel-solid fill; the
panel takes focus on open (its first row, after the slide-in). It is
not a bottom sheet on TV. Roku's modal overlay should match this
shape: right-anchored panel, same controls, same order, same copy.

### 5.2 The screen id and the legacy migration (what the editor saves under)

- The editor saves under the install's own id:
  `PlayerDevicePrefs.layoutDeviceId(context, isTv)` — `"android-tv-"` /
  `"android-phone-"` + the first 12 hex chars of a dash-stripped UUID,
  made once, kept in the device prefs, and reused only if it still
  matches the server's 8–64-char rule shape. Roku: `"roku-"` + suffix
  (§ header).
- **One-time lazy migration** (`layoutForThisScreen()`, gated by the
  `layout_legacy_checked` pref, consumed exactly once): if this
  screen's fetch returns `scope != "device"` (no own layout), fetch
  the legacy key `PHONE_LAYOUT_DEVICE = "android-phone"`; if that
  returns `scope == "device"`, save that layout under the new own id
  and use it. Roku has no legacy key of its own — this paragraph is
  Android context for why old profiles' arrangements survive, not a
  Roku behavior.

### 5.3 What it lists and the remote interactions

Draft state is local (`draft: HomeLayout`, `shared: Boolean`, from the
current layout and the derived shared flag). Nothing is sent until
Save (§5.4). Controls, top to bottom:

- **Header row:** title "Customize Home"; **Reset** (outlined,
  RestartAlt icon); **Save** (accent fill, on-accent text, bold).
- **"Shared layout across devices"** switch with subtitle **"Use the
  same rows on every screen of this profile"** — edits whether the
  save targets `"*"` (with `from_device`) or the own id (§5.4).
- **"Hero Billboard"** switch with subtitle **"Auto-rotating spotlight
  at top of Home"** — edits `draft.billboard`. (The sheet is shared
  with the phone; TV Home has no billboard for it to govern. It is
  listed because the sheet shows it; the flag still round-trips.)
- **"Add genre row"** chips: **every** distinct genre of the library,
  movies then shows (`"<Genre> movies"` / `"<Genre> shows"`), excluding
  genres already present as rows — **no cap**. Tapping **inserts the
  row at the top** of the draft (`LayoutRow(id, "standard", on =
  true)`).
- **Add library rows**: catalog rows that parse as library rows plus
  the libraries' offered rows, excluding ones already in the draft and
  ones this profile can't see; also inserted at the top, with the
  catalog/library default style.
- **Row list:** one card per draft row (rows for libraries this
  profile can't see stay saved but are **not shown**), each containing:
  - the row **label** — from the server catalog's `RowDef.label`
    first, else the library's title, else the `labelForRowId`
    fallback (hardcoded map — `continue` → "Continue Watching",
    `watchlist` → "Watchlist", `top-rated` → "Top 10 in Your Library",
    `recent-movies` → "Recently Added Movies", `recent-shows` → "TV
    Shows", `recent-music` → "Recent Music", … — else the id with
    dashes spaced and the first letter uppercased);
  - the catalog **hint** under the label, when there is one;
  - **move up / move down** icon buttons (swap with the neighbor;
    disabled at the ends);
  - an **on/off switch**;
  - a **remove (✕) button** on genre rows and library rows;
  - **style chips only for the styles that row can take** — the
    catalog's per-row `styles` list (falling back to the library's
    style list, then all four only for genre rows / an empty catalog)
    — labeled **"Cards"** (standard), **"Large cards"** (large),
    **"Wide stills"** (wide), **"Top 10"** (ranked); the chip row
    shows only when the row takes more than one style. (The alpha
    editor offered all four styles for every row; the current one
    follows the catalog, so the server's normalize-on-save rarely has
    anything to coerce.)

Remote translation for Roku: up/down *buttons* are the interaction
(they are focusable controls, not D-pad gestures on the row itself);
a row's controls are reached by moving focus into the row card. No
drag-and-drop exists in the Android editor and none is invented.

### 5.4 Save, reset, and the server side

**Save** (`HomeScreen.kt` `onSave`, identical in the TV branch): the
sheet closes and local state updates **immediately** (`homeLayout =
updated; layoutShared = shared`) — Home re-renders from the new layout
at once. Then the PUT lands and **its result is read**:

- **Success:** the local layout is replaced by the **server's cleaned
  layout** from the response ("the server cleans what it stores (a
  style a row can't take goes back): show that").
- **Failure:** the client **refetches and reverts** — "it didn't save:
  back to what the server has, not a layout that only exists here."
  The unsaved layout does not stay on screen. No error is shown.

The wire shape is how-it-works §3.2: shared →
`PUT {layout, device: "*", from_device: <own id>}`; per-device →
`PUT {layout, device: <own id>}`. The editor's shared switch
initializes from the response's derived `shared` (`scope != "device"`)
— the field the server actually sends is `scope` (§1.2).

**Reset** (`onReset`): the sheet closes, then
`resetHomeLayout(device = if (layoutShared) null else layoutDevice)`
fires, and the client refetches and applies the result:

- On a screen **with its own rows**: `DELETE ?device=<own id>` — the
  own row goes, the screen follows the shared layout again.
- On a screen **already on the shared layout**: `DELETE` with **no
  device param** — the server resets the **whole profile** (every
  screen back to the default).

This is established by the current client code — the first study's
"shared-mode reset is unknown" is closed. Dismiss without saving
discards the draft entirely; the server and the rendered Home keep
the pre-edit layout.

---

## 6. States

| State | What Android TV shows (evidence) |
|---|---|
| **Cold loading, nothing cached** | A **cinema skeleton**: canvas background, a 260 dp rounded hero block, then two rail skeletons (a 140×16 dp title bar over three card blocks), 18 dp spacing. No spinner, no copy. Only on a true cold start — warm cache / disk snapshot paint instantly instead (§1.2). |
| **Server unreachable** | Every fetch fails (non-401) → states stay empty → Home renders: the **ambient background, an empty spotlight stage** (no active card), and the **clock/bell HUD**. No shelves, no error message, no retry button, no offline banner. The editor still opens from the profile sheet; its genre chips are empty (no catalog) and its row list is the client default rows. |
| **401 / device revoked** | A revocation-marked 401 on the **catalog** result (cold path) — or on the continue result in the fast path — fires `onDeviceRevoked()` and the app leaves the shell for pairing. Other calls' 401s do not unpair (how-it-works §1). |
| **Empty library** | Identical shape, per-section: each empty source removes its shelves; the stage has no card to spotlight. A library with only music shows the music shelves over the ambient background. There is **no "your library is empty" copy anywhere in TV Home**. |
| **No rows on** | If the applied layout has every row off: ambient background + empty stage + HUD (plus Sent to You / Reviewed on Server if they have content — they are not layout rows). |
| **Layout fetch failed / empty** | Client fallback `HomeLayout()` — the 15 `defaultRows()` of how-it-works §3.1, billboard flag on. This differs from the server's own default only in that it is the client's copy of it. |

Roku reproduces all of these as-is, including the absence of error UI.
Adding a Roku-only "server unreachable" message would be a divergence,
not an improvement, under the parity rule.

---

## 7. Design specifics for the Roku build

Geometry below is the current Android TV code's own numbers
(`TvSpotlightHome.kt`). The Roku scene is authored on the 1920×1080
canvas; the build maps these proportions onto it and the screenshot
pairs in §9 are the arbiter (design-parity verification), not a second
set of invented numbers.

### 7.1 Stage and shelves

- Split: stage **45 %** of height (pinned), shelves **55 %** in a
  vertical lazy list (18 dp between shelves, 36 dp bottom padding).
- Backdrop: top-right, **76 % × 68 %**, feathered by horizontal
  (0 → 0.32 → 0.54 → 0.76 stops) and vertical gradients into the
  ambient color; ambient animates over **520 ms**.
- Stage content: padding start **76 dp**, end 28 dp, top 28 dp;
  metadata column **56 %** wide, bottom-start: logo **66 dp** tall
  (≤ 86 % of the column) or title **26 sp** ExtraBold (line height
  36, −0.6 tracking, ≤ 2 lines) → subtitle **15 sp** SemiBold → meta
  line **12.5 sp** (rating in `FBBF24` Bold; content-rating pill 10 sp
  Bold, 1 dp white-42 % border, radius 4) → overview **13 sp** / 18
  line height, ≤ 2 lines → cast **12 sp** white 56 %.
- HUD: top-right, 18 dp top / 24 dp end; bell 32 dp; clock pill black
  34 %, white-10 % border, 13 sp SemiBold, 12×5 dp padding.
- Shelf header: start **76 dp**, title **14.5 sp** Bold white
  (−0.2 tracking), optional subtitle "· …" 12 sp Medium white 52 %.
- Shelf row: content padding start **78 dp**, end 36 dp, **14 dp**
  between tiles.

### 7.2 Tiles

| Style | Size | Radius | Use |
|---|---|---|---|
| POSTER | 131 × 196 dp (2:3) | 11 dp | posters, continue, collections, seasonal |
| WIDESCREEN | 224 × 126 dp (16:9) | 11 dp | live guide, memories, (YouTube when wide) |
| SQUARE | 148 × 148 dp (1:1) | 11 dp | music, podcasts, audiobooks, discovery playlists |

Tile chrome: panel-2 fill; unfocused 1 dp white-8 % border; focused
2.5 dp white border + 1.06× scale + 16 dp shadow (§4.1). A top-left
badge (episode tag, ★ pin, 4K) sits over the art; a bottom gradient +
progress bar appears when the card has progress or is live; a watched
✓ chip marks watched cards.

### 7.3 Colors / tokens on this screen

The screen renders in the profile's **effective theme**
(how-it-works §2.4): canvas/panel/card values come from the active
canvas set, accents from the active swatch. TV-specific literal
values in the code: stage text is `Color.White` at 100/92/84/78/56/52 %
alphas; the focus border is white; the rating text is `FBBF24`
(warning amber, theme-independent in the code). Shelf titles are
white, not text-primary. The ambient background is artwork-derived
(§2), not a token at all.

---

## 8. Screenshot pairs to capture (design-parity verification)

For each: Android TV app and Roku channel, same server, same profile,
same library state, side by side. **Only pairs the TV app can actually
produce are listed** — the first study's billboard pairs (hero slide 1,
preview playing, billboard off) cannot be captured on TV at all.

1. Home loaded, focus on the first card (spotlight stage + ambient).
2. Focus settled on a second-shelf card (backdrop/ambient/meta all
   following focus).
3. Focus ring + scale on a poster tile, a widescreen tile, and a
   square tile.
4. Continue Watching shelf close-up (progress bars, episode cards).
5. Live Guide shelf ("On Live TV Right Now", LIVE chips).
6. Collections shelf + a per-collection shelf.
7. New Episodes shelf (grouped cards, "N new" badges).
8. Editor open (right-anchored panel: header, switches, first rows).
9. Editor scrolled to the genre chips / a row with style chips.
10. Cold-start skeleton (capture during a true cold start).
11. Empty-library Home (ambient background + HUD only).
12. Return from a detail screen (anchor card refocused, §4.3).

---

## 9. Phone differs (short note)

The phone renders `HomeScreen`'s own path, **not** `TvSpotlightHome`.
Only the differences that matter for not confusing the two:

- **Billboard**: slides built from the catalog (newest 4 movies +
  newest 3 shows, merged, cap 6), auto-advancing every 8 s, with Play
  / Details / watchlist actions and dots. The hero *video* component
  exists but `allowHeroVideo = false` — it never renders, on any
  form factor.
- **Rows**: phone renders the ranked Top-10 branches (`top-movies` /
  `top-rated` / `top-shows`), `genre:*` rows, `because`, `genre-picks`,
  and `rediscover` — the rows TV skips (§3.2).
- **Chrome**: a QuickJumpStrip under the hero and a **Customize Home
  footer button** (the editor's second entry point); the editor is a
  **modal bottom sheet** on phone (`AdaptiveTvSheet`'s non-TV path).
- **Focus**: the shared `dpadFocusable` treatment — 2 dp accent-light
  border, no scale — and **no focus memory**: leaving phone Home and
  returning reloads and starts over.
- **Loading**: the same load model (§1.2), the same skeleton.

The load model, layout contract, editor contents, and save/reset
semantics are shared — §§1, 5 of this study govern both.

---

## 10. Unknowns — flagged, not guessed

1. **Ambient-color extraction equivalence.** The stage's ambient color
   is extracted from artwork by Android code
   (`extractCinemaAmbientColor`, 48 px sample). Whether Roku's image
   tooling can reproduce the *same* color from the same artwork is a
   platform question for the build, not established here — a visibly
   different ambient is a design-parity failure the §8 pairs would
   catch.
2. **`from_device` omitted vs explicit null** on a per-device PUT:
   Android omits the field; whether the server treats an explicit null
   differently is not determinable from client code (audit). Roku
   omits it, like Android.
3. **Server enforcement behind client-hidden gates** touching Home
   (admin rows, per-profile catalog scoping): still ⚠ (how-it-works
   §7 item 12).

Closed since the first version of this study: TV initial focus
(§4.2 — explicit, anchor-based), shared-mode reset semantics
(§5.4 — established by the current client), the `scope`-null editor
switch (derived `shared = scope != "device"`, §5.4), the source of
stored `parent_id` (how-it-works §4.1 — YouTube-only writer, plus the
web player), and the hero-preview question (moot on TV — there is no
hero video, §2).
