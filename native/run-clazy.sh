#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs Clazy on the native module's own C++ sources and tests.
#
#   bash native/run-clazy.sh [build-dir]
#
# Exit status: 0 no findings, 1 findings, 2 the analysis itself failed (a
# missing tool, a configure or build error, a source Clazy could not parse,
# or a self-test that did not report the known-bad fixture).
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
build="${1:-$root/build/native-clazy}"
clazy="${CLAZY:-clazy-standalone}"

# The default levels 0 and 1 plus level 2 and manual checks that look for
# real Qt defects (lifetime, connections, containers, properties, headers).
checks="level0,level1,level2,assert-with-side-effects,container-inside-loop,detaching-member"
checks+=",heap-allocated-small-trivial-type,ifndef-define-typo,isempty-vs-count"
checks+=",qhash-with-char-pointer-key,qproperty-type-mismatch,unexpected-flag-enumerator-value"
checks+=",use-arrow-operator-instead-of-data,raw-environment-function,unneeded-cast"
checks+=",qvariant-template-instantiation,signal-with-return-value"

fail() { echo "clazy analysis error: $*" >&2; exit 2; }

command -v "$clazy" >/dev/null || fail "$clazy is not installed"
command -v clang++ >/dev/null || fail "clang++ is not installed"
echo "Using $("$clazy" --version 2>&1 | head -n 1 | sed 's/^ *//')"

# Building first generates the moc and QML registration sources that the
# owned files include. Those generated files are not analysed.
cmake -S "$root/native" -B "$build" -G Ninja -DCMAKE_BUILD_TYPE=Debug \
    -DCMAKE_CXX_COMPILER=clang++ -DBUILD_TESTING=ON \
    -DCMAKE_EXPORT_COMPILE_COMMANDS=ON >/dev/null || fail "CMake configure failed"
cmake --build "$build" >/dev/null || fail "the build failed; run cmake --build $build"

analyse() { # source [extra clazy arguments]
    local source="$1"; shift
    "$clazy" -p "$build" --checks="$checks" --header-filter="^$root/native/" \
        --ignore-dirs="^($build|/usr)/" "$@" "$source" 2>&1
}

# A Clazy that runs but reports nothing would look like a clean result.
expected=(lambda-in-connect connect-non-signal container-anti-pattern qstring-arg)
fixture="$root/native/clazy-fixtures/known_bad.cpp"
# The fixture is not in the build, so reuse a module source's compile flags.
fixturedb="$build/clazy-fixture"
mkdir -p "$fixturedb"
python3 - "$build/compile_commands.json" "$root/native/backupfile.cpp" "$fixture" \
    "$fixturedb/compile_commands.json" <<'PY' || fail "could not prepare the fixture"
import json, sys
db, model, fixture, out = sys.argv[1:]
entry = next(e for e in json.load(open(db)) if e["file"] == model)
entry["command"] = entry["command"].replace(model, fixture)
entry["file"] = fixture
json.dump([entry], open(out, "w"))
PY
selftest="$("$clazy" -p "$fixturedb" --checks="$checks" --header-filter="^$root/native/" \
    --ignore-dirs="^($build|/usr)/" "$fixture" 2>&1)"
grep -q ': error: ' <<<"$selftest" && { echo "$selftest" >&2; fail "self-test: $fixture did not compile"; }
for check in "${expected[@]}"; do
    grep -q -- "-Wclazy-$check" <<<"$selftest" \
        || { echo "$selftest" >&2; fail "self-test: $check was not reported for $fixture"; }
done
echo "Self-test: the known-bad fixture reports ${expected[*]}"

findings=0
for source in "$root"/native/*.cpp; do
    output="$(analyse "$source")"
    status=$?
    if [ "$status" -ne 0 ] || grep -q ': error: ' <<<"$output"; then
        echo "$output" >&2
        fail "Clazy could not analyse ${source#"$root"/} (exit $status)"
    fi
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        findings=$((findings + 1))
        echo "$line"
        if [ -n "${GITHUB_ACTIONS:-}" ]; then
            # file:line:col: warning: message [-Wclazy-check]
            file="${line%%:*}"; rest="${line#*:}"; number="${rest%%:*}"
            echo "::warning file=${file#"$root"/},line=$number::${line#*warning: }"
        fi
    done < <(grep -E ': warning: .*\[-Wclazy-' <<<"$output" | sort -u)
done

echo "Clazy findings: $findings"
[ "$findings" -eq 0 ]
