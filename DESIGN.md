---
version: alpha
name: Liu Research Minimal
description: Monochrome, editorial, instrument-like. Light sans prose, uppercase monospaced labels, hairlines instead of shadows.
colors:
  primary: "#000000"
  light:
    background: "#FFFFFF"
    surface: "#F9FAFB"
    surface-pressed: "#F3F4F6"
    text: "#1A1A1A"
    text-body: "#374151"
    text-secondary: "#6B7280"
    panel-border: "#E5E7EB"
    action: "#000000"
    on-action: "#FFFFFF"
  dark:
    background: "#191511"
    surface: "#241E19"
    surface-pressed: "#30271F"
    text: "#F3EDE5"
    text-body: "#C3B5A4"
    text-secondary: "#B2A18E"
    panel-border: "#4B3D30"
    action: "#F3EDE5"
    on-action: "#191511"
typography:
  display: { fontFamily: Inter, fontSize: 36px, fontWeight: 500, lineHeight: 1.25 }
  heading: { fontFamily: Inter, fontSize: 24px, fontWeight: 500, lineHeight: 1.35 }
  lead: { fontFamily: Inter, fontSize: 18px, fontWeight: 300, lineHeight: 1.625 }
  body: { fontFamily: Inter, fontSize: 16px, fontWeight: 300, lineHeight: 1.625 }
  brand: { fontFamily: JetBrains Mono, fontSize: 14px, fontWeight: 700, lineHeight: 1.4, letterSpacing: -0.025em }
  label: { fontFamily: JetBrains Mono, fontSize: 12px, fontWeight: 400, lineHeight: 1.5, letterSpacing: 0.1em }
  micro: { fontFamily: JetBrains Mono, fontSize: 11px, fontWeight: 400, lineHeight: 1.5, letterSpacing: 0.1em }
rounded:
  none: 0px
  inline: 3px
  full: 999px
spacing: { s1: 4px, s2: 8px, s3: 12px, s4: 16px, s5: 20px, s6: 24px, s8: 32px, s12: 48px, s16: 64px }
motion:
  feedback: { duration: 150ms, delay: 0ms, timingFunction: "cubic-bezier(0.4, 0, 0.2, 1)" }
  enter: { duration: 500ms, delay: 0ms, timingFunction: ease-in-out }
components:
  button-primary:
    backgroundColor: "{colors.light.action}"
    textColor: "{colors.light.on-action}"
    typography: "{typography.label}"
    rounded: "{rounded.none}"
    padding: 16px
  panel:
    backgroundColor: "{colors.light.surface}"
    rounded: "{rounded.none}"
    padding: 24px
  icon-button:
    rounded: "{rounded.full}"
    size: 44px
---

# Design language

Extracted from https://lauyihong.github.io. `@design/tokens/tokens.json` is the
source of truth; the front matter above is a summary for coding agents.
Provenance, deviations and assumptions: `@design/SOURCES.md`.

## Overview

A researcher's page that behaves like a well-kept lab notebook: quiet, exact,
monochrome. Content carries the interest; the interface recedes. Hierarchy
comes from typeface, weight and space, never from color or elevation.

## Colors

- **Light** is neutral: white page, near-black ink (#1A1A1A), cool grays.
- **Dark** is warm, not inverted gray: umber page (#191511), cream text
  (#F3EDE5). Keep this contrast of temperature; it is the most recognizable trait.
- There is no accent hue. State is shown by fill, border strength and wording.
- `text-decorative` is for non-text marks only (it misses 4.5:1 in light mode).
- Both modes follow the system appearance, as the site does.

## Typography

- **Sans** (Inter → system): headings Medium 500, prose Light 300 with loose leading.
- **Mono** (JetBrains Mono → system mono): every label, status, tag and button.
  Uppercase, tracked 0.1em. The brand line is Bold and tracked slightly tight.
- Pairing a mono label above light sans text is the signature layout.

## Layout

4 px base. Phone margin 24; 8–12 inside groups, 24 between groups, 48+ between
sections. Left-aligned. Sections are separated by hairlines, not cards.

## Elevation & Depth

Flat. No shadows or gradients. Depth is a 1 px line at three strengths
(5 %, 10 %, 20 % black) or one step of surface tone. Bars use 90 % background with a light blur.

## Shapes

Square by default: panels, tags, buttons, media. Fully round only for icon
buttons and status dots. Nothing in between, except the 3 px inline highlight.

## Motion & Micro-interaction

- Touch feedback: color or border change in 150 ms. No bounce, no scaling.
- Screens fade in over 500 ms.
- One slow "breathing" highlight (2.8 s) may mark the single thing awaiting attention.
- With Reduce Motion on, remove breathing and fades.

## Voice & Content Strategy

Short, factual, no exclamation marks. Labels name things ("Pairing code"),
buttons name the outcome ("Connect"). Errors say what failed and what to do next.

## Components

- **Top bar:** brand line left, status right, hairline below.
- **Primary button:** square, filled `action`, uppercase mono label, at least 44 high.
- **Text link button:** mono label with a `line-strong` underline that turns `text-strong` when pressed.
- **Icon button:** 44 round, `line` border, 16 icon.
- **Panel / input:** square, `surface` fill, `panel-border` hairline.
- **Status:** 8 pt dot plus a word. Filled = connected, hollow = not connected. Never color alone.
- **Touch surface (app-specific):** the largest element on screen, square, hairline
  border, a mono caption that fades once touched. Touch-down darkens the border only.
- **Audio strip (app-specific):** shown on the trackpad whenever the microphone or speaker
  is on, with a word for each direction, an 8-segment
  microphone level (zero unless sound is being sent) and one Stop link. Audio is never on without it.

## Do's and Don'ts

- Do give the touch surface the space; keep controls to one bar.
- Do use mono for anything the system says, sans for anything a person reads.
- Don't add accent colors, shadows, rounded cards or gradients.
- Don't use text below 11 pt or body text in `text-decorative`.
