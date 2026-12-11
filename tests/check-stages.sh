#!/usr/bin/env bash
# Render the stage fixtures and check that a `pre-ast` pin matches the default stage.
set -euo pipefail

cd "$(dirname "$0")"
rsync -a --delete ../_extensions/ _extensions/

fail=0
report() {
	echo "FAIL: $*" >&2
	fail=1
}

block_names() {
	grep -o 'typst-block-[0-9]*' "$1" | sort -u | tr '\n' ' '
}

for stage in default pre-ast; do
	for format in html typst latex rst; do
		quarto render "_stage-${stage}.qmd" --to "${format}" -M keep-typ:true >/dev/null 2>&1
	done
	if grep -q '\\caption{\\#set' "_stage-${stage}.tex"; then
		report "${stage}: LaTeX shows the Typst source as a caption."
	fi
	if ! grep -q 'alt={\\#set page' "_stage-${stage}.tex"; then
		report "${stage}: LaTeX page images have no alt text."
	fi
	if ! grep -q '^\.\. |#set page' "_stage-${stage}.rst"; then
		report "${stage}: reStructuredText images have no alt text."
	fi
done

for fixture in default name-pin; do
	quarto render "_alt-${fixture}.qmd" --to jats >/dev/null 2>&1
done
if ! grep -q '<alt-text>#set page' _alt-default.xml; then
	report "default: JATS images have no alt text."
fi
quarto render _alt-default.qmd --to textile >/dev/null 2>&1
if ! grep -q '(#set page' _alt-default.txt; then
	report "default: Textile images have no alt text."
fi
if grep -q '#set page' <<<"$(grep -A1 '<caption>' _alt-name-pin.xml || true)"; then
	report "name pin: JATS shows the Typst source as a caption."
fi

for extension in html typ tex; do
	default_names="$(block_names "_stage-default.${extension}")"
	pre_ast_names="$(block_names "_stage-pre-ast.${extension}")"
	if [ "${default_names}" != "${pre_ast_names}" ]; then
		report "${extension}: block names differ, default [${default_names}], pre-ast [${pre_ast_names}]."
	fi
done

if [ "${fail}" -eq 0 ]; then
	echo "OK: the pre-ast pin matches the default stage."
fi
exit "${fail}"
