// Opt in with flutter test --platform chrome test/live/tencent_overview_history_web.dart.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:stock_chart_flutter/src/tencent_stock_chart_page.dart';

// The five-day and minute requests can each carry a quote. Compare the
// overview with the newest snapshot from these same browser requests.
class _OverviewClient extends http.BaseClient {
  final _browser = http.Client();
  int pending = 0;
  List? latest;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _browser.send(request);

  @override
  Future<http.Response> get(Uri url, {Map<String, String>? headers}) async {
    pending++;
    try {
      final response = await super.get(url, headers: headers);
      final symbol = url.queryParameters['code'];
      if (symbol != null &&
          (url.path.endsWith('/minute/query') ||
              url.path.endsWith('/day/query'))) {
        final fields =
            jsonDecode(response.body)['data'][symbol]['qt'][symbol] as List;
        if (fields.isNotEmpty &&
            (latest == null ||
                (fields[30] as String).compareTo(latest![30]) >= 0)) {
          latest = fields;
        }
      }
      return response;
    } finally {
      pending--;
    }
  }

  @override
  void close() => _browser.close();
}

void _check(String symbol, Future<void> Function(WidgetTester, List) verify) {
  testWidgets('Narrow live quote overview for $symbol', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final client = _OverviewClient();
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
        expect(client.latest, isNotNull);
        await verify(tester, client.latest!);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 8));
      }
    }, () => client);
  });
}

void main() {
  for (final symbol in ['kr228760', 'kr066570', 'jp6758']) {
    _check(symbol, (tester, q) async {
      final today = DateUtils.dateOnly(DateTime.now());
      var previous = today.subtract(const Duration(days: 1));
      while (previous.weekday > DateTime.friday) {
        previous = previous.subtract(const Duration(days: 1));
      }
      final old = DateTime.parse(q[30]).isBefore(previous);
      expect(find.text(old ? '历史快照 · 截至 ${q[30]}' : '行情时间  ${q[30]}'),
          findsOneWidget);
      expect(find.text(old ? '腾讯原始时间，未注明时区。' : '腾讯原始时间，未注明时区。行情可能延迟。'),
          findsOneWidget);
      expect(find.text(old ? '当日开盘' : '今开'), findsOneWidget);
      expect(find.text(old ? '前收盘' : '昨收'), findsOneWidget);
      expect(find.text('暂停交易'), findsNothing);
      expect(find.text('暂无现价'), findsNothing);
      expect(find.text(q[3]), findsWidgets);
      expect(find.text(q[4]), findsWidgets);
      if (old) {
        expect(find.text('今开'), findsNothing);
        expect(find.text('昨收'), findsNothing);
      }
    });
  }

  for (final symbol in ['hk81024', 'hk09988']) {
    _check(symbol, (tester, q) async {
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pump();
      expect(find.textContaining('未注明时区'), findsNothing);
      final price = double.parse(q[3]);
      final high = double.parse(q[33]);
      final low = double.parse(q[34]);
      final outside = low > 0 && high >= low && (price < low || price > high);
      expect(find.textContaining('现价超出快照区间'),
          outside ? findsOneWidget : findsNothing);
      expect(find.text('日内区间'),
          !outside && low > 0 && high > low ? findsOneWidget : findsNothing);
      expect(find.text(q[3]), findsWidgets);
      if (high > 0) expect(find.text(q[33]), findsWidgets);
      if (low > 0) expect(find.text(q[34]), findsWidgets);
    });
  }
}
