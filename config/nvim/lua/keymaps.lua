-- dwindle splits plus gD for definition in a new split (see dwindle.lua).
vim.keymap.set("n", "<C-w><CR>", function()
    require("dwindle").split()
end, { desc = "Dwindle split" })
vim.keymap.set("n", "<C-CR>", function()
    require("dwindle").split()
end, { desc = "Dwindle split" })
vim.keymap.set("n", "gD", function()
    require("dwindle").goto_definition()
end, { desc = "Go to definition in dwindle split" })
vim.keymap.set("n", "<M-P>", function()
    require("statusline").toggle()
end, { desc = "Toggle statusline" })

local silent = { noremap = true, silent = true }

-- File and buffer navigation.
vim.keymap.set("n", "<leader>pv", function()
    require("mini.files").open()
end, { desc = "Open file explorer" })
vim.keymap.set("n", "<leader>n", "<C-^>", silent)
vim.keymap.set("n", "<leader>o", function()
    require("fzf-lua").buffers()
end, { desc = "Find buffers" })
vim.keymap.set("n", "<leader>tt", function()
    vim.cmd("e ~/Projects/gnosis/stuff/Personal/Today.md")
end, { desc = "Open Today file" })
vim.keymap.set("n", "<leader>tl", function()
    require("tmux-nvim").list_comments()
end, { desc = "List commentary" })
vim.keymap.set("n", "<leader>d", function()
    require("tmux-nvim").delete_all()
end, { desc = "Delete all commentary" })
vim.keymap.set("n", "<leader>c", function()
    require("tmux-nvim").copy_all()
end, { desc = "Copy commentary" })
vim.keymap.set("n", "<leader>s", function()
    require("tmux-nvim").send_all({ submit = false })
end, { desc = "Send commentary" })
vim.keymap.set("n", "<leader>S", function()
    require("tmux-nvim").send_all({ submit = true })
end, { desc = "Send commentary with enter" })
vim.keymap.set("n", "<leader>l", "<cmd>e!<CR>", { desc = "Reload current file" })
-- gf understands "path:line", "path:line:col" and "path:start-end"; the
-- range form opens the file and highlights the range in visual mode.
vim.keymap.set("n", "gf", function()
    require("goto_file").goto_file()
end, { desc = "Go to file under cursor" })
vim.keymap.set("n", "<C-q>", "<cmd>wq!<CR>", silent)

-- Search and picker keymaps.
vim.keymap.set("n", "<leader>ff", function()
    require("fzf-lua").files()
end, { desc = "Find files" })
vim.keymap.set("n", "<leader>fg", function()
    require("fzf-lua").live_grep()
end, { desc = "Live grep" })
vim.keymap.set("n", "<leader>fd", function()
    require("fzf-lua").diagnostics_document()
end, { desc = "Document diagnostics" })
vim.keymap.set("n", "<leader>fs", function()
    require("fzf-lua").lsp_document_symbols()
end, { desc = "Document symbols" })
vim.keymap.set("n", "<leader>fm", function()
    require("fzf-lua").marks()
end, { desc = "Find marks" })
vim.keymap.set("n", "<leader>gb", function()
    require("fzf-lua").git_branches()
end, { desc = "Git branches" })
vim.keymap.set("n", "<leader>gc", function()
    require("fzf-lua").git_commits()
end, { desc = "Git commits" })


-- Clipboard keymaps.
vim.keymap.set("v", "gy", '"+y', silent)
vim.keymap.set("n", "gp", '"+p', silent)
vim.keymap.set("v", "gp", '"_d"+P', silent)

-- Paste image from clipboard to ./screenshots. Press R once after
-- paste to rename the file in a popup.
vim.keymap.set("n", "<leader>gp", function()
    require("paste_image").paste()
end, { desc = "Paste image from clipboard" })




-- tmux-nvim comments (replaces custom review.lua and herdr-nvim).
vim.keymap.set("n", "<leader><leader>", function()
    require("tmux-nvim").comment_line()
end, { desc = "tmux-nvim: comment line" })
vim.keymap.set("x", "<leader><leader>", function()
    require("tmux-nvim").comment_selection()
end, { desc = "tmux-nvim: comment selection" })
vim.keymap.set("v", "<leader><leader>", function()
    require("tmux-nvim").comment_selection()
end, { desc = "tmux-nvim: comment selection" })

-- Editing helpers.
vim.keymap.set("i", "<C-c>", "<Esc>")
vim.keymap.set("i", "<C-l>", "-", { desc = "Insert -" })
vim.keymap.set("n", "<C-c>", "<cmd>nohlsearch<CR>", { desc = "Clear search highlighting", silent = true })
-- Neovim's default <C-L> clears multicursors, but <C-l> is mapped to
-- window navigation above. Use q<Esc> to clear all multicursors instead.
local multicursor_ns = vim.api.nvim_create_namespace("nvim.multicursor")
vim.keymap.set("n", "q<Esc>", function()
    vim.api.nvim_buf_clear_namespace(0, multicursor_ns, 0, -1)
end, { desc = "Clear all multicursors" })
vim.keymap.set("v", "J", ":m '>+1<CR>gv=gv", { desc = "Move selection down" })
vim.keymap.set("v", "K", ":m '<-2<CR>gv=gv", { desc = "Move selection up" })
vim.keymap.set("v", "<", "<gv", { desc = "Unindent and keep selection" })
vim.keymap.set("v", ">", ">gv", { desc = "Indent and keep selection" })
vim.keymap.set("n", "J", "mzJ`z", { desc = "Join lines without moving cursor" })

-- Screen-line movement: j/k follow wrapped lines like gj/gk. A typed count
-- (e.g. 5j) falls back to real-line movement so relative-number jumps work;
-- operators are left alone so dj/ck/yk still act on real lines like dd.
local function screen_line_key(fallback, wrapped)
    return 'v:count ? ' .. string.format("'%s'", fallback) .. " : " .. string.format("'%s'", wrapped)
end
for _, key in ipairs({ { "j", "gj" }, { "k", "gk" } }) do
    vim.keymap.set("n", key[1], screen_line_key(key[1], key[2]), { expr = true, silent = true, desc = "Move down (screen line)" })
    vim.keymap.set("x", key[1], screen_line_key(key[1], key[2]), { expr = true, silent = true, desc = "Extend selection (screen line)" })
end
vim.keymap.set("n", "<C-d>", "<C-d>zz", { desc = "Move down with cursor centered" })
vim.keymap.set("n", "<C-u>", "<C-u>zz", { desc = "Move up with cursor centered" })
vim.keymap.set("n", "n", "nzzzv", { desc = "Next search result centered" })
vim.keymap.set("n", "N", "Nzzzv", { desc = "Previous search result centered" })


vim.keymap.set("n", "<leader>ab", function()
    vim.api.nvim_put({ "```", "", "```" }, "l", true, true)
    vim.api.nvim_feedkeys("k", "n", true)
end, { desc = "Insert markdown code block" })



-- Window navigation and zoom.
local function toggle_zoom()
    if vim.fn.winnr("$") > 1 then
        require("mini.misc").zoom(0, { border = "none" })
    end
end
-- vim.keymap.set("n", "<leader>z", toggle_zoom, { desc = "Toggle zoom fullscreen" })
vim.keymap.set("n", "<C-f>", toggle_zoom, { desc = "Toggle zoom fullscreen" })
vim.keymap.set("n", "<C-t>", function()
    require("focus").focus_toggle()
end, { desc = "Toggle focus autoresize" })
vim.keymap.set("n", "<C-h>", "<cmd>wincmd h<CR>", silent)
vim.keymap.set("n", "<C-j>", "<cmd>wincmd j<CR>", silent)
vim.keymap.set("n", "<C-k>", "<cmd>wincmd k<CR>", silent)
vim.keymap.set("n", "<C-l>", "<cmd>wincmd l<CR>", silent)

-- Quickfix and location list helpers.
local function open_quickfix_if_diagnostics_exist()
    vim.diagnostic.setqflist()
    local quickfix_list = vim.fn.getqflist()
    if #quickfix_list > 0 then
        vim.cmd("copen")
    end
end

local function smart_qf_loc_next()
    if vim.fn.getloclist(0, { winid = 0 }).winid ~= 0 then
        local location_list = vim.fn.getloclist(0, { idx = 0, size = 0 })
        if location_list.idx == location_list.size then
            vim.cmd("lfirst")
        else
            vim.cmd("lnext")
        end
    elseif vim.fn.getqflist({ winid = 0 }).winid ~= 0 then
        local quickfix_list = vim.fn.getqflist({ idx = 0, size = 0 })
        if quickfix_list.idx == quickfix_list.size then
            vim.cmd("cfirst")
        else
            vim.cmd("cnext")
        end
    end
    vim.cmd("normal! zz")
end

local function smart_qf_loc_prev()
    if vim.fn.getloclist(0, { winid = 0 }).winid ~= 0 then
        local location_list = vim.fn.getloclist(0, { idx = 0 })
        if location_list.idx == 1 then
            vim.cmd("llast")
        else
            vim.cmd("lprev")
        end
    elseif vim.fn.getqflist({ winid = 0 }).winid ~= 0 then
        local quickfix_list = vim.fn.getqflist({ idx = 0 })
        if quickfix_list.idx == 1 then
            vim.cmd("clast")
        else
            vim.cmd("cprev")
        end
    end
    vim.cmd("normal! zz")
end

local function toggle_quickfix_window()
    for _, window in ipairs(vim.fn.getwininfo()) do
        if window.quickfix == 1 then
            vim.cmd("cclose")
            return
        end
    end
    vim.cmd("copen")
end

vim.keymap.set("n", "<leader>q", toggle_quickfix_window, { desc = "Toggle quickfix" })
vim.keymap.set("n", "<C-n>", smart_qf_loc_next, silent)
vim.keymap.set("n", "<C-p>", smart_qf_loc_prev, silent)

_G.open_quickfix_if_diagnostics_exist = open_quickfix_if_diagnostics_exist

-- Toggle LSP autocomplete. Buffer, path, snippets still work.
vim.keymap.set("n", "<leader>ac", function()
    vim.g.blink_lsp_enabled = not vim.g.blink_lsp_enabled
    require("blink.cmp").hide()
    vim.notify("LSP autocomplete " .. (vim.g.blink_lsp_enabled and "Enabled" or "Disabled"))
end, { desc = "Toggle LSP autocomplete" })
