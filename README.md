# xtags.yazi

Read and write [freedesktop.org xattr tags](https://specifications.freedesktop.org/shared-filemetadata-spec/shared-filemetadata-spec-latest.html)
(`user.xdg.tags`) directly from [Yazi](https://github.com/sxyazi/yazi).

These are the **same tags** used by KDE Baloo / Dolphin, and other
XDG-compliant tools. No separate tag database, no lock-in: tag a file in
Dolphin and it shows up in Yazi, and vice versa.

## Features

- **Add** tags to selected/hovered files
- **Remove** specific tags (leaving the rest intact)
- **Clear** all tags from selected/hovered files
- **View** the tags of a file in a popup
- Optional **inline display** of tags in your file list, right next to
  permissions/size/date, via a cached preloader (no per-render exec, no lag)

## Requirements

The `attr` package, which provides `getfattr`/`setfattr`:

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
```

Adjust the key sequences if `t,a`/`t,x`/`t,d`/`t,v` collide with something
else in your keymap.

### 3. (Optional) Show tags inline in your file list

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

## License

MIT
