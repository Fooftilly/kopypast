"""Check that every translation catalog was merged with the current template.

Run translate/update-pot.sh after changing user-visible strings: it merges
the template into each catalog, leaving new strings empty for translators.
"""
from pathlib import Path
import sys

import polib


def key(entry):
    return (entry.msgctxt, entry.msgid, entry.msgid_plural)


def differences(template, catalog):
    """Return (missing, stale): template entries absent from the catalog and
    active catalog entries no longer in the template."""
    expected = {key(entry) for entry in template if not entry.obsolete}
    present = {key(entry) for entry in catalog if not entry.obsolete}
    return sorted(expected - present, key=str), sorted(present - expected, key=str)


def main(directory="translate"):
    template = polib.pofile(str(Path(directory) / "kopypast.pot"))
    failed = False
    for path in sorted(Path(directory).glob("*.po")):
        missing, stale = differences(template, polib.pofile(str(path)))
        for entry in missing:
            print(f"{path}: missing template string {entry[1]!r}", file=sys.stderr)
        for entry in stale:
            print(f"{path}: string no longer in the template {entry[1]!r}", file=sys.stderr)
        failed = failed or bool(missing or stale)
    if failed:
        print("Run translate/update-pot.sh to merge the template into the catalogs.", file=sys.stderr)
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
