--
-- xtags.yazi
--
-- Read and write freedesktop.org xattr tags (user.xdg.tags) directly from
-- Yazi. These are the SAME tags used by KDE Baloo / Dolphin, GNOME Tracker,
-- and other XDG-compliant file managers -- no separate tag database, no
-- lock-in. Tag something in Dolphin and it shows up in Yazi, and vice versa.
--
-- Requires: the `attr` package (provides `getfattr` / `setfattr`), and
-- `kioclient` (KDE) to list the known tags in the add picker.
--
-- See README.md for full setup instructions (yazi.toml, keymap.toml, init.lua).
--

local M = {}

-- ---------------------------------------------------------------------
-- Shared state (sync context). Caches "path -> tag string" so the
-- Linemode read in init.lua never has to shell out on render.
-- ---------------------------------------------------------------------

local set_state = ya.sync(function(state, path, tags)
	state.cache = state.cache or {}
	state.cache[path] = tags
end)

local get_state = ya.sync(function(state, path)
	state.cache = state.cache or {}
	return state.cache[path]
end)

-- Run a manager command from async context (used by `filter`).
local emit = ya.sync(function(_, cmd, args)
	ya.emit(cmd, args)
end)

-- Selected files, or the hovered file if nothing is selected.
-- Must be declared once at module scope (not re-created per call).
local get_targets = ya.sync(function()
	local list = {}
	for _, u in pairs(cx.active.selected) do
		list[#list + 1] = u
	end
	if #list == 0 and cx.active.current.hovered then
		list[1] = cx.active.current.hovered.url
	end
	return list
end)

-- ---------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------

local function to_path(url)
	-- Strip a potential "regular://" VFS scheme prefix so we get a plain
	-- absolute path suitable for getfattr/setfattr.
	return (tostring(url):gsub("^regular://", ""))
end

local function trim(s)
	return ((s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- "a, b,c" -> { "a", "b", "c" } (empty entries dropped).
local function split_tags(s)
	local list = {}
	for t in (s or ""):gmatch("[^,]+") do
		local tt = trim(t)
		if tt ~= "" then
			list[#list + 1] = tt
		end
	end
	return list
end

local function sort_tags(list)
	table.sort(list, function(a, b)
		local la, lb = a:lower(), b:lower()
		if la == lb then
			return a < b
		end
		return la < lb
	end)
	return list
end

local function read_xattr(path)
	local child = Command("getfattr")
		:arg({ "--only-values", "-n", "user.xdg.tags", "--absolute-names", "--", path })
		:output()
	if child and child.status.success then
		return trim(child.stdout)
	end
	return ""
end

-- Write the tag list of one file (removing the xattr when the list is
-- empty) and refresh the Linemode cache.
local function write_tags(path, list)
	local child, err
	if #list == 0 then
		child, err = Command("setfattr"):arg({ "-x", "user.xdg.tags", "--", path }):output()
	else
		local value = table.concat(list, ",")
		child, err = Command("setfattr"):arg({ "-n", "user.xdg.tags", "-v", value, "--", path }):output()
	end
	if not child then
		ya.notify({ title = "xtags", content = "setfattr failed: " .. tostring(err), timeout = 5, level = "error" })
		return
	end
	-- Removing a non-existent xattr fails harmlessly; anything else is reported.
	if not child.status.success and #list > 0 then
		ya.notify({ title = "xtags", content = trim(child.stderr), timeout = 5, level = "error" })
		return
	end
	set_state(path, table.concat(list, ","))
end

-- All tags known to Baloo (the same list Dolphin shows under "Tags").
local function baloo_tags()
	local child, err = Command("kioclient"):arg({ "ls", "tags:/" }):output()
	if not child or not child.status.success then
		ya.notify({
			title = "xtags",
			content = "Could not list Baloo tags: " .. (child and trim(child.stderr) or tostring(err)),
			timeout = 5,
			level = "warn",
		})
		return {}
	end
	local list = {}
	for line in child.stdout:gmatch("[^\n]+") do
		local t = trim(line)
		if t ~= "" and t ~= "." and t ~= ".." then
			list[#list + 1] = t
		end
	end
	return sort_tags(list)
end

-- Union of the tags currently set on the given files.
local function tags_of(files)
	local seen, list = {}, {}
	for _, url in ipairs(files) do
		for _, t in ipairs(split_tags(read_xattr(to_path(url)))) do
			if not seen[t] then
				seen[t] = true
				list[#list + 1] = t
			end
		end
	end
	return sort_tags(list)
end

-- ---------------------------------------------------------------------
-- Tag picker. The filter is a real Yazi input (`ya.input` realtime), so
-- typing and pasting never leak keys to the file manager. The tag list is
-- a modal component drawn right below that input (Modal:children_add).
-- Up/Down/Tab reach the picker through `[input]` keymap bindings that run
-- `mgr:plugin xtags up|down|mark` (see README); when no picker is open,
-- Up/Down fall back to the input's own history recall.
--
-- State lives in `self.picker` (sync context):
--   mode   "add" | "remove"
--   items  candidate tags, in display order
--   marked set of marked tags
--   query  filter text, mirrored from the input
--   cursor 1-based index into the visible rows
--   id     Modal child id, used to remove the component on close
-- ---------------------------------------------------------------------

local PICKER_MAX_ROWS = 15
local PICKER_WIDTH = 50
-- Input box rows from the top of the screen; the list starts below it.
local PICKER_Y = 2
local INPUT_H = 3
-- Bottom-border help, longest first; the first one that fits is shown.
local PICKER_HELP = {
	" ↑↓ move · Tab mark · Enter apply · Esc cancel ",
	" Tab mark · Enter apply · Esc cancel ",
	" Tab mark · Enter apply ",
}

-- Visible rows for the current query: matching tags, plus a "create"
-- row in add mode when the query is not an existing tag.
local function picker_rows(p)
	local q = trim(p.query)
	local lq = q:lower()
	local rows, exact = {}, false
	for _, t in ipairs(p.items) do
		local lt = t:lower()
		if lq == "" or lt:find(lq, 1, true) then
			rows[#rows + 1] = { tag = t }
		end
		if lt == lq then
			exact = true
		end
	end
	if p.mode == "add" and q ~= "" and not q:find(",", 1, true) and not exact then
		rows[#rows + 1] = { tag = q, create = true }
	end
	return rows
end

local picker_open = ya.sync(function(self, mode, items)
	self.picker = { mode = mode, items = items, marked = {}, query = "", cursor = 1 }
	self.picker.id = Modal:children_add(self, 10)
	ui.render()
end)

local picker_close = ya.sync(function(self)
	if self.picker then
		Modal:children_remove(self.picker.id)
		self.picker = nil
	end
	ui.render()
end)

local picker_set_query = ya.sync(function(self, query)
	local p = self.picker
	if p then
		p.query = query
		p.cursor = 1
		ui.render()
	end
end)

-- Up/Down/Tab from the `[input]` keymap. Returns false when no picker
-- is open, so the caller can fall back to the input's default action.
local picker_nav = ya.sync(function(self, action)
	local p = self.picker
	if not p then
		return false
	end
	local rows = picker_rows(p)
	local row = rows[p.cursor]
	if action == "up" then
		p.cursor = math.max(1, p.cursor - 1)
	elseif action == "down" then
		p.cursor = math.min(math.max(#rows, 1), p.cursor + 1)
	elseif action == "mark" and row then
		if row.create then
			-- The new tag joins the list (marked); the create row disappears
			-- because the query now matches it exactly.
			p.items[#p.items + 1] = row.tag
			sort_tags(p.items)
			p.marked[row.tag] = true
		else
			p.marked[row.tag] = not p.marked[row.tag] or nil
		end
	end
	ui.render()
	return true
end)

-- Marked tags (in list order), or the highlighted row when none is marked.
local picker_chosen = ya.sync(function(self)
	local p = self.picker
	local chosen = {}
	for _, t in ipairs(p.items) do
		if p.marked[t] then
			chosen[#chosen + 1] = t
		end
	end
	if #chosen == 0 then
		local row = picker_rows(p)[p.cursor]
		if row then
			chosen[1] = row.tag
		end
	end
	return chosen
end)

-- Show the picker and block until the user confirms or cancels.
-- Returns the chosen tags, or nil when cancelled / nothing was chosen.
local function pick_tags(mode, items, nfiles)
	local files = nfiles == 1 and "1 file" or (nfiles .. " files")
	local title = (mode == "add" and "Add tags · " or "Remove tags · ") .. files

	picker_open(mode, items)
	local input = ya.input({
		title = title,
		pos = { "top-center", y = PICKER_Y, w = PICKER_WIDTH },
		realtime = true,
	})

	local chosen
	while true do
		local value, event = input:recv()
		if not value then
			break
		elseif event == 3 then
			picker_set_query(value)
		else
			if event == 1 then
				chosen = picker_chosen()
			end
			break
		end
	end
	picker_close()

	if chosen and #chosen > 0 then
		return chosen
	end
end

-- Modal component interface (called by Yazi in sync context).
function M:new(area)
	self._area = area
	return self
end

function M:reflow() return { self } end

function M:redraw()
	local p = self.picker
	if not p then
		return {}
	end

	local area = self._area
	local rows = picker_rows(p)
	local w = math.min(PICKER_WIDTH, area.w)
	local top = area.y + PICKER_Y + INPUT_H
	-- Keep the last screen row free for Yazi's status bar.
	local h = math.min(math.min(math.max(#rows, 1), PICKER_MAX_ROWS) + 2, math.max(0, area.bottom - 1 - top))
	if h < 3 then
		return {}
	end
	local box = ui.Rect({ x = area.x + math.floor((area.w - w) / 2), y = top, w = w, h = h })
	local inner = box:pad(ui.Pad(1, 1, 1, 1))
	local list_h = inner.h

	-- Pick the longest help text that fits on the bottom border.
	local help
	for _, text in ipairs(PICKER_HELP) do
		help = ui.Line(text)
		if help:width() <= w - 2 then
			break
		end
		help = nil
	end

	local elements = {
		ui.Clear(box),
		ui.Border(ui.Edge.ALL):area(box):type(ui.Border.ROUNDED):style(th.pick.border),
	}
	if help then
		elements[#elements + 1] = help
			:style(ui.Style():fg("darkgray"))
			:align(ui.Align.RIGHT)
			:area(ui.Rect({ x = box.x + 1, y = box.bottom - 1, w = w - 2, h = 1 }))
	end

	local lines = {}
	if #rows == 0 then
		lines[1] = ui.Line(p.mode == "add" and "  (no tags yet, type to create one)" or "  (no matches)")
			:style(ui.Style():fg("darkgray"))
	end
	local offset = math.max(0, p.cursor - list_h)
	for i = offset + 1, math.min(#rows, offset + list_h) do
		local r = rows[i]
		local text
		if r.create then
			text = "[+] Create \"" .. r.tag .. "\""
		else
			text = (p.marked[r.tag] and "[x] " or "[ ] ") .. r.tag
		end
		local line = ui.Line((i == p.cursor and "› " or "  ") .. text)
		line = line:style(i == p.cursor and th.pick.active or th.pick.inactive)
		line:truncate({ max = inner.w })
		lines[#lines + 1] = line
	end
	elements[#elements + 1] = ui.List(lines):area(inner)

	return elements
end

-- ---------------------------------------------------------------------
-- Preloader (stable API): Yazi calls this automatically for every file
-- matching the rules registered in yazi.toml's [plugin] section.
-- ---------------------------------------------------------------------

function M:preload(job)
	local path = to_path(job.file.url)
	if get_state(path) == nil then
		set_state(path, read_xattr(path))
	end
	return true
end

-- Sync getter used by a custom Linemode function (see README/init.lua).
function M.get(path)
	return get_state(path) or ""
end

-- ---------------------------------------------------------------------
-- Functional plugin: bind these actions to keys in keymap.toml.
--   plugin xtags add     -- pick tag(s) to add to the selection
--   plugin xtags remove  -- pick tag(s) to remove from the selection
--   plugin xtags clear   -- wipe all tags from selection
--   plugin xtags view    -- show tags of the hovered/first file
--   plugin xtags filter  -- find files by tag (Baloo + sk) and select them
--   mgr:plugin xtags up|down|mark  -- picker navigation ([input] keymap)
-- ---------------------------------------------------------------------

function M:entry(job)
	local action = job.args[1]

	-- Picker navigation, bound in the `[input]` keymap.
	if action == "up" or action == "down" or action == "mark" then
		if not picker_nav(action) and action ~= "mark" then
			ya.emit("input:recall", { action == "up" and -1 or 1 })
		end
		return
	end

	local files = get_targets()

	if #files == 0 then
		return
	end

	if action == "add" then
		local chosen = pick_tags("add", baloo_tags(), #files)
		if not chosen then
			return
		end
		for _, url in ipairs(files) do
			local path = to_path(url)
			local list = split_tags(read_xattr(path))
			local seen = {}
			for _, t in ipairs(list) do
				seen[t] = true
			end
			for _, t in ipairs(chosen) do
				if not seen[t] then
					seen[t] = true
					list[#list + 1] = t
				end
			end
			write_tags(path, list)
		end
	elseif action == "remove" then
		local current = tags_of(files)
		if #current == 0 then
			ya.notify({ title = "xtags", content = "No tags to remove", timeout = 3 })
			return
		end
		local chosen = pick_tags("remove", current, #files)
		if not chosen then
			return
		end
		local to_remove = {}
		for _, t in ipairs(chosen) do
			to_remove[t] = true
		end
		for _, url in ipairs(files) do
			local path = to_path(url)
			local kept = {}
			local changed = false
			for _, t in ipairs(split_tags(read_xattr(path))) do
				if to_remove[t] then
					changed = true
				else
					kept[#kept + 1] = t
				end
			end
			if changed then
				write_tags(path, kept)
			end
		end
	elseif action == "clear" then
		for _, url in ipairs(files) do
			write_tags(to_path(url), {})
		end
	elseif action == "filter" then
		local value, event = ya.input({
			title = "Tag (Baloo):",
			pos = { "center", w = 40 },
		})
		if event ~= 1 or trim(value) == "" then
			return
		end
		-- Single-quote escaping for the shell script below.
		value = trim(value):gsub("'", "'\\''")

		-- Search Baloo for files with that tag, pick some with sk, then
		-- select them in Yazi and reveal the first one.
		local script = string.format(
			[[
				sel=$(baloosearch6 'tag:"%s"' 2>/dev/null | sk --multi --preview "bat --color=always --style=numbers {} 2>/dev/null || cat {}")
				[ -z "$sel" ] && exit 0
				first=""
				while IFS= read -r f; do
					[ -z "$f" ] && continue
					[ -z "$first" ] && first="$f"
					ya emit toggle -- "$f"
				done <<< "$sel"
				[ -n "$first" ] && ya emit reveal -- "$first"
			]],
			value
		)
		emit("shell", { script, block = true, confirm = true })
	elseif action == "view" then
		local path = to_path(files[1])
		local tags = read_xattr(path)
		ya.confirm({
			pos = { "center", w = 40, h = 10 },
			title = "Tags",
			body = ui.Text(tags ~= "" and tags or "(no tags)"):wrap(ui.Wrap.YES),
		})
	end
end

return M
