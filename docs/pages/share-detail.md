# Page study — Share detail ("Sent to you" card)

Orientation for the port. The Android code governs; where this study
and the code disagree, the code wins. Base: Android main
`dece11dcae117ae8aa5eea50adb793068583615a` (app 0.8.4).

## Android sources

- `android/app/.../player/SocialScreens.kt` — `ShareDetailScreen`,
  `playShare`, `sharePage`, `BigButton`, `ShareInbox`.
- `android/app/.../player/Social.kt` — `SocialHub` (the
  `/api/player/social` home + `enabled`), `ReactionTray`,
  `SocialEmojis`, `formatMoment`, `ageOf`, `PersonAvatar`.
- `android/core/player/.../SocialModels.kt` — `Share`,
  `SharePerson`, `SocialHome`, envelopes.
- `android/core/player/.../PlayerApiClient.kt` — `fetchShare`,
  `replyToShare`, `hideShare`, `fetchSocial`, `fetchShareInbox`.
- `android/app/.../player/PlayerShell.kt:2785` — the destination
  switch wires `onPlay = playShare(...)` and Back to the system
  back dispatcher (Home when there's no dispatcher).

## Who routes here

- A notification / deep link whose route is `/player/shares/<id>`
  (NotificationRoutes: `"shares" -> ShareDetail(id)`, falling back
  to Home when the id doesn't parse). **The Roku port's
  NotificationRoutes already produces this destination** — today
  it lands on the shell's stub.
- Home's "Sent to you" row (`SentToYouRow`) — the shares inbox.
  That row isn't built in the Roku port yet (the Home milestone
  left the shares shelves unrendered), so in the port the
  notification route is the live entry.
- Nothing in the pairing-link module is share-shaped; a share
  link opened outside the app is a web URL, not a pairing input.

## Where the data comes from

| Call | Endpoint | Notes |
| --- | --- | --- |
| The share | `GET /api/player/social/share/{id}` | envelope `{share, mine}` |
| Social home | `GET /api/player/social` | `SocialHub.ensure` — fetched once; `enabled` gates the reply tray |
| Reply | `POST /api/player/social/share/{id}/reply` body `{emoji}` | answer is the updated share envelope |
| Hide | `DELETE /api/player/social/share/{id}` | then Back |
| Inbox refresh | `GET /api/player/social/inbox` | fired on open; feeds Home's row + badge only |

`fetchShare` failure shapes: an HTTP error (the share is gone)
→ **"This isn't here any more."**; anything else (unreachable)
→ **"Couldn't open it."**. A revocation 401 unpairs like every
screen. While loading, a spinner; the card fades/slides in on
arrival (520ms — the port does not animate entrances anywhere).

`Share` (SocialModels.kt:83): `id`, `from_profile`, `to_profile`,
`item_type`, `item_id` (string), `parent_id`, `title`,
`subtitle`, `artwork`, `at` (seconds, Double, nullable),
`message` (default ""), `emoji` (an emoji **id**, nullable),
`created_at` (epoch seconds), `seen`, `opened`, `finished`,
`reply_emoji`, `from` / `to` (`SharePerson {name, avatar_url,
avatar_color}` — check the model when porting), `link`.

## The card

Centered column, max 980dp wide on TV, over the share's
artwork blurred dark as a backdrop (the port renders the art
with the usual dark overlays instead — no blur on Roku;
marked). A round back-arrow button sits top-left (the system
Back does the same job).

1. **Who row**: the other person's avatar (40dp) + two lines.
   When `mine` (this profile sent it): the *recipient* is
   shown — "You sent <to.name, or 'them'>" — else "<from.name,
   or 'Someone'> sent you". Under it, `ageOf(created_at)`:
   < 60s "just now"; < 1h "<N>m ago"; < 1d "<N>h ago"; < 7d
   "<N>d ago"; else "MMM d".
2. **The picture**: 16:9, max 520dp wide, rounded. When `at`
   is set, a moment chip sits bottom-left: a clock glyph +
   `formatMoment(at)` ("3:07", "1:02:03" — seconds truncated,
   clamped ≥ 0). The sender's reaction emoji floats on the
   top-right corner (an animated Noto emoji at 72dp; the port
   renders the emoji's unicode glyph — no animated assets on
   Roku; marked).
3. **Title** (34sp on TV, ≤ 2 lines), then **subtitle** when
   non-blank.
4. **The note**: when `message` is non-blank, a speech-bubble
   card with the message in curly quotes: “<message>”.
5. **Buttons row** (the Play button takes initial focus on TV):
   - Primary: for shows and albums it doesn't play — the
     label is **"Open"**. Otherwise, with a moment: **"Play
     from <formatMoment(at)>"**; without: **"Play"**.
   - **"From the start"** — only when `at` is set.
   - **"Details"** — only when `sharePage` gives a page and
     the type isn't show/album (those already open their page
     via the primary button).
6. **Under the buttons**:
   - When `mine`: the state line — "Seen" or "Not seen yet",
     plus " · Started" when opened, " · Watched" when
     finished. When there's a reply emoji: "They reacted"
     + the emoji (28dp).
   - When not mine **and social is enabled**: "Send something
     back" label, the **reaction tray**, then a "Take it off
     my list" row (hide → Back).

## playShare (activation)

`sharePage(s)` first: movie → MovieDetail(id); show →
ShowDetail(id); episode → EpisodeDetail(show = parent_id,
episode = item_id) when both parse; album → AlbumDetail(id);
track → AlbumDetail(parent_id, highlight = item_id); audiobook
→ the Audiobooks destination; podcast_episode → the Podcasts
destination; anything else → no page.

- itemType show / album → navigate to the page, never play.
- audiobook / podcast_episode → navigate to the page when one
  exists (it always does: the hub destinations).
- Everything else builds a playable: isVideo = itemType !=
  "track"; artwork = the share's artwork resolved, else
  `artwork.forItem(itemType, itemId, preferBackdrop = isVideo)`;
  stream = the plain stream URL; resume = `at * 1000` when
  playing from the moment and `at` is set, else 0; parentId
  rides along. "From the start" is the same call with
  fromMoment = false.

The primary button calls `onPlay(share, true)` — fromMoment
true (the moment applies only when `at` is set).

## The reaction tray

`SocialEmojis` — 18 entries, the same ids as the server's
social.py: joy 😂, heart ❤️, fire 🔥, scream 😱, sob 😭,
mindblown 🤯, clap 👏, hearteyes 😍, skull 💀, wow 😮,
hundred 💯, popcorn 🍿, thinking 🤔, starstruck 🤩, party 🥳,
yawn 🥱, heartbreak 💔, sparkles ✨. The tray shows the
**QUICK** six first (joy, heart, fire, scream, sob, mindblown)
with a "more" expansion to all 18 (the tray's full form is in
Social.kt's ReactionTray; the port shows the quick row plus
the expansion stop, same data).

Picking an emoji: the share's `reply_emoji` flips
**optimistically** — picking the already-selected one clears
it locally — then `replyToShare(id, emojiId)` posts the picked
id (even when clearing). On success the share is replaced by
the response's share, keeping the old `from`/`to` (the
response's people can be sparse); on failure the optimistic
change reverts.

## Port notes

- The inbox refresh on open only feeds Home's "Sent to you"
  row and the sidebar badge, neither of which exists in the
  port yet; the port doesn't fire it (the share fetch itself
  is the screen's data). Noted here so the omission is a
  decision, not an oversight.
- The back-arrow is drawn (it is part of the card's look);
  on the TV face the remote's Back is the working exit, as
  everywhere in this port.
