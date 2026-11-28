# Benchmarks

Both files run with `qmltestrunner -input benchmarks` (offscreen platform, software Qt Quick backend) in the *Snippet scale benchmark* workflow, which posts the results to the job summary. They have no pass/fail thresholds; shared runners are too noisy for that.

## `tst_scale.qml`

Snippet model load, search (cold and warm fold cache), sorting, usage bookkeeping and serialization for 100, 1,000 and 10,000 short records and 100 long records. One `KOPYPAST_BENCHMARK` JSON line per fixture.

## `tst_highlight.qml`

Per-keystroke popup cost, split into:

- `cold_filter` / `warm_filter`: `SnippetModel.getFilteredSnippets()` without and with the fold cache,
- `highlight_visible`: `SearchHighlighter.highlight()` for the title and body of the rows the list instantiates (visible rows plus the ListView cache buffer),
- `delegate_update`: assigning the results and query, delegate rebinding and text layout, forced synchronously,
- `render`: one synchronous render of the list (`grabImage`).

Fixtures are 100 records (the default snippet limit): short ones (about 55 characters) and long multiline Unicode ones (about 9,000 UTF-16 units each, accents, CJK, emoji and combining marks). Queries are a common word, a dense single letter, a typo that only fuzzy search finds, and no match. The list mirrors the popup labels (one elided line, styled text only when something is highlighted) without Kirigami, so it runs with plain Qt. Limited rows use the same path as `SnippetRow`: the display limit plus the `FontMetrics` check that shows the whole text when the cut would not fill the row, in both the delegates and the isolated highlight loop. Rows tagged `-full` turn off the display limit, so they show the cost of highlighting whole texts on the same machine. One `KOPYPAST_HIGHLIGHT` JSON line per fixture and query, with median and p95 milliseconds.
