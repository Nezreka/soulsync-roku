# Study: Unowned title (a title the library doesn't have)

Android sources (base commit dece11dcae117ae8aa5eea50adb793068583615a):

- `android/app/.../player/UnownedTitleScreen.kt` (846) —
  `UnownedTitleScreen`, the TV face `TvUnownedTitle`, and the
  request state machine `TitleRequester` /
  `rememberTitleRequester`.
- `android/app/.../player/PlayerModels.kt` — `TmdbTitle`
  (:2176), `TitleExtras`, `ExtraTitle`, `TmdbSeasonDetail`,
  `VideoRequestPayload`, `TitleRequestModes`.
- `android/app/.../player/PlayerApiClient.kt` —
  `fetchRequestOptions` (:2154), `fetchTmdbTitle`,
  `fetchTmdbSeason`, `postVideoRequest`.

The destination payload is `{kind, tmdbId, title, posterUrl?}`.
The Roku emitters (Person credits, Search) already send
`{destination: "UnownedTitle", id, kind, title, year, subtitle,
poster}` with the poster resolved.

## Loads

Two fetches in parallel:

- `GET /api/video/requests/options` → the request **modes**
  `{movie, show, youtube}`. The API client's parse defaults a
  missing field to `"none"`; on a fetch ERROR the requester
  instead defaults the modes to `{movie: "ask", show: "ask"}`.
  Both defaults are real and different — port both.
- `GET /api/video/tmdb/<kind>/<tmdbId>` → one body decoded
  twice: as `TmdbTitle` and as `TitleExtras`.
  **Redirect**: when `title.redirect != null &&
  redirect.id > 0`, the screen is REPLACED by the library
  detail (`MovieDetail`/`ShowDetail(redirect.id)`).
  A fetch error shows **"Couldn't load <dest.title>."**

## DTOs

`TmdbTitle` (:2176): `kind: String = "movie"`,
`tmdb_id: Int = 0`, `title: String = ""`, `overview?`,
`tagline?`, `year: String?`, `rating: Double?`,
`content_rating?`, `poster_url?`, `backdrop_url?`, `logo?`,
`genres: [String] = []`, `runtime_minutes: Int?`
(LenientInt), `status?`, `network?`, `studio?`,
`cast: [CastMember] = []`, `crew`, `seasons: [{season_number
(required), title?, poster_url?, episode_total: Int = 0}]`,
`redirect: {source = "library", kind = "movie", id: Int = 0}?`.

`TitleExtras` (same body): `trailer: TrailerInfo?`, `videos`,
`reviews`, `review`, `keywords`,
`recommendations: [ExtraTitle]`, `similar: [ExtraTitle]`,
`collection`. `ExtraTitle`: `title`, `tmdb_id: Int = 0`,
`kind: String = "movie"`, `poster: String?`,
`year: JsonPrimitive` (its text = the content when non-blank
and not `"null"`), `library_id: Int?`.

## Hero (TV face)

- Logo image when it resolves, else the title as text.
- Meta line: `[year, shows: "<n> Season(s)" (seasons with
  seasonNumber > 0), runtime ("<h>h <m>m" when ≥ 60 minutes,
  else "<m>m"), network ?: studio, genres.take(3) joined
  ", "]` joined with `" · "`. A `★ <rating>` (one decimal)
  when the rating is positive; the content-rating tag;
  **"Not in your library"** in the accent.
- Overview (the TV face makes the synopsis focusable, opening
  a text panel).
- Cast line: the first 4 cast names joined `", "`.
- Backdrop = resolved `backdropUrl`, falling back to the
  resolved `posterUrl`.

## The request state machine (`TitleRequester`)

- `mode(kind)` = `kind == "show" ? modes.show : modes.movie`,
  defaulting to `"ask"` while modes are unloaded.
- Main button label: a result wins over the mode —
  `Got` → **"Added to wishlist"**; `Asked(already)` →
  **"Already requested"** / **"Requested"**; `OnTheWay` →
  **"On the way"**; `Owned` → **"In your library"**;
  `Error(msg)` → the message itself; no result → busy ?
  **"Requesting…"** : mode `"download"` → **"Get <what>"**,
  mode `"none"` → **"Can't request"**, else **"Request
  <what>"**, where `<what>` is `"show"` for shows, `"movie"`
  otherwise.
- `done` = a result exists and is not an Error. The button is
  primary when it can ask (mode ≠ `"none"`) and not done;
  clicks only land when it can ask and not done.
- `request(title)`: `POST /api/video/requests` with
  `VideoRequestPayload {kind, tmdb_id, title, year,
  poster_url, season: null, episode: null, get: mode ==
  "download"}` — the client's JSON is encodeDefaults, so ALL
  fields serialize in declaration order.
- Result mapping (`postVideoRequest`, body parsed on ANY HTTP
  code): `success && got` → Got; `success` → Asked(already);
  `on_the_way` → OnTheWay; an error containing **"already in
  the library"** (case-insensitive) → Owned; otherwise
  Error(message ?: error ?: `"Could not request title (HTTP
  <code>)"`). A transport failure → Error(the exception
  message ?: `"Network error"`).

### Which seasons (shows, soulsync #3082)

The button of a show opens "Which seasons?" (`paintAsk`), the app's and the
web's four choices: `monitor` = all, first_season, latest_season, future (only
new episodes). A switch takes new episodes along or leaves them out: `follow`.
It's only there when the options answer says `follow: true`; an older server
always brings them. It goes along with the seasons until somebody touches it
(trying a first season starts without). The button has the focus when the
panel opens, so OK twice asks for all of it.

## Trailer

When `extras.trailer != null` a trailer button plays the
trailer through the coordinator. **The Roku port has no
trailer playback anywhere** — the owned DetailScreen doesn't
play trailers either (verified by grep: trailers appear only
in a header comment). The button is therefore not built;
marked DIVERGENCE in the screen header and the logic file,
consistent with the owned detail page.

## Seasons and episodes (shows)

- A shelf of season posters for seasons with
  `episodeTotal > 0` (poster = the season's `posterUrl`
  resolved, falling back to the title poster). Season title =
  its `title`, else season 0 → **"Specials"**, else
  **"Season <n>"**.
- Opening a season switches to the season view (Back returns
  to the main view — Android's BackHandler closes the tab).
  Episodes load lazily: `GET /api/video/tmdb/show/<tvId>/
  season/<n>` → `TmdbSeasonDetail {season_number,
  overview?, poster_url?, episodes: [{episode_number
  (required), title?, overview?, air_date?,
  runtime_minutes?, rating?, still_url?}]}`. Episode ids are
  synthesized: `seasonNumber * 10000 + episodeNumber`.
- Activating an episode (the strip, and the focused-episode
  button in the TV hero) calls `requestEpisode` — a no-op
  when a result already exists for that (season, episode):
  `POST /api/video/requests {kind: "episode", tmdb_id, title,
  year: null, poster_url: null, season, episode, get:
  mode("show") == "download"}`. The per-episode label uses the
  same result mapping; with no result: mode `"download"` →
  **"Get episode"**, else **"Request episode"**.
- Episode rows show the still (falling back to the backdrop),
  an **"E<n>"** corner tag; the season view keeps the
  whole-show request button (the requester's main label).

## Cast and More Like This

- Cast shelf: `cast.take(24)` → `PersonDetail(tmdbId, name)`
  when the member's tmdbId is non-null.
- More Like This: `(recommendations + similar)` de-duplicated
  by tmdbId, take 18 → `extraTitleDestination(x)`:
  `library_id != null && kind == "show"` → ShowDetail(lib);
  `library_id != null` → MovieDetail(lib); otherwise →
  UnownedTitle(x.kind, x.tmdbId, x.title, x.poster).

## Endpoints

| call | endpoint |
|---|---|
| modes | `GET /api/video/requests/options` |
| title | `GET /api/video/tmdb/<kind>/<tmdbId>` |
| season | `GET /api/video/tmdb/show/<tvId>/season/<n>` |
| request | `POST /api/video/requests` (any HTTP code parses) |

## Roku port notes

- Logic: `source/player/unownedlogic.brs` (`uo*`): the title
  and extras parses, the meta line, the request label machine,
  the request body (a variant of the calendar's
  `utCalRequestBody` that carries the poster), the result
  parse, the season parse, `uoExtraDestination`,
  `uoSimilarMerged`.
- Screen: `components/screens/UnownedScreen.brs/.xml`,
  pushed, PersonScreen-style rows. The redirect replaces the
  screen: the screen emits the detail navigation plus a
  `closeRequest`, and the shell pops it before pushing the
  detail (the ShareScreen close pattern).
- ApiTask outcomes map to the requester's results:
  `http_error` parses `task.response` with `task.httpCode`;
  `unreachable` → Error("Network error"); `unauthorized` →
  the shell's device-revoked hand-off.
- Artwork-derived ambient color is absent port-wide (existing
  marked divergence); the hero follows suit.
