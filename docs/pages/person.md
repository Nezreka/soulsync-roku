# Page study — Person detail

Orientation for the port. The Android code governs; where this study
and the code disagree, the code wins. Base: Android main
`dece11dcae117ae8aa5eea50adb793068583615a` (app 0.8.4).

## Android sources

- `android/app/.../player/PersonScreen.kt` — `PersonDetailScreen`,
  `PersonBody`, the row model (`PersonRow`), header, filmography
  head + grid/list, collaborators, career card, photo viewer.
- `android/core/player/.../PersonPage.kt` — the shared rules:
  department tabs, filter, sorts, career, age, years active, card
  subtitles (`subtitle`, `roleIn`, `upNextLine`, `monthYear`).
- `android/core/player/.../PlayerModels.kt` — `PersonDetail`,
  `PersonLibrary`, `PersonCredit`, `PersonJob`, `PersonWatch`,
  `PersonTitle`, `PersonImage`, `PersonLink`, `PersonCollaborator`.
- `android/core/player/.../PlayerApiClient.kt` — `fetchPerson`,
  `fetchPersonLibrary`, `followPerson`.
- `android/app/.../player/PlayerShell.kt:2708` — the destination
  switch: `PersonDetail(tmdbId, name)` → `PersonDetailScreen`.
- `android/app/.../player/UnownedTitleScreen.kt` +
  `PlayerShell.kt:642` — an unowned credit tap navigates to
  `PlayerDestination.UnownedTitle` (the shell's
  `LocalOpenUnownedTitle`); the request sheet only stands in where
  there is no shell to navigate with.

## Where the data comes from

| Call | Endpoint | Android call site |
| --- | --- | --- |
| TMDB half | `GET /api/video/person/{tmdbId}` | `fetchPerson` |
| Local half | `GET /api/video/person/{tmdbId}/library` | `fetchPersonLibrary` |
| Follow | `POST /api/video/person/{tmdbId}/follow` body `{name, photo}` | `followPerson` (follow) |
| Unfollow | `DELETE /api/video/person/{tmdbId}/follow` | `followPerson` (unfollow) |

The two fetches run in parallel. The local half is enough to start:
the page draws when `person != null || library?.name != null`, and
shows a spinner only while neither half has landed and neither
fetch has finished. A failed fetch just leaves its half empty
(`Error` → `Unit`); `DeviceRevoked` unpairs.

Follow's answer is the response's `following` boolean
(`toBooleanStrictOrNull`), falling back to the requested value when
the field is missing or unparseable. On follow error the app shows
a Toast with the server message; the state does not change.

## Models (PlayerModels.kt:2365-2493)

- `PersonWatch`: `state` ("watched" | "started" | "new", default
  "new"), `progress` Float 0..1, `playable`, `episodes`,
  `episodes_watched`.
- `PersonJob`: `department` (default ""), `role` (nullable).
- `PersonCredit`: `kind` (default "movie"), `tmdb_id`, `title`,
  `role`, `department`, `jobs` (every job on the title), `year`
  (JsonPrimitive — string or number; `yearText` = its content when
  non-blank and not "null"), `date` (yyyy-mm-dd), `poster`,
  `popularity`, `rating`, `votes`, `upcoming`, `library_id`,
  `watch`. All fields default; a credit element never fails the
  list on its own in the Kotlin decode (defaults everywhere), but
  the port's family convention applies: a non-object element is
  dropped.
- `PersonImage`: `thumb`, `full` (both required), `title`.
- `PersonTitle` (library titles / up next): `kind`, `library_id`
  (required Int), `title`, `year` (JsonPrimitive), `rating`,
  `poster`, `roles`, `watch`.
- `PersonDetail`: `name` **required** (no default — a body without
  a name fails the whole TMDB decode and `person` stays null),
  `biography`, `birthday`, `deathday`, `place_of_birth`,
  `known_for`, `photo`, `photos`, `stills`, `links`,
  `also_known_as`, `credits`, `up_next`.
- `PersonCollaborator`: `tmdb_id` (required), `name` (required),
  `photo`, `shared`, `job`.
- `PersonLibrary`: `name`, `photo`, `titles`, `up_next`,
  `collaborators`, `following`, `can_follow` — all defaulted.

Credits are deduped in the screen by `"kind:tmdbId"`, first wins
(`distinctBy`).

## The page (rows, in order — `buildRows`)

1. **Header** (always). Photo (96dp circle), then:
   - `knownFor` eyebrow, uppercased, when present.
   - Name: `person.name ?: library.name ?: fallbackName`.
   - Meta line, parts joined " · ": years active (below),
     `"<N> titles"` when credits non-empty, `"<N> in your
     library"` when the owned count > 0. Owned count =
     credits with `library_id != null`; when that's 0 it falls
     back to `library.titles.size`.
   - **Follow button** only when `library.canFollow`: "Follow"
     (accent) / "Following" (card + check). Tapping toggles via
     `followPerson(tmdbId, !following, name, photo)` where photo
     is the header photo (`person.photo ?: library.photo`).
   - **Bio** when non-blank: a card, 3 lines collapsed, tap
     toggles full text; "Read more" / "Show less" appears only
     when the text is longer than 160 chars.
2. **Up next for you** rail — when `upNextOf` is non-empty:
   `person.upNext` when non-empty, else `library.upNext`.
   Poster cards (124dp), subtitle = `PersonPage.upNextLine`,
   artwork = the library poster for the kind, progress bar when
   `watch.state == "started"`. Tap → MovieDetail / ShowDetail by
   kind ("show" only; everything else is a movie).
3. **Known for** rail — when credits non-empty: the first 14
   credits, `CreditCard` with department = null.
4. **Photos (N)** rail — only when `photos.size > 1`. Tiles
   110×165. Tap opens the photo viewer at that index.
5. **In their films** rail — when scenes non-empty. Scenes =
   TMDB stills first, then the backdrops of the first 10 *owned*
   credits (thumb w780, full w1280, title = credit title). Tiles
   220×124. Tap opens the viewer.
6. **Filmography head** — when credits non-empty **or** person is
   still null. "Filmography" title + a grid/list view switch
   (grid default). While TMDB is loading and credits are empty:
   "Loading their filmography…" and nothing else. Chip rows:
   - Departments (only when more than 1 tab): "All <total>" then
     `"<dept> <count>"`. Tabs come from `PersonPage.tabs`:
     counts over `departmentsOf` per credit, sorted Acting first,
     then count desc, then name asc. Picking a department resets
     the show filter to ALL.
   - Show filter (only when more than 1 option survives): the
     `Show` enum in order — Everything / In your library / Not
     yet / Movies / TV — each labelled `"<label> <count>"` where
     the count is the department-filtered list further filtered
     by that option; options are kept when they're ALL or their
     count is in `1 until deptFiltered.size`.
   - Sort (always): Newest / Oldest / Most popular / Best rated.
7. **Filmography body**: `shown = sort(filter(credits, dept,
   show), sort)`. Grid: rows of 7 on TV (3 on phone), poster
   cards. List: one row per credit — title, year (for upcoming:
   the `subtitle` text before " · "; else `yearText`), role =
   `roleIn(c, department)`, kind label "TV" / "Movie".
8. **Works often with** rail — when `library.collaborators`
   non-empty: circle photo (88dp), name, `"<job> · <shared>
   together"`. Tap → PersonDetail(tmdbId, name) (a push).
9. **Career** card (always in the row list; renders nothing when
   the facts list is empty). Facts in order, each `label → value`,
   present only when its source exists: Known for; Born
   (`birthday` + " (age N)" when alive and age known); Died
   (`deathday` + " (aged N)"); Birthplace; Years active; Movies
   (count > 0); TV shows (count > 0); Best rated
   `"<title> (<rating %.1f>)"`; Coming up (upcoming count > 0);
   In your library (owned > 0). **Links are not rendered on
   TV** — the Android code itself gates them behind
   `!LocalIsTv.current` ("a tv has no browser to open them in").

## PersonPage rules (the port's logic core)

- `isShow(c)`: kind == "show" or "tv".
- `departmentsOf(c)`: the jobs' departments (non-blank),
  distinct; when the credit has no jobs, `[department ?:
  "Acting"]`.
- `roleIn(c, department)`: department null → `c.role`. Else the
  distinct non-blank roles of jobs in that department joined
  ", "; when that's blank, `c.role` when `c.department ==
  department`, else null.
- `filter`: department must be in `departmentsOf`; then the show
  filter (ALL / OWNED libraryId != null / MISSING == null /
  MOVIE !isShow / SHOW isShow).
- `sort`: POPULAR = popularity desc. RATED = ratedScore desc,
  then votes desc, where ratedScore = rating (or 0) when
  votes >= 50 else 0. OLDEST / NEWEST by `dateKey` asc / desc,
  where dateKey = `date ?: yearText?.let { "$it-00-00" } ?:
  "9999-99-99"` (no date sorts as the newest thing). All sorts
  are stable.
- `career(credits)`: over released (not upcoming) credits —
  first/last = min/max of `yearText` parsed as Int, > 1800 only;
  movies/shows = counts over **all** credits by isShow; upcoming
  = count of upcoming over all credits; best = released with
  votes >= 50 and rating > 0, by rating desc then votes desc,
  first.
- `age(birthday, deathday, today)`: split "yyyy-mm-dd" into
  exactly 3 ints (unparseable parts are dropped first — a date
  that doesn't yield 3 parts is null); end = deathday's parts or
  today; age = end.year - birth.year, minus 1 when the end
  month/day precedes the birth month/day; negative → null.
- `yearsActive(first, last, alive, thisYear)`: null when either
  year is null; `"<first>"` when equal; `"<first>–now"` (en
  dash) when alive and last >= thisYear - 1; else
  `"<first>–<last>"`.
- `subtitle(c, department)`: whenText = "Coming " + (monthYear
  of date, else yearText) for upcoming; yearText when present;
  else "Date to come". Then `roleIn` appended with " · " when
  non-blank.
- `monthYear("2027-03-14")` = "Mar 2027"; a 4-char year part is
  required, a missing/bad month yields just the year.
- `upNextLine(t)`: started + show + episodes > 0 → `"<watched>
  of <episodes> episodes"`; started → "Keep watching"; show
  with episodes > 0 → `"<episodes> episodes"`; else "Not
  watched yet". Prefixed with yearText + " · " when present.

## Credit activation (`open`)

- `library_id != null` → MovieDetail or ShowDetail by isShow.
- Else `tmdb_id > 0` → `UnownedTitle(kind = "show" | "movie",
  tmdbId, title, yearText, subtitle = role (when non-blank) else
  "TV Show" | "Movie", posterUrl = resolved poster)`. In the
  app the shell turns this into the UnownedTitle page. **In the
  Roku port that page is not built yet** — the destination goes
  through the shell's stub route like every unbuilt destination
  (see the port notes in the code).
- Else (no library id, no tmdb id): nothing.

## Photo viewer

Full-screen dialog: the image full-size, left/right move
through the list (clamped), Back closes. Caption = the image's
title (when any) and `"<n> / <of>"`. On TV there is no close
button; Back is the way out.

## Focus and keys (TV)

The page is a section-snapping LazyColumn (one section per
press). Initial focus is the first focusable on the page. Back
pops to the caller (the shell's stack).

## Port notes

- The port follows the DetailScreen rows model (hero pinned,
  rows scrolling beneath) — the same marked divergence family
  as the detail pages.
- Toasts don't exist on Roku: a failed follow leaves the state
  unchanged (Android shows the server's message as a Toast);
  the port shows the same message on a small inline note at
  the foot of the page instead. Marked in the code.
- The entrance/loading shape mirrors DetailScreen: skeleton
  while neither half has landed, the page as soon as either
  half can draw.
