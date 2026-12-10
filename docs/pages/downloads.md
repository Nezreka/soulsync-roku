# Downloads — study (Android main dece11d, 0.8.4)

Sources read for this study (the code governs):

- `app/player/PlayerShell.kt` — destination routing, the admin gate
  (`isAdminUser` from `fetchMyDownloads`), the offline gate.
- `app/player/DownloadsAndAdminScreens.kt` — `AdminUsersScreen`
  (the AdminUsers destination, "Users & Downloads").
- `app/player/OfflineDownloadsScreen.kt` — `DownloadsScreen`,
  `TvDeviceDownloads`, `RemoteDeviceCard`, `DownloadsView`.
- `app/player/OfflineDownloadsUi.kt` — `DownloadSheet` (send mode),
  `DlColors`, sheet primitives.
- `app/player/OfflineText.kt` — `remoteGroups`, `ruleFor`, `ruleTag`,
  `seenAgo`, `kindCount` (in OfflineDownloadsScreen.kt).
- `core/player/OfflineApiClient.kt` — the `/api/player/offline`
  endpoints and `serverMessage`.
- `core/player/OfflineModels.kt` — `OfflineDevice`, `OfflineDeviceItem`,
  `OfflineWish`, `OfflineRule`, `OfflinePlan`, `OfflineQuality`.
- `core/player/OfflineQueue.kt` — `OfflineShelf` / `shelfOf`,
  `OfflineFormat`, `OfflineStorage.check/room`.
- `core/player/PlayerModels.kt` — `MyDownloadsResponse`,
  `AdminUsersOverview`, `AdminUserSummary`, `PlayerDownloadRow`.
- `core/player/PlayerApiClient.kt` — `fetchMyDownloads`,
  `fetchAdminUsers`, `setAdminUserDownloadPerm`.

## 1. Two destinations, one sidebar place each

The sidebar shows ONE of two places (sidebarlogic already mirrors this):

- **Admin** → "Users & Downloads" (`AdminUsers` destination) →
  `AdminUsersScreen`.
- **Not admin** → "Downloads" (`Downloads` destination) →
  `DownloadsScreen`.

The admin flag is the shell's: `PlayerShell` fetches
`GET /api/player/downloads` (`fetchMyDownloads(includeRemoved = false)`)
at launch and keeps `MyDownloadsResponse.is_admin`. The Roku shell
already does exactly this fetch (`sbDownloads` → `sbParseDownloadsAdmin`).

## 2. The Downloads destination on TV is NOT a local-downloads list

`DownloadsScreen` branches on `LocalIsTv` FIRST:

```kotlin
if (isTv) { TvDeviceDownloads(api); return }
```

A TV keeps no downloads of its own. The phone face (the local task
list, storage bar, free-up-space, download settings sheet) never runs
on TV. **The TV face is a remote manager for the profile's phones and
tablets** — this is the face the Roku port builds.

### 2.1 TvDeviceDownloads (OfflineDownloadsScreen.kt:887)

- Client: `OfflineApiClient` over root `$base/api/player/offline`.
- One fetch: `GET /api/player/offline/devices` →
  `OfflineDevices{devices: [OfflineDevice]}`, filtered
  `platform != "web"` (a web player keeps its own files and is not
  managed from here).
- Header: title "Downloads" (28sp ExtraBold) and the fixed subtitle:
  "Your phones and tablets keep the downloads. Send a movie or a
  season to one from its page, and manage what's on each here."
- States: error (with `DeviceRevoked` → the literal "This device was
  signed out."), loading spinner, empty ("No phones yet. Open SoulSync
  on a phone or tablet signed in to this profile."), else one
  `RemoteDeviceCard` per device, keyed by `device_id`.
- Any change inside a card bumps a `refresh` counter and the whole
  device list refetches.

### 2.2 OfflineDevice (OfflineModels.kt:263)

```
device_id (string, required), device_name "" , platform "android",
last_seen (ISO string?), free_bytes / limit_bytes / used_bytes
(FlexLong, 0), wifi_only (true), items [OfflineDeviceItem],
rules [OfflineRule], wishes [OfflineWish]
```

`OfflineDeviceItem`: `item_type`, `item_id` (FlexId → string),
`quality` "original", `size_bytes` (FlexLong), `state` "downloaded",
`progress` (FlexDouble), `title?`, `subtitle?`, `artwork?`,
`group` (JsonElement: null | string | {type,id,title|name,artwork,
subtitle}), `watched` false, `position_s`/`duration_s` (FlexDouble),
`kind?`, `downloaded_at` (ISO string?).

`OfflineWish`: `wish_id` (FlexId), `action` "add", `type`, `id`
(FlexId), `quality` "original", `title?`, `subtitle?`, `artwork?`.

`OfflineRule`: `rule_id` (FlexId), `device_id`, `type`, `id` (FlexId),
`quality` "original", `keep_next` (LenientInt, nullable),
`delete_watched` false, `follow` false, `title?`, `artwork?`.

### 2.3 RemoteDeviceCard (OfflineDownloadsScreen.kt:941)

One card per device:

- Header row: phone icon, `device_name` (blank → "Phone"), and a meta
  line joined with " · " from: `"<used> of <limit>"` when
  `limit_bytes > 0` else `"<used> used"`; `"<free> free"`;
  "Wi-Fi only" when `wifi_only`; `"seen " + seenAgo(last_seen)` when
  present. `OfflineFormat.bytes`: ≤0 → "0 MB"; ≥1 GB → trimmed
  1-decimal GB ("2.5 GB", ≥100 → integer); ≥1 MB → whole MB (min 1);
  else whole KB (min 1).
- A storage bar: fraction `used / (limit > 0 ? limit : used + free)`,
  clamped 0..1 (note: NO 512 MB reserve here — the reserve is only in
  the sheet's fit check, §3.3).
- A `note` line (accent-light) set by actions (see below).
- **Waiting**: `wishes` with `action == "add"`, under the section
  label "Waiting for <name>" (`<name>` = device_name, blank → "the
  phone"). Each: artwork, title (`title ?: id`), meta
  (`subtitle?` · `qualityTag(quality)` · "next time it's online"),
  and a **Cancel** pill → wish remove.
- **Items**, filed by kind: `remoteGroups(items)` folds items by
  their group ref (`"type|id"`; a groupless item is its own group
  keyed `"itemType|itemId"`; group title falls back group.title →
  first item's title → the id; artwork group.artwork → first item's).
  Groups are bucketed by `shelfOf(first item's itemType)`:
  episode→TV, movie→Movies, youtube→YouTube, home→Home videos,
  podcast_episode/podcast→Podcasts, audiobook→Books, else Music.
  Sections render in `OfflineGrouping.SECTIONS` order, with ITS
  labels (OfflineQueue.kt:436): **TV shows, Movies, YouTube, Music,
  Audiobooks, Podcasts, Home videos**. (The card's own storage-bar
  legend on the phone face uses the same list; the shelf enum's own
  labels — TV/Movies/YouTube/Home videos/Music/Podcasts/Books —
  are not what the section headers print.)
- Each kind header: label + `"<kindCount> · <bytes>"` where kindCount
  counts ITEMS (not groups): TV/Podcasts "N episodes", Movies "N
  movies", Books "N books", Music "N songs", YouTube/Home "N videos"
  (singular at 1). Tapping the header folds/unfolds the kind. Fold
  state and sort are **device-local view prefs** (Android
  SharedPreferences `soulsync_downloads_view`: `sort` = "recent"
  (default) | "az", `folded` = set of shelf names) — on Roku these
  live in the device-prefs registry store.
- Group sort inside a kind: AZ → by title (case-insensitive) then id;
  Recent → by the group's newest item `downloaded_at` descending,
  then title.
- Group row: artwork (40×56), title — a `season` group reads
  `"<title> · Season N"` (N from the id after ':', 0 → "Specials") —
  meta `"<n> on <name> · <bytes>"`, and the smart tag when a rule
  backs the group: `ruleFor(type, id, rules)` maps a season to its
  show (`type "show"`, id before ':'); `ruleTag` =
  "Smart" + ("stays in step" for a following playlist | "newest K"
  for a podcast with keep>0 | "next K unwatched" for keep>0) +
  ("deletes played" podcast / "deletes watched" other, when
  delete_watched and not playlist) + qualityTag, joined " · ".
- Group actions (skipped for a "single": 1 item and type ∈
  {movie, youtube, the item's own type}): **Add the rest** and
  **Smart settings** (only for season/show/playlist/podcast; Smart
  settings retargets season→show id before ':') open the
  DownloadSheet (§3); **Remove all** → wish remove for the group.
- Item rows: title (`title ?: item_id`), dimmed when watched; meta
  joined " · " from qualityTag (only when size > 0 for bytes):
  qualityTag · bytes (when >0) · state word: downloaded →
  "watched" | "on the phone"; downloading → "downloading NN%";
  queued → "waiting"; else the raw state. The state word is green
  ("Done") only for downloaded-and-unwatched. Button: **Remove**
  (downloaded) else **Cancel** → wish remove for the item.
- Footer: "Changes reach <name> the next time it's online."
- Empty device (no items, no waiting): "Nothing on it yet."

### 2.4 Wishes — the only write the TV makes here

`POST /api/player/offline/wishes` with body
`{device_id, action, type, id, quality}` (OfflineApiClient.wish).
Remove/cancel both send `action: "remove"` (a cancel of a waiting add
is the same call). On success the note is
"Done. <name> changes the next time it's online."; on error
"Didn't change: <server message>". `<name>` here is
`device_name.ifBlank { "the phone" }`. The list then refetches.

`serverMessage(code, body)` (OfflineApiClient): body `message` wins;
else the `error` code maps: downloads_disabled → "Downloads are
turned off for this profile.", conversion_off → "Only the original
can be downloaded: converted copies are off for this profile.",
not_allowed/restricted → "This profile can't play this.",
not_found → "This isn't on the server any more.", not_your_device →
"Another device already reports with this id.", any other error
string is shown raw; else `detail`; else by code: 401 "Not signed
in. Pick your profile again.", 403 "Downloads are turned off for
this profile.", 404 "This isn't on the server any more.", 409 "The
server is busy with this one. Try again soon.", 429/503 "The server
is busy. It'll try again.", else "Server returned HTTP <code>".

## 3. The DownloadSheet in send mode (OfflineDownloadsUi.kt:481)

Opened from a device card with `sendMode = true` and
`initialDeviceId = <that device>`. (The sheet's other entry points —
detail pages' download buttons — belong to those pages' milestones;
the sheet itself is one component and is ported whole in its send
path. The local path, `deviceId == myId`, cannot occur on TV: a TV
has no device id of its own in the offline system.)

Flow:

1. `GET /api/player/offline/devices` once (other devices only;
   empty + sendMode → loadError "No phones yet. Open SoulSync on a
   phone or tablet signed in to this profile, and it shows up here.").
   With initialDeviceId set, the picker starts on that device.
2. `GET /api/player/offline/plan?type=&id=&device=[&count=]` whenever
   target/device/podcast-count changes (count only for podcasts,
   default 5). `OfflinePlan`: `kind` ("video" ⇒ isVideo), `title`,
   `subtitle?`, `artwork?`, `items [OfflinePlanItem]`, `qualities
   [OfflineQuality]`, `conversion_off` bool, `rule` (the device's
   OfflineRule for the target, nullable), `free_bytes`, `limit_bytes`
   (FlexLong). PlanItem: item_type, item_id (FlexId), title "",
   subtitle?, artwork?, duration_s, size_bytes, on_device bool,
   device_state?, watched, position_s. Quality: id, label "", sub "",
   total_bytes, per_item_bytes {key: bytes} where key =
   `offlineKey(itemType, itemId)` = `"<type>:<id>"` (OfflineModels'
   `offlineKey`).
3. Quality default: the existing rule's quality if offered, else the
   remembered quality (device settings — phone-only state; on TV the
   rule/plan path applies), else "phone" for video when offered,
   else the first quality.
4. `missing` = plan items not on the device and with no device_state.
   `bytesFor(q)` = sum over missing of per_item_bytes[key] (falling
   back to the item's size_bytes for "original", else 0); when
   per_item_bytes is empty: total_bytes if ALL items are missing,
   else 0.
5. Fit: `OfflineStorage.check(need, used, limit, free)` —
   room = min(limit>0 ? max(limit−used,0) : ∞, max(free − 512 MB, 0));
   fits when need ≤ room; OVER_LIMIT when limit>0 and
   need > limit−used; else NO_SPACE. used/limit/free come from the
   plan's values when >0, else the device row's. The fits line:
   fits+limit → "Fits: <room> free under its <limit> limit";
   fits → "Fits: <room> free on the phone"; OVER_LIMIT → "Needs
   <need>, only <room> left under the <limit> limit. Pick a smaller
   quality, free up space or raise the limit."; else "Needs <need>,
   only <room> free on the phone."
6. Podcast targets get a NEWEST EPISODES picker (1/3/5/10/25) that
   refetches the plan.
7. Smart downloads (ruleType: season/show→"show", playlist,
   podcast; else none): toggles "Keep the next K unwatched ready"
   (show, K ∈ 1/3/5, default 3) / "Keep the newest K episodes ready"
   (podcast, default 5), "Delete an episode once it's watched" /
   "…once it's played" (podcast), "Keep in step as the playlist
   changes" (playlist follow). Rule state seeds from plan.rule ??
   the device row's rules. `ruleChanged` compares wanted vs existing
   (quality, keep_next with off=0, delete_watched, follow).
8. Primary button label: count==0 && ruleChanged → "Save smart
   downloads" / "Turn off smart downloads"; count==0 → "Already on
   the phone"; else "Send it" / "Send N <noun>" + " · <bytes>" when
   need>0. Enabled when not busy and (count>0 || ruleChanged) (the
   local fit gate does not apply to a send).
   On press (remote path): save the rule first if changed —
   unwanted → `DELETE /api/player/offline/rules/<rule_id>`;
   wanted → `POST /api/player/offline/rules` with
   `{device_id, type, id, quality, keep_next (always sent; 0 =
   delete-watched only), delete_watched, follow}` — then, when
   count>0, `wish(device, "add", target.type, target.id, quality)`.
   Done message: "Sent to <device name>. It downloads the next time
   it's online." (+ " Smart downloads on" when a rule saved), or
   "Didn't send: <message>", or "This device was signed out." on
   revocation.
9. Heading: `sheetHeading(type, send=true)` = "Send a season / a
   show / an album / an artist / a playlist / a podcast / an
   audiobook / a movie / an episode / a song / a video to a phone"
   (else "Send this to a phone"). Sub-line: plan title (fallback
   target title) · subtitle; and for multi-item plans "N <noun>"
   (+ " · M not downloaded" or " · all on the phone").
   `conversion_off` shows "Only the original is offered: smaller
   copies are turned off for this profile." Video plans show
   "Subtitles and chapter marks come along". An empty plan shows
   "Nothing here can be downloaded yet: the server has no file for
   it."

## 4. Users & Downloads (AdminUsers destination)

`AdminUsersScreen` (DownloadsAndAdminScreens.kt):

- Header: "Users & Downloads" + two pill tabs, **Users & Devices**
  (`admin`) and **My Downloads** (`mine`). The mine tab embeds
  `DownloadsScreen` — on TV, TvDeviceDownloads again (§2).
- The admin tab fetches
  `GET /api/player/admin/users[?profile_id=N][&status=downloaded|removed]`
  (`fetchAdminUsers`) whenever the selected user / status filter /
  refresh tick changes. Response `AdminUsersOverview{success, users:
  [AdminUserSummary], downloads: [PlayerDownloadRow], totals:
  {active_downloads, removed_downloads, active_bytes}}`.
  AdminUserSummary: id, name, is_admin, avatar_color?,
  allow_downloads (true), max_items, active_downloads,
  removed_downloads, active_bytes, active_devices, last_download_at?.
  PlayerDownloadRow: id, profile_id, profile_name?, device_id,
  device_name, item_type, item_id, title, subtitle?, artwork?,
  quality, size_bytes, status ("downloaded"), downloaded_at,
  removed_at?.
- Subtitle line: "Manage household download permissions and monitor
  offline storage across paired devices."
- Summary cards: "Users" = users.size, "On devices" =
  totals.active_downloads, "Storage" = bytes(totals.active_bytes)
  (here `formatDownloadBytes`: ≤0 → "—", else OfflineFormat.bytes),
  "Removed" = totals.removed_downloads.
- "Profiles" section: one row per user — initial avatar, name,
  "ADMIN" chip when is_admin, meta `"<active> on device ·
  <bytes> · <removed> removed"`. Tapping toggles the profile_id
  filter (refetch). Non-admin rows carry a Switch for
  allow_downloads → `PUT /api/player/admin/users/<id>/downloads`
  with body `{allow_downloads: <bool>, max_items: 0}`
  (`setAdminUserDownloadPerm`, maxItems default 0), then a refetch.
- "Download Activity" with filter pills All / On device
  (status=downloaded) / Removed (status=removed), then one row per
  download: `"<title> (<ITEM_TYPE uppercase>)"`, meta
  `"<profile_name ?: "User <profile_id>"> · <device_name> ·
  <bytes>"`, and a status chip "On device" (status == "downloaded",
  green) else "Removed" (rose).
- Error state: the error message in rose; loading shows LoadingBox
  only while there is no overview yet.

## 5. Roku notes

- All reads/writes go through the existing ApiTask (get/post/put/
  delete all supported). The offline root is a path prefix, nothing
  more.
- `seenAgo(iso)`: parse ISO instant (or a naive `yyyy-MM-ddTHH:mm:ss`
  read as UTC); <2 min "just now", <60 "N min ago", <48 h "N h ago",
  else "N days ago"; unparseable → the raw string.
- FlexId/FlexLong/FlexDouble are the server's loose encodings (ids
  and numbers may arrive as JSON strings or numbers) — the port's
  parsers must accept both, as the other milestones' do.
- DIVERGENCE candidates: none in behavior. The sheet's local-download
  path and the phone Downloads face are unreachable on Android TV
  itself, so they are out of scope by Android's own branching, not
  cut by the port.
