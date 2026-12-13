#!/bin/bash
# The session menu. The title is the current session with its task (gnosis tie).
# Each row is another session: id, name, task.
# Enter: switch, or create a session with the typed name. Ctrl+T: pick the task of
# the current session. Ctrl+R: rename the row. Ctrl+D: kill it.

# In a popup, display-message can give another session: use the client with the last key press.
current=$(tmux list-clients -F '#{client_activity} #{session_id}' | sort -rn | head -1 | cut -d' ' -f2)
# The id of a row is empty when the list has no rows. tmux would then use the current session.
id=$2

case "$1" in
  list)
    tmux list-sessions -F $'#{session_id}\t#{session_name}\t#{@gnosis-task}' \
      | awk -F'\t' -v current="$current" '$1 != current { print $1 "\t" $2 "\t\033[90m" $3 "\033[0m" }'
    exit ;;
  title)
    tmux list-sessions -F $'#{session_id}\t#{session_name}\t#{@gnosis-task}' \
      | awk -F'\t' -v current="$current" '$1 == current { sub(/^[^:]*: /, "", $3); print " " $2 ": " ($3 ? $3 : "no task") " " }'
    exit ;;
  kill)
    [ -n "$id" ] && tmux kill-session -t "$id"
    exit ;;
  rename)
    [ -n "$id" ] || exit
    printf 'rename %s → ' "$3" > /dev/tty
    IFS= read -r new < /dev/tty
    [ -n "$new" ] && tmux rename-session -t "$id" "$new"
    exit ;;
esac

tmp=$(mktemp)

"$0" list | fzf \
  --ansi --delimiter='\t' --with-nth=2.. --nth=1 --tabstop=16 \
  --border=top --border-label="$("$0" title)" \
  --prompt="  " \
  --print-query \
  --bind="ctrl-t:execute(~/.local/bin/gnosis tie '$current')+transform-border-label($0 title)" \
  --bind="ctrl-d:execute($0 kill {1})+reload($0 list)" \
  --bind="ctrl-r:execute($0 rename {1} {2})+reload($0 list)" \
  --color=bg:-1,bg+:-1,prompt:#f6c177,pointer:#eb6f92,border:#26233a,label:#f6c177 > "$tmp"

query=$(sed -n '1p' "$tmp")
selected=$(sed -n '2p' "$tmp" | cut -f1)
rm -f "$tmp"

if [ -n "$selected" ]; then
  tmux switch-client -t "$selected"
elif [ -n "$query" ]; then
  tmux new-session -d -s "$query" && tmux switch-client -t "$query"
fi
