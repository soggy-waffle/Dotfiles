-- Paste an image from the system clipboard into ./screenshots.
--
--   <leader>gp  save clipboard image as screenshots/<date>_<time>.png
--               and insert a link at the cursor.
--   R           press once just after paste to rename the file
--               in a popup. <CR> or :wq saves. q cancels.
--               Later R does the normal replace-mode job.
--
-- Needs one clipboard tool: wl-paste (Wayland), xclip (X11),
-- or pngpaste (macOS).

local M = {}

local pending = nil ---@type table|nil active paste that R can rename
local popup = nil ---@type table|nil open rename popup
local seq = 0
local RENAME_TIMEOUT_MS = 30 * 1000
local LISTENER_GROUP = "PasteImageRename"

local function file_has_bytes(path)
	local size = vim.fn.getfsize(path)
	return size ~= nil and size > 0
end

local function have_clipboard_tool()
	return vim.fn.executable("wl-paste") == 1
		or vim.fn.executable("xclip") == 1
		or vim.fn.executable("pngpaste") == 1
end

local function save_clipboard_image(path)
	vim.fn.delete(path)
	if vim.fn.executable("wl-paste") == 1 then
		local types = vim.fn.system({ "wl-paste", "--list-types" }) or ""
		if types:match("image/png") then
			vim.fn.system("wl-paste --type image/png > " .. vim.fn.shellescape(path))
		elseif types:match("image/jpeg") then
			vim.fn.system("wl-paste --type image/jpeg > " .. vim.fn.shellescape(path))
		end
		if file_has_bytes(path) then
			return true
		end
	end
	if vim.fn.executable("xclip") == 1 then
		vim.fn.system("xclip -selection clipboard -t image/png -o > " .. vim.fn.shellescape(path) .. " 2>/dev/null")
		if file_has_bytes(path) then
			return true
		end
	end
	if vim.fn.executable("pngpaste") == 1 then
		vim.fn.system({ "pngpaste", path })
		if file_has_bytes(path) then
			return true
		end
	end
	vim.fn.delete(path)
	if have_clipboard_tool() then
		return false, "clipboard has no image"
	end
	return false, "install wl-paste, xclip, or pngpaste"
end

local function split_parts(p)
	local t = {}
	for part in p:gmatch("[^/]+") do
		t[#t + 1] = part
	end
	return t
end

-- Path to target, relative from from_dir. Both must be absolute.
local function relpath(target, from_dir)
	local t, f = split_parts(target), split_parts(from_dir)
	local i = 1
	while i <= #t and i <= #f and t[i] == f[i] do
		i = i + 1
	end
	local parts = {}
	for _ = i, #f do
		parts[#parts + 1] = ".."
	end
	for j = i, #t do
		parts[#parts + 1] = t[j]
	end
	if #parts == 0 then
		return t[#t] or "."
	end
	return table.concat(parts, "/")
end

local function format_link(rel, bufnr)
	local ft = vim.bo[bufnr].filetype
	local ext = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(bufnr), ":e"):lower()
	if ft == "markdown" or ext == "md" or ext == "markdown" then
		-- Second value: cursor moves inside the [] alt text.
		return "![](" .. rel .. ")", 2
	elseif ft == "typst" or ext == "typ" then
		return '#image("' .. rel .. '")'
	end
	return rel
end

function M.stop_listening()
	if pending and pending.bufnr and vim.api.nvim_buf_is_valid(pending.bufnr) then
		pcall(vim.keymap.del, "n", "R", { buffer = pending.bufnr })
	end
	pcall(vim.api.nvim_clear_autocmds, { group = LISTENER_GROUP })
end

function M.cancel()
	M.stop_listening()
	pending = nil
end

local function clean_name(raw, old_name)
	local name = vim.trim(raw or "")
	if name == "" then
		return nil, "empty name"
	end
	name = vim.fn.fnamemodify(name, ":t")
	if name == "" or name == "." or name == ".." then
		return nil, "bad name"
	end
	if vim.fn.fnamemodify(name, ":e") == "" then
		local ext = vim.fn.fnamemodify(old_name, ":e")
		if ext ~= "" then
			name = name .. "." .. ext
		end
	end
	return name
end

local function apply_rename(item, new_name)
	local old_name = vim.fn.fnamemodify(item.path, ":t")
	if new_name == old_name then
		return true
	end
	local new_path = item.dir .. "/" .. new_name
	if vim.fn.filereadable(new_path) == 1 or vim.fn.isdirectory(new_path) == 1 then
		vim.notify("File exists: " .. new_name, vim.log.levels.ERROR)
		return false
	end
	if vim.fn.rename(item.path, new_path) ~= 0 then
		vim.notify("Rename failed", vim.log.levels.ERROR)
		return false
	end
	if item.bufnr and vim.api.nvim_buf_is_valid(item.bufnr) then
		local lines = vim.api.nvim_buf_get_lines(item.bufnr, 0, -1, false)
		for i, line in ipairs(lines) do
			local s, e = line:find(old_name, 1, true)
			if s then
				vim.api.nvim_buf_set_lines(
					item.bufnr,
					i - 1,
					i,
					false,
					{ line:sub(1, s - 1) .. new_name .. line:sub(e + 1) }
				)
				break
			end
		end
	end
	vim.notify("Renamed to " .. new_name, vim.log.levels.INFO)
	return true
end

-- <CR> in the popup: rename from the buffer line.
function M.confirm_rename()
	local p = popup
	if not p then
		return
	end
	if not vim.api.nvim_buf_is_valid(p.buf) then
		popup = nil
		return
	end
	local line = vim.api.nvim_buf_get_lines(p.buf, 0, 1, false)[1]
	local new_name, err = clean_name(line, p.old_name)
	if not new_name then
		vim.notify("Rename cancelled: " .. err, vim.log.levels.WARN)
		return
	end
	if new_name == p.old_name then
		M.close_popup()
		return
	end
	if not apply_rename(p.item, new_name) then
		return -- keep popup open on error
	end
	popup = nil
	pending = nil
	pcall(vim.api.nvim_win_close, p.win, true)
	pcall(vim.api.nvim_buf_delete, p.buf, { force = true })
	vim.fn.delete(p.tmp)
end

-- q in the popup: close without rename.
function M.close_popup()
	local p = popup
	if not p then
		return
	end
	popup = nil
	pending = nil
	pcall(vim.api.nvim_win_close, p.win, true)
	pcall(vim.api.nvim_buf_delete, p.buf, { force = true })
	vim.fn.delete(p.tmp)
end

-- Popup closed by other means (:wq, :q, ZZ, :x).
-- Uses the saved temp file, so :wq and ZZ apply the rename.
function M.on_popup_closed()
	local p = popup
	if not p then
		return
	end
	popup = nil
	pending = nil
	local saved = vim.fn.readfile(p.tmp)
	vim.fn.delete(p.tmp)
	if vim.api.nvim_buf_is_valid(p.buf) then
		pcall(vim.api.nvim_buf_delete, p.buf, { force = true })
	end
	local new_name, _ = clean_name(saved[1], p.old_name)
	if new_name and new_name ~= p.old_name then
		apply_rename(p.item, new_name)
	end
end

-- One-shot R: rename the just-pasted file. Any other action cancels it.
function M.rename_popup()
	local item = pending
	M.stop_listening()
	pending = nil
	if popup then
		return
	end
	if not item or vim.fn.filereadable(item.path) ~= 1 then
		vim.notify("Nothing to rename", vim.log.levels.WARN)
		return
	end
	local old_name = vim.fn.fnamemodify(item.path, ":t")
	local tmp = vim.fn.tempname() .. "-image-rename.txt"
	vim.fn.writefile({ old_name }, tmp)
	local buf = vim.api.nvim_create_buf(true, false)
	if not pcall(vim.api.nvim_buf_set_name, buf, tmp) then
		vim.fn.delete(tmp)
		vim.notify("Cannot open rename popup", vim.log.levels.ERROR)
		return
	end
	vim.bo[buf].bufhidden = "wipe"
	vim.bo[buf].swapfile = false
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, { old_name })
	vim.bo[buf].modified = false

	local width = math.max(34, math.min(72, #old_name + 6))
	local row = math.max(0, math.floor((vim.o.lines - 3) / 2))
	local col = math.max(0, math.floor((vim.o.columns - width) / 2))
	local win = vim.api.nvim_open_win(buf, true, {
		relative = "editor",
		width = width,
		height = 1,
		row = row,
		col = col,
		style = "minimal",
		border = "rounded",
		title = " Rename image ",
		title_pos = "center",
		footer = " <CR>/:wq save - q cancel ",
		footer_pos = "center",
	})
	popup = { buf = buf, win = win, item = item, old_name = old_name, tmp = tmp }
	vim.keymap.set({ "n", "i" }, "<CR>", function()
		M.confirm_rename()
	end, { buffer = buf, silent = true })
	vim.keymap.set("n", "q", function()
		M.close_popup()
	end, { buffer = buf, silent = true, nowait = true })
	vim.api.nvim_create_autocmd("WinClosed", {
		pattern = tostring(win),
		once = true,
		callback = function()
			M.on_popup_closed()
		end,
	})
end

function M.paste()
	M.cancel()
	local buf = vim.api.nvim_get_current_buf()
	if not vim.bo[buf].modifiable then
		vim.notify("Paste image: buffer is not writable", vim.log.levels.ERROR)
		return
	end
	local dir = vim.fn.getcwd() .. "/screenshots"
	vim.fn.mkdir(dir, "p")
	local stamp = os.date("%Y-%m-%d_%H-%M-%S")
	local path = dir .. "/" .. stamp .. ".png"
	local i = 1
	while vim.fn.filereadable(path) == 1 do
		i = i + 1
		path = dir .. "/" .. stamp .. "_" .. i .. ".png"
	end
	local ok, err = save_clipboard_image(path)
	if not ok then
		vim.notify("Paste image: " .. (err or "failed"), vim.log.levels.ERROR)
		return
	end
	local bufname = vim.api.nvim_buf_get_name(buf)
	local from = vim.fn.getcwd()
	if bufname ~= "" then
		from = vim.fn.fnamemodify(bufname, ":p:h")
	end
	local link, alt_off = format_link(relpath(path, from), buf)
	local cursor = vim.api.nvim_win_get_cursor(0)
	local row, col = cursor[1], cursor[2]
	local line = vim.api.nvim_get_current_line()
	vim.api.nvim_set_current_line(line:sub(1, col) .. link .. line:sub(col + 1))
	local last = vim.api.nvim_buf_line_count(buf)
	if row < 1 then
		row = 1
	elseif row > last then
		row = last
	end
	vim.api.nvim_win_set_cursor(0, { row, col + (alt_off or #link) })

	seq = seq + 1
	local my = seq
	pending = { path = path, bufnr = buf, dir = dir, seq = my }
	local group = vim.api.nvim_create_augroup(LISTENER_GROUP, { clear = true })
	vim.keymap.set("n", "R", function()
		M.rename_popup()
	end, { buffer = buf, silent = true, desc = "Rename pasted image" })
	vim.api.nvim_create_autocmd({ "CursorMoved", "InsertEnter", "BufLeave" }, {
		group = group,
		buffer = buf,
		once = true,
		callback = function()
			if pending and pending.seq == my then
				M.cancel()
			end
		end,
	})
	vim.defer_fn(function()
		if pending and pending.seq == my and not popup then
			M.cancel()
		end
	end, RENAME_TIMEOUT_MS)
	vim.notify(
		"Saved " .. vim.fn.fnamemodify(path, ":t") .. " - press R to rename",
		vim.log.levels.INFO
	)
end

return M
