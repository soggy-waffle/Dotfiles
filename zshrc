# History
HISTSIZE=50
SAVEHIST=50
HISTFILE=~/.zsh_history
setopt SHARE_HISTORY
setopt HIST_IGNORE_DUPS

# Basic completion
# Basic completion
autoload -U compinit; compinit

source ~/.config/fzf-tab/fzf-tab.plugin.zsh

zstyle ':completion:*' menu select
zstyle ':completion:*' matcher-list 'm:{a-z}={A-Za-z}'

# fzf-tab
zstyle ':fzf-tab:*' fzf-bindings \
    'tab:down' \
    'shift-tab:up' \
    'space:toggle'

# Vi mode

bindkey -v

alias count='termdown'

# Your aliases (converted from fish)
alias rr='XDG_DATA_HOME="$HOME/.config" command tuicr'
alias npm='bun'
alias rm="trash-put"
alias ls='ls --color=auto'
alias grep='grep --color=auto'
alias lz='lazygit'
alias n='nvim'
alias i='ink'
alias t='tmux'
alias c='claude --dangerously-skip-permissions'
# cc   -> cargo check, errors only (warnings muted)
# cc a -> cargo check with warnings
cc() {
    if [[ "$1" == a ]]; then
        shift
        cargo check "$@"
    else
        RUSTFLAGS="-A warnings ${RUSTFLAGS}" cargo check "$@"
    fi
}
alias cf='cargo fmt'
alias cb='cargo build --release'
alias cl='cargo fmt && cargo clippy --all-targets --all-features -- -D warnings'
alias mn='touch "$(date +%F).md" && echo "Created $(date +%F).md"'


# ── eza ───────────────────────────────────────────────────────────────────────
alias ls='eza --icons --group-directories-first'
alias la='eza --icons --group-directories-first -a'
alias ll='eza --icons --group-directories-first -la --git'
alias lt='eza --icons --tree --level=5 --group-directories-first'
alias lta='eza --icons --tree --level=5 --group-directories-first -a'

# Git Diff
gds() { git diff "${1:-main}" | delta --side-by-side }
_gds() { compadd $(git branch --format='%(refname:short)' 2>/dev/null) }
compdef _gds gds

# Cargo test function
ct() {
    local flags=""
    local ignored=false
    local release=false
    local nocapture=false
    local show_warnings=false
    local crate=""
    local test_name=""

    # Parse first argument for flags
    # Flags:
    # i - ignored tests (--ignored)
    # r - release mode (--release)
    # v - verbose/print (replaces 'p') (--nocapture)
    # w - show warnings (hidden by default)
    # flags combine in any order, e.g. rviw, wirv, w
    if [[ $# -gt 0 && "$1" =~ ^[irvw]+$ ]]; then
        flags="$1"
        shift

        [[ "$flags" == *i* ]] && ignored=true
        [[ "$flags" == *r* ]] && release=true
        # Changed 'p' to 'v' for nocapture/verbose output
        [[ "$flags" == *v* ]] && nocapture=true
        [[ "$flags" == *w* ]] && show_warnings=true
    fi

    # Parse remaining arguments
    if [ $# -eq 1 ]; then
        # Check if it's a crate name or test name
        if cargo metadata --no-deps --format-version 1 2>/dev/null | grep -q "\"name\":\"$1\""; then
            crate="$1"
        else
            test_name="$1"
        fi
    elif [ $# -eq 2 ]; then
        crate="$1"
        test_name="$2"
    fi

    # Build command
    local cmd="cargo test"

    # RUSTFLAGS: warnings hidden unless 'w' is in the flags; native CPU in release
    local -a rustflags=()
    [ "$release" = true ] && rustflags+=("-C target-cpu=native")
    [ "$show_warnings" = false ] && rustflags+=("-A warnings")
    [ "$release" = true ] && cmd="$cmd --release"
    [ ${#rustflags} -gt 0 ] && cmd="RUSTFLAGS=\"${rustflags[*]}\" $cmd"

    # Add package flag if crate specified
    if [ -n "$crate" ]; then
        cmd="$cmd -p $crate"
    fi

    # Add test name if specified
    if [ -n "$test_name" ]; then
        cmd="$cmd $test_name"
    fi

    # Add test arguments
    cmd="$cmd --"

    if [ "$ignored" = true ]; then
        cmd="$cmd --ignored"
    fi

    if [ "$nocapture" = true ]; then
        cmd="$cmd --nocapture"
    fi

    # Execute
    eval $cmd
}

# Cargo run function (compact flags: i=info, t=trace, r=release+native, v=verbose)
cr() {
    local release=false
    local verbose=false
    local rust_log="info"  # default

    # Parse first argument for compact flags
    if [[ $# -gt 0 && "$1" =~ ^[irvt]+$ ]]; then
        local flags="$1"
        shift
        [[ "$flags" == *r* ]] && release=true
        [[ "$flags" == *v* ]] && verbose=true
        [[ "$flags" == *t* ]] && rust_log="trace"
    fi

    # Build args array (safe, no eval)
    local -a args=(run)
    [[ "$verbose" = true ]] && args+=(--verbose)
    [[ "$release" = true ]] && args+=(--release)
    args+=("$@")

    # Execute — RUST_LOG and RUSTFLAGS scoped to single command
    if [ "$release" = true ]; then
        RUST_LOG="$rust_log" RUSTFLAGS="-C target-cpu=native" cargo "${args[@]}"
    else
        RUST_LOG="$rust_log" cargo "${args[@]}"
    fi
}

# Environment variables
export AGENT_BROWSER_EXECUTABLE_PATH="/usr/lib/chromium/chromium"
export EDITOR=nvim
export BROWSER=zen-browser
export GOPATH=$HOME/.config/go
export GOBIN=$HOME/.config/go/bin
export PATH=$GOBIN:$PATH

# pnpm
export PNPM_HOME="$HOME/.pnpm"
export PATH="$PNPM_HOME/bin:$PATH"

# Cargo
export PATH=$HOME/.cargo/bin:$PATH
# mbx - Cargo shim for shared build cache
export PATH="/home/wizard/.local/share/mbx/bin:$PATH"
# Use half the cores for cargo builds (default = all cores)
export CARGO_BUILD_JOBS=$(( $(nproc) / 2 ))

# Faster mirrors
export RUSTUP_DIST_SERVER=https://mirrors.tuna.tsinghua.edu.cn/rustup
export RUSTUP_UPDATE_ROOT=https://mirrors.tuna.tsinghua.edu.cn/rustup/rustup

# Node
export NODE_OPTIONS="--dns-result-order=ipv4first"

# fzf
export FZF_DEFAULT_OPTS="--multi"
export FZF_DEFAULT_COMMAND="fd --type f --hidden"
export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"
export FZF_ALT_C_COMMAND="fd --type d --hidden"
eval "$(fzf --zsh)"

# zoxide - MUST come after compinit for tab completion
# Using --cmd cd gives you inline completions instead of fzf
eval "$(zoxide init --cmd cd zsh)"

# Accept suggestions with right arrow or Ctrl+f
bindkey '^f' forward-word  # Ctrl+f accepts one word
bindkey '^[[C' forward-char  # Right arrow accepts one char

autoload -Uz edit-command-line
zle -N edit-command-line
bindkey '^e' edit-command-line

# Simple prompt (like your fish one)
PROMPT='[%F{green}%n%f@%F{blue}%m%f %F{yellow}%~%f] -> '

if command -v wt >/dev/null 2>&1; then eval "$(command wt config shell init zsh)"; fi

# Created by `pipx` on 2026-03-16 11:26:28
export PATH="$PATH:/home/wizard/.local/bin"

# ── Prompt ────────────────────────────────────────────────────────────────────
# Clean single-line prompt with git branch/worktree, cwd, and exit status.
# Requires: zsh built-ins only, no plugins needed.

autoload -Uz vcs_info
zstyle ':vcs_info:*'    enable git
zstyle ':vcs_info:git:*' formats '%b'          # branch name only

# Called before each prompt draw
precmd() {
  vcs_info

  # Detect if we're in a linked worktree and append --worktree to branch
  local wt_suffix=""
  local wt_path
  wt_path=$(git rev-parse --git-dir 2>/dev/null)
  if [[ -n "$wt_path" && "$wt_path" != ".git" && "$wt_path" != *"/.git" ]]; then
    wt_suffix="--worktree"
  fi

  # Store for use in PROMPT
  _git_branch="${vcs_info_msg_0_}${wt_suffix:+ $wt_suffix}"
}

setopt PROMPT_SUBST

# Colors (tweak these to your taste)
local _c_dir="%F{cyan}"
local _c_branch="%F{green}"
local _c_wt="%F{yellow}"
local _c_err="%F{red}"
local _c_ok="%F{green}"
local _c_dim="%F{240}"
local _c_reset="%f"


PROMPT='${_c_dim}┌ ${_c_dir}%~${_c_reset}$([ -n "$_git_branch" ] && echo " ${_c_dim}on${_c_reset} ${_c_branch}$_git_branch${_c_reset}")
${_c_dim}└ %(?.${_c_ok}❯${_c_reset}.${_c_err}❯${_c_reset}) '

export PI_CODING_AGENT_DIR="$HOME/.config/pi"
export CLAUDE_CONFIG_DIR="$HOME/.config/claude"
export PI_FFF_MULTIGREP=1
export XDG_SESSION_TYPE=wayland
export MOZ_ENABLE_WAYLAND=1

# bun completions
[ -s "/home/wizard/.bun/_bun" ] && source "/home/wizard/.bun/_bun"

# bun
export BUN_INSTALL="$HOME/.bun"
export PATH="$BUN_INSTALL/bin:$PATH"

# bun
export BUN_INSTALL="$HOME/.bun"
export PATH="$BUN_INSTALL/bin:$PATH"

export TINYFISH_API_KEY="your_api_key_here" # set real key in local shell, not in repo
alias vpn='sudo systemctl start warp-svc && warp-cli connect'
alias vpnoff='warp-cli disconnect; sudo systemctl stop warp-svc'

