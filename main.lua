--
-- xtags.yazi
--
-- Read and write freedesktop.org xattr tags (user.xdg.tags) directly from
-- Yazi. These are the SAME tags used by KDE Baloo / Dolphin, GNOME Tracker,
-- and other XDG-compliant file managers -- no separate tag database, no
-- lock-in. Tag something in Dolphin and it shows up in Yazi, and vice versa.
--
-- Requires: the `attr` package (provides `getfattr` / `setfattr`).
--   Arch/CachyOS: sudo pacman -S attr
--   Debian/Ubuntu: sudo apt install attr
--   Fedora: sudo dnf install attr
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
	return (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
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
--   plugin xtags add     -- add tag(s) to selection
--   plugin xtags remove  -- remove specific tag(s) from selection
--   plugin xtags clear   -- wipe all tags from selection
--   plugin xtags view    -- show tags of the hovered/first file
-- ---------------------------------------------------------------------

function M:entry(job)
	local action = job.args[1]
	local files = get_targets()

	if #files == 0 then
		return
	end

	if action == "add" then
		local value, event = ya.input({
			title = "Tag(s), comma separated:",
			pos = { "center", w = 40, h = 3 },
		})
		if event ~= 1 or value == "" then
			return
		end
		for _, url in ipairs(files) do
			local path = to_path(url)
			local current = read_xattr(path)
			local new_val = current ~= "" and (current .. "," .. value) or value
			Command("setfattr"):arg({ "-n", "user.xdg.tags", "-v", new_val, "--", path }):output()
			set_state(path, new_val)
		end
	elseif action == "remove" then
		local path1 = to_path(files[1])
		local current1 = read_xattr(path1)

		local value, event = ya.input({
			title = "Tags: " .. (current1 ~= "" and current1 or "(none)") .. " -- remove (comma sep):",
			pos = { "center", w = 60, h = 3 },
		})
		if event ~= 1 or value == "" then
			return
		end

		local to_remove = {}
		for t in value:gmatch("[^,]+") do
			to_remove[trim(t)] = true
		end

		for _, url in ipairs(files) do
			local path = to_path(url)
			local current = read_xattr(path)
			if current ~= "" then
				local kept = {}
				for t in current:gmatch("[^,]+") do
					local tt = trim(t)
					if not to_remove[tt] then
						kept[#kept + 1] = tt
					end
				end

				if #kept == 0 then
					Command("setfattr"):arg({ "-x", "user.xdg.tags", "--", path }):output()
					set_state(path, "")
				else
					local new_val = table.concat(kept, ",")
					Command("setfattr"):arg({ "-n", "user.xdg.tags", "-v", new_val, "--", path }):output()
					set_state(path, new_val)
				end
			end
		end
	elseif action == "clear" then
		for _, url in ipairs(files) do
			local path = to_path(url)
			Command("setfattr"):arg({ "-x", "user.xdg.tags", "--", path }):output()
			set_state(path, "")
		end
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
