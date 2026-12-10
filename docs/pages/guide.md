# Page study — Guide (the Live Guide)

Orientation for the port. The Android code governs; where this study
and the code disagree, the code wins. Base: Android main
`dece11dcae117ae8aa5eea50adb793068583615a` (app 0.8.4).

## Android sources

- `android/app/.../player/GuideScreen.kt` (3,484 lines) —
  `GuideScreen` (line 1966), the whole channel builder
  (`buildDesktopParityChannels`, 817), the deterministic scheduler
  (`scheduleVideoPrograms`, 471; `scheduleMusicBlocks`, 752),
  `GuidePreload` / `GuideWarmCache` (1726 / 1892),
  `GuideGridEntry` (1678), `MakeGuideChannelDialog` (3171), and the
  Home-side helpers that share the build (`loadHomePremieres`,
  1372; `buildHomeLiveGuideHighlights`, 1427;
  `buildAllLiveGuideChannels`, 1565).
- `android/app/.../player/GuideWatchlistWatchingScreens.kt` —
  **no guide screen or guide helper lives here.** Its only guide
  touch is inside `SearchScreen`: it fetches saved channels +
  lineup (`fetchSavedGuideChannels` / `fetchGuideLineup`, lines
  334–349) and calls `buildAllLiveGuideChannels` (364) so Search
  can show live results. Do not look here for grid behaviour.
- `android/app/.../player/PlayerDestination.kt:8` —
  `PlayerDestination.Guide` (a `data object`, no payload).
- `android/core/player/.../PlayerApiClient.kt` — every fetch/write
  named below; `streamUrl` at line 59.
- `android/core/player/.../PlayerModels.kt` — the DTOs below;
  `VideoCatalogDecoder` at line 2694 (the catalog is **not**
  decoded by kotlinx defaults — see §3.1).
- `android/core/player/.../GuideClock.kt` — `GuideClock`, the
  server clock the guide's days are counted on.
- `android/core/player/.../PlayerArtwork.kt` — `api.artwork.*`
  URL builders.
- `android/app/src/test/.../GuideLoadAndEntryTest.kt` (55 lines) —
  source-shape tests, not behaviour tests: they pin (a)
  `GuideGridEntry.pick` semantics, (b) that the window effect
  leaves the first build to the loader, (c) that a fresh guide
  fetches nothing and the fetch is shared under the preload lock,
  (d) that the shell preloads the guide after Home, and (e) that
  the grid enters on a channel (`gridEntryFocus`), never on a
  programme. §2 and §8 restate those as rules.

## Destinations

- Sidebar **Guide** → `PlayerDestination.Guide` → `GuideScreen`.
  The shell also preloads it after Home loads, unless the route is
  hidden: `PlayerShell.kt` runs
  `if ("/player/guide" !in PlayerNavPrefs.hidden.value) runCatching { GuidePreload.warm(api) }`
  (pinned by `GuideLoadAndEntryTest.theShellPreloadsTheGuideAfterHome`).
- Out of the guide: programme preview **Details** →
  `PlayerDestination.MovieDetail(detailId)` /
  `ShowDetail(detailId)` / `AlbumDetail(detailId)` (see §7).
  Playing a programme leaves the guide for the playback
  coordinator (not a destination).

## 1. What the screen is

Not a server EPG. With one exception (real Live TV, §4.6), **the
server never sends a schedule.** The client downloads the library
catalogue and *invents* a cable-TV lineup locally — channels,
channel numbers, and a minute-exact programme timeline — using a
deterministic seeded scheduler that is a bit-for-bit port of the
web player's `schedule.ts`. The same library on the same day
produces the **exact same channel airing the exact same title at
the exact same minute** on Android, web, and (therefore) Roku.
That determinism is the feature; a Roku scheduler that is merely
"similar" is wrong.

There is **one** `GuideScreen` composable for phone and TV — no
separate TV guide file. TV differences are inline `LocalIsTv`
branches (§8). The Roku port builds the TV form.

### 1.1 Layout (top to bottom)

1. **Header row.** Title `"Guide"` (24sp ExtraBold). Under it the
   count line: `"<shown> of <total> channels"` once *settled*
   (every source answered), else `"Tuning in…"`. Right side:
   TV-only **Filter** pill (`"Filter"` or `"Filter: <query>"`),
   **`+ Make Channel`** pill (all form factors), and the
   **Grid | On now** segmented switch (`GuideViewMode`, labels
   `"Grid"` / `"On now"`).
2. **Filter pills row** (`LazyRow`): `All`, `Favorites`, `Video`,
   `Music`, `Kids` (`GuideFilter`, GuideScreen.kt:226–232).
3. **Search field.** Phone only: a bare `OutlinedTextField` under
   the header (placeholder `"Filter <N> channels or shows…"` when
   settled, else `"Filter channels or shows…"`). On TV it is
   **never** in the D-pad path (it would pop the soft keyboard and
   trap navigation); TV uses an `AlertDialog` titled
   `"Filter channels or shows"` with placeholder
   `"Type channel or show name…"`, buttons `"Done"` / `"Clear"`
   (Clear also empties the query).
4. **Picked-programme preview panel** (only when a programme is
   picked, §7.1): 148dp card, programme art full-bleed under a
   left-dark gradient, eyebrow
   `"[● ON NOW · ]CH <number> <name> · <h:mm a>–<h:mm a>"`, title,
   subtitle, **Tune in / Play now** primary button and, when
   applicable, **Details**.
5. **Body**, one of:
   - **Grid** (§6): time-browse bar, time ruler, channel rows.
   - **On now** (§6.4): one card per channel with its current
     programme.
   - Empty: `EmptyBox("No channels match this filter.")` when the
     filtered/grouped section list is empty.
6. **Make-a-Channel dialog** when invoked (§7.4).

Loading state (§9): centred `LoadingBox()` + `"Tuning channels…"`.

## 2. Load semantics (build once, paint from cache, share the fetch)

Pinned by `GuideLoadAndEntryTest` and implemented in
`GuideScreen.kt:1966–2215`, `GuidePreload` (1726) and
`GuideWarmCache` (1892).

- **One fetch, shared.** `GuidePreload.fetch(api, ws, we, onQuick)`
  runs under a single `Mutex` (`lock.withLock`). The screen and
  the shell preload join the same in-flight fetch instead of
  asking twice. `GuideFetch { sources, liveTv, windowStartSec }`.
- **Freshness.** `GuidePreload.FRESH_SEC = 600` (10 min).
  `GuideWarmCache.isFresh(base)` ⇔ same base URL, `sourcesAtSec >
  0`, and age < 600s. A fresh guide **fetches nothing**: the
  loader returns early when
  `builtWindow == ws0 && GuideWarmCache.settled && GuideWarmCache.isFresh(api.baseUrl)`,
  except that Live TV's EPG is per-window, so a *different* window
  re-asks only `liveTvFor` for that window.
- **Paint order on open.** (1) Warm hit — `GuideWarmCache` has a
  settled build for this exact base + window: paint it, no
  spinner. (2) Else, cached *sources* exist: rebuild this window
  from them locally, no network, mark settled. (3) Else, Home
  seed hit — `HomeWarmCache` has a catalogue for this base:
  build from Home's catalogue and paint (not settled; the count
  line still says `"Tuning in…"`). (4) Else spinner. Then the one
  fetch runs; on a cold first visit the `onQuick` callback paints
  after the **quick** reads and fills in after the **slow** ones.
- **Quick vs slow reads** (all concurrent `async`, GuideScreen.kt:
  1772–1845). Quick: guide catalogue, saved channels, lineup,
  favourites list, collections, commercials config, premieres.
  Slow (started at the same time, beside the quick ones, awaited
  after): music channels (retried once after 1,500ms on a
  non-Success — the comment notes ~13s first time after a server
  restart), songs, playlist details, Live TV.
  Fallback rule for every source: a failed/absent answer falls
  back to the cached source for that base, never to empty —
  except the catalogue/saved pair, whose `DeviceRevoked` cancels
  the whole fetch (`fetch` returns null → screen calls
  `onDeviceRevoked()`).
- **Window rebuilds.** `builtWindow` records the window the
  on-screen channels were built for. The
  `LaunchedEffect(windowStartSec, builtWindow)` effect returns
  immediately when `builtWindow == -1` (first build is the
  loader's) or `builtWindow == windowStartSec`; otherwise (Earlier
  / Later / the half-hour tick moved the window) it refetches
  premieres, rebuilds locally from the sources already held, and
  re-prepends the Live TV channels. It does **not** refetch the
  catalogue.
- **Profile switch.** `forgetGuideForProfileSwitch()` (1688)
  clears base URL, `hasLoadedOnce`, `settled`, `sourcesAtSec`,
  and the Live TV channels. (It does not clear the built channel
  list itself; the base mismatch is what invalidates it.)
- **`nowSec` tick.** The screen re-reads the wall clock every
  10s (`LaunchedEffect(Unit)` + `delay(10_000)`), which moves the
  now needle, the ON NOW flags, and — when the half-hour boundary
  passes — the window.
- **Presence poll.** Every 8s while on screen
  (`rememberOnScreen`), `fetchPresence()` refreshes the
  who's-watching sessions used for viewer avatars/pins (§6.3).
  Failure is silent (last sessions stay).

## 3. Where the data comes from

All paths are `<base>` + path; `base` is the paired server's base
URL. `MusicApiResult` is `Success(data) | Error(message) |
DeviceRevoked`.

| # | Endpoint | Client call (PlayerApiClient.kt) | Used for |
|---|---|---|---|
| 1 | `GET /api/player/video-catalog?guide=1` | `fetchGuideCatalog()` :268 | The day's frozen pool (`VideoCatalog`) **and** the guide clock (see §3.1) |
| 2 | `GET /api/player/guide/premieres` | `fetchGuidePremieres()` :283 | Premiere slots (§5.4) |
| 3 | `GET /api/player/guide/channels` | `fetchSavedGuideChannels()` :710 | Saved channels: root keys `server` and `mine`, each a list of `{id, scope?, spec}` |
| 4 | `GET /api/player/guide/lineup` | `fetchGuideLineup()` :763 | Root key `entries`: order / rename / hide |
| 5 | `GET /api/player/guide/favorites` | `fetchGuideFavoritesList()` :831 | Root key `channels`: ordered favourite channel ids |
| 6 | `GET /api/player/collections` | `fetchCollections()` :1432 | Root key `collections`: `StudioCollection`s; the guide keeps those with `guide ?? pinned` true (`CollectionShelves.forGuide`, CollectionShelves.kt:102) |
| 7 | `GET /api/player/commercials/config?guide=1` | `fetchCommercialsConfig(forGuide = true)` :1119 | Retro commercial breaks (§5.3) |
| 8 | `GET /api/player/music-channels` | `fetchMusicChannels()` :772 | Server music channels (vibes + genre channels); client-cached 10 min |
| 9 | `GET /api/library/v2/songs?page=1&limit=150&sort=title` | `fetchSongs(limit = 150, page = 1)` :463 (via `fetchSongsPage` :466) | The `type-music` channel's pool: first 150 songs only, title order |
| 10 | `GET /api/player/playlists` then `GET /api/player/playlists/<id>` | `fetchPlaylists()` :522; `fetchPlaylistDetail(id)` :528 | Playlist channels: from the list (`yours + mirrored` envelopes merged) keep `kind == "yours" && trackCount > 2`, take **8**, fetch each detail concurrently |
| 11 | `GET /api/live/channels` | `fetchLiveTvChannels()` :2636 | Real Live TV channels |
| 12 | `GET /api/live/programs?start=<sec>&end=<sec>` | `fetchLiveTvPrograms(startTs, endTs)` :2641 | Real Live TV EPG for the window |
| 13 | `GET /api/player/presence` | `fetchPresence()` :864 | Who's-watching sessions (avatars + pins) |
| 14 | `PUT /api/player/guide/favorites` | `saveGuideFavorites(channels)` :1743 | Write: body `{"channels": [<id>, …]}` (`GuideFavoritesPutRequest`) |
| 15 | `POST /api/player/guide/channels` | `createSavedGuideChannel(scope, spec)` :732 | Write: body `{"scope": "mine", "spec": {…}}`; answer root `channel {id, scope, spec}` |
| 16 | `POST /api/live/tune/<channelId>` (body `{}`) | `tuneLiveTvChannel(id)` :2646 | Tune a real Live TV channel; answer envelope `session` (see §4.6) |
| — | `DELETE /api/player/guide/channels/<id>` | `deleteSavedGuideChannel(id)` :755 | Exists in the client; **the Guide screen never calls it.** No delete-channel UI on this screen. |
| — | `GET /api/player/guide/channels` (second parse) | `fetchGuideChannels()` :688 | Parses the same endpoint into flat `GuideChannel`s. **Not used by GuideScreen** (Search/other surfaces); do not confuse the two parses. |

Stream URLs (playback, §7): `streamUrl(itemType, itemId)` =
`<base>/api/player/stream/<itemType>/<itemId>` (PlayerApiClient.kt:59).
Artwork URLs are built, not fetched: `api.artwork.moviePoster(id)` =
`<base>/api/video/poster/movie/<id>?w=<w>`, `showPoster` likewise
under `/poster/show/`, backdrops under `/api/video/backdrop/{movie,show}/<id>?w=<w>`,
`albumArtwork(albumId)` = `<base>/api/library/v2/artwork/album/<id>?size=thumb`,
`resolve(url)` passes absolute URLs through and prefixes relative
ones with the base (PlayerArtwork.kt:36–105). TV asks 1.5× the
phone widths (`largeScreen`).

### 3.1 The guide catalogue is array-decoded, and carries the clock

`fetchGuideCatalog` does **not** kotlinx-decode `VideoCatalog`
directly. It parses the root object, first feeds
`root["clock"] {tz, offset_minutes}` to `GuideClock.set(...)`,
then runs `VideoCatalogDecoder.decode(root)` (PlayerModels.kt:2694):

- Root shape: `fields {movie: […names…], show: […names…]}` gives
  the **column order** for the positional arrays in `movies` /
  `shows`; `genres` is an id→name object; then `movies`, `shows`,
  `recent_episodes`, `youtube`, `kinds`, `libraries`, `home`,
  `watched`, `progress` (progress is folded into movie places).
  A movie/show element may also be a plain object with the same
  field names. A row with no `id` or no `title` is dropped.
  Decoder defaults that differ from the DTO defaults: a movie's
  `has_poster` defaults **true** here (DTO: false), `has_backdrop`
  false in both.
- `GuideClock` (GuideClock.kt:20): zone = the server's `tz` if it
  is a name the device knows, else a fixed zone at
  `offset_minutes`, else the device's own zone. All guide *days*
  (midnight, day key, seeding) are counted on this clock; all
  *displayed times* are the device's local time for the same
  instants. **Roku divergence risk:** BrightScript has no IANA
  zone database matching Android's `TimeZone.getAvailableIDs()`;
  the offset-only path is the portable one — see §10.

### 3.2 DTO field lists

Legend: **R** = no Kotlin default (the JSON key must be present
for kotlinx decoding, or decoding of that element fails / the
element is skipped where the client parses manually); **D(x)** =
`@Serializable` default `x` used when the key is absent. For
manually parsed types the client's own fallback is stated.

**`VideoCatalog`** (PlayerModels.kt:310, all defaulted):
`movies: List<CatalogMovie> = []`, `shows: List<CatalogShow> = []`,
`recent_episodes: List<CatalogRecentEpisode> = []`,
`youtube: List<CatalogYoutube> = []`, `kinds: VideoCatalogKinds = {movies=true, shows=true, youtube=true}`,
`libraries: List<PlayerLibrary> = []`, `home: List<CatalogHome> = []` (guide=1 only),
`watched: CatalogWatched = {movie=[], episode=[], youtube=[]}`.
The guide uses `movies`, `shows`, `youtube`, `home` only.

**`CatalogMovie`** (:75): R `id: Int`, R `title: String`;
`year: Int? = null`, `runtime_seconds: Int? = null`,
`content_rating: String? = null`, `rating: Double? = null`,
`genres: List<String> = []`, `added_at: String? = null`,
`has_poster: Boolean = false` (decoder: true), `has_backdrop: Boolean = false`,
`studio: String? = null`, `tmdb_id: Int? = null`,
`collection_id: Int? = null`, `collection: String? = null`,
`library_id: Int? = null`, `position_seconds: Double = 0.0`,
`duration_seconds: Int? = null`, `watched: Boolean = false`.

**`CatalogShow`** (:133): R `id: Int`, R `title: String`;
`year: Int? = null`, `network: String? = null`,
`content_rating: String? = null`, `rating: Double? = null`,
`genres: List<String> = []`, `added_at: String? = null`,
`has_poster = false`, `has_backdrop = false`,
`episode_count: Int = 0`, `tmdb_id: Int? = null`,
`episodes: List<JsonArray> = []`, `library_id: Int? = null`.
`episodes` is **positional**: each element is a JSON array
`[id, season, episode, seconds, title?]` — parsed by
`parseShowEpisodes` (GuideScreen.kt:275): an element with no
parseable `[0]` id is dropped; season defaults 1, episode 1,
seconds 2700, title null when blank or the string `"null"`.
Result type `CatalogShowEpisode {id, season, episode, seconds, title?}` is a plain data class (not `@Serializable`).

**`CatalogYoutube`** (:233): R `id: String`;
`youtube_id: String = <the value of id>`, `title: String = ""`,
`duration_seconds: Int? = null`, `published_at: String? = null`,
`thumbnail_url: String? = null`, `channel_id: String? = null`,
`channel_title: String? = null`, `channel_avatar: String? = null`,
`season_poster: String? = null`, `view_count: Long? = null`,
`quality: String? = null`, `added_at: String? = null`,
`position_seconds: Double = 0.0`, `watched: Boolean = false`.

**`CatalogHome`** (:220): R `id: String`; `title: String = ""`,
`duration_s: Double = 0.0`, `thumb_url: String? = null`,
`album: String = ""`, `filmed_at: String? = null`.

**`GuidePremiere`** (:1878; envelope `GuidePremieresEnvelope {success=false, premieres=[]}`):
`key: String = ""`, `kind: String = "episode"` (`"episode"` |
`"movie"`), `id: Int = 0`, `show_id: Int? = null`,
`title: String = ""`, `subtitle: String? = null`,
`seconds: Int = 0`, `at: Long = 0` (**epoch milliseconds**),
`homes: List<String> = []` (candidate channel ids, best first),
`has_poster: Boolean = false`.

**`GuideChannelSpec`** (:1640; every field defaulted):
`name: String = ""`, `kinds: List<String> = ["movies","tv"]`,
`genres: List<String> = []`, `decades: List<Int> = []`,
`studios: List<String> = []`, `networks: List<String> = []`,
`youtube_channels: List<String> = []`, `collection: String? = null`,
`min_score: Double? = null`, `kids: Boolean = false`,
`added_days: Int? = null`, `show: Int? = null`,
`people: List<ChannelSpecPerson {R id: Int, name: String = ""}> = []`,
`order: String = "shuffle"` (`"shuffle"` | `"in_order"`).

**`SavedGuideChannel`** (:1661): R `id: String`,
`scope: String = "mine"` (`"server"` | `"mine"`),
`spec: GuideChannelSpec = GuideChannelSpec()`.
Manual parse: elements without an `id` or without a decodable
`spec` object are skipped; `scope` falls back to the array's own
default (`"server"` for the `server` array, `"mine"` for `mine`).

**`GuideLineupEntry`** (:1668): R `channel_id: String`,
`hidden: Boolean = false`, `name: String? = null`. Manual parse:
undecodable elements are skipped; a missing/non-array `entries`
key yields an empty lineup.

**`StudioCollection`** (:2303): R `id: Int`, R `name: String`;
`media_type: String = "movie"`, `summary: String? = null`,
`poster: String? = null`, `member_posters: List<String> = []`,
`pinned: Boolean = false`, `members: List<Int> = []`,
`group: String? = null`, `home: Boolean? = null`,
`guide: Boolean? = null`, `home_title: String? = null`.

**`CommercialsConfig`** (:1796): `enabled: Boolean = false`,
`era: String = "auto"`, `mode: String = "cable"`,
`can_edit: Boolean = false`, `clips: List<CommercialClip> = []`,
`status: CommercialsStatus? = null`.
**`CommercialClip`** (:1783): R `id: String`;
`title: String = "Retro Commercial"`, `era: String = "mix"`,
`year: Int? = null`, `duration_seconds: Int = 30`,
`source: String = "archive"`, `stream_path: String = ""`.

**`MusicChannel`** (:1684): R `id: String`, R `name: String`;
`kind: String = "genre"`, `count: Int = 0`,
`description: String? = null`, `track_count: Int = 0`,
`tracks: List<Int> = []`, plus `@Transient trackItems:
List<MusicChannelTrack>` which is **built by the client**, not
the wire: `fetchMusicChannels` parses each channel's `tracks`
array — a positional array element `[trackId, title, artist,
seconds, albumId?]` becomes `MusicChannelTrack {id, title =
"Track" fallback, artist = "" fallback, seconds = 210 fallback,
albumId}`; a bare-integer element contributes only its id to
`tracks`. `count` = wire `count` else `track_count` else the
parsed id count.

**`LibSong`** (PlayerModels.kt:812): R `id: Int`;
`title: String = ""`, `artist_name: String? = null`,
`album_title: String? = null`, `album_id: Int? = null`,
`duration: Long? = null` (lenient long; units are ambiguous —
see the pool rule in §4.5).

**`MusicPlaylist`** (MusicModels.kt:63): R `id: JsonPrimitive`,
R `name: String`; `kind: String = "yours"`, `liked = false`,
`track_count: Int = 0`, `image_url: String? = null`,
`cover_tiles: List<String> = []`. `idString = id.content`.
**`PlaylistDetail`** (PlayerModels.kt:839): R `id: Int`,
R `name: String`; `description: String? = null`,
`kind: String = "yours"`, `liked = false`,
`image_url: String? = null`, `songs` (wire key) →
`tracks: List<PlaylistTrackItem> = []`.
**`PlaylistTrackItem`** (:827): `title = ""`, `artist = ""`,
`album: String? = null`, `track_id: Int? = null`,
`album_id: Int? = null`, `duration_ms: Long? = null`.

**`LiveTvChannel`** (:3199): R `id: String`, R `name: String`;
`guide_number: String? = null`, `logo_url: String? = null`,
`group_title: String? = null`, `source_name: String? = null`,
`source_kind: String? = null`, `enabled: Boolean = true`.
Note: the guide does **not** filter on `enabled` — it maps every
returned channel. **Unknown:** whether the server pre-filters
disabled channels; the client code does not say.
**`LiveTvProgram`** (:3216): `title: String = ""`,
`subtitle: String? = null`, `description: String? = null`,
`start_ts: Double = 0.0`, `end_ts: Double = 0.0` (epoch **seconds**, fractional).
Envelopes: `LiveTvChannelsEnvelope {success=false, channels=[]}`,
`LiveTvProgramsEnvelope {success=false, programs: Map<String, List<LiveTvProgram>> = {}}`,
`LiveTvTuneEnvelope {success=false, session: LiveTvTuneSession? = null, error: String? = null, message: String? = null}` —
a tune with no `session` throws `message ?: error ?: "Could not tune live channel"`.
**`LiveTvTuneSession`** (:3227): `channel_id = ""`,
`channel_name = ""`, `playlist_url = ""`, `viewers: Int = 1`,
`timeshift_seconds: Int = 0`. Only `playlist_url` is used by the
guide (resolved against the base via `resolveServerPath`).

**`WatchingSession`** (:1437, from `PresenceResponse {sessions=[], sharing=true}`):
`profile_id: Int = 0`, `profile: SocialProfileRef? = null`,
`profile_name: String = ""`, `avatar_color: String? = null`,
`you: Boolean = false`, `item_type: String = ""`,
`item_id: String = ""`, `title: String = ""`,
`subtitle: String? = null`, `artwork: String? = null`,
`meta: ProgressMeta? = null`, `playing: Boolean = true`,
`paused: Boolean = false`, `live: Boolean = false`,
`channel: PresenceChannelRef {id="", name="", number: Int? = null}? = null`,
`position: Double = 0.0`, `duration: Double? = null`,
`position_seconds: Double = 0.0`, `duration_seconds: Double? = null`.
Derived: `resolvedName` = profile name, else `profile_name`, else
`"Someone"`; `resolvedPosition` = `position` if > 0 else
`position_seconds`.

### 3.3 Client-internal types (never on the wire)

- `PoolItem {key, itemType ("movie"|"episode"|"youtube"|"home"|"track"), itemId: String, detailId: Int?, title, subtitle, seconds: Int, posterUrl: String?, backdropUrl: String?}` (GuideScreen.kt:135).
- `EpgProgram {itemType, itemId, detailId: Int?, title, subtitle, artworkUrl: String?, startEpochSec: Long, endEpochSec: Long, premiere: Boolean = false}` (:155).
- `EpgChannel {id, number: Int, name, kind: ChannelKind, blurb, isMusic: Boolean, mosaicArt: List<String>, programs: List<EpgProgram>, musicPool: List<PoolItem> = [], liveTvChannelId: String? = null}` (:206).
- `RawChannel {id, name, kind, blurb, pool, isMusic = false, ordered = false}` (:807).

## 4. Channel construction (`buildDesktopParityChannels`, :817)

Input order is fixed; it decides ties and, before numbering, the
within-kind order. A candidate channel is **admitted only if**
`hasEnoughPool(pool)`: at least **3 distinct keys** with
`seconds >= 60` (`MIN_POOL = 3`, :374). Its stored pool is the
pool filtered to `seconds >= 60`. Duplicate channel ids are
dropped keeping the **first** (`distinctBy { it.id }` — e.g.
networks "Disney+" and "Disney" both slug to `network-disney`).

Construction steps, in code order:

1. **Everything (`ChannelKind.TYPE`)** — `type-movies` "Movies"
   ("every film you own", all movies); `type-tv` "TV" ("episodes
   from every show", every show's episodes flattened);
   `type-youtube` "YouTube" ("your downloaded videos");
   `type-home` "Home videos" ("your own clips", the catalogue's
   `home` list — empty unless an admin switched a home library
   into the guide); `type-music` "Music" ("songs from your
   library", the 150 songs; `isMusic`).
2. **Genres (`GENRE`)** — every genre appearing on any movie or
   show; pool = that genre's movies + its shows' episodes; blurb
   `"<n> films · <m> shows"` (each part only when non-zero); id
   `genre-<slug>`; sorted by total count **descending**, then
   name case-insensitive ascending.
3. **Networks (`NETWORK`)** — shows grouped by non-blank
   `network`, groups with **≥ 2 shows** only; id
   `network-<slug>`; blurb `"<n> shows"`; sorted count desc, then
   name asc (case-insensitive).
4. **Decades (`DECADE`)** — movies only, by `decadeOf(year)` =
   `(year/10)*10` for `year >= 1900`, else none; id
   `decade-<decade>` (e.g. `decade-1980`), name
   `"<2-digit>s movies"` (e.g. `"80s movies"`), blurb
   `"<n> films from the <decade>s"`; sorted by decade ascending.
5. **Picks (`PICK`)**, fixed order — `pick-top` "Top rated"
   (rating ≥ 8.0, movies + shows' episodes; a null rating counts
   as 0); `pick-new` "New arrivals" (`added_at` parsed as UTC
   `yyyy-MM-dd'T'HH:mm:ss` ≥ start-of-guide-day(now) − 30 days;
   unparseable/missing counts as 0, i.e. not new);
   `pick-classics` "Classics" (movies, `year < 1980` — a null
   year counts as 9999, i.e. excluded — and rating ≥ 7.0);
   `pick-comfort` "Comfort TV" (episodes of shows with a genre
   equal to `"comedy"`, case-insensitive); `pick-late`
   "Late night" (movies with genre horror or thriller).
6. **Kids (`KIDS`)**, fixed order — kid-safe means a non-blank
   rating whose trimmed uppercase form is in
   `{G, PG, TV-Y, TV-Y7, TV-Y7-FV, TV-G, TV-PG}`; little-kid-safe
   uses `{TV-Y, TV-Y7, TV-Y7-FV, G}`. Channels: `kids` "Kids"
   (kid-safe movies + shows' episodes), `kids-little`
   "Little ones", `kids-cartoons` "Cartoons" (kid-safe **and**
   genre animation), `kids-tv` "Kids TV" (kid-safe shows only),
   `kids-family` "Family movies" (kid-safe movies only).
7. **Studios (`STUDIO`)** — movies grouped by non-blank `studio`,
   **≥ 6 films**; id `studio-<slug>`; sorted count desc, name asc.
   **Film series (`COLLECTION`)** — movies grouped by non-blank
   `collection`, **≥ 3 films**; name = collection name with a
   trailing `" collection"` stripped (case-insensitive); pool
   sorted by year ascending (null = 0); `ordered = true`.
8. **Collection-studio channels (`COLLECTION`)** — for each
   `forGuide` StudioCollection, in server order: pool = its
   `members` resolved against the catalogue (movies sorted by
   year, or shows flattened to episodes); admitted on a local
   rule, **not** `hasEnoughPool`: pool size ≥ 2 and playable
   (≥ 60s) size ≥ 2. Id `studio-col-<collection id>`; name =
   collection name minus trailing " collection" (blank → the raw
   name); blurb = `summary` if non-blank, else `"<n> films, in order"`
   (movies) / `"<member count> curated shows"`; `ordered` ⇔
   `media_type == "movie"`.
9. **Playlists (`PLAYLIST`)** — one per fetched `PlaylistDetail`
   (≤ 8, §3 #10): id `playlist-<playlist id>`, blurb
   `"your playlist · <n> songs"`; pool = tracks with a non-null
   `track_id`, seconds = `(duration_ms ?: 210_000) / 1000`;
   `isMusic`.
10. **Server music channels** — one per `MusicChannel`: id = the
    server's channel id **verbatim**; kind `VIBE` when
    `kind == "vibe"` (case-insensitive) else `MUSIC`; blurb
    `"<count> songs"` + `" · by mood"` for vibes; pool from
    `trackItems`; `isMusic`.
11. **Saved channels** — one per `SavedGuideChannel`: id
    `made-<saved id>`; name = `spec.name`, blank →
    `"Custom Channel"`; kind `SERVER` when `scope == "server"`
    else `RULE`; pool by `buildSpecPool` (§4.1); blurb by
    `buildSpecBlurb` (§4.1); `ordered` ⇔
    `spec.order == "in_order" || spec.show != null`.

**Slug** (:256): lowercase (US), NFKD-normalise, replace every
run of non-word characters with `-`, trim leading/trailing `-`.

**Pool item mapping** (:285–372). Key = `"<type>:<id>"`.
Movie: subtitle = `"<year> · <content_rating>"` (parts omitted
when null); seconds = `runtime_seconds ?: 0`; poster/backdrop
only when the `has_*` flag is set (backdrop falls back to
poster). Episode (per show): subtitle `"S<s> E<e>[ · <ep title>]"`;
art = the **show's** poster/backdrop. YouTube: subtitle =
`channel_title ?: ""`; art = `resolve(thumbnail_url)` else
`forItem("youtube", id)`. Home: subtitle = `album`; seconds =
`duration_s.toInt()` (truncation). Song: seconds =
`duration > 10_000 ? duration/1000 : duration`, null → 210;
subtitle = `artist_name ?: "Unknown Artist"`; art =
`albumArtwork(album_id)`. Music-channel track: subtitle =
`artist`; seconds = the parsed `seconds`.

### 4.1 Spec pools (`buildSpecPool`, :1274) and blurbs (:1320)

- If `spec.show != null`: the pool is exactly that show's
  episodes (nothing else is considered).
- Movies (when `"movies" ∈ kinds`): genre must intersect
  `spec.genres` (empty list = pass), `decadeOf(year)` ∈
  `spec.decades` (empty = pass), kid-safe when `spec.kids`,
  rating ≥ `min_score` when set (null rating = 0), `added_at` ≥
  now − `added_days` days when set, studio must match
  `spec.studios` via `sameWord` (empty = pass; a blank studio
  fails a non-empty list), `collection` must equal
  `spec.collection` when set — **and** a spec that names networks
  but no studios excludes all movies
  (`!(networks.isNotEmpty() && studios.isEmpty())`).
- TV (when `"tv" ∈ kinds`): same genre/decade/kids/score/added
  rules on the show, network must match `spec.networks`, and the
  mirror exclusion: a spec naming studios but no networks
  excludes all shows; any `spec.collection` excludes all shows.
- YouTube (when `"youtube" ∈ kinds` **and** `spec.people` is
  empty): channel title **or** channel id matches
  `spec.youtube_channels` via `sameWord`. Note `sameWord([], x)`
  is `true`, so a spec with no YouTube channels takes **all**
  YouTube items.
- `sameWord(list, value)`: empty list → true; blank value →
  false; else any case-insensitive equality.
- Blurb: for a show spec, `"<show title or "one show">, start to finish"`.
  Otherwise the non-blank parts joined `" · "`: people names;
  kinds mapped `tv → "TV"`, `youtube → "YouTube"`, anything else
  → `"movies"`, joined `" + "`; first 2 genres; decades as
  `"<d>s"`; first 2 of studios+networks+youtube_channels;
  collection; `"★ <min_score>+"`; `"added in <n> days"`; `"kids"`.

### 4.2 Lineup, grouping order, numbering

- **Lineup apply.** `lineupPos` / `lineupById` from the entries
  list order. Channels are stable-sorted: lineup-listed channels
  first (in lineup order), unlisted after (in construction
  order). A channel whose entry has `hidden == true` is
  **removed**. A non-blank entry `name` **renames** the channel.
- **Numbering.** After the lineup sort, channels are stable-sorted
  by `ChannelKind.ordinal` and numbered sequentially from **101**:
  `number = 101 + index`. Kind order (enum declaration order,
  GuideScreen.kt:117–132) is the group order everywhere:
  `LIVE_TV "Live TV"`, `NETWORK "Networks"`, `PICK "Picks"`,
  `SERVER "Channels for everyone"`, `RULE "Your channels"`,
  `TYPE "Everything"`, `GENRE "Movie and TV genres"`,
  `STUDIO "Studios"`, `COLLECTION "Film series"`,
  `DECADE "Decades"`, `KIDS "Kids"`, `PLAYLIST "Your playlists"`,
  `VIBE "Vibes"`, `MUSIC "Music"`.
  Real Live TV channels are **not** renumbered by this pass —
  they are built separately (§4.6) and prepended to the list;
  their numbers come from the server (§4.6), so a Live TV number
  can collide with a synthetic 101+ number. The code does not
  reconcile this. **Port as-is; flag, don't fix.**
- **Mosaic art**: the channel pool's distinct poster URLs, first
  **4** (`mosaicArt`).

### 4.3 The synthetic schedule (`scheduleVideoPrograms`, :471)

Deterministic, per channel, per guide-day. Constants:
`GUIDE_MIN_SECONDS = 60`, `GUIDE_MAX_SECONDS = 6*60*60` (6h cap
per programme).

- Pool prep: drop items < 60s; clamp item seconds to 6h.
  Empty pool or empty window → no programmes.
- Randomness: `hashSeed32` = 32-bit FNV-1a (offset `0x811c9dc5`,
  prime `0x01000193`, over UTF-16 code units); `mulberry32` PRNG
  (increment `0x6d2b79f5`, the standard mulberry32 mixing);
  Fisher-Yates shuffles and lazy drawers built on it. Day seed =
  `hashSeed32("<channelId>|<yyyy-MM-dd>")` where the date is the
  guide-clock day (`dayKeyIso`). These must match the web
  `schedule.ts` bit-for-bit — the comments claim exact parity and
  the Roku port must reproduce the integer arithmetic exactly
  (unsigned 32-bit wraparound; BrightScript's integer/float
  handling here is a **known hard problem, see §10**).
- Per day (`scheduleDayExact`): cursor starts at guide-midnight;
  programmes are placed back-to-back until day end; a guard caps
  placement at **400** programmes per day.
  - **Ordered channels** (film series, movie collections,
    in-order/show saved channels): start index =
    `(hashSeed32(channelId) + dayIndex*7) mod size` where
    `dayIndex = round(dayStartMs / 86_400_000)`; then cycle
    sequentially, wrapping.
  - **Unordered, mixed film+show pools — dayparting:** at a
    *film hour* — hour-of-guide-day ≥ 18 or < 2 — draw from the
    film drawer; otherwise draw from the show drawer. Films =
    `itemType == "movie"`; everything else is "shows".
  - **Show rotation** (`makeRotatedShowDrawer`): episodes are
    grouped by show (`detailId`, keyed `"/player/tv/<id>"`, else
    the title); non-episodes form a `"__other__"` group
    (seed-shuffled). Each round visits every show once, in a
    seed-shuffled order (a new round reshuffles and never starts
    with the previous round's last show when > 1 show); within a
    show, episodes cycle from a per-show, per-day start offset
    `hashSeed32("<channelId>|<showKey>|<day>") mod episodeCount`.
    A pool with < 2 shows degrades to a plain seeded drawer.
  - **Seeded drawer** (`makeSeededDrawer`): lazy forward
    Fisher-Yates over the pool; on exhaustion, a new lap reseeds
    with `seed + salt + lap`.
- **Window extraction:** days are generated starting from the
  guide-day **before** the window start, stepping by "next
  guide-midnight" (computed via +36h then start-of-day, so DST
  days of 23/25h are handled); programmes are clipped at the next
  midnight, and only those overlapping `[windowStartSec,
  windowEndSec)` are kept, with `endEpochSec` clipped to the day
  boundary.
- The screen's window (§6.1) is 4 hours, but the scheduler itself
  is window-agnostic: tune-in refill builds `now … now+8h`, Home
  highlights build `now−30m … now+4h`.

### 4.4 Music blocks (`scheduleMusicBlocks`, :752)

A music channel's programmes are **not** tracks: the video
scheduler runs over the track pool (`ordered = false`, no
commercials, no premieres), then consecutive programmes are
merged into blocks of at least **1800s** (a block closes when the
next programme is not contiguous or the running block reaches
1800s). Each block becomes one `EpgProgram {itemType = "track",
itemId/detailId/artwork from the block's first track, title =
the channel name, subtitle = "<artist1>, <artist2>" for ≤ 2
distinct artists, else "<a1>, <a2> and <n−2> more"; blank artists
are dropped; no artists → the channel blurb}` spanning
first-start to last-end. The un-merged track pool is kept on
`EpgChannel.musicPool` for tune-in (§7.2).

### 4.5 Premieres (`premieresByChannel`, :169; scheduler hooks)

- Host assignment: candidate hosts are the **raw** channels that
  are not music and not ordered — **including lineup-hidden
  ones** (deliberate: hiding a channel must not move its
  premiere). Each premiere goes to the first of its `homes` that
  is a host; no host match → dropped. `seconds <= 0` → dropped.
- A premiere becomes a `PoolItem` (episode ⇔ `kind == "episode"`;
  owner id = `show_id ?: id` for episodes, else `id`; poster only
  when `has_poster`, via the show/movie poster builder).
- In the day schedule, premieres for that guide-day, sorted by
  `at`: a programme that would run into a premiere is **cut at**
  the premiere's start (and dropped entirely if the remaining
  piece would be < 60s); the premiere then airs at its slot for
  its full (6h-clamped) length with `premiere = true`; premieres
  at the same instant air back-to-back. Ordered channels receive
  **no** premieres.
- Grid rendering prefixes a premiere's title with `"NEW · "`.
- Premiere data is cached in `GuideWarmCache.premieres` and
  refreshed on every window rebuild (§2). The default argument
  of `buildDesktopParityChannels` reads the cache only when its
  base matches the client's base.

### 4.6 Real Live TV (`GuidePreload.liveTvFor`, :1846)

- Channels from §3 #11, in server order. Number =
  `guide_number` up to the first `.`, parsed as Int, else
  `index + 1`. Id = `"livetv:<id>"`, kind `LIVE_TV`, blurb =
  `"<group_title> · <source_name>"` (non-null parts), blank →
  `"Live TV"`; mosaic = the single resolved logo URL, if any;
  `liveTvChannelId` = the server id.
- Programmes from §3 #12 (a map keyed by channel id): each
  becomes `EpgProgram {itemType = "live_tv", itemId = <channel
  server id>, title = program title, blank → channel name,
  subtitle = program subtitle, blank → group_title ?: "",
  artwork = resolved logo, start/end = start_ts/end_ts.toLong()}`
  (truncation of the fractional seconds).
- A channel with **no** programmes gets one synthetic programme
  spanning the whole window: title = channel name, subtitle =
  `source_name ?: group_title ?: "Live TV"`.
- These channels are placed **before** all synthetic channels in
  `allChannels` (`liveTv + built`) in every merge path.

### 4.7 Commercial breaks (in `scheduleDayExact.placeCommercialBreak`)

Only when `commercialsConfig.enabled && clips.isNotEmpty()`.
After every **300s** of aired content, a break is inserted
before the next programme: clip order is a seeded shuffle
(`hashSeed32("<channelId>|<day>|brk|<cursorMs>")`) over three
tiers concatenated and de-duplicated — clips within ±4 years of
the preceding item's year (only when era mode is `"auto"` and a
year 1950–2029 is found in the item's title/subtitle), then clips
of the target era, then all clips — with the previous break's
clips moved to the back. Target era: for `"auto"`, the item
year's era (1970s→`"70s"`, 1980s→`"80s"`, 1990s→`"90s"`,
2000–2011→`"2000s"`, else the channel-id inference: contains
1970/70s → `"70s"`, 1980/80s → `"80s"`, 1990/90s → `"90s"`,
2000/00s → `"2000s"`, kid/animat/family → `"kids"`,
horror/late/thriller → `"horror"`, else `"mix"`); for any other
config era value, that value verbatim. Break size: mode
`"short"` → up to 2 clips within 65s; otherwise up to 3 clips
within 120s (the first clip is always taken, budget applies from
the second). Clip duration = `duration_seconds` (default 30)
clamped to 10–95s. A break programme is
`{itemType = "commercial", itemId = clip id, title = clip title,
subtitle = "Commercial Break", artwork = null}`. Breaks never
cross the guide-midnight. Commercials are **not focusable /
not selectable** in the grid (§6.2) and cannot be picked.

## 5. Filtering, search, grouping for display

Computed in `remember(allChannels, filter, favoritesList, channelQuery)` (:2218).

- **Query** (`matchesQuery`): trimmed, lowercased. Empty → all.
  All-digits → channel **number prefix** match only. Otherwise:
  channel name contains, **or** blurb contains, **or** any
  programme title contains (all case-insensitive).
- **Filter** (`matchesFilter`): `ALL` → all; `FAVORITES` →
  `id ∈ favorites`; `VIDEO` → `!isMusic`; `MUSIC` → `isMusic`;
  `KIDS` → `kind == KIDS`, or `kind == RULE` with a blurb
  containing `"kids"` (case-insensitive).
- **Sections**: when filter is `ALL` and the favourites list is
  non-empty, a synthetic `"Favorites"` section comes first,
  containing the favourite channels **in favourites-list
  order**, query-filtered but **not** filter-filtered (the filter
  is ALL by construction). Then one section per `ChannelKind` in
  enum order, labelled by `groupLabel`, containing the shown
  channels of that kind (in `allChannels` order). Empty sections
  are omitted. A channel therefore appears **twice** when
  favourited (once in Favorites, once in its kind section) —
  with distinct LazyColumn keys (`"<section>:<id>"`).
- **Count line**: `shownCount` = the sum of section sizes
  **excluding** the Favorites section; the header shows
  `"<shownCount> of <allChannels.size> channels"`.

## 6. The grid

Constants (:236): `PX_PER_MIN = 3.6dp`, channel column
`CHANNEL_COL_WIDTH = 128dp`, row height `ROW_HEIGHT = 68dp`,
window `windowMinutes = 240`.

### 6.1 The window and the now computation

- `windowStartSec = ((nowSec − 1800) / 1800) * 1800 + offsetHours*3600`
  (integer division; `guideWindowStartSec(nowSec)`, :1697, is the
  same formula without the offset). I.e. the half-hour boundary
  **at or before 30 minutes ago**, shifted by the browse offset.
- `windowEndSec = windowStartSec + 240*60` (4 hours).
  `offsetHours` starts 0, moves in **±2h** steps, clamped to
  **[−24, +24]**; `"Now"` resets it to 0.
- **Now/next**: the current programme on a channel is the first
  with `nowSec ∈ [start, end)`; the next is the first with
  `start >= current.end`. There is no other now/next logic —
  no server "current" field is consulted for synthetic channels.
- `nowVisible ⇔ nowSec ∈ [windowStart, windowEnd)`;
  `nowOffsetMin = max(0, nowSec − windowStart) / 60` (float).

### 6.2 Grid rendering

- **Time-browse bar**: `"‹ Earlier"` (disabled at offset −24),
  `"Now"`, `"Later ›"` (disabled at +24), then the current time
  (`h:mm a`, device locale) right-aligned.
- **Time ruler**: fixed `"CHANNELS"` cell (128dp), then a
  horizontally scrolling strip of **8 half-hour slots**, each
  labelled with its start time (`h:mm a`). A slot label that
  would sit under the now pill (pill spans needle−28dp …
  needle+64dp) is suppressed. The **now pill** (accent capsule
  with the current time) sits at `nowNeedleX = PX_PER_MIN *
  nowOffsetMin` when `nowVisible`.
- **Rows**: one per channel, grouped under uppercase section
  headers. All rows share **one** horizontal scroll state
  (`hScroll`) with the ruler — the grid scrolls sideways as a
  single sheet; vertical scroll is the `LazyColumn`.
  - Channel cell (128dp × 68dp): mosaic logo (36dp: a 2×2 tile
    when ≥ 4 art URLs, the first URL when 1–3, else a Radio icon
    for music / PlayArrow otherwise), channel number (accent,
    ExtraBold), viewer avatars (§6.3) when any, the **favourite
    star** (filled Warning colour when favourited, 35%-alpha grey
    otherwise; tap toggles, §7.3), and the channel name (≤ 2
    lines). Clicking the cell tunes in (§7.2).
  - Programme blocks: positioned at
    `x = PX_PER_MIN * (max(start, windowStart) − windowStart)/60`,
    width `PX_PER_MIN * (clipped span)/60`, minimum 4dp; 30-minute
    vertical gridlines behind them. A block renders its text only
    when width ≥ 26dp, and is **focusable/selectable only when
    width ≥ 26dp and it is not a commercial**. Title line:
    `"NEW · "` prefix for premieres, `"◀ "` prefix when the
    programme started before the window (`clippedLeft`). Sub-line:
    `"<subtitle> · "` (when non-blank) + `"Started "` (when
    clipped) + the programme's **actual** start time (`h:mm a`).
    The now programme gets the accent border treatment and a
    bottom progress bar of width fraction
    `(nowSec − clippedStart) / clippedSpan` (note: computed
    against the *visible* span, not the full programme).
    Picked programme: accent fill + accent-light border.
- **Favourites-scroll anchor**: when the Favorites section
  appears/grows while the user is within its first
  `favCount + 2` items, the list scrolls back to item 0 so
  Favorites is not pushed off the top.

### 6.3 Who's watching on the grid

From the presence poll (§2): sessions are grouped by
`session.channel.id` (blank ids dropped). On a channel cell, up
to **3** viewer avatar dots (16dp, overlapping): the session
profile's resolved avatar, else the first letter of
`resolvedName` (`"You"` when `session.you`). In the programme
area, a 20dp pin is drawn for each session on that channel whose
`itemType`/`itemId` match a programme that started at or before
now (the **last** such programme), at
`x = PX_PER_MIN * (programme.start + resolvedPosition − windowStart)/60 − 10dp`,
clamped to the window; hidden when outside it.

### 6.4 On now view

Same sections, one card per channel: mosaic logo,
`"CH <number> · <name>"`, the current programme's title (first
programme when none is current — the card is skipped only when
the channel has **no** programmes at all), `"Next: <title>"`
when a next programme exists, a progress bar with fraction
`(now − start)/(end − start)` clamped 0–1 (can be negative-time
for a future first programme — clamped), and a Tune-in icon
button. Tapping the card **picks** the current programme (opens
the preview panel, §7.1); the icon button tunes directly.

## 7. Actions

There is **no remind / reminder action anywhere in the guide**
(no code, storage, or endpoint — cf. the settled note in
`home.md`: "Guide reminders do not exist"). There is also no
record/DVR action and no programme-level favourite.

### 7.1 Pick a programme (preview panel)

Clicking a selectable grid block, or an On-now card, sets
`picked = channel to programme` and shows the panel (§1.1 #4):
art = `programme.artworkUrl`; eyebrow as in §1.1; primary button
label `"Tune in"` when the programme is live now, else
`"Play now"` — **both do the same thing** (`tuneInChannel(ch,
prog)`, §7.2; a future programme starts from its beginning, a
live one from the live offset). Close (×) clears `picked`.
Programmes with `detailId == null` or of type
youtube/home/commercial/live_tv get **no Details button**.

### 7.2 Tune in (`tuneInChannel`, :2256)

Common payload: an `ActivePlayable` (PlaybackCoordinator.kt:23)
`{itemType, itemId, title, subtitle, artworkUrl, streamUrl,
isVideo, resumePositionMs, durationMs, isLiveGuide = true,
channelId, channelName, channelNumber}` handed to the playback
coordinator, which is **not in this milestone** (Roku emits the
play request to the shell's stub, as on the other pages).

- **Real Live TV channel** (`liveTvChannelId != null`):
  `POST /api/live/tune/<id>`, then `playVideo` a single playable
  `{itemType = "live_tv", itemId = <server id>, title = <picked
  or current programme title, else channel name>, subtitle =
  "LIVE · CH <number> <name>", artwork = mosaicArt.firstOrNull(),
  streamUrl = resolveServerPath(session.playlistUrl),
  resumePositionMs = 0, durationMs = 0}`. No surfer/refiller is
  installed by this path, no upcoming list. A failed tune
  (Error/DeviceRevoked) does nothing — no message is shown.
  (Leave/heartbeat calls exist in the client —
  `leaveLiveTvChannel`, `heartbeatLiveTvChannel` :2657/:2665 —
  but are the **player's** job, not this screen's.)
- **Music channel with a non-empty `musicPool`**: the pool is
  rotated to start at the active programme's track (first pool
  item with the same `itemId`; not found → start at 0), the
  first **60** of the rotation become
  `playAudio(first, rest)` playables `{itemType = "track",
  subtitle = "<track subtitle> · CH <number> <name>",
  streamUrl = streamUrl("track", itemId), isVideo absent/false}`.
  No surfer/refiller.
- **Video channel** (the general case): active = the picked
  programme, else the current one, else the first; if the
  channel has no programmes, tune-in is a no-op.
  `resumePositionMs` = `(now − start)*1000` when now is inside
  the programme, else 0; `durationMs` = the programme's length.
  Subtitle = `"CH <number> · <name>"`, or
  `"Commercial Break · CH <number> <name>"` for a commercial.
  Upcoming = the next **18** programmes (`start >= active.end`)
  as playables with `resumePositionMs = 0`. Then
  `playVideo(primary, upcoming)`. Two coordinator hooks are
  installed first:
  - `liveChannelSurfer`: step ±1 through **all non-music
    channels with programmes** (wrapping) and tune the neighbour
    (recursively installing the same hooks).
  - `liveChannelRefiller(chId)`: rebuild the whole guide locally
    for `now … now+8h` from the sources in memory, take that
    channel, and return its first **12** programmes ending after
    `now+5s` as playables.
- Tuning from the channel cell (no programme picked) uses the
  current programme by the same rules.

### 7.3 Favourite a channel

Star tap on the channel cell: the new list is
`favoritesList − id` or `favoritesList + id` (appended at the
end), applied to local state immediately, then
`PUT /api/player/guide/favorites {"channels": [...]}` fired in a
coroutine. The result is ignored — a failed write is **not**
rolled back on screen and shows no error. (The next fresh fetch
re-reads the server's list.)

### 7.4 Make a Channel (`MakeGuideChannelDialog`, :3171)

Dialog `"Make a Channel"`: name field (placeholder
`"Channel name (e.g. Saturday Matinee)"`), **SOURCES** toggles
Movies / TV / YouTube (initially `["movies", "tv"]`), optional
YouTube-channel chips (top **20** catalogue channel titles by
count; only when YouTube is a source), optional genre chips
(top **18** genres by count across movies+shows; only when
Movies or TV is a source), optional decade chips (fixed
`1960, 1970, 1980, 1990, 2000, 2010, 2020`, shown under the same
condition as genres), an order toggle (`"Order: Shuffled"` ⇔
`"Order: In Order"`) and a kids toggle (`"Kids Only"` /
`"✓ Kids Only"`).
Validation, in order: blank name → `"Give the channel a name."`;
no kinds → `"Pick Movies, TV, YouTube, or any combination."`.
Submit (`"Make Channel"`, `"Saving…"` while in flight) builds
`GuideChannelSpec {name = trimmed name, kinds, genres =
selectedGenres, decades = selectedDecades, youtubeChannels =
selected, kids = kidsOnly, order}` (studios, networks,
collection, min_score, added_days, show, people all left at
their defaults) and calls
`createSavedGuideChannel("mine", spec)`. On Success the dialog
closes and the screen appends the returned channel to
`savedChannels`, rebuilds the current window, and updates the
warm cache (Live TV channels stay in front). On Error the
server's message is shown in the dialog (amber, 12sp). On
DeviceRevoked the dialog merely stops saving — it does **not**
call `onDeviceRevoked()`.

### 7.5 Details navigation (exact payloads)

From the preview panel only, and only when
`detailId != null && itemType ∈ {movie, episode, track}`
(GuideScreen.kt:2659–2666), via `onNavigate`:

- `"movie"` → `PlayerDestination.MovieDetail(movieId = detailId)`
- `"episode"` → `PlayerDestination.ShowDetail(showId = detailId)`
  (the plain form: `initialSeason` / `highlightEpisode` stay null)
- `"track"` → `PlayerDestination.AlbumDetail(albumId = detailId)`
  (plain form: `highlightTrackId` / `seed` stay null)

## 8. Focus / keys (TV)

- **First focus**: on TV, 120ms after the first channel appears,
  focus is requested on the **first channel cell** of the first
  section (`firstChannelFocus`), unless a programme is picked.
  This is a second, older mechanism alongside grid entry (below);
  both exist in the code.
- **Grid entry**: the grid `LazyColumn` is a `focusGroup` whose
  `focusProperties.enter` targets `gridEntryFocus`, attached to
  whichever channel row `GuideGridEntry.pick` selects from the
  currently visible items: the first **channel row** (keys not
  starting `"hdr-"`) whose offset is ≥ 0, else the first channel
  row, else none (headers alone → default focus). Entering the
  grid from the header/filters therefore lands on a **channel
  cell, never a programme** (the Dec-10 fix pinned by
  `GuideLoadAndEntryTest`). **Port this exactly** — it is the
  difference between one Left press and a run of them to reach
  the channel column.
- **Picked programme**: on TV, 80ms after `picked` changes,
  focus moves to the preview panel's Tune in / Play now button
  (`tuneInFocus`).
- Channel cells use `tvArtFocus`; programme blocks, pills,
  the star, and dialog controls use `dpadFocusable`. The star is
  its own focus/click stop inside the cell.
- The TV filter dialog (§1.1 #3) is the only text entry on TV.
- Left at a row's start opens the sidebar (shell shuttle); Back
  pops the stack / closes the preview or dialog first by the
  shell's usual rules. (No guide-local Back handling exists in
  GuideScreen.kt.)

## 9. Empty / error states (exact copy)

- **Initial load, nothing cached**: `LoadingBox()` +
  `"Tuning channels…"`. There is **no** error box and **no
  retry**: a fetch that fails per-source falls back to cache /
  empty (§2), so a totally failed cold load settles into the
  empty-filter state below rather than an error. The only hard
  failure surface is `DeviceRevoked` → `onDeviceRevoked()`.
- **Settled but header count pending**: `"Tuning in…"` (the
  count line only; the grid is already usable).
- **No channels after filter/search**: `EmptyBox("No channels match this filter.")`
  — the same copy for an empty library, a filter with no
  matches, and a search with no matches; the code does not
  distinguish them.
- **A channel with no programmes** still renders its row (empty
  programme strip) in Grid, and is skipped in On now.
- Make-a-Channel errors: §7.4. Live TV tune failure: silent (§7.2).

## 10. Port notes (BrightScript / SceneGraph) — unknowns & divergences

- **The scheduler is the port.** FNV-1a + mulberry32 + Fisher-Yates
  must produce identical sequences. BrightScript numbers are
  signed 32-bit integers and doubles; the Kotlin code relies on
  `UInt` wraparound multiplication and on `Double` division by
  2^32. **Unknown until spiked:** whether a BrightScript
  implementation can match every shuffle bit-for-bit at library
  scale within a task-node time budget. If it cannot, the Roku
  guide will air different programmes than Android/web — a
  visible divergence, not a cosmetic one. Do not approximate
  silently; this needs a vector test (same catalogue + day →
  same first N programmes per channel) before the build is
  called done.
- **GuideClock on Roku:** no IANA zone database. The server's
  `offset_minutes` path (`SimpleTimeZone`) is reproducible; the
  named-`tz` path is **unknown** on Roku — if the server sends
  only a name, Roku needs its own name→offset handling, which
  will be wrong across DST boundaries the Android code gets
  right. Flagged, not solved here.
- **Cost of a build.** A full build schedules every channel for
  the window (and the refiller rebuilds for 8h). On Android this
  runs on `Dispatchers.Default`. On Roku it must run in a Task
  node; the warm-cache/preload design (§2) exists precisely so
  this cost is paid once, off the open path — keep the design,
  including the 600s freshness and the shared single fetch.
- **Simultaneous horizontal scroll** of ruler + every row is one
  shared scroll state in Compose. In SceneGraph this is a single
  clipped group translated by one offset — doable, but programme
  blocks are absolutely positioned children; virtualise rows
  (only ~a screenful of channels is visible) or the node count
  (channels × programmes) will not fit.
- **Artwork-derived viewer pins, mosaic tiles** are plain bitmap
  posters — portable. Presence polling (8s) and the favourites
  PUT are plain HTTP — portable.
- **Text entry** (filter dialog, Make-a-Channel name) needs the
  Roku keyboard dialog; the TV rule stands: never put a text
  field in the grid's D-pad path.
- **Playback coordinator**: all tune-ins hand it an
  `ActivePlayable`; Roku emits the play request to the shell's
  stub. The surfer/refiller hooks are coordinator contracts —
  the guide's side of them (§7.2) is in scope for the port, the
  player's side is not.
- The `fetchGuideChannels()` flat parse and
  `deleteSavedGuideChannel` exist in the client but are **not**
  part of this screen; do not build UI for them from this study.

## Deferred (not this milestone)

- **Playback coordinator** (incl. Live TV leave/heartbeat).
- **Guide editing beyond creation**: no rename / delete /
  reorder UI exists on this screen in Android (lineup editing
  lives elsewhere); nothing to port here.
