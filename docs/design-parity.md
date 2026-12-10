# Design parity — the Roku channel looks and behaves like the TV app

Boulder's rule (Dec 10, 2026): this is a **true 1:1 port**. Same design,
same style, same expectations as the TV version of `soulsync-mobile-app`.
Not "inspired by", not a Roku-flavored reinterpretation. Where Roku's
toolkit cannot do something the TV app does, that is a flagged platform
question for Boulder (see PARITY.md), never a silent redesign.

## The tokens are the same tokens

The Android app's theme is itself a 1:1 port of the web player's
`webui/static/tokens.css`. The Roku channel uses the identical values
(BrightScript colors are `0xRRGGBBAA`):

| Role | Value | Token |
|---|---|---|
| Canvas / background | `0x07070AFF` | `--pl-ink` |
| Panel | `0x101017FF` | `--sa-panel` |
| Panel glass | `0x16161EB8` | `--pl-panel` (rgba 22,22,30,0.72) |
| Panel solid | `0x16161EFF` | `--pl-panel-solid` |
| Card | `0x14141CFF` | `--sa-card` |
| Card raised | `0x1A1A24FF` | `--sa-card-raised` |
| Accent | `0x1DB954FF` | `--accent` |
| Accent light | `0x1ED760FF` | `--accent-light` |
| Accent neon | `0x22FF6BFF` | `--accent-neon` |
| On accent | `0x04140AFF` | `--help-on-accent` |
| Text primary | `0xF4F5F7FF` | `--text-bright` |
| Text soft | `0xB3B3B3FF` | `--text-soft` |
| Text secondary | `0x9AA0AAFF` | `--text-secondary` |
| Line | `0xFFFFFF14` | `--line` (white 8%) |
| Line strong | `0xFFFFFF1F` | `--line-strong` (white 12%) |
| Danger | `0xEF4444FF` | `--danger` |
| Warning | `0xFBBF24FF` | `--warning` |
| Success | `0x4ADE80FF` | `--success` |
| Info | `0x38BDF8FF` | `--info` |
| Hi-res | `0xD9F99DFF` | `--hires` |

Corner radii scale from the same set (6 / 10 / 14 / 18 / 24 dp in the
Android theme) to the 1920×1080 canvas. Type follows the Android theme's
scale and weights (headline bold, titles semibold, body soft), sized for
the 10-foot canvas the TV app targets.

## What 1:1 means screen by screen

- **Same layout**: left sidebar navigation in the same order, same hero,
  same rails, same card proportions and spacing rhythm, same detail-screen
  composition. If the TV app puts it there, the Roku screen puts it there.
- **Same words**: labels, section titles, empty states, and settings names
  match the TV app. No Roku-side copywriting.
- **Same behavior**: focus moves the way the TV app's D-pad focus moves,
  the focused card gets the same treatment (scale/highlight), back does
  what back does on TV, resume/continue-watching behave identically, the
  Home editor's rail order and visibility are the server-synced layout,
  shared with the web player and the TV app.
- **Same quality bar**: this is the premier standard Boulder holds the
  rest of SoulSync to. A screen that looks thrown together is a failed
  screen, even if every button works.

## Verification

Every screen milestone is verified visually, not just functionally:
a screenshot of the Roku screen beside the same screen in the Android TV
app, compared for layout, color, spacing, and type before the milestone
is called done. Differences need a named reason (a real Roku toolkit
limit) or they get fixed.
