-- Format diagnostics so virtual lines stay within the visible window.
local function format_virtual_line_diagnostic(diagnostic)
    local window_number = vim.api.nvim_get_current_win()
    local gutter_width = vim.fn.getwininfo(window_number)[1].textoff
    local line_text = vim.api.nvim_buf_get_lines(0, diagnostic.lnum, diagnostic.lnum + 1, false)[1] or ""
    local diagnostic_column_text = vim.fn.strcharpart(line_text, 0, diagnostic.col)
    local diagnostic_column_width = vim.fn.strdisplaywidth(diagnostic_column_text)
    local available_width = vim.api.nvim_win_get_width(window_number) - gutter_width - diagnostic_column_width - 6
    local maximum_message_width = math.max(20, available_width)
    local wrapped_message_lines = vim.fn.split(vim.fn.trim(diagnostic.message), [[\s\+]], true)
    local formatted_lines = {}
    local current_line = ""

    for _, word in ipairs(wrapped_message_lines) do
        local next_line = current_line == "" and word or (current_line .. " " .. word)
        if vim.fn.strdisplaywidth(next_line) <= maximum_message_width then
            current_line = next_line
        else
            if current_line ~= "" then
                table.insert(formatted_lines, current_line)
            end
            current_line = word
        end
    end

    if current_line ~= "" then
        table.insert(formatted_lines, current_line)
    end

    return table.concat(formatted_lines, "\n")
end

vim.diagnostic.config({
    virtual_text = false,
    virtual_lines = {
        current_line = true,
        format = format_virtual_line_diagnostic,
    },
    float = {
        border = "rounded",
        source = "if_many",
    },
})

local blink_capabilities = require("blink.cmp").get_lsp_capabilities()
local maximum_lsp_line_count = 1000

vim.api.nvim_set_hl(0, "TodoFloatNormal", { bg = "NONE" })
vim.api.nvim_set_hl(0, "TodoFloatBorder", { bg = "NONE", fg = "#555555" })

vim.lsp.handlers["textDocument/hover"] = function(err, result, ctx, config)
    config = vim.tbl_deep_extend("force", config or {}, {
        border = "double",
    })

    local buffer_number, window_number = vim.lsp.handlers.hover(err, result, ctx, config)
    if window_number and vim.api.nvim_win_is_valid(window_number) then
        vim.wo[window_number].winhighlight = "Normal:TodoFloatNormal,NormalFloat:TodoFloatNormal,FloatBorder:TodoFloatBorder"
    end

    return buffer_number, window_number
end

-- Return whether a buffer should have LSP disabled for size reasons.
local function is_buffer_too_big(buffer_number)
    return vim.api.nvim_buf_line_count(buffer_number) > maximum_lsp_line_count
end

-- Open quickfix after diagnostic navigation when entries exist.
local function open_quickfix_if_diagnostics_exist()
    if type(_G.open_quickfix_if_diagnostics_exist) == "function" then
        _G.open_quickfix_if_diagnostics_exist()
    end
end


-- Apply buffer-local LSP keymaps.
local function set_lsp_keymaps(buffer_number)
    vim.keymap.set("n", "<leader>rn", vim.lsp.buf.rename, { buffer = buffer_number })
    vim.keymap.set("n", "<leader>ca", vim.lsp.buf.code_action, { buffer = buffer_number })
    vim.keymap.set("n", "gD", vim.lsp.buf.definition, { buffer = buffer_number })
    vim.keymap.set("n", "gd", require("dwindle").goto_definition, { buffer = buffer_number })
    vim.keymap.set("n", "gi", vim.lsp.buf.implementation, { buffer = buffer_number })
    vim.keymap.set("n", "K", vim.lsp.buf.hover, { buffer = buffer_number })
    vim.keymap.set("n", "<leader>zz", vim.lsp.buf.format, { buffer = buffer_number })
    vim.keymap.set("n", "<leader>gr", vim.lsp.buf.references, { buffer = buffer_number })
    vim.keymap.set("n", "[d", function()
        vim.diagnostic.goto_prev()
        open_quickfix_if_diagnostics_exist()
    end, { buffer = buffer_number })
    vim.keymap.set("n", "]d", function()
        vim.diagnostic.goto_next()
        open_quickfix_if_diagnostics_exist()
    end, { buffer = buffer_number })
    vim.keymap.set("n", "<leader>hh", function()
        local enabled = vim.lsp.inlay_hint.is_enabled({ bufnr = buffer_number })
        vim.lsp.inlay_hint.enable(not enabled, { bufnr = buffer_number })
    end, { buffer = buffer_number, desc = "Toggle inlay hints" })
    vim.keymap.set("n", "<leader>hd", function()
        if vim.diagnostic.is_enabled() then
            vim.diagnostic.enable(false)
            vim.notify("Diagnostics Disabled")
        else
            vim.diagnostic.enable(true)
            vim.notify("Diagnostics Enabled")
        end
    end, { buffer = buffer_number, desc = "Toggle diagnostics" })
end

-- Configure LSP servers with native Neovim APIs.
vim.lsp.config("gopls", {
    cmd = { "gopls" },
    filetypes = { "go", "gomod", "gowork", "gotmpl" },
    root_markers = { "go.mod", "go.work", ".git" },
    capabilities = blink_capabilities,
    settings = {
        gopls = {
            hints = {
                assignVariableTypes = true,
                compositeLiteralFields = true,
                compositeLiteralTypes = true,
                constantValues = true,
                functionTypeParameters = true,
                parameterNames = true,
                rangeVariableTypes = true,
            },
        },
    },
})

vim.lsp.config("rust_analyzer", {
    cmd = { "rust-analyzer" },
    filetypes = { "rust" },
    root_markers = { "Cargo.toml", "rust-project.json", ".git" },
    capabilities = blink_capabilities,

    settings = {
        ["rust-analyzer"] = {
            check = {
                command = "check",
            },
        },
    },
})
vim.lsp.config("marksman", {
    cmd = { "marksman" },
    filetypes = { "markdown" },
    capabilities = blink_capabilities,
})

vim.lsp.config("ts_ls", {
    cmd = { "typescript-language-server", "--stdio" },
    filetypes = { "typescript", "typescriptreact", "javascript", "javascriptreact" },
    root_markers = { "vite.config.ts", "vite.config.js", "package.json", "tsconfig.json", "jsconfig.json", ".git" },
    capabilities = blink_capabilities,
    settings = {
        typescript = {
            inlayHints = {
                includeInlayParameterNameHints = "all",
                includeInlayParameterNameHintsWhenArgumentMatchesName = false,
                includeInlayFunctionParameterTypeHints = true,
                includeInlayVariableTypeHints = true,
                includeInlayPropertyDeclarationTypeHints = true,
                includeInlayFunctionLikeReturnTypeHints = true,
                includeInlayEnumMemberValueHints = true,
            },
        },
    },
})

vim.lsp.config("vtsls", {
	cmd = { "vtsls", "--stdio" },

	filetypes = {
		"typescript",
		"typescriptreact",
		"javascript",
		"javascriptreact",
		"svelte",
	},

	root_markers = {
		"package.json",
		"tsconfig.json",
		"jsconfig.json",
		"vite.config.ts",
		"vite.config.js",
		".git",
	},

	capabilities = blink_capabilities,

	settings = {
		typescript = {
			inlayHints = {
				parameterNames = { enabled = "all" },
				parameterTypes = { enabled = true },
				variableTypes = { enabled = true },
				propertyDeclarationTypes = { enabled = true },
				functionLikeReturnTypes = { enabled = true },
				enumMemberValues = { enabled = true },
			},
		},

		javascript = {
			inlayHints = {
				parameterNames = { enabled = "all" },
				parameterTypes = { enabled = true },
				variableTypes = { enabled = true },
				propertyDeclarationTypes = { enabled = true },
				functionLikeReturnTypes = { enabled = true },
				enumMemberValues = { enabled = true },
			},
		},

		vtsls = {
			autoUseWorkspaceTsdk = true,
		},
	},
})


vim.lsp.config("svelte", {
    cmd = { "bunx", "svelteserver", "--stdio" },
    filetypes = { "svelte" },
    root_markers = { "package.json", "svelte.config.js", ".git" },
    capabilities = blink_capabilities,
})

vim.lsp.config("ty", {
    cmd = { "ty", "server" },
    filetypes = { "python" },
    root_markers = { "ty.toml", "pyproject.toml", "setup.py", "setup.cfg", "requirements.txt", ".git" },
    capabilities = blink_capabilities,
})

vim.lsp.enable({ "gopls", "marksman", "ts_ls", "svelte", "vtsls", "rust_analyzer", "ty" })

vim.api.nvim_create_autocmd("LspAttach", {
    desc = "Set LSP keymaps and disable LSP for large buffers",
    group = vim.api.nvim_create_augroup("UserConfigLspAttach", { clear = true }),
    callback = function(args)
        local buffer_number = args.buf
        local client = vim.lsp.get_client_by_id(args.data.client_id)
        if not client then
            return
        end

        set_lsp_keymaps(buffer_number)


        if is_buffer_too_big(buffer_number) then
            vim.defer_fn(function()
                vim.lsp.buf_detach_client(buffer_number, client.id)
                vim.notify(
                    "LSP disabled for large file (>" .. maximum_lsp_line_count .. " lines)",
                    vim.log.levels.WARN
                )
            end, 10)
        end
    end,
})
