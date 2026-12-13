#!/bin/bash
# The session menu. Each row: id, name, and its task (gnosis tie). The current session is last.

# In a popup, display-message can give another session: use the client with the last key press.
current=$(tmux list-clients -F '#{client_activity} #{session_id}' | sort -rn | head -1 | cut -d' ' -f2)

list() {
  tmux list-sessions -F $'#{session_id}\t#{session_name}\t#{@gnosis-task}' 2>/dev/null \
    | awk -F'\t' -v current="$current" '
        { row = $1 "\t" $2 "\t\033[90m" $3 "\033[0m" }
        $1 == current { here = row "\033[90m  (here)\033[0m"; next }
        { print row }
        END { if (here) print here }'
}
if [ "$1" = list ]; then list; exit; fi

tmp=$(mktemp)

list | fzf \
  --ansi --delimiter='\t' --with-nth=2.. --nth=1 --tabstop=16 \
  --prompt="  " \
  --print-query \
  --bind="ctrl-t:execute(~/.local/bin/gnosis tie {1})+reload($0 list)" \
  --bind="ctrl-d:execute(tmux kill-session -t {1})+reload($0 list)" \
  --bind="ctrl-r:execute(bash -c 'printf \"rename %s → \" \"\$2\" > /dev/tty; IFS= read -r new < /dev/tty; [ -n \"\$new\" ] && tmux rename-session -t \"\$1\" \"\$new\"' _ {1} {2})+reload($0 list)" \
  --header="enter:switch  ctrl-t:task  ctrl-r:rename  ctrl-d:kill  (type new name + enter to create)" \
  --color=bg:-1,bg+:-1,prompt:#f6c177,pointer:#eb6f92,header:#6e6a86 > "$tmp"

query=$(sed -n '1p' "$tmp")
selected=$(sed -n '2p' "$tmp" | cut -f1)
rm -f "$tmp"

if [ -n "$selected" ]; then
  tmux switch-client -t "$selected"
elif [ -n "$query" ]; then
  tmux new-session -d -s "$query" && tmux switch-client -t "$query"
fi
