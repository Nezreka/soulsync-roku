# Page study — YouTube channel detail (a channel is a show)

Orientation for the port. The Android code governs; where this study
and the code disagree, the code wins. Base: Android main
`dece11dcae117ae8aa5eea50adb793068583615a` (app 0.8.4).

## Android sources

- `android/app/.../player/TvYoutubeChannelDetail.kt` —
  `TvYoutubeChannelDetail` (the TV page; there is no separate phone
  layout in this milestone's sources — the composable is the TV
  one), `TvYoutubeVideoButtons`, `TvUnwatchedOnlyButton`,
  `nextYtVideo`, `ytClock`, `ytViews`.
- `android/app/.../player/YoutubeChannelParts.kt` —
  `ytChannelSeasons` / `ytSeason` (years as seasons),
  `ytInitialResult`, `ytWantedAfter`, `requestYtVideo`,
  `ytRequestLabel`, `ytRequestDone`, `TvYoutubeRequestButton`.
- `android/app/.../player/YoutubeWatchedParts.kt` — `ytChannelLine`
  (shared with the hub), `ytChannelContext`, `ytUnwatchedIds`,
  `YtMarkAsk` (the bulk-mark dialog).
- `android/core/player/.../PlayerModels.kt` — `ytMarkWords`
  (`PlayerModels.ytMarkWords`), `YtChannel`, `YtVideo`.
- `android/app/.../player/ResumeControls.kt` —
  `rememberResumePoint` (the hero's and the focused video's resume
  points); `android/core/player/.../ResumeRules.kt` — the
  thresholds.
- Shared TV detail pieces (studied with the show page, reused
  as-is): `TvShowTabs`, `TvSeasonsShelf`, `TvSeasonHero`,
  `TvSeasonStrip`, `TvHeroButton`, `TvStartOverButton`,
  `TvFocusableSynopsis`, `TvTextPanel`, `TvWatchedTag`,
  `TvDetailTopRightHud`.

## Destinations

- Opened from the YouTube hub (channel card, a by-channel rail's
  **"Channel"** action) and from a video card anywhere, which
  passes `focusVideoId` so the page opens on that video's year
  with it focused.
- Back from a year view returns to the channel hero (an in-page
  `BackHandler` clears the year tab before the shell pops); Back
  at the hero pops the shell's stack.

## The page

The channel is presented exactly as a show: **years are seasons,
videos are episodes, numbered within their year oldest first**.
The backdrop is the channel banner (`artwork.resolve(channel.banner)`),
falling back to the newest video's thumbnail (newest by
`publishedAt` string). While loading, `LoadingBox`. A load Error
is swallowed — the page then draws with no channel (title = the
fallback title passed in) and no videos.

### Hero (no year selected)

Top: the year tab strip (`TvShowTabs`) — one tab per year,
**"Show"**-style: the strip's first entry is the channel itself,
then each year newest first; a year with no parseable date groups
under year `0`, titled **"Undated"**.

Hero block:

- Avatar (64dp, circle) beside the title.
- Meta line, parts joined `"  ·  "`, blank parts dropped:
  the channel **handle**, `"<N> Year"` / `"<N> Years"` (the season
  count), `"<N> video"` / `"<N> videos"` (all videos), `"<N>
  downloaded"` (only when > 0), **"YouTube"**. When every video
  is watched, a watched tag (`TvWatchedTag`) follows the line.
- Description (when non-blank): a focusable synopsis; OK opens
  the full text in `TvTextPanel` (title = channel title, subtitle
  = handle).
- Buttons, in order:
  1. **Play / Resume** for the "next" video (below): label
     `"Play <title truncated to 28 chars + …>"`, or when a resume
     point exists `ResumeRules.resumeLabel(point) + " · " +
     <truncated title>` — i.e. **"Resume 12:34 · Some video titl…"**.
     Only drawn when a next video exists.
  2. **Start over** (`TvStartOverButton`) — only while that resume
     point is > 0.
  3. **"Mark watched"** / **"Watched"** (check-circle icon and the
     active state when all watched) — opens the bulk-mark ask for
     the whole channel. When there is no next video, this button
     takes the page's opening focus instead of Play.
  4. **"Unwatched"** toggle — filters the page to the frozen
     unwatched set (below).
- Under the hero, the years shelf (`TvSeasonsShelf`, heading
  **"1 Year"** / **"<N> Years"**, count word **"Video"**): one
  poster card per year. A year's poster is the server-composed
  season poster of its newest **downloaded** video
  (`/api/player/youtube-poster/<videoId>`, resolved through
  artwork), else the channel avatar. OK on a year opens its view
  with the strip focused.

The "next" video (`nextYtVideo`): among **downloaded** videos
only, newest first by `publishedAt`: the first unwatched, else
the first. Null when nothing is downloaded — then there is no
Play button at all.

### Year view (a year tab selected)

- `TvSeasonHero` for the focused episode, with a meta line built
  from the focused video: the pretty date (`"MMM d, yyyy"` from
  `publishedAt`), `ytClock(durationSeconds)` (only when > 0),
  `ytViews(views)` (only when views present), **"Downloaded"**
  (only when downloaded); joined with three spaces.
- `TvSeasonStrip`: the year's episode cards in episode order.
  A video **without a file is a missing episode**: dimmed, tagged
  with its wanted state, `undatedIsMissing = true` (an undated
  video also reads as missing). Corner tag on each card = the
  duration clock. No rank/wanted badges row (`badges = false`).
  Activating a card: a downloaded video plays; a missing one does
  not play — activation just moves focus to its request button
  below the strip.
- Under the strip, the focused video's button row
  (`TvYoutubeVideoButtons`):
  1. Downloaded: **"Play"**, or `ResumeRules.resumeLabel(point)`
     (**"Resume 12:34"**) when its resume point is > 0; plus
     **Start over** while the point is > 0.
     Missing: the **request button** in Play's place (below).
  2. **"Mark watched"** / **"Watched"** for this video (hidden for
     guests).
  3. **"Mark year watched"** / **"Mark year unwatched"** (hidden
     for guests) — opens the bulk-mark ask for the year.

### The request button (a video with no file)

What a missing video may do is decided by the profile's request
mode for YouTube (`fetchVideoRequestOptions().youtube`, default
`"ask"` while it loads): `"download"`, `"ask"`, or anything else =
not available. One video at a time — there is **no "get all"** for
a channel. Labels (`ytRequestLabel`):

| state | label |
| --- | --- |
| already wanted `"requested"` | **"Already requested"** (starts done) |
| already wanted (any other non-null, non-`"failed"` value, e.g. `"downloading"`) | **"On the way"** via `Got` — see below |
| no request yet, mode `"download"` | **"Get video"** |
| no request yet, mode `"ask"` | **"Request video"** |
| mode neither download nor ask | **"Not available"** (not primary, no-op) |
| request in flight | **"Requesting…"** |
| after: got | **"Added to wishlist"** |
| after: asked | **"Requested"** (or "Already requested" when the server says already) |
| after: on the way | **"On the way"** |
| after: owned | **"In library"** |
| after: error | the server's message |

The initial state comes from the episode's `wanted` tag
(`ytInitialResult`): null or `"failed"` → no request yet;
`"requested"` → Asked(already = true); anything else → Got.
Done states (got / asked / on the way / owned) disable the button
and show the check icon. A completed request rewrites the video's
wanted tag for the rest of the visit (`ytWantedAfter`: Got →
`"wanted"`, Asked → `"requested"`, OnTheWay → `"downloading"`).

## Where the data comes from

On entry, in parallel effects:

- `GET /api/player/youtube/channel/<channelId>` —
  `fetchYoutubeChannel` → `{ channel, videos }`.
- `GET /api/player/watched?item_type=youtube` —
  `fetchWatchedIds("youtube")` → the id set (covers an older
  server whose videos carry no `watched` flag).
- `GET /api/video/requests/options` —
  `fetchVideoRequestOptions` → `modes.youtube` (the request mode;
  a missing modes object reads as `"none"` per kind).
- Resume points, per video when needed: `GET
  /api/player/progress?item_type=youtube&item_id=<id>` —
  `fetchProgress` via `rememberResumePoint` (hero's next video,
  and the focused video in the year view — the latter only when
  the video is downloaded; a missing video passes a null id and
  reads 0). Refetched whenever `ProgressTicks.tick` changes (a
  play saved a new position).
- Artwork: banner/avatar/thumbnails via `artwork.resolve`; the
  year poster path `/api/player/youtube-poster/<videoId>` is a
  server path resolved the same way.

## Watched / progress / resume rules

- A video is watched when a local override says so, else
  `video.watched || video.id ∈ watchedIds`.
- Episodes carry the same rule into the season model: watched →
  the check and **no progress bar**; unwatched → the bar is
  `video.progress` (`ytProgress`: null at position ≤ 0 or with no
  positive duration, else position/duration clamped).
- Bulk marks ask first (`YtMarkAsk`): the words come from
  `ytMarkWords(what, unwatched, total)` where `what` is
  `"channel"` or the year's title (e.g. `"2026"`):
  - Not all watched: label/title **"Mark channel watched"** /
    **"Mark channel watched?"**, body **"<unwatched> unwatched
    video gets a check."** / **"… videos get a check."**
    (singular at exactly 1).
  - All watched (`total > 0 && unwatched == 0`): **"Mark channel
    unwatched"** / **"Mark channel unwatched?"**, body **"All
    <total> video goes back to unwatched, and where you were in
    each is forgotten."** / **"… videos go …"**.
  The dialog's text is `"<channel title>: <body>"`; buttons are
  the label above and **"Cancel"**; confirm takes focus after
  60 ms. Confirming flips local overrides for every video in the
  ask's set at once, then fires one write (below).
- **Unwatched filter**: turning it on freezes the set of currently
  unwatched video ids (`ytUnwatchedIds`); the seasons are rebuilt
  from that frozen set, so marking the focused video watched never
  pulls its card out from under the remote. Turning it off restores
  the full list. The button's active state is the filter being on.
- Resume point (`ResumeRules.resumePointMs`): the saved position
  counts only when **not finished and > 15 000 ms**
  (`RESUME_MIN_MS`); at or under that, or when finished, the point
  is 0 and every button reads as a fresh Play. An offline fallback
  exists in `rememberResumePoint` (a download's own saved place,
  when not watched) — downloads are a later subsystem; the Roku
  page reads the server point only.
- `ytClock(seconds)`: `"1:02:03"` over an hour, else `"14:05"`.
  `ytViews(n)`: `">= 1 000 000"` → `"1.9M views"` (one decimal,
  `".0"` dropped), `">= 1 000"` → `"194K views"`, else
  `"<n> views"`.
- Season building (`ytChannelSeasons`): group by the first 4 chars
  of `publishedAt` parsed as an int (unparseable/missing → year 0,
  "Undated"); years sorted **descending**; within a year, videos
  sorted by `publishedAt` string **ascending** and numbered from 1;
  `episodeTotal` = the year's count, `episodeOwned` = its
  downloaded count; an episode's `runtimeMinutes` =
  `(durationSeconds + 59) / 60` (null without a duration).
- Initial focus in a year: the `focusVideoId`'s episode when it is
  in that year, else the first **owned and unwatched**, else the
  first unwatched, else the last episode.

## Actions and API writes

- `POST /api/player/watched` — `markWatched`, body
  `{"item_type", "item_id", "watched"}` (+ `"item_ids"` when
  given):
  - one video: `("youtube", videoId, !watched)`.
  - whole channel: `("youtube_channel", channelId, next)` — the
    server's own list, past the page's 400-video page size.
  - one year: `("youtube", channelId, next, itemIds = the year's
    video ids)` — note the item type stays `"youtube"` and the
    **channel id** is the item id; the year's ids ride in
    `item_ids`.
- `POST /api/video/requests` — `requestYoutubeVideo` via
  `postVideoRequest`, body `{"kind": "youtube", "youtube_id":
  videoId, "title", "get": mode == "download"}` plus, when the
  channel id is non-blank, `"channel": {"youtube_id": channelId,
  "title": channelTitle}`. The answer maps to
  `VideoRequestResult`: `success && got` → Got; `success` →
  Asked(already); `on_the_way` → OnTheWay; an error containing
  "already in the library" → Owned; else Error(message).
- Play: `coordinator.playVideo(ActivePlayable(itemType =
  "youtube", parentId = channelId, durationMs = durationSeconds ×
  1000, resumePositionMs = atMs, startIntent))` with intent AUTO
  for a plain play, RESUME / START_OVER from the resume buttons —
  the playback coordinator is **not in this milestone**.

## Focus / keys (TV)

- The page opens on the hero Play button (`FocusOnOpen`: focus is
  re-requested until the button reports focus or the user presses
  any key; it yields while the video overlay is open). With no
  Play button, the Mark watched button holds that requester.
- Switching year tabs scrolls the list to the top; returning to
  the hero re-focuses Play after 120 ms.
- Opening a year from the shelf focuses the episode strip;
  opening it from a tab does not (focus stays on the tabs).
- In the year view, activating a missing video moves focus to its
  request button (`videoActionFocus`) instead of playing.
- Any key press marks the user as having acted, which stops the
  open-on-play focus holding.

## Port notes (BrightScript / SceneGraph)

- **Artwork-derived ambient colour**: Android extracts a colour
  from the backdrop bitmap (48px sample, `extractCinemaAmbientColor`)
  and animates the whole page background to it over 480 ms, with
  horizontal/vertical gradient scrims over it. SceneGraph cannot
  sample a loaded bitmap's pixels or animate a gradient wash the
  same way — **flagged divergence**: the Roku page sits on the
  profile theme's canvas with the backdrop drawn top-right, the
  same standing divergence as the movie/show detail pages. Do not
  invent a colour-extraction workaround.
- **The show-page machinery is reused, not duplicated**: years,
  the strip, and the hero are the TV show page's components with
  YouTube data poured into the `DetailSeason`/`DetailEpisode`
  model. The Roku port should do the same — feed the existing
  show-detail screen's model rather than building a parallel
  channel screen — or the two will drift.
- The description's full-text panel (`TvTextPanel`) is a plain
  text overlay; portable, but note it is a modal that takes focus
  and returns it on dismiss.
- No HTML rendering on this page (the description is plain text
  as served).

## Deferred (not this milestone)

- **Playback coordinator**: every Play/Resume/Start over hands it
  an `ActivePlayable`; Roku emits the play request to the stub.
- **Video-request subsystem**: the request button's write is a
  real endpoint (above), but the wishlist/request pipeline behind
  it (and the identical button on movie/show pages) is its own
  subsystem; the builder wires the button to the endpoint and
  marks the downstream flow as the stub it is on other pages.
- **Context menu**: this page has no long-press menu of its own in
  the TV layout (episode long-press is explicitly a no-op here);
  nothing to stub.
