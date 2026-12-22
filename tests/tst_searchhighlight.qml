/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtTest
import "../package/contents/ui" as Local

TestCase {
    name: "SearchHighlighter"
    Local.SearchHighlighter { id: highlighter }

    function test_noMatch() {
        const source = "<img src='https://example.invalid/x'> & literal"
        compare(highlighter.highlight(source, ""), {text: source, highlighted: false})
        compare(highlighter.highlight(source, "  \t "), {text: source, highlighted: false})
        compare(highlighter.highlight(source, "not present"), {text: source, highlighted: false})
    }

    function test_literalEscaping() {
        const source = "<b>Review</b> & <img src='https://example.invalid/x'>"
        compare(highlighter.highlight(source, "review"), {
            text: "&lt;b&gt;<b>Review</b>&lt;/b&gt; &amp; &lt;img src='https://example.invalid/x'&gt;",
            highlighted: true
        })
        compare(highlighter.highlight("<b> & .* $1", "<b> & .* $1"), {
            text: "<b>&lt;b&gt;</b> <b>&amp;</b> <b>.*</b> <b>$1</b>", highlighted: true
        })
    }

    function test_multipleAndUnicode() {
        compare(highlighter.highlight("Review git review", "git REV"), {
            text: "<b>Rev</b>iew <b>git</b> <b>rev</b>iew", highlighted: true
        })
        compare(highlighter.highlight("Čaša C\u030cAS\u030cA", "čAŠa"), {
            text: "<b>Čaša</b> <b>ČAŠA</b>", highlighted: true
        })
        compare(highlighter.highlight("Čaša C\u030cAS\u030cA", "casa"), {
            text: "<b>Čaša</b> <b>ČAŠA</b>", highlighted: true
        })
        compare(highlighter.highlight("Đorđe Perović & Łódź", "perovic lodz dorde"), {
            text: "<b>Đorđe</b> <b>Perović</b> &amp; <b>Łódź</b>", highlighted: true
        })
        compare(highlighter.highlight("crème", "creme"), {
            text: "<b>crème</b>", highlighted: true
        })
        compare(highlighter.highlight("ΟΔΟΣ δρόμος", "οδος δρομοσ"), {
            text: "<b>ΟΔΟΣ</b> <b>δρόμος</b>", highlighted: true
        })
        compare(highlighter.highlight("a = b ≠ c", "≠"), {
            text: "a = b <b>≠</b> c", highlighted: true
        })
        compare(highlighter.highlight("a = b ≠ c", "="), {
            text: "a <b>=</b> b ≠ c", highlighted: true
        })
        compare(highlighter.highlight("x ∈ S ∉ T ≤ ≰", "∉ ≰"), {
            text: "x ∈ S <b>∉</b> T ≤ <b>≰</b>", highlighted: true
        })
        compare(highlighter.highlight("0.3 0.3\u0305", "0.3\u0305"), {
            text: "0.3 <b>0.3\u0305</b>", highlighted: true
        })
        compare(highlighter.highlight("1 1\u20e3", "1\u20e3"), {
            text: "1 <b>1\u20e3</b>", highlighted: true
        })
        compare(highlighter.highlight("review", "rev review"), {
            text: "<b>review</b>", highlighted: true
        })
    }

    // The bold tags never fall inside one user-perceived character.
    function test_clustersStayWhole_data() {
        return [
            {tag: "keycap", source: "1\ufe0f\u20e3 x", query: "1", text: "<b>1\ufe0f\u20e3</b> x"},
            {tag: "text style", source: "\u2764\ufe0f x", query: "\u2764", text: "<b>\u2764\ufe0f</b> x"},
            {tag: "ZWJ emoji", source: "👩\u200d💻 dev", query: "👩", text: "<b>👩\u200d💻</b> dev"},
            {tag: "ZWJ emoji by its end", source: "👩\u200d💻 dev", query: "💻", text: "<b>👩\u200d💻</b> dev"},
            {tag: "ZWJ symbol", source: "🏃\u200d♀\ufe0f run", query: "🏃", text: "<b>🏃\u200d♀\ufe0f</b> run"},
            {tag: "skin tone", source: "👍🏽 ok", query: "👍", text: "<b>👍🏽</b> ok"},
            {tag: "Thai", source: "สวัสดี", query: "สว", text: "<b>สวั</b>สดี"},
            {tag: "Thai AM", source: "น้ำ", query: "น", text: "<b>น้ำ</b>"},
            {tag: "Hindi vowel sign", source: "किताब", query: "क", text: "<b>कि</b>ताब"},
            {tag: "Hindi conjunct", source: "नमस्ते जी", query: "नमस", text: "<b>नमस्ते</b> जी"},
            {tag: "Tamil", source: "தமிழ்", query: "தம", text: "<b>தமி</b>ழ்"},
            {tag: "Persian ZWNJ", source: "می\u200cخواهم", query: "می", text: "<b>می\u200c</b>خواهم"},
            {tag: "joiner before a letter", source: "a\u200db", query: "a", text: "<b>a\u200d</b>b"},
            {tag: "neighbours", source: "👩💻 ab", query: "👩 a", text: "<b>👩</b>💻 <b>a</b>b"},
            {tag: "smart quote", source: "a“b", query: "a", text: "<b>a</b>“b"}
        ]
    }

    function test_clustersStayWhole(data) {
        compare(highlighter.highlight(data.source, data.query), {text: data.text, highlighted: true})
    }

    function test_regexMetacharacters() {
        const source = "a[b] {x} \\ ? (x) | ^"
        const result = highlighter.highlight(source, "[b] {x} \\ ? (x) | ^")
        compare(result.highlighted, true)
        compare(result.text, "a<b>[b]</b> <b>{x}</b> <b>\\</b> <b>?</b> <b>(x)</b> <b>|</b> <b>^</b>")
    }

    function test_limitOnlyAffectsDisplay() {
        const longText = "x".repeat(600) + " review"
        // Without a limit nothing changes.
        compare(highlighter.highlight(longText, "review").text, "x".repeat(600) + " <b>review</b>")
        // A match past the visible start is not shown, so nothing is styled.
        compare(highlighter.highlight(longText, "review", 512), {text: "x".repeat(512) + "\u2026", highlighted: false})
        compare(highlighter.highlight(longText, "", 512), {text: "x".repeat(512) + "\u2026", highlighted: false})
        compare(highlighter.highlight("review " + longText, "review", 512), {
            text: "<b>review</b> " + "x".repeat(505) + "\u2026", highlighted: true
        })
        // Short text is untouched and gets no ellipsis.
        compare(highlighter.highlight("<b>review</b>", "review", 512), {
            text: "&lt;b&gt;<b>review</b>&lt;/b&gt;", highlighted: true
        })
        compare(highlighter.highlight("plain", "zzz", 512), {text: "plain", highlighted: false})
    }

    function test_limitKeepsCharactersWhole() {
        // The limit counts characters with width. Never split a surrogate
        // pair or a letter from its accents.
        const emoji = "a".repeat(511) + "😀b"
        compare(highlighter.clip(emoji, 512), "a".repeat(511) + "😀")
        compare(highlighter.clip(emoji, 511), "a".repeat(511))
        const accented = "a".repeat(511) + "c\u030c\u0301d"
        compare(highlighter.clip(accented, 511), "a".repeat(511))
        compare(highlighter.clip(accented, 512), "a".repeat(511) + "c\u030c\u0301")
        compare(highlighter.clip(accented, 513), accented)
        compare(highlighter.clip("abc", 0), "abc")
        compare(highlighter.displayLimit(100), 512)
        compare(highlighter.displayLimit(1000.5), 1001)
        compare(highlighter.displayLimit(-1), 512)
    }

    function test_zeroWidthCharactersDoNotCount() {
        // Text after a longText run of zero-width characters can still be seen.
        for (const filler of ["\u200b", "\u200d", "\ufe0f", "\u0301", "\u2060", "\n", "\udb40\udc20"]) {
            const text = filler.repeat(600) + "review"
            compare(highlighter.clip(text, 512), text)
            const result = highlighter.highlight(text, "review", 512)
            compare(result.highlighted, true)
            verify(result.text.endsWith("<b>review</b>"))
        }
        // Visible characters around them still count towards the limit.
        const mixed = ("a\u200b").repeat(600)
        compare(highlighter.clip(mixed, 512), ("a\u200b").repeat(512))
        // Emoji with a variation selector stays whole.
        const emoji = "x".repeat(511) + "\u2764\ufe0f" + "y"
        compare(highlighter.clip(emoji, 512), "x".repeat(511) + "\u2764\ufe0f")
    }

    function test_cutThatWouldNotFillTheLabelIsDropped() {
        // Hebrew and Arabic points are not in zeroWidth() and count as
        // visible, yet take no space. A measured cut that is narrower than
        // the label keeps the whole text.
        const pixels = function(text) { return text.replace(/[^\x20-\x7e]/g, "").length * 7 }
        const fills = function(text) { return pixels(text) >= 420 }
        for (const mark of ["\u05b0", "\u0652"]) {
            const text = "a" + mark.repeat(600) + "review"
            verify(highlighter.clip(text, 512).length < text.length)
            const result = highlighter.highlight(text, "review", 512, fills)
            compare(result.highlighted, true)
            verify(result.text.endsWith("<b>review</b>"))
            compare(highlighter.highlight(text, "", 512, fills), { text: text, highlighted: false })
            // Without a measurement the count alone decides.
            compare(highlighter.highlight(text, "review", 512).highlighted, false)
        }
        // Ordinary longText text still fills the label and stays cut.
        const longText = "word ".repeat(2000)
        const cut = highlighter.highlight(longText, "word", 512, fills)
        verify(cut.text.endsWith("\u2026"))
        // 512 characters plus the bold tags, far from all 10,000.
        verify(cut.text.length < 2000)
    }

    function test_ellipsisFollowsTheComposedText() {
        // Decomposed Hangul composes to half as many characters, so the
        // shown text is not cut and gets no ellipsis.
        const text = "\u1100\u1161".repeat(300) + " review"
        verify(highlighter.clip(text, 512).length < text.length)
        const result = highlighter.highlight(text, "review", 512)
        compare(result.highlighted, true)
        verify(result.text.endsWith("<b>review</b>"))
    }

    function test_limitedMatchAcrossTheCut() {
        // A word cut at the limit lies past the elision and is not styled.
        const text = "a".repeat(508) + " review"
        compare(highlighter.highlight(text, "review", 512), {
            text: "a".repeat(508) + " rev\u2026", highlighted: false
        })
        compare(highlighter.highlight(text, "aaa", 512).highlighted, true)
    }
}
