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
grep -qE '<meta name="description" content="[^"]{50,}"' "$INDEX" || fail "meta description missing or too short"
grep -q '<meta property="og:title"' "$INDEX" || fail "og:title missing"
og_image="$(grep -oE '<meta property="og:image" content="[^"]+"' "$INDEX" | sed -E 's/.*content="([^"]+)"/\1/' || true)"
if [[ -z "$og_image" ]]; then
  fail "og:image missing"
else
  # Relative today; at deploy it becomes https://<domain>/assets/... . Either
  # way the file itself must ship under public/: strip the scheme+host or the
  # leading slash and look for it there.
  [[ -f "$PUBLIC/${og_image#https://*/}" ]] || [[ -f "$PUBLIC/${og_image#/}" ]] || fail "og:image file $og_image missing"
fi
grep -q 'class="skip-link"' "$INDEX" || fail "skip link missing"
grep -q 'id="tema"[^>]*aria-pressed=' "$INDEX" || fail "theme toggle must expose aria-pressed"
grep -q '<meta name="viewport"' "$INDEX" || fail "viewport meta missing"
grep -q '<h1' "$INDEX" || fail "h1 missing"
[[ "$(grep -o '<h1' "$INDEX" | wc -l | tr -d ' ')" -eq 1 ]] || fail "exactly one h1 expected"

# Educational copy only: no refund or guarantee promises. The demo headline
# asks "¿Eso es lo que me van a devolver?" as a question, so it is excluded.
if grep -iE 'devol|garantiz|reembols' "$INDEX" | grep -v 'me van a devolver?' >/dev/null; then
  fail "promise wording (devolver, garantizar, reembolsar) found"
fi

# Brand system v1.0 (docs/design/BRAND.md): the spec's font import, cobalt
# primary buttons (vermillion is an accent only), tabular money amounts.
grep -qF 'family=Bricolage+Grotesque:wght@400;500;600;700;800&amp;family=Instrument+Sans:wght@400;500;600;700&amp;display=swap' "$INDEX" \
  || fail "font import must match BRAND.md §07"
grep -qE '\.btn-primary\{background:var\(--primary\)' "$INDEX" || fail ".btn-primary must use the cobalt primary token"
grep -q 'font-variant-numeric:tabular-nums' "$INDEX" || fail "money amounts need tabular figures"
grep -q 'class="financial-amount' "$INDEX" || fail "money amounts must use .financial-amount"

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

# The brand kit's 01-Pliegue logo (owner, 2026-12-23): the full logo in color, its white
# version for dark themes, and the kit symbol as the favicon.
grep -q 'src="assets/kontla-color.svg"' "$INDEX" || fail "header must use the kit logo kontla-color.svg"
grep -q 'src="assets/kontla-blanco.svg"' "$INDEX" || fail "dark themes must use the kit logo kontla-blanco.svg"
cmp -s "$PUBLIC/assets/favicon.svg" "$ROOT/docs/design/kit/01-Pliegue/Simbolo-color.svg" || fail "favicon must be the kit's Pliegue symbol"

# Firebase Hosting serves landing/public.
grep -q '"public": "public"' "$ROOT/landing/firebase.json" 2>/dev/null || fail "landing/firebase.json must serve public/"

if [[ "$failures" -gt 0 ]]; then
  echo "$failures landing check(s) failed"
  exit 1
fi
echo "landing checks passed"
