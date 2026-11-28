"""Tests for the template/catalog synchronization check."""
from contextlib import redirect_stderr
import io
from pathlib import Path
import tempfile
import unittest

import polib

import check_catalog_sync


def catalog(*entries):
    result = polib.POFile()
    for entry in entries:
        result.append(entry)
    return result


class CatalogSync(unittest.TestCase):
    def run_main(self, template, translation):
        with tempfile.TemporaryDirectory() as directory:
            template.save(str(Path(directory) / "kopypast.pot"))
            translation.save(str(Path(directory) / "xx.po"))
            errors = io.StringIO()
            with redirect_stderr(errors):
                result = check_catalog_sync.main(directory)
            return result, errors.getvalue()

    def test_in_sync_with_untranslated_and_obsolete(self):
        template = catalog(polib.POEntry(msgid="New"), polib.POEntry(msgid="Old"))
        translation = catalog(
            polib.POEntry(msgid="New", msgstr=""),
            polib.POEntry(msgid="Old", msgstr="Alt"),
            polib.POEntry(msgid="Removed", msgstr="Weg", obsolete=True),
        )
        self.assertEqual(self.run_main(template, translation), (0, ""))

    def test_missing_string(self):
        result, errors = self.run_main(
            catalog(polib.POEntry(msgid="New"), polib.POEntry(msgid="Old")),
            catalog(polib.POEntry(msgid="Old", msgstr="Alt")))
        self.assertEqual(result, 1)
        self.assertIn("missing template string 'New'", errors)
        self.assertIn("update-pot.sh", errors)

    def test_stale_string_and_context(self):
        result, errors = self.run_main(
            catalog(polib.POEntry(msgid="Open", msgctxt="verb")),
            catalog(polib.POEntry(msgid="Open", msgstr="Öffnen"),
                    polib.POEntry(msgid="Gone", msgstr="Weg")))
        self.assertEqual(result, 1)
        self.assertIn("no longer in the template 'Gone'", errors)
        self.assertIn("missing template string 'Open'", errors)

    def test_plural_must_match(self):
        result, _ = self.run_main(
            catalog(polib.POEntry(msgid="%1 item", msgid_plural="%1 items")),
            catalog(polib.POEntry(msgid="%1 item", msgstr="%1")))
        self.assertEqual(result, 1)


if __name__ == "__main__":
    unittest.main()
