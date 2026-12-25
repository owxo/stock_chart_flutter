// Opt in with flutter test --platform chrome test/live/tencent_session_notices_web.dart.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/src/stock_candlestick_chart.dart';
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';
import 'package:stock_chart_flutter/src/tencent_stock_chart_page.dart';

import 'us_quote_fields.dart';

// Observe the same responses as the page. The active tab can finish loading
// before the other requests used for the cross-feed comparison.
class _Quotes extends http.BaseClient {
  final browser = http.Client();
  int pending = 0;
  List? quote;
  List? day;
  List? unadjustedDays;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      browser.send(request);

  @override
  Future<http.Response> get(Uri url, {Map<String, String>? headers}) async {
    pending++;
    try {
      final response = await super.get(url, headers: headers);
      final symbol = url.queryParameters['code'];
      final params = url.queryParameters['param']?.split(',');
      if (symbol != null && url.path.endsWith('/query')) {
        final fields =
            jsonDecode(response.body)['data'][symbol]?['qt']?[symbol];
        if (fields is List &&
            (symbol.startsWith('us')
                ? acceptsUsQuote(quote, fields)
                : quote == null || fields[30].compareTo(quote![30]) >= 0)) {
          quote = fields;
        }
      } else if (params != null &&
          params[1] == 'day' &&
          params[2].isEmpty &&
          params[3].isEmpty) {
        final body = jsonDecode(response.body)['data'][params.first];
        day = (body['qfqday'] ?? body['day'] as List).last;
        if (body['qfqday'] == null) unadjustedDays = body['day'];
      }
      return response;
    } finally {
      pending--;
    }
  }

  @override
  void close() => browser.close();
}

void _check(String symbol, String tab,
    Future<void> Function(WidgetTester, _Quotes) verify) {
  testWidgets('Live comparison for $symbol $tab', (tester) async {
    final client = _Quotes();
    await http.runWithClient(() async {
      try {
        await tester.pumpWidget(MaterialApp(
            home:
                TencentStockChartPage(symbol: symbol, autoRefreshSeconds: 60)));
        for (var i = 0; i < 120 && client.pending > 0; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 100)));
          await tester.pump();
        }
        await tester.pump();
        expect(client.pending, 0);
        expect(client.day, isNotNull);
        expect(client.quote, isNotNull);
        if (tab != '分时') {
          await tester.tap(find.text(tab));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));
        }
        await verify(tester, client);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 8));
      }
    }, () => client);
  });
}

List<TencentMinutePoint> _points(WidgetTester tester) {
  final chart = find.byWidgetPredicate((w) =>
      w is CustomPaint &&
      w.painter.runtimeType.toString() == '_IntradayPricePainter');
  final dynamic painter = tester.widget<CustomPaint>(chart).painter;
  final List points = painter.points;
  return points.cast<TencentMinutePoint>();
}

// Independently inspect the closing run of unchanged counters. It can
// contain several price changes, including a return to the starting price.
int _closingRunStart(List<TencentMinutePoint> points) {
  var start = points.length - 1;
  while (start > 0 &&
      points[start].volume == 0 &&
      points[start - 1].cumulativeTurnover == points.last.cumulativeTurnover) {
    start--;
  }
  return start;
}

void main() {
  for (final symbol in [
    'hk08125',
    'hk09140',
    'hk00981',
    'hk00046',
    'hk08029',
    'hk09001'
  ]) {
    _check(symbol, '分时', (tester, client) async {
      final points = _points(tester);
      expect(points, isNotEmpty);
      final quote = client.quote!;
      final date = points.last.time;
      final day = client.day!;
      final quoteTime =
          DateTime.parse((quote[30] as String).replaceAll('/', '-'));
      // Before the first trade Tencent may still end the daily series on
      // the previous session. Only a candle from today can confirm or
      // contradict today's zero-volume quote.
      final sameDay = DateUtils.isSameDay(date, DateTime.parse(day[0]));
      final reference = points.every(
              (p) => p.cumulativeVolume == 0 && p.cumulativeTurnover == 0) &&
          double.parse(quote[6]) == 0 &&
          DateUtils.isSameDay(date, quoteTime) &&
          (!sameDay || double.parse(day[5]) == 0);
      final visible = reference ? findsOneWidget : findsNothing;
      expect(find.text('零成交参考价'), visible);
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pump();
      expect(find.textContaining('价格和涨跌幅仅供参考'), visible);
      await tester.tap(find.byIcon(Icons.expand_less));
      await tester.pump();
      await tester.tap(find.text('日K'));
      await tester.pumpAndSettle();
      expect(find.textContaining('日K价格为参考报价'),
          reference && sameDay ? findsOneWidget : findsNothing);
      await tester.tap(find.text('周K'));
      await tester.pumpAndSettle();
      expect(find.textContaining('日K价格为参考报价'), findsNothing);
    });
  }

  for (final symbol in [
    'hk89888',
    'hk80992',
    'hk81299',
    'hk89988',
    'hk01299',
    'hk83690',
    'hk89618',
    'hk83188',
    'hk01810',
  ]) {
    _check(symbol, '分时', (tester, client) async {
      final q = client.quote!;
      final time = DateTime.parse((q[30] as String).replaceAll('/', '-'));
      final points = _points(tester);
      final end = points.last;
      final start = _closingRunStart(points);
      final reference = points.skip(start).any((p) => p.value != end.value) &&
          end.time.hour == 16 &&
          !end.time.isAfter(time) &&
          DateUtils.isSameDay(time, end.time) &&
          end.volume == 0 &&
          end.cumulativeVolume == double.parse(q[6]) &&
          (end.cumulativeVolume ?? 0) > 0 &&
          end.cumulativeTurnover != null &&
          end.value == double.parse(q[3]);
      expect(find.text('收盘参考价'), reference ? findsOneWidget : findsNothing);
      if (reference) {
        expect(end.isReference, isTrue);
        expect(find.textContaining('收盘汇总'), findsNothing);
        expect(find.textContaining('量额未变'), findsOneWidget);
        if (points[points.length - 2].value == end.value) {
          final base = points[start].value;
          final wording = base == end.value
              ? '报价变动后回到'
              : '报价由 ${base.toStringAsFixed(3)} 变为';
          expect(find.textContaining(wording), findsOneWidget);
        }
      }
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pumpAndSettle();
      expect(find.textContaining('量额未变'),
          reference ? findsOneWidget : findsNothing);
      await tester.tap(find.byIcon(Icons.expand_less));
      await tester.pumpAndSettle();
      await tester.tap(find.text('五日'));
      await tester.pumpAndSettle();
      final five = _points(tester);
      if (reference &&
          five.last.isReference &&
          five.last.value == end.value &&
          five.last.cumulativeVolume == end.cumulativeVolume &&
          five.last.cumulativeTurnover == end.cumulativeTurnover &&
          end.time.isAfter(five.last.time) &&
          DateUtils.isSameDay(five.last.time, end.time)) {
        expect(find.textContaining(' / 五日 16:00'), findsOneWidget);
        expect(find.textContaining('收盘汇总'), findsNothing);
      }
      await tester.tap(find.text('日K'));
      await tester.pumpAndSettle();
      final chart = tester.widget<CandlestickChartWithPanes>(
          find.byType(CandlestickChartWithPanes));
      for (var i = 0; i < chart.data.length; i++) {
        final day = chart.data[i] as TencentCandle;
        if (!day.time.isBefore(DateUtils.dateOnly(end.time))) continue;
        final session =
            five.where((p) => DateUtils.isSameDay(p.time, day.time)).toList();
        final zero = day.volume == 0 &&
            session.isNotEmpty &&
            session.every(
                (p) => p.cumulativeVolume == 0 && p.cumulativeTurnover == 0);
        expect(chart.closeNotes![i]?.contains('零成交参考价') ?? false, zero,
            reason: day.time.toString());
        final close = session.lastOrNull;
        final held = close != null &&
            close.time.hour == 16 &&
            close.time.minute == 0 &&
            close.cumulativeTurnover != null &&
            close.cumulativeVolume == day.volume &&
            (day.volume ?? 0) > 0 &&
            day.close == close.value &&
            !day.isAdjusted &&
            session
                .skip(_closingRunStart(session))
                .any((p) => p.value != close.value);
        expect(chart.closeNotes![i]?.contains('收盘参考价') ?? false, held,
            reason: day.time.toString());
      }
    });
  }

  for (final code in ['usADBMF', 'usFNMFO', 'usATVK', 'usMSFT']) {
    _check(code, '分时', (tester, client) async {
      final q = client.quote!;
      final date = DateUtils.dateOnly(DateTime.parse(q[30]));
      final last = client.day!;
      final minute = _points(tester);
      bool zero(Iterable<TencentMinutePoint> points) =>
          points.isNotEmpty &&
          points.every((p) => p.hasPrice && p.cumulativeVolume == 0);
      // A session without a first trade can still end its daily history on
      // Friday. Only today's bar can contradict today's reference quote.
      final hasToday = DateTime.parse(last[0]) == date;
      final confirmed = zero(minute) &&
          DateUtils.isSameDay(minute.last.time, date) &&
          double.tryParse(q[6]) == 0 &&
          double.tryParse(q[3])! > 0 &&
          (!hasToday || double.tryParse(last[5]) == 0);
      final visible = confirmed ? findsOneWidget : findsNothing;
      expect(find.text('零成交参考价'), visible);
      if (confirmed) {
        expect(minute.every((p) => p.isReference), isTrue);
        expect(find.textContaining('灰线为参考报价'), findsOneWidget);
      }
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pumpAndSettle();
      expect(find.textContaining('价格和涨跌幅仅供参考'), visible);
      await tester.tap(find.byIcon(Icons.expand_less));
      await tester.pumpAndSettle();
      await tester.tap(find.text('五日'));
      await tester.pumpAndSettle();
      final five = _points(tester);
      expect(five, isNotEmpty);
      final sessions = <DateTime, List<TencentMinutePoint>>{};
      for (final p in five) {
        (sessions[DateUtils.dateOnly(p.time)] ??= []).add(p);
        if (!p.hasPrice || (p.cumulativeVolume ?? 0) > 0) {
          expect(p.isReference, isFalse);
        }
      }
      for (final session in sessions.values.where(zero)) {
        expect(session.every((p) => p.isReference), isTrue);
        expect(session.every((p) => p.averagePrice == null), isTrue);
      }
      await tester.tap(find.text('日K'));
      await tester.pumpAndSettle();
      expect(
          find.textContaining('日K价格为参考报价'), hasToday ? visible : findsNothing);
      final chart = tester.widget<CandlestickChartWithPanes>(
          find.byType(CandlestickChartWithPanes));
      for (var i = 0; i < chart.data.length; i++) {
        final day = chart.data[i];
        final reference = day.time == date
            ? confirmed
            : day.volume == 0 && zero(sessions[day.time] ?? const []);
        expect(chart.closeNotes![i]?.contains('零成交参考价') ?? false, reference,
            reason: day.time.toString());
      }
    });
  }

  for (final code in ['usCICHY', 'usFCEL', 'usABT']) {
    _check(code, '分时', (tester, client) async {
      final q = client.quote!;
      final time = DateTime.parse(q[30]);
      final high = double.parse(q[33]), low = double.parse(q[34]);
      final price = double.parse(q[3]), volume = double.parse(q[6]);
      final stamp = time.toIso8601String().substring(11, 19);
      final rangeNotice = find.textContaining('部分分时价超出快照区间');
      final closeNotice = find.textContaining('$stamp 快照');
      ({bool outside, bool different}) verifyLine() {
        final line = _points(tester);
        final outside = line.any((p) =>
            DateUtils.isSameDay(p.time, time) &&
            !p.time.isAfter(time) &&
            p.hasPrice &&
            (p.cumulativeVolume ?? 0) > 0 &&
            (p.value < low || p.value > high));
        final end = line.last;
        final different = DateUtils.isSameDay(end.time, time) &&
            end.time.hour == 16 &&
            end.time.minute == 0 &&
            !end.time.isAfter(time) &&
            end.hasPrice &&
            end.value != price &&
            volume > 0 &&
            end.cumulativeVolume == volume;
        expect(rangeNotice, outside ? findsOneWidget : findsNothing);
        expect(closeNotice, different ? findsOneWidget : findsNothing);
        return (outside: outside, different: different);
      }

      final minute = verifyLine();
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pumpAndSettle();
      expect(rangeNotice, minute.outside ? findsOneWidget : findsNothing);
      expect(closeNotice, minute.different ? findsOneWidget : findsNothing);
      await tester.tap(find.byIcon(Icons.expand_less));
      await tester.pumpAndSettle();
      await tester.tap(find.text('五日'));
      await tester.pumpAndSettle();
      verifyLine();
      await tester.tap(find.text('日K'));
      await tester.pumpAndSettle();
      final bar = tester
          .widget<CandlestickChartWithPanes>(
              find.byType(CandlestickChartWithPanes))
          .data
          .last as TencentCandle;
      final matches = !bar.isAdjusted &&
          bar.low > 0 &&
          [bar.open, bar.close]
              .every((value) => value >= bar.low && value <= bar.high) &&
          DateUtils.isSameDay(time, bar.time) &&
          bar.close == price &&
          bar.volume == volume;
      expect(closeNotice,
          minute.different && matches ? findsOneWidget : findsNothing);
    });
  }

  for (final code in ['hk00493', 'hk00388']) {
    _check(code, '五日', (tester, client) async {
      final points = _points(tester);
      final ranges = {
        for (final row in client.unadjustedDays!)
          DateTime.parse(row[0]): (double.parse(row[4]), double.parse(row[3])),
      };
      var checked = 0;
      for (final p in points) {
        if (DateUtils.isSameDay(p.time, points.last.time)) continue;
        final range = ranges[DateUtils.dateOnly(p.time)];
        final volume = p.cumulativeVolume;
        final amount = p.cumulativeTurnover;
        if (range == null ||
            volume == null ||
            volume <= 0 ||
            amount == null ||
            amount <= 0 ||
            !p.hasPrice) {
          continue;
        }
        final average = amount / volume;
        if (average < range.$1 - 1e-9 || average > range.$2 + 1e-9) {
          expect(p.averagePrice, isNull, reason: p.time.toString());
          expect(p.averagePriceWithheld, isTrue);
        } else {
          expect(p.averagePrice, closeTo(average, 1e-9));
        }
        checked++;
      }
      expect(checked, greaterThan(0));
      expect(
          find.textContaining('部分均价超出当日区间'),
          points.any((p) => p.averagePriceWithheld)
              ? findsOneWidget
              : findsNothing);
    });
  }

  _check('hk08080', '五日', (tester, client) async {
    final line = _points(tester);
    expect(line.any((p) => p.isReference), isTrue,
        reason: 'Choose an illiquid listing with a leading zero counter');
    expect(find.textContaining('首笔成交前参考价'), findsOneWidget);
    for (final day in line.map((p) => DateUtils.dateOnly(p.time)).toSet()) {
      final points =
          line.where((p) => DateUtils.isSameDay(day, p.time)).toList();
      final first = points.indexWhere((p) => (p.cumulativeVolume ?? 0) > 0);
      for (var i = 0; i < points.length; i++) {
        if (i <= first || (points[i].volume ?? 0) > 0) {
          expect(points[i].isReference, i < first,
              reason: points[i].time.toString());
        }
      }
    }
  });

  _check('hk80700', '分时', (tester, client) async {
    final quote = client.quote!;
    final low = double.parse(quote[34]), high = double.parse(quote[33]);
    final time = DateTime.parse((quote[30] as String).replaceAll('/', '-'));
    final line = _points(tester);
    expect(line, isNotEmpty);
    final outside = line.any((p) =>
        !p.isReference &&
        DateUtils.isSameDay(p.time, time) &&
        !p.time.isAfter(time) &&
        (p.value < low || p.value > high));
    expect(find.textContaining('部分分时价超出快照区间'),
        outside ? findsOneWidget : findsNothing);
  });

  for (final code in [
    'sz200625',
    'sh600900',
    'sh601328',
    'sh689009',
    'sh204007',
    'sz131801'
  ]) {
    _check(code, '分时', (tester, client) async {
      final line = _points(tester);
      expect(line, isNotEmpty);
      final repo = code == 'sh204007' || code == 'sz131801';
      final minute = repo ? 30 : 0;
      for (final chart in tester.widgetList<CustomPaint>(find.byWidgetPredicate(
          (w) =>
              w is CustomPaint &&
              const ['_IntradayPricePainter', '_IntradayVolumePainter']
                  .contains(w.painter.runtimeType.toString())))) {
        final dynamic painter = chart.painter;
        expect(painter.regularCloseMinute, 15 * 60 + minute);
      }
      final end = line
          .where((p) => p.time.hour == 15 && p.time.minute == minute)
          .lastOrNull;
      final day = client.day!, quote = client.quote!;
      final date = DateTime.parse(day[0]);
      final volume = double.parse(day[5]);
      final snapshot = DateTime.parse((quote[30] as String).substring(0, 8));
      final comparable = end != null &&
          DateUtils.isSameDay(date, end.time) &&
          DateUtils.isSameDay(date, snapshot) &&
          int.parse(quote[30].substring(8, 12)) >= 1500 + minute &&
          double.parse(quote[6]) == volume;
      final conflict = comparable && end.cumulativeVolume != volume;
      final unit = code == 'sh689009' ? '股' : '手';
      final last = line.last;
      final extra = (last.cumulativeVolume ?? 0) - volume;
      final extended = !repo &&
          comparable &&
          !conflict &&
          DateUtils.isSameDay(date, last.time) &&
          last.time.hour == 15 &&
          last.time.minute <= 30 &&
          extra > 0;
      final notice = find.textContaining(repo ? '15:30 累计量不同' : '15:00 累计量不同');
      void verifyNotices() {
        if (repo) expect(find.textContaining('15:00 累计量不同'), findsNothing);
        expect(notice, conflict ? findsOneWidget : findsNothing);
        if (extended) {
          expect(
              find.textContaining('日K量与 15:00 一致 · 盘后增加 '
                  '${extra.toStringAsFixed(0)} $unit'),
              findsOneWidget);
        } else {
          expect(find.textContaining('盘后增加'), findsNothing);
        }
      }

      verifyNotices();
      await tester.tap(find.text('日K'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      verifyNotices();
      expect(
          find.text('成交量  ${volume.toStringAsFixed(0)} $unit'), findsOneWidget);
    });
  }
}
