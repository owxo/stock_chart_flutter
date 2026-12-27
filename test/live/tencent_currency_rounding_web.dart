// Opt in with flutter test --platform chrome test/live/tencent_currency_rounding_web.dart.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:stock_chart_flutter/src/stock_candlestick_chart.dart';
import 'package:stock_chart_flutter/src/tencent_stock_chart_page.dart';

import 'us_quote_fields.dart';

// Read the very same snapshots that reach the page, including older replies
// from replicas. Never replace an HTTP response or replay a previous one.
class _LiveQuotes extends http.BaseClient {
  final _browser = http.Client();
  final fields = <List>[];
  final months = <List>[];
  List? days;
  List<String>? minuteEnd;
  int pending = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _browser.send(request);

  @override
  Future<http.Response> get(Uri url, {Map<String, String>? headers}) async {
    pending++;
    try {
      final response = await super.get(url, headers: headers);
      final code = url.queryParameters['code'];
      if (code != null &&
          (code.startsWith('us')
              ? url.path.endsWith('/UsMinute/query') ||
                  url.path.endsWith('/dayus/query')
              : url.path.endsWith('/minute/query'))) {
        final q = jsonDecode(response.body)['data'][code]['qt'][code] as List;
        if (!code.startsWith('us') || acceptsUsQuote(fields.lastOrNull, q)) {
          fields.add(q);
        }
      } else if (code != null &&
          code.startsWith('uk') &&
          url.path.endsWith('/UsMinute/query')) {
        final data = jsonDecode(response.body)['data'][code]['data']['data'];
        if (data is List && data.isNotEmpty) {
          minuteEnd = (data.last as String).split(' ');
        }
      } else if (url.queryParameters['param'] case final String param) {
        final symbol = param.split(',').first;
        if (symbol.startsWith('uk')) {
          final series = jsonDecode(response.body)['data'][symbol];
          if (series is Map) {
            if (series['day'] case final List bars) days = bars;
            if (series['month'] case final List bars when bars.isNotEmpty) {
              months.add(bars.last as List);
            }
          }
        }
      }
      return response;
    } finally {
      pending--;
    }
  }

  Future<List> waitForQuote(WidgetTester tester) async {
    for (var i = 0; i < 100 && pending > 0; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    await tester.pump();
    expect(pending, 0);
    expect(fields.last, isNotEmpty);
    return fields.last;
  }

  @override
  void close() => _browser.close();
}

Future<void> _preview(
    WidgetTester tester, Future<void> Function(_LiveQuotes) check) async {
  await tester.binding.setSurfaceSize(const Size(320, 568));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final client = _LiveQuotes();
  await http.runWithClient(() async {
    try {
      await check(client);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 8));
    }
  }, () => client);
}

void main() {
  testWidgets('Conflicting UK snapshots and closed monthly bars stay stable',
      (tester) async {
    await _preview(tester, (client) async {
      await tester.pumpWidget(const MaterialApp(
          home:
              TencentStockChartPage(symbol: 'uk0R0K', autoRefreshSeconds: 15)));
      final initial = await client.waitForQuote(tester);
      final first = client.months.single;
      await tester.tap(find.text('月K'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      for (var i = 0; i < 4; i++) {
        if (i > 0) await tester.pump(const Duration(seconds: 15));
        final q = await client.waitForQuote(tester);
        final month = client.months.last;
        final chart = tester.widget<CandlestickChartWithPanes>(
            find.byKey(const ValueKey(('month', 'uk0R0K'))));
        final shown = chart.data.last;
        expect(shown.volume, double.parse(month[5]));
        final time = DateTime.parse(q[30]);
        if (q[30] != initial[30] ||
            q[6] != initial[6] ||
            q[35] != initial[35] ||
            month[0] != first[0] ||
            month[5] != first[5] ||
            time.hour * 60 + time.minute < 990) {
          // A genuinely new snapshot or trading session may advance.
          break;
        }
        expect(shown.close, double.parse(first[2]));
        expect(find.textContaining('${initial[3]} ${initial[35]}'),
            findsOneWidget);
        if (client.months.any((r) => r[2] != first[2])) {
          expect(find.textContaining('收盘价有差异'), findsOneWidget);
        }
        if (client.fields.any((r) => r[3] != initial[3])) {
          expect(find.text('同一时点报价有差异'), findsOneWidget);
        }
      }
      await tester.pumpWidget(
          const MaterialApp(home: TencentStockChartPage(symbol: 'ukHSBA')));
      await client.waitForQuote(tester);
      expect(find.text('同一时点报价有差异'), findsNothing);
      expect(find.textContaining('收盘价有差异'), findsNothing);
    });
  });

  for (final symbol in ['uk0QWC', 'uk0QQF', 'ukEUA', 'ukHSBA']) {
    testWidgets('UK quote comparisons use the original feeds for $symbol',
        (tester) async {
      await _preview(tester, (client) async {
        await tester.pumpWidget(MaterialApp(
            home:
                TencentStockChartPage(symbol: symbol, autoRefreshSeconds: 60)));
        final q = await client.waitForQuote(tester);
        final days = client.days!;
        final end = client.minuteEnd!;
        final prior = days[days.length - 2];
        final time = DateTime.parse(q[30]);
        final sameDay = (q[30] as String).startsWith(days.last[0]);
        final differentPrior =
            sameDay && double.parse(q[4]) != double.parse(prior[2]);
        final differentLast = sameDay &&
            end.first == '1630' &&
            time.hour * 60 + time.minute >= 990 &&
            double.parse(end[2]) == double.parse(q[6]) &&
            double.parse(end[1]) != double.parse(q[3]);
        final minute = find.textContaining('16:30 分时末价');
        expect(minute, differentLast ? findsOneWidget : findsNothing);
        await tester.tap(find.text('日K'));
        await tester.pumpAndSettle();
        final previous = find.textContaining('未复权日K收盘');
        expect(previous, differentPrior ? findsOneWidget : findsNothing);
        await tester.tap(find.text('英股'));
        await tester.pumpAndSettle();
        expect(previous, differentPrior ? findsOneWidget : findsNothing);
        expect(minute, differentLast ? findsOneWidget : findsNothing);
      });
    });
  }

  testWidgets(
      'Historical UK prices keep their units and never imply a live move',
      (tester) async {
    await _preview(tester, (client) async {
      await tester.pumpWidget(
          const MaterialApp(home: TencentStockChartPage(symbol: 'ukALBA')));
      List? latest;
      final units = <String>{};
      for (var i = 0; i < 6; i++) {
        if (i > 0) await tester.pump(const Duration(seconds: 3));
        final q = await client.waitForQuote(tester);
        expect(q[2], 'ALBA');
        units.add(q[35] as String);
        if (latest == null ||
            !DateTime.parse(q[30]).isBefore(DateTime.parse(latest[30]))) {
          latest = q;
        }
        expect(find.text('英股 · 历史报价'), findsOneWidget);
        expect(find.text('暂无现价'), findsOneWidget);
        expect(find.textContaining('0.00%'), findsNothing);
        expect(find.text('计价单位有差异'),
            units.length > 1 ? findsOneWidget : findsNothing);
      }
      await tester.tap(find.text('暂无现价'));
      await tester.pump();
      expect(find.text('快照时间  ${latest![30]}'), findsOneWidget);
      expect(find.text('历史参考价'), findsOneWidget);
      expect(find.text(latest[3]), findsOneWidget);
      expect(find.text(latest[35]), findsOneWidget);
      expect(find.textContaining('未做换算'),
          units.length > 1 ? findsOneWidget : findsNothing);
      // Changing the symbol clears any discrepancy seen on this lookup.
      await tester.pumpWidget(
          const MaterialApp(home: TencentStockChartPage(symbol: 'ukHSBA')));
      await client.waitForQuote(tester);
      expect(find.text('计价单位有差异'), findsNothing);
      expect(find.text('暂无现价'), findsNothing);
    });
  });

  testWidgets(
      'Unequal rounded prices can also conflict with the displayed return',
      (tester) async {
    await _preview(tester, (client) async {
      var conflicts = 0;
      final symbols = [
        'usCLRB',
        'usBBIG',
        'usINKW',
        'ukECR',
        'usQCOM',
        'ukLLOY'
      ];
      // Penny shares sometimes round both prices to the same value. Keep
      // looking for a real unequal pair before declaring coverage.
      for (final symbol in [
        ...symbols,
        'usPLUG',
        'usOPEN',
        'usABEV',
        'usITUB',
        'usBTG',
        'usRIG',
      ]) {
        if (conflicts > 0 && !symbols.contains(symbol)) break;
        await tester.pumpWidget(MaterialApp(
            home:
                TencentStockChartPage(symbol: symbol, autoRefreshSeconds: 60)));
        final q = await client.waitForQuote(tester);
        final last = double.parse(q[3]);
        final prior = double.parse(q[4]);
        final rate = double.parse(q[32]);
        final delta = ((last - prior) / prior * 100 - rate).abs();
        final chart = find.byWidgetPredicate((w) =>
            w is CustomPaint &&
            w.painter.runtimeType.toString() == '_IntradayPricePainter');
        final dynamic painter = tester.widget<CustomPaint>(chart).painter;
        if (delta > 0.005 &&
            last != prior &&
            painter.points.last.value == last) {
          conflicts++;
          expect(painter.showPercentages, isFalse, reason: symbol);
          expect(find.textContaining('已隐藏涨跌幅刻度'), findsNothing);
        } else if (delta <= 0.005 && last != prior) {
          expect(painter.showPercentages, isTrue, reason: symbol);
          expect(find.textContaining('已隐藏涨跌幅刻度'), findsNothing);
        }
        expect(find.textContaining('${q[32]}%'), findsOneWidget);
      }
      expect(conflicts, greaterThan(0),
          reason: 'Choose an active listing with a rounded price conflict');
    });
  });
}
