# Architecture

Covers how `main.lua` is organised, where each step runs and what it reads
and writes. Read it before changing tag reads/writes or the popup. Look and
keys are in [DESIGN.md](DESIGN.md); setup is in [README.md](README.md).

The plugin is a single Lua file loaded by Yazi (`main.lua`). There is no
database: the only storage is the `user.xdg.tags` extended attribute of
each file, a comma-separated list, shared with Baloo/Dolphin.

## Parts of `main.lua`

| Part | Responsibility |
|---|---|
| Shared state | Lives in the plugin's sync state. It caches each path's tag string, so the Linemode in `init.lua` reads tags without running a command on every render. It also holds the open popup's state, and the popup keys read that same state. |
| Helpers | Splitting, sorting and reading tags (`getfattr`). Writing a file's tag list goes through a single function: it runs `setfattr`, removes the attribute when the list is empty, reports errors with a notification and refreshes the cache. Add, remove and clear all use it. |
| Tag sources | The add popup lists every tag Baloo knows (`kioclient ls tags:/`), without the `.` and `..` entries (decision approved: same list as Dolphin). The remove popup lists the union of the tags of the target files. |
| Tag picker | The filter is a real Yazi input in realtime mode. Each change of its text updates the query. Enter returns the chosen tags; Esc returns nothing. The list is a component added to Yazi's `Modal` layer while the popup is open and removed when it closes. |
| Picker keys | Up/Down/Tab arrive as separate plugin runs from the `[input]` keymap (`mgr:plugin xtags up|down|mark`). If a popup is open they act on its state. If not, Up/Down re-emit the input's own history recall (`input:recall`) and Tab does nothing. |
| Preloader | Yazi runs it once per file as the file enters view; it fills the cache. |
| Filter | `filter` builds a shell script and runs it with Yazi's `shell` command (blocking, with confirmation). The script runs `baloosearch6`, then `sk`, and sends the picks back with `ya emit toggle` / `reveal`. The tag is single-quote-escaped before it goes into the script. |
| Tag browser | `browse` refreshes `$XDG_RUNTIME_DIR/xtags` in place: it removes folders of tags Baloo no longer lists, and for each tag of the add popup's list (`baloo_tags`) rewrites its folder (`relink_tag`) with the files `baloosearch6 'tag:"…"'` returns (`tag_files`: exact tag, paths deduplicated, missing files skipped). It opens the browser with `tab_create` unless the active tab is already inside it (`in_browser`). `relink_tag` removes a folder's links, removes the folder if no file is left, otherwise relinks through `link_tag_files`: files with a unique name in one `ln -s -t` call, files sharing a name one `ln -s` each, named by their full path with `∕` for `/`. Folders are rewritten, never recreated, so a tab inside one stays there. `jump` reads the hovered file's `link_to` and emits `reveal`. Neither needs selected files. |
| Browser sync | `write_tags` (the single writer for add, remove and clear) checks whether a browser exists (`built_browser`). If so it resolves a link inside the browser to its target (`real_path`, `readlink -f`), reads the file's old tags before writing and calls `sync_browser`, which rewrites only the folders of the tags added or removed, using the folder's current link targets (`fs.read_dir` with `resolve`) plus or minus the file. It also refreshes the Linemode cache for both the link and the real path. |
| Entry actions | `add`, `remove`, `clear`, `view` act on the selected files, or the hovered file if none is selected. The targets are captured before any popup opens. |

## Where each step runs

Command execution (`getfattr`, `setfattr`, `kioclient`), the input loop
and the entry actions run in the plugin's async context. State changes and
drawing run in Yazi's sync context. Rendering only reads the popup state
already in memory; it never runs commands.

## Why the browser is a folder of symlinks (decision approved)

Yazi's columns can only list a directory or the results of its own
`fd`/`rg` search; the plugin API has no way to fill a column with an
arbitrary list of files. A folder of symlinks is something Yazi lists
natively, and it previews and opens a symlink through its target, so the
user's previewers, openers, filter and `fd` search all work unchanged. The
folder lives in RAM (`XDG_RUNTIME_DIR`); there is no fallback when that
variable is unset.

## Rules and edge cases

- Adding skips tags a file already has, so the attribute never holds
  duplicates.
- Removing rewrites only the files that had one of the chosen tags.
- A typed text containing `,` never offers a create row, because `,` is
  the separator inside the attribute.
- The cache is never invalidated: tags changed outside Yazi show up after
  a restart (see README "Caveats").
- If `kioclient` fails, a warning is shown and the add popup opens with an
  empty list; new tags can still be created. `browse` then opens an empty
  browser.
- The browser shows Baloo at the time `browse` last ran, plus the tag
  changes made from Yazi since then; changes made elsewhere need a
  refresh. Tag
  folders that fail to be created or searched are reported together in
  one error notification; links that fail are counted in a warning.

## Why not `ya.which` for typing (decision approved)

Reading the filter one key at a time with `ya.which` leaves a gap between
keys. Fast typing or a paste lands in that gap, and Yazi runs those keys as
commands; in a test, `o` opened "Create file". A realtime input has no such
gap, so the popup uses one and gets list navigation from the `[input]`
keymap.
