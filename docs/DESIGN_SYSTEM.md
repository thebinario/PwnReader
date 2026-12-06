# Design system: Minimalist Security Library

Source of truth: the approved mockups in `docs/design/*.svg` (600 x 800 px, Kindle 10th gen reference) and the pure
layout modules `ui/layout.lua`, `ui/screens/*`. `tests/unit/layout_spec.lua` compares every text, line, box and bar
with the mockups, so a layout change must change the mockup and the test together. Status: implemented, approved on a
physical Kindle (v0.3.1), and run in the KOReader emulator; screenshots of the real widgets are in
`docs/screenshots/`.

## Principles
- Monochrome, E-Ink first: no colour, no animation, no gradients. Meaning is carried by weight, size, position and
  gray level, never by colour alone.
- Real data only in the production UI; mock data lives under `tests/`.
- Native KOReader painting (`Blitbuffer`, `TextWidget`, `UIManager`), no custom engine; no KOReader internals changed.
- One shared shell (AppShell: `ui/shell.lua`) hosts every tab; screens are pure layout, `ui/canvas.lua` paints them.
- Generous touch targets, one primary action per row, text truncated with an ellipsis instead of wrapping.

## Canvas and frame (`Layout.frame`)
| Element | Spec |
|---|---|
| Design space | 600 x 800; scaled to the real screen by `Canvas` (aspect preserved) |
| Page background | `#f5f5f5` (drawn as white) |
| Status bar | clock left (15 px), battery right, hairline at y=35 |
| Brand | black 46 px square with a white "P", wordmark `pwnreader.` 35 px bold, tagline `READ. LEARN. PWN.` 13 px |
| Header rule | 2 px `#222` at y=117 |
| Close | 18 px `#555`, top right, tap zone 150 x 66 |
| Screen title | 28 px bold at y=155; right-aligned title actions (20 px) on the same row |
| Bottom navigation | y=712..800, `#ebebeb`, 2 px top rule; 4 tabs at x = 75/225/375/525; active tab: 4 px bar + bold label |
| Tab icons | monochrome, built from H/V lines, rectangles and circles only (`deco`), 3 px strokes |

## Colour mapping
Only KOReader's named grays are used. `Blitbuffer.gray()` must never be used: its scale is inverted (0 = white), which
produced a black screen in v0.3.1-rc.2. `ui/canvas.lua` maps hex values by luminance to `COLOR_WHITE`, `COLOR_GRAY_E`,
`COLOR_LIGHT_GRAY`, `COLOR_GRAY_B`, `COLOR_GRAY_9`, `COLOR_GRAY`, `COLOR_GRAY_5`, `COLOR_DARK_GRAY`, `COLOR_BLACK`
(3-digit hex such as `#222` is expanded). A regression test fails if `gray()` is used.

## Typography (design px; KOReader face scaled by the screen)
Section label 14 bold caps; row meta 15-16; body/row title 20-22 (bold when unread); screen title 28; wordmark 35.
Code (Code Viewer): KOReader's monospace `smallinfont`, size from TextViewer's own setting.

## Components
- **Report row (Discover)** comfortable 89 px / compact 64 px pitch: 5 px left bar (black unread, `#888` read),
  severity label (14 bold caps, `RESEARCH` for feed posts, `UNRATED` when unknown), bounty right-aligned, title,
  source line `Source . program . excerpt`, status at the right (`Reading`, `Read . date`, or an unread dot), hairline.
- **Chips** 4 x 137 x 38 px: All / Unread / Reading / Read (local filter on loaded reports, labelled "local filter").
- **Pager** `< n / N >` at y=697 with left note (counts) and right note (state: local filter, offline copy,
  "N source(s) unavailable"); swipe also pages.
- **Settings row** label left, value + chevron right, hairline; section titles in small caps.
- **Dialogs** KOReader-native `ButtonDialog`, `ConfirmBox`, `InfoMessage`, `InputDialog`, `TextViewer`.
- **Code blocks** in documents: grey monospace label (`PYTHON . 4 lines`) above a left-ruled `<pre>`; in the Code
  Viewer line numbers in a narrow gutter, wrapped rows start with `» ` and have no number.

## Screens
Discover (feed/search/filters/source), Library (counts, continue reading, shortcuts), Updates (native updater),
Settings (appearance, library, connectivity, code, about). See `docs/design/*.svg`.

## Known deviations from the mockups
Listed in `docs/ARCHITECTURE.md`: a Close control, a Filters/Search/Source action row, result count and state notes,
a drawn unread circle (the glyph may be missing from some fonts), plain-space pager, no letter-spacing on the tagline.
The source button on the title row was added by the multi-provider work and appears only when more than one source is on.

## Rules for changes
1. Edit the SVG mockup and `ui/layout.lua`/`screens/*` together and keep `layout_spec.lua` green.
2. No colour, no `Blitbuffer.gray`, no new fonts, no animation.
3. Check on the emulator (`scripts/run-emulator.sh`) and on the Kindle; never claim a visual is approved until the owner says so.
