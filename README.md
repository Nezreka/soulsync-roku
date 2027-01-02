# SoulSync for Roku (`soulsync-roku`)

Native Roku channel for **SoulSync**: a full **1:1 port of the TV version of the
SoulSync player app** (`soulsync-mobile-app`, itself a 1:1 port of SoulSync
`/player`), paired securely to your home server via **SoulSync Connect**.

Stream **Movies, TV Shows, YouTube, Music, Podcasts, Audiobooks, and Live
Guide** straight from your home SoulSync server with zero cloud media relay.
The newest version is on the
[Releases](https://github.com/Nezreka/soulsync-roku/releases/latest) page.

## Install

The channel isn't in the Roku Channel Store. It's sideloaded:

1. Turn on developer mode on the Roku: on the remote press **Home** three
   times, **Up** twice, then **Right, Left, Right, Left, Right**. Accept the
   agreement, set a web server password of your own and let the Roku
   restart. It shows its address on screen.
2. Download `SoulSync-roku-<version>.zip` from
   [Releases](https://github.com/Nezreka/soulsync-roku/releases/latest).
   Don't unzip it.
3. Open the Roku's address in a browser on the same network, sign in as
   `rokudev` with the password you set, upload the zip and press
   **Install**. To update, upload the new zip the same way.
4. In SoulSync, open **Settings → Devices → Add a device** and type the
   pairing code into the channel.

Needs a SoulSync server on 3.7.0 or newer (3.7.4 for the server-built
guide, hero previews, card art and the native Soul City pack, 3.7.5 for the
volume, radio and Sonic Adventure). A Roku holds
one sideloaded channel at a time.

## What's in it

- **Pairing** with the one-time code, the server found on your home
  network first and through the relay otherwise, the fingerprint confirmed
  once, then a profile picked.
- **Home** with your rows from the server's per-profile layout (arranged on
  the Roku, in a browser or in the Android app), each library's own rows
  and a Home editor. The options key on a Continue Watching card takes it
  off or marks it watched. Cards show the picture made for their shape: the
  episode's own still on a wide row, never the season poster.
- **Hero previews**: rest on a title and a muted clip plays: the 30 seconds
  before where you stopped, **Previously** (the end of the last episode),
  or the trailer. YouTube videos too, and a Continue Watching title the
  Roku can't play as it is gets a small converted clip from the server.
- **Movies, TV, per-library pages, YouTube, Podcasts, Audiobooks and
  Music**, detail pages, people pages, collections, video playlists, and
  pages for titles you don't have yet, with a request button.
- **Live Guide**, Calendar, Watchlist, Watching Now, Notifications and
  Your Ratings. The guide comes ready scheduled from a 3.7.4 server, the
  same as the web guide to the minute, instead of being built on the Roku.
- **Watch parties**, send to, reactions, and watching someone's live game
  from Watching Now (a Roku watches games, it doesn't play them).
- **Social**, once the server is connected to MetaSync: your friends and
  what they're playing, their pages in the look they picked, friend
  requests, a blend of both your tastes, and the public playlist catalog to
  mirror, copy or follow playlists from, by a link too. Write with your
  friends (only the two of you can read it), and make, change or delete
  your own page. A picture for it is picked on your phone or in the web
  player.
- **Music by genre, mood, label and folder**: every genre and mood your
  library has enough songs of, each with a page of its albums and artists and
  a shuffle over all of it. A label's page opens from an album's **More**, and
  **Folders** shows your music the way its files lie on the disk.
- **Downloads**: manage your other devices' downloads and send things to a
  phone.
- **Watched or unwatched** at every level, and either way it starts from
  the beginning next time.
- **Playback** plays a file directly when the Roku can, and otherwise
  through the server's converter as HLS. A server from before the
  converter's HLS mode gets the Chromecast HLS route instead. HEVC, AV1 and
  VP9 play as they are when the Roku has a decoder for them.
- **Volume** from 0 to 150% in **Audio** while something plays, its own for
  video and for music. At 100% the sound is the original; at any other the
  server makes just the sound at that volume. Live TV from a tuner and
  podcasts can be muted.
- **Even sound** and **Clear voices**, under the volume and in Settings, for
  films that are too quiet and then too loud: loud scenes come down and quiet
  ones up (**On**, or **Night** for when people sleep), and speech is lifted
  over music and effects. Off until you pick them. The server makes the sound,
  so it comes without Dolby Atmos then, and live TV from a tuner stays as it
  is. **Level video loudness** plays films as loud as each other.
- **Your language**: a film or show starts in the audio language you set,
  with subtitles when it isn't spoken in yours. A track you pick yourself is
  kept for the whole show, on every device.
- **Skins** for Now Playing, the web player's and the app's own: records,
  cassettes, tape reels, needles, a radio, a disc, a snow globe and more, in
  the cover's colours, plus the ones people on the server share (More >
  Skin).
- **Soul City**, natively, in the app and as the Roku's own screensaver
  (below).

## What 1:1 means here

Same screens, same features, same pairing flow, same server APIs as the TV
experience of the Android app: left sidebar navigation, focusable hero and
rails, D-pad everything. The implementation is Roku-native
(BrightScript / SceneGraph): a rewrite in Roku's language, exactly like the
Android app was a rewrite of the web player. The parity checklist lives in
[PARITY.md](PARITY.md); nothing on it gets dropped silently.

## How SoulSync Connect works

1. Your SoulSync server holds an outbound WebSocket to `connect.ssync.net`,
   so no port forwarding is required for pairing.
2. In SoulSync, open **Settings → Devices → Add a device** to get a one-time
   16-character pairing code. Only its SHA-256 hash (`code_hash`) is
   registered with the relay.
3. Enter the code in this channel (it asks your home network first). The channel sends `code_hash` + an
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
[`spec/`](spec/), copied from `soulsync-mobile-app`: the Roku Connect
implementation must pass the same vectors the Android one does.

## Repository layout

- `manifest`: channel metadata.
- `source/`: entry point (`main.brs`) and shared BrightScript libraries
  (Connect crypto, API clients, models).
- `components/`: SceneGraph components: `MainScene`, screens, widgets,
  and background tasks (API fetches run in Task nodes).
- `spec/`: SoulSync Connect protocol spec + conformance vectors.
- `PARITY.md`: the 1:1 checklist against the Android TV app.
- `tests/` and `tools/harness/`: BrightScript tests run off the device
  (`tools/harness/run.sh`).
- `tools/city/`: the Soul City bake and pack tools.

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
  from `/static/screensaver/roku/`, already open to a paired device and behind the launch PIN and login.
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

What's simplified against the web. Since 0.3.0 the native scene also
draws your weather (rain, snow, wind), the holiday districts (Halloween, Thanksgiving,
Christmas, fireworks for the Fourth of July, two weeks around each day), walkers and
birds that follow the camera, light masks, water ripples, chimney and
ship smoke, the sea serpent and the theater marquee with what's playing.
Still simpler on a Roku:

| Web | Roku |
|---|---|
| the sun's or moon's reflection on the bays | not drawn |
| Continue Watching backdrops on the downtown billboard | not drawn (the marquee shows what's playing) |
| a fresh seed each time it opens (a new skyline roll) | the pack's seed |
| the mood's score motifs | the baked mood audio |

## Status

0.3.2. Pairing, Home, every TV destination, playback, the guide and Soul
City are in; [PARITY.md](PARITY.md) tracks what's left against the Android
TV app.
