// Opt in with flutter test --platform chrome test/live/tencent_uk_session_web.dart.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:stock_chart_flutter/src/stock_candlestick_chart.dart';
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';
import 'package:stock_chart_flutter/src/tencent_stock_chart_page.dart';

// Read the page's own responses. Two requests for the same UK quote can
// legitimately reach different replicas, even after the market closes.
class _LiveUk extends http.BaseClient {
  final _browser = http.Client();
  int pending = 0;
  late List quote;
  late Map daily;
  late List week;
  late List month;
  late List minutes;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _browser.send(request);

  @override
  Future<http.Response> get(Uri url, {Map<String, String>? headers}) async {
    pending++;
    try {
      final response = await super.get(url, headers: headers);
      final code = url.queryParameters['code'];
      final args = url.queryParameters['param']?.split(',');
      final data = jsonDecode(response.body)['data'];
      if (url.path.endsWith('/minute/query')) {
        quote = data[code]['qt'][code];
      } else if (url.path.endsWith('/UsMinute/query')) {
        minutes = data[code]['data']['data'];
      } else if (args != null && args[1] == 'day') {
        daily = data[args.first];
      } else if (args != null && args[1] == 'week') {
        week = data[args.first]['week'].last;
      } else if (args != null && args[1] == 'month') {
        month = data[args.first]['month'].last;
      }
      return response;
    } finally {
      pending--;
    }
  }

  @override
  void close() => _browser.close();
}

// Compare the original two- and three-decimal feeds in integer thousandths,
// including the exact half-tick case.
bool _roundsTo(String value, String coarse) {
  if (value.split('.').last.length != 3 || coarse.split('.').last.length != 2) {
    return false;
  }
  final mills = int.parse(value.replaceFirst('.', ''));
  final hundredths = int.parse(coarse.replaceFirst('.', ''));
  return (mills - hundredths * 10).abs() <= 5;
}

void main() {
  const shortShares = [
    'ukBP',
    'ukRR',
    'ukBA',
    'ukNG',
    'ukAV',
    'ukUU',
    'ukTW',
    'ukSN',
    'ukJD',
  ];
  for (final input in [
    'ukUKX',
    'ukMCX',
    'ukAXX',
    'uk0LCX',
    'uk0LNG',
    'uk0QZP',
    'ukHSBA',
    ...shortShares,
    'ukKOD',
    'ukSYN'
  ]) {
    final code = normalizeTencentSymbol(input);
    testWidgets('UK minute, daily and monthly quote comparisons for $input',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final feed = _LiveUk();
      await http.runWithClient(() async {
        try {
          await tester.pumpWidget(MaterialApp(
              home: TencentStockChartPage(
                  symbol: input, autoRefreshSeconds: 60)));
          for (var i = 0; i < 120 && feed.pending > 0; i++) {
            await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 100)));
            await tester.pump();
          }
          await tester.pump();
          expect(feed.pending, 0);
          final q = feed.quote;
          if (shortShares.contains(input)) {
            expect(code, '$input.');
            expect(q[2], code.substring(2));
          }
          final time = DateTime.parse(q[30]);
          final volume = double.parse(q[6]);
          final day = feed.daily['day'].last as List;
          final attached = feed.daily['qt']?[code] as List?;
          final date = DateTime.parse(day[0]);
          final chart = find.byWidgetPredicate((w) =>
              w is CustomPaint &&
              w.painter.runtimeType.toString() == '_IntradayPricePainter');
          final dynamic painter = tester.widget<CustomPaint>(chart).painter;
          final points = (painter.points as List).cast<TencentMinutePoint>();
          expect(points, isNotEmpty);
          final index = q[56] == 'ZS-FT';
          expect(isTencentUkIndex(code), index);
          expect(hasTencentVolume(code), !index);
          if (index) {
            expect(q[2], code.substring(2));
            expect(find.text('英国指数'), findsOneWidget);
            expect(find.textContaining(' 点'), findsOneWidget);
            expect(find.text('明细'), findsNothing);
            expect(
                find.byWidgetPredicate((w) =>
                    w is CustomPaint &&
                    w.painter.runtimeType.toString() ==
                        '_IntradayVolumePainter'),
                findsNothing);
            expect(
                points.every((p) => !p.isReference && p.averagePrice == null),
                isTrue);
            final last = feed.minutes.last.split(' ');
            expect(points.last.value, double.parse(last[1]));
            expect(points.last.cumulativeVolume, double.parse(last[2]));
            final invalid = find.textContaining(RegExp('参考|成交量|累计量|GBP'));
            expect(invalid, findsNothing);
            await tester.tap(find.byIcon(Icons.expand_more));
            await tester.pump();
            expect(find.text('点'), findsOneWidget);
            expect(invalid, findsNothing);
            await tester.tap(find.byIcon(Icons.expand_less));
            await tester.pump();
            for (final (tab, period, row) in [
              ('日K', 'day', day),
              ('周K', 'week', feed.week),
              ('月K', 'month', feed.month),
            ]) {
              await tester.tap(find.text(tab));
              await tester.pumpAndSettle();
              final chart = tester.widget<CandlestickChartWithPanes>(
                  find.byKey(ValueKey((period, code))));
              expect(chart.showVolume, isFalse);
              expect(chart.data.last.close, double.parse(row[2]));
              expect(chart.data.last.volume, double.parse(row[5]));
              expect(invalid, findsNothing);
            }
            return;
          }
          final noTrades = volume == 0 &&
              DateUtils.isSameDay(points.last.time, time) &&
              (!DateUtils.isSameDay(time, date) || double.parse(day[5]) == 0) &&
              feed.minutes.every((row) => double.parse(row.split(' ')[2]) == 0);
          if (noTrades) {
            expect(points.every((p) => p.isReference), isTrue);
          }
          final reference = noTrades ? findsOneWidget : findsNothing;
          expect(find.text('零成交参考价'), reference);
          expect(find.textContaining('当日无成交'), reference);

          final low = double.parse(q[34]), high = double.parse(q[33]);
          final outside = low > 0 &&
              high >= low &&
              points.any((p) =>
                  DateUtils.isSameDay(p.time, time) &&
                  !p.time.isAfter(time) &&
                  (p.cumulativeVolume ?? 0) > 0 &&
                  (p.value < low || p.value > high));
          final range = find.textContaining('部分分时价超出快照区间');
          expect(range, outside ? findsOneWidget : findsNothing);

          final close = double.parse(day[2]);
          bool conflict(String price) =>
              double.parse(price) != close && !_roundsTo(price, day[2]);
          final comparable = DateUtils.isSameDay(time, date) &&
              time.hour * 60 + time.minute >= 990 &&
              volume == double.parse(day[5]);
          final differs = comparable &&
              volume > 0 &&
              (conflict(q[3]) ||
                  (attached != null &&
                      attached[30] == q[30] &&
                      attached[35] == q[35] &&
                      attached[6] == q[6] &&
                      conflict(attached[3])));
          final warning = find.textContaining('${day[0]} 日K收盘 ${day[2]}');
          final days = feed.daily['day'] as List;
          final previous = days[days.length - 2];
          final priorRounded = DateUtils.isSameDay(time, date) &&
              double.parse(q[4]) != double.parse(previous[2]) &&
              (_roundsTo(q[4], previous[2]) || _roundsTo(previous[2], q[4]));
          final priorNotice = find.textContaining(
              '快照昨收 ${q[4]} · ${previous[0]} 未复权日K收盘 ${previous[2]} · 价差在舍入范围内');
          final priorMatch = priorRounded ? findsOneWidget : findsNothing;
          if (!differs && !noTrades) {
            expect(find.text('昨收与日K精度不同'), priorMatch);
          }
          await tester.tap(find.byIcon(Icons.expand_more));
          await tester.pump();
          expect(priorNotice, priorMatch);
          expect(find.textContaining('价格和涨跌幅仅供参考'), reference);
          expect(range, outside ? findsOneWidget : findsNothing);
          expect(warning, differs ? findsOneWidget : findsNothing);
          await tester.tap(find.byIcon(Icons.expand_less));
          await tester.pump();
          await tester.tap(find.text('日K'));
          await tester.pumpAndSettle();
          expect(priorNotice, priorMatch);
          expect(warning, differs ? findsOneWidget : findsNothing);
          expect(range, findsNothing);

          await tester.tap(find.text('月K'));
          await tester.pumpAndSettle();
          final month = feed.month;
          final differentMonth = comparable &&
              month[0] == day[0] &&
              double.parse(month[2]) != close;
          final rounded = differentMonth && _roundsTo(month[2], day[2]);
          final lowerPrecision = _roundsTo(day[2], month[2]);
          expect(
              find.textContaining('末根收盘价与日K不同'),
              differentMonth && !rounded && !lowerPrecision
                  ? findsOneWidget
                  : findsNothing);
          expect(
              find.textContaining(
                  '末根价差在舍入范围内 · 本周期 ${month[2]} · 日K ${day[2]}'),
              rounded ? findsOneWidget : findsNothing);
          if (rounded) {
            final monthly = tester.widget<CandlestickChartWithPanes>(
                find.byKey(ValueKey(('month', code))));
            expect(monthly.data.last.close, double.parse(month[2]));
          }
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 8));
        }
      }, () => feed);
    });
  }
}
