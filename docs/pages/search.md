# Page study — Search

Orientation for the port. The Android code governs; where this study
and the code disagree, the code wins. Base: Android main
`dece11dcae117ae8aa5eea50adb793068583615a` (app 0.8.4).

## Android sources

- `android/app/.../player/GuideWatchlistWatchingScreens.kt` —
  `SearchScreen` (the page: field, filter tabs, top result, the
  result shelves in order, the empty states).
- `android/app/.../player/SearchEngine.kt` — `SearchRunner`
  (debounce + sequence), `SearchSources`, `SearchResults`,
  `LocalSearch.run` (the on-device matching + ranking).
- `android/app/.../player/SearchParts.kt` — `SearchField` (the TV
  bar + keyboard dialog), `SearchHistory`, `browseTargets`,
  `SearchStart`, `SearchSession`.
- `android/core/player/.../SearchRank.kt` — `score`, `topScore`,
  `rank`.
- `android/core/player/.../UnownedSearch.kt` — the "Request" row's
  rules (`MIN_QUERY`, `missing`, `notAlreadyFound`).
- `android/app/.../player/PastedLinks.kt` — `MusicLinks` (link
  detection), `PastedLinkCard`, `LinkCopy`.
- `android/app/.../player/GuideScreen.kt` — `HomeLiveHighlight`,
  `buildAllLiveGuideChannels` (the channel hits + their tune).
- `android/core/player/.../PlayerApiClient.kt` — the fetches:
  `fetchVideoCatalog`, `fetchPodcastSubs`, `fetchAudiobooks`,
  `fetchCollections`, `fetchSavedGuideChannels`,
  `fetchGuideLineup`, `fetchMusicChannels`, `fetchPlaylists`,
  `fetchVideoPlaylists`, `quickSearchMusic`,
  `searchUnownedTitles`, `resolveLink`, `linkAction`.

## Entry points

- The sidebar's Search row (TV: the sidebar search button,
  PlayerShell.kt:2369) → `PlayerDestination.Search`.
- A notification / deep link: `PlayerDestination.SearchQuery(q)`
  → the same screen with `initialQuery = q` (NotificationRoutes
  "search" segment; a bare "search" goes to `Search`).
- `SearchSession` (an in-memory object) keeps the query + filter
  while the app runs: opening Search with no initial query
  restores them; opening with an initial query uses it and
  resets the filter to "all". Back from a result lands on the
  same search.

## Where the data comes from

On open, nine fetches in parallel:

| Data | Endpoint |
| --- | --- |
| Video catalog | `GET /api/player/video-catalog` |
| Podcast subs | `GET /api/podcasts/watchlist` (envelope `podcasts`) |
| Audiobooks | `GET /api/audiobooks/library` (envelope `books`) |
| Collections | `GET /api/player/collections` |
| Saved guide channels | `GET /api/player/guide/channels` |
| Guide lineup | `GET /api/player/guide/lineup` |
| Music channels | `GET /api/player/music-channels` |
| Music playlists | `GET /api/player/playlists` (yours + mirrored) |
| Video playlists | `GET /api/player/video-playlists` (envelope `playlists`) |

A `DeviceRevoked` from the catalog fetch unpairs; every other
failure just leaves that source empty. The Home warm cache seeds
catalog / podcasts / books / collections when the base matches
(the port has no warm cache — sources start empty and fill in,
the same end state).

**Live channels** are built from catalog + collections + saved
channels + lineup + music channels via
`buildDesktopParityChannels` (window now−30min … now+4h), with
the music song pool and playlist details taken from the guide
warm cache (empty when cold — including in this port). Channels
with no programmes are dropped. Each hit carries the currently
airing programme (the one containing now, else the first), its
progress fraction clamped to 0.03..0.99, and a tune action:
play the airing programme at its offset with the next 10
programmes as the queue (music channels play as audio).

Per query (see the runner below):

| Data | Endpoint |
| --- | --- |
| Music (quick) | `GET /api/library/v2/quick-search?q=&artists=12&albums=12&songs=20` |
| Music (fallback) | `GET /api/library/v2/artists?search=&limit=12`, `.../albums?search=&limit=12`, `.../songs?search=&limit=20` |
| Not in library | `GET /api/video/search?q=` |

The quick read is one call; only when it doesn't succeed does
the screen fall back to the three paged readers.

## The query field (TV)

On TV the field is **not** a text box in the focus path (Gboard
traps the D-pad): it's a pill bar — search icon + the query, or
the placeholder **"Press OK to search everything…"** — with a
round ✕ button beside it when the query is non-empty (✕ clears
the query). OK on the bar opens a dialog titled **"Search
SoulSync"** with one text field (placeholder **"Movies, shows,
artists, albums, songs…"**) and **Search** / **Cancel** buttons.
Typing in the dialog updates the query **live** (every keystroke
runs the search pipeline); Search submits (history + immediate
search) and closes; Cancel just closes (the live-typed query
stays). The bar takes focus when the screen opens.

**Filter reset rule:** the field's `onValueChange` sets the
query AND `filter = "all"` on **every** text change
(GuideWatchlistWatchingScreens.kt's SearchField) — typing
while a filter tab is picked drops back to the full results.
The port applies the same rule at every query-change site:
dialog typing, a recent-search tap, and the ✕ clear button
(the `seTextChanged` helper in searchlogic.brs). Session
restore and the handed-over route query are not text
changes; the route query resets the filter by its own rule
at startSearch.

The port's equivalent: the same pill bar; OK opens the port's
MiniKeyboard overlay (the credential overlay's pattern) titled
"Search SoulSync", with Search / Cancel stops. MiniKeyboard
edits the text box live, so the query updates as keys are
pressed, exactly like the dialog's field.

## The runner (SearchEngine.kt)

- Typing waits **280ms** of quiet (`type`); submit goes at once
  (`submit`); the first query (arriving with one) submits at
  once.
- One search at a time: a new one cancels the last, and results
  are dropped by sequence number, so a slow earlier answer never
  lands over a newer query.
- An empty query (or a link query, below) clears everything.
- When the sources change (the library arrived), the current
  query is re-submitted.
- A search emits in stages: local results first (with
  `musicPending` / `missingPending` flags), then music merged,
  then the missing row last.
- Music is only asked when the (trimmed, lowercased) query is
  at least 2 chars; missing when at least `MIN_QUERY` = 2.

## Local search (LocalSearch.run)

Query = trimmed + lowercased; tokens = split on whitespace.
An item matches when **every** token appears in the combined
lowercased fields:

- Channels: channelName, "ch <number>", number, programTitle → take 24
- Video playlists: name, description, "video playlist" → 16
- Music playlists: name, "music playlist" → 16
- Movies: title, studio, year, genres joined → 24; deduped by
  tmdbId (falling back to −id when tmdbId is null/0 in the
  Kotlin model — the catalog decode gives 0 for none, and
  Android's key is `tmdbId ?: -id`; the port's decode can't
  distinguish, see the port notes)
- Shows: title, network, year, genres → 24, same dedupe
- YouTube: title, channelTitle → 20
- Podcasts: title, author → 12
- Books: title, author → 12

Every row is then `SearchRank.rank`ed by its title field.

**SearchRank.score(title, query)**: the title is lowercased and
a trailing bracketed suffix (" (US)", " (2021)") is stripped.
Exact = 100, starts-with = 85, any word starts-with = 70,
contains = 50, else 0. `rank` sorts by score desc, then title
length asc (shorter first), then original order (stable).

**Top result**: the first hit of each row is a candidate scored
with `topScore` (score, except an exact 100 on a query of ≤ 4
chars counts as 85), with two adjustments: movie and show
candidates get **+3**, the song candidate **−3**. The best
candidate wins when its score is >= 50. Kind labels: LIVE
CHANNEL, VIDEO PLAYLIST, MUSIC PLAYLIST, MOVIE, TV SHOW,
ARTIST, ALBUM, SONG. Subtitles: channel "CH <n> · On now:
<program>"; video playlist "<N> video(s)"; music playlist
"<N> track(s)"; movie year · content rating · "★ <rating>";
show year · "<N> episodes" · network; artist "<N> albums";
album artist · year; song artist · album. Once the top card
has been focused it **locks** — later-arriving rows (music
lands seconds later) never swap the card under the cursor; the
lock resets per query.

## Results layout (filter = "all")

In order, each only when non-empty (and matching the filter):

0. **Filter tabs** (only when the query is non-empty and more
   than one tab): "All <total>", then Live Channels / Playlists
   / Movies / TV / Music / YouTube / Podcasts / Audiobooks /
   Request, each "<label> <count>", present only when that
   count > 0 (Request last, only when missing is non-empty).
   total = channels + playlists + movies + shows + music
   (artists+albums+songs) + youtube + podcasts + books +
   missing.
1. **Top Result** card (filter "all" only): kind pill, title,
   subtitle, artwork (poster-shaped for movie/show), an
   Open / Play pill (Play for a song).
2. **Live Channels** rail — wide cards, "CH <n> · <program>".
   Tap tunes (above).
3. **Playlists** rail — video playlists then music playlists,
   wide cards ("Video playlist · N videos" / "Music playlist ·
   N tracks"). Video → the VideoPlaylists destination; music →
   PlaylistDetail (or the Playlists hub when the id doesn't
   parse).
4. **Movies** rail — poster cards, subtitle year, badge
   "★ <rating>". Tap → MovieDetail.
5. **TV Shows** rail — poster cards, subtitle network else
   year, badge "<N> eps" when > 0. Tap → ShowDetail.
6. **Artists** rail — circles, "<N> album(s)". Tap →
   ArtistDetail with the card's seed.
7. **Albums** rail — square cards, artist · year. Tap →
   AlbumDetail with seed.
8. **Songs** — a list (not a rail): art, title, artist ·
   album, duration. Tap plays the song with the rest of the
   song row as the queue. (The row's like / menu actions are
   the media context menu subsystem — not in this port.)
9. **YouTube** rail — wide cards, subtitle channel, progress
   bar from the catalog place. Tap → the video's channel with
   this video focused; when the video has no channel id, it
   plays directly.
10. **Podcasts** rail — square cards, subtitle author. Tap →
    PodcastDetail with the sub as seed.
11. **Audiobooks** rail — square cards, subtitle author. Tap
    → AudiobookDetail with the book as seed.
12. **Not in your library** rail — poster cards, subtitle
    "Movie · <year>" / "TV · <year>". Tap → UnownedTitle.

Rail headers carry a "<N> found" / "<N> to request" action
when the row has more than 6 items under "all"; it switches
the filter to that row's tab.

A **searching line** (thin accent bar under the field) shows
while a search is busy or music/missing are pending.

**Empty states**: query empty → the start page (below). Query
non-empty with total 0 and nothing pending →
`No matches for "<query>".`

## The start page (empty query)

- **Recent searches** (when any): a "Clear" action, then one
  row per search (tap → the query is set, which searches).
  History rules (`SearchHistory`): device-local, max 8, newest
  first, deduped case-insensitively, entries under 2 chars are
  never stored. A search is remembered when: it's submitted;
  or the screen is left after the search "led somewhere" (a
  result was opened) or the query sat settled for 2.5s; never
  for a link query.
- **Browse** tiles (4 across on TV): Movies / TV / YouTube
  (when the catalog has any video), Music (always), Podcasts
  (when subs exist), Audiobooks (when books exist) — each goes
  to that section's destination.

## Pasted links (MusicLinks + PastedLinkCard)

A query that **is** a link — the whole trimmed query, no
whitespace, matching `MusicLinks.find` — isn't searched: the
screen shows the link card instead. `find` returns the first
music link in the text: a `spotify:<kind>:<id>` URI, or an
http(s) URL whose host is one of the resolver hosts (spotify,
apple music, tidal, qobuz, deezer, youtube, soundcloud,
bandcamp, musicbrainz, discogs, song.link / odesli, lnk.to,
and their subdomains), with trailing punctuation
(`.,)]!?;:`) trimmed.

The card: `POST /api/links/resolve {url}` →
`ResolvedLink {available, error, kind, source, resolved_via,
title, artist, album, image_url, release_date, total_tracks,
library {in_library, playable, track_id, album_id, artist_id,
owned_tracks, total_tracks}, actions {play_now, open_album,
open_artist, wishlist, download_now}}`. A 404-ish answer (an
old server) reads as "This server doesn't read links yet.
Update SoulSync to use them."; `available == false` shows the
server's error (or "Couldn't read that link."); unreachable
shows "Couldn't reach SoulSync.". While loading: "Reading the
link...".

Ready card: eyebrow "<Kind> from <Service>" (kind label
Song/Album/Artist/Playlist/Link; service name from
resolved_via else source), title ("Untitled" when blank),
artist (unless kind is artist), and the ownership line: album
partly owned → "<owned> of <total> songs here"; in library →
"In your library"; else "Not in your library". Artwork = the
library album's art when there's an album id, else image_url.

Actions in order, each only when its flag allows:
- **Play** (track): playNow + a track id → plays the track.
- **Play** (album): playNow + album id + no track id → loads
  the album and plays its owned songs ("Couldn't load the
  album's songs" when none).
- **Open album** / **Open artist** → the detail destinations.
- **Add to wishlist** / **Download now** → `POST
  /api/links/action {action: "wishlist" | "download", url}`;
  while in flight the label is "Adding..." / "Starting...";
  the result line is `LinkCopy.queued`: download with
  added+updated > 0 → "Downloading <total songs | the song>
  now"; download otherwise → "Already on its way"; wishlist
  all added → "Added <…> to your wishlist"; some → "Added
  <added> of <total> to your wishlist"; none → "Already on
  your wishlist". An error shows the server's message.

## Focus and keys (TV)

The bar takes focus on open. Down from the bar goes to the
filter chips when they exist, else the first result. Results
scroll as one list; the top-result arrival scrolls back to
the top only when the list is still at the top.

## Port notes

- The port's search screen is a shell **base** like the other
  sidebar destinations (the Roku shell's convention); the
  SearchSession state lives in the base instance, which stays
  alive under pushed detail screens — the same "back lands on
  the same search" behavior.
- Movie/show dedupe: Android keys on `tmdbId ?: -id`; the
  port's catalog decode stores tmdbId 0 for "none", so the
  port keys on tmdbId when > 0 else −id (identical except for
  a hypothetical real tmdb id of 0). Marked in the code.
- The song row's like / long-press menu and the shelves'
  hover treatments belong to subsystems this port doesn't
  have; the row itself (art, lines, duration, tap-to-play
  with queue) is ported whole.
