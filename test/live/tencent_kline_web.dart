// Opt in with flutter test --platform chrome test/live/tencent_kline_web.dart.
// Keep this outside automatic *_test.dart discovery. It needs both a browser
// and the live network to detect missing CORS headers.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:stock_chart_flutter/src/stock_candlestick_chart.dart';
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';
import 'package:stock_chart_flutter/src/tencent_stock_chart_page.dart';

// Observe requests while forwarding every response from the browser unchanged.
class _LiveClient extends http.BaseClient {
  final _browser = http.Client();
  final periods = <String>[];
  Future<void> Function(Uri url)? beforeReturn;
  int pending = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _browser.send(request);

  @override
  Future<http.Response> get(Uri url, {Map<String, String>? headers}) {
    final param = url.queryParameters['param'];
    final parts = param?.split(',');
    // Dated history requests only supply split events, not the live bar.
    if (parts != null &&
        parts.length >= 4 &&
        parts[2].isEmpty &&
        parts[3].isEmpty) {
      periods.add(parts[1]);
    }
    pending++;
    return super.get(url, headers: headers).then((response) async {
      await beforeReturn?.call(url);
      return response;
    }).whenComplete(() => pending--);
  }

  @override
  void close() => _browser.close();
}

Future<void> _waitUntil(WidgetTester tester, bool Function() ready) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    if (ready()) return;
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
  }
  fail('Timed out waiting for a live Tencent response');
}

void main() {
  testWidgets('An empty lookup stays stable while trades are still refreshing',
      (tester) async {
    final client = _LiveClient();
    final release = Completer<void>();
    var held = false;
    final empty = find.text('未查询到行情，请核对股票代码');
    await http.runWithClient(() async {
      try {
        await tester.pumpWidget(const MaterialApp(
            home: TencentStockChartPage(
                symbol: 'sh123456', autoRefreshSeconds: 3)));
        await _waitUntil(
            tester, () => client.pending == 0 && empty.evaluate().isNotEmpty);
        await tester.tap(find.text('五日'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(empty, findsOneWidget);
        client.beforeReturn = (url) async {
          if (url.queryParameters['limit'] != '20') return;
          held = true;
          await release.future;
        };
        await tester.pump(const Duration(seconds: 3));
        await _waitUntil(tester, () => held && client.pending == 1);
        await tester.pump();
        expect(empty, findsOneWidget);
        expect(find.text('暂无五日数据'), findsNothing);
        release.complete();
        await _waitUntil(tester, () => client.pending == 0);
        expect(empty, findsOneWidget);
      } finally {
        if (!release.isCompleted) release.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 8));
      }
    }, () => client);
  });

  testWidgets('Only hide mainland index panels with no depth and no prints',
      (tester) async {
    final client = _LiveClient();
    await http.runWithClient(() async {
      try {
        for (final code in ['sh000001', 'sz399001', 'sh000688', 'sh600028']) {
          await tester.pumpWidget(MaterialApp(
              home:
                  TencentStockChartPage(symbol: code, autoRefreshSeconds: 60)));
          await _waitUntil(tester, () => client.pending == 0);
          await tester.pump();
          final show = code == 'sz399001' || code == 'sh600028';
          expect(find.text('五档'), show ? findsOneWidget : findsNothing,
              reason: code);
          expect(find.text('明细'), show ? findsOneWidget : findsNothing,
              reason: code);
          expect(find.textContaining('加载失败'), findsNothing);
        }
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 8));
      }
    }, () => client);
  });

  for (final (code, label, period) in const [
    ('usHOLO', '周K', 'week'),
    ('usFFAI', '月K', 'month')
  ]) {
    testWidgets('Historical $code $period closes keep their quoted precision',
        (tester) async {
      final client = _LiveClient();
      await http.runWithClient(() async {
        try {
          await tester.pumpWidget(
              MaterialApp(home: TencentStockChartPage(symbol: code)));
          await _waitUntil(tester, () => client.pending == 0);
          Future<CandlestickChartWithPanes> open(String tab, String id) async {
            await tester.tap(find.text(tab));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 400));
            return tester.widget<CandlestickChartWithPanes>(
                find.byKey(ValueKey((id, code))));
          }

          final daily = await open('日K', 'day');
          final chart = await open(label, period);
          final days = {
            for (final day in daily.data.whereType<TencentCandle>())
              day.time: day
          };
          var compared = 0;
          for (var i = 0; i + 1 < chart.data.length; i++) {
            final bar = chart.data[i] as TencentCandle;
            expect(chart.closeDecimals![i], bar.closeDecimals);
            final day = days[bar.time];
            if (day == null ||
                day.isAdjusted != bar.isAdjusted ||
                day.closeDecimals != 3 ||
                bar.closeDecimals != 2 ||
                day.close == bar.close ||
                (day.close - bar.close).abs() > 0.005000001) {
              expect(chart.closeNotes![i], isNot(startsWith('日K ')));
              continue;
            }
            expect(chart.closeNotes![i], '日K ${day.close.toStringAsFixed(3)}');
            compared++;
          }
          expect(compared, isPositive,
              reason: 'Choose a listing with rounded historical closes');
          await _waitUntil(tester, () => client.pending == 0);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 8));
        }
      }, () => client);
    });
  }

  testWidgets('Empty five-day columns clear both live chart cursors',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final chart = find.byWidgetPredicate((w) =>
        w is CustomPaint &&
        w.painter.runtimeType.toString() == '_IntradayPricePainter');
    final volume = find.byWidgetPredicate((w) =>
        w is CustomPaint &&
        w.painter.runtimeType.toString() == '_IntradayVolumePainter');
    int? focus(Finder finder) =>
        (tester.widget<CustomPaint>(finder).painter as dynamic).focusIndex
            as int?;
    // A new placeholder session can push the final real trade out of
    // Tencent's rolling five-day window. Require a genuinely partial window.
    final symbol = await tester.runAsync(() async {
      final source = TencentQuoteDataSource();
      try {
        for (final code in ['sh113019', 'sh600652', 'sh113011']) {
          final line = await source.fetchFiveDayLine(code);
          final days = line.map((p) => DateUtils.dateOnly(p.time)).toSet();
          if (days.isNotEmpty && days.length < 5) return code;
        }
        fail('Choose a listing with one to four populated five-day columns');
      } finally {
        source.close();
      }
    });
    try {
      await tester.pumpWidget(MaterialApp(
        home: TencentStockChartPage(symbol: symbol!, autoRefreshSeconds: 60),
      ));
      await tester.tap(find.text('五日'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await _waitUntil(
          tester, () => find.textContaining('截至').evaluate().isNotEmpty);
      final dynamic painter = tester.widget<CustomPaint>(chart).painter;
      final points = (painter.points as List).cast<TencentMinutePoint>();
      final sessions = points.map((p) => DateUtils.dateOnly(p.time)).toSet();
      expect(sessions.length, inInclusiveRange(1, 4), reason: symbol);
      final rect = tester.getRect(chart);
      final touch =
          await tester.startGesture(rect.centerLeft + const Offset(45, 0));
      await tester.pump(const Duration(milliseconds: 300));
      expect(focus(chart), isNotNull);
      expect(focus(volume), focus(chart));
      await touch.moveBy(const Offset(50, 0));
      await tester.pump();
      await touch.moveTo(rect.centerRight - const Offset(12, 0));
      await tester.pump();
      expect(focus(chart), isNull);
      expect(focus(volume), isNull);
      await touch.up();
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 8));
    }
  });

  testWidgets('Quote legend and calendar gaps follow the selected feed',
      (tester) async {
    const code = 'ukVUSA';
    try {
      await tester.pumpWidget(const MaterialApp(
        home: TencentStockChartPage(symbol: code, autoRefreshSeconds: 60),
      ));
      for (final (label, period) in const [
        ('日K', 'day'),
        ('周K', 'week'),
        ('月K', 'month')
      ]) {
        await tester.tap(find.text(label));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        final key = find.byKey(ValueKey((period, code)));
        CandlestickChartWithPanes chart() =>
            tester.widget<CandlestickChartWithPanes>(key);
        await _waitUntil(tester, () => chart().data.isNotEmpty);
        final bars = chart().data;
        final adjusted = (bars.first as TencentCandle).isAdjusted;
        expect(
            find.descendant(
                of: key, matching: find.text(adjusted ? '前复权' : '未复权')),
            findsOneWidget);
        final dates = bars
            .map((b) => DateTime.utc(b.time.year, b.time.month, b.time.day))
            .toList();
        var maxDays = 0;
        for (var i = 1; i < dates.length; i++) {
          final days = dates[i].difference(dates[i - 1]).inDays;
          if (days > maxDays) maxDays = days;
        }
        if (maxDays >= 90) {
          expect(find.textContaining('相隔 $maxDays 天'), findsOneWidget);
        } else {
          expect(find.textContaining('相隔'), findsNothing);
        }
        expect(chart().resetIndices, isEmpty);
      }
      await tester.tap(find.text('分时'));
      await tester.pumpAndSettle();
      expect(find.textContaining('相隔'), findsNothing);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 8));
    }
  });

  testWidgets('An empty historical trade page shows the empty state',
      (tester) async {
    final client = _LiveClient();
    var fullPageReceived = false;
    client.beforeReturn = (url) async {
      if (url.queryParameters['limit'] == '100') fullPageReceived = true;
    };
    await http.runWithClient(() async {
      try {
        await tester.pumpWidget(const MaterialApp(
            home: TencentStockChartPage(
                symbol: 'usYHOO', autoRefreshSeconds: 60)));
        await _waitUntil(tester, () => client.pending == 0);
        await tester.tap(find.text('成交'));
        await tester.pump();
        await tester.tap(find.text('明细'));
        await tester.pump();
        // HTTP completion can precede parsing and the next rendered frame.
        await _waitUntil(
            tester,
            () =>
                fullPageReceived &&
                client.pending == 0 &&
                find.text('正在加载明细…').evaluate().isEmpty);
        expect(find.text('暂无成交数据'), findsOneWidget);
        expect(find.text('重试'), findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 8));
      }
    }, () => client);
  });

  testWidgets('A slow daily request keeps its response past eight seconds',
      (tester) async {
    const code = 'bj920186';
    final client = _LiveClient();
    final gate = Completer<void>();
    var arrived = false;
    client.beforeReturn = (url) async {
      if (url.queryParameters['param']?.split(',')[1] == 'day') {
        arrived = true;
        await gate.future;
      }
    };
    await http.runWithClient(() async {
      try {
        await tester.pumpWidget(const MaterialApp(
            home: TencentStockChartPage(symbol: code, autoRefreshSeconds: 60)));
        await tester.tap(find.text('日K'));
        await tester.pump();
        await _waitUntil(tester, () => arrived && client.pending == 1);
        await tester.pump(const Duration(seconds: 9));
        expect(find.textContaining('响应较慢'), findsOneWidget);
        expect(find.textContaining('加载失败'), findsNothing);
        gate.complete();
        await _waitUntil(tester, () => client.pending == 0);
        await tester.pump();
        expect(find.textContaining('响应较慢'), findsNothing);
        expect(client.periods.where((p) => p == 'day'), hasLength(1));
        final chart = tester.widget<CandlestickChartWithPanes>(
            find.byKey(const ValueKey(('day', code))));
        expect(chart.data, isNotEmpty);
      } finally {
        if (!gate.isCompleted) gate.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 14));
      }
    }, () => client);
  });

  testWidgets('A late response cannot overwrite a recovered daily series',
      (tester) async {
    const code = 'usGOOGL';
    final client = _LiveClient();
    final gate = Completer<void>();
    var daily = 0;
    client.beforeReturn = (url) async {
      if (url.queryParameters['param']?.split(',')[1] == 'day' &&
          ++daily == 2) {
        await gate.future;
      }
    };
    await http.runWithClient(() async {
      final view = find.byKey(const ValueKey(('day', code)));
      CandlestickChartWithPanes chart() => tester.widget(view);
      try {
        await tester.pumpWidget(const MaterialApp(
            home: TencentStockChartPage(symbol: code, autoRefreshSeconds: 15)));
        await tester.tap(find.text('日K'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await _waitUntil(
            tester, () => client.pending == 0 && chart().data.isNotEmpty);
        final initial = chart().data;
        await tester.pump(const Duration(seconds: 15));
        await _waitUntil(tester, () => daily == 2 && client.pending == 1);
        await tester.pump(const Duration(seconds: 9));
        expect(find.textContaining('响应较慢'), findsOneWidget);
        expect(chart().data, same(initial));
        await tester.pump(const Duration(seconds: 5));
        await tester.pump();
        expect(find.textContaining('日K行情加载失败 · 保留至'), findsOneWidget);
        expect(chart().data, same(initial));
        await tester.pump(const Duration(seconds: 1));
        await _waitUntil(
            tester,
            () =>
                daily == 3 &&
                client.pending == 1 &&
                !identical(chart().data, initial));
        final recovered = chart().data;
        expect(find.textContaining('加载失败'), findsNothing);
        gate.complete();
        await _waitUntil(tester, () => client.pending == 0);
        await tester.pump();
        expect(chart().data, same(recovered));
      } finally {
        if (!gate.isCompleted) gate.complete();
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }, () => client);
  });

  testWidgets('Slow US listing and candle requests do not stop polling',
      (tester) async {
    // Hold each real response for less than its own timeout.
    // Their combined time exceeds the initial 15-second freshness window.
    final client = _LiveClient();
    final listing = Completer<void>();
    final daily = Completer<void>();
    var receivedListing = false;
    var receivedDay = false;
    client.beforeReturn = (url) async {
      if (url.path.endsWith('/UsMinute/query') && !receivedListing) {
        receivedListing = true;
        await listing.future;
      }
      if (url.queryParameters['param']?.split(',')[1] == 'day' &&
          !receivedDay) {
        receivedDay = true;
        await daily.future;
      }
    };
    await http.runWithClient(() async {
      try {
        await tester.pumpWidget(
            const MaterialApp(home: TencentStockChartPage(symbol: 'usJPM')));
        await tester.tap(find.text('日K'));
        await tester.pump();
        await _waitUntil(tester, () => receivedListing);
        await tester.pump(const Duration(milliseconds: 7600));
        listing.complete();
        await tester.pump();
        await _waitUntil(tester, () => receivedDay);
        await tester.pump(const Duration(milliseconds: 7600));
        expect(client.periods.where((p) => p == 'day'), hasLength(1));
        daily.complete();
        await tester.pump();
        await _waitUntil(tester, () => client.pending == 0);
        expect(client.periods.where((p) => p == 'day'), hasLength(2));
        await tester.pump(const Duration(seconds: 15));
        await _waitUntil(tester, () => client.pending == 0);
        expect(client.periods.where((p) => p == 'day'), hasLength(3));
      } finally {
        if (!listing.isCompleted) listing.complete();
        if (!daily.isCompleted) daily.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 8));
      }
    }, () => client);
  });

  testWidgets('Unadjusted candles restart indicators at reported splits',
      (tester) async {
    const code = 'usBLNK';
    final client = _LiveClient();
    await http.runWithClient(() async {
      try {
        await tester.pumpWidget(
            const MaterialApp(home: TencentStockChartPage(symbol: code)));
        await _waitUntil(tester, () => client.pending == 0);
        final periods = <CandlestickChartWithPanes>[];
        final dates = <DateTime>{};
        for (final (label, period) in const [
          ('日K', 'day'),
          ('周K', 'week'),
          ('月K', 'month')
        ]) {
          await tester.tap(find.text(label));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          // The end of a tab animation can start another page of history
          // after the last response callback, before the next frame.
          final view = find.byKey(ValueKey((period, code)));
          await _waitUntil(
              tester,
              () =>
                  client.pending == 0 &&
                  tester
                          .widget<CandlestickChartWithPanes>(view)
                          .indicatorStatus ==
                      null);
          final chart = tester.widget<CandlestickChartWithPanes>(view);
          expect(chart.data, isNotEmpty);
          expect(chart.volumeUnit, '股');
          final volume = chart.data.last.volume!;
          final amount = volume == volume.truncateToDouble()
              ? volume.toStringAsFixed(0)
              : volume.toString();
          expect(find.textContaining('$amount 股'), findsOneWidget);
          periods.add(chart);
          for (final candle in chart.data.whereType<TencentCandle>()) {
            if (candle.split case final split?) dates.add(split.date);
          }
        }
        // Match the actual provider events, including a daily event missing
        // from a weekly or monthly bar. The data window rolls every session.
        expect(dates, isNotEmpty,
            reason: 'Choose a listing with a recent split');
        for (final chart in periods) {
          final bars = chart.data;
          final adjusted = (bars.first as TencentCandle).isAdjusted;
          final indices = <int>{};
          for (final date in dates) {
            if (adjusted || date.isBefore(bars.first.time)) continue;
            final index = bars.indexWhere((bar) => !bar.time.isBefore(date));
            if (index < 0) continue;
            indices.add(index);
            expect(chart.firstIndicator[index], 0);
            expect(chart.secondIndicator[index], 0);
          }
          expect(chart.resetIndices, indices);
        }
        final initial = client.periods.length;
        await tester.tap(find.byIcon(Icons.expand_more));
        await tester.pump();
        expect(find.textContaining('指标分段计算'), findsNothing);
        await tester.pump(const Duration(seconds: 16));
        await _waitUntil(tester, () => client.pending == 0);
        expect(client.periods, hasLength(initial));
        await tester.tap(find.byIcon(Icons.expand_less));
        await tester.pump();
        await _waitUntil(tester, () => client.pending == 0);
        expect(client.periods.skip(initial), ['month']);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 8));
      }
    }, () => client);
  });

  const input =
      String.fromEnvironment('TENCENT_SYMBOL', defaultValue: 'sh600276');
  final symbol = normalizeTencentSymbol(input);
  for (final period in ['day', 'week', 'month']) {
    test('Chrome can read live Tencent $period candles for $input', () async {
      expect(kIsWeb, isTrue, reason: 'Run with --platform chrome');
      expect(symbol, isNotEmpty,
          reason: 'Supply a ticker with historical K lines');
      final source = TencentQuoteDataSource();
      addTearDown(source.close);

      final candles =
          await source.fetchKline(symbol, period: period, count: 10);
      expect(candles, isNotEmpty);
      DateTime? previous;
      for (final candle in candles) {
        if (previous != null) expect(candle.time.isAfter(previous), isTrue);
        expect(candle.open, inInclusiveRange(candle.low, candle.high));
        expect(candle.close, inInclusiveRange(candle.low, candle.high));
        previous = candle.time;
      }
    });
  }

  testWidgets('Visible K-line refreshes and expired tabs catch up for $input',
      (tester) async {
    final client = _LiveClient();
    Future<void> select(String label) async {
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    // Let Chrome finish real I/O without advancing the widget's polling clock.
    Future<void> waitForCandles(String period) async {
      final chart = find.byKey(ValueKey((period, symbol)));
      for (var i = 0; i < 80; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump();
        if (client.pending == 0 &&
            tester.widget<CandlestickChartWithPanes>(chart).data.isNotEmpty) {
          return;
        }
      }
      fail('No live $period candles received for $symbol');
    }

    await http.runWithClient(() async {
      try {
        await tester.pumpWidget(
            MaterialApp(home: TencentStockChartPage(symbol: symbol)));
        await select('日K');
        await waitForCandles('day');
        expect(client.periods, unorderedEquals(['day', 'week', 'month']));
        await tester.pump(const Duration(seconds: 14));
        expect(client.periods, hasLength(3));
        await waitForCandles('day');
        await tester.pump(const Duration(seconds: 1));
        expect(client.periods.skip(3), ['day']);
        await select('周K');
        await waitForCandles('week');
        expect(client.periods.skip(3), ['day', 'week']);
        await select('日K');
        expect(client.periods, hasLength(5));
        await select('月K');
        await waitForCandles('month');
        expect(client.periods.skip(3), ['day', 'week', 'month']);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        // Drain any in-flight HTTP timeout after an interrupted check.
        await tester.pump(const Duration(seconds: 8));
      }
    }, () => client);
  });
}
