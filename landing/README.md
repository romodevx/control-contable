# Kontla landing page

Static marketing page for Kontla, served by Firebase Hosting (ADR-0020 brand; all-GCP decision).

- `public/index.html`: the whole page (inline CSS and JS, no build step, no third-party scripts;
  fonts from Google Fonts). Based on the owner's design canvas (2026-12-23) and the Kontla logo.
- `public/assets/`: `kontla-logo.png` (owner's master logo, used as the share image) and
  `favicon.svg` (the isotipo, redrawn as SVG; also inlined in the header and footer).
- `firebase.json`: hosting config with security and cache headers.

Brand palette: azul `#2340C8`, marino `#14267F`, noche `#0F1A3D`, niebla `#F3F5FB`,
crema `#FFF6E9`, coral `#EF482A`. Type: Bricolage Grotesque (display), Instrument Sans (body).
Light and dark mode follow the system, with a manual toggle.

## Check locally

```sh
bash scripts/landing_test.sh          # static checks (CI runs the same)
open landing/public/index.html        # view it
```

## Deploy (owner approval required)

Not deployed yet. Needs the Firebase project in the GCP account and the domain. Once approved:
`firebase deploy --only hosting` from `landing/`. Then set `og:image` to the absolute URL on the
final domain.
