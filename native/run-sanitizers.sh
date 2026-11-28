#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds the native module and its tests with ASan and UBSan, runs CTest and,
# when Kirigami is installed, the QML integration tests against the
# instrumented module. Any sanitizer report makes this script fail with
# status 1. It supports GCC only and exits with status 2 for other compilers.
#
#   bash native/run-sanitizers.sh [build-dir]
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
build="${1:-$root/build/native-sanitize}"
mkdir -p "$build"
# The QML tests run from another directory, so paths must be absolute.
build="$(cd "$build" && pwd)"
prefix="$build/install"
runner="${QMLTESTRUNNER:-/usr/lib/qt6/bin/qmltestrunner}"

cmake -S "$root/native" -B "$build" -G Ninja -DCMAKE_BUILD_TYPE=Debug \
    -DBUILD_TESTING=ON -DKOPYPAST_SANITIZE=ON
# The runtime preloading below relies on GCC's libasan and libubsan.
compiler_id="$(sed -n 's/^set(CMAKE_CXX_COMPILER_ID "\(.*\)")$/\1/p' "$build"/CMakeFiles/*/CMakeCXXCompiler.cmake 2>/dev/null | head -n 1 || true)"
if [ "$compiler_id" != GNU ]; then
    echo "run-sanitizers.sh supports GCC only (CMake found '${compiler_id:-unknown}')." >&2
    echo "Use a new build directory with CXX=g++ or the default compiler." >&2
    exit 2
fi
cmake --build "$build"
QT_QPA_PLATFORM=offscreen ctest --test-dir "$build" --output-on-failure

cmake --install "$build" --prefix "$prefix" >/dev/null
module="$(find "$prefix" -name libkopypastfileio.so -print -quit)"
if ! ldd "$module" | grep -q libasan; then
    echo "error: $module is not instrumented" >&2
    exit 1
fi

# qmltestrunner itself is not instrumented, so the runtimes are preloaded.
# The C++ tests above already prove that a finding fails the run.
compiler="$(sed -n 's/^CMAKE_CXX_COMPILER:[A-Z]*=//p' "$build/CMakeCache.txt")"
asan="$("$compiler" -print-file-name=libasan.so)"
ubsan="$("$compiler" -print-file-name=libubsan.so)"
# Only the runner gets them: other tools would report their own leaks.
sanitized=(env "LD_PRELOAD=$asan $ubsan"
    "ASAN_OPTIONS=detect_leaks=1:halt_on_error=1:strict_string_checks=1"
    "UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1")
export QML_IMPORT_PATH="${module%/io/github/fooftilly/kopypast/fileio/*}"
export QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software

data="$(mktemp -d)"
trap 'rm -rf "$data"' EXIT
cd "$data"
tests=(tst_clipboardwriter.qml tst_sharedlibrarysession.qml)
if [ -d /usr/lib/qt6/qml/org/kde/kirigami ]; then
    tests=(tst_backupfiledialog.qml tst_historydialog.qml "${tests[@]}")
else
    echo "Kirigami is not installed: skipping tst_backupfiledialog.qml and tst_historydialog.qml" >&2
fi
for test in "${tests[@]}"; do
    echo "== $test"
    XDG_DATA_HOME="$data/xdg" "${sanitized[@]}" "$runner" -input "$root/native/integration/$test"
done
