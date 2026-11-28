"""Check that the template matches the QML sources and that every
translation catalog was merged with it.

Run translate/update-pot.sh after changing user-visible strings: it merges
the template into each catalog, leaving new strings empty for translators.
"""
from pathlib import Path
import subprocess
import sys
import tempfile

import polib


def key(entry):
    return (entry.msgctxt, entry.msgid, entry.msgid_plural)


def differences(template, catalog):
    """Return (missing, stale): template entries absent from the catalog and
    active catalog entries no longer in the template."""
    expected = {key(entry) for entry in template if not entry.obsolete}
    present = {key(entry) for entry in catalog if not entry.obsolete}
    return sorted(expected - present, key=str), sorted(present - expected, key=str)


def extract(directory):
    """Return the template extracted from the current QML sources."""
    script = Path(directory) / "update-pot.sh"
    with tempfile.TemporaryDirectory() as staging:
        fresh = Path(staging) / "kopypast.pot"
        subprocess.run(["bash", str(script), "--extract-only", str(fresh)],
                       check=True, stdout=subprocess.DEVNULL)
        return polib.pofile(str(fresh))


def main(directory="translate", fresh=None):
    """fresh is the template extracted from the sources; by default it is
    extracted with update-pot.sh. Pass False to skip that comparison."""
    template = polib.pofile(str(Path(directory) / "kopypast.pot"))
    if fresh is None:
        fresh = extract(directory)
    failed = False
    if fresh is not False:
        # Only the message keys count, not dates or source locations.
        added, removed = differences(fresh, template)
        for entry in added:
            print(f"{directory}/kopypast.pot: missing source string {entry[1]!r}", file=sys.stderr)
        for entry in removed:
            print(f"{directory}/kopypast.pot: string no longer in the sources {entry[1]!r}",
                  file=sys.stderr)
        failed = bool(added or removed)
    for path in sorted(Path(directory).glob("*.po")):
        missing, stale = differences(template, polib.pofile(str(path)))
        for entry in missing:
            print(f"{path}: missing template string {entry[1]!r}", file=sys.stderr)
        for entry in stale:
            print(f"{path}: string no longer in the template {entry[1]!r}", file=sys.stderr)
        failed = failed or bool(missing or stale)
    if failed:
        print("Run translate/update-pot.sh to update the template and merge it into the catalogs.",
              file=sys.stderr)
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
