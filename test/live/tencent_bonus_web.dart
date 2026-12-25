// Opt in with flutter test --platform chrome test/live/tencent_bonus_web.dart.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';

// Inspect the original history returned to the data source so that a missing
// cash or rights record cannot silently pass the negative assertions.
class _HistoryClient extends http.BaseClient {
  final _browser = http.Client();
  final listings = <String>[];
  final terms = <String, String>{};

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _browser.send(request);

  @override
  Future<http.Response> get(Uri url, {Map<String, String>? headers}) async {
    final response = await super.get(url, headers: headers);
    final symbol = url.queryParameters['param']!.split(',').first;
    listings.add(symbol);
    final rows = jsonDecode(response.body)['data'][symbol]['day'] as List;
    for (final row in rows) {
      if (row.length < 7 || row[6] is! Map) continue;
      final action = row[6] as Map;
      if (action['cqr'] == row[0] && action['FHcontent'] is String) {
        terms[row[0]] = action['FHcontent'];
      }
    }
    return response;
  }

  @override
  void close() => _browser.close();
}

void main() {
  test('HK bonus shares and capitalisation reset once, cash alone does not',
      () async {
    final client = _HistoryClient();
    addTearDown(client.close);
    final source = TencentQuoteDataSource(client: client);
    final page = await source.fetchOlderSplits(
        'hk01211', DateTime(2024, 6), DateTime(2025, 7));
    expect(client.listings, ['hk01211']);
    expect(client.terms['2024-06-11'], contains('末期息'));
    expect(client.terms['2025-06-10'],
        allOf(contains('末期息'), contains('每10股送8股'), contains('每10股转增12股')));
    expect(page.splits, {DateTime(2025, 6, 10): '每10股送8股、每10股转增12股'});
  });

  test('RMB counter uses only matching share issues from its HKD counter',
      () async {
    final client = _HistoryClient();
    addTearDown(client.close);
    final source = TencentQuoteDataSource(client: client);
    final page = await source.fetchOlderSplits(
        'hk81211', DateTime(2024, 6), DateTime(2025, 7));
    expect(client.listings, ['hk81211', 'hk01211']);
    expect(client.terms['2025-06-10'], contains('末期息'));
    expect(page.splits, {DateTime(2025, 6, 10): '每10股送8股、每10股转增12股'});
  });

  test('HK preferential subscription rights do not reset indicators', () async {
    final client = _HistoryClient();
    addTearDown(client.close);
    final source = TencentQuoteDataSource(client: client);
    final page = await source.fetchOlderSplits(
        'hk02899', DateTime(2025, 9), DateTime(2025, 10));
    expect(client.terms['2025-09-16'], contains('可认购'));
    expect(page.splits, isNot(contains(DateTime(2025, 9, 16))));
  });
}
