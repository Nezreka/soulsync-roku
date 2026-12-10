# Page study — Title detail (movie + show)

Orientation for the port. The Android code governs; where this study
and the code disagree, the code wins. Base: Android main
`dece11dcae117ae8aa5eea50adb793068583615a` (app 0.8.4).

## Android sources

- `android/app/.../player/MoviesAndTvScreens.kt` —
  `MovieDetailScreen` / `ShowDetailScreen`: the data flow (fetches,
  resume point, watchlist, play payloads, watched toggles).
- `android/app/.../player/TvCinemaDetailScreens.kt` —
  `TvCinemaMovieDetail`, `TvCinemaShowDetail`, `TvDetailCastShelf`,
  `TvDetailLogo`: the TV layout.
- `android/app/.../player/TvShowSeasonView.kt` — `TvSeasonView`,
  `episodeState`, `prettyEpisodeDay`: the per-season episode view.
- `android/app/.../player/TvDetailParts.kt` — shared parts:
  `TvHeroButton`, `TvScoresRow`, `TvMediaChips`,
  `TvFocusableSynopsis`, `TvSectionTitle`, `TvDetailGutter` (78dp).
- `android/core/player/.../PlayerModels.kt` — `MovieDetail`,
  `ShowDetail`, `DetailSeason`, `DetailEpisode`, `CastMember`,
  `CrewMember`, `DetailMediaFile`, `PlayerSettings`
  (`showEpisodeBadges` default **false**).
- `android/core/player/.../PlayerApiClient.kt` — the endpoints.
- `android/core/player/.../ResumeRules.kt` — resume point + labels.
- `android/core/player/.../DetailPresentation.kt` (shared module) —
  `mediaChips`, `scores`.

## Where the data comes from

| Call | Endpoint | Android call site |
| --- | --- | --- |
| Movie detail | `GET /api/video/detail/movie/{id}` | `fetchMovieDetail` |
| Show detail | `GET /api/video/detail/show/{id}` | `fetchShowDetail` |
| Watchlist state | `GET /api/player/watchlist` | `fetchWatchlist` |
| Watchlist add | `PUT /api/player/watchlist` body `{item_type, item_id, meta: null}` | `addToWatchlist` |
| Watchlist remove | `DELETE /api/player/watchlist?item_type=&item_id=` | `removeFromWatchlist` |
| Mark watched | `POST /api/player/watched` body `{item_type, item_id, watched, item_ids?}` | `markWatched` |
| Resume point | `GET /api/player/progress?item_type=&item_id=` → `{progress: {position_seconds, finished}}` or no progress | `fetchProgress` |

Both detail payloads swap `display_title` into the title when
non-blank. A 401 device-revocation error routes to the shell's
unpair flow (`deviceRevoked`), like Home. Detail fetches run in
parallel with the watchlist fetch; the resume point is fetched for
the movie / the show's up-next episode.

Loading: a cached detail (Android's warm cache) renders at once,
else a loading state; a failed load shows a retry ("Couldn't load
this movie/show" + Try again).

## Movie page

Full-bleed backdrop top-right (78% wide × 80% high; backdrop w1920,
else the poster). Hero block at the 78dp gutter, width ~42%:

- **Logo** when the detail carries one (84dp tall, width 42%; else
  a fallback logo lookup by TMDB id — the Roku port uses the
  detail's logo only, marked), otherwise the title text (30sp
  ExtraBold, ≤2 lines).
- **Meta row**: year · runtime (`fmtDetailRuntime` on **minutes**:
  null at ≤0, "2h 16m" / "45m") · up to 3 genres joined ", " — then
  the content-rating box, and a green "✓ Watched" pill tag when
  watched. Quirk, translated as written: the movie's tag reads the
  **payload's** watched flag, so it does not follow the Watched
  button's local toggle until a refetch; the show's tag is
  override-aware (below).
- **Scores row**: whichever exist of IMDb (one decimal), Rotten
  Tomatoes (int), Metacritic (int), TMDB ("★" + one decimal).
- **Credits line**: "Directed by {names}" · "Written by {names}"
  (crew job Director; Writer/Screenplay/Story, distinct by name,
  writers take 3), white 60%, 12.5sp.
- **Overview**: 14sp, 3 lines, focusable; OK opens the full text in
  a side panel. **Roku v1 divergence:** rendered as wrapped text,
  not a focus stop, no panel (marked in code).
- **Buttons row** (hero buttons: 34dp tall pills, icon + label; the
  label shows while focused, Play always shows its label; resting
  Play = accent, focused = white with ink text):
  - **Play / Resume** (primary). Label "Play", or "Resume " +
    clock when a saved point exists (clock: "42:10" under an hour,
    "1:02:03" over). The resume point: `resumePointMs` = the saved
    position when not finished and > 15_000ms, else 0.
  - **Start over** — only when resuming; same payload, intent
    START_OVER.
  - Trailer, versions (when >1 file), Rate, More — other
    subsystems, **not in this milestone** (marked in code).
  - **Watchlist** — "Watchlist" / "In Watchlist" (active state);
    toggles via PUT/DELETE and flips local state when the call
    completes (the Android wrapper flips unconditionally after the
    call, success or not — translated as written).
  - **Watched** — "Mark watched" / "Watched" (active state); flips
    local state at once and POSTs `markWatched("movie", id, next)`.
  - **Media chips** at the row's end: from `DetailPresentation.
    mediaChips(files, subtitleLangs)` — picture chip (best file:
    resolution · dynamic range · codec), audio chip (Atmos or
    codec · channel layout), "CC · N subtitles" (or "CC ·
    subtitles"), "N versions" when >1 file; at most 3 chips +
    the versions chip.
  - Guest profiles see **no** Watchlist/Watched buttons.
- **Cast & Crew shelf**: cast (first 18) + directors and writers
  appended as cast cards with their job as the character line
  (deduped by name, and skipped when the name is already in the
  cast list). Card: circular photo 86dp, column 104dp wide, name
  (12.5sp Bold), character (11sp, white 62%). OK on a card with a
  TMDB id → PersonDetail(tmdbId, name). **Person is a later
  milestone:** the Roku screen emits the navigate request and the
  shell stub-routes it (marked TODO at the site).
- Sections after cast (server reviews, TMDB reviews, trailers &
  extras, discovery rails, franchise, more-like-this) belong to
  other subsystems — out of scope here, listed so the page's
  eventual full height is no surprise.

**Play hand-off** (the player is a later milestone): the payload is
Android's `ActivePlayable` — itemType "movie", itemId, title,
subtitle = the year as text, artwork = the movie poster (default
width), streamUrl = `{base}/api/player/stream/movie/{id}`,
durationMs = runtimeMinutes × 60000, resumePositionMs, startIntent
(RESUME when a saved point rides along, AUTO for a plain play,
START_OVER for start-over). The Roku screen emits it on its
`playRequest` field in Home's play-payload shape plus `startIntent`;
the shell hands it to the marked TODO player hand-off.

## Show page

Two views in one destination: the **show view** and a **season
view**. A tab strip sits at the top (a row capped at 440dp wide,
pills gap 4dp): "Show" + one pill per season (label = the season's
title when non-blank, else "Specials" for season 0, else "Season
N"). Seasons are ordered with season 0 **last** (sort key 9999 in
the TV composable). Opening with an initial season (Home's New
Episodes card) starts in that season's view with the episode
highlighted. Switching views scrolls to the top; returning to the
show view refocuses Play.

### Show view

Hero like the movie's, with show meta: year · "N Season(s)" (count
of seasons numbered >0, at least 1) · network · up to 3 genres,
rating box, and the watched tag when **every** episode is watched.
Credits line: "Created & produced by {names}" — crew whose job
contains Creator or Executive Producer, or equals Director;
distinct by name, take 3.

Buttons: **Play/Resume the up-next episode** — label "Play S{s}
E{e}", or "Resume {clock} · S{s} E{e}" when it has a saved point —
then Start over (when resuming), Watchlist, Watched (the whole
show). Up-next resolution (the TV composable's `firstPlayable`):
the server's `nextUp` matched to an **owned** episode (by episode
id, else by season+episode numbers); else the first owned episode
not watched; else the first owned episode — seasons in ordered
order, episodes in **payload order**. (The phone wrapper's own
up-next sorts episodes by number first; the TV hero follows the
composable.) Its resume point comes from `fetchProgress("episode",
…)`, falling back to `nextUp.viewOffsetMs` when the server says
resume and names that episode (season+episode match), else 0.
When nothing is playable there is no Play button and Watchlist
takes the opening focus.

**Seasons shelf** ("N Seasons" / "1 Season" / "N Seasons +
Specials" / "Specials"): poster cards 118×177dp (season poster
w400 when it has one, else the show poster w400), an all-watched
tiny check (15dp black-60% circle, white check) top-right, the
season label and "{count} Episodes" under it — count = the
season's episode list size, falling back to the payload's
`episode_total` when the list is empty. OK opens the season view.

**Cast & Crew shelf**: the show's cast, first 18 (no crew merge —
creators ride the hero credit line).

### Season view

The hero follows the **focused episode**: logo (52dp tall) or
show title (24sp), episode title (19sp Bold), meta joined with
three spaces — "S{s} · E{e}", pretty air date, "{runtime}m" —
then the show's content-rating box, the episode's TMDB score when
it has one, and a plain green "Watched" text when watched; the
episode overview below (13.5sp, exactly 3 lines reserved, so the
strip doesn't jump). First focus: the highlighted episode, else
the up-next episode when it's in this season, else its first
unwatched (by number), else its first by number.

**Episode strip** (episodes sorted by number, gap 12dp): cards
208×117dp (still w520 when the episode has one, else the show
backdrop), "E{n}" tag top-right; watched → the tiny check top-left
**instead of** the progress bar; otherwise the `ytProgress` bar;
unfocused cards dim to 0.62 (upcoming 0.3, missing 0.45 — a
"preview" wanted marker is not dimmed as missing). State tags
bottom-left: UPCOMING → "Airs {day}" or "Not aired yet" (blue),
MISSING → the wanted word ("Requested" / "Downloading" /
"Downloaded" / "On wishlist") or "Missing" (amber); no tag for a
preview episode. Extra badges (resolution, "{m}m", "★ rating")
ride the `showEpisodeBadges` profile setting — **default false**.

Episode state: owned → OWNED; no parseable air date → UPCOMING;
air date after today → UPCOMING; else MISSING.

**Buttons for the focused episode**: Play/Resume (its own resume
point via `fetchProgress`, falling back to the up-next offset when
this episode is the resume pick), Start over when resuming,
Watched toggle for the episode. OK on an owned card plays it
directly with intent SAVED at the up-next offset (0 unless it is
the resume pick). OK on an unowned card just moves focus to the
button row. The per-season watched toggle lives in Android's More
menu (context-menu milestone) — the wrapper's
`markWatched("season", seasonId, …)` path is noted, not surfaced
here. Missing-episode **request** buttons are the video-request
subsystem — out of scope; unowned episodes show their state tag
only (marked in code).

Watched toggles write through a local override map (episode id →
bool) that wins over the payload everywhere (strip checks, hero
tag, show-watched), and POST: episode → `markWatched("episode",
epId, next)`; show → overrides for **all** episodes +
`markWatched("show", showId, next)`.

**Back in the season view returns to the show view** (the screen
consumes Back); Back in the show view pops the shell's stack.

Show play payload: itemType "episode", itemId = episode id, title
= episode title or "Episode {n}", subtitle = "{show title} •
S{s}E{e}", artwork = the show poster, streamUrl =
`{base}/api/player/stream/episode/{id}`, durationMs =
runtimeMinutes × 60000, parentId = the show's id, resumePositionMs
+ startIntent (hero: RESUME/AUTO; strip OK: SAVED; start-over:
START_OVER).

## Focus and keys

- The movie page and the show view open with focus on **Play**
  (Android's FocusOnOpen keeps asking until Play holds it); the
  season view opens on its first-focus episode card.
- Vertical: hero buttons → cast shelf (movie) / seasons shelf →
  cast shelf (show). The page scrolls by section (Android snaps
  whole sections into view; Roku scrolls its window to the focused
  section — same standing treatment as Home).
- Left at the first button/card opens the sidebar via the shell
  shuttle; cast cards are focus stops; Person selection emits the
  navigate request (stub-routed, TODO marked).

## Screenshot-pair notes

Movie: backdrop coverage top-right, logo vs title text, meta row
order and the rating box, scores row, credits line, button order
and the focused-button white state, media chips, cast circles and
captions. Show: tab strip labels and the selected pill, seasons
shelf heading forms, season card captions, season-view hero swap
per focused episode, strip card size, E{n} tag, watched ✓ vs
progress bar, state tags for a missing and an upcoming episode.
