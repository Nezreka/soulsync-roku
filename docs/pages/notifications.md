# Page study — Notifications (the list)

Orientation for the port. The Android code governs; where this study
and the code disagree, the code wins. Base: Android main
`dece11dcae117ae8aa5eea50adb793068583615a` (app 0.8.4).

## Android sources

- `android/app/.../player/NotificationsUi.kt` — `NotificationsScreen`
  (line 162), the bell (`NotificationBellButton`), the settings
  section (out of scope here except as a destination), and
  `NotificationsWhileOpen` (the shell's polling, line 658).
- `android/app/.../player/NotificationCenter.kt` — the shell-side
  state: the `unread` count flow, the `changed` flow, the "since"
  cursor, tray posting and the background job (mostly phone-only;
  see Port notes).
- `android/app/.../player/NotificationRoutes.kt` —
  `NotificationRoutes.destinationFor` / `opensNotificationSettings`,
  the link → destination router every tap goes through.
- `android/core/player/.../PlayerNotifications.kt` —
  `NotificationsApiClient` (line 281), `PlayerNotification`,
  `NotificationFeed`, `NotificationsJson` (the hand-written parser),
  `NotificationCursor`, `NotificationGrouping`,
  `NotificationChannels`, `NotificationTime`. Note: the
  notification DTOs do **not** live in `PlayerModels.kt` — they are
  plain data classes here, parsed by hand, not `@Serializable`.
- `android/app/.../player/PlayerShell.kt` — routing
  (`PlayerDestination.Notifications` → `NotificationsScreen`,
  line 2784), the sidebar item + badge (line 2475), the top-bar bell,
  and the tray-tap handler (lines 405–431).
- Tests: `android/app/src/test/.../NotificationRoutesTest.kt`,
  `RatingsLinksTest.kt` (review/audiobook links), and
  `android/core/player/src/test/.../PlayerNotificationsTest.kt`
  (cursor / grouping / parsing).

## Destinations

- Sidebar **Notifications** (always present; not one of the
  hideable/reorderable nav entries) → `PlayerDestination.Notifications`.
- The top-bar / phone-header bell (`NotificationBellButton`) → the
  same destination.
- A tray tap with no routable link, and any notification link that
  `NotificationRoutes` returns null for, also land here (the shell
  falls back to `PlayerDestination.Notifications` for tray taps;
  an in-list tap with a null destination simply stays on the list —
  see Actions).
- The screen's own gear chip → `PlayerDestination.Settings` with
  `NotificationsSettingsJump.request()` set, so Settings opens on
  its Notifications section.
- Entry is **not** guest-gated in the code read (unlike Watchlist /
  Your ratings, the sidebar Notifications item has no
  `LocalIsGuest` check).

## The page

One `LazyColumn`, TV content padding start 78dp (clear of the
sidebar rail), end/top 32/24dp on TV, 16/12dp on phone, bottom
110dp; rows spaced 8dp.

1. **Header row**: title **"Notifications"** (TV 26sp, phone 22sp),
   under it the subtitle: `"<N> unread"` when the loaded list has
   unread items, else **"You're all caught up"**. The N is counted
   from the loaded list (`list.count { !it.read }`), not from the
   server's feed `unread` field. Two chips on the right:
   - **"Mark all read"** (DoneAll icon) — only drawn when
     unread > 0.
   - **Settings gear** — label **"Settings"** on TV, icon-only
     (null label) on phone.
2. **"NEW" section** (label uppercased by `SectionLabel`): the
   unread items, in list order.
3. **"EARLIER" section**: the read items, in list order. Either
   section is omitted when empty.

**Row** (one per notification): artwork box 44×62dp, rounded 8dp —
the resolved `image` cropped, or a bell icon on a faint panel when
there is no image. Unread rows sit on an accent-tinted background
(accent at 0.10 alpha, accent border at 0.35) with a 7dp accent
dot before the title; read rows sit on white at 0.03 alpha with
the standard line border, no dot. Title (max 2 lines; bold when
unread, semibold when read) = `title`, or when the title is blank
the kind's fallback label (`NotificationChannels.fallbackLabel`,
below). Body under it when non-blank (max 2 lines). Age line under
that when `NotificationTime.ago(createdAt, now)` is non-empty
(rules below); `now` is captured once per loaded list
(`remember(items) { System.currentTimeMillis() }`), so ages do not
tick while the page sits open. At the row's right edge a round
**× (Remove)** button, 32dp on TV, 30dp on phone — a separate focus
stop on TV ("a tv reaches the x with the d-pad; a phone taps it").

States: list not yet loaded and no error → `LoadingBox`. List not
loaded **and** an error → a single line of pink text (see exact
copy under Data). Loaded and empty → centred bell-off icon,
**"Nothing yet"**, and **"New episodes, films worth watching and
finished requests show up here."** `DeviceRevoked` →
`onDeviceRevoked()`.

## Where the data comes from

- `GET /api/player/notifications?limit=100` — the list itself.
  `NotificationsScreen` builds its own client,
  `notificationsClient(api)` = `NotificationsApiClient(api.baseUrl,
  api.pinnedAuthenticatedClient)` (`NotificationsUi.kt:84`), and
  calls `client.fetch(limit = 100)` (`NotificationsUi.kt:177`) —
  **no `since`**, so the list is always the newest 100. In
  `NotificationsApiClient.fetch` (`PlayerNotifications.kt:287`)
  the limit is coerced to 1..200 and `&since=<id>` is appended
  only when a positive cursor is passed. On success the screen
  also pushes the feed's `unread` into the shell badge via
  `NotificationCenter.setUnread(res.data.unread)`.
- `GET /api/player/notifications?limit=50&since=<cursor>` — the
  shell's background check only (below, Polling); it never feeds
  the list UI directly.
- Artwork: `api.artwork.resolve(n.image)` per row.
- Writes: `POST /api/player/notifications/read`,
  `DELETE /api/player/notifications/<id>` (see Actions).

### The feed DTO and its parsing (hand-written, not kotlinx)

`NotificationsJson` uses `Json { ignoreUnknownKeys = true;
isLenient = true }` but parses each object manually
(`PlayerNotifications.kt:131–155`), so the "required vs defaulted"
rules are the parser's, not `@Serializable` defaults:

`PlayerNotification` (`PlayerNotifications.kt:25`):

| field | JSON key | type | when missing / unusable |
|---|---|---|---|
| `id` | `id` | `Long` | **required** — no numeric id, the item is dropped (`mapNotNull`) |
| `kind` | `kind` | `String` | `"admin_message"` (blank counts as missing) |
| `title` | `title` | `String` | `""` |
| `body` | `body` | `String` | `""` |
| `image` | `image` | `String?` | null (blank counts as missing) |
| `link` | `link` | `String?` | null (blank counts as missing) |
| `createdAt` | `created_at` | `String` | `""` |
| `read` | `read` / `read_at` | `Boolean` | bool parsed leniently (`1/true/yes/on`, `0/false/no/off`); else true iff `read_at` is a non-blank string |

`NotificationFeed` (`PlayerNotifications.kt:37`):
`notifications: List<PlayerNotification>`,
`unread: Int` (from `unread`; fallback = count of unread items in
the parsed list; coerced ≥ 0), `latestId: Long` (from `latest_id`;
fallback = max item id, else 0). A body that isn't a JSON object
parses to an empty feed (0 unread, latest 0), not an error.
Numbers are read leniently: a numeric string / double is accepted
for `id`, `unread`, `latest_id` (`long()` falls back to
`content.toDoubleOrNull()?.toLong()`).

Errors from the client (`PlayerNotifications.kt`, `call`):
success → parse; HTTP 401 with a revocation body →
`DeviceRevoked`; any other non-2xx → `Error("Server returned
HTTP <code>")`; an exception → `Error(e.message ?: "Unable to
reach SoulSync server")`. The screen's load error copy is exactly
`"Couldn't load notifications. ${res.message}"` — and it is only
shown when no list was ever loaded; a failed reload with items
already on screen is silently ignored (the old list stays).

## Grouping / sorting, in exact terms

- The screen re-sorts whatever the server returned:
  `sortedByDescending { it.id }` (`NotificationsUi.kt:179`).
  Nothing else is consulted — not `createdAt`, not kind.
- The two sections are a stable partition of that sorted list:
  **New** = `!read`, **Earlier** = `read`, each keeping the
  id-descending order.
- (Tray-only, not this page: `NotificationGrouping.plan` groups a
  check's fresh items by kind, kinds ordered by their newest
  item's id descending, each kind newest-first, at most
  `MAX_PER_KIND = 4` shown per kind. The Roku port has no tray;
  recorded here only so nobody mistakes it for list behaviour.)

**Fallback kind labels** (`NotificationChannels`, used for a
blank title and in settings): KNOWN kinds — `new_episode` "New
episodes", `featured_movie` "Featured films",
`watchlist_available` "From your watchlist", `request_done` "Your
requests", `season_premiere` "Season premieres", `leaving_soon`
"Leaving soon", `download_ready` "Downloads ready", `party_invite`
"Watch party invites", `admin_message` "Messages from the admin",
`new_music` "New music", `home_memories` "Memories"; SYSTEM kinds
— `digest` "Daily digest", `test` "Test notifications". Any other
kind: the id with `_` → spaces, first letter uppercased; blank →
"SoulSync".

**Age** (`NotificationTime.ago`, `PlayerNotifications.kt:357`):
`created_at` parses as a number (epoch seconds, or ms when
> 1e12), else ISO offset date-time, else ISO instant, else a
zone-less local date-time read as UTC; unparseable → no age line.
Then, against now: < 60s **"just now"**, < 1h `"<m>m"`, < 24h
`"<h>h"`, < 7d `"<d>d"`, else `"MMM d"` (US locale) in the
device's local zone. Future timestamps clamp to "just now".

## The unread badge (shell)

The badge is `NotificationCenter.unread`, a single `StateFlow<Int>`
(`NotificationCenter.kt`), never computed by summing the list:

- set outright from the feed's `unread` by every successful check
  and by this screen's fetch (`setUnread`, coerced ≥ 0);
- `onRead(ids, unreadNow = null)`: with no explicit count, badge
  −= `ids.size`, floored at 0;
- `onAllRead()`: badge = 0.

Where it shows: the sidebar **Notifications** item
(`PlayerShell.kt:2475`, `badgeCount = notifyCount`) — expanded, a
green pill with the raw count as text (**no 99+ cap**); collapsed,
only a 7dp green dot when count > 0. The top-bar bell
(`NotificationBellButton`) draws its own badge pill: the count,
capped as **"99+"** above 99, and swaps the bell icon to the
"active" bell when count > 0. Its accessibility label is
`"Notifications, <N> unread"` / `"Notifications"`.

## Actions and API writes

- **Tap a row** (`open(n)`, `NotificationsUi.kt:188`): if unread,
  the row is flipped to read in local state at once,
  `NotificationCenter.onRead(context, listOf(n.id))` runs (badge
  −1, tray copy cancelled on phones), and
  `POST /api/player/notifications/read` with body `{"ids": [<id>]}`
  is launched fire-and-forget (`client.markRead`,
  `PlayerNotifications.kt:297`; ids are de-duplicated; an empty
  list is a no-op success without a request). The mark-read result
  is never checked — a failed POST is not retried and the row
  stays shown as read until the next full fetch. Then, in order:
  if the link opens notification settings (below),
  `NotificationsSettingsJump.request()`; `ReviewJump.request(
  ReviewJump.idIn(link))` (the `?review=<id>` side channel, below);
  `TitleLinks.note(link)` (the audiobook side channel, below);
  finally `NotificationRoutes.destinationFor(link)` — non-null →
  `onNavigate(destination)`, **null → no navigation, the user
  stays on the list** (the row is still marked read).
- **Mark all read** chip: every loaded item flipped to read
  locally, `NotificationCenter.onAllRead(context)` (badge 0, tray
  cleared), and `POST /api/player/notifications/read` with body
  `{"all": true}` (`markAllRead`, `PlayerNotifications.kt:303`),
  fire-and-forget.
- **× Remove**: the row disappears from local state at once and
  `DELETE /api/player/notifications/<id>` is launched
  fire-and-forget (`client.delete`, `PlayerNotifications.kt:306`).
  One asymmetry to copy exactly: deleting from the **New** section
  also calls `NotificationCenter.onRead(context, listOf(n.id))`
  (badge −1, tray copy cancelled); deleting from **Earlier** does
  not (`NotificationsUi.kt:271–286`). Neither path checks the
  DELETE result.
- **Settings gear**: `NotificationsSettingsJump.request()` +
  navigate to `PlayerDestination.Settings`. The notifications
  settings section itself (kinds, quiet hours, digest, test send —
  `GET/PUT /api/player/notifications/prefs`,
  `POST /api/player/notifications/test`) is a Settings-page study,
  not this page; only its entry point and its deep-link rule
  (below) belong here.

## Tap-through routing (`NotificationRoutes`)

`destinationFor(link)` (`NotificationRoutes.kt:13`), in exact
terms:

1. Trim; empty/null → null. A full URL works: everything through
   `://` and the host is dropped, only the path counts. Fragment
   (`#…`) is stripped; the query is parsed separately (URL-decoded,
   `+` = space); a trailing `/` on the path is trimmed.
2. The path must be exactly `/player` or start with `/player/`,
   else null. `/player` alone (or `/player/`) → **Home**.
3. Segments are URL-decoded. Numeric ids are `toIntOrNull()`
   segments — a non-numeric id makes the shapes below fall back as
   noted (e.g. `/player/person/abc` → null,
   `/player/shares/x` → Home).

Destination shapes (first segment → result):

| link | destination |
|---|---|
| `home` | Home |
| `guide` | Guide |
| `calendar` | Calendar |
| `downloads` | Downloads |
| `admin-users` | AdminUsers |
| `settings` (any subpath) | Settings |
| `notifications` | Notifications |
| `shares/<int>` | ShareDetail(id); no/invalid id → Home |
| `watchlist` | Watchlist |
| `ratings` | YourRatings (any query ignored) |
| `watching`, `party`, `watch-party` | WatchingNow |
| `search?q=<text>` | SearchQuery(text); blank/absent q → Search |
| `movies/<int>` | MovieDetail(id); no id → Movies |
| `movies` (any other subpath, e.g. `collection/10`) | Movies |
| `tv/<int>` | ShowDetail(id) |
| `tv/<int>/episode/<int>` | EpisodeDetail(showId, episodeId) |
| `tv/<int>/season/<n>`, `tv/<int>?season=<n>[&episode=<n>]` | ShowDetail(id, initialSeason, highlightEpisode) |
| `tv` (any other subpath) | Tv |
| `person/<int>?name=<text>` | PersonDetail(id, name or `""`); no id → null |
| `music` | Music |
| `music/playlists` | Playlists |
| `music/playlist/<int>` | PlaylistDetail(id); invalid → Playlists |
| `music/artist/<int>` | ArtistDetail(id); invalid → Music |
| `music/album/<int>[?track=<int>]` | AlbumDetail(id, highlightTrackId); invalid → Music |
| `music/<anything else>` | Music |
| `youtube/<channelId>[?video=<id>&title=…]` | YouTubeChannel(channelId, `title` query or `"Channel"`, focusVideoId = non-blank `video` query) |
| `youtube` | YouTube |
| `video-playlists` | VideoPlaylists |
| `podcasts` (any subpath) | Podcasts (hub — no show object here) |
| `audiobooks` (any subpath) | Audiobooks (hub — see the side channel below) |
| `home-videos` (any subpath) | Home |
| `title/movie/…` | Movies |
| `title/tv/…`, `title/show/…` | Tv |
| `title/<anything else>` | null |
| `collections` (any subpath) | Movies |
| anything else | null |

Side channels read from the same link before navigation:

- **Review jump** (`ReviewJump.idIn`, `Ratings.kt`): the query's
  `review=<positive int>` is remembered; the destination title's
  reviews section scrolls to and highlights that review. A
  missing / blank / non-numeric / 0 `review` means no jump.
  (`?review=` does not change the destination itself.)
- **Audiobook** (`TitleLinks.note` / `audiobookIn`, `Ratings.kt`):
  for a `/player/audiobooks/<id>` link the `<id>` segment
  (URL-decoded) is remembered; the Audiobooks hub then opens that
  book. The destination is still the hub.
- **Notification settings** (`opensNotificationSettings`): true
  iff the destination is Settings **and** (query `section` =
  `notifications` **or** the path ends `/notifications`, e.g.
  `/player/settings/notifications`). This is the test
  notification's link shape (`/player/settings?section=notifications`).

Tray taps (phone only) run the same pipeline in the shell
(`PlayerShell.kt:407–431`), with two differences: a null
destination falls back to opening **Notifications** instead of
staying put, and the tap's ids are marked read
(`onRead` + `markRead`) after navigation. One special case comes
first: a tap whose link equals the now-playing widget's shuffle
link shuffles the library instead. Neither applies on TV (no tray).

## Polling / refresh

- The list refetches when any of its effect keys change:
  the client, a local `reload` counter, and
  `NotificationCenter.changed` (`NotificationsUi.kt:176`).
  `changed` bumps on: a check that posted something (or the first
  check that set the cursor), any `onRead`, and `onAllRead`. The
  `reload` counter is declared and keyed but **never incremented
  anywhere in the file** — there is no manual retry/refresh
  control on this screen; flag it, don't invent one.
- The shell keeps the badge fresh while the app is on screen:
  `NotificationsWhileOpen` (`NotificationsUi.kt:658`), started
  from `PlayerShell.kt:402`, runs
  `NotificationCenter.check(mayPost = false)` on entering the
  STARTED lifecycle state and then **every 5 minutes** until
  stopped. The check itself: `GET /api/player/notifications?
  limit=50&since=<cursor>` (cursor omitted on the first check),
  where the cursor is a per-(server lookupId, profileId) value in
  shared prefs (`"since:<lookupId>:<profileId>"`). `NotificationCursor.plan`:
  first check (no/≤0 cursor) posts nothing and sets the cursor to
  the feed's newest id; if the newest id went **backwards** vs the
  cursor (restored/new database) the cursor quietly resets to it
  and nothing posts; otherwise the to-post set is the feed's
  unread items with `id > cursor`, de-duplicated, ascending, and
  the cursor advances to max(cursor, newest). The feed's `unread`
  replaces the badge on every successful check. A failed check
  changes nothing (no cursor move, no badge change).
- No pull-to-refresh, no focus-regain refetch of the list beyond
  the `changed` flow above.

## Focus / keys (TV)

- There is no explicit initial-focus request in
  `NotificationsScreen` — focus starts wherever the shell's
  default puts it (contrast the hero pages' `rememberOpenOnPlay`).
- Every interactive element is a d-pad stop: the two header chips
  (`dpadFocusable`), each row as a whole (`tvArtFocus` + clickable),
  and the row's × as its own stop inside the row
  (`dpadFocusable`). OK on a row = open; OK on × = remove.
- The shell hides its top bar on this destination ("the remote's
  back is the back button; the bell is the page itself",
  `PlayerShell.kt:709`); left at a row's start opens the sidebar
  (shell shuttle) and Back pops the stack, as on the other pages.
  The screen itself handles no keys.

## Port notes (BrightScript / SceneGraph)

- **No system tray on Roku — and none is needed for parity.**
  Android TV already suppresses everything tray-shaped: `check`'s
  `canPost` requires `!isAndroidTv()`, `NotificationCenter.schedule`
  and `backgroundCheck` return immediately on TV, and the settings
  section's "This device" card is phone-only. The TV surface is
  exactly: badge + this list + the 5-minute in-app check. Port
  that; the 15-minute JobScheduler job, notification channels,
  POST_NOTIFICATIONS permission flow, group summaries and tray
  artwork fetching are phone machinery with no Roku analogue and
  no TV behaviour to match.
- **The cursor is device-local state.** Roku needs the same
  per-server/per-profile `since` value persisted (registry), with
  the same three rules (first check silent, backwards = quiet
  reset, advance to newest) — it drives nothing visual on TV
  except keeping `changed`/badge semantics identical, but dropping
  it changes when the list reloads.
- **Fire-and-forget writes stay fire-and-forget.** Mark-read,
  mark-all and delete update local state first and never surface
  a failure. Do not add retry UI or error toasts the Android
  screen doesn't have.
- **Routing is a pure function — port it whole.** The
  `NotificationRoutes` table above, plus the `?review=` and
  audiobook side channels, is the contract; its unit tests
  (`NotificationRoutesTest`, `RatingsLinksTest`) are the test
  vectors. Destinations the Roku port hasn't built yet should
  behave as Android's hub fallbacks do, not as nulls — flag any
  destination with no Roku screen yet as an open question rather
  than silently dropping the tap.
- **Unknowns / not in the Android code:** what kinds the server
  can send beyond KNOWN + SYSTEM (the fallback-label rule is the
  only contract), the server's own ordering before the client's
  id-descending re-sort, and whether `total` in a prefs/kinds
  payload matters here (the list never reads prefs). Not guessed.
