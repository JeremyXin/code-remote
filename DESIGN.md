# Code Remote — Design System (MONOLITH + PULSE)

> Converged & user-approved: 2026-12-22. Platform: iOS 17+ SwiftUI (Operate mode).

## 1. Visual Identity

- **Visual Direction**: **MONOLITH** — restrained monochrome Swiss engineering precision. High-contrast black, white, and cool neutral greys carry 95% of the UI; color is reserved exclusively for genuine live signals and a single warm brand accent.
- **Brand Mark (`PULSE`)**: Matte charcoal (`#141416`) tile with uniform-stroke bold pure-white `>` + vertical stem and a single warm terracotta (`#DF6B45`) pulse dot (`>!`). Zero blue, zero inner borders, zero fake 3D shadows. Stored in `ios/CodeRemote/Assets.xcassets/AppIcon.appiconset`, `BrandIcon.imageset`, and `docs/assets/logo.svg`.

## 2. Semantic Color Tokens (`ios/CodeRemote/Theme.swift`)

| Token | Light | Dark | Role |
| --- | --- | --- | --- |
| `Theme.canvas` | `#FAFAFA` | `#09090B` | Root page / grouped list canvas |
| `Theme.surface` | `#FFFFFF` | `#131316` | Elevated cards, list rows, input pills |
| `Theme.surfaceSecondary` | `#F3F3F5` | `#1C1C21` | Hairline chips, icon badges, code blocks |
| `Theme.border` | `#E4E4E7` | `#26262C` | 1px structural hairlines |
| `Theme.ink` | `#0A0A0C` | `#FAFAFA` | Primary text & monochrome icons |
| `Theme.inkSecondary` | `#62626B` | `#9898A3` | Subtitles, metadata, timestamps |
| `Theme.inkTertiary` | `#A1A1AA` | `#5A5A65` | Chevrons, empty placeholders |
| `Theme.primaryFill` | `#0E0E10` | `#FAFAFA` | Primary CTA fill (black↔white inversion) |
| `Theme.primaryLabel` | `#FFFFFF` | `#09090B` | Text/icon on primary CTA |
| `Theme.accent` | `#C85934` | `#E06D46` | Single restrained warm terracotta brand accent (`AccentColor`) |
| `Theme.accentSoft` | `#FAECE6` | `#2D1D17` | Soft accent badge tint |
| `Theme.live` | `#15803D` | `#22C55E` | Online host / running status dot |
| `Theme.warn` | `#B45309` | `#F59E0B` | Permission pending / blocked state |
| `Theme.code` | `#157F3D` | `#6EE7B7` | Monospace CLI snippets & prompts |
| `Theme.terminalBg` | `#0C0D10` | `#0C0D10` | Always-dark PTY viewport |

## 3. Typography & Layout

- **Geist / Geist Mono** (bundled, Dynamic Type scaled; Chinese cascades to PingFang SC) carries UI titles, labels, list rows, and chat prose; **Geist Mono** is reserved for workspace paths, hostnames, CLI commands, code, numbers, and shortcut keycaps.
- Native iOS controls (`NavigationStack`, `List(.insetGrouped)`, `Sheet`, `Alert`, `SF Symbols`, system keyboard) govern navigation and ergonomics; edge-swipe back and `44×44pt` touch targets are preserved everywhere.

## 4. Signature Interactions

1. **Split Liquid Glass Dock (`FloatingTabBar`)**: Translucent system-material 3-tab capsule (`会话 / 终端 / 设置`) with matched-geometry active selection, paired with a detached circular floating `+` primary action button on root tabs where creation applies.
2. **Header Machine Switcher Pill**: Live host status pill (`● <Machine> ⌄`) directly in the Sessions navigation bar to switch, reconnect, or add computers in one tap.
3. **Live Status Summary Card**: Clean modern glass/porcelain status header card showing brand mini-mark, host online indicator, active session count pill, and quick `>_ 终端` action.
4. **Chat Reading**: Turn-based reading (user prompt in matte obsidian bubble → ordered assistant Markdown prose), tool calls/results hidden, standalone permission approval card with primary CTA, read-only snapshot refresh, and inline permission-mode selector pills (`默认 / 自动编辑 / 仅规划`) above the rounded composer.
5. **Hardware Keycap Terminal Bar**: Top-lit subtle gradient keycaps with instant press feedback, warm terracotta armed `Ctrl` state + clear banner, and `⋯` menu session quick-switcher.
