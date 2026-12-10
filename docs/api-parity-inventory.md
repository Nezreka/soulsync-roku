# SoulSync Roku — API Parity Inventory

**Purpose:** complete inventory of every server endpoint the Android TV app calls, the
request/response fields that matter, and the Roku module that should own each one, for the
1:1 port of the TV version of `Nezreka/soulsync-mobile-app` to `Nezreka/soulsync-roku`
(BrightScript / SceneGraph).

**Sources read (Android repo, `~/workspace/soulsync-mobile-app/android/`):**

- API layer: `core/player/.../PlayerApiClient.kt` (1,174 lines, the main client),
  `core/player/.../MusicApiClient.kt`, `core/player/.../PlayerModels.kt` (1,614 lines),
  `core/player/.../MusicModels.kt`, `core/player/.../PlayerArtwork.kt`,
  `core/player/.../SoulSyncPlaybackService.kt`
- Network layer: `core/network/.../AdmitClient.kt`, `core/network/.../CertPinningOkHttp.kt`,
  `core/network/.../CandidateAddressRacer.kt`
- Connect layer (context for pairing): `core/connect/.../RendezvousClient.kt`,
  `ConnectProtocol.kt`, `RawRfc9180Hpke.kt`, `RendezvousAnswerVerifier.kt`, `PairingCode.kt`,
  `ServerIdentity.kt`, `IpLabelCodec.kt`, `CryptoUtils.kt`
- Screens: everything under `app/src/main/kotlin/net/ssync/app/player/` plus
  `app/src/main/kotlin/net/ssync/app/MusicHomeScreen.kt` and `MainActivity.kt`.
  Screen→endpoint mapping in §4 was derived from the actual call sites in each screen file.

**Conventions used below**

- All paths are relative to the paired server base URL (`{base}`), except the Connect
  rendezvous calls in §3.4, which go to `connect.ssync.net`.
- Every `{base}` call in Android goes through one OkHttp client that (a) pins the server's
  leaf TLS certificate by SHA-256 fingerprint and (b) injects `Authorization: Bearer <device
  token>` (`CertPinningOkHttp.kt`). There is no unauthenticated `{base}` API surface.
- Result semantics are uniform in both clients (`MusicApiResult` in `MusicModels.kt`,
  `AdmitResult` in `AdmitClient.kt`): HTTP 2xx → Success, **HTTP 401 → DeviceRevoked /
  token-expired (app must unpair / re-pair)**, anything else → Error with the HTTP code.
  The Roku client must preserve the 401 distinction everywhere; several flows branch on it.
- JSON parsing is lenient in Android (`ignoreUnknownKeys = true`, `coerceInputValues = true`,
  most model fields have defaults). BrightScript `ParseJSON` gives plain associative arrays —
  the Roku models layer must apply the same defaults/null-coercion, because the server omits
  fields liberally (see the many nullable fields in §5).
- ⚠ = flagged: no obvious Roku equivalent, a wire-format trap, or a behaviour that will not
  translate literally. All flags are collected again in §6.

---

## Addendum — corrections, Dec 10, 2026

This inventory was compiled from a **stale alpha checkout** of the Android
app. A re-audit against current Android main `dece11d` (0.8.4) and SoulSync
dev `a6468c71` (full audit:
`~/workspace/soulsync-roku-work/stale-base-audit.md`) found the endpoint
*set* largely intact but several wire details below wrong, plus whole
surfaces the alpha didn't have. **Where this addendum and the body
disagree, the addendum wins.** The body is not rewritten; the corrections
are:

1. **The 401 rule in Conventions is wrong as stated.** Not every 401 is a
   `DeviceRevoked`. A 401 becomes `DeviceRevoked` **only when the response
   body carries a revocation marker** — it contains
   `"device_token_invalid"` or `"device_pick_expired"`
   (`CertPinningOkHttp.kt`, contract test "aPlain401IsNotAnUnpairing").
   A plain 401 is an ordinary `Error`. This replaces the blanket
   "HTTP 401 → DeviceRevoked / token-expired" bullet above and applies to
   every row below that says "401 → DeviceRevoked" (including #25).
   Admit-flow statuses are unchanged (401 → expired, 409 with
   `device_pick_expired` → expired).
2. **Home-layout rows #3 / #4 / #5 are stale.**
   - #3 response is `HomeLayoutResponse{layout, catalog, scope}` — there
     is **no `shared` field on the wire**; `shared` is derived client-side
     as `scope != "device"`. The `device` default is no longer
     `"android-phone"`: the current client sends its **per-install id**
     (`"android-tv-"` / `"android-phone-"` + 12 hex chars, made once and
     kept; `"android-phone"` survives only as the legacy key of a
     one-time migration).
   - #4 request is `HomeLayoutPutRequest{layout, device, from_device?}` —
     **no `shared` field**. Shared save: `device: "*"`,
     `from_device: <own id>`. Per-device save: `device: <own id>`, no
     `from_device`. The response's cleaned layout replaces the local one;
     a failed save triggers a refetch-and-revert.
   - #5: `DELETE` with `?device=<own id>` resets that screen; `DELETE`
     with **no `device` param resets the whole profile** (it is not
     rejected).
   Full mechanism: `docs/how-it-works.md` §3.2.
3. **Row #1**: `fetchContinue` default limit is now **50**, not 30. There
   is also a `GET /api/player/continue?item_type=` variant (listening
   shelf) the alpha didn't have.
4. **Artwork row #89 is gone.** The second scheme
   (`/api/video/artwork/…`) has been **removed from the current client** —
   do not reproduce it; only the `PlayerArtwork.kt` scheme (rows #80–#88)
   exists. Rows #84/#85: the backdrop default width is now **780**, not
   1280 (TV requests scale ×1.5 via the large-screen factor).
5. **New surfaces the alpha inventory missed** (all in the current
   client; owners as in §1's map):
   - `GET / PUT / DELETE /api/player/page-layout/{page}` — per-page
     layouts, same wire shapes as home-layout (how-it-works §3.5).
   - `POST /api/player/watched` `{item_type, item_id, watched, item_ids?}`
     and `GET /api/player/watched?item_type=` → `{ids}`.
   - `GET /api/player/progress?item_type=&item_id=` → per-item
     `(position, finished)`.
   - `GET /api/devices/me` also returns **`public_url`** (parsed by
     `fetchDeviceReach`).
   - `DeviceProfileInfo` also parses **`guest`** (built-in Guest profile).
   - Three more client files exist beside `PlayerApiClient.kt`:
     **`RatingsApiClient`** (ratings/reviews), **`HomeVideosApiClient`**
     (`/api/player/home…` family), **`OfflineApiClient`** (the offline /
     downloads engine — it supersedes the alpha's downloads picture in
     §3.x). `PlayerApiClient.kt` itself grew from 1,174 to ~2,766 lines
     (~152 URL templates); an exact current endpoint count is not
     established — treat the body's count as a floor, not a total.

---

## 1. Proposed Roku module map

Roku has no libraries/modules in the Android sense; ownership below maps to SceneGraph
components / BrightScript files in the (future) `soulsync-roku` channel package.

| Roku module (proposed) | Android analogue | Owns |
|---|---|---|
| `components/net/ApiTask.xml` + `ApiTask.brs` | `PlayerApiClient.kt`, `MusicApiClient.kt` (`getJson`/`execute`) | All async HTTP via `roUrlTransfer` on a Task node (SceneGraph render thread cannot block on HTTP). Request queue, Bearer header, 401→revoked signalling via observed fields, JSON parse. |
| `source/net/Endpoints.brs` | URL-builder functions in both clients + `PlayerArtwork.kt` | Pure URL construction: stream/transcode URLs, artwork URLs, query encoding. No I/O. |
| `source/models/Models.brs` | `PlayerModels.kt`, `MusicModels.kt` | JSON→AA conversion with Android-identical defaults, the compact video-catalog decoder (§3.2), music-channel tuple decoder (§3.8), progress-fraction and other derived values. |
| `source/net/Pinning.brs` | `CertPinningOkHttp.kt` | ⚠ TLS setup: `SetCertificatesFile`, hostname/certificate handling for direct-IP and `*.<dns_id>` hosts. See flag F1. |
| `source/net/AddressRacer.brs` | `CandidateAddressRacer.kt` | LAN-first candidate probing (`GET /api/devices/me`, 2.5 s timeouts). |
| `components/connect/RendezvousTask.brs` | `RendezvousClient.kt` | `GET /v1/status`, `POST /v1/lookup` against the Connect relay. |
| `source/connect/Hpke.brs` | `RawRfc9180Hpke.kt`, `CryptoUtils.kt`, `RendezvousAnswerVerifier.kt`, `PairingCode.kt`, `ServerIdentity.kt`, `IpLabelCodec.kt` | ⚠ HPKE (X25519 + HKDF-SHA256 + ChaCha20-Poly1305), Ed25519 verify, code hashing, lookup-id derivation. See flag F2. |
| `components/connect/AdmitTask.brs` | `AdmitClient.kt` | Direct-to-server redeem / profile pick (§3.5). |
| `source/storage/Vault.brs` | `core/storage/KeystoreServerVault.kt`, `PairedServerRecord.kt` | Paired-server record (addresses, cert fingerprint, device token, profile) in the Roku registry. ⚠ No encrypted-at-rest equivalent (flag F3). |
| `components/artwork/ArtworkLoader.brs` | `PlayerImageLoader.kt` (Coil), `PlayerArtwork.kt` | Poster/backdrop loading + on-disk `cachefs:` caching. ⚠ Roku `Poster` nodes fetch URLs themselves but offer almost no cache control (flag F10). |
| `components/playback/VideoPlayer.xml` | `VideoPlayerOverlay.kt`, ExoPlayer usage in screens | Roku `Video` node wrapper: stream/transcode URL choice, seek, progress + presence reporting, subtitle/audio track selection, party sync. |
| `components/playback/AudioPlayer.brs` | `SoulSyncPlaybackService.kt`, `PlaybackCoordinator.kt`, `AudioNowPlayingSheet.kt` | Roku `Audio` node + queue, lyrics fetch, progress/presence. ⚠ No background playback, crossfade, or prefetch (flag F5). |
| `source/guide/Schedule.brs` | Schedule code inside `GuideScreen.kt` (FNV-1a + mulberry32, ported bit-for-bit from desktop `schedule.ts`) | Client-side Guide schedule generation. ⚠ Must stay bit-exact (flag F8). |
| `source/prefs/DevicePrefs.brs` | `PlayerDevicePrefs.kt` | Device-local display prefs in registry (§3.14). |
| Screens: `components/screens/*.xml` | `app/player/*.kt` screens | One SceneGraph component per destination in `PlayerDestination.kt`: Home, Guide, Calendar, Downloads, AdminUsers, Movies, MovieDetail, Tv, ShowDetail, EpisodeDetail, PersonDetail, Music, ArtistDetail, AlbumDetail, PlaylistDetail, YouTube, YouTubeChannel, Podcasts, PodcastDetail, Audiobooks, AudiobookDetail, Watchlist, WatchingNow, Search, Settings. |

---

## 2. Endpoint master list (count)

97 numbered entries (§3.2–§3.15, #1–#97) cover every operation found. That count includes
URL-builder-only entries (stream/transcode), the address-racer probe, and artwork URL
families, so it is larger than a raw count of distinct REST paths:

- The bulk in `PlayerApiClient.kt` (home, catalog, detail, music, YouTube/podcasts/
  audiobooks, guide, watchlist, presence, parties, progress, settings, home-layout,
  calendar, downloads, admin, notes, requests, subtitles, devices, cast-token)
- 3 additional in `MusicApiClient.kt` (recent tracks, track search, track stream URL;
  its playlists and progress calls duplicate `PlayerApiClient` operations)
- 3 in `AdmitClient.kt` (1 path shared with `PlayerApiClient`, different flow)
- 1 probe operation in `CandidateAddressRacer.kt` (reuses `GET /api/devices/me`)
- 9 artwork URL families in `PlayerArtwork.kt` + 2 inline artwork schemes in screens
  (+ external TMDB/YouTube thumbnail rules)
- 2 rendezvous operations in `RendezvousClient.kt` (different host: the Connect relay)

Every one is detailed in §3, grouped by feature area in §4, with models in §5.

---

## 3. Endpoints by subsystem

### 3.1 Transport, auth, and result semantics — `CertPinningOkHttp.kt`, both clients

- Client is built per paired server: `createPinnedClient(expectedCertFingerprintSha256,
  deviceTokenProvider, onUnauthorized, connectTimeout=10s, readTimeout=30s)`.
- Trust manager accepts **only** a leaf whose SHA-256 (over the DER encoding) equals the pin
  obtained from the verified HPKE answer; hostname verification is *also* reimplemented as
  "peer leaf fingerprint == pin", i.e. the hostname itself is deliberately not trusted —
  this is what makes direct-IP LAN/WAN candidate URLs acceptable.
- Bearer interceptor adds the token only if the request doesn't already carry an
  `Authorization` header (the Admit flow passes its temporary token explicitly).
- Roku owner: `Pinning.brs` + `ApiTask`. ⚠ See flag F1 — Roku cannot reproduce this exactly.

### 3.2 Home & Continue Watching — `PlayerApiClient.kt`

| # | Method & path | Request | Response (fields that matter) | Roku owner |
|---|---|---|---|---|
| 1 | `GET /api/player/continue?limit={n}` (default 30) | — | `{items: [ProgressRow]}` → Continue Watching rail. `ProgressRow`: `item_type`, `item_id`, `position_seconds`, `duration_seconds?`, `finished`, `meta{title,subtitle,artwork,backdrop,href,parent_id,parent_title}`, `updated_at`. | ApiTask + Home screen |
| 2 | `GET /api/player/video-catalog` | — | `VideoCatalog` — ⚠ **compact wire format**, see below. Client-cached 5 min. | Models (decoder) + almost every screen |
| 3 | `GET /api/player/home-layout?device={device}` | device defaults `"android-phone"` in Android | `HomeLayoutResponse{layout, catalog, shared}` — see §5.6 | ApiTask + Home/HomeEditor |
| 4 | `PUT /api/player/home-layout` | `HomeLayoutPutRequest{layout, device (null when shared), shared}` | `HomeLayoutResponse` (client falls back to echoing its own layout on parse failure) | ApiTask + HomeEditor |
| 5 | `DELETE /api/player/home-layout?device={device}` (default `"phone"`) | — | — (reset layout) | ApiTask + HomeEditor |
| 6 | `GET /api/player/logos?items={a,b,c}` (max 12, comma-joined) | — | `{logos: {itemKey: urlOrNull}}` — studio/network logo URLs for hero/backdrop rendering (`HomeScreen.kt`) | ApiTask + Home |

**⚠ Video-catalog wire format (`VideoCatalogDecoder`, `PlayerModels.kt`).** The response is
*not* plain object lists. It may contain `fields: {movie: [names…], show: [names…]}` plus a
`genres: {id: name}` dictionary, with `movies`/`shows` as **positional JSON arrays** indexed
by those field lists (genre cells are ids into the dictionary). The decoder also accepts
plain object lists. `recent_episodes` and `youtube` are always object lists. Top level:
`movies[]`, `shows[]`, `recent_episodes[]`, `youtube[]`, `kinds{movies,shows,youtube}`
(kind flags default to "list non-empty" when absent). Show objects carry a nested
`episodes` list of *raw positional arrays* (decoded elsewhere as
`[id, season, episode, seconds, title]` → `CatalogShowEpisode`). The Roku port must
reproduce this decoder exactly, including its defaults (`has_poster` defaults **true**,
`has_backdrop` defaults **false** when the cell is missing).

### 3.3 Streaming & playback — `PlayerApiClient.kt`, `MusicApiClient.kt`, `SoulSyncPlaybackService.kt`

| # | Method & path | Notes | Roku owner |
|---|---|---|---|
| 7 | `GET /api/player/stream/{itemType}/{itemId}` | Direct-play URL builder only (no client call). Used for movie, episode, youtube, podcast, audiobook, and track items (43 `streamUrl(` call sites across screens). Response is the media itself (byte-range / progressive). | Endpoints + VideoPlayer/AudioPlayer |
| 8 | `GET /api/player/stream/track/{trackId}` | `MusicApiClient.trackStreamUrl` — same endpoint as #7 with `itemType="track"`. | Endpoints + AudioPlayer |
| 9 | `GET /api/player/transcode/{itemType}/{itemId}?q={quality}&t={startSec}&ps={screenId}` | URL builder. `q` defaults `"original"`; `t` (1-decimal seconds) only when start > 0.5 s; `ps` only when a screen/party id is supplied. Used by `VideoPlayerOverlay.kt` for non-direct-playable video (HLS/transcode path). | Endpoints + VideoPlayer |
| 10 | `PUT /api/player/progress` | Body `PlaybackProgressRequest{item_type, item_id, position_seconds, duration_seconds?, finished, meta?}`. Called by `PlaybackCoordinator.kt` (audio) and video flows; `MusicApiClient.reportProgress` is the track-only variant (ms→s conversion). | ApiTask + both players |
| 11 | `DELETE /api/player/progress?item_type=&item_id=` | Remove a Continue Watching entry (context menus). | ApiTask + context menu |
| 12 | `POST /api/player/presence` | Heartbeat. Body `PresenceHeartbeatRequest{session, item_type, item_id, position, duration?, playing, live=false, meta}`. `session` is a per-install id `"android-" + UUID[:12]` generated once in the client — Roku must generate/persist its own (e.g. `"roku-" + …`; the prefix is client-chosen in Android, not server-assigned). | ApiTask + both players |
| 13 | `DELETE /api/player/presence?session={sessionId}` | Clear own presence on stop/exit. | ApiTask + both players |
| 14 | `POST /api/player/cast-token` | Body `{item_type, item_id, part?}` → `CastTokenResponse{token, stream_path, stream_url?, artwork_base_url?, content_type, duration_ms, transcoded, expires_in (default 21600)}`. Used **only** by `CastManager.kt` (Google Cast). ⚠ Flag F4. | — (see flag) |

Playback-engine notes for the Roku `Video`/`Audio` nodes:

- Android playback is ExoPlayer/Media3 over the same pinned OkHttp client
  (`OkHttpDataSource`), i.e. media requests also carry the Bearer token and the cert pin.
  ⚠ Roku `Video`/`Audio` nodes fetch their content URL with the system stack: headers can be
  supplied via `SetCertificatesFile`/header fields on the content node in some cases, but
  there is no per-request Bearer-header hook equivalent to OkHttp's interceptor for all
  stream types — see flag F1/F11. This is the single biggest transport risk in the port:
  if the server requires the Bearer token on `/api/player/stream/…`, the Roku player needs a
  server-accepted alternative (the `cast-token` flow in #14, which returns a token-bearing
  `stream_url`, is the existing precedent in this codebase).
- `SoulSyncPlaybackService.kt` adds Android-only behaviours with no endpoint impact:
  dual-player equal-power **crossfade**, next-track **lookahead prefetch** into a disk cache,
  and a background `MediaSessionService`. ⚠ Flag F5.

### 3.4 Connect rendezvous (different host) — `core/connect/RendezvousClient.kt`

Base URLs are compiled in: prod `https://connect.ssync.net`, staging
`https://soulsync-connect-staging.fly.dev`.

| # | Method & path | Request | Response | Roku owner |
|---|---|---|---|---|
| 15 | `GET /v1/status` | unauthenticated | Relay status object (`ConnectProtocol.kt`; used as a liveness check before lookup) | RendezvousTask |
| 16 | `POST /v1/lookup` | Ephemeral X25519 public key + `code_hash` (SHA-256 hex of the pairing code) | Sealed `enc \|\| ciphertext` HPKE envelope → verified/decrypted to the server payload: candidate addresses (LAN/WAN/custom, incl. `dns_id`-derived hostnames), server Ed25519 public key, `lookup_id` (= SHA-256 hex of that key), cert fingerprint | RendezvousTask + Hpke |

⚠ Flag F2: HPKE here is RFC 9180 base mode, DHKEM(X25519, HKDF-SHA256), HKDF-SHA256,
ChaCha20-Poly1305, `info = "soulsync-connect-hpke-info-v1\n" + code_hash`, empty AAD, plus an
inner Ed25519-signed JSON envelope (`RendezvousAnswerVerifier.kt`) and conformance vectors in
`core/connect/src/test/resources/conformance-vectors.json`. BrightScript has no native
X25519/ChaCha20-Poly1305/Ed25519; all of it must be implemented in pure BrightScript and
proven against those same vectors. (In scope for the Connect spike, not this inventory, but
every pairing flow below depends on it.)

### 3.5 Admit (direct-to-server pairing completion) — `AdmitClient.kt`, `PlayerApiClient.kt`

Pairing completes **directly against the SoulSync server** over the pinned client, not via
the relay:

| # | Method & path | Request | Response | Roku owner |
|---|---|---|---|---|
| 17 | `POST /api/devices/redeem` | `{code (raw pairing code), name (device name), platform: "android", app: "player"}` | `RedeemCodeResponse{success, token, device_id, pick_seconds (default 900)}` — token is a 15-minute *unprofiled* token. ⚠ Roku must send `platform: "roku"`; whether the server allow-lists platform values is not visible from the client — flag F6. | AdmitTask |
| 18 | `GET /api/devices/me/profiles` | `Authorization: Bearer <unprofiled token>` (explicit header) | `{success, profiles: [MusicProfile{id, name, needs ("pin"\|"password"\|null), avatar_color, avatar_url}]}`. Server pre-filters by the "Use music apps" permission; client must not re-filter. 401 → `UnprofiledTokenExpired`; 409 with `device_pick_expired` in body → same; 403 → `InvalidCredentials`. | AdmitTask |
| 19 | `POST /api/devices/me/profile` | `{profile_id, pin?, password?}` + unprofiled Bearer header | `{success, profile{id, name}}`; the unprofiled token is upgraded in place to the permanent revocable device token. | AdmitTask |

`PlayerApiClient.kt` re-implements parts of this surface for the *already-paired* app
(profile switching inside Settings/Shell), with slightly different parsing — both variants
must exist on Roku too:

| # | Method & path | Notes | Roku owner |
|---|---|---|---|
| 20 | `GET /api/devices/me` | Dual-purpose: (a) `{profile{id, name, avatar_color, avatar_url}}` → active profile (`fetchActiveDeviceProfile`); (b) `{addresses: [https://…]}` → refreshed candidate address list (`fetchDeviceAddresses`, filters to `https://` only). Also the AddressRacer probe target (#21). Called by `PlayerShell.kt` on start and on address-refresh. | ApiTask + Shell |
| 21 | `GET /api/devices/me` (probe) | `CandidateAddressRacer`: races candidates LAN-first with 2.5 s connect/read, 3.5 s call timeouts; HTTP 200 **or 401** counts as alive. | AddressRacer |
| 22 | `GET /api/devices/me/profiles` | Same path as #18 but with the *paired* token and hand-rolled parsing → `DeviceProfileInfo{id, name, avatar_color, avatar_url, is_admin}` (note: adds `is_admin`, drops `needs`). | ApiTask + Shell |
| 23 | `POST /api/devices/me/profile` | Body is a raw string `{"profile_id":N}`; response ignored (fire-and-forget variant of #19 used by `PlayerApiClient.pickDeviceProfile`). | ApiTask + Shell |
| 24 | `GET /api/devices/me/switch-profiles` | → `{profiles: [{id, name, avatar_color, avatar_url, needs, active}]}` (`DeviceProfileInfo` with `needs`/`active`). | ApiTask + Shell/Settings |
| 25 | `POST /api/devices/me/switch-profile` | Body `{profile_id, pin?, password?}` (pin/password omitted when blank). Success requires body `success == "true"`; returns `{profile{…}}`; error text from `message` or `error`. 401 → DeviceRevoked. This is the in-app profile switcher (`PlayerShell.kt`). ⚠ PIN/password entry on a Roku remote — flag F7. | ApiTask + Shell/Settings |

### 3.6 Movies & TV — `PlayerApiClient.kt`

| # | Method & path | Response fields that matter | Roku owner |
|---|---|---|---|
| 26 | `GET /api/video/detail/movie/{movieId}` | `MovieDetail{id, title, year?, overview?, tagline?, content_rating?, rating?, genres[], runtime_minutes?, has_poster, has_backdrop, studio?, cast[CastMember{name, character?, photo?, tmdb_id?}], crew[CrewMember{name, job, tmdb_id?, photo?}], watched?}` | ApiTask + MovieDetail |
| 27 | `GET /api/video/detail/show/{showId}` | `ShowDetail` = movie fields + `network?`, and `seasons: [DetailSeason{id, season_number, title?, has_poster, episode_total, episode_owned, episodes: [DetailEpisode{id, episode_number, title?, overview?, air_date?, runtime_minutes?, has_still, owned, rating?, watched?, resolution?}]}]` | ApiTask + ShowDetail/EpisodeDetail |
| 28 | `GET /api/video/detail/{kind}/{id}/extras` (`fetchTitleExtras`) | `TitleExtras{trailer{key, name?}?, keywords[], recommendations[ExtraTitle], similar[ExtraTitle], collection{FranchiseCollection{id, name?, poster?, items[ExtraTitle]}}?}`. `ExtraTitle{title, tmdb_id, kind, poster?, year (string-or-number), library_id?}` — `library_id == null` means "not owned → request flow (#57)". | ApiTask + detail screens |
| 29 | `GET /api/video/episode/{tmdbId}/{season}/{episode}` | `EpisodeExtra{guest_stars[CastMember], crew[CrewMember], still_url?, rating?, overview?, runtime_minutes?, air_date?}` | ApiTask + EpisodeDetail |
| 30 | `GET /api/video/person/{tmdbId}` | `PersonDetail{name, biography?, birthday?, place_of_birth?, photo?, credits: [PersonCredit{kind, tmdb_id, title, role?, department?, year (string-or-number), poster?, library_id?}]}` | ApiTask + PersonDetail |
| 31 | `GET /api/player/collections` | `{collections: [StudioCollection{id, name, media_type, summary?, poster?, members: [movie/show ids]}]}` (`fetchCollections`, used by `VideoDiscoveryAndIssues.kt`) | ApiTask + Movies/TV browse |
| 32 | `POST /api/video/issues` | Body `VideoIssueCreateRequest{entity_type, entity_id, category, title, description?}` → `{success, error?}`; client throws if `success == false`. Used by `VideoDiscoveryAndIssues.kt` (report-a-problem). ⚠ Free-text entry — flag F7. | ApiTask + detail screens |

Browse itself (Movies, TV, Search, discovery rails) has **no dedicated endpoints**: it is
all filtered client-side from the cached video catalog (#2) — see `VideoBrowseScreens.kt`
and `HomeScreen.kt`. Search is likewise client-side over catalog + library endpoints.

### 3.7 Music — `PlayerApiClient.kt`, `MusicApiClient.kt`

| # | Method & path | Request / response fields that matter | Roku owner |
|---|---|---|---|
| 33 | `GET /api/library/v2/artists?page=&limit=&sort=name&search=` | `{artists: [LibArtist{id, name, image_url?, remote_image_url?, genres[], album_count, track_count}]}`. Defaults in screens: limit 80, page 1. | ApiTask + Music |
| 34 | `GET /api/library/v2/artists/{artistId}` | `{artist: LibArtistDetail{id, name, image_url?, remote_image_url?, summary?, about{bio?, tags[]}, genres[], albums[LibAlbum], eps[LibAlbum], singles[LibAlbum]}}` (null artist → error) | ApiTask + ArtistDetail |
| 35 | `GET /api/library/v2/albums?page=&limit=&sort=added&search=` | `{albums: [LibAlbum{id, title, album_type?, year?, image_url?, remote_image_url?, artist_id?, artist_name?, track_count, tracks_present}]}` | ApiTask + Music |
| 36 | `GET /api/library/v2/albums/{albumId}` | `{album: LibAlbumDetail{id, title, year?, image_url?, genres[], primary_artist{id?, name}, tracks: [LibTrack{id?, title, track_number?, disc_number?, duration? (seconds), explicit, is_missing, file_status?, file_count, server_track_id?, file{format?, bitrate?, quality_tier?}}]}}`. **Ownership is derived, not a flag:** a track is playable iff `id != null && !is_missing && file_status != "missing" && (file != null \|\| file_count > 0 \|\| server_track_id != null)` (`LibTrack.isOwned`). Unowned tracks feed the request flow (#58). | ApiTask + AlbumDetail |
| 37 | `GET /api/library/v2/songs?page=&limit=&sort=title&search=` | `{songs: [LibSong{id, title, artist_name?, album_title?, album_id?, duration?}]}` | ApiTask + Music/Search |
| 38 | `GET /api/library/tracks/recent?limit=` (1–100) | `{success, data{tracks: [SoulSyncTrackDto]}}` — `MusicApiClient` only (used by `MusicHomeScreen.kt`). DTO: `id (string-or-number), title, track_artist?/artist_name?/artist?, album_title?/album?, duration?/duration_ms?, file_path?, format?, artwork_url?`. Duration normalisation: `duration > 10000` is treated as ms, else seconds×1000; format falls back to the `file_path` extension. | ApiTask + Music (home variant) |
| 39 | `GET /api/library/tracks?q=&limit=` | Same envelope/DTO as #38; empty query degrades to #38. | ApiTask + Music search |
| 40 | `GET /api/player/playlists` | `{success, yours: [MusicPlaylist], mirrored: [MusicPlaylist]}` — client concatenates yours+mirrored. `MusicPlaylist{id (string-or-number), name, kind, liked, track_count, image_url?, cover_tiles[]}`. Present in both clients (identical). | ApiTask + Music/Guide |
| 41 | `GET /api/player/playlists/{playlistId}` | `{playlist: PlaylistDetail{id, name, description?, kind, liked, image_url?, songs: [PlaylistTrackItem{title, artist, album?, track_id?, album_id?, duration_ms?}]}}` — note the track list key is `songs`. | ApiTask + PlaylistDetail |
| 42 | `GET /api/player/discover-playlists` | Two accepted shapes: `{sections: [{playlists: […]}]}` or `{playlists: […]}`. Item: `key`, `name` or `title`, `blurb` or `subtitle`, `track_count`, `cover_url`, `cover_tiles[]` (→ `DiscoverPlaylistSummary`; cover falls back to first tile). | ApiTask + Music (Discover) |
| 43 | `GET /api/player/discover-playlists/{key}` | `{playlist: DiscoverPlaylistDetail{key, name, blurb?, songs[PlaylistTrackItem]}}`. Key is URL-encoded with form encoding (`URLEncoder`) — ⚠ spaces become `+`; Roku must match the server's expectation (flag F9). | ApiTask + PlaylistDetail |
| 44 | `POST /api/user-playlists/liked` | Body `PlaylistTracksWriteRequest{tracks: [SongRefPayload{title, artist, album?, duration_ms?, lib2_track_id?}]}` (like track) | ApiTask + MusicTrackActions |
| 45 | `POST /api/user-playlists/liked/remove` | Same body (unlike) | ApiTask + MusicTrackActions |
| 46 | `POST /api/user-playlists/{playlistId}/tracks` | Same body (add track to playlist) | ApiTask + MusicTrackActions |
| 47 | `GET /api/player/lyrics/track/{trackId}` | `LyricsResponse{synced?, plain?, lyrics?}` — client picks `synced ?: plain ?: lyrics`. Synced lyrics are time-coded text rendered by `AudioNowPlayingSheet.kt` / `PlaybackCoordinator.kt`. ⚠ Roku has no synced-lyric renderer; a BrightScript parser + timed label updates must be built (feasible, flag F12). | ApiTask + AudioPlayer |
| 48 | `GET /api/player/music-channels` | `{channels: […]}` — hand-parsed. Channel: `id, name, kind ("genre"\|"vibe"), count/track_count, description?, tracks[]`. ⚠ Each track entry is either a **positional array** `[trackId, title, artist, seconds, albumId?]` or a **bare integer id** (→ `MusicChannelTrack` / id list). Client-cached 10 min. Feeds Guide music channels (#54). | Models + Music/Guide |

### 3.8 YouTube, Podcasts, Audiobooks — `PlayerApiClient.kt`

| # | Method & path | Response fields that matter | Roku owner |
|---|---|---|---|
| 49 | `GET /api/player/youtube` | `YtOverviewResponse{channels: [YtChannel{id, title, handle?, avatar?, banner?, followed, downloaded_count, description?}], downloads: [YtVideo], latest: [YtVideo], videos: [YtVideo] (legacy)}`. Client merges `downloads + latest + legacy` de-duped by id. `YtVideo{id, title, channel_id?, channel_title?, thumbnail?, duration_seconds?, published_at?, downloaded}`. Playback is via #7 with `itemType="youtube"` (server-side downloaded files only). | ApiTask + YouTube |
| 50 | `GET /api/player/youtube/channel/{channelId}` | `YtChannelDetailResponse{channel: YtChannel?, videos: [YtVideo]}`. ⚠ `channelId` is interpolated **unencoded** in Android. | ApiTask + YouTubeChannel |
| 51 | `GET /api/podcasts/watchlist` | `{podcasts: [PodcastSub{id, feed_url, title, author?, artwork_url?, episode_count?, description?}]}` | ApiTask + Podcasts |
| 52 | `GET /api/podcasts/show?url={feedUrl}` | `PodcastShow{title, author?, description?, artwork_url?, feed_url?, episodes: [PodcastEpisode{guid?, title, enclosure_url?, pub_date?, duration_seconds?, description?, artwork_url?, downloaded}]}`. Playback uses the stream endpoint / enclosure via the audio player (`YouTubePodcastAudiobookScreens.kt`). | ApiTask + PodcastDetail |
| 53 | `GET /api/audiobooks/library` | `{books: [OwnedBook{asin, title, author?, narrator?, series_title?, runtime_minutes?, cover_url?}]}`. Playback via #7 with `itemType="audiobook"`; cover via §3.13. | ApiTask + Audiobooks |

### 3.9 Guide — `PlayerApiClient.kt` + client-side schedule (`GuideScreen.kt`)

| # | Method & path | Response fields that matter | Roku owner |
|---|---|---|---|
| 54 | `GET /api/player/guide/channels` | **Dual-purpose response.** (a) Simplified parse: `{channels: [{id, name, number?, kind, description?, current_title?, current_item_type?, current_item_id?, next_title?}]}` → `GuideChannel`. (b) Saved-channel parse: top-level `server: […]` and `mine: […]` arrays of `{id, scope, spec}` where `spec` is `GuideChannelSpec{name, kinds[], genres[], decades[], studios[], networks[], collection?, min_score?, kids, added_days?, show?, people[{id, name}], order}` → `SavedGuideChannel`. The Guide screen actually uses (b) plus #2/#40/#48; parse (a) (`fetchGuideChannels`) has no screen call site found — likely legacy. Roku should implement (b) and may skip (a) after confirming. | ApiTask + Guide |
| 55 | `GET /api/player/guide/lineup` | `{entries: [GuideLineupEntry{channel_id, hidden, name?}]}` — profile's channel order/renames/hidden set, applied client-side. | ApiTask + Guide |
| 56 | `GET /api/player/guide/favorites` | `{channels: [channelId]}` (fetched as both `Set` and `List` in two functions) | ApiTask + Guide |
| 57 | `PUT /api/player/guide/favorites` | Body `GuideFavoritesPutRequest{channels: [channelId]}` | ApiTask + Guide |

⚠ **The Guide schedule itself is not a server call.** `GuideScreen.kt` builds channels
client-side from the video catalog (#2), playlists (#40, detail via #41), music channels
(#48), and saved channel specs (#54b), filters pools by spec, then *generates the programme
schedule locally* with a bit-exact port of the desktop `schedule.ts`: 32-bit FNV-1a
`hashSeed`, mulberry32 PRNG, Fisher-Yates shuffle, `YYYY-MM-DD` day keys, channel numbers
assigned from 101. Any deviation makes the Roku Guide disagree with web/Android about what
is "on now". Flag F8: BrightScript signed-32-bit integers and double precision must be
handled deliberately to stay bit-exact (Android uses `UInt`/`ULong` semantics).

Guide "reminders" in the Android TV UI are a client-side GuideScreen feature over this same
data — no reminder endpoint exists in either API client.

### 3.10 Watchlist, Notes, Requests, Subtitles, Issues — `PlayerApiClient.kt`

| # | Method & path | Request / response | Roku owner |
|---|---|---|---|
| 58 | `GET /api/player/watchlist` | `{items: [WatchlistItem{item_type, item_id, meta?, added_at?}]}` | ApiTask + Watchlist |
| 59 | `PUT /api/player/watchlist` | Body `WatchlistPutRequest{item_type, item_id, meta?}` | ApiTask + context menus/detail |
| 60 | `DELETE /api/player/watchlist?item_type=&item_id=` | — | ApiTask + Watchlist |
| 61 | `GET /api/player/notes/{itemType}/{itemId}` | `{notes: [PlayerNote{id, body, created_at?}]}` | ApiTask + Movie/Show detail |
| 62 | `POST /api/player/notes/{itemType}/{itemId}` | Body `NoteCreateRequest{body}`. ⚠ Free text — flag F7. | ApiTask + detail |
| 63 | `DELETE /api/player/note/{noteId}` | ⚠ Singular `note` here vs plural `notes` in #61/#62 — reproduce exactly. | ApiTask + detail |
| 64 | `GET /api/video/requests/options` | `{modes: {movie: "download"\|"ask"\|"none", show: …}}` → `VideoRequestModes` | ApiTask + Calendar/detail |
| 65 | `POST /api/video/requests` | Body `VideoRequestPayload{kind, tmdb_id, title, year?, poster_url?, season?, episode?, get}`. Response is hand-parsed flags: `success, got, already, on_the_way, error, message` → Got / Asked(already) / OnTheWay / Owned (when error contains "already in the library") / Error. | ApiTask + Calendar/detail/discovery |
| 66 | `POST /api/player/music/request-track` | Body `MusicTrackRequestPayload{title, artist, album?, album_id?, artist_id?, track_id?, track_number?, disc_number?, duration_ms?, year?, image_url?}`. Response flags: `success, skipped, mode ("download"\|"ask"), error, message` → Owned / Requested (ask) / Wishlist / Error. Used for unowned album tracks (`MusicScreens.kt`). | ApiTask + AlbumDetail |
| 67 | `GET /api/video/subtitles/search/{kind}/{itemId}?lang=en` | `{candidates: [SubtitleCandidate{candidate_id, provider, title, score, hash_match, download_count, language, hi, forced}]}` (`VideoPlayerOverlay.kt`) | ApiTask + VideoPlayer |
| 68 | `POST /api/video/subtitles/manual-download` | Body `SubtitleDownloadRequest{kind, item_id, lang, candidate_id}` | ApiTask + VideoPlayer |

### 3.11 Presence, Watching Now, Watch Parties — `PlayerApiClient.kt`

| # | Method & path | Request / response | Roku owner |
|---|---|---|---|
| 69 | `GET /api/player/presence` | `PresenceResponse{sessions: [WatchingSession], sharing}`. Session fields: `profile_id, profile{name, avatar_color, avatar_url}?, profile_name, avatar_color, you, item_type, item_id, title, subtitle?, artwork?, meta?, playing, paused, live, channel{id, name, number}?, position/duration and position_seconds/duration_seconds (both spellings occur; client resolves position-then-seconds)`. Polled by `PlayerShell.kt` and `WatchPartyAndWatchingScreen.kt`. | ApiTask + WatchingNow |
| 70 | `GET /api/player/presence/together` | `{titles: [TogetherTitle{key, mine: TogetherPlace?, others: [TogetherPlace], item_type, item_id, title, artwork?, profiles[]}]}`; `TogetherPlace{item_type, item_id, position, duration?, finished, meta?, profile_id, profile?}` — "watch together" suggestions from shared places. | ApiTask + WatchingNow |
| 71 | `GET /api/player/parties` | `{parties: [WatchParty]}` (model §5.5) | ApiTask + WatchParty |
| 72 | `GET /api/player/parties/{partyId}` | `{party: WatchParty}`. `partyId` form-encoded (⚠ F9). Polled by `VideoPlayerOverlay.kt` during party playback for sync/chat. | ApiTask + WatchParty/VideoPlayer |
| 73 | `POST /api/player/parties` | Body `{title, item_type, item_id, meta?, show_id?, scheduled_for? (epoch sec), control_mode ("host"), lobby_music (bool)}` → `{party}` | ApiTask + WatchParty |
| 74 | `POST /api/player/parties/{partyId}/join` | Body `{ready?, rsvp}` → `{party}` | ApiTask + WatchParty |
| 75 | `POST /api/player/parties/{partyId}/state` | Body `{action?, position?, shuffle_lobby_music?}` → `{party}` (host/shared playback control + lobby-music shuffle) | ApiTask + WatchParty/VideoPlayer |
| 76 | `POST /api/player/parties/{partyId}/chat` | Body `{kind, body}` → `{message: WatchPartyMessage{id, profile_id, profile?, kind ("chat"\|"reaction"\|"system"), body, created_at (epoch sec as double), you}}`. ⚠ Chat text entry — flag F7. | ApiTask + WatchParty/VideoPlayer |
| 77 | `DELETE /api/player/parties/{partyId}` | — (host ends/deletes party) | ApiTask + WatchParty |

There is **no WebSocket anywhere** in the Android app: presence and party state are
HTTP-polled. That is good news for Roku (no socket layer needed) — poll intervals live in
the screens/coordinator, e.g. `PlayerShell.kt` presence refresh and the party polling in
`VideoPlayerOverlay.kt`.

### 3.12 Calendar — `PlayerApiClient.kt`, `CalendarScreen.kt`

| # | Method & path | Response | Roku owner |
|---|---|---|---|
| 78 | `GET /api/video/calendar?start={yyyy-MM-dd}&days={n=14}&scope={all}` | `VideoCalendarResponse{today, start, end, days, episodes: [CalendarEpisode], movies: [CalendarMovie]}`. `CalendarEpisode` is loosely typed: `id` and the `has_still`/`show_has_backdrop` flags arrive as string-or-bool primitives; fields incl. `show_id, show_title, show_tmdb_id/tmdb_id, season_number, episode_number, title, air_date, airs_time?, network?, still_url?, backdrop_url?, poster_url?, overview?, runtime_minutes?, rating?, show_year?, show_status?, not_in_library, acq, progress?`. `CalendarMovie{id?, movie_id?, tmdb_id, title, year?, date?/release_date?/event_date?, type?/event_kind?, poster_url?, library_id?, acq, progress?}` with client-side effective-date/type/id resolution. | Models + Calendar |
| 79 | `GET /api/video/calendar/followed?start=&days=` | `{episodes: [CalendarEpisode]}` | ApiTask + Calendar |

Calendar items with `not_in_library` / no `library_id` route into the request flow (#64/#65).

### 3.13 Artwork — `PlayerArtwork.kt` (+ inline paths in screens)

All artwork is plain `GET` image URLs (loaded by Coil on Android; `Poster` nodes on Roku),
built by `PlayerArtwork(base)` and by `resolve()` for server-supplied relative paths.

| # | URL pattern | Default size | Notes |
|---|---|---|---|
| 80 | `GET /api/video/poster/movie/{id}?w=` | 342 | |
| 81 | `GET /api/video/poster/show/{id}?w=` | 342 | |
| 82 | `GET /api/video/poster/season/{id}?w=` | 342 | `id` is the season id |
| 83 | `GET /api/video/poster/episode/{id}?w=` | 500 | Episode still |
| 84 | `GET /api/video/backdrop/movie/{id}?w=` | 1280 | |
| 85 | `GET /api/video/backdrop/show/{id}?w=` | 1280 | |
| 86 | `GET /api/library/v2/artwork/album/{albumId}?size=thumb` | thumb | Also the fallback for track artwork (via album id) |
| 87 | `GET /api/audiobooks/library/{asin}/cover` | — | |
| 88 | `GET /api/profiles/{profileId}/avatar` | — | |
| 89 | `GET /api/video/artwork/show/{id}/poster` and `…/backdrop`; `GET /api/video/artwork/movie/{id}/poster` and `…/backdrop` | — | ⚠ **Second, different artwork scheme** used inline in `MoviesAndTvScreens.kt` (watchlist meta) and `WatchPartyAndWatchingScreen.kt` (party meta) — not in `PlayerArtwork.kt`. Reproduce both. |
| 90 | External: `https://i.ytimg.com/vi/{youtubeId}/mqdefault.jpg`; `https://image.tmdb.org/t/p/w342{path}` for bare TMDB image paths | — | `resolve()` rules: absolute URLs pass through; `//…` → `https:`; `/api/…` and `/static/…` are prefixed with `{base}`; bare image paths (`.jpg/.png/.webp`) go to TMDB; `/api/library/v2/artwork/…` without `size=` gets `size=thumb` appended. `HomeScreen.kt` explicitly drops artwork containing `/api/image-proxy`. |

⚠ Artwork requests on Android inherit the pinned/authenticated OkHttp stack through Coil's
configuration in this app (`PlayerImageLoader.kt`); whether the server requires auth on
artwork paths is a server question the Roku port must answer early, because Roku `Poster`
nodes cannot attach a Bearer header (flag F11).

### 3.14 Settings & device-local prefs — `PlayerApiClient.kt`, `SettingsScreen.kt`, `PlayerDevicePrefs.kt`

Server-side settings (shared across clients):

| # | Method & path | Body / response: `PlayerSettings` | Roku owner |
|---|---|---|---|
| 91 | `GET /api/player/settings` | `{settings: PlayerSettings{share_activity (true), autoplay_next (true), still_watching_after (3 episodes), show_movie_ratings (false), show_tv_episode_count (true), show_year_on_cards (true)}}` (defaults in parentheses) | ApiTask + Settings |
| 92 | `PUT /api/player/settings` | Full `PlayerSettings` body → `{settings}` | ApiTask + Settings |

Device-local prefs (**no endpoint**; Android `SharedPreferences`, Roku registry) —
`DeviceDisplayPrefs`: `video_quality` (`auto/original/1080p/720p/480p`), `picture_fit`
(`fit/fill/stretch`), `brightness` (0.15–1.0, ⚠ implemented as a black-overlay alpha, which
*is* reproducible on Roku), `background_trailers` (bool, ⚠ F5), `subtitle_size`
(`small/medium/large`), `subtitle_box` (bool), `music_visual`
(`aurora/bars/wave/pulse/ambient/off`, ⚠ F5), `crossfade_seconds` (0–12, ⚠ F5),
`smart_album_gapless` (bool), `prefetch_count` (0/3/5/10, ⚠ F5).
Roku owner: `DevicePrefs.brs`. Several of these are settings-UI parity items whose playback
effect cannot be reproduced on Roku — they should still exist in the UI inventory so the
cut is Boulder's call, not an accident.

### 3.15 Downloads & Admin — `PlayerApiClient.kt`, `OfflineDownloadManager.kt`, `DownloadsAndAdminScreens.kt`

Server-side download ledger (this part is portable):

| # | Method & path | Request / response | Roku owner |
|---|---|---|---|
| 93 | `GET /api/player/downloads?include_removed=1` (param optional) | `MyDownloadsResponse{success, allow_downloads, max_items, is_admin, downloads: [PlayerDownloadRow{id, profile_id, profile_name?, device_id, device_name, item_type, item_id, title, subtitle?, artwork?, quality, size_bytes, status, downloaded_at, removed_at?}]}` | ApiTask + Downloads |
| 94 | `POST /api/player/downloads` | Body `{item_type, item_id, title, subtitle?, artwork?, device_id ("android"), device_name (Build.MODEL), quality, size_bytes}` — log a completed offline download. Roku would send `device_id: "roku"`-style values if the feature existed. | ApiTask + Downloads |
| 95 | `POST /api/player/downloads/removed` | Body `{item_type, item_id, device_id}` | ApiTask + Downloads |
| 96 | `GET /api/player/admin/users?profile_id=&item_type=&status=` (all optional) | `AdminUsersOverview{success, users: [AdminUserSummary{id, name, is_admin, avatar_color?, allow_downloads, max_items, active_downloads, removed_downloads, active_bytes, active_devices, last_download_at?}], downloads: [PlayerDownloadRow], totals{active_downloads, removed_downloads, active_bytes}}` | ApiTask + AdminUsers |
| 97 | `PUT /api/player/admin/users/{profileId}/downloads` | Body `{allow_downloads, max_items}` | ApiTask + AdminUsers |

⚠ **The actual offline-download engine has no Roku equivalent (flag F13).**
`OfflineDownloadManager.kt` downloads media files into app-private storage, keeps a JSON
manifest + a pending-removals queue for offline deletes, and plays files locally.
`DownloadsAndAdminScreens.kt` also deletes local files. Roku channels get a small,
size-capped `cachefs:`/registry allowance and no general persistent media store; a Roku
"Downloads" screen can at most mirror the server ledger (#93) read-only.

---

## 4. Screen → endpoint map

Derived from call sites in each screen file (TV destinations from `PlayerDestination.kt`).
"Catalog" = the cached video catalog (#2); "Stream" = #7/#9.

| Screen (Android file) | Endpoints used |
|---|---|
| **Home** (`HomeScreen.kt`, `HomeEditorSheet.kt`) | #1 continue, #2 catalog, #3/#4 home-layout (+reset via Settings flow), #6 logos, #40 playlists, #33/#35 music rails, #51 podcasts, #53 audiobooks, #58/#59/#60 watchlist add/remove, Stream for hero/background trailers (⚠ F5). HomeEditor itself is pure UI over #3/#4 data. |
| **Movies / TV browse + Search** (`VideoBrowseScreens.kt`, `GuideWatchlistWatchingScreens.kt` parts) | #2 catalog only — all filtering/sorting/search client-side; #58 watchlist for card state. |
| **Movie detail** (`MoviesAndTvScreens.kt`) | #26 detail, #28 extras, #30 person (via cast), #61/#62/#63 notes, #58/#59/#60 watchlist, #71/#73 create party, #64/#65 request (for unowned extras), Stream/#9 play. |
| **Show / Episode detail** (`MoviesAndTvScreens.kt`) | #27 detail, #28 extras, #29 episode extra, #30 person, notes, watchlist, party create, request, Stream. |
| **Person detail** (`VideoDiscoveryAndIssues.kt`, `MoviesAndTvScreens.kt`) | #30 person; credits route to #26/#27 by `library_id` or to #65 request when unowned. |
| **Discovery / Collections** (`VideoDiscoveryAndIssues.kt`) | #2 catalog, #31 collections, #30 person, #32 submit issue. |
| **Music home** (`MusicHomeScreen.kt` — standalone activity-level screen) | #38 recent tracks, #39 search tracks, #40 playlists, #8 track stream, #10 progress. ⚠ This screen uses `MusicApiClient`, not `PlayerApiClient`; Roku needs both track-list endpoints (#38/#39) even though the main Music screen uses the v2 library below. |
| **Music (Artists/Albums/Songs/Playlists/Discover)** (`MusicScreens.kt`) | #33–#37 library v2, #40/#41 playlists, #42/#43 discover, #48 music channels, #66 request-track, Stream. |
| **Track actions / context menus** (`MusicTrackActions.kt`, `MediaContextMenu.kt`) | #44 like, #45 unlike, #46 add-to-playlist, #40/#41 playlist pickers, #36 album detail, #59/#60 watchlist, #11 remove progress, offline download actions (⚠ F13). |
| **Now Playing (audio)** (`AudioNowPlayingSheet.kt`, `PlaybackCoordinator.kt`) | #47 lyrics, #10 progress, #12/#13 presence, Stream; queue/speed/crossfade are local (⚠ F5). |
| **Video player** (`VideoPlayerOverlay.kt`) | #9 transcode / #7 stream, #10 progress, #12 presence (via coordinator), #67/#68 subtitles search+download, #72 party poll, #76 party chat, #75 party state; audio-track/subtitle-track selection and speed (0.75–2.0×) are ExoPlayer-local (⚠ F14). |
| **YouTube** (`YouTubePodcastAudiobookScreens.kt`) | #49 overview, #50 channel, Stream (downloaded videos), watchlist via context menu. |
| **Podcasts** (same file) | #51 subs, #52 show, Stream, #1 continue for resume. |
| **Audiobooks** (same file) | #53 library, #87 cover, Stream, #1 continue. |
| **Guide** (`GuideScreen.kt`) | #54b saved channels, #55 lineup, #56/#57 favorites, #2 catalog, #40/#41 playlists, #48 music channels, #37 songs (pool building), Stream on tune-in; schedule generated locally (⚠ F8). |
| **Watchlist** (`GuideWatchlistWatchingScreens.kt`) | #58 watchlist, #60 remove, plus catalog/library lookups (#2, #33, #35, #37, #51, #53) to hydrate rows, Stream. |
| **Watching Now** (`WatchPartyAndWatchingScreen.kt`) | #69 presence, #70 together, #2 catalog (for title art), Stream/jump-in. |
| **Watch Parties** (`WatchPartyAndWatchingScreen.kt`, `VideoPlayerOverlay.kt`) | #71–#77 all party endpoints. |
| **Calendar** (`CalendarScreen.kt`) | #78 calendar, #79 followed, #64/#65 request options+request. |
| **Settings** (`SettingsScreen.kt`) | #91/#92 player settings, §3.14 device prefs (local), server/profile/fingerprint display from the vault, unpair (local only — deletes the vault record; no server call in the client). Profile switching lives in `PlayerShell.kt`: #20, #22, #24, #25, plus #93 downloads gate (`fetchMyDownloads`) and #69 presence. |
| **Downloads** (`DownloadsAndAdminScreens.kt`, `OfflineDownloadManager.kt`) | #93–#95 ledger + local engine (⚠ F13). |
| **Admin Users** (`DownloadsAndAdminScreens.kt`) | #96 users overview, #97 set download permission. |
| **Pairing** (`feature/pairing/PairingScreen.kt`, `PairingViewModel.kt` — outside the `player/` folder, included for completeness) | #15/#16 rendezvous, #17–#19 admit, then #20 profile/address confirmation. ⚠ F2/F6/F7. |
| **Cast** (`CastManager.kt`) | #14 cast-token + Google Cast SDK. ⚠ F4 — no Roku port; the token endpoint itself is the only reusable piece. |

---

## 5. Models that matter (field reference)

All from `PlayerModels.kt` unless noted. `?` = nullable/omittable on the wire.

### 5.1 Shared

- `ProgressMeta{title?, subtitle?, artwork?, backdrop?, href?, parent_id?, parent_title?}` —
  embedded in progress, watchlist, presence, parties. Artwork/backdrop are usually relative
  `/api/video/artwork/…` paths (see #89) needing `PlayerArtwork.resolve` treatment.
- `PlaybackProgressRequest` — §3.3 #10 (defined in `MusicModels.kt`).
- `MusicApiResult` — Success / DeviceRevoked (401) / Error(message).

### 5.2 Catalog

- `CatalogMovie{id, title, year?, runtime_seconds?, content_rating?, rating?, genres[],
  added_at?, has_poster, has_backdrop, studio?, tmdb_id?, collection_id?, collection?}`
- `CatalogShow{…movie-like fields…, network?, episode_count, tmdb_id?, episodes: [raw arrays]}`
- `CatalogRecentEpisode{id, show_id, show_title, season_number, episode_number, title?,
  has_still, added_at?, runtime_seconds?}`
- `CatalogYoutube{id, youtube_id, title, duration_seconds?, published_at?, thumbnail_url?,
  channel_id?, channel_title?, added_at?}`

### 5.3 Detail

- `MovieDetail`, `ShowDetail`, `DetailSeason`, `DetailEpisode`, `CastMember`, `CrewMember`,
  `TitleExtras`, `ExtraTitle`, `FranchiseCollection`, `EpisodeExtra`, `PersonDetail`,
  `PersonCredit`, `StudioCollection` — fields in §3.6. Note `ExtraTitle.year` and
  `PersonCredit.year` are **string-or-number** primitives; Roku parsing must accept both.

### 5.4 Music

- `LibArtist`, `LibAlbum`, `LibArtistDetail{…, about{bio?, tags[]}, albums[], eps[],
  singles[]}`, `LibAlbumDetail{…, primary_artist{id?, name}, tracks[LibTrack]}`,
  `LibTrack` (ownership rule §3.7 #36), `LibSong`, `MusicPlaylist` / `PlaylistDetail` /
  `PlaylistTrackItem`, `SongRefPayload`, `DiscoverPlaylistSummary`,
  `DiscoverPlaylistDetail{key, name, blurb?, songs[]}`, `MusicChannel` / `MusicChannelTrack`
  (§3.7 #48), `SoulSyncTrackDto`/`MusicTrack` (§3.7 #38, `MusicModels.kt`),
  `LyricsResponse{synced?, plain?, lyrics?}`.

### 5.5 Social / Guide / Parties

- `WatchlistItem{item_type, item_id, meta?, added_at?}`
- `WatchingSession`, `PresenceResponse{sessions[], sharing}`, `TogetherTitle`,
  `TogetherPlace` — §3.11 #69/#70.
- `WatchParty{id, host_profile_id, host_profile?, is_host, is_member, can_control, title,
  item_type, item_id, meta?, show_id?, status ("scheduled"|"lobby"|"playing"|"paused"|
  "ended"), scheduled_for?, control_mode, live_position, lobby_track{track_id, title,
  artist, album_id?, artwork?, duration_ms?, live_position}?, members[{profile_id, profile?,
  status, ready, is_host, you}], member_count, ready_count, messages[WatchPartyMessage]}`
- `GuideChannel`, `SavedGuideChannel{id, scope ("server"|"mine"), spec}`,
  `GuideChannelSpec` (§3.9 #54), `GuideLineupEntry{channel_id, hidden, name?}`.

### 5.6 Settings / Home layout / Devices / Downloads

- `PlayerSettings` — §3.14 #91.
- `HomeLayout{version, billboard, rows: [LayoutRow{id, style ("standard"|"large"|"wide"|
  "ranked"), on}]}`; default rows: `continue, watchlist, new-episodes, top-rated,
  recent-movies, recent-shows, recent-music, youtube, podcasts, audiobooks`.
  `HomeLayoutResponse{layout, catalog{version, rows: [RowDef{id, label, hint, styles[],
  style, on}]}, shared}`.
- `DeviceProfileInfo{id, name, avatar_color?, avatar_url?, is_admin, needs?, active}` —
  one model reused across #20/#22/#24/#25 with different subsets populated.
- `PlayerDownloadRow`, `MyDownloadsResponse`, `AdminUserSummary`, `AdminUsersOverview` —
  §3.15.
- `CastTokenResponse`, `SubtitleCandidate{candidate_id, provider, title, score, hash_match,
  download_count, language, hi, forced}`, `VideoRequestModes{movie, show}` — §3.3/§3.10.
- `PlayerNote{id, body, created_at?}`, `CalendarEpisode`, `CalendarMovie` — §3.10/§3.12.

---

## 6. Flags — no obvious Roku equivalent / wire traps

| Flag | Item | Detail |
|---|---|---|
| F1 | **Cert pinning + Bearer on media/artwork** | Android pins the leaf cert SHA-256 and injects Bearer on *every* request incl. streams and images. Roku `roUrlTransfer` supports `SetCertificatesFile` (custom CA bundle) and header fields for discrete transfers, but the `Video`/`Audio` nodes and `Poster` nodes do not offer an OkHttp-interceptor equivalent. The port needs a server-side answer (self-signed CA bundle shipped in the channel? token-in-URL like `cast-token`'s `stream_url`?) before playback/artwork can be called 1:1. **Blocker-class.** |
| F2 | **HPKE / X25519 / ChaCha20-Poly1305 / Ed25519** | No BrightScript natives. Pure-BrightScript implementations + the existing conformance vectors are the only path (§3.4). |
| F3 | **Encrypted credential storage** | Android Keystore AES-256-GCM vault → Roku registry is per-channel but plaintext. Device token + cert fingerprint storage policy is a decision for Boulder. |
| F4 | **Google Cast** | `CastManager.kt` (924 lines) is GMS Cast + MediaRouter — meaningless on Roku. Only `POST /api/player/cast-token` (#14) is reusable, and ironically it is also the precedent for token-bearing stream URLs (see F1). |
| F5 | **Background/ambient playback features** | Background `MediaSessionService`, dual-player crossfade, lookahead prefetch cache, background trailers behind Home, generated music visuals (aurora/spectrum/…) — Roku closes channel playback with the channel, has one `Video` node and one `Audio` node, and exposes no audio-analysis/FFT API. Settings for these exist (§3.14) but their effects mostly cannot follow. |
| F6 | **`platform: "android"` in redeem** | #17 hardcodes the platform string. Roku must send something else; server tolerance unknown from client code. |
| F7 | **Text entry** | Notes (#62), party chat (#76), issue reports (#32), search, PIN/password profile switch (#25): Android uses a real keyboard. Roku offers only the on-screen `KeyboardDialog`/mini-keyboard — functional but slow; UX parity is impossible, feature parity is not. |
| F8 | **Guide schedule bit-exactness** | FNV-1a + mulberry32 + Fisher-Yates must match desktop/Android exactly (§3.9). BrightScript `Integer` is signed 32-bit and bitwise ops on it sign-extend; plan on `LongInteger`/double-based emulation and test vectors taken from `GuideScreen.kt` outputs. |
| F9 | **Form-style URL encoding** | Android builds several path segments and the discover key with `URLEncoder` (space → `+`, form semantics) in `encodeSeg` (#43, #72–#77). `roUrlTransfer.Escape()` is RFC 3986-style (`%20`). Mismatches will 404 or mis-key; each call site must be checked against the server. |
| F10 | **Image pipeline** | Coil gives resizing, memory/disk cache, and crossfade. Roku `Poster` nodes take a URL + size hints only; large catalog rails will need a `cachefs:` pre-fetch strategy in `ArtworkLoader` or accept slower first paint. |
| F11 | **Artwork auth** | See F1 — if artwork endpoints require the Bearer token, `Poster` nodes cannot load them directly at all. Verify against the server first. |
| F12 | **Synced lyrics** | Doable (parse + timer-driven label), but there is no Roku text-sync primitive; it is new code, not a port of a platform feature. |
| F13 | **Offline downloads** | §3.15 — ledger endpoints port; the engine and local playback do not. Roku storage quotas make movie/episode downloads a non-starter. Downloads screen = read-only ledger at best. |
| F14 | **Playback speed & track selection** | Android sets ExoPlayer speed 0.75–2.0× and picks audio/subtitle tracks freely. Roku `Video` node supports caption/audio track selection from its available-track lists but offers no general playback-rate control for streamed content; audio speed in Now Playing has the same problem. |
| F15 | **Brightness pref** | Not a flag for feasibility — Android implements it as a dimming overlay, which Roku *can* copy — but it must not be implemented as a (nonexistent) Roku display-brightness API. |
| F16 | **Guide channels parse (a)** | `fetchGuideChannels` (#54a) has no screen call site; do not port blindly — confirm with the server whether the simplified `channels` array still exists alongside `server`/`mine`. |
| F17 | **Two artwork schemes** | `/api/video/poster|backdrop/…` (#80–#85) vs `/api/video/artwork/…` (#89) both occur; dropping either breaks watchlist/party art. |
| F18 | **Loose typing throughout** | String-or-number ids (`MusicPlaylist.id`, `SoulSyncTrackDto.id`, calendar `id`), string-or-bool flags (`CalendarEpisode.has_still`), dual field spellings (presence `position` vs `position_seconds`; music-channel `count` vs `track_count`). BrightScript AA access must normalise all of these in `Models.brs`, not per screen. |

---

## 7. What is *not* in the API surface (checked, absent)

- No WebSocket / SSE anywhere in the clients or screens — presence and parties are polled.
- No MetaSync / SIN calls (per repo README and a full-text search of the app sources).
- No server call for unpairing (local vault deletion only).
- No Guide reminder, Guide channel-create, or playlist-create/delete endpoints in the
  clients: guide channels are derived client-side from specs; playlists are read + appended
  to (#46) but never created, renamed, or deleted by the Android app.
- No search endpoint: all search is client-side over #2/#33/#35/#37/#39.

*End of inventory. Prepared from the Android sources listed at the top; no code was changed.*
