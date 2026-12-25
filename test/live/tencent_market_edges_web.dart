// Opt in with flutter test --platform chrome test/live/tencent_market_edges_web.dart.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';

// Check the actual counters from the same request, even while prices change.
class _LiveCounters extends http.BaseClient {
  final _client = http.Client();
  late String body;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _client.send(request);

  @override
  Future<http.Response> get(Uri url, {Map<String, String>? headers}) async {
    final response = await super.get(url, headers: headers);
    body = response.body;
    return response;
  }

  @override
  void close() => _client.close();
}

void main() {
  test('Minute counters distinguish a correction from a zero or a gap',
      () async {
    final client = _LiveCounters();
    addTearDown(client.close);
    final source = TencentQuoteDataSource(client: client);
    for (final code in ['usNVDA', 'usSPY', 'usINTC', 'usIBIT']) {
      final quote = await source.fetchMinuteQuote(code);
      final raw = jsonDecode(client.body)['data'][code]['data']['data'] as List;
      final points = quote.timeline.cast<TencentMinutePoint>();
      expect(points, isNotEmpty, reason: code);
      expect(points, hasLength(raw.length));
      for (var i = 0; i < points.length; i++) {
        final point = points[i];
        final row = (raw[i] as String).split(' ');
        expect(point.time.hour * 100 + point.time.minute, int.parse(row[0]));
        final consecutive =
            i > 0 && point.time.difference(points[i - 1].time).inMinutes == 1;
        final difference = consecutive
            ? double.parse(row[2]) -
                double.parse((raw[i - 1] as String).split(' ')[2])
            : null;
        expect(point.volumeRevised, difference != null && difference < 0,
            reason: '$code ${point.time}');
        if (i > 0) {
          expect(point.volume,
              difference == null || difference < 0 ? null : difference);
        }
      }
    }
  });

  test('Five-day volume survives prices below US feed precision', () async {
    final client = _LiveCounters();
    addTearDown(client.close);
    final source = TencentQuoteDataSource(client: client);
    for (final code in ['usFRCB', 'usILUS']) {
      final quote = await source.fetchFiveDayQuote(code);
      final days = jsonDecode(client.body)['data'][code]['data'] as List;
      final timeline = quote.timeline.cast<TencentMinutePoint>();
      expect(timeline.where((p) => p.hasPrice), orderedEquals(quote.points));
      expect(timeline.any((p) => !p.hasPrice && (p.volume ?? 0) > 0), isTrue,
          reason: 'Choose a listing with trades below feed precision');
      for (final day in days) {
        final date = DateTime.parse(day['date']);
        final rows = (day['data'] as List).cast<String>();
        final points = timeline
            .where((p) =>
                p.time.year == date.year &&
                p.time.month == date.month &&
                p.time.day == date.day)
            .toList();
        if (rows.isEmpty || double.parse(rows.last.split(' ')[2]) == 0) {
          continue;
        }
        expect(points, hasLength(rows.length), reason: '$code $date');
        double? previous;
        for (var i = 0; i < points.length; i++) {
          final point = points[i];
          final fields = rows[i].split(' ');
          final counter = double.parse(fields[2]);
          expect(
              point.time.hour * 100 + point.time.minute, int.parse(fields[0]));
          expect(point.hasPrice, double.parse(fields[1]) > 0);
          if (i == 0 && fields[0] == '0930') previous = 0;
          if (i > 0 &&
              point.time.difference(points[i - 1].time).inMinutes != 1) {
            previous = null;
          }
          expect(point.volumeRevised, previous != null && counter < previous);
          expect(
              point.volume,
              previous == null || counter < previous
                  ? null
                  : counter - previous,
              reason: '$code ${point.time}');
          previous = counter;
        }
      }
    }
    final noTrades = await source.fetchFiveDayQuote('usXLNX');
    expect(noTrades.timeline, isEmpty);
  });

  test('Mainland fractional lots retain the raw counter and positive amount',
      () async {
    final client = _LiveCounters();
    addTearDown(client.close);
    final source = TencentQuoteDataSource(client: client);
    for (final code in ['sh688256', 'bj920808']) {
      final batch = await source.fetchTrades(code, limit: 100);
      final rows = (jsonDecode(client.body)['data']['data'] as List)
          .cast<String>()
          .map((s) => s.split('/'));
      final expected = rows
          .where((fields) =>
              double.parse(fields[4]) == 0 && double.parse(fields[5]) > 0)
          .map((fields) => int.parse(fields[0]));
      expect(batch.trades, isNotEmpty);
      final fractional = batch.trades.where((t) => t.isBelowOneLot);
      expect(fractional.map((t) => t.sequence), orderedEquals(expected));
      expect(fractional.map((t) => t.volume), everyElement(0));
    }
  });

  test('US preferred listings preserve series and validate venue', () async {
    final source = TencentQuoteDataSource();
    addTearDown(source.close);
    for (final (input, listing) in [
      ('US bac-l.n', 'BAC-L.N'),
      ('usjpm-m', 'JPM-M.N')
    ]) {
      final code = normalizeTencentSymbol(input);
      final (quote, five, day, prints) = await (
        source.fetchMinuteQuote(code),
        source.fetchFiveDayQuote(code),
        source.fetchKline(code, period: 'day', count: 10),
        source.fetchTrades(code),
      ).wait;
      expect(quote.snapshot?.code, listing);
      expect(quote.points, isNotEmpty);
      expect(five.points, isNotEmpty);
      expect(day, isNotEmpty);
      expect(prints.trades, isNotEmpty);
    }
    final wrong = await source.fetchMinuteQuote('usBAC-L.OQ');
    expect(wrong.issue, TencentSymbolIssue.wrongVenue);
    expect(wrong.timeline, isEmpty);
  });

  test('Alphanumeric Korean codes resolve to a verified quote', () async {
    final source = TencentQuoteDataSource();
    addTearDown(source.close);
    for (final input in ['KR 00088k', 'kr00680K']) {
      final code = normalizeTencentSymbol(input);
      final result = await source.fetchSnapshot(code);
      expect(result.snapshot?.code, '${code.substring(2)}.KS');
      expect(result.snapshot?.currency, 'KRW');
      expect(result.snapshot?.last, greaterThan(0));
      expect(result.timeline, isEmpty);
    }
  });

  test('UK inactive flags are not live last prices', () async {
    final source = TencentQuoteDataSource();
    addTearDown(source.close);
    for (final code in ['ukEVR', 'ukFERG', 'ukHSBA']) {
      final result = await source.fetchSnapshot(code);
      final snapshot = result.snapshot!;
      expect(snapshot.isInactive, code != 'ukHSBA', reason: code);
      if (snapshot.isInactive) {
        expect(snapshot.status, isIn(['S', 'D']));
        expect(snapshot.statusLabel, isNotEmpty);
      }
    }
  });
}
