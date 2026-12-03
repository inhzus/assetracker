<p align="center">
  <img src="assets/AppIcon.svg" width="128" height="128" alt="Assetracker icon">
</p>

<h1 align="center">Assetracker</h1>

<p align="center">
  A native macOS app for tracking your Chinese stock, ETF and mutual fund holdings, with live profit &amp; loss.
</p>

---

Record what you buy, and Assetracker shows live profit and loss for each holding and your whole portfolio.
Your data stays on your Mac: no account, no server.

## Features

- **Purchases**: enter price and shares, or price and amount paid; the other is calculated.
- **DCA (定投)**: weekly or fortnightly plans that add purchases automatically.
- **Live prices** for A-share stocks and ETFs (SH / SZ / BJ) and off-exchange (场外) funds.
- **P&L** per holding and in total, including day P&L, in a sortable table.
- **P&L calendar** by day, month or year, for the portfolio or one holding.
- **Details panel** with a price chart, your purchase points and average cost.

## Install

Requires macOS 27 or later.

```sh
brew install --cask inhzus/tap/assetracker
```

Or download the zip from [Releases](https://github.com/inhzus/assetracker/releases), unzip it and move
`Assetracker.app` into `/Applications`. Releases aren't notarized, so the first launch may need right-click → Open.

## Getting started

1. Press **⌘N** to add a holding by its code (choose Stock / ETF or Mutual Fund).
2. Record a purchase: the price, plus the shares or the amount you paid.
3. Press **⌘R** any time to refresh prices.

See the [User Guide](docs/USER_GUIDE.md) for DCA plans, the calendar, shortcuts and more.

## Your data

Your portfolio lives in `~/Library/Application Support/Assetracker/portfolio.json`. Copy that file to back it up.

## Disclaimer

Assetracker is a personal bookkeeping tool, not financial advice. Prices come from an unofficial third-party
endpoint (`qt.gtimg.cn`) and may be delayed, incomplete or unavailable. Always check figures against your broker.

---

[User Guide](docs/USER_GUIDE.md) · [Build from source & contribute](DEVELOPMENT.md) · [Apache License 2.0](LICENSE)
