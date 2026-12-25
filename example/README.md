# stock_chart_flutter_example

Run the following commands in the `example` directory.

```sh
flutter pub get
flutter run
```

The web example defaults to Simplified Chinese. Append
`?symbol=sz000001&locale=en` for English or
`?symbol=sz000001&embedded=1&showQuoteHeader=1&locale=zh-Hant` for an
embedded Traditional Chinese chart. The language applies to both the chart
and the search controls. Other supported codes are `ja`, `ko`, `es`, `pt`,
`it`, `fr`, `de`, `nl`, `ru`, `id`, `ms`, `vi`, `th`, `ar`, `hi`, `tr`, `pl`,
`he`, `sv`, `da`, `nb`, `fi`, `cs` and `el`. Regional tags such as `fi-FI`,
`cs-CZ` and `el-GR` use their base language. Both `nb` and `no` select
Norsk bokmål.
Try `?symbol=sz000001&locale=he-IL` or `?symbol=sz000001&locale=ar-SA` to see
the right-to-left menus.

Enter a symbol such as `sz000001` to request quotes. To start the mobile
comparison with the quote header and period controls visible, run

```sh
flutter run -t lib/phone_comparison.dart
```

Swipe the language row below the symbol selector, or tap the globe to see
all 27 languages with their native names and codes. The app starts in
Simplified Chinese. Switching languages keeps the selected period and symbol.
Switching instruments keeps the current language. Security names and codes
remain unchanged.

Tap the quote to expand details. Pass `--dart-define=SHOW_QUOTE_HEADER=false`
to hide both the header and the separator. Tap **切换品种** to switch
instruments. Some fields and markets require a network connection and
may be delayed or unavailable.

The optional `dart tool/prepare_overseas.dart` step saves local replay data
for selected overseas instruments before building. Generated responses
are excluded from the repository and the published package.
