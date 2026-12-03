# Development

How to build, test and work on Assetracker. For user-facing docs, see [README.md](README.md).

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
    Holding.swift         #   Market / Lot / Holding model, exchange inference, gtimg symbol
    PnL.swift             #   per-holding and total P&L math
    PortfolioStore.swift  #   JSON persistence (@Observable, @MainActor)
    Quote.swift           #   gtimg quote parsing + fetching
  Assetracker/            # SwiftUI app (executable target)
    App.swift             #   @main, menu commands (⌘R)
    Views/                #   ContentView, holdings table, inspector, add/edit sheets, formatting
Tests/
  AssetrackerCoreTests/   # Swift Testing tests for P&L and quote parsing
scripts/
  bundle.sh               # release build → build/Assetracker.app
  make-icon.swift         # SVG → .icns renderer
  test.sh                 # test runner (see below)
assets/
  AppIcon.svg             # app icon source
```

Put new logic in `AssetrackerCore` when you can, so it stays testable without the UI.

## Build and run

```sh
swift build                 # debug build
swift run Assetracker       # run the bare executable (no .app bundle, no icon)
./scripts/bundle.sh         # release build wrapped as build/Assetracker.app
open build/Assetracker.app
```

`bundle.sh`:

1. runs `swift build -c release`
2. builds the `.app` directory structure and writes `Info.plist`
3. renders `assets/AppIcon.svg` to `build/AppIcon.icns`, but only when the SVG is newer than the `.icns`
4. ad-hoc codesigns the bundle (`codesign --sign -`)

Bundle ID: `io.zunish.assetracker`. To bump the version, edit `CFBundleShortVersionString` /
`CFBundleVersion` in `scripts/bundle.sh`.

To test with a throwaway portfolio instead of your real one:

```sh
open --env ASSETRACKER_DATA=/tmp/test-portfolio.json build/Assetracker.app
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
