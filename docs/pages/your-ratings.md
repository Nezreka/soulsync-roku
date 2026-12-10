# Page study — Your ratings

Orientation for the port. The Android code governs; where this study
and the code disagree, the code wins. Base: Android main
`dece11dcae117ae8aa5eea50adb793068583615a` (app 0.8.4).

## Android sources

- `android/app/.../player/YourRatingsScreen.kt` — the whole screen
  (192 lines): `YourRatingsScreen`, its `KINDS` / `SORTS` / `SQUARE`
  tables, `PillRow`, `MyRatingRow`, and `kindLabel`.
- `android/core/player/.../RatingsApiClient.kt` — `fetchMine`
  (line 70), over `PlayerApiClient.ratings` (the lazy
  `RatingsApiClient` on the paired server's pinned client,
  `PlayerApiClient.kt:52`).
- `android/core/player/.../RatingsModels.kt` — `MyRatingsPage`,
  `MyRating`, `MyReviewBrief` (all `@Serializable`).
- `android/core/player/.../RatingsLogic.kt` — `RateLinks.hrefFor` /
  `youtubeHref` (line 192), `StarMath` (the read-only star fill).
- `android/app/.../player/Ratings.kt` — `RatingsHub.version` (the
  cross-screen "a rating changed" signal this screen refetches on)
  and `TitleLinks.open` (the row-tap router).
- `android/app/.../player/NotificationRoutes.kt` — resolves the
  row's href to a destination (shared with notification taps; see
  `notifications.md` for the full table).
- `android/app/.../player/PlayerShell.kt` — routing
  (`PlayerDestination.YourRatings` → `YourRatingsScreen`,
  line 2765) and the sidebar item (line 2386).
- Tests: `android/app/src/test/.../RatingsLinksTest.kt` (the
  `/player/ratings` link, YouTube and audiobook href shapes).

## Destinations

- Sidebar **Your ratings** → `PlayerDestination.YourRatings`. The
  item is hidden for a guest profile (`LocalIsGuest`) and when the
  profile's nav prefs hide `/player/ratings` (`PlayerShell.kt:2386`).
- A notification / web link to `/player/ratings` (any query,
  e.g. `?kind=movie`) routes here via `NotificationRoutes` — and
  the query is **ignored**: the screen always opens on
  Everything / Newest (verified by `RatingsLinksTest.yourRatingsHasAPage`).
- Each row tap leaves to the rated title's own page (see Actions);
  there are no other exits.

## The page

One `LazyColumn`. TV: gutter 48dp, content shifted by
`TvPageEdge - gutter` to clear the sidebar rail; phone: gutter
16dp. Bottom padding 120dp, rows spaced 8dp on TV, 4dp on phone.

1. **Title**: **"Your ratings"** (TV 30sp, phone 26sp). No count
   line under it — the screen never displays the page's `total`.
2. **Kind pills** (a horizontal `LazyRow` of `MomentChoicePublic`
   pills): see the kind table below. A pill's label is the plain
   label for Everything, else `"<Label> · <count>"`.
3. **Sort pills**: **Newest** (`recent`), **Highest** (`rating`),
   **Lowest** (`lowest`). Exactly one of each row is selected at
   a time; both selections are plain remembered state, reset when
   the screen is recreated (nothing is persisted).
4. **Rows**, in the server's returned order (below).

**Row**: artwork box 52dp wide — **52dp tall for square kinds**
(`album`, `track`, `audiobook`, `podcast_episode`), **76dp tall**
for everything else — rounded 8dp, resolved artwork with a star
icon as the fallback. Then: title (1 line, ellipsised, bold);
a subtitle line (1 line) joining, with `" · "`, the row's
`subtitle` when non-blank and the kind label when the kind is a
known one (an unknown kind contributes nothing — the line can be
just the subtitle, or empty); and, when the row carries a review
whose body is non-blank **and** not a spoiler, the review body in
curly quotes (`“<body>”`, 1 line, ellipsised). Right-aligned
column: the stars (read-only `StarsDisplay`, 14dp, five stars
with half fills — `StarMath.fill(value, i)` = the value minus the
star index clamped to 0..1) and, when `ratedAt > 0`, the age text
(below). A spoiler review shows **nothing** — no placeholder, no
"spoiler" marker.

States: no page yet and no failure → a centred spinner
(`CircularProgressIndicator`). Otherwise, when the rows are
empty, the empty block (exact copy under Data). `DeviceRevoked`
→ `onDeviceRevoked()`.

There is **no TV-specific variant** beyond the gutter / title
size / top padding / spacing above: same pills, same rows, same
order on phone and TV.

## Where the data comes from

- `GET /api/player/ratings?sort=<sort>&limit=500&offset=0[&kind=<kind>]`
  — `api.ratings.fetchMine(kind = kind.ifBlank { null }, sort = sort)`
  (`YourRatingsScreen.kt:84`; `RatingsApiClient.kt:70`). Query
  construction is exact: `sort` first (URL-encoded), then
  `limit`, then `offset`, then `kind` only when a kind pill other
  than Everything is picked. Defaults are the client's:
  limit 500, offset 0 — **the screen never pages**; one fetch is
  the whole list it can show. Kind and sort values are the raw
  table keys below, not labels.
- Refetched whenever any effect key changes: the picked `kind`,
  the picked `sort`, or `RatingsHub.version`
  (`YourRatingsScreen.kt:83`). Nothing else refreshes it — no
  polling, no timer, no pull-to-refresh.
- Artwork: `api.artwork.resolve(row.artwork)` per row.
- This screen writes nothing (see Actions).

### The DTOs (`@Serializable`, kotlinx)

The ratings client decodes with `Json { ignoreUnknownKeys = true;
coerceInputValues = true; isLenient = true }`
(`RatingsApiClient.kt:22`), so unknown keys are ignored and every
field below with a default is optional on the wire:

`MyRatingsPage` (`RatingsModels.kt:153`) — the fetch result:

| field | JSON key | type | default |
|---|---|---|---|
| `total` | `total` | `Int` | 0 (read by nobody on this screen) |
| `counts` | `counts` | `Map<String, Int>` | empty |
| `ratings` | `ratings` | `List<MyRating>` | empty |

`MyRating` (`RatingsModels.kt:138`) — one row. **Every field is
defaulted**; a `{}` object decodes to an all-default row:

| field | JSON key | type | default |
|---|---|---|---|
| `itemType` | `item_type` | `String` | `""` |
| `itemId` | `item_id` | `String` | `""` |
| `rating` | `rating` | `Double` | 0.0 |
| `ratedAt` | `rated_at` | `Double` (epoch **seconds**) | 0.0 |
| `title` | `title` | `String` | `""` |
| `subtitle` | `subtitle` | `String?` | null |
| `artwork` | `artwork` | `String?` | null |
| `href` | `href` | `String?` | null |
| `review` | `review` | `MyReviewBrief?` | null |
| `parentId` | `parent_id` | `String?` | null (a YouTube row's channel) |

`MyReviewBrief` (`RatingsModels.kt:130`): `id: Int = 0`,
`body: String = ""`, `spoiler: Boolean = false`,
`shared: Boolean = true`. The screen reads only `body` and
`spoiler`.

Errors (`RatingsApiClient.call`): success → decode; HTTP 401 with
a revocation body → `DeviceRevoked`; other 401 → `Error("Not
signed in to SoulSync. Pick your profile again.")`; a 404 whose
body has no server `message` → `Error(NOT_ON_SERVER)` =
"Ratings need a newer SoulSync on the server." (the signal the
rest of the app uses to hide ratings UI entirely — this screen
itself doesn't special-case it); anything else → the server's
own `message` when present, else `"Server returned HTTP <code>"`;
an exception → its message or "Unable to reach SoulSync server".
The screen's handling: `failed = (page == null)` — a failure with
no page yet shows the empty block with the failure title (below);
a failure **with** a page already loaded is swallowed and the old
rows stay. No error text from the server is ever shown on this
screen.

## Grouping / sorting, in exact terms

- **Sorting is entirely the server's.** The client sends `sort`
  and renders `page.ratings` in returned order — no local sort,
  no grouping, no section headers. What `recent` / `rating` /
  `lowest` order by on the server (and their tie-breaks) is not
  in the Android code — **unknown, not guessed**. The screen's
  header comment says "newest first or by your stars", which is
  all Android claims.
- Row identity in the list: key `"<itemType>:<itemId>"`.
- **Kinds**, in pill order (`YourRatingsScreen.kt:54`):
  `""` Everything, `movie` Movies, `show` Shows, `season`
  Seasons, `episode` Episodes, `album` Albums, `track` Songs,
  `audiobook` Audiobooks, `podcast_episode` Podcasts, `youtube`
  YouTube. (The pill kinds match the server's `RATE_KINDS` set in
  `RatingsModels.kt` — movie, show, season, episode, album,
  track, audiobook, podcast_episode, youtube — plus Everything.)
- **Pill visibility**: Everything is always shown; every other
  pill shows only when `counts[kind] > 0`. The counts come from
  the **unfiltered** fetch only: `counts` state is replaced only
  when the fetch that returned was made with no kind picked
  (`if (kind.isBlank()) counts = got.data.counts`,
  `YourRatingsScreen.kt:88`), so picking a kind never makes the
  other pills vanish. Before the first successful load, counts
  are empty and only Everything shows.
- **Age** (`ageOf`, `Social.kt:1024`, epoch seconds vs device
  now, negative clamped to 0): < 60s **"just now"**, < 1h
  `"<m>m ago"`, < 24h `"<h>h ago"`, < 7d `"<d>d ago"`, else
  `"MMM d"` in the device's default locale (no year, no "ago").
  `ratedAt <= 0` → no age text at all.
- **Stars shown are the raw `rating` value** — unlike detail
  pages, this screen does **not** pass it through
  `StarMath.snap` (the half-star-grid rounding `RatingsHub`
  applies to fetched title ratings). A music app's 4.26 would
  draw as a 0.26-filled fifth star here. Copy that, or flag it
  as a divergence — don't silently "fix" it.

## Empty / error states (exact copy)

The empty block is one column, shown whenever the loaded rows
are empty (and in the failure case, instead of any error UI):

- Title (18sp bold): **"Couldn't load your ratings"** when the
  first load failed; else **"Nothing rated here yet"** when a
  kind pill is picked; else **"Nothing rated yet"**.
- Body (always the same, failure included): **"Rate anything
  from its page, or when it finishes. Songs and albums you rate
  in a music app show up here too."**
- No retry button anywhere on the screen. Changing a pill is the
  only way to trigger another fetch after a failure.

## Actions

- **Pick a kind / sort pill**: sets the state; the effect
  refetches (above). No navigation, no write.
- **Tap a row**: opens the title's page — and that is the only
  row action. In exact terms:
  1. `href = RateLinks.hrefFor(row)` (`RatingsLogic.kt:214`):
     - non-YouTube: the row's server `href`, as-is (may be null);
     - YouTube: if `href` is non-null and starts with
       `/player/youtube/`, use it; else build
       `youtubeHref(itemId, parentId)` =
       `/player/youtube/<url-encoded channelId>?video=<url-encoded videoId>`,
       which is **null when the channel (`parent_id`) is blank** —
       and in that case fall back to the raw `href` after all.
  2. The row's `clickable` is **enabled only when href != null** —
     a row with no href is inert (still drawn, not focusable as
     an action; see Focus).
  3. On tap: `TitleLinks.open(href, onNavigate)`
     (`Ratings.kt`) — it first records the audiobook side channel
     (`TitleLinks.note`: a `/player/audiobooks/<id>` href
     remembers the book id so the Audiobooks hub opens that book),
     then `NotificationRoutes.destinationFor(href)` resolves the
     href to a destination and `onNavigate` is called with it.
     If the href resolves to null, nothing happens. The full
     destination table is in `notifications.md`; the shapes that
     matter for rated kinds are the ones the server puts in
     `href` — e.g. `/player/movies/<id>` → MovieDetail,
     `/player/tv/<id>/episode/<episodeId>` → EpisodeDetail,
     `/player/music/album/<id>` → AlbumDetail,
     `/player/youtube/<channel>?video=<id>` → YouTubeChannel on
     that video, `/player/audiobooks/<id>` → Audiobooks hub +
     the remembered book.
- **Change / remove a rating: this screen exposes neither.**
  There is no star picker, no context menu, no delete in
  `YourRatingsScreen.kt` — the stars are display-only
  (`StarsDisplay`, not `StarPicker`). Ratings are changed on the
  title's own page (or the end-of-playback prompt) through
  `RatingsHub.rate` — a debounced (450ms) `PUT
  /api/player/ratings/<kind>/<id>` with body `{"rating": <stars
  or 0 to clear>}`, or `DELETE` on the same path via
  `clearRating` — and each successful save bumps
  `RatingsHub.version`, which is what makes this screen refetch
  when the user comes back to it. The port must not invent
  in-list editing here.

## Focus / keys (TV)

- Rows are single d-pad stops via `tvArtFocus` + `clickable`;
  a row whose href is null has its clickable **disabled**, so it
  does not take activation (whether Compose removes a disabled
  clickable from the focus chain is a Compose behaviour the code
  doesn't state — **flagged unknown** for the port: decide
  deliberately whether unlinked rows are focus stops on Roku).
- Pills are the shared `MomentChoicePublic` control, one stop
  each, in two horizontal rows above the list.
- No explicit initial-focus request, no key handling, and no
  back handling in the screen file — the shell's defaults apply
  (left at a row's start opens the sidebar, Back pops the stack),
  and the shell hides its top bar on this destination
  (`PlayerShell.kt:712`).

## Port notes (BrightScript / SceneGraph)

- **One fetch, no paging.** The 500-item cap is the contract:
  Roku should request the same `limit=500&offset=0` shape and
  render what comes back, not invent infinite scroll. A profile
  with more than 500 ratings simply shows the first page the
  server returns for that sort — Android has the same ceiling.
- **Counts only from the unfiltered fetch** is easy to get
  wrong: a naive port that replaces counts on every fetch loses
  the other pills the moment a kind is picked. Keep the
  blank-kind-only rule.
- **The review line**: non-spoiler only, body verbatim inside
  curly quotes, one line. The file header says a review "shows
  its first line" — the code actually renders the whole body
  with 1-line ellipsis, which is equivalent on screen; no
  first-line splitting exists to port.
- **No editing surface to build.** The work here is the list,
  the pills, and href resolution (`RateLinks.hrefFor` incl. the
  YouTube channel rebuild, `TitleLinks`' audiobook side channel,
  and the shared `NotificationRoutes` table). Rating writes
  belong to the detail pages' study.
- **Unknowns / not in the Android code:** the server's sort
  semantics and tie-breaks for `recent` / `rating` / `lowest`;
  which href shapes the server emits per kind beyond the YouTube
  construction in `RateLinks` (the client treats `href` as
  opaque); whether `counts` includes kinds with no pill (an
  unknown kind in `counts` is simply never shown, and in a row
  it renders with no kind label). Not guessed.
