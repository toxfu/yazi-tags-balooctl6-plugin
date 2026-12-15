# xtags.yazi

Read and write [freedesktop.org xattr tags](https://specifications.freedesktop.org/shared-filemetadata-spec/shared-filemetadata-spec-latest.html)
(`user.xdg.tags`) directly from [Yazi](https://github.com/sxyazi/yazi).

These are the **same tags** used by KDE Baloo / Dolphin, and other
XDG-compliant tools. No separate tag database, no lock-in: tag a file in
Dolphin and it shows up in Yazi, and vice versa.

## Features

- **Add** tags to selected/hovered files from a popup that lists every tag
  Baloo knows, with live filtering and the option to create a new one
- **Remove** specific tags (leaving the rest intact) from the same popup,
  listing only the tags the files already have
- **Clear** all tags from selected/hovered files
- **View** the tags of a file in a popup
- **Filter** by tag: search Baloo for files with a tag, pick some with `sk`
  and get them selected in Yazi
- **Browse** tags in Yazi's own columns: tags, their files and the preview
  of your usual previewers, with a key to jump to the real file
- Optional **inline display** of tags in your file list, right next to
  permissions/size/date, via a cached preloader (no per-render exec, no lag)

## Requirements

- `kioclient` (KDE), used to list the tags Baloo knows (`kioclient ls tags:/`).
  Without it the add popup opens with an empty list, but new tags can
  still be created.
- For `filter`: `baloosearch6` (KDE Baloo) and `sk` (skim); `bat` is used
  for the preview if present, otherwise `cat`.
- For `browse`: `kioclient`, `baloosearch6` and `ln` (coreutils), and
  `XDG_RUNTIME_DIR` set (it is on any systemd session).
- The `attr` package, which provides `getfattr`/`setfattr`:

```bash
# Arch / CachyOS
sudo pacman -S attr

# Debian / Ubuntu
sudo apt install attr

# Fedora
sudo dnf install attr
```

## Installation

```bash
git clone https://github.com/<you>/xtags.yazi ~/.config/yazi/plugins/xtags.yazi
```

(or copy `main.lua` manually into `~/.config/yazi/plugins/xtags.yazi/main.lua`)

### 1. Register the preloader in `yazi.toml`

Inside your existing `[plugin]` section:

```toml
[plugin]

prepend_preloaders = [
  { url = "*",  run = "xtags" },
  { url = "*/", run = "xtags" },
]
```

### 2. Bind keys in `keymap.toml`

```toml
[[mgr.prepend_keymap]]
on = ["t", "a"]
run = "plugin xtags add"
desc = "Add tag(s)"

[[mgr.prepend_keymap]]
on = ["t", "x"]
run = "plugin xtags remove"
desc = "Remove specific tag(s)"

[[mgr.prepend_keymap]]
on = ["t", "d"]
run = "plugin xtags clear"
desc = "Clear all tags"

[[mgr.prepend_keymap]]
on = ["t", "v"]
run = "plugin xtags view"
desc = "View tags"

[[mgr.prepend_keymap]]
on = ["t", "f"]
run = "plugin xtags filter"
desc = "Filter by tag"

[[mgr.prepend_keymap]]
on = ["t", "b"]
run = "plugin xtags browse"
desc = "Tag browser"

[[mgr.prepend_keymap]]
on = ["t", "g"]
run = "plugin xtags jump"
desc = "Go to the real file"
```

Adjust the key sequences if `t,a`/`t,x`/`t,d`/`t,v`/`t,f`/`t,b`/`t,g` collide
with something else in your keymap.

### 3. Bind the popup keys in the `[input]` keymap

The popup's filter is a regular Yazi input, so moving through the list and
marking tags is done with keys bound in the `[input]` section of
`keymap.toml`:

```toml
[[input.prepend_keymap]]
on   = "<Up>"
run  = "mgr:plugin xtags up"
desc = "xtags: previous tag / recall previous input"

[[input.prepend_keymap]]
on   = "<Down>"
run  = "mgr:plugin xtags down"
desc = "xtags: next tag / recall next input"

[[input.prepend_keymap]]
on   = "<Tab>"
run  = "mgr:plugin xtags mark"
desc = "xtags: mark/unmark tag"
```

When no xtags popup is open, Up/Down keep their usual job in every other
input (recalling previous entries) and Tab does nothing, as before.
`<C-p>`/`<C-n>` are not touched. If you uninstall the plugin, remove these
lines too, or Up/Down stop recalling input history.

Without these bindings the popup still works for typing, filtering and
Enter, but Enter always applies the first match.

### 4. (Optional) Show tags inline in your file list

If you have a custom `Linemode` function in `init.lua` (for permissions,
size, date, etc.), you can append the cached tags to it:

```lua
local xtags = require("xtags")

function Linemode:details()
    local mode = self._file.cha.mode or 0
    local size = self._file:size()
    local mtime = math.floor(self._file.cha.mtime or 0)

    local date = mtime > 0
        and os.date("%b %d %H:%M", mtime)
        or "-"

    local path = tostring(self._file.url):gsub("^regular://", "")
    local tags = xtags.get(path)
    local tag_str = tags ~= "" and ("  " .. tags) or ""

    return string.format(
        "%-10s %8s %s%s",
        perms(mode), -- your own permission-formatting helper
        size and ya.readable_size(size) or "-",
        date,
        tag_str
    )
end
```

Then set `linemode = "details"` under `[mgr]` in `yazi.toml`.

If you don't have a custom linemode, you can build a minimal one following
the same pattern -- the important part is the `xtags.get(path)` call.

## Using the popup

`plugin xtags add` opens a filter box with the tag list below it:

- Type to filter (case-insensitive substring). If the text is not an
  existing tag, a `[+] Create "…"` row appears.
- Up/Down move the highlight; Tab marks or unmarks the highlighted tag
  (`[x]`). Tab on the create row creates that tag and marks it.
- Enter applies every marked tag, or the highlighted one if none is marked.
  Esc cancels without changes.

`plugin xtags remove` opens the same popup listing the union of the tags
of the selected files; Enter removes the chosen tags from all of them.

## Filtering by tag

`plugin xtags filter` asks for one tag (`Tag (Baloo):`), and Baloo returns
the files that have it. The list opens in `sk` with a preview; Tab picks
several. After Yazi's confirmation for the shell command, the picked files
are selected in Yazi (toggled, so a file already selected becomes
unselected) and the first one is revealed. Cancelling `sk` changes nothing.
Only files indexed by Baloo are found.

## Tag browser

`plugin xtags browse` opens a new tab on `$XDG_RUNTIME_DIR/xtags` (in RAM),
which holds one folder per Baloo tag and, inside each, a symlink to every
file with that tag. It is a normal Yazi folder, so:

- The tag list is the current column; the files of the hovered tag show
  on the right. Enter a tag and the tags move to the left, its files are
  in the middle and the preview is on the right.
- Preview and opening go through the real file, so your own previewers
  and openers apply.
- Links keep the file's real name. When two files of the same tag share a
  name, both are shown by their full path, with `∕` (U+2215) in place of
  `/`, because a file name cannot contain `/`.
- Searching: Yazi's filter (`f`, or a plugin such as smart-filter) finds a
  tag or a file in the current column; `search --via=fd` from the browser
  root finds files across every tag, listed as `tag/name`.
- `plugin xtags jump` on a link (also in search results) reveals the real
  file in its own folder.

Keeping it up to date:

- Tags changed from Yazi (`add`, `remove`, `clear`, also on links inside
  the browser) update the browser's folders at once, without waiting for
  Baloo.
- Running `browse` again from inside the browser refreshes it from Baloo
  in the same tab instead of opening another one. Use it after changing
  tags elsewhere (e.g. Dolphin), once Baloo has indexed the change.

The refresh only knows what Baloo has indexed: a tag added from Yazi to a
file Baloo does not index disappears from the browser on the next refresh.
Files Baloo still lists but that no longer exist are skipped.

## How it works

- `preload` is Yazi's official, stable per-file async hook. It's called
  automatically once per file as it enters view (not on every render), and
  the result is cached in Lua-side state via `ya.sync()`.
- The `Linemode` read is a plain table lookup -- no subprocess, no lag.
- Tags are written straight to the `user.xdg.tags` xattr with
  `setfattr`/`getfattr`, so any other tool reading that xattr (Dolphin,
  Baloo, `kioclient`, etc.) sees the same data immediately.

## Caveats

- If you edit tags in Dolphin *while Yazi is already open*, Yazi won't see
  the change until you restart it (the cache doesn't expire automatically).
- Requires a filesystem that supports extended attributes (ext4, btrfs,
  xfs, etc. all do; some network filesystems may not).

## Documents

- [ARCHITECTURE.md](ARCHITECTURE.md): what each part of `main.lua` does,
  where it runs and what it reads/writes.
- [DESIGN.md](DESIGN.md): how the popup looks, its keys and visible texts.

## License

MIT
