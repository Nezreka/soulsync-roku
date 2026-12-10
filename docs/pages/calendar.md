# Page study — Calendar (Release Calendar)

Orientation for the port. The Android code governs; where this study
and the code disagree, the code wins. Base: Android main
`dece11dcae117ae8aa5eea50adb793068583615a` (app 0.8.4).

## Android sources

- `android/app/.../player/CalendarScreen.kt` (1,600 lines) —
  `CalendarScreen` (line 239), the shared load / merge / filter /
  request logic, the phone body (Schedule + Cards), the tiles
  (`ManagerStyleTile`, 893; `CalendarVisualCard`, 1054;
  `DayStateBar`, 1028) and the two detail modals
  (`CalendarEpisodeModal`, 1160; `CalendarMovieModal`, 1422).
- `android/app/.../player/TvCinemaCalendar.kt` (1,146 lines) —
  `TvCinemaCalendar` (line 107), the **TV body** the Roku port
  builds; `TvCinemaCalendarCard` (750), `TvCalDayPill` (901),
  `TvCalChipPill` (978), `TvCalIconPill` (1021),
  `TvCalFilterChip` (1047), and its own status/date/time helpers
  (1091–1146).
- `android/app/.../player/PlayerDestination.kt:9` —
  `PlayerDestination.Calendar` (a `data object`, no payload);
  also reached from a notification route (`NotificationRoutes.kt:28`:
  `"calendar" -> PlayerDestination.Calendar`).
- `android/core/player/.../PlayerApiClient.kt` —
  `fetchVideoCalendar` (:1442), `fetchVideoCalendarFollowed`
  (:1457), `fetchVideoRequestOptions` (:2029),
  `requestVideoTitle` (:2039), `fetchLogos` (:1809).
- `android/core/player/.../PlayerModels.kt` — `CalendarEpisode`
  (:881), `CalendarMovie` (:932), `VideoCalendarResponse` (:961),
  `VideoCalendarFollowedEnvelope` (:971), `VideoRequestModes`
  (:2008, a plain — not `@Serializable` — data class built by
  hand in the client), `VideoRequestPayload` (:2031).

## Destinations

- Sidebar **Calendar** → `PlayerDestination.Calendar` →
  `CalendarScreen(api, onNavigate, onDeviceRevoked, coordinator)`.
- Out of the calendar (from the modals only, §6):
  episode → `PlayerDestination.ShowDetail(showId, initialSeason,
  highlightEpisode)`; movie → `PlayerDestination.MovieDetail(movieId)`.
  Cards/tiles themselves open the modal, never a detail page
  directly, and **nothing on this screen plays anything** — the
  modal's "Go to episode" button is a navigation, despite its
  Play icon.

## 1. What the screen is

A 7-day release calendar: TV episodes airing and movies releasing
on each day, each tagged with an acquisition state (`acq`) — in
the library, downloading, wanted, missing, or upcoming — merged
from the profile's watchlist-scope calendar plus every followed
show. Missing, already-aired items can be requested / downloaded
from the screen when the server's request mode allows it.

`CalendarScreen` is a shell: it owns the load, the week state,
the request state, and both modals. The body branches on
`LocalIsTv`:

- **TV (the Roku form):** `TvCinemaCalendar` — a cinema layout
  (§5), used only when `isTv && coordinator != null`. If a TV
  has no coordinator, it falls through to the phone body.
- **Phone:** a Schedule/Cards list (§5.6, summary only).

The modals are shared: they are rendered by `CalendarScreen`
*outside* the branch, so the TV body opens the same two dialogs
(§6) by callback.

## 2. Where the data comes from

One load effect, keyed on `(api, weekStart, scopeMode)`
(CalendarScreen.kt:283), firing three concurrent reads:

| # | Endpoint | Client call | Returns |
|---|---|---|---|
| 1 | `GET /api/video/calendar?start=<yyyy-MM-dd>&days=7&scope=<scopeMode>` | `fetchVideoCalendar(start = weekStart, days = 7, scope = scopeMode)` :1442 | `VideoCalendarResponse` (episodes + movies + the server's `today`) |
| 2 | `GET /api/video/calendar/followed?start=<yyyy-MM-dd>&days=7` | `fetchVideoCalendarFollowed(start = weekStart, days = 7)` :1457 | Envelope `episodes`: followed-show episodes (no scope parameter) |
| 3 | `GET /api/video/requests/options` | `fetchVideoRequestOptions()` :2029 | Hand-parsed: root `modes {movie, show, youtube}` → `VideoRequestModes`; a missing mode defaults `"none"` |

Writes and the TV-only read:

| # | Endpoint | Client call | Used for |
|---|---|---|---|
| 4 | `POST /api/video/requests` | `requestVideoTitle(...)` :2039 → `postVideoRequest` | Request/Get a missing episode or movie (§6.3) |
| 5 | `GET /api/player/logos?items=<comma-joined keys>` | `fetchLogos(items)` :1809 | **TV only:** TMDB wordmark logos for the spotlight (§5.3). Note the client truncates to the first **12** items per call (`items.take(12)`); the TV screen chunks its keys by 30 and calls once per chunk, so a chunk effectively contributes at most its first 12 keys. Port the behaviour, bug included, or flag it — do not silently "fix" it. |

Result handling in the load effect:

- `calRes` is `DeviceRevoked` → `onDeviceRevoked()`, load ends.
  (The other two results' DeviceRevoked is **not** checked.)
- `modeRes` Success → `requestMode = modes.show` if it is not
  `"none"`, else `modes.movie`. (`modes.youtube` is unused here.)
- Episodes = the calendar's episodes **plus** the followed
  episodes de-duplicated by `"<resolvedTmdbId>|<season>|<episode>"`
  — the calendar's own copy wins; a followed episode whose key is
  already present is dropped. Note the key stringifies a null
  TMDB id as `"null"`, so all TMDB-less episodes of the same
  season/episode numbers collide into one. Movies come only from
  result 1. There is no de-duplication of movies.
- `todayIso` = the response's `today` when non-blank; otherwise
  it keeps its previous value (initially the device-local today
  captured at first composition). All "aired / today" decisions
  use `todayIso`, i.e. the **server's** today once any load has
  succeeded.
- Any other failure (Error) of results 1–2 simply yields empty
  lists for that part. There is no error state and no retry
  (§7). `loading` is set true at the start of every effect run
  (every week shift / scope change reloads) and false at the end.

### 2.1 DTO field lists

Legend: **R** = no Kotlin default (key required for kotlinx
decoding); **D(x)** = `@Serializable` default used when absent.

**`VideoCalendarResponse`** (:961, all defaulted):
`today: String = ""`, `start: String = ""`, `end: String = ""`,
`days: Int = 14` (the client asks for 7; the DTO default is 14 —
the screen ignores `start`/`end`/`days` entirely and trusts its
own `weekStart` + 7),
`episodes: List<CalendarEpisode> = []`,
`movies: List<CalendarMovie> = []`.

**`CalendarEpisode`** (:881):
- R-none — every field has a default:
  `id: JsonPrimitive? = null` (a raw JSON primitive, string or
  number; `episodeIdInt = id.content.toIntOrNull()`),
  `show_id: Int? = null`, `show_title: String = ""`,
  `show_tmdb_id: Int? = null`, `tmdb_id: Int? = null`,
  `season_number: Int = 1`, `episode_number: Int = 1`,
  `title: String? = null`, `air_date: String = ""` (`yyyy-MM-dd`),
  `airs_time: String? = null` (`"HH:MM"`), `network: String? = null`,
  `still_url: String? = null`, `backdrop_url: String? = null`,
  `poster_url: String? = null`,
  `has_still: JsonPrimitive? = null`,
  `show_has_backdrop: JsonPrimitive? = null`,
  `overview: String? = null`,
  `runtime_minutes: Int? = null` (lenient-int serializer),
  `rating: Double? = null`, `show_year: Int? = null`,
  `show_status: String? = null`, `not_in_library: Boolean = false`,
  `acq: String = "upcoming"`, `progress: Double? = null`.
- Derived: `resolvedTmdbId = show_tmdb_id ?: tmdb_id`;
  `hasStillBool` ⇔ `has_still`'s content is `"true"` or `"1"`;
  `showHasBackdropBool` likewise. (They are `JsonPrimitive`s
  precisely so a JSON boolean, number, or string all parse.)

**`CalendarMovie`** (:932, all defaulted):
`id: Int? = null`, `movie_id: Int? = null`, `tmdb_id: Int = 0`,
`title: String = ""`, `year: Int? = null`, `date: String? = null`,
`type: String? = null`, `release_date: String? = null`,
`event_date: String? = null`, `event_kind: String? = null`,
`poster_url: String? = null`, `library_id: Int? = null`,
`acq: String = "upcoming"`, `progress: Double? = null`.
Derived (these, not the raw fields, drive everything):
`effectiveDate = date ?: eventDate ?: releaseDate ?: ""`,
`effectiveType = type ?: eventKind ?: "available"`,
`effectiveLibraryId = movieId ?: libraryId`.

**`VideoCalendarFollowedEnvelope`** (:971):
`episodes: List<CalendarEpisode> = []`.

**`VideoRequestModes`** (:2008, plain data class):
`movie: String = "none"`, `show: String = "none"`,
`youtube: String = "none"` — each `"download" | "ask" | "none"`.

**`VideoRequestPayload`** (:2031, the POST body, all from the
client call): `kind: String` (R), `tmdb_id: Int` (R),
`title: String` (R), `year: String? = null`,
`poster_url: String? = null`, `season: Int? = null`,
`episode: Int? = null`, `get: Boolean = false`.
The answer is decoded into the sealed `VideoRequestResult`
(`Got | Asked(already) | OnTheWay | Owned | Error(message)`) by
`postVideoRequest`; the calendar only tests
`result is MusicApiResult.Success` at the outer layer — see §6.3
for the exact (two-layer) success test the code performs.

### 2.2 Artwork (built URLs, `api.artwork.*`, PlayerArtwork.kt)

Episode card art (`calendarEpisodeArt`, CalendarScreen.kt:204;
the TV body inlines the same chain with widths) — first hit wins:

1. in library (`!not_in_library`) + `has_still` + a parseable
   episode id → `episodeStill(id)` =
   `<base>/api/video/poster/episode/<id>?w=<w>` (phone: default
   500; TV card: 780);
2. `still_url` → `artwork.resolve(still_url)`;
3. in library + `show_has_backdrop` + `show_id` →
   `showBackdrop(showId)` = `<base>/api/video/backdrop/show/<id>?w=<w>`
   (TV card: 1280);
4. `backdrop_url` → `resolve(backdrop_url)`;
5. in library + `show_id` → `showPoster(showId)` =
   `<base>/api/video/poster/show/<id>?w=<w>` (TV: 500);
6. `poster_url` → `resolve(poster_url)`; else null.

Episode backdrop (`calendarEpisodeBackdrop`, :216): step 3, then
step 4, else the card-art chain. Movie art
(`calendarMovieArt`, :223): `effectiveLibraryId != null` →
`movieBackdrop(libId)` = `<base>/api/video/backdrop/movie/<id>?w=<w>`
(TV: 1280); else `resolve(poster_url)`; else null.
`resolve()` passes absolute URLs through (with YouTube-thumbnail
normalisation) and prefixes relative ones with the base; TV
widths are scaled 1.5× by `PlayerArtwork.largeScreen` on top of
the widths above.

## 3. Range, grouping, sorting, filters

### 3.1 The window

- Dates are `yyyy-MM-dd` strings, compared **lexicographically**
  (which is chronological for this format) and manipulated with
  device-local `Calendar` arithmetic (`addCalendarDays`,
  CalendarScreen.kt:157). There is no server clock object here
  (contrast the Guide's `GuideClock`); the only server input is
  the response's `today`.
- Initial state: `todayDefault` = device-local today at first
  composition; `weekStart = today − 5 days`; `selectedDay =
  today` (not null). The window is therefore
  **[today−5, today+1]** — "5 days look-behind + Today + 1 day
  look-ahead" — **not** a calendar week. `weekStartIso` (:165,
  Sunday-start) is defined but **never called** by either body;
  do not use it.
- Navigation: previous/next week shift `weekStart` by **∓7 / ±7
  days** and set `selectedDay = null` (whole window). **Today**
  resets `weekStart = todayIso − 5`, `selectedDay = todayIso`.
  There are no bounds on shifting — any week can be loaded, and
  each shift refetches (§2).
- `weekDays` = the 7 dates `weekStart … weekStart+6`.
- Range labels: phone `formatRangeLabel` = `"<MMM d> – <MMM d>"`
  over `weekStart … weekStart+6`; TV `tvCalRangeLabel` is the
  same computation. Day heading (phone) = `"EEEE, MMM d"`;
  strip day = weekday `"EEE"` (or `"Today"`) + day-of-month.

### 3.2 Entries and ordering

- `CalendarEntry` (CalendarScreen.kt:84) wraps an episode
  (`dateKey = airDate`, `acq = ep.acq`) or a movie
  (`dateKey = effectiveDate`, `acq = movie.acq`).
- `allEntries` = episodes + movies, sorted by `dateKey`
  **only** (a stable sort: within a day, episodes keep load
  order — calendar-then-followed — and all episodes precede all
  movies in the pre-sort list). Grouping is `groupBy { dateKey }`.
- **Phone body ordering within a day** (this is presentation,
  not `allEntries` order): movies first (in group order), then
  episodes sorted by `parseAirMins(airs_time)` ascending with an
  unparseable/missing time as 9999, grouped under time bands.
- **TV body ordering**: cards are built as episodes-then-movies,
  then sorted by `dateKey`, then by `timeLabel` **as a string**
  (`"ZZ"` when null — so movies, whose time is null, sort last
  within a day, and `"10 PM"` sorts before `"9 PM"` because the
  comparison is lexicographic on the formatted 12-hour label,
  not chronological). Port as-is; it is observable.
- Entries whose date falls outside `weekDays` are still loaded
  and counted in the filter counts (§3.3) and in the TV
  "All 7 Days" count, but they appear in **no** day group: the
  phone body iterates `weekDays`, and the TV day filter matches
  `dateKey == selectedDay` or, for All, every item — **except**
  TV's All view does show out-of-window items, because its
  `visibleItems` filters only by day-equality when a day is
  selected. Phone/TV differ here; see §5.5.

### 3.3 Filters and counts

Phone filter enum `CalendarFilter` (:100): `ALL "All"`,
`OWNED "In library"`, `WISHLIST "Wanted"`, `MISSING "Missing"`,
`UPCOMING "Upcoming"`. TV filter keys are the same five as
strings, with labels `All / Ready / Missing / Wanted / Upcoming`
(note: TV calls `owned` **"Ready"** where the phone calls it
"In library").

Filter predicate (identical both bodies):

- ALL → everything;
- OWNED → `acq == "owned"`;
- WISHLIST → `acq == "wishlist" || acq == "downloading"`;
- MISSING → `acq == "missing"`;
- UPCOMING → `acq == "upcoming"`.

Any other `acq` string (the DTO default is `"upcoming"`, but the
server may send anything) is matched by **no** filter except ALL,
and its label/colour fall through to the upcoming treatment (§4).
Counts shown on the phone chips are computed over **all**
entries (unfiltered by day): `countAll`, `countOwned`,
`countWish` (wishlist+downloading), `countMissing`,
`countUpcoming`, by the same predicates. The TV chips show no
counts; the TV count summary counts the *visible* items (§5.4).

Phone chip toggle: tapping the active non-All chip resets the
filter to ALL; tapping All while All is active is a no-op.
TV chips simply set `filterKey`.

### 3.4 Scope

`scopeMode` starts `"watchlist"`; the toggle offers
`"watchlist" → "Watchlist"` and `"all" → "All"` (phone labels;
the load passes the key verbatim as the `scope` query parameter).
**The TV body has no scope control** — a TV user cannot change
it; it stays at whatever the shell state holds (`"watchlist"`
from a cold start), and changing it on the phone body is the
only way it ever moves. The followed-episodes read (endpoint 2)
has no scope at all and is always merged in.

### 3.5 Day selection

`selectedDay: String?` — null means the whole window. Tapping a
day pill/strip day selects it; tapping the selected day again
deselects to null. Phone: `visibleDays` = `[selectedDay]` when
it is in `weekDays`, else the `weekDays` that have at least one
**filtered** entry. TV auto-deselect: after a load finishes, if
a day is selected, items exist, and **none** falls on the
selected day, `onSelectDay(null)` fires (TvCinemaCalendar.kt,
`LaunchedEffect(loading, allItems.size, weekStart)`) — the TV
calendar never sits on an empty selected day when the week has
anything at all. The phone body has no such effect (it shows
the empty state, §7).

## 4. Acquisition states (exact)

`acqColor` (CalendarScreen.kt:108) / `tvCalStatusColor`
(TvCinemaCalendar.kt:1091) — identical values:

| `acq` | Colour | Phone label (`acqLabel` :116) | TV label (`tvCalStatusLabel` :1099) | TV card short label |
|---|---|---|---|---|
| `"owned"` | `0xFF22C55E` green | `"In library"` | `"In Library"` | `"Ready"` |
| `"downloading"` | `0xFF38BDF8` sky | `"<progress.toInt()>%"` when progress non-null, else `"Downloading"` | `"Downloading <n>%"` / `"Downloading"` | `"<n>%"` / `"DL"` |
| `"wishlist"` | `0xFF818CF8` indigo | `"Wanted"` | `"Wanted"` | `"Wanted"` |
| `"missing"` | `0xFFF59E0B` amber | `"Missing"` | `"Missing"` | `"Missing"` |
| anything else (incl. `"upcoming"`) | `0xFF94A3B8` slate | `"Upcoming"` | `"Upcoming"` | `"Soon"` |

Notes: `progress` is a `Double?` in percent units as sent (the
labels truncate with `toInt()`; nothing clamps it). "Upcoming"
is drawn as a hollow dot/ring; the others as a filled dot.
After a successful request (§6.3) the item's **effective** acq
becomes `"wishlist"` for display (label "Wanted", indigo)
without any refetch.

**Time formatting** (`parseAirMins` :125, `formatAirTime12h`
:133; TV duplicates as `tvCalFormatTime` :1134): parse
`"HH:MM"` by splitting on `:` (hour required, minutes default
0; unparseable → null). 12-hour form: `"<h> AM/PM"` on the hour,
else `"<h>:<mm> PM"` (zero-padded minutes). Phone time bands
(`timeBandLabel` :146): hour < 12 `"MORNING"`, < 17
`"AFTERNOON"`, < 22 `"PRIME TIME"`, else `"LATE NIGHT"`;
no time → `"ANYTIME"`. Band display order is fixed:
MORNING, AFTERNOON, PRIME TIME, LATE NIGHT, ANYTIME.

**Day state bar** (`DayStateBar`, phone :1028; the TV day pill
uses up to 3 distinct status dots instead): a 3dp segmented bar
whose segments are the day's items counted in the fixed order
owned, downloading, wishlist, missing, upcoming, each segment
weighted by its count (upcoming drawn white 18%).

## 5. The TV body (`TvCinemaCalendar`) — the Roku form

Signature (TvCinemaCalendar.kt:107): it receives `api`,
`coordinator` (non-null `PlaybackCoordinator`), `weekStart`,
`todayIso`, `weekDays`, `selectedDay`, `loading`, `episodes`,
`movies`, and callbacks `onSelectDay`, `onShiftWeek(±7)`,
`onJumpToday`, `onOpenEpisodeModal`, `onOpenMovieModal`. All
filter state is **local** to the TV body (`filterKey`, starts
`"all"`); week/scope state lives in the shell (§3).

### 5.1 Card model

Episodes and movies are flattened to `TvCalendarCardItem`
(:90): `{key, title, subtitle, dateKey, dateLabel, timeLabel,
networkOrStudio, runtimeLabel, ratingText, overview, acq,
progress, cardArtUrl, backdropUrl, logoKey, isMovie, onClick}`.

- Episode: key `"ep-<resolvedTmdbId ?: showId>-<s>-<e>-<airDate>"`;
  title = `showTitle`, blank → `"Episode"`; subtitle =
  `"S<s> • E<e>[ · <episode title>]"` (note the `•` here vs the
  phone's `·`-joined `"S<s> · E<e>"` meta); dateLabel =
  `"Today"` or `"EEE, MMM d"`; timeLabel as §4; networkOrStudio
  = network; runtimeLabel = `"<runtime_minutes>m"` when > 0;
  ratingText = `"★ <rating, 1dp>"` when > 0; overview passed
  through; logoKey = `"show:<resolvedTmdbId>"` when non-null.
- Movie: key `"mov-<tmdbId>-<effectiveDate>"`; subtitle =
  `"<release label>[ · <year>]"` where the label maps
  `effectiveType`: `"digital" → "Digital Release"`,
  `"theatrical" | "in_cinemas" → "In Theaters"`,
  `"physical" → "Physical Release"`, else `"Movie Release"`
  (so the phone's `"cinema"` type is **not** special-cased here —
  the phone modal/tile say `"In cinemas"` for
  `effectiveType == "cinema"` and `"Home release"` otherwise;
  the two bodies genuinely label the same movie differently);
  timeLabel / networkOrStudio / runtimeLabel / ratingText /
  overview are all null; logoKey = `"movie:<tmdbId>"` when
  `tmdbId > 0`.

### 5.2 Layout

Full-bleed cinema layout over an **ambient colour** (§5.3):

1. **Backdrop**: the active item's backdrop (else its card art),
   top-right, 74% width × 64% height, cross-faded
   (360ms in / 240ms out) at 1280×720, under horizontal +
   vertical feathering gradients into the ambient colour.
2. **Spotlight stage** (top 43%, left inset 78dp): for the
   active item — a status pill (dot + uppercase TV status
   label), a when-line `"<dateLabel> · <timeLabel> ·
   <network>"` (non-null parts), the TMDB wordmark logo (60dp
   high) when one was fetched, else the title at 30sp; the
   subtitle; runtime/rating in amber (`0xFFFBBF24`); the
   overview, ≤ 2 lines. With **no items at all** the stage
   instead shows `"Release Calendar"` (30sp) and
   `"Track upcoming episodes, new drops, and missing releases across your watchlist."`
3. **Day ribbon row**: `‹` icon pill (previous week), an
   `"All 7 Days"` chip with the **total** item count, the 7 day
   pills (weekday uppercase — `"TODAY"` for today — day number,
   and up to 3 distinct status dots for that day's items; the
   pill also carries the day's count in its model but the pill
   composable does not render the number), `›` icon pill (next
   week), and a `"Today"` chip (jump). All inside a custom
   `BringIntoViewSpec` that keeps the focused pill clear of a
   78dp left clearance and a 32dp right margin.
4. **Filter row**: left, the heading — `tvCalFormatDate(selectedDay)`
   when a day is selected, else the range label — plus
   `"· <n> release(s)"` (visible items, singular `"release"`
   only for exactly 1); right, the five filter chips (§3.3)
   with status dots (All has none).
5. **Release shelf** (bottom 36%): a `LazyRow` of 248×142dp
   16:9-ish cards (§5.4), or the loading / empty row (§7).
6. **Top-right HUD**: the shell's mini music player when the
   coordinator has a non-video active item, and a live clock
   pill (`h:mm a`, refreshed every 15s).

Vertical weights: spotlight 0.43, shelf 0.36, the ribbon/filter
block takes the remainder.

### 5.3 Spotlight focus, ambient colour, logos

- The spotlight follows **settled** focus (`rememberSettledFocus`
  — focus must rest, not merely pass) over the shelf cards.
  `activeItem` = the focused item if it is still visible, else
  the first visible item, else the first item overall.
- **Ambient colour**: extracted from the active item's art on
  the device (a 48px decode → `extractCinemaAmbientColor`),
  cached per art URL, animated over 480ms; the starting colour
  is `0xFF151326`. **This is a Roku divergence — see §8.**
- **Logos**: on every change of the item list, all distinct
  `logoKey`s not already fetched are requested in chunks of 30
  via `fetchLogos` (§2 #5); answers are `artwork.resolve`d and
  stored in a session map. A logo that fails to load falls back
  to the title text (the spotlight's image `error` slot).

### 5.4 Cards

`TvCinemaCalendarCard` (248×142dp): full-bleed card art
(`SoulSyncArtwork`, fallback icon Movie/Tv), a lower-third
scrim, a top-left status pill (dot + the short label from §4),
a top-right badge — when viewing All 7 Days:
`"<dateLabel before the comma> · <timeLabel>"`, else just the
time label (omitted when blank) — and the title + subtitle at
the bottom. Focus: scale 1.055, white 2.5dp border, shadow;
unfocused: 1dp white-10% border. Click → the item's modal (§6).
The first card carries `firstCardFocus`: 80ms after loading
finishes with non-empty visible items, focus is requested
there. **Focus starts on the first card, not on the day ribbon.**

### 5.5 TV vs phone divergences inside Android itself

Keep these straight; the Roku port follows the **TV** column:

| Behaviour | TV (`TvCinemaCalendar`) | Phone (`CalendarScreen` body) |
|---|---|---|
| View modes | none (always the shelf) | `Schedule` / `Cards` toggle (`CalViewMode`) |
| Scope toggle | **absent** | Watchlist / All |
| Own filter state | local `filterKey`, starts `"all"` | shell `filter`, starts ALL |
| `owned` filter label | `"Ready"` (chip), `"In Library"` (spotlight pill) | `"In library"` |
| Empty selected day | auto-deselects to All (§3.5) | shows `"Nothing airs"` |
| Out-of-window items in All view | shown (no day gate) | hidden (iterates `weekDays`) |
| Movie release label | §5.1 mapping (`"In Theaters"` etc.) | `"In cinemas"` / `"Home release"` |
| Within-day order | date, then time **string** | movies first, then episodes by air minutes, banded |
| Request/Get buttons | **none in the body** — requests happen only in the modals (§6) | on tiles/cards as well as modals |
| Logos, ambient colour, clock pill | yes | no |

### 5.6 The phone body (summary, for completeness)

Header: title `"Recent & Tomorrow"` when `weekStart` is the
initial window, else `"Calendar"`, with the range label under
it; prev / `"Today"` / next controls; Schedule|Cards toggle;
Watchlist|All toggle; filter chips with counts (§3.3); a 7-day
strip (an `"All"` cell with the filtered count, then per-day
cells with count and a `DayStateBar`). Days render as sections:
day heading + TODAY badge + item count + state bar; movies as
tiles/cards, episodes banded (§4). Schedule tile
(`ManagerStyleTile`): 3.5dp left status stripe, title, meta,
`● <label>` right, and the request row when applicable (§6.3).
Cards view (`CalendarVisualCard`): 16:9 art, a code badge
(`"MOVIE"` or `"S<s>E<e>"`), status pill top-right, title block
and a compact request button. This body is **not** ported to
Roku except where the modals/tiles define shared copy.

## 6. Actions

There is **no play, no remind, and no record action** on this
screen. The actions are: open a modal, request/get a missing
item, and navigate from a modal to a detail page.

### 6.1 Open a modal

Every card/tile/card-item click sets `modalEpisode` or
`modalMovie` in the shell. The modals are dialogs
(`usePlatformDefaultWidth = false`, 22dp corners) with a
backdrop hero, a Close (×) button, and `onDismissRequest` =
dismiss. Back / dismiss clears the modal state; nothing else
changes.

### 6.2 The modals (shared by both bodies)

**Episode modal** (`CalendarEpisodeModal`, :1160):
backdrop = `calendarEpisodeBackdrop`; eyebrow =
`"<network> · <show_year> · <show_status>"` (non-null/non-blank
parts, uppercased); title = `showTitle`; still (126dp 16:9)
beside `"S<s> · E<e>"`, the episode title (blank →
`"Episode <e>"`), and `"<EEEE, MMM d> · <time12 or "Anytime">"[ · Today]"`;
a status pill (§4, using the effective acq), `"<runtime> min"`
when > 0, `"★ <rating 1dp>"` when > 0; synopsis =
`overview`, blank → `"No episode synopsis yet."`. Footer (§6.3
for the request side) plus, when an open-show target exists,
**"Go to episode"** (when `acq == "owned"`) or **"Open show"**
as the primary button, or an outlined **"Open show"** when the
request button is primary.

**Movie modal** (`CalendarMovieModal`, :1422):
art = `calendarMovieArt`; eyebrow =
`"<"In cinemas" if effectiveType == "cinema" else "Home release"> · <year>"`
uppercased; title; date line = the formatted `effectiveDate`
heading (+ `" · Today"`), or `"TBA"` when `effectiveDate` is
blank; a status pill. Footer: request side (§6.3) plus
**"Open movie"** when an open target exists.

### 6.3 Request / Get a missing item

Gating, computed identically for tiles, cards, TV-spawned
modals, everywhere:

- `requestMode` (§2): `canRequest ⇔ requestMode ∈ {"download",
  "ask"}`; `requestVerb = "Get"` when `"download"`, else
  `"Request"`.
- Per item: `showRequest ⇔ canRequest && aired && acq ==
  "missing" && <has TMDB id>`, where `aired ⇔ date <= todayIso`
  (string compare; episode: `airDate`, movie: `effectiveDate` —
  note a movie with a blank effective date therefore counts as
  aired), and the TMDB test is `resolvedTmdbId != null` for an
  episode, `tmdbId > 0` for a movie.
- Request state is a shell map keyed `"ep:<tmdb>:<s>:<e>"` /
  `"movie:<tmdbId>"` with values `"loading" | "done" | "error"`
  (absent = idle). It survives week changes (it is not keyed by
  week) and is never cleared by a reload.
- Firing (`requestEpisode` :322 / `requestMovie` :340): set
  `"loading"`, then `requestVideoTitle` —
  episode: `kind = "episode"`, `tmdbId = resolvedTmdbId`,
  `title = "<showTitle> · S<s>E<e>"`, `season`, `episode`,
  `get = (requestMode == "download")`;
  movie: `kind = "movie"`, `tmdbId`, `title`, `year =
  year?.toString()`, `get` likewise. (`posterUrl` is never sent.)
  Then `requestedKeys[key] = "done"` when the outer result is
  `MusicApiResult.Success`, else `"error"`. Note the layering:
  `requestVideoTitle` itself returns a `MusicApiResult<VideoRequestResult>`,
  so an in-band `VideoRequestResult.Error` inside a Success
  still reads as `"done"` here. Port the behaviour as written.
- Presentation by state:
  - Tiles/cards: idle → a `"<verb> now"` button (tile) /
    `"<verb>"` button (card); loading → the same button
    disabled, label `"…"`; done → the button is replaced by a
    green check + `"Added to wishlist"` and the item displays
    as wishlist (§4); error → the button returns to idle
    appearance (the state value `"error"` is stored but **no
    error copy exists anywhere** — a failed request looks
    exactly like never having tried).
  - Modals: idle → a primary `"<verb> episode"` /
    `"<verb> movie"` button; loading → disabled,
    `"Requesting…"` (even in Get mode — the copy does not
    switch); done → a green check + `"On wishlist"` (download
    mode) or `"Requested"` (ask mode), and the request button
    is gone.

### 6.4 Navigate to detail (exact payloads)

From the modals only, and the target exists only when:

- Episode: `onOpenShow` is non-null ⇔ `ep.showId != null &&
  !ep.notInLibrary`. It fires
  `onNavigate(PlayerDestination.ShowDetail(showId = sid,
  initialSeason = ep.seasonNumber, highlightEpisode =
  ep.episodeNumber))` and closes the modal first.
- Movie: `onOpenMovie` is non-null ⇔
  `movie.effectiveLibraryId != null` (`movie_id ?: library_id`).
  It fires `onNavigate(PlayerDestination.MovieDetail(movieId =
  effectiveLibraryId))` and closes the modal first.

An in-library item whose ids are missing simply has no open
button; there is no disabled state and no explanation copy.

## 7. Empty / error / loading states (exact copy)

- **TV loading**: a spinner + `"Loading releases…"` in the
  shelf area (the ribbon and spotlight still render; with no
  items the spotlight shows the §5.2 fallback heading).
- **TV empty** (loaded, filter/day yields nothing):
  a calendar icon + `"Nothing out on this day for this filter. Pick another day, or All 7 Days."`
  in the shelf area.
- **Phone loading**: `LoadingBox()` as the list's only item.
- **Phone empty**: a calendar icon, `"Nothing airs"` (16sp
  bold) and `"Try selecting All week or another filter."` —
  shown when there are no visible days or every visible day is
  empty under the current filter.
- **Errors**: there is **no** error UI for the calendar or
  followed reads — a failed load renders as an empty calendar.
  The only hard failure is `DeviceRevoked` from the main
  calendar read → `onDeviceRevoked()`. Request errors are
  silent (§6.3). Logo failures fall back to title text (§5.3).

## 8. Focus / keys (TV)

- Initial focus: the **first shelf card** (§5.4), requested
  80ms after loading completes with visible items. Nothing
  requests focus on the ribbon or filters at open.
- The spotlight follows settled card focus (§5.3) — moving
  quickly across the row does not thrash the backdrop.
- Day pills, chips, icon pills, and filter chips are plain
  `clickable` + `onFocusChanged` stops (they do not use
  `dpadFocusable`): focus inverts them (white background, ink
  text). Cards use `onFocusChanged` + scale/border (§5.4).
- The ribbon and the shelf are separate `LazyRow`s sharing the
  custom `BringIntoViewSpec` (§5.2 #3); vertical movement
  between ribbon → filter row → shelf is ordinary Compose focus
  search. Left at a row's start opens the sidebar (shell
  shuttle); Back pops the stack, or dismisses a modal first.
- The modals' buttons use `dpadFocusable`; the modal Close is a
  focusable icon button. No modal-specific initial-focus request
  exists in the code — **unknown:** which control Android
  actually lands on when a modal opens on TV; the Roku port
  should land on the primary action and note the choice as a
  port decision, not an Android fact.

## 9. Port notes (BrightScript / SceneGraph) — unknowns & divergences

- **Ambient colour extraction cannot be done the Android way.**
  Android decodes the active item's bitmap at 48px and extracts
  a colour (`extractCinemaAmbientColor`). SceneGraph cannot
  sample bitmap pixels. Standing divergence (same as the
  listening/detail pages): sit the TV calendar on the theme
  canvas with the art drawn faded/feathered, and **flag it** —
  do not invent a colour picker. The feathering gradients
  themselves are portable (they are just gradient overlays over
  the backdrop, tinted by the ambient colour on Android; on
  Roku, tint by the theme canvas colour).
- **TMDB wordmark logos** are plain image fetches (§2 #5) —
  portable, including the chunk-30 / take-12 quirk, which the
  port should reproduce or explicitly flag.
- **Date handling**: all arithmetic is device-local
  `yyyy-MM-dd` string/calendar work — portable in BrightScript
  (`roDateTime`), but note the asymmetry with the Guide: the
  calendar's "today" is the **server's** `today` from the
  response once loaded, while week arithmetic stays
  device-local. Keep both exactly; do not "unify" them with the
  GuideClock.
- **The request flow** is a single POST (§6.3) — portable. The
  `"error"` state with no visible difference is intentional
  porting fidelity, not a bug to fix in passing.
- **Playback coordinator**: the TV body requires one only to
  read `activeItem` for the mini-player HUD and to satisfy the
  branch condition (§1). No calendar action touches playback.
  Roku: the shell stub satisfies both.
- **No warm cache**: unlike the Guide, the calendar keeps
  nothing between visits — every entry and every week/scope
  change is a fresh 3-read load. Port as-is.

## Deferred (not this milestone)

- Nothing on this screen is deferred by the screen itself; the
  detail pages it navigates to (`ShowDetail`, `MovieDetail`)
  are their own studies.
