// Opt in with flutter test --platform chrome test/live/tencent_indices_web.dart.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';
import 'package:stock_chart_flutter/src/tencent_stock_chart_page.dart';

void main() {
  test('BSE 50 accepts a bare code and respects an explicit exchange', () {
    const normalize = TencentStockChartPage.normalizeSymbol;
    expect(normalize('899050'), 'bj899050');
    expect(normalize(' BJ 899050 '), 'bj899050');
    expect(normalize('sz899050'), 'sz899050');
    expect(normalize('sh899050'), 'sh899050');
  });

  for (final symbol in ['sz980017', 'sz980092', 'sz980001', 'bj899050']) {
    test('Live $symbol keeps index levels and volume without stock averages',
        () async {
      final code = TencentStockChartPage.normalizeSymbol(symbol.substring(2));
      expect(code, symbol);
      final source = TencentQuoteDataSource();
      addTearDown(source.close);
      final minute = await source.fetchMinuteQuote(code);
      expect(minute.snapshot?.code, code.substring(2));
      final fiveDays = await source.fetchFiveDayQuote(code);
      for (final quote in [minute, fiveDays]) {
        final points = quote.points.cast<TencentMinutePoint>();
        expect(points, isNotEmpty);
        expect(points.every((p) => p.averagePrice == null), isTrue);
        expect(points.any((p) => p.averagePriceWithheld), isFalse);
      }
      final history = fiveDays.points.cast<TencentMinutePoint>();
      expect(history.first.time.day, isNot(history.last.time.day));
      expect(history.any((p) => (p.volume ?? 0) > 0), isTrue);
      expect((await source.fetchTrades(code)).trades, isNotEmpty);
    });
  }

  test('Live Shenzhen equities still show average prices', () async {
    final source = TencentQuoteDataSource();
    addTearDown(source.close);
    for (final quote in [
      await source.fetchMinuteQuote('sz000568'),
      await source.fetchFiveDayQuote('sz000568'),
    ]) {
      expect(
          quote.points
              .cast<TencentMinutePoint>()
              .any((point) => (point.averagePrice ?? 0) > 0),
          isTrue);
    }
  });

  testWidgets('Index prints keep the details panel accessible', (tester) async {
    try {
      for (final code in ['980017', '899050']) {
        await tester.pumpWidget(MaterialApp(
            home: TencentStockChartPage(symbol: code, autoRefreshSeconds: 60)));
        // Wait for the preview to contain actual trades, not its loading UI.
        for (var i = 0; i < 100 && find.text('时间').evaluate().isEmpty; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 100)));
          await tester.pump();
        }
        expect(find.text('时间'), findsOneWidget, reason: code);
        expect(find.text('明细'), findsOneWidget, reason: code);
        expect(find.textContaining('部分均价精度不足'), findsNothing);
      }
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 8));
    }
  });
}
