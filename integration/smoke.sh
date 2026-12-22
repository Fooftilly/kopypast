#!/usr/bin/env bash
set -euo pipefail

# Keep all package/config changes inside a disposable test environment.
sandbox=$(mktemp -d)
viewer=""
compositor=""
cleanup() {
    if [[ -n "$viewer" ]]; then
        kill "$viewer" 2>/dev/null || true
        wait "$viewer" 2>/dev/null || true
    fi
    if [[ -f "$sandbox/viewer.log" ]]; then
        cat "$sandbox/viewer.log"
    fi
    if [[ -n "$compositor" ]]; then
        kill "$compositor" 2>/dev/null || true
        wait "$compositor" 2>/dev/null || true
    fi
    if [[ -f "$sandbox/weston.log" ]]; then
        cat "$sandbox/weston.log"
    fi
    rm -rf "$sandbox"
}
trap cleanup EXIT

export XDG_DATA_HOME="$sandbox/data"
export XDG_CONFIG_HOME="$sandbox/config"
export XDG_CACHE_HOME="$sandbox/cache"
export XDG_RUNTIME_DIR="$sandbox/runtime"
mkdir -p "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"

# Weston uses Xvfb only as its output backend to provide a real input seat.
# The tested Qt clients use Wayland exclusively; no Xwayland or X11 fallback.
case "${QT_QPA_PLATFORM:-xcb}" in
    xcb)
        export XDG_SESSION_TYPE=x11
        ;;
    wayland)
        export WAYLAND_DISPLAY=kopypast-ci
        export XDG_SESSION_TYPE=wayland
        weston --backend=x11 --renderer=pixman --socket="$WAYLAND_DISPLAY" \
            --width=1280 --height=800 --idle-time=0 --no-config >"$sandbox/weston.log" 2>&1 &
        compositor=$!
        for attempt in {1..30}; do
            kill -0 "$compositor"
            if [[ -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" ]]; then
                break
            fi
            sleep 1
        done
        test -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY"
        # Test driver may send physical input to Weston's virtual output.
        # Keep DISPLAY unset in every Qt Wayland client.
        export KOPYPAST_TEST_OUTPUT_DISPLAY="$DISPLAY"
        unset DISPLAY
        ;;
    *)
        echo "Unsupported QT_QPA_PLATFORM: $QT_QPA_PLATFORM"
        exit 1
        ;;
esac

namespace=$(jq -er '.KPlugin.Id' package/metadata.json)
kpackagetool6 -t Plasma/Applet --install package
installed="$XDG_DATA_HOME/plasma/plasmoids/$namespace"
test -f "$installed/contents/ui/main.qml"
test "$(jq -er '.KPlugin.Id' "$installed/metadata.json")" = "$namespace"

# Add completion probes only to the disposable installed copy. Import tracing
# is not reliable evidence of successful component creation.
main="$installed/contents/ui/main.qml"
sed -i '/^    id: root$/a\    Component.onCompleted: console.warn("KOPYPAST_SMOKE_ROOT_READY")' "$main"
# Preserve the popup's existing completion handler while adding the probe.
sed -i 's/^        Component\.onCompleted: Qt\.callLater(focusOnOpen)$/        Component.onCompleted: { Qt.callLater(focusOnOpen); console.warn("KOPYPAST_SMOKE_CONTENT_READY") }/' "$main"
grep -Fq 'Component.onCompleted: console.warn("KOPYPAST_SMOKE_ROOT_READY")' "$main"
grep -Fq 'console.warn("KOPYPAST_SMOKE_CONTENT_READY")' "$main"
# Record whether the popup hides on focus loss for each relevant setting,
# then restore the defaults.
sed -i '/^    id: root$/a\    Timer { running: true; interval: 200; onTriggered: { const c = plasmoid.configuration; const states = []; for (const pinned of [false, true]) for (const close of [true, false]) { c.isPinned = pinned; c.closeOnFocusLoss = close; states.push(pinned + "/" + close + "=" + hideOnWindowDeactivate) } c.isPinned = false; c.closeOnFocusLoss = true; console.warn("KOPYPAST_SMOKE_FOCUS_LOSS " + states.join(" ")) } }' "$main"
grep -Fq 'KOPYPAST_SMOKE_FOCUS_LOSS' "$main"
# Hide the search field while it holds a query, then restore the defaults.
sed -i '/^        id: popupContent$/a\        Timer { running: true; interval: 600; onTriggered: { const c = plasmoid.configuration; const saved = c.snippets; c.snippets = JSON.stringify([{title: "First", text: "a"}, {title: "Second", text: "b"}]); searchField.text = "first"; const states = ["query=" + snippetList.records.length]; c.showSearchField = false; states.push("hidden=" + snippetList.records.length + "/" + root.searchQuery); c.showSearchField = true; states.push("shown=" + snippetList.records.length + "/" + searchField.text); c.snippets = saved; console.warn("KOPYPAST_SMOKE_SEARCH " + states.join(" ") + ".") } }' "$main"
grep -Fq 'KOPYPAST_SMOKE_SEARCH' "$main"
# Undo a deletion, then one whose snippet is already back.
sed -i '/^        id: popupContent$/a\        Timer { running: true; interval: 800; onTriggered: { const c = plasmoid.configuration; const saved = c.snippets; c.snippets = JSON.stringify([{id: "u", title: "First", text: "a"}]); const states = []; lastDeletion = snippetModel.removeForUndo(0); undoDeletion(); states.push("undone=" + snippetModel.count + "/" + (lastDeletion === null)); lastDeletion = snippetModel.removeForUndo(0); c.snippets = JSON.stringify([{id: "u", title: "First", text: "a"}]); undoDeletion(); states.push("back=" + snippetModel.count + "/" + (lastDeletion === null)); c.snippets = saved; console.warn("KOPYPAST_SMOKE_UNDO " + states.join(" ") + ".") } }' "$main"
grep -Fq 'KOPYPAST_SMOKE_UNDO' "$main"

# Qt built with journald support may send logs to a journal that is absent
# in the container. Force all diagnostics into the captured stderr stream.
export QT_FORCE_STDERR_LOGGING=1
export QT_LOGGING_RULES="*.warning=true;*.critical=true;qml.debug=true"
plasmoidviewer -a "$namespace" -f planar -l floating >"$sandbox/viewer.log" 2>&1 &
viewer=$!
if [[ "$QT_QPA_PLATFORM" == xcb ]]; then
    timeout 30 xdotool search --sync --onlyvisible --pid "$viewer" >/dev/null
fi

# Require successful creation of both the applet and its full representation.
for attempt in {1..30}; do
    kill -0 "$viewer"
    if grep -Fq 'KOPYPAST_SMOKE_ROOT_READY' "$sandbox/viewer.log" &&
       grep -Fq 'KOPYPAST_SMOKE_CONTENT_READY' "$sandbox/viewer.log"; then
        break
    fi
    sleep 1
done
if ! grep -Fq 'KOPYPAST_SMOKE_ROOT_READY' "$sandbox/viewer.log" ||
   ! grep -Fq 'KOPYPAST_SMOKE_CONTENT_READY' "$sandbox/viewer.log"; then
    echo "Plasma applet did not complete component creation (see viewer diagnostics below)"
    exit 1
fi
expected_focus_loss="KOPYPAST_SMOKE_FOCUS_LOSS false/true=true false/false=false true/true=false true/false=false"
for attempt in {1..10}; do
    grep -Fq "KOPYPAST_SMOKE_FOCUS_LOSS" "$sandbox/viewer.log" && break
    sleep 1
done
if ! grep -Fq "$expected_focus_loss" "$sandbox/viewer.log"; then
    echo "Popup focus-loss setting not applied; expected: $expected_focus_loss"
    grep -F "KOPYPAST_SMOKE_FOCUS_LOSS" "$sandbox/viewer.log" || true
    exit 1
fi
expected_search="KOPYPAST_SMOKE_SEARCH query=1 hidden=2/ shown=2/."
for attempt in {1..10}; do
    grep -Fq "KOPYPAST_SMOKE_SEARCH" "$sandbox/viewer.log" && break
    sleep 1
done
if ! grep -Fq "$expected_search" "$sandbox/viewer.log"; then
    echo "Hiding the search field kept its query; expected: $expected_search"
    grep -F "KOPYPAST_SMOKE_SEARCH" "$sandbox/viewer.log" || true
    exit 1
fi
expected_undo="KOPYPAST_SMOKE_UNDO undone=1/true back=1/true."
for attempt in {1..10}; do
    grep -Fq "KOPYPAST_SMOKE_UNDO" "$sandbox/viewer.log" && break
    sleep 1
done
if ! grep -Fq "$expected_undo" "$sandbox/viewer.log"; then
    echo "Undo did not clear its button; expected: $expected_undo"
    grep -F "KOPYPAST_SMOKE_UNDO" "$sandbox/viewer.log" || true
    exit 1
fi
if grep -E 'QQmlComponent: Component is not ready|Error loading QML|Failed to load applet|Type .* unavailable|module ".*" is not installed|io\.github\.fooftilly\.kopypast/.*(ReferenceError|TypeError|SyntaxError|Cannot assign|Unable to assign)' "$sandbox/viewer.log"; then
    echo "Plasma widget load failed"
    exit 1
fi
echo "Installed Plasma widget loaded with $QT_QPA_PLATFORM"

kill "$viewer"
wait "$viewer" || true
viewer=""

/usr/lib/qt6/bin/qmltestrunner -input integration

# Exercise a real selection transfer to a second Qt process.
bash integration/clipboard-peer.sh
