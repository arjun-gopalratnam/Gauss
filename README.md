# Gauss

A native macOS menu bar calculator. Multi-line expressions, variables, unit and
currency conversion, color conversion, base64, date math, and syntax
highlighting with autocomplete — all in a floating window summoned by a global
hotkey.

<img src=".github/screenshot.jpg" width="629" alt="Gauss calculator">

**Free and open source.**

![macOS 14+](https://img.shields.io/badge/macOS-14.0%2B-blue)
![Swift 5.9](https://img.shields.io/badge/Swift-5.9-orange)
![License: MIT](https://img.shields.io/badge/License-MIT-green)

## Download

This fork has no prebuilt releases. Clone the repo and build locally (see
[Build from Source](#build-from-source)). After launch, a calculator icon
appears in the menu bar; press **Ctrl+Space** anywhere to bring up the
floating calculator.

Signed upstream builds (without this fork's changes) are on
[lzhgus/Gauss Releases](https://github.com/lzhgus/Gauss/releases/latest).

## Features

- **Multiple windows** — Command+N opens an independent calculator. Open windows,
  contents, and positions are restored after quitting and reopening. Explicit
  launches and reopens bring a calculator forward, ready for typing.
- **Multi-line expressions** — evaluate a whole document at once; each line can
  reference earlier results (`@1 + 2`, `prev`) and variables. Line numbers
  are optional (Preferences → Show Line Numbers).
- **Variables** — `price = 49.99`, then `tax on price`, `price off 10%`, etc.
  Variable names are case-insensitive (`Price` = `price`).
- **Scientific notation input** — `1e3`, `2.5E-4`, and `1e+6` work in calculations.
- **Units** — length, mass, temperature, speed, data, and more
  (`5 km in miles`, `100 lb in kg`).
- **Currency** — live FX rates from [frankfurter.app](https://frankfurter.app)
  (`100 USD in EUR`), refreshed periodically.
- **Colors** — hex / RGB / HSL conversion (`#ff5733 in rgb`, `rgb(255,87,51) in hsl`).
- **Base64** — encode and decode (`hello in base64`).
- **Dates & date math** — `now`, date arithmetic, date differences, workdays,
  date ranges.
- **Percentages** — `tax on price`, `discount off total`, `20% of 500`.
- **Syntax highlighting** with autocomplete and ghost-text suggestions.
- **Numeric lists** — `sum(1,2,3)`, `mean` / `avg`, `median`, `product`,
  `min`, `max`, and `count` accept comma-separated values.
- **Smart numeric paste** — paste `1,234` as `1234`, or space/tab-separated
  numbers as a parenthesized list ready for an aggregate function.
- **Dock and menu bar** — choose either location or both in Preferences.
  Dock visibility enables Command+Tab.
- **Global hotkey** — **Ctrl+Space** to toggle the calculator from anywhere.

## Percentage arithmetic

A percentage has its fractional numeric value: `10% / 1` is `0.1`,
`1 / 10%` is `10`, and `10% * 10%` is `0.01`. Variables, line references,
and numeric aggregates use that same value. A standalone `10%` still displays
as a percentage.

Ordinary addition follows the same rule: `100 + 10%` is `100.1`.
For a relative increase or discount, use explicit phrases: `10% on 100`
is `110`, and `10% off 100` is `90`.

## Working with numeric lists

Paste a row of numbers such as `1,234<TAB>2,345` to insert `(1234,2345)`
(where `<TAB>` is a tab character). Type a function name before the opening
parenthesis: `sum(1234,2345)` evaluates to `3579`.

| Function | Example | Result |
| --- | --- | --- |
| `sum` | `sum(1,2,3)` | `6` |
| `mean` / `avg` | `mean(1,2,3)` | `2` |
| `median` | `median(4,1,3,2)` | `2.5` |
| `product` | `product(2,3,4)` | `24` |
| `min` | `min(3,1,2)` | `1` |
| `max` | `max(3,1,2)` | `3` |
| `count` | `count(3,1,2)` | `3` |

Commas in function calls always separate arguments: `sum(1,234)` means
`1 + 234`, not the single number `1234`. Pasting an existing function call
or parenthesized list preserves its commas. Thousands separators are removed
from pasted numeric input, not from manually typed calculations. Ordinary
text and multi-line notebook documents retain their structure.

The existing bare `sum`, `total`, and `average` still aggregate previous
lines. Empty lists return `0` for `sum()` and `count()`, and `1` for
`product()`; the other aggregates require at least one value.

## Changes in this fork

### Added

- Line numbers and `@N` refs
- Vertical separator between notebook and results

### Fixed

- Edit menu missing — Cmd+C/V/X/Z did nothing
- Ghost suggestions overwrote text after cursor; font mismatch shifted text
- Currency names (`US dollars`, `Brazilian Real`, etc.)
- Currency decimals ignored preference
- Leading zero required (`0.5` only)
- Multi-word unit/currency autocomplete (`Brazilian re` → reais, not real)
- Wrapped lines drew over results
- Always on Top covered Preferences
- Hotkey hid a visible unfocused window (now focuses)

## Build from Source

Requires macOS 14.0+, Xcode 16+, and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
# Install XcodeGen if you don't have it
brew install xcodegen

# Clone and generate the Xcode project
git clone https://github.com/0x3333/Gauss.git
cd Gauss
xcodegen generate

# Run from Xcode
open Gauss.xcodeproj
```

Press **Cmd+R** in Xcode to build and launch. Or build from the command line:

```bash
xcodebuild -scheme Gauss -configuration Debug build
```

Engine tests: `cd GaussEngine && swift test`.

## Architecture

Gauss has two modules:

- **GaussEngine** (`GaussEngine/`) — a Swift Package with the calculation
  engine, independent of AppKit/UI. Pipeline:
  `input → Tokenizer → Matcher (parser) → Evaluator → Value`.
  - `Core/` — `Tokenizer`, `Matcher`, `Evaluator`, `Context`, `CompletionProvider`
  - `Types/Value.swift` — result types (number, currency, date, color, …)
  - `Converters/` — unit, currency, color, base64, timestamp
  - `Resources/definitions/` — JSON data for units, currencies, functions, operators
  - `Formatting/ValueFormatter.swift` — formats `Value` for display
  - Public API: `GaussEngine.evaluateLine(_:lineIndex:)` /
    `evaluateDocument(_:)`

- **Gauss app** (`Gauss/`) — the macOS app, AppKit + SwiftUI hybrid.
  - `App/AppDelegate.swift` — lifecycle, window management
  - `App/MenuBarController.swift` — menu bar status item
  - `Views/CalculatorWindow.swift` — the floating calculator window
  - `Views/CalcTextView.swift` — `NSTextView` subclass with syntax highlighting
    and ghost-text autocomplete
  - `Views/ResultView.swift` — per-line result display
  - `Controllers/Settings.swift` — `UserDefaults`-backed preferences
  - `Controllers/CurrencyUpdater.swift` — periodic FX rate refresh
  - `Controllers/SyntaxHighlighter.swift` — token-based syntax coloring

### Dependencies (Swift Package Manager)

- [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) — global hotkey
- [Sparkle](https://github.com/sparkle-project/Sparkle) — auto-update with EdDSA signing
- **GaussEngine** — local package

## Releasing

Releases are built, signed with a Developer ID, notarized, and published by
GitHub Actions on tag push. See [RELEASING.md](RELEASING.md) for the full
process and the required repository secrets.

## Contributing

Pull requests are welcome. For anything beyond small fixes, please open an
issue first to discuss what you'd like to change.

## License

[MIT](LICENSE) — free for personal and commercial use.
