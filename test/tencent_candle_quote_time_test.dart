import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/src/tencent_candle_quote_time.dart';

void main() {
  for (final width in [1280.0, 390.0, 280.0]) {
    testWidgets('Quote warnings preserve the plot at width $width',
        (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const plot = Key('plot');
      Rect? bounds;
      for (final warning in [
        null,
        'K线报价 14:09:52 · 收到时已相隔 16 秒',
        '行情回退，保留 2026-12-21 14:09:52 的数据',
        '日K响应较慢，仍在加载',
        null,
      ]) {
        await tester.pumpWidget(MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
                textScaler: TextScaler.linear(width < 390 ? 2 : 1)),
            child: Column(children: [
              TencentCandleQuoteTime(
                time: DateTime(2026, 12, 21, 14, 9, 52),
                warning: warning,
              ),
              const Expanded(child: SizedBox.expand(key: plot)),
            ]),
          ),
        ));
        expect(
            find.text(warning ?? 'K线报价 2026-12-21 14:09:52'), findsOneWidget);
        final current = tester.getRect(find.byKey(plot));
        bounds ??= current;
        expect(current, bounds);
        expect(tester.takeException(), isNull);
      }
    });
  }
}
