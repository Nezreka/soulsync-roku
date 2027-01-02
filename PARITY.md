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

**Port the code, not the doc** (Boulder, Dec 10, 2026): the studies are
orientation only. Each Roku component is a direct translation of its
named Android source files at current main, function by function; every
Roku file header names the Android file(s) it translates and the base
commit. Where the study and the code disagree, the code wins. Where
BrightScript cannot do what the Kotlin does, the divergence is marked
with a comment at the exact site. Before any port work starts, the
Android checkout's HEAD is verified against the GitHub API head (the
Dec 10 stale-alpha lesson).

**Home layout device key — settled Dec 10, 2026 from the server contract**
(core/player/home_layout.py): a layout is per profile, per screen, where
a screen is a device id the client makes once and keeps (8–64 chars of
[A-Za-z0-9_-]); "*" is the profile's shared layout, used when a screen
has no layout of its own. Roku generates its own persistent screen id
("roku-" plus a kept random suffix, stored with the pairing record) and
uses it for fetch, save, and reset. Roku is never labeled a phone.
**Corrected Dec 10, 2026:** the current Android app does exactly this
too — per-install ids ("android-tv-" / "android-phone-" + 12 hex chars,
commit `fe9e07c`, with a one-time migration off the legacy
`"android-phone"` key); the alpha's fixed-string behavior this note was
written against no longer exists, and a no-device reset is *not*
rejected — it resets the whole profile. Full mechanism in
`docs/how-it-works.md` §3.2.

## Pairing (SoulSync Connect)

- [x] Pairing code entry (16-character code, on-screen keyboard)
- [x] `code_hash` = SHA-256 of the code, `POST /v1/lookup` to the rendezvous
- [x] HPKE open (RFC 9180 Base, X25519 + HKDF-SHA256 + ChaCha20-Poly1305)
      passing `spec/conformance-vectors.json`
- [x] Ed25519 signature verify on the inner envelope; lookup_id recompute
      and constant-time compare; code_hash compare
- [x] 12-character fingerprint verify screen
- [x] Profile picker after direct connection
- [x] Paired server stored in registry (addresses, cert fingerprint,
      playback-only device token); LAN-first candidate probing, WAN
      failover, away ordering (direct, tailnet, tunnel) as on Android
- [x] Local-network pairing: subnet hello scan + local lookup tried
      first, relay fallback; the code is redeemed exactly once, on the
      probed winner, whichever path found the server
- [x] Pairing links (`soulsync://pair?d=…`) parsed and honored; on Roku
      they arrive as launch arguments (no camera), same code path after
      delivery
- [x] PairingMessages error copy at Android's failure points
- [ ] Certificate pinning on all direct server calls — NOT POSSIBLE as
      on Android: roUrlTransfer offers CA-bundle + peer/host verification
      only, no leaf pinning; the gap is documented in AdmitTask/ApiTask

## Shell

- [ ] Left sidebar navigation (TV layout), focusable, glass/ink theme —
      destinations, order, and exact labels from the current app
      ("Live Guide", "Your ratings", "Watching now", "Video playlists",
      "Player Settings", "Users & Downloads")
- [ ] Sidebar per-profile order/hidden state — WATCH/LISTEN sections are
      arranged from the profile's `sidebar_order` / `sidebar_hidden`
      layered over the server-wide `ServerPrefs` defaults
      (how-it-works §2.3), not a fixed list
- [ ] Sidebar customization (reorder / hide destinations, from Player
      Settings)
- [ ] D-pad spatial focus everywhere; no dead focus traps
- [x] Player Settings screen (paired server, profile, sign out / unpair) —
      all six sections incl. the accent + canvas theme pickers
      (how-it-works §2.4) — Dec 10, 2026: SettingsScreen (TV
      rail + six categories; the full PlayerSettings parse and
      whole-object save in settingslogic.brs; device prefs in
      deviceprefs.brs — registry-backed, surviving unpair like
      Android's separate prefs files; commercials editing,
      the issue queue, notification prefs with changes-only
      saves, and the social card all wired). Studies:
      docs/pages/player-settings.md. The Equalizer row opens
      the equalizer sheet as of the player milestone (below);
      Music quality (original, 320, 256 or 128 kbps) shows when
      the server makes smaller copies;
      the EQ still has no audible effect on Roku (no DSP).
- [x] Notifications (bell in the Home HUD + sidebar footer, unread badge)
      — badge shipped with the sidebar; the full feed screen
      shipped Dec 10, 2026 with the utility pages (UtilityScreen
      mode "notifications": New/Earlier sections, mark read,
      remove, NotificationRoutes tap-through)
- [x] Downloads (sidebar footer) / Users & Downloads (admin variant)
      — Dec 10, 2026: DownloadsScreen. The TV face is the
      remote-device manager (TvDeviceDownloads): the profile's
      phones/tablets with their grouped downloads, smart
      rules, waiting wishes and remove/cancel wishes, plus
      the Send-to-a-phone sheet (DownloadSheet send mode) as
      a modal; the admin mode is AdminUsersScreen with its
      My Downloads tab. Data layer: downloadlogic.brs.
      Study: docs/pages/downloads.md. (Dec 10, 2026 hostile-
      review fix pass: as first built, the My Downloads tab
      routed OUT of the admin builder — the tab chips
      vanished on it and the tab was not returnable from.
      Both tabs now render inside the admin builder, as
      Android's AdminUsersScreen hosts DownloadsScreen
      under its own tab row. The same pass rebuilt the
      plan parse on the real OfflinePlan schema, the sheet
      flow, and the device-card text to the Android code.)
- [x] Profile sheet + "Who's watching?" launch gate — Dec 10,
      2026: the sheet is a MainScene overlay (hero, switch
      list with inline PIN pad / password overlay, Customize
      Home, Player Settings); the gate stands in for the
      shell until a pick/skip, with WhoIsWatching's retry
      and never-lock-out rules. Data layer: profilelogic.brs.
      Study: docs/pages/profiles.md. DIVERGENCE (marked):
      the password step uses Roku's MiniKeyboard overlay
      instead of an inline field, the SHEET's PIN step uses
      the on-screen pad where Android uses that same inline
      masked field (the gate's pad is Android's own), and
      the gate has no backdrop crossfade (no second backdrop
      source). (Dec 10, 2026 hostile-review fix pass: as
      first built, a profile switch reset the shell but
      left Home showing the previous profile's content;
      applyProfile now calls HomeScreen.reloadHome() on an
      id change, matching applyProfile's cache-forget +
      profileEpoch + Home clearToRoot.)

## Home

- [ ] Spotlight stage (focused-card backdrop + ambient color + metadata;
      **no billboard, no rotation, no hero video** — TV Home is
      `TvSpotlightHome`, see docs/pages/home.md)
- [ ] Shelves per the server layout (Continue Watching, Recently Added,
      per-library rows, collections, live guide, watchlist, …) with the
      TV shelf set and limits from docs/pages/home.md §3
- [ ] Sent to You row (pinned first) + Reviewed on Server row (pinned last)
- [ ] TV focus model: white ring + scale, focus memory / anchor restore
- [ ] Home editor: right-anchored dialog from the profile sheet —
      show/hide + reorder rows, catalog-limited style chips, shared
      toggle, save/reset per how-it-works §3.2
- [ ] Per-page layouts (Movies / TV / Music / YouTube pages get the same
      editor + `/api/player/page-layout/{page}` contract, how-it-works
      §3.5)

## Movies & TV

- [x] Library browse (Movies, TV Shows) — Dec 10, 2026: LibraryScreen
      (one component, TvCinemaBrowseScaffold translation) with all
      four modes (Discover shelves, SmartFilters grid, Collections,
      Genres); screenshot verification on a real Roku still owed
- [x] Per-library pages (each movie/show library is its own page) +
      Home Videos library pages — same component, libraryId-scoped
      page set (the sidebar routes library:<id> here)
- [x] Detail screen: seasons & episodes, extras, notes — Dec 10,
      2026: DetailScreen (movie + show + the season view), minus
      the marked out-of-scope sections (reviews, extras, similar —
      other subsystems) and the episode request button (video
      requests); screenshot verification still owed
- [ ] EpisodeDetail as its own page (not just a detail-screen section)
      — note: EpisodeDetail navigation lands on the show's
      DetailScreen with the episode highlighted (the Android TV
      destination resolves the same way in the shell)
- [ ] Person detail (cast & crew) — cast cards emit the
      PersonDetail navigation; the shell stub-routes it for now
- [x] Collections: shelves on Home + the collection detail page
      — Dec 10, 2026: CollectionScreen (the member grid
      resolved against the catalog, the film/show count
      pill, member taps to the owned detail). Study:
      docs/pages/collection-detail.md
- [x] UnownedTitle + Request (titles the server doesn't own, with the
      request flow) — Dec 10, 2026: UnownedScreen (hero,
      the TitleRequester labels/words, seasons + episode
      requests, cast + More Like This rails, the owned
      redirect replacing the screen). The trailer action
      is not built (no trailer playback in the port).
      Study: docs/pages/unowned-title.md
- [ ] Reviews/ratings on detail pages
- [ ] Watchlist add/remove
- [x] Watching Now — Dec 10, 2026: UtilityScreen mode
      "watching" (Playing now / Watch parties / Finish
      together, 8s poll, join + resume hand-offs; the party
      room and party create surfaces landed with tail
      milestone 2, below)
- [x] Video playlists — Dec 10, 2026: VideoPlaylistsScreen
      (the sidebar base: list + create + detail with play
      all / shuffle / per-item remove, playback through
      the player queue contract). The AddToVideoPlaylist
      sheet is not ported (the detail pages have no More
      menu). Study: docs/pages/video-playlists.md
- [x] Video playback: HLS + direct, seek, resume, progress sync to server
      — Dec 10, 2026: the player milestone. PlayerScreen (one
      Video node for both faces, as Android's one coordinator)
      + source/player/playerlogic.brs: the full start-plan
      rules (ask/resume/chip/holds), playable + token
      stream_url resolution with the one-retry rule, up-next
      card + still-watching, previous rules, presence (8s)
      and progress saves (30s + pause + close, 92% credits),
      live TV heartbeat/leave, the audio face (15s saves,
      95%, shuffle/repeat, sleep timer, the EQ panel).
      Studies: docs/pages/player.md + docs/pages/audio-player.md.
      Not carried (documented in the studies): transcoded
      playback (header-only addresses), playback speed,
      server subtitle/audio-sync machinery, PiP/minimize,
      cast, downloads, skip markers, rate prompts, synced
      lyrics / visualizer / crossfade, in-player guide
      surfing, watch-party state sync, the sleep fade, and
      any audible EQ effect. On-device verification (track
      lists, seek behavior, timings) still owed.
- [x] Volume, 0 to 150 % (Dec 24, 2026): the first row of the Audio
      window, for video and music apart, kept on this Roku. A Roku
      channel can only mute, so any volume but 0 and 100 is made by
      the server (`gain` on the converter's address,
      source/player/volumelogic.brs): the picture is passed on as it
      is, a change takes about 3 s in a film and under 1 s in a
      song. 0 mutes at once and is forgotten when the player closes.
      A server that doesn't offer it, a tuner's channel and a
      podcast: OK mutes, nothing else
- [x] Even sound and Clear voices (Jan 1, 2027): two rows under the
      volume and in Settings, kept on this Roku. Made by the server
      like the volume is (`even`, `voices` and `level` on the same
      address). Level video loudness is the profile's switch, and
      alone it leaves a receiver its Dolby. Not for a tuner's
      channel, which the app and the web player can do. Seen on a
      stick in the demo, not heard yet
- [x] Which copy plays (Dec 24, 2026): languages, subtitles, chapters
      and the marked version are those of the file that plays, also
      when the server picked another copy than the page lists, and a
      copy in another library starts as the item it is there
- [x] The profile's languages (Dec 27, 2026): the audio track and
      subtitles a film or show starts with are the server's pick, a
      hand's pick is kept for the show, and Settings has the three
      choices. Not tried on a device yet
- [x] Holding left or right winds faster, the Play key works over an
      open window, and playing on after a pause goes on where it was

## Music

- [x] Artists, Albums, Tracks, Playlists browse — Dec 10, 2026:
      MusicScreen (one component for the Music page and the
      Playlists destination, as on Android) with all five tabs
      (For You with its page-layout rows + enrichment rails,
      Artists, Albums, Tracks, Playlists hub), the MusicSorts
      cycles, paging, and the liked-tracks hearts; screenshot
      verification on a real Roku still owed
- [x] Artist + album detail — Dec 10, 2026: MusicDetailScreen
      (Cinema pages: discography, top tracks, your-plays card,
      tracklist with disc grouping, audio badge, missing-track
      requests, Fans Also Like / album-more rails)
- [x] Playlist + discover playlist detail — Dec 10, 2026:
      MusicDetailScreen (Play / Shuffle, MISSING rows, the
      nothing-to-download notes; the queue buttons wait on the
      playback coordinator, as does playback itself)
- [x] Genres, moods, labels and folders (Dec 30, 2026): two more tabs on the
      Music page and a page of its own for one genre, mood or label
      (components/screens/MusicShelf.brs, in MusicScreen's component; the
      app's GenresTab, ShelfScreen and FolderScreen). An album's and an
      artist's More menu leads to their genres and the label. Folders walk
      in one page, Back goes a folder up. Seen in the demo on a Roku.
- [x] Discover mixes — the discover playlists ride the Music
      page's For You rail and the Playlists hub (above)
- [x] Radio from anything (Dec 22, 2026): Start radio on a song, an
      album, an artist or a playlist, in the row's ... menu (the
      third stop on a song's row, or the options key on any song or
      card), as a button on the album, artist and playlist pages, and
      in Now Playing's More. It never ends: two songs from the end
      the player asks for the next ones (source/player/radiologic.brs,
      components/widgets/MusicSheet). A server without a radio from
      a set starts one from one of its songs.
- [x] A DJ that picks what plays next (Jan 1, 2027): first in Now
      Playing's More. Bridge, Sound-alikes, Two in a row, Same mood,
      Same artist, Same years or Surprise me, as the server lists
      them, switched while the music plays. Its songs carry headphones
      in the queue, one you move or bring back is yours, Pick other
      songs changes what's waiting (source/player/djlogic.brs). It
      shows only on a server with GET /api/player/music/dj, and not
      at a friend's. Seen on a stick in the demo
- [x] Sonic adventure from any song (Dec 22, 2026): in a song's menu
      and in Now Playing's More, one sheet for both. Pick where it
      ends, see the way before it plays, change its length, ask for
      another way
- [x] Don't learn my taste from this (Dec 22, 2026): on a song, an
      artist, a playlist or a mix, in its menu, and it turns into the
      way back (source/player/tastelogic.brs). It shows only where the
      server lets a paired device use /api/discover/left-out. A play
      says which playlist or mix it came from, on a server that lets
      one use POST /api/library/log-play (an older one refused every
      play this TV logged). Not seen on a TV yet
- [x] Songs you don't have (Dec 22, 2026): a playlist or a mix plays
      its missing songs too, and an album since Dec 25, each
      looked up while the one before plays and passed over when nobody
      has it, marked "Not in your library" or "30 s clip"
      (source/player/missinglogic.brs). It shows only once a paired
      device may use POST /api/player/music/missing and GET
      /api/player/music/missing/<key>, and the first answers with a
      signed `stream_url` as playable does. An artist's page lists the
      releases you don't have after the ones you do. Not heard on a TV yet
- [x] Your playlists in your order (Dec 22, 2026): pinned ones first,
      Pin to the top / Move earlier / Move later in a playlist's menu
      (options on its card, More on its page), smart playlists among
      your own and marked, a playlist whose source is gone says so on
      its card and its page, another service's picks after the
      mirrored ones (source/player/shelflogic.brs). An older server
      shows its lists as they come, with no menu for it
- [x] Shuffle over everything (Dec 22, 2026): Shuffle on the Tracks
      tab and the Library Shuffle card play the whole library, an
      artist's Shuffle all they have, a batch at a time and every song
      once a round (GET /api/library/v2/songs/shuffle). On a server
      without it, or at a friend's, the songs the page has read
- [x] The music keeps going (Dec 22, 2026): when a queue of songs runs
      low the player adds songs like the last ones, "More like this" in
      Up next, never after a podcast, an audiobook or a video and not in
      a watch party. The switch is in Settings, Playback & profile, and
      only shows on a server that has the setting
- [x] Audio Now Playing: queue — Dec 10, 2026, with the
      player milestone above (PlayerScreen's audio face:
      queue + up-next jump, shuffle/repeat, resume chips,
      15s progress saves, sleep timer, EQ panel). Synced
      lyrics and playback speed are NOT carried — Roku has
      neither a lyrics surface hook nor a rate control
      (docs/pages/audio-player.md).

## YouTube, Podcasts, Audiobooks

- [x] Library browse for all three — Dec 10, 2026: ListeningScreen
      (the YouTube hub with its four tabs and page-layout rows,
      the Podcasts hub with its feed fan-out, hero and New
      episodes rail, the Audiobooks hub with BookShelf series /
      listening / recently-added shelves and the All books
      sorts) and ListeningDetailScreen (a YouTube channel as a
      show with years for seasons, the request button for
      missing videos, the bulk-mark asks and the Unwatched
      freeze; podcast show pages with episode rows, filters and
      played toggles; audiobook pages with the chapter sheet,
      series and by-author shelves). Studies:
      docs/pages/youtube.md, youtube-channel.md, podcasts.md,
      podcast-detail.md, audiobooks.md, audiobook-detail.md.
      Pure logic in source/player/listeninglogic.brs
      (its own harness suite). Looked at on a Streaming Stick 4K
      Dec 27, 2026: the pages of a book and a podcast redone on the
      channel's frame, pictures in sight first
- [x] Episode / chapter playback, resume progress — the play
      hand-offs carry Android's payloads and resume points
      (chapter picks included). Podcasts play on a server that
      asks who you are since Dec 27, 2026
- [x] Watchlist management — Dec 10, 2026: UtilityScreen
      mode "watchlist" (kind tabs with counts, Recently
      added / A to Z, list + grid layouts, remove in list
      view, item navigation into the detail screens;
      YouTube items inert, as on Android)

## Live Guide

- [x] Channel lineup + now-playing schedule (same schedule math as desktop:
      FNV-1a / mulberry32 parity where the Android TV app mirrors it)
      — Dec 10, 2026: UtilityScreen mode "guide"; the seeded
      math is pinned by harness vectors computed independently
      of the port. Not yet shipped: the channel-viewer
      avatars / presence pins and the guide search box.
      Make-a-Channel landed Dec 10, 2026 as a guide-mode
      form in UtilityScreen (name via the MiniKeyboard
      pattern, kind / genre / decade / YouTube-channel
      toggles, POST /api/player/guide/channels). Study:
      docs/pages/make-channel.md
- [x] Favorites — the star toggles on the guide rows
      (PUT /api/player/guide/favorites, local apply first)
- [x] Guide commercials (the retro commercial breaks feature —
      `commercials_enabled` / `commercials_era` / `commercials_mode` in
      the profile settings) — the breaks are scheduled from
      the server config (GET /api/player/commercials/config?guide=1)
      exactly as Android's scheduler places them; editing the
      config itself shipped with the Player Settings screen
      (Dec 10, 2026, SettingsScreen's Live TV category)
      (No Reminders item: they do not exist in the Android app — Boulder
      confirmed Dec 10, 2026. Removed from scope.)

## Social, shares & ratings

- [ ] Shares: ShareDetail page, share inbox (Sent to You), comments
- [x] Your Ratings destination (sidebar; hidden for guest profiles)
      — Dec 10, 2026: UtilityScreen mode "ratings" (kind
      pills from the unfiltered counts, server-side sorts,
      raw-rating stars, review lines, RateLinks tap-through
      through the NotificationRoutes table)
- [ ] Reviews/ratings surfaces on detail pages (also under Movies & TV)
- [x] Social (friends, their pages, the playlist catalog, followed
      playlists), built Dec 30, 2026 (SocialScreen, sociallogic.brs). In
      the sidebar only when the server says it's connected to MetaSync
      (`social` in the player settings). A look's banner is one solid jpg
      (tools/social_looks.py), and faces come in the answer as text and are
      written to tmp: by ApiTask. Messages with friends and your own page's
      editor are two pages of the same screen; typing is the roku's own
      keyboard, a picture is picked elsewhere, and emoji come out as words
      because a roku draws none. Seen on a stick in the demo; not yet with
      a real server's friends.

## More

- [x] Calendar screen — Dec 10, 2026: UtilityScreen mode
      "calendar" (7-day ribbon from today-5, followed-shows
      merge, filter chips, TV cards, the item modal with
      Request/Get per the request-mode gating; the TMDB
      clear-logo overlay is not fetched)
- [x] Watch Party (its own destination — distinct from Watching Now)
      — Dec 10, 2026: PartyStartScreen (picker + episode
      resolution + the choices form) and PartyRoomScreen
      (2s poll, join-on-open, readiness, start confirms,
      reactions with the rate limiter, chat, pee breaks,
      leave / end; playback launches through the player
      with the party hand). Lobby music shows its line
      and controls but plays no audio under the room (the
      port's player is a pushed screen, not a background
      coordinator). Study: docs/pages/watch-party.md
- [x] Watching Now (its own destination — distinct from Watch Party)
      — see Movies & TV above
- [x] Standalone Playlists destination (sidebar LISTEN section)
      — it is the MusicScreen with startOnPlaylists, exactly
      as Android routes it (see Music above)
- [ ] Search

## Screensaver (Soul City)

- [x] In-app screensaver after a quiet while, the Shield's rules — Dec 15,
      2026: MainScene saver* + components/city/SoulCity. Settings: Off,
      2, 5 (default), 10, 15 min; never over a video (or the pairing
      screen and the who's-watching gate), a video that starts takes the
      screen back; any key wakes it and does nothing else, focus returns
      to the node it left; the roku's own screensaver is held off while
      ours is due and let go after 2 h shown (android's keepScreenOn).
      "Start screensaver" in Settings. Sound: Settings toggle, off by
      default, never over a song.
- [x] The roku's own screensaver: RunScreenSaver (source/screensaver.brs)
      + manifest screensaver_title. Pick "SoulSync Soul City" in Roku
      Settings, Theme, Screensavers; it reads the paired server from the
      vault and shows an offline sky with a line when there is none.
- [x] Soul City drawn natively, not in a web view (android embeds the web
      page; a roku has no browser): the street baked from the web's own
      renderer into tiles served by the server, the cast as nodes with
      the web's timing. What's simplified: README "Soul City".
- [ ] Scene picker: the server's other scene (Toybox '98) is web-only;
      the roku draws the city. The Shield's scene setting has no roku row.
- [x] Now playing on the cinema marquee (the web's renderer.marquee),
      from this roku's own session. [ ] The Continue Watching billboards
      (the web fills downtown's billboard with backdrops) are not drawn.

## Known platform questions (investigate, do not cut)

- [ ] Offline downloads — Android TV app has them; Roku registry/storage
      limits may not allow a real equivalent. Verdict owed to Boulder.
      (Dec 10, 2026 note: the Downloads DESTINATION on TV turned
      out to be the remote-device manager, which needs no local
      store and is built — see Shell. This item is about actual
      on-device offline playback, which stays open.)
- [ ] Casting *from* the app (Android CastManager) — Roku has no equivalent
      sender role. Verdict owed to Boulder.
- [x] Downloads / Users & Downloads scope — built Dec 10, 2026 as
      Android's TV face defines them: a REMOTE manager for the
      profile's phones/tablets plus the admin overview; nothing
      downloads onto the Roku itself, so no local-store verdict is
      needed. The paired device token is playback-only by design,
      so which of their endpoints the token may actually call
      remains a server-enforcement question (how-it-works §7
      item 12) — the client follows Android's endpoints as-is.
