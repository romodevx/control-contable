#!/usr/bin/env bash
# Static checks for the Kontla landing page (landing/public).
# Usage: bash scripts/landing_test.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PUBLIC="$ROOT/landing/public"
INDEX="$PUBLIC/index.html"
failures=0

fail() { echo "FAIL: $1"; failures=$((failures + 1)); }

[[ -f "$INDEX" ]] || { echo "FAIL: $INDEX missing"; exit 1; }

grep -q '<html lang="es"' "$INDEX" || fail 'html lang must be "es"'
grep -q '<meta name="description"' "$INDEX" || fail "meta description missing"
grep -q '<meta property="og:title"' "$INDEX" || fail "og:title missing"
grep -q '<meta property="og:image"' "$INDEX" || fail "og:image missing"
grep -q '<meta name="viewport"' "$INDEX" || fail "viewport meta missing"
grep -q '<h1' "$INDEX" || fail "h1 missing"
[[ "$(grep -c '<h1' "$INDEX")" -eq 1 ]] || fail "exactly one h1 expected"

# Every in-page anchor link points at an existing id.
while read -r anchor; do
  grep -q "id=\"$anchor\"" "$INDEX" || fail "anchor #$anchor has no matching id"
done < <(grep -o 'href="#[A-Za-z0-9_-]*"' "$INDEX" | sed 's/href="#\(.*\)"/\1/' | sort -u)

# Every local asset referenced (src/href, not http, not #, not mailto) exists.
while read -r ref; do
  [[ -f "$PUBLIC/${ref#/}" ]] || fail "referenced file $ref missing"
done < <(grep -oE '(src|href)="[^"#:]+"' "$INDEX" | sed -E 's/^(src|href)="(.*)"$/\2/' | sort -u)

# No third-party scripts: only inline or local scripts are allowed.
if grep -oE '<script[^>]+src="https?://' "$INDEX" >/dev/null; then
  fail "external <script src> is not allowed"
fi

# Images need alt text.
if grep -oE '<img[^>]*>' "$INDEX" | grep -v 'alt=' >/dev/null; then
  fail "every <img> needs an alt attribute"
fi

# Firebase Hosting serves landing/public.
grep -q '"public": "public"' "$ROOT/landing/firebase.json" 2>/dev/null || fail "landing/firebase.json must serve public/"

if [[ "$failures" -gt 0 ]]; then
  echo "$failures landing check(s) failed"
  exit 1
fi
echo "landing checks passed"
