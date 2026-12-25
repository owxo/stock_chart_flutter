// Opt in with flutter test --platform chrome test/live/tencent_bond_web.dart.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';

// Preserve the same live response to check the provider's counters and precision.
class _QuoteClient extends http.BaseClient {
  _QuoteClient(this.symbol);

  final String symbol;
  final _browser = http.Client();
  late Map raw;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _browser.send(request);

  @override
  Future<http.Response> get(Uri url, {Map<String, String>? headers}) async {
    final response = await super.get(url, headers: headers);
    raw = jsonDecode(response.body)['data'][symbol];
    return response;
  }

  @override
  void close() => _browser.close();
}

void main() {
  test('Overlapping bond codes respect explicit exchanges', () {
    expect(normalizeTencentSymbol('110099'), 'sh110099');
    expect(normalizeTencentSymbol('sz110099'), 'sz110099');
    expect(tencentPriceDecimals('sz110099'), 3);
    expect(tencentPriceDecimals('sz101650'), 2);
    expect(tencentPriceDecimals('sh600519'), 2);
  });

  for (final (code, lot, decimals) in const [
    ('sh019775', 10, 3),
    ('sz102267', 10, 3),
    ('sh019839', 10, 3),
    ('sz102338', 10, 3),
    ('sh018003', 10, 3),
    ('sh110099', 10, 3),
    ('sh511010', 100, 3),
    ('sz000001', 100, 2),
  ]) {
    test('Live minute and five-day turnover for $code', () async {
      expect(normalizeTencentSymbol(code.substring(2)), code);
      expect(tencentPriceDecimals(code), decimals);
      final client = _QuoteClient(code);
      addTearDown(client.close);
      final source = TencentQuoteDataSource(client: client);
      for (final five in [false, true]) {
        final quote = five
            ? await source.fetchFiveDayQuote(code)
            : await source.fetchMinuteQuote(code);
        final fields = client.raw['qt'][code];
        expect(quote.snapshot?.decimals, decimals);
        expect(quote.orderBook?.previousClose, double.parse(fields[4]));
        final days = client.raw['data'];
        final averages = <DateTime, double>{};
        final whitespace = RegExp(r'\s+');
        for (final day in five ? days : [days]) {
          for (final row in (day['data'] as List).cast<String>()) {
            final f = row.trim().split(whitespace);
            if (f.length < 4) continue;
            final volume = double.tryParse(f[2]) ?? 0;
            final turnover = double.tryParse(f[3]) ?? 0;
            if (volume <= 0 || turnover <= 0) continue;
            final time = DateTime.parse('${day['date']}T${f[0]}');
            averages[time] = turnover / (lot * volume);
          }
        }
        final checked = <int>{};
        for (final point in quote.points.cast<TencentMinutePoint>()) {
          final expected = averages[point.time];
          if (expected == null || point.averagePriceWithheld) continue;
          expect(point.averagePrice, closeTo(expected, 1e-8));
          checked.add(point.time.day);
        }
        // Check multiple days on the active issues. Thinly traded bonds can
        // have no executions on a given day.
        if (averages.isNotEmpty) expect(checked, isNotEmpty);
        if (five && (code == 'sh019775' || code == 'sz102338')) {
          expect(checked.length, greaterThan(1));
        }
      }
      if (code != 'sh019775' && code != 'sz102267') return;
      for (final period in ['day', 'week', 'month']) {
        final bars = await source.fetchKline(code, period: period, count: 20);
        final raw = client.raw['qfq$period'] ?? client.raw[period];
        final String close = raw.last[2];
        final last = bars.last as TencentCandle;
        expect(last.close, double.parse(close));
        final places = close.contains('.') ? close.split('.').last.length : 0;
        expect(last.closeDecimals, places);
      }
    });
  }
}
