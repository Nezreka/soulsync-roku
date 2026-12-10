# Study: Make-a-Channel (guide channel creation)

The behavior study already lives in `docs/pages/guide.md`
§7.4, written from `GuideScreen.kt`'s `MakeGuideChannelDialog`
(base commit dece11dcae117ae8aa5eea50adb793068583615a). This
note records the port shape; §7.4 governs the behavior.

## Port shape

Android opens a dialog over the guide. The Roku guide lives in
`UtilityScreen` (mode `"guide"`), whose header already carries
a "Make a Channel" chip (action `gmake`) that used to route to
the shell stub. The port builds the form **inside the guide
mode** as a sub-state (`m.makeForm`): while the form is open,
`renderGuide` renders the form through the guide's existing
lines/stops machinery and `activateGuideStop` dispatches its
stops. Closing the form (cancel or successful create) returns
to the channel list.

- Name entry: a MiniKeyboard group in `UtilityScreen.xml`
  (the SearchScreen pattern — the guide screen's first
  keyboard). The name is capped like Android's field usage in
  the dialog (free text; trimmed at submit).
- Chips: kinds toggles (Movies / TV / YouTube), YouTube
  channel chips, genre chips, decade chips, the order toggle
  and the kids toggle — rendered as guide "chip" stops,
  chunked across lines (the guide's chip helper puts one
  array on one line; 18 genres / 20 channels are split into
  lines of ~5).
- The chip source lists are pure functions of the guide
  store's already-fetched catalog (`g.catalog`, the
  `hmDecodeCatalog` shape): `utMakeChannelGenres` (count
  across movies + shows, count-descending, first-seen order
  on ties, take 18) and `utMakeChannelYoutubeChannels`
  (count by `channelTitle`, same ordering, take 20).
- Create: `POST /api/player/guide/channels` with
  `utMakeChannelBody` — `{"scope": "mine", "spec": {...}}`
  where the spec serializes with the client's encodeDefaults
  rules in declaration order: `name` (trimmed), `kinds`,
  `genres`, `decades`, `studios: []`, `networks: []`,
  `youtube_channels`, `collection: null`, `min_score: null`,
  `kids`, `added_days: null`, `show: null`, `people: []`,
  `order`.
- The answer's `channel` object parses with
  `utParseCreatedChannel` (the saved-channel element shape:
  `id`, `scope`, `spec` via the existing `utParseGuideSpec`;
  a missing spec falls back to the spec that was sent). On
  success the created channel is appended to the guide
  store's saved list and the channels rebuild — Android
  appends to `savedChannels` and rebuilds the merged lineup
  the same way.
- Errors: the server's message shows in the form (amber,
  matching the dialog). A revoked device just stops the save
  (Android's dialog branch does not unpair) — the port
  suppresses the generic revocation hand-off for this one
  call, marked at the site.
- Validation order (from §7.4): blank name →
  `"Give the channel a name."`; no kinds →
  `"Pick Movies, TV, YouTube, or any combination."`
  (`utMakeChannelValidate`).
