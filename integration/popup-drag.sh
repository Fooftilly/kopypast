#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Drag a snippet from the real popup into a separate Qt client with real
# input, then check the text that client received. A drop the receiver
# refuses must not count as a use; an accepted one must. Run with
# QT_QPA_PLATFORM=wayland (Weston nested in an X server of at least
# 1920x1080). The xcb mode works with plain Qt clients, but under Xvfb the
# pointer events xdotool sends did not reach plasmoidviewer's window in CI,
# so CI runs it on Wayland only.
set -euo pipefail
root=$(pwd)
sandbox=$(mktemp -d)
pids=()
compositor=""
qml=${KOPYPAST_QML_TOOL:-/usr/lib/qt6/bin/qml}
cleanup() {
    for pid in "${pids[@]}"; do
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
    done
    if [[ -n "$compositor" ]]; then
        kill "$compositor" 2>/dev/null || true
        wait "$compositor" 2>/dev/null || true
    fi
    for log in "$sandbox"/*.log; do
        [[ -f "$log" ]] && { echo "== $(basename "$log")"; cat "$log"; }
    done
    rm -rf "$sandbox"
}
trap cleanup EXIT

export XDG_RUNTIME_DIR="$sandbox/runtime"
mkdir -p "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"
export QT_FORCE_STDERR_LOGGING=1
export QT_LOGGING_RULES="*.warning=true;*.critical=true;qml.debug=true"
output_display="$DISPLAY"
case "$QT_QPA_PLATFORM" in
    xcb)
        # No window manager runs, so windows keep the positions they ask
        # for: the popup at the origin and the receiver to its right.
        export XDG_SESSION_TYPE=x11
        ;;
    wayland)
        export XDG_SESSION_TYPE=wayland
        export WAYLAND_DISPLAY=kopypast-popup-drag
        # Without client-side decorations a window's content starts at the
        # position Weston reports for its view.
        export QT_WAYLAND_DISABLE_WINDOWDECORATION=1
        # One output in one X window: X keeps a pressed button's events on
        # the window where it was pressed, so a drag could not cross outputs.
        weston --backend=x11 --renderer=pixman --socket="$WAYLAND_DISPLAY" \
            --width=1600 --height=900 --idle-time=0 --no-config --debug \
            >"$sandbox/weston.log" 2>&1 &
        compositor=$!
        for attempt in {1..30}; do
            kill -0 "$compositor"
            [[ -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" ]] && break
            sleep 1
        done
        test -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY"
        unset DISPLAY
        ;;
    *) exit 2 ;;
esac

# Wait for a marker in a log; the process may print it and exit.
wait_marker() {
    local pid=$1 log=$2 marker=$3 tries=${4:-40}
    for ((attempt = 0; attempt < tries; attempt++)); do
        grep -Fq "$marker" "$log" && return 0
        if ! kill -0 "$pid" 2>/dev/null; then
            grep -Fq "$marker" "$log" && return 0
            echo "Process exited before marker: $marker"
            return 1
        fi
        sleep 0.5
    done
    echo "Missing marker: $marker"
    return 1
}

count_marker() {
    grep -Fc "$2" "$1" || true
}

# Weston places windows itself. Print the top-level view of a process as
# "x1 y1 x2 y2" in output coordinates, from the compositor's scene graph.
view_rect() {
    timeout 5 weston-debug scene-graph 2>/dev/null | awk -v pid="$1" '
        /role xdg_toplevel, PID / { inside = index($0, "PID " pid ",") > 0; next }
        inside && /position:/ { gsub(/[(),]/, " "); print $2, $3, $5, $6; exit }'
}

# The visible X11 window of a process as "x1 y1 x2 y2".
x11_rect() {
    local window
    window=$(DISPLAY="$output_display" xdotool search --onlyvisible --pid "$1" 2>/dev/null | head -n 1)
    [[ -n "$window" ]] || return 0
    DISPLAY="$output_display" xdotool getwindowgeometry "$window" | awk '
        /Position:/ { split($2, p, ","); x = p[1]; y = p[2] }
        /Geometry:/ { split($2, g, "x"); print x, y, x + g[1], y + g[2] }'
}

# Press, move past the drag threshold, cross to the target and release.
drag() {
    local sx=$1 sy=$2 tx=$3 ty=$4
    DISPLAY="$output_display" xdotool mousemove "$sx" "$sy" sleep 0.3 mousedown 1 sleep 0.2 \
        mousemove $((sx + 15)) "$sy" sleep 0.2 mousemove $((sx + 40)) $((sy + 5)) sleep 0.2 \
        mousemove $(((sx + tx) / 2)) $(((sy + ty) / 2)) sleep 0.2 \
        mousemove "$tx" "$ty" sleep 0.3 mousemove $((tx + 5)) $((ty + 5)) sleep 0.5 mouseup 1
}

namespace=$(jq -er '.KPlugin.Id' package/metadata.json)
# {YEAR} is resolved when the drag starts; the receiver expects the result.
snippet='{"title":"Drag","text":"    Kopypast drag and drop {YEAR}\n<b>literal</b>\tčćž 日本語 😀\n"}'

home="$sandbox/viewer"
mkdir -p "$home/data" "$home/config" "$home/cache"
XDG_DATA_HOME="$home/data" kpackagetool6 -t Plasma/Applet --install "$root/package" >/dev/null
ui="$home/data/plasma/plasmoids/$namespace/contents/ui"
seed=$(jq -cn --argjson s "$snippet" '[range(20) as $i | $s + {id: ("s" + ($i|tostring))}]')
# Test-only probes in the disposable installed copy: seed snippets, size the
# window, report the first snippet's position and the drag's outcome. The
# drag itself follows real input.
SEED="$seed" perl -0pi -e '
    s/^    id: root\n/    id: root\n    Component.onCompleted: {\n        const seed = JSON.stringify($ENV{SEED});\n        if (typeof libraryRouter !== "undefined") libraryRouter.localConfig = seed; else snippetModel.loadFromConfig(seed);\n    }\n/m;
    s/^(        Component\.onCompleted: Qt\.callLater\(focusOnOpen\)\n)/$1        Timer { running: true; repeat: true; interval: 1000; onTriggered: { const d = snippetList.itemAtIndex(0); if (d) { const g = d.mapToItem(null, d.width \/ 2, d.height \/ 2); const s = d.mapToGlobal(d.width \/ 2, d.height \/ 2); console.warn("KOPYPAST_DRAG_TARGET " + Math.round(g.x) + " " + Math.round(g.y) + " " + Math.round(s.x) + " " + Math.round(s.y)); const w = d.Window.window; console.warn("KOPYPAST_DRAG_WINDOW " + w.x + " " + w.y + " " + w.width + " " + w.height); const first = snippetList.records[0]; const live = snippetModel.snippets[snippetModel.indexOfId(first.id)]; const stored = JSON.parse(plasmoid.configuration.snippets).find(function(x) { return x.id === first.id }); console.warn("KOPYPAST_USAGE " + first.id + " " + live.usageCount + " " + (stored ? (stored.usageCount === undefined ? 0 : stored.usageCount) : -1)) } } }\n        Timer { running: true; interval: 500; onTriggered: { const w = popupContent.Window.window; w.visibility = Window.Windowed; w.x = 0; w.y = 0; w.width = 640; w.height = 600; console.warn("KOPYPAST_DRAG_READY") } }\n/m;
    s/^                    onDropped: function\(snippetId\) \{ snippetActions\.finishDrop\(snippetId\) \}\n/                    onDropped: function(snippetId) { const recorded = snippetActions.finishDrop(snippetId); console.warn("KOPYPAST_DROP_USED " + snippetId + " " + recorded) }\n/m;
' "$ui/main.qml"
perl -0pi -e '
    s/^(        started\(snippetId\)\n)/$1        console.warn("KOPYPAST_DRAG_STARTED")\n/m;
    s/^(    function finish\(dropAction\) \{\n)/$1        console.warn("KOPYPAST_DRAG_FINISHED " + dropAction)\n/m;
' "$ui/SnippetDragSource.qml"
for probe in KOPYPAST_DRAG_TARGET KOPYPAST_DRAG_READY KOPYPAST_DROP_USED; do
    grep -Fq "$probe" "$ui/main.qml"
done
grep -Fq KOPYPAST_DRAG_STARTED "$ui/SnippetDragSource.qml"
grep -Fq KOPYPAST_DRAG_FINISHED "$ui/SnippetDragSource.qml"

viewer_log="$sandbox/viewer.log"
XDG_DATA_HOME="$home/data" XDG_CONFIG_HOME="$home/config" XDG_CACHE_HOME="$home/cache" \
    plasmoidviewer -a "$namespace" -f planar -l floating >"$viewer_log" 2>&1 &
viewer=$!
pids+=("$viewer")
wait_marker "$viewer" "$viewer_log" KOPYPAST_DRAG_READY
sleep 2
wait_marker "$viewer" "$viewer_log" KOPYPAST_DRAG_TARGET
# Scene and global coordinates of the first snippet's centre.
read -r _ local_x local_y global_x global_y < <(grep -o 'KOPYPAST_DRAG_TARGET [0-9]* [0-9]* -\?[0-9]* -\?[0-9]*' "$viewer_log" | tail -n 1)
if [[ "$QT_QPA_PLATFORM" == wayland ]]; then
    # A Wayland client does not know where its window is.
    read -r -a viewer_rect < <(view_rect "$viewer")
    [[ ${#viewer_rect[@]} -eq 4 ]] || { echo "Popup window not found in the scene graph"; exit 1; }
    source_x=$((viewer_rect[0] + local_x))
    source_y=$((viewer_rect[1] + local_y))
else
    # On X11 the window's actual geometry is known to the client.
    source_x=$global_x
    source_y=$global_y
    read -r -a viewer_rect < <(x11_rect "$viewer")
    [[ ${#viewer_rect[@]} -eq 4 ]] || { echo "Popup window not found"; exit 1; }
fi
echo "Popup at ${viewer_rect[*]}, first snippet at $source_x $source_y"
grep -o 'KOPYPAST_DRAG_WINDOW .*' "$viewer_log" | tail -n 1 || true

# Start a receiver and print the point to drop on. Under Weston the receiver
# is placed at random, so start it again until it does not overlap the
# popup: pressing on the popup raises it above other windows.
receiver=""
start_receiver() {
    local mode=$1 log="$sandbox/receiver-$1.log"
    for attempt in {1..20}; do
        "$qml" "$root/integration/drag-peer/Receiver.qml" -- "$mode" >"$log" 2>&1 &
        receiver=$!
        pids+=("$receiver")
        wait_marker "$receiver" "$log" KOPYPAST_RECEIVER_READY
        sleep 1
        local rect
        if [[ "$QT_QPA_PLATFORM" == wayland ]]; then
            read -r -a rect < <(view_rect "$receiver")
        else
            # Keep the receiver right of the popup whatever Qt placed it at.
            local window
            for window in $(DISPLAY="$output_display" xdotool search --onlyvisible --pid "$receiver" 2>/dev/null); do
                DISPLAY="$output_display" xdotool windowmove --sync "$window" 1280 100 || true
            done
            sleep 0.5
            read -r -a rect < <(x11_rect "$receiver")
        fi
        if [[ ${#rect[@]} -eq 4 ]] && { ((rect[0] >= viewer_rect[2] || rect[2] <= viewer_rect[0])) \
                || ((rect[1] >= viewer_rect[3] || rect[3] <= viewer_rect[1])); }; then
            target_x=$(((rect[0] + rect[2]) / 2))
            target_y=$(((rect[1] + rect[3]) / 2))
            echo "Receiver at ${rect[*]}"
            return 0
        fi
        kill "$receiver"
        wait "$receiver" 2>/dev/null || true
    done
    echo "Could not place the receiver beside the popup"
    return 1
}

stop_receiver() {
    kill "$receiver" 2>/dev/null || true
    wait "$receiver" 2>/dev/null || true
}

# Drag until the receiver reports the drag entering it, then wait for the
# popup to report how the drag ended.
drag_to_receiver() {
    local log=$1
    local finished
    finished=$(count_marker "$viewer_log" KOPYPAST_DRAG_FINISHED)
    for attempt in {1..3}; do
        drag "$source_x" "$source_y" "$target_x" "$target_y"
        for wait in {1..20}; do
            (($(count_marker "$viewer_log" KOPYPAST_DRAG_FINISHED) > finished)) && break
            sleep 0.5
        done
        if grep -Fq KOPYPAST_DROP_ENTERED "$log"; then
            (($(count_marker "$viewer_log" KOPYPAST_DRAG_FINISHED) > finished)) || {
                echo "The popup did not report the end of the drag"
                return 1
            }
            return 0
        fi
        finished=$(count_marker "$viewer_log" KOPYPAST_DRAG_FINISHED)
        sleep 1
    done
    echo "The drag never reached the receiver"
    return 1
}

# The first snippet's use count in the model and in the saved settings, as
# "id live stored", from the latest report. The saved format leaves out a
# count of 0.
usage() {
    grep -o 'KOPYPAST_USAGE [^ ]* -\?[0-9]* -\?[0-9]*' "$viewer_log" | tail -n 1 | cut -d' ' -f2-
}

# Wait until the reported use count equals the expected one in both places.
wait_usage() {
    local id=$1 expected=$2
    for attempt in {1..20}; do
        [[ "$(usage)" == "$id $expected $expected" ]] && return 0
        sleep 0.5
    done
    echo "Use count is $(usage), expected $id $expected $expected"
    return 1
}

wait_marker "$viewer" "$viewer_log" KOPYPAST_USAGE
read -r first_id first_count first_stored < <(usage)
[[ "$first_count" == "$first_stored" ]] || { echo "Saved use count differs: $(usage)"; exit 1; }

# A refused drop transfers nothing and is not a use.
start_receiver refuse
drag_to_receiver "$sandbox/receiver-refuse.log"
grep -Fq KOPYPAST_DROP_REFUSED "$sandbox/receiver-refuse.log"
if grep -Fq KOPYPAST_DROP_RECEIVED "$sandbox/receiver-refuse.log"; then
    echo "A refused drag delivered its text"
    exit 1
fi
grep -o 'KOPYPAST_DRAG_FINISHED [0-9]*' "$viewer_log" | tail -n 1 | grep -Fqx "KOPYPAST_DRAG_FINISHED 0"
if grep -Fq KOPYPAST_DROP_USED "$viewer_log"; then
    echo "A refused drop counted as a use"
    exit 1
fi
# Two more reports, so a late change to the count would show.
sleep 2.5
wait_usage "$first_id" "$first_count"
stop_receiver

# An accepted drop delivers the resolved text as text/plain and counts one use.
start_receiver accept
drag_to_receiver "$sandbox/receiver-accept.log"
wait_marker "$receiver" "$sandbox/receiver-accept.log" KOPYPAST_DROP_TEXT_OK
# The use is recorded after the drag has returned and the settings are saved.
wait_marker "$viewer" "$viewer_log" KOPYPAST_DROP_USED
grep -F KOPYPAST_DROP_ENTERED "$sandbox/receiver-accept.log" | grep -Fq '"text/plain"'
grep -o 'KOPYPAST_DRAG_FINISHED [0-9]*' "$viewer_log" | tail -n 1 | grep -Fqx "KOPYPAST_DRAG_FINISHED 1"
test "$(count_marker "$viewer_log" KOPYPAST_DROP_USED)" -eq 1
grep -Fq "KOPYPAST_DROP_USED $first_id true" "$viewer_log"
wait_usage "$first_id" $((first_count + 1))
kill -0 "$viewer"
stop_receiver
echo "Popup drag and drop verified with $QT_QPA_PLATFORM"
