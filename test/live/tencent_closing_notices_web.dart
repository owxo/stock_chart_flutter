// Opt in with flutter test --platform chrome test/live/tencent_closing_notices_web.dart.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';
import 'package:stock_chart_flutter/src/tencent_stock_chart_page.dart';

// Observe the page's own responses so that a later poll cannot change the
// expected closing price. A five-day response can carry a newer snapshot.
class _LiveFeed extends http.BaseClient {
  final _browser = http.Client();
  int pending = 0;
  List? quote;
  List? day;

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
      if (code != null &&
          code.startsWith('sz') &&
          url.path.endsWith('/query')) {
        final fields = jsonDecode(response.body)['data'][code]['qt']?[code];
        if (fields is List &&
            (quote == null || fields[30].compareTo(quote![30]) >= 0)) {
          quote = fields;
        }
      } else if (args != null &&
          args.first.startsWith('sz') &&
          args[1] == 'day') {
        final data = jsonDecode(response.body)['data'][args.first];
        day = (data['qfqday'] ?? data['day'] as List).last;
      }
      return response;
    } finally {
      pending--;
    }
  }

  @override
  void close() => _browser.close();
}

void _check(String code, Future<void> Function(WidgetTester, _LiveFeed) check) {
  testWidgets('Live session notices on a narrow screen for $code',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final client = _LiveFeed();
    await http.runWithClient(() async {
      try {
        await tester.pumpWidget(MaterialApp(
            home: TencentStockChartPage(symbol: code, autoRefreshSeconds: 60)));
        for (var i = 0; i < 120 && client.pending > 0; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 100)));
          await tester.pump();
        }
        await tester.pump();
        expect(client.pending, 0);
        await check(tester, client);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 8));
      }
    }, () => client);
  });
}

Future<void> _tap(WidgetTester tester, String tab) async {
  await tester.tap(find.text(tab));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
}

List<TencentMinutePoint> _points(WidgetTester tester) {
  final chart = find.byWidgetPredicate((w) =>
      w is CustomPaint &&
      w.painter.runtimeType.toString() == '_IntradayPricePainter');
  final dynamic painter = tester.widget<CustomPaint>(chart).painter;
  final List line = painter.points;
  expect(line, isNotEmpty);
  return line.cast<TencentMinutePoint>();
}

void main() {
  for (final code in ['ukWSBN', 'ukGDR', 'ukVOD']) {
    _check(code, (tester, _) async {
      final line = _points(tester);
      final end = line.last;
      final changed = end.time.hour == 16 &&
          end.time.minute == 30 &&
          end.volume == 0 &&
          line[line.length - 2].value != end.value;
      final notice = find.textContaining('累计量未增加');
      expect(notice, changed ? findsOneWidget : findsNothing);
      if (changed) {
        final previous = line[line.length - 2];
        expect(end.cumulativeVolume, previous.cumulativeVolume);
        expect(find.textContaining('16:29 至 16:30'), findsOneWidget);
        expect(
            find.textContaining(end.value.toStringAsFixed(end.priceDecimals)),
            findsWidgets);
      }
      await _tap(tester, '日K');
      expect(notice, findsNothing);
    });
  }

  for (final code in ['sz980068', 'sz980001', 'sz399001']) {
    _check(code, (tester, client) async {
      final q = client.quote!, day = client.day!;
      final stamp = q[30] as String;
      final date = DateTime.parse(day[0]);
      final price = double.parse(day[2]);
      final notice = find.textContaining('快照及日K');
      bool verifyLine() {
        final close = _points(tester)
            .where((p) =>
                DateUtils.isSameDay(p.time, date) &&
                p.time.hour == 15 &&
                p.time.minute == 0)
            .firstOrNull;
        final changed = close != null &&
            DateUtils.isSameDay(date, DateTime.parse(stamp.substring(0, 8))) &&
            int.parse(stamp.substring(8)) > 150000 &&
            double.parse(q[3]) == price &&
            close.value != price;
        expect(notice, changed ? findsOneWidget : findsNothing);
        if (changed) {
          final clock = '${stamp.substring(8, 10)}:${stamp.substring(10, 12)}';
          expect(
              find.textContaining('15:00 分时 ${close.value.toStringAsFixed(2)}'),
              findsOneWidget);
          expect(
              find.textContaining('$clock 快照及日K ${price.toStringAsFixed(2)}'),
              findsOneWidget);
        }
        return changed;
      }

      final minuteChanged = verifyLine();
      await _tap(tester, '五日');
      verifyLine();
      await _tap(tester, '日K');
      expect(notice, minuteChanged ? findsOneWidget : findsNothing);
    });
  }

  for (final code in ['usENZC', 'usCSCO']) {
    _check(code, (tester, _) async {
      expect(find.textContaining('相隔'), findsNothing);
      await _tap(tester, '五日');
      final dates = _points(tester)
          .map((p) => DateTime.utc(p.time.year, p.time.month, p.time.day))
          .toSet()
          .toList();
      expect(dates.length, greaterThan(1));
      var longest = 0;
      for (var i = 1; i < dates.length; i++) {
        final gap = dates[i].difference(dates[i - 1]).inDays;
        if (gap > longest) longest = gap;
      }
      if (longest >= 7) {
        expect(find.textContaining('相隔 $longest 天'), findsOneWidget);
      } else {
        expect(find.textContaining('相隔'), findsNothing);
      }
    });
  }
}
