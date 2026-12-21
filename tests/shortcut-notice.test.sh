#!/bin/bash
# Occupied-key notice (NC-11): the real Clipboard.qml offscreen (software
# rendering), temp data dir, stubbed global-keys.sh and a stubbed
# omarchy-notification-send that only logs. Never touches live Hyprland,
# the real clipboard or real notifications.
#   bash tests/shortcut-notice.test.sh
set -u
ulimit -c 0
here=$(cd "$(dirname "$0")" && pwd); src="$here/.."
shell_src=${OMARCHY_SHELL:-}
[[ -d $shell_src/Commons ]] || shell_src=/usr/share/omarchy/shell
[[ -d $shell_src/Commons ]] || shell_src=/workspace/omarchy-45/shell
QS=${QUICKSHELL:-}; command -v "$QS" >/dev/null 2>&1 || QS=quickshell
command -v "$QS" >/dev/null 2>&1 || QS=/workspace/qs-install/bin/quickshell
fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

# ---- wording and classification (node) ----
node - "$src" <<'JS' || fail=1
const H = require(require("path").resolve(process.argv[2]) + "/ClipboardHistory.js"), assert = require("assert")
const timon = "Alt+V\ttaken\tClipboard history\n" + [1,2,3,4,5,6,7,8,9].map(n => "Alt+Shift+" + n + "\ttaken\tPaste pinned clipboard item " + n).join("\n") + "\nAlt+Shift+0\tours\t\n"
let s = H.globalKeysSummary(timon)
assert.deepStrictEqual(s.conflicts, [], "shared-config Alt+V and Alt+Shift+1-9 are not conflicts")
assert.strictEqual(s.text, "Active: Alt+Shift+0. Already bound in your Hyprland config, left alone: Alt+V, Alt+Shift+1–9")
assert.strictEqual(H.shortcutConflictNotice([]), null)
const n1 = H.shortcutConflictNotice(["Alt+V"])
assert.strictEqual(n1.summary, "Shortcut already in use")
assert.strictEqual(n1.body, "Alt+V is already used for something else, so Nice Clipboard left it alone. See Settings > Shortcuts.")
assert.strictEqual(H.shortcutConflictNotice(["Alt+V", "Alt+Shift+4"]).body, "Alt+V and Alt+Shift+4 are already used for something else, so Nice Clipboard left them alone. See Settings > Shortcuts.")
assert.strictEqual(H.shortcutConflictNotice(["Alt+Shift+1", "Alt+Shift+2", "Alt+Shift+3"]).body, "Alt+Shift+1–3 are already used for something else, so Nice Clipboard left them alone. See Settings > Shortcuts.")
assert.strictEqual(H.shortcutConflictNotice(["Alt+Shift+7", "Alt+V", "Alt+Shift+4", "Alt+Shift+5"]).body, "Alt+V, Alt+Shift+4, Alt+Shift+5 and Alt+Shift+7 are already used for something else, so Nice Clipboard left them alone. See Settings > Shortcuts.")
assert.deepStrictEqual(H.shortcutConflictLines(["Alt+V"]), ["Alt+V is used by something else, so it won't open the popup"])
assert.deepStrictEqual(H.shortcutConflictLines(["Alt+Shift+4"]), ["Alt+Shift+4 is used by something else, so it won't paste slot 4"])
assert.deepStrictEqual(H.shortcutConflictLines(["Alt+V", "Alt+Shift+2", "Alt+Shift+3", "Alt+Shift+4", "Alt+Shift+6"]), ["Alt+V is used by something else, so it won't open the popup", "Alt+Shift+2–4 and Alt+Shift+6 are used by something else, so they won't paste slots 2–4 and 6"])
s = H.globalKeysSummary("Alt+V\ttaken\tSomething else\nAlt+Shift+1\ttaken\tPaste pinned clipboard item 1\nAlt+Shift+4\ttaken\tPaste pinned clipboard item 2\nAlt+Shift+0\tbound\t")
assert.deepStrictEqual(s.conflicts, ["Alt+V", "Alt+Shift+4"])
assert.strictEqual(s.text, "Active: Alt+Shift+0. Already bound in your Hyprland config, left alone: Alt+V, Alt+Shift+1, 4. Alt+V is used by something else, so it won't open the popup. Alt+Shift+4 is used by something else, so it won't paste slot 4")
assert.strictEqual(H.takenKeyDoesOurJob("Alt+V", "Clipboard history | Other"), false)
assert.strictEqual(H.takenKeyDoesOurJob("Alt+V", ""), false)
assert.strictEqual(H.takenKeyDoesOurJob("Alt+Shift+0", "Paste clipboard slot 10"), true)
assert.strictEqual(H.takenKeyDoesOurJob("Alt+Shift+3", "Paste pinned clipboard item 4"), false)
assert.deepStrictEqual(H.globalKeysSummary("Alt+V\ttaken\t").conflicts, ["Alt+V"])
console.log("ok   wording, ranges, natural lists, classification")
JS

# ---- global-keys.sh lists every holder ----
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin"
printf '#!/bin/bash\n[[ $1 == binds ]] && cat "%s/binds"\nexit 0\n' "$T" > "$T/bin/hyprctl"; chmod +x "$T/bin/hyprctl"
b() { printf 'bindd\n\tmodmask: %s\n\tsubmap: \n\tkey: %s\n\tdescription: %s\n\n' "$1" "$2" "$3"; }
{ b 8 V "Clipboard history"; b 8 V "Other thing"; } > "$T/binds"
out=$(PATH="$T/bin:$PATH" bash "$src/global-keys.sh" status)
ok "global-keys.sh lists all holders of a taken key" '[[ $out == *"Alt+V	taken	Clipboard history | Other thing"* ]]'

# ---- plugin loads, offscreen ----
setup() { # $1 = case dir
  local d=$1; mkdir -p "$d/clip" "$d/data/timon.clipboard" "$d/bin"
  ln -s "$shell_src/Commons" "$d/Commons"; ln -s "$shell_src/Ui" "$d/Ui"
  cp "$src"/*.qml "$src"/*.js "$src"/*.sh "$src"/*.awk "$src/manifest.json" "$d/clip/"
  cp "$src/tests/geometry/PanelStub.qml" "$d/clip/"
  printf '#!/bin/bash\necho "$1" >> "%s/globalkeys"\n[[ $1 == apply ]] && printf "%%b" "$GK_OUT"\nexit 0\n' "$d" > "$d/clip/global-keys.sh"
  printf '#!/bin/bash\necho "$*" >> "%s/fluxpause"\necho running\n' "$d" > "$d/clip/flux-pause.sh"
  printf '#!/bin/bash\nexit 0\n' > "$d/clip/update-check.sh"
  printf '#!/bin/bash\n[[ $1 == current ]] && echo empty\nexit 0\n' > "$d/clip/clipboard.sh"
  chmod +x "$d/clip/"*.sh
  printf '#!/bin/bash\nexit 0\n' > "$d/bin/flux-cli"
  for x in omarchy-notification-send notify-send; do printf '#!/bin/bash\nprintf "%%s|" "$@" >> "%s/notify"; echo >> "%s/notify"\n' "$d" "$d" > "$d/bin/$x"; done
  printf '#!/bin/bash\nexit 0\n' > "$d/bin/wl-copy"; chmod +x "$d/bin/"*
  printf 'KineticScroll 1.0 KineticScroll.qml\nMarqueeLabel 1.0 MarqueeLabel.qml\nSwitchTrack 1.0 SwitchTrack.qml\nPanelStub 1.0 PanelStub.qml\n' > "$d/clip/qmldir"
  sed -i -e 's/^  KeyboardPanel {/  PanelStub {/' -e 's/; pkill -f [^"]*"/"/' -e '/textWatchProc.running = true$/d' -e '/imageWatchProc.running = true$/d' -e '/currentProc.running = true$/d' "$d/clip/Clipboard.qml"
  cp "$here/shortcut-notice.qml" "$d/shell.qml"
}
load() { # $1 = case dir, $2 = stub output
  local d=$1
  GK_OUT="$2" PATH="$d/bin:$PATH" NICE_CLIPBOARD_NO_GLOBAL_KEYS=1 XDG_DATA_HOME="$d/data" XDG_STATE_HOME="$d/data" \
    QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software setsid timeout -s KILL 30 "$QS" -p "$d/shell.qml" > "$d/out" 2>&1
  sleep 0.5
  grep -E 'NOTICE|ERROR|TypeError|ReferenceError' "$d/out" | grep -v 'qt.qpa'
}
notices() { grep -c 'Shortcut already in use' "$1/notify" 2>/dev/null || echo 0; }

CONFLICT='Alt+V\ttaken\tLaunch terminal\nAlt+Shift+1\ttaken\tPaste pinned clipboard item 1\nAlt+Shift+4\ttaken\tSomething\nAlt+Shift+0\tbound\t\n'
OURS='Alt+V\ttaken\tClipboard history\nAlt+Shift+1\ttaken\tPaste pinned clipboard item 1\nAlt+Shift+9\ttaken\tPaste pinned clipboard item 9\nAlt+Shift+0\tbound\t\n'

A="$T/conflict"; setup "$A"
echo '{"private":false,"globalKeys":true}' > "$A/data/timon.clipboard/state.json"
load "$A" "$CONFLICT" > "$A/r1"
ok "conflict: one notice on the first load" '[[ $(notices "$A") == 1 ]]'
ok "conflict: notice text, app name Clipboard, 8 s" 'grep -q -- "--app-name|Clipboard|.*-t|8000|Shortcut already in use|Alt+V and Alt+Shift+4 are already used for something else, so Nice Clipboard left them alone. See Settings > Shortcuts.|" "$A/notify"'
ok "conflict: recorded in state.json" 'grep -q "\"shortcutConflictNotified\":true" "$A/data/timon.clipboard/state.json"'
ok "conflict: other settings kept" 'grep -q "\"globalKeys\":true" "$A/data/timon.clipboard/state.json"'
ok "conflict: Settings lines say what is missing" 'grep -q "NOTICE STATUS .*Already bound in your Hyprland config, left alone: Alt+V, Alt+Shift+1, 4. Alt+V is used by something else, so it won.t open the popup. Alt+Shift+4 is used by something else, so it won.t paste slot 4" "$A/r1"'
load "$A" "$CONFLICT" > "$A/r2"
ok "conflict: second load is silent" '[[ $(notices "$A") == 1 ]]'
ok "conflict: Settings lines still shown on the second load" 'grep -q "won.t paste slot 4" "$A/r2"'

B="$T/ours"; setup "$B"
echo '{"private":false,"globalKeys":true}' > "$B/data/timon.clipboard/state.json"
load "$B" "$OURS" > "$B/r1"
ok "our-action binds (shared config): no notice" '[[ $(notices "$B") == 0 ]]'
ok "our-action binds: nothing recorded" '! grep -q "shortcutConflictNotified\":true" "$B/data/timon.clipboard/state.json" 2>/dev/null'
ok "our-action binds: Settings keeps the old wording only" 'grep -q "NOTICE STATUS Active: Alt+Shift+0. Already bound in your Hyprland config, left alone: Alt+V, Alt+Shift+1, 9$" "$B/r1"'

C="$T/nostate"; setup "$C"
load "$C" "$CONFLICT" > "$C/r1"
ok "no state.json yet: notice still fires once" '[[ $(notices "$C") == 1 ]]'
load "$C" "$CONFLICT" > "$C/r2"
ok "no state.json yet: second load silent" '[[ $(notices "$C") == 1 ]]'

D="$T/off"; setup "$D"
echo '{"private":false,"globalKeys":false}' > "$D/data/timon.clipboard/state.json"
load "$D" "$CONFLICT" > "$D/r1"
ok "shortcuts switched off: no notice" '[[ $(notices "$D") == 0 ]]'
exit $fail
