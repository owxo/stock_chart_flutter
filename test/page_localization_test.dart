import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/src/chart_strings.dart';
import 'package:stock_chart_flutter/src/l10n/charts_en.dart';
import 'package:stock_chart_flutter/src/l10n/page_en.dart';
import 'package:stock_chart_flutter/src/l10n/quotes_en.dart';
import 'package:stock_chart_flutter/src/l10n/trades_en.dart';
import 'package:stock_chart_flutter/src/l10n/zh_hant.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

void main() {
  test(
      'Chinese script takes precedence over country and unsupported locales fall back',
      () {
    const hans = Locale.fromSubtags(
        languageCode: 'zh', scriptCode: 'Hans', countryCode: 'HK');
    const hant = Locale.fromSubtags(
        languageCode: 'zh', scriptCode: 'Hant', countryCode: 'CN');
    for (final locale in [
      null,
      const Locale('zh'),
      hans,
      const Locale('zz', 'ZZ')
    ]) {
      expect(ChartStrings.of(locale), ChartStrings.zh);
    }
    for (final locale in [
      hant,
      const Locale('zh', 'TW'),
      const Locale('zh', 'HK'),
      const Locale('zh', 'MO')
    ]) {
      expect(ChartStrings.of(locale), ChartStrings.zhHant);
    }
    expect(ChartStrings.of(const Locale('en', 'AU')), ChartStrings.en);
    expect(ChartStrings.of(const Locale('ja', 'JP')), ChartStrings.ja);
    expect(ChartStrings.of(const Locale('ko', 'KR')), ChartStrings.ko);
  });

  test('Swedish, Danish and Norwegian Bokmål accept regional tags', () {
    expect(ChartStrings.of(const Locale('sv', 'SE')), ChartStrings.sv);
    expect(ChartStrings.of(const Locale('sv', 'FI')), ChartStrings.sv);
    expect(ChartStrings.of(const Locale('da', 'DK')), ChartStrings.da);
    for (final locale in const [
      Locale('nb', 'NO'),
      Locale('no'),
      Locale('no', 'NO')
    ]) {
      expect(ChartStrings.of(locale), ChartStrings.nb);
    }
    expect(ChartStrings.of(const Locale('nn', 'NO')), ChartStrings.zh);
    expect(ChartStrings.sv('周K'), 'Vecka');
    expect(ChartStrings.da('周K'), 'Uge');
    expect(ChartStrings.nb('周K'), 'Uke');
  });

  test('Finnish, Czech and Greek region tags select their trading periods', () {
    for (final (locale, expected, day, week) in const [
      (Locale('fi', 'FI'), ChartStrings.fi, 'Päivä', 'Viikko'),
      (Locale('cs', 'CZ'), ChartStrings.cs, 'Den', 'Týden'),
      (Locale('el', 'GR'), ChartStrings.el, 'Ημέρα', 'Εβδομ.'),
      (Locale('el', 'CY'), ChartStrings.el, 'Ημέρα', 'Εβδομ.'),
    ]) {
      final chart = ChartStrings.of(locale);
      expect(chart, expected);
      expect(chart('日K'), day);
      expect(chart('周K'), week);
    }
  });

  test('Translations preserve message arguments, including reordered values',
      () {
    const english = {...pageEn, ...chartsEn, ...quotesEn, ...tradesEn};
    final slot = RegExp(r'\{\d+\}');
    Set<String> parameters(String text) =>
        slot.allMatches(text).map((m) => m[0]!).toSet();
    for (final tr in ChartStrings.values
        .where((e) => e != ChartStrings.zh && e != ChartStrings.zhHant)) {
      final catalog = tr.messages;
      expect(ChartStrings.of(Locale(tr.name, 'CA')), tr);
      expect(tr.compactThousands(100000000),
          tr.isCjk ? isNull : equals('100.00M'));
      expect(tr.unitSuffix('股'), '${tr.isCjk ? '' : ' '}${tr('股')}');
      expect(catalog.keys, unorderedEquals(english.keys));
      expect(catalog.values, everyElement(isNotEmpty));
    }
    for (final source in english.keys) {
      final expected = parameters(source);
      for (final tr in ChartStrings.values) {
        expect(parameters(tr(source)), expected, reason: '$tr $source');
      }
    }
    expect(traditionalChinese.keys.toSet().difference(english.keys.toSet()),
        isEmpty);
    expect(ChartStrings.en('{0} 至 {1} 相隔 {2} 天', ['{1}', 'B', 7]),
        '7-day gap from {1} to B');
    expect(ChartStrings.en('未提供译文 {0}', [5]), '未提供译文 5');
  });

  for (final (locale, strings, intraday, daily) in [
    (const Locale('ar', 'EG'), ChartStrings.ar, 'لحظي', 'يومي'),
    (const Locale('he', 'IL'), ChartStrings.he, 'תוך־יומי', 'יומי'),
  ]) {
    test('$locale keeps signs, dates, ratios and percentages together', () {
      expect(ChartStrings.of(locale), strings);
      expect(
          strings('日K量与 {0} 一致 · 盘后增加 {1} {2}', ['15:00', 488, strings('手')]),
          contains('\u2068+488\u2069'));
      expect(strings('溢价率: {0}%', ['-1.23']), contains('\u2068-1.23%\u2069'));
      expect(strings('日K {0}', ['2026-12-25']),
          contains('\u20682026-12-25\u2069'));
      expect(strings.interpolate('{0}/{1}', [2, 12]), '\u20682/12\u2069');
      expect(strings.ltrValue('800.92K'), '\u2066800.92K\u2069');
    });

    testWidgets('$locale reverses period controls but keeps the time axis LTR',
        (tester) async {
      await tester.pumpWidget(
          MaterialApp(home: TencentStockChartPage.embedded(locale: locale)));
      final tab = find.text(intraday);
      expect(Directionality.of(tester.element(tab)), TextDirection.rtl);
      expect(tester.getCenter(tab).dx,
          greaterThan(tester.getCenter(find.text(daily)).dx));
      expect(Directionality.of(tester.element(find.byType(TabBarView))),
          TextDirection.ltr);
    });
  }

  test('Regional tags keep the local label and percentage placement', () {
    final turkish = ChartStrings.of(const Locale('tr', 'TR'));
    final polish = ChartStrings.of(const Locale('pl', 'PL'));
    expect(turkish('日K'), 'Günlük');
    expect(turkish('溢价率: {0}%', ['1.23']), 'Prim: %1.23');
    expect(polish('日K'), 'Dzienny');
    expect(polish('溢价率: {0}%', ['1.23']), 'Premia: 1.23%');
    expect(ChartStrings.hi.ltrValue('-0.33%'), '-0.33%');
  });

  testWidgets(
      'Two chart instances can use different languages in an English app',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      locale: Locale('en'),
      home: Row(children: [
        Expanded(child: TencentStockChartPage()),
        Expanded(child: TencentStockChartPage.embedded(locale: Locale('en'))),
      ]),
    ));
    expect(find.text('分时'), findsOneWidget);
    expect(find.text('Intraday'), findsOneWidget);
    expect(find.text('日K'), findsOneWidget);
    expect(find.text('Daily'), findsOneWidget);
    expect(find.text('5D'), findsOneWidget);
    expect(find.byTooltip('Chart settings'), findsOneWidget);
    await tester.tap(find.byTooltip('Chart settings'));
    await tester.pumpAndSettle();
    expect(find.text('Average price line'), findsOneWidget);
    expect(find.text('Fullscreen'), findsOneWidget);
  });

  testWidgets('Full-page error follows language changes without a quote reload',
      (tester) async {
    var requests = 0;
    Future<void> show(Locale? locale) async {
      await tester.pumpWidget(MaterialApp(
        home: TencentStockChartPage(
          symbol: 'sz999999',
          // Keep scheduled refreshes outside this sequence of UI actions.
          autoRefreshSeconds: 60,
          locale: locale,
        ),
      ));
      await tester.pumpAndSettle();
    }

    await http.runWithClient(() async {
      await show(const Locale('en', 'US'));
      final initial = requests;
      expect(initial, greaterThan(0));
      expect(find.text('No quotes found. Check the symbol.'), findsOneWidget);
      await show(const Locale('zh', 'HK'));
      expect(find.text('未查詢到行情，請核對股票代碼'), findsOneWidget);
      for (final tr in ChartStrings.values
          .where((e) => e != ChartStrings.zh && e != ChartStrings.zhHant)) {
        await show(Locale(tr.name));
        expect(find.text(tr('未查询到行情，请核对股票代码')), findsOneWidget);
      }
      await show(const Locale('zz'));
      expect(find.text('未查询到行情，请核对股票代码'), findsOneWidget);
      expect(requests, initial);
      await tester.pumpWidget(const SizedBox.shrink());
    },
        () => MockClient((_) async {
              requests++;
              return http.Response('{"data":{}}', 200);
            }));
  });
}
