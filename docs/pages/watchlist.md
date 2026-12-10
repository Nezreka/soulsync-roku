# Page study — Watchlist

Orientation for the port. The Android code governs; where this study
and the code disagree, the code wins. Base: Android main
`dece11dcae117ae8aa5eea50adb793068583615a` (app 0.8.4).

## Android sources

- `android/app/.../player/GuideWatchlistWatchingScreens.kt` —
  `WatchlistScreen` (lines 95–278; the same file also holds the
  Guide and Search screens, which are separate studies).
- `android/app/.../player/WatchlistMenu.kt` — `WatchlistMenu`, the
  card-menu add/remove rule other pages use (this page itself does
  not use it; see Actions).
- `android/app/.../player/PlayerShell.kt` — routing
  (`PlayerDestination.Watchlist`, line 2764) and the sidebar item
  (line 2385).
- `android/core/player/.../PlayerApiClient.kt` — `fetchWatchlist`
  (836), `removeFromWatchlist` (854), `addToWatchlist` (841, used
  by other pages, not this one), `fetchVideoCatalog` (239).
- `android/core/player/.../PlayerModels.kt` — `WatchlistItem`
  (1410), `WatchlistEnvelope` (2609), `WatchlistPutRequest`
  (2680), `ProgressMeta` (16), `VideoCatalog` (310).

## Destinations

- Sidebar **Watchlist** (Bookmark icon) → `WatchlistScreen`. The
  sidebar item is hidden for guest profiles
  (`!LocalIsGuest.current`, PlayerShell.kt:2385) and when the
  profile's nav prefs hide `/player/watchlist`.
- A movie card/row → `PlayerDestination.MovieDetail(id)`.
- A show card/row → `PlayerDestination.ShowDetail(id)`.
- A **YouTube** item has **no click action at all** — neither the
  grid card nor the list row navigates anywhere for
  `item_type == "youtube"` (the `onClick` body only handles
  `"movie"` and `"show"` with a parseable Int id). An item of any
  other type, or with a non-numeric id, is likewise inert. Flag
  for the port: reproduce the dead click, do not invent a YouTube
  destination.

## The page

One screen, two layouts over the same filtered list. TV gets a
radial-gradient backdrop (accent at 0.12 alpha → Ink) the phone
does not.

1. **Header + kind tabs** (`BrowseHeaderAndTabs`, title
   **"Watchlist"**). Tabs are built from the loaded items, in this
   order, each present only when its count is > 0 (except All,
   always present):
   - `"all"` → **"All \<N\>"** (N = total items)
   - `"movie"` → **"Movies \<N\>"**
   - `"show"` → **"TV \<N\>"**
   - `"youtube"` → **"YouTube \<N\>"**

   Counts are exact `items.count { it.itemType == … }` over the
   unfiltered list.
2. **Sort + view row**: two `FilterChip`s — **"Recently added"**
   (selected when `sortByTitle == false`) and **"A to Z"** — and a
   text button at the right that toggles the layout; its label
   names the layout it switches *to*: **"List"** while in grid
   view, **"Grid"** while in list view. Defaults on entry:
   filter `"all"`, sort = Recently added, layout = **grid**. All
   three are plain `remember` state: they reset when the screen is
   recreated.
3. **Grid view** (`LazyVerticalGrid`, adaptive columns, min cell
   148dp TV / 116dp phone; start padding 78dp TV / 16dp phone):
   `PosterCard`s keyed `"<itemType>:<itemId>"`. Card title =
   resolved title (below), subtitle = the item type with its first
   letter upper-cased (`"Movie"`, `"Show"`, `"Youtube"` — note:
   `"youtube"` becomes **"Youtube"**, not "YouTube").
4. **List view** (`LazyColumn`): `CompactMediaListRow`s with the
   same title/subtitle/art, plus a trailing delete `IconButton`
   (trash icon, content description **"Remove"**) — **the only
   remove control on the page**. The grid has no remove affordance
   and no long-press menu on this page.

States: while the first load runs and there are no items,
`LoadingBox`. After load, an empty list →
`EmptyPage("Watchlist", "Nothing saved yet", "Press Watchlist on
any movie or show and it waits here for later.")`.
`DeviceRevoked` from the watchlist fetch → `onDeviceRevoked()`.

**Error quirk (flag, do not fix silently):** a fetch `Error` is
swallowed (`is MusicApiResult.Error -> Unit`). If the list was
empty, the screen then shows the "Nothing saved yet" empty page —
a load failure is indistinguishable from an empty watchlist.
There is no retry UI on this page.

## Where the data comes from

- `GET /api/player/watchlist` — `fetchWatchlist`
  (PlayerApiClient.kt:836) → the envelope's `items` list of
  `WatchlistItem`. Called once on entry (`LaunchedEffect(api)`);
  **no polling, no refresh** while the page sits open.
- `GET /api/player/video-catalog` — `fetchVideoCatalog`, fired in
  parallel on entry **only if** the current catalog has no movies
  *and* no shows; used solely to resolve titles (below). The
  client caches the catalog for 5 minutes.
- The warm cache (`HomeWarmCache.watchlist` / `.catalog`, same
  base URL only) seeds both lists on entry; a warm hit also skips
  the initial `LoadingBox`. The fetch still runs and overwrites.
  The Roku shell has no cross-screen warm cache, so the Roku page
  always loads (the listening pages' standing divergence).

### DTOs (kotlinx `@Serializable`; "required" = no default, the
decode fails without it)

`WatchlistItem` (PlayerModels.kt:1410):

| field (wire) | type | |
|---|---|---|
| `item_type` | String | **required** |
| `item_id` | String | **required** (a String even for movies/shows; parsed to Int at click time) |
| `meta` | `ProgressMeta?` | default `null` |
| `added_at` | Double? (epoch seconds) | default `null`; **never read by this page** |

`ProgressMeta` (PlayerModels.kt:16) — all fields nullable with
default `null`: `title`, `subtitle`, `artwork`, `backdrop`,
`href`, `parent_id`, `parent_title`, `start_at` (Double?). This
page reads only `meta.title` and `meta.artwork`.

`WatchlistEnvelope` (PlayerModels.kt:2609): `{ items:
List<WatchlistItem> = emptyList() }` — a missing `items` key
decodes as an empty list.

## Titles, art, filtering, sorting

- **Title** (`titleOf`, GuideWatchlistWatchingScreens.kt:168):
  for a movie/show whose `itemId` parses as Int, the catalog
  entry's `title` (catalog movies/shows indexed by `id`); else
  `meta.title`; else the raw `itemId` string itself.
- **Art** (`artOf`, :177): `artwork.resolve(meta.artwork)` if that
  yields a URL, else `artwork.forItem(itemType, itemId,
  preferBackdrop = false)` (the per-kind artwork endpoint builder
  the other pages use).
- **Filter**: `kindFilter == "all"` keeps everything; otherwise
  exact `itemType` equality. An item whose type is none of
  movie/show/youtube appears only under **All**.
- **Sort**: "Recently added" is **no client sort at all** — the
  list renders in server-returned order; the label is the server's
  promise, not something this code enforces. "A to Z" is
  `sortedBy { titleOf(it).lowercase().removePrefix("the ") }` —
  resolved title, lower-cased, one leading `"the "` stripped,
  Kotlin's stable sort.

## Actions and API writes

- **Remove** (list view only): the trash button launches
  `removeFromWatchlist(itemType, itemId)` =
  `DELETE /api/player/watchlist?item_type=<t>&item_id=<id>`
  (PlayerApiClient.kt:854), and **immediately, without awaiting
  the result**, drops every item with the same type+id from the
  local list (`items.filterNot { … }`). The call's result is
  ignored entirely — a failed delete still removes the row until
  the next page entry refetches. There is no confirmation and no
  undo.
- **Add** never happens here. For the port's context menus:
  `WatchlistMenu` (WatchlistMenu.kt) governs the card-menu row on
  other pages — kinds are only `{"movie", "show"}`; the action is
  `null` (row hidden) until the watchlist has loaded or for other
  kinds, else `REMOVE` when a type+id match exists on the list,
  else `ADD`. Adds go through `addToWatchlist` =
  `PUT /api/player/watchlist` with `WatchlistPutRequest {
  item_type, item_id, meta: ProgressMeta? = null }`.

## Focus / keys (TV)

- No page-specific initial-focus logic: focus lands by the shell's
  default (first focusable — in practice the tab row / first
  chip). The sort chips and the List/Grid toggle are
  `dpadFocusable` pill-shaped stops; cards/rows are single stops.
- Left at a row's start opens the sidebar (shell shuttle); Back
  pops the stack. Nothing on this page consumes keys itself.

## Port notes (BrightScript / SceneGraph)

- The **grid/list toggle and both layouts** must both ship: the
  toggle is user-visible state, and remove exists *only* in list
  view — a grid-only port silently loses the page's one write.
- The **inert YouTube card** and the **error-looks-empty** state
  are behaviours of the code as written; reproduce them and flag
  them in the port's divergence list rather than "fixing" them.
- `"Youtube"` (not "YouTube") as the card subtitle is what the
  code produces (`replaceFirstChar { uppercase }`); the tab label
  *is* "YouTube". Keep both spellings as they are.
- No polling timer is needed; the page is fetch-once.

## Deferred (not this milestone)

- Nothing playback-related exists on this page. Movie/show detail
  pages are their own studies.
