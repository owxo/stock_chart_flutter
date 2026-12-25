// Opt in with flutter test --platform chrome test/live/tencent_distribution_web.dart.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:stock_chart_flutter/src/stock_candlestick_chart.dart';
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';
import 'package:stock_chart_flutter/src/tencent_stock_chart_page.dart';

// Read the exact requests used by the page. The latest trading day won't
// usually be an ex-date, so also verify historical daily distributions.
class _LiveActions extends http.BaseClient {
  final _browser = http.Client();
  int pending = 0;
  List? days;
  List? quote;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _browser.send(request);

  @override
  Future<http.Response> get(Uri url, {Map<String, String>? headers}) async {
    pending++;
    try {
      final response = await super.get(url, headers: headers);
      final param = url.queryParameters['param']?.split(',');
      if (param != null && param[1] == 'day' && param[3].isEmpty) {
        days = jsonDecode(response.body)['data'][param.first]['day'];
      } else if (url.path.endsWith('/query')) {
        final code = url.queryParameters['code'];
        final fields = jsonDecode(response.body)['data'][code]['qt']?[code];
        if (fields is List &&
            (quote == null ||
                (fields[30] as String).compareTo(quote![30]) >= 0)) {
          quote = fields;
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

void main() {
  for (final symbol in ['usSPY', 'usAAPL', 'hk02822', 'hk03968']) {
    testWidgets('Live $symbol cash distributions are dated, not splits',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final client = _LiveActions();
      await http.runWithClient(() async {
        try {
          await tester.pumpWidget(MaterialApp(
              home: TencentStockChartPage(
                  symbol: symbol, autoRefreshSeconds: 60)));
          for (var i = 0; i < 120 && client.pending > 0; i++) {
            await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 100)));
            await tester.pump();
          }
          await tester.pump();
          expect(client.pending, 0);
          final rows = client.days!;
          final quote = client.quote!;
          await tester.tap(find.text('日K'));
          await tester.pumpAndSettle();
          final chart = tester.widget<CandlestickChartWithPanes>(
              find.byKey(ValueKey(('day', symbol))));
          final events = <String, String>{};
          for (var i = 0; i < rows.length; i++) {
            final row = rows[i] as List;
            if (row.length < 7 || row[6] is! Map) continue;
            final text = row[6]['FHcontent'];
            if (text is! String ||
                !(symbol.startsWith('hk')
                    ? text.startsWith('中期息') || text.startsWith('末期息')
                    : text.startsWith('每股分配')) ||
                row[6]['cqr'] != row[0]) {
              continue;
            }
            events[row[0]] = text.replaceAll(RegExp(r'[;；]+$'), '');
            final bar = chart.data[i] as TencentCandle;
            expect(bar.distribution, text);
            expect(chart.closeNotes![i], contains('除息'));
            expect(bar.close, double.parse(row[2]));
            expect(bar.volume, double.parse(row[5]));
            if (row[6]['hgcgContent'] == '') {
              expect(chart.resetIndices, isNot(contains(i)));
            }
          }
          expect(events, isNotEmpty);
          final current = rows.last[0] as String;
          final action =
              (quote[30] as String).replaceAll('/', '-').startsWith(current)
                  ? events[current]
                  : null;
          void checkNotice() {
            if (action == null) {
              expect(find.textContaining('除息 · '), findsNothing);
              return;
            }
            expect(
                find.textContaining('$current 除息 · $action'), findsOneWidget);
            final previous = rows[rows.length - 2];
            if (double.parse(previous[2]) != double.parse(quote[4])) {
              expect(find.textContaining('快照昨收 ${quote[4]}'), findsOneWidget);
              expect(
                  find.textContaining('${previous[0]} 未复权日K收盘 ${previous[2]}'),
                  findsOneWidget);
            }
          }

          checkNotice();
          await tester.tap(find.byIcon(Icons.expand_more));
          await tester.pumpAndSettle();
          checkNotice();
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 8));
        }
      }, () => client);
    });
  }
}
