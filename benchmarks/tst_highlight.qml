/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtQuick.Controls
import QtTest
import "../package/contents/ui" as Local

// Search latency split into model filtering, highlight processing of the
// visible rows, delegate/text layout and the next rendered frame. The list
// mirrors the popup labels (single elided line, styled text when a match is
// highlighted) without Kirigami, so it runs with plain Qt.
Item {
    id: scene
    width: 420
    height: 600

    property string query: ""
    property var records: []
    // false measures the earlier full-text highlighting for comparison.
    property bool limited: true

    Local.SnippetModel { id: store }
    Local.SearchHighlighter { id: highlighter }

    // The same measured fallback as SnippetRow: a cut that would not fill
    // the row is dropped and the whole text is shown.
    Label { id: titleFont; visible: false }
    Label { id: previewFont; visible: false; font.pointSize: 8 }
    FontMetrics { id: titleMetrics; font: titleFont.font }
    FontMetrics { id: previewMetrics; font: previewFont.font }
    function fills(metrics) {
        return function(shown) { return metrics.advanceWidth(shown) >= list.width }
    }
    function display(text, metrics) {
        return scene.limited
            ? highlighter.highlight(text, scene.query, highlighter.displayLimit(list.width), fills(metrics))
            : highlighter.highlight(text, scene.query)
    }

    ListView {
        id: list
        anchors.fill: parent
        model: scene.records
        delegate: Column {
            width: ListView.view.width
            Label {
                width: parent.width
                readonly property var displayText: scene.display(modelData.title, titleMetrics)
                text: displayText.text
                textFormat: displayText.highlighted ? Text.StyledText : Text.PlainText
                elide: Text.ElideRight
                maximumLineCount: 1
            }
            Label {
                width: parent.width
                readonly property var displayText: scene.display(modelData.text, previewMetrics)
                text: displayText.text
                textFormat: displayText.highlighted ? Text.StyledText : Text.PlainText
                elide: Text.ElideRight
                maximumLineCount: 1
                font.pointSize: 8
            }
        }
    }

    TestCase {
        name: "HighlightBenchmark"
        when: windowShown

        function summarize(samples) {
            samples.sort(function(a, b) { return a - b })
            return {
                median_ms: samples[Math.floor(samples.length / 2)],
                p95_ms: samples[Math.ceil(samples.length * 0.95) - 1],
                samples: samples.length
            }
        }

        function fixture(kind) {
            const records = []
            const line = "Inspect the configuration and review the results: čćž Łódź 日本語 😀 é\n"
            for (let i = 0; i < 100; i++) {
                records.push({
                    id: "r" + i,
                    title: "Snippet " + i + " review",
                    text: kind === "long"
                        // About 9,000 UTF-16 units of multiline Unicode per
                        // record, near the supported library size.
                        ? line.repeat(125) + "Identifier " + i
                        : "Inspect the pull request " + i + " before merge. čćž"
                })
            }
            return records
        }

        function visibleRows() {
            const rows = []
            for (let i = 0; i < list.count; i++) {
                const item = list.itemAtIndex(i)
                if (item)
                    rows.push(item)
            }
            return rows
        }

        // Force delegate creation and text layout without waiting for a frame.
        function layout() {
            list.forceLayout()
            let width = 0
            const rows = visibleRows()
            for (let i = 0; i < rows.length; i++)
                width += rows[i].children[0].paintedWidth + rows[i].children[1].paintedWidth
            return rows.length
        }

        function test_highlight_data() {
            const result = []
            for (const limited of [true, false])
            for (const kind of ["short", "long"]) {
                for (const q of [
                        {name: "word", query: "inspect", fuzzy: false},
                        {name: "dense", query: "e", fuzzy: false},
                        {name: "fuzzy-only", query: "inspcet", fuzzy: true},
                        {name: "none", query: "zzzz", fuzzy: false}])
                    result.push({tag: kind + "-" + q.name + (limited ? "" : "-full"),
                        kind: kind, query: q.query, fuzzy: q.fuzzy, limited: limited})
            }
            return result
        }

        function test_highlight(data) {
            const records = fixture(data.kind)
            store.loadFromConfig(JSON.stringify(records))
            verify(store.configurationValid)
            scene.query = ""
            scene.records = store.getSortedSnippets(0)
            scene.limited = data.limited
            layout()

            const result = {fixture: data.tag, records: records.length,
                text_units: records[0].text.length, query: data.query, fuzzy: data.fuzzy, limited: data.limited}
            const filter = []
            const cold = []
            const highlight = []
            const update = []
            const frame = []
            let shown = 0
            for (let i = 0; i < 7; i++) {
                // Cold: first keystroke after loading folds every record.
                store.clearSearchCache()
                let start = Date.now()
                store.getFilteredSnippets(0, data.query, data.fuzzy)
                cold.push(Date.now() - start)

                start = Date.now()
                const found = store.getFilteredSnippets(0, data.query, data.fuzzy)
                filter.push(Date.now() - start)

                // Highlight work alone for the rows the list shows.
                const visible = found.slice(0, Math.max(1, visibleRows().length))
                const limit = data.limited ? highlighter.displayLimit(list.width) : undefined
                const titleFills = data.limited ? scene.fills(titleMetrics) : undefined
                const previewFills = data.limited ? scene.fills(previewMetrics) : undefined
                start = Date.now()
                for (let j = 0; j < visible.length; j++) {
                    highlighter.highlight(visible[j].title, data.query, limit, titleFills)
                    highlighter.highlight(visible[j].text, data.query, limit, previewFills)
                }
                highlight.push(Date.now() - start)

                // Delegate rebinding, highlight and text layout.
                start = Date.now()
                scene.records = found
                scene.query = data.query
                shown = layout()
                update.push(Date.now() - start)

                // Render the updated list once, synchronously.
                start = Date.now()
                grabImage(list)
                frame.push(Date.now() - start)

                scene.query = ""
                scene.records = store.getSortedSnippets(0)
                layout()
            }
            result.matches = store.getFilteredSnippets(0, data.query, data.fuzzy).length
            result.visible_rows = shown
            result.cold_filter = summarize(cold)
            result.warm_filter = summarize(filter)
            result.highlight_visible = summarize(highlight)
            result.delegate_update = summarize(update)
            result.render = summarize(frame)
            console.log("KOPYPAST_HIGHLIGHT " + JSON.stringify(result))
        }
    }
}
