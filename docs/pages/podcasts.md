# Page study — Podcasts (the hub page)

Orientation for the port. The Android code governs; where this study
and the code disagree, the code wins. Base: Android main
`dece11dcae117ae8aa5eea50adb793068583615a` (app 0.8.4).

## Android sources

- `android/app/.../player/ListeningScreens.kt` — `PodcastsScreen`,
  plus the shared listening pieces it is built from (`HubTitle`,
  `Shelf`, `ListenCard` / `ListenArt`, `ListenHero`, `ListenBackdrop`,
  `HeroButtons`, `PrimaryListenButton`, `PodcastFeeds`).
- `android/core/player/.../ListeningShelf.kt` — `PodcastShelf`
  (`latest`, `episodeKey`, `pubEpoch`, `state`, `length`, `age`)
  and `BookShelf.timeLeft` (reused for podcast labels).
- `android/core/player/.../PlayerApiClient.kt` — `fetchPodcastSubs`,
  `fetchPodcastShow`, `fetchListening`, `fetchWatchedIds`,
  `podcastAudioUrl`.
- `android/core/player/.../PlayerModels.kt` — `PodcastSub`,
  `PodcastShow`, `PodcastEpisode`, `ProgressRow`.

## Destinations

- Sidebar **Podcasts** → `PodcastsScreen`.
- A show card (the "Your shows" grid) and the hero's **"Show"**
  button → `onPodcastClick(sub)` → the show's detail page (see
  `podcast-detail.md`).
- An episode card (hero, Continue listening, New episodes) plays
  the episode directly — there is no episode detail page.

## The page

The page sits on `ListenBackdrop` (the hero episode's art as the
ambient backdrop — see Port notes). Content is one `LazyColumn`:

1. **Title line** (`HubTitle`): **"Podcasts"** + `"<N> show"` /
   `"<N> shows"` (the subscription count).
2. **Hero** (only when a hero episode exists): big art (200dp),
   eyebrow **"Continue listening"** when the hero is a resumed
   episode, else **"Newest episode"**; title = the episode title;
   lines: the show title, then `age · length` (whichever parts
   exist, joined `"  ·  "`). When resuming, a progress bar with
   the time-left label. Buttons: **"Resume"** / **"Play"**
   (primary) and **"Show"** (opens the show's page).
   The hero episode is: the first in-progress progress row whose
   episode is among the loaded feeds (the resume candidate); else
   the first of the cross-show latest list that is not played;
   else none — note it does **not** fall back to a played latest
   episode, so a fully-played library has no hero, only the title.
3. **"Continue listening"** shelf — the remaining in-progress
   episodes (the hero's row dropped), in progress order. Card:
   episode title, line = show title, bar = the row's fraction.
   Click plays at the saved position.
4. **"New episodes"** shelf, note **"from your shows"** —
   `PodcastShelf.latest` (below), cards wider than the standard
   card (TV 190dp). Card line: `"<show title> · <age>"`; bar =
   that episode's in-progress fraction when it has one; check
   when played. Click plays, resuming when the episode is in
   progress.
5. **"Your shows"** — a grid (not a shelf): cards laid out in rows
   of the computed column count (TV card 158dp, gap 18dp; the grid
   card width is the row width divided evenly). Card: show title,
   line = the show's author, corner badge `"<N> new"` when the
   show has new episodes (below). Click → the show's page.

States: while the first load runs and there are no subs,
`LoadingBox`. A load Error with no subs →
`RetryBox("Couldn't load your podcasts")` (tap retries). No subs
after a successful load → `EmptyPage("Podcasts", "No podcasts
yet", "Follow a podcast on SoulSync's Podcasts page and its
episodes show up here.")`. `DeviceRevoked` → `onDeviceRevoked()`.

## Where the data comes from

- `GET /api/podcasts/watchlist` — `fetchPodcastSubs` → the
  envelope's `podcasts` list of `PodcastSub { id, feed_url, title,
  author, artwork_url, episode_count, description }`.
- `GET /api/podcasts/show?url=<feedUrl>` — `fetchPodcastShow`, one
  per subscription, for the first **24** subs only, at most **4 in
  flight** (a semaphore; the server caches feeds). The answer's
  envelope `show` is the `PodcastShow`; a null show with an
  `error` string is an Error. Results are cached in the
  session-wide `PodcastFeeds.shows` map keyed by feed URL, so the
  detail page opens instantly for a show the hub already read.
  A show whose feed fails is simply absent from the shelves (its
  grid card still draws, with no "new" count).
- `GET /api/player/continue?item_type=audiobook,podcast_episode&limit=50`
  — `fetchListening` → progress rows; the hub keeps only
  `item_type == "podcast_episode"`. Refetched whenever
  `ProgressTicks.tick` changes (a play saved a new position).
- `GET /api/player/watched?item_type=podcast_episode` —
  `fetchWatchedIds("podcast_episode")` → the played id set (episode
  keys, below). Same tick refetch.
- Artwork: `artwork.resolve(episode.artworkUrl ?: sub.artworkUrl)`
  for episodes, `artwork.resolve(sub.artworkUrl)` for shows.
- Playback stream: an episode plays through the server relay,
  `podcastAudioUrl(enclosureUrl)` =
  `<base>/api/podcasts/audio-proxy?url=<url-encoded enclosure>` —
  never the enclosure URL directly (the player's connection trusts
  only this server).

The warm cache (`HomeWarmCache.podcasts`) seeds the subs on entry
for the same base URL; the Roku shell has no cross-screen warm
cache, so the Roku hub always loads (the listening pages' standing
divergence — the `PodcastFeeds` session cache, however, is a
within-page-family cache the port should keep between hub and
detail).

## Shelves, state and progress rules

- **Episode key** (`PodcastShelf.episodeKey`): `(guid ?:
  enclosureUrl ?: title)` truncated to **200 chars**. Every
  progress/played lookup uses this key, not a server id.
- **Latest** (`PodcastShelf.latest`, limit 24): from each loaded
  show, its first **6** episodes **that have an enclosure URL**,
  keeping only episodes whose `pubDate` parses (`pubEpoch`:
  OffsetDateTime, else RFC 1123, else the first 10 chars as a
  local date at UTC); all of them sorted by epoch **descending**,
  take 24.
- **"New" count per show**: episodes whose `PodcastShelf.state`
  is `NEW`: not played, not in progress, and published **within
  the last 7 days** (`nowSec − pubEpoch < 7 × 86_400`). Played
  wins over in-progress wins over new; anything older or
  dateless is `NONE`. The hub computes this with an **empty**
  in-progress set, so an in-progress episode published this week
  still counts as new here (the detail page passes the real set).
- **In progress** on this page: a progress row with
  `!finished && positionSeconds > 0`. Its fraction is
  `positionSeconds / durationSeconds` clamped (0 when the row has
  no positive duration).
- **Age** (`PodcastShelf.age`, local timezone): `"Today"` (same
  day or future), `"Yesterday"`, the weekday (`"Tue"`) under 7
  days, `"Nov 27"` within the same year, `"Nov 27, 2024"` before.
- **Length** (`PodcastShelf.length`): minutes rounded
  (`(seconds + 30) / 60`): `"38m"` under an hour, else
  `"1h 4m"`; null without a positive duration.
- **Time left** (`BookShelf.timeLeft`, shared with books):
  `"Almost done"` at ≤ 1 minute left, `"<m>m left"` under an
  hour, `"<h>h <m>m left"`; null without a duration.
- Played state never dims hub cards except the New episodes
  check; the hero skips played episodes as described above.

## Actions and API writes

This page writes nothing itself. Its actions are plays and
navigation:

- Play an episode: `coordinator.playAudio(ActivePlayable(itemType
  = "podcast_episode", itemId = episodeKey, title, subtitle = show
  title, streamUrl = podcastAudioUrl(enclosureUrl)).resumeAt(posMs))`
  where `posMs` is the episode's saved position (0 when not in
  progress; `resumeAt` with 0 leaves the intent untouched, with
  > 0 it becomes `StartIntent.RESUME`). The playback coordinator
  is **not in this milestone**.
- An episode with no enclosure URL is never offered for play by
  the shelves (latest filters it out); the grid/hero never carry
  one either.

## Focus / keys (TV)

- The page opens on the hero's primary button (`rememberOpenOnPlay`:
  focus is requested until the button reports focus or any key is
  pressed; the hero block holds the list scrolled to the top
  while its buttons hold focus). With no hero, focus starts on
  the first shelf/grid card by the shell's default.
- Cards are single stops; the grid is a windowed column of card
  rows like the other hubs. Left at a row's start opens the
  sidebar (shell shuttle); Back pops the stack.

## Port notes (BrightScript / SceneGraph)

- **Artwork-derived ambient colour + faded artwork backdrop**:
  `ListenBackdrop` extracts the art's colour
  (`rememberMusicAmbientColor`), draws the art itself top-right
  at 0.30 alpha, and layers horizontal/vertical gradients of that
  colour over it. SceneGraph cannot sample bitmap pixels — the
  Roku listening pages sit on the theme canvas with the art drawn
  faded, the same standing divergence as the detail pages. Flag
  it; do not invent a colour picker.
- **The 4-at-a-time feed fan-out** is a client concurrency rule,
  not a visual one: the Roku loader must keep it (24 subs max,
  4 in flight) or a large subscription list hammers the server
  exactly as the Android comment warns the server cache makes
  unnecessary.
- No HTML text and no context menus on this page.

## Deferred (not this milestone)

- **Playback coordinator**: all plays hand it an `ActivePlayable`;
  Roku emits the play request to the shell's stub. Progress saving
  during playback (which drives `ProgressTicks`) is the
  coordinator's, not this page's.

## Since the study (Dec 27, 2026)

- The hub asks for each show's 40 newest episodes, short
  (`limit=40&brief=1`), one show at a time on an older server. Whole
  feeds were 56 MB for 22 shows, and the Roku closed the app for it.
- A Roku loads the picture asked for last first, one after another.
  So the pictures in sight are asked for first (`lnArtNear`,
  `askArt`), the rest once those are there. YouTube, Podcasts and
  Audiobooks share it.
- Up from the first row reaches the small player.
