# Page study — Podcast detail (one show, its episodes)

Orientation for the port. The Android code governs; where this study
and the code disagree, the code wins. Base: Android main
`dece11dcae117ae8aa5eea50adb793068583615a` (app 0.8.4).

## Android sources

- `android/app/.../player/ListeningScreens.kt` —
  `PodcastDetailScreen`, `EpisodeRow`, `RoundIcon`, and
  `PodcastText` (the HTML-to-plain-text conversion).
- `android/core/player/.../ListeningShelf.kt` — `PodcastShelf`
  (`episodeKey`, `pubEpoch`, `state`, `length`, `age`) and
  `BookShelf.timeLeft`.
- `android/core/player/.../PlayerApiClient.kt` — `fetchPodcastShow`,
  `fetchListening`, `fetchWatchedIds`, `markWatched`,
  `podcastAudioUrl`.
- Shared pieces: `ListenBackdrop`, `ListenHero`, `HeroButtons`,
  `PrimaryListenButton`, `AboutText`, `SortPill` (all in
  `ListeningScreens.kt`), `rememberResumePoint`'s sibling logic is
  inline here (the progress map, not the single-point fetch).

## Destinations

- Opened from the Podcasts hub (show grid card, the hero's
  **"Show"** button) with the `PodcastSub` in hand.
- Back pops to the hub. Episodes play in place; nothing navigates
  further from this page.

## The page

The page sits on `ListenBackdrop` (show art as the ambient
backdrop — see Port notes). One `LazyColumn`:

1. **Hero**: art (TV 220dp), eyebrow **"Podcast"**, title = the
   subscription's title, lines: the author (`sub.author ?:
   show.author`), then a meta line joined `"  ·  "`: `"<N>
   episode"` / `"<N> episodes"` (the feed's episode count),
   `"<N> unplayed"` (only when `0 < unplayed < total`),
   `"newest <age>"` (the age of the first episode in the feed,
   when it has a parseable date). Under it, the description
   (`show.description ?: sub.description`, run through
   `PodcastText.plain`) as an `AboutText` block (TV: focusable
   synopsis opening the full-text panel; the block is 82% width
   on TV).
   Buttons:
   - **"Resume"** / **"Play"** (primary) for the chosen episode
     (below) — absent when the feed has no playable episode.
   - **"Mark all played"** / **"All played"** (check-circle +
     active state when all played) — only when the feed has at
     least one episode.
   - **"More"** (⋯) — opens the context menu for the show (see
     Deferred).
2. **Up-next line** (only when a play episode exists):
   `"Resume: <episode title>"` when resuming, else `"Up next:
   <episode title>"`, dimmed, indented past the hero art on TV.
3. **Filter row**: the heading **"Episodes"** and pills
   (`SortPill`): **"All <N>"** always; **"Unplayed <N>"** only
   when `0 < unplayed < total`. The selected pill is accent-tinted;
   a focused pill inverts to white.
4. **Episode list**, or — when the Unplayed filter leaves nothing
   — the line **"You've heard them all."**

The play episode is chosen as: the first episode (feed order)
with a saved position that is not finished (the resume episode);
else the first **unplayed** episode with an enclosure URL; else
the first episode with an enclosure URL; else none.

States: if the show is already in the session cache
(`PodcastFeeds.shows`) the page draws at once; otherwise
`LoadingBox` until the fetch lands. A failed fetch with no cached
show → `RetryBox("Couldn't load <show title>")`. `DeviceRevoked`
→ `onDeviceRevoked()`.

### Episode row (`EpisodeRow`)

One wide row per episode, in feed order (the server/feed's order —
the page never re-sorts). The main body is one focus stop; two
round icon buttons trail it (below).

- Art: episode art else show art, 76dp on TV, dimmed to 0.55 alpha
  when played.
- A **NEW dot** (8dp accent dot) when the episode's state is NEW.
- Meta line, joined `"  ·  "`: the age label; then **time left**
  when in progress (from the progress row, falling back to the
  episode's own duration for the total), else the episode
  **length**; then **"Played"** when played. The line is
  accent-coloured when NEW, else white 55%.
- Title (≤2 lines), white at 60% when played.
- Description, plain-text (`PodcastText.plain`), white 50%: **1
  line on TV**, 2 on a phone.
- When in progress, a thin progress bar (160dp wide, 3dp tall)
  under the text, fraction = the row's `progressFraction`.
- Trailing buttons: **check / check-circle** — "Mark played" /
  "Mark unplayed" (its content descriptions; the active state
  tints it accent) — and **⋯ "More"**, which opens the episode's
  context menu (see Deferred; it is also the only route to the
  report dialog).

Selecting the row's body plays the episode: at its saved position
when in progress, else from 0. An episode with **no enclosure URL
does not play** — the tap is a no-op (it is still listed, and its
played toggle still works).

## Where the data comes from

- `GET /api/podcasts/show?url=<feedUrl>` — `fetchPodcastShow`
  (same call as the hub; the result is written back into
  `PodcastFeeds.shows`). Refetched on entry and on retry even when
  cached — the cache only removes the loading state.
- `GET /api/player/watched?item_type=podcast_episode` —
  `fetchWatchedIds` → the played key set.
- `GET /api/player/continue?item_type=audiobook,podcast_episode&limit=50`
  — `fetchListening`, kept as a map from episode key → progress
  row for `item_type == "podcast_episode"` only.
  Both refetch when `ProgressTicks.tick` changes.
- Artwork: `artwork.resolve(show.artworkUrl ?: sub.artworkUrl)`
  for the page; per episode `artwork.resolve(ep.artworkUrl ?:
  sub.artworkUrl)` — note the episode falls back to the
  **subscription's** art, not the fetched show's.

## State and played/progress rules

All rules are `PodcastShelf`'s (see `podcasts.md` for the shared
definitions): episode key = `(guid ?: enclosureUrl ?: title)`
truncated to 200; state = PLAYED (key in the played set) →
IN_PROGRESS (a progress row with `!finished && positionSeconds >
0`) → NEW (published < 7 days ago) → NONE. Unlike the hub, this
page passes its **real** in-progress key set, so an in-progress
episode is never counted NEW here. `allPlayed` = the feed has
episodes and every key is in the played set. The Unplayed filter
keeps episodes whose key is not in the played set (an in-progress
episode stays).

Local flips are immediate: toggling an episode or the whole show
updates the local played set first, then fires the write; a failed
write is not rolled back on this page (no error surface — the
next tick refetch re-reads the server's set).

## Actions and API writes

- `POST /api/player/watched` — `markWatched`, body
  `{"item_type", "item_id", "watched"}` (+ `"item_ids"` when
  given):
  - one episode: `("podcast_episode", episodeKey, next)`.
  - whole show: `("podcast_episode", sub.id as string, next,
    itemIds = every episode key in the feed)`.
- Play: `coordinator.playAudio(ActivePlayable(itemType =
  "podcast_episode", itemId = episodeKey, streamUrl =
  podcastAudioUrl(enclosureUrl)).resumeAt(savedMs))` — the
  playback coordinator is **not in this milestone**.

## Focus / keys (TV)

- The page opens on the primary Play/Resume button
  (`rememberOpenOnPlay`, keyed by the show id: focus holds until
  the button reports focus or any key is pressed; the hero holds
  the list at the top while its buttons hold focus). With no
  playable episode, no button takes the opening request and focus
  falls to the shell default.
- The episode row's body, its played toggle, and its ⋯ are three
  separate stops in a line; focus on the body shows the TV art
  focus treatment (white ring + lift, never a fill).
- The filter pills are stops above the list.

## Port notes (BrightScript / SceneGraph)

- **HTML text rendering**: feed descriptions arrive as HTML.
  Android runs them through `android.text.Html.fromHtml` (legacy
  mode) after turning `</p>` / `<br>` into newlines, then strips
  any remaining tags with a regex, collapses spaces per line, and
  caps blank runs at one empty line (`PodcastText.plain`).
  SceneGraph labels do not render HTML — the port must reproduce
  `PodcastText.plain` as a **text transform** (tag strip + entity
  decode + the paragraph/newline rules) and feed the label plain
  text. Flag the entity decoding specifically: BrightScript has
  no HTML entity decoder built in, so the common entities
  (`&amp;`, `&nbsp;`, numeric refs) need an explicit small table;
  do not promise full `fromHtml` parity.
- **Artwork-derived ambient colour**: `ListenBackdrop` — same
  flagged divergence as the Podcasts hub.
- The full-text panel for the description (`AboutText` → TV
  synopsis → `TvTextPanel`) is a modal text overlay; portable,
  but it must take and return focus like the channel page's.

## Deferred (not this milestone)

- **Playback coordinator**: plays hand it an `ActivePlayable`;
  Roku emits the play request to the stub.
- **Context menu**: the show's "More" button and every episode's
  ⋯ build a `MediaContextItem` for the context-menu subsystem —
  **not in this milestone**. On Roku those two buttons are not
  drawn; the played toggle (a real button on Android, not a menu
  entry) **is** built.
- **Report dialog**: an episode's report action exists only inside
  its context menu (`onReport` → `ReportIssueDialog` for
  `podcast_episode`). With the menu deferred, the report dialog is
  deferred with it — mark it as a stub, do not add a separate
  report button Android doesn't have.

## Since the study (Dec 27, 2026)

- Same frame as the book's page, see `audiobook-detail.md`.
- Only the episodes near the screen are drawn. A show with thousands
  opens like one with ten, and ticking one keeps the row you're on.
- The feed is asked for with `brief=1`: titles, dates, lengths and the
  start of each text. A server that doesn't know it sends everything,
  and it's cut down as it comes in.
- An episode's sound goes through the server, which wants to know who
  asks. The player sends the sign-in there and nowhere else.
- Still not here: More and the report window.
