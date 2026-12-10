# Page study — Music detail (artist + album, the TV "Cinema" pages)

Orientation for the port. The Android code governs; where this study
and the code disagree, the code wins. Base: Android main
`dece11dcae117ae8aa5eea50adb793068583615a` (app 0.8.4).

## Android sources

- `android/app/.../player/CinemaMusicDetailScreens.kt` —
  `CinemaArtistDetailScreen`, `CinemaAlbumDetailScreen`,
  `CinemaDiscographyRail`, `ArtistStatTile`, the seed skeletons.
  PlayerShell routes `ArtistDetail` → `CinemaArtistDetailScreen`
  and `AlbumDetail` → `CinemaAlbumDetailScreen` for every form
  factor; the `MusicScreens.kt` detail composables of the same
  names are the phone pages and are NOT what TV shows.
- `android/app/.../player/AlbumMoreRows.kt` — the album page's
  "On your playlists" / "You might also like" rails and
  `AlbumMoreRules.playlistLine`.
- `android/app/.../player/MusicTrackActions.kt` — the track rows'
  like hearts (`LikedTracksState`, `TrackRowActionIcons`).
- `android/core/player/.../PlayerApiClient.kt` — endpoints (below);
  `PlayerModels.kt` — `LibArtistDetail`, `LibAlbumDetail`,
  `LibTrack` (`isOwned`, `displayTitle`, `isRequestable`),
  `ArtistTopTrack`, `ArtistListeningStats`, `AlbumMore`.

Seeds: both destinations carry a seed (`ArtistSeed{name,
imageUrl}`, `AlbumSeed{title, artist, artUrl, year, trackCount}`)
so the page paints instantly; the Roku port paints the seed title
and art in its loading group (the Android shimmer skeletons are
not ported — same standing note as the video detail's loading
group).

## Artist page

Loads in parallel: `fetchArtistDetail(id)`, `fetchArtistTopTracks
(id, 10)`, `fetchArtistYourPlays(id)`. When the detail lands, a
"Fans Also Like" rail is computed: the first non-blank genre of
`genres + about.tags` → `fetchAlbums(genre, 32, 1)` filtered to
other artists (`artistId != id` and name differs case-insensitively),
distinct by `artistId ?: id`, take 14.

Hero (TV split row): a 144dp circular portrait — resolved
`imageUrl ?: remoteImageUrl`, else the first release's art, else
the artist's album-artwork URL — an "ARTIST" eyebrow, the name
(30sp), and the release summary: "N Album(s) · N EP(s) · N
Single(s) · 1.23 GB" (parts dropped at zero; size = `fmtMusicBytes`:
MB below 1024 MB as "N MB", else "N.NN GB"). Genre chips (first 4)
plus the style chip; genre chips open `SearchQuery(genre)` (Search
is a later milestone; the chips route to the stub).

Buttons: **Play Top** (primary), **Shuffle**, **Artist Radio**,
then the group download button (the downloads subsystem — not
ported on Roku yet; omitted with the same standing TODO the video
pages carry for downloads).

- Play Top / Shuffle: play the top tracks as playables
  (subtitle = track artist or the artist's name; art = resolved
  track image, else the track's album art, else the hero art;
  parent = album id). Shuffle plays the shuffled list. With no
  top tracks, fall back to the first owned release (albums + EPs +
  singles with `tracksPresent > 0 || trackCount > 0`): fetch its
  album detail and play its owned tracks (subtitle = the artist's
  name, art = the album cover).
- Artist Radio: the top tracks plus, for up to 4 "Fans Also Like"
  albums, the first 3 owned tracks of each album detail;
  de-duplicated by item id, shuffled, played.

Sections, in order:

1. **"You & <name>"** — only when `yourPlays.playCount > 0`:
   "Last played <yyyy-mm-dd>" (first 10 chars of `last_played`),
   stat tiles TOTAL PLAYS / LAST 30 DAYS / YOUR RANK "#rank /
   artistsPlayed", and a 12-month bar chart (each month's plays
   over the max month, clamped 0.08..1; month label = the last
   two chars of `yyyy-mm`, current year first).
2. **Popular Tracks** — the top tracks, take 8, ranked rows:
   rank number (an equalizer glyph while the track is the active
   one — Roku has no playback coordinator yet, so the active state
   never shows), 38dp art, title, "album · N plays", duration
   (`fmtMusicDuration(durationMs)`), the like heart. A click plays
   from that track through the rest of the top tracks.
3. **Discography rails** — "Albums", "EPs", "Singles", "Appears
   On", each with its count, tiles 162dp wide, subtitle "year ·
   N tracks"; a click opens that album (with a seed).
4. **Fans Also Like · In Your Library** — only with ≥ 2 albums:
   tile title = the album's artist (or its title), subtitle = the
   album's title; a click opens the artist when an artist id
   exists, else the album.
5. **About <name>** — when a bio, label, mood, or tags exist:
   bio = `about.bio ?: summary`, 4 lines collapsed with "Read
   full biography" / "Show less" when longer than 180 chars;
   tag chips = `about.tags + [mood, label]`, trimmed, non-blank,
   distinct by lowercase, take 8, shown as "#tag", opening
   `SearchQuery(tag)`.

Missing artist → "Artist not found." (an empty box; no retry).

## Album page

Loads `fetchAlbumDetail(id, resolve = true)`; while the answer's
`tracklistSync.status == "pending"` (case-insensitive) it refetches
(resolve = true) every 2 s, up to 60 s. `fetchAlbumMore(id)` loads
separately. When the detail lands, "More by <artist>" is computed
from the primary artist: `fetchArtistDetail(artistId)` → albums +
EPs minus this album, distinct by id, take 16.

Hero (TV): a 168dp cover (`resolve(imageUrl)` else the album's
artwork URL), the title (28sp), the artist's name as a focusable
link to the artist page, and the meta line: capitalized album
type, year, "playable/total tracks" (or "total tracks" when all
are playable), total runtime (`fmtAlbumTotalRuntime`: per-track
durations normalized — raw > 10000 reads as ms — summed; "Hh Mm"
or "N min"), total size. Chips: the audio badge (below), the
label, the first 3 genres (→ `SearchQuery`).

Buttons: **Play Album** (primary; only when a playable track
exists), **Shuffle**, the rate pill (the ratings subsystem — not
ported; omitted, marked), **Artist** (when the artist id is
known), **Get Missing (N)** / "Requesting…" (when unrequested
missing tracks exist — see Requests).

Tracklist: header "N song(s)" + the group download button (not
ported), then the tracks in server order with disc headers: disc
headers show when the tracks carry > 1 distinct non-null disc
number; a header "DISC n" appears at index 0 and whenever a
track's disc number differs from the previous track's (the raw
value, null included). A row: the track number (`trackNumber ?:
position`), title (`displayTitle`: the title, else "Track
<trackNumber ?: position>" when blank or the literal "null"),
an "E" pill when explicit, a format pill (the file's format,
uppercase), the like heart + ⋯ when owned, the duration. A click
on an owned track plays from it through the playable tracks. The
page can open scrolled to `highlightTrackId` (the shell's
navigation carries it; the Roku page focuses that row).

`LibTrack.isOwned` = `id != null && !isMissing && fileStatus !=
"missing" (case-insensitive) && (file != null || fileCount > 0 ||
serverTrackId non-blank)`. Playable = owned.

Audio badge: from the tracks' file objects — the most common
non-blank format (uppercase); the average of bitrates > 0; the
chip text is "FORMAT · N kbps" (bitrate > 10000 → integer
`bitrate / 1000` kbps), prefixed "LOSSLESS · " (accent color)
when the format is FLAC/ALAC/WAV/AIFF/DSD.

**About This Release** — when any of label / release date / style /
mood / audio badge exists: tiles RECORD LABEL, RELEASED
(`releaseDate ?: year`), AUDIO FORMAT (the badge text), STYLE &
MOOD ("style · mood").

**More rails** (from `fetchAlbumMore`): "On your playlists"
(featured_on; subtitle from `AlbumMoreRules.playlistLine`:
matched ≤ 0 → "1 song"/"N songs" by total; matched == 1 → "1 song
from it"; else "N songs from it"; a click opens the playlist) and
"You might also like" (similar_albums; title or "Untitled album";
subtitle "artist · year" or the reason; a click opens the album
with a seed whose art is the album's cover URL). Then "More by
<artist>" (a discography rail). The reviews section is the
ratings subsystem — not ported, marked.

### Requests (missing tracks)

A requestable track = not owned and has a real title. Each missing
track's state is keyed `"<track id>"` or `"m-<index>"`: sending /
wishlist / requested / owned / error, with badges "Requesting…" /
"In Wishlist" / "Requested" / "Owned" / "Request". **Get Missing
(N)** requests every unrequested missing track at once. The call
is `POST /api/player/music/request-track` with the full
`MusicTrackRequestPayload` (title, artist = the primary artist's
name or "Unknown Artist", album, album_id, artist_id, track_id,
track_number = `trackNumber ?: position`, disc_number =
`discNumber ?: 1`, duration_ms = the raw duration, year,
image_url; nulls serialized). The answer maps: `success &&
skipped` → Owned; `success` → Requested when `mode == "ask"`,
else Wishlist; otherwise Error with `message ?: error ?:
"Could not request track (HTTP <code>)"`.

## Endpoints (PlayerApiClient call sites)

- `GET /api/library/v2/artists/<id>` — `fetchArtistDetail`
  (envelope `{artist}`; a null artist is an error "Artist not
  found").
- `GET /api/library/v2/albums/<id>[?resolve=1]` —
  `fetchAlbumDetail` (envelope `{album}`; a blank title becomes
  "Untitled album"; null → error "Album not found").
- `GET /api/player/music/artist/<id>/top?limit=10` —
  `fetchArtistTopTracks` (root `tracks`; a track needs an id
  (`track_id ?: id`) and a non-blank title (`title ?: name`)).
- `GET /api/library/v2/artists/<id>/your-plays` —
  `fetchArtistYourPlays` (root `listening`; absent → null).
- `GET /api/player/music/album/<id>/more?limit=12` —
  `fetchAlbumMore` (`{featured_on, similar_albums}`).
- `POST /api/player/music/request-track` — `requestMusicTrack`.
- Likes: `POST /api/user-playlists/liked` /
  `POST /api/user-playlists/liked/remove` (see music.md).
- Stream URL: `<base>/api/player/stream/track/<id>`; album art:
  `<base>/api/library/v2/artwork/album/<id>?size=thumb`.

Durations: `LibTrack.duration` and `LibSong.duration` are lenient
longs (a number, a float, or a string — "320kbps" reads its leading
number; anything else reads as absent). Display normalizes: raw
> 10000 is milliseconds, else seconds.
