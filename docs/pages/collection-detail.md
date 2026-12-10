# Study: Collection detail

Android sources (base commit dece11dcae117ae8aa5eea50adb793068583615a):

- `android/app/.../player/VideoBrowseScreens.kt:1076` —
  `CollectionDetailScreen(collection, api, onBack, onOpenMovie,
  onOpenShow)`.
- `android/app/.../player/PlayerDestination.kt:23–25` — the
  destination carries the WHOLE `StudioCollection` object.
- `android/app/.../player/PlayerModels.kt:2303` —
  `StudioCollection`.
- Data: `fetchVideoCatalog` only (the screen never re-fetches
  the collections list; the object arrived with the navigation).

## Behavior

- On open, fetch the video catalog (warm-cache aware). Resolve
  the collection's `members` against the catalog: when
  `media_type == "movie"` the members are catalog **movies**,
  otherwise catalog **shows**. Member ORDER is preserved;
  members missing from the catalog are dropped silently.
- Header: the collection **name**, a count pill
  **"<N> film(s)"** (movies) / **"<N> show(s)"** — the count is
  the number of RESOLVED members, not the raw member list — and
  the **summary** (≤ 3 lines) when non-blank.
- Grid of poster cards. Poster via
  `api.artwork.moviePoster/showPoster` =
  `/api/video/poster/<kind>/<id>?w=342`. Card subtitle =
  `year`, plus `" · ★ <rating>"` (one decimal) when the rating
  is positive.
- Tap → `MovieDetail(id)` / `ShowDetail(id)`.
- Empty (no resolved members): **"No matching titles found in
  this collection."**
- There is **no play-all and no shuffle** on this screen.

## DTO

`StudioCollection` (:2303): `id: Int` (required), `name`
(required), `media_type: String = "movie"`,
`summary: String?`, `poster: String?`,
`member_posters: List<String> = []`, `pinned: Boolean = false`,
`members: List<Int> = []`, `group: String?`,
`home: Boolean?`, `guide: Boolean?`, `home_title: String?`.

The Roku port already parses exactly this shape:
`hmParseCollections` (homelogic.brs) yields
`{id, idStr, name, mediaType, summary, poster, memberPosters,
pinned, members, home, group, homeTitle}`.

## Endpoints

| call | endpoint |
|---|---|
| collections | `GET /api/player/collections` |
| catalog | `GET /api/player/video-catalog` |

## Roku port notes

- The Roku navigation contract routes an **id**, not the whole
  object (LibraryScreen and Home emit
  `{destination: "CollectionDetail", id: <string>}`). The port
  therefore re-fetches `GET /api/player/collections` and
  `GET /api/player/video-catalog` in parallel on open, finds
  the collection by id, and resolves members exactly as
  Android does. This is a data-source difference (nav payload
  vs re-fetch), **not** a behavior difference — the resolved
  screen is identical.
- Logic: `source/player/videologic.brs` — `vdCollectionMembers`
  (resolution, preserving member order) and the count words.
- Screen: `components/screens/CollectionScreen.brs/.xml`,
  pushed by the shell (`pushCollection`), following
  PersonScreen's rows model.
