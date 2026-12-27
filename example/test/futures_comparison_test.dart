import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';
import 'package:stock_chart_flutter_example/example_language.dart';
import 'package:stock_chart_flutter_example/futures_comparison.dart';
import 'package:stock_chart_flutter_example/futures_data.dart';
import 'package:stock_chart_flutter_example/futures_instrument.dart';

const quote =
    '''{"qt":{"uid":"SHFE|rb2705","sc":113,"dm":"rb2705","utime":1798179037,
"p":2970.0,"o":2961.0,"h":2976.0,"l":2954.0,"zjsj":2975.0,"qrspj":2958.0,
"vol":536700,"ccl":1832935,"rz":7844,"mrj":2970,"mrl":809,"mcj":2971,"mcl":1413}}''';
String series(List<String> stamps) => 'var _k=(${jsonEncode([
          for (final d in stamps)
            {
              "d": d,
              "o": "2972.000",
              "h": "2972.000",
              "l": "2971.000",
              "c": "2972.000",
              "v": "204",
              "p": "1831927"
            }
        ])});';

void _checkSeparator(WidgetTester tester, bool visible) {
  final separator = find.byWidget(StockQuoteHeader.separator);
  expect(separator, visible ? findsOneWidget : findsNothing);
  if (!visible) return;
  final tabs = find.ancestor(of: find.text('日K'), matching: find.byType(Row));
  final bounds = tester.getRect(separator);
  expect(tester.widget<ColoredBox>(separator).color, const Color(0xfff5f5f5));
  expect(bounds.height, 4);
  expect(bounds.bottom, tester.getTopLeft(tabs).dy);
  expect(bounds.width, tester.getSize(tabs).width);
}

void main() {
  test(
      'SHFE snapshot uses previous settlement independently from previous close',
      () {
    final q = FuturesQuote.parse(quote, Instrument.rebar);
    expect(q.previousSettlement, 2975);
    expect(q.field('qrspj'), 2958);
    expect(q.time, DateTime.utc(2026, 12, 25, 14, 10, 37));
    expect(
        () => FuturesQuote.parse(
            quote.replaceFirst('rb2705', 'rb2706'), Instrument.rebar),
        throwsFormatException);
    expect(
        () => FuturesQuote.parse(
            quote.replaceFirst('2975.0', '"-"'), Instrument.rebar),
        throwsFormatException);
  });
  test('Minute session begins the prior evening, skipping exchange breaks', () {
    final bars = parseSeries(
        series([
          '2026-12-24 15:00:00',
          '2026-12-24 21:01:00',
          '2026-12-24 23:00:00',
          '2026-12-25 09:01:00',
          '2026-12-25 10:15:00',
          '2026-12-25 10:31:00',
          '2026-12-25 11:30:00',
          '2026-12-25 13:31:00',
          '2026-12-25 15:00:00'
        ]),
        Instrument.rebar,
        1);
    expect(bars.bars.skip(1).map((b) => Instrument.rebar.slot(b.time)),
        [1, 120, 121, 195, 196, 255, 256, 345]);
    expect(
        () => parseSeries(
            series(['2026-12-24', '2026-12-24']), Instrument.rebar, 0),
        throwsFormatException);
    expect(
        () => parseSeries(
            series(['2026-12-24']).replaceFirst('2972.000', '2975.000'),
            Instrument.rebar,
            0),
        throwsFormatException);
  });
  testWidgets(
      'Hiding the price strip preserves the futures book, current period and errors',
      (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var snapshots = 0;
    Future<void> show(bool visible) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
        child: FuturesComparison(showQuoteHeader: visible),
      ))));
      await tester.pumpAndSettle();
      _checkSeparator(tester, visible);
    }

    await http.runWithClient(() async {
      await show(true);
      expect(find.text('振幅'), findsOneWidget);
      expect(find.text('0.74%', findRichText: true), findsOneWidget);
      expect(find.text('53.67万', findRichText: true), findsOneWidget);
      final before = tester.getTopLeft(find.text('日K')).dy;
      await show(false);
      expect(find.text('振幅'), findsNothing);
      expect(find.text('-5  -0.17%'), findsNothing);
      expect(tester.getTopLeft(find.text('日K')).dy, lessThan(before));
      expect(find.textContaining('东方财富快照'), findsOneWidget);
      expect(find.textContaining('21:00–23:00'), findsOneWidget);
      expect(find.text('分钟'), findsOneWidget);
      await tester.tap(find.textContaining('卖1 2971'));
      await tester.pumpAndSettle();
      expect(find.textContaining('昨收 2958'), findsOneWidget);
      await tester.tap(find.text('日K'));
      await tester.pumpAndSettle();
      await show(true);
      expect(find.textContaining('日K截至'), findsOneWidget);
      expect(find.textContaining('昨收 2958'), findsOneWidget);
      expect(find.textContaining('成交量 536700手'), findsOneWidget);
      expect(snapshots, 1);
      await show(false);
      await tester.tap(find.byTooltip('刷新期货行情'));
      await tester.pumpAndSettle();
      expect(find.textContaining('东方财富快照加载失败'), findsOneWidget);
      expect(find.textContaining('日K截至'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
        () => MockClient((r) async {
              if (r.url.host == 'futsseapi.eastmoney.com') {
                snapshots++;
                return http.Response(quote, snapshots > 1 ? 503 : 200);
              }
              if (r.url.path.endsWith('getMinLine')) {
                return http.Response(
                    'var _k=([["14:02","2972","2966.210","1734","1831964","2958","2026-12-25"]]);',
                    200);
              }
              return http.Response(series(['2026-12-24']), 200);
            }));
  });
  testWidgets(
      'Changing language keeps futures quotes, selected minute, book and period',
      (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var requests = 0;
    Future<void> show(ExampleLanguage language) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: FuturesComparison(language: language)))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    await http.runWithClient(() async {
      await show(ExampleLanguage.zh);
      await tester.tap(find.text('14:02'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('卖1 2971'));
      await tester.pumpAndSettle();
      await show(ExampleLanguage.en);
      expect(find.textContaining('14:02  Price 2972'), findsOneWidget);
      expect(find.textContaining('Open interest 1832935'), findsOneWidget);
      expect(find.text('536.70K', findRichText: true), findsOneWidget);
      expect(find.byTooltip('Refresh futures'), findsOneWidget);
      expect(requests, 2);

      await tester.tap(find.text('5m'));
      await tester.pumpAndSettle();
      for (final (language, period, interest) in [
        (ExampleLanguage.hant, '5分K', '持倉 1832935手'),
        (ExampleLanguage.ja, '5分足', '建玉 1832935枚'),
        (ExampleLanguage.ko, '5분봉', '미결제 1832935계약'),
        (ExampleLanguage.zh, '5分K', '持仓 1832935手')
      ]) {
        await show(language);
        expect(find.text(period), findsOneWidget);
        expect(find.textContaining(interest), findsOneWidget);
        final chart = tester.widget<StockCandlestickChart>(
            find.byWidgetPredicate((w) => w is StockCandlestickChart));
        expect(chart.locale, language.locale);
        expect(chart.data.single.time.minute, 5);
        expect(requests, 3);
      }
    },
        () => MockClient((r) async {
              requests++;
              if (r.url.host == 'futsseapi.eastmoney.com') {
                return http.Response(quote, 200);
              }
              if (r.url.path.endsWith('getMinLine')) {
                return http.Response(
                    'var _k=([["14:02","2972","2966.210","1734","1831964","2958","2026-12-25"],["14:03","2972","2966.213","204","1831927"]]);',
                    200);
              }
              return http.Response(series(['2026-12-25 14:05:00']), 200);
            }));
  });
  testWidgets(
      'Snapshot and candles have separate dates and keep an independent error state',
      (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var fail = false;
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(child: FuturesComparison()))));
      await tester.pumpAndSettle();
      expect(find.textContaining('14:10:37'), findsNWidgets(2));
      expect(find.text('-5  -0.17%'), findsOneWidget);
      expect(find.textContaining('卖1 2971'), findsOneWidget);
      expect(find.textContaining('买1 2970'), findsOneWidget);
      expect(find.textContaining('14:03'), findsNWidgets(3));
      await tester.tap(find.text('14:02'));
      await tester.pumpAndSettle();
      expect(find.textContaining('仓 1831964手'), findsOneWidget);
      await tester.tap(find.byTooltip('收起分钟明细'));
      await tester.pumpAndSettle();
      expect(find.text('分钟'), findsNothing);
      await tester.tap(find.byTooltip('展开分钟明细'));
      await tester.pumpAndSettle();
      expect(find.text('分钟'), findsOneWidget);
      for (final label in ['日K', '1分K', '5分K']) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(find.textContaining('$label截至'), findsOneWidget);
        expect(find.byWidgetPredicate((w) => w is StockCandlestickChart),
            findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      fail = true;
      await tester.tap(find.byTooltip('刷新期货行情'));
      await tester.pumpAndSettle();
      expect(find.textContaining('图表加载失败'), findsOneWidget);
      expect(find.textContaining('买1 2970'), findsOneWidget);
    },
        () => MockClient((r) async {
              if (r.url.host == 'futsseapi.eastmoney.com') {
                return http.Response(quote, 200);
              }
              expect(r.url.queryParameters['symbol'], 'RB2705');
              if (r.url.path.endsWith('getMinLine')) {
                return http.Response(
                    'var _k=([["14:02","2972","2966.210","1734","1831964","2958","2026-12-25"],["14:03","2972","2966.213","204","1831927"]]);',
                    200);
              }
              final minutes = r.url.queryParameters['type'];
              return http.Response(
                  series([
                    minutes == null
                        ? '2026-12-24'
                        : '2026-12-25 14:${minutes == '1' ? '03' : '05'}:00'
                  ]),
                  fail ? 503 : 200);
            }));
  });
  test('Gold trades across midnight, stock-index and treasury sessions differ',
      () {
    final rows = parseFuturesMinutes(
        'var _k=([["21:00","784.52","784.714","3056","159388","788.42","2026-12-25"],["00:00","781.10","782.36","1","159223"],["02:30","782.34","782.56","45","158123"],["09:00","780.00","782.10","365","157003"]]);',
        Instrument.shanghaiGold);
    expect(rows.map((e) => e.slot), [0, 180, 330, 331]);
    expect(rows.first.average, 784.714);
    expect(rows.first.previousClose, 788.42);
    final stop = DateTime.utc(2026, 12, 25, 15, 15);
    expect(Instrument.treasury.slot(stop), 255);
    expect(() => Instrument.csi300.slot(stop), throwsFormatException);
    expect(Instrument.treasury.format(110.45), '110.450');
  });
  test('SHFE first day after a holiday omits the cancelled night only', () {
    const gold = Instrument.shanghaiGold;
    final opening = DateTime.utc(2026, 10, 8, 9);
    final closing = DateTime.utc(2026, 10, 8, 15);
    final session = gold.quoteSession(opening, closing);
    expect(session.start, gold.slot(opening, quote: true));
    expect(session.end, gold.slot(closing, quote: true));
    expect(session.segments.first.$1, 540);
    expect(gold.hours((s) => s, session: session), isNot(contains('21:00')));
    // Real quotes take precedence over the scheduled exception.
    expect(gold.quoteSession(DateTime.utc(2026, 10, 8, 21), closing).start, 0);
    expect(
        gold
            .quoteSession(
                DateTime.utc(2026, 10, 12, 9), DateTime.utc(2026, 10, 12, 15))
            .start,
        0);
  });
  test('T2703 trades only the morning on its last trading day', () {
    const t = Instrument.treasury;
    final opening = DateTime.utc(2027, 3, 12, 9, 30);
    final morning = DateTime.utc(2027, 3, 12, 11, 30);
    final session = t.quoteSession(opening, morning);
    expect(session.end, 120);
    expect(session.segments, [(570, 690)]);
    expect(t.quoteSession(opening, DateTime.utc(2027, 3, 12, 13)).end, 255);
    expect(
        t
            .quoteSession(DateTime.utc(2027, 3, 11, 9, 30),
                DateTime.utc(2027, 3, 11, 11, 30))
            .end,
        255);
  });
  test(
      'Price and size must agree with direct top-of-book before exposing depth',
      () {
    final data = jsonDecode(quote);
    data['qt']['mmpjg'] = [0, 0, 0, 2972, 2971, 2970, 2969, 0, 0, 0];
    data['qt']['mmpl'] = [0, 0, 0, 60, 1413, 809, 15, 0, 0, 0];
    final q = FuturesQuote.parse(jsonEncode(data), Instrument.rebar);
    expect(q.depth(true, 2), (2969.0, 15));
    expect(q.depth(false, 2), (2972.0, 60));
    expect(q.depth(true, 3), isNull);
    data['qt']['mmpl'][5] = 2;
    expect(
        FuturesQuote.parse(jsonEncode(data), Instrument.rebar).depth(true, 2),
        isNull);
  });
  test(
      'FX daily and minute data have no fabricated volume, times respect display window',
      () {
    final fx = parseSeries(
        'var _k=("2026-12-23,6.7066,6.7008,6.7112,6.7040,|2026-12-24,6.7039,6.6785,6.7039,6.6785,");',
        Instrument.cny,
        0);
    expect(fx.bars.first.high, 6.7112);
    expect(fx.bars.first.low, 6.7008);
    final week = fx.aggregate(monthly: false).bars.single;
    expect(week.volume, isNull);
    expect(week.close, 6.6785);
    final bars = parseSeries(
        series([
          '2026-12-25 05:59:00',
          '2026-12-25 06:00:00',
          '2026-12-25 06:05:00'
        ]),
        Instrument.cnh,
        1);
    expect(lastSession(bars.bars, Instrument.cnh).map((e) => e.slot), [0, 5]);
    expect(bars.bars.first.interest, isNull);
  });
  test('CFD rejects an invalid OHLC day and drops its affected period', () {
    final quote = parseSeries(
        'var _k=([${[
          '2026-12-01',
          '2026-12-04',
          '2026-12-07'
        ].map((d) => jsonEncode({
                  "date": d,
                  "open": "80.3",
                  "low": "80",
                  "high": "81",
                  "close": d.endsWith("04") ? "82" : "80.6",
                  "volume": 0
                })).join(',')}]);',
        Instrument.oil,
        0);
    expect(quote.skipped, 1);
    expect(quote.resets, {1});
    expect(quote.aggregate(monthly: false).bars.single.time.day, 7);
    expect(quote.bars.last.volume, isNull);
  });
  testWidgets(
      'CFD and FX keep separate clocks, units, menus and never show futures orders',
      (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await http.runWithClient(() async {
      for (final symbol in ['CL', 'USDCNH']) {
        Future<void> show(bool visible,
            {ExampleLanguage language = ExampleLanguage.zh}) async {
          await tester.pumpWidget(MaterialApp(
              home: Scaffold(
                  body: SingleChildScrollView(
                      child: FuturesComparison(
                          symbol: symbol,
                          language: language,
                          showQuoteHeader: visible)))));
          await tester.pumpAndSettle();
          if (language == ExampleLanguage.zh) _checkSeparator(tester, visible);
        }

        await show(false);
        expect(find.textContaining('分钟报价 2026-12-25'), findsOneWidget);
        expect(find.text('区间首价'), findsNothing);
        expect(find.textContaining('最新'), findsOneWidget);
        await show(true);
        expect(find.text('区间首价'), findsOneWidget);
        expect(find.text('开'), findsNothing);
        expect(find.text('昨收'), findsNothing);
        expect(find.text('买1'), findsNothing);
        expect(find.text('量/手'), findsNothing);
        if (symbol == 'CL') {
          expect(find.textContaining('CFD分钟报价'), findsOneWidget);
          expect(find.text('80.599'), findsOneWidget);
          await tester.tap(find.byTooltip('上一条报价'));
          await tester.pumpAndSettle();
          expect(find.textContaining('07:00  81.159'), findsOneWidget);
          await tester.tap(find.text('日K'));
        } else {
          expect(find.textContaining('CFD'), findsNothing);
          expect(find.text('离岸人民币/美元'), findsOneWidget);
          await tester.tap(find.byTooltip('其他周期'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('15分K'));
        }
        await tester.pumpAndSettle();
        expect(find.byWidgetPredicate((w) => w is StockCandlestickChart),
            findsOneWidget);
        await show(true, language: ExampleLanguage.en);
        expect(find.text(symbol == 'CL' ? 'USD/bbl' : 'CNH per USD'),
            findsOneWidget);
        expect(
            find.textContaining(symbol == 'CL' ? 'Daily as of' : '15m as of'),
            findsOneWidget);
        expect(find.textContaining('Beijing time'), findsWidgets);
        expect(find.byTooltip('Refresh quote'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
        () => MockClient((r) async {
              if (r.url.queryParameters['symbol'] == 'CL') {
                if (r.url.path.endsWith('DailyKLine')) {
                  return http.Response(
                      'var _k=([{"date":"2026-12-24","open":"81.180","high":"81.430","low":"80.240","close":"80.620"}]);',
                      200);
                }
                return http.Response(
                    'var _k=({"minLine_1d":[["2026-12-24","81.290","cme","","07:00","81.159","0","0","81.177","2026-12-24 07:00:00"],["02:44","80.599","0","0","80.809","2026-12-25 02:44:00"]]});',
                    200);
              }
              expect(r.url.queryParameters['symbol'], 'fx_susdcnh');
              return http.Response(
                  'var _k=([{"d":"2026-12-25 15:00:00","o":"6.6854","l":"6.6854","h":"6.6869","c":"6.6867"}]);',
                  200);
            }));
  });
}
