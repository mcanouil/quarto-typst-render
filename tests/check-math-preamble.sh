#!/usr/bin/env bash
# Render the maths fixtures and check that `math-preamble` reaches every equation.
# shellcheck disable=SC2016 # The `$` in the patterns is Typst maths, matched literally.
set -euo pipefail

cd "$(dirname "$0")"
rsync -a --delete ../_extensions/ _extensions/

fail=0
report() {
	echo "FAIL: $*" >&2
	fail=1
}

# Render one fixture from a clean state; the log keeps stderr.
# Arguments: path without extension, output format.
render() {
	local path="$1" format="$2"
	local stem="${path##*/}"
	rm -rf "${path}.html" "${path}.typ" "${path}.pdf" "${path}_files" "${path}.${format}.log" ".quarto/typst-render/${stem}"
	if ! quarto render "${path}.qmd" --to "${format}" -M keep-typ:true >"${path}.${format}.log" 2>&1; then
		report "${path}: the ${format} render failed."
		return 1
	fi
}

# Report when a fixed string is found in a file.
# Arguments: string, file, message.
absent() {
	if grep -qF -- "$1" "$2"; then
		report "$3"
	fi
}

if render _math-preamble html; then
	grep -q '<math' _math-preamble.html || report "_math-preamble: the page has no MathML."
	absent 'class="math inline"' _math-preamble.html "_math-preamble: an equation fell back to Quarto's renderer."
	absent 'unknown variable' _math-preamble.html.log "_math-preamble: an equation uses a name the preamble does not define."
fi

if render _math-preamble typst; then
	grep -q '#\[#import "@preview/physica:0.9.8": \*' _math-preamble.typ || report "_math-preamble: the Typst equations have no preamble."
	grep -qF '#math.equation(block: true' _math-preamble.typ || report "_math-preamble: the display equation is not numbered."
	grep -qF '$conj(w)$] ])<eq-c>' _math-preamble.typ || report "_math-preamble: the labelled equation lost its label."
	[ -f _math-preamble.pdf ] || report "_math-preamble: no PDF."
fi

if render _math-block-preamble typst; then
	grep -qF 'Inline $x^2$ here.' _math-block-preamble.typ || report "_math-block-preamble: the inline equation changed."
	absent 'Inline #[' _math-block-preamble.typ "_math-block-preamble: an equation is scoped without a math-preamble."
	[ -f _math-block-preamble.pdf ] || report "_math-block-preamble: no PDF."
fi

if render _math-blank typst; then
	grep -qF 'Inline #[#let k = 1' _math-blank.typ || report "_math-blank: the preamble does not start right after the scope opens."
	grep -qx '#let j = 2' <<<"$(grep -A1 -F 'Inline #[#let k = 1' _math-blank.typ)" || report "_math-blank: a blank line in the preamble was kept, so it splits the paragraph."
fi

if render _math-empty typst; then
	absent 'Inline #[' _math-empty.typ "_math-empty: an empty math-preamble still scopes the equation."
fi

if render sub/_math-import html; then
	grep -q '<math' sub/_math-import.html || report "sub/_math-import: the page has no MathML."
	absent 'unknown variable' sub/_math-import.html.log "sub/_math-import: an equation uses a name the preamble does not define."
	absent 'file not found' sub/_math-import.html.log "sub/_math-import: an import resolved outside the document directory."
fi

# A second render, with the cache kept, sees a change in an imported file.
lib_source="$(cat sub/lib.typ)"
restore_lib() {
	printf '%s\n' "${lib_source}" >sub/lib.typ
}
trap restore_lib EXIT
printf '#let dbl(x) = $5 x$\n' >sub/lib.typ
if quarto render sub/_math-import.qmd --to html >sub/_math-import.edited.log 2>&1; then
	grep -q '<mn>5</mn>' sub/_math-import.html || report "sub/_math-import: an equation kept the old content of an imported file."
else
	report "sub/_math-import: the HTML render after the edit failed."
fi
restore_lib

if render sub/_math-import typst; then
	grep -qF 'Before #[#import "lib.typ": dbl' sub/_math-import.typ || report "sub/_math-import: the Typst equation has no preamble."
	if ! awk '/Before #\[/ { open = 1 } open && /^$/ { blank = 1 } /\$dbl\(y\)\$\] after\./ { open = 0 } END { exit blank }' sub/_math-import.typ; then
		report "sub/_math-import: a blank line breaks the paragraph around the equation."
	fi
	grep -qF '$dbl(y)$] after.' sub/_math-import.typ || report "sub/_math-import: the equation is not closed inside the paragraph."
fi

if render _math-bad html; then
	failures="$(grep -c '\[typst-render\].*broken(1)' _math-bad.html.log || true)"
	if [ "${failures}" -ne 1 ]; then
		report "_math-bad: expected one warning for the failing equation, found ${failures}."
	fi
	grep -qF 'Compilation failed for equation: $ a = broken(2) \\ b = broken(3) $' _math-bad.html.log || report "_math-bad: the warning does not show the whole multi-line equation."
	grep -qF 'the math-preamble is put before every equation' _math-bad.html.log || report "_math-bad: the warning does not mention the math-preamble."
fi

# Word output leaves equations to Quarto, so the preamble is never read.
rm -f _math-docx.docx
if quarto render _math-docx.qmd --to docx >_math-docx.docx.log 2>&1; then
	absent 'Could not read preamble file' _math-docx.docx.log "_math-docx: the math-preamble was read for an output that ignores it."
else
	report "_math-docx: the docx render failed."
fi

if [ "${fail}" -eq 0 ]; then
	echo "OK: math-preamble reaches every equation."
fi
exit "${fail}"
