#!/bin/bash
# timon.clipboard: pause Flux's clipboard syncing while private mode is on.
#
#   flux-pause.sh sync     match private mode: Flux paused while it is on, running while it is off
#   flux-pause.sh pause    pause Flux clipboard sync (flux-cli clipboard pause, else stop fluxd.service)
#   flux-pause.sh resume   resume Flux clipboard sync, only if we paused it
#   flux-pause.sh status   print paused | running | off | absent
#
# Prefers `flux-cli clipboard pause` / `flux-cli clipboard resume` (Flux with
# runtime clipboard pause), which keeps fluxd running for notifications, files
# and sudo approvals. On older Flux without that subcommand, falls back to
# stopping/starting fluxd.service. The marker file in ~/.local/state/timon.clipboard
# records how we paused it (`cli` or `unit`); without the marker we never resume
# or start Flux. If neither fluxd.service nor flux-cli is present, every command
# is a silent no-op.

set -uo pipefail
umask 077

UNIT=${TIMON_CLIPBOARD_FLUX_UNIT:-fluxd.service}
STATE_FILE="${XDG_DATA_HOME:-$HOME/.local/share}/timon.clipboard/state.json"
MARK_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/timon.clipboard"
MARK="$MARK_DIR/flux-paused"
# `flux-cli off` leaves this marker; then Flux stays off whatever we did.
FLUX_OFF="${XDG_CONFIG_HOME:-$HOME/.config}/flux/off"

sc() { systemctl --user "$@" 2>/dev/null; }
installed() { [[ $(sc show -p LoadState --value "$UNIT") == loaded ]]; }
active() { sc is-active --quiet "$UNIT"; }
has_cli() { command -v flux-cli >/dev/null 2>&1; }
private_on() { [[ -r $STATE_FILE ]] && jq -e '.private == true' "$STATE_FILE" >/dev/null 2>&1; }
mark_mode() {
  [[ -r $MARK ]] || return 1
  local first
  read -r first <"$MARK" || return 1
  if [[ $first == cli ]]; then echo cli; else echo unit; fi
}

# Inspect `flux-cli status --json` for clipboardPaused:
#   0 = explicitly true, 1 = explicitly false, 2 = cli/status unavailable, 3 = field absent (older Flux)
cli_paused_state() {
  has_cli || return 2
  local json val
  json=$(timeout 5 flux-cli status --json 2>/dev/null) || return 2
  val=$(jq -r 'if (type == "object" and has("clipboardPaused")) then .clipboardPaused else "missing" end' <<<"$json" 2>/dev/null) || return 2
  case $val in
  true) return 0 ;;
  false) return 1 ;;
  *) return 3 ;;
  esac
}

pause() {
  if installed; then
    active || return 0
    if has_cli && timeout 5 flux-cli clipboard pause >/dev/null 2>&1; then
      mkdir -p "$MARK_DIR" && chmod 700 "$MARK_DIR"
      printf 'cli\n%s\n' "$(date +%s)" >"$MARK"
      return 0
    fi
    # Older Flux without `clipboard pause` (or flux-cli missing): stop fluxd.service.
    mkdir -p "$MARK_DIR" && chmod 700 "$MARK_DIR"
    printf 'unit\n%s\n' "$(date +%s)" >"$MARK"
    if ! sc stop "$UNIT"; then
      rm -f "$MARK"
      return 1
    fi
    return 0
  fi
  if has_cli && timeout 5 flux-cli clipboard pause >/dev/null 2>&1; then
    mkdir -p "$MARK_DIR" && chmod 700 "$MARK_DIR"
    printf 'cli\n%s\n' "$(date +%s)" >"$MARK"
  fi
  return 0
}

resume() {
  [[ -e $MARK ]] || return 0
  if [[ $(mark_mode) == cli ]]; then
    if [[ -e $FLUX_OFF ]] || ! has_cli; then
      rm -f "$MARK"
      return 0
    fi
    if installed && ! active; then
      # fluxd is stopped; Flux does not persist pause across restarts.
      rm -f "$MARK"
      return 0
    fi
    if timeout 5 flux-cli clipboard resume >/dev/null 2>&1; then
      rm -f "$MARK"
      return 0
    fi
    # Without systemd unit, drop stale marker if fluxd is not running.
    if ! installed && ! timeout 5 flux-cli status --json >/dev/null 2>&1; then
      rm -f "$MARK"
      return 0
    fi
    return 1
  fi
  if ! installed || [[ -e $FLUX_OFF ]]; then
    rm -f "$MARK"
    return 0
  fi
  # On failure the marker stays, so the next sync (toggle or shell start) retries.
  sc start "$UNIT" && rm -f "$MARK"
}

status() {
  if installed; then
    if active; then
      local rc=0
      cli_paused_state || rc=$?
      if [[ $rc -eq 0 ]]; then
        echo paused
      elif [[ $rc -eq 1 ]]; then
        echo running
      elif [[ -e $MARK ]] && [[ $(mark_mode) == cli ]]; then
        echo paused
      else
        echo running
      fi
    elif [[ -e $MARK ]] && [[ $(mark_mode) != cli ]]; then
      echo paused
    else
      echo off
    fi
    return 0
  fi
  if has_cli; then
    local rc=0
    cli_paused_state || rc=$?
    if [[ $rc -eq 0 ]]; then
      echo paused
    elif [[ $rc -eq 1 ]]; then
      echo running
    elif [[ $rc -eq 3 ]]; then
      if [[ -e $MARK ]] && [[ $(mark_mode) == cli ]]; then
        echo paused
      else
        echo running
      fi
    elif [[ -e $MARK ]] && [[ $(mark_mode) == cli ]]; then
      echo paused
    else
      echo absent
    fi
    return 0
  fi
  echo absent
}

cmd=${1:-}
case $cmd in
sync | pause | resume)
  mkdir -p "$MARK_DIR" && chmod 700 "$MARK_DIR"
  exec 9>"$MARK_DIR/.flux.lock"
  flock -w 30 9 || exit 1
  rc=0
  if [[ $cmd == sync ]]; then
    if private_on; then pause || rc=1; else resume || rc=1; fi
  else
    $cmd || rc=1
  fi
  status
  exit $rc
  ;;
status) status ;;
*)
  sed -n '2,8p' "$0" >&2
  exit 1
  ;;
esac
