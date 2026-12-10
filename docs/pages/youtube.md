# Page study — YouTube (the hub page)

Orientation for the port. The Android code governs; where this study
and the code disagree, the code wins. Base: Android main
`dece11dcae117ae8aa5eea50adb793068583615a` (app 0.8.4).

## Android sources

- `android/app/.../player/YouTubePodcastAudiobookScreens.kt` —
  `YouTubeScreen` only (the file also holds nothing else for this
  milestone; podcasts/audiobooks live in `ListeningScreens.kt`).
- `android/app/.../player/PageRows.kt` — `rememberPageRows(api,
  "youtube")`: the For You rows come from the page-layout contract.
- `android/core/player/.../PageShelves.kt` — `PageShelves.youtube`
  (the rows cut from the videos themselves) and
  `DEFAULT_ROWS["youtube"] = [continue, latest, channels,
  downloaded, by-channel]` (`continue`/`latest`/`downloaded`/
  `by-channel` are `"wide"`, `channels` is `"standard"`, all on).
- `android/app/.../player/YoutubeWatchedParts.kt` — `ytChannelLine`,
  `ytChannelContext`, `YtChannelMarkAsk` / `YtMarkAsk` (the bulk-mark
  ask used from the channel cards).
- `android/core/player/.../PlayerModels.kt` — `YtVideo`,
  `YtChannel` (`unwatchedBadge`, `allWatched`), `YtOverviewResponse`
  (`downloadedVideos` fallback), `ytProgress`.
- `android/core/player/.../PlayerApiClient.kt` —
  `fetchYoutubeOverview`, `markWatched`, `fetchPageLayout` (via
  `rememberPageRows`).

## Destinations

- Sidebar **YouTube** → `YouTubeScreen`.
- A channel card (square card on For You / Channels) →
  `onChannelClick(channelId, channelTitle)` → the channel detail
  page (see `youtube-channel.md`).
- A video card → `openYt`: when the video has a non-blank
  `channelId` and the shell supplied `onVideoClick`, it opens its
  channel page focused on that video
  (`onVideoClick(channelId, channelTitle ?: "Channel", videoId)`);
  otherwise it plays the video directly. Play is therefore **not**
  the card's click on the hub — it is one more press on the channel
  page (the hero's Play button is the exception: it plays).

## The page

Header: `BrowseHeaderAndTabs`, title **"YouTube"**, four sub-tab
pills (`YtTab`): **For you**, **Downloaded**, **Channels**,
**Categories**. The page opens on For you. On TV the background is
a radial wash of accent at 0.12 over the canvas ink, and content
starts at a 62dp left inset (the sidebar rail zone).

Loading / empty: while the first load runs, `LoadingBox`. If after
loading both `channels` and the combined video list are empty:
`EmptyPage("YouTube", "No channels yet", "Follow a channel in
SoulSync and its videos show up here.")`. A load **Error** is
swallowed (`Unit`) — the page then shows whatever it already had
(or the empty page); there is no retry box on this screen, unlike
the listening hubs. `DeviceRevoked` → `onDeviceRevoked()`.

The combined list everywhere below is
`videos = (downloads + latest).distinctBy { it.id }` (downloads
win on a duplicate id).

### For you (the default tab)

A vertical `LazyColumn` (bottom padding 28dp):

1. **Hero spotlight** (only when a lead exists) — the lead is
   `downloads.firstOrNull() ?: latest.firstOrNull()`. Eyebrow
   **"Latest Video"**, title = the video title, subtitle = its
   channel title, backdrop = its thumbnail. Its Play action plays
   the lead directly (`playYt`).
2. **The arranged rows**, in the order `pageRows.rows` gives (the
   on rows only; until the layout lands — or if it fails —
   `DEFAULT_ROWS["youtube"]` stands). Four row ids are built by
   the screen itself; any other row id is cut from the videos by
   `PageShelves.youtube` (below); a row id that matches neither
   draws nothing.

   | row id | piece |
   | --- | --- |
   | downloaded | **"Latest Downloads (N)"** rail, action **"All"** → Downloaded tab; `downloads.take(24)` |
   | latest | **"New From Followed Channels"** rail (no action); `latest.take(24)` |
   | channels | **"Followed Channels (N)"** rail, action **"All"** → Channels tab; every channel |
   | by-channel | one rail per channel, title = the channel title, action **"Channel"** → that channel's page; at most 10 channels, 12 videos each |
   | continue | **draws nothing** — see Port notes / surprises |
   | this-week / quick / sit-down / long / most-viewed | `PageShelves.youtube` shelves (below) |

   By-channel membership: a video belongs to a channel when
   `video.channelId == channel.id || video.channelTitle ==
   channel.title` (the title match is a fallback for videos with
   no/foreign channel id); channels with no matching videos are
   skipped; the list is built from `videos` (downloads + latest).

   `PageShelves.youtube(rowId, videos, nowMs)` — `videos` first
   de-duplicated by id, every shelf capped at `SHELF_SIZE = 24`:
   - `this-week` → **"This week"**: `publishedAt` parses (Instant,
     else OffsetDateTime, else the first 10 chars as a UTC date)
     and is `>= nowMs − 7 × 86_400_000`.
   - `quick` → **"Quick watches · under 10 minutes"**:
     `durationSeconds` (null → 0) in `1..599`.
   - `sit-down` → **"Sit-down watches · 10 to 30 minutes"**:
     duration in `600..1799`.
   - `long` → **"Long watches · 30 minutes or more"**: duration
     `>= 1800`.
   - `most-viewed` → **"Most viewed"**: `views > 0`, sorted by
     views descending.
   - Any other row id → null (no shelf).

   A shelf with no items draws nothing.
3. **"Customize this page"** button (`CustomizePageButton`) at the
   foot, opening `PageRowsEditor(pageRows, "YouTube")` — the
   page-rows editor subsystem, **not in this milestone** (see
   Deferred).

Video cards (`WideMediaCard`): title, subtitle = channel title,
thumbnail, progress bar, watched check (rules below). Channel
cards (`SquareMediaCard`, width 112dp on this rail): title,
subtitle = `ytChannelLine(left, "<downloadedCount> downloaded")`,
avatar, badge = `unwatchedBadge`, watched check = `allWatched`
(rules below).

### Downloaded tab

The list is `downloads.ifEmpty { videos }` (so with no downloads
it shows every known video). Empty → `EmptyBox("No downloaded
YouTube videos yet.")`. Otherwise a vertical list of wide rows:
118×68dp thumbnail (progress bar along its bottom, watched corner
check top-end), title (≤2 lines), channel title (1 line), and a
⋯ `MoreActionsButton` (context menu, actions only — see Deferred).
Row click = `openYt` (channel page, not direct play).

### Channels tab

Empty → `EmptyBox("No YouTube channels followed yet.")`.
Otherwise an adaptive grid (TV min 220dp, else 140dp) of
`SquareMediaCard`s: subtitle = `ytChannelLine(left, "<downloadedCount>
videos")` — note **"videos"** here vs **"downloaded"** on the For
You rail for the same count. Click → the channel page.

### Categories tab

Three rails cut from `videos` by duration (same bands as the
shelves, each `take(18)`): **"Quick watches · under 10 minutes"**
(`1..599`), **"Sit-down watches · 10 to 30 minutes"**
(`600..1799`), **"Long watches · 30 minutes or more"** (`>= 1800`).
A video with no duration (null → 0) is in **none** of them. If all
three are empty, one fallback rail **"All Videos"** with
`videos.take(24)`.

## Where the data comes from

One load on entry (`LaunchedEffect(api)`):

- `GET /api/player/youtube` — `fetchYoutubeOverview` →
  `YtOverviewResponse { channels, downloads, latest, videos
  (legacy) }`. The screen uses `channels`, `latest`, and
  `downloadedVideos`, **not** the raw `downloads` field:
  `downloadedVideos = downloads.ifEmpty { legacyVideos.filter {
  it.downloaded }.ifEmpty { legacyVideos } }`.
- `GET /api/player/page-layout/youtube?device=<screen id>` —
  `fetchPageLayout` via `rememberPageRows` (device id from
  `PlayerDevicePrefs.layoutDeviceId`).
- Artwork: a video's thumbnail is
  `artwork.resolve(video.thumbnail) ?: artwork.forItem("youtube",
  video.id)`; `forItem` is the permanent
  `https://i.ytimg.com/vi/<id>/mqdefault.jpg`. `resolve` also
  normalises expiring `i.ytimg.com` `*_custom_*`/`?sqp=` URLs to
  `hqdefault.jpg` and `yt3.googleusercontent.com …=s0` avatars to
  `=s512`. A channel's avatar is `artwork.resolve(channel.avatar)`
  with no fallback.
- Streams (playback only): `streamUrl("youtube", id)` =
  `<base>/api/player/stream/youtube/<id>`.

The warm cache (`HomeWarmCache`) seeds channels/downloads/latest
when Home already fetched them for the same base URL (a hit needs
any one of the three lists non-empty); a hit also skips the
loading state. The Roku shell has no cross-screen warm cache, so
the Roku page always loads — the same standing divergence as the
Music page.

## Watched / progress rules

- Per-video watched: a local override map (`watchedNow`) wins,
  else the server's `video.watched`. Toggling writes the override
  at once, then fires `markWatched` (below).
- Progress bar: **null (no bar) when watched**; otherwise
  `video.progress` = `ytProgress(positionSeconds, durationSeconds,
  watched)`: null when watched, when `positionSeconds <= 0`, or
  when there is no positive duration; else
  `positionSeconds / durationSeconds` clamped to `0f..1f`. A
  finished video shows the check, never a full bar.
- Channel "left" count: a local override map (`channelLeft`)
  wins, else the server's `channel.unwatchedCount` (nullable —
  null from an older server).
- `ytChannelLine(left, rest)`: `"<left> unwatched · <rest>"` when
  `left != null && left > 0`, else just `rest`.
- Card badge (`YtChannel.unwatchedBadge`): the count as text when
  `unwatchedCount > 0` (`"999+"` above 999), else null.
- Card check (`YtChannel.allWatched`): true only when
  `unwatchedCount == 0 && (videoCount > 0 || downloadedCount > 0)`
  — a channel with no videos at all shows neither badge nor check.
- Guests: the channel context's mark action is suppressed for a
  guest (`leftOf(ch).takeUnless { guest }` → null left → no mark
  action); video cards keep their own watched toggle.

## Actions and API writes

- `POST /api/player/watched` — `markWatched(itemType, itemId,
  watched, itemIds?)`, body
  `{"item_type", "item_id", "watched"}` plus `"item_ids": [...]`
  only when a non-empty list is passed. Used here as:
  - video toggle: `markWatched("youtube", videoId, watched)`.
  - whole channel (from the ask dialog's confirm):
    `markWatched("youtube_channel", channelId, watched)`.
- Channel bulk mark flow: the channel card's context action (label
  from `ytMarkWords("channel", left, total)` — see
  `youtube-channel.md` for the exact words) opens
  `YtChannelMarkAsk`; confirming sets `channelLeft` to `0` (mark
  watched) or to `maxOf(videoCount, downloadedCount,
  unwatchedCount ?: 0)` (mark unwatched), flips every local video
  of that channel (`channelId` match only — not the title
  fallback), and fires the write above. No confirm, no write.
- Play (hero only, and the fallback when a video has no channel):
  `coordinator.playVideo(ActivePlayable(itemType = "youtube",
  …))` — the playback coordinator is **not in this milestone**
  (see Deferred); the builder stubs the play request.

## Focus / keys (TV)

- The page opens on the tab strip (`BrowseHeaderAndTabs`); Down
  enters the tab's content (the shell's standing browse pattern).
- Cards and list rows are plain focus stops; the ⋯ button on a
  Downloaded row is its own stop.
- The bulk-mark ask dialog focuses its confirm button after a
  60 ms delay, so a remote lands on the action, not Cancel.
- Left at a row's first card opens the sidebar (the shell owns
  that shuttle); Back pops the shell's stack.

## Port notes (BrightScript / SceneGraph)

- **Radial accent wash background** (accent at 0.12 fading to the
  canvas ink): Android draws a `Brush.radialGradient`. SceneGraph
  has no radial gradient fill; the Roku page sits on the profile
  theme's canvas like the other ported pages — flag, do not fake
  it with a baked image unless the shell already does so elsewhere.
- **Context menus**: every video/channel card carries a
  `MediaContextItem` (long-press / ⋯: play, download, info,
  watched toggle, channel open/mark). The context-menu subsystem
  is **not in this milestone**; on Roku the cards are plain stops
  and the ⋯ button on Downloaded rows is not built. The one
  behaviour that must survive as a real control is the channel
  bulk mark — Android reaches it only through the context menu,
  so the Roku builder must surface it another way or mark the
  channel hub's bulk mark as a stub; do not silently drop it.
- No HTML text, no artwork-derived colour, and no text measurement
  are used on this page.

## Deferred (marked in code / not this milestone)

- **Playback coordinator**: `playYt` / card-to-channel-then-play
  hand an `ActivePlayable` to it; Roku emits the same play request
  to the shell's stub.
- **Context menu** (`MediaContextItem`, `MoreActionsButton`):
  subsystem of its own, above.
- **Page-rows editor**: the "Customize this page" button and
  `PageRowsEditor` belong to the arrangement subsystem (the same
  family as Home's layout editor). The layout **fetch** is in
  scope (rows arrive arranged); the button is not drawn, matching
  the Music/Library pages' marked divergence.
- **The `continue` row**: `DEFAULT_ROWS["youtube"]` lists it
  first, but the screen has no piece for it and
  `PageShelves.youtube` returns null for it, so a `continue` row —
  default or arranged — never draws on Android. The Roku port
  mirrors that (no Continue Watching rail on this page) rather
  than inventing one.
