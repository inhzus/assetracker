# Development

How to build, test and work on Assetracker. For user-facing docs, see [README.md](README.md) and the [User Guide](docs/USER_GUIDE.md).

## Prerequisites

- macOS 27 or later
- Swift 6.4 toolchain. The Xcode Command Line Tools are enough (`xcode-select --install`).

The project is a plain Swift package with no third-party dependencies. You can also open
`Package.swift` in Xcode, but the scripts below assume only the Command Line Tools are installed.

## Project layout

```
Package.swift
Sources/
  AssetrackerCore/        # UI-free logic; this is what the tests cover
    DailyPnL.swift        #   per-day earn/loss from daily bars + realtime quotes
    DCA.swift             #   DCA (定投) plans: schedule, due days → lots, DCARunner
    History.swift         #   DayKey dates, daily bars (gtimg kline, eastmoney fund NAV), HistoryBook
    Holding.swift         #   Market / Lot / Holding model, exchange inference, gtimg symbol
    MarketCache.swift     #   SQLite cache for quotes and daily bars
    PnL.swift             #   per-holding and total P&L math
    PortfolioStore.swift  #   JSON persistence (@Observable, @MainActor); format: docs/PORTFOLIO_FORMAT.md
    Quote.swift           #   gtimg quote parsing + fetching, QuoteBook (5-min per-symbol throttle)
    Settings.swift        #   Settings keys, auto-refresh intervals, appearance modes, A-share trading hours
    SQLite.swift          #   thin wrapper over the SDK's SQLite3 module
  Assetracker/            # SwiftUI app (executable target)
    App.swift             #   @main, menu commands (⌘R)
    Views/                #   SettingsView (⌘,), ContentView, holdings table, P&L calendar by month / year / all years (portfolio or per holding), details panel, sheets
Tests/
  AssetrackerCoreTests/   # Swift Testing tests for P&L, quotes, cache, history, daily P&L
scripts/
  bundle.sh               # release build → build/Assetracker.app
  package.sh              # bundle.sh + zip → build/Assetracker-<version>.zip (used by the release workflow)
  make-icon.swift         # SVG → .icns renderer
  test.sh                 # test runner (see below)
assets/
  AppIcon.svg             # app icon source
docs/
  USER_GUIDE.md           # detailed user docs (README is the short landing page)
packaging/homebrew/
  assetracker.rb          # Homebrew cask template, pushed to inhzus/homebrew-tap on release
.github/workflows/        # ci.yml (test + bundle on push/PR), release.yml (tag → release + cask)
```

Put new logic in `AssetrackerCore` when you can, so it stays testable without the UI.

## Build and run

```sh
swift build                 # debug build
swift run Assetracker       # run the bare executable (no .app bundle, no icon)
./scripts/bundle.sh         # release build wrapped as build/Assetracker.app
open build/Assetracker.app
```

To build from source and install:

```sh
git clone https://github.com/inhzus/assetracker.git
cd assetracker
./scripts/bundle.sh
cp -R build/Assetracker.app /Applications/
```

`bundle.sh`:

1. runs `swift build -c release`
2. builds the `.app` directory structure and writes `Info.plist`
3. renders `assets/AppIcon.svg` to `build/AppIcon.icns`, but only when the SVG is newer than the `.icns`
4. ad-hoc codesigns the bundle (`codesign --sign -`)

Bundle ID: `io.zunish.assetracker`. The version comes from `VERSION` (default at the top of `scripts/bundle.sh`);
the build number is the commit count.

To test with a throwaway portfolio instead of your real one:

```sh
open --env ASSETRACKER_DATA=/tmp/test-portfolio.json build/Assetracker.app
```

## Market data sources

Only use Tencent (gtimg) APIs for exchange-traded quotes and history. Don't add other providers (Sina, Eastmoney
k-line, etc.) for stocks/ETFs. The one exception is off-exchange fund NAV history, which Tencent doesn't offer
and which comes from Eastmoney.

- Realtime quotes: `qt.gtimg.cn`.
- Daily k-lines: `https://ifzq.gtimg.cn/appstock/app/fqkline/get?param=<symbol>,day,<from>,<to>,<count>,<qfq|>`.
  Use the `ifzq.gtimg.cn` host. `web.ifzq.gtimg.cn` serves a WAF block page (HTTP 501, HTML) instead of JSON.
- `kline/mkline?param=<symbol>,m1` is 1-minute intraday bars for the current session only, not daily history.

## Market data cache

Backend responses are cached in SQLite at `~/Library/Application Support/Assetracker/cache.sqlite`
(override with `ASSETRACKER_CACHE=/path/to/file.sqlite`). It's safe to delete; it is rebuilt on demand.

- `quotes`: the latest realtime quote per symbol. Each symbol is fetched at most once every 5 minutes,
  including on ⌘R (or once per auto-refresh interval when that is shorter, see Settings). Cached quotes are shown immediately at launch.
- `daily_bars` + `bar_coverage`: daily closes and the date range already fetched per symbol. Past days are
  fetched once; today's partial bar is never stored. Fund NAVs can be published late, so a fund's coverage
  only extends to the last NAV actually received, and the tail is re-checked at most every 5 minutes.

Sources: stocks/ETFs use Tencent `ifzq.gtimg.cn` daily k-lines (unadjusted close, change from forward-adjusted
closes so ex-dividend days aren't losses, falling back to the raw change if the adjusted request fails). Off-exchange funds use `api.fund.eastmoney.com/f10/lsjz`.

Use a throwaway cache along with a throwaway portfolio:

```sh
open -n --env ASSETRACKER_DATA=/tmp/t.json --env ASSETRACKER_CACHE=/tmp/t.sqlite build/Assetracker.app
```

## Tests

```sh
./scripts/test.sh                   # all tests
./scripts/test.sh --filter PnL      # extra args are passed to `swift test`
```

The tests use [Swift Testing](https://developer.apple.com/documentation/testing) (`import Testing`, `@Test`, `#expect`).
Use `scripts/test.sh` rather than plain `swift test`. With only the Command Line Tools installed,
incremental SwiftPM builds forget to load the Swift Testing macro plugin, so the script passes
`libTestingMacros.dylib` explicitly.

## App icon

Edit `assets/AppIcon.svg` and run `bundle.sh` again. `scripts/make-icon.swift` draws the SVG with AppKit at
every iconset size and runs `iconutil`. To get a PNG preview:

```sh
swift scripts/make-icon.swift assets/AppIcon.svg /tmp/AppIcon.icns /tmp/preview.png
```

## Releasing

Bump the `VERSION` default in `scripts/bundle.sh`, commit, then push a version tag:

```sh
git tag v1.2.3 && git push origin v1.2.3
```

The [release workflow](.github/workflows/release.yml) runs the tests, builds and zips the app with
`scripts/package.sh` (the version comes from the tag), publishes a GitHub release with
`Assetracker-<version>.zip`, and pushes `Casks/assetracker.rb` to
[`inhzus/homebrew-tap`](https://github.com/inhzus/homebrew-tap), filled in from `packaging/homebrew/assetracker.rb`.
[CI](.github/workflows/ci.yml) runs the tests and a bundle on every push and pull request. Both use GitHub's
`xcode-27` runner (macOS 27, arm64).

The tap push uses the `TAP_DEPLOY_KEY` repository secret: the private half of an SSH deploy key with write access
on `inhzus/homebrew-tap` (titled "assetracker release workflow" there). Without it the step is skipped. To rotate:

```sh
ssh-keygen -t ed25519 -N "" -C "assetracker release workflow" -f /tmp/tap_key
gh api repos/inhzus/homebrew-tap/keys -f title="assetracker release workflow" -f key="$(cat /tmp/tap_key.pub)" -F read_only=false
gh secret set TAP_DEPLOY_KEY -R inhzus/assetracker < /tmp/tap_key
rm /tmp/tap_key /tmp/tap_key.pub
```

Builds are ad-hoc signed and not notarized; the cask strips the quarantine flag after install.

## Notes and gotchas

- **Use `@StateObject`, not `@State`, for observable models.** The `@State` macro plugin isn't shipped
  with the Command Line Tools, so views use `@StateObject` / `ObservableObject` where state needs a macro.
- **Quote API encoding.** `qt.gtimg.cn` responds in GBK. `GtimgQuoteAPI.decode` decodes as GB18030 (a superset of GBK).
  Stock rows carry `yyyyMMddHHmmss` timestamps; fund (`jj` prefix) rows carry a `yyyy-MM-dd` NAV date.
- **Symbols** are `market.rawValue + code`: `sh600519`, `sz000001`, `bj430047`, `jj110022`.
- **Legacy data folder.** The app was once called "AsseTracker". `PortfolioStore.defaultURL` moves the old
  `Application Support/AsseTracker` folder over once on case-sensitive volumes.
- **Amounts, not shares, are stored.** A `Lot` stores `costPerUnit` and `amount`; `shares` is derived.

## Contributing

1. Branch off `main`.
2. Keep changes focused. Add or update tests in `Tests/AssetrackerCoreTests` for any logic change.
3. Make sure `./scripts/test.sh` passes and `./scripts/bundle.sh` builds.
4. Open a pull request with a short description and, for UI changes, a screenshot.

By contributing, you agree that your contributions are licensed under the [Apache License 2.0](LICENSE).
