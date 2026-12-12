-- gf that also understands location suffixes:
--   path/file.md          -> open file
--   path/file.md:344      -> open file at line 344
--   path/file.md:344:7    -> open file at line 344, column 7
--   path/file.md:344-346  -> open and highlight lines 344..346 in visual mode
-- Every form opens the target in a new dwindle split (see dwindle.lua).
local M = {}

-- Characters that can appear in a "path:line-line" token on one line of text.
local TOKEN_PATTERN = "[%w%._~/:%-#%?=&]+"

local function token_at_cursor()
    local line = vim.api.nvim_get_current_line()
    local col = vim.api.nvim_win_get_cursor(0)[2]

    local init = 1
    while true do
        local start_col, end_col = line:find(TOKEN_PATTERN, init)
        if not start_col then
            return nil
        end
        if col >= start_col - 1 and col < end_col then
            return line:sub(start_col, end_col)
        end
        init = end_col + 1
    end
end

local function parse(token)
    local path, first, last, column

    path, first, last = token:match("^(.-):(%d+)%-(%d+)$")
    if not path then
        path, first, column = token:match("^(.-):(%d+):(%d+)$")
    end
    if not path then
        path, first = token:match("^(.-):(%d+)$")
    end
    if not path then
        return token, nil, nil, nil
    end

    first = tonumber(first)
    return path, first, tonumber(last) or first, tonumber(column)
end

local function locate(path)
    local buffer_dir = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(0), ":p:h")
    local candidates = {
        vim.fn.fnamemodify(path, ":p"),
        buffer_dir .. "/" .. path,
    }

    for _, candidate in ipairs(candidates) do
        if vim.fn.filereadable(candidate) == 1 then
            return vim.fs.normalize(candidate)
        end
    end
end

-- Prose often glues punctuation to a path: "(path/file.md:10)." -> drop it.
local function locate_path(path)
    return locate(path) or locate((path:gsub("[%.,;%)%]]+$", "")))
end

local function open_in_split(file, line, column)
    local bufnr = vim.fn.bufadd(file)
    pcall(vim.fn.bufload, bufnr)
    require("dwindle").open(bufnr, line, column and column - 1 or 0)
end

function M.select(line, last_line, column)
    local line_count = vim.api.nvim_buf_line_count(0)
    line = math.min(line, line_count)
    last_line = math.min(last_line or line, line_count)

    vim.api.nvim_win_set_cursor(0, { line, math.max((column or 1) - 1, 0) })
    if last_line > line then
        vim.cmd("normal! V")
        vim.api.nvim_win_set_cursor(0, { last_line, 0 })
    end
end

function M.goto_file()
    local token = token_at_cursor()
    if token then
        local path, line, last_line, column = parse(token)
        local file = locate_path(path)
        if file then
            open_in_split(file, line, column)
            if line then
                M.select(line, last_line, column)
            end
            return
        end
    end

    -- Nothing we recognize: keep the builtin behaviour, without the error.
    if not pcall(vim.cmd, "normal! gf") then
        vim.notify("No file under cursor", vim.log.levels.WARN)
    end
end

return M
