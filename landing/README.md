# Kontla landing page

Static marketing page for Kontla, served by Firebase Hosting (ADR-0020 brand; all-GCP decision).

- `public/index.html`: the whole page (inline CSS and JS, no build step, no third-party scripts;
  fonts from Google Fonts). Based on the owner's design canvas (2026-12-23) and the Kontla logo.
- `public/assets/`: the brand kit's 01-Pliegue logo — `kontla-color.svg` (header and footer),
  `kontla-blanco.svg` (the same on dark themes), `favicon.svg` (the kit's `Simbolo-color.svg`) —
  and `og-image.png` (1200x630 share image). Masters: `docs/design/kit/01-Pliegue/`.
- `firebase.json`: hosting config with security and cache headers.

Design follows the Kontla brand system v1.0 (`docs/design/BRAND.md`): §05/§06 light and dark
semantic colors as CSS variables, Bricolage Grotesque (headings) and Instrument Sans (body, buttons,
amounts with tabular figures), the §08 web type scale, 12px buttons, 16/20px cards, cobalt primary
buttons and vermillion only as an accent. Light and dark mode follow the system, with a manual
toggle.

## Check locally

```sh
bash scripts/landing_test.sh          # static checks (CI runs the same)
open landing/public/index.html        # view it
```

## Deploy (owner approval required)

Not deployed yet. Needs the Firebase project in the GCP account and the domain. Once approved:
`firebase deploy --only hosting` from `landing/`. Before that deploy:

- set `og:image` to the absolute https URL on the final domain (crawlers need it);
- decide on self-hosting the fonts and adding a Content-Security-Policy header (today the page
  loads Google Fonts; a CSP must allow fonts.googleapis.com and fonts.gstatic.com, and the page's
  inline `style=` attributes and single inline script need `style-src 'unsafe-inline'` plus a
  script hash or nonce);
- move the theme script into `<head>` so a saved dark theme does not flash light on load.
