# Design

Covers what the user sees: the tag popup, its keys and texts, and the
`view` dialog. Read it before changing anything visible. Code: the picker
and `M:redraw` part of `main.lua`; internals are in
[ARCHITECTURE.md](ARCHITECTURE.md).

Visible texts are in English, like the rest of the plugin.

## Tag popup (`add` / `remove`)

- Near the top of the screen, centred: a Yazi input titled
  `Add tags · 1 file` / `Remove tags · N files`. A rounded box sits right
  below it with the same width and draws the list in the `pick` theme
  colours, so it follows the user's flavor.
- Each row is `[ ] tag` or `[x] tag`. The highlighted row starts with `›`
  and uses the `pick` active style. A marked tag is shown with the text `[x]`
  as well as the style, so the state does not depend on colour.
- In add mode, when the filter text is not an existing tag (compared
  ignoring case), the last row is `[+] Create "text"`.
- Empty list: `(no tags yet, type to create one)` in add mode, or
  `(no matches)` in remove mode.
- The help on the bottom border is the longest variant that fits:
  `↑↓ move · Tab mark · Enter apply · Esc cancel`, then
  `Tab mark · Enter apply · Esc cancel`, then `Tab mark · Enter apply`.
  If none fits, no help is shown.
- The list shows up to 15 rows and scrolls to keep the highlighted row in
  view. It shrinks to fit small terminals and always leaves Yazi's status
  bar visible. If there is no room for a row, only the input is shown.

### Keys

| Key | Action |
|---|---|
| typing / paste | Filter (case-insensitive substring); the highlight returns to the first row |
| Up / Down | Move the highlight |
| Tab | Mark/unmark; on the create row, create the tag and mark it |
| Enter | Apply the marked tags, or the highlighted one if none is marked |
| Esc | Cancel (Yazi's input: the first Esc leaves insert mode, the second closes) |

The Up/Down/Tab bindings live in the user's `[input]` keymap (see README).

## Other actions

- `view`: a confirm dialog titled `Tags` showing the raw tag string, or
  `(no tags)`.
- `remove` with no tags on the targets: notification `No tags to remove`;
  no popup opens.
- `clear` shows nothing; it removes the attribute.
- `filter`: a centred input titled `Tag (Baloo):`, followed by Yazi's shell
  confirmation, then `sk` full-screen with a file preview (see README).
