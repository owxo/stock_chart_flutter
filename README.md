# stock_chart_flutter

**English** · [简体中文](README.zh-CN.md)

Build interactive candlestick, intraday and line charts in Flutter. Plot your
own data offline, or embed a quote screen with period tabs, market depth and
trade details. Each chart can use its own language.

[Installation](#installation) · [Quick start](#quick-start) · [Chart language](#chart-language) · [Phone example](#phone-example) · [Markets](#symbols-and-markets) · [Support](#commercial-support)

## Choose a chart

| What you want to show | Widget | Data source |
| --- | --- | --- |
| Candles, volume and moving averages | `StockCandlestickChart` | Your `List<CandleData>` |
| A line chart of prices over time | `StockLineChart` | Your `List<LinePoint>` |
| A full quote screen with intraday, five-day and candlestick views | `TencentStockChartPage` | Tencent Finance |
| Period tabs and charts inside your own screen | `TencentStockChartPage.embedded` | Tencent Finance |

Drag to pan, pinch to zoom, or hold Ctrl or Command while scrolling. Long
press, click or hover to inspect a value with the crosshair. The standalone
charts expose the selection through `onSelected`.

The package uses Flutter widgets and painters on Android, iOS, web, macOS,
Windows and Linux. Quote availability, trading sessions and delays vary by
market and instrument.

## Installation

Use Flutter 3.29 or later. Add the package to `pubspec.yaml` and run
`flutter pub get`. If you are upgrading from 0.1.x, update the version
constraint. Existing chart constructors still work.

```yaml
dependencies:
  stock_chart_flutter: ^0.2.4
```

For network quotes, declare `android.permission.INTERNET` in the Android
app's main manifest. Sandboxed macOS apps need
`com.apple.security.network.client` in both DebugProfile and Release
entitlements.

## Quick start

### Plot your own candles

Paste this example into `lib/main.dart` and run `flutter run`. It uses local
prices and sets the chart labels to English.

```dart
import 'package:flutter/material.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

void main() {
  final candles = [
    CandleData(
      time: DateTime(2026, 1, 5),
      open: 10, high: 12, low: 9, close: 11, volume: 12000,
    ),
    CandleData(
      time: DateTime(2026, 1, 6),
      open: 11, high: 13, low: 10, close: 12, volume: 15000,
    ),
    CandleData(
      time: DateTime(2026, 1, 7),
      open: 12, high: 13, low: 10, close: 11, volume: 9000,
    ),
  ];

  runApp(MaterialApp(
    home: Scaffold(
      body: SafeArea(
        child: StockCandlestickChart(
          data: candles,
          locale: const Locale('en'),
          maPeriods: const [2, 3],
          onSelected: (candle) => debugPrint(candle?.close.toString()),
        ),
      ),
    ),
  ));
}
```

### Plot a time series

To draw a line chart, replace the `StockCandlestickChart` widget above with
this widget. Both charts pass `null` to the callback when the selection clears.

```dart
StockLineChart(
  data: [
    LinePoint(time: DateTime(2026, 1, 5, 9, 30), value: 10.2),
    LinePoint(time: DateTime(2026, 1, 5, 9, 31), value: 10.4),
  ],
  onSelected: (point) => debugPrint(point?.value.toString()),
)
```

### Load a quote

Use `TencentStockChartPage` as a screen. It starts empty if you omit
`symbol` and requests quotes once you supply a code.

```dart
const TencentStockChartPage(
  symbol: 'sz001896',
  locale: Locale('en'),
  autoRefreshSeconds: 3,
)
```

Use the embedded constructor inside a parent with a bounded width, for
example between your quote header and a news feed.

```dart
const TencentStockChartPage.embedded(
  symbol: 'sz000001',
  locale: Locale('en'),
)
```

## Chart language

The default is **Simplified Chinese**. Pass `locale: const Locale('en')` for
English. Both `TencentStockChartPage` constructors and
`StockCandlestickChart` accept a Flutter `Locale`. No localization delegate
or global configuration is required.

To follow the language of the host app, pass
`locale: Localizations.localeOf(context)` in the widget's build method.
Switching languages keeps the current symbol, period and chart state without
reloading quotes. You can mix languages on the same screen.

```dart
const englishChart = TencentStockChartPage.embedded(
  symbol: 'sz000001',
  locale: Locale('en'),
  showQuoteHeader: true,
);

const traditionalChart = TencentStockChartPage(
  symbol: 'hk00700',
  locale: Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
);
```

### Supported languages

| Locale | Built-in chart text |
| --- | --- |
| Omitted, `null`, `zh`, `zh-Hans`, or unsupported | Simplified Chinese |
| `zh-Hant`, `zh-TW`, `zh-HK`, `zh-MO` | Traditional Chinese |
| `en`, including regional variants such as `Locale('en', 'GB')` | English |
| `ja`, including `Locale('ja', 'JP')` | Japanese |
| `ko`, including `Locale('ko', 'KR')` | Korean |
| `es` | Spanish |
| `pt` | Portuguese (Brazilian terminology) |
| `it` | Italian |
| `fr` | French |
| `de` | German |
| `nl` | Dutch |
| `ru` | Russian |
| `id` | Indonesian |
| `ms` | Malay |
| `vi` | Vietnamese |
| `th` | Thai |
| `ar` | Arabic |
| `hi` | Hindi |
| `tr` | Turkish |
| `pl` | Polish |
| `he` | Hebrew |
| `sv` | Swedish |
| `da` | Danish |
| `nb` or `no` | Norwegian Bokmål |
| `fi` | Finnish |
| `cs` | Czech |
| `el` | Greek |

Regional tags use their base language. For example, `Locale('sv', 'SE')`
selects Swedish, and both `Locale('nb', 'NO')` and `Locale('no', 'NO')` select
Norwegian Bokmål. For Chinese, an explicit script takes precedence over the
region. Arabic and Hebrew menus and tabs read right to left. The time axis
still advances to the right, and prices, signed changes and percentages
keep their left-to-right order.

The chart translates tabs, settings, indicator menus, quote details,
trade views and status messages. Chinese, Japanese and Korean use local
units in powers of 10,000. Other languages use K, M, B and T. The chart
preserves symbols, issuer names, provider text, labels from your app,
market times and price precision.

In the [web example](example/README.md), append
`?symbol=sz000001&embedded=1&showQuoteHeader=1&locale=en` to preview the
English chart. The [phone example](#phone-example) lets you try all 27
languages without restarting the app.

## Quote header and embedded chart options

To add the current quote above the tabs, set `showQuoteHeader` on either
constructor. Omit the parameter or pass `false` to keep the original layout.

```dart
const TencentStockChartPage.embedded(
  symbol: 'sz000001',
  locale: Locale('en'),
  showQuoteHeader: true,
)
```

Tap the header to open **Quote details**. The two-column panel scrolls when
space is limited. Tap a field with a question mark to read its definition.
Tap the header again or tap the dimmed chart to dismiss the panel. The
quote uses the current snapshot across all periods, including when viewing
a historical candle. The panel omits the quote provider and timestamp.
Unavailable fields show `--`.

Both constructors accept an optional `loadQuoteFundamentals` callback.
It receives the symbol, trading day and last price when the panel opens.
Return a `QuoteFundamentals` for mainland equities or supply its
`convertibleBond` field for convertible bonds. For a working implementation,
see [the example loader](example/lib/quote_fundamentals.dart). Only the
example opts into these additional Eastmoney requests.

The embedded header adds 74 logical pixels above the chart, including
a 4-pixel light grey gap below the 70-pixel quote. Setting
`showQuoteHeader: false` removes both the quote and the gap. Both `height`
and `referenceHeights` describe the chart and tabs alone. A constrained
parent can still limit the combined size. The separate landscape toolbar
keeps its own quote. Try `?symbol=sz000001&embedded=1&showQuoteHeader=1&locale=en`
in the web example.

The preferred height includes the 36-pixel tab bar. The three ratios
are based on a 390-point-wide iPhone 12 in portrait.

| Mainland stock view | Preferred height |
| --- | --- |
| Intraday with depth or trade details | `width * 517 / 390` |
| Five trading days | `width * 445 / 390` |
| Daily, weekly or monthly candles | `width * 561 / 390` |

Additional quote rows above the tabs can reduce the available space.
For example, with an extra 30-point row at the reference width, pass
`referenceHeights: (intraday: 487, fiveDay: 445, candles: 531)` to
`TencentStockChartPage.embedded`. These heights scale with width.
The phone example uses the header layouts observed for the sample stocks.
In a host app, use the space available around your own headers.
For a row shown only when post-close minutes are present, pass
`postSessionInset: 30`. The Ping An example then uses 487, 445 and 531
points at width 390. An explicit height always takes precedence.

To keep the following content stationary, pass `height: 517` for all periods. This overrides `referenceHeights`. Parent constraints still
apply. A vertical list or a non-expanded column child allows the chart
to choose its height. Try `?symbol=sz000001&embedded=1&locale=en` in the web example.

## Phone example

Run `flutter run --release -t lib/phone_comparison.dart` in `example/`
to open the embedded chart for Ping An Bank on a connected phone.
The phone entry point enables the header by default. Pass
`--dart-define=SHOW_QUOTE_HEADER=false` to hide it across data sources.

The phone example starts in Simplified Chinese. Tap the globe below the
symbol selector and choose **English** to follow the labels in this guide.
You can also swipe the language row. The app keeps the current symbol
and period when you change languages, and keeps the language when you
switch instruments.

Use **Symbols** to choose among 35 instruments. The default stock view
uses Tencent quotes. Tap or hold to inspect a point. The expanded view
retains the current symbol and offers a collapsible instrument list.

- Mainland stocks keep five bid and five ask positions whenever at least
  one quote is available. `--` marks a missing quote or an incomplete
  side's total. The balance bar turns gray if either side is incomplete.
- **Trades → Details** keeps the pie chart visible. **Depth → Details** keeps
  the best bid and ask. **View trades** opens the trade list. Pause
  the list and tap **Trade time** to jump to a loaded minute.
- **Size** groups positive reported buy and sell volume at 500, 100 and
  10 lots or the equivalent in shares. **Side** counts records, including
  neutral and unknown directions. Tap the heading for coverage. After
  close, eligible A shares offer **Eastmoney day trades**, checked against
  the Tencent closing snapshot. The trade list keeps its recent Tencent
  records. Grouped prints can miss individual prices.
- Tap **Volume** to choose volume, MACDFS or both. **Chart settings** can
  restore available post-close points. The price and volume panes share
  the clock. Tap **MA** or either lower label to change candle studies.
  **More** provides 1, 5, 15, 30, 60 and 120 minute candles where
  available on Shanghai and Shenzhen listings.
- Hong Kong and UK minute lists offer **Active** and **All**. The
  three Hong Kong stocks include dated **View depth sample** screens with
  ten levels of market depth recorded from Tonghuashun on the comparison
  phone. These samples are static and have their own timestamps.
  Supply `hongKongDepth` for a matching symbol from an entitled feed.
  `HongKongDepth.tryLongbridge` validates a depth response supplied by
  the host. The library holds no provider credentials.
- ETFs can show IOPV and premium when the fields are present. Convertible
  and treasury bonds use separate price precision and trading hours.
  Embedded mainland indices use the whole width for the price plot.
  Set `supplementBeijingAverage: true` to request missing BJ 920-series
  minute averages from Eastmoney. An average appears only after checking
  the original security, session, previous close, time and price.
- In the phone example, **Regular** on Apple and Tesla opens a session
  menu. Yahoo Finance supplies the extended charts, Toyota, Samsung and
  Nikkei 225. Optional `dart tool/prepare_overseas.dart` in `example/`
  saves dated responses before building. On network failure, the chart
  identifies a local replay and offers a retry. The generated responses
  are ignored by Git.
- Eastmoney provides domestic futures snapshots and Sina supplies charts
  for rb2705, IF2701, au2702 and T2703. Tap a minute to focus it or
  expand the book. Contracts do not roll automatically. The three FX
  pairs and four international commodity CFDs use Sina data. A CFD can
  differ from the underlying spot or continuous futures price. Each feed
  may be delayed. Daily bars are aggregated for weekly and monthly
  views on the separate Yahoo and Sina charts.

Embedded intraday charts use a black price line and an orange average.
Grid lines and dashed price guides are half a logical pixel wide. The
price line, average and crosshair are one logical pixel wide. The chart
uses DIN Alternate for intraday axis and trade digits on iOS and falls
back to the platform font where unavailable.

## Symbols and markets

The web example starts empty. Enter a code or open a URL such as
`http://localhost:62436/?symbol=sz001896&locale=en`. Use the port printed by Flutter.
The app and the quote screen infer
the exchange for common six-digit mainland stock, ETF, government bond and
convertible bond codes. For example, `019775` resolves to `sh019775`.
Bare `110xxx` codes default to Shanghai. Include the exchange for ambiguous
codes such as `sh000001` or Shenzhen bonds in the overlapping range.

Use **Market** to open a sample stock, or paste a code into the search field
or the `symbol` URL parameter. The same codes work with
`TencentStockChartPage(symbol: 'usAAPL', locale: Locale('en'))`. While you edit the code, the
search field identifies the stock still on screen. Submit to switch stocks.
The Web example replaces the `symbol` query parameter after the first
successful load. Refreshing or sharing the URL opens the selected ticker.
Drafts and rejected searches leave the link unchanged. Clearing the field
with the clear button removes the parameter. To handle selection in your own
app, pass `onSymbolLoaded: (code) => debugPrint(code)` to
`TencentStockChartPage`. The callback receives the normalized input once
per selection, including when only history is available.

| Market | Example codes | Views available on the tested Tencent feeds |
| --- | --- | --- |
| Shanghai, Shenzhen | `sh601398`, `sz000001` | Intraday, five days, daily/weekly/monthly candles, five levels and trades |
| Beijing | `bj920982`, `920982` | Intraday, five days, daily/weekly/monthly candles, five levels and trades |
| Hong Kong | `hk00700`, `hk700` | Quote, intraday, five days and daily/weekly/monthly candles |
| Hong Kong indices | `hkHSI`, `hkHSTECH`, `hkHSCEI`, `hkHSCCI`, `hkHSF`, `hkHSU`, `hkHSP`, `hkHSC`, `hkVHSI` | Index points, intraday, five days and daily/weekly/monthly candles |
| United States | `usAAPL`, `usKO.N`, `usBRK.B`, `usBAC-L.N`, `usJPM-M` | Delayed quote, intraday, five days, daily/weekly/monthly candles, top of book and trades |
| US indices | `usDJI`, `usINX`, `usIXIC`, `usNDX`, `usNBI` | Index points, intraday, five days and daily/weekly/monthly candles |
| United Kingdom | `ukHSBA`, `ukAZN`, `ukBP.`, `ukRR.` | Quote, intraday, daily/weekly/monthly candles and available bid/ask |
| UK indices | `ukUKX`, `ukMCX`, `ukAXX` | FTSE 100, FTSE 250 and FTSE AIM All-Share in points, intraday and daily/weekly/monthly candles |
| Japan, South Korea | `jp7203`, `jp285A`, `kr005930`, `kr00088K` | Latest quote, change, OHLC, previous close, volume and daily range |

### Market coverage

Enter `899050` or `bj899050` for the BSE 50 index. A supplied exchange
prefix takes precedence. The BSE 50 and Shenzhen `980` indices show
index levels, volume and available trades without a stock average line.
The five US indices also accept dotted aliases such as `us.DJI` and `us.NBI`. Each is
checked against the index identifier in the response. The chart skips
stock trade, depth, average price and corporate action lookups for these indices.
The Nasdaq Biotechnology Index has no usable volume on this feed, so its
charts omit the volume pane. The UK shortcuts `ukBP`, `ukRR`, `ukBA`, `ukNG`, `ukAV`,
`ukUU`, `ukTW`, `ukSN` and `ukJD`
resolve to their respective tickers with a trailing period.

Hong Kong indices use points for prices. Turnover is in HKD on the
charts and units of HKD 10,000 on the overview. The Hang Seng Volatility
Index (`hkVHSI`) omits turnover throughout. An isolated late quote
keeps its timestamp and level. Its minute turnover is unavailable across
a gap in the feed. When the 16:00 five-day close and a later intraday
update have the same price, ending counter and 15:59 baseline, the chart
shows both timestamps. Select the final point for the closing interval
total, which is excluded from minute bars and their scale.
For Hong Kong stocks, a closing reference quote can carry over from earlier
minutes without further changes in volume or turnover. The quote strip and
overview identify that price even when the last two minutes are flat.
The three UK indices omit share volume, depth and zero-trade warnings.
The five-day view flags the longest interval between
adjacent dates if it spans at least seven calendar days.

### Symbol validation and retries

For a short US ticker, the quote response supplies the listing suffix used
to load candles and trades, even when only historical data is available.
An explicit US venue must match the returned listing. A rejected code clears
the chart and trades. Use an explicit prefix outside mainland China.
For instance, `kr000660` and `000660` refer to different listings.
Tap the quote strip where available to see the full quote. Prices retain
the feed's units, including GBX (pence) for London stocks quoted in pence.
Quote times are shown as supplied by Tencent. Japanese and Korean
snapshots flag the missing time zone and potential delay. International stock volumes
are in shares. Available fields and delays vary by instrument. A single
snapshot does not provide enough data for an intraday or historical chart.

```dart
// Increment refreshToken in the parent widget's state to retry a load.
Widget buildQuotes(int refreshToken) {
  final symbol = TencentStockChartPage.normalizeSymbol('510300'); // sh510300
  return TencentStockChartPage(
    symbol: symbol,
    locale: const Locale('en'),
    refreshToken: refreshToken,
  );
}
```

## Refresh and retry behavior

Select **Retry** or submit the same code again to retry a failed load. A slow
monthly response does not delay other charts or intraday updates. Daily,
weekly and monthly charts open at the latest candle and remember their
positions when you switch tabs. Each period uses its own feed. If that feed
fails, the chart offers a retry and dates any retained candles. A partial
month of daily quotes cannot replace a monthly candle.

On the quote page a candle, five-day or recent trades request that takes
more than eight seconds shows a loading notice. The page waits up to
14 seconds for the same request. Other feeds continue updating. When
scrolling the expanded trade list, the footer keeps its height while the
next page loads and scrolling stops at the last loaded trade.
When using `TencentQuoteDataSource` directly, set `historyTimeout` to give
candles, five-day charts and trade pages a separate deadline. It defaults
to the data source's `timeout`.

For markets with history, the screen loads all three periods on entry, on a manual reload and on the
first valid minute of a new trading day. The visible K-line period then
refreshes every `max(15, autoRefreshSeconds)` seconds while the screen is
open, including outside trading hours. Returning to an expired period
refreshes it immediately. A rounded weekly or monthly close can also trigger
a daily request to verify the price. The chart keeps the last good data
while loading and rejects older responses and same-date volume rollbacks.
If a request outlasts its refresh interval, the visible period catches up
when that request finishes. Opening the quote overview suspends chart
polling and hides chart notices. The overview keeps receiving quotes.
Closing it refreshes any expired visible period. The overview can still
be closed while waiting for a new session's first quote.

For mainland, Beijing and Hong Kong listings, the page compares fresh
responses with the last accepted data for up to eight recently viewed
symbols. Switching away and back keeps older quotes from overwriting
newer data for the same trading day and period. The page shows the time
of any retained candle. During a trading session it also flags a candle
quote that was at least 15 seconds old on arrival. Either notice triggers
one additional check of the visible period after two seconds. This leaves
the regular refresh schedule intact. A quiet stock can have an old quote.
When the last candle has a matching quote timestamp, the timestamp and
any delay notice share a fixed-height row so the crosshair stays in place.

## Candlesticks and indicators

The volume pane shows the selected candle's quantity or the rightmost
visible candle's quantity. When browsing history without a selection, a
date identifies that candle. Tencent reports STAR Market, Hong Kong, US
and UK stock volumes in shares, and other mainland and Beijing
candle volumes in lots. Intraday STAR volumes are converted to lots.
Positive volumes below one logical pixel use a one-pixel mark that darkens
as volume grows. The readout also shows the percentage of the highest
visible volume for these bars. Zero and missing
volumes stay blank. The price pane reserves space for the selected candle's
OHLC values even on short landscape screens.

The Tencent candle view labels MA5, MA10, MA20 and MA30 in distinct colors.
Zooming fits the visible averages and candles to the price scale, including
negative adjusted values. Fully offscreen bars no longer affect the price
or volume scale. The legend identifies the price basis returned for each
period. If adjacent bars are at least 90 calendar days apart, a notice
shows the longest gap. Indicators use the records actually supplied.
On the Tencent screen an unadjusted moving average can span a gap of 90 days
or more and compress the visible candles into less than a tenth of the price
range. The legend lets you show or hide those averages. They start hidden
when the visible candles lie after the gap. The original readings and
indicator calculations stay intact.
The visible part of a clipped candle remains selectable in all three panes.
Short histories align to the right. Empty space clears the selection, and
the closing price stays in the price axis. Drag to pan, pinch to zoom or
hold Ctrl or Command while scrolling vertically. Rotating back restores the
previous reading position. Moving outside the chart or lifting a long
press dismisses the crosshair.

### Adjustments and corporate actions

Web builds request forward-adjusted candles from Tencent Finance over HTTPS.
When Tencent only supplies raw candles with a reported stock split or
reverse split, the chart keeps the original prices and displays the event
date and terms. MA and MACD restart at the first bar ending on or after
each such event. The same rule applies to explicit bonus shares and
capitalisation issues in Hong Kong distribution records. Cash dividends
and subscription rights alone leave the indicators unchanged.
For BYD's RMB counter (`hk81211`), raw daily, weekly and monthly charts
also check the HKD counter (`hk01211`) for missing capital changes on
verified common trading dates. The RMB counter supplies its own prices,
volume, currency and cash distributions.
Opening a raw US or Hong Kong stock chart in
weekly or monthly mode can trigger
dated requests for earlier daily events beyond the latest 320 sessions.
Candles and volume remain visible while the chart verifies the history.
It displays MA and MACD only after the check covers the plotted period.
The chart caches confirmed events for the current listing and offers a
retry if the lookup fails.
Inactive quotes have no current price, and a positive historical reference
price may be available in the quote details.

### Comparing snapshots and charts

Intraday charts omit the snapshot comparison, rounding message and routine
date reminder. The quote header keeps the reported percentage. A rounding
conflict still hides the intraday percentage scale. On unadjusted US and UK
candles, tap or hover over the comparison row for the snapshot and the
daily quote attached to the candle response, even on weekly and monthly charts.

### Trading calendars

The chart uses exchange-local dates, including US and UK daylight saving
time. Mainland China, Beijing, Hong Kong, Tokyo and Seoul use annual
exceptions for 2024–2027. US and UK rules were checked for 2024–2028.
Outside those years recurring rules still apply. New ad hoc closures need
a calendar update. The app does not download a holiday list at runtime.

On a short session, the intraday and five-day charts omit repeated closing
quotes. New auction trades and counter corrections remain visible. A US
closing print reported one minute late is included in the closing minute
only when a matching snapshot confirms the time, price and cumulative
volume. In the embedded chart, use **Chart settings** to restore the
original timeline. Select **usCLRB.OQ** in the phone example to inspect
Cellectar Biosciences. Exchange holidays do not override FX or CFD feeds.

### Quote updates

If two snapshots for the same listing, currency and status have the same
timestamp during continuous trading, the larger daily share count wins.
The price and order book stay together. A later timestamp can still carry
a corrected volume. US symbols are checked against the exchange suffix
returned by Tencent. US candles keep their normal refresh schedule.
If a US or UK stock refresh returns an earlier candle or a lower total
for the same candle, the chart labels the rollback and keeps the newer
series. Verified split information remains visible.

For UK stocks, if the independent snapshot
still shows a different price and a higher daily volume at the same or a
later time, the visible period gets one extra check after two seconds.
If a regular refresh is due within the next two seconds, the chart waits
for it. An extra check leaves the regular schedule unchanged.

If either feed revises a minute counter downward or reallocates trades
across a minute boundary, the volume pane and the affected
readings display **Revised**. A corrected zero remains visible.
The chart keeps the amounts from the latest response,
including new trades reported alongside a correction.

If UK snapshots for the same lookup alternate between GBP and GBX, the
summary flags the difference. Details list the observed units and keep
the accepted snapshot's price in its original unit.

UK snapshots that disagree on price at the same timestamp, volume, status
and currency retain the first price and show the other reading in the
overview. After the 16:30 UK session close, conflicting closes for the
same candle date, volume and adjustment basis are flagged and the first
complete candle stays on screen. A new trading date or increasing volume
can advance the candle. The initial value can differ across separate lookups.
The page also compares the snapshot's previous close to the preceding
unadjusted daily candle, and the 16:30 minute price to a same-volume
snapshot. Each source keeps its own price.
When UK closes have different precision, the chart distinguishes a difference
within half a unit of the coarser last digit from a larger price discrepancy.

## Web access and live tests

If your site restricts outbound requests with a Content Security Policy,
include `https://proxy.finance.qq.com`, `https://ifzq.gtimg.cn`,
`https://web.ifzq.gtimg.cn` and `https://qt.gtimg.cn` in `connect-src`.
The last endpoint supplies alphanumeric Japanese and Korean tickers. The display uses
the English issuer name when available and the listing code otherwise.
If you enable the example financial details loader, also allow
`https://datacenter-web.eastmoney.com`. Third-party data access and usage
are subject to the respective providers' terms. The package does not
include a market data subscription.

Run the optional live check in Chrome to verify browser access to all three
candle periods, automatic refresh and switching between fresh and expired
tabs. It defaults to `sh600276` and accepts a different stock via
`--dart-define=TENCENT_SYMBOL=sz000333`.

```sh
flutter test --platform chrome test/live/tencent_kline_web.dart
flutter test --platform chrome test/live/tencent_markets_web.dart
flutter test --platform chrome test/live/tencent_market_edges_web.dart
flutter test --platform chrome test/live/tencent_averages_web.dart
flutter test --platform chrome test/live/tencent_viewport_web.dart
flutter test --platform chrome test/live/tencent_quote_precision_web.dart
flutter test --platform chrome test/live/tencent_edge_hit_web.dart
flutter test --platform chrome test/live/tencent_old_splits_web.dart
flutter test --platform chrome test/live/tencent_bond_web.dart
flutter test --platform chrome test/live/tencent_indices_web.dart test/live/tencent_candle_integrity_web.dart test/live/tencent_quote_states_web.dart
flutter test --platform chrome test/live/tencent_currency_rounding_web.dart test/live/tencent_session_notices_web.dart test/live/tencent_trade_panel_web.dart
flutter test --platform chrome test/live/tencent_hk_reference_web.dart test/live/tencent_us_index_web.dart test/live/tencent_overview_history_web.dart
```

## Intraday and five-day charts

Hover over intraday or five-day charts to inspect prices and volume. On
touchscreens, release your finger to clear the crosshair. Resizing a chart
clears a selection that moves outside the visible range. Moving into an empty
day on the five-day chart clears both the price and volume crosshairs.
If a cumulative volume counter falls within a continuous session, the
crosshair identifies the correction and marks that minute's volume unavailable.
The average price calculation uses ten bonds per lot for supported mainland
government, policy bank and convertible bonds.
Shanghai and Shenzhen bond repos omit the average line because the reported
amount represents principal. When the displayed price change rounds to zero
but the reported percentage is nonzero, the quote uses that percentage for
direction and flags the limited precision in the details.
If the last and previous close round to the same price despite a reported
move, the intraday chart hides its percentage scale.
For US and UK quotes this also applies when the displayed prices differ
and rounding can explain a mismatch with the reported percentage.
The quote bar keeps the provider's percentage. For active US stocks with
positive volume and a last price rounded to zero, the quote bar and overview
retain a separately reported nonzero percentage and flag the limited price precision.
Shanghai and Shenzhen B shares show USD and HKD respectively when the
symbol, security type and currency agree.
When only history is available, the intraday view gives the last candle date.
If five-day history extends further, the view shows both end dates and a
**View 5D** shortcut to the newer series.
An empty Japanese or Korean lookup shows a single message with a retry action.

### Historical quotes and missing data

Historical quotes show the full cutoff date. The screen omits unreliable
intraday averages, pre-open zero-volume placeholders, zero prices and
flat zero-volume placeholders for inactive listings, including UK listings
whose status arrives in a separate snapshot. Gaps in prices break the
line. Valid US volume increments remain selectable even when a price is
unavailable. Five-day crosshairs retain the precision of each minute and
show the year when sessions span multiple years. Percentage ticks gain
precision for small moves. Flat charts scale to the
instrument's price, including sub-cent quotes. A selected historical candle
keeps its reported closing precision. A more precise daily close may appear
alongside it when the date and adjustment basis match and the difference
fits within half a rounding unit. For instruments quoted to three decimal
places, the screen also flags limited precision on the latest daily candle.

In unadjusted Tencent candles, zero prices are shown as unavailable.
When the only price is a high or a low, a short neutral mark shows its level.
Dates and volumes remain selectable. A missing close interrupts moving
averages and MACD until a new run of valid closes starts. Adjusted prices
can still cross zero. If the reported open or close falls outside the
reported range, the chart flags the conflict and scales to all available
prices while preserving the original values.

## Order book and trades

On markets with trade details, the Tencent screen shows the latest four
trades below the available order depth. The panel keeps the time on each
trade and omits separate rows for the quote timestamp and trading date.
Select **Details** to expand the
trade list in the right panel and scroll to load older records from the same
trading session. A positive-size US trade reported with a zero price keeps
its time, size and side. Its unavailable price appears as **—**.
Mainland prints with positive turnover and a zero lot count display
`<1 lot`. An empty first page leaves any current preview intact.
Narrow panels give long prices more room. After the full US trade sequence
loads, the expanded panel flags a total that differs from the matching
snapshot and 16:00 minute counter.

The list updates automatically at the top. Renumbering an unchanged
batch does not announce a trade. Identical prints within the same second
count as new when the feed shows that the leading run has grown. While you read
older trades, **Latest** appears when new trades arrive. Select it or scroll
back to the top to see them. This also works while the first full page of
trades is loading. Switching chart periods and returning to the intraday
tab preserves the expanded list's scroll position, including partial rows.
The same applies when closing the quote overview or restoring the window size.
If consecutive pages lack five matching trades, the chart requests a wider
overlap once, even if the timestamps overlap. It checks the trading date
and repeated trade fields before joining the pages.
Select **Details** again to restore the previous right-panel
tab. A new session clears previous-session details. The first valid minute
of the new session triggers a refresh of all three candle periods.
Mainland indices use the full chart width once both depth and trade
responses confirm there is nothing to show in the side panel.

### Reference prices and closing data

When a session has later trades, a gray line separates leading zero-volume,
zero-turnover references from the first trade. Hong Kong charts mark both
flat and changing quotes as references when volume and turnover stay at zero.
The daily crosshair also identifies historical zero-volume bars confirmed
by the five-day data. When the closing quote changes with no increase in either
counter, the quote strip marks it as a reference. Historical Hong Kong daily
bars carry the same label when the unadjusted close and volume match the
five-day closing reference. US stock charts mark zero-volume reference
prices in gray and flag confirmed zero-volume days in the daily readout.
Matching endpoints show both
feed times in the overview and charts. The quote overview flags
a last price outside its reported range. Mainland and Beijing charts
compare the 15:00 counter with the daily candle once its volume agrees with
the closing snapshot. Mainland indices also show the 15:00 level alongside
a different, later snapshot level confirmed by the daily candle.
Shanghai and Shenzhen bond repos use the 15:30 counter for this comparison.
Other Shanghai and Shenzhen intraday panels shade the period after 15:00.
When the 15:00 counter, quote and daily volumes agree, a notice reports
any subsequent increase separately in lots or STAR shares.
UK charts flag a price change at 16:30 if the 16:29 share counter is unchanged.
They also flag traded minute prices outside the same day's snapshot range
and show reference quotes in gray when the snapshot and minute counters
confirm a zero-volume day. After the close, the daily chart compares
the unadjusted close with same-day quotes in the same currency at matching
positive volume. Any difference is labeled by source.

Intraday and five-day charts give positive bars below one logical pixel
a faint one-pixel mark. Zero or missing increments stay blank. The crosshair
retains the original amount and the volume scale remains linear.
Short landscape charts reserve space for the crosshair's volume label.
On earlier days in the Hong Kong five-day view, an average outside the
matching unadjusted daily range is omitted with a notice.

US stock charts flag post-trade minute prices outside the same session's
snapshot range. If the 16:00 price and the snapshot price differ at the same
positive volume, the screen shows both times and prices. The daily chart
includes this comparison when its unadjusted close confirms the snapshot.
For a confirmed Hong Kong dividend or US dollar cash distribution on the
latest unadjusted daily bar, the overview and daily chart show the event and
any difference between the snapshot's previous close and the prior bar's close.
Selecting a historical ex-dividend day also reveals its label.
These notices leave the original prices and volumes intact.

Japan and South Korea use single-quote snapshots. Older snapshots show
their full historical date and label the open and prior close accordingly.
If repeated responses for
the same listing, timestamp, last price and status disagree on total volume,
the quote card labels the minimum and maximum received. A new quote clears
that range.

## Web fonts and offline assets

The Web example bundles subsets of [Noto Sans SC](https://github.com/google/fonts/tree/2894aab31764f10f29c421bdfd2340d3b382d384/ofl/notosanssc)
and [Noto Sans KR](https://github.com/google/fonts/tree/2894aab31764f10f29c421bdfd2340d3b382d384/ofl/notosanskr)
for localized UI labels and the 6,763 GB 2312 Chinese characters under the
[SIL Open Font License](example/assets/fonts/OFL.txt).
Greek labels use [Noto Sans Regular](example/assets/fonts/NotoSans-OFL.txt)
for both accented and unaccented letters.
The example also bundles [Noto Sans Thai](example/assets/fonts/NotoSansThai-OFL.txt),
[Noto Sans Arabic](example/assets/fonts/NotoSansArabic-OFL.txt),
[Noto Sans Devanagari](example/assets/fonts/NotoSansDevanagari-OFL.txt)
and [Noto Sans Hebrew](example/assets/fonts/NotoSansHebrew-OFL.txt)
with the shaping tables needed for Thai, Arabic, Hindi and Hebrew.
Rare characters may need additional fallback fonts. The chart painters inherit
the host's font fallback list. After editing localized labels, install
`fonttools==4.60.2` and run `python3 example/tool/build_web_font.py`.
Use `--check` to check glyph coverage offline.
For a Web preview that serves CanvasKit locally, run
`flutter build web --release --no-web-resources-cdn` in `example/` and serve
`build/web` over HTTP. Quote requests still require internet access.

## Commercial support

The package is open source under the MIT License. Paid help is available
for integration, rendering, interaction and platform compatibility.
See [commercial support](COMMERCIAL_SUPPORT.md) for scope, fees and what
to include in a request.

## Testing

Run the offline test suites from the package root.

```bash
flutter pub get
flutter analyze
flutter test
cd example
flutter test
```

## License

[MIT](LICENSE)
