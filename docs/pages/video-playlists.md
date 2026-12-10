# Study: Video Playlists (list + detail)

Android sources (base commit dece11dcae117ae8aa5eea50adb793068583615a):

- `android/app/.../player/VideoPlaylistsScreen.kt` —
  `VideoPlaylistsScreen` (the whole surface, list and detail in
  one composable, `selectedId` state), `entryToPlayable`,
  `AddToVideoPlaylistSheet` (lines 386–583, see "Out of scope").
- `android/app/.../player/PlayerModels.kt:3041–3111` —
  `VideoPlaylistEntry`, `VideoPlaylistSummary`,
  `VideoPlaylistDetail`, and the two envelopes.
- `android/app/.../player/PlayerApiClient.kt:2511–2575` —
  `fetchVideoPlaylists`, `fetchVideoPlaylist`,
  `createVideoPlaylist`, `addVideoPlaylistItem`,
  `removeVideoPlaylistItem`, `deleteVideoPlaylist`.

## Shape

ONE screen. The list and the detail are two states of the same
composable (`selectedId: Int?`), not two destinations. The Roku
port follows that: `VideoPlaylistsScreen` is a shell **base**
(the sidebar has a "Video Playlists" destination; Search and
Library also route here), with the same internal list/detail
state.

## List state

- Header: title **"Video playlists"**, subline **"Mix movies,
  episodes, YouTube, and home videos"**.
- **"New playlist"** button toggles an inline create row: a
  name field and a **"Create"** button, enabled only when the
  trimmed name is non-empty. Create calls
  `POST /api/player/video-playlists` with
  `{name, description: "", items: []}`; on Success it clears the
  name, closes the create row, reloads the list, and opens the
  created playlist's detail. On Error the server message shows
  in rose (`0xFFFDA4AF`).
- Rows: cover artwork (the summary's `cover_artwork`, resolved),
  name, and the count/duration line
  `"<N> video(s)"` + `" · <clock>"` when `total_duration_s > 0`
  (clock via `WatchingNowText.clock`, seconds → `mm:ss` /
  `h:mm:ss`).
- Empty list (loaded, no playlists): **"No video playlists yet.
  Create one above or add any movie, episode, YouTube video, or
  home video from its More menu."**
- Tapping a row opens the detail.

## Detail state

- Back button (clears the selection), the playlist name,
  `"<N> video(s)"`, and a **delete-playlist** button
  (`DELETE /api/player/video-playlists/{id}` → back to the list
  + reload).
- **Play all** and **Shuffle** buttons when items are non-empty.
  Play all: `coordinator.playVideo(items.first(), items.drop(1))`.
  Shuffle: `items.shuffled()` then the same hand-off.
- Empty detail: **"No videos in this playlist yet. Use the More
  menu on any movie, episode, YouTube video, or home video to
  add it."**
- Item rows: 72×44 artwork, title (blank → **"Untitled"**),
  subtitle = capitalized `item_type`, plus `" · " + subtitle`
  when the entry subtitle is non-blank. Tapping the item at
  index *i* plays `items.drop(i)` as the queue. Each row with a
  non-null entry `id` also has a **remove** button
  (`DELETE /api/player/video-playlists/{pid}/items/{entryId}` →
  reload detail and list).

## Playback hand-off

`entryToPlayable(entry)` (VideoPlaylistsScreen.kt):

- `itemType = entry.itemType`, `itemId = entry.itemId`
- `title = entry.title.ifBlank { "Untitled" }`
- `subtitle = entry.subtitle`
- `artwork` = resolved (`resolveArtwork`: a leading `/` is
  prefixed with the server base)
- `streamUrl = api.streamUrl(type, id)` =
  `<base>/api/player/stream/<type>/<id>`
- `isVideo = true`
- `durationMs = (durationS * 1000).toLong().coerceAtLeast(0)`
- `parentId = entry.parentId`

The Roku port hands the same shape to the shell through
`playRequest` (first item + `queue` of the rest +
`startIntent: "watch"`), exactly like the music and video
browsers do.

## DTOs (kotlinx; "required" = no default)

`VideoPlaylistEntry` (:3041): `id: Int?` (null),
`position: Int?` (null), `item_type` (required), `item_id`
(required), `title: String = ""`, `subtitle: String = ""`,
`artwork: String?`, `duration_s: Double = 0.0`,
`parent_id: String?`.

`VideoPlaylistSummary` (:3064): `id: Int` (required),
`name` (required), `description: String = ""`,
`item_count: Int = 0`, `total_duration_s: Double = 0.0`,
`cover_artwork: String?`, `updated_at: Double = 0.0`.

`VideoPlaylistDetail` (:3084): the summary fields plus
`items: List<VideoPlaylistEntry> = []`.

Envelopes: list `{success: Boolean = false, playlists: []}`,
detail `{success: Boolean = false, playlist}`.

## Endpoints

| call | endpoint |
|---|---|
| list | `GET /api/player/video-playlists` |
| detail | `GET /api/player/video-playlists/{id}` |
| create | `POST /api/player/video-playlists` `{name, description: "", items: []}` |
| add item | `POST /api/player/video-playlists/{id}/items` (serialized entry) |
| remove item | `DELETE /api/player/video-playlists/{pid}/items/{entryId}` |
| delete | `DELETE /api/player/video-playlists/{id}` |

## Out of scope (and why)

`AddToVideoPlaylistSheet` (VideoPlaylistsScreen.kt:386) is how
Android adds items: it hangs off the **More menus** of the
movie/show/episode/YouTube/home-video detail pages. The Roku
detail pages have no More menu (verified by grep — DetailScreen
carries no party/playlist hooks), so there is no surface to hang
the sheet from in this port. Playlists are therefore
view/play/remove/delete/create here, matching everything the
Android *playlists screen itself* does. If a More menu ever
lands on the Roku detail pages, the sheet is the follow-up.

## Roku port notes

- Logic: `source/player/videologic.brs`, `vl*` functions
  (parse list/detail, count words, entry subtitle, playable
  shaping, create body).
- Screen: `components/screens/VideoPlaylistsScreen.brs/.xml`,
  a shell base like Search (`showVideoPlaylistsBase`).
- Name entry uses the MiniKeyboard pattern (SearchScreen's
  kbGroup), title "Name the playlist".
- DIVERGENCE: none in behavior. The Android create row is an
  inline text field; Roku opens the keyboard overlay for the
  name (the port's established text-entry pattern — same as
  Search and the credential sheet).
