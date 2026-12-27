import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';
import 'package:stock_chart_flutter_example/example_language.dart';
import 'package:stock_chart_flutter_example/overseas_chart.dart';
import 'package:stock_chart_flutter_example/overseas_data.dart';

int _second(int hour, [int minute = 0]) =>
    DateTime.utc(2026, 12, 24, hour + 5, minute).millisecondsSinceEpoch ~/ 1000;

Map<String, dynamic> _day(String ticker) => {
      'meta': {
        'symbol': ticker,
        'gmtoffset': -18000,
        'exchangeTimezoneName': 'America/New_York',
        'currency': 'USD',
        'chartPreviousClose': 100,
        'regularMarketPrice': 104,
        'tradingPeriods': {
          'regular': [
            [
              {'start': _second(9, 30), 'end': _second(13)}
            ]
          ],
          'pre': [
            [
              {'start': _second(4), 'end': _second(9, 30)}
            ]
          ],
          'post': [
            [
              {'start': _second(13), 'end': _second(17)}
            ]
          ],
        }
      },
      'timestamp': [
        _second(8),
        _second(9, 30),
        _second(9, 31),
        _second(13),
        _second(13, 1)
      ],
      'indicators': {
        'quote': [
          {
            'close': [99, 101, null, 104, 105],
            'volume': [0, 1000, 0, 500, 0]
          }
        ]
      }
    };

Map<String, dynamic> _tokyo() => {
      'meta': {
        'symbol': '7203.T',
        'gmtoffset': 32400,
        'exchangeTimezoneName': 'Asia/Tokyo',
        'currency': 'JPY'
      },
      'timestamp': [
        for (final i in [1, 2, 2, 5])
          DateTime.utc(2026, 1, i).millisecondsSinceEpoch ~/ 1000
      ],
      'indicators': {
        'quote': [
          {
            'open': [10, 11, 11, 12],
            'high': [11, 12, 14, 13],
            'low': [9, 10, 10, 11],
            'close': [11, 11, 12, 13],
            'volume': [10, 20, 25, null]
          }
        ]
      }
    };

http.Response _reply(Map<String, dynamic> result) => http.Response(
    jsonEncode({
      'chart': {
        'result': [result]
      }
    }),
    200);

class _TestAssets extends CachingAssetBundle {
  _TestAssets([this.contents = const {}]);
  final Map<String, String> contents;
  final reads = <String>[];
  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(utf8.encode(await loadString(key)));
  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    reads.add(key);
    final text = contents[key];
    if (text == null) throw StateError('Missing test asset');
    return text;
  }
}

Widget _app(String ticker,
        {AssetBundle? assets,
        bool showQuoteHeader = false,
        ExampleLanguage language = ExampleLanguage.zh}) =>
    MaterialApp(
        home: Scaffold(
            body: DefaultAssetBundle(
                bundle: assets ?? _TestAssets(),
                child: SingleChildScrollView(
                    child: OverseasChart(
                        symbol: ticker,
                        language: language,
                        showQuoteHeader: showQuoteHeader)))));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  String snapshot(String symbol, {String interval = '1m'}) => jsonEncode({
        'source':
            'https://query1.finance.yahoo.com/v8/finance/chart/AAPL?range=1d&interval=1m&includePrePost=true',
        'capturedAt': '2026-12-25T07:25:00Z',
        'result': _day(symbol)
          ..['meta'].addAll({'dataGranularity': interval, 'range': '1d'})
      });
  const file = 'assets/overseas/AAPL-1m.json';
  test('Optional assets never replace the original error with unrelated data',
      () async {
    final client = MockClient((_) async => http.Response('', 503));
    addTearDown(client.close);
    for (final text in [
      '{}',
      snapshot('TSLA'),
      snapshot('AAPL', interval: '5m')
    ]) {
      await expectLater(
          fetchOverseas('AAPL', OverseasFeed.minute,
              client: client, snapshots: _TestAssets({file: text})),
          throwsA(isA<http.ClientException>()));
    }
  });
  testWidgets(
      'Playback uses market date, preserves sessions, and retry restores network',
      (tester) async {
    final assets = _TestAssets({file: snapshot('AAPL')});
    int count = 0;
    await http.runWithClient(() async {
      await tester.pumpWidget(_app('AAPL', assets: assets));
      await tester.pumpAndSettle();
      expect(find.textContaining('历史快照  2026-12-24'), findsOneWidget);
      expect(find.textContaining('美东时间 2026-12-24 13:01'), findsOneWidget);
      expect(find.textContaining('可能延迟'), findsNothing);
      await tester.tap(find.text('盘前'));
      await tester.pumpAndSettle();
      expect(find.textContaining('99.0000'), findsOneWidget);
      expect(assets.reads, [file]);
      await tester.tap(find.text('重试联网'));
      await tester.pumpAndSettle();
      expect(find.textContaining('历史快照'), findsNothing);
      expect(find.textContaining('可能延迟'), findsOneWidget);
      expect(find.textContaining('99.0000'), findsOneWidget);
      expect(count, 2);
      expect(assets.reads, [file]);
    },
        () => MockClient((request) async {
              if (++count == 1) return http.Response('', 429);
              return _reply(_day('AAPL'));
            }));
  });
  testWidgets('Changing language keeps the session, candles and exchange time',
      (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    int hits = 0;
    Future<void> show(String ticker, ExampleLanguage language) async {
      await tester
          .pumpWidget(_app(ticker, language: language, showQuoteHeader: true));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    await http.runWithClient(() async {
      await show('AAPL', ExampleLanguage.zh);
      await tester.tap(find.text('盘前'));
      await tester.pumpAndSettle();
      for (final (language, pre, eastern) in [
        (ExampleLanguage.hant, '盤前', '美東時間'),
        (ExampleLanguage.en, 'Pre-market', 'US Eastern time'),
        (ExampleLanguage.ja, '寄り前', '米国東部時間'),
        (ExampleLanguage.ko, '장전', '미 동부 시간')
      ]) {
        await show('AAPL', language);
        expect(find.text(pre), findsOneWidget);
        expect(find.textContaining('99.0000'), findsOneWidget);
        expect(find.textContaining('$eastern 2026-12-24 08:00 USD'),
            findsOneWidget);
      }
      expect(hits, 1);
      await show('7203.T', ExampleLanguage.en);
      await tester.tap(find.text('Weekly'));
      await tester.pumpAndSettle();
      expect(find.text('From daily bars'), findsOneWidget);
      await show('7203.T', ExampleLanguage.ko);
      expect(find.text('일봉 합산'), findsOneWidget);
      expect(find.textContaining('도쿄 시간 2026-01-05 JPY'), findsOneWidget);
      final chart = tester.widget<StockCandlestickChart>(
          find.byWidgetPredicate((w) => w is StockCandlestickChart));
      expect(chart.data, hasLength(2));
      expect(chart.locale, const Locale('ko'));
      expect(hits, 3);
    },
        () => MockClient((r) async {
              hits++;
              return _reply(
                  r.url.path.endsWith('AAPL') ? _day('AAPL') : _tokyo());
            }));
  });

  if (const bool.fromEnvironment('TEST_OVERSEAS_ASSETS')) {
    const tickers = ['AAPL', 'TSLA', '^N225', '005930.KS', '7203.T'];
    test(
        'All optional local responses retain the requested history and exchange sessions',
        () async {
      final client = MockClient((_) async => http.Response('', 503));
      addTearDown(client.close);
      for (final ticker in tickers) {
        for (final feed in OverseasFeed.values) {
          final data = await fetchOverseas(ticker, feed,
              client: client, snapshots: rootBundle);
          expect(data.capturedAt, isNotNull);
          if (feed == OverseasFeed.daily) {
            expect(data.bars.length, greaterThan(2000));
            expect(data.aggregate(monthly: false).length, greaterThan(400));
            expect(data.aggregate(monthly: true).length, greaterThan(100));
          } else {
            expect(data.points, isNotEmpty);
            final days = data.points
                .map((p) => p.time.toIso8601String().substring(0, 10))
                .toSet();
            expect(days.length, feed == OverseasFeed.minute ? 1 : 5);
            if (hasExtendedHours(ticker) && feed == OverseasFeed.minute) {
              expect(data.points.map((p) => p.session).toSet(), {
                OverseasSession.pre,
                OverseasSession.regular,
                OverseasSession.post
              });
            }
          }
        }
      }
    });
    testWidgets('All bundled charts and extended sessions render offline',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final files = <String, String>{};
      await tester.runAsync(() async {
        for (final ticker in tickers) {
          for (final interval in ['1m', '5m', '1d']) {
            final path =
                'assets/overseas/${ticker.replaceFirst("^", "")}-$interval.json';
            files[path] = await rootBundle.loadString(path);
          }
        }
      });
      final assets = _TestAssets(files);
      await http.runWithClient(() async {
        for (final ticker in tickers) {
          await tester
              .pumpWidget(_app(ticker, assets: assets, showQuoteHeader: true));
          await tester.pumpAndSettle();
          for (final label in [
            '分时',
            if (hasExtendedHours(ticker)) ...['盘前', '盘中', '盘后', '全日'],
            '五日',
            '日K',
            '周K',
            '月K'
          ]) {
            await tester.tap(find.text(label));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: '$ticker $label');
            expect(find.textContaining('历史快照'), findsOneWidget,
                reason: '$ticker $label');
            expect(find.textContaining('历史回放'), findsOneWidget);
            final header =
                tester.widget<StockQuoteHeader>(find.byType(StockQuoteHeader));
            expect(header.price, isNot('--'), reason: '$ticker $label');
            if (ticker == '^N225') {
              expect(header.fields.map((f) => f.label), ['高', '低', '开', '量']);
              expect(header.fields.last.value, '--');
            }
            if (label.endsWith('K')) {
              expect(find.byWidgetPredicate((w) => w is StockCandlestickChart),
                  findsOneWidget);
            }
          }
        }
      }, () => MockClient((_) async => http.Response('', 503)));
      expect(assets.reads.length, files.length);
    });
  }
  test('A five-day chart baseline never becomes the daily previous close', () {
    final data = _day('AAPL');
    data['meta'].addAll({
      'regularMarketTime': _second(13),
      'regularMarketDayHigh': 105,
      'regularMarketDayLow': 98,
      'regularMarketVolume': 1500,
      'previousClose': 103
    });
    data['indicators']['quote'][0]['open'] = [98, 101, null, 104, 105];
    final series = parseOverseas(data, 'AAPL', OverseasFeed.fiveDays);
    final quote = series.quoteFor(series.points.last.time)!;
    expect(series.reference, 100);
    expect(quote.price, 104);
    expect(quote.previous, 103);
    expect(quote.open, 101);
    expect(quote.volume, 1500);
    data['meta'].remove('previousClose');
    expect(
        parseOverseas(data, 'AAPL', OverseasFeed.fiveDays)
            .regularQuote!
            .previous,
        isNull);
  });
  test(
      'Do not carry stale prices or volume across a date or invent the missing opening minute',
      () {
    final data = _day('AAPL');
    data['meta'].addAll({
      'regularMarketTime': _second(13) - 86400,
      'regularMarketPrice': 999,
      'regularMarketDayHigh': 1000,
      'regularMarketDayLow': 998,
      'regularMarketVolume': 654321,
      'previousClose': 888
    });
    data['indicators']['quote'][0]['open'] = [98, null, 105, 104, 105];
    final series = parseOverseas(data, 'AAPL', OverseasFeed.minute);
    final quote = series.regularQuote!;
    expect(quote.price, 104);
    expect([quote.open, quote.high, quote.low, quote.previous, quote.volume],
        everyElement(isNull));
    expect(series.quoteFor(DateTime.utc(2026, 12, 23)), isNull);
  });
  test(
      'Daily high, low, open and previous close stay on the correct trading date',
      () {
    final data = _tokyo();
    data['meta']['chartPreviousClose'] = 77;
    final series = parseOverseas(data, '7203.T', OverseasFeed.daily);
    final month = series.aggregate(monthly: true).single;
    final quote = series.quoteFor(month.time)!;
    expect(month.high, 14);
    expect([quote.high, quote.low, quote.open, quote.previous, quote.price],
        [13, 11, 12, 12, 13]);
    expect(quote.volume, isNull);
    data['indicators']['quote'][0]['high'][1] = 10;
    data['indicators']['quote'][0]['high'][2] = 10;
    expect(
        parseOverseas(data, '7203.T', OverseasFeed.daily)
            .quoteFor(month.time)!
            .previous,
        isNull);
  });
  testWidgets(
      'Optional quote header and separator add 74 points without reloading or changing plot height',
      (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    int hits = 0;
    await http.runWithClient(() async {
      await tester.pumpWidget(_app('AAPL'));
      await tester.pumpAndSettle();
      final before = tester.getSize(find.byType(OverseasChart)).height;
      final tabY = tester.getTopLeft(find.text('分时')).dy;
      expect(find.byType(StockQuoteHeader), findsNothing);
      expect(find.byWidget(StockQuoteHeader.separator), findsNothing);
      await tester.pumpWidget(_app('AAPL', showQuoteHeader: true));
      await tester.pumpAndSettle();
      expect(find.byWidget(StockQuoteHeader.separator), findsOneWidget);
      expect(tester.getSize(find.byType(OverseasChart)).height, before + 74);
      expect(tester.getTopLeft(find.text('分时')).dy, tabY + 74);
      for (final session in ['盘后', '盘前', '全日', '盘中']) {
        await tester.tap(find.text(session));
        await tester.pumpAndSettle();
        final header =
            tester.widget<StockQuoteHeader>(find.byType(StockQuoteHeader));
        expect(header.price, '104.000');
        expect(header.change, '4.000');
        expect(header.percent, '4.00%');
        expect(header.fields[2].value, '--');
        expect(tester.takeException(), isNull);
      }
      expect(hits, 1);
      await tester.pumpWidget(_app('7203.T', showQuoteHeader: true));
      await tester.pumpAndSettle();
      for (final period in ['日K', '周K', '月K']) {
        await tester.tap(find.text(period));
        await tester.pumpAndSettle();
        final header =
            tester.widget<StockQuoteHeader>(find.byType(StockQuoteHeader));
        expect(header.price, '13.00');
        expect(header.fields.map((f) => f.value),
            ['13.00', '11.00', '12.00', '12.00', '--', '16.67%']);
        expect(tester.takeException(), isNull);
      }
      expect(hits, 3);
    },
        () => MockClient((r) async {
              hits++;
              return _reply(
                  r.url.path.endsWith('AAPL') ? _day('AAPL') : _tokyo());
            }));
  });
  test('Impossible daily candle also excludes the affected week and month', () {
    final source = _tokyo();
    source['indicators']['quote'][0]['low'][0] = 12;
    final series = parseOverseas(source, '7203.T', OverseasFeed.daily);
    expect(series.missingDays, {DateTime.utc(2026, 1, 1)});
    expect(series.bars.length, 2);
    expect(
        series.aggregate(monthly: false).single.time, DateTime.utc(2026, 1, 5));
    expect(series.aggregate(monthly: true), isEmpty);
  });

  test('Early close and closing auction use the exchange clock', () {
    final data = parseOverseas(_day('TSLA'), 'TSLA', OverseasFeed.minute);
    expect(data.points.map((p) => p.session), [
      OverseasSession.pre,
      OverseasSession.regular,
      OverseasSession.regular,
      OverseasSession.post
    ]);
    expect(data.points.last.time, DateTime.utc(2026, 12, 24, 13, 1));
    expect(data.points.length, 4);
    expect(() => parseOverseas(_day('TSLA'), 'AAPL', OverseasFeed.minute),
        throwsFormatException);
  });
  test('A US holiday schedule cannot shift a previous trading day to premarket',
      () {
    final data = _day('AAPL');
    final meta = data['meta'] as Map;
    meta.remove('tradingPeriods');
    meta['currentTradingPeriod'] = {
      'regular': {
        'start': _second(9, 30) + 4 * 86400,
        'end': _second(16) + 4 * 86400
      },
    };
    final series = parseOverseas(data, 'AAPL', OverseasFeed.minute);
    expect(series.points.map((p) => p.session), [
      OverseasSession.pre,
      OverseasSession.regular,
      OverseasSession.regular,
      OverseasSession.post
    ]);
    expect(series.hours[OverseasSession.regular]!.map((w) => w.end),
        contains(DateTime.utc(2026, 12, 24, 13)));
  });
  test('An explicit exchange window takes priority over the US calendar', () {
    final data = _day('TSLA');
    data['meta']['tradingPeriods']['regular'] = [
      [
        {'start': _second(9, 30), 'end': _second(11)},
        {'start': _second(11), 'end': _second(14)},
      ]
    ];
    data['meta']['currentTradingPeriod'] = {
      'regular': {'start': _second(9, 30), 'end': _second(13)}
    };
    final series = parseOverseas(data, 'TSLA', OverseasFeed.minute);
    expect(series.points.last.session, OverseasSession.regular);
    expect(series.hours[OverseasSession.regular], hasLength(2));
    expect(series.hours[OverseasSession.regular]!.last.end,
        DateTime.utc(2026, 12, 24, 14));
  });
  test('Aggregate unique trading dates and preserve missing volume', () {
    final data = parseOverseas(_tokyo(), '7203.T', OverseasFeed.daily);
    expect(data.bars.length, 3);
    final week = data.aggregate(monthly: false);
    expect(week.length, 2);
    expect(
        week.first,
        CandleData(
            time: DateTime.utc(2026, 1, 2),
            open: 10,
            high: 14,
            low: 9,
            close: 12,
            volume: 35));
    expect(
        data.aggregate(monthly: true).single,
        CandleData(
            time: DateTime.utc(2026, 1, 5),
            open: 10,
            high: 14,
            low: 9,
            close: 13));
  });
  testWidgets(
      'Retry and session switching preserve one response, clear when changing symbol',
      (tester) async {
    tester.view.physicalSize = const Size(320, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final queries = <Uri>[];
    await http.runWithClient(() async {
      await tester.pumpWidget(_app('AAPL'));
      await tester.pumpAndSettle();
      expect(find.text('行情加载失败'), findsOneWidget);
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(find.textContaining('105.0000  +0.96%'), findsOneWidget);
      for (final (session, price) in [
        ('盘前', '99.0000'),
        ('盘中', '104.00'),
        ('全日', '105.0000')
      ]) {
        await tester.tap(find.text(session));
        await tester.pumpAndSettle();
        expect(find.textContaining(price), findsOneWidget);
      }
      expect(queries.length, 2);
      expect(queries.last.queryParameters['includePrePost'], 'true');
      await tester.tapAt(const Offset(5, 140));
      await tester.pump();
      expect(find.textContaining('99.0000'), findsOneWidget);
      await tester.pumpWidget(_app('7203.T'));
      await tester.pumpAndSettle();
      expect(find.text('盘后'), findsNothing);
      expect(find.textContaining('东京时间'), findsOneWidget);
      await tester.tap(find.text('五日'));
      await tester.pumpAndSettle();
      expect(queries.last.queryParameters, {'range': '5d', 'interval': '5m'});
      for (final (label, n) in [('日K', 3), ('周K', 2), ('月K', 1)]) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        final chart = tester.widget<StockCandlestickChart>(
            find.byWidgetPredicate((w) => w is StockCandlestickChart));
        expect(chart.data.length, n);
        expect(tester.takeException(), isNull);
      }
      expect(queries.length, 5);
      expect(queries.last.queryParameters, {'range': '10y', 'interval': '1d'});
    },
        () => MockClient((r) async {
              queries.add(r.url);
              if (queries.length == 1) return http.Response('', 503);
              return _reply(
                  r.url.path.endsWith('AAPL') ? _day('AAPL') : _tokyo());
            }));
  });
}
