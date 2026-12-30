#!/usr/bin/env bash
# Render a page, move its cells, and check that only new cells compile and that the cache keeps the files in use.
# shellcheck disable=SC2016 # The backticks in the fixture are Quarto syntax, written literally.
set -euo pipefail

cd "$(dirname "$0")"
rsync -a --delete ../_extensions/ _extensions/

fail=0
report() {
	echo "FAIL: $*" >&2
	fail=1
}

stem="_cache"
cache=".quarto/typst-render/${stem}"
assets="assets/typst-render/${stem}"
rm -rf "${cache}" "${assets}" "${stem}.html" "${stem}_files"

# A wrapper that records each compilation, then runs the Typst of Quarto.
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
cat >"${work}/typst" <<'WRAPPER'
#!/usr/bin/env bash
if [ "$1" = compile ]; then
	echo compile >>"$(dirname "$0")/compiles"
fi
exec env -u QUARTO_TYPST quarto typst "$@"
WRAPPER
chmod +x "${work}/typst"

cell() {
	printf '```{typst}\n%s\n```\n\n' "$1"
}

inline() {
	printf 'Inline `{typst} %s`.\n\n' "$1"
}

page() {
	printf -- '---\nengine: markdown\nformat: html\nfilters:\n  - typst-render\nextensions:\n  typst-render:\n    cache-refresh: true\n---\n\n'
	printf '%b' "$@"
}

# Render the page from the given cells and check the number of compilations.
# Arguments: step name, expected compilations, cells.
render() {
	local step="$1" expected="$2" count=0
	shift 2
	page "$@" >"${stem}.qmd"
	rm -f "${work}/compiles"
	if ! QUARTO_TYPST="${work}/typst" quarto render "${stem}.qmd" >"${stem}.log" 2>&1; then
		report "${step}: the render failed."
		return
	fi
	if [ -f "${work}/compiles" ]; then
		count="$(wc -l <"${work}/compiles" | tr -d ' ')"
	fi
	if [ "${count}" -ne "${expected}" ]; then
		report "${step}: ${count} compilations, expected ${expected}."
	fi
}

first="$(cell '#rect[First]')\n\n"
twin="$(cell '#rect[Twin]')\n\n"
pages="$(cell '//| pages: all\nFirst page #pagebreak() Second page')\n\n"
word="$(inline '[word]')\n\n"

render "first render" 4 "${first}" "${twin}" "${twin}" "${pages}" "${word}"

# A file with the former name, which held the position of the cell.
touch "${cache}/typst-block-9-deadbeef.svg"

render "new block at the top" 1 "$(cell '#rect[New]')\n\n" "${first}" "${twin}" "${twin}" "${pages}" "${word}"
render "new inline at the top" 1 "$(inline '[other]')\n\n" "$(cell '#rect[New]')\n\n" "${first}" "${twin}" "${twin}" "${pages}" "${word}"
render "cells in another order" 0 "${word}" "${pages}" "${twin}" "${first}" "${twin}" "$(cell '#rect[New]')\n\n" "$(inline '[other]')\n\n"

if [ -e "${cache}/typst-block-9-deadbeef.svg" ]; then
	report "cache-refresh kept a file with the former name."
fi
# Three images for one-page blocks, two for the pages of the paged cell, and two for inline cells.
files="$(find "${cache}" -name 'typst-*.svg' | wc -l | tr -d ' ')"
if [ "${files}" -ne 7 ]; then
	report "the cache holds ${files} images, expected 7."
fi
# The published images keep the position of their cell, and both twins have one.
for name in typst-block-11 typst-block-12 typst-block-2 typst-block-3 typst-block-4 typst-block-5 typst-inline-1 typst-inline-2; do
	if [ ! -f "${assets}/${name}.svg" ]; then
		report "${assets}/${name}.svg was not written."
	elif ! grep -qF "${assets}/${name}.svg" "${stem}.html"; then
		report "the page does not show ${name}.svg."
	fi
done

if [ "${fail}" -eq 0 ]; then
	echo "OK: a cell that moves keeps its cached image."
fi
exit "${fail}"
