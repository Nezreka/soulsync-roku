# Profiles: the sheet, the gate, guests — study (Android main dece11d, 0.8.4)

Sources read for this study (the code governs):

- `app/player/PlayerShell.kt` — the gate state, `applyProfile`,
  `ProfileMenuSheet`, the sidebar profile row, the active-profile
  effect (avatar + guest), `MainActivity.kt` (the deep-link pick
  also sets `ProfileGate.pickedThisLaunch`).
- `app/player/ProfilePicker.kt` — `ProfileGate`, `WhoIsWatching`,
  `ProfileTile`, `PinPad`, `PasswordEntry`, `PickerFocus`,
  `LocalIsGuest`.
- `app/player/PhoneProfileRail.kt` — the phone face of the picker
  (not ported; Roku is TV).
- `core/player/PlayerModels.kt` — `DeviceProfileInfo`.
- `core/player/PlayerApiClient.kt` — `fetchSwitchProfiles`,
  `switchDeviceProfile`, `fetchActiveDeviceProfile`,
  `fetchDeviceProfiles`.
- `app/player/PlayerDevicePrefs.kt` — `autoSignInProfile`.

## 1. The model

`DeviceProfileInfo{id: Int, name, avatar_color?, avatar_url?,
is_admin false, needs: "pin" | "password" | null, active false,
guest false}`. Profile ids are Ints on the wire here; the pairing
record stores the id as a STRING (`record.profileId =
chosen.id.toString()`), and every comparison in the shell is
`it.id.toString() == record.profileId`. The Roku vault already
stores profile_id as a string — same rule.

## 2. The two endpoints

**`GET /api/devices/me/switch-profiles`** (`fetchSwitchProfiles`) —
parsed MANUALLY in Android (not kotlinx): root.profiles[]; each
element needs an Int-parseable `id` and a string `name` or it is
skipped; `avatar_color` / `avatar_url` / `needs` are
string-or-null; `active` and `guest` are strict booleans
(`toBooleanStrictOrNull`, default false); **is_admin is NOT read**
(the model's default false stands — the picker's `choose()` checks
`p.isAdmin` too, but from this endpoint it is always false; admin
profiles are gated by `needs`, which the server sets for them).
A missing/non-array `profiles` yields an EMPTY list, not an error.

**`POST /api/devices/me/switch-profile`** (`switchDeviceProfile`) —
body built by hand: `{"profile_id":<int>}` plus `"pin":"…"` when
the pin is non-blank, plus `"password":"…"` when the password is
non-blank. The answer is read manually: success requires HTTP 2xx
AND `success == "true"` (the string); the new profile is read from
`profile{id, name, avatar_color, avatar_url, guest}` (id falls back
to the requested id, name to ""), returned with `active = true`.
Failure message: body's `message`, else `error`, else "Could not
switch profile (HTTP <code>)". A 401 whose body carries a
revocation marker is DeviceRevoked.

## 3. "Who's watching?" — the launch gate

Shell state (PlayerShell.kt:175):

```kotlin
showWhoIsWatching = !ProfileGate.pickedThisLaunch &&
    PlayerDevicePrefs.autoSignInProfile(context, record.lookupId) != record.profileId
```

- `ProfileGate.pickedThisLaunch` is a process-lifetime flag
  (`@Volatile var`, ProfilePicker.kt:69): once a launch has picked
  OR skipped, the gate never reappears that launch. A profile
  switch from the menu does not reset it. A deep-link pick
  (MainActivity) also sets it.
- The auto-sign-in pref is per-server (keyed by lookup_id) and
  names a profile id; the gate is skipped only when it names the
  profile the record is ALREADY on.
- While the gate is up it replaces the whole shell (the shell is
  not composed under it — focus can never reach a page behind it).

`WhoIsWatching` behavior:

- Fetch switch-profiles; on Error retry up to 4 more times, 1.2 s
  apart (a just-unlocked network). Success with an EMPTY list →
  skip. Any final failure (or DeviceRevoked at pick time) → skip:
  the app opens as it was rather than locking anyone out.
- Tiles (TV face): "Who's watching?" (40sp ExtraBold) + "Pick your
  profile" (white 55%). One tile per profile, in list order:
  avatar circle 138dp (guest with no avatar gets a person glyph on
  a slate gradient instead of a letter), name under it, a lock
  icon when `needs != null || isAdmin`, and a sub-label: guest →
  "Watch and listen"; else active → "Last here" (accent-light).
  Initial focus: the ACTIVE profile's tile, else the first
  (PickerFocus.target).
- The backdrop is the library's family-rated backdrops (G/PG/TV-G/
  TV-Y/TV-Y7/TV-PG) crossfading — presentation only.
- `choose(p)`: when `p.needs == "pin" || p.needs == "password" ||
  p.isAdmin` → the credential step; else sign in immediately.
- PIN step (`PinPad`): avatar + "Enter <name>'s PIN"; slots
  (max(4, pin length) boxes, filled dots); the pad is 1-9, del /
  0 / OK in a 3×4 grid; digits append up to 8; the remote's number
  keys also type. OK submits when the pin is non-empty. Back (or
  the "‹ Other profiles" row) returns to the tiles. A failed
  sign-in sets error "That PIN didn't work" and clears the pin.
- Password step (`PasswordEntry`): "<name>'s password", a masked
  text field, OK submits a non-empty value. Failure: "That
  password didn't work".
- A plain sign-in failure (no credential) shows the server's
  message. `busy` blocks re-entry while a switch is in flight.
- On success: `onPicked(profile)` → the shell sets
  pickedThisLaunch, hides the gate, and runs `applyProfile`.

## 4. applyProfile — what a pick/switch changes (PlayerShell.kt:611)

1. The record is rewritten: profile_id = chosen.id.toString(),
   profile_name = chosen.name; saved to the vault.
2. The active avatar becomes resolve(chosen.avatar_url) ?:
   the generated profile avatar.
3. The profile sheet closes.
4. **Only when the id actually changed**: the per-profile caches
   are forgotten (Home warm cache, guide, social hub, share
   inbox, ratings hub, the home disk snapshot), `profileEpoch`
   bumps (every profile-scoped effect refetches: settings,
   presence, downloads meta, active profile, liked-songs state),
   and the shell navigates Home clearToRoot.
   Picking the profile you're already on still calls the server
   (the PIN is checked on every pick, the current one included)
   but changes nothing else.

Roku mapping: the vault record is updated via vaultSave with the
new profile_id/profile_name; `refreshShell()` is the shell's
epoch reset (it already lands on Home, re-derives the sidebar,
refetches shell state, and Home reloads) — it is exactly the
applyProfile landing, and the profile flows call it after a
successful switch whose id differs. Same-id picks skip it.

## 5. The profile sheet (ProfileMenuSheet, PlayerShell.kt:1527)

Opened from the sidebar's profile row (and the phone header's
avatar). A modal sheet; the current destination is untouched.
Contents, top to bottom:

1. **Hero**: the current profile's avatar (activeAvatarUrl ?:
   the switch-list entry matching the record's id, resolved ?:
   the generated avatar), name (19sp ExtraBold), an "ACTIVE"
   chip, and under it `"<server name ?: "SoulSync"> ·
   <formattedFingerprint>"`.
2. **SWITCH PROFILE** section — only when other profiles exist:
   one row per OTHER profile (the list is `fetchSwitchProfiles`
   fetched fresh when the sheet opens; a failed fetch leaves the
   list empty): avatar, name, a lock icon when `needs != null`.
   - No `needs` → tapping switches immediately (`submitSwitch`).
   - With `needs` → an inline credential card opens under the
     rows: "Enter PIN for <name>" / "Enter password for <name>",
     a masked field (PIN uses a number-password keyboard), and a
     "Switch to <name>" button ("Switching…" while in flight),
     enabled when the input is non-blank and not switching.
     Errors render the SERVER's message verbatim (rose) — unlike
     the gate, the sheet does not translate failures into "That
     PIN didn't work".
   - `switching` disables the rows while a switch runs.
3. When there are no others and the fetch settled with ≤1 profile:
   "Signed in as the only profile available on this device."
4. Divider, then two actions: **Customize Home** (Tune icon) →
   close sheet, navigate Home clearToRoot, open the Home editor;
   **Player Settings** (Settings icon) → close sheet, navigate to
   Settings.
   (`onUnpair` is a sheet parameter the current body never
   renders — unpair lives in Settings → Server & Device. The
   port follows the body, not the parameter list.)

A successful switch runs `applyProfile` (§4), which closes the
sheet. DeviceRevoked during a switch shows "Device session
revoked." as the sheet's error (the shell's own revocation path
is the ApiTask unauthorized outcome on Roku).

## 6. Guest handling

- The shell tracks `isGuest`: from `fetchActiveDeviceProfile`
  (`GET /api/devices/me/profile` — the endpoint behind
  `switchDeviceProfile`'s sibling post; the GET form is
  `fetchActiveDeviceProfile`) — the active profile object's
  `guest` flag, refreshed whenever the api/profile changes. The
  Roku shell already derives `m.isGuest` from its `sbMe` fetch
  (`GET /api/devices/me`, `sbParseActiveProfile`).
- `LocalIsGuest` gates surfaces across the app (a guest keeps
  nothing: no watchlist, no ratings — how-it-works §1). The Roku
  shell already passes `guestFlag` into the screens that read it.
- The Guest profile itself appears in the switch list like any
  other (guest = true, usually no `needs`): picking it is a
  normal switch; its tile shows "Watch and listen" and the
  person-glyph avatar when it has no avatar_url.

## 7. Roku notes

- The gate runs ONCE per channel launch: MainScene keeps the
  picked flag in scene state (process lifetime = scene lifetime).
  It is evaluated in showShell (after pairing completes and on
  launch when already paired), BEFORE Home starts: the shell
  content stays hidden until the gate resolves, matching
  Android's early return.
- Gate fetch retries: 1 initial + 4 retries at 1.2 s (a Timer in
  the shell), then skip.
- PIN entry is an on-screen pad (the remote has no number keys
  that reach BrightScript portably) — same layout and words as
  Android's PinPad.
- DIVERGENCE: the password step and the sheet's credential card
  need text entry. Roku's built-in `Keyboard`/`MiniKeyboard`
  nodes are the port's established text-entry surface (the
  pairing screen's credential keyboard is a MiniKeyboard), so
  both use a MiniKeyboard overlay in the shell — the contract
  (submit → switchDeviceProfile with password/pin) is Android's;
  only the entry widget is Roku's. The sheet's Android form is an
  inline field; the overlay is the marked difference.
- DIVERGENCE: the sheet's PIN step. On Android the sheet asks
  for a PIN in the same inline masked field as the password
  (NumberPassword keyboard, PasswordVisualTransformation);
  only the GATE has a pad. The port answers the sheet's PIN
  with the same on-screen pad as the gate (MainScene's
  renderPinPad, marked in code). Contract equivalent — digits
  in, the same switch call out — but the form is the pad, not
  Android's field.
- DIVERGENCE: the picker's animated backdrop (family-rated
  backdrop crossfade) is not rendered; the gate sits on the
  theme's flat background. Words, order, and focus target are
  Android's.
- The formatted fingerprint is `plFormatFingerprint` (already
  ported): `PairedServerRecord.fingerprint = lookupId.take(12)`,
  uppercased and grouped XXXX-XXXX-XXXX (PairedServerRecord.kt:34,
  ServerIdentity.kt:24 — same derivation both places).
