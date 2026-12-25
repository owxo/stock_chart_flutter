// Opt in with flutter test --platform chrome test/live/tencent_hk_reference_web.dart.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';

// Compare each point to both counters in the same live response. A second
// request could cover a different minute or trading session.
class _ObservedFeed extends http.BaseClient {
  final _browser = http.Client();
  late List days;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _browser.send(request);

  @override
  Future<http.Response> get(Uri url, {Map<String, String>? headers}) async {
    final response = await super.get(url, headers: headers);
    final code = url.queryParameters['code'];
    final data = jsonDecode(response.body)['data'][code]['data'];
    days = data is List ? data : [data];
    return response;
  }

  @override
  void close() => _browser.close();
}

void main() {
  for (final symbol in [
    'hk80175',
    'hk80291',
    'hk80992',
    'hk00700',
    'hk00046',
    'hk09001',
    'hk81299',
    'hk83690',
    'hk89618',
  ]) {
    test('Live HK price and counter changes on both feeds for $symbol',
        () async {
      final browser = _ObservedFeed();
      addTearDown(browser.close);
      final source = TencentQuoteDataSource(client: browser);
      for (final load in [source.fetchMinuteQuote, source.fetchFiveDayQuote]) {
        final quote = await load(symbol);
        final points = {
          for (final p in quote.timeline.whereType<TencentMinutePoint>())
            p.time: p,
        };
        expect(points, isNotEmpty);
        for (final day in browser.days) {
          final lines = (day['data'] as List).cast<String>();
          final rows = [
            for (final line in lines)
              if (line.compareTo('0930') >= 0) line.split(' '),
          ];
          final zeroDay = rows.every((r) =>
              r.length >= 4 &&
              double.parse(r[2]) == 0 &&
              double.parse(r[3]) == 0);
          final prices = <double>{};
          for (var i = 0; i < rows.length; i++) {
            final r = rows[i];
            if (double.parse(r[1]) <= 0 || r.length < 4) continue;
            final time = DateTime.parse('${day['date']}T${r[0]}');
            final point = points[time]!;
            expect(point.value, double.parse(r[1]));
            expect(point.cumulativeVolume, double.parse(r[2]));
            expect(point.cumulativeTurnover, double.parse(r[3]));
            if (zeroDay) {
              expect(point.isReference, isTrue, reason: time.toString());
              expect(point.averagePrice, isNull);
            }
            // Multiple prices on one unchanged pair of positive counters
            // mark the whole remaining run, even a return to the first price.
            if (i == 0 ||
                point.volume != 0 ||
                rows[i - 1].length < 4 ||
                double.parse(rows[i - 1][3]) != point.cumulativeTurnover) {
              prices.clear();
            }
            prices.add(point.value);
            if (double.parse(r[2]) > 0) {
              expect(point.isReference, prices.length > 1,
                  reason: time.toString());
            }
          }
        }
      }
    });
  }
}
