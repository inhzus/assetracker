# Assetracker User Guide

Everything you can do in Assetracker, in detail. For installing the app, see the [README](../README.md).

## Adding a holding

Press ⌘N, or click the **+** toolbar button. Assetracker looks up the code as you type, so you can check the name
before saving.

**Stock / ETF vs Mutual Fund (场外).** Choose the type when you add a holding, because 6-digit codes can
overlap (for example, `000001` is both a Shenzhen stock and a fund). For stocks, the exchange is
inferred from the code and you can override it:

| First digit | Exchange |
| --- | --- |
| 6, 5, 9 | Shanghai (SH) |
| 0, 1, 2, 3 | Shenzhen (SZ) |
| 4, 8 | Beijing (BJ) |

## Recording purchases

Enter the price per share (or unit), then either the number of shares / units or the amount paid (CNY); the other
is calculated for you. Stocks / ETFs start with shares, funds with the amount. To change a purchase, double-click it
in the details panel or right-click → **Edit…**; you can delete it from the same menu.

**Amount** is the money you paid for a purchase, in CNY: amount = price × quantity. Stocks and ETFs are counted in
shares, funds in units. A holding's **cost basis** is the sum of its purchase amounts.

## DCA (定投, dollar-cost averaging)

Add a plan with **DCA…** above a holding's purchases, or ⋯ → **Add DCA…**. Double-click a plan (or right-click it
in **DCA**) to edit, pause or delete it.

- **Schedule**: every week or every other week, on a weekday you choose.
- **Size**: a fixed amount or a fixed number of shares / units.
- **Execution**: due purchases are added automatically at that day's close (or NAV).
- **Holidays**: the plan buys on the next trading day, or skips that period, as you choose.
- **Past start dates**: a start date in the past fills in the purchases since then.
- **Lot rounding**: a fixed amount can round to whole lots of a size you choose (100 shares by default for stocks /
  ETFs): round down to stay within the amount, round to the nearest lot, or spend the exact amount.

## Prices

Prices come live from Tencent's public quote service (`qt.gtimg.cn`):

- A-share stocks and ETFs on the Shanghai, Shenzhen and Beijing exchanges
- Off-exchange (场外) mutual funds, priced at their latest published unit NAV

Prices refresh on launch, whenever holdings change, when you press ⌘R, and automatically every 5 minutes during
A-share trading hours (change this in Settings).

## Holdings and P&L

- **Header**: portfolio totals. Day P&L shows which day it covers; while off-exchange funds are still awaiting
  today's NAV, the previous day's P&L is shown beneath it (matching that day in the calendar).
- **Holdings table**: market value, cost basis, P&L, P&L % and Day P&L per holding. Click a column header to sort;
  right-click the header to show the optional Weight / Cost Basis / Quantity / Avg Cost columns.
- **Details panel** (⌥⌘I, or select a holding): the holding's P&L, a price chart with your purchase points and
  average cost line, and every purchase behind it.
- **P&L calendar**: for the portfolio or one holding, as days of a month, months of a year, or one cell per year
  since the first purchase. Double-click a month or year to open it; browse earlier months or years with ⌘← / ⌘→.
- **Hide amounts** (⇧⌘H, or the eye button next to refresh): blurs money amounts and quantities everywhere,
  e.g. while sharing your screen. Percentages, prices, weights and gain/loss colors stay visible. The choice is
  remembered between launches.

## Keyboard shortcuts and actions

| Action | How |
| --- | --- |
| Add a holding | ⌘N, or the **+** toolbar button |
| Hide / show amounts | ⇧⌘H, or the eye toolbar button |
| Refresh prices | ⌘R. Prices also refresh on launch, whenever holdings change, and on the auto-refresh schedule |
| Settings | ⌘, |
| Show / hide the details panel | ⌥⌘I, or select a holding |
| Edit a purchase | Double-click it in the details panel, or right-click → **Edit…** |
| Add a DCA plan | **DCA…** above a holding's purchases, or ⋯ → **Add DCA…** |
| Edit / pause / delete a DCA plan | Double-click it, or right-click it in **DCA** |
| Previous / next month or year (Calendar) | ⌘← / ⌘→ |
| Sort | Click a column header |
| Show more columns | Right-click the table header |

## Settings

Open **Assetracker ▸ Settings…** (⌘,).

- **General**
  - **Auto refresh**: off, or every 1, 2, 5 (default), 10, 15, 30 or 60 minutes.
  - **Only during trading hours** (on by default): auto refresh only Monday to Friday, 9:15–11:30 and
    13:00–15:05 Beijing time. Exchange holidays aren't skipped. ⌘R works at any time.
  - **Gain / loss colors**: red up, green down (the Chinese convention, default), or green up, red down.
  - **Hide amounts**: the same switch as ⇧⌘H.
- **Data**: where your portfolio file and the market data cache are, with **Show in Finder** for each.

## Your data

Your portfolio is a single JSON file on your Mac; there's no account and no server:

```
~/Library/Application Support/Assetracker/portfolio.json
```

To back up your portfolio, copy that file. To use a different file, set `ASSETRACKER_DATA`:

```sh
open --env ASSETRACKER_DATA=/path/to/portfolio.json /Applications/Assetracker.app
```
