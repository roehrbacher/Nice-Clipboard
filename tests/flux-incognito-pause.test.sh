#!/bin/bash
# Run: bash tests/flux-incognito-pause.test.sh
# Offscreen (software) QML integration test of real Clipboard.qml with stubbed
# flux-cli and global-keys.sh (never touches live Hyprland or real Flux).
set -u
ulimit -c 0
here=$(cd "$(dirname "$0")/.." && pwd)
shell_src=${OMARCHY_SHELL:-/workspace/omarchy-4.5/shell}
[[ -d $shell_src/Ui ]] || shell_src=/usr/share/omarchy/shell
qs_bin=${QUICKSHELL_BIN:-$(command -v quickshell || echo /workspace/qs-install/bin/quickshell)}
if [[ ! -x $qs_bin ]]; then echo "FAIL: quickshell not found"; exit 1; fi
if [[ ! -d $shell_src/Ui ]]; then echo "FAIL: OMARCHY_SHELL not found ($shell_src)"; exit 1; fi

fail=0
check() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: got '$2' want '$3'"; fail=1; fi; }

run_scenario() {
  local name=$1 mode=$2 init_state=$3 script_body=$4
  local tmp
  tmp=$(mktemp -d)
  mkdir -p "$tmp/clip" "$tmp/data/timon.clipboard" "$tmp/state" "$tmp/bin"
  ln -s "$shell_src/Commons" "$tmp/Commons"
  ln -s "$shell_src/Ui" "$tmp/Ui"
  cp "$here"/*.qml "$here"/*.js "$here"/*.sh "$here"/*.awk "$here/manifest.json" "$tmp/clip/"
  cp "$here/tests/geometry/PanelStub.qml" "$tmp/clip/"

  # Stub global-keys.sh, clipboard.sh, update-check.sh, queue.sh, scan.sh, systemctl
  printf '#!/bin/bash\nexit 0\n' >"$tmp/clip/global-keys.sh"
  printf '#!/bin/bash\n[[ $1 == current ]] && echo empty\nexit 0\n' >"$tmp/clip/clipboard.sh"
  printf '#!/bin/bash\necho '''{"latest":"0.0.0","git":false}'''\n' >"$tmp/clip/update-check.sh"
  printf '#!/bin/bash\nexit 0\n' >"$tmp/clip/queue.sh"
  printf '#!/bin/bash\nexit 0\n' >"$tmp/clip/scan.sh"
  chmod +x "$tmp/clip/"*.sh
  # systemctl reports fluxd.service not-found so flux-pause.sh exercises the pure flux-cli path
  printf '#!/bin/bash\n[[ $1 == --user ]] && shift\n[[ $1 == show ]] && echo not-found\nexit 1\n' >"$tmp/bin/systemctl"
  printf '#!/bin/bash\nexit 0\n' >"$tmp/bin/omarchy-notification-send"
  printf '#!/bin/bash\nexit 0\n' >"$tmp/bin/wl-copy"

  # Stub flux-cli
  cat >"$tmp/bin/flux-cli" <<'FLX'
#!/bin/bash
echo "$*" >>"$TEST_TMP/flux-cli.log"
if [[ $TEST_MODE == old ]]; then
  if [[ $1 == status ]]; then
    echo '{"running":true,"devices":[]}'
    exit 0
  fi
  echo "unknown subcommand: $*" >&2
  exit 2
fi
if [[ $1 == clipboard && $2 == pause ]]; then
  touch "$TEST_TMP/paused"
  exit 0
elif [[ $1 == clipboard && $2 == resume ]]; then
  rm -f "$TEST_TMP/paused"
  exit 0
elif [[ $1 == status ]]; then
  if [[ -e $TEST_TMP/paused ]]; then
    echo '{"running":true,"clipboardPaused":true,"devices":[]}'
  else
    echo '{"running":true,"clipboardPaused":false,"devices":[]}'
  fi
  exit 0
fi
exit 1
FLX
  chmod +x "$tmp/bin/"*

  printf 'KineticScroll 1.0 KineticScroll.qml\nMarqueeLabel 1.0 MarqueeLabel.qml\nSwitchTrack 1.0 SwitchTrack.qml\nPanelStub 1.0 PanelStub.qml\n' >"$tmp/clip/qmldir"
  sed -i -e 's/^  KeyboardPanel {/  PanelStub {/' -e 's/; pkill -f [^"]*"/"/' -e '/textWatchProc.running = true$/d' -e '/imageWatchProc.running = true$/d' -e '/currentProc.running = true$/d' "$tmp/clip/Clipboard.qml"

  printf '%s\n' "$init_state" >"$tmp/data/timon.clipboard/state.json"
  echo '[]' >"$tmp/data/timon.clipboard/history.json"

  cat >"$tmp/shell.qml" <<QML
import Quickshell
import QtQuick
import QtQuick.Window
ShellRoot {
  id: shell
  property var clip: null
  property int step: 0
  Window { id: win; width: 420; height: 520; visible: true }
  Component.onCompleted: {
    var c = Qt.createComponent("clip/Clipboard.qml")
    if (c.status !== Component.Ready) { console.log("SCEN ERR " + c.errorString()); Qt.quit(); return }
    clip = c.createObject(win.contentItem, {})
    t.start()
  }
  Timer {
    id: t; interval: 800; repeat: true
    onTriggered: {
      shell.step++
$script_body
    }
  }
}
QML

  TEST_TMP="$tmp" TEST_MODE="$mode"     NICE_CLIPBOARD_NO_GLOBAL_KEYS=1 NICE_CLIPBOARD_NO_FLUX_UNLOAD=1     PATH="$tmp/bin:$PATH" XDG_DATA_HOME="$tmp/data" XDG_STATE_HOME="$tmp/state"     QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software     setsid timeout -s KILL 30 "$qs_bin" -p "$tmp/shell.qml" >"$tmp/out" 2>&1

  LAST_OUT=$(cat "$tmp/out")
  LAST_LOG=$(cat "$tmp/flux-cli.log" 2>/dev/null || true)
  LAST_PAUSES=$(grep -c '^clipboard pause$' "$tmp/flux-cli.log" 2>/dev/null || true)
  LAST_RESUMES=$(grep -c '^clipboard resume$' "$tmp/flux-cli.log" 2>/dev/null || true)
  LAST_STATUSES=$(grep -c '^status --json$' "$tmp/flux-cli.log" 2>/dev/null || true)
  LAST_QML_ERRS=$(grep -E 'SCEN ERR|TypeError|ReferenceError' "$tmp/out" || true)
  rm -rf "$tmp"
}

# Scenario 1: Toggle Incognito ON -> clipboard pause, OFF -> clipboard resume
run_scenario toggle new '{"private":false}' '
      if (shell.step === 2) {
        console.log("S1_INIT paused=" + clip.fluxPaused + " present=" + clip.fluxPresent)
        clip.setPrivate(true, false)
      } else if (shell.step === 4) {
        console.log("S1_ON paused=" + clip.fluxPaused + " state=" + clip.fluxState)
        clip.setPrivate(false, false)
      } else if (shell.step === 6) {
        console.log("S1_OFF paused=" + clip.fluxPaused + " state=" + clip.fluxState)
        stop(); Qt.quit()
      }
'
check "toggle: no QML errors" "$LAST_QML_ERRS" ""
check "toggle: ON sets fluxPaused=true" "$(grep -o 'S1_ON paused=[a-z]*' <<<"$LAST_OUT")" "S1_ON paused=true"
check "toggle: OFF sets fluxPaused=false" "$(grep -o 'S1_OFF paused=[a-z]*' <<<"$LAST_OUT")" "S1_OFF paused=false"
check "toggle: called flux-cli clipboard pause once" "$LAST_PAUSES" "1"
check "toggle: called flux-cli clipboard resume once" "$LAST_RESUMES" "1"

# Scenario 2: Plugin load with privateMode: true pauses Flux; fluxd restart (clipboardPaused: false) re-pauses
run_scenario startup_and_restart new '{"private":true}' '
      if (shell.step === 2) {
        console.log("S2_BOOT paused=" + clip.fluxPaused + " priv=" + clip.privateMode)
        // Simulate fluxd restart dropping clipboardPaused back to false
        Quickshell.execDetached(["rm", "-f", Quickshell.env("TEST_TMP") + "/paused"])
      } else if (shell.step === 3) {
        // Opening the popup queries flux-cli status --json, sees clipboardPaused===false, re-pauses
        clip.open("{}")
      } else if (shell.step === 5) {
        console.log("S2_AFTER_RESTART paused=" + clip.fluxPaused + " state=" + clip.fluxState)
        stop(); Qt.quit()
      }
'
check "startup+restart: no QML errors" "$LAST_QML_ERRS" ""
check "startup+restart: boot paused=true" "$(grep -o 'S2_BOOT paused=[a-z]*' <<<"$LAST_OUT")" "S2_BOOT paused=true"
check "startup+restart: after restart paused=true" "$(grep -o 'S2_AFTER_RESTART paused=[a-z]*' <<<"$LAST_OUT")" "S2_AFTER_RESTART paused=true"
check "startup+restart: called clipboard pause twice (boot + re-pause)" "$LAST_PAUSES" "2"

# Scenario 3: Older flux-cli (non-zero on clipboard pause, no clipboardPaused field) degrades cleanly, no retry loop
run_scenario old_flux old '{"private":true}' '
      if (shell.step === 2) {
        console.log("S3_BOOT paused=" + clip.fluxPaused + " present=" + clip.fluxPresent)
        clip.open("{}")
      } else if (shell.step === 4) {
        clip.close()
        clip.open("{}")
      } else if (shell.step === 6) {
        console.log("S3_END paused=" + clip.fluxPaused + " priv=" + clip.privateMode)
        stop(); Qt.quit()
      }
'
check "old flux: no QML errors" "$LAST_QML_ERRS" ""
check "old flux: degrades gracefully (fluxPaused=false, priv=true)" "$(grep -o 'S3_END paused=[a-z]* priv=[a-z]*' <<<"$LAST_OUT")" "S3_END paused=false priv=true"
check "old flux: no retry loop (only 1 pause attempt on boot)" "$LAST_PAUSES" "1"

exit $fail
