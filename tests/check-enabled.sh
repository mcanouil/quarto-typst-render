#!/usr/bin/env bash
# Render the fixtures and check that `enabled: false` leaves the page unchanged.
set -euo pipefail

cd "$(dirname "$0")"
rsync -a --delete ../_extensions/ _extensions/
quarto render _enabled-fixture.qmd >/dev/null
quarto render _disabled-fixture.qmd >/dev/null

fail=0
for marker in 'assets/typst-render/_enabled-fixture/typst-inline-1' 'assets/typst-render/_enabled-fixture/typst-block-1' '<math>'; do
  if ! grep -q -- "${marker}" _enabled-fixture.html; then
    echo "FAIL: the enabled page has no '${marker}'." >&2
    fail=1
  fi
done
for marker in 'assets/typst-render' '<img' '<math>'; do
  if grep -q -- "${marker}" _disabled-fixture.html; then
    echo "FAIL: the disabled page still has '${marker}'." >&2
    fail=1
  fi
done
for marker in '<code>{typst} [Inline marker]</code>' '<pre class="{typst}"><code>#rect[Block marker]</code></pre>'; do
  if ! grep -qF -- "${marker}" _disabled-fixture.html; then
    echo "FAIL: the disabled page changed its input, '${marker}' is missing." >&2
    fail=1
  fi
done
if [ "${fail}" -eq 0 ]; then
  echo "OK: the enabled switch works."
fi
exit "${fail}"
