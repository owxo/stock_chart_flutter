// Opt in with flutter test --platform chrome test/live/tencent_old_splits_web.dart.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:stock_chart_flutter/src/stock_candlestick_chart.dart';
import 'package:stock_chart_flutter/src/tencent_stock_chart_page.dart';

// Inspect only the online responses used by this widget. A gate can defer
// delivery of one response to exercise an in-flight symbol or tab change.
class _HistoryClient extends http.BaseClient {
  final _browser = http.Client();
  final pages = <List<String>>[];
  final weeks = <List>[];
  final events = <String, String>{};
  Completer<void>? gate;
  int pending = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _browser.send(request);

  @override
  Future<http.Response> get(Uri url, {Map<String, String>? headers}) async {
    pending++;
    try {
      final response = await super.get(url, headers: headers);
      final parts = url.queryParameters['param']?.split(',');
      if (parts != null && parts[1] == 'week' && parts.first == 'usNVDA.OQ') {
        final data = jsonDecode(response.body)['data'][parts.first];
        weeks.add((data['qfqweek'] ?? data['week'] as List).last);
      }
      if (parts == null || parts[1] != 'day' || parts[3].isEmpty) {
        return response;
      }
      final data = jsonDecode(response.body)['data'][parts.first];
      final rows = (data['qfqday'] ?? data['day']) as List;
      for (final row in rows) {
        if (row.length < 7 || row[6] is! Map) continue;
        final details = row[6];
        if (details['hgcgContent'] case final String text
            when text.isNotEmpty) {
          events[details['cqr']] = text;
        }
      }
      pages.add(parts);
      await gate?.future;
      return response;
    } finally {
      pending--;
    }
  }

  @override
  void close() => _browser.close();
}

Future<void> _until(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 140; i++) {
    await tester.pump();
    if (done()) {
      // The HTTP future can finish during a frame, before the widget rebuilds.
      await tester.pump();
      if (done()) return;
    }
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)));
  }
  fail('Timed out waiting for live Tencent history');
}

Future<void> _select(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  for (final (symbol, action, text) in [
    ('usGOOGL', DateTime(2022, 7, 18), '2022-07-18'),
    ('usAMZN', DateTime(2022, 6, 6), '2022-06-06'),
    ('hk81211', DateTime(2025, 6, 10), '每10股送8股、每10股转增12股'),
    ('hk01211', DateTime(2025, 6, 10), '每10股送8股、每10股转增12股'),
  ]) {
    testWidgets('Live $symbol withholds indicators until history is covered',
        (tester) async {
      final client = _HistoryClient();
      final gate = Completer<void>();
      client.gate = gate;
      await http.runWithClient(() async {
        CandlestickChartWithPanes chart(String period) =>
            tester.widget(find.byKey(ValueKey((period, symbol))));
        try {
          await tester.pumpWidget(MaterialApp(
              home: TencentStockChartPage(
                  symbol: symbol, autoRefreshSeconds: 60)));
          await _select(tester, '月K');
          await _until(tester, () => client.pages.isNotEmpty);
          final pending = chart('month');
          expect(pending.data, isNotEmpty);
          expect(pending.showVolume, isTrue);
          expect(pending.maPeriods, isEmpty);
          expect(pending.firstIndicator, isEmpty);
          expect(pending.secondIndicator, isEmpty);
          expect(find.text('正在核对历史股本变动'), findsOneWidget);
          gate.complete();
          await _until(
              tester,
              () =>
                  client.pending == 0 &&
                  chart('month').indicatorStatus == null);
          for (final period in ['month', if (symbol.startsWith('hk')) 'week']) {
            if (period == 'week') await _select(tester, '周K');
            final verified = chart(period);
            expect(verified.maPeriods, [5, 10, 20, 30]);
            final index =
                verified.data.indexWhere((c) => !c.time.isBefore(action));
            expect(index, greaterThan(0));
            expect(verified.resetIndices, contains(index));
            if (symbol == 'hk81211') {
              expect(client.pages.map((p) => p.first), contains('hk01211'));
              expect(
                  verified.data[index].close, period == 'month' ? 111.7 : 120);
              expect(verified.data[index].volume,
                  period == 'month' ? 737500 : 389000);
            }
            expect(verified.firstIndicator[index], 0);
            expect(verified.secondIndicator[index], 0);
            expect(find.textContaining(text), findsOneWidget);
          }
          if (symbol == 'hk81211') {
            final count = client.pages.length;
            expect(count, greaterThanOrEqualTo(2));
            for (var i = 0; i < count; i += 2) {
              final rmb = client.pages[i];
              final hkd = client.pages[i + 1];
              expect(rmb.first, 'hk81211');
              expect(hkd, ['hk01211', ...rmb.skip(1)]);
            }
            await _select(tester, '日K');
            await _until(tester, () => client.pending == 0);
            expect(chart('day').indicatorStatus, isNull);
            await _select(tester, '月K');
            await _until(tester, () => client.pending == 0);
            expect(client.pages, hasLength(count));
            expect(find.textContaining(text), findsOneWidget);
          }
        } finally {
          if (!gate.isCompleted) gate.complete();
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 14));
        }
      }, () => client);
    });
  }

  for (final (symbol, date) in const [
    ('usNVDA', '2024-06-10'),
    ('usHOLO', '2024-10-09'),
    ('usFFAI', '2024-08-19'),
    ('hk00017', '2020-06-23'),
    ('hk02269', '2020-11-16'),
  ]) {
    testWidgets('Live $symbol resets weekly and monthly lines at $date',
        (tester) async {
      final client = _HistoryClient();
      await http.runWithClient(() async {
        try {
          await tester.pumpWidget(MaterialApp(
              home: TencentStockChartPage(
                  symbol: symbol, autoRefreshSeconds: 60)));
          await _select(tester, '日K');
          await _until(tester, () => client.pending == 0);
          expect(client.pages, isEmpty);
          for (final (tab, period) in [('周K', 'week'), ('月K', 'month')]) {
            await _select(tester, tab);
            await _until(tester, () => client.pending == 0);
            final chart = tester.widget<CandlestickChartWithPanes>(
                find.byKey(ValueKey((period, symbol))));
            final when = DateTime.parse(date);
            if (chart.data.first.time.isAfter(when)) continue;
            expect(client.events, contains(date));
            if (symbol.startsWith('hk')) {
              expect(find.textContaining('$date ${client.events[date]}'),
                  findsOneWidget);
            }
            final i = chart.data.indexWhere((bar) => !bar.time.isBefore(when));
            expect(chart.resetIndices, contains(i));
            expect(chart.firstIndicator[i], 0.0);
            expect(chart.secondIndicator[i], 0.0);
            expect(find.textContaining('指标分段计算'), findsOneWidget);
          }
          final count = client.pages.length;
          expect(count, inInclusiveRange(1, 5));
          for (final page in client.pages) {
            expect(int.parse(page[4]), inInclusiveRange(1, 640));
          }
          await _select(tester, '周K');
          await _select(tester, '月K');
          await _until(tester, () => client.pending == 0);
          expect(client.pages, hasLength(count));
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 8));
        }
      }, () => client);
    });
  }

  testWidgets('Older history pauses in overview and cannot follow a new ticker',
      (tester) async {
    final client = _HistoryClient();
    final gate = Completer<void>();
    client.gate = gate;
    await http.runWithClient(() async {
      try {
        await tester.pumpWidget(
            const MaterialApp(home: TencentStockChartPage(symbol: 'usNVDA')));
        await _select(tester, '月K');
        await _until(tester, () => client.pages.isNotEmpty);
        await tester.tap(find.byIcon(Icons.expand_more));
        await tester.pump();
        gate.complete();
        await _until(tester, () => client.pending == 0);
        expect(client.pages, hasLength(1));
        client.gate = Completer<void>();
        await tester.tap(find.byIcon(Icons.expand_less));
        await tester.pump();
        await _until(tester, () => client.pages.length == 2);
        await tester.pumpWidget(
            const MaterialApp(home: TencentStockChartPage(symbol: 'sh600028')));
        client.gate!.complete();
        await _until(tester, () => client.pending == 0);
        expect(client.pages, hasLength(2));
        expect(find.textContaining('拆合股'), findsNothing);
        expect(find.textContaining('拆分成'), findsNothing);
      } finally {
        if (!client.gate!.isCompleted) client.gate!.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 8));
      }
    }, () => client);
  });

  testWidgets('Refreshing the same symbol supersedes pending history',
      (tester) async {
    final client = _HistoryClient();
    final first = Completer<void>();
    final second = Completer<void>();
    client.gate = first;
    await http.runWithClient(() async {
      try {
        await tester.pumpWidget(
            const MaterialApp(home: TencentStockChartPage(symbol: 'usNVDA')));
        await _select(tester, '周K');
        await _until(tester, () => client.pages.isNotEmpty);
        client.gate = second;
        await tester.pumpWidget(const MaterialApp(
            home: TencentStockChartPage(symbol: 'usNVDA', refreshToken: 1)));
        await _until(tester, () => client.pages.length == 2);
        first.complete();
        await _until(tester, () => client.pending == 1);
        expect(find.textContaining('指标分段计算'), findsNothing);
        second.complete();
        await _until(tester, () => client.pending == 0);
        expect(find.textContaining('指标分段计算'), findsOneWidget);
        expect(client.pages, hasLength(2));
        // A successful refresh may reach a lagging replica. Keep the
        // newer bar and the split notice together in that case.
        expect(client.weeks, hasLength(2));
        final firstWeek = client.weeks.first;
        final nextWeek = client.weeks.last;
        final rolledBack = DateTime.parse(nextWeek[0])
                .isBefore(DateTime.parse(firstWeek[0])) ||
            (nextWeek[0] == firstWeek[0] &&
                double.parse(nextWeek[5]) < double.parse(firstWeek[5]));
        final expected = rolledBack ? firstWeek : nextWeek;
        final chart = tester.widget<CandlestickChartWithPanes>(
            find.byKey(const ValueKey(('week', 'usNVDA'))));
        expect(chart.data.last.close, double.parse(expected[2]));
        expect(chart.data.last.volume, double.parse(expected[5]));
        expect(find.textContaining('周K行情加载失败'), findsNothing);
        expect(find.textContaining('行情回退'),
            rolledBack ? findsOneWidget : findsNothing);
      } finally {
        if (!first.isCompleted) first.complete();
        if (!second.isCompleted) second.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 8));
      }
    }, () => client);
  });

  testWidgets('A timed-out history page is retried when reopening the chart',
      (tester) async {
    final client = _HistoryClient();
    final gate = Completer<void>();
    client.gate = gate;
    await http.runWithClient(() async {
      try {
        await tester.pumpWidget(const MaterialApp(
            home: TencentStockChartPage(
                symbol: 'usNVDA', autoRefreshSeconds: 60)));
        await _select(tester, '周K');
        await _until(
            tester, () => client.pages.isNotEmpty && client.pending == 1);
        await tester.pump(const Duration(seconds: 9));
        await tester.pump();
        expect(find.textContaining('历史拆合股未核实'), findsOneWidget);
        final unverified = tester.widget<CandlestickChartWithPanes>(
            find.byKey(const ValueKey(('week', 'usNVDA'))));
        expect(unverified.maPeriods, isEmpty);
        expect(unverified.firstIndicator, isEmpty);
        expect(find.text('重试'), findsOneWidget);
        client.gate = null;
        await _select(tester, '日K');
        await _select(tester, '周K');
        await _until(
            tester, () => client.pages.length >= 2 && client.pending == 1);
        expect(client.pages[1], client.pages[0]);
        expect(find.textContaining('历史拆合股未核实'), findsNothing);
        expect(find.textContaining('指标分段计算'), findsOneWidget);
        gate.complete();
        await _until(tester, () => client.pending == 0);
        expect(client.pages, hasLength(2));
        expect(find.textContaining('历史拆合股未核实'), findsNothing);
      } finally {
        if (!gate.isCompleted) gate.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 8));
      }
    }, () => client);
  });
}
