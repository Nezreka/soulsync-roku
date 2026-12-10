# Page study — Audiobooks (the hub page)

Orientation for the port. The Android code governs; where this study
and the code disagree, the code wins. Base: Android main
`dece11dcae117ae8aa5eea50adb793068583615a` (app 0.8.4).

## Android sources

- `android/app/.../player/ListeningScreens.kt` — `AudiobooksScreen`,
  `bookPlayable`, `bookLine`, `SortPill`, plus the shared listening
  pieces (`HubTitle`, `Shelf`, `ListenCard`, `ListenHero`,
  `ListenBackdrop`, `HeroButtons`, `PrimaryListenButton`).
- `android/core/player/.../ListeningShelf.kt` — `BookShelf`
  (`listening`, `series`, `upNext`, `recentlyAdded`,
  `sequenceNumber`, `runtime`, `timeLeft`, `seriesLine`).
- `android/core/player/.../PlayerApiClient.kt` — `fetchAudiobooks`,
  `fetchListening`, `fetchWatchedIds`.
- `android/core/player/.../PlayerModels.kt` — `OwnedBook`,
  `ProgressRow`.

## Destinations

- Sidebar **Audiobooks** → `AudiobooksScreen`.
- A book card on a series shelf, the Recently added shelf, the
  All books grid, and the hero's **"Details"** button →
  `onBookClick(book)` → the book's detail page (see
  `audiobook-detail.md`).
- A card on the Continue listening shelf **plays** the book at its
  saved position instead of opening the detail page — the one
  shelf whose cards don't navigate.
- A deep link (`TitleLinks.audiobook`, an asin left by a review or
  rating elsewhere) opens that book's detail once the list lands,
  then clears itself.

## The page

The page sits on `ListenBackdrop` (the hero book's cover as the
ambient backdrop — see Port notes). One `LazyColumn`:

1. **Title line**: **"Audiobooks"** + `"<N> book"` / `"<N> books"
   · "<H> hours"` — the hours part only when the summed runtime
   is > 0; hours = `sum(runtimeMinutes) / 60` (integer division,
   books without a runtime count 0).
2. **Hero** (when a hero book exists): cover (200dp), eyebrow —
   **"Continue listening"** when the hero is an in-progress book,
   else `BookShelf.seriesLine(hero)` or **"Up next"** when the
   hero is a series' next book and isn't the newest, else
   **"Newest on your shelf"**; lines: `"By <author>"`,
   `"Narrated by <narrator>"` (each only when present); a progress
   bar + time-left label when the hero is in progress. Buttons:
   **"Resume"** (when the hero's saved position is > 0) / **"Play"**
   (primary; plays the hero at its position) and **"Details"**
   (opens the detail page).
   Hero choice, in order: the first in-progress book; else the
   **up-next book of the first series (in series-shelf order) that
   has any finished book** — `BookShelf.upNext` = the first book
   in reading order not in the finished set (which can be a book
   *before* the finished one if it was skipped); else the newest
   book (`recentlyAdded` first).
3. **"Continue listening"** shelf — the remaining in-progress
   books (hero dropped). Card line = time left; bar = fraction.
   Click plays at the saved position.
4. **Series shelves** — at most **6** series, each titled with the
   series title and a note `"<N> books"` plus `"<N> finished"`
   when any are finished (joined `" · "`). Cards in reading
   order: line = time left when in progress, else the runtime,
   else the author; corner = `"#<n>"` from the series sequence;
   check when finished; bar when in progress.
5. **"Recently added"** shelf — newest first, take **18**. Card
   line = `bookLine` (below); check when finished.
6. **"All books"** — a heading row with three sort pills:
   **"Recently added"** (the default), **"Title"**, **"Author"**.
   Below, the full library as a grid (rows of the computed column
   count; TV card 158dp, gap 18dp, grid cards sized to the row).
   Card line = the author; bar when in progress; check when
   finished.
   Sorts: Title = by title lowercased with a leading `"the "`
   stripped; Author = by author lowercased, then title lowercased;
   Recently added = `BookShelf.recentlyAdded`.

States: loading with no books → `LoadingBox`. A load Error with
no books → `RetryBox("Couldn't load your audiobooks")`. Loaded
and empty → `EmptyPage("Audiobooks", "No audiobooks yet", "Books
show up here once SoulSync has them in your library.")`.
`DeviceRevoked` → `onDeviceRevoked()`. An Error with books already
on screen keeps the books and shows no error.

## Where the data comes from

- `GET /api/audiobooks/library` — `fetchAudiobooks` → the
  envelope's `books` list of `OwnedBook { asin, title, author,
  narrator, series_title, series_sequence, runtime_minutes,
  cover_url, imported_at }`.
- `GET /api/player/continue?item_type=audiobook,podcast_episode&limit=50`
  — `fetchListening` → progress rows (the hub uses all of them;
  `BookShelf.listening` filters to audiobooks itself).
- `GET /api/player/watched?item_type=audiobook` —
  `fetchWatchedIds("audiobook")` → the **finished** asin set.
  Both refetch when `ProgressTicks.tick` changes and on entry.
- Artwork: `artwork.resolve(book.coverUrl)`; `PlayerArtwork` also
  offers `audiobookCover(asin)` = `<base>/api/audiobooks/library/<asin>/cover`
  as the for-item fallback, but this screen resolves the cover URL
  only.
- Playback stream: `streamUrl("audiobook", asin)` =
  `<base>/api/player/stream/audiobook/<asin>`.

The warm cache (`HomeWarmCache.books`) seeds the list on entry for
the same base URL (and skips the loading state); the Roku shell
has no cross-screen warm cache, so the Roku hub always loads —
the listening pages' standing divergence.

## Shelves, progress and finished rules (`BookShelf`)

- **In progress** (`BookShelf.listening`): progress rows with
  `item_type == "audiobook" && !finished && positionSeconds > 0`,
  matched to books by asin, de-duplicated by asin, **in the
  server's row order** (most recently played first — the client
  does not re-sort). Fraction = `position / duration` clamped,
  0 without a positive duration. Time left (`timeLeft`):
  `"Almost done"` at ≤ 1 minute left, `"<m>m left"`, else
  `"<h>h <m>m left"`; null without a duration.
- **Finished**: the asin is in the watched-ids set. A finished
  book shows the check and **no** progress bar (the card draws
  the bar only when `fraction > 0 && !done`).
- **Series** (`BookShelf.series`): books with a non-blank series
  title, grouped by the title trimmed + lowercased, groups of
  **≥ 2** only. Reading order: books with a sequence number first
  (numeric ascending), unnumbered last, ties by title lowercased.
  The sequence number is the first `\d+(\.\d+)?` found in
  `series_sequence` (`"Book 6"` → 6, `"6.5"` → 6.5, `"Prequel"` →
  none). Series are ordered by their most recent book's
  `imported_at`, descending (missing dates sort as empty, last).
- **Recently added**: by `imported_at` descending as a **string**
  sort; missing dates last.
- **Runtime** (`BookShelf.runtime`): `"<m>m"` under an hour, else
  `"<h>h <m>m"`; null at 0/missing.
- **`bookLine`** (Recently added cards): `"Book <n>"` from the
  sequence number (integer form when whole) when there is one,
  else the author.
- **`seriesLine`** (hero eyebrow): `"Book <n> of <series title>"`,
  or just the series title without a number; null without a
  series.

## Actions and API writes

This page writes nothing. Plays hand the coordinator an
`ActivePlayable(itemType = "audiobook", itemId = asin, title,
subtitle = author, streamUrl)` with `.resumeAt(positionMs)` —
position 0 leaves a plain play, > 0 becomes `StartIntent.RESUME`.
The playback coordinator is **not in this milestone**.

## Focus / keys (TV)

- The page opens on the hero's primary button (`rememberOpenOnPlay`:
  focus holds until the button reports focus or any key is
  pressed; the hero holds the list at the top while focused).
  With no hero there is no Play button and focus falls to the
  shell default.
- Sort pills are stops in the All books heading row; changing the
  sort re-keys the grid rows (`grid-<sort>-<i>`), so focus on a
  grid card is not preserved across a sort — Android rebuilds the
  rows the same way.
- Cards are single stops; Left at a row's start opens the sidebar
  (shell shuttle); Back pops the stack.

## Port notes (BrightScript / SceneGraph)

- **Artwork-derived ambient colour + faded cover backdrop**:
  `ListenBackdrop` extracts the cover's colour and layers
  gradients of it (see `podcasts.md`). SceneGraph cannot sample
  bitmap pixels — flagged divergence, theme canvas instead; do
  not invent a workaround.
- The grid's column count is computed from the measured width
  (`BoxWithConstraints`): `columns = (room + gap) / (card + gap)`,
  at least 2, where room = width − page edge − 16dp. The Roku
  grid must compute its columns from the screen width the same
  way rather than hard-coding a count, or card sizes will drift
  from Android's at other resolutions.
- No HTML text, no context menus on this page.

## Deferred (not this milestone)

- **Playback coordinator**: all plays (hero, Continue listening)
  hand it an `ActivePlayable`; Roku emits the play request to
  the shell's stub. Progress saving during playback (which drives
  `ProgressTicks` and therefore this page's refetches) is the
  coordinator's.
