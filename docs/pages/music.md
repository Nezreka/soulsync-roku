# Page study — Music (the Music page and its Playlists tab)

Orientation for the port. The Android code governs; where this study
and the code disagree, the code wins. Base: Android main
`dece11dcae117ae8aa5eea50adb793068583615a` (app 0.8.4).

## Android sources

- `android/app/.../player/MusicScreens.kt` — `MusicScreen` (the page),
  `PlaylistsHubContent` + `PlaylistFilterBar` (the Playlists tab),
  `AlbumGridTile`, `AlbumListRow`, `ArtistCircleTile`, `ArtistListRow`,
  `MusicTrackRow`, `PlaylistListRow`, `MosaicArtwork`, `ArtistMixCard`,
  `MiniActionPill`, `ViewModeTogglePill`, `LoadMorePill`.
- `android/app/.../player/MusicSorts.kt` — the sort orders each tab
  cycles through (server keys; an unknown key falls back server-side).
- `android/app/.../player/MusicTrackActions.kt` — `LikedTracksState`
  (the hearts), `TrackRowActionIcons`, `trackRowPaint`,
  `TvTrackRowKeys` (the row's remote rules).
- `android/app/.../player/PageRows.kt` — `rememberPageRows(api,
  "music")`: the For You rows come from the page-layout contract.
- `android/core/player/.../PageShelves.kt` — `DEFAULT_ROWS["music"]`:
  `recently-played, stations, discovery, heavy-rotation,
  recent-albums, artists, playlists` (all "standard", all on).
- `android/core/player/.../SettledRows.kt` — late rows (recently
  played, top albums, top tracks, all-time) hold from the first key
  press on the page until the next visit.
- `android/core/player/.../PlayerApiClient.kt` — the data endpoints
  (below). `MusicApiClient.kt` is the phone/widget client; the TV
  page uses `PlayerApiClient` throughout.

## Destinations

- Sidebar **Music** → `MusicScreen(startOnPlaylists = false)`.
- Sidebar **Playlists** → the same `MusicScreen(startOnPlaylists =
  true)`: playlists are a tab of this page, not their own screen.
  The header title reads "Playlists" in that case (otherwise
  "Music"), and the Playlists tab is the selected one.
- Album cards → `AlbumDetail`; artist cards → `ArtistDetail`;
  playlist cards → `PlaylistDetail(id)` (the id must parse as an
  Int); discover cards → `DiscoverPlaylistDetail(key, title)`.
  Genre chips on detail pages → `SearchQuery` (Search is a later
  milestone).

## The page

Header: `BrowseHeaderAndTabs` with the title and five sub-tab pills
(`MusicSubTab`): **For you**, **Artists**, **Albums**, **Tracks**
(the enum is `SONGS`, label "Tracks"), **Playlists**. On TV the page
background is a radial wash of accent at 0.14 over the canvas ink,
and the content starts at a 62dp left inset (the sidebar rail zone).

Under the header, a utility bar (not on For You): the count label
("N+ albums" / "N+ artists" / "N+ tracks" — the `+` while another
page exists; "N playlists" = yours + mirrored + discover), a sort
pill (one pill cycles the tab's `MusicSorts` options; the label is
the current order's label), and on Albums/Artists a Grid/List view
toggle, on Tracks **Play** and **Shuffle** pills. While a re-sort is
in flight the list dims to 0.35 alpha; a failed re-sort reverts the
pill to the order on screen.

### Tabs and their loads

Paging: albums/artists pages of 40, songs pages of 50, appended by
a "Load more …" pill and de-duplicated by id; `hasNext` comes from
the envelope's `pagination.has_next`, falling back to
`items.size >= limit`.

- **For You** fires everything in parallel: albums page 1 (default
  order), artists page 1 (only if empty), listening stats "30d" and
  "all" (`fetchListeningStats`), recent stats tracks (24), your
  playlists, discover playlists, songs page 1, continue rows
  (filtered to `item_type == "track"`), music channels. Deferred
  (350 ms) enrichment from the 30d stats, with the all-time stats as
  fallback: "More by …" rails (top-4 artists' details; owned albums
  — `tracksPresent > 0 || trackCount > 0` — take 16; a rail needs
  ≥ 2 albums, at most 2 rails), "Albums Like …" (the first detailed
  artist's first genre; albums of that genre minus the artist's own,
  distinct by id, take 18; needs ≥ 3), genre rails (top-2 genres by
  listening; albums by genre, take 20; a rail needs ≥ 3).
- **Albums / Artists / Tracks** load page 1 in the tab's chosen
  order when the list is empty or the order changed.
- **Playlists** loads playlists + discover playlists.

The warm cache (`HomeWarmCache`) seeds every list on entry when the
Home screen already fetched it; the Roku shell has no cross-screen
warm cache (Home keeps its own state), so the Roku page always
loads — noted as a divergence in the screen.

### For You rows

Rows are pieces keyed by the page-layout rows (the layout fetch is
`GET /api/player/page-layout/music?device=<screen id>`; until it
lands — or if it fails — `DEFAULT_ROWS["music"]` stands). The
sections map (row id → pieces):

| row id | pieces |
| --- | --- |
| recently-played | Recently Played |
| stations | Stations & Artist Mixes |
| discovery | Made for You · SoulSync Discovery |
| heavy-rotation | Heavy Rotation · Last 30 Days (top tracks) |
| recent-albums | Recently Added Albums |
| artists | More by … rails, then Albums Like … |
| playlists | Your Playlists |
| top-albums | Most Played Last Month (albums) |
| top-tracks | Heavy Rotation (same piece as heavy-rotation) |
| all-time-artists | Most Played · All Time |

A piece shared by two rows draws once. After the arranged rows,
two unarranged rows always follow: "More in <genre>" rails, the era
rail, then the **Customize this page** button (the page-rows editor
— deferred on Roku with Home's editor subsystem; the button is not
drawn, the same marked divergence LibraryScreen carries).

The pieces:

1. **Recently Played** — from the stats' recent tracks,
   de-duplicated by `lowercase(title)|lowercase(artist)`, take 20.
   A card click resolves the track (`POST /api/stats/resolve-track`)
   and plays it; unresolved with an `artist_db_id` it opens that
   artist. If stats have no recent tracks, the continue rows
   (tracks only, take 18) draw instead, and a click plays the row's
   track directly. Settled-gated (see SettledRows above).
2. **Most Played Last Month** — 30d top albums, take 18; subtitle
   "artist · N plays" (parts dropped when empty/zero). Click →
   album detail (with a seed), else the artist when only an
   artist id exists. Settled-gated.
3. **Heavy Rotation · Last 30 Days** — 30d top tracks, take 20.
   Click plays that track with the rest of the rail queued after
   it (only tracks with ids queue); a track without an id resolves
   first. Settled-gated.
4. **Recently Added Albums** — the albums list, take 18, with an
   "All albums" action that switches to the Albums tab.
5. **More by <artist>** — per built rail (above).
6. **Albums Like <artist>** — per the similar rail (above).
7. **More in <genre>** — per genre rail (above); after the
   arranged rows, not layout-gated.
8. **Era rail** — computed from the loaded albums: years in
   1960..2029 grouped by decade, groups of ≥ 4, the biggest group
   wins; title "Top Albums of the 2000s" (≥ 2000) or "Top Albums
   of the 90s" (`decade % 100`); take 18. Also after the arranged
   rows.
9. **Most Played · All Time** — all-time top albums minus the ids
   in the month list (if that empties it, the unfiltered list),
   take 18. Settled-gated.
10. **Stations & Artist Mixes** — first card is always "Library
    Shuffle" (badge `LIBRARY RADIO`, subtitle "Endless mix from
    your collection", mosaic = the first 4 albums' art; click
    shuffles the loaded songs and plays). Then up to 12 channels:
    badge `"<NAME> VIBE"` for kind "vibe" else `"<NAME> RADIO"`;
    headline = the first two of up to 3 distinct track artists +
    " & More" when ≥ 2 distinct artists, else the channel name;
    subtitle `"<name> · <count> songs"`; mosaic = up to 4 distinct
    track album covers. Click shuffles the channel's tracks, take
    100, and plays.
11. **Made for You · SoulSync Discovery** — discover playlists,
    take 24; subtitle = the playlist's subtitle or "N tracks";
    action "All N" switches to the Playlists tab.
12. **Your Playlists** — playlists, take 14; subtitle "N tracks".

Album tiles everywhere show the incomplete badge "present/count"
when `0 < tracksPresent < trackCount` (Hi-Res color).

### Albums / Artists / Tracks tabs

- Albums: grid (TV adaptive min 176dp) of `AlbumGridTile`
  (subtitle "artist · year") or list rows (`AlbumListRow`, right
  side "present/count" in Hi-Res when incomplete, else "N tracks"
  when count > 0). Click → AlbumDetail with seed.
- Artists: grid of circles (`ArtistCircleTile`, subtitle from
  `formatArtistMeta`: "A albums · T tracks" with singular/plural,
  parts dropped at zero, else "Artist") or list rows (meta +
  first genre). Click → ArtistDetail with seed.
- Tracks: `MusicTrackRow` list — 48dp art (the song's album art),
  title, "artist · album", duration (`formatTrackDuration`: raw
  > 10000 reads as ms, else seconds; "m:ss"). Click plays from
  that song to the end of the loaded list. The row carries the
  like heart (see below) and the ⋯ context menu.

### Playlists tab (the hub)

`PlaylistsHubContent`: playlists split by `kind == "mirrored"`;
discover grouped by `sectionLabel` (blank → "Made for you",
insertion order kept). Filter chips: "All", one `"disc:<label>"`
per discover section ("Label (N)"), "Yours (N)", "Mirrored (N)" —
the chip row only shows when there are more than 2 chips. The
"all" view: a hero banner (first discover with key "flow", else
"on-repeat", else first `daily-*`, else first discover, else the
first liked playlist, else the first of yours; badge "SOULSYNC
MIX · MADE FOR YOU" for discover, "QUICK PLAY" for a playlist;
subtitle = its subtitle, else "N tracks · Curated by SoulSync"
when it has tracks, else "Your library, nonstop"; a playlist
fallback's subtitle is "N tracks"; an "Open" pill), quick
shortcuts (the first 4 of yours + mirrored), the chip row, one
rail per discover section (action "See all (N)" when > 6 →
that section's filter), "Your Playlists" rail, "Mirrored
Playlists" rail (take 24). A chosen filter replaces the page with
a grid of that section's / kind's cards. Playlist card subtitle:
"N track(s)" (singular at 1); discover card subtitle: its
subtitle, else "N tracks" when > 0, else "SoulSync Mix".

### Likes (the heart)

`LikedTracksState`: seeded once from the playlist named "Liked
Songs" (case-insensitive) in `fetchPlaylists`, then its detail's
tracks (ids + `lowercase(artist)|lowercase(title)` keys). A heart
shows liked when the id is known-liked, else when the key is.
Toggling flips locally at once, then `POST
/api/user-playlists/liked` (like) or `.../liked/remove` (unlike)
with body `{"tracks":[<SongRefPayload>]}`; an Error rolls the
flip back. `SongRefPayload` = `{title, artist, album,
duration_ms, lib2_track_id}` (nulls serialized). The ⋯ menu
(context menu: play next / add to queue / add to playlist / …)
is a subsystem of its own — on Roku the heart is a focus stop
inside the row (Right from the row, per `TvTrackRowKeys`), and
the ⋯ is not built; marked as a divergence in the screens.

## Endpoints (PlayerApiClient call sites)

- `GET /api/library/v2/albums?page&limit&sort[&search][&genre]` —
  `fetchAlbumsPage` (envelope `{albums, pagination{has_next}}`;
  a blank album title becomes "Untitled album").
- `GET /api/library/v2/artists?page&limit&sort[&search]` —
  `fetchArtistsPage` (envelope `{artists, pagination}`).
- `GET /api/library/v2/songs?page&limit&sort[&search]` —
  `fetchSongsPage` (envelope `{songs, pagination{total_pages,
  has_next}}`).
- `GET /api/stats/cached?range=30d|all` — `fetchListeningStats`;
  when the cached answer has no top albums/tracks/artists it
  falls back to live `GET /api/stats/top-artists?range&limit=14`,
  `top-albums?range&limit=20`, `top-tracks?range&limit=20`,
  `genres?range`, each list falling back to the cached one when
  empty (recent always comes from the cached answer).
- `GET /api/stats/recent?limit=24` — `fetchRecentStatsTracks`
  (root `tracks`).
- `POST /api/stats/resolve-track` `{title, artist}` —
  `resolveStatsTrack` (answer's `track` object or the root:
  `lib2_track_id`/`id`, `lib2_artist_id`/`artist_id`, …).
- `GET /api/player/playlists` — `fetchPlaylists` (envelope
  `{success, yours, mirrored}`; the list is yours + mirrored).
- `GET /api/player/discover-playlists` — `fetchDiscoverPlaylists`
  (manual parse: root `sections[{label, playlists}]`, else root
  `playlists`; item title from `name` or `title`, subtitle from
  `blurb` or `subtitle`, cover falls back to the first cover
  tile; tiles drop blank/"null" entries).
- `GET /api/player/music-channels` — `fetchMusicChannels`
  (manual parse of root `channels`; a track entry is either an
  id or a tuple `[id, title, artist, seconds, albumId]` with
  defaults "Track"/""/210/null; count = `count` or `track_count`
  or the parsed track count; 10-minute client cache).
- `GET /api/player/continue?limit=50` — `fetchContinue`
  (envelope `{items}` of ProgressRow).
- `GET /api/player/page-layout/music?device=<id>` —
  `fetchPageLayout` via `rememberPageRows`.
- Artwork: `resolve(imageUrl ?: remoteImageUrl)` else
  `albumArtwork(id)` = `<base>/api/library/v2/artwork/album/<id>?size=thumb`;
  a track's art is its album's. `PlayerArtwork.largeScreen` is set
  on TVs (widths × 1.5 where a width is asked; album artwork asks
  no width).

## Focus / keys (TV)

- The page opens on the tab strip; Down enters the tab's content.
- Track rows: one stop per row; Right walks to the heart (the
  row's first action), Left from the heart returns to the row; a
  held Right stays on the row (`TvTrackRowKeys`).
- Sort pill: OK cycles to the next order. Load-more pill: OK
  appends the next page.
- Detail-opening cards are plain stops; the shell's Left at a
  row's start opens the sidebar (the shell owns that shuttle).

## Since the study (Dec 22, 2026)

- The ⋯ is built: a stop after the heart on a song row, and the
  options key on any song or card. It opens `MusicSheet`, one menu
  for the music pages and the player, over `radiologic.brs`.
- `GET /api/player/music/radio/<song>` starts a radio from a song,
  and `/radio/<album|artist|playlist>/<id>` from one of those. An
  older server only has the first, so there the radio starts from
  one of the set's own songs.
- `GET /api/library/v2/songs/shuffle?after&count&seed&artist` plays
  the whole library, or all an artist has, a batch at a time: the
  answer's `next` and `seed` ask for the one after. An older server
  sends no `next` and gives some songs at random each time.
- `GET /api/player/music/adventure?from&to&steps&avoid` is the way
  between two songs. `avoid` is what another way goes around, at
  most 200 ids.
- `GET`, `POST` and `DELETE /api/discover/left-out` keep something
  out of the profile's taste (`tastelogic.brs`). Asked once a menu
  opens. No answer means no row.
