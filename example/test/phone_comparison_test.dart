import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';
import 'package:stock_chart_flutter_example/example_language.dart';
import 'package:stock_chart_flutter_example/phone_comparison.dart';
import 'package:stock_chart_flutter_example/overseas_chart.dart';

void main() {
  // Each test uses a separate fake clock. Avoid reusing an asset Future
  // completed in the previous test when opening AAPL a second time.
  tearDown(() => rootBundle.evict('assets/overseas/AAPL-1m.json'));

  final chart = find.byType(TencentStockChartPage);
  final switchStock = find.text('切换品种');
  String symbol(WidgetTester tester) =>
      tester.widget<TencentStockChartPage>(chart).symbol;

  Future<void> open(WidgetTester tester, Size size,
      {bool safeArea = false}) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = size * 3;
    if (safeArea) {
      tester.view.padding = const FakeViewPadding(top: 141, bottom: 102);
    }
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const PhoneComparisonApp());
    await tester.pumpAndSettle();
  }

  Future<void> select(WidgetTester tester, String code) async {
    await tester.tap(switchStock);
    await tester.pumpAndSettle();
    final option = find.descendant(
        of: find.byType(BottomSheet), matching: find.text(code));
    await tester.ensureVisible(option);
    await tester.pumpAndSettle();
    await tester.tap(option);
    await tester.pumpAndSettle();
    if (code == 'jp7203' || code == 'kr005930') {
      expect(tester.widget<OverseasChart>(find.byType(OverseasChart)).symbol,
          code == 'jp7203' ? '7203.T' : '005930.KS');
    } else {
      expect(symbol(tester), code);
    }
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.takeException(), isNull);
  }

  testWidgets('The language row preserves the stock, chart state and period',
      (tester) async {
    await open(tester, const Size(390, 844), safeArea: true);
    await tester.pumpWidget(const PhoneComparisonApp(showQuoteHeader: true));
    await tester.pumpAndSettle();
    expect(tester.widget<TencentStockChartPage>(chart).locale, isNull);
    await tester.tap(find.text('日K'));
    await tester.pumpAndSettle();
    final original = tester.state(chart);
    final daily = tester.getRect(chart);
    expect(daily.height, 635);
    for (final (name, locale, tab, action) in [
      ('English', const Locale('en'), 'Daily', 'Symbols'),
      ('日本語', const Locale('ja'), '日足', '銘柄変更'),
      ('한국어', const Locale('ko'), '일봉', '종목 변경'),
      (
        '繁體',
        const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
        '日K',
        '切換品種'
      ),
      ('简体', null, '日K', '切换品种'),
    ]) {
      final button = find.text(name);
      expect(tester.getTopLeft(button).dy, greaterThan(daily.bottom));
      await tester.tap(button.hitTestable());
      await tester.pumpAndSettle();
      expect(tester.state(chart), same(original));
      expect(tester.widget<TencentStockChartPage>(chart).locale, locale);
      expect(tester.getRect(chart), daily);
      expect(symbol(tester), 'sz000001');
      expect(find.text(tab), findsWidgets);
      expect(find.text(action), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('All languages can be chosen without resetting the chart',
      (tester) async {
    await open(tester, const Size(390, 844), safeArea: true);
    await tester.tap(find.text('周K'));
    await tester.pumpAndSettle();
    final state = tester.state(chart);
    final weeklyHeight = tester.getSize(chart).height;
    final picker = find.byIcon(Icons.language_rounded);
    expect(ExampleLanguage.values, hasLength(27));
    expect(find.text('27').hitTestable(), findsOneWidget);
    for (final language in ExampleLanguage.values.reversed) {
      await tester.tap(picker);
      await tester.pumpAndSettle();
      final option = find.descendant(
          of: find.byType(BottomSheet), matching: find.text(language.name));
      await tester.tap(option.hitTestable());
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(tester.state(chart), same(state));
      expect(tester.getSize(chart).height, weeklyHeight);
      expect(
          tester.widget<TencentStockChartPage>(chart).locale, language.locale);
      expect(find.text(language.name).hitTestable(), findsOneWidget);
      expect(find.text(language('周K')), findsWidgets);
      expect(find.text(language('切换品种')), findsOneWidget);
      expect(symbol(tester), 'sz000001');
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('The last language is reachable on a short phone',
      (tester) async {
    await open(tester, const Size(320, 480));
    final picker = find.byIcon(Icons.language_rounded);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    final grid = find.byType(GridView);
    await tester.drag(grid, const Offset(0, -420));
    await tester.pumpAndSettle();
    final last = ExampleLanguage.values.last;
    final lastOption =
        find.descendant(of: grid, matching: find.text(last.name));
    await tester.tap(lastOption.hitTestable());
    await tester.pumpAndSettle();
    expect(tester.widget<TencentStockChartPage>(chart).locale, last.locale);
    expect(find.text(last.name).hitTestable(), findsOneWidget);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.drag(grid, const Offset(0, -420));
    await tester.pumpAndSettle();
    await tester.tap(
        find.descendant(of: grid, matching: find.text('עברית')).hitTestable());
    await tester.pumpAndSettle();
    expect(
        tester.widget<TencentStockChartPage>(chart).locale, const Locale('he'));
    expect(find.text('עברית').hitTestable(), findsOneWidget);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    expect(Directionality.of(tester.element(grid)), TextDirection.rtl);
    await tester.tap(find.descendant(of: grid, matching: find.text('简体')));
    await tester.pumpAndSettle();
    expect(tester.widget<TencentStockChartPage>(chart).locale, isNull);
    expect(find.text('分时'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('On short phones language stays reachable across feed changes',
      (tester) async {
    await open(tester, const Size(320, 480));
    await tester.dragFrom(const Offset(15, 110), const Offset(0, -90));
    await tester.pumpAndSettle();
    final scrolled = tester.getTopLeft(chart);
    expect(scrolled.dy, lessThan(0));
    await tester.tap(find.text('日本語'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(chart), scrolled);
    await tester.tap(find.text('銘柄変更'));
    await tester.pumpAndSettle();
    final apple = find.descendant(
        of: find.byType(BottomSheet), matching: find.text('usAAPL.OQ'));
    await tester.ensureVisible(apple);
    await tester.pumpAndSettle();
    await tester.tap(apple);
    await tester.pumpAndSettle();
    expect(symbol(tester), 'usAAPL.OQ');
    expect(find.text('日中足'), findsOneWidget);
    await tester.tap(find.text('時間外').last);
    await tester.pumpAndSettle();
    expect(find.byType(OverseasChart), findsOneWidget);
    expect(find.text('日中足'), findsOneWidget);
    await tester.tap(find.text('한국어'));
    await tester.pumpAndSettle();
    expect(find.text('당일'), findsOneWidget);
    await tester.tap(find.text('정규장').last);
    await tester.pumpAndSettle();
    expect(symbol(tester), 'usAAPL.OQ');
    expect(find.text('당일'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Phone quote parameter follows the symbol and each chart source',
      (tester) async {
    await open(tester, const Size(390, 844), safeArea: true);
    final header = find.byType(StockQuoteHeader);
    expect(header, findsNothing);
    await tester.pumpWidget(const PhoneComparisonApp(showQuoteHeader: true));
    await tester.pumpAndSettle();
    expect(tester.getRect(header), const Rect.fromLTWH(0, 47, 390, 70));
    expect(tester.getRect(find.byWidget(StockQuoteHeader.separator)),
        const Rect.fromLTWH(0, 117, 390, 4));
    expect(tester.getSize(chart).height, 591);
    await tester.tap(find.text('日K'));
    await tester.pumpAndSettle();
    expect(tester.getSize(chart).height, 635);
    await select(tester, 'usAAPL.OQ');
    expect(header, findsOneWidget);
    await tester.tap(find.text('盘前 / 盘后'));
    await tester.pumpAndSettle();
    expect(header, findsOneWidget);
    await tester.pumpWidget(const PhoneComparisonApp(showQuoteHeader: false));
    await tester.pumpAndSettle();
    expect(header, findsNothing);
    await tester.tap(find.text('返回盘中'));
    await tester.pumpAndSettle();
    expect(header, findsNothing);
    expect(symbol(tester), 'usAAPL.OQ');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'The picker stays below the original iPhone chart and keeps shared periods',
      (tester) async {
    await open(tester, const Size(390, 844), safeArea: true);
    expect(symbol(tester), 'sz000001');
    expect(tester.getRect(chart), const Rect.fromLTWH(0, 47, 390, 517));
    expect(find.text('平安银行'), findsOneWidget);
    expect(tester.getTopLeft(switchStock).dy,
        greaterThan(tester.getBottomLeft(chart).dy));
    await tester.tap(find.text('五日'));
    await tester.pumpAndSettle();
    expect(tester.getRect(chart), const Rect.fromLTWH(0, 47, 390, 445));
    await tester.tap(find.text('日K'));
    await tester.pumpAndSettle();
    expect(tester.getRect(chart), const Rect.fromLTWH(0, 47, 390, 561));
    await select(tester, 'hk00700');
    expect(find.text('平安银行'), findsNothing);
    expect(find.text('腾讯控股'), findsOneWidget);
    expect(tester.getRect(chart), const Rect.fromLTWH(0, 47, 390, 531));
    await select(tester, 'ukHSBA');
    expect(find.text('五日'), findsNothing);
    expect(find.text('日K'), findsOneWidget);
    await select(tester, 'jp7203');
    expect(find.text('日K'), findsOneWidget);
    await tester.tap(find.text('腾讯快照'));
    await tester.pumpAndSettle();
    expect(symbol(tester), 'jp7203');
    expect(find.text('仅报价快照'), findsOneWidget);
    expect(find.text('日K'), findsNothing);
    await select(tester, 'usTSLA.OQ');
    expect(find.text('仅报价快照'), findsNothing);
    expect(find.text('五日'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'A short viewport can scroll to all supported selections and dismiss without changing stock',
      (tester) async {
    await open(tester, const Size(320, 320));
    expect(switchStock.hitTestable(), findsOneWidget);
    await tester.tap(switchStock);
    await tester.pumpAndSettle();
    for (final code in [
      'sz000001',
      'sh600519',
      'sz002594',
      'sz300340',
      'bj920982',
      'hk00700',
      'hk01211',
      'usAAPL.OQ',
      'usTSLA.OQ',
      'usCLRB.OQ',
      'ukHSBA',
      'jp7203',
      'kr005930'
    ]) {
      expect(TencentStockChartPage.normalizeSymbol(code), code);
      expect(
          find.descendant(
              of: find.byType(BottomSheet), matching: find.text(code)),
          findsOneWidget);
    }
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(symbol(tester), 'sz000001');
    // Scroll the chart itself, then verify a new symbol starts at the top.
    await tester.dragFrom(const Offset(15, 110), const Offset(0, -90));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(chart).dy, lessThan(0));
    expect(switchStock.hitTestable(), findsOneWidget);
    await select(tester, 'kr005930');
    expect(tester.getTopLeft(find.byType(OverseasChart)).dy, 0);
    expect(find.text('三星电子'), findsOneWidget);
    expect(switchStock.hitTestable(), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Additional quote rows reduce intraday and candle space only',
      (tester) async {
    await open(tester, const Size(390, 844), safeArea: true);
    for (final (symbol, intraday) in [
      ('sh600519', 487),
      ('sz002594', 523),
      ('sz300340', 517),
      ('bj920982', 523),
      ('hk00700', 487),
      ('hk01211', 457),
      ('usAAPL.OQ', 492),
      ('usTSLA.OQ', 492),
      ('ukHSBA', 553),
    ]) {
      await select(tester, symbol);
      expect(tester.getSize(chart).height, intraday);
      await tester.tap(find.text('日K'));
      await tester.pumpAndSettle();
      expect(tester.getSize(chart).height, intraday + 44);
      if (symbol != 'ukHSBA') {
        await tester.tap(find.text('五日'));
        await tester.pumpAndSettle();
        expect(tester.getSize(chart).height, 445);
      }
      await tester.tap(find.text('分时'));
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'Picker sections filter instruments, switching drops stale alternate feeds',
      (tester) async {
    await open(tester, const Size(390, 844), safeArea: true);
    await tester.tap(switchStock);
    await tester.pumpAndSettle();
    await tester.tap(find.text('基金债券'));
    await tester.pumpAndSettle();
    expect(find.text('sh019746'), findsOneWidget);
    expect(find.text('hk00941'), findsNothing);
    await tester.tap(find.text('sh113052'));
    await tester.pumpAndSettle();
    expect(symbol(tester), 'sh113052');
    await select(tester, 'usAAPL.OQ');
    await tester.tap(find.text('盘前 / 盘后'));
    await tester.pumpAndSettle();
    expect(tester.widget<OverseasChart>(find.byType(OverseasChart)).symbol,
        'AAPL');
    await select(tester, 'hk00941');
    expect(find.byType(OverseasChart), findsNothing);
    final hk = tester.widget<TencentStockChartPage>(chart);
    expect(hk.hongKongDepth?.symbol, 'hk00941');
    expect(hk.hongKongDepth?.isSample, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('In landscape the controls remain visible after a period change',
      (tester) async {
    await open(tester, const Size(667, 320));
    await tester.tap(find.text('周K'));
    await tester.pumpAndSettle();
    expect(tester.getSize(chart).height, closeTo(667 * 561 / 390, .01));
    expect(switchStock.hitTestable(), findsOneWidget);
    await select(tester, 'hk01211');
    expect(find.text('比亚迪股份'), findsOneWidget);
    expect(find.byKey(const ValueKey('sz000001')), findsNothing);
    expect(find.byKey(const ValueKey('hk01211')), findsOneWidget);
    expect(tester.getSize(chart).height, closeTo(667 * 501 / 390, .01));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
