# Feature 4 — Design System

## Goal

A shared `PoloDesign` module that both apps build their screens from: club palette tokens (light + dark), type/spacing/radius tokens, a `GlassCard` that uses Liquid Glass on iOS 26 and a material on iOS 17–18, and the handful of components every later screen needs. No screens in this feature.

## Source

`context/design/claude-design-prompts.md` (brand brief). `context/screenshots/` has no Claude Design exports, so this is the **fallback: club palette**. Tokens are the single place to retune if exports appear.

## Package layout

```
Packages/PoloKit/
  Sources/PoloDesign/
    Tokens/       PoloColor, PoloMetrics (PoloSpacing, PoloRadius, PoloTapTarget, PoloFont)
    Components/   GlassCard, PoloButtonStyle, StatusChip, PlateChip, Monogram
```

- New target in the `PoloKit` umbrella product; apps `import PoloDesign`.
- **No dependencies** (not even `PoloDomain`): components take plain values. The feature that first maps a domain type to a component (e.g. `ScanDecision` → `StatusChip.Status`, feature 5) owns that mapping and its tests.
- No resource bundle: colors are defined in code.

## Tokens

### Color (`PoloColor`)

Each token is a dynamic `UIColor` wrapped in `Color`, resolved per color scheme — views never branch on `colorScheme`.

| Token | Light | Dark | Use |
|---|---|---|---|
| `primary` | `#0F3D2E` | `#449874` | brand fills, primary buttons, tint, green text |
| `onPrimary` | `#F5F0E6` | `#0A1A14` | text/icons on `primary` |
| `accent` | `#C9A45C` | `#C9A45C` | highlights, active states, the pass — **fills only** |
| `onAccent` | `#0F3D2E` | `#0A1A14` | text/icons on `accent` |
| `surface` | `#F5F0E6` | `#0A1A14` | screen background |
| `allow` / `deny` / `pending` | `#2E9E5B` / `#C2413A` / `#D99A2B` | same | gate and sync status |
| `onStatus` | `#1A1A1A` | same | text/icons on `allow` and `pending` |

Decisions — all text pairs meet WCAG AA (≥ 4.5:1), checked by computed contrast ratio:
- Dark `primary` is lifted to `#449874` (not in the brief): the brief green is invisible on the near-black surface, and a mid green (`#2F7A5C`) was 3.5:1 as secondary-button text. No green works both as text on the dark surface *and* under cream text, so dark-mode `onPrimary` is dark (5.1:1 both ways).
- Brass on cream is ~2:1, so `accent` is never used for text on `surface`.
- White on allow green is 3.4:1 and on amber worse → those chips use `onStatus` (5.1 / 7.1:1); only deny red keeps white (5.1:1).

### Metrics

- `PoloSpacing`: 2 / 4 / 8 / 12 / 16 / 24 / 32.
- `PoloRadius`: chip 8, button 16, card 24 — always `.continuous`.
- `PoloTapTarget`: regular 50, large 64 (guard: one-handed, outdoors).
- `PoloFont`: semantic aliases over Dynamic Type text styles (`display`, `title`, `headline`, `body`, `caption`, `plate` = monospaced bold title3). No fixed sizes; the only exception is the `Monogram` logo, which scales with its frame.

## Components

- **`GlassCard`** — padded container on `RoundedRectangle(card, .continuous)`. iOS 26: `glassEffect(.regular, in:)`; iOS 17–18: `.ultraThinMaterial` fill + 0.5 pt white hairline stroke so it separates from busy backgrounds. The internal `glassBackground(in:)` modifier is reusable by later components.
- **`PoloButtonStyle(kind, size)`** — full-width; `.primary` (filled green) / `.secondary` (green outline); `.regular` / `.large` (guard "Next scan"). Shorthands `.poloPrimary`, `.poloSecondary`. Reads `isEnabled` (40% opacity when disabled); press = 0.98 scale + dim. Custom style on all OS versions — high contrast matters more than glass for the guard.
- **`StatusChip(status, title:)`** — capsule, icon + text (never color alone): `allowed`, `denied`, `pending`, `offline`; `title` overrides the default ("Offline · 7 pending").
- **`PlateChip(plate)`** — black-on-white licence plate in both schemes, VoiceOver "Licence plate …".
- **`Monogram(size:)`** — "PC" serif on green with a brass ring; logo placeholder (SF Symbols has no mallet).

Every component has `#Preview("Light")` and `#Preview("Dark")`.

## Testing

No unit tests: tokens and views carry no logic (per `ai-interaction.md`). Verified by building the package for iOS 26.2 (iPhone 17 Pro Max) and iOS 18.6 (iPhone SE — the material fallback path), building both app schemes, and rendering the previews.

## Out of scope

Screens, app tint/AccentColor wiring, a `synced`/`online` chip state, glass button styles — each added by the feature that first needs it.
