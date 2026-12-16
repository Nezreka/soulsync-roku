# SoulSync for Roku (`soulsync-roku`)

Native Roku channel for **SoulSync** — a full **1:1 port of the TV version of the
SoulSync player app** (`soulsync-mobile-app`, itself a 1:1 port of SoulSync
`/player`), paired securely to your home server via **SoulSync Connect**.

Stream **Movies, TV Shows, YouTube, Music, Podcasts, Audiobooks, and Live
Guide** straight from your home SoulSync server with zero cloud media relay.

## What 1:1 means here

Same screens, same features, same pairing flow, same server APIs as the TV
experience of the Android app: left sidebar navigation, focusable hero and
rails, D-pad everything. The implementation is Roku-native
(BrightScript / SceneGraph) — a rewrite in Roku's language, exactly like the
Android app was a rewrite of the web player. The parity checklist lives in
[PARITY.md](PARITY.md); nothing on it gets dropped silently.

## How SoulSync Connect works

1. Your SoulSync server holds an outbound WebSocket to `connect.ssync.net` —
   no port forwarding required for pairing.
2. In SoulSync, open **Settings → Devices → Add a device** to get a one-time
   16-character pairing code. Only its SHA-256 hash (`code_hash`) is
   registered with the relay.
3. Enter the code in this channel. The channel sends `code_hash` + an
   ephemeral X25519 public key (`POST /v1/lookup`); your server replies with
   an RFC 9180 HPKE-sealed envelope holding its LAN/WAN addresses and TLS
   certificate fingerprint. The relay cannot read inside it.
4. Confirm the 12-character fingerprint matches, pick your profile, and the
   channel stores the server address, pinned certificate fingerprint, and
   playback-only device token in Roku's registry.
5. From then on, all browsing, artwork, and streaming go **directly between
   the Roku and your home server** (LAN-first, WAN failover). A
   `connect.ssync.net` outage never interrupts playback.

The shared protocol contract and conformance vectors live in
[`spec/`](spec/), copied from `soulsync-mobile-app` — the Roku Connect
implementation must pass the same vectors the Android one does.

## Repository layout

- `manifest` — channel metadata.
- `source/` — entry point (`main.brs`) and shared BrightScript libraries
  (Connect crypto, API clients, models).
- `components/` — SceneGraph components: `MainScene`, screens, widgets,
  and background tasks (API fetches run in Task nodes).
- `spec/` — SoulSync Connect protocol spec + conformance vectors.
- `PARITY.md` — the 1:1 checklist against the Android TV app.

## Soul City (the screensaver)

The web player's Soul City screensaver, drawn natively. Two ways in: the
app starts it after a quiet while (Settings: Off / 2 / 5 / 10 / 15 min,
5 by default, the Shield's rules), and the Roku itself runs it as its
screensaver when **SoulSync Soul City** is picked in Roku Settings, Theme,
Screensavers (`RunScreenSaver` in `source/screensaver.brs`).

How it's built:

- **The still street is baked from the web's own renderer.**
  `tools/city/bake_world.mjs` bundles the server checkout's `journey.ts`
  with a handful of checked patches (anything that moves on its own is
  left out), freezes its clock and draws one lap of the route (6
  districts, 38880 px) into 36 tiles of 1080 px, in two layers: the bays'
  water (night and day) and the street plane. Every tile is drawn at the
  same frozen moment, so nothing breaks at a tile edge.
- **The cast and the effects are cut and baked by
  `tools/city/pack_city.py`** (Pillow + numpy): vehicles with their
  head and tail lights and road glow, sky traffic, the banner pass, the
  saucer and its cows, the street finds, the express, the castle hill,
  the lighthouse, the liner, the far towers, ridges and cirrus, at 1:1
  and 2/3, plus the city's mood rendered to a wav. The canvas effects a
  Roku can't draw (gradients, radial glows, the sun and moon, lamp
  light, the lighthouse beam, the tractor beam, the hills, stars) are
  pngs in `images/city/`, shipped in the channel.
- **The art is fetched, not packaged.** A Roku package is held to about
  4 MB; the city is 43 MB at 1:1 (22 MB at 2/3). The server serves it
  from `/static/screensaver/roku/` (SoulSync branch `roku-screensaver`),
  already open to a paired device and behind the launch PIN and login.
  The channel ships only the 0.2 MB of effects, so the offline scene
  (no server paired, or unreachable) still has its sky and hills.
  The server builds the pack itself (`scripts/screensaver_pack` in
  SoulSync, the canonical copy of these two tools): CI bakes it, the
  Docker image ships it, and a source install downloads it once from a
  release, checked against its sha256s. While it's on its way the
  server answers 503 and the channel says so and asks again every 30 s.
- **SceneGraph does the moving.** Each depth is a Group sliding at its
  own speed under one Animation (re-keyed from the clock every 120 s):
  cirrus 4/8 px/s, hills 3/7/11, ridges 4/8, towers at 0.56 of the
  street, the street at 36, the two traffic lanes at -130 and +164. A
  tick every half second (`citylogic.brs`, tested in the harness) loads
  the tile ahead (30 s before it shows), drops the tile behind, and
  starts what's about to happen: the express (71 s timetable, clipped at
  its tunnels), the saucer's visit (key frames every quarter second),
  the lighthouse sweep (a looping 12 s animation), sky passes, the
  geese, the banner plane, the street find and its line, flickering
  lamps (one pole in five, a 47 s loop each).
- **Memory.** Measured with `r2d2_bitmaps` on a Streaming Stick 4K
  (texture ceiling 100 MB): the city holds 31 MB at 1:1 downtown, 32 MB
  at the lighthouse bay. Over the app, whose pages stay loaded (62-79 MB
  on the kids' home), it takes the 2/3 art: 14 MB. A 720p Roku always
  takes the 2/3 art.

What's simplified against the web:

| Web | Roku |
|---|---|
| windows light and dim one by one, silhouettes cross them | frozen at one moment of the bake |
| water ripples and reflections shimmer | frozen in the bake; boats sit still |
| the sun's or moon's reflection on the bays | not drawn |
| lamp light | baked cone + halo per lamp kind; flicker kept |
| bridge bulbs dim by day | always at night strength |
| traffic wobbles 14 px in its lane; lamp light spills on passing cars | steady speed; no spill |
| walkers downtown, the trotting pony, the watermill turning, kites, lanterns, fireworks, the blue streak, fireflies, chimney smoke | not drawn (the watermill and the strollers between districts are frozen in the bake) |
| the lighthouse beam's pool on the water and the sea serpent | beam sweep only |
| the liner's bob and hull reflection | still liner |
| the express's smoke, rods and coach glows; shading as it enters the bore | engine, coaches, headlamp; cut at the bores |
| sky traffic: the dragon's beating wings, the jet's trail and strobe, the satellite's glint | the sprites, moving and turning on the web's paths |
| geese flap in a V | a V of still geese |
| weather (rain, snow, wind), the weather sign, holiday dressing | not drawn |
| Continue Watching backdrops on the downtown billboard | not drawn (the marquee shows what's playing) |
| a fresh seed each time it opens (a new skyline roll) | the bake's seed; every lap is lap one |
| the mood's score motifs | the chord pad only |

## Status

Scaffold, Dec 10, 2026. Pairing, Home, and playback are the first build
milestones; see PARITY.md for the full order.
