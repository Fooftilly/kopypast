# Translating

## New translations

To create a new translation for Kopypast:

1. Use a [PO file](https://www.gnu.org/software/gettext/manual/html_node/PO-Files.html) editor of your choice.
2. Create a new translation based on the [`kopypast.pot`](kopypast.pot) file.
3. Select the target language for the new translation.
4. Translate all strings in the editor.
5. Save the file as `<language_code>.po` in the `translate` directory.
6. Add the `Description[xx]` to [`metadata.json`](../package/metadata.json) following current format.

## Updating translations

When strings change in the source code:

1. Run the [update script](update-pot.sh):
   ```
   ./translate/update-pot.sh
   ```
   It extracts the strings into `kopypast.pot`, merges the template into every `.po` file and compiles them to `.mo`. New strings are added empty, and strings no longer used are kept as obsolete (`#~`) entries. It does no fuzzy matching, so no guessed translations appear. CI fails when a catalog was not merged with the current template.
2. Open your `.po` file in your editor, translate the empty strings and review existing translations. Keep Qt placeholders such as `%1` and the plural forms.
3. Save the file and run the script again to compile it.

[`STATUS.md`](STATUS.md) lists what each language still needs. Regenerate it with `python3 translate/status.py > translate/STATUS.md`. Untranslated and fuzzy strings show in English. Machine translations are not accepted unless a speaker of the language has reviewed them.

## Submitting changes

After creating a new translation or updating an existing one:

1. Ensure all changes are saved.
2. Create a new branch in your fork of the repository.
3. Commit the following files:
   - your `.po` file in the `translate` directory;
   - updated `metadata.json` (for new translations);
   - directory with `<lang>` name from `package/contents/locale/`.
4. Push the changes to your fork on GitHub.
5. Create a pull request to the Kopypast repository.

> *Please don't include any other language files and the `.pot` template that were modified after running `update-pot.sh` in the pull request.*

Thank you for translating this project!

---

### Technical notes

1. Translations are stored in the `translate/*.po` files.
2. Compiled `.mo` files are generated in `package/contents/locale/<lang>/LC_MESSAGES/`.
3. The package namespace is `io.github.fooftilly.kopypast`.
