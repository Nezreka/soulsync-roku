# Page study — Watching Now (presence, watch parties, finish together)

Orientation for the port. The Android code governs; where this study
and the code disagree, the code wins. Base: Android main
`dece11dcae117ae8aa5eea50adb793068583615a` (app 0.8.4).

## Android sources

- `android/app/.../player/WatchPartyAndWatchingScreen.kt` —
  `WatchingNowScreen` (line 127; the routed composable — see
  Routing), plus the phone layout, `CinemaWatchingCard`,
  `WatchPartyCinemaCard`, `MobilePartySeed`, and the party
  create/room surfaces this page launches.
- `android/app/.../player/TvWatchingNow.kt` — the **TV layout**
  (`TvWatchingNow`, line 151) and `WatchingNowText` (line 47),
  the wording/formatting object both layouts' TV side uses.
- `android/app/.../player/GuideWatchlistWatchingScreens.kt` —
  despite the filename, it contains **no** WatchingNow composable
  (and no Guide screen either — only Watchlist and Search live
  there); the name is a leftover.
- `android/app/.../player/PlayerShell.kt` — routing (2766–2783)
  and the sidebar badge (351, 577, 2387–2395).
- `android/app/.../player/PlayerLinks.kt` — `watchingDetails`
  (line 25), the session "details" destination rule.
- `android/app/.../player/Foreground.kt` — `rememberOnScreen`
  (line 15), the gate on the poll loop.
- `android/core/player/.../PlayerApiClient.kt` — `fetchPresence`
  (864), `fetchWatchTogether` (869), `fetchWatchParties` (878),
  `fetchWatchParty` (883), `joinWatchParty` (918).
- `android/core/player/.../PlayerModels.kt` — `WatchingSession`
  (1437), `PresenceResponse` (1475), `SocialProfileRef` (1421),
  `PresenceChannelRef` (1430), `TogetherTitle` / `TogetherPlace`
  (1496 / 1481), `WatchParty` (1563) and family, `ProgressMeta`
  (16).

## Routing — which composable, and the second entry point

`PlayerShell.kt:2766` routes `PlayerDestination.WatchingNow` to
`WatchingNowScreen(api, coordinator, onNavigate, onDeviceRevoked)`
in `WatchPartyAndWatchingScreen.kt`. The same composable is also
routed at :2767 for `PlayerDestination.StartWatchParty`, with an
`initialSeed: MobilePartySeed` built from the destination's
`itemType, itemId, title, artwork, backdrop, subtitle, showId` —
that entry opens the screen with the party-create surface already
up (see Actions). `WatchingNowScreen` itself branches on
`LocalIsTv`: TV renders `TvWatchingNow`; the phone renders the
in-file `LazyColumn` layout. **The TV layout governs the port**;
the phone layout is summarised at the end for completeness.

Sidebar: **"Watching now"** (Group icon, PlayerShell.kt:2387),
shown unless the profile's nav prefs hide `/player/watching`
(guests are *not* excluded, unlike Watchlist). It carries the
watching badge, below.

## The TV page

`TvWatchingNow` renders through the shared `TvStageBrowse` stage
(the Home stage machinery — its own study): title **"Watching
Now"**, a summary line, shelves of spotlight cards, and a header
action. Sections appear **only when non-empty**, in this order:

1. **"Playing now"** shelf (key `on-air`, widescreen cards) — one
   card per presence session, **in server order** (no client sort).
2. **"Watch parties"** shelf (key `parties`, widescreen cards) —
   one card per party, server order.
3. **"Finish together"** shelf (key `together`, **poster** cards),
   subtitle **"started with someone in the last 60 days"** — one
   card per together title, server order.

Header action: a **"Start a watch party"** button (accent pill,
`StartPartyButton`), present even when the page is empty.

**Summary line** (`WatchingNowText.summary`, TvWatchingNow.kt:126):
parts joined `" · "` — `"<N> screen playing"` / `"<N> screens
playing"` when sessions > 0, `"<N> watch party"` / `"<N> watch
parties"` when parties > 0; when both are zero the line is
**"Nothing playing right now"**. When activity sharing is off, a
further part is appended: **"your activity sharing is off, so
nobody sees yours"**.

**Empty state** (all three lists empty): `TvStageEmpty` with
headline **"Nothing's playing right now"** and body **"When
someone in the house plays something, it shows here and you can
watch it on this tv from where they are. Start a watch party to
watch something together, in sync."** Note there is no separate
per-section empty state on TV: empty sections simply vanish. (The
phone layout differs — it always shows an "On Air Right Now"
header with an `EmptyBox` — see Phone layout.)

**Loading / error:** the screen shows `LoadingBox` until the
*first* `refreshAll()` completes. There is **no error state at
all**: a failed fetch (any `Error` result) leaves the previous
data in place, and a failed first load lands on the empty page.
`DeviceRevoked` is honoured only from the presence fetch inside
`refreshAll` → `onDeviceRevoked()`; revoked results from the
party/together fetches are ignored like any other non-Success.

### Session card ("Playing now")

Built by `sessionCard` (TvWatchingNow.kt:228):

- **Title**: `session.resolvedTitle` (DTO rules below).
- **Subtitle**: `WatchingNowText.status(name, you, itemType,
  isPlayingNow, channel)` — one of, with `who` = "You" for your
  own session else the profile name:
  - live with a channel: **"You're on CH 5 · NBC"** / **"Mia is
    on CH 5 · NBC"** (channel string = `"CH <number>"` and the
    channel name, non-blank parts joined `" · "`, only when
    `session.live` is true)
  - not playing: **"You paused"** / **"Mia paused"**
  - audio kind: **"You're listening"** / **"Mia is listening"**
  - otherwise: **"You're watching"** / **"Mia is watching"**
- **Meta chips**: `[resolvedSubtitle?, timeLine?, "OK: <join
  label>"]`, nulls dropped.
  - `timeLine(position, duration)` (TvWatchingNow.kt:76): no/zero
    duration → **"at 12:03"** when position > 0, else nothing;
    with duration → **"12:03 of 42:10 · 30 min left"**, where the
    tail is **"under a minute left"** (< 1 min), **"<m> min
    left"** (< 60), or **"<h> h <m> min left"**. Clocks are
    `m:ss`, or `h:mm:ss` at an hour or more (`WatchingNowText.clock`).
  - Join label (`joinLabel`, :90): live → **"Tune in here"**;
    position < 5s → **"Continue here"** (you) / **"Watch here"**
    (other); else **"Continue here from 12:03"** (you) / **"Watch
    here from 12:03"** (other).
- **Badge**: **"You"** for your own session, else the profile
  name. `isLive` = `session.live` (drives the stage's live look).
- **Art**: `artwork.resolve(resolvedArtwork)` else
  `artwork.forItem(itemType, itemId, preferBackdrop = !isAudio)`;
  used as both poster and backdrop. Fallback icon: music note for
  audio kinds, movie icon otherwise.
- **Progress**: fraction `resolvedPosition / resolvedDuration`
  clamped 0..1, only when a positive duration exists; the stage
  draws it as a bar under the stage words (`StageProgress`, min
  visual width 0.02).
- **OK (click)**: join — play the session's item here (Actions).
- **Hold OK (long-press)**: a context menu (`MediaContextItem`
  with `actionsOnly = true`) whose extra actions are, in order:
  the join action (label = the join label above); **"Start a
  watch party with this"** when the kind can party (movie /
  episode / youtube); **"Go to details"** when a details
  destination exists.

### Party card ("Watch parties")

Built by `partyCard` (TvWatchingNow.kt:260):

- **Title**: `party.title`.
- **Subtitle**: **"Hosted by you"** when `isHost`, else **"Hosted
  by <host name>"** (`hostProfile.name`, fallback **"someone"**),
  + **" · <viewers>"** where viewers = **"1 viewer"** / **"<N>
  viewers"**.
- **Status** (`partyStatus`, TvWatchingNow.kt:118):
  `"playing"` → **"Live · 12:03"** (live position); `"paused"` →
  **"Paused · 12:03"**; `"scheduled"` → countdown:
  **"Starting now"** (≤ 0 min), **"Starts in 20 min"** (< 60),
  **"Starts in 2 h 5 min"** (note: always both parts, even
  "2 h 0 min"); any other status (incl. `"lobby"`, `"ended"`) →
  **"In the lobby · <ready> of <members> ready"**.
- **Meta chips**: `[status, meta.subtitle?, "OK: <primary>"]`.
- **Overview line**: when the party is in lobby/scheduled and has
  a `lobbyTrack`: **"Lobby music: <title>"** (+ **" · <artist>"**
  when the artist is non-blank).
- **Badge**: the status string, except for live parties
  (playing/paused) where the badge is null; `isLive` = status
  `"playing"` only.
- **Primary action / OK**: live (playing or paused) → **"Jump in
  at 12:03"** and OK jumps in; scheduled and not a member →
  **"RSVP and open the lobby"**; otherwise **"Open the lobby"** —
  both open the party room. Long-press menu extras: the primary
  action, plus for live parties **"Open the lobby (chat, who's
  here)"**.

### Together card ("Finish together")

Built by `togetherCard` (TvWatchingNow.kt:292). A title groups
this profile's place (`mine: TogetherPlace?`) with others'
(`others`, falling back to the flat `profiles` name list for the
"with" line):

- **Title**: `mine.meta.parentTitle` ?: `mine.meta.title` ?:
  `t.title`, and when all are blank the TV card falls back to
  **"Something you started"** (the phone layout uses "Shared
  Title" — divergence between layouts, TV wording governs here).
- **Subtitle**: `withLine(names)` — **"With Mia"**, **"With Mia
  and Sam"**, **"With Mia, Sam and Jo"**, or **"With Mia, Sam and
  2 more"** (names de-duplicated, blanks dropped; null when no
  names → no subtitle).
- **Meta chips**: `[mine.meta.subtitle?, …]` plus **"You finished
  it"** when `mine.finished`, else the `timeLine` of my position.
- **Progress**: my fraction when `mine` has a positive duration;
  `watched` = `mine.finished` (the stage's watched treatment).
- **OK**: resume when `mine` exists and is not finished; else, for
  a party-able kind, open party-create seeded from the title;
  else nothing. Long-press extras mirror this: **"Resume from
  12:03"**, and **"Finish it as a watch party"** for movie /
  episode / youtube.

## Where the data comes from

`refreshAll()` (WatchPartyAndWatchingScreen.kt:177) fires three
fetches **concurrently** and applies each Success independently:

- `GET /api/player/presence` — `fetchPresence`
  (PlayerApiClient.kt:864) → `PresenceResponse` whole: `sessions`
  replaces the session list, `sharing` replaces the sharing flag.
- `GET /api/player/parties` — `fetchWatchParties` (:878) → the
  envelope's `parties` list of `WatchParty`.
- `GET /api/player/presence/together` — `fetchWatchTogether`
  (:869) → the envelope's `titles` list of `TogetherTitle`.

**Polling:** after the first load, a loop delays **8 seconds**
and refreshes **only while the screen is on screen**
(`rememberOnScreen` = lifecycle at least STARTED,
Foreground.kt:15); off-screen iterations are skipped, not
accumulated. There is no other refresh trigger on the page itself
(closing the party-create surface or the party room calls
`refreshAll()` once — see Actions). Nothing here is seeded from
`HomeWarmCache`.

### The sidebar badge

The shell — not this page — computes it, **once at shell start**:
`LaunchedEffect(api)` in PlayerShell.kt fetches presence a single
time and sets `watchingOthersCount = sessions.count { !it.you }`
(:577) — sessions belonging to *other* profiles only; your own
sessions never count, and parties/together titles never count.
The sidebar item shows it as `badgeCount` (:2392). It is **not**
re-polled by the shell: the badge is a launch-time snapshot that
only changes on restart/re-pair. (This page's own 8s poll does
not feed the badge.)

### DTOs (kotlinx `@Serializable`; "required" = no default)

`WatchingSession` (PlayerModels.kt:1437) — unusually, almost every
field is defaulted, so a sparse row still decodes:

| field (wire) | type | default |
|---|---|---|
| `profile_id` | Int | 0 |
| `profile` | `SocialProfileRef?` | null |
| `profile_name` | String | `""` |
| `avatar_color` | String? | null |
| `you` | Boolean | false |
| `item_type` | String | `""` |
| `item_id` | String | `""` |
| `title` | String | `""` |
| `subtitle` | String? | null |
| `artwork` | String? | null |
| `meta` | `ProgressMeta?` | null |
| `playing` | Boolean | **true** |
| `paused` | Boolean | false |
| `live` | Boolean | false |
| `channel` | `PresenceChannelRef?` | null |
| `position` | Double | 0.0 |
| `duration` | Double? | null |
| `position_seconds` | Double | 0.0 |
| `duration_seconds` | Double? | null |

Resolved accessors (the page never reads the raw fields for
display): `resolvedName` = `profile.name` if non-blank, else
`profileName`, else **"Someone"**; `resolvedTitle` = `meta.title`
if non-blank, else `title`, else **"Playing"**;
`resolvedSubtitle` = `meta.subtitle` if non-blank, else
`subtitle`; `resolvedArtwork` = `meta.backdrop` ?: `meta.artwork`
?: `artwork`; `resolvedPosition` = `position` when > 0 else
`positionSeconds`; `resolvedDuration` = `duration` ?:
`durationSeconds`; `isPlayingNow` = `playing && !paused`.

`PresenceResponse` (:1475): `{ sessions: List<WatchingSession> =
emptyList(), sharing: Boolean = true }`.

`SocialProfileRef` (:1421): `{ name: String = "Someone",
avatar_color: String?, avatar_url: String? }` (both nullable,
default null). `PresenceChannelRef` (:1430): `{ id: String = "",
name: String = "", number: Int? = null }`. `ProgressMeta` (:16):
all-nullable — `title, subtitle, artwork, backdrop, href,
parent_id, parent_title, start_at`.

`TogetherTitle` (:1496): `{ key: String = "", mine:
TogetherPlace?, others: List<TogetherPlace> = [], item_type:
String = "", item_id: String = "", title: String = "", artwork:
String?, profiles: List<String> = [] }`.
`TogetherPlace` (:1481): `{ item_type = "", item_id = "",
position: Double = 0.0, duration: Double?, finished: Boolean =
false, meta: ProgressMeta?, profile_id: Int = 0, profile:
SocialProfileRef? }`.

`WatchParty` (:1563) — the fields this page reads; the DTO carries
more for the room (members, messages, pee-break state) that
belongs to the party-room study:

| field (wire) | type | default |
|---|---|---|
| `id` | String | **required** |
| `host_profile_id` | Int | 0 |
| `host_profile` | `SocialProfileRef?` | null |
| `is_host` / `is_member` / `can_control` / `majority_ready` | Boolean | false |
| `title` | String | `"Watch Party"` |
| `item_type` | String | `"movie"` |
| `item_id` | String | `""` |
| `meta` | `ProgressMeta?` | null |
| `status` | String | `"lobby"` (`scheduled` \| `lobby` \| `playing` \| `paused` \| `ended` per the DTO comment) |
| `scheduled_for` | Double? (epoch seconds) | null |
| `control_mode` | String | `"host"` |
| `position` / `live_position` / `server_now` | Double | 0.0 |
| `lobby_track` | `WatchPartyLobbyTrack?` | null |
| `member_count` / `ready_count` | Int | 0 |

(`members` and `messages` default to empty lists; counts come from
`member_count` / `ready_count`, not from the list sizes.)

**Kind sets** (`WatchingNowText`, TvWatchingNow.kt:48): audio =
`{"track", "audiobook", "podcast_episode"}`; party-able =
`{"movie", "episode", "youtube"}`. Everything else is treated as
video.

## Actions and API writes

All playback goes through the playback coordinator with an
`ActivePlayable` (the coordinator is **not in this milestone** —
see Deferred). This page itself writes to the API in exactly one
place: joining a live party you are not yet a member of.

- **Join a session** (`joinSession`, WatchPartyAndWatchingScreen.kt:207):
  builds `ActivePlayable(itemType, itemId, title =
  resolvedTitle, subtitle = resolvedSubtitle ?: resolvedName,
  artworkUrl, streamUrl = api.streamUrl(itemType, itemId),
  isVideo = !isAudio, resumePositionMs = resolvedPosition ×
  1000)` and calls `playAudio` / `playVideo` by kind. Offered for
  **every** session including your own (`you`) — on TV there is
  no "Join" button as such; OK *is* the join. **No stop or
  transfer of the other screen exists anywhere on this page** —
  joining starts a second, independent playback here at their
  position; the source screen is untouched. (An admin stopping a
  stream is a server-side feature — `ServerOrders`, PlayerModels.kt
  — not something this page sends.)
- **Jump into a live party** (`jumpIntoLiveParty`, :148): if
  `!party.isMember`, first `joinWatchParty(party.id, ready = true)`
  = `POST /api/player/parties/<id>/join` with body `{"ready":
  true, "rsvp": false}` (PlayerApiClient.kt:918); then refetch
  `GET /api/player/parties/<id>` and `playVideo` an
  `ActivePlayable` with `subtitle = "Watch Party · <host name or
  "Host">"`, `resumePositionMs = livePosition × 1000`, and
  `partyId = party.id` (the field that puts the coordinator into
  party-sync mode).
- **Open the lobby / room**: sets `activePartyId`; TV renders
  `TvPartyRoom`, the phone `WatchPartyRoomDialog` — a separate
  surface with its own study. Dismissing it calls `refreshAll()`.
- **Start a watch party** (header button, a card's party action,
  or the `StartWatchParty` destination): opens party-create — TV
  `TvPartyStartScreen`, phone `CreateWatchPartyDialog` — seeded
  with a `MobilePartySeed { itemType, itemId, title, subtitle?,
  artwork?, backdrop?, showId?, startAtSec? }`. Seeds from a
  session carry no `startAtSec`; seeds from a together title carry
  `startAtSec = WatchPartyText.startPoint(mine.position,
  mine.finished)` (the finish-together start point). On create,
  `PartyStartPoints.remember(party.id, startAt)`, the new party's
  room opens, and `refreshAll()` runs. On TV, dismissing a create
  surface that was opened *from* the `StartWatchParty` destination
  with its seed untouched pops Back to the originating page
  instead of landing on Watching Now.
- **Details** (`PlayerLinks.watchingDetails`, PlayerLinks.kt:25):
  movie → `MovieDetail(itemId:Int)`; show → `ShowDetail(Int)`;
  episode → `ShowDetail(parentId:Int)`; youtube → `YouTubeChannel(
  parentId, channelTitle = meta.parentTitle ?: resolvedSubtitle
  ?: "Channel", focusVideoId = itemId)`, or plain `YouTube` when
  no parent id; track → `AlbumDetail(parentId:Int)`; anything else
  (audiobook, podcast_episode, unparseable ids) → **no
  destination**, and the "Go to details" action is not offered.
- **Resume a together title** (`resumeTogether`, :243): no-op
  when `mine` is null; otherwise plays `mine`'s item (falling
  back to the title's own type/id when mine's are blank) at
  `mine.position`, title = `mine.meta.parentTitle ?:
  mine.meta.title ?: t.title` (blank → "Shared Title" in this
  shared action, though the TV card never shows that string).

## Focus / keys (TV)

- The page is a `TvStageBrowse`: focus behaviour (stage card,
  shelf rows, hold-OK menus, left-to-sidebar shuttle, Back pops)
  is the stage's, shared with Home — see the Home study. This page
  adds no focus logic of its own beyond the header's "Start a
  watch party" button being a normal dpad stop.
- Long-press (hold OK) on any card opens its context menu; the
  menu is `MediaContextMenuSheet` with `actionsOnly = true`, so it
  shows only the extra actions listed per card above (no
  watchlist/rating rows).

## Phone layout (for completeness — not ported)

A `LazyColumn` of full-width cinema cards: header **"Watching
Now"** + **"<P> parties · <S> live screens"** + a "Watch Party"
button; a sharing-off notice card (**"Activity sharing is off in
Settings, so others can't see what you're playing."**); then
either a "★ SOULSYNC THEATER LOUNGE" promo card (no parties) or
the first party as a 226dp hero (`"LIVE NOW · 12:03"` /
`"PAUSED · …"` / `"SCHEDULED · …"` / `"THEATER LOBBY · 2/3
READY"`, buttons "Jump In (…)" / "Lounge" / "RSVP & Enter" /
"Enter Theater Lobby") with remaining parties as cinema cards;
then **"On Air Right Now"** with `EmptyBox("All screens are
quiet. Live sessions show up here.")` or one `CinemaWatchingCard`
per session (status pill `"CH 5 · NBC"` / `"LISTENING"` /
`"WATCHING"` / `"PAUSED"`, Join button **"Tune in"** (live) or
**"Join 12:03"**, "Details" when applicable — its card also
computes a party action that the TV actions set exposes but the
phone card's rendered buttons do not include); then **"Finish
Together"** + **"Shared watch history · last 60 days"** as a
horizontal strip of 276dp cards ("With …", "Resume", "🍿 Party").

## Port notes (BrightScript / SceneGraph)

- **Three feeds, one page, independent failure**: keep the
  per-feed Success application — a parties outage must not blank
  the sessions shelf. And keep the no-error-state behaviour
  visible in the divergence list: first-load failure renders as
  the empty page.
- **The 8s poll is presence-grade data**: sessions/parties/together
  all ride the same timer, gated on the screen being visible.
  Roku's equivalent is a Timer node observed only while the scene
  is in the stack top; do not poll from the shell for the page,
  and do not expect the sidebar badge to tick — it is a
  launch-time snapshot by design (above).
- **Countdowns are computed from the wall clock at render time**
  (`nowSec` is captured once per recomposition on TV,
  TvWatchingNow.kt:168); a sitting page's "Starts in …" only
  changes when the 8s poll redraws it. That falls out naturally
  if the port recomputes on each refresh.
- **No presence heartbeat is sent by this page.** Appearing in
  someone else's Watching Now is the *player's* heartbeat
  (`POST /api/player/presence`, the coordinator's business), not
  this page's; the port of this page is read-only apart from the
  party join above.
- Emoji in strings (🍿 in the phone layout) do not exist in the
  TV layout's strings — the TV copy above is emoji-free; keep it
  that way.

## Deferred (not this milestone)

- **Playback coordinator**: every join/resume/jump-in hands it an
  `ActivePlayable`; Roku emits the play request to the shell's
  stub. Party-sync playback (`partyId` on the playable) is the
  coordinator's and the party room's concern.
- **Party room and party create** (`TvPartyRoom`,
  `TvPartyStartScreen`): separate surfaces launched from here,
  needing their own studies before they are built.
  (Landed in tail milestone 2: see docs/pages/watch-party.md —
  PartyStartScreen + PartyRoomScreen, pushed by the shell from
  this page's WatchPartyCreate / WatchPartyRoom routes.)
