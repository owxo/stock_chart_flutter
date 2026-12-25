// Opt in with flutter test --platform chrome test/live/tencent_quote_precision_web.dart.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:stock_chart_flutter/src/tencent_stock_chart_page.dart';

import 'us_quote_fields.dart';

// Compare the screen to the same live quote, even when prices are changing.
class _QuoteClient extends http.BaseClient {
  final _browser = http.Client();
  List? fields;
  int pending = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _browser.send(request);

  @override
  Future<http.Response> get(Uri url, {Map<String, String>? headers}) async {
    pending++;
    try {
      final response = await super.get(url, headers: headers);
      if (url.path.endsWith('/UsMinute/query') ||
          url.path.endsWith('/dayus/query') ||
          url.path.endsWith('/minute/query')) {
        final symbol = url.queryParameters['code'];
        final q = jsonDecode(response.body)['data'][symbol]?['qt']?[symbol];
        if (q is List &&
            (symbol?.startsWith('us') != true || acceptsUsQuote(fields, q))) {
          fields = q;
        }
      }
      return response;
    } finally {
      pending--;
    }
  }

  @override
  void close() => _browser.close();

  Future<List> waitForQuote(WidgetTester tester) async {
    for (var i = 0; i < 100 && pending > 0; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    await tester.pump();
    expect(pending, 0);
    final quote = fields!;
    fields = null;
    return quote;
  }
}

void main() {
  testWidgets('Snapshot volume reflects all readings at the same quote time',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final client = _QuoteClient();
    const notice = '同一行情时间的成交量有差异，显示已收到的最小值和最大值。';
    await http.runWithClient(() async {
      try {
        await tester.pumpWidget(
            const MaterialApp(home: TencentStockChartPage(symbol: 'kr000270')));
        final volumes = <int>[];
        List? latest;
        for (var i = 0; i < 8; i++) {
          if (i > 0) await tester.pump(const Duration(seconds: 3));
          final qt = await client.waitForQuote(tester);
          expect(qt[2], '000270.KS');
          // Nodes may agree, disagree, or advance to a new quote during the
          // run. Ignore stale replies and compare only equivalent snapshots.
          if (latest == null ||
              !DateTime.parse(qt[30]).isBefore(DateTime.parse(latest[30]))) {
            if (latest == null ||
                qt[30] != latest[30] ||
                qt[3] != latest[3] ||
                qt[40] != latest[40]) {
              volumes.clear();
            }
            volumes.add(int.parse(qt[6]));
            volumes.sort();
            latest = qt;
          }
          final differs = volumes.first != volumes.last;
          final expected = differs
              ? '${volumes.first} – ${volumes.last}'
              : volumes.first.toString();
          expect(find.text(expected), findsOneWidget, reason: 'Refresh $i');
          expect(find.text(notice), differs ? findsOneWidget : findsNothing);
        }
        // Reuse the page state to exercise the symbol-change cleanup.
        await tester.pumpWidget(
            const MaterialApp(home: TencentStockChartPage(symbol: 'jp8306')));
        final jp = await client.waitForQuote(tester);
        expect(jp[2], '8306.T');
        expect(find.text(jp[6]), findsOneWidget);
        expect(find.text(notice), findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 8));
      }
    }, () => client);
  });

  testWidgets('US quotes keep their direction when the amount rounds to zero',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final symbol in [
      'usSHMP',
      'usAABB',
      'usCYBL',
      'usMSFT',
      'usYHOO',
      'usVPER',
      'usCBDD',
      'usGTEH',
    ]) {
      final client = _QuoteClient();
      await http.runWithClient(() async {
        try {
          await tester.pumpWidget(MaterialApp(
              home: TencentStockChartPage(
                  symbol: symbol, autoRefreshSeconds: 60)));
          final qt = await client.waitForQuote(tester);
          if (['D', 'S', 'C'].contains(qt[40])) {
            expect(find.textContaining('%'), findsNothing, reason: symbol);
            return;
          }
          final rate = double.parse(qt[32]);
          final missing = double.parse(qt[3]) == 0;
          final strip =
              missing ? find.text('报价精度不足') : find.textContaining(' USD ');
          if (missing) {
            expect(double.parse(qt[6]), greaterThan(0));
            expect(find.textContaining('%'),
                rate == 0 ? findsNothing : findsOneWidget,
                reason: symbol);
          }
          await tester.tap(strip);
          await tester.pump();
          if (missing) {
            expect(find.text('报价精度不足'), findsNWidgets(2));
            if (rate == 0) expect(find.textContaining('%'), findsNothing);
          }
          final delta = double.parse(qt[31]);
          expect(
              find.textContaining('涨跌额精度不足'),
              !missing && delta == 0 && rate != 0
                  ? findsOneWidget
                  : findsNothing,
              reason: symbol);
          if (rate == 0) return;
          final changes = tester.widgetList<Text>(find.textContaining('%'));
          expect(changes, hasLength(2));
          for (final label in changes) {
            expect(label.data, endsWith('${rate > 0 ? '+' : ''}${qt[32]}%'));
            expect(label.style?.color,
                rate > 0 ? const Color(0xFFE53935) : const Color(0xFF22A06B),
                reason: symbol);
          }
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 8));
        }
      }, () => client);
    }
  });

  testWidgets(
      'B-share quote currency and lot counts follow the selected listing',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final client = _QuoteClient();
    await http.runWithClient(() async {
      try {
        for (final (symbol, currency) in [
          ('sh900941', 'USD'),
          ('sz200025', 'HKD'),
          ('sh900953', 'USD'),
          ('sh600028', ''),
        ]) {
          await tester.pumpWidget(MaterialApp(
              home: TencentStockChartPage(
                  symbol: symbol, autoRefreshSeconds: 60)));
          final q = await client.waitForQuote(tester);
          expect(q[2], symbol.substring(2));
          if (currency.isEmpty) {
            expect(find.bySemanticsLabel('行情概览'), findsNothing);
            expect(find.textContaining('USD'), findsNothing);
            expect(find.textContaining('HKD'), findsNothing);
            continue;
          }
          expect(q[61], 'GP-B');
          expect(q[82], currency);
          final label = symbol.startsWith('sh') ? '沪B' : '深B';
          final inactive = ['D', 'S'].contains(q[40]);
          if (inactive) {
            expect(find.text('暂无现价'), findsOneWidget);
          } else {
            expect(find.textContaining(' $currency '), findsOneWidget);
          }
          await tester.tap(find.textContaining(label));
          await tester.pump();
          expect(find.text(currency), findsOneWidget);
          if (!inactive) {
            expect(find.text('成交量（手）'), findsOneWidget);
            expect(find.text(q[6]), findsWidgets);
          }
          await tester.tap(find.byIcon(Icons.expand_less));
          await tester.pump();
          await tester.tap(find.text('日K'));
          await tester.pumpAndSettle();
          if (!inactive) {
            expect(find.textContaining(' $currency '), findsOneWidget);
          }
        }
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 8));
      }
    }, () => client);
  });
}
