# Page study — Audiobook detail (one book)

Orientation for the port. The Android code governs; where this study
and the code disagree, the code wins. Base: Android main
`dece11dcae117ae8aa5eea50adb793068583615a` (app 0.8.4).

## Android sources

- `android/app/.../player/ListeningScreens.kt` —
  `AudiobookDetailScreen`, `ChapterSheet`, `bookPlayable`,
  `bookLine`, `compactCount`, `clock`, plus the shared pieces
  (`ListenBackdrop`, `ListenHero`, `ListenCard`, `Shelf`,
  `AboutText`, `HeroButtons`, `PrimaryListenButton`).
- `android/core/player/.../ListeningShelf.kt` — `BookShelf`
  (`runtime`, `timeLeft`, `seriesLine`, `sequenceNumber`,
  `chapterName`).
- `android/app/.../player/ResumeControls.kt` —
  `rememberResumePoint` (the resume point).
- `android/core/player/.../PlayerApiClient.kt` — `fetchBookAbout`,
  `fetchBookChapters`, `fetchListening`, `fetchWatchedIds`,
  `fetchProgress` (via `rememberResumePoint`), `markWatched`.
- `android/core/player/.../PlayerModels.kt` — `OwnedBook`,
  `BookAbout` / `BookStory` / `BookListenerRating`, `VideoChapter`.

## Destinations

- Opened from the Audiobooks hub (any book card, the hero's
  **"Details"**) with the `OwnedBook` in hand.
- The series and by-author shelves open another book's detail
  (`onBookClick`) — the current book's own card in the series
  shelf is inert (see below). Back pops to the hub.

## The page

The page sits on `ListenBackdrop` (the book's cover as the ambient
backdrop — see Port notes). One `LazyColumn` (top padding TV
26dp). There is **no loading or error state**: the page draws from
the `OwnedBook` it was handed at once, and the about/chapters/
progress fetches fill in as they land (a failed about fetch — an
older server has no such route — simply leaves the page without
the blurb, rating, series and by-author shelves).

1. **Hero**: cover (TV 236dp), eyebrow = `BookShelf.seriesLine`
   (`"Book 6 of <series>"` / the series title; absent without a
   series). Lines:
   - `"By <author>  ·  Narrated by <narrator>"` (parts dropped
     when missing; the whole line dropped when both are).
   - A meta line joined `"  ·  "`: the runtime
     (`BookShelf.runtime`), the release year (the first 4 chars of
     the story's `release_date`), the story's first genre, `"<N>
     chapters"` (only when there are **more than 1**); then the
     rating appended to the same line when present: `"★ %.1f"`
     plus `" (<compactCount>)"` when the rating count is > 0.
   - Progress: a bar + label, unless the book is finished (a
     finished book shows **no bar**). The label is
     `"Chapter <k> of <N> · <time left>"` when the resume point
     falls inside a chapter list of > 1, else just the time left.
   - The summary (`story.summary`) as an `AboutText` block under
     the buttons (TV: focusable synopsis → full-text panel; width
     82% on TV). The panel's subtitle is the story's subtitle.
   Buttons (`HeroButtons`, in order):
   - **"Resume"** (resume point > 0 and not finished) / **"Play"**
     (primary). A finished book plays from 0.
   - **Start over** — only when the resume point is > 0 (shown
     even for a finished book; playing start-over passes the old
     point as the hold — see `ResumeControls.startOverFrom`).
   - **"Chapters"** — only when there are **more than 1**
     chapters; opens the chapter sheet (below).
   - **"Mark finished"** / **"Finished"** (check-circle + active
     state when finished) — toggles the finished state.
   - **Rate** (`TvRateButton`) — the rate/reviews subsystem, **not
     in this milestone** (see Deferred).
   - **"More"** (⋯) — opens the context menu for the book (see
     Deferred).
2. **Series shelf** (only when the about's series list has
   **more than 1** book): title = the book's series title, else
   **"In this series"**; note `"<N> on your shelf"`. Cards in the
   server's order (the about payload's series is already in
   reading order — the page does not re-sort): line = **"You're
   here"** (accent colour) for this book, else `bookLine`
   (`"Book <n>"` or the author); corner = `"#<n>"`. This book's
   card does nothing on click.
3. **"More by <author>"** shelf (when the about's by-author list
   is non-empty; the heading falls back to **"More by this
   author"** when the book has no author): card line =
   `seriesLine` else the runtime.
4. **Reviews section** (`ServerReviewsSection`) — the rate/reviews
   subsystem, **not in this milestone** (see Deferred).

### Chapter sheet (`ChapterSheet`)

A modal sheet (panel 460dp wide, list 520dp tall) titled
**"Chapters"** with the book title under it. One row per chapter:
the chapter number (only when the name doesn't already start
with `"Chapter <n>"` — `"1  Chapter 1"` says it twice), the name,
**"Now"** on the current chapter, and its start time
(`clock(startMs)`: `"1:02:03"` over an hour, else `"4:05"` —
note this `clock` keeps seconds, unlike `ytClock`). Chapter names
come from `BookShelf.chapterName`: a blank name, or one that is
just an optional `track|part|chapter` word plus a number
(case-insensitive, whole-string match), becomes `"Chapter <n>"`.
The current chapter is `indexOfLast { startMs <= resumeMs }`
(only meaningful when the resume point is > 0). On open, focus
lands on the current chapter's row (or the first) and the list
starts scrolled there. Picking a chapter closes the sheet and
plays from `max(chapter.startMs, 1)` ms with `StartIntent.RESUME`.

## Where the data comes from

Four fetches in parallel on entry (`LaunchedEffect(book.asin)`):

- `GET /api/audiobooks/library/<asin>/about` — `fetchBookAbout` →
  `BookAbout { book, about: BookStory { summary, subtitle,
  publisher, release_date, language, genres, rating { average,
  count } }, series, by_author }`. An Error (older server) leaves
  all of it empty.
- `GET /api/player/playable/audiobook/<asin>` — `fetchBookChapters`
  → the playable payload's chapters, parsed to
  `List<VideoChapter> { title, startMs }`.
- `GET /api/player/watched?item_type=audiobook` —
  `fetchWatchedIds` → finished = this asin is in the set.
- `GET /api/player/continue?item_type=audiobook,podcast_episode&limit=50`
  — `fetchListening`, this book's row only, and only for its
  `durationSeconds` (used for the progress fraction and time
  left; the initial duration is the book's `runtimeMinutes × 60`
  until this lands).
- The resume point itself: `GET
  /api/player/progress?item_type=audiobook&item_id=<asin>` —
  `fetchProgress` via `rememberResumePoint`, refetched on
  `ProgressTicks.tick`.
- Artwork: `artwork.resolve(book.coverUrl)`.
- Playback stream: `streamUrl("audiobook", asin)`.

## State and progress rules

- **Resume point** (`ResumeRules.resumePointMs` via
  `rememberResumePoint`): the saved position counts only when
  **not finished (per the progress row) and > 15 000 ms**; at or
  under, or when the row says finished, the point is 0. Offline
  fallback (a download's own place) exists in the helper —
  downloads are a later subsystem; the Roku page reads the server
  point only.
- **Fraction**: `resumeMs / duration` when the duration is known
  and > 0 and the point is > 0, else 0. The duration prefers the
  listening row's `durationSeconds` over `runtimeMinutes × 60`.
- **Finished** is the watched-ids set only (not the progress
  row's finished flag — the two are read by different rules on
  this page: the hero's button state from the set, the resume
  point's suppression from the row). Toggling flips the local
  state at once, then fires the write; the hero's Play then
  starts from 0 and the bar hides.
- **Time left** (`BookShelf.timeLeft`): `"Almost done"` at ≤ 1
  minute left, `"<m>m left"`, `"<h>h <m>m left"`; null without a
  duration (the progress label then drops the part).
- **`compactCount`**: `">= 1 000 000"` → `"1.9M"` (one decimal,
  `".0"` dropped), `">= 1 000"` → `"<n / 1000>K"` (**integer**
  division — 1 999 ratings read `"1K"`, unlike `ytViews`'
  one-decimal K), else the raw number.

## Actions and API writes

- `POST /api/player/watched` — `markWatched("audiobook", asin,
  watched = next)`, body `{"item_type", "item_id", "watched"}`.
- Play / Resume / Start over / chapter pick:
  `coordinator.playAudio(playable.resumeAt(ms))` /
  `.startOverFrom(resumeMs)` / a copy with `StartIntent.RESUME`
  at the chapter start — the playback coordinator is **not in
  this milestone**.

## Focus / keys (TV)

- The page opens on the primary Play/Resume button
  (`rememberOpenOnPlay`, keyed by the asin: focus holds until the
  button reports focus or any key is pressed; the hero holds the
  list at the top while its buttons hold focus).
- The Start over button **stays drawn while it holds focus even
  if its resume point disappears** (marked finished underneath
  it), so focus never drops into the page — the Roku port must
  keep that rule for any focus-holding conditional button.
- The chapter sheet's first focus is the current chapter's row;
  Back dismisses the sheet without playing.

## Port notes (BrightScript / SceneGraph)

- **Artwork-derived ambient colour**: `ListenBackdrop` — same
  flagged divergence as the other listening pages (theme canvas,
  art drawn faded top-right). No workaround invented.
- The summary is plain text as served (no HTML conversion on this
  page — unlike podcast descriptions); the full-text panel is a
  portable modal, but it must take and return focus.
- The chapter sheet is a list modal; SceneGraph can do this
  literally, including the start-scrolled-to-current behaviour —
  the row that takes first focus is data (the current chapter),
  not always row 0.

## Deferred (not this milestone)

- **Playback coordinator**: Play/Resume/Start over/chapter picks
  hand it an `ActivePlayable`; Roku emits the play request to
  the stub.
- **Rate / reviews subsystem**: the **Rate** button
  (`TvRateButton`, a `RateTarget` for `"audiobook"` with the
  href `/player/audiobooks/<asin>`) and the **reviews section**
  (`ServerReviewsSection`) at the foot belong to the
  ratings/reviews subsystem — **not in this milestone**. On Roku
  neither is drawn; mark both as stubs, do not build a local
  rating control.
- **Context menu**: the **"More"** button builds a
  `MediaContextItem` (`actionsOnly`, `groupTitle` = the book
  title) for the context-menu subsystem — not built on Roku;
  the button is not drawn. The Mark finished button is a real
  button on Android and **is** built.

## Since the study (Dec 27, 2026)

- The page is on the frame a YouTube channel has (`ytGroup` in
  `ListeningDetailScreen.xml`): the art behind, one scrolling column,
  the round buttons with their word under the one in focus. Its own
  part is in the `ls*` functions.
- The summary's whole text and the chapters are panels at the side.
  Chapters opens on the one you're in.
- Pictures in sight are asked for first, see `podcasts.md`.
- Still not here: Rate, More and the reviews.
