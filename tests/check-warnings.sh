#!/usr/bin/env bash
# Render pages with content that cannot be made, and check that each page is
# written with a warning, and no error.
set -euo pipefail

cd "$(dirname "$0")"
rsync -a --delete ../_extensions/ _extensions/

fail=0
report() {
	echo "FAIL: $*" >&2
	fail=1
}

work="$(mktemp -d)"
trap 'rm -rf "${work}" .quarto/typst-render/_warn-cache _warn-cache.qmd _warn-cache.html _warn-cache_files' EXIT

# A Typst that reports success and writes nothing for a block of these pages.
cat >"${work}/typst" <<'WRAPPER'
#!/usr/bin/env bash
# Quarto reads the version from here to choose what it asks Typst to do.
if [ "$1" = --version ]; then
	echo 'typst 0.15.0'
	exit 0
fi
case "$*" in
*typst-render/_warn-*)
	cat >/dev/null
	exit 0
	;;
esac
exec env -u QUARTO_TYPST quarto typst "$@"
WRAPPER
chmod +x "${work}/typst"

# Render one fixture from a clean state; the log keeps stderr.
# Arguments: stem, output format.
render() {
	local stem="$1" to="$2"
	log="${stem}.${to}.log"
	rm -rf "${stem}".{html,typ,pdf} "${stem}_files" ".quarto/typst-render/${stem}" "assets/typst-render/${stem}"
	if ! quarto render "${stem}.qmd" --to "${to}" >"${log}" 2>&1; then
		report "${stem}: the ${to} render failed."
		return 1
	fi
	if grep -qF '(E) [typst-render]' "${log}"; then
		report "${stem}: the ${to} render logs an error."
	fi
}

# The log has a warning that holds the text.
warns() {
	grep -qF '(W) [typst-render]' <<<"$(grep -F -- "$1" "${log}")" || report "${log%.log}: no warning '$1'."
}

if render _warn-content html; then
	warns 'Could not read preamble file: missing-preamble.typ'
	warns 'was read as Markdown'
	warns 'Could not read file: missing-file.typ'
	warns 'has the extension ".svg"'
	warns 'Compilation failed for equation'
	grep -q 'After marker' _warn-content.html || report "_warn-content: the page is cut short."
fi

export QUARTO_TYPST="${work}/typst"
if render _warn-output html; then
	warns 'No compiled page files found'
	warns 'Compiled HTML not found'
	warns 'Compiled math HTML not found'
fi
if render _warn-pdf typst; then
	warns 'Compiled file not found'
fi
unset QUARTO_TYPST

# A file where the cache folder goes, so the folder cannot be created.
cp _warn-output.qmd _warn-cache.qmd
mkdir -p .quarto/typst-render
rm -rf .quarto/typst-render/_warn-cache
touch .quarto/typst-render/_warn-cache
log="_warn-cache.html.log"
if ! quarto render _warn-cache.qmd --to html >"${log}" 2>&1; then
	report "_warn-cache: the render failed."
elif grep -qF '(E) [typst-render]' "${log}"; then
	report "_warn-cache: the render logs an error."
else
	warns 'Could not create cache directory'
fi
if [ "${fail}" -eq 0 ]; then
	echo "OK: missing content gives a warning."
fi
exit "${fail}"
