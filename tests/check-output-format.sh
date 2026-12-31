#!/usr/bin/env bash
# Render the output-filename fixtures and check that the written files match their extensions.
set -euo pipefail

cd "$(dirname "$0")"
rsync -a --delete ../_extensions/ _extensions/

fail=0
report() {
	echo "FAIL: $*" >&2
	fail=1
}

assets="assets/typst-render"

# Render one fixture from a clean state; the log keeps stderr.
render() {
	local stem="$1" to="$2"
	rm -rf "${stem}".{html,typ,pdf,log} "${stem}_files" ".quarto/typst-render/${stem}" "${assets}"/filename-*
	quarto render "${stem}.qmd" --to "${to}" >"${stem}.log" 2>&1
}

# The file exists and starts with the magic bytes of its format.
expect_magic() {
	local file="$1" pattern="$2"
	if [ ! -f "${file}" ]; then
		report "${file} was not written."
	elif ! LC_ALL=C grep -aqE "${pattern}" < <(head -c 64 "${file}"); then
		report "${file} does not hold the format of its extension."
	fi
}

if ! render _filename-infer typst; then
	report "_filename-infer: the render failed."
fi
expect_magic "${assets}/filename-infer.svg" '^(<\?xml|<svg)'
expect_magic "${assets}/filename-infer.pdf" '^%PDF'
expect_magic "${assets}/filename-infer-html.svg" '^(<\?xml|<svg)'
expect_magic "${assets}/filename-infer-upper.SVG" '^(<\?xml|<svg)'
if grep -qE '(Compilation failed|Compiled .*not found|Could not |output-filename "[^"]*" )' _filename-infer.log; then
	report "_filename-infer: a block reported an error."
fi
if grep -qF 'does not match output format' _filename-infer.log; then
	report "_filename-infer: an extension that matches its format was reported as a mismatch."
fi

if ! render _filename-html html; then
	report "_filename-html: the render failed."
fi
if ! grep -q 'class="typst-html' _filename-html.html; then
	report "_filename-html: the global html format did not give native HTML."
fi
if [ -e "${assets}/filename-html.svg" ]; then
	report "${assets}/filename-html.svg was written for a native HTML block."
fi
if grep -qE '(Compilation failed|Compiled .*not found|Could not |output-filename "[^"]*" )' _filename-html.log; then
	report "_filename-html: a block reported an error."
fi

render _filename-conflict html || true
if grep -qF 'Falling back to PNG' _filename-conflict.log; then
	report "_filename-conflict: a fallback was logged for a block that is not rendered."
fi
if ! grep -qF 'output-filename "filename-conflict.svg" has the extension ".svg", but "format" is "png".' _filename-conflict.log; then
	report "_filename-conflict: the conflict between format and output-filename was not reported."
fi
if ! grep -qF 'output-filename "filename-conflict.pdf" asks for "pdf", which this output does not support.' _filename-conflict.log; then
	report "_filename-conflict: the unsupported output-filename extension was not reported."
fi
for file in "${assets}/filename-conflict.svg" "${assets}/filename-conflict.pdf"; do
	if [ -e "${file}" ]; then
		report "${file} was written with the wrong format."
	fi
done

if [ "${fail}" -eq 0 ]; then
	echo "OK: output-filename and format agree."
fi
exit "${fail}"
