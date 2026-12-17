# Sources, method and assumptions

Captured 2026-12-17. Third-party projects were read as documentation only: no
code was downloaded, installed or run.

## Site evidence

| Source | Used for |
|---|---|
| `/` HTML, Tailwind config | font stacks, declared colors |
| `/assets/index-CLHmgugq.css` | complete dark palette, breathing link, reduced-motion rules |
| `/assets/index-Bkra1Mdw.js` class names | type scale, spacing, borders, radii, components |
| `/tower-challenge/` inline CSS | explicit named version of the same tokens; used to cross-check |
| `/act2see/` inline CSS | filled black selected state; confirms mono labels and square shapes |
| `/lerobotneck/` CSS | reviewed, **excluded** (see below) |

The site loads Tailwind from its CDN, so gray values are Tailwind v3 defaults;
`/tower-challenge/` states the same values explicitly.

## Projects reviewed

| Project | License | Decision |
|---|---|---|
| [google-labs-code/design.md](https://github.com/google-labs-code/design.md) | Apache-2.0 | **Used**: section order and front matter of `DESIGN.md`. Format is still `alpha`. |
| [design-tokens/community-group](https://github.com/design-tokens/community-group) (DTCG 2025.10) | see repo | **Used**: format of `tokens.json`. Stable, tool-neutral. |
| [style-dictionary](https://github.com/style-dictionary/style-dictionary) | Apache-2.0 | Not used: needs Node, which is not installed. Can consume these tokens later. |
| [terrazzo](https://github.com/terrazzoapp/terrazzo) | MIT | Not used: same reason. |
| [tokens-studio/figma-plugin](https://github.com/tokens-studio/figma-plugin) | MIT | Not used: no Figma file involved. |

Method: DTCG JSON for machines, DESIGN.md for people and coding agents, and
`tools/tokens.rb` (system Ruby, no dependencies) to validate and generate Swift.
It covers the token types used here, not the whole DTCG specification, and the
official `design.md` linter was not run.

## Assumptions and deviations

1. Home page and `/tower-challenge/` define the language. `/lerobotneck/`
   (orange accent, pills, 16 px cards, shadows) is treated as a project sub-brand.
2. Inter and JetBrains Mono are not bundled, to avoid third-party downloads.
   The app uses SF Pro and SF Mono, matching the site's own `system-ui` fallback.
3. `tech-accent` #2563EB is declared in the Tailwind config but unused by the
   home page code, so it is omitted.
4. 10 px labels become 11, and the 40 px icon button becomes 44, for touch use.
5. Hover styles are mapped to touch-down.
6. `action`, the `code` type style and the touch surface do not exist on the
   home page; they are derived from its rules.
7. Light and dark are groups in one file instead of the DTCG Resolver module, for simplicity.
