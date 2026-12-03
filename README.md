# Assetracker

A macOS app for tracking Chinese stocks / ETFs / off-exchange funds: record buys (cost per unit + total amount) and see per-holding and total P&L, priced live from Tencent's `qt.gtimg.cn` quote API.

Requires **macOS 27** or later.

## Build & run (Command Line Tools only, no Xcode needed)

```sh
./scripts/bundle.sh && open build/Assetracker.app
./scripts/test.sh          # unit tests (Swift Testing)
```

Data lives in `~/Library/Application Support/Assetracker/portfolio.json`
(override with `ASSETRACKER_DATA=/path/file.json`, e.g. `open --env ASSETRACKER_DATA=... build/Assetracker.app`).

## Notes
- **Amount** is the money you spent (CNY); units = amount / cost per unit.
- Pick **Stock / ETF** or **Fund (场外)** when adding: 6-digit codes overlap (e.g. `000001`). Stock exchange is inferred from the code (6/5/9 → SH, 0/1/2/3 → SZ, 4/8 → BJ) and can be overridden.
- Prices refresh on launch, when holdings change, and with ⌘R. Funds use the latest published unit NAV.
- Select a holding to open the inspector (⌥⌘I toggles it). Double-click a buy (or right-click → Edit…) to edit it.
- Click column headers to sort; right-click the header to show Invested / Units / Avg Cost columns.
- The app icon is `assets/AppIcon.svg`; `bundle.sh` renders it to `.icns` via `scripts/make-icon.swift` (AppKit + `iconutil`).
- SwiftUI's `@State` macro plugin isn't shipped with Command Line Tools, so views use `@StateObject`.
