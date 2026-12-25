# stock_chart_flutter_example

Run the following commands in the `example` directory.

```sh
flutter pub get
flutter run
```

Enter a symbol such as `sz000001` to request quotes. To start the mobile
comparison with the quote header and period controls visible, run

```sh
flutter run -t lib/phone_comparison.dart
```

Tap the quote to expand details. Pass `--dart-define=SHOW_QUOTE_HEADER=false`
to hide both the header and the separator. Tap **切换品种** to switch
instruments. Some fields and markets require a network connection and
may be delayed or unavailable.

The optional `dart tool/prepare_overseas.dart` step saves local replay data
for selected overseas instruments before building. Generated responses
are excluded from the repository and the published package.
