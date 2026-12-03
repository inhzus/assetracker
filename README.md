<p align="center">
  <img src="assets/AppIcon.svg" width="128" height="128" alt="Assetracker icon">
</p>

<h1 align="center">Assetracker</h1>

<p align="center">
  A native macOS app for tracking your Chinese stock, ETF and mutual fund holdings, with live profit &amp; loss.
</p>

---

Assetracker keeps a record of every purchase you make (price and amount paid). It prices your
holdings live from Tencent's public quote service and shows profit and loss for each holding and for
the whole portfolio. Your data stays on your Mac in a single JSON file: there's no account and no server.

## Features

- **Record purchases**: enter the price per share (or unit), then either the number of shares / units or the amount paid (CNY); the other is calculated for you. Stocks / ETFs start with shares, funds with the amount. You can edit or delete a purchase later.
- **DCA (定投, dollar-cost averaging)**: buy every week or every other week on a chosen weekday, by a fixed amount or a fixed number of shares / units. Due purchases are added automatically at that day's close (or NAV). On holidays the plan buys on the next trading day or skips that period, as you choose. A start date in the past fills in the purchases since then. A fixed amount can round to whole lots of a size you choose (100 shares by default for stocks / ETFs): round down to stay within the amount, round to the nearest lot, or spend the exact amount.
- **Live prices** from `qt.gtimg.cn`:
  - A-share stocks and ETFs on the Shanghai, Shenzhen and Beijing exchanges
  - Off-exchange (场外) mutual funds, priced at their latest published unit NAV
- **Profit and loss** for each holding (market value, cost basis, P&L, P&L %, day P&L) and portfolio totals in a header. The header's Day P&L shows which day it covers; while off-exchange funds are still awaiting today's NAV, the previous day's P&L is shown beneath it (matching that day in the calendar).
- **Sortable holdings table** with a per-holding Day P&L column, plus optional Weight / Cost Basis / Quantity / Avg Cost columns.
- **Details panel** with the holding's P&L, a price chart (purchase points and your average cost line) and every purchase behind it.
- **P&L calendar** for the portfolio or one holding: days of a month, months of a year, or one cell per year since
  the first purchase. Double-click a month or year to open it; browse earlier months or years with ⌘← / ⌘→.
- **Code lookup** when adding a holding, so you can check the name before saving.

## Requirements

- macOS 27 or later
- Swift 6.4 toolchain. The Xcode Command Line Tools are enough; you don't need full Xcode.

## Install

With [Homebrew](https://brew.sh):

```sh
brew install --cask inhzus/tap/assetracker
```

Or download the zip from [Releases](https://github.com/inhzus/assetracker/releases), unzip it and move
`Assetracker.app` into `/Applications`. Releases aren't notarized, so the first launch may need right-click → Open
(the Homebrew cask clears the quarantine flag for you).

To build from source:

```sh
git clone https://github.com/inhzus/assetracker.git
cd assetracker
./scripts/bundle.sh
open build/Assetracker.app
```

To install it, drag `build/Assetracker.app` into `/Applications`.

## Usage

| Action | How |
| --- | --- |
| Add a holding | ⌘N, or the **+** toolbar button |
| Refresh prices | ⌘R. Prices also refresh on launch and whenever holdings change |
| Show / hide the details panel | ⌥⌘I, or select a holding |
| Edit a purchase | Double-click it in the details panel, or right-click → **Edit…** |
| Add a DCA plan | **DCA…** above a holding's purchases, or ⋯ → **Add DCA…** |
| Edit / pause / delete a DCA plan | Double-click it, or right-click it in **DCA** |
| Previous / next month or year (Calendar) | ⌘← / ⌘→ |
| Sort | Click a column header |
| Show more columns | Right-click the table header |

**Stock / ETF vs Mutual Fund (场外).** Choose the type when you add a holding, because 6-digit codes can
overlap (for example, `000001` is both a Shenzhen stock and a fund). For stocks, the exchange is
inferred from the code and you can override it:

| First digit | Exchange |
| --- | --- |
| 6, 5, 9 | Shanghai (SH) |
| 0, 1, 2, 3 | Shenzhen (SZ) |
| 4, 8 | Beijing (BJ) |

**Amount** is the money you paid for a purchase, in CNY: amount = price × quantity. Stocks and ETFs are counted in shares, funds in units. A holding's **cost basis** is the sum of its purchase amounts.

## Your data

Your portfolio is stored at:

```
~/Library/Application Support/Assetracker/portfolio.json
```

To use a different file, set `ASSETRACKER_DATA`:

```sh
open --env ASSETRACKER_DATA=/path/to/portfolio.json build/Assetracker.app
```

To back up your portfolio, copy that file.

## Disclaimer

Assetracker is a personal bookkeeping tool, not financial advice. Prices come from an unofficial
third-party endpoint (`qt.gtimg.cn`). They may be delayed, incomplete or unavailable, and the endpoint
could change without notice. Always check figures against your broker.

## Contributing

To build, test and work on the code, see [DEVELOPMENT.md](DEVELOPMENT.md).

## License

Licensed under the [Apache License, Version 2.0](LICENSE).
