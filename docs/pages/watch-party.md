# Study: Watch Party — create + room (TV faces)

Android sources (base commit dece11dcae117ae8aa5eea50adb793068583615a):

- `android/app/.../player/TvPartyStart.kt` (427) —
  `TvPartyStartScreen`, `TvPartyTitlePicker`, `PartyStartLayout`,
  `PartyStartChoices`.
- `android/app/.../player/TvPartyRoom.kt` (643) —
  `TvPartyRoomScreen`.
- `android/app/.../player/TvPartyParts.kt` (435) —
  `PartyTvButton`, `PartyTvChoice`, `PartySettingRow`,
  `PartyBackdrop`, `PartyTvLayer`, `TvPartyTextPrompt`,
  `PartyReactionRow`, `PartyBubbles`, `landFocus`.
- `android/app/.../player/TvPartyPanel.kt` (250) — the phone
  faces of the same flows (not ported; the TV faces govern).
- `android/app/.../player/WatchPartyText.kt` (256) — every
  user-visible string and pure rule: `PartyStartPoints`,
  `REACTIONS`, `ReactionLimiter`, `SCHEDULES`, labels,
  `canStart`, `primary`, `roomHeadline`, `roomHint`,
  `memberState`, `startPoint`, `episodeSeed`, `refocusMain`.
- `android/app/.../player/WatchPartyAndWatchingScreen.kt` —
  `WatchingNowScreen` hosts both surfaces as overlays
  (`PartyTvLayer`); `partyCandidates` (title picker data),
  `StartWatchParty` destination seeds.
- `android/app/.../player/PlayerModels.kt:1563` — `WatchParty`
  and family; `PlayerApiClient.kt` party calls
  (`createWatchParty`, `fetchWatchParty`, `joinWatchParty`,
  `leaveWatchParty`, `partyState`, `partyChat`,
  `deleteWatchParty`).

## Architecture note (port shape)

On Android both surfaces render OVER Watching Now (the start
screen and the room are overlays hosted by `WatchingNowScreen`).
The Roku port's Watching Now already emits
`{destination: "WatchPartyCreate"}` and
`{destination: "WatchPartyRoom", id}` navigation requests, so
the port builds them as **pushed screens** in the shell stack —
the port's established pattern for Person/Share/detail. The
screens' content and behavior are the TV faces above; only the
hosting differs.

`PartyStartPoints` is an in-process map (partyId → startAtSec):
remembered on create (a value ≤ 0 REMOVES the entry), read by
the room (its start action's position; the primary button's
"at <clock>" label reads `points.of(id) ?: meta.startAt` —
the party meta's own start point is the fallback), forgotten
when the room absorbs a non-lobby status, on a successful start,
and on party end. In the port the **shell owns the map**
(MainScene), like the presence session id: the start screen
reports a created point, the room receives `startAtSec` as an
input at push time and reports forget events back.

## Create (`TvPartyStartScreen`)

State machine: seed → choices; no seed → title picker first.

- **Seeds**: `MobilePartySeed`. A seed whose type is in
  `PARTY_TYPES = {movie, episode, youtube}` goes straight to
  the choices. A **show** seed resolves first: fetch the show
  detail, `episodeSeed(detail, seed)` picks the episode (below);
  resolution failure shows **"<title> has no episodes to watch
  yet."** and returns to the picker.
- **Picker** (`TvPartyTitlePicker`): fetches the video catalog.
  `partyCandidates(catalog, query, movieLimit = 120,
  totalLimit = 240, showsAsShows = true)`: movies first (title
  contains the query, case-insensitive, query trimmed), then
  shows **as themselves** (the TV face; the phone face
  substitutes the latest episode). A show candidate's subtitle
  is **"Show"** and it carries the show id. Artwork:
  `/api/video/poster/movie/<id>?w=342` when the title has a
  poster, backdrop `/api/video/backdrop/movie/<id>?w=1280`
  when it has one (show equivalents for shows).
  Header **"What are you watching together?"**; subline is the
  error, or **"Pick a movie or a show. A show starts at the
  episode you'd watch next."**, or **"Results for "<query>""**
  while searching. The search button reads **"Search"** (or
  **"Search again"** with a query) and opens
  `TvPartyTextPrompt` ("Search movies and shows", placeholder
  "Title", done "Search"); **"Show everything"** clears the
  query. A pick tile's subtitle: a movie shows its seed
  subtitle (the year) or **"Movie"**; a show shows **"Show"**. Empty states: **"Loading your
  library…"**, **"Couldn't load your library. Check the server
  and try again."**, **"Nothing matches. Try another search."**,
  **"No movies or shows to watch yet."** Picking a movie goes to
  the choices; picking a show resolves it like a show seed.
- **Choices** (`PartyStartChoices`): a **"Start a watch
  party"** header over the choices column; the title column
  carries the poster, a **"WATCH PARTY"** eyebrow, the title,
  and the subtitle when not contained in the title. While a
  show seed resolves, the whole surface is a waiting state:
  **"Finding the episode to watch…"**. Errors in the choices
  render in `0xFFFCA5A5`. Setting rows:
  - *Watching* → **"Change title"** button (back to the picker).
  - *Name* → a button showing the current name (default: the
    seed title), opening `TvPartyTextPrompt` ("Name the party",
    done "Save"); a blank result falls back to the seed title.
  - *Start from* — **only when `seed.startAtSec != null`**:
    `fromHereLabel(startAt)` = **"Where you left off
    (<clock>)"** vs **"The beginning"**; `fromHere` defaults
    true.
  - *When* → `SCHEDULES = [null, 30, 60, 120]` minutes with
    `whenLabel`: null → **"Now"**; < 60 → **"In N min"**;
    60 → **"In 1 hour"**; whole hours → **"In N hours"**;
    else **"In H h M min"**.
  - *Playback* → `controlLabel`: `"host"` → **"Host
    controls"**, `"everyone"` → **"Anyone controls"**
    (default `"host"`).
  - *Lobby music* → **On**/**Off** (default on).
  - Note line (`createNote`): unscheduled → **"Opens a waiting
    room now. Anyone in the house can join it from Watching
    Now."**; scheduled → **"Everyone who can watch this gets an
    invite."**
  - Primary button (`createLabel`): creating → **"Opening…"**;
    unscheduled → **"Open the lobby"**; scheduled →
    **"Schedule it"**. Plus **"Cancel"**.
  - Back: from the choices after picking → the picker; while
    resolving a picked show → cancel the resolve, back to the
    picker; otherwise dismiss.
- **Create call**: `POST /api/player/parties`. Body is built
  with `buildJsonObject` — only non-null optionals are sent:
  `title` (the trimmed name, blank → seed title), `item_type`,
  `item_id`, `meta` = `ProgressMeta{title: seed.title,
  subtitle, artwork, backdrop}` (only those four meta fields),
  `show_id` when non-null, `scheduled_for` (epoch seconds =
  now + minutes × 60) when a schedule was picked,
  `control_mode`, `lobby_music`, and `start_at` only when
  `startAtSec != null && startAtSec > 0 && fromHere`.
  Response envelope `{party}`. Error → the server's message;
  blank → **"Couldn't open the party. Try again."**;
  DeviceRevoked → **"This device was signed out."**
  On success: `PartyStartPoints.remember(party.id, startAtSec
  when fromHere)`, close the start surface, open the room.

### `episodeSeed` and `startPoint` (WatchPartyText.kt)

- `startPoint(positionSec, finished)` =
  `positionSec` when `!finished && positionSec >= 30.0`, else
  null.
- `episodeSeed(detail, base)`: from the show detail's `nextUp`
  (`nu`): when present, pick the OWNED episode whose id equals
  `nu.episodeId` — seasons sorted with season 0 LAST
  (`seasonNumber == 0 → Int.MAX_VALUE`), episodes owned-only,
  sorted by episode number. Without a next-up (or no match),
  the first owned episode overall. No owned episode → null.
  The seed: type `"episode"`, itemId = the episode id,
  title **"<show title> · S<s> E<e>"**, subtitle **"S<s> E<e>"**
  (+ `" · <episode title>"` when non-blank), showId = show id,
  startAtSec = when `nu` exists, `nu.resume` is true and
  `nu.episodeId` is the picked episode: `startPoint(nu.
  viewOffsetMs / 1000, finished = false)`; else the base
  seed's startAtSec.

## Room (`TvPartyRoomScreen`)

- Poll `GET /api/player/parties/{id}` every **2 s** (envelope
  `{party}`). On open: fetch; when `!isMember && status !=
  "ended"` → `POST /{id}/join {rsvp: status == "scheduled"}`
  (join body: `ready` only when non-null, `rsvp` always), then
  refetch. A fetch error with no party yet → the **"gone"**
  state (**"This party has ended"** + a **Close** button);
  DeviceRevoked → gone too.
- Status transition lobby → playing (while not busy) launches
  the video automatically. `launchVideo` = `partyPlayable`:
  type/id from the party, title = party title, subtitle
  **"Watch Party · <host name or "Host">"**, artwork =
  resolved `meta.backdrop ?: meta.artwork` (falling back to
  the item's own artwork, backdrop preferred), stream URL,
  `resumePositionMs = livePosition × 1000` clamped ≥ 0,
  `partyId` set — then the room dismisses. The Roku port hands
  the same shape through `playRequest` with
  `startIntent: "watch"` and `partyId` (the player already
  treats party items as play-as-given).
- **Layout**: eyebrow by status — scheduled → **"SCHEDULED
  WATCH PARTY"**; playing → **"● LIVE WATCH PARTY"**; paused →
  **"WATCH PARTY · PAUSED"**; otherwise **"WATCH PARTY ·
  WAITING ROOM"**. Title; subline = `meta.subtitle` (when not
  blank / not contained in the title) + hosted-by (**"Hosted
  by you"** / **"Hosted by <name>"** / **"Hosted by
  someone"**) joined with `" · "`.
- **State card**: `roomHeadline` — scheduled → the countdown
  to `scheduledFor`; playing → **"Playing now at
  <clock(livePosition)>"**; paused → **"<breakName> is on a
  break"** or **"Paused at <clock>"**; ended → **"This party
  has ended"**; lobby → memberCount ≤ 1 → **"Waiting for
  others to join"**, readyCount ≥ memberCount →
  **"Everyone's ready"**, else **"<r> of <m> ready"**.
  `roomHint` — lobby + canStart + ≤ 1 member → **"Start now,
  or wait for people to join from Watching Now."**; lobby +
  canStart → **"Start whenever you like. Everyone here jumps
  in together."**; lobby + !canStart → **"It starts when the
  host does, or once most of the room is ready."**; paused →
  **"Anyone can pause. Resuming counts everyone down from
  5."**; otherwise none. Lobby-music line when a lobby track
  exists in the lobby: **"♪ Lobby music: <title>"**
  (+ `" · <artist>"`). A transient note line (`say()`),
  shown 3.5 s.
- **Primary action** (`WatchPartyText.primary`): on my break →
  `BACK_FROM_BREAK`; live → `JOIN`; scheduled && canStart →
  `WAIT_SCHEDULED`; lobby && canStart → `START`; lobby &&
  !meReady → `READY`; lobby → `UNREADY`; else `CLOSE`.
  Labels (`primaryLabel`): START → **"Start for everyone at
  <clock(startAt)>"** when a start point exists, else **"Start
  for everyone"**; WAIT_SCHEDULED → the countdown text;
  READY → **"I'm ready"**; UNREADY → **"Not ready yet"**;
  JOIN → **"Join at <clock(livePosition)>"**;
  BACK_FROM_BREAK → **"I'm back, resume"**; CLOSE →
  **"Close"**.
  `canStart = isHost || canControl || (memberCount > 1 &&
  majority)` where `majority = majorityReady || (memberCount
  > 0 && readyCount * 2 > memberCount)`.
  START press: `startAsksFirst(isHost, status, wasScheduled =
  scheduledFor != null)` = `!isHost || status == "scheduled"
  || wasScheduled` → a confirm sheet first (**"Start it for
  everyone now?"**; scheduled body: **"It's set for later
  (<countdown, lowercased>). Everyone in the room goes in
  now."**; otherwise **"Everyone in the room goes into the
  video together."**; confirm **"Start"**), else start
  directly. Start = `POST /{id}/state {action: "start",
  position: PartyStartPoints.of(id) when non-null}` → on
  success forget the point and `launchVideo` with the returned
  party; on error `say(message)`.
  READY/UNREADY press = `POST /{id}/join {ready: !me.ready}`
  + refresh. JOIN = `launchVideo`. BACK_FROM_BREAK =
  `POST /{id}/state {action: "resume"}` → success launches,
  error says. WAIT_SCHEDULED press =
  `say("The room opens 15 minutes before. Start now is beside
  this one.")`, and a separate **"Start now"** button sits
  beside the primary when the primary is WAIT_SCHEDULED (it
  opens the same confirm). A non-host who canStart also gets a
  ready toggle beside the primary (the host's ready is the
  toggle; a guest's ready IS the primary).
- **Second row**: when live, a pause/resume button via
  `pauseButton(status, breakName, onMyBreak, isHost,
  canControl)`: playing → (**"Pause for everyone"**, enabled);
  onMyBreak → ("I'm back, resume", enabled) — but that case is
  the primary, so the second-row button hides; host/canControl
  → (**"Resume for everyone"**, enabled); a break is active →
  (**"Waiting for <breakName>"**, disabled); else (**"The host
  resumes"**, disabled). The action posts
  `{action: "pause" | "resume"}`; a resume success launches
  the video, a pause success absorbs the returned party.
  Break button (`breakLabel`): break active → **"Break in
  progress"**; cooldown > 0 → **"Break again in
  <ceil(cooldown/60)> min"**; else **"Take a 5-min break"**;
  enabled when `cooldown <= 0 && !breakActive`. Taking a break
  = `POST /state {action: "pee_break"}` → absorb, then
  `POST /chat {kind: "reaction", body: "🚽💨"}`.
- **Lobby music row** (lobby + a lobby track): a mute toggle
  (**"Mute lobby music"** / **"Play lobby music"**) and, when
  `isHost || controlMode == "everyone"`, a **"Shuffle lobby
  music"** button (`POST /state {shuffle_lobby_music: true}`
  + refresh). The **"Say something"** button sits in the
  primary row at all times, beside the primary action.
- **Reactions**: `REACTIONS` = 🍿 Popcorn, 🔥 Fire, 😂 Haha,
  😮 Wow, 👏 Clap, ❤️ Love — two rows of three buttons,
  disabled while cooling. `ReactionLimiter`: max 5 per 4 s
  window, then a 2.8 s cooldown; hitting the limit says
  **"Easy! Reactions are back in a few seconds."** A
  successful react shows a local bubble and posts
  `POST /chat {kind: "reaction", body: <emoji>}`, marking the
  returned message id seen. Incoming: `absorb()` adds bubbles
  for unseen messages whose kind is `"reaction"`, OR kind is
  not `"system"` and the body starts with `"🚽"` — never for
  system notes. Bubbles float up the screen sides for ~3 s
  (cap 14 live).
- **Chat side panel**: **"Who's here · <memberCount>"**
  (+ `" · <readyCount> ready"` in the lobby); the first 6
  members: `memberName` (blank name → **"Someone"**; you →
  **"<name> (you)"**) and `memberState(ready, status, isHost,
  onBreak)`: onBreak → **"On a break"**; `status == "rsvp" &&
  !ready` → **"Coming"**; ready → **"Ready"**; else **"Not
  ready yet"**; hosts get the **"Host · "** prefix. More than
  6 → **"and <n> more"**. Chat shows the last 5 messages with
  kind ≠ `"reaction"`; empty → **"Nothing yet. Say hi with Say
  something."** **"Say something"** opens `TvPartyTextPrompt`
  ("Say something to the room", placeholder "Message", done
  "Send") → `POST /chat {kind: "chat", body}` when non-blank +
  refresh.
- **Leave / End row**: members get **"Leave the party"**
  (`POST /{id}/leave {}` → detach + dismiss). Hosts get
  **"End for everyone"** → confirm sheet (**"End the party for
  everyone?"** / **"Everyone in the room stops watching
  together. Their own place in it is kept."** / **"End it"**)
  → `DELETE /api/player/parties/{id}`, forget the start point,
  dismiss.
- **Focus** (`WatchPartyText.refocusMain`): focus lands on the
  primary button on open; on a primary change, refocus only
  when it is the first landing, the main button held focus, or
  my own press happened within 3 s — the room never yanks a
  guest's focus onto Start.

## DTO (`WatchParty`, PlayerModels.kt:1563)

`id: String` (required), `host_profile_id: Int = 0`,
`host_profile: SocialProfileRef?`, `is_host`, `is_member`,
`can_control`, `majority_ready` (booleans, false),
`title: String = "Watch Party"`, `item_type: String =
"movie"`, `item_id: String = ""`, `meta: ProgressMeta?`,
`pee_break: {profile_id, profile, started_at, ends_at}?`,
`resume_at: Double?`, `pee_cooldown_remaining: Int = 0`,
`show_id: Int?`, `status: String = "lobby"`,
`scheduled_for: Double?`, `control_mode: String = "host"`,
`position: Double = 0`, `live_position: Double = 0`,
`server_now: Double = 0`,
`lobby_track: {track_id, title = "Lobby Music", artist = "",
album_id: Int?, artwork, duration_ms: Long?, live_position}?`,
`members: [{profile_id: Int, profile, status = "joined",
ready, is_host, you}]`, `member_count: Int = 0`,
`ready_count: Int = 0`,
`messages: [{id: Int = 0, profile_id: Int = 0, profile,
kind = "chat", body = "", created_at: Double = 0, you}]`.

The Watching Now list uses a lighter strict parse
(`utParseParty`, utilitylogic.brs) that lacks members,
messages, can_control, majority_ready, control_mode and the
pee-break fields; the room needs the full shape, so
`source/player/partylogic.brs` carries `wpParseParty` with the
codebase's strict whole-decode convention.

## Endpoints

| call | endpoint |
|---|---|
| list | `GET /api/player/parties` |
| one | `GET /api/player/parties/{id}` |
| create | `POST /api/player/parties` |
| join / ready | `POST /api/player/parties/{id}/join` |
| leave | `POST /api/player/parties/{id}/leave` body `{}` |
| state | `POST /api/player/parties/{id}/state` |
| chat | `POST /api/player/parties/{id}/chat` → `{message}` |
| end | `DELETE /api/player/parties/{id}` |

Party ids are URL-encoded (`encodeSeg`).

## Roku port notes / divergences

- **Lobby music playback**: Android plays the lobby track
  under the room through the shared playback coordinator. The
  Roku player is a pushed screen, not a background
  coordinator, so the room shows the lobby-music line and the
  mute/shuffle controls but does **not** play audio under the
  room. DIVERGENCE, marked at the site.
- **Reaction bubbles**: Android floats animated emoji bubbles
  up the screen sides. The port shows the latest reaction as a
  transient overlay label for ~3.5 s. DIVERGENCE, marked at
  the site.
- **Leave detach**: Android also calls
  `coordinator.detachWatchParty()` on leave; the port's player
  holds no persistent party attachment beyond the play
  hand-off, so there is nothing extra to detach.
- **Seeding gaps**: Android's Watching Now can seed create
  from a session's context menu ("Start a watch party with
  this") and from a together card ("Finish it as a watch
  party"). The port's Watching Now has no context-menu
  subsystem and its together cards resume in place (existing
  verified behavior). The create screen fully supports seeds
  (the shell passes them through when a navigateRequest
  carries them); only the existing no-seed emit is wired.
- Text entry (party name, picker search, chat) uses the
  MiniKeyboard overlay pattern, like Search.
- Logic: `source/player/partylogic.brs` (`wp*`). Screens:
  `components/screens/PartyStartScreen.brs/.xml`,
  `components/screens/PartyRoomScreen.brs/.xml`.
