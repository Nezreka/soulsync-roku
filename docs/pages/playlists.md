# Page study — Playlist detail + Discover playlist detail

Orientation for the port. The Android code governs; where this study
and the code disagree, the code wins. Base: Android main
`dece11dcae117ae8aa5eea50adb793068583615a` (app 0.8.4).

The playlists hub itself (the Music page's Playlists tab) is
studied in `docs/pages/music.md`. This study covers the two detail
pages a playlist card opens.

## Android sources

- `android/app/.../player/MusicScreens.kt` —
  `PlaylistDetailScreen`, `DiscoverPlaylistDetailScreen`,
  `PlaylistQueueButton`, `MusicTrackRow`.
- `android/app/.../player/AudioQueueEdit.kt` —
  `showsPlaylistQueueActions(playableCount, activeItem)`.
- `android/core/player/.../PlayerApiClient.kt` —
  `fetchPlaylistDetail`, `fetchDiscoverPlaylistDetail`;
  `PlayerModels.kt` — `PlaylistDetail`, `DiscoverPlaylistDetail`,
  `PlaylistTrackItem`.

## Playlist detail

`fetchPlaylistDetail(id)` → envelope `{playlist}`; a null playlist
is "Playlist not found." (an empty box; no retry).

Header: the name (24sp bold), the description (when non-blank),
"N tracks". Buttons: **Play** (accent) and **Shuffle**, enabled
when a playable track exists; then the queue buttons **Play next**
/ **Add to queue** — shown only while something is playing and it
is not a video (`showsPlaylistQueueActions`: playable > 0 && an
active item exists && the active item is not video). Roku has no
playback coordinator yet, so the "something playing" input is
always false and the queue buttons never show — the rule is
ported with that input marked, the same way the video pages mark
the unbuilt player hand-off. When the queue buttons act, the app
toasts "N song(s) up next" / "N song(s) added to the queue"
(`"1 song"` singular).

Rows: `MusicTrackRow` per track; a track is playable when it has a
`track_id`. Unplayable rows dim with a "MISSING" pill and no
actions; playable rows carry the like heart (the liked key is the
track's title/artist — playlist items have no library id unless
`track_id` maps to one; the heart's payload uses
`lib2_track_id = track_id`). A click plays from that track within
the playable list.

When the playlist has tracks but none are playable, a
`NothingToDownload` note shows: "None of these songs are in your
library yet, so there is nothing to download." (The group download
button itself is the downloads subsystem — not ported.)

## Discover playlist detail

`fetchDiscoverPlaylistDetail(key)` → envelope `{playlist}`; null →
"Playlist not found." The header name is `playlist.name` or the
navigation title when blank. The meta line: "N songs", plus
" · M not in your library" when some tracks are unplayable. Same
Play / Shuffle / queue buttons, same rows. The nothing-to-download
note reads "None of these are in your library yet, so there is
nothing to download." (note: "these are", where the playlist page
says "these songs are").

Playables: `PlaylistTrackItem.toPlayable` — itemType "track",
itemId = `track_id`, title, subtitle = artist, artwork = the
playlist cover (the detail carries no per-track art), parentId =
`album_id`. The stream URL is `<base>/api/player/stream/track/<id>`.

## Endpoints (PlayerApiClient call sites)

- `GET /api/player/playlists/<id>` — `fetchPlaylistDetail`
  (envelope `{success, playlist}`; `PlaylistDetail{id (string),
  name, description, kind, liked, image_url, songs}`; a song is
  `{title, artist, album, track_id, album_id, duration_ms}` —
  all but title/artist nullable-with-default).
- `GET /api/player/discover-playlists/<key>` —
  `fetchDiscoverPlaylistDetail` (the key is path-encoded;
  envelope `{playlist}`; `DiscoverPlaylistDetail{key, name,
  blurb, songs}`).

## Since the study (Dec 22, 2026)

- A playlist can say `smart`, `pinned`, `position` and
  `source_problem` (`{text, detail}`), and a mix's section its `id`
  (`shelflogic.brs`). A server that sends no `pinned` has no pins,
  and the page is as it was.
- Pin (`/api/player/playlists/<id>/pin`), move earlier and move
  later (`PUT /api/player/playlists/order`) are in the card's menu.
  A remote has no dragging.
- A song that isn't in the library is looked up through
  `POST /api/player/music/missing` while the one before it plays,
  and passed over when nothing is found (`missinglogic.brs`). The
  page asks `GET /api/player/music/missing/none` first: a 404 means
  the route is there, a 403 that this device may not use it.
