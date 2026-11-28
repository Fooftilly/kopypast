#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Kopypast contributors
# SPDX-License-Identifier: GPL-3.0-or-later
"""Runs qmllint on Kopypast's QML and reports file:line diagnostics.

    python3 tests/qmllint/run_qmllint.py [--qmllint PATH] [--native-qml DIR]

Every diagnostic is printed. Only the categories in GATED fail the run, so
the check can start advisory and become stricter one category at a time.

Exit status: 0 no gated diagnostics, 1 gated diagnostics, 2 the lint itself
failed (qmllint missing or crashed, unreadable output, or a self-test that
did not report the known-bad fixture).
"""

import argparse
import collections
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FIXTURE = ROOT / "tests/qmllint/fixtures/invalid_binding.qml"
FIXTURE_EXPECTED = {"incompatible-type", "missing-property", "import"}

# Categories that fail the run. A category joins this list once it reports
# no false positives in CI; see "Promoting a category" in the README.
GATED = {
    "import",
    "incompatible-type",
    "missing-property",
    "missing-type",
    "unresolved-type",
    "read-only-property",
    "required",
    "duplicate-property-binding",
    "duplicated-name",
    "alias-cycle",
    "inheritance-cycle",
    "renamed-type",
    "signal-handler-parameters",
    "syntax",
}


def qml_files(*patterns):
    files = []
    for pattern in patterns:
        files.extend(sorted(ROOT.glob(pattern)))
    return [f for f in files if "qmllint/fixtures" not in f.as_posix()]


def run_qmllint(qmllint, files, import_paths):
    """Returns the parsed qmllint JSON report for files."""
    with tempfile.TemporaryDirectory() as tmp:
        report = Path(tmp) / "report.json"
        command = [qmllint, "--json", str(report)]
        for path in import_paths:
            command += ["-I", str(path)]
        command += [str(f) for f in files]
        env = dict(os.environ, LC_ALL=os.environ.get("LC_ALL", "C.UTF-8"))
        result = subprocess.run(command, capture_output=True, text=True, env=env, cwd=ROOT)
        # qmllint exits 0 or 1 depending on the findings; anything else, or
        # a missing report, means it did not finish.
        if result.returncode not in (0, 1) or not report.exists():
            raise RuntimeError(f"qmllint exited {result.returncode}:\n{result.stderr}")
        try:
            return json.loads(report.read_text())
        except json.JSONDecodeError as error:
            raise RuntimeError(f"unreadable qmllint report: {error}") from error


def diagnostics(report):
    for entry in report.get("files", []):
        path = Path(entry["filename"])
        if not entry.get("success", True) and not entry.get("warnings"):
            raise RuntimeError(f"qmllint could not process {path}")
        for warning in entry.get("warnings", []):
            yield path, warning


def relative(path):
    try:
        return path.resolve().relative_to(ROOT).as_posix()
    except ValueError:
        return path.as_posix()


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--qmllint", default=os.environ.get("QMLLINT")
                        or shutil.which("qmllint6") or "/usr/lib/qt6/bin/qmllint")
    parser.add_argument("--native-qml", type=Path,
                        help="QML import root holding the built native module; "
                        "without it, tests that import the module are skipped")
    args = parser.parse_args()

    if not Path(args.qmllint).exists() and not shutil.which(args.qmllint):
        print(f"qmllint error: {args.qmllint} not found", file=sys.stderr)
        return 2

    # Shipped QML loads the optional native module only through
    # Qt.createQmlObject, so linting it without the module is the
    # module-absent configuration. The native integration tests import it
    # statically and need the built module's qmltypes.
    groups = [
        ("shipped", qml_files("package/contents/**/*.qml"), []),
        ("tests", qml_files("tests/*.qml"), []),
        ("integration", qml_files("integration/*.qml"), []),
    ]
    if args.native_qml:
        module = args.native_qml / "io/github/fooftilly/kopypast/fileio/kopypastfileio.qmltypes"
        if not module.exists():
            print(f"qmllint error: {module} not found; build the native module first",
                  file=sys.stderr)
            return 2
        groups.append(("native", qml_files("native/integration/*.qml"), [args.native_qml]))
    else:
        print("No --native-qml: skipping native/integration (needs the built module)")

    annotate = bool(os.environ.get("GITHUB_ACTIONS"))
    try:
        found = {w["id"] for _, w in diagnostics(run_qmllint(args.qmllint, [FIXTURE], []))}
        missing = FIXTURE_EXPECTED - found
        if missing:
            print(f"qmllint error: self-test did not report {sorted(missing)} "
                  f"in {relative(FIXTURE)}", file=sys.stderr)
            return 2
        print(f"Self-test: {relative(FIXTURE)} reports {', '.join(sorted(FIXTURE_EXPECTED))}")

        counts = collections.Counter()
        gated = 0
        for name, files, paths in groups:
            for path, warning in diagnostics(run_qmllint(args.qmllint, files, paths)):
                category = warning.get("id", "unknown")
                counts[(name, category)] += 1
                line, column = warning.get("line", 0), warning.get("column", 0)
                message = warning["message"].splitlines()[0]
                is_gated = category in GATED
                gated += is_gated
                level = "error" if is_gated else "advisory"
                print(f"{relative(path)}:{line}:{column}: {level} [{category}] {message}")
                if annotate and is_gated:
                    print(f"::error file={relative(path)},line={line},col={column}"
                          f"::[{category}] {message}")
    except RuntimeError as error:
        print(f"qmllint error: {error}", file=sys.stderr)
        return 2

    lines = ["| Files | Category | Count | Gate |", "|---|---|---|---|"]
    for (name, category), count in sorted(counts.items()):
        lines.append(f"| {name} | {category} | {count} | {'yes' if category in GATED else ''} |")
    print("\n".join(lines))
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as out:
            out.write("### qmllint\n\n" + ("\n".join(lines) if counts else "No diagnostics.") + "\n")
    print(f"qmllint: {sum(counts.values())} diagnostics, {gated} in gated categories")
    return 1 if gated else 0


if __name__ == "__main__":
    sys.exit(main())
