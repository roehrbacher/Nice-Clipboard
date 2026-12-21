#!/bin/bash
# timon.clipboard paste queue. Ctrl+click rows in the popup, then
# "Paste N in order": every Super+V or Ctrl+V pastes the next item.
#
#   queue.sh start     items as a JSON array on stdin ({type:text,text} or
#                      {type:image,path,mime}); arms the queue
#   queue.sh next      Ctrl+V while armed: paste item k, then k+1 is next
#   queue.sh cancel    stop (popup button, watchdog); "cancel esc" also passes Esc on,
#                      "cancel quiet" shows nothing
#   queue.sh status    print {"pos","count"} or nothing
#
# How: while a queue is armed, Ctrl+V and Esc are bound at runtime with
# `hyprctl eval hl.bind(...)` (removed again with hl.unbind when the queue
# ends). Ctrl+V runs `next` detached: it puts item k on the clipboard
# (wl-copy) and sends Shift+Insert with explicit mods, like paste-slot.sh /
# Omarchy's universal paste, so the held Ctrl doesn't merge in. Watching the
# clipboard for "was pasted" (wl-copy --paste-once) is not used: every
# clipboard watcher (this plugin, fluxd) reads each new copy and would use
# up the paste. Esc unbinds first, then sends Esc on to the window.
# A watchdog ends a queue after 15 min without a paste, and a Hyprland
# config reload (which drops runtime binds) leaves nothing stuck behind.
# Item contents live only in the user-only queue file, never in argv.
# Every command runs under a lock (fd 9). wl-copy forks a daemon that
# serves the clipboard until the next copy; if it inherited fd 9 it would
# hold the lock and the next Ctrl+V would never paste. So children get fd 9
# closed (9>&-), and `next` waits at most 2 s for the lock.
# QUEUE_DRY=1: print the hyprctl calls instead of running them (tests).
set -uo pipefail
umask 077
DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/timon.clipboard"
Q="$DATA_DIR/queue.json"
LOCK="$DATA_DIR/queue.lock"
IDLE=${QUEUE_IDLE:-900}
me=$(readlink -f "$0")
# $me goes into a Lua string and a shell command (bind_keys): quoted there,
# so a path with a quote or backslash is refused, like global-keys.sh.
[[ $me == *[\'\"\\]* ]] && { echo "queue.sh: plugin path contains a quote or backslash" >&2; exit 1; }
mkdir -p "$DATA_DIR"

hypr() {
  if [[ ${QUEUE_DRY:-0} == 1 ]]; then echo "hyprctl $*"; else timeout 3 hyprctl "$@" >/dev/null 2>&1 9>&-; fi
}
key() { hypr dispatch "hl.dsp.send_key_state({ mods = \"$1\", key = \"$2\", state = \"$3\" })"; }
notify() {
  # One notification, replaced in place for every step.
  local id
  [[ ${QUEUE_DRY:-0} == 1 ]] && { echo "notify ${3:-Paste queue}|$1"; return; }
  id=$(jq -r '.notify // 0' "$Q" 2>/dev/null || echo 0)
  # Omarchy's notifier with a numbered-list glyph (large icon slot).
  # $3: title (default "Paste queue").
  id=$(timeout 3 omarchy-notification-send --app-name Clipboard -g "󰉻" -p -r "${id:-0}" -t "${2:-6000}" "${3:-Paste queue}" "$1" 2>/dev/null 9>&-) || return 0
  [[ -s $Q && $id =~ ^[0-9]+$ ]] && jq --argjson id "$id" '.notify = $id' "$Q" >"$Q.tmp" && mv "$Q.tmp" "$Q"
}
# Super+V (Omarchy's universal paste) pastes the next item too. Its
# stock bind is swapped out while the queue runs and put back afterwards with
# the same behaviour as default/hypr/bindings/clipboard.lua (terminal:
# Shift+Insert, else Ctrl+V, sent as key state with explicit mods).
UNIVERSAL_PASTE='hl.bind("SUPER + V", function() local w = hl.get_active_window(); local term = false; if w then for _, t in ipairs(w.tags or {}) do if t:gsub("%*$", "") == "terminal" then term = true end end end; local m = term and "SHIFT" or "CTRL"; local k = term and "Insert" or "V"; hl.dispatch(hl.dsp.send_key_state({ mods = m, key = k, state = "down" })); hl.timer(function() hl.dispatch(hl.dsp.send_key_state({ mods = m, key = k, state = "up" })) end, { timeout = 50, type = "oneshot" }) end, { description = "Universal paste" })'
bind_keys() {
  hypr eval "hl.bind(\"CTRL + V\", hl.dsp.exec_cmd(\"setsid -f '$me' next\"), { description = \"Clipboard paste queue: next\" })"
  hypr eval 'hl.unbind("SUPER + V")'
  hypr eval "hl.bind(\"SUPER + V\", hl.dsp.exec_cmd(\"setsid -f '$me' next\"), { description = \"Clipboard paste queue: next\" })"
  hypr eval "hl.bind(\"Escape\", hl.dsp.exec_cmd(\"setsid -f '$me' cancel esc\"), { description = \"Clipboard paste queue: cancel\" })"
}
unbind_keys() {
  hypr eval 'hl.unbind("CTRL + V")'
  hypr eval 'hl.unbind("SUPER + V")'
  hypr eval "$UNIVERSAL_PASTE"
  hypr eval 'hl.unbind("Escape")'
}
count() { jq -r '.items | length' "$Q" 2>/dev/null || echo 0; }
pos() { jq -r '.pos // 0' "$Q" 2>/dev/null || echo 0; }

copy_item() {
  local k=$1 type
  type=$(jq -r --argjson k "$k" '.items[$k].type' "$Q") || return 1
  if [[ $type == image ]]; then
    local path mime real_dir real_path
    path=$(jq -r --argjson k "$k" '.items[$k].path' "$Q"); mime=$(jq -r --argjson k "$k" '.items[$k].mime // "image/png"' "$Q")
    real_dir=$(readlink -f -- "$DATA_DIR/images" 2>/dev/null) || return 1
    real_path=$(readlink -f -- "$path" 2>/dev/null) || return 1
    [[ -n $real_dir && $real_path == "$real_dir"/* && -f $real_path && -r $real_path ]] || return 1
    timeout -s KILL 5 wl-copy --type "$mime" <"$real_path" 9>&-
  else
    jq -j --argjson k "$k" '.items[$k].text' "$Q" | timeout -s KILL 5 wl-copy 9>&-
  fi
}

finish() {
  unbind_keys
  rm -f "$Q" "$Q.tmp"
}

exec 9>"$LOCK"
case "${1:-}" in
start)
  flock -w 5 9 || exit 1
  [[ -s $Q ]] && unbind_keys
  items=$(jq -c '[.[] | select(type == "object" and ((.type == "text" and (.text | type == "string") and (.text | length > 0)) or (.type == "image" and (.path | type == "string"))))]' 2>/dev/null) || exit 1
  n=$(jq 'length' <<<"$items")
  [[ $n -gt 0 ]] || { rm -f "$Q"; exit 1; }
  jq -n --argjson items "$items" --arg id "$$-$(date +%s%N)" '{items: $items, pos: 0, id: $id}' >"$Q.tmp" && mv "$Q.tmp" "$Q" || exit 1
  bind_keys
  notify "Paste 1 of $n. Esc cancels." 10000 "Paste queue ready:"
  [[ ${QUEUE_DRY:-0} == 1 ]] || setsid -f "$me" watchdog "$(jq -r .id "$Q")" </dev/null >/dev/null 2>&1 9>&-
  ;;
next)
  flock -w 2 9 || exit 1
  [[ -s $Q ]] || { unbind_keys; exit 0; }
  n=$(count); k=$(pos)
  if (( k >= n )); then finish; exit 0; fi
  copy_item "$k" || true
  sleep 0.15
  key SHIFT Insert down; sleep 0.05; key SHIFT Insert up
  k=$((k + 1))
  if (( k >= n )); then
    notify "Pasted $k of $n. Done." 3000
    finish
  else
    jq --argjson k "$k" '.pos = $k' "$Q" >"$Q.tmp" && mv "$Q.tmp" "$Q"
    notify "Pasted $k of $n. Super+V pastes $((k + 1)) next. Esc cancels."
  fi
  ;;
cancel)
  flock -w 5 9 || exit 1
  if [[ -s $Q && ${2:-} != quiet ]]; then notify "Cancelled after $(pos) of $(count)." 3000; fi
  finish
  # Esc was ours only while the queue ran: hand this press on to the window.
  [[ ${2:-} == esc ]] && { key "" Escape down; key "" Escape up; }
  ;;
status)
  if [[ -s $Q ]]; then
    jq -c '{pos: (.pos // 0), count: (.items | length)}' "$Q"
  fi
  ;;
watchdog)
  exec 9>&-
  # One watchdog per queue: a newer queue (other id) ends this one.
  while sleep 30; do
    [[ -s $Q ]] || exit 0
    [[ $(jq -r .id "$Q" 2>/dev/null) == "${2:-}" ]] || exit 0
    mtime=$(stat -c %Y "$Q" 2>/dev/null) || exit 0
    if (( ${EPOCHSECONDS:-$(date +%s)} - mtime > IDLE )); then "$me" cancel; exit 0; fi
  done
  ;;
*)
  sed -n '2,10p' "$0" >&2
  exit 1
  ;;
esac
