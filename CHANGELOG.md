## 0.2.4

- Use exchange calendars for holidays and early closes. Trim repeated closing
  quotes and keep confirmed closing trades on intraday and five-day charts.
- Hide routine intraday comparison, date and rounding notices. Keep the
  percentage scale guard and add Cellectar Biosciences to the phone demo.
- Respect dated overseas trading windows and adjust the futures example
  for nights before holidays and the final treasury futures trading day.

## 0.2.3

- Keep all ten positions in the embedded mainland order book when bids or
  asks are missing. Show placeholders for missing quotes and incomplete
  totals, and fit rows to the available height in portrait and landscape.
- Add Keheng (sz300340) to the phone example.

## 0.2.2

- Remove the Tencent day trade button from trade statistics. Keep recent
  trades, trade details and the optional Eastmoney comparison.
- Fit five-level totals on narrower screens, size sparse books by the
  available levels, and restore the bond book on leaving landscape.
  Keep the last Hong Kong bid visible below a history notice.
- Remember order book scroll positions separately for each symbol and tab.
- Include English and Simplified Chinese guides for the package, example
  app and commercial support.

## 0.2.1

- Add optional per-widget `locale` to both `TencentStockChartPage` constructors
  and `StockCandlestickChart` with 27 language options. Omitted and
  unsupported locales keep the existing Simplified Chinese UI.
- Localize period tabs, settings, indicators, quote details and trade views.
  Changing the language keeps the current symbol, period and loaded data.
- Use right-to-left controls for Arabic and Hebrew while preserving the
  reading order of financial values and the time axis.
- Switch languages below the symbol selector in the phone demo. Swipe
  the language row or tap the globe to select from the full list.
- Preview all supported languages in the web example using `?locale=`,
  including regional tags such as `fr-CA` and `el-GR`. Bundle font subsets
  for localized labels. Both `nb` and `no` select Norwegian Bokmål.

## 0.2.0

- Require Flutter 3.29 or newer for the color, navigation and widget APIs
  used by the charts. Existing chart constructors remain available.
- Enable network access in the Android release and sandboxed macOS examples.
- Reject mainland and Hong Kong quote snapshots that identify a different
  listing. Keep the independent price series available. Drop non-finite
  candle prices before calculating moving averages, and treat invalid
  volume as missing.

- Align expanded quote details in two scrollable columns, add field
  definitions, and remove the provider and timestamp from this panel.
  Add optional `loadQuoteFundamentals` for mainland financial metrics
  and convertible bond terms, with a live example.

- Add opt-in `showQuoteHeader` to both `TencentStockChartPage` constructors,
  a reusable `StockQuoteHeader`, and tap-to-expand snapshot details.
  The 4-point separator above the period tabs follows `showQuoteHeader`.
  The phone example enables the quote by default and supports
  `--dart-define=SHOW_QUOTE_HEADER=false`.

- Add size and direction pies, checked post-close A-share statistics,
  opt-in Hong Kong depth with dated examples, ETF IOPV, bond session
  handling and full-width mainland index panels.
- Refine monthly labels, add 120-minute bars on supported listings,
  retain the period in landscape and allow a post-session inset.
- Expand the mobile comparison to 33 instruments, with international
  sessions, dated overseas replay, domestic futures, FX and commodity CFDs.

- Add separate embedded order book and trade detail states, a time picker
  for loaded prints, intraday and candle study selectors and a landscape view.
- Support native minute candles on Shanghai and Shenzhen listings, optional
  US after-hours snapshots and minute detail lists for HK and UK stocks.
- Add a mobile symbol picker and a separate SHFE rb2705 example.
- Allow embedded charts to scale custom per-period `referenceHeights`
  with available width. Explicit `height` still takes precedence.

- Refine embedded chart typography, price guides, grid lines, candle colors
  and depth bars. Use compact system digits for intraday scales and the
  trade panel when available.

- Size embedded intraday, five-day and candle charts independently. Align
  price and percentage ticks, add five-minute aggregation for mainland
  stocks and show the coverage of recent trade statistics.
- Add embedded candle navigation, in-chart price labels, numeric price
  and volume averages and MACD bars. Keep touch readouts visible for two
  seconds on release. Add a native Ping An Bank example entry point.

- Add `TencentStockChartPage.embedded` for the period tabs and chart alone, with width-based sizing or a fixed height across periods.

- Remove the standalone quote timestamp and trading date from the intraday side panel. Each trade still shows its execution time.

- Compare live US and UK stock prices and session volumes in a fixed-height row. Keep the plot and trade panel in place when the rounding notice changes.
- Prefer the complete snapshot with the higher share count when feeds disagree within a trading second. Label revised minute volumes and recheck a lagging UK candle once.
- Distinguish an older K-line response from a failed US or UK stock request, keeping verified split information visible.

- Verify missing capital changes on BYD's RMB counter against its HKD counter before calculating unadjusted chart indicators.
- Keep candle labels in place when quote lag changes and avoid new-trade alerts for renumbered trades.
- Accept the UK shortcuts `ukUU`, `ukTW`, `ukSN` and `ukJD`.

- Recognize Hong Kong bonus shares and capitalisation issues and wait for historical corporate actions before drawing MA and MACD on raw weekly and monthly US and Hong Kong charts.
- Keep slower candle, five-day and trade requests alive for up to 14 seconds on the quote page. Stabilize the trade list during pagination and clarify Japanese and Korean quote times.
- Retry trade pagination with a wider overlap when replicas disagree on trades in the same time range.
- Protect mainland, Beijing and Hong Kong quotes against older responses after switching symbols. Show stale candle times and recheck the visible period once without delaying regular updates.
- Vary the opacity of positive volume bars below one logical pixel and show their share of the highest visible volume.
- Check older Hong Kong splits before drawing weekly and monthly indicators, mark ex-dividend dates, and omit five-day averages outside a verified daily range.
- Retain reported percentage moves for US trades below price precision, label verified B-share currencies, use the 15:30 repo close and accept `ukBA`, `ukNG` and `ukAV`.
- Restore the trade reading position across overview and window changes, retry insufficient page overlaps once and keep landscape volume labels visible.

- Preserve expanded trade history across period changes and distinguish post-close Shanghai and Shenzhen volume from daily totals.
- Mark historical Hong Kong closing references and US stock reference quotes on zero-volume days.
- Support the Nasdaq Biotechnology Index (`usNBI`, `us.NBI`) and the UK shortcuts `ukBP` and `ukRR`.
- Display the FTSE 100, FTSE 250 and FTSE AIM All-Share as indices in points. Keep Hong Kong closing reference labels through flat final minutes.
- Keep tiny positive candle volumes visible and separate OHLC values from moving averages in landscape.
- Link to newer five-day history when the intraday view is empty. Add an optional `onSymbolLoaded` callback and keep the Web example URL in sync with the loaded symbol.
- Explain US stock range and 16:00 price differences with the actual feed times and prices.
- Mark flat Hong Kong reference quotes, zero-turnover closing changes and historical zero-volume bars confirmed by five-day data.
- Distinguish UK closing price rounding from larger discrepancies.
- Let users restore moving averages that span long gaps and compress unadjusted candles.
- Bundle common Chinese issuer name characters with the Web example.
- Support nine Hang Seng indices and hide inapplicable turnover on the volatility index. Fit large index levels on narrow screens.
- Separate matching Hong Kong closing totals from individual minutes and show both feed timestamps.
- Flag UK snapshot and daily close conflicts, out-of-range intraday prices and zero-volume reference quotes.
- Keep tiny positive intraday and five-day increments visible without changing the underlying values.
- Mark zero-volume Hong Kong reference quotes in the overview and daily chart. Explain UK closing moves without a volume increase and mainland index levels reported after 15:00.
- Flag gaps of seven calendar days or more in five-day charts and show dated US cash distributions alongside previous close differences.
- Recognize the Dow Jones Industrial Average, S&P 500, Nasdaq Composite and Nasdaq-100 on Tencent, including dotted aliases.
- Identify untraded Hong Kong quotes and out-of-range snapshots. Highlight historical Japanese and Korean quote timestamps.
- Stabilize contradictory UK prices at unchanged timestamps or closing volumes. Explain how snapshot, intraday and daily prices differ.
- Mark isolated candle highs or lows and separate pre-trade references from intraday trades.
- Flag conflicting UK quote units, rounded US and UK percentage scales, Hong Kong range differences and closing volume discrepancies across feeds.
- Make long trade prices readable on narrow screens and bundle Chinese UI glyphs with the Web example.

- Resolve `899050` as the BSE 50 and omit stock average prices for the BSE 50 and Shenzhen 980 indices.
- Keep dates and volumes selectable on unadjusted Tencent candles with missing prices. Restart MA and MACD after missing closes and flag conflicting price ranges without clipping candle bodies.
- Explain rounded intraday prices, identify available history for older symbols and distinguish empty Japanese and Korean lookups from a pending quote.
- Select partially visible candles and keep their crosshairs aligned across all three panes.
- Look up earlier US split events on demand for unadjusted weekly and monthly charts. Retain each historical close's reported precision.
- Recognize mainland government bonds, correct bond averages and flag minute counters that move backwards.
- Keep empty lookup messages stable during refresh, reclaim empty index panels and allow the overview to close while waiting for a new session's quote.
- Show the observed volume range when repeated Japanese or Korean snapshots disagree for the same quote.
- Scale candles and volumes to visible bars and include clipped MA and MACD segments. Keep negative adjusted averages in view.
- Label the price basis and flag gaps of at least 90 calendar days. Improve indicator labels in landscape.
- Clear focus on empty days, omit unreliable repo averages and preserve price direction for rounded quotes.
- Distinguish missing US listings from exchange mismatches and clear stale input errors on edit.
- Retain US minute volume through gaps in prices, break lines at gaps and show years across calendar boundaries. Increase percentage precision for small moves.
- Recognize inactive UK quotes, US preferred shares with hyphenated symbols and Korean codes with a letter suffix.
- Distinguish partial lots from zero trades, handle empty historical trade pages and identify the active stock while editing a new code.
- Add a four-color moving average legend and include visible averages in the Tencent candle price scale.
- Resume a visible candle period after a slow load. Suspend hidden K-line polling and chart notices in the quote overview.
- Show candle volumes and units, scale flat low-price charts to the quote and clear touch focus outside the chart.
- Preserve five-day price precision, filter inactive and pre-open placeholders, and retain US trade sizes when the reported price is below the feed's precision.
- Validate the US listing before showing any feeds, distinguish invalid tickers from network failures, and resolve historical tickers without a current quote.
- Support alphanumeric Tokyo symbols, preserve fractional quote and candle prices, and widen the price axis for long values.
- Show cutoff dates for older quotes and flag inactive listings. Mark reported splits on unadjusted histories and restart MA and MACD at each split.
- Add a market picker and Tencent feeds for Beijing, Hong Kong, US and UK stocks, plus quote snapshots for Japan and South Korea.
- Resolve US ticker suffixes, label delayed quotes, and handle multiple pages of trades within the same second.
- Match intraday axes, hit testing and volume units to the selected market. Keep lunch-session boundaries distinct.
- Refresh the visible Tencent K-line period automatically, catch up when switching to expired periods and reject same-date volume rollbacks.
- Preserve the K-line viewport through rotation and opposite zoom steps. Ignore horizontal-only Ctrl or Command scrolling and dismiss long-press crosshairs on release.
- Align short Tencent candle histories to the right, clear selection in empty space and keep closing prices inside the axis.
- Restore cross-origin access to daily, weekly and monthly candles through Tencent Finance's HTTPS endpoint and add an opt-in Chrome test against live quotes.
- Retry each Tencent candle period independently, label historical quotes and refresh all periods on the first valid minute of a new trading day.
- Omit unreliable average prices and verify rounded three-decimal closing prices against the daily feed.
- Continue trade history from short initial batches and keep the reading position stable while the first page loads.
- Support mouse hover on intraday and five-day charts. Clear touch crosshairs on release and offscreen chart selections after resizing.
- Start Tencent daily, weekly and monthly charts at the latest candle and preserve chart and trade-list positions across tab switches.
- Refresh expanded trades at the top, offer **回到最新** while reading history, and validate short overlapping pages and trading days.
- Load quotes independently, ignore stale responses, and allow retries for the current symbol via `TencentStockChartPage.refreshToken`.
- Add `TencentStockChartPage.normalizeSymbol` for mainland symbols and correct ETF and convertible bond precision, average prices and chart labels.
- Fix line chart hit testing, pan bounds and pinch scaling, and clear stale candlestick selections and callbacks.
- Keep the candlestick, indicator, and volume panes aligned when panning or zooming Tencent K-line charts.
- Use the available chart height and keep order-book prices legible on narrow screens.
- Use Tencent data for five-level order depth, recent trade details, and intraday and five-day volume.
- Expand trade details within the right panel and load older records as the user scrolls.
- Calculate the intraday average from Tencent turnover and volume, and calculate the K-line indicator from close prices.
- Show empty states for missing market data.
- Show feedback for invalid stock codes and supported codes with no available quotes.

## 0.1.2

- Synchronized package metadata and README installation version.
- Updated package repository metadata to `owxo/stock_chart_flutter`.
- Declared supported platforms in `pubspec.yaml`: Android, iOS, Web, macOS, Windows and Linux.
- Added value equality, hash codes and readable `toString` output for chart data models.
- Added root package model tests and corrected the documented example test flow.
- Extracted Tencent quote fetching/parsing into a dedicated data source with request timeout support.
- Split Tencent quote screen painters and right-panel UI into focused part files.
- Removed the default Tencent quote symbol; the quote-style screen now stays empty until a `symbol` is provided.
- Added an example-app symbol input so demo users can load quotes explicitly.
- Added example-app support for initial quote loading from `?symbol=...` URLs.
- Optimized candlestick MA drawing with close-price prefix sums.
- Added chart edge-case widget tests for empty, single-point, flat-price and empty-MA-color scenarios.
- Fixed five-day chart handling for dashed Tencent dates, trading-session axis mapping, five-day grid segmentation and multi-day volume bar width.
- Added project documentation and development-log standards.
- Stopped tracking local `.dart_tool` generated files.
- Added desktop/web-friendly interactions:
  - mouse hover crosshair selection
  - click to select
  - mouse drag to pan
  - `Ctrl/Cmd + mouse wheel` zoom
- Added Flutter example platform runners for Android, iOS, Web, macOS, Windows, Linux.

## 0.1.0

- Initial release.
- Added candlestick chart with pinch zoom, pan, MA overlays and crosshair.
- Added line chart with pinch zoom, pan and crosshair.
