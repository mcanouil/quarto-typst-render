#!/usr/bin/env bash
# Check that `auto` colours and `_typst_render_brand` carry the light and dark brand.
# Quarto 2 reads the brand from 2.0.56.
set -euo pipefail

cd "$(dirname "$0")"
rsync -a --delete ../_extensions/ _extensions/

fail=0
report() {
	echo "FAIL: $*" >&2
	fail=1
}

# render <engine>
render() {
	rm -rf brand-output brand.html brand_files
	if ! log="$("$1" render brand.qmd --to html </dev/null 2>&1)"; then
		report "brand.qmd failed to render with $1."
		printf '%s\n' "${log}" >&2
		return 1
	fi
}

# expect <engine> <file> <text>
expect() {
	grep -qF -- "$3" "brand-output/$2" 2>/dev/null || report "$2 from $1 has no '$3'."
}

# shellcheck disable=SC2016 # The backticks are literal.
check_brand() {
	local engine="$1"
	render "${engine}" || return 0
	# A nightly can be newer than 2.0.55 and still have no brand API.
	if grep -qF 'needs `quarto.brand`' <<<"${log}"; then
		echo "SKIP: this ${engine} has no quarto.brand, so the brand is not checked there."
		return 0
	fi
	expect "${engine}" brand-light.typ '#let _typst_render_background = rgb("#fefefe")'
	expect "${engine}" brand-light.typ '#let _typst_render_foreground = rgb("#123456")'
	expect "${engine}" brand-dark.typ '#let _typst_render_background = rgb("#010101")'
	expect "${engine}" brand-dark.typ '#let _typst_render_foreground = rgb("#eeeeee")'
	# `success` is light only and `info` is dark only, so each reaches both sides.
	expect "${engine}" brand-light.typ '"info": "#00aaaa", "primary": "#0000aa", "success": "#00aa00"'
	expect "${engine}" brand-dark.typ '"info": "#00aaaa", "primary": "#aaaaff", "success": "#00aa00"'
	expect "${engine}" brand-dark.typ '"base": ("family": "Libertinus Serif")'
}

check_brand quarto

if command -v q2 >/dev/null 2>&1; then
	q2_version="$(q2 --version | awk '{print $NF}')"
	if [ "$(printf '%s\n' '2.0.56' "${q2_version}" | sort -V | head -n 1)" = '2.0.56' ]; then
		check_brand q2
	else
		echo "SKIP: q2 ${q2_version} is older than 2.0.56, so it cannot read the brand."
	fi
else
	echo "SKIP: q2 is not on PATH, so the Quarto 2 checks did not run."
fi

if [ "${fail}" -eq 0 ]; then
	echo "OK: brand colours apply."
fi
exit "${fail}"
