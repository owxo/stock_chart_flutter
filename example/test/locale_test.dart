import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';
import 'package:stock_chart_flutter_example/example_language.dart';
import 'package:stock_chart_flutter_example/main.dart';

void main() {
  test('All example locales have the same keys and substitutions', () {
    final keys = ExampleLanguage.en.labels.keys;
    final slot = RegExp(r'\{\d+\}');
    Set<String> slots(String source) =>
        slot.allMatches(source).map((m) => m[0]!).toSet();
    for (final language in ExampleLanguage.values) {
      expect(ExampleLanguage.of(language.locale), language);
      if (language == ExampleLanguage.zh) continue;
      expect(language.labels.keys, unorderedEquals(keys),
          reason: language.name);
      for (final key in keys) {
        expect(language(key), isNotEmpty);
        expect(slots(language(key)), slots(key),
            reason: '${language.name}: $key');
      }
    }
  });

  test('Web locale tags preserve language, script and region', () {
    expect(ExampleLanguage.of(parseExampleLocale('no-NO')), ExampleLanguage.nb);
    expect(ExampleLanguage.of(parseExampleLocale('nb_NO')), ExampleLanguage.nb);
    expect(ExampleLanguage.nb.locale, const Locale('nb'));
    expect(parseExampleLocale('en'), const Locale('en'));
    expect(parseExampleLocale('en-US'), const Locale('en', 'US'));
    expect(parseExampleLocale('zh_TW'), const Locale('zh', 'TW'));
    expect(parseExampleLocale('zh-Hant'),
        const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'));
    expect(
        parseExampleLocale('ZH_hans_hk'),
        const Locale.fromSubtags(
            languageCode: 'zh', scriptCode: 'Hans', countryCode: 'HK'));
    for (final tag in [null, '', 'en--US', 'zh_HK_extra']) {
      expect(parseExampleLocale(tag), isNull);
    }
  });

  testWidgets('Search, market picker and chart share a locale at phone width',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
        const ExampleApp(initialSymbol: '', locale: Locale('en', 'US')));
    expect(find.text('Intraday'), findsOneWidget);
    expect(find.text('Symbol'), findsOneWidget);

    await tester.tap(find.text('Market'));
    await tester.pumpAndSettle();
    expect(find.text('Market examples'), findsOneWidget);
    expect(find.text('Hong Kong'), findsOneWidget);
    expect(find.text('腾讯控股'), findsOneWidget);
    expect(find.text('hk00700'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(EditableText), 'abc');
    await tester.tap(find.byTooltip('Load quote'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Enter a valid symbol'), findsOneWidget);
    await tester.pumpWidget(
        const ExampleApp(initialSymbol: '', locale: Locale('zh', 'TW')));
    await tester.pumpAndSettle();
    expect(find.text('分時'), findsOneWidget);
    expect(find.text('市場'), findsOneWidget);
    expect(find.text('abc'), findsOneWidget);
    expect(find.textContaining('請輸入有效代碼'), findsOneWidget);
    await tester.tap(find.byTooltip('清空代碼'));
    await tester.pumpAndSettle();
    expect(find.text('abc'), findsNothing);
    for (final (locale, market, symbol) in [
      (const Locale('ja'), '市場', '銘柄コード'),
      (const Locale('ko'), '시장', '종목 코드'),
      (const Locale('th', 'TH'), 'ตลาด', 'รหัสหุ้น'),
      (const Locale('hi', 'IN'), 'बाज़ार', 'सिंबल'),
      (const Locale('ar', 'SA'), 'السوق', 'رمز السهم'),
      (const Locale('tr', 'TR'), 'Piyasa', 'Sembol'),
      (const Locale('pl', 'PL'), 'Rynek', 'Symbol'),
      (const Locale('he', 'IL'), 'שוק', 'סימול'),
      (const Locale('sv', 'SE'), 'Marknad', 'Symbol'),
      (const Locale('da', 'DK'), 'Marked', 'Symbol'),
      (const Locale('nb', 'NO'), 'Marked', 'Ticker'),
      (const Locale('fi', 'FI'), 'Markkina', 'Tunnus'),
      (const Locale('cs', 'CZ'), 'Trh', 'Symbol'),
      (const Locale('el', 'GR'), 'Αγορά', 'Σύμβολο'),
    ]) {
      await tester.pumpWidget(ExampleApp(initialSymbol: '', locale: locale));
      await tester.pumpAndSettle();
      expect(find.text(market), findsOneWidget);
      expect(
          Directionality.of(tester.element(find.text(market))),
          const {'ar', 'he'}.contains(locale.languageCode)
              ? TextDirection.rtl
              : TextDirection.ltr);
      expect(
          tester.widget<EditableText>(find.byType(EditableText)).textDirection,
          TextDirection.ltr);
      expect(find.text(symbol), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Embedded view accepts script and region locale tags',
      (tester) async {
    for (final (tag, tab) in [
      ('en_US', 'Intraday'),
      ('ja-JP', '日中足'),
      ('ko_KR', '당일'),
      ('zh-Hant', '分時'),
      ('zh-HK', '分時'),
      ('zh-Hans-TW', '分时'),
      ('fr-CA', 'Intrajour'),
      ('ru-RU', 'За день'),
      ('th-TH', 'ระหว่างวัน'),
      ('ar-SA', 'لحظي'),
      ('hi-IN', 'इंट्राडे'),
      ('tr-TR', 'Gün içi'),
      ('pl-PL', 'Intraday'),
      ('he-IL', 'תוך־יומי'),
      ('sv-SE', 'Vecka'),
      ('da-DK', 'Uge'),
      ('nb-NO', 'Uke'),
      ('no_NO', 'Uke'),
      ('fi-FI', 'Viikko'),
      ('cs-CZ', 'Týden'),
      ('el-GR', 'Εβδομ.'),
      ('zz', '分时'),
    ]) {
      final locale = parseExampleLocale(tag);
      await tester.pumpWidget(
          ExampleApp(embedded: true, initialSymbol: '', locale: locale));
      expect(find.byType(EditableText), findsNothing);
      expect(find.text(tab), findsOneWidget);
      final page = tester
          .widget<TencentStockChartPage>(find.byType(TencentStockChartPage));
      expect(page.locale, locale);
    }
  });
}
