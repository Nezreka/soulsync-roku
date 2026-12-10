# Page study — Library hub (Movies / TV Shows / per-library pages)

Orientation for the port. The Android code governs; where this study
and the code disagree, the code wins. Base: Android main
`dece11dcae117ae8aa5eea50adb793068583615a` (app 0.8.4).

## Android sources

- `android/app/.../player/TvCinemaVideoBrowse.kt` — the hubs:
  `TvCinemaMoviesHub` and `TvCinemaTvHub` (shelf builders, card
  mapping) over the shared `TvCinemaBrowseScaffold` (header,
  backdrop stage, tab strip, the four modes, `TvBrowsePosterTile`,
  `TvCinemaPillTab`, `TvCinemaCollectionRow`, `TvCinemaGenreTile`).
- `android/app/.../player/VideoBrowseScreens.kt` — the wrappers:
  `MoviesScreen` / `TvScreen` fetch the video catalog + studio
  collections and hand the hub its page set; a per-library page is
  the same wrapper with `library` set (page title = the library's
  name, rows = that library's titles only). The main Movies / TV
  Shows pages hold every title whose library has **no page of its
  own** (libraryId null, or not an own-page library).
- `android/app/.../player/SmartFilters.kt` — the filter/sort model
  (`SmartFilter`, `SmartFilters.apply`, `movieFacts`, `showFacts`).
- `android/app/.../player/SmartFilterUi.kt` — `TvSmartFilterPills`,
  the pill row the LIBRARY mode shows.
- `android/core/player/.../PageShelves.kt` — `arrangedHub`: with no
  saved arrangement it returns the built shelves unchanged. The
  arrangement subsystem (page-layout fetch, the Customize pill,
  `PageRowsEditor`) is a separate milestone — see Deferred below.
- `android/core/player/.../PlayerApiClient.kt` — data endpoints:
  `fetchVideoCatalog` and `fetchCollections`.

## What it shows

One scaffold serves three destinations: **Movies**, **TV Shows**,
and **one page per video library** (the sidebar's library rows).
The page title is "Movies" / "TV Shows" / the library's own name.

Header (top strip, gutter 78dp, top 16dp): page title (20sp
ExtraBold), the total count label ("N films" for movies, "N
series" for shows — the page set's size, all copies; white 56%,
12sp), the mode tabs as pills — **Discover**, **All \<page
title\>**, **Collections**, **Genres** — and, in DISCOVER only, a
**Customize** pill (the arrangement editor; deferred). A clock
pill sits top-right ("h:mm a", refreshed every 15s).

An empty page set never reaches the hub: the wrapper shows its
empty page instead — "Nothing here yet" + "Movies show up here
once SoulSync has them in this library." (shows: "Shows appear
here once SoulSync has them in this library.").

Four modes (`TvBrowseMode`):

### DISCOVER (the default)

A shared backdrop stage over curated shelves. The stage shows the
**focused card's** backdrop (top-right, 74% × 66% of the screen;
backdrop w1280, else poster w780). Its text block sits bottom-left
in the stage (width 56%): logo (60dp tall, from the logos endpoint
keyed `kind:tmdbId`) or title (26sp ExtraBold, ≤2 lines), subtitle
(14.5sp SemiBold, white 90%), the chips line (chips joined "  ·  ",
12.5sp white 78%; rating amber; content-rating box), overview
(13sp, 2 lines), and a cast line (12sp, white 56%). Overview and
cast are **not** in the catalog: when focus settles on a card the
hub fetches its detail (`fetchMovieDetail` / `fetchShowDetail`)
and caches overview + the first 4 cast names. The Roku port
mirrors Home's standing enrichment pattern (one detail fetch in
flight, cached by `kind:id`; logos via `GET /api/player/logos`).
Android extracts an ambient color from the artwork and tints the
page with it — **Roku divergence:** the page sits on the profile
theme's canvas (the same standing divergence as Home's spotlight
stage). The stage takes ~39% of the height, the shelves ~61%.

Shelves are built over the **TitleCopies-folded** rows (one main
copy per title; the 4K copy is a separate row only in the grid).
Every shelf draws through one `pickUnique` pass: a title appears in
at most one shelf, phase-1 shelves seed the seen set. Shelf order
and rules (movie page; `movieScore` = rating clamped — ≥9.6 → 6.8,
>0 → raw, else 5.0 — plus 0.55 hasBackdrop, 0.35 hasPoster, 0.30
contentRating, 0.25 studio, 0.15 collection):

1. **New Releases** — year ≥ currentYear−1 and hasPoster; sort year
   desc, score desc, addedAt desc; take 20; needs ≥3. Subtitle
   "2025–2026" (the year range).
2. **Recently Added** — addedAt desc; take 20.
3. **Top 10 Highest Rated** — rating 7.2..9.5, hasBackdrop and
   hasPoster; score desc; take 10; rank badges 1..10; needs ≥3.
4. **Curated Collections** — studio collections with ≥1 member in
   the catalog; poster = the collection poster (unless it is a
   server collection-art path, then the first member poster, then
   the first member's poster w500); backdrop = first member's
   backdrop w1280; badge "★" when pinned; card subtitle "N films ·
   SoulSync Collection" ("film" when 1); shelf subtitle "N
   collections". Click → CollectionDetail.
5. **Critically Acclaimed** — 7.6..9.5, hasPoster; 18; needs ≥4;
   subtitle "★ 7.6+".
6. **Edge of Your Seat** — genre Thriller/Action/Sci-Fi/"Science
   Fiction", 6.8..9.5, hasPoster; 18; needs ≥4; subtitle "Action,
   Thriller & Sci-Fi".
7. **Feel-Good & Date Night** — Comedy/Romance/Family/Animation,
   6.8..9.5, hasPoster; 18; needs ≥4; subtitle "Comedy, Romance &
   Family".
8. **Quick Watches** — runtime 3600..6000s, 6.6..9.5, hasPoster;
   18; needs ≥4; subtitle "Under 100 minutes".
9. **Epic Cinema** — runtime ≥8100s, 6.8..9.5, hasPoster; 18;
   needs ≥4; subtitle "2h 15m+".
10. **Hidden Gems** — 7.3..9.5, year 2005..currentYear−3,
    hasPoster; 18; ≥4; subtitle "Modern favorites ★ 7.3+".
11. **Timeless Classics** — year 1970..2004, 7.0..9.5, hasPoster;
    18; ≥4; subtitle "1970–2004".

TV page (`showScore`: same rating clamp, +0.55 backdrop, +0.35
poster, +0.25 contentRating, +0.25 network, +0.15 episodeCount ≥6):

1. **New Episodes** — one card per show from the recent-episode
   groups (built straight from the groups; this shelf does **not**
   seed the uniqueness set, so a show can reappear in Recently
   Added). Card title = the episode's show title; subtitle = "N new
   episodes · latest S{s} • E{e}" when N>1, else "S{s} • E{e}" plus
   the episode title when it has one; chips = episode runtime +
   network; badge "N new" or "S{s}·E{e}"; poster = season poster
   w500 when the group has one else the show poster (w500);
   backdrop = the episode still (w1280) else the show backdrop
   (w1280). Click → ShowDetail with that group's **earliest**
   season + episode highlighted.
2. **Recently Added Series** — addedAt desc; 20.
3. **Top 10 Highest Rated Series** — 7.2..9.5, backdrop+poster; 10;
   rank badges; needs ≥3.
4. **Curated Collections** — as movies ("show"/"shows" wording);
   the TV shelf carries **no** subtitle.
5. **Weekend Binges · Limited Series** — episodeCount 2..12,
   6.8..9.5, hasPoster; 18; needs ≥4; subtitle "12 episodes or
   fewer".
6. **Deep Binges · 40+ Episodes** — episodeCount ≥40, 6.8..9.5,
   hasPoster; 18; needs ≥4; no subtitle.
7. **Best of {network}** — networks computed over **all** the
   page's shows (≥2 shows, size desc), top 4; shelf shows = that
   network's shows with posters, score desc, 18, through the
   uniqueness pass; shelf needs ≥3; subtitle = the network's
   **total** show count ("N series").
8. **Critically Acclaimed Series** — 7.8..9.5, hasPoster; 18;
   needs ≥4; subtitle "★ 7.8+".
9. **Comfort & Comedy Binges** — Comedy/Animation, 7.0..9.5,
   hasPoster; 18; needs ≥4; subtitle "Easy-watching laughs".
10. **Prestige Drama & Sci-Fi** — genre contains "Sci-Fi" or is
    Mystery/Crime/Drama, 7.2..9.5, hasPoster; 18; needs ≥4;
    subtitle "Gripping storytelling".

Card (`TvBrowseCard`): poster 132×196dp, shelf gap 14dp. Movie
chips: year (only when present), runtime from **seconds**
(`fmtRuntime`: null at ≤60s, "1h 5m" / "45m"), up to 2 genres
joined ", "; subtitle = studio. Show chips: year, "N eps" (only
when >0), up to 2 genres; subtitle = network. Rating text
"★ %.1f" when rating > 0; content rating boxed; overview only on
collection cards (the collection summary). Click → MovieDetail(id)
/ ShowDetail(id).

The browse tile is **poster-only**: a rank chip ("#N", top-left,
dark with an amber border) or the badge (top-left, black 72%)
rides the poster — no watched check and no progress bar (those
are Home's tiles, not this page's). Focus: scale 1.06 + white
2.5dp ring. The mode tabs and filter pills share one pill style:
focused = white with ink text; selected tab = accent at 30% with
an accent border; resting = black 34%.

### LIBRARY ("All Titles")

Filter bar: the active genre/group as a clearable pill
("{name} ✕") when one is selected, then the smart-filter pills,
then "N titles". Below, a poster grid (adaptive columns, min
116dp; tile = 132×196dp poster + the title under it, 12sp SemiBold
white 92%, one line).

The grid's base list is **all copies** of the page set (no
TitleCopies fold), then the selected genre (any genre equals,
case-insensitive) or selected group (movie: collection ?: studio;
show: network — compared case-insensitively), then
`SmartFilters.apply`. Facts per item: movies know their watch
state (watched from the catalog's place data; in-progress = not
watched and position > 0) and runtime minutes; shows carry neither
(watched/runtime are null, which the watch/length filters let
through or fail exactly as `SmartFilters.matches` defines):

- **Watch** (movies only — shows carry no watch facts): Any /
  Unwatched / In progress / Watched. Unwatched fails when watched
  or in-progress; In progress passes unknown (null) facts; Watched
  passes null facts.
- **Content ratings**: a set; an item passes when its rating is in
  the set (case-insensitive). (The TV pills never populate this
  set — it exists in the model only.)
- **Length** (movies only): Any / Under 90 min (0..90) / 90 min to
  2 hours (90..120) / Over 2 hours (120..∞); minutes =
  runtimeSeconds/60; an item with no runtime fails any band but Any.
  Bounds: `min ≤ m < max`.
- **Min rating**: steps null, 6, 7, 8, 9; rating defaults to 0.
- **Studios / genres / decades**: sets, any-match case-insensitive;
  decade = (year/10)*10 for year > 0.
- **Sort**: Date added / Title / Release year / Rating / Length /
  Random, with a direction. Title sorts by its sort title (trimmed,
  lowercased, leading "the "/"a "/"an " stripped when longer).
  Added/Year/Rating/Runtime sort with missing values (≤0 or null)
  **always last, in both directions**. Random = splitmix64 hash of
  (stableId xor seed), ascending. Default direction: descending
  for everything except Title.

The pills step on each press: Sort cycles the sort keys (a new key
takes its default direction and a fresh random seed); the direction
pill toggles (on Random it reads "Shuffle again" and reseeds); the
Watched pill shows only when some item knows its watch state; the
Decade pill only when more than one decade exists (cycles
[Any] + decades desc, sets a single-decade set); the Rating pill
cycles Any/6+/7+/8+/9+; the Length pill only when watch state is
known. **Clear filters** appears when any filter is active and
clears only the filter fields — sort, direction, and seed survive.

### COLLECTIONS

Full-width rows (radius 16dp, black 36%, focused = white with ink
text): a strip of up to 4 posters (46×68dp each, gap 6dp) + title
(16sp Bold; a pinned studio collection's title is prefixed "★ ")
+ subtitle (12.5sp). Studio rows read "{all members} titles ·
SoulSync Collection" and open CollectionDetail; their posters are
the collection's own poster (when it isn't a server collection-art
path) followed by member posters, deduped. Named groups
(movie: collection-name groups over the **folded** rows with ≥2
members, largest first; shows: the networks map) read "N films" /
"N series" (the group's size) and switch to LIBRARY mode with that
group selected.

### GENRES

Tiles (adaptive min 176dp → 5 across; padding 18dp, radius 16dp,
black 38%, focused white): genre name (17sp ExtraBold) + "N
titles" (12.5sp). Genres ordered by count desc — movies count over
the **folded** rows, shows over all the page's shows. Click →
LIBRARY mode with that genre selected.

Switching to a non-LIBRARY mode clears the selected genre/group.
The LIBRARY grid itself is adaptive min 116dp → **7 columns**
across the content width; tiles keep the fixed 132×196dp poster
with the title caption under it.

## Where the data comes from

`GET /api/player/video-catalog` (`fetchVideoCatalog`) — the same
payload Home loads (the Roku port's `hmDecodeCatalog`) — plus
`GET /api/player/collections` (`fetchCollections`, studio
collections filtered: movies keep `media_type == "movie"`, shows
keep `!= "movie"`). The catalog's own place data carries each
movie's watched state and position. A 401 whose body carries
`device_token_invalid` / `device_pick_expired` unpairs (the
shell's standing rule); the screen surfaces that as
`deviceRevoked` like Home does.

## Focus and keys

- Focus memory is keyed `"browse:<pageTitle>"` (`TvFocusMemory`):
  leaving for a detail page and coming back restores the shelf,
  card, and mode anchor.
- The page opens on the first shelf's first card (DISCOVER) — the
  stage follows focus.
- Left at a row's first card opens the sidebar (the shell's
  shuttle); Back pops the shell's stack (detail → hub → …), and at
  the hub itself Back leaves to Home (the shell's rule for
  top-level pages).
- The tab pills, the Customize pill, the filter pills, and the
  clear-selection pill are all focusable stops above the shelves /
  grid.

## Roku mapping notes

- One `LibraryScreen` component serves all three destinations,
  parameterized by kind ("movie" / "show") and an optional library
  id — the same one-scaffold shape as Android.
- Rendering follows Home's tile family: shelves of poster tiles
  with a vertical window (focus scrolls the window), the grid is a
  windowed column of tile rows. Poster 197×294 (132×196dp at the
  port's 1.5× TV scale), shelf gap 21.
- The spotlight stage mirrors Home's: backdrop top-right, logo or
  title, chips, overview on the theme canvas.

## Deferred (marked in code)

- **Page-row arrangement**: the Customize pill, the page-layout
  fetch (`GET /api/player/page-layout?page=`), and the rows editor
  are their own subsystem (the same family as Home's layout
  editor). `arrangedHub` with no arrangement returns the built
  order, which is what this milestone renders. The Customize pill
  is not drawn.
- CollectionDetail is a later milestone: collection cards emit the
  same navigate request Home's do, and the shell stub-routes it.

## Screenshot-pair notes

Compare against the Android TV Movies page: header (title + count
+ tabs + clock), spotlight backdrop position and size, shelf order
and titles, card size and 2:3 ratio, focus ring + scale, rank
badges on Top 10, the All Movies grid density and captions, the
filter pill row, genre tile grid. Same for TV Shows and one
per-library page (title = library name, count = that library's
titles only).
