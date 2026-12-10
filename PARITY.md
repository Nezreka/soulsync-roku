# Parity checklist — Roku vs the Android TV app

Source of truth: `soulsync-mobile-app` (Android, Kotlin/Compose), TV
experience only (Leanback / D-pad / sidebar layout). Every item ships, or
gets an explicit call from Boulder — nothing is cut silently.

**Design parity is part of parity** (Boulder, Dec 10, 2026): same design
tokens, same layout, same words, same focus behavior, verified with
side-by-side screenshots per screen. Full rules in
[docs/design-parity.md](docs/design-parity.md).

**Every page gets its own study before it is built** (Boulder, Dec 10,
2026): for each screen, a `docs/pages/<screen>.md` written from the
Android code first — how the page actually works, where its state lives
(server / profile / device), which endpoints it calls and when, focus
and navigation behavior, empty/error/edge states, and anything global it
must honor (see docs/how-it-works.md). No screen is built from the
inventory alone, and no behavior is guessed: what the study cannot
establish from code gets flagged as unknown.

**Home layout device key — settled Dec 10, 2026 from the server contract**
(core/player/home_layout.py): a layout is per profile, per screen, where
a screen is a device id the client makes once and keeps (8–64 chars of
[A-Za-z0-9_-]); "*" is the profile's shared layout, used when the user
turns on "Sync this Home order with Web & TV". Android fetch/save uses
the fixed string "android-phone" (its reset default "phone" is actually
rejected by the server's id rule — an Android-side quirk, not a model to
copy). Roku generates its own persistent screen id (e.g. "roku-" plus a
kept random suffix, stored with the pairing record) and uses it for
fetch, save, and reset. Roku is never labeled a phone.

## Pairing (SoulSync Connect)

- [ ] Pairing code entry (16-character code, on-screen keyboard)
- [ ] `code_hash` = SHA-256 of the code, `POST /v1/lookup` to the rendezvous
- [ ] HPKE open (RFC 9180 Base, X25519 + HKDF-SHA256 + ChaCha20-Poly1305)
      passing `spec/conformance-vectors.json`
- [ ] Ed25519 signature verify on the inner envelope; lookup_id recompute
      and constant-time compare; code_hash compare
- [ ] 12-character fingerprint verify screen
- [ ] Profile picker after direct connection
- [ ] Paired server stored in registry (addresses, cert fingerprint,
      playback-only device token); LAN-first candidate racing, WAN failover
- [ ] Certificate pinning on all direct server calls

## Shell

- [ ] Left sidebar navigation (TV layout), focusable, glass/ink theme
- [ ] D-pad spatial focus everywhere; no dead focus traps
- [ ] Settings screen (paired server, profile, sign out / unpair)

## Home

- [ ] Hero carousel
- [ ] Rails (Continue Watching, Recently Added, and the shared layout)
- [ ] Top 10 ranked badges
- [ ] Home editor: show/hide + reorder rails, synced with web /player layout

## Movies & TV

- [ ] Library browse (Movies, TV Shows)
- [ ] Detail screen: seasons & episodes, extras, notes
- [ ] Person detail (cast & crew)
- [ ] Watchlist add/remove
- [ ] Watching Now
- [ ] Video playback: HLS + direct, seek, resume, progress sync to server

## Music

- [ ] Artists, Albums, Tracks, Playlists browse
- [ ] Discover mixes
- [ ] Audio Now Playing: queue, synced lyrics, playback speed

## YouTube, Podcasts, Audiobooks

- [ ] Library browse for all three
- [ ] Episode / chapter playback, resume progress
- [ ] Watchlist management

## Live Guide

- [ ] Channel lineup + now-playing schedule (same schedule math as desktop:
      FNV-1a / mulberry32 parity where the Android TV app mirrors it)
- [ ] Favorites
      (No Reminders item: they do not exist in the Android app — Boulder
      confirmed Dec 10, 2026. Removed from scope.)

## More

- [ ] Calendar screen
- [ ] Watch Party / Watching screen
- [ ] Search

## Known platform questions (investigate, do not cut)

- [ ] Offline downloads — Android TV app has them; Roku registry/storage
      limits may not allow a real equivalent. Verdict owed to Boulder.
- [ ] Casting *from* the app (Android CastManager) — Roku has no equivalent
      sender role. Verdict owed to Boulder.
- [ ] Downloads/Admin screens in the Android app — the paired device token
      is playback-only by design; check what the TV app actually exposes
      before porting anything here.
