# stock_chart_flutter examples

**English** · [简体中文](README.zh-CN.md) · [Package guide](../README.md)

Run these commands from the `example/` directory.

## Web and desktop

```sh
flutter pub get
flutter run
```

The app starts in Simplified Chinese and waits for a symbol. Enter a code
such as `sz000001` to load quotes. To try English in Chrome, run
`flutter run -d chrome` and append `?symbol=sz000001&locale=en` to the
address that Flutter opens.

The `locale` parameter sets the language of the search controls and the
chart. The [language table](../README.md#supported-languages) lists all 27
options. Regional tags such as `fi-FI`, `cs-CZ` and `el-GR` work too.
Both `nb` and `no` select Norwegian Bokmål.

| Preview | Query string |
| --- | --- |
| Full quote screen in Simplified Chinese (default) | `?symbol=sz000001` |
| Full quote screen in English | `?symbol=sz000001&locale=en` |
| Embedded chart with a quote header in Traditional Chinese | `?symbol=sz000001&embedded=1&showQuoteHeader=1&locale=zh-Hant` |
| Right-to-left menus in Hebrew | `?symbol=sz000001&locale=he-IL` |
| Right-to-left menus in Arabic | `?symbol=sz000001&locale=ar-SA` |

## Phone

```sh
flutter pub get
flutter run -t lib/phone_comparison.dart
```

Tap the globe below the symbol selector and choose **English**. You can
also swipe the language row. Changing languages keeps the current symbol
and chart period. Tap **Symbols** to switch instruments while keeping your
language. Security names and codes stay as provided by the data source.

Tap the quote header to see details. To hide the header and its separator,
add `--dart-define=SHOW_QUOTE_HEADER=false` to the run command.

Some quotes require a network connection and may be delayed or unavailable.
Before building, you can run `dart tool/prepare_overseas.dart` to save local
replay data for selected overseas instruments. The repository and published
package exclude these generated responses.
