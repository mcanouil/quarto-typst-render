#!/usr/bin/env bash
# Render the preamble fixtures and check that a front matter preamble reaches Typst unchanged.
set -euo pipefail

cd "$(dirname "$0")"
rsync -a --delete ../_extensions/ _extensions/

fail=0
report() {
	echo "FAIL: $*" >&2
	fail=1
}

rejected="'preamble' was read as Markdown"

# Render one fixture to HTML from a clean state; the log keeps stderr.
render() {
	local stem="$1"
	rm -rf "${stem}.html" "${stem}_files" "${stem}.log" ".quarto/typst-render/${stem}" "assets/typst-render/${stem}"
	quarto render "${stem}.qmd" --to html >"${stem}.log" 2>&1
}

# The block compiled in this run and no compilation failed.
expect_block() {
	local stem="$1"
	if ! grep -q "assets/typst-render/${stem}/typst-block-1" "${stem}.html"; then
		report "${stem}: the page has no compiled block."
	fi
	if grep -q 'Compilation failed' "${stem}.log"; then
		report "${stem}: a block failed to compile."
	fi
}

for stem in _preamble-backticks _preamble-blank _preamble-plain; do
	if ! render "${stem}"; then
		report "${stem}: the render failed."
		continue
	fi
	expect_block "${stem}"
	if grep -qF "${rejected}" "${stem}.log"; then
		report "${stem}: a verbatim preamble was rejected."
	fi
done

for stem in _preamble-markdown _preamble-smart _preamble-quote; do
	render "${stem}" || true
	if ! grep -qF "${rejected}" "${stem}.log"; then
		report "${stem}: a preamble changed by Markdown was not reported."
	fi
done

if ! render _preamble-mixed; then
	report "_preamble-mixed: the render failed."
else
	expect_block _preamble-mixed
	if ! grep -qF "'preamble' (item 1) was read as Markdown" _preamble-mixed.log; then
		report "_preamble-mixed: the rejected item was not reported by position."
	fi
fi

if [ "${fail}" -eq 0 ]; then
	echo "OK: the front matter preamble reaches Typst unchanged."
fi
exit "${fail}"
