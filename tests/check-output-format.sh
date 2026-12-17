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

render _filename-conflict html || true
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
