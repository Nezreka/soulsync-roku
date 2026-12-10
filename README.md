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

## Status

Scaffold, Dec 10, 2026. Pairing, Home, and playback are the first build
milestones; see PARITY.md for the full order.
