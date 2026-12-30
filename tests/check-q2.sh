#!/usr/bin/env bash
# Check that typst-render works under Quarto 2, and says what is needed before 2.0.56.
set -euo pipefail

cd "$(dirname "$0")"
rsync -a --delete ../_extensions/ _extensions/

if ! command -v q2 >/dev/null 2>&1; then
	echo "SKIP: q2 is not on PATH, so the Quarto 2 checks did not run."
	exit 0
fi

fail=0
report() {
	echo "FAIL: $*" >&2
	fail=1
}

q2_version="$(q2 --version | awk '{print $NF}')"
q2_is_supported=false
if [ "$(printf '%s\n' '2.0.56' "${q2_version}" | sort -V | head -n 1)" = '2.0.56' ]; then
	q2_is_supported=true
fi

# render <format>
render() {
	rm -rf q2-output q2-features.html q2-features_files
	if ! log="$(q2 render q2-features.qmd --to "$1" </dev/null 2>&1)"; then
		report "q2-features.qmd failed to render to $1 with q2 ${q2_version}."
		printf '%s\n' "${log}" >&2
		return 1
	fi
	if grep -qF 'Lua filter error' <<<"${log}"; then
		report "the $1 render with q2 ${q2_version} logs a Lua filter error."
	fi
}

# expect <text>
expect() {
	grep -qF -- "$1" q2-features.html || report "q2-features.html from q2 ${q2_version} has no '$1'."
}

if render html; then
	if "${q2_is_supported}"; then
		expect 'src="q2-output/plain.svg"'
		expect 'src="q2-output/q2-features/typst-inline-1.svg"'
		expect '<math'
		# Quarto 2 puts a non-breaking space between the type and the number.
		for reference in 'fig-named:Figure.*1' 'tbl-named:Table.*1' 'fig-bare:Figure.*2'; do
			grep -q -- "href=\"#${reference%%:*}\" class=\"quarto-xref\">${reference#*:}</a>" q2-features.html ||
				report "@${reference%%:*} does not resolve with q2 ${q2_version}."
		done
		for caption in 'Figure.*1: A <em>figure</em> caption\.' 'Table.*1: A table caption\.'; do
			grep -q -- "^${caption}" q2-features.html || report "q2 ${q2_version} has no caption '${caption}'."
		done
		expect 'src="q2-output/echoed.svg"'
		expect 'src="q2-output/from-file.svg"'
		if grep -qF 'q2-output/hidden.svg' q2-features.html; then
			report "an 'include: false' block reaches the page under q2."
		fi
		grep -qF 'code-fold` is not applied' <<<"${log}" || report "q2 does not say that code-fold is not applied."
	else
		grep -qF 'needs Quarto 1, or Quarto 2.0.56 or newer' <<<"${log}" || report "q2 ${q2_version} does not say what is needed."
		expect 'class="{typst}'
	fi
fi

# Other formats are not supported under q2, but must still render.
for format in typst docx; do
	render "${format}" || true
done

if [ "${fail}" -eq 0 ]; then
	echo "OK: typst-render under q2 ${q2_version} gives the expected output."
fi
exit "${fail}"
